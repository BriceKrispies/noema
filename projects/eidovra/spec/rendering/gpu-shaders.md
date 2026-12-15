# GPU renderer: WGSL shader inventory

Every shader is built-in, compiled from a file in `eidovra-gpu/shaders/`, and fixed at build time (`gpu-architecture.md` section 11). This file lists
each shader's entry points, bindings, inputs, outputs and exactness class (`gpu-capabilities.md` section 2). There are five shaders (ADR-0419).
The shaders are the second printer of the integer stages of `rasterization.md`, `lighting-shadows.md` and `output-outlines-transparency.md`
over the same Noema definitions (ADR-0015): the arithmetic that decides a value is the arithmetic of the canonical renderer, written in WGSL
integers (ADR-0016).

Conventions:

- Frame uniforms are bind group 0, binding 0. Per-pass resources are bind group 1. A pass uses at most 8 sampled textures, a limit of this specification that every backend meets.
- Colour targets are `rgba8unorm` with encoded values (`contracts.md` section 11) where a colour is stored. Identifier, band, depth and normal
  targets are `r32uint` integer targets, which the WebGPU and native backends render to (`gpu-architecture.md` section 12).
- **Integer only.** No shader uses `f32` for a value that the canonical renderer decides. Shaders use `u32` and `i32`; a 64-bit quantity is
  a pair of 32-bit words under the wide-integer rules of ADR-0425. No shader uses 16-bit floats or `f64`. A floating-point value in a shader is
  allowed only for the display conversion of the presented image (the last step, after every decision).
- Each shader is one WGSL file. Storage buffers and compute are used only by the winner passes of `raster_gbuffer.wgsl` and
  `shadow_depth.wgsl` (section 3), on hosts that have them (ADR-0429, which supersedes the clause of ADR-0416 that excluded them for the winner).
  No other shader uses storage buffers or compute.

## 1. Shader table

| Shader | Pass (`gpu-architecture.md` section 3) | Entry points | Exactness class |
|---|---|---|---|
| `fullscreen.wgsl` | G7 (shared vertex) | `vs_fullscreen` | not a feature; no output of its own |
| `raster_gbuffer.wgsl` | G1 (three dispatches) | `cs_depth_max`, `cs_ordinal_min`, `cs_resolve` | exact (geometry, features A and I), see section 3 |
| `shadow_depth.wgsl` | G2 | `cs_shadow_depth_max` | exact (shadows, feature C), see section 4 |
| `shade_bands.wgsl` | G3 | `fs_shade` | exact (base shading band, feature B) |
| `composite_present.wgsl` | G6, G7 | `fs_composite` | exact (palette lookup and composition, feature G; canonical presentation) |

## 2. `fullscreen.wgsl`

- **Entry:** `vs_fullscreen(@builtin(vertex_index) i: u32) -> VsOut`. Emits one triangle covering the viewport: positions `(-1,-1), (3,-1), (-1,3)`.
- **Outputs:** `@builtin(position)`, `uv: vec2<f32>` for the presentation sampler only.
- **Used by:** G7. The presentation of the final colour is the last step after every decision (`gpu-architecture.md` section 12).

## 3. `raster_gbuffer.wgsl`

The inputs are the integer records of `rasterization.md` section 1.4, uploaded by the core as storage buffers. No float value is read.

- **Uniforms (group 0, binding 0):** `FrameUniform { view_size: vec2<u32>, primitive_count: u32 }`.
- **Bindings (group 1, read-only storage unless marked):**
  - binding 0: `vertices`, `RasterVertex` records of `PartVertices` (28 bytes): `x: i32`, `y: i32` (1/256 pixel, relative to the view origin), `dc: u32`
    (base depth code), `normal: u32` (two `i16`), `uv: u32` (two `u16`), `metric: [i32; 2]`.
  - binding 1: `primitives`, `Primitive` records of `PrimitiveTable` (24 bytes): `v0, v1, v2: u32` (indices into `vertices`), `part_material: u32`
    (`part` in the low 16 bits, `material` in the high 16 bits), `instance: u32`, `nu_nv: u32` (`nu` low, `nv` high). The record index is the
    primitive ordinal.
  - binding 2: `instances`, `InstanceOffset` records of `Instances` (24 bytes): `x, y, d, lx, ly, ld: i32`. The record index is the instance index.
  - binding 3: `winner_depth`, read-write `atomic<u32>` per pixel, cleared to `0` (`NO_DEPTH`).
  - binding 4: `winner_ordinal`, read-write `atomic<u32>` per pixel, cleared to `0xFFFFFFFF`.
