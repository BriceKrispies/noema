# Requirements: terrain, elevation, climate and biomes

Owner: ENV. Model of `model-terrain-biome.md`, commands of `commands-terrain-biome.md`.

### REQ-ENV-020 — Terrain lifecycle

- **Statement:** A scene holds at most one terrain in version 1. It is created and deleted by its commands; deletion is allowed and leaves the scatter rules unchanged.
- **Priority:** must

#### AC-ENV-020.1 — Single terrain

- **Criterion:** A second `terrain.create` in a scene with a terrain fails with `err:scene.limit_exceeded` in 100% of 1 000 generated attempts.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, env.second_terrain_create_request,
        holds(cmd:terrain.create(R) == Err("scene.limit_exceeded"))).
evidence := sampled(gen.SecondTerrainCreateRequest, 1000).
```

#### AC-ENV-020.2 — Delete leaves rules unchanged

- **Criterion:** For 500 generated scenes, `terrain.delete` changes no scatter rule value and no biome value, in 100% of cases. A `terrain.delete` whose `confirm_lose` differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.terrain_delete_on_scene_with_rules_and_biomes,
        holds(env.rule_values(state_after(C)) == env.rule_values(state_before(C))
              and env.biome_values(state_after(C)) == env.biome_values(state_before(C)))).
evidence := sampled(gen.TerrainDeleteOnSceneWithRulesAndBiomes, 500).
```

### REQ-ENV-021 — Terrain source and elevation validity

- **Statement:** An authored grid has at least 2 samples per axis, `nx * nz <= MAX_TERRAIN_SAMPLES`, `cell_m` in `[0.25, 64]`, and finite heights with `|h| <= 4096`. `base_m` is in `[-4096, 4096]` and `height_scale` in `[0, 4]`.
- **Priority:** must

#### AC-ENV-021.1 — Grid rules

- **Criterion:** Grids violating any rule above are refused with `err:terrain.invalid_grid` or `err:terrain.non_finite` in 100% of 10 000 generated cases; conforming grids are accepted in 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, env.grid_candidate,
        (holds(env.violates_grid_rule(G))
            => holds(env.grid_result(G) == Err("terrain.invalid_grid") or env.grid_result(G) == Err("terrain.non_finite")))
        & (holds((\+ env.violates_grid_rule(G))) => holds(env.grid_result(G) == Ok()))).
evidence := sampled(gen.GridCandidate, 10000).
```

#### AC-ENV-021.2 — Elevation rules

- **Criterion:** `base_m` or `height_scale` outside its range is refused with `err:terrain.elevation_invalid` in 100% of 1 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, elevation_spec,
        holds((\+ env.elevation_ok(E))) => holds(env.elevation_result(E) == Err("terrain.elevation_invalid"))).
evidence := sampled(gen.ElevationSpec, 1000).
```

### REQ-ENV-022 — Generated terrain uses the grammar grid

- **Statement:** A generated terrain takes its grid from the GRM terrain-formation output (`HeightGrid`, flora-env 05 §1.1): `nx = nz = size`, `cell_m = side / (size − 1)`, `origin` at the footprint minimum. The terrain stores the instance id and the declared footprint and size. The command checks the payload against the plan's declared values and never evaluates the generator (ADR-0712).
- **Priority:** must

#### AC-ENV-022.1 — Grid identity

- **Criterion:** For 200 generated terrain-formation outputs, the ENV grid equals the GRM `HeightGrid` sample for sample (equal `f64` bit patterns) in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, env.terrain_formation_output,
        holds(array.len(samples(env.env_grid(O))) == array.len(samples(env.grm_height_grid(O))))
        & all(I, u64,
            holds(I < array.len(samples(env.grm_height_grid(O))))
            => holds(bits_equal(array.at(samples(env.env_grid(O)), I), array.at(samples(env.grm_height_grid(O)), I))))).
evidence := sampled(gen.TerrainFormationOutput, 200).
```

#### AC-ENV-022.2 — Declared-value check

- **Criterion:** For 500 generated `terrain.create` payloads with a Generated source, a payload whose `size` or footprint differs from the instance plan's declared values fails with `err:terrain.source_mismatch`, and a conforming payload succeeds, in 100% of cases, with an empty and with a full derived store giving the same result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.terrain_create_generated_payload,
        (holds(env.size_or_footprint_differs_from_plan(P)) => holds(cmd:terrain.create(P) == Err("terrain.source_mismatch")))
        & (holds((\+ env.size_or_footprint_differs_from_plan(P))) => holds(cmd:terrain.create(P) == Ok()))
        & holds(env.result_with_empty_store(P) == env.result_with_full_store(P))).
evidence := sampled(gen.TerrainCreateGeneratedPayload, 500).
```

