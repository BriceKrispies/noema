# 05 — Mammal families: humanoid, quadruped and biped

Owner: GRM. Family templates of `01` §2.4 for the three limb-based families: humanoid (§2), quadruped (§3)
and biped (§4). Each template is a pure function `FamilyParams -> BodyPlan` (`01` §2.4) that produces the
fixed keys listed here and nothing else. Parameter declarations use the `ParamRow` table form of the
common model (`flora-env/01-common-model.md` §2.1, owned by GRM). Each row gives name, unit, min,
default and max. **The jitter of every fauna `ParamRow` is 0**: no fauna parameter is jittered at the
parameter level, and per-copy variation comes only from `01` §5.4 (decision recorded in `_interfaces.md`).

Conventions from `01`: forward is +X, creature right is +Z, dorsal is trunk-local +Y. Every length is
metres, every angle in a plan is degrees. Bends are rotations about bone-local Z and splays about the
parent's +X (`01` §3.1). Mirror pairs use `Mirror::Bilateral`; the side element appears in the key.

---

## 1. Shared template rules

1. Every template sets `root_pitch` (`01` §1.1): 0 for horizontal bodies, pi/2 (90 degrees) for upright bodies.
2. Trunk stations are derived from the body's depth and width: `ry = depth/2 · s_i`, `rz = width/2 · s_i`,
   where `s_i` is the station scale listed for the trunk in each family. Stations `t` are fixed.
3. The attach offset of every Bilateral limb of the quadruped and biped families is `offset_m = [x, y, z]`
   with `z = side_z(t)`, which is the trunk's `rz` at the attach parameter `t` times 0.9, so the limb root
   sits in the flank. The humanoid takes its limb offsets from the explicit `shoulder_z_m` and `hip_z_m`
   parameters instead (§2.1).
4. A chain-class copy whose leaf carries an IK role is a 2- or 3-link chain (`03` §7.1). Every mammal
   limb in this file is a 3-link chain with a Foot or Hand leaf.
5. Foot bends are `+90` degrees, which points the foot forward (creature forward +X) under both the
   horizontal and the upright rest. Shins hang with bend `0` relative to the thigh.
6. Upright hanging limbs use bend `180` (the limb continues against the trunk axis, which is world down).
   Horizontal hanging limbs use bend `-90`.
7. **Named profiles (rule R-PROF).** Every template segment has a profile. A segment's profile is one
   of the named profiles below, applied to the parameter named in its row. Each profile's radii are
   clamped to `[0.0005, 1.0]` m (`01` §5.4). Stations `t` are as written.

   | Name | Stations `(t, ry, rz)`, with `ry = rz` unless stated |
   |---|---|
   | `PROF_TRUNK(D, W)` | `station_scales` at `t = [0.0, 0.2, 0.45, 0.75, 1.0]`, `ry = D/2 · s`, `rz = W/2 · s` (`D` depth, `W` width) |
   | `PROF_HEAD(R)` | `head_scales` at `t = [0.0, 0.3, 0.7, 1.0]`, `ry = rz = R · s` |
   | `PROF_LIMB(r)` | `(0.0, r), (0.5, 0.85 r), (1.0, 0.7 r)` |
   | `PROF_TAPER(r)` | `(0.0, r), (1.0, 0.6 r)` |
   | `PROF_TAIL(r)` | `(0.0, r), (0.5, 0.6 r), (1.0, 0.25 r)` |
   | `PROF_ELLIPSE(h)` | `(0.0, 0.6 h), (1.0, 0.6 h)` |
   | `PROF_TIP(r)` | `(0.0, r), (1.0, 0.5 r)` |

Derived constants used by all three families: `station_scales = [0.55, 0.85, 1.0, 0.9, 0.6]` at
`t = [0.0, 0.2, 0.45, 0.75, 1.0]` for a trunk, and `head_scales = [0.3, 0.9, 1.0, 0.35]` at
`t = [0.0, 0.3, 0.7, 1.0]` for a head. Both are profiles with the ry and rz of §1 rule 2.

8. **Head copies are not mirrored.** Every `Head` spec has `Mirror::None` in every family, so there is one
   Head copy and its two eye sockets are on it (`03` §5).

---

## 2. Humanoid

Upright body, `root_pitch = pi/2`. Default height from the feet to the top of the head is about `1.8` m.

### 2.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `torso_length_m` | m | 0.30 | 0.50 | 0.80 | Trunk length, hip to neck base |
| `torso_depth_m` | m | 0.14 | 0.20 | 0.34 | Trunk front-to-back depth |
| `torso_width_m` | m | 0.20 | 0.32 | 0.50 | Trunk side-to-side width |
| `neck_length_m` | m | 0.04 | 0.10 | 0.20 | Neck |
| `head_length_m` | m | 0.12 | 0.22 | 0.35 | Head, neck top to crown |
| `head_radius_m` | m | 0.06 | 0.09 | 0.13 | Head radius at its widest |
| `arm_upper_m` | m | 0.18 | 0.30 | 0.42 | Upper arm |
| `arm_lower_m` | m | 0.16 | 0.27 | 0.40 | Forearm |
| `hand_len_m` | m | 0.05 | 0.08 | 0.12 | Finger length |
| `leg_upper_m` | m | 0.25 | 0.45 | 0.65 | Thigh |
| `leg_lower_m` | m | 0.22 | 0.42 | 0.62 | Shin |
| `foot_len_m` | m | 0.08 | 0.12 | 0.18 | Foot length, ankle to toe |
| `limb_radius_m` | m | 0.02 | 0.045 | 0.07 | Limb radius, used for the limb profiles |
| `shoulder_z_m` | m | 0.10 | 0.16 | 0.24 | Arm root offset from the trunk axis |
| `hip_z_m` | m | 0.05 | 0.08 | 0.13 | Leg root offset from the trunk axis |
| `fingers` | count | 0 | 4 | 5 | Fingers on each hand (0 gives a mitten: `Tip`) |

