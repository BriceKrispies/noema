# Parity gaps: Merge Down (Layer menu)

Owner: ASE (area ASE, parity gap files). Identifiers: REQ-ASE-821 to REQ-ASE-823 and TEST-ASE-821 to TEST-ASE-823. Decisions: ADR-1157.
The command is in the `layer` namespace (contracts §9.1), whose owner is ASE; the layer tree, cels and lock table it uses are in `structure/layers.md`, `structure/cels.md` and `structure/types.md`.

Sources, fetched 2026-12-08: the pixel editor Layers page (https://www.pixel-editor.org/docs/layers/, baseline source S17) describes Properties (Shift+P), Visible (Shift+X), Locked, Continuous,
New Layer (Shift+N), New Tilemap Layer (Space+N), Convert To Background, Layer and Tilemap, New Layer from Selection (Ctrl+J copy, Ctrl+Shift+J cut) and layer groups, and it does not describe Merge Down.
The page https://www.pixel-editor.org/docs/layer-menu/ answers 404. A third-party mirror of the application documentation states that Merge Down is reached from the Layer menu or the layer context menu with
Ctrl+E (Cmd+E on macOS); that is not an official source, so the behaviour below is an Eidovra decision (ADR-1157) and the chord is not bound by default (§2).
Every Layer menu entry that the Layers page names already has a row in `traceability/pixel-editor-parity.md` section 4.4; Merge Down is the only entry of the Layer menu that the specification lacked.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-821 | Merge Down composites the active layer into the layer below |
| Requirement | REQ-ASE-822 | Merge Down refusals: kinds, locks, visibility, reference and derived layers |
| Requirement | REQ-ASE-823 | Merge Down with linked cels, one undo entry and ids |
| Command | cmd:layer.merge_down | Merge a layer into the layer below it |

## 2. Command

**Decision predicates of §2.** `layer.exists(State, Document, Sprite, Layer)` holds when the layer is in the sprite. `layer.has_no_target(State, Document, Sprite, Layer)` holds when `Layer` has no sibling directly below it in its parent list. `layer.merge_kind_refused(State, Document, Sprite, Layer)` holds when the source or the target is a group or a tilemap layer. `layer.pair_reference`, `layer.pair_derived`, `layer.pair_locked` and `layer.pair_hidden` hold when the source or the target has the reference flag, the derived flag, is locked, or is not visible. `layer.merge_authored(State, Document, Sprite, Layer)` is the authored pixel total of the sprite after the merge. The first three checks are the document, the sprite and the layer, which every command that takes a document makes first (`structure/sprite.md` AC-ASE-497.2); the remaining rows follow the order that the Refusals paragraph of §2 states.

### type:LayerCommand — Payload enum of the `layer` namespace

- **Owner:** ASE

One variant per `cmd:layer.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum LayerCommand {
    MergeDown { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> },
    Create { document: Id<Document>, sprite: Id<Sprite>, kind: LayerKind, name: LayerName, placement: LayerPlacement, flags: LayerFlags, opacity: u8, blend: BlendMode },
    Delete { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> },
    Duplicate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, placement: LayerPlacement },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, patch: LayerPatch },
    Move { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, placement: LayerPlacement },
    Group { document: Id<Document>, sprite: Id<Sprite>, layers: Vector<Id<Layer>>, group_name: LayerName },
    Ungroup { document: Id<Document>, sprite: Id<Sprite>, group: Id<Layer> },
    ConvertBackground { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, to: BackgroundTarget },
    ConvertToTilemap { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, tileset_name: TilesetName, grid: Grid },
    Solo { document: Id<Document>, sprite: Id<Sprite>, layers: Vec<Id<Layer>> },
}
```

### cmd:layer.merge_down — Merge a layer into the layer below

- **Satisfies:** REQ-ASE-821, REQ-ASE-822, REQ-ASE-823
- **Gating:** REQ-ASE-497, REQ-ASE-821, REQ-ASE-822, REQ-ASE-823
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Payload:** `LayerMergeDown { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`. `layer` is the upper layer (the source). The target is the sibling directly below it in the same parent list (`structure/layers.md` §1); the command never crosses a group boundary.
- **Result:** `LayerMergeReceipt { target: Id<Layer>, removed_layer: Id<Layer>, changed_cels: Vec<Id<Cel>>, created_cels: Vec<Id<Cel>>, removed_cels: u32 }`. `changed_cels` and `created_cels` are in ascending frame order.
- **Errors:** err:sprite.not_found, err:document.not_found, err:layer.not_found, err:layer.merge_no_target, err:layer.not_image, err:layer.locked, err:layer.merge_hidden, err:layer.merge_reference, err:layer.merge_derived, err:sprite.pixel_budget_exceeded
- **Undo:** Undoable as one history entry (REQ-ASE-823). Undo restores the source layer, its cels and ids, and every changed or removed target cel.
- **Surfaces:** UI: `ui:panel.timeline` layer header menu and the Layer menu entry Merge Down (the menu row is requested from the UI owner, DEF-UI-R8-780), with no default chord because `Mod+E` is `cmd:sprite.export_file` (`shortcuts/index.md` §5); MCP tool `layer_merge_down`; CLI `eidovra layer merge-down`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-ASE-497` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-ASE-497`, `REQ-ASE-821` |
| 3 | `(\+ layer.exists(State, Document, Sprite, Layer))` | `err:layer.not_found` | `REQ-ASE-821` |
| 4 | `layer.has_no_target(State, Document, Sprite, Layer)` | `err:layer.merge_no_target` | `REQ-ASE-822` |
| 5 | `layer.merge_kind_refused(State, Document, Sprite, Layer)` | `err:layer.not_image` | `REQ-ASE-822` |
| 6 | `layer.pair_reference(State, Document, Sprite, Layer)` | `err:layer.merge_reference` | `REQ-ASE-822` |
| 7 | `layer.pair_derived(State, Document, Sprite, Layer)` | `err:layer.merge_derived` | `REQ-ASE-822` |
| 8 | `layer.pair_locked(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-ASE-822`, `REQ-ASE-823` |
| 9 | `layer.pair_hidden(State, Document, Sprite, Layer)` | `err:layer.merge_hidden` | `REQ-ASE-822` |
| 10 | `layer.merge_authored(State, Document, Sprite, Layer) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 11 | `true` | `ok(layer.merged_state(State, Document, Sprite, Layer), layer.merge_receipt(State, Document, Sprite, Layer), [])` | `REQ-ASE-821`, `REQ-ASE-823` |

**Semantics.** Let `S` be the source layer and `T` the target layer. For each frame `f` of the sprite:

1. If `S` has no cel at `f`, the target is unchanged at `f`.
2. If `S` has a cel `s` at `f` (a linked cel is read through its holder, `structure/cels.md` §5) and `T` has an image cel `t` at `f`, the new pixels of `t` are the RAS composite of the pixels of `s` over the pixels of `t` over the rectangle that is the union of the two cel bounds, with
   `CompositeParams { cel_opacity: s.opacity, layer_opacity: S.opacity, blend: S.blend }` through `composite_buffer` (`raster/compositing.md` §7). `t` takes the union rectangle as its bounds, keeps its own cel opacity, z-index and user data, and its `position` becomes the top-left of the union.
3. If `S` has a cel `s` at `f` and `T` has no cel at `f`, a new image cel is created on `T` with the bounds of `s`, `position` of `s`, cel opacity 255, z-index 0 (the creation rule of `structure/cels.md` §4), and pixels equal to the composite of `s` over an empty buffer with the same parameters as step 2.
4. In an Indexed sprite, steps 2 and 3 use `flatten` with the Indexed rule (`raster/compositing.md` §8.6) over the two layers in bottom-to-top order, `T` with `CompositeParams::OPAQUE_NORMAL` and `S` with the parameters of step 2, because `composite_buffer` refuses Indexed buffers. A pixel covered by no cel keeps the transparent index.
5. A background target stays opaque: the composite over an opaque pixel is opaque (REQ-ASE-423).

After all frames, the source layer and its cels are removed. The target layer keeps its id, name, flags, opacity, blend mode and user data; the source's name and properties are discarded. The merge writes the target
cels of the frames in which `S` has a cel and nothing else. When `T` has opacity 255, blend `Normal` and every changed cel has opacity 255, the flatten of the sprite is unchanged by the merge; in every other case the merged
pixels follow steps 2 to 4 and the flatten may differ, because the pixel editor's own rule is not documented (ADR-1157).

Refusals are decided before any change, in this order: `err:layer.not_found`; `err:layer.merge_no_target` when `S` has no sibling below it; `err:layer.not_image` when `S` or `T` is a group or a tilemap layer;
`err:layer.merge_reference` when either has the reference flag; `err:layer.merge_derived` when either has the derived flag; `err:layer.locked` when either is locked (the merge edits the pixels of `T` and removes `S`, so the lock table of
`structure/layers.md` §4.1 gains the row in §5); `err:layer.merge_hidden` when either is not visible; then `err:sprite.pixel_budget_exceeded` when a union rectangle exceeds the pixel budget of REQ-ASE-499.

## 3. Requirements

### REQ-ASE-821 — Merge Down composites the active layer into the layer below

- **Statement:** `cmd:layer.merge_down` replaces, in every frame where the source layer has a cel, the target pixels by the RAS composite of the source over the target with the source's layer opacity, cel opacity and blend mode, removes the source layer, and leaves the target layer's properties and the target cels of the other frames unchanged.
- **Priority:** must

#### AC-ASE-821.1 — Pixels equal the RAS composite

- **Criterion:** For 500 generated sprites (RGBA, Grayscale and Indexed, 1 to 6 frames, random cel positions, 19 blend modes, random layer and cel opacities) the merged target cel of each frame equals the reference composite of step 2, 3 or 4 of §2 on every pixel, and the bounds equal the union rectangle. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(array.all(frame_order(ase.before(K)),
                F => ase.cel_at(ase.after(K), layer.merge_target(ase.before(K), layer(command(K))), F)
                     == layer.merge_cel(ase.before(K), layer(command(K)), F)))).
evidence := sampled(gen.MergeSprite, 500).
```

#### AC-ASE-821.2 — Flatten is preserved in the exact case

- **Criterion:** For 500 generated sprites whose target has opacity 255, blend `Normal` and cel opacity 255 in every frame, `flatten` of the sprite before and after the merge is identical on every frame. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        (holds(opacity(map.get(layers(ase.before(K)), layer.merge_target(ase.before(K), layer(command(K))))) == 255
               and blend(map.get(layers(ase.before(K)), layer.merge_target(ase.before(K), layer(command(K))))) == Normal()
               and array.all(map.values(cels(ase.before(K))),
                     C => layer(C) \== layer.merge_target(ase.before(K), layer(command(K))) or opacity(C) == 255)))
        => holds(array.all(frame_order(ase.before(K)),
                 F => image.ras_flatten_frame(ase.after(K), F, false) == image.ras_flatten_frame(ase.before(K), F, false)))).
