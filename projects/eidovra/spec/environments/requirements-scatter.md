# Requirements: scatter rules, Poisson-disk generation and neighbourhood rules

Owner: ENV. Model of `scatter.md`, commands of `commands-scatter.md`.

### REQ-ENV-040 — Scatter rule lifecycle

- **Statement:** Scatter rules are created, updated and deleted by their commands. A rule's stream key is unique in the scene. Deleting a rule removes its overrides in the same undo step.
- **Priority:** must

#### AC-ENV-040.1 — Stream key uniqueness

- **Criterion:** Creating a rule whose explicit stream key equals an existing rule's fails with `err:scatter.stream_key_taken` in 100% of 1 000 generated cases; a `Default` key resolves to the lowercase id text in 100% of 1 000 generated creations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, env.rule_create_with_explicit_key,
        holds(env.existing_rule_has_same_key(R))
        => holds(env.rule_create_result(R) == Err("scatter.stream_key_taken")))
    & all(R, env.rule_create_with_default_key,
        holds(env.resolved_stream_key(R) == str.lower_ascii(id_text(R)))).
evidence := [sampled(gen.RuleCreateWithExplicitKey, 1000), sampled(gen.RuleCreateWithDefaultKey, 1000)].
```

#### AC-ENV-040.2 — Override cascade on delete

- **Criterion:** After `scatter.rule_delete`, no override key with that rule remains, and undo restores them; checked on 500 generated scenes, in 100% of cases. A `scatter.rule_delete` whose `confirm_lose` differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_scenes(500, scatter_overrides)].
forward := [scatter_rule_delete].
backward := [undo].
expect := [array.len(override_keys_with_rule(scene_after_delete, deleted_rule)) == 0, override_keys(scene_after_undo) == override_keys(scene_before_delete)].
```

### REQ-ENV-041 — Rule validation and density feasibility

- **Statement:** A rule is valid when its members, ranges, spacing, cluster, exclusions and biomes satisfy `scatter.md` §5, `density_per_m2 · π · min_distance_m² <= 1`, and the spacing and exclusion radii are at most the tile side (ADR-0709).
- **Priority:** must

#### AC-ENV-041.1 — Density bound

- **Criterion:** For 10 000 generated (density, spacing) pairs, the rule is refused with `err:scatter.density_exceeds_spacing` exactly when `density · π · r² > 1`, in 100% of pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.density_spacing_pair,
        holds((env.rule_result(P) == Err("scatter.density_exceeds_spacing"))
              == (density_per_m2(P) * math.pi * min_distance_m(P) * min_distance_m(P) > 1.0))).
evidence := sampled(gen.DensitySpacingPair, 10000).
```

#### AC-ENV-041.2 — Tile-side bound

- **Criterion:** For 10 000 generated (tile size, spacing, exclusion radius) triples with a spacing in `[0.05, 64]` that satisfies the candidate bound of scatter.md §5, a rule is refused with `err:scatter.invalid_range` (`details.field = "min_distance_m"`, `details.max = min(64, T)`) exactly when `min_distance_m > min(64, T)`, and refused with `err:scatter.exclusion_invalid` (`details.field = "radius_m"`) exactly when an exclusion radius is not in `(0, min(64, T)]`, where `T` is the tile side (scatter.md §5, limits.md §4), in 100% of triples. At a 128 m tile a spacing of 100 m is refused with `max` = 64 (the absolute cap applies), and a spacing of 64 m is accepted; at an 8 m tile a spacing of 20 m is refused with `max` = 8.
- **Verification:** property
- **Class:** exact

```formal
statement := all(X, env.tile_spacing_exclusion_triple,
        holds(spacing(X) >= limit.env_spacing_min_m and spacing(X) =< limit.env_spacing_max_m and env.candidate_bound_satisfied(X))
        => ((holds((env.rule_result(X) == Err("scatter.invalid_range")) == (spacing(X) > math.min(64.0, tile_side(X)))))
            & (holds(spacing(X) > math.min(64.0, tile_side(X)))
                => holds(details_field(env.rule_result(X)) == "min_distance_m" and details_max(env.rule_result(X)) == math.min(64.0, tile_side(X))))
            & (holds((env.rule_result(X) == Err("scatter.exclusion_invalid"))
                     == (exclusion_radius(X) =< 0.0 or exclusion_radius(X) > math.min(64.0, tile_side(X)))))
            & (holds(exclusion_radius(X) =< 0.0 or exclusion_radius(X) > math.min(64.0, tile_side(X)))
                => holds(details_field(env.rule_result(X)) == "radius_m"))))
    & holds(env.rule_result_for(128.0, 100.0) == Err("scatter.invalid_range") and details_max(env.rule_result_for(128.0, 100.0)) == 64.0
            and env.rule_result_for(128.0, 64.0) == Ok()
            and env.rule_result_for(8.0, 20.0) == Err("scatter.invalid_range") and details_max(env.rule_result_for(8.0, 20.0)) == 8.0).
