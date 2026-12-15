# 07 — Fictional anatomies

Owner: GRM. A fictional anatomy is a creature whose body plan is authored directly as a `BodyPlan`
value (`01` §1.1) and carried as `PlanSource::Fictional`. It uses the same expansion (`01` §3), the same
pipeline (`02`), the same articulation (`03`), surface (`04`) and validation (`08`) as the families of
`05` and `06`. No fictional plan has its own geometry, skeleton or pattern code path (REQ-GRM-001).

This file states what an author may express, what the grammar enforces for any plan, and three worked
body plans whose values are concrete data. The worked plans exercise the limits: a six-legged body, a
radial set of chained tentacles that stays under the appendage limit, and a segmented body that stays
under the depth limit.

---

## 1. What an authored plan may express

A `BodyPlan` is a tree of `SegmentSpec` values (`01` §1.1). An author can express:

| Anatomy | Expression |
|---|---|
| Any number of limbs | a `Limb` spec with `count = c` (1..=32) and `Mirror::None`, or with `Mirror::Bilateral` for pairs, under a body segment with `Spread::Along` or `Spread::Radial` |
| Limbs made of chained links | a path of nested `Limb` specs; 2 to 8 links per IK chain (`03` §7.1) |
| Limbs with no IK | a `Limb` chain with `IkRole::None` on its leaf (forward kinematics only) |
| Several heads or trunks | more than one `Head` spec under one parent, or a `Spine` chain |
| Radial appendages | `Spread::Radial { sweep_deg }` with `count` copies around the parent's +X axis |
| Appendages of other roles | `Wing`, `Antenna`, `Mandible`, `Fin`, `Ear`, `Horn`, `Crest`, `Accessory`, `Tail` |
| Any extremity | any `Extremity` of `01` §1.2 at any leaf, subject to the IK pairing of `03` §7.1 |

The root is one `Trunk` with `Spread::None`, `Mirror::None` and `count = 1` (REQ-GRM-017 of `01`).
`root_pitch` is required, in radians, and lies in `[0, pi/2]` (`01` §1.1). Intermediate pitches are valid: the pitch
selects the body axis, and `03` §3 and `04` §5 work for every value in that range.

---

## 2. Rules every fictional plan must pass

The S0 rules of `02` §2.1 apply unchanged:

1. Every numeric field is in its range (`01` §1, `08` §2); NaN and infinity are rejected.
2. Keys are unique per parent, syntactically valid and at most 12 elements deep (`01` §2.1).
3. A `Mirror::Bilateral` spec appears only when `common.symmetry = Bilateral` (REQ-GRM-013 of `01`).
4. The count of expanded copies, computed without allocation, stays within the limits of `08` §3: 256
   copies, 48 appendage copies, 8 links per chain, expansion depth 11 (a copy at depth 12 is an error).
   A mirrored copy must also satisfy the key element limit of `01` §2.1 (12 elements including the side
   element): a mirrored copy at depth 11 fails with `err:grm.plan_key_syntax`.
5. A fictional plan is valid when S0 reports no error. There is no fictional-only rule, so choosing
   `Fictional` does not relax any family rule.

Depth is counted from the root: the root is depth 0 and a child is one deeper than its parent
(`01` INV-GRM-002).

---

## 3. Worked body plan 1: hexapod

Three leg pairs on a horizontal trunk with a head and two mandibles. Expanded: 1 trunk, 1 head, 2
mandibles, and 6 legs of three links each (18 copies), 1 + 1 + 2 + 18 = 22 copies in total. Legs are
appendage copies: 6 leg roots and 12 link copies, which is 18 appendage copies together with the
mandibles' 2, for 20 appendage copies in total, under the limit.

