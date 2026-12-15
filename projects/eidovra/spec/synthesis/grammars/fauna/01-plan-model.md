# 01 — Plan model and the general body-plan grammar

Owner: GRM. Area code `GRM`, identifier range numbers 001 to 499. This file defines the
typed parameter values (plans), the general body-plan grammar that every family instantiates, the
semantic key rules and the expansion of a plan into segment copies. Pipeline stages are in
`02-pipeline.md`; articulation in `03-articulation.md`; surface in `04-surface.md`; family templates
in `05`–`07`; validation, pixel scale and limits in `08`; verification in `10`.

Conventions used throughout this file:

- All lengths are metres (`f64`, contracts.md §7.1). Field names carry the suffix `_m`.
- All angles in plan fields are degrees (`f64`) because they are authored. Every stage converts
  them to radians with `eidovra-math` before use (contracts.md §10.3).
- Creature space is node-local space (contracts.md §7.2) with the creature's canonical rest
  orientation: **forward = +X, up = +Y, creature right = +Z**. A creature viewed by the side
  camera therefore shows its right flank; its left flank is the copies with z < 0.
- Every fixed numeric limit in this file is restated in `08-pixel-scale-validation.md` §3.

---

## 1. Plan types

### type:CreaturePlan
- **Owner:** GRM

```rust
pub struct CreaturePlan {
    pub header: GrmPlanHeader,        // common.md §1: kind = GrmKind::Fauna, grammar_version = GRM_GRAMMAR_VERSION (ADR-0297)
    pub common: CommonParams,
    pub source: PlanSource,
    pub surface: SurfacePlan,
}
```

`CreaturePlan` is the only value a grammar instance holds as its plan. Its header is the common header of
`../common.md` §1 (ADR-0297). A header whose `grammar_version` is not `GRM_GRAMMAR_VERSION` fails with
`err:grm.unknown_grammar_version` before any other field is read. SYN stores it as a record
value of its generator instance (`_interfaces.md`, Consumes SYN). It contains no seed, no colour
and no pixel size: those are pipeline inputs (`GrammarInput`, §1.9), so derived ids and stage
hashes do not depend on them (`02-pipeline.md` §3).

### type:PlanSource
- **Owner:** GRM

```rust
pub enum PlanSource {
    Family(FamilyParams),             // expanded by the family template (05–07, §2.3 below)
    Fictional(BodyPlan),              // authored body plan, used as given (07)
}
```

### type:FamilyParams
- **Owner:** GRM

```rust
pub enum FamilyParams {
    Humanoid(HumanoidParams),         // 05 §1
    Quadruped(QuadrupedParams),       // 05 §2
    Biped(BipedParams),               // 05 §3
    Bird(BirdParams),                 // 06 §1
    Fish(FishParams),                 // 06 §2
    Insect(InsectParams),             // 06 §3
    Reptile(ReptileParams),           // 06 §4
}
```

The family kind of a plan is the variant of `FamilyParams` (or `Fictional`). The template
expansion of §2.3 is a pure function `FamilyParams -> BodyPlan`.

### type:CommonParams
- **Owner:** GRM

```rust
pub struct CommonParams {
    pub symmetry: Symmetry,           // Bilateral | None
    pub scale_jitter: f64,            // [0.0, 0.15]; default 0.02; §5.4
    pub asymmetry: f64,               // [0.0, 0.20]; default 0.0; applied to BodySide::Left copies only, §5.4
    pub joint_blend_m: f64,           // [0.002, 0.05]; default 0.02; skin blend half-width, 03 §4
}
```

### type:Symmetry
- **Owner:** GRM

```rust
pub enum Symmetry { Bilateral, None }
```

### 1.1 Body plan

### type:BodyPlan
- **Owner:** GRM

```rust
pub struct BodyPlan {
    pub root: SegmentSpec,            // the trunk; its subtree is the whole body
    pub root_pitch: f64,              // radians, [0.0, pi/2], canonical per `editor/non-destructive/fx-transform.md` section 3 rule 2 (ANGLE_STEP); 0 = horizontal body axis, pi/2 = upright (§3.1)
}
```

`root_pitch` rotates the trunk about the creature's +Z (right) axis at rest. Horizontal families
(quadruped, bird, fish, insect, reptile) use 0. Upright families (humanoid, biped) use pi/2 (90 degrees), so the
trunk's bone +X points along world +Y. Creature forward (world +X, the face direction) is the same
for every family; the dorsal side of the trunk (trunk-local +Y) is world +Y for horizontal bodies and
world -X for upright bodies at pitch pi/2.

### type:SegmentSpec
- **Owner:** GRM

```rust
pub struct SegmentSpec {
    pub key: SegmentKey,              // local key, 02 §2 of this file (§2.1)
    pub role: SegmentRole,
    pub length_m: f64,                // [0.002, 4.0]; bone length along local +X at rest
    pub profile: Vec<ProfileStation>, // 2..=8 stations; t strictly increasing from 0.0 to 1.0
    pub attach: Attach,               // ignored for the root (§3.1)
    pub count: u8,                    // [1, 32] copies, ordinals 0..count-1
    pub spread: Spread,               // placement of copies; Spread::None requires count = 1
    pub mirror: Mirror,               // Bilateral creates the .right and .left copies
    pub ik: IkRole,                   // only on the leaf of a Limb chain (03 §7)
    pub extremity: Option<Extremity>, // distal geometry at the segment tail (04 §5)
    pub children: Vec<SegmentSpec>,   // processed in key order (§4.1); plan order is not significant
}
```

### type:Attach
- **Owner:** GRM

```rust
pub struct Attach {
    pub t: f64,                       // [0.0, 1.0] position along the parent's length
    pub offset_m: [f64; 3],           // extra offset in parent-local metres (x, y, z), right-side values
    pub splay_deg: f64,               // [-180, 180] rotation about the parent's +X axis
    pub bend_deg: f64,                // [-180, 180] rest bend in the parent's XY (sagittal) plane
}
```

### type:ProfileStation
- **Owner:** GRM

```rust
pub struct ProfileStation {
    pub t: f64,                       // [0.0, 1.0] along the segment
    pub ry_m: f64,                    // [0.0005, 1.0] radius along local +Y
    pub rz_m: f64,                    // [0.0005, 1.0] radius along local +Z
}
```

### type:Spread
- **Owner:** GRM

```rust
pub enum Spread {
    None,
    Along { t0: f64, t1: f64 },       // copy i attached at t0 + (t1 - t0) * i / (count - 1); count 1 gives t0
    Radial { sweep_deg: f64 },        // copy i has splay + sweep_deg * i / count; sweep_deg in (0, 360]
}
```

### type:Mirror
- **Owner:** GRM

```rust
pub enum Mirror { None, Bilateral }
```

### type:IkRole
- **Owner:** GRM

```rust
pub enum IkRole { None, Foot, Hand, Tip }   // applied to the leaf of a chain; Foot and Hand name the end effector
```

### type:SegmentRole
- **Owner:** GRM

```rust
pub enum SegmentRole {
    Trunk, Spine, Neck, Head, Tail, Limb, Wing, Antenna, Mandible, Fin,
    Ear, Crest, Horn, Abdomen, Thorax, Accessory,
}
```

Role effects (fixed):

