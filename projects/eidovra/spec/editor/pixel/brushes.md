# Brushes: shapes, size, angle, custom brushes and pattern alignment

Owner: ASE (Part A). Namespace `brush`. Brush definitions are project libraries (contracts.md §3.1:
"shared libraries (palettes, materials, brushes, generator definitions)"). The library is part of
`ProjectState` and is changed by undoable commands. The active brush is session state.

the pixel editor's documented brush types are Round (the default), Square and Line (each with an angle in
degrees) and Custom (saved from a selection); pattern brushes have a pattern alignment option (S5 in `baseline.md`).
The documentation does not give a default diameter, a default angle or an image brush type. The
Eidovra defaults are in `colour.md` §4; no image brush type exists in this specification.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-023 | Built-in brush shapes |
| Requirement | REQ-ASE-024 | Brush size and angle |
| Requirement | REQ-ASE-025 | Custom brushes from a selection |
| Requirement | REQ-ASE-026 | Pattern alignment |
| Requirement | REQ-ASE-045 | Brush library changes are undoable; the active brush is not |
| Command | cmd:brush.create_custom | Create a custom brush from a rectangle of a cel |
| Command | cmd:brush.recolour | Change the tint of a silhouette brush |
| Command | cmd:brush.delete | Delete a library brush |
| Command | cmd:brush.set_active | Set the session's active brush |
| Query | qry:brush.list | List library brushes |
| Query | qry:brush.get | Read one library brush |
| Commands, query | cmd:brush.save_slot, cmd:brush.set_slot_lock, cmd:brush.apply_slot, cmd:brush.delete_slot, cmd:brush.transform, qry:brush.slots | Brush slots, locks and the space-key transform, defined in `parity-gaps/brush-slots.md` (REQ-ASE-872, REQ-ASE-873) |
| Types | type:BrushChoice, type:BuiltInBrush, type:BuiltInShape, type:BrushSource, type:PatternAlignment, type:Brush, type:BrushBody, type:Silhouette, type:BrushImage, type:BrushName, type:BrushKindRequest, type:BrushArea, type:BrushSummary | Defined in §2 |

`type:Pattern` is ART's procedural pattern (`rendering/art-direction/materials-patterns.md`) and is not defined here.
The brush copy buffer of a Pattern body is `type:BrushImage` (rulings-r1 R6.6).

## 2. Data structures

### type:BuiltInShape

- **Owner:** ASE

```rust
pub enum BuiltInShape {
    Round,   // disk, §3.1
    Square,  // square, rotated by angle inside its diameter window, §3.2
    Line,    // straight line segment with an angle, §3.3
}
```

### type:BuiltInBrush

- **Owner:** ASE

```rust
pub struct BuiltInBrush {
    pub shape: BuiltInShape,
    pub diameter: u16,   // 1..=256 pixels
    pub angle: f64,      // radians, finite, normalised by §3.4; used by Square and Line, ignored by Round
}
```

### type:BrushSource

- **Owner:** ASE

```rust
pub enum BrushSource {
    BuiltIn(BuiltInBrush),
    Library(Id<Brush>),
}
```

### type:PatternAlignment

- **Owner:** ASE

Used only by `Pattern` brushes (§2, type:BrushBody). Documented options: "Pattern aligned to source",
"Pattern aligned to destination", "Paint brush" (S5).

```rust
pub enum PatternAlignment {
    Source,        // pattern anchored where it was copied (the brush origin in the sprite)
    Destination,   // pattern anchored at the first pixel of the stroke
    PaintBrush,    // pattern moves with each stamp, as a regular brush stamp
}
```

### type:BrushChoice

- **Owner:** ASE

The brush part of `ToolSettings` (`colour.md` §3).

```rust
pub struct BrushChoice {
    pub source: BrushSource,
    pub pattern_alignment: PatternAlignment,   // used only when the brush body is Pattern
}
```

### type:BrushName

- **Owner:** ASE

```rust
pub struct BrushName(#[user_authored] pub String); // 1 to 64 Unicode scalar values, no control characters, unique within the library
```

### type:Silhouette

- **Owner:** ASE

An alpha mask painted with a single tint colour.

```rust
pub struct Silhouette {
    pub width: u16,          // 1..=256
    pub height: u16,         // 1..=256; width × height ≤ 65,536
    pub alpha: Vec<u8>,      // row-major, length width × height
    pub anchor: (u16, u16),  // anchor cell, inside the bounds
    pub tint: Rgba8,         // RAS type; stamped colour for every cell with alpha ≥ 128
}
```

### type:BrushImage

- **Owner:** ASE

Copied pixels painted as they are. This is the body of a Pattern brush (`BrushBody::Pattern`); it is the brush copy
buffer, renamed from `Pattern` by rulings-r1 R6.6 so that the name `Pattern` belongs to ART alone.

```rust
pub struct BrushImage {
    pub width: u16,            // 1..=256
    pub height: u16,           // 1..=256; width × height ≤ 65,536
    pub pixels: PixelBuffer,   // RAS type, RGBA8 straight alpha, dimensions width × height
    pub anchor: (u16, u16),    // anchor cell, inside the bounds
    pub origin: (i32, i32),    // canvas position of pixel (0, 0) when copied; used by Source alignment
}
```

### type:BrushBody

- **Owner:** ASE

```rust
pub enum BrushBody {
    Silhouette(Silhouette),
    Pattern(BrushImage),
}
```

### type:Brush

- **Owner:** ASE

A library brush. The identifier prefix is assigned by DATA (`_interfaces.md`).

```rust
pub struct Brush {
    pub id: Id<Brush>,
    pub name: BrushName,
    pub body: BrushBody,
}
```

### type:BrushArea

- **Owner:** ASE

The source area of `cmd:brush.create_custom`. A mask is copied into the payload (as ADR-0452 copies brush bodies), so
replay needs no selection state. The active selection is the mask of part B (`cmd:mask.*`); the boundary reads it and
copies it.

