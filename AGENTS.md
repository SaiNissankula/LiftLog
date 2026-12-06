# AGENTS.md

Guidance for AI agents working in this repo, and the rules the automated Gemini PR review applies.

## What LiftLog is

A native SwiftUI workout logger for iPhone (built first for the iPhone Duo foldable), Apple Watch and Mac, with a shared Swift package, LiftLogKit. SwiftData for storage, CloudKit (the user's private database) for sync. Free, no account, no server, no data collection. It is in App Review as 0.2.0.

Read these before reviewing or changing anything:

- [docs/journeys.md](docs/journeys.md): the core user journeys (J1–J7), the four jobs (core-task, trust, sharing, onboarding) and the "must not break" list for each.
- [ROADMAP.md](ROADMAP.md): what shipped, how work is prioritized, and decisions already made.
- [docs/privacy.md](docs/privacy.md): the privacy policy the App Store listing promises.

## Repo map

| Path | What it is |
|---|---|
| `LiftLog/` | iPhone app (workout screen, context pane, home, history, import, watch sync) |
| `LiftLogWatch/`, `WatchShared/`, `LiftLogWatchWidgets/` | Watch app (a remote for the phone), complications |
| `LiftLogClip/` | App Clip that runs one shared routine |
| `LiftLogMessages/`, `MessagesShared/` | iMessage extension for sharing routines and programs |
| `LiftLogWidgets/` | Rest timer Live Activity |
| `LiftLogKit/` | Shared package: SwiftData models, programs, sharing payloads, store safety, Clip handoff |
| `LiftLogKit/Tests/LiftLogKitTests/Fixtures/` | CloudKit schema snapshot and the Production schema fixture (append-only) |
| `Mac/` | Mac routine and program builder |
| `Config/` | Entitlements and Info.plists |
| `.changes/` | Release notes fragments that drive version bumps |

## Review rules

You are reviewing a pull request for the big picture, not style. Tests and the build run in a separate required check, so don't repeat what a compiler or test would catch. Read the diff, then read enough surrounding code to judge its effect on the journeys.

### Blocking: the PR must not merge as is

Mark a finding `blocking` only when you can point to the line in the diff and explain how it causes one of these. If you're unsure, it's a `warning`.

1. **Breaks a journey.** The change stops a step in [docs/journeys.md](docs/journeys.md) from working, or violates one of its "must not break" lines. Examples: a tick that can log a set other than the one on screen, a watch command that can run twice or run stale, a mid-workout alert or sheet, a control that spans the fold in the open-wide layout, next-up disagreeing between surfaces, an App Clip handoff that can import twice or lose the workout, an old share link that stops opening.
2. **Risks data loss or corruption.** Deleting, resetting or migrating the store destructively; rewriting finished workouts when an exercise, routine or program is edited; dropping the stored unit; a swipe or single tap that irreversibly deletes; a save failure that's swallowed silently; import that duplicates or shifts dates.
3. **CloudKit schema problem.** The schema is deployed to Production, so changes must be additive only. Blocking: removing, renaming or retyping a stored property or model; a new non-optional property without a default; a new `@Attribute(.unique)` (CloudKit doesn't support unique constraints); a non-optional relationship; editing or removing lines in `Fixtures/schema-production.txt` (it is append-only, updated only after a Production deploy, with the reason in the PR). Changing `Fixtures/schema.txt` is fine when it only adds.
4. **Adds network use, analytics or tracking.** The App Store privacy label is **Data Not Collected**. Blocking: any analytics, telemetry, crash-reporting, ads or attribution SDK; any new package dependency that phones home; new `URLSession` or other network calls to anything other than Apple services; collecting identifiers; adding `NSPrivacyCollectedDataTypes` or tracking domains to a `PrivacyInfo.xcprivacy`; anything that sends workout, Health or Music data off the device other than the user's own CloudKit private database or a share the user explicitly sends.
5. **Contradicts a decision in the ROADMAP or journeys.** Adding an account or sign-in, a developer-run server, a paywall on anything a lifter does (logging, history, sync, import, export, receiving a share), or a mid-workout popup. Scope creep into Programs v1's locked exclusions (weight suggestions, readiness, deloads, substitutions) without the PR saying the scope changed.
6. **Secrets.** Committed API keys, certificates, provisioning profiles, passwords or tokens.

A PR that changes a journey on purpose and updates `docs/journeys.md` in the same PR to match is not a violation. Judge it against the updated page, but say so in the summary.

### Warnings: worth a look, don't block

- A journey step that probably still works but has no test covering the changed path.
- Taps added to the per-set path, or anything that makes the next workout slower to log.
- A new system permission prompt that isn't asked in context with a reason.
- Accessibility regressions (VoiceOver labels, Dynamic Type) on screens touched by the diff.
- Changes to a mobile target with no `.changes/mobile/*` fragment, or to the Mac app with no `.changes/mac/*` fragment.
- Docs (README, ROADMAP, wiki-style docs, journeys) that the change makes inaccurate.

### Notes

Anything else useful and short. Leave out style nits, naming preferences and praise.

### Output

Return only the JSON the run asks for. `verdict` is `block` if there is at least one `blocking` finding, otherwise `pass`. Name the journey (J1–J7) or rule each finding concerns. Keep each finding to a few sentences, with the file and line.
