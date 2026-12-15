# Workspace presets, user workspaces and persistence

Owner: UI. Requirements `REQ-UI-050` to `REQ-UI-055`. Decisions: ADR-0973 (presets are built-in constants; layouts are
preferences, not project content) and ADR-0994 (which replaces ADR-0991 and fixes the preset limits and naming). Tree operations: [docking.md](docking.md).

## 1. Model

### type:WorkspaceLayout

- **Owner:** UI

```rust
/// The value returned by qry:workspace.get. The tree is the reconciled tree (docking.md §3.1).
pub struct WorkspaceLayout {
    pub id: WorkspaceId,
    pub name: String,
    pub origin: WorkspaceOrigin,
    pub tree: DockTree,
    pub modified: bool,              // the live tree differs from the built-in constant or the stored user tree
    pub state: WorkspaceState,       // Default, Customised or Invalid (ADR-1178); derived, never stored
}
```

### type:WorkspaceState

- **Owner:** UI

```rust
/// The state of one workspace's layout (frontend/workspaces/index.md section 10). Derived, never stored (ADR-1178).
pub enum WorkspaceState {
    Default,      // a built-in workspace whose live tree is its constant `preset(id)`
    Customised,   // a saved layout is in effect: a modified built-in, or any user workspace
    Invalid,      // the saved layout of the workspace failed validation at load (see the rules below)
}
```

`state` is a function of the state, never a field of `UiState` or of `Preferences`, so the saved-layout encoding (§5.1, §6.1) and the schema number 1 do not change. For a built-in workspace `modified == (state == Customised)`; for a user workspace `state` is `Customised`, and `modified` is the difference of the live tree from the stored one.

```noema ui.workspace_layout_state
def ui.workspace_layout_state :: app_state -> workspace_id -> workspace_state.
ui.workspace_layout_state(State, W) :=
    ( map.has(builtin_layouts(prefs(ui(State))), W) -> Customised()
    ; ui.is_builtin(W) -> Default()
    ; Customised() ).
```

`ui.is_builtin` is the function of `cmd:workspace.reset_layout` (`commands-queries.md`). `qry:workspace.get` returns `ui.workspace_layout_state(State, W)` in `state`. How each operation sets it:

| Operation | Built-in workspace | User workspace |
|---|---|---|
| start, preference file missing (§5.3 step 2) | `Default` | none exists |
| load of a valid file (§5.3) | `Customised` when the file stores a tree for it under `builtin_layouts`, else `Default` | `Customised` |
| load of an invalid or corrupt file (§5.3 step 4) | `Default`: the defaults replace every saved layout in the same load; the load step reports `Invalid` for the file and no later query can return it | the preset is dropped with the file |
| committed drag, open, close, float, `cmd:workspace.dock_move` | `Customised` when the live tree is not `preset(id)`, else `Default` (a stored tree equal to the constant is dropped, §5.1) | `Customised` |
| `cmd:workspace.reset_layout` | `Default` (the entry of `builtin_layouts` is removed) | refused, `err:workspace.not_builtin`, unchanged |
| `cmd:workspace.activate` | unchanged: the layout of the previous workspace is kept | unchanged |
| `cmd:workspace.save_preset`, `cmd:workspace.import` | the source is unchanged | the new preset is `Customised` |
| a tree that fails validation after load (an import, a drag commit) | refused with `err:workspace.layout_invalid`, unchanged | unchanged |

Built-in workspaces are constants of `eidovra-ui-model`. Their live tree lives in `UiState::layouts` and starts equal to
the constant at application start, or to the stored tree of `Preferences::builtin_layouts` when one is stored (§5.1). A built-in workspace whose live tree differs is `modified` and can be reset (§4).

## 2. The fifteen built-in presets

Each built-in preset is a `DockTree` returned by the constant function `preset(id) -> DockTree`. **This section is the single authority for
the default dock tree of each workspace** (rulings-r1 R10.3). The workspace documents of `frontend/workspaces/` cite `preset(id)`, annotate it
with rectangles and task tools, and never define a second tree. A split holds a `SplitSize` (`FirstFixed`, `SecondFixed` or `Permille`,
docking.md §1), and the presets use fixed sizes only, so that the point sizes of the workspace tables are exact (ADR-0998).

| Id (`WorkspaceId`) | Display name | Task tools (menu rows that open it) |
|---|---|---|
| `pixel_edit` (`ui:ws.pixel_edit`), default | Pixel editing | Tools, Layer, Sprite, Image menus |
| `procedural_synthesis` (`ui:ws.procedural_synthesis`) | Procedural synthesis | Generate menu |
| `asset_variations` (`ui:ws.asset_variations`) | Asset variations | Generate menu, variation rows |
| `geometry_editing` (`ui:ws.geometry_editing`) | Geometry editing | Geometry menu |
| `skeletal_rigging` (`ui:ws.skeletal_rigging`) | Skeletal rigging | Rig menu |
| `animation` (`ui:ws.animation`) | Animation | Animation menu |
| `physics_experimentation` (`ui:ws.physics_experimentation`) | Physics experimentation | Physics menu |
| `material_palette` (`ui:ws.material_palette`) | Material and palette editing | Tools menu, Image menu |
| `scene_composition` (`ui:ws.scene_composition`) | Scene composition | Scene menu |
| `art_direction` (`ui:ws.art_direction`) | Art direction | Tools menu (art direction rows) |
| `export_compilation` (`ui:ws.export_compilation`) | Export and compilation | File menu, Sprite menu (sheet rows) |
| `mcp_activity` (`ui:ws.mcp_activity`) | MCP activity and inspection | Window menu |
| `three_d` (`ui:ws.three_d`) | 3D | 3D menu |
| `material_lighting` (`ui:ws.material_lighting`) | Material and lighting | Layer menu (material channels rows), Sprite menu (lighting rows) |
| `asset_management` (`ui:ws.asset_management`) | Asset management | Window menu (Workspaces), File menu (project operation rows) |

The presets `three_d`, `material_lighting` and `asset_management` were added by WG-6849 (ADR-1509): the trees are those of the UI agents' `mockups/x-index.md` §5 and ledger-WG-6849-uib §1.1 with their panels mapped to registry rows. [arch-workspace-system.md](arch-workspace-system.md) §1 fixes the drawing workspace budget (REQ-UI-2203). The trees of `scene_composition` and `export_compilation` were changed in phase B of WG-6849 (`ui:ws.scene_composition` §2 and `ui:ws.export_compilation` §2 hold their recomputed rectangles); the tree of `mcp_activity` is unchanged because the capability list is a view of `ui:panel.mcp_operations`. The changes to `procedural_synthesis` and `skeletal_rigging` belong to the other UI agent.

### 2.0 The Document group

The **Document group** (DOC) is the tab group of a preset that holds `ui:panel.viewport`. It is the only group that holds
`TabRef::Document` tabs, and `reconcile_documents` (docking.md §3.1) puts every new document tab into it. The group is shell chrome above
the viewport: its tab strip shows the open documents, and its body is the viewport of the active document. `ui:panel.viewport` is the
group's content tab and is not drawn as a strip item (it is not dockable, panel-registry.md §1.1). The DOC group is therefore a group of
every preset tree, never a separate empty leaf, never closed (`cmd:panel.close` and `cmd:workspace.dock_move` refuse the viewport tab with `err:panel.not_dockable`) and never split off from the viewport; with no document open, its strip is
empty and the viewport shows its empty state. The status bar is window chrome (window-and-chrome.md §1), not a panel of a tree.

