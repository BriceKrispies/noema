# Docking

Owner: UI. Requirements `REQ-UI-030` to `REQ-UI-039`. Library: egui_dock 0.23.0 behind the UI-owned tree (ADR-0901).
Gesture commit rule: ADR-0956. Layout persistence: [workspaces-presets.md](workspaces-presets.md).

Platform: identical on native and browser. Pointer and touch use the same drop rules; a pen uses the pointer path.

## 1. Model

### type:DockTree

- **Owner:** UI

```rust
/// One workspace's layout. The only persisted representation of a layout (ADR-0901).
pub struct DockTree {
    pub root: DockNode,                          // DockNode::Empty only when the workspace has no panels
    pub floating: Vec<FloatingWindow>,           // back to front; len <= DOCK_MAX_FLOATING
    pub next_node_id: u32,                       // next unused NodeId; never decreases (INV-UI-001)
    pub closed: OrdMap<PanelId, ClosedSlot>,     // remembered locations of closed panels, for restore
}
```

### type:DockNode

- **Owner:** UI

```rust
pub enum DockNode {
    Empty,
    Split(SplitNode),
    Tabs(TabGroup),
}

pub struct SplitNode {
    pub id: NodeId,
    pub axis: Axis,
    pub size: SplitSize,              // how the two children share the extent (ADR-0998, INV-UI-006)
    pub first: Box<DockNode>,
    pub second: Box<DockNode>,
}

/// ADR-0998 names two child sizes: `Fixed` for the child whose size is written, and `Remainder` for the other child, which takes
/// the space left after that child and the splitter. This type writes which child is fixed, so no separate `Remainder` value is needed.
pub enum SplitSize {
    FirstFixed(u16),                  // the first child is this many points (120..=4096); the second child is the Remainder
    SecondFixed(u16),                 // the second child is this many points (120..=4096); the first child is the Remainder
    SecondFit,                        // the second child is as high (or wide) as its content asks, up to half the split (§5.2, ADR-1648)
    Permille(u16),                    // a ratio set by a user drag, 50..=950 (INV-UI-006); rounded to whole points by §5.2
}

pub struct TabGroup {
    pub id: NodeId,
    pub tabs: Vec<TabRef>,            // non-empty; 1..=DOCK_MAX_TABS_PER_GROUP entries
    pub active: u32,                  // index into tabs, < tabs.len()
    pub collapsed: bool,
}
```

### type:NodeId

- **Owner:** UI

```rust
pub struct NodeId(pub u32);           // unique within one DockTree; 0 is invalid
```

### type:Axis

- **Owner:** UI

```rust
pub enum Axis {
    Horizontal,                       // children side by side; split line vertical; first is left
    Vertical,                         // children stacked; split line horizontal; first is top
}
```

### type:TabRef

- **Owner:** UI

```rust
pub enum TabRef {
    Panel(PanelId),
    Document(Id<Document>),           // the document tab; present iff the document is open (reconcile, §3)
}
```

### type:FloatingWindow

- **Owner:** UI

```rust
pub struct FloatingWindow {
    pub id: NodeId,
    pub group: TabGroup,              // a Tabs node; its collapsed flag is always false
    pub rect: FloatRect,              // workspace-relative, logical points
}

pub struct FloatRect { pub x: f32, pub y: f32, pub w: f32, pub h: f32 }
```

`FloatRect` values are stored as points with the constraints of §7.1. Floating windows keep vector position; their
order in `DockTree::floating` is the z order, last is on top.

### type:ClosedSlot

- **Owner:** UI

```rust
pub struct ClosedSlot {
    pub path: Vec<DockSide>,              // from the root: the child taken at each split (Left/Top = first, Right/Bottom = second)
    pub floating: Option<FloatRect>,  // set when the panel was floating when closed
}
```

### type:DockSide

- **Owner:** UI

```rust
pub enum DockSide { Left, Right, Top, Bottom }
```

### type:DropTarget

- **Owner:** UI

