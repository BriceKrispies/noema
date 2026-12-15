# EDIT requirements: reconciliation, conflicts, bake, survival, limits and surfaces

Owner: EDIT. Requirements REQ-EDIT-011 to REQ-EDIT-026. Model and composition requirements are in `requirements-model.md`.
Invariants used here (INV-EDIT-001 to INV-EDIT-011) are defined there.

### REQ-EDIT-011 — Anchors are re-resolved by identity after every regeneration

- **Statement:** After each relevant transition, every entry's anchor is resolved by its identity in the new base tree of its host (tier 0, precedence.md §3.1): a derived or authored node id, a surface part and coordinate, a bone id, a scene object id, or a binding frame and view hash. A generated node whose derived id recurs keeps its entries without any action (ADR-0007).
- **Priority:** must

#### AC-EDIT-011.1 — Recurring derived ids keep entries

- **Criterion:** For 10,000 generated parameter changes of an instance that keep a node's semantic key and ordinal, the entries on that node are `Active` with no conflict, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.keyed_param_change,
        all(E, edit.entry, holds(array.any(edit.node_entries(C), Same(E))) => holds(edit.entry_state(E) == Active() and (\+ edit.has_conflict(E))))).
evidence := sampled(gen.KeyedParamChange, 10000).
```

#### AC-EDIT-011.2 — Candidate ordering

- **Criterion:** For 2,000 generated sets of nodes sharing a semantic key at distinct ordinals, the candidate list of an `AnchorMoved` conflict equals the list sorted by `(|o' - o|, o', node id)` truncated to 8, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.shared_key_node_set,
        holds(edit.anchor_moved_candidates(S) == array.take(array.sort(edit.nodes_sharing_key(S), edit.candidate_before(S)), 8))).
evidence := sampled(gen.SharedKeyNodeSet, 2000).
```

#### AC-EDIT-011.4 — Candidate rules of the other kinds and host scope

- **Criterion:** For 1,000 generated scenarios of each kind of reconciliation.md §3.1, the candidate list equals the rule of that row truncated to 8, in 100% of cases; for 500 generated documents with two assets sharing a generator instance and semantic key, no candidate of an entry of one asset is an anchor of the other asset, in 100% of cases (DEF-EDIT-R1-008).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, edit.reconcile_kind, all(S, edit.reconcile_scenario,
        holds(edit.candidate_list(S) == array.take(edit.rule_of_row(K), 8))))
    & all(D, edit.shared_generator_document,
        all(A, edit.entry, all(C, edit.candidate,
            (holds(array.any(edit.entries_of_asset(D, 1), Same(A)) and array.any(edit.candidates_of(A), Same(C))) => holds((\+ edit.is_anchor_of_asset(C, 2))))
            & (holds(array.any(edit.entries_of_asset(D, 2), Same(A)) and array.any(edit.candidates_of(A), Same(C))) => holds((\+ edit.is_anchor_of_asset(C, 1))))))).
evidence := [sampled_each(gen.ReconcileScenarioOfKind, 1000), sampled(gen.SharedGeneratorDocument, 500)].
```

#### AC-EDIT-011.3 — No automatic re-anchoring

- **Criterion:** For 2,000 generated `AnchorMoved` situations, no entry anchor changes during reconciliation; only a `conflict.reanchor` command changes it, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.anchor_moved_situation,
        holds(edit.entry_anchors(edit.reconciled(S)) == edit.entry_anchors(S))
        & all(C, edit.conflict_command, (holds(edit.entry_anchors(edit.after_command(S, C)) \== edit.entry_anchors(S)) => holds(C == Reanchor())))).
evidence := sampled(gen.AnchorMovedSituation, 2000).
```

### REQ-EDIT-012 — Reconciliation runs inside the transition that changed its inputs, and is idempotent

- **Statement:** The reconciliation step (reconciliation.md §1) runs after each successful `Execute` transition, in the same revision, for each document with override layers or conflicts, and is idempotent. A regenerated instance is reconciled in the transition that stores its job output. `DryRun` returns the same outcome as `Execute` without changing state, for every command whose inputs are in state.
- **Priority:** must

#### AC-EDIT-012.1 — Idempotence

- **Criterion:** For 5,000 generated documents, `reconcile_document` applied to its own output gives `changed = false` and an identical outcome, in 100% of cases (INV-EDIT-007).
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.override_document,
        holds(edit.changed(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(D)))) == false
              and edit.outcome_layers(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(D)))) == edit.outcome_layers(edit.reconcile_document(D))
              and edit.outcome_conflicts(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(D)))) == edit.outcome_conflicts(edit.reconcile_document(D)))).
evidence := sampled(gen.OverrideDocument, 5000).
```

#### AC-EDIT-012.2 — Dry run equals execute

- **Criterion:** For 2,000 generated commands that trigger reconciliation and whose inputs are all in state (DATA, GEO, RIG, ENV, REN, ART and EDIT commands, and `cmd:effect.result` with a stored generator output), the `Reconciled` receipt and the resulting conflict map of `DryRun` equal those of `Execute`, in 100% of cases. Commands of SYN that only request a `GeneratorEval` job are outside this criterion: their `DryRun` returns the job effect and no EDIT preview (AC-EDIT-012.3).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.reconciling_command,
        holds(edit.inputs_in_state(C)) => holds(edit.reconciled_receipt(edit.dry_run(C)) == edit.reconciled_receipt(edit.execute(C))
              and edit.conflict_map_after(edit.dry_run(C)) == edit.conflict_map_after(edit.execute(C)))).
evidence := sampled(gen.ReconcilingCommand, 2000).
```

### REQ-EDIT-013 — Conflicts are detected by a fixed rule table and never hidden

- **Statement:** Every unresolved anchor or payload produces exactly one conflict of the kind given by reconciliation.md §2, and the conflict is queryable until it is resolved or closed by reconciliation. Nothing is discarded silently.
- **Priority:** must

#### AC-EDIT-013.1 — Kind table

- **Criterion:** For each of the 13 `ConflictKind` values, a scripted scenario that removes exactly the input required by that kind produces that kind, and no other kind, in 13 of 13 scenarios.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, edit.conflict_kind, holds(edit.kinds_produced_by_scenario_removing_input_of(K) == [K])).
evidence := exhaustive.
```

#### AC-EDIT-013.2 — Stretch thresholds

- **Criterion:** For an extent ratio `r` on one axis, `SurfaceStretched` is raised exactly when `r < 0.5` or `r > 2.0`; at `r = 0.5` and `r = 2.0` it is not raised; checked at 1,000 generated ratios including the boundaries, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.extent_ratio,
        holds(edit.surface_stretched(R) == (R < 0.5 or R > 2.0))).
evidence := sampled(gen.ExtentRatio, 1000).
```

