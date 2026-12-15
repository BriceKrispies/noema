# Procedural graph commands and queries

Owner: SYN. Adds to the `generator` namespace of `../commands.md` (payload enums `GeneratorCommand` and `GeneratorQuery` gain the variants named here; the shared types, surfaces rule and MCP generation are those of `../commands.md` section 1 and `architecture/commands.md` section 5). Every command is an MCP tool named after it (`generator_group_create`, ...) and a CLI form `eidovra generator <verb>`. Effects, gating and undo as in `../commands.md`.

## 1. Types

```rust
pub enum GeneratorCommandAdded {
    GroupCreate { document: Id<Document>, generator: Id<Generator>, version: u32, nodes: Vec<GenNodeKey>, name: SmolStr },
    GroupExpand { document: Id<Document>, generator: Id<Generator>, version: u32, group: GenNodeKey },
    NodeDefCreate { document: Id<Document>, name: SmolStr, kind: NodeDefKind, inputs: Vec<GroupPort>, outputs: Vec<GroupPort>, doc: SmolStr },
    NodeDefUpdate { document: Id<Document>, name: SmolStr, kind: NodeDefKind, inputs: Vec<GroupPort>, outputs: Vec<GroupPort>, doc: SmolStr },
    NodeDefDelete { document: Id<Document>, name: SmolStr },
    ParamSetUi { document: Id<Document>, generator: Id<Generator>, param: SmolStr, ui: ParamUi },
    OutputSetLoop { document: Id<Document>, generator: Id<Generator>, version: u32, output: SmolStr, loop_spec: Option<LoopSpec> },
    BakeRaster { document: Id<Document>, instance: Id<GeneratorInstance>, output: SmolStr, target: BakeTarget, anchor: BakeAnchor, frame_start: i64 },
    Rebake { document: Id<Document>, link: Id<BakeLink> },
    BakeUnlink { document: Id<Document>, link: Id<BakeLink>, delete_orphans: bool, confirm_lose: u32 },
}
pub enum GeneratorQueryAdded {
    Environment { document: Id<Document>, instance: Id<GeneratorInstance> },
    Probe { document: Id<Document>, instance: Id<GeneratorInstance>, node: GenNodePath, frame_index: i64 },
    LoopStatus { document: Id<Document>, generator: Id<Generator>, version: u32 },
    LibrarySearch { text: SmolStr, kinds: Vec<LibraryKind>, loop_only: bool, limit: u32 },
    NodeDefList { document: Id<Document> },
    BakePlan { document: Id<Document>, instance: Id<GeneratorInstance>, output: SmolStr, target: BakeTarget },
    BakeLinks { document: Id<Document>, sprite: Option<Id<Sprite>> },
    BakeDiff { document: Id<Document>, link: Id<BakeLink> },
}
```

## 2. Commands

### cmd:generator.group_create — Collapse nodes into a group

