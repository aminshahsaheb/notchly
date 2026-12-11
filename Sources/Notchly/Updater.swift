import SwiftUI
import AppKit
import UserNotifications

/// Checks GitHub Releases for a newer version, notifies the user, and can replace the app in place.
///
/// Flow: GET /releases/latest → compare `tag_name` with the running version → notify (once per version)
/// → on "Update now": download `Notchly.zip`, unzip, hand off to a tiny script that waits for this
/// process to quit, swaps the .app and relaunches it.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle, checking, upToDate, available, downloading
        case failed(String)
    }

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: URL
            enum CodingKeys: String, CodingKey { case name; case browserDownloadURL = "browser_download_url" }
        }
        let tagName: String
        let htmlURL: URL
        let body: String?
        let assets: [Asset]
        enum CodingKeys: String, CodingKey { case tagName = "tag_name"; case htmlURL = "html_url"; case body; case assets }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latest: Release?
    @Published var autoCheck: Bool {
        didSet { UserDefaults.standard.set(autoCheck, forKey: "autoUpdate") }
    }

    private var timer: Timer?
    private let notificationDelegate = NotificationDelegate()

    private init() {
        autoCheck = (UserDefaults.standard.object(forKey: "autoUpdate") as? Bool) ?? true
    }

    // MARK: Versions

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0" }

    var latestVersion: String? {
        latest.map { $0.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV")) }
    }

    var isUpdateAvailable: Bool {
        guard let v = latestVersion else { return false }
        return Self.isNewer(v, than: current)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Scheduling

    /// Check a few seconds after launch, then every 6 hours.
    func start() {
        guard Config.isConfigured else { return }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = notificationDelegate
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, self.autoCheck else { return }
            await self.check(userInitiated: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoCheck else { return }
                Task { await self.check(userInitiated: false) }
            }
        }
    }

    // MARK: Checking

    func check(userInitiated: Bool) async {
        guard Config.isConfigured else {
            phase = .failed("Updates are off: set your GitHub repo with Scripts/configure.sh.")
            return
        }
        phase = .checking
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Config.githubRepo)/releases/latest")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Notchly/\(current)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            latest = try JSONDecoder().decode(Release.self, from: data)
            if isUpdateAvailable {
                phase = .available
                notify(userInitiated: userInitiated)
            } else {
                phase = .upToDate
            }
        } catch {
            phase = userInitiated ? .failed("Couldn't reach GitHub. Try again later.") : .idle
        }
    }

    /// One notification per new version (a manual check always tells you).
    private func notify(userInitiated: Bool) {
        guard Bundle.main.bundleIdentifier != nil, let v = latestVersion else { return }
        if !userInitiated, UserDefaults.standard.string(forKey: "notifiedVersion") == v { return }
        UserDefaults.standard.set(v, forKey: "notifiedVersion")
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Notchly \(v) is available"
            content.body = "Open Settings → Updates to install it in one click."
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "notchly-update-\(v)", content: content, trigger: nil))
        }
    }

    // MARK: Installing

    func installUpdate() async {
        guard isUpdateAvailable, let release = latest,
              let asset = release.assets.first(where: { $0.name == "Notchly.zip" })
                ?? release.assets.first(where: { $0.name.hasSuffix(".zip") }),
              asset.browserDownloadURL.host == "github.com" else {
            phase = .failed("No download found in the release.")
            return
        }
        let destination = Bundle.main.bundleURL
        guard destination.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) else {
            phase = .failed("Move Notchly to /Applications to enable one-click updates.")
            return
        }
        phase = .downloading
        do {
            let (downloaded, _) = try await URLSession.shared.download(from: asset.browserDownloadURL)
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("notchly-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent("Notchly.zip")
            try FileManager.default.moveItem(at: downloaded, to: zip)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
            let newApp = work.appendingPathComponent("Notchly.app")
            guard FileManager.default.fileExists(atPath: newApp.path) else { throw URLError(.cannotDecodeContentData) }

            // If this copy is signed with a stable identity, the update must carry the same one. Anyone able
            // to upload a file to the release still cannot make a build that passes this without the private key.
            if let mine = designatedRequirement(of: destination), mine.contains("certificate leaf") {
                guard designatedRequirement(of: newApp) == mine else {
                    try? FileManager.default.removeItem(at: work)
                    phase = .failed("The update is not signed by the same identity as this app, so it was not installed.")
                    return
                }
            }

            let script = """
            #!/bin/bash
            while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
            rm -rf "\(destination.path)"
            cp -R "\(newApp.path)" "\(destination.path)"
            xattr -cr "\(destination.path)" 2>/dev/null
            open "\(destination.path)"
            rm -rf "\(work.path)"
            """
            let scriptURL = work.appendingPathComponent("update.sh")
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/bash")
            helper.arguments = [scriptURL.path]
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            phase = .failed("The update failed. You can download it from GitHub instead.")
        }
    }

    /// The code-signing "designated requirement" of an app, for example
    /// `designated => identifier "com.notchly.app" and certificate leaf = H"…"`.
    private func designatedRequirement(of app: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-d", "-r-", app.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .first { $0.hasPrefix("designated =>") }
            .map { String($0) }
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw URLError(.cannotParseResponse) }
    }
}

/// Clicking the notification opens Settings, where the update button lives.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in SettingsWindow.show() }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
