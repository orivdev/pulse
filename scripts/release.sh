#!/bin/zsh
# Builds a notarized Oriv Pulse release and adds it to the Sparkle appcast.
#
#   scripts/release.sh            archive, sign, notarize, staple, DMG, appcast entry
#
# Needs (see docs/release.md): the Developer ID Application certificate for $PULSE_TEAM in the login
# keychain, the "oriv-notary" notarytool profile, and the Sparkle signing key (account "ed25519").
# Publishing is a separate step (docs/release.md): a GitHub release on $PULSE_RELEASES_REPO for the DMG,
# then the appcast on oriv.dev.
set -euo pipefail
cd "$(dirname "$0")/.."

team="${PULSE_TEAM:-H8MS56JU2Z}"
profile="${PULSE_NOTARY_PROFILE:-oriv-notary}"
releases_repo="${PULSE_RELEASES_REPO:-orivdev/pulse}"
feed="https://oriv.dev/pulse/appcast.xml"

version=$(awk -F"'" '/MARKETING_VERSION:/ {print $2; exit}' project.yml)
build=$(awk -F"'" '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' project.yml)
[[ -n "$version" && -n "$build" ]] || { echo "Couldn't read the version from project.yml" >&2; exit 1; }
tag="v$version"
download_base="https://github.com/$releases_repo/releases/download/$tag"
out="build/release/$version"
derived="build/release/DerivedData"
[[ ! -e "$out" ]] || { echo "$out already exists. Remove it, or bump the version." >&2; exit 1; }
[[ -z "$(git status --porcelain)" || -n "${PULSE_ALLOW_DIRTY:-}" ]] \
  || { echo "Commit your changes first; a release must match a commit." >&2; exit 1; }
# Shared code must come from a tagged OrivKit, never a local checkout, so a release can be rebuilt.
grep -Eq '\.package\(url: "https://github\.com/orivdev/kit", exact: "[0-9]+\.[0-9]+\.[0-9]+"\)' Packages/PulseKit/Package.swift \
  && ! grep -Eq '\.package\(path:' Packages/PulseKit/Package.swift \
  || { echo "Packages/PulseKit/Package.swift must pin orivdev/kit to an exact version, with no local packages." >&2; exit 1; }
mkdir -p "$out" release
log() { printf '\n== %s\n' "$*"; }

identity=$(security find-identity -v -p codesigning | awk -v team="($team)" '/"Developer ID Application:/ && index($0, team) {print $2; exit}')
[[ -n "$identity" ]] || { echo "No Developer ID Application certificate for team $team in the keychain." >&2; exit 1; }

log "Test"
(cd Packages/PulseKit && swift test > "../../$out/test.log" 2>&1) || { tail -30 "$out/test.log"; exit 1; }

log "Archive $version ($build)"
xcodegen generate > /dev/null
xcodebuild -project OrivPulse.xcodeproj -scheme OrivPulse -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" -archivePath "$out/OrivPulse.xcarchive" \
  CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$team" OTHER_CODE_SIGN_FLAGS="--timestamp" \
  archive > "$out/archive.log" 2>&1 || { tail -30 "$out/archive.log"; exit 1; }

log "Export with Developer ID"
export_options="$out/ExportOptions.plist"
cp Config/ExportOptions.plist "$export_options"
plutil -replace teamID -string "$team" "$export_options"
xcodebuild -exportArchive -archivePath "$out/OrivPulse.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$export_options" > "$out/export.log" 2>&1 || { tail -30 "$out/export.log"; exit 1; }
app="$out/export/Oriv Pulse.app"

log "Verify signature, entitlements and update feed"
codesign --verify --deep --strict "$app"
signing=$(codesign -dvv "$app" 2>&1)
grep -q '^Authority=Developer ID Application' <<<"$signing" || { echo "Not signed with Developer ID." >&2; exit 1; }
grep -q 'flags=.*runtime' <<<"$signing" || { echo "Hardened Runtime is off." >&2; exit 1; }
entitlements=$(codesign -d --entitlements :- "$app" 2>/dev/null || true)
if grep -q '<key>' <<<"$entitlements"; then
  echo "Unexpected entitlements (docs/privacy.md promises none):" >&2; echo "$entitlements" >&2; exit 1
fi
[[ "$(plutil -extract SUFeedURL raw "$app/Contents/Info.plist")" == "$feed" ]] || { echo "The update feed URL is missing." >&2; exit 1; }
[[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" == "$build" ]] \
  || { echo "The built CFBundleVersion doesn't match project.yml." >&2; exit 1; }

notarize() {
  local file="$1" result id
  result=$(xcrun notarytool submit "$file" --keychain-profile "$profile" --wait --output-format json)
  if [[ "$(python3 -I -c 'import json,sys; print(json.load(sys.stdin)["status"])' <<<"$result")" != "Accepted" ]]; then
    id=$(python3 -I -c 'import json,sys; print(json.load(sys.stdin)["id"])' <<<"$result")
    xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
    echo "Notarization was not accepted for $file." >&2; exit 1
  fi
}

log "Notarize the app"
ditto -c -k --keepParent "$app" "$out/OrivPulse.zip"
notarize "$out/OrivPulse.zip"
xcrun stapler staple "$app"
rm "$out/OrivPulse.zip"
spctl --assess --type execute "$app"

log "Build, sign and notarize the DMG"
stage=$(mktemp -d "$PWD/build/pulse-dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Oriv Pulse.app"
ln -s /Applications "$stage/Applications"
dmg="$out/OrivPulse-$version.dmg"
hdiutil create -volname "Oriv Pulse $version" -srcfolder "$stage" -format UDZO "$dmg" > /dev/null
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
shasum -a 256 "$dmg" | sed "s#  .*#  $(basename "$dmg")#" > "$dmg.sha256"

log "Sign the update for Sparkle"
signature=$("$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" "$dmg")
python3 -I scripts/update-appcast.py --appcast release/appcast.xml --version "$version" --build "$build" \
  --url "$download_base/$(basename "$dmg")" --notes "https://github.com/$releases_repo/releases/tag/$tag" \
  --signature "$signature"

echo
echo "Ready: $dmg"
echo "       release/appcast.xml now lists $version ($build)."
echo "Next:  gh release create $tag \"$dmg\" \"$dmg.sha256\" --repo $releases_repo --title \"Oriv Pulse $version\""
echo "       Then copy release/appcast.xml to site/pulse/appcast.xml in orivdev/oriv.dev and merge it to main;"
echo "       GitHub Pages publishes it as $feed."
