import PulseCore
import PulseDesign
import SwiftUI

struct RootView: View {
    @Environment(PulseModel.self) private var model
    @Environment(PulseSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow
    @State private var showOnboarding = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.section) {
                ForEach(SidebarItem.allCases) { item in
                    Label(item.title, systemImage: item.symbol)
                        .badge(item == .optimise && !model.attention.isEmpty ? model.attention.count : 0)
                        .tag(item)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: PulseLayout.sidebarWidth, max: 280)
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
        } detail: {
            switch model.section ?? .overview {
            case .overview: OverviewView()
            case .apps: AppsView()
            case .processes: ProcessesView()
            case .history: HistoryView()
            case .optimise: OptimiseView()
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .background { WindowVisibilityReader { model.setVisible($0, surface: "main") } }
        .quitConfirmation()
        .overlay(alignment: .bottom) { ToastView() }
        .sheet(isPresented: $showOnboarding) { OnboardingView() }
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            model.openWindowAction = { id in openWindow(id: id) }
            // Snapshot runs render onboarding on its own, so the sheet would only cover the screens.
            if !settings.hasCompletedOnboarding, !OrivPulseApp.isSnapshotRun { showOnboarding = true }
        }
        .onDisappear {
            if settings.hideDockIconWhenClosed { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

/// Always-visible live summary at the bottom of the sidebar, plus Pulse's own cost.
private struct SidebarFooter: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        let system = model.snapshot.system
        VStack(alignment: .leading, spacing: PulseSpacing.small) {
            footerRow(.cpu, value: PulseFormat.percent(system.cpu.total), fraction: system.cpu.total / 100)
            footerRow(.memory, value: PulseFormat.percent(system.memory.usedFraction * 100),
                      fraction: system.memory.usedFraction)
            if let own = model.ownUsage {
                Text("Pulse uses \(PulseFormat.percent(own.cpuPercent)) CPU · \(PulseFormat.bytes(own.memoryBytes))")
                    .font(PulseType.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .help("Oriv Pulse's own cost, measured the same way as every other app.")
            }
        }
        .padding(.horizontal, PulseSpacing.large)
        .padding(.vertical, PulseSpacing.medium)
    }

    private func footerRow(_ kind: MetricKind, value: String, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xs) {
            HStack {
                Text(kind.title).font(PulseType.caption).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(PulseType.caption.weight(.medium)).monospacedDigit()
            }
            UsageBar(fraction: fraction, color: kind.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue(value)
    }
}

/// Transient feedback after an action, floating on glass at the bottom of the window.
private struct ToastView: View {
    @Environment(PulseModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                Label(toast.message, systemImage: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(PulseType.bodyEmphasized)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(toast.isError ? StatusLevel.critical.color : .primary)
                    .padding(.horizontal, PulseSpacing.large)
                    .padding(.vertical, PulseSpacing.small + 2)
                    .pulseGlass(in: Capsule(), interactive: false)
                    .padding(.bottom, PulseSpacing.xl)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(PulseMotion.adaptive(reduceMotion, PulseMotion.spring), value: model.toast)
    }
}

// MARK: Quit confirmation

private struct QuitConfirmation: ViewModifier {
    @Environment(PulseModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content.alert(model.quitTarget?.title ?? "", isPresented: Binding(
            get: { model.quitTarget != nil },
            set: { if !$0 { model.quitTarget = nil } }
        ), presenting: model.quitTarget) { target in
            Button("Quit") { model.perform(target, force: false) }
                .keyboardShortcut(.defaultAction)
            Button("Force Quit", role: .destructive) { model.perform(target, force: true) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Quit asks the app to close and lets it save your work. Force Quit ends it immediately; unsaved changes will be lost.")
        }
    }
}

extension View {
    func quitConfirmation() -> some View { modifier(QuitConfirmation()) }
}

// MARK: Shared row pieces

/// Table cells and menus don't reliably inherit SwiftUI's environment on macOS,
/// so row-level views take what they need explicitly.
struct AppIconView: View {
    let bundlePath: String?
    let kind: ProcessKind
    var size: CGFloat = PulseLayout.appIconSize
    /// Icons can differ between light and dark appearance (macOS 26 dark and tinted icons).
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let image = IconCache.shared.icon(forBundle: bundlePath, size: size, isDark: colorScheme == .dark) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: kind == .system ? "gearshape.2" : "terminal")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.14)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct RestrictionBadge: View {
    let restriction: ControlRestriction

    var body: some View {
        if let explanation = restriction.explanation, restriction != .isSelf {
            Image(systemName: "lock.fill")
                .font(PulseType.badge)
                .foregroundStyle(.tertiary)
                .help(explanation)
                .accessibilityLabel(explanation)
        }
    }
}
