# Privacy and network transparency

## The promise

> No server of ours ever receives your data. No accounts, no analytics, no tracking. Your stats stay on your Mac. (Optional iCloud sync, planned for v2, will store data end-to-end encrypted in your own private iCloud, which we can't access.)

## Every network connection v1 can make

**None.** Version 1 contains no networking code and no third-party code: no analytics, crash reporting or update framework. The entitlements file is empty.

When Sparkle updates (v1.x) and iCloud sync or local-network pairing (v2) are added, each one will be listed here before release, along with a setting that turns it off.

## How anyone can verify it

1. **In the app.** Settings ▸ Privacy shows Pulse's own internet sockets (IPv4/IPv6) right now, and lists every one seen since Pulse opened with its protocol and remote address. They are read from the kernel with `proc_pidinfo(PROC_PIDLISTFDS)` at every full scan (every 5–15 seconds), so a connection shorter than that could be missed; a firewall catches those. In v1 the list is always empty.
2. **With a firewall.** In LuLu (free, open source) or Little Snitch, Pulse never appears.
3. **From the command line.** Run `lsof -i -a -p $(pgrep -f "Oriv Pulse.app/Contents/MacOS")`. It prints nothing.
4. **From the signature.** Run `codesign -d --entitlements - "Oriv Pulse.app"`. It shows no network, iCloud or other entitlements.

## What is stored, and where

| Data | Location | Kept for |
| --- | --- | --- |
| Per-app minute summaries (CPU, memory, energy, disk) | `~/Library/Application Support/Oriv Pulse/history.sqlite` | 26 hours |
| Hourly roll-ups | same file | 31 days |
| Alert history | same file | 31 days |
| Settings | `~/Library/Preferences/dev.oriv.pulse.plist` | until changed |

Pulse never reads or stores command lines, environment variables or file contents of other processes. It stores only app names, bundle IDs and executable paths.

**Settings ▸ Privacy ▸ Delete All History** removes every row and compacts the file. Turning off "Record usage history" stops writing entirely, while live monitoring continues.
