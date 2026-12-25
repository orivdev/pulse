import AppKit
import PulseCore
import PulseDesign
import SwiftUI

/// The status item: the Pulse glyph plus live numbers, in monospaced digits so it doesn't jitter.
struct MenuBarLabel: View {
    let model: PulseModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let reading = model.menuBarReading
        let cpu = PulseFormat.wholePercent(reading.cpu)
        let memory = "\(Int(reading.memoryFraction * 100))%"
        Group {
            if model.isMonitoringPaused {
                Text("\(Image("MenuBarIcon")) \(Image(systemName: "pause.fill"))")
            } else { switch model.settings.menuBarDisplay {
            case .stacked: Text("\(Image("MenuBarIcon")) \(Image(nsImage: StackedReading.image(cpu: cpu, memory: memory)))")
            case .iconOnly: Text("\(Image("MenuBarIcon"))")
            case .cpu: Text("\(Image("MenuBarIcon")) \(cpu)")
            case .memory: Text("\(Image("MenuBarIcon")) \(memory)")
            case .cpuAndMemory: Text("\(Image("MenuBarIcon")) \(cpu)  \(memory)")
            case .cpuGraph: Text("\(Image("MenuBarIcon")) \(Image(nsImage: MenuBarGraph.image(model.menuBarGraph)))")
            } }
        }
        .monospacedDigit()
        .onAppear { model.openWindowAction = { id in openWindow(id: id) } }
        .accessibilityLabel(model.isMonitoringPaused ? "Oriv Pulse: monitoring paused" : "Oriv Pulse: CPU \(cpu), memory \(memory)")
    }
}

