# Object model: what is stored as an object, stored forms, addressing

Owner: PER. Contract basis: `architecture/contracts.md` §3 (state layers), §6 (identity), §15 (persistence summary);
`data-model/serialization.md` §2 to §5 (canonical encoding, object envelope, schema gate); ADR-0006 (content
addressing), ADR-0850 (object envelopes), ADR-0861 (project root and head references). Crate: `eidovra-store` (core,
pure); the byte transport is in the adapters (`layouts.md`, `store-api.md`).

## 1. Principle

A persisted value is a **graph of content-addressed objects**. Every object is immutable, encoded under DATA's
canonical rules, and addressed by the BLAKE3-256 hash of its complete encoded envelope. Two equal stored forms have
equal hashes, so structural sharing between revisions is automatic (ADR-0006, ADR-0850).

The logical value model (contracts §3.1, DATA `project-document.md`) is unchanged. PER defines a **stored form**: a
deterministic function of the logical value that replaces large or shareable sub-values by references to child
objects. The logical value is recovered by the inverse function. Stored forms never change what a value means.

The Rust types in this file are the shape of the code that Noema emits from PER's definitions (ADR-0015); the encoding
rules are the same whichever producer wrote the bytes. Every PER type that appears in `AppState`, `Command`, `Effect` or
`EffectResult` lives in the core crate `eidovra-store`, and the platform adapters contain no type that the core names
(rulings R1.1).

## 2. What becomes an object and what stays inline

| Logical value | Stored as | Object kind | Rationale |
|---|---|---|---|
| Project root: scope reference, document references, branch definitions, id counters | `ProjectRoot` object, one per distinct registry state | 1 | Hashed registry that a revision's `root` and `pre_root` name (ADR-0861). |
| Project scope: name, creation time, art direction, libraries, export profiles | `Project` object | 2 | Shared by every document; changes rarely. |
| Document: its assets embedded, its sprites by reference, its outgoing document set | `Document` object (stored form S3) | 3 | The unit of tabs, branches and heads (contracts §3.1). Assets are embedded in it (ADR-0211, ADR-0216). |
| Asset (node tree, components, meshes, skeletons, bindings) | Embedded in its `Document` object (S4); no object of its own | none (kind 4 reserved, never assigned) | Sharing of asset values is at document granularity (ADR-0211, ADR-0216). |
| Sprite (frames, layers, cel metadata, tags, slices, tilesets, palette) | `Sprite` object (stored form S5) | 20 | One stroke rewrites one sprite object, not the other sprites (REQ-PER-107). Each sprite is its own content-addressed object (rulings R9.2, ADR-0872). |
| Cel pixel buffer (the `PixelBuffer` of one cel) | `CelBuffer` object (stored form S6) | 22 | A separate blob referenced by hash from its sprite, so identical cels are shared between revisions and branches (rulings R9.2, ADR-0872). |
| Pixel tile of a cel buffer (`Tile` of RAS, non-empty only) | `PixelTile` object | 18 | Brushes change a few tiles; unchanged tiles are shared (ADR-0350). |
| Revision | `Revision` object | 16 | Immutable history record (`revisions-branches.md` §2). |
| Checkpoint | `Checkpoint` object | 17 | Named immutable pointer to a revision (`commands-history-revision-branch.md` §2). |
| Derived artifact (cache entry) | `DerivedArtifact` object, cache files only | 19 | Never reachable from a revision; never source (`dependencies-cache-gc.md` §4). |
| Migration map | `MigrationMap` object | 21 | Old-to-new object hashes written by a migration (`migration.md` §2.1). |

Inline inside its parent object: assets with their nodes and components (inside the `Document` object), generator
instances, scenes (with their scene objects, lights included, rulings R9.1), clips, cameras, render bindings, override
layers, conflicts and export profiles (inside `Document`), palettes and the other library entries (inside `Project`).
Mesh payloads of `Geometry` components are inline in the `Asset`, and so in the `Document` object that embeds it.

Never stored in any form (contracts §3, ADR-0206, domain `lifecycle.md`): generated nodes and their components (the
stored tree holds authored and baked nodes only); generator outputs, canonical renders, simulation runs and compiled
exports. These are derived data, cached in the optional cache file (`dependencies-cache-gc.md` §4). [checks: PC-C4-37, AC-PER-684.1]

## 3. Stored form rules

The stored form is computed by `split` and inverted by `join`. Both are pure. For a logical value `v`,
`split(v) = (form(v), children(v))`.

| Rule | Logical part | Stored form |
|---|---|---|
| S1 | Project registry (`ProjectState` projected to one project) | `ProjectRoot { id, scope, documents, branches, id_counters, pins }` as defined below (ADR-0866; the root holds no reference index) |
| S2 | `Project` | The `Project` value with field `documents` removed (ADR-0216). Its fields, in declaration order, are `id`, `name`, `libraries`, `art_direction`, `export_profiles` and `created_at`, all inline. |
| S3 | `Document` | The `Document` value with `sprites` replaced by `OrdMap<Id<Sprite>, ObjectRef<Sprite>>`, and the derived field `outgoing` (§3.1) added. `assets` stay inline: every `Asset` is embedded in the body (ADR-0211). All other fields inline. |
| S4 | `Asset` | The `Asset` value, inline in the body of its `Document` (S3). It has no object of its own. |
| S5 | `Sprite` | The `Sprite` value with every cel buffer replaced by `ObjectRef<CelBuffer>` (S6). The sprite is stored as kind 20 `StoredSprite`. |
| S6 | `PixelBuffer` (RAS) | `StoredPixelBuffer { mode, width, height, tiles: OrdMap<TileCoord, ObjectRef<PixelTile>> }`, stored as its own kind 22 `CelBuffer` object. Keys are the non-empty tiles in RAS order. |
| S7 | `Tile` (RAS) | `PixelTile { payload }` where `payload` is the canonical encoding of the RAS `Tile` (DATA `serialization.md` §2). |

```rust
/// Typed reference to a child object. The hash is the content hash of the child's envelope.
/// Kernel image (mechanical-forms section 8): the `ContentHash` newtype, with the same bytes; `T` names the kind of
/// the referenced object and is documentation only, as `T` of `Id<T>` is (ADR-1172, item 2).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ObjectRef<T> {
    pub hash: ContentHash,                 // DATA type
}

/// Object kind 1. The hashed registry of one project snapshot (ADR-0861). Revisions name one by hash.
pub struct ProjectRoot {
    pub id: Id<Project>,
    pub scope: ObjectRef<Project>,                              // S2
    pub documents: OrdMap<Id<Document>, ObjectRef<Document>>,  // S3; at most MAX_DOCUMENTS_PER_PROJECT
    pub branches: OrdMap<Id<Branch>, BranchDef>,                // definitions only; heads are not here (revisions-branches.md §4)
    pub id_counters: OrdMap<ReplicaId, u64>,                    // DATA ProjectState::id_counters, as the revision saw them (ADR-0862)
    pub pins: OrdSet<ObjectRef<BakedChannels>>,                 // pinned derived objects that project data names (§3.2); ordered by hash; at most MAX_PINS_PER_PROJECT
}

pub const MAX_PINS_PER_PROJECT: usize = 4_096;     // decision, ADR-0875

/// Object kind 3. Stored form of one document (S3). The DATA `Document` with `sprites` held by reference and the
/// derived `outgoing` set added. Its `assets` are embedded (ADR-0211), so an asset edit re-encodes this object.
pub struct StoredDocument {
    // Field order of the kind-3 body, as data-model/serialization.md §4.1 fixes it: the Document fields in the declaration
    // order of data-model/project-document.md §2, then `outgoing` last.
    pub id: Id<Document>,
    pub kind: DocumentKind,                                     // DATA type of the field
    pub assets: OrdMap<Id<Asset>, Asset>,                       // embedded, inline (S4)
    pub sprites: OrdMap<Id<Sprite>, ObjectRef<Sprite>>,         // by reference (R9.2)
    // then, each inline with the DATA type of that field and in this order: generators, scenes, clips, render_bindings,
    // overrides, conflicts, art_direction, export_profiles, metadata
    pub outgoing: OrdSet<Id<Document>>,                         // §3.1; derived, last in the body
}

/// Object kind 20. Stored form of one sprite (S5), a separate content-addressed object (R9.2).
pub struct StoredSprite {
    pub sprite: Sprite,                                         // DATA type with cel buffers replaced by references (S5)
}

/// Object kind 18. The canonical RAS tile payload.
pub struct PixelTile {
    pub payload: Vec<u8>,                  // canonical encoding of RAS `Tile`; at most PIXEL_TILE_OBJECT_MAX bytes
}

/// Object kind 22 (`CelBuffer`). Stored form of one cel pixel buffer (S6), referenced by hash from its sprite.
/// Empty tiles are absent (RAS INV-RAS-001).
pub struct StoredPixelBuffer {
    pub mode: ColorMode,                                        // RAS
    pub width: u32,                                             // RAS, ADR-1171 decision D2
    pub height: u32,                                            // RAS, ADR-1171 decision D2
    pub tiles: OrdMap<TileCoord, ObjectRef<PixelTile>>,         // RAS TileCoord
}
```

