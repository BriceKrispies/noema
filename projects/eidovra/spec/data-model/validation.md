# Validation: invariants, reports and rule identifiers

Owner: DATA. Contract basis: `architecture/contracts.md` §4 (transitions never return an invalid state),
§6.4 (dangling references are validation errors), §10 rule 4 (no NaN or infinity). Crate:
`eidovra-data`.

Validation is one pure function family. It runs (a) on every command before the state is returned, (b) on
every decoded object (`serialization.md`), and (c) on demand through the `validate.*` queries
(`operations.md` §5). The same rule ids appear in every case, so a report from one path means the same
thing on another.

## 1. Report types

### type:ValidationReport — Result of one validation run

- **Owner:** DATA

```rust
/// Issues sorted by (rule, path) with `PathSegment` order, so that equal states give equal reports.
pub struct ValidationReport {
    pub issues: Vec<ValidationIssue>,
}

impl ValidationReport {
    /// True when no issue has severity `Error`. Warnings do not make a state invalid.
    pub fn is_valid(&self) -> bool;
}
```

### type:ValidationIssue — One violated rule

- **Owner:** DATA

```rust
pub struct ValidationIssue {
    /// `INV-DATA-NNN`, or the owner's rule id for issues an owner validator reports (§3).
    pub rule: RuleId,
    pub severity: IssueSeverity,
    /// Location of the fault, root first (ARCH `PathSegment`).
    pub path: Vec<PathSegment>,
    /// English, one sentence, no file-system path. It may quote a user-authored name (annotations.md).
    #[user_authored]
    pub message: String,
}
```

### type:IssueSeverity

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum IssueSeverity { Error, Warning }
```

### type:RuleId

- **Owner:** DATA

```rust
/// Matches `[A-Z]+(-[A-Z]+)*-[0-9]{3,}`. DATA rules use the prefix `INV-DATA-`.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RuleId(SmolStr);
```

## 2. Invariants

Every invariant is checked by the validator named in its `Verification`. An invariant that is not
satisfied produces one `ValidationIssue` per violation with the stated rule id. `INV-DATA-002` is defined
in `prefixes.md`.

### INV-DATA-001 — Id layout

- **Statement:** Every `Id<T>` in state or on the wire has bit 127 equal to its origin. An authored id has a replica in `1 ..= REPLICA_MAX`, with one exception: an `Id<Generator>` may have replica `0` and a counter in `1 ..= NATIVE_ID_COUNTER_MAX` (the built-in namespace, identity.md §1.2). The one further exception is the evaluation instance, an `Id<GeneratorInstance>` with replica `0` and counter `0` (identity.md §1.2); a `GeneratorInstance` entity whose id is that value is reported under this rule. A derived id has no replica. A 16-byte value violating this is never decoded to an `Id`.
- **Verification:** exhaustive

```formal
statement := all(I, id(any),
        holds((id.bit127(I) == 1) == (id.origin(I) == Derived()))
        & (holds(id.origin(I) == Derived()) => holds(id.replica(I) == None()))
        & (holds(id.origin(I) == Authored() and id.replica_field(I) \== 0) => holds(1 =< id.replica_field(I) and id.replica_field(I) =< 9223372036854775807))
        & (holds(id.origin(I) == Authored() and id.replica_field(I) == 0)
            => holds((id.prefix_of(I) == "gen" and 1 =< id.counter_value(I) and id.counter_value(I) =< 14)
                     or (id.prefix_of(I) == "gin" and id.counter_value(I) == 0))))
    & all(T, id_type, all(B, bytes16,
        (holds((\+ id.accepts_pattern(T, B))) => holds(id.decode_as(T, B) == Err("validate.decode_failed"))))).
