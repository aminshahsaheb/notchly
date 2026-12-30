# Notchly: the plan after the outside review

An outside reviewer read the whole history and the source. This is what holds up, what I change, and the order of work. The diagnosis we share: the missing thing is not more features, it is **coherence**: one brain for behaviour, one system for look and motion, and honest information.

## Claims checked against the code
| Review says | Verdict |
| --- | --- |
| A global mouse monitor wakes the app on every mouse move | True. The fix needs an experiment (below) |
| Activities have a fixed order and no queue | True. 1.8.5 orders them by importance; a coordinator comes next |
| Liquid Glass is used, `GlassEffectContainer` is not | True |
| The wave is computed, not measured | True, and said so in the app's docs |
| The browser tab is a guess | True. A real provider is Phase 4 |
| Media keys are not tab control | True. Also needs a working Accessibility entry (1.8.5 has a reset button) |
| No test target, CI only builds | True |
| Two shadows can bring the neon back | Possible. The halo is now a slider in the design lab: decide by eye |

## Adjustments to the review
- "Pause all new features" for two releases: agreed. Calendar, Shortcuts, Bluetooth and a bigger clipboard wait.
- Its numbers (shadow, border, radii, springs) are starting points. We choose them in the design lab on the real screen, not from a document.
- A transparent hover panel must not be adopted before it is proven to receive events; a saving that breaks hover is worse than the cost.

## Order of work
**1. Look, tuned live (now).** Use Settings → Design lab, send the values, they become the defaults. Acceptance: you like it on a light and a dark wallpaper.

**2. One brain.** `ActivityCoordinator` with `Activity {id, kind, priority, startedAt, expiresAt, source}` and a pure `resolve` returning primary, secondary and queued; privacy stays visible until it ends. A state machine: Idle, Peek, Compact, Expanded, Alert, Dragging. Acceptance: timer + music + camera + charger + low battery behave predictably; unit-tested.

**3. One system for shape and motion.** `LayoutMetrics` (compact, standard, expanded sizes), `MotionTokens` (peek 120 to 160 ms, open 380 to 420 ms, close 240 to 280 ms and no bounce, wings 280 to 340 ms, page 180 to 220 ms, alert about 300 ms), `GlassEffectContainer` so the wing and the bubble merge and separate like liquid. Haptics only for actions, never for hover.

**4. Browser media that is true.** A provider per browser that asks the page itself (JavaScript through Apple events, only if the user switches on "Allow JavaScript from Apple Events"): which tab is really playing, title, artist, artwork, position, play, pause, next, previous. Without it: today's best guess and the media keys, and no button that pretends to control what it cannot. Favicons only if the user opts in (a request reveals the site to the network).

**5. Real wave, opt-in.** A Core Audio tap on the playing process, level only, nothing stored, closed when playback ends; asks for the system audio permission only when switched on.

**6. Engineering.** Split into a library and the app, add tests and `swift test` in CI (activity rules, scroll snapping, reorder maths, calendar links), measure idle cost in five states with `Scripts/perf.sh` (closed and quiet, closed with music, open, dragging, sleep and wake), SHA-256 for updates, a notarized DMG once there is a Developer ID.

## Risks
- Every change is compiled only in CI and seen only on your Mac: keep releases small and test one thing each.
- Permissions are tied to the signature; a change of signing identity makes old entries stale.
