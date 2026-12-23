import AppKit
import SwiftUI
import CoreImage

/// What is playing, in Apple Music or Spotify.
///
/// Metadata arrives instantly and needs no permission: both apps broadcast a distributed notification on
/// every change. Artwork, the playback position and the transport commands use AppleScript, which asks
/// for permission once (Automation). If you decline, the island still shows title and artist, and the
/// buttons fall back to the system media keys.
@MainActor
final class NowPlayingModel: ObservableObject {
    static let shared = NowPlayingModel()

    enum Source: String {
        case music, spotify
        case system                       // any other app that is making sound (found by AudioWatcher)
        var appName: String {
            switch self {
            case .music: return "Music"
            case .spotify: return "Spotify"
            case .system: return ""
            }
        }
    }

    struct Track: Equatable {
        var title: String
        var artist: String
        var album: String
        var source: Source
        var duration: Double          // seconds, 0 when unknown
        var bundleID: String = ""    // set for `.system` tracks: the app that is making the sound
    }

    /// Why the transport buttons did nothing; the hero tile shows it with a way to fix it.
    enum ControlIssue: Equatable {
        case automation(app: String)         // macOS refused to let Notchly control Music / Spotify
        case accessibility                   // posting media keys to other apps needs Accessibility
    }
    @Published private(set) var issue: ControlIssue?

    @Published private(set) var track: Track? {
        didSet { if track == nil || track?.source == .system { expanded = false } }
    }
    /// The expanded player (large cover, seek bar, volume) replaces the home page's tiles while this is true.
    @Published var expanded = false
    @Published private(set) var volume: Double = 0.5
    /// True when a browser is the source but Notchly may not yet read its tab titles (the tile offers a button).
    @Published private(set) var needsBrowserAccess = false
    private var detailTask: Task<Void, Never>?
    private var badgeKey = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = DS.rose
    @Published private(set) var hasPosition = false

    /// Set by the controller: the position is only polled while the island is open.
    var isOpen = false {
        didSet {
            if oldValue != isOpen { updatePolling() }
            if !isOpen { expanded = false }
        }
    }

    /// Called when a different track starts (the island's edge light flashes).
    var onTrackChange: (() -> Void)?