- **Satisfies:** REQ-SYN-1420
- **Gating:** REQ-SYN-1420
- **Effects:** none
- **Limits:** `max_scope_depth`, `max_nodes`
- **Payload:** `GroupCreate`.
- **Result:** `{ group: GenNodeKey, version: u32 }`; appends a generator version.
- **Errors:** `err:document.not_found`, `err:generator.not_found`, `err:generator.unknown_name`, `err:generator.limit_exceeded`.
- **Undo:** one entry restoring the previous version pointer.
- **Surfaces:** MCP `generator_group_create`; CLI `eidovra generator group-create`; UI `ui:panel.generator_graph` Group action.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-1420` |
| 2 | `syn.nodes_unknown(State, Generator, Nodes)` | `err:generator.unknown_name` | `REQ-SYN-1420` |
| 3 | `syn.group_depth_exceeded(State, Generator, Nodes)` | `err:generator.limit_exceeded` | `REQ-SYN-1420` |
| 4 | `true` | `ok(syn.with_group(State, Generator, Nodes, Name), GroupCreated(syn.group_key(State, Generator, Name)), [])` | `REQ-SYN-1420` |

### cmd:generator.group_expand — Replace a group node by its body

- **Satisfies:** REQ-SYN-1420
- **Gating:** REQ-SYN-1420
- **Effects:** none
- **Limits:** `max_nodes`
- **Payload:** `GroupExpand`.
- **Result:** `{ version: u32 }`.
- **Errors:** `err:document.not_found`, `err:generator.unknown_name`, `err:generator.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `generator_group_expand`; CLI `eidovra generator group-expand`; UI Expand action.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-1420` |
| 2 | `\+ syn.group_exists(State, Generator, Group)` | `err:generator.unknown_name` | `REQ-SYN-1420` |
| 3 | `syn.expanded_node_count(State, Generator, Group) > limit.max_nodes` | `err:generator.limit_exceeded` | `REQ-SYN-1420` |
| 4 | `true` | `ok(syn.with_group_expanded(State, Generator, Group), Expanded(), [])` | `REQ-SYN-1420` |

### cmd:generator.node_def_create — Define a custom node

- **Satisfies:** REQ-SYN-1420, REQ-SYN-1421
- **Gating:** REQ-SYN-1420, REQ-SYN-1421
- **Effects:** none
- **Limits:** `max_nodes` of the body, shader limits of `custom-nodes.md` section 3
- **Payload:** `NodeDefCreate`.
- **Result:** `{ name: SmolStr, version: 1 }`.
- **Errors:** `err:document.not_found`, `err:generator.duplicate_name`, `err:generator.type_mismatch`, `err:generator.node_def_cycle`, `err:generator.shader_invalid`, `err:generator.shader_raw_refused`.
- **Undo:** one entry removing the definition.
- **Surfaces:** MCP `generator_node_def_create`; CLI `eidovra generator node-def-create`; UI `ui:panel.generator_graph` Make node, `ui:panel.gen_shader_editor`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-1420` |
| 2 | `syn.node_def_name_taken(State, Document, Name)` | `err:generator.duplicate_name` | `REQ-SYN-1420` |
| 3 | `syn.shader_raw(Kind)` | `err:generator.shader_raw_refused` | `REQ-SYN-1421` |
| 4 | `syn.shader_invalid(Kind)` | `err:generator.shader_invalid` | `REQ-SYN-1421` |
| 5 | `syn.node_def_cycle(State, Document, Name, Kind)` | `err:generator.node_def_cycle` | `REQ-SYN-1420` |
| 6 | `syn.node_def_signature_differs(Kind, Inputs, Outputs)` | `err:generator.type_mismatch` | `REQ-SYN-1420` |
| 7 | `true` | `ok(syn.with_node_def(State, Document, Name, Kind, Inputs, Outputs, Doc), Created(Name, 1), [])` | `REQ-SYN-1420` |

### cmd:generator.node_def_update — Append a version of a custom node

- **Satisfies:** REQ-SYN-1420, REQ-SYN-1421
- **Gating:** REQ-SYN-1420, REQ-SYN-1421
- **Effects:** none
- **Limits:** as `node_def_create`
- **Payload:** `NodeDefUpdate`.
- **Result:** `{ name: SmolStr, version: u32 }`.
- **Errors:** as `node_def_create`, plus `err:generator.unknown_name`.
- **Undo:** one entry.
- **Surfaces:** MCP `generator_node_def_update`; CLI `eidovra generator node-def-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.node_def_exists(State, Document, Name)` | `err:generator.unknown_name` | `REQ-SYN-1420` |
| 2 | `syn.shader_raw(Kind)` | `err:generator.shader_raw_refused` | `REQ-SYN-1421` |
| 3 | `syn.shader_invalid(Kind)` | `err:generator.shader_invalid` | `REQ-SYN-1421` |
| 4 | `syn.node_def_cycle(State, Document, Name, Kind)` | `err:generator.node_def_cycle` | `REQ-SYN-1420` |
| 5 | `syn.node_def_signature_differs(Kind, Inputs, Outputs)` | `err:generator.type_mismatch` | `REQ-SYN-1420` |
| 6 | `true` | `ok(syn.with_node_def_version(State, Document, Name, Kind, Inputs, Outputs, Doc), Created(Name, syn.next_node_def_version(State, Document, Name)), [])` | `REQ-SYN-1420` |

