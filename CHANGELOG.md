# Changelog

LiftLog ships three apps, each with its own version number: **iOS** (iPhone, iPad, Apple Watch, the App Clip and the iMessage extension), **macOS** (the native routine planner) and **tvOS** (the Apple TV dashboard). Every TestFlight upload from `main` gets a [GitHub Release](https://github.com/SaiNissankula/LiftLog/releases) tagged `ios/vX.Y.Z`, `macos/vX.Y.Z` or `tvos/vX.Y.Z`, with notes written from the `.changes/` entries described in [CONTRIBUTING.md](CONTRIBUTING.md#release-notes-and-versions). Releases still on TestFlight are marked pre-release; the version on the App Store is marked Latest.

This file is the curated history. The Releases page is always current; this file is updated when a version reaches the App Store.

Dates are US Central time.

## iOS

### 0.3.1 (2026-12-06, TestFlight build 347735715135)

- The Apple Watch screens and the phone's "Make phone primary" take-over are covered by automated tests that run on every change ([#122](https://github.com/SaiNissankula/LiftLog/pull/122), [#120](https://github.com/SaiNissankula/LiftLog/pull/120)).

### 0.3.0 (2026-12-06, TestFlight build 347730397010)

- **Standalone Apple Watch.** The watch runs whole workouts with the phone left behind: start any routine, log sets with the crown, RPE and extra sets, rest, and finish. It installs straight from the App Store on Apple Watch and syncs through iCloud. The phone offers "Make phone primary" to take over a workout started on the watch ([#119](https://github.com/SaiNissankula/LiftLog/pull/119)).
- **iPad.** Held wide, it's the Duo's open layout: log on the left, the auto-switching context pane on the right. Held tall, it's one column with the context strip on top ([#119](https://github.com/SaiNissankula/LiftLog/pull/119)).

### 0.2.0 (2026-12-06, App Store, build 347700343387)

The first App Store release, live on December 6, 2026.

- **App Clip.** Try a shared routine without installing: the App Clip runs it with the full workout screen and hands the workout to the app. Routines get a Share routine action ([#108](https://github.com/SaiNissankula/LiftLog/pull/108)).

### 0.1.2 (2026-12-06, TestFlight build 347691531684)

- The privacy policy is reachable from Settings, and the Watch's Health permission text is clearer ([#106](https://github.com/SaiNissankula/LiftLog/pull/106)).

### 0.1.1 (2026-12-06, TestFlight build 347633779751)

The first versioned TestFlight build. It includes everything built before versioning started:

- The two-pane iPhone Duo layout: the log on the left and an auto-switching context pane (rest timer, plate math, exercise picker, history) on the right, with a single column and a context strip when closed.
- Apple Watch companion: tick sets, rest timer haptics, heart rate, complications and Action button support.
- Programs: a repeating 1–14 day cycle of routines and rest days, with next up, volume balance and adherence ([#58](https://github.com/SaiNissankula/LiftLog/pull/58), [#63](https://github.com/SaiNissankula/LiftLog/pull/63)).
- Left/right sets for unilateral exercises, dumbbells, kettlebells, carries and weight stacks.
- Strong and Hevy CSV import, CSV export, iCloud sync and a rest-timer Live Activity.
- Share programs through iMessage and `.liftlog` files ([#77](https://github.com/SaiNissankula/LiftLog/pull/77)).
- Tick logs only the set you can see, and a mid-workout rest change no longer rewrites the exercise default ([#100](https://github.com/SaiNissankula/LiftLog/pull/100)).

## macOS

### 0.1.5 (2026-12-06, TestFlight build 347730397010)

- Workouts started on the Apple Watch sync cleanly, with no duplicate when the phone takes one over ([#119](https://github.com/SaiNissankula/LiftLog/pull/119)).

### 0.1.4 (2026-12-06, TestFlight build 347718987079)

- Declares standard encryption only, so TestFlight builds skip the export compliance prompt ([#116](https://github.com/SaiNissankula/LiftLog/pull/116)).

### 0.1.3 (2026-12-06, TestFlight build 347701177424)

The first Mac build on TestFlight. 0.1.1 and 0.1.2 never uploaded, so their changes ship here.

- Privacy policy link and required-reason privacy manifest ([#106](https://github.com/SaiNissankula/LiftLog/pull/106)).
- Shared program links point at the LiftLog App Clip domain ([#108](https://github.com/SaiNissankula/LiftLog/pull/108)).
- Fixed CloudKit signing and packaged file permissions for TestFlight ([#110](https://github.com/SaiNissankula/LiftLog/pull/110)).

## tvOS

### 0.3.1 (2026-12-06, TestFlight build 347734985399)

- Runs on Apple TVs that stay on tvOS 26 ([#123](https://github.com/SaiNissankula/LiftLog/pull/123)).

### 0.3.0 (2026-12-06, TestFlight build 347733305342)

- **New: LiftLog on Apple TV.** A read-only dashboard from your iCloud data: strongest lift, longest weekly streak, most-hit exercise, last PR, biggest gainers over 90 days, lifetime volume and your program's next workout ([#121](https://github.com/SaiNissankula/LiftLog/pull/121)).