#### AC-EDIT-013.4 — Cumulative drift is detected against the acceptance baseline

- **Criterion:** For 1,000 generated sequences of extent changes of one part, each step changing the extent by a factor between 0.9 and 1.1 with the entry not re-accepted, `SurfaceStretched` is raised at the first step whose extent ratio to the acceptance extent is outside `[0.5, 2.0]` on either axis, and at no earlier step, in 100% of sequences. Example: an acceptance extent of 0.20 and ten steps of factor 1.08 raise it at step 10 (ratio 0.20 × 1.08^10 / 0.20 ≈ 2.16),
and not at step 9 (ratio 1.08^9 ≈ 1.999), although every step changes the extent by 8%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.drift_sequence,
        holds(edit.step_factors_within(S, 0.9, 1.1) and (\+ edit.re_accepted(S)))
        => holds(edit.stretch_first_raised_at(S) == edit.first_step_with_ratio_outside(S, 0.5, 2.0)))
    & holds(edit.stretch_first_raised_at(edit.uniform_drift(0.2, 1.08, 10)) == 10).
evidence := [sampled(gen.DriftSequence, 1000), concrete].
```

#### AC-EDIT-013.5 — Stretch is informational

- **Criterion:** For 1,000 generated scenarios with an open `SurfaceStretched` conflict, the entry is `Active`, its payload is applied (the effective hash equals the hash with the entry resolved), and `conflict.list` reports the conflict with `bakeable = false`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.open_stretch_scenario,
        holds(edit.entry_state(S) == Active() and edit.effective_hash(S) == edit.hash_with_entry_resolved(S)
              and edit.conflict_list_bakeable(S) == false)).
evidence := sampled(gen.StretchScenario, 1000).
```

#### AC-EDIT-013.3 — Conflicts are queryable

- **Criterion:** For 1,000 generated scenarios that park an entry, `conflict.list` contains exactly one summary for that entry, in 100% of cases (INV-EDIT-006).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.parking_scenario, holds(edit.listed_summaries_for_entry(S) == 1)).
evidence := sampled(gen.ParkingScenario, 1000).
```

#### AC-EDIT-013.6 — Scenario 1 failure branch parks and restores

- **Criterion:** In the scenario of worked-example.md §6, removing the knee node parks its Surface entry with `AnchorRemoved` and no
  candidates, and restoring the joint closes that conflict and returns the entry to `Active` with its payload unchanged, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [worked_example("worked-example.md section 6"), entry("knee Surface entry")].
do := [remove_node("knee"), restore_joint("knee")].
expect := [parked_kind == AnchorRemoved(), candidates_after_remove == [], entry_state_after_restore == Active(), payload_after_restore == payload_before, open_conflicts_after_restore == 0].
```

#### AC-EDIT-013.7 — Mesh-bodied generated surfaces are re-resolved by raw value

- **Criterion:** For 1,000 generated regenerations of a generated node with a `Mesh` body and a Surface anchor whose `record.raw` is `Some(r)`, in which the surface count is equal before and after and the raw sequence differs at a position `j <= k` (`anchor.part = PartId(k)`): when a row of `qry:generator.parts` has `raw == Some(r)` the result is `Resolved` with `part` equal to that row's `part` and the stored anchor is unchanged; when no row has `raw == Some(r)` the result is `PartRemoved` with the candidates of reconciliation.md §3.1, even though `PartId(k)` still exists, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.mesh_regeneration,
        holds(edit.surface_counts_equal(R) and edit.first_raw_difference(R) =< edit.anchor_part_index(R))
        => ((holds(edit.row_with_raw_exists(R)) => holds(edit.resolved_part(R) == edit.row_part(R) and edit.stored_anchor_unchanged(R)))
            & (holds((\+ edit.row_with_raw_exists(R))) => holds(edit.resolution_kind(R) == PartRemoved() and edit.candidates(R) == edit.candidates_of_3_1(R) and edit.part_exists(R, edit.anchor_part_index(R)))))).
evidence := sampled(gen.MeshRegeneration, 1000).
```

### REQ-EDIT-014 — Conflicts are resolved only by explicit commands, with the permitted resolutions of the kind

- **Statement:** A conflict is resolved by `conflict.keep`, `conflict.reanchor`, `conflict.discard` or `conflict.bake`, each permitted only for the kinds of model.md §7.1. Each resolution is an undoable command.
- **Priority:** must

#### AC-EDIT-014.1 — Permitted resolutions

- **Criterion:** For each of the 13 kinds and each of the 4 resolutions, the command succeeds exactly where model.md §7.1 allows it and returns `err:conflict.not_bakeable` or `err:conflict.candidate_invalid` otherwise. A `Bake` on an allowed kind whose node is shared returns `err:bake.shared_node`. In 52 of 52 combinations.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, edit.conflict_kind, all(Q, edit.resolution,
        (holds(edit.allowed_by_model_7_1(K, Q)) => holds(edit.resolve(K, Q) == Ok()))
        & (holds((\+ edit.allowed_by_model_7_1(K, Q))) => holds(edit.resolve(K, Q) == Err("conflict.not_bakeable") or edit.resolve(K, Q) == Err("conflict.candidate_invalid")))))
    & all(K, edit.conflict_kind, holds(edit.allowed_by_model_7_1(K, Bake())) => holds(edit.resolve_on_shared_node(K, Bake()) == Err("bake.shared_node"))).
evidence := [exhaustive, exhaustive].
```

#### AC-EDIT-014.4 — conflict.bake materializes the last applied offset with the forced baseline

