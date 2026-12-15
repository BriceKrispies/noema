# Tests

Owner: PHY. Every acceptance criterion and invariant of PHY is verified by at least one test below. Test ids are `TEST-PHY-NNN`.
Stacked-change rules apply: changes are checked cheaply (compile, lint); suites run once on the stacked result, with the
job cap of the repository (`CARGO_BUILD_JOBS` and `RUST_TEST_THREADS` at most 2 for routine runs).

## 1. Unit, property and numerical tests

### TEST-PHY-001 — Dimension and axis-separation tests

- **Verifies:** AC-PHY-001.1, AC-PHY-001.2
- **Method:** static-analysis of the public signatures; unit test of the axis-separation run (exact `f64` equality).

### TEST-PHY-002 — Polygon validation property test

- **Verifies:** AC-PHY-002.1
- **Method:** property test over generated polygons against the rule of `colliders.md` §1.

### TEST-PHY-003 — Flat disc rests on a plane

- **Verifies:** AC-PHY-002.2
- **Method:** numerical scene: a disc of radius 0.1 m dropped from 0.5 m onto a plane; centre height read at 2 s.

### TEST-PHY-004 — Time base exhaustive test

- **Verifies:** AC-PHY-003.1, AC-PHY-003.2
- **Method:** exhaustive over `step_rate` `30..=1000` and `substeps` `1..=16` (bit equality of `h`), and over steps `0..=10000` (bit equality of the time).

### TEST-PHY-005 — Entity count property test

- **Verifies:** AC-PHY-004.1
- **Method:** property test over 500 generated assets against the table of `bodies.md` §3.

### TEST-PHY-006 — Beam chain bending compliance is derived or refused

- **Verifies:** AC-PHY-004.2
- **Method:** unit test: a `BeamChain` with `bending_compliance = None` builds with the §6.1 value (bit equality), and one with `-1.0` yields the error code and `path` of AC-PHY-004.2.

### TEST-PHY-007 — Primitive volumes against closed forms

- **Verifies:** AC-PHY-005.1
- **Method:** numerical comparison of computed volumes with the closed forms, 1000 random primitives, relative tolerance `1e-9`.

### TEST-PHY-008 — Infinite volume and non-static plane rejection

- **Verifies:** AC-PHY-005.2, AC-PHY-006.2
- **Method:** unit tests, one case per rule.

### TEST-PHY-009 — Collider validation property test

- **Verifies:** AC-PHY-006.1
- **Method:** property test over 10,000 random shape payloads.

### TEST-PHY-010 — Candidate pair exhaustive test

- **Verifies:** AC-PHY-007.1
- **Method:** exhaustive over owner-kind combinations and masks of the 4-bit layer set, compared with the rule relation.

### TEST-PHY-011 — Trigger scene test

- **Verifies:** AC-PHY-007.2
- **Method:** integration: a sphere through a trigger box, with and without the trigger; event counts and bit-equal velocities.

### TEST-PHY-012 — Sweep equals brute force

- **Verifies:** AC-PHY-008.1
- **Method:** property test over 1000 random scenes of up to 300 colliders against an all-pairs reference.

### TEST-PHY-013 — Input permutation invariance of pairs

- **Verifies:** AC-PHY-008.2, INV-PHY-003
- **Method:** property test over 100 permutations of the input list with ids fixed.

### TEST-PHY-014 — Analytic sphere and capsule separations

- **Verifies:** AC-PHY-009.1
- **Method:** numerical comparison with a sampled and ternary-refined reference, 10,000 random pairs, tolerance `1e-9` m.

### TEST-PHY-015 — Box penetration against separating-axis reference

- **Verifies:** AC-PHY-009.2
- **Method:** numerical comparison of EPA depth and normal with a SAT reference, 10,000 overlapping box pairs.

### TEST-PHY-016 — GJK and EPA caps

- **Verifies:** AC-PHY-009.3
- **Method:** unit test with instrumented iteration counters over 10,000 random pairs.

