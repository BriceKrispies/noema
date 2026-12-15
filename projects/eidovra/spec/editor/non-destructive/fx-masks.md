# FX: layer masks, group masks and clipping masks

Owner: EDIT. Identifiers: REQ-EDIT-120 to REQ-EDIT-122, TEST-EDIT-120 to TEST-EDIT-122, INV-EDIT-120 to INV-EDIT-121. Decision: ADR-1353. Namespace `fx`. The evaluation order that places masks and clips (steps 6 and 7) is `fx-model.md` §3; the compositing they feed is `raster/compositing.md` §8.4 to §8.7.

Reference behaviour (own terms): Photoshop and Krita layer masks, clipping and group masks; a mask hides without erasing.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.fx_masks_per_sprite_max` | `1024` | mask layers | `REQ-EDIT-120` |
| `limit.fx_mask_chain_max` | `64` | consecutive clipped layers over one base | `REQ-EDIT-121` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-120 | Layer masks: painted, derived and shared; value, invert, density, linkage |
| Requirement | REQ-EDIT-121 | Clipping masks |
| Requirement | REQ-EDIT-122 | Group masks and group stacks |
| Invariant | INV-EDIT-120 | A mask never changes the pixels of its layer |
| Invariant | INV-EDIT-121 | Mask references are acyclic |
| Command | `cmd:fx.mask_create`, `cmd:fx.mask_set`, `cmd:fx.mask_delete`, `cmd:fx.mask_apply`, `cmd:fx.clip_set` | §4 |
| Query | `qry:fx.mask_get`, `qry:fx.clip_chain` | §5 |

## 2. Data structures

### type:LayerMask

- **Owner:** EDIT

```rust
pub struct LayerMask {
    pub source: MaskSource,
    pub enabled: bool,          // default true; a disabled mask reveals everything
    pub invert: bool,           // default false
    pub density: u8,            // 0..=255, default 255; scales the mask value (keyframeable: FxParamTarget::MaskDensity)
    pub linked: bool,           // default true; when true the mask moves with the layer's cels (cel position), when false it stays on the canvas
    pub mode: MaskMode,         // how a value below 255 is applied in an indexed sprite
    pub outside: u8,            // 0 or 255; the value where the mask has no pixel; default 255 for a mask created by `Reveal`, 0 for `Hide`
}
pub enum MaskSource {
    Painted { mask_layer: Id<Layer> },        // a hidden layer of kind Mask (Grayscale cels) that every draw tool can paint
    Alpha { layer: Id<Layer> },               // the evaluated alpha of another layer
    Luma { layer: Id<Layer> },                // the evaluated luma of another layer (Rec. 709 weights of the contracts' integer rule, rounded half even)
    Shared { owner: Id<Layer> },              // the mask of another layer, live
}
pub enum MaskMode { Threshold, Dither { size: BayerSize } }   // default Threshold (value >= 128 reveals); RGBA and Grayscale sprites ignore it
pub struct MaskRef(pub MaskSource);           // a per-effect mask (Modifier.mask) uses the same sources
```

A mask layer is a layer of the new kind `Mask { owner }` that is **not** in `Sprite.root_layers` or any group's `children`: it is owned by the layer whose `FxLayerState.mask` names it, so the layer tree, `qry:layer.tree` and the timeline rows of PXL do not show it as a layer; the timeline shows it as a sub-row of its owner. Its cels hold Grayscale buffers whatever the sprite colour mode is (white 255 reveals, black 0 hides), so the pencil, fill, gradient, selection fill and every other draw command target it unchanged when `layer` names the mask layer (request to PXL, row 3: `cmd:draw.*` accept a layer of kind `Mask`, colours are read as grey).

## 3. Rules

1. **Value.** The mask value `m` at pixel `p` and frame `f` is read from the cel of the mask layer at `f`; when the mask layer has no cel at `f` the nearest earlier cel is used (a mask holds until it changes), and when there is none, or the pixel is outside every tile, `m = outside`. Then `m1 = (invert ? 255 - m : m)` and `m2 = round_half_even(m1 * density / 255)`. A disabled mask has `m2 = 255` everywhere.
2. **Application.** Rgba and Grayscale: the layer's coverage (alpha) at `p` becomes `round_half_even(alpha * m2 / 255)`; colour channels are untouched. Indexed: `Threshold` keeps the pixel when `m2 >= 128` and makes it the transparent index otherwise; `Dither { size }` keeps it when the Bayer rank of `size` at `p` is below `m2` (the rule of `fx-model.md` §4.2); an indexed mask never creates a new colour.
3. **Derived sources.** `Alpha` and `Luma` are read from the evaluated output of the other layer (`fx-model.md` §3 step 5), at the same frame; they follow that layer's changes live. `Shared` reads the mask value `m2` of the owner layer's mask. A source chain that returns to the layer is `err:fx.mask_cycle` (INV-EDIT-121); `qry:fx.mask_get` reports the resolved chain.
4. **Linkage.** `linked: true`: the mask's cel offsets follow the layer's cel offsets, so moving the layer's cel moves the mask by the same vector; `linked: false`: the mask stays at canvas coordinates.
5. **Per-effect masks.** `Modifier.mask` (`fx-model.md` §2) uses the same sources and rules; its value multiplies the modifier's opacity (`fx-model.md` §4.2). A per-effect `Painted` mask creates its own mask layer, owned by the layer and the modifier.
6. **Clipping.** A layer with `clip_to_below: true` is drawn only where its base has coverage. The base is the nearest layer below it in the same parent whose `clip_to_below` is false. All consecutive clipped layers above one base form its chain (at most `limit.fx_mask_chain_max`). The clip coverage `c` is the base's final coverage (after the base's stack, corrections and mask, before the base's opacity); the clipped layer's coverage becomes `round_half_even(alpha * c / 255)` (Indexed: the pixel is kept when `c >= 128`). A clipped layer with no base below it (it is the lowest layer of its parent) is refused with `err:fx.clip_no_base`; a base that is later deleted or moved leaves the next layer below as the new base, and when none remains the clip is stored but has no effect and `qry:fx.clip_chain` reports it as `orphan`.
7. **Blend and opacity of a chain.** A clipped layer keeps its own blend mode and opacity and composites onto the result of the base and of the clipped layers below it in the chain, as one isolated group would; the chain composited result is then composited onto the backdrop with the base's blend mode and opacity. This is Eidovra's decision (ADR-1353): the alternative (each clipped layer blends straight onto the backdrop) is available as the per-document preference `editor.clip_blend_straight` (default off).
8. **Group masks.** A Group has the same `FxLayerState` as any layer. Its stack and mask apply to the composite of its children (`fx-model.md` §3 step 1), after the children are flattened with the isolation rule of `raster/compositing.md` §8.7; a mask on a group therefore hides children and their shadows together. A group never passes its mask down to its children.
9. **Apply.** `cmd:fx.mask_apply` writes the mask into the layer's cels (alpha scaled by `m2`; indexed: pixels hidden by the rule become transparent) and deletes the mask; it is destructive, guarded by `confirm_lose` (derived-content.md section 6.7), and is refused on a Group, Clone or Smart layer (`err:fx.apply_needs_bake`: bake first). A layer's `corrections` and transform are not touched.

## 4. Commands

### cmd:fx.mask_create — Create a mask

- **Satisfies:** REQ-EDIT-120
- **Payload:** `FxMaskCreate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, modifier: Option<ModifierId>, from: MaskInit, source: Option<MaskSource> }`; `MaskInit` is `Reveal` (all 255), `Hide` (all 0), `FromSelection` (the active selection of the sprite: selected pixels 255, others 0; refused when there is no selection), `FromAlpha` (the layer's current alpha) or `FromLuma`; `source: Some` creates a derived or shared mask instead of a painted one and ignores `from`.
- **Result:** `MaskReceipt { layer: Id<Layer>, mask: MaskSource }`.
- **Errors:** err:layer.not_found, err:fx.mask_exists, err:fx.mask_limit, err:fx.no_selection, err:fx.mask_cycle, err:fx.mask_source_not_found, err:validate.id_exhausted
- **Undo:** One entry; undo deletes the mask layer and the field. Redo recreates it with the same id.
- **Surfaces:** `ui:panel.fx_masks` "Add mask" (Reveal, Hide, From selection); `ui:menu.layer.mask.add`; MCP `fx_mask_create`; CLI `eidovra fx mask create`.

Rules: absent layer, sprite or document is `err:layer.not_found`; a layer that already has a mask (or a modifier that has one) is `err:fx.mask_exists`; the count at `limit.fx_masks_per_sprite_max` is `err:fx.mask_limit`; `FromSelection` with an empty selection is `err:fx.no_selection`; a derived source that names a missing layer is `err:fx.mask_source_not_found`; a cycle is `err:fx.mask_cycle`; otherwise one mask layer id is allocated (`alloc_authored`).

### cmd:fx.mask_set — Change the properties of a mask

- **Satisfies:** REQ-EDIT-120
- **Payload:** `FxMaskSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, modifier: Option<ModifierId>, enabled: Option<bool>, invert: Option<bool>, density: Option<u8>, linked: Option<bool>, mode: Option<MaskMode>, outside: Option<u8>, source: Option<MaskSource> }`
- **Result:** `MaskReceipt`.
- **Errors:** err:layer.not_found, err:fx.mask_not_found, err:fx.invalid_param, err:fx.mask_cycle, err:fx.mask_source_not_found
- **Undo:** One entry (a density drag coalesces).
- **Surfaces:** `ui:panel.fx_masks` toggles, density slider, source menu; MCP `fx_mask_set`; CLI `eidovra fx mask set`.

Rules: `outside` other than 0 or 255 is `err:fx.invalid_param`; changing `source` from `Painted` to another source keeps the painted layer as a hidden spare, restorable by setting `source` back, until the next `cmd:fx.mask_delete` (nothing is lost silently).

### cmd:fx.mask_delete — Delete a mask

- **Satisfies:** REQ-EDIT-120
- **Payload:** `FxMaskDelete { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, modifier: Option<ModifierId>, confirm_painted: bool }`
- **Result:** `MaskReceipt`.
- **Errors:** err:layer.not_found, err:fx.mask_not_found, err:fx.confirm_required
- **Undo:** One entry; undo restores the mask layer and its cels exactly.
- **Surfaces:** `ui:panel.fx_masks` "Delete mask"; MCP `fx_mask_delete`; CLI `eidovra fx mask delete`.

Rules: a painted mask with at least one non-`outside` pixel needs `confirm_painted: true` (`err:fx.confirm_required`); another layer that uses this mask as `Shared` keeps a dangling reference reported as `err:fx.mask_source_not_found` in `qry:fx.mask_get` and shows as fully revealing.

### cmd:fx.mask_apply — Apply a mask into the pixels

- **Satisfies:** REQ-EDIT-120
- **Payload:** `FxMaskApply { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, confirm_lose: u32 }`
- **Result:** `MaskReceipt`.
- **Errors:** err:layer.not_found, err:fx.mask_not_found, err:destructive.confirm_mismatch, err:fx.apply_needs_bake
- **Undo:** One entry that stores the cel buffers and the mask (tiles shared, INV-RAS-004); one undo step restores the removed content: the mask and the cel alpha.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when always (every run); removes the mask and the layer's cel alpha; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** `ui:panel.fx_masks` "Apply mask" (confirmation dialog); MCP `fx_mask_apply`; CLI `eidovra fx mask apply`.

Rules: `confirm_lose` is the number of cel pixels whose alpha the apply changes, as the dry run reports it.

### cmd:fx.clip_set — Set clipping to the layer below

- **Satisfies:** REQ-EDIT-121
- **Payload:** `FxClipSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, clip_to_below: bool }`
- **Result:** `ClipReceipt { layer: Id<Layer>, base: Option<Id<Layer>> }`.
- **Errors:** err:layer.not_found, err:fx.clip_no_base, err:fx.clip_chain_too_long
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_masks` "Clip to layer below" toggle; `ui:menu.layer.clip` (Alt+Ctrl+G); MCP `fx_clip_set`; CLI `eidovra fx clip`.

