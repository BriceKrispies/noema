# Product requirements: articulation, physics and animation

Owner: PRD. Source: `requirements/source-brief.md` sections 10, 11, 12. See `product.md` for the section map.

### REQ-PRD-047 — Articulation elements for every generated asset

- **Statement:** The product specifies and supports automatic and manual creation of skeleton hierarchies, bones, joints, joint limits, rest poses, bind poses, skinning weights, IK chains, IK targets, pole targets, foot contact points, attachment sockets, collision proxies and anatomical constraints.
- **Priority:** must
- **Realised by:** REQ-RIG-001, REQ-RIG-002, REQ-RIG-003, REQ-RIG-004, REQ-RIG-005, REQ-RIG-006, REQ-RIG-031, REQ-GRM-036, REQ-GRM-037, REQ-GRM-038, REQ-GRM-039, REQ-RIG-073, REQ-RIG-074

#### AC-PRD-047.1 — A generated quadruped carries every element with defined poses

- **Criterion:** A generated quadruped fixture contains every listed element, with rest and bind poses both defined and distinct, and passes the rigging validation of REQ-RIG-072 with zero issues.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_quadruped_fixture, every_listed_element].
do := [validate_rigging("REQ-RIG-072")].
expect := [every_listed_element_present == true, rest_pose_defined == true, bind_pose_defined == true, rest_pose \== bind_pose, rigging_validation_issues == 0].
```

### REQ-PRD-048 — Arbitrary anatomies, not humanoid-only

- **Statement:** The articulation system supports arbitrary generated anatomies, including fictional anatomies with arbitrary limb counts, and does not assume a humanoid skeleton.
- **Priority:** must
- **Realised by:** REQ-GRM-011, REQ-GRM-111, REQ-GRM-112, REQ-GRM-113, REQ-RIG-041

#### AC-PRD-048.1 — Fictional plans with varied limb counts build valid skeletons

- **Criterion:** The worked fictional plans of REQ-GRM-112 build skeletons that pass the REQ-RIG-041 validation, and each rejected plan fails with the code stated by REQ-GRM-113.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [worked_fictional_plans("REQ-GRM-112"), rejected_plans("REQ-GRM-113")].
do := [build_skeleton_from_each_worked_plan, validate_each_skeleton("REQ-RIG-041"), build_each_rejected_plan].
expect := [skeleton_validation("REQ-RIG-041") == Ok(), rejected_plan_result == Err(code_stated_by("REQ-GRM-113"))].
```

### REQ-PRD-049 — Generated creatures are animatable by an external engine

- **Statement:** Generated creatures are structurally capable of being animated by an external game engine, through exported skeleton, joint-limit, IK and skinning metadata.
- **Priority:** must
- **Realised by:** REQ-GRM-040, REQ-EXP-040, REQ-EXP-041, REQ-EXP-052

#### AC-PRD-049.1 — Reference consumer reproduces the pose from metadata

- **Criterion:** For each creature fixture, the reference consumer applies the exported skeleton, joint-limit and skinning metadata to a sampled pose and reproduces the pose and skinned vertex positions stated by REQ-EXP-052 exactly.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [each_creature_fixture, sampled_pose_of_each_fixture].
reference := ["REQ-EXP-052"].
tolerance := exact.
expect := [reproduced_pose == pose_stated_by("REQ-EXP-052"), reproduced_skinned_vertex_positions == positions_stated_by("REQ-EXP-052")].
```

### REQ-PRD-050 — Forward and inverse kinematics, skinning, retargeting and locomotion

- **Statement:** The product specifies and implements forward kinematics, inverse kinematics, constraint evaluation, skinning, retargeting, procedural locomotion and their validation.
- **Priority:** must
- **Realised by:** REQ-RIG-010, REQ-RIG-011, REQ-RIG-020, REQ-RIG-021, REQ-RIG-030, REQ-RIG-050, REQ-RIG-060, REQ-RIG-072

#### AC-PRD-050.1 — Two-bone IK reaches every reachable fixture target within 1e-9 m

- **Criterion:** For every two-bone fixture with bone lengths `l1` and `l2`, whose target lies at distance `d` from the root joint with `|l1 - l2| < d < l1 + l2`, whose `bones[0]` joint is `JointLimit::Free` and whose weight is 1, the end effector of the evaluation lies within 1e-9 m (`RIG_EPS_FRAME`, the bound stated by AC-RIG-020.1 (b)) of the target, and `reached` is true. Zero violations are allowed.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(T, two_bone_fixture,
        (holds(f64.abs(length1(T) - length2(T)) < root_target_distance(T)
               and root_target_distance(T) < length1(T) + length2(T)
               and joint_limit(first_bone(T)) == Free()
               and weight(T) == 1.0))
        => (holds(f64.abs(end_effector_distance_to_target(T)) =< 1.0e-9)
            & holds(reached(T) == true))).
evidence := universal.
```

