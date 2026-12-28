import Foundation
import Testing
@testable import Tomonone

final class FakeBackend: AudioBackend {
    struct Failure: Error {}
    var starts: [[String]] = []
    var stops = 0
    var playing: [String] = []
    var levels: [String: Level] = [:]
    var gains: [String: Float] { levels.mapValues(\.gain) }
    var delays: [String: Float] { levels.mapValues(\.delay) }
    var clicking = false
    var chimes: [String] = []
    var broken: Set<String> = []
    var isPermissionDenied = false
    var volumes: [String: Double] = [:]

    func start(_ outputs: [String], levels: [String: Level]) async throws {
        starts.append(outputs)
        await Task.yield()
        if outputs.contains(where: broken.contains) { throw Failure() }
        playing = outputs; self.levels = levels; clicking = false
    }
    func setLevels(_ levels: [String: Level]) { self.levels = levels }
    func setClicking(_ on: Bool) { clicking = on }
    func chime(_ id: String) { chimes.append(id) }
    func requestPermission() async -> Bool { await Task.yield(); return !isPermissionDenied }
    func stop() async { stops += 1; playing = [] }
    func setVolume(_ volume: Double, of id: String) { volumes[id] = volume }
    func setMuted(_ muted: Bool, of id: String) {}
}

struct SessionControllerTests {
    let backend = FakeBackend()
    let store = MemoryStore()
    let session: SessionController
    let a = OutputDevice(id: "a", name: "A", kind: .usb, volume: 0.5, decibels: -20)
    let b = OutputDevice(id: "b", name: "B", kind: .builtIn, volume: 0.7, decibels: -10)
    let c = OutputDevice(id: "c", name: "C", kind: .bluetooth, volume: 0.7, decibels: -10)

    init() { session = SessionController(backend: backend, store: store) }

    func see(_ devices: [OutputDevice], main: String? = "a", name: String? = nil) async {
        session.update(OutputSnapshot(devices: devices, defaultID: main, defaultName: name ?? devices.first { $0.id == main }?.name))
        await session.settle()
    }
    func toggle(_ id: String) async { session.toggle(id); await session.settle() }
    func state(_ id: String) -> SessionController.Row.State? { session.rows.first { $0.id == id }?.state }

