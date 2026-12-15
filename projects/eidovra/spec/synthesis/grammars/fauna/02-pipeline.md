# 02 — Generation pipeline, artifacts, stage hashing and incremental regeneration

Owner: GRM. This file fixes the stage order, the output record, the stage hashing that makes
regeneration incremental, the job decomposition, and the derived-id rules. Stage algorithms for
articulation are in `03`, surface and materials in `04`, family templates in `05`–`07`, limits
and diagnostics in `08`.

---

## 1. Output record

### type:CreatureArtifacts
- **Owner:** GRM

```rust
pub struct CreatureArtifacts {
    pub header: GrmPlanHeader,                // common.md §1; the header of the plan that produced the artifacts
    pub plan_hash: ContentHash,               // DATA ContentHash of the BodyPlan encoding (01 §4.2) with every `children` vector in the order of 01 §4.1; the origin (family or fictional) is not hashed
    pub segments: Vec<ExpandedSegment>,       // 01 §3.4; S1
    pub parts: Vec<PartMesh>,                 // S2 and S3; one per (copy, kind), in segment order
    pub articulation: SkeletonPlan,           // RIG value (rigging/generation.md §1.1); one PlanJoint per expanded segment; S4 and S8 (03 §2, §7)
    pub ground: GroundRecord,                 // S4; the ground rule that was applied (03 §3)
    pub skin: SkinWeights,                    // RIG; S5 (03 §4)
    pub sockets: Vec<Socket>,                 // RIG; S6
    pub colliders: Vec<Collider>,             // PHY; S7
    pub surface: Vec<PartSurface>,            // S9; one per Body part (04 §3)
    pub regions: Vec<RegionRecord>,           // S10
    pub bounds: Aabb3,                        // GEO; rest-pose bounds of all parts, metres
    pub diagnostics: Vec<GrmDiagnostic>,      // common.md §3; S0 to S11, in stage order
    pub stage_records: Vec<StageRecord>,      // §3.2, sorted by (stage, key bytes, ancestor path, ordinal)
}
```

`articulation`, `skin`, `sockets`, `colliders` and `surface` are the values of `03` §2 to §7 and `04` §3. GRM builds
the articulation as a RIG `SkeletonPlan` and does not construct RIG's `Skeleton`: `build_skeleton` of RIG is the only
constructor (`rigging/generation.md` §1.2). RIG derives from the plan the IK chains, IK targets, pole targets and
contact points of the built skeleton, so `CreatureArtifacts` holds none of them as separate fields. The counts that SCN-01 step 9 reads (chains, links, poles, contact points) are the readings of `articulation` stated in `common.md` §5 rule 2, and `CreatureArtifacts` is the `Fauna` variant of `GrmArtifacts` (`common.md` §5). The pole point of
each chain is carried in `PlanLimb.pole` inside `articulation` (`03` §7.5). The mapping of `03` §2.1 (semantic key to
`RigName`, segment role to `BoneRole`, `BodySide` to `BoneSide`) is fixed there. Consumers that need the chains read
them from the built skeleton (`09` §4).

Precision. Every value of this record is an `f64` domain value before the quantization boundary of ADR-0016.
No stage defines arithmetic after that boundary.

### type:GroundRecord
- **Owner:** GRM

```rust
pub struct GroundRecord {
    pub ground_y: f64,                        // the value subtracted from every rest translation (03 §3), metres
    pub rule: GroundRule,                     // which branch of 03 §3 applied
}

pub enum GroundRule { Feet, Tails }           // Feet: at least one Foot leaf; Tails: otherwise
```

### type:PartMesh
- **Owner:** GRM

```rust
pub struct PartMesh {
    pub key: SemanticKey,
    pub ordinal: u32,
    pub kind: PartKind,
    pub mesh: Mesh3,                          // GEO; in the copy's bone-local frame, metres
    pub primitive_roles: Vec<MaterialRole>,   // Extremity only: one role per triangle of `mesh`, in triangle order (04 §5.5); empty for Body
}
```

### type:PartKind
- **Owner:** GRM

```rust
pub enum PartKind { Body, Extremity }
```

