# Review ledger of WG-6700: animation, rigging and physics in the mechanical forms

Child of WG-6695, owner decision D11 of WG-6688: the specification is edited only to make behaviour mechanical, with its meaning preserved, and each edit cites its `REQ-` or `AC-` id. Branch `wg-6695-e3` of this repository (merges of `wg-6695-e3a`, `wg-6695-e3b`, `wg-6695-e3c`). The forms are `spec/traceability/mechanical-forms.md` (ADR-1116); `python tools/specval.py --check` validates them.

How to read a row. **Kind** is `restate` (the edit writes down what the cited text already decides), `derive` (a consequence of cited text that the text does not spell out) or `OQ` (the text leaves a choice open; the spec carries the marker `OQ-6700-<n>` and the question is in section 3). Nothing in an `OQ` row is decided.

Pieces. This file has the decision tables, the Gating, Effects, Limits and Generator fields, the limit tables and the generators of `spec/animation`, `spec/rigging` and `spec/physics` (sections 1 and 2 here, one row per cmd: or qry: section, 136 sections: 103 commands, 33 queries). The numeric passages (fenced `noema` blocks) are in three further ledgers, which are part of this one: `ledger-WG-6700-a.md` (animation, 25 blocks), `ledger-WG-6700-b.md` (rigging, 24 blocks), `ledger-WG-6700-c.md` (physics, 20 blocks). Each has its own edit rows and owner questions; section 3.2 lists them.

Other edits (each cites the id shown):
- `spec/animation/limits.md`: a Limits table of the 38 `limit.*` atoms the animation tables use (REQ-ANI-054, REQ-ANI-024, REQ-ANI-003, ADR-0668 for the two tick limits).
- `spec/rigging/commands.md` section 3: a Limits table of 10 atoms (REQ-RIG-080, REQ-RIG-042).
- `spec/physics/sim-state.md` section 8: a Limits table of 10 atoms (REQ-PHY-033 and the limit rows it restates).
- `spec/animation/anim-commands.md`, `clip-commands.md`, `queries.md`, `spec/rigging/commands.md`, `spec/physics/commands.md`, `queries.md`: a closing section "Decision tables" that defines the notation of the tables and lists the markers the file carries.
- `spec/animation/time.md`, `retarget-onion-playback.md`: the fork's `time.max_*` constants are replaced by the declared atoms `limit.max_tick_advance_ms`, `limit.max_playhead_us`, `limit.max_events_fired_per_tick`; the constants block of time.md is removed (no meaning change: same values).
- `tools/eidovra-spec/closure-WG-6700.json`: the closure of this task (136 decision tables, the behaviour fields of each).
- Merge repair: the physics fork's commit contained 20 blocks twice; the second copies, byte-identical, were removed.

## 1. Edits to the specification (decision tables and fields)