| Role | Class | Effect |
|---|---|---|
| `Trunk` | body | Root only (REQ-GRM-017) |
| `Spine`, `Abdomen`, `Thorax`, `Neck`, `Tail`, `Head`, `Ear`, `Crest`, `Horn`, `Accessory` | body or attachment | No IK; any parent |
| `Limb`, `Wing`, `Antenna` | chain | Chain link rules (INV-GRM-001); `Limb` leaves may carry `IkRole` |
| `Mandible`, `Fin` | single-bone appendage | One bone with a flex limit; no chain links below it (a `Mandible` with a chain-class child is `err:grm.plan_chain_branching`) |

The chain class is exactly `{Limb, Wing, Antenna}` everywhere in this area (`03` §7.1, INV-GRM-001).
`Mandible` is not in it. A copy of the chain class has at most one chain-class child; a second
chain-class child of one copy fails S0 with `err:grm.plan_chain_branching` (`08` §2). A `Wing` or
`Antenna` chain never has an IK chain in this version. Wing motion comes from RIG's procedural
locomotion or from ANI clips (`_interfaces.md`).

### type:SegmentKey
- **Owner:** GRM

```rust
pub struct SegmentKey(pub SmolStr);   // regex [a-z][a-z0-9_]{0,31}, excluding the words left and right
```

### 1.2 Extremities

### type:Extremity
- **Owner:** GRM

```rust
pub enum Extremity {
    Paw { toes: u8, toe_len_m: f64, toe_radius_m: f64, claw_len_m: f64, pad_radius_m: f64 },
    Hoof { radius_m: f64, height_m: f64 },
    Hand { fingers: u8, finger_len_m: f64, finger_radius_m: f64 },
    Tarsus { claws: u8, claw_len_m: f64 },
    Beak { len_m: f64, depth_m: f64 },
    Fan { feathers: u8, span_deg: f64, feather_len_m: f64 },
    FinRays { rays: u8, ray_len_m: f64 },
    Tip { radius_m: f64 },
}
```

Ranges: `toes` 0..=5, `fingers` 0..=5, `claws` 0..=2, `feathers` 1..=32, `span_deg` (0, 180],
`rays` 3..=24. Lengths are in `[0.001, 1.0]` m and radii in `[0.0005, 0.5]` m. The geometry of each
variant is fixed in `04-surface.md` §5.

### 1.3 Surface plan

### type:SurfacePlan
- **Owner:** GRM

```rust
pub struct SurfacePlan {
    pub base_role: MaterialRole,              // default Base
    pub bindings: Vec<PatternBinding>,        // at most 32; evaluated in order; the first binding whose selector matches a copy governs that copy
    pub countershade: Option<f64>,            // [0.0, 2.0] metres; §04 §2.4, rest-height threshold for the Shadow role
    pub outline: bool,                        // true: the rim cells (first and last ring) of every Body part take MaterialRole::Outline (04 §2.5)
}
```

### type:PatternBinding
- **Owner:** GRM

```rust
pub struct PatternBinding {
    pub selector: RegionSelector,
    pub pattern: SmolStr,                     // the `name` of a Pattern in GrmArtInputs.patterns (§1.4); resolved in S0
    pub feature_role: MaterialRole,           // role of cells whose pattern sample equals the pattern polarity (04 §2.3)
}
```

Name resolution (rule R-PAT). S0 looks up `pattern` in `GrmArtInputs.patterns` by exact, case-sensitive
name. A name that matches no entry, or that matches two entries (ART names are unique by its
validation), fails with `err:grm.plan_pattern_binding_invalid` (08 §2) with the binding index as
`measured`. S0 also asks ART to check the bound pattern's period against `min_pattern_period_px` at
the plan's `pixels_per_metre` (ART `materials-patterns.md`); a failing period is the same code, with
the period in pixels as `measured` and the bound as `limit`. The check runs in S0 only, because `ppm`
is a grammar input; ART's own check at pattern creation remains and applies at zoom 1.

GRM never defines pattern kinds of its own. Stripes, spots, scales and bark are ART's `PatternKind`
variants. Feathers are ART `Scales` patterns bound to wing and tail regions (06 §1).

### type:RegionSelector
- **Owner:** GRM

```rust
pub enum RegionSelector {
    All,
    Roles(Vec<SegmentRole>),                  // at most 16 entries
    KeyPrefix(SmolStr),                       // matches a semantic key whose leading elements equal this prefix
    Keys(Vec<SmolStr>),                       // exact semantic keys; at most 64 entries
}
```

### type:MaterialRole
- **Owner:** GRM

```rust
// ART maps each role to a ramp entry or palette index (ART ColorRamp). GRM never holds colours.
pub enum MaterialRole {
    Base, Shadow, Highlight, Accent, Outline, Eye, Claw, Mouth, Nose, Inner, Membrane,
}
```

### 1.4 Pipeline inputs

### type:GrammarInput
- **Owner:** GRM

```rust
pub struct GrammarInput {
    pub plan: CreaturePlan,
    pub seed: Seed,                           // contracts.md §12
    pub art: GrmArtInputs,
}
```

### type:GrmArtInputs
- **Owner:** GRM

```rust
pub struct GrmArtInputs {
    pub pixels_per_metre: f64,                // ART; default 16.0; must be > 0 and finite (contracts.md §7.1)
    pub zoom: f64,                            // [0.25, 8.0]; default 1.0; used by the readability check only
    pub patterns: Vec<Pattern>,               // ART; the project pattern library, copied by value; at most 256 entries
}
```

`GrmArtInputs` is GRM's input record, a projection of ART's `ArtDirection` (`rendering/art-direction/model.md`): `pixels_per_metre` is `ArtDirection.pixels_per_metre` and `patterns` is the pattern library of the art direction. ART owns every value and GRM owns only the shape of this record, which is not an ART type. Passing it by value keeps
the grammar free of ambient state (contracts.md §2.5). `patterns` is the only way a pattern enters a
plan: a `PatternBinding` names one entry of this list (§1.3).

---

## 2. Body-plan grammar

### 2.1 Semantic keys

Every generated part, bone, joint, socket, collider, region and IK entity carries a semantic key:
a dotted path of local segment keys. The semantic key is the `semantic_key` of the
`DerivationKey` (contracts.md §6.3) and the stable name of the part in the exported skeleton.

```text
local key       := [a-z][a-z0-9_]{0,31}                       not 'left' or 'right'; no "__"; not ending in "_"
semantic key    := local key ( '.' local key ){0,11}          see the element rule below; at most 64 bytes (ADR-0299)
side element    := 'left' | 'right'                            emitted only by Mirror::Bilateral
```

Keys are ASCII. A semantic key has no uppercase letters, no whitespace and no leading or trailing
dot. A plan segment may not be named `left` or `right` (`err:grm.plan_key_syntax`).

**Grammar of the type (ADR-0299).** The semantic key is the `SemanticKey` type that SYN owns (ruling R3.4), and
its grammar is the one of `data-model/identity.md` §3.2: 1 to 64 bytes, a first character in `[a-z0-9]`, then
`[a-z0-9._-]`. A fauna semantic key is valid only when it satisfies that grammar and the rules of this section.
GRM does not define the type. It builds values through SYN's constructor, and a key that the constructor rejects,
or that exceeds 64 bytes, fails with `err:grm.plan_key_syntax`, with the byte length as `measured` and 64 as `limit`.

