import SwiftUI
import AppKit

enum HeroMode { case clock, timer }

/// What the notch shows while it is closed and something is going on: the compact "wings" beside the
/// camera (the Dynamic Island's compact state). A running timer wins over a charging alert.
struct CompactWings: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var timer = TimerModel.shared
    @ObservedObject private var battery = BatteryModel.shared

    private var showsTimer: Bool { timer.isActive || timer.phase == .finished }

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: Metrics.wing)
            Color.clear.frame(width: state.notch.width)
            trailing.frame(width: Metrics.wing)
        }
        .frame(height: state.notch.height)
    }

    @ViewBuilder private var leading: some View {
        if showsTimer {
            ZStack {
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: CGFloat(timer.remainingFraction))
                    .stroke(timer.phase == .finished ? DS.rose : DS.violet,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: timer.phase == .finished ? "bell.fill" : (timer.phase == .paused ? "pause.fill" : "timer"))
                    .font(.system(size: 7, weight: .bold))
            }
            .frame(width: 18, height: 18)
        } else {
            Image(systemName: "bolt.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.green)
                .shadow(color: Color.green.opacity(0.7), radius: 4)
        }
    }

    @ViewBuilder private var trailing: some View {
        if showsTimer {
            Text(timer.phase == .finished ? "Done" : timer.clockString)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(timer.phase == .paused ? Color.white.opacity(0.6) : Color.white)
        } else {
            Text("\(battery.percent)%")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }
}

/// The hero spot under the camera. Everything in it responds:
/// tap the time → timer · tap the date → Calendar · pick a duration → it starts (and lives in the
/// notch's wings after you leave) · when it ends the island opens by itself.
struct HeroView: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var timer = TimerModel.shared
    let date: Date

    private var timeString: String { date.formatted(date: .omitted, time: .shortened) }
    private var dateString: String { date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }

    private var key: String {
        if timer.phase == .finished { return "finished" }
        if state.heroMode == .timer { return timer.isActive ? "running" : "picker" }
        return "clock"
    }

    private var digitFill: LinearGradient {
        LinearGradient(colors: [Color.white, Color.white.opacity(0.68)], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        ZStack {
            Group {
                switch key {
                case "finished": finished
                case "running": running
                case "picker": picker
                default: clock
                }
            }
            .id(key)
            .transition(.blurScale)
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: key)
    }

    // MARK: Clock

    private var clock: some View {
        VStack(spacing: 3) {
            Button { showTimer() } label: {
                Text(timeString)
                    .font(.system(size: 48, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(digitFill)
                    .shadow(color: DS.blue.opacity(0.40), radius: 12)
                    .contentTransition(.numericText())
                    .animation(.smooth, value: timeString)
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.04))
            .accessibilityLabel("Clock. Tap to open the timer.")

            HStack(spacing: 6) {
                Button { openApp("com.apple.iCal") } label: {
                    Text(dateString)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(HoverPressStyle(hoverScale: 1.05))
                .accessibilityLabel("Open Calendar")

                Button { showTimer() } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.violet)
                        .padding(4)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(HoverPressStyle(hoverScale: 1.15))
                .accessibilityLabel("Timer")
            }
        }
    }

    // MARK: Timer

    private var picker: some View {
        VStack(spacing: 7) {
            ZoneLabel("TIMER")
            HStack(spacing: 8) {
                ForEach([1, 5, 10, 25], id: \.self) { minutes in
                    Button { startTimer(minutes) } label: {
                        VStack(spacing: 0) {
                            Text("\(minutes)")
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                            Text("min")
                                .font(.system(size: 8, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 46, height: 36)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                    }
                    .buttonStyle(HoverPressStyle(hoverScale: 1.08))
                    .accessibilityLabel("\(minutes) minute timer")
                }
            }
            ChipButton(title: "Clock", active: false) {
                withAnimation(.spring(duration: 0.45, bounce: 0.2)) { state.heroMode = .clock }
            }
        }
    }

    private var running: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                roundButton(timer.phase == .paused ? "play.fill" : "pause.fill",
                            label: timer.phase == .paused ? "Resume" : "Pause") {
                    if timer.phase == .paused { timer.resume() } else { timer.pause() }
                }
                Text(timer.clockString)
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(digitFill)
                    .shadow(color: DS.violet.opacity(0.45), radius: 12)
                    .opacity(timer.phase == .paused ? 0.6 : 1)
                    .contentTransition(.numericText())
                    .animation(.smooth, value: timer.seconds)
                roundButton("xmark", label: "Cancel timer") { timer.cancel() }
            }
            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: 160, height: 3)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [DS.blue, DS.violet], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: DS.violet.opacity(0.6), radius: 4)
                        .frame(width: max(4, 160 * CGFloat(timer.remainingFraction)))
                }
        }
    }

    private var finished: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(DS.rose)
                    .symbolEffect(.pulse)
                Text("Time's up")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(digitFill)
            }
            ChipButton(title: "Dismiss", active: true) {
                timer.acknowledge()
                withAnimation(.spring(duration: 0.45, bounce: 0.2)) { state.heroMode = .clock }
            }
        }
    }

    // MARK: Helpers

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.1))
        .accessibilityLabel(label)
    }

    private func showTimer() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { state.heroMode = .timer }
    }

    private func startTimer(_ minutes: Int) {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        timer.start(minutes: minutes)
    }

    private func openApp(_ id: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
        state.requestClose()
    }
}

/// Battery, as a ring that draws itself. Green and bolted while charging, rose when low.
/// Tap → Battery settings.
struct BatteryRing: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var battery = BatteryModel.shared
    let shown: Bool

    private var fraction: CGFloat { CGFloat(battery.percent) / 100 }

    private var colors: [Color] {
        if battery.isCharging || battery.isPluggedIn { return [Color.green.opacity(0.7), Color.green] }
        if battery.percent <= 20 { return [DS.rose, Color.red] }
        return [DS.blue, DS.violet, DS.rose]
    }

    private var caption: String {
        if battery.isCharging { return "CHARGING" }
        if battery.isPluggedIn { return "PLUGGED IN" }
        return "BATTERY"
    }

    var body: some View {
        VStack(spacing: 8) {
            Button {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
                state.requestClose()
            } label: {
                ZStack {
                    if battery.hasBattery {
                        Circle().stroke(Color.white.opacity(0.10), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: shown ? max(0.02, fraction) : 0)
                            .stroke(AngularGradient(colors: colors, center: .center,
                                                    startAngle: .degrees(0),
                                                    endAngle: .degrees(max(40, 360 * Double(fraction)))),
                                    style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: (colors.last ?? DS.violet).opacity(0.6), radius: 5)
                            .animation(.spring(duration: 1.0, bounce: 0.1).delay(0.5), value: shown)
                        VStack(spacing: 1) {
                            Text("\(battery.percent)")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            if battery.isCharging {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Color.green)
                            }
                        }
                    } else {
                        Image(systemName: "powerplug.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 62, height: 62)
            }
            .buttonStyle(HoverPressStyle(hoverScale: 1.06))
            .accessibilityLabel("Battery \(battery.percent) percent. Open Battery settings.")
            ZoneLabel(caption)
        }
    }
}
