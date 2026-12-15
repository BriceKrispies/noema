# Reference scenarios — SCN-01 Creature synthesis (requirements, tests, traceability)

Continues `SCN-01-creature-synthesis.md` (steps 1 to 17) and `SCN-01-creature-synthesis-2.md` (steps 18 to 34),
which define the scenario steps. The requirements below are
the scenario's end-to-end obligations. Each acceptance criterion is checked by the test that names it.
Golden images are canonical renders compared bit for bit by the conformance harness
(`verification/golden-snapshot-subjective.md`); their files are named `<scene>.<view>.<width>.golden`.
The three golden scenes are `scn01-creature` (step 12), `scn01-creature-coloured` (step 15) and
`scn01-creature-walk` (step 27), each at view `side` and width 64. Their registration is requested by
DEF-VER-R3-817.

## Requirements

### REQ-SCN-101 — The patterned quadruped is generated from the reference input

- **Statement:** From the steps 1 to 9 of SCN-01, the fauna generator shall evaluate the reference input
  `ref-quad-patterned` to a complete creature with the topology and readability diagnostics fixed by the
  fauna grammar, with no error.
- **Priority:** must

#### AC-SCN-101.1 — Evaluation completes without error

- **Criterion:** `qry:generator.status` after step 9, with the mount of step 8a in place, reports `Current` with no `GenError`; the job that
  step 8 requested completes once; the run key equals the key of the reference input.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 0)].
do := [run_steps("SCN-01", 1, 9)].
expect := [qry:generator.status(creature_document, creature_instance, scn.state_after(9)) == Ok(Current(syn.run_key(scn.state_after(8), creature_document, creature_instance))), syn.status_kind(scn.state_after(9), creature_document, creature_instance) \== status.failed, job.completion_count(scn.state_after(9), syn.job_of(scn.state_after(8), creature_document, creature_instance)) == 1].
```

#### AC-SCN-101.2 — Topology of the default quadruped template

- **Criterion:** `qry:generator.artifacts` after step 9 (`synthesis/libraries-and-mounts.md` section 4) returns
  `GrmArtifacts::Fauna` whose `segments` hold 18 segments (1 trunk, 1 neck, 1 head, 2 ears, 1 tail, 6 fore leg,
  6 hind leg) and 4 Foot leaves with `Paw` extremities of 4 toes each, so 16 toes and 16 claws, as
  `synthesis/grammars/fauna/05-mammal-families.md` REQ-GRM-072 states for the default plan.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 0)].
do := [run_steps("SCN-01", 1, 9)].
expect := [grm.artifacts_kind(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9))) == Fauna(), array.len(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9))))) == 18, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), Roles([Trunk()])) == 1, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), Roles([Neck()])) == 1, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), Roles([Head()])) == 1, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), Roles([Ear()])) == 2, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), Roles([Tail()])) == 1, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), KeyPrefix("trunk.leg_front")) == 6, grm.segment_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))), KeyPrefix("trunk.leg_hind")) == 6, array.len(grm.foot_leaves(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9)))))) == 4, grm.paw_toes_per_foot(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9))))) == [4, 4, 4, 4], grm.toe_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9))))) == 16, grm.claw_count(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(9))))) == 16].
```

#### AC-SCN-101.3 — Readability diagnostics of the reference input

- **Criterion:** The `diagnostics` field of the `qry:generator.artifacts` result of step 9 holds exactly 50 warnings: 17 `part_below_readable` on Body parts,
  32 `part_below_readable` on extremity primitives (16 toes, 16 claws) and 1 `blend_below_pixel`; no error.
  The list equals the golden value of TEST-GRM-091 in `synthesis/grammars/fauna/10-verification.md`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 0)].
do := [run_steps("SCN-01", 1, 9), qry:generator.artifacts(creature_document, creature_instance)].
expect := [grm.artifacts_kind(result(2)) == Fauna(),
    diagnostics(grm.fauna_record(result(2))) == grm.test_091_diagnostics(),
    grm.severity_count(diagnostics(grm.fauna_record(result(2))), Warning()) == 50,
    grm.diagnostic_count(diagnostics(grm.fauna_record(result(2))), Warning(PartBelowReadable()), 2.0) == 17,
    grm.diagnostic_count(diagnostics(grm.fauna_record(result(2))), Warning(PartBelowReadable()), 1.0) == 32,
    grm.toe_count(segments(grm.fauna_record(result(2)))) == 16,
    grm.claw_count(segments(grm.fauna_record(result(2)))) == 16,
    grm.diagnostic_count(diagnostics(grm.fauna_record(result(2))), Warning(BlendBelowPixel()), 1.0) == 1,
    grm.severity_count(diagnostics(grm.fauna_record(result(2))), Error()) == 0].
```

### REQ-SCN-102 — The generated creature carries a skeleton, collision geometry and IK targets

- **Statement:** After step 21, the creature's skeleton, colliders and IK chains shall be the ones the fauna
  grammar derives for the reference input, and the asset shall validate.
- **Priority:** must

#### AC-SCN-102.1 — One bone per copy, rooted at the trunk

- **Criterion:** The skeleton of the baked creature has 18 bones, one per segment copy (REQ-GRM-030), named by
  semantic key, with exactly one root bone (`trunk`); its bind pose equals its rest pose (REQ-GRM-031).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 0)].
do := [run_steps("SCN-01", 1, 21)].
expect := [map.size(bones(rig.skeleton_of(scn.state_after(21), creature_asset))) == 18, map.size(bones(rig.skeleton_of(scn.state_after(21), creature_asset))) == array.len(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21))))), array.sort(rig.bone_names(rig.skeleton_of(scn.state_after(21), creature_asset))) == array.sort(grm.rig_names(segments(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21)))))), rig.root_bone_names(rig.skeleton_of(scn.state_after(21), creature_asset)) == ["trunk"], bind_pose(rig.skeleton_of(scn.state_after(21), creature_asset)) == pose.rest()].
```

#### AC-SCN-102.2 — Each leg is a three-link IK chain with a pole target

- **Criterion:** The four IK chains keyed `trunk.leg_front.right`, `trunk.leg_front.left`,
  `trunk.leg_hind.right` and `trunk.leg_hind.left` each have three bones, a pole target with sign +1 on the
  Foot leaf, and one contact point; no other IK chain exists (REQ-GRM-036).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 0)].
