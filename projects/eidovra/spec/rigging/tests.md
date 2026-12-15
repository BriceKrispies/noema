# Rigging test requirements

Owner: RIG. Index: [index.md](index.md). Verification strategy: `verification/` (owned by VER).

Every acceptance criterion and invariant of this area is verified by at least one test below. Each test
names the criteria it verifies and the method. Methods are the vocabulary of `traceability/identifiers.md` §5.

## 1. Seeds and generated inputs

### 1.1 Named seeds

All generated inputs come from the root seed `Seed` of the verification run (contracts §12). Each generated
input stream derives its own seed with `Seed::derive(&StreamKey)` (contracts §12, `StreamKey`). The keys are
fixed strings, so a stream is reproduced by its key alone and adding a stream never changes another:

| StreamKey | Used by |
|---|---|
| `rig.rand-skel.v1` | `rig-rand-skel` (TEST-RIG-001 to TEST-RIG-003, TEST-RIG-006, TEST-RIG-007, TEST-RIG-012, TEST-RIG-013, TEST-RIG-017, TEST-RIG-018, TEST-RIG-022) |
| `rig.rand-chain.v1` | `rig-rand-chain` (TEST-RIG-008 to TEST-RIG-011) |
| `rig.rand-mesh.v1` | `rig-rand-mesh` (TEST-RIG-013, TEST-RIG-014, TEST-RIG-016, TEST-RIG-017) |
| `rig.rand-gait.v1` | gait specs (TEST-RIG-019) |
| `rig.rand-influence.v1` | raw and normalised influence vectors (TEST-RIG-013, TEST-RIG-014) |
| `rig.rand-cmd.v1` | command payloads and session poses (TEST-RIG-021, TEST-RIG-023) |

Within one stream, the case index `i` is the counter of the stream's generator; case `i` is the `i`-th draw.
A failing case is reported with its stream key and index so that it is reproduced exactly.

### 1.2 Sampling distributions

Unless a criterion states otherwise, the random inputs are drawn as follows. Uniform means uniform on the
closed interval in `f64`.

| Quantity | Distribution |
|---|---|
| Bone length | uniform in `[0.01, 1]` m |
| Bone direction | uniform on the unit sphere (normal sample, normalised, resample if its norm is below `GEO_EPS_DIR`) |
| Bone roll | uniform in `[−π, π]` |
| Joint limit angles | uniform in `[−π, π]` for ranges, `[0, 1.5]` for half-angles |
| Target position | uniform in the cube `[−2, 2]³` m, then accepted if it lies in the reach band of the chain |
| Pole position | uniform in the cube `[−2, 2]³` m, then rejected if it lies within `RIG_EPS_FRAME` of the root joint |
| Mesh vertex | uniform in `[−1, 1]³`, with the mesh connectivity of the named set |
| Raw influence weight | uniform in `(0, 1]` |
| Gait phase | uniform in `[0, 1)` |
| Gait duty | uniform in `[0.05, 0.95]` |

### 1.3 Reference sets

| Set | Content | Used by |
|---|---|---|
| `rig-rand-skel` | Random forests of 1 to 256 bones with the distributions of §1.2, random limits of each variant | TEST-RIG-001 to TEST-RIG-003, TEST-RIG-005, TEST-RIG-006, TEST-RIG-007, TEST-RIG-012, TEST-RIG-018 |
| `rig-rand-chain` | Random IK chains of 2 to 32 links; targets with `d < lo`, `lo < d < hi` and `d > hi` in equal numbers | TEST-RIG-008 to TEST-RIG-011 |
| `rig-rand-mesh` | Random connected closed meshes of 100 to 5,000 vertices; open meshes with holes; meshes with two components; meshes with one isolated vertex | TEST-RIG-014, TEST-RIG-016, TEST-RIG-017 |
| `rig-ref-walk` | The reference articulated scene: a quadruped with a 4-leg skeleton (roles `LegUpper`, `LegLower`, `Foot`; hinge knees), a skin, a `Walk` gait of 32 steps per cycle, `stride = 0.5` m, `step_height = 0.04` m, `duty = 0.75`, `bob = 0.02` m, rendered by REN at zoom 1 with the default projection | TEST-RIG-019, TEST-RIG-020 (AC-RIG-070.3) |
| `rig-ref-trot` | The same creature with a `Trot` gait | TEST-RIG-019 |
| `rig-verify-20` | 20 reference meshes with skeletons, rendered in the rest pose by REN | TEST-RIG-016 (AC-RIG-041.3) |

The reference scenes of `rig-ref-*` are the golden inputs of the verification area; their canonical renders
are golden images produced by REN (ADR-0014), not traced from external art.

## 2. Tests

### TEST-RIG-001 — Skeleton structure

