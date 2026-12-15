# Docking: layout function, boundary clamp and icon rails

Owner: UI. Continuation of [docking.md](docking.md), split for size: the sections below keep the numbers they have in that file, so a citation of `docking.md` §5.2a, §5.5 or §10b names the section of this file.
Requirements `REQ-UI-032` and `REQ-UI-035` (docking-requirements.md); DEF-UI-R11-540, DEF-UI-R11-541 and DEF-UI-R11-542.

### 5.2a The boundary clamp (one rule for every splitter, DEF-UI-R11-542)

Every splitter of the shell and of the components uses one clamp. Given the container extent `L` along the axis, the gap `sep`, `avail = max(0, L - sep)`, the minima `m1`
and `m2` of the two children and a requested first-child extent `p`:

```
first = if avail >= m1 + m2:  clamp(p, m1, avail - m2)
        else:                 min(m1, avail)
second = avail - first
```

This is the formula of §5.2, and a drag is clamped by it (§5.3). The inputs differ by splitter kind and only by these inputs:

| Splitter | `m1`, `m2` | `sep` |
|---|---|---|
| A split of the `DockTree` (`PanelGesture::Splitter`, `cmd:workspace.resize_split`) | `min_extent` of the child (§5.1): `SIDE_DOCK_MIN_W` (200) for a horizontal tab group, `BOTTOM_DOCK_MIN_H` (120) for a vertical one, summed across same-axis splits | `SPLITTER_W` (5) |
| A splitter inside a panel body (`ui:control.splitter`, `components/structure.md` section 5) | `splitter_min_pane` (96, `design-system/tokens.md` section 6) for both children | 0 |

`splitter_min_pane` therefore never applies to a dock splitter, and the dock minima never apply to a splitter inside a panel body. When the container is smaller than `m1 + m2` the
first child takes `min(m1, avail)` in both kinds; there is no midpoint rule.


**The allocation as definitions (WG-6729).** With the extent `L` of the split along its axis, the requested size `P` of the fixed child and the minima `M1`, `M2` of
the two children (`docking.md` section 5.1), `dock.avail(L)` is `avail`, `dock.first_fixed(L, P, M1, M2)` is the extent `first` of `FirstFixed(P)` and
`dock.second_fixed(L, P, M1, M2)` is the extent `second` of `SecondFixed(P)` (both of section 5.2 and of the clamp above); the other child takes `dock.avail(L)` minus it. `dock.second_fit(L, Fit, M1, M2)` is the extent `second` of `SecondFit` for a panel whose preferred extent is `Fit`: the preferred extent, capped at `dock.fit_cap(L)`, half of `avail`, then allocated as `SecondFixed` (`docking.md` section 5.2, ADR-1648).
`Permille` is not defined here (no built-in preset uses it, `workspaces-presets.md` section 2). All arithmetic is exact integer arithmetic on whole points.

```noema dock.allocation
def dock.avail :: int -> int.
dock.avail(L) := max(0, L - shell.splitter_w).

def dock.clamp :: int -> int -> int -> int.
dock.clamp(P, Lo, Hi) := min(max(P, Lo), Hi).

def dock.first_fixed :: int -> int -> int -> int -> int.
dock.first_fixed(L, P, M1, M2) :=
    ( dock.avail(L) >= M1 + M2 -> dock.clamp(P, M1, dock.avail(L) - M2)
    ; min(M1, dock.avail(L)) ).

def dock.second_fixed :: int -> int -> int -> int -> int.
dock.second_fixed(L, P, M1, M2) :=
    ( dock.avail(L) >= M1 + M2 -> dock.clamp(P, M2, dock.avail(L) - M1)
    ; min(M2, dock.avail(L)) ).

def dock.fit_cap :: int -> int.
dock.fit_cap(L) := dock.avail(L) / 2.

def dock.second_fit :: int -> int -> int -> int -> int.
dock.second_fit(L, Fit, M1, M2) := dock.second_fixed(L, min(Fit, dock.fit_cap(L)), M1, M2).
```

### 5.5 The layout function and the viewport floor

```rust
/// Pure. The one function the runtime calls each frame to turn a tree and a window size into rectangles. `window` is the work-area size in points of this frame.
pub fn layout(tree: &DockTree, window: (f32, f32), m: &ShellMetrics) -> LayoutResult;

pub struct LayoutResult {
    pub groups: Vec<(NodeId, FloatRect)>,   // every tab group that is drawn as a group, in the tree order of focus-and-keyboard.md section 2
    pub rails: Vec<Rail>,              // every group drawn as an icon rail (section 10b), in tree order
    pub viewport: FloatRect,                // the body of the Document group: its group rect minus `tab_strip_h`
}
pub struct Rail { pub group: NodeId, pub side: DockSide, pub strip: FloatRect, pub overlay: FloatRect }   // `strip` is the 24-point icon, `overlay` is the rectangle of the open rail overlay
```

It runs these steps in order (step 5 gives the frames the groups are drawn in), and `view_dock` returns its result (`ViewTransient.workspace_size` carries `window`, view-models.md section 6):

