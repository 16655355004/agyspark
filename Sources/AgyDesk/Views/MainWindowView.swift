import AppKit
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var state: AppState
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showSplash: Bool = true

    var body: some View {
        ZStack {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                SidebarView(state: state)
                    .navigationSplitViewColumnWidth(min: 230, ideal: 262, max: 320)
            } detail: {
                ZStack {
                    BrandAmbientBackgroundView(
                        brand: state.currentBrand,
                        isIdleWelcome: state.messages.isEmpty && state.connectionState == .ready
                    )

                    switch state.connectionState {
                    case .missingCli:
                        SetupGuideView(state: state)
                    case .needsLogin(let detail):
                        LoginRequiredView(state: state, detail: detail)
                    case .error(let detail):
                        ConnectionErrorView(state: state, detail: detail)
                    case .checking, .connecting, .ready:
                        VStack(spacing: 0) {
                            TopControlBar(state: state)
                            ChatTimelineView(state: state)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            ComposerView(state: state)
                        }
                    }
                }
                .toolbarBackground(.hidden, for: .windowToolbar)
            }
            .background(WindowChromeConfigurator())

            if showSplash {
                SplashOverlayView {
                    showSplash = false
                }
                .zIndex(99)
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 920, minHeight: 620)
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
