# Requirements: scene model, objects, placement and lifecycle

Owner: ENV. Model of `model-scene.md`, commands of `commands-scene.md`, errors of `errors.md`.

### REQ-ENV-001 — Scene lifecycle

- **Statement:** A document holds any number of scenes; each scene is created, renamed and deleted by its command, and its name is unique among the document's scenes.
- **Priority:** must

#### AC-ENV-001.1 — Name uniqueness

- **Criterion:** Creating or renaming a scene to a name already used by another scene of the document fails with `err:scene.name_taken` in 100% of 1 000 generated attempts, and the state is unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, env.scene_create_or_rename_to_taken_name,
        holds(env.scene_command_result(R) == Err("scene.name_taken")
              and content_hash(state_after(R)) == content_hash(state_before(R)))).
evidence := sampled(gen.SceneCreateOrRenameToTakenName, 1000).
```

#### AC-ENV-001.2 — Delete and undo

- **Criterion:** `scene.delete` followed by undo restores a value equal (`ContentHash`) to the value before the delete, for 1 000 generated scenes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_scenes(1000)].
forward := [scene_delete].
backward := [undo].
expect := [content_hash(scene_after_undo) == content_hash(scene_before_delete)].
```

### REQ-ENV-002 — Scene extent validity

- **Statement:** A scene extent is a finite XZ rectangle whose sides lie within `[MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M]`.
- **Priority:** must

#### AC-ENV-002.1 — Range acceptance

- **Criterion:** Extents with a side below 8 m, above 4096 m, non-finite, or with `min > max` are refused with `err:scene.invalid_extent` in 100% of 10 000 generated cases; extents inside the range are accepted in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, aabb2,
        holds((\+ env.extent_ok(E))) => holds(env.extent_result(E) == Err("scene.invalid_extent")))
    & all(E, aabb2,
        holds(env.extent_ok(E)) => holds(env.extent_result(E) == Ok())).
evidence := [sampled(gen.ExtentValue, 10000), sampled(gen.ExtentValue, 10000)].
```

### REQ-ENV-003 — Explicit scene seed

- **Statement:** Every scene carries an explicit `Seed` supplied by its command. No scene seed is derived from time, identifiers or counters.
- **Priority:** must

#### AC-ENV-003.1 — Seed required

- **Criterion:** A scene payload without a seed fails to decode in 100% of cases; `scene.create` with the same payload on two machines produces byte-equal scene values.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [scene_payload_without_seed, scene_payload_with_seed_on_two_machines].
forward := [scene_create].
backward := [scene_decode].
expect := [is_err(decode_scene(scene_payload_without_seed)), bytes_equal(scene_value(machine_a), scene_value(machine_b))].
```

### REQ-ENV-004 — Validation on every write

- **Statement:** Every command that writes a scene validates the whole scene after its change and returns `Err` with the change rejected if any ENV invariant fails.
- **Priority:** must

#### AC-ENV-004.1 — No invalid state is returned

- **Criterion:** For 100 000 random command sequences over the ENV commands, every `Ok` result satisfies INV-ENV-001 to INV-ENV-004, and every `Err` leaves the input state with equal `ContentHash`, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.env_command_sequence_step,
        (holds(env.result_is_ok(S))
            => holds(env.inv_env_001(state_after(S)) and env.inv_env_002(state_after(S))
                     and env.inv_env_003(state_after(S)) and env.inv_env_004(state_after(S))))
        & (holds(env.result_is_err(S))
            => holds(content_hash(state_after(S)) == content_hash(state_before(S))))).
evidence := sampled(gen.EnvCommandSequenceStep, 100000).
```

### REQ-ENV-005 — Authored object lifecycle

- **Statement:** Authored objects are added, updated, deleted and duplicated by their commands. Each gets an authored id from the replica counter (DATA), and ids are never reused.
- **Priority:** must

#### AC-ENV-005.1 — Id uniqueness

- **Criterion:** 10 000 random add, delete and duplicate sequences never produce two objects with one id, and no id of a deleted object is reissued, in 100% of runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, env.add_delete_duplicate_sequence,
        all(I, u64,
            holds(I < array.len(env.states_of(R)))
            => holds(env.all_distinct(env.object_ids(array.at(env.states_of(R), I)))))
        & holds(array.len(env.reissued_deleted_ids(R)) == 0)).
evidence := sampled(gen.AddDeleteDuplicateSequence, 10000).
```