do := [run_steps("SCN-01", 1, 21)].
expect := [array.sort(map.keys(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)))) == array.sort(["trunk.leg_front.right", "trunk.leg_front.left", "trunk.leg_hind.right", "trunk.leg_hind.left"]), array.len(bones(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_front.right"))) == 3, pole(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_front.right")) == Some(PoleTarget(grm.pole_position(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21))), "trunk.leg_front.right", 1))), rig.contact_count(rig.skeleton_of(scn.state_after(21), creature_asset), "trunk.leg_front.right") == 1, array.len(bones(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_front.left"))) == 3, pole(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_front.left")) == Some(PoleTarget(grm.pole_position(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21))), "trunk.leg_front.left", 1))), rig.contact_count(rig.skeleton_of(scn.state_after(21), creature_asset), "trunk.leg_front.left") == 1, array.len(bones(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_hind.right"))) == 3, pole(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_hind.right")) == Some(PoleTarget(grm.pole_position(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21))), "trunk.leg_hind.right", 1))), rig.contact_count(rig.skeleton_of(scn.state_after(21), creature_asset), "trunk.leg_hind.right") == 1, array.len(bones(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_hind.left"))) == 3, pole(map.get(ik_chains(rig.skeleton_of(scn.state_after(21), creature_asset)), "trunk.leg_hind.left")) == Some(PoleTarget(grm.pole_position(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(21))), "trunk.leg_hind.left", 1))), rig.contact_count(rig.skeleton_of(scn.state_after(21), creature_asset), "trunk.leg_hind.left") == 1].
```

#### AC-SCN-102.3 — Collision proxies are primitive, and the asset validates

- **Criterion:** Every collider of the creature is a primitive within the bounds of REQ-GRM-035, and
  `qry:validate.asset` after step 22 returns a `ValidationReport` with zero errors.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, collider,
        holds(array.any(asset.colliders(scn.state_after(22), creature_asset), Same(C)))
        => holds((phy.shape_kind(shape(C)) == Capsule() or phy.shape_kind(shape(C)) == Sphere())
                 and phy.shape_radius(shape(C)) >= 0.0005
                 and (phy.shape_kind(shape(C)) == Sphere() -> grm.contact_radius(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(22))), owner(C)) > 0.0 ; true)))
    & holds(array.len(asset.colliders(scn.state_after(22), creature_asset)) =< 256)
    & holds(array.len(errors(arch.ok_value(qry:validate.asset(creature_project, creature_document, creature_asset, scn.state_after(22))))) == 0).
evidence := [universal, concrete, concrete].
```

### REQ-SCN-103 — Manual coloration is an override that composes exactly

- **Statement:** The colour paint of steps 13 and 14 shall be an EDIT override whose canonical render is the
  palette colour of the painted ramp step, and whose removal restores the uncoloured render.
- **Priority:** must

#### AC-SCN-103.1 — Trunk region takes the painted ramp step

- **Criterion:** In the canonical render of step 15, every cell of the trunk part whose surface coordinates
  lie in `u` [0, 1] and `v` [0, 0.5] and that carries no shading bias takes the palette colour of ramp
  `earth-ochre` step 3: palette index 23, `#A3805A` (`rendering/art-direction/preset.md`), before any
  outline cell of the same region.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-01", 15)].
golden := "scn01-creature-coloured.side.64.golden".
tolerance := exact.
expect := [ren.distinct_colour_indices(ren.canonical_output(scn.state_after(15), "side", 64), ren.without_outline(ren.canonical_output(scn.state_after(15), "side", 64), ren.unbiased_cells(ren.canonical_output(scn.state_after(15), "side", 64), ren.region_cells(ren.canonical_output(scn.state_after(15), "side", 64), ren.part_cells(ren.canonical_output(scn.state_after(15), "side", 64), N_TRUNK(), PartId(0)), [0.0, 1.0], [0.0, 0.5])))) == [23], array.at(map.get(ramps(artdir.effective_view(scn.state_after(15), creature_document)), "earth-ochre"), 3) == 23, array.at(palette(artdir.effective_view(scn.state_after(15), creature_document)), 23) == Rgba8(163, 128, 90, 255)].
```

#### AC-SCN-103.2 — Shading bias shifts one band

- **Criterion:** In the canonical render of step 15, every cell of the hind right foot shin-foot part takes the
  band one step lighter than in the render of step 12, as `shaded_band(base, 1, band_count)` defines it
  (`editor/non-destructive/model.md`), and every cell that the first toe of that foot (`N_FOOT_EXT`, `PartId(1)`)
  covers, if the toe covers any, takes the band one step darker (`shaded_band(base, -1, band_count)`).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-01", 15), fixture("scn-01", 12)].
golden := "scn01-creature-coloured.side.64.golden".
tolerance := exact.
expect := [ren.bands(ren.canonical_output(scn.state_after(15), "side", 64), ren.part_cells(ren.canonical_output(scn.state_after(15), "side", 64), N_FOOT(), PartId(0))) == ren.shift_bands(ren.bands(ren.canonical_output(scn.state_after(12), "side", 64), ren.part_cells(ren.canonical_output(scn.state_after(15), "side", 64), N_FOOT(), PartId(0))), 1, band_count(artdir.effective_view(scn.state_after(15), creature_document))), ren.bands(ren.canonical_output(scn.state_after(15), "side", 64), ren.part_cells(ren.canonical_output(scn.state_after(15), "side", 64), N_FOOT_EXT(), PartId(1))) == ren.shift_bands(ren.bands(ren.canonical_output(scn.state_after(12), "side", 64), ren.part_cells(ren.canonical_output(scn.state_after(15), "side", 64), N_FOOT_EXT(), PartId(1))), -1, band_count(artdir.effective_view(scn.state_after(15), creature_document)))].
```

#### AC-SCN-103.3 — Undo restores the uncoloured render

- **Criterion:** After the three entries of step 14 are removed by undoing their history steps, the canonical
  render equals the render of step 12 byte for byte.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-01", 14)].
do := [cmd:history.undo(), cmd:history.undo(), cmd:history.undo()].
expect := [ren.canonical_output(scn.state_after_undos(14, 3), "side", 64) == ren.canonical_output(scn.state_after(12), "side", 64)].
```

### REQ-SCN-104 — Regeneration keeps the identity of surviving parts and their overrides

- **Statement:** When step 16 changes the family values, every derived id whose semantic key and ordinal
  survive shall keep its id, and the overrides on those parts shall stay Active.
- **Priority:** must

#### AC-SCN-104.1 — The trunk keeps its derived id

- **Criterion:** The `node` of the Body row (first `emitter` element `grm.segment`) of `trunk` in `qry:generator.parts` after step 17 equals `N_TRUNK` of step 9, the
  node of the hind right foot Body row equals `N_FOOT`, and the node of its Extremity row (first `emitter` element `grm.extremity`) equals `N_FOOT_EXT`; each Body row still has `PartId(0)` as its first surface
  with `raw` equal to `RAW_TRUNK` and `RAW_FOOT` (REQ-GRM-026, REQ-GRM-010, AC-SYN-040.2, AC-SYN-040.3, AC-GRM-140.2).
- **Verification:** property
- **Class:** exact

```formal
statement := holds(qry:generator.parts(creature_document, creature_instance, None(), scn.state_after(9)) == Ok(R9)
        and qry:generator.parts(creature_document, creature_instance, None(), scn.state_after(17)) == Ok(R17)
        and node(syn.part_row(R17, "trunk", "grm.segment")) == node(syn.part_row(R9, "trunk", "grm.segment"))
        and node(syn.part_row(R17, "trunk.leg_hind.right.shin.foot", "grm.segment")) == node(syn.part_row(R9, "trunk.leg_hind.right.shin.foot", "grm.segment"))
        and node(syn.part_row(R17, "trunk.leg_hind.right.shin.foot", "grm.extremity")) == node(syn.part_row(R9, "trunk.leg_hind.right.shin.foot", "grm.extremity"))
        and part(array.at(surfaces(syn.part_row(R17, "trunk", "grm.segment")), 0)) == PartId(0)
        and part(array.at(surfaces(syn.part_row(R17, "trunk.leg_hind.right.shin.foot", "grm.segment")), 0)) == PartId(0)
        and raw(array.at(surfaces(syn.part_row(R17, "trunk", "grm.segment")), 0)) == raw(array.at(surfaces(syn.part_row(R9, "trunk", "grm.segment")), 0))
        and raw(array.at(surfaces(syn.part_row(R17, "trunk.leg_hind.right.shin.foot", "grm.segment")), 0)) == raw(array.at(surfaces(syn.part_row(R9, "trunk.leg_hind.right.shin.foot", "grm.segment")), 0))).
evidence := concrete.
```

#### AC-SCN-104.2 — The overrides on surviving surfaces stay Active

- **Criterion:** Entries 1 and 2 of step 14 (the trunk entry on `N_TRUNK` and the hind right foot entry on `N_FOOT`) are Active
  after step 17 and are absent from `qry:conflict.list` of step 18, which names only entry 3.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 12)].
do := [run_steps("SCN-01", 13, 18)].
expect := [edit.entry_state(scn.state_after(17), colour_layer, scn.entry(1)) == Active(), edit.entry_state(scn.state_after(17), colour_layer, scn.entry(2)) == Active(), edit.conflict_entry_ids(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))) == [scn.entry(3)]].
```

#### AC-SCN-104.3 — Equal inputs give equal stage hashes

- **Criterion:** Evaluating the instance again with the family values of step 16 (no change) gives the same
  stage hashes and the same artifacts as step 17, and the stages recompute nothing (REQ-GRM-021).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-01", 17)].
do := [cmd:generator.instance_set_params(creature_document, creature_instance, scn.family_values(16), [], scn.state_after(17))].
expect := [stage_records(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(17)))) == stage_records(grm.fauna_record(qry:generator.artifacts(creature_document, creature_instance, scn.state_after_repeat(16)))), arch.ok_value(qry:generator.artifacts(creature_document, creature_instance, scn.state_after(17))) == arch.ok_value(qry:generator.artifacts(creature_document, creature_instance, scn.state_after_repeat(16))), grm.recomputed_stage_count(scn.state_after_repeat(16)) == 0].
```

### REQ-SCN-105 — A regeneration that removes a named surface opens a conflict that the author resolves

- **Statement:** When step 16 removes a surface that a colour entry names (the toes of the `Paw` replaced by the one
  surface of the `Hoof`), step 18 shall list exactly the conflict of that entry with the kind of the reconciliation
  table, step 19 shall resolve it with `cmd:conflict.reanchor` to the candidate, and step 20 shall leave the document
  unchanged. The expected list is computed from the rows of steps 9 and 17, so the requirement stays correct if the family
  values change.
- **Priority:** must

#### AC-SCN-105.1 — The list equals the entries whose surface disappeared

- **Criterion:** The set of entries in `qry:conflict.list` after step 18 equals the set of colour entries whose recorded
  (`node`, `raw`) has no row of `qry:generator.parts` of step 17 with the same `node` and `raw`, computed by the test from
  the two results. For the inputs of steps 8 and 16 the set is entry 3 of step 14 alone, with `kind` `PartRemoved`,
  `acknowledged` false, `candidate_count` 1 and `bakeable` false; entries 1 and 2 are Active; the list has no entry of
  kind `AnchorRemoved`, `AnchorMoved` or `SurfaceKindChanged`. The only candidate is `Surface { N_FOOT_EXT, PartId(0), 0.0, 0.0 }`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 7)].
do := [run_steps("SCN-01", 8, 18)].
expect := [array.sort(edit.conflict_entry_ids(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18)))) == array.sort(edit.entries_without_row(edit.colour_entries(scn.state_after(14), colour_layer), arch.ok_value(qry:generator.parts(creature_document, creature_instance, None(), scn.state_after(17))))), edit.conflict_entry_ids(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))) == [scn.entry(3)], kind(array.at(edit.summaries(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))), 0)) == PartRemoved(), acknowledged(array.at(edit.summaries(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))), 0)) == false, candidate_count(array.at(edit.summaries(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))), 0)) == 1, bakeable(array.at(edit.summaries(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))), 0)) == false, edit.entry_state(scn.state_after(18), colour_layer, scn.entry(1)) == Active(), edit.entry_state(scn.state_after(18), colour_layer, scn.entry(2)) == Active(), edit.conflict_kinds(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))) == [PartRemoved()], candidates(arch.ok_value(qry:conflict.get(creature_project, creature_document, conflict(array.at(edit.summaries(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(18))), 0)), scn.state_after(18)))) == [Surface(N_FOOT_EXT(), PartId(0), 0.0, 0.0)]].
```

