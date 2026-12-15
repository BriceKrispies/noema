# 13 — Verification of the domain grammars

Owner: GRM. Test identifiers `TEST-GRM-500` to `TEST-GRM-564` cover the requirements of `11-requirements-core.md` and
`12-requirements-kinds.md`; each test verifies every acceptance criterion of its requirement.

Common test rules:

- **Fixtures.** Golden fixtures are canonical encodings of outputs, stored with their BLAKE3 digests. A fixture changes only
  with a `grammar_version` change (01 §1.2) or a documented fixture update in the same change.
- **Property sample.** Property tests draw from a fixed seed (`Seed(0x5EED_0001)` for the whole grammar suite) so a failure
  reproduces. A property test reports the first failing plan and seed.
- **Budget.** Each test runs under the suite budget of the repository, and is a stage-gate check. Heavy property runs are
  coordinator runs on the stack, not per-change runs; the test definitions here do not set a run count beyond the one stated
  in the acceptance criterion.
- **Emitted code and the reference machine (ADR-0015).** The grammars are Noema definitions, and the Rust of this specification is the
  shape of the emitted code. Purity, totality and the absence of hidden state are discharged by Noema's kernel and audit for the core,
  so the tests here check the behaviour of the emitted code: each fixture and each property sample is evaluated by the emitted Rust and
  by Noema's reference machine, and the two results must agree bit for bit. The `static-analysis` checks (AC-GRM-506.1, AC-GRM-506.3,
  AC-GRM-506.4) are regression checks on the emitted code.
- **Method names.** `unit`, `property`, `numerical`, `replay`, `static-analysis`, `golden-image`, `inspection` and
  `human-visual` are the methods of `traceability/identifiers.md` §5.

## Common model

### TEST-GRM-500 — Pure evaluation

- **Verifies:** AC-GRM-500.1, AC-GRM-500.2
- **Method:** replay

Replays every worked set in one process and on each target, comparing BLAKE3 digests; separately scans the grammar crate for
forbidden ambient calls.

### TEST-GRM-501 — Parameter table consistency

- **Verifies:** AC-GRM-501.1
- **Method:** unit

Iterates every `ParamRow` row of 02 to 07 and checks the bounds, default and jitter invariants.

### TEST-GRM-502 — Rejection, not clamping

- **Verifies:** AC-GRM-502.1, AC-GRM-502.2
- **Method:** property

Sets each float field to out-of-range and non-finite values; checks the error code, the details and that the plan is unchanged.

### TEST-GRM-503 — Grammar version gate

- **Verifies:** AC-GRM-503.1
- **Method:** unit

Submits versions `0`, `2` and `u32::MAX`; checks that no stage ran.

### TEST-GRM-504 — Stage order and fingerprints

- **Verifies:** AC-GRM-504.1
- **Method:** unit

Records the stage trace of every kind and recomputes each fingerprint of 01 §7.1.

### TEST-GRM-505 — Cache equality and recomputation boundary

- **Verifies:** AC-GRM-505.1, AC-GRM-505.2
- **Method:** unit

Compares warm and cold outputs for every worked set; perturbs one field per parameter group of 01 §7.2 and counts recomputed stages.

### TEST-GRM-506 — Stream keys and isolation

- **Verifies:** AC-GRM-506.1, AC-GRM-506.2
- **Method:** unit

Enumerates stream derivation call sites for the key format; changes `leaf_size_m` and compares chain and cluster centre bits.

### TEST-GRM-507 — Ordinals

- **Verifies:** AC-GRM-507.1
- **Method:** property

Checks that for every key the ordinals are `0 .. n_k - 1` in index order over the property sample.

### TEST-GRM-508 — Derived ids

- **Verifies:** AC-GRM-508.1
- **Method:** unit

Compares derived ids of two tree plans that differ only in `height_m`.

### TEST-GRM-509 — Output envelope

- **Verifies:** AC-GRM-509.1
- **Method:** property

Checks vector lengths, fingerprint count and the tightness of `bounds` within `1e-12` m.

### TEST-GRM-510 — Budget limits and reset

- **Verifies:** AC-GRM-510.1, AC-GRM-510.2
- **Method:** property

Runs a particle plan at 4096 and 4097 samples; runs A, B (over budget), A and compares the two A outputs.

