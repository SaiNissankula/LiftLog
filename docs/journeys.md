# Core user journeys

These are the journeys LiftLog exists for. Every change should keep each of them working, end to end, on every device it touches. The automated PR review (see [AGENTS.md](../AGENTS.md)) checks pull requests against this page, so keep it current: when a journey changes on purpose, update this page in the same PR.

Each journey maps to one of the four jobs lifters hire the app for:

| Job | The lifter's words | Done looks like |
|---|---|---|
| **core-task** | "Log each set in one tap mid-workout, without breaking focus, and show me what's next." | One tap per set, an eyes-free path on the watch and Action button, and every surface agrees on what's next. |
| **trust** | "Make me feel safe using this." | What the screen says happened did happen (a tick, a save, a sync). Data stays in the lifter's own iCloud. Nothing irreversible from one swipe. |
| **sharing** | "Let me share and show results." | A receiver taps a link in Messages and logs that workout without installing. If they install, the workout and routine carry over. |
| **onboarding** | "Help me get started without friction." | First logged set in under a minute, history imported on day one, no system popup before the app has shown value. |

The north star is **workouts logged per week** ([ROADMAP](../ROADMAP.md)). A change that makes the next workout slower or less certain to log is a regression, even if it adds a feature.

---

## J1. Start a workout, log sets, rest, finish

**Job:** core-task (primary), trust

1. Open the app. The Start tab shows the active program's next-up card first, then Start empty, then other routines.
2. Tap next-up (one tap) or a routine. The workout opens with the first set's target weight and reps filled in.
3. Lift, then tick the set (one tap). Firm haptic and sound. The set is saved.
4. Rest starts on its own in the context pane (open-wide) or the top strip (closed), with −15 / +15 / Skip. The log stays editable while resting. A rest-end alert fires even if the app is in the background (Live Activity on the lock screen and outer display).
5. Before the next set, the context shows the target weight, last session, and plates per side (or bells, or the stack and pin).
6. Unilateral sets: ticking the left side starts a short switch-sides timer, then the right side. L and R count as one set.
7. Finish. The summary shows duration, sets, volume, PRs and volume by muscle. The workout is in History, and in Apple Health if allowed.

**Must not break**
- One tap per set. Tick logs only the set on screen.
- No popups, sheets or alerts mid-workout. Choices are inline (segmented rows, inline banners, tap-again-to-confirm).
- Open-wide on the Duo: two panes split at the hinge, log left, context right. No control spans the fold, on any screen. Closed (or any regular iPhone) is a first-class single column with the context strip on top.
- Folding, unfolding, or the app being killed mid-workout keeps the workout and your place.
- Warm-ups never count toward PRs or volume. Auto-fill edits open sets below, never ticked ones.
- A mid-workout rest change doesn't rewrite the exercise's saved default.

## J2. Log from the Apple Watch and Action button

**Job:** core-task (eyes-free), trust

1. During a phone workout, the watch shows the next set, a Tick button, weight and reps, the rest ring and heart rate.
2. Tick on the watch (or press the Action button). The phone logs that set and starts rest.
3. ±weight, ±reps and ±rest on the watch change the phone's workout.
4. The complication and idle screen show next-up. The Action button starts next-up when no workout is running.

**Must not break**
- The phone is the source of truth. The watch is a remote, not a second app.
- Watch commands run once, only while fresh, and only on the set the watch is showing. A duplicate or stale command must never log an extra set or change the wrong set.
- Watch reliability was the most common complaint about Strong. Losing or doubling a set from the watch is a blocking bug.

## J3. Follow a program: next up, rest days, adherence

**Job:** core-task, trust

1. Build a program on the iPhone (Routines tab, "+ New program") or on the Mac: a repeating cycle of 1–14 slots, each a routine or a rest day. One program is active at a time.
2. The Start tab, watch complication and Action button all show the same next-up.
3. Finishing a program workout moves next-up forward. A rest day completes on its own after a calendar day with no workout, and is skipped if a program workout starts while rest is next. Workouts can be done in any order.
4. The program shows planned-vs-done volume per muscle for the cycle and the rolling 7 days, plus adherence ("planned workouts done", "rests as planned").
5. Edit the program (versioned edits), restart it, or end it early.

