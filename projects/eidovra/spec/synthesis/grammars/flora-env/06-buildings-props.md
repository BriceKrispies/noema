# 06 — Building and prop grammars

Buildings and props are the two kinds that are made of planar faces and boxes rather than skeletons. A building is a
footprint extruded into storeys, with a roof and rectangular openings. A prop is a small set of primitives (boxes and
octagonal prisms) with one kind-specific layout. Both use the common model of 01 and the physics and readability rules of 08
and 09. Neither kind uses the space colonization kernel, the radii stage, or foliage.

Stage use for both kinds (01 §3): `Envelope` (validate footprint or dimensions), `Surface` (build the faces), `Materials`
(regions), `Physics` and `Colliders` (08), `Readability` (09), `Assemble` (01 §5). `Skeleton`, `Radii`, `Foliage` and `Displace`
are skipped. Both kinds return `wind = None`.

## 1. Building

### 1.1 Plan

### type:BuildingPlan

- **Owner:** GRM

```rust
pub struct BuildingPlan {
    pub header: GrmPlanHeader,          // kind must be GrmKind::Building
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub footprint: Footprint,           // §1.2
    pub storeys: u32,                   // 1 to 6
    pub storey_height_m: f64,           // floor-to-floor height of every storey
    pub roof: RoofKind,                 // §2.2
    pub roof_pitch_rad: f64,            // slope of Gable and Hip roofs, ignored for Flat
    pub eave_overhang_m: f64,           // roof overhang beyond the walls, Gable and Hip only
    pub window_width_m: f64,
    pub window_height_m: f64,
    pub window_sill_m: f64,             // height of the sill above the storey floor
    pub windows_per_face: u32,          // windows on each wall edge of each storey
    pub door_edge: u32,                 // edge index of the footprint that holds the door, §3.1
    pub door_width_m: f64,
    pub door_height_m: f64,
    pub physics_enabled: bool,
}

pub enum Footprint {
    Rectangle { width_m: f64, depth_m: f64 },  // centred on the origin, x along width, z along depth
    Polygon { ring: Vec<Vec2> },               // GEO Vec2, 3 to 32 vertices, §1.2
}

pub enum RoofKind {
    Flat,       // horizontal roof on the footprint, any footprint
    Gable,      // two pitched planes, ridge along the longer side, Rectangle only
    Hip,        // four pitched planes, Rectangle only
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `width_m` (Rectangle) | Metre | 2.0 | 8.0 | 60.0 | 0.15 |
| `depth_m` (Rectangle) | Metre | 2.0 | 6.0 | 60.0 | 0.15 |
| `storeys` | Count | 1 | 2 | 6 | 0.00 |
| `storey_height_m` | Metre | 2.4 | 3.0 | 4.5 | 0.05 |
| `roof_pitch_rad` | Radian | 0.35 | 0.6 | 1.1 | 0.10 |
| `eave_overhang_m` | Metre | 0.0 | 0.4 | 0.8 | 0.10 |
| `window_width_m` | Metre | 0.5 | 1.0 | 2.0 | 0.10 |
| `window_height_m` | Metre | 0.6 | 1.2 | 2.2 | 0.10 |
| `window_sill_m` | Metre | 0.5 | 0.9 | 1.5 | 0.00 |
| `windows_per_face` | Count | 0 | 2 | 8 | 0.00 |
| `door_width_m` | Metre | 0.7 | 1.0 | 1.4 | 0.00 |
| `door_height_m` | Metre | 1.9 | 2.2 | 2.6 | 0.00 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

`jitter` applies only to plans in a family (01 §9). The ring vertex count for `Polygon` is an integer in `[3, 32]`.

### 1.2 Footprint validation

Input: `&BuildingPlan`. Output: the normalised footprint ring, or an error.

1. `Rectangle`: the four corners are `(-w/2, -d/2)`, `(w/2, -d/2)`, `(w/2, d/2)`, `(-w/2, d/2)`. Its signed area is `w * d > 0`, so no
   reversal is needed.
2. `Polygon`: the vertex count must be in `[3, 32]`, otherwise `err:grm.footprint_invalid` with `reason = vertex_count`. Every
   coordinate must be finite (01 §2.2).
3. Signed area `A = sum_i (x_i z_(i+1) - x_(i+1) z_i) / 2` (shoelace, indices mod n). If `A < 0` the ring is reversed so that
   `A > 0`. If `A == 0`, the error is `reason = zero_area`.
4. Simplicity: the segment-pair test of 05 §2.1 (exact orientation signs, collinear case included) is run on all non-adjacent
   edge pairs. A hit gives `reason = self_intersection`.
5. The normalised ring has `n` vertices and edges `i` from `ring[i]` to `ring[(i+1) mod n]`. `door_edge` must be `< n`, else
   `err:grm.param_out_of_range` with `field = door_edge`.
6. A `Gable` or `Hip` roof on a `Polygon` footprint gives `err:grm.footprint_invalid` with `reason = roof_needs_rectangle`. A
   non-zero `eave_overhang_m` on a `Flat` roof gives `err:grm.param_relation_violated` (overhang is defined for pitched roofs
   only).

### 1.3 Relations

Checked by 01 §2.2 step 4; failure `err:grm.param_relation_violated`:

- `window_sill_m + window_height_m <= storey_height_m - 0.1`: a window top sits at least 0.1 m below the storey ceiling line. The
  top of a window is `window_sill_m + window_height_m`, measured from the storey floor.
- `door_height_m <= storey_height_m`.
- `door_width_m < L(door_edge)`, where `L(door_edge)` is the length of the normalised footprint edge `door_edge` (§1.2 step 5).
  This relation needs the normalised footprint and is therefore checked after §1.2, with the same error code.

## 2. Walls and roof

### 2.1 Walls

Each storey `s` (0 is the ground storey) has floor `y = s * storey_height_m` and ceiling `y = (s + 1) * storey_height_m`. For
each footprint edge `i` in index order and each storey in ascending order, one wall quad is emitted:

- corners `a = ring[i]`, `b = ring[(i+1) mod n]`, bottom `y0 = s * h`, top `y1 = (s+1) * h`;
- four vertices `(a, y0), (b, y0), (b, y1), (a, y1)`, two triangles `(0, 1, 2)` and `(0, 2, 3)`.

Output: `PartGeometry::Mesh` with key `wall`, region `Wall`, ordinal by creation order (storey-major, then edge index). The part
count is `storeys * n` (`n <= 32`, `storeys <= 6`, so at most 192 walls).

### 2.2 Roof

Let `top = storeys * storey_height_m`.

`Flat`: the footprint is triangulated by ear clipping. An ear is a vertex `v_k` whose corner `(v_(k-1), v_k, v_(k+1))` is a convex
turn (the orientation of the corner equals the orientation of the ring, which is positive after §1.2) and whose triangle contains
no other vertex of the remaining ring inside or on its boundary. Ears are tested in ascending vertex index; the first ear that
satisfies both tests is clipped and the scan restarts. A ring of `n` vertices gives `n - 2` triangles. The triangles are one
`Mesh` part with key `roof`, region `Roof`, placed at `y = top`.

`Gable` (Rectangle `w x d`, `W = w + 2 * eave_overhang_m`, `D = d + 2 * eave_overhang_m`). The run of the pitched planes is the
half of the extent perpendicular to the ridge, measured **including** the overhang, so that the slope equals the pitch exactly:

- for `w >= d` the ridge runs along x and the perpendicular extent is `D`; the ridge height above the eave is
  `H_R = (D / 2) * tan(roof_pitch_rad)`; for `w < d` the roles of `w` and `d` are swapped, with `W` as the perpendicular extent;
- for `w >= d` the ridge runs along x at `z = 0`, `y = top + H_R`; the two roof planes are the quads
  `(-W/2, top, -D/2), (W/2, top, -D/2), (W/2, top + H_R, 0), (-W/2, top + H_R, 0)` and its mirror in z;
- the two gable ends are triangles on the walls `x = +-W/2`: `(+-W/2, top, -D/2), (+-W/2, top, D/2), (+-W/2, top + H_R, 0)`,
  output as `Mesh` key `wall.gable`, region `Wall`.

The gable ends lie at the eave extent `W/2`, so the overhang is part of the roof and not of the wall.

`Hip` (Rectangle, `w >= d`): ridge height `H_R = (D / 2) * tan(roof_pitch_rad)` with `D` as above; ridge endpoints
`R- = (-(W - D)/2, top + H_R, 0)` and `R+ = ((W - D)/2, top + H_R, 0)`; four planes: front `(-W/2, top, -D/2), (W/2, top, -D/2), R+, R-`,
back with `z = +D/2`, and two end triangles `(-W/2, top, -D/2), (-W/2, top, D/2), R-` and `(W/2, top, -D/2), (W/2, top, D/2), R+`.
For `w < d` the roles are swapped. All roof planes are `Mesh` parts with key `roof.plane` (ordinal by creation order), region
`Roof`.

Slope. Each pitched plane's slope, rise over run measured from the eave to the ridge, equals `tan(roof_pitch_rad)` exactly in
exact arithmetic (AC-GRM-547.3, AC-GRM-547.4). The rise `H_R` is strictly positive because `roof_pitch_rad` is in `(0, pi/2)`.

## 3. Openings

### 3.1 Placement rule

An opening is a rectangle on a wall face. Let the edge length be `L = |ring[i+1] - ring[i]|` and let `t` run along the edge from
`ring[i]` (`t = 0`) to `ring[i+1]` (`t = L`).

Windows: on storey `s >= 0`, for edge `i`, the `k`-th window (`k` in `0 .. windows_per_face`) is centred at
`t_k = (k + 1) * L / (windows_per_face + 1)` and spans `[t_k - ww/2, t_k + ww/2]` with `ww = window_width_m`. Its vertical span is
`[s*h + sill, s*h + sill + wh]`, with `sill = window_sill_m`, `wh = window_height_m`.

Doors: on storey 0, on edge `door_edge`, centred at `L/2`, spanning `[L/2 - dw/2, L/2 + dw/2]` and `[0, door_height_m]`.

Validity. An opening must lie inside the wall face: `0 <= span_start` and `span_end <= L` horizontally, and the top of the opening
`sill + wh` (the vertical span end measured from the storey floor) is at most `storey_height_m`, else `err:grm.opening_out_of_bounds`
with `{face, opening}`. Windows on one edge and storey must not overlap: `ww <= L / (windows_per_face + 1)` (the spacing of
§3.1), else `err:grm.opening_out_of_bounds` with `{face, opening}`.

Collision rule. On storey 0 of the door edge, a window whose horizontal span overlaps the door span is omitted; the omission is
deterministic and produces no diagnostic. Windows on other storeys are not affected by the door.

### 3.2 Opening output

- Each window is a `Ring3` quad (four corners in order bottom-left, bottom-right, top-right, top-left in the wall plane), key
  `window`, region `Glass`, ordinal by creation order.
- The door is a `Ring3` quad, key `door`, region `Trim`, one part.
- Openings are not cut into the wall mesh; the wall stays a solid quad and the glass is a separate part drawn in front of it. Depth
  ordering of co-planar parts is REN's (`rendering/`), with the glass offset by 0.005 m along the face normal by this grammar, which is
  the only depth offset in GRM.

## 4. Props

### 4.1 Plan

### type:PropPlan

- **Owner:** GRM

```rust
pub struct PropPlan {
    pub header: GrmPlanHeader,          // kind must be GrmKind::Prop
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub prop: PropKind,
    pub width_m: f64,                   // x extent
    pub depth_m: f64,                   // z extent
    pub height_m: f64,                  // y extent
    pub physics_enabled: bool,
}

