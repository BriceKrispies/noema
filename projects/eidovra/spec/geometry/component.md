# The Geometry component payload

DATA's closed component enum holds one `Geometry` payload per node (`data-model/components.md` §1, key `Geometry`). This
file owns that payload type: the three forms a node's geometry can take, how they relate, and when a payload is valid. A node
holds at most one `Geometry` component, and its coordinates are node-local (components.md §2).

## Definitions

### type:GeometryDim

- **Owner:** GEO

Whether a geometry payload is planar or volumetric (brief §5: planar and volumetric geometry).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GeometryDim {
    Planar,       // Polyline, Polygon, Mesh2
    Volumetric,   // Shape, Mesh (either class)
}
```

### type:Geometry

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum Geometry {
    /// The authored parametric form. Tessellated on demand (shapes.md); not editable vertex by vertex until baked.
    Shape(Shape),
    /// An explicit volumetric triangle mesh with its surface parameters. Produced by `geometry.bake_shape`, by import,
    /// or by a generator (SYN). Editable by the mesh commands of commands.md.
    Mesh(MeshGeometry),
    /// A planar geometry in the node's XY plane (metres).
    Planar(PlanarGeometry),
}

#[derive(Clone, Debug, PartialEq)]
pub struct MeshGeometry {
    pub mesh: Mesh3,                    // corner_uv must be Some (surface space is required, REQ-GEO-039)
    pub surfaces: Vec<SurfaceParam>,    // one per distinct part, ascending by part (REQ-GEO-071 of surface.md)
}

#[derive(Clone, Debug, PartialEq)]
pub enum PlanarGeometry {
    Polyline(Polyline2),
    Polygon(Polygon),
    Mesh2(Mesh2),
}

impl Geometry {
    /// The kind of the payload, for `GeometryDim` and for `err:geometry.wrong_geometry_kind`.
    pub fn kind_name(&self) -> &'static str;   // "shape", "mesh", "polyline", "polygon", "mesh2"
    pub fn dim(&self) -> GeometryDim;          // Shape and Mesh: Volumetric; Planar: Planar
}
```

`GeometryDim` above states whether the payload is planar or volumetric. The variant of a node's `Geometry` is part of
the canonical encoding (serialization.md) and changes only by a command.

### Decision: the Geometry payload has exactly three variants

A node's `Geometry` is one of `Shape`, `Mesh` and `Planar`. A bare `Curve` is **not** a payload (DEF-GEO-R1-039, ADR-0309 and ADR-0315):

- A curve that drives a tube is part of `Shape::Tube` (shapes.md), so it is stored inside the `Shape` variant.
- A curve used as a path, a rig chain or a motion spine is not geometry of the node. Such a curve is owned by the consumer that
  stores it (ANI for motion paths, RIG for chains) as `Curve3` or `Polyline3` data, not as `Geometry`.
- A planar outline is `Planar(Polyline)` or `Planar(Polygon)`; a planar triangulation is `Planar(Mesh2)`.

`Mesh` always wraps its `Mesh3` in `MeshGeometry`, because a mesh without a surface list and corner UVs is not a valid payload
(REQ-GEO-039). DATA's component description must name these variants (`_interfaces.md`, Contract issues, item 10; DEF-GEO-R1-039).

## Requirements

### REQ-GEO-039 — Geometry payload validity

- **Statement:** A `Geometry` value is valid when its inner value is valid under its own rules: a `Shape` under REQ-GEO-040
  of `shapes.md`; a `Mesh` under REQ-GEO-030 to REQ-GEO-032 of `mesh3.md` for its class and under REQ-GEO-071 of
  `surface.md` for its surfaces, with `corner_uv` present and every corner UV in `[0, 1]`; a `Planar` value under its own
  rules in `curves.md` and `planar.md`. A `Mesh` whose `corner_uv` is absent is `err:geometry.surface_invalid`.
- **Priority:** must

#### AC-GEO-039.1 — Each payload form is validated by its owner's rules

- **Criterion:** For 500 seeded payloads of each of the five inner forms (shape, mesh, polyline, polygon, mesh2), with one
  injected defect each, validation returns the error code of the owning rule and no other (exact). A mesh without `corner_uv`
  returns `err:geometry.surface_invalid`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, geo.payload_form, all(P, geo.defective_payload, holds(geo.validate_payload(P) == Err(geo.owning_rule_code(P)))))
    & all(P, geo.mesh_payload_without_corner_uv, holds(geo.validate_payload(P) == Err("geometry.surface_invalid"))).
