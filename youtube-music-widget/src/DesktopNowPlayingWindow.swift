import AppKit

final class DesktopNowPlayingWindow: NSWindow {
    static let desktopPinnedLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )
    static let horizontalGapFromWeather: CGFloat = 10
    static let rightEdgeInset: CGFloat = 16

    private(set) var isFloatingMode: Bool = false

    init() {
        let initialFrame = DesktopNowPlayingWindow.computeDockedFrame()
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
        isMovable = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false

        applyMode(floating: NowPlayingSettings.shared.floatingMode)
        applyOpacity(NowPlayingSettings.shared.opacityPreset)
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

    func applyOpacity(_ preset: NowPlayingOpacityPreset) {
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

    static let verticalGapFromWeather: CGFloat = 10

    static func computeDockedFrame() -> NSRect {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)

        // Option A Wide Deck: permanently locked across the TOP of Column 2 + Column 3 (690 × 451 px),
        // flush with AntigravityWidget's top edge (y=39), spanning from Calendar's left to Weather's right,
        // and sitting 10px above Calendar & Weather!
        let agy = NowPlayingSettings.liveAntigravityWidgetFrame()
        let cal = NowPlayingSettings.liveCalendarWidgetFrame()
        let weather = NowPlayingSettings.liveWeatherWidgetFrame()

        let topY = agy?.maxY ?? (visible.maxY - 14)
        let leftX = cal?.minX ?? (agy.map { $0.maxX + 10 } ?? 624)
        let rightX = weather?.maxX ?? (leftX + 690)
        let width = max(480, rightX - leftX)

        if let wFrame = weather {
            let bottomY = wFrame.maxY + verticalGapFromWeather
            let h = max(300, topY - bottomY)
            return NSRect(x: leftX, y: bottomY, width: width, height: h)
        }

        return NSRect(x: leftX, y: topY - 451, width: width, height: 451)
    }
}
