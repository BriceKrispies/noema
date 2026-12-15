# Rasterization into G-buffers

This file specifies stage S3 (`Project`) and stage S4 (`Rasterize`) of `pipeline.md`. Stage S3 ends the floating-point part of the
pipeline: its last step is the **quantization boundary** of ADR-0016. Every value S4 reads is an exact integer. Coverage, depth,
interpolation and every identifier channel are therefore bit-identical on the CPU and on the GPU (contracts.md section 10 rule 6,
ADR-0016). The exact integer type used after the boundary is `Wide<N>` of ADR-0425: a sequence of 32-bit words, with the width of
every value stated where it is produced.

## 1. Triangle setup

### 1.1 Projection (before the boundary, f64)

For every vertex `v` of a visible instance (already snapped, `projection.md` section 6), compute in `f64`:

```
raster_f = project(v.position).raster - view.origin         // f64, view raster space
depth_m  = project(v.position).depth                         // f64 metres
n_w      = normalize(v.normal)                              // f64, world space (section 4.3)
```

For a `Perspective` projection (`projection.md` section 2.3, ADR-1517) the two lines above are replaced by steps 2 to 5 of that section (eye space, near-plane clipping before this step, the divide by `d`, `depth_m = far - d`); the boundary below and everything after it are unchanged, and a clipped triangle enters section 1.3 as one to `n - 2` ordinary triangles.

### 1.2 Quantization boundary

Raster positions are quantised to a 1/256-pixel grid, round half to even (`SUB = 256`):

```
X = round_half_even(raster_f.x * 256) as i32      // |X| <= 2^30 (limit below)
Y = round_half_even(raster_f.y * 256) as i32
```

Depth is quantised to integer depth units of `DEPTH_QUANTUM = 2^-16` metre. The **depth code** `DC` is the only depth value that is stored
anywhere: the quantised vertex record (`gpu-architecture.md` section 4), the G-buffer, the depth image, the fragment entries and the GPU winner
buffers. ADR-0016 requires an unsigned 32-bit depth; ADR-0432 records the offset and the range, and the shadow map of
`lighting-shadows.md` section 2.3 uses the same form:

```
D  = round_half_even(depth_m * 65536.0) as i32     // signed depth, |D| <= 2^31 - 1; an intermediate, never stored
DC = D + 2^31                                      // depth code, u32: DC = (D as i64 + 2147483648) as u32
```

