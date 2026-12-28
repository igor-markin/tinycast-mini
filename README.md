<h1 align="center">
  <img src="docs/images/icon.png" alt="Tinycast Mini app icon" width="128" height="128"><br>
  Tinycast Mini
</h1>

<p align="center">
  A lean fork of Tinycast: app launcher, clipboard history, file search and emoji.<br>
  No telemetry, no cloud, no AI.
</p>

Tinycast Mini is a personal fork of [Tinycast](https://github.com/abue-ammar/tinycast) by Abue Ammar.
It keeps the native SwiftUI and AppKit launcher and removes everything else.

## What is in it

- **Launcher:** applications, System Settings panes and built-in commands, with aliases, favorites,
  hotkeys, learned ranking and the Hyper Key.
- **Clipboard history:** text, images and files, pinning, paste with Enter, selecting several entries
  with Shift, paste sequentially.
- **File search:** an on-disk index built out of process.
- **Emoji picker** with frequent and pinned emoji.
- **Calculator** in the search field: math, units, dates and time zones. Currency conversion works
  only between amounts in the same currency, because the fork fetches no exchange rates.
- **Uninstall** an application with its leftovers.
- **Backup** of settings and shortcuts, clipboard history and learned ranking, plus an optional
  `~/.config/tinycast-mini/settings.json`.
- **Deeplinks** on the `tinycast-mini://` scheme.

## What was removed

iCloud Sync, system actions, the Commands tab (camera, Define, calculator history, Open in Browser),
quicklinks, Apple Shortcuts, fallback commands, snippets, window management, rooms and layouts,
navigation, notes, the calendar and meeting join, dictation, AI chat and MCP, quick actions, Raycast
extensions and Raycast import, update checks, support prompts, and the website.

## Network

The app makes no network requests of its own: no update checks, no exchange rates, no analytics. It
opens links only when you click them.

## Build

Requirements: macOS 26 or newer, Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and
SwiftLint (`brew install xcodegen swiftlint`).

1. Create the signing identity once: [docs/signing.md](docs/signing.md).
2. Generate the project and build:

   ```sh
   xcodegen generate
   xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
     -derivedDataPath build build
   ```

3. Copy `build/Build/Products/Release/Tinycast Mini.app` to `/Applications`.

Run the tests with `xcodebuild -project Tinycast.xcodeproj -scheme Tinycast test`.

On first launch, grant **Accessibility** (pasting into other apps) and, for the Hyper Key,
**Input Monitoring** in Settings › Permissions.

## License

Tinycast Mini is licensed under the [AGPL-3.0 license](LICENSE), like the original Tinycast
© 2026 Abue Ammar. See [NOTICE.md](NOTICE.md) for third-party notices.
