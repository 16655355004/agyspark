import AppKit
import QuartzCore

/// Cinematic 120Hz GPU-composited diagonal split transition for Day/Night theme switching:
/// 1. A luminous comet-tipped beam traces gracefully from Bottom-Left -> Top-Right (0.38s).
/// 2. At the center diagonal, a delicate Sun / Moon emblem + subtle stardust particles bloom
///    as two feathered glowing curtains glide smoothly outward toward Top-Left & Bottom-Right (0.82s),
///    unveiling the live new theme underneath with zero flicker.
@MainActor
enum ThemeSplitTransitionAnimator {
    private static weak var activeOverlay: ThemeSplitOverlayNSView?

    static func performTransition(
        targetIsDark: Bool,
        applyThemeChange: @escaping @MainActor () -> Void
    ) {
        if let existing = activeOverlay {
            existing.removeFromSuperview()
            activeOverlay = nil
        }

        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }),
              let contentView = window.contentView,
              contentView.bounds.width > 40,
              contentView.bounds.height > 40,
              let snapshot = captureSnapshot(of: contentView) else {
            applyThemeChange()
            return
        }

        let overlay = ThemeSplitOverlayNSView(
            frame: contentView.bounds,
            oldSnapshot: snapshot,
            scale: window.backingScaleFactor,
            targetIsDark: targetIsDark
        )
        overlay.autoresizingMask = [.width, .height]
        contentView.addSubview(overlay, positioned: .above, relativeTo: nil)
        activeOverlay = overlay

        // Switch real underlying window while 100% hidden behind the old-theme snapshot halves
        applyThemeChange()

        overlay.startAnimation {
            if activeOverlay === overlay {
                activeOverlay = nil
            }
            overlay.removeFromSuperview()
        }
    }

    private static func captureSnapshot(of view: NSView) -> CGImage? {
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            return nil
        }
        view.cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }
}

private final class ThemeSplitOverlayNSView: NSView {
    private let oldSnapshot: CGImage
    private let backingScale: CGFloat
    private let targetIsDark: Bool

