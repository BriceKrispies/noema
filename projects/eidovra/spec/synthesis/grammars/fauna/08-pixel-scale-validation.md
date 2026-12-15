# 08 — Validation, limits, pixel-scale readability and diagnostics

Owner: GRM. This file is the single place where the grammar's error codes, resource limits and readability
checks are defined. The stages that raise them are `02` (S0 and S11) and the sections named in each row.
Every number here is a limit of the grammar, not a default of a family.

---

## 1. Diagnostic model

Every failure or warning is a `GrmDiagnostic` (`../common.md` §3) with the fields `severity`, `code`, `stage`,
`key`, `measured`, `limit` and `details`. A failure is a `GrmDiagnostic` of severity `Error`; a warning is one of severity `Warning`. Policy:

- **Error** stops the pipeline after the stage that raised it (`02` REQ-GRM-027). Only S11 output is
  returned, and on error no artifact is returned.
- **Warning** is recorded and does not stop the pipeline. Warnings are reported in the `diagnostics` list
  in stage order.
- Each `GrmErrorCode` variant (`common.md` §3) is the CamelCase form of its identifier: `err:grm.plan_key_syntax`
  is `GrmErrorCode::PlanKeySyntax`. Warnings are `GrmWarningCode` variants (`common.md` §3) and carry no identifier.
- A diagnostic carries the key of the copy it concerns when there is one; the list is sorted by
  `(stage, key bytes, code)`, so two runs of the same input report the same list in the same order.

---

## 2. Error codes

Codes defined in this file. Each one has one meaning and one stage.

