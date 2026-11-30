import SwiftUI
import AppKit

/// Drives a horizontal scroller. It listens to scroll events itself (so it works while the panel is
/// not the key window), accepts vertical swipes and mouse wheels too, snaps to whole icons with a
/// spring, bounces at the edges, and supports click-and-drag.
@MainActor
final class ScrollEngine: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var contentW: CGFloat = 0 { didSet { syncZone() } }
    @Published var viewW: CGFloat = 0 { didSet { syncZone() } }
    @Published var centered = false
    @Published var pitch: CGFloat = 0
    var frame: CGRect = .zero { didSet { syncZone() } }   // in the window's top-left coordinate space
    /// Frames of every row that can currently scroll; island-level swipes ignore them.
    static var zones: [ObjectIdentifier: CGRect] = [:]
    var hovering = false
    var dragMoved = false              // true while/just after a drag, so a drag never launches an app
    private var monitor: Any?
    private var dragStart: CGFloat?
    private var settleTask: Task<Void, Never>?

    var maxOffset: CGFloat { max(0, contentW - viewW) }
    var pad: CGFloat { centered ? max(0, (viewW - contentW) / 2) : 0 }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        settleTask?.cancel()
        ScrollEngine.zones[ObjectIdentifier(self)] = nil
    }

    private func syncZone() {
        ScrollEngine.zones[ObjectIdentifier(self)] = maxOffset > 0 ? frame : nil
    }

    /// Nearest icon boundary (or the very end), within the scrollable range.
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

    private func scheduleSettle() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    // MARK: Trackpad / mouse wheel

    private func isOver(_ e: NSEvent) -> Bool {
        if hovering { return true }
        guard let cv = e.window?.contentView else { return false }
        let p = e.locationInWindow
        return frame.contains(CGPoint(x: p.x, y: cv.bounds.height - p.y))
    }

    private func handle(_ e: NSEvent) -> Bool {
        guard maxOffset > 0, isOver(e) else { return false }
        // Either axis scrolls it (a vertical swipe or a plain mouse wheel moves the row sideways).
        let raw = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
        if e.hasPreciseScrollingDeltas {
            if raw != 0 {
                var step = -raw
                let next = offset + step
                if next < 0 || next > maxOffset { step *= 0.4 }      // elastic resistance past the edges
                offset += step
            }
            scheduleSettle()
        } else if raw != 0 {
            settleTask?.cancel()
            let unit = pitch > 0 ? pitch : 40
            let base = (offset / unit).rounded() * unit
            let target = snapped(base + (raw > 0 ? -unit : unit))    // one icon per wheel notch
            withAnimation(.spring(duration: 0.38, bounce: 0.12)) { offset = target }
        }
        return true
    }

    // MARK: Click-and-drag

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

struct HScroller<Content: View>: View {
    @StateObject private var engine = ScrollEngine()
    let centered: Bool
    let pitch: CGFloat
    let showsThumb: Bool
    let content: Content
    init(centered: Bool = false, pitch: CGFloat = 0, showsThumb: Bool = false, @ViewBuilder content: () -> Content) {
        self.centered = centered
        self.pitch = pitch
        self.showsThumb = showsThumb
        self.content = content()
    }

    var body: some View {
        let fadeLeft = engine.offset > 2
        let fadeRight = engine.offset < engine.maxOffset - 2
        content
            .environmentObject(engine)
            .fixedSize()
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { engine.contentW = g.size.width }
                    .onChange(of: g.size.width) { _, w in engine.contentW = w }
            })
            .offset(x: engine.pad - engine.offset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear {
                        engine.viewW = g.size.width
                        engine.frame = g.frame(in: .global)
                    }
                    .onChange(of: g.size.width) { _, w in engine.viewW = w }
                    .onChange(of: g.frame(in: .global)) { _, f in engine.frame = f }
            })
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
            .onHover { engine.hovering = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { engine.drag($0.translation.width) }
                    .onEnded { engine.endDrag(predicted: $0.predictedEndTranslation.width) }
            )
            .onAppear {
                engine.centered = centered
                engine.pitch = pitch
                engine.start()
            }
            .onDisappear { engine.stop() }
            .overlay(alignment: .bottom) {
                if showsThumb { ScrollThumb(engine: engine).offset(y: 14) }
            }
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
        let unit = scroll.pitch > 0 ? scroll.pitch : 62
        let cx = scroll.pad + 28 + CGFloat(index) * unit - scroll.offset
        let half = max(1, scroll.viewW / 2)
        let norm = min(1, abs((cx - half) / half))
        let n = Double(norm)
        content
            .scaleEffect(on ? 1.03 - 0.14 * CGFloat(pow(n, 1.5)) : 1)
            .opacity(on ? 1 - 0.40 * pow(n, 2.2) : 1)
            .offset(y: on ? 5 * norm * norm : 0)
    }
}
