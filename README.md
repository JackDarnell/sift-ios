# Sift

An open source iPhone and iPad app for cleaning up your photo library one swipe at a time.

Swipe right to keep, left to mark for deletion. Nothing is removed until you review your choices and confirm, and nothing ever leaves your device: no account, no ads, no analytics, no network calls apart from Apple's map and place-name services.

## Features

- **Swipe to clean**: sort month by month, or start from Recents, Random or any album. Undo any swipe. Progress is saved, and finished months are crossed off.
- **Review before deleting**: marked items wait on a review screen where you can change your mind. Deleting uses the system confirmation, and items go to Recently Deleted for 30 days.
- **On This Day**: photos and videos from today's date in earlier years.
- **Duplicates**: exact copies and near-identical shots grouped into piles, found on device with a perceptual hash and Vision feature prints.
- **World Map and Places**: your library on a map, sortable place by place.
- **Stats**: items swiped, kept and deleted, and storage freed.
- **Details**: hold a card (or tap the info button) for size, date, dimensions and location.
- Photos and videos, with inline video playback.

Not included, on purpose: editing tools, streaks, subscriptions.

## Requirements

- Xcode 27 or later
- iOS 27 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

```bash
xcodegen generate
open Sift.xcodeproj
```

The Xcode project is generated from `project.yml` and is not checked in.

## Running on your own iPhone or iPad

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your team ID and a bundle ID prefix of your own. The file is ignored by git.
2. Run `xcodegen generate`, then open `Sift.xcodeproj`.
3. On the device, turn on Developer Mode (Settings > Privacy & Security > Developer Mode), connect it and keep it unlocked.
4. Choose the device in Xcode's toolbar and press Run. Xcode creates the signing profile for you.
5. With a free Apple account, the first launch needs you to trust your developer certificate under Settings > General > VPN & Device Management, and the app must be reinstalled every 7 days.

Sift only ever moves photos to Recently Deleted, where Photos keeps them for 30 days.

## Test data for the Simulator

The Simulator ships with only a handful of photos. This script generates a library with photos across several years, cities, duplicate sets and two videos, with dates relative to today so On This Day always has something to show:

```bash
swift Scripts/seed.swift Scripts/seed-output
xcrun simctl addmedia booted Scripts/seed-output/*
```

## Tests

```bash
xcodebuild test -project Sift.xcodeproj -scheme Sift -destination 'platform=iOS Simulator,name=iPhone 17'
```

The sorting logic (month grouping, On This Day, the deck state machine, duplicate clustering, place clustering, stats) lives in `Sift/Logic` as pure Swift with no PhotoKit dependency, and is covered by `SiftTests`.

## Project layout

| Path | What is there |
| --- | --- |
| `Sift/Model` | Value types shared across the app |
| `Sift/Logic` | Pure, unit-tested sorting and clustering |
| `Sift/Services` | PhotoKit, SwiftData, Vision and MapKit wrappers |
| `Sift/Features` | One folder of SwiftUI views per screen |
| `Scripts` | Simulator test data generator |

## Design

Sift uses standard SwiftUI components and system styling throughout: lists, tab bar, sheets, SF Symbols, system colours, Dynamic Type, and VoiceOver actions for every swipe.

## Licence

MIT. See [LICENSE](LICENSE).

Sift is an independent project and is not affiliated with any other photo cleaning app.
