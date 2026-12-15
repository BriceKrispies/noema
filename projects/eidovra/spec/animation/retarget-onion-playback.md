# Retargeting, skeletal onion skinning, playback surfaces

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §3 (clips are document objects), §5
(effects), §9.1 (namespace ownership). Bone and skeleton semantics are RIG's ([rigging](../rigging/) owns the retarget map
and the rest poses); the UI that displays onion poses and playback is UI's. This file fixes the data and the rules ANI
provides to them.

## 1. Retargeting hook

A clip made for one asset can drive another asset with a compatible skeleton. The mapping is supplied by RIG as a
`RetargetMap` (consumed type, `_interfaces.md`) with these pure functions:

```text
map_bone(source: BoneId) -> Option<BoneId>          // destination bone, or None
map_node(source: Id<Node>) -> Option<Id<Node>>       // destination node, or None (used for NodeTransform and ComponentParameter)
map_chain(source: Id<IkChain>) -> Option<Id<IkChain>> // destination IK chain, or None (used for IkTarget); None behaves as an unmapped target (§1.2)
rest_delta(source: BoneId) -> Quat                   // conj(src_rest_local) ⊗ dst_rest_local, unit quaternion (RIG)
scale: f64                                           // finite, > 0; translation scale between the two skeletons (RIG)
```

`map_bone`, `map_node`, `map_chain`, `rest_delta` and `scale` are the functions of RIG's `RetargetMap` (rigging, `_interfaces.md`).

`clip.retarget { source_clip, map, unmapped, name }` builds a new clip in the same document with the rules below.

### 1.1 Target and value rules (normative)

