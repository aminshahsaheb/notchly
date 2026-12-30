import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @AppStorage("openWidth") private var width = Defaults.openWidth
    @AppStorage("openHeight") private var height = Defaults.openHeight
    @AppStorage("hoverDelay") private var hover = Defaults.hoverDelay
    @AppStorage("closeDelay") private var close = Defaults.closeDelay
    @AppStorage("haptics") private var haptics = Defaults.haptics
    @AppStorage("motion") private var motion = Defaults.motion
    @AppStorage("tab") private var tab = Defaults.tab
    @AppStorage("peek") private var peek = Defaults.peek
    @AppStorage("clipboard") private var clipboard = Defaults.clipboard
    @AppStorage("apps") private var apps = Defaults.apps
    @AppStorage("surface") private var surface = Defaults.surface
    @AppStorage("musicWings") private var musicWings = Defaults.musicWings
    @AppStorage("smartRim") private var smartRim = Defaults.smartRim
    @AppStorage("privacyDots") private var privacyDots = Defaults.privacyDots
    @AppStorage("lowBattery") private var lowBattery = true
    @AppStorage("reorderByHold") private var reorderByHold = true
    @AppStorage("hotkey") private var hotkey = true
    @AppStorage("clipboardPaused") private var clipboardPaused = false
    @AppStorage("clipboardRetention") private var clipboardRetention = 0
    @State private var excludedApps = Array(ClipboardPrivacy.excluded()).sorted()
    @State private var permissionText = ""
    @AppStorage("labGlow") private var labGlow = 0.14
    @AppStorage("labEdge") private var labEdge = 0.42
    @AppStorage("labLip") private var labLip = 0.55
    @AppStorage("labHalo") private var labHalo = 0.20
    @AppStorage("labShadow") private var labShadow = 0.35
    @AppStorage("labTileFill") private var labTileFill = 0.08
    @AppStorage("labTileBorder") private var labTileBorder = 0.24
    @AppStorage("labSweep") private var labSweep = 0.16
    @AppStorage("labOpenResponse") private var labOpenResponse = 0.38
    @AppStorage("labOpenDamping") private var labOpenDamping = 0.76
    @AppStorage("modules") private var modules = Defaults.modules
    @ObservedObject private var updater = Updater.shared
    @State private var login = SMAppService.mainApp.status == .enabled
    private var appIDs: [String] { apps.split(separator: ",").map(String.init) }

    var body: some View {
        Form {
            Section("Behavior") {
                slider("Open delay", $hover, 0...0.6, "s")
                slider("Close delay", $close, 0.05...1, "s")
                Toggle("Haptic feedback", isOn: $haptics)
                Toggle("Notch lights up as you approach", isOn: $peek)
                Toggle("Show what is playing beside the notch (Music, Spotify, or any app that makes sound)", isOn: $musicWings)
                Button("Show apps I hid from the notch again") { AudioWatcher.forgetIgnored() }
                Toggle("Show camera and microphone use beside the notch", isOn: $privacyDots)
                Toggle("Warn at 20% and 10% battery", isOn: $lowBattery)
                Toggle("Press and hold an app in the dock to reorder it", isOn: $reorderByHold)
                Toggle("Open and close the island with \u{2303}\u{2325}Space", isOn: $hotkey)
                Picker("Opens on", selection: $tab) {
                    ForEach(NotchTab.enabled) { Text($0.title).tag($0.rawValue) }
                }
            }
            Section("Permissions") {
                Button("Allow control of Music") { Task { _ = await Automation.allowed("com.apple.Music", ask: true) } }
                Button("Allow control of Spotify") { Task { _ = await Automation.allowed("com.spotify.client", ask: true) } }
                Button("Open Automation settings") { PrivacyPane.automation.open() }
                Button("Allow Accessibility (play, next, previous for other apps)") { Accessibility.ask() }
                Button("Check what is allowed right now") { permissionText = PermissionReport.text() }
                Button("Test: which page is playing in my browser?") { Task { permissionText = await BrowserTabs.diagnose() } }
                Button("Reset the Accessibility permission, then allow it again") { Accessibility.resetAndAsk() }
                if !permissionText.isEmpty {
                    Text(permissionText).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Button("Copy the audio detection report (play something in a browser first)") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AudioWatcher.report(), forType: .string)
                }
                Text("The play, previous and next buttons need these. If a button does nothing, the hero tile says which one is missing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            designLab
            Section("Clipboard privacy") {
                Toggle("Pause capturing", isOn: $clipboardPaused)
                Picker("Forget items after", selection: $clipboardRetention) {
                    Text("Never (until Notchly quits)").tag(0)
                    Text("15 minutes").tag(15)
                    Text("1 hour").tag(60)
                    Text("1 day").tag(1440)
                }
                ForEach(excludedApps, id: \.self) { id in
                    HStack {
                        Text(appName(id))
                        Spacer()
                        Button("Remove") {
                            excludedApps.removeAll { $0 == id }
                            ClipboardPrivacy.setExcluded(Set(excludedApps))
                        }
                    }
                }
                Menu("Never keep copies from...") {
                    ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                        .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "") {
                            if let id = app.bundleIdentifier, !excludedApps.contains(id) {
                                excludedApps = (excludedApps + [id]).sorted()
                                ClipboardPrivacy.setExcluded(Set(excludedApps))
                            }
                        }
                    }
                }
                Button("Clear the clipboard history now") { ClipboardStore.shared.clear() }
                Text("The history lives in memory only and is never written to disk. Items from password managers are skipped, and nothing copied while an app in this list is in front is kept.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Appearance") {
                Picker("Motion", selection: $motion) {
                    ForEach(Motion.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Surface", selection: $surface) {
                    Text("Frosted").tag("glass")
                    Text("Liquid Glass").tag("liquid")
                    Text("Obsidian").tag("obsidian")
                }
                .pickerStyle(.segmented)
                Text("Liquid Glass is Apple's real macOS 26 material and falls back to Frosted on older systems.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Smart edge light (follows music, timer, charging and your wallpaper)", isOn: $smartRim)
                slider("Width", $width, 600...800, "pt")
                slider("Height", $height, 244...320, "pt")
            }
            Section("Pages") {
                ForEach(NotchTab.allCases.filter { $0 != .home }) { tab in
                    Toggle(tab.title, isOn: pageBinding(tab))
                }
                Text("Home is always on. Swipe sideways with two fingers to move between pages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Apps in the notch") {
                ForEach(Array(appIDs.enumerated()), id: \.element) { i, id in
                    HStack(spacing: 10) {
                        if let u = appURL(id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path))
                                .resizable()
                                .frame(width: 22, height: 22)
                        }
                        Text(appName(id))
                        Spacer()
                        Button { move(i, -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(i == 0)
                        Button { move(i, 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(i == appIDs.count - 1)
                        Button { remove(i) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Button("Add app…") { addApps() }
                    Spacer()
                    Button("Reset list") { apps = Defaults.apps }
                }
            }
            Section("Updates") {
                LabeledContent("Version") { Text("Notchly \(updater.current)") }
                updateStatus
                Toggle("Check automatically", isOn: $updater.autoCheck)
                HStack {
                    Button("Check now") { Task { await updater.check(userInitiated: true) } }
                    Spacer()
                    Link("Release notes", destination: Config.releasesURL)
                }
            }
            Section("General") {
                Toggle("Clipboard history (kept in memory only)", isOn: $clipboard)
                Toggle("Launch at login", isOn: $login)
                    .onChange(of: login) { _, on in
                        if on { try? SMAppService.mainApp.register() }
                        else { try? SMAppService.mainApp.unregister() }
                    }
                Button("Reset all settings", role: .destructive) {
                    Defaults.keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 780)
    }

    @ViewBuilder private var updateStatus: some View {
        switch updater.phase {
        case .available:
            HStack {
                Text("Notchly \(updater.latestVersion ?? "") is available")
                Spacer()
                Button("Update now") { Task { await updater.installUpdate() } }
                    .buttonStyle(.borderedProminent)
            }
        case .checking:
            HStack { ProgressView().controlSize(.small); Text("Checking…") }
        case .downloading:
            HStack { ProgressView().controlSize(.small); Text("Downloading update…") }
        case .upToDate:
            Label("You're up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            Text(message).foregroundStyle(.secondary)
        case .idle:
            EmptyView()
        }
    }

    private func pageBinding(_ tab: NotchTab) -> Binding<Bool> {
        Binding(
            get: { Set(modules.split(separator: ",").map(String.init)).contains(tab.rawValue) },
            set: { on in
                var set = Set(modules.split(separator: ",").map(String.init))
                if on { set.insert(tab.rawValue) } else { set.remove(tab.rawValue) }
                modules = NotchTab.allCases.filter { $0 == .home || set.contains($0.rawValue) }.map(\.rawValue).joined(separator: ",")
            })
    }

    private func appURL(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    /// Every number that decides the look, live. "Copy my values" gives the numbers to make them the defaults.
    private var designLab: some View {
        Section("Design lab") {
            labSlider("Edge glow", $labGlow, 0...0.5)
            labSlider("Edge line", $labEdge, 0...1)
            labSlider("Glass lip (white edge)", $labLip, 0...1)
            labSlider("Halo under the island", $labHalo, 0...0.6)
            labSlider("Island shadow", $labShadow, 0...0.8)
            labSlider("Tile fill", $labTileFill, 0...0.25)
            labSlider("Tile border", $labTileBorder, 0...0.6)
            labSlider("Light sweep on opening", $labSweep, 0...0.4)
            labSlider("Opening speed (lower is faster)", $labOpenResponse, 0.2...0.8)
            labSlider("Opening bounce (lower bounces more)", $labOpenDamping, 0.5...1.0)
            HStack {
                Button("Copy my values") {
                    let text = String(format: "glow %.2f, edge %.2f, lip %.2f, halo %.2f, shadow %.2f, tileFill %.2f, tileBorder %.2f, sweep %.2f, openResponse %.2f, openDamping %.2f",
                                      labGlow, labEdge, labLip, labHalo, labShadow, labTileFill, labTileBorder, labSweep, labOpenResponse, labOpenDamping)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Button("Reset to the defaults") {
                    for key in ["labGlow", "labEdge", "labLip", "labHalo", "labShadow", "labTileFill", "labTileBorder",
                                "labSweep", "labOpenResponse", "labOpenDamping"] {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                }
            }
            Text("Open the island and move a slider: the look changes at once. When it feels right, press Copy my values and send me the numbers; I will make them the defaults.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func labSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range)
            Text(String(format: "%.2f", value.wrappedValue))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func appName(_ id: String) -> String {
        guard let u = appURL(id) else { return id }
        return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }

    private func move(_ i: Int, _ d: Int) {
        var a = appIDs
        let j = i + d
        guard a.indices.contains(i), a.indices.contains(j) else { return }
        a.swapAt(i, j)
        apps = a.joined(separator: ",")
    }

    private func remove(_ i: Int) {
        var a = appIDs
        guard a.indices.contains(i) else { return }
        a.remove(at: i)
        apps = a.joined(separator: ",")
    }

    private func addApps() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        guard p.runModal() == .OK else { return }
        let new = p.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !appIDs.contains($0) }
        apps = (appIDs + new).joined(separator: ",")
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ unit: String) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).frame(width: 210)
                Text(value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))) + unit)
                    .monospacedDigit()
                    .frame(width: 62, alignment: .trailing)
            }
        }
    }
}
