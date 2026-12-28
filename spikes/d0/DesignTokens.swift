import SwiftUI

enum Tokens {
    static let panelWidth: CGFloat = 300, panelRadius: CGFloat = 22, padding: CGFloat = 10
    static let innerRadius: CGFloat = 12, unit: CGFloat = 4, group: CGFloat = 12
    static let masterHeight: CGFloat = 32, idleRow: CGFloat = 36, playingRow: CGFloat = 40, messageRow: CGFloat = 52
    static let grip = CGSize(width: 3, height: 16)
    static let circle: CGFloat = 26, symbol: CGFloat = 13
    static let thinBar: CGFloat = 4, knob: CGFloat = 12
    static let switchSize = CGSize(width: 36, height: 20)
    static let popoverWidth: CGFloat = 252
    static let name = Font.system(size: 13, weight: .medium)
    static let detail = Font.system(size: 11).monospacedDigit()
    static let track = Color.primary.opacity(0.10), hover = Color.primary.opacity(0.06)
    static let popoverGap: CGFloat = 10, shadowMargin: CGFloat = 32, windowHeight: CGFloat = 660
    static let maxVisibleRows = 6
    static let expand = Animation.spring(duration: 0.28, bounce: 0.08)
    static let color = Animation.easeOut(duration: 0.15), hoverFade = Animation.easeOut(duration: 0.1), follow = Animation.easeOut(duration: 0.12)
}
