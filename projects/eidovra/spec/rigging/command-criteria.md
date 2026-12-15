# Acceptance criteria of commands and queries

Owner: RIG. Index: [index.md](index.md). Commands and queries: [commands.md](commands.md). Tests: [tests.md](tests.md).

These criteria give each command and query of [commands.md](commands.md) an observable result (REQ-RIG-083),
the error and undo rules of every command (REQ-RIG-080), the purity of the queries (REQ-RIG-081), and the
payload encoding (REQ-RIG-082). They were moved here from commands.md to keep that file within its size budget;
the identifiers are unchanged.

### REQ-RIG-080 — Commands are atomic, listed in their error table, and undone as one step

- **Statement:** Each command either applies completely or leaves the state unchanged; it returns only the error codes listed in its `Errors` field; a successful document command is one undo step; session commands produce no revision.
- **Priority:** must

#### AC-RIG-080.1 — Errors are declared

- **Criterion:** For 1,000 fuzzed payloads per command of this file, every returned error code is listed in that command's `Errors` field, and every failure returns the input state unchanged (same `ContentHash`), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, rig.fuzzed_call_batch, all(I, u64, all(R, cmd_result,
        holds(I < array.len(calls(B)) and R == rig.run_call(array.at(calls(B), I)))
        => (holds((\+ result.is_ok(R)))
            => holds(array.any(cmd.errors_field(call_command(array.at(calls(B), I))), Same(result.error_code(R)))
                     and state_hash(cmd.state_after(R, call_state(array.at(calls(B), I)))) == state_hash(call_state(array.at(calls(B), I)))))))).
evidence := sampled(gen.FuzzedCallBatch(1000), 1).
```

#### AC-RIG-080.2 — Undo granularity

- **Criterion:** For 1,000 random sequences of document commands from this file, each successful command adds exactly one revision and one undo step, and undoing it restores the prior `ContentHash`, in 100% of cases; `pose.*` session commands add no revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, rig.document_command_sequence, all(I, u64, all(R, cmd_result,
        holds(I < array.len(calls(Q))
              and R == rig.run_call_in_state(array.at(calls(Q), I), rig.state_before_step(Q, I)))
        => ((holds(result.is_ok(R) and (\+ str.starts_with(call_command(array.at(calls(Q), I)), "cmd:pose.")))
             => holds(persistence.revision_count(cmd.state_after(R, rig.state_before_step(Q, I)), document(array.at(calls(Q), I)))
                      == persistence.revision_count(rig.state_before_step(Q, I), document(array.at(calls(Q), I))) + 1
                      and persistence.undo_steps(cmd.state_after(R, rig.state_before_step(Q, I)), document(array.at(calls(Q), I)))
                          == persistence.undo_steps(rig.state_before_step(Q, I), document(array.at(calls(Q), I))) + 1
                      and state_hash(persistence.undo(cmd.state_after(R, rig.state_before_step(Q, I)), document(array.at(calls(Q), I))))
                          == state_hash(rig.state_before_step(Q, I))))
            & (holds(result.is_ok(R) and str.starts_with(call_command(array.at(calls(Q), I)), "cmd:pose."))
               => holds(persistence.revision_count(cmd.state_after(R, rig.state_before_step(Q, I)), document(array.at(calls(Q), I)))
                        == persistence.revision_count(rig.state_before_step(Q, I), document(array.at(calls(Q), I))))))))).
evidence := sampled(gen.DocumentCommandSequence, 1000).
```

#### AC-RIG-080.3 — Limits before change

- **Criterion:** A command whose payload exceeds a limit of §3 returns `err:rig.limit_exceeded` before any change is applied; the state is unchanged in 100% of 1,000 generated cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, rig.over_limit_call, all(R, cmd_result,
        holds(R == rig.run_call(C))
        => holds(R == Err("rig.limit_exceeded")
                 and state_hash(cmd.state_after(R, call_state(C))) == state_hash(call_state(C))))).
evidence := sampled(gen.OverLimitCall, 1000).
```

#### AC-RIG-080.4 — Command size bound

- **Criterion:** A `cmd:skin.set_weights` payload of 65 536 entries with 2 raw influences each (131 072 raw influences in total) has a canonical encoding of at most 4 MiB (4 194 304 bytes), and a payload with one more raw influence is refused with `err:rig.limit_exceeded` (`limit = 131072`) before any change, in 100% of 1,000 generated cases at each size.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, rig.set_weights_payload,
        holds(array.len(entries(P)) == limit.max_weight_entries_per_command
              and weights.raw_total(entries(P)) == limit.max_raw_influences_per_command)
        => holds(array.len(canon.encode.SkinSetWeightsPayload(P)) =< 4194304))
    & all(P, rig.set_weights_payload, all(R, cmd_result,
        holds(weights.raw_total(entries(P)) == limit.max_raw_influences_per_command + 1
              and R == cmd:skin.set_weights(document(P), asset(P), node(P), entries(P), state(P)))
        => holds(R == Err("rig.limit_exceeded")
                 and err.detail(R, "limit") == limit.max_raw_influences_per_command
                 and state_hash(cmd.state_after(R, state(P))) == state_hash(state(P))))).
evidence := [sampled(gen.SetWeightsPayloadAtLimit, 1000), sampled(gen.SetWeightsPayloadOneOverLimit, 1000)].
```

### REQ-RIG-081 — Queries are pure and never change state

- **Statement:** Each query of this file returns its result from its parameters and the state, has no effects, and leaves the state unchanged.
- **Priority:** must

#### AC-RIG-081.1 — No state change

- **Criterion:** For 10,000 random query calls across the queries of this file, the `ContentHash` of the state before and after the call is equal and the effect list is empty, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, rig.query_call, all(T, rig.query_run,
        holds(T == arch.run_query(call_query(Q), call_state(Q)))
        => holds(state_hash(query_state(T)) == state_hash(call_state(Q)) and query_effects(T) == []))).
evidence := sampled(gen.QueryCall, 10000).
```

### REQ-RIG-082 — Payloads round-trip through JSON with the field rules of ARCH

- **Statement:** Every payload and result type of this file serializes to JSON and deserializes to an equal value, with unknown and missing fields rejected as ARCH requires. `FieldPatch` values use the encoding of §2.
- **Priority:** must

#### AC-RIG-082.1 — Round trip

- **Criterion:** For each command and query of this file, a generated sample serializes, deserializes to an equal value and re-serializes to identical bytes, in 100% of samples.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_sample(each_command_and_query_of("spec/rigging/command-criteria.md"))].
forward := serialize(sample).
backward := deserialize(serialize(sample)).
expect := [deserialize(serialize(sample)) == sample, serialize(deserialize(serialize(sample))) == serialize(sample)].
```

#### AC-RIG-082.2 — Field patch encoding

