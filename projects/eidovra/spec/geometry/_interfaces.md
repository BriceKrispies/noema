# GEO interfaces

Owner: GEO. This file lists what GEO needs from other owners (Consumes), what GEO supplies to them (Provides), and where
`contracts.md` or another area's document needs a decision (Contract issues). GEO defines none of the Consumes items.

## Consumes

| Owner | Identifier | What GEO needs |
|---|---|---|
| ARCH | `Command::Geometry(GeometryCommand)` (`architecture/commands.md` §1) | The dispatch variant for the `geometry` namespace. GEO's `GeometryCommand` payload enum is the variant's payload. |
| ARCH | `QueryRequest::Geometry(GeometryQuery)` | The dispatch variant for `qry:geometry.*`. |
| ARCH | `CommandError`, `PathSegment::Index`, `QueryError` | Error envelope; GEO returns `GeometryError` values that map to `CommandError.details`. |
| ARCH | `DerivedStore`, `ContentHash` | Caching of `Bvh` and tessellation results keyed by content hash (spatial.md, INV-GEO-061). A query gives the same answer with or without the cached `Bvh` (REQ-GEO-064). |
| ARCH | Job model: `Effect::Job`, `JobKind::Geometry` (unit variant, ADR-0142), `EffectResult`, job cancellation | Running `GeometryJob` forms (commands.md §5): command jobs, triangulation above `TRIANGULATION_COMMAND_MAX`, `check_mesh`, and `Bvh::build` above `QUERY_BRUTE_FORCE_MAX_TRIANGLES`. The job input bytes are the canonical encoding of the `GeometryJob` value. Each job delivers its result through `EffectResult`. The `JobKind` enum must name the geometry variant (rulings-r1 R2.7; DEF-ARCH-R2-250; ADR-0142). |
| ARCH | `BaseRevision` and the job commit rule | A `GeometryJob::Command` or `Triangulate` commits only when the head of `base_revision.branch` equals `base_revision.revision` (ADR-0139; commands.md §5). ARCH provides this rule (Contract issue 7). |
| ARCH | `eidovra_math::trig` module (names `sin`, `cos`, `acos`, `atan2`, `pow`, `sin_cos`, `sqrt` via IEEE) | The elementary-function definitions that every transcendental in GEO calls (contracts §10.3; ADR-0015, Noema WG-6582). No third-party crate is a dependency of geometry. GEO assumes these function names and signatures: `fn sin(x: f64) -> f64`, `fn cos(x: f64) -> f64`, `fn acos(x: f64) -> f64`, `fn atan2(y: f64, x: f64) -> f64`, `fn pow(x: f64, y: f64) -> f64`, `fn sin_cos(x: f64) -> (f64, f64)`. `atan2` is added to the list the earlier version assumed, because the twist correction of tube.md needs it. |
| DATA | `Id<Document>`, `Id<Node>`, `Node`, `Component::Geometry(Geometry)`, `ComponentKey::Geometry` (`data-model/components.md` §1–2) | The target of every command and query: `document` and `node` (rulings-r1 R3.6). The component that stores `Geometry`. |
| DATA | `err:node.not_found` (`data-model/asset-node.md`) | Returned by every command and query whose node does not exist. |
| DATA | `ContentHash`, `Provenance` | Derived-store keys; the provenance of imported and baked geometry. |
| DATA | INV-DATA-016 (`data-model/components.md`) | The rule that a `Skin` component requires a `Geometry` on the same node; GEO's `VertexMap`s keep that consistent after topology edits. |
| DATA | Canonical encoding (`data-model/serialization.md`) | Postcard encoding of every GEO type, the variant order of `Geometry`, and the rule that normals are not encoded (mesh3.md AC-GEO-034.2). |
| PER | Revision and `history` undo (`persistence/`) | One revision per successful command (commands.md, rule history-grouping); undo restores the parent revision's `Geometry`. |
| PER | Migration rule | Any change to a GEO payload's canonical encoding is a schema change handled by PER. |
| RIG | `SkinWeights` merge rule for fresh vertices | Skin influence of a new vertex from its `VertexMap` parents (weights `½` per edge endpoint in subdivision; empty origin for fresh vertices of `geometry.triangles_add`). The rule must sum to 1 within `GEO_EPS_WEIGHT`. |
| RIG | Bone count for chained subdivision vertices | A vertex of a level-`L` mesh can have up to `2^L` original parents (AC-GEO-054.3), but GEO's chain (subdivision.md, ADR-0314) exposes at most two parents per single level. RIG composes the chain of `level_maps` in order, weights multiplying along each path, and reduces to four bones by the rule of rulings-r1 R6.8 (Contract issue 8, resolved by that ruling). |
| RIG | `SkinWeights` relabelling on vertex removal | RIG applies `VertexMap.removed` and the renumbering of `origin` to `SkinWeights` in the same transaction as the GEO command (ADR-0308). |
| EDIT | Override anchors under topology change | EDIT consumes the `VertexMap`s to keep override anchors on the same geometry after subdivision, extrusion or removal. EDIT also calls `mesh_surface_point` (surface.md REQ-GEO-074) for its surface anchors; GEO defines it (Provides). |
| RAS | `PixelSurface` (`data-model/components.md` `Surface` key) | RAS's pixel surface must use GEO's `SurfaceParam::texel_counts` for its counts, so that REN's anchor packing (`rendering/rasterization.md` §4.4) and RAS agree. |
| REN | `rendering/rasterization.md` §4.4 and `pipeline.md` | REN reads `SurfaceParam::texel_counts` and `SurfaceParam::metric` and converts texel coordinates to metres through them. |
| ART | `rendering/art-direction/pixel-rules.md` | ART's `surface_metric` is `qry:geometry.surface_metric` (queries.md). |
| ENV | `SpatialIndex` (`environments/`) | ENV indexes scene objects and calls `ray_cast` and `closest_point` on a single mesh; ENV owns scene-level indexing (spatial.md, non-responsibilities). |
| SYN | Generator output (`synthesis/`) | Generators produce `Geometry::Mesh` values with `corner_uv` and surfaces, or `Planar` values. SYN's primitive constructions are the subject of DEF-SYN-R1-001 (SYN's file) and are not resolved by GEO. |
| GRM | `PartGeometry::Mesh { mesh: Mesh3 }` (`synthesis/grammars/flora-env/01-common-model.md`) | GRM uses `Mesh3`, `Polygon`, `Vec2`, `Vec3`, `Transform`, `Aabb3` from GEO unchanged, and must supply corner UVs and surface lists when it places a `Mesh3` into a `Geometry` component. |
| VER | Conformance harness | Runs the cross-target byte-identity tests (AC-GEO-001.2, AC-GEO-048.1, AC-GEO-063.2) on native x86-64, native aarch64 and wasm32. |
| UI | Viewport tools, mesh panel, surface inspector | Bindings to the `geometry.*` commands; GEO names MCP and CLI forms only and leaves UI identifiers to UI. |
| MCP | Tool generation from the registry (ADR-0010) | Each `geometry.*` command and `qry:geometry.*` query becomes a tool; GEO's names follow the generation rule `geometry_<verb>`. |
| AUTO | CLI subcommand naming | GEO's CLI forms are `eidovra geometry <verb>`; AUTO owns the CLI parser. |

