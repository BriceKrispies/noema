# Clipboard: copy, cut, copy merged, paste, paste as new layer or sprite, system clipboard

Owner: PXL (Part B). Namespace `clipboard` (contracts §9.1). Requirements REQ-PXL-220 to REQ-PXL-225 and tests
TEST-PXL-210 to TEST-PXL-213 are defined here. The mask that scopes copy and cut is in `state.md`; the composite used
by copy merged is RAS's `compositing.md`; the system clipboard is reached only through `Effect::Clipboard` (PLAT). The
limits of this file are bounded inline work (ADR-0471, ADR-1063) and the command envelope limit (ARCH R2.11), and ADR-0487
records the choice of limits (the internal size, the system write limit and the import bound).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-220 | Copy and cut take exactly the masked content |
| Requirement | REQ-PXL-221 | Copy merged composites the visible layers |
| Requirement | REQ-PXL-222 | Paste composites into one layer atomically |
| Requirement | REQ-PXL-223 | Paste as new layer or sprite, layer from selection |
| Requirement | REQ-PXL-224 | System clipboard through effects |
| Requirement | REQ-PXL-225 | The clipboard is session state, never undone |
| Command | cmd:clipboard.copy | Copy the masked content of one cel |
| Command | cmd:clipboard.cut | Copy then clear the masked content |
| Command | cmd:clipboard.copy_merged | Copy the composite of visible layers |
| Command | cmd:clipboard.paste | Paste into a layer |
| Command | cmd:clipboard.paste_as_new_layer | Paste into a new layer |
| Command | cmd:clipboard.paste_as_new_sprite | Paste into a new sprite |
| Command | cmd:clipboard.layer_from_selection | Copy or cut the selection into a new layer |
| Command | cmd:clipboard.import_system | Set the clipboard from a system clipboard image |
| Query | qry:clipboard.get | Read the clipboard summary |
| Type | type:ClipboardContent | The clipboard value |
| Type | type:ClipboardState | Session holder of the clipboard |
| Type | type:ClipboardInfo | Result of `qry:clipboard.get` and of the copy-family commands |
| Type | type:ClipboardReceipt | The receipt variant of every clipboard command |
| Type | type:PxlCopyCase | A state, a sprite and the cel that a copy, cut or paste reads. |
| Type | type:PxlLockedHiddenCase | A state, a sprite, a frame, and one locked and one hidden layer. |
| Type | type:PxlBoundCopyCase | A state, a sprite, a frame and a derived layer of a bound sprite. |
| Type | type:PxlMergedCase | A state, a sprite and the frame that copy merged flattens. |
| Type | type:PxlPasteCase | A state, an actor, a sprite, a target cel and a paste position. |
| Type | type:PxlTwoPasteCase | Two paste cases that share one clipboard. |
| Type | type:PxlNewLayerCase | A state, a sprite, a frame and the position of a paste as a new layer. |
| Type | type:PxlImportCase | The state, size and bytes of a system image that is imported. |
| Type | type:PxlClipboardSequence | A state and the commands applied to it in order. |

## 2. Data structures

### type:ClipboardContent

- **Owner:** PXL

```rust
pub struct ClipboardContent {
    pub mode: ColorMode,                 // RAS; the mode of `pixels` and of the source sprite at copy time
    pub width: u32,                      // 1..=8192 (§5.1, the internal limit)
    pub height: u32,                     // 1..=8192; width × height ≤ 16,777,216
    pub pixels: PixelBuffer,             // RAS; origin (0, 0); outside the mask the value is the transparent value of the mode
    pub origin: Option<(i32, i32)>,      // top-left of the copied rectangle in the source canvas; None for system imports
    pub source_palette: Option<Palette>,// RAS; present for Indexed sources and for copies of sprites with a palette
}
```

The content never refers to the source sprite by id: a clipboard survives the deletion of its source (ADR-0477 item 2, which ADR-1205 keeps).
`pixels` is the masked content: a pixel outside the selection mask is transparent in the clipboard even when the
source pixel is opaque. Without a mask the whole copied rectangle is kept.

### type:ClipboardState

- **Owner:** PXL

The session holder. It is a field of `SessionState` (ARCH); it is not part of any document and is never undone
(REQ-PXL-225).

```rust
pub struct ClipboardState {
    pub content: Option<ClipboardContent>,
}
```

### type:ClipboardInfo

- **Owner:** PXL

```rust
pub struct ClipboardInfo {
    pub present: bool,
    pub width: u32,
    pub height: u32,
    pub mode: Option<ColorMode>,
    pub origin: Option<(i32, i32)>,
    pub system_write_requested: bool,     // true when the last copy-family command emitted WriteImage (§5.1); false
                                          // when the copy is kept internally only, which the boundary reports to the user
}
```

### type:ClipboardReceipt

- **Owner:** PXL

The receipt variant of each clipboard command (ARCH `CommandReceipt::Clipboard`, `rulings-r1` R2.12). Each command's Result
names the variant it returns.

```rust
pub enum ClipboardReceipt {
    Info(ClipboardInfo),       // copy, cut, copy_merged, import_system
    Draw(DrawReceipt),         // paste, paste_as_new_layer, layer_from_selection (DrawReceipt of part A)
    Created(Id<Document>),     // paste_as_new_sprite (§4.3)
    Session(PasteSessionInfo), // paste_begin, paste_move (`classic-gaps/paste-reference.md` §2)
    Layer(LayerReceipt),       // paste_as_reference_layer (`classic-gaps/paste-reference.md` §4)
}
```

## 3. Copy, cut and copy merged

### 3.1 Copied rectangle

Let `R` be the copied rectangle: the bounding box of `current ∩ canvas` if a mask is present; otherwise the bounds of the
cel's stored pixels (the cel's non-empty region). If no cel exists or `R` is empty, the command is
`err:clipboard.nothing_to_copy`.

For each pixel of `R`, the clipboard value is the cel's value at that pixel if the pixel is inside the mask (or there is
no mask), and the transparent value of the mode otherwise. The clipboard `mode` is the cel's mode.

### 3.2 Cut

`cmd:clipboard.cut` performs §3.1, then sets every pixel of the cel that is inside the mask (every pixel of the cel if
there is no mask) to the transparent value of the mode. If every stored pixel of the cel is then transparent, the cel is
removed from the frame (the removal rule of part C, `_interfaces.md` §2); otherwise its origin and stored bounds are
unchanged. Clipboard and document change in one command, in one history entry; undo restores the document cel and leaves
the clipboard as the cut left it (REQ-PXL-225).

### 3.3 Copy merged

`cmd:clipboard.copy_merged` computes the composite of the visible layers at `frame` (RAS `flatten` of `compositing.md`),
over the rectangle `R` of §3.1. Without a mask, `R` is the union of the visible cels' stored bounds, clipped to the canvas.
With a mask, `R` is the bounding box of `current ∩ canvas`, and each pixel of `R` is the composite inside the mask and the
transparent value of the mode outside it, as in §3.1. The result keeps the sprite's colour mode in every case. For an
Indexed sprite the pixels are palette indices, transparent pixels carry the transparent index, and `source_palette` is the
sprite palette. `origin` is `R`'s top-left. Copy merged does not change the document.

### 3.4 Locked, hidden and derived layers

