import AudioToolbox
import CoreAudio
import Foundation

/// Watches the real outputs. Virtual devices, and devices the user assembled, are left out:
/// playing into them could loop our own output back.
final class DeviceCatalog {
    var onChange: ((OutputSnapshot) -> Void)?
    var onServiceRestart: (() -> Void)?
    private(set) var snapshot = OutputSnapshot()
    private var watched: [AudioObjectID] = []
    private var pending: Task<Void, Never>?
    private lazy var structureListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.structureChanged() } }
    private lazy var valueListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.valuesChanged() } }
    private lazy var restartListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.watched = []; self?.refresh(); self?.onServiceRestart?() }
    }
    private static let deviceProperties = [
        AudioObjectID.address(AudioObjectID.volumeSelector, AudioObjectID.outputScope),
        AudioObjectID.address(kAudioDevicePropertyMute, AudioObjectID.outputScope),
        AudioObjectID.address(kAudioDevicePropertyNominalSampleRate),
    ]

    func start() {
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = AudioObjectID.address(s)
            AudioObjectAddPropertyListenerBlock(.system, &a, .main, structureListener)
        }
        var a = AudioObjectID.address(kAudioHardwarePropertyServiceRestarted)
        AudioObjectAddPropertyListenerBlock(.system, &a, .main, restartListener)
        refresh()
    }

    func setVolume(_ volume: Double, of id: String) {
        AudioObjectID.device(uid: id)?.write(AudioObjectID.address(AudioObjectID.volumeSelector, AudioObjectID.outputScope), Float(volume))
    }
    func setMuted(_ muted: Bool, of id: String) {
        AudioObjectID.device(uid: id)?.write(AudioObjectID.address(kAudioDevicePropertyMute, AudioObjectID.outputScope), UInt32(muted ? 1 : 0))
    }

    /// Unplugging reports the list and the new default separately; wait for both.
    private func structureChanged() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { self?.refresh() }
        }
    }

    private func valuesChanged() {
        var new = snapshot
        for id in watched {
            guard let uid = id.uid, let i = new.devices.firstIndex(where: { $0.id == uid }) else { continue }
            new.devices[i] = Self.describe(id, uid)
        }
        publish(new)
    }

    private func refresh() {
        let ids = AudioObjectID.devices.filter(Self.isHardwareOutput)
        for id in watched where !ids.contains(id) { listen(id, false) }
        for id in ids where !watched.contains(id) { listen(id, true) }
        watched = ids
        let main = AudioObjectID.system.read(AudioObjectID.address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)).flatMap { $0 == 0 ? nil : $0 }
        publish(OutputSnapshot(devices: ids.compactMap { id in id.uid.map { Self.describe(id, $0) } }, defaultID: main?.uid, defaultName: main?.name))
    }

    private func publish(_ new: OutputSnapshot) {
        guard new != snapshot else { return }
        snapshot = new
        onChange?(new)
    }

    private func listen(_ id: AudioObjectID, _ on: Bool) {
        for property in Self.deviceProperties {
            var a = property
            if on { AudioObjectAddPropertyListenerBlock(id, &a, .main, valueListener) } else { AudioObjectRemovePropertyListenerBlock(id, &a, .main, valueListener) }
        }
    }

    private static func isHardwareOutput(_ id: AudioObjectID) -> Bool {
        guard !id.channels(AudioObjectID.outputScope).isEmpty else { return false }
        switch id.transport {
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate, kAudioDeviceTransportTypeVirtual,
             kAudioDeviceTransportTypeAirPlay, kAudioDeviceTransportTypeUnknown: return false
        default: return true
        }
    }
    private static func describe(_ id: AudioObjectID, _ uid: String) -> OutputDevice {
        let kind: OutputDevice.Kind = switch id.transport {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .display
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        default: .other
        }
        return OutputDevice(id: uid, name: id.name, kind: kind, volume: id.volume, decibels: id.decibels, muted: id.isMuted, rate: id.rate)
    }
}