#### AC-SCN-105.2 — Re-anchoring closes the conflict and reconciliation is idempotent

- **Criterion:** After step 19 the receipt equals `EditReceipt::Reconciled { changed: true, conflicts_opened: 0, conflicts_closed: 1 }`,
  `qry:conflict.list` returns no conflict, and all three entries are Active, entry 3 now anchored on `N_FOOT_EXT` with
  `PartId(0)` and its payload unchanged. The `EditReceipt::Reconciled` of step 20 equals
  `{ changed: false, conflicts_opened: 0, conflicts_closed: 0 }` and the colour layer is byte-identical to its encoding
  before step 20.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 7)].
do := [run_steps("SCN-01", 8, 20)].
expect := [scn.receipt(19) == Reconciled(true, 0, 1), edit.conflict_entry_ids(qry:conflict.list(creature_project, creature_document, colour_layer, scn.state_after(19))) == [], edit.entry_state(scn.state_after(19), colour_layer, scn.entry(1)) == Active(), edit.entry_state(scn.state_after(19), colour_layer, scn.entry(2)) == Active(), edit.entry_state(scn.state_after(19), colour_layer, scn.entry(3)) == Active(), node(edit.entry_anchor(scn.state_after(19), colour_layer, scn.entry(3))) == N_FOOT_EXT(), part(edit.entry_anchor(scn.state_after(19), colour_layer, scn.entry(3))) == PartId(0), edit.entry_payload(scn.state_after(19), colour_layer, scn.entry(3)) == edit.entry_payload(scn.state_after(18), colour_layer, scn.entry(3)), scn.receipt(20) == Reconciled(false, 0, 0), edit.layer_encoding(scn.state_after(20), colour_layer) == edit.layer_encoding(scn.state_after(19), colour_layer)].
```

### REQ-SCN-106 — The walking animation is keyed from the procedural gait and plays

- **Statement:** The walk clip of steps 23 to 27 shall hold keys of the walk gait for the four leg chains, play
  with loop wrap, and render the walk frames the same way on every run.
- **Priority:** must

#### AC-SCN-106.1 — Walk preset phases and pose shape

- **Criterion:** The gait of step 25 has preset `Walk`, duty 0.75 and, for the legs in the order front right,
  front left, hind right, hind left, phases `i / 4` for `i` = 0 to 3 (`rigging/retarget-locomotion.md` §3.2,
  Walk row, N = 4). Each of the four `qry:pose.locomotion` results (steps 0, 15, 30 and 45) holds exactly four `IkTargetState` entries
  in `Pose.ik`, one per leg chain, each with `enabled` true and `weight` 1 (`rigging/retarget-locomotion.md`
  §4.4), and the `rest_offset` of each `LegPhase` equals the end effector of its chain at `Pose::rest()` from
  `qry:rig.evaluate` (section 3.2 of that file). The phases and duty are checked on the `GaitSpec` value the test submits, because the query returns
  a `Pose` and does not return them.
- **Verification:** numerical
- **Class:** exact

```formal
statement := holds(preset(scn.gait_spec()) == Walk()
        and duty(scn.gait_spec()) == 0.75
        and chain(array.at(legs(scn.gait_spec()), 0)) == "trunk.leg_front.right"
        and phase(array.at(legs(scn.gait_spec()), 0)) == 0.0 / 4.0
        and chain(array.at(legs(scn.gait_spec()), 1)) == "trunk.leg_front.left"
        and phase(array.at(legs(scn.gait_spec()), 1)) == 1.0 / 4.0
        and chain(array.at(legs(scn.gait_spec()), 2)) == "trunk.leg_hind.right"
        and phase(array.at(legs(scn.gait_spec()), 2)) == 2.0 / 4.0
        and chain(array.at(legs(scn.gait_spec()), 3)) == "trunk.leg_hind.left"
        and phase(array.at(legs(scn.gait_spec()), 3)) == 3.0 / 4.0
        and array.sort(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 0, scn.state_after(25)))))) == array.sort(["trunk.leg_front.right", "trunk.leg_front.left", "trunk.leg_hind.right", "trunk.leg_hind.left"])
        and array.len(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 0, scn.state_after(25)))))) == 4
        and rig.ik_enabled(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 0, scn.state_after(25)))) == [true, true, true, true]
        and rig.ik_weights(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 0, scn.state_after(25)))) == [1.0, 1.0, 1.0, 1.0]
        and array.sort(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 15, scn.state_after(25)))))) == array.sort(["trunk.leg_front.right", "trunk.leg_front.left", "trunk.leg_hind.right", "trunk.leg_hind.left"])
        and array.len(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 15, scn.state_after(25)))))) == 4
        and rig.ik_enabled(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 15, scn.state_after(25)))) == [true, true, true, true]
        and rig.ik_weights(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 15, scn.state_after(25)))) == [1.0, 1.0, 1.0, 1.0]
        and array.sort(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 30, scn.state_after(25)))))) == array.sort(["trunk.leg_front.right", "trunk.leg_front.left", "trunk.leg_hind.right", "trunk.leg_hind.left"])
        and array.len(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 30, scn.state_after(25)))))) == 4
        and rig.ik_enabled(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 30, scn.state_after(25)))) == [true, true, true, true]
        and rig.ik_weights(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 30, scn.state_after(25)))) == [1.0, 1.0, 1.0, 1.0]
        and array.sort(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 45, scn.state_after(25)))))) == array.sort(["trunk.leg_front.right", "trunk.leg_front.left", "trunk.leg_hind.right", "trunk.leg_hind.left"])
        and array.len(map.keys(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 45, scn.state_after(25)))))) == 4
        and rig.ik_enabled(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 45, scn.state_after(25)))) == [true, true, true, true]
        and rig.ik_weights(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), 45, scn.state_after(25)))) == [1.0, 1.0, 1.0, 1.0]
        and rest_offset(array.at(legs(scn.gait_spec()), 0)) == rig.end_effector(arch.ok_value(qry:rig.evaluate(creature_asset, creature_root, pose.rest(), scn.state_after(25))), "trunk.leg_front.right")
        and rest_offset(array.at(legs(scn.gait_spec()), 1)) == rig.end_effector(arch.ok_value(qry:rig.evaluate(creature_asset, creature_root, pose.rest(), scn.state_after(25))), "trunk.leg_front.left")
        and rest_offset(array.at(legs(scn.gait_spec()), 2)) == rig.end_effector(arch.ok_value(qry:rig.evaluate(creature_asset, creature_root, pose.rest(), scn.state_after(25))), "trunk.leg_hind.right")
        and rest_offset(array.at(legs(scn.gait_spec()), 3)) == rig.end_effector(arch.ok_value(qry:rig.evaluate(creature_asset, creature_root, pose.rest(), scn.state_after(25))), "trunk.leg_hind.left")).
