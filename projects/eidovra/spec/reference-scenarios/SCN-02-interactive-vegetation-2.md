# Reference scenarios: SCN-02 Interactive vegetation (part 2)

Continuation of `spec/reference-scenarios/SCN-02-interactive-vegetation.md`. The scenario steps 1 to 12 and the expected result are in that file; steps 13 to 24 are in `spec/reference-scenarios/SCN-02-interactive-vegetation-3.md`. The requirements, acceptance criteria, tests and traceability of SCN-02 are below.

## Requirements

### REQ-SCN-200 — Scene and terrain are created exactly

- **Statement:** The scene of steps 1 to 3 is created with the footprint, seed, terrain and biome of the scenario, and each value reads back unchanged.
- **Priority:** must

#### AC-SCN-200.1 — Footprint and seed read back

- **Criterion:** `qry:scene.get` for `scn_00000000000ZN0000000000000` returns `extent.min = [-32.0, -32.0]`, `extent.max = [32.0, 32.0]` and `seed = 2026`, exactly.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 1)].
do := [qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after(1))].
expect := [min(extent(arch.ok_value(qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after(1))))) == [-32.0, -32.0], max(extent(arch.ok_value(qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after(1))))) == [32.0, 32.0], seed(arch.ok_value(qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after(1)))) == 2026].
```

#### AC-SCN-200.2 — Flat terrain height

- **Criterion:** `qry:terrain.sample` at (0.0, 0.0) returns 0.0 m exactly, and at (31.5, -31.5) returns 0.0 m exactly. The terrain grid of step 2 holds four samples of height 0.0 m, so every bilinear sample inside the footprint is 0.0 m.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 2)].
do := [qry:terrain.sample("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001", 0.0, 0.0, scn.state_after(2)), qry:terrain.sample("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001", 31.5, -31.5, scn.state_after(2))].
expect := [height(arch.ready_value(qry:terrain.sample("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001", 0.0, 0.0, scn.state_after(2)))) == Some(0.0), height(arch.ready_value(qry:terrain.sample("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001", 31.5, -31.5, scn.state_after(2)))) == Some(0.0), heights(env.terrain_grid(scn.state_after(2), "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001")) == [0.0, 0.0, 0.0, 0.0], env.footprint_sample_range(scn.state_after(2), "scn_00000000000ZN0000000000000", "ter_00000000000ZN0000000000001") == [0.0, 0.0]].
```

### REQ-SCN-201 — Tree generation is deterministic and inspectable

- **Statement:** The tree instance of step 4 evaluates to one output with a trunk chain, branch chains and foliage parts, and the same inputs give the same output bytes.
- **Priority:** must

#### AC-SCN-201.1 — Output structure

- **Criterion:** The `parts` output of `gin_00000000000ZN0000000000003` holds exactly one chain with `is_trunk` set, at least 20 branch chains, and one foliage part. Its height from root to crown top is 10.0 m within 1e-9 m.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("scn-02", 4)].
do := [qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(4))].
expect := [flora.part_count(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(4))), Trunk()) == 1, flora.part_count(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(4))), Branch()) >= 20, flora.part_count(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(4))), Foliage()) == 1, f64.abs(flora.crown_height_m(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(4)))) - 10.0) =< 1.0e-9].
```

#### AC-SCN-201.2 — Output is a pure function of its inputs

- **Criterion:** Evaluating the same instance twice in a fresh project gives equal `ContentHash` values of the output (contracts §10 and §12).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-02", 0)].
do := [fresh_session([run_steps("SCN-02", 1, 4)]), fresh_session([run_steps("SCN-02", 1, 4)])].
expect := [at(1, syn.output_content_hash("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003")) == at(2, syn.output_content_hash("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003"))].
```

### REQ-SCN-202 — The structure of the tree, the bush and the grass is visible in Part inspection

- **Statement:** The Part inspection of step 5 shows each part of the tree, the bush and the grass in a categorical colour that depends only on its part id.
- **Priority:** must

#### AC-SCN-202.1 — Part inspection golden image

- **Criterion:** The canonical render of the scene with the tree at view `tree-part` and width 320 matches the golden record `crates/eidovra-conformance/goldens/scn02-vegetation.tree-part.320.golden` byte for byte.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-02", 5), view("tree-part"), width(320)].
golden := "crates/eidovra-conformance/goldens/scn02-vegetation.tree-part.320.golden".
tolerance := exact.
expect := [ren.canonical_output(scn.state_after(5), "tree-part", 320) == ren.golden_output("crates/eidovra-conformance/goldens/scn02-vegetation.tree-part.320.golden")].
```

#### AC-SCN-202.2 — Part colours of the three instances

- **Criterion:** For the `parts` output of each of `gin_00000000000ZN0000000000003`, `gin_00000000000ZN0000000000004` and `gin_00000000000ZN0000000000005`, every part id `p >= 1` of the canonical part render (`RenderOutput.part`) is drawn in the colour given by `overlays-inspection` §3.3.2 for `p`: the base `PART_BASE[(p - 1) mod 7]` and the variant `((p - 1) div 7) mod 2 == 1`. Part id 0 is `#808080`. Two part ids below 15 never share a colour.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 7)].
do := [qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "parts", scn.state_after(7)), qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000004", "parts", scn.state_after(7)), qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "parts", scn.state_after(7))].
expect := [viewport.part_colour_mismatches(scn.part_render(scn.state_after(7), "gin_00000000000ZN0000000000003")) == [], viewport.part_colour_mismatches(scn.part_render(scn.state_after(7), "gin_00000000000ZN0000000000004")) == [], viewport.part_colour_mismatches(scn.part_render(scn.state_after(7), "gin_00000000000ZN0000000000005")) == [], viewport.part_colour(0) == Rgb(128, 128, 128), viewport.colour_collisions(15) == []].
```

### REQ-SCN-203 — Bush generation and stems

- **Statement:** The bush instance of step 6 evaluates with every stem root pinned on the ground plane.
- **Priority:** must

#### AC-SCN-203.1 — Pinned stem roots

- **Criterion:** Every stem chain of the `physics` output of `gin_00000000000ZN0000000000004` has its first particle at `y = 0.0` m within 1e-9 m, and its root spec is `Pinned`.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("scn-02", 6)].
do := [qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000004", "physics", scn.state_after(6))].
expect := [flora.stem_root_y_max_abs(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000004", "physics", scn.state_after(6)))) =< 1.0e-9, flora.stem_root_specs(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000004", "physics", scn.state_after(6)))) == [Pinned()]].
```

