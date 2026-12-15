# Reduced motion

Owner: UI. Some viewport and shell effects animate: marching ants, the progress spinner, the indeterminate progress bar,
the viewport zoom easing and the viewport fit easing. The chrome has no other transitions (ADR-0959 item 3). Reduced
motion turns every non-essential animation off. Essential motion (none in this version) would be kept; no essential
motion exists.

## 1. Setting

### type:ReducedMotion

- **Owner:** UI

```rust
pub enum ReducedMotion { On, Off }

/// Effective value. `prefs` is Preferences.reduced_motion (UI shell; contract issue CI-UI-11).
pub fn effective_reduced_motion(prefs: Option<bool>, platform: Option<bool>) -> ReducedMotion {
    match prefs {
        Some(true) => ReducedMotion::On,
        Some(false) => ReducedMotion::Off,
        None => match platform { Some(true) => ReducedMotion::On, _ => ReducedMotion::Off },
    }
}
```

- `platform` is the operating system or browser setting where the host exposes it:
  - Browser: `matchMedia("(prefers-reduced-motion: reduce)")`, read at start and on its `change` event.
  - Native: the platform's animation setting where winit or the OS binding exposes it; where it is not
    exposed, `platform` is `None` and the preference decides.
- The preference overrides the platform value in both directions (`Some(false)` keeps animation on even
  when the platform asks for reduction; the user's explicit choice wins).

## 2. Animations and their reduced behaviour

| Animation | Off | On |
|---|---|---|
| Marching ants phase advance | one dash-period step per 100 ms (`overlays-inspection.md` §8.2) | static at phase 0; no timer (`overlays-inspection.md` §8.4) |
| Zoom easing between steps | 120 ms ease-out (`Motion::view_zoom_ease_ms = 120`) | `Motion::view_zoom_ease_ms = 0`: instant change |
| Pan easing for `viewport.fit` | 200 ms ease-out (`Motion::view_fit_ease_ms = 200`) | `Motion::view_fit_ease_ms = 0`: instant change |
| Progress indicator spinner | one revolution per second | static full bar with the percentage text (ADR-0959 item 3) |
| Indeterminate progress bar | 4-frame cycle | static full bar (ADR-0959 item 3) |
| Timeline playhead | continuous motion between frames (playback is not a reduced-motion item; the playhead stops only when paused) | unchanged; playback itself is not decorative |

- The chrome has no transitions (tooltips, panel show and hide, gizmo hover emphasis, `Style::animation_time = 0.0`;
  ADR-0959 item 3), so it has no row here and no duration. The only eased motion is the viewport's: zoom and fit.
- Playback of animations (clips, timelines, simulation) is content, not decoration. It is not disabled
  by reduced motion. The user pauses it by the normal commands.
- A running animation that is switched off ends at its final state at once.

## 3. Rules

1. No timer is requested by an effect that reduced motion disables (`overlays-inspection.md` §8.4).
2. Reduced motion never removes information: a static spinner keeps its percentage text, and the
   outline keeps its pattern.
3. The effective value is recomputed when the platform signal changes (`change` event or host callback).

## 4. Testing

AC-UI-606.1 and AC-UI-606.2 in `requirements.md` check that no timer is requested under reduced motion and
that durations are as listed when it is off. The durations of §2 are the `Motion` fields of the design system
(`design-system/tokens.md` §9); this file does not define any other duration.
