# Oriv Pulse 1.3 — Design Review

**Scope:** Full surface-by-surface and whole-app product design review of Oriv Pulse 1.2 (branch `pulse-1.2`, commit `070c37f`), audited against the SwiftUI source and 1.2 Debug captures in Light, Dark and widget surfaces.  
**Product goal:** Open Pulse, know in two seconds whether the Mac is fine, and if it isn't, understand what caused it and what to do—while staying native to macOS 26 (Liquid Glass), private, honest and lightweight (~0.3% idle CPU, ≤ 2% open).

---

## 1. Surface-by-Surface Review

### 1.1 Overview
*Files: `Apps/OrivPulse/Views/OverviewView.swift`, `Packages/PulseKit/Sources/PulseDesign/Components.swift` · Captures: `overview-light.png`, `overview-dark.png`*

**What works**
- **Calm default posture.** The single-line `StatusStrip` (`OverviewView.swift:31–81`) and badge-free healthy tiles (`Components.swift:267`) let a healthy Mac read calmly without five repeating green pills.
- **Four balanced vitals.** CPU, Memory, Power and Disk all fill their `28 pt` footer slot purposefully (`Sparkline`, `MemoryCompositionBar`, `Sparkline`, `UsageBar`), keeping all four cards uniform in height (`OverviewView.swift:115–145`).
- **`CoreClusterView` (`Meters.swift:127–168`).** Splitting Efficiency and Performance cores with proportional cluster widths is immediately legible in both Light and Dark modes (`overview-light.png`, `overview-dark.png`).
- **Clickable top apps.** Clicking any row in `TopAppsCard` opens that app in Activity (`OverviewView.swift:269`), fulfilling progressive disclosure.

**What doesn't**
1. **Headline contradicts the tiles.** `StatusStrip.headline(_:)` (`OverviewView.swift:69–80`) checks `attention`, `memory.pressure >= .warning`, and `thermal >= .serious`, but **ignores `diskFreeFraction` and `system.cpu.total`**. In both `overview-light.png` and `overview-dark.png`, the Disk tile displays an amber `Elevated` badge while the headline right above it displays a green checkmark saying `"Everything looks normal"`.
2. **Power tile detail truncates at 1280 × 820.** `energyDetail(_:)` (`OverviewView.swift:148–156`) outputs `"Whole Mac · Battery 80%, plugged in"` (or `"Whole Mac · Battery 80%, 6h 12m left"`), which clips to `"Whole Mac · Battery 80%, plugged..."` in both `overview-light.png` and `overview-dark.png`.
3. **Wording mismatch between Power tile and `This Mac`.** Power says `"plugged in"` (`OverviewView.swift:153`) while `This Mac` says `"On power"` (`OverviewView.swift:335`) and `PowerView` says `"Plugged in"` (`PowerView.swift:165`).
4. **Dead right margin and excessive horizontal gap in `TopAppsCard`.** In `AppRankingRow` (`OverviewView.swift:247–262`), the hover-only Quit button is hidden via `.opacity(hovering && app.isControllable ? 1 : 0)`, which still reserves ~20 pt of empty space on the right edge. Consequently, the right-aligned memory column sits misaligned from the `CPU | Memory | Power` picker above (`overview-light.png`). Meanwhile, at 1280 px, there is a ~240 pt blank gap between short app names and the `56 pt` `UsageBar`.
5. **Ragged bottom alignment.** `TopAppsCard` (6 rows + link) and `ThisMacCard` sit in an `HStack(alignment: .top)` with noticeably mismatched heights (`overview-light.png`, `overview-dark.png`).
6. **`TopAppsCard` shows ungrouped background/system daemons under the heading `"Top apps"`.** `OverviewView.swift:208` ranks `model.snapshot.apps` unfiltered, so system daemons appear alongside user apps with generic terminal/gear icons while `StatusStrip` says `"9 apps open"`—mildly confusing when someone sees `"Top apps"` full of daemons.
7. **Hover-only Quit has no keyboard focus visibility.** While VoiceOver has `.accessibilityAction(named: "Quit")`, sighted keyboard users (Full Keyboard Access) cannot see a Quit affordance without hovering.
8. **Empty/single-sample sparklines look like a flat horizontal bar.** When only 1–2 live points exist (e.g. shortly after launch), `SparklineShape` (`Components.swift:212–237`) draws a flat line near the top of the scaled floor, visually mimicking a steady plateau (`overview-light.png`).
9. **Breaks at `900 × 600`.** At `709 pt` detail width (`661 pt` inner), `VitalTiles` creates a **3 + 1 orphan row** (`Disk` alone on row 2), and `TopAppsCard` + `ThisMacCard` (`minWidth: 300`) leaves only `~57 pt` for app names in `TopAppsCard` (see §2.11).

**Changes**
- Make `StatusStrip.headline(_:)` reflect every elevated/critical tile condition (including low disk space and high system CPU) with plain action-oriented copy (e.g. `"Low disk space"` + a subtle `"Review Storage"` link when disk is elevated/critical).
- Shorten Power tile detail to `"Whole Mac · 80% plugged in"` / `"Whole Mac · 80% · 6h 12m"` so it never truncates at any width, and standardize `"Plugged in"` across Overview, Power and Menu Bar.
- In `AppRankingRow`, align numbers flush right when idle and swap/overlay the compact Quit pill on hover or focus so the right edge lines up with the header picker.
- Equalise `TopAppsCard` and `ThisMacCard` height (`fixedSize` / aligned grid) and stack them vertically below `780 pt` detail width; switch `VitalTiles` to a clean 2×2 grid below `860 pt` detail width.
- Add a quiet category tag (e.g. `System` / `Background` secondary caption or subtle subtitle `"All running apps and services"`) or an optional filter hint so users aren't surprised when a daemon tops CPU.

---

### 1.2 Activity ▸ Apps & App Inspector
*Files: `Apps/OrivPulse/Views/AppsView.swift` · Captures: `apps-light.png`, `apps-dark.png`*

**What works**
- **Defaulting to `Open Apps`** (`PulseModel.swift:127`) immediately separates Pulse from Activity Monitor's noisy process wall (`apps-light.png`, `apps-dark.png`).
- **5 clean default columns** (`Name`, `CPU`, `Memory`, `Power`, `Processes`) fit cleanly beside the `340 pt` inspector at 1280 × 820 with zero clipping, and `TableColumnCustomization` lets power users opt into `Threads`, `Disk` and `Type` (`AppsView.swift:41–96`).
- **`QuietValue` (`AppsView.swift:136–151`)** replaces zero Power/Disk values with a calm tertiary `"—"` (`apps-light.png`).
- **Inspector layout (`AppDetailView`)** puts icon, bundle ID, uptime, actions (`Quit…`, Finder, Mute), neutral 2×2 stat cards, history and process list in one logical flow with no candy-colored KPI text.

**What doesn't**
1. **Two stacked segmented pickers inside the narrow 340 pt inspector.** `AppDetailView.historySection` (`AppsView.swift:276–285`) places `[CPU | Memory | Power]` right above `[1h | 6h | 24h | 7d | 30d]` (`apps-light.png`, `apps-dark.png`). Stacked segmented controls create visual stutter and eat vertical height before the chart even starts.
2. **Search field lands over the inspector column in macOS 26.** `.searchable(text: $search, placement: .toolbar, prompt: "Search apps")` (`AppsView.swift:106`) places the search box in the inspector's top bar (`apps-light.png`), visually associating it with the selected app's inspector rather than the table on the left.
3. **No empty-search feedback.** When a search query matches nothing, the `Table` renders blank zebra-striped rows with no `PulseEmptyState` (`AppsView.swift:41–133`).
4. **CPU inline bar (`32 pt`) is too short to distinguish low-to-moderate loads.** At `0.9%` or `3.7%` (`apps-light.png`, `apps-dark.png`), `UsageBar(fraction: app.cpuPercent / 100)` renders a 1 px sliver; and at `200%` (2 cores) it clips identically to `100%` with no visual hint of multi-core load.
5. **Empty-history state inside inspector lacks visual structure.** When no hourly data exists yet (`apps-light.png`), bare text `"Hourly summaries appear once Pulse has run past the end of an hour."` floats unframed above `Processes (1)`, collapsing the chart zone.
6. **Inspector `Processes` rows lack a direct hover/inline action and subtle visual separation.** Each process row (`AppsView.swift:329–349`) hides `"Quit Process…"` exclusively inside a right-click context menu.
7. **Table clips at `900 × 600` when inspector is open.** `409 pt` remaining table width cannot fit `470 pt` minimum columns (`AppsView.swift:41–77`).