```rust
// Data, not code: the value an author saves as a fictional plan.
BodyPlan {
    root_pitch: 0.0,
    root: SegmentSpec {
        key: "trunk", role: Trunk, length_m: 0.10,
        profile: [(0.0, 0.020, 0.020), (0.5, 0.030, 0.030), (1.0, 0.020, 0.020)],
        attach: Attach { t: 0.0, offset_m: [0.0; 3], splay_deg: 0.0, bend_deg: 0.0 },
        count: 1, spread: None, mirror: None, ik: None, extremity: None,
        children: [
            SegmentSpec {
                key: "head", role: Head, length_m: 0.04,
                profile: [(0.0, 0.015, 0.015), (1.0, 0.012, 0.012)],
                attach: Attach { t: 1.0, offset_m: [0.0; 3], splay_deg: 0.0, bend_deg: 0.0 },
                count: 1, spread: None, mirror: None, ik: None, extremity: None, children: [],
            },
            SegmentSpec {
                key: "mandible", role: Mandible, length_m: 0.02,
                profile: [(0.0, 0.004, 0.004), (1.0, 0.002, 0.002)],
                attach: Attach { t: 1.0, offset_m: [0.0, -0.005, 0.004], splay_deg: 0.0, bend_deg: -20.0 },
                count: 1, spread: None, mirror: Bilateral, ik: None, extremity: None, children: [],
            },
            SegmentSpec {
                key: "leg", role: Limb, length_m: 0.03,
                profile: [(0.0, 0.006, 0.006), (0.5, 0.005, 0.005), (1.0, 0.004, 0.004)],
                attach: Attach { t: 0.1, offset_m: [0.0, -0.01, 0.02], splay_deg: 0.0, bend_deg: -90.0 },
                count: 3, spread: Along { t0: 0.1, t1: 0.9 }, mirror: Bilateral, ik: None, extremity: None,
                children: [
                    SegmentSpec {
                        key: "shin", role: Limb, length_m: 0.035,
                        profile: [(0.0, 0.005, 0.005), (1.0, 0.003, 0.003)],
                        attach: Attach { t: 1.0, offset_m: [0.0; 3], splay_deg: 0.0, bend_deg: 0.0 },
                        count: 1, spread: None, mirror: None, ik: None, extremity: None,
                        children: [
                            SegmentSpec {
                                key: "foot", role: Limb, length_m: 0.03,
                                profile: [(0.0, 0.003, 0.003), (1.0, 0.002, 0.002)],
                                attach: Attach { t: 1.0, offset_m: [0.0; 3], splay_deg: 0.0, bend_deg: 90.0 },
                                count: 1, spread: None, mirror: None, ik: Foot,
                                extremity: Tip { radius_m: 0.0009 }, children: [],
                            },
                        ],
                    },
                ],
            },
        ],
    },
}
```

The leg spec has `count = 3` with `Mirror::Bilateral`, so there are six leg roots with ordinals 0..2 on each
side. The mirror rule of `01` §3.2 gives the left side its negated splay. The splay is zero here, so the
legs stay in the sagittal plane; an author who wants outward legs sets a splay.

The mandible offset is `[0, -0.005, 0.004]`: its right copy has `z > 0` (`01` rule R-MIR), so the two
mandibles are at distinct rest positions. The `z = 0` offset of the earlier draft is rejected by R-MIR.
Every profile here is explicit (R-PROF), and the foot's Tip extremity is the valid `Foot`/`Tip` pairing of
`03` §7.1.

Dimensions are small to show the pixel-scale checks of `08` §4 at small `ppm`. The example is not a
reference scenario.

---

## 4. Worked body plan 2: radial tentacles

A mantle-like trunk with five tentacles spread radially around the trunk's +X axis. Each tentacle is a chain
of six `Limb` links: the first is the spec itself and five further nested specs follow it. The leaf of each
tentacle has `IkRole::Tip`, so each is a six-link IK chain with a pole target at joint `floor(6/2) = 3`
(`03` §7.4).

Rejected form: eight tentacles of eight links each give 64 link copies. That is above the 48 appendage
limit, so S0 fails with `err:grm.plan_too_many_appendages`. The rejected form is the negative fixture
of `10`.

Accepted values:

```text
root_pitch 0
trunk:     Trunk, length_m 0.30, count 1, profile [(0,0.03,0.03),(0.5,0.04,0.04),(1,0.03,0.03)]
tentacle:  Limb (link 1), length_m 0.12, count 5, spread Radial { sweep_deg 288 }, mirror None,
           attach t 1.0 on the trunk, offset [0, 0, 0], bend -90, splay 0,
           profile [(0.0, 0.020, 0.020), (1.0, 0.008, 0.008)], ik None
  children (nested chain, links 2 to 6, each count 1, mirror None, attach t 1.0, offset 0, splay 0):
    link 2: Limb, length_m 0.11, bend 0,  profile [(0,0.017,0.017),(1,0.0075,0.0075)], ik None
    link 3: Limb, length_m 0.10, bend 0,  profile [(0,0.015,0.015),(1,0.0070,0.0070)], ik None
    link 4: Limb, length_m 0.09, bend 0,  profile [(0,0.013,0.013),(1,0.0065,0.0065)], ik None
    link 5: Limb, length_m 0.08, bend 0,  profile [(0,0.011,0.011),(1,0.0060,0.0060)], ik None
    link 6: Limb, length_m 0.07, bend 0,  profile [(0,0.009,0.009),(1,0.0050,0.0050)], ik Tip,
            extremity Tip { radius_m 0.0045 }
```

