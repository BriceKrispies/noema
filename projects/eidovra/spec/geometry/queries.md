# Geometry queries

This file defines the `geometry` query namespace (contracts §9.1, owner GEO). Queries are read-only: they never change state and
have no effects (contracts §4). Each query is answered by the pure function `query` through the `GeometryQuery` enum below.
Every query takes `document: Id<Document>` and `node: Id<Node>` (DATA; rulings-r1 R3.6, as commands.md §1) and reads the
node's `Geometry` component (component.md). A query carries its actor only through the `QueryEnvelope` of ARCH (rulings-r1 R2.2).

## Definitions

### type:GeometryQuery

- **Owner:** GEO

The payload enum of the `geometry` query namespace (`QueryRequest::Geometry(GeometryQuery)`, owned by ARCH).

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum GeometryQuery {
    // Every variant carries `document: Id<Document>` before `node` (rulings-r1 R3.6).
    CheckMesh { document: Id<Document>, node: Id<Node> },
    Bounds { document: Id<Document>, node: Id<Node> },
    RayCast { document: Id<Document>, node: Id<Node>, ray: Ray3, max_t: f64 },
    ClosestPoint { document: Id<Document>, node: Id<Node>, point: Vec3 },
    PointInPolygon { document: Id<Document>, node: Id<Node>, point: Vec2 },
    SurfaceMetric { document: Id<Document>, node: Id<Node>, part: PartId, u: f64, v: f64 },
}
```

### type:GeometryQueryResult

- **Owner:** GEO

The result enum of the `geometry` query namespace, returned as `QueryResult::Geometry` (queries.md of ARCH). It has one variant per
`GeometryQuery` variant, in the same order, and each payload is the result type named in *Queries* below.

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum GeometryQueryResult {
    CheckMesh(MeshReport),          // qry:geometry.check_mesh (mesh3.md)
    Bounds(Option<Aabb3>),          // qry:geometry.bounds
    RayCast(Option<RayHit>),        // qry:geometry.ray_cast (spatial.md)
    ClosestPoint(ClosestPoint),     // qry:geometry.closest_point (spatial.md)
    PointInPolygon(PointLocation),  // qry:geometry.point_in_polygon (spatial.md)
    SurfaceMetric(Vec2),            // qry:geometry.surface_metric, metres (surface.md)
}
```

## Requirements

### REQ-GEO-086 — Geometry queries are pure and read-only

- **Statement:** Every `qry:geometry.*` query returns a value that is a pure function of the node's `Geometry` value and the
  request. A query never mutates state, never allocates persistent state, and has no effects. A query on a node whose geometry
  is of the wrong kind returns `err:geometry.wrong_geometry_kind`. A query's result does not depend on whether a derived value
  (a BVH) is cached (spatial.md, Algorithm: spatial query path).
- **Priority:** must

#### AC-GEO-086.1 — Repeated queries are identical and state is unchanged

- **Criterion:** For 1 000 seeded requests of each variant of `GeometryQuery`, running each request twice returns equal results
  (exact), and the canonical encoding of the project state is bit-identical before and after the 2 000 calls (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, geo.query_variant, all(R, geo.query_request,
        holds(geo.query_run(R, 1) == geo.query_run(R, 2)) & holds(geo.canonical_state_after_runs(R, 2) == geo.canonical_state_before(R)))).