`DC` is strictly increasing in `D`, so "greater depth" and "greater depth code" are the same order. A vertex stores `DC` (u32). Interpolation
(section 3) works on the signed `D`, which is recovered from the stored code without any arithmetic beyond a sign-bit flip:
`D = (DC ^ 0x8000_0000) as i32` (for every `DC` in `[0, 2^32 - 1]` this is exactly `DC - 2^31`, the two's-complement reading of `D`). The
code `DC` is formed once from the interpolated quotient. The code `0` is never a valid depth, so it is the sentinel `NO_DEPTH`.

A translation-only instance (`gpu-architecture.md` section 10) adds its signed translation delta `off_d` (i32, `2^-16` metre, a delta and not a
depth value) to the recovered `D` before the code is formed again: `DC_instance = ((D + off_d) as i32 as u32) ^ 0x8000_0000`, with `D + off_d`
inside the range of this section (a sum outside it is refused by the boundary, `err:render.limit_exceeded`, `limit = "depth_range"`).

The octahedral normal code of section 4.3 and the uv code of section 4.2 are quantised at the same boundary. After this step no
`f64` value is read by S4 or later stages; the boundary also quantises the shadow-map coefficients of `lighting-shadows.md` section 2.4.

A sprite mesh (`rigging/mesh2d.md` §4) is the one exception to the f64-then-quantise order above: rules R1 to R7 of that section are its only quantisation, and its output enters S3 as already-integer pixel values (animation request R-5, ADR-0016); no other float value reaches the boundary for it.

Valid range: `|D| <= 2147483583` (that is `2^31 - 65`), with `D` as above. Written on the unrounded product, the same bound is `|depth_m| * 65536.0 < 2147483583.5`, which is `|depth_m| < 32767.99901580810546875` metres exactly; rounding then gives `|D| <= 2147483583`. Every valid code lies in `[65, 4294967231]`. A depth outside that range is `err:render.limit_exceeded` with `limit = "depth_range"`. The same constant and rule apply to light depths (`lighting-shadows.md` section 2.3).

Limits: a vertex with `|raster_f.x| > 2^22` or `|raster_f.y| > 2^22` (relative to the view origin) is `err:render.limit_exceeded` with
`limit = "raster_extent"`. Such vertices are refused, not clamped (REQ-REN-024). With `|X| <= 2^30` the sub-pixel differences used by
section 2 are at most `2^31` in magnitude, which bounds every product below.

```noema raster.quantise
def raster.sub :: f64 -> i64.
raster.sub(V) := f64.to_i64(f64.round_half_even(V * 256.0)).

def raster.depth_units :: f64 -> i64.
raster.depth_units(DepthM) := f64.to_i64(f64.round_half_even(DepthM * 65536.0)).

def raster.depth_in_range :: i64 -> bool.
raster.depth_in_range(D) := D >= -2147483583 and D =< 2147483583.

def raster.depth_code :: i64 -> u64.
raster.depth_code(D) := D + 2147483648.

def raster.depth_of_code :: u64 -> i64.
raster.depth_of_code(Dc) := gpu.signed_depth(Dc).

def raster.instance_code :: u64 -> i64 -> u64.
raster.instance_code(Dc, OffD) := raster.depth_code(raster.depth_of_code(Dc) + OffD).

def raster.winding :: i64 -> i64 -> i64 -> i64 -> i64 -> i64 -> i64.
raster.winding(X0, Y0, X1, Y1, X2, Y2) := (X1 - X0) * (Y2 - Y0) - (Y1 - Y0) * (X2 - X0).
```

The block restates sections 1.2 and 1.3. `raster.sub` and `raster.depth_units` multiply an `f64` by a power of two (exact in binary64) and round half to even to an integer (`f64.round_half_even`), so the only rounding is the stated one; the domains are `|raster_f.x|, |raster_f.y| <= 2^22` and `raster.depth_in_range`, which is `|D| <= 2147483583` (a depth outside is `err:render.limit_exceeded`, `limit = "depth_range"`, decided before `raster.depth_code`). `raster.depth_code` is `DC = D + 2^31`, which for every `D` of the range lies in `[65, 4294967231]` and is the `u32` of the text. `raster.depth_of_code` is `(DC ^ 0x8000_0000) as i32`, the `gpu.signed_depth` of `gpu-shaders.md` section 3, and `raster.instance_code` is `DC_instance`: the text's `((D + off_d) as i32 as u32) ^ 0x8000_0000` equals `D + off_d + 2^31` for a sum in the range of this section. `raster.winding` is `A2` in exact arithmetic (the `Wide<2>` value of step 2); the triangle is culled when it is `0` after the swap that makes it positive.

### 1.3 Culling and winding

For a triangle with vertices `v0, v1, v2` (posed world positions in `f64`, before the boundary):

1. **Back-face test (world).** `n = cross(v1 - v0, v2 - v0)` in `f64`. The triangle is culled when `dot(n, wn) <= 0`, where `wn` is the unit
   depth vector of the projection (`projection.md` section 2). Materials are single-sided (ADR-0413). This step is not run in
   `RenderMode::PartSurface`, which has no projection and keeps every triangle of the part (`composition.md` section 3).
2. **Integer winding.** Compute `A2 = (X1-X0)*(Y2-Y0) - (Y1-Y0)*(X2-X0)` exactly (`Wide<2>` with a sign, width at most 64 bits). If
   `A2 < 0`, swap `v1` and `v2` (and their attributes) so `A2 > 0`.
3. **Zero area.** If `A2 == 0` after step 2, the triangle is culled and counted in `triangles_culled`.
4. **Off-view.** If the bounding box of `(X,Y)` does not intersect the view rectangle `[0, 256*W) x [0, 256*H)`, the triangle is counted in
   `triangles_outside` and skipped.

Step 1 decides culling. Step 2 only fixes the edge orientation used by the coverage rule; it never culls.

### 1.4 The S3 output: `RasterScene`

A translation-only instance (`gpu-architecture.md` section 10) is not quantised again per instance. Its part is quantised once in the asset
frame, and the instance adds one integer offset to every quantity of the base vertex: the raster `X` and `Y` of section 1.2 (with
`X = X_base + x`, `Y = Y_base + y`), the depth code through the signed `D = D_base + d` (section 1.2), and the light coordinates of
`lighting-shadows.md` section 2.3 (`lx = lx_base + lx`, `ly = ly_base + ly`, `ld = ld_base + ld`). The offset of a translation `t` is the
rounded image of `t` under the same linear maps, computed once at the boundary (`round_half_even`): `x, y` from `256 * project(t).raster`
without the view origin, `d` from `65536 * depth(t)`, and `lx, ly, ld` from `256 * (sx, sy)(t)` and `65536 * sd(t)`. Instances that are not
translation-only have their own base vertices and the zero offset. An instance with `in_view = false` (`pipeline-gather.md` step 4) contributes
triangles to `casters` only: its `x`, `y` and `d` offsets are zero, the raster and depth limits of section 1.2 apply to it through its light fields
alone, and a base vertex of a part with no in-view instance holds zero raster and depth fields and is not limit-checked.

#### type:InstanceOffset

- **Owner:** REN

```rust
/// Integer offset of one instance (rounding half to even at the boundary). Units: raster 1/256 pixel, depth and light depth 2^-16 metre,
/// light texels 1/256 shadow texel (lighting-shadows.md section 2.3).
pub struct InstanceOffset { pub x: i32, pub y: i32, pub d: i32, pub lx: i32, pub ly: i32, pub ld: i32 }
```

#### type:RasterScene

- **Owner:** REN
- **Size bound:** `casters.len() <= 2 000 000`, `primitives.len() <= casters.len()`, `vertices.len() <= 3 * casters.len()`, `instances.len() <= 100 000`; planned bytes `R` below.

```rust
/// Output of S3 (`pipeline.md` section 1). Every field is an integer; `f64` is not read after this stage.
pub struct RasterScene {
    pub view: ValidView,
    pub vertices: Arc<[RasterVertex]>,       // base vertices of the gathered parts, shared by the translation-only instances of a part
    pub instances: Arc<[InstanceOffset]>,    // one per GatheredInstance, indexed by instance_index
    pub primitives: Arc<[Primitive]>,        // view-kept triangles (section 1.3), sorted by draw key (section 5); the index is the ordinal
    pub casters: Arc<[Caster]>,              // every triangle of every instance with a non-zero light-space area, no culling (section 8)
    pub shadow_origin: RasterPos,            // (x0, y0) of lighting-shadows.md section 2.2, from the f64 minimum of the casters
}

/// One base vertex. The depth code of an instanced vertex is formed from `D = (dc ^ 0x8000_0000) as i32 + d` (section 1.2).
pub struct RasterVertex {
    pub x: i32,                              // section 1.2, relative to the view origin, 1/256 pixel
    pub y: i32,
    pub dc: u32,                             // depth code of the base position
    pub normal: [i16; 2],                    // octahedral world normal code (section 4.3)
    pub uv: [u16; 2],                        // surface uv code (section 4.2)
    pub metric: [i32; 2],                    // metric_fixed of the rest-pose metric (section 4.4)
    pub light: [i32; 3],                     // lx, ly relative to shadow_origin in 1/256 texel; ld in DEPTH_QUANTUM units (lighting-shadows.md 2.3)
}

/// One kept triangle of the view. `key` is `(draw_position, part, triangle)` of section 5; its ordinal is its index in `primitives`.
pub struct Primitive {
    pub vertices: [u32; 3],                  // indices into RasterScene.vertices, in the winding of section 1.3 step 2
    pub instance: u32,                       // index into RasterScene.instances; the object value of the G-buffer is instance + 1
    pub part: u16,                           // 1..=4095
    pub material: u16,                       // index into RenderInputs.materials, 1..=4095
    pub nu: u16,                             // texel counts of the part (section 4.4), for the anchor clamp
    pub nv: u16,
    pub draw_position: u32,
    pub triangle: u32,                       // triangle index within the part, before culling
}

/// One triangle for the shadow pass (section 8), with no culling.
pub struct Caster { pub vertices: [u32; 3], pub instance: u32 }
```

The view-kept list is ordered by the draw key of section 5 (`draw_position` descending, then `part` and `triangle` ascending), so the
primitive ordinal of section 5 is the index in `primitives`. Size bounds: `casters.len() <= 2 000 000` (the triangle limit of `pipeline.md`
section 7 counts every triangle, before culling), `primitives.len() <= casters.len()`, `vertices.len() <= 3 * casters.len()` and
`instances.len() <= 100 000`. The planned bytes of this value are `R = 40 V + 32 P + 16 C + 24 I` for `V` vertices, `P` primitives, `C` casters
and `I` instances (the record sizes above: `RasterVertex` 40 bytes, `Primitive` 32 bytes, namely `vertices` 12, `instance` 4, `part`, `material`, `nu` and `nv` 8, `draw_position` 4 and `triangle` 4, `Caster` 16 bytes and `InstanceOffset` 24 bytes; `AC-REN-011.4` asserts them). The GPU `PrimitiveTable` record of `gpu-architecture.md` section 4 is a different 24-byte upload value that omits `draw_position` and `triangle` (the GPU order is the table index), and is not part of `R`. `R` is part of the byte plan of `pipeline.md` section 12.

## 2. Coverage rule

Every pixel `(x, y)` of the view has its **sample point** at its centre, in sub-pixel units:

```
S = ( 256*x + 128 , 256*y + 128 )
```

The **edge function** for directed edge `a -> b` evaluated at sample point `p` is

```
E_ab(p) = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)        // exact, Wide<2>, |E| <= 2^63
```

Each difference has magnitude at most `2^31`, so each product fits `Wide<2>` (magnitude at most `2^62`) and the difference of two
products at most `2^63`. The sign of `E` is decided on the exact value, never on a rounded one.

With `A2 > 0` (section 1.3), a point strictly inside the triangle has `E > 0` for all three edges `v0->v1`, `v1->v2`, `v2->v0`.

**Top-left edge.** A directed edge with direction `d = b - a` is a **top-left edge** when `d.y < 0` or (`d.y == 0` and `d.x > 0`).

**Coverage predicate.** A pixel is covered by the triangle iff, for each of the three edges `e`,
`E_e(S) > 0` or (`E_e(S) == 0` and `e` is a top-left edge).

**Shared-edge property (required, checked by AC-REN-020.2).** For two triangles that share an edge traversed in opposite directions,
exactly one of the two triangles covers every sample point lying exactly on that edge. The second triangle traverses the edge as `-d`;
if `d.y != 0`, exactly one of `d.y < 0` and `-d.y < 0` holds; if `d.y == 0`, exactly one of `d.x > 0` and `-d.x > 0` holds.

## 3. Depth and attribute interpolation

For a covered sample point `S`, the three barycentric numerators are the edge functions opposite each vertex:

```
w0 = E_{v1->v2}(S),  w1 = E_{v2->v0}(S),  w2 = E_{v0->v1}(S)     // all >= 0 for a covered point
Σ  = w0 + w1 + w2 = A2                                              // constant for the triangle
```

- **Depth (exact):** `D(S) = round_half_even( (w0*D0 + w1*D1 + w2*D2) / A2 )` on the signed vertex depths `D_i` recovered from the stored codes `DC_i` (section 1.2), computed with the exact `Wide<3>`
  operations of ADR-0425 (integer division, round half to even on the remainder), and then `DC(S) = D(S) + 2^31` (section 1.2). Bounds: every
  covered `w_i` is non-negative and `w0 + w1 + w2 = A2` with `|A2| <= 2^63`, so `|w0*D0 + w1*D1 + w2*D2| <= A2 * 2^31 <= 2^94`, which is inside
  `Wide<3>` (below `2^95`); the quotient is within the depth range of section 1.2.
- **Normal (exact, integer).** Each vertex normal is first decoded to an integer vector of scale `S_N = 32767` (section 4.3, no square
  root). For each component, `c = round_half_even( (w0*c0 + w1*c1 + w2*c2) / A2 )` with the same `Wide<3>` operations. The interpolated
  vector is encoded by section 4.3 (a division, no square root). Bounds: `|c_i| <= 2^16`, hence each product is below `2^79`.
- **UV (exact, integer).** Each component `u = round_half_even( (w0*U0 + w1*U1 + w2*U2) / A2 )` on the 16-bit unorm codes, then clamped
  to `[0, 65535]`. The weights are non-negative and sum to `A2`, with `|A2| <= 2^63` (section 1.3, step 2), and each code is at most
  `65535 < 2^16`. Each product and the three-term sum are therefore below `2^63 * 2^16 = 2^79` in magnitude, which needs `Wide<3>`
  (ADR-0425), not `Wide<2>`. The same bound holds for the normal components of this section.
- **Metric (exact, integer).** Each component of the rest-pose metric of section 4.4 is interpolated with the same rule, on the `i32` vertex
  values; `|metric_q| < 2^30` (ART's bound), so every product is below `2^93` and the sum below `2^95` (`Wide<3>`).
- **Fragments.** A non-opaque sample of `output-outlines-transparency.md` section 4.3 takes its depth, normal and metric by these same rules, at the
  centre of its pixel and on its own primitive, without a winner.

For a `Perspective` projection, depth, normal, uv and metric use the perspective-correct `i128` quotients of `projection.md` section 2.3 step 6 in place of the affine rules above (each vertex also carries its `Q_i`); coverage, the weights `w_i` and `A2` are the same.

The sample point `S` is always at the pixel centre; no multisampling exists.

## 4. G-buffer record

### 4.1 Layout

```rust
/// Per-pixel result of S4. Row-major, `index = y * width + x`.
pub struct GBuffer {
    pub width: u32,
    pub height: u32,
    pub covered: Arc<[bool]>,          // true where any opaque fragment won the pixel
    pub depth: Arc<[u32]>,             // depth code DC(S) of the winner (section 1.2); NO_DEPTH (0) where !covered
    pub object: Arc<[u32]>,            // instance_index + 1 of the winner; 0 where !covered
    pub part: Arc<[u16]>,              // part id of the winner; 0 where !covered
    pub material: Arc<[u16]>,          // material index of the winner; 0 where !covered
    pub normal: Arc<[[i16; 2]]>,       // octahedral code of the winner normal (section 4.3)
    pub uv: Arc<[[u16; 2]]>,           // surface uv of the winner, quantised (section 4.2)
    pub metric: Arc<[[i32; 2]]>,       // surface metric of the winner in ART's fixed point, metric_fixed (section 4.4)
}
```

`covered` is kept as `bool` in memory; `RenderOutput.coverage` packs it to `RasterMask` (RAS) at assembly. `Arc<[bool]>` is a value-level
representation of `RasterMask` inside the pipeline and is not exposed.

### 4.2 UV quantisation

The winner's uv is the exact integer of section 3. Its unorm meaning is `u = q / 65535`. The boundary code of a vertex uv is
`q = round_half_even( clamp(u, 0, 1) * 65535 )`, computed from the `f64` value of the vertex at the boundary. Decoding is exact:
`q / 65535` is a rational value that is never stored as a float by the renderer.

### 4.3 Octahedral normal code, world space

Normals are **world space** (contracts.md section 7.2 and rulings R5.6). The octahedral code uses two signed 16-bit components in
`[-32767, 32767]`, scale `S_N = 32767`.

Encoding of a unit world normal `n = (x, y, z)` at the boundary (`f64`, then rounded):

```
s  = |x| + |y| + |z|
px = x / s ;  py = y / s                                     // |px| + |py| <= 1 on the upper hemisphere
if z < 0:
    (px, py) = ( (1 - |py|) * sign(px), (1 - |px|) * sign(py) )    // fold the lower hemisphere; sign(0) = +1
code = ( round_half_even(px * 32767), round_half_even(py * 32767) )  // as i16
```

Decoding is exact integer arithmetic and uses no square root. For a code `(cx, cy)`:

```
z = 32767 - |cx| - |cy|                                      // integer, scale S_N
x = cx ;  y = cy
if z < 0:
    x = (32767 - |cy|) * sign(cx) ;  y = (32767 - |cx|) * sign(cy)     // fold back; z keeps its sign
result = (x, y, z)                                           // integer vector of scale S_N, unit within 1/32767 per component
```

The integer vector is the value used by section 3 and by S7. Interpolated vectors are re-encoded by the same encoding rule applied to the
integer vector (`s = |x| + |y| + |z|`, `px = x / s`, `py = y / s` as rounded divisions). If `s = 0` (the interpolated vector is `(0, 0, 0)`,
for example midway between opposite normals), the code is `(0, 0)`, the code of `(0, 0, 1)`; no division is performed.

The angular error of the code over unit normals is at most `0.005` degrees (AC-REN-022.2).

**Test vector (AC-REN-025.1):** `n = (1, 0, 0)` encodes to `(32767, 0)`; `n = (0, 0, 1)` encodes to `(0, 0)`; `n = (0, 0, -1)` encodes to
`(32767, 32767)`, which decodes back to `(0, 0, -1)`; the integer vector `(0, 0, 0)` encodes to `(0, 0)` by the rule for `s = 0`. These values fix the space and the sign convention for `export/` (EXP item 6).

### 4.4 Surface metric and anchor

`metric` is the **rest-pose** surface position of the winner in the lattice of the art direction, in ART's fixed point:

```
metric_q[c] = metric_fixed(m_c)  for c in (s, t),   m = the metric position of the rest-pose uv (GEO qry:geometry.surface_metric)
metric_fixed(m) = floor(256 * m * pixels_per_metre)                   // ART boundary value (art-direction/pixel-rules.md)
```

The boundary evaluates `metric_fixed` at each vertex of the part (`f64`, before the boundary), and the rasteriser interpolates the vertex values
exactly with the weights of section 3, as it does for uv. So the value of a pixel is an integer, and `metric` is the only surface value that
ART reads (`ShadeInput.surface_metric_q`, `lighting-shadows.md` section 3.2).

The **anchor** of a winner is its rest-pose texel, `u_texel = metric_q[0] >> 8` and `v_texel = metric_q[1] >> 8` (arithmetic shift, floor
division by 256), clamped to `[0, NU)` and `[0, NV)` where `NU, NV` are `texel_counts(ppm)` of GEO (`SurfaceParam::texel_counts`; rulings
R5.10: REN stores no second count). The anchor packs as `(v_texel << 16) | u_texel` and is the texel part of the `SurfaceAnchor` of
`pipeline.md` section 6, which keys the temporal band memory (`output-outlines-transparency.md` section 5). `NU` and `NV` must be `<= 65535`;
a part with larger counts is `err:render.limit_exceeded` (`limit = "surface_texels"`).

Because the metric comes from the rest-pose uv, it does not change when a pose moves the part, and dither and pattern (ART) use it directly
(`ShadeInput.surface_metric_q`). The texel anchor keys the temporal band memory only (`SurfaceAnchor`, `pipeline.md` section 6); it never
selects a dither threshold, a pattern sample or a band. Dither and pattern read `surface_metric_q` alone (`lighting-shadows.md` section 3.2).

## 5. Depth test and winner selection

For each covered opaque sample, the candidate is `(DC, key)`, where `DC` is its depth code (section 1.2) and
`key = (draw_position, part, triangle_index)`. `draw_position` is the position of the candidate's object in the draw order of its render
(`pipeline.md` section 3, `GatheredInstance.draw_position`; ADR-0430). Keys are compared with `draw_position` in **descending** order, then
`part` and `triangle_index` ascending, so a later object in the draw order is the nearer one on an exact tie.

- The candidate **wins** the pixel if the pixel is uncovered, or `DC > current.DC`, or `DC == current.DC` and `key` ranks before `current.key`
  under the order just stated.
- A winning candidate overwrites every attribute of the pixel record.
- **Primitive ordinal.** The same order is expressed as one integer for the GPU (`gpu-shaders.md` section 3): the primitive ordinal of a
  triangle is its zero-based rank among all triangles of the render, sorted by `key` in the order above. The winner of a tie is the smaller
  ordinal, which is the rule of the GPU's second pass. The ordinal is at most 2 000 000 (the triangle limit of `pipeline.md` section 7).

Transparent materials do not take part in this test (section 6).

## 6. Opaque and blend materials

- **Opaque** materials (`alpha == 255`) use the winner rule of section 5.
- **Invisible** materials (`alpha == 0`) are removed in S3 before triangle setup: their triangles are counted in `triangles_culled` and produce
  neither a winner nor a fragment (AC-REN-043.4).
- **Blend** materials (any effective alpha other than 0 or 255, ADR-0413) are not written to the G-buffer; their fragments go to S5
  (`output-outlines-transparency.md` section 4). There is no cutout class in v1: a pattern never removes coverage (ADR-0422), so a hole in
  an opaque surface is not expressible and is refused by ART validation.

`alpha` is the material's constant alpha, a `u8` from the material (ART `Material`). Per-texel alpha from patterns is not part of this stage.

## 7. Parallel execution

- The view is split into **bands of 64 rows** (the last band may be shorter). Band `k` covers rows `[64k, min(64(k+1), H))`.
- A triangle is placed in every band its bounding box intersects, in draw-key order.
- Each band writes only its own rows, so bands never write the same pixel. The winner rule of section 5 is a pure function of `(D, key)`
  and every candidate for a pixel is processed in the same per-band order (draw-key order), so the result is identical for any worker count.
- Step boundaries for the job system are bands (`contracts.md` section 14). What each band step computes and delivers to the job adapter is
  specified in `band-steps.md`.

## 8. Shadow-map rasterization

Shadow maps (`lighting-shadows.md` section 2.3) use the same triangle setup, coverage and depth quantisation, with the light basis of
`lighting-shadows.md` section 2.1 in place of the view projection. Every triangle of the casting geometry is rasterised without back-face
culling, the output is depth only (no attributes), and the winner is the candidate with the larger depth, the nearest to the light, with no
key tie-break. The light basis is not a `Projection`, so the view-projection rules of section 1.3 do not apply to it.

## 9. Canonical outputs of the rasteriser

| Output | Type | Range |
|---|---|---|
| `covered` | `bool` | exact |
| `depth` | `u32` | depth code `DC` of section 1.2, in `[65, 4294967231]`; `NO_DEPTH` = `0` for uncovered |
| `object` | `u32` | `0` or `instance_index + 1`, `<= 100000` |
| `part` | `u16` | `0..=4095`, `0` = none |
| `material` | `u16` | `0..=4095`, `0` = none |
| `normal` | `[i16; 2]` | `[-32767, 32767]^2`, world space |
| `uv` | `[u16; 2]` | `[0, 65535]^2` |
| `metric` | `[i32; 2]` | `metric_fixed` of the rest-pose metric; anchor texel `(metric >> 8)` clamped to `[0, NU) x [0, NV)` |

`part` and `material` value `0` are reserved for "none" and are never assigned to geometry.

## 10. Edge cases

- **Degenerate projection of a visible triangle.** A triangle whose three projected points are collinear has `A2 == 0` and is culled (section 1.3).
- **Triangle partly outside the view.** Only pixels inside the view are tested; the bounding box is clamped to the view rectangle. No clipping
  of geometry is performed.
- **Coincident faces.** Resolved by the draw key (section 5).
- **Vertices exactly on a pixel boundary.** The sample points are pixel centres, so a vertex at an integer raster coordinate sits on a pixel
  corner, never on a sample point, unless the sub-pixel position is `k + 0.5`, in which case the top-left rule of section 2 decides.

## 11. Invariants

#### INV-REN-020 — Exact coverage

- **Statement:** For a fixed triangle and view, the set of covered pixels is a pure function of the quantised integer vertices, with no
  floating-point decision in the coverage test.
- **Verification:** property

```formal
statement := all(T, triangle, all(V, view_spec,
        holds(rasterisation.covered_pixels(T, V) == rasterisation.covered_pixels_of_integer_vertices(raster.quantised_vertices(T, V), V)
              and array.len(rasterisation.float_operations_in_coverage_test(T, V)) == 0))).
evidence := universal.
```

#### INV-REN-021 — One winner per pixel

- **Statement:** Each pixel of `GBuffer` records exactly one opaque winner or none, and its depth code equals the maximum `DC` over all covered
  opaque candidates of that pixel.
- **Verification:** property

```formal
statement := all(P, gbuffer_pixel,
        (holds(array.len(rasterisation.covered_opaque_candidates(P)) == 0)
            => holds(rasterisation.opaque_winner(P) == None()))
        & (holds(array.len(rasterisation.covered_opaque_candidates(P)) > 0)
            => holds(rasterisation.opaque_winner(P) \== None()
                     and rasterisation.pixel_depth_code(P) == rasterisation.max_depth_code(rasterisation.covered_opaque_candidates(P))))).
evidence := universal.
```

## 12. Requirements

### REQ-REN-020 — Exact pixel-centre coverage with top-left rule

- **Statement:** The rasteriser SHALL cover a pixel exactly when its centre satisfies the predicate of section 2, using exact integer edge
  functions of section 2.
- **Priority:** must

#### AC-REN-020.1 — Centre sampling

- **Criterion:** For the triangle with vertices `(0,0), (4,0), (0,4)` in pixels, the edge `v1->v2` lies on the centres of the pixels with
  `x + y = 3` and is not top-left, so the covered pixels are exactly the 6 pixels with `x + y <= 2` (0-based), verified pixel by pixel.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, pixel_in_triangle_0_0_4_0_0_4, holds(rasterisation.covered(P) == (x(P) + y(P) =< 2)))
    & holds(rasterisation.covered_pixel_count(triangle(vertex(0, 0), vertex(4, 0), vertex(0, 4))) == 6).
evidence := [exhaustive, concrete].
```

#### AC-REN-020.2 — Shared edges are not double covered or dropped

- **Criterion:** For 10 000 pseudo-random pairs of triangles sharing an edge (vertices drawn on the 1/256 grid with `Seed(20)` by
  `draw_u64`), every sample point on the shared edge is covered by exactly one of the two triangles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, shared_edge_triangle_pair, all(S, pixel_centre_on_shared_edge(T),
        holds(rasterisation.covering_triangle_count(T, S) == 1))).
evidence := sampled(gen.SharedEdgeTrianglePair, 10000, "20").
```

### REQ-REN-021 — Integer depth and deterministic winner

- **Statement:** Depth SHALL be interpolated in exact integer arithmetic (section 3) and the winner rule of section 5 SHALL decide every pixel.
- **Priority:** must

#### AC-REN-021.1 — Depth is exact

- **Criterion:** For the triangle of AC-REN-020.1 with signed depth units `D0 = 0`, `D1 = 65536`, `D2 = 0`, the signed depth at pixel `(0,0)` is
  `8192` exactly: `w0 = 12`, `w1 = 2`, `w2 = 2`, `A2 = 16`, and `(12*0 + 2*65536 + 2*0) / 16 = 8192`. Its depth code is `8192 + 2^31 = 2147491840`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(rasterisation.signed_depth(triangle_d_units(0, 65536, 0), pixel(0, 0)) == 8192)
    & holds(rasterisation.w0(pixel(0, 0)) == 12 and rasterisation.w1(pixel(0, 0)) == 2 and rasterisation.w2(pixel(0, 0)) == 2)
    & holds(rasterisation.a2(triangle_d_units(0, 65536, 0)) == 16)
    & holds(raster.depth_code(rasterisation.signed_depth(triangle_d_units(0, 65536, 0), pixel(0, 0))) == 2147491840)
    & holds(raster.depth_code(8192) == 8192 + 2147483648).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

#### AC-REN-021.2 — Tie-break by draw key

- **Criterion:** Two coplanar triangles of one object with equal depth code at a pixel: the one with the smaller `(part, triangle_index)` is the
  winner in 100% of 1 000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, coplanar_equal_depth_pair, holds(rasterisation.winner(C) == smaller_part_triangle_index(C))).