| Code | Severity | Stage | Meaning | `GrmErrorCode` variant and ErrorDetails keys |
|---|---|---|---|---|
| `err:grm.plan_key_syntax` | error | S0 | A local key is not `[a-z][a-z0-9_]{0,31}`, contains `__` or ends in `_`, or is `left` or `right`; or a semantic key has more than 12 elements including the side element, or more than 64 bytes, or does not satisfy the identity grammar of `data-model/identity.md` §3.2 (`01` §2.1, ADR-0299) | `PlanKeySyntax`: `measured` (key length in bytes, or element count), `limit` (64 bytes or 12 elements) |
| `err:grm.plan_mirror_degenerate` | error | S0 | A `Mirror::Bilateral` spec whose right-side attach offset has `offset_m[2] <= 0` (`01` rule R-MIR) | `PlanMirrorDegenerate`: none |
| `err:grm.plan_chain_branching` | error | S0 | A chain-class copy (`Limb`, `Wing`, `Antenna`) has two or more chain-class children (`01` §3.3) | `PlanChainBranching`: `measured` (child count), `limit` (1) |
| `err:grm.rig_name_too_long` | error | S4 | A `RigName` (`02` §5.1) is longer than 64 bytes | `RigNameTooLong`: `measured` (byte length), `limit` (64) |
| `err:grm.pattern_sample_failed` | error | S9 | ART's `sample_pattern` returned `Err` for a cell point (`04` §2.2) | `PatternSampleFailed`: `art_error` (the ART error code) |
| `err:grm.semantic_key_collision` | error | S11 | Two copies of an artifact set share a copy identity `(ancestor path, key, ordinal)`, which `01` §2.5 makes impossible; this check proves it on every run and is never expected to fire | `SemanticKeyCollision`: `ordinal` |
| `err:grm.plan_duplicate_key` | error | S0 | Two children of one parent have the same local key | `PlanDuplicateKey`: none |
| `err:grm.plan_chain_detached` | error | S0 | A chain link does not attach at its parent's tip (`t != 1.0` or nonzero offset) | `PlanChainDetached`: none |
| `err:grm.plan_symmetry_mismatch` | error | S0 | A `Mirror::Bilateral` spec under `Symmetry::None` | `PlanSymmetryMismatch`: none |
| `err:grm.plan_no_root` | error | S0 | The root is not a single `Trunk` with `Spread::None`, `Mirror::None` and `count = 1` | `PlanNoRoot`: `role`, `count` |
| `err:grm.plan_profile_invalid` | error | S0 | A profile has fewer than 2 or more than 8 stations, `t` is not strictly increasing from 0.0 to 1.0, or a station radius is out of range | `PlanProfileInvalid`: `stations` (the number of stations) |
| `err:grm.plan_spread_invalid` | error | S0 | `Spread::Along` with `t0 = t1` when `count >= 2`, a `Spread::Radial` with `sweep_deg` outside `(0, 360]`, or `Spread::None` with `count != 1` | `PlanSpreadInvalid`: `spread` |
| `err:grm.plan_too_many_children` | error | S0 | A node has more than 16 children | `PlanTooManyChildren`: `measured` (child count), `limit` (16) |
| `err:grm.plan_depth_exceeded` | error | S0 | An expanded copy would be deeper than 11 | `PlanDepthExceeded`: `measured` (depth), `limit` (11) |
| `err:grm.plan_too_many_segments` | error | S0 | Expansion would produce more than 256 copies | `PlanTooManySegments`: `measured` (count), `limit` (256) |
| `err:grm.plan_too_many_appendages` | error | S0 | More than 48 appendage copies (§3) | `PlanTooManyAppendages`: `measured` (count), `limit` (48) |
| `err:grm.plan_extremity_invalid` | error | S0 | An extremity whose parameters are outside their ranges of `01` §1.2 (for example `Paw` with `toes = 6`, whose range is 0 to 5), or whose primitive count exceeds 64 (§3; with the ranges of `01` §1.2 the count is at most 11, so this guard is unreachable and stays as a structural check) | `PlanExtremityInvalid`: `variant`; `measured` and `limit` only for a count |
| `err:grm.ik_chain_length` | error | S0 | An IK chain (a chain with an IK role on its leaf) has fewer than 2 or more than 8 links | `IkChainLength`: `measured` (links), `limit` (8) |
| `err:grm.ik_role_invalid` | error | S0 | An IK role on a non-leaf, on a Wing or Antenna, or with an extremity that does not match (`03` §7.1) | `IkRoleInvalid`: none |
| `err:grm.plan_pattern_binding_invalid` | error | S0 | A selector with too many entries (`Roles` above 16, `Keys` above 64), a `KeyPrefix` that is empty, a `PatternBinding.pattern` name that is not in `GrmArtInputs.patterns` (or is ambiguous), or a bound pattern whose period is below `min_pattern_period_px` at the plan's `ppm` (`01` rule R-PAT) | `PlanPatternBindingInvalid`: `index` (the binding index); `period_px` (the period in pixels) for a period |
| `err:grm.plan_family_invalid` | error | S0 (family resolution) | A family name that is not one of the eight names of `09` §1 (`humanoid`, `quadruped`, `biped`, `bird`, `fish`, `insect`, `reptile`, `fictional`), submitted through a SYN parameter update or an MCP or CLI request that names the family. The library's registry resolves the name before S0 (`09` §1 rule 1), and the code is raised at S0 with the family name as detail | `PlanFamilyInvalid`: `family` |
| `err:grm.internal` | error | S1 to S11 | An internal inconsistency that a valid S0 result cannot produce; always a grammar bug | `Internal`: `stage` |

The copy key of a diagnostic is `GrmDiagnostic.key`; no key appears in the details of these rows. Each key set is the
field list of the variant in `common.md` §3, and `grm_error_details` builds the `details` from it.

Shared codes. The codes `err:grm.unknown_grammar_version`, `err:grm.param_out_of_range`,
`err:grm.param_relation_violated`, `err:grm.nonfinite_value` and `err:grm.budget_exceeded` are defined once, in
`../common.md` §4 (ruling R6.7, ADR-0294). This file reuses them with the meanings and details stated there, and
defines none of them. The fauna uses of them are: `unknown_grammar_version` for a header whose `grammar_version`
differs (`01` §1, REQ-GRM-002); `param_out_of_range` for a field outside its range (`01` §1, §1.2 and the
`05` to `07` parameter tables); `param_relation_violated` for a cross-field rule of `05` §2.3, §3.3, §4.3, `06`
(sections BI, FI, IN, RP) or `07`; `nonfinite_value` for a NaN or infinite value; `budget_exceeded` for a
budget of §3 (`Details: {budget, limit, observed}`).

