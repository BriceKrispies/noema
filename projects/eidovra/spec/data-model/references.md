# References: targets, cardinality, deletion, duplication and import

Owner: DATA. Contract basis: `architecture/contracts.md` §6.4 (references are ids, never pointers; DATA
specifies deletion, duplication and import behaviour for every reference field). Decisions: ADR-0205
(four deletion policies, ADR-0205 and ADR-0223, and a fixed remap rule set). Crate: `eidovra-data`.

## 1. Policies

### type:DeletionPolicy — What a deletion does to a referrer

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DeletionPolicy {
    /// The referrer is deleted too, recursively under this table.
    Cascade,
    /// The referring field is set to `None`. Only `Option<Id<T>>` fields may use this policy.
    Nullify,
    /// The deletion fails with the target's `in_use` error listing every referrer. Nothing changes.
    Reject,
    /// Weak reference (rows R19 and R20, ADR-0519): the deletion changes nothing about the referrer and is not refused.
    /// The referrer may name a target that no longer exists; the owner of the referrer (EDIT) reconciles it.
    Keep,
}
```

| Policy | Enforced by | Result |
|---|---|---|
| `Cascade` | The deleting command, in the same pure step | Referrer removed; its own referrers are handled by the same table. |
| `Nullify` | The deleting command | Field `None`; the referrer stays valid. |
| `Reject` | The deleting command, before any change | Error `err:<type>.in_use` with `details.referrers`; state unchanged. |
| `Keep` | Nobody in DATA; the referrer's owner | Referrer unchanged and not checked by INV-DATA-015. EDIT reconciliation parks the affected override entries (ADR-0519). |

A deletion never leaves a dangling reference. `Nullify` is used only where the model has a defined
"none" state.

**Precedence (DEF-DATA-R1-009).** One deletion applies the table as follows. First, every `Reject` row whose target
the deletion removes is checked; if any holds, the whole deletion fails with that row's `in_use` error and nothing
changes. Only when no `Reject` row holds are the `Cascade` rows applied, and `Nullify` rows clear their fields in
the same step. `Reject` therefore wins over `Cascade` for the same deletion, whatever the referrer.

**Bones and nodes (DEF-DATA-R1-009).** A `Bone` belongs to the node that holds the `Skeleton` component (components.md
§2). Deleting that node removes its components and so its skeleton; it is refused when any bone it removes is the
target of a `Reject` row (R08, R09, R10). `R23` (bone parent, `Cascade`) applies only to bones inside one skeleton
and runs when a bone is removed by `component.remove` of the `Skeleton` after R08 to R10 pass.

## 2. Reference table

Columns: the row id; the field and its source; the target type; cardinality (`1`, `0..1`, `0..n`, `1..n`);
the scope in which the target must be found; the deletion policy; the duplication rule (§3); the import
rule (§4).

| # | Source field | Target | Card. | Scope | Deletion | Duplication | Import |
|---|---|---|---|---|---|---|---|
| R01 | `Asset::root` | `Node` | 1 | same asset | Reject (`node.delete` refuses the root; deleting the asset removes the whole tree) | Remap | Remap |
| R02 | `Node::children` (each element) | `Node` | 0..n | same asset | Cascade (subtree, through `node.delete`) | Remap | Remap |
| R03 | `Provenance::Baked.key.root`, variant `GeneratorInstance` (identity.md §3) | `GeneratorInstance` | 1 | same document | Reject | Not applicable (copies are Authored) | Remap |
| R04 | `Provenance::Override.layer` (effective tree only) | `OverrideLayer` | 1 | same document | Reject | Not applicable | Not applicable (not stored) |
| R05 | `Component::MaterialRef` field `material` | `Material` | 1 | project libraries | Reject | Keep (external) | Keep; must resolve in the destination project |
| R06 | `Component::AnimationBinding` clip references | `Clip` | 0..n | same document | Reject | Keep (external) | Remap |
| R07 | `Component::AnimationBinding` channel targets | `Node` or `Bone` | 0..n | same asset | Reject | Remap | Remap |
| R08 | `Component::Skin` bone influences | `Bone` | 0..n | the asset's Skeleton | Reject | Remap | Remap |
| R09 | `Component::Sockets`, each socket's bone | `Bone` | 1 | the asset's Skeleton | Reject | Remap | Remap |
| R10 | `Component::Colliders`, each collider's bone or node | `Bone` or `Node` | 0..1 | same asset | Reject | Remap | Remap |
| R11 | `Component::Constraints`, endpoints | `Node` | 0..2 per constraint | same asset | Reject | Remap | Remap |
| R12 | `Component::Surface`, sprite target when the RAS payload carries one | `Sprite` | 1 | same document | Reject | Keep | Remap |
| R13 | `RenderSource::Asset::asset` (REN) | `Asset` | 1 | same document | Cascade (the binding is deleted with its asset) | Not copied | Remap |
| R14 | `RenderBinding::sprite` | `Sprite` | 1 | same document | Reject | Not applicable | Remap |
| R15 | Withdrawn: the binding camera is a value inside `RenderBinding` (`rendering/camera.md` §1; ADR-0217) | none | — | — | — | — | — |
| R16 | `RenderSource::Asset::clip` (REN, optional) | `Clip` | 0..1 | same document | Reject (the clip's deletion is refused while a binding names it; camera.md §5) | Not applicable | Remap |
| R17 | Scene object placements (ENV) that name an asset | `Asset` | 1 | project (any document) | Reject | Not copied | Keep; must resolve in the destination project |
| R18 | `GeneratorInstance::generator` (SYN; DEF-DATA-R7-129 corrected the field name) | `Generator` | 1 | project libraries | Reject | Keep | Keep; must resolve in the destination project |
| R24 | Withdrawn: REN declares no lights field in a binding; the key light is `ArtDirection.light` (ADR-0217) | none | — | — | — | — | — |
| R19 | `Conflict` anchors: `old_anchor` and each of `candidates` (EDIT `EditAnchor`). A `Surface` or `Object` anchor names a `Node`, a `Bone` anchor names its `Asset`, a `Pixel` anchor names a `RenderBinding` (DEF-DATA-R7-130); a `World` anchor is not in this row (its scene object is ENV's and is never removed by an asset deletion, see commands-asset.md) | `Node`, `Asset` or `RenderBinding` | 0..n per conflict | same document | `Keep`: not a cascade and not a rejection. A removed target leaves the conflict in place, and EDIT reconciliation parks the affected entries (editor/non-destructive/reconciliation.md §2; ADR-0519, DEF-DATA-R7-870). Not checked by INV-DATA-015 | Not copied | Remap |
| R20 | `OverrideLayer` entries that name nodes | `Node` | 0..n | same document | `Keep`: the entry stays and EDIT reconciliation parks it (ADR-0519, DEF-DATA-R7-870). Not checked by INV-DATA-015 | Not copied | Remap |
| R21 | `ExportProfile` root references | `Asset` or `Scene` | 1..n | project | Reject | Keep | Keep; must resolve in the destination project |
| R22 | `ArtDirection` colour ramp and pattern references | `ColorRamp`, `Pattern` | 0..n | project | Reject | Keep | Keep; must resolve in the destination project |
| R23 | `Skeleton` bone parent (`Bone` to `Bone`) | `Bone` | 0..1 | same skeleton | Cascade (bone subtree) | Remap | Remap |
| R25 | `Asset::generator_mounts` keys | `GeneratorInstance` | 0..n | same document | Cascade (the mount entry is removed when the instance is deleted) | Not copied | Remap |
| R26 | `Asset::generator_mounts` values | `Node` | 1 | same asset (stored node) | Reject (`node.delete` of the mount point is refused, `err:node.in_use`) | Not copied | Remap |
| R27 | `ObjectContent::Generated::instance` (R-ENV-1) | `GeneratorInstance` | 1 | same document | Reject | Not copied | Remap |
| R28 | `ObjectContent::Asset::clip` (R-ENV-2) | `Clip` | 0..1 | same document | Nullify | Not applicable | Remap |
| R29 | `TerrainLayer::material` (R-ENV-3). `Biome::ground_material` is withdrawn: `Biome` has no material field (ENV model-terrain-biome.md §3; DEF-DATA-R7-129) | `Material` | 1 | project libraries | Reject | Keep | Keep; must resolve in the destination project |
| R30 | Withdrawn: `Scene::lights` is removed. Point and spot lights are scene objects of kind `SceneObjectKind::Light` (rulings-r1 R9.1; ADR-0132 superseded on this point), so no reference field names a `Light` | none | — | — | — | — | — |
| R31 | `AtmosphericPerspective::haze_ramp` in `Scene::atmosphere` (R-ENV-5) | `ColorRamp` | 1 | project libraries | Reject | Keep | Keep; must resolve in the destination project |
| R32 | `ScatterRule::biomes` (target `Biome`, 0..64 elements) and `ExclusionRule::against` (target `ScatterRule`, 0..16 elements) (R-ENV-6, part; DEF-DATA-R7-128 states the cardinality per field) | `Biome`, `ScatterRule` | `biomes` 0..64; `against` 0..16 | same document | Reject | Remap | Remap |
| R33 | `ScatterRule` members of kind `Asset` (R-ENV-6, part) | `Asset` | 1..16 (members) | project (any document; the R17 scope) | Reject (R17 rule) | Not copied | Keep; must resolve in the destination project |
| R34 | `TerrainSource::Generated::instance` (ENV, requested by r1-env) | `GeneratorInstance` | 1 | same document | Reject | Not copied | Remap |
| R35 | `ObjectOverride::content` naming an asset or a generator instance | `Asset` (project scope, as R17) or `GeneratorInstance` (same document) | 0..1 | as stated | Reject | Not copied | Keep for assets, Remap for instances |
| R36 | `Provenance::Baked.key.root`, variant `ScatterRule` (identity.md §3; rulings-r1 R3.2) | `ScatterRule` (ENV) | 1 | same document | Reject | Not applicable (copies are Authored) | Remap |
| R37 | `RenderSource::Scene::scene` (REN; the scene a binding renders) | `Scene` (ENV) | 1 | same document | Reject (REN refuses the deletion while a binding names the scene) | Not copied | Remap |
| R38 | `ExportSources::sprites` (EXP compile-pipeline.md §2; ADR-0778; DEF-DATA-R8-585). An `ExportProfile` is project-level, not document content | `Sprite` (PXL) | 0..n | project (any document; the R17 scope) | Reject (the target type's `in_use` error lists the profile among `details.referrers`; ADR-0778) | Keep | Keep; must resolve in the destination project |
| R39 | `ExportSources::clips` (as R38) | `Clip` (ANI) | 0..n | project (any document) | Reject (the target type's `in_use` error lists the profile among `details.referrers`; ADR-0778) | Keep | Keep; must resolve in the destination project |
| R40 | `ExportSources::generators` (as R38) | `GeneratorInstance` (SYN) | 0..n | project (any document) | Reject (the target type's `in_use` error lists the profile among `details.referrers`; ADR-0778) | Keep | Keep; must resolve in the destination project |
| R41 | `ExportSources::scatters` (as R38) | `ScatterRule` (ENV) | 0..n | project (any document) | Reject (the target type's `in_use` error lists the profile among `details.referrers`; ADR-0778) | Keep | Keep; must resolve in the destination project |
| R42 | `SceneObjectKind::Nested::scene` | `Scene` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination |
| R43 | `Scene::lineage.base` (variant `Scene`) | `Scene` | 0..1 | project | Reject | Keep | as R42 |
| R44 | `Document::asset_lineages` base (variant `Asset`) | `Asset` | 0..1 | project | Reject | Keep | as R17 |
| R45 | `PropValue::Ref` inside an overlay | any `AnyId` of the project | 0..n | project | Nullify (the entry becomes orphaned) | Keep | Keep if it resolves, else the entry is imported orphaned and reported |
| R46 | `PropValue::Layer` | `OverrideLayer` | 0..1 | same document | Reject | Not copied (duplicate copies the layer) | Remap |
| R47 | `PropScalar::Ref` | `AnyId` | 0..n | project | Nullify | Keep | as R45 |
| R48 | `TileLayer::kit` | `TileKit` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination project |
| R49 | `TileKit::tileset` | `Tileset` (PXL) | 1 | project (any document, via its sprite) | Reject | Keep | as R48 |
| R50 | `SceneTrack::clip` | `Clip` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination project |
| R51 | `SceneTrack::target` (variant `Object`) | `SceneObject` | 1 | same scene | Cascade (the track is removed with its object, in the same undo step) | Remap | Remap |
| R52 | `Scene::active_camera` | `SceneObject` | 0..1 | same scene | Nullify | Remap | Remap |
| R53 | `SnapSettings::tile_grid` | `TileLayer` | 0..1 | same scene | Nullify | Remap | Remap |
| R54 | `ExternalLink` holders (smart objects, 3D models, audio, reference images; `persistence/external-changes.md` §2) | `ExternalLink` (PER) | 0..n | same document | Reject | Not copied (duplicate copies the link) | Remap |
| R55 | `AudioPlacement::audio` (ANI `markers-audio.md` §2) | `AudioAsset` (ANI) | 1 | project (library) | Reject | Keep | Keep; must resolve in the destination project |
| R56 | `ClipInstance::clip` (ANI `unified-timeline.md` §2) | `Clip` (ANI) | 1 | same document | Reject | Remap | Remap |
| R57 | `Slot::socket` (RIG `outfits.md` §2) | `Socket` (RIG) | 0..1 | same asset | Reject | Remap | Remap |
| R58 | `Attachment` target node or asset (RIG `outfits.md` §2) | `Node` or `Asset` | 1 | project (asset, R17) or same asset | Reject | Remap | Keep for assets, Remap for nodes |
| R59 | `SkinSet` include and slot assignment (RIG `outfits.md` §3) | `SkinSet`, `Slot` (RIG) | 0..n | same asset | Reject | Remap | Remap |
| R60 | `ChannelTarget` of kind `LayerTransform`, `EffectParameter`, `SlotAttachment`, `ConstraintInfluence` (ANI `model.md`) | `Layer`, `LayerEffect`, `Slot`, `BoneConstraint` | 1 | same document | Reject | Remap | Remap |
| R61 | `SpriteMesh::source` sprite, layer and frame (RIG `mesh2d.md` §2) | `Sprite`, `Layer`, `Frame` (PXL) | 1 | same document | Reject | Remap | Remap |
| R62 | `BakeLink::source` (SYN `bake.md` §1; REQ-SYN-1406) | `GeneratorInstance` (SYN) or `LightingPreset` (REN) | 1 | same document (instance) or project (preset) | Reject | Remap | Remap for instances; Keep for presets |
| R63 | `DirectionalSet::asset`, `::sprite`, `::clip` (REN `pixel-3d.md` §4) | `Asset`, `Sprite`, `Clip` | 1 | project (asset, R17) or same document | Reject | Remap | as R58 |
| R64 | `RenderReference::sprite` (REN `pixel-3d.md` §6) | `Sprite` (PXL) | 1 | same document | Cascade | Remap | Remap |
| R65 | `MaterialGroup` member layers (REN `material-lighting.md` §2) | `Layer` (PXL) | 1..n | same sprite | Cascade (a deleted channel layer leaves the group; a group with no layer is deleted) | Remap | Remap |

Rows whose source types belong to other areas (R05, R08 to R12, R13, R14, R16, R17 to R24, R27 to R41) are declared
by those areas in their own documents; this table is binding for DATA's validator. Every reference field an
owner declares must have a row here. An undeclared reference field is a deficiency against DATA. Rows R42 to R65 were added by WG-6849 (ADR-1507; rows R42 to R54 come from the scene slice and R55 to R65 from the animation, rigging and generator slices). Rows R15 and R24 are
withdrawn (ADR-0217) and row R30 is withdrawn (rulings-r1 R9.1); their identifiers are not reused.

**Export profile source lists (DEF-DATA-R8-585, ADR-0778).** Rows R21 and R38 to R41 together cover the six lists of
`ExportSources` (`assets` and `scenes` in R21). A profile is a project-level record and not content of a document, so the
outgoing-document derivation of ADR-0220 is unchanged: it ranges over references inside document content, and rows
R38 to R41 add nothing to `outgoing(D)`. A deletion of a target of R38 to R41 leaves every profile unchanged.

**ENV alias table (DEF-DATA-R1-003, DEF-DATA-R1-901).** The ENV documents name the requested rows R-ENV-1 to R-ENV-8. Those
names are aliases of the final rows above: R-ENV-1 is R27, R-ENV-2 is R28, R-ENV-3 is R29, R-ENV-4 was R30 and is withdrawn (rulings-r1 R9.1), R-ENV-5 is R31,
R-ENV-6 is R32 and R33, R-ENV-7 is R34 and R-ENV-8 is R35. ENV must cite the final row ids in its own documents (listed in
`data-model/_interfaces.md`, Consumes). Rows R25 and R26 are DATA's own (`Asset::generator_mounts`, asset-node.md §2).
The `TerrainSource::Generated::instance` and `ObjectOverride::content` fields of ENV's requests are rows R34 and R35.

**Rows R19 and R20 and orphan layers (ADR-0519, DEF-DATA-R7-870).** Rows R19 and R20 are weak references: a removed
target neither blocks the deletion nor removes anything. `cmd:asset.delete` and `cmd:node.delete` leave
`Document::overrides` and `Document::conflicts` unchanged, and EDIT's reconciliation is the only writer of entry states.
Row R13 still removes the render bindings of a deleted asset; the override layer that a removed binding hosted stays as an
orphan layer. A layer whose host (asset, render binding or scene object) is absent is valid, and its entries are Parked.
The rule that an entry belongs to the host of its layer is EDIT's (INV-EDIT-001, `err:override.host_mismatch`).

**Deletion of an asset (R17, R21, R33, R35).** The four `Reject` rows that name an asset are checked by `cmd:asset.delete`
together, in the order R17, R21, R33, R35 (commands-asset.md, step 2; DEF-DATA-R7-121).

**Outgoing references (DEF-DATA-R7-120).** The rows R17, R21, R33 and R35 are the cross-document references of a document:
their holder is found through the project's `AssetLocator`, and the stored `outgoing` set of each document is derived from
them (serialization.md §4.1, INV-DATA-033, ADR-0220).

### REQ-DATA-020 — Reference fields always resolve in validated state

- **Statement:** After every successful transition and every successful decode, every reference field in the table resolves to an existing entity in its stated scope, and cardinality holds. A state that fails this is never returned as `Ok`.
- **Priority:** must

#### AC-DATA-020.1 — Resolution after transitions

- **Criterion:** For 100,000 random command sequences over the commands in `operations.md`, after every `Ok` result `validate.document` reports zero INV-DATA-015 issues, and after every `Err` the input state is unchanged (equal `ContentHash`): 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, command_sequence, all(I, u64,
        (holds(I < array.len(steps(Q)))
            => ((holds(is_ok(command.step_result(Q, I)))
                    => holds(validation.issue_count(validation.document_report(command.state_after_step(Q, I)), "INV-DATA-015") == 0))
                & (holds((\+ is_ok(command.step_result(Q, I))))
                    => holds(state.content_hash(command.state_after_step(Q, I)) == state.content_hash(command.state_before_step(Q, I)))))))).
evidence := sampled(gen.CommandSequence, 100000).
```

