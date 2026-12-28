#if DEBUG
import SwiftUI

private final class PreviewBackend: AudioBackend {
    var broken: Set<String> = [], isPermissionDenied = false
    func start(_ outputs: [String], gains: [String: Float]) async throws { if outputs.contains(where: broken.contains) { throw CancellationError() } }
    func setGains(_ gains: [String: Float]) {}
    func stop() async {}
    func requestPermission() async -> Bool { !isPermissionDenied }
    func setVolume(_ volume: Double, of id: String) {}
    func setMuted(_ muted: Bool, of id: String) {}
}

private struct Sample: View {
    @State private var state: PanelState
    init(_ devices: [OutputDevice] = Self.three, main: String = "a", mainName: String? = nil, add: [String] = [], broken: Set<String> = [], denied: Bool = false, then: [OutputDevice]? = nil) {
        let backend = PreviewBackend()
        backend.broken = broken; backend.isPermissionDenied = denied
        let session = SessionController(backend: backend, store: MemoryStore(Preferences(shares: ["b": 0.4, "c": 0.7])))
        session.update(OutputSnapshot(devices: devices, defaultID: main, defaultName: mainName ?? "EarPods"))
        add.forEach(session.toggle)
        if let then { session.update(OutputSnapshot(devices: then, defaultID: main, defaultName: "EarPods")) }
        _state = State(initialValue: PanelState(session: session))
    }
    static let a = OutputDevice(id: "a", name: "EarPods", kind: .usb, volume: 0.6, decibels: -14)
    static let b = OutputDevice(id: "b", name: "MacBook Air Speakers", kind: .builtIn, volume: 0.7, decibels: -10)
    static let c = OutputDevice(id: "c", name: "Living Room", kind: .bluetooth, volume: 0.7, decibels: -10)
    static let three = [a, b, c]
    static var muted: [OutputDevice] { var a = a; a.muted = true; return [a, b, c] }
    static var quiet: [OutputDevice] { var b = b; b.volume = 0.1; return [a, b, c] }
    static var many: [OutputDevice] { three + [OutputDevice(id: "long", name: "A meeting room speaker with a very long name", kind: .bluetooth)] + (1...4).map { OutputDevice(id: "m\($0)", name: "Display \($0)", kind: .display) } }
    var body: some View { PanelView(state: state).padding(40).background(.blue.gradient) }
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
#Preview("Many devices") { Sample(Sample.many, add: ["b", "long"]) }
#endif
