# Notchly design v2: one living surface

## What "alive" means here
A thing feels alive when it **responds** (it moves under your hand), **breathes** (it is never completely frozen while it has something to say, and completely still when it does not), **remembers** (state carries over: a song, a timer, where you were) and **adapts** (colour, material and motion follow the music, the wallpaper, the display and the user's accessibility settings). Alive is not "animated all the time": an idle island must be still and cost nothing.

## The material (what the glass research taught us)
Real Liquid Glass is three things, not one: a **blur** of what is behind, **refraction at the edge** (the rim bends the background like a lens), and a **specular highlight that moves** with the light or the pointer. Mere blur plus tint is "glassmorphism".
- On macOS 26 the system provides all three through `glassEffect` (and `GlassEffectContainer` to let nearby shapes merge and separate like liquid). We use that for the island's liquid surface and for interactive controls.
- We do **not** ship a custom Metal refraction shader: Xcode 26 no longer bundles the Metal toolchain, so a `.metal` file can break a SwiftPM build, and the system glass is faster and consistent with the rest of macOS.
- Our own contribution is the moving light: the rim highlight that points at the cursor, and the colour that comes from the artwork. Keep both subtle; the glass is the star.
- Do not stack glass on glass. The island is the glass; tiles inside it are flat plates (white at 8 to 10 percent with a hairline border); only small interactive things (the slider thumb while held) become glass lenses.
- Fallbacks: macOS 14 and 15 use the frosted material; "Reduce transparency" gives the opaque Obsidian surface.

## States
| State | Surface | Light | Motion | Touch |
| --- | --- | --- | --- | --- |
| Idle (closed, nothing happening) | Only the hardware notch | None; a faint glow when the pointer nears | None. No timers, no rendering | none |
| Activity (wings) | Black wings that grow out of the notch | Rim in the activity's colour | Waveform at 15 fps, only while sound plays | none (hover opens) |
| Alert (charging, low battery, camera or mic) | Wings plus a bubble | Rim flashes once, decays | One spring in, one out | a tap when it arrives |
| Open (peek, hover) | The island | Cursor-following highlight | Open spring, content staggered within 0.2 s | a tap on page change |
| Expanded (player) | The island, content swapped | Accent from the artwork | Blur-scale swap | ticks at slider ends, lens thumb |
| Dragging (reorder, shelf drop) | The item lifts (scale 1.12, shadow) | none | Neighbours slide with a spring | a tap when it lifts and at every slot |

## Geometry and type
- 8 pt grid. Concentric corners: an inner radius is the outer radius minus the padding between them (island body 34 to 38, tiles 22, inner chips 11 to 14).
- Type: SF Pro. Title 17 semibold, secondary 12 to 13 medium, captions 10 to 11, numbers monospaced, small capitals labels with tracking.
- Text on a coloured tile must keep contrast: clamp the accent's brightness and never put white text on a very light accent.

## Motion rules
1. Every animation communicates a state change. If it says nothing, remove it.
2. Springs only, interruptible, with the same few tokens: open 0.38 s, settle 0.46 s, content 0.42 s, press 0.2 s.
3. Nothing moves while it cannot be seen (closed island, hidden pages, a sleeping display).
4. Reduce Motion replaces springs with short fades.

## Touch
Every control gives back: it scales a little under the finger, a symbol that changes does so with a morph, a slider thumb swells while held, and the trackpad ticks at moments that matter (lift, end stops, page change, alerts), never on plain hover. All of it is switched off by the Haptics setting.

## The wave
The bars are a drawn imitation, not the real signal. They look like music (several unrelated rhythms per bar, a slow phrase that lifts them together, a different pattern per song) and settle flat when playback pauses. A real, signal-driven wave needs the permission to record system audio, a heavier permission than the rest of the app asks for; it can be an opt-in later.

## Adapting to the environment
- Colour from the artwork (playing), the timer, the charger, or else the wallpaper.
- Light and dark wallpapers: raise the scrim behind text when the area behind is very bright.
- Displays: a Mac without a notch gets a centred pill at the top; each display can have its own profile.
- Full-screen video: hide or shrink (app-aware visibility, planned).

## What is in this release and what comes next
In 1.8.0: the expanded player, the lens-thumb slider, the livelier wave, the symbol morph and trackpad taps, the page title and site for browsers.
Next, in order: (1) merge and separate of the wing and the bubble with `GlassEffectContainer`; (2) the highlight that tracks the pointer on controls; (3) an adaptive scrim for bright wallpapers; (4) the per-display profiles.

## Questions for the owner
1. Should the island always be dark glass, or follow light mode on a light wallpaper?
2. Is a small fixed set of accent colours for non-music activities better than deriving everything from the wallpaper?
3. Should hovering a wing open the whole island (today) or only the matching expanded view (iPhone-like)?


## Review round 1 (an outside design review of the screenshots and the source)
Applied: softer rim glow, shadow and tiles; 10 pt labels; a smaller blur and scale in swaps; Reduce Motion everywhere; Increase Contrast (`colorSchemeContrast`); 36 pt hit areas for the media buttons; a 128 pt cover.
Not applied, on purpose: renumbering the whole layout to a strict 8 pt grid (island 624 by 248, dock pitch 80, system cards 176 by 120). The numbers are hard-wired in several places (scroller widths, reorder maths, panel size) and the gain is small; it is better done as one careful pass with measurements. Also not applied: the "Island 38, inset 14, tile 24" radii stay, because they are concentric and match the hardware notch.
Corrected: the review proposed `@Environment(\.accessibilityContrast)`, which does not exist in SwiftUI; the right key is `\.colorSchemeContrast`.
