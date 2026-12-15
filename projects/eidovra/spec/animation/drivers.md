# Drivers: procedural, physics-recorded, sprite tags, baking, pose keying

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §5 (effects), §10 (numerics), §12
(seeds and `draw_unit_f64`), §14 (jobs). Physics formats are owned by PHY; ANI consumes the baked keys of a PHY
`BakedChannels` object (`physics/recording-modes.md` §4.2) as listed in `_interfaces.md`. The clip and channel types are in [model.md](model.md).

Drivers are the ways a channel produces values other than explicit keys. Procedural drivers are functions of time and
carry no data beyond their parameters. Recorded drivers read baked physics keys. Baking turns either kind into keys,
which makes it editable and exportable (brief §12: every animation must be inspectable, editable, reproducible and
exportable).

## 1. Procedural drivers

```rust
pub enum ProceduralDriver {
    Sine(SineParams),                          // scalar
    Noise(NoiseParams),                        // scalar, fractal gradient noise
    Components(Box<[ProceduralDriver; 3]>),    // Vec3 targets; each element is Sine or Noise, never Components or Euler
    Euler(Box<[ProceduralDriver; 3]>),         // Quat targets (Rotation); angles x, y, z; each element is Sine or Noise (§1.2)
}

pub struct SineParams {
    pub amplitude: f64,                        // finite, |a| <= 1e6
    pub frequency_hz: f64,                     // finite, 0 ..= 1000
    pub phase: f64,                            // radians, finite, |φ| <= 1e6
    pub offset: f64,                           // finite, |o| <= 1e6
}

pub struct NoiseParams {
    pub seed: Seed,                            // contracts §12; the stream is seed.derive(&StreamKey::new("anim.noise"))
    pub frequency_hz: f64,                     // finite, 0 ..= 1000
    pub amplitude: f64,                        // finite, |a| <= 1e6
    pub offset: f64,                           // finite, |o| <= 1e6
    pub octaves: u8,                           // 1 ..= 6
}
```

### 1.1 Evaluation (normative)

Let `s = p_us as f64 / 1_000_000.0` where `p_us` is the time the driver is evaluated at, fixed by its placement (§2.1 table):
for a clip channel, the clip-local time of time.md §2 (so a procedural channel of a `Loop` clip repeats with the clip); for a
procedural layer, the absolute playhead (time.md §3.2).

```text
Sine:   value(s) = offset + amplitude · sin(2π · frequency_hz · s + phase)
        2π is the f64 constant 6.283185307179586; sin is the transcendental of contracts §10 rule 3.

Noise:  fbm(x) = ( Σ_{k=0}^{octaves−1} 2^{−k} · g(x · 2^k) ) / ( Σ_{k=0}^{octaves−1} 2^{−k} )
        value(s) = offset + amplitude · fbm(frequency_hz · s)
        g(x) = 1-D gradient noise on the lattice of integers with the stream of the seed:
               i = floor(x) as i64 (exact), f = x − i (f64, in [0, 1))
               G(j) = 2 · draw_unit_f64(stream, j as u64) − 1          // j as u64: two's complement wrap
               fade(f) = f³ · (f · (6f − 15) + 10)                       // smootherstep
               g(x) = lerp( G(i) · f,  G(i+1) · (f − 1),  fade(f) )
               lerp(a, b, t) = a + (b − a) · t
```

- `draw_unit_f64` (owned by ARCH, contracts §12) and `Seed::derive` are used as contracts §12 defines them. The stream is

  ```rust
  let key = StreamKey::new("anim.noise")?;          // Result<StreamKey, SeedError> (seeds.md §1)
  let stream = params.seed.derive(&key);
  ```

  `StreamKey` has a private field and `StreamKey::new` is its only constructor (ADR-0112, rulings-r1 R3.3), so no tuple
  or literal construction appears in this file. The `Result` is propagated with `?`, never unwrapped (contracts §16);
  `evaluate` propagates it as `AnimError::Seed(SeedError)`. ANI defines no error code of its own for this arm: the code is
  `err:app.invalid_stream_key` with details `len`, which ARCH defines for an invalid stream key (`architecture/seeds.md` §2,
  ADR-0020; the former seed-namespace code is withdrawn). The constant `"anim.noise"` is 10 bytes, UTF-8 and
  contains no NUL, so that arm is unreachable for this key.
- `Components` evaluates each element with the same `s` and returns the `Vec3` of the three values.
- A zero `frequency_hz` makes `value` constant `offset + amplitude · sin(phase)` (Sine) or `offset + amplitude · g(0)` (Noise).

```noema driver.procedural
def driver.two_pi :: f64.
driver.two_pi := 6.283185307179586.

def driver.seconds :: i64 -> f64.
driver.seconds(PUs) := f64.of_int(PUs) / 1000000.0.

def driver.sine :: f64 -> f64 -> f64 -> f64 -> f64 -> f64.
driver.sine(Offset, Amplitude, FrequencyHz, Phase, S) :=
    Offset + (Amplitude * f64.sin((((driver.two_pi * FrequencyHz) * S) + Phase))).

def driver.fade :: f64 -> f64.
driver.fade(F) := ((F * F) * F) * ((F * ((6.0 * F) - 15.0)) + 10.0).

def driver.lerp :: f64 -> f64 -> f64 -> f64.
driver.lerp(A, B, T) := A + ((B - A) * T).

def driver.lattice :: u64 -> i64 -> f64.
driver.lattice(Stream, J) := (2.0 * draw_unit_f64(Stream, driver.wrap_u64(J))) - 1.0.

def driver.wrap_u64 :: i64 -> u64.
driver.wrap_u64(J) := ( J >= 0 -> J ; J + 18446744073709551616 ).

def driver.gradient :: u64 -> f64 -> f64.
driver.gradient(Stream, X) :=
    I is f64.floor_to_i64(X),
    F is X - f64.of_int(I),
    driver.lerp(driver.lattice(Stream, I) * F, driver.lattice(Stream, I + 1) * (F - 1.0), driver.fade(F)).

def driver.fbm :: u64 -> f64 -> u64 -> f64.
driver.fbm(Stream, X, Octaves) :=
    driver.fbm_sum(Stream, X, Octaves, 0, 1.0, 0.0, 0.0).

def driver.fbm_sum :: u64 -> f64 -> u64 -> u64 -> f64 -> f64 -> f64 -> f64.
driver.fbm_sum(Stream, X, Octaves, K, Weight, Num, Den) :=
    (   K == Octaves -> Num / Den
    ;   driver.fbm_sum(Stream, X, Octaves, K + 1, Weight / 2.0, Num + (Weight * driver.gradient(Stream, X * f64.pow2(K))), Den + Weight) ).

def driver.noise :: u64 -> f64 -> f64 -> f64 -> u64 -> f64 -> f64.
driver.noise(Stream, Offset, Amplitude, FrequencyHz, Octaves, S) :=
    Offset + (Amplitude * driver.fbm(Stream, FrequencyHz * S, Octaves)).
```

