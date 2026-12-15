# FX: baking, manual corrections, palette reconciliation, persistence and export loss

Owner: EDIT. Identifiers: REQ-EDIT-160 to REQ-EDIT-164, TEST-EDIT-160 to TEST-EDIT-164, INV-EDIT-160 to INV-EDIT-162. Decisions: ADR-1358, ADR-1359. Namespace `fx`. This file completes the family of `fx-model.md`; the generated-asset bake of `bake.md` (REQ-EDIT-019 to REQ-EDIT-022) is a different operation and is not repeated: `cmd:bake.*` materialises generated geometry, `cmd:fx.bake` rasterises layer-level non-destructive content. Pixel overrides of generated bindings stay with `cmd:override.pixel_paint`.

**Shared model (WG-6849 integration, ADR-1513).** A correction cel of this file is a correction of `architecture/derived-content.md` §6 with `target_stage` `Stack` or `Constrain`; its basis hash is the entry's `base_region_hash`, drift is the `Applied(Drifted)` state and a re-bake follows §6.5. This file keeps the effect-specific parts: what an effect bake rasterizes, palette reconciliation and the export loss of `qry:fx.export_loss`.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.fx_bake_frames_max` | `4096` | frames of one bake | `REQ-EDIT-160` |
| `limit.fx_correction_tiles_per_frame_max` | `4096` | tiles of one correction cel | `REQ-EDIT-161` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-160 | Explicit baking and rasterisation of non-destructive content |
| Requirement | REQ-EDIT-161 | Manual pixel corrections that survive source changes |
| Requirement | REQ-EDIT-162 | Palette changes reconcile every colour reference of the non-destructive state |
| Requirement | REQ-EDIT-163 | Persistence and migration of the non-destructive state |
| Requirement | REQ-EDIT-164 | Loss on export is reported |
| Invariant | INV-EDIT-160 | A bake is exact |
| Invariant | INV-EDIT-161 | A correction is never discarded by a source change |
| Invariant | INV-EDIT-162 | No palette command leaves a dangling colour reference |
| Command | `cmd:fx.bake`, `cmd:fx.correction_paint`, `cmd:fx.correction_clear`, `cmd:fx.correction_resolve` | §4 |
| Query | `qry:fx.bake_plan`, `qry:fx.correction_drift`, `qry:fx.export_loss` | §5 |

## 2. Bake

1. `cmd:fx.bake` evaluates a layer (`fx-model.md` §3, steps 1 to 6, and the clip of step 7 when `include_clip` is true) at each baked frame, with the parameter values the animation system supplies for that frame (`anim.fx_overrides`, request row 6), and writes the result as the cels of an Image layer.
2. `scope`: `Layer` rasterises the layer with its whole state (for a Vector, Text, Clone, Smart, Group or Image layer); `Stack` bakes only the modifier stack, transform and crop of an Image layer and keeps its mask, clip and corrections as they are; `IntoBelow` is for an Adjustment layer: it applies the adjustment to the evaluated output of the layers below it in its parent (or to the one layer below when `clip_to_below`) by writing their cels, then removes the adjustment layer.
3. `into`: `NewLayer { placement, hide_source }` creates a new Image layer with the baked cels and keeps the source layer unchanged (hidden when `hide_source`): this is the non-destructive form. `InPlace` replaces the layer's content by the baked cels, changes its kind to Image and clears its `FxLayerState`: it discards the vector document, the text, the smart reference, the stack and the corrections, so it is guarded by `confirm_lose` (derived-content.md section 6.7), and `IntoBelow` is always in place and always guarded.
4. **Exactness (INV-EDIT-160).** For every baked frame, the composite of the baked layer at that frame equals the composite of the source layer at that frame (the pixels that layer contributes to `raster/compositing.md` §8.4 are equal), for each of its frames. The command computes the evaluation hash before and after and refuses with `err:fx.bake_inexact` (changing nothing) if they differ; `qry:fx.bake_plan` runs the same check without writing.
5. **Frames.** `FrameSel` is `Active`, `All`, or `Range { first, last }`; `All` creates one cel per frame of the sprite, with linked cels preserved where consecutive evaluated buffers are equal (so a still layer bakes to one linked cel). A bake of more than `limit.fx_bake_frames_max` frames is `err:fx.bake_too_many_frames`.
6. **Indexed.** The baked cels hold indices of the sprite palette (INV-EDIT-103); `Coverage` edges are refused before baking (`err:vector.edge_needs_rgba`).
7. **Derived layers.** A derived layer (`LayerFlags.derived`, generated binding) is baked with `cmd:bake.raster_detach` (`bake.md` §6), not with this command (`err:fx.use_bake_detach`).

