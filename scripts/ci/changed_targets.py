"""Classify both sides of a git diff for builds and TestFlight."""
import os
import subprocess
import sys

MOBILE = (
    "LiftLog", "LiftLogWatch", "LiftLogWidgets", "LiftLogWatchWidgets",
    "LiftLogMessages", "WatchShared", "MessagesShared", "Shared", "Config", "LiftLog.xcodeproj",
)


def targets(paths):
    mac = ios = deploy = mac_release = note = False
    for path in paths:
        root = path.split("/", 1)[0]
        if root == ".changes":
            note = True
        elif root in MOBILE:
            ios = deploy = True
        elif path.startswith("LiftLogKit/Sources/") or path in {"Package.swift", "Package.resolved"}:
            mac = ios = deploy = mac_release = True
        elif path.startswith(("Mac/LiftLogMac/", "Mac/LiftLogMac.xcodeproj/", "Mac/Config/")):
            mac = mac_release = True
        elif root == "LiftLogTests":
            ios = True
        elif path.startswith(("docs/", "Mac/docs/")) or path.endswith(".md"):
            continue
        elif root in {"LiftLogKit", "scripts", ".github"} or path.endswith((".swift", ".xcconfig", ".plist", ".entitlements", ".h", ".m")):
            mac = ios = True
    if note and not deploy:
        raise SystemExit("Version notes are only for iPhone or Watch releases.")
    return mac, ios, deploy, mac_release


if __name__ == "__main__":
    if len(sys.argv) > 1:
        raw = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z", sys.argv[1], "--"])
        mac, ios, mobile, mac_release = targets(os.fsdecode(raw).split("\x00"))
    else:
        # Manual runs exercise every build without publishing.
        mac, ios, mobile, mac_release = True, True, False, False
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        for key, value in dict(mac=mac, ios=ios, mobile=mobile, mac_release=mac_release, code=mac or ios).items():
            print(f"{key}={str(value).lower()}", file=output)
            print(f"{key}={str(value).lower()}")