```rust
pub enum DropTarget {
    Center { group: NodeId },                   // add as the last tab and make it active
    TabIndex { group: NodeId, index: u32 },     // insert at index (0..=tabs.len())
    Edge { group: NodeId, side: DockSide },         // split the group; the moved tab forms a new group on that side
    Floating { rect: FloatRect },               // a new floating window at rect
    Root { side: DockSide },                        // split the whole root, used for an empty or edge-of-workspace drop
}
```

### 1.1 Schema evolution

The node kinds (`DockNode`, `DropTarget`, `PanelPlacement`) and the fields of `DockTree` are closed in schema version 1. Adding a
node kind, a field or a variant changes `LAYOUT_SCHEMA_VERSION` (types.md §9) and needs a migration step in
workspaces-presets.md §5.3. A stored file whose schema is newer is not loaded (§5.3 step 3). A version-1 file whose tree does not
deserialize into these types is handled by §5.3 step 4. The tree has no other node map: `floating`, `closed` and the `TabGroup`s are
the only places node or panel state is kept.

## 2. Invariants

| ID | Statement |
|---|---|
| INV-UI-001 | Every `NodeId` in a tree (root, floating windows and their groups) is unique and non-zero, and `next_node_id` is greater than every one. |
| INV-UI-002 | A `TabRef` appears in at most one tab group of the tree, across the root and all floating windows. |
| INV-UI-006 | A split's `size` is `FirstFixed(p)` or `SecondFixed(p)` with `p` in `120..=4096`, `SecondFit`, or `Permille(p)` with `p` in `50..=950`; both children are non-`Empty`. |
| INV-UI-007 | A tab group has at least one tab and `active < tabs.len()`. `DockNode::Empty` appears only as the entire root. |
| INV-UI-008 | Depth of the root is at most `DOCK_MAX_DEPTH`; node count (root, floating windows and groups) is at most `DOCK_MAX_NODES`. |

Every operation in §4 returns a tree that satisfies these invariants or returns an error and leaves the input
unchanged. A `Tabs` node with `collapsed = true` may not be the only child of a split whose other child is also
collapsed in the same axis (the split must have one expanded side).

## 3. Reconciliation with open documents

### 3.1 Function

```rust
/// Pure. Returns the tree whose document tabs equal the open documents, in the order of `open`.
pub fn reconcile_documents(tree: &DockTree, open: &[Id<Document>], active_group: NodeId) -> DockTree;
```

Algorithm:
1. Collect every `TabRef::Document` in the tree in tree order (root first, then floating windows in `floating` order).
2. Remove each collected document tab whose id is not in `open`. If a group becomes empty, remove the group under §4.4.
3. For each id in `open` that is not yet a tab, insert `TabRef::Document(id)` as the last tab of `active_group`
   (or of the Document group, the tab group that holds `ui:panel.viewport` (workspaces-presets.md §2.0), if `active_group` is not present). Make that new tab active.
4. Keep the relative order of document tabs that were already present. Order of new tabs follows `open`.
5. Return the result; if nothing changed, return the input unchanged (structural equality).

The function is applied in the view-model derivation and when a layout is written, so the displayed and stored trees
agree with the open documents without a second writer (ADR-0956, view-models.md §2).

## 4. Operations

Each operation is a pure function on `DockTree`. The command wrappers are in [commands-queries.md](commands-queries.md).
A failed operation returns the error and the tree is unchanged. Every operation finishes with `check_invariants`,
which returns `err:workspace.tree_limit_exceeded` for INV-UI-008 and `err:workspace.invalid_target` for any other
broken invariant (an internal error that tests must prevent).

### 4.1 Locate

```rust
pub fn locate(tree: &DockTree, tab: &TabRef) -> Option<Location>;
pub enum Location { Root { group: NodeId }, Floating { window: NodeId, group: NodeId }, }
```

Walks the root then `floating`. Returns the group containing the tab, or None.

### 4.2 dock_move (cmd:workspace.dock_move)

Inputs: `tree`, `tab: TabRef`, `target: DropTarget`. Output: `DockTree`.

