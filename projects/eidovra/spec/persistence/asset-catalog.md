# Project asset catalog: organisation, search, variants and templates

Owner: PER. Namespace `catalog` (PER request CR-PER-1 adds it to `architecture/contracts.md` §9.1). Decisions: ADR-1461 (catalog facts live beside the entity they describe, in its document), ADR-1462
(search is exact and deterministic), ADR-1463 (asset variants are lineages, not copies). Requirements: REQ-PER-140 to REQ-PER-147. Reuses: `Overlay`, `Lineage` and the resolution rules of
`environments/composition.md` §2; `AnyId` and owner resolution of `target-resolution.md`; the derived cache of `dependencies-cache-gc.md` §4.

## 1. Purpose and terms

A project holds thousands of assets across documents. This file defines how an artist organises, finds, previews, specialises and reuses them without copying, and what is stored.

- **Catalog entity** (`term:catalog-entity`): Any entity that has an `AnyId` and a stored owner: an asset, a scene, a tile kit, a clip, a sprite, a generator instance, a document, or a library entry (palette, material, brush, generator, colour ramp, pattern, font).
- **Folder** (`term:catalog-folder`): A path of up to 8 segments that places an entity in the browser's tree. A folder exists while an entity names it; there is no folder record.
- **Tag** (`term:catalog-tag`): A short label on an entity, shared project-wide by spelling.
- **Collection** (`term:catalog-collection`): A named group of entities, a second label namespace orthogonal to folders; an entity may be in many.
- **Asset variant** (`term:asset-variant`): An asset whose lineage names a base asset and an overlay of overrides; it follows its base.
- **Asset template** (`term:asset-template`): An asset marked `template`, from which new assets are created as variants or as copies.

## 2. What is stored and where

### type:CatalogInfo

- **Owner:** PER

```rust
pub struct CatalogInfo {
    pub folder: FolderPath,                 // "" is the root
    pub tags: OrdSet<CatalogTag>,           // at most 32
    pub collections: OrdSet<CollectionName>,// at most 16
    pub description: SmolStr,               // at most 1024 bytes; user-authored text (import-export.md REQ-PER-132)
    pub template: bool,
    pub keep: bool,                         // a root of the unused analysis (dependency-graph.md §3); default false
    pub thumbnail_view: ThumbnailView,
}

/// Segments `[a-z0-9][a-z0-9_-]{0,31}` joined by `/`, at most 8 segments, at most 256 bytes; no empty segment, no leading or trailing `/`.
pub struct FolderPath(SmolStr);
/// Regex `[a-z][a-z0-9_:-]{0,31}`. A tag containing `:` is a namespaced tag; the part before the first `:` is its group in the UI.
pub struct CatalogTag(SmolStr);
/// Regex `[A-Za-z0-9][A-Za-z0-9 _-]{0,47}`, compared case-sensitively.
pub struct CollectionName(SmolStr);

pub enum ThumbnailView {
    /// The canonical render of the asset's default view at frame 0 (as `asset-browser.md` shows today).
    Default,
    /// A frame of the asset's default clip, by time in microseconds.
    AtTime(i64),
    /// The canonical render through a named render binding of the document.
    Binding(Id<RenderBinding>),
}
```

### type:LibraryRef

- **Owner:** PER

```rust
/// One entry of a `Libraries` table (data-model/project-document.md): the key of `Project::library_catalog`. One variant per table.
pub enum LibraryRef {
    Palette(Id<LibraryPalette>),
    Material(Id<Material>),
    Brush(Id<Brush>),
    Generator(Id<Generator>),
    ColourRamp(Id<ColorRamp>),
    Pattern(Id<Pattern>),
    Audio(Id<AudioAsset>),
    Easing(EasingName),
    CameraPreset(Id<CameraPreset>),
    LightingPreset(Id<LightingPreset>),
    Font(ContentHash),
}
```

- **Entities that live in a document** (asset, scene, tile kit, clip, sprite, generator instance, the document itself): their `CatalogInfo` is in `Document::catalog: OrdMap<AnyId, CatalogInfo>` (DATA request CR-PER-2), keyed by the `AnyId` of the entity. It is document content: it
  is branched, revised, undone, merged and diffed with the document, and an agent may edit it on its own branch. An entity with no entry has `CatalogInfo::default()` (root folder, no tags). An entry equal to the default is not stored (INV-PER-020).
- **Library entries** (`Libraries` fields, project scope): their `CatalogInfo` is in `Project::library_catalog: OrdMap<LibraryRef, CatalogInfo>` (CR-PER-2). It is a project-scope table record: a `ProjectEdit` (`history-undo.md` §2.1), recorded on the project branch and undoable on the project stack (`library-scope.md` §1, rules 2 and 3). The same `cmd:catalog.info_set` writes it and the rule applies by target.
- **Asset lineages.** The lineage of an asset variant is `Document::asset_lineages: OrdMap<Id<Asset>, Lineage>` (CR-ENV-1; type `Lineage` of `environments/composition.md` §2). A variant asset stores a single root node of its own plus the nodes its overlay `Add`s; its effective tree is the base's
  effective tree with the overlay applied (§6).
[checks: PC-C3-37, PC-C3-38, PC-C3-39, PC-C3-40, AC-PER-140.3, AC-PER-140.4]

Thumbnails and previews are never stored in the document: they are derived artifacts (§5). [checks: AC-PER-142.3]

## 3. Search and filtering

### type:CatalogQuery

- **Owner:** PER

```rust
pub struct CatalogQuery {
    pub text: SmolStr,                       // at most 256 bytes; empty matches all
    pub kinds: Vec<CatalogKind>,             // empty = every kind
    pub tags_all: Vec<CatalogTag>,           // the entity has every tag
    pub tags_any: Vec<CatalogTag>,           // the entity has at least one (ignored when empty)
    pub tags_none: Vec<CatalogTag>,          // the entity has none
    pub collections_any: Vec<CollectionName>,
    pub folder: Option<FolderPath>,          // entities in this folder
    pub recursive: bool,                     // and in its subfolders
    pub documents: Vec<Id<Document>>,        // empty = every document of the project
    pub variants_of: Option<AssetRef>,       // only variants (transitively) of this asset
    pub usage: UsageFilter,                  // Any | Used | Unused (dependency-graph.md §3)
    pub modified_after: Option<Timestamp>,   // the revision time of the entity's last change on the active branch
    pub sort: CatalogSort,
    pub after: Option<CatalogCursor>,
    pub limit: u32,                          // 1..=512
}

pub enum CatalogKind { Asset, Scene, TileKit, Clip, Sprite, GeneratorInstance, Document, Palette, Material, Brush, Generator, ColourRamp, Pattern, Font, FxPreset, Easing }
pub enum UsageFilter { Any, Used, Unused }
pub enum CatalogSort { Name, Kind, Modified, Folder }
```

