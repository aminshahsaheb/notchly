import SwiftUI
import AppKit

/// Kept for `NotchState`; the timer now has its own page.
enum HeroMode { case clock, timer }

@MainActor
func openApp(_ bundleID: String, then state: NotchState) {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }
    state.requestClose()
}

// MARK: Live activities

enum ActivityKind { case timer, charging, lowBattery, privacy, music }

/// Everything currently live, most important first. The first becomes the notch's wings; a second one
/// splits off as a small detached bubble (the Dynamic Island's "minimal" state).
@MainActor
func activeKinds(state: NotchState, musicWings: Bool) -> [ActivityKind] {
    // By importance, most important first; only the first two are shown (the wing and the bubble).
    // 1. a timer that just finished (it asks for you); 2. what you must know (camera or microphone in use, low
    // battery); 3. what has just happened (the charger); 4. a running timer; 5. what is merely playing.
    var kinds: [ActivityKind] = []
    let t = TimerModel.shared
    if t.phase == .finished { kinds.append(.timer) }
    let privacyOn = (UserDefaults.standard.object(forKey: "privacyDots") as? Bool) ?? Defaults.privacyDots
    if privacyOn && PrivacyModel.shared.active { kinds.append(.privacy) }
    if state.lowBatteryFlash { kinds.append(.lowBattery) }
    if state.chargingFlash { kinds.append(.charging) }
    if t.isActive && t.phase != .finished { kinds.append(.timer) }
    if musicWings && NowPlayingModel.shared.isPlaying { kinds.append(.music) }
    return kinds
}

/// A small battery that fills with green liquid when it appears (the charging alert).
struct BatteryGlyph: View {
    let level: Double
    var tint: Color = DS.green
    var bolt = true
    @State private var filled = false

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.55), lineWidth: 1)
                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .frame(width: filled ? max(3, 20.4 * CGFloat(level)) : 3, height: 8.4)
                    .padding(.leading, 1.8)
                if bolt {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(Color.white)
                        .shadow(color: .black.opacity(0.4), radius: 1)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 24, height: 12)
            Capsule().fill(Color.white.opacity(0.55)).frame(width: 1.5, height: 4)
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.15).delay(0.15)) { filled = true } }
    }
}

/// The secondary activity: a black bubble that sits just beside the wings.
struct ActivityBubble: View {
    let kind: ActivityKind
    @ObservedObject private var timer = TimerModel.shared
    @ObservedObject private var music = NowPlayingModel.shared
    @ObservedObject private var privacy = PrivacyModel.shared

    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            switch kind {
            case .timer:
                ZStack {
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 2)
                    Circle().trim(from: 0, to: CGFloat(timer.remainingFraction))
                        .stroke(DS.amber, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "timer").font(.system(size: 8, weight: .bold)).foregroundStyle(DS.amber)
                }
                .frame(width: 20, height: 20)
            case .charging:
                Image(systemName: "bolt.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.green)
            case .lowBattery:
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(DS.alert)
            case .privacy:
                Image(systemName: privacy.cameraInUse ? "video.fill" : "mic.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(privacy.cameraInUse ? DS.green : DS.amber)
            case .music:
                Group {
                    if let image = music.artwork {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").font(.system(size: 11, weight: .bold)).foregroundStyle(music.accent)
                    }
                }
                .frame(width: 22, height: 22)
                .clipShape(Circle())
            }
        }
    }
}

// MARK: Compact wings (the Dynamic Island's compact state)

