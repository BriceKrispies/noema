# UI scaling

Owner: UI. This file defines the UI scale range, what scales and what does not, and the unit used by every size in the
viewport. Scale is a presentation setting (`Preferences`, UI-layer). It never changes a canonical render, an export or a
document value.

## 1. Units

- **Logical point (pt):** the unit of every size in `viewport/` and `interactions/`. One logical point is `s` device
  pixels, where `s` is the platform scale factor (the monitor scale).
- **Scale symbols (DEF-UI-R11-588).** `s` is the platform scale factor (device pixels per logical point), `u` is the UI scale of §2, and egui's
  `pixels_per_point` is `p = s * u`. A size of chrome (text, gizmo, ruler, panel padding) of `n` points is `n * u * s` device pixels. Every rule about
  canonical pixels (the pixel-perfect rule of `viewport/state.md` §3.4, `ScaleNotIntegral`, the grid rule `z * s >= 4` of
  `viewport/overlays-inspection.md` §2) uses `s` only and never `u` or `p`, because canvas pixels and zoom are not scaled by `u` (§3). The host
  converts egui pointer points to logical points by multiplying by `u`.
- **Canonical pixel:** the raster unit of the document (contracts.md §7.1). Display zoom `z` is logical points per canonical
  pixel (`viewport/state.md` §3.1). Zoom is not scaled by `u`.

- **UI scale factor (DEF-UI-R7-597).** The preference is the shell's `UiScale(percent)` of `application-shell/types.md` §2 (multiples of 5 from 75 to 200). The
  factor `u` of the bullets above is the pure function:

```rust
/// u = percent / 100, in [0.75, 2.00]. The one UI scale factor; viewport sizes in logical points are multiplied by it where `ui-scaling.md` §3 says so.
pub fn scale_factor(scale: UiScale) -> f64;    // scale.0 as f64 / 100.0
```

  A size `n` logical points at scale 1.0 is drawn as `round_half_even(n * u * s)` device pixels (§5 rule 1), `s` the platform scale factor.

## 2. UI scale range (DEF-UI-R1-545)

- The UI scale `u` is a preference in `[0.75, 2.00]`, default `1.00`. The 75 percent value is in scope; the scale range is
  stated here and in AC-UI-607 (`accessibility/requirements.md`).
- Values outside the range are clamped to it when set through the preferences command.

## 3. What scales

| Element | Scaled by `u` |
|---|---|
| Menu and toolbar text | yes |
| Menu and toolbar icons | no: the UI scale changes the slots only; an icon mask is drawn at the integer device multiple `k = round_half_even(clamp(pixels_per_point, 1.0, 4.0))` (ADR-0958, ADR-0959 item 1, `design-system/icons.md`) |
| Gizmo visual size and handles (non-touch) | yes |
| Ruler strips and their labels | yes |
| Panel text and padding | yes |
| Canvas pixels and zoom | no |
| Grid cell size in canonical pixels | no (the grid is in canonical pixels) |

## 4. What does not scale

- **Touch hit areas** are 32 points in each dimension at every `u`, and are not multiplied by `u` (ADR-0982,
  `design-system/tokens.md` §5.2, `design-system/egui-mapping.md` §5, DEF-UI-R1-544). A touch hit area at `u = 0.75`
  is still 32 points; the visual target may be smaller than the hit area.
- The focus ring is one 1 pt outline in the `focus_ring` token, whose inner edge is 1 pt outside the focused element
  (ADR-0959 item 4). Its width is 1 pt at every `u`, rounded to whole device pixels as §5 rule 1 states.

## 5. Rules

1. Scaled sizes are rounded to the nearest device pixel, with ties to the even value.
2. Changing `u` is a `ui` change: it does not affect document history, selection, or canonical output.
3. A layout that does not fit at `u = 2.00` in the viewport header wraps the header controls; it does not clip them.

## 6. Test references

- TEST-UI-641 checks the 0.75 to 2.00 range (AC-UI-607) with the scaled text and handle sizes.
- TEST-UI-642 checks that the touch hit areas are 32 points at every `u` (AC-UI-607.2 excludes the touch row, DEF-UI-R1-544).