| Source target | Destination target | Value rule |
|---|---|---|
| `BoneTransform { bone, Rotation }` | `BoneTransform { map_bone(bone), Rotation }` | `Quat` key value `q` becomes `normalize(q ⊗ δ)`, with `δ = rest_delta(bone)` read from the `RetargetMap` (canonical, as RIG stores it). `q` is the stored key value, used exactly as stored: it is not divided by its norm, and the product is not canonicalised afterwards. `normalize(p) = p / sqrt(p · p)`, the dot product summed in the component order `x, y, z, w`. `⊗` is the Hamilton product with `q` first and `δ` second, using the component operations of GEO's quaternion product, in the operation order of retarget-locomotion.md §2.1. This is RIG's rule `retarget_rotation(q, δ) = normalize(q ⊗ δ)` with `r_s = q` |
| `BoneTransform { bone, Translation }` | `BoneTransform { map_bone(bone), Translation }` | `Vec3` value `v` becomes `scale × rotate(conj(δ), v)`, with `δ = rest_delta(bone)` (the translation rule of retarget-locomotion.md §2.1, ruling R6.8; CI-RIG-06) |
| `NodeTransform { node, part }` | `NodeTransform { map_node(node), part }` | Rotation: unchanged (nodes have no rest delta); Translation: `scale × v`; Scale: unchanged |
| `ComponentParameter { node, component, param }` | `ComponentParameter { map_node(node), component, param }` | unchanged |
| `IkTarget { chain, part }` | `IkTarget { map_chain(chain), part }` | Position: `scale × v`; Weight: unchanged (`map_chain` is RIG's) |
| `SpriteFrame`, `SpriteLayerProperty`, `MaterialParameter`, `GeneratorParameter` | unchanged target | unchanged value (document-level objects, below) |

A bone has no scale part (`BonePart`, model.md §1), so no bone scale row exists; the translation row above is the only rule for bone
translation. `scale` and `rest_delta` are the RIG functions of `RetargetMap`, consumed unchanged.

**Quat key rule (normative).** A `Quat` key value `q = (x, y, z, w)` is valid if and only if every component is finite and
`| |q| − 1 | <= GEO_EPS_UNIT`, where `|q| = sqrt(x² + y² + z² + w²)` (summed in the order `x, y, z, w`) and `GEO_EPS_UNIT` = `1e-12`
(`geometry/tolerances.md`). This is the first check that RIG applies to a pose rotation (retarget-locomotion.md §2.1), so ANI accepts
exactly the rotation values that check accepts. A valid value is never divided by its norm, by any key command, by `clip.import_baked`
or by `clip.retarget`; it is stored as given. The rule applies to `cmd:key.insert`, `cmd:key.set_value`, the Quat values of
`cmd:clip.import_baked` and the source keys read by `clip.retarget`. A failing value is `err:key.value_invalid` with
`reason = "quaternion_not_unit"`. Two further checks of RIG §2.1 are pose-level and are not applied to a key value: the ball-limit
swing rule (`d.x ≤ 0`) depends on a joint limit that a clip key does not carry, and bone membership is checked by the target rules of
§1.2. A clip key therefore accepts a superset of what RIG accepts for a ball-limited bone, which is intended because the clip is also
played without retargeting. The bit-identity comparison of AC-ANI-049.2 and AC-RIG-051.5 uses only values that pass both sides.

```noema retarget.values
def retarget.quat_valid :: (f64, f64, f64, f64) -> bool.
retarget.quat_valid((X, Y, Z, W)) :=
    N is f64.sqrt(((((X * X) + (Y * Y)) + (Z * Z)) + (W * W))),
    f64.abs(N - 1.0) =< 1e-12.

def retarget.bone_rotation :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> (f64, f64, f64, f64).
retarget.bone_rotation(Q, Delta) := curve.quat_normalize(quat.mul_quat(Q, Delta)).

def retarget.bone_translation :: f64 -> (f64, f64, f64, f64) -> (f64, f64, f64) -> (f64, f64, f64).
retarget.bone_translation(Scale, Delta, V) :=
    vec3.scale(Scale, quat.mul_vec3(quat.conjugate(Delta), V)).

def retarget.node_translation :: f64 -> (f64, f64, f64) -> (f64, f64, f64).
retarget.node_translation(Scale, V) := vec3.scale(Scale, V).

def retarget.free_handle_dv :: f64 -> f64 -> f64.
retarget.free_handle_dv(Scale, Dv) := Scale * Dv.
```

The block restates the value rules of §1.1 and the Quat key rule (REQ-ANI-049, REQ-ANI-022). Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `retarget.quat_valid` is `| |q| − 1 | <= GEO_EPS_UNIT` with `GEO_EPS_UNIT = 1e-12` and the squares summed in the order `x, y, z, w` from the left; finiteness of the components is checked before it. `retarget.bone_rotation` is `normalize(q ⊗ δ)` with `q` first and `normalize` of curves.md §5 (`curve.quat_normalize`); `q` is used as stored. `quat.mul_quat`, `quat.mul_vec3` and `quat.conjugate` are GEO's `Quat` operations, `vec3.scale(s, v)` multiplies each component of `v` by `s` (the factor on the left), and `retarget.bone_translation` is `scale × rotate(conj(δ), v)`. The term order of the Hamilton product and of `mul_vec3` is the 16-product expansion that spec/geometry/vectors-transform.md gives for `Quat::mul_quat` and `Quat::mul_vec3`, shared with blending.md §3. `retarget.free_handle_dv` is the `dv` scaling of a `Free` handle of a node or IK Position target, per component; the extra rotation by `conj(δ)` for a bone translation is the `mul_vec3` above applied to the `dv` vector.


**Document-level targets (normative).** Sprite, sprite layer, material and generator targets belong to the document, not to an
asset. A retarget keeps them unchanged and they are exempt from the unmapped policy of §1.2 and REQ-ANI-050: they are not
asset targets, so the destination asset is not expected to contain them.

- A value rule for a `Keys` driver applies to every key; a `Procedural` or `Recorded` driver is converted by bake
  (drivers.md §3) before retargeting, so `clip.retarget` refuses non-`Keys` channels with `err:clip.retarget_unmapped`
  (details: channel, reason `driver_not_keys`) unless `unmapped = Drop`, which omits them.
- Interpolation curves and tangents are copied. `Auto`, `Flat` and `Linear` tangents are recomputed from the new values
  (they are not stored); `Free` handles are transformed in value by the linear part of the target rule (`dv` multiplied by
  `scale`, and for `BoneTransform` `Translation` also rotated by `conj(δ)`; `dt` is unchanged). For Quat keys Free is not allowed.
- The retarget functions of RIG are called with the signatures of `RetargetMap` (rigging retarget-locomotion.md §1.2); ANI adds no
  retarget rule of its own beyond §1.1.

### 1.2 Unmapped targets

`unmapped` is an explicit policy (no default):

- `Reject`: any source channel whose target maps to `None`, or whose destination target is not in the destination asset,
  makes the command fail with `err:clip.retarget_unmapped` (details: the first channel in id order).
- `Drop`: such channels are omitted from the new clip; the number of omitted channels is returned.

After mapping, the new clip must satisfy REQ-ANI-005 (unique targets). Two source channels mapping to one destination
target fail with `err:clip.duplicate_target` under both policies.

### REQ-ANI-049 — Retargeting maps targets and values by the normative rules

- **Statement:** `clip.retarget` produces a clip whose channels follow §1.1 exactly, with fresh ids, and whose targets all lie in the destination asset.
- **Priority:** must

#### AC-ANI-049.1 — Round trip through a rest-identical skeleton

- **Criterion:** For 500 random Keys clips and a `RetargetMap` whose `map_bone` is the identity, `rest_delta` is the identity quaternion and `scale = 1`, the retargeted clip equals the source clip in every key value (`PartialEq` on values), zero differences, with new ids.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, retarget.identity_case, all(P, unmapped_policy,
        holds(clip.key_values(clip.retarget_clip(C, P)) == clip.key_values(source_clip(C))
              and clip.id(clip.retarget_clip(C, P)) \== clip.id(source_clip(C))))).
