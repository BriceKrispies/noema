# Projection, raster mapping and pixel-grid alignment

This file specifies `type:Projection`, the world-to-raster map, the depth convention that contracts.md section 7.3 fixes, the
default projection, its validation, object-origin snapping and the sub-pixel policy. Units follow contracts.md section 7.1:
world lengths are metres (`f64`); raster positions are `f64` before the view origin is applied and `i32` as view origins.

The pixel density `pixels_per_metre` is not a field of `Projection`. It is read from the effective `ArtDirection`
(`ArtDirection.pixels_per_metre`, range 1 to 256, ART-owned) and passed to validation as `ppm` (ADR-0420).

## 1. Projection family

The canonical renderer supports one parametric family: an **axonometric affine map**. Orthographic front views are the
degenerate member with the ground-Z basis set to zero. A third family, `Perspective`, renders a true perspective view in canonical
pixels by the exact integer pipeline of section 2.3 (owner-decided 2026-12-12, ADR-1517, contracts.md section 7.3). Only the viewport's
free inspection camera (`PerspectiveInspect`) stays outside canonical pixels. Sections 2, 2.1, 6 and 7 describe the two parallel
families; every place they differ for `Perspective` says so.

### type:ProjectionFamily

- **Owner:** REN

```rust
/// Selects the parameter interpretation. `Front` and `Axonometric` use the same `Projection` fields;
/// `Perspective` additionally uses `Projection.perspective`.
pub enum ProjectionFamily {
    /// Orthographic front view: world X maps to raster x, world Y to raster -y, world Z only to depth.
    Front,
    /// General 2.5D axonometric affine map, including the default 2:1 dimetric preset.
    Axonometric,
    /// True perspective (ADR-1517): `Projection.perspective` is `Some`; `ground_x`, `ground_z` and `vertical` are the fixed values
    /// `(1, 0)`, `(0, 0)` and `1`. Section 2.3.
    Perspective,
}
```

### type:Projection

- **Owner:** REN

```rust
pub struct Projection {
    pub family: ProjectionFamily,
    /// Raster direction of world +X, in raster pixels per pixel-metre (section 2). Components (ax, ay).
    pub ground_x: Vec2,          // GEO type; x = ax, y = ay
    /// Raster direction of world +Z, same units. Components (bx, by).
    pub ground_z: Vec2,          // GEO type; x = bx, y = by
    /// Raster pixels per pixel-metre that world +Y occupies, upward (raster y decreases). Greater than 0.
    pub vertical: f64,           // vy
    /// `Some` exactly when `family == Perspective`; omitted from the stored form when `None` (additive field, ADR-1507, ADR-1519).
    pub perspective: Option<PerspectiveParams>,
}

/// The camera of a perspective projection. The eye orbits `Camera.target` (a camera has no other pose field).
pub struct PerspectiveParams {
    pub fov_y: f64,              // vertical field of view, radians, [pi/18, 2*pi/3]
    pub near: f64,               // metres, [2^-8, far)
    pub far: f64,                // metres, (near, 10000]
    pub distance: f64,           // eye-to-target distance along the view axis, metres, (0, far]
    pub yaw: f64,                // radians, (-pi, pi]; 0 puts the eye on the +Z side of the target looking toward -Z
    pub pitch: f64,            // radians, [-PITCH_MAX, PITCH_MAX] with PITCH_MAX = pi/2 - pi/1800 (89.9 degrees); positive raises the eye above the target
}
```

The three fields `ground_x`, `ground_z` and `vertical` are dimensionless. A world metre along an axis spans
`ppm * |ground|` raster pixels, where `ppm` is the art direction's `pixels_per_metre`. A project sets the projection per
camera (`camera.md` section 1); the five scalar values `ground_x.x`, `ground_x.y`, `ground_z.x`, `ground_z.y` and `vertical` are
the parameters a camera may change (ADR-0422).

### 1.1 Presets

| Name (`ProjectionFamily` + values) | `ground_x` (ax, ay) | `ground_z` (bx, by) | `vertical` (vy) | Depth vector `w` (before normalising) |
|---|---|---|---|---|
| Default `Dimetric2to1` (Axonometric) | (1, 0.5) | (-1, 0.5) | 1 | (1, 1, 1) |
| `Front` (Front) | (1, 0) | (0, 0) | 1 | (0, 0, 1) |
| `Perspective40` (Perspective; `fov_y` 2*pi/9 (40 degrees), `near` 0.25, `far` 1000, `distance` 12, `yaw` 0, `pitch` pi/9 (20 degrees)) | (1, 0) | (0, 0) | 1 | none (section 2.3) |

`Dimetric2to1` is the default projection. Its ground axes give the classic 2:1 pixel-art slope: a world metre along X moves
2 raster pixels right per 1 pixel down (at the default ppm). Only rational components are used in presets, so every preset maps
integer inputs to exact raster positions at a power-of-two `ppm`.

## 2. The affine map

Let `ppm` be the art direction's pixel density, `(ax, ay) = ground_x`, `(bx, by) = ground_z` and `vy = vertical`. For a world
point `p = (X, Y, Z)` in metres, the raster position before the view origin and the depth are