- **Criterion:** For 500 generated `SurfaceKindChanged` Geometry conflicts whose node is not shared, `conflict.bake` succeeds; the stored mesh of the node equals the tier-0 mesh with the `last_good` offset applied (centre from the tier-0 mesh); the entry and its conflict are removed; and the `EffectiveHash` after the command equals the forced baseline of bake.md §5, in 100% of cases. For 500 generated conflicts whose node carries another Geometry or Transform entry, `conflict.bake` returns `err:bake.shared_node` and changes nothing, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.surface_kind_geometry_conflict,
        holds((\+ edit.node_shared(C))) => holds(edit.bake_result(C) == Ok()
              and edit.stored_mesh(C) == edit.apply_offset(edit.tier0_mesh(C), edit.last_good_offset(C), edit.tier0_centre(C))
              and (\+ edit.entry_present(C)) and (\+ edit.conflict_present(C))
              and edit.effective_hash_after(C) == edit.forced_baseline(C)))
    & all(C, edit.shared_geometry_conflict,
        holds(edit.node_has_other_geometry_or_transform(C)) => holds(edit.bake_result(C) == Err("bake.shared_node") and edit.state_unchanged(C))).
evidence := [sampled(gen.SurfaceKindGeometryConflict, 500), sampled(gen.SharedGeometryConflict, 500)].
```

#### AC-EDIT-014.5 — Editing a parked entry

- **Criterion:** For 1,000 generated parked entries, `override.entry_set` with a payload that makes the anchor and payload resolve leaves the entry Active with its conflict closed in the same transaction; with a payload that does not, the entry stays Parked with one conflict, and `last_good` of the conflict is unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, edit.parked_entry,
        holds(edit.state_after_entry_set(E, edit.resolving_payload(E)) == Active()
              and edit.conflicts_after_entry_set(E, edit.resolving_payload(E)) == 0))
    & all(E, edit.parked_entry,
        holds(edit.state_after_entry_set(E, edit.non_resolving_payload(E)) == Parked()
              and edit.conflict_count_after_entry_set(E, edit.non_resolving_payload(E)) == 1
              and edit.last_good_after_entry_set(E, edit.non_resolving_payload(E)) == edit.last_good(E))).
evidence := [sampled(gen.ParkedEntry, 1000), sampled(gen.ParkedEntry, 1000)].
```

#### AC-EDIT-014.6 — Keep on a view change is refused when pixels leave the view

- **Criterion:** For 500 generated `ViewChanged` conflicts whose new view is smaller than the covered pixels, `conflict.keep` returns `err:override.pixel_outside_view` with the first covered pixel outside the view, and changes nothing; for 500 generated conflicts whose pixels fit, it succeeds, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, edit.view_changed_conflict,
        holds((\+ edit.pixels_fit(C))) => holds(edit.keep(C) == Err("override.pixel_outside_view")
              and edit.error_pixel(edit.keep(C)) == edit.first_covered_pixel_outside(C) and edit.document_unchanged(C)))
    & all(C, edit.view_changed_conflict,
        holds(edit.pixels_fit(C)) => holds(edit.keep(C) == Ok())).
evidence := [sampled(gen.ViewChangedConflict, 500), sampled(gen.ViewChangedConflict, 500)].
```

#### AC-EDIT-014.2 — Re-anchor validity

- **Criterion:** `conflict.reanchor` with a candidate not in the conflict's `candidates`, or one that no longer resolves, is refused with `err:conflict.candidate_invalid` in 100% of 1,000 generated cases and changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, edit.reanchor_request,
        holds((\+ edit.candidate_listed(R)) or (\+ edit.candidate_resolves(R)))
        => holds(edit.reanchor(R) == Err("conflict.candidate_invalid") and edit.document_unchanged(R))).
evidence := sampled(gen.ReanchorRequest, 1000).
```

#### AC-EDIT-014.3 — Keep on view change re-baselines

- **Criterion:** After `conflict.keep` on a `ViewChanged` conflict, the entry's `view_hash` equals the current view hash, the entry is `Active`, and no conflict remains, in 100% of 500 generated cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, edit.view_changed_conflict,
        holds(edit.view_hash_after_keep(C) == edit.current_view_hash(C) and edit.state_after_keep(C) == Active()
              and edit.conflicts_after_keep(C) == 0)).
evidence := sampled(gen.ViewChangedConflict, 500).
```

#### AC-EDIT-014.7 — Scenario 1 resolution options

- **Criterion:** In the scenario of worked-example.md §6, `conflict.keep` leaves the knee entry `Parked` with `acknowledged = true` and
  applies nothing, and `conflict.discard` removes the entry and its conflict, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [worked_example("worked-example.md section 6"), entry("knee Surface entry")].
do := [conflict_keep("knee"), conflict_discard("knee")].
expect := [state_after_keep == Parked(), acknowledged_after_keep == true, applied_after_keep == nothing, entry_present_after_discard == false, conflict_present_after_discard == false].
```

### REQ-EDIT-015 — Conflict previews are computed by the same rule as the conflict

- **Statement:** Each conflict stores a preview (model.md §7) computed during reconciliation, so the preview shown to the author and the preview of a dry run are the same values.
- **Priority:** must

#### AC-EDIT-015.1 — Positions

- **Criterion:** For 1,000 generated conflicts with a position, the stored `candidate_positions_m` equal the positions evaluated by GEO on the new base tree (tier 0, reconciliation.md §7) within `1e-12` on every coordinate.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, edit.positioned_conflict,
        all(P, edit.candidate_position,
            holds(array.any(edit.candidate_positions(C), Same(P)))
            => all(A, edit.axis, holds(f64.abs(edit.coord_difference(C, P, A)) =< 1.0e-12)))).
evidence := sampled(gen.PositionedConflict, 1000).
```

#### AC-EDIT-015.2 — Preview equality

- **Criterion:** For 1,000 generated scenarios, the preview in a `DryRun` receipt equals the preview stored after `Execute`, field by field, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.preview_scenario, holds(edit.dry_run_preview(S) == edit.stored_preview_after_execute(S))).
evidence := sampled(gen.PreviewScenario, 1000).
```

### REQ-EDIT-016 — Dependencies are derived, complete and exact

- **Statement:** The dependencies of an entry are those of the table in precedence.md §7.1, derived from the entry and the document at query time. A dependency change triggers exactly the reconciliation of precedence.md §7.2.
- **Priority:** must

#### AC-EDIT-016.1 — Derivation table

