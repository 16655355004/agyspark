import AppKit
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var state: AppState
    @State private var sidebarWidth: CGFloat = 252
    @State private var dragStartSidebarWidth: CGFloat? = nil
    @State private var showSplash: Bool = true

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                // Left Collapsible & Resizable Antigravity Sidebar
                if state.isSidebarVisible {
                    SidebarView(state: state) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            state.isSidebarVisible = false
                        }
                    }
                    .frame(width: sidebarWidth)

                    // Invisible 6pt draggable resize edge (zero harsh vertical line; subtle hover cue only when resizing)
                    SidebarResizeHandle(
                        sidebarWidth: $sidebarWidth,
                        dragStartSidebarWidth: $dragStartSidebarWidth
                    )
                }

                // Center Workspace + Optional Right Inspector (both start flush at y = 0!)
                HStack(spacing: 0) {
                    ZStack {
                        BrandAmbientBackgroundView(
                            brand: state.currentBrand,
                            isIdleWelcome: state.messages.isEmpty && state.isComposerReady
                        )

                        if state.shouldShowMainChatWorkspace {
                            VStack(spacing: 0) {
                                TopControlBar(
                                    state: state,
                                    isSidebarVisible: state.isSidebarVisible,
                                    onToggleSidebar: {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            state.isSidebarVisible.toggle()
                                        }
                                    }
                                )

                                if state.tabs.count > 1 {
                                    SessionTabBar(state: state)
                                }

                                AppUpdateBannerView(updater: state.updater)

                                if state.collabConfig.isEnabled {
                                    // Cute Grok-style Multi-Agent Huddle Room (they discuss & question each other, then hand you the clean final result!)
                                    CollabHuddleStageView(state: state)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .transition(.opacity)
                                } else if state.messages.isEmpty && !state.isSwitchingSession {
                                    ScrollView {
                                        VStack(spacing: 22) {
                                            Spacer(minLength: 48)
                                            WelcomeHeroHeaderView(state: state)
                                            ComposerView(isCenteredHero: true, state: state)
                                            WelcomeStarterGridView(state: state)
                                            Spacer(minLength: 40)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 540)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    ChatTimelineView(state: state)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    ComposerView(isCenteredHero: false, state: state)
                                }
                            }
                        } else {
                            VStack(spacing: 0) {
                                TopControlBar(
                                    state: state,
                                    isSidebarVisible: state.isSidebarVisible,
                                    onToggleSidebar: {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            state.isSidebarVisible.toggle()
                                        }
                                    }
                                )
                                Spacer()
                                switch state.connectionState {
                                case .missingCli:
                                    SetupGuideView(state: state)
                                case .needsLogin(let detail):
                                    LoginRequiredView(state: state, detail: detail)
                                case .error(let detail):
                                    ConnectionErrorView(state: state, detail: detail)
                                case .checking, .connecting, .ready:
                                    EmptyView()
                                }
                                Spacer()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if state.showDiffInspector && state.shouldShowMainChatWorkspace {
                        DiffInspectorView(state: state)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .background(WindowChromeConfigurator())

            if showSplash {
                let isStartupSettled: Bool = {
                    switch state.connectionState {
                    case .checking, .connecting:
                        return false
                    case .ready, .missingCli, .needsLogin, .error:
                        return true
                    }
                }()
                SplashOverlayView(
                    isEngineReady: isStartupSettled,
                    statusText: state.liveStatusText.isEmpty ? "正在启动 AGYSpark 引擎…" : state.liveStatusText
                ) {
                    showSplash = false
                }
                .zIndex(99)
            }
        }
        .preferredColorScheme(
            state.appearanceMode == .dark ? .dark : (state.appearanceMode == .light ? .light : nil)
        )
        .frame(minWidth: 980, minHeight: 640)
    }
}

// MARK: - Seamless Invisible Sidebar Resize Handle (Reveals Subtle Cue Only on Hover)

private struct SidebarResizeHandle: View {
    @Binding var sidebarWidth: CGFloat
    @Binding var dragStartSidebarWidth: CGFloat?
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: 6)
            if isHovered || dragStartSidebarWidth != nil {
                Rectangle()
                    .fill(DeskTheme.blue.opacity(0.45))
                    .frame(width: 1.5)
                    .transition(.opacity)
            }
        }
        .frame(width: 0) // Zero layout width so Sidebar & Main Canvas sit seamlessly edge-to-edge!
        .zIndex(5)
        .contentShape(Rectangle().inset(by: -3))
        .onHover { inside in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = inside
            }
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStartSidebarWidth == nil {
                        dragStartSidebarWidth = sidebarWidth
                    }
                    let proposed = (dragStartSidebarWidth ?? 252) + value.translation.width
                    sidebarWidth = min(340, max(210, proposed))
                }
                .onEnded { _ in
                    dragStartSidebarWidth = nil
                }
        )
    }
}

