# Requirements: depth bands, parallax, lighting, atmosphere, composition, interaction and surfaces

Owner: ENV. Model of `depth-render.md`, `interaction-physics.md`, commands and queries of `commands-*.md` and `queries.md`.

### REQ-ENV-085 — Partition validity

- **Statement:** A layer partition has 1 to `MAX_DEPTH_BANDS` bands with unique valid names; the first band is unbounded below, the last unbounded above, and adjacent bounds are equal.
- **Priority:** must

#### AC-ENV-085.1 — Partition rules

- **Criterion:** For 10 000 generated partitions, the validator accepts exactly the partitions satisfying §1.2 of `depth-render.md`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, layer_partition,
        holds((env.partition_result(P) == Ok()) == env.layers_valid(P))).
evidence := sampled(gen.Partition, 10000).
```

### REQ-ENV-086 — Arbitrary partitions

- **Statement:** The number of depth bands is data. Any partition in the allowed range is valid; no code path assumes three or any other fixed count.
- **Priority:** must

#### AC-ENV-086.1 — Variable counts

- **Criterion:** For every band count from 1 to 256, scene creation, assignment, export planning and layer planning succeed on a generated scene in 100% of counts.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, env.band_count,
        holds(env.scene_create_result(N) == Ok() and env.assignment_result(N) == Ok()
              and env.export_plan_result(N) == Ok() and env.layer_plan_result(N) == Ok())).
evidence := exhaustive.
```

### REQ-ENV-087 — Parallax offsets are whole pixels

- **Statement:** A band's parallax offset is `round_half_even((1 − p) · cam)` for each axis, a pure function of the factor and the camera delta, and is an integer pair.
- **Priority:** must

#### AC-ENV-087.1 — Offset formula

- **Criterion:** For all factors `p` in steps of 1/64 over `[0, 2]` and all camera deltas in `[-20, 20]²`, the offset equals the formula computed in exact rational arithmetic, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, env.parallax_factor_step, all(D, env.camera_delta_pair,
        holds(env.parallax_axis(f64.of_int(K) / 64.0, pair.first(D)) == env.round_half_even_ratio((64 - K) * pair.first(D), 64)
              and env.parallax_axis(f64.of_int(K) / 64.0, pair.second(D)) == env.round_half_even_ratio((64 - K) * pair.second(D), 64)))).
evidence := exhaustive.
```

### REQ-ENV-088 — Atmosphere per band

- **Statement:** Haze is selected per band from `SceneAtmosphere`; the ramp shift is ART's rule. ENV defines no haze formula.
- **Priority:** must

#### AC-ENV-088.1 — Selection

- **Criterion:** For 500 generated scenes, the haze used by each band's export equals the band's entry, or the default, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_bands,
        all(B, env.depth_band_id,
            holds(array.any(env.band_ids(S), Same(B)))
            => holds(env.haze_used_by_export(S, B)
                     == (is_some(env.band_haze_entry(S, B)) -> option.value(env.band_haze_entry(S, B)) ; env.default_haze(S))))).
evidence := sampled(gen.SceneWithBands, 500).
```

#### AC-ENV-088.2 — Haze keys name bands after any partition change

- **Criterion:** For 1 000 generated sequences of `scene.set_layers` and `scene.set_atmosphere`, after every accepted command every key of `band_haze` names a band of `Scene::layers` (INV-ENV-006), and every command that would leave a key naming no band is refused with `err:scene.atmosphere_invalid` or `err:scene.band_not_found` and changes nothing, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, env.set_layers_or_atmosphere_sequence,
        all(I, u64,
            holds(I < array.len(env.accepted_states(Q)))
            => all(K, str,
                holds(array.any(env.band_haze_keys(array.at(env.accepted_states(Q), I)), Same(K)))
                => holds(array.any(env.band_names(layers(array.at(env.accepted_states(Q), I))), Same(K)))))
        & all(J, u64,
            holds(J < array.len(commands(Q)) and env.command_leaves_key_naming_no_band(Q, J))
            => holds((env.command_result(Q, J) == Err("scene.atmosphere_invalid") or env.command_result(Q, J) == Err("scene.band_not_found"))
                     and content_hash(env.state_after_step(Q, J)) == content_hash(env.state_before_step(Q, J))))).
