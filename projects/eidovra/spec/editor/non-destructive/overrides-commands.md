# EDIT `override.*` commands and queries

Owner: EDIT (namespace `override`, contracts §9.1). Command enum: `Command::Override(OverrideCommand)` (architecture/commands.md
§1). Every command here is a `Command` of the `Execute` mode and of the `DryRun` mode (contracts §4). Each one has the
standard gates of DATA `operations.md` §1: `err:validate.project_not_open`, `err:project.not_found` and
`err:document.not_found` (PER), and `err:validate.id_exhausted` when an id is allocated.

## 1. Payload and receipt types

### type:OverrideCommand — Payload enum of the `override` namespace

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum OverrideCommand {
    LayerCreate {
        project: Id<Project>,
        document: Id<Document>,
        #[user_authored]
        name: OverrideLayerName,
        host: OverrideHost,
    },
    LayerRename {
        project: Id<Project>,
        document: Id<Document>,
        layer: Id<OverrideLayer>,
        #[user_authored]
        name: OverrideLayerName,
    },
    LayerSetEnabled { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, enabled: bool },
    LayerDelete { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> },
    EntryAdd { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, input: OverrideEntryInput },
    EntrySet { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey, payload: OverridePayload },
    EntryRemove { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey },
    PixelPaint { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, binding: Id<RenderBinding>, frame: u32, patch: PixelPatch },
}
```

### type:PixelPatch — Payload of `override.pixel_paint`

- **Owner:** EDIT

```rust
/// The payload of `PixelPaint`: the part of a `PixelEdit` that the caller supplies (view_hash is taken from the state).
#[derive(Clone, Debug, PartialEq)]
pub struct PixelPatch {
    pub pixels: PixelBuffer,        // RAS, colour mode of the sprite; empty when mode is Clear
    pub coverage: RasterMask,       // RAS; non-empty
    pub mode: PixelMode,            // model.md §4 (PixelMode)
}
```

### type:EditReceipt — Result value of an EDIT command

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum EditReceipt {
    None,
    LayerCreated { layer: Id<OverrideLayer> },
    EntryAdded { layer: Id<OverrideLayer>, entry: OverrideEntryKey, state: EntryState },
    EntryChanged { layer: Id<OverrideLayer>, entry: OverrideEntryKey, state: EntryState },
    PixelPainted { layer: Id<OverrideLayer>, entry: OverrideEntryKey, state: EntryState, tiles_written: u32 },
    /// Returned by `conflict.*` and `override.*` commands that resolve or change entries.
    Reconciled { changed: bool, conflicts_opened: u32, conflicts_closed: u32 },
    /// Returned by `bake.*` commands (bake.md).
    Baked { baked_nodes: u32, layers_removed: u32, detached: Option<DetachedFrame> },
}
```

### type:OverrideQuery — Payload enum of the `override` queries

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum OverrideQuery {
    LayerList { project: Id<Project>, document: Id<Document>, host: Option<OverrideHost> },
    LayerGet { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> },
    EffectiveTrace { project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> },
    Dependencies { project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey },
    EffectiveHash { project: Id<Project>, document: Id<Document>, asset: Id<Asset> },
}
```

### type:LayerSummary — One row of `qry:override.layer_list`

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct LayerSummary {
    pub layer: Id<OverrideLayer>,
    #[user_authored]
    pub name: OverrideLayerName,
    pub host: OverrideHost,
    pub enabled: bool,
    pub entry_count: u32,        // entries of the layer
    pub parked_count: u32,       // entries with state Parked
    pub open_conflicts: u32,     // conflicts whose `layer` is this layer
}
```