### 2.0a Notation

- `H[a=260, b=*](A, B)`: horizontal split; `A` is `SplitSize::FirstFixed(260)` points wide and `B` takes the rest.
- `V[a=*, b=240](A, B)`: vertical split; `B` is `SplitSize::SecondFixed(240)` points high and `A` takes the rest.
- `V[a=*, b=fit](A, B)`: vertical split; `B` is `SplitSize::SecondFit`, as high as its active panel's content asks, at most half the split, and `A` takes the rest (`docking.md` section 5.2, ADR-1648).
- `Tabs(active=0)[p1, p2]`: tab group with panel ids in tab order and the zero-based index of the active tab. The group that holds
  `ui:panel.viewport` is the Document group of §2.0 and is written `DOC[ui:panel.viewport, ...]` below.
- Every panel id is a registry row (panel-registry.md §1).

### 2.0b The fifteen trees

```
pixel_edit
H[a=320, b=*](
  V[a=600, b=*]( Tabs(0)[ui:panel.palettes, ui:panel.tilesets], Tabs(0)[ui:panel.brushes] ),
  H[a=*, b=300](
    V[a=*, b=fit]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.timeline] ),
    Tabs(0)[ui:panel.properties, ui:panel.selection_properties] ) )

procedural_synthesis
H[a=300, b=*](
  Tabs(0)[ui:panel.project_explorer, ui:panel.asset_browser],
  H[a=*, b=340](
    V[a=*, b=300]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.generator_graph, ui:panel.generator_source, ui:panel.gen_shader_editor] ),
    V[a=520, b=*]( Tabs(0)[ui:panel.generation_params, ui:panel.properties, ui:panel.gen_bake],
                   Tabs(0)[ui:panel.gen_graph_inspector, ui:panel.performance, ui:panel.jobs, ui:panel.log] ) ) )

asset_variations
H[a=260, b=*](
  Tabs(0)[ui:panel.asset_browser, ui:panel.document_hierarchy],
  H[a=*, b=320](
    V[a=*, b=300]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.variations] ),
    V[a=520, b=*]( Tabs(0)[ui:panel.variation_set, ui:panel.generation_params], Tabs(0)[ui:panel.properties, ui:panel.log] ) ) )

geometry_editing
H[a=280, b=*](
  Tabs(0)[ui:panel.document_hierarchy, ui:panel.asset_browser],
  H[a=*, b=340](
    V[a=*, b=220]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.log] ),
    V[a=420, b=*]( Tabs(0)[ui:panel.transform, ui:panel.properties], Tabs(0)[ui:panel.geometry] ) ) )

skeletal_rigging
H[a=300, b=*](
  V[a=560, b=*]( Tabs(0)[ui:panel.skeleton, ui:panel.document_hierarchy], Tabs(0)[ui:panel.ik_targets, ui:panel.joint_constraints, ui:panel.anim_constraints] ),
  H[a=*, b=340](
    V[a=*, b=180]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.log] ),
    V[a=340, b=*]( Tabs(0)[ui:panel.properties, ui:panel.transform],
                   Tabs(0)[ui:panel.skin_weights, ui:panel.anim_weight_paint, ui:panel.anim_mesh, ui:panel.anim_outfits] ) ) )

animation
H[a=260, b=*](
  Tabs(0)[ui:panel.asset_browser, ui:panel.document_hierarchy],
  H[a=*, b=320](
    V[a=*, b=400]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.timeline, ui:panel.animation_curves, ui:panel.anim_audio, ui:panel.anim_timelapse] ),
    V[a=500, b=*]( Tabs(0)[ui:panel.properties, ui:panel.animation_layers, ui:panel.anim_motion_paths, ui:panel.anim_paint],
                   Tabs(0)[ui:panel.animation_states, ui:panel.log, ui:panel.anim_bake] ) ) )

physics_experimentation
H[a=280, b=*](
  V[a=560, b=*]( Tabs(0)[ui:panel.physics_bodies, ui:panel.document_hierarchy], Tabs(0)[ui:panel.force_fields, ui:panel.asset_browser] ),
  H[a=*, b=340](
    V[a=*, b=240]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.sim_timeline, ui:panel.log] ),
    V[a=480, b=*]( Tabs(0)[ui:panel.physics_params, ui:panel.properties], Tabs(0)[ui:panel.sim_controls, ui:panel.performance] ) ) )

material_palette
H[a=280, b=*](
  V[a=560, b=*]( Tabs(0)[ui:panel.palettes, ui:panel.palette_usage], Tabs(0)[ui:panel.materials, ui:panel.asset_browser] ),
  H[a=*, b=340](
    V[a=*, b=300]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.pattern_editor, ui:panel.log] ),
    V[a=500, b=*]( Tabs(0)[ui:panel.properties, ui:panel.selection_properties], Tabs(0)[ui:panel.palette_remap, ui:panel.revision_history] ) ) )

scene_composition
H[a=300, b=*](
  V[a=460, b=*]( Tabs(0)[ui:panel.scene_hierarchy, ui:panel.document_hierarchy], Tabs(0)[ui:panel.asset_browser, ui:panel.biomes] ),
  H[a=*, b=340](
    V[a=*, b=240]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.scatter_rules, ui:panel.log] ),
    V[a=480, b=*]( Tabs(0)[ui:panel.transform, ui:panel.properties, ui:panel.scene_settings],
                   Tabs(0)[ui:panel.lights, ui:panel.depth_layers, ui:panel.performance] ) ) )

art_direction
H[a=340, b=*](
  V[a=560, b=*]( Tabs(0)[ui:panel.art_direction, ui:panel.projection], Tabs(0)[ui:panel.palettes, ui:panel.ramps] ),
  H[a=*, b=320](
    V[a=*, b=280]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.reference_scenes, ui:panel.art_metrics] ),
    V[a=460, b=*]( Tabs(0)[ui:panel.properties, ui:panel.document_overrides], Tabs(0)[ui:panel.revision_history, ui:panel.log] ) ) )

export_compilation
H[a=300, b=*](
  Tabs(0)[ui:panel.document_hierarchy, ui:panel.asset_browser],
  H[a=*, b=360](
    V[a=*, b=280]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.jobs, ui:panel.performance] ),
    V[a=520, b=*]( Tabs(0)[ui:panel.export_settings], Tabs(0)[ui:panel.log] ) ) )

mcp_activity
H[a=340, b=*](
  V[a=480, b=*]( Tabs(0)[ui:panel.agent_sessions, ui:panel.mcp_operations], Tabs(0)[ui:panel.jobs, ui:panel.log] ),
  H[a=*, b=360](
    V[a=*, b=320]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.agent_changes] ),
    V[a=500, b=*]( Tabs(0)[ui:panel.revision_history, ui:panel.properties], Tabs(0)[ui:panel.agent_permissions, ui:panel.diagnostics] ) ) )

three_d
H[a=300, b=*](
  V[a=460, b=*]( Tabs(0)[ui:panel.scene_hierarchy, ui:panel.asset_browser, ui:panel.gen_model_import], Tabs(0)[ui:panel.materials, ui:panel.gen_modifiers] ),
  H[b=340, a=*](
    V[b=300, a=*]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.gen_directional_sprites, ui:panel.timeline, ui:panel.log] ),
    V[a=480, b=*]( Tabs(0)[ui:panel.properties, ui:panel.transform, ui:panel.gen_camera_presets], Tabs(0)[ui:panel.render_bindings, ui:panel.lights, ui:panel.preview] ) ) )

material_lighting
H[a=300, b=*](
  V[a=460, b=*]( Tabs(0)[ui:panel.gen_material_channels, ui:panel.materials], Tabs(0)[ui:panel.asset_browser, ui:panel.palettes] ),
  H[b=340, a=*](
    V[b=240, a=*]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.gen_lighting, ui:panel.log] ),
    V[a=480, b=*]( Tabs(0)[ui:panel.lights, ui:panel.properties], Tabs(0)[ui:panel.gen_bake, ui:panel.performance, ui:panel.revision_history] ) ) )

asset_management
H[a=380, b=*](
  V[a=640, b=*]( Tabs(0)[ui:panel.asset_browser], Tabs(0)[ui:panel.scene_asset_catalog, ui:panel.scene_external_changes] ),
  H[b=340, a=*](
    V[b=300, a=*]( DOC[ui:panel.viewport], Tabs(0)[ui:panel.dependencies, ui:panel.jobs, ui:panel.log] ),
    V[a=500, b=*]( Tabs(0)[ui:panel.properties, ui:panel.variations], Tabs(0)[ui:panel.scene_revision_compare, ui:panel.revision_history] ) ) )
```