evidence := concrete.
```

#### AC-SCN-106.2 — Sixteen keys in four channel times

- **Criterion:** The walk clip holds exactly four channels, the `IkTarget` `Position` channels `C_FR`, `C_FL`, `C_HR`
  and `C_HL` of step 24, and no `Translation` and no `Weight` channel. Each of the four `anim.key_pose` calls of
  step 25 returns 4: one `PoseEntry` per channel with the value `Pose.ik[c].position` (table of
  `rigging/retarget-locomotion.md` §4.5; the root bob and the weights are not keyed because the clip lacks those
  channels). The clip then holds 16 keys, 4 per channel, at times 0, 250000, 500000 and 750000 µs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 22)].
do := [run_steps("SCN-01", 23, 25)].
expect := [array.len(anim.channel_targets(walk_clip, scn.state_after(25))) == 4, array.sort(anim.channel_targets(walk_clip, scn.state_after(25))) == array.sort([IkTarget(scn.chain("trunk.leg_front.right"), Position()), IkTarget(scn.chain("trunk.leg_front.left"), Position()), IkTarget(scn.chain("trunk.leg_hind.right"), Position()), IkTarget(scn.chain("trunk.leg_hind.left"), Position())]), scn.call_result(25, "anim.key_pose", 0) == 4, scn.call_result(25, "anim.key_pose", 250000) == 4, scn.call_result(25, "anim.key_pose", 500000) == 4, scn.call_result(25, "anim.key_pose", 750000) == 4, array.len(anim.keys(walk_clip, scn.state_after(25))) == 16, anim.channel_key_times(walk_clip, scn.state_after(25)) == [[0, 250000, 500000, 750000], [0, 250000, 500000, 750000], [0, 250000, 500000, 750000], [0, 250000, 500000, 750000]]].
```

