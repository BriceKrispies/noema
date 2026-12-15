# 04 — Surface, patterns, extremities and regions

Owner: GRM. Stages S3 (extremity geometry), S9 (surface assignment) and S10 (regions) of `02-pipeline.md`
§2. This file fixes the surface cell grid of every Body part, how ART patterns become material roles
on those cells, the countershade and outline rules, the geometry of each extremity variant, and the
region records that EXP turns into material names. Material colours are never a GRM concern: GRM emits
`MaterialRole` values and ART maps each role to a ramp entry (`01` §1.3, ART `ColorRamp`).

---

## 1. Overview

| Output | Stage | Owner of the type |
|---|---|---|
| `PartMesh` of kind `Extremity` | S3 | GRM (`02` §1), geometry type `Mesh3` from GEO |
| `PartSurface` (cell roles) | S9 | GRM |
| `RegionRecord` | S10 | GRM (`02` §1) |

Patterns are read from ART's pattern library. GRM never defines a pattern kind (`01` §1.3). The pattern
types `Pattern`, `PatternKind`, `Polarity`, `StripeAxis` and the sampling function `sample_pattern` are
owned by ART (`rendering/art-direction/materials-patterns.md`).

---

## 2. Surface model

### 2.1 Cell grid

A Body part with `rings = R` and `sides = K` (`02` §2.3) has a cell grid of `R × K` cells. Cell
`(j, k)` covers ring interval `[j, j+1)` and side interval `[k, k+1)`, with centre parameters

```text
u_c = (j + 0.5) / R          in (0, 1)
v_c = (k + 0.5) / K          in (0, 1)
index(j, k) = j * K + k      row-major, ring-major
```

Every triangle of `02` §2.3 belongs to exactly one cell (rule R-CAP of `02` §2.3). A quad between rings
`j`, `j+1` and sides `k`, `k+1` is two triangles of cell `(j, k)`. The two cap fans are assigned to the
rim cells: the start cap's fan triangle at side `k` belongs to cell `(0, k)`, and the end cap's to
cell `(R-1, k)`. So every interior cell has two triangles, and every rim cell has three. The cell count
is `C = R · K`, at most `48 · 64 = 3072` (`02` §4.1). Every cell carries one role.

### 2.2 Surface metric and pattern sample point

ART patterns are sampled in surface-metric coordinates (metres), not in `(u, v)`. For a cell of a part
with `length_m = L`, radii `ry`, `rz` and the perimeter `P` of its section (below):

```text
P         = pi · (3(ry + rz) - sqrt((3 ry + rz)(ry + 3 rz)))   Ramanujan's approximation of the ellipse
            perimeter (Ramanujan 1914, with ry, rz at the mid station); with ry = rz it is exact: 2 pi r
N         = max(1, round_half_even(P / P_v))                    whole periods around the circumference
P_v       = Pattern.circumferential_period_m (ART, Consumes table of _interfaces.md)
point     = [ u_c · L + off_u ,  v_c · N · P_v + off_v ]
```

`pi` is the `f64` constant `3.141592653589793`. `off_u` and `off_v` are the per-copy pattern phase of
§4.2. ART samples patterns in integers (`materials-patterns.md`, ADR-0428), so GRM makes the lattice once per binding and
copy and samples each cell in integers, with the plan's `pixels_per_metre` `ppm` (`GrmArtInputs`, `01` §1.4):

```text
lat     := pattern_lattice(&P, ppm)?                  ART, once per binding; Err fails S9 (path circumferential_period_m)
point_q := metric_fixed(point, ppm)?                  ART boundary value: floor(256 · m · ppm) per component, [i32; 2]; Result<[i32; 2], ArtDirError>
s       := sample_pattern(&lat, point_q)?.delta       ART, [i32; 2] input; PatternSample.delta is in {-1, 0, +1}
```

`Q = lat.circumference_q` is the number of lattice units in one circumferential period. `Q` is a lattice quantity of ART and is never the sides count `K` of this document (`K` is `sides`, `02` §2.3). An `Err` from each ART
call (`pattern_lattice`, `metric_fixed` and `sample_pattern`) fails S9 with `err:grm.pattern_sample_failed` (`08` §2), with the stage and the key of the copy as details.

**Periodic wrap (rule R-WRAP).** Because `v_c` ranges over the cell centres `(k + 0.5)/K` and the
metric period around the circumference is `N · P_v`, a pattern whose samples repeat every `P_v` in its
circumferential coordinate is continuous across the seam: the sample at `v = 0` and at `v = 1` coincide. R-WRAP is
the lattice periodicity of ART (`sample_pattern(lat, (s, t + Q)) = sample_pattern(lat, (s, t))`, `Q = lat.circumference_q`,
AC-ART-017.6), so GRM needs no test of its own for the seam beyond the S9 golden cells. The period is
`Pattern.circumferential_period_m` (`P_v`, ART, `materials-patterns.md`, the field named in `_interfaces.md`).

### 2.3 Feature role

For a cell with a selected pattern `P` and a `PatternBinding` whose `feature_role` is `R_f`:

```text
s = sample_pattern(&lat, metric_fixed(point, ppm)?)?.delta   an Err of each ART call fails S9 (§2.2)
role = R_f    if s == sign(P.polarity)      Light gives +1, Dark gives -1
role = base   otherwise
```

`base` is the copy's region base (`SurfacePlan.base_role`, §6). A cell that matches no binding has role
`base`.