**Text matching (ADR-1462).** `text` is split into tokens at Unicode whitespace; each token is NFC-normalised and Unicode case-folded. An entity matches if **every** token is a substring of the case-folded name, the case-folded folder path, one of its tags, one of its collection names or its
description. There is no fuzzy matching and no ranking by relevance, so results never depend on an index implementation. The order is `(sort key, kind, id)` ascending, except that when the sort key is `Modified` the rows are newest first, ties broken by `(kind, id)` ascending (ADR-1643 item 25). A cursor is the last `(sort key, kind, id)` of the previous page. [checks: AC-PER-141.10, AC-PER-141.11, AC-PER-141.12, AC-PER-141.8, AC-PER-141.7]

`FxPreset` and `Easing` are the entries of `Project::fx_presets` (EDIT) and `Libraries::easings` (ANI) once those slices' requests are accepted; until then a search over them returns no rows. Shared character rigs are assets (an `Asset` with a skeleton component) and shared animation libraries are documents of clips, so a shared character rig is listed by kind `Asset`, and a shared animation library is listed by kind `Document` and its clips by kind `Clip` (ADR-1643 item 26). [checks: AC-PER-141.4, AC-PER-141.9]

**Kinds that are not asset-like.** `CatalogKind::Clip` and `Sprite` entities are listed with the name of their owner as the folder prefix when their own `CatalogInfo` has none, so a clip in the animation library of a document appears under that document's name. [checks: AC-PER-143.2]

### qry:catalog.search — Search the project catalog

- **Satisfies:** REQ-PER-141
- **Parameters:** `{ project: Id<Project>, query: CatalogQuery }`
- **Result:** `{ rows: Vec<CatalogRow>, next: Option<CatalogCursor>, total: u64 }` where `CatalogRow { kind, id: AnyId, document: Option<Id<Document>>, name, info: CatalogInfo, thumbnail: ThumbnailState, used: bool, variant_of: Option<AssetRef>, revision: Option<RevisionId> }`.
- **Errors:** `err:project.not_found`, `err:catalog.query_invalid`

`total` is exact and is computed over the same filter. A query over documents not currently open reads each document's `catalog` table and the entity names from the stored `Document` objects (the `Referrers`-style round of `dependencies-cache-gc.md` §1.2); a document that is
unavailable contributes no rows and is listed in `unavailable: Vec<Id<Document>>` of the result. [checks: AC-PER-141.5, AC-PER-141.6, AC-PER-141.1]

### qry:catalog.get — One entity's catalog view

- **Satisfies:** REQ-PER-140
- **Parameters:** `{ project, entity: AnyId }`
- **Result:** `CatalogDetail { row: CatalogRow, collections: Vec<CollectionName>, referrers: u32, dependencies: u32, variants: u32, lineage: Vec<AssetRef> }` (`lineage` is the base chain from the nearest base to the root base).
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`

### qry:catalog.tags — Tags and collections in use

- **Satisfies:** REQ-PER-140
- **Parameters:** `{ project, group: Option<SmolStr> }`
- **Result:** `{ tags: Vec<(CatalogTag, u32)>, collections: Vec<(CollectionName, u32)> }` with usage counts, in ascending name order.
- **Errors:** `err:project.not_found`

### qry:catalog.folders — The folder tree

- **Satisfies:** REQ-PER-140
- **Parameters:** `{ project, root: FolderPath, depth: u8 }`
- **Result:** `Vec<FolderRow { path, entity_count: u32, child_count: u32 }>` pre-order, children in ascending name order; `entity_count` is direct members.
- **Errors:** `err:project.not_found`, `err:catalog.query_invalid`

### qry:catalog.variants — Variants of an asset

- **Satisfies:** REQ-PER-144
- **Parameters:** `{ project, base: AssetRef, transitive: bool }`
- **Result:** `Vec<(AssetRef, u8)>` with the lineage depth of each variant, ordered by `(depth, document, asset)`.
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`

## 4. Setting catalog facts

### cmd:catalog.info_set — Replace the catalog info of an entity

- **Satisfies:** REQ-PER-140
- **Payload:** `{ project: Id<Project>, entity: AnyId, info: CatalogInfo }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`, `err:catalog.info_invalid`, `err:permission.denied`
- **Undo:** For a document entity, one step restores the previous info (document content). For a library entry, one project-stack step (`ProjectEdit`, `history-undo.md` §2.1).
- **Surfaces:** MCP tool `catalog_info_set`; CLI `eidovra catalog info-set`; UI: `ui:panel.scene_asset_catalog` inspector and context menu entries; drag onto a folder or collection.

The value replaces the whole `CatalogInfo` (payload rules of DATA `commands-asset.md`). Validation: grammar of each path, tag and collection name; counts within limits; `template` only on assets; `thumbnail_view` binding, if any, exists in the owner document.
Bulk changes across many entities and documents (tagging a selection, moving a folder, renaming a tag or a collection) are project operations (`project-operations.md`), which apply this command's effect to every target in one transaction. [checks: AC-PER-140.5, AC-PER-140.6, AC-PER-140.7, AC-PER-140.8, AC-PER-140.9, AC-PER-140.10]

## 5. Thumbnails and previews

A thumbnail is the canonical render of the entity at the size requested, produced by a job and cached as a derived artifact (`DerivedKind::Thumbnail`). The key is the hash of: the entity's resolved key (`environments/composition.md` §6 for assets), its `ThumbnailView`, the art direction hash,
the size and the renderer version. Equal keys give equal bytes (REQ-REN determinism). A thumbnail is **stale-safe**: a change to the entity or anything it resolves through changes the key, so the old image is never shown for the new state; while the new one is computed the old image may be shown with `stale = true`. [checks: PC-C3-41, AC-PER-142.7, AC-PER-142.8, AC-PER-142.9]

### type:ThumbnailState

- **Owner:** PER

```rust
pub enum ThumbnailState {
    /// The derived image for the current key exists.
    Ready { hash: ContentHash, w: u16, h: u16 },
    /// A job is computing it, or it is stale and a job is queued.
    Pending { stale: Option<ContentHash> },
    /// The kind has no pixels (a palette shows swatches, a document its first sprite): the browser draws the kind's glyph or swatches from data.
    Symbolic,
    /// The render failed; the code is the render error.
    Failed { code: SmolStr },
}
```

### qry:catalog.thumbnail — Thumbnail state and bytes reference

