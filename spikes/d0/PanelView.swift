import SwiftUI

extension EnvironmentValues { @Entry var snapshot = false }

struct Switch: View {
    let on: Bool, label: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.18))
                .overlay(alignment: on ? .trailing : .leading) { Capsule().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).frame(width: 21).padding(2) }
                .frame(width: Tokens.switchSize.width, height: Tokens.switchSize.height)
                .padding(.vertical, 2).contentShape(.rect)
        }.buttonStyle(.plain).padding(.vertical, -2)
        .accessibilityLabel(label).accessibilityValue(on ? "オン" : "オフ")
    }
}

/// Relative dragging from anywhere: a plain click never moves the value.
struct VolumeDrag: ViewModifier {
    let value: Double, set: (Double) -> Void, active: (Bool) -> Void
    @State private var start: Double?
    @State private var stretch: CGFloat = 0
    @State private var width: CGFloat = 1
    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
            .scaleEffect(x: 1 + abs(stretch) / width, anchor: stretch >= 0 ? .leading : .trailing)
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { g in
                    if start == nil { start = value; active(true) }
                    let raw = (start ?? value) + g.translation.width / width
                    set(min(max(raw, 0), 1))
                    let over = (raw - min(max(raw, 0), 1)) * width
                    stretch = over == 0 ? 0 : (over > 0 ? 1 : -1) * 4 * (1 - exp(-abs(over) / 60))
                }
                .onEnded { _ in start = nil; active(false); withAnimation(.spring(duration: 0.28, bounce: 0.2)) { stretch = 0 } })
    }
}

struct ThinBar: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            let x = (g.size.width - Tokens.knob) * value
            ZStack(alignment: .leading) {
                Capsule().fill(Tokens.track).frame(height: Tokens.thinBar)
                Capsule().fill(Color.accentColor).frame(width: x + Tokens.knob / 2, height: Tokens.thinBar)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5).frame(width: Tokens.knob).offset(x: x)
            }.frame(maxHeight: .infinity)
        }.frame(height: Tokens.knob)
    }
}

struct MasterBar: View {
    let model: PanelModel
    // Drawn twice and split at the fill edge, so text stays readable on both sides.
    private func label(_ color: Color) -> some View {
        HStack {
            Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 13, weight: .medium)).frame(width: 20, alignment: .leading)
            Spacer()
            Text(model.muted ? "消音中" : "\(Int((model.master * 100).rounded()))").font(Tokens.detail.weight(.medium))
        }.foregroundStyle(color).padding(.horizontal, Tokens.innerRadius)
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Tokens.track)
                label(.secondary)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.accentColor.opacity(model.muted ? 0.35 : 1))
                    label(.white).frame(width: g.size.width)
                }.frame(width: g.size.width * model.master, alignment: .leading).clipped()
            }
        }
        .frame(height: Tokens.masterHeight)
        .clipShape(.rect(cornerRadius: Tokens.innerRadius, style: .continuous))
        .modifier(VolumeDrag(value: model.master, set: { model.setMaster($0) }, active: { _ in }))
        .overlay(alignment: .leading) {
            Button { model.animate(Tokens.color) { model.muted.toggle() } } label: { Color.clear.frame(width: 40, height: Tokens.masterHeight).contentShape(.rect) }
                .buttonStyle(.plain).help(model.muted ? "消音を解除" : "消音").accessibilityLabel("消音")
        }
        .accessibilityElement(children: .contain).accessibilityLabel("全体の音量")
    }
}

struct DeviceRow: View {
    let model: PanelModel, device: Device, isOutput: Bool
    private var playing: Bool { device.state == .playing }
    private var silent: Bool { model.muted || device.muted }
    private var hovered: Bool { model.hovered == device.id }
    private var touched: Bool { hovered || model.dragging == device.id || model.selected == device.id }