### REQ-ENV-023 — Terrain update classes

- **Statement:** A terrain update recomputes only the derived values its changed fields affect (incremental §6): elevation changes the whole footprint; layer and cliff changes recompute nothing scatter-related; a water-level change recomputes the accepted sets of rules with `allow_submerged = false` only.
- **Priority:** must

#### AC-ENV-023.1 — No scatter work for layer changes

- **Criterion:** For 200 generated scenes with scatter rules, a change of `layers` or `cliffs` alone yields a `RegenPlan` with empty `candidate_tiles`, `accepted_tiles` and `final_tiles`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_with_rules_and_layer_or_cliff_change,
        holds(array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(final_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0)).
evidence := sampled(gen.SceneWithRulesAndLayerOrCliffChange, 200).
```

#### AC-ENV-023.2 — Water level changes only submerged-sensitive rules

- **Criterion:** For 200 generated scenes, a change of `water_level_m` alone yields accepted-stage entries only for rules with `allow_submerged = false`, and no candidate stage, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_water_level_change,
        holds(array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0)
        & all(K, env.rule_tile,
            holds(array.any(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C))), Same(K)))
            => holds(allow_submerged(env.rule_of(scene_after(C), K)) == false))).
evidence := sampled(gen.SceneAndWaterLevelChange, 200).
```

### REQ-ENV-024 — Bounded sculpting

- **Statement:** `terrain.set_heights` writes exactly the samples of its rectangle and no others. The rectangle is non-empty, inside the grid, and at most `MAX_SCULPT_CELLS` samples.
- **Priority:** must

#### AC-ENV-024.1 — Only the rectangle changes

- **Criterion:** For 1 000 random rectangles and value lists, samples outside the rectangle are bit-equal before and after, and samples inside equal the payload, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.rectangle_and_value_list,
        all(I, u64,
            holds(I < array.len(env.samples_before(C)))
            => ((holds((\+ env.sample_inside_rectangle(C, I)))
                    => holds(bits_equal(array.at(env.samples_before(C), I), array.at(env.samples_after(C), I))))
                & (holds(env.sample_inside_rectangle(C, I))
                    => holds(array.at(env.samples_after(C), I) == env.payload_value(C, I)))))).
evidence := sampled(gen.RectangleAndValueList, 1000).
```

### REQ-ENV-025 — Climate fields

- **Statement:** The climate fields `moisture` and `temperature` are `ParamField` values whose outputs are clamped to `[0, 1]`. Their evaluation is a pure function of the point, the terrain and the scene seed.
- **Priority:** must

#### AC-ENV-025.1 — Output range and determinism

- **Criterion:** For 100 000 random points and 100 random `ParamField` values, every output lies in `[0, 1]`, and two evaluations of the same inputs are bit-equal, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.point_and_param_field,
        holds(0.0 =< env.first_evaluation(C) and env.first_evaluation(C) =< 1.0
              and bits_equal(env.first_evaluation(C), env.second_evaluation(C)))).
evidence := sampled(gen.PointAndParamField(100), 100000).
```

#### AC-ENV-025.2 — Noise reference values

- **Criterion:** `ParamField::Noise` with the parameters of `TEST-ENV-012`'s fixture returns the reference values stored in the fixture bit for bit (equal `f64` bit patterns), on native and wasm32 builds, in 100% of 4 096 reference points. Noise uses only correctly rounded operations and `noise3` (model-terrain-biome §1.1), so the contract's bit-exact rule applies (contracts §10).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [noise_fixture("TEST-ENV-012"), reference_points(4096)].
do := [evaluate_noise_at_each_reference_point].
expect := [bits_equal(evaluated_values, fixture_values)].
```

#### AC-ENV-025.3 — Linear scale

- **Criterion:** For 100 000 random points and 1 000 random `ParamField::Linear` values with `ax`, `az` in `[-1, 1]` and `b` in `[0, 1]`, the output equals `clamp(b + ax · (x / 1000) + az · (z / 1000), 0, 1)` of model-terrain-biome §1.3, bit for bit, in 100% of cases; with `ax = 1`, `az = 0`, `b = 0` the output at `x = 1000 m` is `1.0`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.point_and_linear_field,
        holds(-1.0 =< ax(C) and ax(C) =< 1.0 and -1.0 =< az(C) and az(C) =< 1.0 and 0.0 =< b(C) and b(C) =< 1.0)
        => holds(bits_equal(env.param_field_value(field(C), x(C), z(C)),
                            math.clamp(b(C) + ax(C) * (x(C) / 1000.0) + az(C) * (z(C) / 1000.0), 0.0, 1.0))))
    & all(Z, f64,
        holds(env.param_field_value(Linear(1.0, 0.0, 0.0), 1000.0, Z) == 1.0)).
evidence := [sampled(gen.PointAndLinearField(1000), 100000), universal].
```