#### AC-SCN-106.3 — Stance feet stay on the ground

- **Criterion:** For each of the four sampled steps 0, 15, 30 and 45 of the gait of step 25 (the four `qry:pose.locomotion`
  results), and for each leg whose leg phase `φ_i(n)` is below the duty at that step (the leg is in stance outside its
  phase window, `rigging/retarget-locomotion.md` §4.3), the world height of the foot end effector
  `Pose.ik[chain].position` is within 1e-9 m of the ground plane Y = 0 (contracts §7.2 world space).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(array.all([0, 15, 30, 45], N => array.all(legs(scn.gait_spec()), L =>
        ( gait.leg_phase(scn.gait_spec(), L, N) < duty(scn.gait_spec())
          -> f64.abs(y(position(map.get(ik(arch.ok_value(qry:pose.locomotion(creature_asset, creature_root, scn.gait_spec(), N, scn.state_after(25)))), chain(L))))) =< 1.0e-9
          ; true )))).
evidence := concrete.
```

#### AC-SCN-106.4 — The playhead advances and the clip time wraps

- **Criterion:** With `T0` the `now` of step 26's `cmd:anim.play`, the playhead reads 0 µs after `cmd:anim.play`,
  500000 µs after the tick at `T0 + 500` ms, and 1000000 µs after the tick at `T0 + 1000` ms. The clip time
  sampled after the second tick is 0 µs, because `Loop` maps 1000000 µs to 0 (`animation/time.md` §2 and the
  tick rule of §5.1, in which `dms` is the time since the last tick).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-01", 25), fixture("host clock T0")].
do := [cmd:anim.play(creature_document, Binding(creature_asset), Timestamp(t0), scn.state_after(25)), cmd:app.tick(Timestamp(t0 + 500)), cmd:app.tick(Timestamp(t0 + 1000))].
expect := [anim.playhead(scn.state_after_call(26, 1)) == 0, anim.playhead(scn.state_after_call(26, 2)) == 500000, anim.playhead(scn.state_after_call(26, 3)) == 1000000, anim.sampled_clip_time(scn.state_after_call(26, 3)) == 0, time.local_time(Loop(), 1000000, 1000000) == 0].
```

#### AC-SCN-106.5 — The walk frames are reproducible

- **Criterion:** The eight canonical frames of step 27 equal the frames of `scn01-creature-walk.side.64.golden`
  bit for bit.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-01", 26)].
do := [run_steps("SCN-01", 27, 27)].
golden := "scn01-creature-walk.side.64.golden".
tolerance := exact.
expect := [array.len(ren.canonical_frames(scn.state_after(27))) == 8, ren.canonical_frames(scn.state_after(27)) == ren.golden_frames("scn01-creature-walk.side.64.golden")].
```

### REQ-SCN-107 — The runtime package is complete and readable by an independent engine

- **Statement:** The package written in step 32 shall contain every file its manifest declares, with digests
  that match, and the independent reference reader of step 33 shall load it without issue.
- **Priority:** must

#### AC-SCN-107.1 — Declared files equal present files

- **Criterion:** The files of the folder written in step 32 are exactly `erf.json`, `buffers/0000.bin`, ...,
  `buffers/<n-1>.bin` and `textures/0000.png`, ..., as the manifest declares them (REQ-EXP-030).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-01", 32)].
forward := [cmd:export.write(request_hash(scn.call_result(30, "export.compile", None())), scn.destination(32), false)].
backward := [export.folder_files(scn.state_after(32))].
expect := [array.sort(export.folder_files(scn.state_after(32))) == array.sort(array.concat(["erf.json"], export.manifest_declared_files(export.package_manifest(scn.state_after(32)))))].
```

#### AC-SCN-107.2 — Recompilation is byte-identical