- **Vertex of a primitive.** For primitive `p` and each of its vertices `v`, with `o = instances[p.instance]`: `X = v.x + o.x`, `Y = v.y + o.y`,
  `D = (v.dc ^ 0x8000_0000) as i32 + o.d`, and the depth code is `D + 2^31` (`rasterization.md` sections 1.2 and 1.4). The normal and uv codes
  and `metric` are read from `v` unchanged.
- **Exact winner rule.** The coverage predicate and the winner rule of `rasterization.md` sections 2 and 5 decide the pixel. Their evaluation
  uses the wide integer operations of ADR-0425 on the vertex integers. The winner of a pixel is the candidate with the larger depth code `DC`
  (`rasterization.md` section 1.2), and on a tie the candidate that ranks first in the draw-key order `(draw_position desc, part, triangle)`,
  which is the smaller primitive ordinal (`rasterization.md` section 5, ADR-0430).
- **Winner mechanism (ruling R9.4, ADR-0429).** G1 is three compute dispatches over the primitive table, with no fixed-function depth test:
  1. `cs_depth_max`, one invocation per primitive: rasterises the primitive with the canonical top-left coverage rule and, for each covered
     sample, computes the interpolated `DC(S)` of `rasterization.md` section 3 and performs `atomicMax` into `winner_depth`.
  2. `cs_ordinal_min`, one invocation per primitive: repeats the traversal and, for each covered sample whose `DC(S)` equals the value in
     `winner_depth` at its pixel, performs `atomicMin` of the primitive ordinal into `winner_ordinal`.
  3. `cs_resolve`, one invocation per pixel: if `winner_ordinal` is `0xFFFFFFFF` the pixel is uncovered and every target is `0`. Otherwise it reads
     `primitives[winner_ordinal]` and its three vertices with their offsets, and recomputes at the pixel centre, with the exact operations of `rasterization.md` sections 3 and 4:
     the depth code, the normal (integer vector, then the octahedral code of section 4.3), the uv code and the metric. The anchor is
     `(v_texel << 16) | u_texel` with `u_texel = min(max(metric[0] >> 8, 0), nu - 1)` and `v_texel` likewise from `metric[1]` and `nv`
     (`rasterization.md` section 4.4).
  Both reductions are on `u32` and are commutative and associative, so the result is the same for every dispatch order and workgroup size,
  and equals the canonical winner bit for bit. The shading of the winners (ruling R9.4, pass 3) is `cs_resolve` together with the existing
  shading passes G3 and G6, which read the resolved targets exactly as before.
- **Host requirement.** The three passes need compute shaders and `u32` storage-buffer atomics (`gpu-capabilities.md` section 1). A backend that does not report
  `Compute` and `AtomicU32` (ADR-1641) does not compute features A, C and I: the feature modes are `Canonical`, the presentation is degraded (`degraded = true`), and the
  canonical output of the request is shown (`gpu-capabilities.md` section 8). Display-only overlays may use fixed-function pipelines; v1 has none.
- **Outputs:** `cs_resolve` writes seven `r32uint` storage textures, one per G-buffer channel of `rasterization.md` section 4.1:

| Target | Value |
|---|---|
| `gb_depth` | the winner's depth code `DC` (`NO_DEPTH` = 0 where uncovered) |
| `gb_part` | `part` of the primitive |
| `gb_material` | `material` of the primitive |
| `gb_object` | `instance + 1` of the primitive |
| `gb_normal` | the world normal code, two `i16` packed as `(code.x & 0xFFFF) \| (code.y << 16)` |
| `gb_uv` | the uv code, `(v << 16) \| u` with `u` and `v` the two `u16` codes |
| `gb_anchor` | the surface texel anchor of section 3, `(v_texel << 16) \| u_texel` |

