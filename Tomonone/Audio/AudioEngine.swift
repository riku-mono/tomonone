import AudioToolbox
import CoreAudio
import Foundation
import os

private nonisolated let log = Logger(subsystem: "me.riku-mono.Tomonone", category: "audio")

/// One running path: tap of everything but this app -> private aggregate -> each output.
/// Private objects disappear with the process, so even a crash leaves nothing behind.
private nonisolated final class Route {
    let outputs: [String]
    private var tap = AudioObjectID(0)
    private var aggregate = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?
    private(set) var mixer: OpaquePointer?

    init(_ outputs: [String], levels: [String: Level]) throws {
        self.outputs = outputs
        do { try build(levels) } catch { stop(); throw error }
    }

    private func build(_ levels: [String: Level]) throws {
        var pid = getpid(), me = AudioObjectID(0), n = UInt32(MemoryLayout<AudioObjectID>.size)
        var translate = AudioObjectID.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        try check(AudioObjectGetPropertyData(.system, &translate, UInt32(MemoryLayout<pid_t>.size), &pid, &n, &me), "own process")
        // Capturing ourselves would feed back.
        guard me != 0 else { throw AudioError(step: "own process is unknown") }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [me])
        description.name = "Tomonone"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap), "create tap")

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tomonone",
            kAudioAggregateDeviceUIDKey: "me.riku-mono.Tomonone.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,   // 1 would merge the outputs (docs/m0-results.md)
            kAudioAggregateDeviceMainSubDeviceKey: outputs[0],
            kAudioAggregateDeviceSubDeviceListKey: outputs.enumerated().map { i, uid in
                [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: i == 0 ? 0 : 1,
                 kAudioSubDeviceInputChannelsKey: 0] as [String: Any]
            },
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: 1]],
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate), "create aggregate")

        let channels = try outputs.map { uid in
            guard let count = AudioObjectID.device(uid: uid)?.channels(AudioObjectID.outputScope).reduce(0, +), count > 0 else { throw AudioError(step: "output is gone") }
            return count
        }
        // Sub-devices join asynchronously.
        let deadline = Date().addingTimeInterval(3)
        var ins: [Int] = [], outs: [Int] = []
        repeat {
            Thread.sleep(forTimeInterval: 0.02)
            ins = aggregate.channels(kAudioObjectPropertyScopeInput)
            outs = aggregate.channels(AudioObjectID.outputScope)
        } while (ins.isEmpty || outs.reduce(0, +) < channels.reduce(0, +)) && Date() < deadline
        let rate = aggregate.rate
        log.notice("route: \(self.outputs.count) outputs, rate \(rate), in \(ins, privacy: .public), out \(outs, privacy: .public)")
        // Anything but the tap would be a microphone, which this app must never open.
        guard ins == [2] else { throw AudioError(step: "unexpected input layout \(ins)") }
        guard outs.reduce(0, +) == channels.reduce(0, +) else { throw AudioError(step: "unexpected output layout \(outs)") }

        guard let mixer = rt_create(rate, Int32(outputs.count)) else { throw AudioError(step: "create mixer") }
        self.mixer = mixer
        let places = outs.enumerated().flatMap { b, count in (0..<count).map { (Int32(b), Int32($0)) } }
        var first = 0
        for (i, count) in channels.enumerated() {
            let left = places[first], right = count > 1 ? places[first + 1] : (-1, 0)
            rt_map(mixer, Int32(i), left.0, left.1, right.0, right.1)
            first += count
        }
        setLevels(levels)
        try check(AudioDeviceCreateIOProcID(aggregate, rt_ioproc, UnsafeMutableRawPointer(mixer), &proc), "create IOProc")
        try check(AudioDeviceStart(aggregate, proc), "start")
    }

    func setLevels(_ levels: [String: Level]) {
        guard let mixer else { return }
        // A missing gain means silence, never full volume.
        for (i, uid) in outputs.enumerated() {
            rt_set_gain(mixer, Int32(i), levels[uid]?.gain ?? 0)
            rt_set_delay_ms(mixer, Int32(i), levels[uid]?.delay ?? 0)
        }
    }

    func chime(_ uid: String) { if let mixer, let i = outputs.firstIndex(of: uid) { rt_chime(mixer, Int32(i)) } }
    func setClicking(_ on: Bool) { if let mixer { rt_set_click(mixer, on) } }

    /// Once nothing reads the tap, macOS plays the original sound again.
    func stop() {
        if aggregate != 0 {
            if let proc { AudioDeviceStop(aggregate, proc); AudioDeviceDestroyIOProcID(aggregate, proc) }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        if let mixer { rt_destroy(mixer) }
        proc = nil; aggregate = 0; tap = 0; mixer = nil
    }
}