```rust
pub enum BrushArea {
    Rect(RasterRect),                          // RAS half-open rectangle, clipped to the cel
    Mask { bounds: RasterRect, bits: RasterMask }, // the active selection mask copied by the boundary; bits cover bounds
}
```

### type:BrushSummary

- **Owner:** ASE

One row of `qry:brush.list`.

```rust
pub struct BrushSummary {
    pub id: Id<Brush>,
    pub name: BrushName,
    pub kind: BrushSummaryKind,   // Silhouette | Pattern
    pub width: u16,
    pub height: u16,
}

pub enum BrushSummaryKind { Silhouette, Pattern }
```

### type:BrushKindRequest

- **Owner:** ASE

The body kind requested by `cmd:brush.create_custom`.

```rust
pub enum BrushKindRequest {
    Pattern,                          // copies the pixels as they are (type:BrushImage)
    Silhouette { tint: Rgba8 },       // thresholded alpha painted in one tint (type:Silhouette)
}
```

## 3. Brush masks (stamping)

A stamp is applied at a centre pixel `c = (cx, cy)` (`stroke-model.md` §4 step 6). For a built-in
brush the mask is a set of integer offsets `(i, j)`; the covered pixel is `(cx + i, cy + j)`.

### 3.1 Round

Let `lo = −((d − 1) / 2)` and `hi = lo + d − 1` (integer division, `d` the diameter). The mask is
`{ (i, j) : lo ≤ i ≤ hi, lo ≤ j ≤ hi, i² + j² ≤ d² / 4 }`, with the comparison `4·(i² + j²) ≤ d²` computed in
exact `i64` integers. Visit order: `j` ascending outer, `i`
ascending inner.

### 3.2 Square

Let `lo` and `hi` be as in §3.1, and `θ` the normalised angle of §3.4. The mask is
`{ (i, j) : lo ≤ i ≤ hi, lo ≤ j ≤ hi, |i·cos θ + j·sin θ| ≤ d/2 + 1e−9, |−i·sin θ + j·cos θ| ≤ d/2 + 1e−9 }`,
with `cos`, `sin` from libm (contracts.md §10.3). At `θ = 0` the predicate holds for every cell of the
window, so the mask is the full `d × d` block. The window is the brush's diameter box: a rotated square
is clipped to it, so a rotated square never covers more than `d × d` cells. The 1e−9 tolerance makes
boundary cells at 90° equal the cells at 0° exactly. Visit order as §3.1.

### 3.3 Line with angle

Let `a = (d − 1) / 2` as `f64`, `ux = cos θ`, `uy = sin θ` (libm, contracts.md §10.3). The end
points are `A = (round_half_even(−a·ux), round_half_even(−a·uy))` and
`B = (round_half_even(a·ux), round_half_even(a·uy))`. The mask is the Bresenham line from `A` to `B`
(both endpoints included). Visit order is the Bresenham order.

### 3.4 Angle normalisation

`angle` is finite. It is normalised to `[0, π)` by `θ' = θ − π · floor(θ / π)`, computed in `f64`.
Two angles that normalise to the same value produce the same mask.

### 3.5 Counts

The cell count `M(shape, d, θ)` of §3.1 to §3.3 is the number of visited cells. The stroke-work
limit (`stroke-model.md` §6) uses these counts. Because `d ≤ 256`, `M` is at most `257² = 66,049`.

### 3.6 Silhouette and Pattern stamps

- A Silhouette stamp covers every cell `(x, y)` of the brush with `alpha[y·w + x] ≥ 128`, visited
  row-major. The anchor is aligned to the centre: the cell `(x, y)` lands on
  `(cx − anchor.x + x, cy − anchor.y + y)`. The source value is `tint`, converted to the sprite mode by RAS
  (`colour.md` §5), and the stroke's `colour` is not read (`stroke-model.md` §4.1). The ink alpha of the dynamics
  (`symmetry-dynamics.md` §3) applies as `a8`.
- A Pattern stamp covers the `w × h` box whose anchor lands on the centre: the cell `(x, y)` of the pattern lands on
  `(cx − anchor.x + x, cy − anchor.y + y)`, the same placement as a Silhouette. The covered region of a stroke is
  the union of these boxes for every stamp, for every alignment (§3.7). A visited canvas pixel's source value is
  the pattern pixel selected by §3.7 (RGBA with its own alpha, converted by RAS to the sprite mode); its ink is
  applied with `a8` from the dynamics, and cells with alpha 0 are not visited. Pattern stamps ignore the `size`
  dynamic and use their own `w × h`.
- Custom brushes ignore `diameter` dynamics (`symmetry-dynamics.md` §3): the stamp size is fixed by
  the brush.

### 3.7 Pattern cell selection by alignment

Let `s` be the stroke's first stamp centre and `c` the current stamp centre. The pattern cell used for a visited
canvas pixel `(px, py)` is:

| Alignment | Pattern cell for pixel `(px, py)` | Covered region |
|---|---|---|
| `Source` | `((px − ox) mod w, (py − oy) mod h)`, with `(ox, oy) = (origin.x, origin.y)` | union of the stamp boxes |
| `Destination` | `((px − ox) mod w, (py − oy) mod h)`, with `(ox, oy) = (s.x − anchor.x, s.y − anchor.y)` | union of the stamp boxes |
| `PaintBrush` | `(px − (c.x − anchor.x), py − (c.y − anchor.y))`, which lies in `0..w × 0..h` for the stamp's own box | the stamp box of `c` |

`mod` is the Euclidean remainder (result in `0..w` or `0..h`). For `Source` and `Destination` the pattern tiles over
the covered region, so a stroke that crosses the window boundary of its first stamp still reads the tile. For
`PaintBrush` each stamp applies the pattern once, anchored to its own centre, with no tiling; `(ox, oy)` is not used.
The `origin` of a Pattern (§2) is used only by `Source`. The `PaintBrush` value is not an offset: it is the pattern
cell itself, so no unused offset exists in this alignment.

