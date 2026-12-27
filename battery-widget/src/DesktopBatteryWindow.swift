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

    static let bottomDockClearance: CGFloat = 104

    func updateAdaptiveHeight(_ contentHeight: CGFloat, animated: Bool = true) {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1800, height: 1131)
        let minBottom = visible.minY + Self.bottomDockClearance
        let maxH = max(200, frame.maxY - minBottom)
        let targetH = min(max(ceil(contentHeight), 200), maxH)
        if abs(frame.height - targetH) < 1.5 { return }

        var next = frame
        let topY = frame.maxY
        next.size.height = targetH
        next.origin.y = max(minBottom, topY - targetH)
        setFrame(next, display: true, animate: animated)
    }

    func updateDockedFrame(animated: Bool = false) {
        let target = Self.computeDockedFrame()
        setFrame(target, display: true, animate: animated)
    }

    static func computeDockedFrame() -> NSRect {
        let settings = BatteryWidgetSettings.shared
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1800, height: 1131)
        let agyFrame = BatteryWidgetSettings.antigravityWidgetFrame()
        let minBottom = visible.minY + bottomDockClearance

        let w = min(max(settings.width, 260), min(600, visible.width))
        let h: CGFloat
        if settings.layoutPreset == .tall {
            h = max(320, agyFrame.height)
        } else {
            let maxAllowedH = max(200, agyFrame.maxY - minBottom)
            h = min(max(settings.height, 200), maxAllowedH)
        }

        if settings.useCustomOrigin {
            let clampedX = min(max(settings.customOrigin.x, visible.minX), visible.maxX - w)
            let clampedY = min(max(settings.customOrigin.y, minBottom), visible.maxY - h)
            return NSRect(x: clampedX, y: clampedY, width: w, height: h)
        }

        // Flush with the top edge of CalendarWidget (immediately to its right, 10px gap);
        // fallback to Column 3 right of AntigravityWidget if Calendar isn't running.
        let anchorFrame = BatteryWidgetSettings.liveCalendarWidgetFrame()
        let x: CGFloat
        let topY: CGFloat
        if let cal = anchorFrame {
            x = min(cal.maxX + settings.gapFromAgy, visible.maxX - w)
            topY = cal.maxY
        } else {
            x = min(agyFrame.maxX + settings.gapFromAgy + 340 + settings.gapFromAgy, visible.maxX - w)
            topY = agyFrame.maxY
        }
        let y = max(minBottom, topY - h)

        return NSRect(x: x, y: y, width: w, height: h)
    }
}