evidence := [universal, universal].
```

### INV-DATA-003 — Canonical text form

- **Statement:** Text ids have exactly the prefix `T::PREFIX`, a 26-character body in the Crockford alphabet, uppercase on output, and a first body character in `0..=7`. Parsing accepts lowercase input but output is canonical; `parse(to_text(x)) == x` for every id.
- **Verification:** exhaustive

```formal
statement := all(I, id(any),
        holds(id.parse(id.to_text(I)) == Ok(I) and id.parse(str.lower(id.to_text(I))) == Ok(I)
              and str.byte_len(id.body_text(I)) == 26 and str.to_upper(id.body_text(I)) == id.body_text(I)
              and str.within_alphabet(id.body_text(I), id.alphabet)
              and id.first_body_value(I) >= 0 and id.first_body_value(I) =< 7)).
evidence := universal.
```

### INV-DATA-004 — Tree shape of every asset

- **Statement:** For the stored tree and for every effective tree of an asset: `root` is a key of `nodes`; each key equals its node's `id`; every `children` entry is a key of `nodes`; no id appears in two `children` lists or twice in one; every non-root node has exactly one parent; the root has none; the graph has no cycle; and the set of nodes reachable from the root equals the key set of `nodes`.
- **Verification:** property

```formal
statement := all(T, asset_tree,
        holds(map.has(tree.nodes(T), tree.root(T)) and tree.node_keys_match_ids(T) and tree.children_are_keys(T)
              and tree.no_id_repeated_in_children(T) and tree.non_root_has_one_parent(T) and tree.root_has_no_parent(T)
              and (\+ tree.has_cycle(T)) and array.as_set(tree.reachable_from_root(T)) == array.as_set(map.keys(tree.nodes(T))))).
evidence := universal.
```

### INV-DATA-005 — Structural limits

- **Statement:** An asset has at most `MAX_NODES_PER_ASSET` nodes; every node has at most `MAX_CHILDREN_PER_NODE` children; the depth of every node is at most `MAX_TREE_DEPTH`; a document has at most `MAX_ASSETS_PER_DOCUMENT` assets.
- **Verification:** unit

```formal
statement := all(A, asset, holds(map.size(nodes(A)) =< limit.data_nodes_per_asset_max and tree.max_children(A) =< limit.data_children_per_node_max and tree.max_depth(A) =< limit.data_tree_depth_max))
    & all(D, document, holds(map.size(assets(D)) =< limit.data_assets_per_document_max)).
evidence := [universal, universal].
```

### INV-DATA-006 — Name grammar

- **Statement:** Every `ProjectName`, `DocumentName`, `AssetName` and `NodeName` satisfies the grammar of `project-document.md` §4, and `DocumentMetadata::description` is NFC, at most `MAX_DOC_DESCRIPTION_BYTES` bytes, with no control character other than U+000A.
- **Verification:** exhaustive

```formal
statement := all(N, project_name, holds(project_name.valid(N)))
    & all(N, document_name, holds(document_name.valid(N)))
    & all(N, asset_name, holds(asset_name.valid(N)))
    & all(N, node_name, holds(node_name.valid(N)))
    & all(M, document_metadata, holds(str.is_nfc(description(M)) and str.byte_len(description(M)) =< limit.data_doc_description_bytes_max and (\+ str.has_control(description(M))))).
evidence := [universal, universal, universal, universal, universal].
```

### INV-DATA-007 — Provenance of every node

- **Statement:** Every node has exactly one `Provenance` component. A stored node's provenance is `Authored` or `Baked`. In the effective tree, a node with origin `Derived` has provenance `Generated` or `Baked`, and a node with provenance `Generated` or `Baked` has origin `Derived`.
- **Verification:** property

```formal
statement := all(N, node, holds(node.provenance_count(N) == 1))
    & all(N, stored_node, holds(node.provenance_kind(N) == Authored() or node.provenance_kind(N) == Baked()))
    & all(N, effective_node, holds(id.origin(node.id(N)) == Derived()) => holds(node.provenance_kind(N) == Generated() or node.provenance_kind(N) == Baked()))
    & all(N, effective_node, holds(node.provenance_kind(N) == Generated() or node.provenance_kind(N) == Baked()) => holds(id.origin(node.id(N)) == Derived())).
