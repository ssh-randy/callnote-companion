import SwiftUI
import Security

private enum Vault {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "org.callnote.companion", kSecAttrAccount as String: "granola"]
    static func read() throws -> String {
        var options = query
        options[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(options as CFDictionary, &result)
        guard status == errSecSuccess, let bytes = result as? Data,
              let key = String(data: bytes, encoding: .utf8) else { throw Problem("Set your Granola API key") }
        return key
    }
    static func save(_ key: String) throws {
        let data = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(data) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Keychain error \(status)") }
    }
}

@MainActor
final class Model: ObservableObject {
    let defaults = UserDefaults.standard
    let reminder = Reminder()
    let preview = Reminder()
    @AppStorage("remindSeconds") var interval = 15
    @AppStorage("remindCorner") var corner = false
    @AppStorage("remindSound") var sound = true
    @Published var status = "Choose an archive folder to start"
    @Published var busy = false
    @Published var watching: Bool
    @Published var accessibilityGranted = AXIsProcessTrusted()
    init() {
        watching = UserDefaults.standard.bool(forKey: "watch")
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in if let self, self.watching {
                    let trusted = AXIsProcessTrusted()
                    if self.accessibilityGranted != trusted { self.accessibilityGranted = trusted }
                    self.reminder.tick(interval: self.interval, corner: self.corner, sound: self.sound)
                } }
        }
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.sync() }
        }
        sync()
    }
    func toggle() {
        watching.toggle()
        if !watching { reminder.clear() }
        defaults.set(watching, forKey: "watch")
        if watching {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
    }
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.prompt = "Archive new notes here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        defaults.set(folder.path, forKey: "folder")
        if defaults.string(forKey: "since") == nil {
            defaults.set(ISO8601DateFormatter().string(from: Date()), forKey: "since")
        }
        sync()
    }
    func setKey() {
        let alert = NSAlert()
        alert.messageText = "Granola personal API key"
        alert.informativeText = "Stored in your Mac login keychain."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do { try Vault.save(key); sync() } catch { status = error.localizedDescription }
    }
    func sync() {
        guard !busy, let path = defaults.string(forKey: "folder"), let since = defaults.string(forKey: "since") else { return }
        busy = true
        status = "Checking Granola…"
        Task {
            defer { busy = false }
            do {
                let archive = try Archive(key: Vault.read(), session: URLSession(configuration: .ephemeral))
                let count = try await archive.sync(to: URL(fileURLWithPath: path), since: since)
                status = "Checked \(Date().formatted(date: .omitted, time: .shortened)) · \(count) updated"
            } catch { status = error.localizedDescription }
        }
    }
}

private struct ReminderControls: View {
    @ObservedObject var model: Model
    var body: some View {
        Picker("Repeat", selection: $model.interval) {
            Text("Show once").tag(0)
            ForEach([5, 15, 30, 60], id: \.self) { Text("Every \($0) seconds").tag($0) }
        }
        Picker("Position", selection: $model.corner) {
            Text("Center of screen").tag(false)
            Text("Top right").tag(true)
        }
        Toggle("Play a sound", isOn: $model.sound)
    }
}

private struct MainView: View {
    @ObservedObject var model: Model
    @AppStorage("folder") private var folder = ""
    var body: some View {
        Form {
            Section("Set up call reminders") {
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.granola.app") == nil {
                    Link("Get Granola for Mac", destination: URL(string: "https://www.granola.ai/")!)
                }

                Toggle("Enable call reminders", isOn: Binding(
                    get: { model.watching },
                    set: { if $0 != model.watching { model.toggle() } }
                ))
                Text("Watch for Slack and Teams microphone activity on macOS 14.2+, Granola prompts, and Meet or Teams meeting links. You choose when to start notes.")
                    .font(.callout).foregroundStyle(.secondary)
                if model.watching && !model.accessibilityGranted {
                    Label("Allow Accessibility for browser links and Granola prompts.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Button("Open Accessibility settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                if model.watching && !model.accessibilityGranted {
                    Text("Already enabled in Settings? Remove the old Callnote entry, then add this running copy with the + button.")
                        .font(.callout)
                    Button("Show this copy in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                } else if model.watching {
                    Label("Ready to detect calls", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                Button("Preview reminder") { model.preview.preview(corner: model.corner, sound: model.sound) }
            }
            Section("Reminder preferences") {
                ReminderControls(model: model)
            }
            Section("Meeting archive (optional)") {
                LabeledContent("Folder") {
                    Text(folder.isEmpty ? "Choose a destination" : folder)
                        .lineLimit(1).truncationMode(.middle).help(folder)
                    Button("Choose…") { model.chooseFolder() }
                }
                HStack {
                    Button("Set Granola API key…") { model.setKey() }
                    Spacer()
                    Button("Sync now") { model.sync() }.disabled(folder.isEmpty)
                }
                Text(model.status).font(.callout).foregroundStyle(.secondary)
            }.disabled(model.busy)
        }.formStyle(.grouped).frame(width: 480, height: 620)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) { showWindow() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func showWindow() {
        if window == nil {
            let controller = NSHostingController(rootView: MainView(model: model))
            let main = NSWindow(contentViewController: controller)
            main.styleMask = [.titled, .closable, .miniaturizable]
            main.title = "Callnote Companion"
            main.isReleasedWhenClosed = false
            main.center()
            window = main
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct Companion: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var model: Model { delegate.model }
    var body: some Scene {
        MenuBarExtra("Callnote Companion", systemImage: model.watching ? "waveform.circle.fill" : "waveform.circle") {
            Button("Open Callnote Companion…") { delegate.showWindow() }
            Divider()
            Button(model.watching ? "Pause call reminders" : "Enable call reminders") { model.toggle() }
            if model.watching && !model.accessibilityGranted { Text("Call detection needs Accessibility permission") }
            Menu("Reminder settings") {
                ReminderControls(model: model)
            }
            Divider()
            Text(model.status)
            Button("Choose archive folder…") { model.chooseFolder() }.disabled(model.busy)
            Button("Set Granola API key…") { model.setKey() }.disabled(model.busy)
            Button("Sync now") { model.sync() }.disabled(model.busy)
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        }
    }
}
