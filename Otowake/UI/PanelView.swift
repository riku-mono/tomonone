import SwiftUI

struct PanelView: View {
    let state: PanelState
    private var session: SessionController { state.session }

    private var rows: some View {
        VStack(spacing: Tokens.unit) { ForEach(session.rows) { DeviceRow(state: state, row: $0) } }
    }
    private func open(_ address: String) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.group) {
            HStack {
                Text("Play Together").font(Tokens.name)
                Spacer()
                PowerSwitch(isOn: session.isOn) { animate { session.setOn(!session.isOn) } }
            }.frame(height: Tokens.switchSize.height).padding(.horizontal, Tokens.inset).padding(.top, Tokens.unit)

            switch session.notice {
            case .permission:
                message("To play on other devices, allow “System Audio Recording”", detail: "Audio is never saved or sent.")
                WideButton(title: "Open System Settings") { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") }
            case .unsupportedOutput(let name):
                message("Can't play together from “\(name)”", detail: "Choose one of your devices as the Mac's output.")
                WideButton(title: "Open Sound Settings") { open("x-apple.systempreferences:com.apple.Sound-Settings.extension") }
            case .none, .onlyOne:
                MasterBar(session: session)
                if session.rows.count > Tokens.maxVisibleRows {
                    ScrollView { rows }.frame(height: CGFloat(Tokens.maxVisibleRows) * (Tokens.playingRow + Tokens.unit))
                } else { rows }
                if session.notice == .onlyOne {
                    Text("Connect another device to play on both").font(Tokens.detail).foregroundStyle(.secondary).padding(.horizontal, Tokens.inset)
                }
            }

            Menu { Button("Quit Otowake") { NSApp.terminate(nil) } } label: {
                Image(systemName: "gearshape").font(.system(size: Tokens.symbol)).foregroundStyle(.secondary).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            .padding(.horizontal, Tokens.inset).padding(.bottom, Tokens.unit / 2)
        }
        .padding(Tokens.padding).frame(width: Tokens.panelWidth)
        .glassEffect(.regular, in: .rect(cornerRadius: Tokens.panelRadius, style: .continuous))
    }
    private func message(_ title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Tokens.unit * 2) {
            Text(title).font(Tokens.name)
            Text(detail).font(Tokens.detail).foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, Tokens.inset)
    }
}
