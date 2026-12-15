# 18 — Part bodies of the flora and environment outputs

Owner: GRM. This file closes DEF-GRM-R5-765. The descriptor of every flora and environment library declares one output `parts` of
type `GenType::Parts` (`synthesis/grammars/common.md` §6), whose elements are SYN `GenPart` values with a `PartBody`
(`synthesis/language/types.md` §3.1: `Mesh`, `Shape`, `Curve`, `Raster`, `Empty`). The run result is a `GrmOutput` whose parts are
`GrmPart` values with a `PartGeometry` (`01-common-model.md` §6). This file fixes the conversion, the rule PF-MAP, which SYN's native
library boundary applies to every part of `GrmOutput.parts` in order, exactly as rule PM-MAP of `common.md` §6.1 does for the fauna
library. `GrmOutput` stays the authoritative record: readability (09), physics (08) and the bounds of 01 §6 read `PartGeometry`, never
the `PartBody`.

## 1. Rule PF-MAP: `GrmPart` to `GenPart`

| `GenPart` field | Value |
|---|---|
| `key`, `ordinal` | `GrmOutput.keys[i].key` and `GrmOutput.keys[i].ordinal` of the part at index `i` |
| `emitter` | the node path `grm.<stage>`, where `<stage>` is the lowercase name of `keys[i].stage` (`grm.surface` for a chain, `grm.foliage` for a cluster) |
| `body` | by the table of §2 |
| `transform` | `GrmPart.transform`, composed on the right with the translation of §2 for the variants that place their own position (`Point`, `Particle`, `Box`) |
| `tags` | one tag, the region name of `GrmPart.material` converted to snake case (`BarkTrunk` gives `bark_trunk`); no tag for a `Heightfield` part |
| `material` | `None` (the colour band and the region ramp are ART's, read from `GrmOutput`) |

## 2. Body of every `PartGeometry` variant

| `PartGeometry` | Emitted by | `PartBody` | Exported by `export/generated-sources.md` §2 |
|---|---|---|---|
| `Polyline { points, radii }` | tree, bush, root, vine, grass blade, flower stem, water shoreline chains | `Shape(Shape::Tube { curve, radius, cuts: [], caps: CapKind::Flat })` with `curve = Curve::Polyline(points)` and `radius` by the rule below | yes, as a `MeshDecl` (tessellated by GEO, `geometry/tube.md`) |
| `Point { position, size }` | foliage clusters, flower centre, root collars | `Shape(Shape::Sphere { radius: size })`, translation `position` | yes |
| `Particle { position, size, .. }` | particle and atmosphere effects | `Shape(Shape::Sphere { radius: size })`, translation `position`; velocity and phase stay in `GrmOutput` | yes |
| `Box { centre, half_extents }` | props, atmosphere slab | `Shape(Shape::Box { half_extents })`, translation `centre` | yes |
| `Ring3 { points }` | flower petals, windows, doors | `Mesh`: the triangle fan about the mean `c` of the points, vertices `points` then `c`, triangles `(c, p_k, p_(k+1 mod n))` | yes |
| `Mesh { mesh }` | rocks, walls, roofs | `Mesh(mesh)` | yes |
| `Heightfield { grid }` | terrain surface, water surface | `Mesh`: vertex `(i * cell_m, heights[j * size + i], j * cell_m)` at index `j * size + i`; per cell `(i, j)` the triangles `(a, d, b)` and `(a, c, d)` with `a = (i, j)`, `b = (i + 1, j)`, `c = (i, j + 1)`, `d = (i + 1, j + 1)`, both facing `+y` | yes |
| `Polygon { .. }` | none: no flora-env kind emits it (a building footprint is a plan input, 06 §1.2) | not applicable | not applicable |

A mesh built by this table has `MeshClass::Surface`, every triangle in `PartId(0)` and no `corner_uv`. A `Curve` body is never produced, so `err:export.generated_unsupported` does not occur for any flora-env output. The `Ring3`
fan is valid because every `Ring3` emitted in grammar version 1 is convex: a window or door is a rectangle (06 §3.2), and the petal
outline of 03 §3.2 is the convex hexagon `(0, 0)`, `(w/2, 0.25 L)`, `(w/2, 0.75 L)`, `(0, L)`, `(-w/2, 0.75 L)`, `(-w/2, 0.25 L)` in the
head plane, lifted by the cup term.

Radius of a `Polyline`. With `n = points.len()` and the node radii `radii`:

- `n = 2`: `RadiusProfile::Linear { start: radii[0], end: radii[1] }`.
- `n >= 3`: `RadiusProfile::Samples(v)` with `n` samples, `v[k]` the radius at arc fraction `s_k = k / (n - 1)` found by linear
  interpolation of `radii` over the cumulative arc length of `points`. With equal node spacing this is `radii` itself. The end samples
  equal `radii[0]` and `radii[n - 1]` exactly.
- Every radius is positive and above `SHAPE_DIM_MIN` (`geometry/tolerances.md`): a tree, bush, root or vine radius is at least
  `tip_radius_m`, a blade tip radius is `0.15 * r_0` (03 §2.3), and a shoreline radius is `shoreline_band_m / 2`.

## 3. Requirements

### REQ-GRM-600 — Every output part has one exportable body

- **Statement:** Every part of a flora or environment `GrmOutput` becomes one `GenPart` by rule PF-MAP of this file, with the
  `PartBody` of §2 for its `PartGeometry`. No part body is `Curve`, `Raster` or `Empty`, so `err:export.generated_unsupported` is never
  raised for a flora-env output.
- **Priority:** must

#### AC-GRM-600.1 — Body variant per geometry variant

- **Criterion:** For the worked oak, bush, grass patch, flower, rock, terrain, water, building, prop, particle and atmosphere outputs,
  the converted `Parts` has the same length and order as `GrmOutput.parts`, each `GenPart` has the key and ordinal of the `keys` record
  of the same index, and its body variant is `Shape` for `Polyline`, `Point`, `Particle` and `Box`, and `Mesh` for `Ring3`, `Mesh` and
  `Heightfield`, in 100% of parts. No body is `Curve`, `Raster` or `Empty`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(grm.worked_outputs(), O =>
        array.len(grm.pf_map(O)) == array.len(parts(O))
        and array.all(array.map(I =>
            key(array.get(grm.pf_map(O), I)) == key(array.get(keys(O), I))
            and ordinal(array.get(grm.pf_map(O), I)) == ordinal(array.get(keys(O), I))
            and ( (variant_name(geometry(array.get(parts(O), I))) == "Polyline"
                   or variant_name(geometry(array.get(parts(O), I))) == "Point"
                   or variant_name(geometry(array.get(parts(O), I))) == "Particle"
                   or variant_name(geometry(array.get(parts(O), I))) == "Box")
                  -> variant_name(body(array.get(grm.pf_map(O), I))) == "Shape"
                ; ( (variant_name(geometry(array.get(parts(O), I))) == "Ring3"
                     or variant_name(geometry(array.get(parts(O), I))) == "Mesh"
                     or variant_name(geometry(array.get(parts(O), I))) == "Heightfield")
                    -> variant_name(body(array.get(grm.pf_map(O), I))) == "Mesh"
                  ; false ) )
            and variant_name(body(array.get(grm.pf_map(O), I))) \== "Curve"
            and variant_name(body(array.get(grm.pf_map(O), I))) \== "Raster"
            and variant_name(body(array.get(grm.pf_map(O), I))) \== "Empty", array.range(0, array.len(parts(O)))),
          B => B))).
