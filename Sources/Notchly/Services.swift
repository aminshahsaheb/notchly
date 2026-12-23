import AppKit
import IOKit.ps
import CoreAudio
import CoreMediaIO

/// In-memory clipboard history (never written to disk). Skips items marked concealed/transient
/// (password managers). Polls only the cheap integer changeCount.
/// What the clipboard history is allowed to keep, decided by the user (Settings, "Clipboard privacy").
enum ClipboardPrivacy {
    /// Password managers and the like: nothing copied while one of these is in front is kept.
    static let defaultExcluded = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.apple.keychainaccess", "com.apple.Passwords",
        "com.lastpass.LastPass", "com.dashlane.Dashlane"
    ]

    static func excluded() -> Set<String> {
        if let raw = UserDefaults.standard.string(forKey: "clipboardExcluded") {
            return Set(raw.split(separator: ",").map(String.init))
        }
        return Set(defaultExcluded)
    }

    static func setExcluded(_ ids: Set<String>) {
        UserDefaults.standard.set(ids.sorted().joined(separator: ","), forKey: "clipboardExcluded")
    }
}

@MainActor
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()
    @Published private(set) var items: [String] = []
    private var copiedAt: [String: Date] = [:]
    private var lastCount = NSPasteboard.general.changeCount
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if !PowerState.asleep { self?.poll() } }
        }
        timer?.tolerance = 0.3
    }

    /// Forgets items older than the retention the user chose (0 = keep until Notchly quits).
    private func prune() {
        let minutes = UserDefaults.standard.integer(forKey: "clipboardRetention")
        guard minutes > 0, !items.isEmpty else { return }
        let cutoff = Date().addingTimeInterval(-Double(minutes) * 60)
        let keep = items.filter { (copiedAt[$0] ?? .distantFuture) >= cutoff }
        if keep.count != items.count {
            items = keep
            copiedAt = copiedAt.filter { keep.contains($0.key) }
        }
    }

    private func poll() {
        prune()
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCount else { return }
        lastCount = pb.changeCount
        guard UserDefaults.standard.bool(forKey: "clipboard") else { return }   // opt-in
        guard !UserDefaults.standard.bool(forKey: "clipboardPaused") else { return }
        // Whoever is in front is who copied: nothing from an excluded app is kept.
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           ClipboardPrivacy.excluded().contains(front) { return }
        let hidden = pb.types?.contains {
            $0.rawValue == "org.nspasteboard.ConcealedType" || $0.rawValue == "org.nspasteboard.TransientType"
        } ?? false
        guard !hidden,
              let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { return }
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        copiedAt[s] = Date()
        if items.count > 20 { copiedAt[items.removeLast()] = nil }
    }

    func clear() {
        items.removeAll()
        copiedAt.removeAll()
    }

    func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
        lastCount = pb.changeCount
    }
}

/// System media keys (play/pause, next, previous) — works with any player.
enum MediaKey: Int32 {
    case playPause = 16, next = 17, previous = 18

    /// A key press is a "down" and, a moment later, an "up", like the real key.
    static func send(_ key: MediaKey) {
        post(key, down: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { post(key, down: false) }
    }

    private static func post(_ key: MediaKey, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = Int((key.rawValue << 16) | ((down ? 0xA : 0xB) << 8))
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                           subtype: 8, data1: data1, data2: -1)?
            .cgEvent?.post(tap: .cghidEventTap)
    }
}

/// Which apps are running right now (drives the little glowing dot under their icons).
@MainActor
final class RunningApps: ObservableObject {
    static let shared = RunningApps()
    @Published private(set) var ids: Set<String> = []

    private init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    private func refresh() {
        ids = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
    }
}