| # | File | Section | Id | Kind | Note |
|---|---|---|---|---|---|
| 1 | `animation/clip-commands.md` | `cmd:clip.create` | REQ-ANI-002, REQ-ANI-001, REQ-ANI-054 | restate | Algorithm line of the section: gates, name grammar, duration range, clip count, alloc_authored, insert; the Errors line is already in this order |
| 2 | `animation/clip-commands.md` | `cmd:clip.import_baked` | REQ-ANI-044, REQ-ANI-042, REQ-ANI-043 | restate | rows follow the Errors line; the ordering sentence `checked after err:clip.duplicate_target` is the only stated order inside the list and is kept; the algorithm paragraph defines the imported state |
| 3 | `animation/clip-commands.md` | `cmd:clip.delete` | REQ-ANI-002, REQ-ANI-009 | restate | Errors line order; algorithm: gates, collect referrers, refuse if any, remove |
| 4 | `animation/clip-commands.md` | `cmd:clip.rename` | REQ-ANI-002, REQ-ANI-054 | restate |  |
| 5 | `animation/clip-commands.md` | `cmd:clip.set_timing` | REQ-ANI-002, REQ-ANI-012, REQ-ANI-011 | restate | Algorithm: gates; range checks; max(all key times, all event times) <= duration; cycle_offset and AtTime exits <= duration; assign. `clip.reference_beyond` holds when a state of a machine using the clip has cycle_offset > Duration or a transition from it has AtTime(t) with t > Duration. The rows follow the Algorithm line: range checks (duration, additive_ref), then keys and events, then state references |
| 6 | `animation/clip-commands.md` | `cmd:clip.add_channel` | REQ-ANI-001, REQ-ANI-004, REQ-ANI-005 | restate |  |
| 7 | `animation/clip-commands.md` | `cmd:clip.remove_channel` | REQ-ANI-001 | restate |  |
| 8 | `animation/clip-commands.md` | `cmd:clip.set_channel_enabled` | REQ-ANI-005, REQ-ANI-030 | restate |  |
| 9 | `animation/clip-commands.md` | `cmd:clip.set_driver` | REQ-ANI-003, REQ-ANI-041, REQ-ANI-042 | restate | the Algorithm bullet says the shape is checked against the table of model.md before the parameters are checked, so driver_kind_mismatch precedes driver_invalid, against the order of the Errors line (the Algorithm bullet is the more specific text) |
| 10 | `animation/clip-commands.md` | `cmd:clip.add_event` | REQ-ANI-008, REQ-ANI-054 | restate |  |
| 11 | `animation/clip-commands.md` | `cmd:clip.remove_event` | REQ-ANI-008 | restate |  |
| 12 | `animation/clip-commands.md` | `cmd:clip.set_event` | REQ-ANI-008, REQ-ANI-054 | restate | `the errors of cmd:clip.add_event for the new values` is expanded to the three value codes; `clip.limit_exceeded` is not a value error and a replaced event does not add one, so it is not in the list |
| 13 | `animation/clip-commands.md` | `cmd:clip.create_from_tag` | REQ-ANI-001, REQ-ANI-006, REQ-ANI-046 | restate | the command takes no clip, so only the project and document gates apply |
| 14 | `animation/clip-commands.md` | `cmd:clip.retarget` | REQ-ANI-049, REQ-ANI-050, REQ-ANI-054 | restate | gates for source_clip as the Errors line says; under Drop the unmapped channel is omitted so the unmapped row holds only under Reject |
| 15 | `animation/clip-commands.md` | `cmd:clip.duplicate` | REQ-ANI-002, REQ-ANI-001, REQ-ANI-054 | restate |  |
| 16 | `animation/clip-commands.md` | `cmd:key.insert` | REQ-ANI-003, REQ-ANI-004, REQ-ANI-006 | restate |  |
| 17 | `animation/clip-commands.md` | `cmd:key.delete` | REQ-ANI-003 | restate |  |
| 18 | `animation/clip-commands.md` | `cmd:key.move` | REQ-ANI-003, REQ-ANI-025 | restate |  |
| 19 | `animation/clip-commands.md` | `cmd:key.set_value` | REQ-ANI-004, REQ-ANI-025 | restate |  |
| 20 | `animation/clip-commands.md` | `cmd:key.set_curve` | REQ-ANI-018, REQ-ANI-003 | restate |  |
| 21 | `animation/clip-commands.md` | `cmd:curve.set_tangents` | REQ-ANI-020, REQ-ANI-025 | restate | the Errors line lists handle_out_of_range first; a non-finite handle makes the bound test undefined, so the finiteness row precedes the bounds row (derived, OQ-6700-8); the quat row precedes it because a Free handle on a Quat key has no segment to bound |
| 22 | `animation/clip-commands.md` | `cmd:curve.simplify` | REQ-ANI-023, REQ-ANI-025, REQ-ANI-054 | restate | channel.all_linear: `curve.simplify_requires_linear` has no stated condition beyond its name; it is read as every segment of the channel being Linear (curves.md section 6) — see OQ-6700-9. A non-Keys channel is refused by the gate row of the table of cmd:key commands; here the Errors line has no `err:key.driver_not_keys`, so the unit holds for Keys channels only through `channel.all_linear` |
| 23 | `animation/clip-commands.md` | `cmd:curve.simplify_commit` | REQ-ANI-023 | restate | the Errors line lists key.driver_not_keys last; but a job can only have been started for a Keys channel, and the channel could have become non-Keys since: the row order follows the Errors line (stale first). OQ-6700-4 notes the driver check order of the key commands |
| 24 | `animation/clip-commands.md` | `cmd:curve.scale_time` | REQ-ANI-003, REQ-ANI-001, REQ-ANI-054 | restate |  |
| 25 | `animation/anim-commands.md` | `cmd:anim.bind` | REQ-ANI-007, REQ-ANI-026 | restate | the asset gate is stated in section 1 of the file; the result `()` and the empty binding are the Result line |
| 26 | `animation/anim-commands.md` | `cmd:anim.unbind` | REQ-ANI-007 | restate |  |
| 27 | `animation/anim-commands.md` | `cmd:anim.layer_add` | REQ-ANI-026, REQ-ANI-027, REQ-ANI-028 | restate | rows follow the Errors line. The `Satisfies` of the command lists REQ-ANI-054 nowhere, the limit rows are constrained by AC-ANI-054.2. OQ-6700-6: layers.md says `err:anim.speed_invalid` for a layer speed outside 1..=8000 while this Errors line has only `err:anim.layer_source_invalid`; the row follows the Errors line |
| 28 | `animation/anim-commands.md` | `cmd:anim.layer_remove` | REQ-ANI-026 | restate |  |
| 29 | `animation/anim-commands.md` | `cmd:anim.layer_set` | REQ-ANI-027, REQ-ANI-028, REQ-ANI-029 | restate | `the errors of cmd:anim.layer_add, and err:anim.layer_not_found` expanded; the layer count limit does not apply to a replacement (the layer list keeps its length), so `err:anim.layer_limit_exceeded` is dropped from this command's Errors |
| 30 | `animation/anim-commands.md` | `cmd:anim.layer_reorder` | REQ-ANI-031 | restate |  |
| 31 | `animation/anim-commands.md` | `cmd:anim.key_pose` | REQ-ANI-045, REQ-ANI-004, REQ-ANI-006 | restate | the clip.channel_not_found gate of clip-commands section 1 item 4 applies per entry here and not to the payload; the whole-command refusal is stated by the Errors line |
| 32 | `animation/anim-commands.md` | `cmd:anim.bake` | REQ-ANI-043, REQ-ANI-044, REQ-ANI-041 | restate | drivers.md section 3.1 step 2: the command emits Effect::Job(AnimBake) and returns the JobId; the job payload also holds the clip value by hash (drivers.md line 258 names the clip value) |
| 33 | `animation/anim-commands.md` | `cmd:anim.bake_commit` | REQ-ANI-043, REQ-ANI-044, REQ-ANI-054 | restate |  |
| 34 | `animation/anim-commands.md` | `cmd:anim.play` | REQ-ANI-013, REQ-ANI-014, REQ-ANI-015 | restate |  |
| 35 | `animation/anim-commands.md` | `cmd:anim.pause` | REQ-ANI-013 | restate |  |
| 36 | `animation/anim-commands.md` | `cmd:anim.stop` | REQ-ANI-013 | restate |  |
| 37 | `animation/anim-commands.md` | `cmd:anim.seek` | REQ-ANI-013, REQ-ANI-017, REQ-ANI-054 | restate |  |
| 38 | `animation/anim-commands.md` | `cmd:anim.step` | REQ-ANI-016 | restate |  |
| 39 | `animation/anim-commands.md` | `cmd:anim.set_speed` | REQ-ANI-014, REQ-ANI-054 | restate |  |
| 40 | `animation/anim-commands.md` | `cmd:animstate.create` | REQ-ANI-034, REQ-ANI-035, REQ-ANI-054 | restate | the payload has a field named `state`, which clashes with the variable `State` of the application state: the variable is `State_` |
| 41 | `animation/anim-commands.md` | `cmd:animstate.delete` | REQ-ANI-034 | restate |  |
| 42 | `animation/anim-commands.md` | `cmd:animstate.set_base` | REQ-ANI-034, REQ-ANI-036 | restate |  |
| 43 | `animation/anim-commands.md` | `cmd:animstate.clear_base` | REQ-ANI-034 | restate |  |
| 44 | `animation/anim-commands.md` | `cmd:animstate.add_state` | REQ-ANI-034, REQ-ANI-054 | restate |  |
| 45 | `animation/anim-commands.md` | `cmd:animstate.remove_state` | REQ-ANI-034 | restate |  |
| 46 | `animation/anim-commands.md` | `cmd:animstate.set_state` | REQ-ANI-034, REQ-ANI-035, REQ-ANI-054 | restate | `as cmd:animstate.add_state, except state_exists is replaced by state_not_found`: expanded; the states count limit is kept as the text says `as add_state` although a replacement leaves the count unchanged, so the row cannot match (OQ-6700-11). The text gives no order for exit_time_invalid; it is placed last |
| 47 | `animation/anim-commands.md` | `cmd:animstate.add_param` | REQ-ANI-035, REQ-ANI-054 | restate |  |
| 48 | `animation/anim-commands.md` | `cmd:animstate.remove_param` | REQ-ANI-035 | restate |  |
| 49 | `animation/anim-commands.md` | `cmd:animstate.set_transition` | REQ-ANI-036, REQ-ANI-037, REQ-ANI-038 | restate |  |
| 50 | `animation/anim-commands.md` | `cmd:animstate.remove_transition` | REQ-ANI-036 | restate |  |
| 51 | `animation/anim-commands.md` | `cmd:animstate.set_param` | REQ-ANI-035, REQ-ANI-038 | restate |  |
| 52 | `animation/queries.md` | `qry:anim.evaluate` | REQ-ANI-017, REQ-ANI-026, REQ-ANI-031 | restate | document row first: the lookups of the other rows need the document, the Errors line lists it last |
| 53 | `animation/queries.md` | `qry:anim.solved_pose` | REQ-ANI-033 | restate |  |
| 54 | `animation/queries.md` | `qry:anim.playback` | REQ-ANI-013 | restate |  |
| 55 | `animation/queries.md` | `qry:anim.onion` | REQ-ANI-051, REQ-ANI-052, REQ-ANI-054 | restate |  |
| 56 | `animation/queries.md` | `qry:anim.events` | REQ-ANI-015, REQ-ANI-054 | restate |  |
| 57 | `animation/queries.md` | `qry:clip.list` | REQ-ANI-002 | restate |  |
| 58 | `animation/queries.md` | `qry:clip.get` | REQ-ANI-001, REQ-ANI-003, REQ-ANI-008 | restate |  |
| 59 | `animation/queries.md` | `qry:clip.referrers` | REQ-ANI-009 | restate |  |
| 60 | `animation/queries.md` | `qry:key.list` | REQ-ANI-003, REQ-ANI-018 | restate |  |
| 61 | `animation/queries.md` | `qry:curve.value` | REQ-ANI-012, REQ-ANI-019, REQ-ANI-021 | restate |  |
| 62 | `animation/queries.md` | `qry:curve.samples` | REQ-ANI-012, REQ-ANI-019, REQ-ANI-024 | restate |  |
| 63 | `animation/queries.md` | `qry:animstate.describe` | REQ-ANI-034, REQ-ANI-036 | restate |  |
| 64 | `animation/queries.md` | `qry:anim.frame_plan` | REQ-ANI-043, REQ-ANI-054 | restate |  |
| 65 | `rigging/commands.md` | `cmd:rig.generate_skeleton` | REQ-RIG-040, REQ-RIG-041, REQ-RIG-080 | restate | DATA gate rows first, as for every command that names an asset and a node; the four invalid_skeleton rows carry the rules no_geometry, too_few_vertices, disconnected_mesh, degenerate_joint (rows 4 to 7); too_few_vertices precedes disconnected_mesh because a one-vertex mesh has no edge and would otherwise never report too_few_vertices (generation.md section 2.2) |
| 66 | `rigging/commands.md` | `cmd:rig.set_bind_pose` | REQ-RIG-004, REQ-RIG-080 | restate | the order is the Payload text: step 1, step 2 (bone ids, then the ik map), then the skin refusal; the Errors line is reordered to match the rows |
| 67 | `rigging/commands.md` | `cmd:bone.create` | REQ-RIG-001, REQ-RIG-002, REQ-RIG-003 | restate |  |
| 68 | `rigging/commands.md` | `cmd:bone.update` | REQ-RIG-002, REQ-RIG-003, REQ-RIG-013 | restate |  |
| 69 | `rigging/commands.md` | `cmd:bone.remove` | REQ-RIG-001, REQ-RIG-080 | restate |  |
| 70 | `rigging/commands.md` | `cmd:ik.chain_create` | REQ-RIG-020, REQ-RIG-021, REQ-RIG-022 | restate |  |
| 71 | `rigging/commands.md` | `cmd:ik.chain_update` | REQ-RIG-020, REQ-RIG-021, REQ-RIG-080 | restate |  |
| 72 | `rigging/commands.md` | `cmd:ik.chain_remove` | REQ-RIG-080 | restate |  |
| 73 | `rigging/commands.md` | `cmd:ik.contact_set` | REQ-RIG-006, REQ-RIG-080 | restate |  |
| 74 | `rigging/commands.md` | `cmd:ik.contact_remove` | REQ-RIG-080 | restate |  |
| 75 | `rigging/commands.md` | `cmd:skin.auto_weights` | REQ-RIG-042, REQ-RIG-031, REQ-RIG-080 | restate |  |
| 76 | `rigging/commands.md` | `cmd:skin.set_weights` | REQ-RIG-031, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 77 | `rigging/commands.md` | `cmd:skin.remap_vertices` | REQ-RIG-033, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 78 | `rigging/commands.md` | `cmd:socket.create` | REQ-RIG-005, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 79 | `rigging/commands.md` | `cmd:socket.update` | REQ-RIG-005, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 80 | `rigging/commands.md` | `cmd:socket.remove` | REQ-RIG-080, REQ-RIG-083 | restate |  |
| 81 | `rigging/commands.md` | `cmd:pose.set_bone` | REQ-RIG-011, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 82 | `rigging/commands.md` | `cmd:pose.set_ik_target` | REQ-RIG-020, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 83 | `rigging/commands.md` | `cmd:pose.reset` | REQ-RIG-004, REQ-RIG-080, REQ-RIG-083 | restate |  |
| 84 | `rigging/commands.md` | `cmd:pose.retarget` | REQ-RIG-050, REQ-RIG-051, REQ-RIG-080 | restate |  |
| 85 | `rigging/commands.md` | `qry:rig.validate` | REQ-RIG-072, REQ-RIG-081 | restate |  |
| 86 | `rigging/commands.md` | `qry:rig.evaluate` | REQ-RIG-010, REQ-RIG-011, REQ-RIG-081 | restate |  |
| 87 | `rigging/commands.md` | `qry:rig.retarget_map` | REQ-RIG-050, REQ-RIG-081 | restate |  |
| 88 | `rigging/commands.md` | `qry:skin.deform` | REQ-RIG-030, REQ-RIG-081, REQ-RIG-083 | restate |  |
| 89 | `rigging/commands.md` | `qry:pose.session` | REQ-RIG-081 | restate |  |
| 90 | `rigging/commands.md` | `qry:pose.limit_status` | REQ-RIG-081, REQ-RIG-083 | restate |  |
| 91 | `rigging/commands.md` | `qry:pose.locomotion` | REQ-RIG-060, REQ-RIG-061, REQ-RIG-062 | restate |  |
| 92 | `physics/commands.md` | `cmd:physics.body_set` | REQ-PHY-004, REQ-PHY-005, REQ-PHY-042 | restate | rows follow the Errors line; the algorithm line says gates, validate body (bodies.md section 7), replace the component; the explicit `drag_area` is stored (bodies.md section 2) |
| 93 | `physics/commands.md` | `cmd:physics.body_remove` | REQ-PHY-004, REQ-PHY-042 | restate |  |
| 94 | `physics/commands.md` | `cmd:physics.collider_add` | REQ-PHY-006, REQ-PHY-007, REQ-PHY-042 | restate |  |
| 95 | `physics/commands.md` | `cmd:physics.collider_set` | REQ-PHY-006, REQ-PHY-007, REQ-PHY-042 | restate |  |
| 96 | `physics/commands.md` | `cmd:physics.collider_remove` | REQ-PHY-006, REQ-PHY-042 | restate |  |
| 97 | `physics/commands.md` | `cmd:physics.constraint_add` | REQ-PHY-013, REQ-PHY-014, REQ-PHY-042 | restate |  |
| 98 | `physics/commands.md` | `cmd:physics.constraint_set` | REQ-PHY-013, REQ-PHY-014, REQ-PHY-042 | restate |  |
| 99 | `physics/commands.md` | `cmd:physics.constraint_remove` | REQ-PHY-013, REQ-PHY-042 | restate |  |
| 100 | `physics/commands.md` | `cmd:physics.material_set` | REQ-PHY-050, REQ-PHY-057 | restate | the document row first: an asset is looked up in a document. The Errors field of this command has no project gate codes (it lists asset.not_found and document.not_found only), so the project gate rows of the other physics.* commands are absent (OQ-6700-14) |
| 101 | `physics/commands.md` | `cmd:physics.force_default_set` | REQ-PHY-050, REQ-PHY-057 | restate |  |
| 102 | `physics/commands.md` | `cmd:sim.init` | REQ-PHY-033, REQ-PHY-011, REQ-PHY-036 | restate | `sim.init` replaces any session simulation; the recording and job refusals are the last two codes of the Errors line (OQ-6700-5: the Errors line puts them after the build errors, so a build is run before the refusal) |
| 103 | `physics/commands.md` | `cmd:sim.stop` | REQ-PHY-033 | restate |  |
| 104 | `physics/commands.md` | `cmd:sim.play` | REQ-PHY-033, REQ-PHY-043 | restate |  |
| 105 | `physics/commands.md` | `cmd:sim.pause` | REQ-PHY-033 | restate |  |
| 106 | `physics/commands.md` | `cmd:sim.step` | REQ-PHY-011, REQ-PHY-020, REQ-PHY-033 | restate |  |
| 107 | `physics/commands.md` | `cmd:sim.reset` | REQ-PHY-033, REQ-PHY-042 | restate | `plus the build errors of sim.init` expanded to the seven build codes of sim.init (not unstable_parameters, which is not listed for reset, and not recording_active, which reset resolves by ending the recording) |
| 108 | `physics/commands.md` | `cmd:sim.set_config` | REQ-PHY-017, REQ-PHY-011, REQ-PHY-033 | restate |  |
| 109 | `physics/commands.md` | `cmd:sim.apply_force` | REQ-PHY-033, REQ-PHY-032 | restate |  |
| 110 | `physics/commands.md` | `cmd:sim.apply_impulse` | REQ-PHY-033, REQ-PHY-032 | restate | the Errors line names `non-finite impulse`; the optional application point `At` is also an input and a non-finite value is read as input_invalid by the same rule (derived) |
| 111 | `physics/commands.md` | `cmd:sim.move_collider` | REQ-PHY-033, REQ-PHY-028, REQ-PHY-068 | restate |  |
| 112 | `physics/commands.md` | `cmd:sim.drag_attachment` | REQ-PHY-033, REQ-PHY-031, REQ-PHY-056 | restate | the input is `SimInput::SetAnchorTarget` (sim-state.md section 5); `sim.set_driver` and `sim.poke_water` carry no `at_step`, so their input takes effect at the next step |
| 113 | `physics/commands.md` | `cmd:sim.drag_release` | REQ-PHY-033, REQ-PHY-056 | restate |  |
| 114 | `physics/commands.md` | `cmd:sim.set_driver` | REQ-PHY-027, REQ-PHY-030, REQ-PHY-033 | restate |  |
| 115 | `physics/commands.md` | `cmd:sim.set_force_fields` | REQ-PHY-023, REQ-PHY-022, REQ-PHY-033 | restate |  |
| 116 | `physics/commands.md` | `cmd:sim.poke_water` | REQ-PHY-025, REQ-PHY-033 | restate |  |
| 117 | `physics/commands.md` | `cmd:sim.release_forces` | REQ-PHY-033 | restate |  |
| 118 | `physics/commands.md` | `cmd:sim.record_start` | REQ-PHY-037, REQ-PHY-036 | restate |  |
| 119 | `physics/commands.md` | `cmd:sim.record_stop` | REQ-PHY-037, REQ-PHY-038 | restate |  |
| 120 | `physics/commands.md` | `cmd:sim.replay` | REQ-PHY-037, REQ-PHY-045 | restate |  |
| 121 | `physics/commands.md` | `cmd:sim.bake` | REQ-PHY-039, REQ-PHY-038, REQ-PHY-045 | restate |  |
| 122 | `physics/recording-modes.md` | `cmd:sim.load_recording` | REQ-PHY-048 | restate |  |
| 123 | `physics/recording-modes.md` | `cmd:sim.pin_baked` | REQ-PHY-067 | restate |  |
| 124 | `physics/queries.md` | `qry:physics.describe` | REQ-PHY-040, REQ-PHY-038 | restate | the Errors line says `invalid_parameter` when the authored data does not build; any build error is read as that code by the text, so the row tests the existence of a build error |
| 125 | `physics/queries.md` | `qry:physics.check` | REQ-PHY-011, REQ-PHY-036, REQ-PHY-043 | restate | the Errors field names `validate.project_not_open` and `asset.not_found` and not `project.not_found`; the project gate keeps one row, the open-project row |
| 126 | `physics/queries.md` | `qry:sim.state` | REQ-PHY-035, REQ-PHY-033 | restate |  |
| 127 | `physics/queries.md` | `qry:sim.bodies` | REQ-PHY-035 | restate |  |
| 128 | `physics/queries.md` | `qry:sim.body` | REQ-PHY-035 | restate |  |
| 129 | `physics/queries.md` | `qry:sim.colliders` | REQ-PHY-068 | restate |  |
| 130 | `physics/queries.md` | `qry:sim.contacts` | REQ-PHY-035, REQ-PHY-033 | restate |  |
| 131 | `physics/queries.md` | `qry:sim.events` | REQ-PHY-035, REQ-PHY-031 | restate |  |
| 132 | `physics/queries.md` | `qry:sim.diagnostics` | REQ-PHY-017, REQ-PHY-035 | restate |  |
| 133 | `physics/queries.md` | `qry:sim.field_sample` | REQ-PHY-024, REQ-PHY-025, REQ-PHY-035 | restate |  |
| 134 | `physics/queries.md` | `qry:sim.energy` | REQ-PHY-035, REQ-PHY-016 | restate |  |
| 135 | `physics/queries.md` | `qry:sim.recording_info` | REQ-PHY-037 | restate |  |
| 136 | `physics/queries.md` | `qry:sim.recordings` | REQ-PHY-049 | restate | the Errors field names `err:validate.project_not_open` (DATA) only |

