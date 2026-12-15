import AppKit
import SwiftUI

// MARK: - Clean Antigravity-Inspired Geometric Wordmark

struct AGYSparkWordmark: View {
    var fontSize: CGFloat = 15
    var showSparkleAccent: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            Text("AGYSpark")
                .font(.system(size: fontSize, weight: .semibold, design: .default))
                .tracking(-0.3)
                .foregroundStyle(DeskTheme.textPrimary)

            if showSparkleAccent {
                let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.4"
                Text("v\(ver)")
                    .font(.system(size: max(9, fontSize * 0.45), weight: .semibold, design: .monospaced))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(DeskTheme.pillFill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .stroke(DeskTheme.hairline, lineWidth: 0.6)
                            )
                    )
            }
        }
    }
}

// MARK: - Minimal Geometric Antigravity Emblem

struct AntigravityEmblemView: View {
    let brand: AIBrand
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(DeskTheme.elevatedSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(DeskTheme.borderSubtle, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.28), radius: 10, y: 4)

            BrandLogoView(brand: brand, size: size * 0.56)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Quiet Architectural Canvas Background (No Noisy Watermark)

struct BrandAmbientBackgroundView: View {
    let brand: AIBrand
    let isIdleWelcome: Bool

    var body: some View {
        ZStack {
            DeskTheme.windowBackground

            // Whisper-quiet top ambient sheen only on idle welcome state
            if isIdleWelcome {
                RadialGradient(
                    colors: [
                        brand.accentColor.opacity(0.055),
                        Color.clear
                    ],
                    center: .top,
                    startRadius: 20,
                    endRadius: 480
                )
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.35), value: isIdleWelcome)
        .animation(.easeInOut(duration: 0.4), value: brand)
    }
}

// MARK: - Restrained Antigravity Launch Splash

struct SplashOverlayView: View {
    let isEngineReady: Bool
    let statusText: String
    let onFinished: () -> Void

    @State private var scale: CGFloat = 0.90
    @State private var opacity: Double = 0
    @State private var minAnimationDone = false
    @State private var overlayOpacity: Double = 1
    @State private var dismissed = false
    @State private var minTimerTask: Task<Void, Never>?
    @State private var fallbackTimerTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            DeskTheme.windowBackground.ignoresSafeArea()

            VStack(spacing: 16) {
                AntigravityEmblemView(brand: .gemini, size: 58)
                    .scaleEffect(scale)
                    .opacity(opacity)

                VStack(spacing: 6) {
                    AGYSparkWordmark(fontSize: 20, showSparkleAccent: true)
                        .opacity(opacity)

                    HStack(spacing: 7) {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.62)
                        Text(isEngineReady ? "工作区已就绪" : statusText)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(DeskTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .opacity(opacity)
                }
            }
        }
        .opacity(overlayOpacity)
        .contentShape(Rectangle())
        .onTapGesture {
            if isEngineReady { dismissNow() }
        }
        .onAppear { runSequence() }
        .onDisappear {
            minTimerTask?.cancel()
            fallbackTimerTask?.cancel()
        }
        .onChange(of: isEngineReady) { _, ready in
            if ready && minAnimationDone { dismissNow() }
        }
    }

    private func runSequence() {
        withAnimation(.easeOut(duration: 0.28)) {
            scale = 1.0
            opacity = 1.0
        }
        minTimerTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            minAnimationDone = true
            if isEngineReady { dismissNow() }
        }
        fallbackTimerTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            dismissNow()
        }
    }

    private func dismissNow() {
        guard !dismissed else { return }
        dismissed = true
        minTimerTask?.cancel()
        fallbackTimerTask?.cancel()
        withAnimation(.easeOut(duration: 0.20)) {
            overlayOpacity = 0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(210))
            onFinished()
        }
    }
}
