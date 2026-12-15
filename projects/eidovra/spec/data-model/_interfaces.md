# DATA interfaces: what DATA provides, what it consumes, and contract issues

Owner: DATA. This file is the only place where DATA names types, commands and error codes owned by another area.
Every name below is used in `data-model/` as plain Rust text (not as an `type:`, `cmd:` or `err:` identifier) unless
the owner has already defined it, so the validator does not report it as dangling. Each owner must define the listed
names in its own directory; when it does, nothing in DATA changes.

## Provides

| Name | Used by | Defined in |
|---|---|---|
| `Id<T>`, `IdKind`, `Origin`, `IdParseError` | every area | identity.md §1 |
| `ReplicaId`, `ReplicaError`, `alloc_authored` | ARCH (envelope), PER (branches), every command | identity.md §4 |
| `ContentHash`, `Timestamp`, `TimestampError`, `SchemaVersion`, `CURRENT_SCHEMA` | PER, ARCH, EXP | identity.md §5 |
| `DerivationKey`, `DerivationRoot`, `Id::derived` (`SemanticKey` is SYN's, see Consumes) | SYN (generator instances), ENV (scatter rules), EDIT (bake) | identity.md §3 |
| `ProjectState`, `Project`, `Libraries`, `Document`, `DocumentKind`, `DocumentMetadata` | PER, ENV, REN, ANI, EDIT | project-document.md |
| `ProjectName`, `DocumentName`, `AssetName`, `NodeName`, `NameError` | UI, MCP | project-document.md §4 |
| `Asset`, `Node`, `NodeTransform`, `world_transforms` | GEO (transform use), RIG, PHY, ANI, REN, EXP, EDIT | asset-node.md |
| `Component`, `ComponentKey`, `Provenance`, `SemanticTag`, `SemanticTags`, `SemanticTagError`, `TagNamespace`, `Extension`, `SchemaId`, `SchemaIdError` | every component owner, EDIT, SYN | components.md |
| `DeletionPolicy`, `IdRemap` | EDIT, ENV, REN, EXP | references.md |
| `ObjectKind`, `ObjectHeader`, `ObjectEnvelope`, canonical encoder and decoder, stored forms of `Project` and `Document` | PER (object store), EXP, MCP | serialization.md §2 to §4.1 |
| `ValidationReport`, `ValidationIssue`, `IssueSeverity`, `RuleId` | every area that validates its payload | validation.md §1 |
| `ModelError` and its codes | ARCH (`From` into `CommandError`) | errors.md |
| `AssetCommand`, `NodeCommand`, `ComponentCommand`, `ValidateCommand`, `DataReceipt` | ARCH `Command` enum | operations.md §1.2, commands-*.md |
| `AssetQuery`, `NodeQuery`, `ComponentQuery`, `ValidateQuery` | ARCH `QueryRequest`, MCP, CLI | operations.md §3 |
| `MIN_SCALE`, `MAX_*` constants | every area that stores bounded data | limits.md |
| `AssetLocator`, `build_asset_locator`, `locate`, `AssetSummary`, `OpenProjects` (alias), `NameField::Description` | UI, MCP, ENV, DOM | project-document.md §1.2 to §1.3, operations.md §3, errors.md §1 |
| `IdKind::PREFIX` use in derivation (`Id::<T>::derived` hashes the prefix; ADR-0209, ADR-0214) | SYN, EDIT, RIG, PHY | identity.md §3.1 |
| Reference rows R01 to R14, R16, R17 to R23, R25 to R29, R31 to R37 (R15 and R24 withdrawn, ADR-0217; R30 withdrawn, rulings-r1 R9.1) | ENV, SYN, EDIT, REN | references.md §2 |
| Prefix table, including `gde` (Guide) and the list of unallocated prefixes | every owner of an entity type | prefixes.md §1, §1.1 |

## Consumes

| Owner | Identifier or name | What DATA needs from it |
|---|---|---|
| ARCH | `CommandEnvelope`, `ActorId` (`[a-z0-9][a-z0-9._-]{0,63}`), `Precondition`, `ExecutionMode`, `Effect`, `DomainEvent`, `CommandError`, `ErrorCode`, `PathSegment`, `ErrorDetails`, `QueryError`, `Command` enum (commands.md §1) | Envelope and error shapes; the `Command::Asset`, `Command::Node`, `Command::Component`, `Command::Validate` variants that wrap DATA's payload enums; the rule that the `validate` payload enum is uninhabited (ADR-0208). |
| ARCH | `cmd:app.*`, `cmd:txn.apply` | DATA commands run inside a transaction unchanged. |
| ARCH | `SessionState::open_projects: OrdSet<Id<Project>>`; the project-open gate that raises `err:validate.project_not_open` before dispatch (ADR-0210, project-document.md §1.2) | DATA's `ProjectState` has no open set. Commands on closed projects are refused by ARCH, not by DATA. |
| ARCH | `DerivedStore` slot for the `AssetLocator` cache keyed by the project's `ContentHash` (project-document.md §1.3) | DATA defines `AssetLocator`, `build_asset_locator` and `locate`; ARCH stores the cache. |
| PER | `BranchTable` (`persistence/revisions-branches.md` §4), a field of `ProjectState` (rulings-r1 R4.1, CI-PER-01) | `ProjectState::branches`; encoded in PER's project root object. |
| PER | `err:project.not_found`, `err:document.not_found`, `history.undo` restoring the previous revision, `Precondition::DocumentHead`, the object store, the migration chain, `ProjectRoot` field layout (kind 1), the open-set preference, `MAX_PROJECTS_PER_STATE` and `MAX_DOCUMENTS_PER_PROJECT` enforcement codes | Gates in operations.md §1; undo rule REQ-DATA-028; limits.md §1. |
| PER | Object kinds 16 to 21 (`persistence/object-model.md` §4.1) | Confirmed by DATA (CI-PER-03, ADR-0216 §5). PER's `ProjectRoot` lists `Document` objects by hash (serialization.md §4.1). |
| PER | The stored form of `Document`: PER's rule S3 replaces assets by references | Not adopted. The kind-3 body embeds assets (ADR-0211, ADR-0216 §1); PER conforms (DEF-PER-R2-130). |
| ENV | `Scene` (`scn`), `SceneObject` (`sob`), `ObjectContent`, `AssetRef`, `ScatterRule` (`sct`), `TerrainSource`, `ObjectOverride`, `Terrain`, `Biome`, and the `Scene` fields of `environments/model-scene.md` §3 | `Document::scenes`; references R17, R27 to R35, R36, R37 and INV-DATA-015. ENV cites the final rows R27 to R35 and `AssetLocator`, not `asset_index` or the R-ENV names (DEF-ENV-R2-130). ENV's `ScatterKey` is replaced by `DerivationRoot::ScatterRule` (rulings-r1 R3.2). |
| ENV | `Scene::lights` | Withdrawn (row R30). Lights are `SceneObjectKind::Light` scene objects (rulings-r1 R9.1); ENV must remove the field (raised as DEF-ENV-R3-140). |
| GEO | Transform limits `MIN_SCALE` 1e-8, `MAX_SCALE` 1e8, `MAX_TRANSLATION_M` 1e6, rotation tolerance `GEO_EPS_UNIT` 1e-12 (REQ-GEO-002; geometry/tolerances.md) | DATA adopts them exactly (ADR-0213). GEO owns the constants; DATA cites them. |
| GEO | `GEO_EPS_DET` (the determinant bound of `Affine3`) | The validity of `NodeTransform::Affine` (ADR-0215). |
| GEO | `Transform`, `Affine3`, `Quat`, `Vec3`, `Affine3::from_transform`, `Affine3::compose`, `Transform::validate` | World transforms, `NodeTransform::to_affine`, transform validation (asset-node.md §4, INV-DATA-008). |
| GEO | JSON form of `Vec2`, `Vec3`, `Quat`, `Transform`, `Affine3` (serialization.md §6 states it as DATA's rule) | GEO confirms the field and element order (DEF-GEO-R2-130). |
| GEO | `Geometry`: the node-local geometry payload, with the variants `Shape(Shape)`, `Mesh(MeshGeometry)` and `Planar(PlanarGeometry)` (`geometry/component.md`) | The `Component::Geometry` payload; defined by `geometry/component.md`. |
| PERF | Wall-clock budgets for `validate.asset` on a 65,536-node asset and for `world_transforms` | DATA states node-visit bounds (AC-DATA-034.4); time budgets are PERF's. |
| SYN | `GeneratorInstance` (`gin`) with fields `id`, `generator`, `version`, `overrides`, `seed`, `label` (instances-and-versioning.md §3); `Generator` (`gen`); `GenNodeKey` with a fixed canonical encoding; `GenerationOutput` | `DerivationKey`, `Document::generators`, `Libraries::generators`; R03, R18, R36. Parameter overrides are the `overrides` of the instance (rulings-r1 R6.11). |
| SYN | `SemanticKey`: SYN owns the type and its constructor (rulings-r1 R3.4). DATA stores its canonical text and decodes it through SYN's constructor (identity.md §3.2). | `DerivationKey::semantic_key`. SYN must define `type:SemanticKey` in its own directory (DEF-SYN-R2-130). |
| SYN | `GeneratorInstance` has no asset field; the mount link is `Asset::generator_mounts` (DATA R25, R26). SYN's commands that write a mount must refuse a second mount of one instance in a document (INV-DATA-032). | asset-node.md §2 and validation.md INV-DATA-032. |
| SYN, EDIT | `GenNodeKey` canonical encoding as bytes; the bake closure rule (copy every generated descendant as `Baked`, asset-node.md §7) | identity.md §3 and REQ-DATA-035. |
| ASE | `Sprite`, `Brush` (`spr`, `brs`), `Guide` (`gde`, a DATA row), and the sprite frame count | `Document::sprites`, `Libraries::brushes`, R14, INV-DATA-023. |
| ASE | `FrameRange` is not a DATA type. ASE frame, tag and cel payloads must use REN's inclusive `FrameRange` or an ASE type with a stated bound (project-document.md §3, DEF-DATA-R1-400) | DEF-ASE-R2-130. |
| RAS | `PixelSurface` (surface parameterization payload with an optional sprite id) | `Component::Surface`; R12. |
| RAS | `LibraryPalette` entity (prefix `pal`; `Palette` is a value with no id, `raster/palette.md` §6.3) | `Libraries::palettes` holds `OrdMap<Id<LibraryPalette>, LibraryPalette>` (DEF-DATA-R7-750). |
| ART | `ArtDirection` (defined, `rendering/art-direction/model.md`), `Material` entity (`mat`), `MaterialRef` payload struct (`material: Id<Material>`), `ColorRamp` (`crp`), `Pattern` (`pat`) | `Project::art_direction`, `Libraries`, `Component::MaterialRef`, R05, R22, R31. |
| RIG | `Skeleton` payload (with `OrdMap<Id<Bone>, Bone>` and joint limits), `Bone` entity (prefix `bon`; `BoneId` is an alias of `Id<Bone>`), `SkinWeights`, `Socket` entity (prefix `sck`) | `Component::Skeleton`, `Skin`, `Sockets`; R08, R09, R23. |
| PHY | `PhysicsBody` payload, `Collider` (`col`), `Constraint` (`cns`). `PhysicalMaterial`, `ForceField` and `SimRecording` are values or content-addressed and have no prefix (prefixes.md §1.1) | `Component::PhysicsBody`, `Colliders`, `Constraints`; R10, R11. PHY's run key is PHY's (DEF-PHY-R2-130). |
| ANI | `AnimationBinding` payload, `Clip` entity (`clp`), channel targets; `AnimCurve` is a value (`crv` not allocated) | `Component::AnimationBinding`; `RenderSource::Asset::clip`; R06, R07, R16. |
| ANI | Validation rules R-ANI-01 to R-ANI-14 and warnings R-ANI-W1, R-ANI-W2 (`animation/tests.md` §2), and the check `playback_refers_to_asset` (`animation/time.md` §4) with the error `err:anim.in_use` (DEF-DATA-R7-830, DEF-DATA-R7-831) | Confirmed by DATA. `qry:validate.asset` and `qry:validate.document` call the rules R-ANI-01 to R-ANI-14, R-ANI-W1 and R-ANI-W2 through INV-DATA-012 (operations.md §3, the two queries), and report them under ANI's rule ids. `cmd:asset.delete` calls `playback_refers_to_asset(session, document, asset)` first and refuses with `err:anim.in_use` (commands-asset.md step 2, AC-DATA-029.7). The referrer rules R-ANI-R1 and R-ANI-R2 are ANI's query `qry:clip.referrers`, not validation. |
| EDIT | DATA-1 of `editor/non-destructive/_interfaces.md` (DEF-DATA-R7-870) | Adopted. `cmd:asset.delete` and `cmd:node.delete` remove no override layer, entry or conflict; rows R19 and R20 are not cascades; `validate.document` accepts an orphan layer (validation.md INV-DATA-015, AC-DATA-029.6, AC-DATA-030.2). DATA has no `layers_hosting` function and no `err:override.host_in_use` (withdrawn, ADR-0519). |
| REN | `RenderBinding` (`rbd`) with fields `id`, `sprite`, `source: RenderSource`, `camera: Camera` (a value), `frame_range: FrameRange`, `output`; `RenderSource::Asset { asset, pose, clip, time }` and `RenderSource::Scene { scene, bands, time }`; `FrameRange { first, last }` (inclusive); `RenderLayer` payload; `ViewSpec` | `Document::render_bindings`; `Component::RenderLayer`; rows R13, R14, R16, R37 and INV-DATA-023. REN confirms that `Camera` is a value (`camera.md` §1) and that no `Light` entity exists (ADR-0217). |
| EXP | `ExportMeta` payload (`export/compile-pipeline.md`), `ExportProfile` (`exp`) | `Component::ExportMeta`, `Project::export_profiles`, `Document::export_profiles`; R21; `cmd:asset.set_export_metadata` (ADR-0218). The acceptance state that the compile gate reads is not in `ExportMeta` (EXP must add it, DEF-EXP-R2-130). |
| GRM | `SemanticKey` is SYN's type (rulings-r1 R3.4); GRM uses it and does not define its own | Part keys in grammar output. |
| MCP | `cmd:asset.set_export_metadata` (DATA command, ADR-0218); the tool-name rule `<namespace>_<verb>` (for example `asset_create`) and the CLI rule `eidovra <namespace> <verb>` | Surfaces in commands-*.md and operations.md §3 assume these names. MCP's `accepted` argument needs the EXP field (DEF-MCP-R2-130). |
| SEC | none | DATA has no capability checks; MCP permission checks apply before a command reaches the core (SEC). |
| UI | panel ids and menu ids for the outliner, inspector, viewport gizmos and document menu | The `Surfaces` entries of commands-*.md name the bindings in prose; UI replaces the prose with `ui:` identifiers. |
| PERF | budgets for `world_transforms`, `validate.asset` on the 65,536-node maximum | DATA states limits only; PERF states times. |
| VER | the test harness, fixture generators, conformance vector storage, and Noema's reference machine (ADR-0015) | tests.md assumes the names given there. |
| DOM | lifecycle requirements of the seven content categories | DOM consumes DATA's types and states the lifecycle on top of them. |

## Contract issues

0. **Duplicate or conflicting types in other areas (resolved).** `RenderBinding` and `FrameRange` are REN's; DATA defines
   neither. `SemanticKey` is SYN's (rulings-r1 R3.4). `ProjectState` gains `branches: BranchTable` (PER). The
   `FrameRange` in ASE's payloads is a separate concept and must not reuse the name (DEF-DATA-R1-400).

1. **Derived id construction (resolved by ADR-0214).** contracts §6.1 and rulings-r1 R3.1 state the BLAKE3 derive-key
   construction. identity.md §3.1 now uses `blake3::derive_key("eidovra.derived-id.v1", T::PREFIX || canonical key)`.
   ADR-0207 is superseded.

2. **The `validate` namespace has no commands (resolved by ADR-0208).** `ValidateCommand` is uninhabited; ARCH accepts
   an uninhabited payload for a query-only namespace.

3. **Stored generated content (no change).** contracts §3 says generated data is derived and materialized only by bake.
   DATA implements this as "the stored tree contains only authored and baked nodes" (ADR-0206). The effective-tree
   composition is named in EDIT and SYN documents.

4. **`ProjectState` asset index (resolved by ADR-0210).** The index is the derived `AssetLocator`, keyed by
   `(project, asset)`, cached by the project's `ContentHash`. Asset ids are unique within a project (INV-DATA-024).

5. **Geometry payload name (resolved).** GEO defines `Geometry` in `geometry/component.md`.

6. **Layer placement of the open set (resolved by ADR-0210).** `SessionState::open_projects` is ARCH's.

7. **Transform limits (resolved by ADR-0213).** DATA uses GEO's constants exactly.

8. **Stored transform variants (resolved by ADR-0215).** Rulings-r1 R4.7: `Node::transform` is `NodeTransform`, with
   affine validity defined by DATA.

9. **Stored forms of Project and Document (resolved by ADR-0216).** The kind-3 body embeds assets; the kind-2 body omits
   documents; kind 4 stays removed (CI-PER-07 closed). Sprites are stored as separate objects referenced by hash (rulings-r1 R9.2; serialization.md §4.1), which closes
   DEF-PER-R2-131 on the DATA side.

10. **Render bindings and value types (resolved by ADR-0217).** `Document::cameras` and `Document::lights` are removed.
    R15 and R24 are withdrawn; R16 and R37 are concrete. R30 (ENV scene lights) is withdrawn by rulings-r1 R9.1: there
    is no `Light` reference field, and lights are scene objects.

11. **Asset export metadata command (resolved by ADR-0218).** `cmd:asset.set_export_metadata` is defined; its acceptance
    field is open with EXP (DEF-EXP-R2-130).

12. **Unallocated prefixes (resolved by rulings-r1 R3.5 and ADR-0217).** `crv`, `pmt`, `ffd`, `srn`, `cam` and `lit` are
    not allocated; PHY and ANI already agree.

13. **Dangling-reference code (resolved).** The only code DATA defines for a dangling reference is
    `err:validate.reference_dangling` (errors.md §2). No other name is used for it. EXP's citations of the DATA code
    are EXP's to correct (raised as DEF-EXP-R3-140).
