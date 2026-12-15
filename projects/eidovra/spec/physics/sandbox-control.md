# Sandbox control: ticks, stable identifiers and per-boundary inputs

Owner: PHY. Decisions: ADR-0616 (ticks in core), ADR-0618 (identifiers, `at_step`, drag release), ADR-0623 (collider identifiers).
Requirements: REQ-PHY-052, REQ-PHY-055, REQ-PHY-056, REQ-PHY-068. Commands that use these rules are in `commands.md` §3 and `sandbox-control.md` is their normative definition.

## 1. Tick accounting in the core

`Command::App(AppCommand::Tick { now })` is a core command (ruling R2.5). While a session is `Running` (`sim-state` session states,
`sim-state.md` §6.1), the core handles it as follows, with integer arithmetic only:

```rust
pub struct TickAccount {
    pub tick_accounted: i128,  // microseconds × step_rate already run; set to now_us · step_rate at sim.play (below)
    pub step_rate: u32,         // SimConfig::step_rate (Hz)
}

/// Steps owed for a tick at `now_us` (microseconds since an arbitrary fixed origin supplied by the host).
pub fn steps_owed(account: &TickAccount, now_us: i128) -> u64 {
    let target = now_us * (account.step_rate as i128);             // units: µs × steps/s
    let owed = (target - account.tick_accounted).div_euclid(1_000_000);
    owed.clamp(0, MAX_STEPS_PER_COMMAND as i128) as u64
}
```

- The core computes `steps = steps_owed(account, now_us)`, runs `sim.step { count: steps }` (recorded as a step count, never a time),
  and advances `tick_accounted` by `steps · 1_000_000`. The advance is by the steps actually run, so a capped tick keeps the rest
  for the next tick.
- `now_us` is derived by the core from the `Tick` command: `now` is a `Timestamp` (contracts §8, Unix epoch milliseconds) and
  `now_us = (now.0 as i128) · 1000`, exact in `i128` (ADR-0624; `tick_accounted` is `i128`, ADR-1167 follow-up) for `|now|` at most `limit.timestamp_ms_max`. The adapter converts no time and issues no step count (rulings-r1 R2.5, ADR-0616,
  ADR-0624). The core never reads a clock.
- A `now_us` earlier than the previous `now_us` gives `steps_owed = 0` (the clamp), and `tick_accounted` is unchanged.
- `tick_accounted` is part of `SimState` (`sim-state.md` §2, field `tick_accounted`) so that the state hash covers it. When `sim.play`
  starts, it is set to `now_us · step_rate`, where `now_us` comes from the `now` field of the recorded `sim.play` command (`SimPlayArgs`,
  `commands.md` `cmd:sim.play`); the play time is an argument, so no replay reads a clock. The product is an exact integer (the unit is
  µs × steps/s), so no rounding is applied. `sim.init` sets `tick_accounted` to `0` (the session is `Paused`, and no tick runs before
  the first play). The first tick after play therefore owes `floor(0 / 1e6) = 0` steps at the play time. A rebuild at step 0 (`sim.set_config`,
  `sim.reset`) keeps `tick_accounted` unchanged, so the rebuilt `SimState` carries the same value and ticks continue without a catch-up jump.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.timestamp_ms_max` | `4398046511103` | milliseconds | `REQ-PHY-055` |

`limit.timestamp_ms_max` (2^42 − 1) bounds `|now|` of a `Timestamp` used by `sim.play` and by the `Tick` command: with `step_rate` at most 1000 (`SimConfig::step_rate`, `sim-state.md`), `|now_us · step_rate| < 2^62`, so the products and the differences of the accounted values are exact in `i64`, and are computed and stored in `i128` (ADR-0624, ADR-1167 follow-up, Q-E3).

Over any sequence of ticks the total steps equal `floor(T · step_rate / 1e6)` for the elapsed time `T` of the non-capped part (REQ-PHY-055).

Notation of the blocks of this file: `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; `v3.*` and `quat.*` are the componentwise or Hamilton operations of GEO, evaluated in the component order x, y, z (w last for a quaternion).

```noema sandbox.tick
def sandbox.now_us :: i64 -> i128.
sandbox.now_us(NowMs) := NowMs * 1000.

def sandbox.play_accounted :: i64 -> u32 -> i128.
sandbox.play_accounted(NowMs, StepRate) := sandbox.now_us(NowMs) * StepRate.

def sandbox.steps_owed :: i128 -> i128 -> u32 -> u64 -> u64.
sandbox.steps_owed(Accounted, NowUs, StepRate, MaxSteps) :=
    Owed is (NowUs * StepRate) - Accounted,
    ( Owed =< 0 -> 0 ; min(Owed / 1000000, MaxSteps) ).

def sandbox.accounted_next :: i128 -> u64 -> i128.
sandbox.accounted_next(Accounted, Steps) := Accounted + (Steps * 1000000).
```

All of it is exact integer arithmetic. `MaxSteps` is `MAX_STEPS_PER_COMMAND`. `sandbox.steps_owed` agrees with the Rust text: `div_euclid(1_000_000)` of a non-positive value is at most 0, which the clamp turns into 0, and for a positive value `/` is the floor (the operand is non-negative, as `mechanical-forms.md` section 2 requires). `sandbox.play_accounted` is the value `sim.play` stores in `tick_accounted`. The accounted values use `i128` (a timestamp argument stays `i64`); the bound of `limit.timestamp_ms_max` (section 1) keeps every product `now_us · step_rate` and every difference of two accounted values inside `i64`, so the results are those of the `i64` arithmetic.

