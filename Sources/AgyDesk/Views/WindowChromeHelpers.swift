import AppKit
import SwiftUI

// MARK: - Window Maximize / Horizontal Fullscreen Helper

@MainActor
final class WindowMaximizeTracker {
    static let shared = WindowMaximizeTracker()
    private var savedFrames: [ObjectIdentifier: NSRect] = [:]

    func toggleMaximize(window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let key = ObjectIdentifier(window)

        let isAlreadyMaximized =
            abs(window.frame.width - visible.width) < 16 &&
            abs(window.frame.height - visible.height) < 24 &&
            abs(window.frame.minX - visible.minX) < 16

        if isAlreadyMaximized {
            let restoreFrame: NSRect
            if let saved = savedFrames[key] {
                restoreFrame = saved
            } else {
                let w: CGFloat = min(1180, visible.width - 80)
                let h: CGFloat = min(780, visible.height - 60)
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

// MARK: - Window Chrome Configurator (Keep All 3 Traffic Light Buttons)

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
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindowIfNeeded()
        }

        func configureWindowIfNeeded() {
            guard let window else { return }
            // Keep all three standard top-left traffic light buttons visible & enabled
            for btnType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                if let btn = window.standardWindowButton(btnType) {
                    btn.isHidden = false
                    btn.isEnabled = true
                }
            }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = false
        }
    }
}

// MARK: - Top Bar Double-Click Horizontal Fullscreen & Window Drag Area

struct TopBarDoubleClickDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TopBarInteractiveNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class TopBarInteractiveNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                if let win = window {
                    Task { @MainActor in
                        WindowMaximizeTracker.shared.toggleMaximize(window: win)
                    }
                }
                return
            }
            window?.performDrag(with: event)
        }
    }
}