evidence := sampled_each(gen.QueryRequestOfVariant, 1000).
```

## Queries

### qry:geometry.check_mesh — Validate a mesh and report every issue

- **Satisfies:** REQ-GEO-037, REQ-GEO-086
- **Gating:** REQ-GEO-037, REQ-GEO-086, REQ-GEO-087
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, node: Id<Node> }`.
- **Result:** `MeshReport` (mesh3.md) for the node's `Mesh` value, checked against its declared class. The report is complete: every
  issue of Algorithm: validation is listed, sorted by `(code, index)` (REQ-GEO-037 of `mesh3.md`).
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`. A mesh over
  `MAX_MESH_TRIANGLES` cannot be stored (mesh3.md), so no size error arises.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `true` | `ok(mesh3.validate(geo.mesh_of(State, Document, Node)))` | `REQ-GEO-037`, `AC-GEO-087.2` |

Algorithm: `Mesh3::validate` of `mesh3.md` (Algorithm: validation, steps V0 to Sort). For a large mesh the same query may be
submitted as `GeometryJob::CheckMesh` (commands.md §5) to avoid blocking the interactive path; the result is identical.

### qry:geometry.bounds — Axis-aligned bounds of a geometry

- **Satisfies:** REQ-GEO-005 (vectors-transform.md), REQ-GEO-039, REQ-GEO-086
- **Gating:** REQ-GEO-005, REQ-GEO-039, REQ-GEO-086
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, node: Id<Node> }`.
- **Result:** `Option<Aabb3>` in node-local metres. `None` only when the geometry has no positions: an empty `Mesh` (`V = 0`) or an
  empty planar value. A `Mesh` with positions and no triangles returns the box of its positions, so that an invalid mesh can still be
  inspected (its problems are reported by `check_mesh`). A `Planar` value has `z` bounds `[0, 0]`.
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, and for a `Shape` the errors of its default tessellation:
  `err:geometry.limit_exceeded` (a refused side or band count, shapes.md REQ-GEO-041) and every code of shapes.md REQ-GEO-040, REQ-GEO-044
  (tube.md) and REQ-GEO-055 that its validation returns for the shape's dimensions, radii, curve, cuts or profile, with the failing
  index or parameter as the error path. Also, as listed for `cmd:geometry.shape_set`: `err:geometry.parameter_out_of_range`, `err:geometry.radius_invalid`, `err:geometry.curve_invalid`, `err:geometry.non_finite_value`, `err:geometry.polygon_invalid`, `err:geometry.polygon_self_intersection`, `err:geometry.hole_not_contained`, `err:geometry.surface_invalid`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-086` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-086` |
| 3 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.parameter_out_of_range` | `err:geometry.parameter_out_of_range` | `REQ-GEO-039`, `REQ-GEO-040` |
| 4 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.radius_invalid` | `err:geometry.radius_invalid` | `REQ-GEO-039`, `REQ-GEO-040` |
| 5 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.curve_invalid` | `err:geometry.curve_invalid` | `REQ-GEO-039`, `REQ-GEO-040` |
| 6 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.limit_exceeded` | `err:geometry.limit_exceeded` | `REQ-GEO-039`, `REQ-GEO-040` |
| 7 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.non_finite_value` | `err:geometry.non_finite_value` | `REQ-GEO-039`, `REQ-GEO-040` |
| 8 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.polygon_invalid` | `err:geometry.polygon_invalid` | `REQ-GEO-039`, `REQ-GEO-040` |
| 9 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.polygon_self_intersection` | `err:geometry.polygon_self_intersection` | `REQ-GEO-039`, `REQ-GEO-040` |
| 10 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.hole_not_contained` | `err:geometry.hole_not_contained` | `REQ-GEO-039`, `REQ-GEO-040` |
| 11 | `geo.kind_name(State, Document, Node) == shape and shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.surface_invalid` | `err:geometry.surface_invalid` | `REQ-GEO-039`, `REQ-GEO-040` |
| 12 | `geo.kind_name(State, Document, Node) == shape and shapes.tessellation_refused(geo.shape_of(State, Document, Node), tessellation.default)` | `err:geometry.limit_exceeded` | `REQ-GEO-041`, `REQ-GEO-039` |
| 13 | `true` | `ok(geo.bounds_of(geo.geometry_of(State, Document, Node)))` | `REQ-GEO-005`, `REQ-GEO-039` |

```noema geo.bounds
def geo.bounds_of :: geometry -> option(aabb3).
geo.bounds_of(G) := ( geo.is_mesh(G) -> aabb.from_points_opt(geo.positions(G)) ; geo.is_planar(G) -> aabb.from_points_opt(geo.planar_points_z0(G)) ; aabb.from_points_opt(geo.positions(shapes.bake(geo.shape_value(G), tessellation.default))) ).
```