### cmd:generator.node_def_delete — Remove a custom node definition

- **Satisfies:** REQ-SYN-1420
- **Gating:** REQ-SYN-1420
- **Effects:** none
- **Limits:** none
- **Payload:** `NodeDefDelete`.
- **Result:** `{}`.
- **Errors:** `err:document.not_found`, `err:generator.unknown_name`, `err:generator.node_def_in_use`.
- **Undo:** one entry restoring every version.
- **Surfaces:** MCP `generator_node_def_delete`; CLI `eidovra generator node-def-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.node_def_exists(State, Document, Name)` | `err:generator.unknown_name` | `REQ-SYN-1420` |
| 2 | `syn.node_def_used(State, Document, Name)` | `err:generator.node_def_in_use` | `REQ-SYN-1420` |
| 3 | `true` | `ok(syn.without_node_def(State, Document, Name), Deleted(), [])` | `REQ-SYN-1420` |

### cmd:generator.param_set_ui — Set the presentation of an exposed parameter

- **Satisfies:** REQ-SYN-1402
- **Gating:** REQ-SYN-1402
- **Effects:** none
- **Limits:** label 64 bytes, group 32 bytes
- **Payload:** `ParamSetUi`.
- **Result:** `{}`.
- **Errors:** `err:document.not_found`, `err:generator.not_found`, `err:generator.unknown_name`, `err:generator.invalid_argument`.
- **Undo:** one entry.
- **Surfaces:** MCP `generator_param_set_ui`; CLI `eidovra generator param-set-ui`; UI `ui:panel.gen_graph_inspector` Parameters tab.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.param_exists(State, Document, Generator, Param)` | `err:generator.unknown_name` | `REQ-SYN-1402` |
| 2 | `syn.param_ui_invalid(Ui)` | `err:generator.invalid_argument` | `REQ-SYN-1402` |
| 3 | `true` | `ok(syn.with_param_ui(State, Document, Generator, Param, Ui), Updated(), [])` | `REQ-SYN-1402` |

### cmd:generator.output_set_loop — Declare or remove the loop of an output

- **Satisfies:** REQ-SYN-1403
- **Gating:** REQ-SYN-1403
- **Effects:** none
- **Limits:** period 1..=4096
- **Payload:** `OutputSetLoop`.
- **Result:** `{ version: u32 }`; appends a version.
- **Errors:** `err:document.not_found`, `err:generator.unknown_name`, `err:generator.loop_unsafe`, `err:generator.invalid_argument`.
- **Undo:** one entry.
- **Surfaces:** MCP `generator_output_set_loop`; CLI `eidovra generator output-set-loop`; UI `ui:panel.gen_graph_inspector` Output tab.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.output_exists(State, Document, Generator, Output)` | `err:generator.unknown_name` | `REQ-SYN-1403` |
| 2 | `syn.loop_period_invalid(LoopSpec)` | `err:generator.invalid_argument` | `REQ-SYN-1403` |
| 3 | `syn.loop_unsafe(State, Generator, Output, LoopSpec)` | `err:generator.loop_unsafe` | `REQ-SYN-1403` |
| 4 | `true` | `ok(syn.with_output_loop(State, Generator, Output, LoopSpec), Updated(), [])` | `REQ-SYN-1403` |

### cmd:generator.bake_raster — Bake an output into pixels

