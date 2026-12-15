import AppKit
import QuartzCore

/// Ultra-silky ~0.72s 120Hz GPU-composited diagonal split transition for Day/Night switching:
/// - 40ms static cover gate lets SwiftUI/AppKit finish theme relayout off-screen (zero frame drops).
/// - Phase 1 (0.24s): Crisp monochrome light beam glides Bottom-Left -> Top-Right with a tiny comet spark.
/// - Phase 2 (0.52s): Dual masked curtains glide symmetrically outward toward Top-Left & Bottom-Right
///   (`cubic-bezier(0.65, 0, 0.35, 1)`), accented only by a subtle colorless feathered light edge
///   and delicate twinkling micro-stardust particles (no center circle/logo, no color tint).
@MainActor
enum ThemeSplitTransitionAnimator {
    private static weak var activeOverlay: ThemeSplitOverlayNSView?
    private static var transitionToken: UInt64 = 0

    static func performTransition(
        targetIsDark: Bool,
        applyThemeChange: @escaping @MainActor () -> Void
    ) {
        transitionToken &+= 1
        let currentToken = transitionToken

        if let existing = activeOverlay {
            existing.removeFromSuperview()
            activeOverlay = nil
        }

        let mainWin = NSApp.windows.first(where: {
            $0.isVisible && $0.canBecomeKey && !($0 is NSPanel) && $0.frame.width > 300
        }) ?? NSApp.keyWindow

        guard let window = mainWin,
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

        // Apply underlying theme while 100% hidden behind the frozen old-theme snapshot
        applyThemeChange()
        contentView.layoutSubtreeIfNeeded()

        // 40ms settle gate so SwiftUI finishes redrawing before Core Animation runs at locked 120Hz
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            guard transitionToken == currentToken, activeOverlay === overlay, overlay.window != nil else {
                overlay.removeFromSuperview()
                return
            }
            overlay.startAnimation {
                if activeOverlay === overlay {
                    activeOverlay = nil
                }
                overlay.removeFromSuperview()
            }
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
        let backing = CALayer()
        backing.frame = NSRect(origin: .zero, size: frame.size)
        self.layer = backing
        self.wantsLayer = true
        self.layerContentsRedrawPolicy = .never
        installStaticCover()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    private func installStaticCover() {
        guard let rootLayer = self.layer else { return }
        rootLayer.masksToBounds = true
        let cover = CALayer()
        cover.frame = bounds
        cover.contents = oldSnapshot
        cover.contentsScale = backingScale
        cover.contentsGravity = .resize
        rootLayer.addSublayer(cover)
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

        let maskW = diagLength + 160
        let maskH = maxPerpDist + 160
        let travelDist = maxPerpDist + 36

        // Pure neutral monochrome light (zero color cast — sleek white/silver shimmer)
        let coreColor: CGColor = targetIsDark
            ? NSColor(white: 1.0, alpha: 0.78).cgColor
            : NSColor(white: 1.0, alpha: 0.86).cgColor
        let softGlowColor: CGColor = targetIsDark
            ? NSColor(white: 1.0, alpha: 0.30).cgColor
            : NSColor(white: 0.88, alpha: 0.36).cgColor
        let washMidColor: CGColor = targetIsDark
            ? NSColor(white: 1.0, alpha: 0.08).cgColor
            : NSColor(white: 1.0, alpha: 0.14).cgColor
        let washEdgeColor: CGColor = targetIsDark
            ? NSColor(white: 1.0, alpha: 0.22).cgColor
            : NSColor(white: 1.0, alpha: 0.30).cgColor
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

        // 3. Phase 1: Crisp Colorless Diagonal Light Beam (Bottom-Left -> Top-Right)
        let diagPath = CGMutablePath()
        diagPath.move(to: CGPoint(x: 0, y: 0))
        diagPath.addLine(to: CGPoint(x: w, y: h))

        let beamLayer = CAShapeLayer()
        beamLayer.frame = bounds
        beamLayer.path = diagPath
        beamLayer.strokeColor = coreColor
        beamLayer.fillColor = nil
        beamLayer.lineWidth = 1.2
        beamLayer.lineCap = .round
        beamLayer.shadowColor = softGlowColor
        beamLayer.shadowRadius = 7
        beamLayer.shadowOpacity = 0.85
        beamLayer.shadowOffset = .zero
        beamLayer.strokeStart = 0
        beamLayer.strokeEnd = 0
        rootLayer.addSublayer(beamLayer)

        // Subtle neutral spark riding the beam tip
        let cometHalo = CAGradientLayer()
        cometHalo.type = .radial
        cometHalo.bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        cometHalo.cornerRadius = 14
        cometHalo.colors = [coreColor, softGlowColor, clearColor]
        cometHalo.locations = [0.0, 0.28, 0.72]
        cometHalo.startPoint = CGPoint(x: 0.5, y: 0.5)
        cometHalo.endPoint = CGPoint(x: 1.0, y: 1.0)
        cometHalo.position = CGPoint(x: 0, y: 0)
        cometHalo.opacity = 0
        rootLayer.addSublayer(cometHalo)

        // 4. Twin Subtle Feathered Monochrome Fronts (pixel-locked to each curtain edge)
        func makeExpandingFront(washAboveLine: Bool) -> CALayer {
            let container = CALayer()
            container.bounds = CGRect(x: 0, y: 0, width: diagLength + 100, height: 22)
            container.anchorPoint = CGPoint(x: 0.5, y: washAboveLine ? 0.0 : 1.0)
            container.position = center
            container.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
            container.opacity = 0

            let wash = CAGradientLayer()
            wash.frame = container.bounds
            wash.colors = washAboveLine
                ? [clearColor, washMidColor, washEdgeColor]
                : [washEdgeColor, washMidColor, clearColor]
            wash.locations = washAboveLine ? [0.0, 0.65, 1.0] : [0.0, 0.35, 1.0]
            wash.startPoint = CGPoint(x: 0.5, y: 1.0)
            wash.endPoint = CGPoint(x: 0.5, y: 0.0)
            container.addSublayer(wash)

            let core = CALayer()
            core.frame = CGRect(x: 0, y: washAboveLine ? 0 : 21.0, width: container.bounds.width, height: 1.0)
            core.backgroundColor = coreColor
            core.shadowColor = softGlowColor
            core.shadowRadius = 6
            core.shadowOpacity = 0.75
            core.shadowOffset = .zero
            container.addSublayer(core)

            return container
        }

        let upperFront = makeExpandingFront(washAboveLine: true)
        let lowerFront = makeExpandingFront(washAboveLine: false)
        rootLayer.addSublayer(upperFront)
        rootLayer.addSublayer(lowerFront)

        // 5. Delicate Neutral Micro-Stardust Motes drifting softly along the opening diagonal
        struct SparkSpec {
            let layer: CALayer
            let start: CGPoint
            let end: CGPoint
            let delay: CFTimeInterval
            let duration: CFTimeInterval
        }
        var sparks: [SparkSpec] = []
        let sparkCount = 18
        for idx in 0..<sparkCount {
            let frac = 0.08 + (CGFloat(idx) / CGFloat(sparkCount - 1)) * 0.84
            let side: CGFloat = (idx % 2 == 0) ? 1.0 : -1.0
            let tangentJitter = CGFloat(((idx * 37) % 27) - 13) * 1.3
            let originPt = CGPoint(
                x: w * frac + (w / diagLength) * tangentJitter,
                y: h * frac + (h / diagLength) * tangentJitter
            )
            let driftDist: CGFloat = 28 + CGFloat((idx * 41) % 86)
            let endPt = CGPoint(
                x: originPt.x + nx * side * driftDist,
                y: originPt.y + ny * side * driftDist
            )

            let dot = CALayer()
            let dotSize: CGFloat = (idx % 4 == 0) ? 3.2 : 2.0
            dot.bounds = CGRect(x: 0, y: 0, width: dotSize, height: dotSize)
            dot.cornerRadius = dotSize * 0.5
            dot.backgroundColor = coreColor
            dot.shadowColor = softGlowColor
            dot.shadowRadius = 4.5
            dot.shadowOpacity = 0.9
            dot.shadowOffset = .zero
            dot.position = originPt
            dot.opacity = 0
            rootLayer.addSublayer(dot)

            let delay = CFTimeInterval((idx * 17) % 7) * 0.015
            let dur = 0.38 + CFTimeInterval((idx * 13) % 4) * 0.04
            sparks.append(SparkSpec(layer: dot, start: originPt, end: endPt, delay: delay, duration: dur))
        }

        // --- Snappy & Liquid-Silky Pacing (~0.72s total, matched to ai.mer3y.xyz) ---
        let now = rootLayer.convertTime(CACurrentMediaTime(), from: nil)
        let phase1Duration: CFTimeInterval = 0.24
        let phase2StartOffset: CFTimeInterval = 0.20
        let phase2Duration: CFTimeInterval = 0.52

        let beamEase = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        let silkCurtainEase = CAMediaTimingFunction(controlPoints: 0.65, 0.0, 0.35, 1.0)
        let fxEaseOut = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.30, 1.0)

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            Task { @MainActor in
                completion()
            }
        }

