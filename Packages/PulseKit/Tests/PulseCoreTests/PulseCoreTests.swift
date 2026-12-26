import Foundation
import Testing
@testable import PulseCore

@Suite struct MachTimeTests {
    @Test func appleSiliconTimebaseConvertsTicksToNanoseconds() {
        // Apple silicon: 125/3 ns per tick. 24 million ticks is one second.
        #expect(MachTime.nanoseconds(fromTicks: 24_000_000, numer: 125, denom: 3) == 1_000_000_000)
    }

    @Test func intelTimebaseIsIdentity() {
        #expect(MachTime.nanoseconds(fromTicks: 123_456, numer: 1, denom: 1) == 123_456)
    }

    @Test func hugeTickCountsDoNotOverflow() {
        let ticks = UInt64.max / 2
        #expect(MachTime.nanoseconds(fromTicks: ticks, numer: 125, denom: 3) > ticks)
    }
}

@Suite struct AttributionTests {
    @Test func nestedHelperResolvesToOutermostApp() {
        let path = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/A/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(AppAttribution.outermostAppBundle(in: path) == "/Applications/Google Chrome.app")
    }

    @Test func plainExecutableHasNoBundle() {
        #expect(AppAttribution.outermostAppBundle(in: "/opt/homebrew/bin/node") == nil)
    }

    @Test func systemPathsAreRecognised() {
        #expect(AppAttribution.isSystemPath("/usr/libexec/trustd"))
        #expect(AppAttribution.isSystemPath("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"))
        #expect(!AppAttribution.isSystemPath("/Applications/Safari.app/Contents/MacOS/Safari"))
        #expect(AppAttribution.isSystemPath(nil))
    }

    @Test func versionNamedExecutablesGetTheirToolName() {
        #expect(AppAttribution.executableName(path: "/Users/a/.local/share/claude/versions/2.1.332", fallback: "x") == "claude 2.1.332")
        #expect(AppAttribution.executableName(path: "/opt/homebrew/bin/node", fallback: "x") == "node")
        #expect(AppAttribution.executableName(path: nil, fallback: "launchd") == "launchd")
    }

    @Test func bundleDisplayNamePrefersInfoPlist() {
        #expect(AppAttribution.displayName(forBundleAt: "/Applications/X.app", info: ["CFBundleDisplayName": "Ex"]) == "Ex")
        #expect(AppAttribution.displayName(forBundleAt: "/Applications/Some Tool.app", info: nil) == "Some Tool")
    }
}

@Suite struct ProcessGuardTests {
    @Test func protectsCriticalAndForeignProcesses() {
        #expect(ProcessGuard.restriction(pid: 1, uid: 0, name: "launchd", currentUID: 501, ownPID: 900) == .protectedSystem)
        #expect(ProcessGuard.restriction(pid: 400, uid: 88, name: "WindowServer", currentUID: 501, ownPID: 900) == .protectedSystem)
        #expect(ProcessGuard.restriction(pid: 500, uid: 0, name: "mds", currentUID: 501, ownPID: 900) == .otherUser)
        #expect(ProcessGuard.restriction(pid: 900, uid: 501, name: "Oriv Pulse", currentUID: 501, ownPID: 900) == .isSelf)
        #expect(ProcessGuard.restriction(pid: 700, uid: 501, name: "Slack", currentUID: 501, ownPID: 900) == .none)
    }

    @Test func refusesToSignalAReusedPID() {
        let me = ProcessKey(pid: getpid(), startTime: 1) // wrong start time
        #expect(throws: ProcessGuard.SignalError.replaced) { try ProcessGuard.signal(me, force: false) }
    }

    @Test func quitsAChildProcess() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        let pid = child.processIdentifier
        let start = try #require(ProcessEnumerator.startMicros(of: pid))
        try ProcessGuard.signal(ProcessKey(pid: pid, startTime: start), force: false)
        child.waitUntilExit()
        #expect(child.terminationReason == .uncaughtSignal)
    }
}

@Suite struct CPUStatsTests {
    @Test func computesBusyPercentageAcrossCores() {
        let before = [CoreTicks(user: 0, system: 0, nice: 0, idle: 0), CoreTicks(user: 0, system: 0, nice: 0, idle: 0)]
        let after = [CoreTicks(user: 50, system: 25, nice: 0, idle: 25), CoreTicks(user: 0, system: 0, nice: 0, idle: 100)]
        let stats = SystemProbe.cpuStats(previous: before, current: after, efficiency: 1, performance: 1)
        #expect(stats.cores == [75, 0])
        #expect(stats.total == 37.5)
        #expect(stats.user == 25)
        #expect(stats.system == 12.5)
    }

