import SwiftUI
import AppKit
import CoreImage
import Darwin

// MARK: Colour helpers

extension Color {
    /// The same colour with its hue rotated (delta is a fraction of the colour wheel).
    func shifted(_ delta: Double) -> Color {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.white
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var nh = Double(h) + delta
        nh -= floor(nh)
        return Color(hue: nh, saturation: Double(s), brightness: Double(b))
    }
}

// MARK: Smart edge light

/// The island's edge light is not decoration: it takes its colour from what is going on.
/// Timer → amber, charging → green, music → the artwork, otherwise the wallpaper behind the notch.
@MainActor
enum RimPalette {
    static func colors(timer: TimerModel, charging: Bool, low: Bool = false, music: NowPlayingModel, wallpaper: [Color]) -> [Color] {
        if low { return [DS.alert, Color(red: 1.0, green: 0.55, blue: 0.45), DS.alert] }
        if timer.isActive || timer.phase == .finished {
            return [DS.amber, Color(red: 1.0, green: 0.80, blue: 0.25), DS.amber]
        }
        if charging { return [DS.green, Color(red: 0.55, green: 0.95, blue: 0.65), DS.green] }
        if music.isPlaying, music.track != nil {
            return [music.accent.shifted(-0.07), music.accent, music.accent.shifted(0.07)]
        }
        return wallpaper.count >= 3 ? wallpaper : [Color.white, Color.white, Color.white]
    }

    /// Changes when the palette's source changes (used to cross-fade).
    static func key(timer: TimerModel, charging: Bool, low: Bool = false, music: NowPlayingModel) -> String {
        if low { return "low" }
        if timer.isActive || timer.phase == .finished { return "timer" }
        if charging { return "charging" }
        if music.isPlaying, let t = music.track { return "music-\(t.title)" }
        return "wallpaper"
    }
}

/// Three colours (left, centre, right) sampled from the top strip of the desktop picture, so the edge
/// light matches what is actually behind the notch. Falls back to the system accent colour.
@MainActor
final class WallpaperPalette: ObservableObject {
    static let shared = WallpaperPalette()
    @Published private(set) var colors: [Color]
    private var lastKey = ""

    private init() {
        let accent = Color(nsColor: .controlAccentColor)
        colors = [accent.shifted(-0.06), accent, accent.shifted(0.06)]
    }

    func refresh() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)#\(stamp)"
        guard key != lastKey else { return }
        lastKey = key
        Task.detached(priority: .utility) {
            let result = WallpaperPalette.sample(url)
            await MainActor.run {
                if let result { WallpaperPalette.shared.colors = result }
            }
        }
    }

    nonisolated static func sample(_ url: URL) -> [Color]? {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = cg.width, h = cg.height
        guard w > 3, h > 3 else { return nil }
        let context = CIContext()
        var out: [Color] = []
        for i in 0..<3 {
            let rect = CGRect(x: w * i / 3, y: 0, width: w / 3, height: max(1, h / 6))
            guard let piece = cg.cropping(to: rect) else { return nil }
            let input = CIImage(cgImage: piece)
            guard let filter = CIFilter(name: "CIAreaAverage",
                                        parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]),
                  let output = filter.outputImage else { return nil }
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(output, toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            let c = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                            blue: CGFloat(pixel[2]) / 255, alpha: 1)
            var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alpha: CGFloat = 0
            c.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
            out.append(Color(hue: Double(hue), saturation: Double(min(1, sat * 1.35 + 0.12)),
                             brightness: Double(max(0.78, bri))))
        }
        return out
    }
}

// MARK: Shelf: drop files on the notch, drag them out later

@MainActor
final class ShelfModel: ObservableObject {
    static let shared = ShelfModel()
    @Published private(set) var items: [URL] = []
    private let key = "shelfItems"

    private init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for u in urls where u.isFileURL && !items.contains(u) { items.insert(u, at: 0) }
        if items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func remove(_ u: URL) {
        items.removeAll { $0 == u }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() { UserDefaults.standard.set(items.map(\.path), forKey: key) }
}

struct ShelfCell: View {
    let url: URL
    @State private var hovering = false

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            VStack(spacing: 5) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 48, height: 48)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                Text(url.lastPathComponent)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 76, height: 26, alignment: .top)
            }
            .frame(width: 80)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.08 : 0)).padding(-4))
        }
        .buttonStyle(HoverPressStyle(hoverScale: 1.06))
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: url as NSURL) }                 // drag it back out to anywhere
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Remove from shelf", role: .destructive) { ShelfModel.shared.remove(url) }
        }
    }
}

