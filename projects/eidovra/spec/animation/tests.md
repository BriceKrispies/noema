# Testing requirements and validation rules: ANI

Owner: ANI. Subsystem index: [index.md](index.md). Test strategy and harness are owned by VER (`verification/`); this file names
the ANI tests, their verification method, and the rules the validator (`validate.asset`, `validate.document`, owned by DATA)
runs for animation data. Test identifiers follow identifiers.md §2.1.

**Test strategy under ADR-0015.** The ANI core is authored as Noema definitions and emitted as Rust. Each method named below is run
as an agreement check: the emitted Rust must agree with Noema's reference machine on every case the method generates, and the
acceptance criteria named in each test are the pass conditions. Hand-written Rust unit tests of the core are not the primary
evidence; the Rust-level test code, where the emitter produces it, is a regression check of the same agreement. The `Rust` blocks of
this area are the shape of the emitted code, not hand-written source.

## 1. Test catalogue

Each test names the acceptance criteria or invariants it verifies. Method values follow identifiers.md §5.

### TEST-ANI-001 — Channel model round trip

- **Verifies:** AC-ANI-001.1, AC-ANI-001.2
- **Method:** round-trip over the 8 target variants and a frame-sequence clip, canonical and JSON encodings.

### TEST-ANI-002 — Clip bounds and cross-document references

- **Verifies:** AC-ANI-002.1, AC-ANI-002.2, AC-ANI-002.3
- **Method:** unit tests at the duration boundaries; property test over generated cross-document references.

### TEST-ANI-003 — Key ordering under random edits

- **Verifies:** AC-ANI-003.1, AC-ANI-003.2, INV-ANI-003
- **Method:** property test of 10,000 random insert, move and delete sequences.

### TEST-ANI-004 — Value kind table and owner parameters

- **Verifies:** AC-ANI-004.1, AC-ANI-004.2, AC-ANI-004.3, INV-ANI-004, INV-ANI-005
- **Method:** exhaustive table test of target kinds; integration test with owner descriptors.

### TEST-ANI-005 — Duplicate target refusal

- **Verifies:** AC-ANI-005.1, INV-ANI-002
- **Method:** unit tests on add and enable paths.

### TEST-ANI-006 — Frame keys and step curves

- **Verifies:** AC-ANI-006.1
- **Method:** unit tests over sprite frame keys and the discrete curve rule.

### TEST-ANI-007 — Binding asset scope

- **Verifies:** AC-ANI-007.1
- **Method:** property test over cross-asset targets with validator and command paths.

### TEST-ANI-008 — Events bounds and non-interference

- **Verifies:** AC-ANI-008.1, AC-ANI-008.2
- **Method:** unit test for bounds; property test comparing evaluation with and without events.

### TEST-ANI-009 — Reference policies complete

- **Verifies:** AC-ANI-009.1
- **Method:** integration: the reference table of DATA checked against references.md §1, plus validate.document over 200 generated documents.

### TEST-ANI-010 — Integer timeline and sprite timing

- **Verifies:** AC-ANI-010.1, AC-ANI-010.2
- **Method:** exhaustive conversion check over `u32` values 1..=65535 (the PXL frame duration range); property test on sprite start times.

### TEST-ANI-011 — Loop mapping

- **Verifies:** AC-ANI-011.1, AC-ANI-011.2, INV-ANI-001
- **Method:** exhaustive small-clip check and ping-pong reflection check.

### TEST-ANI-012 — Sampling hold and exact key values

- **Verifies:** AC-ANI-012.1
- **Method:** unit test at hold and key times.

### TEST-ANI-013 — Playback state changes and read-only queries

- **Verifies:** AC-ANI-013.1, AC-ANI-013.2, AC-ANI-013.5, AC-ANI-013.6, AC-ANI-013.7
- **Method:** property test of 10,000 query calls with state equality; unit tests of the restart rule, of the no-playback refusals, of base changes while Playing, and of the playback target deletion refusal.

### TEST-ANI-014 — Tick replay and exact advance

- **Verifies:** AC-ANI-014.1, AC-ANI-014.2, AC-ANI-014.3, AC-ANI-014.4
- **Method:** replay of 1,000 random tick sequences; unit test of the speed arithmetic; unit test of the late-tick cap (time.md §5.1, ADR-0668); unit test of last_tick after a stopping tick.

### TEST-ANI-015 — Event firing

- **Verifies:** AC-ANI-015.1, AC-ANI-015.2, AC-ANI-015.3
- **Method:** unit test of the Loop wrap reference list and of the wrap that moves only the clip time (time.md §5.3); property test of binding and ping-pong firing against the §5.2 formulas.