## 4. Commands and queries

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.brush_dim_min` | `1` | pixels | `REQ-ASE-024` |
| `limit.brush_dim_max` | `256` | pixels | `REQ-ASE-025` |
| `limit.brush_name_min` | `1` | Unicode scalar values | `REQ-ASE-025` |
| `limit.brush_name_max` | `64` | Unicode scalar values | `REQ-ASE-025` |
| `limit.brush_library_max` | `1000` | brushes | `REQ-ASE-045` |
| `limit.brush_slot_max` | `64` | slots | `REQ-ASE-872` |


### type:BrushCommand — Payload enum of the `brush` namespace

- **Owner:** ASE

One variant per `cmd:brush.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BrushCommand {
    CreateCustom { project: Id<Project>, sprite: Id<Sprite>, frame: Id<Frame>, layer: Id<Layer>, area: BrushArea, cut: bool, body: BrushKindRequest, name: BrushName },
    Recolour { project: Id<Project>, brush: Id<Brush>, tint: Rgba8 },
    Delete { project: Id<Project>, brush: Id<Brush> },
    SetActive { tool: ToolId, brush: BrushSource, pattern_alignment: PatternAlignment },
    SaveSlot { slot: Option<u8> },
    SetSlotLock { slot: u8, param: BrushParam, locked: bool },
    ApplySlot { project: Id<Project>, slot: u8 },
    DeleteSlot { slot: u8 },
    Transform { op: BrushTransformOp },
}
```

### cmd:brush.create_custom — Create a custom brush from a cel rectangle

- **Satisfies:** REQ-ASE-025, REQ-ASE-045
- **Gating:** REQ-ASE-025, REQ-ASE-045
- **Effects:** none
- **Limits:** limit.brush_dim_max, limit.brush_library_max, limit.brush_name_max, limit.brush_name_min
- **Payload:** `{ project: Id<Project>, sprite: Id<Sprite>, frame: Id<Frame>, layer: Id<Layer>, area: BrushArea, cut: bool, body: BrushKindRequest, name: BrushName }`, where `project` is the project whose library receives the brush, and `BrushKindRequest` is `Pattern` or `Silhouette { tint: Rgba8 }` and `area` is `type:BrushArea` (§2). The area is clipped to the cel; the source pixels inside it become the brush content.
- **Result:** `Id<Brush>` of the new brush.
- **Errors:** err:brush.source_empty, err:brush.too_large, err:brush.name_conflict, err:brush.invalid_name, err:brush.library_full, err:draw.target_not_found, err:draw.layer_not_paintable, err:draw.layer_locked (only when `cut` is true)
- **Undo:** Undoable. One history entry. Undo removes the brush from the library and, if `cut` was true, restores the cut pixels. Redo restores both.
- **Surfaces:** Edit menu, "New Brush" (Ctrl+B in the pixel editor default keymap, S5); Brush panel button; MCP tool `brush.create_custom`; CLI `eidovra brush create-custom`.

Creation rules:

1. For `BrushArea::Rect`, the rectangle is intersected with the cel's bounds, and the brush content is the pixels of
   that intersection. For `BrushArea::Mask`, the bounds of the mask (`RasterRect`, half-open, RAS) are intersected
   with the cel's bounds; the content is the cel's pixels inside that intersection **and** set in the mask, and every
   other content cell is transparent. If the content is fully transparent, err:brush.source_empty.
2. The brush `width` and `height` equal the intersection size; both must be `≤ 256` (err:brush.too_large).
3. `anchor` is `(floor(w / 2), floor(h / 2))`.
4. `Pattern`: `origin` is the canvas position of the intersection's top-left pixel.
5. `Silhouette`: `alpha` is the pixel alpha of the content; `tint` is the request tint.
6. `cut = true` clears the intersection pixels in the same command (to fully transparent). For `BrushArea::Mask`
   only the pixels set in the mask are cleared. A `cut` writes pixels, so it is refused with err:draw.layer_locked when
   the layer is locked; a create with `cut = false` only reads the cel and is accepted on a locked layer, as copying from
   a locked layer is. A layer that is not an image layer is refused with err:draw.layer_not_paintable in both cases.
7. **Colour mode of the source.** The brush content is always RGBA8 straight alpha (`BrushImage.pixels`, `Silhouette.alpha`),
   whatever the sprite's mode. The cel pixels inside the intersection are converted before rules 1, 4 and 5 read them: RGBA
   pixels are taken as they are (canonical, RAS); Grayscale pixels by RAS `gray_to_rgba`; Indexed pixels by RAS
   `indexed_to_rgba(i, palette, transparent)` with the sprite palette and the sprite's transparent index, so a pixel of the
   transparent index has alpha 0 and a palette entry keeps its own alpha. The source-empty test of rule 1 and the
   Silhouette `alpha` of rule 5 read the alpha of the converted content. No colour-mode error exists for this command: every
   mode converts. When a stamp is applied to a sprite of another mode the pixel is converted back by RAS (§3.6).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ draw.target_exists(State, Sprite, Frame, Layer)` | `err:draw.target_not_found` | `REQ-ASE-025` |
| 2 | `draw.layer_not_image(State, Layer)` | `err:draw.layer_not_paintable` | `REQ-ASE-025` |
| 3 | `Cut == true and draw.layer_locked(State, Layer)` | `err:draw.layer_locked` | `AC-ASE-025.5` |
| 4 | `brush.source_empty(State, Layer, Area)` | `err:brush.source_empty` | `AC-ASE-025.2` |
| 5 | `brush.area_max_side(State, Layer, Area) > limit.brush_dim_max` | `err:brush.too_large` | `AC-ASE-025.2` |
| 6 | `brush.name_taken(State, Project, Name)` | `err:brush.name_conflict` | `REQ-ASE-025` |
| 7 | `str.scalar_len(Name) < limit.brush_name_min or str.scalar_len(Name) > limit.brush_name_max or str.has_control(Name)` | `err:brush.invalid_name` | `AC-ASE-025.3` |
| 8 | `map.size(brushes(Project)) >= limit.brush_library_max` | `err:brush.library_full` | `AC-ASE-025.2` |
| 9 | `true` | `ok(brush.created_state(State, Name, Area, Body, Cut, Layer), brush.created_id(State), [])` | `REQ-ASE-025`, `REQ-ASE-045` |

