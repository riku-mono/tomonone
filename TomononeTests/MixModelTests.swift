import Testing
@testable import Tomonone

struct MixModelTests {
    let main = OutputDevice(id: "main", name: "Main", kind: .usb, volume: 0.5, decibels: -20)
    let other = OutputDevice(id: "other", name: "Other", kind: .builtIn, volume: 0.7, decibels: -10)

    func gain(_ d: OutputDevice, main m: OutputDevice? = nil, share: Double = 1, muted: Bool = false, software: Double = 1) -> Float {
        MixModel.gain(for: d, main: m ?? main, share: share, muted: muted, software: software)
    }

    @Test func mainAppliesOnlyItsShare() { #expect(gain(main, share: 0.4) == 0.4) }
    @Test func othersFollowTheMasterInDecibels() { #expect(abs(gain(other, share: 0.5) - 0.05) < 1e-6) }
    @Test func neverAmplifies() {
        var loud = main; loud.decibels = 12
        #expect(gain(other, main: loud, share: 3) == 1)
    }
    @Test func unreadableMasterIsSilentNotLoud() {
        var unknown = main; unknown.decibels = nil
        #expect(gain(other, main: unknown) == 0)
    }
    @Test func nonsenseShareIsSilent() { #expect(gain(main, share: .nan) == 0) }
    @Test func masterAtZeroOrMutedSilencesOthers() {
        var zero = main; zero.volume = 0; zero.decibels = -60
        var muted = main; muted.muted = true
        #expect(gain(other, main: zero) == 0)
        #expect(gain(other, main: muted) == 0)
    }
    @Test func deviceMute() { #expect(gain(other, muted: true) == 0); #expect(gain(main, muted: true) == 0) }
    @Test func softwareMasterAppliesToAllWhenMainHasNoVolume() {
        let monitor = OutputDevice(id: "monitor", name: "Monitor", kind: .display)
        #expect(gain(monitor, main: monitor, share: 1, software: 0.5) == 0.25)
        #expect(gain(other, main: monitor, share: 0.5, software: 0.5) == 0.125)
    }
    @Test func everythingWaitsForTheLatest() {
        #expect(MixModel.delays(["a": 0, "b": 180, "c": -20]) == ["a": 180, "b": 0, "c": 200])
        #expect(MixModel.delays(["a": 0, "b": 0]) == ["a": 0, "b": 0])
        #expect(MixModel.delays([:]).isEmpty && MixModel.delays(["a": .nan])["a"] == 0)
    }
    /// Acceptance 2: 60% -> 0% -> 60% keeps the ratio.
    @Test func ratioSurvivesZero() {
        var m = main
        let before = gain(other, main: m, share: 0.4)
        m.volume = 0; #expect(gain(other, main: m, share: 0.4) == 0)
        m.volume = 0.5; #expect(gain(other, main: m, share: 0.4) == before)
    }
}