### TEST-PHY-017 — Manifold size and spacing property test

- **Verifies:** AC-PHY-010.1
- **Method:** property test over 10,000 random contact pairs.

### TEST-PHY-018 — Resting box manifold

- **Verifies:** AC-PHY-010.2
- **Method:** numerical scene: a box of half extent 0.1 m on a plane for 2 s; manifold count and separations.

### TEST-PHY-019 — Step counting and clock independence

- **Verifies:** AC-PHY-011.1
- **Method:** integration: two sessions with the same step counts and different tick timestamps, equal hashes after 1000 steps.

### TEST-PHY-020 — Free fall against the discrete scheme

- **Verifies:** AC-PHY-011.2
- **Method:** numerical scene: one particle from rest for 1 s at rate 120 with 4 substeps.

### TEST-PHY-021 — Single distance projection

- **Verifies:** AC-PHY-012.1
- **Method:** numerical: 10,000 random two-particle configurations, one substep, one iteration.

### TEST-PHY-022 — Multiplier reset property test

- **Verifies:** AC-PHY-012.2
- **Method:** property test with instrumented substeps of a 200-constraint scene over 1000 steps.

### TEST-PHY-023 — Hard distance property test

- **Verifies:** AC-PHY-013.1
- **Method:** property test over random scenes, `|distance − rest| <= 1e-9` after every step.

### TEST-PHY-024 — Spring static deflection

- **Verifies:** AC-PHY-013.2
- **Method:** numerical scene: `k = 200` N/m, `F = 2` N, deflection within 1% after 3 s.

### TEST-PHY-025 — Anchor pin property test

- **Verifies:** AC-PHY-013.3
- **Method:** property test: 100 random anchor target moves, pin error after every step.

### TEST-PHY-026 — Angular limit scene

- **Verifies:** AC-PHY-013.4
- **Method:** numerical: driven swing of 2000 steps with `[-0.5, 0.5]` rad limits.

### TEST-PHY-027 — Dihedral gradient finite-difference test

- **Verifies:** AC-PHY-013.5
- **Method:** numerical: 10,000 random quadruples, central differences with step `1e-7` m, relative error `1e-6`.

### TEST-PHY-028 — Bending recovery scene

- **Verifies:** AC-PHY-013.6
- **Method:** numerical: straight chain perturbed by 1 cm at the midpoint, 2 s, second differences within `1e-4` m.

### TEST-PHY-029 — Breaking at the threshold

- **Verifies:** AC-PHY-014.1
- **Method:** integration: a distance constraint loaded by `2F` over 100 random loads; break step and `alive` flag.

### TEST-PHY-030 — Breaking replays identically

- **Verifies:** AC-PHY-014.2
- **Method:** replay of 1000 random breaking recordings; break steps and forces compared.

### TEST-PHY-031 — Penetration after drops

- **Verifies:** AC-PHY-015.1
- **Method:** numerical: 10,000 random box drops onto a plane, deepest penetration after 2 s.

### TEST-PHY-032 — Sliding friction deceleration

- **Verifies:** AC-PHY-015.2
- **Method:** numerical: box sliding on a plane with combined dynamic friction 0.4 for 1 s.

### TEST-PHY-033 — Restitution threshold

- **Verifies:** AC-PHY-015.3
- **Method:** unit test: rebound at approach speeds 0.1 and 1.0 m/s.

### TEST-PHY-034 — Linear damping factor

- **Verifies:** AC-PHY-016.1
- **Method:** unit test: velocity after `N` substeps against `v0 / (1 + h c)^N`, relative `1e-12`.

### TEST-PHY-035 — Elastic recovery of a beam

- **Verifies:** AC-PHY-016.2
- **Method:** numerical: the beam of `models.md` §10 released, `e(t) <= 0.02 e(0)` within 3 s.

### TEST-PHY-036 — Stability classification property test

- **Verifies:** AC-PHY-017.1
- **Method:** property test over 10,000 random vegetation and water configurations.

### TEST-PHY-037 — Speed clamp property test

