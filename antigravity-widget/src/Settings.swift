import AppKit
import Carbon
import Foundation

enum WidgetOpacityPreset: String, CaseIterable {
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

enum HotKeyPreset: String, CaseIterable {
    case optionSpace = "optionSpace"
    case controlSpace = "controlSpace"
    case optionBackslash = "optionBackslash"
    case commandShiftA = "commandShiftA"

    var title: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .optionBackslash: return "⌥ \\"
        case .commandShiftA: return "⌘⇧ A"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optionSpace: return UInt32(kVK_Space)
        case .controlSpace: return UInt32(kVK_Space)
        case .optionBackslash: return UInt32(kVK_ANSI_Backslash)
        case .commandShiftA: return UInt32(kVK_ANSI_A)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlSpace: return UInt32(controlKey)
        case .optionBackslash: return UInt32(optionKey)
        case .commandShiftA: return UInt32(cmdKey | shiftKey)
        }
    }
}

final class WidgetSettings {
    static let shared = WidgetSettings()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let width = "widget.v3.width"
        static let height = "widget.v3.height"
        static let originX = "widget.v3.originX"
        static let originY = "widget.v3.originY"
        static let useCustomOrigin = "widget.v3.useCustomOrigin"
        static let opacity = "widget.v2.opacity"
        static let fontSize = "widget.v3.fontSize"
        static let hotKey = "widget.v2.hotKey"
        static let autoScrollTopOfReply = "widget.v3.autoScrollTopOfReply"
    }

    // Compact desktop window default (fits dual-model ASCII portrait + HUD without dominating screen or touching MatrixDock)
    var width: CGFloat {
        get {
            let saved = defaults.double(forKey: Keys.width)
            if saved == 0 { return 580 }
            return CGFloat(min(max(saved, 360), 3840))
        }
        set {
            defaults.set(Double(min(max(newValue, 360), 3840)), forKey: Keys.width)
        }
    }

    var height: CGFloat {
        get {
            let saved = defaults.double(forKey: Keys.height)
            if saved == 0 { return 660 }
            return CGFloat(min(max(saved, 320), 2160))
        }
        set {
            defaults.set(Double(min(max(newValue, 320), 2160)), forKey: Keys.height)
        }
    }

    var useCustomOrigin: Bool {
        get { defaults.bool(forKey: Keys.useCustomOrigin) }
        set { defaults.set(newValue, forKey: Keys.useCustomOrigin) }
    }

    var customOrigin: NSPoint {
        get {
            NSPoint(
                x: defaults.double(forKey: Keys.originX),
                y: defaults.double(forKey: Keys.originY)
            )
        }
        set {
            defaults.set(Double(newValue.x), forKey: Keys.originX)
            defaults.set(Double(newValue.y), forKey: Keys.originY)
            defaults.set(true, forKey: Keys.useCustomOrigin)
        }
    }

    var opacityPreset: WidgetOpacityPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.opacity),
                  let val = WidgetOpacityPreset(rawValue: raw) else {
                return .solid
            }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.opacity)
        }
    }

    var fontSize: Int {
        get {
            let saved = defaults.integer(forKey: Keys.fontSize)
            if saved == 0 { return 12 }
            return min(max(saved, 10), 20)
        }
        set {
            defaults.set(min(max(newValue, 10), 20), forKey: Keys.fontSize)
        }
    }

    var hotKeyPreset: HotKeyPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.hotKey),
                  let val = HotKeyPreset(rawValue: raw) else {
                return .optionSpace
            }
            return val
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.hotKey)
        }
    }

    var autoScrollTopOfReply: Bool {
        get {
            if defaults.object(forKey: Keys.autoScrollTopOfReply) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.autoScrollTopOfReply)
        }
        set {
            defaults.set(newValue, forKey: Keys.autoScrollTopOfReply)
        }
    }
}