// MARK: - Native Auto-Update Banner (NotchIsland-Style One-Click Atomic Update)

private struct AppUpdateBannerView: View {
    @ObservedObject var updater: AppUpdaterService

    var body: some View {
        switch updater.status {
        case .readyToRestart(let release):
            bannerRow(tint: DeskTheme.green) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DeskTheme.green)
                Text("AGYSpark v\(release.version) 已下载并通过 SHA-256 与代码签名校验")
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(DeskTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button("更新日志") {
                    NSWorkspace.shared.open(release.htmlURL)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundStyle(DeskTheme.textSecondary)

                Button("立即重启更新") {
                    updater.applyStagedUpdateAndRestart()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.8, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.9))
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.green))
            }

        case .available(let release):
            bannerRow(tint: DeskTheme.blue) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DeskTheme.blue)
                Text("发现新版本 AGYSpark v\(release.version)")
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(DeskTheme.textPrimary)
                Spacer()
                Button("忽略") {
                    updater.skipVersion(release.version)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundStyle(DeskTheme.textTertiary)

                Button(updater.canSelfReplaceCurrentBundle ? "下载并校验" : "前往下载") {
                    updater.downloadAndStage(release, silent: false)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.8, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.9))
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(DeskTheme.textPrimary))
            }

        case .downloading(let ver, let progress):
            bannerRow(tint: DeskTheme.blue) {
                ProgressView().controlSize(.mini).scaleEffect(0.6)
                Text("正在后台下载 AGYSpark v\(ver)（\(Int((progress * 100).rounded()))%）…")
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.textSecondary)
                Spacer()
            }

        case .verifying(let ver):
            bannerRow(tint: DeskTheme.blue) {
                ProgressView().controlSize(.mini).scaleEffect(0.6)
                Text("正在校验 AGYSpark v\(ver) 的 SHA-256 与代码签名…")
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.textSecondary)
                Spacer()
            }

        case .failed(let msg):
            bannerRow(tint: DeskTheme.amber) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.amber)
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .lineLimit(1)
                Spacer()
                Button("重试") {
                    updater.checkForUpdates(userInitiated: true)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DeskTheme.amber)
            }

        default:
            EmptyView()
        }
    }

    private func bannerRow<Content: View>(tint: Color, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(tint.opacity(0.08))
        .overlay(alignment: .bottom) {
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)
        }
    }
}

// MARK: - Active Multi-Agent Collaboration Strip

