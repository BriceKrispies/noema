# Reference scenes and materials

This file is the exact content of the three reference scenes of the art direction. Each scene is a
value: every object has its primitive, its parameters, its pivot, its orientation, its material, its
shadow flag and its tags, and every view has its canvas, zoom, target and projection. An implementer
builds the scene from these tables alone, and the goldens of `reference-golden.md` are the canonical
renderer's output for them (ADR-0421). The scene data is written in the test sources of the art
direction crate as the in-memory `ENV` `Scene` value; no fixture file is read at test time.

## Conventions

- World axes are those of contracts section 7.2: +X right, +Y up, +Z toward the viewer. Object
  pivots are the centre of the base (`y = 0`) of the object unless the object row says otherwise.
- **Rotation.** A rotation about +Y by angle `theta` (radians, `theta = degrees * pi / 180`) maps an
  object-space offset `(x, y, z)` to the world offset `(x cos theta + z sin theta, y, -x sin theta + z cos theta)`.
  The rotation is applied before the translation to the pivot.
- **Primitives.** All tessellations are closed-form. Sines and cosines are evaluated by `eidovra-math`
  (contracts section 10 rule 3).
  - `Plane(sx, sz)`: the rectangle `[-sx/2, sx/2] x {0} x [-sz/2, sz/2]` in object space, two triangles,
    normal `(0, 1, 0)`.
  - `Disc(r)`: a horizontal fan of 64 triangles around `(0, 0, 0)` with vertices
    `(r cos(2 pi k / 64), 0, r sin(2 pi k / 64))`, `k = 0 .. 63`, normal `(0, 1, 0)`.
  - `Sphere(r)`: the UV sphere with 64 meridians and 32 parallels. Vertex `(i, j)` for `i` in `0..64`
    and `j` in `0..=32` is `(r cos(phi_j) cos(theta_i), r sin(phi_j), r cos(phi_j) sin(theta_i))` with
    `theta_i = 2 pi i / 64` and `phi_j = -pi/2 + pi j / 32`. Each quad of four vertices is two triangles.
  - `Cylinder(r, h)`: 32 sides from `(r cos(2 pi k / 32), y, r sin(2 pi k / 32))`, `y` in `{0, h}`, and
    two caps, each a fan of 32 triangles around its centre.
  - `Capsule(r, h)`: the sphere of radius `r` with 16 parallels in each hemisphere. The lower hemisphere
    is `j = 0 .. 16` of the sphere, centred at `(0, r, 0)`; the upper hemisphere is `j = 16 .. 32`,
    centred at `(0, h - r, 0)`. Both are joined by a `Cylinder(r, h - 2r)` whose base is at `y = r`.
    Its total height is `h`.
  - `Box(a, b, c)`: an axis-aligned box of size `a` (x), `b` (y), `c` (z) with its base centre at the
    pivot: `x` in `[-a/2, a/2]`, `y` in `[0, b]`, `z` in `[-c/2, c/2]`, twelve triangles.
- **Coverage.** Coverage and depth are the canonical renderer's rasteriser (REN) over these triangles,
  with the projection stated per view.
- **Projection.** Every view uses the projection preset `dimetric-2-1` (`preset.md`) at zoom 1. The
  camera places the view target at the canvas centre `(W / 2, H / 2)`; every canvas has even `W` and `H`,
  so this point is an integer. The view direction of the preset is world `-Z`, so that
  `view_distance_q = round_half_even(256 * (target.z - p.z))` in 1/256 metre (`pixel-rules.md`, `ShadeInput`).
- **Key light.** The preset light `to_light = (-1, 1, 1) / sqrt(3)` for every view.
- **Shadows.** A `casts_shadow` object writes the shadow map of the key light (REN, ADR-0411). Ground
  planes and discs never cast shadows. Every other object casts shadows unless its row says `no`.
- **Ids.** Object and material ids are allocated by the scene construction and do not affect golden
  bytes, which carry palette indices only (`reference-golden.md`).

## Reference materials

The eight materials used by the scenes. Each is created by `cmd:material.create` in the order given
in the setup list below; the pattern names refer to the patterns of `preset.md`.

