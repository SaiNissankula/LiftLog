#!/bin/bash
set -euo pipefail
umask 077
for app in /Applications/Xcode_27.2.0.app /Applications/Xcode_27.2.app /Applications/Xcode.app; do
  if [[ -d "$app" ]] && [[ "$(DEVELOPER_DIR="$app/Contents/Developer" xcodebuild -version)" == *"Build version 27B52" ]]; then
    export DEVELOPER_DIR="$app/Contents/Developer"
    break
  fi
done
[[ "$(xcodebuild -version)" == *"Build version 27B52" ]] || { echo 'Release Xcode 27.2 (27B52) required'; exit 1; }

work=$(mktemp -d "$RUNNER_TEMP/liftlog-mac.XXXXXX")
trap 'rm -rf "$work"' EXIT
key="$work/AuthKey_${ASC_KEY_ID:?}.p8"
printf '%s\n' "${ASC_PRIVATE_KEY:?}" > "$key"
unset ASC_PRIVATE_KEY
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "${ASC_ISSUER_ID:?}")
version=$(python3 -I scripts/ci/release_version.py mac)
echo "Archiving LiftLog Routine Planner $version"
xcodebuild archive -project Mac/LiftLogMac.xcodeproj -scheme LiftLogMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$work/planner.xcarchive" \
  MARKETING_VERSION="$version" SWIFT_COMPILATION_MODE=singlefile \
  CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))" "${auth[@]}"
xcodebuild -exportArchive -archivePath "$work/planner.xcarchive" -exportPath "$work/export" \
  -exportOptionsPlist scripts/ci/MacTestFlightExport.plist "${auth[@]}"