- **Satisfies:** REQ-PER-142
- **Parameters:** `{ project, entity: AnyId, size: ThumbnailSize }` with `ThumbnailSize` one of `S64`, `S128`, `S256`, `S512`
- **Result:** `ThumbnailState`
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`

The bytes of a `Ready` image are read through `qry:render.cache_status` and the cache pack (`dependencies-cache-gc.md` §4). A request for a missing key enqueues one job (`JobKind::Thumbnail`); the bound of concurrent thumbnail jobs is `limit.per_thumbnail_jobs_max` = 2 and each job is cancelable (`effects-jobs.md`). A project with 10,000 entities
renders only thumbnails that are requested, in request order, never all at once. [checks: PC-C3-42, AC-PER-142.4, AC-PER-142.5, AC-PER-142.6]

## 6. Asset variants

An **asset variant** specialises a base asset: another colour set, another weapon on the same body, a damaged version. It stores only the difference.

### 6.1 Rules

1. The lineage of a variant is `Lineage { base: LineageBase::Asset(base), overlay }` in `Document::asset_lineages` (`environments/composition.md` §2). Paths are `node/<member nod_id>/<field>` (`environments/composition.md` §2.2), plus `Add` of nodes under `children`.
2. The effective value of a variant is `resolve(base)` with the overlay applied. A change to the base reaches the variant at the next evaluation (class L, `environments/composition.md` §6); no command touches the variant.
3. A variant may itself have variants: lineage depth at most 8 (`environments/composition.md` §5). A cycle is `err:catalog.cycle`.
4. A scene placing a variant uses `AssetRef` of the variant; its own overlay applies on top (`environments/composition.md` §6 evaluation order, steps 1 and 4).
5. Deleting a base asset is refused while a variant names it (row R44, `Reject`); the referrers list names the variants.
6. **Per-variant artistic overrides survive base changes:** an overlay entry addressed to a node that the base deletes is orphaned, not dropped (`environments/composition.md` §4.4), and pixel corrections of a variant are override layers anchored to node ids (`environments/composition.md` §7).
[checks: PC-C3-43, PC-C3-44, AC-PER-144.4, AC-PER-144.5]

### cmd:catalog.variant_create — Create a variant of an asset

- **Satisfies:** REQ-PER-144
- **Payload:** `{ project, document: Id<Document>, base: AssetRef, name: AssetName, overlay: Overlay }`
- **Result:** `Id<Asset>`, authored (prefix `ast`) in `document`.
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:catalog.entity_not_found`, `err:catalog.cycle`, `err:catalog.lineage_too_deep`, `err:scene.override_path_invalid`, `err:scene.override_value_invalid`, `err:asset.in_use`, `err:validate.id_exhausted`
- **Undo:** One step removes the variant and its lineage.
- **Surfaces:** MCP tool `catalog_variant_create`; CLI `eidovra catalog variant-create`; UI: `ui:panel.scene_asset_catalog` context menu "New variant"; `ui:panel.scene_instance_overrides` "Make unique".

### cmd:catalog.variant_override_set — Set an override of a variant

- **Satisfies:** REQ-PER-144
- **Payload:** `{ project, asset: AssetRef, path: PropPath, entry: OverlayEntry }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`, `err:catalog.not_a_variant`, `err:scene.override_path_invalid`, `err:scene.override_value_invalid`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous entry.
- **Surfaces:** MCP tool `catalog_variant_override_set`; CLI `eidovra catalog variant-override-set`; UI: the property inspector when a variant is open (a field edit with the variant's origin marker).

### cmd:catalog.variant_override_clear — Clear an override of a variant

- **Satisfies:** REQ-PER-144
- **Payload:** `{ project, asset: AssetRef, path: PropPath }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`, `err:catalog.not_a_variant`, `err:scene.override_not_found`
- **Undo:** One step restores the entry.
- **Surfaces:** MCP tool `catalog_variant_override_clear`; CLI `eidovra catalog variant-override-clear`; UI: revert-to-inherited control in the property inspector.

### cmd:catalog.variant_rebase — Change the base of a variant

- **Satisfies:** REQ-PER-144
- **Payload:** `{ project, asset: AssetRef, base: AssetRef }`
- **Result:** `u32`, the number of entries that became orphaned.
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`, `err:catalog.not_a_variant`, `err:catalog.cycle`, `err:catalog.lineage_too_deep`
- **Undo:** One step restores the previous base.
- **Surfaces:** MCP tool `catalog_variant_rebase`; CLI `eidovra catalog variant-rebase`; UI: `ui:panel.scene_asset_catalog` inspector "Change base".

### cmd:catalog.variant_detach — Turn a variant into an independent asset

- **Satisfies:** REQ-PER-144
- **Payload:** `{ project, asset: AssetRef }`
- **Result:** `u32`, the number of nodes materialised.
- **Errors:** `err:project.not_found`, `err:catalog.entity_not_found`, `err:catalog.not_a_variant`, `err:scene.limit_exceeded`
- **Undo:** One step restores the lineage and removes the materialised nodes.
- **Surfaces:** MCP tool `catalog_variant_detach`; CLI `eidovra catalog variant-detach`; UI: `ui:panel.scene_asset_catalog` inspector "Detach from base".

The effective tree of the variant becomes its stored tree with fresh authored ids; override layers of the variant are re-anchored to the new ids; the lineage entry is removed. Scenes that place the variant are unchanged. [checks: AC-PER-144.6, AC-PER-144.7, AC-PER-144.8, AC-PER-144.9]

## 7. Asset templates

### cmd:catalog.template_instantiate — Create an asset from a template

- **Satisfies:** REQ-PER-145
- **Payload:** `{ project, template: AssetRef, document: Id<Document>, name: AssetName, mode: InstantiateMode }`
- **Result:** `Id<Asset>`
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:catalog.entity_not_found`, `err:catalog.not_a_template`, `err:asset.in_use`, `err:catalog.cycle`, `err:validate.id_exhausted`
- **Undo:** One step removes the new asset (and its lineage and catalog entry).
- **Surfaces:** MCP tool `catalog_template_instantiate`; CLI `eidovra catalog template-instantiate`; UI: `ui:panel.scene_asset_catalog` context menu "New from template".

`InstantiateMode::Variant` creates a variant with an empty overlay (the new asset follows the template). `InstantiateMode::Copy` copies the template's stored asset into `document` with fresh authored ids and the id remap of `import-export.md` §3 (`Copy`), so the new asset is independent;
a copy keeps its `CatalogInfo` except `template = false` and `keep = false`. A template used as a base by variants: clearing its `template` flag succeeds and the variants keep following it, their base link is not detached (ADR-1643 item 27). [checks: AC-PER-145.2, AC-PER-145.3, AC-PER-145.4]

## 8. Cross-document references and shared definitions

A reference to a shared definition is always by id, never by value (`references.md`). The kinds a project shares, and the field that holds the reference, are the rows R05, R17 and R18, R21, R22, R29, R31 to R33, R35, R38 to R41 and R42 to R53. Every kind that the `AnyId` registry knows (`target-resolution.md` §1) is a catalog
entity and a dependency node without any change to this file: a kind added by another area (effect presets, procedural graph libraries, animation libraries, character rigs, 3D assets and material maps) is catalogued, searched, tagged, previewed and tracked as soon as it has an `AnyId` kind and an owner document or library field (PER request CR-PER-3).
Shared **character rigs** and **animation libraries** are assets and clips of a document, referenced by `AssetRef` and `Id<Clip>` (R17, R39); no copy exists, so a change to a rig reaches every referencing asset and scene through the same derived invalidation (class L). [checks: PC-C3-45, AC-PER-146.2, AC-PER-146.3, AC-PER-146.4]

## 9. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:catalog.entity_not_found` | The `AnyId` does not resolve to a catalog entity of the project. | `entity` |
| `err:catalog.info_invalid` | A folder path, tag, collection name, count or length violates §2. | `field`, `reason` |
| `err:catalog.query_invalid` | A `CatalogQuery` field is out of range or malformed. | `field` |
| `err:catalog.cycle` | The lineage would return to its start. | `chain` |
| `err:catalog.lineage_too_deep` | The lineage would exceed depth 8. | `depth` |
| `err:catalog.not_a_variant` | The asset has no lineage. | `asset` |
| `err:catalog.not_a_template` | The asset is not marked `template`. | `asset` |

## 10. Requirements

### REQ-PER-140 — Organisation facts beside their entity
- **Statement:** Folders, tags, collections, description, template and keep flags, and the thumbnail view of an entity are stored in the catalog table of its document or, for a library entry, of the project; an entity with default info stores nothing.
- **Priority:** must

#### AC-PER-140.1 — Info validation and default elision
- **Criterion:** `cmd:catalog.info_set` rejects a folder path with 9 segments, a tag `Bad Tag`, a 33rd tag, a 17th collection and a description of 1025 bytes with `err:catalog.info_invalid`; setting the default info removes the table entry; one undo restores it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_asset("fox"), info_with_tags(32), info_with_collections(16)].
do := [info_set_folder_nine_segments(), info_set_tag("Bad Tag"), info_set_33_tags(), info_set_17_collections(), info_set_description_1025(), info_set_default(), undo()].
expect := [error_codes_1_to_5_all("catalog.info_invalid"), table_entry_absent_after(6), table_entry_present_after(7)].
```

#### AC-PER-140.2 — Library-class scope
- **Criterion:** `cmd:catalog.info_set` on a palette from an agent envelope without the project-scope grant returns `err:permission.denied`; from a human envelope it succeeds, records one project-branch revision, and creates one project undo entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_library_palette("pal1"), agent_actor, human_actor].
do := [agent_info_set("pal1"), human_info_set("pal1")].
expect := [error_code(1) == "permission.denied", revisions_added(2) == 1, project_branch_moved(2), project_undo_entries_added(2) == 1].
```