0. `tab` is `TabRef::Panel(ui:panel.viewport)` → `err:panel.not_dockable`, tree unchanged.
1. `src = locate(tree, tab)`; None → `err:panel.not_open` for a `Panel`, `err:workspace.node_not_found` for a document.
2. Validate the target against the input tree: the named group exists (`Center`, `TabIndex`, `Edge`); `index <= tabs.len()`;
   `Floating.rect` satisfies §7.1 (after clamping, which is applied, not an error); `Root` requires the root to be non-`Empty`
   or the root's side to be valid for an empty root (an empty root is replaced by the group). Failure → `err:workspace.invalid_target`.
3. Special cases, decided on the input tree:
   - `Center` or `TabIndex` into the same group the tab is already in: a reorder. Remove and insert at the target index,
     adjusting for the removal (if the source index is less than the target index, subtract one). If the index is unchanged, return the input.
   - `Edge { group: g, side }` where `g == src.group` and the source group has exactly one tab: `err:workspace.invalid_target`
     (the group would disappear under the drop).
   - `Center` into the source group when it is the only tab: returns the input unchanged (no-op).
4. Remove the tab from `src` (§4.4) and record `ClosedSlot`-less removal: a move does not record a closed slot.
5. Insert according to `target`:
   - `Center { group }`: push the tab, set `active` to its index.
   - `TabIndex { group, index }`: insert at `index`, set `active` to `index`.
   - `Edge { group, side }`: replace the group node `g` by a new split. The new split has axis `Horizontal` for `Left`/`Right`
     and `Vertical` for `Top`/`Bottom`; its `size` is `Permille(500)`; the new tab group (with the moved tab) is `first` for `Left`/`Top`
     and `second` for `Right`/`Bottom`; `g` takes the other position. New node ids come from `next_node_id`, incremented per node.
   - `Floating { rect }`: a new `FloatingWindow` with a new group containing the tab, `rect` clamped (§7.1), appended to `floating`.
   - `Root { side }`: the root becomes a split of the old root and a new group with the tab, placed per `side`, `size` `Permille(500)`.
     If the root was `Empty`, the root becomes that new group.
6. Set the target group as the focused group (`FocusRegion::Panel` of its active panel, or `Document`).
7. `check_invariants`; return.

Errors: `err:panel.not_dockable`, `err:workspace.invalid_target`, `err:workspace.node_not_found`, `err:panel.not_open`, `err:workspace.tree_limit_exceeded`.

### 4.3 resize_split (cmd:workspace.resize_split)

Input: `split: NodeId`, `permille: u16`. Output: tree with that split's `size` set to `Permille(clamped value)`.

- Node not found → `err:workspace.node_not_found`; node not a split → `err:workspace.not_split`.
- `permille` outside `50..=950` → `err:workspace.ratio_out_of_range`. (The gesture boundary computes a value already inside the range after the
  minimum-size clamp of §5.2, so this error is returned only to direct callers.)

### 4.4 Remove a tab, and collapse empty groups

Remove tab `t` from group `g` of the tree:
1. Delete `t` from `g.tabs`; if `g.active >= len`, set `active = len - 1`; if `g.active > index of t`, decrement it.
2. If `g.tabs` is now empty:
   - If `g` is the only node of a floating window: remove that floating window.
   - If `g` is a child of a split `s`: replace `s` by the other child of `s`. The surviving child keeps its own node ids and tree.
   - If `g` is the root: the root becomes `DockNode::Empty`.
3. Floating window groups: if a floating window's group is empty it is removed (floating windows never contain an empty group).

Sibling promotion discards the removed parent split's `size`; the surviving child keeps its own tree and its own sizes.

### 4.5 close_panel (cmd:panel.close)

0. `p` is `ui:panel.viewport` → `err:panel.not_dockable`, tree unchanged (the Document group is never closed, workspaces-presets.md §2.0).
1. `locate(tree, Panel(p))`; None → `err:panel.not_open`.
2. Record `closed[p] = ClosedSlot { path, floating }` where `path` is the sequence of sides from the root to the group
   (for a root group: empty), `floating` is `Some(rect)` for a floating window (its rect), `None` otherwise.
3. Remove the tab per §4.4. Focus moves per §9.
4. `closed` keeps at most 64 entries; the oldest entry (by insertion order) is dropped when full.

