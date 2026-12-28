import SwiftUI

extension OutputDevice.Kind {
    var label: LocalizedStringKey {
        switch self {
        case .builtIn: "Built-in"
        case .usb: "USB"
        case .display: "Display"
        case .bluetooth: "Bluetooth"
        case .other: "Other"
        }
    }
    func symbol(for name: String) -> String {
        let name = name.lowercased()
        if name.contains("earpods") || name.contains("airpods") { return "earbuds" }
        if name.contains("head") || name.contains("ヘッド") { return "headphones" }
        return switch self {
        case .builtIn: "laptopcomputer"
        case .display: "display"
        case .usb, .bluetooth, .other: "hifispeaker.fill"
        }
    }
}

struct DeviceRow: View {
    let state: PanelState, row: SessionController.Row
    private var session: SessionController { state.session }
    private var playing: Bool { row.state == .playing }
    private var active: Bool { playing || row.state == .starting }
    private var silent: Bool { session.isMasterMuted || row.isMuted }
    private var isSelected: Bool { state.selected == row.id }
    private var touched: Bool { state.hovered == row.id || state.dragging == row.id || isSelected }
    private var shape: RoundedRectangle { .init(cornerRadius: Tokens.innerRadius, style: .continuous) }
    private func toggle() { animate { session.toggle(row.id) } }

    private var icon: some View {
        Button(action: toggle) {
            Circle().fill(active ? Color.accentColor.opacity(playing ? 1 : Tokens.starting) : Tokens.track)
                .overlay {
                    Image(systemName: row.isMuted ? "speaker.slash.fill" : row.kind.symbol(for: row.name))
                        .font(.system(size: Tokens.symbol, weight: .medium)).foregroundStyle(active ? .white : .secondary)
                }
                .frame(width: Tokens.circle, height: Tokens.circle)
        }
        .buttonStyle(.plain)
        .help(row.isMain ? Text("This is your Mac's output, so it always plays") : active ? Text("Remove") : Text("Add"))
    }
    private var line: some View {
        HStack(spacing: Tokens.unit * 2) {
            icon
            VStack(alignment: .leading, spacing: Tokens.unit) {
                HStack(spacing: Tokens.unit * 2) {
                    Text(verbatim: row.name).font(Tokens.name).lineLimit(1).truncationMode(.tail).help(Text(verbatim: row.name))
                    Spacer(minLength: Tokens.unit)
                    Group {
                        if playing {
                            if state.hovered == row.id || state.popover == row.id {
                                Button { animate(Tokens.hoverFade) { state.togglePopover(row.id) } } label: {
                                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                                        .frame(width: Tokens.moreTarget, height: Tokens.moreTarget).contentShape(.rect)
                                }.buttonStyle(.plain).padding(.vertical, -Tokens.inset).help("Sync")
                            }
                            Text(verbatim: "\(Int((row.share * 100).rounded()))").contentTransition(.numericText()).padding(.trailing, Tokens.unit)
                        }
                        else if row.state == .idle { Text(row.kind.label) }
                    }.font(Tokens.detail).foregroundStyle(.secondary)
                }
                if row.state == .waiting {
                    Text("Waiting to reconnect").font(Tokens.detail).foregroundStyle(.secondary)
                } else if row.state == .failed {
                    HStack { Text("Couldn't play here").foregroundStyle(.secondary); Spacer(); link("Try Again", action: toggle) }.font(Tokens.detail)
                }
            }
        }
        .padding(.horizontal, Tokens.inset)
        .frame(height: playing ? Tokens.playingRow : row.state == .waiting || row.state == .failed ? Tokens.messageRow : Tokens.idleRow)
        .background {
            GeometryReader { g in
                if playing {
                    Rectangle().fill(Tokens.hover)
                    Rectangle().fill(Color.accentColor.opacity(silent ? Tokens.mutedFill : Tokens.fill)).frame(width: g.size.width * row.share)
                    // Only while touched: at rest it would sit on top of the name.
                    Capsule().fill(Color.accentColor.opacity(silent ? Tokens.mutedMaster : 1))
                        .frame(width: Tokens.grip.width, height: Tokens.grip.height)
                        .position(x: max(g.size.width * row.share - Tokens.unit, Tokens.unit), y: g.size.height / 2)
                        .opacity(touched ? 1 : 0)
                } else if touched { Rectangle().fill(Tokens.hover) }
            }.clipShape(shape)
        }
        .overlay { if isSelected { shape.strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5) } }
        .opacity(row.state == .waiting ? Tokens.waiting : 1)
    }
    private func link(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).fontWeight(.medium).foregroundStyle(Color.accentColor).contentShape(.rect) }.buttonStyle(.plain)
    }
    private var spoken: Text {
        switch row.state {
        case .playing: row.isMuted ? Text("Muted") : Text("Playing, volume \(Int((row.share * 100).rounded()))%")
        case .starting, .idle: Text("Not playing")
        case .waiting: Text("Waiting to reconnect")
        case .failed: Text("Couldn't play here")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if playing {
                    line.modifier(VolumeDrag(value: row.share, set: { session.setShare($0, of: row.id) }, active: { state.dragging = $0 ? row.id : nil }))
                        .onTapGesture(count: 2) { animate(Tokens.follow) { session.setShare(1, of: row.id) } }
                } else {
                    line.contentShape(.rect).onTapGesture { if row.state == .idle { toggle() } }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("panel")).minY } action: { state.rowY[row.id] = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: row.name)).accessibilityValue(spoken)
            .accessibilityAdjustableAction { session.setShare(row.share + ($0 == .increment ? 0.05 : -0.05), of: row.id) }
            .accessibilityAction(named: active ? Text("Remove") : Text("Add"), toggle)
            .accessibilityAction(named: Text("Sync")) { if playing { state.togglePopover(row.id) } }
            if row.asksAboutSync {
                HStack { link("Out of sync?") { animate(Tokens.hoverFade) { state.togglePopover(row.id) } }; Spacer() }
                    .font(Tokens.detail).frame(height: Tokens.noteHeight).padding(.leading, Tokens.circle + Tokens.inset + Tokens.unit * 2)
            }
            if row.isTooQuiet {
                HStack { Text("Its own volume is low").foregroundStyle(.secondary); Spacer(); link("Turn Up") { session.raiseVolume(of: row.id) } }
                    .font(Tokens.detail).frame(height: Tokens.noteHeight)
                    .padding(.leading, Tokens.circle + Tokens.inset + Tokens.unit * 2).padding(.trailing, Tokens.inset + Tokens.unit)
            }
        }
        .onHover { inside in animate(Tokens.hoverFade) { if inside { state.hovered = row.id } else if state.hovered == row.id { state.hovered = nil } } }
    }
}
