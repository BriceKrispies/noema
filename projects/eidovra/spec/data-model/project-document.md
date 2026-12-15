# Project state, projects, documents, render bindings and names

Owner: DATA. Contract basis: `architecture/contracts.md` §3 (state layers), §3.1 (document
composition), §6.2 (id counters), §9.2 (type ownership). Decisions: ADR-0151 (one document type for
every kind of content), ADR-0152 (ProjectState owns counters; undo never lowers counters), ADR-0210 (the open
set moves to the session layer and the asset index becomes the derived `AssetLocator`; supersedes the open-set
and index parts of ADR-0152), ADR-0216 (stored forms of `Project` and `Document`), ADR-0217 (render bindings reference
only what REN declares). Crate: `eidovra-data`. Under ADR-0015 these types are Noema definitions emitted as Rust; the
Rust blocks below are the shape of the emitted code.

## 1. ProjectState

### type:ProjectState — The `project` layer of AppState

- **Owner:** DATA

```rust
/// The `project` layer of `AppState` (contracts §3). Plain serializable data. Persisted by PER
/// through the object store (serialization.md §4.1); every field is encoded.
pub struct ProjectState {
    /// All projects of this state, keyed by id.
    pub projects: OrdMap<Id<Project>, Project>,
    /// Next unused authored counter per replica. Global to the state. Never decreases (REQ-DATA-028).
    pub id_counters: OrdMap<ReplicaId, u64>,
    /// Branch definitions, owned by PER (`persistence/revisions-branches.md` §4; rulings-r1 R4.1, CI-PER-01).
    /// Heads are not here; `head_of` reads the persistence session.
    pub branches: BranchTable,
    /// Pinned derived objects per project, the registry data of `ProjectRoot::pins` (ADR-0875; owner decision of
    /// 2026-12-12, ADR-1174). Ordered by hash; at most `MAX_PINS_PER_PROJECT` per project.
    pub pins: OrdMap<Id<Project>, OrdSet<ObjectRef<BakedChannels>>>,
}
```

### 1.1 Field rules

| Field | Encoded | Restored by undo | Source of truth |
|---|---|---|---|
| `projects` | yes (one object per project, `ObjectKind::Project`, and its documents as `ObjectKind::Document`; serialization.md §4.1) | yes, through the document revision | authored data |
| `id_counters` | yes, as field `ProjectRoot::id_counters` (`ObjectKind::ProjectRoot`, ADR-0866) | no (monotonic, REQ-DATA-028) | authored data |
| `branches` | yes, as field `ProjectRoot::branches` (ADR-0866) | yes, as the root of the revision restores it | authored data (PER) |
| `pins` | yes, as field `ProjectRoot::pins` of each project (ADR-0875, ADR-1174) | yes, as the root of the revision restores it | registry data (PER) |

The `project` layer of a freshly started process (`architecture/state-model.md` section 7, "all collections empty") holds no project, no id counter, no branch definition and no pin.

```noema project_state.empty
def project_state.empty :: project_state.
project_state.empty := ProjectState(map.empty(), map.empty(), BranchTable(map.empty()), map.empty()).

def project_state.with_projects :: project_state -> map(id(project), project) -> project_state.
project_state.with_projects(P, Value) := ProjectState(Value, id_counters(P), branches(P), pins(P)).

def project_state.with_id_counters :: project_state -> map(replica_id, u64) -> project_state.
project_state.with_id_counters(P, Value) := ProjectState(projects(P), Value, branches(P), pins(P)).

def project_state.with_branches :: project_state -> branch_table -> project_state.
project_state.with_branches(P, Value) := ProjectState(projects(P), id_counters(P), Value, pins(P)).

def project_state.with_pins :: project_state -> map(id(project), set(object_ref(baked_channels))) -> project_state.
project_state.with_pins(P, Value) := ProjectState(projects(P), id_counters(P), branches(P), Value).
```

