import SwiftUI

extension EnvironmentValues {
    /// Offscreen drawing gets the colours of text on glass wrong, so snapshots use a plain surface.
    @Entry var plainSurface = false
}
private struct PanelSurface: ViewModifier {
    @Environment(\.plainSurface) private var plain
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.panelRadius, style: .continuous)
        if plain { content.background(Color(nsColor: .windowBackgroundColor), in: shape) } else { content.glassEffect(.regular, in: shape) }
    }
}

/// The panel with the sync popover beside it.
struct PanelCanvas: View {
    let state: PanelState
    var body: some View {
        HStack(alignment: .top, spacing: Tokens.popoverGap) {
            ZStack(alignment: .top) {
                Color.clear.frame(width: Tokens.popoverWidth, height: 1)
                if let row = state.popoverRow {
                    SyncPopover(state: state, row: row).padding(.top, max((state.rowY[row.id] ?? 0) - Tokens.popoverLift, 0)).transition(.opacity)
                }
            }
            PanelView(state: state)
        }
    }
}

struct SyncPopover: View {
    let state: PanelState, row: SessionController.Row
    private var session: SessionController { state.session }
    var body: some View {
        VStack(spacing: Tokens.group) {
            HStack {
                Text(verbatim: row.name).font(Tokens.name).lineLimit(1)
                Spacer()
                Text("Sync").font(Tokens.detail).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                HStack(spacing: Tokens.unit * 2) {
                    Text("Early"); OffsetBar(value: row.offset) { session.setOffset($0, of: row.id) }; Text("Late")
                }.foregroundStyle(.secondary)
                if row.offset == 0 { Text("Not adjusted") } else { Text("\(Int(abs(row.offset))) ms") }
            }
            .font(Tokens.detail).opacity(session.preferences.videoFirst ? 0.4 : 1).allowsHitTesting(!session.preferences.videoFirst)
            WideButton(title: session.isClicking ? "Stop" : "Match with Clicks", symbol: session.isClicking ? "stop.fill" : "play.fill") { session.setClicking(!session.isClicking) }
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Video First").font(Tokens.name)
                    Text("Never delays the sound").font(Tokens.detail).foregroundStyle(.secondary)
                }
                Spacer()
                PowerSwitch(isOn: session.preferences.videoFirst, label: "Video First") { animate(Tokens.color) { session.setVideoFirst(!session.preferences.videoFirst) } }
            }
        }
        .padding(Tokens.padding + Tokens.unit).frame(width: Tokens.popoverWidth)
        .modifier(PanelSurface())
    }
}

private struct PresetTitle: View {
    @Bindable var state: PanelState
    @State private var draft = ""
    @FocusState private var focused: Bool
    private var session: SessionController { state.session }
    private func finish() {
        guard let id = state.renaming else { return }
        session.renamePreset(id, to: draft)
        state.renaming = nil
    }
    var body: some View {
        if state.renaming != nil {
            TextField("Name", text: $draft).textFieldStyle(.plain).font(Tokens.name).focused($focused)
                .onAppear { draft = session.preset?.name ?? ""; focused = true }
                .onSubmit(finish).onChange(of: focused) { if !focused { finish() } }
        } else {
            Menu {
                Picker("Preset", selection: Binding(get: { session.preset?.id }, set: { id in animate { session.choosePreset(id) } })) {
                    ForEach(Array(session.preferences.presets.enumerated()), id: \.element.id) { i, preset in
                        if i < 9 { Text(verbatim: preset.name).tag(UUID?.some(preset.id)).keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
                        else { Text(verbatim: preset.name).tag(UUID?.some(preset.id)) }
                    }
                    if !session.preferences.presets.isEmpty { Text("No Preset").tag(UUID?.none) }
                }.pickerStyle(.inline).labelsHidden()
                Divider()
                Button("Save as New Preset") { state.newPreset() }.disabled(session.main == nil)
                if let preset = session.preset {
                    Button("Rename") { state.renaming = preset.id }
                    Button("Delete", role: .destructive) { session.deletePreset(preset.id) }
                }
            } label: {
                HStack(spacing: Tokens.unit) {
                    Group { if let preset = session.preset { Text(verbatim: preset.name) } else { Text("Play Together") } }.font(Tokens.name).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }.contentShape(.rect)
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }
}

struct PanelView: View {
    let state: PanelState
    private var session: SessionController { state.session }

    private var rows: some View {
        VStack(spacing: Tokens.unit) { ForEach(session.rows) { DeviceRow(state: state, row: $0) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.group) {
            HStack {
                PresetTitle(state: state)
                Spacer()
                PowerSwitch(isOn: session.isOn) { animate { session.setOn(!session.isOn) } }
            }.frame(height: Tokens.switchSize.height).padding(.horizontal, Tokens.inset).padding(.top, Tokens.unit)

            switch session.notice {
            case .permission:
                message("To play on other devices, allow “System Audio Recording”", detail: "Audio is never saved or sent.")
                WideButton(title: "Open System Settings") { SystemSettings.openAudioCapture() }
            case .unsupportedOutput(let name):
                message("Can't play together from “\(name)”", detail: "Choose one of your devices as the Mac's output.")
                WideButton(title: "Open Sound Settings") { SystemSettings.openSound() }
            case .none, .onlyOne:
                MasterBar(session: session)
                if session.rows.count > Tokens.maxVisibleRows {
                    ScrollView { rows }.frame(height: CGFloat(Tokens.maxVisibleRows) * (Tokens.playingRow + Tokens.unit))
                } else { rows }
                if session.notice == .onlyOne {
                    Text("Connect another device to play on both").font(Tokens.detail).foregroundStyle(.secondary).padding(.horizontal, Tokens.inset)
                }
            }

            Menu { Button("Settings…") { state.openSettings() }.keyboardShortcut(","); Divider(); Button("Quit Tomonone") { NSApp.terminate(nil) } } label: {
                Image(systemName: "gearshape").font(.system(size: Tokens.symbol)).foregroundStyle(.secondary).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            .padding(.horizontal, Tokens.inset).padding(.bottom, Tokens.unit / 2)
        }
        .padding(Tokens.padding).frame(width: Tokens.panelWidth)
        .coordinateSpace(.named("panel"))
        .modifier(PanelSurface())
    }
    private func message(_ title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Tokens.unit * 2) {
            Text(title).font(Tokens.name)
            Text(detail).font(Tokens.detail).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, Tokens.inset)
    }
}
