import AppKit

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
    }

    /// The address of the page, to the name people know the site by. Longer hosts first.
    private static let sites: [(host: String, name: String)] = [
        ("music.youtube.com", "YouTube Music"), ("youtube.com", "YouTube"), ("youtu.be", "YouTube"),
        ("soundcloud.com", "SoundCloud"), ("open.spotify.com", "Spotify"), ("music.apple.com", "Apple Music"),
        ("deezer.com", "Deezer"), ("tidal.com", "Tidal"), ("bandcamp.com", "Bandcamp"), ("anghami.com", "Anghami"),
        ("twitch.tv", "Twitch"), ("netflix.com", "Netflix"), ("primevideo.com", "Prime Video"), ("vimeo.com", "Vimeo"),
        ("aparat.com", "Aparat"), ("radiojavan.com", "Radio Javan"), ("namava.ir", "Namava"), ("filimo.com", "Filimo")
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
        return Page(title: clean(title), site: site.name)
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
    private static func script(for browser: Browser) -> String {
        if browser.safari {
            return """
            tell application "Safari"
                set out to ""
                try
                    set out to "ACTIVE" & tab & (name of current tab of front window) & tab & (URL of current tab of front window) & linefeed
                end try
                repeat with w in windows
                    repeat with t in tabs of w
                        try
                            set out to out & (name of t) & tab & (URL of t) & linefeed
                        end try
                    end repeat
                end repeat
                return out
            end tell
            """
        }
        return """
        tell application "\(browser.scriptName)"
            set out to ""
            try
                set out to "ACTIVE" & tab & (title of active tab of front window) & tab & (URL of active tab of front window) & linefeed
            end try
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set out to out & (title of t) & tab & (URL of t) & linefeed
                    end try
                end repeat
            end repeat
            return out
        end tell
        """
    }
}
