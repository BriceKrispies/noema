# 06 — Other animal families: bird, fish, insect and reptile

Owner: GRM. Family templates of `01` §2.4 for the four remaining animal families. Conventions, the
`ParamRow` declaration form and the mirror, chain and extremity rules are those of `05` §1 and `01`.
Feathers and reptile scales are ART `Scales` patterns bound to regions (`04` §2.3); GRM defines no
pattern kind for them.

Every template is a pure function of its parameters (`01` §2.4) and produces only the keys listed here.
Lengths are metres; angles are degrees in plan fields.

---

## 1. Bird

Horizontal body, `root_pitch = 0`. Covers perching and flying birds. The wings form a Wing chain
(`01` §3.3) with no IK; the legs are 3-link IK chains with Foot leaves whose extremity is `Tarsus`.

### 1.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `body_length_m` | m | 0.06 | 0.18 | 0.80 | Trunk length |
| `body_depth_m` | m | 0.03 | 0.08 | 0.40 | Trunk height |
| `body_width_m` | m | 0.03 | 0.06 | 0.30 | Trunk width |
| `neck_length_m` | m | 0.02 | 0.06 | 0.30 | Neck |
| `neck_bend_deg` | deg | 0 | 40 | 90 | Neck rest bend, positive is up |
| `head_length_m` | m | 0.02 | 0.05 | 0.20 | Head |
| `head_radius_m` | m | 0.01 | 0.03 | 0.12 | Head radius |
| `beak_len_m` | m | 0.005 | 0.03 | 0.15 | Beak length, extremity of the head |
| `beak_depth_m` | m | 0.002 | 0.01 | 0.06 | Beak base radius |
| `wing_len_m` | m | 0.03 | 0.12 | 0.50 | Wing length, root to tip |
| `wing_bend_deg` | deg | 0 | 60 | 120 | Wing rest bend, 90 is straight up |
| `wing_span_deg` | deg | 10 | 40 | 180 | Span of the wing-tip fan |
| `wing_feathers` | count | 1 | 6 | 12 | Feathers on the wing-tip fan |
| `wing_attach_t` | 1 | 0.5 | 0.75 | 0.9 | Wing root along the trunk |
| `leg_upper_m` | m | 0.02 | 0.05 | 0.40 | Thigh |
| `leg_lower_m` | m | 0.02 | 0.05 | 0.40 | Shin |
| `foot_len_m` | m | 0.01 | 0.03 | 0.15 | Foot |
| `claws` | count | 0 | 2 | 2 | Claws of the Tarsus |
| `tail_len_m` | m | 0.02 | 0.07 | 0.30 | Tail |
| `tail_bend_deg` | deg | 90 | 170 | 180 | Tail rest bend |
| `tail_feathers` | count | 1 | 5 | 32 | Feathers of the tail fan |
| `tail_span_deg` | deg | 1 | 30 | 180 | Span of the tail fan |
| `tail_feather_len_m` | m | 0.005 | 0.03 | 0.20 | Tail feather length |

### type:BirdParams

- **Owner:** GRM

The parameter fields of the bird family, one field per row of the table of §1.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`).

```rust
pub struct BirdParams {
    pub body_length_m: f64,
    pub body_depth_m: f64,
    pub body_width_m: f64,
    pub neck_length_m: f64,
    pub neck_bend_deg: f64,
    pub head_length_m: f64,
    pub head_radius_m: f64,
    pub beak_len_m: f64,
    pub beak_depth_m: f64,
    pub wing_len_m: f64,
    pub wing_bend_deg: f64,
    pub wing_span_deg: f64,
    pub wing_feathers: u8,
    pub wing_attach_t: f64,
    pub leg_upper_m: f64,
    pub leg_lower_m: f64,
    pub foot_len_m: f64,
    pub claws: u8,
    pub tail_len_m: f64,
    pub tail_bend_deg: f64,
    pub tail_feathers: u8,
    pub tail_span_deg: f64,
    pub tail_feather_len_m: f64,
}
```

### 1.2 Template

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset | Bend | IK | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `body_length_m` | root | 0 | 0 | None | none | `PROF_TRUNK(body_depth_m, body_width_m)` |
| `trunk.neck` | Neck | None | `neck_length_m` | 1.0 | 0 | `neck_bend_deg` | None | none | `PROF_TAPER(0.5 · head_radius_m)` |
| `trunk.neck.head` | Head | None | `head_length_m` | 1.0 | 0 | 0 | None | `Beak { len_m = beak_len_m, depth_m = beak_depth_m }` | `PROF_HEAD(head_radius_m)` |
| `trunk.wing` | Wing | Bilateral | `0.6 · wing_len_m` | `wing_attach_t` | `[0, body_depth_m · 0.3, z_side(wing_attach_t)]` | `wing_bend_deg` | None (chain class) | none | `PROF_TAPER(0.1 · wing_len_m)` |
| `trunk.wing.hand` | Wing | inherits | `0.4 · wing_len_m` | 1.0 | 0 | 0 | None | `Fan { feathers = wing_feathers, span_deg = wing_span_deg, feather_len_m = 0.4 · wing_len_m }` | `PROF_TAPER(0.1 · wing_len_m)` |
| `trunk.leg` | Limb | Bilateral | `leg_upper_m` | 0.5 | `[0, -body_depth_m · 0.4, z_side(0.5)]` | -90 | None | none | `PROF_LIMB(0.15 · leg_upper_m)` |
| `trunk.leg.shin` | Limb | inherits | `leg_lower_m` | 1.0 | 0 | 0 | None | none | `PROF_TAPER(0.12 · leg_upper_m)` |
| `trunk.leg.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 90 | Foot | `Tarsus { claws = claws, claw_len_m = 0.3 · foot_len_m }` | `PROF_TAPER(0.12 · leg_upper_m)` |
| `trunk.tail` | Tail | None | `tail_len_m` | 0.0 | 0 | `tail_bend_deg` | None | `Fan { feathers = tail_feathers, span_deg = tail_span_deg, feather_len_m = tail_feather_len_m }` | `PROF_TAIL(0.12 · tail_len_m)` |