### type:RegionRecord
- **Owner:** GRM

```rust
pub struct RegionRecord {
    pub region_id: u32,                       // dense index in sorted region order (04 §6)
    pub key: SemanticKey,
    pub ordinal: u32,
    pub expansion_index: u32,                 // position of the copy in the expanded list (01 §3.5); unique per artifact set
    pub base: MaterialRole,                   // role used where no pattern applies
    pub name: SmolStr,                        // "<semantic key>#<expansion index>", used by EXP for material names (04 §6)
}
```

### type:StageRecord
- **Owner:** GRM

```rust
pub struct StageRecord {
    pub stage: GrmStage,                      // common.md §2
    pub key: Option<SemanticKey>,             // None for whole-creature stages
    pub ordinal: u32,                         // 0 for whole-creature stages; with key and the ancestor path, the copy identity (01 §2.5)
    pub input_hash: ContentHash,              // §3.1; S1 has one whole-creature record (§3.1)
}
```

The stage identifiers (`GrmStage`, the fauna variants `S0Instantiate` to `S11Assemble`), the diagnostic record
(`GrmDiagnostic`, `GrmSeverity`) and the error code type (`GrmErrorCode`) are defined in `../common.md` §2 and §3
(ruling R6.7, ADR-0297). This file adds no stage, diagnostic or error type of its own.

### type:GrammarJobState
- **Owner:** GRM

```rust
pub struct GrammarJobState {
    pub stage: GrmStage,                      // the stage being run (common.md §2)
    pub cursor: u32,                          // index of the next copy or chain to process in that stage
    pub total: u32,                           // number of steps of that stage (fixed when the stage starts)
    pub artifacts: CreatureArtifacts,         // partial result; not exposed until S11 completes
}
```

---

## 2. Stage order

Stages run in the order below. Each stage is a pure function of the outputs of earlier stages
and of the input record. A stage that produces an error diagnostic of severity `Error` stops the
pipeline after the stage completes (REQ-GRM-027); a warning does not stop it.

