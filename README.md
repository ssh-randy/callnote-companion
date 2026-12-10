# Callnote Companion

A small macOS menu-bar app for Granola. Let Granola take notes when it detects a call, then keep a readable copy of the summary, personal notes and timestamped transcript in Finder. Choose a Google Drive for desktop folder to sync those files to Drive.

## Run it

Requires macOS 13 or later, Apple's Command Line Tools (`xcode-select --install`) and the Granola desktop app. Build on the Mac that will run it.

```sh
git clone https://github.com/ssh-randy/callnote-companion.git
cd callnote-companion
./build.sh
open "build/Callnote Companion.app"
```

For daily use, drag the built app into Applications, open that copy and add it under System Settings → General → Login Items. Look for the circular waveform in the menu bar.

## Automatic transcription

If Granola offers **Auto-start Granola next time**, try its countdown first. The onboarding in Granola 7.925.0 lists Zoom, Google Meet and Microsoft Teams. Availability depends on your installation and account.

For Slack huddles or other calls where you still see the prompt, turn on **Auto-detected meetings** in Granola, keep Granola running, then choose **Enable auto-start for detected calls** in the companion and grant the companion Accessibility access. Tell participants that you are transcribing. Choose **Pause auto-start** before calls you want to exclude. To stop a transcription already in progress, use Granola's stop control.

The companion looks for an English **Huddle detected** or **Meeting detected** pop-up with a **Take notes** button. It presses that button once. Granola supplies call detection and handles audio, transcription and stopping. Calendar reminders, renamed calendar-linked prompts, native auto-start countdowns and calls without a recognized prompt are skipped. UI changes or permissions can prevent matching. The matcher is experimental and still needs live validation on all four platforms. [Granola notification behavior](https://docs.granola.ai/help-center/taking-notes/notifications)

## Folder archive

1. In Granola, open Settings → Connectors → API keys. Create a read-only **Personal notes** key. Granola provides API keys on Business and Enterprise plans, subject to workspace settings. [Granola API access](https://docs.granola.ai/help-center/sharing/integrations/granola-api)
2. Choose **Set Granola API key** from the companion. The key goes into macOS Keychain.
3. Choose **Choose archive folder** and select a dedicated local folder or a private folder inside Google Drive for desktop. Anyone with access to that folder can read the exported notes.

Every five minutes while running, the companion checks for summarized notes created since you first chose a folder, including notes shared with the key. **Sync now** runs the same check immediately. Changing folders copies that same date range to the new destination. The note ID keeps filenames stable across title edits. Each Markdown file contains the meeting title and date. Granola revisions replace the generated file, so keep your own edits separately. Local copies survive deletion in Granola. A hidden index tracks completed writes and failed requests are retried on the next sync. A workspace that restricts transcript access can return summary-only exports. The archive contains text, not audio or in-meeting chat messages.

## Development

The app uses SwiftUI, Accessibility, Keychain and the documented Granola REST API. There are no third-party runtime dependencies. Run the offline smoke test after building:

```sh
swiftc -module-cache-path build/module-cache Sources/Prompts.swift Sources/Archive.swift tests/Smoke.swift -o build/smoke
build/smoke
```

Independent project, unaffiliated with Granola. MIT licensed.