pub enum PropKind {
    Crate,      // one box, Wood
    Barrel,     // one octagonal prism, Wood, with two Metal hoops
    Bench,      // seat box on two legs, Wood
    Lantern,    // open frame with an emissive Glow box inside
    Fence,      // posts and two rails, Wood, posts every 1.0 m along width
    Signpost,   // one post and one board, Wood
    Sack,       // one octagonal prism, Fabric
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `width_m` | Metre | 0.1 | 0.6 | 4.0 | 0.15 |
| `depth_m` | Metre | 0.1 | 0.6 | 3.0 | 0.15 |
| `height_m` | Metre | 0.1 | 0.8 | 3.0 | 0.15 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

Kind relations (failure `err:grm.prop_dimension_invalid` with `{field, value}`):

- `Barrel` and `Sack`: `depth_m == width_m`. The field used for the radius is `width_m / 2`. For family members `depth_m` is not
  jittered independently: after `width_m` is jittered, `depth_m` is set to the jittered `width_m` (01 §9), so every member validates.
- `Fence`: `height_m <= 1.5`.
- `Lantern`: `width_m <= height_m`, `depth_m <= height_m`, and `width_m >= 0.3`, `depth_m >= 0.3` (the glow inset of §4.3 needs
  `0.3 m` on each side to leave a non-negative extent).
- `Signpost`: none beyond the table.

### 4.2 Primitives

Two primitives are used.

- **Box** of centre `c` and half-extents `e`: 8 vertices indexed `i = bx | (by << 1) | (bz << 2)`, where `bx, by, bz` are the bits of
  the vertex (0 is the minimum side). The 12 triangles are, in this order, `(0,1,3) (0,3,2) (4,6,7) (4,7,5) (0,4,5) (0,5,1) (2,3,7) (2,7,6) (0,2,6) (0,6,4) (1,5,7) (1,7,3)`.
- **Octagonal prism** of radius `r` and height `h`, base at `y = 0`: 16 vertices, bottom ring `0..7` and top ring `8..15`, vertex `k`
  at angle `2 pi k / 8` in the xz plane, `(r cos, 0, r sin)`. Indices `k' = (k + 1) mod 8` for the successor in a ring. The
  triangles are, in this order:
  - sides, for `k = 0 .. 7`: `(k, k', 8 + k')` and `(k, 8 + k', 8 + k)` (16 triangles);
  - bottom cap, fan from vertex 0, for `k = 1 .. 6`: `(0, k, k + 1)` (6 triangles);
  - top cap, fan from vertex 8, for `k = 1 .. 6`: `(8, 8 + k + 1, 8 + k)` (6 triangles, reversed so that the normal points up).