```
raster.x = ppm * (ax * X + bx * Z)
raster.y = ppm * (ay * X + by * Z - vy * Y)
depth_w  = w . p                     // unnormalised
depth    = depth_w / |w|             // metres along the viewing axis; larger = nearer the viewer
```

with the depth vector

```
w = ( -bx * vy,  ax * by - bx * ay,  ax * vy )
```

**Consistency.** The 2×3 matrix `A` with rows `(ppm*ax, 0, ppm*bx)` and `(ppm*ay, -ppm*vy, ppm*by)` annihilates `w`: the first row
gives `ppm*(-ax*bx*vy + bx*ax*vy) = 0`, the second `ppm*(-ay*bx*vy - vy*(ax*by - bx*ay) + by*ax*vy) = 0`. Every point on a line
parallel to `w` therefore projects to the same raster position and differs only in depth, which is the occlusion property.

**Presets.** `Dimetric2to1`: `w = (1, 1, 1)`; `x = ppm(X - Z)`, `y = ppm(0.5X + 0.5Z - Y)`. `Front`: `w = (0, 0, 1)`;
`x = ppm X`, `y = -ppm Y`.

**Worked check of `w`.** For `ground_x = (1, 0)` and `ground_z = (2, 0)` with `vertical = 1`: `w = (-2*1, 1*0 - 2*0, 1*1) = (-2, 0, 1)`.

### 2.1 Affine inverse

Define the 3×3 matrix

```
M = [ ppm*ax     0        ppm*bx ]
    [ ppm*ay    -ppm*vy   ppm*by ]
    [ wn.x       wn.y     wn.z   ]        where wn = w / |w|
```

so `(raster.x, raster.y, depth)^T = M * p`. Rows 1 and 2 of `M` are orthogonal to `wn`. Their cross product is
`row1 x row2 = -ppm^2 * w`, so `det(M) = -ppm^2 * |w|`, which is non-zero exactly when `w != 0`.
`unproject(raster, depth) = M^-1 * (raster.x, raster.y, depth)`.

`M^-1` is computed once per validated projection by the adjugate formula with `f64` operations `+ - * /` only (contracts.md
section 10 rule 2).

### 2.2 Units of the raster map

- Raster positions from `project` are `f64` in the canonical raster space of the view: after subtracting the view origin
  (section 5) and before rasterisation.
- The returned depth is in metres (`f64`). `DEPTH_QUANTUM` in `rasterization.md` section 1.2 converts it to integer depth units.

### 2.3 The perspective map (`family == Perspective`)

Sections 2 and 2.1 do not apply: there is no `w`, no `M` and no `unproject` (a perspective `ValidProjection` holds the view basis of this
section instead and `unproject` returns `err:camera.projection_degenerate`, a pixel being a ray, not a point). Every step below is the
normative integer pipeline; a conforming implementation may not reorder, fuse, widen or substitute any of it, on the CPU or the GPU
(ADR-0016, ADR-1517). Operations are `f64` `+ - * /` and `sqrt` without FMA, in the left-to-right order written, and the `eidovra-math`
functions of contracts.md section 10 (`tan`, `sin`, `cos`) from the pinned `libm`.

1. **Basis.** The angles are stored in radians and no conversion happens here: `pit = pitch`, `fh = fov_y / 2.0`. The eye is `E = target + distance * (cos(pit) * sin(yaw), sin(pit), cos(pit) * cos(yaw))`.
   The back axis is `bk = (cos(pit)*sin(yaw), sin(pit), cos(pit)*cos(yaw))`; `rt = normalize(Y x bk)` with `Y = (0, 1, 0)` and `x` the right-handed
   cross product with the components written out (no FMA); `up = bk x rt`. `normalize(v) = v / sqrt(v.x*v.x + v.y*v.y + v.z*v.z)`, componentwise.
   `|pitch| <= PITCH_MAX` keeps `Y x bk` non-zero (the squared length is at least `sin^2(pi/1800)` times `1`).
2. **Eye space.** For a world point `p`: `dx = p.x - E.x`, `dy = p.y - E.y`, `dz = p.z - E.z`; `ex = rt.x*dx + rt.y*dy + rt.z*dz`, `ey = up.x*dx + up.y*dy + up.z*dz`,
   `d = -((bk.x*dx + bk.y*dy) + bk.z*dz)` (each sum left to right: `(a + b) + c`). `d` is the distance along the view axis: the eye looks along `-bk`,
   so a point in front of the eye has `d > 0`.
3. **Near-plane clipping.** A triangle is clipped against `d >= near` before projection, by Sutherland-Hodgman in vertex order (the polygon starts at
   vertex 0; for each edge `(a, b)` in order, an inside `b` emits the crossing point first when `a` is outside and then `b`; an inside `a` with outside `b`
   emits the crossing point). The crossing parameter is `t = (near - d_a) / (d_b - d_a)` (`f64`) and every attribute of the new vertex (`ex`, `ey`, `d`,
   normal, uv, metric) is `a + t * (b - a)`; `d` of the new vertex is set to `near` exactly. A clipped polygon of `n` vertices is fanned from its first vertex
   into `n - 2` triangles in order. The far plane clips nothing; fragments beyond it are dropped at step 6.
