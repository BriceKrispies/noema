# FX: the non-destructive effect and modifier stack

Owner: EDIT (area code `EDIT`, directory `editor/non-destructive/`). Identifiers: REQ-EDIT-101 to REQ-EDIT-107, TEST-EDIT-101 to TEST-EDIT-107, INV-EDIT-101 to INV-EDIT-104. Decisions: ADR-1350, ADR-1351, ADR-1352. Command namespace `fx` (request to ARCH to list it in `architecture/contracts.md` §9.1; the namespace `effect` is ARCH's and is not used). Related files in the same family: `fx-masks.md`, `fx-transform.md`, `fx-smart.md`, `fx-vector.md`, `fx-bake.md`, `fx-errors.md`.

This family specifies the owner brief section 2. It is not the override system of `index.md` (REQ-EDIT-001..027): overrides anchor manual edits on generated assets; the FX family is the layer-level, user-authored stack of effects, masks and transforms of an ASE sprite. The two meet in one place, the manual correction of `fx-bake.md` §3, and they never duplicate a definition: pixel-level edits over generated bindings stay with `override.*`.

Reference applications (functional reference only, described in Eidovra's own terms): Photoshop and Krita for adjustment layers, masks, clipping and smart filters; Figma for vector and text editing; Pixel Composer for parameter addressing.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.fx_modifiers_per_stack_max` | `32` | modifiers in one stack | `REQ-EDIT-101` |
| `limit.fx_layers_per_sprite_max` | `1024` | layers with a non-empty `FxLayerState` | `REQ-EDIT-101` |
| `limit.fx_presets_per_project_max` | `256` | presets | `REQ-EDIT-107` |
| `limit.fx_preset_name_max` | `64` | bytes | `REQ-EDIT-107` |
| `limit.fx_outline_thickness_max` | `16` | pixels | `REQ-EDIT-105` |
| `limit.fx_shadow_offset_max` | `256` | pixels per axis, signed | `REQ-EDIT-105` |
| `limit.fx_shadow_spread_max` | `32` | pixels | `REQ-EDIT-105` |
| `limit.fx_gradient_stops_max` | `32` | stops of a gradient map | `REQ-EDIT-106` |
| `limit.fx_remap_pairs_max` | `256` | pairs of a palette remap | `REQ-EDIT-106` |
| `limit.fx_eval_area_max` | `16777216` | pixels (4096 by 4096) of one stack evaluation | `REQ-EDIT-101` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-101 | One modifier stack model for layers, groups, clones, smart objects and adjustment layers; order and evaluation |
| Requirement | REQ-EDIT-102 | Per-modifier enablement, opacity and mask; indexed colour, transparency and pixel-grid rules |
| Requirement | REQ-EDIT-103 | Addressable, keyframeable effect parameters |
| Requirement | REQ-EDIT-104 | Adjustment layers and adjustment modifiers |
| Requirement | REQ-EDIT-105 | Live outline, drop shadow, outer shadow and inner shadow |
| Requirement | REQ-EDIT-106 | Gradient map, non-destructive colour replacement and palette remapping |
| Requirement | REQ-EDIT-107 | Reusable effect presets |
| Invariant | INV-EDIT-101 | Stack evaluation is a pure function of source, state, parameters and frame |
| Invariant | INV-EDIT-102 | A stack never changes its source |
| Invariant | INV-EDIT-103 | An indexed stack never produces a colour outside the palette |
| Invariant | INV-EDIT-104 | Disabled modifiers and zero-opacity modifiers are the identity |
| Command | `cmd:fx.modifier_add`, `cmd:fx.modifier_remove`, `cmd:fx.modifier_move`, `cmd:fx.modifier_set`, `cmd:fx.param_set`, `cmd:fx.modifier_set_mask`, `cmd:fx.adjustment_create`, `cmd:fx.preset_save`, `cmd:fx.preset_apply`, `cmd:fx.preset_delete` | §6 |
| Query | `qry:fx.stack_get`, `qry:fx.params`, `qry:fx.evaluate`, `qry:fx.preset_list`, `qry:fx.grid_report` | §7 |

## 2. Data structures

### type:FxLayerState

- **Owner:** EDIT

The whole non-destructive state of one layer. It is stored in the side table `Sprite.fx: OrdMap<Id<Layer>, FxLayerState>` (ADR-1350); a layer with no entry has the default state, which is the identity. Adding the table is a request to ASE (`requests-WG-6849-edit.md`, row 1); the layer type, the layer commands and the cel index are unchanged.

```rust
pub struct FxLayerState {
    pub transform: Option<SourceTransform>,   // fx-transform.md §2
    pub crop: Option<CropRect>,               // fx-transform.md §3
    pub stack: ModifierStack,                 // §2 below
    pub mask: Option<LayerMask>,              // fx-masks.md §2
    pub clip_to_below: bool,                  // fx-masks.md §3
    pub content: Option<FxContent>,           // fx-smart.md §2, fx-vector.md §2; only for the layer kinds that need it
    pub corrections: OrdMap<Id<Frame>, CorrectionCel>, // fx-bake.md §3
}
```

### type:ModifierStack

- **Owner:** EDIT

```rust
pub struct ModifierStack {
    pub items: Vec<Modifier>,     // bottom first: items[0] runs first on the source
    pub next_id: u32,             // next ModifierId; never decreases, never reused
}
pub struct ModifierId(pub u32);   // unique inside one stack for ever; not an Id<T>, so DATA needs no prefix
```

### type:Modifier

- **Owner:** EDIT

```rust
pub struct Modifier {
    pub id: ModifierId,
    pub name: Option<ModifierName>,   // 1..=64 Unicode scalar values, no control characters
    pub enabled: bool,                // default true
    pub opacity: u8,                  // 0..=255, default 255; 255 is full strength
    pub mask: Option<MaskRef>,        // fx-masks.md §2; per-effect mask
    pub effect: FxEffect,
}
```

### type:ModifierName

- **Owner:** EDIT

```rust
pub struct ModifierName(pub SmolStr);   // 1..=64 Unicode scalar values, no control characters
```

### type:FxEffect

- **Owner:** EDIT

The closed set of effects. The `Adjust*` variants carry the parameter records of the destructive `image.*` commands of ASE and call the same pure functions (`editor/pixel-editor/color-image/adjustments.md`, `convert-replace.md`, `filters.md`); the stack adds only what is below the line.

```rust
pub enum FxEffect {
    // reused ASE kernels (parameters are the fields of the matching ImageCommand variant, without document, sprite, scope)
    BrightnessContrast { brightness: i32, contrast: i32, channels: ChannelSet },
    HueSaturation { model: HslModel, hue: i32, saturation: i32, lightness: i32, alpha: i32, channels: ChannelSet },
    ColorCurve { channels: ChannelSet, points: Vec<CurvePoint> },
    Invert { channels: ChannelSet },
    ReplaceColor { from: ColourRef, to: ColourRef, tolerance: u8, channels: ChannelSet },
    // defined by this family
    Outline(OutlineParams),
    Shadow(ShadowParams),
    GradientMap(GradientMapParams),
    PaletteRemap(RemapParams),
    Threshold { level: u8, below: ColourRef, above: Option<ColourRef> },
}
```

### type:ShadowFalloff

- **Owner:** EDIT

```rust
pub enum ShadowFalloff { Hard, Dithered { tile: DitherTileRef, steps: u8 } }   // steps 2..=16
```

### type:ColourRef

- **Owner:** EDIT

A colour parameter. In an indexed sprite only `Index` is accepted; in an Rgba or Grayscale sprite only `Rgba` is accepted (`err:fx.colour_mode_mismatch`).

```rust
pub enum ColourRef { Index(PaletteIndex), Rgba(Rgba8) }
```

### type:OutlineParams

- **Owner:** EDIT

```rust
pub struct OutlineParams {
    pub colour: ColourRef,
    pub thickness: u8,                 // 1..=limit.fx_outline_thickness_max
    pub placement: OutlinePlacement,   // ASE type: Outside, Inside, Centre
    pub shape: OutlineShape,           // ASE type: the 4-connected cross or the 8-connected square
    pub corner: OutlineCorner,         // Sharp (keep the outer corner pixel) | Cut (drop it)
}
pub enum OutlineCorner { Sharp, Cut }
```

### type:ShadowParams

- **Owner:** EDIT

```rust
pub struct ShadowParams {
    pub placement: ShadowPlacement,    // Drop | Outer | Inner
    pub colour: ColourRef,
    pub offset: (i16, i16),            // whole pixels, each in -limit.fx_shadow_offset_max..=limit.fx_shadow_offset_max
    pub spread: u8,                    // 0..=limit.fx_shadow_spread_max, grows (Drop, Outer) or shrinks (Inner) the silhouette by that many pixels
    pub falloff: ShadowFalloff,        // Hard | Dithered { tile: DitherTileRef, steps: u8 }   (steps 2..=16)
    pub blend: BlendMode,              // RAS; default Normal
    pub knockout: bool,                // Drop only: do not draw the shadow under the source's opaque pixels
}
pub enum ShadowPlacement { Drop, Outer, Inner }
```

`Drop` draws the shifted silhouette behind the source. `Outer` is a drop shadow whose `offset` is fixed to `(0, 0)` and whose `spread` is at least 1 (an outer glow in pixel form). `Inner` draws the colour inside the silhouette, in the pixels that the shifted, inverted silhouette covers. `Dithered` replaces the single hard edge by `steps` rings of increasing distance, each ring filled by the ordered rank of the tile (`raster/dither-brush.md` §3), so soft shadows exist without producing any colour that is not the shadow colour (ADR-1351).

### type:GradientMapParams

- **Owner:** EDIT

```rust
pub struct GradientMapParams {
    pub stops: Vec<GradientStop>,      // 2..=limit.fx_gradient_stops_max, `at` strictly increasing
    pub input: GradientInput,          // Luma | PaletteIndex
    pub invert: bool,
    pub dither: Option<DitherTileRef>, // between two stops: ordered dither instead of interpolation (mandatory in indexed mode)
}
pub struct GradientStop { pub at: u8, pub colour: ColourRef }   // at: 0..=255, the input value of the stop
pub enum GradientInput { Luma, PaletteIndex }
```

### type:RemapParams

- **Owner:** EDIT

```rust
pub struct RemapParams { pub pairs: Vec<(PaletteIndex, PaletteIndex)> }  // 0..=limit.fx_remap_pairs_max; `from` unique; indexed sprites only
```

### type:FxParamPath

- **Owner:** EDIT

The address of one parameter, used by `cmd:fx.param_set`, `qry:fx.params` and by the animation channel target (request to ANI, `requests-WG-6849-edit.md` row 6).

```rust
pub struct FxParamPath {
    pub layer: Id<Layer>,
    pub target: FxParamTarget,
}
pub enum FxParamTarget {
    Modifier { id: ModifierId, param: ParamName },   // "opacity", "enabled" or a parameter of §5
    Transform { param: ParamName },                  // fx-transform.md §2
    MaskDensity,                                     // fx-masks.md §2
    SmartFrame,                                      // fx-smart.md §3
    Shape { layer_shape: ShapeId, param: ParamName },  // fx-vector.md §2: geometry numbers, colours, widths
    Text { param: ParamName },                       // fx-vector.md §2: origin, colours, box width, size
}
pub struct ParamName(pub SmolStr);                   // snake_case, `.` separates a path into a nested record, e.g. "offset.x"
pub enum FxParamValue { Bool(bool), Int(i64), Colour(ColourRef), Index(PaletteIndex), Choice(SmolStr) }
```

### type:FxPreset

- **Owner:** EDIT

```rust
pub struct FxPreset { pub id: FxPresetId, pub name: FxPresetName, pub items: Vec<Modifier> } // ids of the items are renumbered on apply
pub struct FxPresetId(pub u32);          // per-project counter in Project.fx_presets
pub struct FxPresetName(pub SmolStr);    // 1..=limit.fx_preset_name_max bytes
```

Presets live in `Project.fx_presets: OrdMap<FxPresetId, FxPreset>` (request to DATA, row 2). A preset holds modifiers only: colour parameters keep their `ColourRef`, so a preset made on an indexed sprite is applied to a sprite of the same mode (`err:fx.preset_mode_mismatch` otherwise) and its `Index` values are checked against the target palette.

## 3. Evaluation order

For one layer at one frame the pixels that reach the compositor (`raster/compositing.md` §8.4) are produced by `fx.evaluate(layer, frame, rect)` in this fixed order, each step reading only the output of the previous one:

1. `source`: the cel of an Image layer; the rendering of the content of a Vector, Text, Clone or Smart layer (`fx-vector.md`, `fx-smart.md`); the composite of the children of a Group (`raster/compositing.md` §8.7); nothing for an Adjustment layer (its input is the backdrop, §4).
2. `transform`: `fx-transform.md` §2, resampled from `source`, never from an earlier result.
3. `crop`: `fx-transform.md` §3.
4. `stack`: for `i` from 0 to the last item; a disabled item is skipped. With `in` the input of item `i`, `fx = apply(effect_i, in)` and `out = lerp_cover(in, fx, cover_i)` where `cover_i` is the item's opacity combined with its mask (§4.2).
5. `corrections`: `fx-bake.md` §3, the manual pixels of this frame replace the result under their coverage.
6. `mask`: `fx-masks.md` §2, the layer mask scales the result's coverage.
7. `clip`: `fx-masks.md` §3, coverage is limited to the base layer's.
8. layer opacity, cel opacity, blend mode and the composite: unchanged ASE and RAS behaviour.

The order is the specification of the stack; a reorder (`cmd:fx.modifier_move`) is the only way to change it, and a different order gives a different result whenever two effects do not commute (the shadow before an outline is not the shadow after it). Moving a modifier never changes its parameters.

## 4. Pixel, indexed and transparency rules

### 4.1 The pixel grid

1. Every offset, thickness and spread is a whole number of pixels. No effect reads or writes a sub-pixel position and no effect blurs.
2. An effect extends the layer's bounds by its reach (outline thickness, shadow offset plus spread); the evaluation area is the union of the layer bounds grown by the reach of every enabled item, clipped to `limit.fx_eval_area_max`; a larger area is `err:fx.eval_area_exceeded`.
3. `qry:fx.grid_report` lists every item or transform that could fall off the pixel grid or the intended resolution (a non-integer transform scale, a text size that is not a multiple of the font grid) so the UI can warn; it never changes pixels.

### 4.2 Opacity and masks per item

`cover_i` is a value `0..=255` per pixel: `cover = round_half_even(opacity_i * mask_i / 255)` where `mask_i` is 255 without a mask. RGBA and Grayscale sprites interpolate with `lerp_cover` (`out = in + round_half_even((fx - in) * cover / 255)` per channel, premultiplied alpha as `raster/compositing.md` §8.3). Indexed sprites cannot interpolate colours, so `lerp_cover` takes `fx` where the ordered rank of the 4 by 4 Bayer matrix at the pixel coordinate is below `cover` and `in` elsewhere (the opacity of an indexed modifier is a dithered coverage, ADR-1351); cover 0 is always `in` and cover 255 is always `fx`.

### 4.3 Indexed colour (INV-EDIT-103)

In an indexed sprite every effect computes on palette colours and returns palette indices:

1. `ColourRef::Index` is the only colour parameter form.
2. The adjustments (`BrightnessContrast`, `HueSaturation`, `ColorCurve`, `Invert`) are applied to the palette entry of each pixel and mapped back by `nearest_index` of RAS (`colour-modes.md` §8.5, ties to the lowest index); the mapping of each used index is computed once per evaluation and cached in a table of at most 256 entries.
3. `Outline` and `Shadow` write the parameter index; `GradientMap` outputs stop indices and uses the ordered dither of its `dither` field between stops (a map without `dither` between two different stop indices is stepped at the midpoint of the interval).
4. `PaletteRemap` replaces each index by its pair target; an index with no pair is unchanged.
5. The transparent index is never a source of colour: transparent pixels stay transparent unless an effect (outline, shadow) explicitly writes them.
6. The result contains only indices below the palette length; `err:fx.index_out_of_range` is returned by the commands that set a parameter when an index is not in the palette, and a later shrink of the palette is reconciled by `cmd:palette.remove`'s remap (`raster/palette.md` §6.4), which this family extends in `fx-bake.md` §5.

### 4.4 Transparency

An effect that reads colour (adjustments, gradient map, replace, remap, threshold) leaves alpha as it was unless `channels.a` is set. `Outline` and `Shadow` treat a pixel as part of the silhouette when its alpha is at least 128 in Rgba mode and when its index is not the transparent index in Indexed mode (the same threshold as the indexed composite, `raster/compositing.md` §8.6 step 2).

## 5. Parameter catalogue

Every row is addressable as `FxParamTarget::Modifier { param }` and is keyframeable (REQ-EDIT-103); the interpolation of a parameter is set by the animation system (`animation/`) and is `Step` for the kinds marked step.

| Effect | `param` | Type | Range | Default | Interpolation |
|---|---|---|---|---|---|
| any | `enabled` | bool | | true | step |
| any | `opacity` | int | 0..=255 | 255 | linear, round half even |
| `BrightnessContrast` | `brightness`, `contrast` | int | as `image.brightness_contrast` | 0 | linear |
| `HueSaturation` | `hue`, `saturation`, `lightness`, `alpha` | int | as `image.hue_saturation` | 0 | linear |
| `Outline` | `thickness` | int | 1..=16 | 1 | step |
| `Outline` | `colour` | colour | palette index or Rgba | foreground | step (indexed), linear in OKLab (Rgba) |
| `Shadow` | `offset.x`, `offset.y` | int | -256..=256 | 1, 1 | linear, round half even |
| `Shadow` | `spread` | int | 0..=32 | 0 | step |
| `Shadow` | `colour` | colour | | black entry | step (indexed), linear in OKLab (Rgba) |
| `Shadow` | `steps` | int | 2..=16 | 4 | step |
| `GradientMap` | `stop.<k>.at`, `stop.<k>.colour` | int, colour | 0..=255 | | linear, step |
| `Threshold` | `level` | int | 0..=255 | 128 | linear |
| `PaletteRemap` | `pair.<k>.to` | index | palette | | step |

Parameters whose value would leave its range after interpolation are clamped, never refused. A key path that names a parameter that no longer exists (a removed stop) is reported by `qry:fx.params` as `dangling` and evaluates to the stored value.

## 6. Commands

All commands carry `document`, `sprite` and `layer` (or `sprite` only where stated). Each is one history entry. A command whose payload is invalid changes nothing.

### cmd:fx.modifier_add — Add a modifier to a stack

- **Satisfies:** REQ-EDIT-101, REQ-EDIT-102, REQ-EDIT-104, REQ-EDIT-105, REQ-EDIT-106
- **Payload:** `FxModifierAdd { document, sprite, layer, index: Option<u32>, effect: FxEffect, name: Option<ModifierName> }`; `index: None` appends at the top; `Some(i)` inserts so that the new modifier has index `i`.
- **Result:** `ModifierReceipt { layer, modifier: ModifierId, index: u32 }`.
- **Errors:** err:layer.not_found, err:fx.stack_full, err:fx.invalid_index, err:fx.invalid_param, err:fx.colour_mode_mismatch, err:fx.index_out_of_range, err:fx.not_supported_on_layer
- **Undo:** One history entry; undo removes the modifier and restores `next_id`.
- **Surfaces:** `ui:panel.fx_stack` "Add effect" menu; MCP `fx_modifier_add`; CLI `eidovra fx add`.

**Refusal rules.** The first row that holds decides; the mechanical decision table form follows in the formalisation pass (ledger question Q9).

| # | When | Outcome |
|---|---|---|
| 1 | layer, sprite or document absent | `err:layer.not_found` |
| 2 | `stack.items.len() >= limit.fx_modifiers_per_stack_max` | `err:fx.stack_full` |
| 3 | `index > stack.items.len()` | `err:fx.invalid_index` |
| 4 | a parameter outside the ranges of §5 or a malformed record | `err:fx.invalid_param` (details: `path`) |
| 5 | a `ColourRef` of the wrong form for the sprite mode | `err:fx.colour_mode_mismatch` |
| 6 | a palette index at or above the palette length | `err:fx.index_out_of_range` |
| 7 | `PaletteRemap` on a non-indexed sprite; `Shadow Inner` on an Adjustment layer without a clip base | `err:fx.not_supported_on_layer` |
| 8 | `true` | the modifier gets `ModifierId(next_id)`, `next_id` grows by one |

### cmd:fx.modifier_remove — Remove a modifier

- **Satisfies:** REQ-EDIT-101
- **Payload:** `FxModifierRemove { document, sprite, layer, modifier: ModifierId }`
- **Result:** `ModifierReceipt`.
- **Errors:** err:layer.not_found, err:fx.modifier_not_found
- **Undo:** One entry; undo reinserts the modifier at its index with its id.
- **Surfaces:** `ui:panel.fx_stack` row "Remove" and Delete key; MCP `fx_modifier_remove`; CLI `eidovra fx remove`.

### cmd:fx.modifier_move — Reorder a modifier

- **Satisfies:** REQ-EDIT-101
- **Payload:** `FxModifierMove { document, sprite, layer, modifier: ModifierId, to_index: u32 }`; `to_index` is the index after the move, in `0..len`.
- **Result:** `ModifierReceipt`.
- **Errors:** err:layer.not_found, err:fx.modifier_not_found, err:fx.invalid_index
- **Undo:** One entry; undo restores the previous order.
- **Surfaces:** `ui:panel.fx_stack` drag handle, Alt+Up and Alt+Down; MCP `fx_modifier_move`; CLI `eidovra fx move`.

### cmd:fx.modifier_set — Set enablement, opacity or name

- **Satisfies:** REQ-EDIT-102
- **Payload:** `FxModifierSet { document, sprite, layer, modifier: ModifierId, enabled: Option<bool>, opacity: Option<u8>, name: Option<Option<ModifierName>> }`; at least one field is `Some`.
- **Result:** `ModifierReceipt`.
- **Errors:** err:layer.not_found, err:fx.modifier_not_found, err:fx.invalid_param
- **Undo:** One entry. Consecutive `opacity` changes of the same modifier issued by one slider drag are one entry (ARCH transaction coalescing of `ui` drags).
- **Surfaces:** `ui:panel.fx_stack` eye toggle, opacity field, name field; MCP `fx_modifier_set`; CLI `eidovra fx set`.

### cmd:fx.param_set — Set one effect parameter

- **Satisfies:** REQ-EDIT-103
- **Payload:** `FxParamSet { document, sprite, path: FxParamPath, value: FxParamValue }`; the generic form of every parameter edit, including the transform, mask density and smart frame mapping targets.
- **Result:** `ParamReceipt { path, previous: FxParamValue }`.
- **Errors:** err:layer.not_found, err:fx.modifier_not_found, err:fx.unknown_param, err:fx.invalid_param, err:fx.colour_mode_mismatch, err:fx.index_out_of_range
- **Undo:** One entry (coalesced per drag as above).
- **Surfaces:** `ui:panel.fx_stack` parameter fields; `ui:panel.fx_params` fields; MCP `fx_param_set`; CLI `eidovra fx param`.

### cmd:fx.modifier_set_mask — Attach or detach a per-effect mask

- **Satisfies:** REQ-EDIT-102
- **Payload:** `FxModifierSetMask { document, sprite, layer, modifier: ModifierId, mask: Option<MaskRef> }`
- **Result:** `ModifierReceipt`.
- **Errors:** err:layer.not_found, err:fx.modifier_not_found, err:fx.mask_not_found, err:fx.mask_cycle
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_stack` row "Mask" button; MCP `fx_modifier_set_mask`; CLI `eidovra fx mask`.

### cmd:fx.adjustment_create — Create an adjustment layer

- **Satisfies:** REQ-EDIT-104
- **Payload:** `FxAdjustmentCreate { document, sprite, placement: LayerPlacement, effect: FxEffect, name: LayerName, clip_to_below: bool }`; `effect` is one of the adjustment variants (`BrightnessContrast`, `HueSaturation`, `ColorCurve`, `Invert`, `GradientMap`, `Threshold`, `PaletteRemap`, `ReplaceColor`).
- **Result:** `LayerReceipt` (ASE) of the new layer of kind `Adjustment`.
- **Errors:** err:sprite.not_found, err:layer.invalid_placement, err:layer.limit_exceeded, err:fx.invalid_param, err:fx.not_supported_on_layer, err:validate.id_exhausted
- **Undo:** One entry; undo removes the layer and its state.
- **Surfaces:** `ui:menu.layer.new_adjustment`, `ui:panel.fx_stack` "New adjustment layer"; MCP `fx_adjustment_create`; CLI `eidovra fx adjustment`.

### cmd:fx.preset_save — Save the stack of a layer as a preset

- **Satisfies:** REQ-EDIT-107
- **Payload:** `FxPresetSave { document, sprite, layer, name: FxPresetName, replace: Option<FxPresetId> }`; `replace: Some` overwrites that preset, `None` creates one.
- **Result:** `PresetReceipt { preset: FxPresetId }`.
- **Errors:** err:layer.not_found, err:fx.preset_limit, err:fx.preset_not_found, err:fx.preset_name_invalid, err:fx.stack_empty
- **Undo:** One entry (the project library changes).
- **Surfaces:** `ui:panel.fx_stack` "Save as preset"; MCP `fx_preset_save`; CLI `eidovra fx preset save`.

### cmd:fx.preset_apply — Apply a preset to a layer

- **Satisfies:** REQ-EDIT-107
- **Payload:** `FxPresetApply { document, sprite, layer, preset: FxPresetId, mode: PresetApplyMode }`; `PresetApplyMode` is `Replace` (the stack becomes the preset) or `Append` (items added on top).
- **Result:** `ModifierReceipt` for the last added item.
- **Errors:** err:layer.not_found, err:fx.preset_not_found, err:fx.preset_mode_mismatch, err:fx.stack_full, err:fx.index_out_of_range
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_stack` preset menu; MCP `fx_preset_apply`; CLI `eidovra fx preset apply`.

### cmd:fx.preset_delete — Delete a preset

- **Satisfies:** REQ-EDIT-107
- **Payload:** `FxPresetDelete { document, preset: FxPresetId }`
- **Result:** `PresetReceipt`.
- **Errors:** err:fx.preset_not_found
- **Undo:** One entry; layers that were given the preset keep their copies (a preset is copied on apply, never referenced).
- **Surfaces:** `ui:panel.fx_stack` preset menu "Delete"; MCP `fx_preset_delete`; CLI `eidovra fx preset delete`.

## 7. Queries

### qry:fx.stack_get — Read the state of a layer

- **Satisfies:** REQ-EDIT-101
- **Parameters:** `{ document, sprite, layer }`
- **Result:** `FxLayerState` with the derived `reach: RasterRect` of the stack.
- **Errors:** err:layer.not_found

### qry:fx.params — List the addressable parameters

- **Satisfies:** REQ-EDIT-103
- **Parameters:** `{ document, sprite, layer: Option<Id<Layer>> }`; `None` lists every layer with state.
- **Result:** `Vec<ParamDescriptor { path: FxParamPath, kind, min, max, default, current: FxParamValue, interpolation, dangling: bool }>`, ordered by layer id, modifier index, then the order of §5.
- **Errors:** err:layer.not_found

### qry:fx.evaluate — Evaluate a stack

- **Satisfies:** REQ-EDIT-101
- **Parameters:** `{ document, sprite, layer, frame: Id<Frame>, rect: Option<RasterRect>, stop_after: Option<ModifierId>, overrides: Vec<(FxParamPath, FxParamValue)> }`; `stop_after` returns the buffer after that modifier (stack debugging); `overrides` is the value set the animation system supplies for the frame (INV-EDIT-101).
- **Result:** `FxEvaluation { pixels: PixelBuffer, rect: RasterRect, hash: ContentHash }`.
- **Errors:** err:layer.not_found, err:frame.not_found, err:fx.eval_area_exceeded, err:fx.modifier_not_found, err:fx.source_unavailable

### qry:fx.preset_list — List presets

- **Satisfies:** REQ-EDIT-107
- **Parameters:** `{ document, mode: Option<ColorModeKind> }`
- **Result:** `Vec<PresetSummary { id, name, item_count, mode: ColorModeKind }>` sorted by name then id.
- **Errors:** err:document.not_found

### qry:fx.grid_report — Pixel-grid warnings

- **Satisfies:** REQ-EDIT-102
- **Parameters:** `{ document, sprite, layer: Option<Id<Layer>> }`
- **Result:** `Vec<GridIssue { layer, where: FxParamTarget, kind: GridIssueKind, detail: SmolStr }>`; `GridIssueKind` is `FractionalScale`, `OffGridRotation`, `ResolutionMismatch`, `ReachClipped`.
- **Errors:** err:layer.not_found

## 8. Requirements

### REQ-EDIT-101 — One modifier stack for every layer kind
- **Statement:** Image, Group, Tilemap, Clone, Smart, Vector, Text and Adjustment layers hold one `ModifierStack` of at most `limit.fx_modifiers_per_stack_max` modifiers; evaluation follows §3 exactly, a reorder changes the result exactly as the order of application implies, and the stack never changes its source.
- **Priority:** must

#### AC-EDIT-101.1 — Order is the application order
- **Criterion:** For 500 random stacks of 2 to 6 modifiers on 500 random sources, `fx.evaluate` equals the left fold of `apply` in stack order; swapping two adjacent modifiers whose effects are the shadow and the outline gives a different buffer than the original order in at least one of the 500 cases, and the fold equals the evaluation after every swap. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_stack_case,
        holds(fx.evaluate_hash(C) == fx.fold_hash(C))).
evidence := sampled(gen.FxStackCase, 500).
```

#### AC-EDIT-101.2 — The source is untouched
- **Criterion:** After any sequence of 200 random `fx.*` commands on a layer, the layer's cels hash (the `ContentHash` of its cel pixel data) equals the hash before the sequence. Zero differences over 100 sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.fx_command_sequence,
        holds(fx.source_hash_after(S) == fx.source_hash_before(S))).
evidence := sampled(gen.FxCommandSequence, 100).
```

#### AC-EDIT-101.3 — Every layer kind accepts a stack
- **Criterion:** `cmd:fx.modifier_add` with an `Outline` succeeds on a layer of each of the 8 kinds and `qry:fx.stack_get` returns the stack; the 33rd modifier on any layer is `err:fx.stack_full`; the 8 adds on 8 kinds and the refusal are the whole case set.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, layer_kind_with_fx,
        holds(fx.add_outline_ok(K))) & holds(fx.add_beyond_limit_code() == Err("fx.stack_full")).
