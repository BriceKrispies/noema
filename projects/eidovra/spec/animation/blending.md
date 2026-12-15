# Layers, blending, conflict resolution

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §3 (layers), §10 (numerics), §13
(canonical evaluation). The segment and quaternion formulas used here are in [curves.md](curves.md); the time mapping of
layers is in [time.md](time.md) §3; the state machine that forms the base class is in [state-machine.md](state-machine.md).

This file fixes how the animation sources of one asset combine into one output per target, and which source wins when
two sources write the same target.

## 1. Evaluation pipeline

One evaluation at playhead `p` of an asset with binding `B` produces `AnimOutput`. The pipeline has five classes applied
in this fixed order:

| Class | Source | Blend | Order inside the class |
|---|---|---|---|
| 0 | State machine output (`B.base`) | Replace for every target the machine drives (crossfades inside the machine) | none |
| 1 | `AnimLayer` with `LayerSource::Clip` | Override or Additive (§2, §3) | layer index ascending |
| 2 | `AnimLayer` with `LayerSource::Procedural` | Override or Additive | layer index ascending |
| 3 | `AnimLayer` with `LayerSource::Physics` | Override or Additive | layer index ascending |
| 4 | IK post-process (RIG) | solves chains from the IK targets of the output; writes no channel | chain id ascending |

Starting value `R`: the **rest map** `Rest(asset)`, a complete map from each target to the owner's rest value (RIG bind
pose for bones, the node transform for nodes, the owner default for parameters, the sprite's first frame for
`SpriteFrame`). Rest values come from pure owner functions (`_interfaces.md`). Class 0 replaces the entries of the targets
it drives with weight 1. Classes 1 to 3 blend as §2. Class 4 is RIG's solve, whose output is a transient pose and is never
written back into a key.

The output `AnimOutput` is the final map `R` restricted to targets that a channel drives or that the rest map supplies.

### REQ-ANI-026 — Fixed five-class pipeline

- **Statement:** Every evaluation applies the classes of §1 in the stated order, and within a class the layers in index order. Class 0 is the base; class 4 runs after all channel-driven values are final.
- **Priority:** must

#### AC-ANI-026.1 — Class order is observable

- **Criterion:** A binding with a machine driving `NodeTransform(n, Translation)` = (1,0,0), a Clip layer at weight 1 driving it to (0,1,0), a Procedural layer at weight 1 driving it to (0,0,1), and a Physics layer at weight 1 driving it to (1,1,1) evaluates to (1,1,1) at 1,000 random times, zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, time_us,
        holds(anim.channel_vec3(qry:anim.evaluate(class_order_document(), class_order_binding_target(), P), anim.node_translation_target()) == (1.0, 1.0, 1.0))).
evidence := sampled(gen.PlayheadUs, 1000).
```

## 2. Blend rules per value kind

For a target `t` with current value `R[t]`, incoming layer value `L[t]` and effective weight `w = layer.weight × mask(t)`
(§4), with `w` in `[0, 1]`:

If `w = 0` the target is unchanged. Otherwise, with `Override`:

| ValueKind | Override result |
|---|---|
| Scalar, Vec3, Color | `(1 − w)·R + w·L`, componentwise (exact at `w = 0` and `w = 1`); a Color result is quantized by curves.md §2.3 |
| Quat | `slerp(R, L, w)` by curves.md §5 (shortest arc) |
| Bool, Int, Frame | `L` if `w >= 0.5`, else `R` (step rule) |

`Additive` (continuous kinds only; §3). Discrete kinds under an additive layer use the Override rule above.

Each formula is evaluated componentwise in the order of curves.md §7. Scalar and Vec3 outputs are not clamped. After each blend
step, Colour values are clamped to `[0, 255]` and rounded half to even to integers, and IK weight values are clamped to `[0, 1]`
(curves.md §2.3, ADR-0662, ADR-0672).

```noema blend.override
def blend.override_continuous :: f64 -> f64 -> f64 -> f64.
blend.override_continuous(R, L, W) :=
    (   W == 0.0 -> R
    ;   W == 1.0 -> L
    ;   ((1.0 - W) * R) + (W * L) ).

def blend.override_color :: f64 -> f64 -> f64 -> u64.
blend.override_color(R, L, W) :=
    (   W == 0.0 -> f64.to_int(R)
    ;   W == 1.0 -> f64.to_int(L)
    ;   curve.q(((1.0 - W) * R) + (W * L)) ).