#### AC-ENV-005.2 — Round trip of object values

- **Criterion:** For 10 000 generated objects, `scene.object_add` followed by `qry:scene.inspect_object` returns the identical `SceneObjectValue`, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_objects(10000)].
forward := [scene_object_add].
backward := [qry_scene_inspect_object].
expect := [inspect_object(scene_after_add, object_id_added) == object_value_added].
```

### REQ-ENV-006 — Placement validity

- **Statement:** An object transform has finite translation, finite non-zero scale per axis, and a yaw-only rotation: the quaternion equals `yaw_transform` of its yaw within `1e-12`.
- **Priority:** must

#### AC-ENV-006.1 — Rejection of invalid transforms

- **Criterion:** Transforms with pitch or roll above `1e-12`, a zero scale component, or a non-finite value are refused with `err:scene.transform_invalid` in 100% of 10 000 generated cases; yaw-only transforms with finite scale are accepted in 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.transform_value,
        holds(env.pitch_or_roll(T) > 1.0e-12 or env.has_zero_scale_component(T) or (\+ env.transform_finite(T)))
        => holds(env.transform_result(T) == Err("scene.transform_invalid")))
    & all(T, env.yaw_only_transform,
        holds(env.transform_finite(T) and (\+ env.has_zero_scale_component(T)))
        => holds(env.transform_result(T) == Ok())).
evidence := [sampled(gen.TransformValue, 10000), sampled(gen.YawOnlyTransform, 10000)].
```

#### AC-ENV-006.2 — Landmark height refusal

- **Criterion:** For 1 000 generated authored objects whose asset carries the tag `landmark`, `cmd:scene.object_add` and `cmd:scene.object_update` are refused with `err:artdir.landmark_too_small` (path `scene.objects.<id>`, nothing stored) exactly when `object_bounds(obj).max.y - object_bounds(obj).min.y < min_environment_ratio * reference_height_m` of the effective `ArtDirection`, and accepted otherwise, in 100% of cases; objects without the tag, generated contents and lights are never refused by this rule.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.object_command_with_landmark_asset,
        (holds(env.object_height(C) < env.min_environment_ratio(art_direction(C)) * env.reference_height_m(art_direction(C)))
            => holds(env.object_write_result(C) == Err("artdir.landmark_too_small")
                     and error_path(env.object_write_result(C)) == env.object_path(C)
                     and content_hash(state_after(C)) == content_hash(state_before(C))))
        & (holds(env.object_height(C) >= env.min_environment_ratio(art_direction(C)) * env.reference_height_m(art_direction(C)))
            => holds(not_err(env.object_write_result(C), "artdir.landmark_too_small"))))
    & all(C, env.object_command_without_landmark_asset,
        holds(not_err(env.object_write_result(C), "artdir.landmark_too_small"))).
evidence := [sampled(gen.ObjectCommandWithLandmarkAsset, 1000), universal].
```

### REQ-ENV-007 — Content references resolve

- **Statement:** An asset content names an asset of the project through the derived `AssetLocator`; a generated content names a generator instance of the same document. Both are checked when the object is written.
- **Priority:** must

#### AC-ENV-007.1 — Resolution at write

- **Criterion:** An object naming an unknown asset is refused with `err:asset.not_found`, and one naming a generator instance absent from the document with `err:generator.instance_not_found`, in 100% of generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, env.object_with_unresolved_reference,
        (holds(env.names_unknown_asset(O)) => holds(env.object_write_result(O) == Err("asset.not_found")))
        & (holds(env.names_absent_generator_instance(O)) => holds(env.object_write_result(O) == Err("generator.instance_not_found")))).
evidence := universal.
```

### REQ-ENV-008 — No-op updates

- **Statement:** An update whose value equals the stored value returns `Ok` with an unchanged content hash and records no revision.
- **Priority:** must

#### AC-ENV-008.1 — No revision on no-op

- **Criterion:** For 1 000 objects, an `object_update` with the stored value leaves the document's `ContentHash` and the revision count unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.object_update_with_stored_value,
        holds(content_hash(state_after(C)) == content_hash(state_before(C))
              and revision_count(state_after(C)) == revision_count(state_before(C)))).