evidence := [exhaustive, concrete].
```

### REQ-EDIT-102 — Per-effect enablement, opacity, mask and the pixel rules
- **Statement:** Each modifier has `enabled`, `opacity` and an optional `mask`; the result follows `cover_i` of §4.2; no effect blurs or uses a sub-pixel position; an indexed stack follows §4.3 and a transparency follows §4.4.
- **Priority:** must

#### AC-EDIT-102.1 — Disabled and zero opacity are the identity
- **Criterion:** For 500 random stacks with one modifier disabled, and the same stacks with that modifier at opacity 0, the evaluation equals the evaluation with the modifier removed. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_stack_case,
        holds(fx.evaluate_hash(fx.with_disabled(C)) == fx.evaluate_hash(fx.without_modifier(C)))
        & holds(fx.evaluate_hash(fx.with_zero_opacity(C)) == fx.evaluate_hash(fx.without_modifier(C)))).
evidence := sampled(gen.FxStackCase, 500).
```

#### AC-EDIT-102.2 — Indexed output stays in the palette
- **Criterion:** For 1,000 random stacks of every effect on indexed sources with random palettes of 2 to 256 entries, every output index is below the palette length, no non-transparent pixel becomes the transparent index through an effect that does not name it, and no output pixel of a modifier at opacity 255 differs from the effect's own output. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_indexed_case,
        holds(fx.all_indices_below(C, palette_len(C))) & holds(fx.opaque_modifier_equals_effect(C))).