evidence := sampled(gen.CoplanarPair, 1000).
```

#### AC-REN-021.3 — Tie between two objects is won by the later object

- **Criterion:** Two scene objects `A` and `B` with `draw_position(A) = 3` and `draw_position(B) = 4` (`B` later in `Scene::object_order`), each
  holding one triangle that covers pixel `(x, y)` at exactly the same depth code: `B` is the winner at `(x, y)` in 100% of 1 000 generated
  cases, and the same render with the two objects swapped in `object_order` gives the object that is later in that order. The primitive
  ordinal of `B`'s triangle is smaller than that of `A`'s in both cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, two_object_scene,
        holds(rasterisation.winner_at(C, Original()) == object_b(C)
              and rasterisation.winner_at(C, Swapped()) == rasterisation.object_later_in_order(C, Swapped()))
        & all(O, object_order_variant,
            holds(rasterisation.primitive_ordinal(rasterisation.triangle_of(object_b(C), C, O))
                  < rasterisation.primitive_ordinal(rasterisation.triangle_of(object_a(C), C, O))))).
evidence := sampled(gen.TwoObjectScene, 1000).
```

### REQ-REN-022 — G-buffer channels

- **Statement:** The rasteriser SHALL write the G-buffer channels of section 4.1 with the encodings of sections 4.2 to 4.4.
- **Priority:** must

