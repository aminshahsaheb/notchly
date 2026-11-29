import SwiftUI
import AppKit

enum NotchTab: String, CaseIterable, Identifiable {
    case home, clipboard
    var id: String { rawValue }
    var title: String { self == .home ? "Home" : "Clipboard" }
    var symbol: String { self == .home ? "house.fill" : "doc.on.clipboard.fill" }
}

/// One palette (an aurora: analogous hues) shared by the rim light, the glow and the accents.
enum DS {
    static let blue = Color(red: 0.36, green: 0.56, blue: 1.00)
    static let violet = Color(red: 0.62, green: 0.46, blue: 1.00)
    static let rose = Color(red: 1.00, green: 0.46, blue: 0.66)
}

/// Opening has a little overshoot (alive); closing is tighter (decisive). Reduce Motion gets plain fades.
enum Motion: String, CaseIterable, Identifiable {
    case smooth, snappy, bouncy
    var id: String { rawValue }
    var title: String { self == .bouncy ? "Playful" : rawValue.capitalized }

    func open(reduced: Bool) -> Animation {
        if reduced { return .easeOut(duration: 0.2) }
        switch self {
        case .smooth: return .spring(duration: 0.55, bounce: 0.20)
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
/// t = 0 is exactly the notch, t = 1 is fully open.
struct IslandShape: Shape {
    var t: CGFloat
    let notchW: CGFloat
    let notchH: CGFloat
    let headW: CGFloat
    let bodyW: CGFloat
    let height: CGFloat
    let sag: CGFloat

    var animatableData: CGFloat {
        get { t }
        set { t = newValue }
    }

    // Left open on purpose (it never returns along the top edge), so stroking it lights only the
    // outline that is visible. Filling closes it implicitly.
    func path(in r: CGRect) -> Path {
        let k = max(0, t)
        let kc = min(k, 1)
        let cx = r.midX
        let top = r.minY
        let hw = notchW + (headW - notchW) * k
        let bw = notchW + (bodyW - notchW) * k
        let h = notchH + (height - sag - notchH) * k
        let belly = sag * kc
        let ear = 10 * kc
        let br = 8 + 30 * kc
        let yA = notchH - 10
        let yB = min(yA + 42 * k, h - br)
        let s = (yB - yA) * 0.62

        var p = Path()
        p.move(to: CGPoint(x: cx - hw / 2 - ear, y: top))
        p.addQuadCurve(to: CGPoint(x: cx - hw / 2, y: top + ear), control: CGPoint(x: cx - hw / 2, y: top))
        p.addLine(to: CGPoint(x: cx - hw / 2, y: top + yA))
        p.addCurve(to: CGPoint(x: cx - bw / 2, y: top + yB),
                   control1: CGPoint(x: cx - hw / 2, y: top + yA + s),
                   control2: CGPoint(x: cx - bw / 2, y: top + yB - s))
        p.addLine(to: CGPoint(x: cx - bw / 2, y: top + h - br))
        p.addQuadCurve(to: CGPoint(x: cx - bw / 2 + br, y: top + h), control: CGPoint(x: cx - bw / 2, y: top + h))
        p.addQuadCurve(to: CGPoint(x: cx + bw / 2 - br, y: top + h), control: CGPoint(x: cx, y: top + h + 2 * belly))
        p.addQuadCurve(to: CGPoint(x: cx + bw / 2, y: top + h - br), control: CGPoint(x: cx + bw / 2, y: top + h))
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

/// Aurora rim light. The outline draws itself around the silhouette as it opens, then keeps
/// slowly shifting hue. While closed it traces the hardware notch as the cursor gets close.
struct RimLight: View {
    let shape: IslandShape
    let drawn: CGFloat
    let strength: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 9) / 9 * 360
            let grad = AngularGradient(colors: [DS.blue, DS.violet, DS.rose, DS.violet, DS.blue],
                                       center: .center, angle: .degrees(phase))
            ZStack {
                shape.trim(from: 0, to: drawn)
                    .stroke(grad, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .blur(radius: 9)
                    .opacity(0.6)
                shape.trim(from: 0, to: drawn)
                    .stroke(grad, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
            .opacity(strength)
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
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

// MARK: Motion building blocks

struct Reveal: ViewModifier {
    let shown: Bool
    let delay: Double
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 8)
            .offset(y: shown ? 0 : -8)
            .animation(.spring(duration: 0.5, bounce: 0.15).delay(delay), value: shown)
    }
}

/// Slides in sideways from the middle (the wings leave the notch's axis).
struct Slide: ViewModifier {
    let shown: Bool
    let from: CGFloat
    let delay: Double
    func body(content: Content) -> some View {
        content
            .offset(x: shown ? 0 : from)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 8)
            .animation(.spring(duration: 0.6, bounce: 0.25).delay(delay), value: shown)
    }
}

/// Drops out of the notch itself and settles into place.
struct DropIn: ViewModifier {
    let shown: Bool
    let delay: Double
    func body(content: Content) -> some View {
        content
            .offset(y: shown ? 0 : -28)
            .scaleEffect(shown ? 1 : 0.86, anchor: .top)
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 10)
            .animation(.spring(duration: 0.7, bounce: 0.32).delay(delay), value: shown)
    }
}

struct Pop: ViewModifier {
    let shown: Bool
    let index: Int
    let base: Double
    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.5)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .animation(.spring(duration: 0.5, bounce: 0.4).delay(base + 0.05 * Double(index)), value: shown)
    }
}

/// Depth: layers drift a few points against the cursor, nearer layers more than farther ones.
struct Parallax: ViewModifier {
    @EnvironmentObject var model: SheenModel
    @AppStorage("openWidth") private var openWidth = Defaults.openWidth
    @AppStorage("openHeight") private var openHeight = Defaults.openHeight
    let amount: CGFloat

    func body(content: Content) -> some View {
        let active = model.point.x > -100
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
            .scaleEffect(active ? 0.95 : 1)
            .blur(radius: active ? 8 : 0)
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
            .font(.system(size: 9, weight: .semibold))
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

// MARK: Root

struct NotchRoot: View {
    @EnvironmentObject var state: NotchState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("openWidth") private var storedWidth = Defaults.openWidth
    @AppStorage("openHeight") private var storedHeight = Defaults.openHeight
    @AppStorage("motion") private var motionRaw = Defaults.motion
    // Never smaller than the layout needs, whatever an older version saved.
    private var openWidth: CGFloat { CGFloat(max(storedWidth, Defaults.minWidth)) }
    private var openHeight: CGFloat { CGFloat(max(storedHeight, Defaults.minHeight)) }
    private var motion: Motion { Motion(rawValue: motionRaw) ?? .smooth }

    var body: some View {
        let open = state.isOpen
        let island = IslandShape(t: open ? 1 : 0,
                                 notchW: state.notch.width, notchH: state.notch.height,
                                 headW: state.notch.width + 176, bodyW: openWidth,
                                 height: openHeight, sag: 12)
        let lit: CGFloat = open ? 1 : state.glow
        // Closed on a notched Mac: draw NOTHING, the hardware notch is already black.
        let visible: CGFloat = open ? 1 : (state.hasNotch ? 0 : state.glow)

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                // Obsidian: pure black at the top (seamless with the notch), a faint blue depth lower down.
                LinearGradient(colors: [Color.black, Color(red: 0.035, green: 0.035, blue: 0.07)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.15), Color.clear],
                               center: UnitPoint(x: 0.5, y: 0.85), startRadius: 0, endRadius: 330)
                    .mask(LinearGradient(colors: [Color.clear, Color.white],
                                         startPoint: UnitPoint(x: 0.5, y: 0.25), endPoint: UnitPoint(x: 0.5, y: 0.7)))
                if open {
                    AuroraGlow()
                        .frame(width: openWidth, height: 130)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                    Sheen()
                        .frame(width: openWidth, height: openHeight)
                    ZStack {
                        Group {
                            switch state.tab {
                            case .home: HomeSurface(width: openWidth, height: openHeight)
                            case .clipboard: ClipboardSurface(width: openWidth, height: openHeight)
                            }
                        }
                        .id(state.tab)
                        .transition(.blurScale)
                    }
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
                    HeadBar()
                        .transition(.opacity.animation(.easeOut(duration: 0.2).delay(0.1)))
                }
                // Inner bevel: a hairline of light on the inside of the edge makes the slab feel physical.
                island.stroke(LinearGradient(colors: [Color.white.opacity(0.12), Color.clear],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
            .frame(width: openWidth, height: openHeight, alignment: .top)
            .clipShape(island)
            .shadow(color: .black.opacity(open ? 0.55 : 0), radius: 22, y: 14)   // wide ambient shadow
            .shadow(color: .black.opacity(open ? 0.40 : 0), radius: 4, y: 2)     // tight contact shadow
            .opacity(visible)

            if open || state.glow > 0 {
                RimLight(shape: island, drawn: lit, strength: lit)
                    .frame(width: openWidth, height: openHeight, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(open ? motion.open(reduced: reduceMotion) : motion.close(reduced: reduceMotion), value: open)
        .animation(.easeOut(duration: 0.18), value: state.glow)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}

/// Tab icons left of the camera, settings right of it; the selection capsule glides between tabs.
struct HeadBar: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var updater = Updater.shared
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(NotchTab.allCases) { t in
                let selected = state.tab == t
                Button {
                    guard state.tab != t else { return }
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    withAnimation(.spring(duration: 0.38, bounce: 0.25)) { state.tab = t }
                } label: {
                    Image(systemName: t.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 34, height: 24)
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.45))
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LinearGradient(colors: [Color.white.opacity(0.24), Color.white.opacity(0.10)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .shadow(color: DS.violet.opacity(0.5), radius: 6)
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(HoverPressStyle(hoverScale: 1.08))
                .accessibilityLabel(t.title)
            }
            Spacer(minLength: state.notch.width + 8)
            Button { state.requestClose(); SettingsWindow.show() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: 24)
                    .foregroundStyle(Color.white.opacity(0.45))
                    .contentShape(Capsule())
                    // A glowing dot when an update is waiting.
                    .overlay(alignment: .topTrailing) {
                        if updater.isUpdateAvailable {
                            Circle()
                                .fill(DS.rose)
                                .frame(width: 7, height: 7)
                                .shadow(color: DS.rose.opacity(0.9), radius: 4)
                                .offset(x: -3, y: 1)
                        }
                    }
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.08))
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .frame(width: state.notch.width + 176, height: state.notch.height)
    }
}

// MARK: Home — the notch is the axis of the whole composition
//
//        [tabs]        ▮ notch ▮        [gear]
//   [ transport ]    21:32 (hero)    [ day ring ]      ← symmetric wings around the hero
//   ───────────── glowing floor line ─────────────
//          icons standing on it, reflected below      ← Dock-like, centred, scrolls when long
//   APPS                                     [Edit]

struct HomeSurface: View {
    @EnvironmentObject var state: NotchState
    let width: CGFloat
    let height: CGFloat
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 6)
            TopTier(shown: shown).frame(height: 82)
            Spacer().frame(height: 10)
            DockTier(shown: shown).frame(height: 80)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
        .frame(width: width, height: height, alignment: .top)
        .onAppear { shown = true }
    }
}

struct TopTier: View {
    let shown: Bool

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let time = ctx.date.formatted(date: .omitted, time: .shortened)
            let cal = Calendar.current
            let minutes = cal.component(.hour, from: ctx.date) * 60 + cal.component(.minute, from: ctx.date)
            let day = CGFloat(minutes) / 1440

            HStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        MediaButton(symbol: "backward.fill", key: .previous, big: false, label: "Previous")
                        MediaButton(symbol: "playpause.fill", key: .playPause, big: true, label: "Play or pause")
                        MediaButton(symbol: "forward.fill", key: .next, big: false, label: "Next")
                    }
                    .frame(height: 62)
                    ZoneLabel("PLAYBACK")
                }
                .frame(width: 150)
                .slide(shown, from: 70, delay: 0.22)
                .parallax(3)

                VStack(spacing: 3) {
                    Text(time)
                        .font(.system(size: 48, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(LinearGradient(colors: [Color.white, Color.white.opacity(0.68)],
                                                        startPoint: .top, endPoint: .bottom))
                        .shadow(color: DS.blue.opacity(0.40), radius: 12)
                        .contentTransition(.numericText())
                        .animation(.smooth, value: time)
                    Text(ctx.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .background {
                    RadialGradient(colors: [DS.blue.opacity(0.20), Color.clear],
                                   center: .center, startRadius: 0, endRadius: 120)
                        .frame(width: 250, height: 130)
                }
                .dropIn(shown, delay: 0.12)
                .parallax(6)

                VStack(spacing: 8) {
                    DayRing(day: day, shown: shown)
                    ZoneLabel("TODAY")
                }
                .frame(width: 150)
                .slide(shown, from: -70, delay: 0.22)
                .parallax(3)
            }
        }
    }
}

/// How much of the day has passed, as a ring that draws itself.
struct DayRing: View {
    let day: CGFloat
    let shown: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.10), lineWidth: 5)
            Circle()
                .trim(from: 0, to: shown ? max(0.02, day) : 0)
                .stroke(AngularGradient(colors: [DS.blue, DS.violet, DS.rose], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(max(40, 360 * Double(day)))),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: DS.violet.opacity(0.6), radius: 5)
                .animation(.spring(duration: 1.0, bounce: 0.1).delay(0.5), value: shown)
            Text("\(Int((day * 100).rounded()))%")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 62, height: 62)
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
            MediaKey.send(key)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: big ? 18 : 14, weight: .bold))
                .symbolEffect(.bounce, value: taps)
                .foregroundStyle(big ? Color.black : Color.white.opacity(0.9))
                .frame(width: big ? 44 : 32, height: big ? 44 : 32)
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
/// remove badge (reordering lives in Settings). Scrolls when there are more than fit.
struct DockTier: View {
    @EnvironmentObject var state: NotchState
    let shown: Bool
    @AppStorage("apps") private var raw = Defaults.apps
    @State private var editing = false
    private var ids: [String] { raw.split(separator: ",").map(String.init) }

