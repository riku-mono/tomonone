import AppKit
import SwiftUI

/// What only the panel cares about, plus its keyboard control.
@Observable final class PanelState {
    let session: SessionController
    var hovered: String?
    var dragging: String?
    var selected: String?

    init(session: SessionController) { self.session = session }

    func reset() { hovered = nil; dragging = nil; selected = nil }

    /// Returns false when the key is not ours.
    func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Bool {
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let rows = session.rows
        let index = rows.firstIndex { $0.id == selected }
        switch code {
        case 125, 126:   // down, up
            guard !rows.isEmpty else { return true }
            let next = code == 125 ? (index.map { $0 + 1 } ?? 0) : (index.map { $0 - 1 } ?? rows.count - 1)
            animate(Tokens.hoverFade) { selected = rows[min(max(next, 0), rows.count - 1)].id }
        case 123, 124:   // left, right
            let step = (flags.contains(.shift) ? 0.01 : 0.05) * (code == 124 ? 1 : -1)
            animate(Tokens.follow) {
                if let index { if rows[index].state == .playing { session.setShare(rows[index].share + step, of: rows[index].id) } }
                else { session.setMaster(session.masterVolume + step) }
            }
        case 49:         // space
            animate { if let selected { session.toggle(selected) } else { session.setOn(!session.isOn) } }
        case 46:         // M
            animate(Tokens.color) { if let selected { session.toggleMute(selected) } else { session.toggleMasterMute() } }
        default: return false
        }
        return true
    }
}
