import AppKit
import PulseCore
import SwiftUI

// The shared Oriv scale (spacing, radius, Mac text styles, outlines) comes from OrivKit, the same
// values Oriv Browser uses. Pulse keeps its own names as aliases; Pulse-only tokens stay here.
@_exported import OrivDesign

public typealias PulseSpacing = OrivSpacing

public typealias PulseRadius = OrivRadius

/// Mac text styles. Numbers always use monospaced digits so live values don't jitter.
public enum PulseType {
    public static let heroTitle: Font = .system(size: 22, weight: .semibold)
    public static let windowTitle = OrivType.windowTitle
    public static let title = OrivType.title
    public static let headline = OrivType.headline
    public static let body = OrivType.body
    public static let bodyEmphasized = OrivType.bodyEmphasized
    public static let detail = OrivType.detail
    public static let caption = OrivType.caption
    public static let sectionLabel = OrivType.sectionLabel
    public static let badge = OrivType.badge
    public static let metricLarge: Font = .system(size: 26, weight: .semibold).monospacedDigit()
    public static let metricMedium: Font = .system(size: 17, weight: .semibold).monospacedDigit()
    public static let metricInline: Font = .system(size: 12).monospacedDigit()
    /// Monospaced copy for licences and executable paths.
    public static let mono: Font = .system(size: 11, design: .monospaced)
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
    /// Detail width below which two-column card rows stack vertically (supports 900 × 600 minimum).
    public static let compactBreakpoint: CGFloat = 780
    /// Detail width below which four-up metric tiles switch to 2×2 to avoid a 3+1 orphan row.
    public static let tileGridBreakpoint: CGFloat = 860
    /// Window width below which inspectors stay closed until asked for, so tables keep their columns.
    public static let inspectorBreakpoint: CGFloat = 1020
}

/// Oriv Browser's timings, shared through OrivKit since Pulse 1.1.
public typealias PulseMotion = OrivMotion

public typealias PulseOutline = OrivOutline

// MARK: Colour

extension Color {
    /// A colour with separate light, dark and Increase Contrast values, resolved by AppKit per appearance.
    public static func adaptive(light: UInt32, dark: UInt32,
                                lightHighContrast: UInt32? = nil,
                                darkHighContrast: UInt32? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                    .accessibilityHighContrastDarkAqua])
            switch match {
            case .accessibilityHighContrastDarkAqua:
                return NSColor(hex: darkHighContrast ?? dark)
            case .darkAqua:
                return NSColor(hex: dark)
            case .accessibilityHighContrastAqua:
                return NSColor(hex: lightHighContrast ?? light)
            default:
                return NSColor(hex: light)
            }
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
    public static let brand = Color.adaptive(light: 0x2E6A6D, dark: 0x7CC4C0,
                                             lightHighContrast: 0x1F4E51, darkHighContrast: 0x9ADCD8)
    /// Soft brand tint for calm banners and subtle highlights.
    public static let brandSubtle = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                 .accessibilityHighContrastDarkAqua])
            .map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
        return NSColor(hex: isDark ? 0x7CC4C0 : 0x2E6A6D, alpha: isDark ? 0.16 : 0.12)
    })
    public static let porcelain = Color(nsColor: NSColor(hex: 0xFFF7ED))

    /// Memory composition. Distinct hues (not opacity steps) so the parts stay apart in Dark Mode
    /// and under Increase Contrast.
    public static let memoryApp = MetricKind.memory.color
    public static let memoryWired = Color.adaptive(light: 0x3F3394, dark: 0x8E80F5,
                                                   lightHighContrast: 0x2A1F70, darkHighContrast: 0xABA0FF)
    public static let memoryCompressed = Color.adaptive(light: 0x9B6CD4, dark: 0xDFCBFF,
                                                        lightHighContrast: 0x7B4BB8, darkHighContrast: 0xEFE3FF)
    public static let memoryCached = Color.secondary.opacity(0.3)
}

/// One fixed colour per metric, used everywhere that metric appears.
public enum MetricKind: String, CaseIterable, Sendable {
    case cpu, memory, disk, network, energy

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Storage"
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
        case .cpu: .adaptive(light: 0x0A6CD6, dark: 0x4BA3FF, lightHighContrast: 0x0050AD, darkHighContrast: 0x75BAFF)
        case .memory: .adaptive(light: 0x7A3FC8, dark: 0xB58CFF, lightHighContrast: 0x5B25A3, darkHighContrast: 0xCCA8FF)
        case .disk: .adaptive(light: 0x9E4D00, dark: 0xFFA54A, lightHighContrast: 0x7A3900, darkHighContrast: 0xFFBC75)
        case .network: .adaptive(light: 0x00727A, dark: 0x4FD1D9, lightHighContrast: 0x00555C, darkHighContrast: 0x7AE2E8)
        case .energy: .adaptive(light: 0xB8327A, dark: 0xFF7EB9, lightHighContrast: 0x8E1C5B, darkHighContrast: 0xFFA3CE)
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
        case .normal: .adaptive(light: 0x157432, dark: 0x4CD964, lightHighContrast: 0x0E5924, darkHighContrast: 0x72E885)
        case .elevated: .adaptive(light: 0x8C5500, dark: 0xFFC53D, lightHighContrast: 0x6E4200, darkHighContrast: 0xFFD466)
        case .critical: .adaptive(light: 0xB72020, dark: 0xFF7878, lightHighContrast: 0x911414, darkHighContrast: 0xFF9B9B)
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
        self = diskFreeFraction < DiskStats.criticalFreeFraction ? .critical
            : (diskFreeFraction < DiskStats.lowFreeFraction ? .elevated : .normal)
    }
}