## 3. Manual corrections

A **correction** is a sparse pixel patch over the evaluated output of a layer at one frame. It exists so that an artist can fix a pixel of a clone, a smart object, a vector shape, a procedural result or a transformed layer without baking, and so that the fix is still there after the source changes.

### type:CorrectionCel

- **Owner:** EDIT

```rust
pub struct CorrectionCel {
    pub pixels: PixelBuffer,                 // the sprite's colour mode; layer output space (below)
    pub coverage: RasterMask,                // the pixels that are corrections; Clear covers a pixel and makes it transparent
    pub basis: OrdMap<TileCoord, ContentHash>, // hash of the evaluated pre-correction tile at the time the correction was last accepted
}
```

1. **Space.** Coordinates are in layer output space: the space after the transform's flips, scale and rotation and before its translation (`fx-transform.md` §3 rule 1), so moving the layer drags its corrections along, and changing its scale or rotation leaves them on the same output pixels (and reports drift).
2. **Painting.** With the draw target "Corrections" the viewport sends one `cmd:fx.correction_paint` per stroke (the pixels of the stroke, computed by the draw functions as for any stroke, are the `PixelPatch` of `bake.md`/`overrides-commands.md`; `PixelMode` `Replace` writes, `Clear` makes transparent). Merging with an existing patch is the pixel merge of `overrides-commands.md` (union of coverage, per-pixel last value).
3. **Application.** Evaluation step 5 (`fx-model.md` §3): under `coverage`, the output pixel is the correction pixel; elsewhere the evaluated pixel. Corrections come before the mask, the clip, the layer opacity and the blend mode, so a mask or a clip hides a correction exactly as it hides the pixel it replaces.
4. **Survival (INV-EDIT-161).** No change of the source, the stack, the transform, the crop, the clone source, the smart content or the vector or text document removes or moves a correction. After a change, each correction tile whose recorded `basis` differs from the new evaluated pre-correction tile is a **drift**: the correction still applies unchanged, and `qry:fx.correction_drift` lists the tile with `old_basis`, `new_basis` and a side-by-side preview. The only operations that remove a correction are `cmd:fx.correction_clear`, `cmd:fx.correction_resolve` with `Discard`, `cmd:fx.bake` `InPlace` (which writes it into pixels) and `cmd:layer.delete`.
5. **Resolving.** `Keep` records the new basis (the user accepted the correction over the new source: `basis` updated); `Discard` removes the drifted tiles' coverage; `KeepAndBake` writes the correction into a new Image layer above (`fx.bake` `NewLayer` of just the correction) and removes it from the layer. A command that touches a drifted tile without resolving it never silently re-bases it.
6. **Where it does not apply.** A layer with `LayerFlags.derived` refuses corrections (`err:fx.use_override`, details `command = "cmd:override.pixel_paint"`): generated bindings own their manual edits in the override system of `index.md`.
7. **Palette.** Correction pixels in an indexed sprite are indices and follow palette reconciliation (§6).

## 4. Commands

### cmd:fx.bake — Bake a layer to pixels

