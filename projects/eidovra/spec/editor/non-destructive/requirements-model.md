# EDIT requirements: model, spaces, precedence and composition

Owner: EDIT. Requirements REQ-EDIT-001 to REQ-EDIT-010 and invariants INV-EDIT-001 to INV-EDIT-011. Behaviour requirements
(reconciliation, conflicts, bake, limits, surfaces) are in `requirements-behaviour.md`. Every requirement traces from the
brief's section 9 and the creature-synthesis scenario of brief section 21, `SCN-01`, whose EDIT steps are specified in
`worked-example.md`.

## Invariants

### INV-EDIT-001 — Host consistency

- **Statement:** Every override layer names a host (asset, render binding or scene object) that existed when the layer was created, and every entry of the layer is compatible with the host by kind and belongs to it by identity (model.md §6.2). A layer whose host has since been deleted is an orphan: it is valid, no command removes it or its entries, and reconciliation parks its entries (reconciliation.md §8, ADR-0519).
- **Verification:** property

```formal
statement := all(L, edit.override_layer,
        holds(edit.host_existed_at_creation(L))
        & all(E, edit.entry, (holds(array.any(edit.entries_of(L), Same(E))) => holds(edit.compatible_with_host_by_kind(L, E) and edit.belongs_to_host_by_identity(L, E))))
        & (holds(edit.host_deleted(L)) => holds(edit.layer_is_valid(L) and (\+ edit.some_command_removes_layer_or_entries(L)) and edit.reconcile_parks_all_entries(L)))).
evidence := universal.
```

### INV-EDIT-002 — Entry key monotonicity

- **Statement:** For every layer and every replica `r`, `next_entry_key[r]` is greater than the counter of every key `(r, c)` present in `entries`, and no key is ever allocated twice in the same layer, including keys of removed entries (ADR-0509).
- **Verification:** property

```formal
statement := all(L, edit.override_layer,
        all(R, edit.replica, all(K, edit.entry_key,
            (holds(array.any(edit.entry_keys_of(L), Same(K)) and edit.key_replica(K) == R) => holds(edit.next_entry_key(L, R) > edit.key_counter(K)))))
        & holds((\+ array.has_repeat(edit.allocated_keys_ever(L))))).
evidence := universal.
```

### INV-EDIT-003 — One pixel entry per binding frame

- **Statement:** A layer contains at most one Pixel entry for each pair (binding, frame).
- **Verification:** property

```formal
statement := all(L, edit.override_layer,
        all(B, edit.binding_frame_pair, holds(array.len(edit.pixel_entries_at(L, B)) =< 1))).
evidence := universal.
```

### INV-EDIT-004 — Reconciliation deletes no data

- **Statement:** Reconciliation never removes an override layer or an entry, and never changes a payload. It changes only entry states, the conflict map and the id counters (for new conflicts); entry records change only through acceptance commands (reconciliation.md §2.1). Conflicts may be closed, which removes the conflict record only. The one payload change that is not reconciliation is the palette index remap of Pixel payloads, which `remap_pixel_payloads` performs inside the palette command's transaction (ADR-0512 §4) and which is exempt from this invariant by name.
- **Verification:** property

```formal
statement := all(D, edit.override_document,
        all(L, edit.layer_id, (holds(array.any(edit.layer_ids(D), Same(L))) => holds(array.any(edit.layer_ids(edit.reconciled(D)), Same(L)))))
        & all(K, edit.entry_ref, (holds(array.any(edit.entry_refs(D), Same(K))) =>
            holds(array.any(edit.entry_refs(edit.reconciled(D)), Same(K))
                  and edit.payload_of(edit.reconciled(D), K) == edit.payload_of(D, K)
                  and edit.entry_record_without_state(edit.reconciled(D), K) == edit.entry_record_without_state(D, K))))
        & holds(edit.document_without_entry_states_conflicts_and_counters(edit.reconciled(D)) == edit.document_without_entry_states_conflicts_and_counters(D))).
evidence := universal.
```

### INV-EDIT-005 — Entry and conflict coupling

- **Statement:** After reconciliation, an entry is `Parked` if and only if it has exactly one conflict of an unresolved kind (model.md §7.1). An `Active` entry has no conflict except a `SurfaceStretched` conflict. Reconciliation never moves an anchor; only `conflict.reanchor` does.
- **Verification:** property

```formal
statement := all(X, edit.override_document,
        all(E, edit.entry_ref, (holds(array.any(edit.entry_refs(edit.reconciled(X)), Same(E))) =>
            (holds((edit.entry_state(edit.reconciled(X), E) == Parked()) == (edit.unresolved_conflict_count(edit.reconciled(X), E) == 1))
             & (holds(edit.entry_state(edit.reconciled(X), E) == Active()) =>
                all(C, edit.conflict_kind, (holds(array.any(edit.conflict_kinds(edit.reconciled(X), E), Same(C))) => holds(C == SurfaceStretched())))))
            & holds(edit.anchor_of(edit.reconciled(X), E) == edit.anchor_of(X, E))))
        & all(C, edit.conflict_command, all(E, edit.entry_ref, (holds(edit.anchor_of(edit.after_command(X, C), E) \== edit.anchor_of(X, E)) => holds(C == Reanchor()))))).
evidence := universal.
```

### INV-EDIT-006 — At most one conflict per entry

- **Statement:** The conflict map contains at most one conflict for each (layer, entry) pair, and every conflict names an existing layer and an existing entry of that layer.
- **Verification:** property