**Changes**
- Replace the stacked segmented pickers in `AppDetailView` with a single header row: `Usage` + compact metric menu or segmented `[CPU | Mem | Power]` + compact range menu (`24h ▾`)—or metric segmented + quiet underline/pill range chips—freeing ~34 pt of vertical room.
- Wrap the empty-history message inside a fixed-height (`110 pt`) subtle recessed chart frame so switching ranges never jolts the `Processes` list up and down.
- Add a `.overlay` `PulseEmptyState` when `rows.isEmpty` (`"No Matching Apps"` with a `"Clear Search"` button when searching, or `"Measuring…"` on first reading).
- Auto-collapse the inspector (or let it overlay/stay closed by default) at narrow window widths (`< 1020 pt`) so `900 × 600` keeps all 5 columns unclipped.
- Document the `.searchable` placement nuance (either keep system placement as standard Tahoe HIG or add an explicit toolbar search item scoped to the content pane if macOS 26 allows; don't fight the system if it breaks native toolbar glass).

---

### 1.3 Activity ▸ Processes, Process Inspector & Selection Action Bar
*Files: `Apps/OrivPulse/Views/ProcessesView.swift` · Captures: `processes-light.png`, `processes-dark.png`*

**What works**
- **Quiet subtitle for restricted processes** (`ProcessesView.swift:150`) replaces the old roadmap banner cleanly (`"668 processes · 207 hidden by macOS"`).
- **Rich `Details` column** (`ProcessesView.swift:62–66`) surfaces helper job labels, command + working folder and Oriv Browser sites.
- **Floating Liquid Glass `SelectionActionBar`** (`ProcessesView.swift:198–218`) is a textbook macOS 26 control-layer overlay, and `ToastView` (`RootView.swift:120`) explicitly clears it by `52 pt` so glass never stacks on glass.
- **`ProcessDetailView`** (`ProcessesView.swift:221–289`) gives clear `Now` and `About` grouped sections with copyable path, parent PID and `"Show App"` jump-back.

**What doesn't**
1. **Severe column clipping at 1280 × 820 (confirmed in both `processes-light.png` and `processes-dark.png`).** Because **8 columns are visible by default** (`Name`, `Details`, `CPU`, `Memory`, `Threads`, `PID`, `User`, `App` — total ideal width `958 pt`, min `636 pt`) and `showActivityInspector` defaults to `true` (`340 pt`), the table only has `~720 pt`. In both captures, `App` is sliced in half at the inspector divider, `User` truncates on every single row, and `Details` truncates to unreadable fragments.
2. **Default open empty inspector wastes 340 pt.** Switching from `Apps` to `Processes` leaves `showActivityInspector = true` with an empty selection, displaying a giant blank `"No Process Selected"` pane (`processes-light.png`, `processes-dark.png`) that crushes the table for zero benefit.
3. **Inconsistent table style compared to `AppsView`.**
   - `ProcessesView` doesn't use `QuietValue` for `0%` CPU or `0` threads (`ProcessesView.swift:72–88`); every idle process shows bright `"0%"` or `"0.1%"` at full primary weight.
   - `ProcessDetailView` uses `.formStyle(.grouped)` (`ProcessesView.swift:281`), whereas `AppDetailView` uses a custom `ScrollView` with `PulseCard`-like 2×2 stat tiles (`AppsView.swift:180–266`). Switching between Apps and Processes gives two completely different inspector visual languages!
4. **No `"Clear"` / deselect affordance on `SelectionActionBar`.** When 3 processes are selected, the floating pill shows `"3 selected | Quit…"` with no `×` / `"Deselect"` button (only Esc or clicking outside), and no quick `"Inspect"` cue when 1 process is selected.
5. **No empty-search state** when `model.processSearch` matches zero rows.

**Changes**
- **Reduce default visible columns from 8 to 5** (`Name`, `Details`, `CPU`, `Memory`, `App`), moving `Threads`, `PID` and `User` to `.defaultVisibility(.hidden)` (still one right-click away via `TableColumnCustomization`, and always visible in `ProcessDetailView`). Now all 5 columns breathe with zero clipping even with the inspector open at 1280 × 820!
- **Show `ProcessDetailView` using the same inspector grammar as `AppDetailView`** (header with app/process icon + actions + 2×2 stat grid for CPU / Memory / Power / Threads + `About` key-value card), uniting Activity's two inspectors.
- **Hide the inspector by default when nothing is selected in Processes** (or track `showAppsInspector` and `showProcessInspector` separately, opening on row double-click / `⌘I`).
- Add a quiet `×` deselect button to `SelectionActionBar` and use `QuietValue` for negligible CPU/memory values.

---

### 1.4 Power
*Files: `Apps/OrivPulse/Views/PowerView.swift` · Captures: `power-light.png`, `power-dark.png`*

**What works**
- **Honest measurement disclosure.** Clear distinction between whole-Mac battery meter (`"Measured by the battery's power meter"`) and per-app macOS estimates (`"The display and other hardware aren't counted, so apps add up to less than the whole Mac"`).
- **`Keeping your Mac awake` (`PowerView.swift:179–260`)** translates cryptic `pmset` sleep assertions into plain human language (`"Keeps the display on for …"` / `"Keeps the Mac awake for … via …"`), grouped by app.
- **Equatable chart isolation** (`PowerHistoryCharts`, `PowerView.swift:93–138`) prevents live ticks from redrawing historical charts.

**What doesn't**
1. **Weak top KPI hierarchy.** `PowerSummary` (`PowerView.swift:141–176`) sits unframed on the window background with `PulseType.headline` (`13 pt`) values (`11.4 W`, `12.2 W`, `6.6 kWh`, `80% · Plugged in`). Compare with `Overview`'s bold `26 pt` tiles—Power opens with whispered numbers (`power-light.png`, `power-dark.png`).
2. **Chart Y-axis formatting noise.** `20.0 W` and `10.0 W` show unnecessary `.0` decimals (`power-light.png`), while `0 W` has none.
3. **Wildly mismatched two-column card heights** (`Using the most power now` vs `Keeping your Mac awake`, `power-light.png`) and **unexplained ~600 px blank canyon** inside `Energy used by apps` (`PowerView.swift:263–290`) where app names sit on the far left and tiny `56 pt` pink bars sit on the far right (`power-light.png`, `power-dark.png`).
4. **No interactive hint or Quit action in `Keeping your Mac awake` or `Energy used by apps`.** Rows in `KeepingAwakeList` (`PowerView.swift:245`) and `EnergyUseList` (`PowerView.swift:283`) are clickable via `.onTapGesture`, with **zero hover background, zero disclosure chevron, and zero Quit option**—and `Using the most power now` repeats the dead-right-margin Quit bug from `AppRankingRow`.
5. **Major content overlap with `History`.** `Mac power` chart in `PowerView` (`power-light.png`) is a pixel-for-pixel duplicate of `Mac power` in `HistoryView` (`history-light.png`).
6. **`Battery health` is buried below the fold** (`PowerView.swift:59–61`) and isn't even visible in the 1280 × 820 captures (`power-light.png`, `power-dark.png`), even though battery health is one of the primary reasons people open Power.
7. **Breaks at `900 × 600`.** The 2-column `HStack` (`PowerView.swift:32–49`) crushes `Using the most power now` app names down to `~32 pt`.

**Changes**
- Upgrade `PowerSummary` into a clean 4-card (or unified segmented-card) KPI strip with `PulseType.metricMedium` (`17 pt`–`22 pt`) numerals so Power opens with clear visual weight.
- Use whole-watt axis labels (`0 W`, `10 W`, `20 W`) on `TimelineChart` when values are `≥ 10 W` or whole numbers.
- Place **`Energy used by apps`** alongside **`Battery health`** (or place `Keeping your Mac awake` + `Battery health` stacked in a right column beside `Using the most power now` + `Energy used by apps` in a wider left column). This solves three problems at once: brings `Battery health` above/near the fold, eliminates the 600 px blank canyon in `Energy used by apps`, and balances the two-column heights!
- Add hover highlight + subtle right-edge affordances (chevron / Quit on hover for active apps) to `KeepingAwakeList` and `EnergyUseList`, and stack columns vertically below `780 pt` detail width.
- Clarify the role split with History: **Power** owns live power, battery level, sleep assertions, energy-by-app and battery health; **History** keeps CPU + Memory primary, with Power as a collapsible/selectable metric or compact synchronized chart so the two screens don't feel copy-pasted.

---

### 1.5 History & Moment Inspector
*Files: `Apps/OrivPulse/Views/HistoryView.swift`, `Packages/PulseKit/Sources/PulseDesign/Components.swift` · Captures: `history-light.png`, `history-dark.png`*

**What works**
- **Honest gap shading** (`TimelineChart`, `Components.swift:345–350`) clearly marks sleep / not-running stretches in light grey/charcoal bands (`history-light.png`, `history-dark.png`) so missing data never looks like `0%`.
- **Smart Day-1 range fallback** (`HistoryView.swift:158–161`) defaults to `1h` when `< 90` minutes exist so new users don't stare at a 12 px sliver.
- **Docked `.inspector` for Moment** prevents the old layout-bouncing `SpikeCard`.
- **Duplicate bundle-ID disambiguation** in `UsageTable` (`HistoryView.swift:300, 326–328`).

**What doesn't**
1. **Empty `Pick a Moment` inspector steals 300 pt by default (`history-light.png`, `history-dark.png`).** `showMoment = true` on initial open (`HistoryView.swift:17`), so a third of the screen is an empty grey pane saying `"Pick a Moment"` before the user has clicked anything—squeezing the charts and pushing `Top apps` completely below the fold.
2. **Memory Y-axis stops at `15 GB` on a `16 GB` Mac (`history-light.png`, `history-dark.png`).** Swift Charts `.automatic(desiredCount: 3)` over `0...16` picks ticks `0, 5, 10, 15`, leaving the top `1 GB` unlabelled and visually confusing when the subtitle reads `"Peak 10.79 GB of 16 GB"`.
3. **No clear visual legend for shaded unrecorded bands.** In `history-light.png` / `history-dark.png`, the vertical grey/dark bands for overnight sleep look crisp, yet nothing on the chart itself explains what the shaded stripes mean (the explanation is hidden inside a `.help` tooltip on `"Recorded"` in `SummaryStrip`, `HistoryView.swift:194`).
4. **Three full-height stacked charts push `Top apps` and `Alerts` completely below the fold.** At 820 px height, the user sees `CPU`, `Memory used`, and half of `Mac power` (`history-light.png`), and has to scroll past 600+ px to reach `Top apps` or `Alerts`.
5. **Summary strip values are undersized (`13 pt`) and overflow at `900 × 600`.** Five horizontal items in an `HStack(spacing: 24)` (`HistoryView.swift:184–197`) blow past the `401 pt` width at `900 × 600` when the inspector is open.
6. **`UsageTable` (`HistoryView.swift:257–346`) has zero hover state, no dividers/banding, no `QuietValue` dashes, and overflows horizontally at `900 × 600`.** Eight columns inside a `Grid(horizontalSpacing: 16)` cannot fit in narrow widths and make left-to-right eye tracking hard.
7. **Moment Inspector (`HistoryView.swift:208–253`) shows bare unstyled text lines** (`CPU 22% · peak 64%`, `Memory 10.78 GB`, `Power 11.4 W`) instead of compact metric pills/tiles, and clicking a point has no `"Clear selection"` button or next/previous spike shortcut (like `"Jump to peak"`).
8. **Hover/click selection isn't visually distinct from the peak.** Clicking a point shows a popover annotation directly inside the chart *and* updates the inspector, which duplicates the same numbers in two places while obscuring neighboring peaks.

**Changes**
- **Start with Moment Inspector collapsed (`showMoment = false`) and auto-open it on chart click** (with a subtle `"Click any point on a chart to inspect that moment"` hint + a clickable **`Peak CPU`** stat in `SummaryStrip` that jumps directly to the peak moment and opens the inspector!). That gives charts and `Top apps` full width on arrival and makes `"What caused the peak?"` a single click!
- **Add a subtle inline gap key** in the top card header or summary strip (`[▒] Shaded = asleep or Pulse not running`) so first-time readers understand the bands immediately without hunting for a tooltip.
- **Snap Memory Y-axis ticks to binary fractions of RAM** (`0, 4, 8, 12, 16 GB` for 16 GB; `0, 8, 16, 24, 32 GB` for 32 GB, etc.).
- **Tighten chart heights slightly** (`148 pt` CPU, `132 pt` Memory, or offer a compact chart-metric filter `[All | CPU | Memory | Power]`) so `Top apps` peeks above the fold on 1280 × 820.
- **Upgrade `UsageTable`** with subtle row hover highlight, hairline row separators, `QuietValue` dashes for zero Energy, and responsive column hiding below `760 pt` (hiding `Avg CPU`, `Avg memory` and `Active` on narrow widths while keeping `App`, `CPU time`, `Peak CPU`, `Peak memory`, `Energy`).
- **Polish `MomentInspector`** with a compact 3-up metric strip (CPU / Memory / Power with colour dots), a subtle `"Clear"` button, and usage bars beside the responsible apps.

---

### 1.6 Insights
*Files: `Apps/OrivPulse/Views/InsightsView.swift` · Captures: `insights-light.png`, `insights-dark.png`*

**What works**
- **Honest memory explanation.** `"Memory is healthy. macOS keeps free memory busy as a cache on purpose, so a high 'used' number is normal and there's nothing to clean."` (`InsightsView.swift:83`) directly embodies Pulse's anti-scareware ethos.
- **`MemoryCompositionBar` with legend (`insights-light.png`, `insights-dark.png`)** makes App, Wired, Compressed, Cached and Swap immediately understandable.
- **`Starts automatically`** surfaces launch agents and daemons with direct links to `Open Login Items…` and each plist in Finder.

**What doesn't**
1. **Violates Pulse's own `"Status only when it matters"` rule twice.**
   - `Memory` card displays a green `StatusBadge(.normal, text: "Pressure normal")` (`InsightsView.swift:41–42`) even when memory is completely healthy (`insights-light.png`, `insights-dark.png`).
   - `Starts automatically` displays bright green `StatusBadge(.normal, text: "Running")` pills on every running daemon (`InsightsView.swift:109`), turning a calm list into a wall of green badges (`insights-light.png`).
2. **Duplicate `Needs attention` and `Largest apps` content.** `Needs attention` (`InsightsView.swift:31–37`) duplicates `Overview`'s `StatusStrip` verbatim, and `Largest apps` (`InsightsView.swift:50–51`) duplicates `Overview`'s `Top apps` (Memory tab) with the same 500 px blank horizontal gap and misaligned right margin (`insights-light.png`).
3. **`macOS paused Oriv Pulse` banner lives ONLY here (`InsightsView.swift:15–30`).** Because it doesn't appear on `Overview` or trigger a sidebar badge, most users will never see it unless they happen to visit `Insights`.
4. **`Starts automatically` lacks summary metadata, grouping and filtering.** There is no count (`"18 items · 6 running"`), no filter (`All | Running | Always running`), raw plist identifiers (`com.example.agent`) are visually noisy, `0% · 1.2 MB` / `0% · —` doesn't use quiet formatting, and the subtitle wraps with a lone orphan word (`"Background."`, `insights-light.png`).
5. **Startup scan flashes `"No launch agents or daemons found."`** briefly on first open before `.task` finishes (`InsightsView.swift:62–76`), because there is no loading state.
6. **In Dark Mode, `MemoryCompositionBar`'s `Cached files` dot (`Color.secondary.opacity(0.3)`) is very faint** (`insights-dark.png`).

**Changes**
- Remove the green `Pressure normal` pill when pressure is normal (replace with quiet secondary text `"Pressure normal"`, keeping `StatusBadge` strictly for `Elevated` / `Critical`).
- Replace the loud green `✓ Running` pills on startup rows with a quiet secondary status dot + text (`● Running`, using `.secondary` or muted green dot only, with `QuietValue` for `0%` CPU).
- Add a header count & compact filter (`All | Running`) to `Starts automatically`, plus a subtle loading placeholder while `StartupItemScanner.scan()` runs, and tighten the subtitle so it never leaves an orphan word.
- Surface `systemPause` (`macOS paused Oriv Pulse`) on **Overview** as well (and include it in the sidebar badge count) so it is never missed, keeping Insights as the place for deeper explanation and Memory/Startup diagnostics.
- Fix the `AppRankingRow` horizontal gap / right-margin alignment in `Largest apps` (via the shared `AppRankingRow` fix).

---

### 1.7 Storage (Not Scanned, Results, Selection)
*Files: `Apps/OrivPulse/Views/StorageView.swift`, `Apps/OrivPulse/Model/StorageModel.swift` · Captures: `storage-light.png`, `storage-dark.png`*

**What works**
- **Safety-first, transparent design.** Nothing is scanned until requested, items in use by running apps are disabled with `"In use. Quit its app first."`, everything moves to the Trash (never deleted), and personal `Large files` carry an explicit warning in the confirmation dialog (`StorageView.swift:92–96`).
- **Clean category explanations** (`StorageScanner.swift:18–25`) explain what caches, developer files, logs and large files are in plain English.
- **Floating glass selection bar** (`StorageView.swift:56–69`) summarizes count + total bytes and offers `Move to Trash…` (`⌘⌫`), properly coordinating `model.hasFloatingBar` so `ToastView` sits above it.

**What doesn't**
1. **Not-scanned empty state has NO action button!** (`StorageView.swift:17–20`). A first-time visitor opens `Storage`, reads `"See What's Using Space — Pulse measures caches, developer files and logs in your home folder..."`, and sees **no `"Scan Now"` button** inside the empty state! They have to guess that the unlabeled `arrow.clockwise` icon in the top-right toolbar triggers the first scan.
2. **Ambiguous icon-only toolbar buttons (`storage-light.png`, `storage-dark.png`).** Both `"Find Large Files…"` (`doc.badge.ellipsis`) and `"Scan"` (`arrow.clockwise`) render icon-only in the macOS 26 toolbar (`StorageView.swift:41–53`). Neither icon communicates its action without hovering for a tooltip.
3. **No proportional size bars in category rows (`storage-light.png`, `storage-dark.png`).** Every row has 600+ px of empty space between the folder name and the byte size, making it hard to tell at a glance that the #1 item (`4.73 GB`) accounts for almost half of the entire `9.91 GB` category!
4. **No item count or `"Select All"` / `"Clear"` in category headers or selection bar.** A user reviewing 21 caches has to click checkboxes one by one, and once 8 items are selected, there is no `"Clear"` button on the floating selection bar to deselect them.
5. **No scanning progress feedback inside the content area.** While `storage.isScanning` is true, the empty state disappears (`StorageView.swift:17`) leaving a completely blank page under `DiskCard` with only `"Scanning…"` in the tiny window subtitle!
6. **Low-contrast checkboxes in inactive/dark views** (`storage-dark.png`), and `DiskCard` shows two-decimal precision (`48.05 GB` of `460.43 GB`) which is slightly noisier than `48.1 GB of 460 GB`.

**Changes**
- Put prominent, unmistakable actions right inside the **not-scanned empty state**: `[ Scan Caches & Developer Files ]` (`.borderedProminent` tinted with brand teal) and `[ Find Large Files… ]` (`.bordered`).
- Add a clean **scanning state card** (indeterminate `ProgressView` + `"Measuring caches, developer files and logs…"` + `"Stop"` button) so scanning never shows a blank page.
- Label toolbar actions explicitly (`Label("Find Large Files…", ...)` with `.labelStyle(.titleAndIcon)` or clear text buttons `"Large Files…"` and `"Scan"` / `"Scan Again"`).
- Add a subtle inline `UsageBar` (`56 pt`, `MetricKind.disk.color`) beside each item's size, add item count (`"21 items · 9.91 GB"`) and a quiet `"Select All"` / `"Deselect"` link per category (skipping in-use items and never offering bulk-select on `Large files` for safety!), plus a `"Clear"` button in the floating selection bar.

---

### 1.8 Menu Bar Label (All Options) & Dropdown
*Files: `Apps/OrivPulse/Views/MenuBar/MenuBar.swift` · Captures: `menubar-light.png`, `menubar-dark.png`, `menubar-graph-*.png`, `menubar-stacked-*.png`*

**What works**
- **All 6 label modes + paused state** (`cpuAndMemory`, `stacked`, `cpu`, `memory`, `cpuGraph`, `iconOnly`, plus `paused`) cover every preference from minimalist (`0.12%` CPU) to data-rich, using monospaced digits and template images (`menubar-graph-*.png`, `menubar-stacked-*.png`).
- **Pointer-freeze on hover (`MenuBarAppList`, `MenuBar.swift:190–208`)** + **two-click inline Quit confirmation (`MenuBarAppRow`, `MenuBar.swift:225–234`)** with a 4-second auto-cancel is genuinely thoughtful macOS craft.
- **No glass-on-glass in the footer.** `.borderedProminent` tinted with brand teal + `.bordered` Settings and `···` overflow menu (safely tucking `"Quit Oriv Pulse"` away from accidental clicks) follows macOS 26 Liquid Glass rules cleanly.
- **Paused banner (`MenuBar.swift:87–96`)** is concise, honest and directly actionable with `"Resume"`.

**What doesn't**
1. **Telemetry line truncates in Light Mode (`menubar-light.png`).** `↓ 198 kB/s  ↑ 13 kB/s  ·  Battery 80%  ·  11.4 W  ·  Thermal w...` clips `"Thermal warm"` right at the edge because `telemetry(_:)` (`MenuBar.swift:150–158`) joins up to 4 multi-word items into a single `.lineLimit(1)` string inside `332 pt` inner width! (If `charging` is also present, `"Battery 80% charging"` pushes `11.4 W` and `Thermal` completely off the edge!)
2. **Dead right margin in Top apps (`menubar-light.png`, `menubar-dark.png`).** Just like `Overview`, `MenuBarAppRow` (`MenuBar.swift:241–250`) hides the Quit button with `.opacity(hovering ? 1 : 0)`, wasting `~22 pt` on the right edge, misaligning the memory column from `"All good"` / `"Pressure normal"` / `CPU | Memory | Power`, and forcing earlier truncation of app names.
3. **Bug: Critical memory renders amber `.elevated` badge in header (`MenuBar.swift:76`).** `StatusBadge(.elevated, text: first.kind == .memoryPressure(.critical) ? "Memory critical" : "Needs attention")` passes `.elevated` instead of `.critical`!
4. **Silent omission of multiple attention items.** `MenuBar.swift:44` only renders `model.attention.first`; if 2 items need attention, the user sees no `"+1 more"` cue.
5. **Stacked label width tight for 3-digit CPU (`MenuBar.swift:324–340`).** At `43 pt` width, `"CPU"` + `"100%"` leaves ~0 px gap between label and number. Widening to `46 pt` gives breathing room even at `100%`.
6. **Empty app list on first reading.** When `snapshot.apps` is empty during the first 2 seconds, `MenuBarAppList` renders nothing under `"Top apps"`.
7. **Toast inside `MenuBarPanel` can overlap the footer buttons.** `ToastView` (`MenuBar.swift:67`) uses `.padding(.bottom, PulseSpacing.xl)` (`24 pt`), placing it directly over `"Open Oriv Pulse"` and Settings buttons when quitting an app from the menu bar!

**Changes**
- Compact the telemetry strip cleanly into a 2-column or symbol-led strip (`↓ 198 kB/s ↑ 13 kB/s` on left, `80% · 11.4 W` on right, and a subtle warm/hot indicator pill only when thermal ≥ `serious`, since `fair`/"Warm" is normal on Apple Silicon and shouldn't crowd the line!).
- Fix `MenuBarAppRow` right-edge alignment by using an overlay/swap for the hover Quit button (and keeping `confirming` inline).
- Fix `MenuBar.swift:76` to pass `.critical` when `first.kind == .memoryPressure(.critical)`, and show `"+N more"` link to Overview when `model.attention.count > 1`.
- Offset `ToastView` inside `MenuBarPanel` (or anchor it above the footer divider) so it never covers `"Open Oriv Pulse"`.
- Widen `StackedReading` from `43 pt` → `46 pt`, and add a quiet `"Measuring…"` row when `shown.isEmpty`.

---

### 1.9 Settings (General, Menu Bar, Alerts, Privacy, Acknowledgements)
*Files: `Apps/OrivPulse/Views/Settings/SettingsView.swift`, `Apps/OrivPulse/Views/Settings/AcknowledgementsView.swift` · Captures: `settings-light.png`, `settings-dark.png`, `settings-privacy-light.png`, `settings-privacy-dark.png`*

**What works**
- **Live `MenuBarPreview` (`SettingsView.swift:294–329`)** turns the Menu Bar tab into an immediate, zero-guesswork configuration experience.
- **Privacy tab (`PrivacySettings`)** is a standout trust feature: live socket count, every connection seen since launch, Offline mode toggle, clickable database path, retention picker, Delete All History confirmation, and Pulse's own CPU/memory.
- **Alerts tab (`AlertSettings`)** cleanly exposes CPU threshold (with clear `"100% is one full CPU core"` explanation), duration, memory pressure, quiet hours and muted apps.

**What doesn't**
1. **Inconsistent section footer placement (`settings-light.png` vs `settings-privacy-light.png`).**
   - `GeneralSettings` (`SettingsView.swift:48–62`) and `MenuBarSettings` (`SettingsView.swift:136`) and `AlertSettings` (`SettingsView.swift:174`) use native `Section { ... } footer: { ... }` (text sits outside the grouped card).
   - `PrivacySettings` (`SettingsView.swift:245–247` and `266–268`) puts both explanatory paragraphs **inside** the grouped card as fake rows separated by dividers (`settings-privacy-light.png`, `settings-privacy-dark.png`)!
2. **Privacy tab overflows the default Settings height (`settings-privacy-light.png`, `settings-privacy-dark.png`).** `SettingsView` sets `minHeight: 420`, and even at `640 px` in the snapshot, `Pulse's own usage ▸ Memory` was clipped off the bottom!
3. **`Stored at` path looks technical and can truncate mid-path (`settings-privacy-light.png`).** Using `.truncationMode(.middle)` or a clean `"Show in Finder"` trailing button alongside the abbreviated path (`~/Library/Application Support/Oriv Pulse`) avoids awkward raw path clipping.
4. **Alerts tab doesn't disable child controls when `"Send alerts"` is off (`SettingsView.swift:149–196`).** Turning off `"Send alerts"` leaves `High CPU`, `Memory` and `Quiet hours` controls visually active and editable, which is misleading.
5. **Quiet hours has no summary or validation cue** (e.g., `"10:00 PM to 7:00 AM (next day)"`).
6. **`AcknowledgementsView` (`AcknowledgementsView.swift:1–31`)** uses a raw `.font(.system(size: 11, design: .monospaced))` directly on the sheet background without a framed scrollable container or section border, and `Done` lacks a subtle bottom divider.
7. **Menu Bar preview uses live reading that may be `0%` right after launch** (`SettingsView.swift:298–300`); using sample fallback values (e.g. `14%`, `62%`) when `snapshot.date == .distantPast` keeps the preview legible immediately (matching how `MenuBarGraph.sample` already works!).

**Changes**
- Move both explanatory paragraphs in `PrivacySettings` into `Section { ... } footer: { ... }` so all four Settings tabs follow one consistent macOS grouped-form grammar.
- Make `PrivacySettings` comfortably scrollable inside `SettingsView` (`frame(width: 560, height: 500)` or dynamic per tab) and pair `Stored at` with `.truncationMode(.middle)`.
- `.disabled(!settings.alertRules.isEnabled)` on the `High CPU`, `Memory` and `Quiet hours` sections in `AlertSettings` so turning alerts off visually dims the dependent rules.
- Frame `AcknowledgementsView`'s license text in a subtle `PulseCard` / recessed scroll surface with a top header + subtitle (`"Third-party software included in Oriv Pulse"`).
- Give `MenuBarPreview` realistic fallback readings when `model.snapshot.date == .distantPast`.

---

### 1.10 Onboarding
*Files: `Apps/OrivPulse/Views/OnboardingView.swift`, `Apps/OrivPulse/Model/Services.swift` · Captures: `onboarding-light.png`, `onboarding-dark.png`*

**What works**
- **Single-screen, calm, no-fluff welcome.** Three crisp value props (`Every app, measured`, `History that explains spikes`, `Private by design`), grouped setup card for Login Item + Notifications, and one clear primary CTA (`Get Started`).
- **Well-proportioned `520 pt` sheet** with generous `xxl` (`32 pt`) padding and clear visual rhythm.

**What doesn't**
1. **Light Mode shows the Dark app icon (`onboarding-light.png`)!** `OnboardingView.swift:15` calls `AppIconView(bundlePath: Bundle.main.bundlePath, kind: .app, size: 96)`. Inside `IconCache.icon(...)` (`Services.swift:21`), `NSWorkspace.shared.icon(forFile:)` on macOS 26 resolves the system's active icon appearance (or Icon Composer dark variant) rather than respecting the overridden `NSAppearance.aqua` during off-screen capture—so Light onboarding displays a black square icon instead of the warm teal porcelain mark!
2. **Three feature icons use arbitrary metric colours** (`cpu` blue, `memory` purple, `network` cyan — `OnboardingView.swift:22–28`), whereas `Oriv Pulse` brand teal (`PulseColor.brand`) is absent except on the button tint.
3. **No clear indication of menu bar presence.** The onboarding copy never mentions that Pulse stays running in the menu bar when you close the window—a key mental model for new users.

**Changes**
- Render the app icon in `OnboardingView` using a dedicated adaptive icon asset / `NSImage(named: NSImage.applicationIconName)` (or verified light/dark asset fallback) so Light mode always renders the signature teal-gradient porcelain icon (`#285457` + `#FFF7ED`).
- Add one quiet line under the login toggle or in the third bullet noting `"Lives quietly in your menu bar; closing the window keeps recording."`
- Optionally unify the 3 feature icons inside soft `32 × 32 pt` rounded tinted badges (`kind.color.opacity(0.12)`) for a crisper macOS 26 welcome sheet aesthetic.

---

### 1.11 Widgets & Control Center
*Files: `Apps/Shared/MacStatusView.swift`, `Apps/OrivPulseWidgets/PulseWidgets.swift` · Captures: `widget-small-dark.png`, `widget-medium-dark.png`*

**What works**
- **Self-contained, sandboxed & private.** Takes its own `MacReading` without sharing data with the main app; honestly labels the measurement timestamp because WidgetKit updates ~every 15 minutes.
- **Consistent metric colours** (CPU blue, Memory purple, Disk orange, Battery pink) match the main app.
- **Thoughtful desktop fallback** (`MacStatusView.swift:50–58`): swaps Battery for Memory pressure when running on a desktop Mac.

**What doesn't**
1. **Small widget Storage value truncates (`widget-small-dark.png`)!** `"167.64 GB fr..."` clips off `"free"` (and even after rounding to `"168 GB free"`, `"Storage"` + `"168 GB free"` inside `132 pt` inner width is razor-tight at larger text sizes).
2. **Top ~45% of BOTH Small and Medium widgets is empty dead space (`widget-small-dark.png`, `widget-medium-dark.png`).** `Spacer(minLength: 0)` (`MacStatusView.swift:16`) pushes all meters to the bottom, leaving a stark void under `"Mac   1:30 PM"`.
3. **Widget does NOT answer `"Is my Mac OK?"` at a glance.** There is no status summary (`All good` / `Memory elevated` / `Low space`), no Pulse brand glyph, and the `symbol` parameter passed into `meter(title:symbol:color:value:fraction:)` (`MacStatusView.swift:62`) is completely unused!
4. **Desktop fallback (`Memory pressure`) has inconsistent visual weight** compared to the other three bar meters (`MacStatusView.swift:52–56`).

**Changes**
- Add the small Oriv Pulse glyph (`MenuBarIcon` in `PulseColor.brand`) beside `"Mac"` in the header and show a compact status line directly beneath the header (`"All good"` in quiet secondary, or amber/red `StatusBadge` when CPU ≥ 70%, memory pressure ≥ warning, or disk free < 12%). This fills the awkward upper void purposefully and answers `"Is my Mac OK?"` in half a second!
- In the **Small widget**, format storage compactly as `"168 GB"` with label `"Free"` (or `"Storage free"` / `"168 GB"`) so it never truncates, even at 4-digit gigabytes (`1.2 TB`) or Larger Text.
- Use `UsageBar` with `height: 5` and slightly taller spacing between meters so Small and Medium widgets feel balanced top-to-bottom without dead space.

---

### 1.12 Cross-Cutting States

| State | What exists today | What doesn't work | Proposed change |
| :--- | :--- | :--- | :--- |
| **Empty** (no history, no storage scan, no search match, no selection) | `History` has `PulseEmptyState` (`HistoryView.swift:26`); `Storage` has `PulseEmptyState` (`StorageView.swift:17`); Inspectors have `PulseEmptyState`. | `Storage` empty state has **no Scan CTA button**; `Apps` & `Processes` tables have **no empty-search overlay**; `History` & `Processes` default to showing big empty inspector panes on arrival; `Insights` briefly flashes `"No launch agents or daemons found."` before scan finishes. | Add primary action slot to `PulseEmptyState`; add `"Scan"` / `"Find Large Files…"` buttons to Storage empty state; add `"No Matches"` overlay to Activity tables; default empty Process/Moment inspectors to closed; add loading state for Startup scan and Storage scan. |
| **First-reading** (`snapshot.date == .distantPast`) | `Overview` shows `"Measuring your Mac…"` and subtitle `"Measuring…"` (`OverviewView.swift:26, 66, 70`). | `VitalTiles` still render **`0%`, `0 KB of 0 KB`, `0 W`** and `ThisMacCard` renders `Uptime 0s`, `0 processes`, looking like broken zero readings; `MenuBarAppList` shows blank space; `Settings ▸ Menu Bar` preview shows `0%`. | Render quiet `"—"` placeholders (no fake `0%` or flat bars) inside `VitalTiles`, `ThisMacCard` and `MenuBarPanel` until the first non-baseline sample arrives. |
| **Needs-attention** (`attention` non-empty or metric elevated/critical) | `Overview` shows inline amber box with `AttentionRow` (`OverviewView.swift:51–59`); `Insights` repeats it; sidebar badges `Insights`; `MenuBar` shows first item. | `Overview` headline **ignores low disk space & high CPU** (`overview-light.png` says `"Everything looks normal"` right above an amber Disk badge!); `AttentionRow` hardcodes amber `.elevated` even for **critical memory** (`OverviewView.swift:89`) and has **no action button** for memory pressure; `MenuBar` header hardcodes `.elevated` for `"Memory critical"` (`MenuBar.swift:76`) and hides 2nd+ items. | Unify severity computation so `StatusStrip` reflects every elevated/critical metric (CPU, memory pressure, thermal, low disk); tint `AttentionRow` & `MenuBar` badge `.critical` when critical; add `"Review Memory"` / `"Review Storage"` actions; show `"+N more"` in Menu Bar when >1 item. |
| **Monitoring-paused** (`isMonitoringPaused`) | Sidebar footer shows `"Monitoring paused. Resume"`; `Overview` headline shows `"Monitoring is paused"`; `MenuBar` shows `pause.fill` + banner with `"Resume"`. | `Overview` uses an **amber warning triangle** (`StatusLevel.elevated`) for an intentional user pause (`OverviewView.swift:71`), has **no `"Resume"` button** in `StatusStrip`, doesn't say when pause ends, and doesn't visually dim stale tiles; `Activity`, `Power` and `Insights` show no on-canvas paused notice. | Use a calm neutral/brand `pause.circle.fill` banner (matching `MenuBarPanel`'s pattern: `"Monitoring paused until 4:15 PM · Showing last readings"` + `[ Resume ]` button), slightly mute live tiles (`opacity: 0.72`) and show a subtle top status banner across live screens (`Overview`, `Activity`, `Power`). |
| **macOS-paused-Pulse** (`systemPause != nil`) | Recorded as an event in `History`; shown as a dismissible card at the top of `InsightsView` (`InsightsView.swift:15–30`). | **Invisible on `Overview` and `MenuBar`**, and doesn't badge `Insights` in the sidebar—so users who open Pulse after a memory crunch see `"Everything looks normal"` and never discover the gap! No quick action to jump to `History` or `Memory`. | Show the dismissible `macOS paused Oriv Pulse` notice on **`Overview`** (above or inside `StatusStrip`) as well as `Insights`, count it in the sidebar badge until dismissed, and include a `"View in History"` link alongside `"Dismiss"`. |

---

## 2. Whole-App Review

### 2.1 Visual Hierarchy
- **Overview** has strong hierarchy (`StatusStrip` → `26 pt` `MetricTile` values → `Top apps` / `This Mac`).
- **Power** and **History** drop hierarchy sharply at the top: both open with `13 pt` `PulseType.headline` summary strips floating bare on the window background, so the most important numbers on the page look smaller than card titles (`15 pt`). Promoting summary KPIs to a consistent `SummaryMetricStrip` component (`17 pt` `metricMedium` values inside a subtle card or cleanly framed strip) aligns the entire app.

### 2.2 Consistency
Several patterns drift across screens even though they solve the same problem:
- **Inspectors:** `AppDetailView` uses custom `ScrollView` + 2×2 stat tiles; `ProcessDetailView` uses `.formStyle(.grouped)`; `MomentInspector` uses plain text lines. All three should share a coherent inspector header + compact stat-tile grammar.
- **Ranked app rows:** `AppRankingRow` (Overview / Power / Insights), `EnergyUseList` (Power), `UsageTable` (History), and `MenuBarAppRow` (Menu Bar) are four separate implementations with inconsistent hover states, right margins and actions.
- **Settings footers:** `General`, `Menu Bar` and `Alerts` place footers outside grouped sections; `Privacy` places them inside as bordered rows.
- **Status badges:** Overview and Storage hide normal badges; Insights displays green `Pressure normal` and `Running` pills everywhere.
- **Toolbar buttons:** `History` uses icon-only `Export`; `Storage` uses two ambiguous icon-only buttons (`doc.badge.ellipsis`, `arrow.clockwise`); `Activity` uses labelled segmented controls and menus.

### 2.3 Repeated Information (Duplication Map)
| Information | Where it appears today | Verdict |
| :--- | :--- | :--- |
| **Mac power timeline chart** | `Power` **and** `History` (identical chart) | Keep primary in `Power`; in `History`, either make Power a toggleable metric or keep it compact below CPU & Memory so the two tabs have distinct identities. |
| **Needs attention rows** | `Overview` **and** `Insights` | Keep actionable inline banner on `Overview` (where you land first) and in `Menu Bar`; in `Insights`, focus on deeper causes (Memory breakdown, Startup items, System pause context) rather than repeating an identical card unless `Insights` is opened directly from a notification. |
| **Largest apps by memory** | `Overview` (`Top apps ▸ Memory`) **and** `Insights` (`Memory ▸ Largest apps`) | Acceptable overlap because `Insights ▸ Memory` pairs the list with the composition bar & advice—just ensure both use the exact same compact, flush-aligned row component. |
| **Battery state** | `Overview` (Power tile **and** `This Mac` card) | Redundant on the same screen! Keep Battery `% + status` in `This Mac` (with charging / time remaining) and keep the Power tile focused on `"Whole Mac · 11.4 W"` (or `"Apps · 3.1 W"` on desktops) + thermal/battery summary without repeating identical strings with mismatched wording. |
| **App energy over range** | `Power` (`Energy used by apps`) **and** `History` (`Top apps` Energy column) | Complementary (Power ranks by Wh + average W; History compares CPU time, memory and energy together). Keep both, but eliminate the 600 px blank canyon in Power's list. |

### 2.4 Navigation & 1.3 Multi-Device Readiness
- The 6-item sidebar under `Section("This Mac")` (`Overview`, `Activity`, `Power`, `History`, `Insights`, `Storage`, `⌘1`–`⌘6`) is clear, scannable and well-scoped. **Do not merge or remove sections**—each answers a distinct user question (`Is it OK?` → `What's running?` → `Why is battery draining?` → `What happened earlier?` → `What's slowing startup/memory?` → `What's taking disk space?`).
- **1.3 readiness:** `Section("This Mac")` (`RootView.swift:15`) already creates the exact structural slot for future sibling device sections (e.g. a quiet `Devices` section or collapsible `This Mac` + paired iPhone/Mac groups). Keep `This Mac` collapsible/compact and keep `SidebarFooter` single-line (`Pulse · 0.6% CPU · 42 MB`) so adding a second device section later never crowds the sidebar at `600 pt` window height.
- **Sidebar footer clickability:** Make `SidebarFooter` open `Settings ▸ Privacy` (or show a quick tooltip/popover) so clicking Pulse's own usage leads directly to its self-audit.

### 2.5 Wording & Tone
Pulse's writing is already unusually clear, calm and honest. Small inconsistencies to tighten:
- **Battery AC wording:** Standardize `"Plugged in"` everywhere (currently `"plugged in"` in `OverviewView.swift:153`, `"On power"` in `OverviewView.swift:335`, `"Plugged in"` in `PowerView.swift:165`, omitted in `MenuBar.swift:153`).
- **Disk vs. Storage:** Overview tile says **`Disk`** (`MetricKind.disk.title`), sidebar says **`Storage`**, widget says **`Storage`** (`MacStatusView.swift:62`). Standardize **`Storage`** for startup disk capacity everywhere (reserving `"Disk"` strictly for Disk I/O read/write rates in Activity tables!).
- **Temperature vs. Thermal:** `This Mac` says **`Temperature: Warm`**, `MenuBar` says **`Thermal warm`**, `Overview` headline says **`Your Mac is running hot`**. Standardize **`Temperature`** (`Normal`, `Warm`, `Hot`, `Critical`) in user-facing UI, avoiding the jargon word `"Thermal"` in the menu bar.
- **Range phrasing:** `HistoryView.swift:66` says `"In the last 30 days"`, `PowerView.swift:54` says `"Estimated by macOS for the last 30 days"`. Clean and consistent.
- **Empty states:** Title case in `PulseEmptyState` (`"No History Yet"`, `"See What's Using Space"`, `"Pick a Moment"`, `"Nothing Worth Removing"`) vs. sentence case everywhere else (`docs/design-system.md` Principle #6: `"Plain words, sentence case"`). Adopt **sentence case** consistently across empty states (`"No history yet"`, `"See what's using space"`, `"Pick a moment"`).

### 2.6 Density
- **Too sparse:** `Power` (`Energy used by apps` spans 1000+ px with a 600 px void), `Overview` (`Top apps` has a 240 px void), `Storage` (600 px void between name and size), `Widgets` (top 45% blank).
- **Too cramped:** `Activity ▸ Processes` (8 columns colliding with 340 pt inspector), `MenuBar` telemetry line (`Thermal w...` truncation), `Small Widget` (`167.64 GB fr...` truncation), `AppDetailView` (stacked segmented controls).
- Fixing both ends—adding compact inline magnitude bars and balanced 2-column grids where sparse, and reducing default columns/text where cramped—creates one steady, calm density across the whole app.

### 2.7 Colour & Measured Contrast
Measured against actual macOS card surfaces (`#F5F5F7` Light, `#28282B` Dark) and `StatusBadge` fills (`12%–14%` tint):

| Token | 1.2 Light / Card | 1.2 Light Badge (14%) | 1.2 Dark / Card | 1.2 Dark Badge (14%) | Finding |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `brand` (`#2E6A6D` / `#7CC4C0`) | 5.67:1 | 4.69:1 | 7.36:1 | 5.51:1 | Passes AA |
| `cpu` (`#0A6CD6` / `#4BA3FF`) | 4.67:1 | 3.87:1 | 5.59:1 | 4.45:1 | Passes AA on card |
| `memory` (`#7A3FC8` / `#B58CFF`) | 5.72:1 | 4.68:1 | 5.71:1 | 4.49:1 | Passes AA on card |
| `memoryWired` (`#3F3394` / `#8E80F5`) | 9.13:1 | — | 4.59:1 | — | Passes AA |
| `memoryCompressed` (`#B487E8` / `#E0CCFF`) | **2.55:1** | — | 9.98:1 | — | **Fails 3.0:1 non-text in Light** |
| `disk` (`#B85C00` / `#FFA54A`) | **4.22:1** | 3.54:1 | 7.51:1 | 5.63:1 | **Fails 4.5:1 text in Light** |
| `network` (`#00808A` / `#4FD1D9`) | **4.33:1** | 3.62:1 | 8.02:1 | 5.95:1 | **Fails 4.5:1 text in Light** |
| `energy` (`#B8327A` / `#FF7EB9`) | 5.11:1 | 4.17:1 | 6.26:1 | 4.90:1 | Passes AA on card |
| `normal` (`#1E8A3E` / `#4CD964`) | **4.05:1** | **3.41:1** | 7.99:1 | 5.96:1 | **Fails 4.5:1 in Light & Badge** |
| `elevated` (`#A86A00` / `#FFC53D`) | **4.08:1** | **3.45:1** | 9.31:1 | 6.69:1 | **Fails 4.5:1 in Light & Badge** |
| `critical` (`#C62828` / `#FF6B6B`) | 5.16:1 | **4.14:1** | 5.30:1 | **4.33:1** | **Fails 4.5:1 inside Badge (L & D)** |

**Critical systemic finding:** `Color.adaptive(light:dark:)` (`Tokens.swift:52–60`) maps `.accessibilityHighContrastAqua` and `.accessibilityHighContrastDarkAqua` to the **exact same hex values** as standard Light and Dark! Adding 4-way `Color.adaptive(light:dark:lightHighContrast:darkHighContrast:)` and darkening Light `normal` (`#157432`), `elevated` (`#8C5500`), `critical` (`#B72020`), `disk` (`#9E4D00`), `network` (`#00727A`), `memoryCompressed` (`#9B6CD4`), and Dark `critical` (`#FF7878`) brings **100% of tokens to WCAG AA (≥ 4.5:1 text, ≥ 3.0:1 graphical)** in default mode and **WCAG AAA (≥ 7.0:1 on cards, ≥ 5.0:1 inside badges)** under Increase Contrast!

### 2.8 Typography
- `PulseType` (`Tokens.swift:12–26`) is clean and disciplined, with `.monospacedDigit()` on all metric styles so live updates never jitter.
- **Gap 1:** `PulseType.metricLarge` (`26 pt`), `metricMedium` (`17 pt`), `metricInline` (`12 pt`), and `heroTitle` (`22 pt`) use fixed point sizes rather than `relativeTo:` text styles, so macOS Larger Text preferences don't scale them proportionally alongside system controls.
- **Gap 2:** Summary strips on `Power` and `History` use `PulseType.headline` (`13 pt`) for primary KPIs instead of `metricMedium` (`17 pt`–`20 pt`).
- **Gap 3:** `AcknowledgementsView.swift:18` uses an ad-hoc `.font(.system(size: 11, design: .monospaced))` instead of a `PulseType.mono` token.

### 2.9 Spacing
- The shared `OrivSpacing` (`2, 4, 8, 12, 16, 20, 24, 32`) and `OrivRadius` (`6, 8, 10, 12, 14`) scales work very well and create strong concentricity (`card 14` with `16` padding → inner `tile 10` / `control 8` / `badge 6`).
- Card-to-card gaps (`PulseSpacing.xl` = `24 pt` vertically vs `PulseSpacing.medium` = `12 pt` horizontally between side-by-side cards in Overview and Power) feel slightly uneven; tightening vertical stack spacing between related cards to `PulseSpacing.large` (`16 pt`) while keeping `PulseSpacing.xl` (`24 pt`) for page margins and major section breaks makes Overview, Power, History and Storage feel noticeably tighter and brings more content above the fold.

### 2.10 Accessibility
- **Strengths:** Thoughtful `.accessibilityElement(children: .combine)` across tiles and rows, `MetricKind.explanation` wired to `.help` and `.accessibilityHint`, `PulseMotion.navigation(reduceMotion:)`, solid `PulseGlass` fallbacks under Reduce Transparency / Increase Contrast, `⌘1`–`⌘6` / `⇧⌘P` / `⌘I` / `⌘⌫` keyboard shortcuts, and `"never colour alone"` in `StatusBadge`.
- **Gaps to fix:**
  1. **Increase Contrast colour tokens** don't shift (see §2.7).
  2. **Hover-only Quit buttons** in `AppRankingRow` and `MenuBarAppRow` aren't visible to Full Keyboard Access users moving focus via Tab.
  3. **Fixed-size metric fonts** don't scale with Dynamic Type / Larger Text (`Tokens.swift:13–25`).
  4. **Icon-only toolbar buttons** in `Storage` (`doc.badge.ellipsis`, `arrow.clockwise`) force screen-magnifier and sighted users to guess without labels.
  5. **Chart keyboard exploration:** `TimelineChart` exposes `.accessibilityLabel` but relies on pointer hover/click for Moment selection; adding a `"Jump to peak"` button in `History`'s summary strip makes spike inspection 100% keyboard-accessible.

### 2.11 Behaviour at `900 × 600` Minimum Size
`RootView.swift:32` sets `.frame(minWidth: 900, minHeight: 600)`. With the `190 pt` minimum sidebar (`RootView.swift:22`), the detail column has **`710 pt` width** (`662 pt` inside `24 pt` horizontal padding).

| Screen | What happens at `900 × 600` today | Required responsive fix |
| :--- | :--- | :--- |
| **Overview** | `VitalTiles` (`min 200`) renders **3 tiles on row 1 + 1 orphan Disk tile on row 2**. `TopAppsCard` + `ThisMacCard` (`min 300`) leaves only **`57 pt` for app names** (severe truncation!). | Use **2×2 grid** for `VitalTiles` below `860 pt` detail width, and **stack `TopAppsCard` above `ThisMacCard`** below `780 pt` detail width. |
| **Activity ▸ Apps** | With inspector open (`min 300`), table gets `410 pt` for `470 pt` min columns → **horizontal clipping**. | Auto-hide inspector below `1020 pt` window width (user can still toggle `⌘I` on demand as overlay/drawer) so all 5 columns fit cleanly in `710 pt`. |
| **Activity ▸ Processes** | With inspector open (`min 280`), table gets `430 pt` for `636 pt` min columns → **3 columns clipped**. | Reduce default visible columns to **5** (`Name`, `Details`, `CPU`, `Memory`, `App` — total min `456 pt`) and keep inspector closed until selected/toggled. |
| **Power** | 2-column `HStack` (`Using the most power now` + `Keeping your Mac awake`) gives `292 pt` inner width per card → **`32 pt` for app names**. | Stack the two cards vertically below `780 pt` detail width; wrap `PowerSummary` into a 2×2 grid below `680 pt`. |
| **History** | With `MomentInspector` open (`min 260`), content gets `402 pt` inner width: `SummaryStrip` (`~650 pt`) overflows, `UsageTable` (8 cols, `~760 pt`) blows out horizontally. | Default `showMoment = false`; wrap `SummaryStrip` in a responsive 2–3 column grid; hide secondary `UsageTable` columns (`Avg CPU`, `Avg memory`, `Active`) below `760 pt`. |
| **Insights** | `MemoryCompositionBar` single-row legend (`~540 pt`) is tight and wraps/clips at larger text. | Use a wrapping `FlowLayout` / 2-row legend below `640 pt` inner width. |
| **Storage** | Stacks vertically cleanly! | Already works well at `900 × 600`; keeping `UsageBar` optional below `560 pt` preserves generous room for item names. |

---

## 3. Where 1.2 Is Already Right (Don't Change)

- **Six-section sidebar under `This Mac`** (`Overview`, `Activity`, `Power`, `History`, `Insights`, `Storage`) — clean mental model, right level of granularity, ready for multi-device sections in 1.3.
- **Liquid Glass discipline** — solid `PulseCard` content layer, native system chrome for navigation/inspectors, `pulseGlass(in: Capsule())` reserved strictly for floating overlays (`SelectionActionBar`, `ToastView`), and standard bordered buttons inside the already-glass `MenuBarPanel`.
- **Zero live-value animation policy** — snapping values in a single frame, shape-based `Sparkline` and `UsageBar` without `GeometryReader`, and equatable chart isolation keep Pulse's CPU budget genuinely low.
- **Honest data philosophy** — shaded gaps in `TimelineChart`, labelled estimates in `Power`, no "RAM cleaning", Trash-only `Storage`, and live network self-inspection in `Settings ▸ Privacy`.
- **Menu bar pointer-freeze + two-click inline Quit** — prevents misclicks on a live-sorting list without modal friction.
- **Menu bar label options** (`CPU and memory`, `Stacked`, `CPU`, `Memory`, `CPU graph`, `Icon only`) — crisp template rendering and zero-jitter monospaced digits.
- **Default `Open Apps` filter in `Activity ▸ Apps`** — immediately separates Pulse from Activity Monitor's process noise.
- **`CoreClusterView`** — clear E-core vs. P-core grouping.

---

## 4. Requested Changes in OrivKit (`OrivDesign`)

Per project rules, `OrivKit` is **not edited** here. For a future `OrivKit` release, we recommend:
1. **4-way `Color.adaptive(light:dark:lightHighContrast:darkHighContrast:)`** promoted from `PulseDesign` into `OrivDesign` so every Oriv app gets genuine Increase Contrast colour shifts.
2. **Dynamic-Type-friendly metric/display styles** in `OrivType` (using `relativeTo:` on fixed-size macOS styles so Larger Text scales smoothly across Oriv Browser and Oriv Pulse).
3. **`OrivSpacing.section` (`16 pt`) alias or documented vertical card-gap guidance** so sibling apps share consistent vertical rhythm between related cards (`16 pt`) vs. page margins (`24 pt`).

---

## 5. Ranked Priority of Changes (By Impact on the Person Using Pulse)

| Rank | Change | Surfaces | Why it helps the user most |
| :-: | :--- | :--- | :--- |
| **1** | **Fix `Overview` status contradiction + surface `macOS paused Pulse` & `Monitoring paused` cleanly with direct actions** | Overview, Insights, Menu Bar, Sidebar | Opening Pulse should NEVER say `"Everything looks normal"` while a tile is amber or after macOS froze Pulse. Directly answers *"Is my Mac OK, and what should I do?"* |
| **2** | **Fix `Processes` column clipping & default empty inspectors (`Processes`, `History`)** | Activity ▸ Processes, History | Eliminates cut-off columns at 1280 × 820, removes 300–340 pt blank `"Select something"` panes on arrival, and adds 1-click `"Jump to peak"` in History. |
| **3** | **Fix `900 × 600` responsive layouts across Overview, Activity, Power and History** | Overview, Activity, Power, History | Prevents 3+1 orphan tiles, 32–57 pt truncated app names, and clipped tables for anyone using Pulse in a compact/split window. |
| **4** | **Add clear Scan / Large Files CTAs to Storage empty state, label toolbar buttons, and add inline size bars** | Storage | Eliminates dead-end first visit (hunting for an unlabeled refresh icon) and makes multi-GB culprits stand out at a glance. |
| **5** | **Fix WCAG contrast failures + add true Increase Contrast colour tokens** | Design System (all surfaces) | Fixes failing contrast on Light `normal`/`elevated`/`critical` badges, `disk`, `network`, `memoryCompressed`, and Dark `critical` badges, and makes macOS Increase Contrast actually work. |
| **6** | **Eliminate Menu Bar telemetry truncation, dead right margin, and critical-badge colour bug** | Menu Bar | Fixes visible `"Thermal w..."` clipping, aligns numbers cleanly flush-right, fixes amber-on-critical bug, and prevents toast/footer overlap. |
| **7** | **Eliminate Power / History KPI weakness, empty canyons, and buried `Battery health`** | Power, History | Promotes summary numbers to proper KPI hierarchy, brings `Battery health` above the fold, removes 600 px blank gaps, and snaps Memory chart axes to exact RAM multiples (`0/4/8/12/16 GB`). |
| **8** | **Fix Widget Storage truncation & top-half dead space; add at-a-glance status** | Widgets | Fixes `"167.64 GB fr..."` truncation in Small widget and makes both widgets answer *"Is my Mac OK?"* immediately. |
| **9** | **Fix Light Mode Onboarding icon & unify Settings footers / disabled Alert rules** | Onboarding, Settings | Restores the signature teal porcelain icon in Light onboarding and makes all four Settings tabs consistent. |
| **10** | **Unify inspector grammar, Insights badge discipline, and wording (`Storage`, `Plugged in`, `Temperature`, sentence case)** | Insights, Activity, All | Removes loud green `Pressure normal` / `Running` pills in Insights, aligns `ProcessDetailView` with `AppDetailView`, and eliminates subtle terminology drift. |
