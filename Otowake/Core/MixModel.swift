import Foundation

/// What the rest of the app knows about an output. Plain data, so the logic can be tested without hardware.
nonisolated struct OutputDevice: Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case builtIn, usb, display, bluetooth, other }
    let id: String
    var name: String
    var kind: Kind
    /// 0...1 as macOS shows it. nil when the device has no volume of its own.
    var volume: Double?
    /// The same setting as attenuation. nil when it cannot be read.
    var decibels: Double?
    var muted = false
    var rate = 48000.0
}

/// How one output plays.
nonisolated struct Level: Equatable, Sendable { var gain: Float = 0; var delay: Float = 0 }

/// SPEC 4.3. The overall volume M belongs to the macOS output; every device plays at M × its share.
nonisolated enum MixModel {
    static let defaultShare = 0.3
    /// Below this an added device is hard to hear whatever its share is.
    static let quietVolume = 0.25

    /// Attenuation of M as a factor. nil when M exists but cannot be read.
    static func master(of main: OutputDevice, software: Double) -> Double? {
        if main.muted { return 0 }
        guard let volume = main.volume else { return pow(clamp(software), 2) }
        if volume <= 0 { return 0 }
        return main.decibels.map { pow(10, min($0, 0) / 20) }
    }

    /// Software gain for one device. The main device already applies M in hardware.
    static func gain(for device: OutputDevice, main: OutputDevice, share: Double, muted: Bool, software: Double) -> Float {
        if muted { return 0 }
        if device.id == main.id, main.volume != nil { return Float(clamp(share)) }
        // An unreadable M must never turn into full volume.
        guard let m = master(of: main, software: software) else { return 0 }
        return Float(clamp(share) * m)
    }

    /// SPEC 4.4. `offsets` say how late each device is heard, in ms (negative: early).
    /// Sound can only be held back, so everything waits for the latest device.
    static func delays(_ offsets: [String: Double]) -> [String: Double] {
        let latest = offsets.values.filter(\.isFinite).max() ?? 0
        return offsets.mapValues { $0.isFinite ? min(max(latest - $0, 0), 1000) : 0 }
    }
    static let offsetRange = -500.0...500.0

    static func isTooQuiet(_ device: OutputDevice) -> Bool { device.muted || (device.volume ?? 1) < quietVolume }
    static func clamp(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
}
