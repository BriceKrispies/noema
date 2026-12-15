# Requirements: spatial index, culling, LOD, instancing and large-scene performance

Owner: ENV. Model of `spatial-lod.md`, performance of `performance.md` (in this file's last section).

### REQ-ENV-070 — Exact cell queries

- **Statement:** `cells_overlapping` returns exactly the half-open cells whose rectangles intersect the query rectangle, in ascending `(iz, ix)` order.
- **Priority:** must

#### AC-ENV-070.1 — Exact cell set

- **Criterion:** For 10 000 random grids and rectangles, the returned set equals a brute-force intersection test over all cells, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.grid_and_rectangle,
        all(X, env.grid_cell,
            holds(array.any(env.cells_overlapping(grid(C), rectangle(C)), Same(X))
                  == (array.any(env.grid_cells(grid(C)), Same(X)) and env.cell_intersects_rectangle(X, rectangle(C)))))).
evidence := sampled(gen.GridAndRectangle, 10000).
```

#### AC-ENV-070.2 — Cells visited

- **Criterion:** For 10 000 random grids and rectangles, the number of cells visited by `cells_overlapping` equals the number returned, and each cell is visited once, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.grid_and_rectangle,
        holds(array.len(env.cell_visits(grid(C), rectangle(C))) == array.len(env.cells_overlapping(grid(C), rectangle(C)))
              and (\+ array.has_repeat(env.cell_visits(grid(C), rectangle(C)))))).
evidence := sampled(gen.GridAndRectangle, 10000).
```

### REQ-ENV-071 — Extent changes never move objects silently

- **Statement:** `scene.set_extent` is refused when an object's bounds, or a terrain footprint, would lie outside the new extent.
- **Priority:** must

#### AC-ENV-071.1 — Refusal lists keys

- **Criterion:** For 1 000 generated extent changes that strand an object, the command fails with `err:scene.outside_extent` listing every stranded key, and changes nothing, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, env.extent_change_stranding_object,
        holds(env.extent_set_result(E) == Err("scene.outside_extent")
              and env.same_set(env.listed_keys(env.extent_set_result(E)), env.stranded_keys(E))
              and content_hash(state_after(E)) == content_hash(state_before(E)))).
evidence := sampled(gen.ExtentChangeStrandingObject, 1000).
```

### REQ-ENV-072 — Conservative bounds

- **Statement:** Object and member bounds contain every point of their content under the placement transform. They may be larger, never smaller.
- **Priority:** must

#### AC-ENV-072.1 — Containment

- **Criterion:** For 10 000 random contents and transforms, every sampled surface point of the content, transformed, lies inside the computed bounds, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.content_and_transform,
        all(Pt, vec3,
            holds(array.any(env.sampled_surface_points(content(C)), Same(Pt)))
            => holds(env.point_in_bounds(env.transform_point(transform(C), Pt), env.object_bounds(C))))).
evidence := sampled(gen.ContentAndTransform, 10000).
```

### REQ-ENV-073 — Exact visibility culling

- **Statement:** The visible set of a view contains every object that is visible (`SceneObject::visible` and not `override.hidden`), lies in the band filter of the query, and whose bounds intersect the view slab; it contains no other object, and each object is emitted once. Objects whose bounds miss the slab, hidden objects and objects outside the band filter are never emitted.
- **Priority:** must

#### AC-ENV-073.1 — Set equality with brute force

- **Criterion:** For 1 000 random scenes, views and band filters (`All` and one band), the visible set equals the brute-force set of objects that are visible, not hidden, in the band filter and whose bounds intersect the slab, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_view_and_band_filter,
        all(O, env.scene_object,
            holds(array.any(env.visible_set(scene(C), view(C), band_filter(C)), Same(O))
                  == (array.any(env.scene_objects(scene(C)), Same(O)) and env.object_visible(O) and (\+ env.object_hidden(O))
                      and env.in_band_filter(O, band_filter(C)) and env.bounds_intersect_slab(O, view_slab(view(C))))))).
evidence := sampled(gen.SceneViewAndBandFilter, 1000).
```

#### AC-ENV-073.2 — Canonical output unchanged by culling

- **Criterion:** For 50 golden scenes, the canonical render with culling equals the render without culling, byte for byte, in 100% of scenes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [golden_scenes(50)].
golden := render_without_culling.
tolerance := exact.
expect := [render_with_culling == render_without_culling].
```

### REQ-ENV-074 — Instancing equivalence

- **Statement:** Drawing an instance set yields the same canonical output as drawing its members one by one in key order.
- **Priority:** must

#### AC-ENV-074.1 — Canonical equality

