# Changelog

All notable changes to Notchly. Releases follow [Semantic Versioning](https://semver.org).

## [1.2.0]

The glass release.

- **Glass surface** like Control Center: frosted blur, hairline specular edge, tiles inside the glass. The island's top stays pure black where it meets the notch and dissolves into the glass ("ink fade"). Settings → Surface switches back to pure black (Obsidian)
- **Now playing** (Music, Spotify): artwork, title, progress, controls; artwork-tinted tile; waveform and artwork wings beside the closed notch
- **Timer page**: three pages now (Home, Timer, Clipboard). The permanent clock and battery ring are gone from Home because the menu bar already shows them; the clock stays only as the idle fallback
- Dynamic-Island-grade motion: width and height spring separately (stretch, then drop), continuous (superellipse) corners, press-squish on the island's surface, per-activity accent colours (timer amber, charging green), SF typography, compact content hugging the outer ends
- The head is wider so three page icons fit; the minimum island height is 244

## [1.1.0]

Inspired by the Dynamic Island's interaction grammar.

- **Live activities:** a running timer or a charger plug-in grows compact wings beside the closed notch; the island opens by itself when a timer ends (sound + haptic)
- The hero is interactive: tap the time → timer (1 / 5 / 10 / 25 min, pause, cancel), tap the date → Calendar
- The unclear day-progress percentage is replaced by a **battery ring** (green + bolt while charging, rose when low; tap → Battery settings)
- **Pin** button keeps the island open
- Two-finger swipes: sideways switches pages and follows your fingers, up folds the island away
- Fix: the dock's scroll never fights island-level swipes

## [1.0.0]

First public release.

- The notch grows into a black island: smooth silhouette, aurora rim light, light that follows the cursor
- Home: hero clock, playback controls, day-progress ring
- Dock-style app row: scrolls, snaps, magnifies, running indicators, edit mode
- Clipboard history (opt-in, memory only)
- Settings: motion, size, delays, haptics, app list editor, launch at login
- Automatic update check with notification and one-click update