The clipboard commands apply the layer rules of the image commands. Reading commands (`copy`, `copy_merged`) accept locked
and derived layers (a derived cel is readable). Writing commands (`cut`, `paste`, and `layer_from_selection` with `cut`)
refuse a locked layer with `err:clipboard.layer_locked`, a layer that is not paintable with
`err:clipboard.layer_not_paintable`, and a derived layer of a bound sprite with `err:clipboard.derived_layer`
(`selection/index.md` §13, ADR-0486); a refusal changes nothing. `paste_as_new_layer` never writes a derived layer, because
it creates a new plain image layer. Hidden layers are readable and writable: their cels are copied and written, and
`copy_merged` excludes them from the composite, because visibility affects composites only (`state.md` §2).

## 4. Paste

### 4.1 Paste into a layer

`cmd:clipboard.paste { document, sprite, target: CelTarget, position: Option<(i32, i32)> }`:

1. Validate the target: the sprite must match, the layer must exist (err:clipboard.target_not_found), not be locked
   (err:clipboard.layer_locked), be paintable (err:clipboard.layer_not_paintable) and not be a derived layer of a bound
   sprite (err:clipboard.derived_layer). The clipboard must have content (err:clipboard.empty).
2. Position: `position` if given; else the clipboard `origin` when it is `Some` (set by copy, cut, copy merged and
   layer-from-selection; `None` after `import_system`, §5.2); else `(0, 0)`. The default uses only the clipboard value,
   never the target sprite, so one clipboard pasted into two sprites lands at the same default position in each
   (AC-PXL-222.3). The paste rectangle is `(px, py, width, height)`. If it has no pixel inside the canvas,
   err:clipboard.offset_out_of_range. Otherwise pixels outside the canvas are dropped (no canvas growth).
2a. Cel creation: part B's paste creates the cel when the target frame has none. The created cel has origin equal to the
   top-left of the clipped paste rectangle and stored size equal to that rectangle, filled with the transparent value before
   step 4. If step 5 leaves every pixel of the created cel transparent, no cel is created. Part C owns the cel storage
   and the cel-growth rule (`_interfaces.md` §2); this rule is the size and origin part B gives its own created cels.
3. Convert: if the clipboard mode differs from the target sprite's mode, the pixels are converted to the sprite's mode by
   RAS `convert_buffer` with default options (no dithering; nearest colour in the sprite palette; ADR-0478). Failure is
   err:clipboard.conversion_failed.
4. Composite: the clipboard pixels are composited onto the target cel with source-over (RAS `composite_buffer`, Normal
   blend, opacity 255). A transparent clipboard pixel leaves the cel unchanged; an opaque pixel replaces it; partial
   alpha blends by RAS's exact formula. For Indexed cels the transparent index is skipped and every other index is
   replaced (no blending of indices, `compositing.md` §8.6).
5. Clip: only pixels inside the sprite's mask (when present) are written (INV-PXL-202).
6. Result: one history entry for the cel change, including the creation of step 2a; the receipt reports `changed_pixels`.

`cmd:clipboard.paste` is the atomic one-shot form: it performs steps 1 to 6 in one transition and makes one history entry. A paste that
the user places before it is written is a floating paste session (`classic-gaps/paste-reference.md` §2, ADR-1205): `cmd:clipboard.paste_begin`
runs steps 1 to 3, `cmd:clipboard.paste_move` sets the position, and `cmd:clipboard.paste_commit` runs steps 2a to 6 at that position as
one history entry, equal to `cmd:clipboard.paste` with that position (AC-PXL-900.2). Moving pasted pixels after a commit is a
`cmd:transform.move` (`transform/transform.md`).

### 4.2 Paste as new layer

`cmd:clipboard.paste_as_new_layer { document, sprite, frame: Id<Frame>, position: Option<(i32, i32)> }` creates a new image
layer at the top of the layer stack (part C's layer constructor, with the default name "Pasted" and default blend and
opacity), creates the cel of `frame` on it, and performs §4.1 steps 2 to 6 on that cel as if the layer had been created
by `layer.create`. It is one history entry. The new layer's `LayerKind` is `Image` (part C) and the layer is plain: it is
never a derived layer, so a bound sprite does not refuse it.

### 4.3 Paste as new sprite

`cmd:clipboard.paste_as_new_sprite` is one transition that creates the document. It builds a `SpriteCreate` value from the
clipboard: width and height of the clipboard, `mode`, `source_palette` (or the default palette of part C for RGBA and
Grayscale), one frame, one layer, and a cel whose origin is `(0, 0)` and whose pixels are the clipboard `pixels`. It passes
that value to the pure document constructor of part D, appends the new document to the session's document set, and records
one history entry on the new document (its creation). The command's Result is the id of the new document
(`Id<Document>`, `ClipboardReceipt::Created`). Creation and paste are one transaction: the caller cannot submit the value
separately. Multiple documents and their undo are part D's. The result is `err:clipboard.empty` when there is no content.

### 4.4 Layer from selection

`cmd:clipboard.layer_from_selection { document, sprite, target: CelTarget, cut: bool }` is §3.1 (or §3.2 when `cut`) followed
by §4.2 with `position = copied origin` (the copied `origin` is `Some` by construction, so the §4.1 default is not used). It
is one history entry. Its defaults are the pixel editor's documented gesture (Ctrl+J copies the selection to a new layer, Ctrl+Shift+J
cuts it; pixel-editor.org/docs/layers/).

## 5. System clipboard

### 5.1 Writing

Copy, cut and copy merged return `Effect::Clipboard(ClipboardRequest::WriteImage(ClipboardImage { width, height, rgba }))`
(PLAT owns `ClipboardRequest` and `ClipboardImage`, `platforms/types.md`). `rgba` is the clipboard content as straight-alpha
RGBA8 bytes, row-major, top row first: RGBA cels are copied directly; Grayscale values become `(v, v, v, a)`; Indexed values
are converted through the sprite palette with the transparent index giving alpha 0. The request is emitted only when
`width ≤ 4096` and `height ≤ 4096`, the limit of `ClipboardImage::validate` (`err:platform.clipboard_image_too_large`,
`platforms/errors.md`; ADR-0487). A larger copy succeeds in the core: the copy is held on the internal clipboard (ClipboardContent
allows sides up to 8192 and an area of 16,777,216, §2 and §6), no request is emitted, and
`ClipboardInfo.system_write_requested` is `false`. The boundary then tells the user, through a notification of the UI owner,
that the copy is kept in Eidovra's clipboard only and that the system clipboard did not receive it; paste uses the internal
copy. The core never sees the platform error: it is not a command error and is not returned by any `clipboard.*` command.
A failed system write that the platform does report is an `EffectResult` failure, and it does not change the result of the
command (contracts §5).

### 5.2 Reading

The boundary reads the system clipboard image (PLAT) and sends `cmd:clipboard.import_system { width, height, rgba }`. The
core checks `rgba.len() == 4 · width · height` (else err:clipboard.invalid_rgba) and sets the clipboard to an RGBA content with
`origin = None` and no palette. A later paste uses §4.1 and the same rules. The payload is one command envelope, so
`4 · width · height` is at most 3,145,728 bytes (786,432 pixels), which leaves room for the envelope framing inside the 4 MiB
command limit (ARCH `rulings-r1` R2.11, ADR-0487); a larger system image is refused with `err:clipboard.too_large`, and the
boundary reports that refusal to the user.