`fingers = 0` makes the hand extremity `Tip { radius_m = 0.3 · limb_radius_m }` (`0.6 · limb_radius_m · 0.5`)
instead of `Hand`. With `fingers >= 1` the hand extremity is `Hand { fingers, finger_len_m = hand_len_m,
finger_radius_m = 0.5 · limb_radius_m }`: `hand_len_m` is the finger length, and the finger radius is
fixed by this rule.

### type:HumanoidParams

- **Owner:** GRM

The parameter fields of the humanoid family, one field per row of the table of §2.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`), the `enum` row is `FootKind`.

```rust
pub struct HumanoidParams {
    pub torso_length_m: f64,
    pub torso_depth_m: f64,
    pub torso_width_m: f64,
    pub neck_length_m: f64,
    pub head_length_m: f64,
    pub head_radius_m: f64,
    pub arm_upper_m: f64,
    pub arm_lower_m: f64,
    pub hand_len_m: f64,
    pub leg_upper_m: f64,
    pub leg_lower_m: f64,
    pub foot_len_m: f64,
    pub limb_radius_m: f64,
    pub shoulder_z_m: f64,
    pub hip_z_m: f64,
    pub fingers: u8,
}
```

### 2.2 Template

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset `[x, y, z]` | Splay | Bend | IK role | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `torso_length_m` | root | 0 | 0 | 0 | None | none | `PROF_TRUNK(torso_depth_m, torso_width_m)` |
| `trunk.neck` | Neck | None | `neck_length_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_TAPER(0.5 · head_radius_m)` |
| `trunk.neck.head` | Head | None | `head_length_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_HEAD(head_radius_m)` |
| `trunk.neck.head.ear` | Ear | Bilateral | 0.04 | 0.5 | `[0, 0, head_radius_m]` | 0 | 0 | None | none | `PROF_ELLIPSE(0.35 · head_radius_m)` |
| `trunk.arm` | Limb | Bilateral | `arm_upper_m` | 0.92 | `[0, 0, shoulder_z_m]` | 0 | 180 | None | none | `PROF_LIMB(limb_radius_m)` |
| `trunk.arm.forearm` | Limb | inherits | `arm_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(limb_radius_m)` |
| `trunk.arm.forearm.hand` | Limb | inherits | `hand_len_m` | 1.0 | 0 | 0 | 0 | Hand | `Hand` or `Tip` (§2.1) | `PROF_TAPER(0.5 · limb_radius_m)` |
| `trunk.leg` | Limb | Bilateral | `leg_upper_m` | 0.0 | `[0, 0, hip_z_m]` | 0 | 180 | None | none | `PROF_LIMB(1.4 · limb_radius_m)` |
| `trunk.leg.shin` | Limb | inherits | `leg_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(1.4 · limb_radius_m)` |
| `trunk.leg.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Tip { radius_m = 0.3 · foot_len_m }` | `PROF_TAPER(1.4 · limb_radius_m)` |

The arm chain (`arm`, `forearm`, `hand`) and the leg chain (`leg`, `shin`, `foot`) are 3-link chains
(`03` §7.1). Their keys after mirror are `trunk.arm.right.forearm.hand` and `trunk.leg.left.shin.foot`
and their left-side counterparts. The `ear` copies are chain-free.

The profile column is the authoritative profile of each segment (rule R-PROF). The trunk uses
`PROF_TRUNK` with the torso depth and width, and the head uses `PROF_HEAD`. Each limb uses the named
profile of its row, with the leg thicker than the arm. The older prose below is kept as the
explanation of those values: each limb copy uses the profile
`[(0.0, r), (0.5, 0.85 r), (1.0, 0.7 r)]` with `r = limb_radius_m` for the arm and `1.4 · limb_radius_m`
for the leg, the leg being thicker. Ear profile: `[(0,0.6·h),(1,0.6·h)]`, a two-station ellipse with
`h = head_radius_m · 0.35`.

### 2.3 Anatomical constraints (S0, last step)

| Id | Rule | Error on failure |
|---|---|---|
| H1 | `leg_upper_m >= 0.8 · leg_lower_m` | `err:grm.param_relation_violated` |
| H2 | `arm_upper_m + arm_lower_m >= 0.9 · leg_upper_m` | `err:grm.param_relation_violated` |
| H3 | `(leg_upper_m + leg_lower_m + foot_len_m · 0.3) / (torso_length_m + neck_length_m + head_length_m) ∈ [1.0, 1.8]`, so the legs are at least as long as the upper body | `err:grm.param_relation_violated` |
| H4 | `torso_width_m >= 1.6 · torso_depth_m` | `err:grm.param_relation_violated` |

H3 keeps proportions human-like without forbidding stylised legs. All four are checked after the range
checks of `08` §2.

### 2.4 Default encoding

The default humanoid plan is the `01` §1 value with the values of §2.1 and the template of §2.2. Its
canonical encoding hash is part of the snapshot set of `10` §4 (REQ-GRM-014).

---

## 3. Quadruped

Horizontal body, `root_pitch = 0`. The family covers dogs, cats, deer and fictional four-legged
creatures. It is the family of the reference creature in §3.4.

### 3.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `body_length_m` | m | 0.25 | 0.60 | 1.60 | Trunk length, tail base to neck base |
| `body_depth_m` | m | 0.10 | 0.16 | 0.80 | Trunk height (ry at its widest is `depth/2`) |
| `body_width_m` | m | 0.08 | 0.13 | 0.60 | Trunk width (rz at its widest is `width/2`) |
| `neck_length_m` | m | 0.05 | 0.16 | 0.50 | Neck |
| `neck_bend_deg` | deg | -60 | 35 | 90 | Neck rest bend, positive is up |
| `head_length_m` | m | 0.05 | 0.15 | 0.40 | Head |
| `head_radius_m` | m | 0.02 | 0.055 | 0.20 | Head radius |
| `ear_len_m` | m | 0.01 | 0.05 | 0.12 | Ear length |
| `tail_length_m` | m | 0.02 | 0.35 | 1.00 | Tail |
| `tail_bend_deg` | deg | 90 | 165 | 180 | Tail rest bend, 180 is straight back |
| `front_upper_m` | m | 0.04 | 0.20 | 0.80 | Fore thigh (upper leg) |
| `front_lower_m` | m | 0.04 | 0.20 | 0.80 | Fore shin |
| `hind_upper_m` | m | 0.04 | 0.21 | 0.80 | Hind thigh |
| `hind_lower_m` | m | 0.04 | 0.20 | 0.80 | Hind shin |
| `foot_len_m` | m | 0.02 | 0.05 | 0.20 | Foot, ankle to toe |
| `leg_radius_m` | m | 0.008 | 0.032 | 0.12 | Leg radius |
| `front_attach_t` | 1 | 0.6 | 0.85 | 1.0 | Fore leg root along the trunk |
| `hind_attach_t` | 1 | 0.0 | 0.12 | 0.4 | Hind leg root along the trunk |
| `foot_kind` | enum | | Paw | | `Paw` or `Hoof` (§3.2) |
| `toes` | count | 1 | 4 | 5 | Toes of a `Paw` |

`foot_kind = Hoof` replaces the Paw of every foot with `Hoof { radius_m = 0.7 · leg_radius_m,
height_m = 1.2 · foot_len_m }`, and the foot is a 3-link chain with a `Hoof` extremity.

### type:QuadrupedParams

- **Owner:** GRM

The parameter fields of the quadruped family, one field per row of the table of §3.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`), the `enum` row is `FootKind`.

