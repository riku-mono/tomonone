import Foundation
import Observation

/// Everything the session needs from Core Audio.
protocol AudioBackend: AnyObject {
    /// Plays to `outputs` (the macOS output first), replacing the current route only once the new one runs.
    /// On failure the previous route is left alone.
    func start(_ outputs: [String], levels: [String: Level]) async throws
    func setLevels(_ levels: [String: Level])
    /// Replaces the sound with a click every second, to line devices up by ear.
    func setClicking(_ on: Bool)
    /// A short confirmation sound from one device, at the level it already has.
    func chime(_ id: String)
    /// Gives playback back to macOS.
    func stop() async
    var isPermissionDenied: Bool { get }
    /// Asks the user if they have not answered yet. False only when refused.
    func requestPermission() async -> Bool
    func setVolume(_ volume: Double, of id: String)
    func setMuted(_ muted: Bool, of id: String)
}

/// The outputs at one moment.
nonisolated struct OutputSnapshot: Equatable, Sendable {
    var devices: [OutputDevice] = []
    /// The macOS output. May name something that is not in `devices`, such as a multi-output device the user made.
    var defaultID: String?
    var defaultName: String?
}

@Observable final class SessionController {
    enum Notice: Equatable { case none, onlyOne, permission, unsupportedOutput(String) }
    struct Row: Identifiable, Equatable {
        enum State { case idle, starting, playing, waiting, failed }
        let id: String
        var name: String
        var kind: OutputDevice.Kind
        var state: State
        var share: Double
        var isMain: Bool
        var isMuted: Bool
        var isTooQuiet: Bool
        var offset: Double
        var asksAboutSync = false
    }

    private(set) var snapshot = OutputSnapshot()
    private(set) var isOn = false
    private(set) var preferences: Preferences
    private(set) var isClicking = false
    private var syncHint: String?
    /// Devices the user added, without the macOS output.
    private var added: [String] = []
    private var failed: Set<String> = []
    private var muted: Set<String> = []
    private var applied: [String] = []
    private var permissionDenied = false

    @ObservationIgnored private let backend: AudioBackend
    @ObservationIgnored private let store: PreferencesStore
    @ObservationIgnored private var appliedRates: [String: Double] = [:]
    @ObservationIgnored private var mustRebuild = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var worker: Task<Void, Never>?

    init(backend: AudioBackend, store: PreferencesStore) {
        self.backend = backend
        self.store = store
        preferences = store.load()
    }

    // MARK: Reading

    var main: OutputDevice? { snapshot.devices.first { $0.id == snapshot.defaultID } }

    var notice: Notice {
        if permissionDenied { return .permission }
        if main == nil, let name = snapshot.defaultName { return .unsupportedOutput(name) }
        return snapshot.devices.count == 1 && !isOn ? .onlyOne : .none
    }

    var rows: [Row] {
        let present = snapshot.devices.sorted { a, _ in a.id == snapshot.defaultID }
        var rows = present.map { d in
            let isMain = d.id == snapshot.defaultID
            let state: Row.State = failed.contains(d.id) ? .failed
                : !isOn || !(isMain || added.contains(d.id)) ? .idle
                : isMain || applied.contains(d.id) ? .playing : .starting
            return Row(id: d.id, name: d.name, kind: d.kind, state: state, share: share(of: d.id), isMain: isMain,
                       isMuted: muted.contains(d.id), isTooQuiet: state == .playing && !isMain && MixModel.isTooQuiet(d), offset: offset(of: d.id),
                       asksAboutSync: state == .playing && syncHint == d.id)
        }
        if isOn {
            for id in added where !snapshot.devices.contains(where: { $0.id == id }) {
                guard let known = preferences.known[id] else { continue }
                rows.append(Row(id: id, name: known.name, kind: known.kind, state: .waiting, share: share(of: id), isMain: false, isMuted: false, isTooQuiet: false, offset: offset(of: id)))
            }
        }
        return rows
    }

    var masterVolume: Double { main.map { $0.volume ?? preferences.softwareMaster } ?? 0 }
    var isMasterMuted: Bool { main?.muted ?? false }
    /// The macOS output starts at 100%, which is how it already sounds. Anything new starts low.
    func share(of id: String) -> Double { preferences.shares[id] ?? (id == snapshot.defaultID ? 1 : MixModel.defaultShare) }

    func offset(of id: String) -> Double { preferences.offsets[id] ?? 0 }
    var preset: Preset? { preferences.presets.first { $0.id == preferences.presetID } }

