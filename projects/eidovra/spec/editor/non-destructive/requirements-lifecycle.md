# EDIT requirements added in round 7: hosts, deletion, regeneration trigger, bake refusals and merge limits

Owner: EDIT. Acceptance criteria for requirements REQ-EDIT-001, REQ-EDIT-012, REQ-EDIT-013, REQ-EDIT-019, REQ-EDIT-020, REQ-EDIT-021
and REQ-EDIT-027, which are defined in `requirements-model.md` and `requirements-behaviour.md`. The decisions are ADR-0518 to ADR-0520.

#### AC-EDIT-001.5 — Entries belong to the host of their layer

- **Criterion:** For 1,000 generated calls of `override.entry_add`, `override.entry_set` and `override.pixel_paint` whose anchor does not belong to the host of the layer (a Bone anchor of another asset, a Pixel anchor or `binding` argument of another binding, a World anchor of another scene object), each is refused with `err:override.host_mismatch` carrying `layer` and `host`; for an Object or Surface anchor whose node is not a key of the host asset's `BaseTree`, each is refused with `err:override.anchor_unresolved`; the document is unchanged in 100% of cases. A call whose anchor belongs to the host succeeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.override_call,
        (holds(edit.anchor_belongs_to_host(C) == false) =>
            holds(edit.call_result(C) == Err("override.host_mismatch") and edit.refusal_layer(edit.call_result(C)) == edit.layer_of_call(C) and edit.refusal_host(edit.call_result(C)) == edit.host_of_call(C)
                  and edit.document_unchanged_by(edit.call_result(C))))
        & (holds(edit.anchor_belongs_to_host(C) and edit.is_object_or_surface_anchor(C) and (\+ edit.node_is_key_of_base_tree(C))) =>
            holds(edit.call_result(C) == Err("override.anchor_unresolved") and edit.document_unchanged_by(edit.call_result(C))))
        & (holds(edit.anchor_belongs_to_host(C)) => holds(edit.call_succeeds(C)))).
evidence := sampled(gen.OverrideCall, 1000).
```

#### AC-EDIT-012.3 — A regenerated instance is reconciled where its output is stored

- **Criterion:** For 500 generated regenerations of an instance that hosts overrides, the conflict map after `cmd:generator.instance_set_params` or `instance_set_seed` equals the conflict map before it, and the `DryRun` of that command returns the job effect and no EDIT outcome; after the `cmd:effect.result` that stores the new output, the conflict map equals the one `reconcile_document` computes from the new `BaseTree`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.instance_regeneration,
        holds(edit.conflict_map_after_set(R) == edit.conflict_map_before(R) and edit.dry_run_result(R) == edit.job_effect_only(R))
        & holds(edit.conflict_map_after_result(R) == edit.conflict_map_of(reconcile_document(edit.new_base_tree(R))))).
evidence := sampled(gen.InstanceRegeneration, 500).
```

#### AC-EDIT-012.4 — Id exhaustion refuses the transition

- **Criterion:** For 200 generated documents in which reconciliation must create a conflict and the counter of the envelope's replica is `u64::MAX`, the command is refused with `err:validate.id_exhausted` and the project bytes after the refusal equal those before; with the counter at `u64::MAX - 1` the first conflict is created and the next one is refused, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, edit.id_exhaustion_case,
        holds(edit.replica_counter(C) == 18446744073709551615 and edit.reconciliation_must_create_conflict(C)) =>
            holds(edit.command_result(C) == Err("validate.id_exhausted") and edit.project_bytes_after(C) == edit.project_bytes_before(C)))
    & all(C, edit.id_exhaustion_case,
        holds(edit.replica_counter(C) == 18446744073709551614 and edit.reconciliation_must_create_conflict(C)) =>
            holds(edit.first_conflict_created(C) and edit.next_conflict_refused(C))).
evidence := [sampled(gen.IdExhaustionCase, 200), sampled(gen.IdExhaustionCase, 200)].
```

#### AC-EDIT-013.8 — Reconciliation resolves against the base tree

- **Criterion:** For 1,000 generated documents that hold Active entries whose anchors stop resolving in one transition (a removed node, a removed part, a removed raw surface value), `reconcile_document` returns an outcome and never `err:override.anchor_unresolved`; every such entry is `Parked` with the kind of reconciliation.md §2; `BaseHash` is defined for the unresolved state and equals the hash recomputed from the same inputs; and `effective_asset` evaluated on the reconciled state returns `Ok`, in 100% of cases. The scenario of worked-example.md §6 is one of the cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.anchors_stop_resolving_document,
        holds(not_err(edit.reconcile_document(D), "override.anchor_unresolved") and edit.base_hash_defined(D) and edit.base_hash(D) == edit.recomputed_base_hash(D)
              and edit.effective_asset_of(edit.reconciled(D)) == Ok())
        & all(E, edit.entry, (holds(array.any(edit.entries_with_unresolved_anchor(D), Same(E))) =>
            holds(edit.state_after(D, E) == Parked() and edit.park_kind_after(D, E) == edit.kind_of_reconciliation_2(D, E))))).
evidence := sampled(gen.AnchorsStopResolvingDocument, 1000).
```

