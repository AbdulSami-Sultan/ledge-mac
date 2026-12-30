<img src="docs/images/icon.png" width="128" height="128" alt="Ledge app icon: a dark screen with a glowing notch">

# Ledge

A small macOS utility that lives in your MacBook's notch. Hover over the notch and it opens into a panel; move away and it tucks back in.

![Ledge in action: music in the closed notch, then the Home, Now Playing, Timer, Convert, Storage and Speed tabs, a live speed test and the live timer](docs/images/demo.gif)

![Ledge Home tab: clock, calendar and this week](docs/images/home.png)

| Internet speed | Storage |
|---|---|
| ![Speed tab: gauge, results and connection details](docs/images/speed.png) | ![Storage tab: disk overview, free-space trend and cleanup suggestions](docs/images/storage.png) |
| **Now Playing** | **Timer & Clipboard** |
| ![Now Playing with artwork, progress and controls](docs/images/media.png) | ![Timer and clipboard history](docs/images/timer-clipboard.png) |
| **Convert images** | **Drag images onto the notch** |
| ![Convert tab with format, quality, size and metadata options](docs/images/convert.png) | ![Shelf or Convert drop targets](docs/images/drop-chooser.png) |

**Closed notch:** a live timer, the low-battery warning, and a finished speed test.

![Live timer beside the notch](docs/images/live-timer.png)
![Connect to charger alert](docs/images/low-battery.png)
![Speed test result beside the notch](docs/images/speed-done.png)

**Ambient lights:** Christmas, New Year, evening and day around the idle notch.

![Ambient lights: Christmas bulbs, New Year sparkles, evening glow, daytime glow](docs/images/ambient.png)

**Settings:** what Ledge can access, at a glance, with a button to fix each one.

![Settings window, Permissions page](docs/images/settings.png)

<sub>Screenshots and the demo use built-in sample data (made-up events, music, files and network details).</sub>

## Features

- **Home**: clock and date, a countdown to your next event, your next few calendar events, and this week at a glance.
- **Now Playing**: artwork, track, progress and play/pause/skip for Apple Music or Spotify.
- **Timer & Clipboard**: one-tap 1/5/10/25-minute timers (pause, +1 min, reset) and the last 10 pieces of text you copied. Click one to copy it again.
- **Convert**: drop images to compress them or change their format. Choose JPEG, HEIC, PNG or TIFF (plus WebP on Macs whose ImageIO can write it), a quality level for lossy formats, a maximum size (full, 2560, 1920, 1280 or 800 px on the longest edge), and whether to keep metadata such as location. Photos are rotated upright, transparent areas become white in JPEGs, and each result shows the size before and after. Originals are never changed: converted files are saved next to them (as `name.ext`, or `name-ledge.ext` if that exists), or in Downloads if that folder is read-only. Change a setting and click **Convert again** to redo the last batch.
- **Storage**: free and used space on your startup disk, how much could be cleaned, and a free-space trend for the last two weeks. Suggestions list what's taking space and is safe to clean, biggest first: app caches, logs, Xcode build data (DerivedData), device support files, simulators for runtimes you no longer have, npm/Gradle/CocoaPods/pip caches, downloads older than 30 days, and the Trash. Xcode archives are listed for review only, and the biggest files in your home folder (over 1 GB, found with Spotlight) can be revealed in Finder. Results appear as each check finishes, and a quiet scan runs shortly after launch so they're usually ready.
  - **Cleaning always asks first.** Caches, logs and build data are deleted permanently (apps and Xcode re-create them). Old downloads are moved to the Trash so you can get them back. Emptying the Trash goes through Finder. Nothing is cleaned until you click **Clean** and then confirm.
- **Internet speed**: press **GO** to measure ping, jitter, download and upload against Cloudflare's speed test servers. An animated gauge follows the live speed: rings ripple out while ping is measured, the needle springs to the current speed, and each result row fills with a live trace of its phase. Keep working and the closed notch shows a small progress ring with the current speed, then the download result when the test finishes. Results say what the connection is good for (4K video, video calls, gaming) and how much data the test used. The tab also shows your public IP (hide it with the eye button), provider, approximate location, local IP, Wi-Fi band, signal strength and link rate, and the test server. Public details are looked up (Cloudflare and ipinfo.io) only after you open the tab or start a test.
  - Upload speed counts only data the server has confirmed receiving, so slow links aren't overstated. On a hotspot or cellular connection the tab reminds you that a test uses mobile data.
- **Shelf**: drag files from Finder onto the notch to park them, then drag them back out wherever you need them. Double-click to open; right-click for Show in Finder or Remove. The shelf keeps references to the original files (nothing is copied) and remembers them between launches.
- **Settings window**: open it from the menu bar icon (**Settings…**, ⌘,) or the gear in the notch. It has five pages:
  - **Permissions** shows whether each access Ledge uses is allowed, not allowed or not asked yet: Calendars; Automation for Music, Spotify and Finder; the Documents, Desktop and Downloads folders; Full Disk Access (optional); and Launch at Login. Each row has a button to ask, check or open the right page in System Settings. Ledge never shows a macOS prompt just by opening the window: folders are only read when you click **Check**, because reading is the only way to learn their setting.
  - **Features** lists every tab and every closed-notch animation.
  - **Ambient** turns the ambient lights on or off (all of them, time of day, or single holidays), sets their brightness and previews each one.
  - **Data** shows what Ledge keeps (Shelf items, clipboard history, free-space history, last speed test) with a **Clear** button for each, and the option to hide your public IP.
  - **About** shows the version and a link to this repository.
