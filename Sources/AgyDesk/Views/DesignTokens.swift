import AppKit
import SwiftUI

/// Adaptive Google Antigravity-inspired design system supporting Dark, Light, and System appearances.
enum DeskTheme {
    private static func dynamic(
        dark: (CGFloat, CGFloat, CGFloat, CGFloat),
        light: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    static var windowBackgroundNSColor: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1.0)
                : NSColor(red: 0.980, green: 0.982, blue: 0.988, alpha: 1.0)
        }
    }

    static var primaryTextNSColor: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(red: 0.925, green: 0.933, blue: 0.949, alpha: 1.0)
                : NSColor(red: 0.118, green: 0.125, blue: 0.145, alpha: 1.0)
        }
    }

    static var placeholderNSColor: NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(red: 0.427, green: 0.451, blue: 0.490, alpha: 1.0)
                : NSColor(red: 0.500, green: 0.530, blue: 0.575, alpha: 1.0)
        }
    }

    // Surfaces
    static let windowBackground = dynamic(
        dark: (0.067, 0.071, 0.078, 1.0),    // #111214
        light: (0.980, 0.982, 0.988, 1.0)    // #FAFBFD
    )
    static let sidebarBackground = dynamic(
        dark: (0.086, 0.090, 0.102, 1.0),    // #16171A
        light: (0.945, 0.950, 0.962, 1.0)    // #F1F2F5
    )
    static let elevatedSurface = dynamic(
        dark: (0.106, 0.110, 0.125, 1.0),    // #1B1C20
        light: (1.000, 1.000, 1.000, 1.0)    // #FFFFFF
    )
    static let surfaceHover = dynamic(
        dark: (0.137, 0.145, 0.169, 1.0),
        light: (0.910, 0.918, 0.935, 1.0)
    )
    static let surfaceSelected = dynamic(
        dark: (0.153, 0.165, 0.196, 1.0),
        light: (0.875, 0.892, 0.928, 1.0)
    )
    static let popoverSurface = dynamic(
        dark: (0.118, 0.122, 0.141, 1.0),
        light: (0.992, 0.994, 1.000, 1.0)
    )
    static let codeBackground = dynamic(
        dark: (0.078, 0.082, 0.094, 1.0),
        light: (0.948, 0.953, 0.965, 1.0)
    )
    static let userPromptSurface = dynamic(
        dark: (0.118, 0.125, 0.149, 1.0),
        light: (0.938, 0.946, 0.964, 1.0)
    )
    static let cardFill = dynamic(
        dark: (0.098, 0.102, 0.118, 1.0),
        light: (0.960, 0.964, 0.974, 1.0)
    )

    static let cardFillHover = dynamic(
        dark: (1.0, 1.0, 1.0, 0.055),
        light: (0.0, 0.0, 0.0, 0.045)
    )
    static let pillFill = dynamic(
        dark: (1.0, 1.0, 1.0, 0.055),
        light: (0.0, 0.0, 0.0, 0.05)
    )
    static let hairline = dynamic(
        dark: (1.0, 1.0, 1.0, 0.085),
        light: (0.0, 0.0, 0.0, 0.09)
    )
    static let borderSubtle = dynamic(
        dark: (1.0, 1.0, 1.0, 0.095),
        light: (0.0, 0.0, 0.0, 0.10)
    )
    static let borderStrong = dynamic(
        dark: (1.0, 1.0, 1.0, 0.155),
        light: (0.0, 0.0, 0.0, 0.16)
    )

    // Semantic Accents
    static let blue = dynamic(
        dark: (0.54, 0.71, 0.97, 1.0),
        light: (0.12, 0.44, 0.88, 1.0)
    )
    static let blueStrong = Color(red: 0.25, green: 0.52, blue: 0.96)
    static let green = dynamic(
        dark: (0.25, 0.83, 0.56, 1.0),
        light: (0.08, 0.62, 0.36, 1.0)
    )
    static let amber = dynamic(
        dark: (0.96, 0.73, 0.30, 1.0),
        light: (0.82, 0.52, 0.06, 1.0)
    )
    static let red = dynamic(
        dark: (0.94, 0.44, 0.46, 1.0),
        light: (0.82, 0.22, 0.25, 1.0)
    )
    static let indigo = dynamic(
        dark: (0.64, 0.58, 0.98, 1.0),
        light: (0.38, 0.30, 0.84, 1.0)
    )

    // Text Hierarchy
    static let textPrimary = dynamic(
        dark: (0.925, 0.933, 0.949, 1.0),
        light: (0.118, 0.125, 0.145, 1.0)
    )
    static let textSecondary = dynamic(
        dark: (0.604, 0.627, 0.651, 1.0),
        light: (0.365, 0.392, 0.435, 1.0)
    )
    static let textTertiary = dynamic(
        dark: (0.427, 0.451, 0.490, 1.0),
        light: (0.525, 0.553, 0.600, 1.0)
    )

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
                            borderTint == .white ? DeskTheme.borderSubtle : borderTint.opacity(0.30),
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
