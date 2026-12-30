import AppKit
import ApplicationServices
import Darwin

/// The permissions the transport buttons can need, asked for properly. Until now a refused permission made
/// the buttons do nothing at all, silently.

/// Control of Music and Spotify goes through Apple events ("Automation" in Privacy & Security).
enum Automation {
    private typealias DetermineFn = @convention(c) (UnsafeRawPointer?, UInt32, UInt32, UInt8) -> Int32

    /// `AEDeterminePermissionToAutomateTarget`, looked up by name at run time like the other system calls
    /// whose headers are not visible to Swift on every SDK.
    private static let determine: DetermineFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let symbol = dlsym(handle, "AEDeterminePermissionToAutomateTarget") else { return nil }
        return unsafeBitCast(symbol, to: DetermineFn.self)
    }()

    /// 0 means allowed; -1743 refused; -1744 not asked yet; -600 the app is not running.
    static func status(_ bundleID: String, ask: Bool) -> Int32 {
        guard let determine else { return 0 }                  // can't ask: let the Apple event decide
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return -600 }
        return determine(UnsafeRawPointer(descriptor), 0x2A2A2A2A, 0x2A2A2A2A, ask ? 1 : 0)   // '****', '****'
    }

    /// With `ask`, macOS shows its "Notchly wants to control Music" prompt the first time and this waits for
    /// the answer, so it runs off the main thread.
    static func allowed(_ bundleID: String, ask: Bool) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: status(bundleID, ask: ask) == 0)
            }
        }
    }
}

/// Sending the system media keys to other apps (a browser tab, a video) needs Accessibility.
enum Accessibility {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func ask() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary)
    }

    /// After an update an entry that looks switched on in System Settings can be stale (macOS ties it to the app's
    /// signature), and `trusted` stays false. Clearing Notchly's entry and asking again is the reliable cure:
    /// switch it on in the list that opens, then quit and reopen Notchly.
    static func resetAndAsk() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "com.notchly.app"]
        try? process.run()
        process.waitUntilExit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Accessibility.ask() }
    }
}

enum PrivacyPane {
    case automation, accessibility

    func open() {
        let name = self == .automation ? "Privacy_Automation" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") {
            NSWorkspace.shared.open(url)
        }
    }
}


/// A plain-text account of which permissions Notchly has, for Settings.
enum PermissionReport {
    static func text() -> String {
        func word(_ status: Int32) -> String {
            switch status {
            case 0: return "allowed"
            case -1743: return "REFUSED (remove Notchly from the list in System Settings, add it again)"
            case -1744: return "not asked yet"
            case -600: return "app is not running"
            default: return "unknown (\(status))"
            }
        }
        var lines = ["Accessibility (play, previous, next for other apps): "
                     + (Accessibility.trusted ? "allowed" : "NOT allowed (if it looks switched on, remove Notchly from the list, add it again, then relaunch Notchly)")]
        for (name, id) in [("Music", "com.apple.Music"), ("Spotify", "com.spotify.client"),
                           ("Chrome", "com.google.Chrome"), ("Safari", "com.apple.Safari")] {
            lines.append("Automation, \(name): " + word(Automation.status(id, ask: false)))
        }
        return lines.joined(separator: "\n")
    }
}