**Stored form of the registry.** The project root object (`ObjectKind::ProjectRoot`, kind 1) has the fields of PER's `ProjectRoot`
(`persistence/object-model.md` §3, ADR-0866), which are the complete list: `id`, `scope`, `documents`, `branches`,
`id_counters` and `pins` (`pins` is PER's, the pinned `BakedChannels` objects, and no DATA value holds it; DEF-DATA-R7-131). `branches` is a
field of the root and holds the branch definitions of `ProjectState::branches`; heads are not in it (PER). `id_counters`
holds the counter table of `ProjectState::id_counters` as the revision saw it (ADR-0862, ADR-0866). `documents` lists the
`Document` objects of the project by hash (serialization.md §4.1).

The open project set and the asset lookup are not fields of `ProjectState` (ADR-0210). Both are described below.

### 1.2 Open project set (session)

The set of projects open in this application instance is `SessionState::open_projects: OrdSet<Id<Project>>`,
owned by ARCH (contracts §3, layer `session`). DATA supplies the type alias `OpenProjects = OrdSet<Id<Project>>`
only. The ARCH transition checks membership before it dispatches any DATA command and returns
`err:validate.project_not_open` when the project is absent (errors.md §2). The set is not part of any revision
and not part of the project object store; PER stores it as a session preference. Closing a project removes it
from the set and changes nothing else; the project stays in `projects`.

**Entity declaration.** Where a project lives is stated once, as data, and the lookups of every table and criterion are
derived from it (Noema `entity` clause; `project.exists(S, P)`, `project.get`, `project.check`, `project.ids`, `project.count`).
The `open` home is the open set above: `project.open.exists(S, P)` holds when `P` is in `SessionState::open_projects`,
and `project.open.check(S, P)` is `Some("validate.project_not_open")` when it is not.

```noema data.project_entities
entity project :: [of(project), in(app_state, [project, projects]), code("project.not_found"),
                   home(open, in(app_state, [session, open_projects]), code("validate.project_not_open"))].
```

### 1.3 Asset locator (derived)

Resolving `(project, asset)` to the document that holds the asset is a derived value, not state:

```rust
/// Derived (contracts §3, layer `derived`): every asset and every scene of every document of one project.
/// Each list is sorted by key; keys are unique because asset and scene ids are unique within a project (INV-DATA-024).
pub struct AssetLocator {
    pub project: Id<Project>,
    /// Every asset of the project with the document that holds it.
    pub assets: Vec<((Id<Project>, Id<Asset>), Id<Document>)>,
    /// Every scene of the project with the document that holds it (DEF-DATA-R7-120: outgoing sets name scenes too).
    pub scenes: Vec<((Id<Project>, Id<Scene>), Id<Document>)>,
}

/// Pure. Walks the documents of `project` in ascending id order, collects every asset and scene, sorts each list by key.
/// Errors: `ModelError::ProjectNotFound` when `project` is not a key of `state.projects` (`err:project.not_found`);
/// `ModelError::DuplicateId` when one asset or scene id is held by two documents (`err:validate.duplicate_id`, INV-DATA-024).
/// Complexity: O(A log A), A = assets of the project (at most MAX_DOCUMENTS_PER_PROJECT * MAX_ASSETS_PER_DOCUMENT).
pub fn build_asset_locator(state: &ProjectState, project: Id<Project>) -> Result<AssetLocator, ModelError>;

/// Binary search over `assets`. Performs at most floor(log2 n) + 1 key comparisons.
pub fn locate(locator: &AssetLocator, asset: Id<Asset>) -> Option<Id<Document>>;
/// Binary search over `scenes`, same bound.
pub fn locate_scene(locator: &AssetLocator, scene: Id<Scene>) -> Option<Id<Document>>;
```

The locator is cached in `DerivedStore` (ARCH) under the `ContentHash` of the canonical encoding of the
project it indexes. A lookup whose cached hash differs from the current project hash rebuilds the locator
first. No command updates it incrementally, so undo, redo, load and branch switch need no repair
(ADR-0210). Commands never read the locator; the reference validator of INV-DATA-015 reads it only through
`locate`.

## 2. Project and document

### type:Project — One project

- **Owner:** DATA

```rust
pub struct Project {
    pub id: Id<Project>,
    pub name: ProjectName,                                         // §4
    /// At most MAX_DOCUMENTS_PER_PROJECT (limits.md). The stored form of `Project` omits this field; each
    /// document is its own object (serialization.md §4.1, ADR-0216).
    pub documents: OrdMap<Id<Document>, Document>,
    pub libraries: Libraries,
    /// Project-level art direction. Required. Document-level overrides are optional (§2.3).
    pub art_direction: ArtDirection,                               // ART
    /// Project-wide export profiles. Disjoint by id from every document's `export_profiles` (INV-DATA-013).
    pub export_profiles: OrdMap<Id<ExportProfile>, ExportProfile>, // EXP
    pub created_at: Timestamp,
    // WG-6849 additions (ADR-1507). Every field below is a tagged field of the stored record, written only when present (`serialization.md` §4.3, ADR-1562; tags are in the registry there).
    pub fx_presets: OrdMap<FxPresetId, FxPreset>,                  // EDIT: fx-model.md §6
    pub bitmap_fonts: OrdMap<BitmapFontId, BitmapFont>,            // EDIT: pt-fonts.md
    pub reference_boards: OrdMap<RefBoardId, RefBoard>,            // EDIT: pt-refboard.md
    pub dither_tiles: OrdMap<DitherTileId, DitherTile>,            // RAS: raster/dither-brush.md
    pub hw_profiles: OrdMap<HwProfileId, HardwareProfile>,         // RAS: raster/hardware-profiles.md
    pub library_catalog: OrdMap<LibraryRef, CatalogInfo>,          // PER: persistence/asset-catalog.md §3
    pub export_pipelines: OrdMap<Id<ExportPipeline>, ExportPipeline>, // EXP: export/pipelines.md
    pub export_naming: NamingConvention,                           // PER: persistence/project-operations.md §2; the project default of every pipeline `naming`; the default value is the identity convention (`case = Preserve`, empty maps, `max_len = 128`, `allowed = Unicode`, `collision = Error`) (review WG-6849: was the undefined type `ExportNaming`)
    pub atlas_sets: OrdMap<Id<AtlasSet>, AtlasSet>,                // EXP: export/multi-atlas.md (Project, not Document: one definition)
    pub engine_sync_targets: OrdMap<Id<SyncTarget>, SyncTarget>, // EXP: export/engine-sync.md
}
```

### type:Libraries — Shared libraries of one project

- **Owner:** DATA

```rust
pub struct Libraries {
    pub palettes: OrdMap<Id<LibraryPalette>, LibraryPalette>, // RAS: the library palette carries the id (`pal`)
    pub materials: OrdMap<Id<Material>, Material>,     // ART
    pub brushes: OrdMap<Id<Brush>, Brush>,             // ASE
    pub generators: OrdMap<Id<Generator>, Generator>,  // SYN: generator definitions
    pub colour_ramps: OrdMap<Id<ColorRamp>, ColorRamp>,// ART
    pub patterns: OrdMap<Id<Pattern>, Pattern>,        // ART
    pub audio: OrdMap<Id<AudioAsset>, AudioAsset>,     // ANI: content-addressed audio assets (animation/markers-audio.md; WG-6849-anim-4)
    pub easings: OrdMap<EasingName, CubicEasing>,      // ANI: named custom easings, at most MAX_EASING_PRESETS (WG-6849-anim-2)
    pub camera_presets: OrdMap<Id<CameraPreset>, CameraPreset>,     // REN: rendering/pixel-3d.md (WG-6849-gen-6)
    pub lighting_presets: OrdMap<Id<LightingPreset>, LightingPreset>, // REN: rendering/material-lighting.md (WG-6849-gen-6)
    pub fonts: OrdMap<ContentHash, EmbeddedFont>,      // ASE: fonts embedded by explicit import, keyed by the BLAKE3-256 of the file (`editor/pixel-editor/tools/text-tool.md` section 7)
}
```

Libraries are referenced by id from documents and assets (`references.md`, rows R05, R18, R22).

- **Scope.** Every field of `Libraries` is project scope, never per branch (ADR-1560; `persistence/library-scope.md` §1 rule 1):
  every document and every branch reads the same entries, a branch holds no copy, and checkout never moves a library entry.
  A command whose target is a field of `Libraries` is a `ProjectEdit`: any actor holding its grant at project scope may issue it, agents
  included, and it is one undo step on the project stack (`persistence/history-undo.md` §2.1, `persistence/library-scope.md` §1 rules 2 and 3). A document-specific variant of an entry is carried by a document-scoped value,
  not by a branch copy (`persistence/library-scope.md` §1 rule 4).

### type:Document — The unit of tabs, branches and saves

- **Owner:** DATA

```rust
/// One document type for every kind of content (ADR-0151). The field set is identical for every
/// `DocumentKind`. Ordered maps only (ADR-0009).
pub struct Document {
    pub id: Id<Document>,
    pub kind: DocumentKind,                                   // hint only; §2.2
    pub assets: OrdMap<Id<Asset>, Asset>,                     // asset-node.md §2
    pub sprites: OrdMap<Id<Sprite>, Sprite>,                  // ASE: frame/layer/cel stacks
    pub generators: OrdMap<Id<GeneratorInstance>, GeneratorInstance>, // SYN: authored instances
    pub scenes: OrdMap<Id<Scene>, Scene>,                     // ENV
    pub clips: OrdMap<Id<Clip>, Clip>,                        // ANI
    pub render_bindings: OrdMap<Id<RenderBinding>, RenderBinding>, // REN, §3 (rulings-r1 R4.5)
    pub overrides: OrdMap<Id<OverrideLayer>, OverrideLayer>,  // EDIT
    pub conflicts: OrdMap<Id<Conflict>, Conflict>,            // EDIT
    /// Document-level override of the project's art direction; `None` = project value in force.
    pub art_direction: Option<ArtDirection>,                  // ART
    /// Document-level export profiles. Disjoint by id from `Project::export_profiles` (INV-DATA-013).
    pub export_profiles: OrdMap<Id<ExportProfile>, ExportProfile>,
    pub metadata: DocumentMetadata,
    // WG-6849 additions (ADR-1507). Every field below is a tagged field of the stored record, written only when present (`serialization.md` §4.3, ADR-1562; tags are in the registry there).
    pub timelapses: OrdMap<Id<Timelapse>, Timelapse>,         // ANI: ids and pinned revisions, no pixels
    pub catalog: OrdMap<AnyId, CatalogInfo>,                  // PER: persistence/asset-catalog.md §3
    pub asset_lineages: OrdMap<Id<Asset>, Lineage>,           // ENV type `Lineage` (environments/composition.md §2)
    pub external_links: OrdMap<Id<ExternalLink>, ExternalLink>, // PER: persistence/external-changes.md
    pub tile_kits: OrdMap<Id<TileKit>, TileKit>,              // ENV: environments/tile-rules.md
}
```

Fields added by WG-6849 (ADR-1507) are listed with their owner files in the struct comments. Sprite-level additions (`Sprite.fx`, `cycles`, `palette_policy`, `hardware`, the `BakeLink`, `MaterialGroup`, `DirectionalSet` and `RenderReference` records) are owned by ASE and REN and stay inside `Sprite`; their saved form is pending OQ-int-A3. `NodeDef` records live in the generator document of `synthesis/procedural/custom-nodes.md`.

Field added beyond contracts §3.1: `render_bindings` (rulings-r1 R4.5). A binding's camera is a value stored inside it
(`rendering/camera.md` §1), and the key light is the `LightConvention` of `ArtDirection.light` (ART); neither is a document table
(ADR-0217, which withdraws the `cameras` and `lights` tables of round 1).

### 2.1 Field notes

- `Document` contains no `Node`, `Component` or `Provenance` directly; those are inside `Asset`.
- A document's content may reference libraries and ids of other documents only through the reference
  rules of `references.md`. Same-document scope is the default.
- Asset and sprite maps are the only containers of content that other areas traverse by id.

**Entity declarations.** The containers of `Project` and `Document` are stated once, as data (Noema `entity` clauses, section
`architecture/state-model.md` 11 lists every block); the members `w.exists`, `w.get`, `w.check`, `w.lookup`, `w.ids`, `w.all`
and `w.count` are derived from them, and `w.find`, `w.known`, `w.owner`, `w.path` where the own key is unique under an
ancestor. A command addresses a document by its id alone, so the primary home of `document` is the resolver `document.view`:
the document value of an open document, which is the value the `OpenDocument`'s branch names in its project
(`view.branch_document`, `frontend/application-shell/view-models.md` section 1), and `None()` when the document is not open.
`document.view` is total: it never fails. The `stored` home reads `projects[P].documents[D]` (it is also what the
unique-key search of `sprite.find` enumerates, `editor/pixel-editor/structure/sprite.md`), and the `head` home is the head of the
checked-out branch (`active.head_of_entry`, `architecture/state-model.md` section 2.3). The two resolvers return Noema's
`option`, not the specification's `Option`, which is the type of a resolver.

```noema data.document_entities
def document.view :: app_state -> id(document) -> std.option(document).
document.view(State, D) :=
    case(open_document.lookup(State, D), [
        None() => None(),
        Some(Od) => case(view.branch_document(State, D, branch(Od)), [ None() => None(), Some(X) => Some(X) ]) ]).

def document.head_view :: app_state -> id(document) -> std.option(document).
document.head_view(State, D) :=
    ( map.has(documents(session(State)), D)
      -> case(active.head_of_entry(State, D), [ None() => None(), Some(X) => Some(X) ])
      ; None() ).

entity document :: [of(document), via(document.view, key(id(document))), code("document.not_found"),
                    home(stored, in(project, [documents]), code("document.not_found")),
                    home(head, via(document.head_view, key(id(document))), code("document.not_found"))].
entity palette :: [of(library_palette), in(project, [libraries, palettes]), code("palette.library_not_found")].
entity material :: [of(material), in(project, [libraries, materials]), code("material.not_found")].
entity brush :: [of(brush), in(project, [libraries, brushes]), code("brush.not_found")].
entity generator :: [of(generator), in(project, [libraries, generators]), code("generator.not_found")].
entity colour_ramp :: [of(color_ramp), in(project, [libraries, colour_ramps]), code("artdir.ramp_not_found")].
entity pattern :: [of(pattern), in(project, [libraries, patterns]), code("material.pattern_not_found")].
entity export_profile :: [of(export_profile), in(project, [export_profiles]), code("export.profile_not_found"),
                          home(doc, in(document, [export_profiles]), code("export.profile_not_found"))].
entity asset :: [of(asset), in(document, [assets]), code("asset.not_found")].
entity sprite :: [of(sprite), in(document, [sprites]), code("sprite.not_found"), unique(root)].
entity generator_instance :: [of(generator_instance), in(document, [generators]), code("generator.instance_not_found")].
entity scene :: [of(scene), in(document, [scenes]), code("scene.not_found")].
entity clip :: [of(clip), in(document, [clips]), code("clip.not_found")].
entity render_binding :: [of(render_binding), in(document, [render_bindings]), code("render.not_found")].
entity override_layer :: [of(override_layer), in(document, [overrides]), code("override.layer_not_found")].
entity conflict :: [of(conflict), in(document, [conflicts]), code("conflict.not_found")].

note unique(sprite) :: satisfies(["INV-DATA-029"]).
note unique(sprite) :: doc("Sprite ids are unique in a state (`editor/pixel-editor/structure/sprite.md`, the lookup of a sprite by its id alone). INV-DATA-029 states this within one project only; uniqueness across projects is the assumption of that lookup, and ADR-0152 tolerates ids that coincide across projects, so no invariant yet covers the cross-project part (open).").
```

Asset and scene ids are unique within a project (INV-DATA-024). The clauses for `asset` and `scene` do not state `unique(project)` yet:
the entity generator takes an ancestor of the primary chain, and the primary home of `document` is the resolver, so `project` is not
on the chain of an asset. When the generator enumerates an ancestor through the named `stored` home, the two clauses gain
`unique(project)` and a `note unique(asset) :: satisfies(["INV-DATA-024"])`. `sprite.known(S, Sp)` holds when the sprite id `Sp` is held by a document of any project, and
`sprite.find(S, Sp)` is the first holder in key order of projects, then of documents (the search of
`editor/pixel-editor/structure/sprite.md`, the lookup of a sprite by its id alone); the uniqueness of sprite ids is INV-DATA-029. The hand-written
`sprite.exists(S, Sp)` of that file, which took the sprite alone, is `sprite.known`; `sprite.exists(S, D, Sp)` is the derived
member that takes the document too.

### 2.2 DocumentKind

### type:DocumentKind — Content hint of a document

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum DocumentKind {
    Sprite, Creature, Character, Vegetation, Terrain, Structure, Object, Effect, Environment, Mixed,
}
```

- `DocumentKind` is a hint: the default workspace and the new-document dialog read it.
- No validation rule, invariant, encoding rule or command behaviour depends on it. Changing it is a
  metadata change made by PER's document commands and never changes content.
- Its variant order is part of the encoding (serialization.md §3).

### 2.3 DocumentMetadata

### type:DocumentMetadata — Descriptive metadata of a document

- **Owner:** DATA

```rust
pub struct DocumentMetadata {
    pub name: DocumentName,          // §4
    /// NFC text, 0..=MAX_DOC_DESCRIPTION_BYTES bytes, no control characters except U+000A.
    #[user_authored]
    pub description: String,
    pub created_at: Timestamp,
    /// Set from `CommandEnvelope::issued_at` by every command that changes the document. Metadata only.
    pub modified_at: Timestamp,
    pub created_by: ActorId,         // ARCH type
}
```

- `created_at <= modified_at` (INV-DATA-022).

### REQ-DATA-007 — ProjectState composes projects, counters and branches; the open set and the asset locator are outside it

- **Statement:** `ProjectState` holds all projects, the per-replica counters and the branch table exactly as §1 states. The open project set is session state (§1.2) and the asset locator is derived (§1.3). A project holds its documents, its project-level art direction, its shared libraries and its project-level export profiles. A document holds the fields of §2.
- **Priority:** must

#### AC-DATA-007.1 — Composition

- **Criterion:** For 10,000 randomly generated states produced by the test generator, every document, asset, library entry and export profile is reachable from `ProjectState::projects` and from no other container, and `build_asset_locator` returns exactly the `(project, asset)` pairs of all documents of each project, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, project_state, all(E, owned_entity,
        holds(array.any(data.owned_entities(S), Same(E)))
        => holds(array.len(data.holding_containers(S, E)) == 1
                 and array.get(data.holding_containers(S, E), 0) == data.path_from_projects(S, E))))
    & all(S, project_state, all(P, project,
        holds(array.any(map.values(projects(S)), Same(P)))
        => holds(array.as_set(build_asset_locator(S, P)) == array.as_set(data.project_asset_pairs(S, P))))).
evidence := [sampled(gen.ProjectState, 10000), sampled(gen.ProjectState, 10000)].
```

#### AC-DATA-007.2 — Encoding inventory

- **Criterion:** Encoding a state and decoding it gives a `ProjectState` whose encoded objects have exactly the encoded fields listed in §1.1, checked for 1,000 generated states by comparing field inventories: 100% match.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_project_states(1000)].
forward := [canon.encode_project_state].
backward := [canon.decode_project_state].
expect := [encoded_field_inventory(canon.encode_project_state(given)) == section_1_1_field_list].
```

### REQ-DATA-008 — One document type for every kind of content

- **Statement:** Creatures, characters, vegetation, terrain, structures, objects, effects, environments and pixel sprites are all represented by the same `Document` type with the same field set. No content kind has its own container type, and `DocumentKind` affects no validation or serialization.
- **Priority:** must

#### AC-DATA-008.1 — Kind independence

- **Criterion:** For each of the 10 `DocumentKind` variants, a document with identical contents except `kind` has a canonical encoding that differs only in the kind field, and passes the same validation with the same issue list: 100% of 10 variants x 1,000 generated documents.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, document_kind, all(D, generated_document,
        holds(canon.encoding_differs_only_at_kind(D, document.with_kind(D, K)) and validation.issue_list(document.with_kind(D, K)) == validation.issue_list(D)))).
evidence := sampled_each(gen.DocumentOfKind, 1000).
```