```noema gpu.raster_vertex
def gpu.signed_depth :: u32 -> i64.
gpu.signed_depth(Dc) := (Dc xor 2147483648 >= 2147483648 -> (Dc xor 2147483648) - 4294967296 ; Dc xor 2147483648).

def gpu.vertex_xyd :: record -> record -> triple(i64, i64, u64).
gpu.vertex_xyd(V, O) :=
    triple(raster.vx(V) + inst.x(O), raster.vy(V) + inst.y(O), gpu.signed_depth(raster.dc(V)) + inst.d(O) + 2147483648).

def gpu.normal_code_word :: i64 -> i64 -> u64.
gpu.normal_code_word(X, Y) := (X /\ 65535) \/ ((Y /\ 65535) << 16).

def gpu.anchor_word :: i64 -> i64 -> u64 -> u64 -> u64.
gpu.anchor_word(Metric0, Metric1, Nu, Nv) :=
    (int.clamp(int.asr(Metric1, 8), 0, Nv - 1) << 16) \/ int.clamp(int.asr(Metric0, 8), 0, Nu - 1).
```

`gpu.signed_depth` is `(dc ^ 0x8000_0000) as i32`: the exclusive or flips bit 31 and the `i32` reinterpretation subtracts `2^32` from a value that has bit 31 set. `gpu.vertex_xyd` is `(X, Y, depth code)` with the depth code `D + 2^31`, and its domain is `D` in the `i32` range, which the vertex and instance offsets of `rasterization.md` section 1.4 guarantee: a `D` outside it is outside the specification of the block. `gpu.normal_code_word` is `(code.x & 0xFFFF) | (code.y << 16)` with the two `i16` codes taken as two's complement, so the mask keeps the low 16 bits of each code. `gpu.anchor_word` is `(v_texel << 16) | u_texel` with `u_texel = min(max(metric[0] >> 8, 0), nu - 1)`, the shift being `int.asr`, and its domain is `nu >= 1` and `nv >= 1`. The block depends on the block `gpu.integer_ops` of section 5.

- **Normal transform.** The world normal of an instance is computed before the boundary in `f64` (the normal matrix of the instance); the
  shader never transforms a normal. An instance's offset is translation-only and does not change a normal.

## 4. `shadow_depth.wgsl`

- **Uniforms (group 0, binding 0):** `ShadowUniform { width: u32, height: u32 }`, the shadow grid size `W_s`, `H_s` (`lighting-shadows.md` section 2.2).
- **Bindings (group 1, read-only storage unless marked):**
  - binding 0: `light_vertices`, `LightVertex` records of `LightVertices` (12 bytes): `lx: i32`, `ly: i32` (1/256 texel relative to
    `shadow_origin`), `ld: i32` (DEPTH_QUANTUM units, `lighting-shadows.md` section 2.3).
  - binding 1: `casters`, `Caster` records of `CasterTable` (16 bytes): `v0, v1, v2: u32` and `instance: u32`. Every triangle of every instance.
  - binding 2: `instances`, the `Instances` records of section 3 (the light fields `lx, ly, ld` are used).
  - binding 3: `shadow_key`, read-write `atomic<u32>` per texel, cleared to `SHADOW_NO_DEPTH` = `0`.
- **Entry point:** `cs_shadow_depth_max`, one invocation per caster: the light coordinates of each vertex are `lx = light.lx + o.lx`,
  `ly = light.ly + o.ly`, `ld = light.ld + o.ld`. The triangle is rasterised with the canonical coverage rule of `rasterization.md` section 2 on
  the `1/256` grid, without back-face culling; zero-area triangles are skipped. For each covered texel sample, `ld(S)` is interpolated exactly
  (`rasterization.md` section 3) and `SC = ld(S) + 2^31` is combined by `atomicMax` into `shadow_key`. The winner is the larger depth with
  no key tie-break (`rasterization.md` section 8). The output is `r32uint` with the light depth code `SC` (ADR-0432). On a host without compute
  the map is `Canonical` and feature C is degraded (section 3, ADR-0429).
- **Culling:** none (`lighting-shadows.md` section 2.3).

## 5. `shade_bands.wgsl`

The shader computes the base band of ART (`rendering/art-direction/pixel-rules.md`, `shade_value` and "Band quantization") with dither off and no
temporal input, which is the only case the GPU runs (`gpu-capabilities.md` section 2, feature B).

