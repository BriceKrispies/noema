# Ledger WG-6730: app.init and the initial value of every type it needs

`app.init :: app_state` is `app_state.initial` applied to `runtime_startup.desktop` (`architecture/runtime.md` section 1.3). Each layer's initial value is
a formula block beside the text of its owner (list at the end). Nothing is designed: every value cites the specification, and the points the text does not
answer are the rows below. A point that is hard to reverse is not decided here; it is under "Questions for the coordinator", with the reading used meanwhile.

## Owner decisions (2026-12-11)

The four questions of the first version of this ledger were decided by the owner on 2026-12-11.

1. **Initial permission policy.** The first state holds the empty `GrantPolicy` (`permission_state.initial`); the boundary installs the policy. The default policy of `security/capabilities.md` section 9 is not part of `app.init`.
2. **`NodeId` of the twelve presets.** Pre-order numbering 1..n (a node before its first child's subtree, that before its second's), `next_node_id = n + 1`. Stated in one sentence beside the presets in `frontend/application-shell/workspaces-presets.md`.
3. **`ToolState`.** `SessionState` gains `tool: ToolState` and drops `active_tool` (the active tool is `tool.active`, one holder), by ADR-1161; the commands `cmd:tool.select`, `cmd:tool.restore`, `cmd:tool.set_symmetry` and `qry:tool.state` of `colour.md` section 6 are cited in `state-model.md`. `session_state.initial` uses `tool_state.default`: `active` `Pencil`, `previous` `None`, `symmetry` all off (`colour.md` section 4). Note: the owner message said "add"; `active_tool` was removed because keeping both would give the active tool two holders, which `editor/pixel-editor/_interfaces.md` ("These replace ... the missing active tool") also reads.
4. **`PanelId` text.** The full canonical `ui:panel.<name>`, as `WorkspaceId` is `ui:ws.<name>`, by ADR-1161. Changed: the Rust comment of `type:PanelId` and `ui.viewport_panel` in `frontend/application-shell/types.md`; the 111 panel tabs of the twelve presets and the explanatory text in `frontend/application-shell/workspaces-presets.md`; the two panel generators of `frontend/viewport/commands.md` (the test panels `"main"` and `"side"`, which are no registry rows, become the one viewport `"ui:panel.viewport"`).

