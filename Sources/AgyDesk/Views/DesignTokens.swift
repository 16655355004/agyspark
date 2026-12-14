import AppKit
import SwiftUI

/// Google Antigravity-inspired neutral matte-graphite design system.
/// Crisp architectural surfaces, 1px subtle hairlines, and restrained semantic accents.
enum DeskTheme {
    // Neutral graphite-obsidian surfaces (no bluish tint)
    static let windowBackground = Color(red: 0.067, green: 0.071, blue: 0.078)    // #111214 Main Canvas
    static let sidebarBackground = Color(red: 0.086, green: 0.090, blue: 0.102)   // #16171A Left/Right Rail
    static let elevatedSurface = Color(red: 0.106, green: 0.110, blue: 0.125)     // #1B1C20 Composer & Cards
    static let surfaceHover = Color(red: 0.137, green: 0.145, blue: 0.169)        // #23252B Hover state
    static let surfaceSelected = Color(red: 0.153, green: 0.165, blue: 0.196)     // #272A32 Selected row
    static let popoverSurface = Color(red: 0.118, green: 0.122, blue: 0.141)      // #1E1F24 Popovers
    static let codeBackground = Color(red: 0.078, green: 0.082, blue: 0.094)      // #141518 Code & Diffs
    static let userPromptSurface = Color(red: 0.118, green: 0.125, blue: 0.149)   // #1E2026 User prompt block

    // Subtle flat fills & crisp 1px borders
    static let cardFill = Color(red: 0.098, green: 0.102, blue: 0.118)            // #191A1E
    static let cardFillHover = Color.white.opacity(0.055)
    static let pillFill = Color.white.opacity(0.055)
    static let hairline = Color.white.opacity(0.08)
    static let borderSubtle = Color.white.opacity(0.09)
    static let borderStrong = Color.white.opacity(0.15)

    // Restrained Google / Antigravity semantic accents
    static let blue = Color(red: 0.54, green: 0.71, blue: 0.97)                   // #8AB4F8 Google Blue
    static let blueStrong = Color(red: 0.35, green: 0.58, blue: 0.98)             // #5994FA
    static let green = Color(red: 0.25, green: 0.83, blue: 0.56)                  // #40D48F
    static let amber = Color(red: 0.96, green: 0.73, blue: 0.30)                  // #F5BA4D
    static let red = Color(red: 0.94, green: 0.44, blue: 0.46)                    // #F07075
    static let indigo = Color(red: 0.64, green: 0.58, blue: 0.98)                 // #A394FA

    // Google Dark Theme text hierarchy
    static let textPrimary = Color(red: 0.925, green: 0.933, blue: 0.949)         // #ECEEF2
    static let textSecondary = Color(red: 0.604, green: 0.627, blue: 0.651)       // #9AA0A6
    static let textTertiary = Color(red: 0.427, green: 0.451, blue: 0.490)        // #6D737D

    static func specularStroke(
        tint: Color = .white,
        topOpacity: Double = 0.12,
        bottomOpacity: Double = 0.07
    ) -> LinearGradient {
        LinearGradient(
            colors: [tint.opacity(topOpacity), tint.opacity(bottomOpacity)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func formatTokenCount(_ count: Int) -> String {
        guard count > 0 else { return "0" }
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1000 {
            return String(format: "%.1fk", Double(count) / 1000.0)
        }
        return "\(count)"
    }
}

/// Crisp flat Antigravity surface container (replaces flashy glassmorphism while preserving API compatibility).
struct DeskGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 10
    var tint: Color = .clear
    var borderTint: Color = .white

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(tint == .clear ? DeskTheme.cardFill : tint.opacity(0.085))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            borderTint == .white ? DeskTheme.borderSubtle : borderTint.opacity(0.28),
                            lineWidth: 0.8
                        )
                )
        )
    }
}

extension View {
    func deskGlassCard(cornerRadius: CGFloat = 10, tint: Color = .clear, borderTint: Color = .white) -> some View {
        modifier(DeskGlassCardModifier(cornerRadius: cornerRadius, tint: tint, borderTint: borderTint))
    }
}

struct BrandLogoView: View {
    let brand: AIBrand
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let nsImg = BrandLogoLoader.logo(for: brand) {
                Image(nsImage: nsImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else if brand == .codex {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(brand.accentColor.opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                                .stroke(brand.accentColor.opacity(0.55), lineWidth: 0.9)
                        )
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: size * 0.46, weight: .bold))
                        .foregroundStyle(brand.accentColor)
                }
            } else {
                Image(systemName: brand == .gemini ? "sparkle" : "sun.max.fill")
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(brand.accentColor)
            }
        }
        .frame(width: size, height: size)
        .clipped()
    }
}

/// Clean Antigravity flat menu row for Model / Effort / Mode / Workspace popovers.
struct PopoverOptionRow<Leading: View>: View {
    let title: String
    var subtitle: String? = nil
    let isSelected: Bool
    var accentColor: Color = DeskTheme.blue
    let leading: Leading
    let action: @MainActor () -> Void

    @State private var isHovered = false

    init(
        title: String,
        subtitle: String? = nil,
        isSelected: Bool,
        accentColor: Color = DeskTheme.blue,
        @ViewBuilder leading: () -> Leading,
        action: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isSelected = isSelected
        self.accentColor = accentColor
        self.leading = leading()
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                leading
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12.2, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(DeskTheme.textPrimary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(DeskTheme.textTertiary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? DeskTheme.surfaceSelected
                            : (isHovered ? DeskTheme.surfaceHover : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