```formal
statement := all(M, edit.conflict_map,
        all(P, edit.layer_entry_pair, holds(array.len(edit.conflicts_for(M, P)) =< 1))
        & all(K, edit.conflict, (holds(array.any(edit.conflicts_of(M), Same(K))) => holds(edit.layer_exists(M, K) and edit.entry_exists_in_layer(M, K))))).
evidence := universal.
```

### INV-EDIT-007 — Reconciliation is idempotent

- **Statement:** `reconcile_document(reconcile_document(x))` has `changed = false` and returns the same layers and conflicts as its first run, and allocates no id.
- **Verification:** property

```formal
statement := all(X, edit.override_document,
        holds(edit.changed(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(X)))) == false
              and edit.outcome_layers(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(X)))) == edit.outcome_layers(edit.reconcile_document(X))
              and edit.outcome_conflicts(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(X)))) == edit.outcome_conflicts(edit.reconcile_document(X))
              and edit.ids_allocated(edit.reconcile_document(edit.outcome_document(edit.reconcile_document(X)))) == 0)).
evidence := universal.
```

### INV-EDIT-008 — Composition is a function of its inputs

- **Statement:** `effective_asset` depends only on the document, the asset id, the generator outputs and the art direction view. Equal inputs give equal `EffectiveHash` values, independent of construction order, thread count and cache state.
- **Verification:** property

```formal
statement := all(I, edit.effective_asset_inputs,
        all(O, edit.construction_order, all(N, edit.thread_count, all(C, edit.cache_state,
            holds(edit.effective_hash_under(I, O, N, C) == edit.effective_hash_of(document(I), asset(I), generator_outputs(I), view(I))))))).
evidence := universal.
```

### INV-EDIT-009 — Bake preserves the effective result

- **Statement:** A successful `bake.node`, `bake.instance` or `bake.layer` leaves `EffectiveHash` of every affected asset unchanged. A successful `conflict.bake` leaves `EffectiveHash` equal to its forced baseline (bake.md §5, ADR-0514), which differs from the hash before the command only by the materialized parked offset. A `bake.raster_detach` leaves the composed pixels of the detached frame unchanged.
- **Verification:** property

```formal
statement := all(B, edit.successful_bake,
        all(A, edit.asset_id, (holds(array.any(edit.affected_assets(B), Same(A))) => holds(edit.effective_hash_after(B, A) == edit.effective_hash_before(B, A)))))
    & all(B, edit.successful_conflict_bake,
        holds(edit.effective_hash_after_conflict_bake(B) == edit.forced_baseline(B) and edit.hash_difference_is_only_parked_offset(B)))
    & all(B, edit.successful_raster_detach,
        holds(edit.composed_pixels_of_detached_frame_after(B) == edit.composed_pixels_of_detached_frame_before(B))).
evidence := [universal, universal, universal].
```

### INV-EDIT-010 — Overrides never write the stored tree

- **Statement:** No `override.*`, `conflict.*` command and no reconciliation changes `Asset::nodes`. Only `bake.*` (bake.md) and DATA commands change the stored tree.
- **Verification:** static-analysis

```formal
statement := all(C, edit.command_or_reconciliation,
        (holds(edit.is_override_command(C) or edit.is_conflict_command(C) or edit.is_reconciliation(C)) => holds((\+ edit.changes_asset_nodes(C))))
        & (holds(edit.changes_asset_nodes(C)) => holds(edit.is_bake_command(C) or edit.is_data_command(C)))).
evidence := static("the commands of the EDIT and DATA tables and the reconciliation step").
```

### INV-EDIT-011 — Surface anchor and payload corner agree

- **Statement:** For every Surface payload, `SurfaceRegionEdit::rect.u0` and `rect.v0` equal the `u` and `v` of the entry's anchor. The part is not repeated in the payload; the anchor is its only source (model.md §4, ADR-0512 §3, DEF-EDIT-R1-030). Every command that writes an anchor or a Surface payload checks it.
- **Verification:** property

```formal
statement := all(P, edit.surface_payload,
        holds(edit.rect_u0(P) == edit.anchor_u(edit.entry_anchor_of(P)) and edit.rect_v0(P) == edit.anchor_v(edit.entry_anchor_of(P))))
    & all(C, edit.command, holds(edit.writes_anchor_or_surface_payload(C)) => holds(edit.checks_corner_equals_anchor(C))).
evidence := [universal, exhaustive].
```

## Requirements

### REQ-EDIT-001 — Override layers are document-level, ordered and host-bound

- **Statement:** A document holds an ordered map of override layers (`Document::overrides`). Each layer has one fixed host, a name, an enabled flag and an ordered entry map. Layers are created, renamed, enabled, disabled and deleted by `override.*` commands only. A layer name is user-typed text: the fields `OverrideLayer::name`, `OverrideLayerName` (its tuple field `0`) and `LayerSummary::name` carry the attribute `#[user_authored]` in their type definitions (data-model/annotations.md section 1), so the generated registry lists them under `user_authored`.
- **Priority:** must

#### AC-EDIT-001.1 — Host kinds

- **Criterion:** For each of the three host kinds, `override.layer_create` with an existing host returns `LayerCreated`; with an absent host it returns `err:override.target_not_found`, in 100% of 300 generated cases (100 per kind).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(H, edit.host_kind, all(C, edit.layer_create_case,
        (holds(edit.host_exists(C)) => holds(cmd:override.layer_create(C) == LayerCreated()))
        & (holds((\+ edit.host_exists(C))) => holds(cmd:override.layer_create(C) == Err("override.target_not_found"))))).