evidence := sampled(gen.MergeExactTarget, 500).
```

#### AC-ASE-821.3 — Target properties and untouched frames

- **Criterion:** After a merge of 300 generated sprites, the target layer's id, name, flags, opacity, blend and user data equal their values before, the cels of frames where the source had no cel are equal by `PartialEq`, and the source layer id and its cels no longer exist. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(map.get(layers(ase.after(K)), layer.merge_target(ase.before(K), layer(command(K))))
              == map.get(layers(ase.before(K)), layer.merge_target(ase.before(K), layer(command(K)))))
        & holds(array.all(frame_order(ase.before(K)),
                F => ( array.any(map.values(cels(ase.before(K))), C => layer(C) == layer(command(K)) and frame(C) == F)
                       -> true
                       ; ase.cel_at(ase.after(K), layer.merge_target(ase.before(K), layer(command(K))), F)
                         == ase.cel_at(ase.before(K), layer.merge_target(ase.before(K), layer(command(K))), F) )))
        & holds((\+ map.has(layers(ase.after(K)), layer(command(K))))
                and array.all(map.values(cels(ase.after(K))), C => layer(C) \== layer(command(K))))).
evidence := sampled(gen.MergeSprite, 300).
```

### REQ-ASE-822 — Merge Down refusals: kinds, locks, visibility, reference and derived layers