def blend.override_quat :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> (f64, f64, f64, f64).
blend.override_quat(R, L, W) := ( W == 0.0 -> R ; curve.quat_interp(R, L, W) ).

def blend.override_discrete :: T -> T -> f64 -> T.
blend.override_discrete(R, L, W) := ( W == 0.0 -> R ; W >= 0.5 -> L ; R ).
```

The block restates the Override table (REQ-ANI-027), per component for Scalar, Vec3 and Color, and the step rule for Bool, Int and Frame. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). The text says "if `w = 0` the target is unchanged" and REQ-ANI-027 requires the value to be returned bit-identically at `w = 0` and at `w = 1` for Scalar, Vec3 and Color; the block therefore writes both endpoints as explicit clauses (the formula alone does not return the layer value bit-identically when it is `−0.0`, because `(0 · R) + (1 · L)` is `+0.0` for it). A Color component enters as an integer converted exactly to `f64`; at `w = 0` and `w = 1` the integer is returned as it is, and between them the sum is quantized by `curve.q` (curves.md §2.3). `blend.override_quat` calls `curve.quat_interp` of curves.md §5, whose `s = 1` rule returns the sign-adjusted `L`. A weight above 0 and below 1 is the effective weight `w = layer.weight × mask(t)` of §4 in `[0, 1]`.


### REQ-ANI-027 — Override blend is the stated formula

- **Statement:** Override blends use the formulas of §2 exactly; at `w = 0` the current value is returned bit-identically and at `w = 1` the layer value is returned bit-identically for Scalar, Vec3 and Color. For Quat the same holds through the endpoint rule of curves.md §5 (`slerp(R, L, 0) = R` and `slerp(R, L, 1) = L` up to the sign rule, bit-exact).
- **Priority:** must

#### AC-ANI-027.1 — Endpoint exactness

- **Criterion:** For 10,000 random scalar and Vec3 pairs, and 10,000 random Color pairs of integers in `0 ..= 255`, `override(R, L, 0)` equals `R` and `override(R, L, 1)` equals `L` (scalar and Vec3 in `f64` bits; Color exactly as integers); for 10,000 random unit Quat pairs, `override(R, L, 0)` equals `R` and `override(R, L, 1)` equals `L` (or `−L` when `R · L < 0`, the shortest-arc sign of curves.md §5) in `f64` bits; zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, scalar_pair,
        (blend.override_continuous(pair.first(P), pair.second(P), 0.0) ~~ pair.first(P))
      & (blend.override_continuous(pair.first(P), pair.second(P), 1.0) ~~ pair.second(P)))
    & all(P, vec3_pair,
        (blend.override_vec3(pair.first(P), pair.second(P), 0.0) ~~ pair.first(P))
      & (blend.override_vec3(pair.first(P), pair.second(P), 1.0) ~~ pair.second(P)))
    & all(P, color_pair,
        (blend.override_color_each(pair.first(P), pair.second(P), 0.0) ~~ pair.first(P))
      & (blend.override_color_each(pair.first(P), pair.second(P), 1.0) ~~ pair.second(P)))
    & all(P, unit_quat_pair,
        (blend.override_quat(pair.first(P), pair.second(P), 0.0) ~~ pair.first(P))
      & (blend.override_quat(pair.first(P), pair.second(P), 1.0) ~~ (curve.dot4(pair.first(P), pair.second(P)) < 0.0 -> curve.quat_neg(pair.second(P)) ; pair.second(P)))).
evidence := [sampled(gen.ScalarPair, 10000), sampled(gen.Vec3Pair, 10000), sampled(gen.ColorPair, 10000), sampled(gen.UnitQuatPair, 10000)].
```

#### AC-ANI-027.2 — Quaternion override is slerp

- **Criterion:** For 10,000 random unit quaternion pairs and `w` in `{0.25, 0.5, 0.75}`, the Quat override result equals `slerp(R, L, w)` of curves.md §5 bit for bit.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unit_quat_pair,
        (blend.override_quat(pair.first(P), pair.second(P), 0.25) ~~ curve.quat_interp(pair.first(P), pair.second(P), 0.25))
      & (blend.override_quat(pair.first(P), pair.second(P), 0.5) ~~ curve.quat_interp(pair.first(P), pair.second(P), 0.5))
      & (blend.override_quat(pair.first(P), pair.second(P), 0.75) ~~ curve.quat_interp(pair.first(P), pair.second(P), 0.75))).
