# Model import, object hierarchies and geometry modifiers

Owner: GEO. Identifiers REQ-GEO-1400..1419, INV-GEO-1400, TEST-GEO-1400. Decisions: ADR-1405 (imported models become ordinary assets), ADR-1406 (modifiers are a stored non-destructive stack). Consumers: `rendering/pixel-3d.md`, `frontend/workspaces/three-d.md`. Primitive creation and mesh editing are the existing `cmd:geometry.*` and `cmd:node.*` commands (`commands.md`, `data-model/asset-node.md`); this file adds only import and modifiers.

## 1. Import

An imported model is converted into the existing asset model in one command: a tree of `Node`s with `Geometry`, `MaterialRef`, `Skeleton`, `Skin` and `AnimationBinding` components, `Mesh3` geometry in metres, RIG skeletons, ANI clips, and project images for textures (ADR-1405). No import-specific value remains in the document after the command: the result is editable with every existing command. The file itself is not retained (the import record keeps its content hash and name only, as the `Provenance` component's `source`).

| Format | Accepted | Notes |
|---|---|---|
| glTF 2.0 text (`.gltf`) with embedded or sibling-buffer data, GLB (`.glb`) | yes | meshes, node hierarchy, materials (metallic-roughness), textures, skins, animations (translation, rotation, scale, no morph targets in version 1) |
| Wavefront OBJ with MTL | yes | groups and objects become nodes; MTL `Kd`, `Ke`, `map_Kd`, `map_Bump` mapped as below |
| FBX, Collada, Blender, USD | no | refused with `err:model.unsupported_format` naming the format |

**Mapping rules.**

| Source | Result |
|---|---|
| Up axis and handedness | glTF and OBJ are Y-up right-handed like the project (contracts section 7.1); a Z-up flag in `ImportOptions` applies the fixed rotation `Rx(-90 deg)`; no mirroring is ever applied silently |
| Unit | `ImportOptions.unit_scale` (default 1.0 = metres); a bounding box over 1000 m after scaling is refused (`err:model.out_of_range`) |
| Triangles | polygons are fan-triangulated in file order after a planarity check; non-planar quads are split on the shorter diagonal, ties to the lower vertex index |
| Normals | file normals are kept; missing normals are recomputed as area-weighted vertex normals with a crease option; no normal is invented for degenerate triangles (they are dropped and counted) |
| UVs | first UV set only becomes the corner UVs (`cmd:geometry.set_corner_uv` form); others are dropped and reported |
| Vertex colours, extra sets | dropped and reported |
| Materials | each source material becomes an ART `Material` with the closest family (`metallic > 0.5` Metal, else by name tokens, else Matte) and a base-colour ramp chosen by `ImportOptions.ramp_strategy` (`Nearest` ramp of the art direction to the base colour in OKLab, or a named ramp); textures become project images referenced by the material's texture binding (`rendering/material-lighting.md` section 6) |
| Skins | a glTF skin becomes a RIG `Skeleton` with bone names from node names; weights are normalised and truncated to 4 influences by largest weight, ties to the lower joint index; truncation is reported |
| Animations | each glTF animation becomes an ANI clip with channels per bone (rotation, translation, scale), sampled keys kept as written with linear or step interpolation; cubic-spline tangents are converted to Bezier handles |
| Cameras, lights, extras | not imported; reported as `ignored` |

Everything dropped or approximated is returned in `ImportReport { dropped: Vec<{kind, count}>, approximated: Vec<{kind, count, reason}>, counts }`; nothing is dropped silently (REQ-GEO-1402).

**Limits.** File at most 64 MiB; at most 1 048 576 vertices and 2 097 152 triangles after import (`limit.max_mesh_vertices`, `limit.max_mesh_triangles` of SYN limits are the same numbers); at most 4096 nodes; at most 256 materials; at most 64 textures of at most 4096 x 4096. The parser is total: it never panics and never reads outside the supplied bytes; external references (`uri` that is not an embedded data URI or a sibling file supplied in `ImportFiles`) are refused (`err:model.external_reference`).

**Re-import.** `cmd:model.reimport` takes a changed file for an asset created by `model.import`, matches nodes by the `Provenance` source path (glTF node index chain and name; OBJ group name) and applies the result with EDIT reconciliation (`editor/non-destructive/reconciliation.md`): manual overrides anchored to parts survive, unmatched ones become conflicts. It never deletes nodes the artist added. Material and animation assignments are matched by name: an assignment whose name the new file lacks is dropped by the job, so the command is destructive (`architecture/derived-content.md` section 6.7) and carries `confirm_lose`, the count of such assignments that the dry run reports; assignments whose names the new file still has are kept.

## 2. Hierarchies and transforms

Object hierarchy and transformation are the existing node tree and `cmd:node.create`, `cmd:node.reparent`, `cmd:node.reorder`, `cmd:node.set_transform`, `cmd:node.rename`, `cmd:node.delete`; pivots are the node origin (`Transform` of the node). This file adds only the queries the 3D workspace needs: `qry:model.hierarchy` (nodes with evaluated world transform and bounds) and the rule that reparenting through the workspace keeps the world transform (`cmd:node.reparent` with `keep_world = true`, existing field).

## 3. Modifiers

A **modifier stack** is an ordered list of non-destructive geometry operations on one node's `Geometry`. It is stored as the extension component `eidovra.modifiers.v1` (a request asks DATA to promote it to `ComponentKey::Modifiers`, ADR-1406). Evaluation is pure: `evaluated = fold(stack, base)`, and the base geometry is never changed by the stack.

```rust
pub struct Modifier { pub id: Id<Modifier>, pub enabled: bool, pub kind: ModifierKind, pub opacity: f64 /* 0..=1: blend of evaluated vertex positions toward the input, 1.0 default */ }
pub enum ModifierKind {
    Subdivide { levels: u8 },                                       // GEO subdivision.md; levels <= 4
    Mirror { axis: Axis, merge_distance: f64, clip: bool },
    Array { count: u32, offset: Vec3, relative: bool },             // count 1..=256
    Bevel { width: f64, segments: u8 },                             // segments 1..=8
    Displace { scale: f64, amplitude: f64, octaves: u8, stream: SmolStr }, // SYN displace operation
    Bend { angle: f64, axis: Axis }, Twist { angle: f64, axis: Axis },     // SYN deform rules
    Solidify { thickness: f64 },
    Decimate { ratio: f64 },                                        // 0 < ratio <= 1, deterministic edge collapse by error then index
    Smooth { iterations: u8, factor: f64 },
    Weld { distance: f64 },
}
```

The evaluation of each kind is the GEO algorithm of the same name where one exists (`subdivision.md`, `mesh3.md`) or the SYN catalogue operation (`displace`, `bend`, `twist`); this file does not restate them. Order matters and is the list order. A modifier that produces more than `limit.max_mesh_triangles` fails the stack at that modifier (`err:model.modifier_failed` with its id); the stack's evaluation up to that point is not committed. The evaluated mesh is cached by `(base hash, stack hash)` in the derived store. The renderer gathers the **evaluated** geometry; pixel overrides (EDIT) anchor to part identity and so survive modifier changes by the existing reconciliation.

### REQ-GEO-1400 — Import produces ordinary assets

- **Statement:** `cmd:model.import` of a valid file creates one asset whose nodes, geometry, materials, skeletons and clips are those of the mapping table, validates under every existing invariant, and leaves no import-only state besides provenance.
- **Priority:** must

#### AC-GEO-1400.1 — Fixture import

- **Criterion:** Importing the fixture GLB (3 nodes, 2 meshes of 120 and 80 triangles, 1 material, 1 texture, 1 skin of 4 joints, 1 animation of 30 keys) creates 3 nodes, geometry with 200 triangles, 1 material, 1 image, 1 skeleton of 4 bones and 1 clip, and the document passes validation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import-glb-3-nodes")].
do := [Out is geo.import(Fixture)].
expect := [geo.node_count(Out) == 3, geo.triangle_count(Out) == 200, geo.material_count(Out) == 1, geo.image_count(Out) == 1, geo.bone_count(Out) == 4, geo.clip_count(Out) == 1, geo.document_valid(Out) == true].
```

### REQ-GEO-1401 — The importer is total and bounded

- **Statement:** For every byte string, `cmd:model.import` returns an import result or one error value; it never panics, reads no file other than those supplied, and refuses files above the limits before allocating the result.
- **Priority:** must

#### AC-GEO-1401.1 — Fuzz

- **Criterion:** For 10 minutes of generated and mutated glTF, GLB and OBJ inputs, the importer returns a value or an `err:model.*` code in 100% of runs, with zero panics and zero reads outside the supplied bytes.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Bytes, array(u8),
        holds(geo.import_outcome_is_value_or_error(Bytes))
        & holds(geo.import_external_reads(Bytes) == 0)).
evidence := timed(gen.ModelFileBytes, 600).
```

### REQ-GEO-1402 — Loss on import is reported

- **Statement:** Every dropped or approximated source element appears in `ImportReport` with its kind and count; a file whose only content is dropped elements fails with `err:model.nothing_importable`.
- **Priority:** must

#### AC-GEO-1402.1 — Report

- **Criterion:** Importing the fixture with 2 UV sets, vertex colours, 1 camera, 1 light and a 6-influence skin reports `dropped` containing `uv_set 1`, `vertex_colour 1`, `camera 1`, `light 1` and `approximated` containing `skin_influences 1`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.import_report(geo.fixture_lossy_gltf()) == geo.expected_lossy_report()).
evidence := concrete.
```

### REQ-GEO-1403 — Re-import keeps manual work

- **Statement:** `cmd:model.reimport` matches nodes by provenance path, keeps nodes and overrides the artist added, applies EDIT reconciliation to anchored overrides, and reports unmatched overrides as conflicts without deleting them; an assignment by name that the new file lacks is removed only under the destructive guard (`architecture/derived-content.md` section 6.7), with `confirm_lose`.
- **Priority:** must

#### AC-GEO-1403.1 — Added node survives

- **Criterion:** After adding a node `marker` under the imported root and re-importing a file whose mesh gained 10 triangles, `marker` still exists, the mesh has the new triangles, and the conflict count is 0. A `cmd:model.reimport` of a file that lacks an assigned material or animation whose `confirm_lose` differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import-glb-3-nodes"), fixture("import-glb-3-nodes-plus-10-triangles")].
do := [A is geo.import(First), B is geo.add_node_marker(A), C is geo.reimport(B, Second)].
expect := [geo.node_exists(C, "marker") == true, geo.triangle_count(C) == 210, geo.conflict_count(C) == 0].
```