#### AC-DATA-008.2 — Mixed content

- **Criterion:** A document containing one sprite, one asset with a Skeleton component, one generator instance, one scene and one render binding encodes, decodes and validates with zero issues in 100% of 1,000 generated mixed documents.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [mixed_documents(1000), with(sprite(1)), with(asset_with_skeleton(1)), with(generator_instance(1)), with(scene(1)), with(render_binding(1))].
forward := [canon.encode].
backward := [canon.decode].
expect := [canon.decode(canon.encode(given)) == given, validation.issue_count(validation.document_report(canon.decode(canon.encode(given)))) == 0].
```

## 3. Render binding

`RenderBinding`, `RenderSource` and `FrameRange` are defined by REN (`rendering/camera.md` §5 and §1,
`rendering/pipeline.md` §2). `Document::render_bindings` stores bindings by their `rbd_` ids. DATA defines no frame
range type. REN's `FrameRange { first, last }` is **inclusive** and at most `MAX_FRAMES_PER_BINDING` frames long
(rulings-r1 R4.5). Editor payloads that name a run of sprite frames by index (ASE frame, tag and cel commands) use
REN's type or an ASE-owned type with a stated bound; DATA does not supply a half-open alternative (DEF-DATA-R1-400).
DATA fixes the rules that apply to every reference inside a binding:

- Every reference inside a render binding lies in the same document (INV-DATA-023): its sprite (`RenderBinding::sprite`),
  the asset named by its source (`RenderSource::Asset::asset`), the clip of an asset source when it is set
  (`RenderSource::Asset::clip`) and the scene of a scene source (`RenderSource::Scene::scene`). A binding never crosses
  documents; a placement of an asset in another document is a scene placement (ENV). The binding's camera is a value
  inside the binding and has no reference.
- A binding's frame range lies inside the frame count of its sprite (frame indices are 0-based, so `last < frame_count`; ADR-1177), and inside `MAX_FRAMES_PER_BINDING` (INV-DATA-023).
- Undo and redo restore bindings with their document; binding commands belong to REN.

The field-level declaration of each reference is in `references.md` (rows R13, R14, R16 and R37; R15 and R24 are
withdrawn by ADR-0217). The type definitions and ownership are in `_interfaces.md` (Consumes, REN).

### REQ-DATA-009 — Render bindings connect an asset view to a sprite within one document

- **Statement:** A render binding references only entities of its own document (its sprite, the asset or scene named by its source, and the clip of an asset source), and its frame range lies inside the sprite. Bindings are the only path by which an asset view is rendered into a sprite.
- **Priority:** must

#### AC-DATA-009.1 — Same-document references

- **Criterion:** For 10,000 generated documents, a binding whose source asset, source scene, sprite or clip lies in another document, or whose frame range exceeds the sprite's frame count, is reported by `validate.document` with rule INV-DATA-023: 100% detection, and zero false positives on valid bindings.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, generated_document, all(B, render_binding,
        holds(array.any(render_bindings(D), Same(B)))
        => holds(array.any(validation.reported_ids(validation.document_report(D), "INV-DATA-023"), Same(id(B)))
                 == (binding.source_outside_document(D, B) or binding.frame_range_exceeds_sprite(D, B))))).
evidence := sampled(gen.GeneratedDocument, 10000).
```