The encoding of the kind-1 body is the field order of the struct above under the rows of `data-model/serialization.md` §2 (WG-6781): the id, the scope reference, then the three maps and the set, each as a list in its key order, with each entry's key and value encoded by its own row. The object is `object.bytes(1, ...)` of that body, and its `ContentHash` is `hash_object` of it. A map entry of a key that the map does not hold encodes to no bytes (`array.empty()`); the entry encoders are applied only to keys of the map, so this does not occur in a stored registry. [checks: AC-PER-680.1, AC-PER-680.2]

```noema project_root.encoding
def root.document_entry :: map(id(document), object_ref(document)) -> id(document) -> array(u8).
root.document_entry(M, K) :=
    case(map.find(M, K), [ None() => array.empty(), Some(R) => canon.join([ canon.id(K), canon.hash(hash(R)) ]) ]).

def root.branch_entry :: map(id(branch), branch_def) -> id(branch) -> array(u8).
root.branch_entry(M, K) :=
    case(map.find(M, K), [ None() => array.empty(), Some(Bd) => canon.join([ canon.id(K), branch_def.bytes(Bd) ]) ]).

def root.counter_entry :: map(replica_id, u64) -> replica_id -> array(u8).
root.counter_entry(M, K) :=
    case(map.find(M, K), [ None() => array.empty(), Some(V) => canon.join([ canon.replica(K), canon.varint(V) ]) ]).

def root.pin_bytes :: object_ref(baked_channels) -> array(u8).
root.pin_bytes(P) := canon.hash(hash(P)).

def project_root.bytes :: project_root -> array(u8).
project_root.bytes(R) :=
    canon.join([ canon.id(id(R)),
                 canon.hash(hash(scope(R))),
                 canon.list(array.map(root.document_entry(documents(R)), map.keys(documents(R)))),
                 canon.list(array.map(root.branch_entry(branches(R)), map.keys(branches(R)))),
                 canon.list(array.map(root.counter_entry(id_counters(R)), map.keys(id_counters(R)))),
                 canon.list(array.map(root.pin_bytes, set.elements(pins(R)))) ]).

def project_root.object_hash :: project_root -> content_hash.
project_root.object_hash(R) := hash_object(object.bytes(1, project_root.bytes(R))).
```

The stored forms S5 to S7 as definitions (WG-6781). A sprite is the kind-20 object `StoredSprite`, whose one field is the
`Sprite` value with the buffer of every `Image` cel replaced by `ObjectRef<CelBuffer>` (S5): the bytes are those of the derived
encoder of `Sprite` (`data-model/serialization.md` §2.5) except the `cels` map, whose `Cel` values encode `CelContent::Image` as
the variant index 0 followed by the 32 bytes of the reference. Only cel buffers are replaced; the `PixelBuffer` values of a
`Tileset` stay inline under the derived encoder, as S5 names cel buffers only. A cel buffer is the kind-22 object
`StoredPixelBuffer` (S6): `mode`, `width`, `height`, then the non-empty tiles in ascending `TileCoord` order, each its coordinate
and the reference to its kind-18 `PixelTile`. A `PixelTile` (S7) is one `payload` field, the byte string of the canonical
encoding of the RAS `Tile`. Each reference is `hash_object` of `object.bytes(kind, body)` (`data-model/serialization.md` §4.2). [checks: AC-PER-681.1, AC-PER-681.2, AC-PER-681.3, AC-PER-681.4, AC-PER-681.5]

```noema stored_sprite.encoding
def pixel_tile.hash :: tile -> content_hash.
pixel_tile.hash(T) := hash_object(object.bytes(18, canon.bytes(canon.encode.Tile(T)))).

def cel_buffer.body :: pixel_buffer -> array(u8).
cel_buffer.body(B) :=
    case(B, [ PixelBuffer(Mode, W, H, Tiles) =>
        canon.join([ canon.encode.ColorMode(Mode), canon.varint(W), canon.varint(H),
            canon.list(array.tabulate(map.size(Tiles), K,
                canon.join([ canon.encode.TileCoord(array.at(map.keys(Tiles), K)),
                             canon.hash(pixel_tile.hash(array.at(map.values(Tiles), K))) ]))) ]) ]).

def cel_buffer.hash :: pixel_buffer -> content_hash.
cel_buffer.hash(B) := hash_object(object.bytes(22, cel_buffer.body(B))).

def stored_cel.content_bytes :: cel_content -> array(u8).
stored_cel.content_bytes(C) :=
    case(C, [ Image(B) => canon.join([ canon.varint(0), canon.hash(cel_buffer.hash(B)) ]),
              Linked(L) => canon.join([ canon.varint(1), canon.id(L) ]),
              Tilemap(T) => canon.join([ canon.varint(2), canon.id(T) ]) ]).

def stored_cel.bytes :: cel -> array(u8).
stored_cel.bytes(C) :=
    case(C, [ Cel(Id, Layer, Frame, Content, Pos, Opacity, Z, User) =>
        canon.join([ canon.id(Id), canon.id(Layer), canon.id(Frame), stored_cel.content_bytes(Content),
                     canon.encode.Position(Pos), [Opacity], canon.zigzag(Z), canon.encode.UserData(User) ]) ]).

def stored_sprite.body :: sprite -> array(u8).
stored_sprite.body(Sp) :=
    case(Sp, [ Sprite(Id, Name, Size, Mode, Ratio, Pal, Frames, Order, Layers, Roots, Cels, Maps, Sets, Tags, Slices, Grid, Guides, User, Mask, Fx, Hw, Cycles, Policy, Groups, Bakes, DirSets, RenderRefs) =>
        canon.join([ canon.id(Id), canon.encode.SpriteName(Name), canon.encode.SpriteSize(Size), canon.encode.ColorMode(Mode),
            canon.encode.PixelRatio(Ratio), canon.encode.Palette(Pal),
            canon.list(array.tabulate(map.size(Frames), K,
                canon.join([ canon.id(array.at(map.keys(Frames), K)), canon.encode.Frame(array.at(map.values(Frames), K)) ]))),
            canon.list(array.map(canon.id, Order)),
            canon.list(array.tabulate(map.size(Layers), K,
                canon.join([ canon.id(array.at(map.keys(Layers), K)), canon.encode.Layer(array.at(map.values(Layers), K)) ]))),
            canon.list(array.map(canon.id, Roots)),
            canon.list(array.tabulate(map.size(Cels), K,
                canon.join([ canon.id(array.at(map.keys(Cels), K)), stored_cel.bytes(array.at(map.values(Cels), K)) ]))),
            canon.list(array.tabulate(map.size(Maps), K,
                canon.join([ canon.id(array.at(map.keys(Maps), K)), canon.encode.Tilemap(array.at(map.values(Maps), K)) ]))),
            canon.list(array.tabulate(map.size(Sets), K,
                canon.join([ canon.id(array.at(map.keys(Sets), K)), canon.encode.Tileset(array.at(map.values(Sets), K)) ]))),
            canon.list(array.tabulate(map.size(Tags), K,
                canon.join([ canon.id(array.at(map.keys(Tags), K)), canon.encode.Tag(array.at(map.values(Tags), K)) ]))),
            canon.list(array.tabulate(map.size(Slices), K,
                canon.join([ canon.id(array.at(map.keys(Slices), K)), canon.encode.Slice(array.at(map.values(Slices), K)) ]))),
            canon.encode.Grid(Grid),
            canon.list(array.tabulate(map.size(Guides), K,
                canon.join([ canon.id(array.at(map.keys(Guides), K)), canon.encode.Guide(array.at(map.values(Guides), K)) ]))),
            canon.encode.UserData(User), canon.encode.MaskState(Mask),
            canon.tag_when(map.size(Fx) > 0, 1,
                canon.list(array.tabulate(map.size(Fx), K,
                    canon.join([ canon.id(array.at(map.keys(Fx), K)), canon.encode.FxLayerState(array.at(map.values(Fx), K)) ])))),
            case(Hw, [ None() => array.empty(), Some(H) => canon.tag(2, canon.encode.HardwareProfileRef(H)) ]),
            canon.tag_when(array.len(Cycles) > 0, 3, canon.list(array.map(canon.encode.CycleRange, Cycles))),
            case(Policy, [ None() => array.empty(), Some(R) => canon.tag(4, canon.encode.ComplianceRules(R)) ]),
            canon.tag_when(map.size(Groups) > 0, 5,
                canon.list(array.tabulate(map.size(Groups), K,
                    canon.join([ canon.id(array.at(map.keys(Groups), K)), canon.encode.MaterialGroup(array.at(map.values(Groups), K)) ])))),
            canon.tag_when(map.size(Bakes) > 0, 6,
                canon.list(array.tabulate(map.size(Bakes), K,
                    canon.join([ canon.id(array.at(map.keys(Bakes), K)), canon.encode.BakeLink(array.at(map.values(Bakes), K)) ])))),
            canon.tag_when(map.size(DirSets) > 0, 7,
                canon.list(array.tabulate(map.size(DirSets), K,
                    canon.join([ canon.id(array.at(map.keys(DirSets), K)), canon.encode.DirectionalSet(array.at(map.values(DirSets), K)) ])))),
            canon.tag_when(map.size(RenderRefs) > 0, 8,
                canon.list(array.tabulate(map.size(RenderRefs), K,
                    canon.join([ canon.id(array.at(map.keys(RenderRefs), K)), canon.encode.RenderReference(array.at(map.values(RenderRefs), K)) ])))) ]) ]).

def sprite.object_hash :: sprite -> content_hash.
sprite.object_hash(Sp) := hash_object(object.bytes(20, stored_sprite.body(Sp))).
```

