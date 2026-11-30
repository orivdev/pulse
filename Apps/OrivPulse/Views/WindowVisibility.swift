import AppKit
import SwiftUI

/// Reports whether the hosting window is actually on screen (not closed, minimised or fully covered),
/// so Pulse only redraws what someone can see.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }

    static func dismantleNSView(_ view: ReaderView, coordinator: ()) {
        view.report(false)
    }

    final class ReaderView: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var lastReported: Bool?

        /// Observers are removed when the view leaves its window (dismantling always does that first).
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else {
                report(false)
                return
            }
            let names: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
                NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
            ]
            for name in names {
                let isClose = name == NSWindow.willCloseNotification
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if isClose {
                            self.report(false)
                        } else {
                            self.evaluate()
                        }
                    }
                })
            }
            evaluate()
        }

        private func evaluate() {
            guard let window else { return report(false) }
            report(window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
        }

        func report(_ visible: Bool) {
            guard lastReported != visible else { return }
            lastReported = visible
            onChange?(visible)
        }
    }
}
