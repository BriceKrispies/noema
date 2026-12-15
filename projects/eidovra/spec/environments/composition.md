# Scene composition: hierarchy, shared instances, overlays, nested scenes and templates

Owner: ENV. Decisions: ADR-1450 (one overlay model for instances, variants and templates), ADR-1451 (composition by reference,
never by copy), ADR-1452 (the composition graph is acyclic and bounded). Extends `model-scene.md` (the flat scene) and
`commands-scene.md`; the flat scene of those files is the special case with no group, no nested scene, no overlay and no lineage.
Contract basis: contracts §3 (state layers), §6 (identity), §12 (seeds). Requirements: REQ-ENV-130 to REQ-ENV-136.

**Shared model (WG-6849 integration, ADR-1513).** The per-instance `corrections` layer of §7 is the scope `Instance` of `architecture/derived-content.md` §6.4; a shared definition change reaches every holder by the single-transition rule of that file (REQ-ARCH-204), and orphaned instance overrides follow its ranked resolution (REQ-ARCH-205).

## 1. Purpose and terms

A scene is built from assets that stay independent documents' values. Placing an asset never copies it: the placement names the
asset (`AssetRef`, row R17), and every scene that names the asset shows the asset's current value. This file defines the four
mechanisms that make that usable for an artist and keeps them one mechanism:

- **Hierarchy.** An authored scene object may have a parent group, so a set of placements moves, hides and is overridden together.
- **Instance.** A placement of an asset or of a nested scene, with an overlay of per-instance property overrides.
- **Nested scene.** A scene placed inside another scene as one object, by reference.
- **Template.** A scene that other scenes derive from, inheriting its objects and overriding or extending them.

- **Overlay** (`term:overlay`): A sparse set of property overrides, keyed by property path, applied over an inherited value; the one inheritance and override representation of instances, asset variants and derived scenes.
- **Lineage** (`term:lineage`): The pair of a base (an asset or a scene) and the overlay applied over it, stored on the value that inherits.
- **Instance** (`term:instance`): A placement of an asset or of a nested scene in a scene, carrying an overlay.
- **Scene template** (`term:scene-template`): A scene that is the base of the lineage of another scene.

`Overlay` is not EDIT's `OverrideLayer` (`term:override-layer`). An overlay overrides declared, typed properties of an entity by
path. An override layer holds manual edits of generated pixels and nodes, anchored and reconciled by EDIT. They compose (§7):
an overlay entry may carry a reference to an override layer (`PropValue::Layer`), which is how a per-instance pixel correction is
stored.

## 2. The overlay model

### type:PropPath

- **Owner:** ENV

```rust
/// Address of one property inside an inheriting value. At most `MAX_PATH_SEGMENTS` = 8 segments.
pub struct PropPath(pub Vec<PathSeg>);

pub enum PathSeg {
    /// A named field. Regex `[a-z][a-z0-9_]{0,31}`.
    Field(SmolStr),
    /// A member of a collection, named by the member's stable key: the canonical text of its id
    /// (`sob_<raw>` for a scene object, `nod_<raw>` for an asset node, `prp_<name>` for a custom property).
    Member(SmolStr),
}
```

Ordering of paths is segment-wise, `Field` before `Member`, then by text bytes. `PropPath` is a key of an ordered map, so every
iteration over an overlay is in path order (contracts §9, ADR-0009).

### type:PropValue

- **Owner:** ENV

```rust
/// The closed set of override values. A path accepts exactly the variant its schema names (§2.2).
pub enum PropValue {
    Bool(bool),
    I64(i64),
    F64(f64),                 // finite
    Text(SmolStr),            // at most 256 bytes
    Vec3(Vec3),               // GEO, finite components
    Transform(Transform),     // GEO; placements keep the yaw-only rule of REQ-ENV-006
    Seed(Seed),               // ARCH
    Ref(AnyId),               // PER target-resolution.md `AnyId`, project scope
    Collider(Collider),       // PHY
    Layer(Id<OverrideLayer>), // EDIT: a per-instance pixel and node correction (§7, rule 5)
}
```

### type:OverlayEntry

- **Owner:** ENV

```rust
pub enum OverlayEntry {
    /// Replace the inherited value at the path.
    Set(PropValue),
    /// Remove an inherited collection member (a tombstone). Valid only where the last segment is `Member`.
    Remove,
    /// Add a member that the base does not have. Valid only where the last segment is `Member` and the base has no such key.
    Add(PropValue),
}
```

### type:Overlay

- **Owner:** ENV

```rust
/// At most `MAX_OVERLAY_ENTRIES` = 4096 entries. Absence of a path means "inherit"; there is no stored "reset" entry,
/// `cmd:scene.override_clear` deletes the entry (ADR-1450).
pub struct Overlay { pub entries: OrdMap<PropPath, OverlayEntry> }
```

### type:Lineage

- **Owner:** ENV

```rust
/// The inheritance of one value: what it derives from and what it changes. Present on a derived scene (`Scene::lineage`) and,
/// by DATA request CR-ENV-1, on an asset variant (`Document::asset_lineages`, `persistence/asset-catalog.md` §3).
pub struct Lineage {
    pub base: LineageBase,
    pub overlay: Overlay,
}

pub enum LineageBase {
    Scene(SceneRef),      // a scene template
    Asset(AssetRef),      // an asset variant
}

/// Project-scoped scene reference, the scene counterpart of `AssetRef` (model-scene.md §3).
pub struct SceneRef { pub project: Id<Project>, pub document: Id<Document>, pub scene: Id<Scene> }
```

### 2.1 Resolution

`resolve(value, lineage) -> Resolved` is a pure function. For a lineage chain `v0 <- v1 <- ... <- vn` (`v0` the root base, `vn`
the value that is being resolved):

1. Start from the stored value of `v0`.
2. For `i = 1..=n`, apply `v_i.overlay` in path order: `Set` replaces the value at the path (the path must exist in the schema
   and the variant of the `PropValue` must match); `Remove` deletes the member; `Add` inserts the member.