- **Criterion:** Compiling the same profile again (step 30 repeated with no change) gives the same
  `request_hash` (the `request_hash` field of the step 30 result, derived as step 30 states from the profile and the source contents), and the package digest of `qry:export.package` equals the digest of the first package.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-01", 30)].
do := [cmd:export.compile(scn.profile(29), false, scn.state_after(30)), scn.repeat(30)].
expect := [request_hash(scn.repeat_result(30)) == request_hash(scn.call_result(30, "export.compile", None())), package_digest(arch.ok_value(qry:export.package(request_hash(scn.repeat_result(30)), scn.state_after_repeat(30)))) == package_digest(arch.ok_value(qry:export.package(request_hash(scn.call_result(30, "export.compile", None())), scn.state_after(31))))].
```

#### AC-SCN-107.3 — The independent reader loads the package, including colliders

- **Criterion:** The reference reader of `export/reference-consumer.md` (crate `erf-native-ref` for the native
  package and `erf-reference` for the runtime package) loads the package with zero issues, finds 18 bones,
  one clip named `walk` of duration 1000000 µs, four IK target channels, and a count of collider declarations
  (`ColliderDecl` under the `BodyDecl` values of the physics section, `export/rig-physics-scene.md` §9) equal to
  the number of `Collider` values of the baked creature asset, which the test computes from the asset. The
  physics section is written because the profile of step 29 sets `PhysicsExportMode::Primitives`.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("scn-01", 32)].
reference := ["erf-native-ref", "erf-reference"].
expect := [array.len(issues(erf.load("erf-native-ref", scn.package_folder("native", 32)))) == 0, map.size(bones(skeleton(asset(erf.load("erf-native-ref", scn.package_folder("native", 32)))))) == 18, erf.clip_names(erf.load("erf-native-ref", scn.package_folder("native", 32))) == ["walk"], erf.clip_duration_us(erf.load("erf-native-ref", scn.package_folder("native", 32)), "walk") == 1000000, erf.ik_target_channel_count(erf.load("erf-native-ref", scn.package_folder("native", 32))) == 4, physics(erf.load("erf-native-ref", scn.package_folder("native", 32))) \== None(), erf.collider_decl_count(physics(erf.load("erf-native-ref", scn.package_folder("native", 32)))) == array.len(asset.colliders(scn.state_after(21), creature_asset)), array.len(issues(erf.load("erf-reference", scn.package_folder("runtime", 32)))) == 0, map.size(bones(skeleton(asset(erf.load("erf-reference", scn.package_folder("runtime", 32)))))) == 18, erf.clip_names(erf.load("erf-reference", scn.package_folder("runtime", 32))) == ["walk"], erf.clip_duration_us(erf.load("erf-reference", scn.package_folder("runtime", 32)), "walk") == 1000000, erf.ik_target_channel_count(erf.load("erf-reference", scn.package_folder("runtime", 32))) == 4, physics(erf.load("erf-reference", scn.package_folder("runtime", 32))) \== None(), erf.collider_decl_count(physics(erf.load("erf-reference", scn.package_folder("runtime", 32)))) == array.len(asset.colliders(scn.state_after(21), creature_asset)), physics_mode(runtime(scn.profile(29))) == Primitives()].
```

### REQ-SCN-108 — The scenario output is reproducible on native and wasm32

- **Statement:** The request hash of step 30 and the golden images of steps 12, 15 and 27 shall be identical on
  every supported platform.
- **Priority:** must

#### AC-SCN-108.1 — Identical hashes on every platform

- **Criterion:** Steps 1 to 32 run on native x86-64, native aarch64 and wasm32 from the same starting state
  give the same `request_hash`, the same content hashes of the three render outputs, and the same package
  digest (contracts §10, ADR-0016).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("scn-01", 0), platforms(["native-x86-64", "native-aarch64", "wasm32"])].
reference := native_build.
expect := [request_hash(scn.run_on("native-x86-64", 32)) == request_hash(scn.run_on("native-aarch64", 32)), ren.content_hashes(scn.render_outputs(scn.run_on("native-x86-64", 32), [12, 15, 27])) == ren.content_hashes(scn.render_outputs(scn.run_on("native-aarch64", 32), [12, 15, 27])), package_digest(scn.run_on("native-x86-64", 32)) == package_digest(scn.run_on("native-aarch64", 32)), request_hash(scn.run_on("native-aarch64", 32)) == request_hash(scn.run_on("wasm32", 32)), ren.content_hashes(scn.render_outputs(scn.run_on("native-aarch64", 32), [12, 15, 27])) == ren.content_hashes(scn.render_outputs(scn.run_on("wasm32", 32), [12, 15, 27])), package_digest(scn.run_on("native-aarch64", 32)) == package_digest(scn.run_on("wasm32", 32))].
```

#### AC-SCN-108.2 — Golden files match their manifest entries

- **Criterion:** The BLAKE3 hash of each of `scn01-creature.side.64.golden`, `scn01-creature-coloured.side.64.golden`
  and `scn01-creature-walk.side.64.golden` equals the hash recorded for it in the golden manifest
  (`verification/types.md` `file_hash`).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("golden-manifest")].
do := [fs.file_bytes("scn01-creature.side.64.golden"), fs.file_bytes("scn01-creature-coloured.side.64.golden"), fs.file_bytes("scn01-creature-walk.side.64.golden")].
golden := verification.golden_manifest().
tolerance := exact.
expect := [blake3.hash(fs.file_bytes("scn01-creature.side.64.golden")) == file_hash(verification.manifest_entry_of_file(verification.golden_manifest(), "scn01-creature.side.64.golden")), blake3.hash(fs.file_bytes("scn01-creature-coloured.side.64.golden")) == file_hash(verification.manifest_entry_of_file(verification.golden_manifest(), "scn01-creature-coloured.side.64.golden")), blake3.hash(fs.file_bytes("scn01-creature-walk.side.64.golden")) == file_hash(verification.manifest_entry_of_file(verification.golden_manifest(), "scn01-creature-walk.side.64.golden"))].
```

### REQ-SCN-109 — Every failure row returns its code, or reports its job or status outcome

- **Statement:** Each failure condition named in the step table that is a command refusal shall return the
  `err:` code of its row, and the state shall equal the state before the failing command. Each failure
  condition that is a job or status outcome shall be reported by that job or status with its code, and the
  command that started the job shall have returned `Ok`.
- **Priority:** must

