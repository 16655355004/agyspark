import AppKit
import SwiftUI

// MARK: - Stylized AGYSpark Wordmark (艺术字)

struct AGYSparkWordmark: View {
    var brand: AIBrand = .gemini
    var fontSize: CGFloat = 32
    var showSparkleAccent: Bool = true

    private var sparkGradient: LinearGradient {
        switch brand {
        case .gemini:
            return LinearGradient(
                colors: [
                    Color(red: 0.30, green: 0.66, blue: 1.00),
                    Color(red: 0.64, green: 0.48, blue: 0.98),
                    Color(red: 0.96, green: 0.46, blue: 0.56),
                    Color(red: 1.00, green: 0.78, blue: 0.30)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .claude:
            return LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.76, blue: 0.48),
                    Color(red: 0.92, green: 0.52, blue: 0.36),
                    Color(red: 0.84, green: 0.36, blue: 0.32)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var agyGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white,
                Color(red: 0.82, green: 0.88, blue: 0.98)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: fontSize * 0.04) {
            Text("AGY")
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .tracking(fontSize * 0.04)
                .foregroundStyle(agyGradient)
                .shadow(color: Color.white.opacity(0.18), radius: fontSize * 0.14, x: 0, y: 1)

            ZStack(alignment: .topTrailing) {
                Text("Spark")
                    .font(.system(size: fontSize * 1.04, weight: .heavy, design: .serif))
                    .italic()
                    .tracking(-fontSize * 0.015)
                    .foregroundStyle(sparkGradient)
                    .shadow(color: brand.accentColor.opacity(0.45), radius: fontSize * 0.25, x: 0, y: 2)

                if showSparkleAccent {
                    Image(systemName: "sparkle")
                        .font(.system(size: max(8, fontSize * 0.32), weight: .bold))
                        .foregroundStyle(sparkGradient)
                        .shadow(color: brand.accentColor.opacity(0.8), radius: 5)
                        .offset(x: fontSize * 0.28, y: -fontSize * 0.10)
                }
            }
            .padding(.trailing, showSparkleAccent ? fontSize * 0.24 : 0)
        }
    }
}

// MARK: - Ambient Brand Logo Background (Gemini / Claude Official Logo Backdrop)

struct BrandAmbientBackgroundView: View {
    let brand: AIBrand
    let isIdleWelcome: Bool

