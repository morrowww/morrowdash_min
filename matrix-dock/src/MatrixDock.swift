import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import CoreImage
import CoreText
import Foundation
import IOKit.ps
import Network
import UniformTypeIdentifiers

// MARK: - Color Helpers

extension NSColor {
    static func fromHex(_ hex: String, alpha: CGFloat = 1.0) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - Config & Data Models

struct DockTheme: Codable {
    var pill_bg: String
    var pill_alpha: CGFloat
    var pill_border: String
    var pill_border_alpha: CGFloat
    var accent: String
    var icon_active: String
    var icon_running: String
    var icon_idle: String
    var icon_hover: String
    var badge_bg: String
    var badge_text: String
    var divider: String
    var prompt: String

    static let pitchPlasma = DockTheme(
        pill_bg: "#050506",
        pill_alpha: 0.99,
        pill_border: "#16181B",
        pill_border_alpha: 1.0,
        accent: "#3DAEE9",
        icon_active: "#EFF0F1",
        icon_running: "#BDC3C7",
        icon_idle: "#6E767E",
        icon_hover: "#FFFFFF",
        badge_bg: "#DA4453",
        badge_text: "#FFFFFF",
        divider: "#24272B",
        prompt: "#3DAEE9"
    )

    init(
        pill_bg: String,
        pill_alpha: CGFloat,
        pill_border: String,
        pill_border_alpha: CGFloat,
        accent: String = "#3DAEE9",
        icon_active: String,
        icon_running: String,
        icon_idle: String,
        icon_hover: String,
        badge_bg: String,
        badge_text: String,
        divider: String,
        prompt: String
    ) {
        self.pill_bg = pill_bg
        self.pill_alpha = pill_alpha
        self.pill_border = pill_border
        self.pill_border_alpha = pill_border_alpha
        self.accent = accent
        self.icon_active = icon_active
        self.icon_running = icon_running
        self.icon_idle = icon_idle
        self.icon_hover = icon_hover
        self.badge_bg = badge_bg
        self.badge_text = badge_text
        self.divider = divider
        self.prompt = prompt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockTheme.pitchPlasma
        pill_bg = try c.decodeIfPresent(String.self, forKey: .pill_bg) ?? d.pill_bg
        pill_alpha = try c.decodeIfPresent(CGFloat.self, forKey: .pill_alpha) ?? d.pill_alpha
        pill_border = try c.decodeIfPresent(String.self, forKey: .pill_border) ?? d.pill_border
        pill_border_alpha = try c.decodeIfPresent(CGFloat.self, forKey: .pill_border_alpha) ?? d.pill_border_alpha
        accent = try c.decodeIfPresent(String.self, forKey: .accent) ?? d.accent
        icon_active = try c.decodeIfPresent(String.self, forKey: .icon_active) ?? d.icon_active
        icon_running = try c.decodeIfPresent(String.self, forKey: .icon_running) ?? d.icon_running
        icon_idle = try c.decodeIfPresent(String.self, forKey: .icon_idle) ?? d.icon_idle
        icon_hover = try c.decodeIfPresent(String.self, forKey: .icon_hover) ?? d.icon_hover
        badge_bg = try c.decodeIfPresent(String.self, forKey: .badge_bg) ?? d.badge_bg
        badge_text = try c.decodeIfPresent(String.self, forKey: .badge_text) ?? d.badge_text
        divider = try c.decodeIfPresent(String.self, forKey: .divider) ?? d.divider
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? d.prompt
    }
}

struct DockConfig: Codable {
    var pinned_apps: [String]
    var hidden_apps: [String]
    var recent_apps: [String]
    var max_recent_apps: Int
    var show_tooltips: Bool
    var bottom_offset: CGFloat
    var icon_size: CGFloat
    var panel_height: CGFloat
    var icon_style: String        // "plasma" (Breeze Linux icons), "stealth", or "color"
    var clock_24h: Bool
    var theme: DockTheme

    static let defaultConfig = DockConfig(
        pinned_apps: ["Finder", "Firefox", "Messages", "Notes", "iPhone Mirroring", "System Settings", "Ghostty"],
        hidden_apps: [],
        recent_apps: [],
        max_recent_apps: 3,
        show_tooltips: true,
        bottom_offset: 0,
        icon_size: 26,
        panel_height: 46,
        icon_style: "color",
        clock_24h: false,
        theme: .pitchPlasma
    )

    init(
        pinned_apps: [String],
        hidden_apps: [String] = [],
        recent_apps: [String] = [],
        max_recent_apps: Int = 3,
        show_tooltips: Bool,
        bottom_offset: CGFloat,
        icon_size: CGFloat,
        panel_height: CGFloat,
        icon_style: String,
        clock_24h: Bool,
        theme: DockTheme
    ) {
        self.pinned_apps = pinned_apps
        self.hidden_apps = hidden_apps
        self.recent_apps = recent_apps
        self.max_recent_apps = max_recent_apps
        self.show_tooltips = show_tooltips
        self.bottom_offset = bottom_offset
        self.icon_size = icon_size
        self.panel_height = panel_height
        self.icon_style = icon_style
        self.clock_24h = clock_24h
        self.theme = theme
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockConfig.defaultConfig
        pinned_apps = try c.decodeIfPresent([String].self, forKey: .pinned_apps) ?? d.pinned_apps
        hidden_apps = try c.decodeIfPresent([String].self, forKey: .hidden_apps) ?? d.hidden_apps
        recent_apps = try c.decodeIfPresent([String].self, forKey: .recent_apps) ?? d.recent_apps
        max_recent_apps = try c.decodeIfPresent(Int.self, forKey: .max_recent_apps) ?? d.max_recent_apps
        show_tooltips = try c.decodeIfPresent(Bool.self, forKey: .show_tooltips) ?? d.show_tooltips
        bottom_offset = try c.decodeIfPresent(CGFloat.self, forKey: .bottom_offset) ?? d.bottom_offset
        icon_size = try c.decodeIfPresent(CGFloat.self, forKey: .icon_size) ?? d.icon_size
        panel_height = try c.decodeIfPresent(CGFloat.self, forKey: .panel_height) ?? d.panel_height
        icon_style = try c.decodeIfPresent(String.self, forKey: .icon_style) ?? d.icon_style
        clock_24h = try c.decodeIfPresent(Bool.self, forKey: .clock_24h) ?? d.clock_24h
        theme = try c.decodeIfPresent(DockTheme.self, forKey: .theme) ?? d.theme
    }
}

enum DockSection: Equatable {
    case pinned
    case recent
}

struct DockAppItem {
    var id: String
    var displayName: String
    var section: DockSection
    var bundleID: String?
    var bundleURL: URL?
    var runningApp: NSRunningApplication?
    var isActive: Bool
    var badge: String
    var normalIcon: NSImage
    var highlightIcon: NSImage
}

// MARK: - KDE Plasma Breeze & Stealth Icon Provider

final class PlasmaIconCache {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var cache: [String: (normal: NSImage, highlight: NSImage)] = [:]

    func clear() {
        cache.removeAll()
    }

    func icons(for bundleURL: URL?, appName: String, style: String, accentHex: String) -> (normal: NSImage, highlight: NSImage) {
        let key = "\(style):\(accentHex):\(bundleURL?.path ?? "name:\(appName)")"
        if let hit = cache[key] {
            return hit
        }

        let source: NSImage
        if let path = bundleURL?.path, FileManager.default.fileExists(atPath: path) {
            source = NSWorkspace.shared.icon(forFile: path)
        } else {
            source = NSWorkspace.shared.icon(for: .applicationBundle)
        }

        let pair: (NSImage, NSImage)
        if style == "color" {
            pair = (source, source)
        } else if style == "plasma" {
            let n = makePlasmaToned(from: source, bright: false) ?? source
            let h = makePlasmaToned(from: source, bright: true) ?? source
            pair = (n, h)
        } else {
            let n = makeStealthBlack(from: source, bright: false) ?? source
            let h = makeStealthBlack(from: source, bright: true) ?? source
            pair = (n, h)
        }

        cache[key] = pair
        return pair
    }

    private func makeBreezeVectorIcon(for appName: String, bright: Bool, accentHex: String) -> NSImage? {
        let low = appName.lowercased()
        let accent = NSColor.fromHex(accentHex)
        let size = NSSize(width: 64, height: 64)

        if low == "finder" {
            return NSImage(size: size, flipped: false) { _ in
                let back = NSBezierPath()
                back.move(to: NSPoint(x: 6, y: 12))
                back.line(to: NSPoint(x: 6, y: 50))
                back.line(to: NSPoint(x: 24, y: 50))
                back.line(to: NSPoint(x: 30, y: 44))
                back.line(to: NSPoint(x: 58, y: 44))
                back.line(to: NSPoint(x: 58, y: 12))
                back.close()
                NSColor.fromHex(bright ? "#2980B9" : "#1D6FA5").setFill()
                back.fill()

                let paper = NSBezierPath(roundedRect: NSRect(x: 10, y: 36, width: 44, height: 6), xRadius: 1, yRadius: 1)
                NSColor.fromHex("#EFF0F1", alpha: 0.92).setFill()
                paper.fill()

                let front = NSBezierPath()
                front.move(to: NSPoint(x: 6, y: 10))
                front.line(to: NSPoint(x: 6, y: 39))
                front.line(to: NSPoint(x: 26, y: 39))
                front.line(to: NSPoint(x: 31, y: 43))
                front.line(to: NSPoint(x: 58, y: 43))
                front.line(to: NSPoint(x: 58, y: 10))
                front.close()
                let grad = NSGradient(
                    starting: NSColor.fromHex(bright ? "#56C3FA" : "#3DAEE9"),
                    ending: NSColor.fromHex(bright ? "#299AD4" : "#2285C4")
                )
                grad?.draw(in: front, angle: -90)

                NSColor.fromHex("#175680").setFill()
                NSBezierPath(rect: NSRect(x: 6, y: 10, width: 52, height: 2.5)).fill()
                return true
            }
        }

        if low == "ghostty" || low == "terminal" || low == "iterm2" || low == "iterm" || low == "kitty" || low == "alacritty" || low == "wezterm" {
            return NSImage(size: size, flipped: false) { _ in
                let win = NSBezierPath(roundedRect: NSRect(x: 6, y: 8, width: 52, height: 48), xRadius: 4, yRadius: 4)
                NSColor.fromHex(bright ? "#15181B" : "#101214").setFill()
                win.fill()

                let bar = NSBezierPath(roundedRect: NSRect(x: 6, y: 45, width: 52, height: 11), xRadius: 3, yRadius: 3)
                NSColor.fromHex("#25292E").setFill()
                bar.fill()
                accent.setFill()
                NSBezierPath(rect: NSRect(x: 6, y: 44, width: 52, height: 2)).fill()

                let chevron = NSBezierPath()
                chevron.move(to: NSPoint(x: 16, y: 34))
                chevron.line(to: NSPoint(x: 26, y: 26))
                chevron.line(to: NSPoint(x: 16, y: 18))
                chevron.lineWidth = 4.0
                chevron.lineCapStyle = .round
                chevron.lineJoinStyle = .round
                NSColor.fromHex(bright ? "#FFFFFF" : "#EFF0F1").setStroke()
                chevron.stroke()

                accent.setFill()
                NSBezierPath(roundedRect: NSRect(x: 31, y: 18, width: 16, height: 4), xRadius: 1, yRadius: 1).fill()

                NSColor.fromHex("#4D545C").setStroke()
                win.lineWidth = 1.8
                win.stroke()
                return true
            }
        }

        if low == "notes" {
            return NSImage(size: size, flipped: false) { _ in
                let page = NSBezierPath(roundedRect: NSRect(x: 10, y: 8, width: 44, height: 48), xRadius: 3, yRadius: 3)
                NSColor.fromHex(bright ? "#F7DC6F" : "#F1C40F").setFill()
                page.fill()

                NSColor.fromHex("#D4AC0D").setFill()
                NSBezierPath(rect: NSRect(x: 10, y: 46, width: 44, height: 10)).fill()

                NSColor.fromHex("#5D4E07", alpha: 0.55).setFill()
                NSBezierPath(rect: NSRect(x: 16, y: 36, width: 32, height: 2.5)).fill()
                NSBezierPath(rect: NSRect(x: 16, y: 28, width: 28, height: 2.5)).fill()
                NSBezierPath(rect: NSRect(x: 16, y: 20, width: 22, height: 2.5)).fill()
                return true
            }
        }

        if low == "safari" {
            return NSImage(size: size, flipped: false) { _ in
                let circle = NSBezierPath(ovalIn: NSRect(x: 8, y: 8, width: 48, height: 48))
                let grad = NSGradient(
                    starting: NSColor.fromHex(bright ? "#4FC3F7" : "#3DAEE9"),
                    ending: NSColor.fromHex("#1D6FA5")
                )
                grad?.draw(in: circle, angle: -90)

                NSColor.white.withAlphaComponent(0.85).setStroke()
                let ring = NSBezierPath(ovalIn: NSRect(x: 20, y: 10, width: 24, height: 44))
                ring.lineWidth = 2.2
                ring.stroke()
                let eq = NSBezierPath()
                eq.move(to: NSPoint(x: 10, y: 32))
                eq.line(to: NSPoint(x: 54, y: 32))
                eq.lineWidth = 2.2
                eq.stroke()
                return true
            }
        }

        if low == "activity monitor" {
            return NSImage(size: size, flipped: false) { _ in
                let box = NSBezierPath(roundedRect: NSRect(x: 6, y: 10, width: 52, height: 44), xRadius: 4, yRadius: 4)
                NSColor.fromHex("#14171A").setFill()
                box.fill()
                NSColor.fromHex("#4D545C").setStroke()
                box.lineWidth = 2
                box.stroke()

                let wave = NSBezierPath()
                wave.move(to: NSPoint(x: 11, y: 28))
                wave.line(to: NSPoint(x: 21, y: 28))
                wave.line(to: NSPoint(x: 27, y: 42))
                wave.line(to: NSPoint(x: 34, y: 18))
                wave.line(to: NSPoint(x: 41, y: 35))
                wave.line(to: NSPoint(x: 47, y: 28))
                wave.line(to: NSPoint(x: 53, y: 28))
                wave.lineWidth = 3.2
                wave.lineJoinStyle = .round
                wave.lineCapStyle = .round
                NSColor.fromHex("#1CDC9A").setStroke()
                wave.stroke()
                return true
            }
        }

        return nil
    }

    private func makePlasmaToned(from image: NSImage, bright: Bool) -> NSImage? {
        let pixelDim = 96
        var proposedRect = NSRect(x: 0, y: 0, width: pixelDim, height: pixelDim)
        guard let cgSource = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }
        let inputCI = CIImage(cgImage: cgSource)
        let unpremul = inputCI.applyingFilter("CIUnpremultiply")
        let adjusted = unpremul.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: bright ? 0.96 : 0.72,
            kCIInputContrastKey: 1.06,
            kCIInputBrightnessKey: bright ? 0.03 : -0.04,
        ])
        let outCI = adjusted.applyingFilter("CIPremultiply")
        guard let cgOut = ciContext.createCGImage(outCI, from: inputCI.extent) else { return nil }
        let res = NSImage(cgImage: cgOut, size: NSSize(width: 48, height: 48))
        res.isTemplate = false
        return res
    }

    private func makeStealthBlack(from image: NSImage, bright: Bool) -> NSImage? {
        let pixelDim = 128
        var proposedRect = NSRect(x: 0, y: 0, width: pixelDim, height: pixelDim)
        guard let cgSource = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }
        let inputCI = CIImage(cgImage: cgSource)
        let unpremul = inputCI.applyingFilter("CIUnpremultiply")
        let mono = unpremul.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 0.0,
            kCIInputContrastKey: bright ? 1.24 : 1.20,
            kCIInputBrightnessKey: 0.0,
        ])
        let toned = mono.applyingFilter("CIToneCurve", parameters: [
            "inputPoint0": CIVector(x: 0.0, y: 0.0),
            "inputPoint1": CIVector(x: 0.25, y: bright ? 0.06 : 0.04),
            "inputPoint2": CIVector(x: 0.50, y: bright ? 0.16 : 0.11),
            "inputPoint3": CIVector(x: 0.75, y: bright ? 0.40 : 0.30),
            "inputPoint4": CIVector(x: 1.0, y: bright ? 0.76 : 0.62),
        ])
        let outputCI = toned.applyingFilter("CIPremultiply")
        guard let cgOut = ciContext.createCGImage(outputCI, from: inputCI.extent) else { return nil }
        let result = NSImage(cgImage: cgOut, size: NSSize(width: 64, height: 64))
        result.isTemplate = false
        return result
    }
}

// MARK: - Pitch-Dark Tooltip Panel

final class BreezeTooltipPanel: NSPanel {
    private let label = NSTextField(labelWithString: "")
    private let container = NSView()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 26),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.ignoresMouseEvents = true
        self.hidesOnDeactivate = false

        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.fromHex("#08090B", alpha: 0.98).cgColor
        container.layer?.borderColor = NSColor.fromHex("#2A2E33", alpha: 1.0).cgColor
        container.layer?.borderWidth = 1.0
        container.layer?.cornerRadius = 4.0

        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = NSColor.fromHex("#EFF0F1")
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail

        container.addSubview(label)
        self.contentView = container
    }

    func show(text: String, above screenPoint: NSPoint, accentHex: String = "#3DAEE9") {
        container.layer?.borderColor = NSColor.fromHex("#282C32", alpha: 1.0).cgColor
        label.stringValue = text
        label.sizeToFit()
        let padX: CGFloat = 10
        let w = ceil(label.frame.width) + padX * 2
        let h: CGFloat = 25

        let screen = NSScreen.screens.first ?? NSScreen.main
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = round(screenPoint.x - w / 2.0)
        x = max(screenFrame.minX + 6, min(screenFrame.maxX - w - 6, x))
        let origin = NSPoint(x: x, y: round(screenPoint.y + 6))

        setFrame(NSRect(origin: origin, size: NSSize(width: w, height: h)), display: true)
        container.frame = NSRect(x: 0, y: 0, width: w, height: h)
        label.frame = NSRect(x: padX, y: round((h - label.frame.height) / 2.0), width: w - padX * 2, height: label.frame.height)
        orderFront(nil)
    }

    func hideTooltip() {
        orderOut(nil)
    }
}