evidence := sampled(gen.SetLayersOrAtmosphereSequence, 1000).
```

### REQ-ENV-089 — Export composition order

- **Statement:** Exported bands are composited back to front in band index order using the Normal over operator on encoded values.
- **Priority:** must

#### AC-ENV-089.1 — Composition equals flattened render

- **Criterion:** For 20 golden scenes with `composition_flattened = true` (no parallax offset, no band haze, no straddling object), the composition of the exported band layers equals the flattened render, byte for byte, in 100% of scenes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [golden_scenes(20, composition_flattened(true), no_parallax_offset, no_band_haze, no_straddling_object)].
golden := flattened_render.
tolerance := exact.
expect := [bytes_equal(composite_back_to_front(exported_band_layers), flattened_render)].
```

#### AC-ENV-089.2 — Composition flag is the exact predicate

- **Criterion:** For 1000 generated scenes and camera deltas, `ExportPlan::composition_flattened` equals the conjunction of `composition_exact` and "every selection has parallax offset `(0, 0)` and `haze == None`", and `composition_exact` equals "`straddling` is empty", in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_and_camera_delta,
        holds(env.composition_flattened(env.export_plan(scene(S), camera_delta(S)))
              == (env.composition_exact(env.export_plan(scene(S), camera_delta(S)))
                  and array.all(env.selections(env.export_plan(scene(S), camera_delta(S))), env.selection_offset_zero_and_haze_none)))
        & holds(env.composition_exact(env.export_plan(scene(S), camera_delta(S)))
                == (array.len(env.straddling(env.export_plan(scene(S), camera_delta(S)))) == 0))).
evidence := sampled(gen.SceneAndCameraDelta, 1000).
```

### REQ-ENV-090 — Scene lights

- **Statement:** Additional lights are scene objects of kind `SceneObjectKind::Light` (ADR-0717, rulings-r1 R9.1). A scene holds at most `MAX_SCENE_LIGHTS` = 16 light objects. The key light is `ArtDirection.light` and is not a scene object. A light object has no bounds, no band and no render output.
- **Priority:** must

#### AC-ENV-090.1 — Light object limit and validity

- **Criterion:** `scene.object_add` or `scene.object_update` that would make a 17th light object fails with `err:scene.limit_exceeded` (`details.field = "lights"`), and a `LightSpec` with a non-finite field, an `intensity` outside `[0, 100]`, a `range_m` outside `(0, 1000]`, or a spot `half_angle_rad` outside `(0, π/2]` fails with `err:scene.light_invalid`, in 100% of generated cases. A light object never appears in `qry:scene.visible`, in any `RenderSource::Scene` gather or in an instance set, in 100% of generated scenes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.object_write_making_17th_light,
        holds(env.object_write_result(C) == Err("scene.limit_exceeded") and details_field(env.object_write_result(C)) == "lights"))
    & all(L, light_spec,
        holds((\+ env.all_fields_finite(L)) or intensity(L) < 0.0 or intensity(L) > 100.0
              or range_m(L) =< 0.0 or range_m(L) > 1000.0
              or (is_spot(L) and (half_angle_rad(L) =< 0.0 or half_angle_rad(L) > math.pi / 2.0)))
        => holds(env.light_write_result(L) == Err("scene.light_invalid")))
    & all(S, env.scene_with_light_objects,
        holds((\+ env.contains_light(qry:scene.visible(S))) and (\+ env.contains_light(env.render_source_scene_gather(S)))
              and (\+ env.contains_light(env.instance_sets_of(S))))).
evidence := [universal, universal, universal].
```

### REQ-ENV-091 — Depth inspection

- **Statement:** `qry:scene.layer_plan` and `qry:scene.inspect_object` report each band's range, role, parallax, haze and object counts, and the band of each object.
- **Priority:** must

#### AC-ENV-091.1 — Counts agree with assignment

- **Criterion:** For 500 generated scenes, the per-band counts of `qry:scene.layer_plan` sum to the number of authored objects, and each object's reported band equals `assign_band`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_authored_objects,
        holds(array.sum(env.per_band_counts(qry:scene.layer_plan(S))) == env.authored_object_count(S))
        & all(O, env.authored_object,
            holds(array.any(env.authored_objects(S), Same(O)))
            => holds(env.reported_band(qry:scene.layer_plan(S), O) == env.assign_band(S, O)))).