4. **Screen.** With `S = 0.5 * view_height` (half the view height in pixels; the vertical field of view maps to the view height, `fy = 1.0 / tan(fh)`):
   `sx = (ex / d) * fy * S`, `sy = -((ey / d) * fy * S)`. The view raster position is `(sx + floor(view_width / 2), sy + floor(view_height / 2))`, so the
   target (which has `ex = ey = 0`) lands at the centre pixel of `camera.md` section 4.1 with `view.origin = (0, 0)`. It then crosses the boundary of
   `rasterization.md` section 1.2 unchanged: `X = round_half_even(raster.x * 256)`, `Y = round_half_even(raster.y * 256)`.
5. **Depth.** `depth_m = far - d` (larger is nearer, contracts.md section 7.3). The vertex depth `D_i = round_half_even(depth_m * 65536.0)` is formed at the boundary.
6. **Per-fragment depth and attributes.** For a covered sample with barycentric numerators `w0, w1, w2` and `A2` (`rasterization.md` section 3), each vertex
   carries `Q_i = round_half_even(2^32 / d_i)` (`i64`, Q32.32 of `1/d`; `|Q_i| <= 2^40` because `near >= 2^-8`). The fragment's `d` in units of `2^-16` metre is
   `dq = round_half_even( A2 * 2^48 / (w0*Q_0 + w1*Q_1 + w2*Q_2) )` and the signed depth is `D(S) = round_half_even(far * 65536.0) - dq` (`far * 65536.0` is exact);
   a fragment with `D(S)` outside the range of `rasterization.md` section 1.2 (including every fragment beyond the far plane) is discarded. An attribute `a`
   (normal component, uv code, metric component, each as the integer of `rasterization.md` section 3) is `round_half_even( (w0*a_0*Q_0 + w1*a_1*Q_1 + w2*a_2*Q_2) / (w0*Q_0 + w1*Q_1 + w2*Q_2) )`.
   Every product and sum is an exact `i128` (`|A2| <= 2^63`, `|Q| <= 2^40`, `|a| <= 2^17`: the numerators stay below `2^63 * 2^40 * 2^17 * 3 < 2^122`;
   `A2 * 2^48 < 2^111`), the single division is the `i128` division with half-even rounding of the remainder, and a zero denominator cannot occur because
   every `Q_i > 0` and `w0 + w1 + w2 = A2 > 0`.
7. **Unchanged rules.** Coverage is the top-left exact-integer rule of `rasterization.md` section 2; the key light's shadow map stays orthographic
   (`lighting-shadows.md`); outlines, dither, bands and atmospheric levels are screen-space ART rules and unchanged; the atmosphere distance of ART uses
   `d` of step 2 as the view distance in metres.