evidence := sampled(gen.FxIndexedCase, 1000).
```

#### AC-EDIT-102.3 — Indexed opacity is a dithered coverage
- **Criterion:** An indexed modifier at opacity 128 over a flat 8 by 8 region where the input and the effect differ everywhere takes the effect exactly in the pixels whose 4 by 4 Bayer rank is below 128 (32 of 64 pixels) and the input in the others.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.cover_count(128, 8, 8) == 32).
evidence := concrete.
```

#### AC-EDIT-102.4 — Off-grid report
- **Criterion:** `qry:fx.grid_report` for a layer with a transform of scale 1.5 and rotation 10 degrees returns exactly the issues `FractionalScale` and `OffGridRotation`, and no pixel of any layer changes by the call.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.grid_report_kinds(fx.fixture_scale_1_5_rot_10()) == [FractionalScale(), OffGridRotation()]).
evidence := concrete.
```

### REQ-EDIT-103 — Addressable, keyframeable parameters
- **Statement:** Every parameter of §5, the transform, the mask density and the smart frame mapping has an `FxParamPath`; `qry:fx.params` lists them all with kind, range and interpolation; `qry:fx.evaluate` accepts a value override set so that the animation system can evaluate a frame without a command; an override outside the range is clamped.
- **Priority:** must

#### AC-EDIT-103.1 — Every parameter is listed and settable
- **Criterion:** For every effect variant created with defaults, every row of §5 for that variant appears once in `qry:fx.params`, and `cmd:fx.param_set` with the listed `default` value succeeds and changes nothing. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, effect_variant,
        holds(fx.params_listed(E) == fx.catalogue_rows(E)) & holds(fx.set_default_changes_nothing(E))).
evidence := exhaustive.
```