evidence := [sampled(gen.TileSpacingExclusionTriple, 10000), concrete].
```

### REQ-ENV-042 — Deterministic per-tile streams

- **Statement:** Each tile of each rule has its own stream derived from the scene seed and the key `"scatter/" + stream_key + "/" + ix + "/" + iz`. No value of one tile's stream depends on another tile's data.
- **Priority:** must

#### AC-ENV-042.1 — Stream independence

- **Criterion:** For 1 000 random scenes, changing the placement data of tile A leaves every candidate list of every other tile bit-equal, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_tile_change,
        all(K, env.rule_tile,
            holds(array.any(env.rule_tiles(scene_before(C)), Same(K)) and tile(K) \== changed_tile(C))
            => holds(bits_equal(env.candidate_list_after(C, K), env.candidate_list_before(C, K))))).
evidence := sampled(gen.SceneAndTileChange, 1000).
```

### REQ-ENV-043 — Rule update classes

- **Statement:** A rule update recomputes exactly the stages named by its changed fields (incremental §6). Changing `members` or `scale` recomputes only the Final stage.
- **Priority:** must

#### AC-ENV-043.1 — Final-only recomputation

- **Criterion:** For 500 generated rules, a change of `members` or `scale` alone yields a plan with empty `candidate_tiles` and `accepted_tiles`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.rule_with_member_or_scale_change,
        holds(array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0)).
evidence := sampled(gen.RuleWithMemberOrScaleChange, 500).
```

### REQ-ENV-044 — Invalidation radius

- **Statement:** A change to one tile's inputs invalidates that tile's accepted set and the final sets of its 3 × 3 neighbourhood, for every rule that reads the accepted set, and no other tile's stages.
- **Priority:** must

#### AC-ENV-044.1 — Neighbourhood bound

- **Criterion:** For 1 000 random single-tile changes, the set of recomputed final tiles of the changed rule is exactly the 3 × 3 neighbourhood of the changed tile (restricted to the grid), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.single_tile_change,
        all(T, env.tile_of_grid, holds(array.any(env.recomputed_final_tiles(C), Same(T)) == array.any(env.neighbourhood_3x3_restricted(C), Same(T))))).
evidence := sampled(gen.SingleTileChange, 1000).
```

### REQ-ENV-045 — Bridson candidate generation

- **Statement:** The candidate list of a tile is produced by the Bridson algorithm of `scatter.md` §4.2 with `k = 30`, radius `min_distance_m`, the annulus `[r, 2r)`, and the seeded active-point choice. Its output is fully determined by the stream.
- **Priority:** must

#### AC-ENV-045.1 — Minimum spacing

- **Criterion:** For 1 000 random tiles and radii, every pair of candidates of one tile (Bridson points and cluster children) is at squared distance at least `r²` (the squared test in `f64`, no tolerance), in 100% of tiles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.tile_and_radius,
        all(A, env.candidate_pair,
            holds(array.any(env.candidate_pairs(T), Same(A)))
            => holds(env.squared_distance_f64(first(A), second(A)) >= radius(T) * radius(T)))).