#### AC-DATA-020.2 — Decode rejects dangling data

- **Criterion:** For 10,000 generated documents in which one reference field was replaced by a random id absent from the document, decoding returns `Err(err:validate.reference_dangling)` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, dangling_document_bytes, holds(canon.decode_document(B) == Err("validate.reference_dangling"))).
evidence := sampled(gen.DanglingDocumentBytes, 10000).
```

#### AC-DATA-020.3 — Outgoing sets name the holders of cross-document references

- **Criterion:** For 10,000 generated projects with 2 to 10 documents, in which a scene placement (R17) of document F names an asset held by document T ≠ F, the stored `outgoing` set of F equals the derived set of INV-DATA-033 (in 100% of cases, it contains T and nothing else for that row), and `validate.project` reports zero INV-DATA-033 issues; deleting T through `cmd:document.delete` (PER) is refused with `err:document.referenced` whose `referrers` detail equals `{F}` and the state is unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, cross_reference_case,
        holds(2 =< project.document_count(project_of(C)) and project.document_count(project_of(C)) =< 10 and scene_placement_names_asset_held_by(C, holder(C)) and holder(C) \== referrer(C))
        => (holds(document.outgoing(referrer(C)) == document.derived_outgoing(referrer(C), locator(C)) and set.contains(document.outgoing(referrer(C)), holder(C)))
            & holds(validation.issue_count(validation.project_report(project_of(C)), "INV-DATA-033") == 0)
            & holds(document.delete_result(holder(C)) == Err("document.referenced") and array.as_set(document.delete_referrers(holder(C))) == array.as_set([referrer(C)]) and state.content_hash(document.state_after_delete(C)) == state.content_hash(state_of(C))))).
evidence := sampled(gen.CrossReferenceCase, 10000).
```

