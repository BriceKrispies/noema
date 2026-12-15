# Key light, shadow maps and the shading input

This file specifies stages S6 (`ShadowMap`) and S7 (`Shade`) of `pipeline.md`: the single key light of the canonical renderer,
the shadow map of that light, the construction of the per-pixel `ShadeInput` that ART consumes, and the `ShadingBuffer` that stores
the result. The shading value, the band quantisation, the dither, the pattern, the atmospheric levels and the outline pass are
defined by `rendering/art-direction/pixel-rules.md` and are not restated here (ADR-0417).

**Shadow technique: shadow maps** (ADR-0411), rather than projected drop shadows. Shadow maps capture self-shadowing of articulated
and deformed parts from the same rasteriser used for the view, with exact integer comparisons. Point-light shadows do not exist, because
the canonical renderer has no point lights (section 1).

## 1. The key light

The art direction has exactly one light, `ArtDirection.light` (`LightConvention`, ART, `model.md`): the direction `to_light` from the
surface toward the light, and `cast_shadow_zeroes_diffuse`. There is no REN light type, no light table and no light command
(ADR-0417). The lighting environment of a render is therefore a function of its art direction hash.

`fn validate_key_light(l: &LightConvention) -> Result<ValidKeyLight, RenderError>` is pure and is applied in S6 as defence in depth
(ART refuses the same values first):

| Check | Error |
|---|---|
| `to_light` components are finite | `err:render.invalid_light_direction` |
| `|to_light| - 1` is within `1e-9` in absolute value | `err:render.invalid_light_direction` |
| `to_light.y > 0` (the key light is above the scene, ART `model.md`) | `err:render.invalid_light_direction` |

### type:ValidKeyLight

- **Owner:** REN

```rust
/// The validated key light, the only form the shadow pass receives.
pub struct ValidKeyLight {
    pub to_light: Vec3,                       // GEO Vec3, unit within 1e-9; copied from LightConvention.to_light
    pub cast_shadow_zeroes_diffuse: bool,     // ART LightConvention field, passed through to the shading input rule
}
```

Lighting in the canonical renderer is the ART shading value of `pixel-rules.md`: ambient fill `a` plus `(1 - a)` times the diffuse
term of the key light, with the diffuse term zeroed by `in_shadow` when the flag is set. Ambient and other light sources are not
inputs; a request cannot add one.

## 2. S6 Shadow map of the key light

### 2.1 Light basis

`LightBasis` is the orthonormal frame of the key light. It is a value distinct from `Projection`, because the light view must be
orthonormal, which the pixel projection family is not.

```rust
pub struct LightBasis {
    pub l: [f64; 3],        // unit direction toward the light (ValidKeyLight.to_light)
    pub right: [f64; 3],    // unit, horizontal
    pub up: [f64; 3],       // unit, = cross(l, right)
}
```

Construction (pure, `f64`):

```
up0 = (0, 1, 0)
if |dot(l, up0)| > 0.999999 then up0 = (1, 0, 0)
right = normalize(cross(up0, l))           // one sqrt
up    = cross(l, right)
```

Light coordinates of a world point `p` at the shadow density `ppm` (`ArtDirection.pixels_per_metre`), computed in `f64` before the
quantization boundary (ADR-0016):

```
sx = ppm * dot(p, right)
sy = ppm * dot(p, up)
sd = dot(p, l)            // metres toward the light; larger = nearer the light
```

One shadow texel equals one world pixel (`1 / ppm` metres), so shadow edges follow the pixel grid of the view.

```noema light.basis
def light.up0 :: vec3 -> vec3.
light.up0(L) := (f64.abs(vec3.dot(L, vec3(0.0, 1.0, 0.0))) > 0.999999 -> vec3(1.0, 0.0, 0.0) ; vec3(0.0, 1.0, 0.0)).

def light.basis :: vec3 -> light_basis.
light.basis(L) :=
    Right is vec3.normalize(vec3.cross(light.up0(L), L)),
    LightBasis(L, Right, vec3.cross(L, Right)).

def light.coords :: f64 -> light_basis -> vec3 -> vec3.
light.coords(Ppm, B, P) :=
    vec3(Ppm * vec3.dot(P, light_basis.right(B)), Ppm * vec3.dot(P, light_basis.up(B)), vec3.dot(P, light_basis.l(B))).
```

The block is the construction and the light coordinates above in `f64`. Its arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2. `vec3.normalize(v)` is `v / length(v)` with the correctly rounded `sqrt` of `vectors-transform.md` section 1; `vec3.cross` and `vec3.dot` are those of the same file, the dot product summed left to right. The domain is a unit `l` (`ValidKeyLight`), so that `cross(up0, l)` is non-zero.