- **Verifies:** AC-PHY-017.2
- **Method:** property test with instrumented clamp events over 1000 steps of a high-energy scene.

### TEST-PHY-038 — Constraint insertion-order property test

- **Verifies:** AC-PHY-018.1
- **Method:** property test: 100 permutations, hash after 500 steps.

### TEST-PHY-039 — Determinism lint

- **Verifies:** AC-PHY-019.2
- **Method:** static-analysis: `clippy::disallowed_methods` over `eidovra-physics`, zero violations.

### TEST-PHY-040 — Golden scene G1: free fall and distance chain

- **Verifies:** AC-PHY-019.1
- **Method:** conformance: 240 steps of a chain of 8 particles under gravity, pinned at the top; the hash equals the golden hash on native x86-64, native aarch64 and wasm32.

### TEST-PHY-041 — Golden scene G2: box on plane with friction

- **Verifies:** AC-PHY-019.1
- **Method:** conformance: 480 steps of a box with an initial horizontal velocity on a plane; golden hash on all three targets.

### TEST-PHY-042 — Golden scene G3: vegetation field with wind gusts

- **Verifies:** AC-PHY-019.1
- **Method:** conformance: 480 steps of a `64 × 64` vegetation field under a seeded gust field; golden hash on all three targets.

### TEST-PHY-043 — Golden scene G4: water with pokes and a moving body

- **Verifies:** AC-PHY-019.1
- **Method:** conformance: 480 steps of a `64 × 64` water field with two pokes and one kinematic body; golden hash on all three targets.

### TEST-PHY-044 — Golden scene G5: bush and kinematic capsule

- **Verifies:** AC-PHY-019.1
- **Method:** conformance: 600 steps of a bush of 12 chains with a kinematic capsule moved through it; golden hash on all three targets.

### TEST-PHY-046 — Input order in one step

- **Verifies:** AC-PHY-020.1
- **Method:** unit test over 1000 random impulse pairs, bit-equal reference sums in list order.

### TEST-PHY-047 — Inline and job agreement

- **Verifies:** AC-PHY-020.2
- **Method:** integration: 100 random scenes, 40 steps inline in 8-step commands versus one job.

### TEST-PHY-048 — Non-finite injection fuzzing

- **Verifies:** AC-PHY-021.1
- **Method:** fuzz: 10,000 generated NaN and infinity injections into all numeric inputs and authored payloads; every one an error, state hash unchanged.

### TEST-PHY-049 — Gravity and drag

- **Verifies:** AC-PHY-022.1, AC-PHY-022.2
- **Method:** numerical free-fall velocity check and unit test of the drag decay formula.

## 2. Wind, fields, vegetation and water tests

### TEST-PHY-050 — Scene A performance and build

- **Verifies:** AC-PHY-041.1, AC-PHY-041.3
- **Method:** perf-regression: scene A (`performance.md` §4) step time over 1000 steps and build time, on the reference machine.

### TEST-PHY-051 — Field cell-update counter

- **Verifies:** AC-PHY-041.2
- **Method:** unit test: the cell-update counter of a field equals `nx · nz` per substep for 100 configurations with varied blade counts.

### TEST-PHY-052 — Preview fidelity

- **Verifies:** AC-PHY-037.3
- **Method:** numerical: GPU-sampled field values compared with canonical values for the scenes G3 and G4 (`recording-modes.md` §6), with equality of the quantized integer values (no tolerance, ADR-0016).

### TEST-PHY-053 — Wind is evaluation-order independent

- **Verifies:** AC-PHY-023.1
- **Method:** property test: 1000 random `(seed, x, t)` triples, forward and reverse evaluation, bit equality.

### TEST-PHY-054 — Gust mean over seeds

- **Verifies:** AC-PHY-023.2
- **Method:** numerical: 10,000 seeds at fixed `(x, t)`, mean of gust components.

### TEST-PHY-055 — Gust bounds

- **Verifies:** AC-PHY-023.3
- **Method:** property test: 100,000 random `(x, t)` and seeds, `|G_c| <= amplitude`.

