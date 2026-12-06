#!/bin/bash
set -euo pipefail
: "${ASC_PRIVATE_KEY:?Set the ASC_PRIVATE_KEY Actions secret}"
: "${ASC_KEY_ID:?Set the ASC_KEY_ID Actions secret}"
: "${ASC_ISSUER_ID:?Set the ASC_ISSUER_ID Actions secret}"

# Match the release toolchain used for the first local distribution archive.
for app in /Applications/Xcode_27.2.0.app /Applications/Xcode_27.2.app /Applications/Xcode.app; do
  if [[ -d "$app" ]] && [[ "$(DEVELOPER_DIR="$app/Contents/Developer" xcodebuild -version)" == *"Build version 27B52" ]]; then
    export DEVELOPER_DIR="$app/Contents/Developer"
    break
  fi
done
[[ "$(xcodebuild -version)" == *"Build version 27B52" ]] || { echo 'Release Xcode 27.2 (27B52) required'; exit 1; }

umask 077
work=$(mktemp -d "$RUNNER_TEMP/liftlog-signing.XXXXXX")
key="$work/AuthKey_$ASC_KEY_ID.p8"
keychain="$work/signing.keychain-db"
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
printf '%s' "${APPLE_DISTRIBUTION_P12:?}" | base64 -D > "$work/identity.p12"
security import "$work/identity.p12" -k "$keychain" -P "${APPLE_DISTRIBUTION_PASSWORD:?}" -T /usr/bin/codesign -T /usr/bin/security
unset APPLE_DISTRIBUTION_P12 APPLE_DISTRIBUTION_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
# The GitHub-hosted Mac is disposable. Keep its login keychain available for automatic provisioning.
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
archive="$RUNNER_TEMP/LiftLog.xcarchive"
xcodebuild archive -project LiftLog.xcodeproj -scheme LiftLog -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  "${auth[@]}" \
  CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$RUNNER_TEMP/LiftLog-export" \
  -exportOptionsPlist scripts/ci/TestFlightExport.plist "${auth[@]}"