```rust
pub struct QuadrupedParams {
    pub body_length_m: f64,
    pub body_depth_m: f64,
    pub body_width_m: f64,
    pub neck_length_m: f64,
    pub neck_bend_deg: f64,
    pub head_length_m: f64,
    pub head_radius_m: f64,
    pub ear_len_m: f64,
    pub tail_length_m: f64,
    pub tail_bend_deg: f64,
    pub front_upper_m: f64,
    pub front_lower_m: f64,
    pub hind_upper_m: f64,
    pub hind_lower_m: f64,
    pub foot_len_m: f64,
    pub leg_radius_m: f64,
    pub front_attach_t: f64,
    pub hind_attach_t: f64,
    pub foot_kind: FootKind,
    pub toes: u8,
}
```

### type:FootKind

- **Owner:** GRM

The `foot_kind` of §3.1: `Paw` or `Hoof` (§3.2).

```rust
pub enum FootKind { Paw, Hoof }
```

### 3.2 Template

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset `[x, y, z]` | Splay | Bend | IK role | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `body_length_m` | root | 0 | 0 | 0 | None | none | `PROF_TRUNK(body_depth_m, body_width_m)` |
| `trunk.neck` | Neck | None | `neck_length_m` | 1.0 | 0 | 0 | `neck_bend_deg` | None | none | `PROF_TAPER(0.5 · head_radius_m)` |
| `trunk.neck.head` | Head | None | `head_length_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_HEAD(head_radius_m)` |
| `trunk.neck.head.ear` | Ear | Bilateral | `ear_len_m` | 0.7 | `[0, head_radius_m · 0.8, head_radius_m · 0.5]` | 0 | 40 | None | none | `PROF_ELLIPSE(0.35 · head_radius_m)` |
| `trunk.tail` | Tail | None | `tail_length_m` | 0.0 | 0 | 0 | `tail_bend_deg` | None | none | `PROF_TAIL(leg_radius_m)` |
| `trunk.leg_front` | Limb | Bilateral | `front_upper_m` | `front_attach_t` | `[0, -body_depth_m · 0.3, z_side(front_attach_t)]` | 0 | -90 | None | none | `PROF_LIMB(leg_radius_m)` |
| `trunk.leg_front.shin` | Limb | inherits | `front_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(leg_radius_m)` |
| `trunk.leg_front.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Paw` or `Hoof` | `PROF_TAPER(leg_radius_m)` |
| `trunk.leg_hind` | Limb | Bilateral | `hind_upper_m` | `hind_attach_t` | `[0, -body_depth_m · 0.3, z_side(hind_attach_t)]` | 0 | -90 | None | none | `PROF_LIMB(1.1 · leg_radius_m)` |
| `trunk.leg_hind.shin` | Limb | inherits | `hind_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(1.1 · leg_radius_m)` |
| `trunk.leg_hind.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Paw` or `Hoof` | `PROF_TAPER(1.1 · leg_radius_m)` |

`z_side(t) = 0.9 · body_width_m / 2 · s(t)` where `s(t)` is the trunk station scale of `01`/§1 at `t`
(linear interpolation of `station_scales`). The ear attach offset uses the head radius only.

Upper and lower limbs use the limb profile of §2.2 with `r = leg_radius_m` and the fore leg thickness as
`r`, hind leg `1.1 · r`. Feet use `Paw` with `toe_len_m = 0.25 · foot_len_m`, `toe_radius_m = 0.35 ·
leg_radius_m`, `claw_len_m = 0.4 · toe_len_m`, `pad_radius_m = 0.9 · leg_radius_m`. The extremity has
`toes` toes.

Keys of the chain: `trunk.leg_front.right`, `trunk.leg_front.right.shin`, `trunk.leg_front.right.shin.foot`,
and the same with `left`. Each chain has a pole target because it has three links (`03` §7.4); the pole
sign is +1 for Foot leaves, so knees bend forward.