    // MARK: User actions

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        failed = []
        if on {
            guard let main else { return }
            let others = snapshot.devices.map(\.id).filter { $0 != main.id }
            added = preferences.combination.filter { $0 != main.id }
            if !added.contains(where: others.contains) { added += others.prefix(1) }
            guard added.contains(where: others.contains) else { added = []; return }
            isOn = true
            remember()
        } else {
            isOn = false
        }
        reconcile()
    }

    func toggle(_ id: String) {
        guard let main, id != main.id else { return }
        failed.remove(id)
        if isOn, added.contains(id) {
            added.removeAll { $0 == id }
            // Removing the last one just turns it off: the switch and the preset keep the combination.
            if added.isEmpty { isOn = false } else { editPreset { $0.devices.removeAll { $0 == id } }; remember() }
        } else if snapshot.devices.contains(where: { $0.id == id }) {
            // From off, a device starts a new combination instead of rewriting the chosen preset.
            if !isOn { added = []; preferences.presetID = nil }
            editPreset { if !$0.devices.contains(id) { $0.devices.append(id) } }
            added.append(id)
            isOn = true
            remember()
            if snapshot.devices.contains(where: { $0.id == id && $0.kind == .bluetooth }), preferences.hinted.insert(id).inserted {
                syncHint = id
                save()
            }
        }
        reconcile()
    }

    func setShare(_ value: Double, of id: String) {
        preferences.shares[id] = MixModel.clamp(value)
        editPreset { if $0.devices.contains(id) { $0.shares[id] = MixModel.clamp(value) } }
        applyLevels()
        save()
    }

    /// Positive when this device is heard late.
    func setOffset(_ value: Double, of id: String) {
        guard value.isFinite else { return }
        let value = min(max(value.rounded(), MixModel.offsetRange.lowerBound), MixModel.offsetRange.upperBound)
        preferences.offsets[id] = value
        editPreset { if $0.devices.contains(id) { $0.offsets[id] = value } }
        applyLevels()
        save()
    }
    func setVideoFirst(_ on: Bool) { preferences.videoFirst = on; applyLevels(); save() }
    func setClicking(_ on: Bool) {
        let on = on && !applied.isEmpty
        guard on != isClicking else { return }
        isClicking = on
        backend.setClicking(on)
    }
    func dismissSyncHint() { syncHint = nil }

    // MARK: Presets. The chosen one follows every change, so there is nothing to save.

    func choosePreset(_ id: UUID?) {
        preferences.presetID = id
        guard let preset else { preferences.presetID = nil; save(); return }
        preferences.shares.merge(preset.shares) { $1 }
        preferences.offsets.merge(preset.offsets) { $1 }
        guard let main else { save(); return }
        let others = preset.devices.filter { $0 != main.id }
        guard !others.isEmpty else { isOn = false; save(); reconcile(); return }
        failed = []
        added = others          // whatever is missing shows as waiting and joins later
        isOn = true
        remember()
        reconcile()
    }
    @discardableResult func addPreset(named name: String) -> UUID? {
        guard let main else { return nil }
        let devices = [main.id] + (isOn ? added : preferences.combination.filter { $0 != main.id })
        let preset = Preset(name: name, devices: devices,
                            shares: Dictionary(uniqueKeysWithValues: devices.map { ($0, share(of: $0)) }),
                            offsets: Dictionary(uniqueKeysWithValues: devices.map { ($0, offset(of: $0)) }))
        preferences.presets.append(preset)
        preferences.presetID = preset.id
        save()
        return preset.id
    }
    func renamePreset(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = preferences.presets.firstIndex(where: { $0.id == id }) else { return }
        preferences.presets[i].name = name
        save()
    }
    func deletePreset(_ id: UUID) {
        preferences.presets.removeAll { $0.id == id }
        if preferences.presetID == id { preferences.presetID = nil }
        save()
    }
    private func editPreset(_ change: (inout Preset) -> Void) {
        guard let i = preferences.presets.firstIndex(where: { $0.id == preferences.presetID }) else { return }
        change(&preferences.presets[i])
    }

    func setHotKey(_ key: HotKey?) { preferences.hotKey = key; save() }
    func setWelcomed() { preferences.welcomed = true; save() }

    func setMaster(_ value: Double) {
        guard let main else { return }
        let value = MixModel.clamp(value)
        if main.volume != nil {
            backend.setVolume(value, of: main.id)
            if value > 0, main.muted { backend.setMuted(false, of: main.id) }
        } else {
            preferences.softwareMaster = value
            applyLevels()
            save()
        }
    }
    func toggleMasterMute() { if let main { backend.setMuted(!main.muted, of: main.id) } }
    func toggleMute(_ id: String) {
        if muted.remove(id) == nil { muted.insert(id) }
        applyLevels()
    }
    /// Only ever called from a button the user pressed: we never touch another device's volume on our own.
    func raiseVolume(of id: String) {
        guard let d = snapshot.devices.first(where: { $0.id == id }) else { return }
        if let volume = d.volume, volume < 0.5 { backend.setVolume(0.5, of: id) }
        if d.muted { backend.setMuted(false, of: id) }
    }

    // MARK: Events from the system

    func update(_ new: OutputSnapshot) {
        guard new != snapshot else { return }
        let oldMain = snapshot.defaultID
        snapshot = new
        for d in new.devices { preferences.known[d.id] = .init(name: d.name, kind: d.kind) }

        if isOn, new.defaultID != oldMain { mainChanged(from: oldMain) }
        if applied.contains(where: { id in new.devices.first { $0.id == id }.map { $0.rate != appliedRates[id] } ?? false }) { mustRebuild = true }
        reconcile()
    }

    private func mainChanged(from old: String?) {
        guard let main else {   // now something we cannot drive
            isOn = false
            return
        }
        let oldIsPresent = snapshot.devices.contains { $0.id == old }
        if added.contains(main.id) {
            added.removeAll { $0 == main.id }
            // The user picked another member of the combination, so the two trade places.
            if let old, oldIsPresent { added.append(old) }
        }
        if !added.contains(where: { id in snapshot.devices.contains { $0.id == id } }) { isOn = false } else { remember() }
    }

    /// After waking up, or when the audio server restarted.
    func rebuild() {
        guard isOn else { return }
        mustRebuild = true
        reconcile()
    }

    func recheckPermission() {
        if permissionDenied { permissionDenied = backend.isPermissionDenied }
    }

    /// Waits until the audio matches the state. For tests.
    func settle() async { while let worker { await worker.value } }

    // MARK: Making the audio match the state

    private var desired: [String] {
        guard isOn, let main else { return [] }
        let present = added.filter { id in snapshot.devices.contains { $0.id == id } }
        // With the macOS output alone, plain playback is the same thing and costs nothing.
        return present.isEmpty ? [] : [main.id] + present
    }

    private func reconcile() {
        applyLevels()
        if worker != nil { again = true; return }
        worker = Task {
            repeat { again = false; await step() } while again
            worker = nil
        }
    }

    private func step() async {
        let target = desired
        guard target != applied || (mustRebuild && !target.isEmpty) else { mustRebuild = false; return }
        mustRebuild = false
        guard !target.isEmpty else {
            await backend.stop()
            applied = []
            isClicking = false
            return
        }
        // Settle this before touching the audio: without permission the tap delivers silence while the
        // original sound stays muted.
        guard await backend.requestPermission() else { await deny(); return }
        guard target == desired else { again = true; return }   // things may have changed while the question was open
        do {
            try await backend.start(target, levels: levels(for: target))
            introduce(target.filter { $0 != snapshot.defaultID && !applied.contains($0) })
            applied = target
            if isClicking { backend.setClicking(true) }   // a new route starts without it
            appliedRates = Dictionary(uniqueKeysWithValues: snapshot.devices.map { ($0.id, $0.rate) })
            applyLevels()
        } catch {
            let new = target.filter { !applied.contains($0) && $0 != snapshot.defaultID }
            if new.isEmpty || !applied.contains(where: { $0 == snapshot.defaultID }) {
                // Not the fault of one new device: go back to normal playback.
                await backend.stop()
                applied = []
                failed.formUnion(target.filter { $0 != snapshot.defaultID })
                isOn = false
            } else {
                failed.formUnion(new)
                added.removeAll(where: new.contains)
            }
            again = true
        }
    }

    /// The first time a device joins, it says so itself. Later that would only disturb the music.
    private func introduce(_ ids: [String]) {
        let new = ids.filter { !preferences.introduced.contains($0) && !muted.contains($0) }
        guard !new.isEmpty, !isMasterMuted, !isClicking else { return }
        new.forEach(backend.chime)
        preferences.introduced.formUnion(new)
        save()
    }

    private func deny() async {
        await backend.stop()
        applied = []
        isOn = false
        permissionDenied = true
    }

    private func levels(for ids: [String]) -> [String: Level] {
        guard let main else { return [:] }
        let delays = preferences.videoFirst ? [:] : MixModel.delays(Dictionary(uniqueKeysWithValues: ids.map { ($0, offset(of: $0)) }))
        return Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            snapshot.devices.first { $0.id == id }.map {
                (id, Level(gain: MixModel.gain(for: $0, main: main, share: share(of: id), muted: muted.contains(id), software: preferences.softwareMaster),
                           delay: Float(delays[id] ?? 0)))
            }
        })
    }
    private func applyLevels() {
        if applied.isEmpty { isClicking = false } else { backend.setLevels(levels(for: applied)) }
    }
    private func remember() { preferences.combination = added; save() }
    private func save() { store.save(preferences) }
}