- **Satisfies:** REQ-EDIT-160
- **Payload:** `FxBake { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, scope: BakeScope, into: BakeInto, frames: FrameSel, include_clip: bool, confirm_lose: u32 }`; `BakeScope` is `Layer`, `Stack` or `IntoBelow`; `BakeInto` is `NewLayer { placement: LayerPlacement, hide_source: bool }` or `InPlace`.
- **Result:** `BakeReceipt { layer: Id<Layer>, frames: u32, cels: u32, linked_cels: u32 }`.
- **Errors:** err:layer.not_found, err:frame.not_found, err:destructive.confirm_mismatch, err:fx.bake_inexact, err:fx.bake_too_many_frames, err:fx.use_bake_detach, err:fx.scope_not_applicable, err:layer.invalid_placement, err:layer.limit_exceeded, err:vector.edge_needs_rgba, err:fx.eval_area_exceeded, err:validate.id_exhausted
- **Undo:** One entry holding the replaced state and the removed cels (tiles shared); one undo step restores the removed content: the layer's whole `FxLayerState` and content.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when `into` is `InPlace` or `scope` is `IntoBelow`; removes the layer's effect stack and cels; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:menu.layer.rasterize`, `ui:panel.fx_stack` "Bake", the context menu of `ui:panel.layer_hierarchy`; MCP `fx_bake`; CLI `eidovra fx bake`.

Rules: `InPlace` or `IntoBelow` with a `confirm_lose` that differs from the dry-run count is `err:destructive.confirm_mismatch`, the count being the cels the in-place form replaces plus the `drops` of `qry:fx.bake_plan`; `Stack` on a layer whose kind is not Image is `err:fx.scope_not_applicable`, and so is `IntoBelow` on a layer that is not an Adjustment layer; a derived layer is `err:fx.use_bake_detach`; the frame count is checked before any evaluation; the exactness check is the last step.

### cmd:fx.correction_paint — Paint a correction

- **Satisfies:** REQ-EDIT-161
- **Payload:** `FxCorrectionPaint { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, patch: PixelPatch }`
- **Result:** `CorrectionReceipt { layer: Id<Layer>, frame: Id<Frame>, tiles: u32 }`.
- **Errors:** err:layer.not_found, err:frame.not_found, err:fx.use_override, err:fx.correction_limit, err:fx.invalid_param
- **Undo:** One entry.
- **Surfaces:** the draw tools with the draw target "Corrections" (`ui:panel.fx_corrections` target switch); MCP `fx_correction_paint`; CLI `eidovra fx correct`.

### cmd:fx.correction_clear — Remove corrections

- **Satisfies:** REQ-EDIT-161
- **Payload:** `FxCorrectionClear { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frames: FrameSel, rect: Option<RasterRect>, confirm_lose: u32 }`
- **Result:** `CorrectionReceipt`.
- **Errors:** err:layer.not_found, err:frame.not_found, err:destructive.confirm_mismatch
- **Undo:** One entry; one undo step restores the removed content: the corrections.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the correction entries in the frames and rectangle; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.fx_corrections` "Clear"; MCP `fx_correction_clear`; CLI `eidovra fx correct-clear`.

Rules: `confirm_lose` is the number of corrected pixels in the frames and rectangle that the dry run reports; any other value is `err:destructive.confirm_mismatch`.

### cmd:fx.correction_resolve — Resolve a drifted correction

- **Satisfies:** REQ-EDIT-161
- **Payload:** `FxCorrectionResolve { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, tiles: Vec<TileCoord>, resolution: DriftResolution, confirm_lose: u32 }`; `DriftResolution` is `Keep`, `Discard` or `KeepAndBake { placement: LayerPlacement }`.
- **Result:** `CorrectionReceipt`.
- **Errors:** err:layer.not_found, err:frame.not_found, err:fx.no_drift, err:layer.invalid_placement, err:layer.limit_exceeded, err:validate.id_exhausted, err:destructive.confirm_mismatch
- **Undo:** One entry; one undo step restores the removed content: the correction entries of the drifted tiles (with `Discard`).
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when resolution is `Discard`; removes the correction entries of the drifted tiles; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.fx_corrections` row actions Keep, Discard, Keep and bake; MCP `fx_correction_resolve`; CLI `eidovra fx correct-resolve`.

## 5. Queries

### qry:fx.bake_plan — Dry run of a bake

- **Satisfies:** REQ-EDIT-160
- **Parameters:** the payload of `cmd:fx.bake` (as `FxBake`).
- **Result:** `BakePlanFx { frames: u32, cels: u32, linked_cels: u32, exact: bool, drops: Vec<BakeDrop> }`; `BakeDrop` is `VectorDoc`, `Text`, `SmartReference`, `Stack`, `Mask`, `Corrections` (what an `InPlace` bake discards).
- **Errors:** err:layer.not_found, err:fx.bake_too_many_frames, err:fx.use_bake_detach, err:fx.scope_not_applicable

### qry:fx.correction_drift — List drifted corrections

- **Satisfies:** REQ-EDIT-161
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Option<Id<Layer>> }`
- **Result:** `Vec<DriftRow { layer: Id<Layer>, frame: Id<Frame>, tile: TileCoord, old_basis: ContentHash, new_basis: ContentHash, corrected_pixels: u32 }>` ordered by layer, frame, tile.
- **Errors:** err:layer.not_found