- **Criterion:** For the forest reference scene, canonical output with instance sets equals output with per-object draws, byte for byte, in 100% of 10 views.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [forest_reference_scene, views(10)].
golden := per_object_draws.
tolerance := exact.
expect := [canonical_output_with_instance_sets == per_object_draws_output].
```

### REQ-ENV-075 — Instance set limits

- **Statement:** An instance set holds at most `MAX_INSTANCES_PER_SET` instances, and sets of one content and band are split into runs in key order.
- **Priority:** must

#### AC-ENV-075.1 — Run splitting

- **Criterion:** For 500 generated groups of up to 200 000 instances, the runs have at most 65 536 members, concatenate to the group in key order, and cover every member once, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, env.group_of_instances,
        all(R, env.instance_run,
            holds(array.any(env.runs_of(G), Same(R))) => holds(array.len(members(R)) =< 65536))
        & holds(env.concat(env.runs_of(G)) == env.members_in_key_order(G))
        & all(M, env.instance,
            holds(array.any(members(G), Same(M))) => holds(env.occurrences(env.concat(env.runs_of(G)), M) == 1))).
evidence := sampled(gen.GroupOfInstances(200000), 500).
```

### REQ-ENV-076 — Incremental index equals full index

- **Statement:** After any edit, the spatial index equals the index built from scratch.
- **Priority:** must

#### AC-ENV-076.1 — Equality after edits

- **Criterion:** For 1 000 random edit sequences, the incrementally maintained index equals the rebuilt index in every cell and in `bounds`, in 100% of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.random_edit_sequence_index,
        holds(env.cell_contents(env.incremental_index(S)) == env.cell_contents(env.rebuilt_index(S))
              and bounds(env.incremental_index(S)) == bounds(env.rebuilt_index(S)))).
evidence := sampled(gen.RandomEditSequenceIndex, 1000).
```

### REQ-ENV-077 — LOD modes

- **Statement:** `LodMode::Exact` draws every visible object at `Full`. `LodMode::Approximate` is permitted only for viewport output; an export that requests it is refused with `err:scene.lod_invalid`.
- **Priority:** must

#### AC-ENV-077.1 — Export refusal

- **Criterion:** An export request with `Approximate` fails with `err:scene.lod_invalid` in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, env.export_request_approximate,
        holds(env.export_result(R) == Err("scene.lod_invalid"))).
evidence := universal.
```

#### AC-ENV-077.2 — Exact mode level

- **Criterion:** In `Exact` mode, every visible object has level `Full` in 100% of 10 000 generated views.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, env.generated_view_exact_mode,
        all(O, env.scene_object,
            holds(array.any(env.visible_objects(V), Same(O))) => holds(env.lod_level(V, O) == Full()))).
evidence := sampled(gen.GeneratedViewExactMode, 10000).
```

### REQ-ENV-078 — LOD thresholds

- **Statement:** LOD thresholds are finite, positive, ascending, and at most `MAX_LOD_THRESHOLD_PX`.
- **Priority:** must

#### AC-ENV-078.1 — Validation

- **Criterion:** Thresholds violating these rules fail with `err:scene.lod_invalid` in 100% of 10 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, lod_policy,
        holds((\+ env.lod_valid(P))) => holds(env.lod_result(P) == Err("scene.lod_invalid"))).
evidence := sampled(gen.LodPolicy, 10000).
```

### REQ-ENV-079 — Colliders in a region

- **Statement:** `colliders_in` returns every collider whose object bounds intersect the region (inclusive), in ascending key order, and no other.
- **Priority:** must

#### AC-ENV-079.1 — Equality with brute force

- **Criterion:** For 1 000 random scenes and regions, the result equals the brute-force set, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_region,
        all(O, env.scene_object,
            holds(array.any(env.colliders_in(scene(C), region(C)), Same(O))
                  == (array.any(env.colliders_of(scene(C)), Same(O)) and env.bounds_intersect_region_inclusive(O, region(C)))))).
evidence := sampled(gen.SceneAndRegion, 1000).
```

## Performance

The performance requirements of this area are measured against PERF's criteria, which own every budget value; `performance.md`
§3 names the PERF criterion of each quantity and §1 the PERF workloads. No measured value is stated in this specification.

### REQ-ENV-120 — Scatter tile latency

- **Statement:** Regenerating the scatter tiles of a rule edit and a cold scatter of the forest complete within the PERF criteria AC-PERF-018.3 and AC-PERF-018.4 (`performance.md` §3) on the reference hardware.
- **Priority:** should

#### AC-ENV-120.1 — Tile budget

- **Criterion:** The 95th percentile wall time of the cold scatter and of the rule-edit regeneration in `WL-FOR-M` is at most the bounds of AC-PERF-018.4 and AC-PERF-018.3 respectively, measured on `HW-A`, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := [bound(cold_scatter, "AC-PERF-018.4"), bound(rule_edit_regeneration, "AC-PERF-018.3")].
pass_share := 95.
```

