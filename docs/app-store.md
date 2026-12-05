# App Store submission kit

Everything needed to submit, except the paid Apple Developer account ($99/year), which is Sai's call.

## Status

| Item | State |
|---|---|
| Apple Developer Program | **Not enrolled.** Needed for TestFlight, the App Store and iCloud sync. |
| App name | **"LiftLog" is taken** on the App Store (at least three apps use it). Pick a new display name before submitting (see below). |
| Bundle ID | `com.sainissankula.liftlog` (app), `.Widgets`, `.watchkitapp` |
| iCloud container | `iCloud.com.sainissankula.liftlog`, created when the paid team first builds the Release config |
| Encryption export | `ITSAppUsesNonExemptEncryption = NO` is set |
| Category | Health & Fitness |
| Age rating | 4+ (no objectionable content) |
| Privacy label | **Data Not Collected** |
| Privacy policy URL | https://github.com/SaiNissankula/LiftLog/blob/main/docs/privacy.md |
| Screenshots | 6.9" (1320 × 2868) in `docs/appstore/` |

## Name ideas

"LiftLog" can stay the name in the repo. The store name has to be unique. Options with no exact match on the App Store as of Dec 5, 2026:

- **Setpane** (two panes, sets) – short, nothing else uses it
- **LiftLog: Fold & Watch Gym Log** – keeps the brand, but it sits right next to an existing "LiftLog" and could be confusing

## Price

One-time purchase, **$2.99**, no subscription, no in-app purchases. The point isn't revenue: it covers the $99/year developer fee after ~40 sales.

## Listing copy

**Subtitle (30):** Strength log for fold & watch

**Promotional text (170):** Import your Strong or Hevy history in one tap. Built for foldables: log on one half, rest timer and plates on the other. Apple Watch ticks sets for you.

**Description:**

LiftLog is a fast strength-training log that uses the whole screen instead of stretching a phone app across it.

• Unfolded, the log stays on the left and the right half follows your workout: target and plates before a set, the rest timer after, what's next when an exercise is done, and a summary at the end. Nothing pops up over your log.
• On a regular iPhone, or folded, it's one clean column with the timer pinned to the top.
• Apple Watch: see the next set, tick it from your wrist, adjust weight and reps, and feel the countdown at the end of rest. Heart rate is recorded and the workout saves to Apple Health.
• Bring your history: import a CSV from Strong or Hevy. Export everything as CSV whenever you like.
• RPE on every set, warmups, drop sets and failure sets, supersets, routines, plate math using the plates your gym actually has, PRs and e1RM trends.
• Rest timer on the lock screen with a Live Activity.
• Haptics and sounds that confirm every tick, even in a loud gym.
• iCloud sync across your devices. No account, no ads, no tracking.

**Keywords (100):** gym,workout,log,tracker,strength,weightlifting,strong,hevy,import,rpe,foldable,plates,rest timer,watch

**Support URL:** https://github.com/SaiNissankula/LiftLog/issues
**Marketing URL:** https://github.com/SaiNissankula/LiftLog

## Review notes

No login. To see a full workout quickly: Routines → + → add exercises → Start. Import test file: any Strong or Hevy CSV export. The Apple Watch app is a companion and needs the iPhone app.

## Steps once enrolled

1. In Xcode, switch the team on all three targets to the paid team. Let Xcode register the iCloud container and push capability.
2. Product → Archive with the **Release** config (iCloud sync on), then Distribute → App Store Connect.
3. In App Store Connect: create the app with the new name, paste the copy above, upload `docs/appstore/*.png`, set the price, answer the privacy questions with "Data Not Collected".
4. TestFlight it on the Duo and the watch for a week, then submit.