## 6. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.clipboard_side_max` | `8192` | pixels | `AC-PXL-225.2` |
| `limit.clipboard_area_max` | `16777216` | pixels | `AC-PXL-225.2` |
| `limit.clipboard_system_side_max` | `4096` | pixels | `AC-PXL-224.2` |
| `limit.clipboard_import_bytes_max` | `3145728` | bytes | `AC-PXL-224.3` |

### cmd:clipboard.copy — Copy the masked content

- **Satisfies:** REQ-PXL-220, REQ-PXL-224, REQ-PXL-225
- **Gating:** REQ-PXL-220, REQ-PXL-224, REQ-PXL-225
- **Effects:** eff:Clipboard
- **Limits:** limit.clipboard_side_max, limit.clipboard_area_max, limit.clipboard_system_side_max
- **Payload:** `CopyCel { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget }`.
- **Result:** `ClipboardInfo` (`ClipboardReceipt::Info`).
- **Errors:** err:clipboard.target_not_found, err:clipboard.nothing_to_copy, err:clipboard.too_large
- **Undo:** Not undoable (session state, REQ-PXL-225). No history entry. The Result reports `system_write_requested` (§5.1).
- **Surfaces:** Menu Edit > Copy (Ctrl+C); MCP tool `clipboard_copy`; CLI `eidovra clipboard copy`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ target.exists(State, Document, Sprite, Target)` | `err:clipboard.target_not_found` | `REQ-PXL-220` |
| 2 | `copy.region_empty(State, Document, Sprite, Target)` | `err:clipboard.nothing_to_copy` | `REQ-PXL-220` |
| 3 | `copy.width(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.height(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.width(State, Document, Sprite, Target) * copy.height(State, Document, Sprite, Target) > limit.clipboard_area_max` | `err:clipboard.too_large` | `AC-PXL-225.2` |
| 4 | `copy.width(State, Document, Sprite, Target) > limit.clipboard_system_side_max or copy.height(State, Document, Sprite, Target) > limit.clipboard_system_side_max` | `ok(clipboard.copied_state(State, Document, Sprite, Target, false), Info(clipboard.info_of(clipboard.copied_state(State, Document, Sprite, Target, false))), [])` | `AC-PXL-224.2` |
| 5 | `true` | `ok(clipboard.copied_state(State, Document, Sprite, Target, true), Info(clipboard.info_of(clipboard.copied_state(State, Document, Sprite, Target, true))), [Clipboard(write_image(clipboard.image_of(State, Document, Sprite, Target)))])` | `AC-PXL-224.1`, `AC-PXL-224.2` |

The rows follow the `Errors` line, whose order is the order of the prose (§3.1, then §5.1). Row 4 and row 5 state §5.1: the system write is requested, and the `WriteImage` effect emitted, only when both sides are at most `limit.clipboard_system_side_max`; a larger copy succeeds in the core with no effect. The platform code `err:platform.clipboard_image_too_large` (`platforms/errors.md`, PLAT) is never returned by this command: a copy wider or taller than the system limit succeeds, the system write is not requested, and the Result reports `system_write_requested = false` (§5.1, ADR-0487). The `Errors` field lists only the codes this command returns.

### cmd:clipboard.cut — Cut the masked content

- **Satisfies:** REQ-PXL-220, REQ-PXL-224, REQ-PXL-225
- **Gating:** REQ-PXL-213, REQ-PXL-220, REQ-PXL-224, REQ-PXL-225
- **Effects:** eff:Clipboard
- **Limits:** limit.clipboard_side_max, limit.clipboard_area_max, limit.clipboard_system_side_max
- **Payload:** `CopyCel { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget }`.
- **Result:** `ClipboardInfo` (`ClipboardReceipt::Info`).
- **Errors:** err:clipboard.target_not_found, err:clipboard.layer_locked, err:clipboard.layer_not_paintable,
  err:clipboard.derived_layer, err:clipboard.nothing_to_copy, err:clipboard.too_large
- **Undo:** Undoable for the cel (one entry). Undo restores the cel; the clipboard keeps the cut content. The Result reports
  `system_write_requested` (§5.1).
- **Surfaces:** Menu Edit > Cut (Ctrl+X); MCP tool `clipboard_cut`; CLI `eidovra clipboard cut`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ target.exists(State, Document, Sprite, Target)` | `err:clipboard.target_not_found` | `REQ-PXL-220` |
| 2 | `target.layer_locked(State, Document, Target)` | `err:clipboard.layer_locked` | `AC-PXL-220.3` |
| 3 | `target.layer_not_paintable(State, Document, Target)` | `err:clipboard.layer_not_paintable` | `REQ-PXL-220` |
| 4 | `target.layer_derived_bound(State, Document, Target)` | `err:clipboard.derived_layer` | `AC-PXL-220.4`, `REQ-PXL-213` |
| 5 | `copy.region_empty(State, Document, Sprite, Target)` | `err:clipboard.nothing_to_copy` | `REQ-PXL-220` |
| 6 | `copy.width(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.height(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.width(State, Document, Sprite, Target) * copy.height(State, Document, Sprite, Target) > limit.clipboard_area_max` | `err:clipboard.too_large` | `AC-PXL-225.2` |
| 7 | `copy.width(State, Document, Sprite, Target) > limit.clipboard_system_side_max or copy.height(State, Document, Sprite, Target) > limit.clipboard_system_side_max` | `ok(clipboard.cut_state(State, Document, Sprite, Target, false), Info(clipboard.info_of(clipboard.cut_state(State, Document, Sprite, Target, false))), [])` | `AC-PXL-224.2`, `REQ-PXL-220` |
| 8 | `true` | `ok(clipboard.cut_state(State, Document, Sprite, Target, true), Info(clipboard.info_of(clipboard.cut_state(State, Document, Sprite, Target, true))), [Clipboard(write_image(clipboard.image_of(State, Document, Sprite, Target)))])` | `AC-PXL-224.1`, `REQ-PXL-220` |

The rows follow the `Errors` line, which is the order of the checks of §3.4 and §3.1. The `Store` effect is the single history entry of §3.2; the `Clipboard` effect follows §5.1 and is omitted for a copy above the system limit.

### cmd:clipboard.copy_merged — Copy the composite of visible layers

- **Satisfies:** REQ-PXL-221, REQ-PXL-224, REQ-PXL-225
- **Gating:** REQ-PXL-221, REQ-PXL-224, REQ-PXL-225
- **Effects:** eff:Clipboard
- **Limits:** limit.clipboard_side_max, limit.clipboard_area_max, limit.clipboard_system_side_max
- **Payload:** `CopyMerged { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame> }`.
- **Result:** `ClipboardInfo` (`ClipboardReceipt::Info`).
- **Errors:** err:clipboard.target_not_found, err:clipboard.nothing_to_copy, err:clipboard.too_large
- **Undo:** Not undoable (session state).
- **Surfaces:** Menu Edit > Copy Merged (Ctrl+Shift+C); MCP tool `clipboard_copy_merged`; CLI `eidovra clipboard copy-merged`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:clipboard.target_not_found` | `REQ-PXL-221` |
| 2 | `merged.region_empty(State, Document, Sprite, Frame)` | `err:clipboard.nothing_to_copy` | `REQ-PXL-221` |
| 3 | `merged.width(State, Document, Sprite, Frame) > limit.clipboard_side_max or merged.height(State, Document, Sprite, Frame) > limit.clipboard_side_max or merged.width(State, Document, Sprite, Frame) * merged.height(State, Document, Sprite, Frame) > limit.clipboard_area_max` | `err:clipboard.too_large` | `AC-PXL-225.2` |
| 4 | `merged.width(State, Document, Sprite, Frame) > limit.clipboard_system_side_max or merged.height(State, Document, Sprite, Frame) > limit.clipboard_system_side_max` | `ok(clipboard.merged_state(State, Document, Sprite, Frame, false), Info(clipboard.info_of(clipboard.merged_state(State, Document, Sprite, Frame, false))), [])` | `AC-PXL-224.2` |
| 5 | `true` | `ok(clipboard.merged_state(State, Document, Sprite, Frame, true), Info(clipboard.info_of(clipboard.merged_state(State, Document, Sprite, Frame, true))), [Clipboard(write_image(clipboard.image_of(State, Document, Sprite, Frame)))])` | `AC-PXL-224.1`, `AC-PXL-221.1` |

Copy merged does not change the document (§3.3), so it emits no `Store` effect. The rows follow the `Errors` line; the system-write rows are §5.1 as for `cmd:clipboard.copy`.

### cmd:clipboard.paste — Paste into a layer

- **Satisfies:** REQ-PXL-222, REQ-PXL-225
- **Gating:** REQ-PXL-213, REQ-PXL-220, REQ-PXL-222, REQ-PXL-225
- **Effects:** none
- **Limits:** none
- **Payload:** `PasteInto { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, position: Option<(i32, i32)> }`.
  Omitting `position` places the clipboard at its copied origin (§4.1 step 2); this is the form of paste in place.
- **Result:** `DrawReceipt` (`ClipboardReceipt::Draw`; type of part A, `stroke-model.md` §2: `changed_pixels`, `tiles_touched`,
  `bounds`).
- **Errors:** err:clipboard.empty, err:clipboard.target_not_found, err:clipboard.layer_locked, err:clipboard.layer_not_paintable, err:clipboard.derived_layer, err:clipboard.offset_out_of_range, err:clipboard.conversion_failed
- **Undo:** Undoable, one history entry; undo restores the cel's pre-paste tiles.
- **Surfaces:** Menu Edit > Paste (Ctrl+V); MCP tool `clipboard_paste`; CLI `eidovra clipboard paste`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the pasted pixels are written at their folded cells, and err:clipboard.offset_out_of_range is returned only for a rectangle wholly outside the canvas on an axis that is not wrapped (§2 and §4.5 of that file, REQ-PXL-876, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ target.exists(State, Document, Sprite, Target)` | `err:clipboard.target_not_found` | `REQ-PXL-222` |
| 2 | `target.layer_locked(State, Document, Target)` | `err:clipboard.layer_locked` | `AC-PXL-220.3` |
| 3 | `target.layer_not_paintable(State, Document, Target)` | `err:clipboard.layer_not_paintable` | `REQ-PXL-222` |
| 4 | `target.layer_derived_bound(State, Document, Target)` | `err:clipboard.derived_layer` | `AC-PXL-220.4`, `REQ-PXL-213` |
| 5 | `clipboard.is_empty(State)` | `err:clipboard.empty` | `REQ-PXL-222` |
| 6 | `paste.rect_outside_canvas(State, Document, Sprite, Position)` | `err:clipboard.offset_out_of_range` | `REQ-PXL-222` |
| 7 | `ras.convert_fails(State, Document, Sprite)` | `err:clipboard.conversion_failed` | `REQ-PXL-222`, `ADR-0478` |
| 8 | `true` | `ok(clipboard.pasted_state(State, Document, Sprite, Target, Position), Draw(clipboard.paste_receipt(State, Document, Sprite, Target, Position)), [])` | `REQ-PXL-222`, `AC-PXL-222.1`, `AC-PXL-222.3` |

The rows follow §4.1 step 1 (target, layer, clipboard content), then step 2 (offset) and step 3 (conversion). The Errors line lists `err:clipboard.empty` first, but the prose of step 1 states the target checks before the content check, so the prose order is used. `ras.convert_fails` is the failure condition of RAS `convert_buffer` (`raster/colour-modes.md` §8.6). No paste has a work limit: a paste writes at most the pixels of the clipboard, which §3 already bounds by `limit.clipboard_area_max`, so the command has no code for a work limit.

### cmd:clipboard.paste_as_new_layer — Paste into a new layer

- **Satisfies:** REQ-PXL-223
- **Gating:** REQ-PXL-223
- **Effects:** none
- **Limits:** none
- **Payload:** `PasteNewLayer { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, position: Option<(i32, i32)> }`.
- **Result:** `DrawReceipt` (`ClipboardReceipt::Draw`).
- **Errors:** err:clipboard.empty, err:clipboard.target_not_found, err:clipboard.offset_out_of_range, err:clipboard.conversion_failed
- **Undo:** Undoable, one entry (removes the layer on undo).
- **Surfaces:** Menu Edit > Paste Special > Paste As New Layer (Ctrl+Shift+V); MCP tool `clipboard_paste_as_new_layer`;
  CLI `eidovra clipboard paste-new-layer`.

Tiled Mode: with the Tiled Mode of the sprite other than `Off` (`tiled.mode_of(State, document, sprite)`, `classic-gaps/tiled-drawing.md` §3.2), the pasted pixels are written at their folded cells, and err:clipboard.offset_out_of_range is returned only for a rectangle wholly outside the canvas on an axis that is not wrapped (§2 and §4.5 of that file, REQ-PXL-876, ADR-1201). With `Off` nothing changes.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `clipboard.is_empty(State)` | `err:clipboard.empty` | `REQ-PXL-223` |
| 2 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:clipboard.target_not_found` | `REQ-PXL-223` |
| 3 | `paste.rect_outside_canvas(State, Document, Sprite, Position)` | `err:clipboard.offset_out_of_range` | `REQ-PXL-223` |
| 4 | `ras.convert_fails(State, Document, Sprite)` | `err:clipboard.conversion_failed` | `REQ-PXL-223`, `ADR-0478` |
| 5 | `true` | `ok(clipboard.new_layer_state(State, Document, Sprite, Frame, Position), Draw(clipboard.new_layer_receipt(State, Document, Sprite, Frame, Position)), [])` | `REQ-PXL-223`, `AC-PXL-223.1` |

The rows follow the Errors line: §4.2 adds no check order of its own, and it performs the §4.1 checks of steps 2 and 3 on the new layer. No paste has a work limit (§4.1 row 8 states why). The new layer is plain, so no derived-layer row exists (§4.2).

### cmd:clipboard.paste_as_new_sprite — Paste into a new sprite

- **Satisfies:** REQ-PXL-223
- **Gating:** REQ-PXL-223
- **Effects:** none
- **Limits:** none
- **Payload:** none beyond the command envelope (the clipboard is read from session state).
- **Result:** `Id<Document>` of the created document (§4.3), `ClipboardReceipt::Created`.
- **Errors:** err:clipboard.empty, err:validate.id_exhausted
- **Undo:** Undoable as one entry on the created document: undo removes the document (part D's document-creation undo).
- **Surfaces:** Menu Edit > Paste Special > Paste As New Sprite; MCP tool `clipboard_paste_as_new_sprite`; CLI
  `eidovra clipboard paste-new-sprite`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `clipboard.is_empty(State)` | `err:clipboard.empty` | `REQ-PXL-223` |
| 2 | `id.exhausted(State, Replica, 5)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 3 | `true` | `ok(clipboard.new_document_state(State, Replica), Created(clipboard.new_document_id(State, Replica)), [])` | `REQ-PXL-223` |

Row 2 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The command allocates five ids: the document, then the sprite, its first frame, its first layer and the cel of the pasted content, in the order of `sprite.md` section 1.

§4.3 builds the document from the clipboard in one transaction and records its creation as one history entry on the new document. The id of the new document is allocated from the counter of the `Replica` of the command envelope with `alloc_authored`, as sprite ids are (REQ-PXL-401, `sprite.md` section 1); the outcome names it with `clipboard.new_document_id`.

### cmd:clipboard.layer_from_selection — Selection to a new layer

- **Satisfies:** REQ-PXL-223, REQ-PXL-220, REQ-PXL-225
- **Gating:** REQ-PXL-213, REQ-PXL-220, REQ-PXL-223, REQ-PXL-225
- **Effects:** none
- **Limits:** limit.clipboard_side_max, limit.clipboard_area_max
- **Payload:** `LayerFromSelection { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, cut: bool }`.
- **Result:** `DrawReceipt` (`ClipboardReceipt::Draw`).
- **Errors:** err:clipboard.target_not_found, err:clipboard.nothing_to_copy, err:clipboard.layer_locked (when `cut`),
  err:clipboard.layer_not_paintable (when `cut`), err:clipboard.derived_layer (when `cut`), err:clipboard.too_large
- **Undo:** Undoable, one entry (undo removes the new layer and, when `cut`, restores the cel).
- **Surfaces:** Menu Layer > New Layer from Selection (Ctrl+J) and its cut variant (Ctrl+Shift+J); MCP tool
  `clipboard_layer_from_selection`; CLI `eidovra clipboard layer-from-selection`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ target.exists(State, Document, Sprite, Target)` | `err:clipboard.target_not_found` | `REQ-PXL-223` |
| 2 | `copy.region_empty(State, Document, Sprite, Target)` | `err:clipboard.nothing_to_copy` | `REQ-PXL-220` |
| 3 | `Cut == true and target.layer_locked(State, Document, Target)` | `err:clipboard.layer_locked` | `AC-PXL-220.3`, `REQ-PXL-220` |
| 4 | `Cut == true and target.layer_not_paintable(State, Document, Target)` | `err:clipboard.layer_not_paintable` | `REQ-PXL-220` |
| 5 | `Cut == true and target.layer_derived_bound(State, Document, Target)` | `err:clipboard.derived_layer` | `AC-PXL-220.4`, `REQ-PXL-213` |
| 6 | `copy.width(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.height(State, Document, Sprite, Target) > limit.clipboard_side_max or copy.width(State, Document, Sprite, Target) * copy.height(State, Document, Sprite, Target) > limit.clipboard_area_max` | `err:clipboard.too_large` | `AC-PXL-225.2` |
| 7 | `true` | `ok(clipboard.layer_from_selection_state(State, Document, Sprite, Target, Cut), Draw(clipboard.layer_receipt(State, Document, Sprite, Target, Cut)), [])` | `REQ-PXL-223` |

The rows follow the Errors line. §4.4 is §3.1 (or §3.2 when `Cut` is `true`) followed by §4.2 with the copied origin as position; the `Cut` checks are the write checks of §3.4. The clipboard is not changed by this command: §5.1 names copy, cut and copy merged as the commands that write the clipboard, and this command is named by its result layer. No system write is requested for the same reason.

### cmd:clipboard.import_system — Set the clipboard from the system clipboard

- **Satisfies:** REQ-PXL-224, REQ-PXL-225
- **Gating:** REQ-PXL-224, REQ-PXL-225
- **Effects:** none
- **Limits:** limit.clipboard_import_bytes_max
- **Payload:** `ImportSystem { width: u32, height: u32, rgba: Vec<u8> }`, with `4 · width · height` at most 3,145,728 (§5.2).
- **Result:** `ClipboardInfo` (`ClipboardReceipt::Info`).
- **Errors:** err:clipboard.invalid_rgba, err:clipboard.too_large
- **Undo:** Not undoable (session state).
- **Surfaces:** Edit > Paste (when the system clipboard holds an image and the internal clipboard is empty or older);
  MCP tool `clipboard_import_system`; CLI `eidovra clipboard import`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(Rgba) \== 4 * Width * Height` | `err:clipboard.invalid_rgba` | `REQ-PXL-224` |
| 2 | `4 * Width * Height > limit.clipboard_import_bytes_max` | `err:clipboard.too_large` | `AC-PXL-224.3` |
| 3 | `true` | `ok(clipboard.imported_state(State, Width, Height, Rgba), Info(clipboard.info_of(clipboard.imported_state(State, Width, Height, Rgba))), [])` | `REQ-PXL-224`, `REQ-PXL-225` |

§5.2: the byte count is checked first (`err:clipboard.invalid_rgba`), then the size (`err:clipboard.too_large`). The imported content has `origin = None`, so its paste uses `(0, 0)` (§4.1 step 2).

### type:ClipboardQuery — Payload enum of the `clipboard` namespace

- **Owner:** PXL

One variant per `qry:clipboard.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ClipboardQuery {
    Get,
    PastePreview,   // `classic-gaps/paste-reference.md` §2.4
}
```

### qry:clipboard.get — Read the clipboard

- **Satisfies:** REQ-PXL-225
- **Gating:** REQ-PXL-225
- **Limits:** none
- **Parameters:** none. The query envelope carries the actor (ARCH R2.2).
- **Result:** `ClipboardInfo`.
- **Errors:** none.
- **Surfaces:** MCP tool `clipboard_get`; CLI `eidovra clipboard info`; the Edit menu's Paste enablement.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(clipboard.info_of(State))` | `REQ-PXL-225` |

## 7. Requirements

### REQ-PXL-220 — Copy and cut take the masked content

- **Statement:** Copy and cut produce the clipboard content of §3.1 exactly, and cut clears exactly the masked pixels.
- **Priority:** must

#### AC-PXL-220.1 — Copy content

- **Criterion:** For 1,000 random cels in each colour mode and random masks drawn from a fixed seed recorded in the test, the
  clipboard `pixels` equal the cel inside the mask and the transparent value outside, over the rectangle of §3.1; zero
  differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Mo, color_mode, all(K, pxl_copy_case,
        holds(colour_mode(sprite_of(state(K), document(K), sprite(K))) == Mo)
        => holds(array.all(pxl.cells(width(pxl.copied(K)), height(pxl.copied(K))),
                  P => pixel_buffer.get(pixels(pxl.copied(K)), fst(P), snd(P))
                       == ( draw.in_mask(sprite_of(state(K), document(K), sprite(K)), pxl.origin_x(pxl.copied(K)) + fst(P), pxl.origin_y(pxl.copied(K)) + snd(P))
                            -> pxl.pixel_at(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), pxl.origin_x(pxl.copied(K)) + fst(P), pxl.origin_y(pxl.copied(K)) + snd(P))
                          ; color_mode.empty_value(Mo) ))))).
evidence := sampled_each(gen.CopyCaseOfMode, 1000, "seed").
```

#### AC-PXL-220.2 — Cut clears the masked pixels only

- **Criterion:** For 1,000 random cels and masks, after cut every pixel inside the mask is transparent and every pixel outside
  is bit-identical to the input; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_copy_case,
        holds(array.all(pxl.stored_pixels(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K))),
              P => ( draw.in_mask(sprite_of(state(K), document(K), sprite(K)), fst(P), snd(P))
                     -> pxl.pixel_at(pxl.cel_of_target(sprite_of(cmd.next(cmd:clipboard.cut(document(K), sprite(K), target(K), state(K))), document(K), sprite(K)), target(K)), fst(P), snd(P)) == color_mode.empty_value(colour_mode(sprite_of(state(K), document(K), sprite(K))))
                   ; pxl.pixel_at(pxl.cel_of_target(sprite_of(cmd.next(cmd:clipboard.cut(document(K), sprite(K), target(K), state(K))), document(K), sprite(K)), target(K)), fst(P), snd(P)) == pxl.pixel_at(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), fst(P), snd(P)) )))).
evidence := sampled(gen.CopyCase, 1000, "seed").
```

#### AC-PXL-220.3 — Locked and hidden layers

- **Criterion:** For 200 random sprites with one locked and one hidden image layer: `copy` from the locked layer returns its
  content; `cut` and `paste` into the locked layer return `err:clipboard.layer_locked` and change nothing; `copy` and `paste`
  on the hidden layer succeed; `copy_merged` excludes the hidden layer. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_locked_hidden_case,
        holds(clipboard.content_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), CelTarget(sprite(K), frame(K), locked(K)), state(K)))) == Some(clipboard.masked_content(sprite_of(state(K), document(K), sprite(K)), CelTarget(sprite(K), frame(K), locked(K)))))
        & holds(cmd:clipboard.cut(document(K), sprite(K), CelTarget(sprite(K), frame(K), locked(K)), state(K)) == Err("clipboard.layer_locked"))
        & holds(cmd:clipboard.paste(document(K), sprite(K), CelTarget(sprite(K), frame(K), locked(K)), None(), state(K)) == Err("clipboard.layer_locked"))
        & holds(clipboard.content_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), CelTarget(sprite(K), frame(K), hidden(K)), state(K)))) == Some(clipboard.masked_content(sprite_of(state(K), document(K), sprite(K)), CelTarget(sprite(K), frame(K), hidden(K)))))
        & holds(cmd.is_ok(cmd:clipboard.paste(document(K), sprite(K), CelTarget(sprite(K), frame(K), hidden(K)), None(), state(K))))
        & holds(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))) == Some(clipboard.merged_content(sprite_of(state(K), document(K), sprite(K)), frame(K))))).
