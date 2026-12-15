# Floor Plan

> **Want to try it on your iPhone?** See [TESTING.md](TESTING.md).

A Flutter app for **iPhone, iPad, Android and the web** that measures rooms
with a Bluetooth laser and produces a finished, colour-coded floor plan of the
whole house, ready to export as a PDF.

## What it does

- **Laser measuring.** Connect a Leica DISTO (built and tuned for the **DISTO D2**;
  D110, D510, D810, S910 and X-series use the same protocol) or a Bosch GLM C
  model. Tap a field, press measure on the laser, and the reading drops in.
  Wall lengths auto-advance, so you can walk round the room pressing measure.
- **Any room shape.** Walls are traced clockwise with a turn at each corner
  (right/left 90°, 45°, 135° or a custom angle), so L-shapes, bays and angled
  walls work. Two measurements plus **Make rectangle** handles simple rooms.
- **Floor plan.** Live plan with each wall's length outside the wall, the floor
  area in the middle, and a red dashed line if the walls don't close.
- **Adjustable doors, windows, sliding doors, garage doors and openings.** Add them to any wall, then change
  type, width, height, sill height, position, hinge side and swing direction.
  Drag them along the wall on the plan (snaps to 1 cm) or fill sizes from the laser.
- **Totals.** Floor area, perimeter, net wall area (minus doors and windows) per
  room, and total floor area across rooms. Metres or feet and inches.
- **LiDAR scan (optional).** On iPhone Pro and iPad Pro models with a LiDAR sensor, scan a
  room with Apple RoomPlan. Walls, doors, windows and openings come into the
  same editable plan, so you can check or correct them with the DISTO.
- **Finished house plan.** Arrange rooms on one plan (they snap together one
  wall apart, or in line), rotate them and pick a room type. The plan is drawn
  in real-estate style: colour-coded rooms (bedrooms yellow, wet areas blue,
  garage grey, deck brown, robes tan), room NAME with "W x L m", thick walls,
  window breaks, door swings, sliding-door arrows, fixtures (bath, shower,
  toilet, basin, sink, cooktop, benches, fridge, trough, AC, cars), scale bar,
  disclaimer, north arrow and the address as the title.
- **PDF and JPEG export** of the finished plan (A4 landscape, 300 dpi).
- **Web.** The same app runs in a browser. Chrome and Edge connect to the
  laser through Web Bluetooth (browser device chooser); Safari and Firefox
  can't use Bluetooth, so measurements are typed in there. LiDAR is iOS only.
- Everything is saved on the device (or in the browser).

## Bluetooth protocols

| Meter | Service | Measurement | Format |
|---|---|---|---|
| Leica DISTO | `3ab10100-f831-4395-b29d-570977d5bf94` | `3ab10101-…` (and `3ab1010d-…` on X-series) via indications | float32, little-endian, metres |
| Bosch GLM C | `02a6c0d0-0451-4000-b000-fb3210111989` | `02a6c0d1-…`; app writes `C0 55 02 01 00 1A` to turn on sync | frames starting `C0 55 10 06`, float32 LE metres at bytes 7–10 |

These are from community reverse engineering, not official SDKs; see
`lib/laser/laser_protocol.dart`. On the DISTO D2, turn Bluetooth on from the
laser's menu before searching.

## Code layout

- `lib/models/room.dart` – rooms, walls, openings, area and closure maths
- `lib/laser/` – protocol decoders and the BLE connection (`flutter_reactive_ble`)
- `lib/lidar/lidar_scanner.dart` – RoomPlan channel and scan → room conversion
- `ios/Runner/AppDelegate.swift` – native RoomPlan capture screen
- `lib/ui/` – home, room editor, plan painter, opening editor

## Running

```sh
flutter pub get
flutter test
flutter run            # with a tablet connected
flutter run -d chrome  # in the browser
flutter build web      # static site in build/web
```

Web Bluetooth needs HTTPS (or localhost).

iOS needs Xcode, iOS 16 or later (for RoomPlan), and a signing team set in
`ios/Runner.xcworkspace`. Android needs Android 6 or later with Bluetooth LE.