#### AC-REN-022.1 — Round trip of UV encoding

- **Criterion:** For every `q` in `0..=65535`, `encode(q / 65535) == q` exactly, and `decode(q) = q / 65535` is the rational value of the code.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Q, u16,
        holds(uv.encode(f64.of_int(Q) / 65535.0) == Q and uv.decode(Q) == rational(Q, 65535))).
evidence := exhaustive.
```

#### AC-REN-022.2 — Normal encoding error bound

- **Criterion:** For 100 000 pseudo-random unit normals (`Seed(22)`), the angle between the normal and its decoded integer vector is at most
  `0.005` degrees.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(N, unit_normal,
        holds(vec3.angle_degrees(N, rasterisation.decode_normal(rasterisation.encode_normal(N))) =< 0.005)).
evidence := sampled(gen.UnitNormal, 100000, "22").
```

### REQ-REN-023 — Bands and parallel determinism

- **Statement:** The rasteriser SHALL process 64-row bands in draw-key order per band and SHALL produce identical buffers for any worker count.
- **Priority:** must

#### AC-REN-023.1 — Worker-count invariance

- **Criterion:** The `GBuffer` of the reference scene is byte-equal for 1, 2, 3 and 8 workers.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, worker_count,
        holds(rasterisation.gbuffer("ref-scene-basic", W) == rasterisation.gbuffer("ref-scene-basic", 1))).