evidence := sampled(gen.LockedAndHiddenSprite, 200).
```

#### AC-PXL-220.4 — Derived layers of a bound sprite

- **Criterion:** For 500 random bound sprites with one derived and one plain image layer: `copy` and `copy_merged` read the
  derived cel and change nothing; `cut`, `paste` and `layer_from_selection` with `cut` naming the derived cel return
  `err:clipboard.derived_layer` and change nothing; `paste_as_new_layer` creates a plain layer. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_bound_copy_case,
        holds(clipboard.content_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), CelTarget(sprite(K), frame(K), derived(K)), state(K)))) == Some(clipboard.masked_content(sprite_of(state(K), document(K), sprite(K)), CelTarget(sprite(K), frame(K), derived(K)))))
        & holds(sprite_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), CelTarget(sprite(K), frame(K), derived(K)), state(K))), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K)))
        & holds(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))) == Some(clipboard.merged_content(sprite_of(state(K), document(K), sprite(K)), frame(K))) and sprite_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K))), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K)))
        & holds(cmd:clipboard.cut(document(K), sprite(K), CelTarget(sprite(K), frame(K), derived(K)), state(K)) == Err("clipboard.derived_layer"))
        & holds(cmd:clipboard.paste(document(K), sprite(K), CelTarget(sprite(K), frame(K), derived(K)), None(), state(K)) == Err("clipboard.derived_layer"))
        & holds(cmd:clipboard.layer_from_selection(document(K), sprite(K), CelTarget(sprite(K), frame(K), derived(K)), true, state(K)) == Err("clipboard.derived_layer"))
        & all(L, layer, holds(L == pxl.added_layer(sprite_of(state(K), document(K), sprite(K)), sprite_of(cmd.next(cmd:clipboard.paste_as_new_layer(document(K), sprite(K), frame(K), None(), state(K))), document(K), sprite(K))))
              => holds(kind(L) == Image() and (\+ derived(flags(L)))))).
evidence := sampled(gen.BoundSpriteWithDerivedLayer, 500).
```