evidence := sampled(gen.IdentityRetargetCase, 500).
```

#### AC-ANI-049.3 — Bone translation rule

- **Criterion:** For 10,000 random `BoneTransform { bone, Translation }` keys with random Vec3 values, unit rest deltas `δ` and scales in `(0, 1000]`, the retargeted value equals `scale × rotate(conj(δ), v)` within `1e-12` per component, and the retargeted `Free` outgoing handle `dv` equals the same map applied to the source `dv`, in 100 % of cases.
- **Verification:** property
- **Class:** approximate
- **Tolerance:** `1e-12` absolute per component.

```formal
statement := all(C, retarget.translation_case,
        holds(0.0 < scale(C) and scale(C) =< 1000.0 and retarget.quat_valid(delta(C)))
        => (holds(vec3.max_abs_diff(clip.retargeted_translation(C), vec3.scale(scale(C), quat.mul_vec3(quat.conjugate(delta(C)), v(C)))) =< 1.0e-12)
            & holds(clip.retargeted_free_dv(C) == vec3.scale(scale(C), quat.mul_vec3(quat.conjugate(delta(C)), dv(C)))))).
evidence := sampled(gen.TranslationKeyCase, 10000).
```

#### AC-ANI-049.2 — Rotation rule

- **Criterion:** Over 10,000 `Quat` key values `q` and rest deltas `δ = rest_delta(s)` read from random `RetargetMap`s (`δ` canonicalised by RIG's `canon`, rigging/data-structures.md §0). The values `q` are of two kinds, 5,000 each: (i) unit-norm values, random components normalised by `p / sqrt(p · p)`; (ii) GEO_EPS_UNIT-band values that are not unit, built as `q = (1 + ε) · u` with `u` a unit quaternion and `ε` drawn uniformly from `[−GEO_EPS_UNIT, GEO_EPS_UNIT]`, redrawing any value whose computed `| |q| − 1 |` falls outside the band. For every such `q`: (a) `q` passes the Quat key rule of §1.1 and `cmd:key.insert` accepts it; (b) the retargeted value equals `normalize(q ⊗ δ)` with `q` used as stored (no division by its norm, no canonicalisation of the product), the Hamilton product `q ⊗ δ` first and then `normalize`, in the operation order of retarget-locomotion.md §2.1, with equal `f64` bit patterns of the four components and zero differences; (c) the retargeted rotation equals, bit for bit, the rotation that RIG's `retarget_pose` produces for the same stored rotation and the same map (AC-RIG-051.5, TEST-RIG-025). Additionally, 10,000 `Quat` values with `ε` drawn uniformly from `±[2 · GEO_EPS_UNIT, 10⁻⁶]` (computed `| |q| − 1 | > GEO_EPS_UNIT`) are refused by `cmd:key.insert` with `err:key.value_invalid` and leave no key. All in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, retarget.unit_quat_case,
        holds(delta(C) == rig.canon(anim.rest_delta_of(C)))
        => (holds(app.is_ok(cmd:key.insert(anim.case_state(C), anim.case_document(C), anim.case_clip(C), q(C))))
            & holds(clip.retargeted_rotation(C) == curve.quat_normalize(quat.mul_quat(q(C), delta(C))))
            & holds(clip.retargeted_rotation(C) == rig.retarget_pose_rotation(q(C), anim.case_map(C)))))
    & all(C, retarget.band_quat_case,
        holds(delta(C) == rig.canon(anim.rest_delta_of(C)))
        => (holds(app.is_ok(cmd:key.insert(anim.case_state(C), anim.case_document(C), anim.case_clip(C), q(C))))
            & holds(clip.retargeted_rotation(C) == curve.quat_normalize(quat.mul_quat(q(C), delta(C))))
            & holds(clip.retargeted_rotation(C) == rig.retarget_pose_rotation(q(C), anim.case_map(C)))))
    & all(C2, retarget.quat_outside_case,
        holds(anim.quat_norm_error(q(C2)) > limit.geo_eps_unit and anim.quat_norm_error(q(C2)) =< 1.0e-6)
        => (holds(cmd:key.insert(anim.case_state(C2), anim.case_document(C2), anim.case_clip(C2), q(C2)) == Err("key.value_invalid"))
            & holds(anim.key_absent_after_insert(C2)))).
evidence := [sampled(gen.UnitQuatCase, 5000), sampled(gen.BandQuatCase, 5000), sampled(gen.QuatOutsideBand, 10000)].
```