evidence := [universal, universal, universal, universal].
```

### INV-DATA-008 — Transform validity

- **Statement:** Every node transform (`NodeTransform`, asset-node.md) is valid for its variant. A `Trs` transform has finite components, every scale component satisfies `MIN_SCALE <= |s| <= MAX_SCALE`, every translation component satisfies `|t| <= MAX_TRANSLATION_M`, and the rotation satisfies the unit-quaternion tolerance (`| |q| - 1 | <= GEO_EPS_UNIT` = 1e-12, `geometry/tolerances.md`). An `Affine` transform has finite entries, every translation component satisfies `|t| <= MAX_TRANSLATION_M`, and `|det(m)| > GEO_EPS_DET` (ADR-0215). These are GEO's limits (ADR-0213; limits.md §1). A violation of an `Affine` value is reported with reason `affine_singular` when only the determinant fails.
- **Verification:** exhaustive

```formal
statement := all(T, node_transform,
        (holds(node_transform.is_trs(T)) => (all(S, f64, holds(array.any(trs.scale_components(T), Same(S))) => holds(limit.data_scale_min =< f64.abs(S) and f64.abs(S) =< limit.data_scale_max))
            & all(S, f64, holds(array.any(trs.translation_components(T), Same(S))) => holds(f64.abs(S) =< limit.data_translation_max))
            & holds(trs.components_finite(T) and f64.abs(trs.quat_norm(T) - 1.0) =< 1.0e-12)))
        & (holds(node_transform.is_affine(T)) => (all(S, f64, holds(array.any(affine.entries(T), Same(S))) => holds(f64.finite(S)))
            & all(S, f64, holds(array.any(affine.translation_components(T), Same(S))) => holds(f64.abs(S) =< limit.data_translation_max))
            & holds(f64.abs(affine.det(T)) > limit.geo_eps_det)))
        & (holds(node_transform.is_affine(T) and f64.abs(affine.det(T)) =< limit.geo_eps_det
                 and array.all(affine.entries(T), f64.finite) and array.all(affine.translation_components(T), affine.translation_in_range))
            => holds(validation.reason(T) == "affine_singular"))).
evidence := universal.
```

### INV-DATA-009 — Semantic component shape

- **Statement:** If a node has a `Semantic` component it holds at least one and at most `MAX_TAGS_PER_NODE` tags, each passing `SemanticTag::new`, and no tag occurs twice in one set (a duplicate tag in a payload is this rule's violation, DEF-DATA-R7-139). A node with an empty tag set has no `Semantic` component.
- **Verification:** unit

```formal
statement := all(N, node, holds(node.has_semantic(N)) => holds(array.len(node.semantic_tags(N)) >= 1 and array.len(node.semantic_tags(N)) =< limit.data_tags_per_node_max and array.is_distinct(node.semantic_tags(N)) and array.all(node.semantic_tags(N), semantic_tag.accepts)))
    & all(N, node, holds(array.is_empty(node.semantic_tags(N))) => holds((\+ node.has_semantic(N)))).
evidence := [universal, universal].
```

### INV-DATA-010 — Map key matches component

- **Statement:** For every entry `(k, c)` of `Node::components`, `c.key() == k`.
- **Verification:** unit

```formal
statement := all(E, node_component_entry, holds(component.key(entry_value(E)) == entry_key(E))).
evidence := universal.
```

### INV-DATA-011 — Component variant and key bijection

- **Statement:** `Component::key` is a bijection from the 19 variants of `Component` onto the 19 variants of `ComponentKey`, with the declaration order of `components.md` §1 (19 variants: the 15 closed kinds of §2, `PhysicsDefaults`, `Modifiers`, `SpriteMesh` and `Slots`).
- **Verification:** unit

```formal
statement := holds(component.variant_count == 16 and component_key.variant_count == 16)
    & all(V, component_variant, holds(component_key.index(component.key(V)) == component.index(V)))
    & all(K, component_key_variant, holds(component.key(component_at(component_key.index(K))) == K)).