- **Criterion:** For 10,000 generated `FieldPatch<T>` values, `Keep` serializes to `null`, `Clear` to `"clear"` and `Set(v)` to `{"set": v}`; each deserializes back to the same variant; a `null` in a field of type `FieldPatch` is never read as `Set`, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(10000, field_patch_value)].
forward := serialize(patch).
backward := deserialize(serialize(patch)).
samples := 10000.
expect := [serialize(Keep()) == Null(), serialize(Clear()) == "clear", serialize(Set(value)) == Object([Pair("set", value)]), deserialize(serialize(patch)) == patch, is_set(deserialize_field_patch(Null())) == false].
```

### REQ-RIG-083 — Each command and query has a behavioural criterion

- **Statement:** Each command or query of this file, other than the pure identity of an id, has a criterion stating its observable result or state change.
- **Priority:** must

#### AC-RIG-083.1 — Bind pose set

- **Criterion:** For 1,000 generated skeletons without a skin, after a successful `cmd:rig.set_bind_pose` the stored `Skeleton::bind_pose` equals the payload pose bit for bit; on a skeleton with a skin the command returns `err:bone.skin_rebind_required` in 100% of 1,000 cases with the state unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.bind_pose_set_case, all(R, cmd_result,
        holds(R == cmd:rig.set_bind_pose(document(C), asset(C), node(C), pose(C), state(C)))
        => ((holds((\+ has_skin(C)) and result.is_ok(R))
            => holds(pose.bits(bind_pose(skeleton.of(cmd.state_after(R, state(C)), asset(C), node(C)))) == pose.bits(pose(C))))
           & (holds(has_skin(C))
              => holds(R == Err("bone.skin_rebind_required")
                       and state_hash(cmd.state_after(R, state(C))) == state_hash(state(C))))))).
evidence := sampled(gen.BindPoseSetCase, 1000).
```

#### AC-RIG-083.2 — Socket frame

- **Criterion:** For 10,000 generated sockets, after `cmd:socket.create` or `cmd:socket.update` the socket's world frame in an evaluation equals `W(bone) ∘ local` within 1e-12 on every matrix entry, and `cmd:socket.remove` removes exactly the named socket, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(K, rig.socket_write_case, all(R, cmd_result,
        holds(R == rig.run_socket_write(K) and result.is_ok(R))
        => holds(rigid.matrix_max_abs_diff(
                     socket.world_frame(result.ok(fk.evaluate(skeleton.of(cmd.state_after(R, state(K)), asset(K), node(K)), pose(K))), written_socket(R)),
                     fk.compose(array.at(world(result.ok(fk.evaluate(skeleton.of(cmd.state_after(R, state(K)), asset(K), node(K)), pose(K)))),
                                         export_index(skeleton.of(cmd.state_after(R, state(K)), asset(K), node(K)), bone(written_socket(R)))),
                                rigid.of_transform(local(written_socket(R))))) =< 1.0e-12)))
    & all(K, rig.socket_remove_case, all(R, cmd_result,
        holds(R == cmd:socket.remove(document(K), asset(K), node(K), socket(K), state(K)) and result.is_ok(R))
        => holds(asset.sockets(cmd.state_after(R, state(K)), asset(K)) == map.remove(asset.sockets(state(K), asset(K)), socket(K))))).
evidence := [sampled(gen.SocketWriteCase, 10000), sampled(gen.SocketRemoveCase, 10000)].
```

#### AC-RIG-083.3 — Set weights

- **Criterion:** For 10,000 generated entry lists, after `cmd:skin.set_weights` each listed vertex holds its normalised raw influences (skinning.md §4.1), unlisted vertices keep their influences, and a Skin created by the command gives every unlisted vertex the single nearest-bone influence of skinning.md §5; INV-RIG-003 holds for every vertex, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.set_weights_case, all(R, cmd_result,
        holds(R == cmd:skin.set_weights(document(C), asset(C), node(C), entries(C), state(C)) and result.is_ok(R))
        => (all(V, u64,
              holds(array.any(array.map(vertex, entries(C)), Same(V)))
              => holds(skin.influences_of(cmd.state_after(R, state(C)), asset(C), node(C), V)
                       == skin.normalise(skin.last_raw_entry(entries(C), V))))
            & all(V, u64,
                holds((\+ array.any(array.map(vertex, entries(C)), Same(V))) and skin.has_skin(state(C), asset(C), node(C)))
                => holds(skin.influences_of(cmd.state_after(R, state(C)), asset(C), node(C), V)
                         == skin.influences_of(state(C), asset(C), node(C), V)))
            & all(V, u64,
                holds((\+ array.any(array.map(vertex, entries(C)), Same(V))) and (\+ skin.has_skin(state(C), asset(C), node(C)))
                      and V < mesh.vertex_count(state(C), asset(C), node(C)))
                => holds(skin.influences_of(cmd.state_after(R, state(C)), asset(C), node(C), V)
                         == skin.fresh_vertex_influence(skeleton.of(state(C), asset(C), node(C)), mesh.vertex_position(state(C), asset(C), node(C), V))))
            & all(V, u64,
                holds(V < mesh.vertex_count(state(C), asset(C), node(C)))
                => holds(skin.vertex_valid(skin.influences_of(cmd.state_after(R, state(C)), asset(C), node(C), V))))))).
evidence := sampled(gen.SetWeightsCase, 10000).
```

#### AC-RIG-083.4 — Remap

- **Criterion:** For 10,000 random vertex-map chains of one to four levels applied by `cmd:skin.remap_vertices`, the stored skin equals the merge of skinning.md §5 computed from the previous skin over the composed chain, bit for bit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.remap_chain_case, all(R, cmd_result,
        holds(array.len(vertex_maps(C)) >= 1 and array.len(vertex_maps(C)) =< 4
              and R == cmd:skin.remap_vertices(document(C), asset(C), node(C), vertex_maps(C), state(C))
              and result.is_ok(R))
        => holds(skin.bits(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)))
                 == skin.bits(skin.merge_over_chain(skin.of(state(C), asset(C), node(C)), vertex_maps(C)))))).
evidence := sampled(gen.RemapChainCase, 10000).
```

#### AC-RIG-083.5 — Automatic weights job equals the inline result

- **Criterion:** For 1,000 random meshes and skeletons above `RIG_JOB_VERTEX_THRESHOLD`, the weights installed from the job are bit-identical to those of the inline computation on the same inputs, in 100% of cases; a job whose request hashes differ from the current hashes at arrival is discarded with the state unchanged, in 100% of 1,000 cases. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, rig.auto_weights_case,
        holds(mesh.vertex_count(state(M), asset(M), node(M)) >= limit.rig_job_vertex_threshold)
        => holds(weights.bits(rig.job_installed_weights(M)) == weights.bits(rig.inline_weights(M))))
    & all(M, rig.stale_job_case, all(R, cmd_result,
        holds(R == rig.deliver_job_result(M))
        => holds(rig.job_request_hashes(M) \== rig.current_hashes(state(M))
                 => holds(state_hash(cmd.state_after(R, state(M))) == state_hash(state(M)))))).
evidence := [sampled(gen.AutoWeightsAboveJobThreshold, 1000), sampled(gen.StaleJobCase, 1000)].
```

