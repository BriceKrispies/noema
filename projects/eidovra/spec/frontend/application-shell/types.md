# Shell types

Owner: UI. Every type in this file is defined here and referenced elsewhere. Dock-layout types are in
[docking.md](docking.md).

Crate placement (rulings-r1 R1.1 and R1.2, `architecture/crate-graph.md`): every type of this file is a core type and lives in
`eidovra-ui-model`, which `eidovra-core` may depend on. `UiState` holds no function of `AppState`. The pure view functions that
read `AppState` and return view models live in `eidovra-view`. The egui boundary (`eidovra-ui`) depends on `eidovra-view` and
holds no type that the core names. `Notification` and `CommandRef` are core types for this reason.

`SelectionTarget` and `SelectionScope` (interactions/selection-commands.md §1; UI-owned) are the one exception to "no domain type here", and
they are placed in `eidovra-ui-model` (ADR-0022), not in `eidovra-core`: `UiState.selection_primary` names `SelectionTarget`, so the type must be
visible to `eidovra-ui-model` without a dependency on `eidovra-core` (which depends on `eidovra-ui-model`, so the reverse edge would be a cycle).
The variants of `SelectionTarget` name ids and value types of the domain crates only, and none of those crates depends on `eidovra-core` or
`eidovra-ui-model`. `eidovra-ui-model` therefore depends on `eidovra-base`, `eidovra-design`, `eidovra-render-core` and, for the variant types,
`eidovra-geometry`, `eidovra-raster` (`TileCoord`, palette index), `eidovra-art` (`Material`), `eidovra-pixel-editor` (`Layer`, `Frame`, `Guide`, `Tag`,
`Tileset`), `eidovra-rig`, `eidovra-physics` (`BodyId`, `ColliderId`, `Constraint`), `eidovra-anim` (`Keyframe`), `eidovra-env` (`SceneObject`),
`eidovra-synth` (`GenNodeKey`) and `eidovra-data` (`Node`, `Asset`, `Document`). The edges point from `eidovra-ui-model` to those crates only; `eidovra-core`
holds `SessionState.selection` of `SelectionTarget` values by importing them from `eidovra-ui-model`, as it already imports `UiState`. The
crate graph states the same rows and edges (architecture/crate-graph.md §2.1 and §3.1, owner ARCH, ADR-0022 item 1): `eidovra-ui-model` has no edge to `eidovra-core`, so there is no cycle. Derives: every type that reaches `AppState`, a command payload or a persisted file
derives `Serialize, Deserialize` with `#[serde(deny_unknown_fields)]` (ADR-0202) and `Clone, Debug, PartialEq, Eq`;
map types are `imbl::OrdMap` or `Vec`, never a hash map (contracts §2 rule 7).

Under ADR-0015 the Rust declarations of this file are the shape of the code Noema emits from its definitions of these types. The
derives and attributes named above are carried by the emitted code, and the serialized form is checked by agreement with Noema's
reference machine (round trip of docking.md §11 for the layout types). A type here is never hand-maintained in a second Rust copy.

## 1. UiState

### type:UiState

- **Owner:** UI

```rust
/// The `ui` layer of AppState (contracts §3). Not undoable, not in project content.
pub struct UiState {
    pub workspace: WorkspaceId,                              // active workspace; must be a key of `layouts`
    pub layouts: OrdMap<WorkspaceId, DockTree>,              // the tree of each workspace (built-in and user)
    pub panel_states: OrdMap<PanelId, PanelUiState>,         // per-panel UI state (scroll-independent options)
    pub focus: FocusRegion,                                  // INV-UI-003
    pub fullscreen: FullscreenMode,
    pub palette: Option<PaletteState>,                       // Some while the palette is open
    pub modals: Vector<ModalState>,                          // bottom of the stack first; len <= ShellLimits::MODAL_MAX_STACK
    pub notifications: Vector<Notification>,                 // oldest first; len <= ShellLimits::NOTIFICATION_MAX
    pub next_notification_id: u64,                          // strictly increasing; starts at 1
    pub next_modal_id: u64,                                  // strictly increasing; starts at 1
    pub recent_commands: Vector<CommandRef>,                 // MRU, most recent first; len <= ShellLimits::RECENT_COMMANDS_MAX
    pub clock_seen: Option<Timestamp>,                       // last Tick time the shell has applied; see ADR-0972
    pub canvas_cursor: OrdMap<PanelId, CanvasCursor>,        // keyboard canvas cursor per viewport panel (CI-UI-09); absent when off
    pub viewports: OrdMap<PanelId, ViewportState>,           // per-viewport camera and view state, owned by viewport/state.md §1
    pub sync_groups: OrdMap<SyncGroupId, SyncGroup>,         // viewport sync groups, owned by viewport/manipulation.md §5 (CI-UI-16)
    pub outline_epochs: OrdMap<OutlineKey, Timestamp>,       // outline recomputation epochs, owned by viewport/overlays-inspection.md §8 (CI-UI-11)
    pub selection_primary: OrdMap<Id<Document>, SelectionTarget>, // primary selection of each open document (rulings R4.3, R4.4)
    pub sampler_paused: bool,                                // set by cmd:ui.sampler_pause; read by the boundary sampler (performance-profiling.md)
    pub pending_export: Option<PendingExport>,               // between cmd:ui.export_pick_destination and the export write or cancel
    pub interaction: InteractionState,                       // the single gesture state of viewport and panels, defined once in interactions/state-machines.md §1.2; default Idle
    pub rail_overlay: Option<RailOverlay>,                   // the open icon-rail overlay; default None; session-only (docking.md §10b, DEF-UI-R11-540)
    pub keyboard_modality: bool,                             // true when the last focus change came from the keyboard; default false; session-only (focus-and-keyboard.md §7, accessibility/keyboard-focus.md §5)
    pub nudge_burst: Option<(Timestamp, (i32, i32))>,        // arrow-nudge burst: deadline and accumulated steps; default None; tick subscriber ui.nudge_burst (workspaces/index.md section 18)
    pub nudge_due: Option<(i32, i32)>,                       // steps of an ended burst awaiting the boundary's commit envelope; default None
    pub pending_eval: OrdMap<Id<GeneratorInstance>, (ContentHash, Timestamp)>, // auto-evaluate: input hash and deadline_tick per instance; default empty; tick subscriber ui.pending_eval
    pub eval_due: OrdMap<Id<GeneratorInstance>, ContentHash>, // due evaluations awaiting cmd:generator.evaluate from the boundary; default empty
    pub prefs: Preferences,                                  // the user's preferences (section 2): theme, density, UI scale and the rest; persisted in the preference store; default `Preferences::default()` (ADR-1162)
}
```