## 5. Queries

### qry:fx.mask_get — Read a mask and its resolved source

- **Satisfies:** REQ-EDIT-120
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, modifier: Option<ModifierId> }`
- **Result:** `MaskInfo { mask: LayerMask, chain: Vec<Id<Layer>>, dangling: bool, painted_pixels: u64 }`.
- **Errors:** err:layer.not_found, err:fx.mask_not_found

### qry:fx.clip_chain — Read the clip chain of a layer

- **Satisfies:** REQ-EDIT-121
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`
- **Result:** `ClipChain { base: Option<Id<Layer>>, members: Vec<Id<Layer>>, orphan: bool }` (members bottom first, base excluded).
- **Errors:** err:layer.not_found

## 6. Requirements

### REQ-EDIT-120 — Layer masks
- **Statement:** A layer, a group and a modifier can carry a mask of one of the four `MaskSource` forms; the mask value follows §3 rule 1, application follows rule 2, a mask never alters the layer's pixels (only `cmd:fx.mask_apply` does), and a painted mask is edited by the ordinary draw commands.
- **Priority:** must

#### AC-EDIT-120.1 — Mask arithmetic
- **Criterion:** For 500 random Rgba layers and masks (value, invert, density), the resulting alpha equals `round_half_even(alpha * round_half_even(v1 * density / 255) / 255)` per pixel and the colour channels are unchanged; disabling the mask gives the layer unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_mask_case,
        holds(fx.masked_alpha(C) == fx.reference_masked_alpha(C)) & holds(fx.masked_colour(C) == fx.source_colour(C))
        & holds(fx.disabled_mask_hash(C) == fx.unmasked_hash(C))).