### 4.6 open_panel (cmd:panel.open)

Inputs: `panel: PanelId`, `placement: PanelPlacement`.

```rust
pub enum PanelPlacement {
    Restore,                          // closed[p].path or floating rect, else the registry default
    Tab { group: NodeId },            // append as the last tab, active
    Edge { group: NodeId, side: DockSide },
    Float { rect: Option<FloatRect> },// rect None: centred floating window of `ShellMetrics::float_default_w` x `float_default_h` points (280 x 320, types.md section 9.1)
}
```

1. If the panel is already open (located): focus its tab, make it active, return `Ok` with no change in layout (idempotent).
2. `Restore`: follow `closed[p]`. If `floating` is `Some(r)`, float at `r` (clamped by §7.1). Otherwise walk `path` from the root:
   at each step, if the current node is a split, take the child per the side (a side that does not match the split's axis
   means: stop here); if the walk reaches a `Tabs` node, insert as a tab of that group. If the walk stops earlier at a split,
   insert as an `Edge` drop of the nearest group under that split on the first side. If no `closed` slot exists, use the
   registry's default placement for the panel (panel-registry.md §1, column `default`).
3. `Tab`/`Edge` use `dock_move` with the target; `Float` uses `Floating`.
4. The panel becomes focused (§9.2).

Errors: `err:panel.unknown` (not in the registry), `err:workspace.node_not_found`, `err:workspace.invalid_target`.

### 4.7 select_tab (cmd:workspace.select_tab)

`group`, `index` → `active = index`. Errors: `err:workspace.node_not_found`, `err:workspace.not_tab_group`, `err:workspace.index_out_of_range`.

### 4.9 group_move (cmd:workspace.group_move)

Inputs: `tree`, `group: NodeId`, `target: DropTarget`. Output: `DockTree`. This is the single commit of a whole-group drag (ADR-0956).

1. The node `group` must be a `Tabs` node in the root or in a floating window; otherwise `err:workspace.node_not_found`. A `Tabs` node
   with zero tabs cannot exist (INV-UI-007).
2. Validate `target` exactly as §4.2 step 2, with `group` in place of the moved tab.
3. Special cases: `Center` or `TabIndex` into `group` itself is a no-op and returns the input. `Edge { group: g }` with `g == group`
   is `err:workspace.invalid_target`.
4. Remove every tab of `group` under §4.4 (the group node is removed with its last tab). The tabs keep their order and the group keeps its
   `active` index, clamped to the new length.
5. Insert the moved group as one new `TabGroup` node (id from `next_node_id`) per §4.2 step 5. For `Center` and `TabIndex` the tabs of the moved
   group are appended or inserted as a block, in their order, and `active` is the moved group's active tab.
6. Set the focused group (§9.1) to the moved group's active tab; `check_invariants`; return.

Errors: `err:workspace.invalid_target`, `err:workspace.node_not_found`, `err:workspace.tree_limit_exceeded`.

### 4.8 set_collapsed (cmd:panel.set_collapsed)

Locate the group of the panel; set `collapsed`. A floating group cannot be collapsed (error `err:workspace.invalid_target`).
Collapsing the last expanded child of a split is refused with `err:workspace.invalid_target` only when the sibling is also collapsed in the
same axis.

## 5. Split geometry

### 5.1 Extent and minimum

Let the split have axis `a` and extent `L` (points along `a`, the allocated size of the split node). Define
`sep = SPLITTER_W` (5 points, the gap the splitter occupies between its children, ADR-0992) and `avail = max(0, L - sep)`.
The pointer hit zone of §8.2 is wider than the gap (`ShellMetrics::splitter_hit`, 8 points) and does not change any extent.

`min_extent(node, a)`:
- `Tabs` group: if `collapsed` and the group's extent is along `a`, then `COLLAPSED_STRIP_H` for `Vertical`, `COLLAPSED_STRIP_W` for `Horizontal`; otherwise `SIDE_DOCK_MIN_W` for `Horizontal` and `BOTTOM_DOCK_MIN_H` for `Vertical`.
- `Empty`: 0.
- `Split` with the same axis `a`: `min_extent(first, a) + min_extent(second, a) + sep`.
- `Split` with the other axis: `max(min_extent(first, a), min_extent(second, a))`.

