# Oriv Pulse design system

Pulse follows Apple's Human Interface Guidelines for macOS 26 (Liquid Glass) and shares Oriv Browser's token scale so the two apps feel like one family. All tokens and shared components live in `Packages/PulseKit/Sources/PulseDesign`. In Debug builds, Help ▸ Design Gallery shows every component.

## Liquid Glass rules

1. **Glass is for navigation and floating controls only.** That means the sidebar, toolbar, sheets and menus (all system-provided), the menu bar dropdown, the floating selection action bar in Processes, and the action toast. Content (charts, tables, cards, numbers) sits on solid surfaces (`PulseCard`).
2. **Use system components first.** `NavigationSplitView`, `.toolbar`, `Table`, `.inspector`, `.searchable`, `Form`, `MenuBarExtra` and `Settings` get Liquid Glass and accessibility behaviour from the system. Custom glass is limited to `pulseGlass(in:)`.
3. **Never stack glass on glass.**
4. **Tint only to carry meaning.** Prominent glass is reserved for the single primary action ("Open Oriv Pulse", "Get Started"). Destructive actions use the system destructive role.
5. **Accessibility fallbacks.** Under Reduce Transparency or Increase Contrast, `pulseGlass` switches to a solid window background with a stronger border. Reduce Motion replaces moving transitions with cross-fades (`PulseMotion.navigation(reduceMotion:)`). Increase Contrast thickens card outlines.

## Tokens

| Family | Values |
| --- | --- |
| `PulseSpacing` | `xxs` 2, `xs` 4, `small` 8, `medium` 12, `large` 16, `larger` 20, `xl` 24, `xxl` 32 |
| `PulseRadius` | `badge` 6, `control` 8, `tile` 10, `panel` 12, `card` 14 (continuous corners) |
| `PulseType` | `windowTitle` 17 semibold · `title` 15 semibold · `headline` 13 semibold · `body` 13 · `detail` 12 · `caption` 11 · `sectionLabel` 11 semibold · `badge` 10 medium · `metricLarge` 26 semibold (monospaced digits) · `metricMedium` 17 · `metricInline` 12 |
| `PulseMotion` | OrivKit's `OrivMotion`, shared with Oriv Browser: `quick` 0.10 s, `standard` 0.20 s, `navigate` (spring, response 0.38, damping 0.9), `reduced` 0.18 s cross-fade, and `navigation(reduceMotion:)` |
| `PulseLayout` | sidebar 220, inspector 340, tile minimum 200, menu bar panel 340, content maximum 1200 |

## Colour

- **Brand.** Oriv Pulse teal: `#2E6A6D` light, `#7CC4C0` dark. It's the app accent, derived from the icon's `#285457`. Brand colour is used sparingly.
- **Metrics.** Each metric has one colour everywhere: charts, bars, tiles, gauges and widgets.

  | Metric | Light | Dark |
  | --- | --- | --- |
  | CPU | `#0A6CD6` | `#4BA3FF` |
  | Memory | `#7A3FC8` | `#B58CFF` |
  | Disk | `#B85C00` | `#FFA54A` |
  | Network | `#00808A` | `#4FD1D9` |
  | Energy | `#B8327A` | `#FF7EB9` |

- **Status.** Normal is green, Elevated amber and Critical red, matching Activity Monitor's memory-pressure convention. Status always appears with an SF Symbol and a word, never colour alone (`StatusBadge`).

## Components

`PulseCard` · `MetricTile` (value, detail and a footer slot: sparkline, `MemoryCompositionBar` or `UsageBar`) · `MetricValue` · `StatusBadge` · `UsageBar` · `SegmentedBar` · `MemoryCompositionBar` · `CoreClusterView` · `Sparkline` (with `Sparkline.scale` so low values stay readable) · `TimelineChart` (unrecorded time shaded, hover selection, peak annotation) · `SectionHeader` · `PulseEmptyState` · `pulseGlass(in:)`. `GaugeRing` remains in the gallery but isn't used in the app.

App-level patterns:

- **Status only when it matters.** Tiles show a status badge only when a metric is elevated or critical. Overview leads with one status line; attention items appear inline, with their actions, only when there are any.
- **One ranked-app row** (`AppRankingList`) on Overview and Insights: the ranking metric with an inline bar, the other metric secondary, hover Quit, click to open the app in Activity.
- **Zero is quiet.** Missing or negligible table values show as a tertiary "—".
- **Inspectors don't move content.** App details and History's "Moment" live in `.inspector`, so selecting something never reflows the page.
- **No glass buttons on glass surfaces.** Inside the menu bar panel (already glass), use `.bordered` and `.borderedProminent` tinted with the brand teal.

## Motion and performance policy

Pulse is a performance monitor, so its own cost is part of the design.

1. **Live values are never animated.** Samples arrive every few seconds; animating them renders a burst of frames on every tick. Numbers, bars, rings and sparklines change in a single frame.
2. **Motion is for user actions only**: toasts, the selection bar, sheets and inspector changes, always through `PulseMotion.navigation(reduceMotion:)`.
3. **No continuous animation**: no `TimelineView`, pulsing indicators or looping effects on idle screens.
4. **Cheap primitives in repeated places.** No `GeometryReader` or Swift Charts inside table rows or small tiles; use shapes (`UsageBar`, `Sparkline`). Swift Charts is for the History and inspector charts.
5. **Measure before and after** any change to a screen that updates live (see `docs/release.md`).

## Interaction and writing principles

1. **Calm by default.** No alarm language, and nothing to "clean".
2. **Every number explains itself.** Use hover help and a VoiceOver hint (`MetricKind.explanation`).
3. **Actions live where the problem is.** Quit sits next to the app that's spiking, in the row, the inspector, the attention card, the notification and the menu bar.
4. **Progressive disclosure.** Overview → Apps → app inspector → its processes and history.
5. **Honesty.** Show sample age and gaps, list Pulse's own cost, mark processes macOS hides with a lock, and never claim a fix that isn't measurable.
6. **Plain words, sentence case.** Use "Quit", "Force Quit", "Needs attention", "Memory pressure".

## Accessibility checklist (run before each release)

- Light and dark appearance, and bright, dark and busy wallpapers
- Reduce Transparency, Increase Contrast and Reduce Motion
- VoiceOver through Overview tiles, tables, charts and the menu bar dropdown
- Full Keyboard Access: ⌘1–⌘6 switch sections, ⇧⌘P switches apps and processes, ⌘I shows the inspector; tables, search and confirmation dialogs work from the keyboard
- Larger text in tables and forms
