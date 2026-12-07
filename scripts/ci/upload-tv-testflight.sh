#!/bin/bash
# Archives the Apple TV dashboard and uploads it to TestFlight, on the iPhone app's record
# (same bundle id: universal purchase). Signs with the "LiftLog CI Store tvOS" profile.
set -euo pipefail
: "${ASC_PRIVATE_KEY:?Set the ASC_PRIVATE_KEY Actions secret}"
: "${ASC_KEY_ID:?Set the ASC_KEY_ID Actions secret}"
: "${ASC_ISSUER_ID:?Set the ASC_ISSUER_ID Actions secret}"

for app in /Applications/Xcode_27.2.0.app /Applications/Xcode_27.2.app /Applications/Xcode.app; do
  if [[ -d "$app" ]] && [[ "$(DEVELOPER_DIR="$app/Contents/Developer" xcodebuild -version)" == *"Build version 27B52" ]]; then
    export DEVELOPER_DIR="$app/Contents/Developer"
    break
  fi
done
[[ "$(xcodebuild -version)" == *"Build version 27B52" ]] || { echo 'Release Xcode 27.2 (27B52) required'; exit 1; }

umask 077
work=$(mktemp -d "$RUNNER_TEMP/liftlog-tv.XXXXXX")
key="$work/AuthKey_$ASC_KEY_ID.p8"
keychain="$work/signing.keychain-db"
profile_path=
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  if [[ -n "$profile_path" ]]; then rm -f "$profile_path"; fi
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
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"

printf '%s' "${TVOS_STORE_PROFILE:?Set the TVOS_STORE_PROFILE Actions secret}" | base64 -D > "$work/tv.mobileprovision"
unset TVOS_STORE_PROFILE
security cms -D -i "$work/tv.mobileprovision" > "$work/profile.plist"
uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/profile.plist")
profiles_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles_dir"
profile_path="$profiles_dir/$uuid.mobileprovision"
cp "$work/tv.mobileprovision" "$profile_path"

printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY
version=$(python3 -I scripts/ci/release_version.py tv)
echo "Archiving LiftLog for Apple TV $version"
archive="$work/LiftLogTV.xcarchive"
(
  umask 022
  xcodebuild archive -project TV/LiftLogTV.xcodeproj -scheme LiftLogTV -configuration Release \
    -destination 'generic/platform=tvOS' -archivePath "$archive" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
    PROVISIONING_PROFILE_SPECIFIER='LiftLog CI Store tvOS' \
    MARKETING_VERSION="$version" \
    CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))"
)
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
  -exportOptionsPlist scripts/ci/TestFlightExportTV.plist \
  -allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