The fifteen trees restated as values (the notation of section 2.0a). A `Tabs(0)[...]` group has its first tab active and is not collapsed; the Document group `DOC[ui:panel.viewport]` holds the viewport tab alone, since no document is open at start (section 5.3 step 5); `FirstFixed(a)` is `H[a=a, b=*]`, `SecondFixed(b)` is `H[a=*, b=b]`, and likewise for `V`. A `PanelId` holds the full text `ui:panel.<name>` and a `WorkspaceId` the full text `ui:ws.<name>` (`types.md`, ADR-1161). **Node numbering (owner decision of 2026-12-11).** `preset(id)` numbers the nodes of a tree 1, 2, 3 ... in pre-order, the node before its first child's subtree and that before its second child's, so `next_node_id` is the node count plus one, `floating` is empty and `closed` is empty (INV-UI-001; ledger WG-6730, row 9). `ui.layouts` is the map of `UiState::layouts` at start (section 1).

```noema ui.preset_helpers
def ui.no_tabs :: array(tab_ref).
ui.no_tabs := array.empty().

def ui.no_floating :: array(floating_window).
ui.no_floating := array.empty().

def ui.add_tab :: array(tab_ref) -> str -> array(tab_ref).
ui.add_tab(Tabs, Name) := array.push(Tabs, Panel(PanelId(Name))).

def ui.group :: u32 -> array(tab_ref) -> dock_node.
ui.group(Id, Tabs) := Tabs(TabGroup(NodeId(Id), Tabs, 0, false)).

def ui.split :: u32 -> axis -> split_size -> dock_node -> dock_node -> dock_node.
ui.split(Id, Direction, Size, First, Second) := Split(SplitNode(NodeId(Id), Direction, Size, First, Second)).

def ui.tree :: dock_node -> u32 -> dock_tree.
ui.tree(Root, NextNodeId) := DockTree(Root, ui.no_floating, NextNodeId, map.empty()).
```

```noema ui.preset.pixel_edit
def ui.preset.pixel_edit :: dock_tree.
ui.preset.pixel_edit :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(320),
        ui.split(2, Vertical(), FirstFixed(600),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.palettes"), "ui:panel.tilesets")),
        ui.group(4, ui.add_tab(ui.no_tabs, "ui:panel.brushes"))),
        ui.split(5, Horizontal(), SecondFixed(300),
        ui.split(6, Vertical(), SecondFit(),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.no_tabs, "ui:panel.timeline"))),
        ui.group(9, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.selection_properties")))), 10).
```

```noema ui.preset.procedural_synthesis
def ui.preset.procedural_synthesis :: dock_tree.
ui.preset.procedural_synthesis :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.group(2, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.project_explorer"), "ui:panel.asset_browser")),
        ui.split(3, Horizontal(), SecondFixed(340),
        ui.split(4, Vertical(), SecondFixed(300),
        ui.group(5, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(6, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.generator_graph"), "ui:panel.generator_source"), "ui:panel.gen_shader_editor"))),
        ui.split(7, Vertical(), FirstFixed(520),
        ui.group(8, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.generation_params"), "ui:panel.properties"), "ui:panel.gen_bake")),
        ui.group(9, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.gen_graph_inspector"), "ui:panel.performance"), "ui:panel.jobs"), "ui:panel.log"))))), 10).
```

```noema ui.preset.asset_variations
def ui.preset.asset_variations :: dock_tree.
ui.preset.asset_variations :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(260),
        ui.group(2, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.asset_browser"), "ui:panel.document_hierarchy")),
        ui.split(3, Horizontal(), SecondFixed(320),
        ui.split(4, Vertical(), SecondFixed(300),
        ui.group(5, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(6, ui.add_tab(ui.no_tabs, "ui:panel.variations"))),
        ui.split(7, Vertical(), FirstFixed(520),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.variation_set"), "ui:panel.generation_params")),
        ui.group(9, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.log"))))), 10).
```

```noema ui.preset.geometry_editing
def ui.preset.geometry_editing :: dock_tree.
ui.preset.geometry_editing :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(280),
        ui.group(2, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.document_hierarchy"), "ui:panel.asset_browser")),
        ui.split(3, Horizontal(), SecondFixed(340),
        ui.split(4, Vertical(), SecondFixed(220),
        ui.group(5, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(6, ui.add_tab(ui.no_tabs, "ui:panel.log"))),
        ui.split(7, Vertical(), FirstFixed(420),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.transform"), "ui:panel.properties")),
        ui.group(9, ui.add_tab(ui.no_tabs, "ui:panel.geometry"))))), 10).
```

```noema ui.preset.skeletal_rigging
def ui.preset.skeletal_rigging :: dock_tree.
ui.preset.skeletal_rigging :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.split(2, Vertical(), FirstFixed(560),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.skeleton"), "ui:panel.document_hierarchy")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.ik_targets"), "ui:panel.joint_constraints"), "ui:panel.anim_constraints"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(180),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.no_tabs, "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(340),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.transform")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.skin_weights"), "ui:panel.anim_weight_paint"), "ui:panel.anim_mesh"), "ui:panel.anim_outfits"))))), 12).
```

```noema ui.preset.animation
def ui.preset.animation :: dock_tree.
ui.preset.animation :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(260),
        ui.group(2, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.asset_browser"), "ui:panel.document_hierarchy")),
        ui.split(3, Horizontal(), SecondFixed(320),
        ui.split(4, Vertical(), SecondFixed(400),
        ui.group(5, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(6, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.timeline"), "ui:panel.animation_curves"), "ui:panel.anim_audio"), "ui:panel.anim_timelapse"))),
        ui.split(7, Vertical(), FirstFixed(500),
        ui.group(8, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.animation_layers"), "ui:panel.anim_motion_paths"), "ui:panel.anim_paint")),
        ui.group(9, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.animation_states"), "ui:panel.log"), "ui:panel.anim_bake"))))), 10).
```

