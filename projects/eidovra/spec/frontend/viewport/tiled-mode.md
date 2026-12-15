# Tiled Mode in the viewport

Owner: UI. The viewport side of Tiled Mode (REQ-ASE-053, ADR-1152, ADR-1201). The setting and its command are ASE's
(`cmd:tool.set_tiled_mode`, `editor/pixel-editor/parity-gaps/view.md`); the state of the viewport is `state.md` §1.6 and the
display rule is `overlays-inspection.md` §9.

## 1. State

Tiled Mode is viewport display: the viewport shows repeated copies of the bound canvas. Its setting is the per-sprite
session value `TiledMode` of ASE (`Off`, `Both`, `XAxis`, `YAxis`; `cmd:tool.set_tiled_mode`, read with
`qry:tool.tiled_mode`, `editor/pixel-editor/parity-gaps/view.md` §3.1). The viewport does not store a second copy of the
setting and `ViewportState` has no tiled field (`state.md` §1.6, DEF-UI-R11-581). `TiledDisplay` is computed by `eidovra-view` each frame from `qry:tool.tiled_mode` for the bound
sprite, the camera and the view size (the visible rectangle).

```rust
/// Display value of Tiled Mode for one viewport, computed by eidovra-view. Never stored (in a document or in ViewportState), never an input of a render.
pub struct TiledDisplay {
    pub mode: TiledMode,     // ASE; Off when the viewport has no binding
    pub copies: u32,         // visible copies besides the central canvas, 0 when mode is Off; at most TILED_COPIES_MAX
}
pub const TILED_RANGE: i32 = 8;          // copy offsets (i, j) run over -8..=8 on each enabled axis (ADR-1152)
pub const TILED_COPIES_MAX: u32 = 288;   // 17 * 17 - 1, the most copies in mode Both
```

- `copies` is the number of offsets `(i, j) != (0, 0)` of the display rule (`overlays-inspection.md` §9) whose copy
  rectangle intersects the visible rectangle. It is `0` for `Off`, and is shown in the status line as
  `Tiled <mode>: <copies> copies` whenever `mode` is not `Off` (`TiledMode` names `Both`, `XAxis`, `YAxis`).
- Repeated copies are drawn only. They never change a pixel of the canvas, a command payload, an undo entry, a document
  hash, or `viewport_request_hash` (§1.4.1): the request has no tiled input, so the setting needs no render job. The copies
  reuse the stored `RenderOutput` of the central canvas. What a command draws under the mode is the commands' own rule
  (`editor/pixel-editor/parity-gaps/tiled-drawing.md`, ADR-1201); the viewport only displays.
- The default is `Off` for every newly opened sprite (ADR-1152).

## 2. Requirement

### REQ-UI-520 — The viewport draws Tiled Mode copies and nothing else changes
- **Statement:** When Tiled Mode of the bound sprite is `Both`, `XAxis` or `YAxis`, the viewport draws the repeated copies of the canvas by the rule of `overlays-inspection.md` §9, shows the count of visible copies in `TiledDisplay.copies` and in the status line, and the copies are drawn only: no pixel of the canonical output, no command payload and no document hash depends on the mode (REQ-ASE-053, ADR-0489).
- **Priority:** must

#### AC-UI-520.1 — Copy set and count
- **Criterion:** For each of the four modes, 50 canvas sizes (1 to 256 per side) and 50 viewport rectangles, the set of drawn copy offsets equals the offsets `(i * w, j * h)` of `overlays-inspection.md` §9 whose rectangle intersects the visible rectangle, `TiledDisplay.copies` equals the size of that set minus the central canvas, `copies` is 0 for `Off` and at most 288, and for a mode other than `Off` the status line reads `Tiled <mode>: <copies> copies`. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [for_each(tiled_mode, [Off(), Both(), XAxis(), YAxis()]), generated(50, canvas_size(W, H), side_range(1, 256)), generated(50, viewport_rectangle(R))].
do := [tiled_display(Mode, W, H, R), status_line(Mode)].
golden := overlays_9_copy_set(Mode, W, H, R).
tolerance := exact.
expect := [drawn_copy_offsets == copy_offsets_intersecting(R), tiled_display_copies == array.len(drawn_copy_offsets) - 1, (Mode == Off() -> tiled_display_copies == 0 ; true), tiled_display_copies =< 288, (Mode \== Off() -> status_line == tiled_status(Mode, tiled_display_copies) ; true)].
```

#### AC-UI-520.2 — Drawn only
- **Criterion:** For 200 generated sprites and every mode, `viewport_request_hash`, the canonical output bytes, the document content hash and the history length are identical to those with mode `Off`, no `Effect::Job` is requested by changing the mode, and a pixel of every copy equals the canvas pixel at its position modulo `(w, h)`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Sp, viewport.tiled_sprite, all(M, tiled_mode, holds(viewport_request_hash(Sp, M) == viewport_request_hash(Sp, Off()) and canonical_output(Sp, M) == canonical_output(Sp, Off()) and document_hash(Sp, M) == document_hash(Sp, Off()) and history_length(Sp, M) == history_length(Sp, Off()) and effect_job_requested(Sp, M) == false) & all(Pos, viewport.copy_position, holds(array.any(copies(Sp, M), Same(Pos))) => holds(copy_pixel(Sp, M, Pos) == canvas_pixel(Sp, pixel_modulo(Pos, canvas_width(Sp), canvas_height(Sp))))))).
evidence := sampled(gen.TiledSprite, 200).
```

#### AC-UI-520.3 — TiledDisplay is computed, never stored (DEF-UI-R11-581)
- **Criterion:** `ViewportState` has no field of type `TiledDisplay`; for 200 generated (mode, canvas size, camera, view size) tuples, the `eidovra-view` function returns the `TiledDisplay` of `viewport/overlays-inspection.md` §9; after `cmd:tool.set_tiled_mode` and after a view-size change the next call reflects the change with no `viewport.*` command in between. Zero differences.
- **Verification:** property (TEST-UI-562)
- **Class:** exact

```formal
statement := all(C, viewport.tiled_display_case,
        holds(viewport.tiled_display_of_view(C) == overlays.tiled_display(mode(C), canvas_size(C), camera(C), view_size(C))
              and viewport.tiled_display_after_mode_change(C) == overlays.tiled_display(new_mode(C), canvas_size(C), camera(C), view_size(C))
              and viewport.tiled_display_after_view_resize(C) == overlays.tiled_display(mode(C), canvas_size(C), camera(C), new_view_size(C))
              and viewport.viewport_commands_between_change_and_read(C) == 0))
    & holds((\+ viewport.is_field_of(viewport_state, "tiled_display"))).
evidence := [sampled(gen.TiledDisplayCase, 200), static("the type definition of ViewportState in viewport/state.md section 1.1: no field of type TiledDisplay")].
```

### TEST-UI-562 — Tiled Mode display
- **Verifies:** AC-UI-520.1, AC-UI-520.2, AC-UI-520.3
- **Method:** golden-image over the four modes and generated sizes for the copy set and count; property over 200 sprites for the request hash, output bytes, document hash and history length; a change of mode or of view size changes the computed value without a viewport command