    @Test func survivesCounterWraparound() {
        let before = [CoreTicks(user: UInt64(UInt32.max) - 9, system: 0, nice: 0, idle: 0)]
        let after = [CoreTicks(user: 10, system: 0, nice: 0, idle: 20)]
        let stats = SystemProbe.cpuStats(previous: before, current: after, efficiency: 0, performance: 1)
        #expect(stats.cores.first.map { abs($0 - 50) < 0.01 } == true)
    }
}

/// CPU time this process has used, from the kernel's own count.
private func processCPUSeconds() -> Double {
    Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9
}

@Suite struct SamplerTests {
    @Test func liveSampleSeesThisProcessAndMeasuresCPU() async throws {
        let sampler = Sampler()
        let beforeBaseline = processCPUSeconds()
        let baseline = await sampler.sample()
        let afterBaseline = processCPUSeconds()
        #expect(baseline.isBaseline)
        #expect(baseline.processes.count > 10)

        // Burn some CPU so the next sample has a measurable rate. This counts CPU time, not clock time,
        // so the test holds on a Mac too busy to give this process a full core.
        var x = 0.0
        while processCPUSeconds() - afterBaseline < 0.4 { x += sin(x) + 1 }
        #expect(x > 0)

        let beforeSample = processCPUSeconds()
        let snapshot = await sampler.sample()
        let afterSample = processCPUSeconds()
        #expect(!snapshot.isBaseline)
        let me = try #require(snapshot.processes.first { $0.pid == getpid() })
        #expect(me.isAccessible)
        #expect(me.memoryBytes > 1_000_000)
        // What Pulse measured must match what this process really used between the two samples.
        let measured = me.cpuPercent / 100 * snapshot.interval
        #expect(measured > (beforeSample - afterBaseline) * 0.9)
        #expect(measured < (afterSample - beforeBaseline) * 1.1)
        #expect(me.restriction == .isSelf)
        #expect(snapshot.system.memory.total > 0)
        #expect(snapshot.system.memory.used > 0)
        #expect(!snapshot.system.cpu.cores.isEmpty)
        #expect(snapshot.apps.contains { $0.key == me.appKey })
    }
}

@Suite struct LightSamplingTests {
    @Test func backgroundSamplesSkipDisplayOnlyDetailsButKeepUsage() async throws {
        let sampler = Sampler()
        _ = await sampler.sample(forDisplay: false)
        try await Task.sleep(for: .milliseconds(200))
        let snapshot = await sampler.sample(forDisplay: false)
        let me = try #require(snapshot.processes.first { $0.pid == getpid() })
        #expect(me.threadCount == 0)
        #expect(snapshot.system.disk == nil)
        #expect(me.memoryBytes > 1_000_000)
        let detailed = await sampler.sample()
        #expect(try #require(detailed.processes.first { $0.pid == getpid() }).threadCount > 0)
        #expect(detailed.system.disk != nil)
    }

    @Test func systemReadingStartsWithABaseline() async throws {
        let sampler = Sampler()
        let first = await sampler.sampleSystem()
        #expect(first.isBaseline)
        #expect(first.stats.cpu.total == 0)
        try await Task.sleep(for: .milliseconds(200))
        let second = await sampler.sampleSystem()
        #expect(!second.isBaseline)
        #expect(second.stats.memory.total > 0)
        #expect(!second.stats.cpu.cores.isEmpty)
    }
}

@Suite struct AlertTests {
    private func app(_ key: String, cpu: Double, memory: UInt64 = 0) -> AppSample {
        AppSample(key: key, name: key, bundleID: nil, bundlePath: nil, kind: .app, processKeys: [],
                  threadCount: 1, cpuPercent: cpu, cpuTime: 0, memoryBytes: memory, diskReadRate: 0,
                  diskWriteRate: 0, energyRate: 0, launchDate: .now, isAccessible: true, restriction: .none)
    }