### type:TraceLine — One line of `qry:override.effective_trace`

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct TraceLine {
    pub tier: Tier,                          // precedence.md §1
    pub layer: Option<Id<OverrideLayer>>,    // None for tier 0 and tier 1
    pub entry: Option<OverrideEntryKey>,     // None for tier 0 and tier 1
    pub state: Option<EntryState>,           // None for tier 0 and tier 1
    pub attribute: SmolStr,                  // the attribute name; for tier 1 the parameter name
}
```

## 2. Commands

### cmd:override.layer_create — Create an override layer on a host

- **Satisfies:** REQ-EDIT-001, REQ-EDIT-002
- **Gating:** REQ-EDIT-001, REQ-EDIT-002, REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, name: OverrideLayerName, host: OverrideHost }`.
- **Result:** `EditReceipt::LayerCreated { layer }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:validate.invalid_name`, `err:override.target_not_found` (the host asset, binding or scene object is absent from the document or project), `err:override.limit_exceeded` (`limit` = `layers`), `err:validate.id_exhausted`.
- **Undo:** One step restores the document without the layer. The id counter is not restored (REQ-DATA-028).
- **Surfaces:** MCP tool `override_layer_create`; CLI `eidovra override layer create`. UI: `ui:control.document_hierarchy.override_layer_new` (the "New layer" button of the Override layers group of `ui:panel.document_hierarchy`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ override.name_valid(Name)` | `err:validate.invalid_name` | `REQ-EDIT-001` |
| 5 | `\+ override.host_exists(State, Project, Document, Host)` | `err:override.target_not_found` | `AC-EDIT-001.1` |
| 6 | `override.layer_limit_reached(State, Document)` | `err:override.limit_exceeded` | `AC-EDIT-001.3`, `REQ-EDIT-023` |
| 7 | `alloc.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 8 | `true` | `ok(override.layer_added_state(State, Document, Replica, Name, Host), LayerCreated(override.new_layer_id(State, Replica)), [])` | `REQ-EDIT-001`, `REQ-EDIT-022` |

Algorithm:
1. Gates. The host must exist: for `Asset`, the asset is in `document.assets`; for `Binding`, it is in `document.render_bindings`; for `SceneObject`, the scene object is in a scene of the project.
2. If `document.overrides.len() >= MAX_LAYERS_PER_DOCUMENT`, return `err:override.limit_exceeded`.
3. `(id, project) = alloc_authored::<OverrideLayer>(&state.project, envelope.replica)?` (DATA identity.md §4.1; `err:validate.id_exhausted`). The layer is `{ id, name, host, enabled: true, entries: {}, next_entry_key: {} }` (no replica counter yet; a counter starts at 1 when its replica first adds an entry).
4. Insert into `document.overrides`. Run post-transition reconciliation (reconciliation.md §1); an empty layer produces no conflict.

### cmd:override.layer_rename — Change the name of a layer

- **Satisfies:** REQ-EDIT-001
- **Gating:** REQ-EDIT-001, REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, name: OverrideLayerName }`.
- **Result:** `EditReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:validate.invalid_name`.
- **Undo:** restores the previous name.
- **Surfaces:** MCP `override_layer_rename`; CLI `eidovra override layer rename`. UI: `ui:control.document_hierarchy.override_layer_name` (the name field of a layer row of `ui:panel.document_hierarchy`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-001` |
| 6 | `\+ override.name_valid(Name)` | `err:validate.invalid_name` | `REQ-EDIT-001` |
| 7 | `true` | `ok(override.renamed_state(State, Document, Layer, Name), EditNone(), [])` | `REQ-EDIT-001`, `REQ-EDIT-022` |

### cmd:override.layer_set_enabled — Enable or disable a layer