| Stage | Name | Reads | Writes | Specified in |
|---|---|---|---|---|
| S0 | Instantiate and validate | `GrammarInput` | `BodyPlan`, diagnostics | 05–07, 08 |
| S1 | Expand | `BodyPlan` | `segments` | 01 §3 |
| S2 | Segment geometry | `segments`, ART `pixels_per_metre` | `parts` (Body) | §2.3 |
| S3 | Extremity geometry | `segments`, `parts` | `parts` (Extremity) | 04 §5 |
| S4 | Skeleton | `segments` | `articulation` (SkeletonPlan), `ground` | 03 §2, §3 |
| S5 | Skin weights | `parts` (Body), `articulation` | `skin` | 03 §4 |
| S6 | Sockets | `segments`, `articulation` | `sockets` | 03 §5 |
| S7 | Colliders | `segments`, `articulation` | `colliders` | 03 §6 |
| S8 | IK | `articulation`, `segments` | `PlanLimb.pole` inside `articulation` (chains and contacts are RIG's, built from the plan) | 03 §7 |
| S9 | Surface | `segments`, `parts`, `SurfacePlan` | `surface` | 04 §3 |
| S10 | Regions | `segments`, `SurfacePlan`, `surface` | `regions` | 04 §6 |
| S11 | Assemble | all | `bounds`, `diagnostics`, `stage_records` | 08 |

### 2.1 S0 — Instantiate and validate

1. If `PlanSource::Family(p)`, compute `BodyPlan = template(p)` (05–07).
2. Check every numeric field against its range (`08` §2). A field outside its range produces
   `err:grm.param_out_of_range` with `measured` and `limit`; a non-finite value produces
   `err:grm.nonfinite_value`.
3. Check keys, duplicate siblings, the root rule, the chain rule, symmetry (01 §1, §2, §3, §4).
4. Count the copies the plan would expand to, computed as the product of `count` and the mirror
   factor down each path, **without allocating** them. Exceeding a limit of `08` §3 produces the
   limit's error and stops S0.
5. Apply the family anatomical constraints (`05`–`07`, each family's last section).

### 2.2 S1 — Expand

Runs the algorithm of `01` §3.5. Output is the `segments` list. Failure: a limit error from S0
cannot occur here; an internal inconsistency produces `err:grm.internal` (`08` §2).

### 2.3 S2 — Segment geometry

For each Body copy `c` (every `ExpandedSegment`, including `Trunk`):

```text
rings   = clamp(round_half_even(length_m * ppm * 2), 3, 48)
r_max   = max over stations of (ry + rz) / 2
sides   = clamp(round_half_even(2 * pi * r_max * ppm * 2), 6, 64)
```

`round_half_even` is the rounding of `contracts.md` §10.7 (ties go to the even integer). `ppm` is
`GrmArtInputs.pixels_per_metre`. Ring `j` (`j = 0 .. rings`) is at `u_j = j / rings` along the bone. At
`u` the radii are obtained by smoothstep interpolation between the two stations `t_a <= u <= t_b`:

```text
s     = (u - t_a) / (t_b - t_a)
w     = s * s * (3 - 2 * s)                       smoothstep; each product and sum is a correctly rounded
                                                  f64 operation, evaluated in this order (contracts.md §10.2)
ry(u) = ry_a + (ry_b - ry_a) * w
rz(u) = rz_a + (rz_b - rz_a) * w
```

**Welded seam (rule R-SEAM).** Ring `j` has exactly `sides` vertices `(j, k)` for `k = 0 .. sides - 1`,
at angle `theta_k = 2 * pi * k / sides` and position `(u_j * length_m, ry(u_j) * cos(theta_k),
rz(u_j) * sin(theta_k))`. There is no vertex `k = sides`: the triangle that wraps from `k = sides - 1`
to `k = 0` references vertex `(j, 0)`, and it carries the unwrapped corner value `v = 1.0` for that
corner (ADR-0303: one welded vertex, corner UV). Each ring-to-ring quad between `j` and `j + 1` and
sides `k` and `k + 1 mod sides` is two triangles.

**Caps (rule R-CAP).** The ring `j = 0` and the ring `j = rings` each have one centre vertex, at
`(0, 0, 0)` and `(length_m, 0, 0)` respectively (bone-local). Each cap is a fan of `sides` triangles
from the centre to the ring. Cap triangles are assigned to the **rim cells** (§3, `04` §2.1): a cap
triangle that spans sides `k` and `k + 1` of the rim belongs to cell `(0, k)` for the start cap and to
cell `(rings - 1, k)` for the end cap. Every triangle of the part therefore belongs to exactly one cell.

Surface parameters of every vertex: `u = u_j`, `v = theta_k / (2 * pi)` (`v` in `[0, 1)`; wrapped
triangle corners use `v = 1.0`). Centre vertices carry `v = 0.0`. These are the parameters used by S9
(`04` §3).

Counts (welded): vertices `rings * sides + 2` for the rings `j = 0 .. rings - 1` plus `j = rings`,
that is `(rings + 1) * sides + 2`; triangles `2 * rings * sides + 2 * sides`. At the maxima
(`rings = 48`, `sides = 64`) the vertex count is `49 * 64 + 2 = 3 138` and the triangle count is
`6 272`.

Per-copy jitter from `01` §5.4 is already applied to `length_m` and the radii before S2 runs.

### 2.4 S4 — Skeleton and ground placement

One bone per expanded copy (`03` §2). The rest transform of each bone is `T_child` of `01` §3.1. The
bones are emitted as the RIG `SkeletonPlan` of §1 (`03` §2.1 gives the field mapping). Ground placement
is the rule of `03` §3, with the contact definition of `03` §7.3 (the contact point is the leaf tail):

```text
contacts_y = for each Foot leaf: tail.y - contact_radius_m       (contact_radius_m: the depth of the foot geometry below the tail, 04 §5.4; ADR-0298)
ground_y   = min(contacts_y)                                     rule Feet
ground_y   = min over all bone tails of tail.y                   rule Tails, when there is no Foot leaf
all rest translations are shifted by (0, -ground_y, 0)           after this the lowest point of every foot touches y = 0
```

The chosen rule and `ground_y` are stored in `CreatureArtifacts.ground` (`GroundRecord`, §1) and in the
S4 stage record. The creature root is the trunk base, so its rest position after shifting has
`x = 0` and `z = 0`.

### 2.5 S11 — Assemble

Computes `bounds` (`Aabb3` over all Body and Extremity parts, in rest pose), the readability
diagnostics of `08` §4, the budget checks of `08` §3, and the stage records. Its output is the
complete `CreatureArtifacts`. Only S11's output is ever exposed (REQ-GRM-027).

---

## 3. Stage hashes and reuse

### 3.1 Hash definition

The hash of a stage record is

```text
input_hash = BLAKE3( canonical_encoding( stage, GRM_GRAMMAR_VERSION, stage_inputs ) )
```

`canonical_encoding` is the postcard encoding of §1 of `01` (ordered maps only, contracts.md §15).
`stage_inputs` is the list below, always in canonical order. Entity-level stages hash only the
inputs of that entity (its own copy record and the inputs it reads), so an unchanged entity has an
unchanged hash.

| Stage | Entity | Hashed inputs |
|---|---|---|
| S1 | whole | the `BodyPlan` (the plan encoding of `01` §1) with every `children` vector in the order of `01` §4.1, and the `GRM_GRAMMAR_VERSION` |
| S2 | copy | `length_m`, `profile`, `ppm`, copy seed draws used by §01 §5.4 (the jittered values themselves) |
| S3 | copy | `extremity`, `length_m`, `ppm` |
| S4 | whole | every copy record's `length_m`, `attach`, `role`, `ik`, `ground rule` |
| S5 | copy | the S2 hash of the copy, of its parent and of its children; `length_m`, `attach`, `splay`, `bend` of the copy, its parent and its children; `joint_blend_m` (no S4 input, see §3.4) |
| S6 | socket | the copy record it attaches to, the socket rule of `03` §5 |
| S7 | copy | `profile`, `length_m`, the collider rule of `03` §6 |
| S8 | chain | the copy records of its chain and the S4 hash |
| S9 | copy | the copy record, the S2 hash, the `PatternBinding` values that select it, the copy seed |
| S10 | region | the copy record and the `SurfacePlan` bindings that select it |
| S11 | whole | the stage records of all earlier stages, in order |

### 3.2 Reuse

For a new `GrammarInput`, the pipeline recomputes S0 and S1 (both are cheap and structural) and
then, for each stage and entity, compares its new hash with the hash of the previous artifacts for
the same `(stage, copy identity)`, where the copy identity is `(ancestor path, key, ordinal)` of `01` §2.5. The
triple `(stage, key, ordinal)` alone is not a valid lookup, because copies under different parents can share it. An
equal hash reuses the previous output; an unequal hash
recomputes the entity. Reuse is exact: the reused output is the output the recomputation would
produce, bit for bit (REQ-GRM-021).

### 3.4 Why S5 does not depend on the ground offset

The skin weights of `03` §4.2 use only the relative transforms `inverse(rest_B) · rest_C`, for `B` and
`C` in the candidate set. The ground placement of `03` §3 subtracts the same vector from every rest
translation, so the common shift cancels in every relative transform. Each relative transform is
`Translate(a_C) · R_C` (`01` §3.1) and depends only on the attach, splay and bend of `C` and on the
length of its parent, all of which are in the S5 inputs of §3.1. The S5 hash therefore has no S4 input,
and an edit to one copy recomputes S5 only for that copy, its parent and its children (REQ-GRM-022).

### 3.3 Dirty propagation

Dirty-entity rules, applied after the hash comparison:

- A dirty copy makes its parent and its children dirty for S5 (skin), because their skin weights
  depend on the shared joint region.
- A dirty copy makes every chain that contains it dirty for S8.
- A change to `ppm`, the seed, or `joint_blend_m` makes all copies dirty for the stages that read
  them (S2, S5, S9 for the seed).
- A change of `SurfacePlan.bindings` makes only the copies selected by the old or new binding
  dirty for S9 and S10.

This is the complete set of cross-entity dependencies. No other stage reads another entity.

---

## 4. Job decomposition

### 4.1 Steps

Every stage that loops over entities runs as one job step per entity (copy or chain), in canonical
order (`01` §4.1). `GrammarJobState` (§1) holds the cursor. The step bounds are:

- one copy's S2 or S3 mesh: at most `(48 + 1) * 64 + 2 = 3 138` vertices (`08` §3);
- one copy's S9 pattern evaluation: at most `4 096` pattern points (`04` §4.1);
- one chain's S8: at most `8` links (`08` §3).

A step never reads or writes another step's entity except through the frozen inputs of the
previous stage, so the steps of one stage may run in any order on any number of workers and give
the same output (contracts.md §10.5, ADR-0005).

### 4.2 Job kind

The grammar runs as the ARCH job kind `JobKind::GeneratorEval` (`architecture/effects-jobs.md` §3.2, contracts §14,
ADR-0017), which SYN requests through `Effect::Job` (`_interfaces.md`, Consumes ARCH). Its input is owned by value. `JobRequest` carries `GrammarInput` by value or
by `ContentHash`. The run is one job charged to SYN's `ResourceLimits` (ADR-0292). A caller may lower the
budgets of `08` §3 for that run and may not raise them; the lowering, the node keys and the diagnostics follow
ADR-0296 and `08` §3.

---

## 5. Derived identifiers

Every entity produced by the pipeline receives a derived id (contracts.md §6.3) from a
`DerivationKey` whose fields are:

- `root`: `DerivationRoot::GeneratorInstance(id)`, where `id` is the `GeneratorInstance` that ran (SYN, `_interfaces.md`;
  ruling R3.2, `contracts.md` §6.3);
- `node_path`: `[GenNodeKey("grm.<stage>")]` followed by one `GenNodeKey` per ancestor of the copy, from
  the root down to its parent, each written `"<ancestor key>#<ancestor ordinal>"` (`01` §2.5). For a
  root copy the path is the one-element list. `<stage>` is the stage name in lower case (`expand`,
  `segment`, `extremity`, `skeleton`, `skin`, `sockets`, `colliders`, `ik`, `surface`, `regions`,
  `assemble`); S0 produces no entities. Whole-creature stages (S1, S4, S11) use the one-element list;
- `semantic_key`: the `SemanticKey` of the copy, or the socket, chain or region key;
- `ordinal`: the ordinal of `01` §3.5 (a sibling index, `contracts.md` §6.3).

The ancestor path in `node_path` is what makes the key unique: two copies with the same
`semantic_key` and `ordinal` have different parent copies, so their `node_path` values differ
(`01` §2.5, INV-GRM-003). Stage-distinct node paths make a bone, a collider and a socket of one copy
different entities with different ids. The parameter values and the seed are not part of the key
(ADR-0007).

### 5.1 Names

A RIG bone name (`RigName`, `rigging/data-structures.md`) is `[a-z][a-z0-9_]*`, 1 to 64 bytes, so it
cannot contain a dot. The `RigName` of a joint is the semantic key with every `.` replaced by `__`,
followed by `_` and the expansion index of the copy (its position in `segments`, decimal). The
expansion index makes every name unique within the skeleton, and the `"__"` rule of `01` §2.1 keeps
the mapping of keys injective. A name longer than 64 bytes fails S4 with `err:grm.rig_name_too_long`
(`08` §2). The `RigName` is a display and export name. It is not an identity: identity is the
derived id above.

---

## 6. Requirements

### REQ-GRM-020 — Fixed stage order and outputs
- **Statement:** The pipeline shall run stages S0 to S11 in the order of §2, and each stage shall write exactly the outputs listed for it in §2.
- **Priority:** must

#### AC-GRM-020.1 — Stage order in the record
- **Criterion:** For a successful run, the `stage_records` list contains at least one record for each of S1 to S11 and the first record of each stage appears after the first record of every earlier stage. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, creature_artifacts,
        all(K, grm_stage,
            holds(1 =< grm.stage_index(K) and grm.stage_index(K) =< 11)
            => holds(array.any(stage_records(A), R => stage(R) == K))))
    & all(A, creature_artifacts, all(J, grm_stage, all(K, grm_stage,
        holds(1 =< grm.stage_index(J) and grm.stage_index(J) < grm.stage_index(K) and grm.stage_index(K) =< 11)
        => holds(array.index_of(stage_records(A), array.get(array.filter(stage_records(A), R => stage(R) == J), 0)) < array.index_of(stage_records(A), array.get(array.filter(stage_records(A), R => stage(R) == K), 0)))))).
evidence := [universal, universal].
```

#### AC-GRM-020.2 — No stage writes another stage's output
- **Criterion:** A test run that records the fields written by each stage shows that the set of fields changed by each stage equals the set listed for it in §2 (static check plus a runtime field diff over the default plans). Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [family_default_inputs(7), instrumented_pipeline("records the fields written by each stage")].
do := [run_pipeline(family_default_inputs), diff_fields_written_per_stage(), static_check("stage outputs of section 2")].
expect := [changed_fields(s0) == [body_plan, diagnostics], changed_fields(s1) == [segments], changed_fields(s2) == [parts_body],
           changed_fields(s3) == [parts_extremity], changed_fields(s4) == [articulation, ground], changed_fields(s5) == [skin],
           changed_fields(s6) == [sockets], changed_fields(s7) == [colliders], changed_fields(s8) == [articulation_plan_limb_pole],
           changed_fields(s9) == [surface], changed_fields(s10) == [regions], changed_fields(s11) == [bounds, diagnostics, stage_records],
           static_check_result == pass].
```

### REQ-GRM-021 — Exact reuse of unchanged entities
- **Statement:** An entity whose stage input hash equals the previous hash shall reuse the previous output, and the reused output shall be bit-identical to a fresh computation of that entity.
- **Priority:** must

#### AC-GRM-021.1 — Reuse equals recomputation
- **Criterion:** For 200 valid plans drawn by `random_plan` and one valid `random_edit` each (`10` §3), the artifacts produced by incremental regeneration equal the artifacts of a fresh full run, compared field by field with bit-exact equality of every `f64`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, plan_edit_case,
        holds(grm.encode(grm.run_incremental(grm.artifacts(before(C)), after(C))) == grm.encode(grm.run(after(C))))).