3. The result carries, for every property, its **origin**: `Origin::Base(level)`, `Origin::Override(level)` or `Origin::Local`.

Resolution never writes. The resolved value and its origins are derived data keyed by the hashes of the chain (§6).

### 2.2 The override schema

A path is valid only if it is in the schema of the entity kind. The schemas are closed tables, so a typo is an error, never a
silently ignored entry.

| Entity | Path | Value variant | Notes |
|---|---|---|---|
| Asset placement | `transform` | `Transform` | local to the parent group; yaw-only |
| Asset placement | `visible` | `Bool` | |
| Asset placement | `band` | `Text` | band name, must exist in `Scene::layers` |
| Asset placement | `seed` | `Seed` | selects variants and animation phase |
| Asset placement | `clip` | `Ref` | an `Id<Clip>` of the asset's document |
| Asset placement | `time` | `I64` | microseconds |
| Asset placement | `collider` | `Collider` | replaces the object collider |
| Asset placement | `palette_remap` | `Ref` | an `Id<Palette>` of the project libraries; applied at draw time, never to the asset |
| Asset placement | `props/<member prp_name>` | any scalar | custom property, §4.5 |
| Asset placement | `node/<member nod_id>/<field>` | per field | an override of a stored node property of the asset (`visible`, `transform`), the same paths as an asset variant |
| Asset placement | `corrections` | `Layer` | per-instance pixel correction (§7 rule 5) |
| Nested scene | `visible`, `transform`, `seed` | as above | |
| Nested scene | `object/<member sob_id>/<path>` | per path | an override of an object of the nested scene, by its stable id; the path continues in the schema of that object |
| Derived scene | `object/<member sob_id>/<path>` | per path | an override of an object of the template |
| Derived scene | `object/<member sob_id>` | `Remove` | the template's object is absent in this scene |
| Derived scene | `atmosphere`, `seed`, `wind`, `lod` | the scene field's value | scene-level properties inherited from the template |
| Asset variant | `node/<member nod_id>/<field>` | per field | DATA request CR-ENV-1 |

A field that is not in the table cannot be overridden (`err:scene.override_path_invalid`). The tables are extended only by a
change to this file, so a new overridable property is a specification change, not a runtime registration.

## 3. Hierarchy

### 3.1 Fields

`SceneObject` gains two fields, and `SceneObjectKind` gains two variants (appended, so existing variant indexes 0 and 1 do not
change; ADR-1451, owner question Q-ENV-1 of the ledger on stored bytes):

```rust
pub struct SceneObject {
    // ... the fields of model-scene.md ...
    /// The parent group, or `None` for a root object. The parent must be a `SceneObjectKind::Group` of the same scene.
    pub parent: Option<Id<SceneObject>>,
    /// Custom properties (§4.5), at most `MAX_CUSTOM_PROPS` = 64.
    pub props: OrdMap<PropKey, PropScalar>,
    /// Added by WG-6849 (ADR-1516; `rigging/outfits.md` §3 row 2). The skin set an asset placement wears; `None` uses the asset's default. Per-slot choices beat the set (row 2 of `rigging/outfits.md` §3): `slot_choices` holds one `SlotChoice` per slot and is omitted when empty (owner-decided 2026-12-12 with the saved format, ADR-1519).
    pub outfit: Option<Id<SkinSet>>,
    pub slot_choices: OrdMap<Id<Slot>, SlotChoice>,
}

pub enum SceneObjectKind {
    Placement(ObjectContent),   // 0
    Light(LightSpec),           // 1
    /// A transform-only container. It has no content, no bounds of its own, and is never drawn. Variant index 2.
    Group,
    /// A scene placed by reference as one object. Variant index 3.
    Nested { scene: SceneRef, overlay: Overlay },
}
```

`ObjectContent::Asset` gains a field `overlay: Overlay` (empty by default). The field `Asset { asset, clip, time }` of
`model-scene.md` remains valid as the value with an empty overlay.

### 3.2 Rules

- **World transform.** `world(o) = world(parent(o)) * o.transform`, with the root's parent the identity. Because object rotation is
  yaw-only (REQ-ENV-006) and a group's rotation is yaw-only too, the composition of yaw rotations and per-axis scales is again yaw-only and
  per-axis, provided no group has a non-uniform scale in X and Z together with a child yaw other than a multiple of π/2. A group transform that would make a descendant's world transform
  non-yaw-only is `err:scene.transform_invalid` (the check is on the composed world transform, with the tolerance of REQ-ENV-006).
- **Depth.** The group nesting depth is at most `MAX_GROUP_DEPTH` = 16. A cycle of `parent` links is impossible by construction and
  is refused with `err:scene.cycle`.
- **Visibility.** An object is shown if and only if its own `visible` and every ancestor's `visible` are true.
- **Band.** An object's band is its own `band_override`, else its nearest ancestor group's `band_override`, else the depth rule of
  depth-render §2 applied to its world position. A group has its own `band_override`.
- **Draw order.** `object_order` (ADR-0716) stays the draw order of all authored objects, groups included. Reparenting an object does not change its index; `scene.object_group` places the new
  group at the index of its first member, and members keep their relative order.
- **Selection and isolation.** Groups are selectable like objects. Isolating a group (UI) shows only the group's descendants; it is a view
  setting and never a command.
- **Ground snap** applies to each object separately: a snapped child uses the terrain height at its own world `(x, z)`.
- **Deleting a group** deletes its descendants (`scene.object_delete` cascades; a single undo step restores all). `scene.object_ungroup` removes the group and
  reparents its children to the group's parent, preserving their world transforms.

## 4. Instances and shared assets

### 4.1 Reference, never copy

A placement stores `AssetRef` and an `Overlay`. It stores no pixel and no node of the asset. The effective value of the instance is
`resolve(asset, asset.lineage) + instance.overlay`, so:

1. A change to the asset (its nodes, sprites, clips, materials, effects, rig) changes every instance in every scene of the project at the next
   evaluation, because the evaluation reads the asset (§6). No command touches the scenes.
