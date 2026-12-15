# Panels: shared model

Owner: UI (`frontend/panels/`). This file defines what every panel has in common: the panel kinds,
the five data states, the local state a panel keeps, how a panel reads the document and how it
acts on it, selection synchronization, the context-menu contract, keyboard focus, accessibility,
virtualization and the fixed pixel metrics. The per-panel files apply these rules and define only
what is specific to each panel.

Placement and source (ADR-0015, rulings-r1 R1.2): the panel definitions are pure Noema functions; the Rust blocks state the behaviour and
the Rust-level types of the emitted code. `UiState` and the types it holds (`PanelLocalState`, `ContextMenuEntry`) live in the core
UI-state crate; the pure view functions `view_*(&AppState) -> ViewModel` live in the view crate that depends on it. The egui boundary
(the trusted runtime) renders the view model and holds no domain state.

Sources: the brief section 14 (`requirements/source-brief.md`); `architecture/contracts.md` sections 2, 4, 9; `architecture/state-model.md`
section 2; ADR-0003, ADR-0102, ADR-0499; the WAI-ARIA tree view pattern (https://www.w3.org/WAI/ARIA/apg/patterns/treeview/); egui_dock 0.23
(https://docs.rs/egui_dock/0.23.0/egui_dock/).

## 1. Panel kinds

### type:PanelKind

- **Owner:** UI

The closed set of panel kinds. The serialized name of each variant is the suffix of its `ui:panel.`
identifier, so `PanelKind::LayerHierarchy` is `ui:panel.layer_hierarchy`. Panels are not plugins; a new kind is a
change to this enum and to this file.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum PanelKind {
    AssetBrowser,        // ui:panel.asset_browser     asset-browser.md
    ProjectExplorer,     // ui:panel.project_explorer  project-explorer.md
    DocumentHierarchy,   // ui:panel.document_hierarchy document-hierarchy.md
    LayerHierarchy,      // ui:panel.layer_hierarchy   layer-hierarchy.md
    SceneHierarchy,      // ui:panel.scene_hierarchy   scene-hierarchy.md
    GeneratorGraph,      // ui:panel.generator_graph   generator-graph.md
    GenerationParams,    // ui:panel.generation_params  generation-parameters.md
    Properties,          // ui:panel.properties        properties-inspector.md
    Transform,           // ui:panel.transform         transform-inspector.md
    Geometry,            // ui:panel.geometry          geometry-inspector.md
    Skeleton,            // ui:panel.skeleton         skeleton-hierarchy.md
    JointConstraints,    // ui:panel.joint_constraints joint-constraints.md
    IkTargets,           // ui:panel.ik_targets        ik-targets.md
    PhysicsParams,       // ui:panel.physics_params    physics-parameters.md
    Materials,           // ui:panel.materials         materials.md
    Palettes,            // ui:panel.palettes          palettes.md
    Brushes,             // ui:panel.brushes           brushes.md
    SelectionProperties, // ui:panel.selection_properties selection-properties.md
    Timeline,            // ui:panel.timeline          animation-timeline.md
    AnimationCurves,     // ui:panel.animation_curves  animation-curves.md
    FramesCels,          // ui:panel.frames_cels       frame-cel-management.md
    Tilesets,            // ui:panel.tilesets          tilesets.md
    ArtDirection,        // ui:panel.art_direction     art-direction.md
    ExportSettings,      // ui:panel.export_settings   export-settings.md
    RevisionHistory,     // ui:panel.revision_history  revision-history.md
    Log,                 // ui:panel.log               diagnostics.md
    Performance,         // ui:panel.performance       performance-profiling.md
    Jobs,                // ui:panel.jobs              performance-profiling.md
    McpOperations,       // ui:panel.mcp_operations    mcp-operations.md
    AgentChanges,        // ui:panel.agent_changes     agent-changes.md
    AgentSessions,       // ui:panel.agent_sessions       agent-sessions.md
    AgentPermissions,    // ui:panel.agent_permissions    agent-permissions.md
    AnimationLayers,     // ui:panel.animation_layers     animation-layers.md
    AnimationStates,     // ui:panel.animation_states     animation-states.md
    ArtMetrics,          // ui:panel.art_metrics          art-metrics.md
    Biomes,              // ui:panel.biomes               biomes.md
    Color,               // ui:panel.color                colour.md
    Diagnostics,         // ui:panel.diagnostics          diagnostics-capabilities.md
    DocumentOverrides,   // ui:panel.document_overrides   document-overrides.md
    ForceFields,         // ui:panel.force_fields         force-fields.md
    GeneratorSource,     // ui:panel.generator_source     generator-source.md
    Lights,              // ui:panel.lights               lights.md
    PaletteRemap,        // ui:panel.palette_remap        palette-remap.md
    PaletteUsage,        // ui:panel.palette_usage        palette-usage.md
    Pattern,             // ui:panel.pattern              patterns.md
    PatternEditor,       // ui:panel.pattern_editor       pattern-editor.md
    PhysicsBodies,       // ui:panel.physics_bodies       physics-bodies.md
    Projection,          // ui:panel.projection           projection.md
    Ramps,               // ui:panel.ramps                colour-ramps.md
    ReferenceScenes,     // ui:panel.reference_scenes     reference-scenes.md
    ScatterRules,        // ui:panel.scatter_rules        scatter-rules.md
    SimControls,         // ui:panel.sim_controls         sim-controls.md
    SimTimeline,         // ui:panel.sim_timeline         sim-timeline.md
    SkinWeights,         // ui:panel.skin_weights         skin-weights.md
    SurfaceInspector,    // ui:panel.surface_inspector    surface-inspector.md
    ToolOptions,         // ui:panel.tool_options         tool-options.md
    VariationSet,        // ui:panel.variation_set        variation-set.md
    Variations,          // ui:panel.variations           variations.md
    SceneSettings,       // ui:panel.scene_settings       scene-settings.md
    DepthLayers,         // ui:panel.depth_layers         depth-layers.md
    Preview,             // ui:panel.preview              preview.md
    RenderBindings,      // ui:panel.render_bindings      render-bindings.md
    Recovery,            // ui:panel.recovery             recovery.md
    Terrain,             // ui:panel.terrain              terrain.md
    Dependencies,        // ui:panel.dependencies         application-shell/arch-workspace-system.md
    StageInspector,      // ui:panel.stage_inspector      application-shell/arch-workspace-system.md
    Overrides,           // ui:panel.overrides            application-shell/arch-workspace-system.md
    AnimMotionPaths,       // ui:panel.anim_motion_paths  anim-motion-paths.md
    AnimAudio,             // ui:panel.anim_audio  anim-audio.md
    AnimConstraints,       // ui:panel.anim_constraints  anim-constraints.md
    AnimMesh,              // ui:panel.anim_mesh  anim-mesh.md
    AnimWeightPaint,       // ui:panel.anim_weight_paint  anim-weight-paint.md
    AnimOutfits,           // ui:panel.anim_outfits  anim-outfits.md
    AnimBake,              // ui:panel.anim_bake  anim-bake.md
    AnimPaint,             // ui:panel.anim_paint  anim-paint.md
    AnimTimelapse,         // ui:panel.anim_timelapse  anim-timelapse.md
    DitherTiles,           // ui:panel.dither_tiles  edit-dither-tiles.md
    FontLibrary,           // ui:panel.font_library  edit-font-panels.md
    FontGlyphEditor,       // ui:panel.font_glyph_editor  edit-font-panels.md
    FontMetrics,           // ui:panel.font_metrics  edit-font-panels.md
    FontKerning,           // ui:panel.font_kerning  edit-font-panels.md
    FxMasks,               // ui:panel.fx_masks  edit-fx-masks.md
    FxTransform,           // ui:panel.fx_transform  edit-fx-masks.md
    FxSmart,               // ui:panel.fx_smart  edit-fx-smart.md
    FxCorrections,         // ui:panel.fx_corrections  edit-fx-smart.md
    FxStack,               // ui:panel.fx_stack  edit-fx-stack.md
    FxParams,              // ui:panel.fx_params  edit-fx-stack.md
    HardwareProfile,       // ui:panel.hardware_profile  edit-hardware-profile.md
    InputSettings,         // ui:panel.input_settings  edit-input-settings.md
    PaletteTools,          // ui:panel.palette_tools  edit-palette-tools.md
    PaletteCompliance,     // ui:panel.palette_compliance  edit-palette-tools.md
    PaletteCycling,        // ui:panel.palette_cycling  edit-palette-tools.md
    ReferenceBoard,        // ui:panel.reference_board  edit-reference-board.md
    VectorInspector,       // ui:panel.vector_inspector  edit-vector.md
    GenBake,               // ui:panel.gen_bake  gen-bake.md
    GenCameraPresets,      // ui:panel.gen_camera_presets  gen-camera-presets.md
    GenDirectionalSprites, // ui:panel.gen_directional_sprites  gen-directional-sprites.md
    GenGraphInspector,     // ui:panel.gen_graph_inspector  gen-graph-inspector.md
    GenLighting,           // ui:panel.gen_lighting  gen-lighting.md
    GenMaterialChannels,   // ui:panel.gen_material_channels  gen-material-channels.md
    GenModelImport,        // ui:panel.gen_model_import  gen-model-import.md
    GenModifiers,          // ui:panel.gen_modifiers  gen-modifiers.md
    GenShaderEditor,       // ui:panel.gen_shader_editor  gen-shader-editor.md
    SceneAlignSnap,        // ui:panel.scene_align_snap  scene-align-snap.md
    SceneAssetCatalog,     // ui:panel.scene_asset_catalog  scene-asset-catalog.md
    SceneCollisionEditor,  // ui:panel.scene_collision_editor  scene-collision-editor.md
    SceneExternalChanges,  // ui:panel.scene_external_changes  scene-external-changes.md
    SceneInstanceOverrides, // ui:panel.scene_instance_overrides  scene-instance-overrides.md
    SceneLossReport,       // ui:panel.scene_loss_report  scene-loss-report.md
    ScenePipelines,        // ui:panel.scene_pipelines  scene-pipelines.md
    SceneRevisionCompare,  // ui:panel.scene_revision_compare  scene-revision-compare.md
    SceneTerrainRules,     // ui:panel.scene_terrain_rules  scene-terrain-rules.md
    SceneTileEditor,       // ui:panel.scene_tile_editor  scene-tile-editor.md
    SceneTileLayers,       // ui:panel.scene_tile_layers  scene-tile-layers.md
}

impl PanelKind {
    pub const ALL: [PanelKind; 114] = [/* every variant above, in declaration order */];
    pub fn id(self) -> &'static str; // "ui:panel." + serde name, exact match of the table above
}
```

Rules:

- A panel kind may appear at most `PANEL_INSTANCES_PER_KIND_MAX = 4` times in one workspace.
- A panel with a sub-element identifier (for example `ui:control.export_settings.compile`) is a control inside
  its panel, not a separate panel kind.
- `ui:panel.jobs` (the job list) is a top-level panel kind, `PanelKind::Jobs`, as the panel registry and the
  workspace templates place it (DEF-UI-R1-653, DEF-UI-R2-913). Its file is `performance-profiling.md`.
- `ui:menu.file.new_sprite` (the new-sprite modal, see `project-explorer.md`) is not a panel kind; it is documented as the
  content of its owning kind. The render bindings panel (`render-bindings.md`) has the kind `RenderBindings`; the id `ui:panel.render_bindings` is defined by the
  heading of its file, and the registry lists it with a `see` row. The recover files panel (`recovery.md`) has the kind `Recovery` and the terrain panel (`terrain.md`) the kind `Terrain`; the registry rows define `ui:panel.recovery` and `ui:panel.terrain`.

### 1.1 Common definition of a panel

Every kind in §1 has these parts, each specified in its own file:

| Part | Content |
|---|---|
| Layout | Dimensions in px, regions, ASCII wireframe with annotations |
| Data source | The `qry:` identifiers it reads; no other data path exists |
| Controls | Each control, the command it issues, its enable rule |
| Selection | How the panel shows and changes `selection.items` |
| States | Empty, loading, error text and placement |
| Context menu | Entries, each mapped to a `cmd:` identifier and an availability rule |
| Keyboard | Focus order and every key the panel handles |
| Accessibility | Roles, names, state announcements |
| Native and browser | Differences, if any, from the shared rules in §10 |
| Requirements | `REQ-UI-` blocks with acceptance criteria and their `TEST-UI-` ids |

## 2. Data states

### type:PanelDataState

- **Owner:** UI

Every data-bearing panel region is in exactly one of these states. The state is derived, never stored.

```rust
pub enum PanelDataState<T> {
    Ready(T),                    // query answered with a value; T may be empty
    Empty { reason: EmptyReason },
    Loading { since: Timestamp },// AppStatus::last_tick (ARCH) when the query was issued (rule 1)
    Error { code: ErrorCode, message: String }, // code: any err: identifier of the query or command
}

```

### type:EmptyReason

- **Owner:** UI

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EmptyReason {
    NoDocument,     // no open document is active
    NoItems,        // the query answered with zero items and no filter is active
    FilteredOut,    // zero items after the filter text, but the unfiltered set is non-empty
    NotApplicable,  // the selection is of a kind this panel does not show
}
```

Derivation rules:

1. `Loading` applies while a query issued for the current `AppState::epoch` has no answer. Time comes
   only from `qry:app.status` (`AppStatus::last_tick`, ARCH), never from the wall clock or a frame
   counter. When the query is issued the panel stores `since = last_tick` (`None` is read as the
   value that was current at issue, so `elapsed` is 0). The indicator is visible when
   `elapsed = last_tick - since >= LOADING_SHOW_DELAY_MS`, where `LOADING_SHOW_DELAY_MS = 150` and both
   values are Unix milliseconds of Tick time. The rule is evaluated on every Tick, so the visible state
   is a pure function of `(AppState, last_tick)` (ADR-0972). A faster answer never flashes it, and a
   change of frame rate cannot change it.
2. `Error` is shown when the query returns `Err(QueryError)`. The panel displays `code` and `message`
   verbatim and a Retry button that re-issues the same query.
3. `Empty` is shown when `Ready` would contain zero rows. `reason` selects the text in each panel's
   empty-state table.
4. A query that answers `err:project.not_found` or `err:document.not_found` after a document was
   closed is `Empty { reason: NoDocument }`, not `Error`.

Each panel's file names its empty texts; the error line format is fixed in §8.

## 3. Panel-local state

### type:PanelLocalState

- **Owner:** UI

Presentation state of one panel instance. It lives in `UiState` (the `ui` layer), so it is saved
with the workspace layout and never enters the document history.

```rust
pub struct PanelLocalState {
    pub kind: PanelKind,
    pub filter: SmolStr,                       // text filter, UTF-8, at most FILTER_BYTES_MAX = 256
    pub scroll_row: u32,                       // first visible row index
    pub collapsed: OrdSet<RowKey>,             // tree rows the user collapsed
    pub column_widths_px: OrdMap<SmolStr, u16>,// per-column width, see §4.3
    pub tab: Option<SmolStr>,                  // active sub-tab where the panel has tabs
    pub show_selected_only: bool,              // view filter: list only rows that are selected; default false
    pub show_reach: bool,                      // ik-targets only: draw reach rings; default false, other kinds ignore it
    pub zoom_step: u8,                         // panels with a zoom only: index into the panel's zoom steps; default 2
    pub sort_key: Option<SmolStr>,             // list panels with a sort control; None = the panel's default key
}

```

### type:RowKey

- **Owner:** UI

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum RowKey {
    Doc(Id<Document>),
    Node(Id<Node>),                // DATA
    Layer(Id<Layer>),              // PXL
    Frame(Id<Frame>),              // PXL
    Scene(Id<Scene>),              // ENV
    Bone(BoneId),                  // RIG
    Group(SmolStr),                // a named group row, e.g. "Constraints"
}
```

Rules:

- `FILTER_BYTES_MAX = 256`. A longer filter is truncated at a character boundary on input.
- `scroll_row` is clamped to `[0, max(0, row_count - visible_rows)]` on every frame.
- `collapsed` may contain keys of rows that no longer exist; they are ignored and pruned when the
  set is re-saved after more than 1 024 entries.
- Clearing `PanelLocalState` (for example "Reset panel") restores the defaults in each file, with
  `show_selected_only = false` and `show_reach = false`; it never issues a command and never changes `selection.items`.

## 4. Data path and command path

### 4.1 Reads

- A panel reads the document only through `qry:` identifiers (`contracts.md` section 4). It never
  reads `AppState` fields directly, never caches domain values across frames, and never holds a
  reference into `AppState` past the end of a frame.
- Every query is sent as `QueryEnvelope { actor, request }` (`contracts.md` section 4; rulings-r1 R2.2), with the
  actor of the human session. The query is authorized as data, like a command; a refused query is an `Error` state
  (§2 rule 2), and a panel never reads around the query path to get around a refusal.
- Exception (ADR-0026): boundary facts and the host-answered queries of `HOST_ANSWERED_QUERIES` (`queries.md` §7) are not `QueryRequest` values. A panel reads them only from named fields of the `HostSnapshot` that the frame function receives (`_interfaces.md` C-28, C-30, CR-6). A `HostRead::Refused` is the `Error` state of §2 rule 2 with the error line of §8, never retried and never read around (REQ-UI-304).
- A query is keyed by `(query id, canonical parameters, AppState::epoch)`. The panel re-issues a
  query only when the key changes. `epoch` increments once per successful top-level command
  (`state-model.md` section 2), so an unchanged epoch reuses the answer.
- A list query whose owner defines a cursor (a `Page` parameter with an `after` cursor, as ENV defines for `qry:scene.objects`) is
  paged: the panel requests the first `QUERY_PAGE_ROWS_MAX = 512` rows, and when the scroll position reaches the last loaded row it
  requests the next page with the cursor of the last row. Rows past the loaded window are never displayed as absent. A list query
  without a cursor, or one that states a bounded set, is shown as its first 512 rows with the notice "Showing first 512 of N". Each
  per-panel file names its paging parameter or states that the query returns a bounded set.

### 4.2 Writes

- Every user action that changes content produces exactly one `CommandEnvelope`
  (`contracts.md` section 4) through the runtime (ADR-0102). A panel never calls `transition` itself
  and never changes `AppState`.
- Each control's file names the command, its payload and its undo behaviour. When a control needs
  several commands, they are wrapped in `cmd:txn.apply` as one flat transaction (ADR-0101); the
  transaction is one history entry.
- A panel that edits a field sends `precondition: Some(expected)` where the target has an
  `expected_revision` field (for example `cmd:export.profile_update`), so a stale panel cannot
  overwrite a newer edit. A refused precondition shows the `err:` code and re-reads the target.
- A dry run of a command is requested with `ExecutionMode::DryRun` for the confirmation dialogs that
  each file names (delete with references, bake, promote).

### 4.3 Numeric and text fields (decision ADR-0962)

- A text or numeric field keeps an uncommitted draft string in egui memory. The draft is committed
  on Enter, on focus loss and on Tab. Escape restores the last stored value and sends nothing.
- A numeric field accepts decimal literals and the unit suffixes its file names. An input that does
  not parse shows `err:panel.invalid_number` in the field's tooltip and sends no command.
- Drag-scrub on a numeric label changes the value locally on each frame and sends exactly one
  command on release, carrying the final value. The gesture is one history entry. Cancelling the
  drag (Escape while held, or the pointer leaving the window) restores the value and sends nothing.
- Column widths in list panels are dragged on the header divider in whole px, clamped to
  `COLUMN_W_MIN_PX = 40` and `COLUMN_W_MAX_PX = 600`.

## 5. Selection synchronization

Selection is session state (the kinds are `SelectionTarget`, owned by UI, rulings-r1 R4.4). The selection set is held per
`(actor, document)` in `SessionState` (rulings-r1 R10.1), so an agent's selection never disturbs the user's. Panels read the set
through `qry:selection.get` and never hold their own selection of domain entities. `UiState` holds only the presentation of the set
(the primary item shown in inspectors, hover and the marquee in progress).

Rules:

1. A panel row or control that is selected is displayed as selected if and only if its target is in
   `selection.items` (`OrdSet<SelectionTarget>`, read through `qry:selection.get`). Nothing else marks a row as
   selected: no panel holds a selection of domain entities of its own (rulings-r1 R10.1, ADR-0148; ADR-0986 no longer applies).
2. The gestures map to `cmd:selection.set` (defined in `frontend/interactions/selection-commands.md`
   §2; the mode values are `SelectionMode` of that file's §1):
   - plain click: `set` with mode `Replace` and the one target;
   - Ctrl-click: `set` with mode `Toggle` and the one target;
   - Shift-click: `set` with mode `Range { to: <clicked target> }` (`selection-commands.md` §2). The owner takes the anchor
     from `SelectionSet.anchor` and selects the items between the anchor and `to` in the list order of the kind, as one
     `Replace` of the full range. The panel sends it only when the anchor is a visible row of this panel; otherwise
     Shift-click behaves as a plain click.
3. The selection change is never undoable (`contracts.md` section 3, session layer).
4. Every kind that a panel selects is a variant of `SelectionTarget` (`selection-commands.md` §1, table of variants): `Node`,
   `Bone`, `Chain`, `Socket`, `Body`, `Collider`, `Constraint`, `KeyLight`, `SceneObject`, `Layer`, `Frame`, `Cel`, `Guide`, `Tag`,
   `Tileset`, `Tile`, `PaletteEntry`, `Asset`, `Material`, `Key` and `GenNode`. A panel therefore never needs a selection of its
   own. A row that is not a domain entity (a session, a revision, a profile, a job, a log record, a binding) is panel-local
   focus, which is presentation in `PanelLocalState` or `UiState` and is never a selection.
5. A selection that refers to a target which no longer exists is pruned by the owner's command
   result; the panel shows nothing for it and does not error.
6. Selection of more than `SELECTION_ITEMS_MAX = 4 096` items is refused by the selection commands (`selection-commands.md` §1 and §5,
   `err:selection.limit_exceeded`); the panel shows that error in its error line (§8).
7. Commands of a panel act on `selection.items` of their kind, as read by `qry:selection.get` for the active document and the
   caller's session (the session selection; rulings R11.2: a panel keeps no local highlight set and ADR-0961's interim clause is superseded).

Panels that change what is selected display the selection count in their footer, for example
"3 selected".

## 6. Context menus

- Right-click on a row or a panel's empty area opens a context menu. Right-click on a row
  that is a selectable kind first makes that row the only selected item if it was not selected (one
  `cmd:selection.set` with mode `Replace`), then opens the menu.
- Each entry is a `ContextMenuEntry` mapped to exactly one `cmd:` identifier or to exactly one `LocalAction` variant below
  (`command` and `local` are never both `Some` and never both `None`). The local actions are view changes (expand, collapse, reset
  column width, open a panel) and the clipboard copy `CopyText`.

### type:ContextMenuEntry

- **Owner:** UI

```rust
pub struct ContextMenuEntry {
    pub label: SmolStr,                 // English, title case as in the panel file
    pub command: Option<CommandId>,     // None only for a local action
    pub local: Option<LocalAction>,
    pub enabled: bool,                  // computed from the rule named by the file
    pub disabled_reason: Option<SmolStr>, // shown as tooltip; required when enabled is false
    pub shortcut: Option<SmolStr>,      // display only; the keymap owns bindings
    pub separator_before: bool,
    pub destructive: bool,              // menu shows the item in the error colour from DS
}
```

### type:LocalAction

- **Owner:** UI

```rust
pub enum LocalAction {
    ExpandAll,                  // sets collapsed = empty
    CollapseAll,                // collapsed = every RowKey::Group and tree row with children
    ResetColumns,               // column_widths_px = empty (defaults of §4.3)
    ResetPanel,                 // every PanelLocalState field back to its default (§3)
    ToggleShowSelectedOnly,     // flips show_selected_only
    ToggleShowReach,            // flips show_reach (ik-targets)
    OpenPanel(PanelKind),       // makes the named panel visible and focused in the workspace; changes UiState layout only
    CopyText(SmolStr),          // text built by the pure view function from the displayed row; emits one Effect::Clipboard(ClipboardRequest::WriteText(text))
    SetFilter(SmolStr),         // sets PanelLocalState::filter to the text (a view change; at most FILTER_BYTES_MAX)
    PasteText,                  // emits one Effect::Clipboard(ClipboardRequest::Read); the text goes into the focused draft (§4.3)
}
```

Rules:

- A local action changes `PanelLocalState` or the workspace layout in `UiState` only, except `CopyText`, which changes nothing and
  returns exactly one `eff:Clipboard` effect (`ClipboardRequest::WriteText`, PLAT) to the runtime. No local action sends a
  `CommandEnvelope` or creates a history entry (REQ-UI-307). Naming rule for every panel file: an entry
  labelled "Copy <thing>" that names no `cmd:` is `CopyText` of the text of `<thing>` as displayed (a file may state another text, such as
  JSON); an entry labelled "Show in <panel>" is `OpenPanel` of that panel kind; a "Paste" entry on a text draft or field is `PasteText`, and
  the draft is committed by §4.3, so the only command is the field's own, sent on commit. A `CopyText` entry is enabled when its row exists
  and the text is not empty; an `OpenPanel` entry is enabled when the panel kind is registered (the shell opens it, or focuses an open instance).
- A disabled entry is shown, not hidden, with `disabled_reason` as a tooltip. An entry is hidden only
  if the reason it would not apply is that the panel shows a different kind of target.
- `destructive` entries (delete, discard, revoke) are followed by a confirmation dialog when the
  file says so; the confirmation is the modal dialog of the shell and uses `cmd:...` dry run first.
- The keyboard equivalent of the context menu is Shift+F10 or the Menu key, which opens the same
  menu at the focused row.

## 7. Keyboard and focus

Shared rules, applied by every panel:

| Key | Behaviour in every panel |
|---|---|
| Tab / Shift+Tab | Move focus to the next or previous focusable control inside the panel; past the last control, focus leaves the panel to the next panel in the workspace order (the shell owns that order) |
| Ctrl+Tab | Move focus to the next panel in the workspace (shell) |
| Escape | Cancel the current gesture or draft; if none, leave the panel's inline editor; never closes a panel |
| Shift+F10, Menu | Open the context menu at the focused row |
| F2 | Rename the focused row where the file defines a rename |
| Delete | Delete the focused row through its command, with the confirmation rule of §6 |
| Enter | Activate the focused row or control (its default action) |
| Up, Down, Home, End | Move focus between rows in list and tree panels (ARIA treeview model, §11) |

The focus indicator is a 2 px outline in the DS focus colour, drawn outside the control's bounds,
so it is visible on every control (`REQ-UI-456`). Focus never lands on a disabled control.

## 8. Error line format

Errors shown in a panel use one line: `<code> — <message>`, where `code` is the `err:` identifier
without the `err:` prefix (for example `layer.not_found`) and `message` is the English text of the
error. The line is shown in the panel's error region, in the DS error colour, and is also readable
by assistive technology as an alert (§11).

Panel-local error codes, all in the `panel` namespace, owned by UI:

| Code | Meaning | Where it is shown |
|---|---|---|
| `err:panel.invalid_number` | A numeric field's draft does not parse or is out of its range | field tooltip, field border in error colour |
| `err:panel.target_missing` | A row the user acted on no longer exists when the command is sent | panel error line; the panel re-reads |
| `err:panel.query_failed` | A query returned an error that has no more specific display | panel error line with Retry |
| `err:panel.no_samples` | `HostSnapshot.frame_timings.samples` is empty (ADR-0147) | panel error line of the performance panel, no Retry |
| `err:panel.text_too_long` | A filter or name exceeds its byte limit | field tooltip |
| `err:panel.unsupported_target` | A panel was asked to show a target kind it does not support | empty state text `Not applicable` |

These codes are UI-local: they never reach a command result or MCP, because panels have no
commands and no MCP tools (ADR-0960).

## 9. Virtualization and metrics

### 9.1 Fixed metrics (px, egui logical points)

| Constant | Value | Used for |
|---|---|---|
| `PANEL_HEADER_H` | 24 | Panel title bar |
| `ROW_H` | 24 | Every list and tree row; the minimum control size (`ds.control_slot_h`), because a row holds buttons that the host draws in exactly their rectangle (WG-6861) |
| `PROP_ROW_H` | 24 | One property line in an inspector |
| `FIELD_H` | 24 | Text, numeric and drop-down fields; the minimum control size (`interact_size`, `ds.control_slot_h`): a field is drawn in exactly its rectangle and the host does not grow one (WG-6861) |
| `LABEL_W` | 120 | Label column of an inspector |
| `INDENT_W` | 14 | Tree indent per level |
| `DISCLOSURE_SZ` | 12 | Tree disclosure triangle |
| `ICON_SZ` | 16 | Row icons |
| `HIT_MIN` | 22 | Minimum interactive hit area, both axes. A control whose drawn marker is smaller has a hit rectangle of `HIT_MIN × HIT_MIN` px centred on the marker (§9.1 rule below) |
| `SCROLLBAR_W` | 10 | Vertical scrollbar width |
| `FOCUS_RING_W` | 2 | Focus outline width |
| `PANEL_MIN_W` | 180 | Minimum panel width |
| `PANEL_MIN_H` | 120 | Minimum panel height |
| `OVERSCAN_ROWS` | 8 | Rows rendered above and below the visible range |
| `OVERSCAN_COLUMNS` | 4 | Columns rendered left and right of the visible range in two-axis grids (§9.2) |

Panels with a different metric state it in their file; the values above are the defaults for all.

The metrics of the table as definitions (WG-6736), the names the panel bodies of `layer-hierarchy.md`, `palettes.md`, `properties-inspector.md` and `animation-timeline.md` read: `panel.header_h` is `PANEL_HEADER_H`, `panel.row_h` is
`ROW_H`, `panel.prop_row_h` is `PROP_ROW_H`, `panel.field_h` is `FIELD_H`, `panel.label_w` is `LABEL_W`, `panel.indent_w` is `INDENT_W` and `panel.disclosure_sz` is `DISCLOSURE_SZ`.

```noema panel.metrics
def panel.header_h :: int.
panel.header_h := 24.

def panel.row_h :: int.
panel.row_h := ds.control_slot_h.

def panel.prop_row_h :: int.
panel.prop_row_h := 24.

def panel.field_h :: int.
panel.field_h := ds.control_slot_h.

def panel.label_w :: int.
panel.label_w := 120.

def panel.indent_w :: int.
panel.indent_w := 14.

def panel.disclosure_sz :: int.
panel.disclosure_sz := 12.
```

Hit rule: a marker (port, swatch, handle) drawn smaller than `HIT_MIN` has the `HIT_MIN × HIT_MIN` hit square centred on its centre, with
integer px edges (top-left corner at `centre − 11`). Where two hit squares overlap, the nearer centre wins and an exact tie goes to the
earlier item in the panel's row or key order. The drawn marker does not change size.

### 9.2 Virtualization

- Lists and trees render only rows in `[scroll_row - OVERSCAN_ROWS, scroll_row + visible + OVERSCAN_ROWS]`.
- Row height is fixed per panel. A row never changes height to fit content; long text is clipped with
  an ellipsis and shows the full text in its tooltip.
- `ListWindow` is the computed visible range:


### type:ListWindow

- **Owner:** UI

```rust
pub struct ListWindow { pub first: u32, pub last_exclusive: u32 } // in rows
```

Computed from `scroll_row`, the viewport height and `ROW_H`; pure and unit-testable.

Two-axis grids (the animation timeline, the tileset grid) use one `ListWindow` per axis with the §9.2 overscan, and build only cells
inside both windows: at most `(visible_rows + 2 * OVERSCAN_ROWS) * (visible_columns + 2 * OVERSCAN_COLUMNS)` per frame.

### 9.3 Limits

| Limit | Value | Result when exceeded |
|---|---|---|
| Rows in one list panel | 65 536 | A list with a cursor is paged (§4.1); a list without one shows its first 512 rows with the notice of §4.1. The notice is always shown when rows are not displayed; a list is never truncated without it |
| Open panels in one workspace | 24 | `err:panel.unsupported_target` is not used; the shell refuses the open with its own message |
| Notifications shown per panel | 3 | Oldest dismissed |

## 10. Native and browser behaviour

- Layout, metrics, keyboard model, command set, empty texts and error lines are identical on native and in the browser (`contracts.md`
  section 13; ADR-1641). The browser never binds a chord it reserves (ADR-0903); shortcuts shown in context menus use the active keymap.
- File access appears in panels only as export and import entries; they go through `PickFile` and
  `OpenExternal` effects (`contracts.md` section 5). The panels themselves never touch a file.
- Pen input: the pen never selects a row by hover; a pen tap is a click (ADR-0905).

## 11. Accessibility

- Each list is a `listbox` role and each tree a `tree` role with `treeitem` rows, following the WAI-ARIA
  tree view pattern (https://www.w3.org/WAI/ARIA/apg/patterns/treeview/): Up and Down move focus,
  Right opens or enters a child, Left closes or moves to the parent, Home and End go to the first and
  last row, Enter performs the default action, Space toggles multi-selection.
- Selected rows expose `selected = true`; expanded parents expose `expanded`; disabled controls expose
  `disabled` with the reason as their description.
- Errors and the loading indicator are announced through a live region with politeness `polite`
  for loading and `assertive` for errors.
- Colour is never the only indicator of state: selected, disabled, error and dirty states each carry
  a text or shape cue in addition to colour (DS sets the colours).
- Browser screen reader support is `Degraded` (ADR-0979; rulings-r1 R7.11) until PLAT pins an egui/eframe version with a
  verified AccessKit web adapter. In that state the browser build reports the `Degraded` row of the PLAT capability
  table, and the accessibility ACs of this file (roles, names, live regions) are verified on native builds only.
- The accessibility tree comes from the egui AccessKit integration (native) and the browser accessibility tree (web); panels supply roles,
  names and states through it and build no tree of their own.

## 12 to 15. Requirements, tests, invariants and decisions

The cross-cutting requirements (REQ-UI-300 to REQ-UI-459), their tests (TEST-UI-300 to TEST-UI-459), the invariants (INV-UI-300 and INV-UI-301) and the decisions of this shared model are in `common-requirements.md`, sections 12 to 15. Those requirements apply to every panel file.