### REQ-PXL-221 — Copy merged

- **Statement:** Copy merged yields the RAS flatten of the visible layers over the copied rectangle and does not change the
  document.
- **Priority:** must

#### AC-PXL-221.1 — Merged copy equals flatten

- **Criterion:** For 500 random sprites with random visible and hidden layers, the clipboard pixels equal RAS `flatten` of the
  visible layers over the rectangle, zero differing pixels; the document is unchanged (bit-identical).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_merged_case,
        holds(pixels(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))) == flatten(colour_mode(sprite_of(state(K), document(K), sprite(K))), pxl.visible_layers(sprite_of(state(K), document(K), sprite(K)), frame(K)), pxl.copy_rect(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))), palette(sprite_of(state(K), document(K), sprite(K)))))
        & holds(sprite_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K))), document(K), sprite(K)) == sprite_of(state(K), document(K), sprite(K)))).
evidence := sampled(gen.MergedCopySprite, 500).
```

#### AC-PXL-221.2 — Masked and Indexed merged copy

- **Criterion:** For 200 random Indexed sprites with transparent pixels and random masks, the clipboard `pixels` are the
  composite indices inside the mask and the transparent index outside, `mode` is Indexed and `source_palette` equals the sprite
  palette; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_merged_case,
        holds(case(colour_mode(sprite_of(state(K), document(K), sprite(K))), [ Indexed(_) => true, _ => false ]))
        => (holds(array.all(pxl.cells(width(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))), height(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K))))))),
                  P => pixel_buffer.get(pixels(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))), fst(P), snd(P))
                       == ( draw.in_mask(sprite_of(state(K), document(K), sprite(K)), pxl.origin_x(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))) + fst(P), pxl.origin_y(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))) + snd(P))
                            -> pixel_buffer.get(flatten(colour_mode(sprite_of(state(K), document(K), sprite(K))), pxl.visible_layers(sprite_of(state(K), document(K), sprite(K)), frame(K)), pxl.copy_rect(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))), palette(sprite_of(state(K), document(K), sprite(K)))), fst(P), snd(P))
                          ; color_mode.empty_value(colour_mode(sprite_of(state(K), document(K), sprite(K)))) )))
            & holds(case(mode(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))), [ Indexed(_) => true, _ => false ]))
            & holds(source_palette(option.value(clipboard.content_of(cmd.next(cmd:clipboard.copy_merged(document(K), sprite(K), frame(K), state(K)))))) == Some(palette(sprite_of(state(K), document(K), sprite(K))))))).
evidence := sampled(gen.MaskedIndexedSprite, 200).
```