The rows are the checks of the Errors field in the order they are stated: the target, the layer kind and the lock (the rules of section 4 that refuse before any content is read), then the content rules 1 and 2, then the name and the library limit. `brush.area_max_side` is the larger side of the intersection of the area with the cel (rule 2). `brush.source_empty` is rule 1 (the intersection holds no visible pixel). The name rule applies `limit.brush_name_min` and `limit.brush_name_max` to the Unicode scalar values of the name. The success outcome is the id of the new brush (`brush.created_id`); the one undo entry is the history entry of that library, which the transition appends (ADR-1171, decision D1).

### cmd:brush.recolour — Change the tint of a silhouette brush

- **Satisfies:** REQ-ASE-025, REQ-ASE-045
- **Gating:** REQ-ASE-025, REQ-ASE-045
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, brush: Id<Brush>, tint: Rgba8 }`, where the library of `project` holds `brush`.
- **Result:** the updated `Brush`.
- **Errors:** err:brush.not_found, err:brush.not_silhouette
- **Undo:** Undoable. One history entry restoring the previous tint.
- **Surfaces:** Brush panel colour control (the documented behaviour that selecting a colour turns a brush shape into that colour, S5); MCP tool `brush.recolour`; CLI `eidovra brush recolour`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brushes(Project), Brush)` | `err:brush.not_found` | `AC-ASE-045.2` |
| 2 | `\+ brush.is_silhouette(State, Brush)` | `err:brush.not_silhouette` | `AC-ASE-045.3` |
| 3 | `true` | `ok(brush.recoloured_state(State, Brush, Tint), brush.recoloured(State, Brush, Tint), [])` | `REQ-ASE-045` |

The result is the updated `Brush`. Only a silhouette body has a tint (`brush.is_silhouette`); the body is otherwise unchanged.

### cmd:brush.delete — Delete a library brush

- **Satisfies:** REQ-ASE-045
- **Gating:** REQ-ASE-045
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, brush: Id<Brush> }`
- **Result:** `()`
- **Errors:** err:brush.not_found
- **Undo:** Undoable. One history entry restoring the brush with the same id. The reset of tool settings below is session
  state and is not part of the entry: undoing the delete restores the library brush and leaves the reset settings as they are.
- **Settings that name the brush:** In the same transition, every `ToolSettings.brush` of `SessionState.tool_settings`
  whose `source` is `BrushSource::Library(brush)` is replaced by the default `BrushChoice` of `colour.md` §4 (a built-in
  Round brush of diameter 1 and `PatternAlignment::PaintBrush`), so no stored setting names a missing brush after the
  command (contracts.md §6.4). The delete is never refused because a setting names the brush (AC-ASE-045.4).
- **Surfaces:** Brush panel context menu, "Delete"; MCP tool `brush.delete`; CLI `eidovra brush delete`.

Strokes are self-contained (ADR-0452). When `settings.brush.source` is `Library`, the boundary copies the
brush's current `BrushBody` into `StrokeInput.brush_body` (`stroke-model.md` §2). The core applies that
body and never reads the library, so deleting a brush does not change any stored stroke, and a replay
that does not contain the brush still reproduces the stroke bit for bit.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brushes(Project), Brush)` | `err:brush.not_found` | `AC-ASE-045.2` |
| 2 | `true` | `ok(brush.removed_library_state(State, Brush), unit, [])` | `REQ-ASE-045`, `AC-ASE-045.4` |

`brush.removed_library_state` removes the brush and, in the same transition, resets every `ToolSettings.brush` that names it to the default `BrushChoice` (`colour.md` section 4). The result is `unit` (the `()` of the Result field). The reset of the settings is session state and is not in the undo entry.

### cmd:brush.set_active — Set the active brush for a tool

- **Satisfies:** REQ-ASE-045, REQ-ASE-037
- **Gating:** REQ-ASE-024, REQ-ASE-037, REQ-ASE-045
- **Effects:** none
- **Limits:** limit.brush_dim_min, limit.brush_dim_max
- **Payload:** `{ tool: ToolId, brush: BrushSource, pattern_alignment: PatternAlignment }`
- **Result:** the stored `BrushChoice` of the tool.
- **Errors:** err:brush.not_found, err:tool.invalid_combination (brush set on a tool without a brush: Eyedropper, Hand, Zoom, Move, PaintBucket, Gradient, and the selection and slice tools), err:tool.setting_out_of_range (diameter outside 1..=256, or a non-finite angle)
- **Validation:** `set_active` validates the `BrushChoice` by the same rules as `cmd:tool.set_settings` (colour.md §3 rule 5, §6), and returns the same codes for the same conditions. The library id is checked against the library, and the brush's diameter or angle, when built-in, against §2.
- **Undo:** Not undoable (session state).
- **Surfaces:** Brush panel selection; MCP tool `brush.set_active`; CLI `eidovra brush set-active`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Brush == Library(B) and \+ map.has(brushes(project(State)), B)` | `err:brush.not_found` | `AC-ASE-045.2` |
| 2 | `tool.takes_no_brush(Tool)` | `err:tool.invalid_combination` | `REQ-ASE-037` |
| 3 | `Brush == BuiltIn(B) and (diameter(B) < limit.brush_dim_min or diameter(B) > limit.brush_dim_max or \+ float.is_finite(angle(B)))` | `err:tool.setting_out_of_range` | `AC-ASE-024.1` |
| 4 | `true` | `ok(tool.brush_set_state(State, Tool, Brush, PatternAlignment), tool.stored_choice(State, Tool), [])` | `REQ-ASE-045`, `REQ-ASE-037` |

The rows follow the Errors field and the validation sentence: the library id is checked first, then the tool that cannot take a brush (the stroke tools of `colour.md` section 3 use a brush; `tool.takes_no_brush` is the other tools), then the diameter and angle of a built-in brush against section 2. The result is the stored `BrushChoice` of the tool. Session state, no effect.

### type:BrushQuery — Payload enum of the `brush` namespace

- **Owner:** ASE

One variant per `qry:brush.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BrushQuery {
    List { project: Id<Project> },
    Get { brush: Id<Brush> },
    Slots {},
}
```

### qry:brush.list — List library brushes

- **Satisfies:** REQ-ASE-045
- **Gating:** REQ-ASE-045
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`
- **Result:** `Vec<BrushSummary>` (type:BrushSummary, §2), sorted by `id` (ordered map order).
- **Errors:** err:project.not_found (owned by PER, `persistence/errors.md`: no project has the id)
- **Surfaces:** Brush panel list; MCP tool `brush.list`; CLI `eidovra brush list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ASE-045` |
| 2 | `true` | `ok(brush.summaries(State, Project))` | `REQ-ASE-045` |

