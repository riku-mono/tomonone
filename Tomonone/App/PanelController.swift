import AppKit
import SwiftUI

private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }

/// The menu bar icon and the panel below it. The window is a fixed, transparent canvas and only its
/// content changes height, so the top edge cannot jump.
final class PanelController: NSObject {
    private let state: PanelState
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: Panel
    private var outside: Any?
    private var local: Any?
    private var session: SessionController { state.session }

    init(state: PanelState) {
        self.state = state
        let size = NSSize(width: Tokens.popoverWidth + Tokens.popoverGap + Tokens.panelWidth + Tokens.shadowMargin * 2, height: Tokens.windowHeight)
        panel = Panel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .popUpMenu; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.animationBehavior = .none
        let host = NSHostingView(rootView: PanelCanvas(state: state).padding(.top, Tokens.menuBarGap).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        host.sizingOptions = []; host.frame.size = size
        panel.contentView = host
        host.layoutSubtreeIfNeeded()   // so that the first click is fast too

        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: .leftMouseDown)
        trackIcon()
        local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            nonisolated(unsafe) let event = event
            return MainActor.assumeIsolated { self?.consumes(event) ?? false } ? nil : event
        }
    }

    private func trackIcon() {
        withObservationTracking {
            let image = NSImage(systemSymbolName: session.isOn ? "hifispeaker.2.fill" : "hifispeaker.2", accessibilityDescription: "Tomonone")
            image?.isTemplate = true
            item.button?.image = image
        } onChange: { [weak self] in Task { @MainActor in self?.trackIcon() } }
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true { session.setOn(!session.isOn) }
        else if panel.isVisible { close() } else { open() }
    }
    func open() {
        guard !panel.isVisible, let window = item.button?.window, let screen = window.screen ?? NSScreen.main else { return }
        session.recheckPermission()
        let edge: CGFloat = 8
        let left = min(max(window.frame.midX - Tokens.panelWidth / 2, screen.visibleFrame.minX + edge), screen.visibleFrame.maxX - Tokens.panelWidth - edge)
        panel.setFrameTopLeftPoint(NSPoint(x: left - Tokens.shadowMargin - Tokens.popoverWidth - Tokens.popoverGap, y: window.frame.minY))
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }
    func close() {
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        state.reset()
        panel.orderOut(nil)
        item.button?.highlight(false)
    }

    private func consumes(_ event: NSEvent) -> Bool {
        if event.type == .scrollWheel {
            let scale = event.hasPreciseScrollingDeltas ? 1.0 : 8.0
            if event.window === item.button?.window { session.setMaster(session.masterVolume + event.scrollingDeltaY * scale / 400); return true }
            // Sideways only, so that a long list still scrolls.
            guard event.window === panel, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
                  let row = session.rows.first(where: { $0.id == state.hovered }), row.state == .playing else { return false }
            session.setShare(row.share + event.scrollingDeltaX * scale / Tokens.panelWidth, of: row.id)
            return true
        }
        guard event.window === panel else { return false }
        if panel.firstResponder is NSText {   // naming a preset
            if event.keyCode == 53 { state.renaming = nil; return true }
            return false
        }
        if event.keyCode == 53 {
            if state.popover != nil { animate(Tokens.hoverFade) { state.closePopover() } } else { close() }
            return true
        }
        // Command-Q only closes the panel: stopping the sound by accident would be worse.
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "q" { close(); return true }
        return state.key(event.keyCode, event.charactersIgnoringModifiers ?? "", event.modifierFlags)
    }
}