#### AC-PER-140.3 — Unlisted entities read as the default info

- **Criterion:** An entity of a document with no entry in the document catalog table reads as `CatalogInfo::default()`, the root folder with no tags, collections, description or flags. Fails when an unlisted entity reads any field other than the default value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, catalog_case,
        holds(array.all(unlisted_entities(C), E => catalog_info(C, E) == catalog_info.default()))).
evidence := universal.
```

#### AC-PER-140.4 — Library entry info is a project-scope edit

- **Criterion:** `cmd:catalog.info_set` on the library entry `pal1` records one project-branch revision whose edit kind is `ProjectEdit`, and one undo on the project stack restores the previous library catalog info. Fails when the revision is not a `ProjectEdit`, no project-stack entry is created, or the undo leaves the new info in place.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_library_palette("pal1"), palette_catalog_info(folder("brushes"))].
do := [info_set_library("pal1", info_with_tags(["warm"])), project_undo()].
expect := [project_branch_revision_kind(1) == "ProjectEdit", project_stack_entries_after(1) == 1, library_catalog_info_after(2) == catalog_info.default()].
```

#### AC-PER-140.5 — The info set replaces the whole value

- **Criterion:** `cmd:catalog.info_set` with an info that sets only the folder `"hero"` replaces the whole `CatalogInfo` of `fox`, so the tags and collections it had before are gone. Fails when any tag or collection of the earlier info survives the set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_info("fox", folder("animals"), tags(["run", "fast"]), collections(["hero_set"]))].
do := [info_set("fox", info_with_folder("hero"))].
expect := [folder_after(1) == "hero", tags_after(1) == [], collections_after(1) == []].
```

#### AC-PER-140.6 — Invalid path, tag or collection name is refused

- **Criterion:** `cmd:catalog.info_set` refuses with `err:catalog.info_invalid` every info whose folder path, a tag or a collection name fails its grammar in section 2. Fails when an info with a path, tag or collection name outside its grammar is accepted, or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, info_set_case,
        holds(catalog.names_grammar_ok(info(C)) == false)
        => holds(cmd:catalog.info_set(project(C), entity(C), info(C)) == Err("catalog.info_invalid"))).
evidence := universal.
```

#### AC-PER-140.7 — Counts above the limits are refused

- **Criterion:** `cmd:catalog.info_set` refuses with `err:catalog.info_invalid` any info with more than 32 tags or more than 16 collections. Fails when an info with 33 or more tags, or 17 or more collections, is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, info_set_case,
        holds((array.len(tags(info(C))) > 32) or (array.len(collections(info(C))) > 16))
        => holds(cmd:catalog.info_set(project(C), entity(C), info(C)) == Err("catalog.info_invalid"))).
evidence := universal.
```

#### AC-PER-140.8 — Template flag on a non-asset is refused

- **Criterion:** `cmd:catalog.info_set` refuses with `err:catalog.info_invalid` an info with `template` true on an entity that is not an asset. Fails when an entity that is not an asset accepts `template = true`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, info_set_case,
        holds((template(info(C)) == true) and (catalog.kind_of(entity(C)) \== Asset()))
        => holds(cmd:catalog.info_set(project(C), entity(C), info(C)) == Err("catalog.info_invalid"))).
evidence := universal.
```

#### AC-PER-140.9 — Thumbnail binding must exist in the owner document

- **Criterion:** `cmd:catalog.info_set` with a `thumbnail_view` of `Binding` that names a render binding absent from the owner document returns `err:catalog.info_invalid`, and naming a binding the document holds is accepted. Fails when the absent binding is accepted or the present binding is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_render_binding("bind_front"), asset_in_document("fox")].
do := [info_set_thumbnail_binding("fox", "bind_missing"), info_set_thumbnail_binding("fox", "bind_front")].
expect := [error_code(1) == "catalog.info_invalid", accepted(2) == true].
```

#### AC-PER-140.10 — Bulk tagging is one project transaction

- **Criterion:** Tagging a selection of three entities that lie in two documents is one project operation that applies `cmd:catalog.info_set` to each target in one transaction. Fails when the selection is applied as more than one transaction, or when any of the three targets is left untagged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), entities(["fox", "wolf", "bear"])].
do := [project_operation_tag_selection(["fox", "wolf", "bear"], "night")].
expect := [transactions_started(1) == 1, targets_tagged(1) == 3, operation_kind(1) == "project_operation"].
```

