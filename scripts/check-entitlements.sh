#!/bin/bash
# Checks what docs/privacy.md promises: the app has no entitlements, and its widget has only the App
# Sandbox, so neither asks macOS for network, file or shared-data access.
#
#   scripts/check-entitlements.sh "<path>/Oriv Pulse.app"
set -euo pipefail
app="${1:?Usage: scripts/check-entitlements.sh <app>}"
keys() {
  codesign -d --entitlements - --xml "$1" 2>/dev/null | python3 -I -c '
import plistlib, sys
data = sys.stdin.buffer.read()
print(" ".join(sorted(plistlib.loads(data))) if data.strip() else "")'
}
own="$(keys "$app")"
widget="$(keys "$app/Contents/PlugIns/OrivPulseWidgets.appex")"
[[ -z "$own" ]] || { echo "The app should have no entitlements, found: $own" >&2; exit 1; }
[[ "$widget" == com.apple.security.app-sandbox ]] || { echo "The widget should have only the App Sandbox, found: ${widget:-none}" >&2; exit 1; }
echo "OK: the app has no entitlements; the widget has only the App Sandbox"
