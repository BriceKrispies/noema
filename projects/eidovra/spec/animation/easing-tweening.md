# Interpolation presets, easing, tweening and authoring defaults

Owner: ANI. Subsystem index: [index.md](index.md). Segment kinds, tangents and the Bezier solve are [curves.md](curves.md); keys and channels are [model.md](model.md) §1;
key and curve commands are [clip-commands.md](clip-commands.md). The unified timeline is [unified-timeline.md](unified-timeline.md).

The segment kinds stay `Constant`, `Linear` and `Bezier` (ADR-1301). Easing is therefore **authoring data that writes keys and handles**, never a fourth runtime
interpolation: a preset becomes `Bezier` handles on a segment, a staircase becomes `Constant` keys, and a bounce or an elastic curve becomes keys. The document keeps one
representation (model.md), the export names of model.md "Export variant names" stay total, and a curve exports without loss. The preset a user chose is not stored on the segment: the handles are the data
(an edited handle is simply a different curve).

## 1. Terms

- **Easing preset** (`term:easing-preset`): A named rule that fills the handles or the in-between keys of one or more segments so the segment follows a standard curve shape.
- **Tween** (`term:tween`): In-between keys generated from the curve between two keys, so a smooth motion becomes explicit keys (for example one per sprite frame).
- **Authoring defaults** (`term:anim-authoring-defaults`): Session settings that decide the curve of new keys and whether posing keys automatically.

## 2. Types

```rust
pub enum EasingFamily { Sine, Quad, Cubic, Quart, Quint, Expo, Circ, Back }
pub enum EasingDirection { In, Out, InOut }

pub enum EasingPreset {
    Linear,
    Standard { family: EasingFamily, direction: EasingDirection },   // one cubic Bezier, table of §3
    Custom { x1: f64, y1: f64, x2: f64, y2: f64 },                    // 0 <= x1, x2 <= 1; y1, y2 finite and within ±MAX_EASING_OVERSHOOT
    Named(EasingName),                                                // a saved custom preset (§6)
    Steps { count: u32, jump: StepJump },                             // 1 ..= MAX_EASING_STEPS Constant keys
    Bounce { direction: EasingDirection },                            // piecewise parabolas, exact cubic Bezier segments (§4)
    Elastic { direction: EasingDirection, oscillations: u32 },        // sampled keys, 1 ..= 12 oscillations (§5)
}
pub enum StepJump { Start, End, Both, None }                          // CSS steps() jump terms

pub struct EasingName(pub SmolStr);   // 1..=64 bytes, [a-z][a-z0-9_]*; unique in the library

pub struct KeyDefaults {              // session; not in the document, not in history
    pub curve: AnimCurve,             // Constant, Linear or Bezier; default Bezier
    pub tangents: DefaultTangents,    // Auto, Flat or Linear; default Auto
    pub easing: Option<EasingPreset>, // applied to the new segment after insertion; default None
}
pub enum DefaultTangents { Auto, Flat, Linear }

pub struct AuthoringSession {         // session state beside AnimPlayback (time.md §4)
    pub autokey: bool,                // default false
    pub defaults: KeyDefaults,
    pub snap_keys_to_frames: Option<Id<Sprite>>,   // None: free times; Some: key times round to frame starts of the sprite's frame clock
}
```

### type:CubicEasing

- **Owner:** ANI

```rust
pub struct CubicEasing { pub x1: f64, pub y1: f64, pub x2: f64, pub y2: f64 }   // the control values of a custom preset, with the bounds of `Custom` above
```

