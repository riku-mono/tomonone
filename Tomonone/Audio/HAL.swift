import AudioToolbox
import CoreAudio
import Foundation

nonisolated struct AudioError: Error, CustomStringConvertible {
    let step: String
    var status: OSStatus = 0
    var description: String { "\(step) (\(status))" }
}
nonisolated func check(_ status: OSStatus, _ step: String) throws {
    if status != noErr { throw AudioError(step: step, status: status) }
}

/// Thin typed access to Core Audio objects.
nonisolated extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let outputScope = kAudioObjectPropertyScopeOutput
    static let volumeSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: element)
    }
    func read<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = address, v = initial, n = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(self, &a), AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr else { return nil }
        return v
    }
    func write<T: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, _ value: T) {
        var a = address, v = value
        AudioObjectSetPropertyData(self, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v)
    }
    func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        var a = address, settable = DarwinBoolean(false)
        return AudioObjectHasProperty(self, &a) && AudioObjectIsPropertySettable(self, &a, &settable) == noErr && settable.boolValue
    }
    func string(_ s: AudioObjectPropertySelector) -> String? {
        var a = Self.address(s), v: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
        return AudioObjectGetPropertyData(self, &a, 0, nil, &n, &v) == noErr ? v?.takeRetainedValue() as String? : nil
    }
    func channels(_ scope: AudioObjectPropertyScope) -> [Int] {
        var a = Self.address(kAudioDevicePropertyStreamConfiguration, scope), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16)
        defer { p.deallocate() }
        guard AudioObjectGetPropertyData(self, &a, 0, nil, &n, p) == noErr else { return [] }
        return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).map { Int($0.mNumberChannels) }
    }
    static var devices: [AudioObjectID] {
        var a = address(kAudioHardwarePropertyDevices), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids
    }
    static func device(uid: String) -> AudioObjectID? { devices.first { $0.uid == uid } }

    var uid: String? { string(kAudioDevicePropertyDeviceUID) }
    var name: String { string(kAudioObjectPropertyName) ?? "?" }
    var rate: Double { read(Self.address(kAudioDevicePropertyNominalSampleRate), 0.0) ?? 0 }
    var transport: UInt32 { read(Self.address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0 }

    var volume: Double? {
        let a = Self.address(Self.volumeSelector, Self.outputScope)
        return isSettable(a) ? read(a, Float(0)).map(Double.init) : nil
    }
    var decibels: Double? {
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1] {
            if let v = read(Self.address(kAudioDevicePropertyVolumeDecibels, Self.outputScope, element: element), Float(0)) { return Double(v) }
        }
        return nil
    }
    var isMuted: Bool { (read(Self.address(kAudioDevicePropertyMute, Self.outputScope), UInt32(0)) ?? 0) != 0 }
}