```noema ui.preset.physics_experimentation
def ui.preset.physics_experimentation :: dock_tree.
ui.preset.physics_experimentation :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(280),
        ui.split(2, Vertical(), FirstFixed(560),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.physics_bodies"), "ui:panel.document_hierarchy")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.force_fields"), "ui:panel.asset_browser"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(240),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.sim_timeline"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(480),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.physics_params"), "ui:panel.properties")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.sim_controls"), "ui:panel.performance"))))), 12).
```

```noema ui.preset.material_palette
def ui.preset.material_palette :: dock_tree.
ui.preset.material_palette :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(280),
        ui.split(2, Vertical(), FirstFixed(560),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.palettes"), "ui:panel.palette_usage")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.materials"), "ui:panel.asset_browser"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(300),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.pattern_editor"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(500),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.selection_properties")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.palette_remap"), "ui:panel.revision_history"))))), 12).
```

```noema ui.preset.scene_composition
def ui.preset.scene_composition :: dock_tree.
ui.preset.scene_composition :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.split(2, Vertical(), FirstFixed(460),
        ui.group(3, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_hierarchy"), "ui:panel.scene_tile_layers"), "ui:panel.document_hierarchy")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.asset_browser"), "ui:panel.tilesets"), "ui:panel.biomes"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(240),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.timeline"), "ui:panel.scene_tile_editor"), "ui:panel.scatter_rules"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(420),
        ui.group(10, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.transform"), "ui:panel.properties"), "ui:panel.scene_instance_overrides")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_terrain_rules"), "ui:panel.scene_collision_editor"), "ui:panel.scene_align_snap"), "ui:panel.scene_settings"), "ui:panel.depth_layers"), "ui:panel.lights"))))), 12).
```

```noema ui.preset.art_direction
def ui.preset.art_direction :: dock_tree.
ui.preset.art_direction :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(340),
        ui.split(2, Vertical(), FirstFixed(560),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.art_direction"), "ui:panel.projection")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.palettes"), "ui:panel.ramps"))),
        ui.split(5, Horizontal(), SecondFixed(320),
        ui.split(6, Vertical(), SecondFixed(280),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.reference_scenes"), "ui:panel.art_metrics"))),
        ui.split(9, Vertical(), FirstFixed(460),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.document_overrides")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.revision_history"), "ui:panel.log"))))), 12).
```

```noema ui.preset.export_compilation
def ui.preset.export_compilation :: dock_tree.
ui.preset.export_compilation :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.group(2, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.document_hierarchy"), "ui:panel.asset_browser")),
        ui.split(3, Horizontal(), SecondFixed(360),
        ui.split(4, Vertical(), SecondFixed(280),
        ui.group(5, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(6, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_loss_report"), "ui:panel.jobs"), "ui:panel.performance"))),
        ui.split(7, Vertical(), FirstFixed(520),
        ui.group(8, ui.add_tab(ui.no_tabs, "ui:panel.export_settings")),
        ui.group(9, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_pipelines"), "ui:panel.log"))))), 10).
```

```noema ui.preset.mcp_activity
def ui.preset.mcp_activity :: dock_tree.
ui.preset.mcp_activity :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(340),
        ui.split(2, Vertical(), FirstFixed(480),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.agent_sessions"), "ui:panel.mcp_operations")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.jobs"), "ui:panel.log"))),
        ui.split(5, Horizontal(), SecondFixed(360),
        ui.split(6, Vertical(), SecondFixed(320),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.no_tabs, "ui:panel.agent_changes"))),
        ui.split(9, Vertical(), FirstFixed(500),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.revision_history"), "ui:panel.properties")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.agent_permissions"), "ui:panel.diagnostics"))))), 12).
```

```noema ui.preset.three_d
def ui.preset.three_d :: dock_tree.
ui.preset.three_d :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.split(2, Vertical(), FirstFixed(460),
        ui.group(3, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_hierarchy"), "ui:panel.asset_browser"), "ui:panel.gen_model_import")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.materials"), "ui:panel.gen_modifiers"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(300),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.gen_directional_sprites"), "ui:panel.timeline"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(480),
        ui.group(10, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.transform"), "ui:panel.gen_camera_presets")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.render_bindings"), "ui:panel.lights"), "ui:panel.preview"))))), 12).
```

```noema ui.preset.material_lighting
def ui.preset.material_lighting :: dock_tree.
ui.preset.material_lighting :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(300),
        ui.split(2, Vertical(), FirstFixed(460),
        ui.group(3, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.gen_material_channels"), "ui:panel.materials")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.asset_browser"), "ui:panel.palettes"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(240),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.gen_lighting"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(480),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.lights"), "ui:panel.properties")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.gen_bake"), "ui:panel.performance"), "ui:panel.revision_history"))))), 12).
```

```noema ui.preset.asset_management
def ui.preset.asset_management :: dock_tree.
ui.preset.asset_management :=
    ui.tree(ui.split(1, Horizontal(), FirstFixed(380),
        ui.split(2, Vertical(), FirstFixed(640),
        ui.group(3, ui.add_tab(ui.no_tabs, "ui:panel.asset_browser")),
        ui.group(4, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_asset_catalog"), "ui:panel.scene_external_changes"))),
        ui.split(5, Horizontal(), SecondFixed(340),
        ui.split(6, Vertical(), SecondFixed(300),
        ui.group(7, ui.add_tab(ui.no_tabs, "ui:panel.viewport")),
        ui.group(8, ui.add_tab(ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.dependencies"), "ui:panel.jobs"), "ui:panel.log"))),
        ui.split(9, Vertical(), FirstFixed(500),
        ui.group(10, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.properties"), "ui:panel.variations")),
        ui.group(11, ui.add_tab(ui.add_tab(ui.no_tabs, "ui:panel.scene_revision_compare"), "ui:panel.revision_history"))))), 12).
```

```noema ui.layouts
def ui.with_layout :: map(workspace_id, dock_tree) -> str -> dock_tree -> map(workspace_id, dock_tree).
ui.with_layout(Layouts, Id, Tree) := map.insert(Layouts, WorkspaceId(Id), Tree).

def ui.layouts :: map(workspace_id, dock_tree).
ui.layouts :=
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    ui.with_layout(
    map.empty(),
    "ui:ws.pixel_edit", ui.preset.pixel_edit),
    "ui:ws.procedural_synthesis", ui.preset.procedural_synthesis),
    "ui:ws.asset_variations", ui.preset.asset_variations),
    "ui:ws.geometry_editing", ui.preset.geometry_editing),
    "ui:ws.skeletal_rigging", ui.preset.skeletal_rigging),
    "ui:ws.animation", ui.preset.animation),
    "ui:ws.physics_experimentation", ui.preset.physics_experimentation),
    "ui:ws.material_palette", ui.preset.material_palette),
    "ui:ws.scene_composition", ui.preset.scene_composition),
    "ui:ws.art_direction", ui.preset.art_direction),
    "ui:ws.export_compilation", ui.preset.export_compilation),
    "ui:ws.mcp_activity", ui.preset.mcp_activity),
    "ui:ws.three_d", ui.preset.three_d),
    "ui:ws.material_lighting", ui.preset.material_lighting),
    "ui:ws.asset_management", ui.preset.asset_management).
```