The result is the `BrushSummary` list of the project, sorted by id.

### qry:brush.get — Read one library brush

- **Satisfies:** REQ-ASE-045
- **Gating:** REQ-ASE-045
- **Limits:** none
- **Parameters:** `{ brush: Id<Brush> }`
- **Result:** `Brush`
- **Errors:** err:brush.not_found
- **Surfaces:** Brush panel detail; MCP tool `brush.get`; CLI `eidovra brush get`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brushes(project(State)), Brush)` | `err:brush.not_found` | `AC-ASE-045.2` |
| 2 | `true` | `ok(brush.of(State, Brush))` | `REQ-ASE-045` |

The result is the library `Brush` with the id.

## 5. Library rules

- Brush ids are authored ids (contracts.md §6.2).
- The library holds at most 1,000 brushes; the 1,001st creation returns err:brush.library_full.
- `BrushName` is unique within the project (case-sensitive comparison of the scalar values).
  A duplicate returns err:brush.name_conflict.
- Brush bodies are immutable after creation except through `cmd:brush.recolour`.

## 6. Invariants

#### INV-ASE-007 — Brush geometry is valid

- **Statement:** Every `Brush` has `1 ≤ width, height ≤ 256`, `width × height ≤ 65,536`, `anchor` inside its bounds, and `alpha` or `pixels` of exactly `width × height` elements.
- **Verification:** property

```formal
statement := all(S, silhouette,
        holds(limit.brush_dim_min =< width(S) and width(S) =< limit.brush_dim_max
              and limit.brush_dim_min =< height(S) and height(S) =< limit.brush_dim_max
              and width(S) * height(S) =< 65536
              and fst(anchor(S)) < width(S) and snd(anchor(S)) < height(S)
              and array.len(alpha(S)) == width(S) * height(S)))
    & all(I, brush_image,
        holds(limit.brush_dim_min =< width(I) and width(I) =< limit.brush_dim_max
              and limit.brush_dim_min =< height(I) and height(I) =< limit.brush_dim_max
              and width(I) * height(I) =< 65536
              and fst(anchor(I)) < width(I) and snd(anchor(I)) < height(I)
              and pixel_buffer.area(pixels(I)) == width(I) * height(I))).
evidence := [universal, universal].
```

## 7. Acceptance criteria

### REQ-ASE-023 — Built-in brush shapes

- **Statement:** The Round, Square and Line brushes produce exactly the masks of §3.1 to §3.3.
- **Priority:** must

#### AC-ASE-023.1 — Mask definitions

- **Criterion:** For every diameter `d` in `1..=256`, the Round mask equals the §3.1 set and the Square mask at angle 0 equals the §3.2 set, and the Square mask at 90° equals the Square mask at 0°; Round masks for odd `d` are symmetric under `i ↦ −i` and `j ↦ −j`; for even `d` the window of §3.1 is asymmetric, and the test compares each mask with its set definition instead. Zero mismatches over all 256 diameters.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, u16,
        holds(limit.brush_dim_min =< D and D =< limit.brush_dim_max)
        => ((holds(brush.mask(Round(), D, 0.0) == brush.mask_set(Round(), D, 0.0)))
            & (holds(brush.mask(Square(), D, 0.0) == brush.mask_set(Square(), D, 0.0)))
            & (holds(brush.mask(Square(), D, math.pi / 2.0) == brush.mask(Square(), D, 0.0)))
            & (holds(D rem 2 == 1) => holds(brush.mask_symmetric(brush.mask(Round(), D, 0.0)))))).
evidence := exhaustive.
```

#### AC-ASE-023.2 — Line masks

- **Criterion:** For each `d` in `1..=256` and 360 angles `θ = k·π/180`, the Line mask equals the §3.3 Bresenham set. Zero mismatches.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, u16, all(K, u16,
        (holds(limit.brush_dim_min =< D and D =< limit.brush_dim_max and K < 360)
         => holds(brush.mask(Line(), D, f64.of_int(K) * math.pi / 180.0) == brush.mask_set(Line(), D, f64.of_int(K) * math.pi / 180.0))))).