    var body: some View {
        GeometryReader { geo in
            let emblemSize = min(max(geo.size.width, geo.size.height) * 0.46, 460)

            ZStack {
                DeskTheme.windowBackground

                // Top-right soft ambient aura
                RadialGradient(
                    colors: [
                        brand.accentColor.opacity(0.11),
                        brand.secondaryAccentColor.opacity(0.045),
                        Color.clear
                    ],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 560
                )

                // Center-bottom subtle secondary aura
                RadialGradient(
                    colors: [
                        brand.secondaryAccentColor.opacity(0.075),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 10,
                    endRadius: emblemSize * 0.85
                )

                // Official Gemini / Claude original logo watermark in background
                if let nsImg = BrandLogoLoader.logo(for: brand) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: emblemSize, height: emblemSize)
                        .opacity(isIdleWelcome ? 0.105 : 0.052)
                        .blur(radius: isIdleWelcome ? 1.5 : 3.5)
                        .mask(
                            RadialGradient(
                                colors: [
                                    Color.white,
                                    Color.white.opacity(0.75),
                                    Color.white.opacity(0.15)
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: emblemSize * 0.56
                            )
                        )
                        .offset(y: isIdleWelcome ? -18 : 10)
                        .id(brand)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.55), value: brand)
            .animation(.easeInOut(duration: 0.35), value: isIdleWelcome)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Launch Splash Animation (开场动画)

struct SplashOverlayView: View {
    let onFinished: () -> Void

    @State private var logoScale: CGFloat = 0.42
    @State private var logoRotation: Double = -38
    @State private var logoOpacity: Double = 0
    @State private var ringScale: CGFloat = 0.55
    @State private var ringOpacity: Double = 0
    @State private var titleOffset: CGFloat = 18
    @State private var titleOpacity: Double = 0
    @State private var subtitleOpacity: Double = 0
    @State private var particlesVisible: Bool = false
    @State private var overlayOpacity: Double = 1
    @State private var overlayScale: CGFloat = 1.0
    @State private var dismissed: Bool = false

    private let sparkleOffsets: [(x: CGFloat, y: CGFloat, size: CGFloat, delay: Double)] = [
        (-86, -54, 11, 0.16),
        (92, -46, 9, 0.22),
        (-104, 34, 8, 0.28),
        (98, 42, 12, 0.20),
        (0, -96, 10, 0.25),
        (-48, 72, 7, 0.30),
        (56, -78, 7, 0.32)
    ]

    var body: some View {
        ZStack {
            // Deep obsidian backdrop
            Color(red: 0.042, green: 0.048, blue: 0.068)
                .ignoresSafeArea()

            // Expanding aurora radial glow
            RadialGradient(
                colors: [
                    Color(red: 0.28, green: 0.58, blue: 1.0).opacity(0.28),
                    Color(red: 0.56, green: 0.40, blue: 0.96).opacity(0.14),
                    Color(red: 0.94, green: 0.45, blue: 0.54).opacity(0.06),
                    Color.clear
                ],
                center: .center,
                startRadius: 16,
                endRadius: 360
            )
            .scaleEffect(ringScale * 1.15)
            .opacity(logoOpacity)
            .ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    // Expanding luminous pulse ring
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [
                                    Color(red: 0.30, green: 0.66, blue: 1.0),
                                    Color(red: 0.64, green: 0.48, blue: 0.98),
                                    Color(red: 0.96, green: 0.46, blue: 0.56),
                                    Color(red: 1.0, green: 0.78, blue: 0.30),
                                    Color(red: 0.30, green: 0.66, blue: 1.0)
                                ],
                                center: .center
                            ),
                            lineWidth: 2.2
                        )
                        .frame(width: 112, height: 112)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                        .blur(radius: 0.6)

                    // Orbiting micro-sparkles
                    ForEach(Array(sparkleOffsets.enumerated()), id: \.offset) { _, p in
                        Image(systemName: "sparkle")
                            .font(.system(size: p.size, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color.white, Color(red: 0.48, green: 0.76, blue: 1.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .offset(
                                x: particlesVisible ? p.x : p.x * 0.3,
                                y: particlesVisible ? p.y : p.y * 0.3
                            )
                            .opacity(particlesVisible ? 0.85 : 0)
                            .scaleEffect(particlesVisible ? 1.0 : 0.2)
                            .animation(.spring(response: 0.72, dampingFraction: 0.68).delay(p.delay), value: particlesVisible)
                    }

                    // Official Gemini Sparkle Logo
                    BrandLogoView(brand: .gemini, size: 76)
                        .shadow(color: Color(red: 0.32, green: 0.64, blue: 1.0).opacity(0.6), radius: 26)
                        .scaleEffect(logoScale)
                        .rotationEffect(.degrees(logoRotation))
                        .opacity(logoOpacity)
                }
                .frame(width: 220, height: 150)

                VStack(spacing: 8) {
                    AGYSparkWordmark(brand: .gemini, fontSize: 38, showSparkleAccent: true)
                        .offset(y: titleOffset)
                        .opacity(titleOpacity)

                    Text("IGNITE YOUR ANTIGRAVITY WORKSPACE")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .tracking(2.8)
                        .foregroundStyle(Color.white.opacity(0.45))
                        .opacity(subtitleOpacity)
                }
            }
        }
        .scaleEffect(overlayScale)
        .opacity(overlayOpacity)
        .contentShape(Rectangle())
        .onTapGesture {
            dismissNow()
        }
        .onAppear {
            runSequence()
        }
    }

    private func runSequence() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
            logoScale = 1.0
            logoRotation = 0
            logoOpacity = 1.0
        }
        withAnimation(.easeOut(duration: 0.55).delay(0.05)) {
            ringScale = 1.48
            ringOpacity = 0.75
        }
        withAnimation(.easeOut(duration: 0.32).delay(0.38)) {
            ringOpacity = 0.0
        }
        particlesVisible = true

        withAnimation(.spring(response: 0.38, dampingFraction: 0.84).delay(0.14)) {
            titleOffset = 0
            titleOpacity = 1.0
        }
        withAnimation(.easeOut(duration: 0.28).delay(0.24)) {
            subtitleOpacity = 1.0
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(720))
            dismissNow()
        }
    }

    private func dismissNow() {
        guard !dismissed else { return }
        dismissed = true
        withAnimation(.easeInOut(duration: 0.24)) {
            overlayOpacity = 0
            overlayScale = 1.03
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            onFinished()
        }
    }
}
