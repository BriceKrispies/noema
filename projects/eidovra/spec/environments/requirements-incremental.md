# Requirements: incremental regeneration, locality and manual overrides

Owner: ENV. Model of `incremental.md`, `scatter.md` §6, commands `scene.set_seed`, `scene.set_chunking`,
`scatter.override_*`, `scatter.bake_tile`.

### REQ-ENV-060 — Local changes stay local

- **Statement:** An edit of one authored object recomputes no scatter value and no other object. A seed change recomputes every scatter candidate stage and no authored object.
- **Priority:** must

#### AC-ENV-060.1 — Authored edit is local

- **Criterion:** For 500 generated scenes with scatter rules, a transform change of one authored object yields a `RegenPlan` with empty tile lists and exactly one instance set, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_with_rules_and_object_transform_change,
        holds(array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(final_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(instance_sets(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 1)).
evidence := sampled(gen.SceneWithRulesAndObjectTransformChange, 500).
```

#### AC-ENV-060.2 — Seed change scope

- **Criterion:** For 200 generated scenes, `scene.set_seed` changes every candidate-stage tile key of every rule and leaves every authored object value equal, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_new_seed,
        all(K, env.rule_tile,
            holds(array.any(env.candidate_stage_rule_tiles(scene_before(C)), Same(K)))
            => holds(scatter.tile_key(scene_after(C), K) \== scatter.tile_key(scene_before(C), K)))
        & all(O, id(scene_object),
            holds(array.any(env.authored_object_ids(scene_before(C)), Same(O)))
            => holds(env.authored_object_value(scene_after(C), O) == env.authored_object_value(scene_before(C), O)))).
evidence := sampled(gen.SceneAndNewSeed, 200).
```

### REQ-ENV-061 — Tile size changes

- **Statement:** Changing the tile size recomputes every scatter stage of the scene and keeps every terrain build whose input is unchanged.
- **Priority:** must

#### AC-ENV-061.1 — Terrain builds kept

- **Criterion:** For 100 generated scenes, `scene.set_chunking` changes no `TerrainBuild` key, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_new_chunking,
        holds(env.terrain_build_keys(scene_after(C)) == env.terrain_build_keys(scene_before(C)))).
evidence := sampled(gen.SceneAndNewChunking, 100).
```

### REQ-ENV-062 — Override semantics

- **Statement:** An override is a record of optional fields; each `Some` field replaces the generated value and each `None` field keeps it. No other field is merged. A `hidden` override removes the member.
- **Priority:** must

#### AC-ENV-062.1 — Field replacement

- **Criterion:** For 10 000 random (placement, override) pairs, the effective placement has each overridden field equal to the override and each other field equal to the generated value, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.placement_and_override,
        all(F, env.placement_field,
            (holds(env.overridden_field(override(P), F))
                => holds(env.field_value(F, scatter.resolved_value(generated_placement(P), override(P))) == env.field_value(F, override(P))))
            & (holds((\+ env.overridden_field(override(P), F)))
                => holds(env.field_value(F, scatter.resolved_value(generated_placement(P), override(P))) == env.field_value(F, generated_placement(P)))))).
evidence := sampled(gen.PlacementAndOverride, 10000).
```

#### AC-ENV-062.2 — Clear restores generated values

- **Criterion:** After `scatter.override_clear`, the effective placement equals the generated placement bit for bit, in 100% of 10 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.placement_and_override,
        holds(bits_equal(scatter.resolved_value(generated_placement(P), env.override_after_clear(P)), generated_placement(P)))).
evidence := sampled(gen.PlacementAndOverride, 10000).
```

### REQ-ENV-063 — Overrides do not change neighbours

- **Statement:** Applying, changing or clearing an override changes no candidate, accepted or final set of any tile (class C).
- **Priority:** must

#### AC-ENV-063.1 — Class C only

- **Criterion:** For 1 000 random override edits, the `RegenPlan` lists only the instance set of the member, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_with_member_override_edit,
        holds(array.len(terrain_builds(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0 and array.len(final_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and instance_sets(regen_plan(old_scene(C), new_scene(C), change_set(C))) == [env.member_object_key(C)])).
evidence := sampled(gen.SceneWithMemberOverrideEdit, 1000).
```

### REQ-ENV-064 — Orphans and conflicts

- **Statement:** An override is an orphan when its key is absent from the regenerated final set or its fingerprint differs from the member's (scatter.md §6.2, ADR-0708). An orphan is kept, is not applied, and is reported as `Orphan`. Each orphan created by a command is reported in the command's `scene.changed` event so that EDIT can record a conflict. No override is deleted silently.
- **Priority:** must

#### AC-ENV-064.1 — No silent deletion