Warnings (severity `Warning`, §4):

| Code | Stage | Meaning | Details |
|---|---|---|---|
| `GrmWarningCode::BlendBelowPixel` | S11 | `joint_blend_m · pixels_per_metre < 1.0` (`03` §10) | measured: the product; limit: 1.0 |
| `GrmWarningCode::PartBelowReadable` | S11 | A Body part's narrowest pixel width is below 2.0, or an extremity primitive's narrowest pixel width is below 1.0 (§4.2) | measured: pixels; limit: 2.0 or 1.0 |

---

## 3. Resource limits

All limits are checked during S0 by counting without allocation (`02` §2.1 step 4), except budgets marked S11.

| Quantity | Limit | Code on excess | Stage |
|---|---|---|---|
| Expanded copies (bones, parts, segments) | 256 | `plan_too_many_segments` | S0 |
| Appendage copies (roles of `07` §8) | 48 | `plan_too_many_appendages` | S0 |
| Expansion depth (root is 0) | 11 | `plan_depth_exceeded` | S0 |
| Children of one node | 16 | `plan_too_many_children` | S0 |
| Copies of one spec (`count`) | 32 | `param_out_of_range` | S0 |
| Links of one IK chain (`GRM_IK_LINKS_MIN` = 2, `GRM_IK_LINKS_MAX` = 8) | 2 to 8 | `ik_chain_length` | S0 |
| Surface bindings per plan | 32 | `budget_exceeded` | S0 |
| Entries in a `Roles` selector | 16 | `plan_pattern_binding_invalid` | S0 |
| Entries in a `Keys` selector | 64 | `plan_pattern_binding_invalid` | S0 |
| Profile stations | 2 to 8 | `plan_profile_invalid` | S0 |
| Primitives per extremity | 64 | `plan_extremity_invalid` | S0 |
| Semantic key | 12 elements including the side element, 64 bytes (ADR-0299) | `plan_key_syntax` | S0 |
| RigName (bone name) | 64 bytes | `rig_name_too_long` | S4 |
| Socket count (`RIG_MAX_SOCKETS`, `rigging/data-structures.md` §1) | 256 | `budget_exceeded` | S11 |
| Collider count | 256 | `budget_exceeded` | S11 |
| IK chain count | 64 | `budget_exceeded` | S11 |
| Contact point count (`RIG_MAX_CONTACTS`, `rigging/data-structures.md` §1) | 32 | `budget_exceeded` | S11 |
| Rings per Body part | 3 to 48 | (clamped, `02` §2.3) | S2 |
| Sides per Body part | 6 to 64 | (clamped, `02` §2.3) | S2 |
| Cells per Body part | 3 072 | `budget_exceeded` | S9 |
| Vertices per Body part | 3 138 | `budget_exceeded` | S2 |
| Vertices per creature (all parts) | 65 536 | `budget_exceeded` | S11 |
| Triangles per creature (all parts) | 131 072 | `budget_exceeded` | S11 |
| Influences per Body vertex | 4 | (by construction, `03` §4.2) | S5 |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.grm_fauna_max_copies` | `256` | copies | `REQ-GRM-123` |
| `limit.grm_fauna_max_vertices` | `65536` | vertices per creature | `REQ-GRM-123` |
| `limit.grm_fauna_max_appendages` | `48` | appendage copies | `REQ-GRM-123` |
| `limit.grm_fauna_max_depth` | `11` | depth, root 0 | `REQ-GRM-123` |
| `limit.grm_fauna_max_children` | `16` | children of one node | `REQ-GRM-123` |
| `limit.grm_fauna_max_copies_per_spec` | `32` | copies of one spec | `REQ-GRM-123` |
| `limit.grm_fauna_max_ik_links` | `8` | links of one IK chain | `REQ-GRM-123` |
| `limit.grm_fauna_min_ik_links` | `2` | links of one IK chain | `REQ-GRM-123` |
| `limit.grm_fauna_max_bindings` | `32` | surface bindings per plan | `REQ-GRM-123` |
| `limit.grm_fauna_max_roles_entries` | `16` | entries of a Roles selector | `REQ-GRM-123` |
| `limit.grm_fauna_max_keys_entries` | `64` | entries of a Keys selector | `REQ-GRM-123` |
| `limit.grm_fauna_max_profile_stations` | `8` | profile stations | `REQ-GRM-123` |
| `limit.grm_fauna_max_primitives` | `64` | primitives per extremity | `REQ-GRM-123` |
| `limit.grm_fauna_max_key_elements` | `12` | key elements including the side element | `REQ-GRM-123` |
| `limit.grm_fauna_max_key_bytes` | `64` | bytes of a semantic key | `REQ-GRM-123` |
| `limit.grm_fauna_max_colliders` | `256` | colliders | `REQ-GRM-123` |
| `limit.grm_fauna_max_sockets` | `256` | sockets | `REQ-GRM-123` |
| `limit.grm_fauna_max_pattern_cells` | `3072` | cells per Body part | `REQ-GRM-123` |

Limit arithmetic. A Body part's vertex count is `(rings + 1) · sides + 2` (`02` §2.3, welded seam); at
the maxima `49 · 64 + 2 = 3 138`. Its triangle count is `2 · rings · sides + 2 · sides`; at the maxima
`2 · 48 · 64 + 2 · 64 = 6 272`. The creature-wide budgets of 65 536 vertices and 131 072 triangles are
reached only with about twenty-one maximal parts, which the 256 copy limit allows; a plan close to them is
reported at S11.

Budget numbers are fixed for schema version 1. A change to any of them changes the grammar's observable
results, so it requires a new `grammar_version` (`common.md` §1) and a new ADR that supersedes ADR-0286.

Lowering (ADR-0296). The values above are upper bounds. A caller may pass a lower value of any budget for one run
(for example a lower copy limit), never a higher one. A run checks each budget against the lowered value at the points
stated for it in this table and in `02` §2.1 step 4. Lowering changes only which plans fail; a run that succeeds
returns the same artifacts as it would with the upper bound. A run that exceeds a lowered budget fails with
`err:grm.budget_exceeded`, with the lowered value as `limit`. A value above the
value of this table (a raised budget) is refused before the run with `err:generator.limit_exceeded`
with details `limit` (the budget name), `value` (the requested value) and `max` (the value of this table), and is never
clamped (ADR-0021, which amends ADR-0296 item 4). A value that is not a non-negative integer is a malformed
request. `err:grm.param_out_of_range` stays the code of a parameter value outside its `ParamRow` range.

---

## 4. Pixel-scale readability

The readability checks translate world sizes into pixels with `GrmArtInputs` (`01` §1.4): the pixels per metre
`ppm` and the zoom `z` (`[0.25, 8.0]`, used only by these checks). They run in S11 and emit warnings only.

### 4.1 Blend width

```text
blend_px = joint_blend_m · ppm                 zoom 1, as 03 §10 states
if blend_px < 1.0: warning blend_below_pixel   measured = blend_px, limit = 1.0
```

### 4.2 Part and extremity thickness

For a Body part with stations `s_i` (`ry_i`, `rz_i`):

```text
width_px(part) = 2 · min over stations of min(ry_i, rz_i) · ppm · z
if width_px(part) < 2.0: warning part_below_readable   measured = width_px, limit = 2.0
```

For an extremity primitive, `r` is its **smallest** radius (for a capsule, sphere or ellipsoid the radius;
for a frustum the smaller of its two end radii; for a pad ellipsoid its smallest semi-axis):

```text
width_px(prim) = 2 · r · ppm · z
if width_px(prim) < 1.0: warning part_below_readable   measured = width_px, limit = 1.0
```

A part thinner than 2 pixels loses its silhouette under the pixel grid; a primitive thinner than one pixel
disappears. The warnings let a plan be corrected before rendering. The readability stage of flora-env
(ADR-0279) prunes parts below 0.5 pixels. **That pruning does not apply to fauna** (ADR-0293): the fauna
grammar only warns. Geometry, skeleton, skin, colliders, sockets and IK are never removed by a
readability check, at any size.

### 4.2.1 Stage placement

Readability runs in S11 (`02` §2.5), after colliders (S7) and IK (S8). It reads only the geometry that
S2 and S3 produced, so a warning can never change what a later stage builds.

### 4.3 Worked values

For the reference `ref-quad-patterned` (`10` §2) at `ppm = 32`, `z = 1`, with the parameters of `05` §3.4
and the profiles of `05` §1 (rule R-PROF), the complete warning list is the following. Every value is
computed from the rules of §4.1 and §4.2; `r = leg_radius_m = 0.032` m for fore limbs and `r = 1.1 · 0.032 =
0.0352` m for hind limbs.

| Subject | Count | Profile and narrowest radius | `width_px` | Warning |
|---|---|---|---|---|
| `trunk.neck` (`PROF_TAPER(0.5 · 0.06) = PROF_TAPER(0.03)`) | 1 | `0.6 · 0.03 = 0.018` m | 1.15 | `part_below_readable` |
| `trunk.neck.head` (`PROF_HEAD(0.06)`, `0.3 · 0.06`) | 1 | `0.018` m | 1.15 | `part_below_readable` |
| `trunk.neck.head.ear` (`PROF_ELLIPSE(0.35 · 0.06) = 0.021`) | 2 | `0.6 · 0.021 = 0.0126` m | 0.81 | `part_below_readable` |
| `trunk.tail` (`PROF_TAIL(0.032)`) | 1 | `0.25 · 0.032 = 0.008` m | 0.51 | `part_below_readable` |
| `trunk.leg_front` and `.shin` (`PROF_LIMB(0.032)`) | 4 | `0.7 · 0.032 = 0.0224` m | 1.43 | `part_below_readable` |
| `trunk.leg_front.shin.foot` (`PROF_TAPER(0.032)`) | 2 | `0.6 · 0.032 = 0.0192` m | 1.23 | `part_below_readable` |
| `trunk.leg_hind` and `.shin` (`PROF_LIMB(0.0352)`) | 4 | `0.7 · 0.0352 = 0.02464` m | 1.57 | `part_below_readable` |
| `trunk.leg_hind.shin.foot` (`PROF_TAPER(0.0352)`) | 2 | `0.6 · 0.0352 = 0.02112` m | 1.35 | `part_below_readable` |
| `trunk` (`PROF_TRUNK(0.17, 0.14)`: `ry = 0.085`, `rz = 0.07`; narrowest is `rz` at station `0.55`, `0.55 · 0.07 = 0.0385` m) | 0 | `0.0385` m | 2.46 | none |
| Toe capsules of each `Paw` (`toe_radius_m = 0.35 · 0.032 = 0.0112` m; 4 toes × 4 feet) | 16 | `0.0112` m | 0.72 | `part_below_readable` (limit 1.0) |
| Claw frusta of each `Paw` (`claw_len_m > 0`; smaller end `0.2 · 0.0112 = 0.00224` m; 4 × 4) | 16 | `0.00224` m | 0.14 | `part_below_readable` (limit 1.0) |
| Pad ellipsoid of each `Paw` (`pad_radius_m = 0.9 · 0.032 = 0.0288` m) | 0 | `0.0288` m | 1.84 | none |
| `joint_blend_m · ppm = 0.02 · 32 = 0.64` (plan level, §4.1) | 1 | — | 0.64 | `blend_below_pixel` |

Totals for `ref-quad-patterned`: **17** Body-part warnings (`part_below_readable`, 1 + 1 + 2 + 1 + 12),
**32** extremity warnings (16 toes and 16 claws), and **1** `blend_below_pixel`, which is 50 warnings and
**0** errors. Two of the earlier draft's claims are corrected here: the upper legs also warn, and the claws
warn. This is the golden value of `TEST-GRM-091` (`10` §2).

The reference set therefore carries these warnings by design: the legs, feet, toes and claws are below pixel
resolution at `ppm = 32`. The reference records them in its expected diagnostics. A plan author who wants clean
legs raises `ppm` or thickens `leg_radius_m`; the grammar reports and does not change the values.

---

## 5. Pixel-scale and art direction interplay

- `ppm` is never inside the grammar's output. The artifacts are in metres; `ppm` enters only the sampling
  counts of `02` §2.3 (rings, sides), the readability checks of §4 and the pattern period checks of ART.
- Changing `ppm` changes the rings and sides and therefore the hashes of S2, S3, S5, S9 and S10 (`02`
  §3.1). It does not change any semantic key or derived id (`02` §5).
- The art direction's `min_pattern_period_px` (ART, preset value 2.0) bounds every pattern a plan binds
  (`04` §2.2, `05` §3.4). A binding that fails it is rejected by ART's `err:material.pattern_invalid` when
  the pattern is created, not by GRM.

---

## 6. Requirements

### REQ-GRM-120 — Every error code is raised at its stage
- **Statement:** Each code of §2 shall be raised by the stage stated for it, and no other stage shall raise it.
- **Priority:** must

#### AC-GRM-120.1 — Code-stage table
- **Criterion:** For each code in §2, a negative fixture triggers it and the diagnostic's `stage` equals the stated stage. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm_error_code,
        holds(array.any(["PlanKeySyntax", "PlanMirrorDegenerate", "PlanChainBranching", "RigNameTooLong", "PatternSampleFailed", "SemanticKeyCollision", "PlanDuplicateKey", "PlanChainDetached", "PlanSymmetryMismatch", "PlanNoRoot", "PlanProfileInvalid", "PlanSpreadInvalid", "PlanTooManyChildren", "PlanDepthExceeded", "PlanTooManySegments", "PlanTooManyAppendages", "PlanExtremityInvalid", "IkChainLength", "IkRoleInvalid", "PlanPatternBindingInvalid", "PlanFamilyInvalid", "Internal"], K => K == variant_name(C)))
        => holds(array.any(grm.run_diagnostics(grm.negative_fixture(C)),
                  D => code(D) == Error(C) and array.any(grm.stated_stages(C), T => T == stage(D))))).
evidence := exhaustive.
```