`MAX_EASING_STEPS` is 256 and `MAX_EASING_OVERSHOOT` is 8.0 (value units of the segment's `v1 − v0`). `AuthoringSession` follows the playback rule: commands that set it
create no history entry and no revision (time.md §4).

## 3. Standard presets as one Bezier

For a segment from key `A = (ta, va)` to key `B = (tb, vb)`, `Δ = tb − ta`, a preset with control values `(x1, y1, x2, y2)` writes the handles

```text
A.tangents := Free(out = (round_half_even(x1 × Δ),            y1 × (vb − va)),
                   in  = A's existing incoming handle or its derived value)       -- the incoming handle of A is not touched
B.tangents := Free(in  = (round_half_even((x2 − 1) × Δ),      (y2 − 1) × (vb − va)),
                   out = B's existing outgoing handle or its derived value)       -- the outgoing handle of B is not touched
A.curve := Bezier
```

for a scalar; a `Vec3` or `Color` segment scales each component with its own `vb − va`. `round_half_even` is the rule of model.md TangentHandle. The table of control values is normative and
fixed (the widely published cubic-Bezier forms of these functions):

| Family | In `(x1, y1, x2, y2)` | Out | InOut |
|---|---|---|---|
| Sine | 0.12, 0, 0.39, 0 | 0.61, 1, 0.88, 1 | 0.37, 0, 0.63, 1 |
| Quad | 0.11, 0, 0.5, 0 | 0.5, 1, 0.89, 1 | 0.45, 0, 0.55, 1 |
| Cubic | 0.32, 0, 0.67, 0 | 0.33, 1, 0.68, 1 | 0.65, 0, 0.35, 1 |
| Quart | 0.5, 0, 0.75, 0 | 0.25, 1, 0.5, 1 | 0.76, 0, 0.24, 1 |
| Quint | 0.64, 0, 0.78, 0 | 0.22, 1, 0.36, 1 | 0.83, 0, 0.17, 1 |
| Expo | 0.7, 0, 0.84, 0 | 0.16, 1, 0.3, 1 | 0.87, 0, 0.13, 1 |
| Circ | 0.55, 0, 1, 0.45 | 0, 0.55, 0.45, 1 | 0.85, 0, 0.15, 1 |
| Back | 0.36, 0, 0.66, −0.56 | 0.34, 1.56, 0.64, 1 | 0.68, −0.6, 0.32, 1.6 |

`Linear` writes `curve := Linear`. `Custom` and `Named` use their own four numbers. When `Δ` is so small that `round_half_even(x1 × Δ) = 0` and `round_half_even((x2 − 1) × Δ) = 0` the segment degenerates to a straight
line in time and the result still obeys the handle bounds of curves.md §2.3. The `Quat` kind has no Bezier segment (model.md `AnimCurve`): a rotation segment takes `Linear` (slerp) with a time warp
written as `Steps` or as tween keys (§7), so an easing preset on a `Quat`, `Bool`, `Int` or `Frame` channel other than `Steps` is `err:curve.easing_kind_invalid`.

## 4. Bounce

`Bounce { Out }` is the standard four-parabola curve with `n = 7.5625`, `d = 2.75`: on `[0, 1/d]` the value is `n·t²`; on `[1/d, 2/d]` it is `n·(t − 1.5/d)² + 0.75`; on `[2/d, 2.5/d]` it is `n·(t − 2.25/d)² + 0.9375`;
on `[2.5/d, 1]` it is `n·(t − 2.625/d)² + 0.984375`. The command inserts keys at the four knot times `0`, `1/d`, `2/d`, `2.5/d`, `1` (scaled to the segment, times rounded half-even to µs, collisions with
existing keys reuse them), with values `va + (vb − va) × f(knot)`, and writes each piece as a cubic Bezier obtained by exact degree elevation of its parabola: with piece ends `(τa, ya)`, `(τb, yb)` and slope `m = y'(τa)`, the
quadratic control value is `yc = ya + m·(τb − τa)/2`, and the cubic handles are `out = (Δp/3, 2/3·(yc − ya))`, `in = (−Δp/3, 2/3·(yc − yb))` with `Δp = tb − ta` of the piece. `In` is the time-reverse and value-complement
of `Out` (`f_in(t) = 1 − f_out(1 − t)`); `InOut` runs the `In` curve on the first half and the `Out` curve on the second half. The knots and formulas use only `+ − × ÷`.

## 5. Elastic

`Elastic { Out, oscillations: k }` is `f(t) = 2^(−10t)·sin((10t − 0.75)·c) + 1` for `0 < t < 1` with `c = 2π / (1 + k/2)`... 

The curve is not a polynomial of low degree, so the command **samples** it: it inserts a key at every multiple of `Δ / (8k)`, writes `Linear` segments, then sets `Auto` tangents with `Bezier` segments
(curves.md §3.1). `f(0) = 0` and `f(1) = 1` hold by definition. The transcendental functions are those of contracts §10 rule 3, so the result is bit-identical on every platform.

## 6. Easing library

A custom preset is `CubicEasing { x1, y1, x2, y2 }` stored by name in the project library `Libraries.easings` (owner request to DATA, ledger question WG-6849-anim-2), at most `MAX_EASING_PRESETS` (256).
`EasingPreset::Named` is resolved at command time and written as handles; the document keeps no reference to the name, so deleting a preset changes no curve.

## 7. Tween

`key.tween` inserts `count` in-between keys, evenly spaced in time between two keys of one channel, with the value the channel currently has there (the sampled curve of curves.md §2 to §5, using
the same `local_time` and loop rules). Each new key takes `Linear` when the source segment was `Linear` or `Constant` and `Bezier` with `Auto` tangents when it was `Bezier`; the two original keys
keep their values and their segment kinds change only if `bake_ends` is true (then both become `Linear`, so the sampled curve is reproduced by straight segments). When `snap` names a sprite, the new key times
are the frame starts of that sprite's frame clock that lie strictly between the two keys and `count` is ignored; this is the way to turn a smooth skeletal motion into one key per drawn frame. The values are exact
samples, so the tweened channel evaluates equal to the source curve at every new key time (INV-ANI-019 for `Linear` ends).

## 8. Commands

### cmd:curve.apply_easing — Write an easing preset onto segments

- **Satisfies:** REQ-ANI-110
- **Payload:** `CurveCommand::ApplyEasing` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, keys: Vec<Id<Keyframe>>, preset: EasingPreset }`; each key names the segment that starts at it. At least 1 and at most `MAX_KEYS_PER_CHANNEL` keys.
- **Result:** `Vec<Id<Keyframe>>`, the ids of keys created by `Steps`, `Bounce` or `Elastic` (empty for the handle presets), in time order.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.channel_not_found`, `err:key.not_found`, `err:key.driver_not_keys`, `err:key.last_key_has_no_segment`, `err:curve.easing_kind_invalid`, `err:curve.easing_invalid` (a number out of range, `field` names it), `err:curve.easing_unknown_name`, `err:key.limit_exceeded`, `err:curve.handle_out_of_range`.
- **Undo:** One step restores every touched key and removes the created keys.
- **Surfaces:** MCP `curve_apply_easing`; CLI `eidovra curve easing`; UI `ui:control.animation_curves.tools` (preset grid), `ui:panel.animation_curves` (context menu "Easing").