### 5.2 Allocation

Given `m1 = min_extent(first, a)` and `m2 = min_extent(second, a)`:

```
FirstFixed(p):   first  = clamp(p, m1, avail - m2)   if avail >= m1 + m2, else min(m1, avail)
                 second = avail - first
SecondFixed(p):  second = clamp(p, m2, avail - m1)  if avail >= m1 + m2, else min(m2, avail)
                 first  = avail - second
Permille(p):     first  = floor(avail * p / 1000), then allocated as FirstFixed(first)
SecondFit:       allocated as SecondFixed(min(fit, avail / 2)), fit = the preferred extent of the second child's active panel
```

**Fitted groups (ADR-1648).** A `SecondFit` child is sized to its content, not to a number: its active panel declares a
*preferred extent*, the extent at which its content (its toolbar, its fixed rows and one spare row) shows without empty space, and the
allocation gives the child that extent, at least `m2` and at most half of `avail`, so the other child (the Document group) is never
smaller than it. The preferred extent is recomputed every frame from the state, so the group grows as its content grows (a timeline
row per layer) until it reaches the cap. A splitter drag replaces `SecondFit` by the dragged `Permille` (§5.3), as for every other
size, so a fitted group can always be resized by hand; `cmd:workspace.reset_layout` restores `SecondFit`. A panel that declares no
preferred extent is allocated as `SecondFixed(BOTTOM_DOCK_DEFAULT_H)` (`design-system/tokens.md` section 4.1).

Fixed sizes are whole points already, so the workspace tables of ADR-0998 are reproduced exactly at every window size whose
`avail` leaves the minimum extents satisfied. For `Permille`, all arithmetic is in `f32` logical points rounded down to whole points
(`floor`) before the split is drawn. For every `L >= SPLITTER_W` `first + second + SPLITTER_W` equals `L` exactly (below it `avail` is 0 and both extents are 0). When `avail < m1 + m2` the minimum
extent of the split cannot be met; the child that is clamped takes its minimum (or the available space) and the other takes the rest,
which can be below its minimum (the extent is too small). The boundary cases are in the allocation corpus of AC-UI-032.1.

### 5.2a The boundary clamp

The one clamp of every splitter (dock tree and panel body) is in [docking-layout.md](docking-layout.md) §5.2a, a continuation of this file with its section numbers unchanged.

### 5.3 Drag resize

While a splitter gesture is active, the boundary computes `first_px` from the pointer, clamps by §5.2 and sets
`permille = round(first * 1000 / avail)` clamped to `50..=950`. The commit command is `cmd:workspace.resize_split`
with that value, and the committed split becomes `Permille`. The preview is `allocate` with the gesture's permille, so preview and result are equal.

Resizing the window does not change any stored size; the allocation recomputes every frame. A `FirstFixed` or `SecondFixed` split keeps
its fixed size on window resize, and only the remainder child changes.

### 5.4 Window below the workspace minimum

The rule is the one of ADR-0999 and `index.md` §14; this section does not restate a different one.

- Native windows: the host sets its minimum inner size to `MIN_WORKSPACE_W × MIN_WORKSPACE_H` (the DS tokens `window_min_w` × `window_min_h`, 1024 × 640 points, types.md section 9.2; PLAT sets it), so the
  workspace never has less than that size.
- Browser: the canvas keeps the workspace's size and the page scrolls when the browser window is smaller. No message is shown and
  every panel stays interactive.

The allocation of §5.2 applies to the workspace at its actual size, which is never below the minimum, so the tree is never drawn with
negative sizes. The viewport floor of `VIEWPORT_MIN_W` x `VIEWPORT_MIN_H` is not a property of §5.2 alone: it is enforced by the layout function of §5.5, which the runtime
calls at each window size (DEF-UI-R11-541).

### 5.5 The layout function and the viewport floor

