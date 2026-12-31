# Install and update

[简体中文](安装与更新.md)

## Requirements

- A Mac with Apple silicon. Intel is not supported
- macOS 14 or later

So far FastPeek has only been tested on an M2 Max with macOS 27. Other Macs and macOS versions are untested.

## Install

1. Download [FastPeek-0.1.1-macOS-arm64.dmg](https://updates.uuthings.com/fastpeek/macos/releases/0.1.1-3/FastPeek-0.1.1-macOS-arm64.dmg). [GitHub Releases](https://github.com/uuthings/FastPeek/releases) has the same file.
2. Open the DMG and drag FastPeek to Applications.
3. Open FastPeek, choose what to show on screen in the welcome window, and click Done.

The installer is signed and notarized by Apple. The first time, macOS asks whether to open an app downloaded from the internet; click Open. If macOS says the file is damaged or the developer can’t be verified, delete it and download it again. Do not bypass the check.

“Source code” on GitHub is the source, not an app you can install.

## Verify

Download `SHA256SUMS.txt` from [GitHub Releases](https://github.com/uuthings/FastPeek/releases), put it in the same folder as the installer, and run this in that folder:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

`OK` means the file matches. After installing, you can check the signature and notarization:

```bash
spctl --assess --type execute --verbose /Applications/FastPeek.app
```

The result should include `accepted` and `Notarized Developer ID`.

## Update

In Settings › About › Software update, choose one:

- **Automatic** (default): checks each time FastPeek opens, then every 24 hours. It tells you about a new version and installs it only when you choose to update.
- **Never**: does not check on its own. You can still click Check for Updates.

An update is installed only after its signature is verified. FastPeek then reopens, with settings and history unchanged. You can also download the new DMG and replace the copy in Applications.

## Permissions

FastPeek needs no permissions by default. macOS asks before FastPeek reads the Wi‑Fi name, measures latency to your router, or sends notifications. Everything else works if you decline. See [Privacy](../PRIVACY.md#english).

## Uninstall

1. Right-click the menu bar icon and choose Quit.
2. Move FastPeek from Applications to the Trash.
3. To delete history and settings as well, delete:
   - `~/Library/Application Support/FastPeek/`
   - `~/Library/Preferences/com.uuthings.fastpeek.plist`
   - `~/Library/Preferences/com.uuthings.fastpeek.window.plist`

## The menu bar icon doesn’t appear

When the menu bar runs out of room, macOS hides some icons. Quit menu bar apps you don’t use, or hold ⌘ and drag the FastPeek icon to the right. If that doesn’t help, open an [Issue](https://github.com/uuthings/FastPeek/issues).