    var body: some View {
        VStack(spacing: 0) {
            HScroller(centered: true, pitch: 62, showsThumb: true) {
                HStack(spacing: 14) {
                    ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                        AppButton(id: id, editing: editing) { remove(id) }
                            .modifier(Fisheye(index: i))
                            .pop(shown, index: dist(i), base: 0.42)
                            .transition(.scale.combined(with: .opacity))
                    }
                    addButton
                        .modifier(Fisheye(index: ids.count))
                        .pop(shown, index: dist(ids.count), base: 0.42)
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 62)
            .overlay(alignment: .top) { FloorLine().offset(y: 47) }
            .parallax(2)

            HStack {
                ZoneLabel("APPS")
                Spacer()
                ChipButton(title: editing ? "Done" : "Edit", active: editing) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { editing.toggle() }
                }
            }
            .padding(.horizontal, 28)
            .frame(height: 14)
            .padding(.top, 4)
            .reveal(shown, delay: 0.5)
        }
    }

    /// Distance from the middle: icons pop outward from the centre.
    private func dist(_ i: Int) -> Int {
        min(5, Int(abs(Double(i) - Double(ids.count) / 2).rounded()))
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
struct AppButton: View {
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scroll: ScrollEngine
    @ObservedObject private var running = RunningApps.shared
    let id: String
    let editing: Bool
    let onRemove: () -> Void
    @State private var hovering = false
    @State private var wiggle = false
    @State private var bounce = false

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            Button {
                if editing || scroll.dragMoved { return }
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
                withAnimation(.interpolatingSpring(stiffness: 260, damping: 7)) { bounce = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    bounce = false
                    state.requestClose()
                }
            } label: {
                VStack(spacing: 3) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 44, height: 44)
                        .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
                        .offset(y: bounce ? -12 : 0)
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 44, height: 44)
                        .scaleEffect(x: 1, y: -1)
                        .mask(LinearGradient(stops: [.init(color: Color.white.opacity(0.30), location: 0),
                                                     .init(color: Color.clear, location: 0.32)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: 14, alignment: .top)
                        .clipped()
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
                    Text(name)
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
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 10)
            HStack {
                ZoneLabel("CLIPBOARD")
                Spacer()
                if enabled && !store.items.isEmpty {
                    ChipButton(title: "Clear", active: false) {
                        withAnimation(.spring(duration: 0.3, bounce: 0.2)) { store.clear() }
                    }
                }
            }
            .padding(.horizontal, 28)
            .frame(height: 18)
            FloorLine().padding(.top, 8)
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
                    HScroller(centered: true) {
                        HStack(spacing: 12) {
                            ForEach(Array(store.items.enumerated()), id: \.element) { i, s in
                                clip(s).pop(shown, index: i)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 110)
            .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
        .frame(width: width, height: height, alignment: .top)
        .reveal(shown, delay: 0.18)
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
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .frame(width: 140, height: 80, alignment: .topLeading)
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