#### AC-PRD-050.2 — Linear blend skinning equals the palette evaluation

- **Criterion:** For every skinning fixture, the linear blend skinning result of each vertex equals the palette evaluation stated by AC-RIG-030.1 and AC-RIG-030.2, compared bit for bit.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(V, skinning_vertex_case,
        holds(f64.bits(skinning.linear_blend_position(V)) == f64.bits(skinning.palette_position(V)))).
evidence := universal.
```

### REQ-PRD-051 — Physics representation covers the required body and constraint kinds

- **Statement:** The physics representation supports rigid bodies, articulated bodies, flexible beams, particle chains, springs, constraints, deformable meshes, collision volumes, displacement fields and anchored structures.
- **Priority:** must
- **Realised by:** REQ-PHY-004, REQ-PHY-006, REQ-PHY-013, REQ-PHY-024, REQ-PHY-029, REQ-PHY-030, REQ-PHY-059, REQ-PHY-061, REQ-PHY-062, REQ-PHY-066, REQ-GRM-553

#### AC-PRD-051.1 — Each body kind compiles to its fixed entity set

- **Criterion:** Each body kind fixture compiles to exactly the entity set stated by REQ-PHY-004, and each listed element passes its PHY validation for the accepted fixture and fails with the stated code for the rejected fixture. The compiled counts follow AC-PHY-066.1, the single authoritative count rule for the chain kinds, restated here exactly. For `BeamChain`, a chain of `n` particles has `n - 1` `Distance` constraints, `max(0, n - 2)` `Bending` constraints and one `Anchor` when the root is `Pinned`. For `ParticleChain`, it has `n - 1` `Distance` constraints, one `Anchor` when the root is `Pinned`, and `max(0, n - 2)` `Bending` constraints when `bending_compliance` is `Some` and no `Bending` constraints when it is `None`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, body_kind_fixture,
        holds(phys.compile(F) == fixture.stated_entity_set(F)))
    & all(E, listed_element_fixture,
        holds(phys.validate(accepted_fixture(E)) == Ok())
        & holds(phys.validate(rejected_fixture(E)) == Err(fixture.stated_code(E))))
    & all(C, beam_chain_case,
        holds(phys.count_distance(phys.compile(C)) == n(C) - 1)
        & holds(phys.count_bending(phys.compile(C)) == int.max(0, n(C) - 2))
        & holds(phys.count_anchor(phys.compile(C)) == (root_pinned(C) -> 1 ; 0)))
    & all(C, particle_chain_case,
        holds(phys.count_distance(phys.compile(C)) == n(C) - 1)
        & holds(phys.count_anchor(phys.compile(C)) == (root_pinned(C) -> 1 ; 0))
        & holds(phys.count_bending(phys.compile(C)) == (bending_compliance_some(C) -> int.max(0, n(C) - 2) ; 0))).
evidence := [exhaustive, exhaustive, universal, universal].
```

### REQ-PRD-052 — Interactive simulation of the required phenomena

- **Statement:** The simulation supports wind bending trees, wind moving grass, hair reacting to motion and wind, bushes reacting to character movement, clothing deformation, flexible tails, hanging vines, falling branches, water displacement, contact forces, gravity, impulses, drag, damping and elastic recovery.
- **Priority:** must
- **Realised by:** REQ-PHY-015, REQ-PHY-016, REQ-PHY-022, REQ-PHY-023, REQ-PHY-025, REQ-PHY-026, REQ-PHY-027, REQ-PHY-028, REQ-PHY-029, REQ-PHY-030, REQ-PHY-031, REQ-PHY-032, REQ-PHY-034