evidence := sampled(gen.ObjectUpdateWithStoredValue, 1000).
```

### REQ-ENV-009 — Duplication

- **Statement:** A duplicate has a new authored id, the source's content, seed and transform translated by the payload offset, and no overrides of the source.
- **Priority:** must

#### AC-ENV-009.1 — Duplicate fields

- **Criterion:** For 1 000 random sources and offsets, the copy equals the source except for `id`, `name` and `transform.translation` (which equals the source translation plus `offset` exactly in `f64`), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, env.source_and_offset,
        holds(env.equal_except(copy_of(S), source(S), ["id", "name", "transform.translation"])
              and translation(copy_of(S)) == vec3.add(translation(source(S)), offset(S)))).
evidence := sampled(gen.SourceAndOffset, 1000).
```

### REQ-ENV-010 — Undo grain

- **Statement:** Each ENV command is one undo step. Undo restores the document value of the previous revision and does not lower id counters (DATA REQ-DATA-028).
- **Priority:** must

#### AC-ENV-010.1 — One step per command

- **Criterion:** For 1 000 random command sequences, n commands followed by n undo steps restore a document value equal to the start value, and the id counters are not lower than before, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [random_command_sequences(1000)].
do := [apply(commands, n), undo(n)].
expect := [document_after_undo == document_at_start, id_counters_after >= id_counters_before].
```

### REQ-ENV-011 — Canonical encoding of ENV types

- **Statement:** Every ENV type is encoded canonically with serde and postcard (ADR-0202), with ordered maps in key order, and decodes to an equal value.
- **Priority:** must

#### AC-ENV-011.1 — Round trip of scenes

- **Criterion:** For 10 000 generated scenes, `decode(encode(s)) == s`; for every generated byte string `b` that decodes, `encode(decode(b)) == b`; for every malformed `b`, decode returns a decode error and no partial scene, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_scenes(10000), generated_byte_strings_that_decode, malformed_byte_strings].
forward := [encode].
backward := [decode].
expect := [decode(encode(scene)) == scene, encode(decode(bytes_that_decode)) == bytes_that_decode, decode(malformed_bytes) == DecodeError() and partial_scene(decode(malformed_bytes)) == None()].
```

### REQ-ENV-012 — Authored draw order

- **Statement:** A scene keeps its authored objects in one list, `Scene::object_order` (model-scene §3), which is a permutation of the keys of `objects` (INV-ENV-012). `scene.object_add` appends, `scene.object_move` moves one object to an index and keeps the relative order of the others, and lower index draws first (ADR-0716).
- **Priority:** must

#### AC-ENV-012.1 — Permutation after every command

- **Criterion:** For 10 000 random sequences of add, delete, duplicate and move commands, `object_order` is a permutation of the keys of `objects` after every accepted command, and equal to the list model that applies the same operations, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, env.add_delete_duplicate_move_sequence,
        all(I, u64,
            holds(I < array.len(env.accepted_states(Q)))
            => holds(env.is_permutation(object_order(array.at(env.accepted_states(Q), I)), env.object_keys(array.at(env.accepted_states(Q), I)))
                     and object_order(array.at(env.accepted_states(Q), I)) == env.list_model_order(Q, I)))).
evidence := sampled(gen.AddDeleteDuplicateMoveSequence, 10000).
```

#### AC-ENV-012.2 — Move changes one position

- **Criterion:** For 1 000 random moves, the moved object is at `index` afterwards, every other object keeps its relative order, and undo restores the previous order, in 100% of cases; a move with `index` not below the object count is refused with `err:scene.object_index_invalid` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, env.random_move,
        holds(env.index_of(object_order(state_after(M)), moved_id(M)) == index(M)
              and env.without(object_order(state_after(M)), moved_id(M)) == env.without(object_order(state_before(M)), moved_id(M))
              and object_order(state_after_undo(M)) == object_order(state_before(M))))
    & all(M, env.move_index_not_below_count,
        holds(cmd:scene.object_move(M) == Err("scene.object_index_invalid")
              and content_hash(state_after(M)) == content_hash(state_before(M)))).
evidence := [sampled(gen.RandomMove, 1000), universal].
```

### REQ-ENV-013 — Ground-snapped objects follow the terrain

- **Statement:** The effective height of a ground-snapped object is `terrain_height + ground_offset_m` when a terrain covers its position, computed when instance sets and spatial cells are built and never stored (model-scene, "Effective height of a ground-snapped object"). A terrain change under such an object changes its instance set.
- **Priority:** must

