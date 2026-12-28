import AudioToolbox
import CoreAudio
import Foundation

struct OutputSpec { var uid: String; var gain: Float; var delayMs: Float }

/// Tap of everything except this process -> private aggregate -> each output.
final class Engine {
    private(set) var tap = AudioObjectID(0)
    private(set) var aggregate = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?
    private(set) var core: OpaquePointer?
    private(set) var layout = ""
    private(set) var rate = 0.0
    private(set) var overloads = 0
    private var overloadBlock: AudioObjectPropertyListenerBlock?

    /// The first output is the clock; every other one is drift corrected against it.
    func start(outputs: [OutputSpec], stacked: Bool, silent: Bool, toneHz: Double = 0) throws {
        precondition(core == nil)
        guard !outputs.isEmpty, outputs.count <= Int(RT_MAX_OUTS) else { throw ProbeError(description: "bad output count") }
        do { try build(outputs, stacked, silent, toneHz) } catch { stop(); throw error }
    }

    private func build(_ outputs: [OutputSpec], _ stacked: Bool, _ silent: Bool, _ toneHz: Double) throws {
        var pid = getpid(), me = AudioObjectID(0), n = UInt32(4)
        var a = AudioObjectID.system.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        try check(AudioObjectGetPropertyData(.system, &a, UInt32(MemoryLayout<pid_t>.size), &pid, &n, &me), "own process object")
        // Without this exclusion we would capture our own output and feed back.
        guard me != 0 else { throw ProbeError(description: "own process object is unknown") }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [me])
        description.name = "DualAudio M0"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap), "create tap")
        let format = tap.value(kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DualAudio M0",
            kAudioAggregateDeviceUIDKey: "me.riku-mono.m0probe.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: stacked ? 1 : 0,
            kAudioAggregateDeviceMainSubDeviceKey: outputs[0].uid,
            kAudioAggregateDeviceSubDeviceListKey: outputs.enumerated().map { i, o in
                // channels-in 0: a headset's microphone must never be opened.
                [kAudioSubDeviceUIDKey: o.uid, kAudioSubDeviceDriftCompensationKey: i == 0 ? 0 : 1,
                 kAudioSubDeviceInputChannelsKey: 0] as [String: Any]
            },
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: 1]],
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate), "create aggregate")

        // Sub-devices appear asynchronously.
        let expected = outputs.reduce(0) { $0 + (device(uid: $1.uid)?.streamChannels(outScope).reduce(0, +) ?? 0) }
        let deadline = Date().addingTimeInterval(3)
        var ins: [Int] = [], outs: [Int] = []
        repeat {
            Thread.sleep(forTimeInterval: 0.05)
            ins = aggregate.streamChannels(inScope); outs = aggregate.streamChannels(outScope)
        } while (ins.isEmpty || (!stacked && outs.reduce(0, +) < expected)) && Date() < deadline

        rate = aggregate.rate
        layout = "stacked=\(stacked) rate=\(rate) in=\(ins) out=\(outs) tapFormat=\(format.map { "\($0.mSampleRate)Hz \($0.mChannelsPerFrame)ch flags=\($0.mFormatFlags)" } ?? "?")"
        guard ins.count == 1, ins[0] == 2 else { throw ProbeError(description: "expected only the tap as input: \(layout)") }
        guard let c = rt_create(rate, 0, Int32(outputs.count), toneHz) else { throw ProbeError(description: "rt_create") }
        core = c

        // Outputs come out in sub-device order; walk channels to find each one's buffer.
        var starts: [(buffer: Int, channel: Int)] = []
        for (b, channels) in outs.enumerated() { for ch in 0..<channels { starts.append((b, ch)) } }
        var cursor = 0
        for (i, o) in outputs.enumerated() {
            if cursor < starts.count { rt_map_output(c, Int32(i), Int32(starts[cursor].buffer), Int32(starts[cursor].channel)) }
            cursor += device(uid: o.uid)?.streamChannels(outScope).reduce(0, +) ?? 0
            rt_set_gain(c, Int32(i), o.gain)
            rt_set_delay_ms(c, Int32(i), o.delayMs)
        }
        rt_set_silent(c, silent)

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.overloads += 1 }
        var oa = aggregate.address(kAudioDeviceProcessorOverload)
        try check(AudioObjectAddPropertyListenerBlock(aggregate, &oa, .main, block), "overload listener")
        overloadBlock = block

        try check(AudioDeviceCreateIOProcID(aggregate, rt_ioproc, UnsafeMutableRawPointer(c), &proc), "create IOProc")
        try check(AudioDeviceStart(aggregate, proc), "start")
    }

    func stats() -> RTStats { var s = RTStats(); if let core { rt_read_stats(core, &s) }; return s }
    func setGain(_ i: Int, _ v: Float) { if let core { rt_set_gain(core, Int32(i), v) } }
    func setDelay(_ i: Int, _ v: Float) { if let core { rt_set_delay_ms(core, Int32(i), v) } }

    /// Reading the tap ends here, which is what gives playback back to macOS.
    func stop() {
        if aggregate != 0 {
            if let proc { AudioDeviceStop(aggregate, proc); AudioDeviceDestroyIOProcID(aggregate, proc) }
            if let overloadBlock { var oa = aggregate.address(kAudioDeviceProcessorOverload); AudioObjectRemovePropertyListenerBlock(aggregate, &oa, .main, overloadBlock) }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        if let core { rt_destroy(core) }
        proc = nil; overloadBlock = nil; aggregate = 0; tap = 0; core = nil
    }
}
