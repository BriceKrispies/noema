# Tubes: validity, sampling, frames and tessellation

A `Shape::Tube` is a curve with a radius profile, optional cuts (part boundaries) and end caps (shapes.md). This
file owns its validity, its tessellation and the closed-loop rules (ADR-0315). Tessellated tubes are `Mesh3`
values with the surface rules of `surface.md`.

## Requirements

### REQ-GEO-044 — Tube validity, class and tessellation

- **Statement:** A `Tube` is valid when: its curve is valid under REQ-GEO-020 of `curves.md`; its cuts are strictly
  increasing within `(0, 1)`, each at least `GEO_CUT_MIN_SPACING` from `0`, `1` and from the other cuts, and there are at
  most `MAX_TUBE_CUTS`; its radius profile values are finite and in `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]`, and a `Samples` profile
  has `PROFILE_SAMPLES_MIN ≤ n ≤ MAX_TUBE_SAMPLES` samples. A closed curve (`closed = true`) is valid only with
  `CapKind::None`; a closed curve with `Flat` or `Round` is `err:geometry.curve_invalid`. The class is `Surface` for an
  open curve with `CapKind::None`, and `Solid` for a closed curve with `CapKind::None` (a closed loop with consistently
  oriented frames has no boundary and a positive signed volume) and for every capped open curve.
  Tessellation runs in four ordered steps: (1) sampling (Algorithm: adaptive tube sampling); (2) frames (Algorithm:
  rotation-minimizing frames, with the closed-loop twist correction); (3) rings; (4) bands and caps. Cut fractions are
  inserted as exact samples; a regular sample within `GEO_CUT_MIN_SPACING` of a cut is removed in its favour (Algorithm:
  adaptive tube sampling, step 1).
- **Priority:** must

**Rings.** For each sample `i` with radius `r_i` from the profile at its arc fraction `s_i`, place `S` vertices
`X_i + r_i (cos φ_k N_i + sin φ_k B_i)`, `φ_k = 2πk/S`, where `S` is derived from the largest sample radius by REQ-GEO-041
of `shapes.md` (a refusal there is returned unchanged). On the explicit-count path of `shapes.md` REQ-GEO-049 (a capsule
with `half_length > 0`), `S` and `B` are the caller's `ExplicitCounts` instead, and sampling is unchanged.

**Bands.** Consecutive rings are connected by quads split into two triangles. For the quad between ring `i` (corners `a_k`)
and ring `i+1` (corners `b_k`) at columns `k` and `k+1` (`k+1` taken modulo `S`), the triangles are `(a_k, b_{k+1}, b_k)` and
`(a_k, a_{k+1}, b_{k+1})`. These are counter-clockwise from outside (mesh3.md orientation), because the ring normal is
`cos φ N + sin φ B` with `B = T × N` and the ring moves along `+T`. Each band triangle takes the `PartId` of the
segment that contains its quad's first-ring arc fraction (parts are defined in the Parts paragraph below); no quad
straddles a cut, because a cut is a sample.

**Band corner UV.** A ring corner at column `k` (as an integer, so the welded column is `u = 1`) has `u = k / S` and
`v = (ℓ(s_i) − ℓ(c_j)) / L_j`, where `ℓ` is the arc length of the `ArcLengthTable` (curves.md), `c_j` is the start fraction of
the segment of the quad and `L_j` its arc length. So `v · L_j` is the distance along the segment, matching the extent of
surface.md. On the closed wrap quad (segment `m`), ring `0` is at the end of that segment and has `v = 1`.

**Open-curve caps.** A `Flat` cap has a centre vertex at the end sample and a fan of `S` triangles. A `Round` cap has
`B/2 − 1` latitude rings with `B` from REQ-GEO-041 for the end radius, with ring `j` (`j = 1..B/2−1`) at polar angle
`α_j = (π/2) · j / (B/2)`, placed at axial offset `r cos α_j` along the outward tangent and radius `r sin α_j`, and a pole at
`r` along the outward tangent. At the end sample (outward direction `+T_{n−1}`) the `Flat` fan is `(centre, V_k, V_{k+1})`,
latitude bands follow the band rule above with `a` the ring nearer the end sample, and the pole fan is `(pole, ring_k, ring_{k+1})`.
At the start sample (outward direction `−T_0`) every such triangle lists its corners in reverse order. Every cap triangle takes the part of its end segment. Cap
corner UV is the planar coordinate of the corner in the cap disc, `u = ½ + ½ · x_d / R_cap`, `v = ½ + ½ · y_d / R_cap`, where
`(x_d, y_d)` are the corner's coordinates in the end sample frame `(N, B)` and `R_cap` is the end radius (the centre is
`(½, ½)`). The disc coordinates are not a linear metric of the segment extent, so cap metrics are approximate (surface.md).