- **Criterion:** For 1 000 random rule edits that orphan at least one override, every orphan key remains in `Scene::overrides` and appears in the event, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_rule_edit_orphaning_override,
        all(K, derivation_key,
            holds(array.any(env.orphan_keys_of_edit(C), Same(K)))
            => holds(array.any(env.scene_override_keys(scene_after(C)), Same(K)) and array.any(env.orphan_event_keys(C), Same(K))))).
evidence := sampled(gen.SceneAndRuleEditOrphaningOverride, 1000).
```

#### AC-ENV-064.2 — Status query

- **Criterion:** `qry:scatter.override_status` reports `Orphan` for exactly the keys that are absent from the final sets or whose fingerprint differs, in 100% of 1 000 generated states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.scene_with_overrides,
        all(K, derivation_key,
            holds(array.any(env.scene_override_keys(S), Same(K)))
            => holds((qry:scatter.override_status(S, K) == Orphan())
                     == ((\+ env.in_final_sets(S, K)) or env.fingerprint_differs(S, K))))).
evidence := sampled(gen.SceneWithOverrides, 1000).
```

#### AC-ENV-064.3 — Seed, extent and stream key never reattach

- **Criterion:** For 1 000 generated scenes with overrides, after a seed change, an extent move or a stream key change, no override is applied to a member whose fingerprint differs from the override's, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_with_overrides_and_reattach_change,
        all(A, env.applied_override,
            holds(array.any(env.applied_overrides(scene_after(C)), Same(A)))
            => holds(env.member_fingerprint(A) == env.override_fingerprint(A)))).
evidence := sampled(gen.SceneWithOverridesAndReattachChange, 1000).
```

#### AC-ENV-064.4 — Fingerprint encoding

- **Criterion:** For 1 000 random placements, `MemberFingerprint` equals the first 16 bytes of `blake3::derive_key("eidovra.env.scatter.fingerprint.v1", M)`, where `M` is the 24-byte material of scatter §6.1 (little-endian bit patterns, `−0.0` taken as `+0.0`), in 100% of cases; and for the fixed inputs of TEST-ENV-119 it equals `<V-ENV-FINGERPRINT>` (rulings-r1 R13.1).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(1000, env.placement), fixed_inputs(x(1.5), z(-0.0), seed(0x0123456789ABCDEF)), test("TEST-ENV-119")].
reference := vector("V-ENV-FINGERPRINT").
expect := [member_fingerprint(P) == array.take(blake3.derive_key("eidovra.env.scatter.fingerprint.v1", env.fingerprint_material(P)), 16), array.len(env.fingerprint_material(P)) == 24, member_fingerprint_hex == vector("V-ENV-FINGERPRINT")].
```

### REQ-ENV-065 — Bake of one tile

- **Statement:** `scatter.bake_tile` writes one authored object per final member of the tile and hides each member key with an override, in one undo step. It refuses while an orphan override exists in the tile.
- **Priority:** must

#### AC-ENV-065.1 — No double display

- **Criterion:** After a bake, the effective member set of the tile is empty and the authored objects equal the former members (content, transform and seed), in 100% of 500 generated tiles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.tile_with_bake,
        holds(array.len(env.effective_members(tile_after(C))) == 0
              and env.member_object_fields(env.baked_objects(C)) == env.member_object_fields(former_members(C)))).
evidence := sampled(gen.TileWithBake, 500).
```

#### AC-ENV-065.2 — Orphan refusal

- **Criterion:** A bake of a tile holding an orphan override fails with `err:scatter.orphan_override` in 100% of cases and changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, env.bake_of_tile_with_orphan_override,
        holds(cmd:scatter.bake_tile(C) == Err("scatter.orphan_override")
              and content_hash(state_after(C)) == content_hash(state_before(C)))).
evidence := universal.
```

#### AC-ENV-065.3 — Bake writes only final keys, within the override limit

- **Criterion:** For 500 generated tiles, the entries a bake writes are exactly the keys of the placements `P_r(T)` (incremental §8), each set to `hidden` with its placement's fingerprint and with no other field, with no entry for a candidate outside them; a bake whose resulting `Scene::overrides` would exceed `MAX_SCENE_OVERRIDES` fails with `err:scene.limit_exceeded` (`details.field = "overrides"`) and changes nothing, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_tile_to_bake,
        (holds(env.overrides_count_after_bake(C) =< limit.env_scene_overrides_max)
            => holds(env.same_set(env.bake_entries(C), env.hidden_entries_of(env.final_placements(C)))))
        & (holds(env.overrides_count_after_bake(C) > limit.env_scene_overrides_max)
            => holds(cmd:scatter.bake_tile(C) == Err("scene.limit_exceeded") and details_field(cmd:scatter.bake_tile(C)) == "overrides"
                     and content_hash(state_after(C)) == content_hash(state_before(C))))).
