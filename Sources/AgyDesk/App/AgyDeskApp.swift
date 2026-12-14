import AppKit
import SwiftUI

@MainActor
final class AgyDeskAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            appState?.handleIncomingURL(url)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.shutdownSync()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct AGYSparkApp: App {
    @NSApplicationDelegateAdaptor(AgyDeskAppDelegate.self) private var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("AGYSpark") {
            MainWindowView(state: state)
                .onAppear {
                    delegate.appState = state
                    state.bootstrap()
                }
                .onOpenURL { url in
                    state.handleIncomingURL(url)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    state.updater.checkForUpdates(userInitiated: true)
                }

                Toggle("自动检查并预下载更新", isOn: Binding(
                    get: { state.updater.autoCheckEnabled },
                    set: { state.updater.autoCheckEnabled = $0 }
                ))
            }

            CommandGroup(replacing: .newItem) {
                Button("新建对话") {
                    state.startNewConversation()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("新建标签页") {
                    state.addNewTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("关闭当前标签页") {
                    state.closeTab(state.activeTabId)
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(state.tabs.count <= 1 || state.isStreaming)

                Divider()

                Button("快捷命令 (/)") {
                    state.triggerSlashCommandPalette()
                }
                .keyboardShortcut("/", modifiers: .command)

                Button("选择工作区…") {
                    state.pickWorkingDirectory()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            CommandMenu("会话与联动") {
                Button("停止生成") {
                    state.stopGeneration()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(!state.isStreaming)

                Button("开关多引擎联动") {
                    state.toggleCollabMode()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(state.isStreaming)

                Button("互换联动角色 (主控 ⇄ 执行)") {
                    state.swapCollabRoles()
                }
                .keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(state.isStreaming)

                Button("切换左侧边栏") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        state.isSidebarVisible.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("Git Diff 审阅面板") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if state.showDiffInspector {
                            state.showDiffInspector = false
                        } else {
                            state.openDiffInspector()
                        }
                    }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("刷新会话列表") {
                    Task { await state.refreshSessionsList() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("查看额度详情") {
                    state.refreshUsageInBackground()
                    state.showUsagePopover = true
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])

                Divider()

                Button("NotchIsland 刘海联动开关") {
                    state.notchSyncEnabled.toggle()
                }

                Button("重新连接全部引擎") {
                    state.reconnect()
                }
            }
        }
    }
}
