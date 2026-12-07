"""Calculate independent TestFlight versions from reviewed release notes."""
import argparse
from collections import Counter
import os
import re
import subprocess


APPS = ("mobile", "mac", "tv")
# The first version number before any note. tvOS joined at the iPhone 0.3 launch, so its first
# .minor note makes it 0.3.0 too.
START = {"mobile": (1, 0), "mac": (1, 0), "tv": (2, 0)}


def git(*args):
    return subprocess.check_output(["git", *args], text=True).splitlines()


def check_notes():
    # On pull requests, Actions checks out the proposed merge commit.
    changes = git("diff", "--no-renames", "--name-status", "HEAD^1", "HEAD", "--", ".changes/")
    expected = Counter(app for app in APPS if os.environ[f"RELEASE_{app.upper()}"] == "true")
    actual = Counter()
    for change in changes:
        match = re.fullmatch(r"A\t\.changes/(mobile|mac|tv)/[a-z0-9][a-z0-9-]*\.(patch|minor)", change)
        if not match:
            raise SystemExit("Only new .changes/<app>/<description>.patch or .minor notes are allowed.")
        actual[match[1]] += 1
    if actual != expected:
        apps = ", ".join(expected) or "none"
        raise SystemExit(f"Add one new release note per affected app. Expected: {apps}.")


def version(app):
    minor, patch = START[app]
    for path in git("log", "--first-parent", "--diff-merges=first-parent", "--reverse",
                    "--no-renames", "--diff-filter=A", "--format=", "--name-only", "HEAD",
                    "--", f".changes/{app}/*.patch", f".changes/{app}/*.minor"):
        if path.endswith(".minor"):
            minor, patch = minor + 1, 0
        elif path.endswith(".patch"):
            patch += 1
    return f"0.{minor}.{patch}"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", choices=APPS, nargs="?")
    parser.add_argument("--check-pr", action="store_true")
    args = parser.parse_args()
    if args.check_pr:
        check_notes()
    elif args.app:
        print(version(args.app))
    else:
        parser.error("specify an app or --check-pr")