- **Satisfies:** REQ-SYN-1430, REQ-SYN-1433
- **Gating:** REQ-SYN-1430, REQ-SYN-1433
- **Effects:** eff:Job: one `GeneratorEval` job per baked frame group; the document change is committed on the job result (job commit rule, ADR-0139)
- **Limits:** frames at most 4096 (`FrameRange`)
- **Payload:** `BakeRaster`.
- **Result:** `{ job: JobId }`; the job's result holds `{ link: Id<BakeLink>, loss: BakeLoss }`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`, `err:generator.output_not_raster`, `err:generator.bake_target_invalid`, `err:generator.bake_loop_count`, `err:job.base_revision_stale`.
- **Undo:** one entry on commit (cels, link, bases).
- **Surfaces:** MCP `generator_bake_raster`; CLI `eidovra generator bake-raster`; UI `ui:panel.gen_bake`, `ui:ws.procedural_synthesis` Bake.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-1430` |
| 2 | `\+ syn.output_is_bakeable(State, Document, Instance, Output)` | `err:generator.output_not_raster` | `REQ-SYN-1430` |
| 3 | `syn.bake_target_invalid(State, Document, Target)` | `err:generator.bake_target_invalid` | `REQ-SYN-1430` |
| 4 | `syn.bake_loop_count_wrong(State, Document, Instance, Output, Target)` | `err:generator.bake_loop_count` | `REQ-SYN-1433` |
| 5 | `true` | `ok(State, Baking(syn.bake_job(State, Document, Instance, Output, Target)), [Job(syn.bake_request(State, Document, Instance, Output, Target, Anchor, FrameStart))])` | `REQ-SYN-1430` |

### cmd:generator.rebake — Regenerate linked cels preserving corrections

- **Satisfies:** REQ-SYN-1431, REQ-SYN-1432
- **Gating:** REQ-SYN-1431, REQ-SYN-1432
- **Effects:** eff:Job: one evaluation job; commit on the result
- **Limits:** as `bake_raster`
- **Payload:** `Rebake`.
- **Result:** `{ job: JobId }`; the job's result holds `BakeCounts { regenerated, kept, converged, kept_source_changed, outside_new_rect, orphaned }`.
- **Errors:** `err:document.not_found`, `err:generator.bake_link_not_found`, `err:generator.instance_not_found`, `err:generator.limit_exceeded`, `err:job.base_revision_stale`.
- **Undo:** one entry on commit; none when nothing changes.
- **Surfaces:** MCP `generator_rebake`; CLI `eidovra generator rebake`; UI Rebake buttons.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.bake_link_exists(State, Document, Link)` | `err:generator.bake_link_not_found` | `REQ-SYN-1431` |
| 2 | `\+ syn.link_instance_exists(State, Document, Link)` | `err:generator.instance_not_found` | `REQ-SYN-1432` |
| 3 | `true` | `ok(State, Rebaking(syn.bake_job_of_link(State, Document, Link)), [Job(syn.rebake_request(State, Document, Link))])` | `REQ-SYN-1431` |

### cmd:generator.bake_unlink — Detach baked pixels from their source

- **Satisfies:** REQ-SYN-1432
- **Gating:** REQ-SYN-1432
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, link: Id<BakeLink>, delete_orphans: bool, confirm_lose: u32 }` (the `BakeUnlink` variant). `delete_orphans` decides whether the orphaned cels of the link are deleted; `confirm_lose` is the number of orphaned cels the dry run reports for that choice, and it is 0 when `delete_orphans` is false.
- **Result:** `{ deleted_orphans: u32 }`.
- **Errors:** `err:document.not_found`, `err:generator.bake_link_not_found`, `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** one undo step restores the link and the deleted orphan cels.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when `delete_orphans` is true; removes the orphaned cels of the link (frames no longer produced by the range); the dry run reports the counts by kind (orphaned cels) and the ids in ascending order.
- **Surfaces:** MCP `generator_bake_unlink`; CLI `eidovra generator bake-unlink`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.bake_link_exists(State, Document, Link)` | `err:generator.bake_link_not_found` | `REQ-SYN-1432` |
| 2 | `ConfirmLose \== destructive.dry_run_count(State, Document, Link, DeleteOrphans)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 3 | `true` | `ok(syn.without_link(State, Document, Link, DeleteOrphans), Unlinked(syn.orphan_count(State, Document, Link, DeleteOrphans)), [])` | `REQ-SYN-1432` |

## 3. Queries

### qry:generator.environment — The evaluation environment of an instance