- **Criterion:** For every payload and anchor combination of model.md §6.2 with and without a ramp, material, bone or generated anchor (all cases of precedence.md §7.1), `override.dependencies` returns exactly the listed set, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X, edit.dependency_case, holds(qry:override.dependencies(X) == edit.listed_dependency_set(X))).
evidence := exhaustive.
```

#### AC-EDIT-016.3 — Layer queries

- **Criterion:** For 1,000 generated documents, `qry:override.layer_list` returns one summary per layer in ascending layer id order with the correct `entry_count`, `parked_count` and `open_conflicts`, and `layer_get` returns the layer with `layer_hash` equal to the hash of its canonical encoding; both answer for a project that is not open, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, edit.override_document,
        holds(edit.summary_layer_ids(qry:override.layer_list(D)) == array.sort(edit.layer_ids(D)))
        & all(L, edit.layer_id, (holds(array.any(edit.layer_ids(D), Same(L))) =>
            holds(edit.entry_count(edit.summary_of(qry:override.layer_list(D), L)) == edit.entries_in_layer(D, L)
                  and edit.parked_count(edit.summary_of(qry:override.layer_list(D), L)) == edit.parked_entries_in_layer(D, L)
                  and edit.open_conflicts(edit.summary_of(qry:override.layer_list(D), L)) == edit.open_conflicts_in_layer(D, L)
                  and edit.layer_hash(qry:override.layer_get(D, L)) == edit.hash_of(edit.canonical_encoding(edit.layer_of(D, L))))))
        & holds(qry:override.layer_list(edit.closed_project(D)) == qry:override.layer_list(D))).
evidence := sampled(gen.OverrideDocument, 1000).
```

#### AC-EDIT-016.2 — Trigger set

- **Criterion:** For each change class of precedence.md §7.2, the set of entries re-resolved by reconciliation equals the set of entries whose dependencies include the changed item, in 100% of 500 generated scenarios.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scenarios(500, each_change_class("precedence.md section 7.2"))].
do := [reconcile_each_scenario].
expect := [reresolved_entries == entries_whose_dependencies_include_changed_item].
```

### REQ-EDIT-017 — Edits survive animation and deformation in their own space

- **Statement:** A surface-anchored entry moves with its surface point through skinned deformation and pose changes. A bone-local entry moves with its bone frame. A pixel entry stays at its raster position for its frame and affects no other frame.
- **Priority:** must

#### AC-EDIT-017.1 — Surface entries follow the skinned surface

- **Criterion:** For a reference skinned mesh animated over 60 frames of the RIG reference clip, the world position of each surface-anchored entry's centre equals the skinned position of `(part, u, v)` at that frame within `1e-9` m, in 100% of frames.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [reference_skinned_mesh, clip("RIG reference clip"), frames(60)].
do := [animate_each_frame, sample_surface_entry_centres].
expect := [f64.abs(world_centre_position(E, F) - skinned_position(part(E), u(E), v(E), F)) =< 1.0e-9].
```

#### AC-EDIT-017.2 — Bone entries follow the bone

- **Criterion:** For the same clip, the world transform of each bone-local entry equals the world transform that RIG forward kinematics gives for the bone when its rest local transform is replaced by `compose_bone_rest(L_rest, deltas)` (precedence.md §3.5), within `1e-9` on every element, in 100% of frames; the RIG side of this composition is DEF-RIG-R11-801.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [reference_skinned_mesh, clip("RIG reference clip"), frames(60), bone_local_entries].
do := [animate_each_frame, sample_bone_entry_transforms].
expect := [world_transform(E, F) == forward_kinematics(bone(E), compose_bone_rest(rest_local(E), deltas(E))), abs_element_difference(E, F) =< 1.0e-9].
```

#### AC-EDIT-017.4 — Geometry offsets are rest-pose displacements

- **Criterion:** For a reference mesh with a geometry offset and a pose from the RIG reference clip over 60 frames, the posed position of each offset vertex equals the skinning of the displaced rest-pose vertex with the rest-pose skin weights of the same vertex index, within `1e-9` m, in 100% of vertices and frames (ADR-0510).
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [reference_mesh_with_geometry_offset, pose("RIG reference clip", frames(60)), rest_pose_skin_weights].
do := [pose_each_frame, skin_each_displaced_rest_vertex].
expect := [f64.abs(posed_position(V, F) - skin(displaced_rest_vertex(V), rest_weights(V))) =< 1.0e-9].
```

#### AC-EDIT-017.3 — Pixel entries are frame-specific

- **Criterion:** For the reference clip rendered over 60 frames, a pixel entry on frame `f` changes the render of frame `f` only, and every other frame is bit-identical to the render without the entry, in 100% of frames.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_clip(frames(60)), pixel_entry(frame(f))].
golden := render_without_entry.
tolerance := exact.
expect := [frame_f_render_changed == true, other_frames_bit_identical == true].
```

### REQ-EDIT-018 — Art direction changes never edit override content

- **Statement:** Art direction changes reach overrides only through their anchors' rules: surface and bone anchors keep their coordinates; pixel anchors keep their raster position and are checked against the view hash; ramp and palette references follow REQ-EDIT-010. An art direction change never writes into an override layer.
- **Priority:** must

#### AC-EDIT-018.1 — Pixels-per-metre change keeps surface coordinates

- **Criterion:** After a change of `pixels_per_metre`, every surface entry keeps `(part, u, v)` and its payload, in 100% of 500 generated changes; the layer hash changes only if the view hash of a pixel binding changed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.pixels_per_metre_change,
        all(E, edit.surface_entry, holds(array.any(edit.surface_entries(S), Same(E))) => holds(edit.coordinates(E) == edit.coordinates_before(E) and edit.payload(E) == edit.payload_before(E)))
        & (holds(edit.layer_hash_changed(S)) => holds(edit.pixel_binding_view_hash_changed(S)))).
evidence := sampled(gen.PixelsPerMetreChange, 500).
```

#### AC-EDIT-018.2 — View size change parks pixel entries

- **Criterion:** After a change of the view size or projection of a binding, every pixel entry of that binding is `Parked` with `ViewChanged`, in 100% of 500 generated changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.view_size_or_projection_change,
        all(E, edit.pixel_entry, (holds(array.any(edit.binding_pixel_entries(S), Same(E))) => holds(edit.state_after(S, E) == Parked() and edit.park_kind_after(S, E) == ViewChanged())))).
evidence := sampled(gen.ViewSizeOrProjectionChange, 500).
```

#### AC-EDIT-018.4 — Adding frames leaves pixel entries Active

- **Criterion:** For 1,000 generated sprites with pixel entries on frames `0..n`, adding frames `n..m` leaves every pixel entry Active with no conflict and an unchanged `view_hash`, in 100% of cases; `conflict.list` is empty for those entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.sprite_with_pixel_entries,
        all(E, edit.pixel_entry, (holds(array.any(edit.pixel_entries(S), Same(E))) =>
            holds(edit.state_after_add_frames(S, E) == Active() and (\+ edit.has_conflict_after_add_frames(S, E)) and edit.view_hash_after_add_frames(S, E) == edit.view_hash(E)))
            & holds(array.len(edit.conflict_list_for_entries(S)) == 0))).
evidence := sampled(gen.SpriteWithPixelEntries, 1000).
```