### REQ-GRM-121 — Limits are enforced before allocation
- **Statement:** S0 shall count copies, appendages, depth, children and bindings before allocating any copy or stage record.
- **Priority:** must

#### AC-GRM-121.1 — No allocation past the limit
- **Criterion:** A plan that exceeds the 256 copy limit allocates no copy record past the 256th, and the test instrumenting the allocator records 0 allocations after the limit is reached. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.copy_records_allocated(grm.fixture("neg-segments-257")) =< limit.grm_fauna_max_copies
        and grm.allocations_after_copy_limit(grm.fixture("neg-segments-257")) == 0).
evidence := concrete.
```

### REQ-GRM-122 — Diagnostic order is deterministic
- **Statement:** The diagnostics of one run shall be ordered by `(stage, key bytes, code)` (§1).
- **Priority:** must

#### AC-GRM-122.1 — Order equals sorted order
- **Criterion:** For 1 000 invalid plans drawn by `random_invalid_plan` (`10` §3), the diagnostics list equals its own sort by `(stage, key bytes, code)`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, creature_plan,
        holds(grm.s0_diagnostics(P) == array.sort(grm.s0_diagnostics(P), grm.diagnostic_before))).
evidence := sampled(gen.RandomInvalidPlan, 1000).
```

### REQ-GRM-123 — Limit values are the stated values
- **Statement:** Every limit of §3 shall be enforced at exactly the stated value.
- **Priority:** must