### REQ-GEO-1404 — Modifier stacks are pure and ordered

- **Statement:** The evaluated geometry is the left fold of the enabled modifiers over the base geometry; disabling a modifier or setting its opacity to 0 gives the geometry without it; the base geometry is unchanged by every modifier command.
- **Priority:** must

#### AC-GEO-1404.1 — Fold

- **Criterion:** For 500 generated stacks of up to 6 modifiers, evaluating the stack equals applying each enabled modifier in order to the base, and the base mesh hash before and after is equal.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, geo.modifier_case,
        holds(geo.evaluated(Case) == geo.fold_modifiers(geo.enabled(Case), geo.base(Case)))
        & holds(geo.mesh_hash(geo.base(Case)) == geo.mesh_hash(geo.base_after(Case)))).
evidence := sampled(gen.ModifierCase, 500).
```

#### AC-GEO-1404.2 — Failure names the modifier

- **Criterion:** A stack of `Subdivide { levels: 4 }` twice on a base of 600 000 triangles fails at the second modifier with `err:model.modifier_failed` naming its id, and the evaluated geometry is not stored.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.stack_error(geo.fixture_double_subdivide_600k()) == Err("model.modifier_failed")).
evidence := concrete.
```

### INV-GEO-1400 — Modifiers never mutate the base