evidence := sampled(gen.FxMaskCase, 500).
```

#### AC-EDIT-120.2 — Indexed masks create no colour
- **Criterion:** For 500 random indexed layers and masks in both `MaskMode` forms, every output pixel is the source index or the transparent index; `Threshold` hides exactly the pixels with `m2 < 128`; `Dither` hides exactly the pixels with Bayer rank at least `m2`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_mask_case,
        holds(fx.indexed_mask_output_subset(C)) & holds(fx.indexed_mask_hidden_set(C) == fx.reference_hidden_set(C))).
evidence := sampled(gen.FxMaskCase, 500).
```

#### AC-EDIT-120.3 — Painting a mask
- **Criterion:** `cmd:draw.stroke` with `layer` naming a painted mask layer changes only that layer's cels, the owner layer's cels hash is unchanged, and the result of the owner layer follows the new mask value. Zero differences over 200 strokes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_mask_stroke_case,
        holds(fx.owner_cels_hash_after(C) == fx.owner_cels_hash_before(C)) & holds(fx.owner_output_follows_mask(C))).
evidence := sampled(gen.FxMaskStrokeCase, 200).
```

#### AC-EDIT-120.4 — Cycles refused and apply requires the flag
- **Criterion:** Setting `Shared` or `Alpha` sources so that a layer's mask depends on itself through 2 to 5 layers is `err:fx.mask_cycle` and changes nothing; `cmd:fx.mask_apply` with a `confirm_lose` that differs from the dry-run count is `err:destructive.confirm_mismatch` and changes nothing; with the dry-run count the layer's alpha equals the masked alpha of AC-EDIT-120.1 and the mask is gone.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_mask_cycle_case,
        holds(fx.cycle_command_code(C) == Err("fx.mask_cycle")) & holds(fx.document_unchanged(C))
        & holds(fx.apply_without_flag_code(C) == Err("destructive.confirm_mismatch"))).
evidence := sampled(gen.FxMaskCycleCase, 200).
```

