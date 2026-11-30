# Releasing Oriv Pulse (Developer ID)

Pulse is distributed outside the Mac App Store. The App Sandbox blocks reading and quitting other apps, so Pulse can't use it. Instead it is signed with a Developer ID certificate, uses the Hardened Runtime, and is notarized by Apple.

## One-time setup

1. Create a notarization profile in the keychain. This uses an app-specific password. Don't commit it.
   ```sh
   xcrun notarytool store-credentials "oriv-notary" --apple-id <apple-id> --team-id <TEAM_ID>
   ```
2. Confirm that the Developer ID Application identity is in the login keychain:
   ```sh
   security find-identity -p codesigning -v
   ```

## Each release

```sh
# 1. Build and sign with the Developer ID identity.
xcodegen generate
xcodebuild -project OrivPulse.xcodeproj -scheme OrivPulse -configuration Release \
  -destination 'platform=macOS' -derivedDataPath build/release \
  CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM=<TEAM_ID> \
  OTHER_CODE_SIGN_FLAGS="--timestamp" build

APP="build/release/Build/Products/Release/Oriv Pulse.app"
codesign --verify --deep --strict --verbose=2 "$APP"

# 2. Notarize and staple.
ditto -c -k --keepParent "$APP" build/OrivPulse.zip
xcrun notarytool submit build/OrivPulse.zip --keychain-profile "oriv-notary" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"

# 3. Package as a DMG or zip for oriv.dev, then notarize and staple the DMG too.
```

## Before every release

- `cd Packages/PulseKit && swift test` passes.
- Run the accessibility checklist in `docs/design-system.md`.
- Measure Pulse's own cost with the window closed (`--background`) and open, over at least two minutes using `ps -o time=` deltas (not `sample`, which inflates CPU). Targets: 0.3% CPU or less in the background with menu bar numbers, about 1.2% on Overview and 2% or less on Apps and Processes. Compare with the table in `README.md`.
- `codesign -d --entitlements -` shows no unexpected entitlements, and `docs/privacy.md` is still accurate.