evidence := sampled(gen.UnitQuatPair, 10000).
```

#### AC-ANI-027.3 — Colour and IK weight outputs are clamped

- **Criterion:** For 10,000 random Bezier Colour segments with overshooting handles and 10,000 random IK weight evaluations, every evaluated Colour component lies in `[0, 255]` and every IK weight lies in `[0, 1]`; Scalar and Vec3 outputs of the same segments are not clamped (zero violations).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, bezier_colour_segment, all(K, u64, (holds(K < 3)
        => holds(0 =< blend.colour_component(C, K) and blend.colour_component(C, K) =< 255))))
    & all(C, ik_weight_case, holds(0.0 =< blend.ik_weight(C) and blend.ik_weight(C) =< 1.0))
    & all(C, bezier_scalar_or_vec3_segment, holds(blend.output(C) == curve.unclamped_y(C))).
evidence := [sampled(gen.BezierColourSegment, 10000), sampled(gen.IkWeightCase, 10000), sampled(gen.BezierScalarOrVec3Segment, 10000)].
```

#### AC-ANI-027.4 — Colour values are quantized after every step

- **Criterion:** For 10,000 random Color segments (Bezier with overshooting handles, and Linear) and 10,000 random Override and Additive colour blends with weights in `[0, 1]`, every evaluated Colour component is an integer in `[0, 255]` and equals `round_half_even(clamp(y, 0, 255))` computed in `f64` from the unrounded value `y` of the same step; zero differences. A stored Color key (`ChannelValue::Color`, `[u8; 4]`) round-trips through canonical encoding as the four bytes of its integer components, in the order `r, g, b, a`, with byte-identical output on native and wasm32 builds, and a payload colour with a component outside `0 ..= 255` or not integral is refused with `err:key.value_invalid` in 100 % of 1,000 cases.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The criterion joins a property (each colour component is round_half_even(clamp(y, 0, 255)) with zero differences) to byte identity of the Color key encoding across native and wasm32 builds, which no formal statement over one build can express. Should the native and wasm32 byte identity be a separate conformance criterion (as AC-ANI-019.3 is), leaving the property and the 1,000-case refusal here?

## 3. Additive blend

An additive layer adds the difference of its value and a **reference**:

```text
Scalar, Vec3, Color:   R' = R + w · (L − D)
Quat:                  R' = R ⊗ slerp(identity, conj(D) ⊗ L, w)        // relative rotation, applied in local space
```

- For a **Clip** layer, `D` is the clip sampled at `clip.additive_ref` (time.md §2 `local_time` of that time, layer
  offset and speed not applied). This is the "rest" of the additive clip.
- For a **Procedural** or **Physics** layer, `D = 0` for Scalar, Vec3 and Color (the value is already a delta) and
  `D = identity` for Quat. A procedural additive layer therefore adds its function values directly.
- `⊗` is the Hamilton product in the order `(x, y, z, w)` of GEO's `Quat`; `conj` is the conjugate.
- For Color, the additive result `R'` is clamped to `[0, 255]` and rounded half to even (curves.md §2.3); `L − D` is an `f64`
  difference of the integer colours.
- Discrete kinds are not additive (§2).

```noema blend.additive
def blend.additive_continuous :: f64 -> f64 -> f64 -> f64 -> f64.
blend.additive_continuous(R, L, D, W) := ( W == 0.0 -> R ; R + (W * (L - D)) ).

def blend.additive_color :: f64 -> f64 -> f64 -> f64 -> u64.
blend.additive_color(R, L, D, W) := ( W == 0.0 -> f64.to_int(R) ; curve.q(R + (W * (L - D))) ).

def blend.additive_quat :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> (f64, f64, f64, f64).
blend.additive_quat(R, L, D, W) :=
    (   W == 0.0 -> R
    ;   Rel is quat.mul_quat(quat.conjugate(D), L),
        quat.mul_quat(R, curve.quat_interp((0.0, 0.0, 0.0, 1.0), Rel, W)) ).
```