2. A change to one instance's overlay changes only that instance.
3. An asset edited while it is isolated in its own editor (UI isolate mode, `scene-instance-overlays.md`) is the same value as the one the scenes
   read. There is no draft copy; the scenes show each committed edit and, for a live pose preview, the editor's uncommitted stroke through the
   preview overlay of `incremental.md` §6a (derived, never stored).

### 4.2 Detaching and making unique

`cmd:scene.instance_detach` replaces the shared placement with a placement of a new asset that is a variant (`Lineage`) of the original
with the instance's overlay moved into the variant's overlay. The instance then follows the original's changes except for what the
overlay overrides, and its overlay is empty. It is the "make unique" of other tools, without a copy of the data. A full copy is `cmd:asset.duplicate`.

### 4.3 Promoting an override

`cmd:scene.override_promote` writes the entry of an instance overlay into the base: into the asset (a stored node property, through the DATA
node commands) when the path is an `node/...` path or the asset itself has the property, otherwise into the template scene. The entry is
removed from the overlay. Both changes are one transaction (ADR-0101) in one undo step; they may touch two documents, so the transaction is
a project-wide one (`persistence/project-operations.md`).

### 4.4 Per-instance overrides survive base changes

An entry is addressed by the stable id of what it overrides (`nod_`, `sob_`), never by position or name. When the base changes:

| Base change | Effect on an overlay entry |
|---|---|
| The addressed node or object is renamed or moved | none: the entry follows the id |
| The addressed value is overridden to the same value as the entry | the entry stays (it is redundant, reported by `qry:scene.overrides`, `redundant = true`) |
| The addressed node or object is deleted in the base | the entry is **orphaned**: it stays stored, is skipped by resolution, and is reported with `status = Orphaned`; it is deleted only by `cmd:scene.override_clear` or `cmd:scene.overrides_prune` |
| The schema of the path changes (a property removed in a later version) | as orphaned |

This is the rule of REQ-ENV-064 (scatter overrides) generalised: a base change never deletes an artist's override. A base asset that a
`Remove` entry names reappearing (undo of the deletion) revives the entry.

### 4.5 Custom properties

`props` is the object metadata of the brief: named scalar values for game logic, exported unchanged.

```rust
pub struct PropKey(SmolStr);   // regex [a-z][a-z0-9_]{0,31}
pub enum PropScalar { Bool(bool), I64(i64), F64(f64), Text(SmolStr), Colour([u8; 4]), Ref(AnyId) }
```

`Ref` is checked as a reference of row R47 (§9). Property keys are inherited like any member: an instance may `Set` or `Add`
`props/<member>`; a template's property is overridden in a derived scene by the same path. Exports write resolved properties (EXP, `scene-export.md`).

## 5. Nested scenes

A `Nested` object places the scene `scene` at its transform. The nested scene's own extent, terrain, scatter rules and objects are
resolved in the nested scene's coordinates and transformed by the object's world transform.

- **What nests.** Objects (groups, placements, lights, nested scenes), tile layers (`tile-layers.md`) and the nested scene's scene timeline
  (`scene-playback.md`). A nested scene's **terrain, biomes, scatter rules and wind are not merged** into the container: they are drawn and
  exported as that scene's own layer content inside its footprint, and the container's terrain does not see them. A nested scene's
  atmosphere and key light are the container's (a scene has one atmosphere per render).
- **Live.** Every scene that nests a scene shows its current value (ADR-1451).
- **Cycle and depth.** The graph whose edges are `Nested.scene` and `Lineage.base = Scene` is acyclic and has depth at most
  `MAX_NESTING_DEPTH` = 8 (a scene nested in a scene nested in a scene counts 3). A command that would create a cycle or exceed the depth is
  refused (`err:scene.cycle`, `err:scene.nesting_too_deep`); the check runs on the composition graph of the whole project, including edges through
  other documents.
- **Instance budget.** The resolved object count of a scene (its own plus every nested scene's, multiplied out) is at most
  `MAX_RESOLVED_OBJECTS` = 1 000 000; `qry:scene.resolved_stats` reports it and a placement that would exceed it is `err:scene.limit_exceeded` (`details.field = "resolved_objects"`).
- **Instancing.** The same nested scene placed N times shares its resolved derived data (instance sets, spatial cells); only the transform
  differs (`spatial-lod.md` §5 treats a nested scene as an instance set of its objects).

## 6. Evaluation, invalidation and caching

Everything in §2 to §5 is a derived value, computed from stored values only. Its derivation key (contracts §6.3, ARCH
`incremental-computation.md`) is the hash of:

```
ResolvedKey(object) = H(scene hash of the container, hash of resolved chain, asset hashes of every referenced asset,
                        hashes of every nested scene's resolved key, art direction hash, engine version)
```

**Invalidation.** A stored change maps to the objects whose key it touches; the edit classes of `incremental.md` §5 are extended by:

| Class | Edit | Recomputed | Not recomputed |
|---|---|---|---|
| L | A change to an asset's value (any command of DATA, PXL, RIG, ANI, EDIT or SYN that changes the asset or the sprites and clips it names) | The resolved value, instance set and bounds of every placement of the asset in every scene of the project and of every scene that nests such a scene, found through the reverse index of `persistence/dependency-graph.md` | Scatter candidates and accepted sets (they depend on footprints; a change of an asset's footprint is class F, found by the footprint comparison) |
| M | A change to an overlay entry of one object | That object and, for a group, its descendants | Everything else |
| N | A change to a nested scene or to a template scene | The scenes that nest or derive from it, transitively, bounded by `MAX_NESTING_DEPTH` | Scenes with no edge to it |

The reverse index (asset to scenes) is derived from stored references, rebuilt on demand, and is never stored (ADR-0210). Class L has
no authoring command of its own: it is how the edit of an asset reaches the scenes (REQ-ENV-135).

**Order of evaluation for one placement** (the order is part of the contract; a later step reads the result of the earlier ones):