### qry:fx.export_loss — What an export format cannot keep

- **Satisfies:** REQ-EDIT-164
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, format: ExportFormatId }`
- **Result:** `Vec<LossRecord { layer: Id<Layer>, what: LossKind, how: LossHandling }>`; `LossKind` is `ModifierStack`, `Mask`, `Clip`, `Transform`, `Crop`, `Corrections`, `VectorContent`, `TextContent`, `SmartContent`, `CloneLink`, `AdjustmentLayer`, `ShadowOutsideCanvas`; `LossHandling` is `Flattened` (evaluated pixels exported, the definition dropped) or `Embedded` (kept in the format's extension chunk).
- **Errors:** err:sprite.not_found, err:fx.unknown_format

## 6. Palette reconciliation

Every command of `raster/palette.md` that changes which index means which colour (`cmd:palette.remove` with `remap_to`, `cmd:palette.move`, `cmd:palette.sort`, `cmd:palette.resize`, `cmd:palette.import` that reorders, and the colour-mode conversions of `cmd:image.convert_mode`) returns the `PaletteIndexMap` (RAS). The same transaction applies that map to every `ColourRef::Index`, every `GradientStop`, `RemapParams` pair, `Threshold` colour, shadow, outline, vector fill and stroke colour, text colour, and every pixel of correction cels and painted mask cels (mask cels are Grayscale and are not remapped) of the sprite, by the pure function `fx.remap_indices(sprite, map)`. An index that the command removes without `remap_to` is refused as it is today (`err:palette.entry_in_use`, whose count now includes these references; `qry:palette.usage` counts them, `raster/palette.md` §6.4 update, request row 7). Converting an indexed sprite to Rgba rewrites each `ColourRef::Index` to `ColourRef::Rgba` of the palette entry; converting to indexed rewrites each `Rgba` to the `nearest_index` and records a loss note in the receipt (`ConvertReport`).

## 7. Persistence

The side table `Sprite.fx` (ADR-1350) is stored in the canonical encoding of DATA `serialization.md`: keys in ascending `Id<Layer>` order, a layer with the default state is omitted (so every existing document is valid and encodes unchanged), `ModifierStack.next_id` is stored, `Project.fx_presets` likewise. Schema version bump with a migration that adds the empty tables (PER, request row 8). Mask layers and correction cels are stored as sprite data, shared structurally (INV-RAS-004). Smart caches are objects of the object store addressed by their BLAKE3-256 hash and referenced by the layers; `cmd:project.compact` keeps every cache that a revision still references.

## 8. Requirements

### REQ-EDIT-160 — Explicit baking and rasterisation
- **Statement:** `cmd:fx.bake` follows §2; it is the only way non-destructive content becomes pixels (besides `cmd:fx.mask_apply`, `cmd:fx.transform_commit` and `cmd:fx.crop_commit`); every in-place form is guarded by `confirm_lose` (derived-content.md section 6.7); the result is exact for every baked frame.
- **Priority:** must

#### AC-EDIT-160.1 — Exact for every layer kind
- **Criterion:** For 500 random layers of the 8 kinds with random state and 1 to 8 frames, `cmd:fx.bake` with `NewLayer` and with `InPlace` produces a layer whose contribution at every frame equals the source's contribution; the source layer of `NewLayer` is unchanged (cels, state and content hash); a still layer baked over `All` frames produces one linked cel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_bake_case,
        holds(fx.bake_contribution_hash(C) == fx.source_contribution_hash(C)) & holds(fx.bake_new_layer_source_unchanged(C))
        & holds(fx.still_layer_cel_count(C) == 1)).
evidence := sampled(gen.FxBakeCase, 500).
```

