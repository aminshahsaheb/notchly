import AppKit
import SwiftUI

/// Borderless panel pinned to the top of the screen. It receives clicks without ever stealing
/// keyboard focus from the app you're working in (non-activating + becomesKeyOnlyIfNeeded).
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Allow the panel to sit over the menu bar / notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // MARK: Scroll routing

    private struct WeakCatcher { weak var view: ScrollCatchView? }
    private var catchers: [WeakCatcher] = []

    func register(_ view: ScrollCatchView) {
        catchers.removeAll { $0.view == nil || $0.view === view }
        catchers.append(WeakCatcher(view: view))
    }

    func unregister(_ view: ScrollCatchView) {
        catchers.removeAll { $0.view == nil || $0.view === view }
    }

    /// Gives a scroll event to the innermost scroller under the point (window coordinates): a scrolling row
    /// beats the island behind it. Returns true if one of them used the event.
    @discardableResult
    func routeScroll(_ event: NSEvent, windowPoint: NSPoint) -> Bool {
        let hits = catchers.compactMap { $0.view }.filter { v in
            v.window === self && !v.isHiddenOrHasHiddenAncestor && v.bounds.contains(v.convert(windowPoint, from: nil))
        }
        for v in hits.sorted(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) {
            if v.onScroll?(event) == true { return true }
        }
        return false
    }

    /// Every scroll event that reaches the panel is offered to the scrollers first.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, routeScroll(event, windowPoint: event.locationInWindow) { return }
        super.sendEvent(event)
    }
}

/// The panel is never "active", so without this the very first click would be swallowed.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var isOpen = false
    @Published var hasNotch = true
    @Published var notch = CGSize(width: 190, height: 32)
    @Published var tab: NotchTab = .home
    /// 0...1: how close the cursor is to the notch. Drives the outline glow while closed.
    @Published var glow: CGFloat = 0
    /// Pinned: stays open until you unpin it (or launch something).
    @Published var pinned = false
    @Published var heroMode: HeroMode = .clock
    /// A charger was just connected: show the compact "wings" for a few seconds.
    @Published var chargingFlash = false
    @Published var lowBatteryFlash = false
    /// The pager's position lives in its own object: a swipe updates it up to 120 times a second, and that
    /// must re-render only the pages, never the whole island.
    let pager = PagerModel()
    var pageProgress: CGFloat {
        get { pager.progress }
        set { pager.progress = newValue }
    }
    /// The island's own surface is being pressed (it squishes slightly, like a physical button).
    @Published var pressed = false
    /// When something happens (track change, timer, charger) the edge light flashes.
    @Published var pulseAt = Date.distantPast
    /// Island-level two-finger swipes (set by the controller; scrolling rows pass theirs here).
    var onPageScroll: (NSEvent) -> Bool = { _ in false }
    var requestClose: () -> Void = {}

    /// Go to a page: the pages slide there with a spring (same motion as a finger swipe).
    /// A page that has not been built yet is built first, off screen, and the slide starts a moment later:
    /// a view that appears in the middle of an animation shows up in place instead of sliding in, which
    /// left the old page hanging half way across the new one.
    func select(_ tab: NotchTab) {
        let index = NotchTab.enabled.firstIndex(of: tab) ?? 0
        let slide = {
            withAnimation(.spring(duration: 0.45, bounce: 0.18)) {
                self.tab = tab
                self.pageProgress = CGFloat(index)
            }
        }
        if pager.built.contains(tab) {
            slide()
        } else {
            pager.built.insert(tab)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(45))
                slide()
            }
        }
    }
}

/// Fractional page index: 1.0 is the second page, 1.4 is a swipe in progress toward the third.
@MainActor
final class PagerModel: ObservableObject {
    @Published var progress: CGFloat = 0
    /// The pages that exist in the view tree. Neighbours are built early and wait off screen, so a swipe
    /// or a tap on a page icon always finds the page ready, positioned beyond the edge, ready to slide in.
    @Published var built: Set<NotchTab> = []
}

