import AppKit
import SwiftUI

// MARK: - Window Maximize / Horizontal Expand Helper

@MainActor
final class WindowMaximizeTracker {
    static let shared = WindowMaximizeTracker()
    private var savedFrames: [ObjectIdentifier: NSRect] = [:]
    private var monitorInstalled = false
    private var eventMonitor: Any?
    private var closeObserver: NSObjectProtocol?

    /// Local double-click monitor for the unified top titlebar strip so double-clicking
    /// empty titlebar chrome ALWAYS expands/restores the window horizontally & vertically
    /// regardless of macOS System Settings' titlebar double-click preference.
    func installTitlebarDoubleClickMonitorIfNeeded() {
        guard !monitorInstalled else { return }
        monitorInstalled = true

        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let closedWindow = note.object as? NSWindow else { return }
            let key = ObjectIdentifier(closedWindow)
            MainActor.assumeIsolated {
                _ = self?.savedFrames.removeValue(forKey: key)
            }
        }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard event.clickCount == 2,
                  let window = event.window,
                  window.canBecomeKey,
                  !(window is NSPanel) else {
                return event
            }

            let loc = event.locationInWindow
            let distanceFromTop = window.frame.height - loc.y
            guard distanceFromTop >= 0 && distanceFromTop <= 42 else {
                return event
            }

            // Never hijack double-clicks on traffic lights
            for btnType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                if let btn = window.standardWindowButton(btnType) {
                    let ptInBtn = btn.convert(loc, from: nil)
                    if btn.bounds.contains(ptInBtn) {
                        return event
                    }
                }
            }

            if let themeFrame = window.contentView?.superview,
               let hit = themeFrame.hitTest(loc) {
                if hit is NSControl || hit is NSTextView || hit is NSTextField {
                    return event
                }
                let className = NSStringFromClass(type(of: hit))
                if hit is TopBarDoubleClickDragView.TopBarInteractiveNSView
                    || className.contains("Titlebar")
                    || className.contains("ThemeFrame") {
                    WindowMaximizeTracker.shared.toggleMaximize(window: window)
                    return nil
                }
            }
            return event
        }
    }

    func toggleMaximize(window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let key = ObjectIdentifier(window)

        let isAlreadyMaximized =
            abs(window.frame.width - visible.width) < 18 &&
            abs(window.frame.height - visible.height) < 28 &&
            abs(window.frame.minX - visible.minX) < 18

        if isAlreadyMaximized {
            let restoreFrame: NSRect
            if let saved = savedFrames[key] {
                restoreFrame = saved
            } else {
                let w: CGFloat = min(1240, visible.width - 80)
                let h: CGFloat = min(800, visible.height - 60)
                restoreFrame = NSRect(
                    x: visible.midX - w / 2,
                    y: visible.midY - h / 2,
                    width: w,
                    height: h
                )
            }
            window.setFrame(restoreFrame, display: true, animate: true)
        } else {
            savedFrames[key] = window.frame
            window.setFrame(visible, display: true, animate: true)
        }
    }
}

// MARK: - Unified Full-Size Content Window Chrome Configurator (Antigravity Single Titlebar)

struct WindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowChromeHostView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let host = nsView as? WindowChromeHostView {
            host.configureWindowIfNeeded()
        }
    }

    final class WindowChromeHostView: NSView {
        private var configuredWindowID: ObjectIdentifier?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindowIfNeeded()
        }

        func configureWindowIfNeeded() {
            guard let window else { return }
            let wid = ObjectIdentifier(window)
            guard configuredWindowID != wid else { return }
            configuredWindowID = wid

            WindowMaximizeTracker.shared.installTitlebarDoubleClickMonitorIfNeeded()

            window.styleMask.insert(.fullSizeContentView)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.toolbar = nil
            window.isMovableByWindowBackground = false
            window.backgroundColor = DeskTheme.windowBackgroundNSColor

            if !window.styleMask.contains(.fullScreen) {
                for btnType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    if let btn = window.standardWindowButton(btnType) {
                        btn.isHidden = false
                        btn.isEnabled = true
                    }
                }
            }
        }
    }
}

// MARK: - Top Bar Double-Click Maximize & Window Drag Surface

struct TopBarDoubleClickDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TopBarInteractiveNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class TopBarInteractiveNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let win = window else { return }
            if event.clickCount == 2 {
                Task { @MainActor in
                    WindowMaximizeTracker.shared.toggleMaximize(window: win)
                }
                return
            }
            win.performDrag(with: event)
        }
    }
}
