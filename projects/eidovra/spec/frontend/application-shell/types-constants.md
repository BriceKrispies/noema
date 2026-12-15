# Shell types: constants, limits and reference metrics

Owner: UI. Continuation of [types.md](types.md): §9 of that file lives here with its section numbers unchanged, so a citation of `types.md` §9, §9.1, §9.1a or §9.2 names the section of this file.

## 9. Constants

### type:ShellLimits

- **Owner:** UI

```rust
/// Logical points unless the name ends in _PERMILLE or _MS or _COUNT. Points are egui logical points.
pub struct ShellLimits;
impl ShellLimits {
    pub const TOOL_STRIP_W: f32 = 40.0;
    pub const COLLAPSED_STRIP_H: f32 = 24.0;
    pub const COLLAPSED_STRIP_W: f32 = 24.0;   // 24-point rail of a secondary group in a side dock (ADR-0992, docking.md §10)
    pub const CLOSED_SLOTS_MAX: u32 = 64;      // DockTree::closed length bound (docking.md §2)
    pub const SPLITTER_W: f32 = 5.0;            // points a splitter occupies between its two children (ADR-0992)
    pub const SIDE_DOCK_MIN_W: f32 = 200.0;    // minimum width of a side dock (ADR-0992)
    pub const SIDE_DOCK_STEP_W: f32 = 40.0;    // collapse step of a side dock (ADR-0992)
    pub const BOTTOM_DOCK_MIN_H: f32 = 120.0;  // minimum height of a bottom dock (ADR-0992)
    pub const VIEWPORT_MIN_W: f32 = 480.0;     // the viewport never shrinks below this (ADR-0992)
    pub const VIEWPORT_MIN_H: f32 = 320.0;
    pub const MIN_WORKSPACE_W: f32 = 1024.0;   // equals PanelMetrics::window_min_w (ADR-0022, AC-DS-005.4)
    pub const MIN_WORKSPACE_H: f32 = 640.0;    // equals PanelMetrics::window_min_h
    pub const DROP_EDGE_FRACTION_PERMILLE: u32 = 250;
    pub const DROP_EDGE_MIN: f32 = 24.0;
    pub const DROP_EDGE_MAX: f32 = 96.0;
    pub const DOCK_MAX_NODES: u32 = 256;
    pub const DOCK_MAX_DEPTH: u32 = 24;
    pub const DOCK_MAX_FLOATING: u32 = 16;
    pub const DOCK_MAX_TABS_PER_GROUP: u32 = 32;
    pub const MODAL_MAX_STACK: u32 = 4;
    pub const NOTIFICATION_MAX: u32 = 64;
    pub const TOAST_MAX_VISIBLE: u32 = 4;
    pub const TOAST_WIDTH: f32 = 360.0;
    pub const TOAST_GAP: f32 = 8.0;
    pub const PALETTE_WIDTH: f32 = 560.0;
    pub const PALETTE_VISIBLE_ROWS: u32 = 12;
    pub const PALETTE_RESULTS_MAX: u32 = 200;
    pub const PALETTE_QUERY_MAX: u32 = 128;     // characters
    pub const PALETTE_TOKENS_MAX: u32 = 8;
    pub const RECENT_COMMANDS_MAX: u32 = 16;
    pub const RECENT_MAX: u32 = 16;
    pub const PRESETS_PER_WORKSPACE_MAX: u32 = 8;  // user presets per built-in workspace (ADR-0994)
    pub const PRESETS_TOTAL_MAX: u32 = 32;         // user presets in all (ADR-0994)
    pub const PRESET_NAME_MAX_SCALARS: u32 = 40;   // Unicode scalar values, no control characters (ADR-0994)
    pub const LAYOUT_SCHEMA_VERSION: u32 = 1;
    pub const PRESET_RECORD_MAX_BYTES: u32 = 16_384; // encoded size of one stored or imported layout record (ADR-0994)
    pub const KEYMAP_MAX_BINDINGS: u32 = 1024;
    pub const TOOLTIP_DELAY_MS: u32 = 500;
    pub const FLOAT_VISIBLE_MIN_W: f32 = 48.0;  // least width of a floated panel that stays inside the work area (docking.md §7.1 clamp)
    pub const FLOAT_VISIBLE_MIN_H: f32 = 24.0;  // least height of a floated panel that stays inside the work area
    pub const REF_MENU_BAR_H: f32 = 24.0;       // reference metric set of the layout tables (section 9.1a, ADR-0146 item 4)
    pub const REF_CONTEXT_BAR_H: f32 = 32.0;
    pub const REF_STATUS_BAR_H: f32 = 24.0;
    pub const REF_TAB_STRIP_H: f32 = 24.0;
}
```

