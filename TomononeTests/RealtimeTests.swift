import CoreAudio
import Testing
@testable import Tomonone

/// Runs the real callback on hand-made buffers.
struct RealtimeTests {
    static let rate = 48000.0
    /// Feeds a constant level and returns the left and right samples of each output.
    func run(_ outputs: Int, gains: [Float], frames: Int, input: Float = 0.5, inputChannels: UInt32 = 2, delay: Float = 0, mono: Bool = false, click: Bool = false, chime: Int32? = nil) -> [[Float]] {
        let m = rt_create(Self.rate, Int32(outputs))!
        defer { rt_destroy(m) }
        for o in 0..<outputs {
            rt_map(m, Int32(o), Int32(o), 0, mono ? -1 : Int32(o), mono ? 0 : 1)
            rt_set_gain(m, Int32(o), gains[o]); rt_set_delay_ms(m, Int32(o), delay)
        }
        rt_set_click(m, click)
        if let chime { rt_chime(m, chime) }
        let width = mono ? 1 : 2, block = 512
        var result = [[Float]](repeating: [], count: outputs)
        var source = [Float](repeating: input, count: block * Int(inputChannels))
        let out = AudioBufferList.allocate(maximumBuffers: outputs)
        defer { free(out.unsafeMutablePointer) }
        for o in 0..<outputs { out[o] = AudioBuffer(mNumberChannels: UInt32(width), mDataByteSize: UInt32(block * width * 4), mData: malloc(block * width * 4)) }
        defer { for o in 0..<outputs { free(out[o].mData) } }
        var time = AudioTimeStamp()
        for _ in 0..<(frames / block) {
            source.withUnsafeMutableBytes { p in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: inputChannels, mDataByteSize: UInt32(p.count), mData: p.baseAddress))
                _ = rt_ioproc(0, &time, &list, &time, out.unsafeMutablePointer, &time, UnsafeMutableRawPointer(m))
            }
            for o in 0..<outputs { result[o] += UnsafeBufferPointer(start: out[o].mData!.assumingMemoryBound(to: Float.self), count: block * width) }
        }
        return result
    }

    @Test func startsSilentAndRampsUp() {
        let s = run(1, gains: [1], frames: 48000)[0]
        #expect(s[0] < 0.001)
        #expect(abs(s[2 * 12000] - 0.25) < 0.01)   // halfway after 0.25 s
        #expect(s.last == 0.5)
        #expect(zip(s, s.dropFirst()).allSatisfy { abs($1 - $0) < 0.0001 })
    }
    @Test func outputsHaveTheirOwnGain() {
        let s = run(2, gains: [1, 0.2], frames: 48000)
        #expect(s[0].last == 0.5 && abs(s[1].last! - 0.1) < 1e-6)
    }
    @Test func badGainsAndSamplesAreHarmless() {
        #expect(run(1, gains: [.nan], frames: 4096)[0].allSatisfy { $0 == 0 })
        #expect(run(1, gains: [-1], frames: 4096)[0].allSatisfy { $0 == 0 })
        #expect(run(1, gains: [50], frames: 48000)[0].allSatisfy { $0 <= 0.5 })
        #expect(run(1, gains: [1], frames: 48000, input: .nan)[0].allSatisfy { $0 == 0 })
        #expect(run(1, gains: [1], frames: 48000, input: 9)[0].allSatisfy { $0 <= 1 })
    }
    @Test func unexpectedInputIsSilent() { #expect(run(1, gains: [1], frames: 4096, inputChannels: 1)[0].allSatisfy { $0 == 0 }) }
    @Test func monoOutput() { #expect(run(1, gains: [1], frames: 48000, mono: true)[0].last == 0.5) }
    @Test func delayHoldsTheSoundBack() {
        let s = run(1, gains: [1], frames: 60000, delay: 500)[0]
        #expect(s[2 * 20000] == 0 && s.last == 0.5)
    }
    @Test func clicksReplaceTheSound() {
        let s = run(1, gains: [1], frames: 96000, click: true)[0]
        let left = stride(from: 48000 * 2, to: s.count, by: 2).map { s[$0] }   // after the ramp
        #expect(left.map(abs).max()! > 0.05 && left.map(abs).max()! <= 0.25)
        #expect(left.filter { abs($0) > 0.001 }.count < 2000)   // silence in between, no music
    }
    @Test func theConfirmationPlaysOnceFromOneOutputAtItsGain() {
        let s = run(2, gains: [1, 0.2], frames: 96256, input: 0, chime: 1)
        #expect(s[0].allSatisfy { $0 == 0 })
        let peak = s[1].map(abs).max()!
        #expect(peak > 0.01 && peak <= 0.25 * 0.2)
        #expect(s[1].prefix(2 * 23000).allSatisfy { $0 == 0 })          // waits for the ramp
        #expect(s[1].suffix(2 * 19000).allSatisfy { $0 == 0 })          // and ends
        #expect(zip(s[1].enumerated().filter { $0.offset % 2 == 0 }, s[1].enumerated().filter { $0.offset % 2 == 0 }.dropFirst()).allSatisfy { abs($1.element - $0.element) < 0.01 })   // no pops
        #expect(run(1, gains: [0], frames: 96256, input: 0, chime: 0)[0].allSatisfy { $0 == 0 })
        #expect(run(1, gains: [1], frames: 96256, input: 1, chime: 0)[0].allSatisfy { $0 <= 1 })
    }
    @Test func rejectsNonsense() { #expect(rt_create(0, 1) == nil && rt_create(48000, 0) == nil && rt_create(48000, 99) == nil) }
}