#### AC-EDIT-160.2 — Refusals change nothing
- **Criterion:** `InPlace` and `IntoBelow` with a `confirm_lose` that differs from the dry-run count are `err:destructive.confirm_mismatch`; a derived layer is `err:fx.use_bake_detach`; 4,097 frames are `err:fx.bake_too_many_frames`; `Stack` on a Vector layer is `err:fx.scope_not_applicable`; in each case the document hash is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.bake_inplace_code() == Err("destructive.confirm_mismatch")) & holds(fx.bake_derived_code() == Err("fx.use_bake_detach"))
        & holds(fx.bake_frames_code() == Err("fx.bake_too_many_frames")) & holds(fx.bake_scope_code() == Err("fx.scope_not_applicable")) & holds(fx.refusals_leave_document()).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

#### AC-EDIT-160.3 — Adjustment into the layers below
- **Criterion:** For 200 random sprites, `IntoBelow` of an adjustment layer gives a flattened frame equal to the frame before the bake, and the adjustment layer is gone.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.adjustment_sprite_case,
        holds(fx.flatten_after_into_below(S) == fx.flatten_before(S)) & holds(fx.adjustment_layer_removed(S))).
evidence := sampled(gen.AdjustmentSpriteCase, 200).
```

### REQ-EDIT-161 — Manual corrections that survive
- **Statement:** Corrections follow §3: they are layer-output-space patches applied before the mask and clip; no change of the source or the stack removes or moves them; a changed pre-correction tile is a reported drift that only the user resolves; derived layers use the override system.
- **Priority:** must

#### AC-EDIT-161.1 — Survival
- **Criterion:** For 300 random layers with 1 to 20 corrected pixels and a random sequence of 1 to 10 source, stack, transform-scale and content changes, every corrected pixel still evaluates to its correction value (before the mask), and no correction coverage changed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_correction_case,
        holds(fx.corrected_values_unchanged(C)) & holds(fx.correction_coverage_unchanged(C))).
evidence := sampled(gen.FxCorrectionCase, 300).
```

#### AC-EDIT-161.2 — Drift is reported and resolved explicitly
- **Criterion:** After a source change that alters a corrected tile, `qry:fx.correction_drift` lists exactly the tiles whose basis hash differs; `cmd:fx.correction_resolve` with `Keep` makes the list empty without changing a pixel; with `Discard` removes exactly those tiles' coverage; resolving a tile without drift is `err:fx.no_drift`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_correction_case,
        holds(fx.drift_tiles(C) == fx.reference_drift_tiles(C)) & holds(fx.keep_clears_drift_same_pixels(C)) & holds(fx.discard_removes_exactly(C))).
evidence := sampled(gen.FxCorrectionCase, 300).
```

#### AC-EDIT-161.3 — Corrections move with the layer and are masked
- **Criterion:** Translating the transform by (dx, dy) moves every correction pixel by (dx, dy); a mask value 0 at a corrected pixel hides it; a derived layer refuses `cmd:fx.correction_paint` with `err:fx.use_override`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_correction_case,
        holds(fx.translate_moves_corrections(C)) & holds(fx.mask_hides_correction(C)) & holds(fx.derived_refusal_code(C) == Err("fx.use_override"))).
evidence := sampled(gen.FxCorrectionCase, 200).
```

### REQ-EDIT-162 — Palette reconciliation
- **Statement:** Every palette command that changes the meaning of an index applies its index map to every colour reference of the non-destructive state in the same transaction (§6); no state has a colour reference outside the palette.
- **Priority:** must

#### AC-EDIT-162.1 — No dangling index
- **Criterion:** For 500 random indexed sprites with modifiers, vector fills, text colours, gradient stops, remap pairs and corrections, after a random palette move, sort, resize or remove-with-remap, every `ColourRef::Index` and every correction pixel is below the palette length, and the evaluated frame equals the frame before the command whenever the command is a pure permutation. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_palette_case,
        holds(fx.all_indices_below_after(C)) & holds(fx.permutation_keeps_frame(C))).
