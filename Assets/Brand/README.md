# Oriv Pulse identity

A single strand rises from a rounded trough to a rounded crest, weaving over
its horizontal return at the center. The two halves are balanced by a
half-turn. The wide waveform suggests live activity and gives Pulse a distinct
Dock silhouette alongside Oriv Browser's square woven aperture. The continuous
ribbon and cut crossing carry over the Browser mark's kolam-inspired rhythm.

## Palette

| Role | sRGB |
| --- | --- |
| Default automatic-gradient seed | `#285457` |
| Dark automatic-gradient seed | `#2D5C60` |
| Foreground porcelain | `#FFF7ED` |
| Tinted foreground override | 95% gray, with an automatic background |
| Menu bar template | `#000000` |

Muted teal complements the Browser's plum, and the two apps share warm
porcelain. The Dark seed is slightly brighter because the macOS 26 material
uses its teal on the mark over a near-black field.

## Artwork

- `OrivPulse-Mark.svg` is an editable, closed Bézier outline on an unmasked
  1024 × 1024 canvas. Its two lobes share a nominal 76-unit stroke weight.
  The diagonal passes continuously across the center, and the horizontal ends
  stop short of it to show the underpass. The closed outline keeps the openings
  intact when Icon Composer recolors the artwork.
- `../../Apps/OrivPulse/Resources/AppIcon.icon` mirrors the Browser bundle
  structure. It contains an automatic background gradient with Dark and
  Tinted specializations and one vector layer in a shared square group.
  The group uses neutral shadow at 0.10 opacity and translucency at 0.06.
  Keep masking and material effects in the system render.
- `OrivPulse-MenuBar-Template.svg` is an 18 × 16 pt template glyph with a
  slightly thicker stroke and a wider underpass. Use it at intrinsic size
  and set `NSImage.isTemplate = true` so macOS can apply the status item color.
- `previews/` contains native macOS 26 renders at 1024, 128, 64, 32 and 16 px
  in Default (Light) and Dark. The comparison uses the existing Oriv Browser
  exports alongside Pulse, including a sample warm tint.

The opening in each loop and the rising diagonal are clear at 64 and 32 px.
At 16 px the rising silhouette still reads, while the weave gap softens and
the Dark rendition has less contrast. The menu bar glyph was also checked at
16 and 18 px wide at 1× and 18 pt at 2×.

## Icon Composer

1. Launch **Xcode → Open Developer Tool → Icon Composer** and open
   `Apps/OrivPulse/Resources/AppIcon.icon`. Select **macOS** below the canvas.
2. Preview **Default**, **Dark**, and **Mono → Options → Tinted** in both
   Light and Dark. Check the smallest available preview and try a light and a
   dark wallpaper. Use the Effects controls to compare macOS design
   generations where available.
3. To refine the geometry, edit `OrivPulse-Mark.svg`. Select **Woven pulse**
   and use **Style → Composition → Image → Replace** to update the layer.
   Adjust colors in the Style inspector and save back to `AppIcon.icon`.
4. Confirm the installed app's icon in the Dock and Finder and the template
   in the live status item at normal scale.

[Apple App Icons HIG](https://developer.apple.com/design/human-interface-guidelines/app-icons) ·
[Creating your app icon using Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer)
