# Releasing Oriv Pulse (Developer ID and Sparkle)

Pulse is distributed outside the Mac App Store. The App Sandbox blocks reading and quitting other apps, so Pulse can't use it. Instead it's signed with a Developer ID certificate, uses the Hardened Runtime, is notarized by Apple, and updates itself with Sparkle from `https://oriv.dev/pulse/appcast.xml`.

## One-time setup (already done on the release Mac)

Pulse shares these with Oriv Browser (see that repo's `docs/releasing.md`):

1. **Developer ID Application certificate** for team `H8MS56JU2Z` in the login keychain. Check with `security find-identity -v -p codesigning`.
2. **Notarization profile** `oriv-notary` (an App Store Connect API key) in the keychain. Check with `xcrun notarytool history --keychain-profile oriv-notary`.
3. **Sparkle signing key**, keychain account `ed25519`. Its public half is `PULSE_SPARKLE_PUBLIC_KEY` in `project.yml`. **If this key is lost, installed copies can never update again,** so keep the exported backup (`generate_keys -x <file>`) in a password manager.

## Each release

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`. Sparkle compares `CURRENT_PROJECT_VERSION`, so it must always go up. Commit.
2. Run `scripts/release.sh`. It:
   - runs the tests;
   - archives (universal) with the Developer ID identity and a secure timestamp;
   - exports with `Config/ExportOptions.plist`;
   - checks the signature, the Hardened Runtime, the absence of entitlements, the feed URL and the build number;
   - notarizes and staples the app, then builds, signs, notarizes and staples `OrivPulse-<version>.dmg` and checks both with Gatekeeper;
   - signs the DMG for Sparkle and adds it to `release/appcast.xml`, pointing at the GitHub release.
3. Tag the commit the release was built from, push it, and publish the DMG as a GitHub release on [`orivdev/pulse`](https://github.com/orivdev/pulse):
   ```sh
   git tag v<version> && git push origin main v<version>
   gh release create v<version> build/release/<version>/OrivPulse-<version>.dmg{,.sha256} \
     --repo orivdev/pulse --verify-tag --title "Oriv Pulse <version>" --notes "…"
   ```
4. Only once the DMG link works, copy `release/appcast.xml` to `site/pulse/appcast.xml` in the website repo, [`orivdev/oriv.dev`](https://github.com/orivdev/oriv.dev), open a pull request and merge it to `main`. Its Pages workflow publishes it as `https://oriv.dev/pulse/appcast.xml`, and installed copies see the update at their next daily check. Commit and push `release/appcast.xml` here too.

## Before every release

- `cd Packages/PulseKit && swift test` passes (the script runs it too).
- Run the accessibility checklist in `docs/design-system.md`.
- Measure Pulse's own cost with the window closed (`--background`) and open, over at least two minutes using `ps -o time=` deltas (not `sample`, which inflates CPU). Targets: 0.3% CPU or less in the background with menu bar numbers, about 1.2% on Overview and 2% or less on Apps and Processes. Compare with the table in `README.md`.
- `docs/privacy.md` is still accurate: update checks are still the only connection.