- **Verifies:** AC-RIG-001.1, AC-RIG-001.2, AC-RIG-001.3, AC-RIG-001.4, AC-RIG-001.5
- **Method:** property (inputs: `rig-rand-skel`, 10,000 cases each, stream `rig.rand-skel.v1`). AC-RIG-001.5 also runs on 1,000 generated forests with two roots, which must be rejected with `root_count`, and on 1,000 generated forests in which every bone has a parent, which must be rejected with `parent_cycle`.

### TEST-RIG-002 — Bone geometry, joint limits and names

- **Verifies:** AC-RIG-002.1, AC-RIG-002.2, AC-RIG-003.1, AC-RIG-003.2, AC-RIG-003.3, AC-RIG-007.1
- **Method:** exhaustive over the listed ranges (003.1 and 003.2), property over generated values (002.1, 002.2, 003.3, 007.1)

### TEST-RIG-003 — Rest and bind pose, sockets and contact points

- **Verifies:** AC-RIG-004.1, AC-RIG-004.2, AC-RIG-005.1, AC-RIG-006.1
- **Method:** property

### TEST-RIG-004 — Forward kinematics composition and rigidity

- **Verifies:** AC-RIG-010.1, AC-RIG-010.2, AC-RIG-010.3, INV-RIG-001
- **Method:** unit (the analytic case of AC-RIG-010.1, fixed) and property (AC-RIG-010.2, 010.3, INV-RIG-001)

### TEST-RIG-005 — Constraint evaluation order and bit-identical replay

- **Verifies:** AC-RIG-011.1, AC-RIG-011.2, AC-RIG-011.3, AC-RIG-011.4
- **Method:** property (011.1 order; 011.3 chain-link translation ignored, bit-identical, over `rig-rand-chain` with random link translations; 011.4 unknown `Pose::ik` keys over 10,000 skeletons from `rig-rand-skel` with one absent key drawn from `rig.rand-cmd.v1`, and 10,000 poses with both an absent bone id and an absent chain key) and replay (011.2, repetition on the three platforms of contracts §10)

### TEST-RIG-006 — Joint limit clamping and continuity

- **Verifies:** AC-RIG-012.1, AC-RIG-012.2, AC-RIG-012.3, AC-RIG-012.4, INV-RIG-002
- **Method:** property over `rig-rand-skel` limits and 100,000 random rotations; 012.4 (continuity of the ball clamp on `d.x ≥ 0.1`, tolerance 1e-9) over 100,000 pairs `(r1, r2 = r1 + e)` with `‖e‖ ≤ 1e-12`, exactly as AC-RIG-012.4 states, of which at least 10% change the sign of `d.z`

### TEST-RIG-007 — Rest change preserves the bind world

- **Verifies:** AC-RIG-013.1, AC-RIG-013.2
- **Method:** property (13.1) and unit (13.2)

### TEST-RIG-008 — Analytic two-bone solver

- **Verifies:** AC-RIG-020.1, AC-RIG-020.2, AC-RIG-020.3, AC-RIG-020.4, AC-RIG-020.5
- **Method:** property over `rig-rand-chain` (two-link chains; 020.1 part (b) uses only chains whose `bones[0]` joint is `Free`, weight 1, drawn from `rig-rand-chain` with the root joint set to `Free`) and exhaustive singular cases (020.4: `d ∈ {lo, hi, 0}`, pole on the reach line, and the candidate-1 norm sweep in `[0.5e-12, 2e-12]`)

### TEST-RIG-009 — FABRIK convergence, stretch and limits

- **Verifies:** AC-RIG-021.1, AC-RIG-021.2, AC-RIG-021.3, AC-RIG-021.4, AC-RIG-021.5
- **Method:** property over `rig-rand-chain` (2 to 32 links). The convergence criterion of 021.1 is exact: `reached = (error ≤ tolerance)` with `error` recomputed from the evaluated world transforms (ik.md §4.7), and no rate of convergence is claimed. 021.4 repeats the flag check with weights in `(0, 1)`. 021.3 and 021.5 split the chains by the conditions of their criteria and check the E4 flags of transform-fk.md §5.

### TEST-RIG-010 — Solver determinism and pole policy

- **Verifies:** AC-RIG-022.1, AC-RIG-022.2
- **Method:** replay (022.1, three platforms, 100,000 chains and targets) and property (022.2, 10,000 `Fabrik` chains with an effective pole)

### TEST-RIG-011 — Chain validity order

- **Verifies:** AC-RIG-023.1
- **Method:** exhaustive over generated chains that break one or more of rules C1 to C8 and O1 (100,000 chains), reporting the first failing rule in the order C1 to C8, O1

### TEST-RIG-012 — Linear blend skinning