evidence := [sampled_each(gen.DefectivePayloadOfForm, 500), universal].
```

#### AC-GEO-039.2 — Kind names and dimensions are fixed

- **Criterion:** `kind_name` and `dim` return the values of the table in this file for each variant (exact). The table has
  five rows, one per inner form.
- **Verification:** unit
- **Class:** exact

| Variant | `kind_name` | `dim` |
|---|---|---|
| `Shape` | `shape` | `Volumetric` |
| `Mesh` | `mesh` | `Volumetric` |
| `Planar(Polyline)` | `polyline` | `Planar` |
| `Planar(Polygon)` | `polygon` | `Planar` |
| `Planar(Mesh2)` | `mesh2` | `Planar` |

```formal
statement := all(V, geo.geometry_variant,
        (holds(V == Shape()) => (holds(geo.variant_kind_name(V) == "shape") & holds(geo.variant_dim(V) == Volumetric())))
        & (holds(V == Mesh()) => (holds(geo.variant_kind_name(V) == "mesh") & holds(geo.variant_dim(V) == Volumetric())))
        & (holds(V == Planar(Polyline())) => (holds(geo.variant_kind_name(V) == "polyline") & holds(geo.variant_dim(V) == Planar())))
        & (holds(V == Planar(Polygon())) => (holds(geo.variant_kind_name(V) == "polygon") & holds(geo.variant_dim(V) == Planar())))
        & (holds(V == Planar(Mesh2())) => (holds(geo.variant_kind_name(V) == "mesh2") & holds(geo.variant_dim(V) == Planar()))))
    & holds(array.len(geo.geometry_variants()) == 5).
evidence := [exhaustive, concrete].
```

## Invariants

### INV-GEO-039 — A stored Geometry is valid

- **Statement:** Every `Geometry` stored in a project satisfies REQ-GEO-039. Commands that would store an invalid payload
  return its error and leave the node unchanged.
- **Verification:** property

```formal
statement := all(G, geo.stored_geometry, holds(geo.validate_payload(G) == Ok()))
    & all(C, geo.geometry_command_case,
        holds(geo.stores_invalid_payload(C))
        => (holds(geo.command_result(C) == Err(geo.payload_error_code(C))) & holds(geo.node_after(C) == geo.node_before(C)))).
evidence := [universal, universal].
```

## Error behaviour

Validation returns the code of the owning rule (shapes, mesh3, surface, curves, planar). A `Mesh` without `corner_uv` returns
`err:geometry.surface_invalid`. Commands whose target kind is wrong return `err:geometry.wrong_geometry_kind` (commands.md).

## Edge cases

- An empty `Mesh` (`V = 0`, `T = 0`) is a valid `Surface` with an empty surface list (REQ-GEO-071 holds for zero parts).
  A `Mesh` with zero triangles and `V > 0` is not valid: each unreferenced vertex gives `err:geometry.vertex_unreferenced`
  (mesh3.md REQ-GEO-032, edge case "Mesh with positions and no triangles").
- A `Mesh` with `class = Solid` and zero triangles is invalid under REQ-GEO-032 (`inconsistent_winding`).
- `Planar(Mesh2)` carries no surface list: planar surface space is the node's XY plane in metres and is not a `SurfaceParam`
  (REN reads planar outlines directly).

## Resource constraints

The payload is bounded by the limits of its inner forms (mesh3.md §Resource constraints, planar.md, shapes.md). The surface list
adds at most `MAX_PARTS_PER_MESH` entries.

## Platform considerations

None beyond the inner forms.

## Security considerations

The payload comes from untrusted input (import, command, MCP). Validation of the inner forms runs before any of their arrays
are indexed, as stated in each form's file.

## Interaction behaviour

The viewport shows a `Shape` tessellated with the default `Tessellation`, and a `Mesh` as triangles. The variant of the payload
is shown in the inspector panel (UI) by `kind_name`.

## Testing requirements

Tests TEST-GEO-039 are specified in `tests.md`.

## Explicit non-responsibilities

- The node's transform, its identity and its other components are DATA's (components.md, asset-node.md).
- Skin, sockets, colliders and render layers are other owners' components; this payload does not include them.