- **Statement:** The command refuses, without changing the state, a source with no sibling below it, a group or tilemap layer on either side, a reference or derived layer on either side, a locked layer on either side and a hidden layer on either side, with the codes and in the order of §2.
- **Priority:** must

#### AC-ASE-822.1 — Every refusal

- **Criterion:** A table of one row per refusal code of §2, each built on a generated sprite that satisfies exactly one refusal condition, returns the stated code and leaves the sprite equal by `PartialEq` and the history length unchanged; a row with two conditions returns the code that comes first in the order of §2. 100 of 100 runs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, ase.merge_refusal_row,
        holds(cmd.apply(state(R), command(R)) == Err(code(R))
              and ase.after(R) == ase.before(R)
              and history.length(cmd.after(state(R), command(R)), document(command(R))) == history.length(state(R), document(command(R))))).
evidence := exhaustive.
```

#### AC-ASE-822.2 — Background target and first layer

- **Criterion:** Merging the layer directly above a background layer succeeds and the background cels stay fully opaque in every frame; merging the background layer itself returns `err:layer.merge_no_target`, and merging the bottom layer of a group returns `err:layer.merge_no_target` even when a layer exists below the group. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(result.is_ok(cmd.apply(state(K), command(K)))
              and array.all(map.values(cels(ase.after(K))),
                    C => layer(C) \== layer.merge_target(ase.before(K), layer(command(K))) or image.fully_opaque(image.cel_image(C)))))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("layer.merge_no_target")))
    & all(K, ase_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("layer.merge_no_target"))).
evidence := [sampled(gen.MergeAboveBackground, 100), sampled(gen.MergeBackgroundLayer, 100), sampled(gen.MergeGroupBottomLayer, 100)].
```