### REQ-SCN-204 — Grass generation

- **Statement:** The grass instance of step 7 evaluates to blade placements that lie inside the bounds of its grass output.
- **Priority:** must

#### AC-SCN-204.1 — Blade count and bounds

- **Criterion:** The `parts` output of `gin_00000000000ZN0000000000005` for seed `1001` holds between 1 and 40 blade `Polyline` parts inclusive, and the first point of every blade lies inside the `bounds` output of the same instance.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 7)].
do := [qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "parts", scn.state_after(7)), qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "bounds", scn.state_after(7))].
expect := [seed(map.get(syn.instances(scn.state_after(7), "doc_01HZX7M4R0F5PN8QKT2VXW9BYA"), "gin_00000000000ZN0000000000005")) == 1001, flora.part_count(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "parts", scn.state_after(7))), Blade()) >= 1, flora.part_count(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "parts", scn.state_after(7))), Blade()) =< 40, flora.blade_first_points_outside(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "parts", scn.state_after(7))), arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000005", "bounds", scn.state_after(7)))) == []].
```

### REQ-SCN-205 — Physical properties are editable and take effect

- **Statement:** Changing a physical property of the tree (step 12) changes the value that the generator output and the sandbox read.
- **Priority:** must

#### AC-SCN-205.1 — Generator clause: drag coefficient change

- **Criterion:** After step 12, `qry:generator.output` (output `wind`) of `gin_00000000000ZN0000000000003` reports `drag_coefficient = 1.2` exactly.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 12)].
do := [qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "wind", scn.state_after(12))].
expect := [drag_coefficient(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "wind", scn.state_after(12)))) == 1.2].
```

#### AC-SCN-205.2 — Out-of-range rejection

- **Criterion:** `wind_drag_coefficient = 1.6` is refused with `err:generator.param_out_of_range` and the instance keeps 0.9 exactly.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 4)].
do := [cmd:generator.instance_set_params("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", map.single("wind_drag_coefficient", 1.6), [], scn.state_after(4))].
expect := [cmd:generator.instance_set_params("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", map.single("wind_drag_coefficient", 1.6), [], scn.state_after(4)) == Err("generator.param_out_of_range"), map.get(overrides(map.get(syn.instances(scn.state_after(4), "doc_01HZX7M4R0F5PN8QKT2VXW9BYA"), "gin_00000000000ZN0000000000003")), "wind_drag_coefficient") == 0.9, map.get(overrides(map.get(syn.instances(arch.state_after(scn.state_after(4), cmd:generator.instance_set_params("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", map.single("wind_drag_coefficient", 1.6), [], scn.state_after(4))), "doc_01HZX7M4R0F5PN8QKT2VXW9BYA"), "gin_00000000000ZN0000000000003")), "wind_drag_coefficient") == 0.9].
```

#### AC-SCN-205.3 — Sandbox clause: drag after reset

- **Criterion:** After `sim.reset` (step 16), `qry:sim.state` reports at step 0 the `state_hash` that step 15 reported, and the sandbox build reads the tree's wind inputs from the output read in step 12: `drag_coefficient = 1.2` and the `drag_area_m2` of that output. Both are equal to the values of `qry:generator.output` (output `wind`) of `gin_00000000000ZN0000000000003`, exactly.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-02", 16)].
do := [cmd:sim.reset(scn.state_after(15)), qry:sim.state(scn.state_after(16))].
expect := [step(arch.ok_value(qry:sim.state(scn.state_after(16)))) == 0, state_hash(arch.ok_value(qry:sim.state(scn.state_after(16)))) == state_hash(arch.ok_value(qry:sim.state(scn.state_after(15)))), drag_coefficient(sim.wind_inputs(scn.state_after(16), "sob_00000000000ZN0000000000007")) == 1.2, drag_coefficient(sim.wind_inputs(scn.state_after(16), "sob_00000000000ZN0000000000007")) == drag_coefficient(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "wind", scn.state_after(12)))), drag_area_m2(sim.wind_inputs(scn.state_after(16), "sob_00000000000ZN0000000000007")) == drag_area_m2(arch.ok_value(qry:generator.output("doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "gin_00000000000ZN0000000000003", "wind", scn.state_after(12))))].
```

