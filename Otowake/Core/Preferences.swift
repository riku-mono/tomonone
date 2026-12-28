import Foundation

nonisolated struct Preferences: Codable, Equatable, Sendable {
    struct Known: Codable, Equatable, Sendable { var name: String; var kind: OutputDevice.Kind }
    /// Devices added on top of the macOS output, last time it was on.
    var combination: [String] = []
    var shares: [String: Double] = [:]
    /// Lets a disconnected device keep its name in the list.
    var known: [String: Known] = [:]
    /// Used only while the macOS output has no volume of its own.
    var softwareMaster = 0.3
}

protocol PreferencesStore: AnyObject {
    func load() -> Preferences
    func save(_ preferences: Preferences)
}

final class FileStore: PreferencesStore {
    private let url: URL
    init(url: URL) { self.url = url }
    static var standard: FileStore {
        FileStore(url: .applicationSupportDirectory.appending(path: "Otowake/settings.json"))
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
