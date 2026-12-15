# Determinism boundary

Owner: PHY. Contract basis: `architecture/contracts.md` §2 (rules 5–7), §10 (numerics), §12 (randomness), §14 (jobs). Decisions:
ADR-0604 (recordings reproduce exactly by replay), ADR-0601 (single-threaded solver), ADR-0015 (emitted Rust and reference machine),
ADR-0016 (CPU domain state), ADR-0621 (encodings and hashes). Requirements: REQ-PHY-019, REQ-PHY-020, REQ-PHY-021. Invariants:
INV-PHY-006 to INV-PHY-008.

## 1. What is deterministic

For a fixed `SimState` value and a fixed ordered list of `SimInput` values per step, `sim_step` returns the same state and the
same events on every supported target: native x86-64, native aarch64 and wasm32. The same statement holds for a `build_sim` call
with the same `BuildInput`. This is the boundary. Everything inside it is in the functional core; the vegetation and water fields are
part of the boundary and are computed on the CPU only (ADR-0619). The GPU samples their results and computes nothing (`recording-modes.md` §6).

PHY is emitted by Noema from its definitions (ADR-0015). Purity, totality and the absence of hidden state are guaranteed by Noema's kernel
for the emitted code. The statements of this file are therefore claims that Noema's reference machine and the emitted Rust agree
(§6), and the lints of §2 are a regression check on the emitted Rust, not the primary enforcement.

## 2. Arithmetic rules

1. Every continuous quantity is `f64` (contracts §10.1). No `f32` appears in PHY state or in the step.
2. The step uses only correctly rounded IEEE operations: `+`, `−`, `×`, `÷`, `sqrt`, comparisons, conversions between integers
   and `f64` (contracts §10.2). `f64::mul_add`, `f64::powi`, `f64::powf`, `f64::hypot`, `f64::exp`, `f64::ln` and every other
   method not listed here are forbidden in PHY code. The regression lint `clippy::disallowed_methods` checks the emitted Rust for the
   list (`performance.md` §5).
3. Transcendental functions are limited to exactly two: `atan2` (`constraints.md` §3.3, §3.5, §3.7, §3.8) and `tan`
   (`constraints.md` §3.8). `acos` is not used. Both come from the elementary function library that Noema defines
   (contracts §10.3, Noema WG-6582), never from `std` and never from a platform libm. Each has agreement evidence against
   Noema's reference machine, and these two functions are the only non-correctly-rounded operations of the step.
4. `floor` and `fract` are exact (IEEE roundToIntegral), allowed.
5. Integer-to-float conversion is exact for values below `2^53`. Every index used by PHY is below `MAX_PARTICLES` or `MAX_FIELD_CELLS`
   or a step count below `2^53`, so conversion is exact.
6. Float comparisons use `<`, `<=`, `>`, `>=`, `==` on finite values. Sorting uses `f64::total_cmp`.
7. Division by a value that may be zero is guarded by an exact comparison with `0.0` before the division, as the formulas state.
8. Normalisation: `normalize(v) = v / sqrt(v · v)`. Used only where `v · v >= 1e-24` is checked first; otherwise the caller skips
   and counts one degenerate projection (`solver.md` §6).
9. `-0.0` and `+0.0` compare equal and are normalised to `+0.0` when encoded (`encoding.md` §1); the state itself keeps the value the
   arithmetic gave.

## 3. Ordering

1. Every loop of the step iterates a `Vec` in index order, or a sorted `BTreeMap`/`OrdMap`. No `HashMap`, `HashSet` or other
   hash-ordered container is read by the step, the build or the hash. (contracts §2 rule 7)
2. Sums over lists are the core's `fixed_tree_reduce` over the list in index order (contracts §10.5, ADR-1065). Force accumulation
   order is `forces-fields.md` §8.
   A fixed-size dot product of three components is `(x·x + y·y) + z·z`, each product and each sum one binary64 operation (the float rule of `traceability/mechanical-forms.md` section 2).
3. Constraint projection order is `solver.md` §3. Contact projection order is manifold order within pairs and pair order (`colliders.md` §3.2).
4. Body and particle order is build order (`solver.md` §4). Build order is the sorted order of `sim-state.md` §4.2.
5. Events are emitted in the order their sources are processed.
6. The broad phase returns pairs sorted by `(i, j)` (`colliders.md` §3.2) regardless of the sweep's internal order.
7. Tie-breaks everywhere are the lower index, stated at the point of use.