evidence := sampled(gen.RandomPlanEdit, 200).
```

#### AC-GRM-021.2 — Unchanged copies are not recomputed
- **Criterion:** After an edit to the length of one leg, the instrumented pipeline recomputes S2 for exactly one copy and S3 for at most one copy, and recomputes no S2 or S3 entity for any other copy. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [instrumented_pipeline, plan_with_a_leg(leg)].
do := [edit_length_m(leg), run_incremental_regeneration()].
expect := [array.len(recomputed_copies(s2)) == 1, array.len(recomputed_copies(s3)) =< 1,
           array.filter(array.concat(recomputed_copies(s2), recomputed_copies(s3)), X => X \== leg) == []].
```

### REQ-GRM-022 — Dirty propagation matches the dependency rules
- **Statement:** Entities recomputed after an edit shall be exactly those selected by the dependency rules of §3.3 and §3.4.
- **Priority:** must

#### AC-GRM-022.1 — Neighbour skin is recomputed
- **Criterion:** After an edit to the length of one copy `C`, the S5 recomputation set equals `C`, its parent and its children, and no other copy; an edit to the `length_m` of `C` also changes the S5 inputs of `C`'s children only through their attach point (`01` §3.1), so they are in the set. A change of `ground` (any foot length or any tail) recomputes S5 for no copy, because the ground shift cancels in every relative transform (§3.4). Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [instrumented_pipeline, plan_with_copy(c), plan_with_ground_change(ground)].
do := [edit_length_m(c), run_incremental_regeneration(), edit_ground(ground), run_incremental_regeneration()].
expect := [array.sort(recomputed_copies(s5, after_edit(c))) == array.sort(array.concat([c, parent_of(c)], children_of(c))),
           recomputed_copies(s5, after_edit(ground)) == []].