## 2. Stable identifiers

```rust
/// Identifies a body across rebuilds of the same authored data.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct BodyId {
    pub owner: Id<Node>,        // the node that owns the body (DATA)
    pub part: BodyPart,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum BodyPart {
    Whole,                      // the single rigid body of a Rigid or Anchored node
    Bone(Id<Bone>),             // a bone of an Articulated body or a ChainSource::Bones chain
    Particle(u32),              // a particle index within its node's chain or deformable mesh
}

/// Identifies an anchor target across rebuilds.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum AnchorRef {
    /// The target of an authored `Anchor` constraint, by constraint id.
    Constraint(Id<Constraint>),
    /// The target of a `DeformableMesh` pin (`PinSpec::Vertex`), by owner node and its position in `DeformableSpec::pins`
    /// (`sim-state.md` §4.2 step 7, ADR-0626). Pins of `Anchored` bodies are not anchor targets.
    DeformablePin { node: Id<Node>, pin_index: u32 },
    /// The target of the generated `Anchor` of a `RootSpec::Pinned` chain root, by the owner node of the chain body. A node carries
    /// at most one body, so the node identifies the root across rebuilds (`sim-state.md` §4.2 step 7).
    RootPinned { node: Id<Node> },
}
```

- `SimState::bodies: BTreeMap<BodyId, u32>` maps each id to its index in `SimState::rigids` or `SimState::particles`
  (encoded by variant), filled as the build numbers the bodies (`sim-state.md` §4.2).

### 2.1 Collider identity

```rust
/// Identifies a collider of the build across rebuilds of the same authored data (ADR-0623).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct ColliderId {
    /// `Some(i)` for a collider of asset instance `i` in a scene session, `i` being ENV's instance order (`commands.md` §1.3).
    /// `None` for a collider of an asset session, and for a scene collider (`sim-state.md` §4.4), whose id ENV allocates.
    pub instance: Option<u32>,
    /// The authored id of the collider (`colliders.md` §1, prefix `col`). Unique in the project, never reused.
    pub collider: Id<Collider>,
}
```

- `SimState::colliders` is numbered in build order, and the build fills `SimState::collider_ids: BTreeMap<ColliderId, u32>` with each
  collider's index in `SimState::colliders` (the same pattern as `bodies`).
- `resolve_collider(state, id) -> Result<u32, PhysError>` is a lookup in that map. A missing id is `err:sim.collider_not_found`
  (`collider` = the `ColliderId`).
- Two instances of one asset share their `Id<Collider>` values, which is why a scene instance carries its `instance` index. The
  `instance` of an asset session is `None`, so the id of a collider does not depend on the scene it is placed in.
- `qry:sim.colliders` lists every collider with its `ColliderId` and its index (`queries.md` §2), so a client never guesses an index.
- `sim.move_collider` names its collider by `ColliderId` (`commands.md` §3). The recorded `SimInput::SetColliderTarget` keeps the resolved
  index, because a recording has exactly one build. `SimState::anchor_ids: Vec<AnchorRef>` is parallel to `SimState::anchor_targets` and `anchor_rest`.
- Resolution (`resolve_body(state, id) -> Result<BodyRef, PhysError>`) is a lookup in these tables. A missing id is `err:sim.body_not_found`
  (`body` = the `BodyId`) and a missing anchor is `err:sim.anchor_not_found` (`target` = the `AnchorRef`).
- Recorded inputs (`SimInput`) still hold `BodyRef` and indices, because a recording has exactly one build (`recording-modes.md` §2).
  The identifiers (`BodyId`, `AnchorRef`, `ColliderId`) are resolved only at command time, when the input is created.

## 3. Per-boundary inputs

`sim.apply_force`, `sim.apply_impulse`, `sim.move_collider`, `sim.drag_attachment` and `sim.drag_release` carry `at_step: u64`.
The command is refused with `err:sim.input_out_of_range` unless `at_step == state.step` at the time the command is applied, that is,
the input is scheduled for the next step (`sim-state.md` §5). The rule makes a per-boundary request from the viewport
(`frontend/workspaces/physics-experimentation.md` §7.4) reproducible: its step is named, not implied by the time it arrived.

## 4. Drag and release

- `sim.drag_attachment { anchor: AnchorRef, position: Vec3, at_step }` sets `anchor_targets[i]` to `position` (`SimInput::SetAnchorTarget`).
- `sim.drag_release { anchor: AnchorRef, at_step }` sets `anchor_targets[i]` to `anchor_rest[i]` (`SimInput::ReleaseAnchor { target: u32 }`).
  `anchor_rest[i]` is the world position of the target at build time, computed from the authored pin or constraint; it is never changed
  by a step.
- `sim.release_forces` does not change any anchor target; it removes applied forces only (`sim-state.md` §5, `ReleaseForces`).

## 5. Errors

| Condition | Error |
|---|---|
| `BodyId` not in the build table | `err:sim.body_not_found` |
| `AnchorRef` not in the build table | `err:sim.anchor_not_found` |
| `ColliderId` not in the build table | `err:sim.collider_not_found` |
| `at_step` differs from the next step, or a tick would run more than `MAX_STEPS_PER_COMMAND` (the excess is kept for the next tick, not an error) | `err:sim.input_out_of_range` for `at_step`; none for ticks |
| A description edit while the session is `Running` | `err:sim.running` |