The registry projection (row S1) is per project: `project_root.registry(S, P)` is the `ProjectRoot` of project `P` in the state `S`. An absent project has an empty registry: no documents, no branch definitions, and the scope `project_root.empty_hash(P)`.
Its `scope` is the reference to the `Project` object of `P` (`project_scope.hash`, serialization.md §4.2), its `documents` map each document of `P`
to the reference to its kind-3 object (`document_object.hash`, `persistence/commands-project-document.md`), its `branches` are the branch
definitions of `P` (`revisions-branches.md` §4; heads are not here), and its `id_counters` are the counters of the project layer
(`ProjectState::id_counters` is global, DATA project-document.md §1.1). Its `pins` are the pin set of `P` in
`ProjectState::pins`, empty when `P` has none (`project_root.pins`; owner decision of 2026-12-12, ADR-1174).

```noema project_root.registry
def project_root.document_ref_add :: app_state -> id(project) -> map(id(document), object_ref(document)) -> id(document) -> map(id(document), object_ref(document)).
project_root.document_ref_add(S, P, Acc, D) :=
    case(map.find(documents_of(S, P), D), [ None() => Acc, Some(Doc) => map.insert(Acc, D, ObjectRef(document_object.hash(S, P, Doc))) ]).

def project_root.document_refs :: app_state -> id(project) -> map(id(document), object_ref(document)).
project_root.document_refs(S, P) :=
    array.fold(project_root.document_ref_add(S, P), map.empty(), map.keys(documents_of(S, P))).

def project_root.branch_def_add :: map(id(branch), branch_def) -> id(project) -> map(id(branch), branch_def) -> id(branch) -> map(id(branch), branch_def).
project_root.branch_def_add(Defs, P, Acc, B) :=
    case(map.find(Defs, B), [ None() => Acc, Some(Def) => case(Def, [ BranchDef(_, Pr, _, _, _, _) => ( Pr == P -> map.insert(Acc, B, Def) ; Acc ) ]) ]).

def project_root.branch_defs :: app_state -> id(project) -> map(id(branch), branch_def).
project_root.branch_defs(S, P) :=
    array.fold(project_root.branch_def_add(defs(branches(project(S))), P), map.empty(), map.keys(defs(branches(project(S))))).

def project_root.registry :: app_state -> id(project) -> project_root.
project_root.registry(S, P) :=
    ProjectRoot(P, ObjectRef(project.scope_hash_at(S, P)),
                project_root.document_refs(S, P),
                project_root.branch_defs(S, P),
                id_counters(project(S)),
                project_root.pins(S, P)).

def project_root.pins :: app_state -> id(project) -> set(object_ref(baked_channels)).
project_root.pins(S, P) := map.get_or(pins(project(S)), P, set.empty()).

def project_root.hash :: app_state -> id(project) -> content_hash.
project_root.hash(S, P) := project_root.object_hash(project_root.registry(S, P)).

def project_root.empty_hash :: id(project) -> content_hash.
project_root.empty_hash(P) := ContentHash(array.tabulate(32, K, 0)).
```

The pre-root of a new project (`project.new`, `revisions-branches.md` §5) is the all-zero `ContentHash` (ADR-1175): before the
first revision there is no project and so no `ProjectRoot` object, and the zero hash names that empty state. It is the hash of
no object and is never loaded; `ProjectRoot` is unchanged. Every other `pre_root` is the hash of a stored root.

`ProjectRoot` is the only entry point from a revision: `Revision::root` is the content hash of a `ProjectRoot`
(`revisions-branches.md` §2). The `Document` object of a document is reached from the root's `documents` map. Every change
of the registry projection (scope, document references, branch definitions, id counters, pins) changes the root hash; branch
heads are not in the root (ADR-0861 clause 4). [checks: PC-C4-38, AC-PER-682.1, AC-PER-682.2]

### 3.1 Outgoing references

Cross-document references are asset and scene identifiers named by the rows R17, R21, R33 and R35 of DATA `references.md`
(not hashes, so a referring object's bytes never depend on another document's head). The stored `Document` form carries
one derived field, `outgoing: OrdSet<Id<Document>>`, defined by DATA `serialization.md` §4.1 and ADR-0220: `outgoing(D)` is
the set of documents `H(a) ≠ D` where `a` ranges over the assets and scenes named by those rows in the content of `D`, and
`H(a)` is found through the project's `AssetLocator`. It is therefore a function of the document **and** the project's
locator, not of the document value alone. The writer computes it at the same revision as the project root. The decoder
reads the field without recomputing it.

**Check on open.** After the open pipeline has loaded the project's documents, the core derives `outgoing(D)` for every
document from its content and the locator and compares it with the stored set (INV-DATA-033). A mismatch refuses the open with
`err:store.corrupt` (`reason` `outgoing_mismatch`, details `document`), and the project does not become open. The same
derivation is what `qry:validate.project` reports as INV-DATA-033 issues. The referrers of a document are found by reading
the `outgoing` sets of the project's documents (`dependencies-cache-gc.md` §1.2); no index is kept in the root (ADR-0866).
References held at project level (the `Project::export_profiles` of row R21) are in no document's `outgoing` set; the
deletion rule of `commands-project-document.md` §3 covers them. [checks: AC-PER-682.3, AC-PER-682.4, AC-PER-682.5]

### 3.2 Pinned objects

A derived object that project data references is project data, pinned while referenced (contracts §3, ADR-0017). The one kind
version 1 pins is `BakedChannels` (PHY `physics/recording-modes.md` §4.5), which an ANI `Recorded` driver names by hash
(ANI `references.md` row A14). The pin table is the field `pins` of `ProjectRoot`, an ordered set of `ObjectRef<BakedChannels>`
keyed by hash, so a second pin of the same hash changes nothing and the encoding is canonical. [checks: AC-PER-683.1, AC-PER-683.2, AC-PER-683.3]

1. **Pin.** `cmd:sim.pin_baked` writes the `BakedChannels` object into the store and adds its reference to `pins`. The changed
   root is a registry change, so the command records one `Registry` revision on the `project` branch with `undoable = false`
   (`revisions-branches.md` §3, step 3). It creates no undo entry and changes no document value (ADR-0875); an agent envelope's pin is recorded the same way and no document of `main` differs before promotion. Pinning a hash that `pins`
   already holds changes the root by nothing and records no revision (REQ-PER-031).