```

#### AC-GRM-022.2 — Binding edit scope
- **Criterion:** Changing one `PatternBinding` whose selector matches k copies recomputes S9 and S10 for exactly those k copies and for no others. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [instrumented_pipeline, pattern_binding(binding, selector_matches(k))].
do := [change_pattern_binding(binding), run_incremental_regeneration()].
expect := [array.len(matched_copies(binding)) == k, recomputed_copies(s9) == matched_copies(binding), recomputed_copies(s10) == matched_copies(binding)].
```

### REQ-GRM-023 — Bit-identical output across platforms
- **Statement:** For the same `GrammarInput`, `CreatureArtifacts` shall be bit-identical on native x86-64, native aarch64 and wasm32.
- **Priority:** must

#### AC-GRM-023.1 — Cross-platform equality
- **Criterion:** The BLAKE3 hash of the canonical encoding of `CreatureArtifacts` for each `10` §2 reference input is identical on all three targets, and equals the hash that Noema's reference machine computes for the same library and input (ADR-0015: agreement with the reference machine is the test of the emitted code). Exact.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [reference_inputs("10 section 2"), builds([native_x86_64, native_aarch64, wasm32])].
reference := noema_reference_machine("ADR-0015").
expect := [std.hash.blake3(grm.encode(grm.artifacts(on(native_x86_64, reference_input)))) == std.hash.blake3(grm.encode(grm.artifacts(on(native_aarch64, reference_input)))),
           std.hash.blake3(grm.encode(grm.artifacts(on(native_x86_64, reference_input)))) == std.hash.blake3(grm.encode(grm.artifacts(on(wasm32, reference_input)))),
           std.hash.blake3(grm.encode(grm.artifacts(on(native_x86_64, reference_input)))) == std.hash.blake3(grm.encode(grm.artifacts(on(noema_reference_machine("ADR-0015"), reference_input))))].
