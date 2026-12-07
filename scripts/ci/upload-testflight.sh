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
printf '%s' "${APPLE_STORE_PROFILES:?}" | base64 -D > "$work/profiles.zip"
unset APPLE_STORE_PROFILES
unzip -q "$work/profiles.zip" -d "$work/profiles"
# A GitHub secret holds at most 48 KB, so later profiles (the Messages extension, #60, and
# the App Clip, #97) travel in a second secret.
if [[ -n "${APPLE_STORE_PROFILES_2:-}" ]]; then
  printf '%s' "$APPLE_STORE_PROFILES_2" | base64 -D > "$work/profiles2.zip"
  unzip -q -o "$work/profiles2.zip" -d "$work/profiles"
fi
unset APPLE_STORE_PROFILES_2
# Renewed profiles (the watch app gained iCloud for standalone workouts, #26) travel in a third
# secret, so the older two don't have to be rebuilt. Same name as an older one: the newest wins.
if [[ -n "${APPLE_STORE_PROFILES_3:-}" ]]; then
  printf '%s' "$APPLE_STORE_PROFILES_3" | base64 -D > "$work/profiles3.zip"
  mkdir -p "$work/profiles3"
  unzip -q -o "$work/profiles3.zip" -d "$work/profiles3"
fi
unset APPLE_STORE_PROFILES_3
profiles_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles_dir"
# Bash 3 on macOS has no associative arrays: one file per profile name holds "<created> <uuid>".
mkdir -p "$work/names"
for profile in "$work"/profiles/*.mobileprovision "$work"/profiles3/*.mobileprovision; do
  [[ -f "$profile" ]] || continue
  security cms -D -i "$profile" > "$work/profile.plist"
  uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/profile.plist")
  name=$(/usr/libexec/PlistBuddy -c 'Print :Name' "$work/profile.plist")
  # ISO 8601 in UTC, so later dates sort later as text.
  created=$(plutil -extract CreationDate raw -o - "$work/profile.plist")
  seen="$work/names/$(printf '%s' "$name" | shasum | cut -c1-16)"
  if [[ -f "$seen" ]]; then
    read -r old_created old_uuid < "$seen"
    if [[ ! "$created" > "$old_created" ]]; then continue; fi
    rm -f "$profiles_dir/$old_uuid.mobileprovision"
  fi
  echo "$created $uuid" > "$seen"
  cp "$profile" "$profiles_dir/$uuid.mobileprovision"
done
# The GitHub-hosted Mac is disposable. Keep its login keychain available for automatic provisioning.
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$key"
unset ASC_PRIVATE_KEY
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
version=$(python3 -I scripts/ci/release_version.py mobile)
echo "Archiving LiftLog $version"
# One App Store profile per target, looked up by bundle id. The portal cuts profile
# names at 50 characters, which is why the Messages extension's name is shorter.
profiles=(
  'PROVISIONING_PROFILE_SPECIFIER=$(CI_PROFILE_$(PRODUCT_BUNDLE_IDENTIFIER:c99extidentifier))'
  'CI_PROFILE_com_sainissankula_liftlog=LiftLog CI Store com.sainissankula.liftlog'
  'CI_PROFILE_com_sainissankula_liftlog_Widgets=LiftLog CI Store com.sainissankula.liftlog.Widgets'
  'CI_PROFILE_com_sainissankula_liftlog_watchkitapp=LiftLog CI Store com.sainissankula.liftlog.watchkitapp'
  'CI_PROFILE_com_sainissankula_liftlog_watchkitapp_complications=LiftLog CI Store com.sainissankula.liftlog.watchkitapp.complications'
  'CI_PROFILE_com_sainissankula_liftlog_MessagesExtension=LiftLog CI Store com.sainissankula.liftlog.Message'
  'CI_PROFILE_com_sainissankula_liftlog_Clip=LiftLog CI Store com.sainissankula.liftlog.Clip'
)
archive="$RUNNER_TEMP/LiftLog.xcarchive"
xcodebuild archive -project LiftLog.xcodeproj -scheme LiftLog -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  "${profiles[@]}" \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$RUNNER_TEMP/LiftLog-export" \
  -exportOptionsPlist scripts/ci/TestFlightExport.plist "${auth[@]}"