### 2.4 Countershade

`SurfacePlan.countershade = Some(h)` gives the belly shading rule. For every cell whose role after §2.3
is `base`, and whose rest-pose world height is below `h`, the role becomes `MaterialRole::Shadow`.
Cells that already carry a pattern feature keep it. The rest-pose world height of a cell is the `y` of
its centre point in the rest pose after the ground shift of `03` §3:

```text
p_centre = (u_c · L,  ry(u_c) · cos(theta_k),  rz(u_c) · sin(theta_k)),  theta_k = 2 · pi · (k + 0.5) / K
y_world  = (rest_C · p_centre).y
```

`ry(u_c)` and `rz(u_c)` are the profile values of `02` §2.3. The countershade height `h` is in metres,
`[0.0, 2.0]` (`01` §1.3). For a creature with `h = 0` no cell is below the height, so the rule is off.

### 2.5 Outline

`SurfacePlan.outline = true` marks the rim of every Body part: cells with `j = 0` or `j = R - 1` take
`MaterialRole::Outline`, after §2.3 and §2.4. This is the cap-rim outline. The silhouette outline of the
rendered image is ART's `OutlinePolicy` (`rendering/art-direction/pixel-rules.md`) and is not a GRM
output. The rim rule exists so that a plan can request a dark edge at every joint without a pattern.

### 2.6 Binding selection

Bindings are evaluated in order. For each Body copy `c`, the first binding `b` whose selector matches `c`
governs `c`; later bindings do not apply to `c`. A copy with no matching binding has every cell at `base`.

```text
match(All, c)             = true
match(Roles(rs), c)       = c.role in rs
match(KeyPrefix(p), c)    = the elements of p are the leading elements of key(c), element by element
match(Keys(ks), c)       = key(c) is in ks
```

Element-wise prefix matching means `trunk.leg` matches `trunk.leg.right.shin` and does not match
`trunk.legs`. Limits: `Roles` has at most 16 entries, `Keys` at most 64, and `bindings` at most 32
(`08` §3).

### 2.7 Determinism of the pattern phase

ART fixes a pattern's seed to its `seed_key` (`materials-patterns.md`, seed of a pattern). Without a
per-copy phase every creature sharing a pattern would have identical spot positions. §4.2 adds the
phase.

---

## 3. S9 surface algorithm

```text
SURFACE(part c, binding list B, plan SurfacePlan):
  b      := first binding in B matching c, or none
  base   := SurfacePlan.base_role
  lat    := pattern_lattice(b.pattern, ppm)?  if b exists        (§2.2; once per copy and binding)
  for j in 0 .. R:
    for k in 0 .. K:
      cell := base
      if b exists:
        point := [u_c·L + off_u, v_c·circ + off_v]               (§2.2, §4.2)
        s     := sample_pattern(&lat, metric_fixed(point, ppm)?)?.delta  (an Err of each call fails S9 with err:grm.pattern_sample_failed, 08 §2)
        if s == sign(b.pattern.polarity): cell := b.feature_role  (§2.3)
      if countershade is Some(h) and cell == base and y_world(j,k) < h:
        cell := Shadow                                           (§2.4)
      if outline and (j == 0 or j == R - 1):
        cell := Outline                                          (§2.5)
      emit cell at index(j, k)
  return PartSurface { key, ordinal, rings: R, sides: K, cells }
```

Output per copy is deterministic given the copy record, the binding, the phase and `pattern` (ART).

### type:PartSurface
- **Owner:** GRM

```rust
pub struct PartSurface {
    pub key: SemanticKey,                     // the copy's key (01 §2.1)
    pub ordinal: u32,                         // the copy's ordinal (01 §3.5)
    pub rings: u32,                           // R, from 02 §2.3; 3..=48
    pub sides: u32,                           // K, from 02 §2.3; 6..=64
    pub cells: Vec<MaterialRole>,             // length R * K; cell (j, k) at index j * K + k (row-major, ring-major)
}
```

The derived id of a `PartSurface` uses node path `grm.surface` and the copy's ancestor path (`02` §5).
`cells` holds `MaterialRole` values only; it holds no colour (REQ-GRM-057). `index(j, k) = j * K + k` is
the one cell index convention used by `02` §2.3 and §4.1 and by `10` §2.

Cost: one `sample_pattern` per cell with a binding, at most `3072` calls per copy, which is the
pattern-point bound of `02` §4.1 (4 096). A copy's S9 is one job step.

---

## 4. Evaluation bounds and phase

### 4.1 Bounds

| Quantity | Bound | Source |
|---|---|---|
| Cells per Body part | 3 072 | `48 · 64` |
| Pattern samples per step | 3 072 (≤ 4 096) | `02` §4.1 |
| Bindings per plan | 32 | `08` §3 |
| `Roles` entries per selector | 16 | `01` §1.3 |
| `Keys` entries per selector | 64 | `01` §1.3 |

### 4.2 Pattern phase

Each copy draws two phase values from its copy seed (`01` §5.3) with draw indices not used by `01`
§5.4:

```text
off_u = 1.0 · draw_unit_f64(copy_seed, ordinal * 16 + 12)     metres, [0, 1)
off_v = 1.0 · draw_unit_f64(copy_seed, ordinal * 16 + 13)     metres, [0, 1)
```