    init(frame: NSRect, oldSnapshot: CGImage, scale: CGFloat, targetIsDark: Bool) {
        self.oldSnapshot = oldSnapshot
        self.backingScale = scale
        self.targetIsDark = targetIsDark
        super.init(frame: frame)
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func startAnimation(completion: @escaping @MainActor () -> Void) {
        guard let rootLayer = self.layer else {
            completion()
            return
        }
        rootLayer.masksToBounds = true
        rootLayer.sublayers?.forEach { $0.removeFromSuperlayer() }

        let w = bounds.width
        let h = bounds.height
        let center = CGPoint(x: w * 0.5, y: h * 0.5)
        let diagLength = hypot(w, h)
        let angle = atan2(h, w)
        let maxPerpDist = (w * h) / diagLength
        let nx = -h / diagLength   // Unit normal -> Top-Left (-x, +y)
        let ny =  w / diagLength

        let maskW = diagLength + 140
        let maskH = maxPerpDist + 140
        let travelDist = maxPerpDist + 36

        // Warm golden sunrise palette (Day) vs cool starlight twilight palette (Night)
        let beamCoreColor: CGColor = targetIsDark
            ? NSColor(red: 0.80, green: 0.90, blue: 1.00, alpha: 0.96).cgColor
            : NSColor(red: 1.00, green: 0.96, blue: 0.82, alpha: 0.98).cgColor
        let beamGlowColor: CGColor = targetIsDark
            ? NSColor(red: 0.42, green: 0.66, blue: 1.00, alpha: 0.92).cgColor
            : NSColor(red: 1.00, green: 0.74, blue: 0.26, alpha: 0.92).cgColor
        let shimmerWashColor: CGColor = targetIsDark
            ? NSColor(red: 0.42, green: 0.66, blue: 1.00, alpha: 0.22).cgColor
            : NSColor(red: 1.00, green: 0.78, blue: 0.34, alpha: 0.24).cgColor
        let clearColor = NSColor.clear.cgColor

        // 1. Upper-Left Old-Theme Snapshot Half
        let upperSnapshot = CALayer()
        upperSnapshot.frame = bounds
        upperSnapshot.contents = oldSnapshot
        upperSnapshot.contentsScale = backingScale
        upperSnapshot.contentsGravity = .resize

        let upperMask = CALayer()
        upperMask.backgroundColor = NSColor.black.cgColor
        upperMask.bounds = CGRect(x: 0, y: 0, width: maskW, height: maskH)
        upperMask.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        let upperStartPos = CGPoint(x: center.x - nx * 0.5, y: center.y - ny * 0.5)
        upperMask.position = upperStartPos
        upperMask.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        upperSnapshot.mask = upperMask
        rootLayer.addSublayer(upperSnapshot)

        // 2. Lower-Right Old-Theme Snapshot Half
        let lowerSnapshot = CALayer()
        lowerSnapshot.frame = bounds
        lowerSnapshot.contents = oldSnapshot
        lowerSnapshot.contentsScale = backingScale
        lowerSnapshot.contentsGravity = .resize

        let lowerMask = CALayer()
        lowerMask.backgroundColor = NSColor.black.cgColor
        lowerMask.bounds = CGRect(x: 0, y: 0, width: maskW, height: maskH)
        lowerMask.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        let lowerStartPos = CGPoint(x: center.x + nx * 0.5, y: center.y + ny * 0.5)
        lowerMask.position = lowerStartPos
        lowerMask.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        lowerSnapshot.mask = lowerMask
        rootLayer.addSublayer(lowerSnapshot)

        // 3. Phase 1 Diagonal Beam (Bottom-Left -> Top-Right) + Comet Spark Head
        let diagPath = CGMutablePath()
        diagPath.move(to: CGPoint(x: 0, y: 0))
        diagPath.addLine(to: CGPoint(x: w, y: h))

        let beamLayer = CAShapeLayer()
        beamLayer.frame = bounds
        beamLayer.path = diagPath
        beamLayer.strokeColor = beamCoreColor
        beamLayer.fillColor = nil
        beamLayer.lineWidth = 2.0
        beamLayer.lineCap = .round
        beamLayer.shadowColor = beamGlowColor
        beamLayer.shadowRadius = 11
        beamLayer.shadowOpacity = 0.95
        beamLayer.shadowOffset = .zero
        beamLayer.strokeStart = 0
        beamLayer.strokeEnd = 0
        rootLayer.addSublayer(beamLayer)

        let cometHead = CALayer()
        cometHead.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        cometHead.cornerRadius = 6
        cometHead.backgroundColor = beamCoreColor
        cometHead.shadowColor = beamGlowColor
        cometHead.shadowRadius = 14
        cometHead.shadowOpacity = 1.0
        cometHead.shadowOffset = .zero
        cometHead.position = CGPoint(x: 0, y: 0)
        cometHead.opacity = 0
        rootLayer.addSublayer(cometHead)

        // 4. Twin Luminous Expanding Fronts (pixel-locked to each curtain's diagonal edge + soft 26pt light wash)
        func makeExpandingFront(washAboveLine: Bool) -> CALayer {
            let container = CALayer()
            container.bounds = CGRect(x: 0, y: 0, width: diagLength + 80, height: 26)
            container.anchorPoint = CGPoint(x: 0.5, y: washAboveLine ? 0.0 : 1.0)
            container.position = center
            container.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
            container.opacity = 0

            let wash = CAGradientLayer()
            wash.frame = container.bounds
            wash.colors = washAboveLine
                ? [clearColor, shimmerWashColor, beamCoreColor]
                : [beamCoreColor, shimmerWashColor, clearColor]
            wash.locations = washAboveLine ? [0.0, 0.72, 1.0] : [0.0, 0.28, 1.0]
            wash.startPoint = CGPoint(x: 0.5, y: 1.0)
            wash.endPoint = CGPoint(x: 0.5, y: 0.0)
            container.addSublayer(wash)

            let core = CALayer()
            core.frame = CGRect(x: 0, y: washAboveLine ? 0 : 24.2, width: container.bounds.width, height: 1.8)
            core.backgroundColor = beamCoreColor
            core.shadowColor = beamGlowColor
            core.shadowRadius = 9
            core.shadowOpacity = 0.9
            core.shadowOffset = .zero
            container.addSublayer(core)

            return container
        }

        let upperFront = makeExpandingFront(washAboveLine: true)
        let lowerFront = makeExpandingFront(washAboveLine: false)
        rootLayer.addSublayer(upperFront)
        rootLayer.addSublayer(lowerFront)

        // 5. Little Micro-Animation: Center Sun (Day) / Moon (Night) Bloom Emblem
        let emblemLayer = makeCenterEmblemLayer(center: center, glowColor: beamGlowColor)
        if let emblemLayer {
            rootLayer.addSublayer(emblemLayer)
        }

        // 6. Little Micro-Animation: Soft Drifting Stardust Particles along the Opening Diagonal
        var sparkParticles: [(layer: CALayer, start: CGPoint, end: CGPoint, delay: CFTimeInterval)] = []
        let sparkFractions: [CGFloat] = [0.16, 0.28, 0.39, 0.50, 0.61, 0.72, 0.84]
        for (idx, frac) in sparkFractions.enumerated() {
            let side: CGFloat = (idx % 2 == 0) ? 1.0 : -1.0
            let originPt = CGPoint(x: w * frac, y: h * frac)
            let driftDist: CGFloat = 55 + CGFloat((idx * 23) % 65)
            let endPt = CGPoint(x: originPt.x + nx * side * driftDist, y: originPt.y + ny * side * driftDist)

            let dot = CALayer()
            let dotSize: CGFloat = (idx % 3 == 0) ? 5.5 : 3.8
            dot.bounds = CGRect(x: 0, y: 0, width: dotSize, height: dotSize)
            dot.cornerRadius = dotSize * 0.5
            dot.backgroundColor = beamCoreColor
            dot.shadowColor = beamGlowColor
            dot.shadowRadius = 6
            dot.shadowOpacity = 0.95
            dot.shadowOffset = .zero
            dot.position = originPt
            dot.opacity = 0
            rootLayer.addSublayer(dot)
            sparkParticles.append((dot, originPt, endPt, CFTimeInterval(idx) * 0.025))
        }

        // --- Silky Pacing & Easing Curves ---
        let now = CACurrentMediaTime()
        let phase1Duration: CFTimeInterval = 0.38
        let phase2StartOffset: CFTimeInterval = 0.34 // Smooth 40ms overlap so momentum stays liquid!
        let phase2Duration: CFTimeInterval = 0.82
        let beamEase = CAMediaTimingFunction(controlPoints: 0.25, 0.10, 0.25, 1.0)
        let curtainEase = CAMediaTimingFunction(controlPoints: 0.20, 1.00, 0.32, 1.0)

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            Task { @MainActor in
                completion()
            }
        }

        // Phase 1: Beam draws BL -> TR + Comet head rides the leading edge
        let drawAnim = CABasicAnimation(keyPath: "strokeEnd")
        drawAnim.fromValue = 0.0
        drawAnim.toValue = 1.0
        drawAnim.duration = phase1Duration
        drawAnim.timingFunction = beamEase
        drawAnim.fillMode = .forwards
        drawAnim.isRemovedOnCompletion = false
        beamLayer.add(drawAnim, forKey: "drawDiagonal")

        let beamFade = CABasicAnimation(keyPath: "opacity")
        beamFade.fromValue = 1.0
        beamFade.toValue = 0.0
        beamFade.beginTime = now + phase2StartOffset
        beamFade.duration = 0.14
        beamFade.fillMode = .forwards
        beamFade.isRemovedOnCompletion = false
        beamLayer.add(beamFade, forKey: "fadeBeam")

        let cometMove = CABasicAnimation(keyPath: "position")
        cometMove.fromValue = NSValue(point: CGPoint(x: 0, y: 0))
        cometMove.toValue = NSValue(point: CGPoint(x: w, y: h))
        cometMove.duration = phase1Duration
        cometMove.timingFunction = beamEase
        cometMove.fillMode = .forwards
        cometMove.isRemovedOnCompletion = false
        cometHead.add(cometMove, forKey: "cometMove")

        let cometOpacity = CAKeyframeAnimation(keyPath: "opacity")
        cometOpacity.values = [0.0, 1.0, 1.0, 0.0]
        cometOpacity.keyTimes = [0.0, 0.10, 0.85, 1.0]
        cometOpacity.duration = phase1Duration + 0.06
        cometOpacity.fillMode = .forwards
        cometOpacity.isRemovedOnCompletion = false
        cometHead.add(cometOpacity, forKey: "cometOpacity")

        // Phase 2: Dual curtains expand smoothly from center diagonal -> Top-Left & Bottom-Right
        let upperEndPos = CGPoint(x: center.x + nx * travelDist, y: center.y + ny * travelDist)
        let lowerEndPos = CGPoint(x: center.x - nx * travelDist, y: center.y - ny * travelDist)

        let upperMaskAnim = CABasicAnimation(keyPath: "position")
        upperMaskAnim.fromValue = NSValue(point: upperStartPos)
        upperMaskAnim.toValue = NSValue(point: upperEndPos)
        upperMaskAnim.beginTime = now + phase2StartOffset
        upperMaskAnim.duration = phase2Duration
        upperMaskAnim.timingFunction = curtainEase
        upperMaskAnim.fillMode = .forwards
        upperMaskAnim.isRemovedOnCompletion = false
        upperMask.add(upperMaskAnim, forKey: "expandUpperLeft")

        let lowerMaskAnim = CABasicAnimation(keyPath: "position")
        lowerMaskAnim.fromValue = NSValue(point: lowerStartPos)
        lowerMaskAnim.toValue = NSValue(point: lowerEndPos)
        lowerMaskAnim.beginTime = now + phase2StartOffset
        lowerMaskAnim.duration = phase2Duration
        lowerMaskAnim.timingFunction = curtainEase
        lowerMaskAnim.fillMode = .forwards
        lowerMaskAnim.isRemovedOnCompletion = false
        lowerMask.add(lowerMaskAnim, forKey: "expandLowerRight")

        // Twin glowing feathered fronts glide locked to the expanding split
        let upperFrontMove = CABasicAnimation(keyPath: "position")
        upperFrontMove.fromValue = NSValue(point: center)
        upperFrontMove.toValue = NSValue(point: upperEndPos)
        upperFrontMove.beginTime = now + phase2StartOffset
        upperFrontMove.duration = phase2Duration
        upperFrontMove.timingFunction = curtainEase
        upperFrontMove.fillMode = .forwards
        upperFrontMove.isRemovedOnCompletion = false
        upperFront.add(upperFrontMove, forKey: "moveUpperFront")

        let lowerFrontMove = CABasicAnimation(keyPath: "position")
        lowerFrontMove.fromValue = NSValue(point: center)
        lowerFrontMove.toValue = NSValue(point: lowerEndPos)
        lowerFrontMove.beginTime = now + phase2StartOffset
        lowerFrontMove.duration = phase2Duration
        lowerFrontMove.timingFunction = curtainEase
        lowerFrontMove.fillMode = .forwards
        lowerFrontMove.isRemovedOnCompletion = false
        lowerFront.add(lowerFrontMove, forKey: "moveLowerFront")

        let frontOpacity = CAKeyframeAnimation(keyPath: "opacity")
        frontOpacity.values = [0.0, 0.95, 0.78, 0.0]
        frontOpacity.keyTimes = [0.0, 0.08, 0.65, 1.0]
        frontOpacity.beginTime = now + phase2StartOffset
        frontOpacity.duration = phase2Duration
        frontOpacity.fillMode = .forwards
        frontOpacity.isRemovedOnCompletion = false
        upperFront.add(frontOpacity, forKey: "upperFrontFade")
        lowerFront.add(frontOpacity, forKey: "lowerFrontFade")

        // Center Sun/Moon Emblem Bloom Animation
        if let emblemLayer {
            let scaleAnim = CAKeyframeAnimation(keyPath: "transform.scale")
            scaleAnim.values = [0.45, 1.08, 1.24]
            scaleAnim.keyTimes = [0.0, 0.45, 1.0]
            scaleAnim.beginTime = now + phase2StartOffset
            scaleAnim.duration = 0.62
            scaleAnim.timingFunction = curtainEase
            scaleAnim.fillMode = .forwards
            scaleAnim.isRemovedOnCompletion = false
            emblemLayer.add(scaleAnim, forKey: "emblemScale")

            let rotAnim = CABasicAnimation(keyPath: "transform.rotation.z")
            rotAnim.fromValue = targetIsDark ? -0.32 : -0.45
            rotAnim.toValue = 0.08
            rotAnim.beginTime = now + phase2StartOffset
            rotAnim.duration = 0.62
            rotAnim.timingFunction = curtainEase
            rotAnim.fillMode = .forwards
            rotAnim.isRemovedOnCompletion = false
            emblemLayer.add(rotAnim, forKey: "emblemRotate")

            let emOpacity = CAKeyframeAnimation(keyPath: "opacity")
            emOpacity.values = [0.0, 0.92, 0.82, 0.0]
            emOpacity.keyTimes = [0.0, 0.18, 0.62, 1.0]
            emOpacity.beginTime = now + phase2StartOffset
            emOpacity.duration = 0.64
            emOpacity.fillMode = .forwards
            emOpacity.isRemovedOnCompletion = false
            emblemLayer.add(emOpacity, forKey: "emblemOpacity")
        }

        // Stardust Particles drifting outward softly
        for (idx, p) in sparkParticles.enumerated() {
            let pMove = CABasicAnimation(keyPath: "position")
            pMove.fromValue = NSValue(point: p.start)
            pMove.toValue = NSValue(point: p.end)
            pMove.beginTime = now + phase2StartOffset + p.delay
            pMove.duration = 0.62
            pMove.timingFunction = curtainEase
            pMove.fillMode = .forwards
            pMove.isRemovedOnCompletion = false
            p.layer.add(pMove, forKey: "sparkMove\(idx)")

            let pOp = CAKeyframeAnimation(keyPath: "opacity")
            pOp.values = [0.0, 0.95, 0.0]
            pOp.keyTimes = [0.0, 0.25, 1.0]
            pOp.beginTime = now + phase2StartOffset + p.delay
            pOp.duration = 0.60
            pOp.fillMode = .forwards
            pOp.isRemovedOnCompletion = false
            p.layer.add(pOp, forKey: "sparkOp\(idx)")
        }

        CATransaction.commit()
    }