### 9.1 Metrics read from ThemeTokens

The visual metrics below are not literals of `ShellLimits`. The shell reads each one from the named `ThemeTokens` field
(`design-system/tokens.md` section 6.1). The density-dependent fields take the value of the active density (`Compact` or `Standard`).
Values are shown as `Compact / Standard` where they differ. The read is a function of the `ThemeTokens` value of the frame.

```rust
pub struct ShellMetrics;
impl ShellMetrics {
    pub fn menu_bar_h(t: &ThemeTokens) -> f32 { t.metrics.menu_bar_h }             // 24 / 26
    pub fn context_bar_h(t: &ThemeTokens) -> f32 { t.metrics.toolbar_h }           // 28 / 32
    pub fn status_bar_h(t: &ThemeTokens) -> f32 { t.metrics.status_bar_h }         // 22 / 24
    pub fn tab_strip_h(t: &ThemeTokens) -> f32 { t.metrics.tab_strip_h }           // 24 / 24
    pub fn float_title_h(t: &ThemeTokens) -> f32 { t.metrics.panel_title_h }       // 22 / 26
    pub fn splitter_hit(t: &ThemeTokens) -> f32 { t.panels.splitter_hit_w }        // 8.0 (density-independent)
    pub fn tooltip_max_width(t: &ThemeTokens) -> f32 { t.panels.tooltip_max_w }    // 280.0
    pub fn float_min_w(t: &ThemeTokens) -> f32 { t.panels.floating_min_w }        // 160.0
    pub fn float_min_h(t: &ThemeTokens) -> f32 { t.panels.floating_min_h }        // 120.0
    pub fn float_default_w(t: &ThemeTokens) -> f32 { t.panels.floating_default_w } // 280.0
    pub fn float_default_h(t: &ThemeTokens) -> f32 { t.panels.floating_default_h } // 320.0
    pub fn window_min_w(t: &ThemeTokens) -> f32 { t.panels.window_min_w }          // 1024.0, equals MIN_WORKSPACE_W
    pub fn window_min_h(t: &ThemeTokens) -> f32 { t.panels.window_min_h }          // 640.0, equals MIN_WORKSPACE_H
}
```

- The `ShellMetrics` read functions are the only source of these values; no shell document restates a number for them. The
  shell's `MENU_BAR_H`, `CONTEXT_BAR_H`, `STATUS_BAR_H`, `TAB_STRIP_H`, `FLOAT_TITLE_H`, `FLOAT_MIN_W/H`, `FLOAT_DEFAULT_W/H`,
  `SPLITTER_HIT` and `TOOLTIP_MAX_WIDTH` literals of earlier drafts are withdrawn (DEF-UI-R2-880, DEF-UI-R2-881).
- `DRAG_START_POINTS` and `DOUBLE_CLICK_MS` are not visual. They are gesture constants of `frontend/components/index.md` section 6.2
  (`REORDER_DRAG_START_PT` = 4 points, `DOUBLE_CLICK_MS` = 400) and are withdrawn from this file. Gesture documents of the shell cite
  `REORDER_DRAG_START_PT` for the movement before a press becomes a gesture.
- `SIDE_DOCK_MIN_W` (200), `BOTTOM_DOCK_MIN_H` (120), `VIEWPORT_MIN_W` (480), `VIEWPORT_MIN_H` (320) and `SPLITTER_W` (5) keep their
  values, because ADR-0992 fixes them and they are dock-layout minimums, not the DS content minimums `PanelMetrics::side_min_w` (160) and
  `bottom_min_h` (96). The DS rows that name `MIN_PANEL_W` and `MIN_PANEL_H` do not correspond to any shell constant; the difference
  is raised to the DS owner and the decisions owner (see the round-3 resolutions file).

### 9.1a Reference metrics of the layout tables

The workspace documents (`frontend/workspaces/`) derive their work areas and rectangle tables from one fixed **reference metric set**, not from
a density (ADR-0146 item 4, ADR-0992). It is the Compact menu bar with the Standard context bar, status bar and tab strip:

| Reference metric | Points | Equals |
|---|---|---|
| `REF_MENU_BAR_H` | 24 | `menu_bar_h` at Compact |
| `REF_CONTEXT_BAR_H` | 32 | `context_bar_h` at Standard |
| `REF_STATUS_BAR_H` | 24 | `status_bar_h` at Standard |
| `REF_TAB_STRIP_H` | 24 | `tab_strip_h` at both densities |
| `TOOL_STRIP_W` | 40 | the constant of `ShellLimits` |