### REQ-SCN-206 — Wind zones convert exactly

- **Statement:** The wind zone of step 11 converts to the PHY wind field of interaction-physics §2.1 exactly.
- **Priority:** must

#### AC-SCN-206.1 — Conversion values

- **Criterion:** `wind_field(gust_east)` gives `base_velocity = [4.0, 0.0, 0.0]`, `gust.amplitude = 2.0`, `gust.frequency = 1/6` Hz within 1e-15, `gust.spatial_scale = 20.0`, `gust.octaves = 2`, `seed = 9001`, `bounds = Some(min [-32, 0, -32], max [32, 30, 32])`.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(base_velocity(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001))) == [4.0, 0.0, 0.0]
        and amplitude(gust(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001)))) == 2.0
        and f64.abs(frequency(gust(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001)))) - 1.0 / 6.0) =< 1.0e-15
        and spatial_scale(gust(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001)))) == 20.0
        and octaves(gust(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001)))) == 2
        and seed(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001))) == 9001
        and bounds(env.wind_field(WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 4.0, 0.5, 6.0, 9001))) == Some(Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]))).
evidence := concrete.
```

#### AC-SCN-206.2 — Zone limits

- **Criterion:** A zone with `speed_mps = 61.0` is refused with `err:scene.wind_invalid`; a zone list of 17 zones is refused with `err:scene.limit_exceeded`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 11)].
do := [cmd:scene.set_wind("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", [WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 61.0, 0.5, 6.0, 9001)], scn.state_after(11)), cmd:scene.set_wind("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", array.tabulate(17, scn.wind_zone), scn.state_after(11))].
expect := [cmd:scene.set_wind("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", [WindZone("gust_east", Aabb3([-32.0, 0.0, -32.0], [32.0, 30.0, 32.0]), [1.0, 0.0, 0.0], 61.0, 0.5, 6.0, 9001)], scn.state_after(11)) == Err("scene.wind_invalid"), cmd:scene.set_wind("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", array.tabulate(17, scn.wind_zone), scn.state_after(11)) == Err("scene.limit_exceeded")].
```

### REQ-SCN-207 — Character collider is kinematic and moves exactly

- **Statement:** The character body of steps 13 and 17 is kinematic, and the ten `sim.move_collider` inputs place it at the stated transforms. Every input addresses the `ColliderId` `{instance, collider}` whose `collider` is `col_00000000000ZN000000000000B`, the capsule collider of the character object `sob_00000000000ZN000000000000C`, and whose `instance` is copied from the `SimColliderEntry` of `qry:sim.colliders` in step 15 (`physics/sandbox-control.md` section 2.1).
- **Priority:** must

#### AC-SCN-207.1 — Kinematic check

