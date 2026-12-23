# The living notch

The notch is the heart of Notchly. This is how it becomes smart: it **senses** what is going on, settles on a **mood**, and **expresses** that mood through shape, colour, motion and light, and nothing else. One rule governs all of it: an idle notch is still and costs nothing; it only moves when it has something to say.

## 1. Senses (what it can know, cheaply and without new permissions)
| Sense | Source | Cost |
| --- | --- | --- |
| Where the pointer is and how fast it comes | the existing mouse monitor (distance to the notch, speed) | none extra |
| Something is playing, and what | now playing, audio detection, browser page | already running |
| A timer is running or finished | the timer model | already running |
| Power: charger, level, Low Power Mode, thermal state | IOKit notification, `ProcessInfo` | event driven |
| The user is away | `CGEventSource.secondsSinceLastEventType` (idle time; no permission) | read on demand |
| The time of day | the clock | none |
| The wallpaper's colour and brightness near the notch | `WallpaperPalette` (colour today, brightness next) | once per change |
| The display: notch or not, external, full-screen app in front | `NSScreen`, window list | on change |
| Accessibility settings | environment values | none |

## 2. Moods (one at a time, by priority)
1. **Asleep:** the display sleeps or the Mac has been idle for a long while. Nothing animates, nothing polls.
2. **Calm:** nothing is happening. Only the hardware notch; no light.
3. **Curious:** the pointer is approaching. Black wings begin to reach out of the notch (done in 1.8.4), the edge light traces them, more the closer the pointer is.
4. **Attentive:** the island is open. Cursor-following highlight, the content staggers in.
5. **Engaged:** music or a timer is running with the island closed. Wings in the activity's colour, a slow breathing of the edge light, a wave that moves.
6. **Alert:** charging, low battery, camera or microphone. One decisive reaction (a flash that decays, a change of rhythm), then back to Engaged or Calm. Critical alerts are sharp and quick, positive ones soft and slow.
7. **Celebrating:** a timer finished. A single burst of light and a gentle bounce of the wings, then it settles.

## 3. Expression (the only channels the mood may use)
- **Shape:** wing reach (`c`), ear tension, a small overshoot when something arrives (squash and stretch), the bottom radius. Each activity can have its own personality: charging swells upward like a liquid level, low battery contracts and holds, music is steady.
- **Colour:** the edge and the halo take the activity's colour (artwork, site badge, timer amber, charger green, alert red), else the wallpaper's. At night they warm and dim a little. On a bright wallpaper the scrim behind text rises and the glow falls so legibility never suffers.
- **Motion:** every mood has its own spring (calm slow and long, alert short and firm) and its own breathing rate; Reduce Motion replaces all of it with fades.
- **Light:** the specular band when the island opens, the highlight that follows the pointer, the glass lip on the edge.
- **Haptics:** one tick at moments that matter (lift, end stop, alert), never on hover.
- **Sound:** none by default.

## 4. Adapting to the environment
| Situation | Behaviour |
| --- | --- |
| Bright wallpaper | stronger scrim, softer glow |
| Dark wallpaper | the full glow |
| Night | warmer, dimmer edge |
| Low Power Mode or serious thermal state | no breathing, no sweep, the wave stops |
| Reduce Motion or Reduce Transparency | fades only; opaque surface |
| A Mac without a notch or an external display | a pill centred at the top, same language |
| A full-screen app (video, game) | the notch stays out of the way (hidden or minimal) |
| The user is away | everything calms; the Mac sleeps in peace |

## 5. How to build it
- One `MoodModel` is the single source of truth. It derives the current mood from the models that already exist (nothing new polls).
- A pure function `express(mood, context) -> Expression` returns the numbers (wing reach, tension, glow, breathing rate, spring, colour). It has no views in it, so it can be tested.
- `NotchRoot` reads the `Expression` and nothing else; today those decisions are spread over several places.
- Every reaction has a budget: it may only run while visible, and the idle cost measured by `Scripts/perf.sh` must not rise.

## 6. Order
- **Done (1.8.4):** the anticipation (wings reaching toward the pointer); earlier: edge light by activity, halo, opening sweep.
- **Next:** `MoodModel` and `express`, breathing by activity, scrim by wallpaper brightness, night warmth, calm during Low Power Mode and when away.
- **Then:** squash and stretch when an activity arrives, a personality for each activity's shape, the celebration for a finished timer, full-screen awareness, the pill for Macs without a notch.