evidence := sampled_each(gen.LayerCreateCaseOfHostKind, 100).
```

#### AC-EDIT-001.2 — Disabled layers contribute nothing

- **Criterion:** For 1,000 generated documents, the effective asset with a layer disabled equals the effective asset of the same document with the layer deleted, in hash, in 100% of cases; the layer's entries and conflicts are still present.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.document_and_layer,
        holds(edit.effective_hash_of(edit.disable_layer(document(P), layer(P))) == edit.effective_hash_of(edit.delete_layer(document(P), layer(P)))
              and edit.layer_entries(edit.disable_layer(document(P), layer(P)), layer(P)) == edit.layer_entries(document(P), layer(P))
              and edit.layer_conflicts(edit.disable_layer(document(P), layer(P)), layer(P)) == edit.layer_conflicts(document(P), layer(P)))).
evidence := sampled(gen.DocumentAndLayer, 1000).
```

#### AC-EDIT-001.4 — Disabled pixel layers contribute no pixels

- **Criterion:** For 1,000 generated documents with pixel entries on a disabled layer, every render of every binding frame equals the render of the same document with that layer deleted, byte for byte, in 100% of frames; the layer keeps its entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.document_with_disabled_pixel_layer,
        all(F, edit.binding_frame, (holds(array.any(edit.binding_frames(document(P)), Same(F))) =>
            holds(edit.render_bytes(document(P), F) == edit.render_bytes(edit.delete_layer(document(P), layer(P)), F))))
        & holds(edit.layer_entries(document(P), layer(P)) == edit.layer_entries_before(P))).
evidence := sampled(gen.DocumentWithDisabledPixelLayer, 1000).
```

#### AC-EDIT-001.3 — Layer count limit

- **Criterion:** The 256th layer of a document is accepted and the 257th is refused with `err:override.limit_exceeded` (`limit` = `layers`) and the document is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(edit.add_layer_as_nth(256) == Ok()
              and edit.add_layer_as_nth(257) == Err("override.limit_exceeded")
              and edit.refusal_limit_field(edit.add_layer_as_nth(257)) == "layers"
              and edit.document_unchanged_by(edit.add_layer_as_nth(257))).
evidence := concrete.
```

### REQ-EDIT-002 — Edits are anchored in one of five edit spaces by identity, never by position

- **Statement:** Every entry has exactly one `EditAnchor` in the space it was made in (pixel, surface, bone-local, object, world). An anchor stores identifiers and surface parameters, never a position.
- **Priority:** must

#### AC-EDIT-002.1 — Canonical anchor round trip

- **Criterion:** For 10,000 generated anchors, canonical encode then decode gives an equal anchor, and encoding the decoded value gives identical bytes, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_anchors(10000)].
forward := [canonical_encode].
backward := [canonical_decode].
expect := [decoded_equals_original == true, re_encoded_bytes_identical == true].
samples := 10000.
```

#### AC-EDIT-002.2 — No positional field

- **Criterion:** The type `EditAnchor` and every variant contain no field of type `Vec2`, `Vec3`, `Transform` or `Affine3`; the check passes on the definitions of model.md §5.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, edit_anchor_field,
        holds(field_type(F) \== Vec2() and field_type(F) \== Vec3() and field_type(F) \== Transform() and field_type(F) \== Affine3())).
evidence := static("definitions of model.md section 5").
```

#### AC-EDIT-002.3 — Surface parameters are validated

- **Criterion:** A surface anchor with `u` or `v` outside `[0, 1]`, or not finite, is refused with `err:override.surface_invalid` in 100% of 10,000 generated cases; `-0.0` is stored as `+0.0`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, edit.surface_anchor,
        holds(edit.u(A) < 0.0 or edit.u(A) > 1.0 or edit.v(A) < 0.0 or edit.v(A) > 1.0 or (\+ f64.finite(edit.u(A))) or (\+ f64.finite(edit.v(A))))
        => holds(edit.set_anchor(A) == Err("override.surface_invalid")))
    & holds(edit.sign_bit_of_stored_u(edit.set_anchor_from_u(-0.0)) == false).
evidence := [sampled(gen.SurfaceAnchor, 10000), concrete].
```

### REQ-EDIT-003 — Anchor and payload compatibility is enforced

- **Statement:** Only the payload and anchor pairs of model.md §6.2 are accepted, and each host kind accepts only its own spaces.
- **Priority:** must

#### AC-EDIT-003.1 — Compatibility table is exact

- **Criterion:** For all 4 payload kinds, 5 spaces and 3 host kinds (60 combinations), `entry_add` accepts exactly the combinations of model.md §6.2 (before the other gates) and returns `err:override.anchor_incompatible` for the rest, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, edit.payload_kind, all(S, edit.space_kind, all(H, edit.host_kind,
        (holds(edit.model_6_2_allows(P, S, H)) => holds(edit.entry_add_result_before_other_gates(P, S, H) == Ok()))
        & (holds((\+ edit.model_6_2_allows(P, S, H))) => holds(edit.entry_add_result_before_other_gates(P, S, H) == Err("override.anchor_incompatible")))))).
evidence := exhaustive.
```

#### AC-EDIT-003.2 — Pixel payloads go through pixel_paint only

- **Criterion:** `entry_add` with a Pixel payload returns `err:override.anchor_incompatible` in 100% of 1,000 generated inputs; `pixel_paint` accepts them.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, edit.pixel_payload_input,
        holds(cmd:override.entry_add(I) == Err("override.anchor_incompatible")) & holds(cmd:override.pixel_paint(I) == Ok())).