#### AC-PRD-052.1 — Each phenomenon replays bit-identically from its step count

- **Criterion:** For each phenomenon, the fixture scenario run for its stated step count reproduces its recorded trajectory bit for bit on replay, and the scenario's stated physical response (bending, recovery, break, displacement) occurs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [each_phenomenon_fixture_scenario].
do := [run_for_stated_step_count, replay_recording].
expect := [trajectory_bit_identical_to_recording == true, stated_physical_response_occurs == true].
```

### REQ-PRD-053 — Models, solvers, integration, timestep and stability

- **Statement:** The physics specifies its mathematical models, solver algorithms, integration method, timestep handling, numerical stability, collision detection, constraint ordering, deterministic execution boundaries and performance scaling.
- **Priority:** must
- **Realised by:** REQ-PHY-008, REQ-PHY-009, REQ-PHY-011, REQ-PHY-012, REQ-PHY-017, REQ-PHY-018, REQ-PHY-019, REQ-PHY-041

#### AC-PRD-053.1 — Fixed-step results are bit-identical across targets

- **Criterion:** For each physics fixture, the state after the fixed step count at the stated step rate is bit-identical on native x86-64, native aarch64 and wasm32.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [each_physics_fixture].
reference := ["native_x86_64_state", "native_aarch64_state"].
tolerance := exact.
expect := [state_wasm32 == state_native_x86_64, state_native_aarch64 == state_native_x86_64].
```

### REQ-PRD-054 — Interactive physics sandbox

- **Statement:** The product provides an interactive physics sandbox where users and MCP agents apply forces, move colliders, manipulate attachment points, inspect simulation state and reset simulations.
- **Priority:** must
- **Realised by:** REQ-PHY-033, REQ-PHY-034, REQ-PHY-035, REQ-PHY-057, REQ-UI-512

#### AC-PRD-054.1 — Sandbox actions and reset restore the initial state

- **Criterion:** A sandbox fixture applies one impulse, moves one collider and attaches one point, and after the reset command the state hash equals the initial state hash as stated by REQ-PHY-057.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sandbox_fixture].
do := [apply_impulse(1), move_collider(1), attach_point(1), reset].
expect := [state_hash_after_reset == initial_state_hash].
```

### REQ-PRD-055 — Recording, replay, and distinct preview, baked and exportable results

- **Statement:** Simulation experiments can be recorded and replayed exactly, and preview simulation, baked simulation and runtime-exportable physical descriptions are distinct kinds of result that no command interchanges.
- **Priority:** must
- **Realised by:** REQ-PHY-037, REQ-PHY-038, REQ-PHY-039, REQ-PHY-040, REQ-PHY-048

#### AC-PRD-055.1 — Recordings replay to identical hashes and result kinds stay distinct

- **Criterion:** Each recording replays to the state hash stored in it, and no command accepts a preview result where a baked or exportable result is required (REQ-PHY-038).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [each_recording].
do := [replay_each_recording, submit_preview_result_to_bake_or_export].
expect := [replayed_state_hash == stored_state_hash, commands_accepting_preview_where_baked_or_exportable_required == 0].
```

### REQ-PRD-056 — One animation model for all animation kinds

- **Statement:** Frame-by-frame pixel animation, skeletal animation, keyframe animation, procedural animation, physics-driven animation, morphing and deformation, animation blending, animation events, animation curves, animation layers and animation state machines are unified in one channel model.
- **Priority:** must
- **Realised by:** REQ-ANI-001, REQ-ANI-002, REQ-ANI-003, REQ-ANI-006, REQ-ANI-008, REQ-ANI-018, REQ-ANI-026, REQ-ANI-041, REQ-ANI-042

#### AC-PRD-056.1 — Each kind is a channel with exactly one driver