### 2.1a Fixed-point receiver map

S6 and S7 never evaluate these `f64` formulas. The boundary (`rasterization.md` section 1.2) produces the **receiver map**: the affine
map from a view pixel's centre and its quantised depth to the light coordinates, as integers. With the sub-pixel centre
`Px = 256*x + 128`, `Py = 256*y + 128` (the view raster frame of `rasterization.md`, origin added) and the depth `D` of section 3.1's
units (`2^-16` metre), the light coordinates are

```
sx256 = round_half_even( (A[0][0]*Px + A[0][1]*Py + A[0][2]*D + A[0][3]) / 2^32 )   // units of 1/256 shadow texel
sy256 = round_half_even( (A[1][0]*Px + A[1][1]*Py + A[1][2]*D + A[1][3]) / 2^32 )
sd_q  = round_half_even( (A[2][0]*Px + A[2][1]*Py + A[2][2]*D + A[2][3]) / 2^32 )   // DEPTH_QUANTUM units
```

The 12 coefficients `A` are `i64` values rounded once at the boundary from the `f64` matrix that maps view pixels to light coordinates
(`projection.md` section 2.1 composed with `sx`, `sy`, `sd` above, the view origin included). Every product is exact in `Wide<3>` (ADR-0425):
`|Px| <= 2^30`, `|D| <= 2^31`, `|A| <= 2^63` gives products below `2^94`. The division by `2^32` is an arithmetic shift with round half to
even on the remainder.

```noema light.receiver_map
def light.receiver_coord :: i64 -> i64 -> i64 -> i64 -> i64 -> i64 -> i64 -> i64.
light.receiver_coord(A0, A1, A2, A3, Px, Py, D) :=
    int.div_round_half_even(A0 * Px + A1 * Py + A2 * D + A3, 4294967296).

def light.receiver_pixel :: i64 -> i64 -> array(i64) -> i64 -> triple(i64, i64, i64).
light.receiver_pixel(X, Y, A, D) :=
    Px is 256 * X + 128, Py is 256 * Y + 128,
    triple(light.receiver_coord(array.get(A, 0), array.get(A, 1), array.get(A, 2), array.get(A, 3), Px, Py, D),
           light.receiver_coord(array.get(A, 4), array.get(A, 5), array.get(A, 6), array.get(A, 7), Px, Py, D),
           light.receiver_coord(array.get(A, 8), array.get(A, 9), array.get(A, 10), array.get(A, 11), Px, Py, D)).
```

The block is the three formulas above with the coefficient `A[r][c]` at index `4r + c` of the array (the order of `gpu-shaders.md` section 5). It is exact integer arithmetic without wrap: the sum is the `Wide<3>` value of the text, and the domain is `|Px| <= 2^30`, `|D| <= 2^31` and `|A| <= 2^63`, so that every product is below `2^94`. `int.div_round_half_even` is the block `gpu.integer_ops` of `gpu-shaders.md` section 5: the quotient of the division by `2^32` rounded to nearest with ties to the even quotient, for a numerator of either sign, which is the "arithmetic shift with round half to even on the remainder" of the text; a tie occurs when the low 32 bits of the numerator are `2^31`.

### 2.2 Grid bounds

The minimum and maximum of `sx` and `sy` over every vertex of the casting geometry (every posed triangle of every gathered instance, in view or
not, `pipeline-gather.md` step 4; in v1 every instance casts) give `x0 = floor(min sx)`, `x1 = ceil(max sx)`, `y0 = floor(min sy)` and
`y1 = ceil(max sy)`. The grid is `W_s = x1 - x0 + 1` by `H_s = y1 - y0 + 1` texels. If `W_s > 4096` or `H_s > 4096`, the render fails
with `err:render.limit_exceeded` (`limit = "shadow_map"`).

**Empty casting geometry.** If the gathered scene has no triangle, the shadow map has width 0 and height 0, no texel exists, and every
lookup returns `vis = 1`. The view does not affect the shadow map, which is built from the casting geometry alone.

### 2.3 Rasterisation

The shadow map is produced by the rasteriser of `rasterization.md` (triangle setup, coverage, depth quantisation) with these rules:

- The raster position of a vertex is `(sx, sy) - (x0, y0)` in `f64`, quantised to the `1/256` grid round half even as in
  `rasterization.md` section 1.2. The depth is `sd` in metres, quantised to `DEPTH_QUANTUM` exactly as for the view.
- **No culling.** Back faces are rasterised, because a shadow caster occludes from either side. Degenerate (zero-area) triangles are
  still skipped.