evidence := sampled(gen.TileAndRadius, 1000).
```

#### AC-ENV-045.2 — Reproducibility

- **Criterion:** Running the candidate generation twice on identical inputs returns identical candidate lists (same length, same bit patterns), on native and wasm32 builds, in 100% of 1 000 tiles.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [identical_inputs(1000, tiles), builds([native, wasm32])].
do := [run_candidate_generation(run_1), run_candidate_generation(run_2)].
expect := [array.len(candidates(run_1)) == array.len(candidates(run_2)), bits_equal(candidates(run_1), candidates(run_2))].
```

#### AC-ENV-045.3 — Rejection witness

- **Criterion:** For 500 random tiles, an instrumented run records every rejected attempt; each rejected attempt either lies outside the tile or has a point of the set at squared distance less than `r²`, in 100% of recorded attempts.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, env.instrumented_tile_run,
        all(A, env.rejected_attempt, holds(array.any(env.rejected_attempts(R), Same(A)))
            => holds(env.outside_tile(A) or env.min_squared_distance_to_set(A) < env.squared_radius(R)))).
evidence := sampled(gen.InstrumentedTileRun, 500).
```

### REQ-ENV-046 — Nominal density

- **Statement:** The expected realized rate of the thinned set before environmental filters is `κ · density_per_m2 · f`, with `κ <= 4 (1 + r/T)²` for every completed Bridson set (`scatter.md` §4.3, ADR-0714). `density_per_m2` is a nominal rate: no lower bound on the realized rate is claimed, because Bridson's maximality is not a covering of the tile.
- **Priority:** should

#### AC-ENV-046.1 — Realized density upper bound

- **Criterion:** For 200 generated rules with a constant field over 50 tiles each, the mean realized density over all tiles is at most `4 (1 + r/T)² · f · density_per_m2`, for `f = 1`, in 95 % of rules. The bound is the tolerance.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(R, env.constant_density_rule,
        holds(env.mean_realized_density(R) =< 4.0 * ((1.0 + radius(R) / tile_side(R)) * (1.0 + radius(R) / tile_side(R))) * 1.0 * density_per_m2(R))).
evidence := sampled_share(gen.ConstantDensityRule(50), 200, 95).
```

#### AC-ENV-046.3 — Packing bound of every completed set

- **Criterion:** For 10 000 completed Bridson sets of random tiles and radii, `N · π · r² / T² <= 4 (1 + r/T)²` in 100% of sets, evaluated in `f64`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.completed_bridson_set,
        holds(f64.of_int(array.len(points(S))) * math.pi * (radius(S) * radius(S)) / (tile_side(S) * tile_side(S))
              =< 4.0 * ((1.0 + radius(S) / tile_side(S)) * (1.0 + radius(S) / tile_side(S))))).
evidence := sampled(gen.CompletedBridsonSet, 10000).
```

#### AC-ENV-046.2 — Density field effect

- **Criterion:** Doubling a constant density field doubles the expected accepted count, with a relative tolerance of 10 % on 200 generated rules at 50 tiles each.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(R, env.constant_density_rule,
        holds(f64.abs(env.expected_accepted_count(env.with_doubled_density(R)) - 2.0 * env.expected_accepted_count(R))
              =< 0.1 * (2.0 * env.expected_accepted_count(R)))).
evidence := sampled(gen.ConstantDensityRule(50), 200).
```

### REQ-ENV-047 — Clusters

- **Statement:** With a cluster, every Bridson point spawns `floor(u · (2·mean_size − 1))` children inside its radius, dropping children outside the tile or closer than `r` to any Bridson point or earlier child of the candidate list. A parent is selected with probability `p_acc / mean_size` in the accepted stage. The candidate list does not depend on density (ADR-0710).
- **Priority:** must

#### AC-ENV-047.1 — Cluster mean

