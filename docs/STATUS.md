# LiftLog: current state

Last updated December 5, 2026.

## Summary

The app works end to end on the iPhone Duo simulator. That covers logging, the left/right panes, the watch app, the Live Activity, PRs, and import and export for Strong and Hevy. There are 41 unit tests and all of them pass. It has not yet run on a real phone, because the phone shows as unavailable to Xcode. It is not on the App Store.

## Features

| Area | What works | How it's checked |
|---|---|---|
| Logging | Routines, empty workouts, supersets, set kinds (warm-up, working, drop, failure), RPE, notes, rest timer | Unit tests, simulator |
| Auto-fill | Editing weight or reps on an open set fills the open sets below it, same kind, one exercise. Sets above it and ticked sets are left alone. | Unit tests |
| Left/right | Unilateral exercises log L and R rows that count as one set. Deleting one side deletes the pair. | Unit tests, simulator screenshot |
| Switch-sides rest | Ticking L starts a short orange rest (default 20 s, set per exercise). Ticking R starts the normal rest. 0 s goes straight to R. | Unit tests, simulator, watch |
| Load visuals | Plate loader for barbells and plate-loaded machines. Bell picture for dumbbells and kettlebells, single or pair. Weight stack with the pin for cables and pin machines. | Unit tests (which card is chosen, stack pin math), screenshots |
| Carries | Weight × distance (yd with lb, m with kg). PRs for heaviest and longest. No e1RM, and not counted in volume. | Unit tests, simulator |
| Volume | weight × reps × bells. A pair counts 2, a single 1. Warm-ups and carries count 0. | Unit tests |
| PRs | e1RM (Epley plus RPE) and heaviest weight. Distance for carries. Un-ticking a set removes its PRs. | Unit tests |
| Import | Strong and Hevy CSV, lb or kg. Skips rest timers, timed holds and cardio. Maps carries and kettlebells. Skips duplicate workouts. Rebuilds PRs. | Unit tests, real-format sample files |
| Export | Strong-format CSV. L and R share a set number. Carries round-trip. | Unit tests |
| Duo layout | The log on the left, context on the right (load, rest, last session, trend, music) | Simulator screenshots |
| Watch | Current set, tick, rest countdown, SWITCH label | Simulator only. Install on a real watch is blocked by Developer Mode. |
| Feedback | Tap and tick sounds with low lag. Haptics. | By hand in the simulator. Needs a real-device check. |

## Tests

Run them with:

```bash
xcodebuild test -project LiftLog.xcodeproj -scheme LiftLog -destination 'platform=iOS Simulator,name=iPhone Duo'
```

The tests live in `LiftLogTests/` and use Swift Testing. Each test gets its own in-memory store.

- **CalculationTests** (9): e1RM, RPE, the warm-up ramp, plate loading (exact, inexact, limited plates), stack pin, distance units.
- **ModelTests** (9): volume by equipment, carry labels and e1RM, reps vs distance, which load card each equipment gets, stack step, seed data flags.
- **SessionTests** (13): auto-fill rules, L/R pairs, the switch-sides rest then the full rest, zero side rest, delete and add pairs, reps carry-over on tick, PRs for lifts and carries, un-tick.
- **CSVTests** (10): Strong and Hevy parsing, rejecting files that aren't exports, quoting, equipment from names, import matching and carry conversion, the PR rebuild regression, re-import, kg to lb, export layout, carry round-trip.

### Not covered by tests

- SwiftUI views and layout. These are checked by screenshots in `docs/screenshots/`.
- Watch connectivity, the Live Activity and music. These need a device or simulator by hand.
- Sound and haptic timing.

## Known gaps

1. **Not run on a real phone yet.** Xcode lists the phone as unavailable. Sounds, haptics and the Duo hinge need a real-device pass.
2. **Watch install** is blocked until Developer Mode is enabled on the watch.
3. **Strong distance unit is a guess.** Strong's CSV doesn't always say whether distance is in miles or km. The importer guesses from the header and the size of the value. This hasn't been checked against a real Strong export that contains carries.
4. **Carries have no time field.** A timed carry can't be logged yet.
5. **The Live Activity can go stale** if the app is killed mid-rest.
6. **The number field quirk.** In the simulator, typing into a filled weight field sometimes appended to the old value instead of replacing it. This hasn't been reproduced on a device.
7. **App Store:** the name is not decided (Setpane is the suggestion) and the $99 developer account isn't paid. See `docs/app-store.md`.

## What's next

- Install on the phone once Xcode sees it, and run the real-device checks above.
- Decide the store name and the developer account.
- Optional time for carries.
