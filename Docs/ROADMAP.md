# Notchly: engineering plan

Built from three inputs: the product report (competitors, iPhone behaviours, 40 ideas), the technical review of seven open questions, and what is actually in the code. Where they disagree, the code and Apple's documentation win. Product rules, in order of weight:

1. **Reliable first.** Nothing new ships on top of something that is broken.
2. **Fast when needed, invisible when idle.** An always-running app is judged by what it costs while it does nothing.
3. **Local, private, light.** No server, no account, the fewest permissions, asked for only when the feature is switched on.
4. **Useful at a glance.** Every animation communicates a state change; if it says nothing, remove it.

## Decisions after the technical review

| Topic | Decision |
| --- | --- |
| File preview | Use **`QLPreviewView`** (a normal NSView we own) inside the Shelf. `QLPreviewPanel` is a system singleton tied to the responder chain, which a non-activating panel does not provide; do not rely on it. Fallback: `qlmanage -p` |
| Calendar and Join | **EventKit** for events and a **separate link resolver**. `conferenceData` belongs to Google's API, not to EventKit. Parse `url`, then `location`, then `notes`; check the host exactly with `URLComponents` (a host must equal the domain or end with `.domain`; never `contains`); keep query and fragment; never log or store a Zoom `pwd`; unwrap only known redirect wrappers (such as Outlook Safe Links) and check the final host again |
| Calendar edge cases | Recurring events: query a date range and read each occurrence; skip cancelled; skip events the current user declined (a missing status is not "accepted"); tentative gets a label; all-day has no Join; floating events (no time zone) keep the local clock; no link means no Join button, only "open event" |
| Calendar permission | EventKit full access (macOS 14 API, reading needs full access) with `NSCalendarsFullAccessUsageDescription`. Asked only when the user switches the feature on, with a plain explanation (reads titles, times and links; stays on this Mac) |
| AirPods battery | No public API. A workaround exists: `system_profiler SPBluetoothDataType -json` reports left, right and case levels for some devices. **Experimental only**: a separate provider behind a switch, run off the main thread, at most once every 30 to 60 seconds and never while asleep, unknown shown as unknown. BLE headphones with the standard Battery Service (180F, 2A19) are the supported path. Prototype and measure on macOS 14, 15 and 26 before it enters the product |
| Shortcuts | `/usr/bin/shortcuts` is the engine: `list` to show, `run "<name>"` to run, input and output through files when needed. Arguments always as an array, never a shell string; read both pipes while the process runs; off the main thread; the list output has no promised format, so parse defensively; there is no reliable "waiting for input" signal, so show Running, Done, Failed. URL scheme only for simple runs. App Intents is for exposing Notchly's own actions, a different and later feature |
| Permissions | Feature-level and optional. Core features (timer, shelf, hover, hotkey) need none. Denying a permission must never break the app. Settings has one Permissions section |
| Energy | Targets are ours, not Apple's: closed island, nothing playing: about 0.1 to 0.3% CPU on average, memory under 80 MB, very few wakeups. Methods: events instead of polling, deadlines instead of per-second counting, timer tolerance, pause everything when the display sleeps, render only what is visible |
| Accessibility | Hover is never the only way in: a keyboard path for every action, VoiceOver labels and order, announcements only for important events (not every second), Reduce Motion and Reduce Transparency, no meaning carried by colour alone, never steal focus, and do not auto-close while VoiceOver is on |
| Signing and updates | Done in 1.7.0: stable self-signed identity, updater pins it. Next: SHA-256 file. For public distribution: Developer ID and notarization |

### Where I differ from the technical review's priority
It suggests QLPreviewView first, then the calendar, then performance. I put **performance and stability first**: an always-running app that wakes the CPU needlessly or locks up loses trust faster than a missing feature wins it. The hover monitor in particular (see E2) is the largest remaining idle cost.

## Foundations