- **Winner rule.** The candidate with the **larger** depth (nearer the light) wins; equal depths keep the value already stored, which is
  the same depth.
- Output: `ShadowMap`, with `SHADOW_NO_DEPTH` in uncovered texels. The light depth is stored in the same unsigned form as the view's depth
  code (ADR-0432): the code of a texel is `SC = sd_q + 2^31` as `u32`, where `sd_q` is the quantised light depth of section 2.1a. The
  range rule of `rasterization.md` section 1.2 applies to `sd_q` with the same constant: `|sd_q| <= 2147483583` in `DEPTH_QUANTUM`
  units, equivalently `|sd| * 65536.0 < 2147483583.5` metres, otherwise `err:render.limit_exceeded` with `limit = "depth_range"`. The view constant `NO_DEPTH` is not used here; the shadow sentinel is its own constant.

```rust
/// Sentinel of an empty shadow texel. Every covered texel holds a light depth code SC >= 65 above it (ADR-0432).
pub const SHADOW_NO_DEPTH: u32 = 0;

pub struct ShadowMap {
    pub basis: LightBasis,
    pub origin: RasterPos,       // (x0, y0)
    pub width: u32,              // W_s, 0 when there is no casting geometry
    pub height: u32,             // H_s
    pub depth: Arc<[u32]>,       // light depth codes SC, SHADOW_NO_DEPTH where empty; row-major
}
```

S6 returns `Option<ShadowMap>`: `None` when the request has `shadows = false`, otherwise `Some` (possibly of size 0 by 0).

### 2.4 Lookup and bias

For a receiver pixel (section 3.1), the light coordinates come from the receiver map of section 2.1a, then
`tx = floor(sx256 / 256) - x0` and `ty = floor(sy256 / 256) - y0` (floor is an integer shift).

```
receiver_code = sd_q + 2^31                                  // the receiver in the code form of section 2.3 (ADR-0432)
bias_q        = round_half_even(0.5 / ppm * 65536.0)         // computed at the boundary; 2048 at ppm 16
occluded      = inside(tx, ty) and depth[ty*W_s + tx] != SHADOW_NO_DEPTH
                and (depth[ty*W_s + tx] as i64 - receiver_code as i64) > bias_q
in_shadow     = occluded
```

If `(tx, ty)` lies outside the grid or the map is empty, `in_shadow = false`. The comparison is exact integer arithmetic, and the
subtraction is exact in `i64`.

```noema light.lookup
def light.lookup_texel :: i64 -> i64 -> i64 -> i64 -> pair(i64, i64).
light.lookup_texel(Sx256, Sy256, X0, Y0) := pair(int.asr(Sx256, 8) - X0, int.asr(Sy256, 8) - Y0).

def light.bias_q :: f64 -> i64.
light.bias_q(Ppm) := f64.to_i64(f64.round_half_even(0.5 / Ppm * 65536.0)).

def light.in_shadow :: i64 -> i64 -> u64 -> u64 -> u64 -> u64 -> u64 -> bool.
light.in_shadow(Tx, Ty, W, H, Stored, SdQ, BiasQ) :=
    (Tx < 0 or Ty < 0 or Tx >= W or Ty >= H -> false
    ; Stored == 0 -> false
    ; Stored - (SdQ + 2147483648) > BiasQ).
```

`light.lookup_texel` uses the arithmetic shift `int.asr` of `gpu.integer_ops` for "floor is an integer shift". `light.bias_q` evaluates `0.5 / ppm` and then the product with `65536.0`, each operation under the float rule of `traceability/mechanical-forms.md` section 2, in that order, then rounds the result half to even (`2048` at `ppm = 16`); its domain is `ppm` in the range of `ArtDirection.pixels_per_metre`. In `light.in_shadow`, `Stored` is `depth[ty*W_s + tx]` and the difference with the receiver code `sd_q + 2^31` is the exact `i64` difference; the empty map has `W = 0` and `H = 0`, so every lookup is outside the grid. The block is `gpu.in_shadow` of `gpu-shaders.md` section 5 with the grid test and the sentinel test in the order of this section.

## 3. S7 Shade: the input of ART

S7 visits every covered opaque pixel of the G-buffer in row order and, for each, builds one `ShadeInput` (ART `constraints` of
`pixel-rules.md`), calls `shade_pixel` and stores the returned `ArtPixel`. S7 is the only caller of `shade_pixel` in the canonical
renderer. No other code computes a band, a dither, a pattern or a palette index.

### 3.1 Receiver and normal