evidence := sampled(gen.PixelPayloadInput, 1000).
```

### REQ-EDIT-004 — Precedence is a total order of tiers, with last-writer-wins inside a tier

- **Statement:** For each attribute, the value is the one set by the highest tier that sets it (precedence.md §1): generator output (0), parameter overrides (1, SYN), geometry and transform (2), surface (3), pixel (4). Within a tier, layers and entries apply in key order.
- **Priority:** must

#### AC-EDIT-004.1 — Tier dominance

- **Criterion:** For 10,000 generated cases with random values set at every tier for one attribute, the observed value equals the value of the highest set tier, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, edit.attribute_with_tier_values,
        holds(edit.observed_value(A) == edit.value_of_highest_set_tier(A))).
evidence := sampled(gen.AttributeWithTierValues, 10000).
```

#### AC-EDIT-004.2 — Key-order application within a tier

- **Criterion:** For 5,000 generated pairs of overlapping surface regions in one part, the attribute at each sample equals the value of the entry with the larger key among those containing the sample, in 100% of samples.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.overlapping_surface_region_pair, all(X, edit.sample_point,
        holds(edit.attribute_at(P, X) == edit.value_of_larger_key_containing(P, X)))).
evidence := sampled(gen.OverlappingSurfaceRegionPair, 5000).
```

#### AC-EDIT-004.3 — Trace agrees with composition

- **Criterion:** For 1,000 generated documents, the `override.effective_trace` line naming the winning tier of each attribute matches the value found by `effective_asset`, in 100% of attributes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.override_document, all(A, edit.attribute,
        (holds(array.any(edit.attributes_of(D), Same(A))) => holds(edit.trace_winning_tier_value(D, A) == edit.effective_asset_value(D, A))))).
evidence := sampled(gen.OverrideDocument, 1000).
```

### REQ-EDIT-005 — Effective composition is deterministic and reproducible

- **Statement:** `effective_asset` is a pure function (precedence.md §3.3). Its result, and therefore `EffectiveHash`, is identical for identical inputs on every supported platform and thread count.
- **Priority:** must

#### AC-EDIT-005.1 — Thread and run independence

- **Criterion:** For 200 generated documents, the `EffectiveHash` computed 10 times on 1 thread and 10 times on 4 threads is identical in all 4,000 runs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.override_document,
        holds(array.len(array.dedup(array.concat(edit.effective_hash_runs(D, 1, 10), edit.effective_hash_runs(D, 4, 10)))) == 1
              and array.len(array.concat(edit.effective_hash_runs(D, 1, 10), edit.effective_hash_runs(D, 4, 10))) == 20)).
evidence := sampled(gen.OverrideDocument, 200).
```

#### AC-EDIT-005.2 — Construction-order independence

- **Criterion:** For 1,000 generated documents, rebuilding the same document with its entries inserted in a random order gives the same `EffectiveHash`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.document_and_insertion_order,
        holds(edit.effective_hash_of(edit.rebuild_in_order(document(P), insertion_order(P))) == edit.effective_hash_of(document(P)))).
evidence := sampled(gen.DocumentAndInsertionOrder, 1000).
```

#### AC-EDIT-005.3 — Cross-platform equality

- **Criterion:** The reference documents of the conformance suite produce identical `EffectiveHash` values on native x86-64, native aarch64 and wasm32, in 100% of 50 vectors.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [reference_documents_of_conformance_suite(50)].
reference := native_build.
expect := [effective_hash_identical_across_targets == true].
tolerance := exact.
```

### REQ-EDIT-006 — Geometry offsets are smooth displacement fields anchored to surface points

- **Statement:** A geometry offset displaces mesh vertices within its radius by `w(d/r) * delta`, where `w` is the `Falloff` of model.md §4 and `d` is the object-space distance to the centre point. Vertex count and topology are unchanged.
- **Priority:** must

#### AC-EDIT-006.1 — Falloff values

- **Criterion:** For `Smooth`, `w(0) = 1`, `w(0.5) = 0.5`, `w(1) = 0` exactly; for `Linear`, `w(0.25) = 0.75` exactly; for 10,000 values of `t` in `[0, 1]` the computed weight equals `1 - (3t^2 - 2t^3)` (or `1 - t`) within `1e-12`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(edit.weight(Smooth(), 0.0) == 1.0 and edit.weight(Smooth(), 0.5) == 0.5 and edit.weight(Smooth(), 1.0) == 0.0
              and edit.weight(Linear(), 0.25) == 0.75)
    & all(T, f64,
        holds(0.0 =< T and T =< 1.0)
        => holds(f64.abs(edit.weight(Smooth(), T) - (1.0 - (3.0 * T * T - 2.0 * T * T * T))) =< 1.0e-12
                 and f64.abs(edit.weight(Linear(), T) - (1.0 - T)) =< 1.0e-12)).
evidence := [concrete, sampled(gen.UnitInterval, 10000)].
```

#### AC-EDIT-006.2 — Outside radius is untouched

- **Criterion:** For 1,000 generated meshes and offsets, every vertex at distance `d >= r` from the centre is bit-identical before and after, in 100% of vertices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.mesh_and_offset,
        all(V, edit.vertex, (holds(array.any(edit.vertices(mesh(P)), Same(V)) and edit.distance_from_centre(P, V) >= edit.radius(P)) =>
            holds(edit.vertex_bits_after(P, V) == edit.vertex_bits_before(P, V))))).
evidence := sampled(gen.MeshAndOffset, 1000).
```

#### AC-EDIT-006.3 — Topology is unchanged

- **Criterion:** After any sequence of geometry offsets, vertex count, triangle list and part ids equal those before, in 100% of 1,000 generated sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.geometry_offset_sequence,
        holds(edit.vertex_count(S) == edit.vertex_count_before(S) and edit.triangle_list(S) == edit.triangle_list_before(S) and edit.part_ids(S) == edit.part_ids_before(S))).
evidence := sampled(gen.GeometryOffsetSequence, 1000).
```