// MARK: - KDE Plasma Kickoff Application Launcher Popup

struct InstalledAppEntry {
    let name: String
    let url: URL
}

final class DragGhostPanel: NSPanel {
    private let container = NSView()
    private let iconView = NSImageView()
    private var accentHex = "#3DAEE9"

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 48, height: 48),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 3)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.ignoresMouseEvents = true
        self.hidesOnDeactivate = false

        container.frame = NSRect(x: 0, y: 0, width: 48, height: 48)
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        container.layer?.backgroundColor = NSColor.fromHex("#0D1014", alpha: 0.92).cgColor
        container.layer?.borderColor = NSColor.fromHex("#3A4048", alpha: 0.95).cgColor
        container.layer?.borderWidth = 1.5

        iconView.frame = NSRect(x: 9, y: 9, width: 30, height: 30)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        container.addSubview(iconView)

        self.contentView = container
    }

    func show(icon: NSImage, at screenPoint: NSPoint, accentHex: String) {
        self.accentHex = accentHex
        iconView.image = icon
        setOverDropZone(false)
        move(to: screenPoint)
        orderFront(nil)
    }

    func move(to screenPoint: NSPoint) {
        setFrameOrigin(NSPoint(x: round(screenPoint.x - 24), y: round(screenPoint.y - 24)))
    }

    func setOverDropZone(_ over: Bool) {
        if over {
            container.layer?.backgroundColor = NSColor.fromHex("#13202B", alpha: 0.96).cgColor
            container.layer?.borderColor = NSColor.fromHex(accentHex, alpha: 1.0).cgColor
        } else {
            container.layer?.backgroundColor = NSColor.fromHex("#0D1014", alpha: 0.88).cgColor
            container.layer?.borderColor = NSColor.fromHex("#3A4048", alpha: 0.90).cgColor
        }
    }

    func hideGhost() {
        orderOut(nil)
    }
}

final class KickoffRowView: NSView {
    let app: InstalledAppEntry
    let icon: NSImage
    var accent: NSColor
    var onLaunch: ((InstalledAppEntry) -> Void)?
    var onDragBegan: ((InstalledAppEntry, NSImage, NSPoint) -> Void)?
    var onDragMoved: ((InstalledAppEntry, NSPoint) -> Void)?
    var onDragEnded: ((InstalledAppEntry, NSPoint) -> Void)?
    var onRightClick: ((InstalledAppEntry, NSEvent, NSView) -> Void)?

    private var isHovered = false { didSet { needsDisplay = true } }
    private var isDraggingRow = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(app: InstalledAppEntry, icon: NSImage, accent: NSColor, frame: NSRect) {
        self.app = app
        self.icon = icon
        self.accent = accent
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(app, event, self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(app, event, self)
            return
        }

        guard let win = self.window else {
            onLaunch?(app)
            return
        }

        let startScreen = NSEvent.mouseLocation
        var dragStarted = false
        let dragThreshold: CGFloat = 5.0

        func beginDrag(at point: NSPoint) {
            guard !dragStarted else { return }
            dragStarted = true
            self.isDraggingRow = true
            self.onDragBegan?(self.app, self.icon, point)
        }

        // Holding for 0.26s lifts the icon ready to drop on the bar without opening the app
        let holdTimer = Timer(timeInterval: 0.26, repeats: false) { _ in
            beginDrag(at: NSEvent.mouseLocation)
        }
        RunLoop.main.add(holdTimer, forMode: .common)

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self = self, let nextEvent = nextEvent else {
                holdTimer.invalidate()
                stop.pointee = true
                return
            }
            let curScreen = NSEvent.mouseLocation
            switch nextEvent.type {
            case .leftMouseDragged:
                let dist = hypot(curScreen.x - startScreen.x, curScreen.y - startScreen.y)
                if !dragStarted && dist >= dragThreshold {
                    holdTimer.invalidate()
                    beginDrag(at: curScreen)
                }
                if dragStarted {
                    self.onDragMoved?(self.app, curScreen)
                }
            case .leftMouseUp:
                holdTimer.invalidate()
                if dragStarted {
                    self.isDraggingRow = false
                    self.onDragEnded?(self.app, curScreen)
                } else {
                    self.onLaunch?(self.app)
                }
                stop.pointee = true
            default:
                break
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isDraggingRow {
            accent.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 4, yRadius: 4).fill()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.11).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 4, yRadius: 4).fill()
            accent.withAlphaComponent(0.55).setStroke()
            let strokePath = NSBezierPath(roundedRect: bounds.insetBy(dx: 4.5, dy: 1.5), xRadius: 4, yRadius: 4)
            strokePath.lineWidth = 1
            strokePath.stroke()
        }
        let iconSize: CGFloat = 22
        let iconRect = NSRect(x: 12, y: round((bounds.height - iconSize) / 2.0), width: iconSize, height: iconSize)
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: isDraggingRow ? 0.45 : 1.0)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: isHovered ? .medium : .regular),
            .foregroundColor: NSColor.fromHex(isDraggingRow ? "#7E8790" : (isHovered ? "#FFFFFF" : "#E6E9EC")),
        ]
        let str = NSAttributedString(string: app.name, attributes: attrs)
        let sz = str.size()
        let textRect = NSRect(x: 42, y: round((bounds.height - sz.height) / 2.0), width: bounds.width - 52, height: sz.height)
        str.draw(in: textRect)
    }
}

enum SpotlightItemKind {
    case app(InstalledAppEntry)
    case file(URL, subtitle: String)
    case setting(title: String, paneURL: String)
    case calc(expression: String, result: String)
}

struct SpotlightResultItem {
    let title: String
    let subtitle: String
    let icon: NSImage
    let kind: SpotlightItemKind
}

final class KickoffSectionHeaderView: NSView {
    private let title: String
    init(title: String, frame: NSRect) {
        self.title = title
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: NSColor.fromHex("#6E767E"),
        ]
        let str = NSAttributedString(string: title, attributes: attrs)
        str.draw(at: NSPoint(x: 12, y: 4))
    }
}

final class SpotlightRowView: NSView {
    let resultItem: SpotlightResultItem
    let accent: NSColor
    var isSelected: Bool = false { didSet { if oldValue != isSelected { needsDisplay = true } } }
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isDraggingRow = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    var onActivate: ((SpotlightResultItem) -> Void)?
    var onDragAppBegan: ((InstalledAppEntry, NSImage, NSPoint) -> Void)?
    var onDragAppMoved: ((InstalledAppEntry, NSPoint) -> Void)?
    var onDragAppEnded: ((InstalledAppEntry, NSPoint) -> Void)?
    var onRightClick: ((SpotlightResultItem, NSEvent, NSView) -> Void)?

    init(item: SpotlightResultItem, accent: NSColor, frame: NSRect) {
        self.resultItem = item
        self.accent = accent
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(resultItem, event, self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(resultItem, event, self)
            return
        }

        // Only app rows support drag-to-pin onto the MatrixDock bar
        guard case .app(let appEntry) = resultItem.kind, let win = self.window else {
            onActivate?(resultItem)
            return
        }

        let startScreen = NSEvent.mouseLocation
        var dragStarted = false
        let dragThreshold: CGFloat = 5.0

        func beginDrag(at point: NSPoint) {
            guard !dragStarted else { return }
            dragStarted = true
            self.isDraggingRow = true
            self.onDragAppBegan?(appEntry, self.resultItem.icon, point)
        }

        let holdTimer = Timer(timeInterval: 0.26, repeats: false) { _ in
            beginDrag(at: NSEvent.mouseLocation)
        }
        RunLoop.main.add(holdTimer, forMode: .common)

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self = self, let nextEvent = nextEvent else {
                holdTimer.invalidate()
                stop.pointee = true
                return
            }
            let curScreen = NSEvent.mouseLocation
            switch nextEvent.type {
            case .leftMouseDragged:
                let dist = hypot(curScreen.x - startScreen.x, curScreen.y - startScreen.y)
                if !dragStarted && dist >= dragThreshold {
                    holdTimer.invalidate()
                    beginDrag(at: curScreen)
                }
                if dragStarted {
                    self.onDragAppMoved?(appEntry, curScreen)
                }
            case .leftMouseUp:
                holdTimer.invalidate()
                if dragStarted {
                    self.isDraggingRow = false
                    self.onDragAppEnded?(appEntry, curScreen)
                } else {
                    self.onActivate?(self.resultItem)
                }
                stop.pointee = true
            default:
                break
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let hi = isHovered || isSelected
        if isDraggingRow {
            accent.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 4, yRadius: 4).fill()
        } else if hi {
            NSColor.white.withAlphaComponent(isSelected ? 0.13 : 0.09).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 4, yRadius: 4).fill()
            accent.withAlphaComponent(isSelected ? 0.72 : 0.40).setStroke()
            let strokePath = NSBezierPath(roundedRect: bounds.insetBy(dx: 4.5, dy: 1.5), xRadius: 4, yRadius: 4)
            strokePath.lineWidth = 1
            strokePath.stroke()
        }

