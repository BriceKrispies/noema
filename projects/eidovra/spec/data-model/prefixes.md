# Id prefix table

Owner: DATA. Every entity type implements `IdKind` with one row of this table (REQ-DATA-006).
A text id is `<prefix>_<26 Crockford characters>` (identity.md §2), so every id is 30 bytes long.

## 1. Table

Owner column names the directory whose spec defines the type. DATA owns the trait and the table;
each owner's crate implements `IdKind` for its own types with the prefix shown.

| Prefix | Rust type | Owner | Meaning |
|---|---|---|---|
| `prj` | `Project` | DATA | Project container |
| `doc` | `Document` | DATA | Document (unit of tabs, branches and saves) |
| `ast` | `Asset` | DATA | Semantic asset (node tree with components) |
| `nod` | `Node` | DATA | Node of an asset tree |
| `rbd` | `RenderBinding` | REN | Asset view bound to a sprite (stored by DATA in `Document::render_bindings`) |
| `spr` | `Sprite` | PXL | pixel editor-compatible sprite |
| `frm` | `Frame` | PXL | Sprite frame |
| `lay` | `Layer` | PXL | Sprite layer |
| `cel` | `Cel` | PXL | Cel (layer content in one frame) |
| `tag` | `Tag` | PXL | Animation tag of a sprite |
| `slc` | `Slice` | PXL | Slice |
| `tls` | `Tileset` | PXL | Tileset |
| `tlm` | `Tilemap` | PXL | Tilemap |
| `brs` | `Brush` | PXL | Brush |
| `gde` | `Guide` | PXL | Sprite guide (added by rulings-r1 R3.5; DEF-DATA-R1-401) |
| `pal` | `LibraryPalette` | RAS | Named palette of the project library. `Palette` is a value with no id and no prefix (`raster/palette.md` §6.3; DEF-DATA-R7-204, DEF-DATA-R7-750) |
| `gin` | `GeneratorInstance` | SYN | Authored instance of a generator in a document |
| `gen` | `Generator` | SYN | Generator definition in a project library |
| `gnd` | `GenNode` | SYN | Generator graph node (addressed by `GenNodeKey` inside its graph) |
| `vst` | `VariationSet` | SYN | Variation set of generator outputs |
| `scn` | `Scene` | ENV | Scene placing asset instances |
| `sob` | `SceneObject` | ENV | Placed object inside a scene |
| `ter` | `Terrain` | ENV | Terrain |
| `bio` | `Biome` | ENV | Biome |
| `sct` | `ScatterRule` | ENV | Scatter rule (a `DerivationRoot` of scattered instances, identity.md §3) |
| `clp` | `Clip` | ANI | Animation clip |
| `chn` | `Channel` | ANI | Animation channel |
| `kfr` | `Keyframe` | ANI | Keyframe |
| `anl` | `AnimLayer` | ANI | Animation layer |
| `asm` | `AnimStateMachine` | ANI | Animation state machine |
| `aev` | `AnimEvent` | ANI | Animation event |
| `bon` | `Bone` | RIG | Bone (`BoneId` is `Id<Bone>`) |
| `sck` | `Socket` | RIG | Attachment socket |
| `col` | `Collider` | PHY | Collider |
| `cns` | `Constraint` | PHY | Physical constraint |
| `mat` | `Material` | ART | Material in a project library |
| `crp` | `ColorRamp` | ART | Colour ramp |
| `pat` | `Pattern` | ART | Procedural pattern |
| `ovl` | `OverrideLayer` | EDIT | Manual override layer |
| `cfl` | `Conflict` | EDIT | Conflict between an override and regenerated data |
| `exp` | `ExportProfile` | EXP | Export profile |
| `rev` | `Revision` | PER | Revision (snapshot root in the DAG) |
| `brn` | `Branch` | PER | Branch (named ref) |
| `ckp` | `Checkpoint` | PER | Checkpoint |
| `ags` | `AgentSession` | MCP | Agent session |
| `cgr` | `CapabilityGrant` | SEC | Capability grant |
| `bkl` | `BakeLink` | SYN | Link from a baked cel to the generator instance that produced it (`synthesis/procedural/bake.md`; WG-6849-gen-1) |
| `cpr` | `CameraPreset` | REN | Camera preset in the project library (`rendering/pixel-3d.md`) |
| `lpr` | `LightingPreset` | REN | Lighting preset in the project library (`rendering/material-lighting.md`) |
| `dst` | `DirectionalSet` | REN | Directional sprite set (bindings with integer yaw, `rendering/pixel-3d.md`) |
| `rrf` | `RenderReference` | REN | Render reference layer of a sprite (`rendering/pixel-3d.md`) |
| `mgr` | `MaterialGroup` | REN | Material group of channel layers (`rendering/material-lighting.md`) |
| `cin` | `ClipInstance` | ANI | Clip instance on the unified timeline (`animation/unified-timeline.md`) |
| `mrk` | `TimelineMarker` | ANI | Timeline marker (`animation/markers-audio.md`) |
| `aud` | `AudioAsset` | ANI | Content-addressed audio asset in `Libraries.audio` |
| `apl` | `AudioPlacement` | ANI | Placement of an audio asset on a clip |
| `tlp` | `Timelapse` | ANI | Timelapse recording: pinned revisions, no pixels (`animation/paint-timelapse.md`) |
| `bcn` | `BoneConstraint` | RIG | Bone constraint in `Skeleton.constraints` (`rigging/constraints.md`) |
| `slt` | `Slot` | RIG | Equipment slot (`rigging/outfits.md`) |
| `oft` | `SkinSet` | RIG | Skin set (outfit) (`rigging/outfits.md`) |
| `tly` | `TileLayer` | ENV | Tile layer of a scene (`environments/tile-layers.md`) |
| `tkt` | `TileKit` | ENV | Tile kit of a document (`environments/tile-rules.md`) |
| `ext` | `ExternalLink` | PER | Link from a document to an external file (`persistence/external-changes.md`) |
| `epl` | `ExportPipeline` | EXP | Export pipeline of a project (`export/pipelines.md`) |
| `ats` | `AtlasSet` | EXP | Multi-atlas set (`export/multi-atlas.md`) |
| `syn` | `SyncTarget` | EXP | Engine sync target (`export/engine-sync.md`) |