### REQ-DATA-021 — Deletion follows the declared policy for every reference

- **Statement:** Deleting a target applies, to each referrer in §2, exactly the declared policy: `Cascade` removes the referrer, `Nullify` clears an optional field, `Keep` leaves a weak referrer unchanged (rows R19 and R20, ADR-0223), and `Reject` refuses the deletion and changes nothing.
- **Priority:** must

#### AC-DATA-021.1 — Policy outcomes

- **Criterion:** For 10,000 generated documents and one random deletion each, the post-state matches the policy of §2 for every referrer in 100% of cases: cascaded entities absent, nullified fields `None`, kept referrers (`Keep`, rows R19 and R20) byte-identical, and rejected deletions returning the `in_use` error with the complete referrer list and an unchanged `ContentHash`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, deletion_case,
        (holds(deletion_policy(C) == Cascade()) => holds((\+ referrer_present(state_after(C), referrer(C)))))
        & (holds(deletion_policy(C) == Nullify()) => holds(nullified_field(state_after(C), referrer(C)) == None()))
        & (holds(deletion_policy(C) == Keep()) => holds(referrer_bytes(state_after(C), referrer(C)) == referrer_bytes(state_before(C), referrer(C))))
        & (holds(deletion_policy(C) == Reject()) => holds(deletion_result(C) == Err(in_use_code(target(C))) and array.as_set(deletion_error_referrers(C)) == array.as_set(referrers_of(C)) and state.content_hash(state_after(C)) == state.content_hash(state_before(C))))).
