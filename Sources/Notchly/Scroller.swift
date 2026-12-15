import SwiftUI
import AppKit

// MARK: Receiving scroll events

/// A transparent AppKit view that receives scroll events for exactly the area it covers. AppKit's own
/// hit-testing decides which view is under the pointer, so it works while the panel is not the key window
/// and several scrollers can overlap without fighting. It ignores every other kind of event, so clicks
/// pass straight through it.
final class ScrollCatchView: NSView {
    var onScroll: ((NSEvent) -> Bool)?

    override var acceptsFirstResponder: Bool { false }

    // The panel keeps a list of these views and routes scroll events to the innermost one under the
    // pointer by itself (NotchPanel.sendEvent), which does not depend on how SwiftUI hit-tests.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (window as? NotchPanel)?.register(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        (window as? NotchPanel)?.unregister(self)
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard NSApp.currentEvent?.type == .scrollWheel else { return nil }
        return super.hitTest(point)
    }

    override func scrollWheel(with event: NSEvent) {
        if onScroll?(event) != true { super.scrollWheel(with: event) }
    }
}

struct ScrollCatcher: NSViewRepresentable {
    let onScroll: (NSEvent) -> Bool

    func makeNSView(context: Context) -> ScrollCatchView {
        let v = ScrollCatchView()
        v.onScroll = onScroll
        return v
    }

    func updateNSView(_ v: ScrollCatchView, context: Context) { v.onScroll = onScroll }
}

/// What a scroller does with an event it cannot use itself (e.g. everything fits): hand it to the island
/// so it can become a page swipe.
private struct PageScrollKey: EnvironmentKey {
    static let defaultValue: (NSEvent) -> Bool = { _ in false }
}

extension EnvironmentValues {
    var pageScroll: (NSEvent) -> Bool {
        get { self[PageScrollKey.self] }
        set { self[PageScrollKey.self] = newValue }
    }
}

/// The row's engine, for views that only need to READ it without redrawing on every scroll event
/// (an @EnvironmentObject would redraw every icon for every event).
private struct ScrollEngineKey: EnvironmentKey {
    static let defaultValue: ScrollEngine? = nil
}

extension EnvironmentValues {
    var scrollEngine: ScrollEngine? {
        get { self[ScrollEngineKey.self] }
        set { self[ScrollEngineKey.self] = newValue }
    }
}

// MARK: Engine

