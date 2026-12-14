import SwiftUI

struct SessionTabBar: View {
    @ObservedObject var state: AppState
    @State private var hoveredTabId: UUID?

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(state.tabs) { tab in
                        tabPill(tab)
                    }
                }
                .padding(.horizontal, 12)
            }

            Button {
                state.addNewTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.04)))
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming)
            .padding(.trailing, 12)
            .help("新建标签页 (⌘T)")
        }
        .frame(height: 32)
        .background(DeskTheme.sidebarBackground.opacity(0.72))
        .overlay(alignment: .bottom) {
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)
        }
    }

    private func tabPill(_ tab: WorkspaceTab) -> some View {
        let isActive = (tab.id == state.activeTabId)
        let isHovered = (hoveredTabId == tab.id)
        let brand = isActive ? state.currentBrand : tab.effectiveBrand

        return HStack(spacing: 6) {
            BrandLogoView(brand: brand, size: 11.5)

            if (isActive && state.collabConfig.isEnabled) || (!isActive && tab.collabConfig.isEnabled) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 8.8, weight: .semibold))
                    .foregroundStyle(brand.accentColor)
            }

            Text(isActive ? state.activeSessionTitle : tab.title)
                .font(.system(size: 11, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? DeskTheme.textPrimary : DeskTheme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: 145, alignment: .leading)

            if state.tabs.count > 1 && (isActive || isHovered) {
                Button {
                    state.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(DeskTheme.textTertiary)
                        .frame(width: 14, height: 14)
                        .background(RoundedRectangle(cornerRadius: 3.5).fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .disabled(state.isStreaming)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? DeskTheme.elevatedSurface : (isHovered ? DeskTheme.surfaceHover.opacity(0.7) : Color.clear))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(isActive ? DeskTheme.borderSubtle : Color.clear, lineWidth: 0.7)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            state.selectTab(tab.id)
        }
        .onHover { inside in
            hoveredTabId = inside ? tab.id : (hoveredTabId == tab.id ? nil : hoveredTabId)
        }
    }
}