## 4. Names

### type:NameError — Name validation failure

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NameError { Empty, TooLong, NotNfc, ControlCharacter, EdgeWhitespace }
```

### Name grammar

Shared by `ProjectName`, `DocumentName`, `AssetName` and `NodeName`:

1. UTF-8, Unicode NFC (UAX #15), 1..=`MAX_NAME_BYTES` (128) bytes.
2. No character of Unicode general category `Cc` (U+0000..U+001F, U+007F..U+009F).
3. No leading or trailing character with the Unicode `White_Space` property.

Check order (first failing check is reported): `Empty`, `TooLong`, `NotNfc`, `ControlCharacter`,
`EdgeWhitespace`. Names are not unique; identity is always the id (contracts §6). Renaming never
changes an id.

```noema name.grammar
def str.byte_or0 :: str -> int -> u8.
str.byte_or0(S, I) := ( I >= str.byte_len(S) -> 0 ; str.byte_at(S, I) ).

def str.control_from :: str -> int -> bool -> bool.
str.control_from(S, I, Lf) :=
    ( I >= str.byte_len(S) -> false
    ; C is str.byte_or0(S, I),
      C2 is str.byte_or0(S, I + 1),
      ( ( (C =< 31 and (Lf or \+ (C == 10))) or C == 127 or (C == 194 and C2 >= 128 and C2 =< 159) )
        -> true
        ; str.control_from(S, I + 1, Lf) ) ).

