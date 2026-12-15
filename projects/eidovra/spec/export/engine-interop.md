# Engine interoperability: how an independent engine uses an ERF package

Owner: EXP. Identifiers: REQ-EXP-050..055, TEST-EXP-050..053.
Decisions: ADR-0755 (coordinate convention), ADR-0753 (alpha and sampling), ADR-0762 (sprite placement and layers),
ADR-0763 (over operator), ADR-0764 (mesh pixels and material colour), ADR-0765 (skin weight representation),
ADR-0767 (clip Bezier, sprite clips and events), ADR-0768 (IK, joint limits, attachments, constraints, origin).
Inputs: a package read by `runtime-format.md` and described by `runtime-schema.md`, with the content of
`rig-physics-scene.md`. Nothing else is needed. An engine that follows this file does not link, call or start
the Eidovra application, the canonical renderer, the solver crates or any project store (REQ-EXP-055).

This file uses these terms with the meaning fixed by the other files: *ERF package*, *frame*, *layer*, *partition*,
*bone*, *joint slot*, *skin*, *clip*, *channel*, *key*. Times are microseconds in clips, milliseconds in sprite frames.
Matrices are 4 x 4, column-major, acting on column vectors. Quaternions are `[x, y, z, w]`, unit length. Arithmetic is
f64 unless the engine states another precision in its conformance report (`reference-consumer.md`).

## 1. Loading

1. Read `erf.json`. Check `format`, `version` and `required_extensions` (`runtime-format.md` section 7.2).
2. Validate with `runtime-schema.md` and the semantic checks of `runtime-format.md` section 10. Reject on any error.
3. Verify each payload's byte length and SHA-256. The check is always made: `integrity.required` is `true` in every ERF 1.0
   package, and a manifest with `false` is rejected at step 2 (`runtime-format.md` section 6.1).
4. Upload textures with the sampler of `runtime-format.md` section 8 (nearest, no mipmaps, clamp, straight alpha,
   non-sRGB storage for colour and data).
5. Convert conventions once at load (`runtime-format.md` section 4.3) or in the shader; the result is the same.

An engine may load a subset: a sprite-only game skips skeleton, clip and physics data without error.

## 2. Sprite reconstruction

### 2.1 Frame geometry

For a sprite `S` and frame `f`, with `pivot = S.pivot_px` and the frame's `trim_offset` and `rect` (texture rectangle):

```
content_min_px = trim_offset - pivot          // pixels, relative to the pivot, y down
content_size_px = (rect.w, rect.h)
quad = [content_min_px, content_min_px + content_size_px]   // in pixel space, half-open
```

A pixel `(i, j)` of the content covers `[content_min.x + i, +1) x [content_min.y + j, +1)` in pivot-relative pixels.

### 2.2 Texture coordinates

With the texture of size `(W, H)`:

```
u0 = rect.x / W,  u1 = (rect.x + rect.w) / W
v0 = rect.y / H,  v1 = (rect.y + rect.h) / H
```

With nearest sampling, texel centres at `(k + 0.5) / W` return texel `k` exactly, so sampling at the quad's
interpolated uv reproduces each pixel with no filtering (REQ-EXP-050).

### 2.3 Screen placement

For screen-aligned engines (2D, Y down, raster axes equal screen axes) with an integer render scale `s >= 1` screen
pixels per raster pixel and object origin at screen point `O`:

```
screen_min = O + s * content_min_px
screen_max = O + s * (content_min_px + content_size_px)
```

For 3D engines, the sprite is a plane through the object origin spanned by the engine's camera right vector `e_x` and
camera up vector `e_y`, where the camera is set so that `e_x` is the world direction of raster `+x` and `e_y` the direction
of raster `-y`, with the projection of `runtime-format.md` section 4.2. A pixel offset `d` is placed at
`O + (d.x / ppm) * e_x + (-d.y / ppm) * e_y`, where `ppm = units.pixels_per_metre`.

### 2.4 Frame selection

The frame index at time `t_ms` (milliseconds since the start of a tag playback) is found from cumulative durations:
`start_k = sum_{j<k} duration_ms_j`. A frame with `duration_ms = 0` occupies no time and is never displayed unless every
frame of the tag has duration 0. The displayed frame is the largest `k` in the tag range with `start_k <= t_ms` and
`duration_ms_k > 0`. If the tag has no such frame, the first frame of the range is shown.

A tag's `direction` orders the frames of one cycle (ASE ADR-0463 defines the cycles; `repeat` is below):

| `PlayDirection` | Cycle of frame indices | Cycle length |
|---|---|---|
| `Forward` | `from, from+1, ..., to` | `n = to - from + 1` |
| `Reverse` | `to, to-1, ..., from` | `n` |
| `PingPong` | `from..=to` then `to-1` down to `from+1` (first and last frame not repeated) | `2n - 2` (`n = 2`: equal to forward) |
| `PingPongReverse` | the reverse of the `PingPong` cycle | `2n - 2` |

`TagDecl.repeat` (`0` unbounded) counts cycles: `0` plays the cycle without bound in playback; `k > 0` plays `k` cycles and
stops on the last frame of the last cycle. Export of a tag writes one cycle for `repeat = 0` and `k` cycles for `k > 0`
(rig-physics-scene.md section 7.4).

### 2.5 Layers

A frame's full image is its composite texture (`FrameDecl.texture`). An engine that draws layers separately uses
`LayerRecordDecl.textures[frame]` with the layer's `opacity` (0..=255) and `blend`. The layer's source alpha is
`alpha_s = (a_texel / 255) * (opacity / 255)` in f64 (both divisions correctly rounded; no rounding to 8 bits), and the layer
is composited with section 2.6. `visible = false` layers are not drawn. Blend `normal` is the section 2.6 operator. Other
blend names follow RAS `BlendMode` (`raster/blend-modes.md`), operating on straight encoded values. An engine that does not
support a blend mode must say so in its conformance report (it is not a silent substitution).