### 3.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| Q1 | `front_upper_m + front_lower_m >= 0.5 · body_length_m` | `err:grm.param_relation_violated` |
| Q2 | `hind_upper_m + hind_lower_m >= 0.5 · body_length_m` | `err:grm.param_relation_violated` |
| Q3 | `leg_radius_m <= 0.25 · min(front_upper_m, hind_upper_m)` (legs are not thicker than a quarter of their length) | `err:grm.param_relation_violated` |
| Q4 | `|front_attach_t - hind_attach_t| >= 0.4` (fore and hind legs do not share the same station) | `err:grm.param_relation_violated` |
| Q5 | `body_depth_m >= 1.2 · leg_radius_m · 2` (the trunk can hold the leg roots) | `err:grm.param_relation_violated` |

### 3.4 Worked parameter set: patterned quadruped (reference scenario creature synthesis)

This is the grammar's reference input `ref-quad-patterned` (`10` §2). It is a patterned, articulated
quadruped with a generated skeleton, collision geometry and IK targets. It is a GRM reference input, not
an end-to-end scenario: the `reference-scenarios/` directory holds no scenario yet. The brief's
creature-synthesis workflow (section 21 of `requirements/source-brief.md`) is mapped step by step to
GRM requirements in `09` §8.

Family parameters (all within §3.1 ranges):

```text
body_length_m 0.62    body_depth_m 0.17     body_width_m 0.14
neck_length_m 0.18    neck_bend_deg 30      head_length_m 0.16   head_radius_m 0.060
ear_len_m 0.055       tail_length_m 0.38    tail_bend_deg 160
front_upper_m 0.21    front_lower_m 0.20    hind_upper_m 0.22    hind_lower_m 0.21
foot_len_m 0.055      leg_radius_m 0.032
front_attach_t 0.85   hind_attach_t 0.12   foot_kind Paw   toes 4
```

Anatomical constraints: Q1 `0.41 >= 0.31`; Q2 `0.43 >= 0.31`; Q3 `0.032 <= 0.25·0.21 = 0.0525`; Q4
`0.73 >= 0.4`; Q5 `0.17 >= 0.0768`. All pass.

Common parameters: `symmetry Bilateral`, `scale_jitter 0.02`, `asymmetry 0.0`, `joint_blend_m 0.02`.

Surface plan (`01` §1.3), with the pattern library entries it names:

```text
base_role: Base
countershade: Some(0.06)                  belly below 0.06 m rest height takes Shadow
outline: true                             rim cells of every Body part take Outline
bindings (in order):
  1. selector Roles([Trunk])              pattern "reference-quadruped-bars"   feature_role Accent
  2. selector KeyPrefix("trunk.tail")     pattern "reference-quadruped-bars"   feature_role Accent
  3. selector Roles([Head])               pattern "reference-quadruped-spots"  feature_role Accent
  4. selector KeyPrefix("trunk.leg")      (no binding: legs keep base and countershade)
```

Pattern library entries named by the scenario (ART `PatternSpec`, `materials-patterns.md`):

```text
name "reference-quadruped-bars"   seed_key "reference.quadruped.bars"   polarity Dark
    kind Stripes { axis: U, period_m: 0.09, duty: 0.42 }
name "reference-quadruped-spots"  seed_key "reference.quadruped.spots"  polarity Dark
    kind Spots { cell_m: 0.07, radius_min_m: 0.012, radius_max_m: 0.028, probability: 0.6 }
```

Both patterns satisfy ART's period bound (`min_pattern_period_px = 2.0` at zoom 1, ART preset) when
`pixels_per_metre >= 2.0 / 0.07 = 28.6`. The reference input `ref-quad-patterned` (`10` §2) therefore sets
`pixels_per_metre = 32.0` and `zoom = 1.0`: the bars are `0.09 · 32 = 2.88` px and the spot cell is
`0.07 · 32 = 2.24` px. At that scale the body is `0.62 · 32 = 19.8` px long, which is a small character
inside a tree-scale environment, as the brief asks. Pixel-scale checks are in `08` §4.

---

## 4. Biped

Horizontal body, `root_pitch = 0`. Bipedal, non-avian creatures with two hind legs and smaller
forelimbs (for example a small dinosaur or a bipedal lizard). Birds are in `06` §1.

### 4.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `body_length_m` | m | 0.20 | 0.45 | 1.20 | Trunk length |
| `body_depth_m` | m | 0.08 | 0.14 | 0.50 | Trunk height |
| `body_width_m` | m | 0.06 | 0.10 | 0.40 | Trunk width |
| `neck_length_m` | m | 0.05 | 0.14 | 0.40 | Neck |
| `neck_bend_deg` | deg | -30 | 40 | 90 | Neck rest bend |
| `head_length_m` | m | 0.05 | 0.13 | 0.35 | Head |
| `head_radius_m` | m | 0.02 | 0.05 | 0.15 | Head radius |
| `tail_length_m` | m | 0.05 | 0.40 | 1.00 | Tail |
| `tail_bend_deg` | deg | 120 | 170 | 180 | Tail rest bend |
| `thigh_m` | m | 0.06 | 0.16 | 0.50 | Thigh |
| `shin_m` | m | 0.06 | 0.15 | 0.50 | Shin |
| `foot_len_m` | m | 0.03 | 0.06 | 0.20 | Foot |
| `leg_radius_m` | m | 0.006 | 0.016 | 0.08 | Leg radius |
| `arm_m` | m | 0.02 | 0.08 | 0.30 | Forelimb upper |
| `forearm_m` | m | 0.02 | 0.06 | 0.25 | Forelimb lower |
| `hand_len_m` | m | 0.02 | 0.05 | 0.15 | Forelimb hand |
| `hip_attach_t` | 1 | 0.2 | 0.45 | 0.7 | Leg root along the trunk |
| `toes` | count | 2 | 3 | 4 | Toes of the Paw foot |

### type:BipedParams

- **Owner:** GRM

