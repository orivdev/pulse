# Oriv Pulse design system

Pulse follows Apple's Human Interface Guidelines for macOS 26 (Liquid Glass) and shares Oriv Browser's token scale through OrivKit (`OrivDesign`) so both apps feel like one family. Tokens and shared SwiftUI components live in `Packages/PulseKit/Sources/PulseDesign`. In Debug builds, **Help ▸ Design Gallery** shows every component.

Items planned for 1.3 and demonstrated in [docs/design/1.3/mocks/index.html](design/1.3/mocks/index.html) that are not yet wired into app screens are explicitly marked **Proposed**.

---

## 1. Principles

1. **Answer three questions fast.** Open Pulse, know in two seconds whether the Mac is fine; if it isn't, see what caused it and act right there.
2. **Calm by default.** No alarm language, no green "Normal" badge spam on healthy surfaces, and nothing to "clean".
3. **Honest numbers.** Gaps from sleep, quitting or pausing are shaded as gaps; estimates (per-app power) are labelled; macOS-hidden processes carry a lock; Storage only moves reviewed items to the Trash.
4. **Light by construction.** Pulse's own cost (~0.3% idle CPU, ≤ 2% open) is a design constraint: zero live-value animation, zero continuous idle animations, and shape-based primitives inside lists and tiles.
5. **Progressive disclosure.** Overview → Activity (Apps or Processes) → Inspector (details, history, child processes).
6. **Private.** No accounts, no servers, no telemetry; Pulse audits its own sockets in Settings ▸ Privacy.

---

## 2. Liquid Glass rules

1. **Glass is for navigation and floating controls only.** System containers (`NavigationSplitView`, `.toolbar`, `.inspector`, `MenuBarExtra`, sheets and menus) provide Liquid Glass automatically. Custom glass is limited to `pulseGlass(in:interactive:)` for floating overlays (`SelectionActionBar`, `ToastView`).
2. **Content sits on solid surfaces.** Charts, tables, cards and numbers live on `PulseCard` (`.background.secondary`) over solid window backgrounds, never on glass.
3. **Never stack glass on glass.**
   - Inside `MenuBarPanel` (which already sits on the system glass popover), use `.borderedProminent` tinted with `PulseColor.brand` and `.bordered` — never `.glass` or `.glassProminent`.
   - When a floating `SelectionActionBar` is visible at the bottom of a window (`model.hasFloatingBar == true`), `ToastView` lifts `52 pt` above it so two glass capsules never overlap.
4. **Tint only to carry meaning.** Prominent brand tint (`PulseColor.brand`) is reserved for the single primary action per surface (`Open Oriv Pulse`, `Get Started`, `Resume`, `Scan Caches & Developer Files` [Proposed]). Destructive actions use the system destructive role.
5. **Accessibility fallbacks.** Under Reduce Transparency or Increase Contrast, `pulseGlass` switches to a solid `windowBackgroundColor` surface with `PulseOutline.enhanced` (`1 pt`) border. Reduce Motion replaces sliding transitions with cross-fades (`PulseMotion.navigation(reduceMotion:)`).

---

## 3. Tokens

Shared Oriv scale tokens (`PulseSpacing`, `PulseRadius`, `PulseMotion`, `PulseOutline`, and standard `PulseType` styles) alias `OrivDesign` from OrivKit (pinned in `Packages/PulseKit/Package.swift`). Do not diverge from OrivKit's scale locally.

### Spacing (`PulseSpacing` → `OrivSpacing`)

| Token | Value | Typical use |
| --- | ---: | --- |
| `xxs` | 2 pt | Title-to-subtitle gap inside compact stacks |
| `xs` | 4 pt | Icon-to-label gap, badge vertical padding, row vertical padding |
| `small` | 8 pt | Intra-card control spacing, table cell icon-to-text gap, grid cell gutter |
| `medium` | 12 pt | Card-to-card horizontal gap, header-to-body gap inside cards, stat tile padding |
| `large` | 16 pt | Standard `PulseCard` inner padding; vertical stack gap between related cards **(Proposed for screen stacks)** |
| `larger` | 20 pt | Medium section separation |
| `xl` | 24 pt | Scroll view page padding, major section breaks, floating bar bottom inset |
| `xxl` | 32 pt | Onboarding sheet padding |

