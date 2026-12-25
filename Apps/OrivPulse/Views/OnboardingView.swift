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
                // Drawn for the current appearance (the light or dark app icon).
                AppIconView(bundlePath: Bundle.main.bundlePath, kind: .app, size: 96)
                Text("Welcome to Oriv Pulse").font(PulseType.heroTitle)
                Text("Know what's slowing your Mac down, and fix it.")
                    .font(PulseType.body).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: PulseSpacing.large) {
                feature("gauge.with.dots.needle.33percent", MetricKind.cpu.color,
                        "Every app, measured", "CPU, memory and power for each app, with its helpers grouped together.")
                feature("clock.arrow.circlepath", MetricKind.memory.color,
                        "History that explains spikes", "See which app caused yesterday's slowdown, minute by minute.")
                feature("lock.shield", PulseColor.brand,
                        "Private by design", "No accounts, no servers, no analytics. Your data never leaves this Mac.")
            }
            .frame(maxWidth: 400)

            VStack(alignment: .leading, spacing: PulseSpacing.medium) {
                VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                    Toggle("Open Oriv Pulse at login so history has no gaps", isOn: $openAtLogin)
                    Text("Pulse stays in your menu bar when you close its window.")
                        .font(PulseType.caption).foregroundStyle(.secondary)
                        .padding(.leading, 20)
                }
                Divider()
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
            .padding(PulseSpacing.large)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.card, style: .continuous))
            .frame(maxWidth: 440)

            Button("Get Started") {
                try? LoginItem.set(openAtLogin)
                settings.hasCompletedOnboarding = true
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(PulseColor.brand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(PulseSpacing.xxl)
        .frame(width: 520)
        .interactiveDismissDisabled()
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: PulseSpacing.medium) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: PulseRadius.control, style: .continuous))
            VStack(alignment: .leading, spacing: PulseSpacing.xxs) {
                Text(title).font(PulseType.headline)
                Text(detail).font(PulseType.detail).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
