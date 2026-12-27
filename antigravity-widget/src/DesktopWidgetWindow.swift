import AppKit

final class DesktopWidgetWindow: NSWindow {
    static let desktopPinnedLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )

    // Keep clear of MatrixDock (52px) at bottom by default; supports optional runtime override for layout experiments
    static let edgeInsetLeft: CGFloat = 16
    static let edgeInsetTop: CGFloat = 7
    static var bottomDockClearance: CGFloat {
        let path = "\(NSHomeDirectory())/.config/agy-assistant/bottom_clearance"
        if let raw = try? String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let val = Double(raw), val >= 0, val <= 200 {
            return CGFloat(val)
        }
        return 52
    }
    static let minWidth: CGFloat = 360
    static let minHeight: CGFloat = 320

    private(set) var isFloatingMode: Bool = false

    init(width: CGFloat, height: CGFloat) {
        let initialFrame = DesktopWidgetWindow.computeWindowFrame(width: width, height: height)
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
            collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        } else {
            level = Self.desktopPinnedLevel
            hasShadow = false
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    func applyOpacity(_ preset: WidgetOpacityPreset) {
        alphaValue = preset.alphaValue
        isOpaque = false
    }

    func updateWindowFrame(width: CGFloat, height: CGFloat, animated: Bool = false) {
        let target = Self.computeWindowFrame(width: width, height: height)
        setFrame(target, display: true, animate: animated)
    }

    static func computeWindowFrame(width: CGFloat, height: CGFloat) -> NSRect {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)
        let settings = WidgetSettings.shared

        let maxAllowedWidth = max(minWidth, visible.width - 16)
        let clampedW = min(max(width, minWidth), maxAllowedWidth)
        // Always span full top-to-bottom (aligned with BatteryWidget at top, clear of MatrixDock at bottom)
        let y = visible.minY + bottomDockClearance
        let fullH = max(minHeight, visible.maxY - edgeInsetTop - y)

        if settings.useCustomOrigin {
            let maxX = max(visible.minX + 8, visible.maxX - clampedW - 8)
            let x = min(max(settings.customOrigin.x, visible.minX + 8), maxX)
            return NSRect(x: x, y: y, width: clampedW, height: fullH)
        }

        let x = visible.origin.x + edgeInsetLeft
        return NSRect(x: x, y: y, width: clampedW, height: fullH)
    }
}