The phase depends on the copy key and the ordinal only through the seed, so a change of the global seed
moves every copy's pattern, a change of one copy's length does not move other copies' patterns, and a
change of the pattern itself keeps the phase. The shift of up to one metre covers several periods of
any ART pattern (the smallest period is `0.05` m), so the phase varies the layout across copies.

---

## 5. Extremity geometry (S3)

### 5.1 Frame and placement

An extremity belongs to a leaf copy `c` with bone length `L`. Its `PartMesh` is expressed in `c`'s
bone-local frame. Every primitive below is given first in tail-local coordinates `(x, y, z)` with origin
at the leaf tail, then translated by `(L, 0, 0)`. `+X` is along the bone, `+Y` up, `+Z` right.

Each primitive is tessellated by GEO's explicit-count path, `tessellate_with_counts(shape, counts)`
(`geometry/shapes.md` REQ-GEO-049, type `ExplicitCounts`, ADR-0320), which GRM names as its caller. GEO's
chord-error path (REQ-GEO-041) is not used, because it derives counts from `max_chord_error` and cannot give
fixed counts. The counts are fixed by this section and no other:

| Primitive | `ExplicitCounts { sides, bands }` | Rings per hemisphere |
|---|---|---|
| sphere (`Tip`, pad ellipsoid, capsule end caps) | `sides = 8`, `bands = 8` | 4 |
| ellipsoid (pad of `Paw`) | `sides = 8`, `bands = 8` | 4 |
| capsule (toes, fingers, palm, shank, feathers, rays) | `sides = 8`, `bands = 8` | 4 per end cap |
| frustum (claws, `Hoof`, `Beak`, `Tarsus` claws) | `sides = 8` (frusta use `sides` only) | n/a |

The chord error that the grammar accepts is not bounded by `max_chord_error` (REQ-GEO-049 says the caller is
responsible). At `sides = 8` the sagitta of an eight-sided ring is `1 - cos(pi / 8)` ≈ 0.0761 of the ring radius, so
each primitive's surface lies within 7.61 % of its radius from the true surface, a bound that the grammar states and
does not tune per part. Boxes are not used. Each generated primitive is a closed orientable mesh with its own vertices.
Each primitive is checked by `qry:geometry.check_mesh` with the class of REQ-GEO-040 before concatenation (§5.3). The
counts are part of the S3 stage hash, because the tessellation is a pure function of the primitive's parameters and its
counts. Primitive `i` of a part is translated by an extra `(0, 0, i · 1e-4)` metres (along `z`, so that the offset never moves the lowest vertex of §5.4) so that no two primitives share a
vertex position (`geometry/mesh3.md` REQ-GEO-033 reports coincident vertices). The pole vertices of spheres and
ellipsoids are part of the mesh, so the lowest vertex of a sphere-based primitive lies exactly at its radius below its
centre (REQ-GEO-042, REQ-GEO-043).

### 5.2 Variants

| Variant | Primitives (tail-local, metres) | Count |
|---|---|---|
| `Paw { toes, toe_len_m, toe_radius_m, claw_len_m, pad_radius_m }` | pad: ellipsoid centre `(0, 0, 0)`, radii `(1.4 · pad_radius_m, pad_radius_m, 1.2 · pad_radius_m)`, so its lowest point along `-Y` is `-pad_radius_m` (the contact radius of §5.4). Toe `i`: capsule from `(0.6·pad, -0.4·pad, z_i)` to `(0.6·pad + toe_len_m, -0.4·pad, z_i)`, radius `toe_radius_m`, with `z_i = (i - (toes - 1)/2) · 2 · toe_radius_m`. Claw `i`: frustum whose axis is `+X` (its base centre is the toe tip `(0.6·pad + toe_len_m, -0.4·pad, z_i)`), base radius `toe_radius_m`, tip radius `0.2 · toe_radius_m`, length `claw_len_m` along `+X`, when `claw_len_m > 0` | `1 + toes (+ toes)` |
| `Hoof { radius_m, height_m }` | frustum on the vertical axis through the tail (axis `Y`): base radius `radius_m` with its base centre at `y = -height_m`, top radius `0.85 · radius_m` at `y = 0`; its lowest point is `(0, -height_m, 0)` | 1 |
| `Hand { fingers, finger_len_m, finger_radius_m }` | palm: capsule from `(0,0,-1.5 · r_f)` to `(0,0,1.5 · r_f)`, radius `1.5 · r_f`, where `r_f = finger_radius_m`. Finger `i`: capsule from `(0.5 · r_f, 0, z_i)` to `(0.5 · r_f + finger_len_m, 0, z_i)`, radius `r_f`, `z_i = (i - (fingers - 1)/2) · 2 · r_f` | `1 + fingers` |
| `Tarsus { claws, claw_len_m }` | shank: capsule from `(0,0,0)` to `(claw_len_m, 0, 0)` with radius `0.01 · L`, floored at `0.0005` m. Claw `i`: frustum whose axis is `+X` (base centre `(claw_len_m, 0, z_i)`), length `claw_len_m` along `+X`, base radius `0.3 · claw_len_m`, tip radius `0.2 · 0.3 · claw_len_m`, `z_i = (i - (claws - 1)/2) · 0.6 · claw_len_m`; zero claws means shank only | `1 + claws` |
| `Beak { len_m, depth_m }` | frustum from `(0,0,0)` to `(len_m, 0, 0)`, base radius `depth_m`, tip radius `0.25 · depth_m` | 1 |
| `Fan { feathers, span_deg, feather_len_m }` | feather `i`: capsule from `(0,0,0)` along the direction at angle `phi_i` in the XZ plane, `phi_i = -span_deg/2 + span_deg · i/(feathers - 1)` (`phi_0 = 0` when `feathers = 1`), length `feather_len_m`, radius `0.12 · feather_len_m` | `feathers` |
| `FinRays { rays, ray_len_m }` | ray `i` is a capsule of length `ray_len_m` and radius `0.0005` m from `(0,0,0)` along the direction at angle `phi_i` in the XY plane, `phi_i = -90° + 180° · i/(rays - 1)` | `rays` |
| `Tip { radius_m }` | sphere at `(0, 0, 0)` of radius `radius_m` | 1 |

