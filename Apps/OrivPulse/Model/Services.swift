import AppKit
import PulseCore
import ServiceManagement
import UserNotifications

/// App icons, rendered once per bundle, size and appearance.
@MainActor
final class IconCache {
    static let shared = IconCache()
    private var icons: [String: NSImage] = [:]
    /// Bundles without an icon of their own. macOS draws an empty square for them, so views show a symbol.
    private var iconless = Set<String>()

    /// The app's icon as a small bitmap at the size it's shown. Workspace icons carry
    /// representations up to 1024 px, and drawing one can keep a multi-megabyte bitmap alive per
    /// app, so each icon is rendered once at 2× the shown size for the current appearance.
    func icon(forBundle path: String?, size: CGFloat, isDark: Bool) -> NSImage? {
        guard let path, !iconless.contains(path) else { return nil }
        let points = size <= 20 ? 20 : size <= 32 ? 32 : size <= 64 ? 64 : 128
        let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance
        let key = "\(points)|\(isDark ? "d" : "l")|\(path)"
        if let cached = icons[key] { return cached }

        if path.hasSuffix(".app"), let info = Bundle(path: path)?.infoDictionary,
           info["CFBundleIconFile"] == nil, info["CFBundleIconName"] == nil, info["CFBundleIcons"] == nil {
            iconless.insert(path)
            return nil
        }
        let source = NSWorkspace.shared.icon(forFile: path)
        let pixels = points * 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return source }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        // The bitmap context's coordinates are pixels, so draw at the full pixel size.
        appearance.performAsCurrentDrawingAppearance {
            source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero,
                        operation: .copy, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        rep.size = NSSize(width: points, height: points)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        icons[key] = image
        return image
    }
}

/// Local notifications only. Nothing is sent through a server.
enum NotificationManager {
    static let categoryCPU = "dev.oriv.pulse.cpu"
    static let categoryMemory = "dev.oriv.pulse.memory"
    static let actionQuit = "dev.oriv.pulse.quit"
    static let actionMute = "dev.oriv.pulse.mute"

    static func registerCategories() {
        let quit = UNNotificationAction(identifier: actionQuit, title: "Quit App", options: [])
        let mute = UNNotificationAction(identifier: actionMute, title: "Mute This App", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: categoryCPU, actions: [quit, mute], intentIdentifiers: []),
            UNNotificationCategory(identifier: categoryMemory, actions: [], intentIdentifiers: []),
        ])
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func deliver(_ alert: PulseAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.item.title
        content.body = alert.item.detail
        content.sound = .default
        switch alert.item.kind {
        case .sustainedCPU: content.categoryIdentifier = categoryCPU
        case .memoryPressure: content.categoryIdentifier = categoryMemory
        case .lowStorage: break
        }
        if let appKey = alert.appKey { content.userInfo = ["appKey": appKey] }
        content.threadIdentifier = alert.item.id
        let request = UNNotificationRequest(identifier: alert.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Open at Login, via the system Login Items mechanism.
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