### 2.6 Over operator (ADR-0763)

For a source pixel `(c_s, a_s)` and a destination pixel `(c_d, a_d)`, with colour channels and alpha as 8-bit encoded values
`0..=255` and `alpha_s = a_s / 255`, `alpha_d = a_d / 255` (f64):

```
alpha_o = alpha_s + alpha_d * (1 - alpha_s)
if alpha_o == 0:            result = (0, 0, 0, 0)
else for each colour channel:
    c_out = (c_s / 255 * alpha_s + c_d / 255 * alpha_d * (1 - alpha_s)) / alpha_o
result colour channel = clamp(round_half_even(c_out * 255), 0, 255)
result alpha         = clamp(round_half_even(alpha_o * 255), 0, 255)
```

Operation order is as written, left to right, one correctly rounded IEEE operation per `+ - * /` (contracts section 10; no FMA).
The composite of a single texel on a transparent canvas (`alpha_d = 0`) is `(c_s, a_s)` for `a_s > 0` and `(0, 0, 0, 0)` for
`a_s = 0`, so `composite_frame` of a texture of a single frame reproduces the texel values exactly.

Worked vector (AC-EXP-035.3): source `(255, 0, 0, 128)` over destination `(0, 0, 255, 128)`: `alpha_s = alpha_d = 128 / 255`,
`alpha_o = 48896 / 65025 = 0.75193...`, `c_out(red) = 0.66753...`, `c_out(blue) = 0.33248...`, and the result is
`(170, 0, 85, 192)`.

A fixed-function factor blend is exact only over an opaque destination (`alpha_d = 1`), where section 2.6 reduces to
`c_out = c_s * alpha_s + c_d * (1 - alpha_s)`. Over a destination with `alpha_d < 1` the engine evaluates section 2.6.

### 2.7 Attachments that follow a bone (ADR-0768)

A `SpriteDecl` attachment with `bone = Some(b)` is placed at the raster point of the bone origin, projected with the
sprite's `ProjectionDecl` (`runtime-format.md` section 4.2, forward formula, which is exact for any asset-space point):

```
bone_raster   = project(W_b * [0, 0, 0, 1])          // pixels; W_b is the bone world matrix of section 4.1
pivot_at      = bone_raster                           // the sprite's pivot is drawn at the bone origin
attach_raster = pivot_at + (origin_px - pivot_px)     // pixels; origin_px and pivot_px in untrimmed frame pixels
```

`project` is the forward formula of `runtime-format.md` section 4.2 with the sprite's `ppm`. The pivot and attachment offsets
are pixel differences in the untrimmed frame, so no bone-space to pixel conversion is needed. An attachment with a bone and
a sprite without `projection` is rejected by validation rule `attachment_bone`. An attachment without a bone is placed by
section 2.3 only. Conformance: AC-EXP-042.2.

## 3. Depth-ordered rendering

Two ordering inputs exist: partition depth and layer depth. They combine as follows.

1. Scene objects are drawn in the order of their partition's `depth_order` ascending (back to front), then by the object's
   index in `SceneDecl.objects` ascending. An object without partition is drawn first, in object index order, as
   `depth_order = i32::MIN`. Partition membership is `SceneObjectDecl.partition` alone (rig-physics-scene.md section 8).
2. Inside one sprite, layers are drawn by `(depth_order, z_order)` ascending, where `depth_order` falls back to `z_order`
   when `LayerRecordDecl.depth_order` is absent. The layers of one sprite are all partitioned or none is (raster-maps.md section
   4.1), so the two keys never mix scene scale and sprite scale. The function `layer_order(sprite: &SpriteDecl) -> Vec<u32>`
   returns the layer indices in this order (reference consumer, `reference-consumer.md` section 2).
3. Per-pixel depth, when the engine has a `depth` buffer for a frame, uses the Eidovra convention: larger is nearer
   (`runtime-format.md` section 4.3, depth row). Depth values are depth codes `DC` (`u32`, ADR-0432) stored in a `u32` buffer
   cleared to `NO_DEPTH` (`0`) before a frame is drawn. A fragment with code `d` replaces the stored value `s` only when `d > s`.
   A fragment whose code equals the stored value does not replace it. A fragment with `NO_DEPTH` is skipped and writes no depth.
   A texel with alpha 0 covers nothing: it is not drawn and writes no depth. A texel with alpha above 0 that passes the test
   is drawn with section 2.6 and writes its depth, so a partially transparent depth-tested texel replaces the depth it passes.
4. Fragments of sprites without a depth buffer (no `depth` on the frame) are drawn in painter's order with section 2.6 and do
   not test or write the depth buffer. Where a frame carries depth values, the depth rule of item 3 decides the pixels of
   depth-tested fragments; painter's order decides between untested fragments. Mixing both in one frame is defined by the
   order of drawing: each fragment is tested only against depth values written before it.

## 4. Skeleton articulation and skinning

### 4.1 Bone transforms

Each bone has `rest` (TRS, parent-local). The bone's local matrix from a pose is

```
L_j = T(t) * R(q) * S(s)      // TRS: scale, then rotation, then translation, as GEO Transform
```

with `t`, `q`, `s` the pose values (or `rest` values when no pose is applied). The world matrix of bone `j` is
`W_j = W_parent(j) * L_j`, with `W_j = L_j` for a root. Bones are processed in index order, which is parent-first
(INV-EXP-008).

### 4.2 Skinning matrices

```
J_j = W_j * IB_j        // IB_j from SkeletonDecl.bind, column-major f64
```

The skinned position of a vertex with rest position `p` and up to four `(slot, weight)` pairs is

```
p' = sum_i  w_i * (J_{joints[slot_i]} * [p, 1])_xyz            // weights from runtime-format and rig-physics-scene section 5
```

The sum runs over the stored four pairs; zero-weight slots contribute 0 exactly. Summation order is slot index ascending,
the order of IEEE addition in f64 (no reassociation). With one influence of weight 1, `p'` equals `(J * [p, 1])_xyz`.