- **Satisfies:** REQ-EDIT-001, REQ-EDIT-004
- **Gating:** REQ-EDIT-001, REQ-EDIT-004, REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, enabled: bool }`.
- **Result:** `EditReceipt::Reconciled { .. }`. Setting the current value is a no-op with `changed = false`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`.
- **Undo:** restores the previous flag.
- **Surfaces:** MCP `override_layer_set_enabled`; CLI `eidovra override layer enable|disable`. UI: `ui:control.document_hierarchy.override_layer_enabled` (the visibility toggle of a layer row of `ui:panel.document_hierarchy`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-001` |
| 6 | `layer.flag_unchanged(State, Document, Layer, Enabled)` | `ok(State, Reconciled(false, 0, 0), [])` | `REQ-EDIT-001` |
| 7 | `true` | `ok(override.enabled_state(State, Document, Layer, Enabled), Reconciled(true, 0, 0), [])` | `REQ-EDIT-001`, `REQ-EDIT-004` |

Algorithm: set `enabled`; run reconciliation. Conflicts are unchanged by the flag alone, because disabled entries still resolve
(reconciliation.md §8). The effective tree changes and therefore `EffectiveHash` changes (model.md §9.1).

### cmd:override.layer_delete — Delete a layer and its entries

- **Satisfies:** REQ-EDIT-001, REQ-EDIT-022
- **Gating:** REQ-EDIT-001, REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> }`.
- **Result:** `EditReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`.
- **Undo:** restores the layer with all entries, records and conflicts, as they were in the previous revision.
- **Surfaces:** MCP `override_layer_delete`; CLI `eidovra override layer delete`. UI: `ui:control.document_hierarchy.override_layer_delete` (the "Delete layer" button of a layer row of `ui:panel.document_hierarchy`, behind its confirmation).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-001` |
| 6 | `true` | `ok(override.layer_removed_state(State, Document, Layer), EditNone(), [])` | `REQ-EDIT-001`, `REQ-EDIT-022` |

Algorithm: remove the layer from `document.overrides`; remove every conflict whose `layer` is this layer; run reconciliation.
Deleting a layer never bakes its entries; to keep an edit as authored data, use `bake.layer` first (bake.md §4).

### cmd:override.entry_add — Add a geometry, transform, surface or pixel-anchored entry

- **Satisfies:** REQ-EDIT-002, REQ-EDIT-003, REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-023
- **Gating:** REQ-EDIT-001, REQ-EDIT-002, REQ-EDIT-003, REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, input: OverrideEntryInput }`. Pixel payloads are refused here (`err:override.anchor_incompatible`); they use `override.pixel_paint`.
- **Result:** `EditReceipt::EntryAdded { layer, entry, state }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.target_not_found` (the layer's host no longer exists), `err:override.anchor_incompatible` (model.md §6.2), `err:override.host_mismatch` (the anchor does not belong to the layer's host, model.md §6.2), `err:override.anchor_unresolved` (the anchor does not resolve in the `BaseTree` of the host asset, which for an Object or Surface node also covers a node that is not the host's), `err:override.requires_mesh`, `err:override.surface_invalid` (also `reason` = `centre_not_covered`: for a Geometry payload, the centre `mesh_surface_point` of the anchor fails on the tier-0 mesh although the part exists, so that the entry is refused and never created Parked, step 3a), `err:override.transform_invalid`, `err:override.radius_out_of_range`, `err:override.delta_out_of_range`, `err:override.limit_exceeded` (`limit` = `entries`, `document_entries`, `geometry_per_node` or `surface_per_node`), `err:override.output_unavailable` (the generator output of the anchor's instance is not in the derived store; the caller requests the evaluation job first).
- **Undo:** removes the entry; the entry key is not reused (INV-EDIT-002).
- **Surfaces:** MCP `override_entry_add`; CLI `eidovra override entry add`. UI: `ui:control.viewport.override_gizmo_commit` (the commit of the transform gizmo of `ui:panel.viewport` while an override layer is active) and `ui:control.surface_inspector.override_entry_create` (the `Add override` button of `ui:panel.surface_inspector`); both send this command (`panel-registry-edit-controls.md` §4, REQ-UI-148).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-001` |
| 6 | `override.host_absent(State, Project, Document, Layer)` | `err:override.target_not_found` | `AC-EDIT-001.5` |
| 7 | `override.base_tree_output_missing(State, Document, Layer)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 8 | `override.anchor_incompatible(State, Document, Layer, Input)` | `err:override.anchor_incompatible` | `AC-EDIT-003.1` |
| 9 | `override.host_mismatch(State, Document, Layer, Input)` | `err:override.host_mismatch` | `REQ-EDIT-003` |
| 10 | `override.surface_payload_invalid(Input)` | `err:override.surface_invalid` | `AC-EDIT-008.2`, `AC-EDIT-008.3`, `AC-EDIT-002.3` |
| 11 | `override.transform_invalid(Input)` | `err:override.transform_invalid` | `AC-EDIT-007.2` |
| 12 | `override.radius_invalid(Input)` | `err:override.radius_out_of_range` | `REQ-EDIT-006` |
| 13 | `override.delta_invalid(Input)` | `err:override.delta_out_of_range` | `REQ-EDIT-007` |
| 14 | `\+ override.anchor_resolves(State, Document, Layer, Input)` | `err:override.anchor_unresolved` | `REQ-EDIT-002` |
| 15 | `override.geometry_without_mesh(State, Document, Layer, Input)` | `err:override.requires_mesh` | `REQ-EDIT-006` |
| 16 | `override.centre_not_covered(State, Document, Layer, Input)` | `err:override.surface_invalid` | `AC-EDIT-006.5` |
| 17 | `override.entry_limit_reached(State, Document, Layer, Input)` | `err:override.limit_exceeded` | `AC-EDIT-006.4`, `REQ-EDIT-023` |
| 18 | `true` | `ok(override.entry_added_state(State, Document, Layer, Input, Replica), EntryAdded(Layer, override.new_entry_key(State, Replica, Layer), 'Active'), [])` | `REQ-EDIT-002`, `REQ-EDIT-022` |

Algorithm:
1. Gates. The host of the layer must exist (else `target_not_found`). The asset of the anchor is the host asset: for an Object or Surface anchor no other asset is searched (model.md §6.2). Compute `base_tree` of the host asset (precedence.md §3.1); missing output gives `output_unavailable`.
2. Check the compatibility table and the host identity rule (model.md §6.2: `anchor_incompatible`, then `host_mismatch`), and the payload validation of model.md §4 and §6.1.
3. Resolve the anchor in `base_tree`: for Object and Surface anchors the node must be a key of its nodes; for Surface the part must exist; for Bone the bone must be in the skeleton of the host asset, and for World the scene object must exist. Otherwise `anchor_unresolved`.
   3a. For a Geometry payload, evaluate the centre `c := mesh_surface_point(M0(node), part, u, v)` on the tier-0 mesh `M0(node)` of `base_tree` (precedence.md §3.2 step 2b, the same call and the same mesh as the composition). A failure, which with the part present means that `(u, v)` is covered by no triangle of the part (GEO `err:geometry.surface_invalid`), is refused with `err:override.surface_invalid` (`reason` = `centre_not_covered`). Nothing is stored and no conflict is created: `entry_add` never creates a Parked entry (DEF-EDIT-R11-300). Every Active Geometry entry therefore has an evaluable centre on the tier-0 mesh at the time it is added.
4. Limits: count the layer's entries, the document's entries, and the active geometry or surface entries of the anchor node.
5. `counter := layer.next_entry_key[envelope.replica]` (1 when absent); `key := OverrideEntryKey { replica: envelope.replica, counter }`; `next_entry_key[envelope.replica] := counter + 1` (ADR-0509). Entry: `{ key, anchor, payload, state: Active, record }` where `record` is the current `AnchorRecord` of the anchor (for a generated node, its `DerivationKey`; for a Surface anchor, the part's SurfaceKind and the extent, which is the stretch baseline; on a generated node with a `Mesh` body also the `raw` of the surface, reconciliation.md §2.1).
6. Run reconciliation; the new entry resolves by construction (the anchor was resolved in step 3, and for a Geometry payload the centre was evaluated in step 3a on the same `BaseTree`), so no conflict is created (INV-EDIT-005). A later regeneration that makes the centre unevaluable parks the entry through reconciliation.md §2 (`PartRemoved` or `NoGeometry`).

Every command of this file that runs reconciliation may also return `err:validate.id_exhausted` when a conflict id cannot be allocated
(reconciliation.md §1). There is no conflict-count refusal (ADR-0518).

### cmd:override.entry_set — Replace the payload of an entry

- **Satisfies:** REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-022
- **Gating:** REQ-EDIT-001, REQ-EDIT-006, REQ-EDIT-007, REQ-EDIT-008, REQ-EDIT-012, REQ-EDIT-014, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey, payload: OverridePayload }`. The anchor is not changed; use `conflict.reanchor` to move an entry.
- **Result:** `EditReceipt::EntryChanged { layer, entry, state }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.entry_not_found`, `err:override.target_not_found` (the layer's host no longer exists), `err:override.anchor_incompatible` (the new payload kind differs from the anchor's space, or the payload kind itself changed, which is not allowed), `err:override.host_mismatch` (the stored anchor of the entry is not the host's; reachable only in a document that was merged or imported), `err:override.surface_invalid`, `err:override.transform_invalid`, `err:override.radius_out_of_range` and `err:override.delta_out_of_range` (the payload errors of `entry_add`; the anchor-dependent refusals of `entry_add` are not raised here, step 2 of the algorithm), and `err:validate.id_exhausted` (derived: the reconciliation of step 4 may open a conflict).
- **Undo:** restores the previous payload and record.
- **Surfaces:** MCP `override_entry_set`; CLI `eidovra override entry set`. UI: `ui:control.surface_inspector.override_entry_value` (the value fields of `ui:panel.surface_inspector` for a part that has an entry on the active layer; `panel-registry-edit-controls.md` §4, REQ-UI-148).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-022` |
| 6 | `\+ override.entry_exists(State, Document, Layer, Entry)` | `err:override.entry_not_found` | `REQ-EDIT-022` |
| 7 | `override.host_absent(State, Project, Document, Layer)` | `err:override.target_not_found` | `AC-EDIT-001.5` |
| 8 | `override.payload_incompatible(State, Document, Layer, Entry, Payload)` | `err:override.anchor_incompatible` | `AC-EDIT-003.1` |
| 9 | `override.stored_anchor_not_host(State, Document, Layer, Entry)` | `err:override.host_mismatch` | `REQ-EDIT-003` |
| 10 | `override.surface_payload_invalid(Payload)` | `err:override.surface_invalid` | `AC-EDIT-008.2`, `AC-EDIT-008.3` |
| 11 | `override.transform_invalid(Payload)` | `err:override.transform_invalid` | `AC-EDIT-007.2` |
| 12 | `override.radius_invalid(Payload)` | `err:override.radius_out_of_range` | `REQ-EDIT-006` |
| 13 | `override.delta_invalid(Payload)` | `err:override.delta_out_of_range` | `REQ-EDIT-007` |
| 14 | `alloc.exhausted(State, Replica, override.entry_set_new_id_count(State, Document, Layer, Entry))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 15 | `true` | `ok(override.entry_set_state(State, Document, Layer, Entry, Payload, Replica), EntryChanged(Layer, Entry, override.entry_state_after(State, Document, Layer, Entry, Payload)), [])` | `AC-EDIT-014.5`, `REQ-EDIT-022` |

Algorithm:
1. Gates. The entry exists.
2. Validate the new payload. For an Active entry the rules are those of `entry_add` with the anchor resolved. For a
   Parked entry the anchor is unresolved by definition, so the anchor is not required to resolve: the payload rules of
   model.md §4 and §6.1 run, and the compatibility of the payload with the anchor's space and host (model.md §6.2) is
   checked. Anchor-dependent refusals (`requires_mesh`, `anchor_unresolved`) are not raised here; reconciliation decides them.
3. Replace `payload`. If the entry is Active, `record` is refreshed by the acceptance rule of reconciliation.md §2.1.
   `last_good` of a parked entry is not changed (reconciliation.md §4.2).
4. Run reconciliation. If it now resolves the anchor and the payload, the entry becomes Active and its conflict closes in
   the same transaction (reconciliation.md §4.1). If it does not, the entry stays Parked with an updated conflict.
   AC-EDIT-014.5 checks both outcomes.

### cmd:override.entry_remove — Remove an entry

- **Satisfies:** REQ-EDIT-022, REQ-EDIT-013
- **Gating:** REQ-EDIT-012, REQ-EDIT-013, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey }`.
- **Result:** `EditReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.entry_not_found`.
- **Undo:** restores the entry and its conflict, if it had one.
- **Surfaces:** MCP `override_entry_remove`; CLI `eidovra override entry remove`. UI: `ui:control.document_hierarchy.override_entry_delete` (the delete action of an entry row inside an expanded layer).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-022` |
| 6 | `\+ override.entry_exists(State, Document, Layer, Entry)` | `err:override.entry_not_found` | `REQ-EDIT-013` |
| 7 | `true` | `ok(override.entry_removed_state(State, Document, Layer, Entry), EditNone(), [])` | `REQ-EDIT-022`, `REQ-EDIT-013` |

Algorithm: remove the entry and any conflict for `(layer, entry)`; run reconciliation. For a parked entry the same effect is
`conflict.discard` (conflicts-commands.md).

### cmd:override.pixel_paint — Write pixels into the pixel entry of one binding frame

- **Satisfies:** REQ-EDIT-009, REQ-EDIT-003, REQ-EDIT-023
- **Gating:** REQ-EDIT-001, REQ-EDIT-003, REQ-EDIT-009, REQ-EDIT-012, REQ-EDIT-018, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, binding: Id<RenderBinding>, frame: Id<Frame>, patch: PixelPatch }`.
- **Result:** `EditReceipt::PixelPainted { layer, entry, state, tiles_written }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.target_not_found` (the binding is absent from the document, or the layer's host binding no longer exists; DEF-EDIT-R1-022: this is the only code for an absent binding), `err:override.host_mismatch` (the `binding` is not the host of the layer), `err:override.frame_out_of_range`, `err:override.pixel_outside_view` (a covered pixel lies outside the view raster), `err:override.pixel_mode_mismatch` (the patch colour mode differs from the sprite mode, or `Clear` has non-empty pixels), `err:override.pixel_view_mismatch` (the layer's pixel entry for this binding frame is parked with `ViewChanged`; it must be resolved first, conflicts-commands.md), `err:override.pixel_entry_parked` (the layer's pixel entry for this binding frame is parked with any other kind; `kind` is named in the details; resolve it first with `conflict.keep` or `conflict.discard`), `err:override.limit_exceeded` (`limit` = `pixel_per_layer`, `pixel_tiles` or `document_entries`).
- **Undo:** restores the entry as it was: its pixels, coverage, view hash and state, or its absence.
- **Surfaces:** MCP `override_pixel_paint`; CLI `eidovra override pixel paint`. UI: `ui:control.viewport.override_pixel_target` (the draw target of the pixel editor of `ui:panel.viewport` when it is an override layer; `panel-registry-edit-controls.md` §4, REQ-UI-148; ASE cross-area need ASE-2 in `_interfaces.md`). Tools of the pixel editor (brushes, fill, selections) compute the patch and send one `pixel_paint` per stroke.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-009` |
| 6 | `override.layer_host_not_binding(State, Document, Layer, Binding)` | `err:override.host_mismatch` | `AC-EDIT-001.5` |
| 7 | `\+ render_binding.exists(State, Document, Binding) or override.layer_host_binding_absent(State, Document, Layer)` | `err:override.target_not_found` | `REQ-EDIT-009` |
| 8 | `\+ frame.in_range(State, Document, Binding, Frame)` | `err:override.frame_out_of_range` | `AC-EDIT-009.6` |
| 9 | `patch.mode_mismatch(State, Document, Patch)` | `err:override.pixel_mode_mismatch` | `REQ-EDIT-009` |
| 10 | `patch.covered_outside_view(State, Document, Binding, Patch)` | `err:override.pixel_outside_view` | `REQ-EDIT-009` |
| 11 | `pixel.entry_parked_view_changed(State, Document, Layer, Binding, Frame)` | `err:override.pixel_view_mismatch` | `AC-EDIT-009.3` |
| 12 | `pixel.entry_parked_other(State, Document, Layer, Binding, Frame)` | `err:override.pixel_entry_parked` | `AC-EDIT-009.3` |
| 13 | `pixel.new_entry_layer_limit_reached(State, Document, Layer)` | `err:override.limit_exceeded` | `REQ-EDIT-023` |
| 14 | `pixel.new_entry_document_limit_reached(State, Document)` | `err:override.limit_exceeded` | `REQ-EDIT-023` |
| 15 | `pixel.merged_tiles_exceed(State, Document, Layer, Binding, Frame, Patch)` | `err:override.limit_exceeded` | `REQ-EDIT-023` |
| 16 | `true` | `ok(override.pixel_painted_state(State, Document, Layer, Binding, Frame, Patch, Replica), PixelPainted(Layer, override.pixel_entry_key(State, Document, Layer, Binding, Frame), 'Active', pixel.tiles_written(State, Document, Layer, Binding, Frame, Patch)), [])` | `REQ-EDIT-009`, `REQ-EDIT-022` |

Algorithm:
1. Gates. The layer's host must be `Binding(binding)` (else `host_mismatch`), and the binding must be in the document (else `target_not_found`); `frame` inside the inclusive `RenderBinding::frame_range` `[first, last]` of the binding (REN `FrameRange`, else `frame_out_of_range`; model.md §6.2); the sprite's colour mode must be the patch's mode (else `pixel_mode_mismatch`); the current view hash is `view_hash(binding)` (model.md §9.1). A `Clear` patch must have empty `pixels`; a `Replace` patch must have pixels for every covered tile (RAS).
2. Find the pixel entry of `(layer, binding, frame)`. INV-EDIT-003 guarantees at most one.
3. If none: create it with `payload = Pixel(PixelEdit { view_hash, pixels, coverage })`, `anchor = Pixel { binding, frame }`, state Active, and the next key of the envelope's replica (as `entry_add` step 5). Check `MAX_PIXEL_EDITS_PER_LAYER` first.
4. If one exists and is Parked: `ViewChanged` gives `pixel_view_mismatch`; any other kind gives `pixel_entry_parked` (DEF-EDIT-R1-022). Nothing is written.
5. If one exists and is Active: its `view_hash` equals the current `view_hash` (reconciliation guarantees it). Merge the patch: for each pixel in `patch.coverage`, the stored value becomes the patch value (Replace) or the transparent value (Clear); the coverage becomes the union. The merged tile count is checked against `MAX_PIXEL_TILES_PER_EDIT`.
6. Tiles are written in ascending `TileCoord` order (RAS). `tiles_written` is the number of tiles of the merged `pixels` that differ from the stored value before the command.
7. Run the pixel-scoped reconciliation of reconciliation.md §1 step 4 (Pixel entries stay Active; no `EffectiveAsset` is recomputed).

A `Clear` patch writes the transparent value into `pixels` for each covered pixel, so the stored entry never needs a mode:
`pixels` holds the value to show for every pixel in `coverage` (precedence.md §5).

Dependencies are a query, not a command (§3).

## 3. Queries

### qry:override.layer_list — List layers

- **Satisfies:** REQ-EDIT-001, REQ-EDIT-016
- **Gating:** REQ-EDIT-001, REQ-EDIT-016, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, host: Option<OverrideHost> }`.
- **Result:** `Vec<LayerSummary>` in ascending layer id order, (`type:LayerSummary`).
- **Errors:** `err:project.not_found`, `err:document.not_found`. Queries on a project that is not open still answer (DATA ADR-0152).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `true` | `ok(override.layer_summaries(State, Document, Host))` | `REQ-EDIT-016`, `AC-EDIT-016.3` |

### qry:override.layer_get — Read one layer

- **Satisfies:** REQ-EDIT-001, REQ-EDIT-016
- **Gating:** REQ-EDIT-001, REQ-EDIT-016, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer> }`.
- **Result:** the `OverrideLayer` value, with `layer_hash` (model.md §9.1).
- **Errors:** `err:override.layer_not_found`, `err:project.not_found`, `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-001` |
| 4 | `true` | `ok(override.layer_value(State, Document, Layer))` | `REQ-EDIT-016` |

### qry:override.effective_trace — Which tier sets each attribute of one node

- **Satisfies:** REQ-EDIT-004, REQ-EDIT-005
- **Gating:** REQ-EDIT-004, REQ-EDIT-005, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node> }`.
- **Result:** `Vec<TraceLine>` (`type:TraceLine`). Lines are in ascending tier order, then layer and entry key order. Tier 0 has no layer. Tier 1 lines name the SYN instance and its overridden parameters (`attribute` is the parameter name).
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:override.output_unavailable`, `err:node.not_found` (DATA), `err:asset.not_found` (DATA).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-EDIT-004` |
| 4 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-EDIT-005` |
| 5 | `override.output_missing(State, Document, Asset)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 6 | `true` | `ok(override.trace_lines(State, Document, Asset, Node))` | `AC-EDIT-004.3`, `REQ-EDIT-004` |

Use: the inspector shows the trace of an attribute, so an author sees which value wins and why (REQ-EDIT-004).

### qry:override.dependencies — Dependencies of one entry

- **Satisfies:** REQ-EDIT-016
- **Gating:** REQ-EDIT-016, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey }`.
- **Result:** `Vec<Dependency>` in ascending order (precedence.md §7).
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:override.layer_not_found`, `err:override.entry_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-016` |
| 4 | `\+ override.entry_exists(State, Document, Layer, Entry)` | `err:override.entry_not_found` | `REQ-EDIT-016` |
| 5 | `true` | `ok(override.dependency_list(State, Document, Layer, Entry))` | `AC-EDIT-016.1` |

