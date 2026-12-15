# 10 — Verification: reference inputs, generators, snapshots, rubric and tests

Owner: GRM. This file names every test of the fauna grammars (`TEST-GRM-NNN`), the reference inputs and
negative fixtures they use, the random plan generator of the property tests, the default-plan snapshot, and
the rubric for the one subjective criterion. Test strategy and coverage rules for the whole product are
VER's (`verification/`); this file fixes the GRM-specific content.

Every test verifies at least one AC or INV of `01`–`09`. The requirements-to-test map is generated into
`traceability/requirements-index.md` by the validator.

---

## 1. Test layers

| Layer | Method used | Scope |
|---|---|---|
| Unit | `unit` | one function, one table, one rule |
| Property | `property` | random plans from §3, with fixed seeds |
| Exhaustive | `exhaustive` | every family default, every reference input, every limit boundary |
| Integration | `integration` | the full pipeline S0 to S11 with instrumentation |
| Replay | `replay` | interrupted and resumed jobs (`02` §4) |
| Round trip | `round-trip` | canonical encoding and JSON (`01` §4.2, `09` §5) |
| Conformance | `conformance` | hashes equal across native and wasm32 targets, and equal Noema's reference machine (`02` REQ-GRM-023, ADR-0015) |
| Snapshot | `snapshot` | the default-plan hash file (§4) |
| Golden image | `golden-image` | reference cell roles and reference sheets (§2) |
| MCP contract | `mcp-contract` | command error payloads across surfaces (`09` REQ-GRM-143) |
| Static analysis | `static-analysis` | field naming, forbidden state, forbidden colour fields |
| Human visual | `human-visual` | the one subjective criterion (§5) |

---

## 2. Reference inputs and negative fixtures

Each reference input is a `GrammarInput` (`01` §1.4): a plan, a seed, and `GrmArtInputs`. The seed of every
reference is `Seed(20260101)` unless stated. Each is run through S0 to S11.

| Id | Plan | `ppm` | `zoom` | Notes |
|---|---|---|---|---|
| `ref-humanoid-default` | `05` §2.1 defaults | 16.0 | 1.0 | upright |
| `ref-quadruped-default` | `05` §3.1 defaults, `foot_kind = Paw` | 16.0 | 1.0 | horizontal |
| `ref-quad-patterned` | `05` §3.4 worked set, surface plan of §3.4 | 32.0 | 1.0 | reference scenario creature |
| `ref-biped-default` | `05` §4.1 defaults | 16.0 | 1.0 | horizontal |
| `ref-bird-default` | `06` §1.1 defaults | 16.0 | 1.0 | Wing chains, Tarsus feet |
| `ref-fish-default` | `06` §2.1 defaults | 16.0 | 1.0 | no IK |
| `ref-insect-hexapod` | `06` §3.1 defaults, `leg_pairs = 3` | 16.0 | 1.0 | six legs |
| `ref-reptile-default` | `06` §4.1 defaults | 16.0 | 1.0 | sprawl |
| `ref-fict-hexapod` | `07` §3 | 16.0 | 1.0 | fictional |
| `ref-fict-tentacles` | `07` §4 accepted values | 16.0 | 1.0 | radial IK |
| `ref-fict-segmented` | `07` §5 accepted values (9 segments) | 16.0 | 1.0 | depth 10, FK legs |
| `ref-quadruped-hoof` | `05` §3.1 with `foot_kind = Hoof` | 16.0 | 1.0 | hoof feet |

**Expected diagnostics of every reference (§2a).** Each reference is a warning-only run unless stated. Every
reference with `joint_blend_m · ppm < 1` carries `blend_below_pixel` (one warning, `03` §10 item 2). At
`ppm = 16` and the default `joint_blend_m = 0.02`, that is every default reference. The readability warnings
of `08` §4 follow from the rest sizes; the list of `ref-quad-patterned` is computed in `08` §4.3:

| Reference | Expected warnings | Errors |
|---|---|---|
| `ref-quad-patterned` | 17 `part_below_readable` on Body parts, 32 on extremity primitives (16 toes, 16 claws), 1 `blend_below_pixel`: **50 in total** (the golden value of TEST-GRM-091) | none |
| `ref-quadruped-default` | the same kinds as `ref-quad-patterned` at `leg_radius_m = 0.032`, `ppm = 16`: every warning of `08` §4.3 whose `width_px` is below its limit at 16 ppm, plus `blend_below_pixel` (computed by TEST-GRM-091's procedure) | none |
| `ref-quadruped-hoof` | as `ref-quadruped-default` with the Hoof feet: no toe or claw warnings; the Hoof radius `0.7 · leg_radius_m` gives `width_px = 1.43`, which warns | none |
| `ref-humanoid-default`, `ref-biped-default`, `ref-bird-default`, `ref-fish-default`, `ref-insect-hexapod`, `ref-reptile-default`, `ref-fict-hexapod`, `ref-fict-tentacles`, `ref-fict-segmented` | readability warnings from §4 of `08` at the reference's `ppm`, and `blend_below_pixel` | none |

The reference sheet of `ref-quad-patterned` is the image of the copies of `04` §3 rendered by the canonical
renderer (`rendering/`). It is a golden image and is regenerated only by a documented process (VER).

**Negative fixtures, one per code (§2b).** Each row must fail with the stated code, at the stage stated in `08` §2.

| Id | Input | Expected |
|---|---|---|
| `neg-tentacles-8x8` | `07` §4 rejected form | `err:grm.plan_too_many_appendages` |
| `neg-spine-10` | `07` §5 with ten segments | `err:grm.plan_key_syntax` (13 elements) |
| `neg-depth-12` | a non-mirrored chain of 13 copies | `err:grm.plan_depth_exceeded` |
| `neg-appendages-49` | fictional plan with 49 appendage copies | `err:grm.plan_too_many_appendages` |
| `neg-chain-length-1` | an IK role on a one-link chain | `err:grm.ik_chain_length` |
| `neg-quad-q3` | `leg_radius_m = 0.10` on the §3.1 defaults (`front_upper_m = 0.21`, so `0.25 · min(0.21, 0.22) = 0.0525 < 0.10`; `0.10` lies inside the range `[0.008, 0.12]` of `05` §3, so S0 reaches the relation check) | `err:grm.param_relation_violated` (Q3) |
| `neg-key-left` | a segment named `left` | `err:grm.plan_key_syntax` |
| `neg-key-double-underscore` | a local key `leg__front` | `err:grm.plan_key_syntax` |
| `neg-key-12-mirrored` | a mirrored copy at depth 11 (12 local keys and a side) | `err:grm.plan_key_syntax` |
| `neg-duplicate-key` | two siblings named `leg` | `err:grm.plan_duplicate_key` |
| `neg-chain-detached` | a chain link with `attach t = 0.9` | `err:grm.plan_chain_detached` |
| `neg-symmetry` | a `Bilateral` spec under `Symmetry::None` | `err:grm.plan_symmetry_mismatch` |
| `neg-no-root` | the root is `Head` | `err:grm.plan_no_root` |
| `neg-profile` | a profile with one station | `err:grm.plan_profile_invalid` |
| `neg-spread` | `Spread::Radial { sweep_deg = 361 }` | `err:grm.plan_spread_invalid` |
| `neg-children-17` | a node with 17 children | `err:grm.plan_too_many_children` |
| `neg-segments-257` | an expansion of 257 copies | `err:grm.plan_too_many_segments` |
| `neg-extremity-toes-6` | a `Paw` with `toes = 6` (range 0 to 5, `01` §1.2) | `err:grm.plan_extremity_invalid` |
| `neg-ik-role-wing` | `IkRole::Foot` on a `Wing` leaf | `err:grm.ik_role_invalid` |
| `neg-family-invalid` | a SYN parameter update (`09` §2) naming the family `dragon`, which is none of the eight names of `09` §1 | `err:grm.plan_family_invalid` at S0 (family resolution), `08` §2 |
| `neg-pattern-name` | a binding whose `pattern` names no entry of `GrmArtInputs.patterns` | `err:grm.plan_pattern_binding_invalid` |
| `neg-pattern-period` | a bound pattern with period below `min_pattern_period_px` at `ppm = 16` | `err:grm.plan_pattern_binding_invalid` |
| `neg-mirror-degenerate` | a `Bilateral` spec with right offset `z = 0` | `err:grm.plan_mirror_degenerate` |
| `neg-chain-branching` | a `Limb` with two `Limb` children | `err:grm.plan_chain_branching` |
| `neg-rig-name` | a valid semantic key of eight local keys of seven characters each (63 bytes, `01` §2.1, ADR-0299) whose `RigName` (`02` §5.1, dots replaced by `__`, then `_` and the index) exceeds 64 bytes | `err:grm.rig_name_too_long` |
| `neg-pattern-sample` | an ART stub whose `sample_pattern` returns `Err` for one point | `err:grm.pattern_sample_failed` |
| `neg-semantic-collision` | an injected fault that gives two copies the same copy identity | `err:grm.semantic_key_collision` |
| `neg-internal` | an injected fault in S1 | `err:grm.internal` |
| `neg-nonfinite` | `t = NaN` | `err:grm.nonfinite_value` |
| `neg-version` | a plan header with `grammar_version = 2` | `err:grm.unknown_grammar_version` |
| `neg-param-range` | `splay_deg = 180.001` | `err:grm.param_out_of_range` |
| `neg-budget-bindings` | 33 bindings | `err:grm.budget_exceeded` |
| `neg-budget-vertices` | a plan with more than 65 536 vertices | `err:grm.budget_exceeded` |
| `neg-contract-1` to `neg-contract-8` | an injected fault that breaks condition k of `03` §9 (k = 1 to 8) | `err:grm.internal` at S11, with the condition in the detail |

**Negative fixtures per §9 condition of `03`.** The conditions of `03` §9 are exercised by the `neg-contract-k`
rows above; the fault injection is part of the S11 check and is a test-only build flag.

The reference sheet of `ref-quad-patterned` is the golden image; the golden warning list is the 50 warnings
of §2a.

---

## 3. Random plan generator

Property tests draw plans from one generator, `random_plan(seed)`, a pure function of a `Seed`. It draws:

- a family from the eight names of `09` §1, uniformly;
- every numeric field uniformly inside its `ParamRow` range (`05`, `06`), using `draw_unit_f64` of the seed
  (contracts.md §12) with index `field_ordinal`;
- every enum from its variant list uniformly;
- for `fictional`, a random `BodyPlan` under the **fictional draw constraints** below.

**Fictional draw constraints (constructive).** `07` §2 holds that no fictional-only rule exists, so the fictional draw
builds the plan top-down and makes each S0 rule of `02` §2.1 true by construction. It checks nothing afterwards and
never rejects. The rules, numbered for reference:

- **F1 Root.** `Trunk`, `Spread::None`, `Mirror::None`, `count = 1`; `root_pitch` uniform in `[0, pi/2]` over the canonical steps.
- **F2 Keys.** A copy's local key is its role name followed by its sibling index (`leg0`, `leg1`, …). It matches
  `[a-z][a-z0-9_]{0,31}`, contains no `__`, does not end in `_`, and is neither `left` nor `right`. Siblings are distinct.
- **F3 Symmetry.** `common.symmetry = Bilateral` exactly when the plan contains a `Mirror::Bilateral` spec. The draw has
  1 to 6 bilateral specs. The right copy's attach `offset_m[2]` is drawn in `(0, 0.02]` m, so R-MIR holds.
- **F4 Chains.** A chain root's attach `t` is drawn in `[0, 1]`. Every chain link below a chain root has `t = 1.0` and
  `offset_m = [0, 0, 0]`, so `plan_chain_detached` cannot occur. A chain-class copy has at most one chain-class child.
  A chain has 1 to 4 links, which is inside the 2 to 8 limit of `08` §3 for every IK chain.
- **F5 IK.** Every non-leaf link has `IkRole::None`. A one-link chain has `IkRole::None`. A `Wing` or `Antenna` leaf has
  `IkRole::None`. A `Limb` leaf of a chain of 2 to 4 links may draw `Foot`, `Hand` or `Tip` only with an extremity of the
  pairing table of `03` §7.1 (`Foot` with `Paw`, `Hoof`, `Tarsus` or `Tip`; `Hand` with `Hand` or `Tip`; `Tip` with `Tip`).
  A leaf with `IkRole::None` draws any extremity of `01` §1.2.
- **F6 Spread.** `Spread::None` only with `count = 1`. `Spread::Along` with `count >= 2` has `t0 != t1`. `Spread::Radial`
  has `sweep_deg` in `(0, 360]`.
- **F7 Profiles.** 2 to 8 stations, `t` strictly increasing from `0.0` to `1.0`, radii inside the ranges of `01` §1.
- **F8 Counts.** At most 16 children per node, at most 32 copies per spec, and at most 6 bilateral specs. The draw adds
  copies while it builds the tree and stops adding a branch at depth 10, so a mirrored copy never reaches depth 11. Its
  totals stay under 256 copies and 48 appendage copies, and the draw tests both totals as it adds each spec.
- **F9 Extremities.** Every parameter inside its range of `01` §1.2; `Paw.toes` in `0..=5`.
- **F10 Bindings.** No `PatternBinding` is drawn. Binding rules are exercised by the negative fixtures of §2 only.

A plan drawn this way passes S0 with no error, so the fictional draw needs no rejection and returns a value on every seed.

**Rejection sampling for the family draws.** Every family draw (the seven animal families) is subject to the
cross-field rules of its file: H1 to H4 (`05` §2.3), Q1 to Q5 (`05` §3.3), B1 to B4 (`05` §4.3), IN1 to IN3 and
BI1 to BI4 and RP1 to RP4 (`06`), and FI2 (`06`). The generator draws each numeric field and enum as above, then checks
the rules of the family. The fictional family has no cross-field rule of its own (`07` §2), so it is never rejected. If a rule fails, the generator redraws the whole plan with the
index `field_ordinal + attempt · 1000`, for `attempt = 1, 2, …`, **at most 64 attempts** per plan. If all 64 attempts
are rejected, the generator returns `Err(GeneratorExhausted)` for that seed, and the property test counts the seed as
skipped. The property test fails if more than 1 % of seeds in a run are skipped. The seed-to-plan mapping is
therefore total and documented, not "retry until valid". The rejection rule applies to every family draw and to no
fictional draw, whose constraints above are constructive.

**Generators and their uses.** Four pure functions of a `Seed`, each using `draw_unit_f64` (contracts.md §12) with the
index rule stated for it:

- `random_plan(seed)`: a valid plan. Family draws pass the rejection rule; fictional draws follow F1 to F10. Every
  value passes S0 with no error.
- `random_edit(plan, seed)`: a valid edit. It redraws one numeric field (never `count`, unless the test says so) inside
  its range. For a family plan the rejection rule applies to the edited plan. For a fictional plan the edit is accepted
  only if the edited plan still satisfies F1 to F10, with the same 64-attempt bound and the same `GeneratorExhausted`
  failure. The edit field is drawn with index `field_ordinal`.
- `random_invalid_plan(seed)`: `random_plan(seed)` with two numeric fields replaced by values outside their declared
  ranges (`01` §1, `05` to `07`). The fields and values are drawn with index `field_ordinal + 500 000`. S0 step 2
  (`02` §2.1) reports each out-of-range field, so the diagnostic list has at least two entries.
- `random_invalid_edit(seed)`: `random_edit`'s draw with its one field replaced by a value outside its range, drawn with
  index `field_ordinal + 500 000`.

The negative fixtures of §2 are authored, not drawn. The two invalid generators are the only drawn invalid inputs, and
only the acceptance criteria and tests below name them. Every other use of a random draw is valid-only.

| Item | Draw | Class |
|---|---|---|
| AC-GRM-002.1 / TEST-GRM-003 (round trip, 10 000 seeds) | `random_plan` | valid only |
| AC-GRM-004.3 (mirror pairs, jitter, 500 plans) | `random_plan` with `scale_jitter` in (0, 0.15] and `asymmetry = 0` | valid only |
| AC-GRM-006.1 / TEST-GRM-011 (permutation, 1 000 plans) | `random_plan` | valid only |
| AC-GRM-008.1 / TEST-GRM-013 (key uniqueness, 500 plans) | `random_plan` | valid only |
| AC-GRM-010.1 / TEST-GRM-016 (numeric edits keep keys, 500 edits) | `random_edit`, field not `count` | valid only |
| AC-GRM-021.1 / TEST-GRM-027 (reuse equals recomputation, 200 plans, one edit each) | `random_plan`, then `random_edit` | valid only |
| AC-GRM-070.1 / TEST-GRM-060 (humanoid keys, 500 sets satisfying H1 to H4) | `random_plan` with the humanoid family | valid only |
| TEST-GRM-106 (family keys, 500 family plans) | `random_plan` | valid only |
| TEST-GRM-108 (limits in every artifact set, 1 000 plans) | `random_plan` | valid only |
| AC-GRM-142.1 / TEST-GRM-095 (ids survive numeric edits, 500 edits) | `random_edit` | valid only |
| AC-GRM-143.1 / TEST-GRM-096 (JSON round trip, 5 000 plans) | `random_plan` | valid only |
| AC-GRM-122.1 / TEST-GRM-086 (diagnostic order, 1 000 plans) | `random_invalid_plan` | deliberately invalid |
| AC-GRM-141.1 / TEST-GRM-094 (rejected edit leaves state unchanged, 200 edits) | `random_invalid_edit` | deliberately invalid |

The tests of the table that use `random_plan` for families check the family rejection rule's failure budget: a seed
that exhausts its 64 attempts counts as skipped, and more than 1 % skipped fails the test.

---

## 4. Default-plan snapshot

The snapshot file `grammar-default-hashes.txt` lists one line per animal family: its name and the BLAKE3 hash of
the canonical encoding of its default `CreaturePlan` (`01` §4.2). The file is **committed with the source**, and
its values are computed from the specification's constants before the first build of the library. It is never
written by a build. Every later build compares against it (`01` AC-GRM-014.1). A mismatch fails the build; a
deliberate change updates the file in the same change as a `GRM_GRAMMAR_VERSION` increment and an ADR. The
`fictional` family has no default and no line. The file lives with the library's test data in the
implementation repository (`implementation/`).

---

## 5. Subjective rubric (AC-GRM-074.2)

The criterion is judged by a human reviewer on the reference sheet `ref-quad-patterned`. The rubric has four
yes or no questions:

1. Are the bars visible on the trunk and on the tail, and are they on the trunk and tail only?
2. Are the spots visible on the head, and on no other part?
3. Is the belly visibly darker than the back (the countershade)?
4. Are the four legs separated in the silhouette at 1:1 at `ppm = 32`, with a visible gap between each pair of
   adjacent legs? The readability warnings of `08` §4.3 are expected for the legs and do not by themselves fail
   this question; the question asks what the reviewer sees in the sheet.

The criterion passes when all four answers are yes. The reference material is the textual target of ADR-0014
and the measurable constraints of `05` §3.4. No external reference image is used, because none was supplied.
The exact cell roles behind the sheet are checked by AC-GRM-074.3, so the subjective check is paired with an
exact one.

---

## 6. Tests

Each test is a heading and its fields. `Method` names the procedure; the procedure uses only the inputs of §2
and §3.

### TEST-GRM-001 — Family templates are valid at defaults
- **Verifies:** AC-GRM-001.1
- **Method:** Run S0 on each family's default plan and assert zero diagnostics of severity Error.

### TEST-GRM-002 — Family and fictional plans give identical artifacts
- **Verifies:** AC-GRM-001.2, AC-GRM-110.1
- **Method:** For each family default, build a fictional plan from its `BodyPlan` and compare the encoded `CreatureArtifacts` byte for byte.

### TEST-GRM-003 — Plan round trip over 10 000 plans
- **Verifies:** AC-GRM-002.1
- **Method:** For seeds 1..=10 000, `random_plan(seed)` encodes, decodes, and re-encodes; both comparisons must hold.

### TEST-GRM-004 — Schema prefix checked first
- **Verifies:** AC-GRM-002.2
- **Method:** Flip the first byte of an encoding, decode, and assert `unknown_grammar_version` with no field read (instrumented decoder).

### TEST-GRM-005 — Field naming
- **Verifies:** AC-GRM-003.1
- **Method:** Static scan of every `f64` field of the types of `01` §1; each name matches the suffix rule.

### TEST-GRM-006 — Degree conversion constants
- **Verifies:** AC-GRM-003.2
- **Method:** Call the one conversion function with 180 and 90 and compare with the two literal values.

### TEST-GRM-007 — Mirror sides
- **Verifies:** AC-GRM-004.1
- **Method:** For every bilateral spec of the defaults, check the sign of attach z against the side.

### TEST-GRM-008 — Trunk axis by root pitch
- **Verifies:** AC-GRM-004.2
- **Method:** For each family default, compare the trunk's tip minus base with `length_m` times the axis from `root_pitch`.

### TEST-GRM-009 — Attach point formula
- **Verifies:** AC-GRM-005.1
- **Method:** For random attach values, compare the attach point with `(t · L + o_x, o_y, o_z)` within 1e-12 m.

### TEST-GRM-010 — Downward leg direction
- **Verifies:** AC-GRM-005.2
- **Method:** Under an untransformed parent, bend -90 and splay 0 give a direction with `|d.y + 1| <= 1e-12` and `|d.x| <= 1e-12`.

### TEST-GRM-011 — Child-order permutation invariance
- **Verifies:** AC-GRM-006.1
- **Method:** For 1 000 random plans, permute each `children` vector 20 times and compare expanded lists and artifacts.

### TEST-GRM-012 — Copy count table
- **Verifies:** AC-GRM-007.1
- **Method:** For count 1..=32 and both mirror values under `P` parent copies, compare expanded counts with `P·c` or `P·2c`.

### TEST-GRM-013 — Key uniqueness
- **Verifies:** AC-GRM-008.1, INV-GRM-003
- **Method:** For the reference inputs and for 500 random plans, assert that no two copies share a copy identity `(ancestor path, key, ordinal)` (`01` §2.5) and no two share a `DerivationKey` (`contracts.md` §6.3). A repeated `(key, ordinal)` pair is allowed only where the two copies have different ancestor paths; the test lists every such pair and checks that its ancestor paths differ. `ref-insect-hexapod` (three `thorax.leg.right.shin` copies with ordinal 0) is the reference case.

### TEST-GRM-014 — Key syntax cases
- **Verifies:** AC-GRM-008.2
- **Method:** Submit the keys `Leg`, `left`, `1leg`, `a..b`, a 33-character key, and `leg_front`; expect the first five to fail with `plan_key_syntax` and the last to pass.

### TEST-GRM-015 — Ordinals per side and parent
- **Verifies:** AC-GRM-009.1
- **Method:** A bilateral `count = 3` spec under two parent copies; check ordinals 0, 1, 2 under each parent and each side.

### TEST-GRM-016 — Stable keys under edits
- **Verifies:** AC-GRM-010.1, AC-GRM-010.2
- **Method:** Apply 500 random numeric edits and compare `(key, ordinal)` sets; raise `count` from `a` to `b` and check that exactly the new pairs are added.

### TEST-GRM-017 — Appendage counts
- **Verifies:** AC-GRM-011.1, AC-GRM-111.1
- **Method:** Fictional plans with 0, 1, 2, 3, 5, 6, 8, 12, 24 and 48 appendage copies pass; 49 fails with `plan_too_many_appendages`.

### TEST-GRM-018 — Spread placement
- **Verifies:** AC-GRM-012.1, AC-GRM-012.2
- **Method:** Compare `Along` attach values and `Radial` splays of copy `i` with the formulas within 1e-12.

### TEST-GRM-019 — Symmetry mismatch
- **Verifies:** AC-GRM-013.1
- **Method:** A `Symmetry::None` plan with one bilateral spec fails with `plan_symmetry_mismatch`.

### TEST-GRM-020 — Default plan hash snapshot
- **Verifies:** AC-GRM-014.1
- **Method:** Compare the BLAKE3 hash of each family's default encoding with `grammar-default-hashes.txt` (§4).

### TEST-GRM-021 — Chain joints coincide
- **Verifies:** AC-GRM-015.1, INV-GRM-001
- **Method:** For each chain link of the reference inputs, compare the attach point with the parent's tip within 1e-12 m.

### TEST-GRM-022 — Segment limit
- **Verifies:** AC-GRM-016.1
- **Method:** Expand a plan that would produce 257 copies and assert `plan_too_many_segments` with no record past 256.

### TEST-GRM-023 — Root rules
- **Verifies:** AC-GRM-017.1
- **Method:** Non-Trunk root, `count = 2` root and bilateral root each fail with `plan_no_root`.

### TEST-GRM-024 — Attach range
- **Verifies:** AC-GRM-018.1
- **Method:** Submit `t` = -0.001, 1.001, `splay_deg` = ±180.001 and `t` = NaN; expect `param_out_of_range`, `param_out_of_range`, `param_out_of_range` and `nonfinite_value`.

### TEST-GRM-025 — Profile rules
- **Verifies:** AC-GRM-019.1
- **Method:** One station, non-increasing `t`, first `t` not 0, last `t` not 1 each fail with `plan_profile_invalid`; 2 and 8 stations pass.

### TEST-GRM-026 — Stage order and outputs
- **Verifies:** AC-GRM-020.1, AC-GRM-020.2
- **Method:** Record the stage records and the fields each stage changes; compare the order and the field sets with `02` §2.

### TEST-GRM-027 — Reuse equals recomputation
- **Verifies:** AC-GRM-021.1, INV-GRM-005
- **Method:** For 200 random plans with one random edit each, compare incremental and fresh artifacts field by field with bit-exact `f64` equality.

### TEST-GRM-028 — One leg edit recomputes one copy
- **Verifies:** AC-GRM-021.2
- **Method:** Edit one leg's length on `ref-quadruped-default` and count the S2 and S3 recomputations instrumented in the pipeline.

### TEST-GRM-029 — Dirty propagation
- **Verifies:** AC-GRM-022.1, AC-GRM-022.2
- **Method:** Edit one copy and count the S5 set; change one binding and count the S9 and S10 sets.

### TEST-GRM-030 — Cross-platform hash equality
- **Verifies:** AC-GRM-023.1
- **Method:** Compute the BLAKE3 of the canonical encoding of each reference's artifacts on native x86-64, native aarch64 and wasm32, and compare.

### TEST-GRM-031 — Step bounds
- **Verifies:** AC-GRM-024.1
- **Method:** Instrument every job step of the reference inputs; assert the bounds of `02` §4.1.

### TEST-GRM-032 — Resume equals uninterrupted run
- **Verifies:** AC-GRM-024.2
- **Method:** For each step index of `ref-quad-patterned`, interrupt after the step, resume from `GrammarJobState`, and compare the artifacts.

### TEST-GRM-033 — Cancellation leaves nothing
- **Verifies:** AC-GRM-025.1
- **Method:** Cancel after each step, and assert no artifact is returned and no derived-store entry exists for the input hash.

### TEST-GRM-034 — Derived id independence
- **Verifies:** AC-GRM-026.1, AC-GRM-026.2
- **Method:** Change lengths, radii, seed, `ppm` and pattern parameters and compare every derived id; check the bone, part and collider of one copy have distinct ids.

### TEST-GRM-035 — Error stops the pipeline
- **Verifies:** AC-GRM-027.1
- **Method:** A plan failing S0 returns S0 diagnostics only and an empty artifact set.

### TEST-GRM-036 — Mesh budget
- **Verifies:** AC-GRM-028.1
- **Method:** A plan with more than 65 536 vertices fails with `budget_exceeded` and `measured` equal to the count.

### TEST-GRM-037 — Static purity check of the emitted code
- **Verifies:** AC-GRM-029.1
- **Method:** Static scan of the Rust emitted for the grammar library (ADR-0015) for `static mut`, `thread_local!`, interior-mutability state, `std::time`, `std::fs`, `std::env` and `rand`. The scan is a regression check; the purity of the stages is guaranteed by Noema's kernel when the library is committed.

### TEST-GRM-038 — Bone names and parents
- **Verifies:** AC-GRM-030.1
- **Method:** Compare bone `i` name and parent with `segments[i]` for every reference input.

### TEST-GRM-039 — Bind equals rest
- **Verifies:** AC-GRM-031.1
- **Method:** Compare the bind and rest transform bit patterns for every bone of every reference input.

### TEST-GRM-040 — Ground placement
- **Verifies:** AC-GRM-032.1, AC-GRM-032.2
- **Method:** Minimum foot-contact `y` within 1e-12 for footed references; minimum tail `y` within 1e-12 for the fish reference.

### TEST-GRM-041 — Skin weight properties
- **Verifies:** AC-GRM-033.1, AC-GRM-033.2, AC-GRM-033.3, INV-GRM-006
- **Method:** For every Body vertex of the references: influence count, owner-parent-children membership, weight sum; check a joint vertex at 0.5/0.5; check every extremity vertex has weight 1.

### TEST-GRM-042 — Socket positions
- **Verifies:** AC-GRM-034.1
- **Method:** For each copy of the references, compare the `head`, `tip`, `mid` sockets and the eye sockets of head copies with the §5 table within 1e-12 m.

### TEST-GRM-043 — Collider primitives and budget
- **Verifies:** AC-GRM-035.1
- **Method:** Every collider is a capsule or sphere with radius at least 0.0005 m, and the count is at most 256.

### TEST-GRM-044 — Chain formation rules
- **Verifies:** AC-GRM-036.1
- **Method:** Submit the negative cases of `03` §7.1 and compare codes; check the reference chains have the lengths and roles of `05`–`07`.

### TEST-GRM-045 — Targets and pole direction
- **Verifies:** AC-GRM-037.2
- **Method:** Pole vector sign and magnitude for three-link chains per `03` §7.4.

### TEST-GRM-046 — Contact points
- **Verifies:** AC-GRM-038.1
- **Method:** Count contacts of the built skeleton (RIG `build_skeleton`) against Foot leaves on the references, compare each leaf's `r_c` with `04` §5.4 (ADR-0298), and compare each contact's `ContactPoint.radius` with the `PlanJoint.contact_radius` GRM set, which must equal `r_c` exactly (ADR-0566; `03` §2.1).

### TEST-GRM-047 — IK chain validity on the references
- **Verifies:** AC-GRM-040.1, INV-GRM-007, AC-GRM-037.1
- **Method:** For each IK chain of the references, check contiguity, length `2..=8`, and that target and pole are at rest positions within 1e-12 m.

### TEST-GRM-048 — Joint limit rows
- **Verifies:** AC-GRM-039.1
- **Method:** Compare every bone's limit with the §8.1 row selected by its role and position, and check every row contains zero.

### TEST-GRM-049 — Blend width in pixels
- **Verifies:** AC-GRM-041.1
- **Method:** Plans with `joint_blend_m · ppm` at 0.99 and 1.00 warn and pass respectively.

### TEST-GRM-050 — Topology independent of joint blend
- **Verifies:** AC-GRM-041.2
- **Method:** Two artifact sets differing only in `joint_blend_m` (0.02 and 0.03) have bit-identical index buffers for every Body part, and at least one vertex has different skin weights in the two sets. A joint limit does not enter the mesh, so the test uses `joint_blend_m`, not a limit.

### TEST-GRM-051 — Cell grid partition
- **Verifies:** AC-GRM-050.1, INV-GRM-008
- **Method:** For every Body part of the references, the triangle pairs partition into `R · K` cells, and `cells.len() = R · K`.

### TEST-GRM-052 — Pattern sample and phase
- **Verifies:** AC-GRM-051.1, AC-GRM-051.2
- **Method:** Compare each cell's role with the §2.3 rule for a fixed binding; check phases lie in `[0, 1)` and recompute equal.

### TEST-GRM-053 — Countershade and outline rules
- **Verifies:** AC-GRM-052.1, AC-GRM-052.2
- **Method:** On `ref-quad-patterned`, check every Shadow cell is a countershade or a feature, and Outline appears only on rings 0 and R-1.

### TEST-GRM-054 — Binding selection by prefix
- **Verifies:** AC-GRM-053.1
- **Method:** Check the prefix and first-match cases of `04` §2.6.

### TEST-GRM-055 — Extremity geometry
- **Verifies:** AC-GRM-054.1, AC-GRM-054.2, AC-GRM-054.3
- **Method:** Count primitives at the corners of each variant's parameter range; check no vertex pair is within 1e-6 m across primitives; run GEO's Mesh3 check and require the components to be closed.

### TEST-GRM-056 — Contact radii
- **Verifies:** AC-GRM-055.1
- **Method:** For each variant over its parameter range corners, compare the contact radius with `04` §5.4 and compute the minimum `y` over the extremity's vertices relative to the tail; for every Foot variant it equals `-r_c` within `1e-12` m, and no vertex lies below it.

### TEST-GRM-057 — Region records
- **Verifies:** AC-GRM-056.1
- **Method:** Count regions against Body copies, check dense ids `0..n-1` in the order of `(key bytes, expansion index)`, check that every name equals `key#expansion_index`, and check that all names are pairwise distinct for `ref-insect-hexapod` (three `thorax.leg.right.shin` copies with ordinal 0) and `ref-quad-patterned`.

### TEST-GRM-058 — No colour in surface records
- **Verifies:** AC-GRM-057.1
- **Method:** Static check of `PartSurface`, `RegionRecord` and `PatternBinding` for colour-typed fields.

### TEST-GRM-059 — Surface limits
- **Verifies:** AC-GRM-058.1
- **Method:** 33 bindings, 17 `Roles` entries and 65 `Keys` entries each fail with the stated codes.

### TEST-GRM-060 — Humanoid keys and upright rest
- **Verifies:** AC-GRM-070.1, AC-GRM-070.2
- **Method:** Compare the default humanoid key set with `05` §2.2, and for 500 random humanoid parameter sets that satisfy H1 to H4 (`random_plan` with the humanoid family), compare the expanded key set with §2.2. Check the trunk axis and, for both Foot contacts, `min(position.y - radius)` against 0 within `1e-12`.

### TEST-GRM-061 — Humanoid constraints
- **Verifies:** AC-GRM-071.1
- **Method:** Boundary plans for H1 to H4 at the stated thresholds.

### TEST-GRM-062 — Quadruped keys and hoof variant
- **Verifies:** AC-GRM-072.1, AC-GRM-072.2
- **Method:** Count the 18 segments and 4 Paw extremities at defaults; check the hoof variant carries Hoof and no Paw.

### TEST-GRM-063 — Reference quadruped passes its constraints
- **Verifies:** AC-GRM-073.1
- **Method:** Evaluate Q1 to Q5 with the §3.4 values.

### TEST-GRM-064 — Reference surface bindings select the intended copies
- **Verifies:** AC-GRM-074.1
- **Method:** For the §3.4 set, list the copies each binding selects and compare with trunk, tail, head and no leg.

### TEST-GRM-065 — Reference sheet, human review
- **Verifies:** AC-GRM-074.2
- **Method:** Render `ref-quad-patterned` and judge it with the four questions of §5.

### TEST-GRM-066 — Exact cell roles of the reference
- **Verifies:** AC-GRM-074.3
- **Method:** Compare the cell roles of the trunk, tail and head copies with the values produced by `04` §3 for the stated bindings and phases, cell for cell.

### TEST-GRM-067 — Biped keys and chains
- **Verifies:** AC-GRM-075.1
- **Method:** Compare the default biped segments with `05` §4.2; check the chain lengths and the forelimb pole sign.

### TEST-GRM-068 — Biped constraints
- **Verifies:** AC-GRM-076.1
- **Method:** Boundary plans for B1 at `0.6` and `0.59` times the body length.

### TEST-GRM-069 — ParamRow declarations
- **Verifies:** AC-GRM-077.1
- **Method:** Compare each mammal parameter type's fields with its `ParamRow` rows and check defaults lie in ranges.

### TEST-GRM-070 — Bird keys and chains
- **Verifies:** AC-GRM-090.1
- **Method:** Count the 14 bird copies, the two IK chains and the two Wing chains without IK.

### TEST-GRM-071 — Bird constraints
- **Verifies:** AC-GRM-090.2
- **Method:** BI1 to BI4 boundary and failure cases.

### TEST-GRM-072 — Fish keys and no IK
- **Verifies:** AC-GRM-091.1
- **Method:** Compare the fish segment set with `06` §2.2 and check the IK chain list is empty.

### TEST-GRM-073 — Pectoral directions
- **Verifies:** AC-GRM-091.2
- **Method:** Compare the right and left pectoral bone directions with `(0, 0, 1)` and `(0, 0, -1)`.

### TEST-GRM-074 — Fish constraints
- **Verifies:** AC-GRM-091.3
- **Method:** FI1 to FI3 failure and pass cases.

### TEST-GRM-075 — Insect legs
- **Verifies:** AC-GRM-092.1
- **Method:** For each `leg_pairs` in 1..=4, count femurs, compare attach values and count IK chains.

### TEST-GRM-076 — Insect splay signs
- **Verifies:** AC-GRM-092.2
- **Method:** Compare each femur's splay with `∓leg_splay_deg`.

### TEST-GRM-077 — Insect constraints
- **Verifies:** AC-GRM-092.3
- **Method:** IN1 to IN3 failure and pass cases; `leg_pairs` range check.

### TEST-GRM-078 — Reptile keys and sprawl
- **Verifies:** AC-GRM-093.1
- **Method:** Compare the reptile segment set with `06` §4.2 and check the right upper limb direction signs.

### TEST-GRM-079 — Reptile constraints
- **Verifies:** AC-GRM-093.2
- **Method:** RP1 to RP4 failure and pass cases.

### TEST-GRM-080 — No family-owned pattern type
- **Verifies:** AC-GRM-094.1
- **Method:** Static scan of the grammar crate for type names containing `Pattern`; only `PatternBinding` is allowed.

### TEST-GRM-081 — Fictional worked counts
- **Verifies:** AC-GRM-112.1
- **Method:** Expand the three worked fictional plans and compare copy and appendage counts with §3, §4, §5 of `07`.

### TEST-GRM-082 — Fictional negative fixtures
- **Verifies:** AC-GRM-113.1
- **Method:** Run `neg-tentacles-8x8` and the eleventh-segment spine and compare codes.

### TEST-GRM-083 — Tentacle IK chains
- **Verifies:** AC-GRM-114.1
- **Method:** For the §4 tentacles, check six links, pole at joint 3 and the Tip target within 1e-12 m.

### TEST-GRM-084 — Code-to-stage table
- **Verifies:** AC-GRM-120.1
- **Method:** One negative fixture per code of `08` §2; compare the stage of each diagnostic.

### TEST-GRM-085 — No allocation past the copy limit
- **Verifies:** AC-GRM-121.1
- **Method:** Instrument the allocator while expanding a 257-copy plan and count copy-record allocations.

### TEST-GRM-086 — Diagnostic order
- **Verifies:** AC-GRM-122.1
- **Method:** For 1 000 random invalid plans, check the diagnostics are sorted by `(stage, key bytes, code)`.

### TEST-GRM-087 — Limit boundaries
- **Verifies:** AC-GRM-123.1
- **Method:** At each checked limit of `08` §3, the value passes and the value plus one fails.

### TEST-GRM-088 — Readability thresholds
- **Verifies:** AC-GRM-124.1
- **Method:** Parts at `width_px` 1.99 and 2.00, and blends at 0.99 and 1.00, emit or omit warnings as stated.

### TEST-GRM-089 — Warning-only run completes
- **Verifies:** AC-GRM-125.1
- **Method:** A plan whose blend is below one pixel completes with exactly one `blend_below_pixel` warning.

### TEST-GRM-090 — Readability ignores the seed
- **Verifies:** AC-GRM-126.1
- **Method:** Compare diagnostics for two seeds on the same plan.

### TEST-GRM-091 — Reference warnings
- **Verifies:** AC-GRM-125.1, AC-GRM-124.1
- **Method:** Run `ref-quad-patterned` and compare its diagnostics list with the golden value of §2a: exactly 50 warnings (17 Body-part `part_below_readable`, 32 extremity `part_below_readable` for 16 toes and 16 claws, 1 `blend_below_pixel`) and no error.

### TEST-GRM-092 — Schema and common-model codes reused, not redefined
- **Verifies:** AC-GRM-002.2
- **Method:** Static check that the codes `unknown_grammar_version`, `param_out_of_range`, `param_relation_violated`, `nonfinite_value` and `budget_exceeded` are defined once in `../common.md` §4, that every fauna file refers to them there, and that no fauna file defines any of them. The check also confirms that `GrmStage`, `GrmDiagnostic`, `GrmPlanHeader` and `GrmErrorCode` are defined only in `common.md` (ruling R6.7).

### TEST-GRM-093 — Library descriptor matches the tables
- **Verifies:** AC-GRM-140.1
- **Method:** Compare the descriptor's family names and rows with `05`, `06` and `09` §1.

### TEST-GRM-094 — Rejected edit leaves state unchanged
- **Verifies:** AC-GRM-141.1, INV-GRM-013
- **Method:** Apply 200 invalid edits and compare the plan with its prior value.

### TEST-GRM-095 — Ids survive numeric edits
- **Verifies:** AC-GRM-142.1
- **Method:** Apply 500 random numeric edits and compare derived ids for keys present before and after.

### TEST-GRM-096 — Plan JSON round trip
- **Verifies:** AC-GRM-143.1
- **Method:** Encode and decode 5 000 random plans as JSON and compare; check JSON keys against Rust field names.

### TEST-GRM-097 — Error payload across surfaces
- **Verifies:** AC-GRM-143.2
- **Method:** Send one invalid plan through the MCP tool, the CLI and the UI transition and compare the `CommandError` JSON bytes.

### TEST-GRM-098 — Inspection is read only
- **Verifies:** AC-GRM-144.1
- **Method:** Query the artifacts and compare the state before and after, and check no effect is returned.

### TEST-GRM-099 — Insect attachment points
- **Verifies:** INV-GRM-001, AC-GRM-092.4
- **Method:** For the default insect, check the head base equals the thorax tip, each antenna base equals the thorax tip plus `[0, 0, ±0.25 · thorax_width_m]`, and the thorax root has role `Trunk`.

### TEST-GRM-100 — Key syntax boundaries
- **Verifies:** AC-GRM-008.2, AC-GRM-008.1
- **Method:** Keys of 32 and 33 characters, `leg__front`, a trailing `_`, `left` and `right` as local keys; semantic keys of 12 and 13 elements with and without a mirrored side element; a semantic key of 64 and of 65 bytes (ADR-0299).

### TEST-GRM-101 — Every segment has a valid profile
- **Verifies:** AC-GRM-019.1, AC-GRM-072.1
- **Method:** For each default plan of §4 of `05` and `06`, and for each reference of §2, every segment's profile passes S0 (R-PROF), with one station and with NaN radius each failing `err:grm.plan_profile_invalid`.

### TEST-GRM-102 — Chain structure
- **Verifies:** INV-GRM-001, AC-GRM-015.1
- **Method:** A chain-class copy with two chain-class children fails with `err:grm.plan_chain_branching`; a chain link with `attach t` below 1.0 (other than the abdomen's `t = 0.0` root attach, which is not a chain link) fails with `err:grm.plan_chain_detached`.

### TEST-GRM-103 — Mirror and rig name
- **Verifies:** AC-GRM-004.1, AC-GRM-030.1
- **Method:** A `Bilateral` spec with right offset `z <= 0` fails with `err:grm.plan_mirror_degenerate`; the fixture `neg-rig-name` (a valid 63-byte semantic key whose `RigName` exceeds 64 bytes) fails with `err:grm.rig_name_too_long`; the valid mirror at `z = 1e-9` passes.

### TEST-GRM-104 — Fault injection covers the S11 contract checks
- **Verifies:** INV-GRM-004, AC-GRM-125.1
- **Method:** For each `neg-contract-k` of §2b (k = 1 to 8), inject the fault, and check `err:grm.internal` at S11 with the condition named in the detail. The fault-injection flag is compiled only into the test build.

### TEST-GRM-105 — Node parents precede children
- **Verifies:** INV-GRM-002
- **Method:** For every default plan and every reference, each `ExpandedSegment` and each bone has a parent with a smaller index, and the root has none.

### TEST-GRM-106 — Mammal and other-family templates use fixed keys
- **Verifies:** INV-GRM-009, INV-GRM-010
- **Method:** For the default plan of each family and for 500 random family plans (§3), every expanded key is in the key list of the family's file (`05` §2.2, §3.2, §4.2 for the mammals; `06` §1.2, §2.2, §3.2, §4.2 for the others), and the side element occurs only on copies made by `Mirror::Bilateral`.

### TEST-GRM-107 — Family and fictional plans share the expansion
- **Verifies:** INV-GRM-011
- **Method:** For each family default `BodyPlan` B and for each fictional reference (`07` §3 to §5), expand B once from `PlanSource::Family` and once from `PlanSource::Fictional(B)`; the two `ExpandedSegment` lists are equal field by field, including `ordinal` and the ancestor-path copy identities.

### TEST-GRM-108 — Limits hold in every returned artifact set
- **Verifies:** INV-GRM-012
- **Method:** For 1 000 random plans (§3) and for every reference of §2, every returned `CreatureArtifacts` has at most 256 copies, 48 appendage copies, depth 11, 16 children per node, 32 bindings, 3 072 cells per Body part, 3 138 vertices per Body part, 65 536 vertices, 131 072 triangles, `RIG_MAX_SOCKETS` = 256 sockets, 256 colliders, 64 IK chains and `RIG_MAX_CONTACTS` = 32 contacts (`08` §3; `rigging/data-structures.md` §1). A run that returns an error returns no artifact set, so it is not counted.

### TEST-GRM-109 — PartMesh to GenPart mapping
- **Verifies:** AC-GRM-140.2
- **Method:** Run `ref-quad-patterned` (§2) and map every `PartMesh` by `common.md` §6.1; check that the identities `(emitter, key, ordinal)` are unique, and that the rows of `trunk.leg_hind.right.shin.foot` are the Body row (`grm.segment`, ordinal 0) and the Extremity row (`grm.extremity`, ordinal 0).

### TEST-037 — Mapping of the earlier humanoid acceptance test
Withdrawn: the identifier has no area code and does not match TEST-<AREA>-<NNN> (identifiers.md §2.1), and it was never a separate test; superseded by TEST-GRM-060.

---

## 7. Traceability notes

- `03` §9 refers to the IK chain check by TEST-GRM-047.
- `08` §4.3 and §2 refer to the reference warnings by TEST-GRM-091.
- The acceptance criteria of `01` and `02` are verified by TEST-GRM-001 to TEST-GRM-032, as listed in each entry above.