#### AC-ENV-013.1 — Effective height formula

- **Criterion:** For 10 000 random objects and terrains, the effective height equals `terrain_height(t, grid, (x, z)) + ground_offset_m` bit for bit when the position is inside the footprint and `ground_snap` is true, and equals the stored `translation.y` otherwise, in 100% of cases; and for every instance of `instance_sets` (spatial-lod §5.1) of an authored ground-snapped object, the instance transform's `translation.y` equals that effective height bit for bit, in 100% of instances.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, env.object_and_terrain,
        (holds(is_some(terrain.height(grid(O), elevation(O), x(O), z(O))) and ground_snap(O))
            => holds(bits_equal(env.effective_height(O), option.value(terrain.height(grid(O), elevation(O), x(O), z(O))) + ground_offset_m(O))))
        & (holds((\+ (is_some(terrain.height(grid(O), elevation(O), x(O), z(O))) and ground_snap(O))))
            => holds(bits_equal(env.effective_height(O), translation_y(O)))))
    & all(I, env.instance_of_ground_snapped_object,
        holds(bits_equal(translation_y(instance_transform(I)), env.effective_height(instance_object(I))))).
evidence := [sampled(gen.ObjectAndTerrain, 10000), universal].
```

#### AC-ENV-013.2 — Sculpt updates snapped instances

- **Criterion:** For 500 random `terrain.set_heights` commands over scenes with ground-snapped objects, the instance sets after the command equal the instance sets of a full regeneration, byte for byte, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, env.set_heights_over_snapped_objects,
        holds(env.instance_sets_after(C) == env.instance_sets_full_regeneration(C))).
evidence := sampled(gen.SetHeightsOverSnappedObjects, 500).
```

### REQ-ENV-014 — Unmatched vine anchor

- **Statement:** A vine anchor (`AnchorSpec`, flora-env 04 §2.3) that matches no part of the target output is not resolved: `resolve_anchor` returns `EnvError::AnchorNotFound`, the vine grammar does not run, and the generator reports `err:grm.anchor_unresolved` with `{anchor_key}` (model-scene §8). No vine is generated for that anchor, and no other output is changed.
- **Priority:** must

#### AC-ENV-014.1 — Unmatched key or ordinal

- **Criterion:** For 10 000 generated targets and anchors whose `(key, ordinal)` matches no part of the target, `resolve_anchor` returns `Err(AnchorNotFound)` in 100% of cases, and the generator reports `err:grm.anchor_unresolved` with `anchor_key` equal to the anchor's key, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.target_and_anchor_unmatched,
        holds(env.resolve_anchor(T) == Err(AnchorNotFound())
              and env.generator_error(T) == Err("grm.anchor_unresolved")
              and env.generator_anchor_key(T) == env.anchor_key(T))).
evidence := sampled(gen.TargetAndAnchorUnmatched, 10000).
```

#### AC-ENV-014.2 — Matched part without an attachment point

- **Criterion:** For 10 000 generated targets whose matching part has a `PartGeometry` kind with no attachment point (`Polygon`, `Ring3`, `Mesh`, `Heightfield`, `Particle` or `Box`, model-scene §8), and for an empty `Polyline`, `resolve_anchor` returns `Err(AnchorNotFound)` in 100% of cases; for a `Polyline` with points or a `Point`, it returns `Ok` with the attachment point, which is `points[0]` or `position`, bit for bit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, env.target_part_without_attachment_or_empty_polyline,
        holds(env.resolve_anchor(T) == Err(AnchorNotFound())))
    & all(T, env.target_part_polyline_with_points_or_point,
        holds(env.resolve_anchor(T) == Ok(env.attachment_point(T))
              and bits_equal(env.attachment_point(T), (env.part_is_polyline(T) -> array.at(env.part_points(T), 0) ; env.part_position(T))))).
evidence := [sampled(gen.TargetPartWithoutAttachmentOrEmptyPolyline, 10000), sampled(gen.TargetPartPolylineWithPointsOrPoint, 10000)].
```

## Invariants of the model

#### INV-ENV-001 — Unique ids within a scene

- **Statement:** Every id in `objects`, `terrains`, `biomes`, `scatter_rules` and `overrides` keys is unique within the scene.
- **Verification:** unit