    @Test func alertsOnlyAfterSustainedCPUAndRespectsCooldown() {
        var evaluator = AlertEvaluator()
        var rules = AlertRules()
        rules.cpuDuration = 300
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(evaluator.evaluate(apps: [app("Busy", cpu: 150)], pressure: .normal, at: start, rules: rules).isEmpty)
        #expect(evaluator.evaluate(apps: [app("Busy", cpu: 150)], pressure: .normal, at: start + 200, rules: rules).isEmpty)
        let fired = evaluator.evaluate(apps: [app("Busy", cpu: 150)], pressure: .normal, at: start + 301, rules: rules)
        #expect(fired.count == 1)
        #expect(fired.first?.appKey == "Busy")
        #expect(evaluator.attention.count == 1)
        // Still hot but inside the cooldown: no second alert, still listed as needing attention.
        #expect(evaluator.evaluate(apps: [app("Busy", cpu: 150)], pressure: .normal, at: start + 400, rules: rules).isEmpty)
        #expect(evaluator.attention.count == 1)
    }

    @Test func dippingBelowThresholdResetsTheTimer() {
        var evaluator = AlertEvaluator()
        let rules = AlertRules()
        let start = Date(timeIntervalSince1970: 1_000_000)
        _ = evaluator.evaluate(apps: [app("A", cpu: 120)], pressure: .normal, at: start, rules: rules)
        _ = evaluator.evaluate(apps: [app("A", cpu: 5)], pressure: .normal, at: start + 200, rules: rules)
        #expect(evaluator.evaluate(apps: [app("A", cpu: 120)], pressure: .normal, at: start + 301, rules: rules).isEmpty)
    }

    @Test func mutedAppsAndQuietHoursSuppressNotificationsButNotAttention() {
        var evaluator = AlertEvaluator()
        var rules = AlertRules()
        rules.cpuDuration = 0
        rules.mutedAppKeys = ["A"]
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(evaluator.evaluate(apps: [app("A", cpu: 200)], pressure: .normal, at: now, rules: rules).isEmpty)
        #expect(evaluator.attention.count == 1)
    }

    @Test func quietHoursCrossMidnight() {
        var rules = AlertRules()
        rules.quietHoursEnabled = true
        rules.quietStart = 22 * 60
        rules.quietEnd = 7 * 60
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let late = Date(timeIntervalSince1970: 23 * 3600)
        let early = Date(timeIntervalSince1970: 6 * 3600)
        let noon = Date(timeIntervalSince1970: 12 * 3600)
        #expect(rules.isQuiet(at: late, calendar: calendar))
        #expect(rules.isQuiet(at: early, calendar: calendar))
        #expect(!rules.isQuiet(at: noon, calendar: calendar))
    }

    @Test func lowStorageNeedsAttentionButSendsNoAlert() {
        var evaluator = AlertEvaluator()
        let now = Date(timeIntervalSince1970: 1_000_000)
        func check(free: UInt64) -> [PulseAlert] {
            evaluator.evaluate(apps: [], pressure: .normal, disk: DiskStats(free: free, total: 100), at: now, rules: AlertRules())
        }
        #expect(check(free: 10).isEmpty)
        #expect(evaluator.attention.map(\.kind) == [.lowStorage(isCritical: false)])
        #expect(check(free: 4).isEmpty)
        #expect(evaluator.attention.map(\.kind) == [.lowStorage(isCritical: true)])
        #expect(check(free: 12).isEmpty)
        #expect(evaluator.attention.isEmpty)
    }

    @Test func explainsCPUInCores() {
        #expect(AlertEvaluator.cpuDetail(95, minutes: 6, cores: 10) == "95% for 6 min.")
        #expect(AlertEvaluator.cpuDetail(248, minutes: 8, cores: 10) == "248% for 8 min, like 2.5 of this Mac's 10 cores.")
    }

    @Test func namesStartupScripts() {
        let file = URL(fileURLWithPath: "/Library/LaunchAgents/com.example.backup.plist")
        func item(_ arguments: [String]) -> StartupItem {
            StartupItemScanner.item(from: ["Label": "com.example.backup", "ProgramArguments": arguments], file: file, scope: .user)
        }
        #expect(item(["/bin/bash", "/opt/example/backup.sh"]).displayName == "backup.sh")
        #expect(item(["/bin/bash", "-c", "do something"]).displayName == "com.example.backup")
        // Another running bash isn't this item.
        #expect(item(["/bin/bash", "/opt/example/backup.sh"]).identifyingProgram == nil)
        #expect(item(["/opt/example/helper"]).identifyingProgram == "/opt/example/helper")
        #expect(item(["/opt/example/helper"]).displayName == "helper")
    }