### REQ-ENV-026 — Biome lifecycle and reference rule

- **Statement:** A biome is created, updated and deleted by its commands. A biome named by a scatter rule cannot be deleted (`err:biome.in_use`).
- **Priority:** must

#### AC-ENV-026.1 — Reference refusal

- **Criterion:** Deleting a biome named by any scatter rule fails with `err:biome.in_use` and lists every referrer, in 100% of 1 000 generated scenes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_biome_named_by_rule,
        holds(cmd:biome.delete(C) == Err("biome.in_use")
              and env.same_set(env.listed_referrers(cmd:biome.delete(C)), scatter.referrers(scene(C), biome(C))))).
evidence := sampled(gen.SceneAndBiomeNamedByRule, 1000).
```

### REQ-ENV-027 — Biome validation

- **Statement:** Every `FieldRange` has finite `min <= max` inside its field's domain (elevation `[-4096, 4096]`, slope `[0, π/2]`, moisture and temperature `[0, 1]`). A biome name is unique in the scene, and there are at most 64 biomes.
- **Priority:** must

#### AC-ENV-027.1 — Range acceptance

- **Criterion:** Ranges outside their domain or with `min > max` are refused with `err:biome.invalid_range` in 100% of 10 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, biome_value,
        holds((\+ biome.ranges_ok(V))) => holds(env.biome_result(V) == Err("biome.invalid_range"))).
evidence := sampled(gen.BiomeValue, 10000).
```

### REQ-ENV-028 — Biome update classes

- **Statement:** A biome update recomputes the accepted sets of every rule with a non-empty biome list when its priority or a filter field changed (class G), because dominance depends on priority and on the whole biome table. A change of name alone recomputes nothing scatter-related.
- **Priority:** must

#### AC-ENV-028.1 — Class selection

- **Criterion:** For 500 generated biome updates on scenes whose rules name biome lists, the plan is class G exactly when `priority` or a filter field changed, and class E exactly when only the name changed, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(U, env.biome_update_on_scene_with_rule_biome_lists,
        holds(env.class_g_plan(U) == (env.priority_changed(U) or env.filter_field_changed(U)))
        & holds(env.class_e_plan(U) == (env.only_name_changed(U)))).
evidence := sampled(gen.BiomeUpdateOnSceneWithRuleBiomeLists, 500).
```

#### AC-ENV-028.2 — Priority swap equals full regeneration

- **Criterion:** For 500 generated scenes with two overlapping biomes named by a rule, swapping their priorities and then regenerating incrementally gives the same final sets as a full regeneration, byte for byte, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_two_overlapping_biomes,
        holds(env.incremental_after_priority_swap(S) == env.full_regeneration_after_swap(S))).
evidence := sampled(gen.SceneWithTwoOverlappingBiomes, 500).
```

### REQ-ENV-029 — Terrain sampling exactness

- **Statement:** `terrain_height`, `terrain_slope` and `terrain_layer` follow the exact rules of `model-terrain-biome.md` §2.1 and §2.2, and return `None` outside the footprint. No extrapolation.
- **Priority:** must

#### AC-ENV-029.1 — Bilinear reference

- **Criterion:** For 100 000 random points in 200 random grids, `terrain_height` equals an independent f64 implementation of the bilinear formula of §2.1, bit for bit, in 100% of points; points outside the footprint return `None` in 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.point_and_grid,
        (holds(is_some(terrain.height(grid(C), elevation(C), x(C), z(C))))
            => holds(bits_equal(option.value(terrain.height(grid(C), elevation(C), x(C), z(C))), env.independent_bilinear_f64(C))))
        & (holds((\+ is_some(terrain.height(grid(C), elevation(C), x(C), z(C)))))
            => holds(terrain.height(grid(C), elevation(C), x(C), z(C)) == None()))).