```formal
statement := all(S, env.scene,
        holds(env.all_distinct(env.scene_ids(S)))).
evidence := universal.
```

#### INV-ENV-002 — Extent

- **Statement:** `extent` is finite with `min <= max` per axis, and each side is within `[MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M]`.
- **Verification:** unit

```formal
statement := all(S, env.scene,
        holds(env.extent_ok(extent(S)))).
evidence := universal.
```

#### INV-ENV-003 — Seed present

- **Statement:** Every scene has exactly one seed value, with no default.
- **Verification:** unit

```formal
statement := all(S, env.scene, holds(env.seed_count(S) == 1 and (\+ env.seed_has_default(S)))).
evidence := universal.
```

#### INV-ENV-004 — Light objects

- **Statement:** Every light is a `SceneObject` of kind `SceneObjectKind::Light` with a valid `LightSpec` (model-scene §3.x), and the scene holds at most `MAX_SCENE_LIGHTS` light objects. The scene has no field that names a light (ADR-0717).
- **Verification:** unit

```formal
statement := all(O, env.scene_object,
        holds(env.is_light(O)) => holds(kind(O) == Light() and (\+ env.light_invalid(light_spec(O)))))
    & all(S, env.scene, holds(env.light_count(S) =< limit.env_scene_lights_max))
    & all(S, env.scene, holds((\+ env.has_field_naming_light(S)))).
evidence := [universal, universal, universal].
```

#### INV-ENV-005 — Counts within limits

- **Statement:** The counts of objects, biomes, rules, terrains and overrides of a scene do not exceed the limits of `limits.md` §1 to §4.
- **Verification:** unit

```formal
statement := all(S, env.scene,
        holds(env.object_count(S) =< limit.env_scene_objects_max and env.biome_count(S) =< limit.env_biomes_max
              and env.rule_count(S) =< limit.env_scatter_rules_max and env.terrain_count(S) =< limit.env_terrains_max
              and env.override_count(S) =< limit.env_scene_overrides_max)).
evidence := universal.
```

#### INV-ENV-010 — Yaw-only placements

- **Statement:** Every `SceneObject::transform` has yaw-only rotation and non-zero finite scale (REQ-ENV-006).
- **Verification:** unit

```formal
statement := all(O, env.scene_object,
        holds(env.pitch_or_roll(env.transform(O)) =< 1.0e-12 and env.transform_finite(env.transform(O))
              and (\+ env.has_zero_scale_component(env.transform(O))))).
evidence := universal.
```

#### INV-ENV-011 — Resolved content

- **Statement:** Every `ObjectContent::Asset` names an asset in the `AssetLocator`, and every `ObjectContent::Generated` names an instance of the same document (REQ-ENV-007).
- **Verification:** unit

```formal
statement := all(S, env.scene, all(O, env.scene_object,
        holds(array.any(env.objects(S), Same(O)))
        => ((holds(env.is_asset_content(content(O))) => holds(array.any(env.locator_assets(S), Same(env.content_asset(content(O))))))
            & (holds(env.is_generated_content(content(O))) => holds(array.any(env.document_instances(S), Same(env.content_instance(content(O))))))))).
evidence := universal.
```

#### INV-ENV-006 — Atmosphere bands name bands

- **Statement:** Every key of `SceneAtmosphere::band_haze` names a band of `Scene::layers`. A command that removes or renames a band named by a key is refused (`commands-scene.md` `cmd:scene.set_layers`), so the invariant holds after every accepted command (REQ-ENV-088, AC-ENV-088.2).
- **Verification:** unit

```formal
statement := all(S, env.scene,
        all(K, str, holds(array.any(env.band_haze_keys(S), Same(K))) => holds(array.any(env.band_names(layers(S)), Same(K)))))
    & all(Q, env.set_layers_case,
        holds(env.set_layers_leaves_haze_key_naming_no_band(Q)) => holds((\+ env.set_layers_outcome(Q) == Ok()))).
evidence := [universal, universal].
```

#### INV-ENV-012 — Draw order is a permutation

- **Statement:** `Scene::object_order` contains every key of `Scene::objects` exactly once and no other identifier (REQ-ENV-012).
- **Verification:** unit

```formal
statement := all(S, env.scene,
        holds(env.is_permutation(object_order(S), env.object_keys(S)))).
evidence := universal.
```
