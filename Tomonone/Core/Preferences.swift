import Foundation

nonisolated struct Preset: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    /// Everything that plays, the macOS output included, so it still makes sense when another one is chosen.
    var devices: [String]
    var shares: [String: Double] = [:]
    var offsets: [String: Double] = [:]
}

nonisolated struct HotKey: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon flags
    var label: String
}

nonisolated struct Preferences: Codable, Equatable, Sendable {
    struct Known: Codable, Equatable, Sendable { var name: String; var kind: OutputDevice.Kind }
    /// Devices added on top of the macOS output, last time it was on.
    var combination: [String] = []
    var shares: [String: Double] = [:]
    /// How late each device is heard, in ms.
    var offsets: [String: Double] = [:]
    /// Lets a disconnected device keep its name in the list.
    var known: [String: Known] = [:]
    /// Used only while the macOS output has no volume of its own.
    var softwareMaster = 0.3
    var presets: [Preset] = []
    var presetID: UUID?
    /// Video first: hold nothing back, so lips and voices stay together.
    var videoFirst = false
    /// Bluetooth devices that already got the "out of sync?" hint.
    var hinted: Set<String> = []
    /// Devices that already played the confirmation sound.
    var introduced: Set<String> = []
    var hotKey: HotKey?
    var welcomed = false
}

nonisolated extension Preferences {
    /// Every key is optional, so a file from an older version keeps what it has.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v } }
        read(.combination, &combination); read(.shares, &shares); read(.offsets, &offsets); read(.known, &known)
        read(.softwareMaster, &softwareMaster); read(.presets, &presets); read(.videoFirst, &videoFirst)
        read(.hinted, &hinted); read(.introduced, &introduced); read(.welcomed, &welcomed)
        presetID = try? c.decodeIfPresent(UUID.self, forKey: .presetID)
        hotKey = try? c.decodeIfPresent(HotKey.self, forKey: .hotKey)
    }
}

protocol PreferencesStore: AnyObject {
    func load() -> Preferences
    func save(_ preferences: Preferences)
}

final class FileStore: PreferencesStore {
    private let url: URL
    init(url: URL) { self.url = url }
    static var standard: FileStore {
        FileStore(url: .applicationSupportDirectory.appending(path: "Tomonone/settings.json"))
    }
    func load() -> Preferences {
        guard let data = try? Data(contentsOf: url) else { return Preferences() }
        return (try? JSONDecoder().decode(Preferences.self, from: data)) ?? Preferences()
    }
    func save(_ preferences: Preferences) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(preferences).write(to: url, options: .atomic)
    }
}

final class MemoryStore: PreferencesStore {
    var value: Preferences
    init(_ value: Preferences = Preferences()) { self.value = value }
    func load() -> Preferences { value }
    func save(_ preferences: Preferences) { value = preferences }
}
