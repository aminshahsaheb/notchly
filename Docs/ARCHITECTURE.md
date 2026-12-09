# Architecture

Notchly is ~1,800 lines of Swift with no dependencies. This page explains how it fits together and the few decisions that are easy to break.

```
Sources/Notchly
├─ App.swift             Entry point, menu-bar item, Defaults (single source of truth for settings)
├─ NotchController.swift The window: panel, geometry, hover logic, open/close
├─ NotchView.swift       All SwiftUI: island shape, light, surfaces, dock, clipboard
├─ Scroller.swift        Custom horizontal scroller (snapping, bounce, wheel, drag, fisheye)
├─ Activities.swift      Compact "wings", now-playing hero, idle clock, timer page
├─ NowPlaying.swift      Music / Spotify: metadata, artwork, position, commands
├─ Modules.swift         Shelf, System monitor, wallpaper-aware edge-light palette
├─ Services.swift        Clipboard history, media keys, running apps, battery, timer
├─ Updater.swift         GitHub Releases check, notification, in-place update
├─ SettingsView.swift    Settings window
└─ Config.swift          The GitHub repo (set by Scripts/configure.sh)
```

## How it works

**One transparent panel.** `NotchPanel` is a borderless, non-activating `NSPanel` pinned to the top of the notched screen. It never steals keyboard focus, ignores the mouse while closed (clicks pass through to whatever is underneath) and accepts them while open.

**Event-driven hover.** No polling and no tracking views: a global and a local `mouseMoved` monitor compare the cursor with a few rectangles. Opening/closing goes through one scheduler (`want(_:)`) so a flicker of the cursor can't make it stutter. While closed, the cursor's distance to the notch drives a 0…1 `glow` that lights the notch outline.

**One silhouette.** `IslandShape` is a single animatable `Path` parameterized by `t` (0 = the hardware notch, 1 = fully open): head, S-curved shoulders, body, hanging belly. Because it is one shape, the island reads as the notch growing, not a window appearing. Fill, clip, shadow and the aurora rim light all use the same shape.

**Design system.** `DS` holds the palette. Spacing, radii and springs are shared, so every surface feels related.

**Live activities (the Dynamic Island's compact state).** `IslandShape` has a second animatable parameter `c`: it grows wings beside the closed notch and merges them back into the head as the island opens, so compact → expanded is one continuous morph. `TimerModel` keeps running while the island is closed; the wings show it, and when it ends the controller opens the island (sound + haptic). Plugging in a charger flashes the wings for a few seconds.

**Swipes.** `NotchController.islandScroll` turns two-finger scrolls on the island into gestures: sideways follows your fingers (`pageDrag`) and commits a page change past a threshold; up closes. Rows that scroll by themselves register their frame in `ScrollEngine.zones`, which the gesture code ignores, so the dock and the island never fight over an event.

**Scrolling.** `ScrollCatcher` is a transparent AppKit view that only answers scroll events (its `hitTest` checks `NSApp.currentEvent`), so AppKit itself decides which scroller is under the pointer, even while the panel is not the key window. Rows that can't use an event hand it to the island, which turns it into a page swipe.

**Smart edge light.** `RimLight` is an angular gradient whose colours come from `RimPalette` (timer, charging, music artwork, or `WallpaperPalette`: three colours sampled from the top strip of the desktop picture). A bright wedge points at the cursor, the light breathes, and `NotchState.pulseAt` makes it flash.

**Scroll routing and the pager.** `NotchPanel.sendEvent` offers every scroll event to the registered `ScrollCatchView`s under the pointer, innermost first, so a scrolling row beats the island behind it and nothing depends on SwiftUI hit-testing. A row that can't use an event (everything fits, a vertical swipe, a swipe past its end) returns false and the island's pager takes it. `PagerView` lays the pages side by side by `NotchState.pageProgress`; a finger swipe changes that number directly and `NotchState.select(_:)` animates it.

**Scroller.** SwiftUI's `ScrollView` can't snap to items, accept vertical swipes on a horizontal row, or work reliably inside a non-key panel. `ScrollEngine` listens to scroll events itself, snaps to the nearest icon with a spring, bounces at the edges and supports click-and-drag.

**Updater.** `GET /releases/latest` → compare `tag_name` with `CFBundleShortVersionString` → notify once per version → on request, download `Notchly.zip`, unzip with `ditto`, and hand off to a small shell script that waits for the app to quit, swaps the bundle and relaunches.

**Glass and the black notch.** The hardware notch is black, so a glass island needs a seamless join. `NotchRoot` stacks pure black, then (fading in with the island's height) a real behind-window blur (`VisualEffect`), a contrast scrim and `InkFade`: black under the notch that dissolves through an eased gradient into the glass, plus a soft elliptical drop of ink under the camera. There is no edge where the black ends; it just thins out. While closed (and in the compact wings) the island is pure black.

**Morph.** Width and height progress are separate animated values (`IslandShape.w`, `.t`) with separate springs, so opening stretches sideways first and then drops, like the Dynamic Island. The bottom corners are superellipses (continuous corners).

**Now playing.** Music and Spotify broadcast distributed notifications on every change (no permission needed): title, artist, album, state, duration. Artwork, the playback position (polled only while the island is open) and the transport commands use `osascript`, off the main thread; if Automation is declined, commands fall back to the media keys.

## Decisions that are easy to break

- **Window level.** `isFloatingPanel = true` *resets* the window level, so it must be set **before** `level = .mainMenu + 3`. Otherwise the panel sits under the menu bar: menu text draws over it and clicks in the top strip are swallowed.
- **First click.** The panel is never active, so `NotchHostingView.acceptsFirstMouse` returns `true`; without it the first click is eaten and buttons seem dead.
- **Minimum size.** The layout needs at least `Defaults.minWidth × minHeight`; smaller saved sizes are ignored so content can never be cut off.
- **Closed means invisible.** On a notched Mac nothing is drawn while closed — the hardware notch is already black. Drawing anything extra shows up as a halo.

## Releases

`Scripts/release.sh X.Y.Z` tags the repo; `.github/workflows/release.yml` builds a universal binary, packages `Notchly.zip` (stable name, used by the installer and updater) and a `.dmg`, and publishes it as the latest release.


## Performance rules

The island is redrawn while you scroll, swipe and hover, so these rules keep it smooth:

1. **Observe as little as possible.** A view that observes a model re-renders on every change of it. Fast-changing values (the pager position, the cursor) live in their own small objects (`PagerModel`, `SheenModel`, `ScrollEngine`) so only the views that need them redraw. Views inside the scrolling row read the engine through an environment *reference* (`\.scrollEngine`), not as an observed object.
2. **Never look things up inside `body`.** Icons, names and other system lookups go through a cache (`AppCatalog`). `body` can run a hundred times a second while scrolling.
3. **Blurs and shadows are the expensive part.** Each one is an offscreen pass. Keep their content static (animate opacity or position, never the blurred content), use one shadow where one will do, and avoid blend modes that force a group.
4. **Pages are built once per open and kept.** Only the page showing at open plays its entrance; pages that arrive by a swipe or a tab tap are simply there.
5. **Do nothing when nothing is near.** Global mouse and drag monitors return before touching anything when the cursor is far from the notch.
6. **Events, not polling,** wherever the system offers a notification (power, running apps, media apps).