Gates, in order: project, document and clip exist; the channel exists and has a `Keys` driver; every key exists in the channel and is not the last key; the preset's numbers are in range; the kind allows the preset (§3); `Named` resolves; the resulting key count is within `MAX_KEYS_PER_CHANNEL`; every written handle satisfies curves.md §2.3. All keys are processed or none is.

### cmd:key.tween — Insert in-between keys from the curve

- **Satisfies:** REQ-ANI-111
- **Payload:** `KeyCommand::Tween` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, channel: Id<Channel>, from: Id<Keyframe>, to: Id<Keyframe>, count: u32, snap: Option<Id<Sprite>>, bake_ends: bool }`. `count` 1 ..= 4,096.
- **Result:** `Vec<Id<Keyframe>>` in time order.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.channel_not_found`, `err:key.not_found`, `err:key.driver_not_keys`, `err:key.tween_range_invalid` (`from` is not before `to`, or they are not adjacent in a channel of `Frame`, `Bool` or `Int` kind where in-between values are undefined), `err:sprite.not_found`, `err:key.limit_exceeded`.
- **Undo:** One step removes the created keys and restores the end keys.
- **Surfaces:** MCP `key_tween`; CLI `eidovra key tween`; UI `ui:control.timeline.dopesheet_view` (context menu "Tween between keys"), `ui:control.animation_curves.tools` (Tween button).

### cmd:curve.easing_preset_save — Save a custom easing