- **Verifies:** AC-RIG-030.1, AC-RIG-030.2
- **Method:** property

### TEST-RIG-013 — Influence invariants and normalisation

- **Verifies:** AC-RIG-031.1, AC-RIG-031.2, AC-RIG-031.3, INV-RIG-003
- **Method:** property over `rig.rand-influence.v1` (031.1, 100,000 lists) and exhaustive per rule (031.2, 10,000 lists per rule); 031.3 is a property over 10,000 skeletons with skins (skeletons from `rig.rand-skel.v1`, meshes from `rig.rand-mesh.v1`, bone commands drawn from `rig.rand-cmd.v1`); INV-RIG-003 is checked on every skin produced by TEST-RIG-012, TEST-RIG-014 and TEST-RIG-017

### TEST-RIG-014 — Export quantization and VertexMap merge

- **Verifies:** AC-RIG-032.1, AC-RIG-033.1, AC-RIG-033.2
- **Method:** exhaustive (032.1, 1,000,000 vectors of `rig.rand-influence.v1`) and property (033.1, 033.2 over `rig-rand-mesh` with random subdivision maps)

### TEST-RIG-015 — Skeleton from a plan

- **Verifies:** AC-RIG-040.1, AC-RIG-040.2, AC-RIG-040.3, AC-RIG-040.4, AC-RIG-040.5
- **Method:** property (040.1, 040.2, 040.4, 040.5) and exhaustive over the invalid-plan rules (040.3, 1,000 cases per rule)

### TEST-RIG-016 — Skeleton from a mesh

- **Verifies:** AC-RIG-041.1, AC-RIG-041.2, AC-RIG-041.3, AC-RIG-041.4, AC-RIG-041.5, AC-RIG-041.6
- **Method:** property over `rig-rand-mesh` (041.1, 041.2, 041.4 including the two-component and isolated-vertex cases, 041.6 with a fixed join-through-path test mesh); replay for the Jacobi axis (041.5, three platforms); human-visual on `rig-verify-20` for AC-RIG-041.3

### TEST-RIG-017 — Automatic weights

- **Verifies:** AC-RIG-042.1, AC-RIG-042.2, AC-RIG-042.3, AC-RIG-042.4, AC-RIG-042.5
- **Method:** property over `rig-rand-mesh` (042.1, including disconnected meshes); property for 042.2 over generated segment configurations; replay for 042.3 (three platforms) and an exact-arithmetic case for the log-scale rule; property for 042.4 over 1,000 meshes from `rig.rand-mesh.v1` above `RIG_JOB_VERTEX_THRESHOLD` with 64-bone skeletons from `rig.rand-skel.v1`, counting the units of each step; exhaustive for 042.5 over the three sizes of its criterion, 100 trials each, with a 64-bone skeleton from `rig.rand-skel.v1` and meshes from `rig.rand-mesh.v1`

### TEST-RIG-018 — Retarget maps and pose transfer

- **Verifies:** AC-RIG-050.1, AC-RIG-050.2, AC-RIG-050.3, AC-RIG-051.1, AC-RIG-051.2, AC-RIG-051.3, AC-RIG-051.4, AC-RIG-051.6
- **Method:** property over `rig-rand-skel` pairs (050.1 to 050.3, 051.1 to 051.4), and over pairs with one rest rotation per bone drawn independently (051.6, world rotation compared after `canon`)

### TEST-RIG-019 — Gait cycle, step trigger, body bob

- **Verifies:** AC-RIG-060.1, AC-RIG-060.2, AC-RIG-061.1, AC-RIG-061.2, AC-RIG-062.1
- **Method:** property over generated gait specs of `rig.rand-gait.v1` (060.1, 060.2, 061.1; 062.1 with `cycle_steps` drawn from the multiples of 4 in `[8, 65536]`, as §3.3 admits only those); exhaustive for 061.2 (duty in `{0.05, 0.5, 0.95, 0.999}`, `cycle_steps` in `{8, 12, 16}`, all multiples of 4 as §3.3 requires, 8 phase values in `[0, 1)`, thresholds in `{1e-6, 0.5, 10}`, 1,000 steps each), plus the worked case of AC-RIG-061.2 as a fixed case that asserts its swing list. The `rig-ref-walk` and `rig-ref-trot` scenes run for 32 steps each and their poses satisfy the same properties.

### TEST-RIG-020 — Pixel-motion continuity, validation rules, anatomical warnings and collision proxies