### REQ-ENV-121 — One-object edit latency

- **Statement:** An edit of one authored object in the forest workload `WL-FOR-M` (`performance.md` §1) recomputes no tile and completes its command within the PERF criterion AC-PERF-022.1 (`performance.md` §3).
- **Priority:** must

#### AC-ENV-121.1 — No tile recomputation

- **Criterion:** For 500 generated edits of one authored object in `WL-FOR-M`, the recomputed tile count is zero in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, env.authored_edit_wl_for_m,
        holds(env.recomputed_tile_count(E) == 0)).
evidence := sampled(gen.AuthoredEditWlForM, 500).
```

#### AC-ENV-121.2 — Edit latency

- **Criterion:** The 95th percentile command time of those edits is at most the bound of AC-PERF-022.1 (5 ms on `HW-A`), in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(edit_latency, "AC-PERF-022.1").
pass_share := 95.
expect := [edits_of("AC-ENV-121.1"), measured == command_time].
```

### REQ-ENV-122 — Visible-set latency for a large forest

- **Statement:** The visible set of a view over the large forest `WL-FOR-L` completes within the PERF criterion AC-PERF-020.2 (`performance.md` §3).
- **Priority:** should

#### AC-ENV-122.1 — Visibility budget

- **Criterion:** The 95th percentile time of 200 visible-set queries over `WL-FOR-L` at the `WL-VIEW` camera is at most the bound of AC-PERF-020.2 (2 ms on `HW-A`), in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-L".
hardware := "HW-A".
percentile := 95.
threshold := bound(visibility_query, "AC-PERF-020.2").
pass_share := 95.
expect := [camera("WL-VIEW"), query_count == 200].
```

### REQ-ENV-123 — Interactive edit and query latency

- **Statement:** The interactive operations of the forest workload `WL-FOR-M` complete within the PERF criteria of `performance.md` §3 on the reference hardware, each measured by its own test.
- **Priority:** should

#### AC-ENV-123.1 — Object add

- **Criterion:** The 95th percentile command time of `scene.object_add` in `WL-FOR-M` is at most the bound of AC-PERF-022.2, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(object_add, "AC-PERF-022.2").
pass_share := 95.
expect := [command("scene.object_add"), measured == command_time].
```

#### AC-ENV-123.2 — Member override

- **Criterion:** The 95th percentile time of `scatter.override_set` of one member in `WL-FOR-M` is at most the bound of AC-PERF-053.1, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(member_override_set, "AC-PERF-053.1").
pass_share := 95.
expect := [command("scatter.override_set"), members_overridden == 1].
```

#### AC-ENV-123.3 — Tile bake

- **Criterion:** The 95th percentile time of `scatter.bake_tile` of the tile with the largest accepted member count in `WL-FOR-M` is at most the bound of AC-PERF-053.1, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(tile_bake, "AC-PERF-053.1").
pass_share := 95.
expect := [command("scatter.bake_tile"), tile == tile_with_largest_accepted_member_count].
```

#### AC-ENV-123.4 — Terrain sculpt

- **Criterion:** The 95th percentile time of `terrain.set_heights` of a 64 × 64 rectangle, including the touched scatter tiles, in `WL-FOR-M` is at most the bound of AC-PERF-053.2, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(terrain_sculpt_64x64, "AC-PERF-053.2").
pass_share := 95.
expect := [command("terrain.set_heights"), rectangle == (64, 64), includes(touched_scatter_tiles)].
```

#### AC-ENV-123.5 — Layer plan

- **Criterion:** The 95th percentile time of `qry:scene.layer_plan` for `WL-VIEW` with every needed tile ready in `WL-FOR-M` is at most the bound of AC-PERF-053.3, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(layer_plan, "AC-PERF-053.3").
pass_share := 95.
expect := [query("scene.layer_plan"), camera("WL-VIEW"), ready(every_needed_tile)].
```

#### AC-ENV-123.6 — Terrain and biome queries

- **Criterion:** The 95th percentile time of `qry:terrain.sample` and of `qry:biome.evaluate`, per call, in `WL-FOR-M` is at most the bound of AC-PERF-053.4, in 95% of runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := bound(terrain_and_biome_queries, "AC-PERF-053.4").
pass_share := 95.
expect := [queries(["terrain.sample", "biome.evaluate"]), measured == time_per_call].
```
