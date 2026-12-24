# Tidyroll

An open source iOS app for cleaning up your photo library one swipe at a time.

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
open Tidyroll.xcodeproj
```

The Xcode project is generated from `project.yml` and is not checked in. To run on a device, pick your team under Signing & Capabilities.

## Test data for the Simulator

The Simulator ships with only a handful of photos. This script generates a library with photos across several years, cities, duplicate sets and two videos, with dates relative to today so On This Day always has something to show:

```bash
swift Scripts/seed.swift Scripts/seed-output
xcrun simctl addmedia booted Scripts/seed-output/*
```

## Tests

```bash
xcodebuild test -project Tidyroll.xcodeproj -scheme Tidyroll -destination 'platform=iOS Simulator,name=iPhone 17'
```

The sorting logic (month grouping, On This Day, the deck state machine, duplicate clustering, place clustering, stats) lives in `Tidyroll/Logic` as pure Swift with no PhotoKit dependency, and is covered by `TidyrollTests`.

## Project layout

| Path | What is there |
| --- | --- |
| `Tidyroll/Model` | Value types shared across the app |
| `Tidyroll/Logic` | Pure, unit-tested sorting and clustering |
| `Tidyroll/Services` | PhotoKit, SwiftData, Vision and MapKit wrappers |
| `Tidyroll/Features` | One folder of SwiftUI views per screen |
| `Scripts` | Simulator test data generator |

## Design

Tidyroll uses standard SwiftUI components and system styling throughout: lists, tab bar, sheets, SF Symbols, system colours, Dynamic Type, and VoiceOver actions for every swipe.

## Licence

MIT. See [LICENSE](LICENSE).

Tidyroll is an independent project and is not affiliated with any other photo cleaning app.