#### AC-EDIT-006.4 — Per-node limit

- **Criterion:** The 257th active geometry entry on one node is refused with `err:override.limit_exceeded` (`limit` = `geometry_per_node`) and the document is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(edit.add_active_geometry_entry_as_nth_on_node(257) == Err("override.limit_exceeded")
              and edit.refusal_limit_field(edit.add_active_geometry_entry_as_nth_on_node(257)) == "geometry_per_node"
              and edit.document_unchanged_by(edit.add_active_geometry_entry_as_nth_on_node(257))).
evidence := concrete.
```

#### AC-EDIT-006.5 — A centre that cannot be evaluated is refused at entry_add

- **Criterion:** For 1,000 generated meshes and `(part, u, v)` anchors with an existing part and a coordinate covered by no triangle of the part, `cmd:override.entry_add` with a Geometry payload returns `err:override.surface_invalid` with `reason` = `centre_not_covered`, creates no entry and no conflict, and leaves the document unchanged, in 100% of cases; for every covered coordinate the entry is created Active with no conflict. A regeneration that makes the centre of an existing Active entry unevaluable parks it with `PartRemoved` (part absent) or `NoGeometry` (otherwise), and `effective_asset` returns no `OverrideAnchorUnresolved` for any state reached by commands.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, edit.mesh_and_uncovered_anchor,
        holds(cmd:override.entry_add(M) == Err("override.surface_invalid") and edit.refusal_reason(cmd:override.entry_add(M)) == "centre_not_covered"
              and edit.entries_created(M) == 0 and edit.conflicts_created(M) == 0 and edit.document_unchanged_by(cmd:override.entry_add(M))))
    & all(M, edit.mesh_and_covered_anchor,
        holds(edit.created_entry_state(M) == Active() and edit.created_entry_conflict_count(M) == 0))
    & all(E, edit.active_entry_with_regeneration,
        (holds(edit.regeneration_makes_centre_unevaluable(E) and edit.part_absent_after(E)) => holds(edit.parked_kind_after(E) == PartRemoved()))
        & (holds(edit.regeneration_makes_centre_unevaluable(E) and (\+ edit.part_absent_after(E))) => holds(edit.parked_kind_after(E) == NoGeometry())))
    & all(S, edit.state_reached_by_commands, holds((\+ edit.effective_asset_returns_anchor_unresolved(S)))).
evidence := [sampled(gen.MeshAndUncoveredAnchor, 1000), universal, universal, universal].
```

### REQ-EDIT-007 — Transform overrides compose rigidly with scale in their own frame

- **Statement:** A transform delta `D = T(t) R(q) S(s)` composes into the node's transform in the frame defined by its anchor: object frame (right-multiplied), bone-local (rest frame of the bone), world (left-multiplied on the placement).
- **Priority:** must

#### AC-EDIT-007.1 — Composition formula

- **Criterion:** For 10,000 generated transforms and deltas, the composed `Affine3` (the node transform after `∘ Affine3::from_transform(D)`) equals GEO's `Affine3` composition of the same operands within `1e-12` absolute on every matrix element and translation element.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(T, edit.transform_and_delta,
        all(I, edit.affine3_element,
            holds(f64.abs(edit.element(edit.composed_affine3(T), I) - edit.element(geo.affine3_compose(edit.node_affine3(T), geo.affine3_from_transform(delta(T))), I)) =< 1.0e-12))).
evidence := sampled(gen.TransformAndDelta, 10000).
```

#### AC-EDIT-007.2 — Validation

- **Criterion:** A delta whose quaternion has `abs(norm - 1) > 1e-12` (norm as in model.md §6.1), a scale component with `s < MIN_SCALE` (1e-8) or `s > SCALE_DELTA_MAX`, a scale component below zero, or a non-finite component is refused with `err:override.transform_invalid` in 100% of 10,000 generated invalid deltas, with the `reason` named in model.md §6.1 (ADR-0513).
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.delta,
        holds(f64.abs(edit.quat_norm(D) - 1.0) > 1.0e-12 or edit.min_scale(D) < 1.0e-8 or edit.max_scale(D) > limit.edit_scale_delta_max or edit.min_scale(D) < 0.0 or (\+ edit.all_components_finite(D)))
        => holds(edit.validate_delta(D) == Err("override.transform_invalid") and edit.refusal_reason(edit.validate_delta(D)) == edit.reason_of_model_6_1(D))).
evidence := sampled(gen.Delta, 10000).
```

#### AC-EDIT-007.4 — Bone side

- **Criterion:** For 10,000 generated rest transforms and sequences of 0 to 8 bone-local deltas, `compose_bone_rest` (precedence.md §3.5) equals the left fold `rest ∘ F(D1) ∘ ... ∘ F(Dn)` of GEO's `Affine3` composition within `1e-12` on every element, and equals `rest` bit for bit for the empty sequence.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(S, edit.rest_and_bone_deltas,
        (holds(array.len(deltas(S)) =< 8) =>
            (all(I, edit.affine3_element,
                holds(f64.abs(edit.element(edit.compose_bone_rest(rest(S), deltas(S)), I) - edit.element(edit.left_fold_compose(rest(S), deltas(S)), I)) =< 1.0e-12))
             & (holds(array.len(deltas(S)) == 0) => holds(edit.bits(edit.compose_bone_rest(rest(S), deltas(S))) == edit.bits(rest(S))))))).
