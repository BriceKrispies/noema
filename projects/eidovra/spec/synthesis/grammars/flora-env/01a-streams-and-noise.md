# 01a — Streams, seeds and value noise (moved from 01 §4)

This file holds the stream, seed and noise rules that every domain grammar in this directory uses. It is the former
`01 §4`; the section numbers `4.1` to `4.4` are kept so that existing references remain valid, and `01 §4` now points
here.

## 4.1 Stream key format

Every random draw in this directory uses a stream derived from the plan seed. The stream key is a `StreamKey`
(contracts §12) built by this rule:

```
key = "grm." <kind> "." <stage> "." <local>
```

where `<kind>` is the lowercase kind name from `01 §1.1` (for example `tree`), `<stage>` is the snake-case stage name
(`skeleton`, `foliage`, ...), and `<local>` is a stream name chosen by the stage document. Local names are lowercase
ASCII `[a-z][a-z0-9_.]*`.

Notation used by every kind document. For the stage `stage` and the local name `local` of the current stage,
`S(stage, local)` is the stream `member_seed.derive(&StreamKey("grm." ++ kind ++ "." ++ stage ++ "." ++ local))`,
where `member_seed` is the seed of §4.2. A kind document writes `S(skeleton, attractors)` for the attractor stream of
a tree. There is no second derivation step.

A part with semantic key `k` and ordinal `o` (`01 §5.2`) draws from the part stream
`S(stage, local).derive(&StreamKey(k ++ "#" ++ decimal(o)))`, and `index` counts draws within that part, starting at 0.
A stream draw is always `draw_unit_f64(stream, index)` (contracts §12).

Stability rule: changing one parameter of one part changes only the draws of that part. Adding or removing a sibling
with the same semantic key shifts the ordinals of the later siblings (`01 §5.2`), so their part streams change; EDIT
treats the shifted parts as conflicts (`01 §5.2`). Parts with other semantic keys are unaffected.

## 4.2 Variant streams

A family member has `run.ordinal_base` set by SYN. `member_seed` is
`run.seed.derive(&StreamKey("grm.variant." ++ decimal(ordinal_base)))`. A member with `ordinal_base == 0` uses
`member_seed = run.seed` unchanged, so a single asset is stable when a family is later created around it.

## 4.3 Value noise primitive

Used by 04 (rock displacement) and 05 (terrain relief). It is defined once here, in the form of ADR-0252 (the lattice
hash is `draw_u64` chained over the lattice coordinates, contracts §12). No other hash is used.

Lattice hash. For a stream seed `s: u64` and integers `i, j, k` (two's complement, cast to `u64`):

```
h1         = draw_u64(Seed(s),  i as u64)     // contracts §12: SplitMix64 finalizer of s + i * 0x9E37_79B9_7F4A_7C15
h2         = draw_u64(Seed(h1), j as u64)
h3         = draw_u64(Seed(h2), k as u64)
lattice(i, j, k) = 2.0 * ((draw_u64(Seed(h3), 0) >> 11) as f64 * 2^-53) - 1.0    // in [-1, 1)
```

For 2D use the same chain with `k` omitted: `h2 = draw_u64(Seed(h1), j)` and `lattice(i, j) = lattice value of h2`
computed as above with `h2` in place of `h3`.

Interpolation. Let `fx = x - floor(x)` (and likewise `fy`, `fz`), `u(t) = t^3 * (t * (6t - 15) + 10)`. Trilinear:
`value3(x, y, z) = lerp over the 8 corners (i + a, j + b, k + c), a,b,c in {0,1}` of `lattice`, weighted by `u(fx)`
(and likewise for the other axes), where `lerp(p, q, w) = p + (q - p) * w`. Bilinear is the 2D form. The corner order is
`a` outermost, then `b`, then `c`; the arithmetic order is fixed so the result is bit-identical.

Fractal sum for `N` octaves with lacunarity `L` and gain `G`:
`n(x) = (sum over o in 0..N of G^o * value(x * L^o + offset_o)) / (sum over o in 0..N of G^o)`, where `offset_o` is three
draws `draw_unit_f64(S(...), 3o + d) * 256.0` (d = 0, 1, 2) from the caller's stream. The result lies in `[-1, 1]` because
every `|value| <= 1`.

`L^o` and `G^o` are computed by repeated multiplication, not `powf`. The output is finite for finite inputs: the
denominator is at least 1 because `G^0 = 1`.

Bound: `N` is at most 8 (1..8 in every table). No other noise primitive exists in the grammars.

## 4.4 Shared floating-point rules

Every stage uses only the operations allowed by contracts §10.2 and the `eidovra-math` wrapper of contracts §10.3 for
transcendental functions. `sqrt` is correctly rounded and allowed directly. No stage calls `mul_add`. Exact orientation
signs for planar predicates use the error-free transformation form of `05 §2.1`, which needs only `+ - *`.

## References

- Shewchuk, "Adaptive Precision Floating-Point Arithmetic and Fast Robust Geometric Predicates", Discrete & Computational
  Geometry 18(3), 1997, DOI 10.1007/PL00009321. Exact `orient2d` sign by expansion arithmetic (`05 §2.1`).
- ADR-0252 (gradient noise and lattice hash), `decisions/ADR-0252.md`.