- **Statement:** For every modifier command and every stack, the stored `Geometry` component of the node is byte-identical before and after the command.
- **Verification:** property

```formal
statement := all(Case, geo.modifier_command_case,
        holds(geo.geometry_bytes(geo.state_after(Case)) == geo.geometry_bytes(geo.state_before(Case)))).
evidence := universal.
```

### TEST-GEO-1400 — Import and modifiers
- **Verifies:** AC-GEO-1400.1, AC-GEO-1401.1, AC-GEO-1402.1, AC-GEO-1403.1, AC-GEO-1404.1, AC-GEO-1404.2, INV-GEO-1400
- **Method:** integration

## 4. Commands and queries

```rust
pub enum ModelCommand {
    Import { document: Id<Document>, file: ImportFile, companions: Vec<ImportFile>, options: ImportOptions },
    Reimport { document: Id<Document>, asset: Id<Asset>, file: ImportFile, companions: Vec<ImportFile>, options: ImportOptions, confirm_lose: u32 },
    ModifierAdd { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, index: Option<u32>, kind: ModifierKind },
    ModifierUpdate { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, modifier: Id<Modifier>, kind: ModifierKind, enabled: bool, opacity: f64 },
    ModifierRemove { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, modifier: Id<Modifier> },
    ModifierReorder { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, modifier: Id<Modifier>, index: u32 },
}
pub enum ModelQuery {
    ImportPreview { file: ImportFile, companions: Vec<ImportFile>, options: ImportOptions },
    Hierarchy { document: Id<Document>, asset: Id<Asset> },
    ModifierList { document: Id<Document>, asset: Id<Asset>, node: Id<Node> },
    Evaluated { document: Id<Document>, asset: Id<Asset>, node: Id<Node> },
}
```