## Decided from the text

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | The startup value of `app.init` (`runtime_startup.desktop`) | `RuntimeStartup(capability_report.native_windows, Some(gpu_limits.desktop), eviction_policy.native)`: profile `NativeWindows` (the desktop host; ADR-0906 lists Windows, macOS and Linux and the owner's host is Windows) with a hardware DX12 adapter. Any other host passes its own value to `app_state.initial` | `runtime.md` section 1.3 (the composition root reads the platform, so a pure init needs one stated value), `platforms/capability-matrix.md` sections 2.1 and 3 |
| 2 | `StoreBinding.mode` with no project | `ReadWrite` | `OpenMode` is `ReadWrite` or `ReadOnly` (`store-api.md`); `ReadOnly` is the exceptional mode (REQ-PER-071), so the non-exceptional value is read |
| 3 | `CapabilityReport.build_id` | 32 zero bytes | The value is `build-manifest.json` content read at start (`build-packaging.md` sections 8, 8.1, `native-host.md`); a pure value cannot read it, and no value is fixed. `types.md` section 6 requires 32 bytes |
| 4 | State of `CAP-PLAT-PEN`, `CAP-PLAT-PEN-TILT`, `CAP-PLAT-PEN-ERASER`, `CAP-PLAT-PINCH` on the native Windows profile | `Available`, empty reason, no handling | The Native column names a Windows binding (`WM_POINTER`; winit magnify) and the `Degraded` case is "a device or host without the binding"; the row describes the binding, and a device cannot be known by a pure value |
| 5 | State of `CAP-PLAT-PERSIST` and `CAP-PLAT-FS-PATHS` | `Available` | Native column "not applicable" / "never; tokens only"; `Available` means no limitation to report (§3.1 headless states `CAP-PLAT-FS-PATHS` `Available` for the same "not applicable") |
| 6 | `CAP-PLAT-NOTIFY` reason text | state `Degraded`, handling `Degraded`, reason "No native notification delivery in version 1; the in-app area carries every notification." | The row's handling cell (`Degraded`: in-app area, no platform call) and `native-host.md` section 8; the wording is composed from the row (`types.md`: English, at most 128 bytes; the text is 89 bytes) |
| 7 | `GpuLimits` of the desktop value | `max_texture_dimension_2d` 8192, `max_buffer_size` 268435456, `max_uniform_buffer_binding_size` 65536, `max_storage_buffers_per_shader_stage` 8, `max_compute_workgroups_per_dimension` 65535 | The first three are the "WebGPU default" comments of `gpu-architecture.md` type:GpuLimits; the last two are "0 on WebGL2" there (so at least 1: `capability-matrix.md` section 2.1) and take the `wgpu::Limits::default()` values of the pinned wgpu 31.0.1 (`technology-baseline.md` section 3.1), which the spec does not restate |
| 8 | `ViewportState.camera.view_width` and `view_height` at start | 256 and 256 | `viewport/state.md` section 1.3 sets them to "the viewport's physical size", unknown to a pure value and written by the layout pass on the first frame; `rendering/camera.md` section 1 default is 256 by 256 |
| 9 | Preset `NodeId`s and `next_node_id` | owner decision 2 | `docking.md` INV-UI-001 |
| 10 | `tool_settings` at start | one entry per `ToolId` (24), each the defaults of `colour.md` section 4 | `colour.md` section 3 ("one entry for every `ToolId`") and section 4 ("Every `ToolId` variant has its own `ToolSettings` with the values of the table"), `SCN-06` item 4; this overrides the literal "all collections empty" of `state-model.md` section 7, which names `active_tool` separately and does not mention `tool_settings` |
| 11 | `UiState.focus` at start | `MenuBar` | `focus-and-keyboard.md` section 1 (exactly one focus owner while a region is visible) and section 2 (the first region of the order is `MenuBar`; "first region of section 2 that is visible") |
| 12 | `UiState.viewports` and `panel_states` at start | `viewports` holds the one entry `PanelId("viewport")` with `ViewportState::default_for`; `panel_states` is empty | `viewport/state.md` sections 1.2 ("every viewport starts with the values default_for") and 6 ("One `ViewportState` exists per viewport panel"); `panel_states` has no stated entry and `PanelUiState` defaults are `collapsed` of the tree and no options |
| 13 | `SessionState.closed_retention_min` | 15 | field comment of `state-model.md` (`files.closed_retention_min`, default 15) |
| 14 | `ClosedDocuments.next_serial` | 1 | `type:ClosedDocumentRecord` "serial: 1, 2, 3 ... per session"; rule 4 of the section |
| 15 | Translator: `array.empty()`, `set.empty()` | added to `translate.py` as `prim(arrEmpty(T), [])` and the empty `std.Set`; no existing block uses either name, so the translation of every other file is byte-identical | `[]` (a list literal) is `tr.list-literal`, which cannot be changed without changing other files; `Vec`/`Vector` fields and `OrdSet` fields need an empty value |
| 16 | `DiagRing` | capacity 1024, `min_level Info`, no record, `dropped` 0, `next_seq` 1 | `diagnostics.md` type:DiagRing ("DIAG_RING_CAPACITY = 1024", "default Info", "starts at 1") and `state-model.md` section 7 |
| 17 | `AutosaveState` | enabled true, interval 60000 ms, nothing pending | `autosave-recovery.md` section 2 and `part-d-preferences.md` section 1.3 (`files.recover_enabled` on, 60 s) |
| 18 | Eviction policy | 1 GiB, `LeastRecentlyUsed` | `incremental-computation.md` section 4.2 (Native, ADR-1055) |

## Where each block is

`runtime.md` (`app.init`: `runtime_startup.desktop`, `app_state.initial`, `app.init`), `state-model.md` (`session_state.initial`, `derived_store.initial`), `data-model/project-document.md` (`project_state.empty`),
`editor/pixel-editor/colour.md` (`colour.defaults`), `editor/pixel-editor/parity-gaps/session-help.md` (`closed_documents.empty`), `security/capabilities.md` (`permission_state.initial`),
`persistence/revisions-branches.md` (`persistence_session.initial`), `persistence/store-api.md` (`store_binding.initial`), `persistence/autosave-recovery.md` (`autosave_state.initial`, `recovery_list.empty`),
`architecture/diagnostics.md` (`diag_ring.initial`), `architecture/incremental-computation.md` (`eviction_policy.native`), `platforms/capability-matrix.md` (`capability_report.native_windows`),
`rendering/gpu-architecture.md` (`gpu_limits.desktop`), `rendering/projection.md` (`projection.default`), `frontend/application-shell/types.md` (`ui_state.initial`),
`frontend/application-shell/workspaces-presets.md` (`ui.preset_helpers`, the twelve `ui.preset.<id>`, `ui.layouts`), `frontend/viewport/state.md` (`viewport_state.default_for`, `perspective_inspect.default`),
`frontend/viewport/overlays-inspection.md` (`overlay_set.default`).

The initial `UiState` shows the workspace `ui:ws.pixel_edit` with the dock tree `preset(pixel_edit)` of `workspaces-presets.md` section 2.0b, because section 2 marks it "default", REQ-UI-050 and AC-UI-050.2 require
it ("a fresh preference document yields `active_workspace == ui:ws.pixel_edit`"), and section 5.3 step 2 uses it when no preference file exists.
