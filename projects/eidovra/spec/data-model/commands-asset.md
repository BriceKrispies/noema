# Commands: asset

Owner: DATA. Namespace `asset` (contracts §9.1). Shared rules of every DATA command are in `operations.md`
§1 (project gate, document gate, ingestion, validation, the history store request of a change, one undo step). The payload enum is
`AssetCommand`:

### type:AssetCommand — Payload enum of the `asset` namespace

- **Owner:** DATA

```rust
pub enum AssetCommand {
    Create    { project: Id<Project>, document: Id<Document>, name: AssetName, root_name: NodeName, tags: Vec<SemanticTag> },
    Delete    { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
    Duplicate { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: AssetName },
    Rename    { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: AssetName },
    SetExportMetadata { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, export_meta: ExportMeta },
}
```

The mapping of `cmd:asset.create` to `AssetCommand::Create` follows commands.md §1.1.

### cmd:asset.create — Create an asset with one root node

- **Satisfies:** REQ-DATA-029, REQ-DATA-011, REQ-DATA-017, REQ-DATA-018
- **Gating:** REQ-DATA-029, REQ-DATA-011, REQ-DATA-017, REQ-DATA-018, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_assets_per_document_max
- **Generator:** gen.AssetCreate
- **Payload:** `{ project: Id<Project>, document: Id<Document>, name: AssetName, root_name: NodeName, tags: [SemanticTag] }`. `tags` may be empty.
- **Result:** `DataReceipt::AssetCreated { asset, root }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:validate.invalid_name` (field `asset` or `node`), `err:component.unknown_tag`, `err:component.invalid_payload` (a duplicate tag in `tags`, or more than one `category.*` tag, rule INV-DATA-018 or INV-DATA-009), `err:asset.limit_exceeded`, `err:validate.id_exhausted`.
- **Undo:** One undo step restores the document without the asset. The counters allocated by the command are not restored (REQ-DATA-028).
- **Surfaces:** MCP tool `asset_create`; CLI `eidovra asset create`. UI: the asset outliner's "new asset" action and the document menu bind to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates (`operations.md` §1). Names: `name` and `root_name` are checked with the grammar of
   project-document.md §4. Tags: each string passes `SemanticTag::new`, duplicates are rejected, and
   `category.*` may occur at most once; every tag is placed on the root.
2. If `document.assets.len() >= MAX_ASSETS_PER_DOCUMENT`, return `err:asset.limit_exceeded` with `limit`.
3. `asset_id = alloc_authored::<Asset>(state, envelope.replica)`; then `root_id = alloc_authored::<Node>(...)`.
   Both advance the counter.
4. The root node is `Node { id: root_id, name: root_name, children: [], transform: NodeTransform::IDENTITY,
   components: { Provenance: Authored } }`; when `tags` is non-empty it also gets `Semantic(SemanticTags(tags))`.
5. The asset is `Asset { id: asset_id, name, root: root_id, nodes: { root_id: root }, generator_mounts: {} }`. It is
   inserted into `document.assets`. No index is written: the derived `AssetLocator` is rebuilt on demand (ADR-0210).
6. Validation: `validate.asset` on the new asset must report no errors (INV-DATA-004, 007, 009, 018).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `name.invalid(Name) or name.invalid(RootName)` | `err:validate.invalid_name` | `INV-DATA-006` |
| 5 | `tags.unknown(Tags)` | `err:component.unknown_tag` | `REQ-DATA-018` |
| 6 | `tags.invalid(Tags)` | `err:component.invalid_payload` | `INV-DATA-018`, `INV-DATA-009` |
| 7 | `map.len(assets(document(State, Project, Document))) >= limit.data_assets_per_document_max` | `err:asset.limit_exceeded` | `INV-DATA-031` |
| 8 | `id.counter_exhausted(State, Project, Replica, 2)` | `err:validate.id_exhausted` | `REQ-DATA-028` |
| 9 | `true` | `ok(asset.created_state(State, Project, Document, Name, RootName, Tags, Replica), AssetCreated(asset.created_asset(State, Replica), asset.created_root(State, Replica)), [])` | `REQ-DATA-029`, `REQ-DATA-011` |