**What does not carry over.** Object-origin snapping (section 6) is not applied: the perspective lattice is not uniform, so an object keeps its stored position in
the render. `camera.pan` on a perspective camera moves the target by `delta_world = rt * (dx * sc) + up * (-dy * sc)` with `sc = (2.0 * distance * tan(fh)) / view_height`
(at the target's depth one canonical pixel spans `sc` metres); the result is not lattice-aligned and needs no re-snapping. `export_zoom` and integer display zoom
apply to the finished canonical image exactly as for a parallel projection.

## 3. Default projection value

```rust
pub const DEFAULT_PROJECTION: Projection = Projection {
    family: ProjectionFamily::Axonometric,
    ground_x: Vec2 { x: 1.0, y: 0.5 },
    ground_z: Vec2 { x: -1.0, y: 0.5 },
    vertical: 1.0,
    perspective: None,
};
```

A camera that does not set a projection uses `DEFAULT_PROJECTION` (`camera.md` section 1). The default pixel density is
`ArtDirection.pixels_per_metre` with preset value 16.0 (ART).

`DEFAULT_PROJECTION`, restated:

```noema projection.default
def projection.default :: projection.
projection.default := Projection(Axonometric(), Vec2(1.0, 0.5), Vec2(-1.0, 0.5), 1.0, None()).
```

## 4. Validation

`fn validate_projection(p: &Projection, ppm: f64) -> Result<ValidProjection, ProjectionError>` is pure. Checks run in order and
the first failure is returned.

| Order | Check | Failure |
|---|---|---|
| 1 | Every field and `ppm` is finite (no NaN, no infinity) | `err:camera.invalid_projection` with `field` set |
| 2 | `ppm` in `[1.0, 256.0]` (the ART range, ADR-0420) | `err:camera.invalid_projection` (`field = "pixels_per_metre"`) |
| 3 | `vertical > 0` | `err:camera.invalid_projection` (`field = "vertical"`) |
| 4 | `|ground_x|` and `|ground_z|` components each at most `8` in magnitude | `err:camera.invalid_projection` |
| 5 | `w != 0`, tested as `w.x != 0 or w.y != 0 or w.z != 0` on the exact `f64` components of section 2 (no squaring) | `err:camera.projection_degenerate` |
| 6 | `kappa(M) = ||M||_inf * ||M^-1||_inf <= KAPPA_MAX = 1024`, both norms the maximum absolute row sum, evaluated in `f64` | `err:camera.projection_degenerate` |
| 7 | If `family == Front`: `ground_x == (1, 0)` and `ground_z == (0, 0)` exactly | `err:camera.invalid_projection` |
| 8 | If `family == Perspective`: `perspective` is `Some`, `ground_x == (1, 0)`, `ground_z == (0, 0)`, `vertical == 1` exactly, and `fov_y` in `[pi/18, 2*pi/3]`, `2^-8 <= near < far <= 10000`, `0 < distance <= far`, `yaw` in `(-pi, pi]`, `|pitch| <= PITCH_MAX` (all finite). Checks 5 and 6 do not apply; `ppm` is checked by check 2 and is otherwise unused. Any other family has `perspective == None` | `err:camera.invalid_projection` (`field` names the member) |

`ValidProjection` holds the projection, `ppm`, `wn`, `M` and `M^-1`; only validated projections reach the pipeline.

```rust
pub struct ValidProjection {
    pub projection: Projection,
    pub ppm: f64,
    pub wn: Vec3,                 // GEO Vec3, unit
    pub m: [[f64; 3]; 3],         // section 2.1
    pub m_inv: [[f64; 3]; 3],     // section 2.1 adjugate
    pub perspective_basis: Option<PerspectiveBasis>,   // `Some` only for `Perspective` (section 2.3)
}

pub struct PerspectiveBasis {
    pub eye: Vec3, pub rt: Vec3, pub up: Vec3, pub bk: Vec3,
    pub fy: f64,                  // 1.0 / tan(fh)
    pub half_height: f64,         // S = 0.5 * view_height; fixed when the camera is validated
}

pub enum ProjectionError {
    NonFinite { field: SmolStr },                    // err:camera.invalid_projection
    OutOfRange { field: SmolStr },                   // err:camera.invalid_projection
    Degenerate,                                      // err:camera.projection_degenerate
}
```

A perspective `ValidProjection` has `wn`, `m` and `m_inv` set to the zero value and carries the basis `(E, rt, up, bk)`, `fy` and `S` of section 2.3 in an additional `perspective_basis` member, computed once at validation by the steps of section 2.3 that do not depend on the point.

Check 6 uses the matrix `M` at the actual `ppm`, because that is the matrix that is inverted. `ground_x = (0, 0.5), ground_z = (0, 0.5)`
has `w = (0, 0, 0)` and is refused by check 5. The presets are validated by AC-REN-001.1 and AC-REN-003.1, which name the accepted cases.

## 5. View origin and integer raster frame

A view places the projection in a raster frame with an integer origin:

```
view_raster = project(p) - view.origin          // view.origin: RasterPos (i32), chosen by the camera (camera.md section 4.1)
```

Because `view.origin` is an integer, subtracting it preserves the fractional part of the raster position. Pixel `(x, y)` of the view
covers `[x, x+1) x [y, y+1)` (contracts.md section 7.2).

## 6. Object-origin snapping (render-only)

Objects are snapped so that their **origin** lands on an integer raster position. (Not for the `Perspective` family, section 2.3.) This keeps each object's raster lattice aligned
with its origin, which is what pixel artists expect.

### Algorithm `snap_object_origin(projection, origin_world) -> origin_world'`

1. `r = project(origin_world).raster` (`f64`, before the view origin).
2. `s = ( round_half_even(r.x) - r.x , round_half_even(r.y) - r.y )`.
3. `delta = M^-1 * (s.x, s.y, 0)`. Since `M * delta = (s.x, s.y, 0)`, the raster position moves by exactly `s`, and the depth
   component is unchanged (the right-hand side has depth component 0).
4. Return `origin_world + delta`. Every vertex of the object is translated by `delta` **in the render only** (S2 of `pipeline.md`).

Properties:

- **Render-only (ADR-0420).** Snapping never changes the stored scene: `ENV` `SceneObject` positions, `PHY` bodies, contacts and
  exported positions keep the stored value. The rendered position differs from the stored one by `delta`, whose raster magnitude is at
  most `sqrt(2) / 2` pixels. Pixel inspection reports the rendered position; exports of scene data report the stored position
  (`export/`, `environments/`). Two objects that touch in the scene may render up to one pixel apart; this is the stated visual effect
  of the snapping rule.
- **Integrality.** After snapping, `project(origin_world').raster` is integer-valued within `2^-28` raster pixels for every origin with
  `|origin| <= 1000` m and `ppm <= 256` (the bound follows from `4 * 2^-53 * |raster|` with `|raster| <= 2^22`; AC-REN-004.1).
- **Depth.** The depth of the origin changes by at most `2^-30` metres (`kappa <= 1024`, `|origin| <= 1000`).
- **Once per render.** Snapping is applied once per object per render, from its rest-pose origin. Pose changes do not re-snap the object,
  because pose motion around the origin is what pixel animation shows (`output-outlines-transparency.md` section 5).

## 7. Snap lattice and pixel density

- **World pixel** (`term:world-pixel`): the world-space distance of one raster pixel along the horizontal raster axis, `1 / ppm` metres at
  zoom 1, where `ppm` is `ArtDirection.pixels_per_metre` (contracts.md section 7.1).
- **Snap lattice** (`term:snap-lattice`): the set `L = { p in world : project(p).raster in Z^2 }` for a validated projection. It is the
  family of lines parallel to `w` through the points of `M^-1 * (Z^2 x {0})`. Its points are the only places an object origin lands
  on the raster lattice without sub-pixel offset.

## 8. Sub-pixel policy

1. Object origins are snapped (section 6). Nothing else in the transform is snapped.
2. Vertices keep their `f64` raster positions until rasterisation. The rasteriser quantises them to a `1/256` pixel grid, round half
   even (`rasterization.md` section 1.2).
3. Depth keeps full precision in metres until it is quantised to `DEPTH_QUANTUM = 2^-16` metre (`rasterization.md` section 1.2).
4. Raster positions never enter a domain value as a float after rasterisation. `RenderOutput` contains integers and codes only.

## 9. Requirements

### REQ-REN-001 — Projection families and the default projection

- **Statement:** The canonical renderer SHALL provide the `Front` and `Axonometric` projection families of section 1, and SHALL use
  `DEFAULT_PROJECTION` (section 3) whenever a camera does not set one.
- **Priority:** must

#### AC-REN-001.1 — Default projection is the 2:1 dimetric preset

- **Criterion:** For `DEFAULT_PROJECTION` with `ppm = 16`, `project((1,0,0)).raster - project((0,0,0)).raster` equals `(16, 8)`,
  `project((0,0,1)).raster - project((0,0,0)).raster` equals `(-16, 8)` and `project((0,1,0)).raster - project((0,0,0)).raster`
  equals `(0, -16)`, each exactly in `f64`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(projection.raster_offset(projection.default_ppm(16.0), vec3(1.0, 0.0, 0.0)) == pair(16.0, 8.0))
    & holds(projection.raster_offset(projection.default_ppm(16.0), vec3(0.0, 0.0, 1.0)) == pair(-16.0, 8.0))
    & holds(projection.raster_offset(projection.default_ppm(16.0), vec3(0.0, 1.0, 0.0)) == pair(0.0, -16.0)).
evidence := [concrete, concrete, concrete].
```

#### AC-REN-001.2 — Front projection maps Z to depth only

- **Criterion:** For the `Front` preset, `project(p).raster` is independent of `p.z` for every `p` with `|p| <= 1000` (exact equality of
  the raster components), and `project(p).depth` equals `p.z` within `1e-12` metres.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, vec3, holds(vec3.length(P) =< 1000.0)
        => holds(projection.raster(projection.front(), P) == projection.raster(projection.front(), vec3(x(P), y(P), 0.0))))
    & all(P, vec3, holds(vec3.length(P) =< 1000.0)
        => holds(f64.abs(projection.depth(projection.front(), P) - z(P)) =< 1.0e-12)).
evidence := [universal, universal].
```

### REQ-REN-002 — Depth convention

- **Statement:** Depth SHALL increase toward the viewer as contracts.md section 7.3 requires, and the depth of a point SHALL be its
  component along the viewing axis `wn`.
- **Priority:** must

#### AC-REN-002.1 — Larger depth is nearer

- **Criterion:** For `DEFAULT_PROJECTION` with `ppm = 16`, the points `a = (0,0,0)` and `b = (1,1,1)` project to the same raster position
  exactly, and `depth(b) - depth(a) = sqrt(3)` within `1e-12` metres.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(projection.raster(projection.default_ppm(16.0), vec3(0.0, 0.0, 0.0)) == projection.raster(projection.default_ppm(16.0), vec3(1.0, 1.0, 1.0)))
    & holds(f64.abs((projection.depth(projection.default_ppm(16.0), vec3(1.0, 1.0, 1.0)) - projection.depth(projection.default_ppm(16.0), vec3(0.0, 0.0, 0.0)))
        - f64.sqrt(3.0)) =< 1.0e-12).
evidence := [concrete, concrete].
```

#### AC-REN-002.2 — Ray consistency

- **Criterion:** For every validated parallel projection (`Front` or `Axonometric`; any `ppm` in `[1, 256]`, `kappa <= 1024`) and every `p` with `|p| <= 1000`,
  `unproject(project(p).raster, project(p).depth)` equals `p` within `1e-9` metres per component.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(V, validated_projection, all(P, vec3,
        holds(vec3.length(P) =< 1000.0)
        => holds(f64.abs(x(projection.unproject(V, projection.raster(V, P), projection.depth(V, P))) - x(P)) =< 1.0e-9
                 and f64.abs(y(projection.unproject(V, projection.raster(V, P), projection.depth(V, P))) - y(P)) =< 1.0e-9
                 and f64.abs(z(projection.unproject(V, projection.raster(V, P), projection.depth(V, P))) - z(P)) =< 1.0e-9))).
evidence := universal.
```

### REQ-REN-003 — Projection validation

- **Statement:** Every projection SHALL be validated by section 4 before use, and a degenerate or ill-conditioned projection SHALL be
  rejected with a typed error.
- **Priority:** must

#### AC-REN-003.1 — Degenerate projections are rejected

- **Criterion:** `validate_projection` returns `err:camera.projection_degenerate` for `ground_x = (0, 0.5)`, `ground_z = (0, 0.5)` (where
  `w = 0`), and for every projection with `kappa > 1024` in a seeded set of 10 000 projections (`Seed(3)`, components drawn by `draw_unit_f64`
  and scaled to `[-8, 8]`, classified by computing `kappa` exactly as section 4 states). It returns success for the default projection and for
  `ground_x = (1, 0)`, `ground_z = (2, 0)`, whose `w = (-2, 0, 1)`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(projection.validate(projection.with_ground(pair(0.0, 0.5), pair(0.0, 0.5))) == Err("camera.projection_degenerate"))
    & all(P, projection, holds(projection.kappa(P) > 1024.0) => holds(projection.validate(P) == Err("camera.projection_degenerate")))
    & holds(projection.validate(projection.default()) == Ok())
    & holds(projection.validate(projection.with_ground(pair(1.0, 0.0), pair(2.0, 0.0))) == Ok())
    & holds(projection.w(projection.with_ground(pair(1.0, 0.0), pair(2.0, 0.0))) == vec3(-2.0, 0.0, 1.0)).
evidence := [concrete, sampled(gen.ProjectionCase, 10000, "3"), concrete, concrete, concrete].
```

#### AC-REN-003.2 — Non-finite and out-of-range fields are rejected

- **Criterion:** `validate_projection` returns `err:camera.invalid_projection` for each of the six scalar inputs (`ground_x.x`, `ground_x.y`,
  `ground_z.x`, `ground_z.y`, `vertical`, `ppm`) set to `NaN`, `+inf` or `-inf`, one at a time (18 cases), and for `ppm = 0.5` and
  `ppm = 256.5`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, projection_scalar_input, all(V, nonfinite_value, holds(projection.validate(projection.with_scalar(S, V)) == Err("camera.invalid_projection"))))
    & holds(projection.validate(projection.with_ppm(projection.default(), 0.5)) == Err("camera.invalid_projection"))
    & holds(projection.validate(projection.with_ppm(projection.default(), 256.5)) == Err("camera.invalid_projection")).
evidence := [exhaustive, concrete, concrete].
```

### REQ-REN-004 — Object-origin snapping

- **Statement:** The renderer SHALL snap each object origin to an integer raster position by section 6, without changing the object's stored
  position or depth.
- **Priority:** must

#### AC-REN-004.1 — Snapped origin is integral

- **Criterion:** For 10 000 pseudo-random origins with `|p| <= 1000` (`Seed(4)` by `draw_unit_f64`) and `ppm` drawn from `{1, 16, 256}`, after
  `snap_object_origin` the raster position has both components integral within `2^-28` raster pixels, and the depth changes by at most `2^-30`
  metres.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, origin_case,
        holds(f64.abs(projection.snapped_raster_x(P) - f64.round_half_even(projection.snapped_raster_x(P))) =< 1.0 / 268435456.0
              and f64.abs(projection.snapped_raster_y(P) - f64.round_half_even(projection.snapped_raster_y(P))) =< 1.0 / 268435456.0
              and f64.abs(projection.snapped_depth(P) - projection.unsnapped_depth(P)) =< 1.0 / 1073741824.0)).