1. The asset's lineage is resolved (variant overlays, root to leaf, §2.1).
2. The asset's effective tree is built: stored nodes, generator-owned nodes (SYN), then the asset's override layers (EDIT, `precedence.md`).
3. The asset's own non-destructive stacks and baked content are evaluated by the asset's owners (EDIT), giving the asset's render source.
4. The instance overlay is applied (§2.1 rule 2), including `node/...` overrides and `palette_remap`.
5. The instance's `corrections` layer (override layer of the instance) is reconciled over the result (EDIT reconciliation, anchors by node id and pixel position).
6. The placement transform is composed with the parent chain (§3.2) and the scene's ground snap.
7. Scene-level lighting, atmosphere and parallax are applied by REN (`depth-render.md`).

**Caching.** Resolved values are cached in the derived store under `DerivedKind::ResolvedPlacement`. A cache miss recomputes by the same pure
function; a stale entry is never read because the key contains every input hash (INV-PER-009).

## 7. Interaction with manual corrections

Manual corrections never die with a change to their source:

1. A manual pixel correction of an asset is an EDIT override layer of the asset's document. It is part of the asset, so it appears in every
   instance (step 2 above) and survives source regeneration by the EDIT reconciliation (`non-destructive/reconciliation.md`).
2. A per-instance correction is an override layer owned by the instance (`corrections`), anchored to the asset's node ids and to pixel
   positions of the asset's resolved surface. It is applied at step 5, so it appears only in that instance.
3. When the asset's source changes so that an anchor no longer resolves, EDIT parks the correction as a conflict (`non-destructive/conflicts-commands.md`);
   resolution does not drop it, and the instance renders the uncorrected value plus the visible conflict marker in edit views, never silently.
4. A variant or template overlay with a `Layer` value behaves as rule 2 for every instance of the variant.
5. Deleting an instance deletes its `corrections` layer only through `cmd:scene.object_delete`; the confirmation of the UI lists the layer (`scene-instance-overlays.md`).

## 8. Templates

A **template** is an ordinary scene that some other scene names as `Scene::lineage.base`. There is no separate template record; the term names
the role. A scene can be marked *template-ready* by `cmd:scene.template_set`, which declares its exposed slots:

```rust
/// Stored on the template scene: the paths that derived scenes are expected to override, shown first in the UI and validated.
pub struct TemplateSpec {
    pub slots: Vec<TemplateSlot>,   // at most 64, in display order
}
pub struct TemplateSlot { pub name: EnvName, pub path: PropPath, pub description: SmolStr }
```

A slot is guidance and validation only: a derived scene may override any path of the schema, but `qry:scene.template_slots` reports which slots a
derived scene has overridden. `TemplateSpec` is `Scene::template: Option<TemplateSpec>`.

- **Instantiate.** `cmd:scene.template_instantiate` creates a new scene with `lineage = Some(Lineage { base: Scene(template), overlay: empty })`, its own
  `extent`, `seed` (explicit, required: a derived scene never inherits the seed implicitly, ADR-0700) and name. It is empty of authored objects
  of its own. Objects of the template appear through resolution, with origin `Base(1)`. Objects added to the derived scene get `Origin::Local`.
- **Detach.** `cmd:scene.template_detach` materialises the resolved value into the derived scene (every inherited object becomes an authored object with a fresh id) and clears the
  lineage. It is the one place where inheritance becomes a copy, it is explicit, and it is undoable.
- **Changing the base.** `cmd:scene.template_rebase` changes `lineage.base` to another scene; entries whose paths no longer resolve are orphaned (§4.4), never dropped.
- **Template objects in a derived scene** have the template's object ids. A derived scene's own objects are drawn after the template's in each band at equal depth (the template's `object_order` first, then the derived scene's).

## 9. Reference rows

Rows requested of DATA (`references.md`), in the style of its table, so the dependency graph and deletion policies see them:

| Row | Field | Target | Cardinality | Scope | Delete policy | Copy | Import |
|---|---|---|---|---|---|---|---|
| R42 | `SceneObjectKind::Nested::scene` | `Scene` | 1 | project (any document) | Reject | Keep | Keep; must resolve in the destination |
| R43 | `Scene::lineage.base` (variant `Scene`) | `Scene` | 0..1 | project | Reject | Keep | as R42 |
| R44 | `Document::asset_lineages` base (variant `Asset`) | `Asset` | 0..1 | project | Reject | Keep | as R17 |
| R45 | `PropValue::Ref` inside an overlay | any `AnyId` of the project | 0..n | project | Nullify (the entry becomes orphaned) | Keep | Keep if it resolves, else the entry is imported orphaned and reported |
| R46 | `PropValue::Layer` | `OverrideLayer` | 0..1 | same document | Reject | Not copied (duplicate copies the layer) | Remap |
| R47 | `PropScalar::Ref` | `AnyId` | 0..n | project | Nullify | Keep | as R45 |

## 10. Commands

Payload enum: `SceneCommand` is extended with the variants below (same namespace `scene`; payload rules of `commands-scene.md` apply: every field is
required and the payload is a whole value). All of them are document commands: one history entry, effects `none`, one `evt:scene.changed`.

### type:SceneCompositionCommand — Variants added to `SceneCommand`

- **Owner:** ENV

```rust
pub enum SceneCompositionCommand {
    ObjectGroup     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, members: Vec<Id<SceneObject>>, name: EnvName },
    ObjectUngroup   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, group: Id<SceneObject> },
    ObjectReparent  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, parent: Option<Id<SceneObject>>, keep_world: bool },
    OverrideSet     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, target: OverlayTarget, path: PropPath, entry: OverlayEntry },
    OverrideClear   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, target: OverlayTarget, path: PropPath },
    OverridesPrune  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, target: OverlayTarget },
    OverridePromote { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, target: OverlayTarget, path: PropPath },
    InstanceDetach  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, name: EnvName },
    PropertySet     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, key: PropKey, value: PropScalar },
    PropertyRemove  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, key: PropKey },
    TemplateSet     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, spec: Option<TemplateSpec> },
    TemplateInstantiate { project: Id<Project>, document: Id<Document>, template: SceneRef, name: EnvName, extent: Aabb2, seed: Seed },
    TemplateDetach  { project: Id<Project>, document: Id<Document>, scene: Id<Scene> },
    TemplateRebase  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, base: SceneRef },
}

/// What an overlay entry is addressed to: one object of the scene, or the scene's own lineage overlay.
pub enum OverlayTarget { Object(Id<SceneObject>), Scene }
```