### cmd:model.import — Import a 3D model as an asset

- **Satisfies:** REQ-GEO-1400, REQ-GEO-1401, REQ-GEO-1402
- **Gating:** REQ-GEO-1400, REQ-GEO-1401, REQ-GEO-1402
- **Effects:** eff:Job: one import job; the document change is committed on the job result (ADR-0139)
- **Limits:** section 1 limits
- **Payload:** `Import`.
- **Result:** `{ job: JobId }`; the job result holds `{ asset: Id<Asset>, report: ImportReport }`.
- **Errors:** `err:document.not_found`, `err:model.unsupported_format`, `err:model.parse_failed`, `err:model.external_reference`, `err:model.out_of_range`, `err:model.limit_exceeded`, `err:model.nothing_importable`, `err:job.base_revision_stale`.
- **Undo:** one entry on commit; images and skeleton are removed with the asset.
- **Surfaces:** MCP `model_import`; CLI `eidovra model import`; UI `ui:panel.gen_model_import`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-GEO-1400` |
| 2 | `geo.format_unsupported(File)` | `err:model.unsupported_format` | `REQ-GEO-1400` |
| 3 | `geo.file_over_limit(File, Companions)` | `err:model.limit_exceeded` | `REQ-GEO-1401` |
| 4 | `true` | `ok(State, Importing(geo.import_job(State, Document, File)), [Job(geo.import_request(State, Document, File, Companions, Options))])` | `REQ-GEO-1400` |

The remaining codes arise in the job and are returned as the job's failure: `err:model.parse_failed`, `err:model.external_reference`, `err:model.out_of_range`, `err:model.nothing_importable`.

### cmd:model.reimport — Re-import a changed model file

- **Satisfies:** REQ-GEO-1403
- **Gating:** REQ-GEO-1403
- **Effects:** eff:Job: one import job
- **Limits:** as import
- **Payload:** `Reimport { document, asset, file, companions, options, confirm_lose: u32 }` (the variant of `ModelCommand` above), where `confirm_lose` is the number of assignments by name (materials and animations of the asset) that the new file lacks, as the dry run reports it for the same asset and file; it is required when that count is above 0.
- **Result:** `{ job: JobId }`; the job result holds the report and the conflict count.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:model.not_imported`, `err:destructive.confirm_mismatch` (details `expected`, `actual`), and the codes of `cmd:model.import`.
- **Undo:** one undo step restores every assignment the job removed (one entry on commit).
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when assigned materials or animations that the new file lacks would be dropped; removes the assignments by name that no longer exist; the dry run reports the counts by kind (materials, animations) and the names in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP `model_reimport`; CLI `eidovra model reimport`; UI: the Re-import action of the model import panel (`frontend/panels/gen-model-import.md`), which shows the dry-run count of dropped assignments before the action is enabled.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-GEO-1403` |
| 2 | `\+ geo.asset_was_imported(State, Document, Asset)` | `err:model.not_imported` | `REQ-GEO-1403` |
| 3 | `geo.dropped_assignment_count(State, Document, Asset, File) > 0, ConfirmLose \== destructive.dry_run_count(State, Document, Asset, File)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 4 | `true` | `ok(State, Importing(geo.import_job(State, Document, File)), [Job(geo.reimport_request(State, Document, Asset, File, Companions, Options))])` | `REQ-GEO-1403` |