The first link has `bend -90`: its rest direction is `(0, -1, 0)` in the trunk frame, which is a vector
perpendicular to the trunk axis. A splay about the trunk's +X axis then rotates that vector around the trunk
axis, so the five tentacles fan out, as tentacle `i` is at splay `288 · i / 5` degrees (`01` REQ-GRM-012).
A bend of 180 would point every tentacle along the trunk axis and would not spread them, so 180 is not used.

Expanded: 1 trunk and 5 tentacles of six links, 31 copies in total, with 30 appendage copies, under the limit
of 48. Each tentacle is an IK chain of six links (`03` §7.1: `2 <= 6 <= 8`).

---

## 5. Worked body plan 3: segmented body with paired legs

A segmented body in which each spine segment carries one pair of legs. Each spine segment is a `Spine` spec
nested under the previous one; each segment has one bilateral `Limb` child. Depth: the trunk is depth 0, the
`k`-th segment is depth `k`, and the legs of segment `k` are depth `k + 1`. A leg is mirrored, so its key
carries a side element, and the key limit of `01` §2.1 (12 elements including the side) gives the binding
bound. The trunk key has one element and each spine adds one, so spine `k` has `k + 1` elements, and the
leg of spine `k` has `k + 2` local keys plus the side, which is `k + 3` elements. The limit 12 gives
`k <= 9`. So the body holds at most 9 segments; the legs of segment 9 have depth 10 and 12 elements.

Accepted values: 9 segments, each segment with one bilateral leg pair.

```text
root_pitch 0
trunk:     Trunk, length_m 0.05, count 1, profile [(0,0.02,0.02),(1,0.02,0.02)]
  child:   Spine (segment 1), length_m 0.05, count 1, attach t 1.0, offset 0, bend 0
    child: Spine (segment 2) ... nested through segment 9 (each with the same values),
      each segment has one child:
        leg: Limb, length_m 0.04, count 1, Mirror Bilateral, attach t 0.5,
             offset [0, -0.01, 0.015], bend -90, splay 0, ik None, extremity none
```

Legs: 9 segments with 2 legs each, 18 legs, all of them single-link Limb copies with no IK role. They are
forward-kinematics chains (`03` §7.1) and count as 18 appendage copies, under the limit of 48. The
deepest leg is depth 10 and has 12 key elements, which is allowed. A tenth segment puts its legs at depth
11 with 12 local keys and a side, 13 key elements; that fails S0 with `err:grm.plan_key_syntax`, and it is
the negative fixture `neg-spine-10` of `10` §2. The depth-12 case of rule 4 in §2 is a separate fixture.

---

## 6. Requirements

### REQ-GRM-110 — Fictional plans use the family pipeline
- **Statement:** A `PlanSource::Fictional` plan shall be expanded, articulated, surfaced and validated by exactly the stages and rules that family plans use, with no fictional-only code path.
- **Priority:** must

#### AC-GRM-110.1 — Identical artifacts for an equal body plan
- **Criterion:** A family-generated body plan and a fictional plan carrying the same `BodyPlan` value, with the same seed, ART inputs and surface plan, produce byte-identical `CreatureArtifacts` (`01` REQ-GRM-001). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default"], R =>
        grm.artifacts(grm.fixture(R))
        == grm.artifacts(GrammarInput(CreaturePlan(header(plan(grm.fixture(R))), common(plan(grm.fixture(R))), Fictional(grm.body_plan_of(plan(grm.fixture(R)))), surface(plan(grm.fixture(R)))),
                                      seed(grm.fixture(R)), art(grm.fixture(R)))))).
evidence := concrete.
```

### REQ-GRM-111 — Arbitrary limb counts
- **Statement:** Fictional plans shall accept any appendage count from 0 to 48 and reject 49 with `err:grm.plan_too_many_appendages` (`01` REQ-GRM-011).
- **Priority:** must

#### AC-GRM-111.1 — Appendage boundary
- **Criterion:** A plan with 48 appendage copies passes S0 and a plan with 49 fails with `err:grm.plan_too_many_appendages`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(grm.s0_diagnostics(grm.fictional_plan_with_appendages(48)), D => variant_name(severity(D)) \== "Error")
        and array.any(grm.s0_diagnostics(plan(grm.fixture("neg-appendages-49"))), D => grm.code_name(D) == "PlanTooManyAppendages")).
evidence := concrete.
```

### REQ-GRM-112 — Worked fictional plans pass with stated counts
- **Statement:** The worked plans of §3, §4 and §5 shall pass S0 with zero errors and expand to the counts stated in them.
- **Priority:** must

