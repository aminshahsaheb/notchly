import SwiftUI
import AppKit

enum NotchTab: String, CaseIterable, Identifiable {
    case home, timer, shelf, clipboard, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .timer: return "Timer"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        case .system: return "System"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .timer: return "timer"
        case .shelf: return "tray.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .system: return "cpu"
        }
    }

    /// The pages that are switched on in Settings (Home is always on).
    static var enabled: [NotchTab] {
        let raw = UserDefaults.standard.string(forKey: "modules") ?? Defaults.modules
        let on = Set(raw.split(separator: ",").map(String.init))
        return allCases.filter { $0 == .home || on.contains($0.rawValue) }
    }

    /// How much wider than the notch the head must be to hold the page icons beside the camera.
    static var headExtra: CGFloat {
        let n = CGFloat(enabled.count)
        return 2 * (n * 26 + (n - 1) * 2 + 30)
    }
}

/// One palette (an aurora: analogous hues) shared by the rim light, the glow and the accents.
enum DS {
    static let blue = Color(red: 0.36, green: 0.56, blue: 1.00)
    static let violet = Color(red: 0.62, green: 0.46, blue: 1.00)
    static let rose = Color(red: 1.00, green: 0.46, blue: 0.66)
    /// Activity accents, like iOS: timers are amber, charging is green.
    static let amber = Color(red: 1.00, green: 0.62, blue: 0.04)
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let alert = Color(red: 1.00, green: 0.27, blue: 0.23)

    enum Springs {
        /// Pressing the island's surface.
        static let press = Animation.spring(response: 0.25, dampingFraction: 0.6)
    }
}

/// Opening has a little overshoot (alive); closing is tighter (decisive). Reduce Motion gets plain fades.
/// A number from the design lab (Settings), or its default.
func labValue(_ key: String, _ fallback: Double) -> Double {
    (UserDefaults.standard.object(forKey: key) as? Double) ?? fallback
}

enum Motion: String, CaseIterable, Identifiable {
    case smooth, snappy, bouncy
    var id: String { rawValue }
    var title: String { self == .bouncy ? "Playful" : rawValue.capitalized }

    /// Width and height get their own springs. Opening, the width leads and the height follows a hair
    /// later, so the island stretches sideways first and then drops: the Dynamic Island's squash-and-stretch.
    func width(opening: Bool, reduced: Bool) -> Animation {
        if reduced { return opening ? .easeOut(duration: 0.2) : .easeIn(duration: 0.15) }
        switch (self, opening) {
        case (.smooth, true): return .spring(response: labValue("labOpenResponse", 0.38), dampingFraction: labValue("labOpenDamping", 0.76))
        case (.smooth, false): return .spring(response: 0.36, dampingFraction: 0.92)
        case (.snappy, true): return .spring(response: 0.30, dampingFraction: 0.82)
        case (.snappy, false): return .spring(response: 0.26, dampingFraction: 0.95)
        case (.bouncy, true): return .spring(response: 0.46, dampingFraction: 0.58)
        case (.bouncy, false): return .spring(response: 0.40, dampingFraction: 0.78)
        }
    }

    func height(opening: Bool, reduced: Bool) -> Animation {
        if reduced { return opening ? .easeOut(duration: 0.2) : .easeIn(duration: 0.15) }
        switch (self, opening) {
        case (.smooth, true): return .spring(response: labValue("labOpenResponse", 0.38) + 0.08, dampingFraction: labValue("labOpenDamping", 0.76) + 0.04).delay(0.03)
        case (.smooth, false): return .spring(response: 0.34, dampingFraction: 0.92)
        case (.snappy, true): return .spring(response: 0.36, dampingFraction: 0.84).delay(0.03)
        case (.snappy, false): return .spring(response: 0.26, dampingFraction: 0.95)
        case (.bouncy, true): return .spring(response: 0.56, dampingFraction: 0.62).delay(0.05)
        case (.bouncy, false): return .spring(response: 0.38, dampingFraction: 0.8)
        }
    }

    func open(reduced: Bool) -> Animation {
        if reduced { return .easeOut(duration: 0.2) }
        switch self {
        case .smooth: return .spring(duration: 0.46, bounce: 0.18)
        case .snappy: return .spring(duration: 0.36, bounce: 0.10)
        case .bouncy: return .spring(duration: 0.60, bounce: 0.36)
        }
    }
    func close(reduced: Bool) -> Animation {
        if reduced { return .easeIn(duration: 0.15) }
        switch self {
        case .smooth: return .spring(duration: 0.40, bounce: 0.0)
        case .snappy: return .spring(duration: 0.30, bounce: 0.0)
        case .bouncy: return .spring(duration: 0.48, bounce: 0.16)
        }
    }
}

// MARK: The island silhouette