**Parts.** Cut fractions `c_1 < … < c_m` in `(0, 1)` define segments `[c_j, c_{j+1})` with `c_0 = 0`, `c_{m+1} = 1`, and
segment `j` has `PartId(j)`. For an open tube the start cap takes `PartId(0)` and the end cap `PartId(m)`. For a closed
tube, the seam lies at arc fraction `0 ≡ 1`, so the wrap quad belongs to the last segment `PartId(m)`, and the first segment
starts at `s = 0`. A closed tube with `m` cuts therefore has `m + 1` parts (AC-GEO-046.1).

**Vertex counts.** Open, `Flat`: `n·S + 2`. Open, `Round`: `n·S + 2·((B/2 − 1)·S + 1)`. Closed: `n·S`. Every predicted
count is checked against `MAX_MESH_VERTICES` and `MAX_MESH_TRIANGLES` before any vertex is written (REQ-GEO-048).

#### AC-GEO-044.1 — Frames are rotation-minimizing

- **Criterion:** For 200 seeded smooth open curves, the angle between `N_i` and the parallel transport of `N_0` along the
  curve, measured by the frame's rotation about the tangent, is at most `1e-9` rad per sample on average and `1e-6` rad
  maximum (approximate). The reference transport is computed offline with `mpmath` at 50 significant decimal digits from
  the same sample positions, stored as fixtures and rounded to binary64 (computable without extended-precision floats).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, geo.seeded_smooth_open_curve,
        holds(geo.mean_rotation_error(C) =< 1.0e-9) & holds(geo.max_rotation_error(C) =< 1.0e-6)).
evidence := sampled(gen.SeededSmoothOpenCurve, 200).
```

#### AC-GEO-044.2 — Caps close the solid

- **Criterion:** A straight open tube with `CapKind::Flat` and with `CapKind::Round`, constant radius `0.1 m` and length `1 m`,
  tessellated with `max_chord_error = 1e-5 m` (which gives `S = 223` sides, `max_sides = 256`), is a valid `Solid` (exact).
  Its signed volume is within `1e-3` relative of `π r² L + (4/3) π r³` for `Round` and of `π r² L` for `Flat` (approximate).
  The polygonal bias of the section is `(2π/S)²/6 ≈ 1.3 × 10⁻⁴` relative, below the tolerance.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(geo.valid_as(geo.straight_open_tube(Flat(), 0.1, 1.0, 1.0e-5), Solid()) and geo.valid_as(geo.straight_open_tube(Round(), 0.1, 1.0, 1.0e-5), Solid()))
    & holds(f64.abs(mesh3.signed_volume(geo.straight_open_tube(Round(), 0.1, 1.0, 1.0e-5)) - (geo.pi() * 0.1 * 0.1 * 1.0 + (4.0 / 3.0) * geo.pi() * 0.1 * 0.1 * 0.1))
            =< 1.0e-3 * (geo.pi() * 0.1 * 0.1 * 1.0 + (4.0 / 3.0) * geo.pi() * 0.1 * 0.1 * 0.1))
    & holds(f64.abs(mesh3.signed_volume(geo.straight_open_tube(Flat(), 0.1, 1.0, 1.0e-5)) - geo.pi() * 0.1 * 0.1 * 1.0) =< 1.0e-3 * (geo.pi() * 0.1 * 0.1 * 1.0))
    & holds(geo.side_count_of(geo.straight_open_tube(Flat(), 0.1, 1.0, 1.0e-5)) == 223 and geo.side_count_of(geo.straight_open_tube(Round(), 0.1, 1.0, 1.0e-5)) == 223).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-GEO-044.3 — Closed tubes weld the loop

- **Criterion:** A closed curve with `CapKind::None` tessellates to a valid `Solid` (exact) with `n` rings of `S` vertices,
  `n·S` vertices and `2·n·S` triangles, in which ring `n−1` is joined to ring `0` by the wrap quad and no boundary edge
  remains, for 100 seeded closed Catmull–Rom curves (exact). A closed curve with a `Flat` or `Round` cap returns
  `err:geometry.curve_invalid` (exact).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, geo.seeded_closed_catmull_rom,
        holds(geo.valid_as(geo.closed_tube(C), Solid()))
        & holds(geo.vertex_count(geo.closed_tube(C)) == geo.ring_count(C) * geo.side_count_of(geo.closed_tube(C)))
        & holds(geo.triangle_count(geo.closed_tube(C)) == 2 * geo.ring_count(C) * geo.side_count_of(geo.closed_tube(C)))
        & holds(geo.wrap_quad_joins_last_ring_to_first(geo.closed_tube(C)))
        & holds(geo.boundary_edge_count(geo.closed_tube(C)) == 0))
    & all(C, geo.closed_curve_value, all(K, geo.cap_kind,
        holds(K == Flat() or K == Round())
        => holds(geo.tube_result(C, K) == Err("geometry.curve_invalid")))).
evidence := [sampled(gen.SeededClosedCatmullRom, 100), universal].
```

