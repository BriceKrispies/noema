# Eidos catalog: noise, displacement, patterns, materials and rasterization

Owner: SYN. Noise and displacement; pattern generation (ART constructions); material assignment; rasterization. Every
operation has `catalog_version` 1.

## 1. Gradient noise

Noise is improved gradient noise (Perlin, "Improving Noise", ACM Transactions on Graphics 21(3), 2002), with the lattice
hash and octave combination below. Every step is specified exactly, so the output is a pure function of its inputs.

### 1.1 Lattice hash

For a seed `S` (`Seed`) and lattice coordinates `(x, y, z)` as `i64` (negative values reinterpreted as `u64` by two's
complement):

```
h1 = draw_u64(S,        x as u64)
h2 = draw_u64(Seed(h1), y as u64)
h3 = draw_u64(Seed(h2), z as u64)
hash3(S, x, y, z) = h3
```

`draw_u64` is contracts §12. The gradient index is `hash3 & 15`.

### 1.2 Gradients

| `h & 15` | gradient | `h & 15` | gradient |
|---|---|---|---|
| 0 | (1, 1, 0) | 8 | (0, 1, 1) |
| 1 | (−1, 1, 0) | 9 | (0, −1, 1) |
| 2 | (1, −1, 0) | 10 | (0, 1, −1) |
| 3 | (−1, −1, 0) | 11 | (0, −1, −1) |
| 4 | (1, 0, 1) | 12 | (1, 1, 0) |
| 5 | (−1, 0, 1) | 13 | (0, −1, 1) |
| 6 | (1, 0, −1) | 14 | (−1, 1, 0) |
| 7 | (−1, 0, −1) | 15 | (0, −1, −1) |

The dot product of a gradient with a corner offset is computed as `g.x*d.x + g.y*d.y + g.z*d.z` in that order.

### 1.3 Single octave

For point `q = (qx, qy, qz)` (dimensionless) and seed `S`:

```
i = (floor(qx), floor(qy), floor(qz))                  // i64
f = q − floor(q)                                       // each component in [0, 1)
u = fade(f.x), v = fade(f.y), w = fade(f.z)
fade(t) = t*t*t*(t*(t*6 − 15) + 10)                    // evaluated in this order
for dx, dy, dz in {0,1} in the nested order dx (outer), dy, dz (inner):
    g   = GRAD[hash3(S, i.x+dx, i.y+dy, i.z+dz) & 15]
    d   = (f.x − dx, f.y − dy, f.z − dz)
    c[dx][dy][dz] = g · d
lerp(a, b, t) = a + t * (b − a)
nx00 = lerp(c[0][0][0], c[1][0][0], u)
nx01 = lerp(c[0][0][1], c[1][0][1], u)
nx10 = lerp(c[0][1][0], c[1][1][0], u)
nx11 = lerp(c[0][1][1], c[1][1][1], u)
ny0  = lerp(nx00, nx10, v)
ny1  = lerp(nx01, nx11, v)
n    = lerp(ny0, ny1, w)
```

`n` lies in `[−1, 1]` up to rounding; it is clamped to `[−1, 1]`.