### REQ-PER-141 — Exact, deterministic search
- **Statement:** `qry:catalog.search` returns exactly the entities that satisfy every filter, in the stated order, with an exact total, independent of how the implementation indexes; text matching is case-folded substring matching of every token.
- **Priority:** must

#### AC-PER-141.1 — Result equals the reference filter
- **Criterion:** For 5,000 generated catalogs of up to 2,000 entities and generated queries, `qry:catalog.search` pages concatenated equal the reference filter and sort of the whole entity list, `total` equals its length, and paging by cursor repeats and skips no row.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, catalog_query_case, holds(per.search_pages_concatenated(Q) == per.reference_search(Q)) & holds(per.search_total(Q) == per.reference_total(Q))).
evidence := sampled(gen.CatalogQueryCase, 5000).
```

#### AC-PER-141.2 — Case folding and tokens
- **Criterion:** The query `"FOX  run"` matches an entity named `Fox` tagged `run`, matches `"RUN FOX"` identically, and does not match an entity with only one of the tokens; a token matching only the description matches; an empty text matches every entity of the other filters.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(per.text_match("FOX  run", per.entity_fox_tag_run()) == true) & holds(per.text_match("RUN FOX", per.entity_fox_tag_run()) == true) & holds(per.text_match("FOX run", per.entity_fox_only()) == false) & holds(per.text_match("", per.entity_fox_only()) == true).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-PER-141.3 — Scale
- **Criterion:** `qry:catalog.search` over a project of 100,000 entities in 200 documents with a text and a tag filter returns its first page within 150 ms at the 95th percentile of 50 queries on HW-A with documents loaded, and within 1500 ms when 200 documents are read from the store.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-CAT-L".
hardware := "HW-A".
percentile := [95, 95].
threshold := [150, 1500].
runs := 50.
```

#### AC-PER-141.4 — Effect presets and easings are empty before their requests

- **Criterion:** Over a project whose `fx_presets` and `easings` requests are not yet accepted, `qry:catalog.search` with kind `FxPreset` and with kind `Easing` each returns zero rows. Fails when either search returns a row before those requests are accepted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_before_fx_and_easing_requests("p1")].
do := [catalog_search_kind("p1", "FxPreset"), catalog_search_kind("p1", "Easing")].
expect := [row_count(1) == 0, row_count(2) == 0].
```

#### AC-PER-141.5 — Closed documents are searched from their stored objects

- **Criterion:** A `qry:catalog.search` over a project with documents that are not currently open reads each such document catalog table and entity names from its stored `Document` object, and returns its rows. Fails when a row of a closed document is missing from the result, or its rows come from a source other than the stored `Document` object.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_closed_documents(["d1", "d2"]), two_entities_in_each_document()].
do := [catalog_search_all("p1")].
expect := [rows_from_closed_documents(1) == 4, document_object_reads(1) == ["d1", "d2"]].
```

#### AC-PER-141.6 — Unavailable documents contribute no rows

- **Criterion:** A document that cannot be read during `qry:catalog.search` contributes no rows and is listed in `unavailable`. Fails when rows of the unreadable document appear in the result, or `unavailable` does not list it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(["d1", "d2", "d3"]), document_unreadable("d3")].
do := [catalog_search_all("p1")].
expect := [rows_from_d3(1) == 0, unavailable_documents(1) == ["d3"]].
```

#### AC-PER-141.7 — Sort order with Modified descending

- **Criterion:** `qry:catalog.search` orders rows by `(sort key, kind, id)` ascending; when the sort key is `Modified` the order is `Modified` descending (newest first), ties broken by `(kind, id)` ascending (ADR-1643 item 25). Fails when a generated result is not in that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, catalog_query_case,
        holds(catalog.sort_key(Q) \== Modified())
        => holds(catalog.rows_in_order(catalog.search_page(Q), catalog.ascending_key_order(Q))))
    & all(Q, catalog_query_case,
        holds(catalog.sort_key(Q) == Modified())
        => holds(catalog.rows_in_order(catalog.search_page(Q), catalog.modified_newest_first_then_kind_id(Q)))).
evidence := [universal, universal].
```

#### AC-PER-141.8 — The cursor is the last key of the page

- **Criterion:** The `after` cursor of each `qry:catalog.search` page is the `(sort key, kind, id)` of the last row of that page. Fails when a non-empty page yields a cursor that differs from the key of its last row, for any generated query.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, catalog_query_case,
        holds(array.len(catalog.search_page(Q)) > 0)
        => holds(catalog.page_cursor(Q) == catalog.row_key(array.at(catalog.search_page(Q), array.len(catalog.search_page(Q)) - 1)))).
evidence := universal.
```

#### AC-PER-141.9 — Shared rigs and libraries are listed by kind

- **Criterion:** A `qry:catalog.search` by kind `Asset` lists every shared character rig, by kind `Document` lists every shared animation library, and by kind `Clip` lists every clip of a shared animation library; a rig is not listed under `Clip` or `Document`, and a library is not listed under `Asset` (ADR-1643 item 26). Fails when a rig or library is missing from its kind or listed under another.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, catalog_project_case,
        holds(array.all(catalog.shared_rigs(P), R => catalog.listed_by_kind(P, Asset(), R) and (\+ catalog.listed_by_kind(P, Document(), R)) and (\+ catalog.listed_by_kind(P, Clip(), R)))
              and array.all(catalog.shared_libraries(P), L => catalog.listed_by_kind(P, Document(), L) and (\+ catalog.listed_by_kind(P, Asset(), L))
                    and array.all(catalog.library_clips(P, L), C => catalog.listed_by_kind(P, Clip(), C))))).
evidence := universal.
```

#### AC-PER-141.10 — Query text is split and case-folded token by token

- **Criterion:** The `text` of a `CatalogQuery` is split into tokens at Unicode whitespace, and each token is NFC-normalised and Unicode case-folded. Fails when the tokens of a query text differ from the Unicode-whitespace split of that text, each token NFC-normalised and case-folded.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, query_text,
        holds(catalog.tokens(T) == array.map(unicode.split_whitespace(T), Tok => catalog.case_fold(catalog.nfc(Tok))))).
evidence := universal.
```

#### AC-PER-141.11 — A token must occur in one of the entity text fields

- **Criterion:** An entity matches the text of a `CatalogQuery` if and only if every token is a substring of its case-folded name, its case-folded folder path, one of its tags, one of its collection names or its description. Fails when an entity matches with some token in none of those fields, or fails to match when every token is in one of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, text_match_case,
        holds(catalog.text_matches(text(C), entity(C))
              == array.all(catalog.tokens(text(C)), Tok => array.any(catalog.text_fields(entity(C)), F => str.contains(F, Tok))))).
evidence := universal.
```