The workspace documents of `frontend/workspaces/` cite these trees and restate the groups of each in prose; this section governs on any difference (rulings-r1 R10.3, DEF-UI-R4-750).
Each tree has exactly one Document group, `DOC[ui:panel.viewport]`, and a panel appears in a tree only by its registry row. The sections of `ui:panel.export_settings` (package and validate)
are controls inside that panel (`ui:control.export_settings.package` and `ui:control.export_settings.validate`, panels/export-settings.md) and are never tabs of a tree, so
`export_compilation` holds `ui:panel.scene_loss_report`, `ui:panel.jobs` and `ui:panel.performance` in its lower centre group and nothing else in the Document group.

Panels that no preset holds are reachable through Window › Panels (panel-registry.md §1.1), for example `ui:panel.recovery` (the Recover Files list, started by the probe of window-and-chrome.md §2.3), `ui:panel.render_bindings`, `ui:panel.terrain` and `ui:panel.frames_cels`.

`preset(art_direction)` places neither `ui:panel.pattern_editor` nor `ui:panel.pattern` (decision of DEF-UI-R7-951): its five non-document groups hold the panels that the art direction work needs at all times,
and `preset(material_palette)` is the workspace whose arrangement holds the pattern editor. When the art direction work edits a pattern, `ui:panel.pattern_editor` and `ui:panel.pattern` are opened by
`cmd:panel.open` with `placement: Float { rect: None }` (workspaces/art-direction.md §4), because a workspace document may not define a second tree (rulings-r1 R10.3) and a preset never
includes a floating window (§2.1). Opening them is a change of the live tree only, and `cmd:workspace.reset_layout` returns the workspace to `preset(art_direction)` without them.

**The geometry of `preset(pixel_edit)` as definitions (WG-6729).** The five tab groups of the tree above are numbered `K` in tree order: 0 the palettes group
(`ui:panel.palettes`, `ui:panel.tilesets`), 1 the brushes group (`ui:panel.brushes`), 2 the Document group (DOC), 3 the timeline group, 4 the
right group (`ui:panel.properties`, `ui:panel.selection_properties`). For a window of `W x H` points the work area is `shell.work_w(W) x shell.work_h(H)` at `(40, 56)`, and the
allocation of `docking.md` section 5.2 (the definitions `dock.*`, `docking-layout.md` section 5.2a) gives, in this order:

1. The root `H[a=320, b=*]` has extent `shell.work_w(W)`, minima `M1 = SIDE_DOCK_MIN_W` (the left dock is a `V` split of two groups: the larger minimum of the two along the other axis, section 5.1) and
   `M2 = 2 * SIDE_DOCK_MIN_W + SPLITTER_W` (the second child is an `H` split of two children: the sum of their minima and `sep`): `left_w` is the first extent, `rest_w` the second.
2. `H[a=*, b=300]` has extent `rest_w`, both minima `SIDE_DOCK_MIN_W`: `right_w` is the second extent, `centre_w` the first.
3. The left dock `V[a=600, b=*]` and the centre `V[a=*, b=fit]` have extent `shell.work_h(H)`, both minima `BOTTOM_DOCK_MIN_H`: `palettes_h` is the first extent of the left dock and
   `brushes_h` the second; `timeline_h` is the second extent of the centre, `dock.second_fit` of the timeline's preferred extent `Fit` (`view.layout_fit`, `panels/animation-timeline.md`
   section 7), and `doc_h` the first. The centre column's rectangles therefore take `Fit`; the side columns' (`side_group_y`, `side_group_h`, `side_frame_y`, `side_frame_h`) do not
   depend on it.