The block restates the additive formulas (REQ-ANI-028). Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `D` is the reference of the layer's source: the clip sampled at `clip.additive_ref` for a Clip layer, and `0` (`(0, 0, 0, 1)` for Quat) for a Procedural or Physics layer. For Color `L − D` is the `f64` difference of the integer colours and the sum is quantized by `curve.q`. `quat.mul_quat` and `quat.conjugate` are GEO's `Quat::mul_quat` (Hamilton product) and `Quat::conjugate` (geometry/vectors-transform.md); The terms of the product and of the conjugate are summed in the 16-product expansion that spec/geometry/vectors-transform.md gives for `Quat::mul_quat`, `Quat::mul_vec3` and `Quat::conjugate`, so the bit pattern of `blend.additive_quat` is fixed. At `w = 0` the target is unchanged, as §2 states for every blend.


### REQ-ANI-028 — Additive blend is the stated formula

- **Statement:** Additive layers add `w·(L − D)` (continuous scalar, Vec3, Color) or apply the relative rotation of §3 (Quat), with `D` as defined for the layer's source.
- **Priority:** must

#### AC-ANI-028.1 — Additive identity

- **Criterion:** An additive Clip layer whose clip is constant equal to its `additive_ref` sample leaves `R` unchanged bit-identically for 10,000 random `R` and `w`, except that `R = -0.0` gives `+0.0` (the layer adds `+0.0`, `R + w * (L - D)`; ADR-1177 ledger).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, additive_identity_case,
        (holds(f64.to_bits(r(C)) \== f64.to_bits(f64.neg_zero()))
            => holds(f64.to_bits(blend.additive_continuous(r(C), l(C), l(C), w(C))) == f64.to_bits(r(C))))
      & (holds(f64.to_bits(r(C)) == f64.to_bits(f64.neg_zero()))
            => holds(f64.to_bits(blend.additive_continuous(r(C), l(C), l(C), w(C))) == f64.to_bits(0.0)))).
evidence := sampled(gen.AdditiveIdentityCase, 10000).
```

#### AC-ANI-028.2 — Additive Quat is unit

- **Criterion:** For 10,000 random cases with unit quaternions `R`, `L` and `D`, `| |R'| − 1 | <= 1e-12`.
- **Verification:** property
- **Class:** approximate
- **Tolerance:** `1e-12` absolute on the quaternion norm.

```formal
statement := all(C, additive_quat_case,
        (holds(f64.abs(quat.norm(r(C)) - 1.0) =< 1.0e-12 and f64.abs(quat.norm(l(C)) - 1.0) =< 1.0e-12 and f64.abs(quat.norm(d(C)) - 1.0) =< 1.0e-12)
            => holds(f64.abs(quat.norm(blend.additive_quat(r(C), l(C), d(C), w(C))) - 1.0) =< 1.0e-12))).
evidence := sampled(gen.AdditiveQuatCase, 10000).
```

## 4. Masks

A layer's `LayerMask` gives a weight in `[0, 1]` for each target:

```rust
pub struct LayerMask {
    pub default_weight: f64,           // finite, 0 ..= 1; used when no entry matches
    pub entries: Vector<MaskEntry>,    // at most MAX_MASK_ENTRIES (256)
}

pub struct MaskEntry {
    pub root: MaskRoot,
    pub subtree: bool,                 // true: the root and its descendants match; false: only the root
    pub weight: f64,                   // finite, 0 ..= 1
}

pub enum MaskRoot {
    Node(Id<Node>),                    // DATA node of the asset (descendants by the DATA child lists)
    Bone(BoneId),                      // RIG bone (descendants by the RIG bone hierarchy)
    Target(ChannelTarget),             // exact target; matches only that target
}
```

Mask weight of a target `t`: the `weight` of the **last** entry in `entries` that matches `t`; if none matches,
`default_weight`. A `NodeTransform`, `BoneTransform` or `ComponentParameter` matches a `Node` or `Bone` entry through its
node or bone (`subtree` decides descendants). `IkTarget`, `SpriteFrame`, `SpriteLayerProperty`, `MaterialParameter` and
`GeneratorParameter` match only `Target` entries and the default.

Effective weight: `w = layer.weight × mask(t)`.

```noema blend.mask
def blend.mask_weight :: array(mask_entry) -> channel_target -> f64 -> f64.
blend.mask_weight(Entries, T, Default) :=
    case(array.find_last(Entries, [E] => mask.matches(E, T)),
         [ Some(E) => mask.entry_weight(E)
         , None() => Default ]).

def blend.effective_weight :: f64 -> f64 -> f64.
blend.effective_weight(LayerWeight, MaskWeight) := LayerWeight * MaskWeight.
```