#### AC-GEO-044.4 — Closed frames close without a seam jump

- **Criterion:** For 200 seeded closed curves, after the twist correction the frame at the closing sample equals the frame
  at sample 0 within `1e-9` rad (approximate). The corner UV `v` of the wrap quad is `(ℓ(s_{n−1}) − ℓ(c_m)) / L_m` on ring
  `n−1` and `1` on ring `0` (band corner UV, above), so every `v` of the wrap quad lies in `[0, 1]` (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.seeded_closed_curve,
        holds(geo.frame_angle_between(geo.frame_at_closing_sample(C), geo.frame_at_sample(C, 0)) =< 1.0e-9)
        & all(K, u32,
            holds(geo.is_wrap_quad_corner_on_last_ring(C, K))
            => holds(geo.corner_v_of_tube(C, K) == (geo.arc_length_at_last_sample(C) - geo.arc_length_at_last_cut(C)) / geo.last_band_length(C)))
        & all(K, u32,
            holds(geo.is_wrap_quad_corner_on_first_ring(C, K))
            => holds(geo.corner_v_of_tube(C, K) == 1.0))
        & all(K, u32,
            holds(geo.is_wrap_quad_corner(C, K))
            => holds(0.0 =< geo.corner_v_of_tube(C, K) and geo.corner_v_of_tube(C, K) =< 1.0))).
evidence := sampled(gen.SeededClosedCurve, 200).
```

#### AC-GEO-044.5 — The end frame of an open tube is orthonormal

- **Criterion:** For 200 seeded open curves, the frame at the last sample satisfies `|N_{n−1}| = |B_{n−1}| = 1` and
  `N_{n−1} · T_{n−1} = 0` within `1e-12`, and `B_{n−1} = T_{n−1} × N_{n−1}` within `1e-12` (approximate). `T_{n−1}` equals the
  normalized last segment vector `X_{n−1} − X_{n−2}` within `1e-12` (approximate). The rotation bound of AC-GEO-044.1 holds at sample `n−1`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, geo.seeded_open_curve,
        holds(f64.abs(geo.v3_norm(geo.last_frame_normal(C)) - 1.0) =< 1.0e-12)
        & holds(f64.abs(geo.v3_norm(geo.last_frame_binormal(C)) - 1.0) =< 1.0e-12)
        & holds(f64.abs(v3.dot(geo.last_frame_normal(C), geo.last_frame_tangent(C))) =< 1.0e-12)
        & holds(geo.max_abs_component(v3.sub(geo.last_frame_binormal(C), v3.cross(geo.last_frame_tangent(C), geo.last_frame_normal(C)))) =< 1.0e-12)
        & holds(geo.max_abs_component(v3.sub(geo.last_frame_tangent(C), geo.normalized_last_segment(C))) =< 1.0e-12)
        & holds(geo.rotation_error_at_last_sample(C) =< 1.0e-6)).
evidence := sampled(gen.SeededOpenCurve, 200).
```