`z_side(t)` is `0.9 · body_width_m / 2 · s(t)` as in `05` §3.2. The wing is a Wing chain of two links
(`trunk.wing`, `trunk.wing.hand`); it has no IK role and therefore no `PlanLimb` (`03` §7.1). A Foot leaf
with a `Tarsus` extremity has the contact radius `max(shank radius, 0.3 · claw_len_m)` of `04` §5.4 (ADR-0298),
so its foot sphere and its ground contribution are those of §3 and §6 of `03`.

The trunk uses `PROF_TRUNK` with `body_depth_m` and `body_width_m`. The legs use radius `0.15 · leg_upper_m`
for the thigh and `0.12 · leg_upper_m` for the shin and foot, as the profile column gives.

Surface feathers: the surface plan binds ART `Scales` patterns to the wing and tail regions (`04` §2.3).
The default bird has no bindings; the rendered feathering is a parameter of the art direction preset
and of the surface plan, not of the template.

### 1.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| BI1 | `wing_len_m <= 1.5 · body_length_m` | `err:grm.param_relation_violated` |
| BI2 | `tail_len_m <= body_length_m` | `err:grm.param_relation_violated` |
| BI3 | `neck_length_m + head_length_m <= 1.2 · body_length_m` | `err:grm.param_relation_violated` |
| BI4 | `body_width_m <= body_depth_m` (birds are laterally thinner than tall in their trunk) | `err:grm.param_relation_violated` |

---

## 2. Fish

Horizontal body, `root_pitch = 0`, no limbs and no IK. Fish have a trunk that carries the head, one
dorsal fin, one anal fin, a pair of pectoral fins and a caudal (tail) fin. The head is part of the trunk
(no separate head segment).

### 2.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `body_length_m` | m | 0.02 | 0.12 | 1.00 | Trunk length |
| `body_depth_m` | m | 0.01 | 0.04 | 0.40 | Body height |
| `body_width_m` | m | 0.005 | 0.02 | 0.20 | Body width |
| `fin_len_m` | m | 0.005 | 0.03 | 0.30 | Dorsal and anal fin length |
| `pectoral_len_m` | m | 0.005 | 0.02 | 0.25 | Pectoral fin length |
| `caudal_len_m` | m | 0.005 | 0.035 | 0.40 | Caudal fin length |
| `fin_rays` | count | 3 | 8 | 24 | Rays of the dorsal and anal fins |
| `caudal_rays` | count | 3 | 12 | 24 | Rays of the caudal fin |
| `pectoral_t` | 1 | 0.1 | 0.25 | 0.4 | Pectoral fin root along the trunk |
| `dorsal_t` | 1 | 0.2 | 0.4 | 0.6 | Dorsal fin root along the trunk |
| `anal_t` | 1 | 0.6 | 0.75 | 0.9 | Anal fin root along the trunk |

### type:FishParams

- **Owner:** GRM