**Element rule (side counts).** The side element is an element of the semantic key (§2.2). A
semantic key has at most 12 elements **including** the side element of a mirrored copy, and at most
64 bytes (ADR-0299). A mirrored copy at depth `d` has `d + 1` local keys plus one side element, so a mirrored
copy is valid only for `d <= 10`; a non-mirrored copy is valid for `d <= 11`. The `"__"` and
trailing-underscore rules keep the mapping to RIG bone names injective (`03` §2.1).

### 2.2 Construction

For a copy `c` made from spec `s` under parent copy `P`:

```text
key(c) = s.key                                  if c is the root
key(c) = key(P) + "." + s.key                   a non-mirrored copy
key(c) = key(P) + "." + s.key + "." + side      a copy made by Mirror::Bilateral
```

A child of a mirrored copy inherits the side through `key(P)`. The lower leg of the right front
leg of a quadruped is therefore `trunk.leg_front.right.lower` when the trunk key is `trunk`.

The semantic key is a property of the spec, not of the copy: every copy of a spec under every parent
copy has the same key. Two copies of one artifact set can therefore share a key and an ordinal (§2.5).
Nothing in an artifact set is keyed by the semantic key alone: copies are told apart by their copy identity
(§2.5), and names and sort orders use the expansion index of §3.5 (`02` §5.1, `04` §6).

### 2.3 Stability rules

- **S-KEY-1.** A copy's key depends only on the plan's keys, its mirror flags and its ancestors.
  It does not depend on lengths, radii, angles, the seed or the ART inputs.
- **S-KEY-2.** Adding a sibling with a new key leaves every existing key unchanged.
- **S-KEY-3.** Changing `count` from `a` to `b` keeps the keys of ordinals `0..min(a,b)-1`. A
  decrease removes the copies with the highest ordinals; an increase adds them.
- **S-KEY-4.** Renaming a key is a structural change and produces new derived ids (ADR-0007
  consequence). The grammar never renames automatically.

### 2.4 Template instantiation

Family templates are pure functions from `FamilyParams` to a `BodyPlan`. A template reads only its
parameters and the constants of its file, and produces the segment tree with fixed keys. Template
keys are the keys listed in `05`–`07`; a template never produces keys that are not listed there.

### 2.5 Copy identity

Two copies can have the same semantic key: a spec with `count > 1` under two parent copies yields
copies with equal keys. The **copy identity** that makes every copy unique is the triple

```text
copy identity(c) = ( ancestor path(c), key(c), ordinal(c) )
ancestor path(c) = [ (key(A), ordinal(A)) for each ancestor A of c from the root down to its parent ]
```

`ordinal(c)` is the index of `c` among the copies made from the same spec, under the same parent copy
and on the same side (§3.5). It is a sibling index, as `contracts.md` §6.3 defines it. The ancestor
path makes the identity unique: by induction, two copies with equal keys and equal ordinals have
different parent copies, and so different paths. The derived id of a copy takes the ancestor path as
the node path (`02` §5), so no two copies of an artifact set share a `DerivationKey`
(`err:grm.semantic_key_collision` is the internal check of `08` §2 that proves this at S11).

---

## 3. Expansion

Stage S1 (`02-pipeline.md` §4.2) turns the nested `BodyPlan` into a flat list of
`ExpandedSegment` records. This section fixes the rules and the record.

### 3.1 Rest transform of a copy

Let the parent copy have rest transform `T_P` and length `L_P`. Let the child copy have attach
values `(t, o, splay, bend)` after the mirror rule of §3.2. Then

```text
attach point  a = (t * L_P, 0, 0) + o                       parent-local metres
rotation      R = Rot_X(splay) * Rot_Z(bend)                 child relative to the parent frame
T_child       = T_P * Translate(a) * R
```

`Rot_X` and `Rot_Z` are right-handed rotations by the given angle in radians, built from
`eidovra-math` `sin` and `cos`. The child's local +X axis points along its bone. With `splay = 0`
and `bend = 0` the child continues the parent's +X direction, which is forward.

**Downward legs.** A leg that hangs from a horizontal trunk has `bend = -90` degrees:
`Rot_Z(-90 degrees)` maps +X to -Y. The lower leg has `bend = 0` relative to the upper leg, so the
chain stays straight.

### 3.2 Mirror rule

A `Mirror::Bilateral` spec creates a `BodySide::Right` copy and a `BodySide::Left` copy. For the left copy:

```text
o.z    := -o.z           the copy lies on the left flank (z < 0)
splay  := -splay         the lateral swing is mirrored
bend   :=  bend          the sagittal bend is unchanged
t, o.x, o.y unchanged
```

The right copy uses the plan values unchanged. Mirror pairs share length, profile and extremity,
except for the asymmetry factor of §5.4.

**Right-side offset rule (R-MIR).** For every `Mirror::Bilateral` spec the right-side attach offset
must satisfy `offset_m[2] > 0`. A value `<= 0` fails S0 with `err:grm.plan_mirror_degenerate`
(`08` §2), with the key as detail. Because the left copy has `o.z = -o.z` (and `o.z` is not zero),
the two copies then have different attach points, so their rest transforms differ for every value
of `splay` and `bend`.

**Side of a copy.** A copy made by `Mirror::Bilateral` has the side of its spec. A non-mirrored copy
has the side of its nearest mirrored ancestor-or-self, and `BodySide::None` when it has none. Asymmetry
(§5.4) applies to every copy whose side is `Left`, including the descendants of a left copy.

### 3.3 Chain connectivity

A **chain class** is the role set `{Limb, Wing, Antenna}`. A copy whose role is in the chain class
and whose parent's role is in the same chain class is a **chain link**. The other copies of the
chain class are **chain roots**; their attach is free.

INV-GRM-001 (§7) requires that every chain link attaches at its parent's tip, so the child joint
coincides with the parent's distal end. This is enforced by stage S0 (`err:grm.plan_chain_detached`
when a chain link has `t != 1.0` or a nonzero offset).

### 3.4 Expansion record

### type:ExpandedSegment
- **Owner:** GRM

```rust
pub struct ExpandedSegment {
    pub key: SemanticKey,                 // SYN's type (R3.4); grammar of §2.1, at most 64 bytes
    pub ordinal: u32,                     // §3.5
    pub parent: Option<u32>,              // index in the expanded list; parents precede children
    pub depth: u8,                        // root = 0; at most 11
    pub role: SegmentRole,
    pub side: BodySide,
    pub length_m: f64,                    // after jitter and asymmetry (§5.4)
    pub profile: Vec<ProfileStation>,     // jittered radii, same stations as the spec
    pub attach_t: f64,                    // after Spread::Along
    pub attach_offset_m: [f64; 3],        // after the mirror rule
    pub splay_rad: f64,                   // after Spread::Radial and the mirror rule
    pub bend_rad: f64,
    pub extremity: Option<Extremity>,
    pub ik: IkRole,
    pub chain_root: u32,                  // expanded index of the first copy of its chain, or its own index
}
```

`SemanticKey` is not defined in this file. It is owned by SYN (ruling R3.4) and is the type of
`data-model/identity.md` §3.2; GRM uses it under the rules of §2.1.

### type:BodySide
- **Owner:** GRM

