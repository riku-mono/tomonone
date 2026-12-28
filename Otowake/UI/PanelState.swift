import AppKit
import SwiftUI

/// What only the panel cares about, plus its keyboard control.
@Observable final class PanelState {
    let session: SessionController
    var hovered: String?
    var dragging: String?
    var selected: String?
    var popover: String?
    var renaming: UUID?
    var rowY: [String: CGFloat] = [:]
    @ObservationIgnored var openSettings: () -> Void = {}

    init(session: SessionController) { self.session = session }

    func reset() { hovered = nil; dragging = nil; selected = nil; renaming = nil; closePopover() }
    func togglePopover(_ id: String) {
        let opening = popover != id
        closePopover()
        if opening { popover = id; session.dismissSyncHint() }
    }
    func closePopover() { popover = nil; session.setClicking(false) }
    /// The row the popover belongs to, as long as it plays.
    var popoverRow: SessionController.Row? { session.rows.first { $0.id == popover && $0.state == .playing } }
    func newPreset() { renaming = session.addPreset(named: String(localized: "New Preset")) }

    /// Returns false when the key is not ours.
    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) -> Bool {
        if flags.contains(.command) {
            if characters == "," { openSettings(); return true }
            let presets = session.preferences.presets
            guard let n = Int(characters), presets.indices.contains(n - 1) else { return false }
            animate { session.choosePreset(presets[n - 1].id) }
            return true
        }
        guard flags.isDisjoint(with: [.control, .option]) else { return false }
        let rows = session.rows
        let index = rows.firstIndex { $0.id == selected }
        switch code {
        case 125, 126:   // down, up
            guard !rows.isEmpty else { return true }
            let next = code == 125 ? (index.map { $0 + 1 } ?? 0) : (index.map { $0 - 1 } ?? rows.count - 1)
            animate(Tokens.hoverFade) { selected = rows[min(max(next, 0), rows.count - 1)].id }
        case 123, 124:   // left, right
            if let row = popoverRow {
                let ms = (flags.contains(.shift) ? 1.0 : 10.0) * (code == 124 ? 1 : -1)
                animate(Tokens.follow) { session.setOffset(row.offset + ms, of: row.id) }
                return true
            }
            let step = (flags.contains(.shift) ? 0.01 : 0.05) * (code == 124 ? 1 : -1)
            animate(Tokens.follow) {
                if let index { if rows[index].state == .playing { session.setShare(rows[index].share + step, of: rows[index].id) } }
                else { session.setMaster(session.masterVolume + step) }
            }
        case 49:         // space
            animate { if let selected { session.toggle(selected) } else { session.setOn(!session.isOn) } }
        case 46:         // M
            animate(Tokens.color) { if let selected { session.toggleMute(selected) } else { session.toggleMasterMute() } }
        case 2:          // D
            if let index, rows[index].state == .playing { animate(Tokens.hoverFade) { togglePopover(rows[index].id) } }
        default: return false
        }
        return true
    }
}
