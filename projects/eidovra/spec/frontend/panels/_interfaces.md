# Panels: interfaces

Owner: UI (`frontend/panels/`). Identifier ranges of the UI numeric range used by this area: 300 to 499 and 800 to 899 (the panel REQ blocks of `index.md` §7; `REQ-UI-145` and `REQ-UI-146` are defined by `application-shell/panel-registry.md` and referenced by `recovery.md` and `terrain.md`); command and query namespaces: none
(panels issue owners' commands, ADR-0960). ADR numbers used by this area: `ADR-0960` to `ADR-0962` and `ADR-0026` (the panel read path of boundary facts, from the principal range because 0950 to 0999 is full). `ADR-0986` (a local selection for ten kinds) is superseded by ADR-0146 item 9 and rulings-r1 R11.2 (the status line of the ADR file is raised, DEF-UI-R7-932):
every kind is a `SelectionTarget` variant and no panel holds a selection of its own (`common.md` §5, rulings-r1 R10.1). The range
0950 to 0999 is fully allocated, so a new decision of this area takes the next free number of 0018 to 0099.

## Provides

Identifiers this area defines for other areas to reference:

| Kind | Identifiers | Defined in |
|---|---|---|
| Panel elements | `ui:panel.asset_browser`, `ui:panel.project_explorer`, `ui:panel.document_hierarchy`, `ui:panel.layer_hierarchy`, `ui:panel.scene_hierarchy`, `ui:panel.generator_graph`, `ui:panel.generation_params`, `ui:panel.properties`, `ui:panel.transform`, `ui:panel.geometry`, `ui:panel.skeleton`, `ui:panel.joint_constraints`, `ui:panel.ik_targets`, `ui:panel.physics_params`, `ui:panel.materials`, `ui:panel.palettes`, `ui:panel.brushes`, `ui:panel.selection_properties`, `ui:panel.timeline`, `ui:panel.animation_curves`, `ui:panel.frames_cels`, `ui:panel.tilesets`, `ui:panel.art_direction`, `ui:panel.export_settings`, `ui:panel.revision_history`, `ui:panel.log`, `ui:panel.performance`, `ui:panel.jobs`, `ui:panel.mcp_operations`, `ui:panel.agent_changes`, and every other row of `application-shell/panel-registry.md` except `ui:panel.viewport` (`ui:panel.preview`, `ui:panel.scene_settings`, `ui:panel.depth_layers`, `ui:panel.diagnostics` and the others listed in `index.md`) | the matching file in this directory (`index.md` lists the file of each row) |
| Panel sub-elements named by other areas | The sub-elements are not `ui:panel.*` ids, because the registry is the only list of those (rulings-r1 R10.4): `ui:control.export_settings.profiles`, `ui:control.export_settings.add_profile`, `ui:control.export_settings.delete_profile`, `ui:control.export_settings.targets`, `ui:control.export_settings.sources`, `ui:control.export_settings.compile`, `ui:control.export_settings.package`, `ui:control.export_settings.validate`, `ui:control.export_settings.write` (`export-settings.md`), `ui:control.timeline.configure` (`animation-timeline.md`), `ui:control.render_bindings.add`, `ui:control.render_bindings.edit`, `ui:control.render_bindings.delete`, `ui:control.render_bindings.canonical` (`render-bindings.md`). The former dotted `ui:panel.export_settings.*` and `ui:panel.timeline.configure` ids are withdrawn. The new-sprite form is the modal opened by the menu row `ui:menu.file.new_sprite` (File menu row 36 of `application-shell/menus-file-edit-view-image-layer-select.md`) and is not a panel |
| Enum | `type:PanelKind` (<!--n:variants:PanelKind-->114 variants) | `common.md` §1 |
| Shared model types | `type:PanelDataState`, `type:EmptyReason`, `type:PanelLocalState`, `type:RowKey`, `type:ContextMenuEntry`, `type:LocalAction`, `type:ListWindow` | `common.md` |
| Panel-local error codes | `err:panel.invalid_number`, `err:panel.target_missing`, `err:panel.query_failed`, `err:panel.no_samples`, `err:panel.text_too_long`, `err:panel.unsupported_target` | `common.md` §8 |
| Panel view-model types | `type:AssetCell`, `type:DocumentGroup`, `type:GroupRow`, `type:LayerRow`, `type:GraphNodeView`, `type:PortView` | each panel file (section 6 or the equivalent) |

Other areas may name these identifiers in their `Surfaces` fields. The surface identifiers they already name that are
not defined here (the viewport panel elements, the render-binding and light panels, menus, tools, the status bar and shortcuts) belong to the shell, viewport and rendering panel authors and are not defined here.

## Consumes

Every identifier a panel file names that another owner defines must appear here. An identifier listed under "Requested"
does not exist yet; its owner must define it before the panel can be built (the panel file names it so that the
dependency is visible).

| ID | Owner | Identifier | What this area needs |
|---|---|---|---|
| C-1 | UI (selection owner, rulings-r1 R4.4) | `type:SelectionTarget`, `type:SelectionSet`, `qry:selection.get` (returns `SelectionSet`, `frontend/interactions/selection-commands.md` §1 and §3) | The panels use the twenty-one variants of the `SelectionTarget` table (`Node`, `Bone`, `Chain`, `Socket`, `Body`, `Collider`, `Constraint`, `KeyLight`, `SceneObject`, `Layer`, `Frame`, `Cel`, `Guide`, `Tag`, `Tileset`, `Tile`, `PaletteEntry`, `Asset`, `Material`, `Key`, `GenNode`). No panel holds a selection of its own |
| C-2 | ARCH | `qry:app.status` (`AppStatus`: `last_tick`, `active_document`, `documents_open`, `dirty_documents`, `epoch`, `jobs_active`) | Active document, open documents, dirty flags, and the Tick time that drives Loading and the stale-sampler rule (`common.md` §2 rule 1, `performance-profiling.md`) |
| C-3 | ARCH | `cmd:job.cancel`, `qry:job.list`, `qry:job.get` | The job list and cancel used by `ui:panel.jobs` |
| C-4 | ARCH | `qry:diag.records`, `cmd:diag.clear`, `cmd:diag.set_level` | The diagnostics ring (`architecture/diagnostics.md`); each `type:DiagRecord` carries `seq: u64`, strictly increasing and never reused (`architecture/diagnostics.md`, REQ-ARCH-094); the field exists, so DEF-UI-R1-349 is satisfied and no request is open |
| C-5 | ARCH | `cmd:txn.apply` | One flat transaction for multi-item edits (ADR-0101) |
| C-6 | ASE | `cmd:layer.*`, `cmd:frame.*`, `cmd:cel.*`, `cmd:tag.*`, `cmd:mask.*`, `cmd:palette.*` (through RAS), `cmd:brush.*`, `cmd:tileset.*`, `cmd:tilemap.*`, `cmd:onion.set`, `cmd:sprite.create`, `qry:layer.tree`, `qry:frame.list`, `qry:cel.list`, `qry:tag.list`, `qry:mask.get`, `qry:brush.list`, `qry:tileset.list`, `qry:anim.playback`, `qry:anim.onion`, `qry:onion.get`, `type:CellRef` | Sprite commands and queries as defined in `editor/pixel-editor/` (all exist) |
| C-7 | DATA | `cmd:asset.*`, `cmd:node.*` (`cmd:node.reparent`, `cmd:node.reorder`, `cmd:node.create`), `cmd:document.*` (`create`, `open`, `rename`, `close`, `set_kind`), `qry:asset.list`, `qry:asset.get`, `qry:node.get`, `qry:node.world_transforms`, `qry:validate.*` | Asset and node commands; the `Reject` reference policy of ADR-0205 |
| C-8 | ENV | `cmd:scene.*`, `cmd:terrain.update`, `cmd:terrain.delete`, `cmd:terrain.set_heights` (`terrain.md`) (lights are `SceneObjectKind::Light` objects, added and edited by `cmd:scene.object_add`, `cmd:scene.object_update`, `cmd:scene.object_delete`, rulings-r1 R9.1, ADR-0717), `cmd:scatter.*`, `qry:scene.get`, `qry:scene.objects`, `qry:scene.inspect_object`, `qry:scene.visible` | Scene commands and queries (`environments/`); `qry:scene.objects` takes `after` and `limit` (`environments/queries.md`), paged as `common.md` §4.1 describes |
| C-9 | SYN | `cmd:generator.*` (exists, including `cmd:generator.instance_set_params`, `cmd:generator.instance_set_version`, `cmd:generator.replace_source`), `qry:generator.*` (exists, including `qry:generator.output`) | Generator editing and reads |
| C-10 | RIG | `cmd:bone.*`, `cmd:ik.*`, `cmd:pose.*`, `cmd:socket.*`, `cmd:skin.*`, `cmd:rig.*`, `qry:rig.*`, `qry:pose.session`, `qry:skin.deform` | Rig commands and queries (`rigging/`) |
| C-11 | PHY | `cmd:physics.*`, `cmd:sim.*`, `qry:physics.*`, `qry:sim.state` | Physics commands and queries (`physics/`) |
| C-12 | ANI | `cmd:clip.*`, `cmd:key.*`, `cmd:curve.*`, `cmd:anim.*`, `qry:clip.*`, `qry:key.list`, `qry:curve.samples`, `qry:curve.value`, `qry:anim.events` | Animation commands and queries (`animation/`) |
| C-13 | ART | `cmd:material.*`, `cmd:artdir.*`, `qry:material.*`, `qry:artdir.effective`, `qry:artdir.report`; `qry:artdir.golden_status` (defined by ART in `rendering/art-direction/commands-artdir.md`, parameter `document: Id<Document>`, result `Vec<GoldenStatus>`; the request DEF-ART-R5-690 is resolved and no request is open); `qry:material.sample_pattern` (its `document` parameter for scope This document is requested, DEF-ART-R7-931) | Art direction and material commands and queries (`rendering/art-direction/`). The golden line of `art-direction.md` reads the golden state query, never `qry:artdir.report` |
| C-14 | GEO | `cmd:geometry.*`, `qry:geometry.bounds`, `qry:geometry.check_mesh`, `qry:geometry.surface_metric` | Geometry commands and queries (`geometry/`) |
| C-15 | EXP | `cmd:export.*`, `qry:export.*` | Export profile, compile and write, as in `export/compile-pipeline.md` sections 8 and 9 |
| C-16 | MCP | `cmd:agent.*`, `qry:agent.*`, `cmd:permission.*`, `qry:permission.*`; the host status and pairing state (Requested, DEF-MCP-R1-300) | Agent sessions, grants, audit (`mcp/`, `security/`) |
| C-17 | REN | `qry:render.cache_status`, `qry:render.inspect_pixel`, canonical render of a material or asset thumbnail; `qry:render.pass_timings` (REN, `rendering/commands.md`) | Thumbnails and previews are canonical (ADR-0004) |
| C-18 | PER | `qry:history.list`, `qry:revision.get`, `qry:revision.diff`, `qry:branch.list`, `cmd:history.undo`, `cmd:history.redo`, `cmd:history.goto`, `cmd:history.configure`, `cmd:branch.create`, `cmd:branch.checkout`, `cmd:branch.fast_forward` (payload `{ document, source, target, expected_head }`), `cmd:branch.delete`, `cmd:document.open`, `cmd:document.rename`, `cmd:document.close`, `cmd:project.save`, `cmd:project.open`, `cmd:project.new` | Revisions, branches, history and project lifecycle (`persistence/commands-history-revision-branch.md`, `persistence/commands-project-document.md`). These are PER's definitions; CR-1 is satisfied by them |
| C-19 | UI (shell and interactions) | `cmd:selection.set`, `cmd:selection.clear`, `qry:selection.get` (`frontend/interactions/selection-commands.md`); `prefs.*`, panel open and close, modal dialogs, workspace order | Shell services used by every panel |
| C-20 | DS | Colour tokens, font sizes, focus colour, error and warning colours, the checker pattern | Visual values; this file's pixel metrics (`common.md` §9.1) are the values the design system must adopt |
| C-21 | PLAT | `Effect::Clipboard`, `Effect::PickFile`, `Effect::OpenExternal`, the host-status boundary | Clipboard, file dialogs and host status (`contracts.md` §5) |
| C-22 | PERF | budgets for `ui:panel.performance` (`PERF_WINDOW_FRAMES`, frame budget 16.7 ms) | Budget constants (CR-4) |
| C-23 | VER | the test harness for `ui-interaction` and `golden-image` methods | Harness that drives panels through the runtime boundary |
| C-24 | SYN | `cmd:generator.graph_edit` (Requested, CR-5) | Graph edits of the generator graph panel |
| C-25 | RAS | `err:palette.entry_in_use` (refused removal of a used index, `details.index` and `details.count`), `err:palette.size_limit` (full palette); `cmd:palette.remove` with `remap_to` (`raster/palette.md`, `raster/errors.md`) | Refused palette removal and full palette. RAS defines these codes; the earlier names `index_in_use` and `full` are not used |
| C-26 | ENV | `cmd:scene.object_add` (the new object is the top of the draw order), then `cmd:scene.object_move` `{ object, index }` (both defined in `environments/commands-scene.md`; `Scene::object_order`) | Drop position and draw order of scene objects |
| C-27 | PERF/REN/UI shell | The frame-time window is `HostSnapshot.frame_timings`, of type `type:FrameTimings` (`performance/measurement.md` §3; ADR-0147): no query returns it. `qry:render.pass_timings` (REN, `rendering/commands.md`) for per-pass timings; `cmd:ui.sampler_pause` `{ paused: bool }` (defined in `application-shell/commands-queries.md`; sets `UiState::sampler_paused`, read by the boundary) | Frame-time window, per-pass timings and the sampler pause of `performance-profiling.md` |
| C-29 | UI shell | `cmd:ui.export_pick_destination` `{ request_hash }` (records `UiState::pending_export` and emits `Effect::PickFile`) and `cmd:ui.export_cancel` (clears it), both defined in `application-shell/commands-queries.md`; `UiState::pending_export` is the stored destination between picker and write (`application-shell/types.md`) | Export write flow of `export-settings.md` |
| C-28 | ARCH | `HostSnapshot` (`architecture/runtime.md` §6.1, ADR-0128, ADR-0026): `frame_timings`, `sampler_heartbeat: Option<Timestamp>` (Unix ms of the last sampler sample; `None` before the first), `endpoint: Option<SmolStr>` (`Some` while the host serves; `None` reads as "host not running"), `pairing: PairingStatus` (SEC). These are fields of the snapshot only: no `UiState` field holds them and no command or query returns them | Stale-sampler rule, MCP host status (`mcp-operations.md`, `agent-sessions.md`, `diagnostics-capabilities.md`) |
| C-30 | ARCH, MCP | Host-answered `qry:agent.audit` (`architecture/queries.md` §7; result `AuditPage`, `mcp/agent-sessions.md` §9) reaches the panels as the requested snapshot field `HostSnapshot.agent_audit: HostRead<Vec<SessionAudit>>` (CR-6, DEF-ARCH-R11-930) | Recent calls of `mcp-operations.md` and the recorded calls of `agent-changes.md` |

## Contract requests

These are needs this area cannot meet alone. Each one names the owner that must act and the identifiers it must provide.

### CR-1 (PER) — revisions, branches and document lifecycle

Satisfied by the existing PER definitions listed in C-18: the panels use `cmd:branch.fast_forward` (with its
`expected_head` field; the MCP tool `promote` composes it, ADR-0803, DEF-MCP-R1-301), `cmd:branch.delete`,
`cmd:history.goto`, and the rest of that list. PER's definitions are the only ones used, and no request is open with PER.

### CR-2 (UI selection owner, `frontend/interactions/`) — selection variants

Accepted. `frontend/interactions/selection-commands.md` §1 has every variant the panels select: `Socket`, `Constraint`, `Frame`,
`Cel`, `Tag`, `Tileset`, `Tile`, `PaletteEntry`, `Asset`, `Material`, `Key` and `GenNode` beside the earlier ones, with the id
types and list orders of its table of variants (DEF-UI-R2-912, DEF-UI-R3-660, DEF-UI-R4-736). The panels of the table below use
`selection.items`, read through `qry:selection.get` and changed through `cmd:selection.set`; no panel keeps a local selection or
highlight set (rulings-r1 R11.2, ADR-0146 item 9), so no entity is in two sets.

| Variant | Id type | Owner | Panels |
|---|---|---|---|
| `Asset(Id<Asset>)` | `Id<Asset>` | DATA | asset-browser |
| `Tag(Id<Tag>)` | `Id<Tag>` | ASE | frame-cel-management |
| `Key(Id<Keyframe>)` | `Id<Keyframe>` | ANI | animation-curves |
| `Socket(Id<Socket>)` | `Id<Socket>` | RIG | skeleton-hierarchy |
| `Constraint(Id<Constraint>)` | `Id<Constraint>` | PHY | joint-constraints, physics-parameters |
| `Material(Id<Material>)` | `Id<Material>` | ART | materials |
| `PaletteEntry(u8)` | `u8` | RAS | palettes, palette-usage |
| `Tile(TileCoord)` | `TileCoord` | RAS | tilesets |
| `Tileset(Id<Tileset>)` | `Id<Tileset>` | ASE | tilesets |
| `GenNode(GenNodeKey)` | `GenNodeKey` | SYN | generator-graph |

`Frame`, `Cel`, `Body`, `Chain`, `Collider`, `SceneObject`, `KeyLight`, `Bone`, `Layer`, `Node` and `Guide` were already variants.

### CR-3 (UI shell and interactions) — selection verbs

Withdrawn. The verbs are defined in `frontend/interactions/selection-commands.md`: `cmd:selection.set` with `SelectionMode`
Replace, Add, Subtract, Toggle and `Range { to }` (payload `{ document, mode, targets }`), `cmd:selection.clear`,
`cmd:selection.select_all`, `cmd:selection.remove_missing`, `cmd:selection.set_primary`, and `qry:selection.get`. The panels
use these only: a plain click is mode Replace, Ctrl-click is mode Toggle, and Shift-click is mode `Range { to: clicked row }`.
The panels have no separate toggle or range verb (DEF-UI-R1-302, DEF-UI-R2-945).

### CR-4 (PERF, REN, sampler) — profiling data

Needed by: `performance-profiling.md`, `art-direction.md` (golden progress), `export-settings.md` (job progress).

- The frame-time window is `HostSnapshot.frame_timings` (`type:FrameTimings`, PERF; ADR-0147), up to `PERF_WINDOW_FRAMES = 3 600`
  entries. No query returns it and none is requested from PERF; the panel reads the snapshot that the frame function receives.
- The per-pass timing query of REN (`qry:render.pass_timings`, defined in `rendering/commands.md`), unavailable on a backend without timestamp queries, with an explicit flag.
- Budget constants from PERF (frame budget 16.7 ms at 60 Hz, graph scale 2× budget).
- The boundary-status channel (DEF-ARCH-R1-300, ADR-0128, ADR-0026) is the `HostSnapshot` of C-28: the sampler's last sample time
  (`sampler_heartbeat`), the endpoint and the pairing and token state are read from the snapshot the frame function receives;
  none is written to `UiState` and none is read by a query. `UiState::sampler_paused` is the one value the boundary reads from
  `UiState`: the host holds `UiState` and its sampler reads `sampler_paused` directly when it records a frame
  (`application-shell/commands-queries.md`, `cmd:ui.sampler_pause`), and the performance panel reads the same field from the
  `UiState` it is given. The snapshot has no `sampler_paused` field.

### CR-6 (ARCH, MCP) — host-answered reads for panels

Needed by: `mcp-operations.md`, `agent-changes.md`. ADR-0026.

```rust
pub enum HostRead<T> { Ok(T), Refused(ErrorCode), NotRunning }   // Refused carries err:permission.denied
pub struct SessionAudit { pub session: ActorId, pub page: AuditPage }   // AuditPage: mcp/agent-sessions.md section 9
// HostSnapshot.agent_audit: HostRead<Vec<SessionAudit>>
```

- In step 2 of the frame (`runtime.md` §6.1) the host evaluates the `read.agent` right of the human actor (`queries.md` §7 rule H3),
  and when it holds it calls `qry:agent.audit` for each open session in ascending `ActorId` order with `limit = AUDIT_ROWS_PER_SESSION = 50`
  (the newest entries), and stores the pages in `agent_audit`. A refused right stores `HostRead::Refused(err:permission.denied)` and reads no
  log; an absent host stores `HostRead::NotRunning`. The panel never calls `qry:agent.audit` itself and never reads the host log.
- ARCH adds the field and this build step to `runtime.md` and ADR-0128 (DEF-ARCH-R11-930), and a snapshot field for the host capability status and `PointerSourceInfo` of `diagnostics-capabilities.md` (DEF-ARCH-R11-931). The pairing line of the MCP panel uses
  `HostSnapshot.pairing`, so `qry:agent.bridge` is not read by any panel.

### CR-5 (SYN) — generator graph editing and node layout

Needed by: `generator-graph.md`. ADR-0963.

- `cmd:generator.graph_edit` (defined in `synthesis/commands.md` §3) with payload `GraphEdit { document, generator, version, edits }`
  (`document` per rulings-r1 R3.6). `edits: Vec<GraphEdit>` with SYN's `type:GraphEdit` (`synthesis/commands.md` §1):
  `AddNode { kind: NewNodeKind, pos: (i32, i32) } | DeleteNode { key: GenNodeKey } | Connect { from: GenNodeKey, to: GenPort } |
  Disconnect { to: GenPort } | SetLiteral { key: GenNodeKey, value: GenValue } | MoveNode { key: GenNodeKey, pos: (i32, i32) }`,
  with `GenPort { node, arg, index }` and `NewNodeKind` (`Const`, `Param`, `Call`) as SYN defines them. `AddNode` carries no key:
  SYN allocates the `GenNodeKey` (`allocated` in the result). Result: `{ version, new_version, allocated }`. Errors: SYN's list.
  Defined by SYN; the panel's read-only fallback is withdrawn (DEF-UI-R2-166 resolved on the panel side).
- A presentation record of node positions in the generator record (`GenNodeKey` to `(i32, i32)` canvas units), changed only by
  this command.

## Contract issues

1. **`SelectionTarget` covers every kind the panels select.** Resolved by CR-2 (accepted). No panel holds a selection of its own
   (`common.md` §5; rulings-r1 R10.1). ADR-0986, which allowed a local selection for ten kinds, is superseded by ADR-0146 item 9 (rulings-r1 R11.2); the
   change of its status line is DEF-UI-R7-932.
2. **`selection.*` verbs.** Resolved by `frontend/interactions/selection-commands.md` (CR-3 withdrawn).
3. **Panel-level errors are not in contracts §16.** Contracts §16 requires every error to be a command error with an
   `err:` code. Panel-local errors are not command errors (ADR-0960). This file defines them as UI-local values in
   `common.md` §8 and states that they never reach a command result or MCP. ARCH should confirm this reading.
4. **Node layout is presentation data in the document (ADR-0963).** Contracts §3 lists the document fields and has no
   presentation field for generator nodes. Resolution requested: CR-5 (SYN), which adds the record. ARCH should confirm
   that presentation records in `Document` are allowed by contracts §3.1.
5. **Names without a registry row (DEF-UI-R2-971).** The panel owner's choice, per `application-shell/panel-registry.md` §1.2: the
   name `agent_activity` is `ui:panel.mcp_operations` (the MCP activity list of this directory); `new_sprite` is not a panel and has no panel row. The
   new-sprite modal (`project-explorer.md`) is opened by the menu row `ui:menu.file.new_sprite` (File menu row 36 of
   `application-shell/menus-file-edit-view-image-layer-select.md`) and is not a panel. The former panel
   identifier of the modal is withdrawn; the one reference to it in `editor/pixel-editor/structure/sprite.md` is raised for that area
   (DEF-ASE-R4-720). The rename-table rows are the shell's to add (DEF-UI-R3-662). Lights: the lights content is
   `ui:panel.lights` (registry row), and the key light is `cmd:artdir.set_light` (ART, ADR-0417); no `cmd:light.*` exists.

## Deficiencies filed by this area

None are written to `reviews/deficiencies/` by this area; the coordinator records them. The contract requests above are the
open items.
