import AppKit
import CoreGraphics
import Foundation

enum CalendarOpacityPreset: String, CaseIterable {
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

struct CalendarFeed: Codable, Equatable {
    var id: String
    var name: String
    var url: String
    var color: String
    var enabled: Bool

    static func sanitizeURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // Guard against accidental double-paste (e.g. "https://...https://...")
        if let range = trimmed.range(of: "https://", options: [], range: trimmed.index(trimmed.startIndex, offsetBy: min(8, trimmed.count))..<trimmed.endIndex) {
            return String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let range = trimmed.range(of: "http://", options: [], range: trimmed.index(trimmed.startIndex, offsetBy: min(7, trimmed.count))..<trimmed.endIndex) {
            return String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if trimmed.lowercased().hasPrefix("webcal://") {
            return "https://" + trimmed.dropFirst("webcal://".count)
        }
        return trimmed
    }
}

final class CalendarWidgetSettings {
    static let shared = CalendarWidgetSettings()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let feeds = "calendar.feeds.v1"
        static let width = "calendar.width"
        static let height = "calendar.height"
        static let useCustomFrame = "calendar.useCustomFrame"
        static let customX = "calendar.customX"
        static let customY = "calendar.customY"
        static let floatingMode = "calendar.floatingMode"
        static let opacityPreset = "calendar.opacityPreset"
    }

    /// Also supports reading/writing a local JSON file at ~/.config/calendar-widget/feeds.json (0600)
    /// so feeds are easy to back up locally without ever living in source code.
    static var feedsConfigURL: URL {
        let dir = URL(fileURLWithPath: "\(NSHomeDirectory())/.config/calendar-widget", isDirectory: true)
        return dir.appendingPathComponent("feeds.json")
    }

    var feeds: [CalendarFeed] {
        get {
            if let data = try? Data(contentsOf: Self.feedsConfigURL),
               let decoded = try? JSONDecoder().decode([CalendarFeed].self, from: data) {
                return decoded
            }
            if let data = defaults.data(forKey: Keys.feeds),
               let decoded = try? JSONDecoder().decode([CalendarFeed].self, from: data) {
                return decoded
            }
            return []
        }
        set {
            let cleaned = newValue.map { feed -> CalendarFeed in
                var f = feed
                f.url = CalendarFeed.sanitizeURL(f.url)
                return f
            }
            if let data = try? JSONEncoder().encode(cleaned) {
                defaults.set(data, forKey: Keys.feeds)
                let dir = Self.feedsConfigURL.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: Self.feedsConfigURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.feedsConfigURL.path)
            }
        }
    }

    var width: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.width)
            return v >= 260 ? CGFloat(v) : 340
        }
        set { defaults.set(Double(newValue), forKey: Keys.width) }
    }

    var height: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.height)
            return v >= 280 ? CGFloat(v) : 891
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

    var opacityPreset: CalendarOpacityPreset {
        get {
            if let raw = defaults.string(forKey: Keys.opacityPreset),
               let p = CalendarOpacityPreset(rawValue: raw) {
                return p
            }
            return .solid
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.opacityPreset) }
    }

    /// Reads BatteryWidget's live window frame in AppKit (bottom-left) coordinates.
    static func liveBatteryWidgetFrame() -> NSRect? {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else { return nil }
        let fullH = screen.frame.height
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for w in list {
            guard let owner = w[kCGWindowOwnerName as String] as? String,
                  owner.contains("Battery"),
                  let layer = w[kCGWindowLayer as String] as? Int,
                  layer < 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = b["X"] as? Double,
                  let y = b["Y"] as? Double,
                  let bw = b["Width"] as? Double,
                  let bh = b["Height"] as? Double,
                  bw >= 200, bh >= 150 else { continue }
            let appKitY = fullH - CGFloat(y) - CGFloat(bh)
            return NSRect(x: CGFloat(x), y: appKitY, width: CGFloat(bw), height: CGFloat(bh))
        }
        return nil
    }

    /// Reads AntigravityWidget's live frame in AppKit coordinates for pixel-exact top & bottom alignment.
    static func liveAntigravityFrame() -> NSRect? {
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
}