```rust
// Renamed from Side (ruling R8). RIG's BoneSide (rigging/data-structures.md §2.2) is the bone's own side;
// 03 §2.1 maps this value to it.
pub enum BodySide { None, Right, Left }
```

### 3.5 Expansion algorithm

```text
EXPAND(root_spec, plan):
  out   := [ ROOT_COPY(root_spec) ]                  key = root.key, ordinal 0, parent none
  queue := [ (0, root_spec) ]                        (expanded index, spec)
  while queue not empty:                             breadth first: parents precede children
      (pidx, pspec) := pop_front(queue)
      for child in sort_by_bytes(pspec.children, key):          §4.1
          sides := (child.mirror == Bilateral) ? [Right, Left] : [None]
          for side in sides:
              for i in 0 .. child.count:                         ordinal i
                  copy := MAKE_COPY(child, side, i, out[pidx])   keys, attach, mirror, jitter (§5.4)
                  out.push(copy)
                  queue.push((out.len() - 1, child))
  return out
```

`ordinal` counts copies that share the same semantic key under the same parent copy. Because the
side is part of the key, the count restarts for each side, so both sides start at 0. Two copies under two different
parent copies may therefore have equal `(key, ordinal)` pairs; they are distinct copies because their ancestor paths
differ (§2.5, INV-GRM-003). The adopted rule is the copy identity of §2.5, which puts the parent copies' ordinals
into the derived-id node path (`02` §5) and so keeps every derived `DerivationKey` unique.

Complexity: O(N) in the number of expanded copies, with one key allocation per copy.

---

## 4. Canonical structure

### 4.1 Child order

Children of every node are processed in ascending byte order of their local `SegmentKey`. Two
children of the same parent with the same key are invalid (`err:grm.plan_duplicate_key`). The
expansion order is therefore a function of the structure alone.

### 4.2 Canonical encoding

`CreaturePlan` and every type in §1 are serialized with serde and postcard, using ordered sequences
only (contracts.md §15, ADR-0006). Two plans that differ only in the order of `children` have
different plan encodings but identical expanded structure. Stage hashes are computed from the
expanded structure (`02-pipeline.md` §3), and the plan hash and the S1 input hash encode the `BodyPlan` with its `children` in the order of §4.1, so the artifacts are identical and nothing regenerates
(REQ-GRM-021).

---

## 5. Numerics and random draws

### 5.1 Validation of numbers

Every numeric plan field is validated against its range in §1 and `08` §2. NaN and infinity are
rejected (`err:grm.nonfinite_value`, contracts.md §10.4).

### 5.2 Degrees to radians

`rad = deg * 3.141592653589793 / 180.0`, computed as one multiplication and one division (both
correctly rounded, contracts.md §10.2). No `to_radians` method from `std` is used.

### 5.3 Stream keys

All randomness is drawn from seeds derived from `GrammarInput.seed` (contracts.md §12). The stream of
a copy is keyed by its **pair key**: its semantic key with every side element removed.

```text
pair_key(c)  = key(c) with every element equal to "left" or "right" removed
copy_seed(c) = input.seed.derive("grm.copy." + pair_key(c))
draw(k)      = draw_unit_f64(copy_seed(c), ordinal(c) * 16 + k)        k in 0..16
```

The ordinal is folded into the draw index, so copies of one key draw disjoint values. Stages that
need further streams derive from `copy_seed` with a stage name, for example
`copy_seed.derive("grm.spots")`. A right copy and its left partner have the same pair key and the same
ordinal, so they draw the same values for every index `k` in `{0, 1}` (rule R-JIT, AC-GRM-004.3).

### 5.4 Length and radius jitter; asymmetry

With `u_k = 2 * draw_unit_f64(copy_seed, ordinal * 16 + k) - 1` in `[-1, 1)`:

| Draw index `k` | Applies to | Use |
|---|---|---|
| 0 | every copy | `length_m *= 1 + scale_jitter * u_0` |
| 1 | every copy | every `ry_m` and `rz_m` is multiplied by `1 + scale_jitter * u_1` |
| 2 | `BodySide::Left` copies only | `length_m *= 1 + asymmetry * u_2` |
| 3 | `BodySide::Left` copies only | every radius is multiplied by `1 + asymmetry * u_3` |

`BodySide::Right` and `BodySide::None` copies have asymmetry factor 1. Jitter is applied after the mirror
rule and before geometry.

**Rule R-JIT.** `u_0` and `u_1` come from the pair key (above), so a right copy and its left partner
receive equal `length_m` and equal radii whenever `asymmetry = 0`, for every `scale_jitter`. Only
`u_2` and `u_3` differ between sides, and they are used only when `asymmetry > 0`.

**Clamping.** Every computed radius and length is clamped to its range of §1 and `08` §2 (lower bound
`0.0005` m for radii, `0.002` m for lengths) before it is stored. The clamp is the only operation
that can change a value outside the jitter formula, and it is part of the stage hash input (`02` §3.1).

---

## 6. Requirements

### REQ-GRM-001 — One general body-plan grammar for all families and fictional anatomy
- **Statement:** Every family template and every fictional plan shall expand into the same `BodyPlan` and `ExpandedSegment` machinery of §1 and §3 and shall use the pipeline of `02-pipeline.md`. No family may have its own geometry, skeleton or pattern code path.
- **Priority:** must

#### AC-GRM-001.1 — Family templates produce valid body plans
- **Criterion:** For each family template (humanoid, quadruped, biped, bird, fish, insect, reptile) at its default parameters, the template output passes stage S0 with zero errors. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default"], R => grm.s0_diagnostics(plan(grm.fixture(R))) == [])).
evidence := concrete.
```

#### AC-GRM-001.2 — Equal body plans give equal artifacts
- **Criterion:** A family-generated `BodyPlan` and a `PlanSource::Fictional` plan holding the same `BodyPlan` value produce byte-identical `CreatureArtifacts` (`02` §1) for the same seed, ART inputs and surface plan. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default"], R =>
        grm.encode(grm.run(grm.fixture(R)))
        == grm.encode(grm.run(GrammarInput(grm.fictional_of(plan(grm.fixture(R))), seed(grm.fixture(R)), art(grm.fixture(R))))))).
evidence := concrete.
```

### REQ-GRM-002 — Canonical serializable plan types
- **Statement:** Every type of §1 shall have a canonical serialization (serde and postcard, with the common header of `../common.md` §1 first) such that decode(encode(p)) == p and encode(decode(b)) == b for every byte string produced by encode.
- **Priority:** must

#### AC-GRM-002.1 — Round trip is the identity
- **Criterion:** For 10 000 valid `CreaturePlan` values drawn by `random_plan` (`10` §3, valid draws only: family draws that passed the rejection rule and fictional draws under its constraints) with a fixed seed sequence, decode(encode(p)) equals p and re-encoding yields identical bytes. Exact.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(10000, random_plan, seeds(1, 10000))].
forward := grm.encode.
backward := grm.decode.
samples := 10000.
expect := [grm.decode(grm.encode(plan)) == Ok(plan), grm.encode(grm.decode(grm.encode(plan))) ==  grm.encode(plan)].
```

#### AC-GRM-002.2 — Header is checked first
- **Criterion:** A byte string whose header carries a `grammar_version` other than `GRM_GRAMMAR_VERSION` is rejected with `err:grm.unknown_grammar_version` before any other field is read. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, array(u8),
        holds(grm.header_grammar_version(B) \== grm.grammar_version)
        => holds(grm.decode(B) == Err("grm.unknown_grammar_version"))).
evidence := universal.
```