### REQ-PXL-222 — Paste composites into one layer atomically

- **Statement:** Paste composites the clipboard onto one cel with source-over, clips to the mask, and is one history entry.
- **Priority:** must

#### AC-PXL-222.1 — Paste equals composite

- **Criterion:** For 1,000 random cels, clipboards and positions drawn from a fixed seed recorded in the test, the pasted cel
  equals RAS `composite_buffer` of the clipboard onto the cel at the paste position, restricted to the mask; zero differing
  pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_paste_case,
        holds(array.all(pxl.touched_pixels(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), option.value(clipboard.content_of(state(K))), px(K), py(K)),
              P => pxl.pixel_at(pxl.cel_of_target(sprite_of(cmd.next(cmd:clipboard.paste(document(K), sprite(K), target(K), Some((px(K), py(K))), state(K))), document(K), sprite(K)), target(K)), fst(P), snd(P))
                   == ( draw.in_mask(sprite_of(state(K), document(K), sprite(K)), fst(P), snd(P))
                        -> clipboard.composited_pixel(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), option.value(clipboard.content_of(state(K))), px(K), py(K), fst(P), snd(P))
                      ; pxl.pixel_at(pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)), fst(P), snd(P)) )))).
evidence := sampled(gen.PasteCase, 1000, "seed").
```

#### AC-PXL-222.3 — Default position is the same in two sprites

- **Criterion:** For 500 random clipboards with `origin` set, pasted without a position into two sprites of equal canvas size,
  both pastes place the clipboard at `origin`; for 500 random clipboards from `import_system` (`origin = None`), both place it
  at `(0, 0)`. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_two_paste_case,
        holds(option.value(origin(option.value(clipboard.content_of(state(first(K)))))) \== None())
        => (holds(pxl.paste_cel_position(first(K)) == option.value(origin(option.value(clipboard.content_of(state(first(K)))))))
            & holds(pxl.paste_cel_position(second(K)) == option.value(origin(option.value(clipboard.content_of(state(first(K)))))))))
    & all(K, pxl_two_paste_case,
        holds(origin(option.value(clipboard.content_of(state(first(K))))) == None())
        => (holds(pxl.paste_cel_position(first(K)) == (0, 0)) & holds(pxl.paste_cel_position(second(K)) == (0, 0)))).
evidence := [sampled(gen.OriginClipboardPaste, 500), sampled(gen.ImportSystemClipboardPaste, 500)].
```