### TEST-GRM-511 — Region vocabulary per kind

- **Verifies:** AC-GRM-511.1
- **Method:** property

Collects the regions of every kind's outputs over the property sample and checks subset membership.

### TEST-GRM-512 — Deterministic order and key collisions

- **Verifies:** AC-GRM-512.1, AC-GRM-507.1
- **Method:** replay

Checks element-wise equality of the output vectors across repeated runs. It asserts that ordinals of equal keys are
`0, 1, ..., m - 1` in creation order (01 §5.2), so no `(key, ordinal)` pair repeats by construction. No collision error
is returned: `err:grm.semantic_key_collision` is not in the code set (01 §10) and must not be produced.

### TEST-GRM-513 — Errors without partial output

- **Verifies:** AC-GRM-513.1
- **Method:** unit

Injects an error at each stage of each kind and checks that no output value is returned.

### TEST-GRM-514 — Family jitter

- **Verifies:** AC-GRM-514.1, AC-GRM-514.2, AC-GRM-514.3, AC-GRM-514.4
- **Method:** unit

Checks the family-member retry of AC-GRM-514.3 (draw index `r = 1 .. 8`, error `err:grm.family_member_invalid` after nine
failed attempts) and the Barrel and Sack depth rule of AC-GRM-514.4.

Recomputes the jitter formula in `f64` for every jittered field and compares bits; marks a field explicit and checks it is unchanged
over 1000 member seeds.

### TEST-GRM-515 — Cross-field relations

- **Verifies:** AC-GRM-515.1
- **Method:** unit

For each relation of the kind documents, builds a violating plan and a satisfying plan and checks the two validation results. Each
violating plan must return the error code its document names (01 §2.2 step 4, REQ-GRM-515).

## Trees

### TEST-GRM-516 — Attractor sampling

- **Verifies:** AC-GRM-516.1, AC-GRM-516.2
- **Method:** property

Checks crown containment over 1000 random plans, and forces 64 rejected draws to check the attempt bound.

### TEST-GRM-517 — Growth rules

- **Verifies:** AC-GRM-517.1, AC-GRM-517.2
- **Method:** property

Instruments the growth step to count children per node per iteration, and measures edge lengths against `segment_length_m` within `1e-9` m.

### TEST-GRM-518 — Strict kill distance

- **Verifies:** AC-GRM-518.1
- **Method:** unit

Places an attractor at exactly `d_k` and one at `d_k - 1e-12` from a single node.

### TEST-GRM-519 — Termination order

- **Verifies:** AC-GRM-519.1
- **Method:** unit

Runs one fixture per termination value and the budget-exceeded fixture. The root fixture of AC-GRM-519.1 (collars only, one
`UnreachedAttractors`, no chain) is run as the `Stalled` case of root systems.

### TEST-GRM-520 — Trunk pre-growth

- **Verifies:** AC-GRM-520.1
- **Method:** property

Checks positions, `fixed` flags and the count `k = ceil(c / D)` over 1000 random trees.

### TEST-GRM-521 — Pipe-model radii

- **Verifies:** AC-GRM-521.1, AC-GRM-521.2
- **Method:** numerical

Compares exponent-2 radii with the golden fixture bit for bit, and exponents 2.5 and 3.0 with the libm form within `1e-12`.

### TEST-GRM-522 — Chain partition

- **Verifies:** AC-GRM-522.1
- **Method:** property

Checks edge partition, the chain size bound and the depth rule over 1000 random skeletons.

### TEST-GRM-523 — Keys and regions of chains

- **Verifies:** AC-GRM-523.1
- **Method:** property

Checks the keys and regions of 02 §5.2 for every chain of the property sample.

### TEST-GRM-524 — Monotone clusters

- **Verifies:** AC-GRM-524.1
- **Method:** property

Raises `leaf_density` in steps and compares existing clusters bit for bit.

### TEST-GRM-525 — Tree part order

- **Verifies:** AC-GRM-525.1
- **Method:** unit

Checks the part sequence of a tree output: chain polylines in chain order, then clusters in node order.

## Bushes, grass, flowers, roots, vines and rocks

### TEST-GRM-526 — Bush stems and attractors