## 2. Generators

Generators (`gen.*` blocks, `traceability/mechanical-forms.md` section 7), one per touched type, added to the section that creates it: `gen.ClipCreate` (`cmd:clip.create`, AC-ANI-054.1), `gen.FramePlan` (`qry:anim.frame_plan`, AC-ANI-043.6), `gen.SkinSetWeights` (`cmd:skin.set_weights`, REQ-RIG-080, AC-RIG-083.3), `gen.ApplyForce` (`cmd:sim.apply_force`, AC-PHY-056.1). They draw valid payloads only; refusal cases are tables of explicit values. The sub-seed with an index and `array.tabulate` they use are not in section 7 of the forms document (OQ-6700-30).

## 3. Owner questions

### 3.1 Questions of this part (decision tables)

Numbers 1 to 49 are this part; 50 to 79 are the animation numerics, 80 to 109 the rigging numerics, 110 to 139 the physics numerics. Numbers not listed were not used.

| Id | Where | Question | Options | Recommendation |
|---|---|---|---|---|
| OQ-6700-1 | every `noema` block over `f64` | The text does not say that `+ - * /` on `f64` in a block is one IEEE-754 binary64 operation, rounded to nearest-even, in the written order. | (a) that convention, stated once in the forms document; (b) per-file notation paragraphs | (a); until then each block's notation paragraph states it **Resolved (owner rule 1 (float rule), 2026-12-11):** Float rule: every notation paragraph of bodies, forces-fields, solver, constraints, sandbox-control and queries now refers to traceability/mechanical-forms.md section 2; the two prose notes of commands.md and queries.md were reworded the same way. |
| OQ-6700-3 | every command table | Which effects a document command emits. The area's text says a command returns the new state, its result and no effects (`clip-commands.md` section 1 item 8, `data-model/operations.md` section 1 item 6) and PER records the revision; the decision on OQ-6695-7 has `cmd:sprite.create` emit `eff:Store`. | (a) `Effects: none` and the result list `[]` (what the text says); (b) `eff:Store` like `cmd:sprite.create` | (a) for ANI, RIG and the authored `physics.*` commands, until the owner rules the whole of DATA the same way **Resolved (owner rule 2 (Store rule), 2026-12-11):** Store rule: the ten authored physics.* commands (commands.md) have Effects eff:Store and their success row ends with Store(history_append(Document)); cmd:sim.pin_baked (recording-modes.md) changes the project pin table, so its success row ends with Store(history_append(Project)) after its object store effect; sim.* and session commands and cmd:sim.record_stop (Store(object_put)) emit no history entry. |
| OQ-6700-4 | `cmd:key.*`, `cmd:curve.set_tangents`, `cmd:curve.simplify_commit` | Position of `channel.is_keys` (`err:key.driver_not_keys`) among the rows: the `Errors` fields list it before or after the key lookup depending on the command. | (a) after `err:clip.channel_not_found`, before the key lookup (a key cannot be looked up in a channel that holds none); (b) after the key lookup | (a) **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: key and tangent commands test `channel.is_keys` after `err:clip.channel_not_found` and before the key lookup; cmd:curve.simplify gained the same row 6, and cmd:curve.simplify_commit moved its is_keys row before the job checks, with its Errors field reordered to match. |
| OQ-6700-5 | every table with several failing checks | The order in which several failing checks are reported. | (a) gates, then the order of the `Errors` field, except where the section's Algorithm text states another (as OQ-6695-1 decided for `cmd:sprite.create`); (b) another fixed order | (a), applied **Resolved (ledger recommendation, 2026-12-11):** commands.md section 5 and queries.md section 4 state the order: gates first, then the Errors order, unless the section's Algorithm states another; the marker lists were removed. |
| OQ-6700-6 | `cmd:anim.layer_add`, `cmd:anim.layer_set` | A layer speed outside `1..=8000`: `err:anim.layer_source_invalid` by the `Errors` field, `err:anim.speed_invalid` by `limits.md` and AC-ANI-054.6. | (a) `err:anim.layer_source_invalid`; (b) `err:anim.speed_invalid`, adding the code to the `Errors` fields | (b), the code the limit table and the criterion name **Resolved (ledger recommendation, 2026-12-11):** Option (b) applied: cmd:anim.layer_add and cmd:anim.layer_set gained row 8 `layer.speed_invalid` → `err:anim.speed_invalid` (AC-ANI-054.6, limits.md), listed in both Errors fields after layer_source_invalid; row 7 keeps the source check (non-clip speed 1000, offset 0) and the errors.md row is unchanged. |
| OQ-6700-8 | `cmd:curve.set_tangents` | A non-finite handle is tested (`err:key.value_invalid`) before the bounds of a `Free` handle (`err:curve.handle_out_of_range`), though the `Errors` field lists the bounds first. | (a) non-finite first; (b) bounds first | (a), a bound test on a non-finite value has no meaning **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: cmd:curve.set_tangents Errors field now lists tangent_mode_invalid, key.value_invalid, then handle_out_of_range, the order of its rows; the clip-commands prose states the non-finite-first rule. |
| OQ-6700-9 | `cmd:curve.simplify`, `cmd:curve.simplify_commit` | A channel whose driver is not `Keys` is reported as `err:curve.simplify_requires_linear`, because the `Errors` field of `cmd:curve.simplify` has no `err:key.driver_not_keys`. | (a) as applied; (b) add `err:key.driver_not_keys` to `cmd:curve.simplify` | (b) **Resolved (ledger recommendation, 2026-12-11):** Option (b) applied: cmd:curve.simplify gained the Errors code err:key.driver_not_keys and row 6 (is_keys) before the tolerance row; the procedural-channel prose in clip-commands now says so. |
| OQ-6700-11 | `cmd:animstate.set_state` | The state-count limit row copied from `cmd:animstate.add_state` cannot hold for a replacement. | (a) keep the row (never true for a replacement); (b) delete the row and the code from this command | (b) **Resolved (ledger recommendation, 2026-12-11):** Option (b) applied: the state-count row and the err:animstate.limit_exceeded code are removed from cmd:animstate.set_state (rows renumbered 9 to 12, Limits and Errors fields updated, prose states that add_state alone tests the count). |
| OQ-6700-12 | `qry:curve.samples` | The `Errors` field puts `err:anim.recording_unavailable` before `err:curve.samples_limit`; the table tests the count range first. | (a) count range first (a property of the payload); (b) the field's order | (a) **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: qry:curve.samples Errors field lists err:curve.samples_limit before err:anim.recording_unavailable, the order of its rows. |
| OQ-6700-14 | rigging and physics authored commands | The `Errors` fields name no project, document or asset gate codes (only `cmd:rig.generate_skeleton` names DATA's), and some name `err:bone.not_found` for a missing skeleton. | (a) tables have no gate rows where the field names none; (b) add the DATA gates to every command | (b), the document gate REQ-DATA-034 requires them **Resolved (ledger recommendation, 2026-12-11):** cmd:physics.material_set and cmd:physics.force_default_set gained the project gate rows (project.known, project.open) and the two codes in Errors; the other authored commands already carried them. |
| OQ-6700-15 | `cmd:rig.generate_skeleton` | No code for `MeshSkeletonOptions` outside `2 <= max_joints <= RIG_FPGS_MAX_POINTS` or `min_branch` outside `[0.01, 0.5]`. | (a) `err:rig.invalid_skeleton` with a new rule; (b) `err:rig.limit_exceeded`; (c) a new code | (a) **Resolved (ledger recommendation, 2026-12-11):** Added a row to cmd:rig.generate_skeleton with err:rig.invalid_skeleton and rule options for max_joints or min_branch outside the MeshSkeletonOptions ranges, and listed the rule in the section 6 table. |
| OQ-6700-18 | `cmd:pose.*`, `qry:rig.evaluate`, `qry:skin.deform`, `qry:pose.limit_status` | Order of `err:pose.invalid_value` against `err:pose.bone_not_found` and `err:ik.chain_not_found`: the `Errors` fields list the bone and chain codes first, E1 of `transform-fk.md` lists the unit-band check before them. | (a) lookups first (as the fields); (b) value check first (as E1) | (a) **Resolved (ledger recommendation, 2026-12-11):** Applied lookups first: the bone and chain checks precede the value checks in every pose and query table, and E1 of transform-fk.md now states the bone and chain checks before the unit-band and swing checks. |
| OQ-6700-19 | `cmd:sim.record_stop` | The text names the store write of the recording object and not the effect. | (a) `eff:Store(object_put(Hash))`; (b) no effect (the object lives in the session) | (a) **Resolved (ledger recommendation, 2026-12-11):** cmd:sim.record_stop keeps eff:Store(object_put(Hash)) as its own effect; the prose names the effect; no history entry (the command changes no document or project). |
| OQ-6700-20 | `cmd:sim.step` | `count == 0` returns `Stepped(.., 0, [])` before `err:sim.job_active`; the `Errors` field lists `job_active` after `limit_exceeded`. | (a) as applied (a no-op even with a job active); (b) `err:sim.job_active` first | (b) **Resolved (ledger recommendation, 2026-12-11):** cmd:sim.step: err:sim.job_active is row 2, the count-0 no-op is row 3 (rows renumbered, the old row 9 removed); Errors field and Algorithm sentence updated. |
| OQ-6700-22 | `cmd:physics.constraint_add`, `cmd:physics.constraint_set` | The code for a `Hinge` endpoint that is not a rigid body. | (a) `err:physics.invalid_parameter` (as the row); (b) a new code | (a) **Resolved (ledger recommendation, 2026-12-11):** constraint_add row 7 and constraint_set row 8: a Hinge endpoint that is not a rigid body is err:physics.invalid_parameter; prose and markers updated. |
| OQ-6700-23 | `cmd:sim.replay`, `cmd:sim.bake` | `err:sim.replay_diverged` is listed in the `Errors` field but the text says it is the failure of the job, so the row can never hold at command time. | (a) keep the row with `false`; (b) remove the code from the commands and list it on the job result | (b) **Resolved (ledger recommendation, 2026-12-11):** err:sim.replay_diverged removed from the Errors fields and rows of cmd:sim.replay and cmd:sim.bake (rows renumbered); the prose says it is the job's failure carried on the job result (recording-modes.md section 2.2). |
| OQ-6700-24 | `qry:sim.energy` | The order of the kinetic and potential sums, the order of the potential term products, the grouping of the rotational term and the initial value of a sum are not stated; no clause written. | (a) bodies then particles ascending by id, sums from `0.0`; (b) fixed-tree reduction (contracts section 10 rule 5) | (b) **Resolved (ledger recommendation, 2026-12-11):** qry:sim.energy (queries.md section 2.2): each sum is a fixed-tree reduction over its list in build order (bodies then particles; Gravity fields then entities; alive constraints in build order), potential product ((-m)*dot)*scale, rotational term per component, empty sum 0.0. |
| OQ-6700-25 | `qry:sim.field_at` (bilinear) | The product form of the weights, and whether the value of a clamped edge cell is exact (`(1 - Fx) * V + Fx * V` need not equal `V`). | (a) the formula as written; (b) return the edge cell's value exactly | (b), the text says "returns the value of the nearest edge cell" **Resolved (ledger recommendation, 2026-12-11):** qry:sim.field_sample: each axis of the cell coordinate is clamped to [0, dims-1] before the fractions are taken, so an out-of-grid axis takes the edge value exactly (fraction 0); the product form of the four weights is stated in the prose. |
| OQ-6700-26 | `cmd:physics.collider_add` | Which limit applies to an asset: the `Errors` field names `err:physics.limit_exceeded` without a limit. | (a) `MAX_COLLIDERS` (the only limit a new collider changes); (b) the total of body-like items | (a) **Resolved (ledger recommendation, 2026-12-11):** cmd:physics.collider_add: the prose names limit.max_colliders as the only limit a new collider changes; row 10 unchanged. |
| OQ-6700-27 | `cmd:sim.apply_force` | The text says "greater than" and does not say whether the length or its square is compared, nor how `MAX_FORCE_ACCELERATION * mass` is rounded. | (a) `sqrt(F.F) > max * mass`; (b) `F.F > (max * mass)^2` | (a) **Resolved (ledger recommendation, 2026-12-11):** cmd:sim.apply_force row 5 compares sqrt(v3.dot(Force, Force)) with limit.max_force_acceleration * sim.body_mass; prose states the one-multiplication product and the IEEE comparison. |
| OQ-6700-28 | `qry:physics.describe` | Every build error is reported as `err:physics.invalid_parameter`, because the `Errors` field lists only that. | (a) as applied; (b) report the code of `qry:physics.check` | (b) **Resolved (ledger recommendation, 2026-12-11):** qry:physics.describe keeps err:physics.invalid_parameter for every build failure; the prose points to qry:physics.check for the build codes. |
| OQ-6700-29 | `qry:sim.bodies`, `qry:sim.colliders` | The text says "more than `MAX_QUERY_ROWS` rows requested" but the query has no row-count parameter. | (a) test the number of rows the result would have; (b) add a parameter | (a) **Resolved (ledger recommendation, 2026-12-11):** qry:sim.bodies and qry:sim.colliders test the number of rows the result would have (sim.body_count and collider_count rows); prose and marker updated. |
| OQ-6700-30 | generators | `seed.derive(S, "name", K)` (a sub-seed with an index), `array.tabulate` and a signed `rand.range` are not in section 7 of the forms document. | (a) add them to section 7; (b) restrict generators to what section 7 has | (a) **Resolved (owner rule 3 (grammar), 2026-12-11):** Generator form: gen.ApplyForce draws its three force components from indexed sub-seeds seed.derive(Seed, "component", K) through a helper gen.force_component (the form mechanical-forms section 7 now states); list entry removed. |

Unused numbers (2, 7, 10, 13, 16, 17, 21) were reserved while converting and are not in the spec.

### 3.2 Questions of the numeric passages

Each fork's ledger has the full table (id, where, question, options, recommendation); they are part of this ledger.

- Animation (`ledger-WG-6700-a.md`): OQ-6700-50 powers and association in `x(s)`, `y(s)`, `fade(f)` (recommend the written expansion, left to right); 51 renormalisation of a slerp result (apply only outside the band); 52 grouping of `interp_i` in the simplifier (the one-division form of section 4); 53 sign of a negated zero handle (exact negation); 54 saturation of `p1` and the interval events fire in (events fire up to the maximum); 56 term order of `mul_quat`, `mul_vec3`, `conjugate` (GEO, cross-area, see below); 57 sum order in `fbm` (ascending, from `0.0`); 59 grouping of the Euler chain (left); 60 normalisation of a recorded Quat (the `normalize` of curves.md section 5).
- Rigging (`ledger-WG-6700-b.md`): OQ-6700-81 order in `body(n)` (left unwritten); 82 `frac` of a negative argument (`x - floor(x)`); 83 distance to a closed segment (clamped projection); 84 sign of a clamp at `w = 0` and for `Free`; 85 `A^2` and `pi`; 86 unparenthesised `(x)` chains left to right; 87 Jacobi update order (old values); 88 "projected orthogonal" form; 89 `iterations` after a FABRIK stretch (1); 90 the zero-length normal test (absolute, strict); 91 no eligible entry in quantisation (unreachable); 92 `rotate` versus GEO `mul_vec3` differ in the last bit; 93 heading-unit rule for NaN; 94 `cos(30 deg)` (a decimal literal).
- Physics (`ledger-WG-6700-c.md`): OQ-6700-110 speed clamp (compare `|v|`, scale `v * (max / |v|)`); 111 rotational part of a projection, contact arm and relative velocity; 112 component order of dot products and lengths; 113 degenerate-direction test `|d| < 1e-12` against `v.v >= 1e-24`; 114 order and constants of printed formulas and `pi`; 115 `i128` in the tick accounting; 116 checkpoint at `end_step`.

### 3.3 Cross-area notes

- GEO (OQ-6700-56, 92): the term order of `Quat::mul_quat`, `mul_vec3` and `conjugate` is not written in `vectors-transform.md`; ANI, RIG and PHY blocks read it differently in the last bit, and AC-RIG-051.5 and AC-ANI-049 compare bits. The rule belongs to GEO.
- Contracts / forms document: the f64 convention (OQ-6700-1), the generator forms (OQ-6700-30) and `math.round_half_even_div` (defined once in `clip-commands.md`, used by `clip.scale_time`; it belongs in the forms document section 2) are shared definitions.
- Tooling: `census.py` and `noema_forms.py` hard-code the marker pattern `OQ-6695-<n>`, so a Ref cell citing only an `OQ-6700-n` marker is not accepted; every such cell also cites a REQ or AC id, and the census cannot count `OQ-6700` markers. Recommend generalising the pattern to `OQ-\d+-\d+`.
- DATA: the document gate REQ-DATA-034 and the project gates have no table of their own; each table repeats the gate rows (OQ-6700-14).
- ASE `sprite.md`: `gen.SpriteCreate` is the model of the generators here; `str.printable_ascii` is used by `gen.ClipCreate` from there.
- The `Errors` field of `cmd:curve.simplify`, `cmd:animstate.set_state`, `cmd:sim.replay` and `cmd:sim.bake` lists codes that can never hold (OQ-6700-9, 11, 23); that is a text question, not a form question.