### cmd:scene.object_group — Group objects under a new group

- **Satisfies:** REQ-ENV-130
- **Payload:** `{ project, document, scene, members: Vec<Id<SceneObject>>, name: EnvName }`
- **Result:** `Id<SceneObject>`, the new group (allocated by DATA; prefix `sob`).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.invalid_group`, `err:scene.cycle`, `err:scene.limit_exceeded`, `err:validate.invalid_name`
- **Undo:** One step restores the previous `parent` links and removes the group.
- **Surfaces:** MCP tool `scene_object_group`; CLI `eidovra scene object-group`; UI: `ui:panel.scene_hierarchy` context menu Group, Ctrl+G.

`members` is non-empty and every member is an object of the scene that is not an ancestor of another member's chosen common parent. The group is a child of the nearest common
parent of the members (or a root) and its transform is the identity at the centroid of the members' world translations; each member's `parent` becomes the group and its
local transform is rewritten so that its world transform is unchanged. `err:scene.invalid_group` is returned for an empty `members` or duplicate ids.

### cmd:scene.object_ungroup — Dissolve a group

- **Satisfies:** REQ-ENV-130
- **Payload:** `{ project, document, scene, group: Id<SceneObject> }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`
- **Undo:** One step restores the group and the children's parent and transforms.
- **Surfaces:** MCP tool `scene_object_ungroup`; CLI `eidovra scene object-ungroup`; UI: `ui:panel.scene_hierarchy` context menu Ungroup, Ctrl+Shift+G.

### cmd:scene.object_reparent — Move an object under another group

- **Satisfies:** REQ-ENV-130
- **Payload:** `{ project, document, scene, object, parent: Option<Id<SceneObject>>, keep_world: bool }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`, `err:scene.cycle`, `err:scene.transform_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous parent and local transform.
- **Surfaces:** MCP tool `scene_object_reparent`; CLI `eidovra scene object-reparent`; UI: drag in `ui:panel.scene_hierarchy`.

With `keep_world = true` the local transform is rewritten so the world transform is unchanged; with `false` the local transform is kept and the object moves.

### cmd:scene.override_set — Set an overlay entry

- **Satisfies:** REQ-ENV-131, REQ-ENV-132
- **Payload:** `{ project, document, scene, target: OverlayTarget, path: PropPath, entry: OverlayEntry }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`, `err:scene.override_path_invalid`, `err:scene.override_value_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous entry or its absence.
- **Surfaces:** MCP tool `scene_override_set`; CLI `eidovra scene override-set`; UI: `ui:panel.scene_instance_overrides` field edits and the viewport gizmo release.

The target must be an object with an overlay (an asset placement or a nested scene) or `Scene` when the scene has a lineage. The path must be in the schema of §2.2 for the target's kind and
the entry's `PropValue` variant must be the schema's; a `Remove` or `Add` is valid only at a `Member` path. A `Set` equal to the inherited value is stored
(and reported redundant by the query), because an artist's intent to pin a value is data.

### cmd:scene.override_clear — Remove an overlay entry

- **Satisfies:** REQ-ENV-131
- **Payload:** `{ project, document, scene, target: OverlayTarget, path: PropPath }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.override_not_found`
- **Undo:** One step restores the entry.
- **Surfaces:** MCP tool `scene_override_clear`; CLI `eidovra scene override-clear`; UI: the revert-to-inherited control of a field.

### cmd:scene.overrides_prune — Remove every orphaned entry of a target

- **Satisfies:** REQ-ENV-131
- **Payload:** `{ project, document, scene, target: OverlayTarget, confirm_lose: u32 }`, where `confirm_lose` is the number of orphaned entries the dry run reports for the same target.
- **Result:** `u32`, the number of entries removed.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:destructive.confirm_mismatch` (details `expected`, `actual`)
- **Undo:** One undo step restores the removed entries.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the pruned override entries; the dry run reports the counts by kind and the ids in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP tool `scene_overrides_prune`; CLI `eidovra scene overrides-prune`; UI: `ui:panel.scene_instance_overrides` "Remove orphaned", which shows the dry-run count of orphaned entries before the action is enabled.

### cmd:scene.override_promote — Push an override into the base

- **Satisfies:** REQ-ENV-132
- **Payload:** `{ project, document, scene, target: OverlayTarget, path: PropPath }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.override_not_found`, `err:scene.promote_refused`
- **Undo:** One step restores the base and the entry in every document it touched.
- **Surfaces:** MCP tool `scene_override_promote`; CLI `eidovra scene override-promote`; UI: `ui:panel.scene_instance_overrides` "Apply to base".