- **Criterion:** `qry:physics.describe` for `ast_00000000000ZN0000000000009` reports the body motion `Kinematic`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 13)].
do := [qry:physics.describe("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "ast_00000000000ZN0000000000009", scn.state_after(13))].
expect := [motion(array.at(bodies(arch.ok_value(qry:physics.describe("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "ast_00000000000ZN0000000000009", scn.state_after(13)))), 0)) == Kinematic()].
```

#### AC-SCN-207.2 — Transforms at the stated steps

- **Criterion:** The x translation of the character body, read with `qry:sim.body` on `{"body":{"rigid":0}}` (the only rigid body of the sandbox, see the derivation of step 15) at steps 0, 60, 540 and 600, is -6.0, -6.0, 3.6 and 4.8 m within 1e-9 m, with y = z = 0.0. A `sim.move_collider` with `at_step = S` is applied in the step that starts at `S`, so the state after 60 steps holds the target of `S = 0`, the state after 540 steps holds the target of `S = 480`, and the state after 600 steps holds the target of `S = 540`.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("scn-02", 17)].
do := [qry:sim.body(Rigid(0), scn.state_at_sim_step(0)), qry:sim.body(Rigid(0), scn.state_at_sim_step(60)), qry:sim.body(Rigid(0), scn.state_at_sim_step(540)), qry:sim.body(Rigid(0), scn.state_at_sim_step(600))].
expect := [f64.abs(x(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(0))))) - (-6.0)) =< 1.0e-9, f64.abs(x(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(60))))) - (-6.0)) =< 1.0e-9, f64.abs(x(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(540))))) - (3.6)) =< 1.0e-9, f64.abs(x(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(600))))) - (4.8)) =< 1.0e-9, y(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(0))))) == 0.0, z(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(0))))) == 0.0, y(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(60))))) == 0.0, z(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(60))))) == 0.0, y(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(540))))) == 0.0, z(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(540))))) == 0.0, y(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(600))))) == 0.0, z(position(arch.ok_value(qry:sim.body(Rigid(0), scn.state_at_sim_step(600))))) == 0.0, sim.last_applied_move_step(scn.state_at_sim_step(60)) == 0, sim.last_applied_move_step(scn.state_at_sim_step(540)) == 480, sim.last_applied_move_step(scn.state_at_sim_step(600)) == 540].
```

### REQ-SCN-208 — Scatter density and tile determinism

- **Statement:** The grass scatter rule of step 8 produces the same members for a tile on every run, and its member count respects the density bound of `environments/scatter` §4.3.
- **Priority:** must

#### AC-SCN-208.1 — Tile reproducibility

- **Criterion:** `qry:scatter.preview_tile` for tile (0, 0) returns the same member list in two runs of the same project, equal to the byte.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-02", 8)].
do := [qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.run_state_after(8, 1)), qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.run_state_after(8, 2))].
expect := [bytes_equal(enc.tile_members(arch.ready_value(qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.run_state_after(8, 1)))), enc.tile_members(arch.ready_value(qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.run_state_after(8, 2)))))].
```

#### AC-SCN-208.2 — Density upper bound

- **Criterion:** For tile (0, 0) of side `T = 8.0 m` (`TileSize::M8`, step 1), the member count is at most 551. The bound is `4 (1 + r / T)² · density_per_m2 · T²` with `r = 0.3` m, `density_per_m2 = 2.0` and `T² = 64` m², which is 551.1 (`environments/scatter` §4.3, AC-ENV-046.1); the environmental filters can only lower it. The owner claims no lower bound on the realized rate (§4.3), so no lower bound is asserted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 8)].
do := [qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.state_after(8))].
expect := [chunking_tile_m(env.scene(scn.state_after(8), "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000")) == M8(), array.len(placements(arch.ready_value(qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.state_after(8))))) =< 551, f64.of_int(array.len(placements(arch.ready_value(qry:scatter.preview_tile("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006", TileIndex(0, 0), Final(), scn.state_after(8)))))) =< 4.0 * (1.0 + 0.3 / 8.0) * (1.0 + 0.3 / 8.0) * 2.0 * 64.0].
```

### REQ-SCN-209 — Sandbox physical responses to wind and collider

- **Statement:** Under the wind of step 11 and the character of steps 13 and 17, the tree branches move, the tree root stays pinned, and the bush trigger reports entry.
- **Priority:** must

#### AC-SCN-209.1 — Branch displacement

- **Criterion:** At step 600, the branch particle `p` of step 19 (the particle of the tree's branch chains nearest the character path at step 0) displaces more than 0.01 m in the +x direction from its step-0 position.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("scn-02", 19)].
do := [qry:sim.body(Particle(sim.nearest_branch_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))), -6.0, 4.8, 0.0)), scn.state_at_sim_step(0)), qry:sim.body(Particle(sim.nearest_branch_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))), -6.0, 4.8, 0.0)), scn.state_at_sim_step(600))].
expect := [x(position(arch.ok_value(qry:sim.body(Particle(sim.nearest_branch_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))), -6.0, 4.8, 0.0)), scn.state_at_sim_step(600))))) - x(position(arch.ok_value(qry:sim.body(Particle(sim.nearest_branch_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))), -6.0, 4.8, 0.0)), scn.state_at_sim_step(0))))) > 0.01].
```

#### AC-SCN-209.2 — Pinned root

- **Criterion:** The trunk root particle of the tree stays at its step-0 position within 1e-9 m for all 600 steps.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [fixture("scn-02", 19)].
do := [qry:sim.body(Particle(sim.trunk_root_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))))), scn.state_at_sim_step(0)), qry:sim.body(Particle(sim.trunk_root_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0))))), scn.state_at_sim_step(600))].
expect := [sim.max_particle_drift(sim.trunk_root_particle(arch.ok_value(qry:sim.bodies(scn.state_at_sim_step(0)))), 0, 600) =< 1.0e-9].
```

#### AC-SCN-209.3 — Trigger event

- **Criterion:** `qry:sim.events` with `{"from_step":0,"limit":4096}` holds at least one `TriggerEntered` event with event name `bush_entered`, whose step is 119, 120 or 121. The envelope of the bush is the ellipsoid of radii `[0.7, 0.55, 0.7]` m centred at `(-3.0, 0.55, 0.5)` m, which spans z from -0.2 m to 1.2 m and x from -3.7 m to -2.3 m. The character capsule (radius 0.3 m, axis on z = 0 m) overlaps it in z over [-0.2, 0.3] m, a depth of 0.5 m. The capsule first overlaps the envelope when its target is x = -3.6 m, the target held from step 120 (`S = 120`).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 20), fixture("bush trigger ellipsoid radii and centre", [0.7, 0.55, 0.7], [-3.0, 0.55, 0.5]), fixture("character capsule radius", 0.3), fixture("move_collider target x held from step 120", -3.6)].
do := [qry:sim.events(0, 4096, scn.state_at_sim_step(600))].
expect := [array.len(sim.trigger_entry_steps(arch.ok_value(qry:sim.events(0, 4096, scn.state_at_sim_step(600))), "bush_entered")) >= 1, array.any(sim.trigger_entry_steps(arch.ok_value(qry:sim.events(0, 4096, scn.state_at_sim_step(600))), "bush_entered"), Same(119)) or array.any(sim.trigger_entry_steps(arch.ok_value(qry:sim.events(0, 4096, scn.state_at_sim_step(600))), "bush_entered"), Same(120)) or array.any(sim.trigger_entry_steps(arch.ok_value(qry:sim.events(0, 4096, scn.state_at_sim_step(600))), "bush_entered"), Same(121)), sim.first_overlap_step([0.3], [0.7, 0.55, 0.7], [-3.0, 0.55, 0.5], -3.6) == 120].
```

### REQ-SCN-210 — Simulation is reproducible from its recording

- **Statement:** The recording of step 18 replays to the same state hash.
- **Priority:** must

#### AC-SCN-210.1 — Replay hash equality

- **Criterion:** The `final_hash` of the `ReplayResult` of the replay job of step 20 equals the `state_hash` that `qry:sim.state` reported at step 600 in step 17, exactly. The replay job reports no `err:sim.replay_diverged`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-02", 20)].
do := [cmd:sim.replay(scn.recording_hash(18), scn.state_after(19))].
expect := [final_hash(arch.ok_value(scn.job_result(20))) == state_hash(arch.ok_value(qry:sim.state(scn.state_at_sim_step(600)))), arch.error_code(scn.job_result(20)) \== Some("sim.replay_diverged")].
```