evidence := sampled(gen.SceneWithAuthoredObjects, 500).
```

### REQ-ENV-092 — Export plan

- **Statement:** `export_plan` yields one selection per exported band, in band index order, and no selection for a band not marked exported.
- **Priority:** must

#### AC-ENV-092.1 — Plan shape

- **Criterion:** For 1 000 generated partitions, the plan has one entry per exported band in order, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, layer_partition,
        holds(array.len(env.plan_entries(P)) == array.len(env.exported_bands(P)))
        & all(I, u64,
            holds(I < array.len(env.exported_bands(P)))
            => holds(env.entry_band(array.at(env.plan_entries(P), I)) == array.at(env.exported_bands(P), I)))).
evidence := sampled(gen.Partition, 1000).
```

### REQ-ENV-093 — Fog, particles, water and formations are placed objects

- **Statement:** Fog volumes, particle emitters, water bodies and geological formations are `SceneObject` values with generated content. ENV defines no separate kind for them.
- **Priority:** must

#### AC-ENV-093.1 — Kind check

- **Criterion:** An object of a fog, particle, water or formation kind is accepted only with `ObjectContent::Generated` and an instance of the matching GRM plan kind, in 100% of 500 generated cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, env.placed_kind_case,
        holds(is_ok(cmd:scene.object_add(project(C), document(C), scene(C), object(C), 1, state(C))))
        => holds(env.content_is_generated(object(C)) and (\+ env.kind_mismatch(state(C), document(C), object(C))))).
evidence := sampled(gen.PlacedKindCase, 500).
```

### REQ-ENV-094 — Geological formations on terrain

- **Statement:** A geological formation is a generated `SceneObject` (REQ-ENV-093) placed inside the scene extent by its declared footprint, culled and banded by its bounds, and it never changes the scene terrain, the heights used by scatter, or any accepted set (depth-render §5.2, ADR-0712).
- **Priority:** must

#### AC-ENV-094.1 — Footprint inside the extent

- **Criterion:** For 500 generated formations, a placement whose declared footprint is not inside the scene extent is refused with `err:scene.outside_extent`, and a placement inside is accepted, in 100% of cases; the footprint is read from the plan's declared value, not from its output.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, env.generated_formation,
        (holds((\+ env.footprint_inside_extent(env.declared_footprint(F), extent(F))))
            => holds(env.placement_result(F) == Err("scene.outside_extent")))
        & (holds(env.footprint_inside_extent(env.declared_footprint(F), extent(F)))
            => holds(env.placement_result(F) == Ok()))
        & holds(env.footprint_read_by_check(F) == env.declared_footprint(F))).
evidence := sampled(gen.GeneratedFormation, 500).
```

#### AC-ENV-094.2 — No effect on terrain or scatter

- **Criterion:** For 500 generated scenes with a formation placed on a terrain that has scatter rules, the terrain heights, the layer table and every accepted set and final set of every tile are equal with and without the formation, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_terrain_with_scatter_and_formation,
        holds(env.terrain_heights_with(S) == env.terrain_heights_without(S)
              and env.layer_table_with(S) == env.layer_table_without(S))
        & all(T, env.rule_tile,
            holds(array.any(env.rule_tiles(S), Same(T)))
            => holds(env.accepted_set_with(S, T) == env.accepted_set_without(S, T)
                     and env.final_set_with(S, T) == env.final_set_without(S, T)))).
evidence := sampled(gen.SceneTerrainWithScatterAndFormation, 500).
```

### REQ-ENV-100 — Interactive spec validity

- **Statement:** An `InteractiveSpec` is valid when a dynamic start has a body, wind responses have finite non-negative drag, and trigger events match the grammar. The object-count limit is enforced by the commands (`err:scene.limit_exceeded`, limits.md §1), not by this validation.
- **Priority:** must

#### AC-ENV-100.1 — Validation

- **Criterion:** For 10 000 generated specs, the validator refuses exactly the invalid ones with `err:scene.interactive_invalid`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.interactive_spec,
        holds((env.validator_result(S) == Err("scene.interactive_invalid")) == env.interactive_invalid(S))).
evidence := sampled(gen.InteractiveSpec, 10000).
```

### REQ-ENV-101 — Trigger events