/// What the notch shows while it is closed and something is going on: the compact "wings" beside the
/// camera. Content hugs the outer ends, like iOS.
struct CompactWings: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var timer = TimerModel.shared
    @ObservedObject private var battery = BatteryModel.shared
    @ObservedObject private var music = NowPlayingModel.shared
    @ObservedObject private var privacy = PrivacyModel.shared
    let kind: ActivityKind

    var body: some View {
        HStack(spacing: 0) {
            leading.padding(.leading, 12).frame(width: Metrics.wing, alignment: .leading)
            Color.clear.frame(width: state.notch.width)
            trailing.padding(.trailing, 12).frame(width: Metrics.wing, alignment: .trailing)
        }
        .frame(height: state.notch.height)
    }

    @ViewBuilder private var leading: some View {
        switch kind {
        case .timer:
            ZStack {
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: CGFloat(timer.remainingFraction))
                    .stroke(DS.amber, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: timer.phase == .finished ? "bell.fill" : (timer.phase == .paused ? "pause.fill" : "timer"))
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(DS.amber)
            }
            .frame(width: 18, height: 18)
        case .charging:
            BatteryGlyph(level: Double(battery.percent) / 100)
        case .lowBattery:
            BatteryGlyph(level: Double(battery.percent) / 100, tint: DS.alert, bolt: false)
        case .privacy:
            HStack(spacing: 3) {
                if privacy.cameraInUse {
                    Image(systemName: "video.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(DS.green)
                }
                if privacy.micInUse {
                    Image(systemName: "mic.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(DS.amber)
                }
            }
            .shadow(color: (privacy.cameraInUse ? DS.green : DS.amber).opacity(0.7), radius: 4)
        case .music:
            Group {
                if let image = music.artwork {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(music.accent.opacity(0.4))
                        .overlay(Image(systemName: "music.note").font(.system(size: 9, weight: .bold)))
                }
            }
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    @ViewBuilder private var trailing: some View {
        switch kind {
        case .timer:
            Text(timer.phase == .finished ? "Done" : timer.clockString)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(timer.phase == .paused ? DS.amber.opacity(0.6) : DS.amber)
        case .charging:
            VStack(alignment: .trailing, spacing: -1) {
                Text("\(battery.percent)%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                if let watts = battery.watts {
                    Text("\(watts)W")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(DS.green)
                }
            }
        case .lowBattery:
            VStack(alignment: .trailing, spacing: -1) {
                Text("\(battery.percent)%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DS.alert)
                Text("LOW")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(DS.alert.opacity(0.85))
            }
        case .privacy:
            Circle()
                .fill(privacy.cameraInUse ? DS.green : DS.amber)
                .frame(width: 7, height: 7)
                .shadow(color: (privacy.cameraInUse ? DS.green : DS.amber).opacity(0.9), radius: 4)
        case .music:
            Waveform(color: music.accent, playing: music.isPlaying, seed: music.track?.title.count ?? 0)
        }
    }
}

/// Four bars dancing while music plays (the live-activity waveform).
/// Five bars that dance. It is not the real sound (that would need the permission to record system audio),
/// but it moves like music does: each bar mixes three sines of unrelated speeds, a slow "phrase" lifts and
/// relaxes all of them together, and `seed` makes every song dance differently. When playback pauses the
/// bars settle to a flat line.
struct Waveform: View {
    let color: Color
    var playing = true
    var seed = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func level(_ i: Int, _ t: Double) -> Double {
        let f = Double((i + seed) % 7)
        let a = sin(t * (2.1 + f * 0.37) + Double(i) * 1.7)
        let b = sin(t * (3.7 + f * 0.23) + Double(i) * 0.9) * 0.6
        let c = sin(t * 0.8 + Double(i)) * 0.4
        return min(1, max(0, 0.5 + 0.28 * (a + b + c)))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !playing || reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: playing ? (reduceMotion ? 10 : 4 + 12 * CGFloat(level(i, t))) : 3)
                }
            }
            .frame(height: 16)
            .animation(.spring(duration: 0.4, bounce: 0.2), value: playing)
        }
    }
}

// MARK: Home hero: now playing, or the idle clock

/// The glass tile under the camera. It shows what is playing; with nothing playing it falls back to
/// a calm clock (the menu bar has one too, so it is deliberately only the fallback).
struct HomeHero: View {
    @ObservedObject private var music = NowPlayingModel.shared
    let shown: Bool

    var body: some View {
        let playing = music.track != nil
        TimelineView(.everyMinute) { ctx in
            ZStack {
                if playing {
                    NowPlayingTile().transition(.blurScale)
                } else {
                    IdleTile(date: ctx.date).transition(.blurScale)
                }
            }
            .animation(.spring(duration: 0.5, bounce: 0.2), value: playing)
        }
        .frame(width: 400, height: 84)
        .tile(tint: playing ? music.accent : nil)
        .dropIn(shown, delay: 0.04)
        .parallax(5)
    }
}

