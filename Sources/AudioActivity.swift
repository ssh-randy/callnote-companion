import CoreAudio
import Foundation

// Read the process activity flag only. No device or audio stream is opened.
struct AudioActivity {
    static func title(for bundle: String) -> String? {
        let id = bundle.lowercased()
        for (prefix, title) in [("com.tinyspeck.slackmacgap", "Slack microphone active"),
                                ("com.microsoft.teams2", "Teams microphone active"),
                                ("com.microsoft.teams", "Teams microphone active")] {
            if id == prefix || id.hasPrefix(prefix + ".") { return title }
        }
        return nil
    }

    static func activeClients() -> Set<String> {
        guard #available(macOS 14.2, *) else { return [] }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &bytes) == noErr, bytes > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(bytes) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &bytes, &processes) == noErr else { return [] }
        var active = Set<String>()
        for process in processes {
            var input = address(kAudioProcessPropertyIsRunningInput)
            var running: UInt32 = 0
            var size = UInt32(MemoryLayout.size(ofValue: running))
            guard AudioObjectGetPropertyData(process, &input, 0, nil, &size, &running) == noErr, running != 0 else { continue }
            var bundle = address(kAudioProcessPropertyBundleID)
            var value: Unmanaged<CFString>?
            size = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioObjectGetPropertyData(process, &bundle, 0, nil, &size, &value) == noErr,
                  let name = value?.takeRetainedValue() as String?, let client = title(for: name) else { continue }
            active.insert(client)
        }
        return active
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