The layout function, its four steps and the viewport floor are in [docking-layout.md](docking-layout.md) §5.5.

## 6. Tab groups

- A tab strip is `ShellMetrics::tab_strip_h` high. Tab width is the label width plus 2 × 8 points padding, at least 72 points, at most 200 points;
  labels longer than the width are truncated with an ellipsis and the full title appears in the tooltip.
- Tabs of a group that do not fit the strip are reached through two scroll buttons (`‹`, `›`, 20 points wide each) and an overflow list
  (a `▾` button at the right edge listing every tab; activating an entry selects it).
- Click selects the tab; middle click closes it (panels: `cmd:panel.close`; documents: the document close flow of
  [documents-and-fullscreen.md](documents-and-fullscreen.md) §3). A close button `×` appears on the active tab and on hover.
- Dragging a tab in its own strip issues `dock_move` with `TabIndex` on release.
- Keyboard (DEF-UI-R11-543; one rule for every tab strip, the one of `components/structure.md` section 4): with the group focused, `ArrowLeft` and `ArrowRight` move the roving tab focus to the previous and next tab (no wrap: at the first or last tab the focus stays), and `Home` and `End` move it to the first and last tab. Moving the roving focus does not activate a tab and changes no `TabGroup::active`; the roving index is presentation state (`UiTransient.tab_focus`, view-models.md section 6) that starts at the active tab when the group takes focus. `Enter` or `Space` on the focused tab activates it with one `cmd:workspace.select_tab { group, index }` (a document tab follows the ordered list of documents-and-fullscreen.md section 1). `Ctrl+Tab` and `Ctrl+Shift+Tab` activate the next and previous tab directly, each as one `cmd:workspace.select_tab`. `Delete` closes the focused tab if it is a panel (`cmd:panel.close`; documents are not closed by `Delete`).

## 7. Floating panels

- A floating window has a title bar of `ShellMetrics::float_title_h` points showing the active tab's title, and a tab strip when it holds more than one tab.
- Move: drag the title bar. Resize: drag any of the 8 edges or corners, hit zone 6 points inside the border. Minimum `ShellMetrics::float_min_w × float_min_h`.
- Clamp (§7.1) applies after every move and resize.
- Click or drag on a floating window brings it to the top of `floating` (z order). Only one window is focused at a time, and it is the top window.
- Dock back: drag its tab or title into any drop target; the title drag shows the drop targets of §8.4 for the whole group.
- Floating windows draw above the dock root and below modal dialogs and the palette.

### 7.1 Clamping

A floating rect is valid when: `w >= ShellMetrics::float_min_w`, `h >= ShellMetrics::float_min_h`, its title bar (the top `ShellMetrics::float_title_h` points) lies fully inside
the workspace, at least `ShellLimits::FLOAT_VISIBLE_MIN_W` (48) points of its width lies inside the workspace horizontally, and at least `ShellLimits::FLOAT_VISIBLE_MIN_H` (24) points of its height lies inside the workspace vertically. `clamp_rect(rect, workspace)` first
clamps `w` and `h` to their minimum and to the workspace size, then moves `x` and `y` so that these conditions hold. It is total and pure.

## 8. Drag state machine

### 8.1 States

The state is a `PanelGesture` (view-models.md §6) held in `UiState.interaction` as `InteractionState::Panel` (rulings-r1 R11.1, ADR-0070), never in the boundary.

```
Idle --press on tab or title or splitter--> Pressed
Pressed --release before movement--> Idle (a click: select tab, focus, or start splitter gesture that yields no change)
Pressed --pointer moved >= REORDER_DRAG_START_PT (4 points, components/index.md section 6.2)--> Dragging(kind)
Dragging(Tab|Panel) --pointer over a target--> Targeting(target)
Targeting --pointer leaves all targets--> Dragging(kind) with no target
Targeting|Dragging --release over target--> Idle, emit cmd:workspace.dock_move(target)
Targeting|Dragging --release with no target inside workspace--> Idle, emit cmd:workspace.dock_move(Floating(rect at pointer, size `ShellMetrics::float_default_w` x `float_default_h` (280 x 320), clamped by §7.1))
Targeting|Dragging --release outside workspace--> Idle, emit cmd:workspace.dock_move(Floating(clamped rect))
Dragging(Group) --release over any target or outside the workspace--> Idle, emit cmd:workspace.group_move(group, target)
  (a group drag is the title drag of a whole tab group; its target is computed by §8.4 for the group rect; release outside the
  workspace gives Floating(clamped rect) as above)
Any drag state --Escape or pointer capture lost--> Idle (no command)
Pressed --press on splitter--> Splitter(node) ; Splitter --release--> Idle, emit cmd:workspace.resize_split(permille) only if the permille changed
```