/// The dropdown: status, live vitals, top apps with one-click access, and shortcuts.
/// Content sits on the system's glass panel, so controls here use standard (non-glass) styles.
struct MenuBarPanel: View {
    @Environment(PulseModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @AppStorage("menuRankMetric") private var metric: RankMetric = .cpu

    var body: some View {
        let system = model.snapshot.system
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            header(system)
            if model.isMonitoringPaused { pausedNotice }
            vitals(system)
            if let item = model.attention.first {
                AttentionRow(item: item)
                    .padding(PulseSpacing.small)
                    .background(StatusLevel(item).color.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
            }
            VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                HStack {
                    Text("Top apps").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Rank by", selection: $metric) {
                        ForEach(RankMetric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
                MenuBarAppList(metric: metric)
            }
            Divider()
            footer
        }
        .padding(PulseSpacing.large)
        .frame(width: PulseLayout.menuBarPanelWidth)
        .quitConfirmation()
        .overlay(alignment: .bottom) { ToastView() }
        .onAppear { model.setVisible(true, surface: "menu") }
        .onDisappear { model.setVisible(false, surface: "menu") }
    }

    private func header(_ system: SystemStats) -> some View {
        HStack(spacing: PulseSpacing.small) {
            Image("MenuBarIcon").foregroundStyle(PulseColor.brand)
            Text("Oriv Pulse").font(PulseType.headline)
            Spacer()
            if model.isMonitoringPaused {
                Label("Paused", systemImage: "pause.circle").font(PulseType.caption).foregroundStyle(.secondary)
            } else if let first = model.attention.first {
                StatusBadge(StatusLevel(first), text: badgeText(first))
            } else if system.memory.pressure != .normal {
                StatusBadge(StatusLevel(pressure: system.memory.pressure), text: "Memory \(system.memory.pressure.label.lowercased())")
            } else {
                Label("All good", systemImage: StatusLevel.normal.symbol)
                    .font(PulseType.caption)
                    .foregroundStyle(.secondary)
                    .symbolRenderingMode(.hierarchical)
            }
        }
    }

    private func badgeText(_ item: AttentionItem) -> String {
        switch item.kind {
        case .memoryPressure(.critical): "Memory critical"
        case .lowStorage: item.title
        default: "Needs attention"
        }
    }

    private var pausedNotice: some View {
        HStack {
            if let until = model.monitoringPausedUntil, until != .distantFuture {
                Text("Paused until \(until.formatted(date: .omitted, time: .shortened)). These are the last readings.")
            } else {
                Text("Monitoring is paused. These are the last readings.")
            }
            Spacer()
            Button("Resume") { model.resumeMonitoring() }.controlSize(.small)
        }
        .font(PulseType.detail).foregroundStyle(.secondary)
    }

    private func vitals(_ system: SystemStats) -> some View {
        let recent = model.live.suffix(60).map(\.cpu)
        return VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            HStack(alignment: .center, spacing: PulseSpacing.medium) {
                VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                    Text("CPU").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                    Text(PulseFormat.percent(system.cpu.total)).font(PulseType.metricMedium)
                }
                .frame(width: 64, alignment: .leading)
                Sparkline(values: recent, color: MetricKind.cpu.color,
                          maximum: Sparkline.scale(for: recent, floor: 30, ceiling: 100))
                    .frame(height: 30)
                VStack(alignment: .trailing, spacing: PulseSpacing.xxs) {
                    Text("User \(PulseFormat.percent(system.cpu.user))")
                    Text("System \(PulseFormat.percent(system.cpu.system))")
                }
                .font(PulseType.caption).foregroundStyle(.secondary).monospacedDigit()
                .fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("CPU")
            .accessibilityValue(PulseFormat.percent(system.cpu.total))

            VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Memory").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .leading)
                    Text("\(PulseFormat.bytes(system.memory.used)) of \(PulseFormat.bytes(system.memory.total))")
                        .font(PulseType.bodyEmphasized).monospacedDigit()
                    Spacer()
                    Text("Pressure \(system.memory.pressure.label.lowercased())")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                }
                MemoryCompositionBar(memory: system.memory)
            }
            .accessibilityElement(children: .combine)

            Text(telemetry(system))
                .font(PulseType.caption).foregroundStyle(.secondary).monospacedDigit()
                .lineLimit(1)
        }
    }

    private func telemetry(_ system: SystemStats) -> String {
        var parts = ["↓ \(PulseFormat.rate(system.networkInRate))  ↑ \(PulseFormat.rate(system.networkOutRate))"]
        if let battery = system.battery {
            parts.append("Battery \(Int((battery.level * 100).rounded()))%\(battery.isCharging ? " charging" : "")")
        }
        if let power = system.power { parts.append(PulseFormat.power(power)) }
        // Temperature only earns space when it's worth knowing about.
        if system.thermal != .nominal { parts.append("Thermal \(system.thermal.label.lowercased())") }
        return parts.joined(separator: "  ·  ")
    }

    private var footer: some View {
        HStack(spacing: PulseSpacing.small) {
            Button("Open Oriv Pulse") { model.openMainWindow() }
                .buttonStyle(.borderedProminent)
                .tint(PulseColor.brand)
                .keyboardShortcut(.defaultAction)
            Spacer()
            Button("Settings", systemImage: "gearshape") {
                NSApp.activate()
                openSettings()
            }
            .labelStyle(.iconOnly)
            .help("Settings")
            Menu {
                Button("Settings…") {
                    NSApp.activate()
                    openSettings()
                }
                PauseMonitoringMenu(model: model)
                Divider()
                Button("Quit Oriv Pulse") { model.quitPulse() }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .buttonStyle(.bordered)
    }
}

/// The top apps. While the pointer is over the list its order is frozen, so a reshuffle can't
/// put a different app under the cursor; values keep updating.
private struct MenuBarAppList: View {
    @Environment(PulseModel.self) private var model
    let metric: RankMetric
    @State private var frozenOrder: [String]?

    var body: some View {
        let apps = model.snapshot.apps
        let shown: [AppSample] = if let frozenOrder {
            frozenOrder.compactMap { key in apps.first { $0.key == key } }
        } else {
            metric.top(apps, limit: 5)
        }
        VStack(spacing: PulseSpacing.xxs) {
            ForEach(shown) { app in
                MenuBarAppRow(app: app, metric: metric)
            }
        }
        .onHover { inside in frozenOrder = inside ? shown.map(\.key) : nil }
        .onChange(of: metric) { frozenOrder = nil }
    }
}

private struct MenuBarAppRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    @State private var confirming = false
    let app: AppSample
    let metric: RankMetric

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            AppIconView(bundlePath: app.bundlePath, kind: app.kind, size: 18)
            Text(app.name).font(PulseType.body).lineLimit(1)
            Spacer(minLength: PulseSpacing.small)
            if confirming {
                Button("Quit") { quit() }
                    .buttonStyle(.borderedProminent)
                    .tint(StatusLevel.critical.color)
                    .controlSize(.small)
                    .help("Click again to quit \(app.name)")
                Button("Cancel", systemImage: "xmark") { confirming = false }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            } else {
                Text(metric.format(app)).font(PulseType.metricInline).frame(width: 60, alignment: .trailing)
                Text(metric == .memory ? PulseFormat.percent(app.cpuPercent) : PulseFormat.bytes(app.memoryBytes))
                    .font(PulseType.metricInline).foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
                Button {
                    confirming = true
                } label: {
                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.borderless)
                .disabled(!app.isControllable)
                .opacity(hovering && app.isControllable ? 1 : 0)
                .help("Quit \(app.name)")
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, PulseSpacing.xxs + 1)
        .padding(.horizontal, PulseSpacing.xs)
        .background(hovering ? Color.primary.opacity(0.06) : .clear,
                    in: RoundedRectangle(cornerRadius: PulseRadius.badge, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if !confirming { model.showApp(app.key) } }
        .task(id: confirming) {
            // The confirmation expires after a few seconds.
            guard confirming else { return }
            try? await Task.sleep(for: .seconds(4))
            confirming = false
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue("\(metric.title) \(metric.format(app))")
        .accessibilityHint("Opens the app in Oriv Pulse")
        .accessibilityAction { model.showApp(app.key) }
        .accessibilityAction(named: "Quit") { if app.isControllable { model.requestQuit(.app(app)) } }
    }

    private func quit() {
        confirming = false
        // Graceful quit only: the app can still ask to save. Force Quit lives in the main window.
        let outcome = ProcessActions.quit(app: app, processes: model.processes(of: app), force: false)
        model.show(Toast(message: outcome.message, isError: !outcome.succeeded))
    }
}

/// A tiny bar graph of recent CPU for the menu bar. Drawn as a template image, so macOS tints it
/// to match the menu bar in light, dark and tinted appearances.
enum MenuBarGraph {
    static let size = NSSize(width: 31, height: 15)
    /// Shown in the Settings preview before any readings exist.
    static let sample: [Double] = [12, 18, 15, 30, 55, 42, 25, 20, 35, 60, 48, 30, 22, 18, 26]

    static func image(_ values: [Double]) -> NSImage {
        let count = PulseModel.menuBarGraphLength
        let image = NSImage(size: size, flipped: false) { rect in
            // A faint track so the graph's extent is visible even when the Mac is idle.
            NSColor.black.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0, dy: 1), xRadius: 2.5, yRadius: 2.5).fill()
            NSColor.black.setFill()
            let inner = rect.insetBy(dx: 1.5, dy: 2.5)
            let slot = inner.width / CGFloat(count)
            for (index, value) in values.suffix(count).enumerated() {
                let offset = count - min(values.count, count) + index
                let height = max(1, inner.height * CGFloat(min(max(value, 0), 100) / 100))
                NSBezierPath(rect: NSRect(x: inner.minX + CGFloat(offset) * slot, y: inner.minY,
                                          width: max(slot - 0.6, 0.8), height: height)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// CPU over memory in two short lines, for menu bars with little room (such as beside a notch).
/// A template image of fixed width, so changing digits never shift other menu bar items.
enum StackedReading {
    static let size = NSSize(width: 43, height: 20)

    static func image(cpu: String, memory: String) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            draw("CPU", cpu, y: 0, in: rect)
            draw("MEM", memory, y: 10, in: rect)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw(_ title: String, _ value: String, y: CGFloat, in rect: NSRect) {
        let label = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 7.5, weight: .semibold), .foregroundColor: NSColor.black.withAlphaComponent(0.75),
        ])
        let number = NSAttributedString(string: value, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.black,
        ])
        label.draw(at: NSPoint(x: 0, y: y + 1.2))
        number.draw(at: NSPoint(x: rect.maxX - number.size().width, y: y - 0.5))
    }
}