/// A slider like the iPhone's: a thin thumb at rest, which swells into a glass lens while you hold it, with a
/// tap you can feel when you reach either end.
struct GlassSlider: View {
    let value: Double                         // 0...1
    var onChange: (Double) -> Void = { _ in }
    let onCommit: (Double) -> Void
    @State private var dragging = false
    @State private var dragValue = 0.0
    @State private var atEdge = false

    @ViewBuilder
    private var thumb: some View {
        if dragging, #available(macOS 26, *) {
            Capsule().fill(Color.white.opacity(0.08)).glassEffect(.regular.interactive(), in: Capsule())
        } else {
            Capsule().fill(Color.white).shadow(color: .black.opacity(0.35), radius: dragging ? 5 : 2, y: 1)
        }
    }

    var body: some View {
        GeometryReader { g in
            let shown = min(1, max(0, dragging ? dragValue : value))
            let thumbWidth: CGFloat = dragging ? 30 : 4
            let thumbHeight: CGFloat = dragging ? 20 : 12
            let x = min(max(thumbWidth / 2, g.size.width * CGFloat(shown)), g.size.width - thumbWidth / 2)
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18))
                    Capsule()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: max(0, g.size.width * CGFloat(shown)))
                }
                .frame(height: dragging ? 7 : 5)
                .frame(maxHeight: .infinity)
                thumb
                    .frame(width: thumbWidth, height: thumbHeight)
                    .position(x: x, y: g.size.height / 2)
            }
            .frame(width: g.size.width, height: g.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        dragging = true
                        dragValue = Double(min(1, max(0, drag.location.x / max(1, g.size.width))))
                        let edge = dragValue <= 0.001 || dragValue >= 0.999
                        if edge && !atEdge { Haptics.tap(.levelChange) }
                        atEdge = edge
                        onChange(dragValue)
                    }
                    .onEnded { _ in
                        dragging = false
                        atEdge = false
                        onCommit(dragValue)
                    }
            )
            .animation(.spring(duration: 0.25, bounce: 0.3), value: dragging)
        }
        .frame(height: 18)
    }
}

/// The song's progress with the times; drag it to jump.
struct PlayerScrubber: View {
    @ObservedObject private var music = NowPlayingModel.shared
    let duration: Double
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { ctx in
            let position = scrubbing.map { $0 * duration } ?? music.livePosition(at: ctx.date)
            VStack(spacing: 1) {
                GlassSlider(value: position / max(duration, 1),
                            onChange: { scrubbing = $0 },
                            onCommit: { fraction in
                                music.seek(to: fraction * duration)
                                scrubbing = nil
                            })
                HStack {
                    Text(Self.format(position))
                    Spacer()
                    Text("-" + Self.format(max(0, duration - position)))
                }
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The iPhone's expanded state for music: a large cover, the seek bar, the controls and the player's volume.
/// It replaces the home page's tiles; the chevron (or leaving the island) brings them back.
struct ExpandedPlayer: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var music = NowPlayingModel.shared

    var body: some View {
        if let track = music.track, track.source != .system {
            HStack(alignment: .top, spacing: 18) {
                Button {
                    openApp(track.source == .music ? "com.apple.Music" : "com.spotify.client", then: state)
                } label: { cover }
                .buttonStyle(HoverPressStyle(hoverScale: 1.03))
                .help("Open \(track.source.appName)")
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 17, weight: .semibold))
                                .lineLimit(1)
                            Text(track.artist.isEmpty ? track.album : track.artist)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Button { music.collapse() } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(HoverPressStyle(hoverScale: 1.15))
                        .help("Collapse")
                        .accessibilityLabel("Collapse the player")
                    }
                    Spacer(minLength: 4)
                    if music.hasPosition && track.duration > 0 { PlayerScrubber(duration: track.duration) }
                    Spacer(minLength: 2)
                    HStack(spacing: 14) {
                        Spacer(minLength: 0)
                        MediaButton(symbol: "backward.fill", key: .previous, big: false, label: "Previous")
                        MediaButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", key: .playPause, big: true,
                                    label: music.isPlaying ? "Pause" : "Play")
                        MediaButton(symbol: "forward.fill", key: .next, big: false, label: "Next")
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 2)
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                        GlassSlider(value: music.volume, onCommit: { music.setVolume($0) })
                        Image(systemName: "speaker.wave.3.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(width: 540, height: 176)
            .tile(tint: music.accent)
            .onAppear { music.refreshVolume() }
        }
    }

