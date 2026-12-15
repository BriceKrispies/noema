# Performance scaling, LOD and budgets

Owner: PHY. Requirements: REQ-PHY-041. Limits that bound these costs are in `sim-state.md` §8. Budgets are requirements the
PERF owner measures (`performance/`); this file states what PHY guarantees and how the cost scales.

## 1. Cost model

Per step, with `P` particles, `R` rigid bodies, `K` constraints (all kinds, including generated), `C` colliders, `Q` contact points
and `S = substeps`, `I = solver_iterations`:

| Phase | Cost |
|---|---|
| Inputs | `O(|inputs|)` |
| Broad phase (sweep and prune) | `O(C log C + k)`, `k` = overlapping X-intervals (`colliders.md` §3.2) |
| Narrow phase | `O(pairs)`; each GJK pair costs at most `GJK_MAX_ITER` support evaluations plus `EPA_MAX_ITER` faces |
| Substep projection | `O(S · I · (K + Q))` |
| Velocity, damping, clamp | `O(S · (P + R))` |
| Fields | `O(S · (cells + colliders · cells_under_collider))` for vegetation; `O(S · cells)` for water |
| Hash (`determinism.md` §4) | `O(state bytes)`, only at checkpoints and when requested |

Memory (layout estimates from the field types at `f64` width, excluding allocator overhead): particle state is 64 bytes
(`bodies.md` §3.1); a rigid state is 136 bytes (`bodies.md` §3.2); a constraint state is about 120 bytes (`sim-state.md` §2). Recording frames add `24 · P + 56 · R` bytes per step (`recording-modes.md` §3.1).

## 2. Inline and job execution

- A command that advances the simulation runs its steps **inline** when the step count is `<= INLINE_STEP_LIMIT` (5) and the
  simulation has at most `INLINE_PARTICLE_LIMIT = 4096` particles and `INLINE_CONSTRAINT_LIMIT = 16384` constraints. Inline
  execution keeps `transition` fast for interactive use (contracts §4).
- Any other step count, or a larger simulation, runs as `Effect::Job` with `JobKind::SimRun` (ARCH `effects-jobs.md` §3.2). The
  job's input is the `SimState` (or `SimRecording` start) by content hash and the step inputs; its output is the final state, the
  events and, when requested, the recording. Progress is reported between steps (contracts §14).
- Inline and job execution give identical results (same functions, `determinism.md` §1).

## 3. Scaling and LOD

| Tier | Entities | Cost per cell or blade | Where used |
|---|---|---|---|
| Field | one vegetation cell per patch of blades | `O(1)` per cell per substep | large repeated vegetation (grass), brief section 13 |
| Hero | one 3-particle chain per blade, at most `MAX_HERO_BLADES = 256` | `O(3 · S · I)` per blade | close-up grass in the sandbox |
| Chain | branches, hair, tails, vines as chains | `O(n · S · I)` per chain | trees, bushes, characters |
| Cloth | one particle per vertex | `O(V · S · I)` | cloth, as authored |

- Choosing the tier per asset instance is ENV's LOD policy (`environments/`). PHY supplies the tiers; ENV selects them. A field tier
  and a hero tier of the same patch must not both be active in one simulation (a build error, `err:physics.invalid_parameter` with
  `path` `displacement_fields`), so the blades are not counted twice.
- Field cost does not depend on the number of blades: a patch of `128 × 128` cells costs the same whether the blades number 16 thousand
  or 160 thousand, which is the scaling that makes grass practical (ADR-0605).

## 4. Budgets

These are the requirement values. PERF measures them with the fixed reproducible scenes of `tests.md` TEST-PHY-050 to TEST-PHY-052
(`perf-regression`).

| Scene | Content | Budget |
|---|---|---|
| Scene A (vegetation) | one tree of about 40 chain particles per branch, 20 branches of 8 particles, one bush of 12 chains of 8 particles, 256 hero blades of 3 particles, one `128 × 128` vegetation field, one character with 4 capsule colliders | step time at most `1.5 ms` on the reference machine (x86-64, single thread), at the default config |
| Scene A build | the same | build at most `50 ms` |
| Scene B (large) | `65536` particles, `262144` constraints, 1024 colliders | step time at most `60 ms`, run as a job |
| Inline command | 5 steps of scene A (`INLINE_STEP_LIMIT`) | at most `8 ms` total inside the command (5 × 1.5 ms = 7.5 ms) |

The reference machine and its single-thread measurement are defined by PERF. The budgets are constraints on the solver's design
and implementation; a regression beyond a budget fails the gate.

## 5. Lints and single-thread discipline

- `clippy::disallowed_methods` lists the forbidden methods of `determinism.md` §2 for the `eidovra-physics` crate.
- No parallel iterator (`rayon` or equivalent) appears in the crate's step, build, broad phase, narrow phase or hash. Parallelism is
  across independent simulations and jobs only (`solver.md` §8).
- Allocation: the step reuses the per-substep scratch buffers owned by the step call; the scratch is not part of `SimState`
  and is not observable. Buffers are sized from the counts of the input state.

## 6. Caching and incremental recomputation

- The build result is cached in `derived` under the content hash of its `BuildInput` (ARCH `incremental-computation.md`). An
  unchanged authored asset does not rebuild.
- A recording is cached under its `hash` (`recording-modes.md` §2). A bake is cached under the pair of recording hash and selection hash
  (`recording-modes.md` §4.2).
- An authored edit of one body invalidates only the build of its asset; other assets' simulations are unaffected.

## 7. GPU previews

- The GPU renders the vegetation and water previews (`rendering/`, ADR-0416) from field values computed on the CPU (ADR-0619). The field update is a per-cell operation with no
  inter-cell dependency within a substep except the water Laplacian, which reads the previous substep's values; this is the only
  reason the GPU path needs two buffers.
- GPU previews are not part of the determinism boundary. Their values are the CPU values after the ADR-0016 quantization boundary, with no
  tolerance (ADR-0619, `recording-modes.md` §6).