### REQ-GRM-003 — Units in field names and conversions
- **Statement:** Every length field is in metres and every angle field is in degrees. Every conversion to radians happens in the one function of §5.2.
- **Priority:** must

#### AC-GRM-003.1 — Field naming
- **Criterion:** Every `f64` field of the types in §1 has a name that ends in `_m`, `_deg`, `_rad`, or is one of `t`, `t0`, `t1`, `zoom`, `scale_jitter`, `asymmetry`, `pixels_per_metre`, `sweep_deg`, `ry_m`, `rz_m`. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(X, f64_field,
        holds(array.any(["_m", "_deg", "_rad"], S => str.ends_with(field_name(X), S))
              or array.any(["t", "t0", "t1", "zoom", "scale_jitter", "asymmetry", "pixels_per_metre", "sweep_deg", "ry_m", "rz_m"], N => field_name(X) == N))).
evidence := static("a scan of every f64 field of the types of section 1 of 01-plan-model.md").
```

#### AC-GRM-003.2 — Conversion constants
- **Criterion:** `deg_to_rad(180.0)` equals `3.141592653589793` and `deg_to_rad(90.0)` equals `1.5707963267948966`, both exactly. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.deg_to_rad(180.0) == 3.141592653589793 and grm.deg_to_rad(90.0) == 1.5707963267948966).
evidence := concrete.
```

### REQ-GRM-004 — Creature space convention
- **Statement:** The canonical rest orientation of every creature is forward +X, up +Y and creature right +Z, with the rest ground plane at Y = 0 after placement (`03` §3).
- **Priority:** must

#### AC-GRM-004.1 — Right copies on +Z, left copies on -Z
- **Criterion:** For every `Mirror::Bilateral` spec of every family default and every reference input of `10` §2, the attach z of the `BodySide::Right` copy is strictly greater than 0 and that of the `BodySide::Left` copy equals its negation, exactly. A spec with right-side `offset_m[2] <= 0` fails with `err:grm.plan_mirror_degenerate` for every parameter set (R-MIR). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-quad-patterned", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default", "ref-fict-hexapod", "ref-fict-tentacles", "ref-fict-segmented", "ref-quadruped-hoof"], R =>
        array.all(segments(grm.artifacts(grm.fixture(R))), X =>
            array.all(segments(grm.artifacts(grm.fixture(R))), Y =>
                ((grm.is_mirror_pair(X, Y) and parent(X) == parent(Y))
                 -> (array.get(attach_offset_m(X), 2) > 0.0
                     and array.get(attach_offset_m(Y), 2) == f64.neg(array.get(attach_offset_m(X), 2)))
                 ; true)))))
    & all(P, creature_plan,
        holds(array.any(grm.specs(grm.body_plan_of(P)), S => grm.variant(mirror(S)) == "Bilateral" and array.get(offset_m(attach(S)), 2) =< 0.0))
        => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_mirror_degenerate"))).
evidence := [concrete, universal].
```

#### AC-GRM-004.3 — Mirror pairs have equal jitter
- **Criterion:** For 500 valid plans drawn by `random_plan` (`10` §3) with `scale_jitter` in (0, 0.15] and `asymmetry = 0`, every `BodySide::Right` copy and its `BodySide::Left` partner have bit-identical `length_m` and bit-identical `ry_m`, `rz_m` at every profile station (rule R-JIT). Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, grammar_input,
        holds(0.0 < scale_jitter(common(plan(I))) and scale_jitter(common(plan(I))) =< 0.15 and asymmetry(common(plan(I))) == 0.0)
        => holds(array.all(segments(grm.artifacts(I)), X =>
                array.all(segments(grm.artifacts(I)), Y =>
                    (grm.is_mirror_pair(X, Y)
                     -> (length_m(X) == length_m(Y)
                         and array.map(profile(X), P => ry_m(P)) == array.map(profile(Y), P => ry_m(P))
                         and array.map(profile(X), P => rz_m(P)) == array.map(profile(Y), P => rz_m(P)))
                     ; true))))).
evidence := sampled(gen.RandomInputNoAsymmetry, 500).
```

#### AC-GRM-004.2 — Trunk axis follows root pitch
- **Criterion:** For every family template at default parameters, the trunk bone's tip minus its base equals `length_m` times the unit vector of the trunk axis within 1e-9 m per component, where the axis is world +X when `root_pitch` is 0 and world +Y when it is pi/2. Exact within stated tolerance.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default"], R =>
        (root_pitch(grm.body_plan_of(plan(grm.fixture(R)))) == 0.0
         -> v3.max_abs_component(v3.sub(v3.scale(direction(array.get(joints(articulation(grm.artifacts(grm.fixture(R)))), 0)), length(array.get(joints(articulation(grm.artifacts(grm.fixture(R)))), 0))),
                                        v3.scale(v3.make(1.0, 0.0, 0.0), length_m(array.get(segments(grm.artifacts(grm.fixture(R))), 0))))) =< 1.0e-9
         ; true)))
    & holds(array.all(["ref-humanoid-default", "ref-quadruped-default", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default"], R =>
        (root_pitch(grm.body_plan_of(plan(grm.fixture(R)))) == 1.5707963267948966
         -> v3.max_abs_component(v3.sub(v3.scale(direction(array.get(joints(articulation(grm.artifacts(grm.fixture(R)))), 0)), length(array.get(joints(articulation(grm.artifacts(grm.fixture(R)))), 0))),
                                        v3.scale(v3.make(0.0, 1.0, 0.0), length_m(array.get(segments(grm.artifacts(grm.fixture(R))), 0))))) =< 1.0e-9
         ; true))).
evidence := [concrete, concrete].
```

### REQ-GRM-005 — Rest transform formula
- **Statement:** The rest transform of every copy shall be computed by the formula of §3.1 and shall be the only rest transform used by later stages.
- **Priority:** must

#### AC-GRM-005.1 — Attach point position
- **Criterion:** For a copy with parent length `L_P` and attach values `t`, `o`, the computed attach point equals `(t * L_P + o_x, o_y, o_z)` within 1e-12 m in each component. Approximate, tolerance 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, attach_case,
        holds(v3.max_abs_component(v3.sub(grm.attach_point(parent_length_m(C), t(attach(C)), offset_m(attach(C))),
                                          v3.make(t(attach(C)) * parent_length_m(C) + array.get(offset_m(attach(C)), 0),
                                                  array.get(offset_m(attach(C)), 1),
                                                  array.get(offset_m(attach(C)), 2)))) =< 1.0e-12)).
evidence := universal.
```

#### AC-GRM-005.2 — Downward leg direction
- **Criterion:** A copy with `bend = -90` degrees and `splay = 0` under an untransformed parent has bone direction d with `|d.y + 1| ≤ 1e-12` and `|d.x| ≤ 1e-12`. Approximate, tolerance 1e-12.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(A, creature_artifacts,
        holds(array.all(segments(A), C =>
            ((bend_rad(C) == grm.deg_to_rad(-90.0) and splay_rad(C) == 0.0 and option.is_some(parent(C))
              and direction(array.get(joints(articulation(A)), option.value(parent(C)))) == v3.make(1.0, 0.0, 0.0) and roll(array.get(joints(articulation(A)), option.value(parent(C)))) == 0.0)
             -> (f64.abs(y(direction(array.get(joints(articulation(A)), array.index_of(segments(A), C)))) + 1.0) =< 1.0e-12 and f64.abs(x(direction(array.get(joints(articulation(A)), array.index_of(segments(A), C))))) =< 1.0e-12)
             ; true)))).
evidence := universal.
```

### REQ-GRM-006 — Expansion is independent of child order
- **Statement:** Permuting the `children` vector of any node shall not change the expanded segment list, its order, or any output of `02`.
- **Priority:** must

#### AC-GRM-006.1 — Permutation invariance
- **Criterion:** For 1 000 valid plans drawn by `random_plan` (`10` §3) with up to 8 children per node, each sampled permutation of each `children` vector (20 per plan) yields an identical `Vec<ExpandedSegment>` and identical `CreatureArtifacts`. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, permuted_input_case,
        holds(array.all(permuted(C), Q =>
                (segments(grm.artifacts(Q)) == segments(grm.artifacts(original(C)))
                 and grm.artifacts(Q) == grm.artifacts(original(C)))))).
evidence := sampled(gen.PermutedInputCase(20), 1000).
```

### REQ-GRM-007 — Copy counts
- **Statement:** A spec with `count = c` shall expand to `c` copies under each live parent copy when not mirrored, and to `2c` copies when mirrored.
- **Priority:** must

#### AC-GRM-007.1 — Count table
- **Criterion:** For every `count` in 1..=32 and mirror in {None, Bilateral}, under a parent with `P` copies, the number of expanded copies is `P × c` or `P × 2c`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, grammar_input,
        holds(grm.s0_diagnostics(plan(I)) == [])
        => holds(array.all(grm.specs(grm.body_plan_of(plan(I))), Q =>
                array.all(children(Q), C =>
                    (array.len(grm.copies_of(I, Q)) * 2 * count(C) =< limit.grm_fauna_max_copies
                     -> array.len(grm.copies_of(I, C))
                        == array.len(grm.copies_of(I, Q)) * (grm.variant(mirror(C)) == "Bilateral" -> 2 * count(C) ; count(C))
                     ; true))))).
