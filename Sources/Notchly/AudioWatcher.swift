import AppKit
import CoreAudio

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

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let enabled = (UserDefaults.standard.object(forKey: "musicWings") as? Bool) ?? Defaults.musicWings
        let model = NowPlayingModel.shared
        guard enabled else {
            model.clearSystemAudio()
            seen = 0
            missed = 0
            return
        }
        let owners = Self.activeOwners()
        guard !owners.isEmpty else {
            seen = 0
            missed += 1
            if missed >= 4 {                                   // a couple of seconds of silence: it stopped
                model.clearSystemAudio()
                current = nil
            }
            return
        }
        missed = 0
        let pick = owners.first { $0 == current } ?? owners[0]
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

    /// Bundle identifiers of the apps that are making sound, in a stable order.
    static func activeOwners() -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }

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
            guard let owner = owner(of: raw), !handledElsewhere.contains(owner) else { continue }
            if !owners.contains(owner) { owners.append(owner) }
        }
        return owners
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
