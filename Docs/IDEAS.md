# Ideas

Things in the spirit of the charging alert (a short, beautiful, useful moment beside the notch), and what each needs. ✔ = public API, no permission; 🔐 = asks the user once.

| Idea | What it would show | Needs |
| --- | --- | --- |
| ✔ Done: charging | a battery that fills, the %, the charger's watts | IOKit power sources |
| ✔ Done: camera / microphone in use | a green or orange icon | CoreMediaIO, CoreAudio |
| ✔ Low battery | the battery turning rose at 20% and 10%, once | IOKit (already read) |
| ✔ Display connected | the screen's name and a small glyph | `NSScreen` notifications |
| ✔ Volume | a bar that fills as you change the volume | CoreAudio property listener |
| ✔ Drive ejected safely, disk almost full | a drive icon with a tick | `NSWorkspace` volume notifications |
| ✔ Download finished | a file icon and "Done" | watching the Downloads folder |
| ✔ Screenshot taken | its thumbnail, draggable straight out | watching the screenshots folder |
| ✔ Shortcuts | one button per Shortcut | the `shortcuts` command, no permission |
| ✔ Pomodoro | focus and break cycles on top of the timer | built on `TimerModel` |
| 🔐 Next calendar event | title, time, "in 12 min" | EventKit |
| 🔐 Reminders due | the next one, tick to complete | EventKit |
| 🔐 AirPods / Bluetooth connected | name and icon | IOBluetooth (Bluetooth permission) |
| 🔐 Wi-Fi joined | network name | CoreWLAN + Location permission |

The rule for any of them: it is a moment (it appears, it is gorgeous, it goes) or a tool you reach for, never a permanent duplicate of something the menu bar already shows.
