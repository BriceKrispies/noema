# Geometry error codes

Every error code of `geometry` is defined in this file, once. Subsystem files reference these codes by
name. Each code is a stable `err:geometry.<name>` identifier (identifiers.md §2.2). Errors are values
(contracts §16): every geometry function returns `Result<_, GeometryError>` and never panics on reachable
input. Adding a code is a new ADR (ADR-0318 added `duplicate_index`).

## 1. Codes

| Code | When it is returned | Details carried (`GeometryError`) |
|---|---|---|
| `err:geometry.curve_invalid` | A polyline, curve or tube path fails its validity rules (point count, coincident neighbours, closure rules, a closed path given a `Flat` or `Round` cap). | `index` = first offending point, if any |
| `err:geometry.parameter_out_of_range` | A numeric parameter is outside its declared range: an interpolation parameter, a curve parameter, a dimension, a tessellation parameter, a subdivision level, a cut fraction, a sample count below its minimum, a `resample` count below 2, a `pixels_per_metre` not positive, or a point position outside `GEO_COORD_LIMIT` (in a vertex move, a vertex position produced by a mesh transform (mesh3.md REQ-GEO-035), or a stored coordinate). A `Transform` translation outside the limit is `invalid_transform` only. | `index` if the parameter is indexed |
| `err:geometry.limit_exceeded` | A count or predicted size exceeds a limit of `tolerances.md` §2, or a tessellation count required by a chord criterion exceeds its cap (`limit` = the cap, `actual` = the required count). Checked before any allocation that depends on the count. | `limit`, `actual` |
| `err:geometry.non_finite_value` | A NaN or infinite value appears in an input or a result. | `index` = first offending value |
| `err:geometry.invalid_transform` | A `Transform` has a non-unit quaternion, a translation outside `GEO_COORD_LIMIT`, or a scale above `GEO_SCALE_MAX`. | none |
| `err:geometry.singular_transform` | A `Transform` scale component has `|s| < GEO_EPS_SCALE`, or an `Affine3` has `|det(m)| ≤ GEO_EPS_DET` or `κ_F > GEO_COND_MAX` on inversion, or a mesh transform has `|det| ≤ GEO_EPS_DET`. | none |
| `err:geometry.radius_invalid` | A tube radius or a radius profile sample is outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]`, or a frustum radius is forbidden. For a `Lathe` profile point (shapes.md REQ-GEO-055) the radius is invalid when it is not `0` at the first or last cleaned point and outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]`; an interior point with radius `0` or a largest radius `R = 0` is also invalid. | `index` = sample or point index when from a profile |
| `err:geometry.polygon_invalid` | A polygon ring has fewer than three vertices after normalization, or a ring has `|signed area| ≤ GEO_EPS_AREA`, or a scaled outline (extrusion top) fails the same rules. | `index` = ring index (0 = outer) |
| `err:geometry.polygon_self_intersection` | Two non-adjacent polygon edges intersect or touch, or adjacent edges fold back. | `index` = first edge index |
| `err:geometry.hole_not_contained` | A hole is not strictly inside the outer ring, or two holes are not separated. | `index` = hole index |
| `err:geometry.triangulation_failed` | The ear-clipping loop finds neither a collinear vertex nor an ear on a polygon that passed validation. This is an internal defect; no valid input may produce it. | none |
| `err:geometry.index_out_of_range` | A vertex or triangle index is not less than the vertex or triangle count. | `index` = offending index, `limit` = bound |
| `err:geometry.inconsistent_winding` | Two triangles sharing an edge traverse it in the same direction, or a `Solid` has non-positive signed volume. | `index` = edge or triangle index |
| `err:geometry.duplicate_triangle` | Two triangles have the same vertex set. | `index` = second triangle |
| `err:geometry.degenerate_triangle` | A triangle has a repeated corner index or an area at most `GEO_EPS_AREA`. | `index` = triangle index |
| `err:geometry.attribute_length_mismatch` | A per-triangle or per-vertex attribute array (`parts`, `corner_uv`) has a length other than the required one. | `index` = attribute code (§2) |
| `err:geometry.non_manifold_edge` | An undirected edge has more than two incident triangles. | `index` = edge's first vertex |
| `err:geometry.pinched_vertex` | A vertex's incident triangles form more than one fan component, or a subdivision scheme's neighbourhood requirement is not met. | `index` = vertex index |
| `err:geometry.open_boundary` | A `Solid` has an edge with exactly one incident triangle. | `index` = edge's first vertex |
| `err:geometry.vertex_unreferenced` | A vertex is used by no triangle, in a `Mesh2` or a `Mesh3`. | `index` = vertex index |
| `err:geometry.degenerate_normal` | A normal accumulation has length below `GEO_EPS_DIR`, or a direction vector is zero. | `index` = vertex index |
| `err:geometry.uv_out_of_range` | A surface-space coordinate is outside `[0, 1]` or non-finite, or a surface point query lies outside the UV rectangle. | `index` = corner index (triangle × 3 + corner) |
| `err:geometry.vertex_map_invalid` | A `VertexMap` violates REQ-GEO-038 (parent index out of range, weights not summing to 1 within `GEO_EPS_WEIGHT`, length mismatch). | `index` = first offending new vertex |
| `err:geometry.plane_invalid` | A `Plane3` normal is not unit length within `GEO_EPS_UNIT`, or an offset is not finite. | none |
| `err:geometry.ray_invalid` | A ray direction is zero (`|d| < GEO_EPS_DIR`) or `max_t` is not a finite positive value. A direction with a non-finite component is `non_finite_value` (checked first). | none |
| `err:geometry.surface_invalid` | A `SurfaceParam` has a non-positive or non-finite extent, or the set of surface parameters does not cover the parts of the mesh exactly once, or a `set_surface` payload changes the part's stored `kind`, or a `Mesh` has no `corner_uv`, or a point query finds no triangle covering the UV. | `index` = part id |
| `err:geometry.no_geometry` | A geometry command targets a node that has no `Geometry` component. | none |
| `err:geometry.wrong_geometry_kind` | A command or query requires a baked triangle mesh (`Geometry::Mesh`) or a different planar kind, but the node holds another kind. | `kind_found` = kind name |
| `err:geometry.selection_empty` | A geometry edit command has an empty selection (no triangles or no vertices). | none |
| `err:geometry.duplicate_index` | A payload list that must not repeat an index contains the same index twice (ADR-0318). | `index` = the repeated index |