### Corner Radius (`PulseRadius` → `OrivRadius`, continuous)

| Token | Value | Concentric rule |
| --- | ---: | --- |
| `badge` | 6 pt | Small chips, compact menu bar rows |
| `control` | 8 pt | Row hover highlights, chart callout popovers |
| `tile` | 10 pt | Inspector stat tiles, nested attention boxes (`card 14 − padding 12/16`) |
| `panel` | 12 pt | Notice banners, Settings grouped sections, floating sidebar |
| `card` | 14 pt | `PulseCard` outer container |

### Outlines (`PulseOutline` → `OrivOutline`)

- `hairline`: `0.5 pt` (default card border)
- `enhanced`: `1.0 pt` (Increase Contrast card border and solid `pulseGlass` fallback)

### Layout (`PulseLayout`)

| Token | Value | Notes |
| --- | ---: | --- |
| `sidebarWidth` | 220 pt | Min `190 pt`, max `280 pt` (`NavigationSplitView`) |
| `inspectorWidth` | 340 pt | Min `280–300 pt`, max `460 pt` |
| `tileMinWidth` | 200 pt | Overview `VitalTiles` minimum |
| `tileHeight` | 132 pt | Reference tile height |
| `tileFooterHeight` | 28 pt | Uniform footer slot for sparklines and bars |
| `rowHeight` | 28 pt | Standard list/table row height |
| `appIconSize` | 20 pt | Standard list icon (`18 pt` in History/Menu Bar, `44 pt` in Inspectors, `96 pt` in Onboarding) |
| `inlineBarWidth` | 56 pt | Inline magnitude bar beside a number |
| `menuBarPanelWidth` | 364 pt | Menu bar popover width |
| `contentMaxWidth` | 1200 pt | Maximum readable measure in scrolling pages |
| `compactBreakpoint` | 780 pt | Detail width below which 2-column card rows stack vertically |
| `tileGridBreakpoint` | 860 pt | Detail width below which 4-up `VitalTiles` switches to 2×2 (avoiding 3+1 orphan at 900 × 600) |

### Motion (`PulseMotion` → `OrivMotion`)

- `quick`: `0.10 s` · `standard`: `0.20 s` · `navigate`: spring (response `0.38`, damping `0.9`) · `reduced`: `0.18 s` cross-fade · `navigation(reduceMotion:)` selects `reduced` when Reduce Motion is on.
- **Policy:** Live values are **never animated** (numbers, bars, sparklines and core meters update in one frame). Zero continuous animations (`TimelineView`, pulsing dots, shimmers). Motion is reserved strictly for user-initiated transitions (toasts, selection bar, sheets, inspector open/close).

---

## 4. Colour & Measured Contrast

All adaptive colours resolve through 4-way `Color.adaptive(light:dark:lightHighContrast:darkHighContrast:)` so macOS **Increase Contrast** genuinely shifts hues into AAA contrast territory.

Measured WCAG 2.1 contrast ratios against `PulseCard` (`#F5F5F7` Light, `#28282B` Dark) and `StatusBadge` tinted capsules (`12%` fill in Light, `14%` in Dark; `14%`/`16%` in Increase Contrast):