For a covered pixel `(x, y)` with winner depth code `DC` (`rasterization.md` section 5), the receiver is never unprojected in floating
point. Its world position is not needed: the lighting inputs are the integers of the receiver map (section 2.1a), the signed winner depth
`D = DC - 2^31` (`rasterization.md` section 1.2) and the integer normal:

```
n = decode_normal(gb.normal[i])     // rasterization.md section 4.3: integer vector of scale 32767, no square root
D = gb.depth[i] as i64 - 2^31       // signed depth of the winner, rasterization.md section 1.2
sd_q = sd coordinate of the receiver map at (Px, Py, D)     // section 2.1a; the receiver map is the boundary's fixed-point inverse projection
```

The receiver map is the quantised form of `projection.md` section 2.1 `unproject` at the view origin. Its error against the `f64` inverse is
bounded by the coefficient rounding, which is part of the definition (the value is what the boundary produced), not a tolerance.


### 3.2 ShadeInput fields

| `ShadeInput` field (ART) | REN value |
|---|---|
| `covered` | `true` (only covered opaque pixels are shaded here) |
| `material` | `Some(RenderInputs.materials[gb.material[i] - 1].id)` |
| `asset` | `Some(asset of the instance gb.object[i] - 1)` |
| `normal` | `round_half_even(n_S * 16384 / 32767)` per component, where `n_S` is the decoded integer vector of scale 32767 (`rasterization.md` section 4.3). This is ART's `[i32; 3]` in Q14 (`pixel-rules.md`) |
| `in_shadow` | `in_shadow` of section 2.4, or `false` when there is no shadow map |
| `surface_metric_q` | the winner's `metric` channel of `rasterization.md` section 4.4, the `metric_fixed` value (`[i32; 2]`, units of `1/256` output pixel at the art direction's density). Dither anchor `surface_metric_q >> 8` is the rest-pose texel index |
| `view_distance_q` | `round_half_even((target_depth_q - D) / 256)` in units of `1/256` metre, saturated to `[0, 2^24 - 1]`, where `D` is the signed depth of the winner and `target_depth_q = round_half_even(ViewSpec.target_depth * 65536)` is the signed quantised target depth (ART `model.md` `AtmosphericPerspective`); larger = farther |
| `depth` | `round_half_even(D / 256)` in units of `1/256` metre with the signed `D` above, saturated to `[0, 2^30)` (ART's `ShadeInput.depth`); larger = nearer |
| `temporal_band` (ART field, `pixel-rules.md`) | `Some(b)` where `b` is the band stored for `SurfaceAnchor { instance, part, texel }` in `previous.temporal.band_map`, or `None` when there is no previous frame or no entry |

`surface_metric_q` is the rest-pose metric of the winner, so the dither and pattern phase of a surface point does not depend on the pose, on the
camera or on the zoom (ADR-0415, amended by ADR-0422). Dither thresholds and pattern samples read `surface_metric_q` and nothing else: the
texel anchor of `rasterization.md` section 4.4 keys the temporal band memory only, and no screen coordinate, camera value or anchor enters a
threshold (AC-ART-019.4, TEST-ART-043). Bands are never derived from Rec. 709 luminance: the band scalar is ART's encoded shading value
(ADR-0424).

The shading value that ART computes from these inputs is a fixed-point value of the widths ART states (ADR-0016, ADR-0426: linear-light shading
in fixed point, lookup tables generated once from `f64` reference definitions in ART). REN supplies integers only.

### 3.3 Calling ART

Before the quantization boundary (S0, once per request), REN converts each resolved material's pattern to its lattice form, once per
pattern and density (ADR-0428, decision 2). The table is indexed like `RenderInputs.materials`:

```
lattices[i] = if materials[i].pattern is Some(p): pattern_lattice(p, ppm)?  else None     // f64 allowed; i = material index - 1
```

For each pixel (S7), with `i` the winner's material index minus one:

```
sample = if lattices[i] is Some(lat): sample_pattern(&lat, surface_metric_q)?  else PatternSample { delta: 0 }
art_px = shade_pixel(art, &gathered.shading, input, material, sample)?
```

`sample_pattern` takes the integer `surface_metric_q` of section 3.2 and reads no `f64` (ADR-0428, decision 3). `pattern_lattice` is not
called per pixel.

`gathered.shading` is the `ShadingConstants` value (ART `art-direction/model.md`, `type:ShadingConstants`: `ambient_q15` and `light_q14`) that S0 derived
once per render with `shading_constants(&art.shading, &art.light)`, before the quantization boundary (`pipeline.md` section 3 step 9). S7 only
passes it on: it does not round the ambient or the light direction, validation of the art direction does not either, and no `f64` field of the
art direction is read after the boundary (ADR-0016).

`shade_pixel` returns `ArtPixel { index, band, dithered, outlined = false }`. An error from ART is `err:render.nonfinite` when it is
`NonFiniteInput`, and otherwise propagates as the render error of the ART variant (`err:material.*`, `err:artdir.*`). Either way the
stage aborts with no partial output (`pipeline.md` section 8).

## 4. Hysteresis and atmosphere are ART rules

- The band hysteresis (keep the previous band while the shading value is within `HYSTERESIS_HALF_WIDTH` of the threshold between
  adjacent bands, the half-width stated by ART in its fixed-point units) is ART's rule, applied inside `shade_pixel` when `temporal_band` is
  `Some` (request to ART). REN supplies the input only.
- Atmospheric perspective levels (`atmosphere_level`) and the haze ramp index are ART's rule, applied inside `shade_pixel` from
  `ShadeInput.view_distance_q` (section 3.2, units of `1/256` metre). REN supplies the distance and the render haze: `shade_pixel` reads
  `art.atmosphere`, and S7 passes the art direction whose `atmosphere` is the render haze of `pipeline.md` section 3 step 4 (the band
  haze of a `One` selection, the scene default for `All`, the art direction's own value for an asset).
- The distance is measured from the target plane of the snapped camera target. It is a property of the surface and the target, not of
  other objects in the view (AC-REN-034.2).

## 5. S8 hand-off to the outline pass

The outline pass of ART (`pixel-rules.md`, "Outline pass") reads only the `OutlineSample` of each covered pixel: `covered`, the material
family, the asset, the depth and the outline colour. REN builds one `OutlineSample` per pixel from the G-buffer (`covered`, `material`,
`object`, `depth`) and the `ShadingBuffer` of S7, and calls `outline_pass` once per band step over the band window (`band-steps.md` section 2);
it does not build a `ShadeInput` per pixel for the outline pass. The call and its inputs are specified in `output-outlines-transparency.md` section 3.

## 6. ShadingBuffer

### type:ShadingBuffer

- **Owner:** REN

```rust
/// Per-pixel result of S7 and S8, row-major. Written only by S12 into RenderOutput.
pub struct ShadingBuffer {
    pub width: u32,
    pub height: u32,
    pub band: Arc<[u8]>,         // ArtPixel.band, 0 where uncovered
    pub index: Arc<[u8]>,        // ArtPixel.index as a palette index, 0 where absent (see flags)
    pub flags: Arc<[u8]>,        // bit 0 covered, bit 1 index present, bit 2 dithered, bit 3 outlined
    pub fragments: Arc<[u8]>,    // visible fragments kept at this pixel (output-outlines-transparency.md section 4), 0..=8
}
```

Four bytes per pixel (`pipeline.md` section 12). The `ArtPixel` fields are stored as they are returned by ART, so the inspection
of a pixel reports what the shading rule computed: its band, its palette index, whether it was dithered or outlined. The shading value
itself is not stored; it is an intermediate of ART.

## 7. Requirements

### REQ-REN-030 — Key light input

- **Statement:** The shadow pass SHALL take its direction only from `ArtDirection.light.to_light` and SHALL refuse a direction that is not
  unit length within `1e-9` or that has `y <= 0`, with `err:render.invalid_light_direction`.
- **Priority:** must

#### AC-REN-030.1 — Unit direction is accepted, other directions refused

- **Criterion:** `validate_key_light` accepts every `to_light` of a seeded set of 10 000 unit vectors with `y > 0` (`Seed(30)`), and refuses
  with `err:render.invalid_light_direction` every vector whose length differs from 1 by more than `1e-9`, every vector with `y <= 0`, and
  the zero vector.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, unit_vector_y_positive, holds(render.validate_key_light(V) == Ok()))
    & all(V, vec3,
        holds(f64.abs(vec3.length(V) - 1.0) > 1.0e-9 or y(V) =< 0.0 or V == vec3(0.0, 0.0, 0.0))
        => holds(render.validate_key_light(V) == Err("render.invalid_light_direction"))).
evidence := [sampled(gen.UnitVectorYPositive, 10000, "30"), universal].
```

#### AC-REN-030.2 — Basis is orthonormal

- **Criterion:** For the same 10 000 unit directions, `LightBasis` satisfies `|right| = |up| = 1` within `1e-12`, `dot(right, up) = 0` within
  `1e-12`, and `dot(right, l) = dot(up, l) = 0` within `1e-12`.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(V, unit_vector_y_positive,
        holds(f64.abs(vec3.length(right(light.basis(V))) - 1.0) =< 1.0e-12
              and f64.abs(vec3.length(up(light.basis(V))) - 1.0) =< 1.0e-12
              and f64.abs(vec3.dot(right(light.basis(V)), up(light.basis(V)))) =< 1.0e-12
              and f64.abs(vec3.dot(right(light.basis(V)), V)) =< 1.0e-12
              and f64.abs(vec3.dot(up(light.basis(V)), V)) =< 1.0e-12)).
evidence := sampled(gen.UnitVectorYPositive, 10000, "30").
```

### REQ-REN-031 — Shadow maps for the key light

- **Statement:** When `RenderRequest.shadows` is true, S6 SHALL produce one shadow map of the key light, and lookup SHALL follow section 2.4 with exact
  integer comparison.
- **Priority:** must

#### AC-REN-031.1 — Self-shadowing of a closed box

- **Criterion:** For the reference scene `ref-scene-cube-shadow` (`testing.md` section 3), the top face has `in_shadow = false` and the bottom
  face has `in_shadow = true` for every covered texel of the view.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-cube-shadow")].
do := [render_view(scene)].
golden := expected_shadow_flags_top_and_bottom().
tolerance := exact.
expect := [top_face_in_shadow_every_covered_texel == false, bottom_face_in_shadow_every_covered_texel == true].
```

#### AC-REN-031.2 — Grid limit

- **Criterion:** A casting geometry whose light extent requires `W_s = 4097` returns `err:render.limit_exceeded` with `limit = "shadow_map"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.validate_shadow_extent(4097) == Err("render.limit_exceeded")
                  and render.error_limit(render.validate_shadow_extent(4097)) == "shadow_map").