evidence := exhaustive.
```

### REQ-ASE-024 — Brush size and angle

- **Statement:** Diameter and angle are stored as §2 defines, validated, and normalised by §3.4 before any mask is computed.
- **Priority:** must

#### AC-ASE-024.1 — Size and angle validation

- **Criterion:** Diameter 0 and 257 are rejected with err:draw.invalid_settings in a drawing payload (`stroke-model.md` §6) and with err:tool.setting_out_of_range in `tool.set_settings` and `brush.set_active`. Angles NaN and ±∞ are rejected in the same way. For 10,000 random finite angles, the normalised value is in `[0, π)` and `θ'` and `θ' + π` produce the same mask. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_brush_entry_case,
        holds(array.all([0, 257], D =>
                cmd:draw.stroke(stroke.with_settings(input(K), tool_settings.with_brush(settings(input(K)), BrushChoice(BuiltIn(BuiltInBrush(shape(K), D, 0.0)), alignment(K)))), replica(K), state(K)) == Err("draw.invalid_settings")
                and cmd:tool.set_settings(project(K), tool_settings.with_brush(settings(K), BrushChoice(BuiltIn(BuiltInBrush(shape(K), D, 0.0)), alignment(K))), state(K)) == Err("tool.setting_out_of_range")
                and cmd:brush.set_active(tool(K), BuiltIn(BuiltInBrush(shape(K), D, 0.0)), alignment(K), state(K)) == Err("tool.setting_out_of_range"))
              and array.all([f64.nan(), f64.pos_inf(), f64.neg_inf()], A =>
                cmd:draw.stroke(stroke.with_settings(input(K), tool_settings.with_brush(settings(input(K)), BrushChoice(BuiltIn(BuiltInBrush(shape(K), limit.brush_dim_min, A)), alignment(K)))), replica(K), state(K)) == Err("draw.invalid_settings")
                and cmd:tool.set_settings(project(K), tool_settings.with_brush(settings(K), BrushChoice(BuiltIn(BuiltInBrush(shape(K), limit.brush_dim_min, A)), alignment(K))), state(K)) == Err("tool.setting_out_of_range")
                and cmd:brush.set_active(tool(K), BuiltIn(BuiltInBrush(shape(K), limit.brush_dim_min, A)), alignment(K), state(K)) == Err("tool.setting_out_of_range"))))
    & all(B, built_in_brush,
        holds(0.0 =< brush.normalised_angle(angle(B)) and brush.normalised_angle(angle(B)) < math.pi
              and brush.mask(shape(B), diameter(B), brush.normalised_angle(angle(B))) == brush.mask(shape(B), diameter(B), brush.normalised_angle(angle(B)) + math.pi))).
evidence := [universal, sampled(gen.BrushAngleCase, 10000)].
```

### REQ-ASE-025 — Custom brushes from a selection

- **Statement:** A custom brush is created from the pixels of a rectangle of a cel by the rules of §4.
- **Priority:** must

#### AC-ASE-025.1 — Creation rules

- **Criterion:** For 1,000 random areas (`BrushArea::Rect` rectangles over random cels), the created brush's `width`, `height`, `anchor`, `origin` and content equal the §4 rules; `cut = true` leaves the source cels with the intersection cleared. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K))))
        => ((holds(body(brush.of(cmd.after(state(K), command(K)), brush.created_id(state(K)))) == brush.rule_body(state(K), command(K))))
            & (holds(brush.is_cut(command(K)))
                => holds(brush.cel_image(cmd.after(state(K), command(K)), command(K)) == brush.cleared_image(state(K), command(K)))))).
evidence := sampled(gen.BrushCreate, 1000).
```

#### AC-ASE-025.3 — Mask areas and invalid names

- **Criterion:** For 1,000 random selection masks over random cels, the created Silhouette has `alpha` equal to the cel alpha inside the mask and 0 outside it, and `cut = true` clears exactly the mask pixels. For 1,000 random names containing an empty string, a control character or more than 64 scalar values, the command returns err:brush.invalid_name. Zero differences and zero acceptances.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K))))
        => ((holds(body(brush.of(cmd.after(state(K), command(K)), brush.created_id(state(K)))) == brush.rule_body(state(K), command(K))))
            & (holds(brush.is_cut(command(K)))
                => holds(brush.cel_image(cmd.after(state(K), command(K)), command(K)) == brush.cleared_image(state(K), command(K))))))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("brush.invalid_name"))).
evidence := [sampled(gen.BrushMaskCase, 1000), sampled(gen.BadBrushName, 1000)].
```

#### AC-ASE-025.2 — Creation errors

- **Criterion:** A fully transparent rectangle returns err:brush.source_empty; a 257-wide rectangle returns err:brush.too_large; an 1,001st brush returns err:brush.library_full; a duplicate name returns err:brush.name_conflict. Zero exceptions in 100 trials each.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("brush.source_empty")))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("brush.too_large")))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("brush.library_full")))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("brush.name_conflict"))).
evidence := [sampled(gen.TransparentRectCase, 100), sampled(gen.WideRectCase, 100), sampled(gen.FullLibraryCase, 100), sampled(gen.DuplicateNameCase, 100)].
```

#### AC-ASE-025.4 — Source colour modes

- **Criterion:** For 1,000 random cels in each of the three colour modes (RGBA, Grayscale, Indexed with random palettes and a random transparent index), a Pattern brush created from a random rectangle has `pixels` equal to the RAS conversion of the intersection (`gray_to_rgba` for Grayscale, `indexed_to_rgba` for Indexed; a pixel of the transparent index has alpha 0), and a Silhouette brush has `alpha` equal to the alpha of that converted content; an Indexed cel whose intersection holds only the transparent index returns err:brush.source_empty. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K))))
        => holds(body(brush.of(cmd.after(state(K), command(K)), brush.created_id(state(K)))) == brush.rule_body(state(K), command(K))))
    & all(K, ase_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K))))
        => holds(body(brush.of(cmd.after(state(K), command(K)), brush.created_id(state(K)))) == brush.rule_body(state(K), command(K))))
    & all(K, ase_command_case,
        (holds(result.is_ok(cmd.apply(state(K), command(K))))
         => holds(body(brush.of(cmd.after(state(K), command(K)), brush.created_id(state(K)))) == brush.rule_body(state(K), command(K))))
        & (holds(brush.only_transparent_index(state(K), command(K)))
           => holds(cmd.apply(state(K), command(K)) == Err("brush.source_empty")))).
evidence := [sampled(gen.BrushSourceCase(Rgba()), 1000), sampled(gen.BrushSourceCase(Grayscale()), 1000), sampled(gen.BrushSourceCase(Indexed()), 1000)].
```

#### AC-ASE-025.5 — Locked layers

- **Criterion:** For 500 random cels on a locked image layer, `cmd:brush.create_custom` with `cut = false` creates the brush and leaves the cel unchanged, and with `cut = true` returns err:draw.layer_locked and changes neither the library nor the cel. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        (holds((\+ brush.is_cut(command(K))))
         => (holds(result.is_ok(cmd.apply(state(K), command(K))))
             & holds(brush.cel_image(cmd.after(state(K), command(K)), command(K)) == brush.cel_image(state(K), command(K)))))
        & (holds(brush.is_cut(command(K)))
           => (holds(cmd.apply(state(K), command(K)) == Err("draw.layer_locked"))
               & holds(cmd.after(state(K), command(K)) == state(K))))).