    private var basePosition: Double = 0
    private var baseDate = Date()
    private var observers: [NSObjectProtocol] = []
    private var pollTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        let sources: [(String, Source)] = [
            ("com.apple.Music.playerInfo", .music),
            ("com.spotify.client.PlaybackStateChanged", .spotify)
        ]
        for (name, source) in sources {
            let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo
                MainActor.assumeIsolated { self?.handle(info, source: source) }
            }
            observers.append(token)
        }
    }

    // MARK: Events

    private func handle(_ info: [AnyHashable: Any]?, source: Source) {
        guard let info else { return }
        let playerState = (info["Player State"] as? String) ?? ""
        switch playerState {
        case "Playing", "Paused":
            let title = (info["Name"] as? String) ?? ""
            guard !title.isEmpty else { return }
            let rawDuration = (info["Total Time"] as? NSNumber)?.doubleValue
                ?? (info["Duration"] as? NSNumber)?.doubleValue ?? 0
            let new = Track(title: title,
                            artist: (info["Artist"] as? String) ?? "",
                            album: (info["Album"] as? String) ?? "",
                            source: source,
                            duration: rawDuration / 1000)          // both apps report milliseconds
            let changed = track?.title != new.title || track?.artist != new.artist || track?.source != new.source

            if playerState == "Paused", isPlaying { setPosition(livePosition(at: Date())) }   // freeze the bar
            track = new
            isPlaying = (playerState == "Playing")
            if let position = (info["Playback Position"] as? NSNumber)?.doubleValue {
                setPosition(position)                                                        // Spotify tells us
            } else if changed {
                basePosition = 0
                baseDate = Date()
                hasPosition = false                                                          // Music: polled later
            }
            if changed { loadArtwork(for: new); onTrackChange?() }
            updatePolling()
        case "Stopped":
            if track?.source == source {
                track = nil
                artwork = nil
                isPlaying = false
                hasPosition = false
                updatePolling()
            }
        default:
            break
        }
    }

    private func setPosition(_ seconds: Double) {
        basePosition = max(0, seconds)
        baseDate = Date()
        if !hasPosition { hasPosition = true }
    }

    /// The playback position, extrapolated between polls so the bar moves smoothly.
    func livePosition(at date: Date) -> Double {
        let p = isPlaying ? basePosition + date.timeIntervalSince(baseDate) : basePosition
        let d = track?.duration ?? 0
        return d > 0 ? min(p, d) : p
    }

    // MARK: Polling and artwork

    private func updatePolling() {
        pollTask?.cancel()
        guard isOpen, isPlaying, let source = track?.source, source != .system else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                if let position = await Self.position(for: source) { self?.setPosition(position) }
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private func loadArtwork(for t: Track) {
        artworkTask?.cancel()
        artwork = nil
        artworkTask = Task { [weak self] in
            let image = await Self.fetchArtwork(source: t.source)
            guard !Task.isCancelled, let self, self.track?.title == t.title else { return }
            self.artwork = image
            if let image { self.accent = Self.accentColor(of: image) }
        }
    }

    // MARK: Any app that makes sound

    /// Called by AudioWatcher while some app other than Music and Spotify is outputting audio. It becomes
    /// the "track": the app's icon is the artwork, its name the title. A real Music or Spotify track that is
    /// playing is never replaced.
    func setSystemAudio(bundleID: String) {
        if let t = track, t.source != .system, isPlaying { return }
        guard let app = AppCatalog.shared.entry(for: bundleID) else { return }
        if let t = track, t.source == .system, t.bundleID == bundleID, isPlaying { return }
        artworkTask?.cancel()
        track = Track(title: app.name, artist: "Playing audio", album: "", source: .system, duration: 0, bundleID: bundleID)
        artwork = app.icon
        accent = Self.accentColor(of: app.icon)
        hasPosition = false
        isPlaying = true
        updatePolling()
        onTrackChange?()
        needsBrowserAccess = false
        badgeKey = ""
        startDetailLookup(bundleID: bundleID, appName: app.name)
    }

    /// For a browser: the title and site of the page that is probably playing, instead of just the browser's name.
    private func startDetailLookup(bundleID: String, appName: String) {
        detailTask?.cancel()
        guard let browser = BrowserTabs.browsers[bundleID] else { return }
        detailTask = Task { [weak self] in
            guard await Automation.allowed(bundleID, ask: false) else { self?.needsBrowserAccess = true; return }
            while !Task.isCancelled {
                guard let self, self.track?.source == .system, self.track?.bundleID == bundleID else { return }
                if let page = await BrowserTabs.playingPage(in: browser) {
                    var badge: NSImage?
                    var tint: Color?
                    let key = "\(page.site)|\(bundleID)"
                    if key != self.badgeKey {                      // draw the badge once per site, not every few seconds
                        self.badgeKey = key
                        badge = SiteBadgeRenderer.image(symbol: page.symbol, rgb: page.rgb,
                                                        browserIcon: AppCatalog.shared.entry(for: bundleID)?.icon)
                        tint = Color(red: page.rgb.0, green: page.rgb.1, blue: page.rgb.2)
                    }
                    self.applySystemDetail(title: page.title, subtitle: "\(page.site) \u{00B7} \(appName)", badge: badge, tint: tint)
                }
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    private func applySystemDetail(title: String, subtitle: String, badge: NSImage?, tint: Color?) {
        guard var t = track, t.source == .system else { return }
        if t.title != title || t.artist != subtitle {
            t.title = title
            t.artist = subtitle
            track = t
        }
        if let badge { artwork = badge }
        if let tint { accent = tint }
    }

    /// The "Show the page" button: asks macOS for permission to read this browser's tab titles.
    func requestBrowserAccess() {
        guard let t = track, t.source == .system, let browser = BrowserTabs.browsers[t.bundleID] else { return }
        let name = AppCatalog.shared.entry(for: t.bundleID)?.name ?? browser.scriptName
        Task {
            if await Automation.allowed(browser.bundleID, ask: true) {
                needsBrowserAccess = false
                startDetailLookup(bundleID: browser.bundleID, appName: name)
            } else {
                issue = .automation(app: browser.scriptName)
            }
        }
    }

    func clearSystemAudio() {
        guard track?.source == .system else { return }
        detailTask?.cancel()
        needsBrowserAccess = false
        track = nil
        artwork = nil
        isPlaying = false
        hasPosition = false
        updatePolling()
    }

    // MARK: The expanded player

    func collapse() {
        withAnimation(.spring(duration: 0.45, bounce: 0.18)) { expanded = false }
    }

    /// Jumps to a place in the song (Music and Spotify).
    func seek(to seconds: Double) {
        guard let source = track?.source, source != .system else { return }
        let target = max(0, min(seconds, track?.duration ?? seconds))
        setPosition(target)                                   // the bar moves at once
        let bundleID = source == .music ? "com.apple.Music" : "com.spotify.client"
        Task {
            guard await Automation.allowed(bundleID, ask: true) else { issue = .automation(app: source.appName); return }
            _ = await Self.osascriptDetailed("tell application \"\(source.appName)\" to set player position to \(target)")
        }
    }

    /// Reads the player's own volume (not the Mac's) when the expanded player opens.
    func refreshVolume() {
        guard let source = track?.source, source != .system else { return }
        Task {
            let run = await Self.osascriptDetailed("tell application \"\(source.appName)\" to get sound volume")
            guard run.status == 0, let level = Double(run.output.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            volume = min(1, max(0, level / 100))
        }
    }

    func setVolume(_ value: Double) {
        guard let source = track?.source, source != .system else { return }
        volume = min(1, max(0, value))
        let level = Int((volume * 100).rounded())
        Task { _ = await Self.osascriptDetailed("tell application \"\(source.appName)\" to set sound volume to \(level)") }
    }

    // MARK: Commands

    enum Command: String {
        case playPause = "playpause"
        case next = "next track"
        case previous = "previous track"
    }

    /// Music and Spotify are controlled directly (Apple events, which need the Automation permission);
    /// anything else only through the system media keys (which need Accessibility). A refused permission
    /// is shown in the hero tile instead of failing silently.
    func send(_ key: MediaKey) {
        issue = nil
        guard let source = track?.source, source != .system else {
            if Accessibility.trusted { MediaKey.send(key) } else { issue = .accessibility; Accessibility.ask() }
            return
        }
        let command: Command = key == .playPause ? .playPause : (key == .next ? .next : .previous)
        let bundleID = source == .music ? "com.apple.Music" : "com.spotify.client"
        Task {
            // Ask macOS first: the first time this shows the "control Music?" prompt, afterwards it tells
            // us right away when the answer was no.
            guard await Automation.allowed(bundleID, ask: true) else { issue = .automation(app: source.appName); return }
            let run = await Self.osascriptDetailed("tell application \"\(source.appName)\" to \(command.rawValue)")
            if run.status == 0 {
                if key == .playPause { isPlaying.toggle() }                    // the app's notification confirms it
            } else if run.error.contains("-1743") {
                issue = .automation(app: source.appName)
            } else if Accessibility.trusted {
                MediaKey.send(key)
            }
        }
    }

    // MARK: AppleScript (off the main thread)

    /// Like `osascript`, but also returns the exit status and the error text (to recognise a refused permission).
    nonisolated static func osascriptDetailed(_ source: String) async -> (status: Int32, output: String, error: String) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(status: Int32, output: String, error: String), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do { try process.run() } catch { continuation.resume(returning: (-1, "", "\(error)")); return }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus,
                                                String(decoding: outData, as: UTF8.self),
                                                String(decoding: errData, as: UTF8.self)))
            }
        }
    }

    nonisolated static func osascript(_ source: String) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]
                let out = Pipe()
                process.standardOutput = out
                process.standardError = Pipe()
                do { try process.run() } catch { continuation.resume(returning: nil); return }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { continuation.resume(returning: nil); return }
                continuation.resume(returning: String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    nonisolated static func position(for source: Source) async -> Double? {
        let script = "if application \"\(source.appName)\" is running then tell application \"\(source.appName)\" to return player position as string"
        guard let text = await osascript(script) else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: "."))      // some locales print a comma
    }

    nonisolated static func fetchArtwork(source: Source) async -> NSImage? {
        switch source {
        case .spotify:
            let script = "if application \"Spotify\" is running then tell application \"Spotify\" to return artwork url of current track"
            guard let text = await osascript(script),
                  let url = URL(string: text), url.scheme?.hasPrefix("http") == true,
                  let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
            return NSImage(data: data)
        case .system:
            return nil
        case .music:
            let path = NSTemporaryDirectory() + "notchly-artwork"
            let script = """
            if application "Music" is running then
              tell application "Music"
                try
                  set artData to data of artwork 1 of current track
                  set f to open for access POSIX file "\(path)" with write permission
                  set eof f to 0
                  write artData to f
                  close access f
                  return "ok"
                on error
                  try
                    close access POSIX file "\(path)"
                  end try
                  return "error"
                end try
              end tell
            end if
            return "none"
            """
            guard await osascript(script) == "ok" else { return nil }
            return NSImage(contentsOfFile: path)
        }
    }

    /// A vivid colour taken from the artwork (average, then a little more saturation).
    nonisolated static func accentColor(of image: NSImage) -> Color {
        guard let tiff = image.tiffRepresentation, let input = CIImage(data: tiff),
              let filter = CIFilter(name: "CIAreaAverage",
                                    parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]),
              let output = filter.outputImage else { return DS.rose }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let color = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                            blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(min(1, s * 1.25 + 0.1)), brightness: Double(max(0.75, b)))
    }
}
