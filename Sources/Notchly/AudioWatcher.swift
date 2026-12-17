import AppKit
import CoreAudio
import Darwin

/// Finds out which app is making sound right now, whatever it is (a browser tab, a video player, a call).
///
/// Apple Music and Spotify already tell the island everything (title, artwork, position). For every other
/// app macOS offers no public "now playing" information, but CoreAudio does list which processes are
/// outputting audio, with no permission needed. So the island can show that app's icon and a live waveform
/// beside the notch, name it in the hero tile, and drive it with the media keys, exactly like a real
/// track, just without a song title. Needs macOS 14.2 or newer (older systems simply never see it).
@MainActor
final class AudioWatcher {
    static let shared = AudioWatcher()

    private var timer: Timer?
    private var candidate: String?
    private var current: String?
    private var seen = 0
    private var missed = 0

    private init() {}

    private var interval: TimeInterval = 0

    func start() {
        guard timer == nil else { return }
        schedule(1.0)
    }

    /// Looks once a second while nothing plays and twice a second once something does (to confirm it quickly
    /// and to notice the end of playback).
    private func schedule(_ seconds: TimeInterval) {
        guard seconds != interval else { return }
        interval = seconds
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = seconds * 0.3
        timer = t
    }

    private func tick() {
        guard !PowerState.asleep else { return }
        let enabled = (UserDefaults.standard.object(forKey: "musicWings") as? Bool) ?? Defaults.musicWings
        let model = NowPlayingModel.shared
        guard enabled else {
            model.clearSystemAudio()
            seen = 0
            missed = 0
            schedule(4)
            return
        }
        let found = Self.activeOwners()
        let owners = found.owners
        guard !owners.isEmpty else {
            seen = 0
            missed += 1
            schedule(model.track?.source == .system ? 0.5 : 1.0)
            if missed >= 4 {                                   // a couple of seconds of silence: it stopped
                model.clearSystemAudio()
                current = nil
            }
            return
        }
        missed = 0
        schedule(0.5)
        // Keep what is shown while it still plays, unless something with stronger evidence (keeping the Mac awake)
        // has appeared: a silent stream must never hold the slot while a real video plays elsewhere.
        let pick: String
        if let current, owners.contains(current), found.strong.isEmpty || found.strong.contains(current) {
            pick = current
        } else {
            pick = owners[0]
        }
        if pick == candidate { seen += 1 } else { candidate = pick; seen = 1 }
        if seen >= 2 {                                         // sustained for about a second: not a beep
            current = pick
            model.setSystemAudio(bundleID: pick)
        }
    }

    // MARK: Which apps are outputting audio

    /// Apps that handle their own now-playing information.
    private static let handledElsewhere: Set<String> = ["com.apple.Music", "com.spotify.client"]

    /// System services that make short or background sounds.
    private static let ignoredPrefixes = [
        "com.apple.audio", "com.apple.coreaudio", "com.apple.systemsound", "com.apple.siri",
        "com.apple.assistant", "com.apple.speech", "com.apple.accessibility", "com.apple.voiceover",
        "com.apple.notificationcenter", "com.apple.usernotifications", "com.apple.controlcenter",
        "com.apple.dock", "com.apple.loginwindow", "com.apple.screencapture"
    ]

    // MARK: Apps the user hid

    static func ignoredSet() -> Set<String> {
        Set((UserDefaults.standard.string(forKey: "audioIgnored") ?? "").split(separator: ",").map(String.init))
    }

    /// "Don't show this app beside the notch" (the eye button on the hero tile).
    static func ignore(_ bundleID: String) {
        guard !bundleID.isEmpty else { return }
        var set = ignoredSet()
        set.insert(bundleID)
        UserDefaults.standard.set(set.sorted().joined(separator: ","), forKey: "audioIgnored")
        NowPlayingModel.shared.clearSystemAudio()
    }

    static func forgetIgnored() {
        UserDefaults.standard.removeObject(forKey: "audioIgnored")
        UserDefaults.standard.removeObject(forKey: "audioNeedsAssertion")
    }

    // MARK: Is it really playing?

