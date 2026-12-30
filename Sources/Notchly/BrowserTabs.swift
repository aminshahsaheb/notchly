import AppKit
import SwiftUI

/// Finds out which page in a browser is (probably) the one making sound, so the island can say "YouTube" or
/// "SoundCloud" and show the page's title instead of just "Google Chrome".
///
/// Browsers do not say which tab is playing, so this is a best guess: the active tab if it is a known media
/// site, otherwise the first tab that is one. It needs the Automation permission for that browser, which is
/// never requested behind the user's back: the hero tile offers a "Show the page" button instead.
enum BrowserTabs {
    struct Browser {
        let bundleID: String
        let scriptName: String        // the name AppleScript knows it by
        let safari: Bool
    }

    static let browsers: [String: Browser] = {
        let list = [
            Browser(bundleID: "com.google.Chrome", scriptName: "Google Chrome", safari: false),
            Browser(bundleID: "com.google.Chrome.canary", scriptName: "Google Chrome Canary", safari: false),
            Browser(bundleID: "com.brave.Browser", scriptName: "Brave Browser", safari: false),
            Browser(bundleID: "com.microsoft.edgemac", scriptName: "Microsoft Edge", safari: false),
            Browser(bundleID: "com.vivaldi.Vivaldi", scriptName: "Vivaldi", safari: false),
            Browser(bundleID: "org.chromium.Chromium", scriptName: "Chromium", safari: false),
            Browser(bundleID: "company.thebrowser.Browser", scriptName: "Arc", safari: false),
            Browser(bundleID: "com.apple.Safari", scriptName: "Safari", safari: true)
        ]
        return Dictionary(uniqueKeysWithValues: list.map { ($0.bundleID, $0) })
    }()

    struct Page {
        let title: String
        let site: String
        let symbol: String
        let rgb: (Double, Double, Double)
    }

    /// The address of the page: the name people know the site by, a symbol and the site's colour (a badge is
    /// drawn from them; no logos are copied and nothing is fetched from the internet). Longer hosts first.
    private static let sites: [(host: String, name: String, symbol: String, rgb: (Double, Double, Double))] = [
        ("music.youtube.com", "YouTube Music", "music.note", (0.93, 0.13, 0.13)),
        ("youtube.com", "YouTube", "play.fill", (0.93, 0.13, 0.13)),
        ("youtu.be", "YouTube", "play.fill", (0.93, 0.13, 0.13)),
        ("soundcloud.com", "SoundCloud", "waveform", (1.00, 0.33, 0.00)),
        ("open.spotify.com", "Spotify", "music.note", (0.11, 0.73, 0.33)),
        ("music.apple.com", "Apple Music", "music.note", (0.98, 0.25, 0.35)),
        ("deezer.com", "Deezer", "waveform", (0.55, 0.27, 0.95)),
        ("tidal.com", "Tidal", "waveform", (0.20, 0.20, 0.23)),
        ("bandcamp.com", "Bandcamp", "music.note", (0.38, 0.60, 0.70)),
        ("anghami.com", "Anghami", "music.note", (0.55, 0.20, 0.85)),
        ("twitch.tv", "Twitch", "tv", (0.57, 0.27, 1.00)),
        ("netflix.com", "Netflix", "play.fill", (0.90, 0.04, 0.08)),
        ("primevideo.com", "Prime Video", "play.fill", (0.00, 0.66, 0.94)),
        ("vimeo.com", "Vimeo", "play.fill", (0.10, 0.70, 0.90)),
        ("aparat.com", "Aparat", "play.fill", (0.93, 0.10, 0.35)),
        ("radiojavan.com", "Radio Javan", "music.note", (0.85, 0.15, 0.20)),
        ("namava.ir", "Namava", "play.fill", (0.97, 0.55, 0.10)),
        ("filimo.com", "Filimo", "play.fill", (0.00, 0.70, 0.45))
    ]