### REQ-ANI-050 — Unmapped policy is explicit

- **Statement:** `clip.retarget` refuses unmapped channels under `Reject` and omits them under `Drop`, and it never silently keeps a target that the destination asset does not contain.
- **Priority:** must

#### AC-ANI-050.1 — Policy outcomes

- **Criterion:** For 1,000 random source clips and maps with unmapped channels, `Reject` returns `err:clip.retarget_unmapped` in 100 % of cases where an unmapped channel exists and leaves no clip; `Drop` returns the clip with exactly the mapped channels and the count of omitted channels, in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, retarget.unmapped_case,
        (holds(anim.has_unmapped_channel(C)) => holds(clip.retarget_result(C, Reject()) == Err("clip.retarget_unmapped") and anim.no_clip_created(C)))
        & holds(anim.drop_channels(C) == anim.mapped_channels(C) and anim.drop_omitted_count(C) == anim.unmapped_count(C))).
evidence := sampled(gen.UnmappedCase, 1000).
```

#### AC-ANI-050.2 — Document-level targets are kept

- **Criterion:** For 500 random clips with Sprite, sprite-layer, material and generator targets, `clip.retarget` keeps each such target and value unchanged under both policies, and no such target counts as omitted (zero differences).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, retarget.document_case,
        holds(anim.document_channels(clip.retarget_clip(C, Reject())) == anim.document_channels(C))
        & holds(anim.document_channels(clip.retarget_clip(C, Drop())) == anim.document_channels(C))
        & holds(anim.omitted_document_count(C) == 0)).
evidence := sampled(gen.DocumentTargetClip, 500).
```

