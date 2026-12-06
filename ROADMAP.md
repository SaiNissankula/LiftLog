# Roadmap

What I'm building next for LiftLog, and why. Each line links to its GitHub issue, which holds the detail. The issues are the source of truth, and this page is just the order.

## How I prioritize

- **North star: workouts logged per week.** A feature earns its place if it makes it more likely that I log the next workout, and log it faster.
- **Friction frequency × time lost.** I find problems by using the app mid-workout and roughly timing what each one costs. A one-second delay on every tap beats a 30-second annoyance once a month. The running list is the [friction log](https://github.com/SaiNissankula/LiftLog/issues/30).
- **Then RICE and Kano.** RICE (reach, impact, confidence, effort) breaks ties. Kano separates the basics people expect, like CSV import, from the delighters, like the context pane on the unfolded screen.
- **Appetite, not just an estimate.** Every issue has a T-shirt size and a rough budget in Claude tokens. I decide what a feature is worth first, then cut its scope to fit that budget (from *Shape Up*).
- **Continuous discovery.** Small weekly loops with real use beat big specs. Each friction point is an opportunity, and each fix is a small experiment.

Influences: Teresa Torres, *Continuous Discovery Habits*. Ryan Singer, *Shape Up*. Jobs-to-be-Done (Bob Moesta, Clayton Christensen): what job is a lifter hiring this app for mid-set? Intercom's RICE and the Kano model. Marty Cagan, *Inspired*. For training logic, Stronger by Science.

Sizes: S, M, L and XL. They're estimates, not commitments.

## Now

- **[Programs: repeating cycles of routines (1–14 days)](https://github.com/SaiNissankula/LiftLog/issues/43)** (L). Neither Strong nor Hevy schedules a plan. This is the differentiator.
- [Finishing both sides of a set doesn't always end the switch-sides timer](https://github.com/SaiNissankula/LiftLog/issues/27) (S, bug)
- [Block ticking a set with 0 weight](https://github.com/SaiNissankula/LiftLog/issues/28) (S)
- [Exercise notes during a workout, with pinned notes](https://github.com/SaiNissankula/LiftLog/issues/32) (S)
- [Rest timer presets under a minute, plus a custom time](https://github.com/SaiNissankula/LiftLog/issues/33) (S)
- [Apple Watch complications](https://github.com/SaiNissankula/LiftLog/issues/22) (S, finishing)
- [Activate the developer account and switch to paid signing](https://github.com/SaiNissankula/LiftLog/issues/2), then [turn on iCloud sync](https://github.com/SaiNissankula/LiftLog/issues/9) (M)

## Next

- [Drag to reorder exercises during a workout](https://github.com/SaiNissankula/LiftLog/issues/34) (S)
- [Start again from a past workout, and duplicate a routine](https://github.com/SaiNissankula/LiftLog/issues/36) (S)
- [Timed exercises: planks, holds and duration with weight](https://github.com/SaiNissankula/LiftLog/issues/35) (M)
- [Weighted and assisted bodyweight exercises](https://github.com/SaiNissankula/LiftLog/issues/37) (M)
- [Polish cropped and misaligned UI](https://github.com/SaiNissankula/LiftLog/issues/29) (M, waiting on screenshots)
- [TestFlight with auto-upload on merge](https://github.com/SaiNissankula/LiftLog/issues/3) (M)
- [Deploy the CloudKit schema](https://github.com/SaiNissankula/LiftLog/issues/23) and [test sync between the Mac and the iPhone](https://github.com/SaiNissankula/LiftLog/issues/24) (S)
- [Check the watch features during a real workout](https://github.com/SaiNissankula/LiftLog/issues/25) (S)
- [Plate calculator outside a workout](https://github.com/SaiNissankula/LiftLog/issues/38) (S)
- [Workout calendar](https://github.com/SaiNissankula/LiftLog/issues/39) (S)
- [UI tests for the main screens](https://github.com/SaiNissankula/LiftLog/issues/17) (M)

## Later

- [Routine folders](https://github.com/SaiNissankula/LiftLog/issues/40) (M)
- [Body measurements, synced with Apple Health](https://github.com/SaiNissankula/LiftLog/issues/41) (M)
- [Share a workout as an image](https://github.com/SaiNissankula/LiftLog/issues/42) (M)
- [Standalone watch workouts: leave the phone in the locker](https://github.com/SaiNissankula/LiftLog/issues/26) (XL)
- [Show a watch-started workout on the phone right away](https://github.com/SaiNissankula/LiftLog/issues/46) (M, low priority, after the standalone watch)
- [iPad layout](https://github.com/SaiNissankula/LiftLog/issues/10) (L)
- [Apple TV dashboard](https://github.com/SaiNissankula/LiftLog/issues/12) (XL)
- [Control Spotify from the music card](https://github.com/SaiNissankula/LiftLog/issues/16) (L, blocked)
- [Optional time per carry](https://github.com/SaiNissankula/LiftLog/issues/7) (S, may fold into timed exercises)
- [Check Strong's distance unit against a real export](https://github.com/SaiNissankula/LiftLog/issues/8) (S)

## Open decisions

- [Pick the App Store name](https://github.com/SaiNissankula/LiftLog/issues/14)
- [Choose a license](https://github.com/SaiNissankula/LiftLog/issues/15)
- [Revenue hypotheses](https://github.com/SaiNissankula/LiftLog/issues/13)