### 8.2 Splitter gesture

Press inside a splitter's hit zone starts `Splitter(node)`. The hit zone is `ShellMetrics::splitter_hit` (8) points wide and centred on the
`SPLITTER_W` gap of §5.2: a pointer at `x` hits when `gap_start - 0.5 <= x < gap_end + 0.5`. The gesture is active while the pointer is held;
the first `REORDER_DRAG_START_PT` (4 points) of movement do not change the ratio, so a click does not move the splitter. The preview uses §5.3.

### 8.4 Drop target computation (pure)

Input: pointer `(px, py)` in workspace coordinates, the allocated rects of all groups (root and floating), and the source tab.

1. Floating windows in reverse z order (top first): if the pointer is inside a floating window's tab strip, the target is
   `TabIndex` of that group at the index given by §8.5; if inside its body, `Center` of that group.
2. Root groups: if the pointer lies within a group's tab strip (its top `ShellMetrics::tab_strip_h` points), target `TabIndex` at §8.5's index.
3. Otherwise, inside a group rect `R = (x, y, w, h)`: compute edge zone width `z_x = clamp(w * DROP_EDGE_FRACTION_PERMILLE / 1000, DROP_EDGE_MIN, DROP_EDGE_MAX)` and
   `z_y = clamp(h * DROP_EDGE_FRACTION_PERMILLE / 1000, DROP_EDGE_MIN, DROP_EDGE_MAX)`. Distances: `dl = px - x`, `dr = x + w - px`, `dt = py - y`, `db = y + h - py`.
   If the smallest of the four distances is less than its zone width, target `Edge{group, side}` of that side (ties: Left, Right, Top, Bottom in that order).
   Otherwise `Center{group}`.
4. Outside every group rect and inside the workspace: target `Root { side }` where `side` is the nearest workspace edge when the pointer is within
   `DROP_EDGE_MIN` points of a workspace edge; otherwise no target.
5. An empty root: the whole workspace is `Center` of a virtual group (the root becomes that group).

### 8.5 Tab insertion index

For a tab strip of `n` tabs with tab rectangles `r_0 … r_{n-1}`, the index is the number of tabs whose horizontal midpoint lies left of `px`.

### 8.6 Preview

- `Center`: full group rect at 25 % opacity in the accent colour (DS token).
- `Edge`: the half of the group rect on the side, 25 % opacity.
- `TabIndex`: a vertical caret 2 points wide at the insertion point.
- `Floating` and `Root`: the outline of the resulting rect, 1 point.

The preview is computed by `apply_preview(tree, gesture)` which runs the operation of §4.2 on a copy and renders the result's
affected rects. The committed result equals the preview by construction (TEST-UI-036).

## 9. Focus rules

### 9.1 Focus on activation