### TEST-ANI-016 — Stepping

- **Verifies:** AC-ANI-016.1, AC-ANI-016.2
- **Method:** property test over random clips and playheads, including binding stepping.

### TEST-ANI-017 — Cross-platform evaluation identity

- **Verifies:** AC-ANI-017.1, AC-ANI-019.3, AC-ANI-024.1
- **Method:** conformance run in which the emitted native x86-64, native aarch64 and wasm32 builds each agree with Noema's reference machine (ADR-0015) on 500 cases, compared with `to_bits`.

### TEST-ANI-018 — Segment kind matrix

- **Verifies:** AC-ANI-018.1, AC-ANI-018.2
- **Method:** exhaustive 21-pair test of key commands; property test of the neighbour rule.

### TEST-ANI-019 — Bezier time solve

- **Verifies:** AC-ANI-019.1, AC-ANI-019.2
- **Method:** numerical test over 100,000 random segments and degenerate handles.

### TEST-ANI-020 — Tangent formulas

- **Verifies:** AC-ANI-020.1, AC-ANI-020.2, AC-ANI-020.3, INV-ANI-006
- **Method:** unit test of the worked values; property test of the Linear-mode chords; round-trip of Free handles; property test that a stored tangent mode changes evaluation only on a Bezier segment that starts or ends at its key.

### TEST-ANI-021 — Constant and Linear formulas

- **Verifies:** AC-ANI-021.1
- **Method:** unit test of endpoints and midpoints.

### TEST-ANI-022 — Quaternion slerp

- **Verifies:** AC-ANI-022.1, AC-ANI-022.2, AC-ANI-022.3, AC-ANI-028.2
- **Method:** property tests over random unit quaternion pairs.

### TEST-ANI-023 — Key reduction bound

- **Verifies:** AC-ANI-023.1, AC-ANI-023.2, AC-ANI-023.3
- **Method:** property test over random polylines, including the step and unit counts of the reduction; unit test of the limit.

### TEST-ANI-024 — Evaluation order and non-finite refusal

- **Verifies:** AC-ANI-025.1, AC-ANI-025.2
- **Method:** unit test of refusals; property test of finite outputs.

### TEST-ANI-025 — Blend endpoint exactness

- **Verifies:** AC-ANI-027.1, AC-ANI-027.2, AC-ANI-027.3, AC-ANI-027.4
- **Method:** property tests of override endpoints, quaternion override, the output clamping, and the colour quantization of every colour step.

### TEST-ANI-026 — Additive identity and formulas

- **Verifies:** AC-ANI-028.1
- **Method:** property test of the zero-delta identity.

### TEST-ANI-027 — Mask resolution

- **Verifies:** AC-ANI-029.1
- **Method:** property test against an independent last-match reference.

### TEST-ANI-028 — Disabled and zero-weight layers

- **Verifies:** AC-ANI-030.1, AC-ANI-026.1, INV-ANI-008
- **Method:** property test of no-op layers; unit test of the class order; property test that every layer weight, mask weight and product lies in `[0, 1]` and is finite.

### TEST-ANI-029 — Conflict order

- **Verifies:** AC-ANI-031.1
- **Method:** property test of both sequential orders.

### TEST-ANI-030 — Missing rest values

- **Verifies:** AC-ANI-032.1
- **Method:** property test over bindings with missing rest entries.

### TEST-ANI-031 — IK boundary keeps keys unchanged

- **Verifies:** AC-ANI-033.1, AC-ANI-033.2, AC-ANI-033.3, AC-ANI-043.5, INV-ANI-007
- **Method:** replay test comparing document hashes before and after 1,000 evaluations; property test that `qry:anim.solved_pose` equals `qry:anim.evaluate` in `output` and the `solve_ik` adapter result in `bones` for 500 random IK bindings; unit test of `err:anim.ik_failed` with the RIG reason for 1,000 failing poses; property test of the `AfterIk` bake against the static solved pose.

### TEST-ANI-032 — Machine validation and closure

- **Verifies:** AC-ANI-034.1, AC-ANI-034.2, AC-ANI-034.3, INV-ANI-011, INV-ANI-013
- **Method:** property test over injected defects; unit test of cascades; property test of running-state removal (refusal while a runtime occupies the state, unchanged playbacks).

### TEST-ANI-033 — Parameter kind matrix

- **Verifies:** AC-ANI-035.1, AC-ANI-035.2, INV-ANI-012
- **Method:** exhaustive 96-combination test; unit test of the playback requirement.