evidence := [concrete, exhaustive, exhaustive].
```

### INV-DATA-012 — Owner validators are applied

- **Statement:** For every component of every stored node, the owner's validator has run; each issue it reports appears in the report under the owner's rule id, with severity `Error` unless the owner states otherwise.
- **Verification:** integration

```test
kind := integration.
given := [stored_nodes_with_components(all), owner_validators(all)].
do := [qry:validate.document].
expect := [owner_validator_ran_for_every_component == true, owner_issue_in_report_under_owner_rule_id == true, owner_issue_severity == owner_stated_severity_or_error].
```

### INV-DATA-013 — Export profile ids are disjoint

- **Statement:** No `Id<ExportProfile>` is a key both of `Project::export_profiles` and of any `Document::export_profiles` of that project.
- **Verification:** unit

```formal
statement := all(P, project, holds(array.is_disjoint(map.keys(export_profiles(P)), document_export_profile_keys(P)))).
evidence := universal.
```

### INV-DATA-014 — Derived ids in stored state are baked nodes only

- **Statement:** A stored node whose id has origin `Derived` has provenance `Baked`. No stored node has provenance `Generated` or `Override`. Commands therefore cannot store generated content (contracts §3).
- **Verification:** property

```formal
statement := all(N, stored_node, holds(id.origin(node.id(N)) == Derived()) => holds(node.provenance_kind(N) == Baked()))
    & all(N, stored_node, holds((\+ (node.provenance_kind(N) == Generated() or node.provenance_kind(N) == Override())))).
evidence := [universal, universal].
```

### INV-DATA-015 — Reference fields resolve

- **Statement:** Every reference field of `references.md` §2 resolves to an existing entity in its stated scope, and its cardinality holds. Each violation is reported with the row id (R01 to R37, without the withdrawn rows R15 and R24) as the rule's detail and the code `err:validate.reference_dangling` when produced by a decoder or import. Scope lookups of a row whose scope is the project use the derived `AssetLocator` (project-document.md §1.3). Rows R19 and R20 (conflict anchors and override entries naming nodes) are not checked, and an override layer whose host asset, render binding or scene object is absent (an orphan layer) is valid and produces no issue from `validate.document` (ADR-0519, DEF-DATA-R7-870); host consistency of a layer is EDIT's rule INV-EDIT-001. An orphan layer never makes `is_valid()` false.
- **Verification:** property

```formal
statement := all(S, project_state, all(F, reference_field,
        holds(array.any(references.checked_fields(S), Same(F)))
        => holds(references.resolves_in_scope(S, F) and references.cardinality_holds(F))))
    & all(R, reference_row,
        holds(array.any(["R19", "R20"], Same(row_id(R))))
        => holds((\+ validate.checks_row(R))))
    & all(L, orphan_override_layer,
        holds(validation.issue_count(validation.document_report(document_of(L)), "INV-DATA-015") == 0
              and validation.is_valid(document_of(L)))).
evidence := [universal, universal, universal].
```

### INV-DATA-016 — Cross-component prerequisites

- **Statement:** A `Surface` component requires a `Geometry` component on the same node. A `Skin` component requires a `Geometry` component on the same node and a `Skeleton` component in the same asset. An asset has at most one `Skeleton` component across all its nodes. A `PhysicsDefaults` component is present only on the root node of an asset, and an asset has at most one.
- **Verification:** property

```formal
statement := all(N, node, holds(node.has_surface(N)) => holds(node.has_geometry(N)))
    & all(N, node, holds(node.has_skin(N)) => holds(node.has_geometry(N)))
    & all(A, asset, holds(asset.has_skin(A)) => holds(asset.skeleton_count(A) >= 1))
    & all(A, asset, holds(asset.skeleton_count(A) =< 1))
    & all(A, asset, holds(asset.physics_defaults_on_root_only(A) and asset.physics_defaults_count(A) =< 1)).
evidence := [universal, universal, universal, universal, universal].
```

### INV-DATA-017 — Baked lineage

- **Statement:** For a node with provenance `Baked { key, .. }`, the node id equals `Id::derived(&key)`, and `key.root` resolves in the same document: to a `GeneratorInstance` (R03) or to a `ScatterRule` (R36).
- **Verification:** property

```formal
statement := all(C, baked_node_case,
        holds(node.id(node(C)) == id.derived(baked_key(C)))
        & holds(derivation_root.resolves_in(root(baked_key(C)), document(C)) and derivation_root.is_generator_or_scatter(root(baked_key(C))))).