The payload fields are the variables `Project`, `Document`, `Name`, `RootName` and `Tags`; `State` is the application state before the
command and `Replica` the replica of the command envelope. The rows are tested in order, which is the order of the algorithm steps, so
when several checks fail the first row decides. Every check runs before the first id is allocated, so a refused command allocates nothing.
`projects(State)` is the `projects` map of the application state, `open_projects(session(State))` the set of open project ids (project-document.md
sections 1 and 1.2), `documents(project(State, Project))` the `documents` map of the stored project, and `assets(document(State, Project, Document))`
the `assets` map of the stored document (algorithm step 2). `name.invalid(N)` is true when N fails the name grammar of project-document.md
section 4 (empty, longer than `limit.data_name_bytes_max` bytes, not NFC, a control character or edge whitespace). `tags.unknown(Tags)` is true
when a string of Tags does not pass `SemanticTag::new`; `tags.invalid(Tags)` is true when Tags holds a duplicate or more than one `category.*`
tag. `id.counter_exhausted(State, Project, Replica, Count)` is true when allocating Count ids from the counter of Replica (identity.md section 4.1)
fails when the last counter it would allocate, `c + Count - 1`, is at least `limit.id_counter_max`. `asset.created_asset` and `asset.created_root` are the ids of steps 3 and 4, allocated
from the counter of Replica in that order; `asset.created_state` is the state of steps 4 and 5.

```noema gen.AssetCreate
def gen.AssetCreate :: u64 -> u64 -> asset_fields.
gen.AssetCreate(Seed, Case) :=
    AssetFields(rand.pick(seed.derive(Seed, "name"), Case, ["Hero", "Tree", "Crate"]),
                rand.pick(seed.derive(Seed, "root"), Case, ["Root", "Body"]),
                rand.pick(seed.derive(Seed, "tags"), Case, [[], ["category.creature"], ["role.leg", "user.warm"]])).
```

`gen.AssetCreate` draws the name, root name and tag set of AC-DATA-029.1 from valid lists (the vocabulary of components.md section 5.1); the document and the project are the fixture of the test.

### cmd:asset.delete — Delete an asset and everything it owns

- **Satisfies:** REQ-DATA-029, REQ-DATA-021
- **Gating:** REQ-DATA-029, REQ-DATA-021, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:anim.in_use` (ANI, `errors.md` of `animation/`; the asset is the target of an `AnimPlayback` of the document), `err:asset.in_use` (details `referrers`, each `{ rule, id }` with `rule` one of `"R17"`, `"R21"`, `"R33"`, `"R35"`).
- **Undo:** One undo step restores the asset with all its nodes, components, render bindings (R13) and generator mounts, as they were in the previous revision. Overrides and conflicts were never changed by the deletion, so the undo has nothing to restore for them, and the orphan layers of the deleted asset have their host again (ADR-0519).
- **Surfaces:** MCP tool `asset_delete`; CLI `eidovra asset delete`. UI: the asset outliner's delete action binds to this command (UI owner, `_interfaces.md`).

Algorithm:

1. Gates. The asset must be in `document.assets`.
2. Playback check (DEF-DATA-R7-830), before every other refusal: the command receives the `&SessionState` argument of
   index.md §8 (DEF-DATA-R11-121) and calls ANI's pure check `playback_refers_to_asset(session: &SessionState, document: Id<Document>, asset: Id<Asset>) -> bool`
   (`animation/time.md` §4; the signature is the one `data-model/_interfaces.md` records). It reads `SessionState::animation` of the
   same `AppState` that step 1 of `operations.md` §1 reads for `open_projects`. When it is true the command returns
   `err:anim.in_use` (ANI) with the detail `document` and changes nothing. Playback is session state, so the check
   needs no project data and the refusal cannot be bypassed by a command envelope.
   Reject rules next (DEF-DATA-R7-121): collect every scene placement (R17) of any document of the project that names the
   asset; every export profile of the project whose roots name the asset (R21); every `ScatterRule` member of kind `Asset`
   naming it (R33, ENV); and every `ObjectOverride::content` naming it (R35, ENV). If there is one, return
   `err:asset.in_use` with the complete list, and change nothing. The list is sorted by rule (`"R17"` before `"R21"`
   before `"R33"` before `"R35"`), then by referrer id, so the error is deterministic.
3. Cascade rules, applied in the same step: every `RenderBinding` whose `asset` is the deleted asset is removed (R13), and
   the asset's own `generator_mounts` are removed with it (R25, R26). **No override layer, no override entry and no
   conflict is removed or changed** (ADR-0519, DEF-DATA-R7-870): `Document::overrides` and `Document::conflicts` are left
   exactly as they are, including a layer whose host is the deleted asset or a binding removed by R13. Such a layer is an
   orphan layer, a valid state (INV-DATA-015). The entries whose anchors no longer resolve are parked by EDIT's
   reconciliation (`editor/non-destructive/reconciliation.md` §2), which is the only writer of entry states; DATA never
   writes them. The command raises no EDIT error: `err:override.host_in_use` is withdrawn (ADR-0519), and DATA needs no
   `layers_hosting` function.
4. Remove the asset from `document.assets`. No index is updated (ADR-0210).
5. Validation of the document (INV-DATA-015) must hold after the step.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `playback.refers_to_asset(session(State), Document, Asset)` | `err:anim.in_use` | `AC-DATA-029.7` |
| 5 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-029` |
| 6 | `list.nonempty(asset.referrers(State, Project, Asset))` | `err:asset.in_use` | `AC-DATA-029.2` |
| 7 | `true` | `ok(asset.deleted_state(State, Project, Document, Asset), data.none, [])` | `REQ-DATA-029`, `AC-DATA-029.6` |