evidence := sampled(gen.DeletionCase, 10000).
```

### REQ-DATA-022 — Duplication and import remap ids by one fixed rule set

- **Statement:** Duplication and import rewrite ids as stated in §3 and §4. Every remapped reference points to the copy, every kept reference keeps its id, and no reference to a source entity survives in a copy except through a kept external field.
- **Priority:** must

#### AC-DATA-022.1 — No leaked source references

- **Criterion:** For 10,000 random assets, after `asset.duplicate`, no id of the source asset's nodes, bones, sockets, colliders or constraints appears in the copy, except in kept external fields (R05, R12, R17, R18, R21, R22), in 100% of copies.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, asset,
        holds(array.is_disjoint(source_owned_ids(A), copy_ids_outside_rows(cmd:asset.duplicate(A), ["R05", "R12", "R17", "R18", "R21", "R22"])))).
evidence := sampled(gen.Asset, 10000).
```

#### AC-DATA-022.2 — Import identity preservation

- **Criterion:** Importing a document into a project that shares no ids with it preserves every id and every reference in 100% of 1,000 trials (equal id set and equal reference graph).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, document_and_destination_project_sharing_no_ids), import_mode(KeepIds())].
forward := [cmd:project.import(document, KeepIds())].
backward := [read_imported_document(destination)].
expect := [id_set(imported_document) == id_set(document), reference_graph(imported_document) == reference_graph(document)].
```

#### AC-DATA-022.3 — Import advances counters

- **Criterion:** For 10,000 trials, a destination state with `id_counters[r]` = `k` imports one authored id of replica `r` and counter `c`, with `c >= k`; the import is `Ok` and the next `alloc_authored` for replica `r` returns counter `c + 1` (never `c` or a lower value), and with `c = u64::MAX` the import returns `err:validate.id_exhausted` with the state unchanged, in 100% of trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, counter_import_case,
        (holds(import_counter(C) >= alloc.counter(dest_state(C), import_replica(C)) and import_counter(C) \== 18446744073709551615)
         => holds(import_result_ok(C) and alloc.counter(import_state(C), import_replica(C)) == import_counter(C) + 1))
        & (holds(import_counter(C) == 18446744073709551615)
         => holds(import_result(C) == Err("validate.id_exhausted") and import_state(C) == dest_state(C)))).
evidence := sampled(gen.CounterImportCase, 10000).
```