### REQ-SCN-211 — Runtime export is exact or refused

- **Statement:** The runtime package of steps 21 to 23 holds the scene, the tree, the bush, the grass and the grass scatter rule. Exported vegetation physics is limited to rigid colliders and triggers (ADR-0772): chain-bearing outputs with `physics_enabled = true` are refused with the defined code and write no package, and with `physics_enabled = false` they export with an empty `PhysicsDecl`.
- **Priority:** must

#### AC-SCN-211.1 — Chain-bearing vegetation physics is refused

- **Criterion:** With `physics_enabled = true` on the tree, bush and grass instances, `cmd:export.compile` (step 22 (a)) fails with `err:export.constraint_unsupported` and details `kind = "particle_endpoint"`, the kind of the first refused constraint (the stretch `Distance` between particle endpoints of the first chain body of the tree, the first generated source in ascending instance id order; `export/rig-physics-scene.md` section 9 rule 3, AC-EXP-048.3 and AC-EXP-048.6), and no package is produced. The bush trigger ellipsoid is not the cause: it is encoded in `triggers` (ADR-0772 item 2, AC-EXP-048.2).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-02", 21), fixture("physics_enabled", true, ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005"])].
do := [cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after(21))].
expect := [cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after(21)) == Err("export.constraint_unsupported"), arch.error_detail(cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after(21)), "kind") == "particle_endpoint", export.first_refused_constraint_kind(scn.state_after(21), "exp_00000000000ZN000000000000D") == "particle_endpoint", export.refused_non_constraint_items(scn.state_after(21), "exp_00000000000ZN000000000000D") == [], export.package_count(scn.state_after(21)) == 0].
```

#### AC-SCN-211.2 — Package validity

- **Criterion:** The package written in step 23 passes `qry:export.validate_package` with zero issues, and its manifest `scenes` array holds one `SceneDecl` for `scn_00000000000ZN0000000000000`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-02", 23)].
forward := [cmd:export.write(request_hash(scn.call_result(22, "export.compile", 3)), scn.destination(23), false, scn.state_after_call(22, 3))].
backward := [qry:export.validate_package(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after(23))].
expect := [array.len(issues(arch.ok_value(qry:export.validate_package(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after(23))))) == 0, array.len(scenes(export.package_manifest(scn.state_after(23)))) == 1, source_id(array.at(scenes(export.package_manifest(scn.state_after(23))), 0)) == "scn_00000000000ZN0000000000000"].
```

#### AC-SCN-211.3 — Package holds the placed objects