        // Phase 1: Beam Draws BL -> TR + Spark Tip
        let drawAnim = CABasicAnimation(keyPath: "strokeEnd")
        drawAnim.fromValue = 0.0
        drawAnim.toValue = 1.0
        drawAnim.duration = phase1Duration
        drawAnim.timingFunction = beamEase
        drawAnim.fillMode = .forwards
        drawAnim.isRemovedOnCompletion = false
        beamLayer.add(drawAnim, forKey: "drawDiag")

        let fadeAnim = CABasicAnimation(keyPath: "opacity")
        fadeAnim.fromValue = 1.0
        fadeAnim.toValue = 0.0
        fadeAnim.beginTime = now + phase2StartOffset + 0.02
        fadeAnim.duration = 0.10
        fadeAnim.timingFunction = fxEaseOut
        fadeAnim.fillMode = .forwards
        fadeAnim.isRemovedOnCompletion = false
        beamLayer.add(fadeAnim, forKey: "fadeDiag")

        let cometMove = CABasicAnimation(keyPath: "position")
        cometMove.fromValue = NSValue(point: CGPoint(x: 0, y: 0))
        cometMove.toValue = NSValue(point: CGPoint(x: w, y: h))
        cometMove.duration = phase1Duration
        cometMove.timingFunction = beamEase
        cometMove.fillMode = .forwards
        cometMove.isRemovedOnCompletion = false
        cometHalo.add(cometMove, forKey: "cometMove")

