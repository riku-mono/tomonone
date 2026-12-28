import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

func option(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: "--" + name), i + 1 < a.count else { return nil }
    return a[i + 1]
}
func flag(_ name: String) -> Bool { CommandLine.arguments.contains("--" + name) }
func dB(_ linear: Double) -> String { linear > 0 ? String(format: "%.1f", 20 * log10(linear)) : "-inf" }

/// Prints one line per interval. --out uid[,gain[,delayMs]] may be repeated; the first is the clock.
func measure() throws {
    let a = CommandLine.arguments
    let specs = a.indices.filter { a[$0] == "--out" && $0 + 1 < a.count }.map { i -> OutputSpec in
        // Built-in UIDs contain commas, so gain and delay are split off with '@'.
        let p = a[i + 1].split(separator: "@").map(String.init)
        return OutputSpec(uid: p[0], gain: p.count > 1 ? Float(p[1]) ?? 0 : 0, delayMs: p.count > 2 ? Float(p[2]) ?? 0 : 0)
    }
    let seconds = Double(option("seconds") ?? "10") ?? 10, interval = Double(option("interval") ?? "1") ?? 1
    let silent = !flag("audible")
    let engine = Engine()
    let begin = Date()
    try engine.start(outputs: specs, stacked: flag("stacked"), silent: silent, toneHz: Double(option("tone-hz") ?? "0") ?? 0)
    print("started in \(Int(Date().timeIntervalSince(begin) * 1000))ms silent=\(silent) \(engine.layout)")
    var last = engine.stats()
    while Date().timeIntervalSince(begin) < seconds {
        RunLoop.main.run(until: Date().addingTimeInterval(interval))
        let s = engine.stats()
        let frames = Double(s.frames - last.frames)
        let rms = frames > 0 ? sqrt((s.tapSumSquares - last.tapSumSquares) / (2 * frames)) : 0
        let outs = [s.outPeak.0, s.outPeak.1, s.outPeak.2, s.outPeak.3].prefix(specs.count).map { dB(Double($0)) }.joined(separator: "/")
        let vols = specs.map { device(uid: $0.uid)?.volume.map { String(format: "%.2f", $0) } ?? "-" }.joined(separator: "/")
        print(String(format: "t=%.0f frames=%.0f tapRMS=%@ tapPeak=%@ out=%@ vol=%@ resid=%.2e jumps=%llu bad=%llu over=%d gap=%.1fms work=%.3fms",
                     Date().timeIntervalSince(begin), frames, dB(rms), dB(Double(s.tapPeak)), outs, vols, s.toneResidual,
                     s.sampleTimeJumps, s.badLayout, engine.overloads, s.maxGapMs, s.maxWorkMs))
        last = s
    }
    engine.stop()
    print("stopped")
}

/// Lowers one device's volume, then mutes it, then puts both back. Never goes above the starting value.
func dip(uid: String) throws {
    guard let d = device(uid: uid), let original = d.volume else { throw ProbeError(description: "no volume on \(uid)") }
    let wasMuted: UInt32 = d.muted ? 1 : 0
    let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    defer {
        try? d.set(volume, outScope, original)
        try? d.set(kAudioDevicePropertyMute, outScope, wasMuted)
        print("restored volume=\(d.volume ?? -1) muted=\(d.muted)")
    }
    try d.set(volume, outScope, original * 0.25)
    print("dip volume=\(d.volume ?? -1) dB=\(d.volumeDecibels ?? 0)"); Thread.sleep(forTimeInterval: 3)
    try d.set(kAudioDevicePropertyMute, outScope, UInt32(1))
    print("dip muted=\(d.muted)"); Thread.sleep(forTimeInterval: 3)
}

@MainActor @Observable final class Model {
    struct Row: Identifiable { let id: String; let name: String; var on: Bool; var share: Double; var delay: Double }
    var rows: [Row] = []
    var mainUID = ""
    var running = false
    var message = "停止中"
    @ObservationIgnored private let engine = Engine()
    @ObservationIgnored private var active: [String] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var loggedMinute = 0
    @ObservationIgnored private var worst = (gap: 0.0, work: 0.0)

    init() {
        rows = hardwareOutputs().map { Row(id: $0.uid, name: $0.name, on: true, share: 0.2, delay: 0) }
        mainUID = rows.first { $0.id == defaultOutput().uid }?.id ?? rows.first?.id ?? ""
    }