- `prefs` (ADR-1162) is the `Preferences` value (section 2) that `build_style` and the shell views read, so that a pure view function sees the theme, the density and the UI scale. It is persisted in the preference store (the layer's "layouts and preferences only", `architecture/state-model.md` section 1) and set by `cmd:prefs.set`; its initial value is `preferences.default` (section 2.1).
- `canvas_cursor`, `viewports`, `sync_groups`, `outline_epochs`, `selection_primary`, `sampler_paused`, `pending_export`,
  `interaction` and `keyboard_modality` are the shell fields requested by rulings-r1 R4.3 and by the viewport and panel contract issues CI-UI-09, -11 and -16
  and C-27 and C-29.
- `nudge_burst`, `nudge_due`, `pending_eval` and `eval_due` (DEF-UI-R9-690) are the presentation of workspace jobs and commits (rulings-r1 R10.1): session-only, never persisted, never undoable, never part of project content, defaults `None` or empty and cleared at application start. The tick subscribers `ui.nudge_burst` and `ui.pending_eval` (state-model.md section 2.4) read and write only these fields; their behaviour is in `workspaces/index.md` section 18 and `workspaces/procedural-synthesis.md` section 7, which cite this declaration. `Timestamp` values come from explicit `Tick`s (contracts section 8).
- `interaction` is the single interaction state of the viewport and the panels. `InteractionState` is defined once in interactions/state-machines.md §1.2 (8 states, among them the variants `Panel { gesture: PanelGesture }` and `PixelStroke { stroke: CanvasStroke }`), and this file only holds the field (rulings-r1 R4.3). Its default is
  `InteractionState::Idle`. Persistence class: session state, never persisted, never undoable, cleared to `Idle` at application start.
  Every time value it holds is a `Timestamp` from an explicit `Tick` (contracts §8). This places the viewport gesture state in `UiState` (ADR-0146 item 2, which supersedes ADR-0956 on the placement).
- **Decision (DEF-UI-R2-943, DEF-UI-R3-680, DEF-UI-R2-947): `UiState.interaction` governs.** rulings-r1 R4.3 is binding and names `interaction` among the
  `UiState` fields. ADR-0146 item 2 records the placement: the viewport gesture state is `UiState.interaction`, and ADR-0956 is superseded on the
  placement (a gesture held outside `UiState`) for viewport and panel gestures alike (R11.1, ADR-0070) and keeps its rule that a gesture ends in exactly one command. The status line of ADR-0956 names ADR-0146. The shell
  types, the viewport interfaces and `interactions/state-machines.md` §1.3 name this one location (DEF-UI-R4-692 tracks the viewport side).
- Selection (rulings-r1 R10.1): `UiState` holds no selection set. The set is `SessionState` data per `(actor, document)` and panels read it
  through `qry:selection.get`. `UiState.selection_primary` is only the presentation of the primary item in inspectors; hover and the marquee
  in progress are the fields of `UiState.interaction`.
- `UiTransient` (boundary state, `frontend/index.md` §2) keeps raw platform handles (pointer capture tokens and IME composition handles) and presentation state that no other area reads: hover tooltips, scroll positions and palette text. The focus-ring flag is not one of them: it is `UiState.keyboard_modality` (a pure view function reads it, rulings-r1 R1.2 and R11.1; DEF-UI-R7-940). It never keeps a gesture state (rulings-r1 R11.1, ADR-0070): the dock, tab and splitter drags, the field scrub and the terrain stroke are `PanelGesture` values of `UiState.interaction` (`InteractionState::Panel`, view-models.md §6), and each leaves as exactly one command on release.

- `imbl::Vector` is the persistent sequence of ADR-0009.
- `layouts` always contains the fifteen built-in ids (workspaces-presets.md §2). Keys are in `WorkspaceId`
  order, so the canonical encoding is deterministic.
- `recent_commands` is session state: it is cleared when the application starts, and it is not persisted.

The `ui` layer of a freshly started process. The active workspace is `ui:ws.pixel_edit` (`workspaces-presets.md` section 2, "default"; REQ-UI-050; AC-UI-050.2) and `layouts` holds the fifteen built-in trees as the constants `preset(id)` (`workspaces-presets.md` section 1: the live tree "starts equal to the constant at application start"; section 5.3 step 2, the defaults, since no preference file is read by the core). `next_notification_id` and `next_modal_id` start at 1 (the field comments), every other collection is empty and every option is `None` (the field comments: "default None", "default empty"), `interaction` is `Idle`, `fullscreen` is `Off` and `keyboard_modality` is false. `focus` is the first region of the focus order (`focus-and-keyboard.md` section 2), `MenuBar`. `prefs` is `preferences.default` (section 2.1, ADR-1162). `viewports` holds the one viewport panel `ui:panel.viewport` with `ViewportState::default_for(panel, &ViewportPrefs::default)` (`viewport/state.md` sections 1.2, 1.3 and 6).

```noema ui_state.initial
def ui.viewport_panel :: panel_id.
ui.viewport_panel := PanelId("ui:panel.viewport").

def ui_state.initial :: ui_state.
ui_state.initial :=
    UiState(WorkspaceId("ui:ws.pixel_edit"), ui.layouts, map.empty(), MenuBar(), Off(), None(), array.empty(), array.empty(), 1, 1,
            array.empty(), None(), map.empty(),
            map.singleton(ui.viewport_panel, viewport_state.default_for(ui.viewport_panel, viewport_prefs.default)),
            map.empty(), map.empty(), map.empty(), false, None(), Idle(), None(), false, None(), None(), map.empty(), map.empty(),
            preferences.default).
```


**Entity declaration.** The viewports are an entity of the UI layer (`architecture/state-model.md` section 11): `viewport.exists(S, Panel)`
holds when `UiState.viewports` has an entry for the panel, and `viewport.get(S, Panel)` is its `ViewportState`.

```noema ui.entities
entity viewport :: [of(viewport_state), in(app_state, [ui, viewports]), code("viewport.not_found")].
```

### 1.1 Field setters (WG-6739)

`ui_state.with_<field>(U, Value)` is `U` with the field `<field>` replaced by `Value` and every other field unchanged (the convention of `architecture/state-model.md` section 10), for the fields the reducers of `commands-queries.md` and `viewport/commands.md` name.

```noema ui_state.setters
def ui_state.with_workspace :: ui_state -> workspace_id -> ui_state.
ui_state.with_workspace(U, Value) :=
    UiState(Value, layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_layouts :: ui_state -> map(workspace_id, dock_tree) -> ui_state.
ui_state.with_layouts(U, Value) :=
    UiState(workspace(U), Value, panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_focus :: ui_state -> focus_region -> ui_state.
ui_state.with_focus(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), Value, fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_fullscreen :: ui_state -> fullscreen_mode -> ui_state.
ui_state.with_fullscreen(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), Value, palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_palette :: ui_state -> option(palette_state) -> ui_state.
ui_state.with_palette(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), Value, modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_modals :: ui_state -> array(modal_state) -> ui_state.
ui_state.with_modals(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), Value, notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_notifications :: ui_state -> array(notification) -> ui_state.
ui_state.with_notifications(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), Value, next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_next_notification_id :: ui_state -> u64 -> ui_state.
ui_state.with_next_notification_id(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), Value, next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_next_modal_id :: ui_state -> u64 -> ui_state.
ui_state.with_next_modal_id(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), Value, recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_clock_seen :: ui_state -> option(timestamp) -> ui_state.
ui_state.with_clock_seen(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), Value, canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_viewports :: ui_state -> map(panel_id, viewport_state) -> ui_state.
ui_state.with_viewports(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), Value, sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_sampler_paused :: ui_state -> bool -> ui_state.
ui_state.with_sampler_paused(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), Value, pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_pending_export :: ui_state -> option(pending_export) -> ui_state.
ui_state.with_pending_export(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), Value, interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_rail_overlay :: ui_state -> option(rail_overlay) -> ui_state.
ui_state.with_rail_overlay(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), Value, keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_keyboard_modality :: ui_state -> bool -> ui_state.
ui_state.with_keyboard_modality(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), Value, nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_prefs :: ui_state -> preferences -> ui_state.
ui_state.with_prefs(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), Value).

def ui_state.with_recent_commands :: ui_state -> array(command_ref) -> ui_state.
ui_state.with_recent_commands(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), Value, clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_nudge_burst :: ui_state -> option(pair(timestamp, pair(i32, i32))) -> ui_state.
ui_state.with_nudge_burst(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), Value, nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_nudge_due :: ui_state -> option(pair(i32, i32)) -> ui_state.
ui_state.with_nudge_due(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), Value, pending_eval(U), eval_due(U), prefs(U)).

def ui_state.with_pending_eval :: ui_state -> map(id(generator_instance), pair(content_hash, timestamp)) -> ui_state.
ui_state.with_pending_eval(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), Value, eval_due(U), prefs(U)).

def ui_state.with_eval_due :: ui_state -> map(id(generator_instance), content_hash) -> ui_state.
ui_state.with_eval_due(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), Value, prefs(U)).

def ui_state.with_interaction :: ui_state -> interaction_state -> ui_state.
ui_state.with_interaction(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), selection_primary(U), sampler_paused(U), pending_export(U), Value, rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).
```

### type:CanvasCursor

- **Owner:** UI

```rust
/// The keyboard canvas cursor of one viewport, in logical points inside that viewport's canvas (keyboard-focus.md §3.1).
pub struct CanvasCursor { pub panel: PanelId, pub x: f64, pub y: f64 }
```

The cursor is always inside its sprite's canvas (accessibility/requirements.md). It is read by `qry:ui.canvas_cursor`.

### type:RailOverlay

- **Owner:** UI

```rust
/// The one open icon-rail overlay (docking.md §10b). Derived layout decides which groups are rails; this value only names the open one.
pub struct RailOverlay {
    pub group: NodeId,              // the rail group whose panel is shown as an overlay
    pub return_focus: FocusRegion,  // the region that held focus when the overlay opened; focus returns there on close
}
```

`rail_overlay` is presentation of the derived layout (rulings-r1 R10.1): session-only, never persisted, never undoable, `None` at application start. The open and close command is `cmd:ui.rail_overlay_set`.
A rail is the drawing of a group removed from its split by the collapse of docking.md §5.5; the overlay shows only while the layout function lists the group as a rail.

### type:PendingExport

- **Owner:** UI

```rust
/// The export destination between the picker and the write (panels/export-settings.md §3). Cleared by a successful write or by cmd:ui.export_cancel.
pub struct PendingExport {
    pub request_hash: ContentHash,      // DATA type; the compiled export request the write will use
    pub request_id: u64,                // the id of the Effect::PickFile request that returns the destination
    pub destination: Option<SmolStr>,   // opaque locator returned by the picker, <= 1024 bytes; None until the picker returns
}
```

The locator is opaque to the shell, as `RecentEntry::locator` is.

### type:PanelUiState

- **Owner:** UI

```rust
pub struct PanelUiState {
    pub collapsed: bool,            // mirror of the tab group's collapse; the tree is authoritative for layout
    pub options: OrdMap<SmolStr, SmolStr>,   // imbl::OrdMap; panel-defined UI options, keys `[a-z][a-z0-9_]*`, values <= 256 bytes
}
```

The panel's `options` are owned by the panel directory that defines the key; the shell stores and returns them
without interpreting them. At most 32 keys per panel.

### type:PanelId

- **Owner:** UI

```rust
/// A panel identifier `ui:panel.<name>`. The name is one of the rows of panel-registry.md.
pub struct PanelId(pub SmolStr);   // the full canonical text `ui:panel.<name>`, as WorkspaceId holds `ui:ws.<name>` (ADR-1161); <name> matches [a-z][a-z0-9_]{0,39}
```

Values not in the registry are refused with `err:panel.unknown`. The registry is a constant table; a panel
added in a later version is a registry row change, not a data change.

### type:FocusRegion

- **Owner:** UI

```rust
pub enum FocusRegion {
    MenuBar,
    ToolStrip,
    ContextBar,
    Workspace,                 // the dock area; the focused tab group is in docking state
    Panel(PanelId),            // a visible panel's region
    Document(Id<Document>),    // the active document's viewport region
    RailOverlay(NodeId),       // the open overlay of an icon rail (docking.md §10b); at most one, and only while UiState::rail_overlay names that group
    Palette,
    Modal(ModalId),
    StatusBar,
}
```

### type:FocusVia

- **Owner:** UI

```rust
/// How a focus change came about; carried by cmd:ui.focus_set and the only writer of UiState.keyboard_modality.
pub enum FocusVia {
    Keyboard,   // F6 family, menu row, Tab navigation, or the first key press in the window
    Pointer,    // a pointer press in the region
}
```

### type:FullscreenMode

- **Owner:** UI

```rust
pub enum FullscreenMode {
    Off,        // normal workspace
    Canvas,     // menu bar, panels and status bar hidden; viewport and tool strip shown
    Window,     // operating-system window fullscreen (native) or Fullscreen API (browser); chrome unchanged
}
```

The semantics are in [documents-and-fullscreen.md](documents-and-fullscreen.md) §4.

## 2. Preferences

### type:Preferences

- **Owner:** UI

```rust
/// Persisted in the preference store (PLAT adapter), never in a project.
pub struct Preferences {
    pub schema: u32,                                         // = LAYOUT_SCHEMA_VERSION for the layout fields
    pub theme: ThemeSetting,                                 // default Dark
    pub density: DensityMode,                                // DS type (design-system/tokens.md section 2); default Compact (DEF-UI-R11-547)
    pub ui_scale: UiScale,                                   // percent, 75..=200 in steps of 5; default 100
    pub show_status_bar: bool,                               // the one source of the status bar's visibility (view-models.md §3.2, DEF-UI-R11-548)
    pub show_tool_strip: bool,                               // the one source of the tool strip's visibility (view-models.md §3.2, DEF-UI-R11-548)
    pub active_workspace: WorkspaceId,
    pub user_workspaces: OrdMap<WorkspaceId, DockTree>,     // user presets only (ADR-0994 limits); built-ins are constants
    pub keymap: OrdMap<KeymapProfile, Keymap>,               // the stored user records of each profile (type:Keymap of editor/pixel-editor/shortcuts/index.md §1.1, several chords per command, fold order of its §2.3)
    pub recent: Vector<RecentEntry>,                         // len <= ShellLimits::RECENT_MAX
    pub gpu_backend: GpuBackendPreference,                   // ADR-0906 EIDOVRA_GPU_BACKEND
    pub tool_defaults: OrdMap<SmolStr, SmolStr>,             // tool option defaults owned by ASE; shell stores them
    pub viewport: ViewportPrefs,                             // viewport defaults, owned by viewport/state.md §1.3 (CI-UI-11)
    pub reduced_motion: Option<bool>,                        // None follows the platform (accessibility/reduced-motion.md §1)
    pub builtin_layouts: OrdMap<WorkspaceId, DockTree>,     // live trees of built-in workspaces that differ from their constant; absent means unmodified
    pub input: InputPrefs,                                   // pen pressure curve and touch profile (S12, ADR-1519; editor/non-destructive/pt-input.md §2); default `input_prefs.default`
    pub extras: OrdMap<WorkspaceId, OrdMap<SmolStr, SmolStr>>, // optional per-workspace preference values (S23, ADR-1520); omitted from the stored form when empty; keys of unknown workspaces and unknown keys are kept and ignored
    pub tooltips: TooltipPrefs,                              // tooltips on or off, the delay and keyboard focus (WG-6857, ADR-1553; chrome.md section 3.3); default `tooltip_prefs.default`; the explainer key is the keymap's `cmd:ui.explain` in the context `Tooltip`
}

/// Tooltip preferences (WG-6857, ADR-1553). One record. Not undoable, never part of a document.
pub struct TooltipPrefs {
    pub tips_enabled: bool,                                  // show tooltips and the explainer; default true
    pub tips_delay_ms: u32,                                  // 0..=2000 in steps of 50; default 500 (`Motion::tooltip_delay_ms`)
    pub tips_explain_on_focus: bool,                         // keyboard focus counts like the pointer; default true
}

/// Pen and touch preferences (S12). One record, never scalar keys. Not undoable, never part of a document.
pub struct InputPrefs {
    pub pressure: PressureCurve,                             // EDIT type
    pub touch: TouchProfile,                                 // EDIT type
}
```

### 2.1 Defaults and the tokens of a frame (DEF-UI-R11-547)

`Preferences::default()` is: `schema` 1, `theme` `ThemeSetting::Dark`, `density` `DensityMode::Compact`, `ui_scale` 100, `show_status_bar` true, `show_tool_strip` true, `active_workspace` `ui:ws.pixel_edit`, `user_workspaces`, `keymap`, `recent`, `tool_defaults`
and `builtin_layouts` empty, `gpu_backend` `Auto`, `viewport` the `ViewportPrefs` default of `viewport/state.md` §1.3, `reduced_motion` `None` and `tooltips` `tooltip_prefs.default` (on, 500 ms, explain on focus). The default produces `ThemeId::Dark` and `DensityMode::Compact` (REQ-DS-010, AC-DS-010.1).

At start and after every change of `theme`, `density`, `ui_scale` or the host colour scheme, the boundary picks the token set with `theme_tokens(theme_id, preferences.density)` (`design-system/index.md` §7) and the frame is drawn with it, where `theme_id` is `ThemeId::Dark` for `Dark`, `ThemeId::Light` for `Light`, and for `System` the `ThemeId` that the host's
colour-scheme report names (PLAT reports dark or light; `Dark` when the host reports nothing). Density is a preference of the user and not of a workspace: `cmd:prefs.set { change: Density(d) }` stores it, and the frame after the change uses the new set (`ShellMetrics`, types-constants.md §9.1).

`input_prefs.default` is the pair of the `Linear` pressure curve (`points` `[(0, 0), (65535, 65535)]`, `low` 0, `high` 65535) and the touch profile defaults of `editor/non-destructive/pt-input.md` §2 (the values `cmd:input.reset` restores).

```noema pressure_curve.linear
def pressure_curve.point :: array((u16, u16)) -> u16 -> u16 -> array((u16, u16)).
pressure_curve.point(Acc, X, Y) := array.push(Acc, (X, Y)).

def pressure_curve.linear :: pressure_curve.
pressure_curve.linear := PressureCurve(Linear(), pressure_curve.point(pressure_curve.point(array.empty(), 0, 0), 65535, 65535), 0, 65535).
```

```noema touch_profile.default
def touch_profile.bind :: array(touch_binding) -> gesture_kind -> gesture_action -> array(touch_binding).
touch_profile.bind(Acc, Gesture, Action) := array.push(Acc, TouchBinding(Gesture, Action)).

def touch_profile.default_bindings :: array(touch_binding).
touch_profile.default_bindings :=
    touch_profile.bind(touch_profile.bind(touch_profile.bind(touch_profile.bind(touch_profile.bind(
    touch_profile.bind(touch_profile.bind(touch_profile.bind(touch_profile.bind(touch_profile.bind(array.empty(),
        OneFingerDrag(), Draw()),
        TwoFingerPinch(), Zoom()),
        TwoFingerDrag(), Pan()),
        TwoFingerTap(), Undo()),
        ThreeFingerTap(), Redo()),
        ThreeFingerSwipeLeft(), PreviousFrame()),
        ThreeFingerSwipeRight(), NextFrame()),
        FourFingerTap(), ToggleFullscreen()),
        LongPress(), HoldEyedropper()),
        DoubleTap(), FitView()).

def touch_profile.default :: touch_profile.
touch_profile.default := TouchProfile(touch_profile.default_bindings, 250, 10, 500, 8, 48, 400, 60, 0, 0, true).
```

```noema tooltip_prefs.default
def tooltip_prefs.default :: tooltip_prefs.
tooltip_prefs.default := TooltipPrefs(true, 500, true).
```

```noema input_prefs.default
def input_prefs.default :: input_prefs.
input_prefs.default := InputPrefs(pressure_curve.linear, touch_profile.default).
```

```noema preferences.default
def preferences.default :: preferences.
preferences.default :=
    Preferences(1, Dark(), Compact(), UiScale(100), true, true, WorkspaceId("ui:ws.pixel_edit"), map.empty(), map.empty(),
                array.empty(), Auto(), map.empty(), viewport_prefs.default, None(), map.empty(), input_prefs.default, map.empty(), tooltip_prefs.default).
```

`preferences.default` is `Preferences::default()` of the paragraph above, field by field in the order of the struct: `schema` 1, `theme` `Dark`, `density` `Compact`, `ui_scale` 100, `show_status_bar` and `show_tool_strip` true,
`active_workspace` `ui:ws.pixel_edit`, `user_workspaces`, `keymap`, `recent` and `tool_defaults` empty, `gpu_backend` `Auto`, `viewport` `viewport_prefs.default`, `reduced_motion` `None`, `builtin_layouts` empty, `input` `input_prefs.default`, `extras` empty and `tooltips` `tooltip_prefs.default`.

### 2.2 Field setters (WG-6739)

`preferences.with_<field>(P, Value)` is `P` with the field `<field>` replaced by `Value` (the convention of `architecture/state-model.md` section 10), for the fields `cmd:prefs.set`, `cmd:prefs.reset`, `cmd:prefs.recent_add` and `cmd:prefs.recent_clear` write.

```noema preferences.setters
def preferences.with_theme :: preferences -> theme_setting -> preferences.
preferences.with_theme(P, Value) :=
    Preferences(schema(P), Value, density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_density :: preferences -> density_mode -> preferences.
preferences.with_density(P, Value) :=
    Preferences(schema(P), theme(P), Value, ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_ui_scale :: preferences -> ui_scale -> preferences.
preferences.with_ui_scale(P, Value) :=
    Preferences(schema(P), theme(P), density(P), Value, show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_show_status_bar :: preferences -> bool -> preferences.
preferences.with_show_status_bar(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), Value, show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_show_tool_strip :: preferences -> bool -> preferences.
preferences.with_show_tool_strip(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), Value, active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_active_workspace :: preferences -> workspace_id -> preferences.
preferences.with_active_workspace(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), Value, user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_user_workspaces :: preferences -> map(workspace_id, dock_tree) -> preferences.
preferences.with_user_workspaces(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), Value, keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_keymap :: preferences -> map(keymap_profile, keymap) -> preferences.
preferences.with_keymap(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), Value, recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_recent :: preferences -> array(recent_entry) -> preferences.
preferences.with_recent(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), Value, gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_gpu_backend :: preferences -> gpu_backend_preference -> preferences.
preferences.with_gpu_backend(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), Value, tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_tool_defaults :: preferences -> map(str, str) -> preferences.
preferences.with_tool_defaults(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), Value, viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_viewport :: preferences -> viewport_prefs -> preferences.
preferences.with_viewport(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), Value, reduced_motion(P), builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_reduced_motion :: preferences -> option(bool) -> preferences.
preferences.with_reduced_motion(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), Value, builtin_layouts(P), input(P), extras(P), tooltips(P)).

def preferences.with_builtin_layouts :: preferences -> map(workspace_id, dock_tree) -> preferences.
preferences.with_builtin_layouts(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), Value, input(P), extras(P), tooltips(P)).

def preferences.with_input :: preferences -> input_prefs -> preferences.
preferences.with_input(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), Value, extras(P), tooltips(P)).

def preferences.with_extras :: preferences -> map(workspace_id, map(str, str)) -> preferences.
preferences.with_extras(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), Value, tooltips(P)).
def preferences.with_tooltips :: preferences -> tooltip_prefs -> preferences.
preferences.with_tooltips(P, Value) :=
    Preferences(schema(P), theme(P), density(P), ui_scale(P), show_status_bar(P), show_tool_strip(P), active_workspace(P), user_workspaces(P), keymap(P), recent(P), gpu_backend(P), tool_defaults(P), viewport(P), reduced_motion(P), builtin_layouts(P), input(P), extras(P), Value).
```

### 2.3 Persisted workspace preferences (S23, ADR-1520)

The shape stays schema 1 (`LAYOUT_SCHEMA_VERSION` is unchanged): a workspace's own preferences that are not part of its dock tree live in `Preferences.extras[workspace][key]`, a string map per workspace. A reader keeps keys it does not know and writes them back unchanged, so a build with more workspaces or keys never loses a value written by another. A value is read through the typed accessor of the panel that owns the key and a value that does not parse is ignored (the panel's default applies) and is not rewritten. `cmd:prefs.set { change: Extra { workspace, key, value } }` writes one key (`value: None` removes it), is not undoable and is refused with `err:prefs.value_out_of_range` when `key` does not match `[a-z][a-z0-9_.]{0,63}` or when the value is longer than 1024 bytes; the map holds at most 64 keys per workspace and 32 workspaces (the same error). Keys are named `<panel-or-feature>.<setting>`, for example `three_d.free_view.fov_y`, and are listed with the panel that owns them. `PrefGroup::Layout` resets `extras` with the layouts.

