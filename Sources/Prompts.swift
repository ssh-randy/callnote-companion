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
}

final class PromptWatcher {
    private var skipped: [AXUIElement] = []

    func current() -> CallPrompt? {
        guard AXIsProcessTrusted(), let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.granola.app").first else { skipped.removeAll(); return nil }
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
                return CallPrompt(window: window, button: buttons[0],
                                  title: labels.contains("huddle detected") ? "Slack huddle detected" : "Meeting detected")
            }
        }
        return nil
    }

    func skip(_ prompt: CallPrompt) {
        skipped.append(prompt.window)
    }

    func approve(_ expected: CallPrompt) -> Bool {
        guard let live = current(), CFEqual(live.window, expected.window),
              CFEqual(live.button, expected.button), live.title == expected.title,
              AXUIElementPerformAction(live.button, kAXPressAction as CFString) == .success else { return false }
        skip(live)
        return true
    }
}