`group_x`, `group_y`, `group_w` and `group_h` are the rectangle of group `K` (a group's left edge follows the extents and `SPLITTER_W` of the groups before it): its cell. `frame_x`, `frame_y`, `frame_w` and `frame_h` are the frame the group is drawn in, the cell less `ds.gutter` on every side on the edge of the work area (`docking-layout.md` section 5.5 step 5, WG-6997); at 1920 x 1080 the palettes group's frame is `44, 60, 316, 596` and the right group's `1620, 60, 296, 992`.
`tab_count` and `tab_title` are the `Tabs(0)[...]` of the tree, the titles being those of the registry (`panel-registry.md` section 1). Every group has the first tab active
(`Tabs(0)`). The definitions allocate the tree uncollapsed, as `workspaces/index.md` section 10 prescribes for a window of width 1280 or more and height 720 or more
(no step applies); the collapse steps are not restated here (ledger of WG-6729).

```noema preset.pixel_edit
def preset.pixel_edit.left_w :: int -> int.
preset.pixel_edit.left_w(W) :=
    dock.first_fixed(shell.work_w(W), 320, shell.side_dock_min_w, 2 * shell.side_dock_min_w + shell.splitter_w).

def preset.pixel_edit.rest_w :: int -> int.
preset.pixel_edit.rest_w(W) := dock.avail(shell.work_w(W)) - preset.pixel_edit.left_w(W).

def preset.pixel_edit.right_w :: int -> int.
preset.pixel_edit.right_w(W) :=
    dock.second_fixed(preset.pixel_edit.rest_w(W), 300, shell.side_dock_min_w, shell.side_dock_min_w).

def preset.pixel_edit.centre_w :: int -> int.
preset.pixel_edit.centre_w(W) := dock.avail(preset.pixel_edit.rest_w(W)) - preset.pixel_edit.right_w(W).

def preset.pixel_edit.palettes_h :: int -> int.
preset.pixel_edit.palettes_h(H) :=
    dock.first_fixed(shell.work_h(H), 600, shell.bottom_dock_min_h, shell.bottom_dock_min_h).

def preset.pixel_edit.brushes_h :: int -> int.
preset.pixel_edit.brushes_h(H) := dock.avail(shell.work_h(H)) - preset.pixel_edit.palettes_h(H).

def preset.pixel_edit.timeline_h :: int -> int -> int.
preset.pixel_edit.timeline_h(H, Fit) :=
    dock.second_fit(shell.work_h(H), Fit, shell.bottom_dock_min_h, shell.bottom_dock_min_h).

def preset.pixel_edit.doc_h :: int -> int -> int.
preset.pixel_edit.doc_h(H, Fit) := dock.avail(shell.work_h(H)) - preset.pixel_edit.timeline_h(H, Fit).

def preset.pixel_edit.centre_x :: int -> int.
preset.pixel_edit.centre_x(W) := shell.work_x + preset.pixel_edit.left_w(W) + shell.splitter_w.

def preset.pixel_edit.group_x :: int -> int -> int.
preset.pixel_edit.group_x(W, K) :=
    ( K < 2 -> shell.work_x
    ; K < 4 -> preset.pixel_edit.centre_x(W)
    ; preset.pixel_edit.centre_x(W) + preset.pixel_edit.centre_w(W) + shell.splitter_w ).

def preset.pixel_edit.side_group_y :: int -> int -> int.
preset.pixel_edit.side_group_y(H, K) :=
    ( K == 1 -> shell.work_y + preset.pixel_edit.palettes_h(H) + shell.splitter_w ; shell.work_y ).

def preset.pixel_edit.group_y :: int -> int -> int -> int.
preset.pixel_edit.group_y(H, Fit, K) :=
    ( K == 3 -> shell.work_y + preset.pixel_edit.doc_h(H, Fit) + shell.splitter_w
    ; K == 2 -> shell.work_y
    ; preset.pixel_edit.side_group_y(H, K) ).

def preset.pixel_edit.group_w :: int -> int -> int.
preset.pixel_edit.group_w(W, K) :=
    ( K < 2 -> preset.pixel_edit.left_w(W)
    ; K < 4 -> preset.pixel_edit.centre_w(W)
    ; preset.pixel_edit.right_w(W) ).

def preset.pixel_edit.side_group_h :: int -> int -> int.
preset.pixel_edit.side_group_h(H, K) :=
    ( K == 0 -> preset.pixel_edit.palettes_h(H)
    ; K == 1 -> preset.pixel_edit.brushes_h(H)
    ; shell.work_h(H) ).

def preset.pixel_edit.group_h :: int -> int -> int -> int.
preset.pixel_edit.group_h(H, Fit, K) :=
    ( K == 2 -> preset.pixel_edit.doc_h(H, Fit)
    ; K == 3 -> preset.pixel_edit.timeline_h(H, Fit)
    ; preset.pixel_edit.side_group_h(H, K) ).

def preset.pixel_edit.frame_x :: int -> int -> int.
preset.pixel_edit.frame_x(W, K) := dock.frame_lo(preset.pixel_edit.group_x(W, K), shell.work_x).

def preset.pixel_edit.side_frame_y :: int -> int -> int.
preset.pixel_edit.side_frame_y(H, K) := dock.frame_lo(preset.pixel_edit.side_group_y(H, K), shell.work_y).

def preset.pixel_edit.frame_y :: int -> int -> int -> int.
preset.pixel_edit.frame_y(H, Fit, K) := dock.frame_lo(preset.pixel_edit.group_y(H, Fit, K), shell.work_y).

def preset.pixel_edit.frame_w :: int -> int -> int.
preset.pixel_edit.frame_w(W, K) :=
    dock.frame_len(preset.pixel_edit.group_x(W, K), preset.pixel_edit.group_w(W, K), shell.work_x, shell.work_x + shell.work_w(W)).

def preset.pixel_edit.side_frame_h :: int -> int -> int.
preset.pixel_edit.side_frame_h(H, K) :=
    dock.frame_len(preset.pixel_edit.side_group_y(H, K), preset.pixel_edit.side_group_h(H, K), shell.work_y, shell.work_y + shell.work_h(H)).

def preset.pixel_edit.frame_h :: int -> int -> int -> int.
preset.pixel_edit.frame_h(H, Fit, K) :=
    dock.frame_len(preset.pixel_edit.group_y(H, Fit, K), preset.pixel_edit.group_h(H, Fit, K), shell.work_y, shell.work_y + shell.work_h(H)).

def preset.pixel_edit.tab_count :: int -> int.
preset.pixel_edit.tab_count(K) := ( K == 1 or K == 2 or K == 3 -> 1 ; 2 ).

def preset.pixel_edit.group_id :: int -> int.
preset.pixel_edit.group_id(K) := ( K == 0 -> 3 ; K == 1 -> 4 ; K == 2 -> 7 ; K == 3 -> 8 ; 9 ).

def preset.pixel_edit.tab_title :: int -> int -> str.
preset.pixel_edit.tab_title(K, J) :=
    ( K == 0 -> ( J == 0 -> "Palettes" ; "Tilesets" )
    ; K == 1 -> "Brushes"
    ; K == 2 -> "Viewport"
    ; K == 3 -> "Timeline"
    ; ( J == 0 -> "Properties" ; "Selection properties" ) ).
```

### 2.0c What the pixel_edit preset holds (DEF-UI-R4-825)

`preset(pixel_edit)` holds `ui:panel.timeline` and does not hold `ui:panel.frames_cels`. The documented surface of cel creation for pixel art is the
menu row `ui:menu.cel.new_cel` (menus-sprite-generate-geometry-rig.md §1), which acts on the layer and frame selected in `ui:panel.timeline`; no other panel
has to be open. `ui:panel.frames_cels` is the table form of the same data for keyboard, screen-reader and exact numeric entry
(panels/frame-cel-management.md) and is opened with `cmd:panel.open` or Window › Panels when a user wants it. The panels document conforms through DEF-UI-R5-661 and
the scenario SCN-04 through DEF-SCN-R5-665.

### 2.1 Rules

- Panels of a preset are each in exactly one group (INV-UI-002).
- Every preset has exactly one Document group (§2.0), which is never closed; closing its last document leaves its strip empty.
- No preset tree has a leaf that holds only document tabs and no viewport.
- Presets never include a floating window.
- A preset's tree equals `preset(id)` after `reconcile_documents` with no open documents.
- The panel ids of a preset are registry rows (panel-registry.md §1), the only written form of a panel id (rulings-r1 R10.4).

### 2.2 Identifier of user presets

| Identifier | Meaning |
|---|---|
| `ui:ws.user` | Namespace of every user preset id, `ui:ws.user.<template>.<slug>`, where `<template>` is one of the fifteen built-in names and `<slug>` is §4's slug. The segment `user` is reserved and is not a built-in name. |

## 3. Switching

- `cmd:workspace.activate` sets `UiState::workspace`. It changes no panel contents and closes no panel. The new layout is the
  live tree of the target (`UiState::layouts[target]`); document tabs are reconciled with the open documents (docking.md §3.1).
- Focus after a switch is the active tab of the first group in tree order of the target (docking.md §9.2 order).
- Switching to the workspace that is already active is a no-op and produces no change in state.

## 4. Customisation and reset

- Any layout change in the live tree of a built-in workspace marks it `modified`, and its `state` is then `Customised` (§1). The modified flag and the state are derived by comparing the live
  tree with `preset(id)`, never stored.
- `cmd:workspace.reset_layout` on a built-in restores its live tree to `preset(id)`. On a user preset it is refused with `err:workspace.not_builtin`.
- Built-in presets are constants: there is no command that saves over one, renames one or deletes one (`err:workspace.builtin_readonly`).
- `cmd:workspace.save_preset` copies the live tree of `from` (default: the active workspace) into a user preset. The preset id is
  `ui:ws.user.<template>.<slug>`, where `<template>` is the built-in workspace that `from` is or derives from, and `<slug>` is derived from
  the name: lowercased, runs of characters outside `[a-z0-9]` replaced by `-`, trimmed of `-`, and at most 40 characters. An empty slug is
  `err:workspace.name_invalid`.
- A name must be 1 to `PRESET_NAME_MAX_SCALARS` (40) Unicode scalar values after trimming, contain no control character and contain at least one
  letter or digit, else `err:workspace.name_invalid`.
- If the derived id exists as a user preset, the save is refused with `err:workspace.name_taken` unless `overwrite` is set. If the derived id is a
  built-in id, the save is refused with `err:workspace.name_taken`; built-in ids are never overwritten.
- At most `PRESETS_PER_WORKSPACE_MAX` (8) user presets per built-in workspace and `PRESETS_TOTAL_MAX` (32) in all. A save that would exceed either
  limit is refused with `err:workspace.limit_reached`, and the details name the full scope (ADR-0994).
- `cmd:workspace.delete_preset` removes a user preset; if it is the active workspace, `ui:ws.pixel_edit` becomes active. Built-ins cannot be deleted
  (`err:workspace.builtin_readonly`).

## 5. Persistence

### 5.1 What is stored

The preference document (`Preferences`, types.md §2) stores: `schema = 1`, `active_workspace`, `user_workspaces` (full trees), and
for each built-in workspace whose live tree is modified, its live tree under `builtin_layouts` (`Preferences::builtin_layouts`,
types.md §2). A built-in workspace whose live tree equals its constant is not stored. Floating rectangles are inside the trees (docking.md §10a).
Nothing else about layouts is stored: the `state` of a workspace (§1) is derived from what is stored and is not written.

### 5.2 When

- The boundary writes the preference document when the layout or preference state changes. Writes are coalesced: at most one write per
  500 ms, and the last state is always written after the last change (trailing write).
- Writes go through the preference store of PLAT (`eidovra-platform-native` file in the user configuration folder; browser: OPFS). The store
  is never read by the core.
- A write failure is a notification `Error` with the message `Could not save the workspace layout.` and the detail of the platform error.

### 5.3 Loading and migration

1. Read and parse the file. Each user preset record is checked against `PRESET_RECORD_MAX_BYTES` (16384 bytes) in its encoded form; an
   oversized record makes the file invalid for step 4.
2. If the file is missing, use the defaults (`ui:ws.pixel_edit`, no user presets).
3. If `schema` is greater than 1, the file is kept as is and the defaults are used for this session; a warning notification
   `Workspace layouts were saved by a newer version and were not loaded.` is posted.
4. If parsing fails or any tree violates INV-UI-001 to INV-UI-008, the file is renamed to `preferences.corrupt-<unix-ms>.json` (not deleted),
   the defaults are used, and an `Error` notification names the renamed file. This is the one behaviour for an invalid saved layout at load (DEF-UI-R11-545): the unit of validity is the preference file, so a single
   invalid tree makes the whole file invalid; the defaults replace every saved layout and preset, not one workspace; the renamed file keeps the old content for recovery; and no `cmd:diag.record` entry, no per-workspace fallback and no fallback to constants other than the defaults of step 2 is made. The `Invalid` workspace state of
   `frontend/workspaces/index.md` section 10 is this step seen from one workspace: it is left in the same load, because the defaults are used. An invalid tree met after load (an import, a drag commit) is refused by its command with `err:workspace.layout_invalid` and changes nothing.
4a. A tree that names a panel id that is not in the registry (panel-registry.md §1) is repaired by the removal rule of workspaces/index.md §9 step 1: the unknown id is removed from
    the tree, its tab group keeps its other tabs, a tab group left empty is removed, and `err:workspace.layout_panel_unknown` is posted once as a `Warning` notification. An id that is not in the registry has no
    registry default placement, so nothing is placed in its stead. The file is not renamed and no tree is replaced for this case; step 5 then runs on the repaired tree. The same rule holds for an imported layout (§6.3).
5. Trees are reconciled with the open documents (none at start) before use, and floating rectangles are clamped (docking.md §10a).

## 6. Import and export

### 6.1 File format

```json
{ "format": "eidovra.layout", "schema": 1, "template": "pixel_edit", "name": "My layout", "tree": { ...DockTree... } }
```

`format` must equal `eidovra.layout`; `schema` must equal 1; `template` must name one of the fifteen built-in workspaces (§2); `name` follows §4;
`tree` must parse as `DockTree` and satisfy the invariants. Unknown fields are errors (ADR-0202).

### 6.2 Export

`cmd:workspace.export {workspace}` serializes the reconciled tree of the workspace (no document tabs, which are removed by the export) and
returns the text of the document; the boundary then issues `Effect::PickFile` with a save request (PLAT `FilePickRequest`). The file name default
is `<name>.eidovra-layout.json`.

### 6.3 Import

`cmd:workspace.import {text}` takes the file's text, which the boundary read through `Effect::PickFile`. Steps: size check
(`err:workspace.layout_too_large`, 16384 bytes), parse (`err:workspace.layout_invalid`), format and schema checks (`err:workspace.layout_version_unsupported`),
template check (`err:workspace.layout_invalid`), invariant check (`err:workspace.tree_limit_exceeded` or `err:workspace.layout_invalid`), name and
id derivation as §4, and a user preset creation with origin `User` (the same record as `cmd:workspace.save_preset`; the stored form keeps no trace of the import). An imported layout is never made active automatically.

## 7. Requirements

### REQ-UI-050 — Fifteen valid built-in presets

- **Statement:** The <!--n:defs:ui:ws.!ui:ws.user-->fifteen presets of §2 exist with the given ids, names and arrangements, each is a valid `DockTree`, and `ui:ws.pixel_edit` is the default.
- **Priority:** must

#### AC-UI-050.1 — Presets valid and complete

- **Criterion:** For each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets, `preset(id)` satisfies INV-UI-001 to INV-UI-008, contains exactly one Document group (the group that holds `ui:panel.viewport`) and no leaf of document tabs alone, names only registry panels, and places each panel in exactly one group, with 0 violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, preset_id, holds(array.all(["INV-UI-001", "INV-UI-002", "INV-UI-003", "INV-UI-004", "INV-UI-005", "INV-UI-006", "INV-UI-007", "INV-UI-008"], N => ui.invariant_holds(ui.preset(K), N)) and ui.document_group_count(ui.preset(K)) == 1 and ui.group_holding_viewport(ui.preset(K)) == ui.document_group(ui.preset(K)) and (\+ ui.has_document_only_leaf(ui.preset(K))) and array.all(ui.panels_of(ui.preset(K)), P => ui.panel_is_registry_row(P) and ui.groups_containing_panel(ui.preset(K), P) == 1))).
evidence := exhaustive.
```

#### AC-UI-050.3 — One Document group, no document-only leaf

- **Criterion:** In each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets, exactly 1 tab group holds `ui:panel.viewport`, no tab group holds document tabs without it, and `preset(id)` after `reconcile_documents` with 3 open documents places all 3 tabs in that group, with 0 violations over the 12 presets.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, preset_id, holds(ui.tab_groups_holding_viewport(ui.preset(K)) == 1 and array.all(ui.tab_groups_of(ui.preset(K)), G => (\+ ui.has_document_tabs(G)) or ui.has_viewport(G)) and ui.document_tabs_in_group(dock.reconcile_documents(ui.preset(K), three_open_documents(), ui.document_group(ui.preset(K))), ui.document_group(ui.preset(K))) == 3)).
evidence := exhaustive.
```