## Provides

| Identifier | Consumers |
|---|---|
| `type:Transform`, `Affine3`, `Vec2`, `Vec3`, `Quat`, `Mat3`, `Aabb2`, `Aabb3` | Every area that places geometry (DATA, ENV, RIG, REN, PHY). GEO's own record types, no third-party vector type (ADR-0109). |
| `type:Polyline`, `Polyline2`, `Polyline3`, `Curve`, `Curve2`, `Curve3`, `ArcLengthTable` | ANI (curves and motion paths), RIG (chain display), SYN, ENV (roots, vines). A `Curve` is not a `Geometry` payload (component.md). |
| `type:Polygon`, `Mesh2` | SYN, RAS (masks from outlines), REN (silhouettes), EXP. |
| `type:Mesh3`, `MeshClass`, `PartId`, `Plane3`, `MeshReport`, `MeshIssue`, `VertexMap` | Every area that stores or exports triangles (DATA, RIG, EDIT, EXP, REN, SYN). `VertexMap` is per level (subdivision.md). |
| `type:Shape`, `RadiusProfile`, `CapKind`, `Tessellation`, `TessellationResult`, `ExplicitCounts` | SYN, EXP, GRM (explicit-count primitives, REQ-GEO-049). PHY keeps its own `ColliderShape` and does not consume GEO's `Shape` (rulings-r1 R6.6). |
| `type:SubdivideMode`, `SubdivisionResult` | EDIT, SYN. `SubdivisionResult.level_maps` is the chain of per-level maps. |
| `type:SurfaceParam`, `SurfaceKind` | RAS, REN, ART, EXP. `kind` is stored and authored (surface.md, ADR-0316). |
| `Surface` functions: `SurfaceParam::metric`, `SurfaceParam::texel_counts`, `mesh_surface_point` | RAS, REN, ART (metric), EDIT (surface point). |
| `type:Geometry`, `MeshGeometry`, `PlanarGeometry`, `GeometryDim` | DATA (component payload), all consumers of the `Geometry` component. |
| `type:Ray3`, `RayHit`, `PointLocation`, `ClosestParam`, `ClosestPoint`, `Bvh`, `BvhNode`, `BvhKind` | ENV, UI (picking), PHY (contact queries on one mesh). |
| `type:GeometryCode`, `GeometryError` | Every area that reports geometry errors (errors.md). |
| `type:GeometryCommand`, `PartSelector`, `NewTriangle`, `CornerUv`, `VertexMove` | ARCH (dispatch), UI, MCP. |
| `type:GeometryJob` | ARCH (job model), UI, MCP. |
| `type:GeometryQuery` | ARCH (dispatch), UI, MCP, ART, ENV. |
| `cmd:geometry.shape_set`, `cmd:geometry.bake_shape`, `cmd:geometry.vertex_move`, `cmd:geometry.triangles_add`, `cmd:geometry.remove_triangles`, `cmd:geometry.set_class`, `cmd:geometry.extrude_triangles`, `cmd:geometry.subdivide`, `cmd:geometry.assign_parts`, `cmd:geometry.set_corner_uv`, `cmd:geometry.set_surface`, `cmd:geometry.submit_job` | UI, MCP, CLI, SYN (generated edits), EDIT. |
| `qry:geometry.check_mesh`, `qry:geometry.bounds`, `qry:geometry.ray_cast`, `qry:geometry.closest_point`, `qry:geometry.point_in_polygon`, `qry:geometry.surface_metric` | UI, MCP, ART, ENV, REN (read-only). |
| `err:geometry.*` codes (30, errors.md §1) | Every area that returns or maps geometry errors. |
| Tolerance and limit names (`tolerances.md`) | Every area that needs the same thresholds, so that they agree by name. |
| ADR-0301 to ADR-0320 | Recorded decisions in `spec/decisions/`. |