- **Uniforms (group 0, binding 0):** `ShadeUniform` with these fields, in this order, at the byte offsets that the WGSL uniform layout rules give
  (`array<vec4<_>, N>` and `vec3<_>` align to 16, `vec2<_>` to 8, scalars to 4):

| Field | Type | Offset | Size | Content |
|---|---|---|---|---|
| `receiver_map` | `array<vec4<i32>, 6>` | 0 | 96 | the twelve `i64` coefficients `A[r][c]` (`lighting-shadows.md` section 2.1a), row-major, coefficient `k = 4r + c`. Coefficient `k` occupies the two 32-bit words at byte offset `8k` (low word first) of this array, so vector `j` holds coefficients `2j` and `2j + 1` |
| `shadow_origin` | `vec2<i32>` | 96 | 8 | `x0`, `y0` |
| `shadow_size` | `vec2<u32>` | 104 | 8 | `W_s`, `H_s` |
| `bias_q` | `u32` | 112 | 4 | `lighting-shadows.md` section 2.4 |
| `ambient_q15` | `u32` | 116 | 4 | `AMBIENT_Q15` |
| `to_light_q14` | `vec3<i32>` | 128 | 12 | `LIGHT_Q14`; offsets 120 to 127 are padding |
| `cast_zeroes` | `u32` | 140 | 4 | 0 or 1 |
| `shadows` | `u32` | 144 | 4 | 0 or 1 |
| `band_count` | `u32` | 148 | 4 | 2 to 6 |
| `thresholds_q16` | `array<vec4<u32>, 2>` | 160 | 32 | the five `ShadingBands::thresholds` in Q16, then unused entries holding `0xFFFFFFFF`; offsets 152 to 159 are padding |

  The struct size is 192 bytes (the last field ends at 192, a multiple of the struct alignment 16). `ShadowUniform` of section 4 is `{ width: u32 at offset 0, height: u32 at offset 4 }`, 8 bytes.
- **Bindings (group 1):** binding 0: `gb_depth` (`r32uint`), 1: `gb_normal` (`r32uint`, packed code), 2: `gb_part` (`r32uint`), 3: `shadow_key`
  (`r32uint`; a 1 by 1 texture of zeros when `shadows` is 0), 4: `srgb_encode` (`r32uint`, 64 by 65, entry `i` at `(i mod 64, i div 64)`, the
  `SRGB_ENCODE_Q16` table of `SrgbEncodeQ16`). Five integer textures, read through `textureLoad`.
- **Fragment stage:** `fs_shade`. For each pixel with `gb_part != 0`:
  1. The signed depth is `D = (gb_depth ^ 0x8000_0000) as i32`. The receiver light coordinates `sx256, sy256, sd_q` come from the receiver map at
     `Px = 256 x + 128`, `Py = 256 y + 128`, with `Wide<3>` arithmetic and the rounding of `lighting-shadows.md` section 2.1a. Then
     `tx = floor(sx256 / 256) - x0`, `ty = floor(sy256 / 256) - y0`.
  2. The normal `n_S` is the integer vector of scale 32767 (`rasterization.md` section 4.3). Its Q14 form is
     `n_Q14[c] = round_half_even(n_S[c] * 16384 / 32767)`, evaluated as an exact integer division with remainder and round half to even
     (numerator `|n_S * 16384| <= 2^29`, so 32-bit arithmetic suffices). This is the `ShadeInput.normal` of `lighting-shadows.md` section 3.2.
  3. Shadow lookup of `lighting-shadows.md` section 2.4 with `receiver_code = sd_q + 2^31` and `bias_q`: `in_shadow` is `false` when `shadows`
     is 0 or `(tx, ty)` is outside the grid or `shadow_key` is `0`; otherwise `in_shadow = (shadow_key - receiver_code) > bias_q` in `i64`.
  4. `dot = n_Q14 . to_light_q14` (32-bit, each product below `2^29`). `d = 0` when `in_shadow` and `cast_zeroes` is 1, otherwise
     `clamp((dot + 4096) >> 13, 0, 32768)` (ART `shade_value`, Q28 to Q15, round half up).
  5. `s = a + (((32768 - a) * d + 16384) >> 15)` with `a = ambient_q15`, in `[a, 32768]`.
  6. `e = srgb_encode[(s + 4) >> 3]`, the encoded band scalar in Q16 (`pixel-rules.md`, `shade_value`).
  7. `band = number of i in 0 .. band_count - 1 with thresholds_q16[i] <= e`. Uncovered pixels write `0`.