    @Test func nothingRunsUntilAsked() async {
        await see([a, b])
        #expect(backend.starts.isEmpty)
        #expect(state("a") == .idle)
    }
    @Test func addingADeviceTurnsItOnWithMainFirst() async {
        await see([b, a]); await toggle("b")
        #expect(backend.playing == ["a", "b"])
        #expect(session.isOn && state("a") == .playing && state("b") == .playing)
        #expect(session.rows.first?.id == "a")
        #expect(abs(backend.gains["b"]! - Float(MixModel.defaultShare * 0.1)) < 1e-6)
    }
    @Test func removingTheLastAddedDeviceTurnsItOffButIsRemembered() async {
        await see([a, b]); await toggle("b"); await toggle("b")
        #expect(!session.isOn && backend.playing.isEmpty)
        session.setOn(true); await session.settle()
        #expect(backend.playing == ["a", "b"])
    }
    @Test func theMainDeviceCannotBeRemoved() async {
        await see([a, b]); await toggle("b"); await toggle("a")
        #expect(backend.playing == ["a", "b"])
    }
    @Test func aBrokenNewDeviceLeavesTheOthersPlaying() async {
        backend.broken = ["c"]
        await see([a, b, c]); await toggle("b"); await toggle("c")
        #expect(session.isOn && backend.playing == ["a", "b"] && backend.stops == 0)
        #expect(state("c") == .failed && state("b") == .playing)
        backend.broken = []; await toggle("c")
        #expect(backend.playing == ["a", "b", "c"])
    }
    @Test func failingToStartReturnsToNormalPlayback() async {
        backend.broken = ["b"]
        await see([a, b]); await toggle("b")
        #expect(!session.isOn && backend.playing.isEmpty && backend.stops > 0)
        #expect(state("b") == .failed && state("a") == .idle)
    }
    @Test func unpluggedDeviceWaitsAndComesBack() async {
        await see([a, b, c]); await toggle("b"); await toggle("c")
        await see([a, c])
        #expect(backend.playing == ["a", "c"] && state("b") == .waiting)
        await see([a, b, c])
        #expect(Set(backend.playing) == ["a", "b", "c"] && state("b") == .playing)
    }
    @Test func waitingForTheOnlyAddedDeviceUsesPlainPlayback() async {
        await see([a, b]); await toggle("b"); await see([a])
        #expect(session.isOn && backend.playing.isEmpty && state("b") == .waiting)
        await see([a, b])
        #expect(backend.playing == ["a", "b"])
    }
    @Test func losingTheMainDeviceContinuesOnTheNewOne() async {
        await see([a, b, c]); await toggle("b"); await toggle("c")
        await see([b, c], main: "b")
        #expect(backend.playing == ["b", "c"])
    }
    @Test func losingTheMainDeviceOfTwoTurnsItOff() async {
        await see([a, b]); await toggle("b"); await see([b], main: "b")
        #expect(!session.isOn && backend.playing.isEmpty)
    }
    @Test func choosingAnotherMemberInMacOSSwapsThem() async {
        await see([a, b]); await toggle("b"); await see([a, b], main: "b")
        #expect(session.isOn && backend.playing == ["b", "a"])
    }
    @Test func choosingAnOutsiderInMacOSReplacesTheMain() async {
        await see([a, b, c]); await toggle("b"); await see([a, b, c], main: "c")
        #expect(backend.playing == ["c", "b"])
    }
    @Test func aUserMadeDeviceAsOutputTurnsItOffAndExplains() async {
        await see([a, b]); await toggle("b"); await see([a, b], main: "multi", name: "Multi")
        #expect(!session.isOn && backend.playing.isEmpty)
        #expect(session.notice == .unsupportedOutput("Multi"))
        await toggle("b"); session.setOn(true); await session.settle()
        #expect(backend.playing.isEmpty)
    }
    @Test func sampleRateChangeAndWakeRebuildOnce() async {
        await see([a, b]); await toggle("b")
        var faster = b; faster.rate = 96000
        await see([a, faster]); #expect(backend.starts.count == 2)
        await see([a, faster]); #expect(backend.starts.count == 2)
        session.rebuild(); await session.settle(); #expect(backend.starts.count == 3)
    }
    @Test func volumeChangesDoNotRebuild() async {
        await see([a, b]); await toggle("b"); session.setShare(1, of: "b")
        var quieter = a; quieter.volume = 0.2; quieter.decibels = -40
        await see([quieter, b])
        #expect(backend.starts.count == 1)
        #expect(abs(backend.gains["b"]! - 0.01) < 1e-6)
    }
    @Test func refusedPermissionNeverTouchesTheAudio() async {
        backend.isPermissionDenied = true
        await see([a, b]); await toggle("b")
        #expect(!session.isOn && backend.starts.isEmpty && session.notice == .permission)
        backend.isPermissionDenied = false; session.recheckPermission()
        #expect(session.notice == .none)
    }
    @Test func rapidTogglingEndsInTheLastState() async {
        await see([a, b, c])
        for _ in 0..<5 { session.toggle("b"); session.toggle("c") }
        await session.settle()
        #expect(Set(backend.playing) == ["a", "b", "c"])
        session.setOn(false); session.setOn(true); session.setOn(false); await session.settle()
        #expect(backend.playing.isEmpty)
    }
    @Test func quietDeviceIsFlaggedAndOnlyRaisedOnRequest() async {
        var quiet = b; quiet.volume = 0.12
        await see([a, quiet]); await toggle("b")
        #expect(session.rows.first { $0.id == "b" }!.isTooQuiet && backend.volumes.isEmpty)
        session.raiseVolume(of: "b")
        #expect(backend.volumes == ["b": 0.5])
    }
    @Test func aLateDeviceHoldsTheOthersBack() async {
        await see([a, b, c]); await toggle("b"); await toggle("c")
        session.setOffset(180, of: "c")
        #expect(backend.delays == ["a": 180, "b": 180, "c": 0])
        session.setVideoFirst(true); #expect(backend.delays.values.allSatisfy { $0 == 0 })
        session.setVideoFirst(false); session.setOffset(-9999, of: "c")
        #expect(backend.delays == ["a": 0, "b": 0, "c": 500])
        await toggle("c"); #expect(backend.delays == ["a": 0, "b": 0])
    }
    @Test func bluetoothAsksAboutSyncOnlyOnce() async {
        func asks() -> Bool { session.rows.contains { $0.asksAboutSync } }
        await see([a, b, c]); await toggle("b"); #expect(!asks())
        await toggle("c"); #expect(asks())
        session.dismissSyncHint(); await toggle("c"); await toggle("c"); #expect(!asks())
    }
    @Test func clickingSurvivesARebuildAndEndsWithPlayback() async {
        await see([a, b]); session.setClicking(true); #expect(!session.isClicking)
        await toggle("b"); session.setClicking(true); session.rebuild(); await session.settle()
        #expect(backend.clicking && session.isClicking)
        session.setOn(false); await session.settle(); #expect(!session.isClicking)
    }
    @Test func presetsRestoreTheCombinationAndFollowChanges() async {
        await see([a, b, c]); await toggle("b"); session.setShare(0.8, of: "b")
        let desk = session.addPreset(named: "Desk")!
        session.choosePreset(nil); await toggle("b"); await toggle("c"); session.setShare(0.1, of: "b")
        #expect(backend.playing == ["a", "c"])
        session.choosePreset(desk); await session.settle()
        #expect(backend.playing == ["a", "b"] && session.share(of: "b") == 0.8)
        await toggle("c"); session.setShare(0.5, of: "c")
        #expect(session.preset?.devices == ["a", "b", "c"] && session.preset?.shares["c"] == 0.5)
    }
    @Test func turningOffAndStartingAnewLeaveThePresetAlone() async {
        await see([a, b, c]); await toggle("b"); let id = session.addPreset(named: "Desk")!
        await toggle("b")
        #expect(!session.isOn && session.preset?.devices == ["a", "b"])
        await toggle("c")
        #expect(backend.playing == ["a", "c"] && session.preset == nil)
        #expect(session.preferences.presets.first { $0.id == id }?.devices == ["a", "b"])
    }
    @Test func unpluggingDoesNotChangeAPreset() async {
        await see([a, b, c]); await toggle("b"); await toggle("c"); session.addPreset(named: "All")
        await see([b, c], main: "b"); await see([a, b, c])
        #expect(session.preset?.devices == ["a", "b", "c"])
    }
    @Test func aPresetStartsWithWhatIsThere() async {
        await see([a, b, c]); await toggle("b"); await toggle("c")
        let all = session.addPreset(named: "All")!
        session.setOn(false); await see([a, b]); session.choosePreset(all); await session.settle()
        #expect(backend.playing == ["a", "b"] && state("c") == .waiting)
        await see([a, b, c]); #expect(backend.playing == ["a", "b", "c"])
    }
    @Test func presetNamesAndDeletion() async {
        await see([a, b]); await toggle("b")
        let id = session.addPreset(named: "One")!
        session.renamePreset(id, to: "  "); #expect(session.preset?.name == "One")
        session.renamePreset(id, to: " Two "); #expect(session.preset?.name == "Two")
        session.deletePreset(id); #expect(session.preset == nil && session.isOn)
    }
    @Test func aDeviceConfirmsItselfOnlyTheFirstTime() async {
        await see([a, b, c]); await toggle("b")
        #expect(backend.chimes == ["b"])
        await toggle("b"); await toggle("b"); session.rebuild(); await session.settle()
        #expect(backend.chimes == ["b"])
        await toggle("c")
        #expect(backend.chimes == ["b", "c"] && store.value.introduced == ["b", "c"])
    }
    @Test func aFailedOrMutedStartDoesNotUseUpTheConfirmation() async {
        backend.broken = ["b"]
        await see([a, b]); await toggle("b")
        #expect(backend.chimes.isEmpty)
        backend.broken = []
        var silent = a; silent.muted = true
        await see([silent, b]); await toggle("b")
        #expect(session.isOn && backend.chimes.isEmpty)
        await toggle("b"); await see([a, b]); await toggle("b")
        #expect(backend.chimes == ["b"])
    }
    @Test func settingsFromM1AreKept() throws {
        let old = #"{"combination":["b"],"shares":{"b":0.4},"known":{"b":{"name":"B","kind":"usb"}},"softwareMaster":0.3}"#
        let p = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(p.combination == ["b"] && p.shares == ["b": 0.4] && p.known["b"]?.name == "B" && p.presets.isEmpty)
    }
    @Test func preferencesSurviveAFileRoundTripAndGarbage() throws {
        let url = URL.temporaryDirectory.appending(path: "tomonone-\(UUID().uuidString)/settings.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = FileStore(url: url)
        var p = Preferences(); p.combination = ["b"]; p.shares = ["b": 0.4]
        file.save(p); #expect(file.load() == p)
        try Data("nope".utf8).write(to: url); #expect(file.load() == Preferences())
    }
}