The block restates §1.1 (REQ-ANI-041). Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `driver.seconds` is `p_us as f64 / 1_000_000.0`; `driver.two_pi` is the `f64` constant of the text. `Stream` is the stream of `Seed::derive` with the key `"anim.noise"` as above, and `draw_unit_f64(Stream, j)` is that of contracts §12. `driver.wrap_u64` is `j as u64` in two's complement for a negative `j`. `driver.gradient` is `g(x)`: `i = floor(x)` exact, `f = x − i`, and the `lerp` of `G(i) · f` and `G(i+1) · (f − 1)` with weight `fade(f)`. Powers are read from the left (`f³` is `(f · f) · f`), and each `Σ` of `fbm` is written as a left-to-right accumulation over `k = 0, 1, …, octaves − 1` starting from `0.0`, and forms each weight `2^{−k}` by halving `1.0` `k` times (exact), with `x · 2^k` the exact scaling `f64.pow2(K)`. `driver.fbm_sum` accumulates the numerator and the weight sum together and returns their quotient. The Sine value is `offset + amplitude · sin(2π · frequency_hz · s + phase)` with the product from the left. A zero `frequency_hz` gives the constant forms of the last bullet because `s` is multiplied by zero.


### 1.2 Euler rotation (normative, ADR-0667)

For an `Euler` driver with elements giving angles `a` (x), `b` (y) and `c` (z) at the same time:

```text
q_x(a) = ( sin(a/2), 0, 0, cos(a/2) )   (x, y, z, w)      // likewise q_y(b), q_z(c); sin and cos from contracts §10 rule 3
q = q_z(c) ⊗ q_y(b) ⊗ q_x(a)                              // Hamilton product of GEO, order fixed
q = q / sqrt(q · q)                                        // normalized; output unit within 1e-12
```

The composition order is fixed; it is not a parameter.

```noema driver.euler
def driver.axis_quat_x :: f64 -> (f64, f64, f64, f64).
driver.axis_quat_x(A) := (f64.sin(A / 2.0), 0.0, 0.0, f64.cos(A / 2.0)).

def driver.axis_quat_y :: f64 -> (f64, f64, f64, f64).
driver.axis_quat_y(B) := (0.0, f64.sin(B / 2.0), 0.0, f64.cos(B / 2.0)).

def driver.axis_quat_z :: f64 -> (f64, f64, f64, f64).
driver.axis_quat_z(C) := (0.0, 0.0, f64.sin(C / 2.0), f64.cos(C / 2.0)).

def driver.euler :: f64 -> f64 -> f64 -> (f64, f64, f64, f64).
driver.euler(A, B, C) :=
    curve.quat_normalize(quat.mul_quat(quat.mul_quat(driver.axis_quat_z(C), driver.axis_quat_y(B)), driver.axis_quat_x(A))).
```

The block restates §1.2 (REQ-ANI-041, ADR-0667). Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `q_x(a)`, `q_y(b)` and `q_z(c)` are the half-angle quaternions in the order `(x, y, z, w)`; the product is `q_z(c) ⊗ q_y(b) ⊗ q_x(a)`. The chain is grouped from the left, `(q_z ⊗ q_y) ⊗ q_x`, as the block writes it: an infix chain is read from the left, and the other grouping differs in the last bit. The term order of `quat.mul_quat` is the 16-product expansion that spec/geometry/vectors-transform.md gives for `Quat::mul_quat`. The normalization is `q / sqrt(q · q)` of curves.md §5 (`curve.quat_normalize`).


### REQ-ANI-041 — Procedural formulas are exact and bounded

- **Statement:** Procedural values follow §1.1 exactly, are finite for every valid parameter set, and depend only on the parameters and the evaluation time.
- **Priority:** must

#### AC-ANI-041.1 — Sine reproduces the formula

- **Criterion:** For 100,000 random Sine parameter sets and times, the value equals the §1.1 formula computed with the transcendentals of contracts §10 rule 3 in `f64` bits; zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, sine_case, holds(driver.sine_value(P) == driver.sine(offset(P), amplitude(P), frequency_hz(P), phase(P), driver.seconds(p_us(P))))).
evidence := sampled(gen.SineCase, 100000).
```

#### AC-ANI-041.2 — Noise is bounded

- **Criterion:** For 100,000 random Noise parameter sets (octaves 1 to 6) and times, `|fbm| <= 1` and every value is finite (zero violations).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, noise_case,
        (holds(1 =< octaves(P) and octaves(P) =< 6)
        => holds(f64.abs(driver.fbm(driver.noise_stream(seed(P)), frequency_hz(P) * driver.seconds(p_us(P)), octaves(P))) =< 1.0
                 and f64.finite(driver.noise(driver.noise_stream(seed(P)), offset(P), amplitude(P), frequency_hz(P), octaves(P), driver.seconds(p_us(P))))))).
evidence := sampled(gen.NoiseCase, 100000).
```

#### AC-ANI-041.3 — Noise is continuous