## 2. Skeletal onion skinning (data)

Frame-based onion skinning uses the ASE `OnionSettings` of the sprite (ASE, timeline/onion-skin). ANI provides the data
for **skeletal** onion skinning: the evaluated poses at neighbouring times, so that the UI can draw ghosts of an animated
asset. ANI draws nothing.

```rust
pub struct OnionSpec {
    pub before: u8,              // 0 ..= 8 ghosts before the playhead
    pub after: u8,               // 0 ..= 8 ghosts after the playhead
    pub step: TimeUs,            // 1 ..= MAX_CLIP_DURATION_US; spacing between ghosts
}

pub struct OnionPose {
    pub offset: i8,              // −before ..= after, in steps; 0 is the playhead itself (not returned)
    pub time: TimeUs,            // evaluation time: playhead + offset × step, mapped by the target's rules
    pub opacity_permille: u16,   // 1 ..= 1000, §2.2
    pub output: AnimOutput,      // blending.md §1 output at `time` (the same function as qry:anim.evaluate)
}
```

### 2.1 Times

For playhead `p` (µs) and offset `k`, `time_k = p + k × step` in `i64`; for a clip target `time_k` is passed through
`local_time` (time.md §2), for a binding target it is used directly and must lie in `[0, MAX_PLAYHEAD_US]`, otherwise that
ghost is omitted. Poses are returned in ascending offset order.

```noema onion.times
def onion.time :: i64 -> i64 -> i64 -> i64.
onion.time(P, K, Step) := P + (K * Step).

def onion.time_clip :: loop_mode -> i64 -> i64 -> i64 -> i64 -> i64.
onion.time_clip(Mode, P, K, Step, D) := time.local_time(Mode, onion.time(P, K, Step), D).

def onion.time_binding :: i64 -> i64 -> i64 -> option(i64).
onion.time_binding(P, K, Step) :=
    T is onion.time(P, K, Step),
    ( T >= 0, T =< limit.max_playhead_us -> Some(T) ; None() ).

def onion.opacity_permille :: u64 -> i64 -> u64.
onion.opacity_permille(N, K) :=
    f64.round_half_even(f64.of_int(1000 * ((N + 1) - onion.abs(K))) / f64.of_int(N + 1)).

def onion.abs :: i64 -> i64.
onion.abs(K) := ( K < 0 -> 0 - K ; K ).

def onion.backward_state_time :: i64 -> i64 -> i64 -> i64.
onion.backward_state_time(StateTime, K, Step) := ( StateTime + (K * Step) > 0 -> StateTime + (K * Step) ; 0 ).
```

The block restates §2.1, §2.2 and the backward-ghost time of §2.3 (REQ-ANI-051, AC-ANI-051.2, AC-ANI-051.3). `K` is the signed offset and `|K|` ranges over `1 ..= N`; `onion.time` is exact `i64` arithmetic. `onion.opacity_permille` is one `f64` division of two exactly converted integers followed by `f64.round_half_even` (contracts §10 rule 7); no tie occurs for `N <= 8` (the divisor `N + 1` is at most 9 and `2000 · m / (N + 1)` is never odd), so the rounding rule does not change a value, and the result is in `1..=1000`. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `onion.backward_state_time` is `max(0, state_time + k × step)`, with `k < 0`. For a binding target a ghost whose `time_k` is outside `[0, MAX_PLAYHEAD_US]` is omitted (`None`).


### 2.2 Opacity

For side count `n` (the `before` or `after` count) and `|k| in 1 ..= n`:

```text
opacity_permille(k) = round_half_even( 1000 × (n + 1 − |k|) / (n + 1) )      (f64 division, then rounding)
```

So the nearest ghost has `1000 × n / (n + 1)` and the farthest `1000 / (n + 1)`; both are at least 1.

### 2.3 Machine-driven channels in ghosts (normative, ADR-0663)

For a binding target with a playback runtime `rt_0` of the base machine:

- Forward ghost `k > 0`: `rt_k` is `step(machine, rt_(k−1), step)` (state-machine.md §4), so transitions and crossfades that the
  playback would take appear in the ghost. The machine channel values of ghost `k` are sampled from `rt_k` at `time_k`.
- Backward ghost `k < 0`: the current state only, at local time `max(0, state_time(machine, rt_0) + k × step)`, with no transition
  and no fade. Earlier transitions cannot be reconstructed from the runtime, so this is the stated limitation.
- Without a playback runtime, every ghost uses the static rule of queries.md §2.

`OnionPose.output` is the evaluation at `time_k` with these machine values; for a binding without machine-driven channels it equals
`qry:anim.evaluate` at `time_k`.

### REQ-ANI-051 — Onion poses are exact samples of the evaluation

- **Statement:** Each onion pose is the evaluation of §2 at the time of its offset, with the opacity of §2.2, and no ghost is produced outside the playable range.
- **Priority:** must

#### AC-ANI-051.1 — Pose equals evaluation

- **Criterion:** For 500 random bindings without machine-driven channels, playheads and specs (before and after up to 8), each `OnionPose.output` equals `qry:anim.evaluate` at `time` in `f64` bits; zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, onion.case,
        holds(anim.case_before(C) =< 8 and anim.case_after(C) =< 8 and (\+ anim.has_machine_channels(C)))
        => all(I, u64, (holds(I < array.len(anim.onion_poses(C)))
            => holds(output(array.get(anim.onion_poses(C), I)) == qry:anim.evaluate(anim.case_binding(C), time(array.get(anim.onion_poses(C), I))))))).
evidence := sampled(gen.OnionCase, 500).
```

#### AC-ANI-051.3 — Machine ghosts follow the chained steps

- **Criterion:** For 500 random bindings with a base machine and a playback runtime, each forward ghost `k > 0` has machine values equal to those of `step` applied `k` times to the playback runtime with `Δ = step` (state-machine.md §4), and each backward ghost has the current state at local time `max(0, state_time + k × step)`; zero differences in `f64` bits.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, onion.machine_case,
        holds(anim.has_base_and_runtime(C))
        => (all(K, i64, (holds(1 =< K and K =< anim.case_after(C))
                => holds(anim.ghost_machine_values(C, K) == anim.machine_values_after_steps(C, K, anim.case_step(C)))))
            & all(K, i64, (holds(K < 0 and 0 - K =< anim.case_before(C))
                => holds(anim.ghost_state_time(C, K) == onion.backward_state_time(anim.case_state_time(C), K, anim.case_step(C))))))).
evidence := sampled(gen.OnionMachineCase, 500).
```

#### AC-ANI-051.2 — Opacity table

- **Criterion:** For `n` in 1 ..= 8 and `|k|` in 1 ..= n, `opacity_permille(k)` equals the §2.2 formula in 100 % of 64 cases, with values in `1..=1000`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(N, onion.side_count, all(K, onion.offset_abs,
        holds(K =< N)
        => holds(onion.opacity_permille(N, K) == f64.round_half_even(f64.of_int(1000 * (N + 1 - K)) / f64.of_int(N + 1))
                 and 1 =< onion.opacity_permille(N, K) and onion.opacity_permille(N, K) =< 1000))).