evidence := sampled(gen.OriginCase, 10000, "4").
```

#### AC-REN-004.2 — Half-way ties round to even

- **Criterion:** An origin whose raster x is exactly `k + 0.5` for integer `k` snaps to `k` when `k` is even and to `k + 1` when `k` is odd.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, int,
        (holds(K rem 2 == 0) => holds(projection.snap_raster_component(f64.of_int(K) + 0.5) == f64.of_int(K)))
        & (holds(K rem 2 \== 0) => holds(projection.snap_raster_component(f64.of_int(K) + 0.5) == f64.of_int(K + 1)))).
evidence := universal.
```

#### AC-REN-004.3 — Snapping is render-only

- **Criterion:** After a render of `ref-scene-forest`, the stored `SceneObject` positions are byte-equal to their values before the render
  (the render takes `RenderInputs` by shared reference and returns no scene value).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(projection.scene_object_positions(fixture.state_after_render("ref-scene-forest")) == projection.scene_object_positions(fixture.state_before_render("ref-scene-forest"))).
evidence := concrete.
```

### REQ-REN-005 — Sub-pixel policy

- **Statement:** Only object origins SHALL be snapped; vertices SHALL keep their continuous raster positions until rasterisation, and
  rasterised coordinates SHALL be quantised as section 8 states.
- **Priority:** must

#### AC-REN-005.1 — Vertices are not snapped

- **Criterion:** For `DEFAULT_PROJECTION` with `ppm = 16`, a vertex at offset `(0.3, 0, 0)` from a snapped origin has a raster offset from the
  origin's raster position equal to `project((0.3,0,0)).raster`, which is `(4.8, 2.4)` exactly; the offset is not rounded before rasterisation.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(projection.raster(projection.default_ppm(16.0), vec3(0.3, 0.0, 0.0)) == pair(4.8, 2.4))
    & holds(projection.raster_offset_unrounded(projection.default_ppm(16.0), vec3(0.3, 0.0, 0.0)) == projection.raster(projection.default_ppm(16.0), vec3(0.3, 0.0, 0.0))).
evidence := [concrete, concrete].
```