- **Output:** location 0 `r32uint` `band`.

```noema gpu.integer_ops
def int.floor_div :: i64 -> i64 -> i64.
int.floor_div(A, B) := (A >= 0 -> A / B ; 0 - ((0 - A + B - 1) / B)).

def int.asr :: i64 -> u64 -> i64.
int.asr(X, K) := int.floor_div(X, 1 << K).

def int.div_round_half_even :: i64 -> i64 -> i64.
int.div_round_half_even(N, D) :=
    Q is int.floor_div(N, D), R is N - Q * D,
    (2 * R < D -> Q ; 2 * R > D -> Q + 1 ; Q rem 2 == 0 -> Q ; Q + 1).

def int.clamp :: i64 -> i64 -> i64 -> i64.
int.clamp(X, Lo, Hi) := (X < Lo -> Lo ; X > Hi -> Hi ; X).
```

The block fixes the integer operations that the formulas of this file use, for operands of either sign. `int.floor_div` is division rounded toward negative infinity (the `floor(sx256 / 256)` of section 5 step 1, with `sx256` negative for texels left of the origin); it equals the truncating `/` of the term grammar on non-negative operands. `int.asr` is the arithmetic right shift of an `i32` or `i64` (WGSL `>>` on `i32`), which is `int.floor_div(X, 2^K)`: a negative operand keeps its sign, so `(dot + 4096) >> 13` of section 5 is a floor and `metric[0] >> 8` of section 3 is a floor. `int.div_round_half_even` is the quotient of an exact integer division rounded to nearest with ties to the even quotient; for the divisor `32767` of section 5 step 2 no tie occurs, because the divisor is odd. `rem` and `/` are used on non-negative operands only.


```noema gpu.shade_bands
def gpu.n_q14 :: i64 -> i64.
gpu.n_q14(NS) := int.div_round_half_even(NS * 16384, 32767).

def gpu.in_shadow :: u64 -> i64 -> i64 -> u64 -> u64 -> u64 -> u64 -> u64 -> bool.
gpu.in_shadow(Shadows, Tx, Ty, W, H, ShadowKey, ReceiverCode, BiasQ) :=
    (Shadows == 0 -> false
    ; Tx < 0 or Ty < 0 or Tx >= W or Ty >= H -> false
    ; ShadowKey == 0 -> false
    ; ShadowKey - ReceiverCode > BiasQ).

def gpu.shade_d :: vec3 -> vec3 -> bool -> u64 -> i64.
gpu.shade_d(NQ14, ToLightQ14, InShadow, CastZeroes) :=
    Dot is vec3.x(NQ14) * vec3.x(ToLightQ14) + vec3.y(NQ14) * vec3.y(ToLightQ14) + vec3.z(NQ14) * vec3.z(ToLightQ14),
    (InShadow == true and CastZeroes == 1 -> 0 ; int.clamp(int.asr(Dot + 4096, 13), 0, 32768)).

def gpu.shade_s :: u64 -> i64 -> u64.
gpu.shade_s(A, D) := A + (((32768 - A) * D + 16384) >> 15).

def gpu.encode_index :: u64 -> u64.
gpu.encode_index(S) := (S + 4) >> 3.

def gpu.band :: u64 -> array(u64) -> u64 -> u64.
gpu.band(E, Thresholds, BandCount) := array.count(array.take(Thresholds, BandCount - 1), gpu.threshold_reached(E)).

def gpu.threshold_reached :: u64 -> u64 -> bool.
gpu.threshold_reached(E, Threshold) := Threshold =< E.

def gpu.shade_pixel :: u64 -> u64 -> u64 -> array(u64) -> u64.
gpu.shade_pixel(GbPart, S, BandCount, Thresholds) :=
    (GbPart == 0 -> 0 ; gpu.band(srgb.encode_q16(gpu.encode_index(S)), Thresholds, BandCount)).
```