The parameter fields of the fish family, one field per row of the table of §2.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`).

```rust
pub struct FishParams {
    pub body_length_m: f64,
    pub body_depth_m: f64,
    pub body_width_m: f64,
    pub fin_len_m: f64,
    pub pectoral_len_m: f64,
    pub caudal_len_m: f64,
    pub fin_rays: u8,
    pub caudal_rays: u8,
    pub pectoral_t: f64,
    pub dorsal_t: f64,
    pub anal_t: f64,
}
```

### 2.2 Template

Fish trunk profile (rule R-PROF, its own named profile): scales `[0.15, 0.7, 1.0, 0.8, 0.2]` at
`t = [0.0, 0.25, 0.5, 0.8, 1.0]`, with `ry = body_depth_m/2` and `rz = body_width_m/2` (`05` §1 rule 2
with these scales). The fins use `PROF_TAPER` of their own lengths, as the table's profile column gives.

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset | Splay | Bend | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `body_length_m` | root | 0 | 0 | 0 | none | fish trunk profile (below) |
| `trunk.fin_dorsal` | Fin | None | `fin_len_m` | `dorsal_t` | `[0, 0.8 · body_depth_m/2, 0]` | 0 | 90 | `FinRays { rays = fin_rays, ray_len_m = 0.8 · fin_len_m }` | `PROF_TAPER(0.1 · fin_len_m)` |
| `trunk.fin_anal` | Fin | None | `fin_len_m` | `anal_t` | `[0, -0.8 · body_depth_m/2, 0]` | 0 | -90 | `FinRays { rays = fin_rays, ray_len_m = 0.8 · fin_len_m }` | `PROF_TAPER(0.1 · fin_len_m)` |
| `trunk.fin_pectoral` | Fin | Bilateral | `pectoral_len_m` | `pectoral_t` | `[0, 0, 0.9 · body_width_m/2]` | -90 (right) | -90 | `FinRays { rays = 6, ray_len_m = 0.8 · pectoral_len_m }` | `PROF_TAPER(0.1 · pectoral_len_m)` |
| `trunk.tail` | Tail | None | `caudal_len_m` | 1.0 | 0 | 0 | 180 | `FinRays { rays = caudal_rays, ray_len_m = 0.9 · caudal_len_m }` | `PROF_TAPER(0.1 · caudal_len_m)` |

The pectoral right copy has splay `-90` so that its rest direction is `+Z` (`(cos b, sin b cos s, sin b
sin s)` with `b = -90`, `s = -90` gives `(0, 0, 1)`); the mirror rule gives the left copy splay `+90`,
direction `-Z`. Fin rays are in the XY plane for the dorsal, anal and caudal fins, so the caudal fin is
vertical.

Fish have no IK and no chain, so S8 produces no chain and no pole. The ground rule is the tails rule of
`03` §3 (the lowest bone tail touches `y = 0`).

### 2.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| FI1 | `fin_len_m <= body_length_m` and `caudal_len_m <= body_length_m` | `err:grm.param_relation_violated` |
| FI2 | `pectoral_t < dorsal_t < anal_t` | `err:grm.param_relation_violated` |
| FI3 | `body_width_m <= body_depth_m` (fish are compressed sideways) | `err:grm.param_relation_violated` |

---

## 3. Insect

Horizontal body, `root_pitch = 0`. Three body segments: thorax (the body root), a head and an
abdomen. The legs are `leg_pairs` pairs spread along the thorax, each a 3-link IK chain with a Foot
leaf. Antennae are Antenna chains with no IK.

### 3.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `thorax_len_m` | m | 0.01 | 0.05 | 0.30 | Thorax |
| `thorax_depth_m` | m | 0.01 | 0.04 | 0.25 | Thorax height |
| `thorax_width_m` | m | 0.01 | 0.04 | 0.25 | Thorax width |
| `head_len_m` | m | 0.01 | 0.03 | 0.20 | Head |
| `abdomen_len_m` | m | 0.01 | 0.09 | 0.60 | Abdomen |
| `abdomen_radius_m` | m | 0.005 | 0.02 | 0.25 | Abdomen radius |
| `antenna_len_m` | m | 0.005 | 0.05 | 0.30 | Antenna length |
| `leg_pairs` | count | 1 | 3 | 4 | Leg pairs, one leg on each side per pair |
| `leg_upper_m` | m | 0.005 | 0.03 | 0.20 | Femur |
| `leg_shin_m` | m | 0.005 | 0.035 | 0.20 | Tibia |
| `leg_foot_m` | m | 0.005 | 0.03 | 0.15 | Tarsus, with a Tip extremity |
| `leg_splay_deg` | deg | 0 | 40 | 90 | Outward splay of the legs |

### type:InsectParams

- **Owner:** GRM

The parameter fields of the insect family, one field per row of the table of §3.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`).

```rust
pub struct InsectParams {
    pub thorax_len_m: f64,
    pub thorax_depth_m: f64,
    pub thorax_width_m: f64,
    pub head_len_m: f64,
    pub abdomen_len_m: f64,
    pub abdomen_radius_m: f64,
    pub antenna_len_m: f64,
    pub leg_pairs: u8,
    pub leg_upper_m: f64,
    pub leg_shin_m: f64,
    pub leg_foot_m: f64,
    pub leg_splay_deg: f64,
}
```

### 3.2 Template

| Key (after mirror) | Role | Mirror | Count | Attach `t` | Attach offset `[x, y, z]` | Length (m) | Spread | Splay | Bend | IK | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `thorax` | **Trunk** (the root) | None | 1 | root | 0 | `thorax_len_m` | None | 0 | 0 | None | none | `PROF_TRUNK(thorax_depth_m, thorax_width_m)` |
| `thorax.head` | Head | None | 1 | 1.0 | `[0, 0, 0]` | `head_len_m` | None | 0 | 0 | None | none | `PROF_TAPER(0.5 · thorax_depth_m)` |
| `thorax.antenna` | Antenna | Bilateral | 1 | 1.0 | `[0, 0, 0.25 · thorax_width_m]` | `0.6 · antenna_len_m` | None | 0 | 60 | None (chain class) | none | `PROF_TAPER(0.05 · antenna_len_m)` |
| `thorax.antenna.tip` | Antenna | inherits | 1 | 1.0 | `[0, 0, 0]` | `0.4 · antenna_len_m` | None | 0 | 0 | None | `Tip { radius_m = 0.001 }` | `PROF_TIP(0.05 · antenna_len_m)` |
| `thorax.abdomen` | Abdomen | None | 1 | 0.0 | `[0, 0, 0]` | `abdomen_len_m` | None | 0 | 180 | None | none | `PROF_TAPER(abdomen_radius_m)` |
| `thorax.leg` | Limb | Bilateral | `leg_pairs` | `Along { t0 = 0.1, t1 = 0.9 }` (§3.2 leg rule) | `[0, -thorax_depth_m · 0.3, 0.9 · thorax_width_m / 2]` | `leg_upper_m` | `Along { t0 = 0.1, t1 = 0.9 }` | `-leg_splay_deg` (right) | -90 | None | none | `PROF_TAPER(0.15 · leg_upper_m)` |
| `thorax.leg.shin` | Limb | inherits | 1 | 1.0 | `[0, 0, 0]` | `leg_shin_m` | None | 0 | 0 | None | none | `PROF_TAPER(0.12 · leg_shin_m)` |
| `thorax.leg.shin.foot` | Limb | inherits | 1 | 1.0 | `[0, 0, 0]` | `leg_foot_m` | None | 0 | 90 | Foot | `Tip { radius_m = 0.3 · leg_foot_m }` | `PROF_TIP(0.1 · leg_foot_m)` |

