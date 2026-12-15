# 11 — Verification: additional tests (continuation of 10)

Owner: GRM. This file continues `10-verification.md` (which is at its size limit) with tests for acceptance
criteria that no earlier test named, and for the error codes and role rules that no test named. Reference inputs,
`random_plan` and `random_edit` are those of `10` §2 and §3. The codes of each test are `GrmErrorCode` variants
(`common.md` §3); a failing run returns its `GrmDiagnostic` and no artifact.

### TEST-GRM-617 — Mirror pairs have equal jitter
- **Verifies:** AC-GRM-004.3
- **Method:** Draw 500 plans with `random_plan(seed)` (`10` §3), then set `scale_jitter` to a value in (0, 0.15] and `asymmetry` to 0 and expand each. For every `Mirror::Bilateral` pair, compare the `BodySide::Right` copy with its `BodySide::Left` partner: `length_m` and, at every profile station, `ry_m` and `rz_m` must be bit-identical (compared as `u32` bit patterns). The test fails if any pair differs in even one bit, for example if jitter is drawn independently per copy.

### TEST-GRM-618 — One role per extremity triangle
- **Verifies:** AC-GRM-054.4
- **Method:** Run every reference input of `10` §2. For each `Extremity` part, assert `primitive_roles.len()` equals the mesh triangle count, and that entry `i` equals the role given by the table of `04` §6 for the primitive that generated triangle `i` (recomputed in the test by walking the primitives in generation order and their triangle counts). The test fails on a missing, extra or wrong role, including a primitive absent from the `04` §6 table.

### TEST-GRM-619 — Edit range rules are S0 rules
- **Verifies:** AC-GRM-141.0
- **Method:** For each of 200 instances drawn by `random_plan(seed)`, apply (a) an edit of one numeric field to a value outside its `ParamRow` range, which must fail with `err:grm.param_out_of_range`, and (b) an edit that keeps every field in range but breaks a cross-field rule of `05`–`07`, which must fail with `err:grm.param_relation_violated`. Then apply one edit that breaks both a range and a cross-field rule: the error must be `err:grm.param_out_of_range` (range is checked first). After every failed edit the instance must equal its value before the edit (bit-identical serialisation).

### TEST-GRM-620 — Duplicate sibling key fails at S0
- **Verifies:** AC-GRM-008.1
- **Method:** For each of 200 plans drawn by `random_plan(seed)`, give one parent two children with the same local key (set the second child's key to the first child's key) and run S0. The run must fail with `err:grm.plan_duplicate_key` (`GrmErrorCode::PlanDuplicateKey`) at stage S0, with `key` equal to the duplicated semantic key and empty `details`. The unmodified plan must pass.

### TEST-GRM-621 — Pattern sample failure is reported at S9
- **Verifies:** AC-GRM-051.1
- **Method:** Run the `neg-pattern-sample` fixture of `10` §2 (an ART stub whose `sample_pattern` returns `Err` for one point). The run must fail with `err:grm.pattern_sample_failed` at stage S9, with `key` equal to the copy's key and `art_error` equal to the stub's error code. Exactly one error is returned and no artifact is returned.

### TEST-GRM-622 — Extremity parameters outside their ranges fail at S0
- **Verifies:** AC-GRM-054.1
- **Method:** For every extremity variant of `04` §5.2, set one parameter to the first value outside its `01` §1.2 range (for example `Paw` with `toes = 6`). S0 must fail with `err:grm.plan_extremity_invalid` at stage S0, with `variant` equal to the variant's name. The same variant with every parameter at its range corner must pass, and its primitive count must equal the Count column of `04` §5.2.

### TEST-GRM-623 — Unknown family names are refused at family resolution
- **Verifies:** AC-GRM-140.1
- **Method:** Submit a family name that is not one of the eight names of `09` §1 (for example `dragon` and `Humanoid`) through a SYN parameter update, an MCP request and a CLI request. Each must fail with `err:grm.plan_family_invalid` at stage S0 (family resolution), with `family` equal to the name as submitted, and the instance must be unchanged. Each of the eight valid names must be accepted by the same three paths.

### TEST-GRM-624 — Spread rules fail at S0
- **Verifies:** AC-GRM-012.1
- **Method:** Build single-spread plans and run S0. `Spread::Along` with `t0 = t1` and `count = 2` must fail with `err:grm.plan_spread_invalid` and `spread` equal to `Along`. `Spread::Radial` with `sweep_deg = 0` and with `sweep_deg = 360.5` must fail with the same code. `Spread::None` with `count = 2` must fail with the same code. `Spread::Radial` with `sweep_deg = 360` and `Spread::Along` with `t0 < t1` must pass.

### TEST-GRM-625 — Sixteen children pass and seventeen fail
- **Verifies:** AC-GRM-016.1
- **Method:** Give one node 16 children with distinct local keys and run S0: it must pass. Give it 17 children and run S0: it must fail with `err:grm.plan_too_many_children` at stage S0, with `measured = 17`, `limit = 16`, and `key` equal to the parent's key. No copy record past the 16th child is allocated.

### TEST-GRM-626 — Tentacle of `07` §4 has its roles and limit rows
- **Verifies:** AC-GRM-039.1
- **Method:** Expand the radial-tentacle plan of `07` §4 (a reference input of `10` §2). For each tentacle, assert that link 1 has `BoneRole::Other` and the chain-root `Limb` row of `03` §8.1 (`Ball { swing_y: 45°, swing_z: 85°, twist ±30° }`), that links 2 to 5 have `Other` and the chain-link row (`Hinge { axis: Z, min: -150°, max: 150° }`), and that the Tip leaf, link 6, has `Other`, the chain-link row, `contact_radius = 0` and no contact point. No joint of any tentacle has role `Foot`. Each `limit` must equal the `JointLimit` of its row (`limit` is `Some`) and satisfy rule R-LIMIT.

### TEST-GRM-627 — Forward-kinematics paw leaves have no contact point
- **Verifies:** AC-GRM-038.1
- **Method:** Take the quadruped default plan (`05` §3.1) and set the `IkRole` of each of its four foot leaves to `None`, keeping `Paw` extremities. Expand and build the skeleton. Each foot joint must have role `Other` and `contact_radius = 0`; `articulation` must have zero `Foot` joints; the built skeleton must have zero contacts; and the ground rule must be `Tails` (`03` §3). Then restore `IkRole::Foot` on one foot leaf: the built skeleton must have exactly one contact, at that leaf's tail, with radius `r_c` of `04` §5.4, and the ground rule must be `Feet`.
