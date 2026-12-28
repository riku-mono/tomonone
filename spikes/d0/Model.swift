import AppKit
import SwiftUI

struct Device: Identifiable {
    enum State { case idle, playing, waiting, failed }
    let id = UUID()
    var name: String, symbol: String, link: String
    var state = State.idle, share = 1.0, muted = false, offset = 0.0
}

enum Scenario: String, CaseIterable {
    case normal = "ふつう", single = "1 台だけ", lost = "切断された", failed = "開始に失敗", permission = "許可がない", many = "台数が多い・長い名前"
}

/// Fake data only. Nothing here touches audio.
@Observable final class PanelModel {
    enum Notice { case none, single, permission }
    static let presets = ["デスク", "リビング", "映画"]

    var preset = "デスク"
    var master = 0.6
    var muted = false
    var videoFirst = false
    var clicking = false
    var devices: [Device] = []
    var notice = Notice.none
    var hovered: UUID?
    var dragging: UUID?
    var selected: UUID?
    var popover: UUID?
    var hint: UUID?
    var rowY: [UUID: CGFloat] = [:]
    private(set) var scenario = Scenario.normal
    private var remembered: Set<UUID> = []
    private var reconnect: Task<Void, Never>?

    init(_ scenario: Scenario = .normal, on: Bool = true) { load(scenario); if !on { setOn(false) } }

    var on: Bool { devices.contains { $0.state == .playing } }
    var popoverIndex: Int? { devices.firstIndex { $0.id == popover } }
    func index(_ id: UUID?) -> Int? { devices.firstIndex { $0.id == id } }

    func animate(_ animation: Animation = Tokens.expand, _ change: () -> Void) {
        withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeOut(duration: 0.1) : animation, change)
    }

    func load(_ s: Scenario) {
        reconnect?.cancel()
        scenario = s; popover = nil; hint = nil; selected = nil; clicking = false; muted = false
        notice = s == .single ? .single : s == .permission ? .permission : .none
        var d = [Device(name: "EarPods", symbol: "earbuds", link: "USB", state: .playing),
                 Device(name: "MacBook Airのスピーカー", symbol: "laptopcomputer", link: "内蔵", state: .playing, share: 0.4),
                 Device(name: "リビングのスピーカー", symbol: "hifispeaker.fill", link: "Bluetooth", share: 0.7)]
        switch s {
        case .normal: break
        case .single: d = [d[1]]; d[0].state = .idle
        case .lost: d[1].state = .waiting
        case .failed: d[1].state = .failed
        case .permission: d = []
        case .many:
            d.append(Device(name: "とても長い名前の会議室用ワイヤレススピーカー 2 号機", symbol: "hifispeaker.fill", link: "Bluetooth", state: .playing, share: 0.5))
            for i in 1...4 { d.append(Device(name: "モニター \(i)", symbol: "display", link: "HDMI")) }
        }
        devices = d
        remembered = Set(d.filter { $0.state != .idle }.map(\.id))
        if s == .lost {
            let id = d[1].id
            reconnect = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self, let i = self.index(id), self.devices[i].state == .waiting else { return }
                self.animate { self.devices[i].state = .playing }
            }
        }
    }

    func setOn(_ value: Bool) {
        guard devices.count > 1 else { return }
        if value {
            if remembered.count < 2 { remembered = Set(devices.prefix(2).map(\.id)) }
            for i in devices.indices where remembered.contains(devices[i].id) { devices[i].state = .playing }
        } else {
            remembered = Set(devices.filter { $0.state != .idle }.map(\.id))
            for i in devices.indices { devices[i].state = .idle }
            popover = nil; hint = nil; clicking = false
        }
    }

    /// The first device is the macOS output, so it always takes part.
    func toggle(_ id: UUID) {
        guard let i = index(id), i > 0 else { return }
        if devices[i].state == .idle || devices[i].state == .failed {
            devices[0].state = .playing; devices[i].state = .playing
            hint = devices[i].link == "Bluetooth" ? id : nil
        } else {
            devices[i].state = .idle
            if popover == id { popover = nil; clicking = false }
            if hint == id { hint = nil }
            if !devices.dropFirst().contains(where: { $0.state != .idle }) { devices[0].state = .idle; remembered = [devices[0].id, id]; popover = nil }
        }
    }
    func openPopover(_ id: UUID) { popover = popover == id ? nil : id; hint = nil; clicking = false }
    func setMaster(_ v: Double) { master = min(max(v, 0), 1); if v > 0 { muted = false } }
    func setShare(_ id: UUID, _ v: Double) { if let i = index(id) { devices[i].share = min(max(v, 0), 1) } }

    /// Returns false when the key is not ours.
    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) -> Bool {
        if flags.contains(.command) {
            guard let n = Int(characters), Self.presets.indices.contains(n - 1) else { return false }
            preset = Self.presets[n - 1]; return true
        }
        switch code {
        case 125, 126:
            guard !devices.isEmpty else { return true }
            let now = index(selected)
            let next = code == 125 ? (now.map { $0 + 1 } ?? 0) : (now.map { $0 - 1 } ?? devices.count - 1)
            animate(Tokens.hoverFade) { selected = devices[min(max(next, 0), devices.count - 1)].id }
        case 123, 124:
            let step = (flags.contains(.shift) ? 0.01 : 0.05) * (code == 124 ? 1 : -1)
            animate(Tokens.follow) {
                if let i = index(selected) { if devices[i].state == .playing { setShare(devices[i].id, devices[i].share + step) } } else { setMaster(master + step) }
            }
        case 49: if let selected { animate { toggle(selected) } } else { animate { setOn(!on) } }
        case 46: animate(Tokens.color) { if let i = index(selected) { devices[i].muted.toggle() } else { muted.toggle() } }
        case 2: if let i = index(selected), devices[i].state == .playing { animate(Tokens.hoverFade) { openPopover(devices[i].id) } }
        default: return false
        }
        return true
    }
}
