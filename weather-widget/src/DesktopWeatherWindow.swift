import AppKit

final class DesktopWeatherWindow: NSWindow {
    static let desktopPinnedLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )
    static var bottomDockClearance: CGFloat {
        let path = "\(NSHomeDirectory())/.config/agy-assistant/bottom_clearance"
        if let raw = try? String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let val = Double(raw), val >= 0, val <= 200 {
            return CGFloat(val)
        }
        return 52
    }
    static let verticalGapFromBattery: CGFloat = 10

    private(set) var isFloatingMode: Bool = false

    init() {
        let initialFrame = DesktopWeatherWindow.computeDockedFrame()
        super.init(
            contentRect: initialFrame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false
        isMovable = true
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false

        applyMode(floating: WeatherWidgetSettings.shared.floatingMode)
        applyOpacity(WeatherWidgetSettings.shared.opacityPreset)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func applyMode(floating: Bool) {
        isFloatingMode = floating
        if floating {
            level = .floating
            hasShadow = true
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            level = Self.desktopPinnedLevel
            hasShadow = false
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    func applyOpacity(_ preset: WeatherOpacityPreset) {
        alphaValue = preset.alphaValue
        isOpaque = false
    }

    func updateDockedFrame(animated: Bool = false) {
        let target = Self.computeDockedFrame()
        if abs(frame.origin.x - target.origin.x) < 1 &&
           abs(frame.origin.y - target.origin.y) < 1 &&
           abs(frame.width - target.width) < 1 &&
           abs(frame.height - target.height) < 1 {
            return
        }
        setFrame(target, display: true, animate: animated)
    }

    static func computeDockedFrame() -> NSRect {
        let settings = WeatherWidgetSettings.shared
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)
        let fullBottom = screen?.frame.minY ?? 0
        let agyBottom = WeatherWidgetSettings.liveAntigravityBottomY() ?? (fullBottom + bottomDockClearance)
        let minBottom = max(fullBottom + bottomDockClearance, agyBottom)

        if settings.useCustomFrame {
            let w = min(max(settings.width, 280), min(600, visible.width))
            let h = min(max(settings.height, 260), visible.maxY - minBottom)
            let clampedX = min(max(settings.customOrigin.x, visible.minX), visible.maxX - w)
            let clampedY = min(max(settings.customOrigin.y, minBottom), visible.maxY - h)
            return NSRect(x: clampedX, y: clampedY, width: w, height: h)
        }

        // Dynamically fill all space below BatteryWidget (exact 10px gap) down to AntigravityWidget's bottom edge.
        // Automatically shrinks as BatteryWidget grows when Bluetooth devices connect, and expands when they disconnect.
        if let bat = WeatherWidgetSettings.liveBatteryWidgetFrame() {
            let topY = bat.minY - verticalGapFromBattery
            let h = max(210, topY - minBottom)
            return NSRect(x: bat.minX, y: minBottom, width: bat.width, height: h)
        }

        let fallbackX: CGFloat = 974
        let fallbackW: CGFloat = 340
        let fallbackTopY = (visible.maxY - 14) - 340 - verticalGapFromBattery
        let fallbackH = max(260, fallbackTopY - minBottom)
        return NSRect(x: fallbackX, y: minBottom, width: fallbackW, height: fallbackH)
    }
}