### TEST-PHY-056 — Vegetation free oscillation

- **Verifies:** AC-PHY-024.1
- **Method:** numerical: zero crossings of an undamped cell with `k = 400` s⁻².

### TEST-PHY-057 — Vegetation wind target

- **Verifies:** AC-PHY-024.2
- **Method:** numerical: constant wind, convergence to `wind_response · W` after 3 s.

### TEST-PHY-058 — Displacement clamp

- **Verifies:** AC-PHY-024.3
- **Method:** property test: 2000 steps with random pushes, `|d| <= max_displacement` after every substep.

### TEST-PHY-059 — Wave front speed

- **Verifies:** AC-PHY-025.1
- **Method:** numerical: one poke in a 201 × 201 field, front position after 1 s within 2 cells.

### TEST-PHY-060 — Water velocity sum conservation

- **Verifies:** AC-PHY-025.2
- **Method:** unit test: sum of vertical velocities constant to relative `1e-12` over 10,000 substeps without damping.

### TEST-PHY-061 — Courant rejection

- **Verifies:** AC-PHY-025.3
- **Method:** unit test: fields at and above the Courant limit `0.7`.

## 3. Behaviour model tests

### TEST-PHY-062 — Cantilever deflection of a trunk chain

- **Verifies:** AC-PHY-026.1
- **Method:** numerical: 16-segment chain, tip load 1 to 10 N, deflection against `F L³ / (3 E I)`, 5% tolerance.

### TEST-PHY-063 — Root pin under wind

- **Verifies:** AC-PHY-026.2
- **Method:** unit test: pinned root within `1e-12` m over 10,000 steps of a wind run.

### TEST-PHY-064 — Tree recovery replay check

- **Verifies:** AC-PHY-026.3
- **Method:** replay of the recorded beam run; recovery criterion checked on the replayed positions.

### TEST-PHY-065 — Hair settling and energy decay

- **Verifies:** AC-PHY-027.1, AC-PHY-027.2
- **Method:** numerical: driven root stops; tip speed and kinetic energy checked at 2 s and 3 s.

### TEST-PHY-066 — Capsule penetration property test

- **Verifies:** AC-PHY-028.1
- **Method:** property test: 1000 scripted capsule steps through a bush; penetration after each step.

### TEST-PHY-067 — Bush recovery

- **Verifies:** AC-PHY-028.2
- **Method:** numerical: rest-shape deviation 5 s after the capsule leaves.

### TEST-PHY-068 — Cloth strain under own weight

- **Verifies:** AC-PHY-029.1
- **Method:** numerical: `32 × 32` cloth pinned on one edge, edge strains after settling.

### TEST-PHY-069 — Pinned cloth vertices stay put

- **Verifies:** AC-PHY-029.2
- **Method:** unit test: pinned vertices over 2000 steps with contact.

### TEST-PHY-070 — Tail root and lag

- **Verifies:** AC-PHY-030.1, AC-PHY-030.2
- **Method:** unit test for the root equality; numerical sinusoidal drive for the lag and curvature error.

### TEST-PHY-071 — Vine attachment break

- **Verifies:** AC-PHY-031.1
- **Method:** integration: 100 scripted loads on a vine attachment with `break_force = 5` N; event steps compared with the first over-threshold step.

### TEST-PHY-072 — Dragged attachment target

- **Verifies:** AC-PHY-031.2
- **Method:** numerical: pinned root target moved, root error after 60 steps.

### TEST-PHY-073 — Falling branch hinge break

- **Verifies:** AC-PHY-032.1
- **Method:** integration: multiplier norm over `h²` against 50 N in scripted runs; no re-form.

### TEST-PHY-074 — Falling branch timing and impact

- **Verifies:** AC-PHY-032.2, AC-PHY-032.3
- **Method:** numerical: release from 2 m, contact time and impact speed against the analytic values.

## 4. Sandbox, recording and API tests

### TEST-PHY-075 — Reset restores the initial state