/// Battery level and charging state (polled every 2s: cheap, and it makes the plug-in alert instant).
@MainActor
final class BatteryModel: ObservableObject {
    static let shared = BatteryModel()
    @Published private(set) var percent = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isPluggedIn = false
    @Published private(set) var hasBattery = false
    /// The charger's power in watts and the estimated minutes to a full battery (while plugged in).
    @Published private(set) var watts: Int?
    @Published private(set) var minutesToFull: Int?
    /// Called once when a charger is connected.
    var onPlugIn: (() -> Void)?
    /// Called at 20% and again at 10% while running on battery.
    var onLow: ((Int) -> Void)?
    private var lowStage = 0
    private var readOnce = false
    private var timer: Timer?

    private init() {
        refresh()
        // Power events arrive as notifications, so the charging alert appears the instant the cable goes in.
        // The slow poll below is only a safety net.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let model = Unmanaged<BatteryModel>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    model.refresh()
                    // The charger's wattage is negotiated a moment after it is connected.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        MainActor.assumeIsolated { model.refresh() }
                    }
                }
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 2
    }

    func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let capacity = info[kIOPSCurrentCapacityKey] as? Int,
                  let maxCapacity = info[kIOPSMaxCapacityKey] as? Int, maxCapacity > 0 else { continue }
            let newPercent = Int((Double(capacity) / Double(maxCapacity) * 100).rounded())
            let plugged = (info[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = (info[kIOPSIsChargingKey] as? Bool) ?? false
            if !hasBattery { hasBattery = true }
            if percent != newPercent { percent = newPercent }
            if isCharging != charging { isCharging = charging }
            let toFull = (info[kIOPSTimeToFullChargeKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
            if minutesToFull != toFull { minutesToFull = toFull }
            var adapterWatts: Int?
            if plugged, let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
                adapterWatts = details[kIOPSPowerAdapterWattsKey] as? Int
            }
            if watts != adapterWatts { watts = adapterWatts }
            if isPluggedIn != plugged {
                isPluggedIn = plugged
                if plugged && readOnce { onPlugIn?() }
            }
            // Low battery: once at 20% and once at 10%, only while unplugged; re-armed after charging past 25%.
            if plugged || newPercent > 25 {
                lowStage = 0
            } else if readOnce {
                if newPercent <= 10, lowStage < 2 { lowStage = 2; onLow?(newPercent) }
                else if newPercent <= 20, lowStage < 1 { lowStage = 1; onLow?(newPercent) }
            } else {
                lowStage = newPercent <= 10 ? 2 : (newPercent <= 20 ? 1 : 0)       // no alert at launch
            }
            readOnce = true
            return
        }
    }
}

/// A countdown timer that outlives the island: it keeps running (and shows in the notch's "wings")
/// while the island is closed.
@MainActor
final class TimerModel: ObservableObject {
    static let shared = TimerModel()
    enum Phase: String { case idle, running, paused, finished }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var seconds = 0
    @Published private(set) var remainingFraction: Double = 0
    var onFinish: (() -> Void)?

    private var total: TimeInterval = 0
    private var endDate: Date?
    private var pausedRemaining: TimeInterval = 0
    private var ticker: Timer?

    var isActive: Bool { phase == .running || phase == .paused }
    var clockString: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    func start(minutes: Int) {
        total = TimeInterval(minutes * 60)
        endDate = Date().addingTimeInterval(total)
        seconds = minutes * 60
        remainingFraction = 1
        phase = .running
        startTicker()
    }

    func pause() {
        guard phase == .running, let end = endDate else { return }
        pausedRemaining = max(0, end.timeIntervalSinceNow)
        ticker?.invalidate()
        ticker = nil
        update(remaining: pausedRemaining)
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        endDate = Date().addingTimeInterval(pausedRemaining)
        phase = .running
        startTicker()
    }

    func cancel() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        seconds = 0
        remainingFraction = 0
        phase = .idle
    }

    /// Dismiss the "time's up" state.
    func acknowledge() {
        if phase == .finished { cancel() }
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard phase == .running, let end = endDate else { return }
        let remaining = max(0, end.timeIntervalSinceNow)
        update(remaining: remaining)
        if remaining <= 0 {
            ticker?.invalidate()
            ticker = nil
            phase = .finished
            onFinish?()
        }
    }

    private func update(remaining: TimeInterval) {
        let s = Int(remaining.rounded(.up))
        if s != seconds { seconds = s }
        let f = total > 0 ? remaining / total : 0
        if abs(f - remainingFraction) > 0.002 { remainingFraction = f }
    }
}