The parameter fields of the biped family, one field per row of the table of §4.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`), the `enum` row is `FootKind`.

```rust
pub struct BipedParams {
    pub body_length_m: f64,
    pub body_depth_m: f64,
    pub body_width_m: f64,
    pub neck_length_m: f64,
    pub neck_bend_deg: f64,
    pub head_length_m: f64,
    pub head_radius_m: f64,
    pub tail_length_m: f64,
    pub tail_bend_deg: f64,
    pub thigh_m: f64,
    pub shin_m: f64,
    pub foot_len_m: f64,
    pub leg_radius_m: f64,
    pub arm_m: f64,
    pub forearm_m: f64,
    pub hand_len_m: f64,
    pub hip_attach_t: f64,
    pub toes: u8,
}
```

### 4.2 Template

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset | Splay | Bend | IK role | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `body_length_m` | root | 0 | 0 | 0 | None | none | `PROF_TRUNK(body_depth_m, body_width_m)` |
| `trunk.neck` | Neck | None | `neck_length_m` | 1.0 | 0 | 0 | `neck_bend_deg` | None | none | `PROF_TAPER(0.5 · head_radius_m)` |
| `trunk.neck.head` | Head | None | `head_length_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_HEAD(head_radius_m)` |
| `trunk.tail` | Tail | None | `tail_length_m` | 0.0 | 0 | 0 | `tail_bend_deg` | None | none | `PROF_TAIL(0.5 · leg_radius_m)` |
| `trunk.leg` | Limb | Bilateral | `thigh_m` | `hip_attach_t` | `[0, -body_depth_m · 0.4, z_side(hip_attach_t)]` | 0 | -90 | None | none | `PROF_LIMB(leg_radius_m)` |
| `trunk.leg.shin` | Limb | inherits | `shin_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(leg_radius_m)` |
| `trunk.leg.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Paw { toes, ... }` (§3.2 rules, with `leg_radius_m` for `r`) | `PROF_TAPER(leg_radius_m)` |
| `trunk.arm` | Limb | Bilateral | `arm_m` | 0.85 | `[0, -body_depth_m · 0.2, z_side(0.85)]` | 0 | -60 | None | none | `PROF_LIMB(0.7 · leg_radius_m)` |
| `trunk.arm.forearm` | Limb | inherits | `forearm_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(0.7 · leg_radius_m)` |
| `trunk.arm.forearm.hand` | Limb | inherits | `hand_len_m` | 1.0 | 0 | 0 | 0 | Hand | `Hand { fingers 3, finger_len_m = hand_len_m, finger_radius_m = 0.35 · leg_radius_m }` | `PROF_TAPER(0.35 · leg_radius_m)` |

The leg chain has three links, so it has a pole target; the forelimb chain has three links with the
Hand role, so its pole target points backward (`03` §7.4 sign -1). The arm is not a leg; the rule for
forelimb rest bend `-60` is that the forelimb hangs forward and down from the chest.

### 4.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| B1 | `thigh_m + shin_m >= 0.6 · body_length_m` | `err:grm.param_relation_violated` |
| B2 | `arm_m + forearm_m <= 0.6 · thigh_m + shin_m` (forelimbs are shorter than the legs) | `err:grm.param_relation_violated` |
| B3 | `hip_attach_t >= 0.3` (the hip is not at the head end) | `err:grm.param_relation_violated` |
| B4 | `leg_radius_m <= 0.25 · min(thigh_m, shin_m)` | `err:grm.param_relation_violated` |

---

## 5. Family defaults

The default plan of each mammal family is the plan of §2.1, §3.1 or §4.1 with the default column and the
default surface plan (`base_role: Base`, no bindings, `countershade: None`, `outline: false`). The §3.4
reference set is not a default; it is a separate named value in `10` §2.

---

## 6. Requirements

### REQ-GRM-070 — Humanoid template produces the keys of §2.2
- **Statement:** The humanoid template shall produce exactly the keys of §2.2, with the mirror, chain and extremity rules stated there, at the default parameters and at every sampled parameter set that satisfies H1 to H4 (AC-GRM-070.1 checks the default and 500 sampled sets). A parameter set that violates H1 to H4 is rejected and produces no plan (AC-GRM-071.1).
- **Priority:** must

#### AC-GRM-070.1 — Key set
- **Criterion:** For the default humanoid plan and for 500 random humanoid parameter sets in range that satisfy H1 to H4, the expanded keys equal the set of §2.2 with the side elements of mirrored copies, and no other keys appear. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(case(grm.run("ref-humanoid-default"), [Ok(A) => (Ks is array.map(segments(A), S => key(S)), array.len(Ks) == 17 and array.all(["trunk", "trunk.neck", "trunk.neck.head", "trunk.neck.head.ear.left", "trunk.neck.head.ear.right", "trunk.arm.left", "trunk.arm.left.forearm", "trunk.arm.left.forearm.hand", "trunk.arm.right", "trunk.arm.right.forearm", "trunk.arm.right.forearm.hand", "trunk.leg.left", "trunk.leg.left.shin", "trunk.leg.left.shin.foot", "trunk.leg.right", "trunk.leg.right.shin", "trunk.leg.right.shin.foot"], K => array.any(Ks, X => X == K)) and (\+ array.has_repeat(Ks))), Err(_) => false]))
    & all(P, humanoid_params, holds(leg_upper_m(P) >= 0.8 * leg_lower_m(P) and arm_upper_m(P) + arm_lower_m(P) >= 0.9 * leg_upper_m(P) and (leg_upper_m(P) + leg_lower_m(P) + foot_len_m(P) * 0.3) / (torso_length_m(P) + neck_length_m(P) + head_length_m(P)) >= 1.0 and (leg_upper_m(P) + leg_lower_m(P) + foot_len_m(P) * 0.3) / (torso_length_m(P) + neck_length_m(P) + head_length_m(P)) =< 1.8 and torso_width_m(P) >= 1.6 * torso_depth_m(P))
        => holds(case(grm.run(grm.family_input(Humanoid(P))), [Ok(A) => (Ks is array.map(segments(A), S => key(S)), array.len(Ks) == 17 and array.all(["trunk", "trunk.neck", "trunk.neck.head", "trunk.neck.head.ear.left", "trunk.neck.head.ear.right", "trunk.arm.left", "trunk.arm.left.forearm", "trunk.arm.left.forearm.hand", "trunk.arm.right", "trunk.arm.right.forearm", "trunk.arm.right.forearm.hand", "trunk.leg.left", "trunk.leg.left.shin", "trunk.leg.left.shin.foot", "trunk.leg.right", "trunk.leg.right.shin", "trunk.leg.right.shin.foot"], K => array.any(Ks, X => X == K)) and (\+ array.has_repeat(Ks))), Err(_) => false]))).
evidence := [concrete, sampled(gen.HumanoidParams, 500)].
```

