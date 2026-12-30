<p align="center"><img src="assets/icon.png" width="128" height="128" alt="FastPeek icon"></p>

<h1 align="center">FastPeek</h1>

<p align="center">A light, fast monitor for your Mac. One menu bar icon, one click for CPU, GPU, temperature, memory, disk, network, and battery.</p>

<p align="center"><a href="README.md">简体中文</a> · English</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark.png">
    <img src="assets/panel-light.png" width="420" alt="The FastPeek panel">
  </picture>
</p>

## Features

- See CPU, GPU, temperature, memory, disk, network, and battery in the menu bar and panel
- Turn on the island and bubble, attach them to any edge of the screen, and choose what they show
- Browse history charts and peaks, kept for one year by default, with the apps that used the most at the time
- Sort processes by CPU, memory, GPU, network, power, and more, and quit them
- Get alerts for high temperature, low disk space, a lost connection, and more
- Run a stress test and compare its score with earlier results

![The island and bubble](assets/island.png)

![History](assets/history.png)

Screenshots use sample data and show the Chinese interface. FastPeek is available in English and Simplified Chinese.

## Download

[Download FastPeek 0.1.0](https://updates.uuthings.com/fastpeek/macos/releases/0.1.0-2/FastPeek-0.1.0-macOS-arm64.dmg), or get it from [GitHub Releases](https://github.com/uuthings/FastPeek/releases).

- Requires a Mac with Apple silicon and macOS 14 or later. Intel is not supported.
- So far it has only been tested on an M2 Max with macOS 27. Other Macs and macOS versions are untested.
- Open the DMG and drag FastPeek to Applications. The installer is signed and notarized by Apple.
- FastPeek checks for updates automatically and installs one only when you click. To turn this off, choose Never in Settings › About.

See [Install and update](docs/install.en.md) for checksums, updates, and uninstalling.

## Footprint

The installer is about 2 MB. With only the menu bar icon on, FastPeek uses about 19 MB of memory and about 1% of one CPU core in the background (measured on an M2 Max with macOS 27.0 on December 30, 2026).

## Permissions and privacy

- No system permissions by default, and no administrator password.
- Readings and history stay on your Mac. No account, no analytics, no uploads.
- FastPeek goes online only to check for updates, test latency, and look up your public IP address. You can turn all of these off.

See [Privacy](PRIVACY.md#english) for details.

## Build

You need a Mac with Apple silicon, Xcode 27, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
Scripts/build.sh
```

The first build downloads about 10 MB from Sparkle’s GitHub releases and verifies the checksum. It makes a debug build that keeps its settings and history separate from the released app. No developer certificate is needed. The [developer docs](docs/README.md) are in Chinese.

## Feedback

Report problems and ideas in [Issues](https://github.com/uuthings/FastPeek/issues), in English or Chinese. Please leave out serial numbers, IP addresses, and full process lists. Report security problems privately as described in [Security](SECURITY.md).

This repository does not accept pull requests.

## License

FastPeek is available under the [Apache License 2.0](LICENSE). It uses [Sparkle](https://sparkle-project.org) for updates, and its sensor names come from [Stats](https://github.com/exelban/stats). Both are under the MIT License. See [Third-party notices](THIRD_PARTY_NOTICES.md).

FastPeek is not affiliated with Apple Inc. Mac and macOS are trademarks of Apple Inc.
