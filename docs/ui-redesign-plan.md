# Oriv Pulse — UI/UX Critique & Redesign Plan

**Status:** P0 and most of P1 implemented on the `redesign` branch (see the implementation note at the end). P2 is open.  
**Target platform:** macOS 26+ (Tahoe, Liquid Glass)  
**Core engineering constraint:** Pulse is a performance monitor; every visual decision must keep idle CPU near ~0.5%, active-window CPU ≤ 1.5–2%, and memory lean (no continuous idle timelines, no stacked glass, minimal per-tick view invalidation, native system controls first).

---

## 1. Design Inspiration & Reference Patterns

We are not copying any single app’s skin. Oriv Pulse should feel unmistakably **Apple macOS 26 native**, quietly anchored by the **Oriv family teal (`#2E6A6D` / `#7CC4C0`)** and its calm, privacy-first honesty. Below is what to borrow from best-in-class macOS references—and what to avoid.

| Reference | What to Borrow | Why It Fits Oriv Pulse | What *Not* to Borrow |
| :--- | :--- | :--- | :--- |
| **Apple macOS 26 (Tahoe) & WWDC25 Liquid Glass** ([Meet Liquid Glass — WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/), [Get to know the new design system — WWDC25 356](https://developer.apple.com/videos/play/wwdc2025/356/), [Build a SwiftUI app with the new design — WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/), [HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials)) | Strict separation of **control/navigation layer (Liquid Glass)** and **content layer (solid surfaces)**; concentric corner radii; `ToolbarSpacer` to cleanly separate logical toolbar groups; `GlassEffectContainer` so adjacent custom glass shapes never stack; frosted, grounded `.inspector` panes adjacent to content. | Gives Pulse true macOS 26 craft for almost zero runtime cost because system containers (`NavigationSplitView`, `.toolbar`, `.inspector`, `MenuBarExtra`) handle rendering, lensing, and accessibility fallbacks in the WindowServer/compositor. | Do not apply `.glassEffect` inside an already-translucent `MenuBarExtra(.window)` popover or on data cards, and avoid `.backgroundExtensionEffect()` over dense numeric tables where refraction hurts legibility. |
| **Apple Activity Monitor** (macOS) | Memory Pressure color semantics (green/amber/red); honest core-based CPU scale (`100% = 1 core`); compact live summary strip pinned cleanly at the bottom of process views; clear App vs. System process distinction. | Users already know this mental model. Keeping Activity Monitor’s mental grammar eliminates learning friction while Pulse adds history, grouping, and calm explanations. | Dense legacy 1990s-style multi-tab chrome, ungrouped helper sprawl, and zero historical memory. |
| **iStat Menus 7** ([Bjango](https://bjango.com/mac/istatmenus/)) | **Stacked menu bar text** (two-line micro-labels for notched MacBooks); modular, card-like dropdown sections separating headline vitals from top consumers; explicit Apple Silicon **E-core vs. P-core** grouping; ruthless low-CPU rendering discipline. | The menu bar is Pulse’s highest-frequency surface. Stacked micro-labels save precious horizontal notch space, and modular dropdown cards make 2-second glances effortless. | Overwhelming customization matrices, theme stores, and sensor overload (fan RPMs, voltages) that break Pulse’s "calm by default" promise. |
| **Stats** ([exelban/stats](https://github.com/exelban/stats)) | Crisp monochrome-first menu bar micro-telemetry with optional inline mini-bar; progressive disclosure from tiny status item → focused popover; fast, zero-bloat native Swift rendering. | Proves that a native macOS monitor can feel instantaneous and deeply informative without heavy SwiftUI view trees or decorative bloat. | Utilitarian, uneven popover spacing and inconsistent visual polish across modules. |
| **Raycast** ([raycast.com](https://www.raycast.com/)) | Keyboard-first ergonomics (`⌘F` instant search focus, arrow-key navigation with visible action affordances, crisp footer shortcut hints); clear high-contrast text hierarchy in both Light and Dark modes. | Power users reach for a performance monitor when the Mac is sluggish—mouse hunting for invisible hover buttons feels awful under lag. Keyboard-reachable actions make Quit/Inspect instant. | Floating launcher chrome or custom non-HIG dark-only skins. |
| **CleanShot X** ([cleanshot.com](https://cleanshot.com/)) | Utilitarian craft: floating controls that stay out of content’s way, crisp action toasts with clear iconography, and Settings panes with **live visual previews** of what a toggle changes. | Pulse’s Menu Bar Settings tab is currently four lonely radio buttons; a CleanShot-style live menu bar preview immediately elevates perceived quality at zero runtime cost. | Heavy overlay animations and marketing badges. |
| **Linear** ([linear.app](https://linear.app/)) | **Monochrome-first data discipline** (neutral primary/secondary text for values, reserving color strictly for status anomalies and compact data accents); razor-sharp hairline borders; effortless horizontal scannability in dense tables. | Right now, Pulse’s App Inspector colors huge KPI numbers bright blue/purple/pink and Overview repeats green `✓ Normal` badges five times. Linear’s restraint makes real spikes pop immediately. | Custom web-like dark-only obsidian backgrounds or non-native controls. |
| **Things 3** ([Cultured Code](https://culturedcode.com/things/)) | Calm whitespace, strict macOS HIG alignment, quiet default states ("everything is clear" takes minimal space instead of shouting), and tactile-but-minimal motion triggered *only* by user actions. | Directly reinforces Pulse’s "Calm by default" principle and protects battery life by eliminating unprompted background motion. | Excessive empty padding in data-heavy diagnostic tables. |
| **Arc** ([arc.net](https://arc.net/)) | Confident, restrained brand personality in the sidebar and primary CTAs; clean sidebar utility footer that gives persistent context without stealing focus from main content. | Oriv Pulse has a distinctive woven-waveform teal brand (`#285457` / `#2E6A6D` / `#7CC4C0`) that is currently almost invisible inside the app. | Heavy custom window chrome or bespoke sidebar animations that fight macOS 26’s floating Liquid Glass sidebar. |
| **Sequoia / Tahoe Apple Apps** (Weather, Stocks, Health, System Settings, Instruments) | **Apple Health/Stocks** unit typography (primary bold number + slightly muted unit); **Weather** bento tiles where every tile’s bottom slot has a purposeful visual (sparkline *or* segmented bar *or* capacity meter—never blank space); **Swift Charts vectorized plots** (`LinePlot`/`AreaPlot`, WWDC24) for fast high-point rendering; **System Settings** grouped forms with clean section footers. | Provides a battle-tested native grammar that will also scale seamlessly to Pulse v2’s **Widgets, iPhone companion, Live Activities, and multi-device views**. | Overly decorative gradients or animated weather backdrops. |

---

## 2. Screen-by-Screen Critique of Current v1 UI

> **Snapshot capture note:** All 16 captures in `build/design-screens/*.png` were reviewed alongside the SwiftUI source. Two capture artefacts were separated from real UI defects: (1) off-screen dark margins around transparent `ScrollView` canvases in `overview-*`, `history-*`, and `optimise-*`, and (2) `DebugSnapshots.swift` setting `window.appearance = .darkAqua` on the main window without propagating Dark Mode into SwiftUI’s hosted view tree (so `*-dark.png` for the 5 main screens rendered Light cards, whereas `menubar-dark`, `settings-dark`, and `onboarding-dark` rendered true Dark Mode). Every issue below is verified in both the rendered pixels and the SwiftUI code.

### 2.0 Global Shell, Design System & Performance Coupling
*Files: `RootView.swift`, `OrivPulseApp.swift`, `Tokens.swift`, `Components.swift`*

- **Brand identity is missing in action.** `PulseColor.brand` (`#2E6A6D` / `#7CC4C0`) is referenced only once in the entire app (`MenuBarPanel` line 37). Because no `AccentColor` / `.tint(PulseColor.brand)` is set at the app or primary CTA level, `"Show All Apps"` renders in generic system blue, sidebar selection is generic, and `.buttonStyle(.glassProminent)` buttons (`"Get Started"`, `"Open Oriv Pulse"`) render as **washed-out pale grey that looks disabled** in Light and Dark mode (`onboarding-*.png`, `menubar-*.png`).
- **Liquid Glass Rule #3 violation ("Never stack glass on glass") in two places:**
  1. `MenuBarPanel` sits inside a translucent Liquid Glass `MenuBarExtra(.window)` popover, yet its footer buttons use `.buttonStyle(.glassProminent)` and `.buttonStyle(.glass)`—resulting in washed-out, low-contrast glass-on-glass buttons.
  2. In `ProcessesView`, `SelectionActionBar` floats at `.overlay(alignment: .bottom)` with `.padding(.bottom, PulseSpacing.xl)`, the **exact same coordinates** as `RootView`’s `ToastView` (also `.pulseGlass(in: Capsule())`). Quitting a selected process stacks two glass capsules directly on top of each other.
- **Hidden performance costs inside `PulseDesign` primitives:**
  - `UsageBar` (`Components.swift:128–148`) wraps a `GeometryReader` inside *every* table row in `AppsView` (600+ rows), `TopAppsList`, and `SidebarFooter`, triggering extra layout passes on every tick and scroll.
  - `Sparkline` (`Components.swift:188–216`) spins up a full **Swift Charts `Chart`** (`AreaMark` + `LineMark`) inside every `MetricTile` (3 live `Chart` hierarchies on Overview) and rebuilds `Array(values.enumerated())` every 5 seconds.
  - `GaugeRing` (`Components.swift:172`) and `CoreBars` (`OverviewView.swift:311`) hardcode `.animation(PulseMotion.standard, value: ...)` **without checking `accessibilityReduceMotion`**, running Core Animation interpolations on every background sample tick.
  - `TimelineChart` (`Components.swift:307–318`) recomputes `segments` (sorting every timestamp delta) inside `body` on *every* render, including every pointer-hover scrub frame.
- **Sidebar footer redraws & tone:** `SidebarFooter` observes `model.snapshot.system` directly inside `NavigationSplitView`, invalidating the sidebar footer every sample tick and duplicating Overview’s CPU/Memory meters. Meanwhile, the `Optimise` sidebar icon (`wand.and.sparkles.inverse`) evokes "magic RAM cleaner" tropes that contradict Pulse’s honest philosophy.
- **Accessibility & keyboard gaps:** Hover-only Quit buttons (`.opacity(hovering ? 1 : 0)` in `TopAppRow` and `MenuBarAppRow`) are invisible to keyboard users and provide zero visual affordance. `PulseType` uses fixed point sizes (`13`, `12`, `11`) rather than scaling cleanly with macOS Larger Text / Dynamic Type preferences.

---

### 2.1 Overview (`overview-light.png`, `overview-dark.png`, `OverviewView.swift`)
- **Redundant "everything is fine" signals (5× repetition).** When the Mac is healthy, Overview displays: (1) green checkmark + `"Everything looks normal"`, (2) CPU `✓ Normal`, (3) Memory `✓ Normal`, (4) Disk `✓ Normal`, and (5) an entire right-column card saying `"Needs attention — ✓ Nothing needs attention"`. That wastes ~120 pt of prime above-the-fold space and trains users to tune out green badges.
- **Unbalanced 4-tile grid.**
  - **CPU sparkline** (`9.6%` on a fixed `0–100%` scale in a `28 pt` height) is a nearly invisible flat line hugging the bottom edge.
  - **Memory sparkline** (`12.37 GB` of `16 GB`) is a solid purple rectangle because RAM changes slowly over 15 minutes—a **segmented App / Wired / Compressed / Cached bar** would communicate 10× more in the same 28 pt slot.
  - **Disk tile** passes no `series`, leaving an awkward empty white void (`Spacer(minLength: 28)`) at the bottom instead of a crisp storage usage bar.
  - **Energy is missing from Overview**, despite being one of Pulse’s three core per-app metrics (CPU, Memory, Energy).
- **`Using the most right now` card (`TopAppsList`):**
  - The inline `UsageBar` spans the entire ~560 pt card width *beneath* the app name and numbers. At 1–3% CPU, apps show a 4 px blue speck on a 560 px grey track—visually noisy and hard to read.
  - **Rows are not clickable.** Clicking `OrbStack` does not navigate to `Apps` with `OrbStack` selected in the inspector, breaking Design System Principle #4 (*Progressive disclosure: Overview → Apps → app inspector*).
  - Bottom alignment between the left card (`Using the most right now`) and right stack (`Needs attention` + `This Mac`) is ragged.
- **`This Mac` card & `CoreBars`:**
  - Key-value rows in `Grid` left-align values right next to the longest label (`Memory pressure`), leaving unbalanced dead space on the right instead of right-aligned values.
  - `CoreBars` renders 10 fixed-width `8 pt` bars crammed into the left ~110 pt of a 350 pt card (70% empty space!), with no visual separator between the 4 Efficiency and 6 Performance cores.

---

### 2.2 Apps & App Inspector (`apps-light.png`, `apps-dark.png`, `AppsView.swift`)
- **Default filter (`All`) defeats the purpose of the `Apps` screen.** Showing `603 running` items by default floods the screen with `lsd`, `nbagent`, `cfprefsd`, `corespotlightd`, `logd`, and `diagnosticd`—making `Apps` look almost identical to `Processes`. Defaulting to `Apps` (or a clean `Apps & Active` filter) makes the screen immediately human and icon-rich.
- **Horizontal column overflow & clipping.** With the 340 pt inspector open on a 1280 pt window, 8 columns (`Name`, `CPU`, `Memory`, `Energy`, `Processes`, `Threads`, `Disk`, `Type`) overflow the table: `Disk` values (`13 kB`, `117 kB`) have `"/s"` clipped off at the right border, and `Type` is pushed completely off-screen. Users also cannot toggle columns (`TableColumnCustomization` is not implemented).
- **Zero-value visual noise.** Twenty-five consecutive rows display `"0 W"` in `Energy` and `"0 KB"` in `Disk`, competing with real readings. Zero/negligible readings should dim to `"—"` in tertiary style.
- **Toolbar hierarchy.** The `Quit` button (`xmark.circle`) sits icon-only next to the Inspector toggle and Search bar—visually grouped with the inspector chrome rather than the selected row, and easily misread as a "Close" icon.
- **App Inspector (`AppDetailView`):**
  - **Candy-colored KPI grid:** Coloring the entire 17 pt metric value (`21%` blue, `2.11 GB` purple, `0 W` pink) inside grey tiles reduces Light Mode contrast and creates visual clutter. Use neutral `.primary` numerals with small colored metric dots/symbols.
  - **Duplicate charts + Day-1 empty-chart look:** Showing `"CPU · last 15 minutes"` *and* `"Last 24 hours"` back-to-back is redundant. Worse, the 24-hour chart locks its X-axis to `-24h...now`, so after 20 minutes of running, 95% of the chart is blank gridlines with data crushed into the rightmost 8 px.
  - **Awkward action placement:** `Quit…` and `Show in Finder` sit sandwiched mid-scroll *between* the two charts, and **Mute Alerts** is missing from the inspector (only buried in a right-click context menu).
  - **PID formatting bug:** `AppDetailView.swift:272` renders `"PID \(process.pid)"` with locale grouping (`PID 76,882`), whereas `ProcessesView.swift:74` uses `String(process.pid)` (`76882`). PIDs are identifiers and must never have commas.
- **Performance:** `AppsView.rows` filters and sorts 600+ items inside a computed property in `body` on every state change (even toggling the inspector).

---

### 2.3 Processes (`processes-light.png`, `processes-dark.png`, `ProcessesView.swift`)
- **Permanent roadmap banner steals vertical space.** The top `.safeAreaInset` permanently displays `"Usage for some system processes is hidden by macOS. Reading them needs an admin helper, planned for a later version."` Product roadmap copy does not belong in a permanent chrome banner. Replace with an unobtrusive subtitle indicator (`699 processes · 142 restricted`) with a click/hover popover explanation.
- **Monochrome wall of text.** 700 rows with zero icons, zero magnitude encoding, and no process inspector make anomalies slow to locate.
- **No drill-down to parent app or process details.** Users cannot inspect a process’s full path, parent PID, or jump to its parent App.
- **Glass-on-glass collision** between `SelectionActionBar` and `RootView`’s `ToastView` (both anchored `.bottom` with `xl` padding).
- **Performance:** `ProcessesView.rows` filters and sorts 700+ items on every selection click.

---

### 2.4 History (`history-light.png`, `history-dark.png`, `HistoryView.swift`)
- **Severe "Day-1 empty chart" visual defect.** Look at `history-light.png`: on the default `24 Hours` range after 21 minutes of recording, **98% of both giant charts is empty white space**, data is compressed into a ~12 px vertical sliver on the far right, and the final X-axis tick truncates to `"..."`. There is no visual distinction between "0% usage" and "Pulse wasn’t running / Mac asleep."
- **Layout-bouncing `SpikeCard`.** Clicking or scrubbing either chart sets `$selection`, which conditionally inserts `SpikeCard` *between* the Memory chart and Top Apps—pushing the page violently up and down on selection.
- **Missing Energy history chart** despite Energy being recorded in `PulseStore` and displayed in `OptimiseView`.
- **Static `UsageTable` (`Grid`, not `Table`):**
  - Not sortable (locked to CPU time).
  - Not clickable (cannot inspect an app’s history or jump to it).
  - No row hover highlight or subtle divider/banding across 7 wide columns, making left-to-right eye tracking difficult.
  - Notice `Oriv Pulse` appears **twice** in `Top apps` (`history-light.png`, rows 4 and 6), likely from Debug vs. Release bundle paths sharing a display name without disambiguation or key deduplication.
- **Chart rendering performance:** `TimelineChart` recomputes gap segments on every hover frame and creates individual `AreaMark`/`LineMark` pairs inside `ForEach` rather than vectorized plots (`LinePlot`/`AreaPlot`)—which will become noticeably sluggish once v2 adds 7-day and 30-day ranges.

---

### 2.5 Optimise (`optimise-light.png`, `optimise-dark.png`, `OptimiseView.swift`)
- **Identity & duplication problem.**
  - The top card (`AttentionCard`) is a verbatim duplicate of Overview’s `AttentionCard`.
  - `Memory` card’s `Largest apps` duplicates `Overview`’s `TopAppsList` (with the same overly wide full-row purple bars).
  - `MemoryBreakdown` itself is **strong**—honest copy plus segmented bar—but the three purple opacity steps (`1.0`, `0.65`, `0.40`) have low contrast differentiation and use `GeometryReader`.
- **Energy card lacks actions & visual encoding.** Rows show bare text (`Oriv Pulse — 196 mW`) with no proportional bars, no Quit button (violating *"Actions live where the problem is"*), and inconsistent icon sizes (`20 pt` live vs `18 pt` 24h).
- **High-value `Starts automatically` buried below the fold.** Users must scroll past three full-width cards (including an empty Attention card) to reach launch agents/daemons, then read a dense 3-line disclaimer paragraph before seeing a single item.
- **Performance:** `StartupRow` performs an `O(N)` linear scan of `model.snapshot.processes` inside `body` for *every* startup item on every tick.

---

### 2.6 Menu Bar Label & Dropdown (`menubar-light.png`, `menubar-dark.png`, `MenuBar.swift`)
*Highest-frequency surface in the product—needs the sharpest upgrade.*

- **Visible text truncation in both Light and Dark screenshots.**
  - `Used  12.51 GB / 1...` clips mid-number in the cramped right column beside the two `70×70 pt` gauge rings.
  - `spotlightknowle...` and `iconservicesage...` clip aggressively in the 340 pt panel because the invisible hover-only Quit button still reserves ~24 pt of empty dead space on the right margin—making `2.14 GB` sit visually misaligned from the `All good` pill above it!
- **Disabled-looking footer buttons (glass-on-glass).** `Open Oriv Pulse` (`.buttonStyle(.glassProminent)` untinted) and the Settings/Power buttons (`.buttonStyle(.glass)`) sit inside an already-glass popover and look greyed out / unclickable in both `menubar-light.png` and `menubar-dark.png`.
- **Accidental quit risk.** The `power` icon button terminates Oriv Pulse immediately with one click and no confirmation, silently stopping background monitoring and creating history gaps.
- **Limited utility vs. space spent.** The two big circular rings repeat the exact two percentages already shown in the menu bar label, while offering **no live trend**, **no CPU / Memory / Energy switcher** for Top Apps (a 6 GB leaking app at 0.5% CPU is invisible!), and **non-clickable rows** (cannot click an app to inspect it in the main window).

---

### 2.7 Settings (`settings-light.png`, `settings-dark.png`, `SettingsView.swift`)
- **Solid native foundation**, with three concrete polish gaps:
  1. **Inconsistent section footers:** Section 1 puts its helper text in `Section { ... } footer: { ... }` (outside the grouped box), while `Sampling`, `High CPU`, and `Network` put helper text *inside* the grouped box as a separated row (`settings-light.png`).
  2. **Tab bar styling:** `TabView` renders text-only segmented tabs (`General | Menu Bar | Alerts | Privacy`) without icons; adopting macOS Settings toolbar-style icon+label tabs (or sidebar-style when Settings grows in v2) improves glanceability.
  3. **Sparse `Menu Bar` tab:** Only four radio buttons in a 560×420 pane. Adding a **live simulated menu bar preview** and a compact stacked-label toggle turns it into a signature macOS moment.

---

### 2.8 Onboarding (`onboarding-light.png`, `onboarding-dark.png`, `OnboardingView.swift`)
- **`Get Started` button looks disabled** in both Light and Dark mode (`onboarding-light.png`, `onboarding-dark.png`) due to untinted `.glassProminent`.
- **Dark app icon shown in Light Mode:** `NSApp.applicationIconImage` pulled the system’s Dark icon rendition into Light onboarding.
- **Unanchored permission controls:** The login-item checkbox and notifications row float loosely below the 3 value props without a grouped surface, and the title uses an ad-hoc `.font(.system(size: 22, weight: .semibold))` instead of a `PulseType` token.

---

## 3. Target Design Direction

### 3.1 Information Architecture: Consolidate from 5 Sections to 4

**Are 5 sections right? No.** `Apps` and `Processes` represent the same live-inspection job at two levels of granularity, while `Optimise` is half-redundant with `Overview` and `Apps`. Consolidating to **4 sharply distinct sections** eliminates duplicate cards, tightens mental models, and leaves room in the sidebar for v2’s **multi-device switcher** (`This Mac`, `iPhone`, `All Devices`).

| Section | Shortcut | SF Symbol | Single Clear Job |
| :--- | :---: | :--- | :--- |
| **Overview** | `⌘1` | `gauge.with.dots.needle.33percent` | *"Is my Mac healthy right now, and what’s driving load?"* |
| **Activity** | `⌘2` | `square.grid.2x2` | *"Inspect and control everything running."* Toolbar segmented toggle switches **Apps** (default, grouped) ↔ **Processes** (all raw PIDs, multi-select, `⌘⇧P`). |
| **History** | `⌘3` | `clock.arrow.circlepath` | *"What caused yesterday’s slowdown or battery drain?"* (1h / 6h / 24h now; 7d / 30d in v2). |
| **Insights** *(replaces Optimise)* | `⌘4` | `stethoscope` *(or `heart.text.square`)* | *"Understand memory composition, 24h energy hogs, and background startup items."* Badge shows active attention count. |

**Sidebar structure (v2-ready):**
- Group header `THIS MAC` containing the 4 sections (in v2, paired devices appear naturally as sibling sidebar groups or a top device picker).
- **Calm sidebar footer:** Remove the redundant live CPU/Memory progress bars from the sidebar footer (they duplicate Overview and trigger sidebar redraws every tick). Keep a single, quiet, honest telemetry line: `Pulse · 0.6% CPU · 78 MB` (updated only when formatted text changes, clickable to open `Settings ▸ Privacy`).

---

### 3.2 Overview Layout: Quiet Health, Balanced Vitals, Clickable Consumers

1. **Compact Health Header (no empty Attention card!).**
   - When healthy: single clean line (`✓ Everything looks normal · Up 5d 3h · 9 apps · 699 processes`) + trailing subtle status pill (`Updated 11:23:02`).
   - When elevated/critical: expands cleanly into an **inline tinted Attention Banner** right under the header with a direct `Quit…` or `Inspect` button. Zero screen real estate wasted when everything is fine.
2. **4 Balanced Vital Tiles (every tile has a purposeful visual footer):**
   - **CPU:** Big value (`9.6%`), `User 7.0% · System 2.6%`, **15m Canvas sparkline** with dynamic soft floor (`0...max(30, peak * 1.25)`) so low loads remain legible while still conveying scale.
   - **Memory:** Big value (`12.37 GB`), `of 16 GB · Swap 1.81 GB`, **compact stacked App / Wired / Compressed / Cached bar** (not a flat sparkline!).
   - **Energy & Thermal:** Big value (`4.2 W` or `80% · On power`), `Thermal nominal · 6h 12m left` (or `Desktop · Nominal`), **15m power/activity bar or battery level meter**.
   - **Disk & Network:** Big value (`127.8 GB free`), `of 460 GB · ↓ 8 kB/s ↑ 5 kB/s`, **storage capacity bar** (fills the former empty white void).
   - *Badge discipline:* Normal tiles show **no green `✓ Normal` pill**—badges appear *only* when a metric is `Elevated` or `Critical`.
3. **Balanced 2-Column Lower Row:**
   - **Left (~62%): Top Consumers** with `CPU | Memory | Energy` segmented control. Rows are **clickable** (jumps straight to `Activity` with that app selected in the inspector). Inline bars sit in a dedicated fixed-width right column (`72 pt`) beside the metric value—never stretched awkwardly under the app name.
   - **Right (~38%): This Mac Hardware Card** with right-aligned values (Thermal, Memory pressure, Battery, Network throughput, Uptime) and a **full-width grouped `CoreClusterView`** separating Efficiency cores (`E`) and Performance cores (`P`) with crisp labels and proportional widths.

```text
+---------------------------------------------------------------------------------------------------+
| ● ● ●  [◫]   Overview                                                    Updated 11:23:02         |
+---------------------+-----------------------------------------------------------------------------+
| THIS MAC            |  (✓) Everything looks normal                                                |
| [●] Overview        |      Up 5d 3h · 9 apps open · 699 processes                                 |
|  ⊞  Activity        |  [Only if alert active: ⚠ OrbStack using 184% CPU for 6m       [Quit…] [→]] |
|  ↺  History         |                                                                             |
|  🩺 Insights    (0) |  +----------------+ +----------------+ +----------------+ +---------------+ |
|                     |  | 🔲 CPU         | | 🧠 Memory      | | ⚡ Energy      | | 💽 Storage    | |
|                     |  | 9.6%           | | 12.37 GB       | | 80% · AC       | | 127.8 GB free | |
|                     |  | User 7 · Sys 3 | | 16 GB · 1.8 Sw | | Thermal normal | | of 460 GB     | |
|                     |  | ▁▁▂▁▂▃▂▂▁▁▁▁   | | [████▓▓▒▒░░    ] | | [████████░░  ] | | [█████████░░ ]| |
|                     |  +----------------+ +----------------+ +----------------+ +---------------+ |
|                     |                                                                             |
|                     |  +-------------------------------------------+ +--------------------------+ |
|                     |  | Top consumers         [CPU|Memory|Energy] | | This Mac                 | |
|                     |  |                                           | |                          | |
|                     |  | [🟣] OrbStack  2   [████░░]  23%  2.1 GB ›| | Thermal          Nominal | |
|                     |  | [⌘]  claude        [█░░░░░] 3.3%  210 MB ›| | Memory pressure   Normal | |
|                     |  | [∞]  Oriv Pulse    [█░░░░░] 1.1%   78 MB ›| | Network   ↓ 8kB  ↑ 5kB/s | |
|                     |  | [⌘]  t3            [░░░░░░] 1.8%  422 MB ›| | Uptime             5d 3h | |
|                     |  | [🟦] Finder    3   [░░░░░░] 1.3%  273 MB ›| | Processes  699 · 1645 th | |
|                     |  |                                           | |                          | |
|                     |  | Show All Activity →                       | | CPU Cores                | |
|                     |  |                                           | | E (4)      P (6)         | |
|                     |  |                                           | | ▂▁▃▁   │   ▄▂▅▁▂▁      | |
|                     |  +-------------------------------------------+ +--------------------------+ |
| ------------------- |                                                                             |
| Pulse 1.1% · 78 MB  |                                                                             |
+---------------------+-----------------------------------------------------------------------------+
```

---

### 3.3 Activity (Apps + Processes) & App Inspector

- **Unified toolbar with clear `ToolbarSpacer` grouping:**
  - Mode toggle: `[ Apps | Processes ]`
  - Filter menu or compact segmented filter: when in `Apps` mode, default to **`Apps`** (not `All`), with `Apps | Background | System | All`; when in `Processes` mode, `All | My Processes | System`.
  - `ToolbarSpacer(.fixed)` → `Search` (`⌘F`) → `Inspector` toggle (`⌘I`).
  - Move `Quit…` out of the cramped right-hand toolbar cluster and place it directly inside the Inspector header (and row context menu / keyboard `⌘⌫`), eliminating the ambiguous floating `⊗` toolbar button.
- **Table readability & customization:**
  - Default visible columns in `Apps` mode (fits cleanly alongside a 340 pt inspector at 1280 pt with **zero clipping**): `Name`, `CPU` (number + subtle bar), `Memory`, `Energy`, `Processes`. Hide `Threads`, `Disk`, and `Type` by default, with native SwiftUI **`TableColumnCustomization`** so power users can enable them anytime.
  - Render zero/negligible readings (`0 W`, `0 KB/s`) as subtle tertiary `"—"` so active consumers stand out immediately.
  - Give non-bundle CLI tools (`claude`, `t3`) and system daemons (`lsd`) clean, consistent **squircle icon badges** (neutral tinted rounded rect + crisp SF Symbol) so every row shares the exact visual weight and alignment of `.app` icons.
- **Refined App Inspector (`340 pt` frosted system `.inspector`):**
  - **Header:** 44 pt App Icon, Name, Bundle ID (copyable), uptime, **and inline primary action row right below the header**: `[ Quit… ]` (bordered/destructive-ready), `[ 📁 ]` (Show in Finder), `[ 🔔 / 🔕 ]` (Mute Alerts toggle).
  - **2×2 Stat Grid:** Neutral `.primary` numerals (`21%`, `2.11 GB`, `3h 51m`, `—`) with small colored metric dots—clean, calm, high-contrast.
  - **Single Unified History Chart** (removes the redundant 15m sparkline): picker for `[ 15m | 1h | 24h ]` + `[ CPU | Memory ]`, showing only the recorded span cleanly without Day-1 empty-axis squash.
  - **Processes Disclosure/List:** Fixed PID formatting (`PID 76882`, no commas), plus a `"Show in Processes →"` link that switches to Processes mode pre-filtered to this app.

```text
+---------------------------------------------------------------------------------------------------+
| ● ● ●  [◫]   Activity · 14 apps         [Apps|Processes]  [Apps ▾]    [🔍 Search]  [◫]            |
+---------------------+---------------------------------------------------+-------------------------+
| THIS MAC            | Name                      CPU v   Memory  Energy  | [🟣] OrbStack           |
|  ◔  Overview        | ------------------------------------------------- |      dev.kdrag0n.MacVirt|
| [●] Activity        | [🟣] OrbStack  2    [███ ]  21%   2.11 GB      —  |      Running 17h 4m     |
|  ↺  History         | [∞]  Oriv Pulse     [█   ] 1.4%   78.2 MB   18 mW | [Quit…]  [📁]  [🔔 Mute]|
|  🩺 Insights        | [🟦] Finder    3    [    ] 0.4%  273.3 MB      —  |                         |
|                     | [🔋] Amphetamine    [    ] 0.3%   35.3 MB      —  | +---------+ +---------+ |
|                     | [🧭] Toolkit        [    ] <0.1%  39.2 MB      —  | | ● CPU   | | ● Memory| |
|                     | [⚙]  Control Center [█   ] 3.5%   87.7 MB    2 mW | | 21%     | | 2.11 GB | |
|                     |                                                   | +---------+ +---------+ |
|                     |                                                   | +---------+ +---------+ |
|                     |                                                   | | CPU time| | ● Energy| |
|                     |                                                   | | 3h 51m  | | —       | |
|                     |                                                   | +---------+ +---------+ |
|                     |                                                   |                         |
|                     |                                                   | Usage      [CPU|Memory] |
|                     |                                                   | [ 15m | 1h | 24h ]      |
|                     |                                                   | 60% ┐      ╭─╮          |
|                     |                                                   | 30% ┤  ╭───╯ ╰──╮       |
|                     |                                                   |  0% ┴──┴────────┴───    |
|                     |                                                   | Peak 54% at 11:20 PM    |
|                     |                                                   |                         |
|                     |                                                   | Processes (2)   Show →  |
|                     |                                                   | OrbStack Helper  21%    |
|                     |                                                   |   PID 76882 · 2.06 GB   |
|                     |                                                   | OrbStack        <0.1%   |
|                     |                                                   |   PID 76875 · 50.4 MB   |
| ------------------- |                                                   |                         |
| Pulse 1.1% · 78 MB  |  (In Processes mode, toast lifts above glass bar) |                         |
+---------------------+---------------------------------------------------+-------------------------+
```

---

### 3.4 History: Honest Gaps, Zero Layout Bounce, Vectorized Charts

- **Smart initial range & honest unrecorded-time shading:**
  - If `< 90 minutes` of history exists in the store, automatically default the segmented picker to **`1 Hour`** (instead of `24 Hours`) so Day-1 users see a rich, readable curve immediately—never a 12-pixel sliver.
  - Whenever a selected range (`6h`, `24h`, and future `7d`/`30d`) starts earlier than the earliest recorded sample or contains sleep gaps, draw a **subtle diagonal/tinted "Not recording" band** (`RectangleMark` with `.quaternary.opacity(0.45)`) and show a single quiet coverage chip in the header (`Recorded 21m of 24h · gaps from sleep or quit`).
- **Compact KPI Summary Strip** at top of History: `Avg CPU`, `Peak CPU` (with timestamp), `Peak Memory`, `Alerts triggered`.
- **Synchronized Stacked Charts with Metric Tabs or Compact Stack:**
  - Keep **CPU** and **Memory** stacked with synchronized X-axis crosshair, and add an optional **Energy** toggle/pill so all three core metrics have history without turning the page into an endless vertical scroll.
  - Use **explicit Y-axis ceilings** matching real hardware (`16 GB` rather than `15 GB`, and `0–100%` or peak-adaptive ticks for CPU).
  - **No layout bounce on hover/click:** Replace the dynamically inserted `SpikeCard` with a **persistent docked Moment Inspector** (either a fixed-height card pinned beside/below the charts showing *"Click or drag on a chart to inspect which apps drove that minute"* in its idle state, or a real macOS `.inspector` drawer on `HistoryView`!). Using `.inspector` on History keeps the charts rock-steady while scrubbing and maintains strict architectural consistency with `Activity`!
- **Real Sortable `Table` for Top Apps in Range:**
  - Replace the static `Grid` (`UsageTable`) with a compact sortable `Table` (or interactive sorted list with column headers), supporting sorting by `CPU time`, `Peak CPU`, `Avg memory`, `Peak memory`, and `Active`. Clicking an app opens its detail or highlights its contribution.

```text
+---------------------------------------------------------------------------------------------------+
| ● ● ●  [◫]   History · Stored on this Mac              [1h|6h|24h]  [↑ Export CSV]  [◫]           |
+---------------------+---------------------------------------------------+-------------------------+
| THIS MAC            | Avg CPU 11%   Peak CPU 54% (11:20 PM)   Peak Mem 12.4 GB   Coverage 21m/24h |
|  ◔  Overview        |                                                   | Moment Inspector        |
|  ⊞  Activity        | +-----------------------------------------------+ |                         |
| [●] History         | | CPU  ·  Average & peak per minute             | | 11:20 PM                |
|  🩺 Insights        | | 100%                                          | | CPU 24% · Peak 54%      |
|                     | |  50%  ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░      ╭╮   | | Memory 12.35 GB         |
|                     | |   0%  ░░░░░ Pulse not running ░░░░░  ╭───╯╰─  | |                         |
|                     | |       5 AM       11 AM       5 PM   11:20 PM  | | Top apps at 11:20 PM    |
|                     | +-----------------------------------------------+ |                         |
|                     |                                                   | [🟣] OrbStack           |
|                     | +-----------------------------------------------+ |      avg 18% · peak 54% |
|                     | | Memory  ·  Peak 12.35 GB of 16 GB             | |      2.34 GB            |
|                     | | 16 GB ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░           | |                         |
|                     | |  8 GB ░░░░░ Pulse not running ░░░░░  ━━━━━━━  | | [⌘]  claude 2.1.332   |
|                     | |  0 GB ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░           | |      avg 2.1% · 11%   |
|                     | |       5 AM       11 AM       5 PM   11:20 PM  | |      211 MB           |
|                     | +-----------------------------------------------+ |                         |
|                     |                                                   | [⌘]  t3                 |
|                     | +-----------------------------------------------+ |      avg 1.4% · 11%   |
|                     | | Top apps in last 24 hours  [CPU|Memory|Energy]| |      422 MB           |
|                     | | App              CPU time v  Peak CPU  Peak M | |                         |
|                     | | [🟣] OrbStack          2m       54%   2.34 GB | |                         |
|                     | | [⌘]  claude           16s       11%    245 MB | | (Idle state: "Click a |
|                     | | [⌘]  t3               14s       11%    509 MB | |  point on any chart   |
|                     | +-----------------------------------------------+ |  to see what caused   |
| ------------------- |                                                   |  a spike.")           |
| Pulse 1.1% · 78 MB  |                                                   |                         |
+---------------------+---------------------------------------------------+-------------------------+
```

---

### 3.5 Menu Bar Dropdown & Status Item (Highest-Leverage Surface)

The menu bar panel is opened dozens of times a day for 3-second checks. Redesign it around **speed, zero truncation, and immediate action**:

1. **Menu Bar Status Item (`MenuBarLabel`):**
   - Keep `CPU and memory`, `CPU only`, `Memory only`, `Icon only`.
   - Add a **Compact Stacked** display option (2-line micro-typography: `CPU 14%` stacked over `MEM 78%` in 9 pt monospaced digits, à la iStat Menus 7) so notched MacBooks fit both numbers in half the horizontal width.
2. **Menu Bar Dropdown (`MenuBarPanel` — widen `340 pt → 364 pt`):**
   - **Header:** Brand teal glyph + `Oriv Pulse` + status pill (`All good` in quiet secondary/green only when calm; prominent amber/red when attention needed).
   - **Compact Live Vitals Card (replaces giant `70×70 pt` static rings):**
     - Two crisp horizontal rows: **CPU** (`14%` + mini 5m Canvas sparkline + bar) and **Memory** (`12.4 / 16 GB · 78%` + compact App/Wired/Compressed bar + `Normal` pressure word). Zero text clipping!
     - One-line telemetry strip underneath: `↓ 1 kB/s  ↑ 1 kB/s  ·  ⚡ 80% AC  ·  Thermal normal`.
   - **Top 5 Apps with `CPU | Memory | Energy` micro-switcher:**
     - **Clickable rows:** Clicking any app opens the main window straight to `Activity` with that app selected in the Inspector.
     - **Clean Quit affordance without dead right-margin gap:** Right-align `CPU` and `Memory` cleanly to the edge when idle; on row hover (or keyboard focus), swap/reveal a compact trailing `Quit` pill button smoothly so idle rows align flush with the header pill.
   - **Native Non-Stacked Footer Controls:**
     - Replace `.buttonStyle(.glassProminent)` and `.buttonStyle(.glass)` (which caused glass-on-glass washout) with `.buttonStyle(.borderedProminent).tint(PulseColor.brand)` for `"Open Oriv Pulse"` and `.buttonStyle(.bordered)` for Settings (`gearshape`) + an overflow `···` `Menu` containing `"Pause Monitoring"`, `"Settings…"`, and `"Quit Oriv Pulse"` (preventing accidental termination).

```text
+--------------------------------------------+
| ∞  Oriv Pulse                   (✓ Normal) |
+--------------------------------------------+
| CPU       14%   ▁▁▂▃▂▁▁▁  User 9% · Sys 5% |
| [██░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░] |
|                                            |
| Memory    78%   12.4 of 16 GB · Normal     |
| [██████████▓▓▓▓▓▓▒▒▒▒▒▒░░░░░░░░░░░░░░░░░░] |
|                                            |
| ↓ 1 kB/s  ↑ 1 kB/s   ·   80% AC · Nominal  |
+--------------------------------------------+
| Top apps                [CPU | Mem | Ener] |
| [🟣] OrbStack                20%   2.19 GB |
| [∞]  Oriv Pulse             1.2%   78.4 MB |
| [⚙]  Control Center         6.6%   87.7 MB |
| [⚙]  spotlightknowledged    5.2%   13.2 MB |  <- hover swaps/reveals [Quit]
| [⌘]  t3                     1.3%  422.5 MB |
+--------------------------------------------+
| [ Open Oriv Pulse ]           [⚙]   [···] |  <- teal borderedProminent; Quit safely in ···
+--------------------------------------------+
```

---

### 3.6 App Identity, Icons & Brand Polish
- **Activate Oriv Teal (`#2E6A6D` / `#7CC4C0`)** via an Asset Catalog `AccentColor` (or `.tint(PulseColor.brand)` at the `Window` / `MenuBarExtra` / `Settings` root). Keep it disciplined: primary CTAs, sidebar selection accent, active links, and subtle brand marks—never flooding data surfaces.
- **Normalize non-app icons (`AppIconView`):** Give CLI executables (`terminal`) and system/background daemons (`gearshape.2`) a subtle `RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)` container filled with `.quaternary` so they share the optical footprint and baseline alignment of macOS `.app` squircles.
- **Onboarding icon:** Render the light/dark adaptive icon asset (`AppIcon` image resource rather than `NSApp.applicationIconImage`) so Light Mode onboarding always shows the bright teal porcelain icon.

---

## 4. Design-System Changes (`Packages/PulseKit/Sources/PulseDesign`)

### 4.1 Token Additions, Removals & Refinements (`Tokens.swift`)

| Category | Change | Concrete Specification |
| :--- | :--- | :--- |
| **Brand & Accent** | **Wire up `PulseColor.brand`** | Add `AccentColor.colorset` matching `PulseColor.brand` (`#2E6A6D` light / `#7CC4C0` dark). Add `PulseColor.brandSubtle` (`brand.opacity(0.12)` light / `0.18` dark) for subtle badges and focus rings. |
| **Surface & Text** | **Add semantic tokens** | Add `PulseColor.cardBackground` (`Color(nsColor: .controlBackgroundColor)` in Light / elevated neutral in Dark so cards remain crisp over Tahoe window chrome) and `PulseColor.mutedValue` (`.tertiary`) for zero/negligible table cells (`—`). |
| **Memory Segments** | **Differentiate tonal steps** | Replace 3 raw opacity steps of `MetricKind.memory.color` with explicit semantic tones (`memoryApp`, `memoryWired`, `memoryCompressed`, `memoryCached`) so Wired vs. Compressed remain distinct in Dark Mode and under Increase Contrast. |
| **Typography (`PulseType`)** | **Support Dynamic Type + Unit style** | Migrate fixed `.system(size:)` tokens to text-style–relative or `@ScaledMetric`-backed styles where macOS Larger Text applies; add `PulseType.heroTitle` (22 pt semibold for Onboarding) and `PulseType.metricUnit` (13 pt medium secondary for units beside hero numbers). |
| **Layout (`PulseLayout`)** | **Update dimensions** | Increase `menuBarPanelWidth` from `340` → `364`; add `inlineBarWidth: CGFloat = 56` (Overview/Activity table bars) and `compactChartHeight: CGFloat = 128`. |
| **Spacing / Radius** | **Concentricity check** | Keep `PulseSpacing` and `PulseRadius` scales (shared with Oriv Browser); document inner-radius rule (`innerRadius = outerRadius - padding`, e.g., `card 14` with `padding 12` → inner bar/tile `badge 6` or `control 8`). |

### 4.2 New & Updated Components (`Components.swift`)

1. **Replace `Sparkline` (Swift Charts) with `SparklineCanvas` (SwiftUI `Canvas`).**
   - Renders the exact same smooth gradient fill + 1.5 pt stroke using a single `Canvas` `Path` draw pass with zero Swift Charts view-tree overhead. Cuts per-tick Overview/Inspector chart cost drastically.
2. **Rewrite `UsageBar` without `GeometryReader`.**
   - Use a lightweight `Canvas` or `Color` + `.scaleEffect(x: clampedFraction, y: 1, anchor: .leading)` inside a clipped `Capsule`. Eliminates 600+ `GeometryReader` layout passes in `AppsView` and `TopAppsList`.
3. **Upgrade `TimelineChart` to vectorized Swift Charts (`LinePlot` / `AreaPlot`) + pre-computed segments.**
   - Pre-compute gap segments once on data load (`HistoryView.load()` / `AppDetailView.loadHistory()`), NOT inside `body` on every pointer hover.
   - Render continuous series with `LinePlot` / `AreaPlot` (stored properties on `TimelinePoint`), and render unrecorded gaps with subtle `RectangleMark` shading.
4. **Promote `MemoryCompositionBar` into `PulseDesign`.**
   - Extract and upgrade `OptimiseView`’s `MemoryBreakdown` (removing its `GeometryReader`, adding accessible hover tooltips per segment and a compact mode for Overview’s Memory tile and Menu Bar dropdown).
5. **Upgrade `MetricTile` with a generic `@ViewBuilder footer`.**
   - Allows CPU to render `SparklineCanvas`, Memory to render `MemoryCompositionBar(compact: true)`, and Disk to render a storage capacity bar—eliminating blank tile footers while preserving uniform card height.
6. **Add `CoreClusterView` (replaces cramped `CoreBars`).**
   - Full-width responsive layout separating Efficiency and Performance core groups with crisp labels, static updates (no tick-to-tick Core Animation churn), and per-core hover tooltips.
7. **Add `StatusStrip` (replaces redundant `AttentionCard` on Overview/Insights).**
   - Single-line calm header when normal; expands into an actionable elevated/critical banner only when `attention` is non-empty.
8. **Update `PulseGlass` & `GlassEffectContainer` helper.**
   - Keep `pulseGlass(in:)` strictly for floating overlays on solid canvases (`ToastView`, `SelectionActionBar`). Wrap sibling custom glass pills in `GlassEffectContainer(spacing:)` whenever two glass controls sit adjacent. Explicitly document: *never use `.glass` / `.glassProminent` button styles inside `MenuBarExtra(.window)`*.
9. **Add `MetricRow` / unified `AppSummaryRow`.**
   - One shared, keyboard-focusable, clickable row component used across Overview, Menu Bar, and Insights—replacing three divergent implementations (`TopAppRow`, `MenuBarAppRow`, inline `HStack`s in `OptimiseView`).

### 4.3 Performance-First Motion Policy

To honor Pulse’s core promise (lowest possible CPU, GPU, and energy footprint):

1. **Zero continuous or idle animations.** No `TimelineView`, no pulsing dots, no shimmering placeholders, no looping gradients.
2. **Static updates on background sample ticks.** Remove `.animation(PulseMotion.standard, value: ...)` from `CoreBars`, `GaugeRing`, and `UsageBar`. Live telemetry updates snap cleanly every 5 s (or 2 s/10 s) with **zero per-tick Core Animation frames**.
3. **Selective `numericText` transitions.** Keep `.contentTransition(.numericText(value:))` *only* on the 4 hero `MetricTile` values when `accessibilityReduceMotion == false` (and never inside 600-row tables or menu bar labels).
4. **Motion is strictly user-initiated.** Reserve `PulseMotion.quick` (0.12 s) and `PulseMotion.spring` (0.38 / 0.88) exclusively for user-triggered UI state changes: toast appearance, `SelectionActionBar` reveal, inspector show/hide, and mode switches—always routed through `PulseMotion.adaptive(reduceMotion, ...)`.
5. **Scoped view invalidation.** Extract leaf subviews conforming to `Equatable` (or taking narrow primitive props instead of reading `@Environment(PulseModel.self)` at container roots) so a 5-second tick updates only changed numbers and never re-diffs static chrome.

---

## 5. Prioritised Implementation Plan

### P0 — Highest Impact, Low Cost (Immediate Polish & Performance Wins)

| # | Item | Files Affected | Effort | CPU & Memory Impact |
| :-: | :--- | :--- | :-: | :--- |
| **P0.1** | **Wire Oriv Teal brand accent & fix disabled-looking `.glassProminent` buttons.** Add `AccentColor` (`#2E6A6D`/`#7CC4C0`), apply `.tint(PulseColor.brand)` on primary CTAs, replace glass-on-glass buttons in `MenuBarPanel` with `.borderedProminent` / `.bordered`, and fix Light Mode icon in `OnboardingView`. | `Assets.xcassets`, `OrivPulseApp.swift`, `MenuBar.swift`, `OnboardingView.swift`, `Tokens.swift` | **S** | **None** (reduces slight GPU compositing in MenuBar by removing redundant glass-on-glass layers). |
| **P0.2** | **Replace `UsageBar` `GeometryReader` & `Sparkline` Swift Charts with lightweight `Canvas` / `scaleEffect`.** Remove hardcoded tick animations in `GaugeRing` and `CoreBars`. | `Components.swift`, `OverviewView.swift` | **S** | **Reduces CPU & memory** (eliminates 3 live Swift Charts view hierarchies on Overview, 600+ `GeometryReader` layout passes in tables, and per-tick CA animations). |
| **P0.3** | **Fix Menu Bar truncation, dead right margin & accidental Quit button.** Widen panel `340 → 364 pt`, shorten/stack memory readout, flush-align numbers with reveal-on-hover/focus Quit, and move `Quit Oriv Pulse` into a `···` menu. | `MenuBar.swift`, `Tokens.swift` | **S** | **None** |
| **P0.4** | **Fix Day-1 empty History chart & `SpikeCard` layout bounce.** Default History range to `1 Hour` when `< 90m` of data exists; pre-compute `TimelineChart` gap segments outside `body`; render unrecorded ranges with subtle shaded bands; dock Moment Breakdown in a fixed slot or `.inspector`. | `HistoryView.swift`, `Components.swift`, `AppsView.swift` | **M** | **Reduces CPU** (stops re-sorting and recomputing gap segments on every hover frame and eliminates full-page ScrollView relayout on click). |
| **P0.5** | **Fix Processes glass-on-glass collision, remove permanent roadmap banner & fix PID comma bug.** Offset `ToastView` when `SelectionActionBar` is active (or unify bottom slot); move restricted-process note to a subtitle popover; format PIDs with `.grouping(.never)` in `AppDetailView`. | `RootView.swift`, `ProcessesView.swift`, `AppsView.swift` | **S** | **None** |
| **P0.6** | **Stop redundant table sorting & linear scans in `body`.** Memoize/cache filtered+sorted rows in `AppsView` and `ProcessesView` (updating only on snapshot/filter/search/sort changes) and build a `path → ProcessSample` dictionary once in `OptimiseView` instead of `O(N)` scan per `StartupRow`. | `AppsView.swift`, `ProcessesView.swift`, `OptimiseView.swift` | **S** | **Reduces CPU** significantly when interacting with Apps, Processes, or Optimise (eliminates 600–700 item re-sorts on selection/inspector toggles). |

---

### P1 — Core UX, Visual Hierarchy & IA Elevation

| # | Item | Files Affected | Effort | CPU & Memory Impact |
| :-: | :--- | :--- | :-: | :--- |
| **P1.1** | **Consolidate 5 sidebar sections → 4 (`Overview`, `Activity`, `History`, `Insights`) + quiet sidebar footer.** Group under `This Mac`; unify `Apps` and `Processes` under `Activity` with toolbar `[Apps \| Processes]` switcher (`⌘⇧P`); replace `wand.and.sparkles.inverse` with `stethoscope`; replace live sidebar bars with quiet `Pulse · X% · Y MB` footer. | `RootView.swift`, `PulseModel.swift`, `OrivPulseApp.swift`, `AppsView.swift`, `ProcessesView.swift`, `OptimiseView.swift` | **M** | **Reduces CPU** slightly (removes per-tick `UsageBar` redraws inside the `NavigationSplitView` sidebar). |
| **P1.2** | **Redesign Overview (`StatusStrip`, 4 balanced tiles, clickable Top Consumers, full-width `CoreClusterView`).** Collapse `AttentionCard` into inline `StatusStrip`; remove normal-state badge spam; put `MemoryCompositionBar` in Memory tile, storage bar in Disk tile, add Energy tile/readout; make Top Apps clickable with `CPU \| Memory \| Energy` switcher and compact right-aligned bars; right-align `This Mac` values and expand E/P core clusters full-width. | `OverviewView.swift`, `Components.swift`, `PulseModel.swift` | **M** | **Reduces CPU** (fewer duplicate views; `SparklineCanvas` + static `CoreClusterView` + scoped subviews). |
| **P1.3** | **Upgrade Menu Bar Panel to compact live meters + `CPU \| Memory \| Energy` tabs + clickable rows.** Replace `70×70` rings with compact horizontal CPU sparkline/bar + Memory composition bar + Network/Battery strip; add metric switcher for Top 5 Apps; click row → open Activity Inspector. | `MenuBar.swift`, `Components.swift`, `PulseModel.swift` | **M** | **None to tiny reduction** (replaces two animated `GaugeRing`s with static `Canvas` meters; only rendered while popover is open). |
| **P1.4** | **Refine Activity (`Apps` default filter, `TableColumnCustomization`, App Inspector polish).** Default to `Apps` filter; show 5 crisp default columns (`Name`, `CPU`, `Memory`, `Energy`, `Processes`) with `TableColumnCustomization` for `Threads`/`Disk`/`Type`; dim zero values to `"—"`; neutralize Inspector KPI number colors; move actions + Mute toggle under Inspector header; unify 15m/1h/24h into one Inspector chart; add squircle fallback badges in `AppIconView`. | `AppsView.swift`, `RootView.swift`, `Components.swift` | **M** | **Reduces CPU & memory** (default `Apps` filter renders ~15–30 rows instead of 600+, and removing the duplicate 15m Swift Chart from the Inspector saves a full chart pass). |
| **P1.5** | **Refine History (`Table` for Top Apps, Energy toggle, coverage header, duplicate-name dedup).** Replace static `UsageTable` `Grid` with sortable, clickable `Table`; add summary KPI strip; add Energy history option; group/disambiguate duplicate app names in history summaries. | `HistoryView.swift`, `Components.swift` | **M** | **Small increase (<1 MB)** when History is open (native `Table` vs `Grid`, still virtualized and idle when off-screen). |
| **P1.6** | **Reorganize `Insights` (formerly Optimise) & polish Settings + Onboarding.** Remove duplicate `AttentionCard`; elevate `Starts automatically` above the fold (2-column or tighter cards); add Quit actions and usage bars to Energy rows; normalize Settings section footers; add live Menu Bar preview card to `Settings ▸ Menu Bar`; group Onboarding setup toggles in a card. | `OptimiseView.swift`, `SettingsView.swift`, `OnboardingView.swift`, `Tokens.swift` | **M** | **None** |

---

### P2 — World-Class Craft & v2 Ecosystem Foundations

| # | Item | Files Affected | Effort | CPU & Memory Impact |
| :-: | :--- | :--- | :-: | :--- |
| **P2.1** | **Migrate `TimelineChart` to vectorized Swift Charts (`LinePlot` / `AreaPlot`) for 7d & 30d History.** Store flat pre-segmented point arrays and use `KeyPath`-driven vectorized plots so 7-day / 30-day datasets render smoothly with minimal main-thread time. | `Components.swift`, `HistoryView.swift`, `AppsView.swift` | **M** | **Reduces CPU & memory** on dense historical datasets (critical prerequisite for v2’s 7d/30d views). |
| **P2.2** | **Add Stacked Compact Menu Bar Label style (for notched MacBooks).** Offer a 2-line stacked `CPU / MEM` status item layout (rendered via crisp attributed/template drawing at display-precision equality so it only redraws when integers change). | `MenuBar.swift`, `PulseSettings.swift`, `SettingsView.swift` | **S** | **None** (gated by existing `MenuBarReading` display-precision `Equatable` check). |
| **P2.3** | **Keyboard-first power polish (`⌘K` / quick jump & Process Inspector).** Add `⌘F` focus everywhere, `⌘I` inspector toggle, `⌘⌫` graceful Quit confirmation, and a lightweight Process Detail inspector in `Activity ▸ Processes` (path, parent PID, user, jump to parent App). | `AppsView.swift`, `ProcessesView.swift`, `OrivPulseApp.swift` | **M** | **None** |
| **P2.4** | **Cross-surface `PulseDesign` readiness for Widgets, Live Activities & iPhone Companion (v2).** Extract platform-neutral metric tokens, compact `MetricTile` / `MemoryCompositionBar` / `SparklineCanvas` variants, and `This Mac` / multi-device sidebar section headers into `PulseDesign`. | `Tokens.swift`, `Components.swift`, `DesignGallery.swift`, `RootView.swift` | **L** | **None** (architectural token & component hygiene). |
| **P2.5** | **Fix `DebugSnapshots` Dark Mode propagation & add Design Gallery contrast audit.** Set `.preferredColorScheme(appearance == .darkAqua ? .dark : .light)` on the snapshot root view so automated light/dark visual regressions actually verify Dark Mode on all 8 screens. | `DebugSnapshots.swift`, `DesignGallery.swift` | **S** | **None** (Debug-only tooling). |

---

## 6. Open Questions for the Product Owner

1. **4 sections vs. 5 sections — and naming `Optimise`:** Are you comfortable merging `Apps` and `Processes` into a single **Activity** section (with an `[Apps | Processes]` toolbar switch + `⌘⇧P`) and renaming **Optimise** to **Insights** (or **System Health**)? *Recommendation: Yes—it eliminates redundant cards, removes "cleaner app" connotations, and clears sidebar room for v2 multi-device views.*
2. **Default filter on Apps:** Should the Apps view default to **Apps** (real GUI apps, ~10–25 rows) rather than **All** (~600 rows including system daemons)? *Recommendation: Yes—this is Pulse’s single biggest usability advantage over Activity Monitor.*
3. **Overview’s 4th vital tile (Energy vs. Network vs. Disk):** Right now Overview shows CPU, Memory, Network, and Disk, omitting Energy. Should we make the 4 hero tiles **CPU, Memory, Energy/Battery, and Storage** (moving live Network `↓ / ↑` into the `This Mac` card and Menu Bar), or keep **Network** as a hero tile and show **Energy** inside `This Mac`? *Recommendation: Put Energy/Battery in the 4-tile hero row on laptops (since Energy is a core Pulse pillar) and show Network in `This Mac` + Menu Bar.*
4. **One-click Quit safety in the Menu Bar:** Currently clicking Quit in `MenuBarPanel` sends a graceful quit immediately without confirmation, while the main window always shows a `Quit / Force Quit / Cancel` alert. Should Menu Bar stay instant graceful quit (with an Undo/Toast notice) or require a two-step inline confirmation (`Quit` → `Confirm?`) to prevent misclicks on a moving top-5 list? *Recommendation: Two-step inline click or freeze row ordering while hovered (`@State` snapshot lock during hover) so a sudden CPU reorder never makes you quit the wrong app!*
5. **Oriv Family surface warmth:** `Assets/Brand/README.md` notes that Oriv Browser and Oriv Pulse share warm porcelain (`#FFF7ED`) alongside teal/plum. Should Pulse stay strictly system neutral gray/white on content surfaces (maximum macOS HIG neutrality), or adopt a whisper-subtle porcelain/teal tint on onboarding and empty states? *Recommendation: Stay strict system neutral on data surfaces for maximum legibility, and reserve subtle teal + porcelain accents for Onboarding, Brand icons, and primary CTAs.*


---

## Implementation note (2026-11-30)

Implemented with the product owner's go-ahead, using the recommended answers to the open questions (four sections; Apps defaults to open apps; Overview tiles CPU, Memory, Energy, Storage; two-click Quit in the menu bar).

- Done: P0.1 (teal primary buttons, no glass-on-glass in the menu bar panel), P0.2, P0.3, P0.4, P0.5, P1.1 to P1.6, the dark-mode snapshot fix from P2.5.
- Not done: memoised table rows (P0.6). Measuring showed sorting isn't the cost; the default Apps filter cut Activity ▸ Apps from about 2% to 0.8% CPU instead. Also not done: `TableColumnCustomization` for Processes, vectorised `LinePlot` charts (P2.1), the stacked menu bar label (P2.2), keyboard power features (P2.3), and the AppKit status item.
- Corrections to the critique: the accent colour was already set globally in the asset catalog. The "disabled-looking" prominent buttons are how macOS draws them in an inactive window, which is how the snapshots are captured.