#### AC-GRM-123.1 — Boundary cases
- **Criterion:** At the limit value a plan passes and one above fails, for each row of §3 that is checked in S0. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all(array.map(I =>
        array.all(grm.s0_diagnostics(grm.plan_with_quantity(array.get(["copies", "appendages", "depth", "children", "copies_per_spec", "ik_links", "bindings", "roles_selector", "keys_selector", "profile_stations", "extremity_primitives", "key_elements", "key_bytes"], I), array.get([limit.grm_fauna_max_copies, limit.grm_fauna_max_appendages, limit.grm_fauna_max_depth, limit.grm_fauna_max_children, limit.grm_fauna_max_copies_per_spec, limit.grm_fauna_max_ik_links, limit.grm_fauna_max_bindings, limit.grm_fauna_max_roles_entries, limit.grm_fauna_max_keys_entries, limit.grm_fauna_max_profile_stations, limit.grm_fauna_max_primitives, limit.grm_fauna_max_key_elements, limit.grm_fauna_max_key_bytes], I))), D => variant_name(severity(D)) \== "Error")
        and array.any(grm.s0_diagnostics(grm.plan_with_quantity(array.get(["copies", "appendages", "depth", "children", "copies_per_spec", "ik_links", "bindings", "roles_selector", "keys_selector", "profile_stations", "extremity_primitives", "key_elements", "key_bytes"], I), array.get([limit.grm_fauna_max_copies, limit.grm_fauna_max_appendages, limit.grm_fauna_max_depth, limit.grm_fauna_max_children, limit.grm_fauna_max_copies_per_spec, limit.grm_fauna_max_ik_links, limit.grm_fauna_max_bindings, limit.grm_fauna_max_roles_entries, limit.grm_fauna_max_keys_entries, limit.grm_fauna_max_profile_stations, limit.grm_fauna_max_primitives, limit.grm_fauna_max_key_elements, limit.grm_fauna_max_key_bytes], I) + 1)), D => variant_name(severity(D)) == "Error"), array.range(0, 13)), B => B)).
