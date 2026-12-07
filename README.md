# LiftLog

[![Tests](https://github.com/SaiNissankula/LiftLog/actions/workflows/tests.yml/badge.svg)](https://github.com/SaiNissankula/LiftLog/actions/workflows/tests.yml)

A strength-training logger built for a foldable phone. When the phone is open, the left half is your workout log and the right half shows whatever you need at that moment. An Apple Watch app lets you tick sets and run rest without touching the phone.

**Status: submitted to the App Store as a free Apple-platform showcase, with a 30-day kill review.** 0.2.0 (build 347700343387), with the App Clip, went to App Review on December 6, 2026. It's Waiting for Review, set to manual release. The App Clip for shared routines ([#97](https://github.com/SaiNissankula/LiftLog/issues/97), [#108](https://github.com/SaiNissankula/LiftLog/pull/108)) shipped as the last feature. After release I run one month of small paid ads as a learning exercise, then decide at release + 30 days ([plan](#launch-plan-and-kill-criteria)).

## Launch plan and kill criteria

LiftLog was never meant to be a business first. The goal was to practice the whole product loop on something I use every week: user research, spec, decisions, build, CI and release, with AI agents doing most of the typing while I directed. The last step of that loop is a real launch with a kill date set before launch day:

1. **Finish it as an Apple-platform showcase.** App Clip for shared routines, Apple Watch, Live Activities, iMessage sharing, iCloud sync and the two-pane iPhone Duo layout. No new features after that.
2. **Launch free.** No ads, no tracking, no account. A free app can't be profitable, so success is measured in retention and word of mouth, not revenue.
3. **One month of paid ads, as a learning exercise.** A small, capped Apple Ads budget to learn acquisition first-hand, not a bet that ads can carry the app.
4. **Kill review at launch + 30 days.** Kill it if App Store Connect Day-7 retention is below 20% (Day-14 as a secondary check), or if there's less than 1 organic install for every 5 paid (from the App Store Connect source type: App Store Search and Browse versus App Store Ads and campaign links). LiftLog has no analytics by design, so App Store Connect is the only source: it counts only users who opted in to share analytics, and retention there means opened the app, not logged a workout. Otherwise keep it up and look at the coach tier ([#98](https://github.com/SaiNissankula/LiftLog/issues/98)).

The market is the other reason. Hevy's free tier, Strong, Boostcamp and others already give lifters free logging without intrusive ads. LiftLog's differences (two panes on a foldable, Watch and Mac apps, no account thanks to iCloud, sharing over iMessage) are real but niche.

Building is now table stakes; distribution is the job. Paid installs in Health & Fitness cost more than a sale would net, and growing without ads needs a loop, like sharing or coaches, that only real user testing could prove. My research was also based on app reviews, which is a self-selected sample that skews negative. And skipping accounts in favor of iCloud was a deliberate tradeoff (no ops cost, no sign-up), not something I proved users prefer.

So before launch I fixed only the bugs that could make your data wrong, so the app is trustworthy to try. The App Clip ([#97](https://github.com/SaiNissankula/LiftLog/issues/97)), shipped in 0.2.0, is the cheapest test of the sharing loop: a friend taps a shared routine in iMessage and runs it, with rest timers and a summary, without installing anything.

What's next for me: running the same loop on problems that have a paying customer and messy real-world systems.

**[Roadmap](ROADMAP.md)**: what shipped, how I prioritized it, the App Clip as the last feature, and the future ideas I'd pick up if I came back. None of those ideas are commitments.

**[Project board](https://github.com/users/SaiNissankula/projects/1)**: the live tracker of what's active, logged, parked and shipped, grouped by the job each item serves. `scripts/tracker/sync_tracker.py` turns it into a Markdown snapshot.

**[Releases](https://github.com/SaiNissankula/LiftLog/releases)** and the **[changelog](CHANGELOG.md)**: every TestFlight build is tagged with notes, per app (iOS, macOS, tvOS). To report a bug or help out, see [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md) and the [code of conduct](CODE_OF_CONDUCT.md). The code is under the [MIT License](LICENSE); the LiftLog name and App Store listing are not.

<p>
  <img src="docs/screenshots/duo-open-resting.png" width="560" alt="Open and held wide: the log on the left, the rest timer on the right">
  <img src="docs/screenshots/duo-closed.png" width="200" alt="Closed: one column with the rest timer pinned to a strip at the top">
</p>
<p>
  <img src="docs/screenshots/duo-open-picker.png" width="560" alt="Adding exercises opens in the right pane, with a big Add button">
  <img src="docs/screenshots/watch-set.png" width="150" alt="Watch: the next set with a Tick button">
  <img src="docs/screenshots/watch-rest.png" width="150" alt="Watch: rest countdown">
</p>

## Why I built this: SDE → PM → FDE

**I believe product sense only comes from walking a mile in the customer's shoes.** Not from a dashboard, a survey or a spec, but from being there when the product gets used and feeling exactly where it breaks. That's raw forward deployment, and it's why I'm moving toward forward deployed engineering.

I started as a software engineer and moved into product management. Both roles taught me the same lesson from different sides. As an engineer I could build anything, but I didn't always know what was worth building. As a PM I learned to ask the right questions, but the best answers never came from a meeting room. They came from watching real people hit real friction. A forward deployed engineer lives where those two meet: embedded with the user, close enough to see the pain, and technical enough to fix it on the spot.

LiftLog is my exploratory project for that move, and every idea in it came from the gym floor. I lift, I've logged in both Strong and Hevy, and when I moved to an iPhone Duo, which unfolds into a small tablet, the gaps in both apps went from minor annoyances to friction on every set. I didn't brainstorm features at a desk. I noticed them mid-workout: a button that was hard to press mid-set, a plate loader showing up for dumbbells, no way to log my left and right leg on split squats. Between sets I wrote it down, and before my next session it was fixed.

That's how I want to work as an FDE:

- **Be where the pain happens.** I mapped my own session moment by moment and wrote down exactly where each app broke (below).
- **Turn what you see into decisions.** I made every product call and kept a written list of what I cut and why.
- **Close the loop in hours, not sprints.** Much of v1 came straight from notes taken between sets (see [Built from the gym floor](#built-from-the-gym-floor)).

### How I spot friction: frequency × time lost

Using the app myself, I watch where it hurts and roughly time what the pain costs. Something small that happens on every set beats something big that happens once a month, so I rank fixes by **how often it happens × how much time it costs each time**. That's the FDE perspective I bring: spotting high-frequency friction points that nobody files a ticket for, because each one only costs a second.

Examples from my own sessions:

- **Tap lag:** about 0.3 s on roughly 60 taps a session, plus re-taps when I wasn't sure a tap had registered. Fixed first.
- **Tiny buttons:** missed taps with sweaty hands on about 1 set in 5.
- **A plate loader on dumbbells:** about 10 s of confusion on every dumbbell exercise.
- **No left/right sets:** about 30 s of workarounds on every split-squat set.
- **0-weight sets:** rare, but they quietly break PRs and volume ([#28](https://github.com/SaiNissankula/LiftLog/issues/28)).

The loop is still running. The side timer that doesn't always end ([#27](https://github.com/SaiNissankula/LiftLog/issues/27)) and the slightly cropped screens ([#29](https://github.com/SaiNissankula/LiftLog/issues/29)) came from my workouts this week. The full list, with rough numbers, lives in the [friction log](https://github.com/SaiNissankula/LiftLog/issues/30).

I built it with Claude Code, Codex and Antigravity as tools, the way any engineer uses their stack. The observations, pain points, decisions and scope cuts are mine. Going from "this is annoying mid-set" to a working fix that fast is the forward deployed loop I want to run for customers.

## Built from the gym floor

Yes, I was opening PRs between PRs.

In one session I logged a new overhead press personal record and, between sets, filed the pull requests that fixed every pain point I hit along the way. Rest timer running, phone in one hand, pull request merging in the other. Two kinds of PRs, one workout, zero skipped sets. It's the most productive rest period of my life, and the only time "I'm just checking my phone between sets" has been true.

The honest version: being on the floor is where the ideas come from. Every row below is something I hit mid-workout, noted between sets, and had built and tested before my next session:

| What I hit at the gym | What changed |
|---|---|
| The right-pane buttons were hard to hit with sweaty hands | Every button on that pane became a big, gym-sized target |
| Taps felt a beat late, and the click sound lagged | Haptics and sound now fire the instant you touch; saving waits until after |
| A plate loader makes no sense for dumbbells | Dumbbells and kettlebells show the bells to grab, as a pair or a single |
| Cable and machine work had nothing useful | A weight stack with the pin at your weight |
| Farmer's carries don't have reps | Carries log weight × distance, with heaviest and longest PRs |
| Changing the weight on one set meant retyping it on every set after it | Typing a weight or reps on an open set fills the open sets below it |
| Bulgarian split squats need left and right logged separately | Left and right rows under one set number, with a short "switch sides" timer between them |

Somewhere in there my shoulder press went up too. I'm counting that as the first PR this app unlocked.

## The user journey and where it breaks

I mapped a normal session in five moments: **set up → lift → rest → load the next set → wrap up.** Then I wrote down where each one went wrong for me.

| Moment | What happened in Strong / Hevy | Why it matters |
|---|---|---|
| **Set up** | Adding exercises meant moving through several screens. After picking exercises, the next step wasn't obvious. | Friction at the start of a session is when you're most likely to skip logging altogether. |
| **Lift** | On the unfolded screen both apps stretch the phone layout across the full width. Buttons run edge to edge, half the screen is empty, and the log never uses the extra room. | The whole reason to own a foldable is to see more at once. A stretched phone UI wastes it. |
| **Rest** | The rest timer appears as a popup or sheet over the log. To fix the set you just logged, you have to dismiss it. | Rest is exactly when you want to adjust weight, add an RPE, or glance at last week. |
| **Load the next set** | Plate math happens in your head. Last session's numbers are on another screen. | Mental math between heavy sets causes mistakes. |
| **Throughout** | Taps feel flat, with almost no haptic or sound feedback, and screen changes are abrupt. | In a noisy gym, without looking closely, you need confirmation that a tap registered. |

## Living in the user's shoes: what you do in parallel

The insight that shaped the layout: between sets, a lifter isn't doing one thing. In the 90 seconds of rest I'm usually doing four or five at once:

| In parallel during a set or rest | Where it lives in LiftLog |
|---|---|
| Logging the set I just did, maybe fixing reps or adding RPE | Left pane, always editable |
| Watching the rest clock | Bottom of the right pane, auto-switches on tick |
| Checking what I did last time | Right pane, "Last time", one tap |
| Working out what to load or grab next | Right pane: plates for barbells and plate-loaded machines, the dumbbells or kettlebells to grab, or the weight stack with the pin in place for cables and machines |
| Skipping a song | Apple Music card in the dashboard |
| Glancing at how far through the workout I am | Dashboard: sets done, time, muscles hit |

Strong and Hevy stack these jobs as screens and popups, so each one hides the others. A foldable can show them side by side. So the rule became: **each parallel job gets a permanent place, and nothing covers the log.** The left pane is what you do; the right pane is what you need to know. The top of the right pane never changes (the whole workout); the bottom follows the moment (the next thing you need). Folded or on a regular iPhone, the same jobs collapse into the strip at the top instead of a popup.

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
- Auto-fill: typing a weight or reps on an open set fills the open sets below it in that exercise. Ticked sets and sets above stay as they are.
- Warmup, drop and failure set types. Warmups never count toward PRs or volume.
- Dumbbells and kettlebells as a pair or a single bell. You log the weight of one bell; a pair counts twice toward volume, a single bell once. The plate loader is only for barbells and plate-loaded machines.
- Carries (farmer's, suitcase) log weight × distance in yards or meters, following your unit. Their PRs are heaviest and longest, and they import from and export to Strong and Hevy.
- Supersets that alternate exercises and only start rest after the round.
- Unilateral moves (Bulgarian split squats, single-arm presses) log left and right as two rows under one set number. Ticking left starts a short orange "switch sides" timer (20 seconds by default, set per exercise, 0 to skip it); the full rest starts after the right side, and the pair counts as one set.
- Routines, history and an exercise library with your own cues.
- A rest Live Activity on the lock screen and outer display.
- Units in lb or kg, and a plate inventory that matches your gym.

## What I cut, and why

| Cut | Reason |
|---|---|
| Social feed, sharing, coaching content | Not part of my journey. Every pixel goes to the workout. |
| Timed and cardio sets | Imports skip them. LiftLog logs weight × reps, or weight × distance for carries; planks and treadmill stay in Health. |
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
LiftLogKit/       Shared data model (Swift package), used by the iPhone and Mac apps
Mac/              Mac routine and program builder (see Mac/README.md)
LiftLogMessages/  iMessage extension for sharing programs
MessagesShared/   Shared Messages presentation code
LiftLogWatch/     Apple Watch app
LiftLogWatchWidgets/  Watch complications
LiftLogWidgets/   Live Activity for the rest timer
LiftLogMessages/  iMessage extension for sharing programs
LiftLogTests/     Unit tests (Swift Testing)
Shared/           Live Activity attributes (app + widget)
WatchShared/      Phone ↔ watch sync model (app + watch)
MessagesShared/   Program message bubble (app + Messages extension)
```

### Running it

Open `LiftLog.xcodeproj` in Xcode 27.2 or later and select the **LiftLog** scheme. Use an iOS 27.1 or later simulator for local development. Device builds require a team and provisioning for the app and its four embedded targets. See the [submission kit](docs/app-store.md) for the target list.

In a Debug build, the `-demo` launch argument seeds four weeks of history and starts a routine, so every pane has something to show. Add `-shot rest`, `-shot picker`, `-shot summary` or `-shot home` to open a specific screen for screenshots, or `-importCSV /path/to/export.csv` to test an import.

Simulator Debug builds use local storage. iPhone device builds and the Mac companion use private iCloud sync. See [Mac setup](Mac/README.md) for the companion app.

Which Xcode makes which build: **TestFlight and App Store builds use the release Xcode** (27.2 now), because App Store Connect refuses uploads from a beta. The deployment targets stay at or below the latest public iOS and watchOS, and CI checks that (`scripts/ci/check-deployment-targets.sh`). Use the beta Xcode only to install on a phone or watch that runs a beta OS. A newer API goes behind `if #available` with a fallback.

The **LiftLogTests** target covers the lifting math, auto-fill, left/right sets, carries, PRs, the Action button and Strong/Hevy import and export. Run them with ⌘U in Xcode. `swift test` runs the LiftLogKit tests, including the store safety tests:

- **Schema snapshot:** fails when the data model changes, until the change is accepted on purpose.
- **Migration:** opens a store saved by the first version and checks nothing was lost.
- **Additive-only CloudKit check:** fails if a field that's in the CloudKit Production schema is removed, renamed or retyped.
- **Mac ↔ phone round trip:** a routine built the way the Mac builds it reads back intact from a second container.

GitHub Actions selects the iOS test suite, Mac build and LiftLogKit tests based on changed paths. The iOS suite covers phone-side Watch commands and builds the Watch targets. See the [submission kit](docs/app-store.md) for paired-device checks.

## Business model

The public build is free. The original $2.99 one-time purchase was a pricing experiment. The [App Store submission kit](docs/app-store.md) contains the current listing and release checklist.

### Revenue hypotheses (unvalidated, open question)

The core logger stays cheap and one-time. If there's a business here, my guess is it sits next to the logger, not inside it:

- **Paid programs or coaching** as optional add-ons. The log already knows your lifts, so a program can start at the right weights.
- **AI help** for programming or form feedback, as a subscription only for people who want it. It has real running costs, so a subscription is honest there.
- **Leads and referrals** to gyms, coaches or equipment, from users who opt in.

None of these are tested. The first thing I'd measure is whether people who import their Strong or Hevy history stay past four weeks, because without retention none of the above matters.

## My thesis: small, polished, cheap apps will undercut basic subscriptions

A lot of popular apps charge $5–10 a month for what is basically a well-designed CRUD app: a log, a timer, some charts. With AI-assisted building, one person with a clear point of view can ship something as polished in days, and sell it once for a few dollars. I think that squeezes subscription apps whose value is mostly the UI.

Where I could be wrong:

- **Distribution beats product.** Strong and Hevy have years of App Store ranking, reviews and social features. Building is now cheap; getting found isn't.
- **Maintenance is a subscription in disguise.** Every iOS release, new device and bug report costs time. One-time pricing doesn't fund that forever.
- **Sync and servers cost money.** iCloud keeps this free for now. Anything social, web or AI-backed needs servers and recurring revenue.
- **Trust and longevity.** People put years of training history into these apps. A solo app has to prove it will still be around, which is why CSV export in and out was non-negotiable.

So the honest version of the thesis: AI makes the *product* cheap, which shifts the moat to distribution, trust and the parts that really do cost money to run. That's what subscriptions should be for.

## Lesson learned: building isn't the bottleneck, distribution is

I set out to prove a better product could win. What I actually proved is that a credible multi-platform app (iPhone, Apple Watch, Mac, iCloud sync, CI, TestFlight) now takes about a weekend of directing agents. That makes building table stakes, not a moat. If I can do it in a weekend, so can anyone with a competing idea.

So the real job is distribution, and the math is unforgiving. A one-time $2.99 sale nets about $2.54 under Apple's 15% small-business rate, while the median Apple Ads cost per install for US Health & Fitness apps was $3.77 in 2025 ([AppTweak](https://www.apptweak.com/aso-blog/apple-ads-benchmarks)). One paid install costs more than a sale earns, before anyone even buys. Ads can't carry this. Strong and Hevy didn't win on features. They won on years of word of mouth, reviews and social features. A better logger with no way to spread is a hobby.

### Business model hypothesis (unvalidated)

*This is the earlier plan, kept for the record. The [launch plan and kill criteria](#launch-plan-and-kill-criteria) replaced it.*

**The growth loop is program sharing.** Lifters already send each other programs, and coaches send them to clients. LiftLog shares a program through iMessage, so every send is a chance to reach someone new.

1. **An App Clip from the shared link.** The receiver taps the link and logs that one workout with no install. The data hands off to the full app through an app group if they install. It's scoped to exactly that, because App Clips have a size cap, have their data cleared, and can't use HealthKit.
2. **Free for lifters.** Logging, history and sync cost nothing. The review research found that paywalls are the top reason people leave Strong and Hevy, and a paywall on the receiver would break the loop.
3. **A paid tier for senders, meaning coaches.** Client progress views, bulk sends and adherence tracking. Few buyers, but they have a real budget and a business reason to pay.
   - *Potential idea, not a commitment:* the coach's view can work without a server. **v1 (M):** the lifter taps "Send to coach", which sends a .liftlog history file over Messages or AirDrop (program sharing in reverse), and the coach's Mac app imports it into a per-client view. It's manual, but it's private by design and enough to test whether coaches care. **v2 (L+):** live sharing with CloudKit record sharing (CKShare) from the lifter's iCloud to the coach's Mac. SwiftData's CloudKit sync doesn't support shared records, so this needs lower-level CloudKit, and it's only worth building if v1 proves demand.
4. **How I'd validate it.** About 20 real lifters and a few coaches on TestFlight. Measure share-to-install (how many receivers log a workout, and how many install), and ask coaches to pay before building the coach tier.

**Rejected: a free App Clip with a paid full app.** It looks like a neat funnel, but it puts the paywall on the person who was just sent a program, which is exactly the churn the review research measured.

None of this is tested. It replaces the one-time $2.99 plan if the TestFlight numbers support it.

## Status

0.2.0 (build 347700343387), with the App Clip, went to App Review on December 6, 2026. It's Waiting for Review, set to manual release. The App Clip for shared routines (#97) shipped with it as the last feature, and the kill review comes 30 days after release (see [Launch plan and kill criteria](#launch-plan-and-kill-criteria)). I use it for my own training on an iPhone Duo with an Apple Watch. [docs/STATUS.md](docs/STATUS.md) lists what's tested, what's only been checked by hand, and the known gaps.

<p>
  <img src="docs/appstore/log.png" width="180" alt="Regular iPhone: the workout log">
  <img src="docs/appstore/rest.png" width="180" alt="Regular iPhone: rest timer expanded from the top strip">
  <img src="docs/appstore/summary.png" width="180" alt="Workout summary with PRs">
  <img src="docs/screenshots/live-activity.png" width="180" alt="Rest timer Live Activity on the lock screen">
</p>