evidence := concrete.
```

#### AC-REN-031.3 — Empty casting geometry

- **Criterion:** A render of a scene with no triangles and `shadows = true` returns a `ShadowMap` of width 0 and height 0, and every lookup
  returns `in_shadow = false`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.shadow_map_width(render.render(render.scene_without_triangles(), render.shadows(true))) == 0
                  and render.shadow_map_height(render.render(render.scene_without_triangles(), render.shadows(true))) == 0)
    & all(L, shadow_lookup,
        holds(render.in_shadow(L, render.render(render.scene_without_triangles(), render.shadows(true))) == false)).
evidence := [concrete, exhaustive].
```

#### AC-REN-031.4 — Off-view caster shades an on-view receiver

- **Criterion:** For a scene of a tall post outside the view slab and a ground plane inside the view, with a key light direction chosen by the
  test so that the post's shadow crosses the plane inside the view, at least one covered receiver has `in_shadow = true`, and for every surface point
  covered in both this render and a render whose view also contains the post, `in_shadow` is equal in the two renders (exact). The two renders
  have equal `ShadowMap` values (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.any(render.covered_receiver_shadow_flags(render.render(render.post_outside_slab_scene(), render.shadows(true))), Same(true)))
    & all(P, surface_point_covered_in_both,
        holds(render.in_shadow(P, render.render(render.post_outside_slab_scene(), render.shadows(true)))
              == render.in_shadow(P, render.render(render.post_and_ground_view(), render.shadows(true)))))
    & holds(render.shadow_map(render.post_outside_slab_scene()) == render.shadow_map(render.post_and_ground_view())).