### TEST-ANI-034 — Transition selection and replay

- **Verifies:** AC-ANI-036.1, AC-ANI-036.2, AC-ANI-036.3
- **Method:** property test against a reference chooser; replay test of 200-step sequences; property test of the step rule at a transition boundary (AC-ANI-036.3).

### TEST-ANI-035 — Exit rule boundaries

- **Verifies:** AC-ANI-037.1
- **Method:** unit test at the boundary local times.

### TEST-ANI-036 — Trigger consumption

- **Verifies:** AC-ANI-038.1
- **Method:** property test over random machines with shared triggers.

### TEST-ANI-037 — Crossfade endpoints and bounds

- **Verifies:** AC-ANI-039.1, AC-ANI-039.2, AC-ANI-039.3
- **Method:** property test of fade endpoints and of no interruption; unit test of duration bounds.

### TEST-ANI-038 — Machine step cost

- **Verifies:** AC-ANI-040.1, AC-ANI-040.2
- **Method:** perf-regression on the reference machine with the comparison count of the reference implementation; property test that only the base machine is stepped and that its initial runtime equals `MachineRuntime::initial`.

### TEST-ANI-039 — Procedural drivers

- **Verifies:** AC-ANI-041.1, AC-ANI-041.2, AC-ANI-041.3
- **Method:** numerical test of the Sine formula; property tests of bounds and continuity of Noise.

### TEST-ANI-040 — Limits enforced at the boundary

- **Verifies:** AC-ANI-002.1, AC-ANI-008.1, AC-ANI-043.2, AC-ANI-023.2, AC-ANI-054.1, AC-ANI-054.2, AC-ANI-054.3, AC-ANI-054.4, AC-ANI-054.5, AC-ANI-054.6, AC-ANI-054.7
- **Method:** unit test per acceptance criterion of REQ-ANI-054 (limits.md), each at the enforcement point named in limits.md §1 (one test per limit family; no duplicates).

### TEST-ANI-041 — Recorded driver sampling

- **Verifies:** AC-ANI-042.1, AC-ANI-042.2, AC-ANI-042.3, AC-ANI-042.4, AC-ANI-042.5
- **Method:** unit tests with a synthetic `BakedChannels` channel and an absent baked object; property test of evaluation after emptying the derived store; unit test of unpinned refusal; property test of the time bases.

### TEST-ANI-042 — Bake times and limits

- **Verifies:** AC-ANI-043.1, AC-ANI-043.2, AC-ANI-043.3, AC-ANI-043.4, AC-ANI-043.5, AC-ANI-043.6, AC-ANI-044.1
- **Method:** exhaustive time check; unit tests of refusals and limit codes; property tests of the job result, the AfterIk sample and the reconstruction bound.

### TEST-ANI-043 — Pose keying scope

- **Verifies:** AC-ANI-045.1, INV-ANI-014
- **Method:** property test that unnamed channels are unchanged; bake identity at sample times.

### TEST-ANI-044 — Tag expansion table

- **Verifies:** AC-ANI-046.1, AC-ANI-046.2, INV-ANI-015
- **Method:** exhaustive 20-case table test; property test of frame timing.

### TEST-ANI-045 — Retarget identity and rotation rule

- **Verifies:** AC-ANI-049.1, AC-ANI-049.2, AC-ANI-049.3, INV-ANI-016
- **Method:** property tests with identity map and random rest deltas; property test of the bone translation rule with random rest deltas and scales; bit-exact property test of the rotation rule `normalize(q ⊗ δ)` against the same computation on RIG's side (AC-RIG-051.5). The rotation test uses the two key-value kinds of AC-ANI-049.2 (unit-norm values, and `GEO_EPS_UNIT`-band values that are not unit, with `q` used as stored) and the refusal set of values outside the band; the comparison with RIG's `retarget_pose` runs through TEST-RIG-025.

### TEST-ANI-046 — Unmapped policy

- **Verifies:** AC-ANI-050.1, AC-ANI-050.2, AC-ANI-044.2
- **Method:** property test of Reject and Drop outcomes and of document-level targets; property test of clip.import_baked against the sampling times.

### TEST-ANI-047 — Onion poses and opacity

- **Verifies:** AC-ANI-051.1, AC-ANI-051.2, AC-ANI-051.3, AC-ANI-052.1, INV-ANI-017
- **Method:** property test against evaluation; exhaustive opacity table; unit test of query purity.

### TEST-ANI-048 — Playback controls bound to commands