- **Criterion:** The `SceneDecl` of the manifest of step 23 holds three `objects` entries, in the order of the scene's `object_order`, which is the order in which the placement steps appended the objects (`cmd:scene.object_add` appends, so the last entry is the top of the draw order, REQ-ENV-012): `tree_01`, `bush_01` and `character_01`. Each entry's `bounds_m` equals the world bounds that `qry:scene.inspect_object` reports for that object in the scene of step 24. The `biomes` array holds one entry named `meadow`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-02", 24)].
forward := [cmd:export.write(request_hash(scn.call_result(22, "export.compile", 3)), scn.destination(23), false, scn.state_after_call(22, 3))].
backward := [qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN0000000000007"), scn.state_after(24)), qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN0000000000008"), scn.state_after(24)), qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN000000000000C"), scn.state_after(24))].
expect := [array.len(objects(array.at(scenes(export.package_manifest(scn.state_after(24))), 0))) == 3, array.sort(export.scene_object_names(array.at(scenes(export.package_manifest(scn.state_after(24))), 0))) == array.sort(env.object_names(scn.state_after(24), "scn_00000000000ZN0000000000000")), export.scene_object_names(array.at(scenes(export.package_manifest(scn.state_after(24))), 0)) == ["tree_01", "bush_01", "character_01"], export.scene_object_names(array.at(scenes(export.package_manifest(scn.state_after(24))), 0)) == env.object_names_in_order(scn.state_after(24), "scn_00000000000ZN0000000000000"), bounds_m(array.at(objects(array.at(scenes(export.package_manifest(scn.state_after(24))), 0)), 0)) == world_bounds(arch.ok_value(qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN0000000000007"), scn.state_after(24)))), bounds_m(array.at(objects(array.at(scenes(export.package_manifest(scn.state_after(24))), 0)), 1)) == world_bounds(arch.ok_value(qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN0000000000008"), scn.state_after(24)))), bounds_m(array.at(objects(array.at(scenes(export.package_manifest(scn.state_after(24))), 0)), 2)) == world_bounds(arch.ok_value(qry:scene.inspect_object("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", Authored("sob_00000000000ZN000000000000C"), scn.state_after(24)))), array.len(biomes(export.package_manifest(scn.state_after(24)))) == 1, name(array.at(biomes(export.package_manifest(scn.state_after(24))), 0)) == "meadow"].
```

#### AC-SCN-211.4 — Tree, bush and grass representations are in the package

- **Criterion:** `ErfManifest.assets` of the package of step 22 (c) holds four `AssetDecl`: the character first, then the generator instances in ascending instance id text order, with `source_id` equal to `gin_00000000000ZN0000000000003`, `gin_00000000000ZN0000000000004` and `gin_00000000000ZN0000000000005` (`export/generated-sources.md` section 2). `SceneDecl.scatters` holds exactly one `ScatterDecl` with `source_id` `sct_00000000000ZN0000000000006`, exactly one member whose `asset` is 3 (the index of the grass `AssetDecl`), and `count` equal to the sum of the member counts of `qry:scatter.preview_tile` over every tile of the scene extent. The manifest of `qry:export.package` holds one `ManifestEntry` per `CompiledFile` (`export/compile-pipeline.md` section 4); an entry belongs to an object when the declaration that names its file belongs to that object, not by file name. For each of the three generator instances the entries that belong to it number `sum over its meshes of (2 + u + j + w)`, plus the textures of its textured meshes, where the meshes and textures are those of its `AssetDecl` (`export/generated-sources.md` section 2); the grass instance is counted with the tree and the bush because its `AssetDecl` is in `ErfManifest.assets`. For the scatter rule `sct_00000000000ZN0000000000006` exactly two entries belong to it, its `placements` and `member_of` buffers (`export/generated-sources.md` section 3). No other entry belongs to these objects: `erf.json` and the files of the character, the terrain and the scene are not counted. Each counted entry's `sha256_hex` is 64 lowercase hexadecimal characters equal to the SHA-256 of the file written in step 23, and its `bytes` equals that file's length.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-02", 23)].
forward := [cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after_call(22, 2))].
backward := [qry:export.package(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))].
expect := [array.len(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)))) == 4, source_id(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)) == "ast_00000000000ZN0000000000009", source_id(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 1)) == "gin_00000000000ZN0000000000003", source_id(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 2)) == "gin_00000000000ZN0000000000004", source_id(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 3)) == "gin_00000000000ZN0000000000005", array.len(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0))) == 1, source_id(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0)) == "sct_00000000000ZN0000000000006", array.len(members(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0))) == 1, asset(array.at(members(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0)), 0)) == 3, count(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0)) == scatter.preview_member_total(scn.state_after_call(22, 3), "scn_00000000000ZN0000000000000", "sct_00000000000ZN0000000000006"), array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000003")) == export.buffer_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 1)) + export.texture_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 1)), array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000004")) == export.buffer_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 2)) + export.texture_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 2)), array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000005")) == export.buffer_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 3)) + export.texture_file_total(array.at(assets(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 3)), array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "sct_00000000000ZN0000000000006")) == 2, array.sort(export.entry_buffer_indices(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "sct_00000000000ZN0000000000006"))) == array.sort([placements(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0)), member_of(array.at(scatters(array.at(scenes(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))), 0)), 0))]), array.len(export.entries_of_sources(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005", "sct_00000000000ZN0000000000006"])) == array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000003")) + array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000004")) + array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "gin_00000000000ZN0000000000005")) + array.len(export.entries_of_source(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "sct_00000000000ZN0000000000006")), export.entries_with_malformed_sha256(export.entries_of_sources(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005", "sct_00000000000ZN0000000000006"])) == [], export.entries_with_wrong_sha256(export.entries_of_sources(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005", "sct_00000000000ZN0000000000006"]), scn.destination(23)) == [], export.entries_with_wrong_length(export.entries_of_sources(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005", "sct_00000000000ZN0000000000006"]), scn.destination(23)) == []].
```

#### AC-SCN-211.5 — Vegetation with physics off exports an empty PhysicsDecl