### 2.4 Viewport layout per workspace (S20, ADR-1520)

How many views the Document viewport shows (one, two side by side or stacked, or four) is a persisted preference keyed by workspace, in the viewport group of `Preferences`: `ViewportPrefs.layouts: OrdMap<WorkspaceId, ViewportLayout>` (`frontend/viewport/state.md` §1.1). A workspace with no entry uses its preset default (one view; `three_d` two views, the free view and the pixel view, D-uia-12). The layout is a UI value only: it is stored in no document and no request, and the viewports it shows are the `UiState.viewports` entries of the workspace's viewport panels (`VIEWPORTS_MAX` still bounds them). `cmd:prefs.set { change: Viewport(p) }` writes it; `PrefGroup::Tools` resets it with the other viewport defaults. The rectangles of the views inside a workspace are the workspace files' text (not defined here).

### type:UiScale

- **Owner:** UI

```rust
pub struct UiScale(pub u16);   // percent; valid range 75..=200, multiple of 5
```

### type:ThemeSetting

- **Owner:** UI

```rust
pub enum ThemeSetting { System, Light, Dark }   // resolved to a DS ThemeTokens value by DS
```

### type:GpuBackendPreference

- **Owner:** UI

```rust
pub enum GpuBackendPreference { Auto, Dx12, Vulkan, Metal, Gl, WebGpu }
```