The block restates the mask rule and the effective weight (REQ-ANI-029): the weight of the last entry in list order that matches the target, else `default_weight`, then one `f64` multiplication. `mask.matches(Entry, Target)` is the predicate of the two paragraphs above (a `Node` or `Bone` entry matches the target's node or bone, and with `subtree` its descendants through the owner's hierarchy; a `Target` entry matches exactly that target; the other target kinds match only `Target` entries and the default); `mask.entry_weight` is the entry's `weight` field. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025).


### REQ-ANI-029 — Masks are deterministic and last-match-wins

- **Statement:** The mask weight of a target is the weight of the last matching entry in list order, or `default_weight`; descendant matching follows the `subtree` flag and the hierarchy of the owner.
- **Priority:** must

#### AC-ANI-029.1 — Last matching entry wins

- **Criterion:** For 5,000 random masks (1 to 32 entries) and random targets, the returned weight equals an independent reference implementation of "last matching entry, else default", zero differences.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The "independent reference implementation" of "last matching entry, else default" is not given in the text, and the only specified definition of that rule is blend.mask_weight itself, so a statement against it would be a tautology. Should the reference be a separate noema definition (a fold over the entries that keeps the last match), or is it a test-harness artefact with no spec form?

## 5. Layer timing and enablement

- A `Clip` layer's clip time is `layer_time(p)` (time.md §3.1), mapped by the clip's loop mode (time.md §2).
- A `Procedural` or `Physics` layer uses absolute time (time.md §3.2).
- A layer with `enabled = false` contributes nothing, in every class. Its data is kept.
- A layer with `weight = 0` contributes nothing; the scheduler may skip it, which must not change the output.

### REQ-ANI-030 — Disabled and zero-weight layers are no-ops

- **Statement:** A disabled layer and a layer whose effective weight is 0 for every target leave the output bit-identical to the output without that layer.
- **Priority:** must

#### AC-ANI-030.1 — Removing a no-op layer changes nothing

- **Criterion:** For 1,000 random bindings and times, the output with a disabled layer present equals the output without it, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, binding_time_case,
        anim.evaluate_case(anim.with_disabled_layer(C)) ~~ anim.evaluate_case(anim.without_layer(C))).
evidence := sampled(gen.BindingTimeCase, 1000).
```

## 6. Conflict resolution

Two sources can drive one target. Resolution is by position in the pipeline, not by a per-channel priority number:

1. The **class** decides first: a later class blends over the result of an earlier class (state machine < clip layers < procedural < physics < IK).
2. Within a class, the **layer index** decides: a later layer blends over an earlier one, with its own weight and mask.
3. Within one clip there is never a conflict: a target is unique in a clip (model.md REQ-ANI-005).
4. An override by a later class or layer does not delete the earlier value; it is blended with the weight. Setting the
   later weight to 0 restores the earlier value bit-identically (REQ-ANI-030).

Conflicts between two layers of one class are reported by `validate.asset` as a warning rule `R-ANI-W1` (the rule set of
[tests.md](tests.md) §2) when both have effective weight above 0 for the same target. A warning does not block a command.

### REQ-ANI-031 — Conflicts are resolved by class then index

- **Statement:** For any target, the output is the result of applying the blend rules of §2 to the sources that drive it, in the class and index order of §1, and no other order.
- **Priority:** must

#### AC-ANI-031.1 — Order sensitivity matches the rule

- **Criterion:** For 1,000 random pairs of Override clip layers A and B on one target with random weights in `[0, 1]`, the output with A at the lower index equals "apply A, then B" and the output with B at the lower index equals "apply B, then A" in `f64` bits; zero differences from the two sequential reference computations.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The target's value kind is not stated. Override is the componentwise rule of section 2 for Scalar, Vec3 and Color, slerp for Quat and a step for discrete kinds, and these give different statements. Which value kind is the one-target case: Scalar (blend.override_continuous), or any kind? Also, "random weights in [0, 1]" presumes the two layers' weights are the effective weights (mask 1); is that intended?

## 7. Rest values and missing rest

`Rest(asset)` is complete for every target that the binding's layers or machine can write, provided the owners supply
values. When a blend needs `R[t]` and no rest value and no earlier source exist, the evaluation returns
`err:anim.rest_missing` (details: target). A Quat or Scalar Override with `w = 1` never needs `R[t]`, and the result is then
the layer value without any rest lookup (the rule of §2 for `w = 1` holds bit-identically).

**Rest adapter (normative, rulings-r1 R6.8, CI-RIG-06).** RIG's rest function is `rest_value(skeleton, bone) -> Option<BonePose>`
(rigging retarget-locomotion.md §1.4), pure over the skeleton. ANI adopts that signature unchanged. The `skeleton` argument is the skeleton of the binding's asset, read from ANI's state, and the
`bone` argument is the bone of a `BoneTransform` target. For a `Rotation` target ANI takes the `Quat` rotation of the returned
`BonePose` (identity at rest), and for a `Translation` target its `Vec3` translation (zero at rest); `None` (the bone is absent)
gives `err:anim.rest_missing` where a blend needs the value. Rest values of nodes, parameters and sprite frames come from their owners'
functions (`_interfaces.md`).

### REQ-ANI-032 — Missing rest values are reported, not invented

- **Statement:** ANI never invents a rest value. A blend that needs a missing rest value returns `err:anim.rest_missing`; a weight-1 Override does not need one.
- **Priority:** must

#### AC-ANI-032.1 — Reported exactly when needed

- **Criterion:** For 1,000 random bindings with rest maps missing 1 to 3 targets, `anim.evaluate` returns `err:anim.rest_missing` in exactly the cases where a missing target is blended with weight below 1 and no earlier source drives it; zero mismatches against the reference.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rest_missing_case,
        holds(1 =< anim.missing_rest_count(C) and anim.missing_rest_count(C) =< 3)
        => holds((anim.evaluate_case(C) == Err("anim.rest_missing")) == anim.needs_missing_rest(C))).
evidence := sampled(gen.RestMissingCase, 1000).
```