- **Verifies:** AC-PHY-033.1
- **Method:** integration: 100 random command sequences followed by `sim.reset`, hash equal to the state after `sim.init`.

### TEST-PHY-076 — Documented error codes per command

- **Verifies:** AC-PHY-033.2
- **Method:** unit: a table-driven test with one invalid call per error code of each sandbox command.

### TEST-PHY-077 — Impulse and force effects

- **Verifies:** AC-PHY-034.1, AC-PHY-034.2
- **Method:** unit test of `J / m`, and numerical check of `F k / (m step_rate)` for `k` from 1 to 100.

### TEST-PHY-078 — Queries are pure

- **Verifies:** AC-PHY-035.1
- **Method:** property test: 1000 random queries against a running simulation, state hash after each.

### TEST-PHY-079 — Body row count

- **Verifies:** AC-PHY-035.2
- **Method:** unit test over 100 simulations.

### TEST-PHY-080 — Limit boundaries

- **Verifies:** AC-PHY-036.1
- **Method:** property test: each limit at its value (accepted) and one above (rejected).

### TEST-PHY-081 — Recording byte limit

- **Verifies:** AC-PHY-036.2
- **Method:** unit test: recording growth stops at `MAX_RECORDING_BYTES`.

### TEST-PHY-082 — Replay reproduces recorded runs

- **Verifies:** AC-PHY-037.1
- **Method:** replay of 100 random recordings; checkpoints and events compared.

### TEST-PHY-083 — Tamper detection

- **Verifies:** AC-PHY-037.2
- **Method:** replay of 100 recordings with one flipped input bit each; error kind and step checked.

### TEST-PHY-084 — Description has no state dependence

- **Verifies:** AC-PHY-038.1
- **Method:** property test: description before and after 1000 steps.

### TEST-PHY-085 — Sandbox isolation from the project

- **Verifies:** AC-PHY-038.2
- **Method:** integration: document content hash checked before and after every sandbox command sequence.

### TEST-PHY-086 — Bake key count and times

- **Verifies:** AC-PHY-039.1
- **Method:** unit test: key count and integer times of a bake of an `N`-step recording.

### TEST-PHY-087 — Chain rotation quaternion

- **Verifies:** AC-PHY-039.2
- **Method:** numerical: 10,000 random direction pairs, rotated rest direction against current direction.

### TEST-PHY-088 — Description round trip

- **Verifies:** AC-PHY-040.1
- **Method:** round-trip: 500 random assets, encode, decode, compare; two builds compared.

### TEST-PHY-089 — Body descriptions

- **Verifies:** AC-PHY-040.2
- **Method:** unit test: one body description per body with matching summary kinds.

### TEST-PHY-090 — Undo and history boundary

- **Verifies:** AC-PHY-042.1, AC-PHY-042.2
- **Method:** integration: 100 random `physics.*` sequences with undo to start; revision counts across `sim.*` commands.

### TEST-PHY-091 — Equal step counts give equal states

- **Verifies:** AC-PHY-043.1
- **Method:** integration: two sessions with the same step counts and different timestamps, equal hashes.

### TEST-PHY-092 — Check reports all build errors in order

- **Verifies:** AC-PHY-043.2
- **Method:** unit test over 100 assets with several errors each.

## 5. Invariant tests

### TEST-PHY-093 — Finite quantities everywhere

- **Verifies:** INV-PHY-001
- **Method:** property test: non-finite scan over every constructor and step output of the random suites.

### TEST-PHY-094 — Inverse mass consistency

- **Verifies:** INV-PHY-002
- **Method:** property test after build and each step of generated scenes.

### TEST-PHY-095 — Constraint order total and canonical

- **Verifies:** INV-PHY-006
- **Method:** property test on constraint sets of up to 1000 entries, sorted order of the key.

### TEST-PHY-096 — Pair list sorted and unique

- **Verifies:** INV-PHY-007
- **Method:** property test on generated scenes.

### TEST-PHY-097 — Hash covers all state