extension NSEvent {
    /// Scroll deltas as the FINGERS move (+x right, +y down), whatever "Natural scrolling" is set to.
    var fingerDeltaX: CGFloat { isDirectionInvertedFromDevice ? scrollingDeltaX : -scrollingDeltaX }
    var fingerDeltaY: CGFloat { isDirectionInvertedFromDevice ? scrollingDeltaY : -scrollingDeltaY }
}

/// Cursor position inside the open island (drives the moving highlight). Separate object so
/// only the highlight re-renders on every mouse move.
@MainActor
final class SheenModel: ObservableObject {
    @Published var point = CGPoint(x: -999, y: -999)
}

extension NSScreen {
    /// Physical notch size, or nil on Macs without a notch.
    var notchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - l.width - r.width, height: safeAreaInsets.top)
    }
}

@MainActor
final class NotchController {
    let state = NotchState()
    let sheen = SheenModel()
    private let panel = NotchPanel(contentRect: .zero,
                                   styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
    private var screen: NSScreen?
    private var pending: Task<Void, Never>?
    private var target: Bool?
    private enum Axis { case horizontal, vertical }
    private var gestureAxis: Axis?
    private var gestureAccum: CGFloat = 0
    private var swallowMomentum = false
    private var lastHandledScroll = Date.distantPast

    // MARK: Preferences (read live, so Settings apply instantly)
    private func pref(_ key: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? fallback
    }
    private var openSize: CGSize {
        CGSize(width: max(pref("openWidth", Defaults.openWidth), Defaults.minWidth),
               height: max(pref("openHeight", Defaults.openHeight), Defaults.minHeight))
    }

    // MARK: Lifecycle
    func start(greet: Bool = false) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // isFloatingPanel MUST be set before `level`: setting it resets the level to "floating", which
        // put the panel UNDER the menu bar (menu text drew over it and the top icons swallowed no clicks).
        panel.isFloatingPanel = true
        panel.level = .mainMenu + 3
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true

        let host = NotchHostingView(rootView: NotchRoot().environmentObject(state).environmentObject(sheen))
        host.sizingOptions = []
        panel.contentView = host

        state.requestClose = { [weak self] in self?.set(false) }
        layout()
        panel.orderFrontRegardless()

        // Event-driven (no polling): global covers the closed state, local covers the open panel.
        _ = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        _ = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        }
        // Two-finger swipes on the island (received through AppKit hit-testing, see ScrollCatcher):
        // sideways switches pages, up closes it.
        state.onPageScroll = { [weak self] event in self?.islandScroll(event) ?? false }
        // If macOS ever delivers the scroll to the app underneath instead of this panel, still follow it.
        _ = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.globalScroll(event) }
        }
        // Dragging a file toward the notch opens the island on the Shelf.
        _ = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            MainActor.assumeIsolated { self?.fileDragMoved() }
        }
        NowPlayingModel.shared.onTrackChange = { [weak self] in self?.state.pulseAt = Date() }
        WallpaperPalette.shared.refresh()
        AppCatalog.shared.warm()                      // icons are looked up once, before the first open
        TimerModel.shared.onFinish = { [weak self] in self?.timerFinished() }
        BatteryModel.shared.onPlugIn = { [weak self] in self?.flashCharging() }
        BatteryModel.shared.onLow = { [weak self] _ in self?.flashLowBattery() }
        NowPlayingModel.shared.start()
        AudioWatcher.shared.start()
        _ = PowerState.shared
        applyHotkey()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.set(false); self?.layout() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.layout()
                self?.applyHotkey()
            }
        }

        // First launch: a short "hello" so he knows it's alive and where it lives.
        if greet {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                self?.set(true)
                try? await Task.sleep(for: .milliseconds(3200))
                guard let self, !self.insideOpen(NSEvent.mouseLocation) else { return }
                self.set(false)
            }
        }
    }

    // MARK: Geometry
    private func layout() {
        guard let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        screen = s
        let n = s.notchSize
        let size = n ?? CGSize(width: 180, height: max(24, s.frame.maxY - s.visibleFrame.maxY))
        if state.notch != size { state.notch = size }
        if state.hasNotch != (n != nil) { state.hasNotch = (n != nil) }

        let o = openSize
        let w = o.width + 96, h = o.height + 56   // room for the soft shadow and the rim glow
        let f = NSRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h)
        if panel.frame != f { panel.setFrame(f, display: true) }
    }

    // The +4 on height lets the cursor pinned at the very top edge still count as inside.
    private var hotRect: NSRect {
        guard let s = screen else { return .zero }
        // While a live activity shows wings beside the notch, hovering them opens the island too.
        let kinds = activeKinds(state: state, musicWings: (UserDefaults.standard.object(forKey: "musicWings") as? Bool) ?? Defaults.musicWings)
        let extra: CGFloat = kinds.isEmpty ? 0 : 2 * Metrics.wing + (kinds.count > 1 ? 2 * (state.notch.height + 6) : 0)
        let w = state.notch.width + 16 + extra, h = state.notch.height
        return NSRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h + 4)
    }

    private var compactActive: Bool {
        let t = TimerModel.shared
        let musicWings = (UserDefaults.standard.object(forKey: "musicWings") as? Bool) ?? Defaults.musicWings
        return t.isActive || t.phase == .finished || state.chargingFlash || state.lowBatteryFlash || (musicWings && NowPlayingModel.shared.isPlaying)
    }

    /// Open state = the head (beside the camera) plus the body below it, not the empty menu-bar corners.
    private func insideOpen(_ p: NSPoint) -> Bool {
        guard let s = screen else { return false }
        let z = openSize, nh = state.notch.height
        let headW = state.notch.width + NotchTab.headExtra + 16
        let head = NSRect(x: s.frame.midX - headW / 2, y: s.frame.maxY - nh - 16, width: headW, height: nh + 20)
        let body = NSRect(x: s.frame.midX - z.width / 2 - 8, y: s.frame.maxY - z.height - 10,
                          width: z.width + 16, height: z.height - nh - 12 + 10)
        return head.contains(p) || body.contains(p)
    }

    // MARK: Hover logic
    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        if state.isOpen {
            want(state.pinned || insideOpen(p) ? nil : false)
            if let s = screen {
                let z = openSize
                let pt = CGPoint(x: p.x - (s.frame.midX - z.width / 2), y: s.frame.maxY - p.y)
                if abs(sheen.point.x - pt.x) > 4 || abs(sheen.point.y - pt.y) > 4 { sheen.point = pt }
            }
        } else {
            // Far from the notch there is nothing to do. This runs for every mouse move on the Mac.
            if let s = screen, p.y < s.frame.maxY - 140 || abs(p.x - s.frame.midX) > 420 {
                want(nil)
                if state.glow != 0 { state.glow = 0 }
                return
            }
            want(hotRect.contains(p) ? true : nil)
            updateGlow(p)
        }
    }

    /// The closed notch stays exactly the hardware notch. Only when the cursor approaches does its outline light up.
    private func updateGlow(_ p: NSPoint) {
        let enabled = (UserDefaults.standard.object(forKey: "peek") as? Bool) ?? Defaults.peek
        var g: CGFloat = 0
        if enabled, let s = screen {
            let dx = max(0, abs(p.x - s.frame.midX) - state.notch.width / 2)
            let dy = max(0, (s.frame.maxY - state.notch.height) - p.y)   // > 0 when the cursor is below the notch
            g = max(0, min(1, 1 - hypot(dx, dy) / 80))
        }
        g = (g * 20).rounded() / 20
        if state.glow != g { state.glow = g }
    }

    /// nil cancels any pending change; true/false schedules open/close after the configured delay.
    private func want(_ open: Bool?) {
        guard open != target else { return }
        pending?.cancel()
        target = open
        pending = nil
        guard let open else { return }
        let delay = open ? pref("hoverDelay", Defaults.hoverDelay) : pref("closeDelay", Defaults.closeDelay)
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            guard !Task.isCancelled, let self else { return }
            self.target = nil
            self.set(open)
        }
    }

    private func set(_ open: Bool) {
        guard state.isOpen != open else { return }
        if open {
            let wanted = NotchTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .home
            state.tab = NotchTab.enabled.contains(wanted) ? wanted : .home
            state.pageProgress = CGFloat(NotchTab.enabled.firstIndex(of: state.tab) ?? 0)
            state.pager.built = [state.tab]
            WallpaperPalette.shared.refresh()
            state.heroMode = TimerModel.shared.isActive ? .timer : .clock
            let wantsHaptics = (UserDefaults.standard.object(forKey: "haptics") as? Bool) ?? Defaults.haptics
            if wantsHaptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
        panel.ignoresMouseEvents = !open
        NowPlayingModel.shared.isOpen = open
        sheen.point = CGPoint(x: -999, y: -999)
        if !open {
            state.glow = 0
            state.pinned = false
            state.pressed = false
        }
        state.isOpen = open
        if open { prebuildNeighbours(after: 0.8) }
    }

    /// Builds the pages next to the current one (off screen) shortly after the island has opened.
    private func prebuildNeighbours(after delay: Double = 0) {
        Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, self.state.isOpen else { return }
            let tabs = NotchTab.enabled
            guard let i = tabs.firstIndex(of: self.state.tab) else { return }
            for j in [i - 1, i + 1] where tabs.indices.contains(j) { self.state.pager.built.insert(tabs[j]) }
        }
    }

    // MARK: Live activities (the Dynamic Island behaviours)

    private func timerFinished() {
        NSSound(named: "Glass")?.play()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        set(true)
        state.select(.timer)                                // show the alert where it lives
        state.pulseAt = Date()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self else { return }
            TimerModel.shared.acknowledge()
            if !self.insideOpen(NSEvent.mouseLocation) && !self.state.pinned { self.set(false) }
        }
    }

    private func flashCharging() {
        guard !state.isOpen else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        state.chargingFlash = true
        state.pulseAt = Date()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            self?.state.chargingFlash = false
        }
    }

    private var hotkeyOn = false

    /// Registers or removes Control + Option + Space according to the setting (idempotent, called often).
    private func applyHotkey() {
        let want = (UserDefaults.standard.object(forKey: "hotkey") as? Bool) ?? true
        guard want != hotkeyOn else { return }
        hotkeyOn = want
        if want {
            GlobalHotkey.shared.onPress = { [weak self] in self?.toggleFromKeyboard() }
            GlobalHotkey.shared.registerDefault()
        } else {
            GlobalHotkey.shared.unregister()
        }
    }

    /// Opened with the keyboard it stays open (pinned) until the same shortcut, a click on the pin or Escape
    /// closes it; moving the mouse away must not close something the keyboard opened.
    private func toggleFromKeyboard() {
        if state.isOpen {
            state.pinned = false
            set(false)
        } else {
            set(true)
            state.pinned = true
        }
    }

    private func flashLowBattery() {
        let on = (UserDefaults.standard.object(forKey: "lowBattery") as? Bool) ?? true
        guard on, !state.isOpen else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        state.lowBatteryFlash = true
        state.pulseAt = Date()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            self?.state.lowBatteryFlash = false
        }
    }

    // MARK: Dragging files toward the notch

    /// Drag a file toward the notch and the island opens on the Shelf, ready for the drop.
    private func fileDragMoved() {
        guard !state.isOpen else { return }
        // The cheap test first: this runs for every drag anywhere on the Mac.
        guard hotRect.insetBy(dx: -40, dy: -24).contains(NSEvent.mouseLocation),
              NotchTab.enabled.contains(.shelf),
              NSPasteboard(name: .drag).types?.contains(.fileURL) == true else { return }
        set(true)
        state.select(.shelf)
    }

    // MARK: Scrolling

    private func globalScroll(_ e: NSEvent) {
        guard state.isOpen else { return }
        let p = NSEvent.mouseLocation
        guard panel.frame.contains(p) else { return }
        panel.routeScroll(e, windowPoint: panel.convertPoint(fromScreen: p))
    }

    private var gestureStartProgress: CGFloat = 0
    private var flick: CGFloat = 0
    private var tracking = false
    private var lockX: CGFloat = 0
    private var lockY: CGFloat = 0

    /// The island's pager. Two fingers sideways drag the pages with your fingers (the next page slides in
    /// beside the current one), they rubber-band at the ends and settle on the nearest page, or on the next
    /// one after a quick flick. Swiping up folds the island away. Scrolling rows (the dock) take their own
    /// horizontal swipes first and hand over the rest.
    /// Like UIKit's directional lock, nothing moves until the fingers have clearly chosen a direction
    /// (a few points), so a sideways swipe that starts with a small wobble is never read as a vertical one.
    private func islandScroll(_ e: NSEvent) -> Bool {
        guard state.isOpen, e.hasPreciseScrollingDeltas else { return false }

        if !e.momentumPhase.isEmpty {                       // the inertia tail of a swipe we handled
            let mine = swallowMomentum && Date().timeIntervalSince(lastHandledScroll) < 1.5
            if e.momentumPhase == .ended || e.momentumPhase == .cancelled { swallowMomentum = false }
            return mine
        }
        if e.phase == .began || e.phase == .mayBegin || !tracking {
            tracking = true
            gestureAxis = nil
            gestureAccum = 0
            lockX = 0
            lockY = 0
            gestureStartProgress = state.pageProgress
            flick = 0
        }
        let dx = e.fingerDeltaX, dy = e.fingerDeltaY
        let ended = e.phase == .ended || e.phase == .cancelled
        lastHandledScroll = Date()

        if gestureAxis == nil {
            lockX += dx
            lockY += dy
            if max(abs(lockX), abs(lockY)) < 4 {            // still choosing
                if ended { tracking = false }
                return true
            }
            gestureAxis = abs(lockX) >= abs(lockY) * 0.9 ? .horizontal : .vertical
            gestureAccum = gestureAxis == .horizontal ? lockX : -lockY
            if gestureAxis == .horizontal { prebuildNeighbours() }       // ready before the first page edge shows
        } else {
            gestureAccum += gestureAxis == .horizontal ? dx : -dy      // swiping up is positive
        }
        guard let axis = gestureAxis else { return true }
        let tabs = NotchTab.enabled
        let pageWidth = max(1, openSize.width)

        switch axis {
        case .horizontal:
            if dx != 0 { flick = flick * 0.6 + dx * 0.4 }
            var p = gestureStartProgress - gestureAccum / pageWidth
            let maxP = CGFloat(max(0, tabs.count - 1))
            if p < 0 { p *= 0.35 } else if p > maxP { p = maxP + (p - maxP) * 0.35 }   // rubber band at the ends
            state.pageProgress = p
            let nearest = tabs[min(tabs.count - 1, max(0, Int(p.rounded())))]
            if nearest != state.tab {                         // the page icons follow while you drag
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                withAnimation(.spring(duration: 0.3, bounce: 0.2)) { state.tab = nearest }
            }
        case .vertical:
            if gestureAccum > 70 {
                gestureAxis = nil
                tracking = false
                swallowMomentum = true
                set(false)
                return true
            }
        }
        if ended {
            if axis == .horizontal { settlePager(tabs) }
            gestureAxis = nil
            tracking = false
            swallowMomentum = true
        }
        return true
    }

    private func settlePager(_ tabs: [NotchTab]) {
        let start = Int(gestureStartProgress.rounded())
        var target = Int(state.pageProgress.rounded())
        if abs(flick) > 6 { target = start + (flick < 0 ? 1 : -1) }          // a quick flick moves one page
        target = min(tabs.count - 1, max(0, target))
        let tab = tabs[target]
        if tab != state.tab { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        withAnimation(.spring(duration: 0.45, bounce: 0.18)) {
            state.tab = tab
            state.pageProgress = CGFloat(target)
        }
    }
}