Weights are the stored integers of rig-physics-scene.md section 5: `w_i = q_i / 65535` in f64 (one correctly rounded division).
The stored four values sum to exactly 65535, so the weights sum to 1 within f64 rounding.

Normals: `n' = normalize( sum_i w_i * (M_i * n) )` with `M_i = inverse(transpose(upper-left 3 x 3 of J_{joints[slot_i]}))`,
and `normalize` as one `sqrt` and three divisions. Normals of rigid meshes use the bone's rotation part only.

### 4.3 Rigid meshes

A rigid mesh with `attached_bone = b` takes positions `W_b * [p, 1]`. Skinned meshes ignore `attached_bone`.

### 4.4 Sockets

A socket's world matrix is `W_bone * T(local.t) * R(local.q) * S(local.s)`.

### 4.5 Output space

Skinned positions are in asset space (metres). They are converted by the matrix `C` of the engine's convention
(`runtime-format.md` section 4.3). Winding is reversed when `det(C) < 0`.

### 4.6 2D articulation of sprite parts

A mesh with `texture` set is a textured part. Its uv in `[0, 1]` maps to the whole texture. The texel of a surface point with
uv `(u, v)` is `(clamp(floor(u * W), 0, W - 1), clamp(floor(v * H), 0, H - 1))`, the nearest texel of the sampling rule of
`runtime-format.md` section 8 (AC-EXP-044.2). The part texture is the surface image of the part (`geometry/surface.md`). It is
produced by `RenderMode::PartSurface` (`rendering/composition.md` section 3; ruling R5.7): the export driver renders the part with a
`ViewSpec` whose `width` and `height` are the part's texel counts from GEO's `SurfaceParam::texel_counts` (ruling R5.10), and the render's
colour output is the texture. The texel rule of
this section applies to that image unchanged (`_interfaces.md` Contract issue 7, resolved).

A mesh without a texture is drawn in the flat colour of its material: `MeshDecl.material` indexes the asset's
`materials` table, whose `MaterialRefDecl.colour` is the RGBA8 flat colour of the ART material (rig-physics-scene.md
section 3, ADR-0764). `MeshDecl.material = 0` is allowed only with a texture (validation rule `material_index`).

Pixel conformance of mesh parts is not a v1 requirement. Mesh rasterisation (triangle coverage, depth of parts, blending) is
engine-side in v1: the package conformance for meshes is numerical (AC-EXP-044.1, AC-EXP-044.2, AC-EXP-052.1). When Eidovra
renders a mesh itself, the canonical rasterisation of REN (`rendering/rasterization.md`) is the reference (ADR-0764). Parts are
drawn in `MeshDecl` order within their asset, after the sprite layers of the same scene object, and blend with section 2.6.

## 5. Inverse kinematics

Each `IkChainDecl` has links `l_0 .. l_{n-1}` (root first), with bone lengths `len_k = SkeletonDecl.bones[l_k].length_m`.
The tip of the chain is the end of the last link: `tip = head(l_{n-1}) + len_{n-1} * X(l_{n-1})`, where `head(b)` is
the translation of `W_b` and `X(b)` the x-axis column of `W_b`. The engine solves the chain to place `tip` at
`target = IkTargetDecl.position_m`, transformed by the asset's world matrix when the asset is placed.

### 5.1 Two links (`n = 2`): analytic

Let `root = head(l_0)`, `a = len_0`, `b = len_1`, `D = target - root`, `d = |D|`.

1. If `d = 0`, the target is at the root: no solution; the chain keeps its current pose and the engine reports
   `ik.target_at_root` in its diagnostics.
2. Clamp: `dc = clamp(d, |a - b|, a + b)`. When `d` is out of the reach interval, the chain is fully extended or folded toward
   the target.
3. Angle at the root between `D` and the first link: `cos(alpha) = (a*a + dc*dc - b*b) / (2 * a * dc)`, clamped to `[-1, 1]`.
   Angle at the joint: `cos(beta) = (a*a + b*b - dc*dc) / (2 * a * b)`, clamped to `[-1, 1]`.
4. Bend direction. A two-link chain may carry a pole (`IkChainDecl.pole`, rig-physics-scene.md section 4.4). With a pole, `P = pole.position_m - root` and `P_perp = P - (P . D_hat) D_hat`. Without a pole,
   `B = head(l_1) - root` (the rest position of the middle joint relative to the root) and `P_perp = B - (B . D_hat) D_hat`.
   If `|P_perp| = 0` (pole or rest joint on the line of `D`), the fallback is the first link's rest `Y` axis orthogonalised
   against `D_hat`, then world `+Y` orthogonalised, then world `+X` orthogonalised; the first non-zero result is used.
   `bend_hat = P_perp / |P_perp|`. The bend side is the positive direction `bend_hat`.
5. The first link points along `dir_1 = cos(alpha) D_hat + sin(alpha) bend_hat`, so that a pole on the bend side gives a
   positive bend; the second link is placed from the joint so that its tip is at `target` (the solution is determined by
   `dc`, `a`, `b`).

`alpha`, `beta` use `acos`: the engine's `acos` is a transcendental function; the conformance tolerance for IK results is
`1e-9` in metres (REQ-EXP-052). Engines with libm-quality `acos` meet this; others state their precision.

### 5.2 Three or more links: FABRIK

Reach. Let `L = sum_k len_k`, `d = |target - root|`. If `d = 0`, the result is the section 5.1 `ik.target_at_root` case. If
`d > L`, the solve uses the reachable target `target' = root + L * (target - root) / d`, so the chain ends fully extended along
the direction of `target`; the tip error of section 5.2 is measured against `target'`.

Iteration (positions of joints `p_0 .. p_n`, with `p_0 = root` fixed, `p_n` the tip, `target` replaced by `target'`):