evidence := [concrete, exhaustive, concrete].
```

### REQ-REN-032 — Lookups outside the grid are lit

- **Statement:** A receiver whose light coordinates fall outside the shadow grid SHALL have `in_shadow = false`.
- **Priority:** must

#### AC-REN-032.1 — Outside is lit

- **Criterion:** For `ref-scene-cube-shadow` with a view of 96 by 96 pixels whose covered pixels include receivers beyond the shadow grid, every
  covered receiver whose texel `(tx, ty)` lies outside the grid has `in_shadow = false`, and at least one such receiver exists (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, covered_receiver_of_96x96_view,
        holds(\+ render.receiver_texel_in_grid(R)) => holds(render.in_shadow_of_receiver(R) == false))
    & holds(array.any(render.covered_receiver_outside_grid_flags(render.render(render.scene("ref-scene-cube-shadow"), render.view(96, 96))), Same(true))).
evidence := [exhaustive, concrete].
```

### REQ-REN-033 — ShadeInput is built from the G-buffer and passed to ART once

- **Statement:** S7 SHALL call `shade_pixel` exactly once for each covered opaque pixel, with the `ShadeInput` of section 3.2, and SHALL store
  the returned `ArtPixel` without change.
- **Priority:** must

#### AC-REN-033.1 — One call per covered pixel