The payload fields are the variables `Project`, `Document` and `Asset`. `session(State)` is the session state of the application state
(project-document.md section 1.2). `playback.refers_to_asset` is the ANI check of step 2. `asset.referrers(State, Project, Asset)` is the list of
rows of kinds R17, R21, R33 and R35 that name the asset in any document of the project, as `{ rule, id }` sorted by rule and then id (step 2, reject
rules). `asset.deleted_state` is the state of step 3 and 4: the asset, its `RenderBinding` rows (R13) and its `generator_mounts` (R25, R26) removed,
and `Document::overrides` and `Document::conflicts` unchanged. `data.none` is `DataReceipt::None`. The playback check of step 2 is placed after the
project and document gates of `operations.md` §1, which the text does not order against; it precedes the asset lookup and every reject rule, as step 2
states.

### cmd:asset.duplicate — Copy an asset with fresh authored ids

- **Satisfies:** REQ-DATA-029, REQ-DATA-022
- **Gating:** REQ-DATA-029, REQ-DATA-022, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.data_assets_per_document_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: AssetName }`.
- **Result:** `DataReceipt::AssetDuplicated { asset, root, remap }` where `remap` is the `IdRemap` of references.md §3.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:validate.invalid_name`, `err:asset.limit_exceeded`, `err:validate.id_exhausted`.
- **Undo:** One undo step removes the copy. Counters allocated by the copy are not restored.
- **Surfaces:** MCP tool `asset_duplicate`; CLI `eidovra asset duplicate`. UI: the asset outliner's duplicate action binds to this command (UI owner, `_interfaces.md`).