evidence := concrete.
```

### REQ-GRM-124 — Readability warnings
- **Statement:** S11 shall emit the warnings of §4 at the stated thresholds and at no other.
- **Priority:** must

#### AC-GRM-124.1 — Threshold boundaries
- **Criterion:** A part at `width_px = 1.99` emits `part_below_readable`, a part at `2.00` emits none; a blend at `joint_blend_m · ppm = 0.99` emits `blend_below_pixel`, at `1.00` it emits none. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.any(grm.run_diagnostics(grm.input_with_part_width_px(1.99)),
              D => grm.code_name(D) == "PartBelowReadable" and measured(D) == Some(1.99) and limit(D) == Some(2.0))
        and array.all(grm.run_diagnostics(grm.input_with_part_width_px(2.00)),
              D => grm.code_name(D) \== "PartBelowReadable" or measured(D) \== Some(2.00))
        and array.any(grm.run_diagnostics(grm.input_with_blend_px(0.99)),
              D => grm.code_name(D) == "BlendBelowPixel" and measured(D) == Some(0.99) and limit(D) == Some(1.0))
        and array.all(grm.run_diagnostics(grm.input_with_blend_px(1.00)),
              D => grm.code_name(D) \== "BlendBelowPixel")).
evidence := concrete.
```

### REQ-GRM-125 — Warnings do not stop the pipeline
- **Statement:** A plan whose only diagnostics are warnings shall produce a complete `CreatureArtifacts` with the warnings in its `diagnostics` list.
- **Priority:** must