    private var icon: some View {
        Button { model.animate { model.toggle(device.id) } } label: {
            Circle().fill(playing ? Color.accentColor : Color.primary.opacity(0.10))
                .overlay { Image(systemName: device.muted ? "speaker.slash.fill" : device.symbol).font(.system(size: Tokens.symbol, weight: .medium)).foregroundStyle(playing ? .white : .secondary) }
                .frame(width: Tokens.circle, height: Tokens.circle)
        }.buttonStyle(.plain)
        .help(isOutput ? "macOS の出力に選ばれているため、外せません" : playing ? "外す" : "加える")
    }
    @ViewBuilder private var trailing: some View {
        if playing {
            if hovered || model.popover == device.id {
                Button { model.animate(Tokens.hoverFade) { model.openPopover(device.id) } } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 24, height: 24).contentShape(.rect)
                }.buttonStyle(.plain).padding(.vertical, -6).help("音のずれ").accessibilityLabel("音のずれ")
            }
            Text("\(Int((device.share * 100).rounded()))").contentTransition(.numericText())
        } else if device.state == .idle { Text(device.link) }
    }
    private var row: some View {
        HStack(spacing: Tokens.unit * 2) {
            icon
            VStack(alignment: .leading, spacing: Tokens.unit) {
                HStack(spacing: Tokens.unit * 2) {
                    Text(device.name).font(Tokens.name).lineLimit(1).truncationMode(.tail).help(device.name)
                    Spacer(minLength: Tokens.unit)
                    trailing.font(Tokens.detail).foregroundStyle(.secondary).padding(.trailing, playing ? Tokens.unit : 0)
                }
                switch device.state {
                case .waiting: Text("再接続を待っています").font(Tokens.detail).foregroundStyle(.secondary)
                case .failed:
                    HStack {
                        Text("音を出せませんでした").foregroundStyle(.secondary); Spacer()
                        Button { model.animate { model.toggle(device.id) } } label: { Text("もう一度").fontWeight(.medium).foregroundStyle(Color.accentColor).contentShape(.rect) }.buttonStyle(.plain)
                    }.font(Tokens.detail)
                default: EmptyView()
                }
            }
        }
        .padding(.horizontal, Tokens.unit * 1.5)
        .frame(height: device.state == .idle ? Tokens.idleRow : playing ? Tokens.playingRow : Tokens.messageRow)
        .background {
            GeometryReader { g in
                if playing {
                    Rectangle().fill(Tokens.hover)
                    Rectangle().fill(Color.accentColor.opacity(silent ? 0.10 : 0.24)).frame(width: g.size.width * device.share)
                    // Only while touched: at rest it would sit on top of the name.
                    Capsule().fill(Color.accentColor.opacity(silent ? 0.35 : 1))
                        .frame(width: Tokens.grip.width, height: Tokens.grip.height)
                        .position(x: max(g.size.width * device.share - Tokens.unit, Tokens.unit), y: g.size.height / 2)
                        .opacity(touched ? 1 : 0)
                } else if touched { Rectangle().fill(Tokens.hover) }
            }.clipShape(.rect(cornerRadius: Tokens.innerRadius, style: .continuous))
        }
        .overlay {
            if model.selected == device.id { RoundedRectangle(cornerRadius: Tokens.innerRadius, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5) }
        }
        .opacity(device.state == .waiting ? 0.55 : 1)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if playing {
                    row.modifier(VolumeDrag(value: device.share, set: { model.setShare(device.id, $0) }, active: { model.dragging = $0 ? device.id : nil }))
                        .onTapGesture(count: 2) { model.animate(Tokens.follow) { model.setShare(device.id, 1) } }
                } else {
                    row.contentShape(.rect).onTapGesture { if device.state == .idle { model.animate { model.toggle(device.id) } } }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("panel")).minY } action: { model.rowY[device.id] = $0 }
            if model.hint == device.id {
                Button { model.animate(Tokens.hoverFade) { model.openPopover(device.id) } } label: {
                    Text("音がずれていますか？").font(Tokens.detail).foregroundStyle(Color.accentColor).frame(height: 24).contentShape(.rect)
                }.buttonStyle(.plain).padding(.leading, Tokens.circle + Tokens.unit * 3.5)
            }
        }
        .onHover { inside in model.animate(Tokens.hoverFade) { if inside { model.hovered = device.id } else if hovered { model.hovered = nil } } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(device.name)、\(playing ? "再生中、音量 \(Int(device.share * 100))%" : "待機中")")
        .accessibilityAdjustableAction { model.setShare(device.id, device.share + ($0 == .increment ? 0.05 : -0.05)) }
    }
}

struct ActionLabel: View {
    let text: String; var symbol: String?
    init(_ text: String, symbol: String? = nil) { self.text = text; self.symbol = symbol }
    var body: some View {
        HStack(spacing: Tokens.unit * 1.5) { if let symbol { Image(systemName: symbol).font(.system(size: 9)) }; Text(text).font(.system(size: 12, weight: .medium)) }
            .frame(maxWidth: .infinity).frame(height: 28).background(Tokens.track, in: .rect(cornerRadius: Tokens.innerRadius, style: .continuous)).contentShape(.rect)
    }
}

struct PanelView<Settings: View>: View {
    @Environment(\.snapshot) private var snapshot
    @Bindable var model: PanelModel
    @ViewBuilder let settings: Settings