    /// The main device already attenuates by M in hardware; the others need M in software.
    /// An unreadable M means we cannot know how loud it would be, so those stay silent.
    private func gain(_ r: Row) -> Float {
        if r.id == mainUID { return Float(r.share) }
        guard let main = device(uid: mainUID), !main.muted, let m = main.volumeDecibels else { return 0 }
        return Float(r.share) * pow(10, min(m, 0) / 20)
    }
    func apply() {
        for (i, uid) in active.enumerated() {
            guard let r = rows.first(where: { $0.id == uid }) else { continue }
            engine.setGain(i, gain(r)); engine.setDelay(i, Float(r.delay))
        }
    }
    func toggle() {
        if running { finish("停止しました。通常の再生に戻っています"); return }
        let chosen = rows.filter(\.on).sorted { a, _ in a.id == mainUID }
        guard chosen.first?.id == mainUID else { message = "「主」にチェックを入れてください"; return }
        do {
            try engine.start(outputs: chosen.map { OutputSpec(uid: $0.id, gain: gain($0), delayMs: Float($0.delay)) }, stacked: false, silent: false)
            active = chosen.map(\.id); running = true
            began = Date(); loggedMinute = 0; worst = (0, 0)
            print("gui started \(engine.layout)")
            timer = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        } catch { finish("開始できませんでした: \(error)") }
    }
    func finish(_ text: String) { timer?.invalidate(); timer = nil; engine.stop(); running = false; active = []; message = text; print(text) }
    private func tick() {
        apply()   // follows the volume keys
        let s = engine.stats()
        let m = device(uid: mainUID)?.volumeDecibels.map { String(format: "%.1f dB", $0) } ?? "不明"
        let elapsed = Int(Date().timeIntervalSince(began))
        worst = (max(worst.gap, s.maxGapMs), max(worst.work, s.maxWorkMs))
        if elapsed / 60 > loggedMinute {
            loggedMinute = elapsed / 60
            print(String(format: "min=%d frames=%llu jumps=%llu over=%d bad=%llu worstGap=%.1fms worstWork=%.3fms tap=%@", loggedMinute, s.frames, s.sampleTimeJumps, engine.overloads, s.badLayout, worst.gap, worst.work, dB(Double(s.tapPeak))))
            worst = (0, 0)
        }
        message = String(format: "%d:%02d / ", elapsed / 60, elapsed % 60) + "取り込み \(dB(Double(s.tapPeak))) dB / 主の音量 \(m) / 途切れ \(s.sampleTimeJumps) / 過負荷 \(engine.overloads) / 形式不一致 \(s.badLayout)"
        if active.contains(where: { device(uid: $0) == nil }) { finish("装置が外れたので停止しました") }
    }
}

struct ProbeView: View {
    @Bindable var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("主", selection: $model.mainUID) { ForEach(model.rows) { Text($0.name).tag($0.id) } }.disabled(model.running)
            ForEach($model.rows) { $row in
                VStack(alignment: .leading) {
                    Toggle(row.name, isOn: $row.on).disabled(model.running)
                    LabeledContent("割合 \(Int(row.share * 100))%") { Slider(value: $row.share, in: 0...1) }
                    LabeledContent("遅延 \(Int(row.delay))ms") { Slider(value: $row.delay, in: 0...1000) }
                }
            }
            Button(model.running ? "停止" : "開始") { model.toggle() }.keyboardShortcut(.defaultAction)
            Text(model.message).font(.caption).monospacedDigit().textSelection(.enabled)
        }
        .padding(20).frame(width: 460)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
}
struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @State private var model = Model()
    var body: some Scene { Window("DualAudio M0", id: "main") { ProbeView(model: model) }.windowResizability(.contentSize) }
}

@main enum Entry {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        do {
            switch CommandLine.arguments.dropFirst().first {
            case "devices": print(describeDevices())
            case "measure": try measure()
            case "dip": try dip(uid: option("uid") ?? "")
            case "tone": try playTone(uid: option("uid") ?? "", hz: Double(option("hz") ?? "1000")!, dBFS: Double(option("db") ?? "-50")!, seconds: Double(option("seconds") ?? "10")!)
            case let other? where !other.hasPrefix("-"): throw ProbeError(description: "unknown command \(other)")
            default: ProbeApp.main()
            }
        } catch { print("FAILED \(error)"); exit(1) }
    }
}