tolerance := exact.
```

### REQ-GRM-024 — Bounded resumable steps
- **Statement:** Every job step shall do bounded work as §4.1 states, and a job shall be resumable from its `GrammarJobState` after any completed step.
- **Priority:** must

#### AC-GRM-024.1 — Step bounds
- **Criterion:** Instrumented runs over the reference inputs of `10` §2 record no step with more than 3 138 mesh vertices, 4 096 pattern points or 8 chain links. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [reference_inputs("10 section 2"), instrumented_runs(grm.run)].
do := [record_work_of_every_step()].
expect := [array.all(steps, S => mesh_vertices(S) =< 3138), array.all(steps, S => pattern_points(S) =< 4096), array.all(steps, S => chain_links(S) =< 8)].
```

#### AC-GRM-024.2 — Resume equals uninterrupted run
- **Criterion:** Interrupting a run after every possible step index and resuming from the stored `GrammarJobState` yields artifacts identical to an uninterrupted run. Exact.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [reference_inputs("10 section 2"), grammar_job_state_stored_after(every_step_index)].
do := [interrupt_after(step_index), resume_from(stored_grammar_job_state)].
expect := [resumed_artifacts == uninterrupted_artifacts].
```

### REQ-GRM-025 — Cancellation
- **Statement:** A cancelled job shall discard its `GrammarJobState` and produce no artifacts, per contracts.md §14.
- **Priority:** must

#### AC-GRM-025.1 — No output after cancel
- **Criterion:** A cancel issued after any step returns no `CreatureArtifacts` and leaves no entity in the derived store for the cancelled `input_hash`. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pipeline_run(input_hash), cancel_after(every_step)].
do := [issue_cancel()].
expect := [returned_artifacts == None(), array.len(derived_store_entities(input_hash)) == 0].
```