- **Criterion:** For 200 generated cluster rules with integer `mean_size`, the mean number of members per selected parent is within 10 % of `mean_size`, in 95 % of rules.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(R, env.cluster_rule,
        holds(f64.abs(env.mean_members_per_selected_parent(R) - f64.of_int(mean_size(R))) =< 0.1 * f64.of_int(mean_size(R)))).
evidence := sampled_share(gen.ClusterRule, 200, 95).
```

#### AC-ENV-047.2 — Children bounds

- **Criterion:** For 10 000 generated children, each lies inside its tile and within `radius_m` of its parent, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.cluster_child,
        holds(scatter.in_tile(position(C), tile_origin_x(C), tile_origin_z(C), tile_side(C))
              and vec2.dist(position(C), parent_position(C)) =< radius_m(C))).
evidence := sampled(gen.ClusterChild, 10000).
```

#### AC-ENV-047.3 — Density independence of candidates

- **Criterion:** For 500 generated cluster rules, changing `density_per_m2` or `density_field` leaves the candidate list of every tile bit-equal, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.cluster_rule_density_change,
        all(K, env.rule_tile,
            holds(array.any(env.rule_tiles(scene_before(C)), Same(K)))
            => holds(bits_equal(env.candidate_list_after(C, K), env.candidate_list_before(C, K))))).
evidence := sampled(gen.ClusterRuleDensityChange, 500).
```

### REQ-ENV-048 — Environmental filters

- **Statement:** A candidate enters the accepted set only if its terrain height, slope, moisture, temperature and biome satisfy the rule's ranges and biome list, and, unless `allow_submerged` is set, it is not below the terrain water level, exactly as in `scatter.md` §4.5.
- **Priority:** must

#### AC-ENV-048.1 — Filter exactness

- **Criterion:** For 100 000 random candidates and rules, acceptance equals the conjunction of the tests of §4.5, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.candidate_and_rule,
        holds(env.accepted(C)
              == (env.inside_extent(C) and env.terrain_height_and_slope_defined(C)
                  and scatter.not_submerged(env.water_level(C), allow_submerged(rule(C)), env.height_or_zero(C))
                  and scatter.passes_filters(rule(C), env.height_or_zero(C), env.slope_or_zero(C), env.moisture(C), env.temperature(C))
                  and env.biome_admits(C)))).
evidence := sampled(gen.CandidateAndRule, 100000).
```

#### AC-ENV-048.2 — Submerged candidates

- **Criterion:** For 500 generated scenes with a water level and rules with `allow_submerged = false`, no accepted candidate has terrain height below the water level, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_water_and_no_submerged_rule,
        all(C, env.accepted_candidate, holds(array.any(env.accepted_candidates(S), Same(C))) => holds(env.terrain_height(C) >= env.water_level(S)))).
evidence := sampled(gen.SceneWithWaterAndNoSubmergedRule, 500).
```

### REQ-ENV-049 — Neighbourhood rule is order independent

- **Statement:** The final set of a tile is a function of the accepted sets of its neighbourhood only; the order in which tiles are computed does not change any final set.
- **Priority:** must

#### AC-ENV-049.1 — Order independence

- **Criterion:** For 1 000 random scenes, computing final sets in 100 random tile orders gives identical results in 100% of runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_tile_orders,
        all(I, u64,
            holds(I < array.len(tile_orders(C)))
            => holds(env.final_sets_in_order(C, array.at(tile_orders(C), I)) == env.final_sets_in_order(C, array.at(tile_orders(C), 0))))).
evidence := sampled(gen.SceneAndTileOrders(100), 1000).
```

#### AC-ENV-049.2 — No conflict survives

- **Criterion:** For 1 000 random scenes, no two final placements of one rule across tiles are closer than `min_distance_m`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.random_scene,
        all(A, env.final_placement_pair,
            holds(array.any(env.final_placement_pairs_of_rule(S), Same(A)))
            => holds(env.distance(A) >= env.min_distance_m(S, A)))).