evidence := sampled(gen.LockedLayerCase, 500).
```

### REQ-ASE-026 — Pattern alignment

- **Statement:** Pattern brushes use the alignment offsets of §3.7.
- **Priority:** must

#### AC-ASE-026.1 — Alignment offsets

- **Criterion:** For a 3×2 pattern and 1,000 random stroke paths that cross the window of the first stamp, each painted pixel's pattern cell equals the §3.7 formula for the alignment. For `Source`, the cell of canvas pixel `(px, py)` equals `((px − ox) mod 3, (py − oy) mod 2)` with `(ox, oy)` the brush origin; for `PaintBrush`, the cell equals `(px − (c.x − anchor.x), py − (c.y − anchor.y))` for the stamp `c` that covers the pixel. The covered region equals the union of the stamp boxes for every alignment. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_pattern_stroke_case,
        all(A, pattern_alignment,
            holds(brush.pattern_cells(K, A) == brush.pattern_cells_by_rule(K, A))
            & holds(brush.covered_pixels(K, A) == brush.stamp_box_union(K, A)))).
evidence := sampled(gen.PatternStrokeCase, 1000).
```

#### AC-ASE-026.2 — Silhouette and Pattern source values under Pencil

- **Criterion:** For 1,000 random Pencil strokes with a Silhouette body, the output with `colour = c1` and the output with `colour = c2` are identical for any two colours `c1`, `c2`, and both equal the output of the same payload with `colour` set to the body's `tint`. For 1,000 random Pencil strokes with a Pattern body and two different `colour` values, the output is identical. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_stroke_colour_case,
        holds(qry:draw.preview(input(K), state(K)) == qry:draw.preview(draw.with_colour(input(K), second(K)), state(K))
              and qry:draw.preview(input(K), state(K)) == qry:draw.preview(draw.with_colour(input(K), Rgba(brush.silhouette_tint(option.value(brush_body(input(K)))))), state(K))))
    & all(K, ase_stroke_colour_case,
        holds(qry:draw.preview(draw.with_colour(input(K), first(K)), state(K)) == qry:draw.preview(draw.with_colour(input(K), second(K)), state(K)))).
evidence := [sampled(gen.PencilSilhouetteStroke, 1000), sampled(gen.PencilPatternStroke, 1000)].
```

#### AC-ASE-026.3 — Silhouette under Shading

- **Criterion:** For 1,000 random Shading strokes (`ink-modes.md` §4) with a Silhouette body, the output is identical for any two `colour` values and for any two `tint` values of the body, and equals the output of the same payload with `button` and the shade ramp unchanged. The tint is never read by the Shading ink. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_shading_colour_case,
        holds(qry:draw.preview(input(K), state(K)) == qry:draw.preview(draw.with_colour(input(K), second(K)), state(K))
              and qry:draw.preview(input(K), state(K)) == qry:draw.preview(draw.with_tint(input(K), Rgba(tint(K))), state(K)))).
evidence := sampled(gen.ShadingSilhouetteStroke, 1000).
```

### REQ-ASE-045 — Library undo and active-brush separation

- **Statement:** Library changes are undoable; `set_active` changes only session state.
- **Priority:** must

#### AC-ASE-045.1 — Undo of library commands

- **Criterion:** For 500 random sequences of create, recolour and delete, undoing every step restores the empty library, and redoing every step restores the final library; the library snapshots are bit-identical. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, brush_library_command_sequences([create_custom, recolour, delete]))].
forward := [undo_every_step].
backward := [redo_every_step].
expect := [library_after_undo == empty_library(), library_after_redo == final_library(), bytes_equal(snapshot_after_undo_redo, snapshot_final)].
```

#### AC-ASE-045.2 — Unknown brush id

- **Criterion:** `brush.delete`, `brush.recolour`, `brush.get` and `brush.set_active` with a brush id that is not in the library return err:brush.not_found and change no state, for 1,000 random ids. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_unknown_brush_case,
        holds((\+ map.has(brushes(project(K)), brush(K))))
        => ((holds(cmd:brush.delete(project(K), brush(K), state(K)) == Err("brush.not_found")))
            & (holds(cmd:brush.recolour(project(K), brush(K), tint(K), state(K)) == Err("brush.not_found")))
            & (holds(qry:brush.get(brush(K), state(K)) == Err("brush.not_found")))
            & (holds(cmd:brush.set_active(tool(K), Library(brush(K)), alignment(K), state(K)) == Err("brush.not_found"))))).
evidence := sampled(gen.UnknownBrushCase, 1000).
```

#### AC-ASE-045.4 — Delete resets the settings that name the brush

- **Criterion:** For 500 random sessions in which a random subset of the tool settings names a library brush, `cmd:brush.delete` of that brush removes it and sets every `ToolSettings.brush` that named it to the default `BrushChoice` of `colour.md` §4, leaves every other setting field and every setting that names another brush unchanged, and is never refused for that reason. After `undo` the brush is back in the library and the settings are still the defaults. `qry:tool.list` after the delete names no missing brush. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_brush_delete_case,
        all(S2, app_state,
            holds(S2 == cmd.next(cmd:brush.delete(project(K), brush(K), state(K))))
            => (holds(result.is_ok(cmd:brush.delete(project(K), brush(K), state(K))))
                & holds((\+ tool.project_has_brush(brush(K), map.get(projects(project(S2)), project(K)))))
                & all(T, tool_id,
                    holds(map.get(tool_settings(session(S2)), T)
                          == ( brush_source(map.get(tool_settings(session(state(K))), T)) == Library(brush(K))
                               -> tool_settings.with_brush(map.get(tool_settings(session(state(K))), T), brush(tool_settings.default(T)))
                               ; map.get(tool_settings(session(state(K))), T) )))
                & all(T, tool_id,
                    holds((\+ tool.library_brush_missing(S2, project(K), brush_source(map.get(tool_settings(session(S2)), T))))))
                & all(S3, app_state,
                    holds(S3 == history.undone_state(S2, actor(K), document(K)))
                    => (holds(tool.project_has_brush(brush(K), map.get(projects(project(S3)), project(K))))
                        & all(T, tool_id,
                            holds(map.get(tool_settings(session(S3)), T) == map.get(tool_settings(session(S2)), T)))))))).