    @Test func keepsPowerAxesShort() {
        #expect(PulseFormat.powerTick(0) == "0 W")
        #expect(PulseFormat.powerTick(10) == "10 W")
        #expect(PulseFormat.powerTick(2.5) == PulseFormat.power(2.5))
    }

    @Test func roundsDiskSpace() {
        let gigabyte: UInt64 = 1_073_741_824
        #expect(PulseFormat.space(142 * gigabyte + gigabyte / 3) == "142 GB")
        #expect(PulseFormat.space(42 * gigabyte + gigabyte * 2 / 5) == "42.4 GB")
        #expect(PulseFormat.space(1536 * gigabyte) == "1.5 TB")
    }

    @Test func criticalItemsComeFirst() {
        var evaluator = AlertEvaluator()
        var rules = AlertRules()
        rules.cpuDuration = 0
        rules.pressureDuration = 0
        _ = evaluator.evaluate(apps: [app("A", cpu: 200)], pressure: .critical, disk: DiskStats(free: 10, total: 100),
                               at: .now, rules: rules)
        #expect(evaluator.attention.map(\.kind) == [.memoryPressure(.critical), .sustainedCPU(appKey: "A"), .lowStorage(isCritical: false)])
    }

    @Test func memoryPressureAlertNamesLargestApps() {
        var evaluator = AlertEvaluator()
        var rules = AlertRules()
        rules.pressureDuration = 0
        let apps = [app("Small", cpu: 0, memory: 1), app("Huge", cpu: 0, memory: 9_000_000_000)]
        let fired = evaluator.evaluate(apps: apps, pressure: .critical, at: .now, rules: rules)
        #expect(fired.count == 1)
        #expect(fired.first?.item.detail.contains("Huge") == true)
    }
}

@Suite struct FormatTests {
    @Test func percentages() {
        #expect(PulseFormat.percent(0) == "0%")
        #expect(PulseFormat.percent(0.05) == "<0.1%")
        #expect(PulseFormat.percent(3.44) == "3.4%")
        #expect(PulseFormat.percent(249.6) == "250%")
    }

    @Test func durations() {
        #expect(PulseFormat.duration(45) == "45s")
        #expect(PulseFormat.duration(3 * 3600 + 5 * 60) == "3h 5m")
        #expect(PulseFormat.duration(2 * 86_400 + 4 * 3600) == "2d 4h")
    }
}

@Suite struct ProcessDetailsTests {
    @Test func namesChromiumAndElectronHelpers() {
        #expect(ProcessDetails.describe(arguments: ["Helper", "--type=renderer", "--lang=en"], isInAppBundle: true) == "Renderer")
        #expect(ProcessDetails.describe(arguments: ["Helper", "--type=renderer", "--extension-process"], isInAppBundle: true) == "Extension")
        #expect(ProcessDetails.describe(arguments: ["Helper", "--type=gpu-process"], isInAppBundle: true) == "GPU")
        #expect(ProcessDetails.describe(arguments: ["Helper", "--type=utility", "--utility-sub-type=network.mojom.NetworkService"],
                                        isInAppBundle: true) == "Network")
        #expect(ProcessDetails.describe(arguments: ["Helper", "--type=utility", "--utility-sub-type=foo.mojom.ThingService"],
                                        isInAppBundle: true) == "Thing")
        #expect(ProcessDetails.describe(arguments: ["/Applications/Mail.app/Contents/MacOS/Mail"], isInAppBundle: true) == nil)
    }

    @Test func summarisesCommands() {
        #expect(ProcessDetails.describe(arguments: ["node", "/p/node_modules/vite/bin/vite.js", "dev", "--port", "3000"],
                                        isInAppBundle: false) == "node vite dev")
        #expect(ProcessDetails.describe(arguments: ["/usr/local/bin/node", "/usr/local/lib/node_modules/npm/bin/npm-cli.js", "run", "dev"],
                                        isInAppBundle: false) == "node npm run dev")
        #expect(ProcessDetails.describe(arguments: ["python3", "-m", "http.server", "8000"], isInAppBundle: false) == "python3 http.server")
        #expect(ProcessDetails.describe(arguments: ["cargo", "build", "--release"], isInAppBundle: false) == "cargo build")
        #expect(ProcessDetails.describe(arguments: ["-zsh"], isInAppBundle: false) == nil)
        #expect(ProcessDetails.describe(arguments: ["T3 Helper", "/App.app/Contents/Resources/server/index.js"], isInAppBundle: true) == "server")
    }

    @Test func neverShowsValuesThatCouldBeSecrets() {
        #expect(ProcessDetails.describe(arguments: ["tool", "login", "sk-abcdefghijklmnopqrstuvwxyz0123"], isInAppBundle: false) == "tool login")
        #expect(ProcessDetails.describe(arguments: ["tool", "TOKEN=abc"], isInAppBundle: false) == nil)
        #expect(ProcessDetails.describe(arguments: ["tool", "/Users/me/secret.txt"], isInAppBundle: false) == nil)
    }

    @Test func parsesKernelArgumentLayout() {
        var bytes: [UInt8] = []
        withUnsafeBytes(of: Int32(2)) { bytes += $0 }
        bytes += Array("/bin/tool".utf8) + [0, 0, 0] + Array("tool".utf8) + [0] + Array("run".utf8) + [0] + Array("HOME=/x".utf8) + [0]
        let parsed = bytes.withUnsafeBytes { ProcessDetails.parseArguments($0) }
        #expect(parsed == ["tool", "run"])
    }

    @Test func readsOwnArguments() {
        #expect(ProcessDetails.arguments(of: getpid())?.isEmpty == false)
    }
}