evidence := sampled(gen.RestAndBoneDeltas, 10000).
```

#### AC-EDIT-007.3 — World side

- **Criterion:** For 1,000 generated placements and world deltas, `compose_placement` (precedence.md §3.5) returns for the placement `F(Dn) ∘ ... ∘ F(D1) ∘ placement`, with each delta applied on the left, which for one delta is `D ∘ placement`, within `1e-12` on every element, and `placement` bit for bit for the empty sequence.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(S, edit.placement_and_world_deltas,
        all(I, edit.affine3_element,
            holds(f64.abs(edit.element(edit.compose_placement(placement(S), deltas(S)), I) - edit.element(edit.left_apply_fold(placement(S), deltas(S)), I)) =< 1.0e-12))
        & (holds(array.len(deltas(S)) == 0) => holds(edit.bits(edit.compose_placement(placement(S), deltas(S))) == edit.bits(placement(S))))).
evidence := sampled(gen.PlacementAndWorldDeltas, 1000).
```

### REQ-EDIT-008 — Surface attribute overrides are half-open rectangles in surface parameter space

- **Statement:** A surface override sets an attribute (material, ramp step or shading bias) for every sample `(u, v)` of a part with `u0 <= u < u1` and `v0 <= v < v1`. Rectangles never wrap.
- **Priority:** must

#### AC-EDIT-008.1 — Half-open containment

- **Criterion:** For 10,000 generated rectangles and samples including samples exactly on each boundary, containment matches `u0 <= u < u1 and v0 <= v < v1` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.rectangle_and_sample,
        holds(edit.contains(C) == (edit.u0(C) =< edit.sample_u(C) and edit.sample_u(C) < edit.u1(C) and edit.v0(C) =< edit.sample_v(C) and edit.sample_v(C) < edit.v1(C)))).
evidence := sampled(gen.RectangleAndSample, 10000).
```

#### AC-EDIT-008.2 — Validation of rectangles

- **Criterion:** A rectangle with `u1 > 1`, `v1 > 1`, `u1 - u0 < 1e-6`, `v1 - v0 < 1e-6`, `u0 < 0`, `v0 < 0`, or a non-finite value is refused with `err:override.surface_invalid` in 100% of 10,000 generated invalid rectangles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.surface_rectangle,
        holds(edit.u1(R) > 1.0 or edit.v1(R) > 1.0 or edit.u1(R) - edit.u0(R) < 1.0e-6 or edit.v1(R) - edit.v0(R) < 1.0e-6 or edit.u0(R) < 0.0 or edit.v0(R) < 0.0
              or (\+ f64.finite(edit.u0(R))) or (\+ f64.finite(edit.v0(R))) or (\+ f64.finite(edit.u1(R))) or (\+ f64.finite(edit.v1(R))))
        => holds(edit.set_rectangle(R) == Err("override.surface_invalid"))).
evidence := sampled(gen.SurfaceRectangle, 10000).
```

#### AC-EDIT-008.3 — Shading bias range

- **Criterion:** `SurfaceAttr::ShadingBias(b)` with `abs(b) > 2` is refused with `err:override.surface_invalid` (`reason` = `shading_bias_out_of_range`) in 100% of cases for `b` in `-128..=127`, and is stored unchanged for `b` in `-2..=2`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, i8,
        (holds(B > 2 or B < -2) => holds(edit.set_shading_bias(B) == Err("override.surface_invalid") and edit.refusal_reason(edit.set_shading_bias(B)) == "shading_bias_out_of_range"))
        & (holds(B =< 2 and B >= -2) => holds(edit.stored_shading_bias(B) == B))).
evidence := exhaustive.
```

#### AC-EDIT-008.4 — Shading bias band function

- **Criterion:** For every `base` in `0..band_count`, every `bias` in `-2..=2` and every `band_count` in `1..=16`, `shaded_band(base, bias, band_count)` equals `min(max(base + bias, 0), band_count - 1)` in 100% of the 680 cases (5 biases, and for each `band_count` every `base` in `0..band_count`, summed over `band_count` in `1..=16`), and the result is below `band_count`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, u8, all(B, u8, all(D, i8,
        (holds(N >= 1 and N =< 16 and B < N and D >= -2 and D =< 2) =>
            holds(edit.shaded_band(B, D, N) == int.min(int.max(B + D, 0), N - 1) and edit.shaded_band(B, D, N) < N))))).
evidence := exhaustive.
```

### REQ-EDIT-009 — Pixel edits are coverage-masked replacements specific to one view and frame

- **Statement:** A pixel edit replaces rendered pixels under its coverage mask for one binding frame, in the binding's view. It records the view hash it was painted in and applies only while that view hash is current.
- **Priority:** must

#### AC-EDIT-009.1 — Merge semantics

- **Criterion:** For 2,000 generated pairs of patches painted into one (binding, frame), the merged entry's pixel at each covered position equals the value of the later patch, and uncovered positions keep the earlier value, in 100% of positions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, edit.patch_pair_for_binding_frame,
        all(X, edit.position, (holds(array.any(edit.covered_positions(P), Same(X))) => holds(edit.merged_value(P, X) == edit.later_patch_value(P, X)))
            & ((holds(array.any(edit.positions_of(P), Same(X)) and (\+ array.any(edit.covered_positions(P), Same(X)))) => holds(edit.merged_value(P, X) == edit.earlier_value(P, X)))))).
evidence := sampled(gen.PatchPairForBindingFrame, 2000).
```

#### AC-EDIT-009.2 — Overlay is exact integer work

- **Criterion:** For 1,000 generated renders and patches, the overlay result equals the reference per-pixel replacement, bit for bit, in 100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, edit.render_and_patch,
        all(X, edit.pixel, (holds(array.any(edit.pixels_of(R), Same(X))) => holds(edit.overlay_bits(R, X) == edit.reference_replacement_bits(R, X))))).
evidence := sampled(gen.RenderAndPatch, 1000).
```