- **Criterion:** For 10,000 random Noise parameter sets (octaves 1 to 6) and random `s`, with `δ = 1e-6` s, `|value(s + δ) − value(s)| <= 6 · |amplitude| · frequency_hz · octaves · δ`; zero violations. (The bound holds because each octave's gradient noise has Lipschitz constant at most 6 in its own lattice coordinate, and the normalized weights sum to at least 1.)
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, noise_s_case,
        (holds(1 =< octaves(P) and octaves(P) =< 6)
        => holds(f64.abs(driver.noise(driver.noise_stream(seed(P)), offset(P), amplitude(P), frequency_hz(P), octaves(P), s(P) + 1.0e-6)
                 - driver.noise(driver.noise_stream(seed(P)), offset(P), amplitude(P), frequency_hz(P), octaves(P), s(P)))
                 =< 6.0 * f64.abs(amplitude(P)) * frequency_hz(P) * f64.of_int(octaves(P)) * 1.0e-6))).
evidence := sampled(gen.NoiseSCase, 10000).
```

## 2. Recorded drivers (physics)

A recorded driver reads one component of one baked channel of a `BakedChannels` object of PHY
(`physics/recording-modes.md` §4.2). The channel is addressed by its `BakeTarget` and `BakedProperty`; the object is addressed
by `ContentHash` and is a pinned project object (ADR-0660, ADR-0669), so it is never a derived-store entry. ANI reads only the baked keys:
it defines neither the recording format nor a track namespace (DEF-ANI-R2-550).

```rust
pub enum RecordedDriver {
    Scalar(RecordedSource),
    Vec3([RecordedSource; 3]),                  // x, y, z components of a Vec3 target
    Quat([RecordedSource; 4]),                  // components 0 to 3 (x, y, z, w) of a Quat target; the result is normalized (ADR-0667)
}

pub struct RecordedSource {
    pub baked: ContentHash,                     // PHY BakedChannels object, a pinned project object (ADR-0660); never a derived-store entry
    pub target: BakeTarget,                     // PHY (recording-modes.md §4.2): Node(Id<Node>) or Bone(Id<Bone>)
    pub property: BakedProperty,                // PHY: Translation or Rotation
    pub component: u8,                          // Translation: 0 ..= 2 (x, y, z); Rotation: 0 ..= 3 (x, y, z, w)
    pub offset: TimeUs,                         // baked time at the driver's time 0
}
```

`ChannelDriver::Recorded(RecordedDriver)` (model.md §1 names this variant; the `Recorded(RecordedSource)` form there is
the scalar case).

### 2.1 Sampling (normative)

`p_us` is the time the driver is evaluated at. Its time base is fixed by the placement of the driver (DEF-ANI-R1-030):

| Placement of the driver | `p_us` | Source |
|---|---|---|
| Clip channel, sampled as a `Clip` playback target | `local_time(clip, p)` with `p` the playhead | time.md §2, §5.1 |
| Clip channel, sampled through a `Clip` layer | `local_time(clip, layer_time(p))` | time.md §2, §3.1 |
| Clip channel, sampled inside a machine state | `local_time(clip, state_clip_time)`, where the state time and `cycle_offset` give the clip time | state-machine.md §4 |
| Procedural layer channel (class 2) | `p`, the absolute playhead, not folded by any loop mode | time.md §3.2 |
| Physics layer channel (class 3) | `p`, the absolute playhead, not folded by any loop mode | time.md §3.2 |
| Bake, `BakeStage::Source` | `t_j`, the clip time of the sample | §3.2 |

A recorded driver then reads the baked channel at `r = p_us + offset` as below; procedural drivers use `p_us` as §1.1 states.

Let `r = p_us + offset.0` (`i64`, µs) be the baked time, and let `K_0 … K_(m−1)` be the `BakedKey`s of the selected PHY `BakedChannel`
in ascending `time_us` order (`m >= 1`). Let `i` be the greatest index with `K_i.time_us <= r`. With `V_j` the component `c` of
`K_j.value` as `f64`:

```text
r < K_0.time_us:                value = V_0                      (hold)
r >= K_(m−1).time_us:           value = V_(m−1)                  (hold)
otherwise, with i as above:
  frac  = (r − K_i.time_us) as f64 / (K_(i+1).time_us − K_i.time_us) as f64
                                                 // one correctly rounded f64 division of exact integers
  value = lerp(V_i, V_(i+1), frac)               // frac = 0 returns V_i exactly


```

```noema driver.recorded
def driver.recorded_value :: array((i64, f64)) -> i64 -> f64.
driver.recorded_value(Keys, R) :=
    M is array.len(Keys),
    (   R < fst(array.get(Keys, 0)) -> snd(array.get(Keys, 0))
    ;   R >= fst(array.get(Keys, M - 1)) -> snd(array.get(Keys, M - 1))
    ;   I is driver.last_at_or_before(Keys, R, 0),
        Ti is fst(array.get(Keys, I)),
        Tj is fst(array.get(Keys, I + 1)),
        Frac is f64.of_int(R - Ti) / f64.of_int(Tj - Ti),
        driver.lerp(snd(array.get(Keys, I)), snd(array.get(Keys, I + 1)), Frac) ).

def driver.last_at_or_before :: array((i64, f64)) -> i64 -> u64 -> u64.
driver.last_at_or_before(Keys, R, I) :=
    (   I + 1 < array.len(Keys), fst(array.get(Keys, I + 1)) =< R -> driver.last_at_or_before(Keys, R, I + 1)
    ;   I ).