/// Whether the camera or the microphone is in use by any app (like iOS's green and orange dots).
/// Polled every two seconds; reading this needs no permission.
@MainActor
final class PrivacyModel: ObservableObject {
    static let shared = PrivacyModel()
    @Published private(set) var micInUse = false
    @Published private(set) var cameraInUse = false
    private var timer: Timer?

    var active: Bool { micInUse || cameraInUse }

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if !PowerState.asleep { self?.refresh() } }
        }
        timer?.tolerance = 1
    }

    func refresh() {
        let mic = Self.micRunning()
        let camera = Self.cameraRunning()
        if micInUse != mic { micInUse = mic }
        if cameraInUse != camera { cameraInUse = camera }
    }

    nonisolated static func micRunning() -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    nonisolated static func cameraRunning() -> Bool {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &dataSize) == 0, dataSize > 0 else { return false }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, dataSize, &used, &devices) == 0 else { return false }
        for device in devices {
            var running: UInt32 = 0
            var runningUsed: UInt32 = 0
            var runningAddress = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                           mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                           mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            if CMIOObjectGetPropertyData(device, &runningAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &runningUsed, &running) == 0,
               running != 0 { return true }
        }
        return false
    }
}


/// Everything the dock needs to know about an app, looked up ONCE: its icon, its name and the faint
/// reflection under it. Asking LaunchServices for these on every redraw cost a dozen lookups per frame
/// while the row scrolled, which is what made scrolling feel heavy.
final class AppCatalog {
    static let shared = AppCatalog()

    struct Entry {
        let url: URL
        let name: String
        let icon: NSImage
        let reflection: NSImage
    }

    private var cache: [String: Entry] = [:]

    func entry(for id: String) -> Entry? {
        if let hit = cache[id] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        let made = Entry(url: url, name: name, icon: icon, reflection: Self.reflection(of: icon))
        cache[id] = made
        return made
    }

    /// Looks up every app in the dock now (at launch), so the first open does no work.
    func warm() {
        let raw = UserDefaults.standard.string(forKey: "apps") ?? Defaults.apps
        for id in raw.split(separator: ",") { _ = entry(for: String(id)) }
    }

    /// The icon mirrored under its bottom edge, fading out: drawn once into a small bitmap.
    private static func reflection(of icon: NSImage) -> NSImage {
        let size = NSSize(width: 44, height: 14)
        let out = NSImage(size: size)
        out.lockFocus()
        defer { out.unlockFocus() }
        guard let ctx = NSGraphicsContext.current else { return out }
        ctx.saveGraphicsState()
        ctx.cgContext.translateBy(x: 0, y: size.height)
        ctx.cgContext.scaleBy(x: 1, y: -1)
        icon.draw(in: NSRect(x: 0, y: 0, width: 44, height: 44))
        ctx.restoreGraphicsState()
        ctx.saveGraphicsState()
        ctx.compositingOperation = .destinationIn
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.30), NSColor.white.withAlphaComponent(0)])?
            .draw(in: NSRect(origin: .zero, size: size), angle: 270)
        ctx.restoreGraphicsState()
        return out
    }
}


/// Whether the display is asleep. Every polling timer checks this and does nothing while it is true, so an
/// idle Mac with its screen off costs Notchly next to nothing.
@MainActor
final class PowerState {
    static let shared = PowerState()
    private(set) var displayAsleep = false

    /// Readable from any polling closure.
    static var asleep: Bool { shared.displayAsleep }

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayAsleep = true }
            }
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayAsleep = false }
            }
        }
    }
}


/// Haptic feedback on the trackpad, only when the user has it switched on.
enum Haptics {
    static func tap(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard (UserDefaults.standard.object(forKey: "haptics") as? Bool) ?? Defaults.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