evidence := sampled(gen.SceneAndTileToBake, 500).
```

### REQ-ENV-066 — Incremental equals full regeneration

- **Statement:** The result of an incremental regeneration after a sequence of edits equals the result of a full regeneration of the final scene, byte for byte.
- **Priority:** must

#### AC-ENV-066.1 — Equality over random edit sequences

- **Criterion:** For 1 000 random sequences of 20 edits over random scenes, the stored final sets after incremental updates equal the sets of a full regeneration, in 100% of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_edit_sequence,
        holds(env.stored_final_sets_after_incremental(C) == env.full_regeneration_final_sets(C))).
evidence := sampled(gen.SceneAndEditSequence(20), 1000).
```

### REQ-ENV-067 — Content-addressed keys without a dependency graph

- **Statement:** Every derived ENV value is keyed by the canonical encoding of its inputs; ENV stores no dependency graph. Two requests with equal inputs have equal keys.
- **Priority:** must

#### AC-ENV-067.1 — Key equality

- **Criterion:** For 10 000 random input pairs, the keys are equal exactly when the canonical encodings are equal, in 100% of pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, env.input_pair,
        holds((env.content_key(first(P)) == env.content_key(second(P)))
              == (canonical_encoding(first(P)) == canonical_encoding(second(P))))).
evidence := sampled(gen.InputPair, 10000).
```

#### AC-ENV-067.2 — Unchanged tiles keep their keys

- **Criterion:** After a one-object authored edit, the content key of every tile result of every rule is equal to its key before the edit, in 100% of 500 generated scenes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_one_object_edit,
        all(K, env.rule_tile_result,
            holds(array.any(env.tile_result_keys(scene_before(C)), Same(K)))
            => holds(env.content_key_after(C, K) == env.content_key_before(C, K)))).
evidence := sampled(gen.SceneAndOneObjectEdit, 500).
```

#### AC-ENV-067.3 — Member key encoding bound

- **Criterion:** For 1 000 000 generated member keys (tile indices up to 511, candidate indices up to 65 535), the canonical encoding of `DerivationKey` (DATA serialization §2) is at most `MEMBER_KEY_MAX_BYTES` = 34 bytes, in 100% of keys.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, derivation_key,
        holds(canonical_encoding_length(K) =< limit.env_member_key_max_bytes)).
evidence := sampled(gen.MemberKey(511, 65535), 1000000).
```

### REQ-ENV-069 — Art direction changes

- **Statement:** A change of the art direction changes no accepted or candidate set. Only `pixels_per_metre` and `detail` change scatter placements (the feature admission of ADR-0718, the final stage only), and only `pixels_per_metre` changes the visibility of level-of-detail thresholds.
- **Priority:** must

#### AC-ENV-069.1 — No tile work for palette changes

- **Criterion:** For 200 generated scenes, an art direction change of palette or materials yields a `RegenPlan` with empty tile lists and no instance set, in 100% of cases; a change of `pixels_per_metre` or `detail` yields `final_tiles` of every tile and no candidate or accepted tile, in 100% of cases; a change of `pixels_per_metre` also sets `visibility_invalidated`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.scene_and_palette_or_materials_change,
        holds(array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(final_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(instance_sets(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0))
    & all(C, env.scene_and_pixels_per_metre_or_detail_change,
        holds(env.same_set(final_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C))), env.all_rule_tiles(new_scene(C)))
              and array.len(candidate_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0
              and array.len(accepted_tiles(regen_plan(old_scene(C), new_scene(C), change_set(C)))) == 0))
    & all(C, env.scene_and_pixels_per_metre_change,
        holds(visibility_invalidated(regen_plan(old_scene(C), new_scene(C), change_set(C))))).
evidence := [sampled(gen.SceneAndPaletteOrMaterialsChange, 200), sampled(gen.SceneAndPixelsPerMetreOrDetailChange, 200), sampled(gen.SceneAndPixelsPerMetreChange, 200)].
```

### REQ-ENV-068 — Cache independence of results and errors

- **Statement:** Results and error codes do not depend on the contents of the derived store. An empty cache and a full cache give identical outputs.
- **Priority:** must

#### AC-ENV-068.1 — Empty and full cache agree

- **Criterion:** For 500 random scenes and queries, results and error codes with an empty store equal those with a store filled by earlier queries, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, env.random_scene_and_query,
        holds(env.results_empty_store(Q) == env.results_filled_store(Q) and env.error_codes_empty_store(Q) == env.error_codes_filled_store(Q))).
evidence := sampled(gen.RandomSceneAndQuery, 500).
```