### REQ-EDIT-121 — Clipping masks
- **Statement:** A layer with `clip_to_below` is drawn only where the evaluated coverage of its base is non-zero (Indexed: at least 128), chains follow §3 rule 6 and rule 7, and a layer with no base is refused.
- **Priority:** must

#### AC-EDIT-121.1 — Clip equals multiplication by base coverage
- **Criterion:** For 300 random sprites with chains of 1 to 5 clipped layers over a base, the flattened result equals a reference in which each clipped layer's alpha is multiplied by the base's final coverage and the chain is composited as one isolated group onto the backdrop. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.fx_clip_case,
        holds(fx.flatten_hash(S) == fx.reference_clip_flatten_hash(S))).
evidence := sampled(gen.FxClipCase, 300).
```

#### AC-EDIT-121.2 — Base changes and refusal
- **Criterion:** `cmd:fx.clip_set` true on the lowest layer of a parent is `err:fx.clip_no_base`; deleting a base makes the next layer below the base of the chain; a chain of `limit.fx_mask_chain_max` plus one is `err:fx.clip_chain_too_long`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.clip_lowest_code() == Err("fx.clip_no_base")) & holds(fx.delete_base_rebase_ok()) & holds(fx.clip_chain_beyond_code() == Err("fx.clip_chain_too_long")).
evidence := [concrete, concrete, concrete].
```

