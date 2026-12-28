import AppKit
import SwiftUI

struct Glass: ViewModifier {
    func body(content: Content) -> some View { content.glassEffect(.regular, in: .rect(cornerRadius: Tokens.panelRadius, style: .continuous)) }
}

/// The window is a fixed, transparent canvas. Only the SwiftUI content changes height, so the top edge cannot jump.
struct Canvas: View {
    let model: PanelModel
    var body: some View {
        HStack(alignment: .top, spacing: Tokens.popoverGap) {
            ZStack(alignment: .top) {
                Color.clear.frame(width: Tokens.popoverWidth, height: 1)
                if let i = model.popoverIndex {
                    DelayPopover(model: model, index: i).modifier(Glass()).padding(.top, max((model.rowY[model.devices[i].id] ?? 0) - 8, 0)).transition(.opacity)
                }
            }
            PanelView(model: model) { PrototypeMenu(model: model) }.modifier(Glass())
        }
        .padding(.horizontal, Tokens.shadowMargin).padding(.top, 6)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct PrototypeMenu: View {
    @Bindable var model: PanelModel
    @State private var look = 0
    var body: some View {
        Picker("状態を見る", selection: Binding(get: { model.scenario }, set: { s in model.animate { model.load(s) } })) { ForEach(Scenario.allCases, id: \.self) { Text($0.rawValue) } }
        Picker("外観", selection: Binding(get: { look }, set: { look = $0; NSApp.appearance = $0 == 0 ? nil : NSAppearance(named: $0 == 1 ? .aqua : .darkAqua) })) {
            Text("システムに合わせる").tag(0); Text("ライト").tag(1); Text("ダーク").tag(2)
        }
        Divider()
        Button("試作を終了") { NSApp.terminate(nil) }
    }
}

final class Panel: NSPanel { override var canBecomeKey: Bool { true } }

final class Controller: NSObject, NSApplicationDelegate {
    let model = PanelModel()
    private(set) var panel: Panel!
    private var item: NSStatusItem!
    private var outside: Any?

    func applicationDidFinishLaunching(_: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: .leftMouseDown)
        trackIcon()

        let size = NSSize(width: Tokens.popoverWidth + Tokens.popoverGap + Tokens.panelWidth + Tokens.shadowMargin * 2, height: Tokens.windowHeight)
        panel = Panel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .popUpMenu; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.animationBehavior = .none
        let host = NSHostingView(rootView: Canvas(model: model))
        host.sizingOptions = []; host.frame.size = size
        panel.contentView = host
        host.layoutSubtreeIfNeeded()

        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] e in
            nonisolated(unsafe) let event = e
            return MainActor.assumeIsolated { self?.consumes(event) ?? false } ? nil : e
        }
        if CommandLine.arguments.contains("--selftest") { Task { await SelfTest(self).run() } }
    }

    private func trackIcon() {
        withObservationTracking {
            let image = NSImage(systemSymbolName: model.on ? "hifispeaker.2.fill" : "hifispeaker.2", accessibilityDescription: "同時再生")
            image?.isTemplate = true; item.button?.image = image
        } onChange: { [weak self] in Task { @MainActor in self?.trackIcon() } }
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true { model.animate { model.setOn(!model.on) }; return }
        panel.isVisible ? close() : open()
    }
    func open() {
        guard let window = item.button?.window, let screen = window.screen ?? NSScreen.main else { return }
        let anchor = window.frame, inset = Tokens.shadowMargin + Tokens.popoverWidth + Tokens.popoverGap
        let left = min(max(anchor.midX - Tokens.panelWidth / 2, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - Tokens.panelWidth - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: left - inset, y: anchor.minY))
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }
    func close() {
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        model.popover = nil; model.selected = nil; model.hovered = nil; model.clicking = false
        panel.orderOut(nil); item.button?.highlight(false)
    }

    private func consumes(_ e: NSEvent) -> Bool {
        if e.type == .scrollWheel {
            let delta = e.hasPreciseScrollingDeltas ? 1.0 : 8.0
            if e.window === item.button?.window { model.setMaster(model.master + e.scrollingDeltaY * delta / 400); return true }
            // Sideways only, so that a long list still scrolls.
            guard e.window === panel, abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY), let i = model.index(model.hovered), model.devices[i].state == .playing else { return false }
            model.setShare(model.devices[i].id, model.devices[i].share + e.scrollingDeltaX * delta / Tokens.panelWidth)
            return true
        }
        guard e.window === panel else { return false }
        if e.keyCode == 53 {
            if model.popover != nil { model.animate(Tokens.hoverFade) { model.popover = nil; model.clicking = false } } else { close() }
            return true
        }
        return model.key(e.keyCode, e.charactersIgnoringModifiers ?? "", e.modifierFlags) 
    }
}