## Contract issues

1. **Shared representation of skin (resolved in this area).** A `Mesh3` skin slot would duplicate RIG's `SkinWeights` (contracts §17.2).
   This area removes it and supplies the `VertexMap`s instead (ADR-0308). RIG must confirm the merge rule for fresh vertices.
   No contract change is needed.
2. **Two polyline types (resolved in this area).** The single definition is in `curves.md`, with `Polyline2` for planar use (ADR-0309).
   No contract change is needed.
3. **Surface texel counts (cross-area decision needed).** `rendering/rasterization.md` §4.4 takes `NU, NV` from "its `SurfaceParam` (GEO)",
   while the `Surface` component is `PixelSurface` (RAS). GEO defines `texel_counts(pixels_per_metre)` (surface.md REQ-GEO-072). RAS and REN
   must agree that the texel counts of a part come from this function and not from a second count stored in `PixelSurface`. This is a
   decision for RAS and REN, not a change to contracts.md.
4. **Metric convention (cross-area confirmation needed).** GEO's metric is linear in `(u, v)` (ADR-0306), and an extrusion wall or cap uses
   one linear metric per part (surface.md, shapes.md REQ-GEO-045). REN's `surface_metric` description matches this. ART must use
   `qry:geometry.surface_metric` and not a second metric.
5. **Name of the libm wrapper module (resolved in round 2 by ADR-0015).** The wrapper is `eidovra_math::trig`, whose functions are Noema
   definitions, not a foreign library. GEO assumes the six functions listed under Consumes. ARCH's crate-graph and lint documents still
   describe a `libm` wrapper and must be aligned (DEF-ARCH-R2-251).
6. **Node-not-found and identity of commands (resolved by rulings-r1 R3.6).** Every command and query carries `document: Id<Document>` and
   `node: Id<Node>`, so routing never searches; node ids need no cross-document uniqueness for routing (commands.md §1).
7. **Job commit rule (ADR-0139, accepted by ARCH).** A `GeometryJob::Command` or `GeometryJob::Triangulate` commits its result only if
   the head of `base_revision.branch` in the document equals `base_revision.revision` (`BaseRevision { document, branch, revision }`,
   ADR-0139), and otherwise ends `Failed` with `err:job.base_revision_stale` (commands.md §5). The check is per document branch; GEO
   defines no per-node revision. `base_revision` is the actor's active branch and its head at submission (rulings-r1 R4.2).
