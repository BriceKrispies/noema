# Keyboard operation and focus

Owner: UI. This file states how every viewport manipulation is done from the keyboard, how focus moves, and what
the visible focus indicator looks like. The state model is `interactions/state-machines.md` §7; the key bindings are
`interactions/input-mapping.md` §3.5 and §5.

## 1. Rules

1. Every action a pointer can perform on the canvas can be performed with the keyboard, using the canvas cursor
   (REQ-UI-600, REQ-UI-559).
2. The keyboard cursor is a virtual pointer. It produces the same hit tests and the same commands as the pointer
   (DEF-UI-R1-502).
3. Keyboard manipulation is armed and committed with Enter. Escape cancels. No keyboard manipulation commits
   without an explicit second Enter.
4. A key does not change a command's semantics: the keyboard and the pointer produce the same command with the same
   payload for the same final value.

## 2. Focus order

- Tab moves focus among the top-level regions in this order: menu bar, toolbar, the viewport canvas, the viewport
  header controls, the Layers panel, the Timeline, the Inspector, the status line.
- Inside the Layers and Timeline lists, arrow keys move the item focus; Shift+Up and Shift+Down extend the selection
  as one `Range` Replace (`interactions/selection-commands.md` §2, DEF-UI-R1-553).
- Tab enters the canvas in every view, `Perspective` included (DEF-UI-R11-586). Enter does not arm an orbit: with the canvas cursor off,
  the arrow keys orbit and Ctrl+Arrow Up/Down dolly in a `Perspective` view (`interactions/input-mapping.md` §3.5), and Enter has no effect there
  (`KeyArm` has no orbit variant, so no orbit arm exists to start).

## 3. Canvas cursor (virtual pointer)

### 3.1 Position, keys and the raster pixel

- The canvas cursor is `CanvasCursor { panel: PanelId, x: f64, y: f64 }` in logical points inside the canvas
  (`application-shell/types.md` §1). It is keyed by the viewport's `PanelId`, so two viewports each have their own cursor
  (DEF-UI-R1-514). It exists only while it is on; `F8` turns it on and off (§4.4).
- **Arrow keys.** While the cursor is on, an arrow key moves it by one canonical pixel, that is by `z` logical points, and `Shift+Arrow` by 8
  canonical pixels. When the cursor is off the arrows pan or orbit the view. `interactions/input-mapping.md` §3.5 is the one statement of this
  binding; this file does not restate it (DEF-UI-R7-580).
- **Raster pixel (DEF-UI-R7-600).** The cursor always stands on one canonical pixel and its stored point is the centre of that pixel. With
  `z` the display zoom, `C = (W / 2, H / 2)` the view centre in logical points and `R_c` the raster point at the view centre
  (`viewport/state.md` §3.3):

```rust
/// Canonical raster index under the cursor. Same formula as the pointer probe of viewport/state.md §7.1.
pub fn cursor_raster(c: &CanvasCursor, v: &ViewportState) -> (i32, i32);   // (floor(R_c.x + (c.x - C.x) / z), floor(R_c.y + (c.y - C.y) / z))
/// Stored point of a raster pixel: the centre of the pixel, in logical points.
pub fn cursor_point(raster: (i32, i32), v: &ViewportState) -> (f64, f64);  // (C.x + (r.x + 0.5 - R_c.x) * z, C.y + (r.y + 0.5 - R_c.y) * z)
```

  The cursor is clamped so that `0 <= r.x < width` and `0 <= r.y < height`, with `width` and `height` the canvas size in canonical pixels;
  these raster indices are the unit of REQ-UI-608, of `ViewportWarning::CursorAt { x, y }` (`viewport/state.md` §8) and of the probe source
  of `viewport/state.md` §7.1. A move adds 1 or 8 to a raster index and clamps; it never produces a fractional pixel. A transition that changes
  `camera.target`, `camera.display_zoom` or the view size rewrites the stored point as `cursor_point(r)` of the pixel `r` the cursor stood on
  before, so zoom and pan keep the cursor on its pixel.
- When `F8` turns the cursor on it stands on the pixel `(floor(width / 2), floor(height / 2))`.

### 3.2 Visibility

- The cursor is drawn as a black and white crosshair of 9 logical points with a 1-point white centre gap, so it
  is visible on any canvas colour (`accessibility/colour-blind.md` §4).
- It is hidden when the canvas does not have focus.

### 3.3 Query

- The cursor position is read by the query `qry:ui.canvas_cursor` (`application-shell/commands-queries.md`, CI-UI-09). It
  takes no parameter and returns the cursor of the focused viewport, `None` when the cursor is off (the shell's
  `UiState.canvas_cursor` is keyed by `PanelId`, so each viewport keeps its own cursor). Agents use it to test
  keyboard manipulation without pointer input (TEST-UI-631). It is also what `qry:viewport.hit_test` receives at the
  cursor position, with `radius_pt = 0`.

## 4. Manipulation with the keyboard

### 4.1 Enter model (ADR-0978, ADR-0989)