    /// An open audio stream is not the same as playing: many players keep the stream open, writing silence,
    /// while a video is paused. A player that is really playing also tells macOS not to sleep (video players
    /// hold a "prevent display sleep" assertion, browsers and call apps a "prevent idle sleep" one) and lets
    /// go of it when paused. So an app counts as playing only while it makes sound AND holds such an assertion.
    ///
    /// IOKit's `IOPMCopyAssertionsByProcess` is looked up by name at run time: its header is not visible to
    /// Swift on every SDK, and a missing function must not stop the app from building or running.
    private typealias CopyAssertions = @convention(c) (UnsafeMutableRawPointer?) -> Int32
    private static let copyAssertions: CopyAssertions? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let symbol = dlsym(handle, "IOPMCopyAssertionsByProcess") else { return nil }
        return unsafeBitCast(symbol, to: CopyAssertions.self)
    }()

    /// nil when macOS does not offer the information (then sound alone decides).
    private static func ownersHoldingSleepAssertions() -> Set<String>? {
        guard let copy = copyAssertions else { return nil }
        var raw: Unmanaged<CFDictionary>?
        guard copy(&raw) == 0, let cf = raw?.takeRetainedValue() else { return nil }
        let dict = cf as NSDictionary
        if dict.count == 0 { return nil }                       // the system listed nothing: it told us nothing
        let wanted: Set<String> = ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep", "NoDisplaySleepAssertion",
                                   "NoIdleSleepAssertion", "PreventSystemSleep"]
        var owners = Set<String>()
        for (key, value) in dict {
            guard let pid = (key as? NSNumber)?.int32Value, let list = value as? [[String: Any]] else { continue }
            let holds = list.contains { wanted.contains(($0["AssertType"] as? String) ?? "") }
            if holds, let owner = ownerBundleID(pid: pid) { owners.insert(owner) }
        }
        return owners
    }

    /// The app that a process belongs to, from the process's file path (the outermost ".app" in it), so a
    /// browser's helper process resolves to the browser.
    private static func ownerBundleID(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        if path.contains("/WebKit.framework/") {
            return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty
                ? nil : "com.apple.Safari"
        }
        guard let range = path.range(of: ".app/") else { return nil }
        let appPath = String(path[..<range.upperBound].dropLast())
        return Bundle(path: appPath)?.bundleIdentifier
    }

    /// What the detection found: the apps making sound (the ones that also keep the Mac awake first: that is
    /// the strongest evidence) and which of them those are.
    struct Detection {
        var owners: [String] = []
        var strong: Set<String> = []
    }

    /// Apps whose sound comes from a process shared with other apps. Safari's pages play through WebKit's GPU
    /// process, which also serves Mail, Notes and every other app that shows web content, and which can hold a
    /// silent stream open. Sound alone proves nothing there: they must also keep the Mac awake while they play.
    private static let strictOwners: Set<String> = ["com.apple.Safari"]

    /// The apps that are really playing.
    static func activeOwners() -> Detection {
        guard #available(macOS 14.2, *) else { return Detection() }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return Detection() }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return Detection() }

        let myPID = ProcessInfo.processInfo.processIdentifier
        var owners: [String] = []
        for object in objects {
            guard let running = readUInt32(object, kAudioProcessPropertyIsRunningOutput), running != 0 else { continue }
            let pid = readUInt32(object, kAudioProcessPropertyPID).map { Int32(bitPattern: $0) } ?? 0
            if pid == myPID { continue }
            var raw = readString(object, kAudioProcessPropertyBundleID) ?? ""
            if raw.isEmpty, pid > 0 { raw = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "" }
            guard !raw.isEmpty else { continue }
            let lower = raw.lowercased()
            if ignoredPrefixes.contains(where: { lower.hasPrefix($0) }) { continue }
            let resolved = pid > 0 ? ownerBundleID(pid: pid) : nil
            guard let owner = resolved ?? owner(of: raw), !handledElsewhere.contains(owner) else { continue }
            if !owners.contains(owner) { owners.append(owner) }
        }
        guard !owners.isEmpty else { return Detection() }
        let hidden = ignoredSet()
        let awake = ownersHoldingSleepAssertions()               // nil: the system could not tell us
        var learned = learnedAssertionApps()
        var found = Detection()
        var soundOnly: [String] = []
        for owner in owners {
            if hidden.contains(owner) { continue }
            if awake?.contains(owner) == true {                   // making sound AND keeping the Mac awake: playing
                if !learned.contains(owner) { learned.insert(owner); saveLearnedAssertionApps(learned) }
                found.owners.append(owner)
                found.strong.insert(owner)
                continue
            }
            // No assertion: is sound alone enough?
            if let browser = BrowserTabs.browsers[owner], !browser.safari { soundOnly.append(owner); continue }   // Chrome and its relatives close the stream when a tab is paused
            guard awake != nil else { soundOnly.append(owner); continue }       // the system could not tell us
            if strictOwners.contains(owner) || learned.contains(owner) { continue }   // it must keep the Mac awake and does not: silent or paused
            soundOnly.append(owner)                               // an app that never keeps the Mac awake
        }
        found.owners += soundOnly
        return found
    }

    /// Players that keep an audio stream open while paused cannot be told from playing ones by sound alone.
    /// Apps that have been seen holding a keep-awake assertion while playing are required to hold one; apps
    /// that never do (some audio players) count as playing whenever they make sound.
    private static func learnedAssertionApps() -> Set<String> {
        Set((UserDefaults.standard.string(forKey: "audioNeedsAssertion") ?? "").split(separator: ",").map(String.init))
    }

    private static func saveLearnedAssertionApps(_ apps: Set<String>) {
        UserDefaults.standard.set(apps.sorted().joined(separator: ","), forKey: "audioNeedsAssertion")
    }

    /// What the detection sees right now, as plain text, for the Settings button that copies it.
    static func report() -> String {
        var lines = ["Notchly audio detection report", "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"]
        guard #available(macOS 14.2, *) else { return (lines + ["Needs macOS 14.2 or newer."]).joined(separator: "\n") }
        let enabled = (UserDefaults.standard.object(forKey: "musicWings") as? Bool) ?? Defaults.musicWings
        lines.append("setting \"show what is playing beside the notch\": \(enabled ? "on" : "OFF")")
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
            return (lines + ["Could not list the audio processes."]).joined(separator: "\n")
        }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else {
            return (lines + ["Could not read the audio processes."]).joined(separator: "\n")
        }
        lines.append("audio processes known to macOS: \(objects.count)")
        var sounding = 0
        for object in objects {
            guard let running = readUInt32(object, kAudioProcessPropertyIsRunningOutput), running != 0 else { continue }
            sounding += 1
            let pid = readUInt32(object, kAudioProcessPropertyPID).map { Int32(bitPattern: $0) } ?? 0
            let raw = readString(object, kAudioProcessPropertyBundleID) ?? "?"
            let resolved = pid > 0 ? ownerBundleID(pid: pid) : nil
            let owner = resolved ?? Self.owner(of: raw) ?? "none"
            lines.append("making sound: pid \(pid), \(raw), belongs to \(owner)")
        }
        if sounding == 0 { lines.append("nothing is making sound right now") }
        let awake = ownersHoldingSleepAssertions()
        lines.append("apps keeping the Mac awake: " + (awake.map { $0.isEmpty ? "(none)" : $0.sorted().joined(separator: ", ") } ?? "unavailable"))
        lines.append("apps that must keep it awake to count as playing: " + (learnedAssertionApps().sorted().joined(separator: ", ")))
        lines.append("hidden by you: " + ignoredSet().sorted().joined(separator: ", "))
        let found = activeOwners()
        lines.append("must keep the Mac awake to count (shared sound process): " + strictOwners.sorted().joined(separator: ", "))
        lines.append("result: " + found.owners.joined(separator: ", ") + "   (also keeping the Mac awake: " + found.strong.sorted().joined(separator: ", ") + ")")
        return lines.joined(separator: "\n")
    }

    /// Browsers and Electron apps play sound from helper processes ("com.google.Chrome.helper"); this walks
    /// back to the app you would recognise.
    private static func owner(of bundleID: String) -> String? {
        if bundleID.hasPrefix("com.apple.WebKit") {              // Safari's web content and GPU processes
            return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty
                ? nil : "com.apple.Safari"
        }
        var parts = bundleID.split(separator: ".").map(String.init)
        while parts.count >= 2 {
            let id = parts.joined(separator: ".")
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { return id }
            parts.removeLast()
        }
        return nil
    }
}

@available(macOS 14.2, *)
private func readUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var address = AudioObjectPropertyAddress(mSelector: selector,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
    return value
}

@available(macOS 14.2, *)
private func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(mSelector: selector,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
    return value.takeRetainedValue() as String
}