#### AC-GRM-125.1 — Warning-only run completes
- **Criterion:** A plan with a blend below one pixel produces artifacts with `diagnostics` containing exactly one `blend_below_pixel` warning and `stage_records` covering S1 to S11. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ref-quadruped-default"), joint_blend_m * pixels_per_metre < 1.0].
do := [run(fixture("ref-quadruped-default"))].
expect := [artifacts_returned, array.count(diagnostics, D => grm.code_name(D) == "BlendBelowPixel") == 1,
           array.all([S1Expand(), S2Segment(), S3Extremity(), S4Skeleton(), S5Skin(), S6Sockets(), S7Colliders(), S8Ik(), S9Surface(), S10Regions(), S11Assemble()], T => array.any(stage_records, R => stage(R) == T))].
```

### REQ-GRM-126 — Readability uses only the stated inputs
- **Statement:** The readability checks shall depend only on `ppm`, `zoom` and the rest sizes; they shall not depend on the seed or on pose.
- **Priority:** must

#### AC-GRM-126.1 — No seed dependence
- **Criterion:** Changing the seed of a plan leaves its diagnostics list unchanged. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, grammar_input, all(S, u64,
        holds(grm.run_diagnostics(GrammarInput(plan(I), Seed(S), art(I))) == grm.run_diagnostics(I)))).
evidence := universal.
```

