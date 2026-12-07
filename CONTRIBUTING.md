# Contributing to LiftLog

Thanks for taking a look. LiftLog is a personal project and a portfolio piece, so the bar for new features is "does it make the next workout faster to log" (see [How I prioritize](ROADMAP.md#how-i-prioritize)). Bug reports, friction you hit mid-workout and small fixes are all welcome.

## Reporting a bug or an idea

- Search [existing issues](https://github.com/SaiNissankula/LiftLog/issues) first. Mid-workout friction goes in the [friction log](https://github.com/SaiNissankula/LiftLog/issues/30).
- Open an issue from one of the templates. For a bug, include the device (iPhone, iPhone Duo open or closed, iPad, Apple Watch, Mac or Apple TV), the OS version and the app version from TestFlight or the App Store.
- Security problems go through [SECURITY.md](SECURITY.md), not a public issue.

## Building it

See [Running it](README.md#running-it) in the README: Xcode 27.2 or later, the **LiftLog** scheme and an iOS 27.1 or later simulator. The `-demo` launch argument seeds history so every screen has data. The Mac app lives in [Mac/](Mac/README.md) and the Apple TV app in `TV/`.

Tests:

- `swift test` runs the LiftLogKit package tests, including the store safety tests.
- ⌘U in Xcode runs **LiftLogTests**; the **LiftLogWatchUITests** target covers the watch screens.

## Pull requests

1. Branch from `main`. `main` is protected: every change lands through a pull request and must pass the **Build and unit tests** check.
2. Keep a pull request to one change, and say in the description what it changes for the lifter.
3. Add a release note if the change ships in an app (below). Docs-only changes need none and skip the build.
4. Pull requests are squash-merged.

New screens get a short layout proposal in the issue first (iPhone Duo closed and open-wide), and LiftLog avoids popups: use inline choices instead of alerts and sheets.

## Release notes and versions

Each app has its own version, calculated from release notes in `.changes/` by `scripts/ci/release_version.py`:

| Folder | App |
|---|---|
| `.changes/mobile/` | iPhone, iPad, Apple Watch, App Clip, iMessage extension |
| `.changes/mac/` | Native Mac planner |
| `.changes/tv/` | Apple TV dashboard |

Add one new file per affected app, named `<short-description>.patch` for a fix or `<short-description>.minor` for a new feature, holding one or two plain sentences written for a lifter. A patch bumps the third number; a minor bumps the second and resets the third. CI checks that a pull request adds exactly the notes its changes need.

When a merge to `main` uploads a build to TestFlight, CI also tags it (`ios/vX.Y.Z`, `macos/vX.Y.Z`, `tvos/vX.Y.Z`) and publishes a pre-release on [Releases](https://github.com/SaiNissankula/LiftLog/releases) with those notes. When a version goes live on the App Store, mark its release as the latest full release and add it to [CHANGELOG.md](CHANGELOG.md).

## Code of conduct

Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