2. **Release.** A revision records the root of the working state after its command. Every pin whose hash is not named in a
   `ContentHash` field of any document of that root is dropped from `pins` in that same root, except the pin that the same
   command adds. A pin is therefore dropped by the first revision whose resulting documents do not name its hash, and a
   revision that only moves other state keeps a pin that a document still names. A pin that no document names yet survives
   until the first later revision that records a root.
3. **Reachability.** `pins` is part of the stored `ProjectRoot`, so every object it names is reachable from each root that holds it
   (`dependencies-cache-gc.md` §2, root 5). The store keeps a pinned object through compaction and collects it once no retained
   root holds the pin.
4. **Limit.** More than `MAX_PINS_PER_PROJECT` pins refuse the pin command with `err:project.pin_limit` (details `limit`).
[checks: AC-PER-683.4, AC-PER-683.5, AC-PER-683.6, AC-PER-683.7, AC-PER-683.8, AC-PER-683.9, AC-PER-683.10]

### REQ-PER-122 — A pinned object stays alive while a document names it

- **Statement:** A `BakedChannels` object pinned in `ProjectRoot::pins` survives compaction while any retained root holds the pin, and the first revision whose documents no longer name its hash drops the pin, so the object is collected by the next compaction that no root reaches.
- **Priority:** must

#### AC-PER-122.1 — Pin survives garbage collection, then is collected

- **Criterion:** For 300 generated projects with 1 to 8 pinned objects and Recorded drivers naming 1 to all of them, after `project.compact` every pinned object that a driver names is present and decodes to its original bytes, and after the drivers that name an object are removed (one revision each) the object's hash is absent from `pins` of the new root and absent from the store after the next `project.compact` that no retained revision, checkpoint or undo entry reaches, in 100% of cases; a repeated pin of a held hash records no revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pinned_project,
        all(O, pinned_object,
            holds(array.any(driven_pins(P), Same(O)))
            => holds(store_has_object_after_compact(P, O)
                and decoded_bytes_after_compact(P, O) == original_bytes(P, O))))
    & all(P, pinned_project,
        all(O, pinned_object,
            holds(array.any(removed_driver_objects(P), Same(O)))
            => (holds(\+ array.any(pins(root_after_removal(P)), Same(O)))
                & (holds((\+ reached_by_retained_roots(P, O)))
                    => holds(\+ store_has_object(compact_after(P), O))))))
    & all(P, pinned_project,
        all(O, pinned_object,
            holds(array.any(pins_of(P), Same(O)))
            => holds(revisions_recorded_by_repeated_pin(P, O) == 0))).
evidence := [sampled(gen.PinnedProject(8), 300), sampled(gen.PinnedProject(8), 300), sampled(gen.PinnedProject(8), 300)].
```

### REQ-PER-001 — Stored forms are a total, invertible function of the logical value

- **Statement:** For every logical value of the types listed in §2, `join(split(v))` equals `v` under the equality of DATA, and `split` is a pure function of `v` alone: equal logical values give byte-identical stored forms and child objects.
- **Priority:** must

#### AC-PER-001.1 — Round trip of stored forms

- **Criterion:** For 100,000 generated project states (up to 8 projects, 64 documents each, sprites with up to 256 non-empty tiles, assets with up to 4,096 nodes), `join(split(v)) == v` in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(100000, project_state(max_projects(8), max_documents_per_project(64), max_non_empty_tiles_per_sprite(256), max_asset_nodes(4096)))].
forward := [split()].
backward := [join()].
expect := [joined_value == original_value].
samples := 100000.
```

#### AC-PER-001.2 — Determinism of split

- **Criterion:** For 100,000 generated values, two independent calls to `split` on equal values return the same stored form and the same list of child objects, byte for byte, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, logical_value,
        holds(split(V) == split(copy_of(V)))).
evidence := sampled(gen.LogicalValue, 100000).
```

### REQ-PER-002 — Sharing is by hash, so an unchanged sub-value keeps its object

- **Statement:** A sub-value that is equal before and after a command is stored under the same object hash in both revisions, so that a revision adds objects only for the sub-values that changed (and for their ancestors in the object graph). Assets are sub-values of their `Document` object (ADR-0211), so an asset that changed makes its document object new; an unchanged document keeps its object, and its assets with it (ADR-0216, sharing at document granularity).
- **Priority:** must

#### AC-PER-002.1 — Minimal new objects per edit

- **Criterion:** For 10,000 generated single-command edits on a document of 200 assets and 2,000 non-empty tiles, the number of new objects written by the revision equals the number of changed `PixelTile` objects, the changed `CelBuffer` objects, the changed `Sprite` objects, the changed `Document` objects, the changed `ProjectRoot` object, the changed `Project` object when the scope changed, and the new `Revision` object, in 100% of cases; no unchanged object is written.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, single_command_edit,
        holds(new_object_count(E) == changed_count(E, pixel_tile()) + changed_count(E, cel_buffer())
            + changed_count(E, sprite()) + changed_count(E, document()) + changed_count(E, project_root())
            + changed_count(E, project()) + 1)
        & holds(array.len(unchanged_objects_written(E)) == 0)).
evidence := sampled(gen.SingleCommandEdit(200, 2000), 10000).
```

### REQ-PER-107 — A stroke rewrites its changed cel, sprite and document objects, and no other sprite

- **Statement:** The bytes written by one pixel command are the changed pixel tiles, the one changed `CelBuffer` object, the one changed `Sprite` object, the `Document` object that holds the sprite reference and the embedded assets, the `ProjectRoot` and the `Revision` object. No other sprite object and no other cel buffer is rewritten. The `Document` object grows with the assets it embeds (ADR-0211), so the bytes of a stroke are bounded by the size of the sprite and of the document, not by the sprite alone.
- **Priority:** must

#### AC-PER-107.1 — Written bytes per stroke

- **Criterion:** For 2,000 generated single-stroke commands on a document of 64 sprites of up to 256 non-empty tiles each, the bytes of new objects written equal the sum of the sizes of the objects listed in REQ-PER-107 (measured on the encoded envelopes), with zero additional bytes, and no sprite or cel buffer other than the stroke's own is among the new objects, in 100% of commands.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, single_stroke_command,
        holds(bytes_written(S) == envelope_bytes(changed_pixel_tiles(S)) + envelope_bytes(stroke_cel_buffer(S))
            + envelope_bytes(stroke_sprite(S)) + envelope_bytes(document_object(S))
            + envelope_bytes(project_root_object(S)) + envelope_bytes(revision_object(S)))
        & holds(other_sprites_written(S) == 0 and other_cel_buffers_written(S) == 0)).
evidence := sampled(gen.SingleStrokeCommand(64, 256), 2000).
```

## 4. Addressing and encoding

An **object envelope** is DATA's `ObjectEnvelope` (`serialization.md` §4): a 4-byte magic `EIDO`, the kind, the
schema version, and the canonical body of the stored form. Its encoded bytes are

```text
object_bytes = postcard(ObjectHeader { magic, kind, schema }) || body
ContentHash  = BLAKE3-256(object_bytes)            // blake3::hash, not derive_key (ADR-0207)
```

`ContentHash` is the hash of the complete envelope, so the kind and schema are part of the identity.

```rust
pub const OBJECT_MAGIC: [u8; 4] = *b"EIDO";
pub const OBJECT_BYTES_MAX: u64 = 64 * 1024 * 1024;     // 64 MiB per object envelope
pub const PIXEL_TILE_OBJECT_MAX: u32 = 16_384 + 64;     // RAS Tile payload (64 x 64 x 4 bytes) plus header allowance

pub fn hash_object(bytes: &[u8]) -> ContentHash;                 // = ContentHash::of(bytes)
pub fn encode_object(kind: ObjectKind, schema: SchemaVersion, body: &[u8])
    -> Result<Vec<u8>, StoreError>;                              // StoreError: §7