Algorithm: references.md §3, steps 1 to 7. In particular, the id allocation order is stored nodes in DFS preorder of
the source tree, then bones, sockets, colliders and constraints, each in ascending source id order. Provenance of
every copied node becomes `Authored`. The copy is inserted with `generator_mounts` empty (a copy never carries a
mount, INV-DATA-032). Duplication of an asset with N copied entities advances the counter by N, and the command
fails with `err:validate.id_exhausted` before any change if the counter for the replica would overflow.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-029` |
| 5 | `name.invalid(Name)` | `err:validate.invalid_name` | `INV-DATA-006` |
| 6 | `map.len(assets(document(State, Project, Document))) >= limit.data_assets_per_document_max` | `err:asset.limit_exceeded` | `INV-DATA-031` |
| 7 | `id.counter_exhausted(State, Project, Replica, copy.entity_count(State, Project, Document, Asset))` | `err:validate.id_exhausted` | `REQ-DATA-022` |
| 8 | `true` | `ok(asset.duplicated_state(State, Project, Document, Asset, Name, Replica), AssetDuplicated(copy.asset(State, Replica), copy.root(State, Replica), copy.remap(State, Project, Document, Asset, Replica)), [])` | `REQ-DATA-022`, `AC-DATA-029.3`, `AC-DATA-029.4` |

The payload fields are the variables `Project`, `Document`, `Asset` and `Name`. The accessors of the rows are those of `asset.create` (the
state accessors are defined there and in project-document.md section 1). `copy.entity_count` is the number of ids the copy allocates: the stored
nodes, bones, sockets, colliders and constraints of the source. The copy cannot exceed `limit.data_nodes_per_asset_max`, because the source
does not, so no node-limit row is needed. Rows 6 and 7 follow the order of `asset.create`, the same allocation check.

### cmd:asset.rename — Change the name of an asset

- **Satisfies:** REQ-DATA-029, REQ-DATA-010
- **Gating:** REQ-DATA-029, REQ-DATA-010, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, name: AssetName }`.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:validate.invalid_name`.
- **Undo:** One undo step restores the previous name. The id does not change.
- **Surfaces:** MCP tool `asset_rename`; CLI `eidovra asset rename`. UI: the outliner's rename field binds to this command (UI owner, `_interfaces.md`).

Algorithm: set `asset.name`. A rename to the same name is a no-op (`ContentHash` unchanged).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-029` |
| 5 | `name.invalid(Name)` | `err:validate.invalid_name` | `INV-DATA-006` |
| 6 | `true` | `ok(asset.renamed_state(State, Project, Document, Asset, Name), data.none, [])` | `REQ-DATA-010`, `REQ-DATA-029` |

`asset.renamed_state` is the state with `asset.name` set to Name; when Name equals the stored name it is the input state. `name.invalid` and the
accessors are those of `asset.create`.

### cmd:asset.set_export_metadata — Set the export hints of an asset

- **Satisfies:** REQ-DATA-029, REQ-DATA-016, REQ-DATA-031
- **Gating:** REQ-DATA-029, REQ-DATA-016, REQ-DATA-031, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.exp_meta_bytes_max, limit.exp_meta_tags_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, export_meta: ExportMeta }`. `ExportMeta` is the payload type of EXP's
  component (`export/compile-pipeline.md`, `Component::ExportMeta`); DATA stores it and does not interpret it.
- **Result:** `DataReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found` (PER), `err:document.not_found` (PER), `err:asset.not_found`, `err:component.invalid_payload` (EXP's validator or a cross rule), `err:component.limit_exceeded` (payload size or count).
- **Undo:** One undo step restores the previous `ExportMeta` of the root, or removes it when there was none.
- **Surfaces:** MCP tool `asset_set_export_metadata`; CLI `eidovra asset set-export-metadata`. UI: the export panel's hint fields bind to this command (UI owner, `_interfaces.md`).

Algorithm (ADR-0218):

1. Gates (`operations.md` §1); the asset must be in `document.assets`.
2. The root node is `asset.root`. Its `ExportMeta` component is set to `export_meta`: added when absent, replaced when present, through the owner validation and limits of `component.add` (`commands-component.md`) for the key `ExportMeta`.
3. An identical value is a no-op (`ContentHash` unchanged). Validation of the asset must report no error.

`ExportMeta` carries the acceptance state that EXP's compile gate reads: its field `acceptance: AcceptanceState` (EXP,
`export/compile-pipeline.md` `type:ExportMeta`; the gate of its §4.1 step 2a reads the root node's value). DATA stores the
whole payload unchanged through component validation and does not interpret the field, so this command writes `acceptance`
with the rest of the payload. The argument that MCP accepts for it is aligned with that field (DEF-MCP-R2-130).
ADR-0218 §3 asked EXP for this field; EXP has added it, so this command needs no further change.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-DATA-034` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 4 | `\+ map.has(assets(document(State, Project, Document)), Asset)` | `err:asset.not_found` | `REQ-DATA-029` |
| 5 | `export.invalid(ExportMeta)` | `err:component.invalid_payload` | `REQ-DATA-016`, `ADR-0218` |
| 6 | `export.bytes(ExportMeta) > limit.exp_meta_bytes_max or array.len(tags(ExportMeta)) > limit.exp_meta_tags_max` | `err:component.limit_exceeded` | `REQ-DATA-016` |
| 7 | `export.same_as_stored(State, Project, Document, Asset, ExportMeta)` | `ok(State, data.none, [])` | `REQ-DATA-016` |
| 8 | `true` | `ok(export.metadata_set_state(State, Project, Document, Asset, ExportMeta), data.none, [])` | `REQ-DATA-016`, `ADR-0218` |

