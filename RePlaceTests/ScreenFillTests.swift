import AppKit
import Testing
@testable import RePlace

@MainActor
struct ScreenFillTests {
    @Test func itCoversTheScreenAndRestoresTheWindow() throws {
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 900, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close() }
        let before = window.frame
        let screen = try #require(window.screen)
        let fill = ScreenFill()
        fill.attach(to: window)

        window.standardWindowButton(.zoomButton)?.performClick(nil)
        #expect(fill.isActive && NSApp.presentationOptions.contains(.autoHideDock))
        #expect(window.frame.width == screen.frame.width && window.frame.minY == screen.frame.minY)
        #expect(window.frame.height >= screen.frame.height - max(screen.safeAreaInsets.top + 2, 0))

        fill.toggle()
        #expect(!fill.isActive && NSApp.presentationOptions.isEmpty && window.frame == before)
    }
}