#### AC-PER-141.12 — No fuzzy matching and no relevance ranking

- **Criterion:** `qry:catalog.search` does no fuzzy matching and no ranking by relevance, so its rows and their order for one query are the same whichever index implementation answers it. Fails when two index implementations return different rows or order for one query, or a returned row is not an exact text match.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, catalog_query_case,
        holds(catalog.search_results(Q, index_a()) == catalog.search_results(Q, index_b())))
    & all(Q, catalog_query_case,
        holds(array.all(catalog.search_results(Q, index_a()), R => catalog.text_matches(text(Q), row_entity(R))))).
evidence := [universal, universal].
```

### REQ-PER-142 — Stale-safe thumbnails
- **Statement:** A thumbnail is a derived artifact keyed by every input of its render; the same inputs give the same bytes; a changed input never shows the old image as current; at most 2 thumbnail jobs run at once.
- **Priority:** must

#### AC-PER-142.1 — Key covers every input
- **Criterion:** For 1,000 generated edits to an asset, its base, an override layer, the art direction and the thumbnail view, the thumbnail key changes in every case where the render bytes change, and equal keys give byte-equal renders.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, thumbnail_edit_case, holds(per.key_changed_if_bytes_changed(E)) & holds(per.equal_keys_equal_bytes(E))).
evidence := sampled(gen.ThumbnailEditCase, 1000).
```

#### AC-PER-142.2 — Job bound
- **Criterion:** With 500 thumbnails requested at once, never more than 2 thumbnail jobs are running, requests are served in request order, and cancelling the panel's requests cancels the queued jobs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_assets(500), empty_cache].
do := [request_500_thumbnails(), sample_running_jobs_every_step(), cancel_requests()].
expect := [max_running_jobs =< 2, completion_order_equals_request_order, queued_jobs_cancelled_after(3)].
```

#### AC-PER-142.3 — Saved documents carry no derived thumbnails or previews

- **Criterion:** Every `Document` value written by a save contains no thumbnail or preview bytes, since thumbnails and previews are derived artifacts. Fails when a saved `Document` value holds an artifact of kind thumbnail or preview.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, saved_document_value,
        holds(array.len(derived_artifacts(D)) == 0)).
evidence := universal.
```

#### AC-PER-142.4 — A missing key enqueues one thumbnail job

- **Criterion:** A `qry:catalog.thumbnail` request for a key with no `Ready` image enqueues exactly one `JobKind::Thumbnail` job. Fails when such a request enqueues zero jobs, more than one job, or a job of another kind.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_asset("fox"), empty_cache].
do := [thumbnail_request("fox", "S128")].
expect := [jobs_enqueued(1) == 1, job_kind(1) == "Thumbnail"].
```

#### AC-PER-142.5 — Two thumbnail jobs at a time, and each job cancelable

- **Criterion:** At most `limit.per_thumbnail_jobs_max` = 2 thumbnail jobs run at once, and a queued or a running thumbnail job can be cancelled. Fails when a third thumbnail job runs alongside two others, or a queued or running job refuses cancellation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_assets(10), empty_cache].
do := [request_10_thumbnails(), sample_running_jobs_every_step(), cancel_running_job(1), cancel_queued_job(1)].
expect := [max_running_jobs =< 2, cancel_running_result(3) == "cancelled", cancel_queued_result(4) == "cancelled"].
```

#### AC-PER-142.6 — Only requested thumbnails are rendered, in request order

- **Criterion:** In a project of 10,000 entities a thumbnail is rendered only when it is requested, in request order, and never all at once. Fails when a thumbnail that was not requested is rendered, or the requested ones render out of request order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_assets(10000), empty_cache].
do := [request_thumbnails(["a7", "a2", "a9"])].
expect := [rendered_entities(1) == ["a7", "a2", "a9"], rendered_count(1) == 3].
```

#### AC-PER-142.7 — The thumbnail key is the hash of its five inputs

- **Criterion:** The thumbnail key of an entity at a size is the hash of its resolved key, its `ThumbnailView`, the art direction hash, the size and the renderer version. Fails when the key of a generated case is not the hash of exactly those five inputs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, thumbnail_key_case,
        holds(catalog.thumbnail_key(C) == hash.of(resolved_key(C), thumbnail_view(C), art_direction_hash(C), thumbnail_size(C), renderer_version(C)))).
evidence := universal.
```

#### AC-PER-142.8 — A changed input changes the thumbnail key

- **Criterion:** A change to an entity, or to anything it resolves through, changes its thumbnail key. Fails when an edit changes the entity or a resolved input and the key is equal before and after the edit.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, thumbnail_edit_case,
        holds(input_changed(E))
        => holds(catalog.thumbnail_key_before(E) \== catalog.thumbnail_key_after(E))).
evidence := universal.
```

#### AC-PER-142.9 — A stale thumbnail is shown while the new one is computed

- **Criterion:** While the thumbnail of a changed entity is being computed, `qry:catalog.thumbnail` returns `Pending` whose stale field holds the hash of the previous image or nothing. Fails when the result is `Ready` with the new key, or `Pending` with a stale hash that is not the previous image hash.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_with_ready_thumbnail("fox", "S128", hash("img1")), edit_pending_job("fox")].
do := [edit_asset("fox"), thumbnail_query("fox", "S128")].
expect := [thumbnail_kind_after(2) == "Pending", (stale_hash_after(2) == "img1") or (stale_hash_after(2) == none())].
```

### REQ-PER-143 — Collections, tags and folders are project-wide labels
- **Statement:** `qry:catalog.tags`, `qry:catalog.folders` and the collection list are exact projections of the stored info over every document of the project, with counts.
- **Priority:** must

#### AC-PER-143.1 — Counts equal the reference
- **Criterion:** For 2,000 generated catalogs, the tag counts, collection counts and folder entity counts equal the reference counts, and the folder tree contains exactly the prefixes of the folders in use.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, catalog_case, holds(per.tag_counts(C) == per.reference_tag_counts(C)) & holds(per.folder_tree(C) == per.reference_folder_tree(C))).
evidence := sampled(gen.CatalogCase, 2000).
```

#### AC-PER-143.2 — Clips and sprites take their owner name as folder prefix

- **Criterion:** A `Clip` or `Sprite` entity whose own `CatalogInfo` has no folder is listed under its owner name as folder prefix. Fails when such an entity is listed under any folder other than its owner name.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, catalog_entity,
        holds(((catalog.kind(E) == Clip()) or (catalog.kind(E) == Sprite())) and (catalog.own_folder(E) == ""))
        => holds(catalog.listed_folder(E) == owner_name(E))).
evidence := universal.
```

### REQ-PER-144 — Asset variants follow their base
- **Statement:** A variant stores a lineage and an overlay; its effective value is the base's with the overlay; base changes propagate; overrides are never dropped by base changes; cycles and depth over 8 are refused.
- **Priority:** must

