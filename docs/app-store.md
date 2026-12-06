# App Store submission kit

The first public iPhone release is planned as a free download. TestFlight builds already exist. The native Mac companion has its own TestFlight release workflow, and the App Clip is tracked separately in [#97](https://github.com/SaiNissankula/LiftLog/issues/97).

| Item | Release input |
|---|---|
| App name | Confirm availability in App Store Connect before finalizing screenshots and metadata. |
| Bundle ID | `com.sainissankula.liftlog` |
| iCloud container | `iCloud.com.sainissankula.liftlog` |
| Encryption export | The iPhone target sets `ITSAppUsesNonExemptEncryption = NO`. Verify the declaration for the final archive. |
| Category | Health & Fitness |
| Age rating | Complete Apple's current questionnaire for the release build. |
| App Privacy | Draft response is **Data Not Collected**. Verify it against the final build and Apple’s disclosure rules. |
| Screenshots | Five 1320 × 2868 [iPhone captures](appstore/), two 422 × 514 [Watch captures](appstore/watch/) and [Duo inner and outer captures](appstore/duo/). Compare these against the final build. Confirm the medium Dynamic Island slot in App Store Connect. If scaling does not fill it, capture at 1206 × 2622 on an iPhone 18 Pro. |

## Listing copy

**Subtitle (30):** Strength log for fold & watch

**Promotional text (170):** Bring your Strong or Hevy history with a CSV import. Built for foldables: log on one half, rest timer and plates on the other. Tick sets from your Apple Watch.

**Description:**

LiftLog is a fast strength-training log that uses the whole screen instead of stretching a phone app across it.

• Unfolded, the log stays on the left and the right half follows your workout: target and plates before a set, the rest timer after, what's next when an exercise is done, and a summary at the end. Nothing pops up over your log.
• On a regular iPhone, or folded, it's one clean column with the timer pinned to the top.
• Apple Watch: see the next set, tick it from your wrist, adjust weight and reps, and feel the countdown at the end of rest. Heart rate is recorded and the workout saves to Apple Health.
• Bring your history: import a CSV from Strong or Hevy. Export everything as CSV whenever you like.
• Share a routine in Messages. Friends can run it from an App Clip, no install needed.
• RPE on every set, warmups, drop sets and failure sets, supersets, routines, repeating programs with rest days, plate math using the plates your gym actually has, PRs and e1RM trends.
• Rest timer on the lock screen with a Live Activity.
• Haptics and sounds that confirm every tick, even in a loud gym.
• iCloud sync across your devices. No account, no ads, no tracking.

**Keywords (100):** gym,workout,log,lifting,strength,weightlifting,tracker,rpe,foldable,plates,rest timer,watch,routine

Other apps' names stay out of keywords (App Review Guideline 2.3.7).

**Support URL:** https://github.com/SaiNissankula/LiftLog/issues
**Marketing URL:** https://github.com/SaiNissankula/LiftLog

## Review notes

No login is required. Open Routines, tap **+**, add exercises, then start the routine and tick a set to see the rest timer. The Apple Watch app is a companion. To try program sharing, open a program on iPhone and use the share action, or open LiftLog in Messages. CSV import accepts Strong and Hevy exports.

## Release checklist

- [ ] Build with the repository's release toolchain, Xcode 27.2 (27B52). Archive the **LiftLog** scheme in **Release** using the App Store team. Validate signing for the iPhone app, iPhone widget, Watch app, Watch complications and Messages extension. The existing [upload workflow](../scripts/ci/upload-testflight.sh) lists the bundle identifiers and profiles.
- [ ] Validate the signed archive and test that exact build on TestFlight. Check a clean install and an upgrade with existing workouts. Confirm that workouts and routines sync through Production CloudKit and that offline logging still works.
- [ ] On a paired iPhone and Watch, test set logging, rest timers and Apple Health with permission allowed and denied. Check the Lock Screen Live Activity and send and receive a shared program between two devices in Messages.
- [ ] Walk through a workout on a regular iPhone and iPhone Duo. Check the exercise picker, rest transition and summary with VoiceOver and larger text. Confirm Settings opens the privacy policy.
- [ ] In App Store Connect, set the name, free pricing, category, age rating, App Privacy, policy and support links, screenshots and review notes. Confirm the version matches the selected build. Set release timing before sending it to review.

Apple requires Duo screenshots for apps built with the iOS 27.1 SDK or later starting in April 2027. The captures in this kit match the published inner and outer dimensions.

Apple references include the [SDK requirements](https://developer.apple.com/support/upcoming-requirements/), [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), [app privacy details](https://developer.apple.com/app-store/app-privacy-details/) and [screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/).