- **Verifies:** AC-ANI-053.1
- **Method:** ui-interaction test of the seven transport controls.

### TEST-ANI-049 — Cycle and exit references under clip timing

- **Verifies:** AC-ANI-002.3, AC-ANI-035.2
- **Method:** property test of `clip.set_timing` against state cycle offsets and AtTime exits; unit test of the playback requirement of `animstate.set_param`.

### TEST-ANI-050 — Sprite-tag sequences agree with the timeline

- **Verifies:** AC-PXL-531.2, AC-ANI-046.3
- **Method:** property test over 1,000 random tags (frame counts 1 to 8, four directions, repeat counts 0 to 4): the clip's frame sequence equals `S` of drivers.md §5.1 and the sampled frame at local time equals the frame of drivers.md §5.2; the PXL side compares `qry:frame.playback_at` with the same clip (ADR-0488).

### TEST-ANI-051 — Playback target, edits and wrap rules

- **Verifies:** AC-ANI-013.3, AC-ANI-013.4, AC-ANI-014.3, AC-ANI-015.1, AC-ANI-015.3
- **Method:** unit tests of the single-tick late-tick case and the four-tick loop-wrap sequence of time.md §5.3; unit test of the refused target change; property test of layer-clip edits while playing.

## 2. Validation rules (validate.asset, validate.document)

DATA runs these rules through `validate.asset` and `validate.document` (queries; DATA owns the codes of the report). ANI owns
the rule ids and their meaning. A rule violation makes the stored data invalid; `W` rules are warnings that do not block commands.

| Rule | Checks | Refers to |
|---|---|---|
| R-ANI-01 | Clip duration in range; `additive_ref` in range | REQ-ANI-002, INV-ANI-001 |
| R-ANI-02 | Keys strictly increasing in time and inside `[0, duration]` | REQ-ANI-003, INV-ANI-003 |
| R-ANI-03 | Each key value has the target's value kind | REQ-ANI-004, INV-ANI-004 |
| R-ANI-04 | At most one enabled channel per target in a clip; unique targets per procedural or physics layer | REQ-ANI-005, INV-ANI-002 |
| R-ANI-05 | Frame keys name frames of the target sprite | REQ-ANI-006 |
| R-ANI-06 | Segment kinds allowed for the value kind (curves.md §1); Free handles within bounds | REQ-ANI-018, REQ-ANI-020, INV-ANI-006 |
| R-ANI-07 | Targets of a binding's clips, layers and machines lie in the binding's asset | REQ-ANI-007 |
| R-ANI-08 | Event times in `[0, duration]`; names and payloads valid | REQ-ANI-008 |
| R-ANI-09 | Layer weights, mask weights and speeds in range; layer names unique; source-channel drivers of the right shape | REQ-ANI-026, REQ-ANI-029, INV-ANI-008 |
| R-ANI-10 | Machine valid: entry is a state, state clips exist, transitions reference states, names unique, sizes bounded; every state's `cycle_offset` is within its clip's duration, and every `AtTime(t)` exit of a transition from a state has `t` within the source clip's duration | REQ-ANI-034, REQ-ANI-037, INV-ANI-011, INV-ANI-013 |
| R-ANI-11 | Parameter kinds of defaults and conditions match | REQ-ANI-035, INV-ANI-012 |
| R-ANI-12 | Every stored value is finite | REQ-ANI-025 |
| R-ANI-13 | Every channel's driver has a shape allowed for its target's value kind (model.md driver shape table); a `morph:` parameter is declared by its component descriptor (model.md morph weights) | REQ-ANI-003, REQ-ANI-004, ADR-0667 |
| R-ANI-14 | Every Recorded driver's baked source is a pinned project object (ADR-0660) | REQ-ANI-042 |
| R-ANI-W1 (warning) | Two layers of one class both have effective weight above 0 for one target | blending.md §6 |
| R-ANI-W2 (warning) | A channel targets a node absent from the effective tree (a generated node removed by regeneration); the channel is inactive | references.md §2 |
| R-ANI-R1 (referrer) | A layer refers to a clip (reported by `qry:clip.referrers`, blocks `cmd:clip.delete`) | REQ-ANI-009 |
| R-ANI-R2 (referrer) | A state refers to a clip (reported by `qry:clip.referrers`, blocks `cmd:clip.delete`) | REQ-ANI-009 |

## 3. Test budget

Tests run once per stacked round (coordinator checks), never per change. Each ANI test of §1 is a unit, property or numerical
test over the bounded inputs stated in its acceptance criteria, so the set stays inside VER's routine suite budget.
