# Design

Notchly's goal: feel like it shipped with the Mac. This page is the rulebook, and how it maps to the iPhone's Dynamic Island.

## What the Dynamic Island does, and what Notchly does with it

| Dynamic Island | Notchly |
| --- | --- |
| Compact state: wings beside the sensor, content hugging the outer ends | The closed notch grows wings for a timer, a charger plug-in or playing music: icon on the left, value on the right |
| Expanded state with a spring that overshoots; width leads, height follows | Width and height animate with separate springs (`Motion.width` / `Motion.height`) |
| Content blurs and scales while it changes | The `blurScale` transition on every swap (pages, timer states, hero) |
| Continuous (squircle) corners | Superellipse bottom corners in `IslandShape` |
| Pressing the island squishes it a little | The island's own surface scales to 0.988 while pressed |
| Alerts open the island by themselves, with a haptic | A finished timer opens it (sound + haptic); a charger flashes the wings |
| Swipe to dismiss | Two-finger swipe up folds it away; a sideways swipe follows your fingers between pages |
| Activity accent colours (timer orange, charging green) | `DS.amber`, `DS.green`; music uses the artwork's colour |
| Black, flush with the sensor | Pure black wherever it touches the notch, in every state |
| Long-press to expand | Hover to open (the Mac has no touch); the pin keeps it open |

Deliberately different: on the Mac the island hangs from the top edge instead of floating, so its silhouette has "ears" and shoulders that blend into the menu bar.

## Rules

- **Glass, like Control Center.** Frosted blur, a hairline specular edge, tiles (lighter glass) inside the glass. White content only; colour is for function (amber timer, green charging, artwork tint), never decoration. Pure black is available as the Obsidian surface.
- **The black never ends.** A glass island must not show a seam against the notch. `InkFade` keeps the top black and thins it out into the glass.
- **Concentric radii.** Island corner 38, inset 14, tile radius 24. Chips and buttons are capsules.
- **Everything is meaningful and reacts.** No decorative numbers (the old day percentage is gone), nothing that permanently duplicates the menu bar. Every element has a hover, a press and a result.
- **Motion.** Springs only. Opening overshoots a little, closing doesn't. Content staggers in after the shape. Reduce Motion gets plain fades.
- **Type.** SF Pro with monospaced digits for anything that counts.
- **Light.** One light source from above: highlights on top, shadows below. The cursor adds a soft highlight (`Sheen`).

## Tokens

`DS` in `NotchView.swift`: the palette (`blue`, `violet`, `rose`, `amber`, `green`) and `Springs.press`. `Metrics`: `wing` (compact wing width) and `headExtra` (how much wider than the notch the head is). `Motion`: the open and close springs.

## Dynamic Island data

What the numbers are based on: public documentation (✔) and widely published measurements or my own estimates (≈). I could not watch videos or measure a device, so ≈ values are the first thing to tune.

| Property | Dynamic Island (iPhone 14 Pro → 16 Pro) | Notchly |
| --- | --- | --- |
| Idle pill | ≈ 126 × 37 pt, 11 pt from the top | The hardware notch itself (≈ 190 × 32 pt) |
| Expanded height | ✔ up to 160 pt | `Defaults.minHeight` 244 (the Mac has more room) |
| Compact wings | ≈ 60 pt each side | `Metrics.wing` 66 |
| Minimal bubble | ≈ 37 pt circle | Notch height (32 pt) |
| Expanded corner radius | ≈ 44 pt (display radius ≈ 55 − 11 margin) | 38 pt, tiles 24 pt (38 − 14) |
| Open spring | ≈ response 0.4–0.55 s, damping 0.7–0.85 | `Motion.width/height` (response 0.42 / 0.52, damping 0.74 / 0.78) |
| Content change | blur + scale + fade, ≈ 0.2–0.3 s | `blurScale` transition |
| Alert | expands by itself for a few seconds, light haptic | timer end opens the island; charger flashes the wings |

## Glass, and what was learned from Liquid Glass on the web

Projects such as [glisse](https://github.com/0kzh/glisse) recreate iOS 26 Liquid Glass in the browser by combining blur and saturation, an edge refraction map, and a specular highlight on a bevelled rim. A Mac app can't read the pixels behind its window, so Notchly takes two routes:

- **Liquid Glass (macOS 26):** Apple's real material through `glassEffect`, used when the build was made with Xcode 26 and the Mac runs macOS 26.
- **Frosted (everything else):** a behind-window blur plus a contrast scrim, a soft Fresnel bevel just inside the edge, a hairline specular line, and `InkFade` to join the black notch.

## Edge light

The edge light is information, not decoration: music → the artwork's colour, timer → amber, charging → green, otherwise the wallpaper behind the notch (three colours from its top strip, matched left / centre / right). A bright wedge points at the cursor, the light breathes slowly and flashes on events. Settings → Smart edge light turns it neutral.