- **Verifies:** INV-PHY-008
- **Method:** property test: single-field perturbations of generated states change the hash.

### TEST-PHY-098 — Broken constraints stay broken

- **Verifies:** INV-PHY-009
- **Method:** property test over scripted break scenarios with random inputs.

### TEST-PHY-099 — Fuzzing of every entry point

- **Verifies:** INV-PHY-010
- **Method:** fuzz: structured inputs to every public function of the crate, no panic.

### TEST-PHY-100 — Session state consistency

- **Verifies:** INV-PHY-011
- **Method:** property test over random sandbox command sequences.

### TEST-PHY-101 — Immutable derived values

- **Verifies:** INV-PHY-012, INV-PHY-014
- **Method:** store, reload, compare hashes; replay of stored recordings returns equal results on each call.

### TEST-PHY-102 — Field array sizes

- **Verifies:** INV-PHY-015
- **Method:** property test after build and each step: array lengths per field kind.

### TEST-PHY-103 — Authored references resolve

- **Verifies:** INV-PHY-013
- **Method:** property test: random edit sequences followed by build; dangling references reported.

### TEST-PHY-104 — Multiplier reset and positivity

- **Verifies:** INV-PHY-005, INV-PHY-004
- **Method:** property test over generated scenes: `lambda` zero at each substep start and compliances finite and non-negative.

### TEST-PHY-105 — Articulated and driven roots

- **Verifies:** AC-PHY-044.1, AC-PHY-044.2, AC-PHY-044.3
- **Method:** unit tests on build and sandbox commands, plus one numerical run of a driven root.

### TEST-PHY-106 — Job refusal, cancel and failure

- **Verifies:** AC-PHY-045.1, AC-PHY-045.2, AC-PHY-045.3
- **Method:** unit tests with a scripted job runner that completes, cancels or fails.

### TEST-PHY-107 — Job output equals inline output

- **Verifies:** AC-PHY-045.4, AC-PHY-020.2
- **Method:** integration: scene G1 for 40 steps as one job and as eight inline commands; compare state hashes and event sequences.

### TEST-PHY-108 — Scene build order and owner collisions

- **Verifies:** AC-PHY-046.1, AC-PHY-046.2
- **Method:** unit tests on the build of three instances in order, and of two instances of one asset: no refusal, and two distinct `ColliderId` values per collider with equal `collider` and `instance` `Some(0)` and `Some(1)` (AC-PHY-046.2).

### TEST-PHY-109 — Heightfield validation and candidate cap

- **Verifies:** AC-PHY-047.1, AC-PHY-047.3
- **Method:** unit tests over malformed grids and an oversized candidate set.

### TEST-PHY-110 — Recording persistence, reload and listing

- **Verifies:** AC-PHY-048.1, AC-PHY-048.2, AC-PHY-048.3, AC-PHY-049.1
- **Method:** round-trip of a stored recording, reload into a session, a single-byte corruption fuzz case, and the recordings list.

### TEST-PHY-111 — Trigger hashing and normal impulse

- **Verifies:** AC-PHY-007.3, AC-PHY-010.3, AC-PHY-010.4
- **Method:** property test on hash sensitivity to trigger overlap; numerical run of a resting box; property test of manifold size per shape.

### TEST-PHY-112 — Dihedral sign, angular limit and hinge build pose

- **Verifies:** AC-PHY-013.7, AC-PHY-013.8, AC-PHY-013.9, AC-PHY-015.4, AC-PHY-017.3
- **Method:** unit tests on the constraint projections and the wind drag bound, plus one numerical run of a sphere at the speed clamp.

### TEST-PHY-113 — Encoding round-trip

- **Verifies:** AC-PHY-037.4
- **Method:** round-trip of every encoded type from the golden scenes, with a trailing-byte negative case.

### TEST-PHY-114 — Golden scene G6: sphere on a heightfield

- **Verifies:** AC-PHY-047.2
- **Method:** numerical: a flat 9 × 9 heightfield of cell size 0.25 m at height 0 with a 0.1 m sphere released from 0.5 m; compare the settled centre height at step 300.