### cmd:model.modifier_add — Add a modifier

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Effects:** none
- **Limits:** at most 32 modifiers per node
- **Payload:** `ModifierAdd`.
- **Result:** `{ modifier: Id<Modifier> }`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:model.invalid_modifier`, `err:model.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `model_modifier_add`; CLI `eidovra model modifier-add`; UI `ui:panel.gen_modifiers`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-GEO-1404` |
| 2 | `geo.modifier_invalid(Kind)` | `err:model.invalid_modifier` | `REQ-GEO-1404` |
| 3 | `geo.modifier_count(State, Document, Asset, Node) >= 32` | `err:model.limit_exceeded` | `REQ-GEO-1404` |
| 4 | `true` | `ok(geo.with_modifier(State, Document, Asset, Node, Index, Kind), Added(geo.next_modifier_id(State)), [])` | `REQ-GEO-1404` |

### cmd:model.modifier_update — Change a modifier

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Effects:** none
- **Limits:** none
- **Payload:** `ModifierUpdate`.
- **Result:** `{}`.
- **Errors:** `err:document.not_found`, `err:model.modifier_not_found`, `err:model.invalid_modifier`.
- **Undo:** one entry.
- **Surfaces:** MCP `model_modifier_update`; CLI `eidovra model modifier-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.modifier_exists(State, Document, Asset, Node, Modifier)` | `err:model.modifier_not_found` | `REQ-GEO-1404` |
| 2 | `geo.modifier_invalid(Kind) or Opacity < 0.0 or Opacity > 1.0` | `err:model.invalid_modifier` | `REQ-GEO-1404` |
| 3 | `true` | `ok(geo.with_modifier_updated(State, Document, Asset, Node, Modifier, Kind, Enabled, Opacity), Updated(), [])` | `REQ-GEO-1404` |

### cmd:model.modifier_remove — Remove a modifier

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Effects:** none
- **Limits:** none
- **Payload:** `ModifierRemove`.
- **Result:** `{}`.
- **Errors:** `err:document.not_found`, `err:model.modifier_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `model_modifier_remove`; CLI `eidovra model modifier-remove`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.modifier_exists(State, Document, Asset, Node, Modifier)` | `err:model.modifier_not_found` | `REQ-GEO-1404` |
| 2 | `true` | `ok(geo.without_modifier(State, Document, Asset, Node, Modifier), Removed(), [])` | `REQ-GEO-1404` |

### cmd:model.modifier_reorder — Move a modifier in the stack

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Effects:** none
- **Limits:** none
- **Payload:** `ModifierReorder`.
- **Result:** `{}`.
- **Errors:** `err:document.not_found`, `err:model.modifier_not_found`, `err:model.invalid_modifier`.
- **Undo:** one entry.
- **Surfaces:** MCP `model_modifier_reorder`; CLI `eidovra model modifier-reorder`; UI drag in `ui:panel.gen_modifiers`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.modifier_exists(State, Document, Asset, Node, Modifier)` | `err:model.modifier_not_found` | `REQ-GEO-1404` |
| 2 | `Index >= geo.modifier_count(State, Document, Asset, Node)` | `err:model.invalid_modifier` | `REQ-GEO-1404` |
| 3 | `true` | `ok(geo.with_modifier_moved(State, Document, Asset, Node, Modifier, Index), Reordered(), [])` | `REQ-GEO-1404` |