- **Verifies:** AC-GRM-526.1, AC-GRM-526.2
- **Method:** property

Checks the stem disc and the upper envelope of attractors over 1000 random bush plans.

### TEST-GRM-527 — Bush trigger and anchors

- **Verifies:** AC-GRM-527.1
- **Method:** unit

Checks the trigger ellipsoid parameters and the ground anchors of the bush worked set.

### TEST-GRM-528 — Icosphere

- **Verifies:** AC-GRM-528.1, AC-GRM-528.2
- **Method:** unit

Subdivision levels are `k = 0 .. 4` (REQ-GRM-528); the level `k = 5` of earlier drafts is out of range.

Checks counts and Euler characteristic for levels 0 to 5, and compares the level-0 vertices and faces with the fixture.

### TEST-GRM-529 — Blade draws and tip

- **Verifies:** AC-GRM-529.1, AC-GRM-529.2
- **Method:** unit

Records the draw indices of `S(skeleton, blade)` for a grass plan and checks the tip radius ratio.

### TEST-GRM-530 — Blade radii positive

- **Verifies:** AC-GRM-530.1
- **Method:** property

Checks every blade radius is positive over 1000 random grass plans at the table bounds.

### TEST-GRM-531 — Flower geometry

- **Verifies:** AC-GRM-531.1, AC-GRM-531.2
- **Method:** numerical

Compares petal vertices with the formula within `1e-9` m, and checks petal count and ordinals.

### TEST-GRM-532 — Root ceiling and envelope

- **Verifies:** AC-GRM-532.1, AC-GRM-532.2
- **Method:** property

Checks `y <= 0` for root nodes and root attractors, and counts discarded draws as attempts.

### TEST-GRM-533 — Root output is static

- **Verifies:** AC-GRM-533.1, AC-GRM-533.2
- **Method:** unit

Checks empty physics, empty colliders, `None` wind and the root chain keys. Runs the stalled root fixture of AC-GRM-533.2 and checks
that it returns collars only, with one `UnreachedAttractors` and no error.

### TEST-GRM-534 — Vine segments and anchor

- **Verifies:** AC-GRM-534.1, AC-GRM-534.2, AC-GRM-534.6
- **Method:** property

Checks the segment count formula and chain length within `1e-9` m, the error for a non-finite resolved anchor position, and
the anchor frame and attachment rule of AC-GRM-534.6 on the inputs of AC-ENV-106.1. The unmatched-anchor requirement
REQ-ENV-014 is tested under ENV (TEST-ENV-110).

### TEST-GRM-535 — Rock displacement

- **Verifies:** AC-GRM-535.1, AC-GRM-535.2
- **Method:** numerical

Compares a fixture rock with the step-by-step result of 04 §3.3, and checks the sphere limit within `1e-12`.

### TEST-GRM-536 — Convex proxy

- **Verifies:** AC-GRM-536.1, AC-GRM-536.2
- **Method:** property

Checks that proxy vertices are hull vertices and the vertex bound; checks the degenerate-input error.

## Noise, terrain and water

### TEST-GRM-537 — Value noise

- **Verifies:** AC-GRM-537.1, AC-GRM-537.2
- **Method:** unit

Compares lattice values with the golden fixture for three seeds, and checks the fractal range over 100000 points.

### TEST-GRM-538 — Grid sizes

- **Verifies:** AC-GRM-538.1
- **Method:** unit

Checks `k` from 4 to 9 for the cell budget and `k = 10` for the size error.

### TEST-GRM-539 — Shape functions

- **Verifies:** AC-GRM-539.1, AC-GRM-539.2
- **Method:** golden-image

Compares each formation's default grid with its golden fixture, and checks that hill and mesa vanish outside the disc.

### TEST-GRM-540 — Thermal erosion

- **Verifies:** AC-GRM-540.1, AC-GRM-540.2, AC-GRM-540.3
- **Method:** property

Checks height conservation and the neighbour bound per pass, and that a talus above the steepest slope leaves the grid unchanged.

### TEST-GRM-541 — Terrain regions and bands

- **Verifies:** AC-GRM-541.1, AC-GRM-541.2
- **Method:** unit

Checks the region order on a fixture grid and the strata band formula including `L = 0`.