## 3. Duplication (`asset.duplicate`)

### type:IdRemap — Old-to-new id maps produced by duplication and import

- **Owner:** DATA

```rust
/// One map per id type that duplication or import rewrites. Injective (§5).
#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub struct IdRemap {
    pub nodes: OrdMap<Id<Node>, Id<Node>>,
    pub bones: OrdMap<Id<Bone>, Id<Bone>>,              // Bone: RIG entity
    pub sockets: OrdMap<Id<Socket>, Id<Socket>>,        // Socket: RIG entity
    pub colliders: OrdMap<Id<Collider>, Id<Collider>>,  // Collider: PHY entity
    pub constraints: OrdMap<Id<Constraint>, Id<Constraint>>, // Constraint: PHY entity
}
```

Algorithm of `asset.duplicate`:

1. The copy set is every stored node and every component payload of the source asset, including its
   Skeleton, bones, sockets, colliders and constraints.
2. Ids are allocated in one fixed order from the command replica (REQ-DATA-004): stored nodes in DFS
   preorder of the source tree; then bones in ascending source id order; then sockets, colliders and
   constraints, each in ascending source id order. Each copied entity gets the next authored counter.
   The order makes the id map deterministic.
3. Provenance of every copied node becomes `Authored`. Derived ids are not reused.
4. References inside the copy set are remapped through `IdRemap` (rules R01, R02, R07, R08, R09, R10,
   R11, R23). References outside the copy set are kept (R05, R12, R18, R21, R22, R29, R31).