| Token | Light | Dark | Light HC | Dark HC | Light / Card | Light Badge | Light HC / Card | Dark / Card | Dark Badge | Dark HC / Card |
| --- | --- | --- | --- | --- | :---: | :---: | :---: | :---: | :---: | :---: |
| `PulseColor.brand` | `#2E6A6D` | `#7CC4C0` | `#1F4E51` | `#9ADCD8` | 5.67:1 | 4.80:1 | 8.51:1 | 7.36:1 | 5.51:1 | 9.52:1 |
| `MetricKind.cpu` | `#0A6CD6` | `#4BA3FF` | `#0050AD` | `#75BAFF` | 4.67:1 | 3.98:1 | 7.01:1 | 5.59:1 | 4.45:1 | 7.16:1 |
| `MetricKind.memory` (`memoryApp`) | `#7A3FC8` | `#B58CFF` | `#5B25A3` | `#CCA8FF` | 5.72:1 | 4.80:1 | 8.62:1 | 5.71:1 | 4.49:1 | 7.43:1 |
| `PulseColor.memoryWired` | `#3F3394` | `#8E80F5` | `#2A1F70` | `#ABA0FF` | 9.13:1 | — | 12.62:1 | 4.59:1 | — | 6.80:1 |
| `PulseColor.memoryCompressed` | `#9B6CD4` | `#DFCBFF` | `#7B4BB8` | `#EFE3FF` | 3.51:1† | — | 5.45:1 | 9.89:1 | — | 11.97:1 |
| `MetricKind.disk` (Storage) | `#9E4D00` | `#FFA54A` | `#7A3900` | `#FFBC75` | 5.49:1 | 4.64:1 | 7.99:1 | 7.51:1 | 5.63:1 | 8.89:1 |
| `MetricKind.network` | `#00727A` | `#4FD1D9` | `#00555C` | `#7AE2E8` | 5.23:1 | 4.42:1 | 7.86:1 | 8.02:1 | 5.95:1 | 9.71:1 |
| `MetricKind.energy` (Power) | `#B8327A` | `#FF7EB9` | `#8E1C5B` | `#FFA3CE` | 5.11:1 | 4.30:1 | 7.82:1 | 6.26:1 | 4.90:1 | 7.97:1 |
| `StatusLevel.normal` | `#157432` | `#4CD964` | `#0E5924` | `#72E885` | 5.39:1 | **4.58:1** | 7.80:1 | 7.99:1 | **5.96:1** | 9.52:1 |
| `StatusLevel.elevated` | `#8C5500` | `#FFC53D` | `#6E4200` | `#FFD466` | 5.65:1 | **4.78:1** | 7.90:1 | 9.31:1 | **6.69:1** | 10.40:1 |
| `StatusLevel.critical` | `#B72020` | `#FF7878` | `#911414` | `#FF9B9B` | 5.95:1 | **4.88:1** | 8.33:1 | 5.75:1 | **4.59:1** | 7.29:1 |

† `memoryCompressed` is a non-text bar segment and legend swatch (WCAG 2.1 non-text graphical minimum is `3.0:1`; `3.51:1` passes AA and `5.45:1` passes AA text under Increase Contrast). `memoryCached` uses `Color.secondary.opacity(0.3)`.

