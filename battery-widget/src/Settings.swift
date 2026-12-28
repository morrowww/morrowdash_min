import AppKit
import Foundation

enum BatteryOpacityPreset: String, CaseIterable {
    case solid = "solid"
    case slight = "slight"
    case translucent = "translucent"

    var title: String {
        switch self {
        case .solid: return "Pure Black #000000 (100%)"
        case .slight: return "Obsidian (94%)"
        case .translucent: return "Smoked Black (86%)"
        }
    }

    var alphaValue: CGFloat {
        switch self {
        case .solid: return 1.0
        case .slight: return 0.94
        case .translucent: return 0.86
        }
    }
}

enum BatteryLayoutPreset: String, CaseIterable {
    case adaptive = "adaptive"
    case compact = "compact"
    case medium = "medium"
    case tall = "tall"

    var title: String {
        switch self {
        case .adaptive: return "Adaptive Height (Auto-fit Devices)"
        case .compact: return "Fixed Compact (340 × 450)"
        case .medium: return "Fixed Large (360 × 760)"
        case .tall: return "Full Column Beside Agy (340 × Full)"
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .adaptive: return 340
        case .compact: return 340
        case .medium: return 360
        case .tall: return 340
        }
    }

    var defaultHeight: CGFloat? {
        switch self {
        case .adaptive: return 420 // initial height before first DOM measurement
        case .compact: return 450
        case .medium: return 760
        case .tall: return nil // full visible height
        }
    }
}

final class BatteryWidgetSettings {
    static let shared = BatteryWidgetSettings()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let width = "batteryWidget.width"
        static let height = "batteryWidget.height"
        static let opacity = "batteryWidget.opacity"
        static let layout = "batteryWidget.layout"
        static let gap = "batteryWidget.gap"
        static let customOriginX = "batteryWidget.customOriginX"
        static let customOriginY = "batteryWidget.customOriginY"
        static let useCustomOrigin = "batteryWidget.useCustomOrigin"
        static let deviceOrder = "batteryWidget.deviceOrder"
    }

    var deviceOrder: [String] {
        get { defaults.stringArray(forKey: Keys.deviceOrder) ?? [] }
        set { defaults.set(newValue, forKey: Keys.deviceOrder) }
    }

    var opacityPreset: BatteryOpacityPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.opacity),
                  let val = BatteryOpacityPreset(rawValue: raw) else {
                return .solid
            }
            return val
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.opacity) }
    }

    var layoutPreset: BatteryLayoutPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.layout),
                  let val = BatteryLayoutPreset(rawValue: raw) else {
                return .adaptive
            }
            return val
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.layout) }
    }

    var width: CGFloat {
        get {
            let saved = defaults.double(forKey: Keys.width)
            if saved == 0 { return 172 }
            return CGFloat(min(max(saved, 150), 600))
        }
        set { defaults.set(Double(min(max(newValue, 150), 600)), forKey: Keys.width) }
    }

    var height: CGFloat {
        get {
            let saved = defaults.double(forKey: Keys.height)
            if saved == 0 { return 240 }
            return CGFloat(min(max(saved, 140), 1200))
        }
        set { defaults.set(Double(min(max(newValue, 140), 1200)), forKey: Keys.height) }
    }

    var gapFromAgy: CGFloat {
        get {
            if defaults.object(forKey: Keys.gap) == nil { return 10 }
            return CGFloat(defaults.double(forKey: Keys.gap))
        }
        set { defaults.set(Double(newValue), forKey: Keys.gap) }
    }

    var useCustomOrigin: Bool {
        get { defaults.bool(forKey: Keys.useCustomOrigin) }
        set { defaults.set(newValue, forKey: Keys.useCustomOrigin) }
    }

    var customOrigin: NSPoint {
        get {
            NSPoint(
                x: defaults.double(forKey: Keys.customOriginX),
                y: defaults.double(forKey: Keys.customOriginY)
            )
        }
        set {
            defaults.set(Double(newValue.x), forKey: Keys.customOriginX)
            defaults.set(Double(newValue.y), forKey: Keys.customOriginY)
            defaults.set(true, forKey: Keys.useCustomOrigin)
        }
    }

    /// Reads the live WeatherWidget frame (in AppKit coordinates) so Battery docks cleanly to its right in the bottom-right slot.
    static func liveWeatherWidgetFrame() -> NSRect? {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let screenH = screen?.frame.height ?? 982
        if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
            for win in list {
                let owner = (win[kCGWindowOwnerName as String] as? String) ?? ""
                let layer = (win[kCGWindowLayer as String] as? Int) ?? 0
                if owner.contains("Weather") && layer < 0,
                   let bounds = win[kCGWindowBounds as String] as? [String: CGFloat],
                   let x = bounds["X"], let cgY = bounds["Y"],
                   let w = bounds["Width"], let h = bounds["Height"], w >= 240, h >= 200 {
                    let appKitY = screenH - cgY - h
                    return NSRect(x: x, y: appKitY, width: w, height: h)
                }
            }
        }
        return nil
    }

    /// Reads the live CalendarWidget frame (in AppKit screen coordinates) so Battery + Weather dock cleanly to its right.
    static func liveCalendarWidgetFrame() -> NSRect? {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let screenH = screen?.frame.height ?? 982
        if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
            for win in list {
                let owner = (win[kCGWindowOwnerName as String] as? String) ?? ""
                let layer = (win[kCGWindowLayer as String] as? Int) ?? 0
                if owner.contains("Calendar") && layer < 0,
                   let bounds = win[kCGWindowBounds as String] as? [String: CGFloat],
                   let x = bounds["X"], let cgY = bounds["Y"],
                   let w = bounds["Width"], let h = bounds["Height"], w >= 240, h >= 260 {
                    let appKitY = screenH - cgY - h
                    return NSRect(x: x, y: appKitY, width: w, height: h)
                }
            }
        }
        return nil
    }

    /// Reads the live AntigravityWidget frame (in AppKit screen coordinates) so we sit cleanly right beside it.
    static func antigravityWidgetFrame() -> NSRect {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let screenH = screen?.frame.height ?? 1169
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1800, height: 1131)

        // 1. Check live window list first so dragged/resized frame is tracked immediately
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for win in list {
                let owner = (win[kCGWindowOwnerName as String] as? String) ?? ""
                if owner == "AntigravityWidget" || owner == "Antigravity Widget" {
                    if let bounds = win[kCGWindowBounds as String] as? [String: CGFloat],
                       let x = bounds["X"], let cgY = bounds["Y"],
                       let w = bounds["Width"], let h = bounds["Height"], w >= 350 {
                        // Convert CoreGraphics top-left Y to AppKit bottom-left Y
                        let appKitY = screenH - cgY - h
                        return NSRect(x: x, y: appKitY, width: w, height: h)
                    }
                }
            }
        }
        // 2. Fallback to AntigravityWidget UserDefaults
        var fallbackW: CGFloat = 580
        var fallbackH: CGFloat = 660
        if let agyDefaults = UserDefaults(suiteName: "com.antigravity.desktop-widget") {
            let sw = agyDefaults.double(forKey: "widget.v3.width")
            let sh = agyDefaults.double(forKey: "widget.v3.height")
            if sw >= 350 { fallbackW = CGFloat(sw) }
            if sh >= 350 { fallbackH = CGFloat(sh) }
        }
        return NSRect(
            x: visible.origin.x + 16,
            y: visible.maxY - 14 - fallbackH,
            width: fallbackW,
            height: fallbackH
        )
    }
}