All angles in the table are converted by the single degrees-to-radians function (`01` §5.2). The
primitives of one variant may overlap each other (a toe starts inside the pad, a finger inside the palm,
every feather starts at the origin); §5.3 states why that is allowed.

**Raw part values.** Every primitive of an extremity `PartMesh` has one distinct raw `Mesh3::parts` value, assigned
from 0 in the order of the Primitives column. For `Paw`, the pad takes 0, toe `i` takes `1 + i` and claw `i` takes
`1 + toes + i`. For every other variant the primitives take 0, 1, 2, ... in the same order. A `Paw` with `toes = 4`
and `claw_len_m > 0` therefore exposes the nine values 0 to 8 in ascending order, and a `Hoof` exposes exactly one
value, 0 (`AC-GRM-140.2`).

### 5.3 Mesh class and components

An extremity mesh is the union of its primitives, which are closed and may intersect one another. The
union is **not** a manifold: where two primitives meet, their surfaces cross. GRM never performs a boolean
union (ADR-0305, REQ-GEO-047), so the intersections are kept as they are. The class of an extremity mesh is
therefore `MeshClass::Surface` (`geometry/mesh3.md`), which requires only the front-side agreement of its
own triangles and no closure. Closure is checked **per primitive**, before concatenation: each
primitive, as its own mesh, is a closed orientable 2-manifold under `geometry/mesh3.md` REQ-GEO-032
(AC-GRM-054.3). A Body part is a single closed tube with caps and is `MeshClass::Solid`.

### 5.4 Contact radius

The contact radius `r_c` is the depth of the lowest point of the extremity geometry below the leaf's tail, so that no
primitive of the extremity lies below `tail.y - r_c` (ADR-0298). It is computed by S3 from the parameters of the
variant and stored in the extremity record. Its use is the ground rule (`03` §3) and the foot sphere (`03` §6):

| Variant | Contact radius `r_c` (m) |
|---|---|
| `Paw` | `max(pad_radius_m, 0.4 · pad_radius_m + toe_radius_m)` (the pad ellipsoid reaches `pad_radius_m`; a toe or a claw reaches `0.4 · pad_radius_m + toe_radius_m`) |
| `Hoof` | `height_m` (the frustum base is at `y = -height_m`, and its lowest point is that base centre's lowest point, `-height_m`) |
| `Tip` | `radius_m` (the sphere's pole is at `-radius_m`) |
| `Tarsus` | `max(shank radius, 0.3 · claw_len_m)` when `claws > 0`, else the shank radius (`0.01 · L`, floored at `0.0005` m); the shank reaches `-shank radius` and a claw base reaches `-0.3 · claw_len_m` |
| `Hand`, `Beak`, `Fan`, `FinRays` | `0.0` (none of these is a Foot extremity, `03` §7.1) |

Every primitive of a Foot extremity lies at or above `tail.y - r_c`, and the lowest vertex of each Foot variant lies
exactly at `tail.y - r_c` (the pad or a toe for `Paw`, the base centre of the `Hoof`, the pole of a `Tip`, the shank or a
claw base for `Tarsus`), so the ground rule of `03` §3 and the geometry agree (AC-GRM-055.1). A `Tip` extremity on a leaf with IK role `Foot`
is a Foot extremity and has a contact sphere (`03` §6, pairing of `03` §7.1). A leaf with IK role `Hand` or `Tip`
has no contact point, and a `Hand` extremity has no Foot contact.

### 5.5 Per-triangle roles of an extremity (S3 output)

S3 writes `PartMesh.primitive_roles` (`02` §1): one `MaterialRole` per triangle of the extremity mesh, in
triangle order. A triangle takes the role of the primitive it was generated from, by the table of §6.
Every triangle has exactly one role, so the extremity's material groups are fully determined by S3
(REQ-GRM-054, AC-GRM-054.4). Each primitive is generated closed (§5.3), so no triangle is unassigned.

---

## 6. Regions (S10)

Regions are the export's material groups. GRM creates one region per Body copy; extremity primitives
belong to the region of their owner copy.

```text
regions := for each Body copy c, in canonical order (key bytes, then expansion index of c, `01` §3.5):
    RegionRecord {
        region_id: its index in that order,
        key: key(c),
        ordinal: ordinal(c),
        expansion_index: the position of c in the expanded list,
        base: SurfacePlan.base_role,
        name: key(c) + "#" + expansion_index(c),
    }
```

Within a region, the extremity primitives take the role of their kind. Every primitive of every variant of §5.2 has one
row here, so every triangle of an extremity has exactly one role (§5.5, REQ-GRM-054):

| Extremity | Role of its primitives |
|---|---|
| `Paw` pad | `Base` |
| `Paw` toes | `Base` |
| `Paw` claws, `Tarsus` claws | `Claw` |
| `Tarsus` shank | `Base` |
| `Hoof`, `Hand` | `Base` |
| `Beak` | `Mouth` |
| `Fan`, `FinRays` | `Membrane` |
| `Tip` | `Base` |

The region name is the EXP material name seed (`02` §1). It is unique because the expansion index is unique in
the artifact set (`01` §3.5): two copies that share a semantic key and an ordinal under different parent copies (`01`
§2.5) still have different expansion indices, so their names and their sort positions never tie. The sort uses the
expansion index as its last key, so the region order is total.

---

## 7. Requirements

### REQ-GRM-050 — Cell grid of every Body part
- **Statement:** Every Body part shall have a cell grid of `R × K` cells that partitions its triangles, with each cell covering two quad triangles, and each rim cell additionally one cap triangle (§2.1).
- **Priority:** must

#### AC-GRM-050.1 — Grid and triangle cover
- **Criterion:** For every Body part of every reference artifact set, the triangles of the part partition into `R · K` groups, where each interior cell is a group of two quad triangles, each rim cell in ring `0` or `R - 1` is a group of two quad triangles plus one cap triangle (`02` §2.3, rule R-CAP), and every triangle is in exactly one group; `cells.len() = R · K`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R),
        array.len(surface(A)) == array.len(array.filter(parts(A), P => kind(P) == Body()))
        and array.all(array.range(0, array.len(surface(A))), N => (
            Sf is array.get(surface(A), N),
            Pm is array.get(array.filter(parts(A), P => kind(P) == Body()), N),
            Nt is array.len(triangles(mesh(Pm))),
            array.len(cells(Sf)) == rings(Sf) * sides(Sf)
            and Nt == 2 * rings(Sf) * sides(Sf) + 2 * sides(Sf)
            and array.all(array.range(0, Nt), T => grm.triangle_cell(Pm, T) < rings(Sf) * sides(Sf))
            and array.all(array.range(0, rings(Sf) * sides(Sf)), C =>
                array.len(array.filter(array.range(0, Nt), T => grm.triangle_cell(Pm, T) == C))
                == ( (C < sides(Sf) or C >= (rings(Sf) - 1) * sides(Sf)) -> 3 ; 2 ))))))).