#### AC-EDIT-018.3 — No override content written by art direction

- **Criterion:** For 1,000 generated art direction changes, the canonical encoding of every override layer is unchanged by the change, except for conflict records created by AC-EDIT-018.2, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, edit.art_direction_change,
        all(L, edit.override_layer, (holds(array.any(edit.layers_of(A), Same(L))) =>
            holds(edit.canonical_encoding(edit.layer_after(A, L)) == edit.canonical_encoding(edit.layer_before(A, L)) or edit.differs_only_by_conflict_records_of_view_change(A, L))))).
evidence := sampled(gen.ArtDirectionChange, 1000).
```

#### AC-EDIT-018.5 — Sprite change parks pixel entries

- **Criterion:** For 500 generated bindings with pixel entries, changing the bound sprite to another sprite of the same view size parks every pixel entry of that binding with `ViewChanged`, in 100% of cases (`view_hash` includes the sprite id, ADR-0512 §2).
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.binding_with_pixel_entries,
        holds(edit.sprite_changed_same_size(B)) => all(E, edit.pixel_entry, (holds(array.any(edit.binding_pixel_entries(B), Same(E))) => holds(edit.state_after(B, E) == Parked() and edit.park_kind_after(B, E) == ViewChanged())))).
evidence := sampled(gen.BindingWithPixelEntries, 500).
```

#### AC-EDIT-018.6 — Colour mode change parks pixel entries

- **Criterion:** For 500 generated sprites with pixel entries, changing the sprite colour mode (Indexed, RGBA or Grayscale) parks every pixel entry of its bindings with `ViewChanged`, and `conflict.keep` on those conflicts returns `err:override.pixel_mode_mismatch` for as long as the modes differ and changes nothing, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.sprite_with_pixel_entries_mode_change,
        all(E, edit.pixel_entry, (holds(array.any(edit.pixel_entries_of_bindings(S), Same(E))) => holds(edit.state_after(S, E) == Parked() and edit.park_kind_after(S, E) == ViewChanged()))))
    & all(C, edit.pixel_mode_conflict, (holds(edit.modes_differ(C)) => holds(edit.keep(C) == Err("override.pixel_mode_mismatch") and edit.document_unchanged_by(edit.keep(C))))).
evidence := [sampled(gen.SpriteWithPixelEntriesModeChange, 500), sampled(gen.PixelModeConflict, 500)].
```

#### AC-EDIT-018.7 — Render source change parks pixel entries, clip time does not

- **Criterion:** For 500 generated bindings with pixel entries, changing the render source's asset, pose or clip id parks every pixel entry of the binding with `ViewChanged`; changing only the clip time leaves every pixel entry `Active` with an unchanged `view_hash`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.binding_with_pixel_entries,
        (holds(edit.asset_pose_or_clip_id_changed(B)) =>
            all(E, edit.pixel_entry, (holds(array.any(edit.binding_pixel_entries(B), Same(E))) => holds(edit.state_after(B, E) == Parked() and edit.park_kind_after(B, E) == ViewChanged()))))
        & (holds(edit.only_clip_time_changed(B)) =>
            all(E, edit.pixel_entry, (holds(array.any(edit.binding_pixel_entries(B), Same(E))) => holds(edit.state_after(B, E) == Active() and edit.view_hash_after(B, E) == edit.view_hash(E)))))).
evidence := sampled(gen.BindingWithPixelEntries, 500).
```

#### AC-EDIT-018.8 — Palette entry change without reorder moves no pixel

- **Criterion:** For 500 generated changes of palette entry colours without reordering, no pixel entry changes state, index values or `view_hash`, in 100% of cases (ADR-0512 §2 and §4; the palette is not part of the identity).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.palette_change_without_reorder,
        all(E, edit.pixel_entry, holds(array.any(edit.pixel_entries(P), Same(E))) => holds(edit.state_after(P, E) == edit.state(E) and edit.index_values_after(P, E) == edit.index_values(E) and edit.view_hash_after(P, E) == edit.view_hash(E)))).
evidence := sampled(gen.PaletteChangeWithoutReorder, 500).
```

### REQ-EDIT-019 — Node and instance bakes freeze generated data without changing the effective result

- **Statement:** `bake.node` and `bake.instance` copy generated nodes into the stored tree with their derived ids and `Baked` provenance, freeze them, and leave the effective result unchanged (bake.md §2, §3).
- **Priority:** must

#### AC-EDIT-019.1 — Effective result unchanged

- **Criterion:** For 1,000 generated documents and bake requests, `EffectiveHash` before and after the bake are equal, in 100% of cases (INV-EDIT-009).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.document_and_bake_request,
        holds(edit.effective_hash_of(document(P)) == edit.effective_hash_of(edit.bake_applied(document(P), request(P))))).
evidence := sampled(gen.DocumentAndBakeRequest, 1000).
```

#### AC-EDIT-019.2 — Ids are unchanged

- **Criterion:** For 1,000 generated bakes, every baked node keeps the derived id it had before, and `Id::derived(key)` of its provenance key equals that id, in 100% of nodes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.bake_result,
        all(N, edit.baked_node, holds(array.any(edit.baked_nodes(B), Same(N))) => holds(edit.derived_id_after(N) == edit.derived_id_before(N) and id.derive(edit.provenance_key(N)) == edit.derived_id_after(N)))).
evidence := sampled(gen.BakeResult, 1000).
```

#### AC-EDIT-019.3 — Freeze

- **Criterion:** After a baked node's instance changes its parameters, the stored geometry and transform of that node are bit-identical to those before the change, in 100% of 1,000 generated parameter changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.baked_node_param_change,
        holds(edit.stored_geometry_after(C) == edit.stored_geometry_before(C) and edit.stored_transform_after(C) == edit.stored_transform_before(C))).
evidence := sampled(gen.BakedNodeParamChange, 1000).
```

### REQ-EDIT-020 — Layer bakes flatten geometry and transform entries into stored data exactly