def driver.recorded_time :: i64 -> i64 -> i64.
driver.recorded_time(PUs, Offset) := PUs + Offset.
```

The block restates the sampling rule of §2.1 (REQ-ANI-042) for one component `c` of one baked channel: `Keys` are the pairs `(time_us, V_j)` of the channel in ascending time order, `R` is the baked time `r = p_us + offset`, `i` is the greatest index with `K_i.time_us <= r` (found by scanning up, the keys being ascending), and `frac` is the one `f64` division of the two exact integer differences. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `driver.lerp` is the `lerp` of the Noise block above. For a `Quat` recorded driver the four component values are normalized (`curve.quat_normalize`, ADR-0667); `normalize` of the four sampled components is the `p / sqrt(p · p)` of curves.md §5, the only normalization that ADR-0667 names.

- Keys are exact PHY values; ANI adds no filtering and no interpolation of its own beyond the rule above.
- A `Quat` recorded driver samples its four components by this rule and normalizes the result (ADR-0667).
- The baked object is read from the project object store (ADR-0660). If the object is absent, or holds no baked channel for
  `(target, property)`, the evaluation returns `err:anim.recording_unavailable` (details `source`, `target`, `property`); a missing
  source never produces a zero value. A baked object that is not pinned in the project store is refused when the driver is stored
  (`err:anim.recording_not_pinned`).

### REQ-ANI-042 — Recorded sampling is exact linear interpolation

- **Statement:** A recorded driver returns the linear interpolation of §2.1 between the two baked keys bracketing the baked time, exact at key times, and holds the first or last key value outside the key range.
- **Priority:** must

#### AC-ANI-042.1 — Exact at keys and between them

- **Criterion:** For a synthetic `BakedChannel` (`Node` target, `Translation` property) with 601 keys at `time_us = 1000 · j` (`j` = 0 … 600) and value `Vec3(j, 0, 0)`, the driver with `offset = 0` and component 0 returns `j` exactly at time `1000 · j` µs, returns `j + 0.5` within `1e-12` at `1000 · j + 500` µs, and returns the first and last key values at times below 0 and above 600,000 µs; zero violations for 1,000 random times.
- **Verification:** unit
- **Class:** approximate
- **Tolerance:** `1e-12` absolute for the midpoint; exact elsewhere.
- **Formal:** ? Do the "1,000 random times" apply to every check of this criterion (the key times, the midpoint within `1e-12` and the first and last values outside the key range), or only to the hold values below 0 and above 600,000 µs? The fixed checks (value `j` at `1000 · j` µs, `j + 0.5` at `1000 · j + 500` µs) name no sample of their own, so the reading decides the evidence.

#### AC-ANI-042.2 — Missing baked source is an error

- **Criterion:** Evaluating a recorded driver whose `baked` hash is absent from the project store, or whose `BakedChannels` holds no channel for its `(target, property)`, returns `err:anim.recording_unavailable` in 100 % of 1,000 cases; no value is returned.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, recorded_missing_source_case, holds(driver.recorded_result(R) == Err("anim.recording_unavailable"))).
evidence := sampled(gen.RecordedMissingSource, 1000).
```

#### AC-ANI-042.3 — Eviction does not change values

- **Criterion:** For 500 random documents with Recorded channels, emptying the derived store entirely leaves every `qry:anim.evaluate` result bit-identical (zero differences), because the baked object is a pinned project object (ADR-0660).
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, document_with_recorded, holds(anim.evaluate_all(D) == anim.evaluate_all(derived_store_emptied(D)))).
evidence := sampled(gen.DocumentWithRecorded, 500).
```

#### AC-ANI-042.4 — Unpinned recordings are refused

- **Criterion:** `clip.set_driver`, `anim.layer_add` and `anim.layer_set` with a Recorded driver whose baked object is not in the project store return `err:anim.recording_not_pinned` in 100 % of 1,000 cases and change nothing.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, unpinned_recording_command, holds(command_outcome(C) == Err("anim.recording_not_pinned") and state_unchanged(C))).
evidence := sampled(gen.UnpinnedRecordingCommand, 1000).
```

#### AC-ANI-042.5 — Time base by placement

- **Criterion:** For 500 random drivers placed in a clip channel, a physics layer and a bake, the value equals the driver evaluated at the time base of §2.1 (clip local time, absolute playhead, and `t_j` respectively) in `f64` bits (zero differences).
- **Verification:** property
- **Class:** exact
- **Formal:** ? The 500 random drivers are placed in a clip channel, a physics layer and a bake: must each driver be checked in all three placements, or is each driver placed in one of them (and which)? The two readings are different statements.

## 3. Baking

### 3.1 Bake request

```rust
pub struct BakeSpec {
    pub channels: Vector<Id<Channel>>,        // channels of one clip; no duplicates (refused otherwise)
    pub rate_hz: u32,                         // 1 ..= 1000
    pub tolerance: f64,                       // finite, 0.0 ..= 1e6; value units; used when reduce is true
    pub reduce: bool,                         // true: key reduction after sampling (curves.md §6)
    pub stage: BakeStage,
}

pub enum BakeStage {
    Source,                                   // each channel is sampled from its own driver (Procedural or Recorded)
    AfterIk { asset: Id<Asset> },             // each channel's target is sampled from the final output of the asset's binding (blending.md §1, class 4)
}
```

`anim.bake` refuses a channel whose driver is already `Keys` (`err:anim.already_keyed`, details `channel`), so a bake
never overwrites authored keys. `AfterIk` names the asset whose binding is evaluated: for each channel, the target must be driven
by an IK chain of that asset or be produced by class 0 to 3 of that asset's binding; otherwise `err:anim.bake_invalid`
(reason `ik_target_absent`). `AfterIk` evaluates statically (queries.md §2: the base machine at its entry state, no playback
runtime), so the sample is a pure function of the document and the time (ADR-0664).

### 3.2 Sample times (normative)

For clip duration `D` (µs) and `rate_hz = R`:

```text
N = floor(D × R / 1_000_000)                  (i128 exact)
t_j = round_half_even(j × 1_000_000 / R)      for j = 0 ..= N        (f64 division, then round half even)
if t_N < D: append t = D
```

Every `t_j` lies in `[0, D]` and the times are strictly increasing (distinct because `R <= 1000`). The sample count is
`M = N + 1 (+1 if D is appended)`.

