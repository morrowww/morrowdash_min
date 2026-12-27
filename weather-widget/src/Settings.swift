import AppKit
import CoreGraphics
import Foundation

enum WeatherOpacityPreset: String, CaseIterable {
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

struct WeatherLocation: Codable, Equatable {
    var name: String
    var admin1: String
    var countryCode: String
    var latitude: Double
    var longitude: Double
    var timezone: String

    var displayLabel: String {
        let parts = [name, admin1.isEmpty ? countryCode : admin1].filter { !$0.isEmpty }
        return parts.joined(separator: ", ")
    }

    static let defaultNewYork = WeatherLocation(
        name: "New York",
        admin1: "NY",
        countryCode: "US",
        latitude: 40.71278,
        longitude: -74.00597,
        timezone: "America/New_York"
    )
}

final class WeatherWidgetSettings {
    static let shared = WeatherWidgetSettings()
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let location = "weather.location.v1"
        static let useFahrenheit = "weather.useFahrenheit"
        static let width = "weather.width"
        static let height = "weather.height"
        static let useCustomFrame = "weather.useCustomFrame"
        static let customX = "weather.customX"
        static let customY = "weather.customY"
        static let floatingMode = "weather.floatingMode"
        static let opacityPreset = "weather.opacityPreset"
    }

    var location: WeatherLocation {
        get {
            if let data = defaults.data(forKey: Keys.location),
               let decoded = try? JSONDecoder().decode(WeatherLocation.self, from: data) {
                return decoded
            }
            return .defaultNewYork
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.location)
            }
        }
    }

    var useFahrenheit: Bool {
        get { defaults.bool(forKey: Keys.useFahrenheit) }
        set { defaults.set(newValue, forKey: Keys.useFahrenheit) }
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
            return v >= 280 ? CGFloat(v) : 461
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

    var opacityPreset: WeatherOpacityPreset {
        get {
            if let raw = defaults.string(forKey: Keys.opacityPreset),
               let p = WeatherOpacityPreset(rawValue: raw) {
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
        var best: NSRect?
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
            best = NSRect(x: CGFloat(x), y: appKitY, width: CGFloat(bw), height: CGFloat(bh))
            break
        }
        return best
    }

    /// Reads AntigravityWidget's live bottom edge in AppKit coordinates for pixel-exact alignment.
    static func liveAntigravityBottomY() -> CGFloat? {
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
                  let y = b["Y"] as? Double,
                  let bw = b["Width"] as? Double,
                  let bh = b["Height"] as? Double,
                  bw >= 300, bh >= 400 else { continue }
            return fullH - CGFloat(y) - CGFloat(bh)
        }
        return nil
    }
}