- **Verifies:** AC-RIG-070.1, AC-RIG-070.2, AC-RIG-070.3, AC-RIG-071.1, AC-RIG-072.1, AC-RIG-072.2, AC-RIG-072.3, AC-RIG-073.1, AC-RIG-073.2, AC-RIG-074.1
- **Method:** property for every AC except 070.3, which is a human-visual review of the `rig-ref-walk` renders (8 frames) against the rubric of AC-RIG-070.3. 072.1 covers each rule V01 to V16 with its generated violation (V16 with the non-finite, unit-band and swing bind poses of AC-RIG-083.25); 071.1 uses only poses inside their limits (and no IK chain enabled).

### TEST-RIG-021 — Command errors, limits and undo granularity

- **Verifies:** AC-RIG-080.1, AC-RIG-080.2, AC-RIG-080.3, AC-RIG-080.4
- **Method:** property over `rig.rand-cmd.v1` (080.1, 080.2), unit (080.3) and exhaustive for the size bound (080.4)

### TEST-RIG-022 — Query purity, payload round trip and field patches

- **Verifies:** AC-RIG-081.1, AC-RIG-082.1, AC-RIG-082.2
- **Method:** property (081.1) and round-trip (082.1 for every command and query sample; 082.2 for 10,000 `FieldPatch<T>` values)

### TEST-RIG-023 — Behavioural criteria of commands and queries

- **Verifies:** AC-RIG-083.1, AC-RIG-083.2, AC-RIG-083.3, AC-RIG-083.4, AC-RIG-083.5, AC-RIG-083.6, AC-RIG-083.7, AC-RIG-083.8, AC-RIG-083.9, AC-RIG-083.10, AC-RIG-083.11, AC-RIG-083.12, AC-RIG-083.13, AC-RIG-083.14, AC-RIG-083.15, AC-RIG-083.16, AC-RIG-083.17, AC-RIG-083.18, AC-RIG-083.19, AC-RIG-083.20, AC-RIG-083.21, AC-RIG-083.22, AC-RIG-083.23, AC-RIG-083.24, AC-RIG-083.25, AC-RIG-083.26, AC-RIG-083.27, AC-RIG-083.28
- **Method:** property over `rig.rand-cmd.v1` and `rig-rand-mesh`. 083.5 compares the job result with the inline result on 1,000 meshes above `RIG_JOB_VERTEX_THRESHOLD` and runs the stale-hash case; 083.9 runs on pairs of compatible heights; 083.13 runs on skeletons with one to 64 chains and random bone patches; 083.11 runs 1,000 generated meshes.

### TEST-RIG-024 — Gait validation and the step bound

- **Verifies:** AC-RIG-063.1, AC-RIG-063.2, AC-RIG-063.3, AC-RIG-063.4, AC-RIG-063.5
- **Method:** property over generated gait specs of `rig.rand-gait.v1` (063.1, 063.3, 063.4) and unit for the step bound (063.2: the instrumented procedure counts its steps and the refused request must count zero)

### TEST-RIG-025 — One retarget definition for the clip and the session

- **Verifies:** AC-RIG-051.5
- **Method:** property over `rig-rand-skel` pairs with compatible heights and random source poses. Each case runs `retarget_pose` and the animation adapter of `clip.retarget` on a one-key clip, both on the map of `qry:rig.retarget_map`, and compares the mapped bones bit for bit. The case fails until ANI adopts the translation rule of rulings-r1 R6.8.

### TEST-RIG-026 — Pose keying correspondence

- **Verifies:** AC-RIG-064.1
- **Method:** property over generated poses (bone entries; IK states enabled and disabled; orientation and pole present or absent) and clips holding a channel for every target of the pose. The entry list of section 4.5 of retarget-locomotion.md is built for each case and compared with the pose field by field, bit for bit.

## 3. Coverage check

Every criterion in this area appears in exactly the tests above or in a test of another area that references
it. The coverage of each criterion is reported by `tools/specval.py` in the requirement index
(`traceability/requirements-index.md`). Criteria of §4 that are subjective (AC-RIG-041.3, AC-RIG-070.3) are
covered by their human-visual review and by their measurable siblings, named in their text.

## 4. Platform conformance and agreement with Noema

The RIG functions are Noema definitions, emitted as Rust (ADR-0015). Every replay test (TEST-RIG-005 for 011.2,
TEST-RIG-010, TEST-RIG-016 for 041.5, TEST-RIG-017 for 042.3) compares the emitted code against Noema's reference
machine on the same inputs, and runs the emitted code on native x86-64, native aarch64 and wasm32, comparing bit
patterns of the results. A mismatch with the reference machine or on any platform is a failure of the criterion it
verifies. Purity, totality and the absence of hidden state are checked by Noema's kernel and audit, so the tests of
this file check behaviour only.

## 5. Test size

Each test runs its generated cases in one process with the case counts stated. Tests run under the
verification area's budget (`spec/verification`), and a test that exceeds it is split by its cases, never by
lowering the count of an acceptance criterion.