@Suite struct SystemHelperTests {
    @Test func namesWebKitAndMacOSHelpers() {
        let xpc = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
        #expect(ProcessDetails.systemHelper(name: "com.apple.WebKit.GPU", path: xpc + "com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU", forApp: true) == "Web graphics and media")
        #expect(ProcessDetails.systemHelper(name: "com.apple.WebKit.Networking", path: nil, forApp: true) == "Web networking")
        #expect(ProcessDetails.systemHelper(name: "com.apple.WebKit.WebContent", path: nil, forApp: true) == "Web page")
        #expect(ProcessDetails.systemHelper(name: "com.apple.audio.SandboxHelper", path: nil, forApp: true) == "macOS audio helper")
    }

    @Test func callsOtherXPCServicesForAnAppMacOSHelpers() {
        let path = "/System/Library/PrivateFrameworks/CascadeSets.framework/Versions/A/XPCServices/SetStoreUpdateService.xpc/Contents/MacOS/SetStoreUpdateService"
        #expect(ProcessDetails.systemHelper(name: "SetStoreUpdateService", path: path, forApp: true) == "macOS helper")
        // Running for macOS itself, or not an XPC service: the name is all there is.
        #expect(ProcessDetails.systemHelper(name: "SetStoreUpdateService", path: path, forApp: false) == nil)
        #expect(ProcessDetails.systemHelper(name: "mds", path: "/System/Library/Frameworks/CoreServices.framework/Versions/A/Support/mds", forApp: true) == nil)
    }
}

@Suite struct PowerMeterTests {
    @Test func averagesBetweenMeterRefreshes() {
        // 56 readings totalling 1,086,147 mW-readings: 19.4 W, even though the latest instant reading is 13.2 W.
        let watts = PowerMeter.watts(total: 4_437_544_194, count: 462_133, instant: 13_198,
                                     lastTotal: 4_436_458_047, lastCount: 462_077, lastWatts: 27.5)
        #expect(abs((watts ?? 0) - 19.395) < 0.01)
    }

    @Test func keepsTheLastAverageUntilTheMeterRefreshes() {
        #expect(PowerMeter.watts(total: 10, count: 5, instant: 9000, lastTotal: 10, lastCount: 5, lastWatts: 7) == 7)
    }

    @Test func startsFromTheInstantReading() {
        #expect(PowerMeter.watts(total: 10, count: 5, instant: 9000, lastTotal: nil, lastCount: nil, lastWatts: nil) == 9)
    }
}

@Suite struct EnergyCounterTests {
    /// Virtual Macs, such as GitHub's runners, have no energy counter: it stays at zero there.
    static var isVirtualMac: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.hv_vmm_present", &value, &size, nil, 0) == 0 && value == 1
    }

    @Test(.disabled(if: isVirtualMac, "Virtual Macs report no energy use"))
    func countsEnergyForBusyWork() throws {
        // Earlier builds read ri_billed_energy, which stays at zero for ordinary work.
        let before = try #require(ProcessEnumerator.usage(of: getpid()))
        let end = Date().addingTimeInterval(0.3)
        var spin = 0.0
        while Date() < end { spin += sin(spin) + 1 }
        #expect(spin > 0)
        let after = try #require(ProcessEnumerator.usage(of: getpid()))
        #expect(after.energy > before.energy)
    }
}