        let cometOp = CAKeyframeAnimation(keyPath: "opacity")
        cometOp.values = [0.0, 0.92, 0.85, 0.0]
        cometOp.keyTimes = [0.0, 0.10, 0.86, 1.0]
        cometOp.duration = phase1Duration + 0.04
        cometOp.fillMode = .forwards
        cometOp.isRemovedOnCompletion = false
        cometHalo.add(cometOp, forKey: "cometOp")

        // Phase 2: Dual Curtains Part Symmetrically with Silk S-Curve Easing
        let upperEndPos = CGPoint(x: center.x + nx * travelDist, y: center.y + ny * travelDist)
        let lowerEndPos = CGPoint(x: center.x - nx * travelDist, y: center.y - ny * travelDist)

        let upperMaskAnim = CABasicAnimation(keyPath: "position")
        upperMaskAnim.fromValue = NSValue(point: upperStartPos)
        upperMaskAnim.toValue = NSValue(point: upperEndPos)
        upperMaskAnim.beginTime = now + phase2StartOffset
        upperMaskAnim.duration = phase2Duration
        upperMaskAnim.timingFunction = silkCurtainEase
        upperMaskAnim.fillMode = .forwards
        upperMaskAnim.isRemovedOnCompletion = false
        upperMask.add(upperMaskAnim, forKey: "expandUpperLeft")

