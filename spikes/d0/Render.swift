import AppKit
import SwiftUI

// ImageRenderer cannot draw glassEffect, so the pictures use a plain translucent stand-in.
struct GlassStandIn: ViewModifier {
    @Environment(\.colorScheme) var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.panelRadius, style: .continuous)
        content.background { shape.fill(scheme == .dark ? Color(white: 0.13).opacity(0.80) : Color.white.opacity(0.78)).shadow(color: .black.opacity(0.28), radius: 22, y: 10) }
            .overlay { shape.strokeBorder(.white.opacity(scheme == .dark ? 0.16 : 0.6), lineWidth: 0.5) }
    }
}
extension View { func glass() -> some View { modifier(GlassStandIn()) } }

struct Wallpaper: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        LinearGradient(colors: scheme == .dark ? [Color(red: 0.10, green: 0.13, blue: 0.24), Color(red: 0.27, green: 0.18, blue: 0.33)]
                       : [Color(red: 0.62, green: 0.76, blue: 0.90), Color(red: 0.93, green: 0.80, blue: 0.76)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
struct Captioned<V: View>: View {
    let title: String; @ViewBuilder let content: V
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.system(size: 13, weight: .semibold)).opacity(0.75).padding(.leading, 6); content } }
}

func model(_ s: Scenario = .normal, on: Bool = true, _ change: (PanelModel) -> Void = { _ in }) -> PanelModel {
    let m = PanelModel(s, on: on); change(m); return m
}
func panel(_ m: PanelModel) -> some View { PanelView(model: m) { EmptyView() }.glass() }

struct Hero: View {
    let m = model { m in m.toggle(m.devices[2].id); m.hint = nil; m.hovered = m.devices[2].id; m.devices[2].offset = 180 }
    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 16) {
                Spacer()
                Image(systemName: "hifispeaker.2.fill").padding(.horizontal, 8).padding(.vertical, 3).background(.primary.opacity(0.14), in: .capsule)
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("12月28日(月) 14:05").monospacedDigit()
            }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 32).background(.white.opacity(0.22))
            HStack(alignment: .bottom, spacing: 10) {
                DelayPopover(model: m, index: 2).glass().padding(.bottom, 14)
                panel(m)
            }.padding(.trailing, 110)
            Spacer(minLength: 36)
        }.frame(width: 760, height: 390).background(Wallpaper())
    }
}
struct Appearance: View {
    var body: some View {
        panel(model()).padding(40).background(Wallpaper())
    }
}
struct States: View {
    func cell(_ title: String, _ m: PanelModel) -> some View { Captioned(title: title) { panel(m) } }
    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 32, verticalSpacing: 32) {
            GridRow { cell("オフ", model(on: false)); cell("消音中", model { $0.muted = true }); cell("1 台だけ", model(.single)) }
            GridRow { cell("切断された", model(.lost)); cell("開始に失敗", model(.failed)); cell("許可がない", model(.permission)) }
        }.padding(40).background(Wallpaper())
    }
}

@main enum Render {
    @MainActor static func save(_ view: some View, _ name: String, dark: Bool = false) throws {
        let r = ImageRenderer(content: view.environment(\.colorScheme, dark ? .dark : .light).environment(\.snapshot, true).environment(\.locale, Locale(identifier: "ja")))
        r.scale = 2
        var image: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = r.cgImage }
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
    }
    @MainActor static func main() throws {
        try save(Hero(), "1-panel")
        try save(HStack(spacing: 0) { Appearance().environment(\.colorScheme, .light); Appearance().environment(\.colorScheme, .dark) }, "2-light-dark")
        try save(States(), "3-states")
    }
}