5. Render bindings, scene placements, overrides, conflicts and generator mounts are not copied (R13, R17, R19,
   R20, R25, R26, R27, R33, R35, R37 as their Duplication column states). A copy never carries a mount, so no instance
   gains a second mount (INV-DATA-032).
6. The copy's name is the command's `name`; node names are copied unchanged.
7. Result: the new asset id, the root id, and the `IdRemap` (old to new) so callers can remap their own
   references.

## 4. Import

**Scope of this section (DEF-DATA-R7-123).** The project import command is `cmd:project.import` (PER,
`persistence/commands-project-document.md`; id rules `persistence/import-export.md` §2 and §3). It always creates a new
project, so its two modes are: `KeepIds`, where every source id is kept and no collision is possible (the destination is
fresh), and `Copy`, where every source id is replaced by a fresh authored id. Neither mode uses steps 1 and 2 below, which
describe a destination that already holds entities. No command of this specification adds entities to an existing project,
so steps 1 to 6 are the rule set of a future DATA command of that kind and are not used by `cmd:project.import`. Such a
command needs its own payload, Surfaces, errors and acceptance criteria before it is implemented. Steps 3 to 6 state the
reference rules for any imported set, and are the only part of this section that `cmd:project.import` relies on through
`import-export.md` §3 (its validation step, `err:validate.import_invalid`).

