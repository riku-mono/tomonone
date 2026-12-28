import AVFoundation
import CoreAudio

/// Test source, run as a separate process so that the probe can tap it.
/// Plays to one explicit device, so the system default is never involved.
func playTone(uid: String, hz: Double, dBFS: Double, seconds: Double) throws {
    guard dBFS <= -30 else { throw ProbeError(description: "refusing a tone louder than -30 dBFS") }
    guard var id = device(uid: uid) else { throw ProbeError(description: "no device \(uid)") }
    let engine = AVAudioEngine()
    try check(AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, 4), "select device")
    let rate = id.rate
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    // One second holds a whole number of periods for integer frequencies, so looping is seamless.
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate))!
    buffer.frameLength = buffer.frameCapacity
    let amplitude = Float(pow(10, dBFS / 20))
    for i in 0..<Int(buffer.frameLength) {
        let v = amplitude * Float(sin(2 * .pi * hz.rounded() * Double(i) / rate))
        buffer.floatChannelData![0][i] = v; buffer.floatChannelData![1][i] = v
    }
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    engine.connect(engine.mainMixerNode, to: engine.outputNode, format: format)
    try engine.start()
    player.scheduleBuffer(buffer, at: nil, options: .loops)
    player.play()
    print("tone \(hz)Hz \(dBFS)dBFS on \(id.name) rate=\(rate)")
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    engine.stop()
}