    private func makeCenterEmblemLayer(center: CGPoint, glowColor: CGColor) -> CALayer? {
        let symbolName = targetIsDark ? "moon.stars.fill" : "sun.max.fill"
        let cfg = NSImage.SymbolConfiguration(pointSize: 34, weight: .medium)
        guard let baseImg = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg) else {
            return nil
        }

        let tintColor: NSColor = targetIsDark
            ? NSColor(red: 0.78, green: 0.88, blue: 1.0, alpha: 1.0)
            : NSColor(red: 1.0, green: 0.72, blue: 0.20, alpha: 1.0)

        let canvasSize = NSSize(width: 68, height: 68)
        let rendered = NSImage(size: canvasSize, flipped: false) { rect in
            let imgSize = baseImg.size
            let drawRect = NSRect(
                x: (rect.width - imgSize.width) * 0.5,
                y: (rect.height - imgSize.height) * 0.5,
                width: imgSize.width,
                height: imgSize.height
            )
            baseImg.draw(in: drawRect)
            tintColor.set()
            drawRect.fill(using: .sourceAtop)
            return true
        }

        let hints: [NSImageRep.HintKey: Any] = [
            .ctm: AffineTransform(scale: backingScale)
        ]
        guard let cgImg = rendered.cgImage(forProposedRect: nil, context: nil, hints: hints) else {
            return nil
        }

        let badge = CALayer()
        badge.bounds = CGRect(x: 0, y: 0, width: 68, height: 68)
        badge.cornerRadius = 34
        badge.position = center
        badge.backgroundColor = (targetIsDark
            ? NSColor(red: 0.10, green: 0.13, blue: 0.22, alpha: 0.78)
            : NSColor(red: 1.0, green: 0.98, blue: 0.92, alpha: 0.85)).cgColor
        badge.borderColor = glowColor
        badge.borderWidth = 1.2
        badge.shadowColor = glowColor
        badge.shadowRadius = 18
        badge.shadowOpacity = 0.85
        badge.shadowOffset = .zero
        badge.opacity = 0

        let iconLayer = CALayer()
        iconLayer.frame = badge.bounds
        iconLayer.contents = cgImg
        iconLayer.contentsScale = backingScale
        iconLayer.contentsGravity = .center
        badge.addSublayer(iconLayer)

        return badge
    }
}