#### AC-EDIT-103.2 — Override equals command
- **Criterion:** For 500 random stacks and random in-range parameter values, `qry:fx.evaluate` with an `overrides` entry equals the evaluation after `cmd:fx.param_set` of the same value, and an out-of-range override equals the evaluation with the clamped value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_param_case,
        holds(fx.evaluate_hash_override(C) == fx.evaluate_hash_after_set(fx.clamp_case(C)))).
evidence := sampled(gen.FxParamCase, 500).
```

### REQ-EDIT-104 — Adjustment layers
- **Statement:** A layer of kind `Adjustment` has no source; its stack is applied to the composite of the layers below it inside its parent (or only to the layer below when `clip_to_below`), its opacity, blend mode, mask and clip behave as for any layer, and its output never creates coverage where the backdrop is transparent.
- **Priority:** must

#### AC-EDIT-104.1 — Equals applying the effect to the backdrop
- **Criterion:** For 200 random sprites with an adjustment layer holding one adjustment, the flattened frame equals the flatten of the layers below, then the adjustment, then the layers above; with `clip_to_below` the adjustment affects only the layer below. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.adjustment_sprite_case,
        holds(fx.flatten_hash(S) == fx.reference_flatten_hash(S))).
evidence := sampled(gen.AdjustmentSpriteCase, 200).
```