- **Statement:** `bake.layer` applies the layer's geometry entries, then its Object-anchored transform entries, to the stored nodes in the order of precedence.md §3.2, deletes the layer, and leaves the effective result unchanged. Transform entries on BoneLocal and World anchors are not baked (ADR-0515). Layers with unsupported payloads, disabled state, shared nodes or open conflicts are refused.
- **Priority:** must

#### AC-EDIT-020.1 — Flatten is exact

- **Criterion:** For 1,000 generated layers of geometry entries, the stored geometry after `bake.layer` is bit-identical to the effective geometry before it, and `EffectiveHash` is unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, edit.geometry_layer,
        holds(edit.stored_geometry_bits_after_bake_layer(L) == edit.effective_geometry_bits_before(L)
              and edit.effective_hash_after_bake_layer(L) == edit.effective_hash_before_bake_layer(L))).
evidence := sampled(gen.GeometryLayer, 1000).
```

#### AC-EDIT-020.2 — Refusals

- **Criterion:** `bake.layer` on a layer with a Surface or Pixel entry, or with a Transform entry whose anchor is BoneLocal or World, returns `err:bake.unsupported_payload`, and on a layer with a conflict other than `SurfaceStretched` returns `err:bake.open_conflicts`, in 100% of 500 generated cases; the document is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, edit.layer_refusal_case,
        (holds(edit.has_surface_entry(L) or edit.has_pixel_entry(L) or edit.has_bone_local_or_world_transform_entry(L)) =>
            holds(cmd:bake.layer(L) == Err("bake.unsupported_payload") and edit.document_unchanged_by(cmd:bake.layer(L))))
        & (holds(edit.has_conflict_other_than_surface_stretched(L)) =>
            holds(cmd:bake.layer(L) == Err("bake.open_conflicts") and edit.document_unchanged_by(cmd:bake.layer(L))))).
evidence := sampled(gen.LayerRefusalCase, 500).
```

#### AC-EDIT-020.3 — Shared nodes are refused

- **Criterion:** For 500 generated documents in which a second layer, enabled or disabled, has a Geometry or Transform entry on a node that the baked layer touches, `bake.layer` returns `err:bake.shared_node` and changes nothing, in 100% of cases. For 500 generated documents where the other layer has only Surface or Pixel entries, the bake succeeds with exact `EffectiveHash`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.shared_node_document,
        holds(edit.second_layer_has_geometry_or_transform_on_touched_node(D))
        => holds(cmd:bake.layer(D) == Err("bake.shared_node") and edit.document_unchanged_by(cmd:bake.layer(D))))
    & all(D, edit.other_layer_surface_pixel_document,
        holds(edit.other_layer_has_only_surface_or_pixel_entries(D))
        => holds(cmd:bake.layer(D) == Ok() and edit.effective_hash_after_bake_layer(D) == edit.effective_hash_before_bake_layer(D))).
evidence := [sampled(gen.SharedNodeDocument, 500), sampled(gen.OtherLayerSurfacePixelDocument, 500)].
```

#### AC-EDIT-020.4 — Disabled layers are refused

- **Criterion:** `bake.layer` on a disabled layer returns `err:bake.layer_disabled` in 100% of 500 generated cases and changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, edit.disabled_layer, holds(cmd:bake.layer(L) == Err("bake.layer_disabled") and edit.document_unchanged(L))).
evidence := sampled(gen.DisabledLayer, 500).
```

#### AC-EDIT-020.5 — Stretched geometry bakes

- **Criterion:** For 500 generated geometry layers whose only conflicts are `SurfaceStretched`, `bake.layer` succeeds, the `EffectiveHash` is unchanged, and the layer and its stretch conflicts are removed, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, edit.geometry_layer_with_stretch_conflicts_only,
        holds(cmd:bake.layer(L) == Ok() and edit.effective_hash_after_bake_layer(L) == edit.effective_hash_before_bake_layer(L)
              and (\+ edit.layer_present_after(L)) and edit.stretch_conflicts_of_layer_after(L) == [])).
evidence := sampled(gen.GeometryLayerWithStretchConflictsOnly, 500).
```

#### AC-EDIT-020.6 — Transform bake stores Trs when exact, Affine otherwise

- **Criterion:** For 500 generated layers of Object-anchored Transform entries, `bake.layer` removes the layer, leaves `EffectiveHash` unchanged, and stores each touched node's transform as `NodeTransform::Trs(t)` when the composed `Affine3` equals `Affine3::from_transform(t)` bit for bit, and as `NodeTransform::Affine` otherwise, in 100% of cases (ADR-0515).
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, edit.object_transform_layer,
        holds(cmd:bake.layer(L) == Ok() and (\+ edit.layer_present_after(L)) and edit.effective_hash_after_bake_layer(L) == edit.effective_hash_before_bake_layer(L))
        & all(N, edit.node, (holds(array.any(edit.touched_nodes(L), Same(N))) =>
            ((holds(edit.bits(edit.composed_affine3(L, N)) == edit.bits(geo.affine3_from_transform(edit.trs_of(L, N)))) => holds(edit.stored_node_transform(L, N) == Trs(edit.trs_of(L, N))))
             & (holds(edit.bits(edit.composed_affine3(L, N)) \== edit.bits(geo.affine3_from_transform(edit.trs_of(L, N)))) => holds(edit.stored_node_transform(L, N) == Affine(edit.composed_affine3(L, N)))))))).
evidence := sampled(gen.ObjectTransformLayer, 500).
```

### REQ-EDIT-021 — Destructive raster editing is explicit and reversible

- **Statement:** A binding frame becomes a plain raster only through `bake.raster_detach` with `confirm_lose` equal to the dry-run count (derived-content.md section 6.7). The detached cel holds exactly the composed pixels of that frame.
- **Priority:** must

#### AC-EDIT-021.1 — Confirmation required

- **Criterion:** `bake.raster_detach` with a `confirm_lose` that differs from the dry-run count returns `err:destructive.confirm_mismatch` in 100% of 500 generated cases and changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, edit.raster_detach_request,
        holds(edit.confirm_lose_matches_dry_run(R) == false) => holds(cmd:bake.raster_detach(R) == Err("destructive.confirm_mismatch") and edit.document_unchanged(R))).