### TEST-GRM-542 — Basin component and level

- **Verifies:** AC-GRM-542.1, AC-GRM-542.2
- **Method:** unit

Checks the kept component on a two-basin fixture and the two level errors.

### TEST-GRM-543 — Outline validation

- **Verifies:** AC-GRM-543.1
- **Method:** unit

Checks each `reason` on its fixture ring.

### TEST-GRM-544 — Shoreline determinism

- **Verifies:** AC-GRM-544.1
- **Method:** property

Compares shoreline chains across repeated runs and checks the closed-chain start repetition.

### TEST-GRM-545 — Water bands and height field

- **Verifies:** AC-GRM-545.1, AC-GRM-545.2, AC-GRM-545.3
- **Method:** numerical

Checks the colour band formula of 05 §2.5 in `f64`, and that the surface heights equal `level_m` on every wet cell exactly
(AC-GRM-545.3). No wave height is evaluated: the grammar has no wave term (ADR-0290).

## Buildings, props and effects

### TEST-GRM-546 — Footprints

- **Verifies:** AC-GRM-546.1
- **Method:** unit

Checks reversal of a clockwise ring and the vertex-count and roof-kind errors.

### TEST-GRM-547 — Walls and roofs

- **Verifies:** AC-GRM-547.1, AC-GRM-547.2
- **Method:** property

Checks the wall part count and the planarity of every wall and roof quad within `1e-9` m.

### TEST-GRM-548 — Openings

- **Verifies:** AC-GRM-548.1, AC-GRM-548.2
- **Method:** unit

Checks the out-of-bounds error and the door-overlap omission on storey 0.

### TEST-GRM-549 — Primitive topology

- **Verifies:** AC-GRM-549.1, AC-GRM-549.2
- **Method:** unit

Counts vertices and triangles of the box (12) and the octagonal prism (28: 16 side, 6 per cap), and checks that `Glow`
appears only in lantern outputs.

### TEST-GRM-550 — Sample independence and bound

- **Verifies:** AC-GRM-550.1, AC-GRM-550.2
- **Method:** property

Compares the first `n` samples for counts `n` and `n + 1`, and checks the count bound.

### TEST-GRM-551 — Particle law

- **Verifies:** AC-GRM-551.1
- **Method:** numerical

Compares sampled positions and shrink factors with the closed form within `1e-12`, and checks the age range.

### TEST-GRM-552 — Atmosphere

- **Verifies:** AC-GRM-552.1, AC-GRM-552.2
- **Method:** property

Checks slab and particle counts, and that wrapped positions stay in the closed box over 1000 times.

## Physics, wind and readability

### TEST-GRM-553 — Chain derivation

- **Verifies:** AC-GRM-553.1, AC-GRM-553.2
- **Method:** numerical

Compares section formulas and particle masses within `1e-12`, and counts particles and constraints of fixture chains.

### TEST-GRM-554 — Collider derivation

- **Verifies:** AC-GRM-554.1, AC-GRM-554.2
- **Method:** property

Checks capsule coverage of trunk nodes and the hull vertex bounds.

### TEST-GRM-555 — Wind response

- **Verifies:** AC-GRM-555.1, AC-GRM-555.2
- **Method:** numerical

Compares the natural frequency with the formula within `1e-9` for each kind's reference beam, and checks field signs.

### TEST-GRM-556 — Physics gating

- **Verifies:** AC-GRM-556.1
- **Method:** unit

Disables physics on one plan per kind and checks the empty vectors, the single diagnostic and terrain's collider.

### TEST-GRM-557 — Sub-pixel pruning

- **Verifies:** AC-GRM-557.1, AC-GRM-557.2
- **Method:** property

Recomputes the pruned set from the visible extents and checks the removed records and thin-kept counts.

### TEST-GRM-558 — Mandatory parts

- **Verifies:** AC-GRM-558.1
- **Method:** property

Checks that each kind keeps its mandatory classes and that no readability error occurs for validated plans.

### TEST-GRM-559 — Stage order and physics origin

- **Verifies:** AC-GRM-559.1
- **Method:** unit

Checks the stage trace order and that no physics value comes from a removed chain.

### TEST-GRM-560 — Colour band clamp

- **Verifies:** AC-GRM-560.1
- **Method:** property