**Attachment rules (insect).**

- The head's base is the thorax tip: `t = 1.0` and offset `0`, so the head base equals the thorax tip
  point (AC-GRM-092.4).
- The antenna's base is the thorax tip plus the offset `[0, 0, 0.25 · thorax_width_m]` for the right
  copy (`z > 0`, R-MIR), and `[0, 0, -0.25 · thorax_width_m]` for the left copy by the mirror rule. Both
  antenna bases lie on the thorax tip plane, `0.25 · thorax_width_m` to either side of the head base.
- The abdomen attaches at the thorax base, `t = 0.0`, and bends by `180` so it points backward.
- `thorax.antenna.tip` and `thorax.leg.shin` and `thorax.leg.shin.foot` are chain links, so each has
  `t = 1.0` and a zero offset (INV-GRM-001).
- The body root is `Trunk`, as `01` REQ-GRM-017 requires. The role `Thorax` is used by no insect copy.

The leg rule: the spec has `count = leg_pairs` and `Mirror::Bilateral`, so there are `2 · leg_pairs` leg
roots, with ordinals `0..leg_pairs-1` under each side (`01` §3.5). Their attach `t` values are
`0.1 + 0.8 · i / (leg_pairs - 1)` (REQ-GRM-012 of `01`); for `leg_pairs = 1` the single leg is at `t = 0.1`.
Right legs have splay `-leg_splay_deg` and left legs `+leg_splay_deg` by the mirror rule.

The antenna's `Antenna` links form a chain without IK (`03` §7.1).

### 3.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| IN1 | `abdomen_len_m <= 4 · thorax_len_m` | `err:grm.param_relation_violated` |
| IN2 | `antenna_len_m <= 2 · head_len_m + thorax_len_m` | `err:grm.param_relation_violated` |
| IN3 | `leg_upper_m + leg_shin_m + leg_foot_m >= 0.8 · thorax_depth_m` (legs reach the ground from the thorax) | `err:grm.param_relation_violated` |

The leg-pair count is limited by its range (`leg_pairs` in 1..=4, `err:grm.param_out_of_range`). The
default insect has 6 legs; `leg_pairs = 3` is the default hexapod.

---

## 4. Reptile

Horizontal body, `root_pitch = 0`, sprawling limbs with 3-link IK chains. The tail is a tapering
Tail. The trunk profile is flatter than a mammal's (widths are larger than depths).

### 4.1 Parameters

| Field | Unit | Min | Default | Max | Meaning |
|---|---|---|---|---|---|
| `body_length_m` | m | 0.10 | 0.50 | 3.00 | Trunk length |
| `body_depth_m` | m | 0.02 | 0.07 | 0.50 | Trunk height |
| `body_width_m` | m | 0.02 | 0.09 | 0.50 | Trunk width |
| `neck_length_m` | m | 0.02 | 0.08 | 0.40 | Neck |
| `neck_bend_deg` | deg | -30 | 10 | 60 | Neck rest bend |
| `head_length_m` | m | 0.03 | 0.10 | 0.40 | Head |
| `head_radius_m` | m | 0.01 | 0.04 | 0.20 | Head radius |
| `tail_len_m` | m | 0.05 | 0.45 | 2.00 | Tail |
| `tail_radius_m` | m | 0.005 | 0.03 | 0.20 | Tail radius at its base |
| `tail_bend_deg` | deg | 120 | 175 | 180 | Tail rest bend |
| `limb_upper_m` | m | 0.02 | 0.12 | 0.50 | Upper limb |
| `limb_lower_m` | m | 0.02 | 0.12 | 0.50 | Lower limb |
| `foot_len_m` | m | 0.01 | 0.06 | 0.30 | Foot, with five toes |
| `limb_bend_deg` | deg | -90 | -70 | -30 | Upper-limb rest bend (down and forward) |
| `limb_splay_deg` | deg | 0 | 50 | 90 | Outward splay of the limbs |
| `fore_t` | 1 | 0.1 | 0.22 | 0.4 | Forelimb root along the trunk |
| `hind_t` | 1 | 0.6 | 0.78 | 0.9 | Hind limb root along the trunk |

### type:ReptileParams

