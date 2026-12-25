# Releasing Oriv Pulse (Developer ID and Sparkle)

Pulse is distributed outside the Mac App Store. The App Sandbox blocks reading and quitting other apps, so Pulse can't use it. Instead it's signed with a Developer ID certificate, uses the Hardened Runtime, is notarized by Apple, and updates itself with Sparkle from `https://oriv.dev/pulse/appcast.xml`.

## One-time setup (already done on the release Mac)

Pulse shares these with Oriv Browser (see that repo's `docs/releasing.md`):

1. **Developer ID Application certificate** for the team in `ORIV_DEVELOPMENT_TEAM`, in the login keychain. Check with `security find-identity -v -p codesigning`.
2. **Notarization profile** `oriv-notary` (an App Store Connect API key) in the keychain. Check with `xcrun notarytool history --keychain-profile oriv-notary`.
3. **Sparkle signing key**, keychain account `ed25519`. Its public half is `PULSE_SPARKLE_PUBLIC_KEY` in `project.yml`. **If this key is lost, installed copies can never update again,** so keep the exported backup (`generate_keys -x <file>`) in a password manager.

## Each release

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`. Sparkle compares `CURRENT_PROJECT_VERSION`, so it must always go up. Add a `## <version> (<date>)` section to `docs/CHANGELOG.md`: it's what the update window shows and what the GitHub release says. Commit.
2. Check out the website repo, [`orivdev/oriv.dev`](https://github.com/orivdev/oriv.dev), at `../../oriv.dev` (next to `Macapps`), or set `ORIV_SITE_DIR` to its checkout.
3. Run `ORIV_DEVELOPMENT_TEAM=<team> scripts/release.sh --publish`. It runs the release script from the OrivKit version pinned in `Packages/PulseKit/Package.swift` ([orivdev/kit](https://github.com/orivdev/kit), `tools/release-mac.sh`) with Pulse's settings in `Config/release.env`. It:
   - refuses a dirty checkout, an existing tag, a version with no changelog section, or an OrivKit that isn't pinned to an exact version;
   - runs the tests;
   - archives a universal build with the Developer ID identity and a secure timestamp, and exports it with `Config/ExportOptions.plist`;
   - checks the signature, the Hardened Runtime, that there are no entitlements at all, the feed URL, the version and build, and both architectures;
   - notarizes and staples the app, then builds, signs, notarizes and staples `OrivPulse-<version>.dmg` and checks both with Gatekeeper;
   - signs the DMG for Sparkle and adds it to `site/pulse/appcast.xml` in the website repo, with the changelog section as the notes the update window shows;
   - with `--publish`, tags `v<version>`, pushes the tag and creates the GitHub release on [`orivdev/pulse`](https://github.com/orivdev/pulse) with the DMG and its checksum. Without it, do that by hand.

   `--verify-only` stops after the checks, without notarizing or touching the feed, to test a build.
4. Only once the DMG link works, commit the feed change in the website repo, open a pull request and merge it to `main`. Its Pages workflow publishes it as `https://oriv.dev/pulse/appcast.xml`, and installed copies see the update at their next daily check.

## Before every release

- `cd Packages/PulseKit && swift test` passes (the script runs it too).
- Run the accessibility checklist in `docs/design-system.md`.
- Measure Pulse's own cost with the window closed (`--background`) and open, over at least two minutes using `ps -o time=` deltas (not `sample`, which inflates CPU). Targets: 0.3% CPU or less in the background with menu bar numbers, about 1.2% on Overview and 2% or less on Apps and Processes. Compare with the table in `README.md`.
- `scripts/check-entitlements.sh <app>` passes on the Release build: the app has no entitlements, and the widget only the App Sandbox. The release script checks the app itself, not the widget.
- `docs/privacy.md` is still accurate: update checks are still the only connection.