### REQ-ASE-823 — Merge Down with linked cels, one undo entry and ids

- **Statement:** A target cel that is linked is made independent in the frames the merge writes, and the other cels of its link group keep the old pixels through re-homing (`structure/cels.md` §5.3); the merge is one history entry; ids are never reissued.
- **Priority:** must

#### AC-ASE-823.1 — Linked target cels

- **Criterion:** For 300 generated sprites where the target layer has link groups spanning several frames and the source has cels in a subset of those frames, the target cels of frames outside the subset still show their pre-merge pixels, the cels of frames inside the subset hold the composite, and INV-ASE-402 holds on the result. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(array.all(frame_order(ase.before(K)),
                F => ( array.any(map.values(cels(ase.before(K))), C => layer(C) == layer(command(K)) and frame(C) == F)
                       -> image.cel_image(ase.cel_at(ase.after(K), layer.merge_target(ase.before(K), layer(command(K))), F))
                          == image.cel_image(layer.merge_cel(ase.before(K), layer(command(K)), F))
                       ; image.cel_image(ase.cel_at(ase.after(K), layer.merge_target(ase.before(K), layer(command(K))), F))
                         == image.cel_image(ase.cel_at(ase.before(K), layer.merge_target(ase.before(K), layer(command(K))), F)) )))
        & holds(cel.links_valid(ase.after(K)))).
evidence := sampled(gen.LinkedTargetMerge, 300).
```

#### AC-ASE-823.2 — Undo and redo

- **Criterion:** For 300 generated merges, one `cmd:history.undo` restores a sprite equal by `PartialEq` to the sprite before the merge (source layer and cel ids included), and one redo restores the sprite after the merge; the history grows by exactly one entry. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(300, merges(cmd("cmd:layer.merge_down")))].
do := [cmd("cmd:layer.merge_down"), cmd("cmd:history.undo"), cmd("cmd:history.redo")].
expect := [sprite_after_undo == sprite_before_merge, sprite_after_redo == sprite_after_merge, history_length_after_merge - history_length_before_merge == 1].
```

## 4. Tests

### TEST-ASE-821 — Verification of the merge composite

- **Verifies:** AC-ASE-821.1, AC-ASE-821.2, AC-ASE-821.3
- **Method:** property test against a reference implementation of §2 steps 1 to 5 that calls `composite_buffer` and `flatten` directly.

### TEST-ASE-822 — Verification of the refusals

- **Verifies:** AC-ASE-822.1, AC-ASE-822.2
- **Method:** table unit test, one row per code, with a state-equality check after each refused command.

### TEST-ASE-823 — Verification of linked cels and undo

- **Verifies:** AC-ASE-823.1, AC-ASE-823.2
- **Method:** property test over generated link groups with `INV-ASE-402` checked after each command, and a replay test of undo and redo.

## 5. Changes to other tables, and errors

The lock table of `structure/layers.md` §4.1 gains one row: `cmd:layer.merge_down` refuses a locked source or target (`err:layer.locked`), reason: it edits the target pixels and removes the source. Part C owns that table; the row is stated
here and is raised as DEF-ASE-R8-781 for `structure/layers.md` and `structure/errors.md` to list the new codes.

| Code | Meaning | Returned by |
|---|---|---|
| `err:layer.merge_no_target` | The source layer has no sibling below it in its parent list. | `cmd:layer.merge_down` |
| `err:layer.merge_hidden` | The source or the target layer is not visible. | `cmd:layer.merge_down` |
| `err:layer.merge_reference` | The source or the target layer has the reference flag. | `cmd:layer.merge_down` |
| `err:layer.merge_derived` | The source or the target layer has the derived flag. | `cmd:layer.merge_down` |
