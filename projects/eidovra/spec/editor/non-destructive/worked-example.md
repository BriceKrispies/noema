# EDIT worked example: SCN-01 (creature synthesis, reconciliation step)

Owner: EDIT. Brief section 21, scenario "Creature synthesis": generate a patterned quadruped, manually modify its coloration,
regenerate its anatomy, reconcile the modifications, test the walking animation and export. This file specifies the EDIT
steps of that workflow exactly. Generation (SYN), skeleton and walking test (RIG, ANI) and export (EXP) are specified by
their owners; this file names the values EDIT consumes from them.

## 0. Starting state

The identifiers in this example (`prj_ZOO`, `doc_QUAD`, `rbd_IDLE_FRONT`, `ovl_PAINT`, `nod_…QUAD_TORSO`, `cfl_…` and
similar) are illustrative labels, not canonical text. Each label stands for one identifier in the canonical form of
`data-model/prefixes.md` (`<prefix>_` followed by 26 Crockford base32 characters). The label is used for readability only, and
the conformance fixtures of VER map each label to its canonical value. The replica of the author's session is `rep_A`.
The scenario is `SCN-01` (`reference-scenarios/SCN-01-creature-synthesis.md`), which traces it step by step; this file gives the EDIT values.

| Item | Value |
|---|---|
| Project | `prj_ZOO`, open |
| Document | `doc_QUAD` (sprite and render bindings `rbd_IDLE_FRONT`, `frame_range` `[0, 3]` over a sprite of 4 frames, view 96 x 64 px at zoom 1) |
| Asset | `ast_QUAD`, root `nod_…QUAD_ROOT` (generated, provenance `Generated`) |
| Generator instance | `gin_QUAD`, generator `gen_quadruped`, pinned version 1, seed `7` |
| Effective parameters | `leg_length = 0.60` (metres), `leg_joints = 2`, `pattern = "dapple"` (instance overrides; the other parameters take version defaults) |
| Parts used | torso `PartId(3)` (Patch surface, extent 0.90 x 0.60 m), front-left lower leg `PartId(7)` (Periodic, extent 0.12 x 0.20 m), front-left paw `PartId(8)` (Patch, extent 0.10 x 0.10 m) |
| Generated nodes used | `nod_…QUAD_TORSO`, `nod_…QUAD_LEG_FL_LOWER`, `nod_…QUAD_PAW_FL`, `nod_…QUAD_LEG_FL_KNEE` (exists only when `leg_joints = 2`) |
| Derived key of the lower leg | `DerivationKey { generator_instance: gin_QUAD, node_path: [leg, front, left, lower], semantic_key: "leg.front.left.lower", ordinal: 0 }` |
| Layers | none |

The derived ids are `Id::derived(key)` (contracts §6.3). Changing `leg_length` keeps all of them (ADR-0007).

## 1. Generate

1. The author evaluates `gin_QUAD`. SYN runs the evaluation job (contracts §14); the output is stored in the derived store
   under the instance's run key. The effective tree is now available (`qry:override.effective_hash` answers).
2. Before the first override, the effective hash is `H0`. No layer exists.

## 2. Manual coloration (surface space)

The coloration is a surface override, so it is anchored to the part's surface parameters and not to a position.

### 2.1 Create the layer

`cmd:override.layer_create { project: prj_ZOO, document: doc_QUAD, name: "coat-paint", host: Asset(ast_QUAD) }`
returns `LayerCreated { layer: ovl_PAINT }`. Undo removes the layer.

### 2.2 Torso pattern region

`cmd:override.entry_add { layer: ovl_PAINT, input: OverrideEntryInput {` 

```rust
anchor: EditAnchor::Surface { node: nod_…QUAD_TORSO, part: PartId(3), u: 0.25, v: 0.0 },
payload: OverridePayload::Surface(SurfaceRegionEdit {
    rect: SurfaceRect { u0: 0.25, v0: 0.0, u1: 0.75, v1: 0.5 },
    attr: SurfaceAttr::Ramp { ramp: RampId("fur-dark"), step: 2 },
}),
```

Result: `EntryAdded { layer: ovl_PAINT, entry: (rep_A, 1), state: Active }`. The record stores the derived key of the torso and
`surface: (Patch, (0.90, 0.60))`.

Validation performed: `0 <= 0.25 < 0.75 <= 1`, `0 <= 0.0 < 0.5 <= 1`, widths above `SURFACE_MIN_WIDTH`, ramp `fur-dark` has more
than 2 steps (ART). The anchor's `(u, v)` equals the rectangle's minimum corner, which is required by model.md §4 (SurfaceRegionEdit) and INV-EDIT-011.

### 2.3 Leg region

The same operation on `nod_…QUAD_LEG_FL_LOWER`, part `PartId(7)`, rectangle `(0.0, 0.0)`–`(1.0, 0.8)`, ramp `fur-dark` step 2,
gives `entry (rep_A, 2)`. A rectangle that spans the whole `u` range is allowed on a Periodic part because it does not wrap (`u1 = 1`).

### 2.4 Shape touch-up on the paw (geometry space)