1. An imported authored id absent from the destination project is kept, and the destination counter for its
   replica is advanced so that no later allocation can return it (DEF-DATA-R1-001). For every imported authored id
   with replica `r` and counter `c`: `id_counters[r] := max(id_counters[r], c + 1)`, where an absent entry counts as
   `0`. If `c = u64::MAX`, the import fails with `err:validate.id_exhausted` before any change, because `c + 1`
   would not be a counter. Imported derived ids are kept and add no counter.
2. An imported authored id present in the destination project is replaced by a new authored id from the
   import command's replica. The old id is recorded in the `IdRemap`. The counter update of step 1 applies to
   the replaced id's new id too, because it is allocated by `alloc_authored`.
3. A derived id whose key contains a remapped generator instance is recomputed with `Id::<T>::derived` from the
   remapped key. A derived id whose key is unchanged is kept.
4. Every reference in the import set is remapped through `IdRemap` (every row whose Import column reads Remap:
   R01 to R03, R06 to R14, R16, R19, R20, R23, R25 to R28, R32, R34, R35 for instances, R36 and R37). R04 is not stored and
   R12 is included (DEF-DATA-R7-135).
5. A reference to a target outside the import set (R05, R17, R18, R21, R22, R29, R31, R33, R38 to R41, and R35 for assets) is kept and must
   resolve in the destination project. If it does not, the import fails with `err:validate.reference_dangling`
   naming the field, before any state change.
6. Imported data is validated (`validate.document` rules) before it is added. Any error issue fails the
   import with `err:validate.import_invalid`.

## 5. Remap invariants

- An id map is injective: two sources never map to one target.
- Remapping is a pure function of the source data, the destination project and the replica. The same
  inputs give the same map.

## 6. Reference validity under document revision

Revisions (PER) store whole documents, so a revision always contains a complete reference graph. A
checkout or revert never produces a dangling reference, because each revision was validated before it
was committed (REQ-DATA-020).

## Testing requirements

TEST-DATA-020 to TEST-DATA-022 in `tests.md`; INV-DATA-015 in `validation.md`.