Values are checked against the host's available backends (ADR-0906, ADR-1640); an unavailable value is
accepted and reported as `err:prefs.gpu_backend_unavailable` by the host, and the preference keeps `Auto`.

### type:RecentEntry

- **Owner:** UI

```rust
pub struct RecentEntry {
    pub display_name: SmolStr,      // <= 128 bytes
    pub locator: SmolStr,           // `native:<key>`, `opfs:<name>` or `handle:<token>` (grammar below); issued by the PLAT adapter; never path text; <= 133 bytes
    pub last_opened: Timestamp,     // metadata, from the command's issued_at
}
```

The shell never interprets `locator`. Opening goes through PER and PLAT. The locator is an opaque token issued by the adapter and holds
no path text (INV-PLAT-005). It has exactly three forms, one per kind of store, written as text:

| Form | Grammar | Host | Meaning |
|---|---|---|---|
| `native:<key>` | `<key>` is 1 to 64 characters of `[A-Za-z0-9_-]` | native | `<key>` is the recent key that the adapter issued when the entry was added; it keys the adapter's own table `recent-paths.json`, which alone holds the path (platforms/native-host.md sections 5.3 and 10.1). The start-up probe turns it into a session token for `StoreLocation::Native { token }` |
| `opfs:<name>` | `<name>` is 1 to 128 characters of `[a-z0-9._-]` | browser | `<name>` is the file name of a project pack under `eidovra/projects/` in OPFS (no separator, no directory text), passed by the start-up probe as `StoreLocation::Opfs { name }` (platforms/browser-host.md section 5.1) |
| `handle:<token>` | `<token>` is 1 to 20 decimal digits (a `FileToken`, `u64`) | browser | a session-scoped browser handle; the probe does not pass it, and the entry reopens through the picker |

