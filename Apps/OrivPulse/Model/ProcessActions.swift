import AppKit
import PulseCore

/// Quit and Force Quit. Graceful quit lets apps ask to save work; force quit ends them immediately.
@MainActor
enum ProcessActions {
    struct Outcome {
        let succeeded: Bool
        let message: String
    }

    static func quit(app: AppSample, processes: [ProcessSample], force: Bool) -> Outcome {
        guard app.isControllable else {
            return Outcome(succeeded: false, message: app.restriction.explanation ?? "\(app.name) can't be quit.")
        }
        let verb = force ? "Force quit" : "Asked to quit"

        // Prefer AppKit for real apps: it behaves exactly like quitting from the Dock.
        var handledByAppKit = false
        if app.bundleID != nil || app.bundlePath != nil {
            // Match by bundle ID (covers every copy grouped under this app), falling back to the path.
            let running = NSWorkspace.shared.runningApplications.filter { instance in
                guard instance.processIdentifier != getpid() else { return false }
                if let bundleID = app.bundleID { return instance.bundleIdentifier == bundleID }
                return instance.bundleURL?.standardizedFileURL.path == app.bundlePath
            }
            for instance in running {
                let sent = force ? instance.forceTerminate() : instance.terminate()
                handledByAppKit = handledByAppKit || sent
            }
        }

        // Helpers and command-line tools have no AppKit handle: signal them directly.
        // For a graceful quit of a real app, its helpers exit on their own.
        var failures: [String] = []
        if force || !handledByAppKit {
            for process in processes where process.restriction == .none {
                do {
                    try ProcessGuard.signal(process.key, force: force)
                } catch {
                    if error != .notRunning { failures.append(process.name) }
                }
            }
        }

        if failures.isEmpty {
            return Outcome(succeeded: true, message: "\(verb) \(app.name).")
        }
        return Outcome(succeeded: false, message: "\(app.name): couldn't quit \(failures.count) process(es).")
    }

    static func quit(processes: [ProcessSample], force: Bool) -> Outcome {
        let allowed = processes.filter { $0.restriction == .none }
        guard !allowed.isEmpty else {
            let reason = processes.first?.restriction.explanation ?? "These processes can't be quit."
            return Outcome(succeeded: false, message: reason)
        }
        var quitCount = 0
        var lastError: String?
        for process in allowed {
            if !force, let app = NSRunningApplication(processIdentifier: process.pid),
               ProcessGuard.isRunning(process.key) {
                if app.terminate() { quitCount += 1 }
                continue
            }
            do {
                try ProcessGuard.signal(process.key, force: force)
                quitCount += 1
            } catch {
                lastError = error.localizedDescription
            }
        }
        let skipped = processes.count - allowed.count
        var message = force ? "Force quit \(quitCount) of \(processes.count)." : "Asked \(quitCount) of \(processes.count) to quit."
        if processes.count == 1, quitCount == 1 {
            message = force ? "Force quit \(processes[0].name)." : "Asked \(processes[0].name) to quit."
        }
        if skipped > 0 { message += " \(skipped) protected process(es) skipped." }
        if let lastError, quitCount == 0 { return Outcome(succeeded: false, message: lastError) }
        return Outcome(succeeded: quitCount > 0, message: message)
    }
}