private struct CollabActiveBannerView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let dir = state.collabConfig.director
        let work = state.collabConfig.worker
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: state.collabConfig.mode.icon)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(dir.brand.accentColor)
                Text(state.collabConfig.mode.shortTitle)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DeskTheme.textPrimary)
            }

            HStack(spacing: 5) {
                BrandLogoView(brand: dir.brand, size: 12)
                Text("主控/审查: \(dir.shortName)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(dir.brand.accentColor)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(dir.brand.accentColor.opacity(0.14)))

            Button {
                state.swapCollabRoles()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(DeskTheme.textSecondary)
                    .padding(4)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming)
            .help("一键互换主控/审查与执行方角色 (⇧⌘X)")

            HStack(spacing: 5) {
                BrandLogoView(brand: work.brand, size: 12)
                Text("执行开发: \(work.shortName)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(work.brand.accentColor)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(work.brand.accentColor.opacity(0.14)))

            if !state.collabPhaseLabel.isEmpty {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini).scaleEffect(0.62)
                    Text(state.collabPhaseLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DeskTheme.amber)
                }
                .padding(.leading, 4)
            }

            Spacer()

            Button("配置") {
                state.showCollabPopover = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(DeskTheme.textSecondary)
            .disabled(state.isStreaming)

            Button {
                state.toggleCollabMode()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(DeskTheme.textTertiary)
                    .padding(4)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .disabled(state.isStreaming)
            .help("关闭多引擎联动模式")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(DeskTheme.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DeskTheme.hairline).frame(height: 0.7)
        }
    }
}

// MARK: - Missing CLI Onboarding Guide

private struct SetupGuideView: View {
    @ObservedObject var state: AppState
    @State private var confirmInstall = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 38))
                .foregroundStyle(DeskTheme.blue)

            Text("未检测到官方 agy CLI")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(DeskTheme.textPrimary)

            Text("AGYSpark 严格通过 Google Antigravity 官方 `agy` CLI 接口交互，请先安装并登录官方 CLI（默认路径 `~/.local/bin/agy`）。")
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            HStack(spacing: 8) {
                Text(AgyCLIService.officialCliInstallCommand)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(DeskTheme.textPrimary)
                    .textSelection(.enabled)
                Button("复制") {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(AgyCLIService.officialCliInstallCommand, forType: .string)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .deskGlassCard(cornerRadius: 9)

            if state.isInstallingCli {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(state.installProgressText)
                        .font(.system(size: 12))
                        .foregroundStyle(DeskTheme.textSecondary)
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        confirmInstall = true
                    } label: {
                        Label("运行官方脚本安装 CLI", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        NSWorkspace.shared.open(AgyCLIService.officialDownloadURL)
                    } label: {
                        Label("前往官网下载", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)

                    Button("重新检测") {
                        state.reconnect()
                    }
                    .buttonStyle(.bordered)
                }
            }

            if let err = state.installErrorMessage {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(DeskTheme.red)
            }
        }
        .padding(36)
        .confirmationDialog("确认运行官方安装脚本？", isPresented: $confirmInstall) {
            Button("确认安装官方 agy CLI") {
                state.installCliWithConsent()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将执行官方命令：\(AgyCLIService.officialCliInstallCommand)")
        }
    }
}

// MARK: - Login Required Guide

private struct LoginRequiredView: View {
    @ObservedObject var state: AppState
    let detail: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.badge.key.fill")
                .font(.system(size: 36))
                .foregroundStyle(DeskTheme.amber)

            Text("需要登录 Antigravity 账号")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(DeskTheme.textPrimary)

            Text("请使用官方 `agy acp --login` 在终端完成 Google OAuth 登录，完成后点击下方「重新连接」。")
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            Text(detail)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(DeskTheme.textTertiary)
                .lineLimit(3)
                .frame(maxWidth: 460)

            HStack(spacing: 10) {
                Button {
                    state.openTerminalLogin()
                } label: {
                    Label("在终端运行官方登录", systemImage: "terminal")
                }
                .buttonStyle(.borderedProminent)

                Button("我已登录，重新连接") {
                    state.reconnect()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(36)
    }
}

// MARK: - Connection Error View

private struct ConnectionErrorView: View {
    @ObservedObject var state: AppState
    let detail: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "bolt.horizontal.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(DeskTheme.red)

            Text("AGYSpark 引擎连接中断")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(DeskTheme.textPrimary)

            Text(detail)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(DeskTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .textSelection(.enabled)

            HStack(spacing: 10) {
                Button {
                    state.reconnect()
                } label: {
                    Label("重新启动 AGYSpark 引擎", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)

                Button("在终端登录 / 检查") {
                    state.openTerminalLogin()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(36)
    }
}