```noema driver.bake_times
def driver.bake_count :: i64 -> i64 -> i64.
driver.bake_count(D, R) := (D * R) / 1000000.

def driver.bake_time :: i64 -> i64 -> i64.
driver.bake_time(J, R) := f64.round_half_even(f64.of_int(J * 1000000) / f64.of_int(R)).

def driver.bake_times :: i64 -> i64 -> array(i64).
driver.bake_times(D, R) :=
    N is driver.bake_count(D, R),
    Ts is array.map(array.range(0, N + 1), [J] => driver.bake_time(J, R)),
    ( array.last(Ts) < D -> array.append(Ts, D) ; Ts ).
```

The block restates §3.2 (REQ-ANI-043, AC-ANI-043.1). `N = floor(D × R / 1_000_000)` is computed in exact integers, non-negative, so the truncating `/` is the floor; `t_j` is one `f64` division of the exact integer `j × 1_000_000` by `R`, then `f64.round_half_even` (a tie, which occurs for example at `R = 128` and odd `j`, goes to the even integer); then `D` is appended when `t_N < D`. The sample count is the length of the array.

### 3.3 Algorithm

Command gate (inside `cmd:anim.bake`, before any job starts):

1. Validate: `1 <= R <= 1000`; `0 <= tolerance <= 1e6` and finite (both refused with `err:anim.bake_invalid`, not
   `err:curve.tolerance_invalid`, which belongs to `curve.simplify` only); for `AfterIk`, every channel's target is driven by an IK
   chain of the named asset's binding or produced by its class 0 to 3, else `err:anim.bake_invalid` with reason
   `ik_target_absent` (§3.1; this structural test does not need rest values, so the job never starts for an absent target);
   `M <= MAX_BAKE_SAMPLES` (1,000,000); when `reduce`,
   `M <= MAX_REDUCE_SAMPLES` (8,192), else `err:anim.bake_limit_exceeded`; `M × (number of channels) <= MAX_BAKE_WORK`
   (16,000,000 channel-samples), else `err:anim.bake_limit_exceeded`; no `Keys` channel (`err:anim.already_keyed`).
   `MAX_BAKE_SAMPLES`, `MAX_REDUCE_SAMPLES` and `MAX_BAKE_WORK` bound the request, not the keys: the keys a bake writes are
   counted at commit against `MAX_KEYS_PER_CHANNEL` and `MAX_KEYS_PER_CLIP`, and an over-count is `err:key.limit_exceeded`
   from `cmd:anim.bake_commit` (limits.md §1, DEF-ANI-R1-021).
2. Emit `Effect::Job(AnimBake)`; the command returns the `JobId`. The job payload holds the `BakeSpec` and the clip value by
   value, in canonical bytes (rulings-r1 R2.7), and carries the `ContentHash` of that clip as the input identity that the commit
   checks. No state changes (no revision).

Job (pure, resumable in steps; ADR-0664). The counters are the units of ADR-1070, and every step is within
`JOB_STEP_BUDGET_UNITS` = 2^20 (ADR-1054):

- **AnimBake unit:** one key sample evaluated at one bake time of one channel, that is one pair `(channel, j)` of step 3.
  **AnimBake step:** one channel's sampling, whose units are its `M` samples. The step bound is
  `M <= MAX_BAKE_SAMPLES` = 1,000,000 < 2^20 (and `M <= 8,192` when `reduce` is true, §5 of limits.md). The job's
  sampling units total `U_b = M × C`, where `C` is the number of channels, and the gate bounds `U_b <= MAX_BAKE_WORK`
  (16,000,000).
- **CurveSimplify unit:** one key point examined by the reduction (curves.md §6.2). **CurveSimplify step:** one popped range,
  at most `M − 2 <= 8,190` units for `M <= 8,192`, within the budget. Its total per channel is `(M − 2)(M − 1) / 2` units.

3. For each channel in id order: compute values `v_j` at `t_j` (`Source`: the driver evaluated at its time base of §2.1;
   `AfterIk`: the static `qry:anim.solved_pose` (queries.md §2) at `t_j`: the `Rotation` or `Translation` of `bones[bone]` for a
   `BoneTransform` target (rest adapter value when absent, blending.md §7), else the `output` value). If that rule finds no rest value
   for the target, the job stops with `BakeOutput.rest_missing` set (§3.4) and no channels. An absent target never reaches
   this step, because the gate of step 1 refuses it; if one did, that would be an internal invariant violation and the job
   would report it the same way, so the commit refuses and writes nothing. This is one AnimBake step.
4. If `reduce` and `M >= 2`: apply the reduction of curves.md §6 with `tolerance` (the reduced points carry `Linear`
   segments). It runs one popped range per step and counts CurveSimplify units as curves.md §6.2 states. If `reduce` is true
   and `M < 2`, the single sample is kept. Otherwise keep all `M` samples with `AnimCurve::Linear`.

The job runs before its commit is decided, so a request that the commit later refuses (§5 of limits.md) still runs its
job; its units are bounded by the gate values above, and the commit refusal does not change the job's bound.

Commit (`cmd:anim.bake_commit`, one undo step):

5. Refuse with `err:anim.bake_stale` if the clip's current `ContentHash` differs from the job input; refuse with
   `err:anim.job_result_missing` if the job output is not in the derived store; refuse with `err:anim.rest_missing` (details
   `target` = `BakeOutput.rest_missing`) if that field is set.
6. Replace each channel's driver by `Keys` with fresh key ids (allocated by the command, in channel and key order) and
   `TangentMode::Auto`.

A bake without reduction writes `M` keys per channel, so the commit refuses a channel with `M > MAX_KEYS_PER_CHANNEL` (65,536)
with `err:key.limit_exceeded`. A bake of 1,000,000 samples is therefore refused at the request gate when `reduce` is true (above
`MAX_REDUCE_SAMPLES`), and at commit when `reduce` is false (above 65,536 keys); it is not admitted. The largest admitted requests
are stated in limits.md §5.

Baked keys are ordinary keys afterwards.

### REQ-ANI-043 — Bake sampling times and limits are normative

- **Statement:** Bake samples at the times of §3.2, refuses out-of-range rates, tolerances and sample counts with the stated errors, and never overwrites a channel that already holds keys.
- **Priority:** must