#### AC-EDIT-009.3 — View mismatch refuses painting

- **Criterion:** `pixel_paint` into a pixel entry parked with `ViewChanged` is refused with `err:override.pixel_view_mismatch`, and into a pixel entry parked with any other kind with `err:override.pixel_entry_parked`, in 100% of 500 generated cases; the entry is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, edit.pixel_entry_parked,
        (holds(edit.park_kind(E) == ViewChanged()) => holds(cmd:override.pixel_paint(E) == Err("override.pixel_view_mismatch")))
        & (holds(edit.park_kind(E) \== ViewChanged()) => holds(cmd:override.pixel_paint(E) == Err("override.pixel_entry_parked")))
        & holds(edit.entry_unchanged(E))).
evidence := sampled(gen.PixelEntryParked, 500).
```

#### AC-EDIT-009.4 — Pixel painting does not recompute the effective tree

- **Criterion:** For 1,000 generated `pixel_paint` commands on documents with 16 assets each, the number of `effective_asset` evaluations performed by the transition is 0, and the number of entries re-resolved is the number of entries of that binding frame, in 100% of cases (reconciliation.md §1 step 4). The performance budget of a stroke is owned by PERF (`_interfaces.md`, Consumes PERF-1).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, edit.pixel_paint_command_with_16_assets,
        holds(edit.effective_asset_evaluations(C) == 0 and edit.entries_re_resolved(C) == edit.entries_of_binding_frame(C))).
evidence := sampled(gen.PixelPaintCommand, 1000).
```

#### AC-EDIT-009.5 — Clear hides the derived pixel

- **Criterion:** For 1,000 generated renders and `Clear` patches, every covered pixel of the composed output equals the transparent value of the sprite's colour mode, and every uncovered pixel equals the render without the entry, in 100% of pixels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, edit.render_and_clear_patch,
        all(X, edit.pixel, (holds(array.any(edit.covered_pixels(R), Same(X))) => holds(edit.composed_pixel(R, X) == edit.transparent_value_of_colour_mode(R)))
            & (holds(array.any(edit.pixels_of(R), Same(X)) and (\+ array.any(edit.covered_pixels(R), Same(X)))) => holds(edit.composed_pixel(R, X) == edit.render_without_entry(R, X))))).
evidence := sampled(gen.RenderAndClearPatch, 1000).
```

#### AC-EDIT-009.6 — Pixel frames lie in the frame range of the binding

- **Criterion:** For 1,000 generated bindings with `RenderBinding::frame_range` `[first, last]`, `pixel_paint` on a frame `f` with `first <= f <= last` is accepted, and on `f < first` or `f > last` (including a frame that exists in the sprite) is refused with `err:override.frame_out_of_range` carrying `first` and `last`, and the document is unchanged, in 100% of cases. `bake.raster_detach` applies the same gate.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, edit.binding_and_frame,
        (holds(edit.first(C) =< frame(C) and frame(C) =< edit.last(C)) => holds(cmd:override.pixel_paint(C) == Ok()))
        & (holds(frame(C) < edit.first(C) or frame(C) > edit.last(C)) =>
            holds(cmd:override.pixel_paint(C) == Err("override.frame_out_of_range") and edit.refusal_first(cmd:override.pixel_paint(C)) == edit.first(C)
                  and edit.refusal_last(cmd:override.pixel_paint(C)) == edit.last(C) and edit.document_unchanged_by(cmd:override.pixel_paint(C))
                  and cmd:bake.raster_detach(C) == Err("override.frame_out_of_range")))).
evidence := sampled(gen.BindingAndFrame, 1000).
```

#### AC-EDIT-009.7 — A frame range change parks and unparks pixel entries

- **Criterion:** For 1,000 generated bindings with Active pixel entries on frames inside `[first, last]`, narrowing `frame_range` so that a frame holding an entry is excluded parks exactly the entries of the excluded frames with `FrameRemoved` and leaves the others Active; widening the range back to include them lets reconciliation close the conflict and make the entry Active with its payload unchanged, in 100% of cases. A change of the sprite's frame count that leaves `frame_range` unchanged parks nothing (AC-EDIT-018.4).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, edit.binding_with_active_pixel_entries,
        all(E, edit.entry, (holds(array.any(edit.entries_of_binding(B), Same(E))) =>
            ((holds(edit.narrowing_excludes_entry_frame(B, E)) => holds(edit.state_after_narrowing(B, E) == Parked() and edit.park_kind_after_narrowing(B, E) == FrameRemoved()))
             & (holds((\+ edit.narrowing_excludes_entry_frame(B, E))) => holds(edit.state_after_narrowing(B, E) == Active()))
             & (holds(edit.narrowing_excludes_entry_frame(B, E)) => holds(edit.state_after_widening_back(B, E) == Active() and edit.conflict_closed_after_widening_back(B, E) and edit.payload_after_widening_back(B, E) == edit.payload_before(B, E)))))))
    & all(B, edit.binding_with_frame_count_change,
        holds(edit.frame_range_unchanged(B)) => holds(edit.parked_count_after(B) == 0)).