## 2. Attribute code note

`err:geometry.attribute_length_mismatch` carries its attribute in `GeometryError::index` as a
`GeometryAttribute` code: `0` = `parts`, `1` = `corner_uv`. The code `2` is reserved and unused.

## 3. The typed error

### type:GeometryCode

- **Owner:** GEO

The stable code of every geometry error. The discriminant order is the sort order used by `MeshReport` (mesh3.md) and by every
issue list. New variants are appended.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum GeometryCode {
    CurveInvalid,
    ParameterOutOfRange,
    LimitExceeded,
    NonFiniteValue,
    InvalidTransform,
    SingularTransform,
    RadiusInvalid,
    PolygonInvalid,
    PolygonSelfIntersection,
    HoleNotContained,
    TriangulationFailed,
    IndexOutOfRange,
    InconsistentWinding,
    DuplicateTriangle,
    DegenerateTriangle,
    AttributeLengthMismatch,
    NonManifoldEdge,
    PinchedVertex,
    OpenBoundary,
    VertexUnreferenced,
    DegenerateNormal,
    UvOutOfRange,
    VertexMapInvalid,
    PlaneInvalid,
    RayInvalid,
    SurfaceInvalid,
    NoGeometry,
    WrongGeometryKind,
    SelectionEmpty,
    DuplicateIndex,
}

impl GeometryCode {
    /// The `err:geometry.<name>` identifier of this code, e.g. `curve_invalid`.
    pub fn err_name(self) -> &'static str;
}
```

### type:GeometryError

- **Owner:** GEO

The typed error returned by every geometry function. It maps one-to-one onto `contracts.md` §16 `CommandError` through
`code.err_name()`.

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GeometryError {
    pub code: GeometryCode,
    /// The first offending index, when the code names one.
    pub index: Option<u32>,
    /// For `limit_exceeded` and `index_out_of_range`: the limit. Otherwise `None`.
    pub limit: Option<u64>,
    /// For `limit_exceeded`: the actual or required value. Otherwise `None`.
    pub actual: Option<u64>,
    /// For `wrong_geometry_kind`: the kind name found (`Geometry::kind_name`). Otherwise `None`.
    pub kind_found: Option<&'static str>,
}
```

Discriminant order is the declaration order above and is part of the sort order of `MeshReport` issues (mesh3.md REQ-GEO-037).
Removing a code is forbidden; adding one needs an ADR.

## 4. Path mapping

When a geometry error is returned through a command, the caller places the failing index in
`CommandError.path` as `PathSegment::Index(index)` (commands.md). The code and the detail fields are
copied unchanged to `CommandError.details`.

## 5. Invariants

### INV-GEO-003 — Every error code is defined and mapped

- **Statement:** Each `GeometryCode` variant has exactly one row in §1, and `err_name` returns the row's
  name. No `err:geometry.*` identifier is referenced by any geometry file without a row in §1. The table has
  30 rows.
- **Verification:** static-analysis

```formal
statement := all(C, geo.geometry_code, holds(geo.error_table_rows_for(C) == 1) & holds(geo.err_name(C) == geo.error_table_name(C)))
    & all(I, geo.referenced_geometry_error_identifier, holds(geo.error_table_rows_named(I) == 1))
    & holds(geo.error_table_row_count() == 30).
evidence := [static("every GeometryCode variant has exactly one row in geometry/errors.md section 1 and err_name returns that row's name"), static("every err:geometry.* identifier referenced by a geometry file has a row in geometry/errors.md section 1"), static("the table of geometry/errors.md section 1 has 30 rows")].
```