#### AC-EDIT-104.2 — Transparent backdrop stays transparent
- **Criterion:** An adjustment layer over a fully transparent backdrop produces a fully transparent frame for each of the 8 adjustment variants.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, adjustment_variant, holds(fx.flatten_over_transparent_is_empty(E))).
evidence := exhaustive.
```

### REQ-EDIT-105 — Live outline and shadows
- **Statement:** `Outline` and `Shadow` (Drop, Outer, Inner) are live effects: they follow edits of the source and of the stack on the next evaluation, extend the layer bounds by their reach, write only the colour parameter, and obey §4.1 and §4.4.
- **Priority:** must

#### AC-EDIT-105.1 — Outline equals the destructive operation
- **Criterion:** For 300 random sources and parameters, the live `Outline` output equals the output of `cmd:image.outline` with the same colour, placement and shape applied to a copy of the source with `OutlineCorner::Sharp`, and with `Cut` differs only in the corner pixels. Zero differences outside the corner pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_outline_case,
        holds(fx.live_outline_hash(C) == fx.destructive_outline_hash(C))).
evidence := sampled(gen.FxOutlineCase, 300).
```

#### AC-EDIT-105.2 — Shadow geometry
- **Criterion:** A Drop shadow of offset (2, 3) and spread 1 of a single opaque pixel at (10, 10) on an empty 32 by 32 Rgba sprite writes the 3 by 3 block centred at (12, 13) behind the source; an Inner shadow of offset (1, 0) of a 5 by 5 opaque square colours exactly the left column of the square.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(fx.drop_shadow_pixels(fx.fixture_single_pixel(), 2, 3, 1) == fx.block(11, 12, 13, 14))
        & holds(fx.inner_shadow_pixels(fx.fixture_square_5(), 1, 0, 0) == fx.left_column(fx.fixture_square_5())).