#### AC-PER-144.1 — Variant follows the base
- **Criterion:** After `cmd:catalog.variant_create` with an override of node A, an edit of node B of the base changes the variant's effective node B and not the override of node A; deleting node A in the base orphans the entry and `undo` of the deletion revives it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("hero"), variant_of("hero", "hero_red", override("node/nod_A/colour"))].
do := [base_node_update("hero", "nod_B", colour_change()), base_node_delete("hero", "nod_A"), undo()].
expect := [variant_node("nod_B") == changed, variant_node("nod_A") == override_value, entry_status_after(2) == "Orphaned", entry_status_after(3) == "Live"].
```

#### AC-PER-144.2 — Cycle, depth and delete
- **Criterion:** Rebasing a base onto its own variant returns `err:catalog.cycle`; a chain of depth 9 returns `err:catalog.lineage_too_deep`; deleting a base with a variant returns `err:asset.in_use` listing the variant, and `cmd:catalog.variant_detach` then allows the deletion without changing a scene that places the variant.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("hero"), variant_of("hero", "v1"), scene_placing("v1")].
do := [variant_rebase("hero", "v1"), build_chain(9), asset_delete("hero"), variant_detach("v1"), asset_delete("hero")].
expect := [error_code(1) == "catalog.cycle", error_code(2) == "catalog.lineage_too_deep", error_code(3) == "asset.in_use", delete_succeeds(5), scene_render_unchanged].
```

#### AC-PER-144.3 — Detach is exact
- **Criterion:** After `cmd:catalog.variant_detach`, the effective tree of the asset equals its effective tree before, node for node and value for value, with fresh ids, and override layers re-anchor with zero lost pixels.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [variant_with_overrides_and_correction_layer, render_before(canonical)].
golden := render_of_variant_before.
tolerance := exact.
do := [variant_detach()].
expect := [render_after_equals_golden, tree_values_equal, correction_pixels_preserved].
```

#### AC-PER-144.4 — A placing scene uses the variant ref with its own overlay on top

- **Criterion:** A scene that places a variant uses the variant `AssetRef`, and the scene own overlay applies on top of the variant effective value. Fails when the placement names another asset, or the scene overlay is applied under the variant overlay.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, scene_variant_case,
        holds(scene.placed_ref(S) == variant_ref(S))
        & holds(scene.effective_value(S) == composition.apply_overlay(scene_overlay(S), variant_effective_value(S)))).
evidence := universal.
```

#### AC-PER-144.5 — Deleting a base is refused and its referrers name the variant

- **Criterion:** Deleting a base asset that a variant names returns `err:asset.in_use`, and the referrers list names that variant. Fails when the deletion succeeds, is refused with another code, or the referrers list omits the variant.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset("hero"), variant_of("hero", "hero_red")].
do := [asset_delete("hero")].
expect := [error_code(1) == "asset.in_use", list_contains(referrers(1), "hero_red")].
```

#### AC-PER-144.6 — Detach keeps the tree values and gives fresh ids

- **Criterion:** After `cmd:catalog.variant_detach` the stored tree of the asset equals its effective tree before the detach in every node value, and every authored id of that tree is fresh, not an id of the base. Fails when a node value differs or a detached node keeps an id of the base.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [variant_with_overrides("hero_red")].
do := [effective_tree_before("hero_red"), variant_detach("hero_red")].
expect := [tree_values_equal_before(2) == true, authored_ids_fresh(2) == true].
```

#### AC-PER-144.7 — Override layers re-anchor to the new ids

- **Criterion:** After `cmd:catalog.variant_detach`, every override layer of the variant is anchored to an id of the new stored tree, and none names an id that the detached tree does not hold. Fails when an override layer still names an id absent from the detached tree.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [variant_with_override_layer_on_node("hero_red", "nod_A")].
do := [variant_detach("hero_red")].
expect := [override_layers_anchored_in_new_tree(1) == true, override_layers_on_absent_ids(1) == 0].
```

#### AC-PER-144.8 — Detach removes the lineage entry

- **Criterion:** After `cmd:catalog.variant_detach`, the lineage entry of the asset is removed. Fails when the asset still has a lineage entry that names a base.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [variant_of("hero", "hero_red")].
do := [variant_detach("hero_red")].
expect := [lineage_entry_after(1) == "absent"].
```

#### AC-PER-144.9 — Scenes that place a detached variant render unchanged

- **Criterion:** After `cmd:catalog.variant_detach` the rendered bytes of every scene that places the variant equal its bytes before the detach. Fails when a scene render changes after the detach.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [variant_of("hero", "hero_red"), scene_placing("hero_red")].
do := [render_scene("s1"), variant_detach("hero_red"), render_scene("s1")].
expect := [render_bytes(3) == render_bytes(1)].
```

### REQ-PER-145 — Templates
- **Statement:** An asset marked as a template can be instantiated as a variant or as an independent copy with fresh ids; a copy is independent of later template changes.
- **Priority:** should

#### AC-PER-145.1 — Copy independence
- **Criterion:** After `cmd:catalog.template_instantiate` with `Copy`, an edit of the template changes none of the copy's nodes, ids differ from the template's, and the copy's `template` and `keep` flags are false; with `Variant`, the same edit changes the variant's effective tree.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [template_asset("tpl"), copy_of("tpl"), variant_of("tpl")].
do := [template_node_update("tpl", "nod_1", colour_change())].
expect := [copy_unchanged, copy_ids_disjoint_from_template, copy_flags_false, variant_effective_node_changed].
```

#### AC-PER-145.2 — Variant instantiation has an empty overlay

- **Criterion:** `cmd:catalog.template_instantiate` with mode `Variant` creates an asset with an empty overlay whose lineage base is the template. Fails when the new asset carries any overlay entry, or its base is not the template.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [template_asset("tpl")].
do := [template_instantiate("tpl", "Variant", "fox_v")].
expect := [overlay_entries(1) == 0, lineage_base(1) == "tpl"].
```

#### AC-PER-145.3 — Copy keeps the info except template and keep

- **Criterion:** After `cmd:catalog.template_instantiate` with mode `Copy`, the copy `CatalogInfo` equals the template info except that `template` and `keep` are false. Fails when any other field of the copy info differs from the template, or the copy has `template` or `keep` true.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [template_asset("tpl", info(folder("heroes"), tags(["hero"]), template(true), keep(true)))].
do := [template_instantiate("tpl", "Copy", "fox_copy")].
expect := [copy_info_except_template_keep(1) == template_info_except_template_keep("tpl"), copy_template(1) == false, copy_keep(1) == false].
```

#### AC-PER-145.4 — Clearing the template flag of a base template