evidence := sampled(gen.RasterDetachRequest, 500).
```

#### AC-EDIT-021.2 — Detached pixels equal the composed render

- **Criterion:** For 500 generated bindings and frames, the detached cel's pixels equal the composed pixels (the REN canonical render with tiers 0 to 4, the Active pixel entries included once, bake.md §6.2) bit for bit, in 100% of cases.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, "bindings and frames")].
do := [detach_each_frame].
golden := composed_pixels("REN canonical render, tiers 0 to 4, Active pixel entries included once, bake.md section 6.2").
tolerance := exact.
expect := [detached_cel_pixels == composed_pixels].
```

#### AC-EDIT-021.4 — Parked pixel entries block the detach

- **Criterion:** For 500 generated frames with a Parked pixel entry (any kind), `bake.raster_detach` with `confirm_lose` equal to the dry-run count returns `err:bake.parked_entries` with the count of parked entries, and the pixel entry and the frame are unchanged, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, edit.frame_with_parked_pixel_entry,
        holds(cmd:bake.raster_detach(F, true) == Err("bake.parked_entries") and edit.parked_count(cmd:bake.raster_detach(F, true)) == edit.parked_entry_count(F)
              and edit.pixel_entry_unchanged(F) and edit.frame_unchanged(F))).
evidence := sampled(gen.FrameWithParkedPixelEntry, 500).
```

#### AC-EDIT-021.3 — Detached frame stops being procedural

- **Criterion:** After detach, the binding's render of that frame is the detached cel's pixels, and no pixel entry of that frame exists, in 100% of 500 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [binding_with_frame(500), detached_cel_rendered_from_pixels].
do := [raster_detach_each_frame].
expect := [render_of_frame == detached_cel_pixels, pixel_entries_of_frame_count == 0].
```

#### AC-EDIT-021.6 — Detach of a frame with Active pixel entries succeeds and its check is exercised

- **Criterion:** For 500 generated frames with 1 to 4 Active pixel entries, `bake.raster_detach` with `confirm_lose` equal to the dry-run count succeeds, and the detached cel equals the REN canonical render of the request (tiers 0 to 4, each entry applied once by REN). Check A of bake.md §6.2 is exercised against a stored render in 250 of the cases and passes; with a stored render altered in one pixel it returns `err:bake.hash_mismatch` and changes nothing, in 100% of 100 cases. Check B runs in every case, passes, and detects a canonical render whose covered pixel differs from the value of the last Active entry in 100% of 100 injected cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, frames(pixel_entries(1, 4, Active()))), render_source("REN canonical render, tiers 0 to 4, each entry applied once by REN")].
do := [bake.raster_detach(confirm_lose(dry_run_count)), check_a_against_stored_render(250), check_a_against_stored_render_altered_in_one_pixel(100), check_b_with_injected_canonical_render(100)].
expect := [detach_succeeds_in_all_500 == true, detached_cel == ren_canonical_render, check_a_passes_in_250 == true, altered_stored_render_result == Err("bake.hash_mismatch"), altered_stored_render_changes_applied == 0, check_b_runs_in_every_case == true, check_b_passes_in_every_case == true, check_b_detects_injected_renders == 100].
```

### REQ-EDIT-022 — Every EDIT command is reversible through history

- **Statement:** Every `override.*`, `conflict.*` and `bake.*` command that changes a document is undone by one undo step that restores the document's canonical encoding to its state before the command. Counters are not restored and ids are never reissued (DATA REQ-DATA-028).
- **Priority:** must

#### AC-EDIT-022.1 — Byte-identical undo

- **Criterion:** For 5,000 generated command sequences of EDIT commands, undoing each command in reverse order restores the document's canonical bytes to the bytes before the first command, in 100% of sequences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated_command_sequences(5000, edit_commands)].
do := [apply_sequence_then_undo_in_reverse_order].
expect := [canonical_bytes_after_undo == canonical_bytes_before_first_command].
```

#### AC-EDIT-022.2 — Ids are not reissued

- **Criterion:** For 1,000 generated sequences that create, undo and recreate layers or conflicts, no id appears twice in the sequence's created ids, in 100% of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.create_undo_recreate_sequence,
        all(I, edit.created_id, holds(array.count(edit.created_ids(S), Same(I)) =< 1))).
evidence := sampled(gen.CreateUndoRecreateSequence, 1000).
```

### REQ-EDIT-023 — Every limit is enforced at the boundary, with no partial change

- **Statement:** Each limit of model.md §6.1 is checked before the change it limits, and a refused command leaves the state unchanged (contracts §4).
- **Priority:** must

#### AC-EDIT-023.1 — Limit boundaries

- **Criterion:** For each limit of model.md §6.1 that is refused (not a truncation), the command at the limit succeeds and the command one above it is refused with the code of §6.1, in 100% of such limits.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, edit.refused_limit,
        holds(edit.at_limit_result(L) == Ok() and edit.one_above_limit_result(L) == Err(edit.limit_code(L)))).
evidence := exhaustive.
```

#### AC-EDIT-023.3 — Conflicts are bounded by entries, not refused

- **Criterion:** For 200 generated documents with `MAX_ENTRIES_PER_DOCUMENT` = 16,384 entries all of whose anchors become unresolved in one transition, reconciliation parks every entry, produces exactly 16,384 conflicts, and the transition succeeds; no code with `limit` = `conflicts` exists, in 100% of cases (ADR-0518).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, edit.all_anchors_unresolved_document,
        holds(edit.parked_count(edit.reconcile_document(D)) == edit.entry_count(D) and edit.entry_count(D) == limit.edit_entries_max
              and edit.conflict_count(edit.reconcile_document(D)) == 16384 and edit.transition_succeeds(D)))
    & holds((\+ edit.error_code_with_limit_exists("conflicts"))).
evidence := [sampled(gen.AllAnchorsUnresolvedDocument, 200), static("the error codes of model.md section 6.1 and errors.md")].
```

#### AC-EDIT-023.4 — Output unavailable is retryable

- **Criterion:** For 500 generated instances whose output is absent from the derived store, `entry_add`, `qry:override.effective_trace`, `qry:override.effective_hash`, every `bake.*` command and `conflict.bake` return `err:override.output_unavailable` with the instance, and changes nothing; after the output is stored, the same call succeeds, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, edit.instance_output_absent,
        all(C, edit.output_dependent_call,
            holds(edit.call_result(C, I) == Err("override.output_unavailable") and edit.refusal_instance(edit.call_result(C, I)) == I and edit.document_unchanged_by(edit.call_result(C, I))
                  and edit.call_result_after_output_stored(C, I) == Ok()))).
evidence := sampled(gen.InstanceOutputAbsent, 500).
```