## 8. IK post-process boundary

Class 4 belongs to RIG's solver. ANI guarantees: (a) `AnimOutput` carries, for every IK chain with a driven target, the
`IkTarget::Position` (Vec3) and `IkTarget::Weight` (Scalar in `[0, 1]`) values after classes 0 to 3; (b) RIG receives the
full output before its solve; (c) the solved rotations are transient and are not written into any channel. The IK weight of
a chain without a `Weight` value is `1`. A chain with a `Weight` value outside `[0, 1]` is never produced (the clamp of curves.md §2.3 keeps every blended weight in range).

**IK adapter (normative, rulings-r1 R6.8, CI-RIG-06).** RIG's solve is `solve_ik(skeleton, pose) -> Result<SolvedPose, RigError>`
(rigging transform-fk.md §5). ANI adopts that signature unchanged: `skeleton` is the skeleton of the binding's asset, read from ANI
state, and ANI builds RIG's `Pose` (rigging data-structures.md §5.1) from the output of classes 0 to 3: `bones` holds one `BonePose` per bone that a
`BoneTransform` target drives, with a missing part taken from the rest adapter above; `ik` holds one `IkTargetState` per chain
whose `IkTarget` values are present, with `position` from `IkTarget::Position`, `weight` from `IkTarget::Weight` (or `1`), and
`orientation`, `pole` and `enabled` as the chain's authored values. A RIG error is returned as `err:anim.ik_failed` with the
RIG reason as details. The adapter writes no key, channel or layer (REQ-ANI-033).

**Where the solved pose goes (normative, DEF-ANI-R11-360).** `qry:anim.evaluate` returns classes 0 to 3 only, and `AnimOutput`
has no entry for a solved rotation. The solved pose is returned by `qry:anim.solved_pose` (queries.md §2) as `AnimSolvedPose`,
whose `output` is the `AnimOutput` of classes 0 to 3 and whose `bones` holds the `BonePose` values of `SolvedPose.pose.bones`
(RIG `transform-fk.md` §5) for every `BoneTransform` target of `output` and for every bone of every IK chain of the asset. A bone
that is not listed is at its rest pose (blending.md §7). `AfterIk` bakes read this result (drivers.md §3.3).

### REQ-ANI-033 — IK receives final targets and writes no keys

- **Statement:** The IK post-process receives the output of classes 0 to 3 unchanged, weights default to 1, and no IK result modifies a key, channel or layer.
- **Priority:** must

#### AC-ANI-033.1 — Keys unchanged by evaluation

