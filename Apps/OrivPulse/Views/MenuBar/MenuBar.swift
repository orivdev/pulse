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
            switch model.settings.menuBarDisplay {
            case .iconOnly: Text("\(Image("MenuBarIcon"))")
            case .cpu: Text("\(Image("MenuBarIcon")) \(cpu)")
            case .memory: Text("\(Image("MenuBarIcon")) \(memory)")
            case .cpuAndMemory: Text("\(Image("MenuBarIcon")) \(cpu)  \(memory)")
            }
        }
        .monospacedDigit()
        .onAppear { model.openWindowAction = { id in openWindow(id: id) } }
        .accessibilityLabel("Oriv Pulse: CPU \(cpu), memory \(memory)")
    }
}

/// The dropdown: status, gauges, top apps with one-click quit, and shortcuts.
struct MenuBarPanel: View {
    @Environment(PulseModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let system = model.snapshot.system
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            HStack(spacing: PulseSpacing.small) {
                Image("MenuBarIcon").foregroundStyle(PulseColor.brand)
                Text("Oriv Pulse").font(PulseType.headline)
                Spacer()
                if let first = model.attention.first {
                    StatusBadge(.elevated, text: first.kind == .memoryPressure(.critical) ? "Memory critical" : "Needs attention")
                } else {
                    StatusBadge(StatusLevel(pressure: system.memory.pressure),
                                text: system.memory.pressure == .normal ? "All good" : nil)
                }
            }

            HStack(spacing: PulseSpacing.large) {
                GaugeRing(fraction: system.cpu.total / 100, color: MetricKind.cpu.color,
                          label: PulseFormat.percent(system.cpu.total), caption: "CPU")
                    .frame(width: 70, height: 70)
                GaugeRing(fraction: system.memory.usedFraction, color: MetricKind.memory.color,
                          label: PulseFormat.percent(system.memory.usedFraction * 100), caption: "Memory")
                    .frame(width: 70, height: 70)
                VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                    fact("Used", PulseFormat.bytes(system.memory.used))
                    fact("Pressure", system.memory.pressure.label)
                    fact("Network", "↓ \(PulseFormat.rate(system.networkInRate))")
                    fact("", "↑ \(PulseFormat.rate(system.networkOutRate))")
                }
            }
            .frame(maxWidth: .infinity)

            if let item = model.attention.first {
                AttentionRow(item: item)
                    .padding(PulseSpacing.small)
                    .background(StatusLevel.elevated.color.opacity(0.1), in: RoundedRectangle(cornerRadius: PulseRadius.tile))
            }

            VStack(alignment: .leading, spacing: PulseSpacing.xs) {
                Text("Top apps").font(PulseType.sectionLabel).foregroundStyle(.secondary)
                ForEach(model.snapshot.apps.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(5)) { app in
                    MenuBarAppRow(app: app)
                }
            }

            Divider()

            HStack {
                Button("Open Oriv Pulse") { model.openMainWindow() }
                    .buttonStyle(.glassProminent)
                Spacer()
                Button("Settings", systemImage: "gearshape") {
                    NSApp.activate()
                    openSettings()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .help("Settings")
                Button("Quit Oriv Pulse", systemImage: "power") { model.quitPulse() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .help("Quit Oriv Pulse (monitoring stops)")
            }
        }
        .padding(PulseSpacing.large)
        .frame(width: PulseLayout.menuBarPanelWidth)
        .quitConfirmation()
        .onAppear { model.setVisible(true, surface: "menu") }
        .onDisappear { model.setVisible(false, surface: "menu") }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(spacing: PulseSpacing.xs) {
            Text(title).font(PulseType.caption).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
            Text(value).font(PulseType.caption).monospacedDigit().lineLimit(1)
        }
    }
}

private struct MenuBarAppRow: View {
    @Environment(PulseModel.self) private var model
    @State private var hovering = false
    let app: AppSample

    var body: some View {
        HStack(spacing: PulseSpacing.small) {
            AppIconView(bundlePath: app.bundlePath, kind: app.kind, size: 18)
            Text(app.name).font(PulseType.body).lineLimit(1)
            Spacer()
            Text(PulseFormat.percent(app.cpuPercent)).font(PulseType.metricInline).frame(width: 46, alignment: .trailing)
            Text(PulseFormat.bytes(app.memoryBytes)).font(PulseType.metricInline).foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Button {
                // Graceful quit only: the app can still ask to save. Force Quit lives in the main window.
                let outcome = ProcessActions.quit(app: app, processes: model.processes(of: app), force: false)
                model.show(Toast(message: outcome.message, isError: !outcome.succeeded))
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.borderless)
            .disabled(!app.isControllable)
            .opacity(hovering && app.isControllable ? 1 : 0)
            .help("Quit \(app.name)")
            .accessibilityLabel("Quit \(app.name)")
        }
        .padding(.vertical, PulseSpacing.xxs)
        .padding(.horizontal, PulseSpacing.xs)
        .background(hovering ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: PulseRadius.badge))
        .onHover { hovering = $0 }
    }
}
