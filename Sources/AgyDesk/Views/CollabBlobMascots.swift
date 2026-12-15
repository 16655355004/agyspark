import SwiftUI

// MARK: - Grok-Style Cute Multi-Agent Blob Mascots

enum BlobMood: Equatable {
    case idle
    case speaking
    case working
    case listening
    case celebrating
    case standby
}

/// Handcrafted vector blob characters inspired by Grok's cute multi-agent huddle:
/// - `.claude`: Warm Orange Egg Blob (#FF6B1A)
/// - `.codex`: Vivid Emerald Fluffy Cloud Blob (#05C772)
/// - `.gemini`: Soft Lavender-Purple Orb Blob (#9E78FF)
struct AgentBlobMascotView: View {
    let brand: AIBrand
    let mood: BlobMood
    let gazeX: CGFloat   // -1.0 (left) ... 0 (center) ... +1.0 (right)
    let size: CGFloat
    var roleTag: String? = nil
    var nameLabel: String? = nil
    var modelBadge: String? = nil
    var speechSnippet: String? = nil
    var onTap: (() -> Void)? = nil

    @State private var isBlinking = false
    @State private var isHovered = false

    private var blobColor: Color {
        switch brand {
        case .claude: return Color(red: 1.00, green: 0.43, blue: 0.08)  // Vibrant Orange Egg
        case .codex:  return Color(red: 0.02, green: 0.78, blue: 0.45)  // Vivid Emerald Cloud
        case .gemini: return Color(red: 0.63, green: 0.47, blue: 1.00)  // Soft Purple Orb
        }
    }

    private var highlightColor: Color {
        switch brand {
        case .claude: return Color(red: 1.00, green: 0.62, blue: 0.28)
        case .codex:  return Color(red: 0.24, green: 0.91, blue: 0.60)
        case .gemini: return Color(red: 0.76, green: 0.64, blue: 1.00)
        }
    }

    private var phaseSeed: Double {
        switch brand {
        case .claude: return 0.0
        case .codex:  return 1.7
        case .gemini: return 3.4
        }
    }

    @Environment(\.controlActiveState) private var controlActiveState

    private var isLivelyMood: Bool {
        mood == .speaking || mood == .working || mood == .celebrating
    }