#### AC-RIG-083.6 — Deformation query

- **Criterion:** For 10,000 random skins and poses, the `DeformedMesh` of `qry:skin.deform` equals the output of skinning.md §3 applied to the palette of `qry:rig.evaluate` for the same pose, bit for bit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.skin_pose_case,
        holds(mesh.bits(result.ok(qry:skin.deform(asset(C), node(C), pose(C), state(C))))
              == mesh.bits(skin.apply_palette(skin.of(state(C), asset(C), node(C)), palette(result.ok(qry:rig.evaluate(asset(C), node(C), pose(C), state(C)))))))).
evidence := sampled(gen.SkinPoseCase, 10000).
```

#### AC-RIG-083.7 — Session pose entry

- **Criterion:** For 10,000 random `cmd:pose.set_bone` payloads with rotations inside the unit band and inside the swing domain of their ball limits, the session pose entry afterwards equals the normalised rotation and the translation of the payload, bit for bit, and a rotation outside the band or with `d.x ≤ 0` on a ball-limited bone is refused with the state unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, rig.pose_set_bone_case, all(R, cmd_result,
        holds(R == cmd:pose.set_bone(document(B), asset(B), node(B), bone(B), rotation(B), translation(B), state(B)))
        => ((holds(f64.abs(quat.length(rotation(B)) - 1.0) =< geo.eps_unit
                   and ((\+ rig.ball_limited(skeleton.of(state(B), asset(B), node(B)), bone(B)))
                        or x(fk.swing_dir(rotation(B))) > 0.0))
            => holds(result.is_ok(R)
                     and pose.entry(pose.session_of(cmd.state_after(R, state(B)), document(B)), bone(B))
                         == BonePose(quat.normalize(rotation(B)), translation(B))))
           & (holds(f64.abs(quat.length(rotation(B)) - 1.0) > geo.eps_unit
                    or (rig.ball_limited(skeleton.of(state(B), asset(B), node(B)), bone(B)) and x(fk.swing_dir(rotation(B))) =< 0.0))
              => holds(R == Err("pose.invalid_value")
                       and state_hash(cmd.state_after(R, state(B))) == state_hash(state(B))))))).
evidence := sampled(gen.PoseSetBoneCase, 10000).
```

#### AC-RIG-083.8 — Session pose reset

- **Criterion:** For 10,000 random session poses, `cmd:pose.reset` with `All` gives `Pose::rest()`, and with `Bones(list)` removes exactly the entries of the listed bones and keeps the others, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.pose_reset_case, all(R, cmd_result,
        (holds(R == cmd:pose.reset(document(C), asset(C), node(C), All(), state(C)) and result.is_ok(R))
         => holds(pose.session_of(cmd.state_after(R, state(C)), document(C)) == pose.rest()))
        & (holds(R == cmd:pose.reset(document(C), asset(C), node(C), Bones(listed(C)), state(C)) and result.is_ok(R))
           => holds(pose.session_of(cmd.state_after(R, state(C)), document(C))
                    == pose.without_entries(pose.session_of(state(C), document(C)), listed(C)))))).
evidence := sampled(gen.PoseResetCase, 10000).
```

#### AC-RIG-083.9 — Session retarget

- **Criterion:** For 10,000 random source skeletons, source poses and destination skeletons with compatible heights, `cmd:pose.retarget` leaves the session pose equal to `retarget_pose(RetargetMap::new(source, destination), source_pose)` bit for bit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.pose_retarget_case, all(R, cmd_result,
        holds(R == cmd:pose.retarget(source_document(C), source_asset(C), source_node(C), source_pose(C), target_document(C), target_asset(C), target_node(C), state(C))
              and result.is_ok(R))
        => holds(pose.bits(pose.session_of(cmd.state_after(R, state(C)), target_document(C)))
                 == pose.bits(retarget.retarget_pose(result.ok(retarget.map_new(skeleton.of(state(C), source_asset(C), source_node(C)), source_node(C),
                                                                                 skeleton.of(state(C), target_asset(C), target_node(C)), target_node(C))),
                                                     source_pose(C)))))).
evidence := sampled(gen.PoseRetargetCase, 10000).
```

#### AC-RIG-083.10 — Chain and contact queries

- **Criterion:** For 10,000 random skeletons, `qry:rig.retarget_map` returns a map whose pairs and rest deltas equal those of `RetargetMap::new` on the same inputs, and `qry:rig.validate` returns exactly the issues of V01 to V16 and the warnings of pixels-validation.md §4 that apply, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.retarget_map_case, all(Rm, retarget_map,
        holds(Rm == result.ok(retarget.map_new(skeleton.of(state(C), source_asset(C), source_node(C)), source_node(C), skeleton.of(state(C), target_asset(C), target_node(C)), target_node(C))))
        => holds(qry:rig.retarget_map(source_asset(C), source_node(C), target_asset(C), target_node(C), state(C)) == Ok(Rm))))
    & all(S, rig.skeleton_state_case,
        holds(rig.issue_set(qry:rig.validate(asset(S), node(S), state(S)))
              == rig.rule_issues(skeleton.of(state(S), asset(S), node(S)), ["V01", "V02", "V03", "V04", "V05", "V06", "V07", "V08", "V09", "V10", "V11", "V12", "V13", "V14", "V15", "V16"])
                 + rig.applicable_warnings(skeleton.of(state(S), asset(S), node(S))))).