struct ShelfSurface: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var shelf = ShelfModel.shared
    let width: CGFloat
    let height: CGFloat
    @State private var shown: Bool
    @State private var targeted = false

    init(width: CGFloat, height: CGFloat, startShown: Bool = false) {
        self.width = width
        self.height = height
        _shown = State(initialValue: startShown)
    }

    /// Everything on the shelf, to the AirDrop picker.
    private func airDrop() {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: shelf.items) else { return }
        state.requestClose()
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: shelf.items)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: state.notch.height + 8)
            HStack {
                ZoneLabel("SHELF")
                Spacer()
                if !shelf.items.isEmpty {
                    HStack(spacing: 6) {
                        ChipButton(title: "AirDrop", active: false) { airDrop() }
                        ChipButton(title: "Clear", active: false) {
                            withAnimation(.spring(duration: 0.3, bounce: 0.2)) { shelf.clear() }
                        }
                    }
                }
            }
            .frame(width: 380)
            Spacer().frame(height: 14)
            ZStack {
                if shelf.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(targeted ? Color.white : Color.white.opacity(0.55))
                        Text("Drop files here. They wait on the notch until you drag them out.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HScroller(centered: true, pitch: 92, dragScrolls: false, width: 580) {
                        HStack(spacing: 12) {
                            ForEach(shelf.items, id: \.self) { ShelfCell(url: $0) }
                        }
                        .padding(.horizontal, 20)
                    }
                    .frame(width: 580, height: 118)
                    .clipShape(VExpanded(extra: 20))               // cut at the tile's edges
                }
            }
            .frame(width: 580, height: 118)
            .tile(tint: targeted ? DS.blue : nil)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(targeted ? 0.7 : 0), lineWidth: 1.5))
            .dropDestination(for: URL.self) { urls, _ in
                shelf.add(urls)
                return !urls.isEmpty
            } isTargeted: { targeted = $0 }
            .reveal(shown, delay: 0.08)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .onAppear { shown = true }
    }
}

// MARK: System: CPU, memory, network

@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    @Published private(set) var cpu: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var down: [Double] = []
    @Published private(set) var up: [Double] = []
    private var timer: Timer?
    private var prevTicks: (UInt32, UInt32, UInt32, UInt32)?
    private var prevNet: (UInt64, UInt64)?
    private var prevDate = Date()

    var memory: Double { memoryHistory.last ?? 0 }

    /// Sampling only runs while the System page is on screen.
    func setActive(_ on: Bool) {
        if on {
            guard timer == nil else { return }
            sample()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { if !PowerState.asleep { self?.sample() } }
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func sample() {
        if let c = readCPU() { cpu.append(c); trim(&cpu) }
        memoryHistory.append(readMemory()); trim(&memoryHistory)
        if let (i, o) = readNet() {
            let now = Date()
            if let p = prevNet {
                let dt = max(0.2, now.timeIntervalSince(prevDate))
                down.append(delta(i, p.0) / dt); trim(&down)
                up.append(delta(o, p.1) / dt); trim(&up)
            }
            prevNet = (i, o)
            prevDate = now
        }
    }

    private func trim(_ a: inout [Double]) { if a.count > 40 { a.removeFirst(a.count - 40) } }
    private func delta(_ a: UInt64, _ b: UInt64) -> Double { a >= b ? Double(a - b) : Double(a + (1 << 32) - b) }

    private func readCPU() -> Double? {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = (info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3)   // user, system, idle, nice
        defer { prevTicks = t }
        guard let p = prevTicks else { return nil }
        let user = Double(t.0 &- p.0), system = Double(t.1 &- p.1)
        let idle = Double(t.2 &- p.2), nice = Double(t.3 &- p.3)
        let total = user + system + idle + nice
        return total > 0 ? (user + system + nice) / total : nil
    }

    private func readMemory() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var stats = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let used = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * Double(vm_kernel_page_size)
        return min(1, used / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private func readNet() -> (UInt64, UInt64)? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = pointer.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK) else { continue }
            if String(cString: ifa.ifa_name).hasPrefix("lo") { continue }
            if let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self) {
                inBytes += UInt64(data.pointee.ifi_ibytes)
                outBytes += UInt64(data.pointee.ifi_obytes)
            }
        }
        return (inBytes, outBytes)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color
    var ceiling: Double?

    var body: some View {
        GeometryReader { g in
            let maxValue = max(ceiling ?? (values.max() ?? 1), 0.0001)
            let points: [CGPoint] = values.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(1, values.count - 1)),
                        y: g.size.height * (1 - CGFloat(min(1, v / maxValue))))
            }
            ZStack {
                Path { p in
                    guard let first = points.first, let last = points.last else { return }
                    p.move(to: CGPoint(x: first.x, y: g.size.height))
                    points.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: last.x, y: g.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    points.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct SystemSurface: View {
    @EnvironmentObject var state: NotchState
    @ObservedObject private var sys = SystemMonitor.shared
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
            Spacer().frame(height: state.notch.height + 8)
            ZoneLabel("SYSTEM")
            Spacer().frame(height: 14)
            HStack(spacing: 10) {
                metric("CPU", "\(Int((sys.cpu.last ?? 0) * 100))%", sys.cpu, DS.blue, ceiling: 1)
                metric("MEMORY", "\(Int(sys.memory * 100))%", sys.memoryHistory, DS.violet, ceiling: 1)
                network
            }
            .frame(width: 580)
            .reveal(shown, delay: 0.08)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .onAppear { shown = true; sys.setActive(true) }
        .onDisappear { sys.setActive(false) }
    }

    private func metric(_ title: String, _ value: String, _ values: [Double], _ color: Color, ceiling: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ZoneLabel(title)
            Text(value).font(.system(size: 28, weight: .semibold)).monospacedDigit()
            Sparkline(values: values, color: color, ceiling: ceiling)
        }
        .padding(14)
        .frame(width: 184, height: 118, alignment: .topLeading)
        .tile()
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZoneLabel("NETWORK")
            HStack(spacing: 4) {
                Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.green)
                Text(rate(sys.down.last ?? 0)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            Sparkline(values: sys.down, color: DS.green)
            HStack(spacing: 4) {
                Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.amber)
                Text(rate(sys.up.last ?? 0)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
        }
        .padding(14)
        .frame(width: 184, height: 118, alignment: .topLeading)
        .tile()
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .binary) + "/s"
    }
}