### 1.4 Operation

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `noise_gradient` | `(point: Vec3<Length>, scale: Length, octaves: Int = 1, lacunarity: Real = 2.0, gain: Real = 0.5, stream: Str) -> Real` | `octaves` 1, `lacunarity` 2.0, `gain` 0.5 | N | Let `S_o = Seed(draw_u64(s, o))` for octave `o`, with `s` the stream seed of `stream` (`semantics/seeds-and-keys.md` §2.2). Let `q = point / scale` (componentwise). For `o` in `0..octaves`: `f = lacunarity^o`, `a = gain^o` (computed by repeated multiplication from 1.0), `sum += a * octave(q * f, S_o)`, `weight += a`. Result: `sum / weight`, clamped to `[−1, 1]`. The seed index space is `0..octaves`. With `lacunarity <= 4` and `octaves <= 8` the largest factor is `4^7 = 16384`, so `f` and `a` never overflow (`ADR-0252` fixes the gradient noise; the lacunarity bound is this row's). | `invalid_argument` when `scale <= 0` (arg `scale`), `octaves` outside `1..=max_octaves` (arg `octaves`), `lacunarity` outside `[1, 4]` (arg `lacunarity`), `gain` outside `(0, 1]` (arg `gain`), or a bad `stream`; `arithmetic` with reason `non_finite` when `q` is not finite, and reason `coordinate_range` when a component of `q * f` has absolute value above `2^53` (the lattice coordinates are then not exact `i64` values) |

Fuel: `2 + 24 · octaves` (`semantics/limits-and-fuel.md` §3, class N).


```noema noise.gradient
def noise.hash3 :: seed -> i64 -> i64 -> i64 -> u64.
noise.hash3(S, X, Y, Z) :=
    H1 is draw_u64(S, i64.as_u64(X)),
    H2 is draw_u64(Seed(H1), i64.as_u64(Y)),
    draw_u64(Seed(H2), i64.as_u64(Z)).

def noise.grad :: u64 -> vec3.
noise.grad(K) := array.get([vec3(1, 1, 0), vec3(-1, 1, 0), vec3(1, -1, 0), vec3(-1, -1, 0),
                            vec3(1, 0, 1), vec3(-1, 0, 1), vec3(1, 0, -1), vec3(-1, 0, -1),
                            vec3(0, 1, 1), vec3(0, -1, 1), vec3(0, 1, -1), vec3(0, -1, -1),
                            vec3(1, 1, 0), vec3(0, -1, 1), vec3(-1, 1, 0), vec3(0, -1, -1)], K /\ 15).

def noise.fade :: f64 -> f64.
noise.fade(T) := T * T * T * (T * (T * 6.0 - 15.0) + 10.0).

def noise.lerp :: f64 -> f64 -> f64 -> f64.
noise.lerp(A, B, T) := A + T * (B - A).

def noise.corner :: seed -> i64 -> i64 -> i64 -> f64 -> f64 -> f64 -> i64 -> i64 -> i64 -> f64.
noise.corner(S, IX, IY, IZ, FX, FY, FZ, DX, DY, DZ) :=
    G is noise.grad(noise.hash3(S, IX + DX, IY + DY, IZ + DZ)),
    vec3.x(G) * (FX - f64.of_i64(DX)) + vec3.y(G) * (FY - f64.of_i64(DY)) + vec3.z(G) * (FZ - f64.of_i64(DZ)).

def noise.octave :: vec3 -> seed -> f64.
noise.octave(Q, S) :=
    IX is f64.to_i64(f64.floor(vec3.x(Q))), IY is f64.to_i64(f64.floor(vec3.y(Q))), IZ is f64.to_i64(f64.floor(vec3.z(Q))),
    FX is vec3.x(Q) - f64.floor(vec3.x(Q)), FY is vec3.y(Q) - f64.floor(vec3.y(Q)), FZ is vec3.z(Q) - f64.floor(vec3.z(Q)),
    U is noise.fade(FX), V is noise.fade(FY), W is noise.fade(FZ),
    C000 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 0, 0, 0), C001 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 0, 0, 1),
    C010 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 0, 1, 0), C011 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 0, 1, 1),
    C100 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 1, 0, 0), C101 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 1, 0, 1),
    C110 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 1, 1, 0), C111 is noise.corner(S, IX, IY, IZ, FX, FY, FZ, 1, 1, 1),
    NX00 is noise.lerp(C000, C100, U), NX01 is noise.lerp(C001, C101, U),
    NX10 is noise.lerp(C010, C110, U), NX11 is noise.lerp(C011, C111, U),
    NY0 is noise.lerp(NX00, NX10, V), NY1 is noise.lerp(NX01, NX11, V),
    f64.clamp(noise.lerp(NY0, NY1, W), -1.0, 1.0).

def noise.accumulate :: vec3 -> seed -> f64 -> f64 -> u64 -> u64 -> f64 -> f64 -> f64 -> f64 -> f64.
noise.accumulate(Q, S, Lac, Gain, O, Octaves, F, A, Sum, Weight) :=
    (O == Octaves
        -> f64.clamp(Sum / Weight, -1.0, 1.0)
        ; noise.accumulate(Q, S, Lac, Gain, O + 1, Octaves, F * Lac, A * Gain,
              Sum + A * noise.octave(vec3.scale(Q, F), Seed(draw_u64(S, O))), Weight + A)).

def noise.gradient :: vec3 -> f64 -> u64 -> f64 -> f64 -> seed -> f64.
noise.gradient(Point, Scale, Octaves, Lacunarity, Gain, Stream) :=
    noise.accumulate(vec3.div(Point, Scale), Stream, Lacunarity, Gain, 0, Octaves, 1.0, 1.0, 0.0, 0.0).
```

The block restates sections 1.1 to 1.4. `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2, in the grouping written (`+`, `-`, `*` and `/` are left-associative, `fade` is `((t*t)*t) * ((t*(t*6 - 15)) + 10)` and the dot product is `((gx*dx) + (gy*dy)) + (gz*dz)`), and with no reciprocal substitution. The domain is the one the operation row states: `scale > 0`, `octaves` in `1..=max_octaves`, `lacunarity` in `[1, 4]`, `gain` in `(0, 1]`, and every component of `q * f` finite with absolute value at most `2^53`, so that `f64.to_i64(f64.floor(_))` is exact. `f64.floor` is the largest integer value not above its argument, `i64.as_u64` is the two's complement reinterpretation of section 1.1, `K /\ 15` is the bitwise and, `array.get` indexes from 0, and `Seed(h)` is the seed whose value is `h`. `noise.accumulate` carries the running `f`, `a`, `sum` and `weight` of the operation row: `f` and `a` are the repeated products from `1.0`, so `f_o` is the left-to-right product `((1.0 * lacunarity) * lacunarity) ...` with `o` factors. The seed of octave `o` is `Seed(draw_u64(s, o))` for the stream seed `s`.

## 2. Displacement

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `displace` | `(mesh: Mesh3, scale: Length, amplitude: Length, octaves: Int = 1, stream: Str) -> Mesh3` | `octaves` 1 | D | Each vertex `p` moves to `p + n_p · amplitude · noise(p)`, where `noise(p) = noise_gradient(point: p, scale, octaves, 2.0, 0.5, stream)` and `n_p` is the unit vertex normal. The vertex normal is the normalized sum, in triangle index order, of the cross products `(b − a) × (c − a)` of the triangles that use the vertex (area weighted). Triangles and winding are unchanged. | `degenerate_geometry` when a vertex has no incident triangle or a zero normal sum; `invalid_argument` for `scale <= 0`, a bad `octaves`, or a bad `stream` |

Fuel: `1 + ceil(V_in · (2 + 24 · octaves) / 32)` (class D).

## 3. Pattern generation

Pattern values are the ART `Pattern` type, constructed by ART's constructors (`rendering/art-direction/materials-patterns.md`).
SYN supplies the parameters, and ART validates them against its parameter ranges. Each constructor below maps one-to-one onto an
ART `PatternKind` variant.

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `pattern_stripes` | `(axis: Str, period: Length, duty: Real) -> Pattern` | none | S | `PatternKind::Stripes`. `axis` is `"u"` or `"v"`, mapped to `StripeAxis::U` or `StripeAxis::V`; `period` is `period_m`, `duty` is `duty`. | `invalid_argument` for an unknown `axis`, or the reason ART reports for an out-of-range parameter (arg `period` or `duty`) |
| `pattern_spots` | `(cell: Length, radius_min: Length, radius_max: Length, probability: Real) -> Pattern` | none | S | `PatternKind::Spots` with `cell_m`, `radius_min_m`, `radius_max_m`, `probability`. | as `pattern_stripes`, for the matching arguments |
| `pattern_scales` | `(row_height: Length, cell_width: Length, edge: Length) -> Pattern` | none | S | `PatternKind::Scales` with `row_height_m`, `cell_width_m`, `edge_m`. | as `pattern_stripes` |
| `pattern_bark` | `(streak_period: Length, threshold: Real) -> Pattern` | none | S | `PatternKind::Bark` with `streak_period_m` and `threshold`. | as `pattern_stripes` |
| `pattern_foliage` | `(cell: Length, probability: Real, radius_fraction: Real) -> Pattern` | none | S | `PatternKind::FoliageClusters` with `cell_m`, `probability`, `radius_fraction`. | as `pattern_stripes` |

## 4. Material assignment

### 4.1 material

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `material` | `(part: Part, name: Str) -> Part` | none | P | Sets `part.material` to `Some(name)`, or to `None` when `name` is `""`. | `invalid_argument` when a non-empty `name` is not 1 to 64 bytes of `[a-z0-9._-]` (arg `name`, reason `bad_material_name`) |

### 4.2 Library references are not checked by evaluation

The material name is a reference into the project library (ART). Evaluation is pure and does not read the library, so an unknown
name does not fail generation. The export layer reports unresolved material references as diagnostics (`export/`). This keeps every
generator output a pure function of its inputs. **Decision:** ADR-0255.

## 5. Rasterization

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `rasterize` | `(part: Part, width: Int, height: Int, projection: Str = "dimetric-2-1") -> Raster<Rgba>` | `projection` `"dimetric-2-1"` | R | Renders the part with the canonical renderer (`rendering/`, REN) in the request's art direction, with the projection preset named `projection` (ART `ProjectionPresetKey`), into a `width × height` RGBA raster of straight alpha, through the `RasterizeProvider` argument of `evaluate` (`semantics/evaluation.md` §1; ADR-0262, ADR-0270). The output is the integer canonical pipeline of ADR-0016 and is bit-identical everywhere (contracts §13). The camera is specified in §5.1. | `invalid_argument` for `width` or `height` below 1, an unknown `projection`, a `Raster` body (reason `raster_body_unsupported`), or no provider (reason `no_rasterizer`); `limit_exceeded` when `width · height > max_raster_pixels` (checked in `u64`, before allocation); `degenerate_geometry` with reason `empty_body` for an `Empty` body; `invalid_argument` with reason `no_art_direction` when the request has no art direction |

**Renderer.** The `RasterizeProvider` that `rasterize` calls is implemented by `eidovra-synth-render` (ADR-0262, ADR-0270). That
implementation calls the REN canonical render entry point (`rendering/pipeline.md`) for one part, with the named projection preset
and the request's art direction, and returns the RGBA raster it produces. `rasterize` calls no other renderer, and no GPU code runs
inside evaluation (contracts §13). `provider.revision()` is the revision of that canonical renderer, and it enters the node key as
`external_revision` (`semantics/evaluation.md` §4.2). A run without a provider uses `NoRasterizer` and refuses the node (above).

### 5.1 Camera

Let `B` be the axis-aligned bounds of the part body's points after the part's transform (`Aabb3::transformed`, GEO), and
`c = (B.lo + B.hi) / 2` componentwise. Let `M_P` be the 2×3 matrix of the projection preset named by `projection`, in unit-density
orthographic axes, as defined by REN (`rendering/`, the preset table); it is REN's value and is not restated here. Let `ppm` be
`art.pixels_per_metre` (ART, `rendering/art-direction/model.md`). The raster position of a world point `p` is

```
r(p) = (W / 2, H / 2) + ppm · M_P · (p − c)          // all operations in f64, correctly rounded
```

The origin is the centre of the raster. The density is `ppm`, not a fit to the bounds: the camera centres the part and keeps the
art direction's density. A pixel `(x, y)` has centre `(x + 0.5, y + 0.5)`; coverage and depth follow REN's canonical sampling
rule (`rendering/pipeline.md`), with the rounding rule of contracts §10.7. Parts that fall outside the raster are clipped, which
is not an error. The fixed-density camera is decided in ADR-0262. SYN computes `camera_centre` and `pixels_per_metre` of `RasterizeRequest` (`semantics/evaluation.md` §1) from this rule before calling the provider; the provider receives no other camera input.

The art direction enters a run key only by the rule of `EvalEnvironment.art_hash` in `synthesis/procedural/model.md` (a rasterize or palette node is demanded)
(`semantics/evaluation.md` §4.2).

## 6. Requirements and tests

REQ-SYN-019 (the noise function), REQ-SYN-029 and REQ-SYN-030 in `requirements-runtime.md`. Golden and exactness tests: `tests.md` §4 and §5.
