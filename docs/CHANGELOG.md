# Oriv Pulse changelog

Each version's section is what the update window shows and what its GitHub release says.

## 1.3.0 (unreleased)

A clearer design on every screen, with the same features.

- **Overview says what's wrong and what to do.** Its headline follows the notices below it, and each notice has a button for the next step. The headline, the sidebar badge, the menu bar and the widget now agree.
- **History explains peaks.** Click Peak CPU to see which apps were busy at that moment. The memory scale ends at your Mac's own total, and unrecorded time is labelled. Power is one click away instead of always repeated.
- **Processes starts simpler.** It shows name, details, CPU, memory and app. Threads, PID and user are in the table's column menu. The process inspector now matches the one for apps, and only opens when something is selected.
- **Storage shows what's big.** Rows have size bars and app names, you can select a whole group of caches at once, and scanning shows what it's doing.
- **Power puts battery health beside your apps**, instead of at the bottom of the page.
- **The menu bar panel fits.** Nothing is cut off, and problems come first.
- **The widget answers "is my Mac OK?"** with a short status line.
- **Works in small windows.** Cards stack, tables drop secondary columns, and inspectors stay closed until you ask.
- **Fixed:** for a moment after opening, Pulse showed 0% everywhere and said everything looked normal. It now waits for a real reading, and gets one sooner on a very busy Mac.

## 1.2.0 (unreleased)

- **7 and 30 days.** History, Power and each app's usage chart now cover 7 and 30 days in hourly summaries, using what Pulse has recorded since you installed it. Click an hour to see which apps were busy in it, and export long ranges as CSV or JSON.
- **Says when macOS paused it.** When a Mac runs out of memory, macOS can freeze apps, Pulse included, until you resume them. Pulse now tells you when that happened and for how long, in Insights and History, instead of leaving an unexplained gap.
- **Storage.** A new section shows how much space app caches, developer files and logs use, and can find files over 100 MB in a folder you choose. You pick what to remove; Pulse asks first and only moves things to the Trash.
- **Mac Status widget** in small and medium, and a **Control Center button** that opens Pulse.
- **Shortcuts.** Get Mac Status, Get Top App, Quit Top App (asks first), Pause or Resume Monitoring, and Open Oriv Pulse.
- **Pause monitoring** for an hour, four hours or until you resume, from the menu bar or the Oriv Pulse menu.
- **Offline mode** in Settings ▸ Privacy blocks every connection, including update checks.
- **Processes** has an inspector, optional Power and Disk columns, and column choice from the table header. ⌘I shows the inspector and ⇧⌘P switches between apps and processes.
- **Narrower menu bar option** with CPU above memory, for MacBooks with a notch.
- **Low storage needs attention.** When less than 12% of your disk is free, Overview, Insights and the menu bar say so. Pulse sends no notification for it.
- **Fixed:** Overview could say "Everything looks normal" while one of its tiles showed a warning, and critical memory pressure was amber instead of red in the menu bar.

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