/// One continuous black body that GROWS out of the notch: the head keeps the notch's width, smooth
/// S-curved shoulders flare into the wide body, and the belly hangs slightly like a drop.
/// w and t are the width and height progress (0 = the hardware notch, 1 = fully open); they are animated
/// separately so the island can stretch before it drops. c grows "wings" beside the closed notch (the
/// compact live-activity state); they merge into the head as the island opens.
/// The bottom corners are superellipses, Apple's "continuous" corners, not plain circular arcs.
struct IslandShape: Shape {
    var w: CGFloat
    var t: CGFloat
    var c: CGFloat
    let notchW: CGFloat
    let notchH: CGFloat
    let headW: CGFloat
    let bodyW: CGFloat
    let height: CGFloat
    let sag: CGFloat
    let wing: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { .init(.init(w, t), c) }
        set {
            w = newValue.first.first
            t = newValue.first.second
            c = newValue.second
        }
    }

    /// A quarter superellipse (exponent 4) from `a` to `b`, rounding the sharp corner `corner`.
    private func addContinuousCorner(_ p: inout Path, from a: CGPoint, to b: CGPoint, corner: CGPoint) {
        let r = hypot(a.x - corner.x, a.y - corner.y)
        guard r > 0.5 else { p.addLine(to: b); return }
        let e1 = CGPoint(x: (a.x - corner.x) / r, y: (a.y - corner.y) / r)
        let e2 = CGPoint(x: (b.x - corner.x) / r, y: (b.y - corner.y) / r)
        let o = CGPoint(x: corner.x + r * (e1.x + e2.x), y: corner.y + r * (e1.y + e2.y))
        let exponent: CGFloat = 4
        let steps = 20
        for i in 1...steps {
            let theta = CGFloat(i) / CGFloat(steps) * .pi / 2
            let s1 = pow(sin(theta), 2 / exponent)
            let s2 = pow(cos(theta), 2 / exponent)
            p.addLine(to: CGPoint(x: o.x - r * (s1 * e1.x + s2 * e2.x),
                                  y: o.y - r * (s1 * e1.y + s2 * e2.y)))
        }
    }

    // Left open on purpose (it never returns along the top edge), so stroking it lights only the
    // outline that is visible. Filling closes it implicitly.
    func path(in r: CGRect) -> Path {
        let kw = max(0, w)
        let kt = max(0, t)
        let kwc = min(kw, 1)
        let ktc = min(kt, 1)
        let cc = max(0, min(c, 1.2)) * (1 - kwc)
        let nw = notchW + 2 * wing * cc
        let cx = r.midX
        let top = r.minY
        let hw = nw + (headW - nw) * kw
        let bw = nw + (bodyW - nw) * kw
        let h = notchH + (height - sag - notchH) * kt
        let belly = sag * ktc
        let ear = 10 * kwc + 6 * cc
        let br = 8 + 4 * cc + 30 * ktc
        let yA = min(notchH - 10, h - br - 1)
        let yB = min(yA + 42 * kt, h - br)
        let s = (yB - yA) * 0.62

        var p = Path()
        p.move(to: CGPoint(x: cx - hw / 2 - ear, y: top))
        p.addQuadCurve(to: CGPoint(x: cx - hw / 2, y: top + ear), control: CGPoint(x: cx - hw / 2, y: top))
        p.addLine(to: CGPoint(x: cx - hw / 2, y: top + yA))
        p.addCurve(to: CGPoint(x: cx - bw / 2, y: top + yB),
                   control1: CGPoint(x: cx - hw / 2, y: top + yA + s),
                   control2: CGPoint(x: cx - bw / 2, y: top + yB - s))
        let leftStart = CGPoint(x: cx - bw / 2, y: top + h - br)
        p.addLine(to: leftStart)
        addContinuousCorner(&p, from: leftStart,
                            to: CGPoint(x: cx - bw / 2 + br, y: top + h),
                            corner: CGPoint(x: cx - bw / 2, y: top + h))
        let rightStart = CGPoint(x: cx + bw / 2 - br, y: top + h)
        p.addQuadCurve(to: rightStart, control: CGPoint(x: cx, y: top + h + 2 * belly))
        addContinuousCorner(&p, from: rightStart,
                            to: CGPoint(x: cx + bw / 2, y: top + h - br),
                            corner: CGPoint(x: cx + bw / 2, y: top + h))
        p.addLine(to: CGPoint(x: cx + bw / 2, y: top + yB))
        p.addCurve(to: CGPoint(x: cx + hw / 2, y: top + yA),
                   control1: CGPoint(x: cx + bw / 2, y: top + yB - s),
                   control2: CGPoint(x: cx + hw / 2, y: top + yA + s))
        p.addLine(to: CGPoint(x: cx + hw / 2, y: top + ear))
        p.addQuadCurve(to: CGPoint(x: cx + hw / 2 + ear, y: top), control: CGPoint(x: cx + hw / 2, y: top))
        return p
    }
}

// MARK: Light

/// Aurora rim light. The outline draws itself around the silhouette as it opens and keeps gently
/// breathing. While closed it traces the hardware notch as the cursor gets close.
/// Performance rule: the blurred layers must not change from frame to frame. A blur is the most expensive
/// thing on this screen; with a static gradient the GPU keeps it cached and only the opacity moves.
struct RimLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("labGlow") private var labGlow = 0.14
    @AppStorage("labEdge") private var labEdge = 0.42
    @AppStorage("labLip") private var labLip = 0.55
    @EnvironmentObject var sheen: SheenModel
    let shape: IslandShape
    let drawn: CGFloat
    let strength: CGFloat
    let palette: [Color]          // left, centre, right
    let size: CGSize              // the island's frame, to aim the highlight at the cursor
    let pulseAt: Date

    var body: some View {
        let p = palette.count >= 3 ? palette : [Color.white, Color.white, Color.white]
        // Angular gradients start at 3 o'clock and run clockwise: right, bottom, left, top, right.
        let base = AngularGradient(colors: [p[2], p[1], p[0], p[1], p[2]], center: .center)
        // A bright wedge that points at the cursor: the edge lights up where you are (a crisp line, no blur).
        let active = sheen.point.x > -100
        let aim = atan2(Double(sheen.point.y - size.height / 2), Double(sheen.point.x - size.width / 2)) * 180 / .pi
        let hot = AngularGradient(stops: [
            .init(color: Color.white.opacity(0), location: 0),
            .init(color: Color.white.opacity(0.95), location: 0.06),
            .init(color: Color.white.opacity(0), location: 0.12),
            .init(color: Color.white.opacity(0), location: 1)
        ], center: .center, angle: .degrees(aim - 21))
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1.0 / 24)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let breathe = reduceMotion ? 1 : 0.86 + 0.14 * sin(t * 0.9)                       // the light slowly breathes
            let since = ctx.date.timeIntervalSince(pulseAt)
            let pulse = (reduceMotion || since >= 2.5) ? 0 : exp(-since * 2.2)                // a flash on events, decaying
            ZStack {
                shape.trim(from: 0, to: drawn)
                    .stroke(base, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .blur(radius: 8)
                    .opacity(labGlow)
                shape.trim(from: 0, to: drawn)
                    .stroke(base, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    .opacity(labEdge)
                // The glass lip: a crisp white edge, brightest at the top, like light catching the edge of a pane.
                shape.trim(from: 0, to: drawn)
                    .stroke(LinearGradient(colors: [Color.white.opacity(labLip), Color.white.opacity(0.08)],
                                           startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                shape.trim(from: 0, to: drawn)
                    .stroke(hot, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .opacity(active ? 0.65 : 0)
                if pulse > 0.02 {
                    shape.trim(from: 0, to: drawn)
                        .stroke(base, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .blur(radius: 6)
                        .opacity(pulse)
                }
            }
            .opacity(strength * breathe)
        }
        .allowsHitTesting(false)
    }
}

/// Slow northern-lights glow living at the bottom of the black.
struct AuroraGlow: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle().fill(DS.blue).frame(width: 190, height: 190)
                    .offset(x: CGFloat(sin(t * 0.5)) * 150 - 170, y: CGFloat(cos(t * 0.4)) * 10)
                Circle().fill(DS.violet).frame(width: 220, height: 220)
                    .offset(x: CGFloat(sin(t * 0.35 + 2)) * 140, y: CGFloat(cos(t * 0.3)) * 14 + 8)
                Circle().fill(DS.rose).frame(width: 190, height: 190)
                    .offset(x: CGFloat(sin(t * 0.45 + 4)) * 150 + 170, y: CGFloat(cos(t * 0.5 + 1)) * 10)
            }
            .blur(radius: 46)
            .opacity(0.40)
        }
        .mask(LinearGradient(colors: [Color.clear, Color.white], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

/// The black is polished obsidian: a soft highlight follows the cursor across its surface.
struct Sheen: View {
    @EnvironmentObject var model: SheenModel
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color.white.opacity(0.11), Color.clear],
                                 center: .center, startRadius: 0, endRadius: 150))
            .frame(width: 300, height: 300)
            .position(x: model.point.x, y: model.point.y)
            .animation(.easeOut(duration: 0.22), value: model.point)
            .allowsHitTesting(false)
    }
}

