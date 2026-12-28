#if DEBUG
import SwiftUI

private final class PreviewBackend: AudioBackend {
    var broken: Set<String> = [], isPermissionDenied = false
    func start(_ outputs: [String], levels: [String: Level]) async throws { if outputs.contains(where: broken.contains) { throw CancellationError() } }
    func setLevels(_ levels: [String: Level]) {}
    func setClicking(_ on: Bool) {}
    func chime(_ id: String) {}
    func stop() async {}
    func requestPermission() async -> Bool { !isPermissionDenied }
    func setVolume(_ volume: Double, of id: String) {}
    func setMuted(_ muted: Bool, of id: String) {}
}

private struct Sample: View {
    @State private var state: PanelState
    init(_ devices: [OutputDevice] = Self.three, main: String = "a", mainName: String? = nil, add: [String] = [], broken: Set<String> = [], denied: Bool = false, popover: String? = nil, preset: Bool = false, then: [OutputDevice]? = nil) {
        let backend = PreviewBackend()
        backend.broken = broken; backend.isPermissionDenied = denied
        let session = SessionController(backend: backend, store: MemoryStore(Preferences(shares: ["b": 0.4, "c": 0.7])))
        session.update(OutputSnapshot(devices: devices, defaultID: main, defaultName: mainName ?? "EarPods"))
        add.forEach(session.toggle)
        if let then { session.update(OutputSnapshot(devices: then, defaultID: main, defaultName: "EarPods")) }
        if preset { session.addPreset(named: "Desk") }
        let state = PanelState(session: session)
        state.popover = popover; state.hovered = popover
        if let popover { session.setOffset(180, of: popover) }
        _state = State(initialValue: state)
    }
    static let a = OutputDevice(id: "a", name: "EarPods", kind: .usb, volume: 0.6, decibels: -14)
    static let b = OutputDevice(id: "b", name: "MacBook Air Speakers", kind: .builtIn, volume: 0.7, decibels: -10)
    static let c = OutputDevice(id: "c", name: "Living Room", kind: .bluetooth, volume: 0.7, decibels: -10)
    static let three = [a, b, c]
    static var muted: [OutputDevice] { var a = a; a.muted = true; return [a, b, c] }
    static var quiet: [OutputDevice] { var b = b; b.volume = 0.1; return [a, b, c] }
    static var many: [OutputDevice] { three + [OutputDevice(id: "long", name: "A meeting room speaker with a very long name", kind: .bluetooth)] + (1...4).map { OutputDevice(id: "m\($0)", name: "Display \($0)", kind: .display) } }
    var body: some View { PanelCanvas(state: state).padding(40).background(.gray.opacity(0.4)) }
}

#Preview("Off") { Sample() }
#Preview("Playing") { Sample(add: ["b"]) }
#Preview("Playing, dark, Japanese") { Sample(add: ["b", "c"]).environment(\.locale, Locale(identifier: "ja")).preferredColorScheme(.dark) }
#Preview("Muted") { Sample(Sample.muted, add: ["b"]) }
#Preview("One device") { Sample([Sample.a]) }
#Preview("Disconnected") { Sample(add: ["b", "c"], then: [Sample.a, Sample.c]) }
#Preview("Failed") { Sample(add: ["b"], broken: ["b"]) }
#Preview("Too quiet") { Sample(Sample.quiet, add: ["b"]) }
#Preview("No permission") { Sample(add: ["b"], denied: true) }
#Preview("Unsupported output") { Sample(main: "multi", mainName: "Multi-Output Device") }
#Preview("Sync") { Sample(add: ["b", "c"], popover: "c", preset: true) }
#Preview("Welcome") { WelcomeView(request: { false }, done: {}) }
#Preview("Settings") { SettingsView(session: SessionController(backend: PreviewBackend(), store: MemoryStore())) { _ in true } }
#Preview("Many devices") { Sample(Sample.many, add: ["b", "long"]) }

/// `Tomonone --snapshot <folder>`: draws every state without showing a window. Glass and shadows are not captured.
enum Snapshots {
    static func write(to folder: String) {
        let views: [(String, AnyView)] = [
            ("off", AnyView(Sample())), ("playing", AnyView(Sample(add: ["b"]))), ("sync", AnyView(Sample(add: ["b", "c"], popover: "c", preset: true))),
            ("muted", AnyView(Sample(Sample.muted, add: ["b"]))), ("one", AnyView(Sample([Sample.a]))), ("lost", AnyView(Sample(add: ["b", "c"], then: [Sample.a, Sample.c]))),
            ("failed", AnyView(Sample(add: ["b"], broken: ["b"]))), ("quiet", AnyView(Sample(Sample.quiet, add: ["b"]))), ("denied", AnyView(Sample(add: ["b"], denied: true))),
            ("unsupported", AnyView(Sample(main: "multi", mainName: "Multi-Output Device"))), ("many", AnyView(Sample(Sample.many, add: ["b", "long"]))),
            ("welcome", AnyView(WelcomeView(request: { false }, done: {}))), ("settings", AnyView(SettingsView(session: SessionController(backend: PreviewBackend(), store: MemoryStore())) { _ in true })),
        ]
        for (name, view) in views {
            for dark in [false, true] {
                let host = NSHostingView(rootView: view.environment(\.plainSurface, true))
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                host.frame.size = host.fittingSize
                // Lets the fake session start and the layout settle.
                RunLoop.main.run(until: Date().addingTimeInterval(0.25))
                host.frame.size = host.fittingSize; host.layoutSubtreeIfNeeded()
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appending(path: "\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }
}
#endif