- **Criterion:** For `ref-scene-basic`, the counter of `shade_pixel` calls equals the number of covered pixels of the G-buffer (exact), and
  `ShadingBuffer.band`, `index` and `flags` equal the `ArtPixel` values returned for those pixels.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.shade_pixel_calls(render.render(render.scene("ref-scene-basic"))) == render.covered_pixel_count(render.gbuffer(render.scene("ref-scene-basic"))))
    & all(P, covered_pixel_of_basic,
        holds(render.shading_band(P) == band(art.pixel(P)) and render.shading_index(P) == index(art.pixel(P)) and render.shading_flags(P) == flags(art.pixel(P)))).
evidence := [concrete, exhaustive].
```

#### AC-REN-033.4 — Shading constants are derived once, before the boundary

- **Criterion:** For `ref-scene-basic`, the counter of `shading_constants` calls is exactly `1` per render, the call precedes the first S3 quantization
  (stage-entry order of the test harness), every `shade_pixel` call receives the same `ShadingConstants` value, and its `ambient_q15` equals
  `round_half_even(ambient * 32768)` and its `light_q14` equals `round_half_even(to_light * 16384)` per component (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.call_count(render.render(render.scene("ref-scene-basic")), "shading_constants") == 1)
    & holds(render.first_call_index(render.render(render.scene("ref-scene-basic")), "shading_constants") < render.first_entry_index(render.render(render.scene("ref-scene-basic")), "S3"))
    & all(C, shade_pixel_call_of_basic,
        holds(render.constants_of_call(C) == render.shading_constants_value(render.render(render.scene("ref-scene-basic")))))
    & all(K, shading_constants_value,
        holds(f64.of_int(render.ambient_q15(K)) == f64.round_half_even(render.ambient(K) * 32768.0)
              and f64.of_int(x(render.light_q14(K))) == f64.round_half_even(x(render.to_light(K)) * 16384.0)
              and f64.of_int(y(render.light_q14(K))) == f64.round_half_even(y(render.to_light(K)) * 16384.0)
              and f64.of_int(z(render.light_q14(K))) == f64.round_half_even(z(render.to_light(K)) * 16384.0))).
evidence := [concrete, concrete, exhaustive, universal].
```

#### AC-REN-033.2 — Hysteresis holds the previous band inside the half-width

- **Criterion:** With `temporal_band = Some(1)` and thresholds `(T1, T2, T3)` of ART's fixed-point `ShadingBands` (`T2` the threshold between bands 1
  and 2), for every shading value `s` with `T2 <= s < T2 + H` (the window where ART's integer hysteresis, `pixel.hysteresis` of `rendering/art-direction/pixel-rules.md`,
  keeps the previous band; `H = pixel.hysteresis_q16() = 1311` is its half-width, so the window holds `H` values), the returned band is `1`, and for every
  `s` with `T2 + H <= s < T3` the band is `2` (at `s >= T3` the base band is 3 and ART takes it at once). The count of checked values is `H` plus the values on each side (exact).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, i32,
        (holds(0 =< S and S =< 65535 and array.get(thresholds(shading(art_direction.initial())), 1) =< S
               and S < array.get(thresholds(shading(art_direction.initial())), 1) + pixel.hysteresis_q16())
         => holds(pixel.hysteresis(S, thresholds(shading(art_direction.initial())), Some(1)) == 1))
        & (holds(0 =< S and S =< 65535 and array.get(thresholds(shading(art_direction.initial())), 1) + pixel.hysteresis_q16() =< S
                 and S < array.get(thresholds(shading(art_direction.initial())), 2))
           => holds(pixel.hysteresis(S, thresholds(shading(art_direction.initial())), Some(1)) == 2))).
evidence := exhaustive.
```

#### AC-REN-033.3 — Surface metric is the texel centre

- **Criterion:** For each covered pixel of `ref-scene-dither-ramp`, `surface_metric_q >> 8` equals the rest-pose texel index on each axis
  (100% of pixels, exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, covered_pixel_of_dither_ramp,
        holds(int.asr(x(render.surface_metric_q(P)), 8) == x(render.rest_pose_texel_index(P))
              and int.asr(y(render.surface_metric_q(P)), 8) == y(render.rest_pose_texel_index(P)))).
evidence := exhaustive.
```

### REQ-REN-034 — Atmospheric distance is pixel-local

- **Statement:** The view distance supplied to ART as `ShadeInput.view_distance_q` SHALL be `round_half_even((target_depth_q - D) / 256)` of
  the pixel's own surface (section 3.2), so that the haze of a surface does not depend on any other object of the view.