// MARK: Motion building blocks

struct Reveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shown: Bool
    let delay: Double
    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: shown)
        } else {
            content
                .opacity(shown ? 1 : 0)
                .blur(radius: shown ? 0 : 8)
                .offset(y: shown ? 0 : -8)
                .animation(.spring(duration: 0.42, bounce: 0.12).delay(delay), value: shown)
        }
    }
}
struct Slide: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shown: Bool
    let from: CGFloat
    let delay: Double
    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: shown)
        } else {
            content
                .offset(x: shown ? 0 : from)
                .opacity(shown ? 1 : 0)
                .blur(radius: shown ? 0 : 8)
                .animation(.spring(duration: 0.6, bounce: 0.25).delay(delay), value: shown)
        }
    }
}
struct DropIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shown: Bool
    let delay: Double
    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: shown)
        } else {
            content
                .offset(y: shown ? 0 : -28)
                .scaleEffect(shown ? 1 : 0.86, anchor: .top)
                .opacity(shown ? 1 : 0)
                .blur(radius: shown ? 0 : 8)
                .animation(.spring(duration: 0.52, bounce: 0.22).delay(delay), value: shown)
        }
    }
}
struct Pop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shown: Bool
    let index: Int
    let base: Double
    func body(content: Content) -> some View {
        if reduceMotion {
            content
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: shown)
        } else {
            content
                .scaleEffect(shown ? 1 : 0.5)
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 10)
                .animation(.spring(duration: 0.42, bounce: 0.3).delay(base + 0.03 * Double(index)), value: shown)
        }
    }
}
struct Parallax: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var model: SheenModel
    @AppStorage("openWidth") private var openWidth = Defaults.openWidth
    @AppStorage("openHeight") private var openHeight = Defaults.openHeight
    let amount: CGFloat

    func body(content: Content) -> some View {
        let active = model.point.x > -100 && !reduceMotion
        let dx: CGFloat = active ? max(-1, min(1, (model.point.x - openWidth / 2) / (openWidth / 2))) : 0
        let dy: CGFloat = active ? max(-1, min(1, (model.point.y - openHeight / 2) / (openHeight / 2))) : 0
        content
            .offset(x: -dx * amount, y: -dy * amount * 0.6)
            .animation(.easeOut(duration: 0.3), value: model.point)
    }
}

struct BlurScale: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? 0.985 : 1)
            .blur(radius: active ? 4 : 0)
            .opacity(active ? 0 : 1)
    }
}

extension AnyTransition {
    static var blurScale: AnyTransition {
        .modifier(active: BlurScale(active: true), identity: BlurScale(active: false))
    }
}

extension View {
    func reveal(_ shown: Bool, delay: Double) -> some View { modifier(Reveal(shown: shown, delay: delay)) }
    func slide(_ shown: Bool, from: CGFloat, delay: Double) -> some View { modifier(Slide(shown: shown, from: from, delay: delay)) }
    func dropIn(_ shown: Bool, delay: Double) -> some View { modifier(DropIn(shown: shown, delay: delay)) }
    func pop(_ shown: Bool, index: Int, base: Double = 0.3) -> some View {
        modifier(Pop(shown: shown, index: index, base: base))
    }
    func parallax(_ amount: CGFloat) -> some View { modifier(Parallax(amount: amount)) }
}

/// Dock-like hover magnification + springy press.
struct HoverPressStyle: ButtonStyle {
    var hoverScale: CGFloat = 1.12

    func makeBody(configuration: Configuration) -> some View {
        Inner(configuration: configuration, hoverScale: hoverScale)
    }

    private struct Inner: View {
        let configuration: ButtonStyleConfiguration
        let hoverScale: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.9 : (hovering ? hoverScale : 1))
                .brightness(hovering ? 0.08 : 0)
                .animation(.spring(duration: 0.3, bounce: 0.4), value: hovering)
                .animation(.spring(duration: 0.22, bounce: 0.2), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

struct ZoneLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(.secondary)
    }
}

/// A glowing hairline that fades out at both ends: the "floor" things stand on.
struct FloorLine: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(stops: [
                .init(color: Color.clear, location: 0),
                .init(color: Color.white.opacity(0.24), location: 0.14),
                .init(color: Color.white.opacity(0.24), location: 0.86),
                .init(color: Color.clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing))
            .frame(height: 1)
            .shadow(color: DS.violet.opacity(0.55), radius: 5)
            .allowsHitTesting(false)
    }
}

struct ChipButton: View {
    let title: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(active ? 0.24 : 0.10)))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.06))
    }
}

// MARK: Glass

/// Real behind-window blur that stays "active" even though our panel never becomes key.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// The trick that joins a black hardware notch to a glass island: the island is pure black where it
/// touches the notch and dissolves, through an eased gradient (no visible edge), into the frosted glass
/// below, with a soft drop of ink hanging under the camera. The black never ends, it just thins out.
struct InkFade: View {
    let headH: CGFloat
    let total: CGFloat