**Colour rules:**
- One fixed colour per metric across every surface (tiles, bars, charts, inspector dots, widgets).
- Brand teal (`#2E6A6D` / `#7CC4C0`, derived from the icon's `#285457` + warm porcelain `#FFF7ED`) is used sparingly for the app accent, primary CTAs, links, active sidebar selection and calm paused banners.
- Primary numeric values (`MetricValue`, inspector KPIs, table numbers) are always neutral `.primary` text — never coloured blue/purple/pink. Colour sits on the small metric symbol, dot, sparkline or bar.
- Status is **never communicated by colour alone**: always pair colour with an SF Symbol (`checkmark.circle.fill`, `exclamationmark.triangle.fill`, `exclamationmark.octagon.fill`) and a plain word.

---

## 5. Typography (`PulseType`)

All numeric readouts apply `.monospacedDigit()` so live ticks never cause horizontal jitter.

| Token | Spec | Source | Use |
| --- | --- | --- | --- |
| `heroTitle` | 22 pt semibold | `PulseDesign` | Onboarding welcome title |
| `windowTitle` | 17 pt semibold | `OrivType` | Overview status headline |
| `title` | 15 pt semibold | `OrivType` | Card headers (`SectionHeader`), inspector titles |
| `headline` | 13 pt semibold | `OrivType` | Subsections, toast messages, floating bar count |
| `body` | 13 pt regular | `OrivType` | Table names, form labels, prose |
| `bodyEmphasized` | 13 pt medium/semibold | `OrivType` | Highlighted row titles, attention titles |
| `detail` | 12 pt regular | `OrivType` | Subtitles, card descriptions, fact rows |
| `caption` | 11 pt regular | `OrivType` | Secondary metadata (PIDs, timestamps, sidebar footer) |
| `sectionLabel` | 11 pt semibold | `OrivType` | Tile labels, table column headers, stat tile labels |
| `badge` | 10 pt medium | `OrivType` | `StatusBadge`, process-count badges |
| `metricLarge` | 26 pt semibold, tabular | `PulseDesign` | Overview `MetricTile` hero numbers |
| `metricMedium` | 17 pt semibold, tabular | `PulseDesign` | Inspector stat tiles, `SummaryMetricTile`, Menu Bar CPU |
| `metricInline` | 12 pt regular, tabular | `PulseDesign` | List/table inline values |
| `mono` | 11 pt monospaced | `PulseDesign` | Licence text (`Acknowledgements`), copyable paths |

**Proposed (OrivKit + PulseDesign):** Bind `metricLarge`, `metricMedium`, `metricInline` and `heroTitle` with `relativeTo:` text styles (e.g. `.title`, `.headline`, `.footnote`) so macOS Larger Text scales hero metrics proportionally with system controls.

---

## 6. Components & States

### Surfaces & Chrome
- **`PulseCard`**: Solid `.background.secondary`, `PulseRadius.card` (`14 pt`) continuous corners, `.separator` stroke (`hairline`, `enhanced` under Increase Contrast).
- **`pulseGlass(in:interactive:)`**: Liquid Glass floating overlay (`.regular.interactive()` or `.regular`), falling back to solid `windowBackgroundColor` + `enhanced` stroke under Reduce Transparency or Increase Contrast.
- **`NoticeBanner`** *(new in `PulseDesign`; screen adoption Proposed)*: Inline tinted callout (`calm`, `elevated`, `critical`) with leading symbol, title + detail, and trailing action buttons. Used for Needs-attention items, Monitoring-paused (`calm` + `Resume`), and macOS-paused-Pulse (`elevated` + `View in History` + `Dismiss`).
  - **Proposed:** The Overview headline follows the banners: it counts them, takes the most serious one's colour, and never reads `Everything looks normal` while one is shown. The Insights badge shows the same count.
  - **Proposed:** Each banner names the cause and the most useful next step with its number (`Quitting Xcode would free the most: 4.86 GB`).

### Data Display
- **`MetricTile`**: Header (metric symbol + `sectionLabel` + optional non-normal `StatusBadge`), `MetricValue` (`26 pt`), 1-line `detail`, and uniform `28 pt` footer (`Sparkline`, `MemoryCompositionBar`, or `UsageBar`).
  - *States:* Healthy (no badge), Elevated/Critical (trailing `StatusBadge`), First reading (`"—"` value, quiet placeholder footer — **Proposed**), Monitoring paused (muted opacity `0.72` — **Proposed**).
- **`SummaryMetricTile`** *(new in `PulseDesign`; Power & History adoption Proposed)*: Compact framed KPI card (`sectionLabel`, `metricMedium` value, optional caption; optional interactive border tint for clickable jump-to-peak KPIs).
- **`StatusBadge`**: Tinted capsule (`12%` Light / `14%` Dark, `1 pt` border under Increase Contrast) with hierarchical SF Symbol + label. **Rule:** omit `.normal` badges on healthy tiles, cards and running lists; reserve `StatusBadge` for `.elevated` and `.critical` (or explicit single-row status checks).
- **`UsageBar`**: Zero-`GeometryReader` capsule bar using `.scaleEffect(x:y:anchor:)`, safe inside 600+ table rows.
- **`SegmentedBar` & `MemoryCompositionBar`**: Single-pass `ProportionalLayout` bar with 4 distinct tonal segments (`App`, `Wired`, `Compressed`, `Cached files`). **Proposed:** wrapping legend layout at widths `< 640 pt` so Swap and segments never clip at `900 × 600`.
- **`Sparkline`**: Dual `Shape` path (area gradient + 1.5 pt stroke) with `Sparkline.scale(for:floor:ceiling:)` so low loads stay legible. **Proposed:** when `< 2` samples exist, render a subtle baseline track instead of a flat high line.
- **`CoreClusterView`**: Proportional `Efficiency` (0.6 opacity) and `Performance` (1.0 opacity) vertical bar clusters with per-core tooltips and zero tick animation.
- **`GaugeRing`**: Retained in `PulseDesign` / Design Gallery for reference; not used in the app.

### Lists & Actions
- **`AppRankingList` / `AppRankingRow`** *(screen refinements Proposed)*: Shared ranked-app row across Overview, Power and Insights.
  - Numbers align **flush right** when idle (no invisible reserved Quit column).
  - On pointer hover or keyboard focus, the trailing secondary metric swaps cleanly for a compact `Quit…` button.
  - Clicking any row navigates to Activity with that app selected in the inspector.
- **`QuietValue`**: Right-aligned monospaced table cell rendering missing or negligible values (`0 W`, `0 KB/s`, `0%` in Processes) as a tertiary `"—"`.

---

## 7. Charts (`TimelineChart`)

- **Honest gaps:** `TimelineChart.analyse(_:domain:)` runs once on init (never per hover frame), splitting series whenever consecutive points are `> 3×` the median interval and shading unrecorded stretches with `RectangleMark(.quaternary.opacity(0.35))`.
- **Gap key:** Pass `showsGapLegend: true` *(added in `PulseDesign`; History/Power adoption Proposed)* so a subtle swatch (`Asleep or paused`) explains shaded bands without requiring a hover tooltip.
- **Explicit Y-axis ticks:** Pass `yAxisValues:` *(added in `PulseDesign`; History/Power adoption Proposed)*:
  - CPU: `[0, 50, 100]` (`0%`, `50%`, `100%`)
  - Memory: exact hardware RAM quarters (`[0, 4, 8, 12, 16]` on 16 GB, `[0, 8, 16, 24, 32]` on 32 GB) — never stopping at `15 GB`.
  - Power: clean whole-watt intervals (`0 W`, `10 W`, `20 W`).
- **X-axis edge safety:** Labels within `7%` of the trailing domain bound are suppressed so they never clip.
- **No layout bounce:** Clicking a chart point updates the docked `.inspector` (`MomentInspector`), never inserting an inline card mid-scroll.
- **Day-1 fallback:** When `< 90` minutes of history exist, default to `1h` so charts show a curve rather than a sliver.

---

## 8. Tables

- **Column budget:** Default visible columns must fit comfortably beside a `340 pt` inspector at `1280 × 820` **and** fit without an inspector at `900 × 600` (`710 pt` detail width):
  - **Activity ▸ Apps (5 default columns):** `Name`, `CPU` (bar + `%`), `Memory`, `Power`, `Processes`. Hidden by default via `TableColumnCustomization`: `Threads`, `Disk`, `Type`.
  - **Activity ▸ Processes (5 default columns — Proposed, down from 8):** `Name`, `Details`, `CPU`, `Memory`, `App`. Hidden by default via `TableColumnCustomization`: `Threads`, `PID`, `User`, `Power`, `Disk`.
  - **History ▸ Top apps (Proposed responsive columns):** Full 8 columns above `760 pt`; compact 5 columns (`App`, `CPU time`, `Peak CPU`, `Peak memory`, `Energy`) below `760 pt` or when Moment Inspector is open.
- **Icons:** Every app and process row uses `AppIconView` (native `.app` icon cached at 2× per appearance, or a matching squircle fallback badge with `terminal.fill` / `gearshape.2.fill`) so text baselines align uniformly.
- **Zero-noise formatting:** Use `QuietValue` for negligible Power, Disk and idle Process values.
- **PIDs:** Never use locale thousand separators (`String(pid)`, never `"\(pid)"` interpolation with number formatting).

---

## 9. Inspectors

All three inspectors (`AppDetailView`, `ProcessDetailView`, `MomentInspector`) use native `.inspector` and share one visual grammar **(unification Proposed for Process & Moment)**:

1. **Header:** `44 pt` icon (where applicable), title (`PulseType.title`), secondary metadata (bundle ID / parent app / recorded hour), and inline action row (`Quit…`, Finder, Mute / `Show App` / `Clear`).
2. **Stat tile grid:** Neutral `.primary` `metricMedium` numerals inside `PulseRadius.tile` (`10 pt`) boxes with `6 pt` coloured metric dots (`2×2` for Apps and Processes; `3-up` CPU / Memory / Power for Moment).
3. **Single-row chart header (Proposed for `AppDetailView`):** Metric segmented control (`CPU | Mem | Power`) + compact range menu (`24h ▾`) on one row, avoiding stacked segmented pickers. Empty history renders inside a fixed-height (`110 pt`) subtle framed box so sections below never shift.
4. **Default visibility (Proposed):**
   - `Activity ▸ Apps`: Open by default above `1020 pt` window width; auto-collapsed at `900 × 600`.
   - `Activity ▸ Processes`: Closed until a process is selected or `⌘I` is pressed.
   - `History`: Closed until a chart point is clicked or `Peak CPU →` / `⌘I` is pressed.

---

## 10. Empty, First-Reading, Paused & Error States

- **`PulseEmptyState`** *(action slot added in `PulseDesign`; screen adoption Proposed)*: Wraps `ContentUnavailableView` with sentence-case title, SF Symbol, plain 1–2 line explanation, and optional primary/secondary action buttons (e.g. Storage's `Scan Caches & Developer Files` + `Find Large Files…`; Activity's `Clear Search` + `Show Everything`).
- **First reading (`snapshot.date == .distantPast` — Proposed):** Show `"Measuring your Mac…"` in `StatusStrip` and quiet `"—"` placeholders in `VitalTiles`, `This Mac` and `MenuBarPanel` — never fake `0%` or `0 KB of 0 KB`.
- **Monitoring paused (`isMonitoringPaused` — Proposed):** Never use an amber warning triangle for a deliberate user pause. Show a calm brand-tinted `NoticeBanner` (`pause.circle.fill` + `"Paused until … · Showing last readings"` + `Resume`), dim live tiles slightly (`0.72` opacity), and show `"Monitoring paused · Resume"` in the sidebar footer.
- **macOS paused Pulse (`systemPause != nil` — Proposed):** Surface the dismissible `elevated` `NoticeBanner` on **both Overview and Insights**, include it in the sidebar badge until dismissed, and pair `Dismiss` with `View in History`.
- **Errors:** Inline critical caption (`StatusLevel.critical.color`) for form errors (login item, store failure) and `ToastView` (`isError: true`) for failed actions (quit refused, file moved before trashing).

---

## 11. Wording Rules

1. **Plain words, sentence case** everywhere — including section headers, empty states (`"No history yet"`, `"See what's using space"`, `"Pick a moment"`), and button labels (system dialogs keep macOS title-case button conventions where standard: `Quit`, `Force Quit`, `Move to Trash`).
2. **Standardized vocabulary (Proposed alignments):**
   - **Storage** for startup disk free space (Overview tile, Sidebar, Widgets); **Disk** strictly for Disk I/O rates in Activity tables.
   - **Plugged in** everywhere for AC power (not `"On power"`).
   - **Temperature** (`Normal`, `Warm`, `Hot`, `Critical`) in user-facing labels (not `"Thermal"`).
   - **Power** for instantaneous watts (`W` / `mW`); **Energy** for cumulative watt-hours (`Wh` / `kWh`).
3. **Explain every metric.** Attach `MetricKind.explanation` via `.help()` and `.accessibilityHint()`.
4. **No scareware or promises we can't keep.** Never say "clean RAM", "boost speed", or "optimize memory". Explain what macOS actually does and offer real actions (`Quit…`, `Move to Trash…`, `Open Login Items…`).

---

## 12. Menu Bar

- **Status item (`MenuBarLabel`):** Six modes (`CPU and memory`, `Stacked`, `CPU only`, `Memory only`, `CPU graph`, `Icon only`) plus `Paused` (`Pulse glyph + pause.fill`). Uses `MenuBarReading` display-precision equality so it redraws only when visible integers change.
  - **Proposed:** Widen `StackedReading` from `43 pt` → `46 pt` so 3-digit CPU (`100%`) never touches the `"CPU"` label.
- **Dropdown (`MenuBarPanel`, `364 pt`):**
  - Header: brand glyph + `Oriv Pulse` + quiet `All good` (or severity-accurate `StatusBadge` — **Proposed fix:** use `.critical` red when memory pressure is critical, not `.elevated` amber).
  - Vitals: CPU (`metricMedium` + sparkline + User/System), Memory (`used of total` + pressure + `MemoryCompositionBar`), and a 2-sided telemetry strip (`↓ / ↑` left, `Battery % · Power` right; append `Hot`/`Critical` only when thermal ≥ `serious` so it never truncates — **Proposed**).
  - Top 5 apps (`CPU | Memory | Power`): list freezes order while hovered; numbers align flush right when idle (**Proposed**); clicking opens the app in Activity; quitting takes two clicks inline (`Quit` → red confirm `Quit` + `×`, auto-cancelling after 4 s).
  - Footer: `.borderedProminent` tinted with `PulseColor.brand` (`Open Oriv Pulse`), `.bordered` Settings icon, and `···` overflow menu (Pause Monitoring, Settings…, Quit Oriv Pulse).
  - Toasts inside the dropdown anchor above the footer divider so they never cover footer buttons (**Proposed**).

---

## 13. Widgets & Control Center

- **Mac Status (`MacStatusWidget`, Small `164 × 164` & Medium `344 × 164`):**
  - Self-contained whole-Mac reading (`MacReading`), no network, honestly shows measurement time (`2:42 PM`).
  - **Proposed:** Header displays brand glyph + `Mac` + compact status (`All good` in quiet secondary, or `StatusBadge` when CPU ≥ 70%, memory pressure ≥ warning, or disk free < 12%) + timestamp, eliminating the empty upper half.
  - **Proposed:** Small widget labels storage `Free  142 GB` (never truncating); Medium widget shows a balanced 2×2 meter grid (`CPU`, `Memory`, `Storage`, `Battery` — swapping `Battery` for a matching `Pressure` meter on desktop Macs). with 17 pt values. The status names the most serious problem.
- **Control Center (`OpenPulseControl`):** Standard macOS Control Center button opening Oriv Pulse via `OpenPulseIntent`.

---

## 14. Responsive Minimum Size (`900 × 600`) — Proposed

At the `900 × 600` window minimum (`190 pt` sidebar → `710 pt` detail width):
- **Sidebar footer** stays single-line (`10.5 pt` or tighter horizontal padding at `< 200 pt` sidebar width).
- **Overview:** `VitalTiles` switches to a clean `2×2` grid below `860 pt` detail width; `Top apps` stacks above `This Mac` below `780 pt`.
- **Activity ▸ Apps & Processes:** Inspector auto-collapses below `1020 pt` window width so all 5 default columns fit unclipped.
- **Power:** `Using the most power now` / `Energy used by apps` stack above `Keeping your Mac awake` / `Battery health` below `780 pt`; `PowerSummary` wraps `2×2`.
- **History:** Moment Inspector stays closed unless triggered; `SummaryStrip` uses a compact 5-item strip; `UsageTable` hides secondary columns (`Avg CPU`, `Avg memory`, `Active`) below `760 pt`.
- **Insights:** `MemoryCompositionBar` legend wraps cleanly across two lines if needed.

---

## 15. Accessibility Checklist (Run Before Each Release)

- [ ] **Appearance:** Light mode, Dark mode, and light/dark/busy desktop wallpapers behind Liquid Glass controls and menu bar popover.
- [ ] **Contrast:** Increase Contrast enabled in both Light and Dark — verify 4-way tokens shift to AAA, card borders thicken to `PulseOutline.enhanced`, and `StatusBadge` outlines appear.
- [ ] **Transparency & Motion:** Reduce Transparency (verify solid `pulseGlass` fallbacks on `SelectionActionBar` and `ToastView`) and Reduce Motion (verify cross-fades replace sliding transitions, and zero tick animations run).
- [ ] **VoiceOver:** Navigate Overview tiles, status banners, Activity tables, inspectors, History charts (`Jump to peak`), Storage checkboxes, Menu Bar dropdown and Widgets; verify every number announces its label, value and `MetricKind.explanation` hint.
- [ ] **Full Keyboard Access:** `⌘1`–`⌘6` switch sections, `⇧⌘P` switches Apps/Processes, `⌘I` toggles Inspector, `⌘F` focuses search, `⌘⌫` triggers Quit / Move to Trash confirmation; Tab focus reaches Quit actions without hovering.
- [ ] **Larger Text & Minimum Size:** Verify `900 × 600` window minimum and macOS Larger Text with zero clipped labels, overlapping controls or truncated numbers.