evidence := universal.
```

### REQ-GRM-008 — Semantic key syntax and uniqueness
- **Statement:** Every semantic key shall match §2.1, be at most 64 bytes, and every copy of an artifact set shall have a unique copy identity `(ancestor path, key, ordinal)` (§2.5).
- **Priority:** must

#### AC-GRM-008.1 — Uniqueness
- **Criterion:** No two expanded copies in one artifact set share a copy identity, and no two share a `DerivationKey` (`contracts.md` §6.3). Two copies that share a `(key, ordinal)` pair are allowed only when their ancestor paths differ. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, creature_artifacts,
        holds((\+ array.has_repeat(array.map(segments(A), C => grm.copy_identity(segments(A), C))))
              and (\+ array.has_repeat(array.map(segments(A), C => grm.derivation_key(segments(A), C))))
              and array.all(segments(A), X => array.all(segments(A), Y =>
                    ((X \== Y and key(X) == key(Y) and ordinal(X) == ordinal(Y))
                     -> grm.ancestor_path(segments(A), X) \== grm.ancestor_path(segments(A), Y)
                     ; true))))).
evidence := universal.
```

#### AC-GRM-008.2 — Syntax
- **Criterion:** The local keys `Leg`, `left`, `1leg`, `a..b`, and a 33-character key are each rejected with `err:grm.plan_key_syntax`; `leg_front` is accepted. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(["Leg", "left", "1leg", "a..b", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"], K =>
                array.any(grm.s0_diagnostics(grm.plan_with_child_key(K)), D => grm.code_identifier(D) == "grm.plan_key_syntax"))
              and grm.s0_diagnostics(grm.plan_with_child_key("leg_front")) == []).
evidence := concrete.
```

### REQ-GRM-009 — Ordinals
- **Statement:** The ordinal of a copy is its index among copies with the same semantic key under the same parent copy, counted from 0 in expansion order.
- **Priority:** must

#### AC-GRM-009.1 — Ordinals restart per side and per parent, and copy identities stay distinct
- **Criterion:** For a bilateral spec with `count = 3` under two parent copies, the twelve copies have ordinals 0, 1, 2 under each parent and side, and the right and left copies each start at 0, so each `(key, ordinal)` pair occurs exactly twice; the twelve copy identities `(ancestor path, key, ordinal)` of §2.5 are pairwise distinct, and so are the twelve derived ids of `02` §5. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, creature_artifacts,
        holds(A == grm.artifacts(grm.bilateral_child_input(3, 2)))
        => holds(array.map(array.filter(segments(A), C => depth(C) == 2), C => ordinal(C)) == [0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2]
                 and array.all(array.filter(segments(A), C => depth(C) == 2), C =>
                        array.count(array.filter(segments(A), C => depth(C) == 2), D => key(D) == key(C) and ordinal(D) == ordinal(C)) == 2)
                 and (\+ array.has_repeat(array.map(array.filter(segments(A), C => depth(C) == 2), C => grm.copy_identity(segments(A), C))))
                 and array.all(["S2Segment", "S3Extremity", "S4Skeleton", "S5Skin", "S7Colliders", "S9Surface"], G =>
                        (\+ array.has_repeat(array.map(array.filter(segments(A), C => depth(C) == 2), C => grm.derived_id(segments(A), G, C))))))).
evidence := universal.
```

### REQ-GRM-010 — Stable keys under parameter change
- **Statement:** Changing any numeric parameter of a plan shall leave every existing semantic key unchanged (S-KEY-1 and S-KEY-2 of §2.3). Changing `count` follows S-KEY-3.
- **Priority:** must

#### AC-GRM-010.1 — Numeric edits keep keys
- **Criterion:** For 500 valid plans drawn by `random_plan` and one valid `random_edit` (`10` §3) of a numeric field that is not `count`, the set of `(key, ordinal)` pairs is identical before and after the edit. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, plan_edit_case,
        holds(array.all(segments(grm.artifacts(before(C))), X => array.any(segments(grm.artifacts(after(C))), Y => key(Y) == key(X) and ordinal(Y) == ordinal(X)))
              and array.all(segments(grm.artifacts(after(C))), Y => array.any(segments(grm.artifacts(before(C))), X => key(X) == key(Y) and ordinal(X) == ordinal(Y))))).
