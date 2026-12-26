#!/bin/bash
# Builds a notarized Oriv Pulse release with the release script from the OrivKit version pinned in
# Packages/PulseKit/Package.swift, using the settings in Config/release.env. See docs/release.md.
#
#   ORIV_DEVELOPMENT_TEAM=<team> scripts/release.sh [--verify-only | --publish]
set -euo pipefail
cd "$(dirname "$0")/.."
derived=build/release/DerivedData

# Resolving the app's packages makes Xcode write Sparkle into PulseKit's lock file, which would leave
# the checkout changed and stop the release. Put the file back as it was, now and when the build ends.
lock=Packages/PulseKit/Package.resolved
saved=$(mktemp)
cp "$lock" "$saved"
restore_lock() { cp "$saved" "$lock"; }
trap 'restore_lock; rm -f "$saved"' EXIT

xcodegen generate > /dev/null
xcodebuild -resolvePackageDependencies -project OrivPulse.xcodeproj -scheme OrivPulse -derivedDataPath "$derived" > /dev/null
restore_lock
bash "$derived/SourcePackages/checkouts/kit/tools/release-mac.sh" Config/release.env "$@"