        let iconSize: CGFloat = 22
        let iconRect = NSRect(x: 12, y: round((bounds.height - iconSize) / 2.0), width: iconSize, height: iconSize)
        NSGraphicsContext.current?.imageInterpolation = .high
        resultItem.icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: isDraggingRow ? 0.45 : 1.0)

        let hasSub = !resultItem.subtitle.isEmpty
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: hi ? .medium : .regular),
            .foregroundColor: NSColor.fromHex(isDraggingRow ? "#7E8790" : (hi ? "#FFFFFF" : "#E6E9EC")),
        ]
        let titleStr = NSAttributedString(string: resultItem.title, attributes: titleAttrs)
        let tSz = titleStr.size()
        let maxW = bounds.width - 52

        if hasSub {
            let titleY = round(bounds.height / 2.0) - 1
            titleStr.draw(with: NSRect(x: 42, y: titleY, width: maxW, height: tSz.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.0, weight: .regular),
                .foregroundColor: NSColor.fromHex(hi ? "#9CA7B2" : "#6E767E"),
            ]
            let subStr = NSAttributedString(string: resultItem.subtitle, attributes: subAttrs)
            let sSz = subStr.size()
            let subY = round(bounds.height / 2.0) - sSz.height - 1
            subStr.draw(with: NSRect(x: 42, y: subY, width: maxW, height: sSz.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        } else {
            let textRect = NSRect(x: 42, y: round((bounds.height - tSz.height) / 2.0), width: maxW, height: tSz.height)
            titleStr.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }
}

final class KickoffLauncherPanel: NSPanel, NSTextFieldDelegate {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private let root = NSView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let listContainer = NSView()

    private var allApps: [InstalledAppEntry] = []
    private var spotlightFiles: [SpotlightResultItem] = []
    private var displayedRows: [SpotlightRowView] = []
    private var selectedIndex: Int = 0
    private var accentHex = "#3DAEE9"
    private var iconStyle = "plasma"
    private weak var iconCache: PlasmaIconCache?

    private let searchQueue = DispatchQueue(label: "com.local.matrixdock.spotlight", qos: .userInitiated)
    private var searchWorkItem: DispatchWorkItem?
    private var activeSearchGen: Int = 0

    private static let settingsPanes: [(title: String, keywords: String, paneURL: String)] = [
        ("Wi-Fi Settings", "wifi wireless internet network", "x-apple.systempreferences:com.apple.wifi-settings-extension"),
        ("Bluetooth Settings", "bluetooth devices airpods headphones", "x-apple.systempreferences:com.apple.BluetoothSettings"),
        ("Network Settings", "network ethernet vpn dns", "x-apple.systempreferences:com.apple.Network-Settings.extension"),
        ("Sound Settings", "sound audio volume speaker mic microphone", "x-apple.systempreferences:com.apple.Sound-Settings.extension"),
        ("Displays Settings", "display screen resolution brightness monitor", "x-apple.systempreferences:com.apple.Displays-Settings.extension"),
        ("Battery Settings", "battery power energy low power", "x-apple.systempreferences:com.apple.Battery-Settings.extension"),
        ("Notifications Settings", "notifications alerts badges do not disturb", "x-apple.systempreferences:com.apple.Notifications-Settings.extension"),
        ("Accessibility Settings", "accessibility permissions voiceover zoom", "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
        ("Privacy & Security", "privacy security firewall filevault lockdown", "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"),
        ("Desktop & Dock", "desktop dock wallpaper hot corners stage manager", "x-apple.systempreferences:com.apple.Desktop-Settings.extension"),
        ("Keyboard Settings", "keyboard shortcuts input text", "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
        ("Trackpad Settings", "trackpad gestures mouse scroll", "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"),
        ("Date & Time", "date time timezone clock", "x-apple.systempreferences:com.apple.Date-Time-Settings.extension"),
        ("Software Update", "software update macos upgrade", "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"),
        ("Storage Settings", "storage disk space cleanup", "x-apple.systempreferences:com.apple.settings.Storage"),
        ("Appearance Settings", "appearance dark mode light accent", "x-apple.systempreferences:com.apple.Appearance-Settings.extension"),
    ]

    var onLaunchApp: ((URL) -> Void)?
    var onOpenFile: ((URL) -> Void)?
    var onOpenURLString: ((String) -> Void)?
    var onDragAppBegan: ((InstalledAppEntry, NSImage, NSPoint) -> Void)?
    var onDragAppMoved: ((InstalledAppEntry, NSPoint) -> Void)?
    var onDragAppEnded: ((InstalledAppEntry, NSPoint) -> Void)?
    var onRowRightClick: ((InstalledAppEntry, NSEvent, NSView) -> Void)?
    var onFileRightClick: ((URL, NSEvent, NSView) -> Void)?
    var onPowerAction: ((String) -> Void)?
    var onCloseRequested: (() -> Void)?

    init(iconCache: PlasmaIconCache) {
        self.iconCache = iconCache
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 376, height: 486),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.appearance = NSAppearance(named: .darkAqua)
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false

        setupUI()
    }

    private func setupUI() {
        let w: CGFloat = 376
        let h: CGFloat = 486
        root.frame = NSRect(x: 0, y: 0, width: w, height: h)
        root.wantsLayer = true
        root.layer?.cornerRadius = 6
        root.layer?.masksToBounds = true
        root.layer?.backgroundColor = NSColor.fromHex("#07080A", alpha: 0.99).cgColor
        root.layer?.borderColor = NSColor.fromHex("#1F2328", alpha: 1.0).cgColor
        root.layer?.borderWidth = 1.0

        // Search box right at the top (clean Spotlight feel — no redundant Favorites tab!)
        let searchBox = NSView(frame: NSRect(x: 12, y: h - 46, width: w - 24, height: 34))
        searchBox.wantsLayer = true
        searchBox.layer?.backgroundColor = NSColor.fromHex("#020304", alpha: 1.0).cgColor
        searchBox.layer?.borderColor = NSColor.fromHex("#2A323B", alpha: 1.0).cgColor
        searchBox.layer?.borderWidth = 1.0
        searchBox.layer?.cornerRadius = 6
        root.addSubview(searchBox)

        let searchIcon = NSImageView(frame: NSRect(x: 9, y: 9, width: 15, height: 15))
        if let sym = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            searchIcon.image = sym.withSymbolConfiguration(cfg)
            searchIcon.contentTintColor = NSColor.fromHex("#7A8591")
        }
        searchBox.addSubview(searchIcon)

        searchField.frame = NSRect(x: 30, y: 6, width: w - 62, height: 22)
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 13.0)
        searchField.textColor = NSColor.fromHex("#EFF0F1")
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search apps, files, settings, math…",
            attributes: [
                .foregroundColor: NSColor.fromHex("#6E767E"),
                .font: NSFont.systemFont(ofSize: 13.0),
            ]
        )
        searchField.delegate = self
        searchBox.addSubview(searchField)

        let topLine = NSView(frame: NSRect(x: 0, y: h - 55, width: w, height: 1))
        topLine.wantsLayer = true
        topLine.layer?.backgroundColor = NSColor.fromHex("#181B20").cgColor
        root.addSubview(topLine)

        scrollView.frame = NSRect(x: 4, y: 46, width: w - 8, height: h - 103)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = listContainer
        root.addSubview(scrollView)

        let footerLine = NSView(frame: NSRect(x: 0, y: 44, width: w, height: 1))
        footerLine.wantsLayer = true
        footerLine.layer?.backgroundColor = NSColor.fromHex("#1B1E23").cgColor
        root.addSubview(footerLine)

        let footer = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 44))
        footer.wantsLayer = true
        footer.layer?.backgroundColor = NSColor.fromHex("#0B0C0F", alpha: 1.0).cgColor
        root.addSubview(footer)

        let actions: [(title: String, tag: String)] = [
            ("Sleep", "sleep"),
            ("Lock", "lock"),
            ("Restart", "restart"),
            ("Shut Down", "shutdown"),
        ]
        let btnW = (w - 16) / CGFloat(actions.count)
        for (i, act) in actions.enumerated() {
            let b = NSButton(frame: NSRect(x: 8 + CGFloat(i) * btnW, y: 8, width: btnW - 4, height: 28))
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.cornerRadius = 4
            b.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.05).cgColor
            b.attributedTitle = NSAttributedString(
                string: act.title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                    .foregroundColor: NSColor.fromHex(act.tag == "shutdown" ? "#DA4453" : "#D6DCE2"),
                ]
            )
            b.target = self
            b.action = #selector(powerButtonClicked(_:))
            b.identifier = NSUserInterfaceItemIdentifier(act.tag)
            footer.addSubview(b)
        }

        self.contentView = root
    }

    @objc private func powerButtonClicked(_ sender: NSButton) {
        guard let tag = sender.identifier?.rawValue else { return }
        onCloseRequested?()
        onPowerAction?(tag)
    }

    func showLauncher(
        aboveBottomLeft origin: NSPoint,
        favorites: [String],
        installedApps: [InstalledAppEntry],
        iconStyle: String,
        accentHex: String
    ) {
        self.allApps = installedApps
        self.iconStyle = iconStyle
        self.accentHex = accentHex
        self.searchField.stringValue = ""
        self.spotlightFiles = []
        self.selectedIndex = 0
        self.activeSearchGen += 1
        self.searchWorkItem?.cancel()
        reloadList(resetScroll: true)

        setFrameOrigin(NSPoint(x: origin.x, y: origin.y))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(searchField)
    }

    func updateFavorites(_ favorites: [String]) {
        // Favorites tab removed; pinned apps live directly on MatrixDock
    }

    func updateInstalledApps(_ apps: [InstalledAppEntry]) {
        self.allApps = apps
        if isVisible {
            reloadList(resetScroll: false)
        }
    }

    private func evaluateMath(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 3, s.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/")) != nil else { return nil }
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/() ")
        guard s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard s.rangeOfCharacter(from: .decimalDigits) != nil else { return nil }

        let chars = Array(s.filter { $0 != " " })
        var idx = 0

        func parseExpr() -> Double? {
            guard var val = parseTerm() else { return nil }
            while idx < chars.count && (chars[idx] == "+" || chars[idx] == "-") {
                let op = chars[idx]; idx += 1
                guard let rhs = parseTerm() else { return nil }
                val = (op == "+") ? (val + rhs) : (val - rhs)
            }
            return val
        }

        func parseTerm() -> Double? {
            guard var val = parseFactor() else { return nil }
            while idx < chars.count && (chars[idx] == "*" || chars[idx] == "/") {
                let op = chars[idx]; idx += 1
                guard let rhs = parseFactor() else { return nil }
                if op == "/" && abs(rhs) < 1e-15 { return nil }
                val = (op == "*") ? (val * rhs) : (val / rhs)
            }
            return val
        }

        func parseFactor() -> Double? {
            guard idx < chars.count else { return nil }
            if chars[idx] == "+" { idx += 1; return parseFactor() }
            if chars[idx] == "-" { idx += 1; return parseFactor().map { -$0 } }
            if chars[idx] == "(" {
                idx += 1
                guard let v = parseExpr(), idx < chars.count, chars[idx] == ")" else { return nil }
                idx += 1
                return v
            }
            let start = idx
            var sawDot = false
            while idx < chars.count && (chars[idx].isNumber || (chars[idx] == "." && !sawDot)) {
                if chars[idx] == "." { sawDot = true }
                idx += 1
            }
            guard idx > start else { return nil }
            return Double(String(chars[start..<idx]))
        }

        guard let d = parseExpr(), idx == chars.count, d.isFinite else { return nil }
        if abs(d.rounded() - d) < 1e-9 && abs(d) < 1e15 {
            return String(format: "%.0f", d)
        }
        let fmt = NumberFormatter()
        fmt.maximumFractionDigits = 6
        fmt.minimumFractionDigits = 0
        fmt.numberStyle = .decimal
        fmt.usesGroupingSeparator = false
        return fmt.string(from: NSNumber(value: d)) ?? String(d)
    }

    private func scheduleSpotlightFileSearch(query: String) {
        searchWorkItem?.cancel()
        activeSearchGen += 1
        let gen = activeSearchGen
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count >= 2 else {
            spotlightFiles = []
            return
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let home = NSHomeDirectory()
            let escaped = trimmed
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "'", with: "\\'")

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            proc.arguments = [
                "-onlyin", home,
                "kMDItemDisplayName == \"*\(escaped)*\"cdw && kMDItemContentType != \"com.apple.application-bundle\""
            ]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice

            var foundURLs: [URL] = []
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                if let out = String(data: data, encoding: .utf8) {
                    let lines = out.split(separator: "\n", omittingEmptySubsequences: true)
                    for line in lines {
                        let path = String(line)
                        // Skip internal app caches, Library junk (except iCloud Drive), hidden dirs, build artifacts
                        if path.contains("/Library/") && !path.contains("/Library/Mobile Documents/") { continue }
                        if path.contains("/.") || path.contains("/node_modules/") || path.contains("/.git/") { continue }
                        if path.hasSuffix(".app") { continue }
                        let url = URL(fileURLWithPath: path)
                        if FileManager.default.fileExists(atPath: path) {
                            foundURLs.append(url)
                        }
                        if foundURLs.count >= 60 { break }
                    }
                }
            } catch {}

            let qLow = trimmed.lowercased()
            func scorePath(_ url: URL) -> Int {
                let name = url.lastPathComponent.lowercased()
                let p = url.path
                var s = 0
                if name == qLow { s += 120 }
                else if name.hasPrefix(qLow) { s += 80 }
                else if name.contains(qLow) { s += 40 }
                if p.hasPrefix("\(home)/Desktop/") { s += 45 }
                else if p.hasPrefix("\(home)/Documents/") { s += 35 }
                else if p.hasPrefix("\(home)/Downloads/") { s += 30 }
                else if p.hasPrefix("\(home)/Library/Mobile Documents/") { s += 25 }
                s -= min(25, p.split(separator: "/").count * 2)
                return s
            }

            foundURLs.sort { scorePath($0) > scorePath($1) }
            let topURLs = Array(foundURLs.prefix(14))

            let items: [SpotlightResultItem] = topURLs.map { url in
                let parentPath = url.deletingLastPathComponent().path
                let shortParent: String
                if parentPath.hasPrefix("\(home)/Library/Mobile Documents/") {
                    shortParent = "iCloud Drive"
                } else if parentPath.hasPrefix(home) {
                    let rel = String(parentPath.dropFirst(home.count))
                    shortParent = rel.isEmpty ? "~" : "~\(rel)"
                } else {
                    shortParent = parentPath
                }
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                return SpotlightResultItem(
                    title: url.lastPathComponent,
                    subtitle: shortParent,
                    icon: icon,
                    kind: .file(url, subtitle: shortParent)
                )
            }

            DispatchQueue.main.async {
                guard self.activeSearchGen == gen, self.isVisible else { return }
                self.spotlightFiles = items
                self.reloadList(resetScroll: false)
            }
        }

        searchWorkItem = work
        searchQueue.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    private func buildSections() -> [(title: String, items: [SpotlightResultItem])] {
        let rawQuery = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let qLow = rawQuery.lowercased()

        // Empty query -> clean All Applications list (no redundant Favorites tab!)
        if qLow.isEmpty {
            let appItems: [SpotlightResultItem] = allApps.map { entry in
                let icon = iconCache?.icons(for: entry.url, appName: entry.name, style: iconStyle, accentHex: accentHex).highlight
                    ?? NSWorkspace.shared.icon(forFile: entry.url.path)
                return SpotlightResultItem(title: entry.name, subtitle: "", icon: icon, kind: .app(entry))
            }
            return [("ALL APPLICATIONS", appItems)]
        }

        var sections: [(title: String, items: [SpotlightResultItem])] = []

        // 1. Instant Calculator
        if let calcVal = evaluateMath(rawQuery) {
            let calcIcon = NSImage(systemSymbolName: "equal.circle.fill", accessibilityDescription: "Calculator")
                ?? NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app")
            sections.append(("CALCULATOR", [
                SpotlightResultItem(
                    title: "= \(calcVal)",
                    subtitle: "\(rawQuery)  ·  Press Return to copy",
                    icon: calcIcon,
                    kind: .calc(expression: rawQuery, result: calcVal)
                )
            ]))
        }

        // 2. Applications (prefix matches first, then contains)
        let matchedApps = allApps
            .filter { $0.name.lowercased().contains(qLow) }
            .sorted { a, b in
                let al = a.name.lowercased(), bl = b.name.lowercased()
                let ap = al.hasPrefix(qLow), bp = bl.hasPrefix(qLow)
                if ap != bp { return ap }
                return al < bl
            }
        if !matchedApps.isEmpty {
            let items: [SpotlightResultItem] = matchedApps.prefix(12).map { entry in
                let icon = iconCache?.icons(for: entry.url, appName: entry.name, style: iconStyle, accentHex: accentHex).highlight
                    ?? NSWorkspace.shared.icon(forFile: entry.url.path)
                return SpotlightResultItem(title: entry.name, subtitle: "Application", icon: icon, kind: .app(entry))
            }
            sections.append(("APPLICATIONS", items))
        }

        // 3. System Settings panes
        let matchedSettings = Self.settingsPanes.filter {
            $0.title.lowercased().contains(qLow) || $0.keywords.contains(qLow)
        }
        if !matchedSettings.isEmpty {
            let sysIcon = NSWorkspace.shared.icon(forFile: "/System/Applications/System Settings.app")
            let items = matchedSettings.prefix(4).map { pane in
                SpotlightResultItem(title: pane.title, subtitle: "System Settings", icon: sysIcon, kind: .setting(title: pane.title, paneURL: pane.paneURL))
            }
            sections.append(("SYSTEM SETTINGS", items))
        }

        // 4. Spotlight Files & Folders (mdfind)
        if !spotlightFiles.isEmpty {
            sections.append(("FILES & FOLDERS", spotlightFiles))
        }

        return sections
    }

    private func reloadList(resetScroll: Bool) {
        for sub in listContainer.subviews { sub.removeFromSuperview() }
        displayedRows.removeAll()

        let sections = buildSections()
        let width = scrollView.bounds.width
        let headerH: CGFloat = 20
        let appRowH: CGFloat = 34
        let richRowH: CGFloat = 40
        let isSearching = !searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        var totalContentH: CGFloat = 8
        for sec in sections {
            if isSearching || sections.count > 1 { totalContentH += headerH }
            for it in sec.items {
                totalContentH += it.subtitle.isEmpty ? appRowH : richRowH
            }
            totalContentH += 4
        }

        let totalH = max(scrollView.bounds.height, totalContentH)
        listContainer.frame = NSRect(x: 0, y: 0, width: width, height: totalH)
        let accent = NSColor.fromHex(accentHex)

        if sections.isEmpty || sections.allSatisfy({ $0.items.isEmpty }) {
            let empty = NSTextField(labelWithString: isSearching ? "No Spotlight matches" : "No applications found")
            empty.font = NSFont.systemFont(ofSize: 12)
            empty.textColor = NSColor.fromHex("#6E767E")
            empty.alignment = .center
            empty.frame = NSRect(x: 12, y: totalH - 60, width: width - 24, height: 20)
            listContainer.addSubview(empty)
            return
        }

        var cursorY = totalH - 4
        for sec in sections where !sec.items.isEmpty {
            if isSearching || sections.count > 1 {
                cursorY -= headerH
                let hdr = KickoffSectionHeaderView(title: sec.title, frame: NSRect(x: 0, y: cursorY, width: width, height: headerH))
                listContainer.addSubview(hdr)
            }
            for item in sec.items {
                let rh = item.subtitle.isEmpty ? appRowH : richRowH
                cursorY -= rh
                let row = SpotlightRowView(item: item, accent: accent, frame: NSRect(x: 0, y: cursorY, width: width, height: rh))
                row.onActivate = { [weak self] it in
                    self?.activateResult(it)
                }
                row.onDragAppBegan = { [weak self] app, img, pt in
                    self?.onDragAppBegan?(app, img, pt)
                }
                row.onDragAppMoved = { [weak self] app, pt in
                    self?.onDragAppMoved?(app, pt)
                }
                row.onDragAppEnded = { [weak self] app, pt in
                    self?.onDragAppEnded?(app, pt)
                }
                row.onRightClick = { [weak self] it, ev, v in
                    switch it.kind {
                    case .app(let app):
                        self?.onRowRightClick?(app, ev, v)
                    case .file(let url, _):
                        self?.onFileRightClick?(url, ev, v)
                    default:
                        break
                    }
                }
                listContainer.addSubview(row)
                displayedRows.append(row)
            }
            cursorY -= 4
        }

        if displayedRows.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(max(selectedIndex, 0), displayedRows.count - 1)
            if isSearching {
                displayedRows[selectedIndex].isSelected = true
            }
        }

        if resetScroll {
            listContainer.scroll(NSPoint(x: 0, y: totalH))
        }
    }

    private func activateResult(_ item: SpotlightResultItem) {
        switch item.kind {
        case .app(let app):
            onCloseRequested?()
            onLaunchApp?(app.url)
        case .file(let url, _):
            onCloseRequested?()
            onOpenFile?(url)
        case .setting(_, let paneURL):
            onCloseRequested?()
            onOpenURLString?(paneURL)
        case .calc(_, let result):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            onCloseRequested?()
        }
    }

    private func moveSelection(delta: Int) {
        guard !displayedRows.isEmpty else { return }
        if selectedIndex >= 0 && selectedIndex < displayedRows.count {
            displayedRows[selectedIndex].isSelected = false
        }
        selectedIndex = (selectedIndex + delta + displayedRows.count) % displayedRows.count
        let row = displayedRows[selectedIndex]
        row.isSelected = true
        listContainer.scrollToVisible(row.frame.insetBy(dx: 0, dy: -6))
    }

    func controlTextDidChange(_ obj: Notification) {
        selectedIndex = 0
        let q = searchField.stringValue
        reloadList(resetScroll: true)
        scheduleSpotlightFileSearch(query: q)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onCloseRequested?()
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            moveSelection(delta: 1)
            return true
        }
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            moveSelection(delta: -1)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if !displayedRows.isEmpty {
                let idx = min(max(selectedIndex, 0), displayedRows.count - 1)
                activateResult(displayedRows[idx].resultItem)
            }
            return true
        }
        return false
    }

    override func cancelOperation(_ sender: Any?) {
        onCloseRequested?()
    }
}

// MARK: - Pitch-Dark Calendar Popup

final class PlasmaCalendarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private let root = NSView()
    private let monthLabel = NSTextField(labelWithString: "")
    private let timeHeader = NSTextField(labelWithString: "")
    private let gridContainer = NSView()
    private var displayedDate = Date()
    private var accentHex = "#3DAEE9"

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 296, height: 310),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.appearance = NSAppearance(named: .darkAqua)
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false

        setupUI()
    }

    private func setupUI() {
        let w: CGFloat = 296
        let h: CGFloat = 310
        root.frame = NSRect(x: 0, y: 0, width: w, height: h)
        root.wantsLayer = true
        root.layer?.cornerRadius = 5
        root.layer?.masksToBounds = true
        root.layer?.backgroundColor = NSColor.fromHex("#07080A", alpha: 0.99).cgColor
        root.layer?.borderColor = NSColor.fromHex("#1F2328", alpha: 1.0).cgColor
        root.layer?.borderWidth = 1.0

        timeHeader.frame = NSRect(x: 16, y: h - 38, width: w - 32, height: 24)
        timeHeader.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        timeHeader.textColor = NSColor.fromHex("#EFF0F1")
        root.addSubview(timeHeader)

        let sep = NSView(frame: NSRect(x: 0, y: h - 48, width: w, height: 1))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.fromHex("#1B1E23").cgColor
        root.addSubview(sep)

        let prevBtn = NSButton(frame: NSRect(x: 12, y: h - 82, width: 28, height: 24))
        prevBtn.isBordered = false
        prevBtn.title = "‹"
        prevBtn.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        prevBtn.contentTintColor = NSColor.fromHex("#EFF0F1")
        prevBtn.target = self
        prevBtn.action = #selector(prevMonth)
        root.addSubview(prevBtn)

        let nextBtn = NSButton(frame: NSRect(x: w - 40, y: h - 82, width: 28, height: 24))
        nextBtn.isBordered = false
        nextBtn.title = "›"
        nextBtn.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        nextBtn.contentTintColor = NSColor.fromHex("#EFF0F1")
        nextBtn.target = self
        nextBtn.action = #selector(nextMonth)
        root.addSubview(nextBtn)

        monthLabel.frame = NSRect(x: 44, y: h - 80, width: w - 88, height: 20)
        monthLabel.alignment = .center
        monthLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        monthLabel.textColor = NSColor.fromHex("#EFF0F1")
        root.addSubview(monthLabel)

        gridContainer.frame = NSRect(x: 12, y: 12, width: w - 24, height: h - 100)
        root.addSubview(gridContainer)

        self.contentView = root
    }

    @objc private func prevMonth() {
        displayedDate = Calendar.current.date(byAdding: .month, value: -1, to: displayedDate) ?? displayedDate
        renderCalendar()
    }

    @objc private func nextMonth() {
        displayedDate = Calendar.current.date(byAdding: .month, value: 1, to: displayedDate) ?? displayedDate
        renderCalendar()
    }

    func showCalendar(aboveBottomRight rightTopPoint: NSPoint, accentHex: String) {
        self.accentHex = accentHex
        self.displayedDate = Date()
        renderCalendar()
        let x = rightTopPoint.x - frame.width
        let y = rightTopPoint.y
        setFrameOrigin(NSPoint(x: x, y: y))
        makeKeyAndOrderFront(nil)
    }

    private func renderCalendar() {
        for sub in gridContainer.subviews { sub.removeFromSuperview() }

        let now = Date()
        let headerFmt = DateFormatter()
        headerFmt.dateFormat = "EEEE, MMM d"
        timeHeader.stringValue = headerFmt.string(from: now)

        let monthFmt = DateFormatter()
        monthFmt.dateFormat = "MMMM yyyy"
        monthLabel.stringValue = monthFmt.string(from: displayedDate)

        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: displayedDate)
        guard let firstOfMonth = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: firstOfMonth) else { return }

        let firstWeekday = cal.component(.weekday, from: firstOfMonth) - 1
        let todayComps = cal.dateComponents([.year, .month, .day], from: now)

        let cols = 7
        let cellW = gridContainer.bounds.width / CGFloat(cols)
        let headerH: CGFloat = 22
        let cellH: CGFloat = 29
        let topY = gridContainer.bounds.height - headerH

        let weekdays = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
        for (i, wd) in weekdays.enumerated() {
            let lbl = NSTextField(labelWithString: wd)
            lbl.alignment = .center
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = NSColor.fromHex("#6E767E")
            lbl.frame = NSRect(x: CGFloat(i) * cellW, y: topY, width: cellW, height: headerH)
            gridContainer.addSubview(lbl)
        }

        let accent = NSColor.fromHex(accentHex)
        for day in range {
            let idx = firstWeekday + (day - 1)
            let row = idx / 7
            let col = idx % 7
            let x = CGFloat(col) * cellW
            let y = topY - CGFloat(row + 1) * cellH

            let isToday = (comps.year == todayComps.year && comps.month == todayComps.month && day == todayComps.day)
            let cell = NSView(frame: NSRect(x: x + 2, y: y + 2, width: cellW - 4, height: cellH - 4))
            cell.wantsLayer = true
            if isToday {
                cell.layer?.backgroundColor = accent.cgColor
                cell.layer?.cornerRadius = 4
            }
            let lbl = NSTextField(labelWithString: "\(day)")
            lbl.alignment = .center
            lbl.font = NSFont.systemFont(ofSize: 12, weight: isToday ? .bold : .regular)
            lbl.textColor = NSColor.fromHex(isToday ? "#FFFFFF" : "#D6DCE2")
            lbl.frame = NSRect(x: 0, y: 4, width: cell.bounds.width, height: 18)
            cell.addSubview(lbl)
            gridContainer.addSubview(cell)
        }
    }
}