evidence := universal.
```

### INV-DATA-018 — Category tag placement

- **Statement:** An asset has at most one `category.*` tag in total, and that tag is on its root node.
- **Verification:** unit

```formal
statement := all(A, asset, holds(asset.category_tag_count(A) =< 1))
    & all(A, asset, holds(asset.category_tags_on_root(A))).
evidence := [universal, universal].
```

### INV-DATA-019 — Extension bounds and reserved names

- **Statement:** Every extension payload is at most `MAX_EXTENSION_PAYLOAD_BYTES` bytes; each node has at most `MAX_EXTENSIONS_PER_NODE` extension components; no extension schema name begins with `eidovra.`.
- **Verification:** unit

```formal
statement := all(E, extension, holds(array.length(extension.payload(E)) =< limit.data_extension_payload_max and (\+ str.starts_with(extension.schema(E), "eidovra."))))
    & all(N, node, holds(node.extension_count(N) =< limit.data_extensions_per_node_max)).
evidence := [universal, universal].
```

### INV-DATA-020 — Extension schema agrees with its key

- **Statement:** For every `ComponentKey::Extension(s)` entry, the stored `Extension::schema` equals `s`.
- **Verification:** unit

```formal
statement := all(E, node_component_entry, holds(component_key.is_extension(entry_key(E))) => holds(component.extension_schema(entry_value(E)) == component_key.extension_name(entry_key(E)))).
evidence := universal.
```

### INV-DATA-021 — Unknown extension schema is a warning

- **Statement:** An extension whose schema is not registered in the running build produces one `ValidationIssue` with severity `Warning` and rule `INV-DATA-021`. It never produces an error and never changes the payload.
- **Verification:** unit

```formal
statement := all(E, extension, holds((\+ registry.is_registered(extension.schema(E)))) => holds(validation.rule_issue_count(E, "INV-DATA-021") == 1 and validation.rule_issue_severity(E, "INV-DATA-021") == Warning() and validation.error_count(E) == 0 and extension.payload(validation.payload_after(E)) == extension.payload(E))).
evidence := universal.
```

### INV-DATA-022 — Document metadata order and kind

- **Statement:** `DocumentMetadata::created_at <= modified_at`, and `kind` is one of the ten `DocumentKind` variants.
- **Verification:** unit

```formal
statement := all(M, document_metadata, holds(created_at(M) =< modified_at(M)))
    & all(D, document, holds(array.contains(document_kind.variants, kind(D))))
    & holds(array.length(document_kind.variants) == 10).
evidence := [universal, universal, concrete].
```

### INV-DATA-023 — Render binding references and frames

- **Statement:** Every reference inside a render binding (its sprite, the asset, scene or clip named by its `RenderSource`) is in the same document (R13, R14, R16, R37). The binding's `FrameRange`, as REN defines it (inclusive), lies inside the frame count of the bound sprite (frame indices are 0-based: `first >= 0` and `last < frame_count`) and within `MAX_FRAMES_PER_BINDING` frames.
- **Verification:** property

```formal
statement := all(B, render_binding, all(R, binding_reference,
        holds(array.any(binding.references(B), Same(R)))
        => holds(binding.reference_document(R) == binding.document(B))))
    & all(B, render_binding,
        holds(0 =< first(frame_range(B)) and first(frame_range(B)) =< last(frame_range(B))
              and last(frame_range(B)) < binding.sprite_frame_count(B)
              and last(frame_range(B)) - first(frame_range(B)) + 1 =< limit.data_frames_per_binding_max)).