| Name | Family | Ramp | Pattern | Roughness | Emissive | `dither_allowed` |
|---|---|---|---|---|---|---|
| `meadow-ground` | Earth | `earth-ochre` | none | Matte | none | true |
| `oak-trunk` | Wood | `wood-bark` | `bark-streaks` | Matte | none | true |
| `oak-canopy` | Foliage | `foliage-green` | `foliage-clusters` | Satin | none | true |
| `shrub` | Foliage | `foliage-deep` | none | Matte | none | true |
| `stone-far` | Stone | `stone-slate` | none | Matte | none | false |
| `character-cloth` | Fabric | `fabric-madder` | none | Matte | none | true |
| `creature-hide` | Fur | `fur-umber` | `scale-rows` | Matte | none | true |
| `stone-ground` | Stone | `stone-slate` | `stone-speckle` | Matte | none | true |

No material has an emissive rule in the reference scenes. The family defaults of `preset.md` are
unchanged by these materials.

## Scene REF-01 `meadow-edge`

- Canvas: 320 by 240 pixels. Views: `main`, zoom 1, target `(0, 1.0, 0)`; `close`, zoom 1, target
  `(-3, 0.8, 2)`.
- Tags: the oak asset (trunk and canopy together) carries tag `landmark`; the character carries tag
  `character`.

| Object | Primitive and parameters | Pivot and orientation | Material | Casts shadow | Tags |
|---|---|---|---|---|---|
| `ground` | `Plane(24, 24)` | centre `(0, 0, 0)`, rotation 0 | `meadow-ground` | no | none |
| `oak-trunk` | `Cylinder(0.4, 6.0)` | base `(0, 0, 0)`, rotation 0 | `oak-trunk` | yes | `landmark` |
| `oak-canopy` | `Sphere(4.5)` | centre `(0, 10, 0)` | `oak-canopy` | yes | `landmark` |
| `shrub-a` | `Sphere(0.9)` | centre `(-4, 0.9, 3)` | `shrub` | yes | none |
| `shrub-b` | `Sphere(0.9)` | centre `(3, 0.9, -2)` | `shrub` | yes | none |
| `shrub-c` | `Sphere(0.9)` | centre `(5, 0.9, 4)` | `shrub` | yes | none |
| `character` | `Capsule(0.2, 1.6)` | base `(-3, 0, 2)`, rotation 0 | `character-cloth` | yes | `character` |
| `creature` | `Box(1.1, 0.6, 0.4)` | base `(2, 0, -5)`, rotation 0 | `creature-hide` | yes | none |
| `distant-canopy` | `Sphere(6.0)` | centre `(0, 30, -60)` | `oak-canopy` | yes | none |
| `distant-hill` | `Disc(40)` | centre `(0, 0, -80)` | `stone-far` | no | none |

The oak's top is `10 + 4.5 = 14.5` m above the ground, so the oak is 14.5 m high, which is at least
`8 * 1.6 = 12.8` m (AC-ART-015.2). The character is 1.6 m tall. The creature is a body only: the
reference scene has no legs, so the body's 0.6 m height is its full height.

## Scene REF-02 `creature-grove`

- Canvas: 160 by 160 pixels. View: `main`, zoom 1, target `(0, 0.6, 0)`.
- Tags: none.

| Object | Primitive and parameters | Pivot and orientation | Material | Casts shadow | Tags |
|---|---|---|---|---|---|
| `ground` | `Plane(10, 10)` | centre `(0, 0, 0)`, rotation 0 | `stone-ground` | no | none |
| `creature-a` | `Box(1.1, 0.6, 0.4)` | base `(-1.2, 0, 0)`, rotation 0 degrees | `creature-hide` | yes | none |
| `creature-b` | `Box(1.1, 0.6, 0.4)` | base `(0, 0, 0.8)`, rotation 90 degrees | `creature-hide` | yes | none |
| `creature-c` | `Box(1.1, 0.6, 0.4)` | base `(1.1, 0, -0.6)`, rotation 200 degrees | `creature-hide` | yes | none |
| `outcrop-a` | `Box(0.8, 2.4, 0.8)` | base `(-3, 0, -3)`, rotation 0 | `stone-far` | yes | none |
| `outcrop-b` | `Box(0.8, 2.4, 0.8)` | base `(3, 0, -3)`, rotation 0 | `stone-far` | yes | none |