- **Statement:** A trigger emits one `evt:scene.trigger_entered` event, carrying its `TriggerSpec::event` name in the `event` field, for each entry of a collider into its volume (interaction-physics §1.1), and never issues a command. An entry is an edge of the sampled collider position: the position is outside the volume at one simulation step and inside it at the next step.
- **Priority:** should

#### AC-ENV-101.1 — One event per entry

- **Criterion:** In 500 generated simulations with a crossing collider, each volume entry produces exactly one `evt:scene.trigger_entered` event whose `event` field equals the trigger's name and whose `object` field is the trigger object, in 100% of entries; a name outside `[a-z][a-z0-9_.]*` is refused at validation with `err:scene.interactive_invalid`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated_simulations(500, crossing_collider), trigger_name_pattern("[a-z][a-z0-9_.]*")].
do := [simulate_volume_entries, validate_trigger_names].
expect := [events_per_volume_entry == 1, event_field(trigger_entered) == trigger_name, object_field(trigger_entered) == trigger_object, validation_result(name_outside_pattern) == Err("scene.interactive_invalid")].
```

### REQ-ENV-102 — Terrain collider exactness

- **Statement:** The terrain heightfield collider uses the final heights (after `ElevationSpec`) of the grid, sample for sample.
- **Priority:** must

#### AC-ENV-102.1 — Sample equality

- **Criterion:** For 200 generated terrains, the collider height at every grid sample position equals the sampled height with the elevation applied, bit for bit, in 100% of samples (sample positions only, no interpolated positions).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.generated_terrain,
        all(G, env.grid_sample_position,
            holds(array.any(env.grid_sample_positions(T), Same(G)))
            => holds(bits_equal(env.collider_height(T, G), option.value(terrain.height(grid(T), elevation(T), x(G), z(G))))))).
evidence := sampled(gen.GeneratedTerrain, 200).
```

### REQ-ENV-103 — Water level consistency

- **Statement:** A water body on a terrain with a water level has its declared `level_m` (GRM `WaterBodyPlan`) within `1e-9` m of `Terrain::water_level_m`, compared without evaluating the generator (interaction-physics §5).
- **Priority:** must

#### AC-ENV-103.1 — Level check

- **Criterion:** A water body with a surface off the level by more than `1e-9` m is refused with `err:scene.water_level_mismatch` in 100% of generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, env.water_body,
        holds(f64.abs(env.surface_level_offset(W)) > 1.0e-9)
        => holds(env.water_result(W) == Err("scene.water_level_mismatch"))).
evidence := universal.
```

### REQ-ENV-104 — Wind zones

- **Statement:** Wind zones have finite bounds, a unit direction within `1e-12`, speed in `[0, 60]` m/s, gust amplitude in `[0, 1]`, gust period in `[0.1, 600]` s, and at most 16 zones. Each zone is converted to PHY's `WindField` by `wind_field` (`interaction-physics.md` §2.1); PHY evaluates the wind and the drag.
- **Priority:** must

#### AC-ENV-104.1 — Validation

- **Criterion:** For 10 000 generated zones, the validator refuses exactly the invalid ones with `err:scene.wind_invalid`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Z, wind_zone,
        holds((env.validator_result(Z) == Err("scene.wind_invalid")) == (\+ env.wind_zone_ok(Z)))).
evidence := sampled(gen.WindZone, 10000).
```

#### AC-ENV-104.2 — Conversion

- **Criterion:** For 1 000 generated valid zones, `wind_field` returns a `WindField` whose `base_velocity` equals `speed_mps · direction` component by component, whose `gust.amplitude` equals `speed_mps · gust_amplitude`, whose `gust.frequency` equals `1 / gust_period_s`, whose `gust.spatial_scale` and `gust.octaves` equal the constants of `limits.md` §1, whose `seed` equals the zone seed and whose `bounds` equals the zone bounds, all bit for bit, in 100% of cases. No value of the field is produced by a second gust model.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Z, env.valid_wind_zone,
        holds(bits_equal(base_velocity(env.wind_field(Z)), vec3.scale(direction(Z), speed_mps(Z)))
              and bits_equal(gust_amplitude(env.wind_field(Z)), speed_mps(Z) * gust_amplitude(Z))
              and bits_equal(gust_frequency(env.wind_field(Z)), 1.0 / gust_period_s(Z))
              and gust_spatial_scale(env.wind_field(Z)) == limit.env_wind_gust_spatial_scale_m
              and gust_octaves(env.wind_field(Z)) == limit.env_wind_gust_octaves
              and seed(env.wind_field(Z)) == seed(Z) and bounds(env.wind_field(Z)) == bounds(Z)
              and (\+ env.value_from_second_gust_model(Z)))).