- Pressing in a panel body, or selecting its tab, sets `FocusRegion::Panel(p)` (or `Document` for a document tab).
- Opening a panel focuses it (§4.6 step 4).
- Closing the focused panel moves focus to the active tab of the same group; if the group is gone, to the group nearest the removed position
  (the sibling of the removed group's parent, else the first group in tree order); if the workspace is empty, to `FocusRegion::Workspace`.
- Activating a floating window focuses its active tab and brings the window to the front.

### 9.2 Focus order

Focus moves between groups with `F6` and `Shift+F6` as defined in [focus-and-keyboard.md](focus-and-keyboard.md) §3. The order is the tree order of
groups: root in depth-first order (first child before second), then floating windows from bottom to top.

## 10. Collapse

- The collapse control is the chevron at the right end of a tab strip (`⌃`, 16 × 16 points). Activating it toggles `collapsed` (cmd:panel.set_collapsed with the active tab's panel).
- A collapsed group shows only its tab strip (`COLLAPSED_STRIP_H` high) or, when its parent split is horizontal, a vertical strip `COLLAPSED_STRIP_W` wide.
- Its `size` is unchanged, so expanding restores the previous size.

## 10b. Icon rails and the rail overlay

Rail strips, the rail overlay, its focus and stale-overlay rule are in [docking-layout.md](docking-layout.md) §10b.

## 10a. Persistence of floating rectangles

`FloatRect` values are part of the tree and persist with it: a user preset's rectangles in `Preferences::user_workspaces` (types.md §2), and
a built-in workspace's rectangles in its live tree under `Preferences::builtin_layouts` when that tree is modified (workspaces-presets.md §5.1). They are never stored
in a project, and no other key holds a rectangle. On load and on every reconciliation,
each floating rect is passed through `clamp_rect` (§7.1) against the current workspace size, so a saved rectangle that lies off-screen
after a monitor or window change is moved into the workspace before it is shown. The clamp is applied to the in-memory tree and
written back on the next preference write; the file is not rewritten by the load alone.

## 11. Serialization

The `DockTree` is serialized as JSON with serde's external tagging (ADR-0202). `NodeId` serializes as a number, `FloatRect` as four numbers rounded
to one decimal place when written, `DockSide` and `Axis` as lowercase strings. A round trip `from_json(to_json(t)) == t` holds for every tree written by the shell;
the rounding is applied on write, so the in-memory tree is rounded the same way before comparison (TEST-UI-040).

## 12. egui_dock boundary

The boundary converts `DockTree` into egui_dock's `DockState` at the start of each frame, and converts the drag outcome back only through
commands. egui_dock's own state is never stored, serialized or compared (ADR-0901). Surfaces: egui_dock's main surface is the dock root;
floating windows are egui_dock window surfaces whose rect and order come from `FloatingWindow`. The conversion must map every `TabRef` to exactly one
egui_dock tab id, which is `NodeId` of the group times 65536 plus the tab's index (documented as a boundary detail, not a domain value).

## 13. Errors and limits

| Error | Raised by |
|---|---|
| see `err:workspace.invalid_target` | dock_move, set_collapsed, open_panel with an impossible target |
| see `err:workspace.node_not_found` | any operation naming a node that is not in the tree |
| see `err:workspace.not_split` | resize_split on a non-split node |
| see `err:workspace.not_tab_group` | select_tab, set_collapsed, rail overlay or panel placement naming a node that is not a `Tabs` node |
| see `err:workspace.ratio_out_of_range` | resize_split |
| see `err:workspace.index_out_of_range` | select_tab, dock_move TabIndex |
| see `err:workspace.tree_limit_exceeded` | any operation whose result breaks INV-UI-008 |
| see `err:panel.unknown` | open_panel for a name not in the registry |
| see `err:panel.not_open` | close_panel, dock_move of a panel that is not in the tree |
| see `err:panel.not_dockable` | close_panel and dock_move of `ui:panel.viewport` |

Limits are the constants of `ShellLimits` (types.md §9).

## 14. Edge cases

- A split whose child becomes `Empty` is impossible: an empty child is always removed and the split is promoted (§4.4).
- Moving the only tab of the root group to an edge of the root (`Root` target) re-creates the root as a split with an empty group; this is refused as
  `err:workspace.invalid_target` because the root group would be empty.
- A floating window's last tab closed: the window is removed; its `ClosedSlot` records its rect.
- Document tabs with the same id twice are impossible by INV-UI-002.
- A `Restore` whose path leads to a group that was removed picks the nearest surviving ancestor (§4.6 step 2).

## 15. Testing and requirements

Test identifiers are in [testing.md](testing.md). The requirements `REQ-UI-030` to `REQ-UI-039` and their acceptance criteria are in
[docking-requirements.md](docking-requirements.md).