### qry:override.effective_hash — Content hash of one effective asset

- **Satisfies:** REQ-EDIT-005, REQ-EDIT-026
- **Gating:** REQ-EDIT-005, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `ContentHash` (model.md §9.1).
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:override.output_unavailable`, `err:asset.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-EDIT-005` |
| 4 | `override.output_missing(State, Document, Asset)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 5 | `true` | `ok(override.effective_hash_of(State, Document, Asset))` | `REQ-EDIT-005`, `REQ-EDIT-026` |

## 4. Surfaces summary

| Command | MCP tool | CLI |
|---|---|---|
| `cmd:override.layer_create` | `override_layer_create` | `eidovra override layer create` |
| `cmd:override.layer_rename` | `override_layer_rename` | `eidovra override layer rename` |
| `cmd:override.layer_set_enabled` | `override_layer_set_enabled` | `eidovra override layer enable` / `disable` |
| `cmd:override.layer_delete` | `override_layer_delete` | `eidovra override layer delete` |
| `cmd:override.entry_add` | `override_entry_add` | `eidovra override entry add` |
| `cmd:override.entry_set` | `override_entry_set` | `eidovra override entry set` |
| `cmd:override.entry_remove` | `override_entry_remove` | `eidovra override entry remove` |
| `cmd:override.pixel_paint` | `override_pixel_paint` | `eidovra override pixel paint` |