1. **Work area.** `window` is the window minus the tool strip (`TOOL_STRIP_W`, 0 when hidden), the menu bar, the context bar and the status bar (`ShellMetrics`; the reference set of types.md section 9.1a in tests).
2. **Collapse.** `collapse(tree, W, H)` of `frontend/workspaces/index.md` section 10 (its table of steps 1 to 4 is the only statement of the conditions and effects: narrow side docks, secondary groups become rails, bottom docks shrink, tool labels hide) produces a derived tree and the set of rail groups. Every rail group is removed from its split and drawn by §10b. The saved tree is not modified.
3. **Allocation.** §5.2 allocates the derived tree in the work area minus the rail strips (24 points at the outer edge of each side dock that has rails).
4. **Floor.** If the viewport of step 3 is narrower than `VIEWPORT_MIN_W` or lower than `VIEWPORT_MIN_H`, docks become rails, one at a time, and steps 3 and 4 repeat until the floor holds or no dock is left: for a width shortfall the right side dock first, then the left side dock; for a height shortfall the bottom dock. Converting a dock makes every one of its groups a rail (the first group included), so the dock gives up all of its split width or height except the 24-point strip. The overlay of such a rail has the width of the dock before conversion (at least `SIDE_DOCK_MIN_W`), or for a bottom dock its height (at least `BOTTOM_DOCK_MIN_H`).

5. **Frame (WG-6997, ADR-1647).** Steps 1 to 4 allocate *cells*; a group is drawn in its *frame*, the cell less `ds.gutter` (4, `design-system/tokens.md` section 4.1) on every side that lies on the edge of the work area, where it faces the tool strip, the tool-options bar, the status bar or the window's edge. A side that faces another group keeps the `SPLITTER_W` gap of the allocation. So no group touches the chrome, two groups are always the splitter apart, frames stacked in one column keep the column's edges, and frames whose tops face the tool-options bar share one top edge. The step changes no allocation: every rectangle table of `frontend/workspaces/` is a table of cells, and its frames follow from this step. `dock.frame_lo(P, Lo)` is the start of a frame on one axis, from the start `P` of its cell and the start `Lo` of the work area on that axis; `dock.frame_len(P, L, Lo, Hi)` is its extent, from the cell's extent `L` and the work area's end `Hi`.

```noema dock.frame
def dock.frame_lo :: int -> int -> int.
dock.frame_lo(P, Lo) := ( P == Lo -> P + ds.gutter ; P ).

def dock.frame_len :: int -> int -> int -> int -> int.
dock.frame_len(P, L, Lo, Hi) := L - ( P == Lo -> ds.gutter ; 0 ) - ( P + L == Hi -> ds.gutter ; 0 ).
```

For every window of at least `MIN_WORKSPACE_W` x `MIN_WORKSPACE_H` (1024 x 640) the result of step 4 has `viewport.w >= VIEWPORT_MIN_W` and `viewport.h >= VIEWPORT_MIN_H`, because with every dock converted the viewport is at least 936 x 512 points
at that window. Step 4 changes nothing when step 3 already satisfies the floor, so the workspace tables of `frontend/workspaces/` (which are step 3 results) are unchanged (AC-UI-050.6).


## 10b. Icon rails and the rail overlay (DEF-UI-R11-540)

A rail is the drawing of one tab group that the collapse of §5.5 steps 2 and 4 removed from its split. It is derived, never stored, and it exists only in the `LayoutResult` of a frame.

- **Strip.** The rails of one dock share one strip `COLLAPSED_STRIP_W` (24) points wide at the outer window edge of a side dock (`COLLAPSED_STRIP_H` high at the bottom edge of a bottom dock), outside the dock width. The strip holds one 24 x 24 icon button per rail group, in tree order: the `ui:icon.*` of the group's active panel (panel-registry.md section 1), with the panel title as tooltip and accessible name, and an active mark on the rail whose overlay is open.
- **Open and close.** Clicking an icon, or `Enter` or `Space` on the focused rail icon, issues `cmd:ui.rail_overlay_set { group: Some(g) }`; a second click on the open rail's icon, `Escape` (focus-and-keyboard.md section 6, item 4), or a pointer press anywhere outside the overlay issues `cmd:ui.rail_overlay_set { group: None }`. At most one overlay is open: setting another group replaces it.
- **State.** `UiState.rail_overlay: Option<RailOverlay>` (types.md section 1): the group, and the focus region to return to. It is session-only, never persisted, never undoable, `None` at start.
- **Overlay.** The overlay draws the rail group's tab strip and active panel body in `Rail::overlay`: the dock width (the height for a bottom rail) and the dock's full extent on the other axis, beginning at the inner edge of the strip and covering the neighbouring region. It draws above the dock root and above floating windows, below modal dialogs and the palette. It is one focus region, `FocusRegion::RailOverlay(group)`; a press inside it, or `F6` landing on it, focuses it (a rail group is one region of focus-and-keyboard.md section 2, and while its overlay is open the region is the overlay).
- **Focus.** Opening records the focus region at that time as `return_focus` and focuses `RailOverlay(group)`. Closing returns focus to `return_focus` if it is still visible, otherwise to the first visible region of focus-and-keyboard.md section 2.
- **Stale overlay.** `view_dock` shows an overlay only while `rail_overlay.group` is in `LayoutResult::rails`. When the window grows so that the group is drawn as a group again, or the group is removed from the tree, the view shows no overlay and the boundary issues `cmd:ui.rail_overlay_set { group: None }` in the same frame; `dock_move`, `group_move`, `close_panel` and `activate` of another workspace also set `rail_overlay` to `None`.
- **Content.** A panel in an overlay has the behaviour of the panel in a group; dragging its tab out of the overlay is a `cmd:workspace.dock_move` and closes the overlay on release. Overlay state never changes the tree.

