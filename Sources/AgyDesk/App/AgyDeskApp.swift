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
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建对话") {
                    state.startNewConversation()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("快捷命令 (/)") {
                    state.triggerSlashCommandPalette()
                }
                .keyboardShortcut("/", modifiers: .command)

                Button("选择工作区…") {
                    state.pickWorkingDirectory()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            CommandMenu("会话") {
                Button("停止生成") {
                    state.stopGeneration()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(!state.isStreaming)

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

                Button("重新连接 AGYSpark 引擎") {
                    state.reconnect()
                }
            }
        }
    }
}
