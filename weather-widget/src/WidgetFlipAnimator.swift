import AppKit
import QuartzCore

final class WidgetFlipAnimator {
    static let notificationName = NSNotification.Name("com.antigravity.widgets.setFlipped")
    static let calmModeNotificationName = NSNotification.Name("com.antigravity.widgets.setCalmMode")
    private static let calmModeFilePath = "\(NSHomeDirectory())/.config/agy-assistant/calm_mode"

    static func readPersistedCalmMode() -> Bool {
        let raw = (try? String(contentsOfFile: calmModeFilePath, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "0"
        return raw == "1" || raw == "true"
    }

    static func writePersistedCalmMode(_ enabled: Bool) {
        let dir = "\(NSHomeDirectory())/.config/agy-assistant"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? (enabled ? "1\n" : "0\n").write(toFile: calmModeFilePath, atomically: true, encoding: .utf8)
    }

    private var generation: Int = 0
    private var completionWork: DispatchWorkItem?
    private(set) var isFlippedHidden: Bool = false

    /// Parse notification payload "<true|false>|<CACurrentMediaTime base>"
    static func parsePayload(_ object: Any?) -> (hide: Bool, baseTime: CFTimeInterval) {
        let raw = (object as? String) ?? "false"
        let parts = raw.split(separator: "|", maxSplits: 1)
        let hide = (parts.first == "true")
        let parsedTime = parts.count > 1 ? Double(parts[1]) : nil
        let now = CACurrentMediaTime()
        // Clamp to a sane future window in case of clock anomaly
        let baseTime: CFTimeInterval
        if let t = parsedTime, t >= now - 0.25, t <= now + 0.5 {
            baseTime = t
        } else {
            baseTime = now + 0.04
        }
        return (hide, baseTime)
    }

    static func makePayload(hide: Bool, leadTime: CFTimeInterval = 0.06) -> String {
        let baseTime = CACurrentMediaTime() + leadTime
        return "\(hide ? "true" : "false")|\(String(format: "%.6f", baseTime))"
    }

    /// Call once after contentViewController is attached so WindowServer never reallocates
    /// the window's backing IOSurface mid-animation.
    func prepare(window: NSWindow) {
        window.isOpaque = false
        window.backgroundColor = .clear
        if let contentView = window.contentView {
            contentView.wantsLayer = true
            contentView.layer?.backgroundColor = NSColor.clear.cgColor
            contentView.layer?.borderWidth = 0
        }
    }

    func animate(
        window: NSWindow,
        hide: Bool,
        baseTime: CFTimeInterval,
        delay: TimeInterval,
        duration: TimeInterval = 0.36,
        restAlpha: CGFloat = 1.0,
        onStateWillChange: ((Bool) -> Void)? = nil,
        onCompleted: ((Bool) -> Void)? = nil
    ) {
        generation += 1
        let gen = generation
        completionWork?.cancel()
        completionWork = nil
        isFlippedHidden = hide
        onStateWillChange?(hide)

        guard let contentView = window.contentView else {
            window.alphaValue = hide ? 0 : restAlpha
            window.ignoresMouseEvents = hide
            onCompleted?(hide)
            return
        }
        contentView.wantsLayer = true
        guard let rootLayer = contentView.layer else {
            window.alphaValue = hide ? 0 : restAlpha
            window.ignoresMouseEvents = hide
            onCompleted?(hide)
            return
        }

        // Ensure transparent surface (already set by prepare(), idempotent)
        if window.isOpaque { window.isOpaque = false }
        window.backgroundColor = .clear
        rootLayer.backgroundColor = NSColor.clear.cgColor
        rootLayer.borderWidth = 0

        let w = contentView.bounds.width
        let h = contentView.bounds.height
        let pivotX = (0.5 - rootLayer.anchorPoint.x) * w
        let pivotY = (0.5 - rootLayer.anchorPoint.y) * h

        let steps = 48
        var transforms: [NSValue] = []
        var opacities: [NSNumber] = []
        var keyTimes: [NSNumber] = []
        transforms.reserveCapacity(steps + 1)
        opacities.reserveCapacity(steps + 1)
        keyTimes.reserveCapacity(steps + 1)

        for i in 0...steps {
            let t = Double(i) / Double(steps)
            keyTimes.append(NSNumber(value: t))
            if hide {
                // Smooth cubic ease-in-out flip away: 0 -> +88 deg
                let eased = t < 0.5 ? (2.0 * t * t) : (1.0 - pow(-2.0 * t + 2.0, 2.0) / 2.0)
                let angle = CGFloat(eased * (.pi * 0.49))
                let scale = CGFloat(1.0 - 0.055 * eased)
                transforms.append(NSValue(caTransform3D: Self.centeredYFlip(angle: angle, pivotX: pivotX, pivotY: pivotY, scale: scale)))
                let alpha = t < 0.65 ? 1.0 : max(0.0, 1.0 - (t - 0.65) / 0.35)
                opacities.append(NSNumber(value: alpha))
            } else {
                // Smooth cubic ease-out flip back in: -88 deg -> 0
                let eased = 1.0 - pow(1.0 - t, 3.0)
                let angle = CGFloat((1.0 - eased) * (-.pi * 0.49))
                let scale = CGFloat(0.945 + 0.055 * eased)
                transforms.append(NSValue(caTransform3D: Self.centeredYFlip(angle: angle, pivotX: pivotX, pivotY: pivotY, scale: scale)))
                let alpha = t < 0.22 ? (t / 0.22) : 1.0
                opacities.append(NSNumber(value: alpha))
            }
        }

        let now = CACurrentMediaTime()
        let startTime = max(now, baseTime) + delay

        // Make window visible and layer unhidden immediately on reveal, but held at start frame via fillMode = .both
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootLayer.removeAnimation(forKey: "widgetFlipTransform")
        rootLayer.removeAnimation(forKey: "widgetFlipOpacity")

        if !hide {
            rootLayer.isHidden = false
            rootLayer.sublayerTransform = transforms[0].caTransform3DValue
            rootLayer.opacity = 0.0
            window.ignoresMouseEvents = false
            window.alphaValue = restAlpha
            if !window.isVisible {
                window.orderFrontRegardless()
            }
        } else {
            window.ignoresMouseEvents = true
            rootLayer.isHidden = false
            rootLayer.sublayerTransform = CATransform3DIdentity
            rootLayer.opacity = 1.0
        }

        let tAnim = CAKeyframeAnimation(keyPath: "sublayerTransform")
        tAnim.values = transforms
        tAnim.keyTimes = keyTimes
        tAnim.calculationMode = .linear
        tAnim.beginTime = startTime
        tAnim.duration = duration
        tAnim.fillMode = .both
        tAnim.isRemovedOnCompletion = false

        let oAnim = CAKeyframeAnimation(keyPath: "opacity")
        oAnim.values = opacities
        oAnim.keyTimes = keyTimes
        oAnim.calculationMode = .linear
        oAnim.beginTime = startTime
        oAnim.duration = duration
        oAnim.fillMode = .both
        oAnim.isRemovedOnCompletion = false

        rootLayer.add(tAnim, forKey: "widgetFlipTransform")
        rootLayer.add(oAnim, forKey: "widgetFlipOpacity")
        CATransaction.commit()

        let waitUntilDone = max(0.01, (startTime + duration) - CACurrentMediaTime()) + 0.025
        let doneWork = DispatchWorkItem { [weak self, weak window, weak rootLayer] in
            guard let self = self, self.generation == gen else { return }
            self.completionWork = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rootLayer?.removeAnimation(forKey: "widgetFlipTransform")
            rootLayer?.removeAnimation(forKey: "widgetFlipOpacity")
            rootLayer?.sublayerTransform = CATransform3DIdentity
            if hide {
                rootLayer?.opacity = 0.0
                rootLayer?.isHidden = true
                window?.alphaValue = 0.0
                window?.ignoresMouseEvents = true
                window?.orderOut(nil)
            } else {
                rootLayer?.opacity = 1.0
                rootLayer?.isHidden = false
                window?.alphaValue = restAlpha
                window?.ignoresMouseEvents = false
            }
            CATransaction.commit()
            onCompleted?(hide)
        }
        completionWork = doneWork
        DispatchQueue.main.asyncAfter(deadline: .now() + waitUntilDone, execute: doneWork)
    }

    private static func centeredYFlip(angle: CGFloat, pivotX: CGFloat, pivotY: CGFloat, scale: CGFloat) -> CATransform3D {
        let toOrigin = CATransform3DMakeTranslation(-pivotX, -pivotY, 0)
        let rot = CATransform3DMakeRotation(angle, 0, 1, 0)
        let scl = CATransform3DMakeScale(scale, scale, 1.0)
        var persp = CATransform3DIdentity
        persp.m34 = -1.0 / 1200.0
        let back = CATransform3DMakeTranslation(pivotX, pivotY, 0)
        return CATransform3DConcat(
            CATransform3DConcat(
                CATransform3DConcat(
                    CATransform3DConcat(toOrigin, rot),
                    scl
                ),
                persp
            ),
            back
        )
    }
}