- **Criterion:** After step 22 (b), the compile of step 22 (c) with `physics: "Primitives"` succeeds, and the `PhysicsDecl` of each of the tree, bush and grass `AssetDecl` holds no body and no constraint (AC-EXP-048.6). The `AssetDecl` of the character holds one `BodyDecl` with `kinematic` true and one `ColliderDecl::Capsule` of radius 0.3 m in `colliders`, and no trigger.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-02", 22), fixture("physics_enabled", false, ["gin_00000000000ZN0000000000003", "gin_00000000000ZN0000000000004", "gin_00000000000ZN0000000000005"])].
forward := [cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after_call(22, 2))].
backward := [qry:export.package(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3))].
expect := [arch.error_code(cmd:export.compile("exp_00000000000ZN000000000000D", false, scn.state_after_call(22, 2))) == None(), bodies(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "tree"))) == [], constraints(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "tree"))) == [], bodies(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "bush"))) == [], constraints(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "bush"))) == [], bodies(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "grass"))) == [], constraints(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "grass"))) == [], array.len(bodies(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character")))) == 1, kinematic(array.at(bodies(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character"))), 0)) == true, array.len(colliders(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character")))) == 1, collider_kind(array.at(colliders(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character"))), 0)) == Capsule(), radius(array.at(colliders(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character"))), 0)) == 0.3, array.len(triggers(physics(export.asset_decl(export.manifest_of(request_hash(scn.call_result(22, "export.compile", 3)), scn.state_after_call(22, 3)), "character")))) == 0].
```

### REQ-SCN-212 — Whole-scene golden image

- **Statement:** The scene at the end of step 20 renders to a fixed canonical image.
- **Priority:** must

#### AC-SCN-212.1 — Scene golden

- **Criterion:** The canonical render at view `scene-normal`, width 320, matches `crates/eidovra-conformance/goldens/scn02-vegetation.scene-normal.320.golden` byte for byte, and the manifest entry in `crates/eidovra-conformance/goldens/manifest.bin` holds the same `GoldenKey`. The canonical render reads the document state at the head revision (authored and generated content only). The sandbox pose at step 600 is not an input, because a canonical render is a pure function of its explicit inputs (contracts §2, rule 1).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-02", 20), view("scene-normal"), width(320)].
golden := "crates/eidovra-conformance/goldens/scn02-vegetation.scene-normal.320.golden".
tolerance := exact.
expect := [ren.canonical_output(scn.state_after(20), "scene-normal", 320) == ren.golden_output("crates/eidovra-conformance/goldens/scn02-vegetation.scene-normal.320.golden"), key(verification.manifest_entry_of_file(verification.golden_manifest(), "crates/eidovra-conformance/goldens/scn02-vegetation.scene-normal.320.golden")) == key(ren.golden_record("crates/eidovra-conformance/goldens/scn02-vegetation.scene-normal.320.golden")), ren.canonical_output(scn.state_without_sandbox(20), "scene-normal", 320) == ren.canonical_output(scn.state_after(20), "scene-normal", 320)].
```

### REQ-SCN-213 — Save round trip

- **Statement:** Saving in step 24 and reopening the project restores every value of steps 1 to 21.
- **Priority:** must

#### AC-SCN-213.1 — Reopen equality

- **Criterion:** After reopening, `qry:scene.get`, `qry:scene.objects`, `qry:export.profile_get` and `qry:generator.output` for every instance return values equal to those read before the save.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-02", 24)].
forward := [cmd:project.save("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C")].
backward := [cmd:project.close("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", false, true), cmd:project.open("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C")].
expect := [qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after_reopen(24)) == qry:scene.get("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", scn.state_after(24)), qry:scene.objects("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", None(), 16, scn.state_after_reopen(24)) == qry:scene.objects("prj_01HZX7M4Q2K9TR5VBN8WJ3GD6C", "doc_01HZX7M4R0F5PN8QKT2VXW9BYA", "scn_00000000000ZN0000000000000", None(), 16, scn.state_after(24)), qry:export.profile_get("exp_00000000000ZN000000000000D", scn.state_after_reopen(24)) == qry:export.profile_get("exp_00000000000ZN000000000000D", scn.state_after(24)), scn.generator_outputs(scn.state_after_reopen(24)) == scn.generator_outputs(scn.state_after(24))].
```

## Test entries

### TEST-SCN-200 — Scene walk-through (steps 1 to 14)

- **Verifies:** AC-SCN-200.1, AC-SCN-200.2, AC-SCN-201.1, AC-SCN-203.1, AC-SCN-204.1, AC-SCN-205.1, AC-SCN-205.2, AC-SCN-206.2, AC-SCN-207.1
- **Method:** integration. Runs steps 1 to 14 as commands on a fresh project, asserting each receipt and each `qry:` value of the rows.

### TEST-SCN-201 — Generator determinism

- **Verifies:** AC-SCN-201.2
- **Method:** replay. Runs steps 1 to 4 in a fresh project twice (two fresh sessions from the preconditions) and compares the `ContentHash` of the output of the tree instance `gin_00000000000ZN0000000000003` of the two runs.

### TEST-SCN-202 — Part inspection golden and colours

- **Verifies:** AC-SCN-202.1, AC-SCN-202.2
- **Method:** golden-image for AC-SCN-202.1 (canonical render of step 5 compared with `scn02-vegetation.tree-part.320.golden`); integration for AC-SCN-202.2 (runs steps 1 to 7 and reads the part render of the three instances).

### TEST-SCN-203 — Wind conversion

- **Verifies:** AC-SCN-206.1
- **Method:** unit. Calls `wind_field` on the zone of step 11 and compares fields.

### TEST-SCN-204 — Scatter tile reproducibility and density

- **Verifies:** AC-SCN-208.1, AC-SCN-208.2
- **Method:** replay for AC-SCN-208.1 (two runs, byte equality); integration for the density bound of AC-SCN-208.2.

### TEST-SCN-205 — Sandbox walk-through (steps 15 to 20)

- **Verifies:** AC-SCN-205.3, AC-SCN-207.2, AC-SCN-209.1, AC-SCN-209.2, AC-SCN-209.3, AC-SCN-210.1
- **Method:** replay. Runs steps 1 to 20 with the commands of the rows (the steps before 15 are needed to build the sandbox), asserting the state at steps 0, 60, 540 and 600, the trigger event, and the replay hash.

### TEST-SCN-206 — Export refusal and package

- **Verifies:** AC-SCN-211.1, AC-SCN-211.2, AC-SCN-211.3, AC-SCN-211.4, AC-SCN-211.5
- **Method:** integration for the refusal; round-trip for the written package and its manifest.

### TEST-SCN-207 — Scene golden image

- **Verifies:** AC-SCN-212.1
- **Method:** golden-image. Canonical render at step 20 compared with `scn02-vegetation.scene-normal.320.golden` and the manifest entry.

### TEST-SCN-208 — Save round trip

- **Verifies:** AC-SCN-213.1
- **Method:** round-trip. Saves, reopens and compares queries.

## Traceability

| Step | Commands and queries | Requirements of the areas involved |
|---|---|---|
| 1 | `cmd:scene.create`, `qry:scene.get` | ENV: REQ-ENV-001, REQ-ENV-002, REQ-ENV-003; DATA: REQ-DATA-028 |
| 2 | `cmd:terrain.create`, `qry:terrain.sample` | ENV: REQ-ENV-020, REQ-ENV-021, REQ-ENV-022, REQ-ENV-102 |
| 3 | `cmd:biome.create`, `qry:biome.evaluate` | ENV: REQ-ENV-026, REQ-ENV-027 |
| 4 | `cmd:generator.instance_create`, `qry:generator.status`, `qry:generator.output` | SYN: REQ-SYN-020, REQ-SYN-022, REQ-SYN-023; GRM: REQ-GRM-500, REQ-GRM-508, REQ-GRM-525 |
| 5 | `cmd:viewport.set_inspect`, `qry:generator.inspect`, `qry:generator.output` | UI: REQ-UI-507; GRM: REQ-GRM-525; SYN: REQ-SYN-023 |
| 6 | `cmd:generator.instance_create`, `qry:generator.output` | GRM: REQ-GRM-526, REQ-GRM-527 |
| 7 | `cmd:generator.instance_create`, `qry:generator.status` | GRM: REQ-GRM-529; SYN: REQ-SYN-023 |
| 8 | `cmd:scatter.rule_create`, `qry:scatter.preview_tile` | ENV: REQ-ENV-040, REQ-ENV-041, REQ-ENV-042 |
| 9 | `cmd:scene.object_add`, `qry:scene.objects`, `qry:scene.inspect_object` | ENV: REQ-ENV-005, REQ-ENV-006, REQ-ENV-007, REQ-ENV-012, REQ-ENV-100; GRM: REQ-GRM-555 |
| 10 | `cmd:scene.object_add`, `qry:scene.objects` | ENV: REQ-ENV-100; GRM: REQ-GRM-526, REQ-GRM-527 |
| 11 | `cmd:scene.set_wind` | ENV: REQ-ENV-104; PHY: REQ-PHY-023, REQ-PHY-022 |
| 12 | `cmd:generator.instance_set_params`, `qry:generator.output` | SYN: REQ-SYN-020, REQ-SYN-022; GRM: REQ-GRM-555 |
| 13 | `cmd:asset.create`, `cmd:physics.body_set`, `cmd:physics.collider_add`, `qry:physics.check`, `qry:node.get` | DATA: REQ-DATA-029; PHY: REQ-PHY-004, REQ-PHY-005, REQ-PHY-006, REQ-PHY-007, REQ-PHY-042 |
| 14 | `cmd:scene.object_add`, `qry:scene.objects` | ENV: REQ-ENV-005, REQ-ENV-006 |
| 15 | `cmd:sim.init`, `qry:sim.state`, `qry:generator.status` | PHY: REQ-PHY-033, REQ-PHY-011, REQ-PHY-036; ENV: REQ-ENV-079 |
| 16 | `cmd:sim.reset`, `qry:sim.state` | PHY: REQ-PHY-033, REQ-PHY-042 |
| 17 | `cmd:sim.move_collider`, `cmd:sim.step`, `qry:sim.state` | PHY: REQ-PHY-033, REQ-PHY-028, REQ-PHY-045 |
| 18 | `cmd:sim.record_start`, `cmd:sim.step`, `cmd:sim.record_stop`, `qry:sim.diagnostics` | PHY: REQ-PHY-037, REQ-PHY-038, REQ-PHY-011, REQ-PHY-020, REQ-PHY-043 |
| 19 | `qry:sim.bodies`, `qry:sim.body`, `qry:sim.contacts`, `qry:sim.events` | PHY: REQ-PHY-033, REQ-PHY-020; GRM: REQ-GRM-554 |
| 20 | `cmd:sim.replay` | PHY: REQ-PHY-037; VER: replay conformance (`verification/replay-conformance.md`) |
| 21 | `cmd:export.profile_create`, `qry:export.profile_get` | EXP: REQ-EXP-004, REQ-EXP-008, REQ-EXP-070, REQ-EXP-071 |
| 22 | `cmd:export.compile`, `cmd:generator.instance_set_params`, `qry:generator.status`, `qry:generator.output`, `qry:export.package` | EXP: REQ-EXP-001, REQ-EXP-002, REQ-EXP-070, REQ-EXP-071; GRM: REQ-GRM-568; SYN: REQ-SYN-020 |
| 23 | `cmd:ui.export_pick_destination`, `cmd:export.write`, `qry:export.validate_package` | EXP: REQ-EXP-003, REQ-EXP-006; PLAT: `FileWriteRequest` |
| 24 | `cmd:project.save`, `qry:project.get` | PER: revision and store requirements; ARCH: `transition` (contracts §4), session state (DEF-ARCH-R3-835) |

## Deficiencies raised

The deficiencies of this scenario are recorded in `spec/reviews/resolutions/r3-scn-02.yaml` and its successors up to `spec/reviews/resolutions/r5-scn-02.yaml`. Open items name their owner there.