evidence := [sampled(gen.RetargetMapCase, 10000), sampled(gen.SkeletonStateCase, 10000)].
```

#### AC-RIG-083.11 — Generate skeleton

- **Criterion:** For 1,000 generated meshes with 2 to 64 requested joints on a node of an asset without a `Skeleton`, `cmd:rig.generate_skeleton` adds a `Skeleton` with provenance `Authored` whose bones and chains carry counter ids of the command's replica, whose root head is the node origin, and which passes `qry:rig.validate` with zero errors; on an asset that already has a `Skeleton` the command returns `err:rig.skeleton_exists` and the state is unchanged. Both outcomes hold in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, rig.generate_skeleton_case, all(R, cmd_result,
        holds(2 =< requested_joints(M) and requested_joints(M) =< 64
              and (\+ asset.has_skeleton(state(M), asset(M), node(M)))
              and R == cmd:rig.generate_skeleton(document(M), asset(M), node(M), options(M), state(M)))
        => holds(result.is_ok(R)
                 and provenance(skeleton.of(cmd.state_after(R, state(M)), asset(M), node(M))) == Authored()
                 and array.all(map.keys(bones(skeleton.of(cmd.state_after(R, state(M)), asset(M), node(M)))), IsCounterIdOf(replica(M)))
                 and array.all(map.keys(ik_chains(skeleton.of(cmd.state_after(R, state(M)), asset(M), node(M)))), IsCounterNameOf(replica(M)))
                 and head(array.at(export_order(skeleton.of(cmd.state_after(R, state(M)), asset(M), node(M))), 0)) == node.origin(state(M), asset(M), node(M))
                 and array.len(array.filter(rig.is_error_issue, rig.issue_list(qry:rig.validate(asset(M), node(M), cmd.state_after(R, state(M)))))) == 0)))
    & all(M, rig.generate_skeleton_case, all(R, cmd_result,
        holds(asset.has_skeleton(state(M), asset(M), node(M))
              and R == cmd:rig.generate_skeleton(document(M), asset(M), node(M), options(M), state(M)))
        => holds(R == Err("rig.skeleton_exists")
                 and state_hash(cmd.state_after(R, state(M))) == state_hash(state(M))))).
evidence := [sampled(gen.GenerateSkeletonCase, 1000), sampled(gen.GenerateSkeletonCaseWithSkeleton, 1000)].
```

#### AC-RIG-083.12 — Create bone

- **Criterion:** For 10,000 generated bone payloads on a skeleton within its limits, after a successful `cmd:bone.create` the new bone holds exactly the payload fields, its `Id<Bone>` is the next counter value of the command's replica and was not used before, and the export order of §4.3 of data-structures.md of the new skeleton is a bijection on all bones; every bone that existed before keeps its name, parent, head, direction, length, roll, role, side, ordinal and joint limit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.bone_create_case, all(R, cmd_result,
        holds(R == cmd:bone.create(document(P), asset(P), node(P), name(P), parent(P), head(P), direction(P), length(P), roll(P), role(P), side(P), ordinal(P), joint(P), state(P))
              and result.is_ok(R))
        => holds(map.get(bones(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), result.value(R))
                 == Bone(name(P), parent(P), head(P), direction(P), roll(P), length(P), role(P), side(P), ordinal(P), joint(P))
                 and result.value(R) == bone.next_counter_id(replica(P), state(P))
                 and (\+ map.has(bones(skeleton.of(state(P), asset(P), node(P))), result.value(R)))
                 and array.sort(array.map(id, export_order(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))))) == map.keys(bones(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))))
                 and map.extends(bones(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), bones(skeleton.of(state(P), asset(P), node(P))))))).
evidence := sampled(gen.BoneCreateCase, 10000).
```

#### AC-RIG-083.13 — Update bone re-validates every chain

- **Criterion:** For 10,000 generated skeletons with one to 64 chains and random `BonePatch` values, a patch that leaves rules C1 to C8 and O1 (ik.md §2) of every chain true is applied, and a patch that breaks any chain is refused with `err:ik.chain_invalid` whose `chain` is the first failing chain in ascending `RigName` order and whose `rule` is the first failing rule of that chain, with the state unchanged and no chain removed, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.bone_patch_case, all(R, cmd_result,
        holds(1 =< map.len(ik_chains(skeleton.of(state(P), asset(P), node(P)))) and map.len(ik_chains(skeleton.of(state(P), asset(P), node(P)))) =< 64
              and R == cmd:bone.update(document(P), asset(P), node(P), bone(P), patch(P), keep_skin_fixed(P), state(P)))
        => ((holds(array.len(array.filter(ik.has_failing_rules(skeleton.of(rig.patched_state(P), asset(P), node(P))), map.keys(ik_chains(skeleton.of(rig.patched_state(P), asset(P), node(P)))))) == 0)
             => holds(result.is_ok(R)))
            & (holds(array.len(array.filter(ik.has_failing_rules(skeleton.of(rig.patched_state(P), asset(P), node(P))), map.keys(ik_chains(skeleton.of(rig.patched_state(P), asset(P), node(P)))))) > 0)
               => holds(R == Err("ik.chain_invalid")
                        and err.detail(R, "chain") == array.at(array.filter(ik.has_failing_rules(skeleton.of(rig.patched_state(P), asset(P), node(P))), map.keys(ik_chains(skeleton.of(rig.patched_state(P), asset(P), node(P))))), 0)
                        and err.detail(R, "rule") == array.at(ik.failing_rules(map.get(ik_chains(skeleton.of(rig.patched_state(P), asset(P), node(P))), err.detail(R, "chain")), skeleton.of(rig.patched_state(P), asset(P), node(P))), 0)
                        and state_hash(cmd.state_after(R, state(P))) == state_hash(state(P))
                        and map.keys(ik_chains(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P)))) == map.keys(ik_chains(skeleton.of(state(P), asset(P), node(P))))))))).
evidence := sampled(gen.BonePatchCase, 10000).
```

#### AC-RIG-083.14 — Remove bone and its subtree

- **Criterion:** For 10,000 generated skeletons, `cmd:bone.remove` of a bone that no Skin, Sockets or Colliders reference removes exactly the bone and its descendants, removes exactly the chains and contact points that name a removed bone, removes the session pose entries of the removed bones, removes the bind pose entries of the removed bones (`Skeleton::bind_pose.bones`, including skeletons whose bind pose holds an entry for every bone), so that no entry of a removed bone remains and `qry:rig.validate` reports no V12 error on the result, and leaves the export order a bijection on the remaining bones; a removal that would leave zero bones is refused with `err:rig.invalid_skeleton` (`rule = "empty"`) and changes nothing (AC-RIG-083.26); for a bone referenced by a skin, socket or collider the command returns `err:bone.in_use` with `details.referrers` listing every reference of the subtree as a `BoneReferrer` (a skin by its node, a socket by its id, a collider by its id) and the state unchanged. Both outcomes hold in 100% of cases. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, rig.bone_remove_case, all(R, cmd_result,
        holds(R == cmd:bone.remove(document(B), asset(B), node(B), bone(B), state(B))
              and (\+ rig.bone_referenced(state(B), asset(B), node(B), bone(B)))
              and map.len(bones(skeleton.of(state(B), asset(B), node(B)))) > array.len(rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B))))
        => holds(result.is_ok(R)
                 and bones(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B))) == map.without_keys(bones(skeleton.of(state(B), asset(B), node(B))), rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B)))
                 and ik_chains(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B))) == map.filter(ik.chain_avoids_bones(rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B))), ik_chains(skeleton.of(state(B), asset(B), node(B))))
                 and contacts(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B))) == map.filter(ik.contact_avoids_bones(rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B))), contacts(skeleton.of(state(B), asset(B), node(B))))
                 and bones(pose.session_of(cmd.state_after(R, state(B)), document(B)))
                     == map.without_keys(bones(pose.session_of(state(B), document(B))), rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B)))
                 and bones(bind_pose(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B)))) == map.without_keys(bones(bind_pose(skeleton.of(state(B), asset(B), node(B)))), rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B)))
                 and (\+ array.any(rig.issue_rules(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B))), Same("V12")))
                 and array.sort(array.map(id, export_order(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B))))) == map.keys(bones(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B)))))))
    & all(B, rig.bone_remove_case, all(R, cmd_result,
        holds(R == cmd:bone.remove(document(B), asset(B), node(B), bone(B), state(B))
              and map.len(bones(skeleton.of(state(B), asset(B), node(B)))) == array.len(rig.subtree_ids(skeleton.of(state(B), asset(B), node(B)), bone(B))))
        => holds(R == Err("rig.invalid_skeleton") and err.detail(R, "rule") == "empty"
                 and state_hash(cmd.state_after(R, state(B))) == state_hash(state(B)))))
    & all(B, rig.bone_remove_case, all(R, cmd_result,
        holds(R == cmd:bone.remove(document(B), asset(B), node(B), bone(B), state(B))
              and rig.bone_referenced(state(B), asset(B), node(B), bone(B)))
        => holds(R == Err("bone.in_use")
                 and err.detail(R, "referrers") == rig.subtree_referrers(state(B), asset(B), node(B), bone(B))
                 and state_hash(cmd.state_after(R, state(B))) == state_hash(state(B))))).