    private var presetLabel: some View {
        HStack(spacing: Tokens.unit) {
            Text(model.preset).font(Tokens.name)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        }.contentShape(.rect)
    }
    private var gear: some View { Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(.secondary).contentShape(.rect) }
    // ImageRenderer cannot draw AppKit-backed menus.
    @ViewBuilder private func menu(_ label: some View, @ViewBuilder _ items: () -> some View) -> some View {
        if snapshot { label } else { Menu(content: items) { label }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize() }
    }
    private var rows: some View {
        VStack(spacing: Tokens.unit) { ForEach(model.devices) { DeviceRow(model: model, device: $0, isOutput: $0.id == model.devices.first?.id) } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.group) {
            HStack(spacing: Tokens.unit) {
                menu(presetLabel) { Picker("プリセット", selection: $model.preset) { ForEach(PanelModel.presets, id: \.self) { Text($0) } }.pickerStyle(.inline).labelsHidden() }
                Spacer()
                Switch(on: model.on, label: "同時再生") { model.animate { model.setOn(!model.on) } }
            }.frame(height: Tokens.switchSize.height).padding(.horizontal, Tokens.unit * 1.5).padding(.top, Tokens.unit)
            if model.notice == .permission {
                VStack(alignment: .leading, spacing: Tokens.group) {
                    Text("音を届けるには「システム音声の録音」の許可が必要です").font(Tokens.name)
                    Text("音は保存も送信もしません。").font(Tokens.detail).foregroundStyle(.secondary)
                    Button { model.animate { model.load(.normal) } } label: { ActionLabel("システム設定を開く") }.buttonStyle(.plain)
                }.fixedSize(horizontal: false, vertical: true).padding(Tokens.unit * 1.5)
            } else {
                MasterBar(model: model)
                if model.devices.count > Tokens.maxVisibleRows {
                    ScrollView { rows }.scrollIndicators(.automatic).frame(height: CGFloat(Tokens.maxVisibleRows) * (Tokens.playingRow + Tokens.unit))
                } else { rows }
                if model.notice == .single {
                    Text("もう 1 台つなぐと、同時に鳴らせます").font(Tokens.detail).foregroundStyle(.secondary).padding(.horizontal, Tokens.unit * 1.5)
                }
            }
            menu(gear) { settings }.padding(.horizontal, Tokens.unit * 1.5).padding(.bottom, Tokens.unit / 2)
        }
        .padding(Tokens.padding).frame(width: Tokens.panelWidth)
        .coordinateSpace(.named("panel"))
    }
}

struct DelayPopover: View {
    @Bindable var model: PanelModel
    let index: Int
    private var device: Device { model.devices[index] }
    private var caption: String {
        let ms = Int(device.offset.rounded())
        return ms == 0 ? "ずれなし" : "\(abs(ms)) ms"
    }
    var body: some View {
        VStack(spacing: Tokens.group) {
            HStack { Text(device.name).font(Tokens.name).lineLimit(1); Spacer(); Text("音のずれ").font(Tokens.detail).foregroundStyle(.secondary) }
            VStack(spacing: Tokens.unit) {
                HStack(spacing: Tokens.unit * 2) {
                    Text("早い")
                    ThinBar(value: (device.offset + 500) / 1000)
                        .padding(.vertical, 6)
                        .modifier(VolumeDrag(value: (device.offset + 500) / 1000, set: { model.devices[index].offset = ($0 * 1000 - 500).rounded() }, active: { _ in }))
                        .onTapGesture(count: 2) { model.animate(Tokens.follow) { model.devices[index].offset = 0 } }
                        .padding(.vertical, -6)
                    Text("遅い")
                }.font(Tokens.detail).foregroundStyle(.secondary)
                Text(caption).font(Tokens.detail)
            }.opacity(model.videoFirst ? 0.4 : 1).allowsHitTesting(!model.videoFirst)
            Button { model.clicking.toggle() } label: { ActionLabel(model.clicking ? "止める" : "クリック音で合わせる", symbol: model.clicking ? "stop.fill" : "play.fill") }.buttonStyle(.plain)
            HStack {
                Text("映像優先").font(Tokens.name).help("動画の口の動きに合わせるため、音を遅らせません"); Spacer()
                Switch(on: model.videoFirst, label: "映像優先") { model.animate(Tokens.color) { model.videoFirst.toggle() } }
            }
        }.padding(Tokens.padding + Tokens.unit).frame(width: Tokens.popoverWidth)
    }
}
