# Baking procedural output into editable pixels, and keeping manual corrections

Owner: SYN. Identifiers REQ-SYN-1430..1439, TEST-SYN-1430. Decisions: ADR-1404 (three-way correction merge). Related: `editor/non-destructive/bake.md` (geometry bake and `bake.raster_detach`, EDIT) and `editor/non-destructive/reconciliation.md`. This file covers raster output of a generator instance; EDIT's override layers continue to cover render bindings (3D and scene renders, `rendering/pixel-3d.md` section 7).

**Shared model (WG-6849 integration, ADR-1513).** The correction model, the pinned base, `BakeStamp`, frame identity and the five re-bake cases are defined once in `architecture/derived-content.md` §6. Here `BakeLink.base` is the `BakeStamp.base` object of the baked cel, and the three-way rule of §3 is case 2 of §6.5 (policy `PreserveCorrections`, the default); cases 3 to 5 (`KeepCel`, `Replace` with `confirm_lose_manual`, size or frame change) apply to a generator bake through `cmd:bake.rebake`. `cmd:generator.rebake` evaluates the instance and then runs `cmd:bake.rebake` on each linked cel. This file keeps only what is specific to generators: the link to the instance, the bake targets, the anchor and orphaned frames.

## 1. Targets

```rust
pub enum BakeTarget {
    /// One cel: `sprite`, `layer`, `frame`. A new layer is created when `layer` is None.
    Cel { sprite: Id<Sprite>, layer: Option<Id<Layer>>, frame: u32 },
    /// A frame range of one layer, one frame per evaluated frame_index; frames are added to the sprite when missing.
    Frames { sprite: Id<Sprite>, layer: Option<Id<Layer>>, first_frame: u32, count: u32, fps: Fraction, frame_start: i64 },
    /// A tileset: one tile per generated image of `tile_size`, in output order; or the tile map of `terrain_to_tiles`.
    Tileset { tileset: Id<Tileset>, tile_size: (u32, u32), first_tile: u32 },
    /// A new sprite holding the output as one frame or an animation.
    NewSprite { name: SmolStr, frames: u32, fps: Fraction },
}
```

A bake evaluates the instance (a job) and writes raster output. `Raster(Rgba)` writes an RGBA cel (indexed sprites map each pixel to the nearest palette index with the OKLab rule of ART and report `loss` if any pixel changed colour); `Material` output writes the colour channel to the target layer and each channel to the channel layer of the sprite's material group (`rendering/material-lighting.md` section 3) or creates them; `Field` is refused unless converted (`err:generator.output_not_raster`). Writing never changes the sprite size or frame durations except for `NewSprite` and the frames explicitly added by `Frames` (with the fps duration rounded to whole milliseconds by ANI time rules).

## 2. The bake link

```rust
pub struct BakeLink {
    pub id: Id<BakeLink>,                 // authored id (DATA prefix `bkl_`)
    pub source: BakeSource,               // what produced the pixels; a generator instance stays alive while linked (REQ-SYN-1406)
    pub target: BakeTarget,
    pub cels: Vec<LinkedCel>,             // one per baked cel or tile
    pub env_hash: ContentHash,            // EvalEnvironment of the last bake
    pub sources: ContentHash,             // run key of the last bake
}
pub enum BakeSource {
    Generator { instance: Id<GeneratorInstance>, output: SmolStr },
    /// A lighting bake (`rendering/material-lighting.md` section 6.1): the preset and the material group it lit.
    Lighting { preset: Id<LightingPreset>, group: Option<Id<MaterialGroup>>, time_start_us: i64, step_us: i64, parts: LightBakeParts },
}
pub struct LinkedCel {
    pub cel: CelRef,                      // sprite, layer, frame; or tileset and tile index
    pub frame_index: i64,                 // the graph frame_index the cel came from
    pub base: ContentHash,                // the generated pixels of the last bake, stored in the project object store (not the derived store)
    pub rect: RasterRect,                     // where the base was written, in cel coordinates
}
```

### type:CelRef

- **Owner:** SYN

```rust
/// What a linked cel is: a cel of a sprite, or one tile of a tileset.
pub enum CelRef {
    Cel { sprite: Id<Sprite>, layer: Id<Layer>, frame: u32 },
    Tile { tileset: Id<Tileset>, tile: u32 },
}
```

