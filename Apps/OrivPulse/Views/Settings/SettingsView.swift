import PulseCore
import PulseDesign
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(PulseModel.self) private var model

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Menu Bar", systemImage: "menubar.rectangle") { MenuBarSettings() }
            Tab("Alerts", systemImage: "bell.badge") { AlertSettings() }
            Tab("Privacy", systemImage: "hand.raised") { PrivacySettings() }
        }
        .frame(width: 560)
        .frame(minHeight: 500)
        .background { WindowVisibilityReader { model.setVisible($0, surface: "settings") } }
    }
}

private struct GeneralSettings: View {
    @Environment(PulseSettings.self) private var settings
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Open Oriv Pulse at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, enabled in
                        do {
                            try LoginItem.set(enabled)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            openAtLogin = LoginItem.isEnabled
                        }
                    }
                if LoginItem.needsApproval {
                    Button("Approve in System Settings…") { LoginItem.openSystemSettings() }
                }
                if let loginError {
                    Text(loginError).font(PulseType.caption).foregroundStyle(StatusLevel.critical.color)
                }
                Toggle("Show the window when Oriv Pulse opens", isOn: $settings.openWindowAtLaunch)
                Toggle("Hide the Dock icon when the window is closed", isOn: $settings.hideDockIconWhenClosed)
            } footer: {
                Text("Pulse keeps monitoring from the menu bar after you close its window. History only covers the time Pulse is running.")
            }
            Section {
                Picker("Measure every", selection: $settings.sampleInterval) {
                    Text("2 seconds").tag(2.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
            } header: {
                Text("Sampling")
            } footer: {
                Text("More frequent sampling makes live numbers more responsive and costs slightly more energy. While no Pulse window is open, apps are measured every 15 seconds; history averages are just as accurate.")
            }
            UpdateSettings()
        }
        .formStyle(.grouped)
        .onAppear { openAtLogin = LoginItem.isEnabled }
    }
}

/// Software updates. Builds without an update feed (Debug) show only the version.
private struct UpdateSettings: View {
    @Environment(PulseSettings.self) private var settings
    @State private var updater = Updater.shared
    @State private var showAcknowledgements = false

    var body: some View {
        Section {
            if updater.isAvailable {
                if settings.offlineMode {
                    Label("Offline mode is on (Privacy), so Pulse won't check for updates.", systemImage: "wifi.slash")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                }
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                    .disabled(settings.offlineMode)
                Toggle("Download and install updates automatically", isOn: $updater.automaticallyDownloads)
                    .disabled(!updater.automaticallyChecks || settings.offlineMode)
            }
            LabeledContent("Version", value: Self.version)
            if updater.isAvailable {
                LabeledContent("Last checked") {
                    if let lastCheck = updater.lastCheck {
                        Text(lastCheck, format: .relative(presentation: .named))
                    } else {
                        Text("Never")
                    }
                }
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates || settings.offlineMode)
            }
            Button("Acknowledgements…") { showAcknowledgements = true }
                .sheet(isPresented: $showAcknowledgements) { AcknowledgementsView() }
        } header: {
            Text("Updates")
        } footer: {
            if updater.isAvailable {
                Text("Pulse asks oriv.dev once a day whether there's a newer version. The request contains only Pulse's version; nothing about this Mac or how you use it is sent. With automatic checks off, Pulse never connects to the internet unless you choose Check for Updates.")
            }
        }
    }

    static let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }()
}