    var body: some View {
        let a = (headH + 4) / total
        let b = (headH + 66) / total
        ZStack {
            LinearGradient(stops: [
                .init(color: Color.black, location: 0),
                .init(color: Color.black, location: a),
                .init(color: Color.black.opacity(0.88), location: a + (b - a) * 0.25),
                .init(color: Color.black.opacity(0.56), location: a + (b - a) * 0.50),
                .init(color: Color.black.opacity(0.22), location: a + (b - a) * 0.75),
                .init(color: Color.clear, location: b)
            ], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color.black.opacity(0.62), Color.clear],
                           center: UnitPoint(x: 0.5, y: a), startRadius: 0, endRadius: 150)
                .scaleEffect(x: 1.8, y: 1, anchor: UnitPoint(x: 0.5, y: a))
        }
        .allowsHitTesting(false)
    }
}

/// A Control-Center-style tile: a lighter sheet of glass inside the glass, with a hairline specular edge.
/// Its radius is concentric with the island's (island 38 − inset 14 = 24).
struct Tile: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("labTileFill") private var tileFill = 0.08
    @AppStorage("labTileBorder") private var tileBorder = 0.24
    var tint: Color?
    var radius: CGFloat = 24

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let high = contrast == .increased          // "Increase contrast" in Accessibility settings
        content
            .background {
                ZStack {
                    shape.fill(Color.white.opacity(high ? 0.12 : tileFill))
                    if let tint { shape.fill(tint.opacity(high ? 0.12 : 0.14)) }
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(high ? 0.50 : tileBorder), Color.white.opacity(high ? 0.20 : 0.05)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: high ? 1 : 0.75)
            }
    }
}

extension View {
    func tile(tint: Color? = nil) -> some View { modifier(Tile(tint: tint)) }
}

// MARK: Root

enum Metrics {
    /// Width of each "wing" the notch grows beside itself while a live activity is running.
    static let wing: CGFloat = 66
}