The `base` object is project data (kept, saved, content addressed, deduplicated), because the merge needs the previous generated pixels and the derived store may be cleared. A `BakeLink` is document state; its saved form is an owner question (ledger WG-6849-gen-1).

## 3. Regeneration and the correction rule

`cmd:generator.rebake` re-evaluates the instance and updates each linked cel by the **three-way pixel rule**. For each pixel position `p` of the union of the old `rect` and the new rect, with `B` the old base (or transparent outside it), `C` the current cel pixel (or transparent), `N` the new generated pixel (or transparent outside the new rect):

| # | Condition | Result | Counted as |
|---|---|---|---|
| 1 | `C == B` | `N` | regenerated |
| 2 | `C \== B` and `N == B` | `C` | correction kept |
| 3 | `C \== B` and `N \== B` and `C == N` | `C` | converged |
| 4 | `C \== B` and `N \== B` and `C \== N` | `C` | correction kept, source also changed (reported) |

Equality is on stored cel values (RGBA or index). The new base becomes `N` everywhere (so the next bake compares against the newest generated pixels). A pixel that the artist erased to transparent counts as a correction (`C \== B` when `B` was opaque). Rows 2 and 4 are the pixels the author changed; they are never overwritten. `qry:generator.bake_diff` lists them per cel as a mask and counts.

**Size and placement changes.** Pixels are matched by cel coordinates with the link's `anchor` (`TopLeft` default, or `Centre`; chosen at bake time). A correction pixel that lies outside the new rect is kept in the cel (the cel grows to hold it: cel bounds are the union) and counted `outside_new_rect`; nothing is cropped.

**Frames.** A frame whose `frame_index` is no longer produced (the range shortened) keeps its cel and the link entry marked `orphaned`; it is deleted only by an explicit `cmd:generator.bake_unlink` with `delete_orphans = true`, a destructive command whose `confirm_lose` must equal the orphan count (`architecture/derived-content.md` 6.7). Frames added are baked fresh.

**Tilesets.** The rule runs per tile image. A tile used by tile maps keeps its id; a tile whose generated content becomes identical to another tile is not merged automatically (tile ids are stable; merging is an explicit PXL tile operation).

**Unlinking.** `cmd:generator.bake_unlink` removes the link and its base objects; the pixels remain as plain raster. It is the only way a cel stops regenerating.

**Undo.** Every bake, rebake and unlink is one history entry restoring cels, link and base references exactly (base objects are content addressed and remain until garbage collection by reachability).

### INV-SYN-1430 — Corrections are never overwritten by a rebake

- **Statement:** After `cmd:generator.rebake`, every pixel with `C \== B` before the rebake has the same value after it, and every pixel with `C == B` equals the new generated pixel.
- **Verification:** property

```formal
statement := all(Case, syn.rebake_case,
        all(P, pixel_pos,
            holds(syn.cel_pixel(Case, P) \== syn.base_pixel(Case, P))
            => holds(syn.after_rebake_pixel(Case, P) == syn.cel_pixel(Case, P)))
        & all(P, pixel_pos,
            holds(syn.cel_pixel(Case, P) == syn.base_pixel(Case, P))
            => holds(syn.after_rebake_pixel(Case, P) == syn.new_pixel(Case, P)))).
evidence := universal.
```

### REQ-SYN-1430 — Baking creates editable pixels linked to their source

- **Statement:** A bake writes the output into the chosen target, records one `LinkedCel` per cel, loses no information silently (a colour change on an indexed target is reported as `loss` with the pixel count), and leaves the instance and its source unchanged.
- **Priority:** must

#### AC-SYN-1430.1 — Bake and link

- **Criterion:** Baking the fixture 32 x 32 instance to a new layer of frame 0 creates 1 cel whose pixels equal the evaluated output, records 1 `LinkedCel` with `base` equal to the output hash, and leaves the instance version unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("proc-gen-32x32-sprite")].
do := [Out is syn.bake_cel(Fixture)].
expect := [syn.cel_pixels(Out) == syn.output_pixels(Fixture), syn.linked_cel_count(Out) == 1, syn.instance_version(Out) == syn.instance_version(Fixture)].
```

#### AC-SYN-1430.2 — Indexed loss reported

- **Criterion:** Baking an RGBA output with 40 pixels whose colour is not in the indexed target palette reports `loss.changed_pixels == 40` and writes the nearest palette index for each of them.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.bake_loss_pixels(syn.fixture_indexed_bake_40_off_palette()) == 40).
evidence := concrete.
```