- **Criterion:** Each animation kind fixture is expressed as channels, each channel has exactly one driver as stated by REQ-ANI-003, and the blend pipeline of REQ-ANI-026 evaluates the fixture in its fixed five-class order.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, animation_kind_fixture,
        holds(anim.is_expressed_as_channels(F))
        & holds(anim.evaluated_class_order(F) == [0, 1, 2, 3, 4]))
    & all(C, fixture_channel_case,
        holds(array.len(anim.drivers_of(C)) == 1)).
evidence := [exhaustive, exhaustive].
```

### REQ-PRD-057 — Composition and conflict resolution of animation channels

- **Statement:** Animation systems compose and interact, and conflicting animation channels are resolved by a defined rule.
- **Priority:** must
- **Realised by:** REQ-ANI-026, REQ-ANI-027, REQ-ANI-028, REQ-ANI-029, REQ-ANI-031

#### AC-PRD-057.1 — Conflict winner follows class then index

- **Criterion:** For each conflicting channel fixture, the winning channel equals the class-then-index rule of REQ-ANI-031, and the blended values equal the override and additive formulas of REQ-ANI-027 and REQ-ANI-028 exactly.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, conflicting_channel_fixture,
        holds(blend.winning_source(F) == blend.last_in_class_then_index(F))
        & holds(blend.blended_value(F) == array.fold(blend.sources_in_class_then_index(F), blend.rest_value(F), blend.apply_by_own_mode))).
evidence := exhaustive.
```

### REQ-PRD-058 — Timeline, curve, onion-skin, scrubbing, playback, looping, retargeting and baking

- **Statement:** Animation supports timeline editing, curve editing, onion skinning, scrubbing, playback, recording, looping, retargeting and baking.
- **Priority:** must
- **Realised by:** REQ-ANI-011, REQ-ANI-013, REQ-ANI-014, REQ-ANI-043, REQ-ANI-044, REQ-ANI-049, REQ-ANI-051, REQ-UI-400, REQ-UI-405

#### AC-PRD-058.1 — Loop modes and retarget mapping match their tables

- **Criterion:** Loop fixtures for Once, Loop and PingPong match the mapping of REQ-ANI-011 at every sampled time, and retarget fixtures map every target by the REQ-ANI-049 rule exactly.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, loop_case,
        holds(anim.loop_mapping(C) == anim.stated_loop_mapping(C)))
    & all(R, retarget_fixture,
        holds(retarget.target_map(R) == retarget.stated_target_map(R))).
evidence := [universal, exhaustive].
```

### REQ-PRD-059 — Animation state machines and events

- **Statement:** Animation state machines are valid closed graphs with deterministic single transitions, exact exit rules and triggers consumed once, and animation events are ordered named markers that fire once per crossing.
- **Priority:** must
- **Realised by:** REQ-ANI-008, REQ-ANI-015, REQ-ANI-034, REQ-ANI-036, REQ-ANI-037, REQ-ANI-038, REQ-ANI-040

#### AC-PRD-059.1 — Each machine chooses one transition and consumes each trigger once

- **Criterion:** For each machine fixture, the transition chosen at each tick is the single transition that REQ-ANI-036 selects, and each trigger is consumed exactly once as stated by REQ-ANI-038.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, machine_tick_case,
        holds(sm.chosen_transition_at_tick(C) == sm.first_eligible(document(C), machine(C), runtime(C), sm.candidates(machine(C), current_state(C)), 0)))
    & all(T, machine_trigger_case,
        holds(sm.consumption_count(T) == 1)).
evidence := [universal, universal].
```

### REQ-PRD-060 — Every animation is inspectable, editable, reproducible and exportable

- **Statement:** Every animation can be inspected, edited, reproduced and exported, and its output at a given time is a pure function of stored state and time.
- **Priority:** must
- **Realised by:** REQ-ANI-017, REQ-EXP-045, REQ-EXP-053

#### AC-PRD-060.1 — Exported clip samples equal evaluated samples

- **Criterion:** Repeated evaluation of each animation at the same time yields identical output, and the exported clip samples equal the evaluated samples at every exported time, as stated by REQ-EXP-045.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [each_animation].
do := [evaluate_each_animation_twice_at_same_time, export_clip].
expect := [output_run_1 == output_run_2, exported_clip_samples == evaluated_samples_at_every_exported_time].
```
