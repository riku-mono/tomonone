#if DEBUG
import AppKit

/// `Tomonone --check`: drives the real devices for a few seconds and prints what happened.
/// Uses throwaway settings and plays the added device at 2%, so it is all but inaudible.
struct DeviceCheck {
    let session: SessionController, engine: AudioEngine, controller: PanelController

    func run() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var failures = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }
        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

        print("permission \(CapturePermission.status.map(String.init) ?? "unknown"), notice \(session.notice)")
        for r in session.rows { print("  \(r.isMain ? "main " : "     ")\(r.kind.rawValue) share \(r.share)") }
        guard let other = session.rows.first(where: { !$0.isMain }), session.main != nil else { print("needs a usable main output and one more"); exit(2) }
        let before = session.snapshot
        session.setShare(0.02, of: other.id)

        let clock = ContinuousClock.now
        print("request answered \(await CapturePermission.request())")
        session.toggle(other.id); await session.settle()
        print("on after \(ContinuousClock.now - clock), permission \(CapturePermission.status.map(String.init) ?? "unknown")")
        expect(session.isOn && session.rows.filter { $0.state == .playing }.count == 2, "two devices are playing (notice \(session.notice))")
        await pause(3)
        var s = engine.stats()
        expect(s.callbacks > 100 && s.jumps == 0 && s.badLayout == 0, "callbacks \(s.callbacks), jumps \(s.jumps), bad \(s.badLayout), worst gap \(s.maxGapMs) ms, peak \(s.tapPeak)")
        if let main = session.main {
            session.setShare(0.05, of: main.id)
            session.setOffset(180, of: other.id); session.setClicking(true); await pause(2.5)
            s = engine.stats()
            expect(session.isClicking && s.jumps == 0 && s.badLayout == 0, "delayed clicks run: worst work \(s.maxWorkMs) ms")
            session.setClicking(false); await pause(0.2)
        }
        let id = session.addPreset(named: "Check")
        session.setOn(false); await session.settle(); session.choosePreset(id); await session.settle()
        expect(session.isOn && session.rows.filter { $0.state == .playing }.count == 2, "a preset starts both devices")
        session.rebuild(); await session.settle(); await pause(1)
        s = engine.stats()
        expect(s.callbacks > 30 && s.badLayout == 0, "rebuilt route runs: callbacks \(s.callbacks)")
        controller.open(); await pause(1); controller.close()
        session.setOn(false); await session.settle()
        expect(engine.stats().callbacks == 0, "nothing runs after turning off")
        await pause(0.5)
        expect(session.snapshot == before, "devices, volumes and the macOS output are unchanged")
        if CommandLine.arguments.contains("--hold") { session.setOn(true); await session.settle(); print("holding"); return }
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