evidence := sampled(gen.RandomPlanEdit, 500).
```

#### AC-GRM-010.2 — Count increase keeps keys
- **Criterion:** Raising `count` from `a` to `b > a` keeps the pairs with ordinals `0..a-1` and adds exactly `b - a` pairs per live parent copy and side. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, count_raise_case,
        holds(to_count(C) > from_count(C))
        => holds(array.all(array.filter(segments(grm.artifacts(before(C))), X => grm.pair_key(X) == spec_key(C)), X =>
                        array.any(segments(grm.artifacts(after(C))), Y => key(Y) == key(X) and ordinal(Y) == ordinal(X)))
                 and array.all(array.filter(segments(grm.artifacts(after(C))), X => grm.pair_key(X) == spec_key(C) and ordinal(X) == 0), X =>
                        array.count(segments(grm.artifacts(after(C))), Y => grm.pair_key(Y) == spec_key(C) and side(Y) == side(X)
                                                and grm.ancestor_path(segments(grm.artifacts(after(C))), Y) == grm.ancestor_path(segments(grm.artifacts(after(C))), X))
                        - array.count(segments(grm.artifacts(before(C))), Y => grm.pair_key(Y) == spec_key(C) and side(Y) == side(X)
                                                  and grm.ancestor_path(segments(grm.artifacts(before(C))), Y) == grm.ancestor_path(segments(grm.artifacts(after(C))), X))
                        == to_count(C) - from_count(C)))).
evidence := universal.
```

### REQ-GRM-011 — Arbitrary limb counts for fictional anatomy
- **Statement:** A `PlanSource::Fictional` body plan shall accept any number of appendage copies from 0 to 48 (`08` §3) without family-specific rules.
- **Priority:** must

#### AC-GRM-011.1 — Appendage counts
- **Criterion:** Fictional plans with 0, 1, 2, 3, 5, 6, 8, 12, 24 and 48 appendage copies each pass stage S0 with zero errors; a plan with 49 appendage copies fails with `err:grm.plan_too_many_appendages`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.all([0, 1, 2, 3, 5, 6, 8, 12, 24, limit.grm_fauna_max_appendages], N => grm.s0_diagnostics(grm.fictional_with_appendages(N)) == [])
              and array.any(grm.s0_diagnostics(grm.fictional_with_appendages(limit.grm_fauna_max_appendages + 1)), D => grm.code_identifier(D) == "grm.plan_too_many_appendages")).
evidence := concrete.
```

### REQ-GRM-012 — Spread placement
- **Statement:** `Spread::Along` and `Spread::Radial` shall place copies exactly as §1 defines.
- **Priority:** must

#### AC-GRM-012.1 — Along spacing
- **Criterion:** With `count = c ≥ 2` and `Along{t0, t1}`, copy `i` has `attach_t = t0 + (t1 - t0) * i / (c - 1)` within 1e-12. Approximate, tolerance 1e-12.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(I, grammar_input,
        holds(grm.s0_diagnostics(plan(I)) == [])
        => holds(array.all(grm.specs(grm.body_plan_of(plan(I))), S =>
                array.all(grm.copies_of(I, S), C =>
                    ((grm.variant(spread(S)) == "Along" and count(S) >= 2)
                     -> f64.abs(attach_t(C) - (t0(spread(S)) + (t1(spread(S)) - t0(spread(S))) * f64.of_int(ordinal(C)) / f64.of_int(count(S) - 1))) =< 1.0e-12
                     ; true))))).
evidence := universal.
```

#### AC-GRM-012.2 — Radial spacing
- **Criterion:** With `Radial{sweep_deg = s}` and `count = c`, copy `i` has splay `base + s * i / c` degrees within 1e-12 degrees. Approximate, tolerance 1e-12 degrees.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(I, grammar_input,
        holds(grm.s0_diagnostics(plan(I)) == [])
        => holds(array.all(grm.specs(grm.body_plan_of(plan(I))), S =>
                array.all(grm.copies_of(I, S), C =>
                    (grm.variant(spread(S)) == "Radial"
                     -> f64.abs(splay_rad(C) - (grm.variant(side(C)) == "Left" -> f64.neg(grm.deg_to_rad(splay_deg(attach(S)) + sweep_deg(spread(S)) * f64.of_int(ordinal(C)) / f64.of_int(count(S)))) ; grm.deg_to_rad(splay_deg(attach(S)) + sweep_deg(spread(S)) * f64.of_int(ordinal(C)) / f64.of_int(count(S))))) =< grm.deg_to_rad(1.0e-12)
                     ; true))))).
evidence := universal.
```

### REQ-GRM-013 — Symmetry consistency
- **Statement:** A `Mirror::Bilateral` spec is valid only when `common.symmetry` is `Symmetry::Bilateral`.
- **Priority:** must

#### AC-GRM-013.1 — Mismatch rejected
- **Criterion:** A plan with `Symmetry::None` containing any `Mirror::Bilateral` spec fails with `err:grm.plan_symmetry_mismatch`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, creature_plan,
        holds(common(P) == CommonParams(None(), scale_jitter(common(P)), asymmetry(common(P)), joint_blend_m(common(P)))
              and array.any(grm.specs(grm.body_plan_of(P)), S => grm.variant(mirror(S)) == "Bilateral"))
        => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_symmetry_mismatch"))).
evidence := universal.
```

### REQ-GRM-014 — Reproducible family defaults
- **Statement:** The default parameters of every family (the seven animal families of `05`, `06`) shall be constants of the grammar library, and two builds of the library shall produce identical default plans. The `fictional` entry has no default plan (`09` §1).
- **Priority:** must

#### AC-GRM-014.1 — Default plan encoding is stable
- **Criterion:** The BLAKE3 hash of the canonical encoding of each of the seven family default `CreaturePlan` values equals the hash value committed in the snapshot file `grammar-default-hashes.txt` of `10` §4 before the first build. The test compares against those committed values only; it never writes them. Exact.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [seven_family_default_creature_plans].
golden := file("grammar-default-hashes.txt", "10 section 4", committed_before_first_build).
tolerance := exact.
do := [blake3(canonical_encoding(plan))].
expect := [hash_equals_committed_value, test_never_writes_snapshot].
```

### REQ-GRM-015 — Connectivity of chains
- **Statement:** Every chain link (§3.3) shall attach at its parent's tip so that each chain is a connected sequence of joints.
- **Priority:** must

#### AC-GRM-015.1 — Chain joints coincide
- **Criterion:** For every expanded chain link whose parent is in the same chain class, the attach point equals the parent's tip within 1e-12 m. Approximate, tolerance 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(A, creature_artifacts,
        holds(array.all(segments(A), C =>
            ((array.any(["Limb", "Wing", "Antenna"], R => R == grm.variant(role(C))) and option.is_some(parent(C))
              and array.any(["Limb", "Wing", "Antenna"], R => R == role(array.get(segments(A), option.value(parent(C))))))
             -> v3.max_abs_component(v3.sub(grm.attach_point(length_m(array.get(segments(A), option.value(parent(C)))), attach_t(C), attach_offset_m(C)),
                                            v3.make(length_m(array.get(segments(A), option.value(parent(C)))), 0.0, 0.0))) =< 1.0e-12
             ; true)))).
evidence := universal.
```

### REQ-GRM-016 — Limits enforced during expansion
- **Statement:** Expansion shall stop with an error, before allocating the excess record, when a limit of `08` §3 would be exceeded.
- **Priority:** must

#### AC-GRM-016.1 — Segment limit
- **Criterion:** An expansion that would produce a 257th copy fails with `err:grm.plan_too_many_segments` and allocates no copy record past the 256th. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, creature_plan,
        holds(grm.copy_count(P) > limit.grm_fauna_max_copies)
        => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_too_many_segments"))).
