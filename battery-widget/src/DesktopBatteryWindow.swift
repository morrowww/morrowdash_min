import AppKit

final class DesktopBatteryWindow: NSWindow {
    static let desktopPinnedLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )

    private(set) var isFloatingMode: Bool = false

    init() {
        let initialFrame = DesktopBatteryWindow.computeDockedFrame()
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

        applyMode(floating: false)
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

    func applyOpacity(_ preset: BatteryOpacityPreset) {
        alphaValue = preset.alphaValue
        isOpaque = false
    }

    static let bottomDockClearance: CGFloat = 52
    static let rightEdgeInset: CGFloat = 16

    func updateAdaptiveHeight(_ contentHeight: CGFloat, animated: Bool = true) {
        let maxH = BatteryWidgetSettings.liveWeatherWidgetFrame()?.height ?? 430
        let targetH = min(max(ceil(contentHeight), 145), maxH)
        if abs(frame.height - targetH) < 1.5 { return }

        var next = frame
        // Keep bottom edge anchored flush with WeatherWidget's bottom so top-right desktop stays clear
        next.size.height = targetH
        setFrame(next, display: true, animate: animated)
    }

    func updateDockedFrame(animated: Bool = false) {
        let target = Self.computeDockedFrame(currentHeight: frame.height)
        if abs(frame.origin.x - target.origin.x) < 1 &&
           abs(frame.origin.y - target.origin.y) < 1 &&
           abs(frame.width - target.width) < 1 &&
           abs(frame.height - target.height) < 1 {
            return
        }
        setFrame(target, display: true, animate: animated)
    }

    static func computeDockedFrame(currentHeight: CGFloat? = nil) -> NSRect {
        let settings = BatteryWidgetSettings.shared
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)
        let fullBottom = screen?.frame.minY ?? 0
        let minBottom = fullBottom + bottomDockClearance

        if settings.useCustomOrigin {
            let w = min(max(settings.width, 150), min(600, visible.width))
            let h = min(max(currentHeight ?? settings.height, 145), visible.height - 60)
            let clampedX = min(max(settings.customOrigin.x, visible.minX), visible.maxX - w)
            let clampedY = min(max(settings.customOrigin.y, minBottom), visible.maxY - h)
            return NSRect(x: clampedX, y: clampedY, width: w, height: h)
        }

        // Dock in bottom-right pocket flush beside WeatherWidget (10px gap, flush bottom edge),
        // leaving the entire top-right open for desktop icons!
        if let weather = BatteryWidgetSettings.liveWeatherWidgetFrame() {
            let x = weather.maxX + 10
            let w = max(150, min(172, visible.maxX - x - rightEdgeInset))
            let desiredH = currentHeight ?? min(240, weather.height)
            let h = min(max(desiredH, 145), weather.height)
            return NSRect(x: x, y: weather.minY, width: w, height: h)
        }

        return NSRect(x: 1324, y: minBottom, width: 172, height: 240)
    }
}
