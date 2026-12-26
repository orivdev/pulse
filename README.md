# Oriv Pulse

A native macOS performance monitor in the Oriv family. It shows what each app is doing to your Mac, keeps a private local history so you can explain yesterday's slowdown, and lets you quit what's misbehaving.

macOS 26 or later, Apple silicon and Intel. Free and open source under the [MIT License](LICENSE).

## Download

**[Download the latest release](https://github.com/orivdev/pulse/releases/latest)**: a DMG signed with Developer ID and notarized by Apple. Once you allow it, Pulse updates itself with [Sparkle](https://sparkle-project.org) (see **Updates** below).

Each release lists the DMG's SHA-256 checksum. To verify a download:

```sh
shasum -a 256 OrivPulse-<version>.dmg
spctl --assess --type open --context context:primary-signature -v OrivPulse-<version>.dmg
```

## What it does

The main window has six sections: **Overview** (is my Mac OK, and what's driving the load), **Activity** (apps with their helpers grouped, or every process), **Power**, **History**, **Insights** and **Storage**.

- **Per-app monitoring.** CPU, memory footprint, power, threads and disk I/O for every app, and how often each app was opened in the last 24 hours (frequent reopening often means crashes). Each app's helpers are grouped under it: macOS's own "responsible process" attribution is used first, then the outermost `.app` bundle.
- **What each process is doing.** Browser and Electron helpers are labelled by job (Renderer, GPU, Network, Audio, Extension…). Commands an app or terminal started show a short command and their folder, such as `node vite dev · ~/Projects/site` or a coding agent's project folder. Only the user's own processes can be read, macOS's own daemons are skipped, and only the short description is kept, in memory. Full command lines and environments are never stored. **Oriv Browser's** web processes are labelled with the sites they show, such as `github.com, youtube.com`: while Pulse runs, Oriv shares each process's sites (never private tabs) in a small file in its own sandbox, which macOS lets Pulse read because both are signed by the same developer. Other browsers don't make this available; Safari and Chrome processes show only their job.
- **Whole-Mac readings.** CPU overall and per core (efficiency and performance cores shown separately), memory used, wired, compressed and cached, swap, memory pressure, thermal state, battery, free disk space, network throughput and uptime.
- **Power.** On MacBooks, whole-Mac power is measured by the battery's power meter (average over each minute) and recorded in history. Per-app power is macOS's own estimate (`ri_energy_nj`), which doesn't include the display, so apps add up to less than the whole Mac. The Power section shows power now and over time, battery level, the apps using the most power now and the most energy over the range, what is keeping the Mac awake (from the power manager's assertions), and battery health (maximum capacity, cycles, temperature, charger). Desktop Macs show the app estimates only.
- **History.** Rows are summarised every minute and kept for 24 hours. Hourly roll-ups are kept for 30 days and feed the 7- and 30-day views in History, Power and the app inspector. Click a point on a History chart to see which apps were responsible in that minute or hour. CPU, memory and power are charted; the top-apps table includes energy used. History can be exported as CSV or JSON. Settings ▸ Privacy sets how long hourly summaries, alerts and app launches are kept: 7, 30 (default) or 90 days, or a year; choosing a shorter time deletes older history at once.
- **Quit and Force Quit.** Quit works the way it does from the Dock, so apps can save your work; Force Quit asks for confirmation first. Critical system processes are protected, and a PID is re-checked before it is signalled so a reused PID is never hit.
- **Alerts.** You choose the CPU threshold and how long it must last. Memory-pressure alerts, quiet hours and per-app mute are included. Notifications carry Quit App and Mute This App actions.
- **Insights.** Runaway apps, plain-language memory advice (no "RAM cleaning") with a memory breakdown, and launch agents and daemons with a link to Login Items settings.
- **Storage.** Sizes of app caches, developer files and logs, plus files over 100 MB in a folder you choose. Pulse scans only when asked and only moves what you select to the Trash, after you confirm.
- **Widget, Control Center and Shortcuts.** A Mac Status widget (small and medium), a button that opens Pulse, and Shortcuts actions for the Mac's status, the top app, quitting it and pausing monitoring.
- **Pause.** Pause monitoring for an hour, four hours or until you resume. If macOS itself pauses Pulse (it does this to apps when memory runs out), Pulse says when and for how long.
- **Menu bar.** Live CPU and memory beside the Pulse glyph, side by side or stacked, or a small CPU graph of the last 75 seconds. The dropdown shows CPU with a trend line, a memory breakdown, network, battery, Mac power and (when it's raised) temperature, and the top 5 apps by CPU, memory or power. Clicking an app opens it in Activity; quitting one takes two clicks, and the list stops reordering while the pointer is over it.
- **Privacy.** No servers, accounts or analytics. Settings ▸ Privacy shows Pulse's own network connections right now and every one seen since it opened, with remote addresses (only oriv.dev, for update checks), Offline mode, which blocks that one too, the database location and size, Delete All History, and Pulse's own CPU and memory use.
- **Updates.** Sparkle checks `https://oriv.dev/pulse/appcast.xml` once a day once you allow it, downloads in the background and installs when Pulse quits. Settings ▸ General ▸ Updates turns checking and automatic install on or off; Oriv Pulse ▸ Check for Updates… checks now. Updates must carry Oriv's EdDSA signature and Developer ID. Only Release builds have a feed. See `docs/privacy.md`.

## Project layout

| Path | Contents |
| --- | --- |
| `Apps/OrivPulse` | The SwiftUI app: model, views, menu bar, settings, entitlements, assets and the Icon Composer icon |
| `Apps/OrivPulseWidgets`, `Apps/Shared` | The widget and Control Center button (a sandboxed extension), and code it shares with the app |
| `Packages/PulseKit/Sources/PulseCore` | Sampling (`libproc`, `sysctl`, Mach host statistics, IOKit power sources), attribution, quit safety, alert rules, formatting, the privacy inspector and the startup-item scanner |
| `Packages/PulseKit/Sources/PulseStore` | Local SQLite history using the system `libsqlite3`; minute aggregation, hourly roll-ups, retention and CSV export |
| `Packages/PulseKit/Sources/PulseDesign` | Design tokens and shared components, plus the Design Gallery |
| `Assets/Brand` | Logo, menu bar template and icon previews (see `Assets/Brand/README.md`) |
| `docs/` | Design system, privacy, releasing, and the changelog (`CHANGELOG.md`) |
| `scripts/release.sh`, `Config/release.env` | The release: runs OrivKit's release script (archive, Developer ID, notarize, DMG, feed entry) with Pulse's settings |

The project file is generated by XcodeGen from `project.yml`. Third-party dependencies: [Sparkle](https://sparkle-project.org) 2.10.1 (updates) only. Shared Oriv code comes from [OrivKit](https://github.com/orivdev/kit), pinned to an exact version: the design scale (`OrivDesign`, which `PulseSpacing`, `PulseRadius`, `PulseOutline` and the shared `PulseType` styles point to).

## Build and run

```sh
xcodegen generate
xcodebuild -project OrivPulse.xcodeproj -scheme OrivPulse -configuration Release \
  -destination 'platform=macOS' -derivedDataPath build/mac build
open "build/mac/Build/Products/Release/Oriv Pulse.app"
```

Debug builds use the bundle ID `dev.oriv.pulse.debug` and keep history in `~/Library/Application Support/Oriv Pulse Debug`, so their settings and history stay separate from Release. Local builds are signed ad hoc, so no Apple developer account is needed; they don't show Oriv Browser's site names, because macOS only lets apps from the same developer read Oriv's file without asking. `scripts/release.sh` makes the notarized Developer ID release (see `docs/release.md`).

Tests (Swift Testing). GitHub runs them, and a Release build, for every pull request (`.github/workflows/pulse-quality.yml`):

```sh
cd Packages/PulseKit && swift test
```

Launch arguments:

| Argument | Effect |
| --- | --- |
| `--background` | Start in the menu bar only |
| `--section apps` | Open on a given screen (`overview`, `activity`, `apps`, `processes`, `power`, `history`, `insights` or `storage`) |
| `--range 7d` | Open History, Power and the app inspector on a range (`1h`, `6h`, `24h`, `7d` or `30d`) |
| `--snapshot <dir>` | Debug builds only: render every screen in light and dark to PNG from an off-screen window, then quit. Add `--appearance light` or `dark` for one only |
| `--snapshot <dir> --accessibility` | Debug builds only: also write what VoiceOver would read on each screen, listing controls without a name |
| `--memory-test <times>` | Debug builds only: open and close the window that many times, printing Pulse's memory each time |
| `--sample-history` | Debug builds only: use 30 days of made-up history in a temporary file |

In Debug builds, Help ▸ Design Gallery shows every component.

## Measured cost (Release build, M2 Pro, 5-second sampling, about 650 processes)

CPU is the share of one core averaged over several minutes. Memory is the physical footprint
(what Activity Monitor's Memory column shows).

| State | CPU | Memory |
| --- | --- | --- |
| Menu bar only, showing CPU and memory | about 0.3% | about 21 MB |
| Menu bar only, icon only | about 0.12% | about 21 MB |
| Overview | about 0.9% | about 41 MB |
| Activity ▸ Apps (open apps) | about 0.8% | about 65 MB |
| Activity ▸ Processes (every process) | about 1.9% | about 77 MB |
| History, Insights | about 0.6–0.8% | about 43–81 MB |

After you close the window, macOS keeps much of what it used to draw it, so memory doesn't return to 21 MB
until Pulse is reopened. It levels off instead of growing: about 85 MB after six rounds with a Debug build
on the M2 Pro, and about 155 MB in everyday use on an M4 Pro.

How it stays light:

- **While no Pulse window or panel is on screen**, every process is scanned every 15 seconds instead of every 5. Per-process counters are cumulative, so history averages lose no accuracy. The menu bar numbers still update every 5 seconds from a cheap whole-Mac reading (about 0.1 ms).
- Background scans skip details that are only shown on screen: thread counts and free disk space.
- Sampling runs at utility priority, so macOS can schedule it on efficiency cores, and timers allow 10% tolerance so wake-ups can be coalesced.
- History is written in batches of five minutes while nothing is on screen, and app rows are only rewritten when they change.
- Live values are never animated, sparklines are drawn as shapes rather than charts, and app icons are cached as small bitmaps.

Pulse shows its own usage in the sidebar footer and in Settings ▸ Privacy.

## Known limits

- Usage of processes owned by root or other users is hidden by macOS without an admin helper. Those processes are still listed and marked with a lock.
- History only covers the time Pulse is running. Gaps from sleep, quitting or pausing are shown as gaps.
- When memory runs out, macOS can freeze any app, and Pulse can't prevent that or resume itself. Press ⌥⌘Esc to resume paused apps.
- The widget isn't live: macOS decides how often it updates, about every 15 minutes.
- Per-app network usage and per-app GPU usage aren't available through public APIs.
- Per-app power is an estimate based on macOS's per-process energy accounting and covers CPU work, not the display or most GPU work. Builds before this one read a counter (`ri_billed_energy`) that stays at zero for most work; that history is cleared once on upgrade.
- The battery's power meter refreshes about once a minute, so "Mac power now" is the average over the latest minute.

## Licence

Oriv Pulse is released under the [MIT License](LICENSE). The Oriv and Oriv Pulse names and icons identify official builds; if you distribute a modified version, please give it a different name and icon. Sparkle is under its own [licence](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE).