    static func playingPage(in browser: Browser) async -> Page? {
        guard await Automation.allowed(browser.bundleID, ask: false) else { return nil }
        let run = await NowPlayingModel.osascriptDetailed(script(for: browser))
        guard run.status == 0 else { return nil }

        var active: (title: String, url: String)?
        var tabs: [(title: String, url: String)] = []
        for line in run.output.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            if parts.count == 3, parts[0] == "ACTIVE" {
                active = (parts[1], parts[2])
            } else if parts.count >= 2 {
                tabs.append((parts[0], parts[1]))
            }
        }
        if let active, let page = page(title: active.title, url: active.url) { return page }
        for tab in tabs { if let page = page(title: tab.title, url: tab.url) { return page } }
        return nil
    }

    private static func page(title: String, url: String) -> Page? {
        guard let host = URL(string: url)?.host?.lowercased() else { return nil }
        guard let site = sites.first(where: { host == $0.host || host.hasSuffix("." + $0.host) }) else { return nil }
        return Page(title: clean(title), site: site.name, symbol: site.symbol, rgb: site.rgb)
    }

    /// "(3) Song - Artist - YouTube" becomes "Song - Artist".
    static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("("), let close = s.firstIndex(of: ")"),
           s[s.index(after: s.startIndex)..<close].allSatisfy({ $0.isNumber }) {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        if s.hasPrefix("Stream ") { s = String(s.dropFirst(7)) }
        let suffixes = [" | Listen online for free on SoundCloud", " - YouTube Music", " - YouTube", " | SoundCloud",
                        " on SoundCloud", " - Twitch", " | Netflix", " | Bandcamp", " - Spotify", " | Spotify"]
        for suffix in suffixes where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
            break
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? raw : s
    }

    /// One line per tab: title, a tab character, address. The first line is the active tab, marked ACTIVE.
    /// The characters are made with `ASCII character` OUTSIDE the tell block: inside a browser's tell block the
    /// word `tab` means the class "tab", not the tab character, and the script fails.
    private static func script(for browser: Browser) -> String {
        if browser.safari {
            return """
            set tabChar to ASCII character 9
            set lineEnd to ASCII character 10
            tell application "Safari"
                set out to ""
                try
                    set out to "ACTIVE" & tabChar & (name of current tab of front window) & tabChar & (URL of current tab of front window) & lineEnd
                end try
                repeat with w in windows
                    repeat with t in tabs of w
                        try
                            set out to out & (name of t) & tabChar & (URL of t) & lineEnd
                        end try
                    end repeat
                end repeat
                return out
            end tell
            """
        }
        return """
        set tabChar to ASCII character 9
        set lineEnd to ASCII character 10
        tell application "\(browser.scriptName)"
            set out to ""
            try
                set out to "ACTIVE" & tabChar & (title of active tab of front window) & tabChar & (URL of active tab of front window) & lineEnd
            end try
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set out to out & (title of t) & tabChar & (URL of t) & lineEnd
                    end try
                end repeat
            end repeat
            return out
        end tell
        """
    }

    /// What the lookup does with each running browser, in plain words, for the Settings button.
    static func diagnose() async -> String {
        var lines: [String] = []
        for browser in browsers.values.sorted(by: { $0.scriptName < $1.scriptName }) {
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty else { continue }
            let status = Automation.status(browser.bundleID, ask: false)
            guard status == 0 else {
                lines.append("\(browser.scriptName): Automation is not allowed (\(status))")
                continue
            }
            let run = await NowPlayingModel.osascriptDetailed(script(for: browser))
            let tabLines = run.output.split(separator: "\n").count
            let found = await playingPage(in: browser)
            var pageText = "no known media page found"
            if let found { pageText = "\(found.site): \(found.title)" }
            var line = "\(browser.scriptName): script status \(run.status), \(tabLines) lines read, \(pageText)"
            if run.status != 0 { line += "  ERROR: " + String(run.error.prefix(200)) }
            lines.append(line)
        }
        return lines.isEmpty ? "No supported browser is running." : lines.joined(separator: "\n")
    }
}

/// A rounded badge in a site's colour with a symbol, and the browser's own small icon in the corner.
struct SiteBadge: View {
    let symbol: String
    let color: Color
    let browser: NSImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                Image(systemName: symbol)
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 112, height: 112)
            if let browser {
                Image(nsImage: browser)
                    .resizable()
                    .frame(width: 46, height: 46)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            }
        }
        .frame(width: 128, height: 128)
    }
}

@MainActor
enum SiteBadgeRenderer {
    static func image(symbol: String, rgb: (Double, Double, Double), browserIcon: NSImage?) -> NSImage? {
        let renderer = ImageRenderer(content: SiteBadge(symbol: symbol,
                                                        color: Color(red: rgb.0, green: rgb.1, blue: rgb.2),
                                                        browser: browserIcon))
        renderer.scale = 2
        return renderer.nsImage
    }
}