MCP tool and CLI names are generated from the registry (ADR-0010; DATA identity table §8 of `_interfaces.md` rule). Queries use
`override_layer_list`, `override_layer_get`, `override_effective_trace`, `override_dependencies`, `override_effective_hash`.

## Drift, scope and property overrides (WG-6849, ADR-1514)

The four commands below complete `architecture/derived-content.md` §5.3, §6.3 and §6.4 for the Overrides panel (`ui:panel.overrides`). Property overrides of instances are the overlay entries of `environments/composition.md`; `override.property_*` act on an `Orphaned` overlay entry through the overlay commands' storage and add no second payload class.

### cmd:override.accept_drift — Rebase a drifted correction onto the new product

- **Satisfies:** REQ-ARCH-206
- **Gating:** REQ-ARCH-206, REQ-EDIT-012, REQ-EDIT-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey }`.
- **Result:** `EditReceipt::Reconciled { .. }`; the entry is `Active` and its `base_region_hash` is the hash of the new region; its pixels are unchanged.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.entry_not_found`, `err:override.not_drifted`.
- **Undo:** restores the previous `base_region_hash` and state `Drifted`.
- **Surfaces:** MCP `override_accept_drift`; CLI `eidovra override accept-drift`; UI: the Accept action of `ui:panel.overrides`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-ARCH-206` |
| 6 | `\+ override.entry_exists(State, Document, Layer, Entry)` | `err:override.entry_not_found` | `REQ-ARCH-206` |
| 7 | `\+ override.entry_drifted(State, Document, Layer, Entry)` | `err:override.not_drifted` | `REQ-ARCH-206` |
| 8 | `true` | `ok(override.drift_accepted_state(State, Document, Layer, Entry), EditReconciled(), [])` | `REQ-ARCH-206` |
### cmd:override.scope_change — Move a correction between the definition and one instance

- **Satisfies:** REQ-ARCH-206
- **Gating:** REQ-ARCH-206, REQ-EDIT-012, REQ-EDIT-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, layer: Id<OverrideLayer>, entry: OverrideEntryKey, scope: CorrectionScope }`.
- **Result:** `EditReceipt::Reconciled { .. }`; the entry has the new scope and the anchor of that scope (derived-content.md §6.4).
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:document.not_open` (the standard gates), `err:override.layer_not_found`, `err:override.entry_not_found`, `err:override.anchor_unresolved`, `err:override.invalid_target_stage`.
- **Undo:** restores the previous scope and anchor.
- **Surfaces:** MCP `override_scope_change`; CLI `eidovra override scope`; UI: the scope toggle of `ui:panel.overrides` and of the tool options.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 5 | `\+ override_layer.exists(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-ARCH-206` |
| 6 | `\+ override.entry_exists(State, Document, Layer, Entry)` | `err:override.entry_not_found` | `REQ-ARCH-206` |
| 7 | `\+ override.stage_allowed(State, Document, Layer, Entry)` | `err:override.invalid_target_stage` | `REQ-ARCH-206` |
| 8 | `\+ override.scope_anchor_resolves(State, Document, Layer, Entry, Scope)` | `err:override.anchor_unresolved` | `REQ-ARCH-206` |
| 9 | `true` | `ok(override.scope_changed_state(State, Document, Layer, Entry, Scope), EditReconciled(), [])` | `REQ-ARCH-206` |
### cmd:override.property_rebind — Re-point an orphaned property override to a new path

- **Satisfies:** REQ-ARCH-204
- **Gating:** REQ-ARCH-204, REQ-EDIT-012, REQ-EDIT-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, holder: ObjectRef, path: SmolStr, new_path: SmolStr }`.
- **Result:** `EditReceipt::Reconciled { .. }`; the overlay entry at `path` now sits at `new_path` and is no longer `Orphaned`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:document.not_open` (the standard gates), `err:override.property_not_orphaned`, `err:override.property_path_invalid`.
- **Undo:** moves the entry back and re-orphans it.
- **Surfaces:** MCP `override_property_rebind`; CLI `eidovra override property-rebind`; UI: the Rebind action of `ui:panel.overrides`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 5 | `\+ override.property_orphaned(State, Document, Holder, Path)` | `err:override.property_not_orphaned` | `REQ-ARCH-204` |
| 6 | `\+ override.property_path_valid(State, Document, Holder, Path, NewPath)` | `err:override.property_path_invalid` | `REQ-ARCH-204` |
| 7 | `true` | `ok(override.property_rebound_state(State, Document, Holder, Path, NewPath), EditReconciled(), [])` | `REQ-ARCH-204` |
### cmd:override.property_discard — Delete an orphaned property override

- **Satisfies:** REQ-ARCH-204
- **Gating:** REQ-ARCH-204, REQ-EDIT-012, REQ-EDIT-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, holder: ObjectRef, path: SmolStr }`.
- **Result:** `EditReceipt::None`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found`, `err:document.not_open` (the standard gates), `err:override.property_not_orphaned`.
- **Undo:** restores the orphaned entry.
- **Surfaces:** MCP `override_property_discard`; CLI `eidovra override property-discard`; UI: the Discard action of `ui:panel.overrides`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 5 | `\+ override.property_orphaned(State, Document, Holder, Path)` | `err:override.property_not_orphaned` | `REQ-ARCH-204` |
| 6 | `true` | `ok(override.property_discarded_state(State, Document, Holder, Path), EditNone(), [])` | `REQ-ARCH-204` |