evidence := [universal, universal].
```

### INV-DATA-024 — Asset ids are unique within a project and the locator agrees with the state

- **Statement:** Within one project no `Id<Asset>` and no `Id<Scene>` is held by two documents. A cached `AssetLocator` whose key is the current `ContentHash` of its project equals `build_asset_locator(state, project)` exactly, with no extra and no missing entry in `assets` or `scenes` (project-document.md §1.3).
- **Verification:** property

```formal
statement := all(P, project, holds(array.is_distinct(project.asset_ids(P)) and array.is_distinct(project.scene_ids(P))))
    & all(C, locator_cache_case, holds(cached_key(C) == project_content_hash(C)) => holds(locator_cache(C) == build_asset_locator(state(C), project(C)))).
evidence := [universal, universal].
```

### INV-DATA-033 — Stored outgoing sets equal the derived sets

- **Statement:** For every document `D` of a project, the stored `outgoing` set of `D` (serialization.md §4.1) equals `{ H(a) | a` is an asset or scene named by a row R17, R21, R33 or R35 in the content of `D`, `H(a)` is the document that holds `a` (found through `locate` or `locate_scene` on the `AssetLocator` of the project, project-document.md §1.3), and `H(a) ≠ D }`. The stored set is never a superset or a subset of the derived one (ADR-0220, DEF-DATA-R7-120).
- **Verification:** property

```formal
statement := all(C, outgoing_case, holds(document.outgoing(document(C)) == document.derived_outgoing(document(C), locator(C)))).
evidence := universal.
```

### INV-DATA-025 — Finite numbers only

- **Statement:** Every `f64` in every value of the project layer is finite, and `-0.0` does not occur in stored state (it is stored as `+0.0`).
- **Verification:** exhaustive

```formal
statement := all(X, stored_f64, holds(f64.finite(X)) & holds((\+ f64.is_negative_zero(X)))).
evidence := universal.
```

### INV-DATA-026 — Object header and schema gate

- **Statement:** Every decoded object has magic `EIDO`, a registered `ObjectKind`, and a schema accepted by the gate of `serialization.md` §5.
- **Verification:** fuzz

```formal
statement := all(O, decoded_object,
        holds(object.magic_of(O) == "EIDO"
              and array.any(object.registered_kinds(), Same(object.kind_of(O)))
              and (object.gate_outcome(O) == Decoded() or object.gate_outcome(O) == Migrate()))).
evidence := universal.
```

### INV-DATA-027 — Counters dominate authored ids

- **Statement:** For every authored id present in the state with replica `r` and counter `c`, where `r` is in `1 ..= REPLICA_MAX`, `c < id_counters[r]`. Hence no allocation can return an id that is already present, including after undo. Built-in ids (replica `0`, identity.md §1.2) are exempt: they are never counted against `id_counters`, and an absent entry for replica `0` does not make them fail. The exemption covers the fourteen native generator ids (`Id<Generator>`, counter `1 ..= NATIVE_ID_COUNTER_MAX`) and the evaluation instance (`Id<GeneratorInstance>`, counter `0`), the same two cases INV-DATA-001 exempts.
- **Verification:** property

```formal
statement := all(C, authored_id_case,
        (holds(id.origin(candidate(C)) == Authored() and id.replica_field(candidate(C)) >= 1 and id.replica_field(candidate(C)) =< 9223372036854775807))
        => holds(id.counter_value(candidate(C)) < alloc.counter(state(C), id.replica_of(candidate(C))))).
evidence := universal.
```

### INV-DATA-028 — Replica validity

- **Statement:** Every replica that appears in an authored id with replica other than `0`, or as a key of `id_counters`, is a valid `ReplicaId` (value `1 ..= REPLICA_MAX`). Replica `0` is valid only inside a built-in id of INV-DATA-001 (identity.md §1.2), where it is the namespace marker and not a `ReplicaId`. The key `0` of `id_counters` is never valid, so it is reported under this rule. A built-in id therefore reports zero issues under INV-DATA-027 and INV-DATA-028 in every document, including a document that uses a native generator.
- **Verification:** unit

```formal
statement := all(I, id(any), (holds(id.origin(I) == Authored() and id.replica_field(I) \== 0)) => holds(id.replica_field(I) >= 1 and id.replica_field(I) =< 9223372036854775807))
    & all(I, id(any), (holds(id.origin(I) == Authored() and id.replica_field(I) == 0)) => holds((id.prefix_of(I) == "gen" and id.counter_value(I) >= 1 and id.counter_value(I) =< 14) or (id.prefix_of(I) == "gin" and id.counter_value(I) == 0)))
    & all(E, id_counter_entry, holds(replica_key_value(E) >= 1 and replica_key_value(E) =< 9223372036854775807)).