#### AC-GRM-070.2 — Upright rest
- **Criterion:** For the default humanoid plan, the trunk axis is world +Y (`AC-GRM-004.2`) and, for both feet, the lowest point of the foot (the contact sphere of `03` §6, centred at the tail) is at `y = 0`: `min over the two Foot leaves of (tail.y - r_c)` (`03` §3, ADR-0298) is in `[-1e-12, 1e-12]` m. Approximate, tolerance 1e-12 m.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds((A is grm.artifacts("ref-humanoid-default"), Js is joints(articulation(A)), Ss is segments(A),
        Tr is vec3.sub(vec3.scale(length(array.get(Js, 0)), direction(array.get(Js, 0))), Vec3(0.0, length(array.get(Js, 0)), 0.0)),
        Fs is array.filter(array.range(0, array.len(Js)), I => ik(array.get(Ss, I)) == Foot()),
        f64.abs(x(Tr)) =< 1.0e-9 and f64.abs(y(Tr)) =< 1.0e-9 and f64.abs(z(Tr)) =< 1.0e-9
        and array.len(Fs) == 2
        and case(gen.ground_y(array.map(Fs, I => y(vec3.add(head(array.get(Js, I)), vec3.scale(length(array.get(Js, I)), direction(array.get(Js, I)))))), array.map(Fs, I => grm.r_c(extremity(array.get(Ss, I)), length_m(array.get(Ss, I))))),
                 [Some(M) => f64.abs(M) =< 1.0e-12, None() => false]))).
evidence := concrete.
```

### REQ-GRM-071 — Humanoid anatomical constraints
- **Statement:** Plans that violate H1 to H4 of §2.3 shall fail with `err:grm.param_relation_violated`, and plans that satisfy them shall pass.
- **Priority:** must

#### AC-GRM-071.1 — Constraint boundary cases
- **Criterion:** A plan with `leg_upper_m = 0.8 · leg_lower_m` passes H1, one with `0.79 · leg_lower_m` fails H1; likewise for H2 to H4 at their stated bounds. Exact.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? AC-GRM-071.1 gives the H1 boundary (0.8 passes, 0.79 fails) but says 'likewise for H2 to H4 at their stated bounds' without giving the failing values for H2 to H4 (H2 at 0.9, H3 at 1.0 and 1.8, H4 at 1.6). Reading A: the bound itself passes and a value just outside fails, with those outside values not stated by the text. Reading B: the failing values for H2 to H4 are to be fixed by the owner and listed. Which values should the block state for H2 to H4?

### REQ-GRM-072 — Quadruped template produces the keys of §3.2
- **Statement:** The quadruped template shall produce the keys of §3.2 with `foot_kind` selecting Paw or Hoof extremities.
- **Priority:** must

#### AC-GRM-072.1 — Key and extremity count
- **Criterion:** For the default quadruped plan there are 18 segments (1 trunk, 1 neck, 1 head, 2 ears, 1 tail, 6 fore leg, 6 hind leg), 4 Foot leaves, and 4 extremities of kind Paw, and every segment has a profile that passes S0 (R-PROF, TEST-GRM-101). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds((A is grm.artifacts("ref-quadruped-default"), Ss is segments(A),
        array.len(Ss) == 18
        and array.len(array.filter(Ss, S => ik(S) == Foot())) == 4
        and array.len(array.filter(Ss, S => case(extremity(S), [Some(Paw(_, _, _, _, _)) => true, _ => false]))) == 4
        and array.all(Ss, S => (Pr is profile(S),
            array.len(Pr) >= 2 and array.len(Pr) =< 8
            and t(array.get(Pr, 0)) == 0.0 and t(array.get(Pr, array.len(Pr) - 1)) == 1.0
            and array.all(array.range(1, array.len(Pr)), K => t(array.get(Pr, K - 1)) < t(array.get(Pr, K)))
            and array.all(Pr, X => 0.0005 =< ry_m(X) and ry_m(X) =< 1.0 and 0.0005 =< rz_m(X) and rz_m(X) =< 1.0))))).
evidence := concrete.
```

#### AC-GRM-072.2 — Hoof variant
- **Criterion:** With `foot_kind = Hoof`, every Foot leaf carries `Hoof` with the radius and height of §3.1 and no Paw is present. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(case(grm.run(grm.family_input(Quadruped(QuadrupedParams(0.60, 0.16, 0.13, 0.16, 35.0, 0.15, 0.055, 0.05, 0.35, 165.0, 0.20, 0.20, 0.21, 0.20, 0.05, 0.032, 0.85, 0.12, Hoof(), 4)))), [Ok(A) =>
            array.len(array.filter(segments(A), S => ik(S) == Foot())) == 4
            and array.all(array.filter(segments(A), S => ik(S) == Foot()), S => extremity(S) == Some(Hoof(0.7 * 0.032, 1.2 * 0.05)))
            and array.len(array.filter(segments(A), S => case(extremity(S), [Some(Paw(_, _, _, _, _)) => true, _ => false]))) == 0,
        Err(_) => false])).