## Scene REF-03 `small-character-depth`

- Canvas: 256 by 192 pixels. View: `main`, zoom 1, target `(0, 1.2, 0)`.
- Tags: the character carries tag `character`. No landmark is present, so the `character-to-landmark`
  measure is vacuous for this scene (`constraints-metrics.md`).

| Object | Primitive and parameters | Pivot and orientation | Material | Casts shadow | Tags |
|---|---|---|---|---|---|
| `ground` | `Plane(40, 40)` | centre `(0, 0, 0)`, rotation 0 | `meadow-ground` | no | none |
| `character` | `Capsule(0.2, 1.6)` | base `(0, 0, 4)`, rotation 0 | `character-cloth` | yes | `character` |
| `layer-z<z>-x<x>` | `Sphere(2.5)`, one for each `z` in `-10, -30, -60, -90` and each `x` in `-8, -4, 0, 4, 8` | centre `(x, 2.5, z)` | `oak-canopy` | yes | none |

The `layer` objects are 20 spheres: four rows of five, one row per depth `z`. The view distances of
the rows are 10, 30, 60 and 90 m (`target.z - z`), so the four rows exercise the atmosphere levels of
`preset.md`.

## Scene setup for the goldens

The goldens are rendered from a project created by the following ordered commands. The harness
resolves names to the ids that the transition allocates; golden bytes do not depend on ids. Every
command names the project `P` that step 0 creates.

0. `cmd:project.new` (PER) creates the project `P`, and `cmd:document.create` (PER) with kind `Object`
   creates its one document `REF`. `REF` has no art direction override, so its effective art direction is
   the project value (AC-ART-001.1), and no `cmd:artdir.override_create` is issued.
1. `cmd:material.pattern_create` for `bark-streaks`, `scale-rows`, `foliage-clusters` and `stone-speckle`,
   in that order, each with the `PatternSpec` of `preset.md`.
2. `cmd:material.create` for the eight materials of the table above, in table order. A material that
   names a pattern names it by the pattern name of step 1; the harness substitutes the allocated id.
3. The art direction is `ArtDirection::preset(ArtDirPreset::Initial)` (REQ-ART-029); no art direction
   command is issued.
4. In document `REF`, for each object of the tables in table order: `cmd:asset.create` (DATA) creates the
   object's asset with its root node, `cmd:node.create` adds the surface node under it, `cmd:component.add`
   gives that node its `Geometry` component, `cmd:node.set_transform` places it, and `cmd:material.assign`
   with `document: REF` assigns the material of the table to the surface node (after its `Geometry`, as
   `err:material.no_surface_component` requires). Then, for each of the scenes REF-01, REF-02 and REF-03 in
   order, `cmd:scene.create` creates the scene in `REF` and `cmd:scene.object_add` adds each of its objects in
   table order.

The render of step 2 of `reference-golden.md` therefore uses the project value of `P`, because `REF` has no
override.

The preset is valid without this setup (`preset.md`); the setup is what the reference scenes require
(review DEF-ART-R1-022).

## Scene invariants

- Each scene has exactly the objects of its table: REF-01 has 10 objects, REF-02 has 6 and REF-03 has
  22.
- The canvas and views of each scene are those of its section. A change of any of them is a change of
  scene and needs a new scene id (ids are never reused).
- The scene data is the only source of the goldens' geometry. The test that builds each scene checks the
  object counts, the tags, the pivots and the landmark height of REF-01 (TEST-ART-024).

## Derived sizes at the preset

- The reference character of 1.6 m is 25.6 output pixels tall at zoom 1 (`min_character_px` 16 is met).
- The oak of 14.5 m is 232 output pixels tall at zoom 1 (`14.5 * 16`).

## References

- Contracts section 7.2 (spaces), section 10 (numerics), section 12 (seeds; the scenes draw no random values).
- ADR-0411 (shadow maps), ADR-0421 (reference scenes are fixed value documents, zoom 1): `spec/decisions/`.
- Projection preset and key light: `preset.md`, `model.md`.
