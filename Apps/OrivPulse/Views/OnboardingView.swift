import PulseDesign
import SwiftUI

/// First run: what Pulse does, the privacy promise, and two optional permissions.
struct OnboardingView: View {
    @Environment(PulseSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var openAtLogin = true
    @State private var notificationsGranted = false

    var body: some View {
        VStack(spacing: PulseSpacing.xl) {
            VStack(spacing: PulseSpacing.medium) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("Welcome to Oriv Pulse").font(.system(size: 22, weight: .semibold))
                Text("Know what's slowing your Mac down, and fix it.")
                    .font(PulseType.body).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                feature("gauge.with.dots.needle.33percent", .cpu,
                        "Every app, measured", "CPU, memory and energy for each app, with its helpers grouped together.")
                feature("clock.arrow.circlepath", .memory,
                        "History that explains spikes", "See which app caused yesterday's slowdown, minute by minute.")
                feature("lock.shield", .network,
                        "Private by design", "No accounts, no servers, no analytics. Your data never leaves this Mac.")
            }
            .frame(maxWidth: 400)

            VStack(alignment: .leading, spacing: PulseSpacing.small) {
                Toggle("Open Oriv Pulse at login so history has no gaps", isOn: $openAtLogin)
                HStack {
                    Text("Alerts for runaway apps")
                    Spacer()
                    if notificationsGranted {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(StatusLevel.normal.color)
                    } else {
                        Button("Allow Notifications…") {
                            Task { notificationsGranted = await NotificationManager.requestAuthorization() }
                        }
                    }
                }
            }
            .frame(maxWidth: 400)

            Button("Get Started") {
                try? LoginItem.set(openAtLogin)
                settings.hasCompletedOnboarding = true
                dismiss()
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(PulseSpacing.xxl)
        .frame(width: 520)
        .interactiveDismissDisabled()
    }

    private func feature(_ symbol: String, _ kind: MetricKind, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: PulseSpacing.medium) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(kind.color)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(title).font(PulseType.headline)
                Text(detail).font(PulseType.detail).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
