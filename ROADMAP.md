# Roadmap

**LiftLog is submitted to the App Store as a free Apple-platform showcase.** 0.2.0 (build 347700343387), with the App Clip, went to App Review on December 6, 2026. It's Waiting for Review, set to manual release. The App Clip for shared routines ([#97](https://github.com/SaiNissankula/LiftLog/issues/97)) shipped as the last feature. After release I run one month of small paid ads as a learning exercise, then hold a kill review at release + 30 days: I kill it if App Store Connect Day-7 retention is below 20% (Day-14 as a secondary check; it counts only users who share analytics, and means opened the app, not logged a workout), or if there's less than 1 organic install for every 5 paid ([plan](README.md#launch-plan-and-kill-criteria)). This page keeps what shipped, how I prioritized it, and the last feature. Everything under Future ideas is **ideas, not commitments**: the backlog I'd pick up if the kill review says keep going. Each line links to its GitHub issue, which holds the detail.

## How I prioritize

- **North star: workouts logged per week.** A feature earns its place if it makes it more likely that I log the next workout, and log it faster.
- **Friction frequency × time lost.** I find problems by using the app mid-workout and roughly timing what each one costs. A one-second delay on every tap beats a 30-second annoyance once a month. The running list is the [friction log](https://github.com/SaiNissankula/LiftLog/issues/30).
- **Then RICE and Kano.** RICE (reach, impact, confidence, effort) breaks ties. Kano separates the basics people expect, like CSV import, from the delighters, like the context pane on the unfolded screen.
- **Appetite, not just an estimate.** Every issue has a T-shirt size and a rough budget in Claude tokens. I decide what a feature is worth first, then cut its scope to fit that budget (from *Shape Up*).
- **Continuous discovery.** Small weekly loops with real use beat big specs. Each friction point is an opportunity, and each fix is a small experiment.

Influences: Teresa Torres, *Continuous Discovery Habits*. Ryan Singer, *Shape Up*. Jobs-to-be-Done (Bob Moesta, Clayton Christensen): what job is a lifter hiring this app for mid-set? Intercom's RICE and the Kano model. Marty Cagan, *Inspired*. For training logic, Stronger by Science.

Sizes: S, M, L and XL. They're estimates, not commitments.

## Shipped

- App Store submission: 0.2.0 (build 347700343387), free, in App Review since December 6, 2026
- App Clip for shared routines ([#97](https://github.com/SaiNissankula/LiftLog/issues/97), [#108](https://github.com/SaiNissankula/LiftLog/pull/108))
- iMessage program sharing, with a .liftlog file fallback ([#60](https://github.com/SaiNissankula/LiftLog/issues/60))
- Programs v1: repeating 1–14 slot cycles with rest days, next up, volume balance and adherence ([#43](https://github.com/SaiNissankula/LiftLog/issues/43))
- iCloud sync between the iPhone and the Mac, with the schema deployed to Production ([#9](https://github.com/SaiNissankula/LiftLog/issues/9), [#23](https://github.com/SaiNissankula/LiftLog/issues/23))
- A store that's safe to share: unit-free weights, no duplicate library, history that doesn't change when an exercise is edited, safe watch commands, no silent save failures ([#65](https://github.com/SaiNissankula/LiftLog/issues/65)–[#68](https://github.com/SaiNissankula/LiftLog/issues/68), [#72](https://github.com/SaiNissankula/LiftLog/issues/72))
- The last data-correctness fixes: Tick logs only the set on screen, and a mid-workout rest change no longer rewrites the exercise default ([#87](https://github.com/SaiNissankula/LiftLog/issues/87))
- TestFlight upload on every green build of main ([#3](https://github.com/SaiNissankula/LiftLog/issues/3))
- Apple Watch complications and Action button, the Mac routine builder in the same repo

## Last feature: the App Clip (shipped)

**App Clip for shared routines** ([#97](https://github.com/SaiNissankula/LiftLog/issues/97), shipped in [#108](https://github.com/SaiNissankula/LiftLog/pull/108) and part of 0.2.0). A friend taps a routine shared in iMessage and runs just that routine in an App Clip, with no install: rest timers, adding or removing sets, changing weight and reps, and a summary at the end. It works as close as possible to a workout in the full app, minus adding exercises. It's the cheapest test of whether sharing can be a growth loop, and the kill review will show whether it worked.

## Future ideas

If the kill review says keep going, the next step is still distribution, not features: a paid coach tier ([#98](https://github.com/SaiNissankula/LiftLog/issues/98)), tested with real lifters on TestFlight. The lists below keep the order I'd have worked in.

### First

Device checks and trust fixes for a wider TestFlight group.

- [Check the iPhone features on the real Duo](https://github.com/SaiNissankula/LiftLog/issues/4) (S, device check)
- [Check the watch features during a real workout](https://github.com/SaiNissankula/LiftLog/issues/25) (S, device check)
- [Finish the iCloud sync check between the Mac and the iPhone](https://github.com/SaiNissankula/LiftLog/issues/24) (S, device check)
- [Watch shows a tick as pending until the phone confirms it](https://github.com/SaiNissankula/LiftLog/issues/82) (S)
- [Undo for deletes instead of no-confirm swipes](https://github.com/SaiNissankula/LiftLog/issues/84) (M)
- [Ask for notification permission at the first rest, with a reason](https://github.com/SaiNissankula/LiftLog/issues/83) (S)
- [One "next up" everywhere](https://github.com/SaiNissankula/LiftLog/issues/80) (S)
- [Routine screen: steppers overlap](https://github.com/SaiNissankula/LiftLog/issues/49) (S, bug)
- [First-run card on an empty Start: import, units, sample routine](https://github.com/SaiNissankula/LiftLog/issues/88) (S)

### Next

- [Exercise notes during a workout, with pinned notes](https://github.com/SaiNissankula/LiftLog/issues/32) (S)
- [Rest timer presets under a minute, plus a custom time](https://github.com/SaiNissankula/LiftLog/issues/33) (S)
- [Drag to reorder exercises during a workout](https://github.com/SaiNissankula/LiftLog/issues/34) (S)
- [Make progress reachable from exercises and PRs](https://github.com/SaiNissankula/LiftLog/issues/81) (M)
- [Start again from a past workout, and duplicate a routine](https://github.com/SaiNissankula/LiftLog/issues/36) (S)
- [Sync now, and sync status outside Settings](https://github.com/SaiNissankula/LiftLog/issues/53) (S)
- [Fill the delete gaps on the Mac and iPhone](https://github.com/SaiNissankula/LiftLog/issues/64) (S)
- [VoiceOver and Dynamic Type, before the public App Store](https://github.com/SaiNissankula/LiftLog/issues/71) (M)
- [Injury mode: avoid an exercise until a date](https://github.com/SaiNissankula/LiftLog/issues/57) (M, needs design)
- [Timed exercises, including timed carries](https://github.com/SaiNissankula/LiftLog/issues/35) (M)
- [Weighted and assisted bodyweight exercises](https://github.com/SaiNissankula/LiftLog/issues/37) (M)
- [Move the workout engine into LiftLogKit](https://github.com/SaiNissankula/LiftLog/issues/69) (L, before the standalone watch)
- [Program progress: stop replaying history on every read](https://github.com/SaiNissankula/LiftLog/issues/70) (S)
- [CI: cut build and test time](https://github.com/SaiNissankula/LiftLog/issues/91) (M)

### Later

- [Suggest the next weight: simple progression and deload hints](https://github.com/SaiNissankula/LiftLog/issues/86) (M)
- [Standalone watch workouts: leave the phone in the locker](https://github.com/SaiNissankula/LiftLog/issues/26) (XL)
- [Log more to Apple Health](https://github.com/SaiNissankula/LiftLog/issues/61) (M)
- [Beta: count reps with the watch's motion sensors](https://github.com/SaiNissankula/LiftLog/issues/62) (L)
- [Workout calendar](https://github.com/SaiNissankula/LiftLog/issues/39) (S)
- [Routine folders](https://github.com/SaiNissankula/LiftLog/issues/40) (M)
- [Body measurements, synced with Apple Health](https://github.com/SaiNissankula/LiftLog/issues/41) (M)
- [Share a workout as an image](https://github.com/SaiNissankula/LiftLog/issues/42) (M)
- [Routines tab: show the list when none is selected](https://github.com/SaiNissankula/LiftLog/issues/50) (S)
- [Search routines](https://github.com/SaiNissankula/LiftLog/issues/51) (S)
- [UI tests for the main screens](https://github.com/SaiNissankula/LiftLog/issues/17) (M)
- [iPad layout](https://github.com/SaiNissankula/LiftLog/issues/10) (L)
- [Apple TV dashboard](https://github.com/SaiNissankula/LiftLog/issues/12) (XL)
- [Control Spotify from the music card](https://github.com/SaiNissankula/LiftLog/issues/16) (L, blocked)
- [Check Strong's distance unit against a real export](https://github.com/SaiNissankula/LiftLog/issues/8) (S)
- [Check import timezones: Strong/Hevy CSV dates must not shift by a day](https://github.com/SaiNissankula/LiftLog/issues/89) (S)

## Open decisions

- [Choose a license](https://github.com/SaiNissankula/LiftLog/issues/15). The repo is public with no license, so nobody may reuse the code yet.
- [Revenue hypotheses](https://github.com/SaiNissankula/LiftLog/issues/13)