/// Socket tests run one after the other: one opens a socket that the other must not see.
@Suite(.serialized) struct SocketTests {
    @Test func testProcessHasNoInternetSockets() {
        #expect(PrivacyInspector.socketSummary().internet == 0)
    }


    @Test func reportsRemoteAddressOfOwnSockets() throws {
        // Connecting a UDP socket sends nothing; it only records the remote address.
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(9).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        try #require(connected == 0)
        let connections = PrivacyInspector.connections()
        #expect(connections.contains(PrivacyInspector.Connection(transport: "UDP", remote: "127.0.0.1:9")))
    }
}


@Suite struct BrowserSitesTests {
    /// The golden file in orivdev/kit (spec/web-processes-v1.json), byte for byte what Oriv Browser
    /// writes. Installed versions of both apps depend on it; don't change it here alone.
    @Test func readsTheSharedGoldenFile() throws {
        let golden = #"{"processes":[{"pid":7,"sites":["apple.com","swift.org"]},{"pid":42,"sites":["github.com"]}],"version":1}"#
        #expect(BrowserSites.parse(Data(golden.utf8)) == [7: ["apple.com", "swift.org"], 42: ["github.com"]])
    }

    @Test func readsTheListOrivWrites() throws {
        let data = Data(#"{"processes":[{"pid":42,"sites":["github.com","youtube.com"]},{"pid":7,"sites":["apple.com"]}],"version":1}"#.utf8)
        let sites = try #require(BrowserSites.parse(data))
        #expect(sites == [42: ["github.com", "youtube.com"], 7: ["apple.com"]])
    }

    @Test func refusesAnythingButHostNames() throws {
        let data = Data(#"{"version":1,"processes":[{"pid":1,"sites":["ok.example","<b>bold</b>","a b","x/y",""]},{"pid":-3,"sites":["neg.example"]}]}"#.utf8)
        #expect(try #require(BrowserSites.parse(data)) == [1: ["ok.example"]])
        #expect(BrowserSites.parse(Data(#"{"version":2,"processes":[]}"#.utf8)) == nil)
        #expect(BrowserSites.parse(Data("not json".utf8)) == nil)
    }

    @Test func labelsShowTwoSitesAndACount() {
        #expect(BrowserSites.label(["github.com"]) == "github.com")
        #expect(BrowserSites.label(["a.com", "b.com"]) == "a.com, b.com")
        #expect(BrowserSites.label(["a.com", "b.com", "c.com", "d.com"]) == "a.com, b.com +2")
    }

    @Test func explainsProcessesTheBrowserLeavesOut() {
        let shared: [Int32: [String]] = [42: ["github.com"]]
        #expect(BrowserSites.detail(pid: 42, shared: shared) == "github.com")
        #expect(BrowserSites.detail(pid: 7, shared: shared) == "No website: start page, private tab or spare")
        #expect(BrowserSites.detail(pid: 7, shared: [:]) == "No website: start page, private tab or spare")
        // Browsers that share nothing (Safari) keep the generic "Web page".
        #expect(BrowserSites.detail(pid: 7, shared: nil) == nil)
    }

    @Test func readsFromTheAppsContainerAndNoticesChanges() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-sites-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("Library/Containers/dev.example.browser/" + BrowserSites.relativePath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var reader = BrowserSites(home: home.path)
        #expect(reader.sites(forBundleID: "dev.example.browser") == nil)
        try Data(#"{"version":1,"processes":[{"pid":5,"sites":["one.example"]}]}"#.utf8).write(to: file)
        #expect(reader.sites(forBundleID: "dev.example.browser") == [5: ["one.example"]])
        try Data(#"{"version":1,"processes":[{"pid":5,"sites":["two.example"]}]}"#.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: file.path)
        #expect(reader.sites(forBundleID: "dev.example.browser") == [5: ["two.example"]])
        #expect(reader.sites(forBundleID: "../dev.example.browser") == nil)
        try FileManager.default.removeItem(at: file)
        #expect(reader.sites(forBundleID: "dev.example.browser") == nil)
    }
}