evidence := exhaustive.
```

### REQ-REN-024 — Limits and refusal, not clamping

- **Statement:** Values outside the representable range SHALL produce `err:render.limit_exceeded`, never a silent clamp.
- **Priority:** must

#### AC-REN-024.1 — Depth range refusal

- **Criterion:** A vertex with `depth_m = 32768.0` returns `err:render.limit_exceeded` with `limit = "depth_range"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(rasterisation.validate_vertex(vertex_depth_m(32768.0)) == Err("render.limit_exceeded"))
    & holds(render.error_limit(rasterisation.validate_vertex(vertex_depth_m(32768.0))) == "depth_range").
evidence := [concrete, concrete].
```

#### AC-REN-024.2 — Raster extent refusal

- **Criterion:** A vertex with raster `x = 4194305.0` relative to the view origin returns `err:render.limit_exceeded` with
  `limit = "raster_extent"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(rasterisation.validate_vertex(vertex_raster_x(4194305.0)) == Err("render.limit_exceeded"))
    & holds(render.error_limit(rasterisation.validate_vertex(vertex_raster_x(4194305.0))) == "raster_extent").
evidence := [concrete, concrete].
```

### REQ-REN-025 — Normals are world space

- **Statement:** The normal channel SHALL be the world-space normal of the winner, encoded by section 4.3, and SHALL be the only normal
  convention of `RenderOutput` and of the export that reads it (rulings R5.6).
- **Priority:** must

#### AC-REN-025.1 — Test vectors of the encoding

- **Criterion:** The encoding of section 4.3 maps `(1,0,0)` to `(32767, 0)`, `(0,0,1)` to `(0,0)` and `(0,0,-1)` to `(32767, 32767)`, the integer
  vector `(0, 0, 0)` (the `s = 0` case) to `(0, 0)` with no division performed, and the decoding of `(32767, 32767)` returns `(0, 0, -1)`, exact for
  these five cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(rasterisation.encode_normal(vec3(1.0, 0.0, 0.0)) == pair(32767, 0))
    & holds(rasterisation.encode_normal(vec3(0.0, 0.0, 1.0)) == pair(0, 0))
    & holds(rasterisation.encode_normal(vec3(0.0, 0.0, -1.0)) == pair(32767, 32767))
    & holds(rasterisation.encode_integer_normal(vec3i(0, 0, 0)) == pair(0, 0)
            and rasterisation.divisions_in_encoding(vec3i(0, 0, 0)) == 0)
    & holds(vec3.scale(rasterisation.decode_normal(pair(32767, 32767)), 1.0 / 32767.0) == vec3(0.0, 0.0, -1.0)).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

## 13. Platform and resource notes

- Sections 1.2 to 4 use `f64` only before the boundary of section 1.2. Every later operation is exact integer arithmetic of ADR-0425.
  No FMA is used (contracts.md section 10).
- The 64-row band size gives 64 bands for a 4096-row view; each band has a per-band triangle list built in draw-key order, costing one
  `u32` per triangle-band pair.

## 14. Security considerations

The rasteriser runs on data already validated by `pipeline.md` section 7; malicious vertex values are refused by section 1.2 limits before
any index arithmetic.

## 15. References

- contracts.md sections 7.2, 10, 14; ADR-0016 (integer pipeline), ADR-0425 (wide exact integers), ADR-0412 (fixed-point rasteriser),
  ADR-0413 (material classes), ADR-0008 (numerics), rulings R5.6 and R5.10.
- The top-left rule of section 2 is defined in this specification and proved in section 2; it is not taken from an external implementation.