### TEST-PHY-115 — Golden scene G7: stored recording reloaded and baked

- **Verifies:** AC-PHY-048.2, AC-PHY-039.1, AC-PHY-045.4
- **Method:** replay: record scene G1 for 120 steps, store it, load it into a session, bake it, and check key counts, key times and the state hash at the end.

### TEST-PHY-116 — Golden scene G8: articulated hinge, ball and cone-twist

- **Verifies:** AC-PHY-051.1, AC-PHY-051.2, AC-PHY-054.1
- **Method:** numerical: a three-bone chain with a Hinge, a Ball with cone-twist, and a Fixed joint, moving under gravity alone (the bones' centres of mass give the torques; no torque input exists); compare the state hash at step 600 and the limit values at each step.

### TEST-PHY-117 — Golden scene G9: dihedral cloth

- **Verifies:** AC-PHY-058.1
- **Method:** replay: a 4 × 4 membrane of 0.002 m thickness dropped onto a sphere, checked for the state hash at step 300 and for the dihedral gradient sum of `constraints.md` §3.7.

### TEST-PHY-118 — Golden scene G10: driven tail

- **Verifies:** AC-PHY-052.1, AC-PHY-056.2
- **Method:** replay: a driven tail of 8 particles with a drag-and-release of one anchor at step 100; compare the state hash at step 300.

### TEST-PHY-119 — Golden scene G11: trigger ellipsoid and convex hull

- **Verifies:** AC-PHY-053.1, AC-PHY-053.2, AC-PHY-055.1
- **Method:** integration: a trigger ellipsoid and a trigger hull of 16 vertices with a body crossing both; check the `TriggerEntered` and `TriggerLeft` events and the state hash at step 400.

### TEST-PHY-120 — Tick accounting property

- **Verifies:** AC-PHY-055.1, AC-PHY-055.2
- **Method:** property: random sequences of `now` values, including backward steps, checked against the closed form of AC-PHY-055.1.

## 6. Round-3 convergence tests

### TEST-PHY-121 — Articulated compilation counts, alignment and refusals

- **Verifies:** AC-PHY-061.1, AC-PHY-061.2, AC-PHY-061.4, AC-PHY-061.5
- **Method:** property test over generated bone trees (entity and constraint counts, anchor and alignment residuals at build); unit tests of the two refusals.

### TEST-PHY-122 — Articulated joint limit in motion

- **Verifies:** AC-PHY-061.3
- **Method:** numerical scene: a three-bone articulated chain with a `Hinge` limit `[−0.5, 0.5]` rad, 100 random impulses, 240 steps each, with the per-step limit and anchor residuals recorded.

### TEST-PHY-123 — Anchored body shape and pins

- **Verifies:** AC-PHY-062.1, AC-PHY-062.2, AC-PHY-062.3
- **Method:** property test over generated `Anchored` bodies (static shape, pin targets against `T ∘ local`); unit test of the out-of-range pin index.

### TEST-PHY-124 — Pins are fixed for the whole run

- **Verifies:** AC-PHY-062.4
- **Method:** property test: 100 random scenes with a `Static` `Anchored` body, 1000 steps each, bit comparison of every pin world point with its build value.

### TEST-PHY-125 — Wind bounds are inclusive

- **Verifies:** AC-PHY-063.1
- **Method:** property test over random bounds and wind parameters: a particle placed on the maximum face receives the wind force, and one placed `1e-12` m beyond receives exactly zero.

### TEST-PHY-126 — Joint table maps RIG parameters unchanged

- **Verifies:** AC-PHY-064.1
- **Method:** property test over 10,000 generated accepted `JointLimit` values; compares the built constraints with the table of `bodies.md` §5 field by field.

### TEST-PHY-127 — Run index and recording identity

- **Verifies:** AC-PHY-065.1, AC-PHY-065.2
- **Method:** integration test over random session histories (run indices); round-trip and single-field mutation test of the recording hash.

### TEST-PHY-128 — Hinge swing, RIG sign and negative-branch limit

- **Verifies:** AC-PHY-013.10, AC-PHY-013.11, AC-PHY-013.12
- **Method:** unit tests over random axes: hinge twist with a swing component, hinge sign and zero against the RIG rest pose, and an `AngularLimit` near `−π`.

### TEST-PHY-129 — Single spring at rest stores the static energy

- **Verifies:** AC-PHY-016.3
- **Method:** numerical scene of `queries.md` §2.2: a spring pulled by a constant 20 N force for 1200 steps; checks extension, multiplier and `EnergyReport::elastic`.

### TEST-PHY-130 — Spring velocity decay at the stated rate

- **Verifies:** AC-PHY-059.2
- **Method:** unit test of the damping step of `constraints.md` §5 for a `Spring`, one application and 480 applications.

### TEST-PHY-131 — Frame index exhaustive check

- **Verifies:** AC-PHY-039.3
- **Method:** exhaustive integer check of `frame(time_us(k)) = k` for `k` in `0..=1 000 000` at step rates 30, 120, 997 and 1000, in `i128`.

### TEST-PHY-132 — Chain entity counts

- **Verifies:** AC-PHY-066.1
- **Method:** property test with 10,000 random chains of both kinds, `2 <= n <= MAX_CHAIN_PARTICLES`, root `Free`, `Pinned` and `Driven`; the built particle, `Distance`, `Bending` and `Anchor` counts are compared with the formulas of the criterion and no other constraint kind may appear.

### TEST-PHY-133 — Chain parameter refusals

- **Verifies:** AC-PHY-066.2
- **Method:** unit test over 1000 invalid chains of each kind (a present `bending_compliance` that is not finite or `<= 0`, fewer than two particles, zero-length segment) checking the error code and `path`, and 1000 valid chains of the same parameters, including `bending_compliance = None` on a `BeamChain`, checking acceptance.

### TEST-PHY-134 — Pin stores the canonical object once

- **Verifies:** AC-PHY-067.1
- **Method:** integration test: 100 random bakes of golden-scene recordings are pinned; the project store holds one object keyed by `baked` whose bytes re-hash to `baked`, the revision log gains one non-undoable `Registry` revision, and a second pin leaves the store, pin table and revision count unchanged.

### TEST-PHY-135 — Pin refusals leave the project unchanged

- **Verifies:** AC-PHY-067.2
- **Method:** integration test: 100 unknown hashes give `err:sim.baked_inactive`, 100 objects with one flipped byte give `err:sim.baked_corrupt`, and a pin beyond `MAX_PINS_PER_PROJECT` gives `err:project.pin_limit`; store, pin table and revision count are compared before and after.

### TEST-PHY-136 — Recorded driver value independent of derived eviction

- **Verifies:** AC-PHY-067.3
- **Method:** integration test: a Recorded driver of a pinned `BakedChannels` is sampled at 1000 times (key times and midpoints), the derived copy is dropped, the sampling is repeated and the two value lists are compared for equality.

### TEST-PHY-137 — Collider ids survive rebuilds

- **Verifies:** AC-PHY-068.1
- **Method:** property test over 1000 random assets and scenes: two builds give the same `ColliderId` to index map, and after adding one collider to an asset the other ids and their relative order are unchanged.

### TEST-PHY-138 — Move resolves the collider id

- **Verifies:** AC-PHY-068.2
- **Method:** integration test of 1000 random `sim.move_collider` commands, half with ids in the build table (the collider with that index moves) and half with ids outside it (`err:sim.collider_not_found`, session hash unchanged).

### TEST-PHY-139 — Collider listing matches the build

- **Verifies:** AC-PHY-068.3
- **Method:** unit test over 1000 random builds: `qry:sim.colliders` lists each collider once and each entry's `index` equals `SimState::collider_ids` of its `id`.

Round-7 convergence tests (TEST-PHY-140 to TEST-PHY-146) are in `tests-r7.md`.