1. First Enter arms the target under the cursor. Without a manipulation target, it arms the tool.
2. Arrow keys move the preview. Auto-repeat applies (`state-machines.md` §7.4).
3. Second Enter commits. Escape cancels.
4. A second Enter with no arrow key in between, within `ENTER_TAP_WINDOW_MS = 600` ms of the first (measured by `Tick` time,
   `state-machines.md` §4.2 row 21), is a tool click (the keyboard form of a click, DEF-UI-R1-502). A second Enter after that window
   issues nothing and the arm is gone (row 52): a new first Enter is needed (DEF-UI-R7-590).
5. `Ctrl+.` cycles to the next hit candidate under the cursor, and `Ctrl+,` to the previous one. The cycle is shown in the
   status line as `Target: <name> (n of m)`.

### 4.2 Modifiers

- Shift with an arrow moves in larger steps (8 pixels), as in §3.1. Shift with Enter arms an impulse for a body
  (`viewport/manipulation.md` §3.2).
- Ctrl with an arrow in a Perspective view dollies, whether or not the cursor is on (`interactions/input-mapping.md` §3.5).

### 4.3 Menu and shortcuts

- View menu items (`menu.view.*`) and their shortcuts are listed in `interactions/input-mapping.md` §5 (G-09 to G-15).
- Shortcut `Ctrl+D` deselects (`interactions/selection-commands.md` §2).

### 4.4 F8 turns the canvas cursor on and off (ADR-0978)

- `F8` is a shell focus rule, a `Global` binding that the shell owns (`interactions/_interfaces.md`, contract issue 1). With a viewport focused
  (`FocusRegion::Panel` or `FocusRegion::Document` of that viewport), `F8` toggles the cursor of that viewport: from off to on it inserts
  `UiState.canvas_cursor[panel]` at the centre pixel of §3.1, and from on to off it removes the entry. With no viewport focused `F8` does nothing.
- Escape never turns the cursor off. Focus leaving the canvas hides the cursor (§3.2) and keeps its entry; `qry:ui.canvas_cursor` returns the cursor of
  the focused viewport only.
- While the cursor is off, the arrows pan or orbit the view (`interactions/input-mapping.md` §3.5, G-32 and G-25).

## 5. Focus indicator

- There is exactly one focus indicator (ADR-0959 item 4): a 1 pt outline in the `focus_ring` token of
  `design-system/color.md` §5, which equals the accent. Its inner edge is 1 pt outside the visual rectangle of the focused
  element, so its outer edge is 2 pt outside. The ring has no black or white pair, and it is the only focus indicator
  of the shell and of the viewport.
- The ring is shown exactly when keyboard modality is set, and a pointer press clears it. Keyboard modality is the field
  `UiState.keyboard_modality: bool` (default `false`, session-only, never persisted), not boundary state: the focus-ring decision is a pure function
  of `AppState` (rulings-r1 R1.2), and the focus-ring tests of AC-UI-601.2 and AC-UI-609.1 set it as data (rulings-r1 R11.1 keeps only raw
  platform handles in the boundary). The rule that sets it on a focus change that came from the keyboard, and clears it on a pointer press, is
  `application-shell/focus-and-keyboard.md` §7; the field is requested from the shell in DEF-UI-R7-940.
- The focus ring contrast against the surrounding surface is at least 3:1 (WCAG 2.2 SC 1.4.11), computed with the luminance rule of
  `accessibility/colour-blind.md` §8 for the DS surfaces (AC-UI-609.1, checked on the `focus_ring` token by TEST-UI-628 and
  TEST-UI-637; the canvas overlays are bounded by AC-UI-609.2).

## 6. Keyboard reach guarantee

- Every registered command is reachable without a pointer through the command palette, `cmd:ui.palette_open` (chord of `editor/pixel-editor/shortcuts/index.md`
  §5.3), which the shell opens in every workspace and from every focus region except an open text field. A command the palette lists is run by typing its name and pressing Enter
  (AC-UI-600.1).
- Every drawing or manipulation that a pointer performs on the canvas is performed with the canvas cursor of §3 and the Enter model of §4.1
  (AC-UI-600.2, REQ-UI-559).
- No function is `Degraded` for the keyboard on any host: the browser chord alternatives of ADR-0903 are in `platforms/browser-host.md` §9.1, and the
  screen-reader degradation of `screen-readers.md` §4.2 does not disable a control.
- The guarantee is the pair of acceptance criteria AC-UI-600.1 and AC-UI-600.2; the interfaces file lists it as the guarantee that tests and MCP documentation cite.

## 7. Test references

- TEST-UI-631 checks that the keyboard form of every ManipulationKind (`state-machines.md` §7.3) produces the same command payload
  as the pointer form for the same final value.
- TEST-UI-636 checks Tab order (§2) with focus on each region (AC-UI-601.3).
- TEST-UI-637 checks the focus ring contrast of §5 on every DS surface (AC-UI-609.1).
- TEST-UI-627 checks the cursor clamp and the raster conversion of §3.1 (AC-UI-608.1, AC-UI-608.2).