## 4. State hash

`state_hash(state) : ContentHash` is the content hash of the canonical encoding of `SimState` (`encoding.md` §2, tag `0x01`):

```
state_hash(s) = blake3::derive_key("eidovra.phy.state.v1", encode(s))      (ADR-0621; ruling R3.1)
```

The encoding is framed and version 1 (`encoding.md` §1). Changing it is an ADR-level change and bumps the format version. The hash covers
every field of `SimState` (`sim-state.md` §2), in the order of `encoding.md` §2 row `0x01`: `config`, `step`, `particles`, `rigids`,
`constraints` (every field of `ConstraintState`, with `lambda` and `max_force` as `f64`), `colliders` (every field of `ColliderState`,
`shape` through `base_world`; a collider has no authored id in the state, its identity is the `collider_ids` map), `tick_accounted`,
`bodies`, `collider_ids`, `anchor_ids`, `anchor_targets`, `anchor_rest`, `driver_targets`, `trigger_overlaps`, `fields`, `applied` and
`diagnostics`. The hash is the input of the checkpoint records of `recording-modes.md` §2. The encodings of the other hashed or stored
types (`SimRecording`, `BakedChannels`, `PhysicalDescription`, `PhysicsDefaults`) are in `encoding.md`, each with its own domain. The
listing `RecordingEntry` (`encoding.md` row `0x06`) is not hashed.

The project-level state hash of replay and undo is VER's (ADR-1109); this hash covers the simulation state only.

## 5. Non-finite values

No NaN or infinity is stored in `SimState` (contracts §10.4). After each substep the solver checks every position, velocity,
orientation component, quaternion norm, multiplier and field value; a non-finite value returns `err:sim.nonfinite_state` for the step
and the caller's state is unchanged. Inputs with non-finite numbers are rejected before the step (`errors.md`).

## 6. Conformance

- A fixed set of scenes (`tests.md`: TEST-PHY-040 to TEST-PHY-044, TEST-PHY-114 to TEST-PHY-119; scenes G1 to G11) is run on native
  x86-64, native aarch64 and wasm32. The state hash after each scene's last step must equal the golden hash of that scene.
- The golden hash of a scene is produced by Noema's reference machine on the same definitions (ADR-0015), and the emitted Rust must
  agree with it on every target. The conformance harness of VER compares the three targets with each other and with the golden hash. A
  mismatch on any target fails the gate.
- Golden scenes cover every constraint kind and every body kind that a brief scene uses: G1 and G2 (distance and friction), G3 (vegetation
  field), G4 (water and kinematic body), G5 (bush and kinematic capsule), G6 (sphere on heightfield), G7 (stored recording, reloaded and
  baked), G8 (articulated hinge, ball and cone-twist with angular limit), G9 (dihedral cloth), G10 (driven tail), G11 (trigger ellipsoid
  and convex hull). AC-PHY-019.1 maps to all eleven.

## 7. Randomness

The only randomness of PHY is the gust noise, which is a pure function of `Seed`, position and time (`forces-fields.md` §3). No
step consults OS entropy, a clock or a global generator. Seeds are derived only through `Seed::derive` with a `StreamKey` built by
`StreamKey::new` (ARCH `architecture/seeds.md`, ADR-0112).

## 8. Time

`t = n / step_rate` and substep times `(n + j/substeps) / step_rate` are computed from the integer step index and substep index with
the operations of `dimensionality-units.md` §3.1. Wall-clock time never enters the state (contracts §8). A `Tick` timestamp enters the
core only as the owed step count of `sandbox-control.md` §1, computed with integer accounting (ADR-0616). The core applies the count as an
explicit `sim.step` command, which is recorded, so a replay does not depend on the clock.

## 9. Threads

The solver of one simulation is single-threaded (`solver.md` §8). Independent simulations and independent jobs may run on different
threads; their results do not interact.

## 10. Errors

Determinism violations are not reachable through the API: a failed conformance check is a test failure, and a non-finite value is an
error value (§5), never a silent difference.
