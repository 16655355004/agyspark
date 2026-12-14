import AppKit
import SwiftUI

@MainActor
final class AgyDeskAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        appState?.applyAppearanceMode()
        setupStatusBarItem()
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            appState?.handleIncomingURL(url)
        }
        showMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.shutdownSync()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(appState?.keepRunningInMenuBar ?? true)
    }

    // MARK: - Native Menu Bar Status Item

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            let img = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "AGYSpark")
            img?.isTemplate = true
            btn.image = img
            btn.toolTip = "AGYSpark — 点击唤起工作区"
        }

        let menu = NSMenu()
        let showItem = NSMenuItem(title: "打开 AGYSpark 主窗口", action: #selector(handleShowWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let newChatItem = NSMenuItem(title: "新建对话", action: #selector(handleNewChat), keyEquivalent: "")
        newChatItem.target = self
        menu.addItem(newChatItem)

        let collabItem = NSMenuItem(title: "切换小团子多引擎联动", action: #selector(handleToggleCollab), keyEquivalent: "")
        collabItem.target = self
        menu.addItem(collabItem)

        menu.addItem(.separator())

        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(handleCheckUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 AGYSpark", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let win = NSApp.windows.first(where: { $0.canBecomeKey }) {
            win.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func handleShowWindow() {
        showMainWindow()
    }

    @objc private func handleNewChat() {
        showMainWindow()
        appState?.startNewConversation()
    }

    @objc private func handleToggleCollab() {
        showMainWindow()
        appState?.toggleCollabMode()
    }

    @objc private func handleCheckUpdates() {
        showMainWindow()
        appState?.updater.checkForUpdates(userInitiated: true)
    }

    @objc private func handleQuit() {
        appState?.shutdownSync()
        NSApp.terminate(nil)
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

                Toggle("关闭窗口后保持菜单栏常驻", isOn: $state.keepRunningInMenuBar)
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

                Button("开关小团子多引擎联动") {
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

                Button("工作区检查器 (Diff / Files / Rules)") {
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

                Button("运行项目编译/测试验证") {
                    state.runManualVerify()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Button("压缩当前对话上下文 (/compact)") {
                    state.compactCurrentConversation()
                }

                Divider()

                Menu("外观主题") {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Button {
                            state.setAppearanceModeAnimated(mode)
                        } label: {
                            if state.appearanceMode == mode {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                }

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
