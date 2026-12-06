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
keychain="$work/signing.keychain-db"
profile_path=
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  if [[ -n "$profile_path" ]]; then rm -f "$profile_path"; fi
  rm -rf "$work"
}
trap cleanup EXIT

keychain_password=$(openssl rand -hex 32)
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
printf '%s' "${APPLE_DISTRIBUTION_P12:?}" | base64 -D > "$work/distribution.p12"
printf '%s' "${MAC_INSTALLER_P12:?}" | base64 -D > "$work/installer.p12"
security import "$work/distribution.p12" -k "$keychain" -P "${APPLE_DISTRIBUTION_PASSWORD:?}" -T /usr/bin/codesign
security import "$work/installer.p12" -k "$keychain" -P "${MAC_INSTALLER_PASSWORD:?}" -T /usr/bin/productbuild -T /usr/bin/productsign
unset APPLE_DISTRIBUTION_P12 APPLE_DISTRIBUTION_PASSWORD MAC_INSTALLER_P12 MAC_INSTALLER_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"

printf '%s' "${MAC_STORE_PROFILE:?}" | base64 -D > "$work/mac.provisionprofile"
unset MAC_STORE_PROFILE
security cms -D -i "$work/mac.provisionprofile" > "$work/profile.plist"
profile_uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/profile.plist")
profiles_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles_dir"
profile_path="$profiles_dir/$profile_uuid.provisionprofile"
cp "$work/mac.provisionprofile" "$profile_path"

key="$work/AuthKey_${ASC_KEY_ID:?}.p8"
printf '%s\n' "${ASC_PRIVATE_KEY:?}" > "$key"
unset ASC_PRIVATE_KEY
installer_identity=$(security find-identity -v "$keychain" |
  awk '/3rd Party Mac Developer Installer:/ && !found { print $2; found=1 }')
[[ -n "$installer_identity" ]] || { echo 'No trusted Mac Installer Distribution identity in the CI keychain'; exit 1; }
version=$(python3 -I scripts/ci/release_version.py mac)
echo "Archiving LiftLog Routine Planner $version"
# Keep signing material private. Only build and packaging subprocesses use
# standard installable file modes inside the private working directory.
(
  umask 022
  xcodebuild archive -project Mac/LiftLogMac.xcodeproj -scheme LiftLogMac -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$work/planner.xcarchive" \
    MARKETING_VERSION="$version" SWIFT_COMPILATION_MODE=singlefile \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
    PROVISIONING_PROFILE_SPECIFIER='LiftLog CI Mac App Store' \
    CURRENT_PROJECT_VERSION="$((300000000000 + GITHUB_RUN_ID))"
)
app="$work/planner.xcarchive/Products/Applications/LiftLogMac.app"
# Correct restrictive modes on any files copied as-is into the bundle.
chmod -R go+rX "$app"
codesign --verify --deep --strict "$app"
codesign --display --xml --entitlements - "$app" > "$work/app-entitlements.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-environment' "$work/app-entitlements.plist")" == Production ]] ||
  { echo 'Mac App Store builds must be signed with the Production CloudKit entitlement'; exit 1; }

# The archive already has App Store app signing. Sign its installer separately
# so Xcode does not need to resolve an automatic installer certificate selector.
package="$work/LiftLogMac.pkg"
(
  umask 022
  productbuild --keychain "$keychain" --sign "$installer_identity" \
    --component "$app" /Applications "$package"
)
xcrun altool --upload-package "$package" --wait --api-key "$ASC_KEY_ID" \
  --api-issuer "${ASC_ISSUER_ID:?}" --p8-file-path "$key"
