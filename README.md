# Ledge

A small macOS utility that lives in your MacBook's notch. Hover over the notch and it opens into a panel; move away and it tucks back in.

## Features

- **Home** — clock and date, this week at a glance, battery level and charging state.
- **Shelf** — drag files from Finder onto the notch to park them, then drag them back out wherever you need them. Double-click to open; right-click for Show in Finder or Remove. The shelf keeps references to the original files (nothing is copied) and remembers them between launches.
- **Menu bar item** — Launch at Login and Quit. Ledge has no Dock icon.

On displays without a notch, Ledge shows a small pill in the center of the menu bar instead.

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

Tip: launching with `-NotchStartExpanded YES` opens the panel at startup, which is handy while working on the layout.

## Project layout

```
Ledge/
├── LedgeApp.swift          App entry point and menu bar item
├── AppDelegate.swift       Creates the notch window, handles display changes
├── LoginItem.swift         Launch at Login (SMAppService)
├── Notch/                  Panel window, notch shape, hover tracking
└── Widgets/                Home and Shelf tabs, battery monitor
```

New files added under `Ledge/` are picked up by Xcode automatically.

## License

MIT — see [LICENSE](LICENSE).