evidence := sampled(gen.PointAndGrid(200), 100000).
```

#### AC-ENV-029.2 — Slope bound

- **Criterion:** For grids of analytic planes with slope `s`, `terrain_slope` returns `s` within `1e-9` rad for interior points, in 100% of 1 000 generated planes.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(G, env.plane_grid,
        all(Pt, env.grid_point,
            holds(array.any(env.interior_points(G), Same(Pt)))
            => holds(f64.abs(option.value(terrain.slope(grid(G), elevation(G), x(Pt), z(Pt))) - plane_slope(G)) =< 1.0e-9))).
evidence := sampled(gen.PlaneGrid, 1000).
```

#### AC-ENV-029.3 — Layer selection

- **Criterion:** For a fixed fixture of 10 000 (terrain, point) pairs over terrains with a cliff layer and overlapping layer ranges, `terrain_layer` equals the reference of model-terrain-biome §2.2 (the cliff test of step 1, then the largest index `i >= 1` with `min_m <= h < max_m` and `s <= max_slope_rad`, else `0`) in 100% of pairs; a point with `s >= slope_threshold_rad` gets the cliff layer, and a point outside the footprint gets `None`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.terrain_point_pair_fixture,
        (holds(is_some(terrain.height(grid(P), elevation(P), x(P), z(P))))
            => holds(env.terrain_layer(P) == Some(terrain.layer_index(cliffs(P), layers(P),
                        option.value(terrain.height(grid(P), elevation(P), x(P), z(P))),
                        option.value(terrain.slope(grid(P), elevation(P), x(P), z(P)))))))
        & (holds(is_some(terrain.height(grid(P), elevation(P), x(P), z(P)))
                 and option.value(terrain.slope(grid(P), elevation(P), x(P), z(P))) >= slope_threshold_rad(cliffs(P)))
            => holds(env.terrain_layer(P) == Some(option.value(cliff_layer(cliffs(P))))))
        & (holds((\+ is_some(terrain.height(grid(P), elevation(P), x(P), z(P)))))
            => holds(env.terrain_layer(P) == None()))).
evidence := exhaustive.
```

### REQ-ENV-030 — Biome dominance and access to a generated grid

- **Statement:** `biome_at` returns the kept biome of highest priority, ties to the lowest `Id`, under inclusive ranges, and `None` when none is kept, with the no-terrain rule of model-terrain-biome §3.1. A Generated terrain is evaluated only with its generator output grid; without that output the biome and terrain queries return the SYN error `err:generator.output_not_available`, and with the output but without its `TerrainBuild` result they return `Pending` (AC-ENV-030.2).
- **Priority:** must

#### AC-ENV-030.1 — Dominance reference

- **Criterion:** For 100 000 random points and 200 random biome sets of up to 64 biomes with random priorities (some equal) and inclusive ranges, `biome_at` equals the reference of model-terrain-biome §3.1 in 100% of points, including the scenes without terrain (elevation `0.0`, slope `0.0`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.point_and_biome_set,
        holds(env.biome_at(C) == env.dominance_reference(C))).
evidence := sampled(gen.PointAndBiomeSet(200), 100000).
```

#### AC-ENV-030.2 — Generated grid access

- **Criterion:** For 500 generated scenes with a Generated terrain, `qry:biome.evaluate` and `qry:terrain.sample` return `err:generator.output_not_available` while the generator output is not readable, and `Pending` with the `TerrainBuild` request while the output is readable and the `TerrainBuild` result is absent (empty derived store), in 100% of cases; with the `TerrainBuild` result present they return the same values as an Authored terrain holding the same grid, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_generated_terrain,
        (holds((\+ env.generator_output_readable(S))) => holds(env.query_result(S) == Err("generator.output_not_available")))
        & (holds(env.generator_output_readable(S) and (\+ env.terrain_build_result_present(S))) => holds(env.query_result(S) == Pending(env.terrain_build_request(S))))
        & (holds(env.terrain_build_result_present(S)) => holds(env.query_values(S) == env.authored_terrain_values(S)))).
evidence := sampled(gen.SceneWithGeneratedTerrain, 500).
```