### REQ-GRM-026 — Derived ids from the derivation key
- **Statement:** Every entity shall receive a derived id computed from the `DerivationKey` of §5 and no other data.
- **Priority:** must

#### AC-GRM-026.1 — Id independence from parameters
- **Criterion:** Changing lengths, radii, the seed, the pixels per metre or any pattern parameter leaves every entity's derived id unchanged. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, parameter_change_case,
        holds(grm.derived_ids(before(C)) == grm.derived_ids(after(C)))).
evidence := universal.
```

#### AC-GRM-026.2 — Stage distinctness
- **Criterion:** The bone, the body part and the collider of one copy have three distinct derived ids. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, creature_artifacts,
        holds(array.all(segments(A), C =>
            (grm.derived_id(segments(A), "S4Skeleton", C) \== grm.derived_id(segments(A), "S2Segment", C)
             and grm.derived_id(segments(A), "S4Skeleton", C) \== grm.derived_id(segments(A), "S7Colliders", C)
             and grm.derived_id(segments(A), "S2Segment", C) \== grm.derived_id(segments(A), "S7Colliders", C))))).
evidence := universal.
```

### REQ-GRM-027 — Failure exposes nothing partial
- **Statement:** When a stage produces an error diagnostic, the pipeline shall stop after that stage and return the diagnostics only; no artifact of a later stage and no partial artifact shall be returned.
- **Priority:** must

