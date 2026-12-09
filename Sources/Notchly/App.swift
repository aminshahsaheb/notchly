import SwiftUI
import AppKit
import ServiceManagement

/// Single source of truth for every default value (used by views and the controller).
enum Defaults {
    static let openWidth = 620.0
    static let openHeight = 244.0
    static let minWidth = 600.0
    static let minHeight = 244.0
    static let hoverDelay = 0.10
    static let closeDelay = 0.30
    static let haptics = true
    static let motion = "smooth"
    static let tab = "home"
    static let apps = "com.apple.finder,com.apple.Safari,com.apple.mail,com.apple.MobileSMS,com.apple.iCal,com.apple.Notes,com.apple.reminders,com.apple.Music,com.apple.Photos,com.apple.Maps,com.apple.AppStore,com.apple.systempreferences"
    static let peek = true
    static let surface = "glass"          // "glass" (frosted, like Control Center) or "obsidian" (pure black)
    static let musicWings = true
    static let modules = "home,timer,shelf,clipboard"   // the pages that are switched on (add "system" for the monitor)
    static let smartRim = true
    static let privacyDots = true
    static let clipboard = false
    static let keys = ["openWidth", "openHeight", "hoverDelay", "closeDelay", "haptics", "motion", "tab", "apps", "peek", "clipboard", "surface", "musicWings", "modules", "smartRim", "privacyDots"]
}

@main
struct NotchlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var updater = Updater.shared

    var body: some Scene {
        MenuBarExtra("Notchly", systemImage: updater.isUpdateAvailable ? "arrow.down.circle.fill" : "rectangle.topthird.inset.filled") {
            if updater.isUpdateAvailable, let v = updater.latestVersion {
                Button("Update to \(v)…") { SettingsWindow.show() }
                Divider()
            }
            Button("Settings…") { SettingsWindow.show() }.keyboardShortcut(",")
            Button("Check for Updates…") {
                SettingsWindow.show()
                Task { await updater.check(userInitiated: true) }
            }
            Divider()
            Button("Quit Notchly") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = NotchController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        ClipboardStore.shared.start()
        let first = !UserDefaults.standard.bool(forKey: "didFirstRun")
        if first {
            UserDefaults.standard.set(true, forKey: "didFirstRun")
            try? SMAppService.mainApp.register()   // launch at login by default
        }
        controller.start(greet: first)
        Updater.shared.start()
    }
}

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Notchly Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