`aabb.from_points_opt` is `None()` for no point and `Some(Aabb3)` otherwise; a `Mesh` with positions and no triangles yields the box of its positions, and a planar value takes `z = 0`.

Algorithm: for `Mesh`, `Aabb3::from_points` over the positions. For `Planar`, the points of the polyline, polygon or mesh2 with `z = 0`.
For `Shape`, the bounds of the vertices of the default tessellation (`Tessellation::DEFAULT`), so the result equals the mesh that
`geometry.bake_shape` would produce with default parameters. A shape whose default tessellation is refused (shapes.md REQ-GEO-041) returns
`err:geometry.limit_exceeded`; with the defaults that is the case only for radii above `ε / (1 − cos(π / SHAPE_SIDES_MAX))` (about 6.6 m, `ε` the default `max_chord_error` of 0.5 mm).

### qry:geometry.ray_cast — First triangle hit by a ray

- **Satisfies:** REQ-GEO-060, REQ-GEO-063, REQ-GEO-064, REQ-GEO-086
- **Gating:** REQ-GEO-060, REQ-GEO-063, REQ-GEO-064, REQ-GEO-086
- **Limits:** limit.geo_coord_limit
- **Parameters:** `{ document: Id<Document>, node: Id<Node>, ray: Ray3, max_t: f64 }`.
- **Result:** `Option<RayHit>` (spatial.md).
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.ray_invalid`,
  `err:geometry.non_finite_value`, `err:geometry.parameter_out_of_range` (origin beyond `GEO_COORD_LIMIT`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `\+ geo.ray_finite(Ray)` | `err:geometry.non_finite_value` | `REQ-GEO-060`, `AC-GEO-060.2` |
| 5 | `\+ spatial.ray_valid(Ray, MaxT)` | `err:geometry.ray_invalid` | `REQ-GEO-060`, `AC-GEO-060.2` |
| 6 | `geo.ray_origin_max_abs_component(Ray) > limit.geo_coord_limit` | `err:geometry.parameter_out_of_range` | `REQ-GEO-060`, `AC-GEO-060.2` |
| 7 | `true` | `ok(spatial.ray_cast(geo.mesh_of(State, Document, Node), Ray, MaxT))` | `REQ-GEO-060`, `REQ-GEO-064` |

```noema geo.ray_cast
def geo.ray_finite :: ray3 -> bool.
def spatial.ray_valid :: ray3 -> f64 -> bool.
def geo.ray_origin_max_abs_component :: ray3 -> f64.
```

Row 4 is the non-finite check of origin and direction components (before the length test, REQ-GEO-060); `spatial.ray_valid` holds when the direction has length at least `GEO_EPS_DIR` and `max_t` is finite and greater than 0.

Algorithm: `ray_cast` of spatial.md (Algorithm: spatial query path). The query never refuses a mesh by its size: a mesh of at most
`QUERY_BRUTE_FORCE_MAX_TRIANGLES` triangles, or any mesh without a cached BVH, is answered by brute force; a mesh with a cached BVH
traverses it. The answers are equal (REQ-GEO-064). This is the path that viewport picking uses for every mesh up to `MAX_MESH_TRIANGLES`.

### qry:geometry.closest_point — Nearest point of a mesh, outline, Mesh2 or polyline

- **Satisfies:** REQ-GEO-062, REQ-GEO-064, REQ-GEO-086
- **Gating:** REQ-GEO-062, REQ-GEO-064, REQ-GEO-086
- **Limits:** limit.geo_coord_limit
- **Parameters:** `{ document: Id<Document>, node: Id<Node>, point: Vec3 }`.
- **Result:** `ClosestPoint` (spatial.md). The target depends on the kind, with `index` and `param` as REQ-GEO-062 of `spatial.md` states:
  - `Mesh` (`Solid` or `Surface`): the closest point of the triangle surface; `index` is the triangle index; `param` is `Triangle`.
  - `Planar(Mesh2)`: the closest point of its triangles in the `z = 0` plane; `index` is the triangle index; `param` is `Triangle`.
  - `Planar(Polygon)`: the closest point of the outline (all ring edges, outer then holes); `index` is the global edge number; `param`
    is `Segment`.
  - `Planar(Polyline)`: the nearest point of the polyline; `index` is the segment number; `param` is `Segment`.
  For planar targets only `(x, y)` of `point` is used for the search, and `distance` is `sqrt((x − px)² + (y − py)² + pz²)` with the query's
  `pz`, so the distance is the three-dimensional distance to the plane's point.
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind` (a `Shape`),
  `err:geometry.non_finite_value`, `err:geometry.parameter_out_of_range` (no triangles, fewer than two points, or no polygon edges;
  a point component beyond `GEO_COORD_LIMIT`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) == shape` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-062` |