    var body: some View {
        VStack(spacing: 8) {
            // Cute floating speech bubble right above the speaking/working blob (outside TimelineView!)
            ZStack {
                if let snippet = speechSnippet, !snippet.isEmpty {
                    CuteSpeechBubble(text: snippet, tint: blobColor)
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(height: 44, alignment: .bottom)

            // Blob Body + Floor Glow Shadow (only animated silhouette lives inside TimelineView!)
            ZStack {
                Ellipse()
                    .fill(
                        isLivelyMood
                            ? blobColor.opacity(0.28)
                            : Color.black.opacity(0.28)
                    )
                    .frame(
                        width: size * (mood == .standby ? 0.56 : 0.72),
                        height: size * 0.14
                    )
                    .blur(radius: isLivelyMood ? 9 : 4.5)
                    .offset(y: size * 0.48)

                TimelineView(
                    .animation(
                        minimumInterval: isLivelyMood ? (1.0 / 30.0) : (1.0 / 12.0),
                        paused: controlActiveState == .inactive
                    )
                ) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate + phaseSeed
                    let breath = sin(t * 2.1)
                    let activeBounce = abs(sin(t * 5.2))
                    let celebrateHop = abs(sin(t * 6.5))

                    let yOffset: CGFloat = {
                        switch mood {
                        case .speaking:    return -CGFloat(activeBounce) * 9.0
                        case .working:     return -CGFloat(activeBounce) * 6.5
                        case .celebrating: return -CGFloat(celebrateHop) * 13.0
                        case .listening:   return CGFloat(breath) * 2.5
                        case .idle:        return CGFloat(breath) * 3.0
                        case .standby:     return CGFloat(breath) * 2.0
                        }
                    }()

                    let scaleX: CGFloat = {
                        switch mood {
                        case .speaking, .working:
                            return 1.04 + CGFloat(sin(t * 5.2)) * 0.045
                        case .celebrating:
                            return 1.06 + CGFloat(sin(t * 6.5)) * 0.05
                        case .standby:
                            return 0.84
                        default:
                            return 1.0 + CGFloat(breath) * 0.018
                        }
                    }()

                    let scaleY: CGFloat = {
                        switch mood {
                        case .speaking, .working:
                            return 1.04 - CGFloat(sin(t * 5.2)) * 0.045
                        case .celebrating:
                            return 1.06 - CGFloat(sin(t * 6.5)) * 0.05
                        case .standby:
                            return 0.84
                        default:
                            return 1.0 - CGFloat(breath) * 0.018
                        }
                    }()

                    let tiltAngle: Double = {
                        switch mood {
                        case .speaking:    return Double(gazeX) * 6.0 + sin(t * 4.5) * 3.5
                        case .working:     return sin(t * 7.0) * 5.0
                        case .listening:   return Double(gazeX) * 7.0
                        case .celebrating: return sin(t * 6.5) * 8.0
                        default:           return Double(gazeX) * 3.0 + sin(t * 1.4) * 1.5
                        }
                    }()

                    ZStack {
                        if mood == .celebrating || mood == .working {
                            ForEach(0..<3, id: \.self) { idx in
                                let angle = t * (mood == .celebrating ? 2.4 : 3.2) + Double(idx) * 2.1
                                Image(systemName: mood == .celebrating ? "sparkle" : "bolt.fill")
                                    .font(.system(size: size * 0.12, weight: .bold))
                                    .foregroundStyle(mood == .celebrating ? DeskTheme.amber : highlightColor)
                                    .offset(
                                        x: cos(angle) * size * 0.56,
                                        y: sin(angle) * size * 0.36 - size * 0.12
                                    )
                                    .opacity(0.85)
                            }
                        }

                        ZStack {
                            blobSilhouette
                                .fill(
                                    LinearGradient(
                                        colors: [highlightColor, blobColor],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(
                                    color: (mood == .speaking || mood == .working) ? blobColor.opacity(0.35) : Color.clear,
                                    radius: 16,
                                    y: 4
                                )

                            blobEyes(t: t)
                        }
                        .frame(width: bodyWidth, height: bodyHeight)
                        .scaleEffect(x: scaleX, y: scaleY)
                        .rotationEffect(.degrees(tiltAngle))
                        .offset(y: yOffset)
                        .opacity(mood == .standby ? 0.58 : 1.0)
                    }
                }
            }
            .frame(width: size * 1.25, height: size * 1.08)

            // Clean label + role chip + concrete model badge underneath (outside TimelineView!)
            if let nameLabel {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Text(nameLabel)
                            .font(.system(size: 12, weight: mood == .standby ? .medium : .semibold))
                            .foregroundStyle(mood == .standby ? DeskTheme.textTertiary : DeskTheme.textPrimary)
                        if isHovered && onTap != nil {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(blobColor)
                        }
                    }

                    if let roleTag, !roleTag.isEmpty {
                        Text(roleTag)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(mood == .standby ? DeskTheme.textTertiary : blobColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(blobColor.opacity(mood == .standby ? 0.06 : 0.14))
                                    .overlay(
                                        Capsule()
                                            .stroke(blobColor.opacity(mood == .standby ? 0.14 : 0.34), lineWidth: 0.7)
                                    )
                            )
                    }

                    if let modelBadge, !modelBadge.isEmpty {
                        Text(modelBadge)
                            .font(.system(size: 9.3, weight: .medium, design: .monospaced))
                            .foregroundStyle(isHovered ? DeskTheme.textPrimary : DeskTheme.textTertiary)
                            .lineLimit(1)
                            .frame(maxWidth: 118)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(isHovered ? DeskTheme.surfaceHover : Color.clear)
                            )
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onTap?()
        }
        .onHover { isHovered = $0 }
        .task(id: controlActiveState) {
            guard controlActiveState != .inactive else { return }
            let initialDelay = 1.2 + phaseSeed * 0.45
            try? await Task.sleep(for: .seconds(initialDelay))
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.08)) { isBlinking = true }
                try? await Task.sleep(for: .milliseconds(115))
                withAnimation(.easeInOut(duration: 0.10)) { isBlinking = false }
                let waitMs = Int.random(in: 2600...4800)
                try? await Task.sleep(for: .milliseconds(waitMs))
            }
        }
    }

    private var bodyWidth: CGFloat {
        switch brand {
        case .claude: return size * 0.74
        case .codex:  return size * 1.18
        case .gemini: return size * 0.88
        }
    }

    private var bodyHeight: CGFloat {
        switch brand {
        case .claude: return size * 0.92
        case .codex:  return size * 0.94
        case .gemini: return size * 0.88
        }
    }