A locator is at most 133 bytes (`opfs:` plus 128 characters is the longest form); a longer text, a text with no form above, an `opfs:` name with a
separator, and a form that does not belong to the host that reads it are rejected by `cmd:prefs.recent_add` with `err:prefs.value_out_of_range`. Stores under `eidovra/drafts/`
are recovered through `qry:autosave.recoverable`, never through the recent list, so no recent locator names them. A stored locator that has no table row
or no longer opens is shown, and opening it goes through the picker.

### type:PreferenceChange

- **Owner:** UI

```rust
pub enum PreferenceChange {
    Theme(ThemeSetting),
    Density(DensityMode),
    UiScale(UiScale),
    ShowStatusBar(bool),
    ShowToolStrip(bool),
    GpuBackend(GpuBackendPreference),
    ToolDefault { key: SmolStr, value: SmolStr },
    ReducedMotion(Option<bool>),
    Viewport(ViewportPrefs),
    Input(InputPrefs),                                       // S12; the `cmd:input.*` commands are preference commands (no history entry)
    Extra { workspace: WorkspaceId, key: SmolStr, value: Option<SmolStr> },   // S23; `None` removes the key
    Tooltips(TooltipPrefs),                                  // WG-6857, ADR-1553; `tips_delay_ms` outside 0..=2000 or not a multiple of 50 is `err:prefs.value_out_of_range`
}
```