private struct MenuBarSettings: View {
    @Environment(PulseSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                MenuBarPreview(display: settings.menuBarDisplay)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            Section {
                Picker("Show in the menu bar", selection: $settings.menuBarDisplay) {
                    ForEach(PulseSettings.MenuBarDisplay.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
            } footer: {
                Text("Numbers update every few seconds. Icon only uses the least energy, because the menu bar never needs redrawing.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AlertSettings: View {
    @Environment(PulseSettings.self) private var settings
    @Environment(PulseModel.self) private var model
    @State private var authorization: UNAuthorizationStatus = .notDetermined

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Send alerts", isOn: $settings.alertRules.isEnabled)
                if authorization == .denied {
                    Label("Notifications are turned off for Oriv Pulse in System Settings.", systemImage: "bell.slash")
                        .font(PulseType.caption).foregroundStyle(StatusLevel.elevated.color)
                } else if authorization == .notDetermined {
                    Button("Allow Notifications…") {
                        Task { _ = await NotificationManager.requestAuthorization(); await refresh() }
                    }
                }
            }
            Section {
                LabeledContent("Alert when an app uses more than") {
                    Stepper(value: $settings.alertRules.cpuThreshold, in: 30...800, step: 10) {
                        Text("\(Int(settings.alertRules.cpuThreshold))%").monospacedDigit()
                    }
                }
                Picker("for at least", selection: $settings.alertRules.cpuDuration) {
                    Text("1 minute").tag(60.0)
                    Text("3 minutes").tag(180.0)
                    Text("5 minutes").tag(300.0)
                    Text("10 minutes").tag(600.0)
                    Text("30 minutes").tag(1800.0)
                }
            } header: {
                Text("High CPU")
            } footer: {
                Text("100% is one full CPU core, the same scale Activity Monitor uses.")
            }
            .disabled(!settings.alertRules.isEnabled)
            Section("Memory") {
                Toggle("Alert when memory pressure stays elevated", isOn: $settings.alertRules.memoryPressureAlerts)
            }
            .disabled(!settings.alertRules.isEnabled)
            Section {
                Toggle("Don't send alerts during quiet hours", isOn: $settings.alertRules.quietHoursEnabled)
                if settings.alertRules.quietHoursEnabled {
                    DatePicker("From", selection: minutesBinding(\.quietStart), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: minutesBinding(\.quietEnd), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Quiet hours")
            } footer: {
                if settings.alertRules.quietHoursEnabled, settings.alertRules.quietEnd <= settings.alertRules.quietStart {
                    Text("Ends the next day. Pulse still shows problems in its window and menu.")
                }
            }
            .disabled(!settings.alertRules.isEnabled)
            if !settings.alertRules.mutedAppKeys.isEmpty {
                Section("Muted apps") {
                    ForEach(settings.alertRules.mutedAppKeys.sorted(), id: \.self) { key in
                        HStack {
                            Text(model.app(forKey: key)?.name ?? (key as NSString).lastPathComponent)
                            Spacer()
                            Button("Unmute") { settings.alertRules.mutedAppKeys.remove(key) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await refresh() }
    }

    private func refresh() async { authorization = await NotificationManager.authorizationStatus() }

    private func minutesBinding(_ keyPath: WritableKeyPath<AlertRules, Int>) -> Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(settings.alertRules[keyPath: keyPath] * 60))
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.alertRules[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}

/// Shows, live, every network connection Pulse makes (only update checks), and where data lives.
struct PrivacySettings: View {
    @Environment(PulseModel.self) private var model
    @Environment(PulseSettings.self) private var settings
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.offlineMode) {
                    Text("Offline mode")
                    Text("Pulse makes no connections at all, not even to check for updates.")
                }
                LabeledContent("Network connections right now") {
                    HStack(spacing: PulseSpacing.xs) {
                        Image(systemName: model.ownSockets.internet == 0 ? StatusLevel.normal.symbol : StatusLevel.elevated.symbol)
                            .foregroundStyle(model.ownSockets.internet == 0 ? StatusLevel.normal.color : StatusLevel.elevated.color)
                        Text("\(model.ownSockets.internet)").monospacedDigit()
                    }
                }
                if model.connectionsSeen.isEmpty {
                    LabeledContent("Connections since Oriv Pulse opened", value: "None")
                } else {
                    ForEach(model.connectionsSeen) { connection in
                        LabeledContent(connection.transport) { Text(connection.remote).monospacedDigit().textSelection(.enabled) }
                    }
                }
            } header: {
                Text("Network")
            } footer: {
                Text("Oriv Pulse has no accounts, analytics or tracking, and everything it measures stays on this Mac. Its only connection is to oriv.dev, to check for updates, and only if you allow it (General ▸ Updates). Pulse checks its own connections every few seconds and lists any it finds here. You can confirm this independently with a firewall such as LuLu or Little Snitch.")
            }
            Section {
                Toggle("Record usage history", isOn: $settings.recordHistory)
                LabeledContent("Stored at") {
                    Button(model.store.map { ($0.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath } ?? "Unavailable") {
                        if let url = model.store?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    .buttonStyle(.link).lineLimit(1).truncationMode(.middle)
                    .help("Show in Finder")
                }
                LabeledContent("Size", value: PulseFormat.bytes(model.store?.sizeOnDisk() ?? 0))
                Picker("Keep history for", selection: $settings.historyDays) {
                    ForEach(PulseSettings.historyDayChoices, id: \.self) { days in
                        Text(days == 365 ? "1 year" : "\(days) days").tag(days)
                    }
                }
                .onChange(of: settings.historyDays) { model.applyRetention() }
                if let error = model.storeError {
                    Text(error).font(PulseType.caption).foregroundStyle(StatusLevel.critical.color)
                }
                Button("Delete All History…", role: .destructive) { confirmDelete = true }
            } header: {
                Text("History")
            } footer: {
                Text("Minute-by-minute detail is kept for 24 hours; hourly summaries, alerts and app launches for the time you choose. Choosing a shorter time deletes older history straight away.")
            }
            Section("Pulse's own usage") {
                if let own = model.ownUsage {
                    LabeledContent("CPU", value: PulseFormat.percent(own.cpuPercent))
                    LabeledContent("Memory", value: PulseFormat.bytes(own.memoryBytes))
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all history on this Mac?", isPresented: $confirmDelete) {
            Button("Delete All History", role: .destructive) { Task { await model.deleteHistory() } }
        } message: {
            Text("This permanently removes every recorded minute, hourly summary and alert. Live monitoring continues.")
        }
    }
}

/// A strip of fake menu bar showing exactly what the chosen option looks like.
private struct MenuBarPreview: View {
    @Environment(PulseModel.self) private var model
    let display: PulseSettings.MenuBarDisplay

    var body: some View {
        let reading = model.menuBarReading
        // Before the first reading, show what the option looks like rather than zeros.
        let isReady = model.snapshot.date != .distantPast
        let cpu = isReady ? PulseFormat.wholePercent(reading.cpu) : "24%"
        let memory = isReady ? "\(Int(reading.memoryFraction * 100))%" : "68%"
        let text: Text = switch display {
        case .iconOnly: Text("\(Image("MenuBarIcon"))")
        case .cpu: Text("\(Image("MenuBarIcon")) \(cpu)")
        case .memory: Text("\(Image("MenuBarIcon")) \(memory)")
        case .stacked: Text("\(Image("MenuBarIcon")) \(Image(nsImage: StackedReading.image(cpu: cpu, memory: memory)))")
        case .cpuAndMemory: Text("\(Image("MenuBarIcon")) \(cpu)  \(memory)")
        case .cpuGraph: Text("\(Image("MenuBarIcon")) \(Image(nsImage: MenuBarGraph.image(MenuBarGraph.sample)))")
        }
        HStack(spacing: PulseSpacing.large) {
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            text
                .monospacedDigit()
                .padding(.horizontal, PulseSpacing.small)
                .padding(.vertical, PulseSpacing.xxs)
                .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: PulseRadius.badge))
            Text(Date(), format: .dateTime.weekday(.abbreviated).hour().minute())
        }
        .font(.system(size: 13))
        .foregroundStyle(.primary)
        .padding(.horizontal, PulseSpacing.large)
        .padding(.vertical, PulseSpacing.small)
        .frame(maxWidth: 360, alignment: .trailing)
        .background(.bar, in: RoundedRectangle(cornerRadius: PulseRadius.control, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Menu bar preview")
        .accessibilityValue(display.title)
    }
}
