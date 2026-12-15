# Screen readers and accessible names

Owner: UI. This file states what the viewport exposes to assistive technology. The exposure mechanism is AccessKit through
the platform layer; the platform capability row is CAP-PLAT-SCREEN-READER (cross-area need, `accessibility/_interfaces.md`).

## 1. Situation (stated, not verified)

The browser host is `Degraded` by rulings-r1 R7.11 and ADR-0979 until PLAT pins a version with a verified AccessKit
web adapter. The platform's screen-reader support on the two hosts is stated here as the assumption that the viewport relies on. It has not been verified by a test in this area, and no version or check is
recorded for the no-DOM-bridge claim of ADR-0979 against the pinned egui 0.38 and eframe 0.38 (ADR-0900). Verification
belongs to PLAT's capability row `CAP-PLAT-SCREEN-READER` (CI-UI-04 in `viewport/_interfaces.md`), and is raised as a
deficiency for PLAT in the resolutions file. Until it passes, the statements of §2 to §4 are requirements to be verified,
not evidence that they hold.

## 2. Exposed roles

| Element | Role | Accessible name | Value |
|---|---|---|---|
| Canvas | image | `Canvas: <sprite name>, <w> by <h> pixels` | none |
| Canvas cursor | (state) | `Cursor at x, y` | the canonical pixel value under the cursor (via `qry:viewport.pixel_at`) |
| Viewport header controls | button, toggle | element name of the control | pressed state for toggles |
| Gizmo handle | slider or button | `Move X`, `Rotate Y`, `Scale Z`, one per handle | the current value of the target |
| Joint handle | slider | `Bone <name> rotation` | angle in degrees |
| IK target | slider | `IK target <chain>` | position in metres |
| Status line | status | the status text | the current `ViewportWarning` text |

- Names are generated from the `SelectionTarget` label and the handle kind; they are not translated per locale in this
  revision.

### type:CanvasDescription

- **Owner:** UI

```rust
/// The accessible description of the canvas of one viewport (DEF-UI-R7-598). A pure function of the viewport state and the sprite;
/// the shell hands it to the AccessKit node builder. Regenerated at most once per SR_DESCRIPTION_THROTTLE_MS of Tick time (index.md §15).
pub struct CanvasDescription {
    pub sprite_name: SmolStr,            // the sprite name cut to its first 48 characters
    pub width: u32,                      // canvas width in canonical pixels
    pub height: u32,                     // canvas height in canonical pixels
    pub cursor: Option<(i32, i32)>,      // cursor_raster of keyboard-focus.md §3.1 while the canvas cursor is on, else None
}

/// The role is `image`. The name is the text `Canvas: <sprite_name>, <width> by <height> pixels`, at most 80 characters (AC-UI-604.1; with the
/// 48-character cut and dimensions of at most five digits the longest name is 79). The value is none. While `cursor` is `Some((x, y))` the node
/// `Canvas cursor` of the table above has the name `Cursor at <x>, <y>`.
pub fn canvas_description(state: &ViewportState, sprite: &Sprite, cursor: Option<&CanvasCursor>) -> CanvasDescription;
```

The first row of the table above is the node built from this value, and `viewport/_interfaces.md` and `_interfaces.md` of this directory list it as provided by
this section (§2.1).

## 3. Announcements

- A committed manipulation announces its new value once, on release, with the command's result text (for example
  `Bone upper arm rotation 30.0 degrees`). Previews do not announce.
- Warnings of `viewport/state.md` §8 are announced when they first appear; a warning that stays is not repeated.
- The pixel probe readout is exposed as a table with the rows of `viewport/overlays-inspection.md` §5. It is announced when
  the probe source changes, not on every pixel move.

## 4. Colour channels and the degraded state

### 4.1 Colour is not the only channel

- Every overlay and state that is shown by colour carries a text label or a shape cue (`accessibility/colour-blind.md` §7).
  Screen readers read the labels; the cues are the same ones sighted users read.

### 4.2 Degraded state message

- When `CAP-PLAT-SCREEN-READER` is `Degraded` (Linux, and the browser host; `platforms/capability-matrix.md`), the
  Diagnostics panel shows the message of that row, verbatim: `Screen reader support is limited on this platform. Keyboard operation is unaffected.`
- The message is shown as an informational status item and is announced once when the capability report is first
  shown (§3 deduplication rule). It states no other limitation, and it does not disable any control.
- TEST-UI-618 compares the shown text with this string and the row text of `platforms/capability-matrix.md`; TEST-UI-669 does the same for the Linux capability report (AC-UI-603.3).

## 5. Test references

- TEST-UI-643 checks the roles and names of §2 in the AccessKit tree for the viewport on each host, once the verification
  of §1 is done.
- TEST-UI-644 checks that a committed manipulation produces exactly one announcement (§3).