pub fn decode_object_header(bytes: &[u8]) -> Result<ObjectHeader, StoreError>;
```

`encode_object` fails with `err:store.object_too_large` when `bytes.len() > OBJECT_BYTES_MAX`, and with
`err:store.object_too_large` for a `PixelTile` whose body exceeds `PIXEL_TILE_OBJECT_MAX`. [checks: AC-PER-004.1]

### 4.1 Kind registry

`ObjectKind` is DATA's enum (`serialization.md` §4). The PER kinds below are requested in DATA's registry
(`_interfaces.md`, CI-PER-03). Until DATA registers them, PER's decoder rejects them with `err:validate.decode_failed`.

| Kind | Name | Body | Owner of the body type |
|---|---|---|---|
| 1 | `ProjectRoot` | §3 | PER |
| 2 | `Project` | Project scope (S2) | DATA type, PER stored form |
| 3 | `Document` | `StoredDocument` (S3), with every asset embedded | DATA type, PER stored form (ADR-0211, ADR-0216) |
| 4 | reserved | none: never assigned (ADR-0211, ADR-0216) | none |
| 16 | `Revision` | `Revision` (`revisions-branches.md` §2) | PER |
| 17 | `Checkpoint` | `CheckpointBody` (`commands-history-revision-branch.md` §2) | PER |
| 18 | `PixelTile` | S7 | PER stored form, RAS payload |
| 19 | `DerivedArtifact` | `DerivedArtifactBody` (`dependencies-cache-gc.md` §4) | PER |
| 20 | `Sprite` | `StoredSprite` (S5) | PER stored form, PXL type |
| 21 | `MigrationMap` | `MigrationMap` (`migration.md` §2.1) | PER |
| 22 | `CelBuffer` | `StoredPixelBuffer` (S6) | PER stored form, RAS type (CI-PER-16, ADR-0872) |

Kinds 5 to 15 belong to DATA, and kinds 23 to 65535 are reserved for registration by other owners of object bodies.
Kind 4 is reserved and is never assigned, so an envelope of kind 4 is refused as an unregistered kind.
Reading a kind that is not registered is `err:validate.decode_failed` with reason `unregistered_kind`. [checks: AC-PER-684.2, AC-PER-684.3, AC-PER-684.4]

### REQ-PER-003 — Every object is self-describing and its kind is checked before its body is decoded

- **Statement:** A reader decodes an object's header first, rejects an unregistered kind or bad magic before reading the body, and applies DATA's schema gate (`serialization.md` §5) to the header version.
- **Priority:** must

#### AC-PER-003.1 — Header gate

- **Criterion:** For 50,000 generated byte strings with random magic, kind, and schema fields, `decode_object_header` followed by the gate returns the outcome required by `serialization.md` §5 rules 1 to 5 in 100% of cases, and no body decoder runs for a rejected header (checked by a counting decoder double).
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(B, object_header_bytes,
        holds(object_header_gate(decode_object_header(B)) == serialization_gate_outcome(B))
        & (holds(gate_outcome_rejects(B)) => holds(body_decoder_runs(B) == 0))).
evidence := sampled(gen.ObjectHeaderBytes, 50000).
```

### REQ-PER-004 — Object size limits are enforced before allocation

- **Statement:** An object envelope larger than `OBJECT_BYTES_MAX` and a `PixelTile` body larger than `PIXEL_TILE_OBJECT_MAX` are refused before any copy of their bytes is made.
- **Priority:** must

#### AC-PER-004.1 — Refusal without allocation

- **Criterion:** For 1,000 generated inputs with lengths from `OBJECT_BYTES_MAX` to `OBJECT_BYTES_MAX + 1 MiB` and tiles from `PIXEL_TILE_OBJECT_MAX - 1` to `PIXEL_TILE_OBJECT_MAX + 1`, the envelope and tile boundaries are classified exactly. On the record side, an `Object` record whose payload (32-byte hash plus envelope) is `RECORD_PAYLOAD_MAX` bytes is written, and one of `RECORD_PAYLOAD_MAX + 1` bytes is refused with `err:store.record_too_large` (`pack-format.md` §4.1), with the file length unchanged. The length check runs before any copy of the bytes is made; the emitted code agrees with Noema's reference machine on every generated input, which records allocations (ADR-0015); 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, boundary_input,
        holds((encode_object_outcome(I) == Err("store.object_too_large"))
            == (envelope_bytes_len(I) > limit.per_object_bytes_max))
        & holds((tile_encode_outcome(I) == Err("store.object_too_large"))
            == (tile_body_len(I) > limit.per_pixel_tile_object_bytes_max))
        & holds(copies_before_length_check(I) == 0)
        & holds(emitted_result(I) == reference_machine_result(I)))
    & holds(append_object_record(payload_of_length(limit.per_record_payload_max)) == Ok()
        and append_object_record(payload_of_length(limit.per_record_payload_max + 1)) == Err("store.record_too_large")
        and store_file_length_after_refusal() == store_file_length_before_refusal()).
evidence := [sampled(gen.BoundaryInput, 1000), concrete].
```

## 5. Invariants

### INV-PER-001 — An object's name is the hash of its bytes

- **Statement:** For every object `o` in any store, `hash_object(bytes(o))` is the name by which the store returns it, and an object name never maps to two different byte strings.
- **Verification:** property

```formal
statement := all(O, stored_object,
        holds(hash_object(bytes(O)) == returned_name(O)))
    & all(O1, stored_object, all(O2, stored_object,
        holds(returned_name(O1) == returned_name(O2)) => holds(bytes(O1) == bytes(O2)))).
evidence := [universal, universal].
```

### INV-PER-002 — Reference closure

- **Statement:** Every `ObjectRef` and `ContentHash` inside a `ProjectRoot`, `Project`, `Document`, `Sprite`, `CelBuffer`, `Revision`, `Checkpoint` or `PixelTile` names an object that is present in the store or in the same append batch as the referring object.
- **Verification:** property

```formal
statement := all(O, referring_object,
        all(R, object_ref,
            holds(array.any(references_of(O), Same(R)))
            => holds(store_has_object(R) or same_append_batch(R, O)))).
evidence := universal.
```

### INV-PER-003 — Objects are immutable

- **Statement:** No object is rewritten in place. A changed value is a new object with a new hash; the old object is removed only by compaction when no retained revision references it (`dependencies-cache-gc.md` §2).
- **Verification:** static-analysis

```formal
statement := all(O, stored_object,
        (holds(value_changed(O)) => holds(new_object_hash(O) \== old_object_hash(O)))
        & holds(rewritten_in_place(O) == false)
        & (holds(removed(O)) => holds(removed_by(O) == Compaction() and (\+ retained_revision_references(O))))).
evidence := static("dependencies-cache-gc.md section 2").
```

## 6. Errors

| Code | Condition |
|---|---|
| see `err:store.object_too_large` | A body or envelope exceeds its limit (§4). |
| see `err:store.object_missing` | A reference names no object in the store (INV-PER-002 violated on read). |
| see `err:store.corrupt` | An object's bytes do not hash to its name (INV-PER-001). |
| see `err:validate.decode_failed` | DATA's decode error for bad magic, bad kind, or malformed body (`serialization.md` §5). |
| see `err:validate.schema_too_new` | DATA's error for a header newer than this build (`serialization.md` §5). |

All codes are defined in `errors.md`.

## 7. Types owned here

### type:StoreError — Failure of an object or store operation

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StoreError {
    pub code: ErrorCode,                 // one of the err:store.* or err:validate.* codes of errors.md
    pub details: Vec<(String, String)>,  // named fields listed in errors.md for the code (for example `reason`, `limit`)
}
```

`StoreError` is the error of §4 and of the adapters; `EffectFailure` (ARCH) carries its `code`.

## 8. Platform, security and resource notes

- Object bytes are identical on native and wasm32 (DATA `serialization.md` §7); the hash is BLAKE3-256 on every
  platform. Objects produced on one platform are read on the other.
- Object bytes contain no file-system paths and no tokens. Object content is validated on read by the owner's
  validator, so a malicious store cannot inject invalid domain values (validation at the decode boundary, DATA
  `validation.md`).
- Resource bound: a decoded `Document` is bounded by the document-scoped DATA limits of `limits.md`, the closed list `MAX_ASSETS_PER_DOCUMENT`, `MAX_NODES_PER_ASSET`, `MAX_CHILDREN_PER_NODE`, `MAX_TREE_DEPTH`, `MAX_NAME_BYTES`, `MAX_DOC_DESCRIPTION_BYTES`, `MAX_OBJECT_BYTES` and `MAX_DECODE_DEPTH` (ADR-1643 item 36). The stored-form split adds one
  `ObjectRef` (32 bytes plus a kind marker) per child object, which the decoder bounds by the child-count limits: `MAX_ASSETS_PER_DOCUMENT` for the asset references of a document and `MAX_CHILDREN_PER_NODE` for the node references of a node. [checks: AC-PER-685.4]