`err:scene.promote_refused` is returned when the base value cannot take the entry (a path of the schema that is not a stored property of the base, or the base is read-only in the
actor's scope: `err:permission.denied` is the capability error, this code is the structural one). It is executed as a transaction of the base's commands and the entry removal (§4.3).

### cmd:scene.instance_detach — Make a placement unique as a variant

- **Satisfies:** REQ-ENV-132
- **Payload:** `{ project, document, scene, object, name: EnvName }`
- **Result:** `Id<Asset>`, the new variant asset.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`, `err:scene.name_taken`
- **Undo:** One step removes the variant and restores the placement and its overlay.
- **Surfaces:** MCP tool `scene_instance_detach`; CLI `eidovra scene instance-detach`; UI: `ui:panel.scene_instance_overrides` "Make unique".

### cmd:scene.property_set — Set a custom property

- **Satisfies:** REQ-ENV-133
- **Payload:** `{ project, document, scene, object, key: PropKey, value: PropScalar }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.property_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous value or absence.
- **Surfaces:** MCP tool `scene_property_set`; CLI `eidovra scene property-set`; UI: `ui:panel.properties` custom properties group.

### cmd:scene.property_remove — Remove a custom property

- **Satisfies:** REQ-ENV-133
- **Payload:** `{ project, document, scene, object, key: PropKey }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.property_invalid`
- **Undo:** One step restores the property.
- **Surfaces:** MCP tool `scene_property_remove`; CLI `eidovra scene property-remove`; UI: `ui:panel.properties` custom properties group.

### cmd:scene.template_set — Declare or clear the exposed slots of a template

- **Satisfies:** REQ-ENV-134
- **Payload:** `{ project, document, scene, spec: Option<TemplateSpec> }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.override_path_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous spec.
- **Surfaces:** MCP tool `scene_template_set`; CLI `eidovra scene template-set`; UI: `ui:panel.scene_settings` Template group.

### cmd:scene.template_instantiate — Create a scene derived from a template

- **Satisfies:** REQ-ENV-134
- **Payload:** `{ project, document, template: SceneRef, name: EnvName, extent: Aabb2, seed: Seed }`
- **Result:** `Id<Scene>`, the new scene in `document`.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.name_taken`, `err:scene.invalid_extent`, `err:scene.cycle`, `err:scene.nesting_too_deep`, `err:scene.limit_exceeded`, `err:validate.id_exhausted`
- **Undo:** One step removes the scene.
- **Surfaces:** MCP tool `scene_template_instantiate`; CLI `eidovra scene template-instantiate`; UI: `ui:menu.scene.new_from_template`, `ui:panel.project_explorer` "New scene from template".

### cmd:scene.template_detach — Replace inheritance by a copy

- **Satisfies:** REQ-ENV-134
- **Payload:** `{ project, document, scene }`
- **Result:** `u32`, the number of objects materialised.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.not_derived`, `err:scene.limit_exceeded`
- **Undo:** One step restores the lineage and removes the materialised objects.
- **Surfaces:** MCP tool `scene_template_detach`; CLI `eidovra scene template-detach`; UI: `ui:panel.scene_settings` Template group "Detach".

### cmd:scene.template_rebase — Derive from another template

- **Satisfies:** REQ-ENV-134
- **Payload:** `{ project, document, scene, base: SceneRef }`
- **Result:** `u32`, the number of entries that became orphaned.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.not_derived`, `err:scene.cycle`, `err:scene.nesting_too_deep`
- **Undo:** One step restores the previous base.
- **Surfaces:** MCP tool `scene_template_rebase`; CLI `eidovra scene template-rebase`; UI: `ui:panel.scene_settings` Template group "Change template".

## 11. Queries

### qry:scene.resolve_object — Resolved value of an object with origins

- **Satisfies:** REQ-ENV-131
- **Parameters:** `{ project, document, scene, object: Id<SceneObject> }`
- **Result:** `ResolvedObject { value: SceneObjectValue, world: Transform, origins: OrdMap<PropPath, Origin>, band: SmolStr, visible_effective: bool }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`

### qry:scene.overrides — Overlay entries of a target with their status

- **Satisfies:** REQ-ENV-131
- **Parameters:** `{ project, document, scene, target: OverlayTarget }`
- **Result:** `Vec<OverrideInfo { path, entry, status: Live | Orphaned | Redundant, inherited: Option<PropValue> }>` in path order.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`

### qry:scene.tree — The hierarchy of a scene

- **Satisfies:** REQ-ENV-130
- **Parameters:** `{ project, document, scene, root: Option<Id<SceneObject>>, depth: u8, after: Option<Id<SceneObject>>, limit: u32 }`
- **Result:** `Vec<TreeRow { object, parent, depth, kind_tag, child_count, origin: Local | Inherited }>` pre-order, paged by `after` (`limit` at most 512).
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`

### qry:scene.template_slots — Slots of a template and their use

- **Satisfies:** REQ-ENV-134
- **Parameters:** `{ project, document, scene }`
- **Result:** `Vec<SlotUse { slot: TemplateSlot, overridden: bool }>` for a derived scene; the declared slots for a template.
- **Errors:** `err:document.not_found`, `err:scene.not_found`

### qry:scene.resolved_stats — Resolved sizes of a scene

- **Satisfies:** REQ-ENV-135
- **Parameters:** `{ project, document, scene }`
- **Result:** `{ authored_objects: u32, inherited_objects: u32, resolved_objects: u64, nesting_depth: u8, lineage_depth: u8, referenced_assets: u32 }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`

### qry:scene.containing — Scenes that show an asset or scene

- **Satisfies:** REQ-ENV-135
- **Parameters:** `{ project, target: AnyId, transitive: bool, after: Option<Id<Scene>>, limit: u32 }`
- **Result:** `Vec<ContainingScene { document, scene, instances: u32, depth: u8 }>` ordered by `(document, scene)`.
- **Errors:** `err:project.not_found`, `err:scene.not_found`

It is the scene-side projection of the project's reverse index (`persistence/dependency-graph.md`, `qry:dep.graph`); the isolate mode of the UI uses it to show where the open asset appears.

## 12. Requirements

### REQ-ENV-130 — Hierarchical scene objects
- **Statement:** A scene object may have a parent group; the world transform is the composition of the parent chain, groups nest to depth 16, cycles are refused, and reparenting with `keep_world` leaves the world transform unchanged.
- **Priority:** must

#### AC-ENV-130.1 — World transform composition
- **Criterion:** For 1000 generated scenes with groups nested to depth 16 and yaw-only transforms, the world transform of every object equals the product of its parent chain, with a translation difference of at most 1e-9 m, and `scene.object_reparent` with `keep_world = true` leaves the world transform within 1e-9 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(S, scene, holds(env.world_transform_error(S) =< 1.0e-9)).
evidence := sampled(gen.GroupedScene, 1000).
```

#### AC-ENV-130.2 — Cycles and depth
- **Criterion:** `cmd:scene.object_reparent` of a group under its own descendant returns `err:scene.cycle`, a reparent that makes depth 17 returns `err:scene.limit_exceeded`, and in both cases the scene is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_group_chain(16), object("g1"), descendant("g1", "g16")].
do := [reparent("g1", "g16", keep_world(true)), reparent("leaf", "g16", keep_world(true))].
expect := [error_code(1) == "scene.cycle", error_code(2) == "scene.limit_exceeded", scene_unchanged_after_each].
```

#### AC-ENV-130.3 — Group, ungroup round trip
- **Criterion:** `cmd:scene.object_group` followed by `cmd:scene.object_ungroup` of the new group leaves every member's world transform, order index and visibility as before, with zero differences, and one `history.undo` after each restores the earlier document byte for byte.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [scene_with_objects(12), member_selection([2, 5, 7])].
forward := [object_group(members, "Cluster")].
backward := [object_ungroup(new_group)].
expect := [world_transforms_equal, object_order_equal, visibility_equal, bytes_equal(document_after_undo, document_before)].
```

### REQ-ENV-131 — Instance overlays
- **Statement:** A placement stores an overlay of per-instance property overrides addressed by stable ids; the resolved value is the base value with the overlay applied in path order; an entry is stored, cleared and queried individually.
- **Priority:** must

#### AC-ENV-131.1 — Resolution is a fold
- **Criterion:** For 10000 generated chains of depth 1 to 8 with random overlays, `resolve` equals the left fold of the overlays over the root value in path order, every property reports the origin of the last level that set it, and resolving twice gives equal values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, lineage_chain, holds(env.resolve(C) == env.fold_overlays(C)) & holds(env.origin_is_last_setter(C))).
evidence := sampled(gen.LineageChain, 10000).
```

#### AC-ENV-131.2 — Unknown path and wrong variant refused
- **Criterion:** `cmd:scene.override_set` with a path outside the schema of the target returns `err:scene.override_path_invalid`, with a `PropValue` variant other than the schema's returns `err:scene.override_value_invalid`, and a `Remove` on a `Field` path returns `err:scene.override_path_invalid`; the overlay is unchanged in each case.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_asset_placement("fox"), schema_table("2.2")].
do := [override_set("fox", path("colour"), set(bool(true))), override_set("fox", path("visible"), set(i64(1))), override_set("fox", path("visible"), remove())].
expect := [error_code(1) == "scene.override_path_invalid", error_code(2) == "scene.override_value_invalid", error_code(3) == "scene.override_path_invalid", overlay_unchanged].
```

#### AC-ENV-131.3 — Orphaned entries are kept
- **Criterion:** After the node named by an overlay entry is deleted in the asset, the entry is still stored, `qry:scene.overrides` reports `Orphaned`, resolution skips it, `undo` of the node deletion makes it `Live` again, and only `cmd:scene.override_clear` or `cmd:scene.overrides_prune` removes it. A `cmd:scene.overrides_prune` whose `confirm_lose` differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and removes nothing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_asset_placement("fox"), overlay_entry("fox", path("node/nod_5/visible"), set(bool(false)))].
do := [asset_node_delete("fox", "nod_5"), undo(), asset_node_delete("fox", "nod_5"), overrides_prune("fox")].
expect := [status_after(1) == "Orphaned", entry_stored_after(1), status_after(2) == "Live", removed_count(4) == 1].
```

### REQ-ENV-132 — Shared asset definitions and detach
- **Statement:** A placement refers to its asset and copies nothing; an override can be promoted into the base in one transaction, and a placement can be made unique as a variant without copying the asset.
- **Priority:** must

#### AC-ENV-132.1 — Edit propagates to every scene
- **Criterion:** After an edit of an asset that three scenes in two documents place, `qry:scene.resolve_object` of every placement returns the new asset value in the same evaluation epoch, and the stored bytes of the three scenes are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), asset("fox"), scenes_placing_asset(3, "fox")].
do := [asset_node_update("fox", "nod_1", colour_change()), resolve_all_placements()].
expect := [placements_resolved == 3, all_show_new_value, scene_bytes_unchanged].
```

#### AC-ENV-132.2 — Promote is one transaction
- **Criterion:** `cmd:scene.override_promote` of a `node/...` entry writes the value into the asset and removes the entry in one history entry; one undo restores both; a failure of the asset write leaves the entry in place.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_asset_placement("fox"), overlay_entry("fox", path("node/nod_5/visible"), set(bool(false)))].
do := [override_promote("fox", path("node/nod_5/visible")), undo()].
expect := [history_entries_added(1) == 1, asset_value_after(1) == false, entry_absent_after(1), entry_present_after(2), asset_value_after(2) == true].
```