### type:PrefScope

- **Owner:** UI

```rust
pub enum PrefScope { All, Group(PrefGroup) }
pub enum PrefGroup { Appearance, Layout, Keymap, Tools, Platform }
```

`Group` resets exactly the fields listed for the group in [commands-queries.md](commands-queries.md) §4.

### type:KeymapProfile

- **Owner:** UI

```rust
pub enum KeymapProfile { Native, Browser }   // ADR-0903: Browser replaces reserved chords
```

### type:CommandRef

- **Owner:** UI

```rust
/// The canonical identifier of a command, `cmd:<ns>.<verb>`, stored without the `cmd:` prefix.
pub struct CommandRef(pub SmolStr);   // validated against [a-z][a-z0-9_]*\.[a-z][a-z0-9_]*
```

This is the only definition of `type:CommandRef` (rulings-r1 R8: the UI shell keeps it and components reference it). A component's
`Dispatch` holds a `CommandRef` of this section and defines no second command-reference type; the second definition in
`frontend/components/index.md` is withdrawn by DEF-UI-R4-693.

## 3. Keyboard

### type:KeyCode

- **Owner:** UI

```rust
/// Plain key identifiers. The boundary maps egui and browser key codes to these values; unmapped keys are not bound.
pub enum KeyCode {
    A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z,
    Num0, Num1, Num2, Num3, Num4, Num5, Num6, Num7, Num8, Num9,
    F1, F2, F3, F4, F5, F6, F7, F8, F9, F10, F11, F12,
    ArrowLeft, ArrowRight, ArrowUp, ArrowDown,
    Enter, Escape, Space, Tab, Backspace, Delete, Home, End, PageUp, PageDown,
    Comma, Period, Slash, Backslash, Semicolon, Quote, BracketLeft, BracketRight, Minus, Equals, Backquote,
    MouseBack, MouseForward,   // the X1 and X2 mouse buttons as chord keys (editor/pixel-editor/parity-gaps/input-run-command.md §5)
}
```