evidence := exhaustive.
```

### REQ-GRM-051 — Patterns are sampled in surface metric through ART
- **Statement:** Pattern roles shall be computed by calling ART's `sample_pattern` at the surface-metric point of §2.2, with the phase of §4.2 and the selection rule of §2.3.
- **Priority:** must

#### AC-GRM-051.1 — Sample point and selection
- **Criterion:** For a fixed binding and copy, the cell role equals `feature_role` if and only if `sample_pattern(...).delta == sign(polarity)`, for all cells of the copy. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => array.all(array.range(0, array.len(segments(A))), I => (
            Ms is array.filter(bindings(surface(plan(In))), Bd => grm.match(selector(Bd), array.get(segments(A), I))),
            ( array.len(Ms) >= 1 and (\+ base_role(surface(plan(In))) == feature_role(array.get(Ms, 0)))
              and outline(surface(plan(In))) == false and countershade(surface(plan(In))) == None()
              -> array.all(array.range(0, array.len(cells(array.get(surface(A), I)))), C =>
                   (array.get(cells(array.get(surface(A), I)), C) == feature_role(array.get(Ms, 0)))
                   == (grm.cell_sample_delta(In, I, C) == case(polarity(array.get(array.filter(patterns(art(In)), Pt => name(Pt) == pattern(array.get(Ms, 0))), 0)), [Light() => 1, Dark() => -1])))
              ; true ))),
        Err(_) => true]))).
evidence := universal.
```

#### AC-GRM-051.2 — Phase range
- **Criterion:** For 1 000 random copies, `off_u` and `off_v` are in `[0.0, 1.0)` and are equal when recomputed from the same copy seed. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => array.all(array.range(0, array.len(segments(A))), I => (
            Cs is grm.copy_seed(seed(In), I),
            Ou is 1.0 * draw_unit_f64(Cs, ordinal(array.get(segments(A), I)) * 16 + 12),
            Ov is 1.0 * draw_unit_f64(Cs, ordinal(array.get(segments(A), I)) * 16 + 13),
            0.0 =< Ou and Ou < 1.0 and 0.0 =< Ov and Ov < 1.0
            and grm.s9_phase_used(A, I) == [Ou, Ov])),
        Err(_) => true]))).