struct NotchRoot: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var timer = TimerModel.shared
    @ObservedObject private var music = NowPlayingModel.shared
    @ObservedObject private var wallpaper = WallpaperPalette.shared
    @ObservedObject private var privacy = PrivacyModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("openWidth") private var storedWidth = Defaults.openWidth
    @AppStorage("openHeight") private var storedHeight = Defaults.openHeight
    @AppStorage("motion") private var motionRaw = Defaults.motion
    @AppStorage("surface") private var surfaceRaw = Defaults.surface
    @AppStorage("labShadow") private var labShadow = 0.35
    @AppStorage("labHalo") private var labHalo = 0.20
    @AppStorage("musicWings") private var musicWings = Defaults.musicWings
    @AppStorage("modules") private var modules = Defaults.modules
    @AppStorage("smartRim") private var smartRim = Defaults.smartRim
    // Never smaller than the layout needs, whatever an older version saved.
    private var openWidth: CGFloat { CGFloat(max(storedWidth, Defaults.minWidth)) }
    private var openHeight: CGFloat { CGFloat(max(storedHeight, Defaults.minHeight)) }
    private var motion: Motion { Motion(rawValue: motionRaw) ?? .smooth }
    // "Reduce transparency" in Accessibility settings turns the glass into the opaque Obsidian surface.
    private var glass: Bool { surfaceRaw != "obsidian" && !reduceTransparency }
    private var liquid: Bool { surfaceRaw == "liquid" && !reduceTransparency }
    // Width and height progress are animated separately (see Motion.width / Motion.height).
    @State private var wProgress: CGFloat = 0
    @State private var hProgress: CGFloat = 0

    /// The glass itself. "Liquid Glass" is the real macOS 26 material, used when this build was made with
    /// Xcode 26 and the Mac runs macOS 26; everything else gets the frosted blur.
    @ViewBuilder
    private func glassBody(_ island: IslandShape) -> some View {
        #if compiler(>=6.2)
        if liquid, #available(macOS 26.0, *) {
            Color.clear
                .frame(width: openWidth, height: openHeight)
                .glassEffect(.regular, in: island)
        } else {
            VisualEffect()
        }
        #else
        VisualEffect()
        #endif
    }

    var body: some View {
        let _ = modules                                   // re-evaluate when pages are switched on or off
        let _ = privacy.active                            // ...and when a camera or microphone starts or stops
        let open = state.isOpen
        // Compact state (like the Dynamic Island): while a live activity runs, the closed notch grows wings;
        // a second activity splits off as a small bubble.
        let kinds: [ActivityKind] = open ? [] : activeKinds(state: state, musicWings: musicWings)
        let compact = !kinds.isEmpty
        // Anticipation: as the pointer nears a closed notch, black wings reach out of it, growing with the glow.
        let peek: CGFloat = (!open && !compact && state.hasNotch) ? state.glow : 0
        let island = IslandShape(w: wProgress, t: hProgress, c: compact ? 1 : peek * 0.45,
                                 notchW: state.notch.width, notchH: state.notch.height,
                                 headW: state.notch.width + NotchTab.headExtra, bodyW: openWidth,
                                 height: openHeight, sag: 12, wing: Metrics.wing)
        // Closed on a notched Mac with nothing going on: draw NOTHING, the hardware notch is already black.
        let visible: CGFloat = (open || compact) ? 1 : (state.hasNotch ? peek : state.glow)
        // Glass fades in as the island grows, so the compact wings and the first frames stay pure black.
        let glassAmount: Double = glass ? Double(min(1, max(0, hProgress * 1.25))) : 0
        let bevel: LinearGradient = glass
            ? LinearGradient(stops: [
                .init(color: Color.clear, location: 0),
                .init(color: Color.white.opacity(0.0), location: 0.12),
                .init(color: Color.white.opacity(0.34), location: 0.55),
                .init(color: Color.white.opacity(0.14), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color.white.opacity(0.12), Color.clear], startPoint: .top, endPoint: .bottom)
        // The edge light is smart: music → artwork colour, timer → amber, charging → green, else the wallpaper.
        let palette: [Color] = smartRim
            ? RimPalette.colors(timer: timer, charging: state.chargingFlash, low: state.lowBatteryFlash, music: music, wallpaper: wallpaper.colors)
            : [Color.white, Color.white, Color.white]
        let rimKey = smartRim ? RimPalette.key(timer: timer, charging: state.chargingFlash, low: state.lowBatteryFlash, music: music) : "neutral"

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                // Base: pure black. It is what the notch is, and what the compact wings are.
                Color.black
                if glass {
                    ZStack {
                        glassBody(island)
                        Color.black.opacity(liquid ? 0.10 : 0.20)      // contrast scrim, like Control Center in dark mode
                        LinearGradient(colors: [Color.white.opacity(0.10), Color.clear],
                                       startPoint: .top, endPoint: .center)
                        InkFade(headH: state.notch.height, total: openHeight)
                    }
                    .opacity(glassAmount)
                } else {
                    // Obsidian: pure black at the top, a faint blue depth lower down.
                    LinearGradient(colors: [Color.black, Color(red: 0.035, green: 0.035, blue: 0.07)],
                                   startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.15), Color.clear],
                                   center: UnitPoint(x: 0.5, y: 0.85), startRadius: 0, endRadius: 330)
                        .mask(LinearGradient(colors: [Color.clear, Color.white],
                                             startPoint: UnitPoint(x: 0.5, y: 0.25), endPoint: UnitPoint(x: 0.5, y: 0.7)))
                }
                if compact, let first = kinds.first {
                    CompactWings(kind: first)
                        .frame(width: state.notch.width + 2 * Metrics.wing, height: state.notch.height)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                }
                if open {
                    // Two-finger swipes anywhere on the island (rows that scroll take theirs first).
                    ScrollCatcher { state.onPageScroll($0) }
                    // Pressing the island's own surface squishes it like a physical button (buttons keep their taps).
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { _ in if !state.pressed { state.pressed = true } }
                            .onEnded { _ in state.pressed = false })
                    if !glass {
                        AuroraGlow()
                            .frame(width: openWidth, height: 130)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .transition(.opacity)
                    }
                    OpenSweep(width: openWidth)
                    Sheen()
                        .frame(width: openWidth, height: openHeight)
                    // The pages sit side by side and slide with your fingers (a pager). Only the page you are on
                    // and the one you are dragging toward are built.
                    PagerView(pager: state.pager, initial: state.tab, width: openWidth, height: openHeight)
                        .environment(\.pageScroll, { state.onPageScroll($0) })
                        .transition(.opacity.animation(.easeOut(duration: 0.12)))
                    HeadBar()
                        .transition(.opacity.animation(.easeOut(duration: 0.2).delay(0.05)))
                }
                // Real glass has a soft bright bevel just inside its edge (light bending at the rim).
                if glass && !liquid {
                    island.stroke(Color.white.opacity(0.13), lineWidth: 9)
                        .blur(radius: 5)
                        .opacity(glassAmount)
                        .allowsHitTesting(false)
                }
                // Inner bevel: a hairline of light on the inside of the edge makes the slab feel physical.
                island.stroke(bevel, lineWidth: glass ? 1.4 : 1.5)
                    .allowsHitTesting(false)
            }
            .frame(width: openWidth, height: openHeight, alignment: .top)
            .clipShape(island)
            .shadow(color: .black.opacity(open ? labShadow : 0), radius: 16, y: 8)   // one shadow: each one is an offscreen blur
            .shadow(color: (palette.count > 1 ? palette[1] : Color.white).opacity(open ? labHalo : 0), radius: 34, y: 18)   // a halo in the activity's colour
            .opacity(visible)

            if open || state.glow > 0 {
                RimLight(shape: island, drawn: open ? 1 : state.glow, strength: open ? 1 : state.glow,
                         palette: palette, size: CGSize(width: openWidth, height: openHeight), pulseAt: state.pulseAt)
                    .id(rimKey)
                    .transition(.opacity)
                    .frame(width: openWidth, height: openHeight, alignment: .top)
            }

            // The Dynamic Island's "minimal" state: a second activity splits off as a small bubble.
            if kinds.count > 1 {
                ActivityBubble(kind: kinds[1])
                    .frame(width: state.notch.height, height: state.notch.height)
                    .offset(x: state.notch.width / 2 + Metrics.wing + 6 + state.notch.height / 2)
                    .transition(.scale(scale: 0.2, anchor: .leading).combined(with: .opacity))
            }
        }
        .scaleEffect(state.pressed ? 0.988 : 1, anchor: .top)
        .animation(DS.Springs.press, value: state.pressed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Order matters: the nearer modifier wins when both values change together (compact → open).
        .animation(open ? motion.open(reduced: reduceMotion) : motion.close(reduced: reduceMotion), value: open)
        .animation(.spring(duration: 0.5, bounce: 0.28), value: compact)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: kinds.count)
        .animation(.easeInOut(duration: 0.6), value: rimKey)
        .animation(.easeOut(duration: 0.18), value: state.glow)
        .onChange(of: state.isOpen) { _, nowOpen in
            withAnimation(motion.width(opening: nowOpen, reduced: reduceMotion)) { wProgress = nowOpen ? 1 : 0 }
            withAnimation(motion.height(opening: nowOpen, reduced: reduceMotion)) { hProgress = nowOpen ? 1 : 0 }
        }
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

/// The pages you switched on, left of the camera; pin and settings right of it. The selection capsule glides.
struct HeadBar: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var updater = Updater.shared
    @AppStorage("modules") private var modules = Defaults.modules
    @Namespace private var ns

    var body: some View {
        let _ = modules
        HStack(spacing: 2) {
            ForEach(NotchTab.enabled) { t in
                let selected = state.tab == t
                Button {
                    guard state.tab != t else { return }
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    state.select(t)
                } label: {
                    Image(systemName: t.symbol)
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.5))
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.12)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(HoverPressStyle(hoverScale: 1.08))
                .accessibilityLabel(t.title)
            }
            Spacer(minLength: state.notch.width + 8)

            // Pin: keep the island open (it also stops closing when the cursor leaves).
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                withAnimation(.spring(duration: 0.35, bounce: 0.3)) { state.pinned.toggle() }
            } label: {
                Image(systemName: state.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(state.pinned ? 0 : 35))
                    .frame(width: 26, height: 24)
                    .foregroundStyle(state.pinned ? Color.white : Color.white.opacity(0.5))
                    .background {
                        if state.pinned { Capsule().fill(Color.white.opacity(0.2)) }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.08))
            .accessibilityLabel(state.pinned ? "Unpin" : "Keep open")

            Button { state.requestClose(); SettingsWindow.show() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 26, height: 24)
                    .foregroundStyle(Color.white.opacity(0.5))
                    .contentShape(Capsule())
                    // A glowing dot when an update is waiting.
                    .overlay(alignment: .topTrailing) {
                        if updater.isUpdateAvailable {
                            Circle()
                                .fill(DS.rose)
                                .frame(width: 7, height: 7)
                                .shadow(color: DS.rose.opacity(0.9), radius: 4)
                                .offset(x: -1, y: 1)
                        }
                    }
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.08))
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .frame(width: state.notch.width + NotchTab.headExtra, height: state.notch.height)
    }
}