#### AC-ANI-043.1 — Sample times

- **Criterion:** For 1,000 random durations (1 to 3.6e9 µs) and rates (1 to 1000), the produced times equal the §3.2 formula, are strictly increasing, start at 0, and end at `D`; zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, bake_case,
        (holds(1 =< rate_hz(C) and rate_hz(C) =< 1000 and 1 =< duration(C) and duration(C) =< 3600000000)
        => holds(anim.bake_sample_times(C) == driver.bake_times(duration(C), rate_hz(C))
                 and array.get(anim.bake_sample_times(C), 0) == 0
                 and array.last(anim.bake_sample_times(C)) == duration(C)
                 and array.strictly_increasing(anim.bake_sample_times(C))))).
evidence := sampled(gen.BakeCase, 1000).
```

#### AC-ANI-043.2 — Limits and refusals

- **Criterion:** `rate_hz = 0` and `1001` are refused with `err:anim.bake_invalid`; a bake whose `M` exceeds 1,000,000 is refused with `err:anim.bake_limit_exceeded`; a `reduce = true` bake with `M = 8193` is refused with `err:anim.bake_limit_exceeded`; a bake whose `M × channels` exceeds 16,000,000 is refused with `err:anim.bake_limit_exceeded`; a `Keys` channel in the list is refused with `err:anim.already_keyed`. Zero accepted refusals in 1,000 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, bake_request,
        (holds(rate_hz(B) == 0 or rate_hz(B) == 1001) => holds(cmd:anim.bake(B) == Err("anim.bake_invalid")))
        & (holds(anim.sample_count(B) > 1000000) => holds(cmd:anim.bake(B) == Err("anim.bake_limit_exceeded")))
        & (holds(reduce(B) and anim.sample_count(B) == 8193) => holds(cmd:anim.bake(B) == Err("anim.bake_limit_exceeded")))
        & (holds(anim.sample_count(B) * array.len(channels(B)) > 16000000) => holds(cmd:anim.bake(B) == Err("anim.bake_limit_exceeded")))
        & (holds(anim.has_keys_channel(B)) => holds(cmd:anim.bake(B) == Err("anim.already_keyed")))).
evidence := sampled(gen.BakeRequest, 1000).
```

#### AC-ANI-043.3 — Job result equals the inline algorithm

- **Criterion:** For 500 random channels and specs, the keys produced by `cmd:anim.bake_commit` equal the values of the §3.3 algorithm at the times of §3.2 in `f64` bits (zero differences), and a commit after the clip changed returns `err:anim.bake_stale` in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, bake_commit_case, holds(anim.committed_key_values(C) == driver.bake_values(C)))
        & all(T, bake_stale_case, holds(cmd:anim.bake_commit(T) == Err("anim.bake_stale"))).
evidence := [sampled(gen.BakeCommitCase, 500), universal].
```

#### AC-ANI-043.4 — Limit codes are unified

- **Criterion:** Key-count refusals of `anim.key_pose`, `anim.bake_commit`, `clip.create_from_tag` and `clip.import_baked` return `err:key.limit_exceeded` in 100 % of 1,000 cases; `curve.simplify` returns `err:curve.simplify_limit` only above 8,192 keys; no command returns `err:clip.limit_exceeded` for a key count.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, key_count_refusal_case, holds(command_outcome(K) == Err("key.limit_exceeded")))
        & all(S, curve_simplify_case, (holds(cmd:curve.simplify(S) == Err("curve.simplify_limit")) => holds(key_count(S) > 8192)))
        & all(K, key_count_case, holds(command_outcome(K) \== Err("clip.limit_exceeded"))).
evidence := [sampled(gen.KeyCountRefusalCase, 1000), universal, universal].
```

#### AC-ANI-043.6 — Frame plan durations are clamped and bounded

- **Criterion:** For 10,000 random clips (durations 1 µs to `MAX_CLIP_DURATION_US`, rates 1 to 1000 Hz) and the boundary cases `D` in {1, 499, 500, 999} µs, `qry:anim.frame_plan` returns `duration_ms` in `1..=65535` for every item in 100 % of cases, each item's value equals `max(1, end_j − s_j)` of queries.md §4 (zero differences), and `total_ms` equals the sum of the items.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The boundary cases `D` in {1, 499, 500, 999} µs name no rate. Should each of them be checked at every rate from 1 to 1000 Hz, or at a rate the text does not name? The statement needs the rate of each boundary case, and the text gives none.

#### AC-ANI-043.5 — AfterIk samples the final output

- **Criterion:** For 500 random assets with IK chains, each channel baked at `AfterIk` equals the static `qry:anim.solved_pose` of the asset's binding (queries.md §2) at the sample times, taking for a `BoneTransform` target the `Rotation` or `Translation` of `bones[bone]` (or its rest adapter value when absent) and for every other target the `output` value, in `f64` bits; and a channel whose target no chain or class drives is refused with `err:anim.bake_invalid` (reason `ik_target_absent`) in 100 % of cases, by the gate of `cmd:anim.bake` with no job started (job count 0, checked with the job queue).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, afterik_asset_case, holds(anim.afterik_baked_values(C) == anim.afterik_pose_samples(C)))
        & all(G, afterik_absent_target_case, holds(cmd:anim.bake(G) == Err("anim.bake_invalid") and bake_reason(G) == "ik_target_absent" and job_count(G) == 0)).
evidence := [sampled(gen.AfterIkAsset, 500), universal].
```

### REQ-ANI-044 — Baked reduction stays within tolerance

- **Statement:** With `reduce = true`, the baked keys reconstruct the sampled values to within `tolerance` at every sample time, by the bound of curves.md §6.
- **Priority:** must

#### AC-ANI-044.1 — Reconstruction bound

- **Criterion:** For 500 random procedural channels (sine and noise, `D` up to 10 s, `R` up to 240 Hz) and `tolerance` in `[0, 0.05]`, the maximum over all sample times of `|reconstruction − sample|` is at most `tolerance + 1e-9`, zero violations.
- **Verification:** property
- **Class:** approximate
- **Tolerance:** `1e-9` absolute above `tolerance`.

```formal
statement := all(C, procedural_bake_case,
        (holds(0.0 =< tolerance(C) and tolerance(C) =< 0.05 and duration(C) =< 10000000 and rate_hz(C) =< 240)
        => holds(bake.max_reconstruction_error(C) =< tolerance(C) + 1.0e-9))).