evidence := sampled(gen.BrushDeleteSession, 500).
```

#### AC-ASE-045.5 — The brush name field is annotated as user-authored text

- **Criterion:** The generated registry (`traceability/registry.json`) lists the field `0` under the key `user_authored` of `type:BrushName` (`data-model/annotations.md` section 2), and lists no other field of a type defined in `editor/pixel-editor/brushes.md`, `colour.md` or `editor/pixel-editor/tools/` under that key. Zero differences.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, str,
        holds(registry.user_authored(T) == ( T == "type:BrushName" -> ["0"] ; [] ))).
evidence := static("traceability/registry.json").
```

#### AC-ASE-045.3 — Recolour of a Pattern

- **Criterion:** `cmd:brush.recolour` on a Pattern brush returns err:brush.not_silhouette for 1,000 random Pattern brushes and tints; the library is unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_pattern_recolour_case,
        holds(cmd:brush.recolour(project(K), brush(K), tint(K), state(K)) == Err("brush.not_silhouette")
              and cmd.after(state(K), Recolour(project(K), brush(K), tint(K))) == state(K))).
evidence := sampled(gen.PatternRecolourCase, 1000).
```

## 8. Testing requirements

### TEST-ASE-017 — Verification of AC-ASE-023.1, AC-ASE-023.2

- **Verifies:** AC-ASE-023.1, AC-ASE-023.2
- **Method:** exhaustive mask comparison.

### TEST-ASE-018 — Verification of AC-ASE-024.1

- **Verifies:** AC-ASE-024.1
- **Method:** unit tests and property test.

### TEST-ASE-019 — Verification of AC-ASE-025.1, AC-ASE-025.3, AC-ASE-025.4, INV-ASE-007

- **Verifies:** AC-ASE-025.1, AC-ASE-025.3, AC-ASE-025.4, INV-ASE-007
- **Method:** property test, including mask areas, invalid names and the three source colour modes.

### TEST-ASE-020 — Verification of AC-ASE-025.2, AC-ASE-025.5

- **Verifies:** AC-ASE-025.2, AC-ASE-025.5
- **Method:** unit tests.

### TEST-ASE-021 — Verification of AC-ASE-026.1, AC-ASE-026.2, AC-ASE-026.3

- **Verifies:** AC-ASE-026.1, AC-ASE-026.2, AC-ASE-026.3
- **Method:** property test.

### TEST-ASE-022 — Verification of AC-ASE-045.1, AC-ASE-045.2, AC-ASE-045.3, AC-ASE-045.4, AC-ASE-045.5

- **Verifies:** AC-ASE-045.1, AC-ASE-045.2, AC-ASE-045.3, AC-ASE-045.4, AC-ASE-045.5
- **Method:** round-trip sequence tests; unit tests of the unknown-id and Pattern-recolour errors; property test of the delete reset; a static-analysis test that reads the registry key `user_authored` and compares it with the expected single field `BrushName.0` (the test fails if the attribute is removed or added to another part A field).


## 9. Platform, security and resource notes

- Brush bodies are bounded by INV-ASE-007 (at most 65,536 cells, 64 KiB of alpha or 256 KiB of RGBA).
- Brush names are plain strings; they never name a path and are never executed.
- No platform difference: masks and alignment are integer or `f64` arithmetic under contracts.md §10.

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:AseBrushEntryCase

- **Owner:** ASE

```rust
/// A drawing payload, a tool settings value and a brush choice, with the session state they are applied to (AC-ASE-024.1).
pub struct AseBrushEntryCase {
    pub input: StrokeInput,
    pub project: Id<Project>,
    pub replica: ReplicaId,
    pub settings: ToolSettings,
    pub shape: BuiltInShape,
    pub alignment: PatternAlignment,
    pub state: AppState,
    pub tool: ToolId,
}
```

### type:AseBrushDeleteCase

- **Owner:** ASE

```rust
/// A library brush of a project and the session state that deletes it (AC-ASE-045.4).
pub struct AseBrushDeleteCase {
    pub actor: ActorId,
    pub brush: Id<Brush>,
    pub document: Id<Document>,
    pub project: Id<Project>,
    pub state: AppState,
}
```

### type:AsePatternStrokeCase

- **Owner:** ASE

```rust
/// A stroke whose brush body is a Pattern, with its session state (AC-ASE-026.1).
pub struct AsePatternStrokeCase {
    pub input: StrokeInput,
    pub state: AppState,
}
```

### type:AseStrokeColourCase

- **Owner:** ASE

```rust
/// A stroke and two session colours (AC-ASE-026.2).
pub struct AseStrokeColourCase {
    pub first: PixelValue,
    pub input: StrokeInput,
    pub second: PixelValue,
    pub state: AppState,
}
```

### type:AseShadingColourCase

- **Owner:** ASE

```rust
/// A Shading stroke, a second session colour and a tint (AC-ASE-026.3).
pub struct AseShadingColourCase {
    pub input: StrokeInput,
    pub second: PixelValue,
    pub state: AppState,
    pub tint: Rgba8,
}
```

### type:AseUnknownBrushCase

- **Owner:** ASE

```rust
/// A brush id the library of the project may not hold (AC-ASE-045.1).
pub struct AseUnknownBrushCase {
    pub alignment: PatternAlignment,
    pub brush: Id<Brush>,
    pub project: Id<Project>,
    pub state: AppState,
    pub tint: Rgba8,
    pub tool: ToolId,
}
```

### type:AsePatternRecolourCase

- **Owner:** ASE

```rust
/// A Pattern brush of a library and a tint (AC-ASE-045.3).
pub struct AsePatternRecolourCase {
    pub brush: Id<Brush>,
    pub project: Id<Project>,
    pub state: AppState,
    pub tint: Rgba8,
}
```
