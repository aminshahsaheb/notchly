# Notchly: engineering plan

This turns the product report (competitors, iPhone behaviours, 40 ideas) into work that can be built, tested and shipped by one developer. Product rules, in order of weight:

1. **Useful at a glance.** Show the thing that matters without opening anything.
2. **Fast when needed, invisible when idle.** Cheap when nothing is happening.
3. **Local, private, light.** No server, no account, the fewest permissions possible.
4. **Every animation communicates a state change.** If it says nothing, remove it.

## Corrections to the product report

The report is a good compass but a few technical claims do not match what we know or have in the code:

| Report says | What is actually true here |
| --- | --- |
| Shortcuts integration means AppIntents | We want to **run the user's existing Shortcuts** from the island: `shortcuts list` and `shortcuts run "<name>"` (a command-line tool, no permission of its own). Exposing our own App Intents is a different, much smaller feature |
| A global hotkey may need Input Monitoring | Carbon `RegisterEventHotKey` needs **no permission** |
| Full-screen detection needs Accessibility | The window list gives bounds and owner without Screen Recording (only window *names* need it). The island already appears above full-screen apps |
| Bluetooth battery for compatible devices | There is **no public API for AirPods battery**. Only connect and disconnect events are realistic (Bluetooth permission). Battery is dropped from the plan |
| Quick Look in the Shelf | `QLPreviewPanel` needs a key window, which our non-activating panel is not. Use `QLThumbnailGenerator` for thumbnails and `qlmanage -p` for a full preview; to be tested |
| Signing and update integrity are missing | Done in 1.7.0: one stable signing identity, and the updater installs an update only if it carries the same identity. A SHA-256 file is a small extra, notarization needs a Developer ID |
| Clipboard needs privacy work | Partly done: concealed and transient pasteboard types are already skipped. Missing: exclude apps, retention, pause, clear all |
| Camera and microphone through AVCaptureDevice | We use CoreMediaIO and CoreAudio already; no change needed |

## Foundations (needed by everything else)

### E1. Activity coordinator
Today `activeKinds` is a fixed order. Replace it with one place that decides what is shown.
- Types: `ActivityPriority { critical, high, normal, low }`, `Activity { id, kind, priority, expiresAt?, startedAt }`, and a pure function `resolve(_ activities: [Activity], now: Date) -> Placement` returning *compact*, *bubble*, and *hoverOnly* lists.
- Rules: at most two visible (one compact, one bubble); a critical activity interrupts, holds for a few seconds and the previous layout returns; low priority shows only while the island is hovered; ties go to the most recent; a user-dismissed activity stays dismissed until it ends.
- Settings: a priority per kind (timer, music, charging, low battery, privacy, calendar).
- Acceptance: with timer and music playing, the timer is compact and music is a bubble; plugging in the charger interrupts both and then restores them; nothing flickers when two events arrive in the same second.
- Tests: unit tests of `resolve` (no UI).

### E2. Idle performance budget
- Budget (closed island, nothing playing): average CPU below 0.3% over 10 minutes, fewer than 2 wakeups per second, memory below 80 MB. Open island: no dropped frames on an M-series Mac.
- Timers today: clipboard 0.6 s, privacy 2 s, audio detection 0.5 s, battery 5 s (plus power notifications), system monitor 1 s (only while its page is open), timer 0.25 s (only while a timer runs), wing waveform 20 fps (only while sound plays), edge light 24 fps (only while the island is open or hovered).
- Work: one scheduler with timer tolerance; pause everything while the display sleeps; poll the audio detection slowly (2 s) until something is plausibly playing; the wing waveform at 12 fps; no polling for a feature that is switched off.
- Tooling: `Scripts/perf.sh` (samples `ps` and `top` for a given time and prints a summary), `os_signpost` around open and close, and an Instruments "Animation Hitches" checklist.

### E3. Tests in CI
Add a test target for the pure logic and run `swift test` in CI: coordinator, dock snapping and rubber band maths, reorder index maths, the updater's signature comparison, palette keys. Extract those functions from views first.

## Releases

### 1.8.0 Calm and control
1. E1 activity coordinator and per-kind priorities.
2. E2 performance pass and E3 tests.
3. **Global hotkey and keyboard navigation:** open and close with a key, left and right for pages, Escape to close, Return to activate; VoiceOver labels and order; a high-contrast variant. No permission.
4. **Clipboard privacy centre:** exclude apps (by the frontmost app's bundle id at copy time), retention (1 hour, 1 day, 7 days, off), pause capture (menu and hotkey), clear all, content hidden until the page is open.
- Done when: idle budget met, sleep/wake and full screen tested, two displays tested, a Mac without a notch tested.

### 1.9.0 Useful
1. **Calendar: next event and Join.** EventKit full access (macOS 14 API), observe store changes, next event within 12 hours, a wing from 10 minutes before, a Join button from links in the event (Zoom, Meet, Teams, Webex). Permission: Calendars.
2. **Shortcuts launcher page.** `shortcuts list` cached and refreshed when the page opens, favourites, `shortcuts run` off the main thread with a result chip.
3. **Shelf upgrade.** Thumbnails with `QLThumbnailGenerator`, full preview with `qlmanage -p`, items kept as bookmarks so moved files survive, a cap of 50 items, missing files removed.
4. **Expanded Now Playing.** The iPhone's expanded state: large cover, seek slider (Apple script `set player position`), volume, output.

### 2.0.0 Personal
1. Theme presets: a small JSON file, import and export.
2. System glance: network rates (`getifaddrs`), thermal state, Low Power Mode; shown only when something needs attention.
3. Bluetooth connect and disconnect moment (IOBluetooth notifications; Bluetooth permission). No battery.
4. Per-display profiles and app-aware visibility (hide in chosen apps).

## Release engineering (parallel track)
- Done: stable self-signed identity, identity pinned by the updater.
- Next: publish a SHA-256 file with every release; a short security policy in `SECURITY.md`.
- When distributing publicly: Apple Developer ID and notarization. Permissions will need granting once more at that switch.

## Definition of done for every feature
Works across sleep and wake, full-screen apps, two displays, a Mac without a notch, Reduce Motion and Reduce Transparency; basic VoiceOver pass; the permission-denied path shows a clear message and a way to fix it; idle budget re-measured; changelog and README updated.

## Open questions
1. Which Mac and macOS versions to officially support (14 and up today)?
2. Free and open source only, or an optional paid tier later (themes, extra pages)? This decides how much to invest in notarization early.
3. Should the app dock stay on the home page by default, or become an optional card?