evidence := sampled(gen.ValidWindZone, 1000).
```

### REQ-ENV-105 — Simulation records the scene hash

- **Statement:** A simulation run records the content hash of the scene inputs it used; a later scene change re-records only runs whose recorded hash includes the changed value.
- **Priority:** must

#### AC-ENV-105.1 — Hash scope

- **Criterion:** For 200 generated edits, the set of runs flagged as stale equals the set of runs whose recorded inputs include the edited value, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, env.authored_edit,
        all(R, env.recorded_run, holds(array.any(env.stale_runs(E), Same(R)) == array.any(env.runs_whose_inputs_include(E), Same(R))))).
evidence := sampled(gen.AuthoredEdit, 200).
```

### REQ-ENV-106 — Vine anchor resolution

- **Statement:** `resolve_anchor` returns the world position `target_transform.apply(attachment + offset)` of the named part's attachment point (model-scene §8), and `anchor_in_vine_space` gives the grammar's start point in the vine's object space. `AnchorNotFound` is returned when no part of that key and ordinal exists or the part has no attachment point.
- **Priority:** must

#### AC-ENV-106.1 — Resolution

- **Criterion:** For 10 000 generated anchors and targets, the world result equals the affine formula evaluated in `f64`, `anchor_in_vine_space` returns the inverse vine transform applied to it, and `AnchorNotFound` is returned exactly when the key and ordinal are absent or the part is not a `Polyline` or `Point`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, env.anchor_and_target,
        holds(bits_equal(env.world_result(A), env.affine_formula_f64(A))
              and env.anchor_in_vine_space(A) == env.inverse_vine_transform(env.world_result(A))
              and ((env.anchor_absent(A) or (\+ env.part_is_polyline_or_point(A))) == (env.resolve_anchor(A) == Err(AnchorNotFound()))))).
evidence := sampled(gen.AnchorAndTarget, 10000).
```

### REQ-ENV-110 — Command surfaces

- **Statement:** Every ENV command and query is exposed through MCP (generated tool), the CLI (generated subcommand), and the UI elements named in its `Surfaces` field (ADR-0010).
- **Priority:** must

#### AC-ENV-110.1 — Complete surface table

- **Criterion:** The generated tool and CLI lists contain exactly the names of the `cmd:` and `qry:` identifiers of this area, in 100% of registry checks.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated_tool_list, generated_cli_list, identifiers_of_area(cmd_and_qry)].
do := [list_generated_tool_names, list_generated_cli_names].
expect := [generated_tool_names == identifiers_of_area(cmd_and_qry), generated_cli_names == identifiers_of_area(cmd_and_qry)].
```

### REQ-ENV-111 — Errors map one to one

- **Statement:** Every error of `errors.md` is a `CommandError` or `QueryError` code with the details fields named in its table.
- **Priority:** must

#### AC-ENV-111.1 — Details match

- **Criterion:** For each code of `errors.md` that is not marked defensive, a generated failing input yields the code and the details fields listed, in 100% of codes. Defensive codes (`err:scatter.candidate_budget_exceeded`) are checked by AC-ENV-052.3.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, env.error_code_not_defensive,
        holds(env.error_of(env.generated_failing_input(C)) == Err(code(C))
              and env.details_fields(env.generated_failing_input(C)) == env.listed_details_fields(C))).
evidence := exhaustive.
```

### REQ-ENV-112 — Queries have no effects

- **Statement:** A query changes no state, emits no effect and allocates no id; a query needing a tile result returns `Pending` with the job request.
- **Priority:** must

#### AC-ENV-112.1 — Hash unchanged

- **Criterion:** For 10 000 random queries, the document `ContentHash` and the revision count are unchanged after each query, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, env.random_query,
        holds(env.document_content_hash_after(Q) == env.document_content_hash_before(Q) and env.revision_count_after(Q) == env.revision_count_before(Q))).
evidence := sampled(gen.RandomQuery, 10000).
```