// MARK: Pager

/// All the pages in a row, each exactly one island wide, positioned by the pager's progress.
/// Adding a page means adding a case to `NotchTab` and one line in `page(_:)`.
/// - Only the pager's own model is observed, so a swipe redraws the pages and nothing else.
/// - Pages stay alive once built (until the island closes): swiping back never rebuilds a page or replays
///   its entrance. Only the page showing when the island opened plays the entrance choreography; pages
///   that arrive by a swipe are simply there, so their content never fades in while they slide.
struct PagerView: View {
    @ObservedObject var pager: PagerModel
    @AppStorage("modules") private var modules = Defaults.modules
    @State private var initial: NotchTab
    let width: CGFloat
    let height: CGFloat

    init(pager: PagerModel, initial: NotchTab, width: CGFloat, height: CGFloat) {
        self.pager = pager
        self.width = width
        self.height = height
        _initial = State(initialValue: initial)
    }

    var body: some View {
        let _ = modules
        let tabs = NotchTab.enabled
        ZStack {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                let delta = CGFloat(index) - pager.progress
                let near = abs(delta) < 1.001
                if near || pager.built.contains(tab) {
                    let away = min(1, abs(delta))
                    page(tab)
                        .clipped()                                   // nothing of a page may spill onto its neighbour
                        .offset(x: delta * width)
                        .opacity(near ? 1 - Double(away) * 0.55 : 0)
                        .scaleEffect(1 - away * 0.05)
                        .allowsHitTesting(abs(delta) < 0.5)
                }
            }
        }
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func page(_ tab: NotchTab) -> some View {
        let arrivedBySwipe = tab != initial
        switch tab {
        case .home: HomeSurface(width: width, height: height, startShown: arrivedBySwipe)
        case .timer: TimerSurface(width: width, height: height, startShown: arrivedBySwipe)
        case .shelf: ShelfSurface(width: width, height: height, startShown: arrivedBySwipe)
        case .clipboard: ClipboardSurface(width: width, height: height, startShown: arrivedBySwipe)
        case .system: SystemSurface(width: width, height: height, startShown: arrivedBySwipe)
        }
    }
}

// MARK: Home: two glass tiles that follow the island's bell shape
//
//          [tabs]       ▮ notch ▮       [pin ⚙︎]
//        ┌──────── now playing / clock ────────┐      narrow, directly under the camera
//   ┌────┴─────────────────────────────────────┴────┐
//   │   icons standing on a glowing floor line      │   wide: the dock
//   └───────────────────────────────────────────────┘
//
// The menu bar already shows the time and the battery, so neither is a permanent fixture here:
// the hero is whatever is playing, and the clock is only the idle fallback.

struct HomeSurface: View {
    @EnvironmentObject var state: NotchState
    let width: CGFloat
    let height: CGFloat
    @State private var shown: Bool
    @ObservedObject private var music = NowPlayingModel.shared

    init(width: CGFloat, height: CGFloat, startShown: Bool = false) {
        self.width = width
        self.height = height
        _shown = State(initialValue: startShown)
    }

    private var showsPlayer: Bool { music.expanded && music.track != nil && music.track?.source != .system }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 6)
            if showsPlayer {
                ExpandedPlayer()
                    .transition(.blurScale)
            } else {
                homeTiles
            }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .animation(.spring(duration: 0.5, bounce: 0.18), value: showsPlayer)
        .onAppear { shown = true }
    }

    @ViewBuilder
    private var homeTiles: some View {
        VStack(spacing: 0) {
            HomeHero(shown: shown)
            Spacer().frame(height: 8)
            DockTier(shown: shown)
                .padding(.vertical, 6)
                .frame(width: 580, height: 92)
                .tile()
                .reveal(shown, delay: 0.08)
        }
    }
}

struct MediaButton: View {
    let symbol: String
    let key: MediaKey
    let big: Bool
    let label: String
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            Haptics.tap()
            NowPlayingModel.shared.send(key)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: big ? 18 : 14, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: taps)
                .foregroundStyle(big ? Color.black : Color.white.opacity(0.9))
                .frame(width: big ? 44 : 36, height: big ? 44 : 36)
                .background {
                    if big {
                        Circle().fill(Color.white)
                            .shadow(color: DS.violet.opacity(0.7), radius: 12)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.1))
        .accessibilityLabel(label)
    }
}

/// Icons stand on a glowing floor line and are reflected below it. "Edit" makes them wiggle with a
/// remove badge, and drag to reorder. Scrolls when there are more than fit.
/// Dragging an app to a new place in the dock (in Edit mode). The dragged icon follows the cursor, the others
/// slide out of its way as it passes them, the row scrolls by itself when the icon nears an edge, and the
/// order is saved when it is dropped.
@MainActor
final class ReorderModel: ObservableObject {
    static let pitch: CGFloat = 84
    /// True from the moment an icon is picked up until it has been dropped; and when it was last dropped.
    static var active = false
    static var lastDrop = Date.distantPast
    @Published var id: String?
    @Published var from = 0
    @Published var to = 0
    @Published var x: CGFloat = 0
    private var startOffset: CGFloat = 0
    private var translation: CGFloat = 0
    private var cursorX: CGFloat = 290
    private var count = 0
    private var engine: ScrollEngine?
    private var loop: Task<Void, Never>?
    private var commit: ((Int, Int) -> Void)?
    private var ending = false
    private var buttonUpTicks = 0