Checks every band against its ramp length over the property sample.

## Worked sets and scenarios

### TEST-GRM-561 — Worked sets validate

- **Verifies:** AC-GRM-561.1
- **Method:** unit

Validates the oak, bush, grass and forest layer plans and compares each validated value with the table in 10.

### TEST-GRM-562 — Forest layers and seeds

- **Verifies:** AC-GRM-562.1
- **Method:** inspection

A reviewer checks that the layer list and the `ordinal_base` ranges of 10 §4 are as written and pairwise distinct.

### TEST-GRM-563 — Oak visibility and silhouette

- **Verifies:** AC-GRM-563.1, AC-GRM-563.2
- **Method:** human-visual

Runs the measured visibility checks of AC-GRM-563.1 by unit test, then a reviewer applies the rubric of 10 §5 to a side render
at 16 pixels per metre.

### TEST-GRM-564 — Readability constants and worked values

- **Verifies:** AC-GRM-564.1
- **Method:** unit

Checks the two constants and recomputes the four values of 09 §6.

## Invariants (kernel, output and kinds)

Each invariant of 11 §Invariants and 12 §Invariants (per kind) has one property test. The property sample is the one fixed in
the header of this file, and each test reports the first failing plan and seed.

### TEST-GRM-601 — Part references resolve

- **Verifies:** INV-GRM-502
- **Method:** property

For every output of the property sample, each `PartRef` in `keys[i].parent` is an index below the part count of the same output.

### TEST-GRM-602 — Skeleton topology

- **Verifies:** INV-GRM-510
- **Method:** property

For every skeleton of the property sample, the parent index of each non-root node is strictly smaller than its own index, exactly
one node has no parent, and each node's `children` count equals the number of nodes whose parent it is.

### TEST-GRM-603 — Node count bound

- **Verifies:** INV-GRM-511
- **Method:** property

For every skeleton of the property sample, the node count is at most `KERNEL_NODE_CEILING` (20 000, the budget constants of 01 §8.1).

### TEST-GRM-604 — Radii finite and anchored

- **Verifies:** INV-GRM-512
- **Method:** property

For every skeleton of the property sample after the base scale, every radius is finite and at least `tip_radius_m`; the trunk root
radius equals `trunk_radius_base_m` for trees, the largest stem-root radius equals `stem_radius_base_m` for bushes, and the largest
collar radius equals `collar_radius_m` for root systems.

### TEST-GRM-605 — Radii do not shrink toward the root

- **Verifies:** INV-GRM-513
- **Method:** property

For every edge `(parent, child)` of every skeleton of the property sample, `r(parent) >= r(child)` after the base scale.

### TEST-GRM-606 — Root nodes stay under the ceiling

- **Verifies:** INV-GRM-520
- **Method:** property

For every root node of every root system of the property sample, `y <= ceiling_y` after growth.

### TEST-GRM-607 — Blade radii positive

- **Verifies:** INV-GRM-530
- **Method:** property

For every grass blade polyline of the property sample, every radius is strictly greater than zero.

### TEST-GRM-608 — Convex proxy contained and bounded

- **Verifies:** INV-GRM-531
- **Method:** property

For every rock of the property sample, each vertex of the convex proxy is a vertex of the displaced hull, and the proxy has at most
`collider_vertices` vertices.

### TEST-GRM-609 — Rock mesh counts

- **Verifies:** INV-GRM-532
- **Method:** property

For every rock of the property sample with subdivision level `k`, the mesh has `10 * 4^k + 2` vertices and `20 * 4^k` faces, after
displacement and after the facet step.

### TEST-GRM-610 — Water colour bands bounded

- **Verifies:** INV-GRM-541
- **Method:** property

For every non-empty water component of the property sample, `max_depth > 0` and every band lies in `[0, depth_colour_levels - 1]`.

### TEST-GRM-611 — Emitter samples independent of count

- **Verifies:** INV-GRM-550
- **Method:** property

For every emitter of the property sample and every `count >= n`, the samples `0 .. n-1` equal those of the emitter with `count = n`,
bit for bit (07 §3).

### TEST-GRM-612 — Physics refers to the same output

- **Verifies:** INV-GRM-551
- **Method:** property