def str.has_control :: str -> bool.
str.has_control(S) := str.control_from(S, 0, false).

def str.ws_at :: str -> int -> bool.
str.ws_at(S, I) :=
    ( I >= str.byte_len(S) -> false
    ; B is str.byte_or0(S, I),
      B1 is str.byte_or0(S, I + 1),
      B2 is str.byte_or0(S, I + 2),
      ( ( (B >= 9 and B =< 13) or B == 32
          or (B == 194 and (B1 == 133 or B1 == 160))
          or (B == 225 and B1 == 154 and B2 == 128)
          or (B == 226 and B1 == 128 and B2 >= 128 and B2 =< 138)
          or (B == 226 and B1 == 128 and (B2 == 168 or B2 == 169 or B2 == 175))
          or (B == 226 and B1 == 129 and B2 == 159)
          or (B == 227 and B1 == 128 and B2 == 128) )
        -> true
        ; false ) ).

def name.text_ok :: str -> bool.
name.text_ok(S) :=
    ( str.byte_len(S) < 1 or str.byte_len(S) > 128 or (\+ str.is_nfc(S)) or str.control_from(S, 0, true)
      or str.ws_at(S, 0) or str.ws_at(S, str.char_start_at_or_before(S, str.byte_len(S) - 1))
      -> false ; true ).