/// Drives a horizontal scroller: trackpad swipes on either axis, mouse wheels (one item per notch),
/// click-and-drag, spring snapping to whole items, and elastic edges.
@MainActor
final class ScrollEngine: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var contentW: CGFloat = 0
    @Published var viewW: CGFloat = 0
    @Published var centered = false
    @Published var pitch: CGFloat = 0
    var dragMoved = false              // true while/just after a drag, so a drag never launches an app
    private var dragStart: CGFloat?
    private var settleTask: Task<Void, Never>?

    var maxOffset: CGFloat { max(0, contentW - viewW) }
    var pad: CGFloat { centered ? max(0, (viewW - contentW) / 2) : 0 }
    var canScrollBack: Bool { offset > 2 }
    var canScrollForward: Bool { offset < maxOffset - 2 }

    /// Nearest item boundary (or the very end), within the scrollable range.
    func snapped(_ x: CGFloat) -> CGFloat {
        let c = min(max(x, 0), maxOffset)
        guard pitch > 0 else { return c }
        let k = min((c / pitch).rounded() * pitch, maxOffset)
        return abs(k - c) <= abs(maxOffset - c) ? k : maxOffset
    }

    func settle() {
        let target = snapped(offset)
        guard target != offset else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.22)) { offset = target }
    }

    /// Scroll by whole items (used by the chevron buttons).
    func nudge(_ items: Int) {
        let unit = pitch > 0 ? pitch : 80
        let target = snapped(offset + CGFloat(items) * unit)
        withAnimation(.spring(duration: 0.5, bounce: 0.18)) { offset = target }
    }

    private var gestureDecided = false
    private var handsOff = false
    private var owning = false
    private var lockX: CGFloat = 0
    private var lockY: CGFloat = 0
    private var velocity: CGFloat = 0            // the fingers' speed in points per second (right is positive)
    private var lastEventTime: TimeInterval = 0

    /// Scrolls by hand, no animation and never past the ends (used while an app is dragged toward an edge).
    func nudge(_ dx: CGFloat) {
        offset = min(max(0, offset + dx), maxOffset)
    }

    private func push(_ dx: CGFloat) {
        var step = -dx
        let next = offset + step
        if next < 0 || next > maxOffset { step *= 0.4 }         // elastic resistance past the ends
        offset += step
    }

    private func track(_ dx: CGFloat, at time: TimeInterval) {
        let dt = time - lastEventTime
        lastEventTime = time
        guard dt > 0.001, dt < 0.1 else { return }
        velocity = velocity * 0.55 + (dx / CGFloat(dt)) * 0.45
    }

    /// The fingers lifted. The swipe's own speed decides where the row comes to rest (the nearest item, a
    /// little further after a fast flick) and one spring carries it there starting from the speed it already
    /// has. The system's inertia events are ignored, so there is one smooth motion: not an inertia glide
    /// followed by a snap.
    private func release() {
        settleTask?.cancel()
        let projected = offset - velocity * 0.16
        let target = snapped(projected)
        let distance = target - offset
        let v0 = abs(distance) > 1 ? min(6, max(-6, Double(-velocity / distance))) : 0
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 170, damping: 24, initialVelocity: v0)) { offset = target }
        velocity = 0
    }

    /// Safety net: if the end of a gesture is never delivered, the row still settles on an item.
    private func scheduleSettle() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    /// Returns true when the event was used. Apple's rule for nested scrolling: a horizontal row only takes
    /// horizontal swipes, and a swipe that starts out pushing past the row's end belongs to the parent
    /// (here: the island's pager), for the whole gesture. The direction is decided only after the fingers
    /// have moved a few points (a directional lock), never from the first, noisy event.
    func handle(_ e: NSEvent) -> Bool {
        guard maxOffset > 0 else { return false }
        if e.hasPreciseScrollingDeltas {
            let dx = e.fingerDeltaX, dy = e.fingerDeltaY
            let ended = e.phase == .ended || e.phase == .cancelled
            if e.phase.isEmpty && !e.momentumPhase.isEmpty {            // the system's inertia tail: we have our own
                guard owning else { return false }
                if e.momentumPhase == .ended || e.momentumPhase == .cancelled { owning = false }
                return true
            }
            if e.phase == .began || e.phase == .mayBegin {
                gestureDecided = false
                handsOff = false
                lockX = 0
                lockY = 0
                velocity = 0
                lastEventTime = e.timestamp
            }
            if !gestureDecided {
                lockX += dx
                lockY += dy
                if max(abs(lockX), abs(lockY)) < 4 {                    // still choosing: let the island see it too
                    if ended { gestureDecided = false; handsOff = false }
                    return false
                }
                gestureDecided = true
                handsOff = abs(lockY) > abs(lockX) * 1.1                // vertical swipes belong to the island
                    || (lockX > 0 && offset <= 0.5)                     // can't go further back
                    || (lockX < 0 && offset >= maxOffset - 0.5)         // can't go further forward
                if handsOff { return false }
                owning = true
                settleTask?.cancel()
                push(lockX)                                             // the movement made while choosing
                lastEventTime = e.timestamp
                if ended { release() } else { scheduleSettle() }
                return true
            }
            if handsOff {
                if ended { gestureDecided = false; handsOff = false }
                return false
            }
            owning = true
            if dx != 0 { push(dx); track(dx, at: e.timestamp) }
            if ended { release(); gestureDecided = false } else { scheduleSettle() }
            return true
        }
        // A plain mouse wheel: one item per notch, either axis.
        let raw = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
        guard raw != 0 else { return true }
        settleTask?.cancel()
        let unit = pitch > 0 ? pitch : 40
        let base = (offset / unit).rounded() * unit
        let target = snapped(base + (raw > 0 ? -unit : unit))
        withAnimation(.spring(duration: 0.38, bounce: 0.12)) { offset = target }
        return true
    }

    func drag(_ dx: CGFloat) {
        settleTask?.cancel()
        if dragStart == nil { dragStart = offset }
        dragMoved = true
        var next = (dragStart ?? 0) - dx
        if next < 0 { next *= 0.4 }
        else if next > maxOffset { next = maxOffset + (next - maxOffset) * 0.4 }
        offset = next
    }

    func endDrag(predicted dx: CGFloat) {
        let start = dragStart ?? offset
        dragStart = nil
        withAnimation(.spring(duration: 0.5, bounce: 0.2)) { offset = snapped(start - dx) }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            self?.dragMoved = false
        }
    }
}

/// Clips only left/right (the viewport) and leaves generous room above and below,
/// so shadows, hover growth and edit badges are never cropped.
struct VExpanded: Shape {
    let extra: CGFloat
    func path(in r: CGRect) -> Path {
        Path(CGRect(x: r.minX, y: r.minY - extra, width: r.width, height: r.height + extra * 2))
    }
}

// MARK: View