evidence := [sampled(gen.RemovableBoneCase, 10000), sampled(gen.RemoveWholeSkeletonCase, 10000), sampled(gen.ReferencedBoneCase, 10000)].
```

#### AC-RIG-083.15 — Create IK chain

- **Criterion:** For 10,000 generated chain payloads, `cmd:ik.chain_create` stores the chain under its name with exactly the payload fields when rules C1 to C8 and O1 hold, and refuses with `err:ik.chain_invalid` (`rule` the first failing rule of ik.md §2) with the state unchanged otherwise; the stored chain is never changed by a later command except through `cmd:ik.chain_update` or `cmd:bone.update`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.chain_create_case, all(R, cmd_result,
        holds(R == cmd:ik.chain_create(document(P), asset(P), node(P), name(P), bones(P), solver(P), target(P), pole(P), weight(P), iterations(P), tolerance(P), state(P)))
        => ((holds(array.len(ik.failing_rules(rig.chain_of_payload(P), skeleton.of(state(P), asset(P), node(P)))) == 0)
             => holds(result.is_ok(R)
                      and map.get(ik_chains(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), name(P)) == rig.chain_of_payload(P)))
            & (holds(array.len(ik.failing_rules(rig.chain_of_payload(P), skeleton.of(state(P), asset(P), node(P)))) > 0)
               => holds(R == Err("ik.chain_invalid")
                        and err.detail(R, "rule") == array.at(ik.failing_rules(rig.chain_of_payload(P), skeleton.of(state(P), asset(P), node(P))), 0)
                        and state_hash(cmd.state_after(R, state(P))) == state_hash(state(P))))))).
evidence := sampled(gen.ChainCreateCase, 10000).
```

#### AC-RIG-083.16 — Update IK chain

- **Criterion:** For 10,000 generated `ChainPatch` values, `cmd:ik.chain_update` replaces exactly the patched fields (a `Keep` `pole` is unchanged, `Clear` removes it, `Set` replaces it), and a result that breaks rules C1 to C8 or O1 is refused with `err:ik.chain_invalid` and the state unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.chain_update_case, all(R, cmd_result,
        holds(R == cmd:ik.chain_update(document(P), asset(P), node(P), chain(P), patch(P), state(P)))
        => ((holds(array.len(ik.failing_rules(ik.patched_chain(map.get(ik_chains(skeleton.of(state(P), asset(P), node(P))), chain(P)), patch(P)), skeleton.of(state(P), asset(P), node(P)))) == 0)
             => holds(result.is_ok(R)
                      and map.get(ik_chains(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), chain(P)) == ik.patched_chain(map.get(ik_chains(skeleton.of(state(P), asset(P), node(P))), chain(P)), patch(P))
                      and (pole_patch(patch(P)) == Keep()
                           => pole(map.get(ik_chains(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), chain(P))) == pole(map.get(ik_chains(skeleton.of(state(P), asset(P), node(P))), chain(P))))
                      and (pole_patch(patch(P)) == Clear()
                           => pole(map.get(ik_chains(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), chain(P))) == None())))
            & (holds(array.len(ik.failing_rules(ik.patched_chain(map.get(ik_chains(skeleton.of(state(P), asset(P), node(P))), chain(P)), patch(P)), skeleton.of(state(P), asset(P), node(P)))) > 0)
               => holds(R == Err("ik.chain_invalid")
                        and state_hash(cmd.state_after(R, state(P))) == state_hash(state(P))))))).
evidence := sampled(gen.ChainUpdateCase, 10000).
```

#### AC-RIG-083.17 — Remove IK chain

- **Criterion:** For 10,000 generated skeletons, `cmd:ik.chain_remove` removes exactly the named chain, sets the `chain` of every contact point that named it to `None` and leaves every other contact unchanged, and removes the session pose entries of the chain; a chain name absent from the skeleton is refused with `err:ik.chain_not_found`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rig.chain_remove_case, all(R, cmd_result,
        holds(R == cmd:ik.chain_remove(document(S), asset(S), node(S), chain(S), state(S)))
        => ((holds(map.has(ik_chains(skeleton.of(state(S), asset(S), node(S))), chain(S)))
             => holds(result.is_ok(R)
                      and ik_chains(skeleton.of(cmd.state_after(R, state(S)), asset(S), node(S))) == map.remove(ik_chains(skeleton.of(state(S), asset(S), node(S))), chain(S))
                      and contacts(skeleton.of(cmd.state_after(R, state(S)), asset(S), node(S)))
                          == map.map(ik.contact_without_chain(chain(S)), contacts(skeleton.of(state(S), asset(S), node(S))))
                      and (\+ map.has(ik(pose.session_of(cmd.state_after(R, state(S)), document(S))), chain(S)))))
            & (holds((\+ map.has(ik_chains(skeleton.of(state(S), asset(S), node(S))), chain(S))))
               => holds(R == Err("ik.chain_not_found")))))).
evidence := sampled(gen.ChainRemoveCase, 10000).
```

#### AC-RIG-083.18 — Contact points