### qry:model.import_preview — Inspect a model file without importing

- **Satisfies:** REQ-GEO-1402
- **Gating:** REQ-GEO-1402
- **Limits:** as import (the parse is bounded)
- **Parameters:** `ImportPreview`.
- **Result:** `{ nodes, triangles, vertices, materials, textures, skins, animations, report: ImportReport, bounds_m: Aabb3 }`.
- **Errors:** `err:model.unsupported_format`, `err:model.parse_failed`, `err:model.external_reference`, `err:model.limit_exceeded`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `geo.format_unsupported(File)` | `err:model.unsupported_format` | `REQ-GEO-1402` |
| 2 | `true` | `ok(geo.import_preview_of(File, Companions, Options))` | `REQ-GEO-1402` |

### qry:model.hierarchy — Nodes with world transforms and bounds

- **Satisfies:** REQ-GEO-1400
- **Gating:** REQ-GEO-1400
- **Limits:** at most 4096 nodes
- **Parameters:** `Hierarchy`.
- **Result:** `Vec<{ node, parent, name, world: Transform, bounds_m: Aabb3, has_geometry: bool, has_skeleton: bool, modifier_count: u32 }>` in depth-first child order.
- **Errors:** `err:document.not_found`, `err:asset.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-GEO-1400` |
| 2 | `true` | `ok(geo.hierarchy_of(State, Document, Asset))` | `REQ-GEO-1400` |

### qry:model.modifier_list — Modifiers of a node

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Limits:** none
- **Parameters:** `ModifierList`.
- **Result:** `Vec<Modifier>` in stack order.
- **Errors:** `err:document.not_found`, `err:node.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-GEO-1404` |
| 2 | `true` | `ok(geo.modifiers_of(State, Document, Asset, Node))` | `REQ-GEO-1404` |

### qry:model.evaluated — Statistics of the evaluated geometry

- **Satisfies:** REQ-GEO-1404
- **Gating:** REQ-GEO-1404
- **Limits:** none
- **Parameters:** `Evaluated`.
- **Result:** `{ vertices: u32, triangles: u32, bounds_m: Aabb3, mesh_hash: ContentHash, failed_modifier: Option<Id<Modifier>> }`.
- **Errors:** `err:document.not_found`, `err:node.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-GEO-1404` |
| 2 | `true` | `ok(geo.evaluated_stats(State, Document, Asset, Node))` | `REQ-GEO-1404` |

## 5. Errors

| Code | When | Details |
|---|---|---|
| `err:model.unsupported_format` | the format is not in the table of section 1 | `format` |
| `err:model.parse_failed` | the file is malformed | `reason`, `offset` |
| `err:model.external_reference` | the file names a resource that was not supplied | `uri` |
| `err:model.out_of_range` | a value (bounds, scale, index) is outside its range | `field` |
| `err:model.limit_exceeded` | a size or count limit | `limit`, `value`, `max` |
| `err:model.nothing_importable` | every element was dropped | none |
| `err:model.not_imported` | the asset has no import provenance | `asset` |
| `err:model.invalid_modifier` | a modifier field is invalid | `field` |
| `err:model.modifier_not_found` | unknown modifier id | `modifier` |
| `err:model.modifier_failed` | a stack evaluation failed at a modifier | `modifier`, `reason` |
