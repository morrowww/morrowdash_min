import AppKit
import CoreGraphics
import Foundation

enum NowPlayingOpacityPreset: String, CaseIterable {
    case solid = "solid"
    case dim = "dim"
    case glass = "glass"

    var alphaValue: CGFloat {
        switch self {
        case .solid: return 1.0
        case .dim: return 0.92
        case .glass: return 0.84
        }
    }

    var label: String {
        switch self {
        case .solid: return "Solid (100%)"
        case .dim: return "Slight Dim (92%)"
        case .glass: return "Translucent (84%)"
        }
    }
}

final class NowPlayingSettings {
    static let shared = NowPlayingSettings()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let useCustomFrame = "nowplaying.useCustomFrame"
        static let customX = "nowplaying.customX"
        static let customY = "nowplaying.customY"
        static let width = "nowplaying.width"
        static let height = "nowplaying.height"
        static let floatingMode = "nowplaying.floatingMode"
        static let opacityPreset = "nowplaying.opacityPreset"
    }

    var width: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.width)
            return v >= 200 ? CGFloat(v) : 340
        }
        set { defaults.set(Double(newValue), forKey: Keys.width) }
    }

    var height: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.height)
            return v >= 240 ? CGFloat(v) : 451
        }
        set { defaults.set(Double(newValue), forKey: Keys.height) }
    }

    var useCustomFrame: Bool {
        get { defaults.bool(forKey: Keys.useCustomFrame) }
        set { defaults.set(newValue, forKey: Keys.useCustomFrame) }
    }

    var customOrigin: NSPoint {
        get { NSPoint(x: defaults.double(forKey: Keys.customX), y: defaults.double(forKey: Keys.customY)) }
        set {
            defaults.set(Double(newValue.x), forKey: Keys.customX)
            defaults.set(Double(newValue.y), forKey: Keys.customY)
        }
    }

    var floatingMode: Bool {
        get { defaults.bool(forKey: Keys.floatingMode) }
        set { defaults.set(newValue, forKey: Keys.floatingMode) }
    }

    var opacityPreset: NowPlayingOpacityPreset {
        get {
            if let raw = defaults.string(forKey: Keys.opacityPreset),
               let p = NowPlayingOpacityPreset(rawValue: raw) {
                return p
            }
            return .solid
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.opacityPreset) }
    }

    /// Reads AntigravityWidget's live window frame in AppKit (bottom-left) coordinates so we match its exact top edge (y=39).
    static func liveAntigravityWidgetFrame() -> NSRect? {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else { return nil }
        let fullH = screen.frame.height
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in list {
            guard let owner = w[kCGWindowOwnerName as String] as? String,
                  owner.contains("Antigravity"),
                  let layer = w[kCGWindowLayer as String] as? Int,
                  layer < 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = b["X"] as? Double,
                  let y = b["Y"] as? Double,
                  let bw = b["Width"] as? Double,
                  let bh = b["Height"] as? Double,
                  bw >= 300, bh >= 400 else { continue }
            let appKitY = fullH - CGFloat(y) - CGFloat(bh)
            return NSRect(x: CGFloat(x), y: appKitY, width: CGFloat(bw), height: CGFloat(bh))
        }
        return nil
    }

    /// Reads CalendarWidget's live window frame in AppKit (bottom-left) coordinates so we match its top edge.
    static func liveCalendarWidgetFrame() -> NSRect? {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else { return nil }
        let fullH = screen.frame.height
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in list {
            guard let owner = w[kCGWindowOwnerName as String] as? String,
                  owner.contains("Calendar"),
                  let layer = w[kCGWindowLayer as String] as? Int,
                  layer < 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = b["X"] as? Double,
                  let y = b["Y"] as? Double,
                  let bw = b["Width"] as? Double,
                  let bh = b["Height"] as? Double,
                  bw >= 240, bh >= 260 else { continue }
            let appKitY = fullH - CGFloat(y) - CGFloat(bh)
            return NSRect(x: CGFloat(x), y: appKitY, width: CGFloat(bw), height: CGFloat(bh))
        }
        return nil
    }

    /// Reads WeatherWidget's live window frame in AppKit (bottom-left) coordinates so we dock flush above it.
    static func liveWeatherWidgetFrame() -> NSRect? {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else { return nil }
        let fullH = screen.frame.height
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in list {
            guard let owner = w[kCGWindowOwnerName as String] as? String,
                  owner.contains("Weather"),
                  let layer = w[kCGWindowLayer as String] as? Int,
                  layer < 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = b["X"] as? Double,
                  let y = b["Y"] as? Double,
                  let bw = b["Width"] as? Double,
                  let bh = b["Height"] as? Double,
                  bw >= 200, bh >= 200 else { continue }
            let appKitY = fullH - CGFloat(y) - CGFloat(bh)
            return NSRect(x: CGFloat(x), y: appKitY, width: CGFloat(bw), height: CGFloat(bh))
        }
        return nil
    }
}