Layer `ovl_SHAPE`, host `Asset(ast_QUAD)`, entry `(rep_A, 1)`: anchor `Surface { node: nod_…QUAD_PAW_FL, part: PartId(8), u: 0.5, v: 0.5 }`,
payload `Geometry(GeometryOffset { radius_m: 0.05, delta_m: (0.0, -0.01, 0.0), falloff: Smooth })`. The paw is pressed 1 cm into
the ground. The centre is evaluated on the tier-0 mesh of the paw by `mesh_surface_point` (cross-area GEO-1; precedence.md §3.2 step 2b),
so it does not move with any other offset on the same paw.

### 2.5 Pixel touch-up (pixel space)

Layer `ovl_PIXEL`, host `Binding(rbd_IDLE_FRONT)`. `cmd:override.pixel_paint { layer: ovl_PIXEL, binding: rbd_IDLE_FRONT, frame: 0,
patch: PixelPatch { pixels: <12 indexed pixels at (40..44, 30..33)>, coverage: <the same 12 pixels>, mode: Replace } }`
returns `PixelPainted { entry: (rep_A, 1), state: Active, tiles_written: 1 }`. The entry records `view_hash(rbd_IDLE_FRONT)`.

State after section 2: layers `ovl_PAINT` (2 entries), `ovl_SHAPE` (1), `ovl_PIXEL` (1); no conflicts; `EffectiveHash = H1`.
The derived render changes in the torso and legs (tier 3) and at the paw (tier 2); the 12 pixels replace the render (tier 4).

## 3. Dry run of the regeneration

`cmd:generator.instance_set_params` with `DryRun` and `set: { leg_length: 0.90 }` returns the effect list of `Execute`: one
`GeneratorEval` job for the instance's new run key (SYN). It returns no EDIT outcome, because the output that EDIT would reconcile does not
exist before the job completes, and the step `edit.reconcile` leaves the layers of `ast_QUAD` as they are while that output is absent
(reconciliation.md §1 item 2, AC-EDIT-012.3). No state changes. The author sees the effect of the change on the overrides only after the
output is stored (section 4).

## 4. Regenerate anatomy with longer legs

`cmd:generator.instance_set_params { document, instance: gin_QUAD, set: { leg_length: 0.90 }, unset: [] }` (SYN) stores the new
parameter overrides and requests the job. The conflict map is unchanged by this command. When the job completes, `cmd:effect.result` stores
the new output in the derived store, and the step `edit.reconcile` of that transition reconciles `doc_QUAD` against the new `BaseTree` of
`ast_QUAD` (ADR-0518). SYN evaluates the new output. The derived ids of the legs, paws, torso and knees are the same as before, because the semantic keys
and ordinals are the same (SYN seeds-and-keys.md; `leg_length` is not part of a derived id, contracts §6.3).

The post-transition reconciliation of the `cmd:effect.result` transition (reconciliation.md §1 and §4) produces:

| Entry | Anchor resolution | Stretch | Result |
|---|---|---|---|
| `ovl_PAINT` 1 (torso region) | node resolves; part 3 present; kind Patch equal; extent unchanged `(0.90, 0.60)` | ratio 1.0 | Active; record unchanged |
| `ovl_PAINT` 2 (leg region) | node resolves; part 7 present; kind Periodic equal; extent `(0.12, 0.20)` → `(0.12, 0.30)` | ratio on `v` against the acceptance baseline `(0.12, 0.20)` is 1.5, inside `[0.5, 2.0]` | Active; record unchanged, so `(0.12, 0.20)` stays the stretch baseline (ADR-0511) |
| `ovl_SHAPE` 1 (paw geometry) | node resolves; mesh present; `mesh_surface_point` succeeds | not applicable | Active; the offset is applied to the new paw mesh |
| `ovl_PIXEL` 1 (pixel 12 px) | binding resolves; frame 0 in `frame_range` `[0, 3]`; `view_hash` unchanged (camera and view size unchanged) | not applicable | Active; pixels re-applied at the same raster positions |

Result: no conflict (`ReconcileOutcome { changed: false }`, since no entry state or conflict changes; `cmd:effect.result` returns `()`, so the author reads the result with `qry:conflict.list`). The effective hash is `H2`.

What the author sees: the pattern is still on the torso and on the legs, which are now longer; the 12 pixels still sit at the same
raster position, now over the new silhouette. Nothing was discarded (INV-EDIT-004).

Why the coloration survives: the colour is a ramp step (ADR-0504), and the region is a surface rectangle, so the rectangle keeps
its `(u, v)` on the same part. The longer leg is a different geometric shape, but the same surface coordinates, so the pattern
is reprojected through the surface (ADR-0502).

## 5. Reconcile check and the walking test

The reconcile step needs no author action. The author checks `qry:conflict.list { document: doc_QUAD }` and receives an empty list.
The walking animation (ANI, RIG) is tested by the owners; EDIT's contribution is AC-EDIT-017.1: the surface entries of the legs
move with the skinned leg surface during the walk cycle.

## 6. Failure branch: a removed joint