  The prism has 28 triangles: 16 side, 6 per cap.

The eight-sided prism is used for every round object so that barrels and sacks share one primitive and the hull of §5 has 16
vertices (within `MAX_COLLIDER_HULL_VERTICES = 32`).

### 4.3 Layouts

Heights are coordinates of the primitive's centre unless the row says base. `y = 0` is the prop base. `h` is `height_m`, `w` is
`width_m`, `d` is `depth_m`. Boxes are written as centre and half-extents `(hx, hy, hz)`.

| Kind | Parts (key, primitive, region, material class) |
|---|---|
| `Crate` | `prop.body` Box centre `(0, h/2, 0)`, half `(w/2, h/2, d/2)`; `Wood`. |
| `Barrel` | `prop.body` prism, `r = w/2`, height `h`, base at `y = 0`; `Wood`. Two `prop.hoop` prisms of radius `1.02 r` and height `0.06 h`, base at `y = 0.2 h - 0.03 h` and `y = 0.8 h - 0.03 h`; `Metal`. |
| `Bench` | `prop.seat` Box centre `(0, 0.41 h, 0)`, half `(w/2, 0.04 h, d/2)`, so its top is `0.45 h` and its bottom `0.37 h`; `Wood`. Two `prop.leg` Boxes centre `(+-(w/2 - 0.05), 0.185 h, 0)`, half `(0.05, 0.185 h, d/2)`, spanning `y` from `0` to `0.37 h`; `Wood`. |
| `Lantern` | Four `prop.frame` posts, `Metal`, centre `(+-(w/2 - 0.02), h/2, +-(d/2 - 0.02))`, half `(0.02, h/2, 0.02)`. A top plate `prop.frame` centre `(0, 0.975 h, 0)`, half `(w/2, 0.025 h, d/2)`, and a bottom plate `prop.frame` centre `(0, 0.025 h, 0)`, same half extents; `Metal`. `prop.glow` Box centre `(0, h/2, 0)`, half `(w/2 - 0.15, h/2 - 0.15, d/2 - 0.15)`; `Glow`. The frame has no side walls, so the glow is visible through the posts. |
| `Fence` | `prop.post` Box per post, half `(0.05, h/2, 0.05)`, centre `(x_k, h/2, 0)`, `Wood`. Post positions `x_k = -w/2 + p_k` for `p_k` in `{0, 1, 2, ..., floor(w)}` and additionally `p = w` when `w` is not an integer; the last post is always included. Two `prop.rail` Boxes centre `(0, 0.3 h, 0)` and `(0, 0.7 h, 0)`, half `(w/2, 0.03, 0.03)`; `Wood`. |
| `Signpost` | `prop.post` Box centre `(0, h/2, 0)`, half `(0.05 w, h/2, 0.05 w)`; `Wood`. `prop.board` Box centre `(0, 5h/6, 0)`, half `(w/2, h/6, 0.025 d)`, spanning the top third `[2h/3, h]`; `Wood`. |
| `Sack` | `prop.body` prism, `r = w/2`, height `h`, base at `y = 0`; `Fabric`. |

`Glow` marks the lantern light region. The grammar emits no light: a light is a REN light placed by ENV. The region is the only
thing GRM says about light (AC-GRM-549.2 checks that `Glow` occurs only in `Lantern` outputs).

Ordinals for each key follow creation order in the table. All coordinates are in object space with the prop's base at `y = 0` and
centred on the origin in `x` and `z`. Every layout AC (AC-GRM-549.3) checks that the boxes lie inside `[-w/2, w/2] x [0, h] x [-d/2, d/2]`
within `1e-12 m`, except the fence rails, which lie inside the width.

## 5. Physics and colliders for buildings and props

These follow 08 §5 and §8. Motion and kind use the PHY names of `physics/bodies.md` (08 §8).

- Building: when `physics_enabled`, one `PhysicsBody` with `motion = Static`, `kind = Anchored { pins: [] }`, `mass = FromDensity`,
  material `Masonry` (08 §6.1), and one PHY box collider: the axis-aligned box of the footprint's bounding box from `y = 0` to
  `y = top`. For a Rectangle this box is exact; for a Polygon it contains the building. With `physics_enabled == false` the building
  has no physics and no collider (08 §6.2).
- Crate, Barrel and Sack are the portable kinds. When `physics_enabled`, they are `motion = Dynamic`, `kind = Rigid`,
  `mass = FromDensity`, with colliders Box for Crate and the 16-vertex hull for Barrel and Sack (08 §5.5).
- Bench, Lantern and Signpost are fixed kinds: `motion = Static`, `kind = Anchored { pins: [] }`, `mass = FromDensity`, with a Box
  collider for each body (for Bench, the seat and each leg is one box; the two legs and the seat each have a collider).
- Fence: no collider (a fence is passable by design). The posts have `motion = Static`, `kind = Anchored { pins: [] }`.

The policy is the one stated in 01 §6: grammar output is static and anchored, except the portable kinds. A fixed object emitted as
dynamic would fall through the ground unless ENV changed it, so fixed kinds are never dynamic. ENV releases a portable object only when
its placement needs it.

## 6. Output, edge cases and invariants

| Case | Required behaviour |
|---|---|
| Building with `storeys == 1`, `windows_per_face == 0` | Walls and roof only; no window parts. Valid. |
| Polygon footprint with `door_edge` on a very short edge | Valid if `door_width_m < L`; otherwise the relation of §1.3 fails. |
| Gable roof with `w == d` | The ridge runs along x (the rule `w >= d`). Valid. |
| Prop `Fence` with `width_m < 1.0` | One post at `x = -w/2` and one at `x = w/2` (the last post is always included). Valid. |
| Prop `Barrel` with `width_m` jittered in a family | `depth_m` follows `width_m` (§4.1). Valid. |

Invariants:

- Every wall quad and roof plane is planar within `1e-9 m` (exact construction in §2; checked by REQ-GRM-547).
- Every opening lies inside its face (§3.1), so no part lies outside its wall by construction.
- The building's `bounds` contains every wall, roof and opening point (01 §6).

## 7. References

- Ear clipping triangulation: Eberly, "Triangulation by Ear Clipping", Geometric Tools document (undated), with the ascending-index
  ear order and the convexity test of §2.2 as this specification's tie-break and rule.
  https://www.geometrictools.com/Documentation/TriangulationByEarClipping.pdf
- Shoelace formula for polygon area: standard; the sign convention of §1.2 is this specification's.
- Shewchuk (1997), exact orientation predicate (05 §2.1).