### type:Modifiers

- **Owner:** UI

```rust
pub struct Modifiers { pub mod_key: bool, pub shift: bool, pub alt: bool }
// mod_key is Ctrl on Windows and Linux, Cmd on macOS and the browser meta key on macOS (ADR-0497 `Mod`).
// Ctrl on macOS is a distinct, unbound modifier and is never used by a default binding.
```

### type:Chord

- **Owner:** UI

```rust
pub struct Chord { pub key: KeyCode, pub mods: Modifiers }
```

The stored and the displayed text of a `Chord` is the canonical text of `editor/pixel-editor/shortcuts/index.md` §1 (ADR-0497), not the enum names: the
modifiers `Mod`, `Shift`, `Alt` in that order, joined with `+`, then the key name of that section. The enum variants map to the text of the key
one to one (shortcuts/index.md §1.1): `Num0` to `Num9` are written `0` to `9`, `ArrowUp`, `ArrowDown`, `ArrowLeft` and `ArrowRight` are written `Up`, `Down`, `Left` and `Right`,
`Equals` is written `Equal`, `Backquote` is written `Grave`, and the other variants keep their names (16 keys differ: 10 digits, 4 arrows, `Equals` and `Backquote`). Parsing accepts any modifier order and any case and
returns the canonical text; `Apostrophe` parses as `Quote`; a key outside that section is refused with `err:keymap.unsupported_key`. The canonical text is
the only form that is stored, sorted, compared, shown in a menu row or returned by `qry:ui.keymap`.

### type:KeyBinding

- **Owner:** UI

```rust
pub struct KeyBinding { pub command: CommandRef, pub chord: Chord, pub profile: KeymapProfile, pub source: BindingSource }
pub enum BindingSource { Default, User }
```

## 4. Notifications and modals

### type:Notification

- **Owner:** UI

```rust
pub struct Notification {
    pub id: NotificationId,                 // assigned by the core; the input value is ignored
    pub level: NotificationLevel,
    pub message: String,                    // English, one sentence, 1..=512 bytes, no Unicode control characters
    pub detail: Option<String>,             // <= 2048 bytes, shown on expansion
    pub action: Option<NotificationAction>, // at most one button
    pub dedupe_key: Option<SmolStr>,        // same key replaces the visible notification and increments `repeat`
    pub repeat: u32,                        // 1 for the first post
    pub created_at: Timestamp,              // issued_at of the posting command (metadata)
    pub expires_at: Option<Timestamp>,      // None = sticky until dismissed
}

pub struct NotificationId(pub u64);

pub enum NotificationLevel { Info, Success, Warning, Error, Progress }

pub struct NotificationAction { pub label: SmolStr, pub command: CommandRef, pub arguments_json: Option<String> }
```

`arguments_json` is the serialized payload of a canonical command; it is decoded with the command's own decoder when
the action is pressed. `level` durations are in [dialogs-notifications-progress.md](dialogs-notifications-progress.md) §2.

### type:ModalState

- **Owner:** UI

```rust
pub struct ModalState {
    pub id: ModalId,
    pub kind: ModalKind,
    pub opened_at: Timestamp,
    pub return_focus: FocusRegion,          // where focus goes when the modal closes
}

pub struct ModalId(pub u64);

pub enum ModalKind {
    Confirm(ConfirmSpec),                   // yes/no with a destructive flag
    SequenceConfirm(SequenceConfirmSpec),   // load an image series as one sprite? (dialogs-notifications-progress.md section 1.5)
    Preferences,
    KeymapEditor,
    KeyboardShortcuts,
    About,
    AgentAccess,
    NewProject,
    NewDocument { kind: DocumentKindChoice },
    ExportProfiles,
    WorkspaceManager,
    LayoutImport,
    ParameterForm { command: CommandRef },  // arguments for a command the palette or menu cannot supply directly
}

pub struct ConfirmSpec {
    pub title: SmolStr,                     // <= 80 bytes
    pub body: String,                       // <= 512 bytes
    pub confirm_label: SmolStr,
    pub destructive: bool,                  // destructive buttons are the non-default choice
    pub detail_items: Vec<String>,          // at most 32 items, each <= 160 bytes (for example, unsaved document names)
}

pub struct SequenceConfirmSpec {
    pub picked: SmolStr,                    // file name the user picked
    pub count: u32,                         // number of files of the series, >= 2
    pub first: SmolStr,                     // first file name of the series, <= 255 bytes
    pub last: SmolStr,                      // last file name of the series, <= 255 bytes
    pub files: Vec<SequenceFile>,           // ASE type; the staged files that cmd:sprite.import_sequence takes, in series order
}

pub enum ModalOutcome { Confirm, Cancel, Action(SmolStr) }
```

`DocumentKindChoice` is a PER-owned `DocumentKind` value (contracts §9.2); the shell does not define it.

```rust
pub type DocumentKindChoice = DocumentKind;   // PER-owned (contracts §9.2)
```

## 5. Menus and context

### type:MenuContext

- **Owner:** UI

