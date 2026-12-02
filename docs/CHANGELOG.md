# Oriv Pulse changelog

Each version's section is what the update window shows and what its GitHub release says.

## 1.1.1 (2026-12-02)

- **Helper processes say what they do.** Processes that macOS and WebKit start for an app, such as `com.apple.WebKit.GPU`, now have a plain description: Web page, Web networking, Web graphics and media, macOS audio helper, or macOS helper.
- **Oriv's other web processes are explained.** A web process Oriv doesn't list is labelled "No website: start page, private tab or spare". Private tabs are still never shared.

## 1.1.0 (2026-12-01)

- **Release notes in the update window.** When an update is available, Pulse shows what's new in it instead of loading its GitHub page.
- **Animations match Oriv Browser.** The selection bar and notices use the same, slightly quicker timing as Oriv, and with Reduce Motion on, they cross-fade.
- **Built on OrivKit.** Pulse now shares its design scale and its release process with Oriv Browser.
- **Correction:** site names for Oriv Browser tabs need Oriv 0.30.5 or later, not 0.30.4 as the 1.0.1 notes said.

## 1.0.1 (2026-11-30)

- **Oriv Browser tabs by site.** Oriv's "Oriv Web Content" processes are now labelled with the sites they show, such as `github.com, youtube.com`, so you can see which tab is using CPU or memory. This needs Oriv 0.30.5 or later. Private tabs are never included, and the names stay in memory, never in history. Safari and Chrome don't share this with other apps.
- **Quitting from scripts saves history.** When Pulse is stopped with `kill` or by an installer, it now quits normally and saves the minutes not yet written.

## 1.0.0 (2026-11-30)

The first release of Oriv Pulse.

- **Overview, Activity, Power, History and Insights**: CPU, memory and power for every app and process, with Chromium and Electron helpers labelled by job and commands shown with their folder.
- **Power**: whole-Mac power from the battery's meter, per-app energy, what's keeping your Mac awake, and battery health.
- **History**: minute-by-minute detail for 24 hours, and hourly summaries for 7 days to 1 year, with CSV and JSON export.
- **Menu bar**: live CPU and memory, or a small CPU graph, with the top apps and two-click quit.
- **Alerts** for sustained high CPU and memory pressure, with quiet hours.
- **Automatic updates** with Sparkle, checked once a day after you allow it.