The payload fields are the variables `Project`, `Document`, `Asset` and `Meta` (the field `export_meta`). `export.invalid(Meta)` is true when
the owner validator of `ExportMeta` (EXP, `export/compile-pipeline.md`) or a cross rule rejects Meta, as the validator of `component.add` does.
`export.same_as_stored` is true when the root's stored `ExportMeta` equals Meta (step 3). `export.metadata_set_state` is the state of step 2 with
the root's `ExportMeta` component set to Meta. `export.bytes(Meta)` is the encoded size of Meta and `tags(Meta)` its tag list; the two bounds
`limit.exp_meta_bytes_max` and `limit.exp_meta_tags_max` are declared by `export/compile-pipeline.md` (EXP owns the payload type), and row 6 is
the refusal of either bound.

### REQ-DATA-029 — Asset commands create, delete, duplicate and rename assets within one document

- **Statement:** `asset.create`, `asset.delete`, `asset.duplicate` and `asset.rename` change only the document named in their payload, keep asset ids unique within the project (INV-DATA-024), apply the reference policies of references.md to the assets they touch, and leave every other asset unchanged.
- **Priority:** must

#### AC-DATA-029.1 — Created asset shape

- **Criterion:** For 10,000 `asset.create` commands with random valid names and tag sets, the created asset has exactly one node, the root id equals the node key, the root transform is the identity, its components are `Provenance` (Authored) plus `Semantic` only for non-empty tag sets, and `validate.asset` reports zero issues: 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, asset_fields,
        holds(data.node_count(data.created_asset(F)) == 1
            and root(data.created_asset(F)) == data.root_map_key(data.created_asset(F))
            and transform(root_node(data.created_asset(F))) == transform.identity()
            and provenance(root_node(data.created_asset(F))) == Authored()
            and component_keys(root_node(data.created_asset(F))) == (tags(F) == [] -> [Provenance()] ; [Provenance(), Semantic()])
            and array.len(validate.asset_issues(data.created_asset(F))) == 0)).
evidence := sampled(gen.AssetCreate, 10000).
```

#### AC-DATA-029.2 — Delete policy outcomes

- **Criterion:** For 10,000 generated documents, deleting an asset referenced by a scene placement (R17), an export profile root (R21), a scatter member of kind `Asset` (R33) or an object override content (R35) fails with `err:asset.in_use` whose `referrers` list equals the set of referencing rows of those four kinds, sorted by rule then id, and the state is unchanged; deleting an unreferenced asset removes its render bindings and generator mounts and leaves `validate.document` with zero errors: 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, asset_delete_case,
        (holds(data.is_referenced(C))
            => holds(cmd:asset.delete(project(C), document(C), asset(C), state(C)) == Err("asset.in_use")
                and data.error_referrers(cmd:asset.delete(project(C), document(C), asset(C), state(C))) == data.referencing_rows_sorted(C)
                and content_hash(state_after(C)) == content_hash(state(C))))
        & (holds((\+ data.is_referenced(C)))
            => holds(is_ok(cmd:asset.delete(project(C), document(C), asset(C), state(C)))
                and data.render_bindings_naming(state_after(C), asset(C)) == []
                and data.mounts_of_asset(state_after(C), asset(C)) == []
                and array.len(validate.document_errors(data.document_after(C))) == 0))).
evidence := sampled(gen.AssetDeleteCase, 10000).
```

#### AC-DATA-029.7 — Deletion of the target of a playback is refused