### REQ-REN-1430 — Perspective projection is validated and exact

- **Statement:** A `Perspective` projection SHALL be accepted only when check 8 of section 4 holds, and every canonical value derived from it (eye space, screen position, depth code,
  interpolated attributes) SHALL be computed by the integer pipeline of section 2.3 and no other.
- **Priority:** must

#### AC-REN-1430.1 — Validation of the perspective parameters

- **Criterion:** `validate_projection` accepts `Perspective40` and refuses with `err:camera.invalid_projection` each of: `fov_y` of 9.99 and 120.01 degrees, as radians (`d * pi / 180`), `near` below `2^-8`, `near >= far`, `far` 10000.5,
  `distance` 0 and above `far`, `yaw` of -180 and 180.5 degrees, `|pitch|` of 89.91 degrees (each as radians), `perspective == None` with family `Perspective`, and `perspective == Some` with a parallel family (11 cases), and
  refuses a non-finite member (6 members, 3 values each).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(projection.validate(projection.perspective40()) == Ok())
    & all(C, perspective_invalid_case, holds(projection.validate(projection.perspective_case(C)) == Err("camera.invalid_projection")))
    & all(M, perspective_member, all(V, nonfinite_value, holds(projection.validate(projection.perspective_with_member(M, V)) == Err("camera.invalid_projection")))).