- **Closed-notch animations**: while music plays, a spinning album-art disc sits left of the notch with equalizer bars on the right; while a timer runs, a progress ring and countdown take their place. A green glow breathes under the notch while charging, and the notch swells slightly as your pointer approaches.
- **Ambient lights**: when the closed notch has had nothing to show for a few seconds, a soft light comes on around it. Alerts, music, timers, charging and the open panel always come first.
  - **Holidays**: Christmas gets a string of bulbs, New Year, Lunar New Year, Eid, Diwali and Hanukkah get sparkles, and Valentine's Day, St. Patrick's Day, Easter, Halloween and Thanksgiving get a glow in their colors. Lights start 1 to 10 days before. With calendar access, other holidays come from any holiday calendar you have. Eid dates can differ by a day where they follow the moon sighting, and Diwali dates are built in through 2035.
  - **Time of day**: otherwise the light follows the clock: peach in the morning (from 5:00), pale blue by day (9:00), amber in the evening (17:00) and dim indigo at night (21:00).
  - The lights are Core Animation layers, so Ledge does no work per frame. They hold still in Low Power Mode or with Reduce Motion on.
- **Drag to the notch**: drag files onto the closed notch and it opens. Images offer two drop targets, **Shelf** and **Convert**; other files go straight to the Shelf.
- **Live alerts**: while the notch is closed it briefly widens to show charger plugged in/unplugged, a new song starting, or a finished timer.
- **Low battery warning**: on battery power at 20%, 10% and 5% (and at launch if already at 20% or below), the notch shows **Connect to charger** and a red glow pulses around the edge of the screen. At 10% and below the pulse is faster and stronger. Plugging in clears it.
- **Menu bar item**: Launch at Login and Quit. Ledge has no Dock icon.

On displays without a notch, Ledge shows a small pill in the center of the menu bar instead.

## Permissions

macOS asks the first time each feature needs access. **Settings › Permissions** shows where each one stands and links to the right place to change it.

| Feature | Permission | Where to change it |
|---|---|---|
| Now Playing | Automation: control Music / Spotify | System Settings › Privacy & Security › Automation |
| Calendar events | Full calendar access (click **Connect Calendar** on Home) | System Settings › Privacy & Security › Calendars |
| Convert: saving next to images in Documents or Desktop | Access to that folder | System Settings › Privacy & Security › Files & Folders |
| Storage: old downloads | Access to the Downloads folder | System Settings › Privacy & Security › Files & Folders |
| Storage: empty Trash | Automation: control Finder | System Settings › Privacy & Security › Automation |
| Storage: Trash size (optional) | Full Disk Access (click **Allow** on the Trash row) | System Settings › Privacy & Security › Full Disk Access |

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
| `-NotchStartTab home\|media\|tools\|convert\|storage\|speed\|shelf` | Selects a tab at startup |
| `-NotchDemoLive timer\|glow\|peek\|drop\|speed` | Previews an animation: starts a 5-minute timer, shows the charging glow, peeks once, shows the Shelf/Convert drop chooser (use `drop` with `-NotchStartExpanded YES`), or runs a real speed test (Debug builds only) |
| `-NotchDemoAlert charging\|battery\|low\|low20\|music\|timer\|speed` | Shows a closed-notch alert one second after launch; `low` (9%) and `low20` (18%) also show the red screen glow (Debug builds only) |
| `-NotchDemoAmbient christmas\|newYear\|easter\|morning\|evening\|night\|…` | Keeps one ambient light on; the names are the cases of `Holiday` and `DayPhase` (Debug builds only) |
| `-NotchDemoData YES` | Fills every tab with sample data instead of your calendar, clipboard, music, disk, network and battery, and saves nothing; with `-NotchStartExpanded YES` the panel stays open. The speed test is simulated and uses no data (Debug builds only) |
| `-LedgeOpenSettings permissions\|features\|ambient\|data\|about` | Opens the Settings window on that page at startup |
| `-NotchDemoTour YES` | Sample data plus a scripted 27-second tour of the app, used to record `docs/images/demo.gif`; the pointer is ignored while it plays (Debug builds only) |

Set them in Xcode under **Product › Scheme › Edit Scheme › Run › Arguments**, or pass them after `--args` with `open`.

## Project layout

```
Ledge/
├── LedgeApp.swift          App entry point and menu bar item
├── AppDelegate.swift       Creates the notch window, handles display changes
├── LoginItem.swift         Launch at Login (SMAppService)
├── Notch/                  Panel window, notch shape, hover tracking, live alerts
├── Ambient/                Holiday dates and the lights around the idle notch
├── Settings/               Settings window: permissions, features, ambient lights, saved data, about
├── Media/                  Now Playing tab (Music / Spotify via AppleScript)
├── Tools/                  Timer and clipboard history
├── Convert/                Image conversion (ImageIO), Convert tab, drop chooser
├── Demo/                   Sample data for screenshots and the demo tour
├── Network/                Speed test engine, connection details, Speed tab
├── Storage/                Disk overview, free-space history, cleanup suggestions
├── Widgets/                Home and Shelf tabs, calendar, battery monitor
└── Assets.xcassets/        App icon
Config/
└── Ledge.entitlements      Apple Events and Calendar access (hardened runtime)
scripts/
└── make-app-icon.swift     Draws the app icon and writes every size to AppIcon.appiconset
```

New files added under `Ledge/` are picked up by Xcode automatically.

The app icon is drawn in code. To change it, edit `scripts/make-app-icon.swift`, then run `swift scripts/make-app-icon.swift` from the repository root. It rewrites all ten PNGs and `Contents.json`.

## License

MIT — see [LICENSE](LICENSE).