evidence := [concrete, concrete].
```

#### AC-EDIT-105.3 — Dithered falloff adds no colour
- **Criterion:** For 200 random silhouettes with `Dithered { steps }`, the set of output colours of the layer is the union of the source colours and the shadow colour; ring `k` contains only pixels whose distance to the silhouette is at most `k`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_shadow_case,
        holds(fx.output_colours_subset(C)) & holds(fx.rings_within_distance(C))).
evidence := sampled(gen.FxShadowCase, 200).
```

### REQ-EDIT-106 — Gradient map, colour replacement and palette remapping
- **Statement:** `GradientMap` maps the input value of each pixel to a colour along its stops; `ReplaceColor` and `PaletteRemap` replace colours live; none changes the source; `PaletteRemap` and an indexed `GradientMap` use only palette indices.
- **Priority:** must

#### AC-EDIT-106.1 — Gradient map endpoints and monotonic input
- **Criterion:** For 300 random stop lists, input 0 maps to the first stop colour and input 255 to the last; for `invert` the two swap; in indexed mode with `dither` every output index is one of the two indices of the interval holding the input.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_gradient_case,
        holds(fx.gradient_endpoints_hold(C)) & holds(fx.gradient_indexed_in_interval(C))).
evidence := sampled(gen.FxGradientCase, 300).
```

#### AC-EDIT-106.2 — Replace and remap equal the destructive result and leave the source
- **Criterion:** The live `ReplaceColor` output equals `cmd:image.replace_color` on a copy for 300 random cases; a `PaletteRemap` of pairs (a to b) turns every pixel of index a into b and no other; removing the modifier restores the exact input.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.fx_replace_case,
        holds(fx.live_replace_hash(C) == fx.destructive_replace_hash(C)) & holds(fx.remap_exact(C)) & holds(fx.remove_restores(C))).
evidence := sampled(gen.FxReplaceCase, 300).
```