```
repeat up to 64 times:
    p_n := target'                                           // backward pass
    for k = n-1 down to 1:  p_k := p_{k+1} + (p_k - p_{k+1}) * (len_k / |p_k - p_{k+1}|)
    p_0 := root                                              // forward pass
    for k = 1 .. n:         p_k := p_{k-1} + (p_k - p_{k-1}) * (len_{k-1} / |p_k - p_{k-1}|)
    stop when |p_n - target'| <= 1e-6 m
```

The iteration count is 64. If the stop rule is not met after 64 iterations the solver keeps the last iterate and reports
`ik.not_converged` in its diagnostics. Conformance (AC-EXP-052.2) requires the reference chains to converge without that
diagnostic.

Degenerate joints with `|p_k - p_{k+1}| = 0` keep the rest direction of the link. Then, when a pole exists, each interior joint
`p_k` (`1 <= k <= n-1`) is rotated about the axis `A = normalize(target' - root)` so that its projection onto the plane
perpendicular to `A` points toward the pole's projection on that plane. The rotation angle is the signed angle between the two
projections, measured about `A`, positive when it turns toward the pole (the sign convention of section 5.1 item 4). If the
pole projection or the joint projection is zero, the joint is not rotated. Positions are then converted to link rotations:
each link takes the shortest-arc rotation `q_swing` from its rest direction to its solved direction, and the link rotation is
`q_swing * q_rest`, so the twist of each link about its own axis stays at rest. If the two directions are opposite (180 degrees),
the axis of the shortest arc is the link's rest `Y` axis.

### 5.3 Joint limits

After any solve, each bone's rotation relative to its parent's rest frame is clamped:

1. Let `q_rel` be the bone's rotation relative to its rest rotation, in its bone-local frame (rest frame of the bone).
2. Decompose `R(q_rel) = Rz(flex) * Ry(swing) * Rx(twist)` with the angles taken from the rotation matrix by
   `flex = atan2(m10, m00)`, `swing = asin(c)` with `c = clamp(-m20, -1, 1)`, `twist = atan2(m21, m22)` (Eidovra bone-local axes:
   Z flex, Y swing, X twist; `m_ij` the entries of the 3 x 3 rotation). The argument of `asin` is clamped before use, so a
   rounding overshoot never produces NaN. The singular branch is `|m20| >= 1 - 1e-12` (tolerance 1e-12): flex and twist are
   then not separately defined. The engine sets `twist = 0`, `swing = -sign(m20) * pi / 2`, and `flex = atan2(-m01, m11)`
   (the combined angle for either sign of `m20`), then clamps as below.
   Swing limits are restricted to `[-pi/2, pi/2]` by validation (rig-physics-scene.md section 4.1, rule `joint_limit`), the
   range `asin` can reach.
3. Clamp each angle to its `JointLimitDecl` range `[min, max]`.
4. Recompose and normalise the quaternion.

Clamping is exact (`min` and `max` values are exact inputs); `asin` and `atan2` are transcendental (libm tolerance as in 5.1).

## 6. Clip playback and sampling

### 6.1 Time mapping

Let `D = duration_us` and `t` the playback time in microseconds (integer).

| `loop_mode` | Mapped time `t'` |
|---|---|
| `Once` | `clamp(t, 0, D)` |
| `Loop` | `t mod D` with a non-negative remainder |
| `PingPong` | `u = t mod (2D)`; `t' = u` if `u <= D`, else `2D - u` |

Integer arithmetic is exact (`i64`).

### 6.2 Key search

For a channel with `times[0] < ... < times[m-1]`: if `t' <= times[0]`, the first key is used; if `t' >= times[m-1]`, the last key
is used; otherwise find `k` with `times[k] <= t' < times[k+1]` (binary search). Let `s = (t' - times[k]) / (times[k+1] - times[k])`
computed on integers as `(t' - times[k]) as f64 / (times[k+1] - times[k]) as f64` (one division).

### 6.3 Interpolation

- `Step`: the value of key `k`.
- `Linear` for translation and scale: `(1 - s) * v_k + s * v_{k+1}`.
- `Linear` for rotation: slerp of `q_k` and `q_{k+1}` with the shortest arc (negate `q_{k+1}` when the dot product is negative).
  Let `c = |q_k . q_{k+1}|` after the sign choice. If `c >= 1 - 1e-9`, the result is the normalised linear interpolation
  `normalize((1 - s) q_k + s q_{k+1})`. Otherwise the result is `(sin((1 - s) th) q_k + sin(s th) q_{k+1}) / sin(th)` with
  `th = acos(c)`, with `sin` and `acos` from the engine's libm, and the result is normalised. Rotation key values must be unit
  quaternions within `1e-9` (validation rule `unit_quaternion`).
- `Bezier` is not a rotation interpolation: a `BoneRotation` channel never has `Bezier` (rig-physics-scene.md section 7.2,
  ADR-0767). For translation and scale channels, `Bezier` is cubic Hermite with `h = times[k+1] - times[k]` in microseconds and
  tangents `m_k`, `m_{k+1}` in value units per second, so the tangent in key units is `m * h / 1e6`:

```
h00 = 2 s^3 - 3 s^2 + 1     h10 = s^3 - 2 s^2 + s
h01 = -2 s^3 + 3 s^2        h11 = s^3 - s^2
p(s) = h00 * v_k + h10 * (m_k * h / 1e6) + h01 * v_{k+1} + h11 * (m_{k+1} * h / 1e6)
```

Each `Bezier` segment is exported as this Hermite form from the ANI handles of the segment (rig-physics-scene.md section 7.2,
ADR-0767); the engine evaluates it as written.

### 6.4 Sprite-frame channels and events

- `SpriteFrame` channels: `Step` selects the frame whose index value is at the last key `<= t'`. The keys are the starts of
  the frames of positive duration (rig-physics-scene.md section 7.4).
- `DeformTrack` channels: `Step`; the vertex positions of the last key `<= t'` replace the skinned positions of that mesh in
  asset space (the deformation is applied after skinning).