**Must not break**
- Every surface agrees on what's next ([#80](https://github.com/SaiNissankula/LiftLog/issues/80)).
- Editing a program never changes past workouts or past adherence.
- v1 scope is locked in [#43](https://github.com/SaiNissankula/LiftLog/issues/43): no weight suggestions, readiness, deloads or substitutions in Programs v1.

## J4. Share a routine through iMessage, run it in the App Clip, install

**Job:** sharing (the growth loop), onboarding

1. Sender taps Share routine (or shares a program) and sends it as an iMessage card. A `.liftlog` file covers other apps. The link carries the routine itself (names and set targets), not a pointer to a server.
2. Receiver without LiftLog taps the link. The App Clip card opens and runs exactly that routine with the full app's workout screen: tick, rest timers, add or remove sets, edit weight and reps, and a summary at the end. A multi-routine program link asks which routine first.
3. The summary offers "Get LiftLog". After install, the full app imports the routine and the finished workout once from the shared app group, shows a "From the App Clip" card, then clears the handoff files.
4. Receiver with LiftLog installed: the link opens in the full app and imports the routine.

**Must not break**
- Old share links (github.com/SaiNissankula/LiftLog `?p=`) still open in the full app.
- No paywall, account or sign-in anywhere on the receiver's path.
- Import matches exercises by uid and seedKey, so nothing duplicates. Importing twice doesn't create two workouts.
- The clip stays small (target under 15 MB uncompressed) and doesn't use HealthKit, the watch, iCloud or the music card.

## J5. Keep data in sync across iPhone, watch and Mac with iCloud

**Job:** trust

1. With iCloud on, workouts, routines and programs sync through the lifter's own private CloudKit database (`iCloud.com.sainissankula.liftlog`). No account, no server.
2. A routine or program built on the Mac appears on the iPhone, and history logged on the iPhone appears read-only on the Mac.
3. Sync status is visible, and a failed save shows a banner, not silence.

**Must not break**
- The CloudKit schema is deployed to Production. From now on, schema changes must be **additive only**: no removed, renamed or retyped fields or models. `LiftLogKit/Tests` has the snapshot and additive-only checks; a PR that updates the Production schema fixture needs a written reason.
- A store that can't open shows a recovery screen; the app never deletes or resets the store to recover.
- Each workout keeps the unit and exercise details it was logged with; editing an exercise later doesn't rewrite history. Built-in exercises merge by a stable key, so nothing duplicates across devices.
- Simulator and CI builds keep data local.

## J6. First run, and switching from Strong or Hevy

**Job:** onboarding, trust

1. A new lifter opens the app. The Start tab offers a way in (a sample routine, Start empty, or import) without a wall of setup.
2. Import a Strong or Hevy CSV export. PRs are rebuilt, dates don't shift by a day, and importing again doesn't duplicate anything.
3. Choose lb or kg and the plates the gym has.
4. Log the first set in under a minute.
5. System permission prompts (notifications, Health, Music) appear in context with a reason, such as notifications at the first rest, not on launch.

**Must not break**
- No account and no sign-in.
- No system popup before the app has shown value.
- Export in Strong's layout keeps working, so lifters can leave with their data.

## J7. Review history and progress

**Job:** trust, core-task

1. History lists finished workouts with their sets, units and PRs as logged.
2. Exercise detail shows the e1RM trend and past sessions for any logged lift.
3. Deleting a workout is deliberate and, where possible, undoable ([#84](https://github.com/SaiNissankula/LiftLog/issues/84)).

**Must not break**
- Numbers that look wrong break trust: a logged lift must appear in its exercise detail, durations and PRs must be correct, and nothing repeats.
- Nothing irreversible from one swipe.

---

## Product rules that cut across every journey

- **Privacy: Data Not Collected.** The App Store privacy label says LiftLog collects no data. No analytics, crash-reporting SDKs, ads, tracking, accounts or developer-run servers. The only network use is Apple's (CloudKit private database, App Store, App Clip associated domain, the GitHub Pages fallback for share links). See [privacy.md](privacy.md).
- **Free for lifters.** No paywall on logging, history, sync, import, export or receiving a share. A paid tier, if it ever comes, is for coaches ([#98](https://github.com/SaiNissankula/LiftLog/issues/98)).
- **The Duo layout is the product.** Two panes when wide, never one stretched layout. Closed is first-class.
- **No popups.** Inline choices instead of dialogs, sheets and alerts.
