# LiftLog: current state

Last updated December 6, 2026.

## Summary

**LiftLog is submitted to the App Store as a free Apple-platform showcase, with a kill review 30 days after release.** It's an exploratory project: it runs on my iPhone and Apple Watch Ultra, the Mac app builds routines and programs, and all three sync through iCloud. 0.2.0 (build 347700343387), with the App Clip, went to App Review on December 6, 2026. It's Waiting for Review, set to manual release ([plan](../README.md#launch-plan-and-kill-criteria)). The App Clip for shared routines (#97) shipped in it as the last feature. Before that I fixed the bugs that could make logged data wrong: Tick logging a set that isn't on screen, and a mid-workout rest change rewriting the exercise default (#87). Nothing else is planned; the open issues and the [roadmap](../ROADMAP.md) are future ideas, not commitments.

## Features

| Area | What works | How it's checked |
|---|---|---|
| Logging | Routines, empty workouts, supersets, set kinds (warm-up, working, drop, failure), RPE, notes, rest timer | Unit tests, daily use |
| Auto-fill | Editing weight or reps on an open set fills the open sets below it, same kind, one exercise | Unit tests |
| Left/right | Unilateral exercises log L and R rows that count as one set, with a short switch-sides rest between them | Unit tests, daily use |
| Load visuals | Plate loader, bell picture for dumbbells and kettlebells, weight stack with the pin | Unit tests, screenshots |
| Carries | Weight × distance. PRs for heaviest and longest. Not counted in volume | Unit tests |
| PRs | e1RM (Epley plus RPE), heaviest weight, distance for carries. Un-ticking a set removes its PRs | Unit tests |
| Programs | A repeating 1–14 day cycle of routines and rest days, with Next up, end early, adherence and a 7-day muscle balance. Built on the Mac or the iPhone | Unit tests, daily use |
| Units | Every workout, PR and exercise stores the unit it was logged in. The unit setting syncs, and switching it converts all the data | Unit tests, a copy of my real data |
| History | A finished workout keeps the exercise's name, bells and tracking as they were, so editing or deleting an exercise doesn't change the past | Unit tests |
| Sync | iCloud between iPhone, watch and Mac. Built-in exercises are merged by a stable key, so two devices never end up with two copies | Unit tests |
| Failures | If the store can't open, the app shows a recovery screen instead of crashing. Failed saves show a banner. Settings shows the iCloud state and last sync | Unit tests |
| Import / export | Strong and Hevy CSV in, Strong-format CSV out | Unit tests, real-format sample files |
| Watch | Current set, tick, weight and reps, rest countdown, complications, Action button. Commands run once, only while fresh, and only on the set shown | Unit tests, daily use |
| Duo layout | The log on the left, context on the right | Simulator and device |
| Mac | Drag-and-drop routine and program builder, library | Builds in CI, by hand |

## Tests

CI selects the iOS test suite, Mac build and LiftLogKit tests by changed paths. Changes that trigger a build also check deployment targets against the public OS versions (#73).

```bash
xcodebuild test -project LiftLog.xcodeproj -scheme LiftLog -destination 'platform=iOS Simulator,name=iPhone Duo'
swift test
```

- **App tests** (`LiftLogTests/`): calculations, models, the workout session, programs, CSV, the Action button, watch commands.
- **Kit tests** (`LiftLogKit/Tests/`): the CloudKit schema snapshot, store safety, routines, programs, muscle tags, store maintenance (units, merges, snapshots, IDs) and store health.

### Not covered by tests

- SwiftUI views and layout. These are checked by screenshots.
- The Live Activity, music, sounds and haptics.
- Sync between real devices beyond my own use (#24).

## Release

The CloudKit schema is deployed to Production (#23). CI uploads TestFlight builds for changes to shipped inputs, with separate iPhone and Mac versions. Version 0.2.0 (build 347700343387) is in App Review with manual release. The [App Store submission kit](app-store.md) records what was submitted.

## Known gaps

- VoiceOver can't follow the auto-switching pane (#71).
- Delete is missing in places, mostly on the Mac (#64).
- The workout engine still lives in the iPhone app instead of LiftLogKit (#69).
- Strong's distance unit is a guess when the CSV doesn't say.

These stay open as future ideas. See the [roadmap](../ROADMAP.md) and the open issues.