evidence := sampled(gen.RandomScene, 1000).
```

#### AC-ENV-049.3 — Final set is a function of its key

- **Criterion:** For 1 000 random tile neighbourhoods, the final set `F_r(T)` rebuilt from the stored `AcceptedPoint` results of `T` and its eight neighbours (keys and positions) equals the set computed from the same key inputs alone, in 100% of cases, with no other input read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, env.tile_neighbourhood,
        holds(env.final_set_from_stored_results(N) == env.final_set_from_key_inputs(N))
        & holds(array.len(env.non_key_inputs_read(N)) == 0)).
evidence := sampled(gen.TileNeighbourhood, 1000).
```

### REQ-ENV-050 — Exclusions

- **Statement:** A candidate is removed when an accepted point of an exclusion target lies strictly closer than the exclusion radius, checked over the 3 × 3 neighbourhood. A rule may not exclude itself.
- **Priority:** must

#### AC-ENV-050.1 — Exclusion exactness

- **Criterion:** For 100 000 random pairs of points and radii, the exclusion test is strict (equal distance does not exclude), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.point_pair_and_radii,
        holds(env.excludes(P) == (env.distance(P) < radius(P)))).
evidence := sampled(gen.PointPairAndRadii, 100000).
```

#### AC-ENV-050.2 — Self exclusion refused

- **Criterion:** An exclusion whose target is the rule itself fails with `err:scatter.exclusion_self` in 100% of cases, for both `rule_create` and `rule_update`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, env.rule_with_self_exclusion,
        holds(cmd:scatter.rule_create(R) == Err("scatter.exclusion_self") and cmd:scatter.rule_update(R) == Err("scatter.exclusion_self"))).
evidence := universal.
```

### REQ-ENV-051 — Member selection and placement

- **Statement:** Each final placement takes its member by cumulative weight, its yaw from the yaw stream, its scale from the scale stream, its height from the terrain, and its instance seed from the instance stream, all indexed by candidate index (`scatter.md` §4.7). A placement is emitted only when its member passes ART's feature admission at zoom 1 (ADR-0718).
- **Priority:** must

#### AC-ENV-051.1 — Weight frequencies

- **Criterion:** For a rule with weights `(1, 3)`, over 1 000 000 placements the member frequencies are within 0.2 % of `(0.25, 0.75)` absolute, in 100% of 20 generated seeds.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(S, seed,
        holds(f64.abs(env.member_frequency(S, [1, 3], 1000000, 0) - 0.25) =< 0.002 and f64.abs(env.member_frequency(S, [1, 3], 1000000, 1) - 0.75) =< 0.002)).
evidence := sampled(gen.Seed, 20).
```

#### AC-ENV-051.2 — Transforms are yaw-only

- **Criterion:** For 100 000 placements, each rotation component equals the yaw transform of the stored yaw within `1e-12`, in 100% of cases.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, env.scatter_placement,
        holds(env.max_component_diff(rotation(P), env.yaw_transform(stored_yaw(P))) =< 1.0e-12)).
evidence := sampled(gen.ScatterPlacement, 100000).
```

#### AC-ENV-051.4 — Feature admission of emitted placements

- **Criterion:** For 100 000 generated placements over random art directions, a placement is emitted if and only if `feature_admitted(member.footprint_m, art.pixels_per_metre, &art.detail)` holds, evaluated at zoom 1 with no zoom parameter, the accepted set `A_r(T)` and the neighbourhood-rule set `F_r(T)` are unchanged by the art direction, and the stored placements `P_r(T)` are exactly the admitted members of `F_r(T)`, in 100% of cases (scatter.md §3, §4.7, ADR-0718).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.placement_over_random_art_direction,
        holds(env.emitted(P) == env.feature_admitted(footprint_m(P), pixels_per_metre(art(P)), detail(art(P))))
        & holds(env.accepted_set(P, art(P)) == env.accepted_set(P, other_art(P))
                and env.neighbourhood_final_set(P, art(P)) == env.neighbourhood_final_set(P, other_art(P)))
        & holds(env.stored_placements(P) == env.admitted_members(env.neighbourhood_final_set(P, art(P)), art(P)))).
