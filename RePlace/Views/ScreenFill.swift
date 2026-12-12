import AppKit
import SwiftUI

/// Replaces the full-screen mode of macOS. In a full-screen Space the map of Apple Maps keeps
/// blocking the main thread for up to 0.13 s while it waits for the display, so buttons react late.
/// The same window in the normal Space does not have this problem. So the green button and ⌃⌘F
/// enlarge the window over the whole screen instead and hide the Dock and the menu bar.
@Observable
final class ScreenFill {
    static let shared = ScreenFill()

    /// Whether the window covers the screen right now.
    private(set) var isActive = false
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var frameBefore = NSRect.zero
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Takes over the green button of the main window.
    func attach(to window: NSWindow) {
        let button = window.standardWindowButton(.zoomButton)
        button?.target = self
        button?.action = #selector(toggleFromButton)
        guard self.window !== window else { return }
        end()
        self.window = window
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = [
            // Otherwise the next launch would begin with the large frame, or the Dock stay hidden.
            observe(NSApplication.willTerminateNotification, of: nil) { $0.end() },
            observe(NSWindow.willCloseNotification, of: window) { $0.end() },
            observe(NSApplication.didChangeScreenParametersNotification, of: nil) { $0.cover() },
        ]
    }

    private func observe(_ name: Notification.Name, of object: Any?,
                         _ action: @escaping @MainActor (ScreenFill) -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }

    @objc private func toggleFromButton() { toggle() }

    func toggle() {
        if isActive { end() } else { begin() }
    }

    private func begin() {
        guard let window, window.screen != nil else { return }
        frameBefore = window.frame
        isActive = true
        window.isMovable = false
        cover()
    }

    private func cover() {
        guard isActive, let window, let screen = window.screen else { return }
        // Next to a camera housing nothing but the menu bar can be shown, so it stays there.
        let hasHousing = screen.safeAreaInsets.top > 0
        NSApp.presentationOptions = hasHousing ? .autoHideDock : [.autoHideDock, .autoHideMenuBar]
        var frame = screen.frame
        if hasHousing { frame.size.height = screen.visibleFrame.maxY - frame.minY }
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func end() {
        guard isActive else { return }
        isActive = false
        NSApp.presentationOptions = []
        window?.isMovable = true
        window?.setFrame(frameBefore, display: true)
    }
}

/// Hands the window of a view to `ScreenFill`.
struct ScreenFillAttachment: NSViewRepresentable {
    final class AttachingView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { ScreenFill.shared.attach(to: window) }
        }
    }

    func makeNSView(context: Context) -> AttachingView { AttachingView() }
    func updateNSView(_ view: AttachingView, context: Context) {}
}