/// Drives the real panel with events posted to this process only. Needs no permissions.
struct SelfTest {
    let c: Controller
    init(_ c: Controller) { self.c = c }
    func pause(_ s: Double = 0.4) async { try? await Task.sleep(for: .seconds(s)) }
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) {
        // x, y are measured from the panel's top-left corner.
        let p = NSPoint(x: Tokens.shadowMargin + Tokens.popoverWidth + Tokens.popoverGap + x, y: Tokens.windowHeight - 6 - y)
        NSApp.postEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!, atStart: false)
    }
    func click(_ x: CGFloat, _ y: CGFloat) async { mouse(.leftMouseDown, x, y); await pause(0.05); mouse(.leftMouseUp, x, y); await pause(0.7) }
    func drag(_ x: CGFloat, _ y: CGFloat, by dx: CGFloat) async {
        mouse(.leftMouseDown, x, y)
        for i in 1...10 { await pause(0.02); mouse(.leftMouseDragged, x + dx * CGFloat(i) / 10, y) }
        await pause(0.05); mouse(.leftMouseUp, x + dx, y); await pause(0.7)
    }
    func press(_ code: UInt16, _ text: String = "") async {
        NSApp.postEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!, atStart: false)
        await pause()
    }
    func run() async {
        var failures = 0
        func expect(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }
        let m = c.model
        await pause(1)
        let t = ContinuousClock.now; c.open(); c.panel.displayIfNeeded()
        print("open took \(ContinuousClock.now - t)")
        await pause(0.8)
        let top = c.panel.frame.maxY
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        print("visible=\(c.panel.isVisible) key=\(c.panel.isKeyWindow) occluded=\(!c.panel.occlusionState.contains(.visible)) frame=\(c.panel.frame) screen=\(c.panel.screen?.frame ?? .zero) locked=\(session["CGSSessionScreenIsLocked"] ?? 0) displayAsleep=\(CGDisplayIsAsleep(CGMainDisplayID()))")
        print("rows at \(m.devices.map { m.rowY[$0.id] ?? -1 })")
        for y: CGFloat in [24, 62, 154] {
            let p = NSPoint(x: Tokens.shadowMargin + Tokens.popoverWidth + Tokens.popoverGap + 150, y: Tokens.windowHeight - 6 - y)
            print("hit \(y): \(c.panel.contentView?.hitTest(p).map { String(describing: type(of: $0)) } ?? "nothing")")
        }
        expect(c.panel.isVisible && c.panel.isKeyWindow, "panel is visible and key")
        await drag(150, 62, by: 56); expect(abs(m.master - 0.8) < 0.02, "drag master +20% -> \(m.master)")
        await click(200, 62); expect(abs(m.master - 0.8) < 0.02, "click does not move master -> \(m.master)")
        await drag(150, 154, by: 84); expect(abs(m.devices[1].share - 0.7) < 0.02, "drag second row +30% -> \(m.devices[1].share)")
        await drag(150, 110, by: 60); expect(m.devices[0].share == 1, "drag past the end stays at 100%")
        await click(29, 196); expect(m.devices[2].state == .playing && m.hint == m.devices[2].id, "circle adds the Bluetooth device and shows the hint")
        await click(100, 230); expect(m.popover == m.devices[2].id, "hint opens the popover")
        await press(53); expect(m.popover == nil && c.panel.isVisible, "Esc closes the popover first")
        await click(29, 110); expect(m.devices[0].state == .playing, "the macOS output cannot be removed")
        await press(125); await press(125); await press(123); expect(abs(m.devices[1].share - 0.65) < 0.02, "down, down, left -> \(m.devices[1].share)")
        await press(2, "d"); expect(m.popover == m.devices[1].id, "D opens the popover"); await press(53)
        await press(49, " "); expect(m.devices[1].state == .idle, "Space removes the row")
        await click(270, 24); expect(!m.on, "switch turns off"); await click(270, 24)
        expect(m.on && m.devices[2].state == .playing && m.devices[1].state == .idle, "switch restores the last combination")
        expect(c.panel.frame.maxY == top, "top edge did not move")
        for s in Scenario.allCases { m.load(s); await pause(0.15) }
        await press(53); expect(!c.panel.isVisible, "Esc closes the panel")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }
}

@main enum Main {
    static let controller = Controller()   // NSApplication.delegate is weak
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory); app.delegate = controller
        app.run()
    }
}