---

## 7. Invariants

### INV-GRM-012 — Limits hold in every artifact set
- **Statement:** Every returned `CreatureArtifacts` satisfies every §3 limit.
- **Verification:** property

```formal
statement := all(I, grammar_input,
        holds(array.all(grm.run_diagnostics(I), D => variant_name(severity(D)) \== "Error"))
        => holds(array.all([Row("copies", limit.grm_fauna_max_copies), Row("appendages", limit.grm_fauna_max_appendages), Row("depth", limit.grm_fauna_max_depth), Row("children", limit.grm_fauna_max_children), Row("copies_per_spec", limit.grm_fauna_max_copies_per_spec), Row("ik_links", limit.grm_fauna_max_ik_links), Row("bindings", limit.grm_fauna_max_bindings), Row("roles_selector", limit.grm_fauna_max_roles_entries), Row("keys_selector", limit.grm_fauna_max_keys_entries), Row("profile_stations", limit.grm_fauna_max_profile_stations), Row("extremity_primitives", limit.grm_fauna_max_primitives), Row("key_elements", limit.grm_fauna_max_key_elements), Row("key_bytes", limit.grm_fauna_max_key_bytes)], R => grm.plan_quantity(quantity(R), plan(I)) =< value(R))
                 and array.all(joints(articulation(grm.artifacts(I))), X => variant_name(limb(X)) == "None"
                       or (limb(X) == Some(L) and links(L) >= limit.grm_fauna_min_ik_links))
                 and array.count(joints(articulation(grm.artifacts(I))), X => variant_name(limb(X)) \== "None") =< 64
                 and array.count(joints(articulation(grm.artifacts(I))), X => variant_name(role(X)) == "Foot") =< 32
                 and array.all(joints(articulation(grm.artifacts(I))), X => str.byte_len(name(X)) =< 64)
                 and array.all(segments(grm.artifacts(I)), S => array.len(profile(S)) >= 2)
                 and array.len(sockets(grm.artifacts(I))) =< limit.grm_fauna_max_sockets
                 and array.len(colliders(grm.artifacts(I))) =< limit.grm_fauna_max_colliders
                 and array.all(array.filter(parts(grm.artifacts(I)), M => variant_name(kind(M)) == "Body"), M => array.len(positions(mesh(M))) =< 3138)
                 and array.all(surface(grm.artifacts(I)), P => array.len(cells(P)) =< limit.grm_fauna_max_pattern_cells
                       and rings(P) >= 3 and rings(P) =< 48 and sides(P) >= 6 and sides(P) =< 64)
                 and grm.vertex_count(grm.artifacts(I)) =< limit.grm_fauna_max_vertices
                 and grm.triangle_count(grm.artifacts(I)) =< 131072)).
evidence := universal.
```

---

## 8. Terms

- **Readability warning** (`term:readability-warning`): A diagnostic that reports a part or joint whose size in pixels at the given `ppm` and zoom is below the threshold of §4.

## 9. Decisions

- ADR-0286 — the grammar's error codes, limits and readability checks are in one file; readability is a warning, not an error.
