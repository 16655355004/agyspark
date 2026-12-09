import AppKit
import SwiftUI

/// Obsidian dark-glass design system matching NotchIsland's visual language
/// with dynamic Gemini Blue / Claude Terracotta brand accents.
enum DeskTheme {
    // Layered dark surfaces
    static let windowBackground = Color(red: 0.055, green: 0.062, blue: 0.082)
    static let sidebarBackground = Color(red: 0.068, green: 0.075, blue: 0.098)
    static let elevatedSurface = Color(red: 0.092, green: 0.102, blue: 0.132)
    static let popoverSurface = Color(red: 0.088, green: 0.096, blue: 0.125)
    static let codeBackground = Color(red: 0.042, green: 0.048, blue: 0.065)

    // Translucent glass fills
    static let cardFill = Color.white.opacity(0.048)
    static let cardFillHover = Color.white.opacity(0.088)
    static let pillFill = Color.white.opacity(0.065)
    static let hairline = Color.white.opacity(0.085)

    // Semantic accents
    static let green = Color(red: 0.24, green: 0.88, blue: 0.58)
    static let amber = Color(red: 1.00, green: 0.74, blue: 0.22)
    static let red = Color(red: 1.00, green: 0.36, blue: 0.39)
    static let blue = Color(red: 0.36, green: 0.74, blue: 1.00)
    static let indigo = Color(red: 0.48, green: 0.44, blue: 1.00)

    // Text hierarchy
    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.66)
    static let textTertiary = Color.white.opacity(0.42)

    static func specularStroke(
        tint: Color = .white,
        topOpacity: Double = 0.16,
        bottomOpacity: Double = 0.04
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
    var cornerRadius: CGFloat = 12
    var tint: Color = .clear
    var borderTint: Color = .white

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            tint == .clear ? DeskTheme.cardFill : tint.opacity(0.13),
                            DeskTheme.cardFill
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            DeskTheme.specularStroke(
                                tint: borderTint,
                                topOpacity: borderTint == .white ? 0.14 : 0.36,
                                bottomOpacity: borderTint == .white ? 0.04 : 0.12
                            ),
                            lineWidth: 0.75
                        )
                )
        )
    }
}

extension View {
    func deskGlassCard(cornerRadius: CGFloat = 12, tint: Color = .clear, borderTint: Color = .white) -> some View {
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

/// Reusable dark-glass popover option row for Model / Effort / Mode / Workspace pickers.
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.2, weight: isSelected ? .semibold : .medium))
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
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? accentColor.opacity(0.16)
                            : (isHovered ? Color.white.opacity(0.08) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