    func begin(id: String, from: Int, engine: ScrollEngine?, commit: @escaping (Int, Int) -> Void) {
        self.id = id
        self.from = from
        self.to = from
        self.engine = engine
        self.commit = commit
        ending = false
        buttonUpTicks = 0
        Self.active = true
        x = 0
        translation = 0
        startOffset = engine?.offset ?? 0
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                self?.autoScroll()
            }
        }
    }

    func update(translation: CGFloat, cursorX: CGFloat, count: Int) {
        self.translation = translation
        self.cursorX = cursorX
        self.count = count
        recompute()
    }

    private func recompute() {
        // The icon stays under the cursor while the row scrolls beneath it.
        x = translation + ((engine?.offset ?? 0) - startOffset)
        let target = Int((CGFloat(from) + x / Self.pitch).rounded())
        let clamped = min(max(0, target), max(0, count - 1))
        if clamped != to {
            to = clamped
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func autoScroll() {
        guard id != nil else { return }
        // Safety net: if the mouse button is up but nobody told us (a gesture can be cancelled without an end
        // event), drop the icon where it is. Without this the row could stay locked.
        if NSEvent.pressedMouseButtons & 1 == 0 { buttonUpTicks += 1 } else { buttonUpTicks = 0 }
        if buttonUpTicks >= 4 { endDrag(); return }
        guard let engine else { return }
        let edge: CGFloat = 60, width: CGFloat = 580
        var speed: CGFloat = 0
        if cursorX < edge { speed = -(edge - cursorX) / edge * 10 }
        else if cursorX > width - edge { speed = (cursorX - (width - edge)) / edge * 10 }
        guard speed != 0 else { return }
        let before = engine.offset
        engine.nudge(speed)
        if engine.offset != before { recompute() }
    }

    /// The mouse button is up: the icon glides into its slot, then the new order is saved. Safe to call twice.
    func endDrag() {
        guard id != nil, !ending else { return }
        ending = true
        let from = self.from, to = self.to
        let save = commit
        withAnimation(.spring(duration: 0.22, bounce: 0.1)) { release() }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            save?(from, to)
        }
    }

    /// The icon glides into its slot (animated by the caller).
    func release() {
        loop?.cancel()
        loop = nil
        Self.lastDrop = Date()
        x = CGFloat(to - from) * Self.pitch
    }

    func finish() {
        loop?.cancel()
        loop = nil
        Self.active = false
        ending = false
        commit = nil
        buttonUpTicks = 0
        id = nil
        x = 0
        from = 0
        to = 0
    }
}

struct ReorderModifier: ViewModifier {
    @ObservedObject var model: ReorderModel
    @Environment(\.scrollEngine) private var engine
    let index: Int
    let id: String
    let count: Int
    let enabled: Bool            // Edit mode: a plain drag picks the icon up
    var holdEnabled = true       // press and hold picks it up in any mode (can be switched off in Settings)
    let onMove: (Int, Int) -> Void

    /// How far this icon slides aside to make room for the one being dragged.
    private func shift() -> CGFloat {
        guard model.id != nil, model.id != id else { return 0 }
        if model.from < model.to, index > model.from, index <= model.to { return -ReorderModel.pitch }
        if model.from > model.to, index >= model.to, index < model.from { return ReorderModel.pitch }
        return 0
    }

    func body(content: Content) -> some View {
        let dragging = model.id == id
        content
            .offset(x: dragging ? model.x : shift())
            .scaleEffect(dragging ? 1.12 : 1)
            .shadow(color: .black.opacity(dragging ? 0.5 : 0), radius: 8, y: 4)
            .zIndex(dragging ? 10 : 0)
            .animation(.spring(duration: 0.28, bounce: 0.12), value: shift())
            .simultaneousGesture(dragGesture, including: enabled ? .all : .none)
            .simultaneousGesture(holdGesture, including: (enabled || !holdEnabled) ? .none : .all)
    }

    private func lift() {
        guard model.id == nil else { return }
        model.begin(id: id, from: index, engine: engine, commit: onMove)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    private func drop() {
        guard model.id == id else { return }
        model.endDrag()
    }

    /// Edit mode: drag an icon.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("dockViewport"))
            .onChanged { value in
                lift()
                guard model.id == id else { return }
                model.update(translation: value.translation.width, cursorX: value.location.x, count: count)
            }
            .onEnded { _ in drop() }
    }

    /// Any time: press and hold an icon, then drag it. (Moving before the hold is over scrolls the row instead.)
    private var holdGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.35, maximumDistance: 6)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("dockViewport")))
            .onChanged { value in
                switch value {
                case .first(let finished):
                    if finished { lift() }
                case .second(_, let drag):
                    lift()
                    if let drag, model.id == id {
                        model.update(translation: drag.translation.width, cursorX: drag.location.x, count: count)
                    }
                }
            }
            .onEnded { _ in drop() }
    }
}

struct DockTier: View {
    @EnvironmentObject var state: NotchState
    let shown: Bool
    @AppStorage("apps") private var raw = Defaults.apps
    @State private var editing = false
    @StateObject private var reorder = ReorderModel()
    @AppStorage("reorderByHold") private var reorderByHold = true
    private var ids: [String] { raw.split(separator: ",").map(String.init) }

    var body: some View {
        VStack(spacing: 0) {
            HScroller(centered: true, pitch: 84, showsThumb: true, dragScrolls: !editing && reorder.id == nil, width: 580) {
                HStack(spacing: 36) {
                    ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                        AppButton(id: id, editing: editing) { remove(id) }
                            .modifier(Fisheye(index: i))
                            .modifier(ReorderModifier(model: reorder, index: i, id: id, count: ids.count, enabled: editing, holdEnabled: reorderByHold, onMove: move))
                            .pop(shown, index: dist(i), base: 0.14)
                            .transition(.scale.combined(with: .opacity))
                    }
                    addButton
                        .modifier(Fisheye(index: ids.count))
                        .pop(shown, index: dist(ids.count), base: 0.14)
                }
                .padding(.horizontal, 20)
            }
            .frame(width: 580, height: 62)
            .coordinateSpace(name: "dockViewport")
            .onDisappear { reorder.finish() }
            .clipShape(VExpanded(extra: 40))                       // cut at the tile's edges, icons may still rise above
            .overlay(alignment: .top) { FloorLine().offset(y: 47) }
            .parallax(2)

            HStack {
                ZoneLabel(editing ? "DRAG TO REORDER" : "APPS")
                Spacer()
                ChipButton(title: editing ? "Done" : "Edit", active: editing) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { editing.toggle() }
                }
            }
            .padding(.horizontal, 28)
            .frame(height: 14)
            .padding(.top, 4)
            .reveal(shown, delay: 0.22)
        }
    }

    /// Distance from the middle: icons pop outward from the centre.
    private func dist(_ i: Int) -> Int {
        min(5, Int(abs(Double(i) - Double(ids.count) / 2).rounded()))
    }

    /// Saves the new order. The icons already sit in their new places, so the reset must not animate.
    private func move(_ from: Int, _ to: Int) {
        var list = ids
        if from != to, list.indices.contains(from), list.indices.contains(to) {
            let item = list.remove(at: from)
            list.insert(item, at: to)
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            raw = list.joined(separator: ",")
            reorder.finish()
        }
    }

    private func remove(_ id: String) {
        withAnimation(.spring(duration: 0.3, bounce: 0.2)) {
            raw = ids.filter { $0 != id }.joined(separator: ",")
        }
    }

    private var addButton: some View {
        Button(action: add) {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.8))
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.14))
        .accessibilityLabel("Add app")
        .padding(.horizontal, 2)
        .padding(.bottom, 17)
    }

    private func add() {
        state.requestClose()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !ids.contains($0) }
        raw = (ids + new).joined(separator: ",")
    }
}

