import AppKit
import PulseCore
import SwiftUI

// Shared Oriv tokens (same scale as Oriv Browser) so the product family feels consistent.

public enum PulseSpacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let large: CGFloat = 16
    public static let larger: CGFloat = 20
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

public enum PulseRadius {
    public static let badge: CGFloat = 6
    public static let control: CGFloat = 8
    public static let tile: CGFloat = 10
    public static let panel: CGFloat = 12
    public static let card: CGFloat = 14
}

/// Mac text styles. Numbers always use monospaced digits so live values don't jitter.
public enum PulseType {
    public static let heroTitle: Font = .system(size: 22, weight: .semibold)
    public static let windowTitle: Font = .system(size: 17, weight: .semibold)
    public static let title: Font = .system(size: 15, weight: .semibold)
    public static let headline: Font = .system(size: 13, weight: .semibold)
    public static let body: Font = .system(size: 13)
    public static let bodyEmphasized: Font = .system(size: 13, weight: .medium)
    public static let detail: Font = .system(size: 12)
    public static let caption: Font = .system(size: 11)
    public static let sectionLabel: Font = .system(size: 11, weight: .semibold)
    public static let badge: Font = .system(size: 10, weight: .medium)
    public static let metricLarge: Font = .system(size: 26, weight: .semibold).monospacedDigit()
    public static let metricMedium: Font = .system(size: 17, weight: .semibold).monospacedDigit()
    public static let metricInline: Font = .system(size: 12).monospacedDigit()
}

public enum PulseLayout {
    public static let sidebarWidth: CGFloat = 220
    public static let inspectorWidth: CGFloat = 340
    public static let tileMinWidth: CGFloat = 200
    public static let tileHeight: CGFloat = 132
    public static let rowHeight: CGFloat = 28
    public static let appIconSize: CGFloat = 20
    public static let menuBarPanelWidth: CGFloat = 364
    /// Inline magnitude bars beside a number (lists and tables).
    public static let inlineBarWidth: CGFloat = 56
    /// Footer slot of a metric tile (sparkline, bar), so every tile has the same height.
    public static let tileFooterHeight: CGFloat = 28
    public static let contentMaxWidth: CGFloat = 1200
}

public enum PulseMotion {
    public static let quick = Animation.easeOut(duration: 0.12)
    public static let standard = Animation.easeInOut(duration: 0.22)
    public static let spring = Animation.spring(response: 0.38, dampingFraction: 0.88)

    /// Respects Reduce Motion: a short cross-fade instead of movement.
    public static func adaptive(_ reduceMotion: Bool, _ animation: Animation = standard) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : animation
    }
}

public enum PulseOutline {
    public static let hairline: CGFloat = 0.5
    public static let enhanced: CGFloat = 1.5
}

// MARK: Colour

extension Color {
    /// A colour with separate light and dark values, resolved by AppKit per appearance.
    public static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                     .accessibilityHighContrastDarkAqua])
                .map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

public enum PulseColor {
    /// Oriv Pulse teal, from the app icon. Used sparingly: brand moments and the selected state.
    public static let brand = Color.adaptive(light: 0x2E6A6D, dark: 0x7CC4C0)
    public static let porcelain = Color(nsColor: NSColor(hex: 0xFFF7ED))

    /// Memory composition. Distinct hues (not opacity steps) so the parts stay apart in Dark Mode
    /// and under Increase Contrast.
    public static let memoryApp = MetricKind.memory.color
    public static let memoryWired = Color.adaptive(light: 0x3F3394, dark: 0x8E80F5)
    public static let memoryCompressed = Color.adaptive(light: 0xB487E8, dark: 0xE0CCFF)
    public static let memoryCached = Color.secondary.opacity(0.3)
}

/// One fixed colour per metric, used everywhere that metric appears.
public enum MetricKind: String, CaseIterable, Sendable {
    case cpu, memory, disk, network, energy

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .energy: "Power"
        }
    }

    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .energy: "bolt"
        }
    }

    public var color: Color {
        switch self {
        case .cpu: .adaptive(light: 0x0A6CD6, dark: 0x4BA3FF)
        case .memory: .adaptive(light: 0x7A3FC8, dark: 0xB58CFF)
        case .disk: .adaptive(light: 0xB85C00, dark: 0xFFA54A)
        case .network: .adaptive(light: 0x00808A, dark: 0x4FD1D9)
        case .energy: .adaptive(light: 0xB8327A, dark: 0xFF7EB9)
        }
    }

    /// Plain-language explanation shown on hover and to VoiceOver.
    public var explanation: String {
        switch self {
        case .cpu: "How busy the processor is. 100% for one app means it is using one full core."
        case .memory: "Memory in use by apps, the system and compressed data. Cached files are not counted because macOS frees them instantly."
        case .disk: "Free space on your startup disk."
        case .network: "Data sent and received over Wi-Fi and Ethernet right now."
        case .energy: "Power in watts. For the whole Mac it is measured by the battery's power meter; for each app it is macOS's own estimate."
        }
    }
}

/// Normal / elevated / critical. Always shown with a symbol and a word, never colour alone.
public enum StatusLevel: Int, Comparable, Sendable {
    case normal, elevated, critical

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var color: Color {
        switch self {
        case .normal: .adaptive(light: 0x1E8A3E, dark: 0x4CD964)
        case .elevated: .adaptive(light: 0xA86A00, dark: 0xFFC53D)
        case .critical: .adaptive(light: 0xC62828, dark: 0xFF6B6B)
        }
    }

    public var symbol: String {
        switch self {
        case .normal: "checkmark.circle.fill"
        case .elevated: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    public var label: String {
        switch self {
        case .normal: "Normal"
        case .elevated: "Elevated"
        case .critical: "Critical"
        }
    }

    public init(pressure: MemoryPressure) {
        switch pressure {
        case .normal: self = .normal
        case .warning: self = .elevated
        case .critical: self = .critical
        }
    }

    public init(thermal: ThermalLevel) {
        switch thermal {
        case .nominal, .fair: self = .normal
        case .serious: self = .elevated
        case .critical: self = .critical
        }
    }

    /// Whole-Mac CPU, 0–100.
    public init(systemCPU: Double) {
        self = systemCPU >= 90 ? .critical : (systemCPU >= 70 ? .elevated : .normal)
    }

    /// Fraction of space free.
    public init(diskFreeFraction: Double) {
        self = diskFreeFraction < 0.05 ? .critical : (diskFreeFraction < 0.12 ? .elevated : .normal)
    }
}
