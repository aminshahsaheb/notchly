import AppKit
import SwiftUI

/// Borderless panel pinned to the top of the screen. It receives clicks without ever stealing
/// keyboard focus from the app you're working in (non-activating + becomesKeyOnlyIfNeeded).
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Allow the panel to sit over the menu bar / notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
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
    var requestClose: () -> Void = {}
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
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.set(false); self?.layout() }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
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
        let w = state.notch.width + 16, h = state.notch.height
        return NSRect(x: s.frame.midX - w / 2, y: s.frame.maxY - h, width: w, height: h + 4)
    }

    /// Open state = the head (beside the camera) plus the body below it, not the empty menu-bar corners.
    private func insideOpen(_ p: NSPoint) -> Bool {
        guard let s = screen else { return false }
        let z = openSize, nh = state.notch.height
        let headW = state.notch.width + 176 + 16
        let head = NSRect(x: s.frame.midX - headW / 2, y: s.frame.maxY - nh - 16, width: headW, height: nh + 20)
        let body = NSRect(x: s.frame.midX - z.width / 2 - 8, y: s.frame.maxY - z.height - 10,
                          width: z.width + 16, height: z.height - nh - 12 + 10)
        return head.contains(p) || body.contains(p)
    }

    // MARK: Hover logic
    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        if state.isOpen {
            want(insideOpen(p) ? nil : false)
            if let s = screen {
                let z = openSize
                let pt = CGPoint(x: p.x - (s.frame.midX - z.width / 2), y: s.frame.maxY - p.y)
                if abs(sheen.point.x - pt.x) > 2 || abs(sheen.point.y - pt.y) > 2 { sheen.point = pt }
            }
        } else {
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
            state.tab = NotchTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .home
            let wantsHaptics = (UserDefaults.standard.object(forKey: "haptics") as? Bool) ?? Defaults.haptics
            if wantsHaptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
        panel.ignoresMouseEvents = !open
        sheen.point = CGPoint(x: -999, y: -999)
        if !open { state.glow = 0 }
        state.isOpen = open
    }
}