evidence := concrete.
```

### REQ-GRM-073 — Quadruped anatomical constraints
- **Statement:** Plans violating Q1 to Q5 of §3.3 shall fail with `err:grm.param_relation_violated`.
- **Priority:** must

#### AC-GRM-073.1 — Reference set passes
- **Criterion:** The worked set of §3.4 passes all five constraints with the values listed in §3.4. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(0.21 + 0.20 >= 0.5 * 0.62
        and 0.22 + 0.21 >= 0.5 * 0.62
        and 0.032 =< 0.25 * 0.21 and 0.032 =< 0.25 * 0.22
        and f64.abs(0.85 - 0.12) >= 0.4
        and 0.17 >= 1.2 * 0.032 * 2.0
        and case(grm.run(grm.family_input(Quadruped(QuadrupedParams(0.62, 0.17, 0.14, 0.18, 30.0, 0.16, 0.060, 0.055, 0.38, 160.0, 0.21, 0.20, 0.22, 0.21, 0.055, 0.032, 0.85, 0.12, Paw(), 4)))), [Ok(_) => true, Err(_) => false])).
evidence := concrete.
```

### REQ-GRM-074 — Reference quadruped surface
- **Statement:** The worked patterned quadruped shall use the surface plan of §3.4 and produce the countershade and outline rules of §2.4 and §2.5 of `04`.
- **Priority:** must

#### AC-GRM-074.1 — Bindings select the intended copies
- **Criterion:** For the §3.4 set, binding 1 selects the trunk copy only, binding 2 selects the tail copy only, binding 3 selects the head copy only, and no leg copy receives a pattern feature. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := ["ref-quad-patterned"].
do := [grm.run("ref-quad-patterned")].
expect := [case(grm.run("ref-quad-patterned"), [Ok(A) => array.map(array.filter(array.range(0, array.len(segments(A))), I => grm.applied_binding_index(A, I) == Some(0)), I => key(array.get(segments(A), I))) == ["trunk"], Err(_) => false]),
          case(grm.run("ref-quad-patterned"), [Ok(A) => array.map(array.filter(array.range(0, array.len(segments(A))), I => grm.applied_binding_index(A, I) == Some(1)), I => key(array.get(segments(A), I))) == ["trunk.tail"], Err(_) => false]),
          case(grm.run("ref-quad-patterned"), [Ok(A) => array.map(array.filter(array.range(0, array.len(segments(A))), I => grm.applied_binding_index(A, I) == Some(2)), I => key(array.get(segments(A), I))) == ["trunk.neck.head"], Err(_) => false]),
          case(grm.run("ref-quad-patterned"), [Ok(A) => array.len(array.filter(array.range(0, array.len(segments(A))), I => case(role(array.get(segments(A), I)), [Limb() => true, _ => false]) and grm.applied_binding_index(A, I) == None())) == array.len(array.filter(segments(A), S => case(role(S), [Limb() => true, _ => false]))), Err(_) => false])].
```

#### AC-GRM-074.2 — Pattern mapping is subjective-checked
- **Criterion:** The rendered reference sheet of `10` §2 (`ref-quad-patterned`) shows the bars on the trunk and tail and the spots on the head in a sheet judged against the rubric of `10` §5, with the countershade visible on the belly. Subjective.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := [render("ref-quad-patterned", pixels_per_metre(32.0), zoom(1.0)), judge_against_rubric(["bars visible on trunk and tail only", "spots visible on head only", "belly visibly darker than back", "four legs separated at 1:1 at ppm 32"])].
expect := [answer_yes("bars visible on trunk and tail only"), answer_yes("spots visible on head only"), answer_yes("belly visibly darker than back"), answer_yes("four legs separated at 1:1 at ppm 32")].
```

#### AC-GRM-074.3 — Exact cell roles behind the sheet
- **Criterion:** The cell roles of the trunk, tail and head copies of the §3.4 set equal the values produced by `04` §3 for the stated bindings and phases, cell for cell. Exact.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := ["ref-quad-patterned"].
do := [grm.run("ref-quad-patterned")].
golden := reference_cell_roles("ref-quad-patterned", ["trunk", "trunk.tail", "trunk.neck.head"]).
tolerance := exact.
expect := [array.map(array.filter(surface(grm.artifacts("ref-quad-patterned")), Sf => key(Sf) == "trunk"), Sf => cells(Sf)) == golden_cells("trunk"), array.map(array.filter(surface(grm.artifacts("ref-quad-patterned")), Sf => key(Sf) == "trunk.tail"), Sf => cells(Sf)) == golden_cells("trunk.tail"), array.map(array.filter(surface(grm.artifacts("ref-quad-patterned")), Sf => key(Sf) == "trunk.neck.head"), Sf => cells(Sf)) == golden_cells("trunk.neck.head")].
```

### REQ-GRM-075 — Biped template
- **Statement:** The biped template shall produce the keys of §4.2 with the rules stated there.
- **Priority:** must

#### AC-GRM-075.1 — Key set and chains
- **Criterion:** For the default biped plan, the segment set equals §4.2, the leg and forelimb chains have three links each, and the forelimb pole sign is -1. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((A is grm.artifacts("ref-biped-default"), Sk is grm.skeleton(A), W is fk.world(Sk, pose.rest()), Js is joints(articulation(A)), Ss is segments(A),
        (Ks is array.map(segments(A), S => key(S)), array.len(Ks) == 16 and array.all(["trunk", "trunk.neck", "trunk.neck.head", "trunk.tail", "trunk.leg.left", "trunk.leg.left.shin", "trunk.leg.left.shin.foot", "trunk.leg.right", "trunk.leg.right.shin", "trunk.leg.right.shin.foot", "trunk.arm.left", "trunk.arm.left.forearm", "trunk.arm.left.forearm.hand", "trunk.arm.right", "trunk.arm.right.forearm", "trunk.arm.right.forearm.hand"], K => array.any(Ks, X => X == K)) and (\+ array.has_repeat(Ks)))
        and map.size(ik_chains(Sk)) == 4
        and array.all(map.values(ik_chains(Sk)), C => array.len(bones(C)) == 3)
        and array.len(array.filter(Ss, S => ik(S) == Foot())) == 2 and array.len(array.filter(Ss, S => ik(S) == Hand())) == 2
        and array.all(map.values(ik_chains(Sk)), C => (B0 is array.get(bones(C), 0),
            Leaf is array.get(array.filter(array.range(0, array.len(Js)), K => name(array.get(Js, K)) == name(C)), 0),
            ( ik(array.get(Ss, Leaf)) == Hand()
              -> vec3.dot(vec3.sub(position(pole(C)), ik.eval_tip(map.get(W, B0), length(map.get(bones(Sk), B0)))), Vec3(1.0, 0.0, 0.0)) =< 0.0
              ; true ))))).
evidence := concrete.
```

