#!/bin/bash
set -euo pipefail
: "${ASC_PRIVATE_KEY:?Set the ASC_PRIVATE_KEY Actions secret}"
: "${ASC_KEY_ID:?Set the ASC_KEY_ID Actions secret}"
: "${ASC_ISSUER_ID:?Set the ASC_ISSUER_ID Actions secret}"

# Match the release toolchain used for the first local distribution archive.
for app in /Applications/Xcode_27.2.app /Applications/Xcode.app; do
  if [[ -d "$app" ]] && [[ "$(DEVELOPER_DIR="$app/Contents/Developer" xcodebuild -version)" == *"Build version 27B52" ]]; then
    export DEVELOPER_DIR="$app/Contents/Developer"
    break
  fi
done
[[ "$(xcodebuild -version)" == *"Build version 27B52" ]] || { echo 'Release Xcode 27.2 (27B52) required'; exit 1; }

umask 077
key=$(mktemp "$RUNNER_TEMP/liftlog-key.XXXXXX")
trap 'rm -f "$key"' EXIT
printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
archive="$RUNNER_TEMP/LiftLog.xcarchive"
xcodebuild archive -project LiftLog.xcodeproj -scheme LiftLog -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES \
  CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$RUNNER_TEMP/LiftLog-export" \
  -exportOptionsPlist scripts/ci/TestFlightExport.plist "${auth[@]}"
