# Ledge

A small macOS utility that lives in your MacBook's notch. Hover over the notch and it opens into a panel; move away and it tucks back in.

## Features

- **Home**: clock and date, a countdown to your next event, your next few calendar events, and this week at a glance.
- **Now Playing**: artwork, track, progress and play/pause/skip for Apple Music or Spotify.
- **Timer & Clipboard**: one-tap 1/5/10/25-minute timers (pause, +1 min, reset) and the last 10 pieces of text you copied. Click one to copy it again.
- **Shelf**: drag files from Finder onto the notch to park them, then drag them back out wherever you need them. Double-click to open; right-click for Show in Finder or Remove. The shelf keeps references to the original files (nothing is copied) and remembers them between launches.
- **Closed-notch animations**: while music plays, a spinning album-art disc sits left of the notch with equalizer bars on the right; while a timer runs, a progress ring and countdown take their place. A green glow breathes under the notch while charging, and the notch swells slightly as your pointer approaches.
- **Live alerts**: while the notch is closed it briefly widens to show charger plugged in/unplugged, low battery (20%, 10%, 5%), a new song starting, or a finished timer.
- **Menu bar item**: Launch at Login and Quit. Ledge has no Dock icon.

On displays without a notch, Ledge shows a small pill in the center of the menu bar instead.

## Permissions

macOS asks the first time each feature needs access:

| Feature | Permission | Where to change it |
|---|---|---|
| Now Playing | Automation: control Music / Spotify | System Settings › Privacy & Security › Automation |
| Calendar events | Full calendar access (click **Connect Calendar** on Home) | System Settings › Privacy & Security › Calendars |

Clipboard history stays in memory only and is never saved to disk. Items that password managers mark as concealed or transient are skipped.

Debug builds are signed locally, so macOS may ask for Automation access again after a rebuild.

## Requirements

- macOS 14 Sonoma or later
- Xcode 16 or later (the project uses folder-synchronized groups)

## Build and run

Open `Ledge.xcodeproj` in Xcode and press ⌘R, or from the terminal:

```bash
xcodebuild -project Ledge.xcodeproj -scheme Ledge -configuration Debug -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Ledge.app
```

The app is signed to run locally. To share builds, set your Team under **Signing & Capabilities**.

### Launch arguments for development

| Argument | Effect |
|---|---|
| `-NotchStartExpanded YES` | Opens the panel at startup |
| `-NotchStartTab home\|media\|tools\|shelf` | Selects a tab at startup |
| `-NotchDemoLive timer\|glow\|peek` | Previews a closed-notch animation: starts a 5-minute timer, shows the charging glow, or peeks once (Debug builds only) |
| `-NotchDemoAlert charging\|battery\|low\|music\|timer` | Shows a closed-notch alert one second after launch (Debug builds only) |

Set them in Xcode under **Product › Scheme › Edit Scheme › Run › Arguments**, or pass them after `--args` with `open`.

## Project layout

```
Ledge/
├── LedgeApp.swift          App entry point and menu bar item
├── AppDelegate.swift       Creates the notch window, handles display changes
├── LoginItem.swift         Launch at Login (SMAppService)
├── Notch/                  Panel window, notch shape, hover tracking, live alerts
├── Media/                  Now Playing tab (Music / Spotify via AppleScript)
├── Tools/                  Timer and clipboard history
└── Widgets/                Home and Shelf tabs, calendar, battery monitor
Config/
└── Ledge.entitlements      Apple Events and Calendar access (hardened runtime)
```

New files added under `Ledge/` are picked up by Xcode automatically.

## License

MIT — see [LICENSE](LICENSE).