- Registry bound: `ProjectRoot` holds at most `MAX_BRANCHES_PER_PROJECT` definitions and at most `MAX_DOCUMENTS_PER_PROJECT`
  document references; its encoded size is bounded by these counts times the encoded definition sizes, and it stays
  below `OBJECT_BYTES_MAX` by construction of the limits in `revisions-branches.md` §11.
[checks: AC-PER-685.1, AC-PER-685.2, AC-PER-685.3, AC-PER-685.5]

## 9. Edge cases

- **Empty tile.** A tile whose every value is transparent is not stored; its coordinate is absent from `tiles`
  (RAS INV-RAS-001). A cel whose buffer has no tiles stores `tiles` empty.
- **Equal assets in two documents.** An asset is embedded in the `Document` object that holds it (ADR-0211), so two
  documents holding equal asset values store that asset's bytes once in each document object. Equal `Document` objects
  are written once per store (INV-PER-001).
- **Asset deleted and re-added with the same content.** The re-added asset has a new id, because DATA REQ-DATA-001 forbids
  reusing an id, so its `Document` object holds a new asset value under that new id. Equal object hashes arise only for
  equal ids and equal content.
- **Two sprites with equal cels.** Equal cel buffers are one `CelBuffer` object, written once per store, and are shared
  by every sprite that holds them (ADR-0872).
[checks: AC-PER-686.1, AC-PER-686.2, AC-PER-686.3, AC-PER-686.4]

### REQ-PER-680 — Kind-1 body encoding of the project registry
- **Statement:** The kind-1 body of a ProjectRoot lists its fields in struct order under the rows of `data-model/serialization.md` section 2; its object is `object.bytes(1, body)` and its ContentHash is `hash_object` of it; a map entry of a key that the map does not hold encodes to no bytes.
- **Priority:** must

#### AC-PER-680.1 — Field order and object hash
- **Criterion:** For every ProjectRoot the kind-1 body encodes `id`, the scope reference, then the `documents`, `branches`, `id_counters` and `pins` maps and sets, each as a list in its key order, and its ContentHash is `hash_object(object.bytes(1, body))`. Fails when a field is encoded at another position, a map list is not in key order, or the hash is taken over other bytes.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(project_root.encoded_fields() == ["id", "scope", "documents", "branches", "id_counters", "pins"])
    & all(R, project_root, holds(array.all(project_root.map_key_orders(R), L => list_in_key_order(L))))
    & all(R, project_root, holds(project_root.object_hash(R) == hash_object(object.bytes(1, project_root.bytes(R))))).
evidence := [static("field order of ProjectRoot against data-model serialization section 2"), universal, universal].
```

#### AC-PER-680.2 — Absent map key encodes to no bytes
- **Criterion:** For every map of a ProjectRoot and every key that the map does not hold, the entry encodes to no bytes (`array.empty()`). Fails when such an entry encodes any byte.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, root_map_case, holds((\+ map.has(map_of(C), key_of(C)))) => holds(root.map_entry(map_of(C), key_of(C)) == array.empty())).
evidence := universal.
```

### REQ-PER-681 — Stored forms of sprites, cel buffers, tiles and references
- **Statement:** A sprite is stored as kind-20 StoredSprite whose Image cels hold the 32-byte reference of their CelBuffer; a cel buffer is kind-22 StoredPixelBuffer; a tile is kind-18 PixelTile; Tileset buffers stay inline; every stored reference is the hash_object of the bytes of the object it names.
- **Priority:** must

#### AC-PER-681.1 — Sprite and image cel
- **Criterion:** For every sprite the stored object is kind 20 and each Image cel encodes as variant index 0 followed by the 32-byte reference to its CelBuffer. Fails when the object kind differs or an Image cel encodes other bytes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Sp, sprite_case, holds(sprite_object_kind(Sp) == 20 and array.all(image_cels(Sp), C => stored_cel.content_bytes(C) == canon.join([canon.varint(0), canon.hash(cel_buffer.hash(cel_buffer_of(C)))])))).
evidence := universal.
```

#### AC-PER-681.2 — Tileset buffers stay inline
- **Criterion:** For every Tileset the PixelBuffer values stay inline under the derived encoder, and no Tileset buffer is replaced by a reference. Fails when a Tileset buffer is encoded as a reference or differently from the derived encoder.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ts, tileset_case, holds(tileset_stored_form(Ts) == tileset_derived_encoding(Ts))).
evidence := universal.
```

#### AC-PER-681.3 — Cel buffer object
- **Criterion:** For every pixel buffer the stored object is kind 22 with the fields mode, width, height and tiles in that order; the tiles are the non-empty ones in ascending TileCoord order, each a reference to a kind-18 PixelTile. Fails when a field is missing or out of order, an empty tile is stored, the coordinates are not ascending, or a reference is not kind 18.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, pixel_buffer_case, holds(cel_buffer_object_kind(B) == 22 and stored_pixel_buffer.fields() == ["mode", "width", "height", "tiles"] and array.all(stored_tile_coords(B), K => tile_is_non_empty(B, K)) and tile_coords_ascending(B) and array.all(stored_tile_refs(B), R => object_ref_kind(R) == 18))).
evidence := universal.
```

#### AC-PER-681.4 — Pixel tile object
- **Criterion:** For every RAS tile the stored PixelTile is kind 18 with exactly one field `payload` holding the canonical encoding of the RAS Tile. Fails when the kind differs, the field list is not `payload`, or the payload is not the canonical encoding.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, ras_tile_case, holds(pixel_tile_object_kind(T) == 18 and pixel_tile.fields() == ["payload"] and pixel_tile_payload(T) == canon.bytes(canon.encode.Tile(tile_of(T))))).
evidence := universal.
```

#### AC-PER-681.5 — Every stored reference is the object hash
- **Criterion:** For every stored object, each reference to it is hash_object of object.bytes(kind, body) of that object. Fails when a reference differs from that hash.
- **Verification:** property
- **Class:** exact

```formal
statement := all(X, stored_object_case, holds(object_ref_hash(X) == hash_object(object.bytes(stored_kind(X), stored_body(X))))).
evidence := universal.
```

### REQ-PER-682 — Registry root, branch heads, document references and outgoing sets
- **Statement:** A revision's root is the content hash of its ProjectRoot; branch heads are not in the root, and every registry-projection change changes it; a project opens only when each stored outgoing set matches its derivation; referrers are found from the outgoing sets, and the root holds no reference index.
- **Priority:** must

#### AC-PER-682.1 — Revision root is the ProjectRoot hash
- **Criterion:** For every revision, Revision::root equals the content hash of the ProjectRoot of that revision. Fails when a revision names a root whose hash differs from the object hash of its ProjectRoot.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Rv, revision_case, holds(revision_root(Rv) == project_root.object_hash(revision_registry(Rv)))).
evidence := universal.
```

#### AC-PER-682.2 — Heads outside the root, registry changes inside it
- **Criterion:** For every change of branch heads only, the root hash is unchanged; for every change of the registry projection (scope, document references, branch definitions, id counters, pins) the root hash changes. Fails when a head-only change alters the root hash or a registry change leaves it unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, head_change_case, holds(project_root.hash(after(C)) == project_root.hash(before(C))))
    & all(C, registry_change_case, holds(project_root.hash(after(C)) \== project_root.hash(before(C)))).
evidence := [universal, universal].
```

#### AC-PER-682.3 — Open refuses an outgoing mismatch
- **Criterion:** Opening a project whose stored outgoing set of one document differs from the set derived from its content and the locator is refused with err:store.corrupt, reason outgoing_mismatch and details document, and the project does not become open. Fails when the project opens, or the refusal carries another code, reason or detail name.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), outgoing_set_altered(document(2))].
do := [project_open()].
expect := [error_code == "store.corrupt", error_reason == "outgoing_mismatch", error_detail_name == "document", project_is_open == false].
```

#### AC-PER-682.4 — Validation reports the same derivation
- **Criterion:** After the stored outgoing set of document(2) is altered, qry:validate.project reports an INV-DATA-033 issue for document(2) that matches the derivation the open uses. Fails when the report names another document or an issue that differs from the open's derivation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), outgoing_set_altered(document(2))].
do := [qry_validate_project()].
expect := [issue_invariant(1) == "INV-DATA-033", issue_document(1) == document(2), issues_match_open_derivation == true].
```