// MARK: - Far-Left Doom II Monochrome Cacodemon Launcher Button

final class CacodemonLauncherButton: NSView {
    var accentColor: NSColor = NSColor.fromHex("#3DAEE9") { didSet { needsDisplay = true } }
    var isOpen: Bool = false { didSet { needsDisplay = true } }
    var isHovered: Bool = false { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var tracking: NSTrackingArea?
    private lazy var cacodemonImage: NSImage? = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.config/matrix-dock/cacodemon-avatar.png",
            "\(home)/Desktop/cacodemon-avatar.png",
        ]
        for path in candidates {
            if let img = NSImage(contentsOfFile: path) {
                return img
            }
        }
        return nil
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
            return
        }
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        isHovered = false
        onRightClick?(event)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isOpen {
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(rect: bounds).fill()
            NSColor.fromHex("#D9264B").setFill()
            NSBezierPath(rect: NSRect(x: 0, y: bounds.height - 3, width: bounds.width, height: 3)).fill()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.09).setFill()
            NSBezierPath(rect: bounds).fill()
            NSColor.fromHex("#D9264B", alpha: 0.75).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2)).fill()
        }

        if let img = cacodemonImage {
            let dim = round(min(bounds.width, bounds.height) * 0.84)
            let rect = NSRect(
                x: round((bounds.width - dim) / 2.0),
                y: round((bounds.height - dim) / 2.0),
                width: dim,
                height: dim
            )
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.imageInterpolation = .high
            let clip = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            clip.addClip()
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: (isOpen || isHovered) ? 1.0 : 0.94)
            NSGraphicsContext.restoreGraphicsState()
            return
        }

        // Fallback monochrome skull if image missing
        let dim = min(bounds.width, bounds.height) * 0.68
        let ox = round((bounds.width - dim) / 2.0)
        let oy = round((bounds.height - dim) / 2.0)
        let u = dim / 32.0

        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: ox + x * u, y: oy + y * u)
        }

        let hiTone = (isOpen || isHovered) ? NSColor.fromHex("#FFFFFF") : NSColor.fromHex("#E6EAEE")
        let loTone = (isOpen || isHovered) ? NSColor.fromHex("#CFD6DD") : NSColor.fromHex("#ADB5BD")
        let voidBlack = NSColor.fromHex("#050506")

        // 1. Cranium + Cheekbones + Jaw silhouette
        let skull = NSBezierPath()
        skull.move(to: pt(16.0, 29.8))
        // Right cranium dome down to cheekbone
        skull.curve(to: pt(26.8, 19.0), controlPoint1: pt(22.6, 29.8), controlPoint2: pt(26.8, 25.4))
        skull.curve(to: pt(25.0, 12.8), controlPoint1: pt(26.8, 15.8), controlPoint2: pt(26.2, 14.0))
        // Right zygomatic notch into jaw
        skull.curve(to: pt(21.8, 10.2), controlPoint1: pt(23.8, 11.7), controlPoint2: pt(22.2, 11.4))
        skull.line(to: pt(21.6, 4.4))
        skull.curve(to: pt(20.2, 3.0), controlPoint1: pt(21.6, 3.5), controlPoint2: pt(21.0, 3.0))
        // Flat jaw bottom across to left
        skull.line(to: pt(11.8, 3.0))
        skull.curve(to: pt(10.4, 4.4), controlPoint1: pt(11.0, 3.0), controlPoint2: pt(10.4, 3.5))
        skull.line(to: pt(10.2, 10.2))
        // Left zygomatic notch out to cheekbone
        skull.curve(to: pt(7.0, 12.8), controlPoint1: pt(9.8, 11.4), controlPoint2: pt(8.2, 11.7))
        // Left cranium dome back to crown
        skull.curve(to: pt(5.2, 19.0), controlPoint1: pt(5.8, 14.0), controlPoint2: pt(5.2, 15.8))
        skull.curve(to: pt(16.0, 29.8), controlPoint1: pt(5.2, 25.4), controlPoint2: pt(9.4, 29.8))
        skull.close()

        let grad = NSGradient(starting: hiTone, ending: loTone)
        grad?.draw(in: skull, angle: -90)

        // 2. Left & Right Hollow Eye Sockets (slightly angled brow)
        let leftEye = NSBezierPath()
        leftEye.move(to: pt(8.4, 18.6))
        leftEye.curve(to: pt(13.8, 17.8), controlPoint1: pt(9.6, 20.6), controlPoint2: pt(13.0, 20.2))
        leftEye.curve(to: pt(13.4, 14.8), controlPoint1: pt(14.3, 16.4), controlPoint2: pt(14.1, 15.2))
        leftEye.curve(to: pt(8.4, 18.6), controlPoint1: pt(11.0, 14.0), controlPoint2: pt(7.7, 16.0))
        leftEye.close()

        let rightEye = NSBezierPath()
        rightEye.move(to: pt(23.6, 18.6))
        rightEye.curve(to: pt(18.2, 17.8), controlPoint1: pt(22.4, 20.6), controlPoint2: pt(19.0, 20.2))
        rightEye.curve(to: pt(18.6, 14.8), controlPoint1: pt(17.7, 16.4), controlPoint2: pt(17.9, 15.2))
        rightEye.curve(to: pt(23.6, 18.6), controlPoint1: pt(21.0, 14.0), controlPoint2: pt(24.3, 16.0))
        rightEye.close()

        voidBlack.setFill()
        leftEye.fill()
        rightEye.fill()

        // 3. Nasal Cavity (classic inverted-heart skull nose)
        let nose = NSBezierPath()
        nose.move(to: pt(16.0, 14.6))
        nose.curve(to: pt(17.8, 10.7), controlPoint1: pt(17.2, 13.4), controlPoint2: pt(18.1, 12.0))
        nose.curve(to: pt(16.0, 11.4), controlPoint1: pt(17.5, 10.1), controlPoint2: pt(16.5, 10.6))
        nose.curve(to: pt(14.2, 10.7), controlPoint1: pt(15.5, 10.6), controlPoint2: pt(14.5, 10.1))
        nose.curve(to: pt(16.0, 14.6), controlPoint1: pt(13.9, 12.0), controlPoint2: pt(14.8, 13.4))
        nose.close()
        nose.fill()

        // 4. Crisp Teeth Cutouts along bottom jaw
        voidBlack.setStroke()
        for tx in [12.6, 14.9, 17.1, 19.4] as [CGFloat] {
            let toothGap = NSBezierPath()
            toothGap.move(to: pt(tx, 2.8))
            toothGap.line(to: pt(tx, 7.6))
            toothGap.lineWidth = max(1.1, 1.35 * u)
            toothGap.lineCapStyle = .round
            toothGap.stroke()
        }
    }
}

// MARK: - Subtle Panel Separator

final class PlasmaSeparatorView: NSView {
    var lineColor: NSColor = NSColor.fromHex("#24272B") { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let insetY = max(8.0, round(bounds.height * 0.22))
        let r = NSRect(x: round(bounds.midX), y: insetY, width: 1.0, height: max(10, bounds.height - insetY * 2))
        lineColor.setFill()
        NSBezierPath(rect: r).fill()
    }
}

// MARK: - Icons-Only KDE Plasma Task Tile (Filled when Open, Unfilled when Closed)

protocol DockItemViewDelegate: AnyObject {
    func itemHoverChanged(_ view: DockItemView, hovered: Bool)
    func itemClicked(_ view: DockItemView)
    func itemRightClicked(_ view: DockItemView, event: NSEvent)
    func itemDragBegan(_ view: DockItemView, screenPoint: NSPoint)
    func itemDragMoved(_ view: DockItemView, screenPoint: NSPoint)
    func itemDragEnded(_ view: DockItemView, screenPoint: NSPoint)
}

final class DockItemView: NSView {
    weak var delegate: DockItemViewDelegate?
    var item: DockAppItem
    var theme: DockTheme
    var iconSize: CGFloat

    var isHovered: Bool = false { didSet { needsDisplay = true } }
    var isBeingDragged: Bool = false { didSet { needsDisplay = true } }

    private var trackingAreaRef: NSTrackingArea?
    private let dragThreshold: CGFloat = 5.0

    init(item: DockAppItem, theme: DockTheme, iconSize: CGFloat, frame: NSRect) {
        self.item = item
        self.theme = theme
        self.iconSize = iconSize
        super.init(frame: frame)
        self.wantsLayer = true
        self.layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        delegate?.itemHoverChanged(self, hovered: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        delegate?.itemHoverChanged(self, hovered: false)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            delegate?.itemRightClicked(self, event: event)
            return
        }

        let startScreen = NSEvent.mouseLocation
        var dragStarted = false

        guard let win = self.window else {
            delegate?.itemClicked(self)
            return
        }

        win.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self = self, let nextEvent = nextEvent else {
                stop.pointee = true
                return
            }
            let curScreen = NSEvent.mouseLocation
            switch nextEvent.type {
            case .leftMouseDragged:
                let dist = hypot(curScreen.x - startScreen.x, curScreen.y - startScreen.y)
                if !dragStarted && dist >= self.dragThreshold {
                    dragStarted = true
                    self.isBeingDragged = true
                    self.layer?.zPosition = 100
                    self.delegate?.itemDragBegan(self, screenPoint: startScreen)
                }
                if dragStarted {
                    self.delegate?.itemDragMoved(self, screenPoint: curScreen)
                }
            case .leftMouseUp:
                if dragStarted {
                    dragStarted = false
                    self.isBeingDragged = false
                    self.layer?.zPosition = 0
                    self.delegate?.itemDragEnded(self, screenPoint: curScreen)
                } else {
                    self.delegate?.itemClicked(self)
                }
                stop.pointee = true
            default:
                break
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        isHovered = false
        delegate?.itemRightClicked(self, event: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let isRunning = item.runningApp != nil
        let hasBadge = !item.badge.isEmpty
        let accent = NSColor.fromHex(theme.accent)
        let badgeColor = NSColor.fromHex(theme.badge_bg)

        // 1. Tile Fill: Clearly FILLED IN when open/running, UNFILLED (pitch black) when closed
        let tileRect = NSRect(x: 2, y: 2, width: bounds.width - 4, height: bounds.height - 4)
        let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: 4.0, yRadius: 4.0)

        if isBeingDragged {
            NSColor.fromHex("#1F262E", alpha: 0.96).setFill()
            tilePath.fill()
            accent.withAlphaComponent(0.75).setStroke()
            tilePath.lineWidth = 1.0
            tilePath.stroke()
        } else if item.isActive {
            // Active frontmost open app: strong filled tile + Breeze accent top bar
            NSColor.fromHex("#1B232B", alpha: 0.96).setFill()
            tilePath.fill()
            accent.withAlphaComponent(0.45).setStroke()
            tilePath.lineWidth = 1.0
            tilePath.stroke()
        } else if isRunning {
            // Currently open background app: clearly filled-in tile
            NSColor.fromHex(isHovered ? "#1D2228" : "#14171B", alpha: 0.95).setFill()
            tilePath.fill()
            NSColor.fromHex(isHovered ? "#363D46" : "#252A30", alpha: 1.0).setStroke()
            tilePath.lineWidth = 1.0
            tilePath.stroke()
        } else if hasBadge {
            badgeColor.withAlphaComponent(0.18).setFill()
            tilePath.fill()
            badgeColor.withAlphaComponent(0.45).setStroke()
            tilePath.lineWidth = 1.0
            tilePath.stroke()
        } else if isHovered {
            // Closed app hover only
            NSColor.white.withAlphaComponent(0.08).setFill()
            tilePath.fill()
            NSColor.white.withAlphaComponent(0.14).setStroke()
            tilePath.lineWidth = 0.8
            tilePath.stroke()
        }

        // 2. Signature KDE Plasma TOP Indicator Bar for open apps
        if item.isActive {
            accent.setFill()
            NSBezierPath(rect: NSRect(x: 2, y: bounds.height - 3.0, width: bounds.width - 4, height: 3.0)).fill()
        } else if hasBadge {
            badgeColor.setFill()
            NSBezierPath(rect: NSRect(x: 2, y: bounds.height - 3.0, width: bounds.width - 4, height: 3.0)).fill()
        } else if isRunning {
            accent.withAlphaComponent(isHovered ? 0.80 : 0.50).setFill()
            NSBezierPath(rect: NSRect(x: 8, y: bounds.height - 2.0, width: bounds.width - 16, height: 2.0)).fill()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.35).setFill()
            NSBezierPath(rect: NSRect(x: 10, y: bounds.height - 2.0, width: bounds.width - 20, height: 2.0)).fill()
        }

        // 3. Centered Icon (bright & crisp when open, muted when closed)
        let useBright = isBeingDragged || isHovered || item.isActive || isRunning || hasBadge
        let iconImg = useBright ? item.highlightIcon : item.normalIcon
        let drawSize = min(iconSize, bounds.height - 14)
        let iconX = round((bounds.width - drawSize) / 2.0)
        let iconY = round((bounds.height - drawSize) / 2.0) - 0.5
        let iconAlpha: CGFloat
        if item.isActive || isBeingDragged || isHovered || hasBadge {
            iconAlpha = 1.0
        } else if isRunning {
            iconAlpha = 0.96
        } else {
            iconAlpha = 0.46
        }

        NSGraphicsContext.current?.imageInterpolation = .high
        iconImg.draw(in: NSRect(x: iconX, y: iconY, width: drawSize, height: drawSize), from: .zero, operation: .sourceOver, fraction: iconAlpha)

        // 4. Apple-style Red Notification Badge (top-right corner of icon)
        if hasBadge {
            let displayBadge = item.badge.count > 3 ? "99+" : item.badge
            let badgeFont = NSFont.systemFont(ofSize: 9.5, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: badgeFont,
                .foregroundColor: NSColor.white,
            ]
            let str = NSAttributedString(string: displayBadge, attributes: attrs)
            let sz = str.size()
            let pillH: CGFloat = 15.0
            let pillW = max(pillH, ceil(sz.width) + 7.0)
            let bx = min(bounds.maxX - pillW - 1.5, iconX + drawSize - pillW * 0.52)
            let by = min(bounds.maxY - pillH - 2.0, iconY + drawSize - pillH * 0.52)
            let pillRect = NSRect(x: round(bx), y: round(by), width: pillW, height: pillH)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2.0, yRadius: pillH / 2.0)

            // Crisp dark halo so the red badge pops sharply over bright green/blue app icons
            NSColor.fromHex("#050506", alpha: 0.96).setStroke()
            pillPath.lineWidth = 2.2
            pillPath.stroke()

            NSColor(srgbRed: 1.0, green: 0.231, blue: 0.188, alpha: 1.0).setFill() // Apple #FF3B30
            pillPath.fill()

            str.draw(at: NSPoint(x: round(pillRect.midX - sz.width / 2.0), y: round(pillRect.midY - sz.height / 2.0)))
        }
    }
}

// MARK: - System Tray Icon Views (Trash, Volume, Wi-Fi, Bluetooth, Battery, Chevron)

protocol DockTrashViewDelegate: AnyObject {
    func trashHoverChanged(_ view: DockTrashView, hovered: Bool)
    func trashClicked(_ view: DockTrashView)
    func trashRightClicked(_ view: DockTrashView, event: NSEvent)
    func trashDragHoverChanged(_ view: DockTrashView, active: Bool, count: Int)
    func trashFilesDropped(_ view: DockTrashView, urls: [URL])
}

final class DockTrashView: NSView {
    weak var delegate: DockTrashViewDelegate?
    var theme: DockTheme
    var isFull: Bool = false { didSet { needsDisplay = true } }
    var itemCount: Int = 0
    var isHovered: Bool = false { didSet { needsDisplay = true } }
    var isDropTargeted: Bool = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    init(theme: DockTheme, frame: NSRect) {
        self.theme = theme
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; delegate?.trashHoverChanged(self, hovered: true) }
    override func mouseExited(with event: NSEvent) { isHovered = false; delegate?.trashHoverChanged(self, hovered: false) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { delegate?.trashRightClicked(self, event: event); return }
        delegate?.trashClicked(self)
    }
    override func rightMouseDown(with event: NSEvent) { isHovered = false; delegate?.trashRightClicked(self, event: event) }