- **Criterion:** `cmd:catalog.info_set` with `template` false on a template that two variants name as their base succeeds, and afterwards both variants still name that asset as their base and still resolve the asset's values (ADR-1643 item 27). Fails when the clear is refused, or a variant's base or resolved values change.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [template_asset("tpl", info(template(true))), variant("v1", base("tpl")), variant("v2", base("tpl"))].
do := [cmd:catalog.info_set(entity("tpl"), info(template(false)))].
expect := [result(1) == Ok(), base_of("v1") == "tpl", base_of("v2") == "tpl", resolved_values("v1") == resolved_values_before("v1"), resolved_values("v2") == resolved_values_before("v2")].
```

### REQ-PER-146 — Shared definitions across documents
- **Statement:** Assets, clips, tile kits, scenes and library entries are referenced across documents by id; a change to a shared definition propagates to every referencing document and scene; the reference rows name every cross-document kind.
- **Priority:** must

#### AC-PER-146.1 — Propagation across documents
- **Criterion:** In a project of 3 documents where documents 2 and 3 place an asset of document 1 and reference a clip and a tile kit of document 1, a change to each of the three in document 1 changes the resolved values in documents 2 and 3 in the same evaluation epoch, and the stored bytes of documents 2 and 3 are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), shared_asset_clip_kit_in_document(1), referencing_scenes_in_documents([2, 3])].
do := [asset_edit(1), clip_edit(1), kit_edit(1), resolve_all_in_documents([2, 3])].
expect := [resolved_values_changed_for_each_edit, document_bytes_unchanged([2, 3])].
```

#### AC-PER-146.2 — Shared references are typed as ids

- **Criterion:** Every field that refers to a shared definition in the reference rows R05, R17, R18, R21, R22, R29, R31 to R33, R35, R38 to R41 and R42 to R53 is typed as an id, never as a copy of the definition value. Fails when one of those fields is typed as a struct, array or other value that carries the definition contents.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, shared_reference_field,
        holds(ref.is_id_type(field_type(F)))).
evidence := static("reference rows R05, R17, R18, R21, R22, R29, R31 to R33, R35, R38 to R41 and R42 to R53 of section 8 of this file, checked against references.md").
```

#### AC-PER-146.3 — A new AnyId kind is catalogued without changing this file

- **Criterion:** Every kind that has an `AnyId` kind and an owner document or library field is catalogued, searched, tagged, previewed and tracked as a dependency node. Fails when such a kind is missing from the catalog, the search, the tags, the previews or dependency tracking.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, any_id_kind,
        holds(has_owner_field(K))
        => holds(catalogued(K) and searchable(K) and taggable(K) and previewable(K) and tracked(K))).
evidence := universal.
```

#### AC-PER-146.4 — A rig or library edit reaches every referencing asset and scene

- **Criterion:** An edit to a shared character rig or animation library changes the resolved value of every asset and scene that references it, in every referencing document, through the derived invalidation of class L. Fails when a referencing asset or scene keeps its previous resolved value after the edit, or the invalidation is not class L.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), character_rig_in_document(1), referencing_assets_and_scenes_in_documents([2, 3])].
do := [rig_edit(1), resolve_all_in_documents([2, 3])].
expect := [resolved_values_changed_for_each_reference(2) == true, invalidation_class(1) == "L"].
```

### REQ-PER-147 — Catalog size and bounds
- **Statement:** The catalog supports 100,000 entities in 1,024 documents with bounded memory: the catalog tables are read per document, never all resident.
- **Priority:** should

#### AC-PER-147.1 — Memory bound
- **Criterion:** Browsing the first 512 rows of a 100,000-entity project keeps the resident catalog structures at or below 64 MiB and loads at most the documents whose rows are displayed plus the one being filtered, measured on WL-CAT-L.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-CAT-L".
hardware := "HW-A".
percentile := 95.
threshold := 64.
runs := 10.
```

## 11. Invariants

### INV-PER-020 — Catalog tables hold no default entries
- **Statement:** No catalog table stores an entry equal to `CatalogInfo::default()`, and every key of a document's catalog table names an entity of that document.
- **Verification:** property

```formal
statement := all(D, document_case, holds(per.no_default_catalog_entries(D)) & holds(per.catalog_keys_resolve(D))).
evidence := universal.
```

## 12. Tests

### TEST-PER-140 — Catalog facts suite
- **Verifies:** AC-PER-140.1, AC-PER-140.2, AC-PER-143.1, INV-PER-020
- **Method:** integration tests of `catalog.info_set` and its scopes; property tests of the projections and of table hygiene.

### TEST-PER-141 — Search suite
- **Verifies:** AC-PER-141.1, AC-PER-141.2, AC-PER-141.3, AC-PER-147.1
- **Method:** property test against a reference filter; unit test of text matching; performance regressions on the stated workload.

### TEST-PER-142 — Thumbnail suite
- **Verifies:** AC-PER-142.1, AC-PER-142.2
- **Method:** property test of keys over generated edits; integration test of the job bound.

### TEST-PER-144 — Variant and template suite
- **Verifies:** AC-PER-144.1, AC-PER-144.2, AC-PER-144.3, AC-PER-145.1
- **Method:** integration tests over a fixture project with a base, variants and a scene; a golden render for detach.

### TEST-PER-146 — Shared definition suite
- **Verifies:** AC-PER-146.1
- **Method:** integration test over a three-document fixture project.

### TEST-PER-540 — Organisation facts (new checks)
- **Verifies:** AC-PER-140.3, AC-PER-140.4, AC-PER-140.5, AC-PER-140.6, AC-PER-140.7, AC-PER-140.8, AC-PER-140.9, AC-PER-140.10
- **Method:** property, integration

### TEST-PER-541 — Search (new checks)
- **Verifies:** AC-PER-141.4, AC-PER-141.5, AC-PER-141.6, AC-PER-141.7, AC-PER-141.8, AC-PER-141.9, AC-PER-141.10, AC-PER-141.11, AC-PER-141.12
- **Method:** property, integration

### TEST-PER-542 — Thumbnails (new checks)
- **Verifies:** AC-PER-142.3, AC-PER-142.4, AC-PER-142.5, AC-PER-142.6, AC-PER-142.7, AC-PER-142.8, AC-PER-142.9
- **Method:** property, integration

### TEST-PER-543 — Folder prefixes of clips and sprites
- **Verifies:** AC-PER-143.2
- **Method:** property

### TEST-PER-544 — Variant follow, detach and delete (new checks)
- **Verifies:** AC-PER-144.4, AC-PER-144.5, AC-PER-144.6, AC-PER-144.7, AC-PER-144.8, AC-PER-144.9
- **Method:** property, integration

### TEST-PER-545 — Template instantiation (new checks)
- **Verifies:** AC-PER-145.2, AC-PER-145.3, AC-PER-145.4
- **Method:** integration

### TEST-PER-546 — Shared definitions (new checks)
- **Verifies:** AC-PER-146.2, AC-PER-146.3, AC-PER-146.4
- **Method:** static-analysis, property, integration