evidence := [universal, universal, universal].
```

### INV-DATA-029 — Id uniqueness within a project

- **Statement:** Within one project, no id is a key of two different entity maps (for example an asset id is not also a node id), and no id is the key of two entries of the same map.
- **Verification:** property

```formal
statement := all(P, project, holds(array.is_distinct(project.entity_keys(P)))).
evidence := universal.
```

### INV-DATA-030 — Open set is a subset of the projects

- **Statement:** Every element of `SessionState::open_projects` (ARCH, ADR-0210) is a key of `ProjectState::projects` of the same `AppState`. The open set is session state, so this rule relates two layers and is checked on `AppState`, not on `ProjectState` alone.
- **Verification:** unit (TEST-DATA-042)

```formal
statement := all(S, app_state, holds(array.is_subset(session.open_projects(S), map.keys(projects(S))))).
evidence := universal.
```

### INV-DATA-031 — Project and document limits

- **Statement:** A project has at most `MAX_DOCUMENTS_PER_PROJECT` documents, and a state has at most `MAX_PROJECTS_PER_STATE` projects.
- **Verification:** unit

```formal
statement := all(P, project, holds(map.size(documents(P)) =< limit.data_documents_per_project_max))
    & all(S, project_state, holds(map.size(projects(S)) =< limit.data_projects_per_state_max)).
evidence := [universal, universal].
```

### INV-DATA-032 — Generator mounts

- **Statement:** For every entry `(g, n)` of `Asset::generator_mounts`: `g` is a key of the `generators` map of the same document, `n` is a key of the asset's `nodes` with provenance `Authored` or `Baked`, and no generator instance `g` appears as a key in the `generator_mounts` of two different assets of one document.
- **Verification:** property

```formal
statement := all(M, generator_mount_case,
        holds(map.has(generators(document(M)), generator_key(M)))
        & holds(map.has(nodes(asset(M)), mount_node(M))
              and (node.provenance_kind(node_of(M)) == Authored() or node.provenance_kind(node_of(M)) == Baked())))
    & all(D, document, holds(array.is_distinct(mounted_generator_keys(D)))).
evidence := [universal, universal].
```

## 3. Owner rule ids

Owner validators (`components.md` §2) report under their own rule ids, which DATA does not define. A
component owner's issue carries that owner's rule id; `validate.asset` includes it with severity `Error`
unless the owner states a warning. DATA's invariants never duplicate an owner's rule.

## 4. Validation order

1. Ids and names (INV-DATA-001, 003, 006, 028).
2. Tree shape and limits (INV-DATA-004, 005).
3. Per node: provenance, transform, semantic tags, component map (INV-DATA-007 to 011, 014, 017, 018).
4. Components: owner validators (INV-DATA-012, 016, 019, 020, 021).
5. Cross-entity rules: references, bindings, locator, counters, mounts (INV-DATA-013, 015, 022 to 024, 027, 029, 031, 032, 033).
6. Numbers (INV-DATA-008, 025).

INV-DATA-030 is checked on `AppState` after step 5, by TEST-DATA-042.

The report lists every issue found, not only the first; the order above is the order of evaluation, and the
report's order is the sort order of §1.

## Testing requirements

TEST-DATA-001 to TEST-DATA-043 in `tests.md` name the invariants they verify. INV-DATA-013, 022, 028, 029 and 032 are
verified by TEST-DATA-036 to TEST-DATA-040, and INV-DATA-030 by TEST-DATA-042 (DEF-DATA-R1-015). Every INV-DATA rule
is named by at least one TEST-DATA entry in `tests.md`.