#### AC-GRM-112.1 — Counts of the worked plans
- **Criterion:** The hexapod expands to 22 copies with 20 appendage copies; the radial-tentacle plan to 31 copies with 30 appendage copies; the segmented plan to 9 spine segments and 18 legs with 18 appendage copies and maximum depth 10. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.len(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-hexapod"))))) == 22 and array.count(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-hexapod")))), S => grm.is_appendage_role(role(S))) == 20
        and array.len(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-tentacles"))))) == 31 and array.count(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-tentacles")))), S => grm.is_appendage_role(role(S))) == 30
        and array.count(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-segmented")))), S => variant_name(role(S)) == "Spine") == 9
        and array.count(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-segmented")))), S => variant_name(role(S)) == "Limb") == 18
        and array.count(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-segmented")))), S => grm.is_appendage_role(role(S))) == 18
        and array.all(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-segmented")))), S => depth(S) =< 10)
        and array.any(grm.expand(grm.body_plan_of(plan(grm.fixture("ref-fict-segmented")))), S => depth(S) == 10)).
evidence := concrete.
```

### REQ-GRM-113 — Rejected fictional plans fail with the stated code
- **Statement:** The rejected forms of §4 and §5 shall fail with the codes stated for them.
- **Priority:** must

#### AC-GRM-113.1 — Negative fixtures fail
- **Criterion:** Eight tentacles of eight links fail with `err:grm.plan_too_many_appendages`; a tenth spine segment fails with `err:grm.plan_key_syntax`; a copy at depth 12 fails with `err:grm.plan_depth_exceeded`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.any(grm.s0_diagnostics(plan(grm.fixture("neg-tentacles-8x8"))), D => grm.code_name(D) == "PlanTooManyAppendages")
        and array.any(grm.s0_diagnostics(plan(grm.fixture("neg-spine-10"))), D => grm.code_name(D) == "PlanKeySyntax")
        and array.any(grm.s0_diagnostics(plan(grm.fixture("neg-depth-12"))), D => grm.code_name(D) == "PlanDepthExceeded")).
evidence := concrete.
```

### REQ-GRM-114 — Fictional IK limited by chain rules
- **Statement:** Fictional IK chains shall follow `03` §7.1 (length 2 to 8, role placement) and the pole target rule of `03` §7.4.
- **Priority:** must

#### AC-GRM-114.1 — Tentacle chains
- **Criterion:** Each tentacle of the §4 plan is an IK chain of six links, with a pole target at joint 3 and a Tip target at the leaf tail, within `1e-12` m. Approximate, tolerance 1e-12 m.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(array.count(joints(articulation(grm.artifacts(grm.fixture("ref-fict-tentacles")))), X => variant_name(limb(X)) \== "None") == 5
        and array.count(segments(grm.artifacts(grm.fixture("ref-fict-tentacles"))), S => variant_name(ik(S)) == "Tip") == 5
        and array.all(array.map(I =>
              variant_name(limb(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fict-tentacles")))), I))) == "None"
              or (limb(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fict-tentacles")))), I)) == Some(L) and links(L) == 6
                  and pole(L) == Some(Q)
                  and v3.distance(position(Q), grm.pole_position(grm.chain_joints(joints(articulation(grm.artifacts(grm.fixture("ref-fict-tentacles")))), I))) =< 1.0e-12), array.range(0, array.len(joints(articulation(grm.artifacts(grm.fixture("ref-fict-tentacles"))))))), B => B)).
evidence := concrete.
```

---

## 7. Invariants

### INV-GRM-011 — Fictional and family plans share the expansion
- **Statement:** For any `BodyPlan` value `B`, the expansion of `B` is the same whether `B` came from a family template or from `PlanSource::Fictional`.
- **Verification:** property

```formal
statement := all(I, grammar_input, all(J, grammar_input,
        holds(variant_name(source(plan(I))) == "Family" and variant_name(source(plan(J))) == "Fictional"
              and grm.body_plan_of(plan(I)) == grm.body_plan_of(plan(J))
              and common(plan(I)) == common(plan(J)) and seed(I) == seed(J))
        => holds(segments(grm.artifacts(I)) == segments(grm.artifacts(J))))).
evidence := universal.
```

---

## 8. Terms

- **Appendage copy** (`term:appendage-copy`): An expanded copy whose role is one of `Limb`, `Wing`, `Antenna`, `Mandible`, `Fin`, `Tail`, `Ear`, `Horn`, `Crest` or `Accessory`, counted against the limit of 48 (`08` §3).

## 9. Decisions

- Fictional anatomies use the family pipeline with no second path (ADR-0285).