struct HScroller<Content: View>: View {
    @StateObject private var engine = ScrollEngine()
    @Environment(\.pageScroll) private var pageScroll
    let centered: Bool
    let pitch: CGFloat
    let showsThumb: Bool
    let dragScrolls: Bool
    let width: CGFloat?
    let content: Content

    /// `width` is the width of the visible window onto the row. Pass it whenever it is known: without it the
    /// viewport takes the row's own width (a flexible frame grows to fit fixed-size content), and then there is
    /// nothing to scroll.
    init(centered: Bool = false, pitch: CGFloat = 0, showsThumb: Bool = false, dragScrolls: Bool = true,
         width: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.centered = centered
        self.pitch = pitch
        self.showsThumb = showsThumb
        self.dragScrolls = dragScrolls
        self.width = width
        self.content = content()
    }

    var body: some View {
        let fadeLeft = engine.canScrollBack
        let fadeRight = engine.canScrollForward
        content
            .environmentObject(engine)
            .environment(\.scrollEngine, engine)
            .fixedSize()
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { engine.contentW = g.size.width }
                    .onChange(of: g.size.width) { _, w in engine.contentW = w }
            })
            .offset(x: engine.pad - engine.offset)
            .modifier(ViewportFrame(width: width))
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { engine.viewW = g.size.width }
                    .onChange(of: g.size.width) { _, w in engine.viewW = w }
            })
            // Scroll events for this area. If the row can't use one (everything fits) it goes to the island.
            .background(ScrollCatcher { event in engine.handle(event) || pageScroll(event) })
            .clipShape(VExpanded(extra: 40))
            .mask(
                LinearGradient(stops: [
                    .init(color: fadeLeft ? Color.clear : Color.black, location: 0),
                    .init(color: Color.black, location: 0.07),
                    .init(color: Color.black, location: 0.93),
                    .init(color: fadeRight ? Color.clear : Color.black, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                .padding(.vertical, -40)
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { engine.drag($0.translation.width) }
                    .onEnded { engine.endDrag(predicted: $0.predictedEndTranslation.width) },
                including: dragScrolls ? .all : .none
            )
            .overlay(alignment: .leading) {
                if engine.canScrollBack { chevron("chevron.left", items: -3) }
            }
            .overlay(alignment: .trailing) {
                if engine.canScrollForward { chevron("chevron.right", items: 3) }
            }
            .overlay(alignment: .bottom) {
                if showsThumb { ScrollThumb(engine: engine).offset(y: 14) }
            }
            .onAppear {
                engine.centered = centered
                engine.pitch = pitch
            }
    }

    private func chevron(_ symbol: String, items: Int) -> some View {
        Button { engine.nudge(items) } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.9))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.16)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.12))
        .padding(.horizontal, 6)
        .transition(.opacity)
        .accessibilityLabel(items < 0 ? "Scroll back" : "Scroll forward")
    }
}

/// Tiny position indicator under a scrolling row (only visible when it can scroll).
struct ScrollThumb: View {
    @ObservedObject var engine: ScrollEngine
    var body: some View {
        if engine.maxOffset > 0 {
            let frac = min(1, max(0, engine.offset / engine.maxOffset))
            Capsule()
                .fill(Color.white.opacity(0.12))
                .frame(width: 34, height: 3)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.7))
                        .frame(width: 12, height: 3)
                        .offset(x: 22 * frac)
                }
        }
    }
}

/// Carousel feel: icons shrink, fade and sink slightly toward the edges of the row, so scrolling
/// reads as a smooth arc. Only active when the row actually scrolls.
struct Fisheye: ViewModifier {
    @EnvironmentObject var scroll: ScrollEngine
    let index: Int

    func body(content: Content) -> some View {
        let on = scroll.maxOffset > 0
        let unit = scroll.pitch > 0 ? scroll.pitch : 84
        let cx = scroll.pad + 44 + CGFloat(index) * unit - scroll.offset     // 20 inset + half a 48pt cell
        let half = max(1, scroll.viewW / 2)
        let norm = min(1, abs((cx - half) / half))
        let n = Double(norm)
        content
            .scaleEffect(on ? 1.03 - 0.14 * CGFloat(pow(n, 1.5)) : 1)
            .opacity(on ? 1 - 0.40 * pow(n, 2.2) : 1)
            .offset(y: on ? 5 * norm * norm : 0)
    }
}


/// The visible window onto a scrolling row: exactly `width` wide when it is known, otherwise as wide as the
/// parent offers.
struct ViewportFrame: ViewModifier {
    let width: CGFloat?

    func body(content: Content) -> some View {
        if let width {
            content.frame(width: width, alignment: .leading)
        } else {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