The block is steps 2 to 7 of `fs_shade` in exact integer arithmetic. The domain of each step is the one the step states: `|n_S * 16384| <= 2^29` (step 2), the three products of step 4 each below `2^29` so that the sum fits `i32`, `a = ambient_q15` in `0..=32768` and `d` in `0..=32768` (step 5, so `s` is in `[a, 32768]` and every operand of `>>` in step 5 and in `gpu.encode_index` is non-negative, where `>>` is division by a power of two), and `(s + 4) >> 3` at most 4096, the last index of the `SRGB_ENCODE_Q16` table of 4160 entries. In step 3 `(tx, ty)` is outside the grid when `tx < 0`, `ty < 0`, `tx >= W_s` or `ty >= H_s`, and the difference `shadow_key - receiver_code` is the exact `i64` difference of two `u32` values. `gpu.band` counts the thresholds `thresholds_q16[i] <= e` for `0 <= i < band_count - 1`: the range `0 .. band_count - 1` of step 7 is half-open, because a `band_count` of 2 has one threshold and the five thresholds of a `band_count` of 6 are the entries 0 to 4, and the entries from `band_count - 1` on hold `0xFFFFFFFF` and count for no `e`. `srgb.encode_q16(I)` is entry `I` of `SRGB_ENCODE_Q16` (`SrgbEncodeQ16`). `gpu.shade_pixel` writes `0` for an uncovered pixel (`gb_part == 0`). The blocks `gpu.integer_ops` and this one are the integer core that the canonical renderer evaluates as the Noema definitions (ADR-0015, ADR-0016); the receiver-map evaluation of step 1 is `lighting-shadows.md` section 2.1a.

- **Exactness:** exact. Every operation above is integer and follows the formula of `pixel-rules.md` with the operator grouping stated there. The
  result equals the ART base band (dither off, no temporal input) for every covered pixel of every request whose feature J mode is `Gpu`
  (no tier 3 edit and no tier 4 overlay, `gpu-capabilities.md` section 2), so the feature is `Gpu` whenever the request has no temporal input,
  feature J is `Gpu`, and the shadow map is `Gpu` or shadows are off.

## 6. `composite_present.wgsl`

- **Uniforms (group 0, binding 1):** `CompositeUniform { mode: u32, palette_count: u32, downscale: u32, band_count: u32, material_count: u32 }`.
  `mode` is `0` for GPU composition and `1` for canonical presentation.
- **Bindings (group 1):** binding 0: `band` (`r32uint`), 1: `gb_part` (`r32uint`), 2: `gb_material` (`r32uint`), 3: `material_band_table`
  (`r32uint`, width `band_count`, height `material_count`; entry `(m, b)` is the palette index of material `m` at base band `b`, computed by the
  core with ART's rule of `pixel-rules.md` at zero pattern delta and without haze), 4: `palette_texture` (`r32uint`, 256 entries, the palette of
  `ArtDirection` as packed `Rgba8` words), 5: `canonical_colour` (`r32uint`, the `CanonicalColour` upload packed as `Rgba8` words, present in both
  modes so that the binding set is fixed).
- **Fragment stage:** `fs_composite`. Pixels are read with `textureLoad` at integer coordinates, never sampled with a filter.
  - `mode == 1`: output `canonical_colour` at `(x * downscale, y * downscale)` (`downscale` is `1` for a view that fits the texture limit, and the
    integer factor `k` of `gpu-architecture.md` section 6 otherwise).
  - `mode == 0`, `gb_part == 0`: output transparent `(0, 0, 0, 0)`.
  - `mode == 0`, covered: `idx = material_band_table[gb_material, band]`, output `palette_texture[idx]` with alpha 255.
```noema gpu.composite
def gpu.composite_pixel :: u64 -> u64 -> u64 -> u64 -> u64 -> u64 -> u64 -> rgba.
gpu.composite_pixel(Mode, X, Y, Downscale, GbPart, Material, Band) :=
    (Mode == 1 -> rgba.unpack(tex.canonical_colour(X * Downscale, Y * Downscale))
    ; GbPart == 0 -> Rgba(0, 0, 0, 0)
    ; rgba.with_alpha(rgba.unpack(tex.palette(tex.material_band(Material, Band))), 255)).
```

`tex.canonical_colour`, `tex.palette` and `tex.material_band` are the `textureLoad` reads of bindings 5, 4 and 3 at integer coordinates, `rgba.unpack` is the unpacking of a packed `Rgba8` word to its four bytes, and `rgba.with_alpha` replaces the alpha byte. The alpha `255` of a covered pixel is the one the `mode == 0` bullet states; the `mode == 1` output keeps the alpha of the canonical colour.