#### AC-UI-050.4 — Trees reproduce the workspace rectangles

- **Criterion:** For each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets, allocating `preset(id)` with the reference metrics of types.md §9.1a (the layout function of docking.md §5.5, which applies the collapse of `frontend/workspaces/index.md` section 10 and then §5.2) in the work areas 1880 x 1000, 1326 x 688 and 984 x 560 yields the rectangles of the table of `frontend/workspaces/<id>.md` for each region, with 0 rectangle differences over the 12 presets, and every panel of a tree is a registry row and no tree holds a sub-element id, with 0 violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, preset_id, holds(ui.allocation_rects(ui.preset(K), 1880, 1000) == ui.table_rects(K, 1880, 1000)) & holds(ui.allocation_rects(ui.preset(K), 1326, 688) == ui.table_rects(K, 1326, 688)) & holds(ui.allocation_rects(ui.preset(K), 984, 560) == ui.table_rects(K, 984, 560)) & holds(ui.panels_all_registry_rows(ui.preset(K))) & holds(ui.no_sub_element_id(ui.preset(K)))).
evidence := exhaustive.
```

#### AC-UI-050.6 — Viewport floor at the window minimum

- **Criterion:** For each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets, `layout(preset(id), window)` of docking.md §5.5 at the windows 1024 x 640, 1366 x 768 and 1920 x 1080 returns `viewport.w >= VIEWPORT_MIN_W` (480) and `viewport.h >= VIEWPORT_MIN_H` (320), and a side or bottom dock is drawn as a rail only where the collapse steps of `frontend/workspaces/index.md` section 10 or step 4 of docking.md §5.5 require it; for 200 generated trees of up to 12 panels at 1024 x 640 the floor holds with 0 violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, preset_id, holds(ui.viewport_w(ui.layout(ui.preset(K), 1024, 640)) >= 480 and ui.viewport_h(ui.layout(ui.preset(K), 1024, 640)) >= 320 and ui.viewport_w(ui.layout(ui.preset(K), 1366, 768)) >= 480 and ui.viewport_h(ui.layout(ui.preset(K), 1366, 768)) >= 320 and ui.viewport_w(ui.layout(ui.preset(K), 1920, 1080)) >= 480 and ui.viewport_h(ui.layout(ui.preset(K), 1920, 1080)) >= 320)) & all(K, preset_id, holds(ui.rails_only_where_required(ui.preset(K)))) & all(T, dock_tree_case, holds(ui.viewport_w(ui.layout(T, 1024, 640)) >= 480 and ui.viewport_h(ui.layout(T, 1024, 640)) >= 320)).
evidence := [exhaustive, exhaustive, sampled(gen.DockTree(12), 200)].
```

