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