evidence := exhaustive.
```

### REQ-ANI-052 — Onion query is pure and bounded

- **Statement:** `qry:anim.onion` reads state only, returns at most 16 ghosts, and never changes the playback.
- **Priority:** must

#### AC-ANI-052.1 — Bound and purity

- **Criterion:** A query with `before = 8` and `after = 8` returns 16 poses (zero more or fewer, unless times are out of range), and the playback state is equal (`PartialEq`) before and after 1,000 such queries.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, onion.query_case,
        holds((\+ anim.some_time_out_of_range(C)))
        => holds(array.len(anim.onion_query(C, 8, 8)) == 16))
    & all(P, anim_playback,
        holds(anim.after_onion_queries(P, 1000) == P)).
evidence := [universal, universal].
```

## 3. Playback surfaces

Playback is driven by commands (`anim.play`, `anim.pause`, `anim.stop`, `anim.seek`, `anim.step`, `anim.set_speed`) and by
the tick rule of [time.md](time.md) §5. Their UI placement is in `Surfaces` of each command (`clip-commands.md`, `anim-commands.md`):
the timeline panel (`ui:panel.timeline`) hosts transport controls, scrubbing, loop display and the playhead; the properties
panel (`ui:panel.properties`) hosts clip and key fields; the viewport (`ui:panel.viewport`) shows the evaluated pose. Each
control issues the commands above; no panel holds playback state.

### REQ-ANI-053 — Playback surfaces issue only ANI commands

- **Statement:** Every playback control of the timeline, properties and viewport panels is bound to an `anim.*` command or to `qry:anim.playback`; no panel keeps a copy of the playhead or the state.
- **Priority:** must

#### AC-ANI-053.1 — Control binding is complete

- **Criterion:** For each playback transport control listed in the `Surfaces` fields of §3 commands (play, pause, stop, seek, step forward, step backward, speed), the UI interaction test issues exactly the named command, in 100 % of 7 controls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.timeline"), controls(["play button", "pause button", "stop button", "scrub bar", "previous key button", "next key button", "speed field"])].
do := [use("ui:panel.timeline", "play button"), use("ui:panel.timeline", "pause button"), use("ui:panel.timeline", "stop button"), use("ui:panel.timeline", "scrub bar"), use("ui:panel.timeline", "previous key button"), use("ui:panel.timeline", "next key button"), use("ui:panel.timeline", "speed field")].
expect := [command_issued("play button") == "cmd:anim.play", command_issued("pause button") == "cmd:anim.pause", command_issued("stop button") == "cmd:anim.stop", command_issued("scrub bar") == "cmd:anim.seek", command_issued("previous key button") == "cmd:anim.step", command_issued("next key button") == "cmd:anim.step", command_issued("speed field") == "cmd:anim.set_speed", exactly_one_command_per_control == true].
```

## 4. Invariants

### INV-ANI-016 — Retarget preserves value kinds

- **Statement:** A retargeted channel's values have the same `ValueKind` as the source channel's values.
- **Verification:** property

```formal
statement := all(C, retarget.case, all(H, channel,
        (holds(array.any(clip.retargeted_channels(C), Same(H)))
            => holds(channel_value_kind(H) == channel_value_kind(anim.source_channel(C, H)))))).
evidence := universal.
```

### INV-ANI-017 — Onion poses are within the playable range

- **Statement:** Every returned `OnionPose.time` lies in `[0, D]` for clip targets and in `[0, MAX_PLAYHEAD_US]` for binding targets.
- **Verification:** property

```formal
statement := all(C, onion.case,
        (holds(anim.is_clip_target(C))
            => all(I, u64, (holds(I < array.len(anim.onion_pose_times(C)))
                => holds(0 =< array.get(anim.onion_pose_times(C), I) and array.get(anim.onion_pose_times(C), I) =< duration(anim.target_clip(C))))))
      & (holds((\+ anim.is_clip_target(C)))
            => all(I, u64, (holds(I < array.len(anim.onion_pose_times(C)))
                => holds(0 =< array.get(anim.onion_pose_times(C), I) and array.get(anim.onion_pose_times(C), I) =< limit.max_playhead_us))))).
evidence := universal.
```