### 1.1 Prefixes not allocated

These prefixes are reserved and no row may use them. Each names a concept that is a value, is embedded in its owner, or
is content-addressed, or is a component addressed by node and key, so it has no authored identity (rulings-r1 R3.5; `camera.md` §1 for `cam`; ADR-0217 for `lit`; ADR-0203 for `phy`).

| Prefix | Would name | Why not allocated | Decided by |
|---|---|---|---|
| `crv` | `AnimCurve` | A segment interpolation value embedded in its `Keyframe` (ANI `model.md` §1) | rulings-r1 R3.5; ANI CI-ANI-02 |
| `pmt` | `PhysicalMaterial` | A value embedded in `PhysicsBody` (PHY) | rulings-r1 R3.5; PHY `_interfaces.md` item 2 |
| `ffd` | `ForceField` | A value embedded in the simulation configuration (PHY) | rulings-r1 R3.5; PHY `_interfaces.md` item 2 |
| `srn` | `SimRecording` | Content-addressed by the hash of its recording (PHY) | rulings-r1 R3.5; PHY `_interfaces.md` item 2 |
| `cam` | `Camera` | A value stored inline in `RenderBinding::camera` (REN) | ADR-0217; `rendering/camera.md` §1 |
| `lit` | `Light` | No owner defines a light entity; the key light is `ArtDirection.light` (ADR-0417) | ADR-0217; `rendering/_interfaces.md` contract issue 1 |
| `phy` | `PhysicsDefaults` | A component payload on an asset's root node, addressed by node and key (ADR-0203), not an identified entity | ADR-0203; DEF-DATA-R2-550 |

Types that are not entities and have no row: `Component`, `ComponentKey`, `Provenance`,
`DerivationKey`, `DerivationRoot`, `SemanticTag`, `SemanticKey`, `DocumentMetadata`, `ProjectState`, `NodeTransform`,
`Transform`, `Affine3`, `Vec3`, `Quat`, `Geometry`, `PixelSurface`, `SkinWeights`, `ViewSpec`, `FrameRange`,
`RenderSource`, `Command` enums, `Effect`, `Timestamp`, `ContentHash`, `ReplicaId`, `DocumentKind`, `AssetName`,
`NodeName`, `AssetLocator` (derived, not stored), `BranchTable` (PER, a value in `ProjectState`), and the payload or
value types that no stored id names: `Skeleton` (the payload of the `Skeleton` component, RIG), `IkChain` and
`ContactPoint` (values inside RIG's Skeleton payload), `PhysicsBody` (the payload of the `PhysicsBody` component, PHY)
and `ArtDirection` (held by value in `Project::art_direction` and `Document::art_direction`, ART). Their rows were
removed under DEF-DATA-R1-016: none of them is stored under its own id, so the table is a bijection with the stored
entities. If an owner later needs one of them addressable, it is requested as a new row through a deficiency against
DATA, as §3 states.

Entity types in a component payload are referenced by id. A `Skeleton` component stores
`OrdMap<Id<Bone>, Bone>`, a `Sockets` component stores `OrdMap<Id<Socket>, Socket>` and a
`Colliders` component stores `OrdMap<Id<Collider>, Collider>`. `Id<Bone>` is the same type as
RIG's `BoneId`; no second bone id type exists.

## 2. Table rules

### INV-DATA-002 — Prefix table is a bijection for entity types

- **Statement:** For every entity type `T` implementing `IdKind`, `T::PREFIX` appears in the table exactly once and the row's Rust type is `T`. Every row's type implements `IdKind`. Two different types never share a prefix. No prefix listed in §1.1 appears in the table.
- **Verification:** unit

```formal
statement := all(T, id_kind_type, holds(prefix.table_count(prefix_of_type(T)) == 1 and prefix.row_type(prefix_of_type(T)) == T))
    & all(R, prefix_row, holds(id_kind.implemented_by(row_type(R))))
    & all(R1, prefix_row, all(R2, prefix_row, holds(prefix(R1) == prefix(R2)) => holds(row_type(R1) == row_type(R2))))
    & all(P, reserved_prefix, holds((\+ array.contains(prefix.table_prefixes, P)))).
evidence := [exhaustive, exhaustive, exhaustive, exhaustive].
```

## 3. Change procedure

A new entity type is added by a new row in §1 through a deficiency against DATA (`subsystem: DATA`).
Renaming a prefix is forbidden: ids are persisted, so a prefix is permanent once any project has
written it. A type that is retired keeps its row, marked `retired` in the Meaning column. A prefix of §1.1 becomes
allocated only by a new row through the same procedure, and only if its concept becomes an identified entity.