- **Criterion:** A document hash (`ContentHash` of canonical encoding) taken before and after 1,000 evaluations of bindings with IK chains is identical.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, ik_binding_document)].
do := [content_hash_before(), evaluate_each_binding(1000), content_hash_after()].
expect := [content_hash_after() == content_hash_before()].
```

#### AC-ANI-033.2 — Solved pose equals the adapter result

- **Criterion:** For 500 random bindings with IK chains, playheads and playback runtimes, `qry:anim.solved_pose` returns an `output` equal to `qry:anim.evaluate` at the same target and time, and a `bones` map whose every `BonePose` (rotation components and translation components, `f64` bits) equals the corresponding entry of `solve_ik(skeleton, pose)` built as this section specifies; zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ik_case,
        holds(anim.solved_output(C) == anim.evaluate_case(C))
      & (anim.solved_bones(C) ~~ anim.ik_reference_bones(C))).
evidence := sampled(gen.IkCase, 500).
```

#### AC-ANI-033.3 — IK failure is reported as err:anim.ik_failed

- **Criterion:** For 1,000 random bindings whose evaluated output makes `solve_ik` return a `RigError`, `qry:anim.solved_pose` returns `err:anim.ik_failed` with details `reason` equal to the RigError code in 100 % of cases and returns no partial `AnimSolvedPose`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, ik_failure_case,
        holds(anim.solved_result(C) == Err("anim.ik_failed"))
      & holds(anim.error_reason(anim.solved_result(C)) == rig.error_code(C))).
evidence := sampled(gen.IkFailureCase, 1000).
```

## 9. Invariants

### INV-ANI-007 — Evaluation is a fold over the pipeline

- **Statement:** `anim.evaluate` equals the fold of §1 over the sources in order, with the blend rules of §2 and §3. No other evaluation path exists.
- **Verification:** property
- **Formal:** ? The second sentence, "No other evaluation path exists", is a static claim about the code, not a property of evaluated values, and no evidence form covers it. Should it be a separate static criterion with the tool that checks it? The fold of section 1 also has no noema definition yet, so the first sentence cannot be stated until one exists. Which should be done?

### INV-ANI-008 — Effective weights are in range

- **Statement:** For every layer, `weight`, every mask weight and every product `weight × mask` lies in `[0, 1]` and is finite.
- **Verification:** property

```formal
statement := all(L, anim_layer,
        holds(unit_finite(weight(L)))
      & holds(unit_finite(default_weight(mask(L))))
      & all(E, mask_entry, (holds(array.any(entries(mask(L)), Same(E))) => holds(unit_finite(weight(E)))))
      & all(E, mask_entry, (holds(array.any(entries(mask(L)), Same(E))) => holds(unit_finite(blend.effective_weight(weight(L), weight(E))))))
      & holds(unit_finite(blend.effective_weight(weight(L), default_weight(mask(L)))))).
evidence := universal.
```

## 10. Layer types

### type:AnimLayer

- **Owner:** ANI

A layer of a binding. Its position in `AnimationBinding::layers` is its index (§1). Layers are stored by value; their
`id` is stable across reordering.

```rust
pub struct AnimLayer {
    pub id: Id<AnimLayer>,                 // prefix anl_
    pub name: LayerName,                   // 1..=64 bytes, unique within the binding
    pub source: LayerSource,
    pub blend: LayerBlend,
    pub weight: f64,                       // finite, 0 ..= 1
    pub mask: LayerMask,                   // §4
    pub enabled: bool,
    pub speed_permille: u32,               // 1 ..= 8000 for Clip sources, 1000 otherwise
    pub offset: TimeUs,                    // Clip sources only; 0 otherwise
}

pub struct LayerName(pub SmolStr);
```

### type:LayerSource

- **Owner:** ANI

The source class of a layer. The class decides the pipeline class (§1): Clip = 1, Procedural = 2, Physics = 3.

```rust
pub enum LayerSource {
    Clip { clip: Id<Clip> },                        // class 1; time from layer_time (time.md §3.1)
    Procedural { channels: Vector<Channel> },       // class 2; every driver is ChannelDriver::Procedural
    Physics { channels: Vector<Channel> },          // class 3; every driver is ChannelDriver::Recorded
}
```

Channels of a procedural or physics layer are stored with ids (`chn_`) and obey REQ-ANI-005 within the layer.
`LayerMask` and `MaskEntry` are defined in §4.

The mask types `LayerMask`, `MaskEntry` and `MaskRoot` are defined in §4 and are not repeated here.
