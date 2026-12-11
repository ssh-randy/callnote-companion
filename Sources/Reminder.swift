import SwiftUI

struct ReminderSchedule {
    var last: Date?
    mutating func due(at now: Date, interval: Int) -> Bool {
        if let last, interval == 0 || now.timeIntervalSince(last) < Double(interval) { return false }
        last = now
        return true
    }
}

@MainActor
final class Reminder {
    private let watcher = PromptWatcher()
    private var pending: CallPrompt?
    private var expired = false
    private var schedule = ReminderSchedule()
    private var panel: NSPanel?
    private var generation = UUID()

    func clear() {
        panel?.orderOut(nil)
        panel = nil
        pending = nil
        expired = false
        generation = UUID()
        schedule = ReminderSchedule()
    }

    func tick(interval: Int, corner: Bool, sound: Bool) {
        let live = watcher.current()
        if let live, pending == nil || expired || pending?.roomPath != live.roomPath || !CFEqual(pending!.button, live.button) {
            clear()
            pending = live
            render()
        } else if live == nil, pending != nil, !expired {
            if pending?.audioClient != nil { clear(); return }
            expired = true
            render()
        }
        guard let panel, schedule.due(at: Date(), interval: interval) else { return }
        present(panel, corner: corner, sound: sound)
    }

    func preview(corner: Bool, sound: Bool) {
        clear()
        render(preview: true)
        if let panel { present(panel, corner: corner, sound: sound) }
    }

    private func present(_ panel: NSPanel, corner: Bool, sound: Bool) {
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: corner ? frame.maxX-size.width-20 : frame.midX-size.width/2,
                                         y: corner ? frame.maxY-size.height-20 : frame.midY-size.height/2))
        }
        panel.orderFrontRegardless()
        if sound { NSSound.beep() }
    }

    private func render(preview: Bool = false) {
        let prompt = pending
        guard preview || prompt != nil else { return }
        let id = generation
        let view = VStack(alignment: .leading, spacing: 14) {
            Label(prompt?.title ?? "Reminder preview", systemImage: "waveform.circle").font(.headline)
            Text(preview ? "This is your call reminder" : expired ? "Check this call in Granola?" : "Start transcribing this call?").font(.title2.bold())
            Text(preview ? "During a meeting, this panel asks whether you want to take notes." : prompt?.opensGranola == true ? "Open Granola to review this call and start notes there." : expired ? "The original prompt closed. Open Granola to check whether notes are running." :
                    "Choose Take notes to start Granola for this call.").foregroundColor(.secondary)
            HStack {
                if preview {
                    Spacer()
                    Button("Done") { self.clear() }.buttonStyle(.borderedProminent)
                } else if let prompt {
                    Button("Skip this call") {
                        guard id == self.generation else { return }
                        self.watcher.skip(prompt)
                        self.clear()
                    }
                    Spacer()
                    Button(expired || prompt.opensGranola ? "Open Granola" : "Take notes") {
                        guard id == self.generation else { return }
                        if self.expired || prompt.opensGranola {
                            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.granola.app") else {
                                NSSound.beep()
                                return
                            }
                            NSWorkspace.shared.openApplication(at: url, configuration: .init())
                            self.watcher.skip(prompt)
                            self.clear()
                        } else if self.watcher.approve(prompt) {
                            self.clear()
                        } else {
                            self.expired = true
                            self.render()
                        }
                    }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(22).frame(width: 385)
        let hosting = NSHostingView(rootView: view)
        let window = panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isFloatingPanel = true
        window.hasShadow = true
        window.contentView = hosting
        window.setContentSize(hosting.fittingSize)
        panel = window
    }
}
