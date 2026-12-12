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
        guard UserDefaults.standard.bool(forKey: Self.resetOnQuitKey),
              let model = Self.model, model.isSimulating, model.isSelectedDeviceConnected else { return .terminateNow }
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