### REQ-SYN-1431 — Manual corrections survive regeneration

- **Statement:** `cmd:generator.rebake` applies the three-way pixel rule of section 3; it never changes a pixel whose current value differs from the previous generated base, and it reports the counts of regenerated, kept, converged and outside-rect pixels.
- **Priority:** must

#### AC-SYN-1431.1 — Worked example

- **Criterion:** A 4 x 1 cel with base `[A, B, C, D]`, current `[A, X, C, D]` and new generated `[A, B, E, D]` becomes `[A, X, E, D]`; the counts are regenerated 3, kept 1 (row 2), converged 0, kept with source changed 0.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.rebake_pixels(["A", "B", "C", "D"], ["A", "X", "C", "D"], ["A", "B", "E", "D"]) == ["A", "X", "E", "D"]).
evidence := concrete.
```

#### AC-SYN-1431.2 — Source change on a corrected pixel

- **Criterion:** With base `[A]`, current `[X]`, new `[Y]` the result is `[X]` and `qry:generator.bake_diff` reports 1 pixel with `source_also_changed = true`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.rebake_pixels(["A"], ["X"], ["Y"]) == ["X"])
        & holds(syn.diff_source_changed(["A"], ["X"], ["Y"]) == 1).
evidence := [concrete, concrete].
```

### REQ-SYN-1432 — Rebake never destroys data

- **Statement:** A rebake that would change nothing (current equals what the rule yields) writes no history entry; a rebake that fails (evaluation error, limit) leaves cels, link and bases unchanged; an instance with a link cannot be deleted; unlinking never changes pixels.
- **Priority:** must

#### AC-SYN-1432.1 — Failure is atomic

- **Criterion:** A rebake whose evaluation fails with `err:generator.limit_exceeded` leaves the document hash equal to the hash before the command in 100% of 200 generated failures.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, syn.failing_rebake_case,
        holds(syn.apply(syn.state(Case), syn.cmd_rebake(Case)) == Err("generator.limit_exceeded"))
        & holds(syn.document_hash(syn.state(Case)) == syn.document_hash(syn.after_failed(Case)))).
evidence := sampled(gen.FailingRebakeCase, 200).
```

### REQ-SYN-1433 — Bake targets: frames, tilesets, sheets

- **Statement:** `Frames` bakes one cel per requested `frame_index` using the loop declaration when present (a looping output needs `count == period_frames` or refuses with `err:generator.bake_loop_count`); `Tileset` bakes one tile per image; baked frames and tiles flow to export unchanged (`export/atlas-sheet.md`).
- **Priority:** must

#### AC-SYN-1433.1 — Loop frame count

- **Criterion:** Baking a 16-frame loop with `count = 15` fails with `err:generator.bake_loop_count` and the document is unchanged; with `count = 16` it creates 16 cels whose first and the evaluation at frame 16 are equal.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("proc-loop-16")].
do := [Bad is syn.bake_frames(Fixture, 15), Good is syn.bake_frames(Fixture, 16)].
expect := [syn.error(Bad) == Err("generator.bake_loop_count"), syn.cel_count(Good) == 16, syn.frame_hash(Fixture, 16) == syn.cel_hash(Good, 0)].
```

### TEST-SYN-1430 — Baking and corrections
- **Verifies:** AC-SYN-1430.1, AC-SYN-1430.2, AC-SYN-1431.1, AC-SYN-1431.2, AC-SYN-1432.1, AC-SYN-1433.1, INV-SYN-1430
- **Method:** property

## 4. Errors added

| Code | When | Details |
|---|---|---|
| `err:generator.output_not_raster` | the output is not `Raster`, `Material`, or a type with a conversion | `output`, `ty` |
| `err:generator.bake_loop_count` | `count` differs from the declared loop period | `count`, `period` |
| `err:generator.bake_target_invalid` | the target sprite, layer, frame, tileset or tile size is invalid or mismatched | `reason` |
| `err:generator.bake_link_not_found` | a link id does not exist | `link` |

## Terms (WG-6849)

- **Bake link** (`term:bake-link`): The sprite-level record that ties a baked cel, tile or frame to its generator instance and its pinned base pixels (`BakeLink`).