evidence := [concrete, exhaustive, exhaustive].
```

#### AC-REN-1430.2 — The target lands at the centre pixel

- **Criterion:** For `Perspective40` on a `64 x 48` view, the target projects to the raster position `(32.0, 24.0)` exactly, and the point `target + 1 m` along `rt` at `distance 12` projects to
  `x = 32 + round_half_even((1 / 12) * fy * 24 * 256) / 256`, each as the exact `f64` result of section 2.3 step 4.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(projection.perspective_raster(projection.perspective40(), 64, 48, projection.target_point()) == pair(32.0, 24.0))
    & holds(projection.perspective_screen_q(projection.perspective40(), 64, 48, projection.target_plus_right(1.0)) == projection.expected_screen_q_right_1m()).
evidence := [concrete, concrete].
```

### REQ-REN-1431 — Canonical perspective output is bit-identical on every platform

- **Statement:** For equal inputs the canonical perspective output (colour, depth, part, material, normal, uv and coverage buffers) SHALL be byte-identical on native x86-64, native aarch64 and wasm32, with no tolerance. The perspective division needs wide integer intermediates that WGSL lacks, so the GPU perspective image is a GPU preview (`contracts.md` §13, ADR-1561): labelled approximate, with no equal-bytes claim, and the canonical image is the one saved and exported.
- **Priority:** must

#### AC-REN-1431.1 — Cross-platform equality of the canonical output

- **Criterion:** For each of the perspective reference scenes (`ref-scene-forest` and the `Perspective40` camera at yaw 0, 45, 90 and 135 degrees and pitch -30, 0, 20 and 60 degrees; the cube,
  the sphere and a 5-triangle near-plane-crossing fan), the SHA-256 digest of the canonical buffers is equal on the three native targets, and the GPU preview of the same scene is labelled approximate and is not compared byte for byte (`contracts.md` §13).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("perspective-cube"), fixture("perspective-sphere"), fixture("perspective-near-crossing-fan"), fixture("ref-scene-forest-perspective40")].
golden := ["golden/perspective-cube.sha256", "golden/perspective-sphere.sha256", "golden/perspective-near-fan.sha256", "golden/ref-scene-forest-perspective40.sha256"].
tolerance := exact.
```

#### AC-REN-1431.2 — No floating-point step outside section 2.3

- **Criterion:** The emitted perspective stages contain no fused multiply-add, no `f32` operation, no platform libm call and no `f64` operation after the boundary of `rasterization.md` section 1.2;
  the only transcendental functions are `sin`, `cos` and `tan` of `eidovra-math` and they occur only at camera validation.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(projection.perspective_fma_count() == 0 and projection.perspective_f32_ops() == 0 and projection.perspective_platform_libm_calls() == 0
        and projection.perspective_f64_ops_after_boundary() == 0 and projection.perspective_transcendentals_outside_validation() == 0).
evidence := static("emitted perspective stages: operation census").
```

### REQ-REN-1432 — Near-plane clipping and perspective-correct attributes are exact

- **Statement:** Triangles crossing `d = near` SHALL be clipped by the vertex-ordered Sutherland-Hodgman of section 2.3 step 3, and attributes SHALL be interpolated by the `i128` quotient of step 6, so that a
  triangle's covered pixels, depth codes and attribute codes are a function of its vertex values only.
- **Priority:** must

#### AC-REN-1432.1 — Clipping is deterministic and order-stable

