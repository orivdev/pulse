#!/bin/bash
# Builds a notarized Oriv Pulse release with the release script from the OrivKit version pinned in
# Packages/PulseKit/Package.swift, using the settings in Config/release.env. See docs/release.md.
#
#   ORIV_DEVELOPMENT_TEAM=<team> scripts/release.sh [--verify-only | --publish]
set -euo pipefail
cd "$(dirname "$0")/.."
derived=build/release/DerivedData
xcodegen generate > /dev/null
xcodebuild -resolvePackageDependencies -project OrivPulse.xcodeproj -scheme OrivPulse -derivedDataPath "$derived" > /dev/null
exec bash "$derived/SourcePackages/checkouts/kit/tools/release-mac.sh" Config/release.env "$@"