    private var blobSilhouette: AnyShape {
        switch brand {
        case .claude: return AnyShape(OrangeEggBlobShape())
        case .codex:  return AnyShape(GreenCloudBlobShape())
        case .gemini: return AnyShape(Circle())
        }
    }

    @ViewBuilder
    private func blobEyes(t: Double) -> some View {
        let eyeW = size * 0.095
        let eyeH = size * 0.215
        let eyeGap = size * 0.10
        let lookOffsetX = gazeX * (size * 0.12)
        let lookOffsetY: CGFloat = {
            switch brand {
            case .claude: return size * 0.06
            case .codex:  return -size * 0.06
            case .gemini: return -size * 0.02
            }
        }()
        let eyeTilt: Double = (brand == .codex) ? -14.0 : Double(gazeX) * 4.0

        if mood == .celebrating {
            // Joyful ^ ^ happy smiling eyes!
            HStack(spacing: eyeGap * 0.9) {
                HappyEyeArc()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: max(2.6, size * 0.045), lineCap: .round))
                    .frame(width: eyeW * 1.65, height: eyeH * 0.65)
                HappyEyeArc()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: max(2.6, size * 0.045), lineCap: .round))
                    .frame(width: eyeW * 1.65, height: eyeH * 0.65)
            }
            .offset(x: lookOffsetX * 0.4, y: lookOffsetY)
        } else {
            HStack(spacing: eyeGap) {
                Capsule()
                    .fill(Color.white)
                    .frame(width: eyeW, height: isBlinking ? max(2.5, eyeH * 0.12) : (mood == .standby ? eyeH * 0.68 : eyeH))
                Capsule()
                    .fill(Color.white)
                    .frame(width: eyeW, height: isBlinking ? max(2.5, eyeH * 0.12) : (mood == .standby ? eyeH * 0.68 : eyeH))
            }
            .rotationEffect(.degrees(eyeTilt))
            .offset(x: lookOffsetX, y: lookOffsetY + (mood == .speaking ? CGFloat(sin(t * 5.2)) * -1.5 : 0))
        }
    }
}

// MARK: - Cute Floating Speech Bubble

private struct CuteSpeechBubble: View {
    let text: String
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DeskTheme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .frame(maxWidth: 210)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(DeskTheme.popoverSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(tint.opacity(0.45), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.28), radius: 8, y: 3)
                )

            // Tiny downward pointer dot
            Circle()
                .fill(tint.opacity(0.65))
                .frame(width: 5, height: 5)
                .padding(.top, 2)
        }
    }
}

// MARK: - Custom Organic Vector Shapes (Matching Image 2 Exactly!)

/// Smooth cute egg / teardrop silhouette (left orange blob in Grok huddle).
struct OrangeEggBlobShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.50, y: 0))
        p.addCurve(
            to: CGPoint(x: w, y: h * 0.62),
            control1: CGPoint(x: w * 0.84, y: 0),
            control2: CGPoint(x: w, y: h * 0.28)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h),
            control1: CGPoint(x: w, y: h * 0.88),
            control2: CGPoint(x: w * 0.78, y: h)
        )
        p.addCurve(
            to: CGPoint(x: 0, y: h * 0.62),
            control1: CGPoint(x: w * 0.22, y: h),
            control2: CGPoint(x: 0, y: h * 0.88)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: 0),
            control1: CGPoint(x: 0, y: h * 0.28),
            control2: CGPoint(x: w * 0.16, y: 0)
        )
        p.closeSubpath()
        return p
    }
}

/// Plump fluffy multi-lobe cloud silhouette (center green blob in Grok huddle).
struct GreenCloudBlobShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Merge 6 plump overlapping circles for an authentic organic fluffy cloud!
        let lobes: [(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat)] = [
            (0.32, 0.36, 0.27, 0.30), // top-left puff
            (0.57, 0.28, 0.25, 0.27), // top-center crown
            (0.76, 0.48, 0.24, 0.27), // right cheek puff
            (0.60, 0.70, 0.26, 0.27), // bottom-right base
            (0.34, 0.70, 0.28, 0.28), // bottom-left base
            (0.22, 0.55, 0.22, 0.25)  // left side puff
        ]
        for lobe in lobes {
            let circleRect = CGRect(
                x: (lobe.cx - lobe.rx) * w,
                y: (lobe.cy - lobe.ry) * h,
                width: lobe.rx * 2 * w,
                height: lobe.ry * 2 * h
            )
            p.addEllipse(in: circleRect)
        }
        return p
    }
}

/// Cute happy smiling eye arc (`^`).
struct HappyEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY)
        )
        return p
    }
}