/// Owns the route. Core Audio calls can block for a long time, so they all happen on one background queue.
nonisolated final class AudioEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "me.riku-mono.Tomonone.audio", qos: .userInitiated)
    private var route: Route?            // queue only
    private var timer: DispatchSourceTimer?

    func start(_ outputs: [String], levels: [String: Level]) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    // The old route keeps playing until the new one runs, so changes never fall back to full volume.
                    let new = try Route(outputs, levels: levels)
                    self.route?.stop()
                    self.route = new
                    self.watch()
                    done.resume()
                } catch {
                    log.error("start failed: \(String(describing: error))")
                    done.resume(throwing: error)
                }
            }
        }
    }
    func setLevels(_ levels: [String: Level]) { queue.async { self.route?.setLevels(levels) } }
    func chime(_ uid: String) { queue.async { self.route?.chime(uid) } }
    func setClicking(_ on: Bool) { queue.async { self.route?.setClicking(on) } }
    func stop() async { await withCheckedContinuation { done in queue.async { self.tearDown(); done.resume() } } }
    /// For quitting: returns once playback belongs to macOS again.
    func stopNow() { queue.sync { tearDown() } }

    private func tearDown() {
        timer?.cancel(); timer = nil
        guard route != nil else { return }
        route?.stop(); route = nil
        log.notice("stopped")
    }

    /// One line a minute, to find out about dropouts during everyday use.
    private func watch() {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(5))
        t.setEventHandler { [weak self] in _ = self?.logStats() }
        t.resume()
        timer = t
    }
    private func logStats() -> RTStats {
        var s = RTStats()
        if let mixer = route?.mixer { rt_read_stats(mixer, &s) }
        log.notice("stats: callbacks \(s.callbacks), jumps \(s.jumps), bad \(s.badLayout), worst gap \(s.maxGapMs) ms, worst work \(s.maxWorkMs) ms, peak \(s.tapPeak)")
        return s
    }
    func stats() -> RTStats { queue.sync { logStats() } }
}

/// macOS has no public way to ask about "System Audio Recording". Without the answer a refusal looks like silence
/// while the original sound stays muted, so ask TCC directly and carry on if that ever stops working.
nonisolated enum CapturePermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @Sendable @convention(block) (Bool) -> Void) -> Void
    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_NOW).flatMap { dlsym($0, name) }
    }
    private static let preflight = symbol("TCCAccessPreflight").map { unsafeBitCast($0, to: Preflight.self) }
    private static let ask = symbol("TCCAccessRequest").map { unsafeBitCast($0, to: Request.self) }
    /// 0 granted, 1 denied, 2 not asked yet, nil unknown.
    static var status: Int? { preflight?("kTCCServiceAudioCapture" as CFString, nil) }
    static var isDenied: Bool { status == 1 }
    static func request() async -> Bool {
        if status == 0 { return true }
        guard let ask else { return !isDenied }
        return await withCheckedContinuation { done in ask("kTCCServiceAudioCapture" as CFString, nil) { done.resume(returning: $0) } }
    }
}

final class LiveBackend: AudioBackend {
    let engine = AudioEngine()
    let catalog: DeviceCatalog
    init(catalog: DeviceCatalog) { self.catalog = catalog }
    func start(_ outputs: [String], levels: [String: Level]) async throws { try await engine.start(outputs, levels: levels) }
    func setLevels(_ levels: [String: Level]) { engine.setLevels(levels) }
    func chime(_ id: String) { engine.chime(id) }
    func setClicking(_ on: Bool) { engine.setClicking(on) }
    func stop() async { await engine.stop() }
    var isPermissionDenied: Bool { CapturePermission.isDenied }
    func requestPermission() async -> Bool { await CapturePermission.request() }
    func setVolume(_ volume: Double, of id: String) { catalog.setVolume(volume, of: id) }
    func setMuted(_ muted: Bool, of id: String) { catalog.setMuted(muted, of: id) }
}