For every output of the property sample, each `ConstraintKind` in `GrmOutput.joints` and in every derived chain refers only to
particles of that output, and each junction refers to the last particle of its parent chain and the first particle of its child chain.

### TEST-GRM-613 — Readability keeps geometry

- **Verifies:** INV-GRM-552
- **Method:** property

For every surviving part of every output of the property sample, the geometry equals the pre-readability geometry bit for bit, except
the colour bands, which may be clamped (09 §8).

### TEST-GRM-614 — Pruning removes subtrees

- **Verifies:** INV-GRM-553
- **Method:** property

For every surviving chain of the property sample, its parent chain survives readability (09 §8).

### TEST-GRM-615 — Physics values positive and finite

- **Verifies:** INV-GRM-554
- **Method:** property

For every output of the property sample, every mass, compliance, radius and rest length in derived physics is finite and strictly
positive, except junction rest lengths, which are zero (08 §2.4, §9).

### TEST-GRM-616 — Removed parts carry no physics

- **Verifies:** INV-GRM-555
- **Method:** property

For every output of the property sample, no `PhysicsBody`, joint, collider or wind value refers to a part removed by Readability, and
the subtree of each removed chain is absent from physics, joints and colliders (09 §4, §8).

### TEST-GRM-628 — Nonpositive wind fields are refused

- **Verifies:** AC-GRM-555.2
- **Method:** For every kind that responds to wind, and for each of its fields that AC-GRM-555.2 requires to be strictly positive, set the field to `0.0`. When the field's table row has `min = 0.0`, the edit passes the range check and must fail with `err:grm.nonpositive_value` (`GrmErrorCode::NonpositiveValue`), with `field` equal to the field's name and `value = 0.0`. When the row's `min` is above zero, the same edit must fail with `err:grm.param_out_of_range` and never with `nonpositive_value`. The unedited plan must pass.

### TEST-GRM-629 — Emitter value outside its range is refused

- **Verifies:** AC-GRM-550.3
- **Method:** For a Rain emitter, set one component of `velocity_mps` to `12.5`, outside the component range `[-12, 12]` of `07` §1 (rule of `07` §1, the relation that names `err:grm.emitter_invalid`). Validation must fail with `err:grm.emitter_invalid`, `field` equal to `velocity_mps` and `value` equal to `12.5`. Set the component to `12.0` and the plan must pass. A Disc emitter with `radius_m = -1.0` is a range failure of `01` §2.2 and must fail with `err:grm.param_out_of_range`, not with `emitter_invalid`.

### TEST-GRM-630 — Emptied mandatory set is refused by Readability

- **Verifies:** AC-GRM-558.1
- **Method:** For each kind, build a plan in which every part of one mandatory class of `09` §5 is narrower than `0.5` px at the plan's `ppm`, so that pruning empties the set. The Readability stage must fail with `err:grm.readability_unsatisfiable` (`GrmErrorCode::ReadabilityUnsatisfiable`), with `rule` equal to the rule of `09` R6 that the set violates and `part` equal to the key of the last part pruned. No `GrmOutput` is returned.

### TEST-GRM-631 — Diagnostics are ordered by (stage, key bytes, code)

- **Verifies:** AC-GRM-500.1
- **Method:** Build a flora plan that yields, on one stage, two warnings with different keys, two warnings with one key and different codes, and one warning with no key. The `diagnostics` list must equal the list sorted by `(stage, key bytes, code)` of `common.md` §3, with the keyless warning first. Run the same plan twice, and once with its parts listed in reverse order: the three lists must be identical.

### TEST-GRM-632 — Bool rows and unit dimensions map as stated

- **Verifies:** AC-GRM-501.1
- **Method:** (a) For every kind table, the `physics_enabled` row is a `BoolRow`; its mapped `ParamSpec` has `ty = GenType::Bool`, `default = GenValue::Bool(true)` and `range = None`, and the row carries no jitter. (b) For every `ParamUnit` variant, the `Dim` computed by the rule of `common.md` §6.3 equals the exponent vector of its table row, and every exponent lies in `-4..=4`. (c) A `Degree` row with default `90` maps to the `f64` value of `90 · pi / 180` computed by that rule, with dimension `Dim::ANGLE` and no unit.