- **Owner:** GRM

The parameter fields of the reptile family, one field per row of the table of §4.1 and in its order. A `m`, `deg` or `1` row is an `f64`, a `count` row is a `u8` (the counts of `Extremity` are `u8`).

```rust
pub struct ReptileParams {
    pub body_length_m: f64,
    pub body_depth_m: f64,
    pub body_width_m: f64,
    pub neck_length_m: f64,
    pub neck_bend_deg: f64,
    pub head_length_m: f64,
    pub head_radius_m: f64,
    pub tail_len_m: f64,
    pub tail_radius_m: f64,
    pub tail_bend_deg: f64,
    pub limb_upper_m: f64,
    pub limb_lower_m: f64,
    pub foot_len_m: f64,
    pub limb_bend_deg: f64,
    pub limb_splay_deg: f64,
    pub fore_t: f64,
    pub hind_t: f64,
}
```

### 4.2 Template

| Key (after mirror) | Role | Mirror | Length (m) | Attach `t` | Attach offset | Splay | Bend | IK | Extremity | Profile (R-PROF) |
|---|---|---|---|---|---|---|---|---|---|---|
| `trunk` | Trunk | None | `body_length_m` | root | 0 | 0 | 0 | None | none | `PROF_TRUNK(body_depth_m, body_width_m)` |
| `trunk.neck` | Neck | None | `neck_length_m` | 1.0 | 0 | 0 | `neck_bend_deg` | None | none | `PROF_TAPER(0.5 · head_radius_m)` |
| `trunk.neck.head` | Head | None | `head_length_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_HEAD(head_radius_m)` |
| `trunk.tail` | Tail | None | `tail_len_m` | 0.0 | 0 | 0 | `tail_bend_deg` | None | none | `Tail profile (below)` |
| `trunk.fore` | Limb | Bilateral | `limb_upper_m` | `fore_t` | `[0, -body_depth_m · 0.3, z_side(fore_t)]` | `-limb_splay_deg` (right; `+` on the left by the mirror rule) | `limb_bend_deg` | None | none | `PROF_LIMB(0.25 · limb_upper_m)` |
| `trunk.fore.shin` | Limb | inherits | `limb_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(0.2 · limb_lower_m)` |
| `trunk.fore.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Paw { toes = 5, ... }` (`05` §3.2 rules) | `PROF_TAPER(0.2 · limb_lower_m)` |
| `trunk.hind` | Limb | Bilateral | `limb_upper_m` | `hind_t` | `[0, -body_depth_m · 0.3, z_side(hind_t)]` | `-limb_splay_deg` (right) | `limb_bend_deg` | None | none | `PROF_LIMB(0.25 · limb_upper_m)` |
| `trunk.hind.shin` | Limb | inherits | `limb_lower_m` | 1.0 | 0 | 0 | 0 | None | none | `PROF_LIMB(0.2 · limb_lower_m)` |
| `trunk.hind.shin.foot` | Limb | inherits | `foot_len_m` | 1.0 | 0 | 0 | 90 | Foot | `Paw { toes = 5, ... }` | `PROF_TAPER(0.2 · limb_lower_m)` |

The rule for `Paw` on reptile feet is that of `05` §3.2 with `toes = 5`, and its `r` is `0.2 · limb_lower_m`.
The sprawl follows from the splay. The right upper limb's direction is `(cos b, sin b cos s, sin b sin s)`
with `b = limb_bend_deg` and `s = -limb_splay_deg` (the right side has a negative splay, `01` §3.2
convention). For the defaults `b = -70` and `s = -50` it is `(0.342, -0.604, 0.720)`: forward (positive X),
down (negative Y), and to the right (positive Z).

Tail profile: `PROF_TAIL`-like stations, with `tail_radius_m` as the base radius: `[(0.0, 1.0), (0.4, 0.8),
(0.8, 0.4), (1.0, 0.15)]` times `tail_radius_m` for both `ry` and `rz`. This is the reptile's own profile
and is listed here so that every segment has one (R-PROF).

Scales: the reptile surface uses ART `Scales` patterns bound to the trunk (`04` §2.3). The template does not
bind them.

### 4.3 Anatomical constraints

| Id | Rule | Error |
|---|---|---|
| RP1 | `tail_len_m <= 4 · body_length_m` | `err:grm.param_relation_violated` |
| RP2 | `limb_upper_m + limb_lower_m >= 0.3 · body_length_m` | `err:grm.param_relation_violated` |
| RP3 | `fore_t < hind_t` | `err:grm.param_relation_violated` |
| RP4 | `body_width_m >= body_depth_m` (sprawling trunk) | `err:grm.param_relation_violated` |

---

## 5. Requirements

### REQ-GRM-090 — Bird template
- **Statement:** The bird template shall produce the keys of §1.2 with the Wing chain, the Tarsus extremities and the Fan tail of §1.2.
- **Priority:** must