- **Criterion:** For 10,000 generated contact payloads, `cmd:ik.contact_set` with `contact = None` adds one contact point and with `Some(name)` replaces the contact of that name, both storing exactly the payload fields when rule V09 holds (bone and chain in the skeleton, the chain named by no other contact, offset finite, threshold in `[1e-6, 1e-1]`, radius finite in `[0, RIG_BONE_LENGTH_MAX]`), and refusing with `err:ik.contact_invalid` (`field`, `rule`) and no change otherwise; `cmd:ik.contact_remove` removes exactly the named contact and refuses an absent name with `err:ik.contact_not_found`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.contact_set_case, all(R, cmd_result,
        holds(R == cmd:ik.contact_set(document(P), asset(P), node(P), contact(P), name(P), bone(P), offset(P), chain(P), threshold(P), radius(P), state(P)))
        => ((holds(result.is_ok(rig.validate_contact(skeleton.of(state(P), asset(P), node(P)), rig.contact_of_payload(P))))
             => holds(result.is_ok(R)
                      and map.get(contacts(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))), name(P)) == rig.contact_of_payload(P)
                      and (contact(P) == None()
                           => map.len(contacts(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))))
                              == map.len(contacts(skeleton.of(state(P), asset(P), node(P)))) + 1)
                      and (contact(P) \== None()
                           => map.len(contacts(skeleton.of(cmd.state_after(R, state(P)), asset(P), node(P))))
                              == map.len(contacts(skeleton.of(state(P), asset(P), node(P)))))))
            & (holds((\+ result.is_ok(rig.validate_contact(skeleton.of(state(P), asset(P), node(P)), rig.contact_of_payload(P)))))
               => holds(R == Err("ik.contact_invalid")
                        and err.detail(R, "field") == err.detail(rig.validate_contact(skeleton.of(state(P), asset(P), node(P)), rig.contact_of_payload(P)), "field")
                        and err.detail(R, "rule") == err.detail(rig.validate_contact(skeleton.of(state(P), asset(P), node(P)), rig.contact_of_payload(P)), "rule")
                        and state_hash(cmd.state_after(R, state(P))) == state_hash(state(P)))))))
    & all(N, rig.contact_remove_case, all(R, cmd_result,
        holds(R == cmd:ik.contact_remove(document(N), asset(N), node(N), contact(N), state(N)))
        => ((holds(map.has(contacts(skeleton.of(state(N), asset(N), node(N))), contact(N)))
             => holds(result.is_ok(R)
                      and map.keys(contacts(skeleton.of(cmd.state_after(R, state(N)), asset(N), node(N))))
                          == map.keys(map.remove(contacts(skeleton.of(state(N), asset(N), node(N))), contact(N)))))
            & (holds((\+ map.has(contacts(skeleton.of(state(N), asset(N), node(N))), contact(N))))
               => holds(R == Err("ik.contact_not_found")))))).
evidence := [sampled(gen.ContactSetCase, 10000), sampled(gen.ContactRemoveCase, 10000)].
```

#### AC-RIG-083.19 — Session IK target

- **Criterion:** For 10,000 random `IkTargetState` payloads on chains of a skeleton with a session `PoseEdit`, `cmd:pose.set_ik_target` stores the state as the session entry of the chain, bit for bit, when `weight` lies in `[0, 1]`, every value is finite (the checks of E1 of transform-fk.md §5 and the weight rule of data-structures.md §5.2), and the orientation, when present, is finite with norm within `GEO_EPS_UNIT` of 1 (rule O1 of ik.md §2, `field = "orientation"`, `rule = "orientation_unit"`). Otherwise it refuses with `err:pose.invalid_value` and the session unchanged. The orientation is never normalised. No revision is produced, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rig.ik_target_case, all(R, cmd_result,
        holds(R == cmd:pose.set_ik_target(document(S), asset(S), node(S), chain(S), target_state(S), state(S)))
        => ((holds(0.0 =< weight(target_state(S)) and weight(target_state(S)) =< 1.0
                   and ik.target_state_finite(target_state(S))
                   and (orientation(target_state(S)) == None()
                        or (quat.finite(option.get(orientation(target_state(S))))
                            and f64.abs(quat.length(option.get(orientation(target_state(S)))) - 1.0) =< geo.eps_unit)))
            => holds(result.is_ok(R)
                     and ik.target_state_bits(map.get(ik(pose.session_of(cmd.state_after(R, state(S)), document(S))), chain(S)))
                         == ik.target_state_bits(target_state(S))
                     and persistence.revision_count(cmd.state_after(R, state(S)), document(S)) == persistence.revision_count(state(S), document(S))))
           & (holds((\+ (0.0 =< weight(target_state(S)) and weight(target_state(S)) =< 1.0
                         and ik.target_state_finite(target_state(S))
                         and (orientation(target_state(S)) == None()
                              or (quat.finite(option.get(orientation(target_state(S))))
                                  and f64.abs(quat.length(option.get(orientation(target_state(S)))) - 1.0) =< geo.eps_unit)))))
              => holds(R == Err("pose.invalid_value")
                       and state_hash(cmd.state_after(R, state(S))) == state_hash(state(S))))))).
evidence := sampled(gen.IkTargetCase, 10000).
```

#### AC-RIG-083.20 — Session pose query

- **Criterion:** For 10,000 random session states, `qry:pose.session` returns `Some(pose)` equal to the session pose of the skeleton when a `PoseEdit` for that skeleton exists, and `None` otherwise, and leaves the session unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rig.session_query_case,
        (holds(pose.edit_exists(state(S), document(S), asset(S), node(S)))
         => holds(qry:pose.session(asset(S), node(S), state(S)) == Ok(Some(pose.session_of(state(S), document(S))))))
        & (holds((\+ pose.edit_exists(state(S), document(S), asset(S), node(S))))
           => holds(qry:pose.session(asset(S), node(S), state(S)) == Ok(None())))
        & all(T, rig.query_run,
            holds(T == arch.run_query(call_query(S), state(S)))
            => holds(state_hash(query_state(T)) == state_hash(state(S))))).
evidence := sampled(gen.SessionQueryCase, 10000).
```

#### AC-RIG-083.21 — Joint limit status query

- **Criterion:** For 10,000 random skeletons and poses, `qry:pose.limit_status` returns one `JointLimitStatus` per bone in export order, and its `violated` flag equals the membership of the bone in `Evaluation::limited` of `evaluate(skeleton, pose)` (transform-fk.md §5 E4), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.skeleton_pose_case, all(I, u64,
        holds(I < array.len(export_order(skeleton(C)))
              and qry:pose.limit_status(asset(C), node(C), pose(C), state(C)) == Ok(rig.limit_status_list(C)))
        => holds(array.len(rig.limit_status_list(C)) == array.len(export_order(skeleton(C)))
                 and id(array.at(rig.limit_status_list(C), I)) == id(array.at(export_order(skeleton(C)), I))
                 and violated(array.at(rig.limit_status_list(C), I))
                     == array.any(limited(result.ok(fk.evaluate(skeleton(C), pose(C)))), Same(id(array.at(export_order(skeleton(C)), I))))))).
evidence := sampled(gen.SkeletonPoseCase, 10000).
```

#### AC-RIG-083.23 — One skeleton per document