#### AC-GEO-044.6 — A cut at a regular sample fraction gives no zero-length segment

- **Criterion:** A straight open tube along `+X` of length `0.03 m` (so `n = ceil(0.03 / 0.01) = 3`), constant radius `0.01 m`,
  cut at `0.5`, `CapKind::Flat`, and `Tessellation::DEFAULT`, has the samples `s = {0, 0.5, 1}`, the sample at `0.5` being the cut.
  Each segment has length above `GEO_EPS_POS`. The tube has `S = 10` sides (`ceil(π / acos(0.95))`), so the mesh has
  `n·S + 2 = 32` vertices and `2S(n−1) + 2S = 60` triangles, two parts (`PartId` 0 and 1), and passes `check_mesh` as `Solid` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.tube_samples(geo.straight_tube_003()) == [0.0, 0.5, 1.0])
    & holds(geo.segment_length(geo.straight_tube_003(), 0) > limit.geo_eps_pos and geo.segment_length(geo.straight_tube_003(), 1) > limit.geo_eps_pos)
    & holds(geo.side_count_of(geo.straight_tube_003()) == 10)
    & holds(geo.vertex_count(geo.straight_tube_003()) == 32 and geo.triangle_count(geo.straight_tube_003()) == 60)
    & holds(geo.part_ids(geo.straight_tube_003()) == [0, 1])
    & holds(geo.valid_as(geo.straight_tube_003(), Solid())).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-GEO-044.7 — Corner UVs and triangle orientation of tubes

- **Criterion:** For 500 seeded tubes with 0 to 5 cuts, open with `Flat` or `Round` caps and closed with `CapKind::None`, every corner
  UV lies in `[0, 1]²`, the three corner `u` values of every band triangle lie within an interval of width `1/S` (exact), and every
  capped or closed tube passes `check_mesh` as `Solid`, which requires consistent winding and a positive signed volume (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, geo.seeded_tube_with_cuts_and_caps,
        all(K, u32,
            holds(K < 3 * geo.triangle_count(geo.tube_mesh(T)))
            => (holds(0.0 =< geo.corner_u(geo.tube_mesh(T), K) and geo.corner_u(geo.tube_mesh(T), K) =< 1.0)
                & holds(0.0 =< geo.corner_v(geo.tube_mesh(T), K) and geo.corner_v(geo.tube_mesh(T), K) =< 1.0)))
        & all(B, u32,
            holds(geo.is_band_triangle_of_tube(T, B))
            => holds(geo.triangle_u_spread(geo.tube_mesh(T), B) =< 1.0 / f64.of_int(geo.side_count_of(geo.tube_mesh(T)))))
        & holds(geo.valid_as(geo.tube_mesh(T), Solid()))).
