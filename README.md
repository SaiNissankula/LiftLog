# LiftLog

A strength-training logger built for a foldable phone. When the phone is open, the left half is your workout log and the right half shows whatever you need at that moment. An Apple Watch app lets you tick sets and run rest without touching the phone.

<p>
  <img src="docs/screenshots/duo-open-resting.png" width="560" alt="Open and held wide: the log on the left, the rest timer on the right">
  <img src="docs/screenshots/duo-closed.png" width="200" alt="Closed: one column with the rest timer pinned to a strip at the top">
</p>
<p>
  <img src="docs/screenshots/duo-open-picker.png" width="560" alt="Adding exercises opens in the right pane, with a big Add button">
  <img src="docs/screenshots/watch-set.png" width="150" alt="Watch: the next set with a Tick button">
  <img src="docs/screenshots/watch-rest.png" width="150" alt="Watch: rest countdown">
</p>

## Why I built this

I'm a product manager and I lift regularly. I've logged workouts in both Strong and Hevy. When I moved to an iPhone Duo, which unfolds into a small tablet, the gaps in both apps went from minor annoyances to friction on every set.

This project was a chance to work like I would on any product: start from my own journey through a session, write down where it breaks, decide what's worth fixing, cut hard, and ship something I actually use. I set the product direction and made every call, and I built it with Claude Code as my engineering partner. The plan, the pain points and the scope cuts below are mine. Most of the Swift was written by Claude under my direction.

## The user journey and where it breaks

I mapped a normal session in five moments: **set up → lift → rest → load the next set → wrap up.** Then I wrote down where each one went wrong for me.

| Moment | What happened in Strong / Hevy | Why it matters |
|---|---|---|
| **Set up** | Adding exercises meant moving through several screens. After picking exercises, the next step wasn't obvious. | Friction at the start of a session is when you're most likely to skip logging altogether. |
| **Lift** | On the unfolded screen both apps stretch the phone layout across the full width. Buttons run edge to edge, half the screen is empty, and the log never uses the extra room. | The whole reason to own a foldable is to see more at once. A stretched phone UI wastes it. |
| **Rest** | The rest timer appears as a popup or sheet over the log. To fix the set you just logged, you have to dismiss it. | Rest is exactly when you want to adjust weight, add an RPE, or glance at last week. |
| **Load the next set** | Plate math happens in your head. Last session's numbers are on another screen. | Mental math between heavy sets causes mistakes. |
| **Throughout** | Taps feel flat, with almost no haptic or sound feedback, and screen changes are abrupt. | In a noisy gym, without looking closely, you need confirmation that a tap registered. |

## What I decided

**1. Two panes when wide, never one stretched layout.** Open and held wide, the screen splits at the fold. The log stays on the left. No control crosses the fold, and every screen follows that rule, including home, history and settings.

**2. The right pane has a fixed top and a live bottom.** The top 40% is the whole workout at a glance: sets done out of planned, elapsed time, volume, a progress bar per exercise, and which muscles you've worked so far against what's planned. Closed, the same numbers sit in the top strip with a thin progress line. The bottom 60% follows the workout on its own. It's a small state machine rather than a set of tabs:
- Before a set: target weight, last session, and plates per side.
- Ticking a set starts rest automatically and the pane becomes the timer. The log stays fully editable.
- When an exercise is done, the pane shows what's next, a warm-up ramp and your e1RM trend.
- When you finish: a summary with PRs and volume by muscle.

You can swipe to pin a view (plate loader, last session, trend), and the next tick releases it. Nothing pops up.

**3. Closed is a first-class layout too.** Closed, or held tall, the app is a single column. The current context lives in a strip at the top, which you tap to expand.

**4. Folding never loses your place.** The log keeps its identity across layouts, so a half-typed weight, your scroll position and a running timer all survive folding the phone mid-set. The workout and timer also survive the app being killed.

**5. Adding exercises takes one screen.** Tap rows to select them; each gets a number for the order it'll be added in. A big green **Add 3 exercises →** button springs up and bounces with every pick. Recently used exercises show first. If you type a name that doesn't exist, you can create it inline without opening another screen.

**6. Every meaningful action has feel.** A firm haptic and pop when you tick a set. Beeps for the last three seconds of rest, then a chime. A fanfare for a PR. Light clicks on ordinary taps. Sounds follow the silent switch and play over your music, and both sounds and haptics can be turned off. Screen and pane changes use short cross-fades instead of hard cuts.