#### AC-GRM-090.1 — Bird key set and chains
- **Criterion:** For the default bird, the expanded set has 14 copies: trunk, neck, head (3); two wings and two wing hands (4); two legs, two shins and two feet (6); one tail (1). The two legs each form one 3-link IK chain, the two wings form Wing chains with no IK chain, and no Wing copy has an IK role. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.len(segments(grm.artifacts(grm.fixture("ref-bird-default")))) == 14
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Trunk") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Neck") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Head") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Wing" and depth(S) == 1) == 2
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Wing" and depth(S) == 2) == 2
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Limb" and depth(S) == 1) == 2
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Limb" and depth(S) == 2) == 2
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Limb" and depth(S) == 3) == 2
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Tail") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(ik(S)) \== "None") == 2
        and array.all(array.filter(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(ik(S)) \== "None"),
                S => array.count(segments(grm.artifacts(grm.fixture("ref-bird-default"))), T => chain_root(T) == chain_root(S)) == 3)
        and array.len(array.dedup(array.map(array.filter(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Wing"), S => chain_root(S)))) == 2
        and array.all(array.filter(segments(grm.artifacts(grm.fixture("ref-bird-default"))), S => variant_name(role(S)) == "Wing"), S => variant_name(ik(S)) == "None")).
evidence := concrete.
```

#### AC-GRM-090.2 — Bird constraints
- **Criterion:** Plans violating BI1 to BI4 fail with `err:grm.param_relation_violated`; the default plan passes. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, family_params,
        holds(variant_name(F) == "Bird"
              and (wing_len_m(F) > 1.5 * body_length_m(F)
                   or tail_len_m(F) > body_length_m(F)
                   or neck_length_m(F) + head_length_m(F) > 1.2 * body_length_m(F)
                   or body_width_m(F) > body_depth_m(F)))
        => holds(array.any(grm.s0_diagnostics(grm.family_plan(F)), D => grm.code_name(D) == "ParamRelationViolated")))
    & holds(array.all(grm.s0_diagnostics(plan(grm.fixture("ref-bird-default"))), D => variant_name(severity(D)) \== "Error")).
evidence := [universal, concrete].
```

### REQ-GRM-091 — Fish template
- **Statement:** The fish template shall produce the keys of §2.2 with no IK chain, with the pectoral splay and bend of §2.2.
- **Priority:** must

#### AC-GRM-091.1 — Fish key set and no IK
- **Criterion:** For the default fish, the segments are `trunk`, `trunk.fin_dorsal`, `trunk.fin_anal`, the two `trunk.fin_pectoral` copies and `trunk.tail`, and no joint of `articulation` carries a `PlanLimb` (`03` §7.1, `02` §1). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(array.len(segments(grm.artifacts(grm.fixture("ref-fish-default")))) == 6
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_dorsal") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_anal") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_pectoral.right") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_pectoral.left") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.tail") == 1
        and array.all(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), J => variant_name(limb(J)) == "None")).
evidence := concrete.
```

#### AC-GRM-091.2 — Pectoral directions
- **Criterion:** The right pectoral copy's bone direction is `(0, 0, 1)` within `1e-12` and the left is `(0, 0, -1)` within `1e-12`. Approximate, tolerance 1e-12.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_pectoral.right") == 1
        and array.count(segments(grm.artifacts(grm.fixture("ref-fish-default"))), S => key(S) == "trunk.fin_pectoral.left") == 1
        and array.all(array.map(I =>
              ( key(array.get(segments(grm.artifacts(grm.fixture("ref-fish-default"))), I)) == "trunk.fin_pectoral.right"
                    -> f64.abs(x(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I)))) =< 1.0e-12
                       and f64.abs(y(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I)))) =< 1.0e-12
                       and f64.abs(z(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I))) - 1.0) =< 1.0e-12
              ; ( key(array.get(segments(grm.artifacts(grm.fixture("ref-fish-default"))), I)) == "trunk.fin_pectoral.left"
                    -> f64.abs(x(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I)))) =< 1.0e-12
                       and f64.abs(y(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I)))) =< 1.0e-12
                       and f64.abs(z(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-fish-default")))), I))) - f64.neg(1.0)) =< 1.0e-12
                ; true ) ), array.range(0, array.len(segments(grm.artifacts(grm.fixture("ref-fish-default")))))), B => B)).
evidence := concrete.
```

#### AC-GRM-091.3 — Fish constraints
- **Criterion:** Plans violating FI1 to FI3 fail with `err:grm.param_relation_violated`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, family_params,
        holds(variant_name(F) == "Fish"
              and (fin_len_m(F) > body_length_m(F)
                   or caudal_len_m(F) > body_length_m(F)
                   or pectoral_t(F) >= dorsal_t(F)
                   or dorsal_t(F) >= anal_t(F)
                   or body_width_m(F) > body_depth_m(F)))
        => holds(array.any(grm.s0_diagnostics(grm.family_plan(F)), D => grm.code_name(D) == "ParamRelationViolated"))).