Events use the unwrapped playback time `U` (microseconds, integer, non-decreasing during one playback; `U` is the value of
the playback clock, not the mapped time). Let `D = duration_us`. An event `(e, name)` of the clip (`0 <= e <= D`) has the
set of unwrapped times `E(e)`:

| `loop_mode` | `E(e)` |
|---|---|
| `Once` | `{ e }` |
| `Loop` | `{ e + k D : k >= 0 }` |
| `PingPong` | `{ e + 2 k D : k >= 0 } union { 2 D - e + 2 k D : k >= 0 }`, the duplicate `e = 0` or `e = D` counted once |

A step from `U_prev` to `U_now` fires every pair `(U, name)` with `U_prev < U <= U_now`, in `(U, name)` order. At the start of
playback `U_prev = -1`, so an event at `e = 0` fires on the first sample. Multi-cycle steps fire every event of every cycle they
cross, in `U` order. A `Once` clip fires nothing after `U = D`, so an event at `e = D` fires when the playback reaches `D`
and never again. Events are reported in `(time_us, name)` order within one step, where `time_us` is the event's mapped time
`e`. Mapped time for event reporting is the `e` of the clip, not `t'`.

## 7. Physics bodies and constraints

Eidovra does not require the engine to reproduce simulation results. The conformance requirement is the construction of the
bodies, the inertia from their colliders and the constraints (REQ-EXP-054).

### 7.1 Bodies

1. Body `b` with `bone` is placed at `W_bone` at the body's build time; static bodies (no bone) at the asset origin.
2. Dynamic bodies (`mass_kg > 0`, not kinematic) take mass `mass_kg`. Kinematic bodies follow their bone each step. Static bodies
   have no mass. `mass_kg` is the only mass source. `PhysicalMaterialDecl.density_kg_m3` is informative: no formula of this
   section reads it, and it never changes a mass, an inertia or a constraint (ADR-0768).
3. Collider shapes are positioned at `colliders[k]` in bone-local space (`Sphere.center`, `Capsule` segment `a..b`, `Box`,
   `ConvexHull` and `Ellipsoid` centre and rotation). A `Heightfield` collider (static bodies only, rig-physics-scene.md
   section 9) has its samples at `(i * cell_m, heights[j * nx + i], j * cell_m)` in the frame of its body. A `ConvexHull`
   is the convex hull of its vertices (collider space, then rotated and translated by `rotation` and `center_m`). An `Ellipsoid`
   is the set `sum_i (x_i / radii_m[i])^2 <= 1` in collider space.
4. Trigger colliders (`triggers[k]`, same shapes and placement) are overlap volumes: the engine builds each as a sensor or
   area shape that reports entry and exit and produces no contact response. A trigger adds no mass and no inertia (section 7.2).
   An engine without a sensor shape for a trigger's kind (an ellipsoid, a convex hull or a heightfield) states that in its
   conformance report and rejects the package at load with the section name `7.1` (section 9); it never builds the trigger as a
   solid shape and never drops it. An engine builds an `Ellipsoid` (solid or trigger) as the unit sphere scaled by `radii_m` only
   where its shape system supports a non-uniform shape scale; otherwise it rejects the package at load in the same way. It never
   substitutes a sphere or a tessellation, so the conformance report lists the shapes an engine supports and the package
   never reaches an engine as an approximation.

### 7.2 Inertia

Uniform density inside each solid collider; entries of `triggers` have no volume, no mass and no inertia. For a body with
colliders `c_k` of volumes `V_k` and total volume `V = sum V_k`, each collider
has mass `m_k = mass_kg * V_k / V`, and the body's centre of mass is `x_c = sum m_k * x_k / mass_kg` with `x_k` the collider centroid.
Inertia about `x_c` is the sum over colliders of their inertia about their centroid plus the parallel-axis term
`m_k (|d|^2 I - d d^T)` with `d = x_k - x_c`. Shape inertia about its centroid:

| Shape | Volume | Inertia tensor about centroid |
|---|---|---|
| Sphere, radius `r` | `4/3 pi r^3` | `(2/5) m r^2 I` |
| Box, half extents `(hx, hy, hz)` | `8 hx hy hz` | `diag(m (hy^2 + hz^2)/3, m (hx^2 + hz^2)/3, m (hx^2 + hy^2)/3)` in the box frame, with `m` the collider's mass |
| Ellipsoid, radii `(a, b, c)` | `4/3 pi a b c` | `diag(m (b^2 + c^2)/5, m (a^2 + c^2)/5, m (a^2 + b^2)/5)` in the ellipsoid frame |
| ConvexHull of vertices `V` | the polyhedral volume of `physics/colliders.md` section 1.1 step 3 over the facets of that section | the polyhedral formulas of `physics/colliders.md` section 1.1 (reference [EBE]) over the same facet triangles, about the hull centroid |
| Capsule, segment length `L`, radius `r` | `pi r^2 L + 4/3 pi r^3` | cylinder part of mass `m_c = m * pi r^2 L / V`, plus two hemispheres of total mass `m - m_c`; axis along the segment `I_axis = m_c r^2 / 2 + (2/5)(m - m_c) r^2`, transverse `I_t = m_c (3 r^2 + L^2)/12 + (m - m_c)(2/5 r^2 + L^2/4 + 3 L r / 8)` |

Capsule derivation: the cylinder has mass `m_c`; the two hemispheres together have mass `m_h = m - m_c`, each with its
centroid `3r/8` from its flat face, which sits at `L/2` from the capsule centre. A solid hemisphere has inertia `2/5 m' r^2`
about any axis through its flat-face centre. The parallel-axis shift of the hemisphere centroid contributes
`m' (L/2 + 3r/8)^2`, and the hemisphere's own `-m' (3r/8)^2` offset cancels its `9r^2/64` part, which leaves
`m' (2/5 r^2 + L^2/4 + 3 L r / 8)` per hemisphere pair term as in the table. Any engine computing these values in f64 matches
within `1e-9` relative (AC-EXP-054.1).

### 7.3 Constraints