evidence := sampled(gen.GrammarInput, 1000).
```

### REQ-GRM-052 — Countershade and outline rules
- **Statement:** The countershade and outline rules shall apply only as §2.4 and §2.5 state, in the order of §3.
- **Priority:** must

#### AC-GRM-052.1 — Countershade touches only base cells
- **Criterion:** With `countershade = Some(h)`, every cell whose role is `Shadow` has either been assigned `Shadow` by countershade (base before, height below `h`) or by a pattern feature whose role is `Shadow`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => array.all(array.range(0, array.len(segments(A))), I => (
            Ms is array.filter(bindings(surface(plan(In))), Bd => grm.match(selector(Bd), array.get(segments(A), I))),
            case(countershade(surface(plan(In))), [
                Some(H) => array.all(array.range(0, array.len(cells(array.get(surface(A), I)))), C =>
                    ( array.get(cells(array.get(surface(A), I)), C) == Shadow()
                      -> ( ( ( array.len(Ms) >= 1 and grm.cell_sample_delta(In, I, C) == case(polarity(array.get(array.filter(patterns(art(In)), Pt => name(Pt) == pattern(array.get(Ms, 0))), 0)), [Light() => 1, Dark() => -1]) ) and feature_role(array.get(Ms, 0)) == Shadow() )
                           or ( (\+ ( array.len(Ms) >= 1 and grm.cell_sample_delta(In, I, C) == case(polarity(array.get(array.filter(patterns(art(In)), Pt => name(Pt) == pattern(array.get(Ms, 0))), 0)), [Light() => 1, Dark() => -1]) )) and base_role(surface(plan(In))) == Shadow() )
                           or ( (\+ ( array.len(Ms) >= 1 and grm.cell_sample_delta(In, I, C) == case(polarity(array.get(array.filter(patterns(art(In)), Pt => name(Pt) == pattern(array.get(Ms, 0))), 0)), [Light() => 1, Dark() => -1]) )) and grm.cell_world_height(A, I, C) < H ) )
                      ; true )),
                None() => true]))),
        Err(_) => true]))).
evidence := universal.
```

#### AC-GRM-052.2 — Outline on rims only
- **Criterion:** With `outline = true`, every cell of rings `0` and `R - 1` has role `Outline` and no cell of other rings has role `Outline` unless a pattern binding assigns it. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => ( outline(surface(plan(In))) == true
                  -> array.all(array.range(0, array.len(segments(A))), I =>
                       array.all(array.range(0, array.len(cells(array.get(surface(A), I)))), C => ( (C < sides(array.get(surface(A), I)) or C >= (rings(array.get(surface(A), I)) - 1) * sides(array.get(surface(A), I))) -> array.get(cells(array.get(surface(A), I)), C) == Outline() ; true )))
                  ; true ),
        Err(_) => true])))
    & all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => ( outline(surface(plan(In))) == true
                  -> array.all(array.range(0, array.len(segments(A))), I => (
                       Ms is array.filter(bindings(surface(plan(In))), Bd => grm.match(selector(Bd), array.get(segments(A), I))),
                       array.all(array.range(0, array.len(cells(array.get(surface(A), I)))), C =>
                         ( ( (\+ (C < sides(array.get(surface(A), I)) or C >= (rings(array.get(surface(A), I)) - 1) * sides(array.get(surface(A), I)))) and array.get(cells(array.get(surface(A), I)), C) == Outline() )
                           -> ( ( array.len(Ms) >= 1 and grm.cell_sample_delta(In, I, C) == case(polarity(array.get(array.filter(patterns(art(In)), Pt => name(Pt) == pattern(array.get(Ms, 0))), 0)), [Light() => 1, Dark() => -1]) ) and feature_role(array.get(Ms, 0)) == Outline() )
                           ; true ))))
                  ; true ),
        Err(_) => true]))).
evidence := [universal, universal].
```

### REQ-GRM-053 — Binding selection by first match
- **Statement:** For each copy the first matching binding shall govern it, and element-wise prefix matching shall follow §2.6.
- **Priority:** must

#### AC-GRM-053.1 — Prefix matching
- **Criterion:** Selector `KeyPrefix("trunk.leg")` matches `trunk.leg.right.shin` and does not match `trunk.legs`, and two bindings matching one copy yield the first binding's pattern. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.match(KeyPrefix("trunk.leg"), "trunk.leg.right.shin") == true
        and grm.match(KeyPrefix("trunk.leg"), "trunk.legs") == false)
    & all(In, grammar_input, holds(case(grm.run(In), [
        Ok(A) => array.all(array.range(0, array.len(segments(A))), I => (
            Ms is array.filter(array.range(0, array.len(bindings(surface(plan(In))))), B => grm.match(selector(array.get(bindings(surface(plan(In))), B)), key(array.get(segments(A), I)))),
            grm.applied_binding_index(A, I) == ( array.len(Ms) >= 1 -> Some(array.get(Ms, 0)) ; None() ))),
        Err(_) => true]))).
evidence := [concrete, universal].
```

### REQ-GRM-054 — Extremity geometry is closed per primitive and placed by §5
- **Statement:** Every extremity shall be built from the primitives of §5.2, each closed and placed at the stated offsets, and the part shall be `MeshClass::Surface` whose triangles each carry one role (§5.5).
- **Priority:** must

#### AC-GRM-054.1 — Primitive counts
- **Criterion:** The number of primitives of each extremity equals the Count column of §5.2 for its parameters, for every variant over its parameter range corners. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, extremity_corner, holds(array.len(grm.extremity_primitives(extremity(V), length_m(V))) == case(extremity(V), [Paw(Tn, _, _, Cl, _) => ( Cl > 0.0 -> 1 + 2 * Tn ; 1 + Tn ),
                                           Hoof(_, _) => 1, Hand(Fg, _, _) => 1 + Fg, Tarsus(Cw, _) => 1 + Cw,
                                           Beak(_, _) => 1, Fan(Fe, _, _) => Fe, FinRays(Ry, _) => Ry, Tip(_) => 1]))).