#### AC-GRM-027.1 — Error stops the pipeline
- **Criterion:** A plan that fails S0 returns the diagnostics of S0 and an empty artifact set, with no stage record after S0. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, grammar_input,
        holds(grm.s0_diagnostics(plan(I)) \== []) => holds(grm.run(I) == Err(grm.s0_diagnostics(plan(I))))).
evidence := universal.
```

### REQ-GRM-028 — Budgets are reported
- **Statement:** S11 shall report every budget of `08` §3 that a result reaches, as a warning or an error as `08` §3 states.
- **Priority:** must

#### AC-GRM-028.1 — Budget diagnostics
- **Criterion:** A plan whose vertex count exceeds 65 536 fails with `err:grm.budget_exceeded` with `measured` equal to the actual count. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, grammar_input,
        holds(grm.vertex_count(I) > limit.grm_fauna_max_vertices)
        => holds(array.any(grm.run_diagnostics(I), D =>
                grm.code_identifier(D) == "grm.budget_exceeded"
                and option.is_some(measured(D)) and option.value(measured(D)) == f64.of_int(grm.vertex_count(I))))).
evidence := universal.
```

### REQ-GRM-029 — Pure stages with no ambient state
- **Statement:** Every stage shall be a pure function of its inputs (contracts.md §2), and no stage shall read the clock, the file system, the environment or global state. Under ADR-0015 the stages are Noema definitions, and Noema's kernel guarantees purity, totality and the absence of hidden state for them when the library is committed.
- **Priority:** must

#### AC-GRM-029.1 — Static check of the emitted code
- **Criterion:** The Rust emitted for the grammar library contains no `static mut`, `thread_local!`, interior-mutability types holding computed state, or calls to `std::time`, `std::fs`, `std::env`, or `rand`. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(I, rust_item,
        holds(array.all(["static mut", "thread_local!", "std::time", "std::fs", "std::env", "rand"], T => (\+ rust.mentions(I, T)))
              and (\+ rust.interior_mutable_state(I)))).
evidence := static("a scan of the Rust emitted for the grammar library").
```

---

## 7. Invariants

### INV-GRM-004 — Artifacts are complete or absent
- **Statement:** A `CreatureArtifacts` value exists only when S0 to S11 have all completed without error; every `stage_records` list contains exactly one record per (stage, entity) that the stage produced.
- **Verification:** property

```formal
statement := all(A, creature_artifacts,
        holds(array.all(diagnostics(A), D => grm.variant(severity(D)) \== "Error")
              and array.any(stage_records(A), R => grm.variant(stage(R)) == "S11Assemble")
              and array.sort(array.map(stage_records(A), R => grm.stage_entity(R))) == array.sort(grm.stage_entities(A)))).
evidence := universal.
```

### INV-GRM-005 — Stage records match inputs
- **Statement:** For every stage record, recomputing `input_hash` from the artifacts' inputs yields the recorded hash.
- **Verification:** property

```formal
statement := all(A, creature_artifacts,
        holds(array.all(stage_records(A), R => input_hash(R) == hash_object(grm.stage_hash_bytes(A, R))))).
evidence := universal.
```

---

## 8. Glossary links

Terms are defined in `01` §8. This file adds no terms.