evidence := sampled(gen.ProceduralBakeCase, 500).
```

#### AC-ANI-044.2 — Imported baked physics becomes keys

- **Criterion:** For 500 random baked sources with 1, 3 and 4 components per binding, `clip.import_baked` creates one channel per binding whose keys are the baked samples at the times of §3.2 (zero differences in `f64` bits), it is one undo step, and it refuses a target with keys already present with `err:anim.already_keyed` in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, baked_source_case,
        (holds(component_count(B) == 1 or component_count(B) == 3 or component_count(B) == 4)
        => holds(array.len(anim.import_channels(B)) == binding_count(B)
                 and anim.imported_keys(B) == anim.baked_samples(B)
                 and anim.import_undo_steps(B) == 1)))
        & all(R, import_existing_keys_case, holds(cmd:clip.import_baked(R) == Err("anim.already_keyed"))).
evidence := [sampled(gen.BakedSourceCase, 500), universal].
```

### 3.4 Job output (normative, ADR-0664)

### type:BakeOutput

- **Owner:** ANI

The output of the `AnimBake` job for one clip. Channels are listed in id order; keys are in time order with `Linear` segments.
The job never allocates ids; `cmd:anim.bake_commit` allocates the key ids in this order.

```rust
pub struct BakeOutput {
    pub channels: Vec<BakedClipChannel>,   // id order; empty when rest_missing is Some
    pub rest_missing: Option<ChannelTarget>, // set when an AfterIk sample found no rest value (drivers.md §3.3 step 3); the commit
                                           // refuses with err:anim.rest_missing (details target); None otherwise
}
```

### type:BakedClipChannel

- **Owner:** ANI

One element of `BakeOutput::channels`: the baked keys of one clip channel. Not PHY's `BakedChannel` (recording-modes.md §4.2).

```rust
pub struct BakedClipChannel {
    pub channel: Id<Channel>,
    pub keys: Vec<(TimeUs, ChannelValue)>, // strictly increasing times; kinds equal the target's value kind
}
```

## 4. Pose keying

`anim.key_pose` (commands in `clip-commands.md` §3) writes values of a pose at one time into keys. Its rules:

- For each entry `(channel, value)`: the channel must be `Keys` (else `err:key.driver_not_keys`); the value kind must match
  the target (`err:clip.value_kind_mismatch`).
- If the channel has a key at `time`, its value is replaced (the key keeps its id and curve). Otherwise a key is inserted
  with curve `Linear` for `Scalar`, `Vec3`, `Quat` and `Color` (`Quat` uses slerp), and `Constant` for `Bool`, `Int` and `Frame`.
- Tangents are `Auto` for new keys; existing tangent modes are kept.
- Inserting a key splits a segment, so the neighbour rule of curves.md §2.3 applies to every inserted key: a `Free` handle of the
  previous key's outgoing segment, of the next key's incoming segment, or of the new key's own handles that would leave its new
  bound refuses the whole command with `err:curve.handle_out_of_range`. Replacing the value of an existing key changes no time
  and no handle. Nothing is clamped.
- One command, one undo step, for all entries.

### REQ-ANI-045 — Pose keying writes exactly the given entries

- **Statement:** `anim.key_pose` changes only the channels named in its entries, at the given time, with the rules above.
- **Priority:** must

#### AC-ANI-045.1 — Only named channels change

- **Criterion:** For 1,000 random clips and entry lists, every channel not named in the entries is equal (`PartialEq` on the whole channel) before and after the command, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, key_pose_case, all(H, channel,
        (holds(array.any(anim.clip_channels(C), Same(H)) and (\+ array.any(anim.named_channels(C), Same(H))))
        => holds(anim.channel_after(C, H) == H)))).
