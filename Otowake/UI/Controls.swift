import SwiftUI

struct PowerSwitch: View {
    let isOn: Bool
    var label: LocalizedStringKey = "Play Together"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Capsule().fill(isOn ? Color.accentColor : Tokens.off)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .frame(width: Tokens.switchKnob.width, height: Tokens.switchKnob.height).padding(2)
                }
                .frame(width: Tokens.switchSize.width, height: Tokens.switchSize.height)
                .padding(.vertical, 2).contentShape(.rect)
        }
        .buttonStyle(.plain).padding(.vertical, -2)
        .accessibilityLabel(label).accessibilityValue(isOn ? Text("On") : Text("Off"))
    }
}

/// Relative dragging from anywhere: a plain click never moves the value, so it can never jump to a loud one.
struct VolumeDrag: ViewModifier {
    let value: Double, set: (Double) -> Void
    var active: (Bool) -> Void = { _ in }
    @State private var start: Double?
    @State private var stretch: CGFloat = 0
    @State private var width: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            .scaleEffect(x: 1 + abs(stretch) / width, anchor: stretch >= 0 ? .leading : .trailing)
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { drag in
                    if start == nil { start = value; active(true) }
                    let raw = (start ?? value) + drag.translation.width / width
                    let inside = min(max(raw, 0), 1)
                    set(inside)
                    let over = (raw - inside) * width
                    stretch = over == 0 ? 0 : (over > 0 ? 1 : -1) * 4 * (1 - exp(-abs(over) / 60))
                }
                .onEnded { _ in start = nil; active(false); animate(Tokens.release) { stretch = 0 } })
    }
}

struct MasterBar: View {
    let session: SessionController
    private var volume: Double { session.masterVolume }
    private var muted: Bool { session.isMasterMuted }

    // Drawn twice and split at the fill edge, so text stays readable on both sides.
    private func label(_ color: Color) -> some View {
        HStack {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: Tokens.symbol, weight: .medium)).frame(width: 20, alignment: .leading)
            Spacer()
            Group { if muted { Text("Muted") } else { Text(verbatim: "\(Int((volume * 100).rounded()))") } }.font(Tokens.detail.weight(.medium))
        }.foregroundStyle(color).padding(.horizontal, Tokens.innerRadius)
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Tokens.track)
                label(.secondary)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.accentColor.opacity(muted ? Tokens.mutedMaster : 1))
                    label(.white).frame(width: g.size.width)
                }.frame(width: g.size.width * volume, alignment: .leading).clipped()
            }
        }
        .frame(height: Tokens.masterHeight)
        .clipShape(.rect(cornerRadius: Tokens.innerRadius, style: .continuous))
        .modifier(VolumeDrag(value: volume, set: session.setMaster))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Overall volume")
        .accessibilityValue(muted ? Text("Muted") : Text(volume, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { session.setMaster(volume + ($0 == .increment ? 0.05 : -0.05)) }
        .overlay(alignment: .leading) {
            Button { animate(Tokens.color) { session.toggleMasterMute() } } label: {
                Color.clear.frame(width: Tokens.muteTarget, height: Tokens.masterHeight).contentShape(.rect)
            }
            .buttonStyle(.plain).help(muted ? Text("Unmute") : Text("Mute")).accessibilityLabel(muted ? Text("Unmute") : Text("Mute"))
        }
    }
}

/// Early on the left, late on the right, in sync in the middle.
struct OffsetBar: View {
    let value: Double, set: (Double) -> Void
    private var range: ClosedRange<Double> { MixModel.offsetRange }
    private var position: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    var body: some View {
        GeometryReader { g in
            let x = (g.size.width - Tokens.knob) * position, middle = (g.size.width - Tokens.knob) / 2
            ZStack(alignment: .leading) {
                Capsule().fill(Tokens.track).frame(height: Tokens.thinBar)
                Capsule().fill(Color.accentColor).frame(width: abs(x - middle), height: Tokens.thinBar).offset(x: min(x, middle) + Tokens.knob / 2)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5).frame(width: Tokens.knob).offset(x: x)
            }.frame(maxHeight: .infinity)
        }
        .frame(height: Tokens.moreTarget)
        .modifier(VolumeDrag(value: position, set: { set(range.lowerBound + $0 * (range.upperBound - range.lowerBound)) }))
        .onTapGesture(count: 2) { animate(Tokens.follow) { set(0) } }
        .accessibilityElement().accessibilityLabel("Sync").accessibilityValue(Text("\(Int(value)) ms"))
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 10 : -10)) }
    }
}

struct WideButton: View {
    let title: LocalizedStringKey
    var symbol: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.inset) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9)) }
                Text(title).font(.system(size: 12, weight: .medium))
            }.frame(maxWidth: .infinity).frame(height: Tokens.buttonHeight)
                .background(Tokens.track, in: .rect(cornerRadius: Tokens.innerRadius, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}