evidence := sampled(gen.FxPaletteCase, 500).
```

### REQ-EDIT-163 — Persistence
- **Statement:** The non-destructive state is stored as §7; a document without it has the identity state; saving and loading give an equal state and equal evaluations; unknown fields of a newer schema are refused by the DATA migration rules.
- **Priority:** must

#### AC-EDIT-163.1 — Round trip
- **Criterion:** For 300 random sprites with full non-destructive state, encode then decode gives an equal `Sprite.fx` and equal evaluation hashes at every frame; a sprite with no state encodes to the same bytes as before this specification.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(300, "sprites with random FxLayerState, presets and caches"), "a sprite with no non-destructive state"].
forward := encode(sprite).
backward := decode(bytes).
expect := [fx_state_equal == true, evaluation_hash_equal_all_frames == true, empty_state_bytes_equal_legacy == true].
```

### REQ-EDIT-164 — Loss on export is reported
- **Statement:** Exports to formats that cannot hold non-destructive state flatten the evaluated pixels and list every loss of `qry:fx.export_loss` in the export report; a format that can embed the state says `Embedded`; no export drops state without a record.
- **Priority:** must

#### AC-EDIT-164.1 — Every dropped definition is listed
- **Criterion:** For 300 random sprites and each of the formats `.pixel-editor`, `.png`, `.gif` and the native project, the set of layers with state that the export does not keep equals the set of `LossRecord` layers; the exported pixels equal the evaluated frames; the native project reports no loss.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_export_case,
        holds(fx.dropped_layers(C) == fx.loss_layers(C)) & holds(fx.exported_pixels_hash(C) == fx.evaluated_frames_hash(C))).
evidence := sampled(gen.FxExportCase, 300).
```

### INV-EDIT-160 — A bake is exact
- **Statement:** A successful `cmd:fx.bake` leaves the contribution of the layer to every frame's flatten unchanged.
- **Verification:** property

### INV-EDIT-161 — A correction is never discarded by a source change
- **Statement:** Only the operations of §3 rule 4 remove correction coverage.
- **Verification:** property

### INV-EDIT-162 — No palette command leaves a dangling colour reference
- **Statement:** In every stored indexed state every colour reference of the non-destructive state is below the palette length.
- **Verification:** property

## Tests

### TEST-EDIT-160 — Bake
- **Verifies:** AC-EDIT-160.1, AC-EDIT-160.2, AC-EDIT-160.3, INV-EDIT-160
- **Method:** property and unit tests.

### TEST-EDIT-161 — Corrections
- **Verifies:** AC-EDIT-161.1, AC-EDIT-161.2, AC-EDIT-161.3, INV-EDIT-161
- **Method:** property tests.

### TEST-EDIT-162 — Palette reconciliation
- **Verifies:** AC-EDIT-162.1, INV-EDIT-162
- **Method:** property test.

### TEST-EDIT-163 — Persistence
- **Verifies:** AC-EDIT-163.1
- **Method:** round-trip test.

### TEST-EDIT-164 — Export loss
- **Verifies:** AC-EDIT-164.1
- **Method:** property test over the export functions.

## Terms

- **Correction** (`term:fx-correction`): A manual pixel patch over the evaluated output of a layer at one frame; it survives changes of its source and is reported as drift when the output under it changes.
- **Drift** (`term:fx-drift`): The state of a correction tile whose pre-correction output no longer equals the output it was painted over.

## Generated cases of the criteria

### type:EditFxBakeCase

- **Owner:** EDIT

```rust
pub struct EditFxBakeCase { pub sprite: Id<Sprite>, pub layer: Id<Layer>, pub scope: BakeScope, pub into: BakeInto, pub frames: FrameSel }
```

### type:EditFxCorrectionCase

- **Owner:** EDIT

```rust
pub struct EditFxCorrectionCase { pub sprite: Id<Sprite>, pub layer: Id<Layer>, pub frame: Id<Frame>, pub patch: PixelPatch, pub changes: Vec<FxCommand> }
```

### type:EditFxPaletteCase

- **Owner:** EDIT

```rust
pub struct EditFxPaletteCase { pub sprite: Id<Sprite>, pub command: PaletteCommand }
```

### type:EditFxExportCase

- **Owner:** EDIT

```rust
pub struct EditFxExportCase { pub sprite: Id<Sprite>, pub format: ExportFormatId }
```