    private func extractFileURLs(from sender: NSDraggingInfo) -> [URL] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let trashPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").standardizedFileURL.path
        return urls.filter { $0.isFileURL && $0.standardizedFileURL.path != trashPath }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = extractFileURLs(from: sender)
        guard !urls.isEmpty else { return [] }
        isDropTargeted = true
        delegate?.trashDragHoverChanged(self, active: true, count: urls.count)
        return .move
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        extractFileURLs(from: sender).isEmpty ? [] : .move
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargeted = false
        delegate?.trashDragHoverChanged(self, active: false, count: 0)
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        if isDropTargeted { isDropTargeted = false; delegate?.trashDragHoverChanged(self, active: false, count: 0) }
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = extractFileURLs(from: sender)
        isDropTargeted = false
        delegate?.trashDragHoverChanged(self, active: false, count: 0)
        guard !urls.isEmpty else { return false }
        delegate?.trashFilesDropped(self, urls: urls)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor.fromHex(theme.accent)
        if isDropTargeted {
            NSColor.fromHex(theme.badge_bg, alpha: 0.28).setFill()
            NSBezierPath(rect: bounds).fill()
            NSColor.fromHex(theme.badge_bg).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: bounds.height - 2.5, width: bounds.width, height: 2.5)).fill()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.09).setFill()
            NSBezierPath(rect: bounds).fill()
            accent.withAlphaComponent(0.70).setFill()
            NSBezierPath(rect: NSRect(x: 2, y: bounds.height - 2, width: bounds.width - 4, height: 2)).fill()
        }

        let color = isDropTargeted
            ? NSColor.fromHex(theme.badge_bg)
            : (isHovered ? NSColor.white : NSColor.fromHex(isFull ? "#EFF0F1" : "#9BA3AC"))
        let cx = bounds.midX
        let cy = bounds.midY
        color.setStroke()
        color.setFill()

        let lid = NSBezierPath()
        lid.move(to: NSPoint(x: cx - 6.5, y: cy + 5.5))
        lid.line(to: NSPoint(x: cx + 6.5, y: cy + 5.5))
        lid.lineWidth = 1.4
        lid.lineCapStyle = .round
        lid.stroke()

        let handle = NSBezierPath(roundedRect: NSRect(x: cx - 2.5, y: cy + 5.5, width: 5, height: 2.2), xRadius: 1, yRadius: 1)
        handle.lineWidth = 1.2
        handle.stroke()

        let bin = NSBezierPath()
        bin.move(to: NSPoint(x: cx - 5, y: cy + 4))
        bin.line(to: NSPoint(x: cx - 4, y: cy - 6.5))
        bin.line(to: NSPoint(x: cx + 4, y: cy - 6.5))
        bin.line(to: NSPoint(x: cx + 5, y: cy + 4))
        bin.lineWidth = 1.3
        bin.lineJoinStyle = .round
        if isFull {
            color.withAlphaComponent(0.25).setFill()
            bin.fill()
        }
        bin.stroke()

        let ribs = NSBezierPath()
        ribs.move(to: NSPoint(x: cx - 1.6, y: cy + 2))
        ribs.line(to: NSPoint(x: cx - 1.4, y: cy - 4.2))
        ribs.move(to: NSPoint(x: cx + 1.6, y: cy + 2))
        ribs.line(to: NSPoint(x: cx + 1.4, y: cy - 4.2))
        ribs.lineWidth = 1.1
        ribs.stroke()
    }
}

enum TrayIconKind {
    case volume
    case network
    case bluetooth
    case battery
    case chevron
}

final class PlasmaTrayIconView: NSView {
    let kind: TrayIconKind
    var accentColor: NSColor = NSColor.fromHex("#3DAEE9") { didSet { needsDisplay = true } }
    var isHovered: Bool = false { didSet { needsDisplay = true } }

    var volumeLevel: Int = 50 { didSet { needsDisplay = true } }
    var isMuted: Bool = false { didSet { needsDisplay = true } }
    var networkConnected: Bool = true { didSet { needsDisplay = true } }
    var networkIsWifi: Bool = true { didSet { needsDisplay = true } }
    var batteryPercent: Int = 100 { didSet { needsDisplay = true } }
    var batteryCharging: Bool = false { didSet { needsDisplay = true } }

    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onScrollDelta: ((CGFloat) -> Void)?

    private var tracking: NSTrackingArea?

    init(kind: TrayIconKind, frame: NSRect) {
        self.kind = kind
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { isHovered = false; onHoverChanged?(false) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onRightClick?(event); return }
        onClick?()
    }
    override func rightMouseDown(with event: NSEvent) { isHovered = false; onRightClick?(event) }
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > 0.1 {
            onScrollDelta?(event.scrollingDeltaY)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            NSColor.white.withAlphaComponent(0.09).setFill()
            NSBezierPath(rect: bounds).fill()
            accentColor.withAlphaComponent(0.70).setFill()
            NSBezierPath(rect: NSRect(x: 2, y: bounds.height - 2, width: bounds.width - 4, height: 2)).fill()
        }

        let fg = isHovered ? NSColor.white : NSColor.fromHex("#DCE2E8")
        let muted = NSColor.fromHex("#6E767E")
        let cx = bounds.midX
        let cy = bounds.midY

        switch kind {
        case .volume:
            fg.setFill()
            fg.setStroke()
            let spk = NSBezierPath()
            spk.move(to: NSPoint(x: cx - 7, y: cy - 2.5))
            spk.line(to: NSPoint(x: cx - 3.5, y: cy - 2.5))
            spk.line(to: NSPoint(x: cx + 0.5, y: cy - 6))
            spk.line(to: NSPoint(x: cx + 0.5, y: cy + 6))
            spk.line(to: NSPoint(x: cx - 3.5, y: cy + 2.5))
            spk.line(to: NSPoint(x: cx - 7, y: cy + 2.5))
            spk.close()
            spk.fill()

            if isMuted || volumeLevel == 0 {
                NSColor.fromHex("#DA4453").setStroke()
                let xMark = NSBezierPath()
                xMark.move(to: NSPoint(x: cx + 3, y: cy - 3))
                xMark.line(to: NSPoint(x: cx + 7.5, y: cy + 3))
                xMark.move(to: NSPoint(x: cx + 7.5, y: cy - 3))
                xMark.line(to: NSPoint(x: cx + 3, y: cy + 3))
                xMark.lineWidth = 1.5
                xMark.lineCapStyle = .round
                xMark.stroke()
            } else {
                let waves = volumeLevel > 60 ? 2 : 1
                for i in 0..<waves {
                    let r: CGFloat = i == 0 ? 4.2 : 7.0
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: NSPoint(x: cx + 1.0, y: cy), radius: r, startAngle: -42, endAngle: 42)
                    arc.lineWidth = 1.35
                    arc.lineCapStyle = .round
                    fg.withAlphaComponent(i == 0 ? 0.95 : 0.75).setStroke()
                    arc.stroke()
                }
            }

        case .network:
            let col = networkConnected ? fg : muted
            col.setStroke()
            col.setFill()
            let base = NSPoint(x: cx, y: cy - 5.5)
            NSBezierPath(ovalIn: NSRect(x: base.x - 1.4, y: base.y - 1.4, width: 2.8, height: 2.8)).fill()
            for r in [4.5, 8.0, 11.5] as [CGFloat] {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: base, radius: r, startAngle: 42, endAngle: 138)
                arc.lineWidth = 1.35
                arc.lineCapStyle = .round
                arc.stroke()
            }
            if !networkConnected {
                NSColor.fromHex("#DA4453").setStroke()
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: cx - 7, y: cy - 6))
                slash.line(to: NSPoint(x: cx + 7, y: cy + 6))
                slash.lineWidth = 1.5
                slash.stroke()
            }

        case .bluetooth:
            let bt = NSBezierPath()
            bt.move(to: NSPoint(x: cx - 3.2, y: cy + 3.2))
            bt.line(to: NSPoint(x: cx + 3.6, y: cy - 3.2))
            bt.line(to: NSPoint(x: cx, y: cy - 6.8))
            bt.line(to: NSPoint(x: cx, y: cy + 6.8))
            bt.line(to: NSPoint(x: cx + 3.6, y: cy + 3.2))
            bt.line(to: NSPoint(x: cx - 3.2, y: cy - 3.2))
            bt.lineWidth = 1.35
            bt.lineJoinStyle = .round
            bt.lineCapStyle = .round
            fg.setStroke()
            bt.stroke()

        case .battery:
            let bw: CGFloat = 17
            let bh: CGFloat = 9.5
            let bx = round(cx - bw / 2.0) - 1
            let by = round(cy - bh / 2.0)
            let body = NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: bw, height: bh), xRadius: 1.5, yRadius: 1.5)
            fg.setStroke()
            body.lineWidth = 1.25
            body.stroke()

            fg.setFill()
            NSBezierPath(roundedRect: NSRect(x: bx + bw + 0.8, y: by + 2.5, width: 2.0, height: bh - 5.0), xRadius: 0.7, yRadius: 0.7).fill()

            let frac = max(0.0, min(1.0, CGFloat(batteryPercent) / 100.0))
            let innerW = (bw - 3.6) * frac
            let fillCol: NSColor
            if batteryCharging {
                fillCol = NSColor.fromHex("#2ECC71")
            } else if batteryPercent <= 20 {
                fillCol = NSColor.fromHex("#DA4453")
            } else if batteryPercent <= 40 {
                fillCol = NSColor.fromHex("#F67400")
            } else {
                fillCol = accentColor
            }
            fillCol.setFill()
            NSBezierPath(rect: NSRect(x: bx + 1.8, y: by + 1.8, width: max(1.0, innerW), height: bh - 3.6)).fill()

        case .chevron:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: cx - 4.2, y: cy - 2.0))
            p.line(to: NSPoint(x: cx, y: cy + 2.4))
            p.line(to: NSPoint(x: cx + 4.2, y: cy - 2.0))
            p.lineWidth = 1.5
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            fg.withAlphaComponent(0.85).setStroke()
            p.stroke()
        }
    }
}

// MARK: - KDE Plasma Stacked Digital Clock View

final class PlasmaClockView: NSView {
    var accentColor: NSColor = NSColor.fromHex("#3DAEE9") { didSet { needsDisplay = true } }
    var use24Hour: Bool = false { didSet { needsDisplay = true } }
    var isOpen: Bool = false { didSet { needsDisplay = true } }
    var isHovered: Bool = false { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onRightClick?(event); return }
        onClick?()
    }
    override func rightMouseDown(with event: NSEvent) { isHovered = false; onRightClick?(event) }

    override func draw(_ dirtyRect: NSRect) {
        if isOpen {
            NSColor.white.withAlphaComponent(0.12).setFill()
            NSBezierPath(rect: bounds).fill()
            accentColor.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: bounds.height - 3, width: bounds.width, height: 3)).fill()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.08).setFill()
            NSBezierPath(rect: bounds).fill()
            accentColor.withAlphaComponent(0.65).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2)).fill()
        }

        let now = Date()
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = use24Hour ? "HH:mm" : "h:mm a"
        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "E, MMM d"

        let timeFontSize: CGFloat = bounds.height < 40 ? 11.5 : 13.0
        let dateFontSize: CGFloat = bounds.height < 40 ? 9.0 : 10.0

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: timeFontSize, weight: .semibold),
            .foregroundColor: NSColor.fromHex("#EFF0F1"),
        ]
        let dateAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: dateFontSize, weight: .regular),
            .foregroundColor: NSColor.fromHex("#8B949E"),
        ]

        let timeStr = NSAttributedString(string: timeFmt.string(from: now), attributes: timeAttrs)
        let dateStr = NSAttributedString(string: dateFmt.string(from: now), attributes: dateAttrs)

        let ts = timeStr.size()
        let ds = dateStr.size()
        let totalH = ts.height + ds.height - 1
        let startY = round((bounds.height - totalH) / 2.0)

        dateStr.draw(at: NSPoint(x: round((bounds.width - ds.width) / 2.0), y: startY))
        timeStr.draw(at: NSPoint(x: round((bounds.width - ts.width) / 2.0), y: startY + ds.height - 1))
    }
}

// MARK: - Far-Right "Peek at Desktop" Strip

final class PeekDesktopView: NSView {
    var accentColor: NSColor = NSColor.fromHex("#3DAEE9") { didSet { needsDisplay = true } }
    var isHovered: Bool = false { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { isHovered = false; onHoverChanged?(false) }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.fromHex("#1F2328").setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 8, width: 1, height: max(10, bounds.height - 16))).fill()

        if isHovered {
            accentColor.withAlphaComponent(0.32).setFill()
            NSBezierPath(rect: NSRect(x: 1, y: 0, width: bounds.width - 1, height: bounds.height)).fill()
            accentColor.setFill()
            NSBezierPath(rect: NSRect(x: 1, y: bounds.height - 3, width: bounds.width - 1, height: 3)).fill()
        }
    }
}

// MARK: - Panel Background Container

final class PlasmaBarSurfaceView: NSView {
    var onRightClickEmpty: ((NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        onRightClickEmpty?(event)
    }
}

// MARK: - Main Panel & Controller

final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class MatrixDockController: NSObject, NSApplicationDelegate, DockItemViewDelegate, DockTrashViewDelegate {
    private let configDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/matrix-dock")
    private var configURL: URL { configDir.appendingPathComponent("config.json") }

    private var config: DockConfig = .defaultConfig
    private var configMtime: Date?
    private let iconCache = PlasmaIconCache()

    private var panel: DockPanel!
    private var barSurface: PlasmaBarSurfaceView!
    private var topBorderView: NSView!

    private var launcherBtn: CacodemonLauncherButton!
    private var leftSepView: PlasmaSeparatorView!
    private var midSepView: PlasmaSeparatorView!
    private var rightSepView: PlasmaSeparatorView!

    private var trashView: DockTrashView!
    private var volumeView: PlasmaTrayIconView!
    private var networkView: PlasmaTrayIconView!
    private var bluetoothView: PlasmaTrayIconView!
    private var batteryView: PlasmaTrayIconView!
    private var chevronView: PlasmaTrayIconView!
    private var clockView: PlasmaClockView!
    private var peekView: PeekDesktopView!

    private var tooltip = BreezeTooltipPanel()
    private var tooltipHideWorkItem: DispatchWorkItem?
    private var dragGhost = DragGhostPanel()
    private var dropIndicatorView: NSView!
    private var kickoffPanel: KickoffLauncherPanel!
    private var calendarPanel: PlasmaCalendarPanel!
    private var globalClickMonitor: Any?

    private var itemViews: [DockItemView] = []
    private var badgesByPID: [pid_t: String] = [:]
    private var badgesByKey: [String: String] = [:]
    private var badgesByBundleID: [String: String] = [:]
    private var installedApps: [InstalledAppEntry] = []

    private var desktopPeeking = false
    private var hiddenBeforePeek: [NSRunningApplication] = []

    private let pathMonitor = NWPathMonitor()
    private let netQueue = DispatchQueue(label: "com.local.matrixdock.net", qos: .utility)
    private let sysQueue = DispatchQueue(label: "com.local.matrixdock.sys", qos: .utility)
    private var batteryTooltipText = "Battery: --%"

    // Drag state
    private var isDragging = false
    private var pendingRefresh = false
    private var draggedView: DockItemView?
    private var dragStartMouseX: CGFloat = 0
    private var dragStartFrameX: CGFloat = 0
    private var dragChangedOrder = false

    private let heightPresets: [(label: String, height: CGFloat)] = [
        ("Compact (36px)", 36),
        ("Default Plasma (46px)", 46),
        ("Tall (54px)", 54),
        ("XL (62px)", 62),
    ]

    private var panelHeight: CGFloat { min(max(config.panel_height, 34), 68) }
    private var effectiveIconSize: CGFloat {
        let maxFit = panelHeight - 14
        return min(max(config.icon_size, 18), maxFit)
    }

    private let ignoredBundleIDs: Set<String> = [
        "com.local.matrixdock",
        "com.apple.loginwindow",
        "com.apple.UserNotificationCenter",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
    ]

    private let nameAliases: [String: String] = [
        "iterm": "iterm2",
        "iterm2": "iterm2",
        "visual studio code": "code",
        "code": "code",
        "system preferences": "system settings",
        "system settings": "system settings",
    ]

    private var badgeTimer: Timer?
    private var clockTimer: Timer?
    private var pollTick = 0
    private var lastClockMinute: Int = -1
    private var isScreenAsleep = false
    private let badgeQueue = DispatchQueue(label: "com.local.matrixdock.badges", qos: .utility)

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadConfig()
        setupPanel()
        setupPopups()
        subscribeNotifications()
        startNetworkMonitor()
        scanInstalledAppsAsync()
        rebuildDock()
        refreshTrashStatus()
        refreshBatteryStatus()
        refreshVolumeAsync()
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        pollBadgesAsync(includeLSAppInfo: true)
        startTimers()
    }

