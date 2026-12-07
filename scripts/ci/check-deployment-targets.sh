#!/bin/bash
# Fails if any deployment target is newer than the latest public OS release, so the app
# always installs without a beta OS (#73). Raise PUBLIC_* only once that release is public.
set -euo pipefail
PUBLIC_IOS=27.2
PUBLIC_WATCHOS=27.2
PUBLIC_MACOS=27.2
PUBLIC_TVOS=27.2

newer() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" != "$2" ]; }
status=0
check() {
  local key=$1 max=$2
  for v in $(grep -ho "$key = [0-9.]*" LiftLog.xcodeproj/project.pbxproj Mac/LiftLogMac.xcodeproj/project.pbxproj TV/LiftLogTV.xcodeproj/project.pbxproj | awk '{print $3}' | sort -u); do
    if newer "$v" "$max"; then echo "✘ $key = $v is newer than the public release $max"; status=1
    else echo "✔ $key = $v (public: $max)"; fi
  done
}
check IPHONEOS_DEPLOYMENT_TARGET "$PUBLIC_IOS"
check WATCHOS_DEPLOYMENT_TARGET "$PUBLIC_WATCHOS"
check MACOSX_DEPLOYMENT_TARGET "$PUBLIC_MACOS"
check TVOS_DEPLOYMENT_TARGET "$PUBLIC_TVOS"
for p in $(grep -o '\.\(iOS\|watchOS\|macOS\)("[0-9.]*")' Package.swift); do
  os=${p%%(*}; v=$(echo "$p" | sed -E 's/.*"([0-9.]+)".*/\1/')
  case $os in .iOS) max=$PUBLIC_IOS;; .watchOS) max=$PUBLIC_WATCHOS;; .macOS) max=$PUBLIC_MACOS;; esac
  if newer "$v" "$max"; then echo "✘ Package.swift $os $v is newer than $max"; status=1; else echo "✔ Package.swift $os $v"; fi
done
exit $status