evidence := exhaustive.
```

#### AC-GRM-054.2 — No coincident vertices
- **Criterion:** No two primitives of one extremity have a vertex within `1e-6` m of a vertex of another. Approximate, tolerance 1e-6 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(S, expanded_segment, holds(case(extremity(S), [
        Some(E) => (Pr is grm.extremity_primitives(E, length_m(S)),
            array.all(array.range(0, array.len(Pr)), I => array.all(array.range(0, array.len(Pr)), J =>
                I == J or array.all(positions(array.get(Pr, I)), Va => array.all(positions(array.get(Pr, J)), Vb =>
                    vec3.length(vec3.sub(Va, Vb)) > 1.0e-6))))),
        None() => true]))).
evidence := universal.
```

#### AC-GRM-054.3 — Each primitive is closed
- **Criterion:** Every primitive of every extremity, taken as its own mesh before concatenation, is a closed orientable 2-manifold under GEO's Mesh3 check (`geometry/mesh3.md` REQ-GEO-032, class `Solid`). The extremity mesh as a whole is `MeshClass::Surface`; intersections between primitives are allowed (§5.3). Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [["ref-humanoid-default", "ref-quadruped-default", "ref-quad-patterned", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default", "ref-fict-hexapod", "ref-fict-tentacles", "ref-fict-segmented", "ref-quadruped-hoof"]].
do := [grm.run("ref-humanoid-default"), grm.run("ref-quadruped-default"), grm.run("ref-quad-patterned"), grm.run("ref-biped-default"), grm.run("ref-bird-default"), grm.run("ref-fish-default"), grm.run("ref-insect-hexapod"), grm.run("ref-reptile-default"), grm.run("ref-fict-hexapod"), grm.run("ref-fict-tentacles"), grm.run("ref-fict-segmented"), grm.run("ref-quadruped-hoof")].
expect := [array.all(segments(grm.artifacts("ref-humanoid-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-humanoid-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-quadruped-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-quadruped-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-quad-patterned")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-quad-patterned")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-biped-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-biped-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-bird-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-bird-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-fish-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-fish-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-insect-hexapod")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-insect-hexapod")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-reptile-default")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-reptile-default")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-fict-hexapod")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-fict-hexapod")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-fict-tentacles")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-fict-tentacles")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-fict-segmented")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-fict-segmented")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true )), array.all(segments(grm.artifacts("ref-quadruped-hoof")), S => case(extremity(S), [Some(E) => array.all(grm.extremity_primitives(E, length_m(S)), Pm => array.len(issues(mesh3.validate(geo.with_class(Pm, Solid())))) == 0), None() => true])) and array.all(parts(grm.artifacts("ref-quadruped-hoof")), P => ( kind(P) == Extremity() -> class(mesh(P)) == Surface() ; true ))].
```

#### AC-GRM-054.4 — One role per triangle
- **Criterion:** For every extremity of every reference artifact set, `primitive_roles.len()` equals the triangle count of the mesh, and each entry is the role of §6 for the primitive that generated that triangle. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Ss is segments(A),
        array.all(array.filter(array.range(0, array.len(Ss)), I => case(extremity(array.get(Ss, I)), [Some(_) => true, None() => false])), I => (
            Xp is grm.extremity_part(A, I),
            array.len(primitive_roles(Xp)) == array.len(triangles(mesh(Xp)))
            and array.all(array.range(0, array.len(triangles(mesh(Xp)))), T => (
                Pi is array.get(parts(mesh(Xp)), T),
                array.get(primitive_roles(Xp), T) == case(extremity(array.get(Ss, I)), [
                 Some(Paw(Tn, _, _, _, _)) => ( Pi =< Tn -> Base() ; Claw() ),
                 Some(Tarsus(_, _)) => ( Pi == 0 -> Base() ; Claw() ),
                 Some(Beak(_, _)) => Mouth(),
                 Some(Fan(_, _, _)) => Membrane(),
                 Some(FinRays(_, _)) => Membrane(),
                 _ => Base()])))))))).
evidence := exhaustive.
```

### REQ-GRM-055 — Contact radius table
- **Statement:** The contact radius of every extremity shall equal the value of §5.4.
- **Priority:** must

#### AC-GRM-055.1 — Contact radius per variant
- **Criterion:** For each variant over its parameter range corners, the contact radius recorded by S3 equals the §5.4 entry for that variant exactly, and the lowest vertex of the extremity lies at `tail.y - r_c` within `1e-12` m for every Foot variant. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, extremity_corner, holds(grm.extremity_contact_radius(extremity(V), length_m(V)) == case(extremity(V), [Paw(_, _, Tr, _, Pd) => ( Pd > 0.4 * Pd + Tr -> Pd ; 0.4 * Pd + Tr ),
                                  Hoof(_, Ht) => Ht,
                                  Tip(Rd) => Rd,
                                  Tarsus(Cw, Cl) => ( Cw > 0 -> ( ( 0.01 * length_m(V) > 0.0005 -> 0.01 * length_m(V) ; 0.0005 ) > 0.3 * Cl -> ( 0.01 * length_m(V) > 0.0005 -> 0.01 * length_m(V) ; 0.0005 ) ; 0.3 * Cl ) ; ( 0.01 * length_m(V) > 0.0005 -> 0.01 * length_m(V) ; 0.0005 ) ),
                                  _ => 0.0])))
    & all(V, extremity_corner,
        holds(case(extremity(V), [Paw(_, _, _, _, _) => true, Hoof(_, _) => true, Tarsus(_, _) => true, Tip(_) => true, _ => false]))
        => holds((Ys is array.map(positions(grm.extremity_mesh(extremity(V), length_m(V))), Pt => y(Pt)),
                  Rc is grm.extremity_contact_radius(extremity(V), length_m(V)),
                  array.all(Ys, Yv => Yv >= (0.0 - Rc) - 1.0e-12)
                  and array.any(Ys, Yv => f64.abs(Yv + Rc) =< 1.0e-12)))).