evidence := sampled(gen.SeededTubeWithCutsAndCaps, 500).
```

## Algorithm: adaptive tube sampling

Let `L` be the arc length from the curve's `ArcLengthTable` (curves.md).

**Open curves.**
1. `n = clamp(ceil(L / TUBE_SAMPLE_LENGTH), 2, max_tube_samples)`. Place `n` samples at arc fractions `s_i = i/(n−1)` using
   `u_of_s`; add every cut fraction as an extra sample; remove each regular sample with `|s_i − c_j| < GEO_CUT_MIN_SPACING`
   for any cut `c_j` (the cut is kept); sort by `s`. Regular samples `0` and `1` are never removed, because cuts keep
   `GEO_CUT_MIN_SPACING` from them. `n` is the count after this step.
2. Refinement: for each interval `[s_i, s_{i+1}]` compute the curve point `M` at the arc midpoint `(s_i + s_{i+1})/2` and the
   midpoint `C` of the chord `X_i X_{i+1}`. If `|M − C| > ε` (`ε = max_chord_error`), insert `M`. Repeat full passes in index
   order until a pass inserts nothing.
3. Limit: an insertion that would make the sample count exceed `max_tube_samples` returns `err:geometry.limit_exceeded`.
   A partial result is never returned.

**Closed curves.**
1. `n = clamp(ceil(L / TUBE_SAMPLE_LENGTH), TUBE_CLOSED_SAMPLES_MIN, max_tube_samples)`. Place samples at `s_i = i/n` for
   `i = 0..n−1`. The point at `s = 1` is not produced: it is the point at `s = 0`. Add the cut fractions, remove regular samples
   within `GEO_CUT_MIN_SPACING` of a cut as for open curves, and sort.
2. Refinement as for open curves, with the wrap interval `[s_{n−1}, 1)`, whose arc midpoint is `((s_{n−1} + 1)/2) mod 1` and
   whose chord is `X_{n−1} X_0`.
3. The limit rule is the same.

Each pass is in index order, so the result is deterministic.

## Algorithm: rotation-minimizing frames (double reflection, closed-loop twist)

Following Wang, Jüttler, Zheng and Liu (2008), *Computation of Rotation Minimizing Frames*, ACM TOG 27(1), article 2.

1. Tangents: for `i = 0..n−2`, `T_i = normalize(X_{i+1} − X_i)`, the tangent of segment `i`, so `T_0` is the tangent of segment 0.
   For an open curve, `T_{n−1} = T_{n−2}`, the tangent of the last segment, because no segment follows the last sample. For a
   closed curve, `T_{n−1} = normalize(X_0 − X_{n−1})`, the closing segment (step 3 gives `T_n = T_0`). Initial normal: let `a` be the world
   axis whose component of `T_0` is smallest in absolute value (ties `x`, then `y`, then `z`); `N_0 = normalize(T_0 × a)`,
   `B_0 = T_0 × N_0`.
2. For `i = 0..n−2`: `v1 = X_{i+1} − X_i`, `c1 = v1·v1`, `r_L = N_i − (2/c1)(v1·N_i) v1`, `T_L = T_i − (2/c1)(v1·T_i) v1`;
   `v2 = T_{i+1} − T_L`, `c2 = v2·v2`; if `c2 > GEO_FRAME_TANGENT_MIN_SQ` then `N_{i+1} = r_L − (2/c2)(v2·r_L) v2`, else
   `N_{i+1} = r_L`. Normalize `N_{i+1}`; `B_{i+1} = T_{i+1} × N_{i+1}`.
3. **Closed curves only.** Propagate once more across the closing segment (`X_n = X_0`, `T_n = T_0`) to obtain `N_n`. The
   twist angle is `θ = atan2((T_0 × N_n) · N_0, N_n · N_0)`, the signed angle carrying `N_n` onto `N_0` about `T_0`. Replace
   each frame by `N̂_i = cos(θ s_i) N_i + sin(θ s_i) B_i` and `B̂_i = T_i × N̂_i`, where `s_i` is the arc fraction of sample
   `i`. The twist is distributed linearly in arc length (Wang et al. 2008). After the correction `N̂_n` equals `N_0` to
   rounding (AC-GEO-044.4).

```noema tube.frame_step
def tube.reflect :: vec3 -> vec3 -> f64 -> vec3.
tube.reflect(W, V, C) := vec3.sub(W, vec3.scale(V, (2.0 / C) * vec3.dot(V, W))).
def tube.next_normal :: vec3 -> vec3 -> vec3 -> vec3 -> vec3 -> vec3.
tube.next_normal(Xi, Xj, Ti, Tj, Ni) :=
    V1 is vec3.sub(Xj, Xi), C1 is vec3.dot(V1, V1),
    RL is tube.reflect(Ni, V1, C1), TL is tube.reflect(Ti, V1, C1),
    V2 is vec3.sub(Tj, TL), C2 is vec3.dot(V2, V2),
    vec3.normalize(( C2 > limit.geo_frame_tangent_min_sq -> tube.reflect(RL, V2, C2) ; RL )).