### REQ-EDIT-122 — Group masks and group stacks
- **Statement:** A group's stack, mask and clip apply to the isolated composite of its children; a group mask and a group stack never change a child's own `FxLayerState` and never change child pixels.
- **Priority:** must

#### AC-EDIT-122.1 — Group result equals effect of the composite
- **Criterion:** For 200 random groups with a stack and a mask, the group's output equals applying the stack, then the mask, to the flatten of the children; the children's states and cels hashes are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, edit.fx_group_case,
        holds(fx.group_output_hash(G) == fx.reference_group_output_hash(G)) & holds(fx.children_unchanged(G))).
evidence := sampled(gen.FxGroupCase, 200).
```

### INV-EDIT-120 — A mask never changes the pixels of its layer
- **Statement:** No evaluation and no `fx.mask_*` command except `cmd:fx.mask_apply` writes the cels of the layer that owns the mask.
- **Verification:** property

### INV-EDIT-121 — Mask references are acyclic
- **Statement:** The graph with an edge from a layer to the layer of each of its `Alpha`, `Luma` and `Shared` mask sources is acyclic in every stored state.
- **Verification:** property

## Tests

### TEST-EDIT-120 — Masks
- **Verifies:** AC-EDIT-120.1, AC-EDIT-120.2, AC-EDIT-120.3, AC-EDIT-120.4, INV-EDIT-120, INV-EDIT-121
- **Method:** property tests against an independent reference of the mask arithmetic.

### TEST-EDIT-121 — Clipping
- **Verifies:** AC-EDIT-121.1, AC-EDIT-121.2
- **Method:** property and unit tests.

### TEST-EDIT-122 — Groups
- **Verifies:** AC-EDIT-122.1
- **Method:** property test.

## Terms

- **Layer mask** (`term:layer-mask`): A grey image or a derived source whose value scales the coverage of the layer, group or modifier that owns it.
- **Clipping mask** (`term:clipping-mask`): The relation that limits a layer to the coverage of the nearest unclipped layer below it.

## Generated cases of the criteria

### type:EditFxMaskCase

- **Owner:** EDIT

```rust
pub struct EditFxMaskCase { pub layer: PixelBuffer, pub mask: LayerMask, pub mask_pixels: PixelBuffer, pub palette: Option<Palette> }
```

### type:EditFxMaskStrokeCase

- **Owner:** EDIT

```rust
pub struct EditFxMaskStrokeCase { pub layer: Id<Layer>, pub stroke: StrokeInput }
```

### type:EditFxMaskCycleCase

- **Owner:** EDIT

```rust
pub struct EditFxMaskCycleCase { pub layers: Vec<Id<Layer>>, pub sources: Vec<MaskSource> }
```

### type:EditFxClipCase

- **Owner:** EDIT

```rust
pub struct EditFxClipCase { pub sprite: Id<Sprite>, pub base: Id<Layer>, pub chain: Vec<Id<Layer>> }
```

### type:EditFxGroupCase

- **Owner:** EDIT

```rust
pub struct EditFxGroupCase { pub sprite: Id<Sprite>, pub group: Id<Layer> }
```