#### AC-EDIT-013.9 — Deletion of a host or of an anchored node parks entries

- **Criterion:** For 100 generated documents per path, `asset.delete` (of an asset with no referrer), `node.delete`, `render.binding_delete` and `scene.object_delete`, applied to a host or node that layers or entries anchor to, remove no override layer, no entry and no conflict; the entries of the affected anchors are `Parked` with `AnchorRemoved`, `BoneRemoved`, `BindingRemoved` or `SceneObjectRemoved` as reconciliation.md §2 states and no candidate; `entry_add` on an orphan layer is refused with `err:override.target_not_found`; and the undo of the deletion restores the document bytes, in 100% of 400 cases. No command returns `err:override.host_in_use` (the code is withdrawn, ADR-0519), and the deletion of a host never returns an override error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_documents(100, per_path), paths(["asset.delete", "node.delete", "render.binding_delete", "scene.object_delete"])].
do := [apply_deletion_on_anchored_host_or_node, undo_deletion].
expect := [override_layers_removed == 0, entries_removed == 0, conflicts_removed == 0, parked_kinds_match_reconciliation_s2 == true, entry_add_on_orphan_layer == Err("override.target_not_found"), undo_restores_bytes == true, host_in_use_returned == false].
```

#### AC-EDIT-019.4 — Unknown instance

- **Criterion:** `bake.instance` with an instance that is not in the document returns `err:generator.instance_not_found` in 100% of 200 generated cases and changes nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, edit.instance_not_in_document, holds(cmd:bake.instance(I) == Err("generator.instance_not_found") and edit.document_unchanged(I))).
evidence := sampled(gen.InstanceNotInDocument, 200).
```

#### AC-EDIT-020.7 — The layer bake plan predicts the refusal

- **Criterion:** For 500 generated layers of every payload and anchor class (Geometry, Object Transform, BoneLocal Transform, World Transform, Surface, Pixel), `qry:bake.plan` for `BakeRequest::Layer` has no refusal exactly when `bake.layer` succeeds, and each refusal code of the plan is a code that `bake.layer` returns; `err:bake.unsupported_payload` is in the plan exactly for a Surface entry, a Pixel entry, or a Transform entry anchored to `BoneLocal` or `World`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, edit.layer_of_each_class,
        holds(edit.plan_has_no_refusal(qry:bake.plan(L)) == (cmd:bake.layer(L) == Ok()))
        & all(R, edit.error_code, (holds(array.any(edit.refusal_codes(qry:bake.plan(L)), Same(R))) => holds(array.any(edit.codes_returned_by(cmd:bake.layer(L)), Same(R)))))
        & holds(array.any(edit.refusal_codes(qry:bake.plan(L)), Same("bake.unsupported_payload"))
                == (edit.has_surface_entry(L) or edit.has_pixel_entry(L) or edit.has_bone_local_or_world_transform_entry(L)))).
evidence := sampled(gen.LayerOfEachClass, 500).
```

#### AC-EDIT-021.5 — Detach is one command over PXL functions

- **Criterion:** For 300 generated detaches in which `sprite_add_raster_layer` or `sprite_write_cel` fails with each of the codes listed in bake.md §6, `bake.raster_detach` returns that code unchanged and the project bytes equal those before; for 300 successful detaches `DetachedFrame` names the layer and the cel that the sprite then holds, and one undo restores the sprite, the binding and the pixel entries, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(D, edit.detach_failing_sprite_call,
        holds(cmd:bake.raster_detach(D) == edit.failing_code(D) and edit.project_bytes_after(D) == edit.project_bytes_before(D)))
    & all(D, edit.detach_successful_call,
        holds(edit.detached_frame_names_layer_and_cel(D) and edit.one_undo_restores(D))).
evidence := [sampled(gen.FailingDetach, 300), sampled(gen.SuccessfulDetach, 300)].
```

#### AC-EDIT-027.4 — A merge above the document limits is refused

- **Criterion:** For 200 generated pairs of branches whose merged override content holds more than `MAX_ENTRIES_PER_DOCUMENT` entries or more than `MAX_LAYERS_PER_DOCUMENT` layers, the merge reports one merge conflict on `[Field("overrides")]` and produces no revision; at exactly the limits the merge succeeds, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, edit.merge_pair_above_limits,
        (holds(edit.merged_entries(B) > limit.edit_entries_max or edit.merged_layers(B) > limit.edit_layers_max)
            => holds(edit.merge_conflicts(B) == [Field("overrides")] and edit.revisions_produced(B) == 0)))
    & all(B, edit.merge_pair_at_limits,
        (holds(edit.merged_entries(B) == limit.edit_entries_max and edit.merged_layers(B) == limit.edit_layers_max)
            => holds(edit.merge_result(B) == Ok()))).
evidence := [sampled(gen.MergePairAboveLimits, 200), sampled(gen.MergePairAtLimits, 200)].
```