#### AC-PER-682.5 — Referrers from outgoing sets, no root index
- **Criterion:** For every project and document, the referrers of the document are exactly the documents whose outgoing set holds it, and the registry root holds no reference index. Fails when a referrer is missing or extra, or the root holds a reference index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, referrer_case, holds(referrers_of(C) == documents_with_outgoing(C, target(C))))
    & all(C, referrer_case, holds((\+ root_has_reference_index(registry(C))))).
evidence := [universal, universal].
```

### REQ-PER-683 — Pinned derived objects: kinds, pin set, pin command, release and limit
- **Statement:** The only kind version 1 pins is BakedChannels, named by an ANI Recorded driver; pins form a hash-ordered set in ProjectRoot; a pin command records one Registry revision on the project branch with no undo entry; a pin is released once no document names its hash; pins are limited to MAX_PINS_PER_PROJECT.
- **Priority:** must

#### AC-PER-683.1 — A referenced derived object stays pinned
- **Criterion:** A BakedChannels object named by a Recorded driver survives project.compact while the driver exists, and is absent at the next compaction after the driver is removed. Fails when the object is missing while referenced, or still present after the driver and its pin are gone.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_recorded_driver("H1"), pin_of("H1")].
do := [project_compact(), remove_recorded_driver("H1"), project_compact()].
expect := [store_has_object_after_compact(1, "H1") == true, store_has_object_after_compact(3, "H1") == false].
```

#### AC-PER-683.2 — Only BakedChannels is pinned in version 1
- **Criterion:** The one kind that version 1 pins is BakedChannels. Fails when any other kind is pinned or BakedChannels is not pinned.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(pinned_kinds_version_1() == [baked_channels_kind()]).
evidence := concrete.
```

#### AC-PER-683.3 — Second pin of a held hash changes nothing
- **Criterion:** Pinning a hash that the pin set already holds leaves the set and its encoding unchanged, and the pins are ordered by hash. Fails when a second pin changes the set or its bytes, or the set is not ordered by hash.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pin_insert_case, holds(pins_after_second_pin(C) == pins_after_first_pin(C) and pin_encoding_after_second_pin(C) == pin_encoding_after_first_pin(C) and pins_ordered_by_hash(pins_after_first_pin(C)))).
evidence := universal.
```

#### AC-PER-683.4 — Pin command records one Registry revision
- **Criterion:** Every cmd:sim.pin_baked writes the BakedChannels object, adds its reference to pins, and records one Registry revision on the project branch with undoable = false and no undo entry. Fails when the command records no revision, records another kind or branch, records an undoable revision, or adds an undo entry.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pin_command_case, holds(array.len(revisions_added(C)) == 1 and revision_kind(only_revision(C)) == Registry() and revision_branch(only_revision(C)) == project_branch() and revision_undoable(only_revision(C)) == false and undo_entries_added(C) == 0 and object_written(C) == baked_channels_object(C) and array.any(pins_after(C), Same(object_ref_of(C))))).
evidence := universal.
```

#### AC-PER-683.5 — Agent envelope pin
- **Criterion:** An agent envelope's pin is recorded the same way as a command's pin: it creates no undo entry, changes no document value, and no document of main differs before promotion. Fails when it adds an undo entry, changes a document value, or any document of main differs before promotion.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [agent_session(), project_at_head("H0")].
do := [agent_envelope_pin("H1")].
expect := [undo_entries_added == 0, document_values_changed == 0, main_documents_differing_before_promotion == 0, pin_recorded_as_registry_revision == true].
```

#### AC-PER-683.6 — Repeat pin changes nothing
- **Criterion:** Pinning a hash that pins already holds leaves the root hash unchanged and records no revision. Fails when the root hash changes or a revision is recorded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pin("H1")].
do := [cmd_sim_pin_baked("H1")].
expect := [root_hash_after == root_hash_before, revisions_recorded == 0].
```

#### AC-PER-683.7 — Release of pins no document names
- **Criterion:** After a revision, a pin of the prior state is still in pins exactly when a document of the resulting root names its hash or the same command adds it. Fails when a pin that no document names survives without being added by the same command, or a named pin is dropped.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, release_case, holds(array.all(pins_before(C), H => (array.any(pins_after(C), Same(H)) == (array.any(named_hashes(C), Same(H)) or H == added_pin_hash(C)))))).
evidence := universal.
```

#### AC-PER-683.8 — Revision moving only other state keeps named pins
- **Criterion:** For a revision that moves only other state, every pin that a document still names is kept. Fails when such a pin is dropped.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, other_state_case, holds(array.all(pins_before(C), H => (array.any(named_hashes(C), Same(H)) -> array.any(pins_after(C), Same(H)) ; true)))).
evidence := universal.
```

#### AC-PER-683.9 — Unnamed pin survives until the first later revision
- **Criterion:** A pin that no document names yet is present in the revision that records it and absent after the first later revision. Fails when it is absent in its own revision or still present after the next revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, unnamed_pin_case, holds(array.any(pins_after_revision(C), Same(pin_hash(C))) and (\+ array.any(pins_after_next_revision(C), Same(pin_hash(C)))))).
evidence := universal.
```

#### AC-PER-683.10 — Pin limit
- **Criterion:** A pin command on a project that already holds MAX_PINS_PER_PROJECT pins is refused with err:project.pin_limit and detail limit, and the pin count stays at MAX_PINS_PER_PROJECT. Fails when the command succeeds, or refuses with another code or detail name.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_pins(limit.max_pins_per_project)].
do := [cmd_sim_pin_baked("H_new")].
expect := [error_code == "project.pin_limit", error_detail_name == "limit", pin_count == limit.max_pins_per_project].
```

### REQ-PER-684 — What the store holds: kinds and derived data
- **Statement:** Generated nodes, generator outputs, canonical renders, simulation runs and compiled exports are never stored; kinds 5 to 15 belong to DATA and kinds 23 to 65535 are reserved for other owners; kind 4 is never assigned; an unregistered kind is refused on read.
- **Priority:** must

#### AC-PER-684.1 — Derived data never reaches the store
- **Criterion:** After a project with generated nodes, generator outputs, a canonical render, a simulation run and a compiled export is saved, the store holds none of them and holds the authored and baked nodes. Fails when any derived item is stored, or an authored or baked node is missing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_generated_nodes(3), generator_outputs_cached(), canonical_render_cached(), simulation_run_cached(), compiled_export_cached()].
do := [project_save()].
expect := [stored_generated_nodes == 0, stored_generated_node_components == 0, stored_generator_outputs == 0, stored_canonical_renders == 0, stored_simulation_runs == 0, stored_compiled_exports == 0, stored_authored_and_baked_nodes_present == true].
```

#### AC-PER-684.2 — Kind ranges and owners
- **Criterion:** For every kind number, kinds 5 to 15 are owned by DATA and kinds 23 to 65535 are reserved for other owners. Fails when a kind in 5 to 15 has another owner, or a kind in 23 to 65535 is owned by DATA or PER.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, u16, ((holds(5 =< K and K =< 15) => holds(kind_owner(K) == Data())) & (holds(23 =< K and K =< 65535) => holds(kind_owner(K) == OtherOwner())))).
evidence := exhaustive.
```

#### AC-PER-684.3 — Kind 4 is never assigned
- **Criterion:** Kind 4 is never assigned, and an envelope of kind 4 is refused with err:validate.decode_failed and reason unregistered_kind. Fails when kind 4 is assigned, or the envelope is accepted or refused with another code or reason.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(kind_assigned(4) == false and decode_outcome(kind_envelope(4)) == Err("validate.decode_failed") and decode_reason(kind_envelope(4)) == "unregistered_kind").
evidence := concrete.
```

#### AC-PER-684.4 — Reading an unregistered kind
- **Criterion:** Reading an object envelope of the unregistered kind 30 returns err:validate.decode_failed with reason unregistered_kind before any body decoder runs. Fails when the read returns another code or reason, or a body decoder runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [object_envelope_of_kind(30)].
do := [read_object(object_envelope_of_kind(30))].
expect := [error_code == "validate.decode_failed", error_reason == "unregistered_kind", body_decoder_runs == 0].
```

### REQ-PER-685 — Platform, security and resource bounds of stored objects
- **Statement:** Object bytes are identical on native and wasm32 and hash with BLAKE3-256 on both; object bytes contain no file-system paths or tokens; objects are validated on read; a decoded Document and a ProjectRoot stay within the DATA and registry limits.
- **Priority:** must

#### AC-PER-685.1 — Native objects read on wasm32
- **Criterion:** Objects produced natively are read on wasm32 with byte-identical bytes, and the hash of each is BLAKE3-256 on both platforms. Fails when a byte differs, the hash algorithm differs on either platform, or a native object is not read on wasm32.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [objects_produced_natively(), project_saved_natively()].
reference := "wasm32".
expect := [object_bytes_equal == true, hash_algorithm == "BLAKE3-256", objects_read_on_wasm32 == true].
tolerance := exact.
```

