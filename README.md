# Callnote Companion

A small macOS app for Granola. Get a visible reminder to approve transcription when Granola detects a call, then keep a readable copy of the summary, personal notes and timestamped transcript in Finder. Choose a Google Drive for desktop folder to sync those files to Drive.

## Install on macOS 13 or later

Download **Callnote-Companion.dmg** from the [releases page](https://github.com/ssh-randy/callnote-companion/releases). Open it, drag **Callnote Companion** onto **Applications**, eject the disk image, then open the app from Applications. The disk image supports Apple silicon and Intel Macs. The initial preview release is ad-hoc signed. macOS Gatekeeper can block that download until a notarized release is available.

## Build from source

Requires macOS 13 or later, Apple's Command Line Tools (`xcode-select --install`) and the Granola desktop app. Use `./package.sh` to create the same universal disk image.

```sh
git clone https://github.com/ssh-randy/callnote-companion.git
cd callnote-companion
./build.sh
open "build/Callnote Companion.app"
```

For daily use, drag the built app into Applications, open that copy and add it under System Settings → General → Login Items. Launching opens the main window with call reminders and archive settings. Closing the window keeps the app running. Click its Dock icon or choose **Open Callnote Companion…** from the waveform menu to reopen it.

## First launch

Open the main window and choose **Preview reminder** to see where the prompt will appear. Select **Enable call reminders**. macOS asks for Accessibility access so the app can recognize meeting windows. The setup section checks the running process and shows **Ready to detect calls** when permission is active. API keys and archive configuration are optional.

Local builds use ad-hoc signing by default. A rebuild can leave a previous copy enabled in Accessibility settings. Use **Show this copy in Finder** to identify the current bundle, remove the stale entry and add the current copy. For distribution, build with `CALLNOTE_SIGN_IDENTITY` set to your Developer ID Application identity and notarize the app before publishing.

## Call reminders

Turn on **Auto-detected meetings** in Granola and leave Granola’s own auto-start disabled if you want every recording to require approval. Choose **Enable call reminders** in the companion and grant it Accessibility access. If you used an older version, quit that copy before opening this build. Your existing enabled setting now turns on reminders.

When Granola displays an English **Huddle detected** or **Meeting detected** prompt, the companion shows a floating panel on the display under your pointer. Choose **Take notes** to approve transcription, or **Skip this call** to silence that prompt. The companion checks that the same Granola button is still available when you approve. If the original prompt closes, the reminder offers **Open Granola** so you can check or start notes there. This also applies if you handled the prompt directly in Granola. Pause call reminders from the menu bar to clear a pending reminder.

In **Reminder settings**, choose center or top right, turn sound on or off, and show the panel once or repeat every 5, 15, 30 or 60 seconds. Defaults are center, sound on and every 15 seconds. Show once keeps the panel available until you act. Granola handles audio capture and stopping. On macOS 14.2 and newer the app also watches Core Audio’s microphone-in-use flag for the native Slack and Teams apps. A huddle, call, voice clip or mic check can trigger this reminder. This path works without Accessibility permission and opens Granola for manual approval. Teams meeting links in the foreground browser also trigger reminders when Accessibility is granted. For Google Meet, the companion also checks the foreground browser window for a meet.google.com room URL. Opening a meeting link triggers the reminder even on the pre-join screen. Keep the tab selected for a polling cycle (about two seconds). The general Meet homepage has no room code. With no Granola prompt to approve, **Open Granola** lets you start the note manually. The browser must expose the room URL through macOS Accessibility. Calendar-linked prompts with a meeting title and native auto-start countdowns are skipped. The v0.5.0 macOS app was exercised in a one-person Slack huddle: the panel appeared during the huddle and cleared after leaving. Teams bundle IDs and meeting URL formats have offline coverage. A live Teams call still needs verification. [Granola notification behavior](https://docs.granola.ai/help-center/taking-notes/notifications)

## Folder archive

1. In Granola, open Settings → Connectors → API keys. Create a read-only **Personal notes** key. Granola provides API keys on Business and Enterprise plans, subject to workspace settings. [Granola API access](https://docs.granola.ai/help-center/sharing/integrations/granola-api)
2. Choose **Set Granola API key** from the companion. The key goes into macOS Keychain.
3. Choose **Choose archive folder** and select a dedicated local folder or a private folder inside Google Drive for desktop. Anyone with access to that folder can read the exported notes.

Every five minutes while running, the companion checks for summarized notes created since you first chose a folder, including notes shared with the key. **Sync now** runs the same check immediately. Changing folders copies that same date range to the new destination. The note ID keeps filenames stable across title edits. Each Markdown file contains the meeting title and date. Granola revisions replace the generated file, so keep your own edits separately. Local copies survive deletion in Granola. A hidden index tracks completed writes and failed requests are retried on the next sync. A workspace that restricts transcript access can return summary-only exports. The archive contains text, not audio or in-meeting chat messages.

## Development

The app uses SwiftUI, Accessibility, Keychain and the documented Granola REST API. There are no third-party runtime dependencies. Run the offline smoke test after building:

```sh
swiftc -module-cache-path build/module-cache Sources/AudioActivity.swift Sources/Prompts.swift Sources/Reminder.swift Sources/Archive.swift tests/Smoke.swift -o build/smoke
build/smoke
```

Independent project, unaffiliated with Granola. MIT licensed.