evidence := universal.
```

### REQ-GRM-092 — Insect template and leg spread
- **Statement:** The insect template shall place `leg_pairs` legs on each side at the attach values of §3.2 and shall give every leg a 3-link IK chain.
- **Priority:** must

#### AC-GRM-092.1 — Leg count and placement
- **Criterion:** For each `leg_pairs` in 1..=4, the expanded set has `2 · leg_pairs` femur copies, the attach `t` values equal `0.1 + 0.8 · i / (leg_pairs - 1)` (or `0.1` when `leg_pairs = 1`) within `1e-12`, and `2 · leg_pairs` IK chains exist. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(L, u8,
        holds(1 =< L and L =< 4)
        => holds(array.len(array.filter(grm.expand(grm.template(Insect(grm.insect_with_leg_pairs(L)))), S => variant_name(role(S)) == "Limb" and depth(S) == 1)) == 2 * L
                 and array.count(grm.expand(grm.template(Insect(grm.insect_with_leg_pairs(L)))), S => variant_name(ik(S)) \== "None") == 2 * L
                 and array.all(array.filter(grm.expand(grm.template(Insect(grm.insect_with_leg_pairs(L)))), S => variant_name(role(S)) == "Limb" and depth(S) == 1), S => f64.abs(attach_t(S)
                       - ( L == 1 -> 0.1 ; 0.1 + 0.8 * f64.of_int(ordinal(S)) / f64.of_int(L - 1))) =< 1.0e-12))).
evidence := exhaustive.
```

#### AC-GRM-092.2 — Splay signs
- **Criterion:** Every right femur has splay `-leg_splay_deg` and every left femur has splay `+leg_splay_deg`, exactly. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, insect_params,
        holds(array.all(array.filter(grm.expand(grm.template(Insect(F))), S => variant_name(role(S)) == "Limb" and depth(S) == 1 and variant_name(side(S)) == "Right"),
                  S => splay_rad(S) == grm.deg_to_rad(f64.neg(leg_splay_deg(F))))
              and array.all(array.filter(grm.expand(grm.template(Insect(F))), S => variant_name(role(S)) == "Limb" and depth(S) == 1 and variant_name(side(S)) == "Left"),
                  S => splay_rad(S) == grm.deg_to_rad(leg_splay_deg(F))))).
evidence := universal.
```

#### AC-GRM-092.3 — Insect constraints
- **Criterion:** Plans violating IN1 to IN3 fail with `err:grm.param_relation_violated`. `leg_pairs` is checked by its range alone (`err:grm.param_out_of_range` for 0 and 5). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, family_params,
        holds(variant_name(F) == "Insect"
              and (abdomen_len_m(F) > 4.0 * thorax_len_m(F)
                   or antenna_len_m(F) > 2.0 * head_len_m(F) + thorax_len_m(F)
                   or leg_upper_m(F) + leg_shin_m(F) + leg_foot_m(F) < 0.8 * thorax_depth_m(F)))
        => holds(array.any(grm.s0_diagnostics(grm.family_plan(F)), D => grm.code_name(D) == "ParamRelationViolated")))
    & all(L, u8,
        holds(L == 0 or L == 5)
        => holds(array.any(grm.s0_diagnostics(grm.family_plan(Insect(grm.insect_with_leg_pairs(L)))), D => grm.code_name(D) == "ParamOutOfRange")
                 and array.all(grm.s0_diagnostics(grm.family_plan(Insect(grm.insect_with_leg_pairs(L)))), D => grm.code_name(D) \== "ParamRelationViolated"))).
evidence := [universal, exhaustive].
```

#### AC-GRM-092.4 — Insect attachment points
- **Criterion:** For the default insect, the head base equals the thorax tip (`t = 1.0`, zero offset) within `1e-12` m; each antenna base equals the thorax tip plus `[0, 0, ±0.25 · thorax_width_m]` within `1e-12` m; the thorax root has role `Trunk`. Approximate, tolerance 1e-12 m.
- **Verification:** unit
- **Class:** approximate

```formal
statement := holds(variant_name(role(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), 0))) == "Trunk"
        and array.all(array.map(I =>
              ( variant_name(role(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I))) == "Head" and depth(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I)) == 1
                -> v3.distance(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), I)), v3.add(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), v3.scale(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), length(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0))))) =< 1.0e-12
                   and attach_t(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I)) == 1.0
                   and attach_offset_m(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I)) == [0.0, 0.0, 0.0]
              ; ( variant_name(role(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I))) == "Antenna" and depth(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I)) == 1 and variant_name(side(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I))) == "Right"
                  -> v3.distance(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), I)), v3.add(v3.add(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), v3.scale(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), length(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)))), v3.make(0.0, 0.0, 0.25 * thorax_width_m(grm.insect_with_leg_pairs(3))))) =< 1.0e-12
                ; ( variant_name(role(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I))) == "Antenna" and depth(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I)) == 1 and variant_name(side(array.get(segments(grm.artifacts(grm.fixture("ref-insect-hexapod"))), I))) == "Left"
                    -> v3.distance(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), I)), v3.add(v3.add(head(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), v3.scale(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)), length(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-insect-hexapod")))), 0)))), v3.make(0.0, 0.0, f64.neg(0.25 * thorax_width_m(grm.insect_with_leg_pairs(3)))))) =< 1.0e-12
                  ; true ) ) ), array.range(0, array.len(segments(grm.artifacts(grm.fixture("ref-insect-hexapod")))))), B => B)).
evidence := concrete.
```

### REQ-GRM-093 — Reptile template
- **Statement:** The reptile template shall produce the keys of §4.2 with sprawl and Paw feet of five toes.
- **Priority:** must

