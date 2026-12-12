import AppKit
import UserNotifications

/// What SwiftUI has no way to express: notifications in front, quitting and the Dock icon.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The model of the running app, set by the window; needed to end the simulation on quit.
    static var model: AppModel?
    /// The setting "Reset the simulation when quitting".
    static let resetOnQuitKey = "resetOnQuit"

    private var appearanceObservation: NSKeyValueObservation?

    /// Show the banner even while RePlace. is in front: the user may be looking at the map.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    /// If the user asked for it, the simulation is ended before the app quits, so the iPhone does not
    /// keep a fake location without anything to end it.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, model.isSimulating, model.isSelectedDeviceConnected else { return .terminateNow }
        guard UserDefaults.standard.bool(forKey: Self.resetOnQuitKey) else {
            guard model.isMoving else { return .terminateNow }
            // The position stays, but the iPhone must not keep reporting the speed of the route.
            // A stalled connection does not hold up quitting for long.
            var hasReplied = false
            func quit() {
                guard !hasReplied else { return }
                hasReplied = true
                sender.reply(toApplicationShouldTerminate: true)
            }
            Task { @MainActor in
                await model.pauseRoute()
                await model.standStill()
                quit()
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                quit()
            }
            return .terminateLater
        }
        Task { @MainActor in
            await model.reset()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        AppIcon.apply()
        // The Dock icon does not follow light/dark mode by itself when it is set from code.
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { _, _ in
            Task { @MainActor in AppIcon.apply() }
        }
    }
}