evidence := sampled(gen.PlacementOverRandomArtDirection, 100000).
```

#### AC-ENV-051.3 — Transforms are grounded

- **Criterion:** For 100 000 placements, `translation.y` is bit-equal to `terrain_height` at `(x, z)` (or to `0.0` without terrain), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.scatter_placement,
        holds(bits_equal(translation_y(P), (env.terrain_exists(P) -> option.value(terrain.height(grid(P), elevation(P), x(P), z(P))) ; 0.0)))).
evidence := sampled(gen.ScatterPlacement, 100000).
```

### REQ-ENV-052 — Budgets

- **Statement:** A validated rule never exceeds the candidate and attempt budgets of one tile. A tile job that nevertheless exceeds one returns `err:scatter.candidate_budget_exceeded` and no partial result.
- **Priority:** must

#### AC-ENV-052.1 — Validation bound

- **Criterion:** For 10 000 generated (tile size, spacing) pairs, validation refuses exactly the rules with `4 (T + r)² / (π r²) > MAX_CANDIDATES_PER_TILE`, in 100% of pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.tile_size_spacing_pair,
        holds(env.refused_on_candidate_bound(P)
              == (4.0 * ((tile_side(P) + radius(P)) * (tile_side(P) + radius(P))) / (math.pi * (radius(P) * radius(P))) > f64.of_int(limit.env_candidates_per_tile_max)))).
evidence := sampled(gen.TileSizeSpacingPair, 10000).
```

#### AC-ENV-052.3 — Defensive budget codes

- **Criterion:** For 100 rules that validation refuses on the candidate bound, passed directly to the tile stage without validation, the stage returns `err:scatter.candidate_budget_exceeded` and no partial result, in 100% of cases (scatter.md §4.2, errors.md §5).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, env.scatter_rule,
        holds(env.validation_refuses_candidate_bound(R))
        => holds(env.tile_stage_result(R) == Err("scatter.candidate_budget_exceeded") and array.len(env.tile_stage_partial_points(R)) == 0)).
evidence := sampled(gen.RuleRefusedOnCandidateBound, 100).
```

#### AC-ENV-052.2 — Accepted rules stay within the budget

- **Criterion:** For 200 tiles of rules accepted by validation, the candidate count is at most `MAX_CANDIDATES_PER_TILE` and the attempt count at most `MAX_TILE_ATTEMPTS`, in 100% of tiles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.tile_of_accepted_rules,
        holds(env.candidate_count(T) =< limit.env_candidates_per_tile_max and env.attempt_count(T) =< limit.env_tile_attempts_max)).
evidence := sampled(gen.TileOfAcceptedRules, 200).
```

## Invariants of scatter

#### INV-ENV-020 — Members are derived

- **Statement:** No scatter member is stored as a `SceneObject`. The only stored scatter data are rules, overrides and baked objects created by an explicit bake.
- **Verification:** unit

```formal
statement := all(M, env.scatter_member,
        holds((\+ env.stored_as_scene_object(M))))
    & all(D, env.stored_scatter_datum,
        holds(env.kind_of(D) == Rule() or env.kind_of(D) == Override() or env.is_baked_object_of_explicit_bake(D))).
evidence := [universal, universal].
```

#### INV-ENV-021 — Candidate indices are stable

- **Statement:** A candidate index depends only on the scene seed, the rule's resolved stream key, `min_distance_m`, the cluster parameters, the tile index, the tile size and the scene extent origin; it does not depend on densities, density fields, filters, terrain, climate, exclusions, biomes or neighbouring tiles.
- **Verification:** unit

```formal
statement := all(P, env.candidate_index_input_pair,
        holds(env.agree_on(first(P), second(P), ["scene_seed", "stream_key", "min_distance_m", "cluster_parameters", "tile_index", "tile_size", "extent_origin"]))
        => holds(env.candidate_index(first(P)) == env.candidate_index(second(P)))).
evidence := universal.
```
