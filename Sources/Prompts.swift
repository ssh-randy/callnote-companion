import AppKit
import ApplicationServices

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

func acceptsPrompt(_ labels: Set<String>) -> Bool {
    let titles: Set<String> = ["huddle detected", "meeting detected"]
    return !labels.isDisjoint(with: titles) && labels.contains("take notes")
        && labels.contains("dismiss notification")
        && !labels.contains(where: { $0.contains("auto-starting") || $0 == "not now" })
}

struct CallPrompt {
    let window: AXUIElement
    let button: AXUIElement
    let title: String
    var opensGranola = false
    var audioClient: String?
    var roomPath: String?
}

func isMeetRoom(_ url: URL?) -> Bool {
    guard let url, url.scheme == "https", url.host?.lowercased() == "meet.google.com" else { return false }
    return url.path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}/?$"#, options: .regularExpression) != nil
}

func roomTitle(_ url: URL?) -> String? {
    if isMeetRoom(url) { return "Google Meet room opened" }
    guard let url, url.scheme == "https", let host = url.host?.lowercased(),
          ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"].contains(host) else { return nil }
    let parts = url.path.split(separator: "/")
    if parts.count >= 3, parts[0] == "l", parts[1] == "meetup-join" { return "Teams meeting link opened" }
    if parts.count == 2, parts[0] == "meet", parts[1].allSatisfy({ $0.isNumber }) { return "Teams meeting link opened" }
    return nil
}

// A room URL is enough: the user may still be on the pre-join screen.
private func openedRoom() -> CallPrompt? {
    let browsers = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox",
                    "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser"]
    guard let app = NSWorkspace.shared.frontmostApplication,
          browsers.contains(app.bundleIdentifier ?? "") else { return nil }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(root, 0.15)
    if app.bundleIdentifier != "com.apple.Safari" {
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }
    guard let value = attribute(root, kAXFocusedWindowAttribute),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    let window = value as! AXUIElement
    var stack = [window]
    var visited = 0
    while let node = stack.popLast(), visited < 1000 {
        visited += 1
        if attribute(node, kAXRoleAttribute) as? String == "AXWebArea" {
            let raw = attribute(node, kAXURLAttribute)
            let url = raw as? URL ?? (raw as? String).flatMap(URL.init(string:))
            if let title = roomTitle(url) {
                return CallPrompt(window: window, button: node, title: title, opensGranola: true,
                                  roomPath: url?.path)
            }
            continue
        }
        stack += attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    return nil
}

final class PromptWatcher {
    private var skipped: [AXUIElement] = []

    private var skippedMeet: CallPrompt?

    private var dismissedAudio = Set<String>()
    private var activeAudio = Set<String>()
    private let identity = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)

    func current() -> CallPrompt? {
        activeAudio = AudioActivity.activeClients()
        dismissedAudio.formIntersection(activeAudio)
        let audio = activeAudio.subtracting(dismissedAudio).sorted().first.map {
            CallPrompt(window: identity, button: identity, title: $0, opensGranola: true, audioClient: $0, roomPath: $0)
        }
        guard AXIsProcessTrusted() else { return audio }
        let meet = openedRoom()
        let alreadyHandled = meet.map { candidate in skippedMeet.map { $0.roomPath == candidate.roomPath && CFEqual($0.button, candidate.button) } ?? false } ?? false
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.granola.app").first else { skipped.removeAll(); return alreadyHandled ? nil : (meet ?? audio) }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        skipped.removeAll { old in !windows.contains { CFEqual(old, $0) } }
        for window in windows where !skipped.contains(where: { CFEqual($0, window) }) {
            guard let size = attribute(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { continue }
            var dimensions = CGSize.zero
            guard AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
                  dimensions.width <= 800, dimensions.height <= 450 else { continue }
            var stack = [window], labels = Set<String>(), buttons = [AXUIElement]()
            var visited = 0
            while let node = stack.popLast(), visited < 220 {
                visited += 1
                let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap {
                    (attribute(node, $0) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                }
                labels.formUnion(names)
                if attribute(node, kAXRoleAttribute) as? String == kAXButtonRole,
                   names.contains("take notes") { buttons.append(node) }
                stack += attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
            }
            if acceptsPrompt(labels), buttons.count == 1 {
                if alreadyHandled { skipped.append(window); continue }
                return CallPrompt(window: window, button: buttons[0],
                                  title: labels.contains("huddle detected") ? "Slack huddle detected" : "Meeting detected")
            }
        }
        return alreadyHandled ? nil : (meet ?? audio)
    }

    func skip(_ prompt: CallPrompt) {
        if let client = prompt.audioClient { dismissedAudio.insert(client); return }
        if activeAudio.count == 1 { dismissedAudio.formUnion(activeAudio) }
        if prompt.opensGranola { skippedMeet = prompt }
        else {
            skipped.append(prompt.window)
            if let meet = openedRoom() { skippedMeet = meet }
        }
    }

    func approve(_ expected: CallPrompt) -> Bool {
        guard !expected.opensGranola, let live = current(), !live.opensGranola, CFEqual(live.window, expected.window),
              CFEqual(live.button, expected.button), live.title == expected.title,
              AXUIElementPerformAction(live.button, kAXPressAction as CFString) == .success else { return false }
        skip(live)
        return true
    }
}