/// Soft shadow under the icon, a faint reflection below the floor line, a glowing dot when the app is
/// running, a Dock-style bounce on launch, the name on hover.
/// The icon, the name and the reflection come from AppCatalog (looked up once). This view must stay cheap:
/// it is redrawn while the row scrolls, and it must not observe the scroll engine itself.
struct AppButton: View {
    @EnvironmentObject var state: NotchState
    @Environment(\.scrollEngine) private var scrollEngine
    @ObservedObject private var running = RunningApps.shared
    let id: String
    let editing: Bool
    let onRemove: () -> Void
    @State private var hovering = false
    @State private var wiggle = false
    @State private var bounce = false

    var body: some View {
        if let app = AppCatalog.shared.entry(for: id) {
            Button {
                if editing || scrollEngine?.dragMoved == true || ReorderModel.active
                    || Date().timeIntervalSince(ReorderModel.lastDrop) < 0.4 { return }
                NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
                withAnimation(.interpolatingSpring(stiffness: 260, damping: 7)) { bounce = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    bounce = false
                    state.requestClose()
                }
            } label: {
                VStack(spacing: 3) {
                    Image(nsImage: app.icon)
                        .resizable()
                        .frame(width: 44, height: 44)
                        .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
                        .offset(y: bounce ? -12 : 0)
                    Image(nsImage: app.reflection)
                        .resizable()
                        .frame(width: 44, height: 14)
                        .opacity(hovering ? 0 : 1)
                }
                .frame(width: 48)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(hovering && !editing ? 0.08 : 0))
                        .padding(-6)
                )
                // Running indicator: a small lamp standing on the floor line, like the Dock.
                .overlay(alignment: .top) {
                    if running.ids.contains(id) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4, height: 4)
                            .shadow(color: Color.white.opacity(0.9), radius: 3)
                            .offset(y: 45)
                    }
                }
                .overlay(alignment: .bottom) {
                    Text(app.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                        .fixedSize()
                        .opacity(hovering ? 1 : 0)
                }
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.14))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .overlay(alignment: .topLeading) {
                if editing {
                    Button(action: onRemove) {
                        Image(systemName: "minus.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.red)
                            .font(.system(size: 17))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .rotationEffect(.degrees(editing ? (wiggle ? 2.0 : -2.0) : 0))
            .animation(editing ? .easeInOut(duration: 0.13).repeatForever(autoreverses: true) : .default, value: wiggle)
            .onChange(of: editing) { _, on in wiggle = on }
        }
    }
}

// MARK: Clipboard — same grammar: header line on top, content standing in the middle

struct ClipboardSurface: View {
    @EnvironmentObject var state: NotchState
    let width: CGFloat
    let height: CGFloat
    @ObservedObject private var store = ClipboardStore.shared
    @AppStorage("clipboard") private var enabled = Defaults.clipboard
    @State private var copied: String?
    @State private var shown: Bool

    init(width: CGFloat, height: CGFloat, startShown: Bool = false) {
        self.width = width
        self.height = height
        _shown = State(initialValue: startShown)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 8)
            HStack {
                ZoneLabel("CLIPBOARD")
                Spacer()
                if enabled && !store.items.isEmpty {
                    ChipButton(title: "Clear", active: false) {
                        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { store.clear() }
                    }
                }
            }
            .frame(width: 380)
            Spacer().frame(height: 14)
            Group {
                if !enabled {
                    VStack(spacing: 10) {
                        Text("Clipboard history is off")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button { withAnimation { enabled = true } } label: {
                            Text("Turn on")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.white.opacity(0.16)))
                        }
                        .buttonStyle(HoverPressStyle(hoverScale: 1.08))
                    }
                } else if store.items.isEmpty {
                    Text("Copy something — it shows up here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    HScroller(centered: true, pitch: 160, width: 580) {
                        HStack(spacing: 12) {
                            ForEach(Array(store.items.enumerated()), id: \.element) { i, s in
                                clip(s).pop(shown, index: i)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
            }
            .frame(width: 580, height: 118)
            .tile()
            .reveal(shown, delay: 0.08)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .onAppear { shown = true }
    }

    private func clip(_ s: String) -> some View {
        Button {
            store.copy(s)
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            withAnimation(.spring(duration: 0.35, bounce: 0.4)) { copied = s }
            Task {
                try? await Task.sleep(for: .seconds(1))
                withAnimation { if copied == s { copied = nil } }
            }
        } label: {
            Text(s)
                .font(.system(size: 11.5))
                .lineLimit(4)
                .multilineTextAlignment(.leading)
                .frame(width: 128, height: 70, alignment: .topLeading)
                .padding(10)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                .overlay(alignment: .bottomTrailing) {
                    if copied == s {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .padding(8)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.04))
    }
}


/// A band of light that crosses the glass once as the island opens, the way light slides over a real pane.
/// It plays once per opening and costs nothing afterwards; with Reduce Motion it does not play.
struct OpenSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("labSweep") private var labSweep = 0.16
    let width: CGFloat
    @State private var go = false

    var body: some View {
        if !reduceMotion {
            Rectangle()
                .fill(LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(labSweep), Color.white.opacity(0)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 150, height: 420)
                .rotationEffect(.degrees(20))
                .offset(x: go ? width * 0.8 : -width * 0.8)
                .allowsHitTesting(false)
                .onAppear {
                    withAnimation(.easeInOut(duration: 0.95).delay(0.1)) { go = true }
                }
        }
    }
}