#### AC-ENV-132.3 — Detach keeps following
- **Criterion:** After `cmd:scene.instance_detach`, the placement names a new variant asset whose overlay equals the old instance overlay and whose base is the original asset; an edit of a property the overlay does not override changes the detached placement, and an edit of an overridden property does not.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_asset_placement("fox"), overlay_entry("fox", path("node/nod_5/visible"), set(bool(false)))].
do := [instance_detach("fox", "fox_unique"), asset_node_update("fox_original", "nod_6", colour_change()), asset_node_update("fox_original", "nod_5", visibility_change())].
expect := [variant_base == "fox_original", variant_overlay == old_overlay, placement_shows_change(2), placement_ignores_change(3)].
```

### REQ-ENV-133 — Custom properties
- **Statement:** A scene object has up to 64 named scalar properties, inherited and overridable by the overlay model, exported unchanged.
- **Priority:** must

#### AC-ENV-133.1 — Property limits and keys
- **Criterion:** `cmd:scene.property_set` accepts keys matching `[a-z][a-z0-9_]{0,31}` and refuses others, a 65th property returns `err:scene.limit_exceeded`, and `Ref` values that do not resolve return `err:scene.property_invalid`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_object("door"), properties_set(64)].
do := [property_set("door", "Bad-Key", bool(true)), property_set("door", "extra", bool(true)), property_set("door", "target", ref("sob_missing"))].
expect := [error_code(1) == "scene.property_invalid", error_code(2) == "scene.limit_exceeded", error_code(3) == "scene.property_invalid"].
```

### REQ-ENV-134 — Templates and nested scenes
- **Statement:** A scene derives from a template by lineage and inherits its objects, which it may override, remove or extend; a scene may be nested in another by reference; both graphs are acyclic and bounded.
- **Priority:** must