    private func startTimers() {
        badgeTimer?.invalidate()
        clockTimer?.invalidate()
        clockTimer = nil

        // Single coalesced 4.0s timer (halves CPU wakeups vs staggered timers; 1.5s macOS energy tolerance)
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isScreenAsleep else { return }
            self.pollTick += 1
            self.checkConfigReload()

            // Minute-exact clock redraw (only repaints once per minute)
            let curMin = Int(Date().timeIntervalSince1970 / 60.0)
            if curMin != self.lastClockMinute {
                self.lastClockMinute = curMin
                self.clockView.needsDisplay = true
            }

            // AX badges are in-process (<1ms, zero forks). Only run backup lsappinfo fork every 60s when AX is granted.
            let axTrusted = AXIsProcessTrusted()
            let runLS = axTrusted ? (self.pollTick % 15 == 0) : (self.pollTick % 3 == 0)
            self.pollBadgesAsync(includeLSAppInfo: runLS)

            // Window-presence backup check every 8s (launch/quit/activate/hide notifications already update instantaneously)
            if self.pollTick % 2 == 0 {
                let currentWindowPIDs = self.pidsWithOpenWindows()
                if currentWindowPIDs != self.lastWindowPIDs {
                    self.lastWindowPIDs = currentWindowPIDs
                    if !self.isDragging {
                        self.rebuildDock()
                    } else {
                        self.pendingRefresh = true
                    }
                }
            }

            if self.pollTick % 3 == 0 {
                self.refreshVolumeAsync()
            }
            if self.pollTick % 8 == 0 {
                self.refreshTrashStatus()
                self.refreshBatteryStatus()
            }
        }
        badgeTimer?.tolerance = 1.5
    }

    @objc private func handleScreenSleep() {
        isScreenAsleep = true
        badgeTimer?.invalidate()
        badgeTimer = nil
        clockTimer?.invalidate()
        clockTimer = nil
    }

    @objc private func handleScreenWake() {
        isScreenAsleep = false
        lastClockMinute = -1
        clockView.needsDisplay = true
        refreshBatteryStatus()
        refreshVolumeAsync()
        pollBadgesAsync(includeLSAppInfo: true)
        startTimers()
    }

    private func loadConfig() {
        if let data = try? Data(contentsOf: configURL),
           let loaded = try? JSONDecoder().decode(DockConfig.self, from: data) {
            config = loaded
            configMtime = (try? FileManager.default.attributesOfItem(atPath: configURL.path)[.modificationDate]) as? Date
        } else {
            config = .defaultConfig
            saveConfig()
        }
    }

    private func saveConfig() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
            configMtime = (try? FileManager.default.attributesOfItem(atPath: configURL.path)[.modificationDate]) as? Date
        }
    }

    private func checkConfigReload() {
        guard !isDragging else { return }
        if let mtime = (try? FileManager.default.attributesOfItem(atPath: configURL.path)[.modificationDate]) as? Date,
           mtime != configMtime {
            loadConfig()
            iconCache.clear()
            applyBarTheme()
            rebuildDock()
        }
    }

    // MARK: - Panel & Popup Setup

    private func setupPanel() {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        panel = DockPanel(
            contentRect: NSRect(x: sf.minX, y: sf.minY + config.bottom_offset, width: sf.width, height: panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true

        // Pure near-pitch-black surface (NO grey NSVisualEffectView frost!)
        barSurface = PlasmaBarSurfaceView(frame: NSRect(x: 0, y: 0, width: sf.width, height: panelHeight))
        barSurface.wantsLayer = true
        barSurface.autoresizingMask = [.width, .height]
        barSurface.onRightClickEmpty = { [weak self] ev in
            guard let self = self else { return }
            self.showPanelContextMenu(event: ev, view: self.barSurface)
        }
        panel.contentView = barSurface

        // Subtle 1px top hairline across full screen width
        topBorderView = NSView(frame: NSRect(x: 0, y: panelHeight - 1, width: sf.width, height: 1))
        topBorderView.wantsLayer = true
        barSurface.addSubview(topBorderView)

        // Far-left Doom II Monochrome Cacodemon Launcher button
        launcherBtn = CacodemonLauncherButton(frame: .zero)
        launcherBtn.onClick = { [weak self] in self?.toggleKickoffLauncher() }
        launcherBtn.onRightClick = { [weak self] ev in
            guard let self = self else { return }
            self.showPanelContextMenu(event: ev, view: self.launcherBtn)
        }
        launcherBtn.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips && !self.kickoffPanel.isVisible {
                self.showTooltip("Application Launcher", above: self.launcherBtn)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(launcherBtn)

        leftSepView = PlasmaSeparatorView(frame: .zero)
        barSurface.addSubview(leftSepView)

        midSepView = PlasmaSeparatorView(frame: .zero)
        barSurface.addSubview(midSepView)

        rightSepView = PlasmaSeparatorView(frame: .zero)
        barSurface.addSubview(rightSepView)

        // System Tray icons
        trashView = DockTrashView(theme: config.theme, frame: .zero)
        trashView.delegate = self
        barSurface.addSubview(trashView)

        volumeView = PlasmaTrayIconView(kind: .volume, frame: .zero)
        volumeView.onClick = { [weak self] in self?.toggleMuteVolume() }
        volumeView.onRightClick = { [weak self] _ in self?.openSystemSettingsPane("com.apple.Sound-Settings.extension") }
        volumeView.onScrollDelta = { [weak self] dy in self?.nudgeVolume(delta: dy) }
        volumeView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                let txt = self.volumeView.isMuted ? "Audio Volume: Muted (Click to unmute)" : "Audio Volume: \(self.volumeView.volumeLevel)% (Scroll to adjust)"
                self.showTooltip(txt, above: self.volumeView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(volumeView)

        networkView = PlasmaTrayIconView(kind: .network, frame: .zero)
        networkView.onClick = { [weak self] in self?.openSystemSettingsPane("com.apple.wifi-settings-extension") }
        networkView.onRightClick = { [weak self] ev in self?.showPanelContextMenu(event: ev, view: self!.networkView) }
        networkView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                let txt = self.networkView.networkConnected
                    ? (self.networkView.networkIsWifi ? "Networks: Wi-Fi Connected" : "Networks: Wired Connected")
                    : "Networks: Disconnected"
                self.showTooltip(txt, above: self.networkView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(networkView)

        bluetoothView = PlasmaTrayIconView(kind: .bluetooth, frame: .zero)
        bluetoothView.onClick = { [weak self] in self?.openSystemSettingsPane("com.apple.BluetoothSettings") }
        bluetoothView.onRightClick = { [weak self] ev in self?.showPanelContextMenu(event: ev, view: self!.bluetoothView) }
        bluetoothView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                self.showTooltip("Bluetooth Settings", above: self.bluetoothView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(bluetoothView)

        batteryView = PlasmaTrayIconView(kind: .battery, frame: .zero)
        batteryView.onClick = { [weak self] in self?.openSystemSettingsPane("com.apple.Battery-Settings.extension") }
        batteryView.onRightClick = { [weak self] ev in self?.showPanelContextMenu(event: ev, view: self!.batteryView) }
        batteryView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                self.showTooltip(self.batteryTooltipText, above: self.batteryView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(batteryView)

        chevronView = PlasmaTrayIconView(kind: .chevron, frame: .zero)
        chevronView.onClick = { [weak self] in
            guard let self = self else { return }
            if let ev = NSApp.currentEvent {
                self.showTrayQuickMenu(event: ev, view: self.chevronView)
            }
        }
        chevronView.onRightClick = { [weak self] ev in
            guard let self = self else { return }
            self.showTrayQuickMenu(event: ev, view: self.chevronView)
        }
        chevronView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                self.showTooltip("Status & Notifications", above: self.chevronView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(chevronView)

        // Stacked Plasma Digital Clock
        clockView = PlasmaClockView(frame: .zero)
        clockView.onClick = { [weak self] in self?.toggleCalendarPopup() }
        clockView.onRightClick = { [weak self] ev in
            guard let self = self else { return }
            self.showClockContextMenu(event: ev, view: self.clockView)
        }
        barSurface.addSubview(clockView)

        // Far-right Peek at Desktop edge strip
        peekView = PeekDesktopView(frame: .zero)
        peekView.onClick = { [weak self] in self?.togglePeekDesktop() }
        peekView.onHoverChanged = { [weak self] hovered in
            guard let self = self else { return }
            if hovered && self.config.show_tooltips {
                self.showTooltip("Peek at Desktop", above: self.peekView)
            } else {
                self.tooltip.hideTooltip()
            }
        }
        barSurface.addSubview(peekView)

        // Live drop insertion indicator when dragging an app from All Applications onto the bar
        dropIndicatorView = NSView(frame: .zero)
        dropIndicatorView.wantsLayer = true
        dropIndicatorView.layer?.cornerRadius = 1.5
        dropIndicatorView.layer?.zPosition = 200
        dropIndicatorView.isHidden = true
        barSurface.addSubview(dropIndicatorView)

        applyBarTheme()
        panel.orderFrontRegardless()
    }

    private func setupPopups() {
        kickoffPanel = KickoffLauncherPanel(iconCache: iconCache)
        kickoffPanel.onLaunchApp = { url in
            let openCfg = NSWorkspace.OpenConfiguration()
            openCfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: openCfg, completionHandler: nil)
        }
        kickoffPanel.onOpenFile = { url in
            NSWorkspace.shared.open(url)
        }
        kickoffPanel.onOpenURLString = { urlStr in
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
        }
        kickoffPanel.onDragAppBegan = { [weak self] app, icon, pt in
            self?.handleLauncherDragBegan(app: app, icon: icon, screenPoint: pt)
        }
        kickoffPanel.onDragAppMoved = { [weak self] app, pt in
            self?.handleLauncherDragMoved(app: app, screenPoint: pt)
        }
        kickoffPanel.onDragAppEnded = { [weak self] app, pt in
            self?.handleLauncherDragEnded(app: app, screenPoint: pt)
        }
        kickoffPanel.onRowRightClick = { [weak self] app, ev, view in
            self?.showLauncherRowContextMenu(app: app, event: ev, view: view)
        }
        kickoffPanel.onFileRightClick = { [weak self] url, ev, view in
            self?.showLauncherFileContextMenu(url: url, event: ev, view: view)
        }
        kickoffPanel.onPowerAction = { [weak self] tag in
            self?.handlePowerAction(tag)
        }
        kickoffPanel.onCloseRequested = { [weak self] in
            self?.dismissPopups()
        }

        calendarPanel = PlasmaCalendarPanel()
    }

    private func barDropZoneRect() -> NSRect {
        // Generous vertical tolerance above the bar for effortless dropping
        NSRect(
            x: panel.frame.minX,
            y: panel.frame.minY,
            width: panel.frame.width,
            height: panel.frame.height + 18
        )
    }

    private func pinnedInsertionSlot(forScreenX screenX: CGFloat) -> (index: Int, indicatorX: CGFloat) {
        let localX = screenX - panel.frame.minX
        let layout = computeLayout(screenWidth: panel.frame.width)
        let pinnedCount = itemViews.filter { $0.item.section == .pinned }.count
        guard pinnedCount > 0 else {
            return (0, layout.taskAreaMinX)
        }
        for i in 0..<pinnedCount {
            let f = layout.taskFrames[i]
            if localX < f.midX {
                let x = (i == 0) ? max(layout.taskAreaMinX - 2, f.minX - 1.5) : (layout.taskFrames[i - 1].maxX + f.minX) / 2.0
                return (i, x)
            }
        }
        let last = layout.taskFrames[pinnedCount - 1]
        return (pinnedCount, last.maxX + 2.0)
    }

    private func handleLauncherDragBegan(app: InstalledAppEntry, icon: NSImage, screenPoint: NSPoint) {
        isDragging = true
        tooltip.hideTooltip()
        dragGhost.show(icon: icon, at: screenPoint, accentHex: config.theme.accent)
    }

    private func handleLauncherDragMoved(app: InstalledAppEntry, screenPoint: NSPoint) {
        dragGhost.move(to: screenPoint)
        if barDropZoneRect().contains(screenPoint) {
            dragGhost.setOverDropZone(true)
            let slot = pinnedInsertionSlot(forScreenX: screenPoint.x)
            dropIndicatorView.frame = NSRect(x: round(slot.indicatorX - 1.5), y: 4, width: 3, height: max(14, panelHeight - 8))
            dropIndicatorView.isHidden = false
            let alreadyPinned = config.pinned_apps.contains { normKey($0) == normKey(app.name) }
            let tip = alreadyPinned ? "Move \(app.name) here" : "Pin \(app.name) here"
            let indicatorScreenX = panel.frame.minX + slot.indicatorX
            tooltip.show(text: tip, above: NSPoint(x: indicatorScreenX, y: panel.frame.maxY), accentHex: config.theme.accent)
        } else {
            dragGhost.setOverDropZone(false)
            dropIndicatorView.isHidden = true
            tooltip.hideTooltip()
        }
    }

    private func handleLauncherDragEnded(app: InstalledAppEntry, screenPoint: NSPoint) {
        isDragging = false
        dragGhost.hideGhost()
        dropIndicatorView.isHidden = true

        if barDropZoneRect().contains(screenPoint) {
            let slot = pinnedInsertionSlot(forScreenX: screenPoint.x)
            var targetIdx = slot.index
            let key = normKey(app.name)
            if let existingIdx = config.pinned_apps.firstIndex(where: { normKey($0) == key }) {
                config.pinned_apps.remove(at: existingIdx)
                if existingIdx < targetIdx {
                    targetIdx -= 1
                }
            }
            targetIdx = min(max(targetIdx, 0), config.pinned_apps.count)
            config.pinned_apps.insert(app.name, at: targetIdx)
            config.recent_apps.removeAll { normKey($0) == key }
            saveConfig()
            rebuildDock()
            kickoffPanel.updateFavorites(config.pinned_apps)

            if targetIdx < itemViews.count {
                showTooltip("Pinned \(app.name)", above: itemViews[targetIdx], autoHideAfter: 1.2)
            } else {
                tooltip.hideTooltip()
            }
        } else {
            tooltip.hideTooltip()
        }

        if pendingRefresh {
            pendingRefresh = false
            rebuildDock()
        }
    }

    private func showLauncherRowContextMenu(app: InstalledAppEntry, event: NSEvent, view: NSView) {
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)
        let isPinned = config.pinned_apps.contains { normKey($0) == normKey(app.name) }

        if isPinned {
            let unpin = NSMenuItem(title: "Unpin from Panel", action: #selector(menuUnpinApp(_:)), keyEquivalent: "")
            unpin.target = self; unpin.representedObject = app.name
            menu.addItem(unpin)
        } else {
            let pin = NSMenuItem(title: "Pin to Panel", action: #selector(menuPinApp(_:)), keyEquivalent: "")
            pin.target = self; pin.representedObject = app.name
            menu.addItem(pin)
        }

        let launch = NSMenuItem(title: "Launch \(app.name)", action: #selector(menuLaunchURL(_:)), keyEquivalent: "")
        launch.target = self; launch.representedObject = app.url
        menu.addItem(launch)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func showLauncherFileContextMenu(url: URL, event: NSEvent, view: NSView) {
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)

        let openItem = NSMenuItem(title: "Open \(url.lastPathComponent)", action: #selector(menuOpenFileURL(_:)), keyEquivalent: "")
        openItem.target = self; openItem.representedObject = url
        menu.addItem(openItem)

        let revealItem = NSMenuItem(title: "Reveal in Finder", action: #selector(menuRevealFileURL(_:)), keyEquivalent: "")
        revealItem.target = self; revealItem.representedObject = url
        menu.addItem(revealItem)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuOpenFileURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        dismissPopups()
        NSWorkspace.shared.open(url)
    }

    @objc private func menuRevealFileURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        dismissPopups()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func menuLaunchURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        dismissPopups()
        let openCfg = NSWorkspace.OpenConfiguration()
        openCfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: openCfg, completionHandler: nil)
    }

    private func applyBarTheme() {
        let t = config.theme
        let accent = NSColor.fromHex(t.accent)
        barSurface.layer?.backgroundColor = NSColor.fromHex(t.pill_bg, alpha: t.pill_alpha).cgColor
        topBorderView.layer?.backgroundColor = NSColor.fromHex(t.pill_border, alpha: t.pill_border_alpha).cgColor
        dropIndicatorView?.layer?.backgroundColor = accent.cgColor
        launcherBtn.accentColor = accent
        leftSepView.lineColor = NSColor.fromHex(t.divider)
        midSepView.lineColor = NSColor.fromHex(t.divider)
        rightSepView.lineColor = NSColor.fromHex(t.divider)
        trashView.theme = t
        trashView.needsDisplay = true
        for v in [volumeView, networkView, bluetoothView, batteryView, chevronView] {
            v?.accentColor = accent
        }
        clockView.accentColor = accent
        clockView.use24Hour = config.clock_24h
        peekView.accentColor = accent
    }

    // MARK: - Popups & Global Outside-Click Dismiss

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self else { return }
            let loc = NSEvent.mouseLocation
            if self.panel.frame.contains(loc) { return }
            if self.kickoffPanel.isVisible && self.kickoffPanel.frame.contains(loc) { return }
            if self.calendarPanel.isVisible && self.calendarPanel.frame.contains(loc) { return }
            self.dismissPopups()
        }
    }

    private func removeOutsideClickMonitor() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
    }

    private func dismissPopups() {
        if kickoffPanel.isVisible {
            kickoffPanel.orderOut(nil)
            launcherBtn.isOpen = false
        }
        if calendarPanel.isVisible {
            calendarPanel.orderOut(nil)
            clockView.isOpen = false
        }
        removeOutsideClickMonitor()
    }

    private func toggleKickoffLauncher() {
        tooltip.hideTooltip()
        if kickoffPanel.isVisible {
            dismissPopups()
            return
        }
        dismissPopups()
        scanInstalledAppsAsync()
        let origin = NSPoint(x: panel.frame.minX + 4, y: panel.frame.maxY + 4)
        launcherBtn.isOpen = true
        kickoffPanel.showLauncher(
            aboveBottomLeft: origin,
            favorites: config.pinned_apps,
            installedApps: installedApps,
            iconStyle: config.icon_style,
            accentHex: config.theme.accent
        )
        installOutsideClickMonitor()
    }

    private func toggleCalendarPopup() {
        tooltip.hideTooltip()
        if calendarPanel.isVisible {
            dismissPopups()
            return
        }
        dismissPopups()
        let rightTop = NSPoint(x: panel.frame.maxX - 4, y: panel.frame.maxY + 4)
        clockView.isOpen = true
        calendarPanel.showCalendar(aboveBottomRight: rightTop, accentHex: config.theme.accent)
        installOutsideClickMonitor()
    }

    private func handlePowerAction(_ tag: String) {
        switch tag {
        case "sleep":
            runSimple("/usr/bin/pmset", args: ["displaysleepnow"])
        case "lock":
            runSimple("/usr/bin/osascript", args: ["-e", "tell application \"System Events\" to keystroke \"q\" using {command down, control down}"])
        case "restart":
            runSimple("/usr/bin/osascript", args: ["-e", "tell application \"System Events\" to restart"])
        case "shutdown":
            runSimple("/usr/bin/osascript", args: ["-e", "tell application \"System Events\" to shut down"])
        default:
            break
        }
    }

    private func togglePeekDesktop() {
        tooltip.hideTooltip()
        if !desktopPeeking {
            let visibleApps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && !$0.isHidden && $0.bundleIdentifier != "com.apple.finder"
            }
            hiddenBeforePeek = visibleApps
            for app in visibleApps { app.hide() }
            desktopPeeking = true
        } else {
            for app in hiddenBeforePeek where !app.isTerminated {
                app.unhide()
            }
            hiddenBeforePeek.removeAll()
            desktopPeeking = false
        }
    }

    private func openSystemSettingsPane(_ paneID: String) {
        tooltip.hideTooltip()
        if let url = URL(string: "x-apple.systempreferences:\(paneID)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func runSimple(_ path: String, args: [String]) {
        sysQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
        }
    }

    // MARK: - Installed Apps Scan (for Kickoff Launcher)

    private func scanInstalledAppsAsync() {
        sysQueue.async { [weak self] in
            let dirs = [
                "/Applications",
                "/System/Applications",
                "/System/Applications/Utilities",
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
            ]
            var entries: [InstalledAppEntry] = []
            var seen = Set<String>()

            let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
            entries.append(InstalledAppEntry(name: "Finder", url: finderURL))
            seen.insert("finder")

            for dir in dirs {
                guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
                for file in items where file.hasSuffix(".app") {
                    let name = (file as NSString).deletingPathExtension
                    let key = name.lowercased()
                    if seen.contains(key) { continue }
                    seen.insert(key)
                    let fullURL = URL(fileURLWithPath: (dir as NSString).appendingPathComponent(file))
                    entries.append(InstalledAppEntry(name: name, url: fullURL))
                }
            }
            entries.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                self?.installedApps = entries
                self?.kickoffPanel?.updateInstalledApps(entries)
            }
        }
    }

    // MARK: - Live System Telemetry

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let connected = (path.status == .satisfied)
            let wifi = path.usesInterfaceType(.wifi)
            DispatchQueue.main.async {
                self?.networkView.networkConnected = connected
                self?.networkView.networkIsWifi = wifi
            }
        }
        pathMonitor.start(queue: netQueue)
    }

    private func refreshBatteryStatus() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any] else {
            return
        }
        let cur = (desc["Current Capacity"] as? Int) ?? 100
        let maxCap = max(1, (desc["Max Capacity"] as? Int) ?? 100)
        let pct = min(100, max(0, Int(round(Double(cur) * 100.0 / Double(maxCap)))))
        let isCharging = (desc["Is Charging"] as? Bool) ?? ((desc["Is Charging"] as? Int) == 1)
        let isAC = ((desc["Power Source State"] as? String) == "AC Power")
        let mins = isCharging ? (desc["Time to Full Charge"] as? Int) : (desc["Time to Empty"] as? Int)

        var detail = isCharging ? "Charging" : (isAC ? "Plugged In" : "On Battery")
        if let m = mins, m > 0, m < 6000 {
            let h = m / 60
            let rem = m % 60
            let t = h > 0 ? "\(h)h \(rem)m" : "\(rem)m"
            detail = isCharging ? "\(t) to full" : "\(t) left"
        }
        batteryTooltipText = "Battery: \(pct)% (\(detail))"
        batteryView.batteryPercent = pct
        batteryView.batteryCharging = isCharging || isAC
    }

    private func refreshVolumeAsync() {
        sysQueue.async { [weak self] in
            var devID = AudioDeviceID(0)
            var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &sz, &devID) == noErr,
                  devID != kAudioObjectUnknown else { return }

            var vol: Float32 = 0
            var volSz = UInt32(MemoryLayout<Float32>.size)
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &volSz, &vol) != noErr {
                volAddr.mSelector = kAudioDevicePropertyVolumeScalar
                volAddr.mElement = 1
                _ = AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &volSz, &vol)
            }

            var muted: UInt32 = 0
            var muteSz = UInt32(MemoryLayout<UInt32>.size)
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSz, &muted) != noErr {
                muteAddr.mElement = 1
                _ = AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSz, &muted)
            }

            let lvl = Int(round(vol * 100.0))
            let isMuted = (muted != 0)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.volumeView.volumeLevel != lvl { self.volumeView.volumeLevel = lvl }
                if self.volumeView.isMuted != isMuted { self.volumeView.isMuted = isMuted }
            }
        }
    }

    private func toggleMuteVolume() {
        let nextMute = !volumeView.isMuted
        volumeView.isMuted = nextMute
        runSimple("/usr/bin/osascript", args: ["-e", "set volume output muted \(nextMute ? "true" : "false")"])
    }

    private func nudgeVolume(delta: CGFloat) {
        let step = delta > 0 ? 5 : -5
        let next = min(100, max(0, volumeView.volumeLevel + step))
        volumeView.volumeLevel = next
        volumeView.isMuted = (next == 0)
        runSimple("/usr/bin/osascript", args: ["-e", "set volume output volume \(next)"])
        showTooltip("Audio Volume: \(next)%", above: volumeView, autoHideAfter: 0.9)
    }

    // MARK: - Notifications & Workspace Sync

    private func subscribeNotifications() {
        let wsnc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ]
        for n in names {
            wsnc.addObserver(self, selector: #selector(handleWorkspaceChange(_:)), name: n, object: nil)
        }
        wsnc.addObserver(self, selector: #selector(handleScreenSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func handleWorkspaceChange(_ note: Notification) {
        panel.orderFrontRegardless()
        if isDragging {
            pendingRefresh = true
            return
        }
        rebuildDock()
        pollBadgesAsync()
    }

    @objc private func handleScreenChange() {
        layoutDock(animated: false)
        panel.orderFrontRegardless()
    }

    // MARK: - Running Apps, Recents & Badges

    private func normKey(_ name: String) -> String {
        let invisible = CharacterSet.controlCharacters.union(
            CharacterSet(charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}\u{FEFF}")
        )
        let cleaned = String(name.unicodeScalars.filter { !invisible.contains($0) })
        let low = cleaned.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return nameAliases[low] ?? low
    }

    private func findBundleURL(forAppName name: String) -> URL? {
        let dirs = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Library/CoreServices",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
        ]
        let candidates = name == "iTerm2" ? ["iTerm.app", "iTerm2.app"] : ["\(name).app"]
        for dir in dirs {
            for c in candidates {
                let path = (dir as NSString).appendingPathComponent(c)
                if FileManager.default.fileExists(atPath: path) {
                    return URL(fileURLWithPath: path)
                }
            }
        }
        return nil
    }

    private static let lsLabelRegex = try? NSRegularExpression(pattern: "\"label\"\\s*=\\s*\"?([^\"\\s\\};]+)\"?", options: [])

    private func badgeFor(name: String, bundleID: String?, bundleURL: URL?, pid: pid_t?) -> String {
        if let pid = pid, let b = badgesByPID[pid], !b.isEmpty { return b }
        if let bid = bundleID?.lowercased(), let b = badgesByBundleID[bid], !b.isEmpty { return b }
        if let url = bundleURL {
            if let bid = Bundle(url: url)?.bundleIdentifier?.lowercased(), let b = badgesByBundleID[bid], !b.isEmpty {
                return b
            }
            let stem = normKey(url.deletingPathExtension().lastPathComponent)
            if let b = badgesByKey[stem], !b.isEmpty { return b }
        }
        let k = normKey(name)
        if let b = badgesByKey[k], !b.isEmpty { return b }
        return ""
    }

    private func readAppleDockAXBadges() -> (byKey: [String: String], byBundleID: [String: String]) {
        var byKey: [String: String] = [:]
        var byBundleID: [String: String] = [:]
        guard AXIsProcessTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return (byKey, byBundleID)
        }

        let axDock = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axDock, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return (byKey, byBundleID)
        }

        for child in children {
            var listRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &listRef) == .success,
                  let items = listRef as? [AXUIElement] else { continue }
            for item in items {
                var badgeRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &badgeRef) == .success,
                      let rawBadge = badgeRef as? String else { continue }
                let label = rawBadge.trimmingCharacters(in: .whitespacesAndNewlines)
                if label.isEmpty { continue }

                var titleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success,
                   let title = titleRef as? String, !title.isEmpty {
                    byKey[normKey(title)] = label
                }

                var urlRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &urlRef) == .success {
                    let itemURL: URL? = (urlRef as? URL) ?? ((urlRef as? String).flatMap { URL(string: $0) })
                    if let url = itemURL {
                        let stem = normKey(url.deletingPathExtension().lastPathComponent)
                        if !stem.isEmpty { byKey[stem] = label }
                        if let bid = Bundle(url: url)?.bundleIdentifier?.lowercased() {
                            byBundleID[bid] = label
                        }
                    }
                }
            }
        }
        return (byKey, byBundleID)
    }

    private func pollBadgesAsync(includeLSAppInfo: Bool = false) {
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !ignoredBundleIDs.contains($0.bundleIdentifier ?? "")
        }
        let appSnapshots: [(pid: pid_t, name: String, bundleID: String?, bundleURL: URL?)] = regularApps.map {
            ($0.processIdentifier, $0.localizedName ?? "", $0.bundleIdentifier, $0.bundleURL)
        }

        badgeQueue.async { [weak self] in
            guard let self = self else { return }
            var newBadgesByPID: [pid_t: String] = includeLSAppInfo ? [:] : self.badgesByPID

            // 1. Official Apple Dock Accessibility API (reads WhatsApp, Messages, Mail, System Settings — open OR closed, 0 forks!)
            let axRes = self.readAppleDockAXBadges()
            var newBadgesByKey = axRes.byKey
            var newBadgesByBundleID = axRes.byBundleID

            // 2. Companion lsappinfo check (throttled to every 12s when AX is active to eliminate thousands of process forks/hr)
            if includeLSAppInfo {
                for app in appSnapshots {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
                    proc.arguments = ["info", "-only", "StatusLabel", "#\(app.pid)"]
                    let pipe = Pipe()
                    proc.standardOutput = pipe
                    proc.standardError = FileHandle.nullDevice
                    do {
                        try proc.run()
                        let data = pipe.fileHandleForReading.readDataToEndOfFile()
                        proc.waitUntilExit()
                        if let out = String(data: data, encoding: .utf8),
                           let regex = Self.lsLabelRegex,
                           let match = regex.firstMatch(in: out, range: NSRange(out.startIndex..., in: out)),
                           let r = Range(match.range(at: 1), in: out) {
                            let label = String(out[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !label.isEmpty && label != "NULL" {
                                newBadgesByPID[app.pid] = label
                                if let bid = app.bundleID?.lowercased(), newBadgesByBundleID[bid] == nil {
                                    newBadgesByBundleID[bid] = label
                                }
                                if !app.name.isEmpty {
                                    let k = self.normKey(app.name)
                                    if newBadgesByKey[k] == nil { newBadgesByKey[k] = label }
                                }
                            }
                        }
                    } catch {}
                }
            }

            DispatchQueue.main.async {
                if newBadgesByPID != self.badgesByPID ||
                   newBadgesByKey != self.badgesByKey ||
                   newBadgesByBundleID != self.badgesByBundleID {
                    self.badgesByPID = newBadgesByPID
                    self.badgesByKey = newBadgesByKey
                    self.badgesByBundleID = newBadgesByBundleID
                    if !self.isDragging {
                        self.rebuildDock()
                    } else {
                        self.pendingRefresh = true
                    }
                }
            }
        }
    }

    private var lastWindowPIDs: Set<pid_t> = []

    private func pidsWithOpenWindows() -> Set<pid_t> {
        var result = Set<pid_t>()
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return result
        }
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
            guard let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  let bw = bounds["Width"] as? Double,
                  let bh = bounds["Height"] as? Double,
                  bw >= 50, bh >= 50 else { continue }
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t {
                result.insert(pid)
            } else if let pidNum = w[kCGWindowOwnerPID as String] as? NSNumber {
                result.insert(pidNum.int32Value)
            }
        }
        return result
    }

    private func buildDesiredItems() -> [DockAppItem] {
        let windowPIDs = pidsWithOpenWindows()
        lastWindowPIDs = windowPIDs
        let now = Date()
        let running = NSWorkspace.shared.runningApplications.filter { app in
            guard app.activationPolicy == .regular else { return false }
            if let bid = app.bundleIdentifier, ignoredBundleIDs.contains(bid) { return false }
            return true
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        var runningByKey: [String: NSRunningApplication] = [:]
        for app in running {
            if let name = app.localizedName {
                runningByKey[normKey(name)] = app
            }
            if let stem = app.bundleURL?.deletingPathExtension().lastPathComponent {
                runningByKey[normKey(stem)] = app
            }
        }

        var pinnedKeys = Set<String>()
        var matchedPIDs = Set<pid_t>()
        var result: [DockAppItem] = []

        // 1. Pinned apps (left of separator)
        for pname in config.pinned_apps {
            let pkey = normKey(pname)
            pinnedKeys.insert(pkey)
            let runApp = runningByKey[pkey]
            if let r = runApp { matchedPIDs.insert(r.processIdentifier) }
            let pid = runApp?.processIdentifier
            let url = runApp?.bundleURL ?? findBundleURL(forAppName: pname)
            let badge = badgeFor(name: pname, bundleID: runApp?.bundleIdentifier, bundleURL: url, pid: pid)
            let pair = iconCache.icons(for: url, appName: pname, style: config.icon_style, accentHex: config.theme.accent)
            result.append(DockAppItem(
                id: "pin:\(pkey)",
                displayName: pname,
                section: .pinned,
                bundleID: runApp?.bundleIdentifier,
                bundleURL: url,
                runningApp: runApp,
                isActive: pid != nil && pid == frontPID,
                badge: badge,
                normalIcon: pair.normal,
                highlightIcon: pair.highlight
            ))
        }

        // 2. Right of separator: currently open unpinned apps with at least one window OR an active notification badge
        let hiddenKeys = Set(config.hidden_apps.map { normKey($0) })
        var openKeysAdded = Set<String>()
        for app in running where !matchedPIDs.contains(app.processIdentifier) {
            let pid = app.processIdentifier
            let rawName = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "App"
            let name = rawName.trimmingCharacters(in: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "\u{200E}\u{200F}\u{FEFF}")))
            let key = normKey(name)
            let bidLow = (app.bundleIdentifier ?? "").lowercased()
            if hiddenKeys.contains(key) || (!bidLow.isEmpty && hiddenKeys.contains(bidLow)) { continue }
            let badge = badgeFor(name: name, bundleID: app.bundleIdentifier, bundleURL: app.bundleURL, pid: pid)
            let recentlyLaunched = now.timeIntervalSince(app.launchDate ?? .distantPast) < 2.5
            guard windowPIDs.contains(pid) || app.isHidden || recentlyLaunched || !badge.isEmpty else { continue }
            if pinnedKeys.contains(key) || openKeysAdded.contains(key) { continue }
            openKeysAdded.insert(key)

            let pair = iconCache.icons(for: app.bundleURL, appName: name, style: config.icon_style, accentHex: config.theme.accent)
            result.append(DockAppItem(
                id: "rec:\(key)",
                displayName: name,
                section: .recent,
                bundleID: app.bundleIdentifier,
                bundleURL: app.bundleURL,
                runningApp: app,
                isActive: app.processIdentifier == frontPID,
                badge: badge,
                normalIcon: pair.normal,
                highlightIcon: pair.highlight
            ))
        }

        return result
    }

    private func rebuildDock() {
        let desired = buildDesiredItems()
        var existingByID = Dictionary(uniqueKeysWithValues: itemViews.map { ($0.item.id, $0) })
        var nextViews: [DockItemView] = []

        for item in desired {
            if let v = existingByID.removeValue(forKey: item.id) {
                v.item = item
                v.theme = config.theme
                v.iconSize = effectiveIconSize
                v.needsDisplay = true
                nextViews.append(v)
            } else {
                let v = DockItemView(
                    item: item,
                    theme: config.theme,
                    iconSize: effectiveIconSize,
                    frame: NSRect(x: 0, y: 0, width: panelHeight, height: panelHeight)
                )
                v.delegate = self
                barSurface.addSubview(v)
                nextViews.append(v)
            }
        }

        for (_, stale) in existingByID {
            stale.removeFromSuperview()
        }

        itemViews = nextViews
        layoutDock(animated: false)
    }

    // MARK: - Full-Width Pitch-Black Icons-Only Plasma Layout Engine

    private func computeLayout(screenWidth: CGFloat) -> (
        taskFrames: [NSRect],
        midSepX: CGFloat?,
        taskAreaMinX: CGFloat,
        taskAreaMaxX: CGFloat,
        rightSepX: CGFloat
    ) {
        let h = panelHeight
        let leftX: CGFloat = 2 + (h + 4) + 10 // Cacodemon launcher + left separator
        let taskAreaMinX = leftX + 2

        let peekW: CGFloat = 12
        let clockW: CGFloat = config.clock_24h ? 74 : 84
        let trayIconW: CGFloat = 30
        let trayCount: CGFloat = 6
        let rightClusterW = peekW + clockW + 6 + trayIconW * trayCount + 10
        let rightSepX = screenWidth - rightClusterW
        let taskAreaMaxX = rightSepX - 6

        let pinned = itemViews.filter { $0.item.section == .pinned }
        let recents = itemViews.filter { $0.item.section == .recent }
        let hasMidSep = !pinned.isEmpty && !recents.isEmpty
        let sepSpace: CGFloat = hasMidSep ? 14 : 0
        let gap: CGFloat = 3
        let totalGaps = CGFloat(max(0, itemViews.count - 1)) * gap

        let availableW = max(120, taskAreaMaxX - taskAreaMinX - sepSpace - totalGaps)
        let idealTileW: CGFloat = max(42, h + 2)
        let projectedTotal = CGFloat(itemViews.count) * idealTileW
        let tileW: CGFloat = projectedTotal > availableW
            ? max(30, floor(availableW / CGFloat(max(1, itemViews.count))))
            : idealTileW

        var x = taskAreaMinX
        var frames: [NSRect] = []
        var midSepX: CGFloat? = nil

        for (idx, _) in itemViews.enumerated() {
            if hasMidSep && idx == pinned.count {
                midSepX = x + 2
                x += sepSpace
            }
            frames.append(NSRect(x: x, y: 0, width: tileW, height: h - 1))
            x += tileW + gap
        }

        return (frames, midSepX, taskAreaMinX, taskAreaMaxX, rightSepX)
    }

    private func layoutDock(animated: Bool, excluding excluded: DockItemView? = nil) {
        let pinned = itemViews.filter { $0.item.section == .pinned }
        let recents = itemViews.filter { $0.item.section == .recent }
        itemViews = pinned + recents

        let screen = NSScreen.screens.first ?? NSScreen.main
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let h = panelHeight

        if !isDragging {
            panel.setFrame(NSRect(x: sf.minX, y: sf.minY + config.bottom_offset, width: sf.width, height: h), display: true)
            barSurface.frame = NSRect(x: 0, y: 0, width: sf.width, height: h)
            topBorderView.frame = NSRect(x: 0, y: h - 1, width: sf.width, height: 1)
        }

        // Far-left Doom II Cacodemon Launcher + separator (no pager)
        launcherBtn.frame = NSRect(x: 2, y: 0, width: h + 4, height: h - 1)
        leftSepView.frame = NSRect(x: 2 + h + 4, y: 0, width: 10, height: h - 1)

        let layout = computeLayout(screenWidth: sf.width)

        if let mx = layout.midSepX {
            midSepView.isHidden = false
            midSepView.frame = NSRect(x: mx, y: 0, width: 10, height: h - 1)
        } else {
            midSepView.isHidden = true
        }

        rightSepView.frame = NSRect(x: layout.rightSepX, y: 0, width: 10, height: h - 1)

        // System Tray + Clock + Peek (right-to-left)
        let peekW: CGFloat = 12
        let clockW: CGFloat = config.clock_24h ? 74 : 84
        let trayW: CGFloat = 30

        var rx = sf.width
        rx -= peekW
        peekView.frame = NSRect(x: rx, y: 0, width: peekW, height: h - 1)

        rx -= clockW
        clockView.frame = NSRect(x: rx, y: 0, width: clockW, height: h - 1)

        rx -= 6
        let trayOrder: [NSView] = [chevronView, batteryView, bluetoothView, networkView, volumeView, trashView]
        for tv in trayOrder {
            rx -= trayW
            tv.frame = NSRect(x: rx, y: 0, width: trayW, height: h - 1)
        }

        let applyFrames = {
            for (idx, view) in self.itemViews.enumerated() {
                view.iconSize = self.effectiveIconSize
                if view === excluded { continue }
                if animated {
                    view.animator().frame = layout.taskFrames[idx]
                } else {
                    view.frame = layout.taskFrames[idx]
                }
            }
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                applyFrames()
            }
        } else {
            applyFrames()
        }
    }

    // MARK: - Tooltips Helper

    private func showTooltip(_ text: String, above view: NSView, autoHideAfter: TimeInterval? = nil) {
        tooltipHideWorkItem?.cancel()
        tooltipHideWorkItem = nil
        let rectInWin = view.convert(view.bounds, to: nil)
        let rectOnScreen = panel.convertToScreen(rectInWin)
        tooltip.show(text: text, above: NSPoint(x: rectOnScreen.midX, y: rectOnScreen.maxY), accentHex: config.theme.accent)
        if let delay = autoHideAfter {
            let work = DispatchWorkItem { [weak self] in self?.tooltip.hideTooltip() }
            tooltipHideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    // MARK: - Trash Status & Drag-to-Trash

    private func refreshTrashStatus() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: trashURL.path)) ?? []
        let count = entries.filter { $0 != ".DS_Store" }.count
        let full = count > 0
        trashView.itemCount = count
        if trashView.isFull != full {
            trashView.isFull = full
        }
    }

    func trashHoverChanged(_ view: DockTrashView, hovered: Bool) {
        guard !isDragging else { return }
        if hovered && config.show_tooltips {
            refreshTrashStatus()
            let label = view.itemCount > 0 ? "Trash (\(view.itemCount) \(view.itemCount == 1 ? "item" : "items"))" : "Trash (Empty)"
            showTooltip(label, above: view)
        } else {
            tooltip.hideTooltip()
        }
    }

    func trashDragHoverChanged(_ view: DockTrashView, active: Bool, count: Int) {
        if active {
            showTooltip(count == 1 ? "Move to Trash" : "Move \(count) items to Trash", above: view)
        } else {
            tooltip.hideTooltip()
        }
    }

    func trashFilesDropped(_ view: DockTrashView, urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.refreshTrashStatus()
                let msg = error != nil ? "Couldn't Trash" : (urls.count == 1 ? "Moved to Trash" : "Moved \(urls.count) items to Trash")
                self.showTooltip(msg, above: view, autoHideAfter: 1.2)
            }
        }
    }

    func trashClicked(_ view: DockTrashView) {
        tooltip.hideTooltip()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "tell application \"Finder\" to open trash", "-e", "tell application \"Finder\" to activate"]
        try? proc.run()
    }

    func trashRightClicked(_ view: DockTrashView, event: NSEvent) {
        tooltip.hideTooltip()
        refreshTrashStatus()
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)
        let title = view.itemCount > 0 ? "Trash (\(view.itemCount) \(view.itemCount == 1 ? "item" : "items"))" : "Trash (Empty)"
        let hdr = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        hdr.isEnabled = false
        menu.addItem(hdr)
        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "Open Trash", action: #selector(menuOpenTrash), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let emptyItem = NSMenuItem(title: "Empty Trash…", action: #selector(menuEmptyTrash), keyEquivalent: "")
        emptyItem.target = self
        emptyItem.isEnabled = view.isFull
        menu.addItem(emptyItem)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuOpenTrash() { trashClicked(trashView) }

    @objc private func menuEmptyTrash() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "tell application \"Finder\" to empty trash"]
        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.refreshTrashStatus() }
        }
        try? proc.run()
    }

    // MARK: - Task Item Hover, Click & Drag Reordering

    func itemHoverChanged(_ view: DockItemView, hovered: Bool) {
        guard !isDragging else { return }
        if hovered && config.show_tooltips {
            var tip = view.item.displayName
            if !view.item.badge.isEmpty { tip += " (\(view.item.badge))" }
            showTooltip(tip, above: view)
        } else {
            tooltip.hideTooltip()
        }
    }

    func itemClicked(_ view: DockItemView) {
        tooltip.hideTooltip()
        dismissPopups()
        desktopPeeking = false
        if let app = view.item.runningApp {
            if app.isHidden { app.unhide() }
            app.activate(options: [.activateAllWindows])
            if let url = view.item.bundleURL {
                let openCfg = NSWorkspace.OpenConfiguration()
                openCfg.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: openCfg, completionHandler: nil)
            }
        } else if let url = view.item.bundleURL {
            let openCfg = NSWorkspace.OpenConfiguration()
            openCfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: openCfg, completionHandler: nil)
        } else {
            runSimple("/usr/bin/open", args: ["-a", view.item.displayName])
        }
    }

    func itemDragBegan(_ view: DockItemView, screenPoint: NSPoint) {
        tooltip.hideTooltip()
        isDragging = true
        draggedView = view
        dragStartMouseX = screenPoint.x
        dragStartFrameX = view.frame.origin.x
        dragChangedOrder = false
    }

    func itemDragMoved(_ view: DockItemView, screenPoint: NSPoint) {
        guard isDragging, draggedView === view else { return }
        let screen = NSScreen.screens.first ?? NSScreen.main
        let sf = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let layout = computeLayout(screenWidth: sf.width)

        let deltaX = screenPoint.x - dragStartMouseX
        let clampedX = min(max(dragStartFrameX + deltaX, layout.taskAreaMinX), layout.taskAreaMaxX - view.frame.width)
        view.frame.origin.x = clampedX

        let draggedMidX = view.frame.midX

        // Dragging a recent/open unpinned app left across the separator pins it permanently
        if view.item.section == .recent, !midSepView.isHidden, draggedMidX < midSepView.frame.midX {
            let oldPinnedCount = itemViews.filter { $0.item.section == .pinned }.count
            if let oldIdx = itemViews.firstIndex(where: { $0 === view }) {
                itemViews.remove(at: oldIdx)
                view.item.section = .pinned
                view.item.id = "pin:\(normKey(view.item.displayName))"
                itemViews.insert(view, at: oldPinnedCount)
                dragChangedOrder = true
                layoutDock(animated: true, excluding: view)
            }
        }

        let pinnedCount = itemViews.filter { $0.item.section == .pinned }.count
        let sectionViews = itemViews.filter { $0.item.section == view.item.section }
        guard sectionViews.count > 1,
              let curSecIdx = sectionViews.firstIndex(where: { $0 === view }) else { return }

        let updatedLayout = computeLayout(screenWidth: sf.width)
        let offset = view.item.section == .pinned ? 0 : pinnedCount
        var targetSecIdx = curSecIdx
        for i in 0..<sectionViews.count {
            let slotMid = updatedLayout.taskFrames[offset + i].midX
            if i < curSecIdx && draggedMidX < slotMid {
                targetSecIdx = i
                break
            } else if i > curSecIdx && draggedMidX > slotMid {
                targetSecIdx = i
            }
        }

        if targetSecIdx != curSecIdx {
            let moved = itemViews.remove(at: offset + curSecIdx)
            itemViews.insert(moved, at: offset + targetSecIdx)
            dragChangedOrder = true
            layoutDock(animated: true, excluding: view)
        }
    }

    func itemDragEnded(_ view: DockItemView, screenPoint: NSPoint) {
        guard isDragging else { return }
        isDragging = false
        draggedView = nil

        if dragChangedOrder {
            let newPinned = itemViews.filter { $0.item.section == .pinned }.map { $0.item.displayName }
            if newPinned != config.pinned_apps {
                config.pinned_apps = newPinned
                let pinKeys = Set(newPinned.map { normKey($0) })
                config.recent_apps.removeAll { pinKeys.contains(normKey($0)) }
                saveConfig()
            }
        }

        layoutDock(animated: true)

        if pendingRefresh {
            pendingRefresh = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                self?.rebuildDock()
            }
        }
    }

    // MARK: - Context Menus

    func itemRightClicked(_ view: DockItemView, event: NSEvent) {
        tooltip.hideTooltip()
        let item = view.item
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)

        let statusTag = !item.badge.isEmpty ? " (\(item.badge))" : (item.runningApp != nil ? " • Open" : "")
        let hdr = NSMenuItem(title: "\(item.displayName)\(statusTag)", action: nil, keyEquivalent: "")
        hdr.isEnabled = false
        menu.addItem(hdr)
        menu.addItem(.separator())

        if item.section == .recent {
            let pin = NSMenuItem(title: "Pin to Panel", action: #selector(menuPinApp(_:)), keyEquivalent: "")
            pin.target = self; pin.representedObject = item.displayName
            menu.addItem(pin)

            let hideFromDock = NSMenuItem(title: "Hide from Panel", action: #selector(menuHideFromPanel(_:)), keyEquivalent: "")
            hideFromDock.target = self; hideFromDock.representedObject = item.displayName
            menu.addItem(hideFromDock)
        } else {
            let unpin = NSMenuItem(title: "Unpin from Panel", action: #selector(menuUnpinApp(_:)), keyEquivalent: "")
            unpin.target = self; unpin.representedObject = item.displayName
            menu.addItem(unpin)
        }

        if let app = item.runningApp {
            let focus = NSMenuItem(title: app.isHidden ? "Show \(item.displayName)" : "Bring to Front", action: #selector(menuFocusApp(_:)), keyEquivalent: "")
            focus.target = self; focus.representedObject = view
            menu.addItem(focus)

            if !app.isHidden {
                let hide = NSMenuItem(title: "Minimize / Hide", action: #selector(menuHideApp(_:)), keyEquivalent: "")
                hide.target = self; hide.representedObject = app
                menu.addItem(hide)
            }
        } else {
            let open = NSMenuItem(title: "Launch \(item.displayName)", action: #selector(menuFocusApp(_:)), keyEquivalent: "")
            open.target = self; open.representedObject = view
            menu.addItem(open)
        }

        if let url = item.bundleURL {
            let reveal = NSMenuItem(title: "Show Bundle in Files", action: #selector(menuRevealInFinder(_:)), keyEquivalent: "")
            reveal.target = self; reveal.representedObject = url
            menu.addItem(reveal)
        }

        if let app = item.runningApp, app.bundleIdentifier != "com.apple.finder" {
            menu.addItem(.separator())
            let quit = NSMenuItem(title: "Quit \(item.displayName)", action: #selector(menuQuitApp(_:)), keyEquivalent: "")
            quit.target = self; quit.representedObject = app
            menu.addItem(quit)
        }

        menu.addItem(.separator())
        appendPanelSettingsSubmenu(to: menu)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func showPanelContextMenu(event: NSEvent, view: NSView) {
        tooltip.hideTooltip()
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)

        let hdr = NSMenuItem(title: "KDE Plasma Panel", action: nil, keyEquivalent: "")
        hdr.isEnabled = false
        menu.addItem(hdr)
        menu.addItem(.separator())

        addPanelConfigItems(to: menu)
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func showTrayQuickMenu(event: NSEvent, view: NSView) {
        tooltip.hideTooltip()
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)

        let hdr = NSMenuItem(title: "Status & Notifications", action: nil, keyEquivalent: "")
        hdr.isEnabled = false
        menu.addItem(hdr)
        menu.addItem(.separator())

        let sysMon = NSMenuItem(title: "System Monitor (Activity Monitor)", action: #selector(menuOpenActivityMonitor), keyEquivalent: "")
        sysMon.target = self
        menu.addItem(sysMon)

        let sysSet = NSMenuItem(title: "System Settings…", action: #selector(menuOpenSettings), keyEquivalent: "")
        sysSet.target = self
        menu.addItem(sysSet)

        menu.addItem(.separator())
        appendPanelSettingsSubmenu(to: menu)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func showClockContextMenu(event: NSEvent, view: NSView) {
        tooltip.hideTooltip()
        let menu = NSMenu()
        menu.appearance = NSAppearance(named: .darkAqua)

        let toggle24 = NSMenuItem(title: "Use 24-Hour Clock", action: #selector(menuToggle24h), keyEquivalent: "")
        toggle24.target = self
        toggle24.state = config.clock_24h ? .on : .off
        menu.addItem(toggle24)

        let dt = NSMenuItem(title: "Adjust Date & Time…", action: #selector(menuOpenDateTime), keyEquivalent: "")
        dt.target = self
        menu.addItem(dt)

        menu.addItem(.separator())
        appendPanelSettingsSubmenu(to: menu)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func appendPanelSettingsSubmenu(to parent: NSMenu) {
        let item = NSMenuItem(title: "Configure Plasma Panel", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.appearance = NSAppearance(named: .darkAqua)
        addPanelConfigItems(to: sub)
        item.submenu = sub
        parent.addItem(item)
    }

    private func addPanelConfigItems(to menu: NSMenu) {
        let iconParent = NSMenuItem(title: "Icon Theme", action: nil, keyEquivalent: "")
        let iconSub = NSMenu()
        iconSub.appearance = NSAppearance(named: .darkAqua)
        for (title, key) in [("KDE Breeze Plasma", "plasma"), ("Stealth Obsidian Monochrome", "stealth"), ("Native Color Icons", "color")] {
            let mi = NSMenuItem(title: title, action: #selector(menuSelectIconStyle(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = key
            mi.state = (config.icon_style == key) ? .on : .off
            iconSub.addItem(mi)
        }
        iconParent.submenu = iconSub
        menu.addItem(iconParent)

        let heightParent = NSMenuItem(title: "Panel Height", action: nil, keyEquivalent: "")
        let heightSub = NSMenu()
        heightSub.appearance = NSAppearance(named: .darkAqua)
        for preset in heightPresets {
            let mi = NSMenuItem(title: preset.label, action: #selector(menuSelectHeight(_:)), keyEquivalent: "")
            mi.target = self; mi.representedObject = NSNumber(value: Double(preset.height))
            mi.state = (abs(panelHeight - preset.height) < 2) ? .on : .off
            heightSub.addItem(mi)
        }
        heightParent.submenu = heightSub
        menu.addItem(heightParent)

        menu.addItem(.separator())
        let trusted = AXIsProcessTrusted()
        let badgePerm = NSMenuItem(
            title: trusted ? "Notification Badges: Active ✓" : "Enable Notification Badges (Accessibility)…",
            action: #selector(menuOpenAccessibilitySettings),
            keyEquivalent: ""
        )
        badgePerm.target = self
        menu.addItem(badgePerm)

        let editCfg = NSMenuItem(title: "Edit Panel Config…", action: #selector(menuEditConfig), keyEquivalent: "")
        editCfg.target = self
        menu.addItem(editCfg)
    }

    @objc private func menuOpenAccessibilitySettings() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Menu Actions

    @objc private func menuSelectIconStyle(_ sender: NSMenuItem) {
        guard let style = sender.representedObject as? String else { return }
        config.icon_style = style
        iconCache.clear()
        saveConfig()
        rebuildDock()
    }

    @objc private func menuSelectHeight(_ sender: NSMenuItem) {
        guard let num = sender.representedObject as? NSNumber else { return }
        config.panel_height = CGFloat(num.doubleValue)
        config.icon_size = max(18, round(config.panel_height - 18))
        saveConfig()
        layoutDock(animated: true)
    }

    @objc private func menuHideFromPanel(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let key = normKey(name)
        if !config.hidden_apps.contains(where: { normKey($0) == key }) {
            config.hidden_apps.append(name)
            saveConfig()
            rebuildDock()
        }
    }

    @objc private func menuClearRecents() {
        config.recent_apps = []
        saveConfig()
        rebuildDock()
    }

    @objc private func menuToggle24h() {
        config.clock_24h.toggle()
        clockView.use24Hour = config.clock_24h
        saveConfig()
        layoutDock(animated: false)
    }

    @objc private func menuOpenActivityMonitor() {
        runSimple("/usr/bin/open", args: ["-a", "Activity Monitor"])
    }

    @objc private func menuOpenSettings() {
        runSimple("/usr/bin/open", args: ["-a", "System Settings"])
    }

    @objc private func menuOpenDateTime() {
        openSystemSettingsPane("com.apple.Date-Time-Settings.extension")
    }

    @objc private func menuPinApp(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        if !config.pinned_apps.contains(where: { normKey($0) == normKey(name) }) {
            config.pinned_apps.append(name)
            config.recent_apps.removeAll { normKey($0) == normKey(name) }
            saveConfig()
            rebuildDock()
        }
    }

    @objc private func menuUnpinApp(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        config.pinned_apps.removeAll { normKey($0) == normKey(name) }
        saveConfig()
        rebuildDock()
    }

    @objc private func menuRemoveRecent(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        config.recent_apps.removeAll { normKey($0) == normKey(name) }
        saveConfig()
        rebuildDock()
    }

    @objc private func menuFocusApp(_ sender: NSMenuItem) {
        guard let view = sender.representedObject as? DockItemView else { return }
        itemClicked(view)
    }

    @objc private func menuHideApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? NSRunningApplication else { return }
        app.hide()
    }

    @objc private func menuRevealInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func menuQuitApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? NSRunningApplication else { return }
        app.terminate()
    }

    @objc private func menuEditConfig() {
        NSWorkspace.shared.open(configURL)
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = MatrixDockController()
app.delegate = controller
app.run()