evidence := sampled(gen.KeyPoseCase, 1000).
```

## 5. Sprite tags to clips

`clip.create_from_tag` converts an ASE tag into a clip with one `SpriteFrame` channel (model.md REQ-ANI-001). The frame
sequence, the key times and the loop mode follow this section.

### 5.1 Frame sequences (normative)

Let `F = [f_1 … f_n]` be the frames of the tag range in `Sprite::frame_order` order (`from` to `to`, inclusive), and
`rev(X)` the reverse of list `X`. Define:

```text
E_forward     = F
E_reverse     = rev(F)
E_pingpong    = F ++ rev(F[2 .. n−1])            // F without its first and last frame, reversed; n = 1 → [f_1]; n = 2 → F
E_pingpongrev = rev(F) ++ F[2 .. n−1]            // the mirror of E_pingpong
```

Let `E` be the entry of the tag's direction (`Tag::direction`, of `type:TagDirection`, owner ASE, `editor/pixel-editor/structure/types.md` §9;
the four rows of the table below are its four variants), `r` its repeat (`Tag::repeat`), and `S` the played sequence:

| Direction | `r = 0` (unbounded) | `r = 1` | `r >= 2` |
|---|---|---|---|
| Forward | `S = E`, loop | `S = E` | `S = E` repeated `r` times |
| Reverse | `S = E`, loop | `S = E` | `S = E` repeated `r` times |
| PingPong | `S = E_pingpong`, loop | `S = F` (one direction only) | `S = E_pingpong` repeated `⌊r/2⌋` times, followed by `F` when `r` is odd |
| PingPongReverse | `S = E_pingpongrev`, loop | `S = rev(F)` | `S = E_pingpongrev` repeated `⌊r/2⌋` times, followed by `rev(F)` when `r` is odd |

- Loop mode (ADR-0661): repeat `0` gives `LoopMode::Loop` with duration `Σ` durations of `S` (one cycle). Repeat `r >= 1`
  gives `LoopMode::Once` with duration `Σ` durations of the played sequence `S`, for all four directions.
- The sequence of the pass counts follows the ASE file specification of the Tags chunk (`references.md` §3): repeat 1
  plays a ping-pong in one direction only, and repeat 2 plays one direction and then the reverse.
- The sequence `S` has at most `MAX_KEYS_PER_CHANNEL` (65,536) entries; a longer expansion is refused with
  `err:key.limit_exceeded`.

### 5.2 Key times and values

For `S = [g_1 … g_m]` with durations `d_i = duration_ms(g_i)`:

```text
key_i.time = TimeUs(1000 × Σ_{j < i} d_j)        for i = 1..m    (key_1.time = 0)
key_i.value = Frame(g_i);   key_i.curve = Constant
clip.duration = TimeUs(1000 × Σ_j d_j)           (the loop cycle for loop clips, the total for once clips)
```

Key times are strictly increasing because every `d_j >= 1` ms (ASE invariant). The channel's `ChannelTarget` is
`SpriteFrame { sprite }`. `additive_ref = 0`.

The duration bound is checked before the clip is created: if `clip.duration` exceeds `MAX_CLIP_DURATION_US` (3,600,000,000 µs),
`cmd:clip.create_from_tag` refuses with `err:clip.duration_invalid` and creates nothing. The clip-count bound
(`MAX_CLIPS_PER_DOCUMENT`) is checked in the same gate, with `err:clip.limit_exceeded`.

This table is the single table of sprite-tag sequences. For a tag with repeat `r >= 1` the timeline (`editor/pixel-editor/timeline/playback.md`
§3.1, ADR-0488), `qry:frame.playback_at` and a clip made from the tag by `clip.create_from_tag` all play the sequence `S` of this
section, so they show the same frame at the same time (AC-ANI-046.3).

### REQ-ANI-046 — Tag expansion matches the normative table

- **Statement:** `clip.create_from_tag` produces the sequence `S`, the key times, the loop mode and the duration of §5 for every direction and repeat value, and refuses expansions longer than 65,536 keys.
- **Priority:** must

#### AC-ANI-046.1 — Table cases

- **Criterion:** For frames `[1,2,3,4]` with durations 100, 200, 300, 400 ms and every direction and repeat in `{0, 1, 2, 3, 4}`, the produced frame sequence, key times (µs), loop mode (`Loop` iff repeat is 0) and duration equal the table of §5.1 and §5.2 in 100 % of the 20 cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, tag_direction, all(R, tag_repeat,
        (holds(clip.create_from_tag_result(D, R, [1, 2, 3, 4], [100, 200, 300, 400]) == driver.tag_expansion(D, R))
        & holds((loop_mode(clip.create_from_tag_result(D, R, [1, 2, 3, 4], [100, 200, 300, 400])) == Loop()) == (R == 0))))).
evidence := exhaustive.
```

#### AC-ANI-046.2 — Frame timing matches ASE timing

- **Criterion:** For 500 random tags, the frame whose key time is `t` is the frame whose ASE start time (ms × 1000) is `t`, for every key (zero violations).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, sprite_tag_case, all(K, keyframe,
        (holds(array.any(tag_clip_keys(T), Same(K))) => holds(frame_start_ms(frame_value(K)) * 1000 == time(K))))).
evidence := sampled(gen.SpriteTagCase, 500).
```

#### AC-ANI-046.3 — Sprite-tag sequences agree with the timeline

- **Criterion:** For 1,000 random tags with 1 to 8 frames, all four directions, repeat counts 0 to 4 and durations 1 to 1000 ms, the clip made by `clip.create_from_tag` has `Constant` key values, in key order, equal to the sequence `S` of §5.1 (zero differences), and for 1,000 random clip times `t` in `[0, D]` the `SpriteFrame` value sampled at `local_time(t)` equals the frame whose interval of §5.2 contains `t`; this is the sequence that `qry:frame.playback_at` shows for the same tag (AC-ASE-531.2).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, sprite_tag_case,
        holds(tag_clip_key_values(T) == driver.played_sequence(T) and tag_clip_curves_constant(T) and frame_playback_sequence(T) == driver.played_sequence(T)))
        & all(P, tag_time_case,
        (holds(0 =< time_of(P) and time_of(P) =< tag_clip_duration(tag_of(P)))
        => holds(sprite_frame_sampled(tag_of(P), time_of(P)) == driver.interval_frame(tag_of(P), time_of(P))))).
evidence := [sampled(gen.SpriteTagCase, 1000), sampled(gen.TagTimeCase, 1000)].
```

## 6. Physics-driven animation as a layer

A physics layer (blending.md §1, class 3) holds `Recorded` channels. Physics layers are the way a recording drives a pose
live, without baking. Baking (§3) turns them into keys. The baked keys are produced by PHY's `sim.bake` (ADR-0608); ANI only
reads them.

## 7. Invariants

### INV-ANI-014 — Baked keys reproduce their driver

- **Statement:** For a bake without reduction, the keys reproduce the driver's values at every sample time exactly (bit-identical `f64`), by the Linear rule.
- **Verification:** property

```formal
statement := all(B, bake_request, (holds(reduce(B) == false) => holds(anim.linear_reconstruction(B) == anim.driver_sample_values(B)))).
evidence := universal.
```

### INV-ANI-015 — Tag-derived clips reproduce ASE timing

- **Statement:** For a tag-derived clip, the frame shown at clip time `t` (Constant rule) is the frame whose ASE interval contains `t` in the played sequence (§5).
- **Verification:** property

```formal
statement := all(P, tag_time_case,
        holds(0 =< time_of(P) and time_of(P) =< tag_clip_duration(tag_of(P)))
        => holds(sprite_frame_sampled(tag_of(P), time_of(P)) == driver.interval_frame(tag_of(P), time_of(P)))).
evidence := universal.
```