evidence := concrete.
```

#### AC-GRM-600.2 — Polyline radius profile

- **Criterion:** For 1000 seeded polylines of 2 to 64 points with positive radii, the tube of the converted body has `Linear` radius
  for 2 points and `Samples` with `n` samples for `n >= 3`; the first and last radius equal the node radii bit for bit, and each
  sample equals the arc-length interpolation of the node radii within `1e-12` relative tolerance.
- **Verification:** numerical
- **Class:** approximate (tolerance `1e-12` relative)

```formal
statement := all(G, part_geometry,
        holds(( array.len(points(G)) == 2
              -> grm.tube_radius(G) == Linear(array.get(radii(G), 0), array.get(radii(G), 1))
              ; variant_name(grm.tube_radius(G)) == "Samples"
                and array.len(samples(grm.tube_radius(G))) == array.len(points(G))
                and array.get(samples(grm.tube_radius(G)), 0) == array.get(radii(G), 0)
                and array.get(samples(grm.tube_radius(G)), array.len(points(G)) - 1) == array.get(radii(G), array.len(points(G)) - 1)
                and array.all(array.map(K =>
                      f64.abs(array.get(samples(grm.tube_radius(G)), K)
                              - grm.radius_at_arc_fraction(G, f64.of_int(K) / f64.of_int(array.len(points(G)) - 1)))
                      =< 1.0e-12 * f64.abs(grm.radius_at_arc_fraction(G, f64.of_int(K) / f64.of_int(array.len(points(G)) - 1))), array.range(0, array.len(points(G)))),
                    B => B) ))).
evidence := sampled(gen.SeededPolyline, 1000).
```

#### AC-GRM-600.3 — Export of the tree, bush and grass outputs

- **Criterion:** The tree, bush and grass outputs of the scenario of `reference-scenarios/SCN-02-interactive-vegetation-2.md` with
  `physics_enabled = false` compile under `export/generated-sources.md` §2 with one `MeshDecl` per part and no
  `err:export.generated_unsupported`; the `MeshDecl.part` text of each equals the part key text.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scenario("SCN-02"), outputs([tree, bush, grass]), physics_enabled == false].
do := [compile_generated_sources(outputs)].
expect := [mesh_decl_count == part_count, compile_result \== Err("export.generated_unsupported"), mesh_decl_part_text == part_key_text].
```

### TEST-GRM-600 — Part bodies of the flora outputs

- **Verifies:** AC-GRM-600.1, AC-GRM-600.2, AC-GRM-600.3
- **Method:** unit, numerical, integration

Converts the worked outputs of 10 and checks the body variant, key, ordinal and order of every part; checks the radius profile of
seeded polylines against the arc-length interpolation; compiles the three scenario outputs with physics off and checks that no
generated-source error is returned and that the mesh count equals the part count.
