import AppKit

@main enum OtowakeApp {
    // NSApplication.delegate is weak.
    private static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // Unit tests are hosted by the app and must not touch real devices or settings.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { app.delegate = delegate }
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let catalog = DeviceCatalog()
    private lazy var backend = LiveBackend(catalog: catalog)
    private var session: SessionController!
    private var controller: PanelController!

    func applicationDidFinishLaunching(_: Notification) {
        var store: PreferencesStore = FileStore.standard
        #if DEBUG
        let checking = CommandLine.arguments.contains("--check")
        if checking { store = MemoryStore() }
        #endif
        session = SessionController(backend: backend, store: store)
        catalog.onChange = { [weak self] in self?.session.update($0) }
        catalog.onServiceRestart = { [weak self] in self?.session.rebuild() }
        catalog.start()
        controller = PanelController(state: PanelState(session: session))
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.session.rebuild() }
        }
        #if DEBUG
        if checking { Task { await DeviceCheck(session: session, engine: backend.engine, controller: controller).run() } }
        #endif
    }
    func applicationWillTerminate(_: Notification) { backend.engine.stopNow() }
}