evidence := [sampled(gen.BindingWithActivePixelEntries, 1000), universal].
```

### REQ-EDIT-010 — Colours are stored as ramp steps or palette indices, and survive art direction changes

- **Statement:** Surface overrides reference ramp steps or materials, so they follow the palette of their ramp and never store a colour. Pixel overrides store values in the bound sprite's colour mode: palette indices for an Indexed sprite, which `remap_pixel_payloads` remaps when the palette is reordered (ADR-0504, ADR-0512 §4), and encoded RGBA or Grayscale values for those modes, which are sprite-owned and need no remap (ADR-0512 §1).
- **Priority:** must

#### AC-EDIT-010.1 — Ramp-relative colour

- **Criterion:** After a change of the palette entries of a ramp's steps, the rendered colour of every surface sample with `SurfaceAttr::Ramp` equals the new palette entry of that step, in 100% of 1,000 generated changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.ramp_palette_change,
        all(S, edit.surface_sample, (holds(array.any(edit.surface_samples(R), Same(S)) and edit.attr_kind(S) == Ramp()) =>
            holds(edit.rendered_colour(R, S) == edit.new_palette_entry_of_step(R, S))))).
evidence := sampled(gen.RampPaletteChange, 1000).
```

#### AC-EDIT-010.2 — Palette index remap of pixel payloads

- **Criterion:** After a palette reordering of sprite `S` with index map `M` (total over the palette size of `S`), `remap_pixel_payloads(document, S, M)` makes every pixel of every Pixel payload bound to `S` hold `M(old index)`, in 100% of 1,000 generated maps and payloads. In a document holding two Indexed sprites `S1` and `S2` with palettes of different order, reordering the palette of `S1` changes the payloads bound to `S1` and leaves every payload bound to `S2` bit-identical (parked payloads included), in 100% of 500 generated two-sprite documents. A map that is not total is refused with `err:override.palette_remap_invalid` in 100% of 500 generated cases, and the document is unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, edit.palette_reorder_with_map,
        all(P, edit.pixel_payload, (holds(array.any(edit.payloads_bound_to(R), Same(P))) =>
            all(I, edit.pixel_index, (holds(array.any(edit.pixel_indices(P), Same(I))) => holds(edit.index_after(R, P, I) == edit.map_value(R, edit.index_before(P, I))))))))
    & all(D, edit.two_sprite_document,
        all(P, edit.pixel_payload, (holds(array.any(edit.payloads_bound_to_s2_including_parked(D), Same(P))) =>
            holds(edit.payload_bits_after_reordering_s1(D, P) == edit.payload_bits_before(D, P)))))
    & all(M, edit.non_total_remap,
        holds(edit.remap_pixel_payloads(M) == Err("override.palette_remap_invalid") and edit.document_unchanged_by(edit.remap_pixel_payloads(M)))).
evidence := [sampled(gen.PaletteReorderWithMap, 1000), sampled(gen.TwoSpriteDocument, 500), sampled(gen.NonTotalRemap, 500)].
```

#### AC-EDIT-010.3 — No colour value in surface overrides

- **Criterion:** The types `SurfaceAttr`, `SurfaceRegionEdit` and the Surface variant of `OverridePayload` contain no field of colour type (`Rgba8`, `Gray8`, OKLab or linear colour types), and `PixelEdit::pixels` has the type `PixelBuffer` whose colour mode is that of the bound sprite.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, edit.surface_type, all(F, edit.colour_type, holds((\+ edit.has_field_of_type(T, F)))))
    & holds(edit.pixel_edit_pixels_type() == PixelBuffer() and edit.colour_mode_of_pixel_buffer_field() == edit.colour_mode_of_bound_sprite()).
evidence := [static("SurfaceAttr, SurfaceRegionEdit and the Surface variant of OverridePayload"), static("PixelEdit::pixels")].
```

#### AC-EDIT-010.4 — Remap applies to parked pixel payloads

- **Criterion:** After a palette reordering, the pixel payloads of Parked pixel entries are remapped too, in 100% of 500 generated documents with parked pixel entries; their state and conflicts are unchanged by the remap.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.document_with_parked_pixel_entries,
        all(E, edit.entry, (holds(array.any(edit.parked_pixel_entries(D), Same(E))) =>
            holds(edit.payload_remapped_after_reorder(D, E)
                  and edit.state_after_remap(D, E) == edit.state_before_remap(D, E)
                  and edit.conflicts_after_remap(D, E) == edit.conflicts_before_remap(D, E))))).
evidence := sampled(gen.DocumentWithParkedPixelEntries, 500).
```

#### AC-EDIT-010.5 — RGBA and Grayscale pixel payloads are not remapped

- **Criterion:** After a palette reordering, every pixel of every Pixel payload of an RGBA or Grayscale sprite is bit-identical to its value before the reordering, in 100% of 500 generated documents.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.document_with_rgba_or_grayscale_reorder,
        all(P, edit.pixel_payload, (holds(array.any(edit.pixel_payloads_of(D), Same(P))) => holds(edit.pixel_bits_after(D, P) == edit.pixel_bits_before(D, P))))).
evidence := sampled(gen.DocumentWithRgbaOrGrayscaleReorder, 500).
```

#### AC-EDIT-010.6 — Ramp steps are not copied into overrides

- **Criterion:** For 1,000 generated `SurfaceAttr::Ramp` entries, the canonical encoding of the entry contains the ramp identifier and the step index and no colour value, and changes of the ramp's palette entries leave the encoding unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, edit.surface_ramp_entry,
        holds(array.any(edit.encoding_fields(E), Same("ramp_id")) and array.any(edit.encoding_fields(E), Same("step_index")) and (\+ edit.encoding_contains_colour_value(E)))
        & all(C, edit.ramp_palette_change, holds(edit.encoding_after(E, C) == edit.encoding_before(E)))).
evidence := sampled(gen.SurfaceRampEntry, 1000).
```