- **Output:** the presented colour is the packed word unpacked to bytes; the display conversion is the only floating-point step and it is applied
  after every decision.
- **Exactness:** exact. Palette entries are copied as integers, so the output equals the canonical colour for every input of the table.

## 7. Uniform and texture limits

| Resource | Size | Limit used |
|---|---|---|
| `ShadeUniform` | 192 bytes (`receiver_map` 96, the remaining fields 96 including 16 bytes of padding at offsets 120 to 127 and 152 to 159, table of section 5) | adapter uniform binding size (`GpuLimits.max_uniform_buffer_binding_size`) |
| `ShadowUniform` | 8 bytes | same |
| `FrameUniform` | 12 bytes | same |
| `CompositeUniform` | 20 bytes | same |
| Storage buffers per G1 dispatch | 5 (`vertices`, `primitives`, `instances`, `winner_depth`, `winner_ordinal`) | compute hosts only |
| Storage textures written by `cs_resolve` | 7 | backends that report `Compute` |
| Sampled textures per pass | at most 5 (G3), 6 (G6) | adapter sampled-texture limit, at least 8 by the convention above |
| Colour targets per pass | 1 (G3, G6) | adapter colour attachment limit |

## 8. Requirements

### REQ-REN-081 — Shader inputs have one producer each

- **Statement:** Every input of every shader SHALL be produced by exactly one pass or upload of `gpu-architecture.md` sections 3 and 4, and SHALL be
  listed in this file with its producer.
- **Priority:** must

#### AC-REN-081.1 — Producer table is complete

- **Criterion:** For each shader of section 1, every binding and uniform field of sections 3 to 6 names a producer in `gpu-architecture.md` (the pass of
  section 3 or the `UploadKind` of section 4), checked by inspection of the two tables (100% of bindings, exact).
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["for each shader of section 1 of gpu-shaders.md, list every binding and uniform field of sections 3 to 6", "for each, find the producer in gpu-architecture.md: the pass of section 3 or the UploadKind of section 4", "compare the two tables"].
expect := [bindings_without_producer == 0, bindings_checked_fraction == 1.0].
```

### REQ-REN-082 — Shaders are integer

- **Statement:** No shader SHALL compute a value that the canonical renderer decides in floating point; every decision of sections 3 to 6 SHALL be
  integer arithmetic of the same definition as the canonical renderer (ADR-0016).
- **Priority:** must

#### AC-REN-082.1 — No float decision in the shaders

- **Criterion:** A static scan of the five WGSL files finds no `f32` or `f16` in any expression that reaches a `band`, `part`, `material`, `instance`,
  `anchor` or `index` output, and the only floating-point operation is the display conversion of `composite_present.wgsl` (exact, 0 findings).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, wgsl_expression_of_five_files,
        holds(wgsl.reaches_output(E, ["band", "part", "material", "instance", "anchor", "index"]))
        => holds((\+ wgsl.mentions_type(E, "f32")) and (\+ wgsl.mentions_type(E, "f16"))))
    & all(O, wgsl_float_operation,
        holds(wgsl.file_of(O) == "composite_present.wgsl" and wgsl.is_display_conversion(O))).
evidence := [static("scan of the five WGSL files for f32 and f16 in expressions reaching the six outputs"), static("scan of the five WGSL files for floating-point operations")].
```

## 9. Security considerations

Shaders have no inputs from documents. The only data they read are uploaded buffers whose sizes are checked against their kind (`gpu-architecture.md`
section 11) and scalars the core writes into uniforms.

## 10. References

- WGSL, W3C WebGPU Shading Language specification (https://www.w3.org/TR/WGSL/).
- `naga` shader translation used by `wgpu` (WGSL, SPIR-V and MSL outputs, REQ-REN-077 of `gpu-architecture.md` section 15).
- ADR-0015 (the Noema definitions printed as WGSL), ADR-0016 (integer pipeline), ADR-0425 (wide exact integers).
- `rendering/art-direction/pixel-rules.md` (`shade_value`, band quantization, `SRGB_ENCODE_Q16`, `LIGHT_Q14`, `AMBIENT_Q15`).