#### AC-EDIT-023.2 — Refusal changes nothing

- **Criterion:** For 5,000 generated refused commands, the canonical bytes of the project after the refusal equal those before, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.refused_command, holds(canonical_bytes(edit.project_after_refusal(C)) == canonical_bytes(edit.project_before(C)))).
evidence := sampled(gen.RefusedCommand, 5000).
```

### REQ-EDIT-024 — EDIT transitions are total

- **Statement:** Every EDIT command, query and reconciliation returns `Ok` or a typed error for every input, and never panics (contracts §4, §16).
- **Priority:** must

#### AC-EDIT-024.1 — Fuzzed payloads

- **Criterion:** For 1,000,000 fuzzed payloads across `OverrideCommand`, `ConflictCommand`, `BakeRequest` and their queries, no call panics, every error value has a code listed in errors.md, and the emitted Rust returns the same result as Noema's reference machine on every call (ADR-0015; purity and totality are kernel properties, and this run checks the emitted code against them), in 100% of calls.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(P, edit.fuzzed_payload,
        holds((\+ edit.call_panics(P))
              and (edit.is_ok(edit.call_result_of(P)) or array.any(edit.codes_of_errors_md(), Same(edit.error_code_of(edit.call_result_of(P)))))
              and edit.emitted_result(P) == edit.reference_machine_result(P))).
evidence := sampled(gen.FuzzedPayload, 1000000).
```

#### AC-EDIT-024.2 — Non-finite values are rejected

- **Criterion:** Every payload field of type `f64` that is `NaN` or infinite is refused with a typed error, in 100% of 10,000 generated cases; no stored state contains a non-finite value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.f64_payload_field,
        holds((\+ f64.finite(value(P)))) => holds(edit.refused_with_typed_error(P) and (\+ edit.stored_state_has_non_finite(P)))).
evidence := sampled(gen.NonFinitePayload, 10000).
```

### REQ-EDIT-025 — Every EDIT command and query is exposed through MCP and the CLI with the generated names

- **Statement:** Each `cmd:` and `qry:` of EDIT has an MCP tool and a CLI form named by the rule of ADR-0010 and `automation/`, generated from the registry, and has no UI-only surface.
- **Priority:** must

#### AC-EDIT-025.1 — Generated names

- **Criterion:** For all 17 commands (8 `override`, 5 `conflict`, 4 `bake`) and all 9 queries (5 `override`, 3 `conflict`, 1 `bake`) of `overrides-commands.md`, `conflicts-commands.md` and `bake.md`, the MCP tool name equals the snake_case form of the identifier (`cmd:override.entry_add` gives `override_entry_add`) and the CLI form equals the `eidovra` line of the `Surfaces` field, in 100% of identifiers.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [commands(17, [override(8), conflict(5), bake(4)]), queries(9, [override(5), conflict(3), bake(1)]), identifiers_of("overrides-commands.md", "conflicts-commands.md", "bake.md")].
do := [map_each_identifier_to_mcp_tool_name, map_each_identifier_to_cli_form].
expect := [mcp_tool_name(identifier) == snake_case(identifier), mcp_tool_name("cmd:override.entry_add") == "override_entry_add", cli_form(identifier) == eidovra_line_of_surfaces_field(identifier)].
```

### REQ-EDIT-026 — Bakes and composition reproduce across platforms

- **Statement:** Composition, reconciliation, bake plans and detached pixels produce identical values on every supported platform, because they use only the operations of contracts §10.
- **Priority:** must

#### AC-EDIT-026.1 — Cross-platform bake equality

- **Criterion:** For the reference documents of the conformance suite, the `EffectiveHash` after each bake and the detached pixels are identical on native x86-64, native aarch64 and wasm32, in 100% of 50 vectors.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [reference_documents_of_conformance_suite(50)].
reference := native_build.
expect := [effective_hash_after_bake_identical_across_targets == true, detached_pixels_identical_across_targets == true].
tolerance := exact.
```

### REQ-EDIT-027 — Override content merges across branches by entry key; differences are reported, never chosen

- **Statement:** Branches of one document that edit the same override layer merge by the rules of `merge.md`: layers by `Id<OverrideLayer>`, entries by `OverrideEntryKey`, and every difference that both sides made is reported as a merge conflict and is never resolved automatically.
- **Priority:** must

#### AC-EDIT-027.1 — Two replicas adding entries to one layer

- **Criterion:** For 1,000 generated pairs of branches forked from one revision, in which two replicas each add entries to the same layer, the merged layer contains every entry of both branches under its own key, with the payload and anchor it had on its branch, and reports no merge conflict, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.forked_branch_pair,
        holds(edit.two_replicas_add_to_same_layer(B))
        => holds(edit.merged_layer_entries(B) == edit.union_entries_under_own_keys(B) and edit.merge_conflicts(B) == 0)).
evidence := sampled(gen.ForkedBranchPair, 1000).
```

#### AC-EDIT-027.2 — Differences made on both sides are reported

- **Criterion:** For 1,000 generated pairs of branches that change the same entry differently on both sides, or that give two Pixel entries to one `(binding, frame)` (INV-EDIT-003), the merge reports exactly one merge conflict per DiffKey path involved and applies neither side's change, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.forked_branch_pair_conflicting,
        holds(edit.same_entry_changed_differently_on_both_sides(B) or edit.two_pixel_entries_for_one_binding_frame(B))
        => (all(P, edit.diff_key_path, (holds(array.any(edit.paths_involved(B), Same(P))) => holds(array.len(edit.merge_conflicts_at(B, P)) == 1)))
            & holds(edit.neither_side_applied(B)))).
evidence := sampled(gen.ForkedBranchPairConflicting, 1000).
```

#### AC-EDIT-027.3 — Merge is symmetric

- **Criterion:** For 1,000 generated pairs of branches, the merge of `(O, T)` and the merge of `(T, O)` produce the same merged layers and the same merge conflicts, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.forked_branch_pair,
        holds(edit.merged_layers(edit.merge(edit.branch_o(B), edit.branch_t(B))) == edit.merged_layers(edit.merge(edit.branch_t(B), edit.branch_o(B)))
              and edit.merge_conflicts_of(edit.merge(edit.branch_o(B), edit.branch_t(B))) == edit.merge_conflicts_of(edit.merge(edit.branch_t(B), edit.branch_o(B))))).
evidence := sampled(gen.ForkedBranchPair, 1000).
```