- **Criterion:** A triangle with two vertices behind the near plane yields one clipped triangle and a triangle with one vertex behind yields two, in the vertex order of step 3; permuting the input vertex order cyclically changes
  the output vertex sequence only by the same cyclic rotation, and the union of covered pixels is identical. A triangle entirely behind the near plane covers no pixel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, near_crossing_triangle,
        holds(array.len(projection.clip_near(T)) == projection.expected_clip_count(T)
              and projection.covered_pixels_of_clipped(projection.clip_near(T)) == projection.covered_pixels_of_clipped(projection.clip_near(triangle.rotate(T, 1)))))
    & all(T, behind_near_triangle, holds(projection.covered_pixels_of_clipped(projection.clip_near(T)) == empty())).
evidence := [sampled(gen.NearTriangle, 2000, "1430"), sampled(gen.BehindTriangle, 500, "1431")].
```

#### AC-REN-1432.2 — Perspective-correct interpolation of a known case

- **Criterion:** For a triangle whose vertices have `d = 1, 2, 4` metres and a uv code ramp `0, 0, 65535` in `u`, the covered sample at barycentric numerators `(w0, w1, w2) = (A2/4, A2/4, A2/2)` has `u` equal to
  the value of the `i128` quotient of step 6 (`round_half_even(w2*65535*Q_2 / (w0*Q_0 + w1*Q_1 + w2*Q_2))`, computed in the test from the integer vertex values), which is not the affine value `32768`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(projection.perspective_u_at(fixture.perspective_triangle_1_2_4(), 1, 1, 2) == projection.perspective_u_expected(fixture.perspective_triangle_1_2_4())
        and projection.perspective_u_expected(fixture.perspective_triangle_1_2_4()) \== 32768).
evidence := concrete.
```

### REQ-REN-1433 — Parallel projections are unchanged

- **Statement:** Adding the `Perspective` family SHALL NOT change a byte of the canonical output of any `Front` or `Axonometric` render, and a document with no `Perspective` camera SHALL store and hash exactly as before.
- **Priority:** must

#### AC-REN-1433.1 — Existing goldens hold

- **Criterion:** Every golden digest of `rendering/testing.md` section 3 recorded before ADR-1517 is reproduced exactly after it, and a document with `perspective == None` on every projection has stored bytes without the `perspective` field.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("goldens-before-adr-1517")].
golden := ["golden/digests-before-adr-1517.sha256"].
tolerance := exact.
```

## 10. Invariants

#### INV-REN-1430 — Perspective never reaches a parallel projection's code path

- **Statement:** No stage reached by a `Front` or `Axonometric` projection reads `Projection.perspective`, and no stage reached by a `Perspective` projection reads `ground_x`, `ground_z`, `vertical` or `M`.
- **Verification:** static-analysis

```formal
statement := holds(projection.parallel_stages_reading_perspective() == 0 and projection.perspective_stages_reading_affine_fields() == 0).
evidence := static("field read census of the projection stages").
```

#### TEST-REN-1430 — Perspective projection
- **Verifies:** AC-REN-1430.1, AC-REN-1430.2, AC-REN-1431.1, AC-REN-1431.2, AC-REN-1432.1, AC-REN-1432.2, AC-REN-1433.1, INV-REN-1430
- **Method:** exhaustive, golden-image, static-analysis

#### INV-REN-001 — Projection matrix consistency

- **Statement:** For every validated projection, `M * M^-1 = I` within `1e-12` per entry, and rows 1 and 2 of `M` are orthogonal to `wn`
  within `1e-12`.
- **Verification:** property

```formal
statement := all(V, validated_projection, all(I, matrix_index, all(J, matrix_index,
        holds(f64.abs(mat3.entry(mat3.mul(projection.matrix(V), mat3.inverse(projection.matrix(V))), I, J) - (I == J -> 1.0 ; 0.0)) =< 1.0e-12))))
    & all(V, validated_projection,
        holds(f64.abs(vec3.dot(mat3.row(projection.matrix(V), 1), projection.wn(V))) =< 1.0e-12
              and f64.abs(vec3.dot(mat3.row(projection.matrix(V), 2), projection.wn(V))) =< 1.0e-12)).
evidence := [universal, universal].
```

#### INV-REN-002 — Integer view origin

- **Statement:** The view origin is always an `i32` pair; no stage subtracts a fractional origin.
- **Verification:** static-analysis

```formal
statement := all(S, render_stage, holds(projection.view_origin_is_i32_pair(S) == true))
    & all(S, render_stage, holds((\+ projection.subtracts_fractional_origin(S)))).
evidence := [static("stage inputs of projection.md"), static("stage inputs of projection.md")].
```

## 11. References

- contracts.md sections 7.1, 7.2, 7.3, 10 (units, spaces, projection conventions, numerics).
- ADR-0004, ADR-0410 (projection family, amended by ADR-0422), ADR-0414 (integer zoom for canonical output), ADR-0417 (ART owns the density
  and the shading rules), ADR-0420 (projection validity and render-only snapping).
- The 2:1 pixel-art slope is a parameter choice of this specification, not a claim about the exact output of any external tool.