#### AC-SCN-109.1 — Command refusals leave the state unchanged

- **Criterion:** For each failure condition of the step table that is a command refusal (every row except the
  job and status outcomes of AC-SCN-109.3 and the test outcome of step 33), and that the test provokes, the
  transition returns `Err` with the named code and the `AppState` equals the input state (contracts §4).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, scn.failure_row,
        holds(row_kind(R) == CommandRefusal() and provoked(R))
        => holds(arch.transition(state_before(R), envelope(R)) == Err(error_code(R))
                 and arch.state_after(state_before(R), arch.transition(state_before(R), envelope(R))) == state_before(R))).
evidence := exhaustive.
```

#### AC-SCN-109.2 — Density outside the range is refused

- **Criterion:** `cmd:artdir.set_pixels_per_metre` with scope `ArtDirScope::Document(<creature>)` and value 0.5
  returns `err:artdir.field_out_of_range` with path `pixels_per_metre`; with value 256.5 it returns the same
  code; with value NaN it returns `err:artdir.non_finite`. The state is unchanged in all three cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), 0.5, scn.state_after("2a")) == Err("artdir.field_out_of_range")
        and arch.error_path(cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), 0.5, scn.state_after("2a"))) == "pixels_per_metre"
        and cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), 256.5, scn.state_after("2a")) == Err("artdir.field_out_of_range")
        and cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), f64.nan(), scn.state_after("2a")) == Err("artdir.non_finite")
        and arch.state_after(scn.state_after("2a"), cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), 0.5, scn.state_after("2a"))) == scn.state_after("2a")
        and arch.state_after(scn.state_after("2a"), cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), 256.5, scn.state_after("2a"))) == scn.state_after("2a")
        and arch.state_after(scn.state_after("2a"), cmd:artdir.set_pixels_per_metre(creature_project, Document(creature_document), f64.nan(), scn.state_after("2a"))) == scn.state_after("2a")).
evidence := concrete.
```

#### AC-SCN-109.3 — Job and status outcomes are reported with their codes

- **Criterion:** For the rows of steps 8 and 16 (`err:grm.param_relation_violated`), steps 9 and 17 (status
  `Failed`), and step 30 (`err:export.encode_failed`), the starting command
  returns `Ok`. The outcome is observed as `InstanceStatus::Failed` carrying the `GenError`
  (`synthesis/instances-and-versioning.md` §5.2), or as the failed job result (`architecture/contracts.md` §14)
  carrying the named code. The state after the failed job equals the state after the starting command, except
  for the failure record held in session state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-01", 7)].
do := [cmd:generator.instance_create(creature_document, "gen_00000000000000000000000001", 1, scn.reference_overrides([override("body_length_m", 1.2)]), 4242, "creature"),
    await_job(1),
    fixture("scn-01", 15),
    cmd:generator.instance_set_params(creature_document, creature_instance, scn.family_set([override("body_length_m", 1.2)]), []),
    await_job(4),
    fixture("scn-01", 29),
    inject_fault("encode.internal_failure", scn.profile(29)),
    cmd:export.compile(scn.profile(29), false),
    await_job(8)].
expect := [field(result(1), "instance") == creature_instance,
    result(2) == JobFailed("grm.param_relation_violated"),
    status_kind(arch.ok_value(at(2, qry:generator.status(creature_document, creature_instance)))) == Failed(),
    error_code(error(arch.ok_value(at(2, qry:generator.status(creature_document, creature_instance))))) == "grm.param_relation_violated",
    at(2, arch.state_without_failure_record()) == at(1, arch.state_without_failure_record()),
    result(4) == Ok(),
    result(5) == JobFailed("grm.param_relation_violated"),
    status_kind(arch.ok_value(at(5, qry:generator.status(creature_document, creature_instance)))) == Failed(),
    error_code(error(arch.ok_value(at(5, qry:generator.status(creature_document, creature_instance))))) == "grm.param_relation_violated",
    at(5, arch.state_without_failure_record()) == at(4, arch.state_without_failure_record()),
    request_hash(result(8)) == request_hash(scn.call_result(30, "export.compile", None())),
    result(9) == JobFailed("export.encode_failed"),
    at(9, arch.state_without_failure_record()) == at(8, arch.state_without_failure_record())].