#### AC-ENV-134.1 — Derived scene shows template edits
- **Criterion:** After `cmd:scene.template_instantiate`, adding an object to the template makes it appear in the derived scene with origin `Base(1)`; an object the derived scene removed by `Remove` stays absent; a local object keeps `Local`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [template_scene(objects(5)), derived_scene_from(template), derived_removes(object(2))].
do := [object_add(template, "lamp")].
expect := [derived_has("lamp"), origin("lamp") == "Base(1)", derived_lacks(object(2)), origin_local_objects_unchanged].
```

#### AC-ENV-134.2 — Cycles refused across documents
- **Criterion:** For scenes A in document 1 and B in document 2, nesting A in B then B in A returns `err:scene.cycle` for the second command; a chain of nesting depth 9 returns `err:scene.nesting_too_deep`; the stored scenes are unchanged by the refused commands.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), scene_in_document(1, "A"), scene_in_document(2, "B")].
do := [object_add_nested("B", "A"), object_add_nested("A", "B"), build_nesting_chain(9)].
expect := [error_code(2) == "scene.cycle", error_code(3) == "scene.nesting_too_deep", stored_scenes_unchanged_after_refusals].
```

#### AC-ENV-134.3 — Detach materialises exactly
- **Criterion:** `cmd:scene.template_detach` produces authored objects whose resolved values equal the resolved values before the command, with fresh ids, and the scene's resolved render equals the render before the command, byte for byte.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [derived_scene_with_overrides, render_before(canonical)].
golden := render_of_derived_scene_before.
tolerance := exact.
do := [template_detach()].
expect := [render_after_equals_golden, resolved_values_equal, ids_fresh].
```

### REQ-ENV-135 — Propagation, invalidation and bounds
- **Statement:** A change to an asset, template or nested scene reaches every dependent scene through derived data only; the reverse query lists the dependents; resolved sizes are bounded.
- **Priority:** must

#### AC-ENV-135.1 — Only dependents recompute
- **Criterion:** Editing an asset recomputes the resolved placement of exactly the placements that name it, in scenes found by `qry:scene.containing` with `transitive = true`, and no other placement's derived entry is recomputed.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, composition_project, holds(env.recomputed_placements(P) == env.dependent_placements(P))).
evidence := sampled(gen.CompositionProject, 1000).
```

#### AC-ENV-135.2 — Resolved object budget
- **Criterion:** A nested scene whose multiplied-out count would exceed 1,000,000 resolved objects is refused with `err:scene.limit_exceeded` and `details.field = "resolved_objects"` before any change is stored.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_objects(100000), scene_nesting_it(9)].
do := [object_add_nested(container, scene_nesting_it_10th)].
expect := [error_code(1) == "scene.limit_exceeded", error_detail(1, "field") == "resolved_objects", stored_scene_unchanged].
```

### REQ-ENV-136 — Manual corrections survive base changes
- **Statement:** No change to a base asset, variant, template or generator source deletes a per-instance override or a per-instance pixel correction; an unresolvable one is parked, reported and kept.
- **Priority:** must

#### AC-ENV-136.1 — Correction survives regeneration
- **Criterion:** After a per-instance correction layer is stored and the asset's source generator seed changes, the correction layer is still stored, applies where its anchors resolve, and every unresolved anchor appears as a conflict listed by `qry:conflict.list`; no stored correction pixel is lost (the count of correction pixels before equals the count after plus the count parked).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_generated_asset_placement, instance_correction_pixels(200)].
do := [generator_seed_change(), conflict_list()].
expect := [correction_layer_stored, pixels_applied + pixels_parked == 200, parked_pixels_listed_as_conflicts].
```

## 13. Invariants

### INV-ENV-030 — The composition graph is acyclic
- **Statement:** No chain of `parent`, `Nested.scene`, `Lineage.base` or `AssetRef` placement edges returns to its start, and no scene's nesting or lineage depth exceeds 8.
- **Verification:** property

```formal
statement := all(P, composition_project, holds(env.composition_acyclic(P)) & holds(env.nesting_depth_max(P) =< 8)).
evidence := universal.
```

### INV-ENV-031 — Resolution never writes
- **Statement:** Resolving a placement, a template or a variant changes no stored value.
- **Verification:** property

```formal
statement := all(P, composition_project, holds(env.stored_hash(P) == env.stored_hash_after_resolve_all(P))).
evidence := universal.
```

## 14. Tests

### TEST-ENV-130 — Hierarchy suite
- **Verifies:** AC-ENV-130.1, AC-ENV-130.2, AC-ENV-130.3
- **Method:** property tests over generated grouped scenes, and integration tests of the three commands with their error rows.

### TEST-ENV-131 — Overlay suite
- **Verifies:** AC-ENV-131.1, AC-ENV-131.2, AC-ENV-131.3
- **Method:** property tests of resolution over generated chains; integration tests of the schema table and orphan handling.

### TEST-ENV-132 — Shared definition suite
- **Verifies:** AC-ENV-132.1, AC-ENV-132.2, AC-ENV-132.3
- **Method:** integration tests over a two-document fixture project with three scenes.

### TEST-ENV-133 — Custom property suite
- **Verifies:** AC-ENV-133.1
- **Method:** integration tests of the property commands and their limits.

### TEST-ENV-134 — Template and nesting suite
- **Verifies:** AC-ENV-134.1, AC-ENV-134.2, AC-ENV-134.3
- **Method:** integration tests over derived and nested scenes; a golden render comparison for detach.

### TEST-ENV-135 — Propagation suite
- **Verifies:** AC-ENV-135.1, AC-ENV-135.2
- **Method:** property test of invalidation over generated projects; an integration test of the resolved object budget.

### TEST-ENV-136 — Correction survival
- **Verifies:** AC-ENV-136.1
- **Method:** integration test with a seeded generator and a stored correction layer; the conflict list is read through EDIT's query.

### TEST-ENV-137 — Composition invariants
- **Verifies:** INV-ENV-030, INV-ENV-031
- **Method:** property tests over generated composition projects; the generator produces cycles that the commands must refuse.