| 4 | `\+ num.vec_finite(Point)` | `err:geometry.non_finite_value` | `REQ-GEO-062` |
| 5 | `spatial.closest_target_empty(geo.geometry_of(State, Document, Node)) or geo.max_abs_component(Point) > limit.geo_coord_limit` | `err:geometry.parameter_out_of_range` | `REQ-GEO-062` |
| 6 | `true` | `ok(spatial.closest_point(geo.geometry_of(State, Document, Node), Point))` | `REQ-GEO-062`, `REQ-GEO-064` |

```noema geo.closest_point
def spatial.closest_target_empty :: geometry -> bool.
```

Algorithm: REQ-GEO-062 of `spatial.md`; the mesh case uses the BVH rule of spatial.md when a BVH is cached and brute force otherwise.

### qry:geometry.point_in_polygon — Locate a point against a planar polygon

- **Satisfies:** REQ-GEO-061, REQ-GEO-086
- **Gating:** REQ-GEO-061, REQ-GEO-086
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, node: Id<Node>, point: Vec2 }`. The node must hold `Planar(Polygon)`.
- **Result:** `PointLocation` (spatial.md).
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.non_finite_value`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== polygon` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `\+ num.vec_finite(Point)` | `err:geometry.non_finite_value` | `REQ-GEO-061` |
| 5 | `true` | `ok(spatial.point_in_polygon(geo.polygon_of(State, Document, Node), Point))` | `REQ-GEO-061` |

### qry:geometry.surface_metric — Metric position of a surface sample

- **Satisfies:** REQ-GEO-070, REQ-GEO-074, REQ-GEO-086
- **Gating:** REQ-GEO-070, REQ-GEO-074, REQ-GEO-086
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, node: Id<Node>, part: PartId, u: f64, v: f64 }`.
- **Result:** `Vec2` in metres: `SurfaceParam::metric(u, v)` for the surface of `part` (surface.md, linear metric of ADR-0306).
- **Errors:** `err:node.not_found` (DATA), `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.surface_invalid`
  (the part has no surface), `err:geometry.uv_out_of_range`, `err:geometry.non_finite_value`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `\+ geo.part_has_surface(geo.mesh_of(State, Document, Node), Part)` | `err:geometry.surface_invalid` | `REQ-GEO-070` |
| 5 | `\+ num.is_finite(U) or \+ num.is_finite(V)` | `err:geometry.non_finite_value` | `REQ-GEO-070`, `REQ-GEO-074` |
| 6 | `U < 0.0 or U > 1.0 or V < 0.0 or V > 1.0` | `err:geometry.uv_out_of_range` | `REQ-GEO-070`, `REQ-GEO-074` |
| 7 | `true` | `ok(surface.metric(geo.surface_of(geo.mesh_of(State, Document, Node), Part), U, V))` | `REQ-GEO-070`, `REQ-GEO-074` |

```noema geo.surface_metric
def geo.part_has_surface :: mesh3 -> part_id -> bool.
```

Row 5 precedes row 6 because a non-finite coordinate is `err:geometry.non_finite_value` and a finite one outside `[0, 1]` is `err:geometry.uv_out_of_range` (surface.md REQ-GEO-070).

