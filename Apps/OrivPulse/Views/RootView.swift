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
                // Grouped so other devices can appear as sibling groups later.
                Section("This Mac") {
                    ForEach(SidebarItem.allCases) { item in
                        Label(item.title, systemImage: item.symbol)
                            .badge(item == .insights ? model.noticeCount : 0)
                            .tag(item)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: PulseLayout.sidebarWidth, max: 280)
            .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
        } detail: {
            switch model.section ?? .overview {
            case .overview: OverviewView()
            case .activity: ActivityView()
            case .power: PowerView()
            case .history: HistoryView()
            case .insights: InsightsView()
            case .storage: StorageView()
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .isNarrower(than: PulseLayout.inspectorBreakpoint, $model.isWindowNarrow)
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

/// Pulse's own cost, always visible and measured the same way as every other app.
private struct SidebarFooter: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        if model.isMonitoringPaused {
            Button("Monitoring paused. Resume", systemImage: "play.fill") { model.resumeMonitoring() }
                .buttonStyle(.link)
                .font(PulseType.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PulseSpacing.large)
                .padding(.vertical, PulseSpacing.medium)
        } else if let own = model.ownUsage {
            Label {
                Text("Pulse · \(PulseFormat.percent(own.cpuPercent)) CPU · \(PulseFormat.bytes(own.memoryBytes))")
                    .monospacedDigit()
            } icon: {
                Image("MenuBarIcon").foregroundStyle(PulseColor.brand)
            }
            .font(PulseType.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PulseSpacing.large)
            .padding(.vertical, PulseSpacing.medium)
            .help("Oriv Pulse's own CPU and memory use, measured the same way as every other app.")
        }
    }
}

/// Activity: apps with their helpers grouped, or every process.
struct ActivityView: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        switch model.activityMode {
        case .apps: AppsView()
        case .processes: ProcessesView()
        }
    }
}

/// The Apps | Processes switch, shared by both Activity toolbars.
struct ActivityModePicker: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("View", selection: $model.activityMode) {
            ForEach(ActivityMode.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .help("Show apps, or every process")
    }
}

/// Transient feedback after an action, floating on glass at the bottom of the window.
struct ToastView: View {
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
                    // Sits above the floating selection bar when one is showing.
                    .padding(.bottom, model.hasFloatingBar ? PulseSpacing.xl + 52 : PulseSpacing.xl)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(PulseMotion.navigation(reduceMotion: reduceMotion), value: model.toast)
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

// MARK: Shared inspector pieces

/// The number tiles at the top of every inspector.
struct InspectorStat: View {
    let kind: MetricKind?
    let title: String
    let value: String
    var subtitle: String?

    init(_ kind: MetricKind?, _ title: String, _ value: String, subtitle: String? = nil) {
        self.kind = kind
        self.title = title
        self.value = value
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
            HStack(spacing: PulseSpacing.xs) {
                if let kind { Circle().fill(kind.color).frame(width: 6, height: 6) }
                Text(title).font(PulseType.sectionLabel).foregroundStyle(.secondary)
            }
            Text(value).font(PulseType.metricMedium).lineLimit(1).minimumScaleFactor(0.8)
            if let subtitle { Text(subtitle).font(PulseType.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PulseSpacing.small + 2)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The toolbar button for an inspector that needs a selection.
struct InspectorButton: View {
    @Environment(PulseModel.self) private var model
    let hasSelection: Bool

    var body: some View {
        let isShown = hasSelection && model.showActivityInspector
        Button("Inspector", systemImage: "sidebar.trailing") { model.showActivityInspector.toggle() }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(!hasSelection)
            .help(!hasSelection ? "Select a row to see its details" : isShown ? "Hide Inspector (⌘I)" : "Show Inspector (⌘I)")
    }
}

extension PulseModel {
    /// Whether an inspector is on screen: wanted, and with something to show.
    func inspectorPresented(hasSelection: Bool) -> Binding<Bool> {
        Binding { hasSelection && self.showActivityInspector } set: { isShown in
            // SwiftUI also writes `false` when the selection goes away; that isn't the person closing it.
            if hasSelection { self.showActivityInspector = isShown }
        }
    }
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
                // Same footprint as an app icon, so rows align whatever they show.
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: kind == .system ? "gearshape.2.fill" : "terminal.fill")
                            .font(.system(size: size * 0.46, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(size * 0.06)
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
