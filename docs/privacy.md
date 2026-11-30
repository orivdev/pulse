# Privacy and network transparency

## The promise

> No server of ours ever receives your data. The only thing Pulse ever fetches is its own update feed. No accounts, no analytics, no tracking. Your stats stay on your Mac. (Optional iCloud sync, planned for v2, will store data end-to-end encrypted in your own private iCloud, which we can't access.)

## Every network connection Pulse can make

**One: update checks.** Release builds use [Sparkle](https://sparkle-project.org) to check `https://oriv.dev/pulse/appcast.xml`, a static file, and, when a newer version exists, to download the DMG it names from GitHub Releases (`github.com/santhoshbalaji/oriv-pulse-releases`).

- **When:** at most once a day, and only after you agree. Sparkle asks on the second launch; Settings ▸ General ▸ Updates turns automatic checks on or off at any time. With them off, Pulse never connects to anything unless you choose **Check for Updates…**.
- **What is sent:** an ordinary HTTPS request whose User-Agent names Oriv Pulse, its version and Sparkle's. Sparkle's system profile (`SUEnableSystemProfiling`) is off, so no hardware, macOS or usage details are sent. oriv.dev is hosted on GitHub Pages, and downloads come from GitHub, which, like any web host, sees the request's IP address. There's no account, identifier or cookie.
- **What is verified:** every update must be signed with Oriv's EdDSA key (the public half is in the app as `SUPublicEDKey`) and with the same Developer ID as the installed app, so a tampered download is refused.

Debug builds have no feed URL and never start the updater. Sparkle is the only third-party code in Pulse.

iCloud sync and local-network pairing (v2) will be listed here before release, along with a setting that turns each off.

## How anyone can verify it

1. **In the app.** Settings ▸ Privacy shows Pulse's own internet sockets (IPv4/IPv6) right now, and lists every one seen since Pulse opened with its protocol and remote address. They are read from the kernel with `proc_pidinfo(PROC_PIDLISTFDS)` at every full scan (every 5–15 seconds), so a connection shorter than that could be missed; a firewall catches those. With automatic update checks off, the list stays empty; with them on, it shows oriv.dev's address after a check.
2. **With a firewall.** In LuLu (free, open source) or Little Snitch, Pulse appears only for oriv.dev, and only when it checks for updates. Blocking it there is safe.
3. **From the command line.** Run `lsof -i -a -p $(pgrep -f "Oriv Pulse.app/Contents/MacOS")`. Apart from a moment during an update check, it prints nothing.
4. **From the signature.** Run `codesign -d --entitlements - "Oriv Pulse.app"`. It shows no network, iCloud or other entitlements.

## What is stored, and where

| Data | Location | Kept for |
| --- | --- | --- |
| Per-app minute summaries (CPU, memory, energy, disk) | `~/Library/Application Support/Oriv Pulse/history.sqlite` | 26 hours |
| Hourly roll-ups | same file | 31 days |
| Alert history | same file | 31 days |
| Settings | `~/Library/Preferences/dev.oriv.pulse.plist` | until changed |

Pulse reads the user's own processes' arguments (never their environment) to describe what they're doing, and keeps only that short description, in memory. It never stores command lines, environment variables or file contents of other processes; history holds only app names, bundle IDs and executable paths.

**Oriv Browser site names.** For an app whose WebKit content processes Pulse is showing, Pulse looks for `~/Library/Containers/<that app's bundle ID>/Data/Library/Caches/Oriv Pulse/web-processes.json`. Only Oriv Browser writes it, and only while Pulse runs. It lists each content process ID and the host names of the regular tabs in it. Pulse accepts only host names, uses them to label those processes, and keeps them in memory only; they never reach history or exports. Other apps' containers aren't read.

**Settings ▸ Privacy ▸ Delete All History** removes every row and compacts the file. Turning off "Record usage history" stops writing entirely, while live monitoring continues.