- **Criterion:** For 10,000 random session states holding a `PoseEdit` for a skeleton `S` of a document, and a pose command (`pose.set_bone`, `pose.set_ik_target`, `pose.reset` or `pose.retarget`) naming a skeleton `T` other than `S` (a different `asset` or `node`), the command returns `err:pose.other_skeleton` with the `asset` and `node` of `S` and leaves the session unchanged, and `qry:pose.session` for `T` returns `None`; for `T = S` the command applies as AC-RIG-083.7, 083.8, 083.9 and 083.19 state. Both outcomes hold in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.pose_other_skeleton_case, all(R, cmd_result,
        holds(R == rig.run_pose_command(pose_command(C), state(C)) and rig.targets_other_skeleton(C))
        => holds(R == Err("pose.other_skeleton")
                 and err.detail(R, "asset") == held_asset(C)
                 and err.detail(R, "node") == held_node(C)
                 and state_hash(cmd.state_after(R, state(C))) == state_hash(state(C))
                 and qry:pose.session(command_asset(C), command_node(C), state(C)) == Ok(None()))))
    & all(C, rig.pose_other_skeleton_case, all(R, cmd_result,
        holds(R == rig.run_pose_command(pose_command(C), state(C)) and (\+ rig.targets_other_skeleton(C)))
        => holds(R \== Err("pose.other_skeleton")))).
evidence := [sampled(gen.PoseOtherSkeletonCase, 10000), sampled(gen.PoseSameSkeletonCase, 10000)].
```

#### AC-RIG-083.24 — Skin-absent outcomes

- **Criterion:** For 10,000 random assets whose node has a Skeleton and a Geometry but no `Skin`, `qry:skin.deform` returns `err:skin.no_skin` with `asset` and `node`, and `cmd:skin.remap_vertices` with a chain whose first `old_count` equals the vertex count changes no state and creates no `Skin`. For 10,000 random assets whose node has a Skeleton but no Geometry, `qry:skin.deform` and `cmd:skin.remap_vertices` return `err:skin.no_geometry` (`node`) before any other check that they perform after `err:skin.no_skeleton`. Every outcome holds in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, rig.skin_absent_case, all(R, cmd_result,
        holds(asset.has_skeleton(state(A), asset(A), node(A)) and node.has_geometry(state(A), asset(A), node(A))
              and (\+ node.has_skin(state(A), asset(A), node(A))))
        => holds(qry:skin.deform(asset(A), node(A), pose(A), state(A)) == Err("skin.no_skin")
                 and err.detail(qry:skin.deform(asset(A), node(A), pose(A), state(A)), "asset") == asset(A)
                 and err.detail(qry:skin.deform(asset(A), node(A), pose(A), state(A)), "node") == node(A)
                 and (R == cmd:skin.remap_vertices(document(A), asset(A), node(A), vertex_maps(A), state(A))
                      and old_count(first_map(vertex_maps(A))) == mesh.vertex_count(state(A), asset(A), node(A))
                      => (state_hash(cmd.state_after(R, state(A))) == state_hash(state(A))
                          and (\+ node.has_skin(cmd.state_after(R, state(A)), asset(A), node(A))))))))
    & all(A, rig.skin_absent_case, all(R, cmd_result,
        holds(asset.has_skeleton(state(A), asset(A), node(A)) and (\+ node.has_geometry(state(A), asset(A), node(A)))
              and R == cmd:skin.remap_vertices(document(A), asset(A), node(A), vertex_maps(A), state(A)))
        => holds(qry:skin.deform(asset(A), node(A), pose(A), state(A)) == Err("skin.no_geometry")
                 and err.detail(qry:skin.deform(asset(A), node(A), pose(A), state(A)), "node") == node(A)
                 and R == Err("skin.no_geometry")
                 and err.detail(R, "node") == node(A)))).
evidence := [sampled(gen.AssetNoSkin, 10000), sampled(gen.AssetNoGeometry, 10000)].
```

#### AC-RIG-083.25 — Bind pose value checks

- **Criterion:** For 10,000 generated bind poses whose components are drawn from finite values, non-finite values, rotations inside and outside the unit band of `GEO_EPS_UNIT`, and ball-limited rotations with `d.x ≤ 0`, `cmd:rig.set_bind_pose` stores the pose if and only if the value checks of commands.md §4.1 (step 1) and rule V12 hold, refuses every other pose with `err:pose.invalid_value` (`field` and `rule` as §4.1 names them, `non_finite`, `unit_band` or `swing_beyond_90`) and leaves the state unchanged, and it never stores a non-finite value, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, rig.bind_pose_value_case, all(R, cmd_result,
        holds(R == cmd:rig.set_bind_pose(document(B), asset(B), node(B), pose(B), state(B)))
        => (holds(result.is_ok(R)
                  == (rig.v16(skeleton.of(state(B), asset(B), node(B)), pose(B))
                      and (\+ pose.names_missing_bone(state(B), asset(B), node(B), pose(B)))
                      and map.is_empty(ik(pose(B)))))
            & (holds(R == Err("pose.invalid_value"))
               => holds(err.detail(R, "field") == rig.first_invalid_field(skeleton.of(state(B), asset(B), node(B)), pose(B))
                        and err.detail(R, "rule") == rig.first_invalid_rule(skeleton.of(state(B), asset(B), node(B)), pose(B))))
            & (holds((\+ result.is_ok(R)))
               => holds(state_hash(cmd.state_after(R, state(B))) == state_hash(state(B))))
            & holds(array.all(rig.pose_f64_components(bind_pose(skeleton.of(cmd.state_after(R, state(B)), asset(B), node(B)))), f64.finite))))).
evidence := sampled(gen.BindPoseValueCase, 10000).
```

#### AC-RIG-083.26 — Zero bones are refused

- **Criterion:** For 10,000 generated skeletons with one root bone, `cmd:bone.remove` of the root (which removes every bone) returns `err:rig.invalid_skeleton` with `rule = "empty"` and leaves the state unchanged. For 10,000 skeleton states constructed with zero bones (a fixture that no command produces), `cmd:skin.auto_weights`, `cmd:skin.set_weights` and `qry:rig.validate` return, respectively, `err:rig.invalid_skeleton` with `rule = "empty"` before any change and the issue `empty` of pixels-validation.md rule V15. Every outcome holds in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rig.one_root_skeleton_case, all(R, cmd_result,
        holds(map.len(bones(skeleton.of(state(S), asset(S), node(S)))) == 1
              and R == cmd:bone.remove(document(S), asset(S), node(S), id(array.at(export_order(skeleton.of(state(S), asset(S), node(S))), 0)), state(S)))
        => holds(R == Err("rig.invalid_skeleton") and err.detail(R, "rule") == "empty"
                 and state_hash(cmd.state_after(R, state(S))) == state_hash(state(S)))))
    & all(S, rig.zero_bone_state_case, all(R, cmd_result,
        holds(map.len(bones(skeleton.of(state(S), asset(S), node(S)))) == 0
              and R == cmd:skin.auto_weights(document(S), asset(S), node(S), options(S), state(S)))
        => holds(R == Err("rig.invalid_skeleton") and err.detail(R, "rule") == "empty"
                 and state_hash(cmd.state_after(R, state(S))) == state_hash(state(S)))))
    & all(S, rig.zero_bone_state_case, all(R, cmd_result,
        holds(map.len(bones(skeleton.of(state(S), asset(S), node(S)))) == 0
              and R == cmd:skin.set_weights(document(S), asset(S), node(S), entries(S), state(S)))
        => holds(R == Err("rig.invalid_skeleton") and err.detail(R, "rule") == "empty"
                 and state_hash(cmd.state_after(R, state(S))) == state_hash(state(S)))))
    & all(S, rig.zero_bone_state_case,
        holds(map.len(bones(skeleton.of(state(S), asset(S), node(S)))) == 0)
        => holds(array.any(rig.issue_list(qry:rig.validate(asset(S), node(S), state(S))), IssueIs("V15", "empty")))).
evidence := [sampled(gen.OneRootSkeletonCase, 10000), sampled(gen.ZeroBoneStateCase, 10000), sampled(gen.ZeroBoneStateCase, 10000), sampled(gen.ZeroBoneStateCase, 10000)].
```

