import AppIntents

/// Lets intents reach the running app.
enum AppServices { static var session: SessionController? }

private enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case couldNotStart, unknownDevice
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .couldNotStart: "Couldn't start. Open Tomonone to see why."
        case .unknownDevice: "That device isn't connected."
        }
    }
}
private func currentSession() throws -> SessionController {
    guard let session = AppServices.session else { throw IntentFailure.couldNotStart }
    return session
}

struct PresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Preset"
    static let defaultQuery = PresetQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name)) }
}
struct PresetQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [PresetEntity] { try await suggestedEntities().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [PresetEntity] {
        await MainActor.run { (AppServices.session?.preferences.presets ?? []).map { PresetEntity(id: $0.id, name: $0.name) } }
    }
}
struct DeviceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
    static let defaultQuery = DeviceQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name)) }
}
struct DeviceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DeviceEntity] { try await suggestedEntities().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [DeviceEntity] {
        await MainActor.run { (AppServices.session?.snapshot.devices ?? []).map { DeviceEntity(id: $0.id, name: $0.name) } }
    }
}

struct TurnOnIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On Play Together"
    static let description = IntentDescription("Plays on the last combination, or on a preset.")
    @Parameter(title: "Preset") var preset: PresetEntity?
    @MainActor func perform() async throws -> some IntentResult {
        let session = try currentSession()
        if let preset { session.choosePreset(preset.id) } else { session.setOn(true) }
        await session.settle()
        guard session.isOn else { throw IntentFailure.couldNotStart }
        return .result()
    }
}
struct TurnOffIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Off Play Together"
    @MainActor func perform() async throws -> some IntentResult {
        let session = try currentSession()
        session.setOn(false)
        await session.settle()
        return .result()
    }
}
struct SetDeviceVolumeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Device Volume"
    static let description = IntentDescription("Sets how loud one device plays, relative to the overall volume.")
    @Parameter(title: "Device") var device: DeviceEntity
    @Parameter(title: "Percent", inclusiveRange: (0, 100)) var percent: Int
    @MainActor func perform() async throws -> some IntentResult {
        let session = try currentSession()
        guard session.snapshot.devices.contains(where: { $0.id == device.id }) else { throw IntentFailure.unknownDevice }
        session.setShare(Double(percent) / 100, of: device.id)
        return .result()
    }
}