```rust
/// Facts that enabled and checked predicates read. Computed by view-models.md §3 from AppState; no other source.
pub struct MenuContext {
    pub project_open: bool,
    pub project_dirty: bool,
    pub document_open: bool,
    pub document_dirty: bool,               // the active document's checked-out head differs from its saved head (`is_dirty` of PER)
    pub sprite_active: bool,
    pub layer_selected: bool,
    pub layer_is_background: bool,
    pub layer_mergeable_down: bool,         // the active layer is an unlocked, visible image layer and the sibling directly below it in the same parent is a visible image layer (the preconditions of cmd:layer.merge_down)
    pub cel_selected: bool,
    pub frame_selected: bool,
    pub tag_selected: bool,
    pub timeline_selection_kind: Option<TimelineSelectionKind>, // kind of the timeline's selection (focus-and-keyboard.md section 4.1)
    pub closed_documents_available: bool,   // qry:sprite.closed_documents is not empty
    pub tiled_mode: TiledMode,              // ASE type: the active sprite's tiled preview mode (Off when no sprite is active)
    pub show_options: ShowOptions,          // ASE type: the View > Show toggles (REQ-ASE-877), `ToolState.show`
    pub render_binding_focused: bool,       // a render binding is focused in ui:panel.render_bindings of the active document
    pub transfer_source_available: bool,    // another open sprite document holds a non-empty Frame, Layer or Cel selection of this actor
    pub mask_active: bool,
    pub clipboard_has_content: bool,
    pub undo_available: bool,
    pub redo_available: bool,
    pub node_selected: bool,
    pub asset_selected: bool,
    pub bone_selected: bool,
    pub generator_selected: bool,
    pub scene_open: bool,
    pub clip_selected: bool,
    pub simulation_state: SimulationStateFact,
    pub job_running: bool,
    pub palette_available: bool,
    pub grid_visible: bool,
    pub rulers_visible: bool,
    pub guides_visible: bool,
    pub onion_enabled: bool,
    pub fullscreen: FullscreenMode,
    pub theme: ThemeSetting,
    pub log_level: LogLevel,                // ARCH type
    pub active_tool: ToolId,                // ASE type
    pub is_mcp_session_connected: bool,
    pub status_bar_shown: bool,
    pub tool_strip_shown: bool,
}

pub enum SimulationStateFact { None, Idle, Running, Paused }
```

Field sources are listed in [view-models.md](view-models.md) §3.2. `ToolId` is ASE, `LogLevel` is ARCH.

### type:MenuId

- **Owner:** UI

```rust
/// The eighteen top-level menus, in menu-bar order (window-and-chrome.md §5). Keys of `qry:ui.menu_state`. `ThreeD` (title "3D", owner-decided 2026-12-12, ADR-1521) is between `Geometry` and `Rig`.
pub enum MenuId { File, Edit, View, Image, Layer, Select, Sprite, Generate, Geometry, ThreeD, Rig, Animation, Physics, Scene, Tools, Window, Settings, Help }
```

### type:MenuItemState

- **Owner:** UI

```rust
pub struct MenuItemState {
    pub id: SmolStr,                        // ui:menu.<menu>.<item>
    pub enabled: bool,
    pub checked: Option<bool>,              // None when the item is not a toggle
    pub shortcut: Option<Chord>,            // resolved for the active profile
    pub shortcut_alternative: Option<Chord>,// the browser alternative shown when the profile is Browser
    pub disabled_reason: Option<SmolStr>,   // name of the predicate that failed, for the menu hint
}
```

### type:HelpTarget

- **Owner:** UI

```rust
pub enum HelpTarget { Documentation, ReportIssue, Changelog, Licenses, Keyboard }
```

URLs are constants in `eidovra-ui-model`; they are opened only through `Effect::OpenExternal` (contracts §5).

## 6. Palette

### type:PaletteState

- **Owner:** UI

```rust
pub struct PaletteState {
    pub seed_query: SmolStr,        // text the palette opened with; the live query is UiTransient
    pub opened_at: Timestamp,
}
```

### type:PaletteEntryView

- **Owner:** UI

Renamed from `PaletteEntry` (rulings-r1 R8): `PaletteEntry` is the RAS type. This is the palette's view row of a command.

```rust
pub struct PaletteEntryView {
    pub command: CommandRef,
    pub title: String,              // from the menu row label or the command's registry title
    pub menu_path: Option<String>,  // "Layer > New layer" when the command is in the menu
    pub shortcut: Option<Chord>,
    pub enabled: bool,
    pub disabled_reason: Option<SmolStr>,
}
```

### type:PaletteResults

- **Owner:** UI

```rust
pub struct PaletteResults {
    pub query: String,
    pub hits: Vec<PaletteHit>,      // length <= PALETTE_RESULTS_MAX
    pub total_matches: u32,         // before truncation
}

/// One typed row (I8, ADR-1521). `entry` is `Some` exactly when `kind` is `Command`; `matched` are byte offsets into `label`.
pub struct PaletteHit {
    pub kind: SearchKind,
    pub id: SmolStr,                       // the command id, setting key, panel id or object id in text form
    pub label: String,
    pub path: String,                      // menu path, panel group or object path
    pub entry: Option<PaletteEntryView>,
    pub score: i32,
    pub matched: Vec<u16>,
}
pub enum SearchKind { Command, Setting, Panel, Asset, Document, Layer, Node, SceneObject, Bone, Tag }
pub enum PaletteScope { Commands, Project, ActiveDocument }   // the scope chips
```

## 7. Status bar

### type:StatusBarModel

- **Owner:** UI

```rust
pub struct StatusBarModel {
    pub left: Vec<StatusSegment>,       // ordered as written
    pub centre: Vec<StatusSegment>,
    pub right: Vec<StatusSegment>,
}

pub struct StatusSegment {
    pub id: SmolStr,                    // ui:statusbar.<segment>
    pub text: String,                   // <= 128 bytes
    pub icon: Option<SmolStr>,          // DS icon id
    pub progress: Option<ProgressFact>,
    pub activation: Option<CommandRef>, // a click on the segment issues this command
}

pub struct ProgressFact { pub done: u64, pub total: u64 } // total 0 means indeterminate, as ARCH Progress
```

Segment contents are in [panel-registry.md](panel-registry.md) §3.

## 8. Workspace identifiers

### type:WorkspaceId

- **Owner:** UI

```rust
pub struct WorkspaceId(pub SmolStr);   // canonical text `ui:ws.<name>` (ADR-0990). Built-in: <name> is one of the fifteen names of
// workspaces-presets.md §2. User preset: <name> is `user.<template>.<slug>`, <template> a built-in name, <slug> [a-z0-9][a-z0-9_-]{0,39}
```

### type:WorkspaceSummary

- **Owner:** UI

```rust
pub struct WorkspaceSummary {
    pub id: WorkspaceId,
    pub name: String,               // display name; a user preset name is 1 to PRESET_NAME_MAX_SCALARS scalar values (ADR-0994)
    pub origin: WorkspaceOrigin,
    pub active: bool,
    pub dirty: bool,                // the live layout differs from the stored one
}

pub enum WorkspaceOrigin { BuiltIn, User }   // an imported preset is stored with origin User (commands-queries.md cmd:workspace.import)
```

## 9. Constants

The constants, limits, reference metrics and the type `ShellLimits` are in [types-constants.md](types-constants.md), whose section numbers are the §9 numbers of this file (a file split for size; no identifier changed).