evidence := universal.
```

### REQ-GRM-017 — Root and tree shape
- **Statement:** A plan has exactly one root: a `Trunk` spec with `Spread::None`, `Mirror::None` and `count = 1`. The parent relation is a tree.
- **Priority:** must

#### AC-GRM-017.1 — Root rules
- **Criterion:** A root whose role is not `Trunk`, a root with `count != 1`, and a root with `Mirror::Bilateral` each fail with `err:grm.plan_no_root`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, creature_plan,
        (holds(grm.variant(role(root(grm.body_plan_of(P)))) \== "Trunk") => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_no_root")))
        & (holds(count(root(grm.body_plan_of(P))) \== 1) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_no_root")))
        & (holds(grm.variant(mirror(root(grm.body_plan_of(P)))) == "Bilateral") => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_no_root")))).
evidence := universal.
```

### REQ-GRM-018 — Attach values are range checked
- **Statement:** Every attach value shall lie in the ranges of §1 before expansion.
- **Priority:** must

#### AC-GRM-018.1 — Out of range attach
- **Criterion:** `t` values -0.001 and 1.001 fail with `err:grm.param_out_of_range`; `splay_deg` of ±180.001 fails with `err:grm.param_out_of_range`; `t` = NaN fails with `err:grm.nonfinite_value`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, creature_plan,
        (holds(array.any(grm.specs(grm.body_plan_of(P)), S => t(attach(S)) == -0.001 or t(attach(S)) == 1.001)) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.param_out_of_range")))
        & (holds(array.any(grm.specs(grm.body_plan_of(P)), S => splay_deg(attach(S)) == 180.001 or splay_deg(attach(S)) == -180.001)) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.param_out_of_range")))
        & (holds(array.any(grm.specs(grm.body_plan_of(P)), S => t(attach(S)) \== t(attach(S))))
           => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.nonfinite_value")))).
evidence := universal.
```

### REQ-GRM-019 — Profile stations
- **Statement:** A profile has 2 to 8 stations, `t` strictly increasing from 0.0 to 1.0, and radii in range.
- **Priority:** must

#### AC-GRM-019.1 — Station rules
- **Criterion:** A profile with one station, with non-increasing `t`, or whose first `t` is not 0.0 or whose last `t` is not 1.0 fails with `err:grm.plan_profile_invalid`. Profiles with 2 and with 8 stations pass. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, creature_plan,
        (holds(array.any(grm.specs(grm.body_plan_of(P)), S => array.len(profile(S)) == 1)) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_profile_invalid")))
        & (holds(array.any(grm.specs(grm.body_plan_of(P)), S => (\+ (array.sort(array.map(profile(S), X => t(X))) == array.map(profile(S), X => t(X)) and (\+ array.has_repeat(array.map(profile(S), X => t(X)))))))) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_profile_invalid")))
        & (holds(array.any(grm.specs(grm.body_plan_of(P)), S => array.len(profile(S)) >= 1 and array.get(array.map(profile(S), X => t(X)), 0) \== 0.0)) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_profile_invalid")))
        & (holds(array.any(grm.specs(grm.body_plan_of(P)), S => array.len(profile(S)) >= 1 and array.get(array.map(profile(S), X => t(X)), array.len(profile(S)) - 1) \== 1.0)) => holds(array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_profile_invalid")))
        & (holds(array.all(grm.specs(grm.body_plan_of(P)), S =>
                (array.len(profile(S)) == 2 or array.len(profile(S)) == limit.grm_fauna_max_profile_stations)
                and array.sort(array.map(profile(S), X => t(X))) == array.map(profile(S), X => t(X)) and (\+ array.has_repeat(array.map(profile(S), X => t(X))))
                and array.get(array.map(profile(S), X => t(X)), 0) == 0.0 and array.get(array.map(profile(S), X => t(X)), array.len(profile(S)) - 1) == 1.0
                and array.all(profile(S), X => 0.0005 =< ry_m(X) and ry_m(X) =< 1.0 and 0.0005 =< rz_m(X) and rz_m(X) =< 1.0)))
           => holds(\+ array.any(grm.s0_diagnostics(P), D => grm.code_identifier(D) == "grm.plan_profile_invalid")))).
evidence := universal.
```

---

## 7. Invariants

### INV-GRM-001 — Chain connectivity
- **Statement:** For every expanded copy `c` whose role is in `{Limb, Wing, Antenna}` and whose parent has the same role class, `c.attach_t == 1.0` and `c.attach_offset_m == [0, 0, 0]`.
- **Verification:** property

```formal
statement := all(A, creature_artifacts,
        holds(array.all(segments(A), C =>
            ((array.any(["Limb", "Wing", "Antenna"], R => R == grm.variant(role(C))) and option.is_some(parent(C))
              and array.any(["Limb", "Wing", "Antenna"], R => R == role(array.get(segments(A), option.value(parent(C))))))
             -> (attach_t(C) == 1.0 and attach_offset_m(C) == [0.0, 0.0, 0.0])
             ; true)))).
evidence := universal.
```

### INV-GRM-002 — Parents precede children
- **Statement:** In the expanded list every `parent` index is smaller than the child's index, and `depth(child) == depth(parent) + 1`.
- **Verification:** property

```formal
statement := all(A, creature_artifacts,
        holds(array.all(segments(A), C =>
            (option.is_some(parent(C))
             -> (option.value(parent(C)) < array.index_of(segments(A), C)
                 and depth(C) == depth(array.get(segments(A), option.value(parent(C)))) + 1)
             ; true)))).
evidence := universal.
```

### INV-GRM-003 — Keys identify copies
- **Statement:** Each copy identity `(ancestor path, key, ordinal)` of §2.5 identifies at most one expanded copy in an artifact set. Equal `(key, ordinal)` pairs under different parent copies are permitted; they are distinguished by the ancestor path.
- **Verification:** property

```formal
statement := all(A, creature_artifacts,
        holds((\+ array.has_repeat(array.map(segments(A), C => grm.copy_identity(segments(A), C))))
              and array.all(segments(A), X => array.all(segments(A), Y =>
                    ((X \== Y and key(X) == key(Y) and ordinal(X) == ordinal(Y))
                     -> grm.ancestor_path(segments(A), X) \== grm.ancestor_path(segments(A), Y)
                     ; true))))).
evidence := universal.
```

---

## 8. Terms

- **Body plan** (`term:body-plan`): The nested tree of segment specs, with mirror, repeat and spread rules, from which every family and every fictional anatomy is expanded into copies.
- **Semantic part key** (`term:semantic-part-key`): The dotted path of local segment keys, with a side element for mirrored copies, that names a generated part and anchors its derived ids and its exported name.
- **Chain link** (`term:chain-link`): An appendage segment of role `Limb`, `Wing` or `Antenna` attached at its parent's distal end.
- **Fictional anatomy** (`term:fictional-anatomy`): A creature whose body plan is authored directly, without a family template, and is processed by the same grammar.

---

## 9. Decisions

- ADR-0280 — one nested body-plan grammar with mirror and repeat expansion, for every family.
- ADR-0281 — creature rest orientation and side convention.
- ADR-0296 — native Noema library: fuel, lowering of budgets, node keys, diagnostics and versioning (`08` §3).
- ADR-0297 — the fauna plan embeds the common header (supersedes the header position of ADR-0295).
- ADR-0298 — contact points at the leaf tail; contact radius is the depth of the foot geometry (`03` §3, §6).
- ADR-0299 — fauna semantic keys follow the identity grammar, at most 64 bytes (§2.1).