#### AC-GRM-093.1 — Reptile key set and sprawl
- **Criterion:** For the default reptile, the segments equal §4.2, and the right upper limb's rest direction is `(0.342, -0.604, 0.720)` within `1e-3` per component (positive X, negative Y, positive Z). Approximate, tolerance 1e-3.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(segments(grm.artifacts(grm.fixture("ref-reptile-default")))) == 16
        and array.all(["trunk", "trunk.neck", "trunk.neck.head", "trunk.tail", "trunk.fore.right", "trunk.fore.left", "trunk.fore.right.shin", "trunk.fore.left.shin", "trunk.fore.right.shin.foot", "trunk.fore.left.shin.foot", "trunk.hind.right", "trunk.hind.left", "trunk.hind.right.shin", "trunk.hind.left.shin", "trunk.hind.right.shin.foot", "trunk.hind.left.shin.foot"], K => array.count(segments(grm.artifacts(grm.fixture("ref-reptile-default"))), S => key(S) == K) == 1)
        and array.all(array.map(I =>
              ( variant_name(role(array.get(segments(grm.artifacts(grm.fixture("ref-reptile-default"))), I))) == "Limb" and depth(array.get(segments(grm.artifacts(grm.fixture("ref-reptile-default"))), I)) == 1 and variant_name(side(array.get(segments(grm.artifacts(grm.fixture("ref-reptile-default"))), I))) == "Right"
                -> f64.abs(x(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-reptile-default")))), I))) - 0.342) =< 1.0e-3
                   and f64.abs(y(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-reptile-default")))), I))) - f64.neg(0.604)) =< 1.0e-3
                   and f64.abs(z(direction(array.get(joints(articulation(grm.artifacts(grm.fixture("ref-reptile-default")))), I))) - 0.720) =< 1.0e-3
              ; true ), array.range(0, array.len(segments(grm.artifacts(grm.fixture("ref-reptile-default")))))), B => B)).
evidence := concrete.
```

#### AC-GRM-093.2 — Reptile constraints
- **Criterion:** Plans violating RP1 to RP4 fail with `err:grm.param_relation_violated`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, family_params,
        holds(variant_name(F) == "Reptile"
              and (tail_len_m(F) > 4.0 * body_length_m(F)
                   or limb_upper_m(F) + limb_lower_m(F) < 0.3 * body_length_m(F)
                   or fore_t(F) >= hind_t(F)
                   or body_width_m(F) < body_depth_m(F)))
        => holds(array.any(grm.s0_diagnostics(grm.family_plan(F)), D => grm.code_name(D) == "ParamRelationViolated"))).
evidence := universal.
```

### REQ-GRM-094 — Feathers and scales use ART patterns
- **Statement:** Feather and scale surfaces shall be produced only by ART `Scales` patterns bound through `PatternBinding`, and no family shall define a pattern kind.
- **Priority:** must

#### AC-GRM-094.1 — No family-owned pattern type
- **Criterion:** The grammar crate defines no type whose name contains `Pattern` other than the `PatternBinding` and `RegionSelector` of `01` §1.3. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, grammar_crate_type,
        holds((\+ str.contains(name(T), "Pattern")) or name(T) == "PatternBinding" or name(T) == "RegionSelector")).
evidence := static("the type declarations of the grammar crate").
```

---

## 6. Invariants

### INV-GRM-010 — Other families use fixed keys
- **Statement:** Every key produced by a bird, fish, insect or reptile template is one of the keys listed in §1.2, §2.2, §3.2 or §4.2, with the side element added only by mirroring.
- **Verification:** property

```formal
statement := all(F, family_params,
        holds(variant_name(F) == "Bird" or variant_name(F) == "Fish" or variant_name(F) == "Insect" or variant_name(F) == "Reptile")
        => holds(array.all(grm.expand(grm.template(F)), S =>
              array.any(( variant_name(F) == "Bird" -> ["trunk", "trunk.neck", "trunk.neck.head", "trunk.wing", "trunk.wing.hand", "trunk.leg", "trunk.leg.shin", "trunk.leg.shin.foot", "trunk.tail"]
                        ; ( variant_name(F) == "Fish" -> ["trunk", "trunk.fin_dorsal", "trunk.fin_anal", "trunk.fin_pectoral", "trunk.tail"]
                          ; ( variant_name(F) == "Insect" -> ["thorax", "thorax.head", "thorax.antenna", "thorax.antenna.tip", "thorax.abdomen", "thorax.leg", "thorax.leg.shin", "thorax.leg.shin.foot"]
                            ; ["trunk", "trunk.neck", "trunk.neck.head", "trunk.tail", "trunk.fore", "trunk.fore.shin", "trunk.fore.shin.foot", "trunk.hind", "trunk.hind.shin", "trunk.hind.shin.foot"] ) ) ),
                        K => K == grm.key_without_side(key(S)))
              and (key(S) == grm.key_without_side(key(S)) or variant_name(side(S)) \== "None")))).
evidence := universal.
```

---

## 7. Terms

- **Wing chain** (`term:wing-chain`): A chain of Wing copies with no IK role, used for flight surfaces (`03` §7.1).
- **Sprawl** (`term:sprawl`): The rest posture of a reptile whose upper limbs splay outward from the trunk.

## 8. Decisions

- Feathers and scales are ART patterns, not GRM pattern kinds (ADR-0284).