### REQ-EDIT-107 — Reusable effect presets
- **Statement:** A preset stores a copy of a stack; applying it copies the modifiers with new ids; presets are project data, listed by name, and applying one to a sprite of a different colour mode is refused.
- **Priority:** must

#### AC-EDIT-107.1 — Save, apply, round trip
- **Criterion:** For 200 random stacks, `fx_preset_save` then `fx_preset_apply` with `Replace` on an empty layer gives a stack equal to the original except for `ModifierId` values and `next_id`; applying to a sprite of another colour mode is `err:fx.preset_mode_mismatch`; the 257th preset is `err:fx.preset_limit`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.fx_stack_case,
        holds(fx.preset_round_trip_equal(S))) & holds(fx.preset_beyond_limit_code() == Err("fx.preset_limit")).
evidence := [sampled(gen.FxStackCase, 200), concrete].
```

### INV-EDIT-101 — Stack evaluation is pure
- **Statement:** `fx.evaluate` is a function of the source pixels, the `FxLayerState`, the palette, the frame and the override set; the result is identical on native and wasm32.
- **Verification:** property

### INV-EDIT-102 — A stack never changes its source
- **Statement:** No `fx.*` command writes a cel; only `cmd:fx.bake` and `cmd:fx.mask_apply` (with `confirm_lose` equal to the dry-run count) change source pixels.
- **Verification:** property

### INV-EDIT-103 — An indexed stack stays inside the palette
- **Statement:** Every output index of an evaluation in an indexed sprite is below the palette length.
- **Verification:** property

### INV-EDIT-104 — Neutral modifiers are the identity
- **Statement:** A disabled modifier and a modifier of opacity 0 do not change the result and do not change the evaluation area.
- **Verification:** property

## Tests

### TEST-EDIT-101 — Stack model
- **Verifies:** AC-EDIT-101.1, AC-EDIT-101.2, AC-EDIT-101.3, INV-EDIT-101, INV-EDIT-102
- **Method:** property tests against an independent fold of the effects, and a unit test of the limit.

### TEST-EDIT-102 — Per-effect controls and the pixel rules
- **Verifies:** AC-EDIT-102.1, AC-EDIT-102.2, AC-EDIT-102.3, AC-EDIT-102.4, INV-EDIT-103, INV-EDIT-104
- **Method:** property and unit tests over random stacks, palettes and sources.

### TEST-EDIT-103 — Parameters
- **Verifies:** AC-EDIT-103.1, AC-EDIT-103.2
- **Method:** exhaustive over effect variants and property over parameter values.

### TEST-EDIT-104 — Adjustment layers
- **Verifies:** AC-EDIT-104.1, AC-EDIT-104.2
- **Method:** property over random sprites, exhaustive over adjustment variants.

### TEST-EDIT-105 — Outline and shadows
- **Verifies:** AC-EDIT-105.1, AC-EDIT-105.2, AC-EDIT-105.3
- **Method:** property tests against the destructive command and concrete geometry fixtures.

### TEST-EDIT-106 — Gradient map, replace, remap
- **Verifies:** AC-EDIT-106.1, AC-EDIT-106.2
- **Method:** property tests.

### TEST-EDIT-107 — Presets
- **Verifies:** AC-EDIT-107.1
- **Method:** property and unit tests.

## Terms

- **Modifier stack** (`term:modifier-stack`): The ordered list of modifiers of one layer, evaluated bottom first over the layer's source.
- **Modifier** (`term:fx-modifier`): One effect of a stack with its own enablement, opacity and optional mask.
- **Adjustment layer** (`term:adjustment-layer`): A layer with no source whose stack is applied to the composite below it.
- **Effect preset** (`term:fx-preset`): A named copy of a stack stored in the project library.

## Generated cases of the criteria

### type:EditFxStackCase

- **Owner:** EDIT

```rust
/// A source, a palette mode and a stack (AC-EDIT-101.1, AC-EDIT-102.1, AC-EDIT-107.1).
pub struct EditFxStackCase { pub sprite: Id<Sprite>, pub layer: Id<Layer>, pub stack: ModifierStack, pub frame: Id<Frame> }
```

### type:EditFxCommandSequence

- **Owner:** EDIT

```rust
pub struct EditFxCommandSequence { pub layer: Id<Layer>, pub commands: Vec<FxCommand> }
```

### type:EditFxIndexedCase

- **Owner:** EDIT

```rust
pub struct EditFxIndexedCase { pub stack: ModifierStack, pub palette: Palette, pub source: PixelBuffer }
```

### type:EditFxParamCase

- **Owner:** EDIT

```rust
pub struct EditFxParamCase { pub stack: ModifierStack, pub path: FxParamPath, pub value: FxParamValue }
```

### type:EditAdjustmentSpriteCase

- **Owner:** EDIT

```rust
pub struct EditAdjustmentSpriteCase { pub sprite: Id<Sprite>, pub adjustment: Id<Layer>, pub clip_to_below: bool }
```

### type:EditFxOutlineCase

- **Owner:** EDIT

```rust
pub struct EditFxOutlineCase { pub params: OutlineParams, pub source: PixelBuffer }
```

### type:EditFxShadowCase

- **Owner:** EDIT

```rust
pub struct EditFxShadowCase { pub params: ShadowParams, pub source: PixelBuffer }
```

### type:EditFxGradientCase

- **Owner:** EDIT

```rust
pub struct EditFxGradientCase { pub params: GradientMapParams, pub palette: Palette, pub source: PixelBuffer }
```

### type:EditFxReplaceCase

- **Owner:** EDIT

```rust
pub struct EditFxReplaceCase { pub effect: FxEffect, pub palette: Palette, pub source: PixelBuffer }
```