| Constraint | Meaning | Engine construction |
|---|---|---|
| `Hinge { a, b, anchor, axis, limit }` | rotation about `axis` through `anchor` | revolute joint; `anchor` and `axis` in `a`; `limit` in radians when present |
| `Distance { a, b, anchor_a, anchor_b, rest }` | keep the distance between the two anchors at `rest` | distance joint; `anchor_a` in `a`, `anchor_b` in `b`, rest length `rest` metres |

The v1 constraint list is these two kinds, both with zero compliance (ADR-0770, which removed `Fixed`, a name PHY does not define, and `Ball`, which PHY
defines but the v1 ERF does not encode, ADR-0777). Compliant constraints, springs, `Ball` and `ConeTwist` joints, angular limits, particle constraints and the other PHY kinds are refused at
export, so an engine never receives a constraint it must approximate.

Build-time placement (decided for every constraint, ADR-0768). At build time both bodies sit at their bone world transforms
(section 7.1). The world anchor is `T_a * anchor` for a point in the frame of `a`. The frame on `b` is the same world point
expressed in `b`: `inverse(T_b) * T_a`. The relative orientation at build time is the rest relative orientation
`inverse(R_b) * R_a`. `Hinge.axis` is expressed in `a` and converted to `b` by the same relative
orientation. `Distance.anchor_b` is given in `b` and is not converted; the rest length equals the distance between the two
world anchors at build time (validation rule `constraint_rest`, tolerance `1e-9` m). Axes are unit vectors (tolerance `1e-9`).

### 7.4 Units

Metres and kilograms; gravity is not in the package. The engine applies its own gravity and timestep. A simulation that depends on
the timestep is outside the conformance of this file.

## 8. Scenes

1. Each `SceneObjectDecl` is an instance of `assets[asset]` at `transform` (world, metres). Its `bounds_m` is an AABB for culling; it
   is exact and conservative.
2. Terrain: a regular grid. For `i < cols`, `j < rows`, the vertex is
   `x = origin.x + i * cell_x`, `y = origin.y + heights[j * cols + i]`, `z = origin.z + j * cell_z` (metres; `origin_m` is the world
   position of the first sample, so its `y` is added). Each cell `(i, j)` with `i < cols - 1`, `j < rows - 1` is split along the
   diagonal from `(i, j)` to `(i + 1, j + 1)` into the triangles `(i,j),(i,j+1),(i+1,j+1)` and `(i,j),(i+1,j+1),(i+1,j)` in that
   order. Biome indices are per vertex (nearest, no blending); each index addresses `SceneDecl.biomes` by its `index` field
   (rig-physics-scene.md section 8).
3. Partitions order objects for drawing (section 3).
4. Scatter rules: for each `ScatterDecl` and each placement `i < count`, the engine places an instance of `assets[members[member_of[i]].asset]` at
   the transform read from `placements[8 * i .. 8 * i + 8]` as translation `(x, y, z)`, rotation `(x, y, z, w)` and uniform scale `s`
   (generated-sources.md section 3). The engine may cull and batch placements; it never regenerates or reorders the set, and it
   applies the convention conversion of runtime-format.md section 4.3 to the translation and rotation.

## 9. Conformance levels

| Level | Content | Sections used | Includes |
|---|---|---|---|
| L1 Sprites | loading, sprites, tags, layers, depth-ordered 2D drawing | 1, 2, 3 | none |
| L2 Skeletal | skeletons, skinning, rigid meshes, sockets, clips, events, 2D attachments | 1, 2.7, 4, 6 | L1 (section 1 and 2.7 need the sprite placement of section 2) |
| L3 Physics and IK | IK, joint limits, bodies, inertia, constraints | 1, 5, 7 | L2 (IK chains and bodies are built from the skeleton of section 4) |
| L4 Scenes | scene objects, partitions, terrain | 1, 8 | L2 (scene objects instance assets, and clips of section 6) |

An engine states the levels it supports, and every level it claims includes the levels of its `Includes` column. Loading a
package that uses an unsupported section is an error for that engine with the section name, not a silent skip.

## 10. Requirements

### REQ-EXP-050 — Sprites reconstruct exactly

- **Statement:** An engine at L1 draws each frame so that every content pixel equals the texture pixel at the same position, with
  placement from section 2.
- **Priority:** must

#### AC-EXP-050.1 — Pixel-exact placement

- **Criterion:** For the 30 golden packages, for each frame at integer render scale 1, 2 and 3, the engine's framebuffer equals
  the expected composite (section 2 applied to the texture) in 100% of pixels, with a maximum per-channel difference of 0.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [golden_packages(30), frames(integer_render_scale([1, 2, 3]))].
reference := expected_composite("section 2 applied to the texture").
tolerance := exact.
expect := [engine_framebuffer_equals_expected_composite == true, max_per_channel_difference == 0].
```

### REQ-EXP-051 — Depth-ordered layers draw in the specified order

- **Statement:** Scene objects and layers are drawn in the order of section 3.
- **Priority:** must

#### AC-EXP-051.1 — Order equality

- **Criterion:** For 500 generated scenes and layer sets, the engine's recorded draw order equals the order of section 3 in 100% of
  cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.scene_and_layer_set,
        holds(export.engine_draw_order(S) == export.section_3_order(S))).
evidence := sampled(gen.SceneAndLayerSet, 500).
```

#### AC-EXP-051.2 — Depth test rule

- **Criterion:** For 300 generated depth pairs (equal, nearer, farther, `NO_DEPTH`), the engine's pass or skip decision equals section 3
  rule 3 in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, export.depth_pair,
        holds(export.engine_pass_or_skip(D) == export.section_3_rule_3(D))).