### REQ-GRM-076 — Biped anatomical constraints
- **Statement:** Plans violating B1 to B4 of §4.3 shall fail with `err:grm.param_relation_violated`.
- **Priority:** must

#### AC-GRM-076.1 — Boundary cases
- **Criterion:** A biped with `thigh_m + shin_m = 0.6 · body_length_m` passes B1; one with `0.59 · body_length_m` fails B1. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(case(grm.run(grm.family_input(Biped(BipedParams(0.5, 0.14, 0.10, 0.14, 40.0, 0.13, 0.05, 0.40, 170.0, 0.15, 0.15, 0.06, 0.016, 0.08, 0.06, 0.05, 0.45, 3)))), [Ok(_) => true, Err(_) => false])
        and grm.run(grm.family_input(Biped(BipedParams(0.5, 0.14, 0.10, 0.14, 40.0, 0.13, 0.05, 0.40, 170.0, 0.1475, 0.1475, 0.06, 0.016, 0.08, 0.06, 0.05, 0.45, 3)))) == Err("grm.param_relation_violated")).
evidence := concrete.
```

### REQ-GRM-077 — Family parameters declared in ParamRow form
- **Statement:** Every numeric field of the three mammal parameter types shall be declared with a name, unit, minimum, default and maximum that match the tables of §2.1, §3.1 and §4.1, with the default inside the range.
- **Priority:** must

#### AC-GRM-077.1 — Declaration tables match the types
- **Criterion:** Each field of `HumanoidParams`, `QuadrupedParams` and `BipedParams` has exactly one `ParamRow` row, the row's name, unit, min, default and max equal the table, its jitter is 0, and the default lies in `[min, max]`. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(["HumanoidParams", "QuadrupedParams", "BipedParams"], T => (Rows is grm.param_rows(T), Tbl is grm.table_rows(T),
        array.map(Rows, X => name(X)) == array.map(grm.type_fields(T), F => name(F))
        and array.len(Rows) == array.len(Tbl)
        and array.all(array.range(0, array.len(Rows)), I => (X is array.get(Rows, I), Y is array.get(Tbl, I),
            name(X) == name(Y) and unit(X) == unit(Y) and min(X) == min(Y) and default(X) == default(Y) and max(X) == max(Y)
            and jitter(X) == 0.0 and min(X) =< default(X) and default(X) =< max(X)))))).
evidence := static("the ParamRow declarations of the three mammal parameter types against the tables of 05 sections 2.1, 3.1 and 4.1").
```

---

## 7. Invariants

### INV-GRM-009 — Mammal templates use fixed keys
- **Statement:** Every key produced by a mammal template is one of the keys listed in §2.2, §3.2 or §4.2, with the side element added only by mirroring.
- **Verification:** property

```formal
statement := all(In, grammar_input, holds(case(family(plan(In)), [
        Humanoid(_) => case(grm.run(In), [Ok(A) => array.all(segments(A), S => array.any(["trunk", "trunk.neck", "trunk.neck.head", "trunk.neck.head.ear.left", "trunk.neck.head.ear.right", "trunk.arm.left", "trunk.arm.left.forearm", "trunk.arm.left.forearm.hand", "trunk.arm.right", "trunk.arm.right.forearm", "trunk.arm.right.forearm.hand", "trunk.leg.left", "trunk.leg.left.shin", "trunk.leg.left.shin.foot", "trunk.leg.right", "trunk.leg.right.shin", "trunk.leg.right.shin.foot"], K => K == key(S))), Err(_) => true]),
        Quadruped(_) => case(grm.run(In), [Ok(A) => array.all(segments(A), S => array.any(["trunk", "trunk.neck", "trunk.neck.head", "trunk.neck.head.ear.left", "trunk.neck.head.ear.right", "trunk.tail", "trunk.leg_front.left", "trunk.leg_front.left.shin", "trunk.leg_front.left.shin.foot", "trunk.leg_front.right", "trunk.leg_front.right.shin", "trunk.leg_front.right.shin.foot", "trunk.leg_hind.left", "trunk.leg_hind.left.shin", "trunk.leg_hind.left.shin.foot", "trunk.leg_hind.right", "trunk.leg_hind.right.shin", "trunk.leg_hind.right.shin.foot"], K => K == key(S))), Err(_) => true]),
        Biped(_) => case(grm.run(In), [Ok(A) => array.all(segments(A), S => array.any(["trunk", "trunk.neck", "trunk.neck.head", "trunk.tail", "trunk.leg.left", "trunk.leg.left.shin", "trunk.leg.left.shin.foot", "trunk.leg.right", "trunk.leg.right.shin", "trunk.leg.right.shin.foot", "trunk.arm.left", "trunk.arm.left.forearm", "trunk.arm.left.forearm.hand", "trunk.arm.right", "trunk.arm.right.forearm", "trunk.arm.right.forearm.hand"], K => K == key(S))), Err(_) => true]),
        _ => true]))).
evidence := universal.
```

---

## 8. Terms

- **Pole sign** (`term:pole-sign`): The sign of the forward projection that orients an IK pole target; +1 for knees, -1 for elbows (`03` §7.4).

## 9. Decisions

- Templates express upright bodies by `root_pitch` and not by a second body frame (ADR-0281).