#### AC-UI-050.5 — Pixel edit holds the timeline, not the frames table

- **Criterion:** `preset(pixel_edit)` holds `ui:panel.timeline` and does not hold `ui:panel.frames_cels`, and `cmd:cel.create` issued from `ui:menu.cel.new_cel` with a layer and a frame selected in the timeline succeeds with no other panel opened, in 100 % of 20 starts.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [starts(20), preset(ui.preset.pixel_edit)].
do := [start_application(), select_layer(), select_frame(), activate("ui:menu.cel.new_cel")].
expect := [preset_holds_timeline == true, preset_holds_frames_cels == false, cel_create_succeeds == true, other_panels_opened == 0, share_of_starts_passing == 100].
```

#### AC-UI-050.2 — Default workspace

- **Criterion:** A fresh preference document yields `active_workspace == ui:ws.pixel_edit` and the layout of `ui:ws.pixel_edit` in 100 % of 20 starts.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.active_workspace(ui.fresh_preferences_start()) == WorkspaceId("ui:ws.pixel_edit") and ui.layout_of_active(ui.fresh_preferences_start()) == ui.preset.pixel_edit).
evidence := concrete.
```

### REQ-UI-051 — Switching changes only the layout

- **Statement:** `cmd:workspace.activate` changes the active workspace and document-tab reconciliation, and closes no panel.
- **Priority:** must

#### AC-UI-051.1 — No panel closed by switch

- **Criterion:** For 200 random switch sequences over the 13 workspaces with random open panels, the set of open panels is unchanged by every switch, with 0 exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, workspace_switch_case, holds(array.all(ui.switch_steps(Q), T => ui.open_panels(ui.after_step(T)) == ui.open_panels(ui.before_step(T))))).
evidence := sampled(gen.WorkspaceSwitchCase(13), 200).
```

### REQ-UI-052 — Layout persistence round trip

- **Statement:** A preference document written by the shell reads back to an equal `Preferences` value, and writes are coalesced as §5.2 states.
- **Priority:** must

#### AC-UI-052.1 — Round trip

- **Criterion:** For 500 random preference states, `read(write(p)) == p` after rounding `FloatRect` values as docking.md §11 states, with 0 differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, preference_state)].
forward := [write_preferences(preference_state)].
backward := [read_preferences(forward)].
expect := [backward == rounded_float_rects(given), differences == 0].
samples := 500.
```

#### AC-UI-052.2 — Coalesced writes

- **Criterion:** 1000 layout changes within 1 second produce at most 3 writes, and the last write holds the final state, in 100 % of 50 timed replays.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [layout_changes(1000), within_ms(1000), timed_replays(50)].
do := [replay_timed_layout_changes()].
expect := [writes_per_replay =< 3, last_write_holds_final_state == true, share_of_replays_passing == 100].
```

### REQ-UI-053 — Built-in layouts are reset from constants

- **Statement:** A built-in workspace can be reset to its constant preset; a user workspace cannot be reset; built-ins cannot be deleted or overwritten.
- **Priority:** must

#### AC-UI-053.1 — Reset restores constant

- **Criterion:** After 100 random edits to each built-in workspace, `cmd:workspace.reset_layout` yields a tree equal to `preset(id)`, with 0 differences; reset on a user id returns `err:workspace.not_builtin` in 100 % of attempts.
- **Verification:** property
- **Class:** exact
- **Formal:** ? "After 100 random edits to each built-in workspace" does not say how many edit sequences are drawn per built-in workspace (one sequence of 100 edits, or a sample of N sequences), nor the generator of the edits. "reset on a user id ... in 100 % of attempts" does not say how many attempts or which user ids. The statement needs the case count for the edit sequences and the domain of the user ids.

### REQ-UI-054 — Corrupt and newer files never crash the start

- **Statement:** A missing, unparseable, newer-schema or invariant-violating preference file leads to the defaults with the notification of §5.3, and no file is deleted. A preset record with an unknown panel id is repaired per §5.3 step 4a and is not rejected.
- **Priority:** must

#### AC-UI-054.1 — Fallback matrix

- **Criterion:** For the 5 file states of §5.3 (missing, corrupt JSON, schema 2, invariant violation, oversized), the session starts with the defaults for every workspace (also those whose own tree was valid) in 100 % of cases, the expected notification is posted once, no `cmd:diag.record` is issued, and the file count in the configuration folder is unchanged except for one rename to `preferences.corrupt-<unix-ms>.json` in the corrupt-JSON, invariant-violation and oversized cases. An unknown panel id is not one of the 5 states: it is repaired per step 4a with `err:workspace.layout_panel_unknown` as one `Warning` and the file is not renamed in 100 % of 20 generated files.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [file_states([missing, corrupt_json, schema_2, invariant_violation, oversized]), generated_files(unknown_panel_id, 20)].
do := [start_session_for_each_file_state(), start_session_for_each_generated_file()].
expect := [starts_with_defaults_for_every_workspace == true, expected_notification_posted_once == true, cmd_diag_record_issued == 0, file_count_changed_only_by_one_rename_in(corrupt_json, invariant_violation, oversized) == true, renamed_to_preferences_corrupt_unix_ms_json == true, unknown_panel_id_repaired_with_warning == Err("workspace.layout_panel_unknown"), unknown_panel_files_renamed == 0, share_of_generated_files == 100].
```

### REQ-UI-055 — Layout import and export are strict

- **Statement:** Imports are size-limited and strictly parsed, and an imported layout never becomes active by itself.
- **Priority:** must

#### AC-UI-055.1 — Strict import

- **Criterion:** For 300 malformed layout files (unknown fields, wrong format string, schema other than 1, duplicate panel ids, depth over 24), import returns the error of §6.3 for each and changes no state; 0 accepted.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(F, malformed_layout_file, holds(cmd:workspace.import(ui.state_before(F), F) == Err(ui.section_6_3_error(F))) & holds(ui.state_after_import(F) == ui.state_before(F))).
evidence := sampled(gen.MalformedLayoutFile, 300).
```