#### AC-PXL-222.2 — Paste undo is exact

- **Criterion:** For 1,000 random paste operations, undo restores the cel bit-identically; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_paste_case,
        holds(pxl.cel_of_target(sprite_of(cmd.next(cmd:history.undo(document(K), actor(K), cmd.next(cmd:clipboard.paste(document(K), sprite(K), target(K), None(), state(K))))), document(K), sprite(K)), target(K))
              == pxl.cel_of_target(sprite_of(state(K), document(K), sprite(K)), target(K)))).
evidence := sampled(gen.PasteOperation, 1000).
```

### REQ-PXL-223 — Paste as new layer or sprite, layer from selection

- **Statement:** The paste variants and layer-from-selection create their targets as §4.2 to §4.4 state.
- **Priority:** must

#### AC-PXL-223.1 — New layer holds the paste

- **Criterion:** For 500 random clipboards, paste as new layer creates exactly one layer of kind Image whose cel equals the
  paste of §4.1 onto a transparent cel; zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_new_layer_case,
        holds(array.len(layers(sprite_of(cmd.next(cmd:clipboard.paste_as_new_layer(document(K), sprite(K), frame(K), position(K), state(K))), document(K), sprite(K)))) == array.len(layers(sprite_of(state(K), document(K), sprite(K)))) + 1)
        & all(L, layer, holds(L == pxl.added_layer(sprite_of(state(K), document(K), sprite(K)), sprite_of(cmd.next(cmd:clipboard.paste_as_new_layer(document(K), sprite(K), frame(K), position(K), state(K))), document(K), sprite(K))))
              => (holds(kind(L) == Image())
                  & holds(pxl.cel_at(sprite_of(cmd.next(cmd:clipboard.paste_as_new_layer(document(K), sprite(K), frame(K), position(K), state(K))), document(K), sprite(K)), id(L), frame(K)) == clipboard.pasted_cel(option.value(clipboard.content_of(state(K))), position(K), colour_mode(sprite_of(state(K), document(K), sprite(K))), pxl.canvas(sprite_of(state(K), document(K), sprite(K)))))))).
evidence := sampled(gen.RandomClipboard, 500).
```

### REQ-PXL-224 — System clipboard through effects

- **Statement:** The core never touches the system clipboard; copies emit `Effect::Clipboard(WriteImage)` with the RGBA8 bytes
  of §5.1, and the import command takes bytes from the boundary.
- **Priority:** must

#### AC-PXL-224.1 — Round trip through bytes

- **Criterion:** For 500 random RGBA, Grayscale and Indexed cels, the emitted `rgba` field equals the straight-alpha RGBA of the
  clipboard, and importing those bytes as RGBA restores the same RGBA values; zero mismatches.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, cel(Rgba(), Grayscale(), Indexed()))].
forward := [cmd:clipboard.copy].
backward := [cmd:clipboard.import_system].
expect := [emitted_rgba == straight_alpha_rgba(clipboard_pixels), imported_rgba_values == original_rgba_values].
```

#### AC-PXL-224.2 — System write limit

- **Criterion:** For 200 random copies with width or height above 4096, `system_write_requested` is `false` and no `WriteImage`
  effect is emitted; for 200 random copies with both sides at most 4096, `system_write_requested` is `true` and the emitted
  `rgba` has length `4 · width · height`. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_copy_case,
        holds(copy.width(state(K), document(K), sprite(K), target(K)) > limit.clipboard_system_side_max or copy.height(state(K), document(K), sprite(K), target(K)) > limit.clipboard_system_side_max)
        => (holds((\+ system_write_requested(clipboard.info_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K)))))))
            & holds(array.count(cmd.effects(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K))), E => effect.is_write_image(E)) == 0)))
    & all(K, pxl_copy_case,
        holds(copy.width(state(K), document(K), sprite(K), target(K)) =< limit.clipboard_system_side_max and copy.height(state(K), document(K), sprite(K), target(K)) =< limit.clipboard_system_side_max)
        => (holds(system_write_requested(clipboard.info_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K))))))
            & holds(array.len(pxl.written_rgba(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K)))) == 4 * copy.width(state(K), document(K), sprite(K), target(K)) * copy.height(state(K), document(K), sprite(K), target(K))))).
evidence := [sampled(gen.CopyOver4096, 200), sampled(gen.CopyWithin4096, 200)].
```

#### AC-PXL-224.3 — Import limit

