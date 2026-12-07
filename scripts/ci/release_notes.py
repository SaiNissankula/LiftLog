"""Write GitHub Release notes for one app from the .changes notes since its last release tag.

Usage: release_notes.py <mobile|mac|tv> <build number>  (run at the commit being released)

Prints the tag, the title and the notes body, separated so CI can split them:
line 1 is the tag, line 2 the title, and the rest is Markdown.
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from release_version import version  # noqa: E402

TAG_PREFIX = {"mobile": "ios", "mac": "macos", "tv": "tvos"}
TITLE = {"mobile": "iOS", "mac": "macOS", "tv": "tvOS"}
PLATFORMS = {
    "mobile": "iPhone, iPad, Apple Watch, the App Clip and the iMessage extension",
    "mac": "the native Mac routine planner",
    "tv": "the Apple TV dashboard",
}
REPO = os.environ.get("GITHUB_REPOSITORY", "SaiNissankula/LiftLog")


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def previous_tag(app):
    """The newest earlier release tag of this app that is an ancestor of HEAD, if any."""
    prefix = TAG_PREFIX[app]
    tags = git("tag", "--merged", "HEAD", "--list", f"{prefix}/v*", "--sort=-v:refname").splitlines()
    head = git("rev-parse", "HEAD")
    for tag in tags:
        if git("rev-list", "-n", "1", tag) != head:
            return tag
    return None


def notes_since(app, since):
    span = f"{since}..HEAD" if since else "HEAD"
    log = git("log", "--first-parent", "--diff-merges=first-parent", "--reverse", "--no-renames",
              "--diff-filter=A", "--format=@%h %s", "--name-only", span,
              "--", f".changes/{app}/*.patch", f".changes/{app}/*.minor")
    entries, commit = [], None
    for line in log.splitlines():
        if line.startswith("@"):
            commit = line[1:]
        elif line.strip():
            text = git("show", f"HEAD:{line}")
            kind = "minor" if line.endswith(".minor") else "patch"
            entries.append((kind, text.strip(), commit))
    return entries


def pr_link(subject):
    numbers = re.findall(r"\(#(\d+)\)", subject)
    return f"[#{numbers[-1]}](https://github.com/{REPO}/pull/{numbers[-1]})" if numbers else None


def main():
    app, build = sys.argv[1], sys.argv[2]
    ver = version(app)
    since = previous_tag(app)
    entries = notes_since(app, since)
    print(f"{TAG_PREFIX[app]}/v{ver}")
    print(f"{TITLE[app]} {ver}")
    features = [e for e in entries if e[0] == "minor"]
    fixes = [e for e in entries if e[0] == "patch"]
    for heading, items in (("New", features), ("Fixes and maintenance", fixes)):
        if not items:
            continue
        print(f"\n### {heading}\n")
        for _, text, commit in items:
            sha, _, subject = commit.partition(" ")
            link = pr_link(subject)
            print(f"- {text}" + (f" ({link})" if link else f" ({sha})"))
    if not entries:
        print("\nNo release notes were added since the last release.")
    print(f"\nCovers {PLATFORMS[app]}. TestFlight build {build}, built from {git('rev-parse', '--short', 'HEAD')}.")
    if since:
        print(f"\n**Full diff:** https://github.com/{REPO}/compare/{since}...{TAG_PREFIX[app]}/v{ver}")


if __name__ == "__main__":
    main()