**7. The watch is a remote, not a second app.** It shows the next set (weight × reps, adjustable), a big Tick button, the rest ring with −15/Skip/+15 and wrist taps through the countdown, and live heart rate. The phone stays the single source of truth. When a workout starts on the phone, it opens the watch app with a strength workout, so heart rate is recorded and the session saves to Apple Health.

### Also in v1
- Import your history from Strong or Hevy (CSV). PRs and trends rebuild from it, and importing the same file twice doesn't duplicate anything.
- Export everything as CSV in Strong's layout, so it opens in Strong, Hevy or a spreadsheet. No lock-in.
- On a regular iPhone, the closed layout is the whole app: one column with the context strip on top.
- iCloud sync in App Store builds. Workouts save to Apple Health from the watch, or from the phone if there's no watch.
- Per-exercise history with best lifts and an e1RM chart. Save any past workout as a routine.
- Apple Music controls in the dashboard: artwork, title, and big previous / play-pause / next buttons. iOS doesn't let apps see or control Spotify or YouTube, so only Apple Music is covered.
- RPE on every set, used in an RPE-adjusted e1RM (Epley plus reps in reserve).
- Warmup, drop and failure set types. Warmups never count toward PRs or volume.
- Supersets that alternate exercises and only start rest after the round.
- Routines, history and an exercise library with your own cues.
- A rest Live Activity on the lock screen and outer display.
- Units in lb or kg, and a plate inventory that matches your gym.

## What I cut, and why

| Cut | Reason |
|---|---|
| Social feed, sharing, coaching content | Not part of my journey. Every pixel goes to the workout. |
| Timed and cardio sets | Imports skip them. LiftLog logs weight × reps; planks and treadmill stay in Health. |
| Starting or editing workouts on the watch | v1 of the watch only removes the need to pick up the phone mid-set. |
| Watch complications, standalone watch logging | Same reason. |
| Programs and progression rules | Routines plus "last time" cover my real use. Programs are a different product. |

## How it's built

- SwiftUI for iOS 27 and watchOS 27, with SwiftData for storage.
- The foldable layout splits at the hinge using the system's reported fold region (`reservedRegions(kind: .division)`) and falls back to the middle of the screen.
- One observable `WorkoutSession` owns the pane state machine, the rest timer, PR detection and watch sync, so the views stay thin.
- Watch sync uses WatchConnectivity. The phone pushes a small state snapshot and the watch sends back commands (tick, ±rest, ±reps, ±weight). Heart rate comes from a HealthKit workout session on the watch.
- The sounds are short tones synthesized for the app, with no third-party assets.

```
LiftLog/          iPhone app
LiftLogWatch/     Apple Watch app
LiftLogWidgets/   Live Activity for the rest timer
Shared/           Live Activity attributes (app + widget)
WatchShared/      Phone ↔ watch sync model (app + watch)
```

### Running it

Open `LiftLog.xcodeproj` in Xcode 27 or later. In Signing & Capabilities, set your own Team for the LiftLog, LiftLogWidgets and LiftLogWatch targets, and change the bundle ID prefix if it's taken. Run the **LiftLog** scheme.

In a Debug build, the `-demo` launch argument seeds four weeks of history and starts a routine, so every pane has something to show. Add `-shot rest`, `-shot picker`, `-shot summary` or `-shot home` to open a specific screen for screenshots, or `-importCSV /path/to/export.csv` to test an import.

Debug builds keep data on the device, so a free Apple account can run them. The Release configuration turns on iCloud sync and needs a paid developer team.

## Business model

A one-time **$2.99**, no subscription, no ads, no data collection. I'm not optimizing for revenue: the goal is a tool I'd pay for myself, priced so nobody has to think about it. The App Store kit (listing copy, privacy policy, screenshots and the steps to submit) is in [`docs/app-store.md`](docs/app-store.md).

Technically it's been profitable since the first idea: the whole build cost one $20 Claude plan. The real break-even is the $99/year Apple developer fee, about 40 sales.

## Status

I use it for my own training on an iPhone Duo with an Apple Watch. It isn't on the App Store yet. "LiftLog" is already taken there, so the store name will change.

<p>
  <img src="docs/appstore/log.png" width="180" alt="Regular iPhone: the workout log">
  <img src="docs/appstore/rest.png" width="180" alt="Regular iPhone: rest timer expanded from the top strip">
  <img src="docs/appstore/summary.png" width="180" alt="Workout summary with PRs">
  <img src="docs/screenshots/live-activity.png" width="180" alt="Rest timer Live Activity on the lock screen">
</p>