Consumers: the pixel inspector (UI) and the pattern sampler (ART) read this query and do not compute their own metric. The surface point
of `(u, v)` in node-local space is `mesh_surface_point` (surface.md, REQ-GEO-074), read by EDIT.

## Invariants

### INV-GEO-081 — Queries agree with their definitions

- **Statement:** The result of each query equals the function it names in its file (`check_mesh` in mesh3.md, `ray_cast`, `closest_point`
  and `point_in_polygon` in spatial.md, `metric` in surface.md).
- **Verification:** property

```formal
statement := all(A, geo.check_mesh_args,
        holds(qry:geometry.check_mesh(geo.state_of(A), geo.document_of(A), geo.node_of(A))
              == Ok(mesh3.check_mesh(geo.mesh_of(geo.state_of(A), geo.document_of(A), geo.node_of(A))))))
    & all(A, geo.ray_cast_args,
        holds(qry:geometry.ray_cast(geo.state_of(A), geo.document_of(A), geo.node_of(A), geo.ray_of(A), geo.max_t_of(A))
              == Ok(geo.ray_cast_of(geo.mesh_of(geo.state_of(A), geo.document_of(A), geo.node_of(A)), geo.ray_of(A), geo.max_t_of(A)))))
    & all(A, geo.closest_point_args,
        holds(qry:geometry.closest_point(geo.state_of(A), geo.document_of(A), geo.node_of(A), geo.point_of(A))
              == Ok(spatial.closest_point(geo.geometry_of(geo.state_of(A), geo.document_of(A), geo.node_of(A)), geo.point_of(A)))))
    & all(A, geo.point_in_polygon_args,
        holds(qry:geometry.point_in_polygon(geo.state_of(A), geo.document_of(A), geo.node_of(A), geo.point2_of(A))
              == Ok(spatial.point_in_polygon(geo.polygon_of(geo.state_of(A), geo.document_of(A), geo.node_of(A)), geo.point2_of(A)))))
    & all(A, geo.surface_metric_args,
        holds(qry:geometry.surface_metric(geo.state_of(A), geo.document_of(A), geo.node_of(A), geo.part_of(A), geo.u_of(A), geo.v_of(A))
              == Ok(surface.metric(geo.mesh_of(geo.state_of(A), geo.document_of(A), geo.node_of(A)), geo.part_of(A), geo.u_of(A), geo.v_of(A))))).
evidence := [universal, universal, universal, universal, universal].
```

## Error behaviour

Query errors are `QueryError` values carrying the same `GeometryCode` as the commands (errors.md §3), with the query name in the
error path.

## Edge cases

- `bounds` of a mesh with positions and no triangles: the box of the positions (not `None`); `check_mesh` reports the unreferenced
  vertices and the class violations.
- `bounds` of an empty mesh (no vertices): `None`.
- `point_in_polygon` with a point on a hole boundary returns `OnBoundary`.
- `ray_cast` with `max_t` equal to the distance of the nearest triangle: the hit with `t = max_t` is returned (`t ≤ max_t` accepted).

## Resource constraints

Every query is bounded by the limits of its target (mesh3.md, planar.md, shapes.md). A `ray_cast` or `closest_point` on a mesh of
`MAX_MESH_TRIANGLES` triangles without a cached BVH performs at most `2 097 152` primitive tests (estimated, one pass, spatial.md).
Queries cannot exceed the limits of their target, so no query returns `limit_exceeded` for a mesh size.

## Platform considerations

Identical on all targets (spatial.md).

## Security considerations

Query parameters are finite-checked and range-checked before use. Queries cannot change state and so cannot be used to modify an asset.

## Interaction behaviour

The viewport calls `ray_cast` for picking and `check_mesh` for the problem overlay; both are MCP-visible (`geometry_check_mesh`,
`geometry_ray_cast` and the other variants, generated from this registry, ADR-0010).

## Testing requirements

Tests TEST-GEO-086 are specified in `tests.md`.

## Explicit non-responsibilities

- Scene-level queries over many objects are ENV's (`scene` and `SpatialIndex`).
- Rendering queries (pixel values, depth) are REN's.