evidence := sampled(gen.DepthPair, 300).
```

#### AC-EXP-051.3 — Partially transparent depth-tested pixels

- **Criterion:** For 300 generated frames with depth and texels of alpha 0 to 255, the framebuffer and depth buffer after drawing equal
  section 3 rule 3 with section 2.6 applied to each passing texel, in 100% of pixels; alpha 0 texels write no depth in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, export.depth_frame_with_alpha,
        all(X, export.pixel_of_frame(F),
            holds(export.framebuffer_after_draw(F, X) == export.section_3_rule_3_with_2_6_colour(F, X)
                  and export.depth_buffer_after_draw(F, X) == export.section_3_rule_3_depth(F, X))
            & (holds(export.texel_alpha(F, X) == 0) => holds(export.depth_buffer_after_draw(F, X) == export.depth_buffer_before_draw(F, X))))).
evidence := sampled(gen.DepthFrameWithAlpha(0, 255), 300).
```

#### AC-EXP-051.4 — Mixed partition sets

- **Criterion:** For 300 generated layer sets mixing partitioned and unpartitioned layers, the package is rejected with
  `err:export.scene_invalid` (rule `mixed_depth_order`) in 100% of cases (raster-maps.md section 4.1).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(L, export.mixed_partition_layer_set,
        holds(cmd:export.compile(L) == Err("export.scene_invalid") and export.error_rule(L) == "mixed_depth_order")).
evidence := sampled(gen.MixedPartitionLayerSet, 300).
```

### REQ-EXP-052 — Skeletons articulate and skin as specified

- **Statement:** An engine at L2 and L3 computes bone world matrices, skinning matrices, skinned positions, normals and IK solutions
  as sections 4 and 5 state.
- **Priority:** must

#### AC-EXP-052.1 — Skinned positions

- **Criterion:** For 500 generated skeletons with random poses and skins, the engine's skinned positions equal the reference
  of section 4.2 within `1e-9` absolute in metres, for every vertex (100% of vertices).
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-9` m absolute.

```formal
statement := all(S, export.random_skeleton_pose_skin,
        all(V, export.vertex_of_skeleton,
            holds(f64.abs(export.engine_skinned_position(S, V) - export.section_4_2_reference(S, V)) =< 1.0e-9))).
evidence := sampled(gen.RandomSkeletonPoseSkin, 500).
```

#### AC-EXP-052.2 — IK solutions

- **Criterion:** For 300 random two-link and 300 random three-to-eight-link chains with targets within reach, the tip error is at most
  `1e-6` m after the solve, no `ik.not_converged` diagnostic is reported (64 iterations, section 5.2), and the two-link solutions
  agree with section 5.1 within `1e-9` m (100% of cases). For 100 chains with targets beyond reach, the tip error against
  `target'` of section 5.2 is at most `1e-6` m in 100% of cases.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-6` m tip error (FABRIK stop rule); `1e-9` m for the analytic solution.

```formal
statement := all(C, export.chain_within_reach,
        holds(export.tip_error(C) =< 1.0e-6 and (\+ export.ik_not_converged_reported(C)))
        & (holds(export.link_count(C) == 2) => holds(f64.abs(export.two_link_solution_difference_section_5_1(C)) =< 1.0e-9)))
    & all(C, export.chain_beyond_reach,
        holds(export.tip_error_against_target_prime(C) =< 1.0e-6)).
evidence := [sampled(gen.ChainWithinReach(300, 300), 600), sampled(gen.ChainBeyondReach, 100)].
```

#### AC-EXP-052.3 — Joint limits hold

- **Criterion:** For 500 random poses, every bone's clamped flex, swing and twist angles lie within their limits in 100% of bones.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, export.random_pose,
        all(B, export.bone_of_pose,
            holds(export.flex_limit_min(B) =< export.clamped_flex(P, B) and export.clamped_flex(P, B) =< export.flex_limit_max(B)
                  and export.clamped_swing(P, B) =< export.swing_limit_max(B)
                  and export.twist_limit_min(B) =< export.clamped_twist(P, B) and export.clamped_twist(P, B) =< export.twist_limit_max(B)))).
evidence := sampled(gen.RandomPose, 500).
```

### REQ-EXP-053 — Clips play as specified

- **Statement:** An engine at L2 samples clips with section 6 and fires events per section 6.4.
- **Priority:** must

#### AC-EXP-053.1 — Sampled values

- **Criterion:** For 500 generated clips and 100 random times each, sampled values equal the section 6.3 reference within `1e-9`
  (rotation after normalisation) in 100% of samples, and the mapped time of section 6.1 is exact in 100% of samples.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-9` on sampled values.

```formal
statement := all(W, export.clip_with_random_times,
        all(T, export.time_of_clip(W), holds(array.any(export.times(W), Same(T))) =>
            (holds(f64.abs(export.sampled_value_normalised(clip(W), T) - export.section_6_3_reference_normalised(clip(W), T)) =< 1.0e-9)
             & holds(export.mapped_time(clip(W), T) == export.section_6_1_mapped_time(clip(W), T))))).
evidence := sampled(gen.ClipWithRandomTimes(100), 500).
```

#### AC-EXP-053.2 — Event firing

- **Criterion:** For 300 clips (Once, Loop and PingPong in 100 each, with 0 to 16 events at times in `[0, D]` including 0 and D) and
  random playback steps of 1 to 3 cycles, the fired event sequence equals the section 6.4 reference (the set `E(e)` and the rule
  `U_prev < U <= U_now`, `U_prev = -1` at start) in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.clip_with_events_and_steps,
        holds(export.fired_events(C) == export.section_6_4_reference(C))).
evidence := sampled(gen.ClipWithEventsAndSteps(100, 0, 16, 1, 3), 300).
```

#### AC-EXP-053.3 — Rotation Bezier is not exported

- **Criterion:** For 100 generated clips with a rotation channel carrying a `Bezier` segment, compile returns `err:export.clip_invalid`
  with reason `rotation_bezier` in 100% of cases, and no package is returned.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.clip_with_rotation_bezier,
        holds(cmd:export.compile(C) == Err("export.clip_invalid") and export.error_reason(C) == "rotation_bezier" and (\+ export.package_returned(C)))).
