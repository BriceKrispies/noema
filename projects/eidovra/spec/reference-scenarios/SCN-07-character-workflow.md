# Reference scenario SCN-07: the character workflow of the expansion brief

Owner: SCN. Source: expansion brief section 10 (the twelve-step character workflow), `docs/briefs/expansion-2026-12-12.md`. Model: [architecture/derived-content.md](../architecture/derived-content.md). Conventions are those of SCN-05 ([SCN-05-autonomous-mcp.md](SCN-05-autonomous-mcp.md)): an operation is written `cmd:<id>` or `qry:<id>`, its generated MCP tool is the id with `.` replaced by `_`, and a generic tool composes the commands shown in its row.

This scenario names, for each step of the brief, the workspace and controls of the graphical interface and the command or query of the programmatic interface. It is the cross-capability acceptance scenario: the same twelve steps run through the graphical interface and through MCP and must reach the same state (REQ-SCN-650). Where an operation belongs to a capability whose commands are specified by another owner in the expansion, the row names the operation by its role in backticks without the `cmd:` prefix, and the owning slice is stated in the last column; the row becomes an exact command when that slice's file is merged (open item OQ-7-1 in the ledger of slice `arch`). Rows that use only existing operations are exact now.

### SCN-07 — One character, drawn or generated or rendered, rigged, animated, equipped, lit, instanced, changed, exported

- **Actors:** The artist (actor `user`, graphical interface). The external agent (one MCP session with a grant of the `author` and `exporter` profiles, security/capabilities.md §9). The runtime and the owners of every command named.
- **Preconditions:** One project, one document `doc_char` open on branch `main`; an art direction with palette `pal_main` (32 colours), 128 by 128 sprites and the key light of `cmd:artdir.set_light`; an export profile `exp_game` with a `RuntimePackage` target and a sprite-sheet atlas target. No character exists. `mcp.allow_destructive` is false for the agent.
- **Steps:** the table in the next section, steps 1 to 12.
- **Expected result:** the character, its animations, equipment, directional sprite sets and material maps exist as independent assets; three scenes instance the character; a change of the original propagates to the three scenes; per-instance and per-frame corrections exist and survive the change; the scenes render under two lighting conditions; the exported package, sheets and metadata validate; and the final project state reached through MCP equals the state reached through the graphical interface (compared by the normalised content hash of data-model/identity-normalised.md).

## Steps

| Step | Brief step | Workspace and GUI controls | Command or query (MCP tool) | Owner and note |
|---|---|---|---|---|
| 1a | Create a character by drawing | `pixel_edit`: File ▸ New sprite (`ui:menu.file.new_sprite`), the pencil, the palette panel | `cmd:sprite.create`, `cmd:layer.create`, `cmd:draw.stroke`, `cmd:cel.write_image` | ASE, exact |
| 1b | ...by procedural generation | `procedural_synthesis`: Generate menu, generator graph, parameters | `cmd:generator.create`, `cmd:generator.instance_create`, `cmd:generator.instance_set_params`, `cmd:generator.evaluate`, `qry:generator.output` | SYN, exact |
| 1c | ...by 3D rendering | the 3D workspace (`three_d_assist`) | `3d.object_import`, `3d.render_pixel_art` (roles) | 3D slice |
| 2 | Construct a skeletal rig | `skeletal_rigging`: Rig menu, skeleton panel, skin weights panel | `cmd:rig.generate_skeleton` or `cmd:bone.create`, `cmd:skin.auto_weights`, `cmd:skin.set_weights`, `cmd:ik.chain_create`, `cmd:socket.create`, `qry:rig.validate` | RIG, exact |
| 3a | Create animations, skeletal | `animation`: timeline, curves panel | `cmd:clip.create`, `cmd:clip.add_channel`, `cmd:key.insert`, `cmd:key.set_curve`, `cmd:animstate.create`, `cmd:animstate.add_state`, `cmd:anim.bind` | ANI, exact |
| 3b | ...and frame by frame in the same timeline | `animation` or `pixel_edit`: new frame, draw on a cel | `cmd:frame.create`, `cmd:cel.create`, `cmd:draw.stroke`, `cmd:tag.create`; the per-frame choice of source of a layer is a parameter of the layer (derived-content.md §3 rule 5) | ASE and ANI, source choice in the animation slice |
| 4 | Interchangeable weapons, armor, clothing | rigging: sockets; asset browser: variants | `cmd:socket.create`, `cmd:socket.update`, `cmd:asset.create` for each item, `cmd:variation.create`; the skin (set of attachments chosen per slot) as `rig.skin_set` (role) | RIG, SYN, asset-management slice |
| 5 | Non-destructive effects and material maps | `material_palette`: materials panel, channel inspector | `cmd:material.create`, `cmd:material.assign`, `cmd:material.update`; stack effects as `layer.effect_add` (role) | ART exact for materials; non-destructive and lighting slices for stack and channels |
| 6 | Multiple directional sprite sets | `export_compilation` or the 3D workspace: render bindings panel | `cmd:render.binding_create` (one per direction), `cmd:camera.set`, `cmd:anim.bake`, `cmd:anim.bake_commit`, `qry:sheet.plan`, `cmd:sheet.export` | REN, ANI, ASE exact; direction sets in the 3D and animation slices |
| 7 | Instantiate in several scenes | `scene_composition`: scene hierarchy, add object | `cmd:scene.create`, `cmd:scene.object_add` (three scenes), `qry:scene.objects` | ENV, exact |
| 8 | Modify the original; propagation | edit the rig or the drawing in its asset; the dependencies panel lists holders first | `qry:dep.impact` (the dry run lists the three scenes), then the edit (for example `cmd:bone.update`, `cmd:cel.write_image`), then `qry:dep.explain` on a scene render | ARCH exact (dep), owners for the edit |
| 9 | Per-instance and per-frame overrides retained | paint over a rendered frame in the scene with tool option "This instance"; instance property panel | `cmd:override.layer_create`, `cmd:override.pixel_paint`, `cmd:scene.object_update` (instance overrides), `qry:dep.overrides`, `qry:conflict.list`, `cmd:conflict.reanchor` | EDIT, ENV exact |
| 10 | Preview under different scene lighting | `scene_composition`: lights panel; preview | `cmd:artdir.set_light`, `cmd:scene.object_add` with a light object, `cmd:scene.set_atmosphere`, `cmd:render.request_preview`, `qry:render.cache_status` | ART, ENV, REN exact |
| 11 | Export through a persistent export profile | `export_compilation`: export settings | `cmd:export.profile_update`, `qry:export.package`, `cmd:export.compile`, `qry:export.validate_package`, `cmd:export.write` | EXP exact |
| 12 | The entire workflow through GUI or MCP | any workspace; the MCP activity workspace shows the session | `qry:agent.capabilities` to discover; `qry:txn.plan` and `txn_execute` with `ResultRef` to build steps 1 to 7 atomically; `validate`; `export` | ARCH, MCP exact |