#### AC-PER-685.2 — No paths or tokens in object bytes
- **Criterion:** A project saved from two different file-system paths with an active session token has object bytes that contain neither the path nor the token. Fails when any object byte string contains a path or the token.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_saved_from_path(path_fixture(1)), project_saved_from_path(path_fixture(2)), session_with_token(token_fixture(1))].
do := [project_save()].
expect := [object_bytes_contain_path == false, object_bytes_contain_token == false].
```

#### AC-PER-685.3 — Malicious store values refused on read
- **Criterion:** Reading an object from a store whose content holds an invalid domain value refuses it through the owner's validator, and the value never enters the project. Fails when the invalid value is accepted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_object(invalid_domain_value_fixture(1))].
do := [project_open()].
expect := [value_refused_on_read == true, invalid_value_in_project == false].
```

#### AC-PER-685.4 — Bounds of a decoded Document
- **Criterion:** The decoder refuses with `err:validate.decode_failed` a stored `Document` that exceeds any of `MAX_ASSETS_PER_DOCUMENT`, `MAX_NODES_PER_ASSET`, `MAX_CHILDREN_PER_NODE`, `MAX_TREE_DEPTH`, `MAX_NAME_BYTES`, `MAX_DOC_DESCRIPTION_BYTES`, `MAX_OBJECT_BYTES` or `MAX_DECODE_DEPTH`, and accepts one exactly at each of them; the child `ObjectRef` lists are bounded by `MAX_ASSETS_PER_DOCUMENT` (assets of a document) and `MAX_CHILDREN_PER_NODE` (nodes of a node) (ADR-1643 item 36). Fails when a document over a limit decodes, or one at a limit is refused.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, document_limit_case,
        holds(document.exceeds_a_limit(D) => decode.document(D) == Err("validate.decode_failed")))
    & all(D, document_limit_case,
        holds((\+ document.exceeds_a_limit(D)) => result.is_ok(decode.document(D)))).
evidence := [exhaustive, exhaustive].
```

#### AC-PER-685.5 — Registry bounds by construction
- **Criterion:** For every registry built by project_root.registry, the branch definitions do not exceed MAX_BRANCHES_PER_PROJECT, the document references do not exceed MAX_DOCUMENTS_PER_PROJECT, and the encoded ProjectRoot stays below OBJECT_BYTES_MAX. Fails when any of the three bounds is exceeded.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, registry_case, holds(map.size(branches(registry(C))) =< limit.max_branches_per_project and map.size(documents(registry(C))) =< limit.max_documents_per_project and array.len(project_root.bytes(registry(C))) =< limit.object_bytes_max)).
evidence := universal.
```

### REQ-PER-686 — Empty tiles, asset embedding and shared cel buffers
- **Statement:** A tile whose values are all transparent is not stored; assets are embedded in and stored once per document object; a re-added asset has a new id, and equal object hashes arise only for equal ids and content; equal cel buffers are one CelBuffer object per store, shared by every sprite that holds them.
- **Priority:** must

#### AC-PER-686.1 — Transparent tiles are not stored
- **Criterion:** For every pixel buffer, each tile whose values are all transparent is absent from the stored tiles, and a buffer with no tiles stores an empty tiles map. Fails when a transparent tile's coordinate is stored or a tileless buffer stores a non-empty tiles map.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, pixel_buffer_case, holds(array.all(tiles_of(B), T => (all_transparent(T) -> (\+ array.any(stored_tile_coords(B), Same(coord_of(T)))) ; true)) and (buffer_has_no_tiles(B) -> map.size(stored_tiles(B)) == 0 ; true))).
evidence := universal.
```

#### AC-PER-686.2 — Equal assets are stored once in each document object
- **Criterion:** For every pair of documents holding equal asset values, each document object stores that asset's bytes exactly once. Fails when either document object stores the bytes other than once.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, two_document_case, holds(asset_byte_copies(document_object(C, first_document(C)), asset_value(C)) == 1 and asset_byte_copies(document_object(C, second_document(C)), asset_value(C)) == 1)).
evidence := universal.
```

#### AC-PER-686.3 — Re-added asset gets a new id; equal hashes mean equal objects
- **Criterion:** A re-added asset with the same content has a new id, held by its Document object under that id, and two objects with equal hashes have equal ids and equal content. Fails when the re-added asset keeps the old id, or two objects with equal hashes differ in id or content.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, readd_case, holds(asset_id(readded_asset(C)) \== asset_id(removed_asset(C)) and array.any(asset_ids_in(document_object(C)), Same(asset_id(readded_asset(C))))))
    & all(P, object_pair_case, holds((object_hash(first_object(P)) \== object_hash(second_object(P))) or (object_id(first_object(P)) == object_id(second_object(P)) and object_content(first_object(P)) == object_content(second_object(P))))).
evidence := [universal, universal].
```

#### AC-PER-686.4 — Equal cel buffers are one shared object per store
- **Criterion:** For every store holding equal cel buffers in two sprites, one CelBuffer object is written for them and every sprite that holds them references it. Fails when the object is written more than once per store or a holding sprite does not reference it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, equal_cel_case, holds(cel_buffer_objects_written(C) == 1 and array.all(sharing_sprites(C), Sp => array.any(referenced_cel_buffer_hashes(Sp), Same(cel_buffer_hash(C)))))).
evidence := universal.
```

## 10. Testing

TEST-PER-001 to TEST-PER-004 and TEST-PER-107 in `tests.md`.

### TEST-PER-680 — Kind-1 encoding suite
- **Verifies:** AC-PER-680.1, AC-PER-680.2
- **Method:** static-analysis of the ProjectRoot field order; property tests of the registry object hash and of absent map entries.

### TEST-PER-681 — Stored forms suite
- **Verifies:** AC-PER-681.1, AC-PER-681.2, AC-PER-681.3, AC-PER-681.4, AC-PER-681.5
- **Method:** property tests of the stored sprite, tileset, cel buffer, pixel tile and stored reference forms.

### TEST-PER-682 — Registry root and outgoing suite
- **Verifies:** AC-PER-682.1, AC-PER-682.2, AC-PER-682.3, AC-PER-682.4, AC-PER-682.5
- **Method:** property tests of the root hash and of referrers; integration tests of the open refusal and of the validation report.

### TEST-PER-683 — Pin suite
- **Verifies:** AC-PER-683.1, AC-PER-683.2, AC-PER-683.3, AC-PER-683.4, AC-PER-683.5, AC-PER-683.6, AC-PER-683.7, AC-PER-683.8, AC-PER-683.9, AC-PER-683.10
- **Method:** integration tests of compaction after driver removal, the agent envelope pin, the repeat pin and the pin limit; formal properties of the pin set, the pin command and release.

### TEST-PER-684 — Kinds and derived data suite
- **Verifies:** AC-PER-684.1, AC-PER-684.2, AC-PER-684.3, AC-PER-684.4
- **Method:** integration test of a save with derived data present; exhaustive check of the kind ranges; unit check of kind 4; integration test of an unregistered kind read.

### TEST-PER-685 — Platform, security and bounds suite
- **Verifies:** AC-PER-685.1, AC-PER-685.2, AC-PER-685.3, AC-PER-685.4, AC-PER-685.5
- **Method:** conformance run of native objects read on wasm32; integration tests of paths, tokens and read validation; property test of registry bounds. AC-PER-685.4 has no block until its question is answered.

### TEST-PER-686 — Tiles, assets and shared cels suite
- **Verifies:** AC-PER-686.1, AC-PER-686.2, AC-PER-686.3, AC-PER-686.4
- **Method:** property tests of transparent tiles, asset embedding, re-added assets and shared cel buffers.

## 11. Acceptance criteria

REQ-PER-001 to REQ-PER-004 (§3, §4), REQ-PER-107 (§3) and INV-PER-001 to INV-PER-003 (§5).

## References

- BLAKE3 specification and test vectors, https://github.com/BLAKE3-team/BLAKE3-specs
- postcard wire format, https://postcard.jamesmunns.com/wire-format
- DATA `data-model/serialization.md`, `data-model/identity.md` (this repository)
