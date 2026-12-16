<div align="center">

<img src="Resources/icon.png" width="112" alt="Notchly">

# Notchly

**The MacBook notch, grown up.**<br>
A glass island that flows out of the notch — now playing, timer, shelf, apps and clipboard, one hover away.

[![Latest release](https://img.shields.io/github/v/release/aminshahsaheb/notchly?style=flat-square&color=7c6cff)](https://github.com/aminshahsaheb/notchly/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111?style=flat-square)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-f05138?style=flat-square)](Docs/ARCHITECTURE.md)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](LICENSE)

<img src="Docs/preview.png" width="760" alt="Notchly open on a MacBook notch">

</div>

---

## Install · 10 seconds

Paste into **Terminal**:

```bash
curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/notchly/main/Scripts/install.sh | bash
```

Then move your cursor to the notch. That's all — Notchly lives in the menu bar, starts at login and keeps itself up to date.

<details>
<summary><b>Prefer to download?</b></summary>

1. Open the [latest release](https://github.com/aminshahsaheb/notchly/releases/latest) and download **`Notchly.dmg`**.
2. Drag **Notchly** into **Applications** and open it.
3. macOS will say it can't verify the app (Notchly isn't notarized yet). Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. This is needed once.

The Terminal command above avoids this prompt entirely.
</details>

## Use it

| You do | Notchly does |
| --- | --- |
| Move the cursor toward the notch | The notch's outline lights up |
| Touch the notch | The island grows out of it |
| Move away | It folds back into the notch |
| Control + Option + Space | Opens or closes the island from the keyboard (it stays open until you press it again) |
| Swipe two fingers sideways | The pages slide with your fingers (rubber band at the ends, snap to the nearest page, a flick moves one page) |
| Swipe, scroll or drag the app row | Scrolls with snapping and a soft bounce |
| Click **Edit** | Icons wiggle — tap **−** to remove, **+** to add |
| Click **⚙︎** on the island | Settings |
| Play something in **Music** or **Spotify** | The island shows it: artwork, title, progress and controls; a small waveform sits beside the closed notch |
| Open the **Timer** page and pick a duration | It keeps running in the notch's wings after you leave; the island opens by itself when it ends |
| Tap the **date** (idle clock) | Opens Calendar |
| Click **📌** | Keeps the island open until you unpin it |
| Swipe two fingers sideways | Switches page, following your fingers |
| Swipe two fingers up | Folds the island away |

## What's inside

- **Glass, like Control Center** — three surfaces: **Frosted**, **Liquid Glass** (Apple's real macOS 26 material) and pure-black **Obsidian**. The island stays pure black where it meets the notch and dissolves into the glass below
- **A smart edge light** — it takes its colour from what is happening: the artwork while music plays, amber for a timer, green while charging, otherwise the wallpaper behind the notch; it brightens where your cursor is and flashes on events
- **Now playing** from Music and Spotify: artwork, title, progress, controls; the artwork's colour tints the tile
- **Expanded player:** click the title in the now-playing tile for a large cover, a seek bar and the player's volume
- **Any app that makes sound** (a browser tab, a video player, a call): its icon and a live waveform appear beside the notch and the media keys drive it. macOS exposes no song title for other apps, so title and artwork stay specific to Music and Spotify
- **Live activities** — a running timer, a charger plug-in or music grows compact "wings" beside the closed notch, like the Dynamic Island; a second activity splits off as a small bubble; the island opens by itself when a timer ends
- **Privacy indicators** — an orange microphone or a green camera icon appears beside the notch while any app is using them, like on the iPhone
- **Charging alert** — plug in the charger and a battery fills with green beside the notch, with the percentage and the charger's wattage
- **Shelf** — drag a file toward the notch, it opens and waits; drag it out later anywhere
- **System** (optional page) — CPU, memory and network with live graphs
- **Make it yours** — switch pages on or off, reorder the app dock, choose the surface and motion in Settings
- **Dock-style app row** — reflections, magnification, running indicators, launch bounce, editable
- **Clipboard history** — opt-in, kept in memory only, never written to disk
- **Cursor-aware light** — the black is polished obsidian; a highlight follows your pointer
- **Settings** — motion style, size, delays, haptics, app order, launch at login
- Works on any Mac; on notched MacBooks it grows from the real notch, elsewhere from the top-center

## Updates

Notchly checks this repository's [latest release](https://github.com/aminshahsaheb/notchly/releases/latest) a few seconds after launch and then every six hours. When a new version exists you get a notification, a glowing dot on the island's gear and an **Update to x.y.z** item in the menu bar. **Settings → Updates → Update now** downloads it, swaps the app and relaunches — no browser, no dragging.

## Build from source

```bash
git clone https://github.com/aminshahsaheb/notchly.git
cd notchly
bash Scripts/build.sh --launch
```

Needs macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`). No dependencies. How the code is organized: [`Docs/ARCHITECTURE.md`](Docs/ARCHITECTURE.md). Design rules and the Dynamic Island mapping: [`Docs/DESIGN.md`](Docs/DESIGN.md).

## Requirements

macOS 14 Sonoma or newer · Apple silicon or Intel.

## Permissions

Notchly asks for nothing at install. Some buttons need a permission the first time you use them, and the island tells you which one when it is missing:

| Permission | Needed for | Where |
| --- | --- | --- |
| Automation (Music, Spotify) | play, previous, next, and the artwork and position of the song | System Settings → Privacy & Security → Automation |
| Accessibility | play, previous, next for other apps (a browser tab, a video) through the system media keys | System Settings → Privacy & Security → Accessibility |
| Automation (a browser) | showing which page is playing (title and site); it reads tab titles and addresses on this Mac, only while a browser makes sound | System Settings → Privacy & Security → Automation |
| Microphone and camera | nothing: the island only notices *that* they are in use, it never records | none |

Settings → **Permissions** has a button for each.

## Signing

Releases are signed with a self-signed certificate that only this project's GitHub secrets hold (set up once with `Scripts/make-signing-cert.sh`). It is not an Apple Developer ID, so macOS does not vouch for the developer, but the signature is the same on every release: permissions you grant survive updates, and the updater installs an update only if it carries the same signature as the copy you run.

## Privacy

No analytics, no accounts. Network requests: the version check against this repository's GitHub Releases and, only if you use Spotify, the current cover image from Spotify's CDN. Music and Spotify metadata arrives through system notifications; artwork, progress and playback control use AppleScript, for which macOS asks your permission once (Automation). Decline it and the island still shows title and artist. Clipboard history is off by default and never leaves memory.

## Contributing

Issues and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). Found a bug? [Open an issue](https://github.com/aminshahsaheb/notchly/issues/new/choose).

## Credits & disclaimer

Built with SwiftUI and AppKit, in the spirit of Apple's Human Interface Guidelines. Notchly is an independent project and is not affiliated with or endorsed by Apple Inc. Apple, macOS and MacBook are trademarks of Apple Inc.

Released under the [MIT License](LICENSE).