## What steps 8 and 9 prove

1. Before step 8 the agent or user runs `qry:dep.impact` for the planned edit and reads that three scenes and the two directional bakes are affected, and that a number of corrections are predicted `Applied`, `Drifted` or `Parked` (derived-content.md §8).
2. After the edit the scene renders recompute (stale marker, then fresh); the instance and per-frame corrections are in states `Applied` or `Applied(Drifted)`; none is `Deleted` (INV-ARCH-021).
3. A rig change that renames a bone parks the corrections anchored in that bone's space; `qry:conflict.list` returns them with previews; `cmd:conflict.reanchor` moves them to the renamed bone.
4. Re-baking the directional sets (`cmd:anim.bake_commit` over stamped cels) keeps every hand-fixed pixel by the merge of derived-content.md §6.5 and reports the contested count.

## Requirements

### REQ-SCN-650 — The twelve-step workflow is complete through both interfaces
- **Statement:** Each of the twelve steps is achievable through the graphical interface and through MCP with operations that exist in the registry; the final state reached by an MCP-only run equals the final state of the graphical run when both apply the same logical operations in the same order; and no step needs a screenshot, a simulated click or a key press.
- **Priority:** must

#### AC-SCN-650.1 — Parity of the end state
- **Criterion:** The harness runs steps 1 to 11 once by driving the graphical interface from recorded input and once from the agent through MCP, with the same replica ids and the same seeds; the normalised content hash of the final project state is equal, and the number of MCP calls that did not carry a command or a query (clicks, key presses, image reads used to decide) is zero.
- **Verification:** integration (TEST-SCN-650)
- **Class:** exact

```test
kind := integration.
given := [workflow_steps(11), run_modes(["gui", "mcp"]), same_replicas_and_seeds].
do := [run_gui_from_recorded_input, run_mcp_from_agent_script, compare_normalised_hashes].
expect := [normalised_content_hash_equal == true, non_command_mcp_calls == 0].
```

### REQ-SCN-651 — A source change never destroys the artist's corrections in the workflow
- **Statement:** After step 8 every correction made in step 9 before the edit is present in state `Applied`, `Applied(Drifted)` or `Parked`, and a re-bake over stamped cels preserves each manually changed pixel, with the contested count reported.
- **Priority:** must

#### AC-SCN-651.1 — Corrections after the edit
- **Criterion:** With 30 corrections placed over instance renders and 20 over baked frames, an edit of the original drawing, an edit that renames a bone, and a re-bake each leave the count of correction entries at 50, and every one of the 20 baked-frame patches has its manual pixels unchanged in the re-baked cel.
- **Verification:** integration (TEST-SCN-651)
- **Class:** exact

```test
kind := integration.
given := [corrections_on_instances(30), corrections_on_baked_frames(20)].
do := [edit_original_drawing, rename_bone, rebake_stamped_cels, count_entries, compare_manual_pixels].
expect := [entry_count_after_each_step == 50, manual_pixels_unchanged_in_all_20 == true, contested_count_reported == true].
```

### REQ-SCN-652 — Impact is reported before each propagating or destructive step
- **Statement:** Before steps 8 and 9 and before any project-wide operation of the workflow, `qry:dep.impact` or the `dry_run` of the command returns the affected scenes, assets and corrections, and the executed change affects exactly that set.
- **Priority:** must

#### AC-SCN-652.1 — Impact equals effect
- **Criterion:** For the edit of step 8 the dry-run `affected` set equals the set of objects whose product key changed after execution, including the three scenes, with zero extra and zero missing items.
- **Verification:** integration (TEST-SCN-652)
- **Class:** exact

```test
kind := integration.
given := [character_in_three_scenes].
do := [dry_run_edit, execute_edit, read_changed_product_keys].
expect := [affected_equals_changed == true, extra_items == 0, missing_items == 0].
```

## Tests

### TEST-SCN-650 — Workflow parity between the graphical interface and MCP
- **Verifies:** AC-SCN-650.1
- **Method:** integration

### TEST-SCN-651 — Corrections survive the workflow
- **Verifies:** AC-SCN-651.1
- **Method:** integration

### TEST-SCN-652 — Impact equals effect in the workflow
- **Verifies:** AC-SCN-652.1
- **Method:** integration
