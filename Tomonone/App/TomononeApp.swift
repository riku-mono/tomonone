import AppKit
import SwiftUI

@main enum TomononeApp {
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
    private let hotKey = GlobalHotKey()
    private var windows: [String: NSWindow] = [:]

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
        AppServices.session = session
        let state = PanelState(session: session)
        state.openSettings = { [weak self] in self?.showSettings() }
        controller = PanelController(state: state)
        hotKey.action = { [weak self] in if let s = self?.session { s.setOn(!s.isOn) } }
        hotKey.set(session.preferences.hotKey)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.session.rebuild() }
        }
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot") { Snapshots.write(to: CommandLine.arguments[i + 1]); exit(0) }
        #endif
        welcomeIfNeeded()
        #if DEBUG
        if checking { Task { await DeviceCheck(session: session, engine: backend.engine, controller: controller).run() } }
        #endif
    }
    private func welcomeIfNeeded() {
        guard !session.preferences.welcomed else { return }
        if CapturePermission.status == 0 { session.setWelcomed(); return }
        show("welcome", title: "Tomonone") { WelcomeView(request: CapturePermission.request) { [weak self] in
            self?.session.setWelcomed()
            self?.windows.removeValue(forKey: "welcome")?.close()
            self?.controller.open()
        } }
    }
    private func showSettings() {
        controller.close()
        show("settings", title: String(localized: "Settings")) { SettingsView(session: session) { [weak self] key in
            guard let self else { return false }
            if hotKey.set(key) { session.setHotKey(key); return true }
            hotKey.set(session.preferences.hotKey)
            return false
        } }
    }
    private func show(_ id: String, title: String, @ViewBuilder _ content: () -> some View) {
        if windows[id] == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
            window.styleMask = [.titled, .closable]; window.title = title; window.isReleasedWhenClosed = false
            window.center()
            windows[id] = window
        }
        NSApp.activate()
        windows[id]?.makeKeyAndOrderFront(nil)
    }
    func applicationWillTerminate(_: Notification) { backend.engine.stopNow() }
}