```

## Tests

### TEST-SCN-101 — Replay of generation and inspection

- **Verifies:** AC-SCN-101.1, AC-SCN-101.2, AC-SCN-101.3
- **Method:** replay of steps 1 to 9 on the reference input, then comparison of `qry:generator.artifacts` and its
  diagnostics list with the fixtures named in the criteria.

### TEST-SCN-102 — Replay of the skeleton, collider and IK checks

- **Verifies:** AC-SCN-102.1, AC-SCN-102.2, AC-SCN-102.3
- **Method:** replay of steps 21 and 22, then checks of the baked asset against the grammar rules named in each
  criterion.

### TEST-SCN-103 — Coloration golden images and undo

- **Verifies:** AC-SCN-103.1, AC-SCN-103.2, AC-SCN-103.3
- **Method:** golden-image comparison of the renders of steps 12 and 15 for the cells named in the criteria,
  followed by undo of step 14 and a byte comparison with the step 12 render.

### TEST-SCN-104 — Regeneration identity

- **Verifies:** AC-SCN-104.1, AC-SCN-104.2, AC-SCN-104.3
- **Method:** replay of steps 16 and 17, with the derived ids of the trunk compared before and after, and a
  second evaluation with unchanged inputs.

### TEST-SCN-105 — Conflict listing and reconciliation

- **Verifies:** AC-SCN-105.1, AC-SCN-105.2
- **Method:** replay of steps 18 to 20; the expected set is computed from the two `qry:generator.parts` results of
  steps 9 and 17 and compared with `qry:conflict.list`, the receipt and the list after `cmd:conflict.reanchor` of step 19
  are compared with the criterion, and the receipt of step 20 and the layer encoding are compared before and after.

### TEST-SCN-106 — Walk gait, keys and playback

- **Verifies:** AC-SCN-106.1, AC-SCN-106.2, AC-SCN-106.3, AC-SCN-106.4, AC-SCN-106.5
- **Method:** replay of steps 23 to 27 with the four gait samples, steps 0, 15, 30 and 45 of step 25, the host tick schedule of step 26
  (ticks at `T0 + 500` ms and `T0 + 1000` ms), and the golden comparison of the eight walk frames.

### TEST-SCN-107 — Package completeness and independent read

- **Verifies:** AC-SCN-107.1, AC-SCN-107.2, AC-SCN-107.3
- **Method:** replay of steps 28 to 33; the folder listing is compared with the manifest, the package is recompiled
  and compared, and the independent reader loads the folder and reports the collider count.

### TEST-SCN-108 — Cross-platform reproduction

- **Verifies:** AC-SCN-108.1, AC-SCN-108.2
- **Method:** the replay of steps 1 to 32 runs on each supported target, and the hashes of the criteria are
  compared across the targets.

### TEST-SCN-109 — Failure rows

- **Verifies:** AC-SCN-109.1, AC-SCN-109.2, AC-SCN-109.3
- **Method:** each command-refusal row of the step table is provoked on a copy of the state at that step, and the
  returned code and the state equality are checked (AC-SCN-109.1 and AC-SCN-109.2). Each job or status row is
  provoked by its input, and the job result or the `InstanceStatus` is checked for its code (AC-SCN-109.3).

## Traceability

Each row lists the commands and queries of the step (from `SCN-01-creature-synthesis.md` and `-2.md`) and the requirements of
the areas that those commands satisfy (`traceability/commands.md`). Requirements of SCN-01 are listed last.

| Step | Commands and queries | Requirements |
|---|---|---|
| 1 | `cmd:project.new` | REQ-PER-050 |
| 2 | `cmd:document.create` | REQ-PER-059, REQ-PER-032 |
| 2a | `cmd:artdir.override_create` | REQ-ART-001, REQ-ART-026, REQ-ART-030 |
| 3 | `cmd:artdir.set_pixels_per_metre` | REQ-ART-002, REQ-ART-030 |
| 4, 5 | `cmd:material.pattern_create` | REQ-ART-016, REQ-ART-017, REQ-ART-027 |
| 6 | `qry:generator.list` | REQ-SYN-028, REQ-SYN-038 |
| 7 | `cmd:asset.create` | REQ-DATA-029, REQ-DATA-011 |
| 7a, 7b, 7c | `cmd:sprite.create`, `cmd:frame.create`, `cmd:frame.set_duration` | REQ-ASE-400, REQ-ASE-440, REQ-ASE-446 |
| 8 | `cmd:generator.instance_create` | REQ-SYN-020, REQ-SYN-022, REQ-SYN-023, REQ-GRM-141; REQ-GRM-001, REQ-GRM-072 |
| 8a | `cmd:generator.instance_mount` | REQ-SYN-037, REQ-SYN-020 |
| 9 | `qry:generator.status`, `qry:generator.artifacts`, `qry:generator.parts` | REQ-SYN-023, REQ-SYN-033, REQ-SYN-039, REQ-SYN-040; REQ-GRM-120, REQ-GRM-072 |
| 10 | `cmd:render.request_preview` | REQ-REN-070, REQ-REN-072, REQ-REN-075 |
| 11 | `cmd:render.binding_create` | REQ-REN-053, REQ-REN-011, REQ-REN-054 |
| 12, 15, 27 | `cmd:render.canonical`, `cmd:render.binding_create` (walk) | REQ-REN-010, REQ-REN-012, REQ-REN-062 |
| 13 | `cmd:override.layer_create` | REQ-EDIT-001, REQ-EDIT-002 |
| 14 | `cmd:override.entry_add` (three anchors from `qry:generator.parts` of step 9) | REQ-SYN-040, REQ-EDIT-002, REQ-EDIT-003, REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-023 |
| 16 | `cmd:generator.instance_set_params` | REQ-SYN-020, REQ-SYN-022; REQ-GRM-142, REQ-GRM-010 |
| 17 | `qry:generator.status`, `qry:generator.artifacts`, `qry:generator.parts` | REQ-SYN-023, REQ-SYN-033, REQ-SYN-039, REQ-SYN-040; REQ-GRM-021, REQ-GRM-026 |
| 18 | `qry:conflict.list` | REQ-EDIT-013 |
| 19 | `cmd:conflict.reanchor` | REQ-EDIT-013, REQ-EDIT-014 |
| 20 | `cmd:conflict.reconcile` | REQ-EDIT-012 |
| 21 | `cmd:bake.instance` | REQ-EDIT-019, REQ-EDIT-022; REQ-GRM-026 |
| 22 | `qry:validate.asset` | REQ-DATA-032 |
| 23 | `cmd:anim.bind`, `cmd:clip.create` | REQ-ANI-007, REQ-ANI-026, REQ-ANI-002, REQ-ANI-001 |
| 24 | `cmd:clip.add_channel` | REQ-ANI-001, REQ-ANI-004, REQ-ANI-005, REQ-ANI-007 |
| 25 | `qry:pose.locomotion`, `cmd:anim.key_pose` | REQ-RIG-060, REQ-RIG-061, REQ-RIG-062, REQ-ANI-045, REQ-ANI-004, REQ-ANI-006 |
| 26 | `cmd:anim.play`, `cmd:app.tick` | REQ-ANI-013, REQ-ANI-014, REQ-ANI-015, REQ-ARCH-033 |
| 27 | `cmd:anim.seek`, `cmd:render.binding_create`, `cmd:render.canonical` | REQ-ANI-013, REQ-ANI-017, REQ-REN-062 |
| 28 | `cmd:asset.set_export_metadata` | REQ-DATA-029, REQ-DATA-016, REQ-DATA-031 |
| 29 | `cmd:export.profile_create` | REQ-EXP-004, REQ-EXP-008 |
| 30 | `cmd:export.compile` | REQ-EXP-001, REQ-EXP-002 |
| 31 | `qry:export.package` | REQ-EXP-002, REQ-EXP-007, REQ-EXP-030 |
| 31a | none (`Effect::PickFile`, PLAT) | REQ-EXP-003 |
| 32 | `cmd:export.write` | REQ-EXP-003, REQ-EXP-006 |
| 33 | none in eidovra (reference reader) | REQ-EXP-031, REQ-EXP-062 |
| 34 | `cmd:project.save`, `cmd:revision.checkpoint` | REQ-PER-052, REQ-PER-061, REQ-PER-053 |
| All | (scenario) | REQ-SCN-101 to REQ-SCN-109 |
