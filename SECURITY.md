# Security policy

## Supported versions

Only the latest release of each app gets fixes: the current App Store or TestFlight build of LiftLog for iOS, macOS and tvOS. See [Releases](https://github.com/SaiNissankula/LiftLog/releases).

## What LiftLog stores

LiftLog has no server, no account and no analytics. Workouts stay on your devices and in your own private iCloud database (CloudKit), and Apple Health data is only written with your permission. Shared routine links carry the routine itself, compressed into the link; nothing is uploaded. Details are in the [privacy policy](docs/privacy.md).

## Reporting a vulnerability

Please report security problems privately through [GitHub's private vulnerability reporting](https://github.com/SaiNissankula/LiftLog/security/advisories/new), not in a public issue.

Include what you found, how to reproduce it and which app and version are affected. You should hear back within a week. Once a fix ships, the advisory is published with credit to you unless you'd rather stay anonymous.

Examples of what's in scope: a shared link, `.liftlog` file or iMessage bubble that can crash the app, corrupt data or run unexpected actions; data leaking outside your iCloud account; problems in the CI workflows in this repository.
