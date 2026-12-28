import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let session: SessionController
    /// Returns false when the shortcut cannot be used.
    let setHotKey: (HotKey?) -> Bool
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var recording = false
    @State private var refused = false
    @State private var monitor: Any?

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = false
    }
    private func record() {
        refused = false; recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            nonisolated(unsafe) let event = event
            MainActor.assumeIsolated {
                if event.keyCode == 53 { stop() }
                else if let key = HotKey(event) { refused = !setHotKey(key); stop() }
            }
            return nil
        }
    }
    var body: some View {
        Form {
            Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSSound.beep() }
                atLogin = SMAppService.mainApp.status == .enabled
            }))
            LabeledContent {
                HStack {
                    Button { recording ? stop() : record() } label: {
                        if recording { Text("Press keys…") } else if let key = session.preferences.hotKey { Text(verbatim: key.label) } else { Text("Set Shortcut") }
                    }
                    if session.preferences.hotKey != nil, !recording {
                        Button { _ = setHotKey(nil) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear")
                    }
                }
            } label: {
                Text("Turn on or off from anywhere")
                if refused { Text("That shortcut is already taken. Try another one.") }
            }
        }
        .formStyle(.grouped).frame(width: Tokens.settingsWidth).fixedSize(horizontal: false, vertical: true)
        .onDisappear(perform: stop)
    }
}

/// Shown once, before macOS asks for the permission.
struct WelcomeView: View {
    let request: () async -> Bool, done: () -> Void
    @State private var denied = false
    @State private var asking = false
    var body: some View {
        VStack(spacing: Tokens.group * 1.5) {
            Image(systemName: "hifispeaker.2.fill").font(.system(size: 44)).foregroundStyle(Color.accentColor)
            VStack(spacing: Tokens.unit * 2) {
                Text("Hear your Mac on several devices at once").font(.title3.weight(.semibold))
                Group {
                    if denied { Text("Without “System Audio Recording”, sound can't reach other devices. You can allow it in System Settings.") }
                    else { Text("To bring sound to other devices, macOS will ask for “System Audio Recording”. Audio is never saved or sent.") }
                }.foregroundStyle(.secondary)
            }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if denied {
                Button("Open System Settings") { SystemSettings.openAudioCapture(); done() }.controlSize(.large).keyboardShortcut(.defaultAction)
            } else {
                Button("Continue") {
                    asking = true
                    Task { let ok = await request(); asking = false; if ok { done() } else { denied = true } }
                }.controlSize(.large).keyboardShortcut(.defaultAction).disabled(asking)
            }
        }.padding(Tokens.windowPadding).frame(width: Tokens.welcomeWidth)
    }
}

enum SystemSettings {
    private static func open(_ address: String) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }
    static func openAudioCapture() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") }
    static func openSound() { open("x-apple.systempreferences:com.apple.Sound-Settings.extension") }
}