- **Priority:** must

#### AC-REN-034.1 — Distance is consistent with ART's levels

- **Criterion:** With `near_m = 10`, `far_m = 20`, `levels = 4`, a pixel whose distance is `12.5` m (`view_distance_q = 3200`) reaches atmosphere
  level `1` and one whose distance is `20.0` m (`view_distance_q = 5120`) reaches level `4` in `shade_pixel` (both computed by ART's
  `atmosphere_level` on the integer `view_distance_q`, exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(render.shade_pixel_atmosphere_level(3200, 10.0, 20.0, 4) == 1)
    & holds(render.shade_pixel_atmosphere_level(5120, 10.0, 20.0, 4) == 4)
    & holds(pixel.atmosphere_level(3200, pixel.atmosphere_q(10.0), pixel.atmosphere_q(20.0), 4) == 1)
    & holds(pixel.atmosphere_level(5120, pixel.atmosphere_q(10.0), pixel.atmosphere_q(20.0), 4) == 4).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-REN-034.2 — Static surface keeps its haze when another object moves

- **Criterion:** For `ref-scene-outline` rendered with `shadows = false`, moving the nearer object by 3 metres along `+X` leaves the
  `ShadingBuffer` values of every pixel of the farther object unchanged (equality of the values over that object's pixels, exact). With
  shadows on, the same comparison is not made, because the nearer object may cast onto the farther one.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [scene("ref-scene-outline"), shadows(false)].
do := [move_nearer_object(3.0, "+X"), compare_shading_buffer_of_farther_object()].
golden := shading_buffer_before_move_of_farther_object().
tolerance := exact.
expect := [farther_object_shading_values_unchanged == true].
```

## 8. Invariants

#### INV-REN-030 — Shadow visibility is binary

- **Statement:** `in_shadow` is `true` or `false` for every lookup; the canonical renderer has no partial shadow.
- **Verification:** property

```formal
statement := all(L, shadow_lookup, holds(render.in_shadow_lookup(L) == true or render.in_shadow_lookup(L) == false)).
evidence := universal.
```

#### INV-REN-031 — Shading input is complete

- **Statement:** Every `ShadeInput` built by S7 has a `normal` that is the Q14 form of the decoded integer vector of its winner (section 3.2), a
  `surface_metric_q` equal to the winner's metric channel, a `view_distance_q` and a `depth` in the units of section 3.2.
- **Verification:** property

```formal
statement := all(S, shade_input_built_by_s7, holds(shade.normal(S) == q14_form_of_decoded_winner_vector(S))
        & holds(shade.surface_metric_q(S) == winner_metric_channel(S))
        & holds(shade.view_distance_q(S) == view_distance_units_of_3_2(S))
        & holds(shade.depth(S) == depth_units_of_3_2(S))).
evidence := universal.
```

## 9. Edge cases

- A casting geometry whose key light is parallel to a face (`N . L = 0`) gives the ambient value; no error.
- `shadows = false` gives `in_shadow = false` for every pixel.
- A receiver that unprojects outside the shadow grid is lit (section 2.4).
- Two surfaces at the same depth on the view give the same `view_distance_q`; the tie of the view is decided by the winner rule, not by the
  distance.

## 10. Resource constraints

- Shadow map memory: `4 * W_s * H_s` bytes, at most `4096^2 * 4 = 64 MiB`, one map per request. The byte plan of `pipeline.md` section 12 counts
  the bound `SH = 64 MiB` when `shadows` is true, before S1 allocates.
- The shadow rasterisation costs one rasteriser pass over the casting geometry.

## 11. Platform notes

- Light-basis construction and the coefficients of the receiver map are computed in `f64` with `sqrt` and correctly rounded `+ - * /` only
  (contracts.md section 10), before the quantization boundary. Everything from S4 on, including the shadow lookup, is exact integer
  arithmetic (ADR-0016, ADR-0425).
- The GPU preview of shadows is specified in `gpu-capabilities.md` (feature C, exact class: 0 differing visibility values on every reference
  scene, with no tolerance).

## 12. References

- ADR-0411 (shadow maps over projected drop shadows), ADR-0417 (ART owns the shading rules; one key light), ADR-0415 and ADR-0422 (surface
  keyed rules and the amendment of the hysteresis owner), ADR-0016 (integer pipeline), ADR-0425 (wide exact integers).
- contracts.md sections 10 and 11.
- `rendering/art-direction/model.md` (`LightConvention`, `AtmosphericPerspective`) and `pixel-rules.md` (`ShadeInput`, `shade_pixel`).
