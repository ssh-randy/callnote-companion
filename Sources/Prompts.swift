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
    var fromMeet = false
}

func isMeetRoom(_ url: URL?) -> Bool {
    guard let url, url.scheme == "https", url.host?.lowercased() == "meet.google.com" else { return false }
    return url.path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}/?$"#, options: .regularExpression) != nil
}

func isLeaveControl(_ label: String) -> Bool {
    let text = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return text == "leave call" || text == "leave meeting" || text.hasPrefix("leave call (")
}

// Inspect the selected web document of the active browser. Only descend into page
// content after checking the document URL; never invoke the meeting's leave button.
private func joinedMeet() -> CallPrompt? {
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
    guard let title = attribute(window, kAXTitleAttribute) as? String,
          title.localizedCaseInsensitiveContains("meet") else { return nil }
    var stack = [(window, false)]
    var visited = 0
    while let (node, insideRoom) = stack.popLast(), visited < 1800 {
        visited += 1
        let role = attribute(node, kAXRoleAttribute) as? String
        var scanRoom = insideRoom
        if role == "AXWebArea" {
            let raw = attribute(node, kAXURLAttribute)
            let url = raw as? URL ?? (raw as? String).flatMap(URL.init(string:))
            guard isMeetRoom(url) else { continue }
            scanRoom = true
        }
        if scanRoom, role == kAXButtonRole {
            let labels = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { attribute(node, $0) as? String }
            if labels.contains(where: isLeaveControl) {
                return CallPrompt(window: window, button: node, title: "Google Meet call detected", fromMeet: true)
            }
        }
        for child in attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            stack.append((child, scanRoom))
        }
    }
    return nil
}

final class PromptWatcher {
    private var skipped: [AXUIElement] = []

    private var skippedMeet: AXUIElement?

    func current() -> CallPrompt? {
        guard AXIsProcessTrusted() else { return nil }
        let meet = joinedMeet()
        let alreadyHandled = meet.map { candidate in skippedMeet.map { CFEqual($0, candidate.button) } ?? false } ?? false
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.granola.app").first else { skipped.removeAll(); return alreadyHandled ? nil : meet }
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
        return alreadyHandled ? nil : meet
    }

    func skip(_ prompt: CallPrompt) {
        if prompt.fromMeet { skippedMeet = prompt.button }
        else {
            skipped.append(prompt.window)
            if let meet = joinedMeet() { skippedMeet = meet.button }
        }
    }

    func approve(_ expected: CallPrompt) -> Bool {
        guard !expected.fromMeet, let live = current(), !live.fromMeet, CFEqual(live.window, expected.window),
              CFEqual(live.button, expected.button), live.title == expected.title,
              AXUIElementPerformAction(live.button, kAXPressAction as CFString) == .success else { return false }
        skip(live)
        return true
    }
}
