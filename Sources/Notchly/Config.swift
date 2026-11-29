import Foundation

enum Config {
    /// "owner/repo" on GitHub. Set once by `Scripts/configure.sh`; the updater stays off until then.
    static let githubRepo = "aminshahsaheb/notchly"

    static var isConfigured: Bool { !githubRepo.hasPrefix("OWNER/") }
    static var releasesURL: URL { URL(string: "https://github.com/\(githubRepo)/releases/latest")! }
}