def project_name.valid :: project_name -> bool.
project_name.valid(Name) := name.text_ok(case(Name, [ProjectName(T) => T])).

def document_name.valid :: document_name -> bool.
document_name.valid(Name) := name.text_ok(case(Name, [DocumentName(T) => T])).
```

### type:ProjectName

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ProjectName(#[user_authored] String);
impl ProjectName { pub fn new(s: &str) -> Result<Self, NameError>; pub fn as_str(&self) -> &str; }
```

### type:DocumentName

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct DocumentName(#[user_authored] String);
impl DocumentName { pub fn new(s: &str) -> Result<Self, NameError>; pub fn as_str(&self) -> &str; }
```

### type:AssetName

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct AssetName(#[user_authored] String);
impl AssetName { pub fn new(s: &str) -> Result<Self, NameError>; pub fn as_str(&self) -> &str; }
```

### type:NodeName

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct NodeName(#[user_authored] String);
impl NodeName { pub fn new(s: &str) -> Result<Self, NameError>; pub fn as_str(&self) -> &str; }
```

### REQ-DATA-010 — Names are normalized and bounded

- **Statement:** Every name field holds NFC text of 1 to 128 bytes with no control characters and no edge whitespace. A command that supplies a non-conforming name is rejected before any state change; a decoder rejects non-conforming stored names.
- **Priority:** must

#### AC-DATA-010.1 — Acceptance and rejection

- **Criterion:** For 100,000 generated strings (including empty, 128-byte, 129-byte, NFD forms, control characters and leading spaces), the constructor accepts exactly the strings matching the grammar, and returns the first failing check in the stated order: 100% classification accuracy.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, name_string,
        holds(name.new_result(S) == (name.text_ok(S) -> Ok(S) ; Err(name.first_error(S))))).
evidence := sampled(gen.NameString, 100000).
```

## 5. Undo, counters and the open set

### REQ-DATA-028 — Undo never lowers id counters or changes the open set

- **Statement:** Undo and redo restore the projects of `ProjectState` to the target revision. They never restore `id_counters` to an older value and never change `SessionState::open_projects`. Ids allocated by undone commands are therefore never reissued.
- **Priority:** must

#### AC-DATA-028.1 — Counter monotonicity

- **Criterion:** In 10,000 random sequences of create, undo, redo and branch-switch operations, the value of `id_counters[r]` after every step is greater than or equal to its value after the previous step, for every replica `r`, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, op_sequence, all(I, u64, all(R, replica_id,
        (holds(I < array.len(steps(Q)))
            => holds(alloc.counter(data.state_after_step(Q, I + 1), R) >= alloc.counter(data.state_after_step(Q, I), R)))))).
evidence := sampled(gen.OpSequence, 10000).
```

#### AC-DATA-028.2 — No id reissue

- **Criterion:** In the same 10,000 sequences, no authored id created by a command equals an authored id created by an earlier command with the same replica, even when that earlier command was undone: zero reissues.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, op_sequence, holds(array.is_distinct(id.created_authored_ids(Q)))).
evidence := sampled(gen.OpSequence, 10000).
```

## 6. Transition behaviour of ProjectState

- A command that changes a project changes only that project's `Project` value and the entries of
  `id_counters` that its change requires. Other projects are structurally shared.
- A DATA command on a project that is not in `SessionState::open_projects` is refused by the ARCH gate with
  `err:validate.project_not_open` (§1.2, errors.md). Queries are not refused for closed projects; they read
  whatever `projects` holds.
- A command that makes no change returns `Ok` with an unchanged `ContentHash` of the affected project;
  PER records no revision for it.

## 7. Resource limits

Numbers are in `limits.md` §1 (`MAX_DOCUMENTS_PER_PROJECT`, `MAX_NAME_BYTES`, `MAX_DOC_DESCRIPTION_BYTES`,
`MAX_FRAMES_PER_BINDING`, `MAX_PROJECTS_PER_STATE`).

## Testing requirements

TEST-DATA-007, TEST-DATA-008, TEST-DATA-009, TEST-DATA-010 and TEST-DATA-028 in `tests.md`.