        let lowerMaskAnim = CABasicAnimation(keyPath: "position")
        lowerMaskAnim.fromValue = NSValue(point: lowerStartPos)
        lowerMaskAnim.toValue = NSValue(point: lowerEndPos)
        lowerMaskAnim.beginTime = now + phase2StartOffset
        lowerMaskAnim.duration = phase2Duration
        lowerMaskAnim.timingFunction = silkCurtainEase
        lowerMaskAnim.fillMode = .forwards
        lowerMaskAnim.isRemovedOnCompletion = false
        lowerMask.add(lowerMaskAnim, forKey: "expandLowerRight")

        // Twin Colorless Feathered Light-Wash Fronts Locked to Each Edge
        let upperFrontMove = CABasicAnimation(keyPath: "position")
        upperFrontMove.fromValue = NSValue(point: center)
        upperFrontMove.toValue = NSValue(point: upperEndPos)
        upperFrontMove.beginTime = now + phase2StartOffset
        upperFrontMove.duration = phase2Duration
        upperFrontMove.timingFunction = silkCurtainEase
        upperFrontMove.fillMode = .forwards
        upperFrontMove.isRemovedOnCompletion = false
        upperFront.add(upperFrontMove, forKey: "moveUpperFront")

        let lowerFrontMove = CABasicAnimation(keyPath: "position")
        lowerFrontMove.fromValue = NSValue(point: center)
        lowerFrontMove.toValue = NSValue(point: lowerEndPos)
        lowerFrontMove.beginTime = now + phase2StartOffset
        lowerFrontMove.duration = phase2Duration
        lowerFrontMove.timingFunction = silkCurtainEase
        lowerFrontMove.fillMode = .forwards
        lowerFrontMove.isRemovedOnCompletion = false
        lowerFront.add(lowerFrontMove, forKey: "moveLowerFront")

        let frontOpacity = CAKeyframeAnimation(keyPath: "opacity")
        frontOpacity.values = [0.0, 0.85, 0.55, 0.0]
        frontOpacity.keyTimes = [0.0, 0.10, 0.68, 1.0]
        frontOpacity.beginTime = now + phase2StartOffset
        frontOpacity.duration = phase2Duration
        frontOpacity.fillMode = .forwards
        frontOpacity.isRemovedOnCompletion = false
        upperFront.add(frontOpacity, forKey: "upperFrontFade")
        lowerFront.add(frontOpacity, forKey: "lowerFrontFade")

        // Subtle Drifting Monochrome Stardust Motes
        for (idx, spark) in sparks.enumerated() {
            let pMove = CABasicAnimation(keyPath: "position")
            pMove.fromValue = NSValue(point: spark.start)
            pMove.toValue = NSValue(point: spark.end)
            pMove.beginTime = now + phase2StartOffset + spark.delay
            pMove.duration = spark.duration
            pMove.timingFunction = fxEaseOut
            pMove.fillMode = .forwards
            pMove.isRemovedOnCompletion = false
            spark.layer.add(pMove, forKey: "sparkMove\(idx)")

            let pScale = CAKeyframeAnimation(keyPath: "transform.scale")
            pScale.values = [0.4, 1.15, 0.75, 0.15]
            pScale.keyTimes = [0.0, 0.25, 0.68, 1.0]
            pScale.beginTime = now + phase2StartOffset + spark.delay
            pScale.duration = spark.duration
            pScale.fillMode = .forwards
            pScale.isRemovedOnCompletion = false
            spark.layer.add(pScale, forKey: "sparkScale\(idx)")

            let pOp = CAKeyframeAnimation(keyPath: "opacity")
            pOp.values = [0.0, 0.82, 0.42, 0.0]
            pOp.keyTimes = [0.0, 0.22, 0.68, 1.0]
            pOp.beginTime = now + phase2StartOffset + spark.delay
            pOp.duration = spark.duration
            pOp.fillMode = .forwards
            pOp.isRemovedOnCompletion = false
            spark.layer.add(pOp, forKey: "sparkOp\(idx)")
        }

        CATransaction.commit()
    }
}