- **Criterion:** For 200 random imports, an import whose `4 · width · height` is above 3,145,728 returns `err:clipboard.too_large`
  and leaves the clipboard unchanged; an import at or below that size with a matching byte count succeeds. Zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_import_case,
        (holds(array.len(rgba(K)) == 4 * width(K) * height(K) and 4 * width(K) * height(K) > limit.clipboard_import_bytes_max)
         => holds(cmd:clipboard.import_system(width(K), height(K), rgba(K), state(K)) == Err("clipboard.too_large")))
        & (holds(array.len(rgba(K)) == 4 * width(K) * height(K) and 4 * width(K) * height(K) =< limit.clipboard_import_bytes_max)
           => holds(cmd.is_ok(cmd:clipboard.import_system(width(K), height(K), rgba(K), state(K)))))).
evidence := sampled(gen.ClipboardImportCase, 200).
```

### REQ-PXL-225 — The clipboard is session state, never undone

- **Statement:** The clipboard is held in `SessionState`, is not part of any document, is not restored by undo, and is never
  saved in a project.
- **Priority:** must

#### AC-PXL-225.1 — Undo does not change the clipboard

- **Criterion:** For 1,000 random sequences of copy, cut, paste and undo, the clipboard after each undo equals the clipboard
  before it; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_clipboard_sequence,
        all(I, int,
            holds(0 =< I and I < array.len(commands(K)) and name(array.at(commands(K), I)) == "cmd:history.undo")
            => holds(clipboard.content_of(pxl.state_after(K, I + 1)) == clipboard.content_of(pxl.state_after(K, I))))).
evidence := sampled(gen.ClipboardSequence, 1000).
```

#### AC-PXL-225.2 — Size limit

- **Criterion:** A copy whose rectangle has width × height above 16,777,216, or a side above 8192, returns err:clipboard.too_large
  and leaves the clipboard unchanged; checked for 200 random oversized rectangles.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_copy_case,
        holds(copy.width(state(K), document(K), sprite(K), target(K)) * copy.height(state(K), document(K), sprite(K), target(K)) > limit.clipboard_area_max
              or copy.width(state(K), document(K), sprite(K), target(K)) > limit.clipboard_side_max
              or copy.height(state(K), document(K), sprite(K), target(K)) > limit.clipboard_side_max)
        => holds(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K)) == Err("clipboard.too_large"))).
evidence := sampled(gen.OversizedRectangle, 200).
```

## 8. Invariants

#### INV-PXL-203 — The clipboard never refers to a document

- **Statement:** `ClipboardContent` holds no id of a sprite, layer or cel; it is valid after the source is deleted.
- **Verification:** static-analysis

```formal
statement := all(F, pxl.clipboard_content_field,
        holds(field_type(F) \== IdOf("sprite") and field_type(F) \== IdOf("layer") and field_type(F) \== IdOf("cel")))
    & all(K, pxl_copy_case,
        holds(clipboard.content_of(cmd.next(cmd:sprite.delete(document(K), sprite(K), cmd.next(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K))))))
              == clipboard.content_of(cmd.next(cmd:clipboard.copy(document(K), sprite(K), target(K), state(K)))))).
evidence := [static("the ClipboardContent type definition"), universal].
```

## 9. Testing requirements

### TEST-PXL-210 — Verification of AC-PXL-220.1, AC-PXL-220.2, AC-PXL-220.4

- **Verifies:** AC-PXL-220.1, AC-PXL-220.2, AC-PXL-220.3, AC-PXL-220.4
- **Method:** property copy and cut comparison over seeded random cels and masks in all three colour modes (AC-PXL-220.1,
  AC-PXL-220.2); unit tests of the locked, hidden and derived layers (AC-PXL-220.3, AC-PXL-220.4).

### TEST-PXL-211 — Verification of AC-PXL-221.1, AC-PXL-222.1, AC-PXL-222.2

- **Verifies:** AC-PXL-221.1, AC-PXL-221.2, AC-PXL-222.1, AC-PXL-222.2, AC-PXL-222.3
- **Method:** property tests of merged copy, paste composite and paste undo against the RAS references; unit test of the
  default position.

### TEST-PXL-212 — Verification of AC-PXL-223.1, AC-PXL-224.1

- **Verifies:** AC-PXL-223.1, AC-PXL-224.1, AC-PXL-224.2, AC-PXL-224.3
- **Method:** unit tests of paste as new layer, the system write limit and the import limit; round-trip tests of the system
  clipboard bytes.

### TEST-PXL-213 — Verification of AC-PXL-225.1, AC-PXL-225.2, INV-PXL-203

- **Verifies:** AC-PXL-225.1, AC-PXL-225.2, INV-PXL-203
- **Method:** property test of undo and clipboard independence; unit test of the size limit; inspection of the type for absence
  of document ids.

## 10. Errors

Codes are in `errors.md` of this directory.

## Generated cases of the criteria

The `formal` blocks of the criteria of this file quantify over generated cases. Each case below is the record that its generator produces; its fields are read by the accessors of the blocks (`state(K)`, `document(K)`, `sprite(K)`).

### type:PxlCopyCase

- **Owner:** PXL

```rust
/// A state, a sprite and the cel that a copy, cut or paste reads.
pub struct PxlCopyCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
}
```

### type:PxlLockedHiddenCase

- **Owner:** PXL

```rust
/// A state, a sprite, a frame, and one locked and one hidden layer.
pub struct PxlLockedHiddenCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub locked: Id<Layer>,
    pub hidden: Id<Layer>,
}
```

### type:PxlBoundCopyCase

- **Owner:** PXL

```rust
/// A state, a sprite, a frame and a derived layer of a bound sprite.
pub struct PxlBoundCopyCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub derived: Id<Layer>,
}
```

### type:PxlMergedCase

- **Owner:** PXL

```rust
/// A state, a sprite and the frame that copy merged flattens.
pub struct PxlMergedCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
}
```

### type:PxlPasteCase

- **Owner:** PXL

```rust
/// A state, an actor, a sprite, a target cel and a paste position.
pub struct PxlPasteCase {
    pub state: AppState,   // the state the command is applied to
    pub actor: ActorId,   // the actor whose history records the paste
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,
    pub px: i32,
    pub py: i32,
}
```

### type:PxlTwoPasteCase

- **Owner:** PXL

```rust
/// Two paste cases that share one clipboard.
pub struct PxlTwoPasteCase {
    pub first: PxlPasteCase,
    pub second: PxlPasteCase,
}
```

### type:PxlNewLayerCase

- **Owner:** PXL

```rust
/// A state, a sprite, a frame and the position of a paste as a new layer.
pub struct PxlNewLayerCase {
    pub state: AppState,   // the state the command is applied to
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub position: Option<(i32, i32)>,
}
```

### type:PxlImportCase

- **Owner:** PXL

```rust
/// The state, size and bytes of a system image that is imported.
pub struct PxlImportCase {
    pub state: AppState,   // the state the command is applied to
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}
```

### type:PxlClipboardSequence

- **Owner:** PXL

```rust
/// A state and the commands applied to it in order.
pub struct PxlClipboardSequence {
    pub state: AppState,   // the state the command is applied to
    pub commands: Vec<Command>,
}
```
