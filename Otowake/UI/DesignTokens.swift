import SwiftUI

/// Every size, colour and duration of the UI (DESIGN.md 4).
enum Tokens {
    static let panelWidth: CGFloat = 300, panelRadius: CGFloat = 22, padding: CGFloat = 10
    static let innerRadius: CGFloat = 12, unit: CGFloat = 4, inset: CGFloat = 6, group: CGFloat = 12
    static let masterHeight: CGFloat = 32, idleRow: CGFloat = 36, playingRow: CGFloat = 40, messageRow: CGFloat = 52, noteHeight: CGFloat = 24
    static let circle: CGFloat = 26, symbol: CGFloat = 13
    static let grip = CGSize(width: 3, height: 16)
    static let switchSize = CGSize(width: 36, height: 20), switchKnob = CGSize(width: 21, height: 16)
    static let buttonHeight: CGFloat = 28, muteTarget: CGFloat = 40
    static let maxVisibleRows = 6
    static let popoverWidth: CGFloat = 252, popoverGap: CGFloat = 10, popoverLift: CGFloat = 8
    static let thinBar: CGFloat = 4, knob: CGFloat = 12, moreTarget: CGFloat = 24
    static let welcomeWidth: CGFloat = 380, settingsWidth: CGFloat = 400, windowPadding: CGFloat = 28
    static let shadowMargin: CGFloat = 32, windowHeight: CGFloat = 600, menuBarGap: CGFloat = 6

    static let name = Font.system(size: 13, weight: .medium)
    static let detail = Font.system(size: 11).monospacedDigit()
    static let track = Color.primary.opacity(0.10), hover = Color.primary.opacity(0.06), off = Color.primary.opacity(0.18)
    static let fill = 0.24, mutedFill = 0.10, mutedMaster = 0.35, waiting = 0.55, starting = 0.5

    static let expand = Animation.spring(duration: 0.28, bounce: 0.08)
    static let release = Animation.spring(duration: 0.28, bounce: 0.2)
    static let color = Animation.easeOut(duration: 0.15), hoverFade = Animation.easeOut(duration: 0.1), follow = Animation.easeOut(duration: 0.12)
    static let reduced = Animation.easeOut(duration: 0.1)
}

/// Movement becomes a short fade when the user asked for less motion.
func animate(_ animation: Animation = Tokens.expand, _ change: () -> Void) {
    withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? Tokens.reduced : animation, change)
}