8. **Four bones versus chained parents (resolved by rulings-r1 R6.8).** The chain of `level_maps` is the representation GEO provides
   (ADR-0314; AC-GEO-054.3 bounds it by `2^L` parents). RIG reduces to four bones by the ruling's rule (keep the four largest weights,
   ties by smaller bone id, then renormalize). GEO does not change RIG's rule.
9. **Surface kind is authored (cross-area notice to DATA and SYN).** `SurfaceKind` is stored with the surface list, set by tessellation
   or import, and not derived from triangles (surface.md REQ-GEO-071, ADR-0316). SYN generators that create `Mesh3` values must supply the
   kind for each part, or accept `Patch` as the default of commands.
10. **`Geometry` payload variants (cross-area request to DATA).** `data-model/_interfaces.md` line 35 lists `Shape, Mesh2, Mesh3, Polyline,
    Polygon, Curve` as GEO's `Geometry`. The GEO type is `Shape`, `Mesh(MeshGeometry)` and `Planar(PlanarGeometry)` (component.md,
    decision). The GEO side is resolved in round 2 (DEF-GEO-R1-039): a bare `Curve` is not a payload. DATA must change line 35 to these
    variants (DEF-DATA-R2-250). This is a request for DATA's file, which GEO does not edit.
11. **Edit anchors (cross-area request to EDIT).** EDIT must call `mesh_surface_point` (surface.md REQ-GEO-074) for surface anchors. EDIT's
    interface lists it as GEO-1 (editor/non-destructive/_interfaces.md line 20); this file now provides it, which satisfies that request.
12. **Noema authoring and emission (ADR-0015, round 2).** GEO's definitions are Noema definitions; the Rust blocks are the emitted shape.
    Geometry depends on no third-party crate (ADR-0109). The rule that no `glam` type exists in the core is recorded in PLAT's baseline
    request (DEF-PLAT-R2-250).

## Rulings applied in round 2 (rulings-r1.md)

- R1.3 (no glam; GEO's own f64 types): vectors-transform.md Numeric storage, REQ-GEO-001, Type definitions.
- R2.7 (job kinds, base-revision commit): commands.md §5 and the submit rule; `JobKind::Geometry` is requested of ARCH (DEF-ARCH-R2-250).
- R2.9 (reductions): vectors-transform.md Reductions; planar.md, mesh3.md, subdivision.md name `fixed_tree_reduce`.
- R3.6 (node ids; `document` in payloads): commands.md §1 Target and the enum comment; queries.md Definitions.
- R2.12 (receipts): commands.md §1 defines `GeometryReceipt` for the geometry commands; ARCH's `CommandReceipt` is requested to gain `Geometry(GeometryReceipt)` (DEF-ARCH-R7-740).
- R4.2 (branch per actor): commands.md `geometry.submit_job` base revision.
- R4.7 (`NodeTransform`, `Affine3`): vectors-transform.md Affine3.
- R5.10 (texel counts from GEO only): surface.md REQ-GEO-072 is the only count; RAS and REN to adopt (Contract issue 3).
- R6.6 (name collisions; PHY keeps `ColliderShape`): `Shape` consumers in _interfaces.md Provides.
- R6.8 (rigging authority, four largest weights): subdivision.md AC-GEO-054.3; Contract issue 8.
- ADR-0015 and ADR-0016: Noema emission and the pre-quantization role of geometry values are recorded in index.md §5 and §16, the
  tests.md preamble, and tolerances.md (Noema constant definitions).

## Deficiencies raised against other areas

- DEF-SYN-R1-001 (`reviews/deficiencies/r1-geo.yaml`) is a SYN deficiency, raised in the review of this area. It is left open by GEO: SYN must
  call GEO's `Shape` and `Tessellation` for its primitives.
- Round-2 requests to other areas are recorded in `reviews/resolutions/r2-geo.yaml` as new deficiencies: DEF-DATA-R2-250 (Geometry variants),
  DEF-GRM-R2-250 (explicit-count primitives, REQ-GEO-049), DEF-ARCH-R2-250 (`JobKind::Geometry`, base-revision commit rule),
  DEF-ARCH-R2-251 (`eidovra_math` and the libm wording of ARCH's crate graph and lints), DEF-PLAT-R2-250 (no glam pin, no clippy list).
- Contract issues 7 and 10 remain requests to ARCH and DATA. Contract issues 1, 2, 4, 5, 6, 8, 9 and 11 are resolved or confirmed.