    private var cover: some View {
        Group {
            if let image = music.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [music.accent.opacity(0.7), music.accent.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 40, weight: .semibold))
                }
            }
        }
        .frame(width: 128, height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: music.accent.opacity(0.28), radius: 12, y: 5)
    }
}

struct NowPlayingTile: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var music = NowPlayingModel.shared

    var body: some View {
        if let track = music.track {
            HStack(spacing: 12) {
                openSourceButton
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    if let issue = music.issue {
                        Button { (issue == .accessibility ? PrivacyPane.accessibility : PrivacyPane.automation).open() } label: {
                            Text(issueText(issue))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.orange)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(track.artist.isEmpty ? track.album : track.artist)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if music.hasPosition && track.duration > 0 { progress(duration: track.duration) }
                    else if track.source == .system {
                        HStack(spacing: 8) {
                            Waveform(color: music.accent, playing: music.isPlaying, seed: track.title.count)
                            Spacer(minLength: 0)
                            if music.needsBrowserAccess {
                                Button { music.requestBrowserAccess() } label: {
                                    Text("Show the page")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(music.accent)
                                }
                                .buttonStyle(HoverPressStyle(hoverScale: 1.05))
                                .help("Allow Notchly to read this browser's tab titles, to show which page is playing")
                            }
                            Button { AudioWatcher.ignore(track.bundleID) } label: {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(HoverPressStyle(hoverScale: 1.15))
                            .help("Don't show \(track.title) beside the notch")
                            .accessibilityLabel("Hide \(track.title) from the notch")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard track.source != .system else { return }
                    withAnimation(.spring(duration: 0.5, bounce: 0.18)) { music.expanded = true }
                }
                .help(track.source == .system ? "" : "Click to expand the player")
                HStack(spacing: 4) {
                    MediaButton(symbol: "backward.fill", key: .previous, big: false, label: "Previous")
                    MediaButton(symbol: music.isPlaying ? "pause.fill" : "play.fill", key: .playPause, big: true,
                                label: music.isPlaying ? "Pause" : "Play")
                    MediaButton(symbol: "forward.fill", key: .next, big: false, label: "Next")
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func issueText(_ issue: NowPlayingModel.ControlIssue) -> String {
        switch issue {
        case .automation(let app): return "Allow Notchly to control \(app): tap to open Settings"
        case .accessibility: return "Allow Accessibility to control this app: tap to open Settings"
        }
    }

    /// The cover is a button: it opens the app that is playing.
    private var openSourceButton: some View {
        Button {
            guard let track = music.track else { return }
            switch track.source {
            case .music: openApp("com.apple.Music", then: state)
            case .spotify: openApp("com.spotify.client", then: state)
            case .system: if !track.bundleID.isEmpty { openApp(track.bundleID, then: state) }
            }
        } label: { artwork }
        .buttonStyle(HoverPressStyle(hoverScale: 1.05))
        .help("Open the app that is playing")
    }

    private var artwork: some View {
        Group {
            if music.track?.source == .system, let icon = music.artwork {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 60, height: 60)
                    .shadow(color: music.accent.opacity(0.45), radius: 10, y: 3)
            } else {
                realArtwork
            }
        }
    }

    private var realArtwork: some View {
        Group {
            if let image = music.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [music.accent.opacity(0.7), music.accent.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 22, weight: .semibold))
                }
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: music.accent.opacity(0.45), radius: 10, y: 3)
    }

    private func progress(duration: Double) -> some View {
        TimelineView(.animation(minimumInterval: 0.5)) { ctx in
            let position = music.livePosition(at: ctx.date)
            HStack(spacing: 6) {
                Text(Self.format(position))
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(height: 3)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule()
                                .fill(Color.white.opacity(0.92))
                                .frame(width: max(3, g.size.width * CGFloat(min(1, position / max(duration, 1)))))
                                .animation(.linear(duration: 0.5), value: position)   // glides between the 2 Hz updates
                        }
                    }
                Text("-" + Self.format(max(0, duration - position)))
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private static func format(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct IdleTile: View {
    @EnvironmentObject var state: NotchState
    let date: Date

    var body: some View {
        VStack(spacing: 1) {
            Text(date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 40, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(LinearGradient(colors: [Color.white, Color.white.opacity(0.72)],
                                                startPoint: .top, endPoint: .bottom))
                .contentTransition(.numericText())
            Button { openApp("com.apple.iCal", then: state) } label: {
                Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.05))
            .accessibilityLabel("Open Calendar")
        }
    }
}

// MARK: Timer page

struct TimerSurface: View {
    @EnvironmentObject var state: NotchState
    let width: CGFloat
    let height: CGFloat
    @State private var shown: Bool

    init(width: CGFloat, height: CGFloat, startShown: Bool = false) {
        self.width = width
        self.height = height
        _shown = State(initialValue: startShown)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 6)
            TimerPanel()
                .frame(width: 400, height: 150)
                .tile(tint: nil)
                .dropIn(shown, delay: 0.04)
                .parallax(4)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .onAppear { shown = true }
    }
}

/// Pick a duration → it starts, keeps running in the notch's wings after you leave, and when it ends the
/// island opens by itself.
struct TimerPanel: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var timer = TimerModel.shared

    private var key: String {
        if timer.phase == .finished { return "finished" }
        return timer.isActive ? "running" : "picker"
    }

    private var amberFill: LinearGradient {
        LinearGradient(colors: [DS.amber, DS.amber.opacity(0.78)], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        ZStack {
            Group {
                switch key {
                case "finished": finished
                case "running": running
                default: picker
                }
            }
            .id(key)
            .transition(.blurScale)
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: key)
    }

    private var picker: some View {
        VStack(spacing: 12) {
            ZoneLabel("TIMER")
            HStack(spacing: 8) {
                ForEach([1, 5, 10, 15, 25, 45], id: \.self) { minutes in
                    Button { start(minutes) } label: {
                        VStack(spacing: 0) {
                            Text("\(minutes)").font(.system(size: 18, weight: .semibold))
                            Text("min").font(.system(size: 8, weight: .medium)).foregroundStyle(.secondary)
                        }
                        .frame(width: 48, height: 44)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                    }
                    .buttonStyle(HoverPressStyle(hoverScale: 1.08))
                    .accessibilityLabel("\(minutes) minute timer")
                }
            }
            Text("It keeps running beside the notch when you close this.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var running: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                roundButton(timer.phase == .paused ? "play.fill" : "pause.fill",
                            label: timer.phase == .paused ? "Resume" : "Pause", tint: DS.amber) {
                    if timer.phase == .paused { timer.resume() } else { timer.pause() }
                }
                Text(timer.clockString)
                    .font(.system(size: 56, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(amberFill)
                    .shadow(color: DS.amber.opacity(0.40), radius: 12)
                    .opacity(timer.phase == .paused ? 0.6 : 1)
                    .contentTransition(.numericText())
                    .animation(.smooth, value: timer.seconds)
                roundButton("xmark", label: "Cancel timer") { timer.cancel() }
            }
            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: 200, height: 3)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [DS.amber, DS.amber.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: DS.amber.opacity(0.6), radius: 4)
                        .frame(width: max(4, 200 * CGFloat(timer.remainingFraction)))
                }
        }
    }

    private var finished: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(DS.amber)
                    .symbolEffect(.pulse)
                Text("Time's up").font(.system(size: 34, weight: .semibold))
            }
            ChipButton(title: "Dismiss", active: true) { timer.acknowledge() }
        }
    }

    private func roundButton(_ symbol: String, label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(Circle().fill(tint.opacity(0.2)))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.1))
        .accessibilityLabel(label)
    }

    private func start(_ minutes: Int) {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        timer.start(minutes: minutes)
    }
}