evidence := [exhaustive, exhaustive].
```

### REQ-GRM-056 — One region per Body copy in canonical order
- **Statement:** The regions shall be one per Body copy, sorted by key bytes then expansion index, with dense ids and names built by §6.
- **Priority:** must

#### AC-GRM-056.1 — Region set
- **Criterion:** The number of regions equals the number of Body copies, region ids are `0..n-1` in sorted order, every name equals `key + "#" + expansion_index` (all names are pairwise distinct), and the sort is strict (no two regions compare equal on `(key bytes, expansion index)`). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Rs is regions(A),
        array.len(Rs) == array.len(array.filter(parts(A), P => kind(P) == Body())))))
    & all(R, reference_input, holds((Rs is regions(grm.artifacts(R)),
        array.all(array.range(0, array.len(Rs)), I => region_id(array.get(Rs, I)) == I))))
    & all(R, reference_input, holds((Rs is regions(grm.artifacts(R)),
        array.all(array.range(0, array.len(Rs)), I =>
            name(array.get(Rs, I)) == str.concat(str.concat(key(array.get(Rs, I)), "#"), str.decimal(expansion_index(array.get(Rs, I)))))
        and (\+ array.has_repeat(array.map(Rs, X => name(X)))))))
    & all(R, reference_input, holds((Rs is regions(grm.artifacts(R)),
        array.all(array.range(1, array.len(Rs)), I =>
            str.bytes_lt(key(array.get(Rs, I - 1)), key(array.get(Rs, I)))
            or (key(array.get(Rs, I - 1)) == key(array.get(Rs, I))
                and expansion_index(array.get(Rs, I - 1)) < expansion_index(array.get(Rs, I))))))).
evidence := [exhaustive, exhaustive, exhaustive, exhaustive].
```

### REQ-GRM-057 — Surface roles are material roles, not colours
- **Statement:** GRM shall emit only `MaterialRole` values in surface and region records and shall hold no colour value.
- **Priority:** must

#### AC-GRM-057.1 — Static check of the surface record
- **Criterion:** The types `PartSurface`, `RegionRecord` and `PatternBinding` have no field of a colour type. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(array.filter(array.concat(grm.type_fields("PartSurface"), array.concat(grm.type_fields("RegionRecord"), grm.type_fields("PatternBinding"))),
                                F => str.matches(field_type(F), "[Cc]olou?r|Rgba?|Srgb"))) == 0).
evidence := static("the field lists of PartSurface, RegionRecord and PatternBinding in 04-surface.md").
```

### REQ-GRM-058 — Cell count and pattern bounds
- **Statement:** Every copy shall have at most 3 072 cells and every plan at most 32 bindings, with each selector within its entry limits.
- **Priority:** must

#### AC-GRM-058.1 — Limits
- **Criterion:** A plan with 33 bindings fails with `err:grm.budget_exceeded`; a `Roles` selector with 17 entries fails with `err:grm.plan_pattern_binding_invalid`; a `Keys` selector with 65 entries fails with the same code. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.run("neg-budget-bindings") == Err("grm.budget_exceeded")
        and grm.run(grm.with_bindings("ref-quad-patterned", [PatternBinding(Roles(array.map(array.range(0, 17), I => Trunk())), "reference-quadruped-bars", Accent())])) == Err("grm.plan_pattern_binding_invalid")
        and grm.run(grm.with_bindings("ref-quad-patterned", [PatternBinding(Keys(array.map(array.range(0, 65), I => "trunk")), "reference-quadruped-bars", Accent())])) == Err("grm.plan_pattern_binding_invalid")).
evidence := concrete.
```

---

## 8. Invariants

### INV-GRM-008 — Cells partition the surface
- **Statement:** Every triangle of a Body part belongs to exactly one cell, and every cell has a role from `MaterialRole`.
- **Verification:** property

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R),
        array.all(array.range(0, array.len(surface(A))), N => (
            Sf is array.get(surface(A), N),
            Pm is array.get(array.filter(parts(A), P => kind(P) == Body()), N),
            array.all(array.range(0, array.len(triangles(mesh(Pm)))), T =>
                array.len(array.filter(array.range(0, rings(Sf) * sides(Sf)), C => grm.triangle_cell(Pm, T) == C)) == 1))))))
    & all(R, reference_input, holds(array.all(surface(grm.artifacts(R)), Sf => array.all(cells(Sf), Cr =>
        array.any([Base(), Shadow(), Highlight(), Accent(), Outline(), Eye(), Claw(), Mouth(), Nose(), Inner(), Membrane()], Mr => Mr == Cr))))).
evidence := [exhaustive, exhaustive].
```

---

## 9. Terms

- **Surface cell** (`term:surface-cell`): One ring-by-side quad of a Body part's tube, carrying one material role (§2.1).
- **Pattern phase** (`term:pattern-phase`): The per-copy offset of a pattern's sample point, drawn from the copy seed (§4.2).

## 10. Decisions

- ADR-0284 — surface patterns are ART's pattern library sampled in surface metric, with GRM contributing cells, phase and rim rules.