The work area of a window of `W x H` points under the reference set is

`work_area_ref(W, H) = (W - TOOL_STRIP_W, H - REF_MENU_BAR_H - REF_CONTEXT_BAR_H - REF_STATUS_BAR_H) = (W - 40, H - 80)`

so the three reference windows give 1880 x 1000 (1920 x 1080), 1326 x 688 (1366 x 768) and 984 x 560 (1024 x 640), which are the work areas of the
workspace tables. The reference set is the input of the golden images, of the preset rectangle tests (AC-UI-050.4) and of every rectangle table;
`ShellMetrics` supplies the values the running shell draws with, and the test harness sets `ThemeTokens` so that each `ShellMetrics` function returns the
reference value for these tests. At any other density the bars differ by at most 2, 4 and 2 points (menu bar, context bar, status bar), so the
work area differs by at most 8 points of height; no tree changes with density, because dock sizes are fixed points (`SplitSize`).

Every document that states a floating default uses `ShellMetrics::float_default_w` x `float_default_h` (280 x 320, one value at both densities), and the
clamp of a floated panel keeps at least `FLOAT_VISIBLE_MIN_W` x `FLOAT_VISIBLE_MIN_H` (48 x 24) points of it inside the work area. The workspace
documents name the 48 x 24 figure by these two constants.

**As definitions (WG-6729).** The constants of `ShellLimits` that the layout reads (`TOOL_STRIP_W`, `SPLITTER_W`, `SIDE_DOCK_MIN_W`, `BOTTOM_DOCK_MIN_H`) and the four
reference metrics above are the definitions `shell.<name_in_lower_case>`; `shell.work_w(W)` and `shell.work_h(H)` are the two components of `work_area_ref(W, H)`, and
`(shell.work_x, shell.work_y)` is its origin `(40, 56)` (`workspaces/index.md` section 11). The ledger and the view use only integer points.

```noema shell.constants
def shell.tool_strip_w :: int.
shell.tool_strip_w := 40.

def shell.splitter_w :: int.
shell.splitter_w := 5.

def shell.side_dock_min_w :: int.
shell.side_dock_min_w := 200.

def shell.bottom_dock_min_h :: int.
shell.bottom_dock_min_h := 120.

def shell.ref_menu_bar_h :: int.
shell.ref_menu_bar_h := 24.

def shell.ref_context_bar_h :: int.
shell.ref_context_bar_h := ds.control_slot_h + 2 * ds.bar_pad_y.

def shell.ref_status_bar_h :: int.
shell.ref_status_bar_h := 24.

def shell.ref_tab_strip_h :: int.
shell.ref_tab_strip_h := 24.

def shell.work_x :: int.
shell.work_x := shell.tool_strip_w.

def shell.work_y :: int.
shell.work_y := shell.ref_menu_bar_h + shell.ref_context_bar_h.

def shell.work_w :: int -> int.
shell.work_w(W) := W - shell.tool_strip_w.

def shell.work_h :: int -> int.
shell.work_h(H) := H - shell.ref_menu_bar_h - shell.ref_context_bar_h - shell.ref_status_bar_h.
```

### 9.2 Minimum window size

The enforced minimum window is 1024 x 640 points. It is the DS token pair `PanelMetrics::window_min_w` x `window_min_h`
(design-system/tokens.md section 6), and `MIN_WORKSPACE_W` x `MIN_WORKSPACE_H` carry the same number as shell constants; AC-DS-005.4
checks that they are equal on every density and theme, so there is one figure and no second minimum (ADR-0022, which also records
ADR-0992's figure). Native: the host sets it as the minimum inner size before the first frame (window-and-chrome.md section 2.1,
docking.md section 5.4). Browser: below it the canvas stays 1024 x 640 CSS pixels and the page scrolls (AC-UI-011.3). The default
workspace layout of every preset fits the minimum (AC-UI-050.4 allocates it at 984 x 560 work area).

The constants are the values the shell's tests assert. Collapse geometry is fixed by ADR-0992 and preset limits by ADR-0994;
no other document restates these values, it cites the constant name. A change to any constant is a change to this file and
needs a new ADR when it changes a stored format (`LAYOUT_SCHEMA_VERSION`) or a value fixed by ADR-0992 or ADR-0994.
