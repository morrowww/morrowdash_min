import AppKit

final class DesktopCalendarWindow: NSWindow {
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
    static let horizontalGapFromBattery: CGFloat = 10

    private(set) var isFloatingMode: Bool = false

    init() {
        let initialFrame = DesktopCalendarWindow.computeDockedFrame()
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

        applyMode(floating: CalendarWidgetSettings.shared.floatingMode)
        applyOpacity(CalendarWidgetSettings.shared.opacityPreset)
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

    func applyOpacity(_ preset: CalendarOpacityPreset) {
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
        let settings = CalendarWidgetSettings.shared
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)
        let fullBottom = screen?.frame.minY ?? 0
        let agyFrame = CalendarWidgetSettings.liveAntigravityFrame()
        let minBottom = max(fullBottom + bottomDockClearance, agyFrame?.minY ?? (fullBottom + bottomDockClearance))

        if settings.useCustomFrame {
            let w = min(max(settings.width, 280), min(640, visible.width))
            let h = min(max(settings.height, 260), visible.maxY - minBottom)
            let clampedX = min(max(settings.customOrigin.x, visible.minX), visible.maxX - w)
            let clampedY = min(max(settings.customOrigin.y, minBottom), visible.maxY - h)
            return NSRect(x: clampedX, y: clampedY, width: w, height: h)
        }

        // Dock as a full-height column immediately to the right of AntigravityWidget (exact 10px gap),
        // matching AntigravityWidget's top and bottom edges.
        if let agy = agyFrame {
            let x = agy.maxX + horizontalGapFromBattery
            let desiredW = min(max(settings.width, 280), max(280, visible.maxX - x - 14))
            let topY = agy.maxY
            let h = max(320, topY - minBottom)
            return NSRect(x: x, y: minBottom, width: desiredW, height: h)
        }

        let fallbackX: CGFloat = 624
        let fallbackW: CGFloat = 340
        let fallbackTopY = visible.maxY - 7
        let fallbackH = max(320, fallbackTopY - minBottom)
        return NSRect(x: fallbackX, y: minBottom, width: fallbackW, height: fallbackH)
    }
}
