"""Classify both sides of a git diff for builds and TestFlight."""
import os
import subprocess
import sys

MOBILE = (
    "LiftLog", "LiftLogWatch", "LiftLogWidgets", "LiftLogWatchWidgets",
    "LiftLogMessages", "LiftLogClip", "WatchShared", "MessagesShared", "Shared", "Config", "LiftLog.xcodeproj",
)


def targets(paths):
    mac = ios = kit = deploy = mac_release = tv = tv_release = False
    for path in paths:
        root = path.split("/", 1)[0]
        if root in {".changes", "docs"} or path.startswith("Mac/docs/") or path.endswith(".md"):
            continue
        elif root in MOBILE:
            ios = deploy = True
        elif path.startswith("LiftLogKit/Sources/") or path in {"Package.swift", "Package.resolved"}:
            mac = ios = kit = deploy = mac_release = tv = True
        elif root == "TV":
            tv = tv_release = True
        elif path.startswith(("Mac/LiftLogMac/", "Mac/LiftLogMac.xcodeproj/", "Mac/Config/")):
            mac = mac_release = True
        elif root in {"LiftLogTests", "LiftLogWatchUITests"}:
            ios = True
        elif root == "LiftLogKit":
            kit = True
        elif root in {"scripts", ".github"} or path.endswith((".swift", ".xcconfig", ".plist", ".entitlements", ".h", ".m")):
            mac = ios = kit = tv = True
    return mac, ios, kit, deploy, mac_release, tv, tv_release


if __name__ == "__main__":
    if len(sys.argv) > 1:
        raw = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z", sys.argv[1], "--"])
        mac, ios, kit, mobile, mac_release, tv, tv_release = targets(os.fsdecode(raw).split("\x00"))
    else:
        # Manual runs exercise every build without publishing.
        mac, ios, kit, mobile, mac_release, tv, tv_release = True, True, True, False, False, True, False
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        for key, value in dict(mac=mac, ios=ios, kit=kit, mobile=mobile, mac_release=mac_release,
                                tv=tv, tv_release=tv_release).items():
            print(f"{key}={str(value).lower()}", file=output)
            print(f"{key}={str(value).lower()}")