evidence := sampled(gen.ClipWithRotationBezier, 100).
```

### REQ-EXP-054 — Physics bodies and constraints are built as specified

- **Statement:** An engine at L3 builds bodies, inertia and constraints as section 7 states.
- **Priority:** must

#### AC-EXP-054.1 — Inertia

- **Criterion:** For 1,000 random body sets with spheres, boxes, capsules, ellipsoids and convex hulls (and trigger colliders, which
  add nothing), the engine's mass and inertia tensors equal the section 7.2 values within `1e-9` relative in 100% of bodies.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-9` relative per component.

```formal
statement := all(B, export.random_body_set,
        all(X, export.body_of_set, holds(array.any(export.bodies(B), Same(X))) =>
            (holds(f64.abs(export.engine_mass(X) - export.section_7_2_mass(X)) =< 1.0e-9 * f64.abs(export.section_7_2_mass(X)))
             & holds(export.engine_inertia_tensor_max_relative_error(X) =< 1.0e-9)))
        & holds(export.engine_mass_and_inertia(B) == export.engine_mass_and_inertia(export.without_trigger_colliders(B)))).
evidence := sampled(gen.RandomBodySet, 1000).
```

#### AC-EXP-054.2 — Constraint construction

- **Criterion:** For 500 random constraint sets, the engine's constructed joints have the kinds, body pairs, anchors and axes of
  section 7.3 in 100% of cases, and for every `Hinge` constraint the world point of `a`'s anchor and of `b`'s
  anchor coincide at build time within `1e-9` m in 100% of cases, and every `Distance` rest value equals the distance between its
  two world anchors within `1e-9` m (the build-time placement of section 7.3).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.random_constraint_set,
        holds(export.joint_kinds(S) == export.section_7_3_kinds(S) and export.joint_body_pairs(S) == export.section_7_3_body_pairs(S)
              and export.joint_anchors(S) == export.section_7_3_anchors(S) and export.joint_axes(S) == export.section_7_3_axes(S))
        & holds(array.all(export.hinges(S), H => export.world_anchor_distance(H) =< 1.0e-9))
        & holds(array.all(export.distances(S), D => f64.abs(export.rest_value(D) - export.world_anchor_distance(D)) =< 1.0e-9))).
evidence := sampled(gen.RandomConstraintSet, 500).
```

#### AC-EXP-054.3 — Trigger construction

- **Criterion:** For 300 random body sets with trigger colliders of every encoded shape, the engine builds each entry of `triggers`
  as a sensor shape with the shape, centre, rotation and size of section 7.1 and builds none of them as a solid shape, in 100% of
  triggers; an engine that lacks the sensor kind or the non-uniform ellipsoid scale rejects the package at load with the
  section name `7.1` in 100% of cases, and builds no substitute shape in any case.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, export.random_body_set_with_triggers,
        holds(array.all(export.triggers(B), T => export.built_kind(T) == Sensor() and export.built_shape(T) == export.section_7_1_shape(T) and export.built_kind(T) \== Solid())))
    & all(E, export.engine_lacking_sensor_kind_or_non_uniform_ellipsoid_scale,
        holds(export.load_rejection_section(E) == "7.1" and export.substitute_shape_count(E) == 0)).
evidence := [sampled(gen.RandomBodySetWithTriggers, 300), universal].
```

### REQ-EXP-055 — Engines need no Eidovra application

- **Statement:** The reference engine and every L1 to L4 engine loads a package with no Eidovra application, solver, renderer or store
  crate in its dependency graph.
- **Priority:** must

#### AC-EXP-055.1 — Dependency graph

- **Criterion:** For the reference consumer and the conformance build of each engine, the resolved dependency graph contains no crate
  of the Eidovra application, renderer or synthesis families (names fixed in `reference-consumer.md`), in 100% of builds.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, export.engine_build,
        holds((\+ export.dependency_graph_contains_application_family(E)))).
evidence := static("resolved dependency graph of the reference consumer and the conformance build of each engine").
```

## 11. Testing requirements

### TEST-EXP-050 — Sprite conformance

- **Verifies:** AC-EXP-050.1, AC-EXP-051.1, AC-EXP-051.2, AC-EXP-051.3, AC-EXP-051.4, AC-EXP-035.3
- **Method:** golden packages rendered at three integer scales; order traces compared; over-operator vectors of section 2.6.

### TEST-EXP-051 — Skeleton, IK and limit conformance

- **Verifies:** AC-EXP-052.1, AC-EXP-052.2, AC-EXP-052.3, AC-EXP-042.2
- **Method:** generated poses against the reference implementation of this file (`reference-consumer.md` section 5).

### TEST-EXP-052 — Clip and event conformance

- **Verifies:** AC-EXP-053.1, AC-EXP-053.2, AC-EXP-053.3
- **Method:** generated clips with reference samples.

### TEST-EXP-053 — Physics construction conformance

- **Verifies:** AC-EXP-054.1, AC-EXP-054.2, AC-EXP-054.3, AC-EXP-055.1
- **Method:** generated body and constraint sets; dependency graph inspection of the build.

## 12. Platform and security notes

- The engine must not fetch payloads over a network during play; the package is local data.
- Textures are uploaded at their declared size; an engine that cannot hold a texture of that size reports the limit and does not
  resample it (`atlas-sheet.md` section 10).
- Shader inputs are data; no package content is compiled as code.

## 13. Acceptance criteria summary

Tolerances: `1e-9` for skinning, clip values and inertia (relative for inertia); `1e-6` m for the FABRIK stop rule; exact for
pixels, order and construction. The AC classes are stated per AC.

## 14. References

- glTF 2.0 Specification, skins and joints: https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html (concept reference: joint
  matrices, inverse bind matrices, skinned position formula).
- FABRIK: A. Aristidou and J. Lasenby, "FABRIK: A fast, iterative solver for the Inverse Kinematics problem", Graphical Models, 2011.
- `geometry/surface.md`, `raster/blend-modes.md`, `rendering/pipeline.md`, `rendering/projection.md` (in this repository).