- **Satisfies:** REQ-ANI-112
- **Payload:** `CurveCommand::EasingPresetSave` — `{ project: Id<Project>, name: EasingName, x1: f64, y1: f64, x2: f64, y2: f64 }`. An existing name is replaced.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:curve.easing_invalid`, `err:curve.easing_limit_exceeded`.
- **Undo:** One step restores the previous library value.
- **Surfaces:** MCP `curve_easing_preset_save`; CLI `eidovra curve easing-save`; UI `ui:control.animation_curves.tools` ("Save as preset").

### cmd:curve.easing_preset_delete — Delete a custom easing

- **Satisfies:** REQ-ANI-112
- **Payload:** `CurveCommand::EasingPresetDelete` — `{ project: Id<Project>, name: EasingName }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:curve.easing_unknown_name`.
- **Undo:** One step restores the preset.
- **Surfaces:** MCP `curve_easing_preset_delete`; CLI `eidovra curve easing-delete`; UI `ui:control.animation_curves.tools` (context menu "Delete preset").

### cmd:anim.set_authoring — Set the authoring session (auto-key, key defaults, frame snapping)

- **Satisfies:** REQ-ANI-113
- **Payload:** `AnimCommand::SetAuthoring` — `{ document: Id<Document>, autokey: Option<bool>, defaults: Option<KeyDefaults>, snap_keys_to_frames: Option<Option<Id<Sprite>>> }`. A `None` field leaves that setting unchanged.
- **Result:** `()`.
- **Errors:** err:document.not_found, err:document.not_open, `err:curve.easing_invalid`, `err:curve.easing_unknown_name`, `err:sprite.not_found`.
- **Undo:** none: session state, never in history (REQ-ANI-113).
- **Surfaces:** MCP `anim_set_authoring`; CLI `eidovra anim authoring`; UI `ui:control.timeline.dopesheet_view` (auto-key button, snap toggle), `ui:control.animation_curves.tools` (defaults).

**Auto-key rule.** With `autokey` true, a pose edit `cmd:pose.set_bone` or `cmd:pose.set_ik_target` made while a clip is active sends, in the same envelope as the pose edit, one `cmd:anim.key_pose` at the playhead whose entries are exactly the channels
of the clip that target the edited bone or chain (an absent channel is created first by `cmd:clip.add_channel`, in the same envelope). Keys created take `KeyDefaults`: their `curve` is `defaults.curve`, `tangents` `defaults.tangents`, and `defaults.easing` is applied after insertion with `cmd:curve.apply_easing`
on the segment that ends at the new key. The playhead time is rounded to the frame clock when `snap_keys_to_frames` is set.

## 9. Queries

### qry:anim.authoring — Read the authoring session

- **Satisfies:** REQ-ANI-113
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `AuthoringSession`.
- **Errors:** err:document.not_found, err:document.not_open.

### qry:curve.easing_presets — List the standard and saved easings

- **Satisfies:** REQ-ANI-112
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** `Vec<EasingEntry { name: SmolStr, preset: EasingPreset, builtin: bool, control: Option<(f64, f64, f64, f64)> }>`: the 24 standard families and directions of §3 first (builtin, fixed order Sine to Back, In Out InOut), then `Steps`, `Bounce`, `Elastic` forms, then the library in name order.
- **Errors:** err:project.not_found, err:validate.project_not_open.

### qry:curve.easing_preview — Sample a preset

- **Satisfies:** REQ-ANI-110
- **Parameters:** `{ preset: EasingPreset, samples: u32 }` with `samples` 2 ..= 1,024.
- **Result:** `Vec<f64>` of `f(i / (samples − 1))`, the unit-segment value of the preset (for `Standard`, `Custom` and `Named` by the Bezier solve of curves.md §2; for the others by §4 and §5).
- **Errors:** `err:curve.easing_invalid`, `err:curve.easing_unknown_name`.

## 10. Requirements

### REQ-ANI-110 — Easing presets write keys and handles, not a new interpolation

- **Statement:** `cmd:curve.apply_easing` writes only `Bezier`, `Linear` or `Constant` segments with handles and keys that satisfy curves.md, the 24 standard presets use the control values of §3, and the sampled preset curve equals the unit curve at its endpoints and is monotone for every standard preset except `Back`.
- **Priority:** must

#### AC-ANI-110.1 — Standard presets reproduce their control values

- **Criterion:** For each of the 24 standard presets applied to a scalar segment from (0 µs, 0.0) to (1,000,000 µs, 1.0), the written handles are `out = (round_half_even(x1 × 1,000,000), y1)` and `in = (round_half_even((x2 − 1) × 1,000,000), y2 − 1)` with the table values, exactly.
- **Verification:** exhaustive
- **Class:** exact

#### AC-ANI-110.2 — Endpoints and bounds

- **Criterion:** For 1,000 generated segments (any kind that allows Bezier, `Δ` from 1 µs to 3,600 s, values of any magnitude below 1.0e6) and each preset, `qry:anim.evaluate` at the segment's two keys equals `va` and `vb`, and the command either succeeds with every handle inside curves.md §2.3 or is refused with `err:curve.handle_out_of_range` and changes nothing.
- **Verification:** property
- **Class:** exact

#### AC-ANI-110.3 — Bounce and steps

- **Criterion:** `Bounce { Out }` on a segment (0, 0.0) to (1,000,000 µs, 1.0) inserts keys at 0, 363,636, 727,273, 909,091 and 1,000,000 µs (half-even rounding of `1/d`, `2/d`, `2.5/d` of 1,000,000), evaluates to `n·t²` at 181,818 µs within 1.0e-9 (checking the first parabola), and `Steps { count: 4, jump: End }` leaves 4 `Constant` keys with values 0.0, 0.25, 0.5, 0.75 and the last key 1.0.
- **Verification:** unit
- **Class:** approximate

#### AC-ANI-110.4 — Refused kinds

- **Criterion:** Any preset other than `Steps` on a `Quat`, `Bool`, `Int` or `Frame` channel is refused with `err:curve.easing_kind_invalid`, in 100 % of 4 kinds times 22 presets, and `Steps` is accepted on all four.
- **Verification:** exhaustive
- **Class:** exact

### REQ-ANI-111 — Tween keys reproduce the source curve

- **Statement:** `cmd:key.tween` inserts `count` keys (or one per frame start strictly inside the range when `snap` is set) whose values are the samples of the existing curve, so the channel evaluates identically at every new key time.
- **Priority:** must

#### AC-ANI-111.1 — Samples are exact

- **Criterion:** For 1,000 generated `Linear`, `Constant` and `Bezier` segments and counts 1 to 32, `qry:anim.evaluate` at each new key time equals the value stored in the new key, with zero differences, and the original two keys are unchanged when `bake_ends` is false.
- **Verification:** property
- **Class:** exact

#### AC-ANI-111.2 — Frame snapping

- **Criterion:** For a sprite with frames of 100 ms, a tween between 0 and 1,000,000 µs with `snap` set inserts exactly the 9 keys at 100,000 to 900,000 µs and ignores `count`.
- **Verification:** unit
- **Class:** exact

### REQ-ANI-112 — Custom easings are a bounded project library

- **Statement:** A custom easing has a unique name, four numbers within §2 bounds, lives in the project library (at most 256), and deleting it changes no curve that used it.
- **Priority:** should

#### AC-ANI-112.1 — Library round trip

- **Criterion:** Saving a preset, applying it by name, deleting it and re-evaluating leaves the applied curve's handles byte-equal to those written at the application; the 257th distinct preset is refused with `err:curve.easing_limit_exceeded`; undo of the save removes it.
- **Verification:** unit
- **Class:** exact

### REQ-ANI-113 — Authoring defaults and auto-key are session state

- **Statement:** Auto-key, key defaults and frame snapping are session state that never enters history; with auto-key on, a pose edit and its keys are one envelope and one undo step.
- **Priority:** must

#### AC-ANI-113.1 — No history from settings

- **Criterion:** 100 `cmd:anim.set_authoring` commands leave the undo count and the revision unchanged.
- **Verification:** integration
- **Class:** exact

#### AC-ANI-113.2 — One step per auto-keyed edit

- **Criterion:** With auto-key on and a clip holding channels for bone `arm_l` rotation and translation, one `cmd:pose.set_bone` for `arm_l` at playhead 500,000 µs produces one envelope, one undo entry, and keys on exactly those two channels at 500,000 µs carrying `KeyDefaults`; undo removes the keys and restores the session pose.
- **Verification:** integration
- **Class:** exact

### INV-ANI-019 — A tweened channel evaluates like its source

- **Statement:** After `cmd:key.tween` with `bake_ends` false, the channel's evaluation at any time in the range of the tween differs from its evaluation before the command by at most 1.0e-9 times the segment's value span, and equals it exactly at every new key time.
- **Verification:** property

### TEST-ANI-110 — Easing
- **Verifies:** AC-ANI-110.1, AC-ANI-110.2, AC-ANI-110.3, AC-ANI-110.4
- **Method:** exhaustive

### TEST-ANI-111 — Tween
- **Verifies:** AC-ANI-111.1, AC-ANI-111.2, INV-ANI-019
- **Method:** property

### TEST-ANI-112 — Easing library and authoring session
- **Verifies:** AC-ANI-112.1, AC-ANI-113.1, AC-ANI-113.2
- **Method:** integration

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:curve.easing_invalid` | A number of an easing preset is out of range. | `field` | REQ-ANI-110 |
| `err:curve.easing_kind_invalid` | The preset cannot apply to the channel kind (only `Steps` applies to Quat, Bool, Int and Frame). | `kind`, `preset` | REQ-ANI-110 |
| `err:curve.easing_limit_exceeded` | The library holds `MAX_EASING_PRESETS` presets. | `limit` | REQ-ANI-112 |
| `err:curve.easing_unknown_name` | No saved easing has that name. | `name` | REQ-ANI-112 |
| `err:key.tween_range_invalid` | `from` is not before `to`, or the kind has no in-between values. | `from`, `to` | REQ-ANI-111 |
| `err:key.last_key_has_no_segment` | The key is the last key (or, for an in-handle, the first): no segment is attached. | `key` | REQ-ANI-110 |