- **Satisfies:** REQ-SYN-1400
- **Gating:** REQ-SYN-1400
- **Limits:** none
- **Parameters:** `Environment`.
- **Result:** `{ environment: EvalEnvironment, env_hash: ContentHash }`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-1400` |
| 2 | `true` | `ok(syn.environment_of(State, Document, Instance))` | `REQ-SYN-1400` |

### qry:generator.probe — Inspect an intermediate value

- **Satisfies:** REQ-SYN-1405
- **Gating:** REQ-SYN-1405
- **Limits:** probe image at most `limit.max_raster_pixels`
- **Parameters:** `Probe`.
- **Result:** `ProbeResult` (`model.md` section 7); a job is requested when the value is not stored (the result then is `Pending { job }`).
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`, `err:generator.node_not_demanded`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-1405` |
| 2 | `\+ syn.node_demanded(State, Document, Instance, Node)` | `err:generator.node_not_demanded` | `REQ-SYN-1405` |
| 3 | `true` | `ok(syn.probe_result_or_pending(State, Document, Instance, Node, FrameIndex))` | `REQ-SYN-1405` |

### qry:generator.loop_status — Loop-safety analysis of a generator

- **Satisfies:** REQ-SYN-1403
- **Gating:** REQ-SYN-1403
- **Limits:** none
- **Parameters:** `LoopStatus`.
- **Result:** `{ per_output: Vec<{ output: SmolStr, declared: Option<LoopSpec>, safe: bool, offending: Vec<GenNodePath> }> }`.
- **Errors:** `err:document.not_found`, `err:generator.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(syn.loop_status_of(State, Document, Generator, Version))` | `REQ-SYN-1403` |

### qry:generator.library_search — Search procedural assets and effects

- **Satisfies:** REQ-SYN-1406
- **Gating:** REQ-SYN-1406
- **Limits:** `limit` at most 500
- **Parameters:** `LibrarySearch`.
- **Result:** `Vec<GeneratorSummary>` ordered by name.
- **Errors:** `err:generator.invalid_argument`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit > 500` | `err:generator.invalid_argument` | `REQ-SYN-1406` |
| 2 | `true` | `ok(syn.library_matches(State, Text, Kinds, LoopOnly, Limit))` | `REQ-SYN-1406` |

### qry:generator.node_def_list — List custom node definitions

- **Satisfies:** REQ-SYN-1420
- **Gating:** REQ-SYN-1420
- **Limits:** none
- **Parameters:** `NodeDefList`.
- **Result:** `Vec<{ name, versions, inputs, outputs, kind, doc }>`.
- **Errors:** `err:document.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(syn.node_defs(State, Document))` | `REQ-SYN-1420` |

### qry:generator.bake_plan — Describe a bake without running it

- **Satisfies:** REQ-SYN-1430
- **Gating:** REQ-SYN-1430
- **Limits:** none
- **Parameters:** `BakePlan`.
- **Result:** `{ cels: u32, new_layers: u32, new_frames: u32, new_tiles: u32, loss_possible: bool, refusals: Vec<ErrorCode> }`.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-1430` |
| 2 | `true` | `ok(syn.bake_plan_of(State, Document, Instance, Output, Target))` | `REQ-SYN-1430` |

### qry:generator.bake_links — List bake links

- **Satisfies:** REQ-SYN-1430
- **Gating:** REQ-SYN-1430
- **Limits:** none
- **Parameters:** `BakeLinks`.
- **Result:** `Vec<BakeLinkSummary>` with the instance, output, target kind, cel count, stale flag (`env_hash` or run key differs from the instance now).
- **Errors:** `err:document.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(syn.bake_links_of(State, Document, Sprite))` | `REQ-SYN-1430` |

### qry:generator.bake_diff — Corrections of a link

- **Satisfies:** REQ-SYN-1431
- **Gating:** REQ-SYN-1431
- **Limits:** none
- **Parameters:** `BakeDiff`.
- **Result:** per cel `{ corrected_pixels: u32, mask: ImageRef, source_also_changed: u32 }`.
- **Errors:** `err:document.not_found`, `err:generator.bake_link_not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.bake_link_exists(State, Document, Link)` | `err:generator.bake_link_not_found` | `REQ-SYN-1431` |
| 2 | `true` | `ok(syn.bake_diff_of(State, Document, Link))` | `REQ-SYN-1431` |

## 4. Errors added

| Code | When | Details |
|---|---|---|
| `err:generator.node_def_in_use` | a definition is used by a generator | `users` |
