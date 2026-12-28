import AudioToolbox
import CoreAudio
import Foundation

struct ProbeError: Error, CustomStringConvertible { let description: String }

func check(_ status: OSStatus, _ what: String) throws {
    guard status != noErr else { return }
    let b = withUnsafeBytes(of: status.bigEndian) { Array($0) }
    let code = b.allSatisfy { (32..<127).contains($0) } ? "'\(String(decoding: b, as: UTF8.self))'" : "\(status)"
    throw ProbeError(description: "\(what): \(code)")
}

typealias Selector4 = AudioObjectPropertySelector
let outScope = kAudioObjectPropertyScopeOutput
let inScope = kAudioObjectPropertyScopeInput

extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    func address(_ s: Selector4, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    func value<T: BitwiseCopyable>(_ s: Selector4, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, initial: T) -> T? {
        var a = address(s, scope), v = initial, n = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(self, &a) else { return nil }
        return AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr ? v : nil
    }
    func set<T: BitwiseCopyable>(_ s: Selector4, _ scope: AudioObjectPropertyScope, _ value: T) throws {
        var a = address(s, scope), v = value
        try check(AudioObjectSetPropertyData(self, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v), "set property")
    }
    func ids(_ s: Selector4, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = address(s, scope), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var v = [AudioObjectID](repeating: 0, count: Int(n) / 4)
        guard AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr else { return [] }
        return Array(v.prefix(Int(n) / 4))
    }
    func string(_ s: Selector4) -> String? {
        var a = address(s), v: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
        return AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr ? v?.takeRetainedValue() as String? : nil
    }
    func streamChannels(_ scope: AudioObjectPropertyScope) -> [Int] {
        var a = address(kAudioDevicePropertyStreamConfiguration, scope), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { p.deallocate() }
        guard AudioObjectGetPropertyData(self, &a, 0, nil, &n, p) == noErr else { return [] }
        return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).map { Int($0.mNumberChannels) }
    }
    var name: String { string(kAudioObjectPropertyName) ?? "?" }
    var uid: String { string(kAudioDevicePropertyDeviceUID) ?? "?" }
    var rate: Double { value(kAudioDevicePropertyNominalSampleRate, initial: 0.0) ?? 0 }
    var transport: UInt32 { value(kAudioDevicePropertyTransportType, initial: UInt32(0)) ?? 0 }
    var volume: Float? { value(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, outScope, initial: Float(0)) }
    var muted: Bool { (value(kAudioDevicePropertyMute, outScope, initial: UInt32(0)) ?? 0) != 0 }

    /// The device's current attenuation in dB, whether the control is on the main element or per channel.
    var volumeDecibels: Float? {
        for element in [kAudioObjectPropertyElementMain, 1] {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeDecibels, mScope: outScope, mElement: element)
            var v: Float = 0, n: UInt32 = 4
            if AudioObjectHasProperty(self, &a), AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr { return v }
        }
        return nil
    }
}

func fourCC(_ v: UInt32) -> String { String(decoding: withUnsafeBytes(of: v.bigEndian) { Array($0) }, as: UTF8.self) }
func defaultOutput() -> AudioObjectID { AudioObjectID.system.value(kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(0)) ?? 0 }
func allDevices() -> [AudioObjectID] { AudioObjectID.system.ids(kAudioHardwarePropertyDevices) }
func device(uid: String) -> AudioObjectID? { allDevices().first { $0.uid == uid } }

/// Real hardware outputs only: no virtual devices and nothing the user assembled in Audio MIDI Setup.
func hardwareOutputs() -> [AudioObjectID] {
    allDevices().filter {
        !$0.streamChannels(outScope).isEmpty &&
        ![kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAutoAggregate, kAudioDeviceTransportTypeAirPlay].contains($0.transport)
    }
}

func describeDevices() -> String {
    var lines = ["default=\(defaultOutput().uid) taps=\(AudioObjectID.system.ids(kAudioHardwarePropertyTapList).count)"]
    for d in allDevices() {
        let lat = d.value(kAudioDevicePropertyLatency, outScope, initial: UInt32(0)) ?? 0
        let safety = d.value(kAudioDevicePropertySafetyOffset, outScope, initial: UInt32(0)) ?? 0
        lines.append("\(d.name) uid=\(d.uid) type=\(fourCC(d.transport)) rate=\(d.rate) in=\(d.streamChannels(inScope)) out=\(d.streamChannels(outScope)) vol=\(d.volume.map { "\($0)" } ?? "none") dB=\(d.volumeDecibels.map { "\($0)" } ?? "none") muted=\(d.muted) latency=\(lat)+\(safety)")
        if d.transport == kAudioDeviceTransportTypeAggregate {
            lines.append("   sub: " + d.ids(kAudioAggregateDevicePropertyActiveSubDeviceList).map(\.uid).joined(separator: ", "))
        }
    }
    return lines.joined(separator: "\n")
}