- **Criterion:** For 10,000 generated states in which `SessionState::animation` holds an `AnimPlayback` of the document whose target is `PlaybackTarget::Binding { asset }`, `asset.delete` of that asset returns `err:anim.in_use` with the detail `document`, and the state is unchanged (equal `ContentHash` of the project, equal session state), also when the asset has an `R17`, `R21`, `R33` or `R35` referrer (the playback check comes first); after `anim.stop` the same command on an unreferenced asset succeeds. A playback that targets another asset of the document does not block the deletion. Accuracy 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, playback_delete_case,
        (holds(data.playback_on_asset(C))
            => holds(cmd:asset.delete(project(C), document(C), asset(C), state(C)) == Err("anim.in_use")
                and data.error_detail(cmd:asset.delete(project(C), document(C), asset(C), state(C))) == "document"
                and content_hash(state_after(C)) == content_hash(state(C))
                and session(state_after(C)) ~~ session(state(C))))
        & (holds(data.playback_on_other_asset(C))
            => holds(not_err(cmd:asset.delete(project(C), document(C), asset(C), state(C)), "anim.in_use")))
        & (holds((\+ data.is_referenced(C)))
            => holds(is_ok(cmd:asset.delete(project(C), document(C), asset(C), data.after_anim_stop(state(C))))))).
evidence := sampled(gen.PlaybackDeleteCase, 10000).
```

#### AC-DATA-029.6 — Deletion leaves overrides and conflicts unchanged

- **Criterion:** For 10,000 generated documents in which override layers and conflicts anchor to nodes of an unreferenced asset, to the asset itself (Bone anchors) and to a render binding of the asset (Pixel anchors), `asset.delete` leaves `Document::overrides` and `Document::conflicts` byte-identical (equal canonical encoding of both maps, entry states included), `validate.document` reports zero errors although the layers hosted by the asset and by the removed bindings are now orphans, and the undo of the deletion restores the document `ContentHash`, in 100% of cases. The only later change to an entry is a state written by EDIT reconciliation, which is outside this command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, orphan_delete_case,
        holds(canon.encode(overrides(data.document_after(C))) == canon.encode(overrides(data.document_before(C)))
            and canon.encode(conflicts(data.document_after(C))) == canon.encode(conflicts(data.document_before(C)))
            and array.len(validate.document_errors(data.document_after(C))) == 0
            and data.document_hash(data.undo_of(C)) == data.document_hash(data.document_before(C)))).
evidence := sampled(gen.OrphanDeleteCase, 10000).
```

#### AC-DATA-029.3 — Duplicate separation

- **Criterion:** For 10,000 random assets, `asset.duplicate` yields an asset whose ids are all authored with the command's replica, whose `remap` is injective and covers every copied id, and no source id of the copied set appears in the copy (except in kept external fields), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, asset,
        holds(data.duplicate_ids_authored_by_command_replica(A)
            and data.duplicate_remap_injective(A)
            and data.duplicate_remap_covers_copied_ids(A)
            and array.len(data.copy_source_ids_outside_external(A)) == 0)).
evidence := sampled(gen.Asset, 10000).
```

#### AC-DATA-029.4 — Duplicate determinism

- **Criterion:** Running `asset.duplicate` twice from the same state with the same envelope yields equal states (equal `ContentHash`) in 100% of 10,000 trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, duplicate_case,
        holds(content_hash(data.duplicate_run(C, 1)) == content_hash(data.duplicate_run(C, 2)))).
evidence := sampled(gen.DuplicateCase, 10000).
```

#### AC-DATA-029.5 — Locator consistency after each command

- **Criterion:** After each of 100,000 random asset command sequences, a `locate` for every asset id returns the document holding it, and the locator rebuilt by `build_asset_locator` equals the one served by the cache (INV-DATA-024), with zero issues, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Seq, asset_command_run,
        holds(data.steps_locate_every_asset(Seq)
            and data.steps_locator_equals_cache(Seq)
            and array.len(data.steps_locator_issues(Seq)) == 0)).
evidence := sampled(gen.AssetCommandRun, 100000).
```

## Testing requirements

TEST-DATA-029 in `tests.md`.
