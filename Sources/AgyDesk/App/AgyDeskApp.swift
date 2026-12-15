import AppKit
import SwiftUI

@MainActor
final class AgyDeskAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessSupervisor.installSignalGuards()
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
            btn.image = makeBlobMascotStatusIcon()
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

    /// Vector template icon of AGYSpark's signature cute Blob mascot (小团子).
    /// Renders crisply at any Retina scale and adapts automatically to light/dark menu bars.
    private func makeBlobMascotStatusIcon() -> NSImage {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = min(rect.width, rect.height)
            let ox = (rect.width - s) * 0.5
            let oy = (rect.height - s) * 0.5

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }

            let path = CGMutablePath()

            // Cute plump mochi-blob silhouette matching AGYSpark's CollabBlobMascots
            path.move(to: pt(0.50, 0.10))
            path.addCurve(
                to: pt(0.93, 0.61),
                control1: pt(0.76, 0.10),
                control2: pt(0.93, 0.31)
            )
            path.addCurve(
                to: pt(0.50, 0.91),
                control1: pt(0.93, 0.83),
                control2: pt(0.76, 0.91)
            )
            path.addCurve(
                to: pt(0.07, 0.61),
                control1: pt(0.24, 0.91),
                control2: pt(0.07, 0.83)
            )
            path.addCurve(
                to: pt(0.50, 0.10),
                control1: pt(0.07, 0.31),
                control2: pt(0.24, 0.10)
            )
            path.closeSubpath()

            // Two crisp vertical capsule eyes (knocked out via even-odd fill)
            let eyeW = s * 0.118
            let eyeH = s * 0.245
            let eyeCenterY = oy + s * 0.545
            let eyeOffsetX = s * 0.132
            let centerX = ox + s * 0.50

            let leftEye = CGRect(
                x: centerX - eyeOffsetX - eyeW * 0.5,
                y: eyeCenterY - eyeH * 0.5,
                width: eyeW,
                height: eyeH
            )
            let rightEye = CGRect(
                x: centerX + eyeOffsetX - eyeW * 0.5,
                y: eyeCenterY - eyeH * 0.5,
                width: eyeW,
                height: eyeH
            )
            path.addRoundedRect(in: leftEye, cornerWidth: eyeW * 0.5, cornerHeight: eyeW * 0.5)
            path.addRoundedRect(in: rightEye, cornerWidth: eyeW * 0.5, cornerHeight: eyeW * 0.5)

            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "AGYSpark"
        return image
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

                Button(state.tabs.count > 1 ? "关闭当前标签页" : "关闭窗口") {
                    if state.tabs.count > 1 {
                        state.closeTab(state.activeTabId)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(state.tabs.count > 1 && state.isStreaming)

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
                .keyboardShortcut(".", modifiers: .command)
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