The author then sets `leg_joints = 1` (`cmd:generator.instance_set_params`). When the new output is stored (`cmd:effect.result`), the knee `nod_…QUAD_LEG_FL_KNEE` no longer exists in the `BaseTree` of `ast_QUAD`.
Assume the author had put a geometry offset on the knee in `ovl_SHAPE` (entry `(rep_A, 2)`, a Surface anchor on the knee node).

Reconciliation (against the `BaseTree`, so the unresolved Active entry is a reconciliation input and not an error, AC-EDIT-013.8):

1. Entry `ovl_SHAPE` 2: node absent. Candidate search (reconciliation.md §3) looks for generated nodes of `gin_QUAD` with semantic key
   `leg.front.left.knee`. There are none, so the kind is `AnchorRemoved` with `candidates = []`.
2. The entry is `Parked`. Conflict `cfl_…` is created with `old_anchor` the knee surface anchor, `candidates = []`, `preview` with
   `old_position_m = None` and `candidate_positions_m = []`, and `last_good = Some(Geometry(...))`.
3. The paw and leg entries are unaffected.

The author has three options (conflicts-commands.md):

| Option | Command | Result |
|---|---|---|
| Restore the joint | `cmd:generator.instance_set_params { set: { leg_joints: 2 } }` | The knee's derived id recurs; reconciliation closes the conflict and the entry is Active again (reconciliation.md §4.1). No command on the conflict is needed. |
| Keep it for later | `cmd:conflict.keep` | `acknowledged = true`; the entry stays `Parked` and is not applied. |
| Drop the edit | `cmd:conflict.discard` | The entry and the conflict are removed; undo restores both. |

A `Bake` option is not offered: `AnchorRemoved` is not bakeable (model.md §7.1), because the knee has no authored target.

## 7. Failure branch: a moved segment

If a change adds a second lower-leg segment with the same semantic key and ordinal 1, the existing lower-leg entries keep their ids
(ordinal 0 is unchanged) and resolve. An entry anchored to an ordinal-1 node that was removed would be `AnchorMoved` with the
ordinal-0 node as a candidate. It is never applied automatically (AC-EDIT-011.3); the author chooses `cmd:conflict.reanchor`
with that candidate, or discards it.

## 8. Bake of the shape edit, and undo

`cmd:bake.layer { layer: ovl_SHAPE }` on the state of section 4 (no conflicts; geometry only; the layer is enabled and no other
layer has a Geometry or Transform entry on the paw, so `err:bake.shared_node` does not apply). The closure of the paw (bake.md
§2.1) is stored as `Baked`: its generated ancestors (the lower leg, the upper leg, the torso and the root, in this scenario),
the paw itself, and the generated subtree of the paw. The `bake.layer` preview lists them as `frozen_nodes` (bake.md §7).
Their stored values are the tier-0 values; the offset is applied to the stored paw mesh in the order of precedence.md §3.2, and
the layer is removed. The effective hash is still `H2` (INV-EDIT-009); the check `err:bake.hash_mismatch` would have refused the
bake otherwise.

Freeze consequence: after this bake, a later `leg_length` change no longer changes the frozen ancestors or the paw, so their stored
geometry and transforms stay bit-identical (AC-EDIT-019.3). The `ovl_PAINT` entries anchored to the frozen torso and leg nodes
keep applying to the stored copies, as precedence.md §4 states, but they no longer follow the regenerated anatomy. The author
sees this in the preview before confirming. Undo restores the layer, the entries and the unbaked provenance in one step
(AC-EDIT-022.1).

`ovl_PAINT` and `ovl_PIXEL` are not baked: a Surface payload and a Pixel payload are not bakeable by `bake.layer` (ADR-0505,
ADR-0506). They remain overrides.

## 9. Export handoff

EXP receives the effective asset with `EffectiveHash = H2` (or the hash after the bake, which is the same). Surface attributes and
pixel overrides are exported as part of the render-based outputs (REN, EXP); the geometry and transform state is exported from the
effective tree. EXP must use `qry:override.effective_hash` to label the export, so an export can be traced to its overrides.

## 10. Summary of identifiers used

| Kind | Used in this example |
|---|---|
| Commands | `cmd:override.layer_create`, `cmd:override.entry_add`, `cmd:override.pixel_paint`, `cmd:bake.layer`, `cmd:conflict.keep`, `cmd:conflict.discard`, `cmd:conflict.reanchor` (variant of §6), `cmd:generator.instance_set_params` (SYN) |
| Queries | `qry:override.effective_hash`, `qry:conflict.list` |
| Types | `EditAnchor`, `OverridePayload`, `SurfaceRegionEdit`, `SurfaceRect`, `SurfaceAttr`, `GeometryOffset`, `PixelPatch`, `Conflict`, `ConflictKind`, `ConflictPreview` |
| Requirements | REQ-EDIT-002, REQ-EDIT-006, REQ-EDIT-008, REQ-EDIT-009, REQ-EDIT-010, REQ-EDIT-011, REQ-EDIT-012, REQ-EDIT-013, REQ-EDIT-014, REQ-EDIT-017, REQ-EDIT-020 |
| Tests | TEST-EDIT-042, TEST-EDIT-043, TEST-EDIT-044, TEST-EDIT-045, TEST-EDIT-046 |