### E1. Activity coordinator
Replace the fixed order in `activeKinds` with one place that decides what is shown.
- Types: `ActivityPriority { critical, high, normal, low }`, `Activity { id, kind, priority, startedAt, expiresAt? }`, and a pure `resolve(_:now:)` returning compact, bubble and hover-only lists.
- Rules: at most two visible; a critical activity interrupts, holds a few seconds and the old layout returns; low priority shows only while hovered; ties go to the most recent; a dismissed activity stays dismissed until it ends; a priority per kind in Settings.
- Done when: timer plus music shows timer compact and music as a bubble; the charger interrupts both and they return; nothing flickers when two events arrive together.
- Tests: unit tests of `resolve`.

### E2. Idle performance
- Done in 1.7.3: nothing polls while the display sleeps; `Scripts/perf.sh` measures CPU, memory and wakeups.
- **Hover without a global mouse monitor.** Today a global `mouseMoved` monitor wakes the app for every mouse move on the Mac (it returns early, but it still wakes). Replace it with a small transparent tracking panel over the notch (`NSTrackingArea`, enter and exit only), so moving the mouse anywhere else costs nothing. Must not cover clickable menu-bar items.
- Timers: one scheduler with tolerance; audio detection slow (2 s) until something plausible is playing; the wing waveform at 12 fps; no polling for a switched-off feature; timers by deadline.
- Measure every release: 10 minutes idle, idle with a timer, music with the island closed, island open, 30 minutes of sleep and wake, 60 minutes of normal use.

### E3. Tests in CI
A test target for pure logic, run by `swift test` in CI: coordinator, dock snapping and rubber band maths, reorder index maths, the updater's signature comparison, palette keys, the calendar link resolver. Extract those functions from views first.

## Releases

### 1.7.3 (this release)
Dock lock-up fix with a safety net and a switch, Control + Option + Space, sleep-aware polling, `perf.sh`.

### 1.8.0 Calm and control
1. E2: the hover tracking panel and the timer scheduler, measured with `perf.sh` before and after.
2. E1: the activity coordinator and per-kind priorities, with E3 tests.
3. Keyboard and VoiceOver: Escape closes, arrow keys change page, Return activates, labels and order, high-contrast variant, no auto-close while VoiceOver runs. (Keys need the panel to become key only in keyboard mode.)
4. Clipboard privacy centre: exclude apps (by the frontmost app at copy time), retention, pause capture, clear all, content hidden until the page is open.
- Done when: the idle budget is met; sleep and wake, full screen, two displays and a Mac without a notch are tested.

### 1.9.0 Useful
1. Shelf upgrade: `QLPreviewView` preview, `QLThumbnailGenerator` thumbnails, bookmarks so moved files survive, a cap of 50 items.
2. Calendar: next event, countdown, Join (see the decisions table).
3. Shortcuts launcher page.
4. Expanded Now Playing: large cover, seek, volume.

### 2.0.0 Personal
1. Theme presets (a small JSON file, import and export).
2. System glance: network rates, thermal state, Low Power Mode, shown only when something needs attention.
3. Bluetooth connect and disconnect moment; AirPods battery only if the prototype proves stable.
4. Per-display profiles and app-aware visibility.

## Release engineering (parallel)
Done: stable identity, identity pinned by the updater. Next: SHA-256 file with each release, a security policy in `SECURITY.md`. When going public: Developer ID, notarization (permissions need granting once more at that switch).

## Definition of done for every feature
Survives sleep and wake, full-screen apps, two displays, a Mac without a notch, Reduce Motion and Reduce Transparency; basic VoiceOver pass; the permission-denied path says what is missing and how to fix it; idle budget re-measured; changelog and README updated.

## Open questions
1. Official support floor: macOS 14 and up (needed for EventKit full access and Observation).
2. Free and open source only, or a paid tier later? This decides how early to invest in notarization.
3. Should the app dock stay on the home page by default, or become an optional card?


## Status (1.8.0)
Done: expanded player with seek and volume; clipboard privacy centre; browser page title and site; lighter idle polling; livelier wave and touch feel (`Docs/DESIGN_V2.md`).
Moved: the hover tracking panel stays an experiment, because a transparent window may not receive pointer events on every macOS version; it must be tried on real hardware before it replaces the global monitor. The activity coordinator (E1) and the test target (E3) are next, together with splitting the package into a library and the app so the logic can be tested.
