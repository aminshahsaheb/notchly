# Changelog

All notable changes to Notchly. Releases follow [Semantic Versioning](https://semver.org).

## [1.8.5]

- **Why the site badge never appeared:** inside a browser's AppleScript block the word `tab` means the class "tab", not the tab character, so the script that lists the tabs failed and Notchly never learned which page was playing. Fixed (the characters are now made outside the block). Settings has a button, "Test: which page is playing in my browser?", that says exactly what the lookup sees
- **Accessibility:** a new button, "Reset the Accessibility permission, then allow it again", clears Notchly's entry and asks again. After an update an entry that looks switched on can be stale, and that is why play, previous and next for other apps did nothing
- **Design lab** (Settings): ten sliders for the numbers that decide the look (edge glow, edge line, glass lip, halo, shadow, tile fill and border, the light sweep, how fast and how bouncy the island opens), live, with "Copy my values" and "Reset". The way to get the look exactly right without a new release for every guess
- **Smarter order of activities:** a timer that just finished first, then what you must know (camera or microphone in use, low battery), then the charger, then a running timer, then music. Before, a camera in use could be hidden behind a timer
- `Docs/MASTER_PLAN.md`: the plan reconciled with an outside review of the whole project

## [1.8.4]

- **The page's own badge.** When Chrome, Safari or another browser plays YouTube, SoundCloud, Spotify, Twitch, Netflix, Radio Javan and so on, the wings and the tile show a badge in that site's colour with a symbol (and the browser's small icon in the corner), and the edge light takes the site's colour. Needs the same "Show the page" permission. Nothing is fetched from the internet and no logos are copied
- **Play, previous and next for other apps:** the media key now has a proper timestamp and a short press, like the real key. Settings → Permissions has a new button, "Check what is allowed right now", that says in words whether Accessibility and the Automation permissions are in effect (a permission that looks switched on but is stale after an update shows up there)
- **The notch reaches out.** As the pointer nears a closed notch, black wings begin to grow out of it, more the closer you get, and the edge light traces them (the "Peek" setting controls it); then the island opens out of the same shape
- `Docs/LIVING_NOTCH.md`: how the notch becomes smart (sense, mood, expression)

## [1.8.3]

- **Fix: Safari showed up when nothing played in Safari, and held the slot while Chrome really played.** Safari's pages (like those of Mail, Notes and every other app with web content) play through WebKit's shared GPU process, which can keep a silent stream open. Sound alone is no longer enough for Safari: it must also keep the Mac awake while it plays, which a real video or song does. Chrome and the other Chromium browsers still count by sound alone
- When two apps seem to play, the one that also keeps the Mac awake wins, and what is shown is no longer kept just because it was there first

## [1.8.2]

- **Sound from a browser now shows up beside the notch.** The rule "an app only counts as playing while it holds a keep-awake assertion" was too strict: browsers do not always hold one while a tab plays. Now browsers count by sound alone (they close their audio stream when a tab is paused), an app is only required to hold the assertion once it has been seen holding it while playing, and an unreadable answer from the system means "unknown", never "nobody plays". Settings has a button that copies a report of what the detection sees, to settle any doubt in one paste
- **A visibly different edge.** The coloured outline is now a glass lip (a crisp white edge, brightest at the top) with a soft halo in the activity's colour glowing on the desktop beneath the island, and a band of light crosses the glass once when it opens (not with Reduce Motion)
- Bigger song title in the tile; the dock label is just "APPS" (hold an icon to reorder it, hover for the hint)

## [1.8.1]

- **Fixes the build of 1.8.0**, which never shipped: Settings had two helpers with the same name (`appName`). Everything listed under 1.8.0 is in this release
- **Calmer material** after a design review: the edge light is softer (less neon), the shadow lighter, the inner tiles a little quieter, the labels one point larger (10 pt), the page and player swap blurs less
- **Reduce Motion now covers everything:** entrances become a short fade, the parallax and the edge light's breathing stop, the wave holds still
- **Increase Contrast** is respected: tiles get a firmer border and fill
- Bigger controls: the previous and next buttons have a 36 pt hit area, the cover in the expanded player is 128 pt

## [1.8.0] (never shipped: the build failed, see 1.8.1)

- **Expanded player.** Click the title in the now-playing tile (Music or Spotify) and the home page becomes the iPhone's expanded state: a large cover, a seek bar you can drag to jump anywhere in the song, the controls, and the player's volume. The chevron, or leaving the island, folds it back
- **Clipboard privacy centre** (Settings): pause capturing; forget items after 15 minutes, 1 hour or 1 day; a list of apps whose copies are never kept (password managers are in it by default, add any running app); clear the history now. The history is still memory-only
- **Which page is playing in a browser.** When Chrome, Safari, Brave, Edge, Arc, Vivaldi or Chromium makes the sound, the tile shows the page's title and the site ("YouTube", "SoundCloud", "Radio Javan"...) instead of just the browser's name. A best guess (the active tab if it is a known media site, else the first such tab), and it needs the Automation permission for that browser, which the "Show the page" button asks for (never behind your back)
- **A livelier wave** (five bars that mix several rhythms, differ from song to song and settle flat when playback pauses) and **a more touchable feel**: the play and pause symbol morphs, buttons tap back on the trackpad, and the sliders have a thin thumb that swells into a glass lens while you hold it, with a tap at both ends
- **Less idle work:** the audio detection looks once a second (twice a second while something plays) instead of always twice, the polling timers have a tolerance so macOS can batch their wake-ups, and the wing waveform runs at 15 fps instead of 20

## [1.7.4]

- **The dock now really scrolls.** Root cause, found by following the symptoms (no chevrons, no fade at the edges, icons spilling out of the tile, two-finger swipes turning the page instead of scrolling the row, a mouse drag springing back): the row's visible window was as wide as the row itself, so macOS saw nothing to scroll. The window now has its real width (580), also for the Shelf and Clipboard rows. This is also why the edge fade, the arrows and the "fisheye" scaling never appeared before; they come alive now

## [1.7.3]

- **Fix: the dock could get stuck.** A press-and-hold that ended without the gesture being told (for example a press that was held and released without moving) left an icon "lifted" forever: the row stopped scrolling by drag and the icons stopped opening apps. A safety net now drops the icon the moment the mouse button is up, and the state is cleared whenever the dock disappears. New setting to switch the hold gesture off
- **Open and close the island with Control + Option + Space** (no permission needed; a setting turns it off). Opened this way it stays open until you press the shortcut again
- **Nothing polls while the display sleeps** (clipboard, battery, audio detection, system monitor)
- `Scripts/perf.sh` measures the idle cost (CPU, memory, wakeups)
- `Docs/ROADMAP.md` now includes the decisions after the technical review

## [1.7.2]

- **Reordering the dock works without Edit mode:** press and hold an icon for a third of a second (it lifts and you feel a tap), then drag it, exactly like on the iPhone. Moving before the hold is over still scrolls the row. In Edit mode a plain drag works as before. The click that ends a drag or a hold no longer opens the app, and the row does not scroll under a lifted icon
- `Docs/ROADMAP.md`: the engineering plan for the next releases

## [1.7.1]

- **Drag apps to reorder them in the dock.** Tap Edit, then drag an icon: it follows your cursor, the others slide out of its way, the row scrolls by itself when you reach an edge, and the order is saved when you let go. (Before, dragging only scrolled the row, which then snapped everything back.) In Edit mode the row no longer scrolls under a drag, two-finger scrolling still works

## [1.7.0]

- **One stable signing identity, so permissions survive updates.** Until now every build was signed ad hoc, so macOS treated each update as a different app and quietly dropped the Automation and Accessibility permissions you had granted (this is why the play and next buttons could stop working after an update). `Scripts/make-signing-cert.sh` creates a free self-signed certificate once and stores it as GitHub secrets; the release workflow signs with it (and falls back to the old ad hoc signature if it is not set up, so releases never break). You grant each permission once more after the first signed update, then never again
- **The updater checks who signed the update.** Once this copy carries a stable identity, an update is installed only if it carries the same one; a file that someone merely uploaded to the release cannot pass without the private key
- **Low battery moment:** at 20% and at 10%, while unplugged, a red battery and the percentage appear beside the notch and the edge light turns red for a few seconds (turn it off in Settings)
- **The cover opens the app that is playing** (Music, Spotify, or the browser or player behind a system audio source)
- **AirDrop button on the Shelf:** drop files on the notch, then send them all with one tap
- The Shelf row is cut exactly at its tile, like the dock's

## [1.6.3]

- **The play, previous and next buttons no longer fail silently.** They need a permission (Automation for Music and Spotify, Accessibility for other apps' media keys) and, when macOS had refused it, they simply did nothing. Notchly now asks properly the first time, and when a permission is missing the hero tile says which one and opens the right System Settings page when tapped. New **Permissions** section in Settings with a button for each
- The play/pause icon flips immediately when you press it (the app's own notification then confirms)
- **Reduce transparency** (Accessibility settings) now turns the glass into the opaque Obsidian surface

## [1.6.2]

- Fixes the build of 1.6.1, which never shipped (`IOPMCopyAssertionsByProcess` was not visible to the compiler; it is now looked up at run time, and if macOS does not offer it the island falls back to going by sound alone). Everything listed under 1.6.1 is in this release

## [1.6.1] (never shipped: the build failed, see 1.6.2)

- **No more ghost of the Apps page on the Timer page.** The dock row was not cut at its tile's edges, so its far end (Calculator, Books, +) spilled out of the tile, and when the page slid away it was still visible on the next one. The row is now cut exactly at the tile (with the soft fade there), and every page is cut at its own edges
- **A paused video no longer keeps the notch lit.** An open audio stream is not the same as playing (many players keep it open, silent, while paused). An app now counts as playing only while it makes sound *and* holds a "keep the Mac awake" assertion, which players hold while playing and release when paused
- **Hide an app from the notch:** an eye button on the hero tile (shown for apps other than Music and Spotify), and a button in Settings to show hidden apps again

## [1.6.0]

- **Anything that makes sound shows up beside the notch,** not only Apple Music and Spotify: a browser tab, a video player, a call. The app's icon and a live waveform appear on the notch's wings, the hero tile names the app, and the buttons drive it with the media keys. (macOS gives third-party apps no song title or artwork for other apps, so those two stay exclusive to Music and Spotify.) Found through CoreAudio, no permission needed, macOS 14.2 or newer
- **Page icons no longer leave the old page hanging over the new one.** A page that had not been built yet used to appear in the middle of the slide animation, in place, while the old page slid away. Pages are now built off screen first (neighbours right after the island opens) and slide in from the side
- **The dock follows the swipe's own physics.** When the fingers lift, the speed of the swipe decides where the row comes to rest and one spring carries it there; the system's inertia glide is ignored, so there is no glide followed by a snap. Holding the fingers still no longer snaps the row

## [1.5.0]

The smoothness release. Every change below comes from reading the code for what it costs per frame.

- **Scrolling the dock is cheap now.** Each app icon, name and reflection used to be looked up from the system again on every scroll event (a dozen lookups per frame). They are looked up once, at launch (`AppCatalog`), and the reflection is a small pre-drawn bitmap
- **A page swipe redraws the pages and nothing else.** The pager's position lives in its own object (`PagerModel`); before, every swipe event re-rendered the entire island
- **Pages stay alive once built.** Swiping back no longer rebuilds a page or replays its entrance (the content used to fade in while the page was already sliding). Only the page showing when the island opens plays the entrance
- **Directional lock for two-finger swipes** (dock and pages): nothing moves until the fingers have clearly chosen a direction, so a sideways swipe that starts with a small wobble is no longer read as a vertical one. "Natural scrolling" off is handled too
- **The edge light no longer re-draws its blur every frame.** The blurred layers are static now (only their opacity breathes), the cursor highlight is a crisp line, and the flash layer exists only while it is visible
- **Faster entrance.** The whole open choreography now settles in about half the time (the dock icons used to start popping almost half a second late)
- **One shadow instead of two** on the island, no blend-mode group for the cursor highlight
- **The charging alert is instant:** it listens to power notifications instead of a 2 s poll, then refreshes once more for the charger's wattage
- The playback bar glides between its updates instead of stepping
- Mouse-move and file-drag handlers return early when the cursor is nowhere near the notch (they run for every move and every drag on the Mac)

## [1.4.0]

- **Scrolling rebuilt at the root:** the panel itself routes every scroll event to the innermost scroller under the pointer (no dependence on SwiftUI hit-testing or event monitors), with a global fallback. Nested scrolling follows Apple's rules: a horizontal row only takes horizontal swipes, and a swipe that starts pushing past its end goes to the island
- **Pages are a real pager:** all pages sit side by side and slide with your fingers; the next page slides in beside the current one, rubber band at the ends, snap to the nearest page, a flick moves one page. Adding a page is one enum case and one line
- **Charging alert redesigned:** a battery that fills with green liquid, the percentage, the charger's wattage
- **Privacy indicators:** microphone (orange) and camera (green) in use, beside the notch
- README: a real preview image

## [1.3.0]

- **Smart edge light:** colour follows what is happening (music artwork, amber timer, green charging, otherwise the wallpaper behind the notch); a highlight follows the cursor; the light breathes and flashes on events. Settings → Smart edge light
- **Scrolling rebuilt:** scroll events are received through AppKit hit-testing (works while the panel is not the key window), the dock has wide spacing so there is always something to scroll, chevron buttons, click-and-drag, snapping and elastic edges. Two-finger sideways swipes switch pages, up folds the island
- **Liquid Glass surface:** the real macOS 26 material (when built with Xcode 26 and run on macOS 26); Frosted gets a Fresnel bevel and a contrast scrim
- **Shelf page:** drop files on the notch, drag them out later; dragging a file near the notch opens it
- **System page** (optional): CPU, memory, network
- **Pages are personal:** Settings → Pages switches each one on or off; the head adapts
- Two live activities at once: the second splits off as a bubble beside the wings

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