#### AC-RIG-083.27 — Skin on the skeleton's node only

- **Criterion:** For 10,000 generated assets with a Skeleton on node `A` and a Geometry on node `B`, `B` different from `A`, `cmd:skin.set_weights`, `cmd:skin.auto_weights`, `cmd:skin.remap_vertices` and `qry:skin.deform` on `B` return `err:skin.node_mismatch` with `node = B` and `skeleton_node = A` and leave the state unchanged. On `A` the same commands behave as commands.md §4.4 states. Every outcome holds in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, rig.node_mismatch_case, all(R, cmd_result,
        holds(node_a(A) \== node_b(A)
              and skeleton.on_node(state(A), asset(A), node_a(A))
              and node.has_geometry(state(A), asset(A), node_b(A)))
        => holds(cmd:skin.set_weights(document(A), asset(A), node_b(A), entries(A), state(A)) == Err("skin.node_mismatch")
                 and cmd:skin.auto_weights(document(A), asset(A), node_b(A), options(A), state(A)) == Err("skin.node_mismatch")
                 and cmd:skin.remap_vertices(document(A), asset(A), node_b(A), vertex_maps(A), state(A)) == Err("skin.node_mismatch")
                 and qry:skin.deform(asset(A), node_b(A), pose(A), state(A)) == Err("skin.node_mismatch")
                 and err.detail(cmd:skin.set_weights(document(A), asset(A), node_b(A), entries(A), state(A)), "node") == node_b(A)
                 and err.detail(cmd:skin.set_weights(document(A), asset(A), node_b(A), entries(A), state(A)), "skeleton_node") == node_a(A)
                 and state_hash(cmd.state_after(cmd:skin.set_weights(document(A), asset(A), node_b(A), entries(A), state(A)), state(A))) == state_hash(state(A))
                 and state_hash(cmd.state_after(cmd:skin.auto_weights(document(A), asset(A), node_b(A), options(A), state(A)), state(A))) == state_hash(state(A))
                 and state_hash(cmd.state_after(cmd:skin.remap_vertices(document(A), asset(A), node_b(A), vertex_maps(A), state(A)), state(A))) == state_hash(state(A)))))
    & all(A, rig.node_mismatch_case,
        holds(skeleton.on_node(state(A), asset(A), node_a(A)))
        => holds(cmd:skin.set_weights(document(A), asset(A), node_a(A), entries(A), state(A)) \== Err("skin.node_mismatch")
                 and cmd:skin.auto_weights(document(A), asset(A), node_a(A), options(A), state(A)) \== Err("skin.node_mismatch")
                 and cmd:skin.remap_vertices(document(A), asset(A), node_a(A), vertex_maps(A), state(A)) \== Err("skin.node_mismatch")
                 and qry:skin.deform(asset(A), node_a(A), pose(A), state(A)) \== Err("skin.node_mismatch"))).
evidence := [sampled(gen.NodeMismatchCase, 10000), sampled(gen.NodeMatchCase, 10000)].
```

#### AC-RIG-083.28 — One contact per chain

- **Criterion:** For 10,000 generated pairs of contact payloads that name the same chain on one skeleton, `cmd:ik.contact_set` stores the first, refuses the second with `err:ik.contact_invalid` (`field = "chain"`, `rule = "chain_taken"`) and leaves the state unchanged. Replacing a contact by a payload that names its own chain (`contact` equal to its current name) is accepted. Both outcomes hold in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.contact_pair_same_chain_case, all(R1, cmd_result, all(R2, cmd_result,
        holds(R1 == cmd:ik.contact_set(document(P), asset(P), node(P), contact(first(P)), name(first(P)), bone(first(P)), offset(first(P)), chain(first(P)), threshold(first(P)), radius(first(P)), state(P))
              and chain(first(P)) == chain(second(P))
              and chain(first(P)) \== None()
              and R2 == cmd:ik.contact_set(document(P), asset(P), node(P), contact(second(P)), name(second(P)), bone(second(P)), offset(second(P)), chain(second(P)), threshold(second(P)), radius(second(P)),
                                           cmd.state_after(R1, state(P))))
        => holds(result.is_ok(R1)
                 and R2 == Err("ik.contact_invalid")
                 and err.detail(R2, "field") == "chain" and err.detail(R2, "rule") == "chain_taken"
                 and state_hash(cmd.state_after(R2, cmd.state_after(R1, state(P)))) == state_hash(cmd.state_after(R1, state(P)))))))
    & all(P, rig.contact_replace_own_chain_case, all(R, cmd_result,
        holds(R == cmd:ik.contact_set(document(P), asset(P), node(P), contact(P), name(P), bone(P), offset(P), chain(P), threshold(P), radius(P), state(P))
              and contact(P) == Some(name(P)))
        => holds(result.is_ok(R)))).
evidence := [sampled(gen.ContactPairSameChainCase, 10000), sampled(gen.ContactReplaceOwnChainCase, 10000)].
```

#### AC-RIG-083.22 — Evaluation query

- **Criterion:** For 10,000 random skeletons and poses, `qry:rig.evaluate` returns an `Evaluation` equal, field by field and bit for bit, to `evaluate(skeleton, pose)` of transform-fk.md §5, and two calls with the same inputs return equal values, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.skeleton_pose_case, all(R, cmd_result,
        holds(R == qry:rig.evaluate(asset(C), node(C), pose(C), state(C)))
        => holds(evaluation.bits(result.ok(R)) == evaluation.bits(result.ok(fk.evaluate(skeleton(C), pose(C))))))).
evidence := sampled(gen.SkeletonPoseCase, 10000).
```