def tube.twist :: vec3 -> vec3 -> vec3 -> f64.
tube.twist(T0, Nn, N0) := trig.atan2(vec3.dot(vec3.cross(T0, Nn), N0), vec3.dot(Nn, N0)).
def tube.twisted_normal :: f64 -> f64 -> vec3 -> vec3 -> vec3.
tube.twisted_normal(Theta, S, N, B) := vec3.add(vec3.scale(N, trig.cos(Theta * S)), vec3.scale(B, trig.sin(Theta * S))).
```

The block is steps 2 and 3 of the algorithm for one segment, in `f64`. `tube.reflect` is `W - (2 / C)(V . W) V`, written as the scalar `(2.0 / C) * (V . W)` and then one scalar-vector product, then one subtraction; `tube.next_normal` is `N_{i+1}` with `T_L = tube.reflect(T_i, v1, c1)` and `r_L = tube.reflect(N_i, v1, c1)`, the second reflection skipped when `c2 <= GEO_FRAME_TANGENT_MIN_SQ`, then normalized. `dot` and `cross` are those of `vectors-transform.md`; `atan2`, `cos` and `sin` are `eidovra_math::trig`. The domain is `c1 > GEO_EPS_POS^2`, which the curve check before step 2 guarantees. The products associate as the block writes them: `(2.0 / C) * (V . W)`, then one scalar-vector product; `normalize` is the componentwise division by `length` (a division, not a multiplication by the reciprocal), under the float rule of `traceability/mechanical-forms.md` section 2.

All operations are arithmetic except `atan2`, `cos` and `sin`, which come from `eidovra_math::trig`. The second
reflection is skipped when `c2 ≤ GEO_FRAME_TANGENT_MIN_SQ`. Before step 2, if `|X_{i+1} − X_i| ≤ GEO_EPS_POS` for any segment
(two samples that are distinct in arc fraction can still map to one point on a very short tube), the tessellation returns
`err:geometry.curve_invalid`. Hence `c1 > GEO_EPS_POS²` in step 2, and no division by zero occurs.

## Mathematical semantics

- A closed tube with `n` rings is a torus-like loop: the wrap quad is an ordinary band quad after the frame correction and
  the UV unwrap of `v`.
- The sagitta bound of the rings is the sagitta of the section polygon of REQ-GEO-041 (shapes.md).

## Error behaviour

| Case | Code |
|---|---|
| Invalid curve, closed curve with a flat or round cap, two identical consecutive curve points | `err:geometry.curve_invalid` |
| Cut closer than `GEO_CUT_MIN_SPACING` to an end or to another cut | `err:geometry.parameter_out_of_range` |
| More than `MAX_TUBE_CUTS` cuts; sample limit exceeded; required sides or bands above their cap | `err:geometry.limit_exceeded` |
| Tube radius or profile sample outside `[SHAPE_DIM_MIN, SHAPE_DIM_MAX]` | `err:geometry.radius_invalid` |

## Edge cases

- A closed tube with zero cuts has one part (`PartId(0)`), which contains the seam.
- A closed tube whose curve has fewer than `TUBE_CLOSED_SAMPLES_MIN` samples after clamping is impossible: the clamp
  lower bound is 3.
- A closed tube with a cut at `c_1`: part `0` covers `[0, c_1)` and part `1` covers `[c_1, 1)` including the seam.

## Resource constraints

- Samples `n ≤ MAX_TUBE_SAMPLES = 4 096`, sides `S ≤ 256`, bands `B ≤ 256`.
- Vertex counts as stated under REQ-GEO-044; the largest predicted count is about `1.3 × 10⁶` (`n·S` plus round caps),
  checked against `MAX_MESH_VERTICES` before writing.

## Platform considerations

`cos`, `sin`, `atan2`, `acos` are from `eidovra_math::trig`; `ceil` and `floor` are exact. Output is bit-identical across targets.

## Security considerations

Tube payloads are untrusted. Curve validity, cut and profile checks run before sampling, and the predicted counts are
checked before allocation.

## Explicit non-responsibilities

- Tubes with a radius above the curvature radius of their spine are not checked for geometric self-overlap (shapes.md).
- Variable-section tubes beyond the three radius profiles are not provided.

## References

- Wang, Jüttler, Zheng and Liu, *Computation of Rotation Minimizing Frames*, ACM TOG 27(1), 2008, DOI 10.1145/1330511.1330513,
  https://doi.org/10.1145/1330511.1330513. The DOI resolver returned HTTP 403 when fetched in this revision, so the citation is
  taken from the earlier specification and not re-verified.
