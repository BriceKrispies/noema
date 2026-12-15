# Application shell: view models, menu context and event classes

Owner: UI. Requirements `REQ-UI-110`, `REQ-UI-111` and `REQ-UI-112` are defined here. Decision: ADR-0983 (pure view models; egui is the only rendering
boundary), ADR-0956 (gestures are transient until release), ADR-0957 (one focus region).

## 1. The view functions

Every frame the boundary calls the view functions below and draws what they return. Each is a pure free function in `eidovra-view`, a core
crate that depends on `eidovra-core` (rulings-r1 R1.2, `architecture/crate-graph.md`). The state they read is `eidovra-ui-model`.

**Where the answers of `qry:ui.*` are computed (ADR-0022).** The pure functions of `AppState` that answer the queries of commands-queries.md §5 are
defined once in the module `ui_queries` of `eidovra-core`: `palette_search`, `derive_menu_context`, `menu_state`, `status_bar_model`, `visible_notifications`,
`modal_stack`, `canvas_cursor_of` and `keymap_bindings` (the answer of `qry:ui.keymap`). `query` in `eidovra-core` calls them, so MCP and the CLI (`eidovra-mcp` depends on `eidovra-core`) reach them
with no dependency on `eidovra-view`, and `eidovra-core` never depends on `eidovra-view`. The functions of the table below call the same `ui_queries`
functions and add only egui-facing layout and `ViewTransient` input (`view_palette` calls `palette_search` with the query of the transient state;
`view_menus` calls `derive_menu_context` and `menu_state`). The static data they read (the menu table, the palette catalogue of
registered commands, `MenuContext` and `PaletteResults` types) is plain data in `eidovra-ui-model` (types.md); the catalogue of commands comes from
`eidovra-core`'s `Command` registry. One implementation therefore answers both the UI and the queries, which is what makes the results equal. Under
ADR-0015 each function is emitted by Noema from its Noema definition; the boundary calls the emitted function.
`eidovra-ui-model` holds only plain-data types that take no `AppState` (`ViewTransient`, `UiState` and the types of types.md), so it never names a view function. `eidovra-ui` is the only caller of the functions of this table (crate-graph §2.1).

| Function | Reads | Returns |
|---|---|---|
| `view_menus(state, now)` | `AppState`, `now` | the menu rows with their enabled and checked states (menus-predicates.md §2) |
| `view_palette(state, transient)` | `AppState`, `ViewTransient` | `PaletteResults` for the query in the transient state |
| `view_status_bar(state, now)` | `AppState`, `now` | `StatusBarModel` (panel-registry.md §2) |
| `view_notifications(state, now)` | `AppState`, `now` | the visible notifications (dialogs-notifications-progress.md §3) |
| `view.modals(window, W, H)` | `AppWindow` (section 6) and the window size | the scrim and the panel of the top modal, drawn last (section 1, `view.modals`); the modal stack is `modals(ui(app(window)))` |
| `view_dock(state, transient)` | `AppState`, `ViewTransient` | the dock tree and any floating previews (docking.md §8) |
| `view_context_bar(state)` | `AppState` | the ordered controls of §5.3 |
| `view_tool_strip(state)` | `AppState` | the tool buttons in list order (panel-registry.md §3.1) |

**Helpers of the view (WG-6729).** See `app.view` below.

**Rules of a bar (WG-6995).** A separator or edge line of a bar is never placed by its own coordinates: it is derived from the
rectangle of the bar it belongs to. `view.bar_rule(T, Bar, X)` is the vertical separator at `X` of the bar `Bar`, the bar's height
less `ds.space.s` above and below; `view.bar_edge(T, Bar)` is the 1-point `divider` line on the bar's bottom row and `view.bar_top_edge(T, Bar)` the one on its top row; every band draws the edge it shares with the band below it (the menu bar and the tool-options bar their bottom rows), and the status bar draws its top row, so every edge between two bands is one `divider` line inside one band (`design-system/tokens.md` section 4.1, WG-6997). A separator
therefore spans the bar it separates and no more, whatever the bar's height, and the layout rule of section 1 (clause 4) holds
every line of a bar to the bar's rectangle. The tool-options separators of build play-1214 were `ds.control_slot_h + 8` (32)
points high, the bar's whole height, but started `6` points below the bar's top, so they reached 6 points into the dock's tab
row (WG-6995).

```noema view.helpers
def view.fill :: int -> int -> int -> int -> ui.color -> ui.node.
view.fill(X, Y, W, H, C) := Fill(Rect(X, Y, W, H), C).

def view.stroke :: int -> int -> int -> int -> ui.color -> ui.node.
view.stroke(X, Y, W, H, C) := Border(Rect(X, Y, W, H), 1.0, C).

def view.bar_rule :: int -> ui.rect -> int -> ui.node.
view.bar_rule(T, Bar, X) := case(Bar, [ Mk(_, By, _, Bh) => view.fill(X, By + ds.space.s, 1, Bh - 2 * ds.space.s, theme.divider(T)) ]).

def view.bar_edge :: int -> ui.rect -> ui.node.
view.bar_edge(T, Bar) := case(Bar, [ Mk(Bx, By, Bw, Bh) => view.fill(Bx, By + Bh - 1, Bw, 1, theme.divider(T)) ]).

def view.bar_top_edge :: int -> ui.rect -> ui.node.
view.bar_top_edge(T, Bar) := case(Bar, [ Mk(Bx, By, Bw, _) => view.fill(Bx, By, Bw, 1, theme.divider(T)) ]).

def view.text :: int -> int -> int -> int -> str -> f64 -> ui.font -> ui.color -> ui.align -> ui.node.
view.text(X, Y, W, H, T, Size, F, C, A) := Text(Rect(X, Y, W, H), Text(T, Size, F, C), A, Center()).

def view.tab_active :: app_state -> int -> int.
view.tab_active(State, K) :=
    ( map.has(layouts(ui(State)), workspace(ui(State)))
      -> view.tab_from(K, dock.active_in(root(ui.live_tree(State)), NodeId(preset.pixel_edit.group_id(K))))
      ; 0 ).

def view.tab_from :: int -> int -> int.
view.tab_from(K, R) := ( R == 0 -> 0 ; view.tab_clamped(K, R - 1) ).

def view.tab_clamped :: int -> int -> int.
view.tab_clamped(K, A) := ( A >= preset.pixel_edit.tab_count(K) -> 0 ; A ).

def view.label :: str -> ui.label.
view.label(S) := Label(str.byte_at(S, 0), str.slice(S, 1, str.byte_len(S) - 1)).

def view.pic :: str -> ui.glyph -> ui.pic.
view.pic(Name, G) := PicGlyph(Name, G).

def view.face :: ui.pic -> str -> ui.color -> ui.trail -> ui.face.
view.face(P, T, C, Tr) := Face(P, Text(T, ds.size.body, Proportional(), C), true, Tr).

def view.face_icon :: ui.pic -> ui.color -> ui.trail -> ui.face.
view.face_icon(P, C, Tr) := Face(P, Text("", ds.size.body, Proportional(), C), false, Tr).

def view.choice :: str -> ui.face -> bool -> ui.choice_item.
view.choice(L, F, Enabled) := ChoiceItem(view.label(L), F, Enabled).

def view.clip_text :: str -> int -> str.
view.clip_text(S, N) := ( str.prefix_chars(S, N) == S -> S ; str.concat(str.prefix_chars(S, max(0, N - 1)), "…") ).
```

**`view_dock` for the pixel_edit workspace (WG-6729, ADR-1649).** `view.dock(State)` draws the five tab groups of `preset(pixel_edit)` (`workspaces-presets.md` section 2.0b), the rectangle of each its frame,
`preset.pixel_edit.frame_*` for the window `W x H` that `app.view` is given (`docking-layout.md` section 5.5 steps 1, 3 and 5: the cell of `preset.pixel_edit.group_*` less `ds.gutter` on every side on the edge of the work area, `design-system/tokens.md` section 4.1, WG-6997). Per group, in drawing order: the group surface
`panel` with its 1-point `divider` border (`chrome.md` section 2; `color.md` section 3), then one `TabStrip` (`std.ui`, `chrome.md` section 5) of the group's tabs inside the border, `REF_TAB_STRIP_H` high and the frame's inner width wide, the selected index `view.tab_active`
(`TabGroup::active` of the group in the live tree, 0 until a tab is selected). The strip is at the frame's inner left edge (`Gx + 1`) and the first tab is flush with it, no inset (ADR-1649, 2026-12-14): the strip's top corners are rounded like the first tab's, so both follow the frame's rounded corner. The strip draws its own fill, its line, the tabs, their separators and, when the tabs do not fit, the overflow button; a view draws none of them and computes no tab width, because only the host
can measure text (the estimate `view.tab_w`, 8 points per label byte, is gone). Each tab is a `TabItem` of the group: its address `tab` keyed by the title, its accessible label the title, its `Face` the one-colour mask of `view.tab_icon_name` (`icons.md` section 7.4) and the title
(`body_strong`, `text_primary` when selected; `body`, `text_secondary` otherwise), and its id `view.tab_id(K, J)` = `300 + 10 K + J` with the tip and help of that id, whose click is `cmd:workspace.select_tab` of the group (`ws.pixel_edit.tab_click`, `workspaces/pixel-edit.md` section 3), from the strip or from the overflow menu.
The Document group has one more node, the body of its viewport (`sunken`, inside the border below the strip). The saved tree of the workspace in `UiState.layouts` is not read: the
definitions draw the default tree, and the splitters are the 5-point gaps between the groups, which show the `app_background` under them (ledger of WG-6729).

```noema view.dock
def view.group_count :: int -> int.
view.group_count(K) := 2 + ( K == 2 -> 1 ; 0 ).

def view.tab_id :: int -> int -> int.
view.tab_id(K, J) := 300 + 10 * K + J.

def view.tab_icon_name :: int -> int -> str.
view.tab_icon_name(K, J) :=
    ( K == 0 -> ( J == 0 -> "ui:icon.tab.drop" ; "ui:icon.tab.grid" )
    ; K == 1 -> "ui:icon.tab.brush"
    ; K == 2 -> "ui:icon.tab.monitor"
    ; K == 3 -> "ui:icon.tab.film_strip"
    ; ( J == 0 -> "ui:icon.tab.list" ; "ui:icon.tab.marquee" ) ).

def view.tab_mask :: int -> int -> ui.mask.
view.tab_mask(K, J) :=
    ( K == 0 -> ( J == 0 -> ds.tab_mask.of(ds.tab_mask.drop) ; ds.tab_mask.of(ds.tab_mask.grid) )
    ; K == 1 -> ds.tab_mask.of(ds.tab_mask.brush)
    ; K == 2 -> ds.tab_mask.of(ds.tab_mask.monitor)
    ; K == 3 -> ds.tab_mask.of(ds.tab_mask.film_strip)
    ; ( J == 0 -> ds.tab_mask.of(ds.tab_mask.list) ; ds.tab_mask.of(ds.tab_mask.marquee) ) ).

def view.tab_face :: int -> int -> int -> int -> ui.face.
view.tab_face(T, K, J, A) :=
    Title is preset.pixel_edit.tab_title(K, J),
    Face(PicMask(view.tab_icon_name(K, J), view.tab_mask(K, J)),
         Text(Title, ds.size.body, ( J == A -> Strong() ; Proportional() ), ( J == A -> theme.text_primary(T) ; theme.text_secondary(T) )), true, NoTrail()).

def view.tab_item :: int -> int -> int -> int -> ui.tab_item.
view.tab_item(T, K, J, A) :=
    Title is preset.pixel_edit.tab_title(K, J),
    TabItem(At(Name("tab"), KeyText(Title), Auto(), view.tab_id(K, J)), view.label(Title), view.tab_face(T, K, J, A), true,
            help.tip(view.tab_id(K, J)), help.text(view.tab_id(K, J))).

def view.tab_strip :: int -> int -> int -> int -> int -> int -> ui.node.
view.tab_strip(T, Gx, Gy, Gw, K, A) :=
    TabStrip(At(Name("tab-strip"), KeyNum(K), Auto(), 0), Rect(Gx + 1, Gy + 1, Gw - 2, shell.ref_tab_strip_h), view.label("Tabs"),
             array.tabulate(preset.pixel_edit.tab_count(K), J, view.tab_item(T, K, J, A)), A).

def view.group_node :: int -> int -> int -> int -> int -> int -> int -> ui.node.
view.group_node(T, W, H, Fit, K, A, I) :=
    Gx is preset.pixel_edit.frame_x(W, K),
    Gy is preset.pixel_edit.frame_y(H, Fit, K),
    Gw is preset.pixel_edit.frame_w(W, K),
    Gh is preset.pixel_edit.frame_h(H, Fit, K),
    ( I == 0 -> Panel(Rect(Gx, Gy, Gw, Gh), theme.panel(T), theme.divider(T), 1.0, ds.radius.panel)
    ; I == 1 -> view.tab_strip(T, Gx, Gy, Gw, K, A)
    ; view.fill(Gx + 1, Gy + 1 + shell.ref_tab_strip_h, Gw - 2, Gh - 2 - shell.ref_tab_strip_h, theme.sunken(T)) ).

def view.group_rect :: int -> int -> int -> int -> ui.rect.
view.group_rect(W, H, Fit, K) := Rect(preset.pixel_edit.group_x(W, K), preset.pixel_edit.group_y(H, Fit, K), preset.pixel_edit.group_w(W, K), preset.pixel_edit.group_h(H, Fit, K)).

def view.group :: app_state -> int -> int -> int -> array(ui.node).
view.group(State, W, H, K) :=
    [ Scoped(view.group_rect(W, H, view.layout_fit(State), K), At(Name("dock-group"), KeyNum(K), Auto(), 0), Panel(), view.label("Dock group"),
             array.tabulate(view.group_count(K), I, view.group_node(ds.theme_id(State), W, H, view.layout_fit(State), K, view.tab_active(State, K), I))) ].

def view.dock :: app_state -> i32 -> i32 -> array(ui.node).
view.dock(State, W, H) :=
    array.concat(array.concat(array.concat(array.concat(view.group(State, W, H, 0), view.group(State, W, H, 1)), view.group(State, W, H, 2)),
                      view.group(State, W, H, 3)), view.group(State, W, H, 4)).
```

**`view_tool_strip` (WG-6729, WG-6851).** `view.tool_strip(State)` is the strip surface (`sunken`, 48 points wide, from the top of the work area to the status bar) and, for each of the 24 slots of
`workspaces/pixel-edit.md` section 3 in order, a fill and a `FaceButton` of `ws.pixel_edit.tool_button` (32) points wide and `ws.pixel_edit.tool_h(H)` high (32 when the strip fits, ADR-1650) at `x = (48 - 32) / 2 = 8`, then one more node, a 1-point `divider` border, for slot 20 (Tile
draw) when it is disabled (every other slot has its own tool, ADR-1552). The fill of a slot is `selection_bg` for the selected slot, `disabled_bg` for a disabled slot and `control_fill` otherwise (`color.md` section 3);
the button is enabled as `ws.pixel_edit.slot_enabled` says and selected as the slot is the active slot, its id is `100 + slot`, its accessible label the tool name (`pixel-edit.md` section 15) and its glyph the 20 x 20 icon of the slot
(`ws.pixel_edit.slot_glyph20`, `design-system/icons.md` section 7.5, drawn for the strip and not scaled from the 16 x 16 glyph) centred in the button by the host, so that each cell is one point and the host draws it in the palette of the theme and the state of the button (ADR-1180, ADR-1551, ADR-1650).
`view.tool_selected(State, K)` is the one definition of "slot `K` is shown selected" and `view.tool_button_selected(State, H, K)` reads it back from the button node, which is what AC-UI-661.2 checks. The slot positions are `ws.pixel_edit.tool_slot_y` (`pixel-edit.md` section 3).

The 24 padded glyphs are the constant `view.tool_glyphs`, one per slot: a definition with no parameters is evaluated once by the host that runs it (Noema, `docs/design/emitted-constants-and-small-ints.md`), so a frame does not pad a glyph again (WG-6865: padding 23 glyphs per frame was most of a 120 ms `app.view`).

```noema view.tool_strip
def view.tool_serial :: int -> str.
view.tool_serial(K) :=
    array.at([ "move", "rectangular_marquee", "elliptical_marquee", "lasso", "polygonal_lasso", "magic_wand", "select_by_color", "pencil", "eraser", "brush",
               "spray", "paint_bucket", "gradient", "line", "rectangle", "ellipse", "blur", "jumble", "eyedropper", "slice", "tile_draw", "hand", "zoom", "text" ], K).

def view.tool_faces :: array(ui.face).
view.tool_faces :=
    array.tabulate(24, K, view.face_icon(view.pic(str.concat("ui:tool.", view.tool_serial(K)), ds.glyph.of20(ws.pixel_edit.slot_glyph20(K))),
                                         theme.dark.text_primary, NoTrail())).

def view.tool_selected :: app_state -> int -> bool.
view.tool_selected(State, K) := ws.pixel_edit.active_slot(State) == K.

def view.tool_node :: app_state -> i32 -> int -> ui.node.
view.tool_node(State, H, I) :=
    T is ds.theme_id(State),
    P is I - 1,
    K is array.at(ws.pixel_edit.strip_order, max(0, P)),
    X is (shell.tool_strip_w - ws.pixel_edit.tool_button) / 2,
    ( I == 0 -> Panel(Rect(0, shell.work_y, shell.tool_strip_w, shell.work_h(H)), theme.sunken(T), theme.sunken(T), 0.0, 0)
    ; FaceButton(At(Name("tool"), KeyText(view.tool_serial(K)), Radio(), 100 + K), Rect(X, ws.pixel_edit.tool_slot_y(H, P), ws.pixel_edit.tool_button, ws.pixel_edit.tool_h(H)), ws.pixel_edit.tool_label(K),
                 array.at(view.tool_faces, K), ws.pixel_edit.slot_enabled(State, K), view.tool_selected(State, K),
                 help.tip(100 + K), help.text(100 + K)) ).

def view.tool_strip :: app_state -> i32 -> array(ui.node).
view.tool_strip(State, H) := array.tabulate(25, I, view.tool_node(State, H, I)).

def view.tool_strip_scope :: app_state -> i32 -> ui.node.
view.tool_strip_scope(State, H) := Scoped(view.strip_rect(H), At(Name("tool-strip"), NoKey(), Auto(), 0), Toolbar(), view.label("Tools"), view.tool_strip(State, H)).

def view.tool_button_selected :: app_state -> i32 -> int -> bool.
view.tool_button_selected(State, H, K) :=
    case(array.at(view.tool_strip(State, H), ws.pixel_edit.strip_pos(K) + 1), [ FaceButton(_, _, _, _, _, S, _, _) => S, _ => false ]).
```

**`view_context_bar` (WG-6729).** `view.context_bar(State)` is the bar surface (`raised`, `(0, 24, W, 32)`), its 1-point `divider` line on the bottom row (`y = 55`), the name of the active tool
(`body`, `text_primary`, left aligned at 12 points) and, when the active tool is the Pencil, the four option controls of `pixel-edit.md` section 3 as fill (`control_fill`), 1-point `divider`
border and `Button` (id `200 + control`), `ds.control_slot_h` (24) high at `y = 24 + ds.bar_pad_y`. The bar follows the spacing system (`design-system/tokens.md` section 4.1, WG-6997): its five groups
(`view.ctx_w`: preset 52, brush size 124, ink 120, symmetry 124, pixel-perfect 134) stand side by side from the content line `ds.content_inset` (`view.ctx_x`), `ds.group_gap` (16) apart with the separator at the
centre of each gap (`view.ctx_rule_x`), a label is `ds.label_gap` from its control, and every group, the framed pixel-perfect chip included, is the 24-point control height `ds.bar_pad_y` from the bar's top and bottom: the host draws a button in exactly its rectangle and the minimum control size is the slot, so the node is the slot, not the 20 point visual of Compact (WG-6861). The options of the other tools are not restated (ledger of WG-6729). The Brush size and Ink controls (ids 200 and 201) are drawn disabled in this version (WG-6872): no definition changes the brush size or the ink of the tool settings from them, so a click would have no route (route table of `architecture/runtime.md` section 2.2a); Symmetry X and Pixel-perfect (ids 202 and 203) are routed by `ws.pixel_edit.chip_click`.

```noema view.context_bar
def view.pencil_options :: app_state -> bool.
view.pencil_options(State) := ws.pixel_edit.active_slot(State) == 7.

def view.context_rect :: i32 -> ui.rect.
view.context_rect(W) := Rect(0, shell.ref_menu_bar_h, W, shell.ref_context_bar_h).

def view.divider_node :: int -> i32 -> int -> ui.node.
view.divider_node(T, W, X) := view.bar_rule(T, view.context_rect(W), X).

def view.control_y :: int.
view.control_y := shell.ref_menu_bar_h + ds.bar_pad_y.

def view.ctx_w :: int -> int.
view.ctx_w(G) := array.at([ 52, 124, 120, 124, 134 ], G).

def view.ctx_x :: int -> int.
view.ctx_x(G) :=
    ds.content_inset + G * ds.group_gap
    + ( G > 0 -> view.ctx_w(0) ; 0 ) + ( G > 1 -> view.ctx_w(1) ; 0 ) + ( G > 2 -> view.ctx_w(2) ; 0 ) + ( G > 3 -> view.ctx_w(3) ; 0 ).

def view.ctx_rule_x :: int -> int.
view.ctx_rule_x(G) := view.ctx_x(G) - ds.group_gap / 2.

def view.ctx_rect :: int -> ui.rect.
view.ctx_rect(G) := Rect(view.ctx_x(G), view.control_y, view.ctx_w(G), ds.control_slot_h).

def view.preset_group :: app_state -> ui.node.
view.preset_group(State) :=
    T is ds.theme_id(State),
    K is ws.pixel_edit.active_slot(State),
    Group(view.ctx_rect(0), view.label("Tool preset"),
          [ FaceButton(At(Name("tool-preset"), NoKey(), Auto(), 204), view.ctx_rect(0), view.label("Tool preset"),
                       Face(PicGlyph(str.concat("ui:tool.", view.tool_serial(K)), ds.glyph.of(ws.pixel_edit.slot_glyph(K))),
                            Text("", ds.size.body, Proportional(), theme.text_primary(T)), false, Chevron()),
                       false, false, help.tip(204), help.text(204)) ]).

def view.brush_group :: app_state -> ui.node.
view.brush_group(State) :=
    T is ds.theme_id(State),
    X is view.ctx_x(1),
    Group(view.ctx_rect(1), view.label("Brush size"),
          [ view.text(X, view.control_y, 64, ds.control_slot_h, "Brush Size", ds.size.body, Proportional(), theme.text_secondary(T), Start())
          , Spin(At(Name("brush-size"), NoKey(), Auto(), 200), Rect(X + 64 + ds.label_gap, view.control_y, 56, ds.control_slot_h), view.label("Brush size"), 1, 1, 64, 1, false, help.tip(200), help.text(200)) ]).

def view.ink_group :: app_state -> ui.node.
view.ink_group(State) :=
    T is ds.theme_id(State),
    X is view.ctx_x(2),
    Group(view.ctx_rect(2), view.label("Ink"),
          [ view.text(X, view.control_y, 24, ds.control_slot_h, "Ink", ds.size.body, Proportional(), theme.text_secondary(T), Start())
          , Dropdown(At(Name("ink"), NoKey(), Auto(), 201), Rect(X + 24 + ds.label_gap, view.control_y, view.ctx_w(2) - 24 - ds.label_gap, ds.control_slot_h), view.label("Ink"),
                     view.face(view.pic("ui:glyph.drop", ds.ui_glyph.drop), "Ink", theme.text_primary(T), Chevron()),
                     [ view.choice("Ink", view.face(view.pic("ui:glyph.drop", ds.ui_glyph.drop), "Ink", theme.text_primary(T), NoTrail()), true) ],
                     0, false, help.tip(201), help.text(201)) ]).

def view.symmetry_options :: ui.color -> array(ui.choice_item).
view.symmetry_options(C) :=
    [ view.choice("Symmetry off", view.face(view.pic("ui:glyph.symmetry", ds.ui_glyph.symmetry), "Symmetry off", C, NoTrail()), true)
    , view.choice("Symmetry X", view.face(view.pic("ui:glyph.symmetry", ds.ui_glyph.symmetry), "Symmetry X", C, NoTrail()), true) ].

def view.symmetry_group :: app_state -> ui.node.
view.symmetry_group(State) :=
    T is ds.theme_id(State),
    On is ws.pixel_edit.symmetry_on(State),
    Group(view.ctx_rect(3), view.label("Symmetry"),
          array.concat([ Dropdown(At(Name("symmetry"), NoKey(), Auto(), 202), view.ctx_rect(3), view.label("Symmetry"),
                                  view.face(view.pic("ui:glyph.symmetry", ds.ui_glyph.symmetry), ( On -> "Symmetry X" ; "Symmetry off" ), theme.text_primary(T), Chevron()),
                                  view.symmetry_options(theme.text_primary(T)), ( On -> 1 ; 0 ), true, help.tip(202), help.text(202)) ],
                        ( On -> [ Border(view.ctx_rect(3), 1.0, theme.accent(T)) ] ; array.empty() ))).

def view.pixel_perfect_group :: app_state -> ui.node.
view.pixel_perfect_group(State) :=
    T is ds.theme_id(State),
    X is view.ctx_x(4),
    Group(view.ctx_rect(4), view.label("Pixel-perfect"),
          [ Panel(view.ctx_rect(4), theme.panel(T), theme.divider(T), 1.0, ds.radius.control)
          , Checkbox(At(Name("pixel-perfect"), NoKey(), Auto(), 203), Rect(X + ds.content_inset, view.control_y, view.ctx_w(4) - 2 * ds.content_inset, ds.control_slot_h), view.label("Pixel-Perfect"), ws.pixel_edit.pixel_perfect_on(State),
                     Text("Pixel-Perfect", ds.size.body, Proportional(), theme.text_primary(T)), true, help.tip(203), help.text(203)) ]).

def view.context_node :: app_state -> i32 -> int -> ui.node.
view.context_node(State, W, I) :=
    T is ds.theme_id(State),
    ( I == 0 -> Fill(view.context_rect(W), theme.raised(T))
    ; I == 1 -> view.bar_edge(T, view.context_rect(W))
    ; I == 2 -> view.preset_group(State)
    ; I == 3 -> view.divider_node(T, W, view.ctx_rule_x(1))
    ; I == 4 -> view.brush_group(State)
    ; I == 5 -> view.divider_node(T, W, view.ctx_rule_x(2))
    ; I == 6 -> view.ink_group(State)
    ; I == 7 -> view.divider_node(T, W, view.ctx_rule_x(3))
    ; I == 8 -> view.symmetry_group(State)
    ; view.divider_node(T, W, view.ctx_rule_x(4)) ).

def view.context_bar :: app_state -> i32 -> array(ui.node).
view.context_bar(State, W) :=
    array.concat(array.tabulate(( view.pencil_options(State) -> 10 ; 3 ), I, view.context_node(State, W, I)),
                 ( view.pencil_options(State) -> [ view.pixel_perfect_group(State) ] ; array.empty() )).

def view.context_bar_scope :: app_state -> i32 -> ui.node.
view.context_bar_scope(State, W) := Scoped(view.context_rect(W), At(Name("tool-options"), NoKey(), Auto(), 0), Toolbar(), view.label("Tool options"), view.context_bar(State, W)).
```

**`view_status_bar` (WG-6729).** `view.status_bar(State)` is the bar surface (`panel`, `(0, H - 24, W, 24)`) and the segments of `panel-registry.md` section 2 that the state answers, in the `small` text style
(`tokens.md` section 3.2), `text_secondary`: left, the application segment (`ui.statusbar.app_text`) and the tool segment (the name of the active tool); right, the selection segment and the MCP segment
(`ui.statusbar.mcp_text`), right aligned. The first segment starts on the window's left content line and the last ends on its right content line (`ds.content_inset`, `design-system/tokens.md` section 4.1, WG-6997). The slot of each segment is a fixed rectangle, because the view cannot measure text (ledger of WG-6729); a `Hint` node over each of the four segments gives it a tooltip and an explainer (`help.md` section 3, WG-6857); the document, cursor and jobs segments are not
restated (ledger of WG-6729).

```noema view.status_bar
def view.status_node :: app_state -> i32 -> i32 -> int -> ui.node.
view.status_node(State, W, H, I) :=
    T is ds.theme_id(State),
    Y is H - shell.ref_status_bar_h,
    ( I == 0 -> view.fill(0, Y, W, shell.ref_status_bar_h, theme.panel(T))
    ; I == 1 -> view.text(ds.content_inset, Y, 120, shell.ref_status_bar_h, ui.statusbar.app_text(State),
                          ds.size.small, Proportional(), theme.text_secondary(T), Start())
    ; I == 2 -> view.text(ds.content_inset + 120 + ds.space.l, Y, 300, shell.ref_status_bar_h, ws.pixel_edit.active_tool_name(State),
                          ds.size.small, Proportional(), theme.text_secondary(T), Start())
    ; I == 3 -> view.text(W - ds.content_inset - 360 - ds.space.l, Y, 240, shell.ref_status_bar_h, "No selection",
                          ds.size.small, Proportional(), theme.text_secondary(T), End())
    ; view.text(W - ds.content_inset - 120, Y, 120, shell.ref_status_bar_h, ui.statusbar.mcp_text(State),
                ds.size.small, Proportional(), theme.text_secondary(T), End()) ).

def view.status_hint :: i32 -> i32 -> int -> ui.node.
view.status_hint(W, H, J) :=
    Y is H - shell.ref_status_bar_h,
    ( J == 0 -> Hint(Rect(ds.content_inset, Y, 120, shell.ref_status_bar_h), view.label("Application status"), help.tip(71000), help.text(71000))
    ; J == 1 -> Hint(Rect(ds.content_inset + 120 + ds.space.l, Y, 300, shell.ref_status_bar_h), view.label("Active tool"), help.tip(71001), help.text(71001))
    ; J == 2 -> Hint(Rect(W - ds.content_inset - 360 - ds.space.l, Y, 240, shell.ref_status_bar_h), view.label("Selection"), help.tip(71002), help.text(71002))
    ; Hint(Rect(W - ds.content_inset - 120, Y, 120, shell.ref_status_bar_h), view.label("Agent access"), help.tip(71003), help.text(71003)) ).

def view.status_bar :: app_state -> i32 -> i32 -> array(ui.node).
view.status_bar(State, W, H) :=
    array.concat(array.concat(array.tabulate(5, I, view.status_node(State, W, H, I)),
                              [ view.bar_top_edge(ds.theme_id(State), view.status_rect(W, H)) ]),
                 array.tabulate(4, J, view.status_hint(W, H, J))).
```

**Panel bodies (WG-6736).** `view.panels(State, W, H)` draws, over the group surfaces of `view.dock`, the body of the active tab of each dock group of `preset(pixel_edit)` (`view.tab_active`: `TabGroup::active` of the group in the live tree, set by `cmd:workspace.select_tab`, 0 when the tree has no such group; a tab whose panel the view does not draw yet shows `view.panel_stub`, its title and the sentence "This panel is not drawn in this version.", WG-6872): the palettes (group 0,
`panels/palettes.md` section 7; its second tab, Tilesets, is a stub), the brushes (group 1, a stub), the viewport (group 2, `viewport/state.md` section 10), the timeline (group 3, `panels/animation-timeline.md`
section 7; the layer list of the workspace, ADR-1648) and the properties inspector (group 4, `panels/properties-inspector.md` section 7). The body of group `K` is the rectangle inside the 1-point border of the group and below its tab strip:
`view.body_x`, `view.body_y`, `view.body_w` and `view.body_h`. The panels read the active document and its sprite through the three definitions below. They follow the chain the state model states: the
active document is `SessionState.active_document` (`documents-and-fullscreen.md` section 2); its `OpenDocument` names the branch it is on (`state-model.md`); the `BranchDef` of that branch in
`ProjectState.branches` names the project (`persistence/revisions-branches.md`, `BranchDef.project`); the `Document` is the one of that project with the document's id. A document that holds no sprite shows the
panels' no-sprite texts, as no document does; a document with several sprites shows its active sprite, `SessionState.active[D].sprite` (ADR-1163; `architecture/state-model.md` section 2.3), which holds the first sprite in id order until a command sets another one. `view.active_layer` and `view.active_frame` read the layer and the frame of that entry (`view.active_entry`), each `None` when the id is not in the active sprite; `view.active_target` is the active layer as a `Layer` target. The primary selected item is
`UiState.selection_primary` of the active document (`interactions/selection-commands.md` section 1, ADR-0027): the interactive actor's primary. `view.int_text` writes a non-negative integer in decimal.

```noema view.panel_helpers
def view.int_text :: int -> str.
view.int_text(N) := int.to_text(N).

def view.id_key :: id(layer) -> ui.key.
view.id_key(L) := case(L, [ Id(Hi, Lo) => KeyText(str.concat(str.concat(u64.to_text(Hi), "."), u64.to_text(Lo))) ]).

def view.project_has :: app_state -> id(project) -> id(document) -> option(document).
view.project_has(State, P, D) :=
    case(project.lookup(State, P), [ None() => None(), Some(Pr) => map.find(documents(Pr), D) ]).

def view.branch_document :: app_state -> id(document) -> id(branch) -> option(document).
view.branch_document(State, D, B) :=
    case(map.find(defs(branches(project(State))), B), [ None() => None(), Some(Def) => view.project_has(State, project(Def), D) ]).

def view.open_document :: app_state -> option(document).
view.open_document(State) :=
    case(active_document(session(State)),
         [ None() => None()
         , Some(D) => case(open_document.lookup(State, D),
                           [ None() => None()
                           , Some(Od) => view.branch_document(State, D, branch(Od)) ]) ]).

def view.active_sprite :: app_state -> option(sprite).
view.active_sprite(State) :=
    case(view.open_document(State),
         [ None() => None()
         , Some(Doc) => view.active_sprite_of(State, Doc) ]).

def view.active_sprite_of :: app_state -> document -> option(sprite).
view.active_sprite_of(State, Doc) :=
    case(map.find(active(session(State)), id(Doc)),
         [ None() => None()
         , Some(A) => case(sprite(A), [ None() => None(), Some(Sp) => map.find(sprites(Doc), Sp) ]) ]).

def view.active_entry :: app_state -> option(active_selection).
view.active_entry(State) :=
    case(view.open_document(State),
         [ None() => None()
         , Some(Doc) => map.find(active(session(State)), id(Doc)) ]).

def view.active_layer :: app_state -> option(id(layer)).
view.active_layer(State) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(Sp) => case(view.active_entry(State),
                            [ None() => None()
                            , Some(E) => case(layer(E),
                                              [ None() => None()
                                              , Some(L) => ( map.has(layers(Sp), L) -> Some(L) ; None() ) ]) ]) ]).

def view.active_frame :: app_state -> option(id(frame)).
view.active_frame(State) :=
    case(view.active_sprite(State),
         [ None() => None()
         , Some(Sp) => case(view.active_entry(State),
                            [ None() => None()
                            , Some(E) => case(frame(E),
                                              [ None() => None()
                                              , Some(F) => ( map.has(frames(Sp), F) -> Some(F) ; None() ) ]) ]) ]).

def view.active_target :: app_state -> option(selection_target).
view.active_target(State) :=
    case(view.active_layer(State), [ None() => None(), Some(L) => Some(Layer(L)) ]).

def view.primary_target :: app_state -> option(selection_target).
view.primary_target(State) :=
    case(active_document(session(State)),
         [ None() => None()
         , Some(D) => map.find(selection_primary(ui(State)), D) ]).

def view.toolbar_h :: int.
view.toolbar_h := ds.control_slot_h + 2 * ds.bar_pad_y.

def view.no_nodes :: array(ui.node).
view.no_nodes := array.empty().

def view.no_menu_items :: array(ui.menu_item).
view.no_menu_items := array.empty().

def view.toolbar_more_w :: int.
view.toolbar_more_w := ds.control_slot_h.

def view.toolbar_more_node :: ui.at -> int -> int -> str -> ui.color -> bool -> array(ui.choice_item) -> ui.node.
view.toolbar_more_node(Ad, X, Y, Tip, C, Enabled, Items) :=
    Dropdown(Ad, Rect(X, Y, view.toolbar_more_w, ds.control_slot_h), view.label("More controls"),
             view.face_icon(view.pic("ui:glyph.toolbar_more", ds.ui_glyph.toolbar_more), C, NoTrail()), Items, 0, Enabled, Tip, Tip).

def view.toolbar_more :: ui.at -> int -> int -> str -> ui.color -> bool -> array(ui.choice_item) -> array(ui.node).
view.toolbar_more(Ad, X, Y, Tip, C, Enabled, Items) := ( array.len(Items) > 0 -> [ view.toolbar_more_node(Ad, X, Y, Tip, C, Enabled, Items) ] ; view.no_nodes ).

def view.body_x :: int -> int -> int.
view.body_x(W, K) := preset.pixel_edit.frame_x(W, K) + 1.

def view.layout_fit :: app_state -> int.
view.layout_fit(State) := case(view.active_sprite(State), [ None() => view.timeline_fit_none, Some(S) => view.timeline_fit(S) ]).

def view.body_y :: int -> int -> int -> int.
view.body_y(H, Fit, K) := preset.pixel_edit.frame_y(H, Fit, K) + 1 + shell.ref_tab_strip_h + ( K == 2 -> view.toolbar_h ; 0 ).

def view.side_body_y :: int -> int -> int.
view.side_body_y(H, K) := preset.pixel_edit.side_frame_y(H, K) + 1 + shell.ref_tab_strip_h.

def view.body_w :: int -> int -> int.
view.body_w(W, K) := preset.pixel_edit.frame_w(W, K) - 2.

def view.body_h :: int -> int -> int -> int.
view.body_h(H, Fit, K) := preset.pixel_edit.frame_h(H, Fit, K) - 2 - shell.ref_tab_strip_h - ( K == 2 -> view.toolbar_h ; 0 ).

def view.side_body_h :: int -> int -> int.
view.side_body_h(H, K) := preset.pixel_edit.side_frame_h(H, K) - 2 - shell.ref_tab_strip_h.

def view.title_node :: int -> int -> int -> int -> str -> ui.node.
view.title_node(T, X, Y, W, Title) :=
    view.text(X + ds.space.m, Y, W - 2 * ds.space.m, panel.header_h, Title, ds.size.body, Proportional(), theme.text_primary(T), Start()).

def view.empty_node :: int -> int -> int -> int -> int -> str -> ui.node.
view.empty_node(T, X, Y, W, H, Message) :=
    view.text(X, Y, W, H, Message, ds.size.body, Proportional(), theme.text_secondary(T), Center()).
```

```noema view.panels
def view.panel_stub :: app_state -> i32 -> i32 -> int -> str -> str -> array(ui.node).
view.panel_stub(State, W, H, K, Title, Message) :=
    array.tabulate(2, I,
                   ( I == 0 -> view.title_node(ds.theme_id(State), view.body_x(W, K), view.side_body_y(H, K), view.body_w(W, K), Title)
                   ; view.empty_node(ds.theme_id(State), view.body_x(W, K), view.side_body_y(H, K) + panel.header_h, view.body_w(W, K),
                                     view.side_body_h(H, K) - panel.header_h, Message) )).

def view.panels :: app_state -> i32 -> i32 -> array(ui.node).
view.panels(State, W, H) :=
    array.concat(array.concat(array.concat(array.concat(view.panel_nodes(State, W, H, 0), view.panel_nodes(State, W, H, 1)), view.viewport(State, W, H)),
                      view.timeline(State, W, H)), view.panel_nodes(State, W, H, 4)).

def view.panel_nodes :: app_state -> i32 -> i32 -> int -> array(ui.node).
view.panel_nodes(State, W, H, K) :=
    ( K == 0 -> ( view.tab_active(State, 0) == 0 -> view.palettes(State, W, H)
                ; view.panel_stub(State, W, H, 0, "Tilesets", "This panel is not drawn in this version.") )
    ; K == 1 -> view.panel_stub(State, W, H, 1, "Brushes", "This panel is not drawn in this version.")
    ; K == 2 -> view.canvas_nodes(State, W, H)
    ; K == 3 -> view.timeline(State, W, H)
    ; ( view.tab_active(State, 4) == 0 -> view.properties(State, W, H)
      ; view.panel_stub(State, W, H, 4, "Selection properties", "This panel is not drawn in this version.") ) ).

def view.body_rect :: i32 -> i32 -> int -> int -> ui.rect.
view.body_rect(W, H, Fit, K) := Rect(view.body_x(W, K), view.body_y(H, Fit, K), view.body_w(W, K), view.body_h(H, Fit, K)).

def view.side_body_rect :: i32 -> i32 -> int -> ui.rect.
view.side_body_rect(W, H, K) := Rect(view.body_x(W, K), view.side_body_y(H, K), view.body_w(W, K), view.side_body_h(H, K)).
```

**What a drag recomputes (WG-6874).** A pointer move over the canvas changes only the interaction of `ui` and the canvas composites of `derived`, and only the canvas body (dock group 2) and the
zoom label read them. `view.still(S)` is `S` with the interaction `Idle()` and an empty derived store, so it is the *same* value (Noema `std.ui.lazy`: equal scalars, the same shared parts) from
one move to the next; the dock, the bodies of groups 0, 1, 3 and 4, and the tool strip, context bar, status bar and menu bar (`view.chrome_of`) are `ui.lazy` of it with the window size as
leading arguments, so the Rust target recomputes them only when the project, the session or the rest of `ui` changes, or the size does. `ui.lazy(F, A)` is `F(A)`, so the frame is the same
value as without it; the rule this relies on is that no view outside the canvas body and the zoom label reads the interaction or the derived store, and a view that comes to read either belongs
with them, outside the `ui.lazy`.

**Each panel body is a clip region (WG-6861).** `view.panel_clips(Win, W, H)` draws the body of dock group `K` as one `Clip` node over `view.body_rect(W, H, K)` holding the nodes of `view.panel_nodes` (with the drafts of
`view.with_drafts`), so that what a panel draws never reaches over its neighbour, and a control that does not fit its panel is a node outside its `Clip`, which the layout rule of section 7.1 and the host's `expect layout`
name. `view.panels` stays the unclipped nodes of the five bodies, which the per-panel definitions and their checks read. The zoom label of the viewport is not a panel body node: it sits in the tab strip of the viewport group above the body, so it is drawn by `view.shell_nodes` outside the body `Clip` (`view.zoom_nodes`, `viewport/state.md` section 10).

**`view_menus` and the menu bar (WG-6729).** `view.menus(State)` is the 18 top-level menus in the order of `window-and-chrome.md` section 5, each `Menu(title, items)` with the items of its table
(`menu.title`, `menu.items` of `menus-file-edit-view-image-layer-select.md` section 0 and of each menu's section), their enabled and checked states evaluated over `State` by the predicates of
`menus-predicates.md` section 2. `view.menu_bar(State)` is the surface of the bar (its own token `menu_bar`, `(0, 0, W, 24)`), its `divider` edge on the bottom row (`view.bar_edge`) and the `MenuBar` node over the title row `view.menu_titles_rect`: `ds.menu_title_inset_y` (2) inside the bar's top and its edge, starting `ds.menu_title_gap` (4) from the window's left edge; the host draws the titles and the open menu, each title a rounded box the height of the title row, padded by `Controls.pad_x` (`ds.content_inset`), the frame's item spacing (`ds.menu_title_gap`) apart, filled with `menu_hover` when hovered and with `selection_bg` when its menu is open (`design-system/chrome.md` section 4.1, WG-6997).

**The document info row is pending layout (ADR-1646, WG-6898).** The reference draws it as a row of its own above the menu bar. In this fixed-coordinate form it is drawn in the right `view.info_w` points of the menu bar row (window 1366 or wider), its last text ending on the window's right content line `ds.content_inset` (`design-system/tokens.md` section 4.1, WG-6997); it becomes a separate row when WG-6874's layout (C2a) replaces the fixed rectangles.

```noema view.menus
def view.menus :: app_state -> array(ui.menu).
view.menus(State) :=
    [ Menu(Name("file"), menu.title(0), menu.items(State, 0), help.tip(90000), help.text(90000))
    , Menu(Name("edit"), menu.title(1), menu.items(State, 1), help.tip(90001), help.text(90001))
    , Menu(Name("view"), menu.title(2), menu.items(State, 2), help.tip(90002), help.text(90002))
    , Menu(Name("image"), menu.title(3), menu.items(State, 3), help.tip(90003), help.text(90003))
    , Menu(Name("layer"), menu.title(4), menu.items(State, 4), help.tip(90004), help.text(90004))
    , Menu(Name("select"), menu.title(5), menu.items(State, 5), help.tip(90005), help.text(90005))
    , Menu(Name("sprite"), menu.title(6), menu.items(State, 6), help.tip(90006), help.text(90006))
    , Menu(Name("generate"), menu.title(7), menu.items(State, 7), help.tip(90007), help.text(90007))
    , Menu(Name("geometry"), menu.title(8), menu.items(State, 8), help.tip(90008), help.text(90008))
    , Menu(Name("three-d"), menu.title(9), menu.items(State, 9), help.tip(90009), help.text(90009))
    , Menu(Name("rig"), menu.title(10), menu.items(State, 10), help.tip(90010), help.text(90010))
    , Menu(Name("animation"), menu.title(11), menu.items(State, 11), help.tip(90011), help.text(90011))
    , Menu(Name("physics"), menu.title(12), menu.items(State, 12), help.tip(90012), help.text(90012))
    , Menu(Name("scene"), menu.title(13), menu.items(State, 13), help.tip(90013), help.text(90013))
    , Menu(Name("tools"), menu.title(14), menu.items(State, 14), help.tip(90014), help.text(90014))
    , Menu(Name("window"), menu.title(15), menu.items(State, 15), help.tip(90015), help.text(90015))
    , Menu(Name("settings"), menu.title(16), menu.items(State, 16), help.tip(90016), help.text(90016))
    , Menu(Name("help"), menu.title(17), menu.items(State, 17), help.tip(90017), help.text(90017)) ].

def view.info_w :: i32 -> int.
view.info_w(W) := ( W >= 1366 -> 358 + ds.content_inset ; 0 ).

def view.menu_bar :: app_state -> i32 -> array(ui.node).
view.menu_bar(State, W) :=
    [ view.fill(0, 0, W, shell.ref_menu_bar_h, theme.menu_bar(ds.theme_id(State)))
    , view.bar_edge(ds.theme_id(State), Rect(0, 0, W, shell.ref_menu_bar_h))
    , MenuBar(view.menu_titles_rect(W), view.menus(State)) ].

def view.menu_titles_rect :: i32 -> ui.rect.
view.menu_titles_rect(W) :=
    Rect(ds.menu_title_gap, ds.menu_title_inset_y, W - view.info_w(W) - ds.menu_title_gap,
         shell.ref_menu_bar_h - 1 - 2 * ds.menu_title_inset_y).

def view.info_name :: app_state -> str.
view.info_name(State) := case(view.active_sprite(State), [ None() => "No document", Some(S) => case(name(S), [ SpriteName(N) => N ]) ]).

def view.info_size :: app_state -> str.
view.info_size(State) :=
    case(view.active_sprite(State),
         [ None() => ""
         , Some(S) => str.concat(str.concat(view.int_text(width(size(S))), " × "), view.int_text(height(size(S)))) ]).

def view.info_frames :: app_state -> str.
view.info_frames(State) :=
    case(view.active_sprite(State),
         [ None() => ""
         , Some(S) => str.concat(view.int_text(array.len(frame_order(S))), ( array.len(frame_order(S)) == 1 -> " frame" ; " frames" )) ]).

def view.info_node :: app_state -> i32 -> int -> ui.node.
view.info_node(State, W, I) :=
    T is ds.theme_id(State),
    X is W - view.info_w(W),
    ( I == 0 -> GlyphIcon(Rect(X + 4, 4, 16, 16), ds.ui_glyph.app, 0)
    ; I == 1 -> view.text(X + 24, 0, 52, shell.ref_menu_bar_h, "Eidovra", ds.size.body, Strong(), theme.text_primary(T), Start())
    ; I == 2 -> view.bar_rule(T, view.info_rect(W), X + 80)
    ; I == 3 -> Panel(Rect(X + 88, 8, 8, 8), ( menu.pred.document_dirty(State) -> theme.accent(T) ; theme.text_disabled(T) ),
                      ( menu.pred.document_dirty(State) -> theme.accent(T) ; theme.text_disabled(T) ), 0.0, ds.radius.control)
    ; I == 4 -> view.text(X + 100, 0, 124, shell.ref_menu_bar_h, view.clip_text(view.info_name(State), 18), ds.size.body, Proportional(), theme.text_primary(T), Start())
    ; I == 5 -> view.text(X + 226, 0, 8, shell.ref_menu_bar_h, "•", ds.size.body, Proportional(), theme.text_secondary(T), Center())
    ; I == 6 -> view.text(X + 236, 0, 54, shell.ref_menu_bar_h, view.info_size(State), ds.size.body, Proportional(), theme.text_secondary(T), Start())
    ; I == 7 -> view.text(X + 292, 0, 8, shell.ref_menu_bar_h, "•", ds.size.body, Proportional(), theme.text_secondary(T), Center())
    ; view.text(X + 302, 0, 56, shell.ref_menu_bar_h, view.info_frames(State), ds.size.body, Proportional(), theme.text_secondary(T), Start()) ).

def view.info_rect :: i32 -> ui.rect.
view.info_rect(W) := Rect(W - view.info_w(W), 0, view.info_w(W), shell.ref_menu_bar_h).

def view.info :: app_state -> i32 -> array(ui.node).
view.info(State, W) :=
    ( W >= 1366 -> [ Group(view.info_rect(W), view.label("Document"),
                           array.tabulate(9, I, view.info_node(State, W, I))) ]
                 ; array.empty() ).
```

**`app.view` (WG-6729).** The application root `app.view :: app_state -> i32 -> i32 -> ui.frame` is the frame of the window: the `std.ui.Style` of `build_style` (`design-system/egui-mapping.md`, `ds.style`), the
`app_background` colour, the nodes below and the window title (`window-and-chrome.md` section 2.1). **The window size is an input** (owner decision of 2026-12-11, WG-6729): the second and third arguments are the width
and the height of the window in logical points, which the host gives with each call; `AppState` never holds a size and the specification has no resize command, so the frame is a function of the state and of the size. The nodes are
drawn in order, later over earlier (`std.ui.Frame`): the window background, the dock (`view.dock`), the panel bodies (`view.panels`), the tool strip, the context bar, the status bar and the menu bar. A frame is fully positioned: every node carries its rectangle
in points, computed from `W` and `H` by the definitions of the sections cited above, so the host draws and holds no layout. The theme, the density and the scale are those of `UiState.prefs` (ADR-1162); the layout itself uses the
reference metric set (`types-constants.md` section 9.1a). The rectangles of the five dock groups at 1920 x 1080 are the worked example of `workspaces/pixel-edit.md` section 2. `array.concat` joins the node arrays,
and `view.with_drafts` shows the draft of each `Field` and `Number` of the workspace (`UiTransient.form`, `runtime.md` section 2.2) in place of its stored value, since the host draws the value the frame gives (ledger WG-6784); `view.fill`, `view.stroke` and `view.text` build a `Fill`, a 1-point `Border` and a `Text` node of a rectangle `(X, Y, W, H)`; `view.label` is the `Label` of the first byte and the rest of a non-empty text (`std.ui.Label` is not empty by construction); the counts are written by `int.to_text`.

```noema app.view
def view.background :: app_state -> i32 -> i32 -> array(ui.node).
view.background(State, W, H) :=
    array.tabulate(1, I, view.fill(0, 0, W, H, theme.app_background(ds.theme_id(State)))).

def view.nodes :: app_state -> i32 -> i32 -> array(ui.node).
view.nodes(State, W, H) :=
    array.concat(array.concat(array.concat(array.concat(array.concat(array.concat(array.concat(view.background(State, W, H), view.dock(State, W, H)),
                                                                      view.panels(State, W, H)), view.tool_strip(State, H)),
                                           view.context_bar(State, W)), view.status_bar(State, W, H)), view.menu_bar(State, W)), view.info(State, W)).

def view.still :: app_state -> app_state.
view.still(S) := AppState(project(S), session(S), ui_state.with_interaction(ui(S), Idle()), derived_store.initial(policy(derived(S)))).

def view.panel_of :: i32 -> i32 -> int -> app_state -> array(ui.node).
view.panel_of(W, H, K, S) := view.panel_nodes(S, W, H, K).

def view.panel_body :: app_state -> i32 -> i32 -> int -> array(ui.node).
view.panel_body(S, W, H, K) := ( K == 2 -> view.panel_nodes(S, W, H, K) ; ui.lazy(view.panel_of(W, H, K), view.still(S)) ).

def view.panel_clip :: app_window -> i32 -> i32 -> int -> ui.node.
view.panel_clip(Win, W, H, K) := Clip(view.body_rect(W, H, view.layout_fit(app(Win)), K), view.with_drafts(Win, view.panel_body(app(Win), W, H, K))).

def view.panel_scoped :: ui.rect -> ui.at -> str -> ui.node -> ui.node.
view.panel_scoped(R, Ad, Title, Body) := Scoped(R, Ad, Panel(), view.label(Title), [ Body ]).

def view.panel_scope_0 :: app_window -> i32 -> i32 -> ui.node.
view.panel_scope_0(Win, W, H) :=
    ( view.tab_active(app(Win), 0) == 0 -> view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 0), At(Name("palettes"), NoKey(), Auto(), 0), "Palettes", view.panel_clip(Win, W, H, 0))
    ; view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 0), At(Name("tilesets"), NoKey(), Auto(), 0), "Tilesets", view.panel_clip(Win, W, H, 0)) ).

def view.panel_scope_4 :: app_window -> i32 -> i32 -> ui.node.
view.panel_scope_4(Win, W, H) :=
    ( view.tab_active(app(Win), 4) == 0 -> view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 4), At(Name("properties"), NoKey(), Auto(), 0), "Properties", view.panel_clip(Win, W, H, 4))
    ; view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 4), At(Name("selection-properties"), NoKey(), Auto(), 0), "Selection properties", view.panel_clip(Win, W, H, 4)) ).

def view.panel_clips :: app_window -> i32 -> i32 -> array(ui.node).
view.panel_clips(Win, W, H) :=
    [ view.panel_scope_0(Win, W, H)
    , view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 1), At(Name("brushes"), NoKey(), Auto(), 0), "Brushes", view.panel_clip(Win, W, H, 1))
    , view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 2), At(Name("viewport"), NoKey(), Auto(), 0), "Viewport", view.panel_clip(Win, W, H, 2))
    , view.panel_scoped(view.body_rect(W, H, view.layout_fit(app(Win)), 3), At(Name("timeline"), NoKey(), Auto(), 0), "Timeline", view.panel_clip(Win, W, H, 3))
    , view.panel_scope_4(Win, W, H) ].

def view.dock_of :: i32 -> i32 -> app_state -> array(ui.node).
view.dock_of(W, H, S) := view.dock(S, W, H).

def view.chrome_of :: i32 -> i32 -> app_state -> array(ui.node).
view.chrome_of(W, H, S) :=
    array.concat(array.concat(array.concat([ view.tool_strip_scope(S, H) ], [ view.context_bar_scope(S, W) ]), view.status_bar(S, W, H)), view.menu_bar(S, W)).

def view.shell_nodes :: app_window -> i32 -> i32 -> array(ui.node).
view.shell_nodes(Win, W, H) :=
    Still is view.still(app(Win)),
    array.concat(array.concat(array.concat(array.concat(view.background(app(Win), W, H), ui.lazy(view.dock_of(W, H), Still)),
                                           view.panel_clips(Win, W, H)), view.zoom_nodes(app(Win), W, H)),
                 array.concat(ui.lazy(view.chrome_of(W, H), Still), view.info(app(Win), W))).

def view.with_draft :: app_window -> ui.node -> ui.node.
view.with_draft(Win, N) :=
    case(N, [ Field(Ad, R, L, V, Tp, Hp) => Field(Ad, R, L, app.form_text(Win, view.at_id(Ad), V), Tp, Hp)
            , Number(Ad, R, L, V, Lo, Hi, Tp, Hp) => Number(Ad, R, L, app.form_int(Win, view.at_id(Ad), V), Lo, Hi, Tp, Hp)
            , _ => N ]).

def view.at_id :: ui.at -> u32.
view.at_id(Ad) := case(Ad, [ Mk(_, _, _, Id) => Id ]).

def view.with_drafts :: app_window -> array(ui.node) -> array(ui.node).
view.with_drafts(Win, Ns) := array.map(Ns, N => view.with_draft(Win, N)).

def app.view :: app_window -> i32 -> i32 -> ui.frame.
app.view(Win, W, H) :=
    Frame(ds.style(app(Win)), theme.app_background(ds.theme_id(app(Win))),
          array.concat(view.with_drafts(Win, view.shell_nodes(Win, W, H)), view.modals(Win, W, H)), view.title(app(Win)), array.empty()).
```

**Element addresses (WG-7001, Noema `docs/design/ui-addressing.md`).** Every interactive node and every menu carries an `At(Name(..), Key, Role, id)`: the name says what the element is (`visibility`, `zoom-out`, `new-layer`), never where it sits or which number it has, and the numeric `id` stays the routing id of `runtime.md` section 2.2a. The names are literals: a helper that builds a node takes the `ui.name` as a parameter and its caller writes the literal (`view.modal_button(Win, Name("cancel"), ..)`). A family of like elements gets one name and a key, never one name per number: the tools are `tool#'pencil'` (`KeyText` of the tool's serial name), the dock tabs `tab#'Layers'`, the layer rows of the timeline `timeline/layer#ID` (`view.id_key`, the two parts of the layer's id as text), the palette swatches `swatch#N`, the timeline cels `cel#ID` (the frame's id). A row holds its own controls as its children (`timeline/layer#ID/eye`): the layer row of the timeline is a `Region`, and its cels `cel#ID` are keyed by the frame's id (`view.frame_key`). Every panel body, the tool strip (`tool-strip`), the context bar (`tool-options`), the viewport toolbar (`viewport-toolbar`), each dock group (`dock-group#K`) and each dialog (`dialog`, `new-project`, `new-sprite`) is wrapped in a `Scoped`, so a name is unique inside its scope: `Cancel` is `new-sprite/cancel` and `new-project/cancel`. A menu is named by its header (`file`, `three-d`), an entry by the row of its table (`ui:menu.file.close_document` is `file/close-document`), a submenu entry by its label (`view/zoom-levels/zoom-level-2`). The layout rule below reads through `Region` and `Scoped` (`view.leaves`), so a control inside a row is held to it as before. The frame declares no key bindings yet (`bindings` is the empty array); the chords of the menu rows are on the rows.

**The layout rule (WG-6861, REQ-UI-112).** One rule says when a frame is laid out: it is defined once, here, and every panel and workspace is held to it by the same definitions.
A node *takes space* when it is a `Text`, a control (`Button`, `IconButton`, `GlyphButton`, `Number`, `Field`) or a `Canvas` (a `CellButton`, like a `FaceButton`, is a leaf that `view.leaves` returns as it is; the host's layout check, `expect layout`, treats it as a control for overlap and window bounds and exempts it from the minimum size, because it is exactly its rectangle, the interior of a grid cell, WG-7007); a `Fill`, a `Border`, an icon and a `Hint` are decoration and lie under or over what takes space, so
they are not compared. A frame is **clear** when (1) no two nodes that take space share area, (2) every `Button`, `Number` and `Field` is at least the minimum control size, `ds.control_slot_h` (24) points wide and high,
which is `interact_size` of the style (`design-system/egui-mapping.md` section 5) at the reference scale, (3) every node that takes space lies inside the body of the panel that draws it (`view.body_rect`) and inside the window, and
(4) every *line* (a `Fill` one point thick in one direction, a `Border`, a `Line`) lies inside the rectangle of what it belongs to: a line of a bar inside the bar
(`view.context_rect`, `view.status_rect`, `view.strip_rect`, `view.info_rect`), a line of a panel inside its body, so no separator or edge can reach into a neighbour (WG-6995). The
host draws a node in exactly its rectangle and never grows it to a minimum (`std.ui`, the minimum control size is a metric the program reads), so a node below the minimum is a defect of the view that the host names and
that this rule finds, and a view that relied on the host to enlarge it overlapped its neighbour on screen. An `IconButton`, a `GlyphButton` and a `Canvas` are exactly their rectangle and have no minimum (a swatch of the palette is
a `GlyphButton` of the pitch of its grid). `view.tree_clear_in(State, W, H)` is the rule over the whole tree of the window, the five panel bodies, the dock, the tool strip, the context bar, the status bar and the menu bar,
and holds at 1920 x 1080, 1366 x 768 and 1024 x 640 (AC-UI-112.1); a new panel or workspace is covered by it with no definition of its own. The build check `tools/layout_check.py` runs the same rule on the emitted application
through the host's `expect layout` (the unclipped nodes of a panel are findings of the host as nodes outside their `Clip`; a line outside its `Group`, `Region` or `Clip`,
or, with none, outside the surface it is drawn on, is a host `line-outside` finding, WG-6995).

```noema view.layout
def view.takes_space :: ui.node -> bool.
view.takes_space(Node) :=
    case(Node, [ Text(_, _, _, _) => true, Button(_, _, _, _, _, _, _, _) => true, IconButton(_, _, _, _, _, _, _, _) => true
               , GlyphButton(_, _, _, _, _, _, _, _) => true, Number(_, _, _, _, _, _, _, _) => true, Field(_, _, _, _, _, _) => true
               , Canvas(_, _, _, _, _, _, _, _, _, _) => true, _ => false ]).

def view.node_rect :: ui.node -> ui.rect.
view.node_rect(Node) :=
    case(Node, [ Text(R, _, _, _) => R, Button(_, R, _, _, _, _, _, _) => R, IconButton(_, R, _, _, _, _, _, _) => R
               , GlyphButton(_, R, _, _, _, _, _, _) => R, Number(_, R, _, _, _, _, _, _) => R, Field(_, R, _, _, _, _) => R
               , Canvas(_, R, _, _, _, _, _, _, _, _) => R, _ => Rect(0, 0, 0, 0) ]).

def view.rects_overlap :: ui.rect -> ui.rect -> bool.
view.rects_overlap(A, B) :=
    case(A, [ Mk(Ax, Ay, Aw, Ah) =>
              case(B, [ Mk(Bx, By, Bw, Bh) =>
                        ( Aw > 0 and Ah > 0 and Bw > 0 and Bh > 0 and Ax < Bx + Bw and Bx < Ax + Aw and Ay < By + Bh and By < Ay + Ah -> true ; false ) ]) ]).

def view.rect_inside :: ui.rect -> ui.rect -> bool.
view.rect_inside(In, Out) :=
    case(In, [ Mk(Ix, Iy, Iw, Ih) =>
               case(Out, [ Mk(Ox, Oy, Ow, Oh) => ( Ix >= Ox and Iy >= Oy and Ix + Iw =< Ox + Ow and Iy + Ih =< Oy + Oh -> true ; false ) ]) ]).

def view.rect_floor_ok :: ui.rect -> bool.
view.rect_floor_ok(R) :=
    case(R, [ Mk(_, _, Rw, Rh) => ( Rw >= ds.control_slot_h and Rh >= ds.control_slot_h -> true ; false ) ]).

def view.has_floor :: ui.node -> bool.
view.has_floor(Node) :=
    case(Node, [ Button(_, _, _, _, _, _, _, _) => true, Number(_, _, _, _, _, _, _, _) => true, Field(_, _, _, _, _, _) => true, _ => false ]).

def view.floor_ok :: ui.node -> bool.
view.floor_ok(Node) := ( view.has_floor(Node) -> view.rect_floor_ok(view.node_rect(Node)) ; true ).

def view.inside_if_space :: ui.node -> ui.rect -> bool.
view.inside_if_space(Node, Out) := ( view.takes_space(Node) -> view.rect_inside(view.node_rect(Node), Out) ; true ).

def view.expand_one :: ui.node -> array(ui.node).
view.expand_one(N) := case(N, [ Region(_, _, _, _, _, _, _, Ks) => Ks, Scoped(_, _, _, _, Ks) => Ks, _ => [ N ] ]).

def view.expand_step :: array(ui.node) -> ui.node -> array(ui.node).
view.expand_step(Acc, N) := array.concat(Acc, view.expand_one(N)).

def view.leaves :: array(ui.node) -> array(ui.node).
view.leaves(Ns) := array.fold(view.expand_step, array.empty(), array.fold(view.expand_step, array.empty(), Ns)).

def view.spaced :: array(ui.node) -> array(ui.node).
view.spaced(Ns) := array.filter(view.leaves(Ns), N => view.takes_space(N)).

def view.nodes_disjoint :: array(ui.node) -> bool.
view.nodes_disjoint(Ns) :=
    Sp is view.spaced(Ns),
    ( array.all(array.range(0, array.len(Sp)),
                I => array.all(array.range(0, array.len(Sp)),
                               J => ( I < J -> view.rects_overlap(view.node_rect(array.at(Sp, I)), view.node_rect(array.at(Sp, J))) == false ; true )))
      -> true ; false ).

def view.nodes_clear :: array(ui.node) -> bool.
view.nodes_clear(Ns) := ( view.nodes_disjoint(Ns) and array.all(view.leaves(Ns), N => view.floor_ok(N)) -> true ; false ).

def view.panel_clear_at :: app_state -> i32 -> i32 -> int -> bool.
view.panel_clear_at(State, W, H, K) :=
    ( array.all(view.leaves(view.panel_nodes(State, W, H, K)), N => view.inside_if_space(N, view.body_rect(W, H, view.layout_fit(State), K))) -> true ; false ).

def view.thin :: ui.rect -> bool.
view.thin(R) := case(R, [ Mk(_, _, Rw, Rh) => ( (Rw == 1 and Rh > 1) or (Rh == 1 and Rw > 1) -> true ; false ) ]).

def view.is_line :: ui.node -> bool.
view.is_line(Node) := case(Node, [ Fill(R, _) => view.thin(R), Border(_, _, _) => true, Line(_, _, _, _, _, _) => true, _ => false ]).

def view.line_rect :: ui.node -> ui.rect.
view.line_rect(Node) :=
    case(Node, [ Fill(R, _) => R, Border(R, _, _) => R
               , Line(X0, Y0, X1, Y1, _, _) => Rect(min(X0, X1), min(Y0, Y1), max(X0, X1) - min(X0, X1), max(Y0, Y1) - min(Y0, Y1))
               , _ => Rect(0, 0, 0, 0) ]).

def view.lines_inside :: array(ui.node) -> ui.rect -> bool.
view.lines_inside(Ns, Out) := ( array.all(view.leaves(Ns), N => ( view.is_line(N) -> view.rect_inside(view.line_rect(N), Out) ; true )) -> true ; false ).

def view.status_rect :: i32 -> i32 -> ui.rect.
view.status_rect(W, H) := Rect(0, H - shell.ref_status_bar_h, W, shell.ref_status_bar_h).

def view.strip_rect :: i32 -> ui.rect.
view.strip_rect(H) := Rect(0, shell.work_y, shell.tool_strip_w, shell.work_h(H)).

def view.bars_lines_inside :: app_state -> i32 -> i32 -> bool.
view.bars_lines_inside(State, W, H) :=
    ( view.lines_inside(view.context_bar(State, W), view.context_rect(W))
      and view.lines_inside(view.status_bar(State, W, H), view.status_rect(W, H))
      and view.lines_inside(view.tool_strip(State, H), view.strip_rect(H))
      and ( view.info_w(W) > 0 -> view.lines_inside(array.tabulate(9, I, view.info_node(State, W, I)), view.info_rect(W)) ; true )
      and array.all(array.range(0, 5), K => view.lines_inside(view.panel_nodes(State, W, H, K), view.body_rect(W, H, view.layout_fit(State), K)))
      -> true ; false ).

def view.tree_clear_in :: app_state -> i32 -> i32 -> bool.
view.tree_clear_in(State, W, H) :=
    Ns is view.nodes(State, W, H),
    ( view.nodes_clear(Ns)
      and array.all(array.range(0, 5), K => view.panel_clear_at(State, W, H, K))
      and view.bars_lines_inside(State, W, H)
      and array.all(view.leaves(Ns), N => view.inside_if_space(N, Rect(0, 0, W, H)))
      -> true ; false ).
```

**The modal view (WG-6781).** `view.modals(Win, W, H)` is drawn last, over the menu bar: the scrim over the whole window (`view.scrim`, 40 % black, alpha 102 of 255; the design-system colour
tokens of `design-system/color.md` name no scrim token, ledger of WG-6781), then the panel of the top modal (`view.top_modal`, the last entry of `modals(ui(State))`), centred on the work area (`shell.work_y`,
`shell.work_h`), of the width of its kind (`dialogs-notifications-progress.md` section 1.3), its title and its controls. The height is the content height: the title row, the rows of its fields (`panel.field_h`
and `ds.space.s` apart), and the button row, capped at 80 % of the work area. Field drafts are read from `UiTransient.form` (`app.form_text`, `app.form_int`). The controls and their event ids are those of
`runtime.md` section 2.2 (50000 to 50099); the Enter key is the default button and Escape is not an event of `std.app`, so neither is drawn.

```noema view.modals
def view.scrim :: ui.color.
view.scrim := Color(0, 0, 0, 102).

def view.top_modal :: app_state -> option(modal_state).
view.top_modal(State) :=
    ( array.len(modals(ui(State))) == 0
      -> None()
      ; Some(array.at(modals(ui(State)), array.len(modals(ui(State))) - 1)) ).

def view.top_modal_id :: app_state -> option(modal_id).
view.top_modal_id(State) :=
    case(view.top_modal(State), [ None() => None(), Some(M) => Some(id(M)) ]).

def view.modal_width :: modal_kind -> int.
view.modal_width(K) :=
    case(K, [ Confirm(_) => 420, SequenceConfirm(_) => 420, About() => 420, NewProject() => 520, NewDocument(_) => 520
            , LayoutImport() => 520, ParameterForm(_) => 520, KeyboardShortcuts() => 640, AgentAccess() => 640
            , WorkspaceManager() => 640, Preferences() => 720, ExportProfiles() => 720, KeymapEditor() => 760 ]).

def view.modal_class :: modal_kind -> int.
view.modal_class(K) :=
    case(K, [ NewProject() => 1
            , ParameterForm(C) => ( C == CommandRef("sprite.create") -> 2 ; 0 )
            , _ => 0 ]).

def view.modal_rows :: int -> int.
view.modal_rows(Cl) := ( Cl == 0 -> 0 ; ( Cl == 1 -> 1 ; 5 ) ).

def view.modal_pw :: modal_kind -> int.
view.modal_pw(K) := view.modal_width(K).

def view.modal_ph :: modal_kind -> int -> int.
view.modal_ph(K, H) :=
    min(ds.space.m + panel.header_h + ds.space.m + view.modal_rows(view.modal_class(K)) * (panel.field_h + ds.space.s)
        + ds.space.m + ds.control_slot_h + ds.space.m,
        shell.work_h(H) * 4 / 5).

def view.modal_px :: modal_kind -> int -> int.
view.modal_px(K, W) := (W - view.modal_pw(K)) / 2.

def view.modal_py :: modal_kind -> int -> int.
view.modal_py(K, H) := shell.work_y + (shell.work_h(H) - view.modal_ph(K, H)) / 2.

def view.modal_by :: modal_kind -> int -> int.
view.modal_by(K, H) := view.modal_py(K, H) + view.modal_ph(K, H) - ds.space.m - ds.control_slot_h.

def view.modal_bx2 :: modal_kind -> int -> int.
view.modal_bx2(K, W) := view.modal_px(K, W) + view.modal_pw(K) - ds.space.m - 88.

def view.modal_bx1 :: modal_kind -> int -> int.
view.modal_bx1(K, W) := view.modal_bx2(K, W) - 88 - ds.space.s.

def view.modal_row_y :: modal_kind -> int -> int -> int.
view.modal_row_y(K, H, R) :=
    view.modal_py(K, H) + ds.space.m + panel.header_h + ds.space.m + R * (panel.field_h + ds.space.s).

def view.modal_fx :: modal_kind -> int -> int.
view.modal_fx(K, W) := view.modal_px(K, W) + ds.space.m.

def view.modal_fw :: modal_kind -> int.
view.modal_fw(K) := view.modal_pw(K) - 2 * ds.space.m.

def view.modal_title :: modal_kind -> str.
view.modal_title(K) :=
    case(K, [ NewProject() => "New project"
            , ParameterForm(C) => ( C == CommandRef("sprite.create") -> "New sprite" ; "Dialog" )
            , _ => "Dialog" ]).

def view.modal_button :: app_window -> ui.name -> ui.role -> u32 -> int -> int -> int -> str -> bool -> ui.node.
view.modal_button(Win, Nm, Rl, Id, X, Y, Wd, Label, Selected) :=
    Button(At(Nm, NoKey(), Rl, Id), Rect(X, Y, Wd, ds.control_slot_h), view.label(Label),
           Text(Label, ds.size.body, Proportional(), theme.text_primary(ds.theme_id(app(Win)))), true, Selected, help.tip(Id), help.text(Id)).

def view.modal_frame :: app_window -> modal_kind -> int -> int -> array(ui.node).
view.modal_frame(Win, K, W, H) :=
    T is ds.theme_id(app(Win)),
    [ view.fill(0, 0, W, H, view.scrim)
    , view.fill(view.modal_px(K, W), view.modal_py(K, H), view.modal_pw(K), view.modal_ph(K, H), theme.panel(T))
    , view.stroke(view.modal_px(K, W), view.modal_py(K, H), view.modal_pw(K), view.modal_ph(K, H), theme.divider(T))
    , view.text(view.modal_fx(K, W), view.modal_py(K, H) + ds.space.m, view.modal_fw(K), panel.header_h, view.modal_title(K),
                ds.size.heading, Proportional(), theme.text_primary(T), Start()) ].

def view.new_project_nodes :: app_window -> modal_kind -> int -> int -> array(ui.node).
view.new_project_nodes(Win, K, W, H) :=
    array.concat(view.modal_frame(Win, K, W, H),
        [ Field(At(Name("name"), NoKey(), Auto(), 50000), Rect(view.modal_fx(K, W), view.modal_row_y(K, H, 0), view.modal_fw(K), panel.field_h), view.label("Name"),
                app.form_text(Win, 50000, "Project"), help.tip(50000), help.text(50000))
        , view.modal_button(Win, Name("create"), Auto(), 50001, view.modal_bx1(K, W), view.modal_by(K, H), 88, "Create", true)
        , view.modal_button(Win, Name("cancel"), Auto(), 50002, view.modal_bx2(K, W), view.modal_by(K, H), 88, "Cancel", false) ]).

def view.sprite_form_nodes :: app_window -> modal_kind -> int -> int -> array(ui.node).
view.sprite_form_nodes(Win, K, W, H) :=
    T is ds.theme_id(app(Win)),
    X is view.modal_fx(K, W),
    Fw is view.modal_fw(K),
    Y0 is view.modal_row_y(K, H, 0),
    Y1 is view.modal_row_y(K, H, 1),
    Y2 is view.modal_row_y(K, H, 2),
    Y3 is view.modal_row_y(K, H, 3),
    Y4 is view.modal_row_y(K, H, 4),
    Mode is app.form_int(Win, 50020, 0),
    Bg is app.form_int(Win, 50021, 0),
    array.concat(view.modal_frame(Win, K, W, H),
        [ Field(At(Name("name"), NoKey(), Auto(), 50010), Rect(X, Y0, Fw, panel.field_h), view.label("Name"), app.form_text(Win, 50010, "Sprite"), help.tip(50010), help.text(50010))
        , Number(At(Name("width"), NoKey(), Auto(), 50011), Rect(X, Y1, Fw, panel.field_h), view.label("Width"), app.form_int(Win, 50011, app.new_sprite_default_size), 1, limit.sprite_dim_max, help.tip(50011), help.text(50011))
        , Number(At(Name("height"), NoKey(), Auto(), 50012), Rect(X, Y2, Fw, panel.field_h), view.label("Height"), app.form_int(Win, 50012, app.new_sprite_default_size), 1, limit.sprite_dim_max, help.tip(50012), help.text(50012))
        , view.text(X, Y3, 120, panel.field_h, "Colour mode", ds.size.body, Proportional(), theme.text_primary(T), Start())
        , view.modal_button(Win, Name("colour-mode-rgba"), Radio(), 50013, X + 128, Y3, 96, "RGBA", Mode == 0)
        , view.modal_button(Win, Name("colour-mode-grayscale"), Radio(), 50014, X + 232, Y3, 96, "Grayscale", Mode == 1)
        , view.modal_button(Win, Name("colour-mode-indexed"), Radio(), 50015, X + 336, Y3, 96, "Indexed", Mode == 2)
        , view.text(X, Y4, 120, panel.field_h, "Background", ds.size.body, Proportional(), theme.text_primary(T), Start())
        , view.modal_button(Win, Name("background-transparent"), Radio(), 50016, X + 128, Y4, 112, "Transparent", Bg == 0)
        , view.modal_button(Win, Name("background-colour"), Radio(), 50017, X + 248, Y4, 112, "Background colour", Bg == 1)
        , view.modal_button(Win, Name("ok"), Auto(), 50018, view.modal_bx1(K, W), view.modal_by(K, H), 88, "OK", true)
        , view.modal_button(Win, Name("cancel"), Auto(), 50019, view.modal_bx2(K, W), view.modal_by(K, H), 88, "Cancel", false) ]).

def view.modal_scoped :: ui.name -> modal_kind -> int -> int -> array(ui.node) -> array(ui.node).
view.modal_scoped(Nm, K, W, H, Ns) :=
    [ Scoped(Rect(0, 0, W, H), At(Nm, NoKey(), Auto(), 0), Dialog(), view.label(view.modal_title(K)), Ns) ].

def view.modal_nodes :: app_window -> modal_kind -> int -> int -> array(ui.node).
view.modal_nodes(Win, K, W, H) :=
    ( view.modal_class(K) == 0
      -> view.modal_scoped(Name("dialog"), K, W, H,
             array.concat(view.modal_frame(Win, K, W, H),
                 [ view.modal_button(Win, Name("cancel"), Auto(), 50090, view.modal_bx2(K, W), view.modal_by(K, H), 88, "Cancel", true) ]))
      ; ( view.modal_class(K) == 1 -> view.modal_scoped(Name("new-project"), K, W, H, view.new_project_nodes(Win, K, W, H))
        ; view.modal_scoped(Name("new-sprite"), K, W, H, view.sprite_form_nodes(Win, K, W, H)) ) ).

def view.modals :: app_window -> int -> int -> array(ui.node).
view.modals(Win, W, H) :=
    case(view.top_modal(app(Win)), [ None() => [], Some(M) => view.modal_nodes(Win, kind(M), W, H) ]).
```

## 2. Pure derivation

- **Rule 2.1.** A view function reads only its listed inputs. `AppState` is the only source of domain and layout data. `now` is the explicit
  time of ADR-0972; a view never reads a clock.
- **Rule 2.2.** `UiTransient` is the boundary's platform-handle and text state (§6), a type of `eidovra-ui`. A view function cannot name a
  boundary type, so the boundary passes the plain-data copy `ViewTransient` (§6) as the explicit input. It is never stored in `AppState`.
  The boundary owns `UiTransient`; the view functions do not mutate either.
- **Rule 2.3.** The same inputs produce the same output, byte for byte. The output is a plain value (no egui types), so tests compare it
  directly (INV-UI-005, TEST-UI-033).
- **Rule 2.4.** A view that needs a domain fact reads it from `AppState` or from a query result passed in by the boundary. It never
  computes domain logic (for example, whether a layer may be deleted); that is the core's answer through `CommandError` or a query.

## 3. MenuContext derivation

### 3.1 Function

`derive_menu_context(state: &AppState) -> MenuContext` is pure and total. It is evaluated once per frame by `view_menus` and once by
`qry:ui.menu_context`. The two results are equal for the same `AppState`.

### 3.2 Field sources

| Field | Source in AppState | Notes |
|---|---|---|
| `project_open` | session: a project is open | |
| `project_dirty` | project: the revision differs from the last saved revision | PER |
| `document_open` | session: `active_document` is set | PER |
| `document_dirty` | the `dirty` field of `qry:document.head` for the active document; `false` when none is active | PER |
| `sprite_active` | active document is a sprite | |
| `layer_selected`, `layer_is_background` | session selection of a layer; the layer's background flag | |
| `layer_mergeable_down` | `true` exactly when the active layer is an image layer that is not locked and is visible, and the layer directly below it in the same parent list (`structure/layers.md` section 1) is a visible image layer; `false` for a group, tilemap, reference or derived layer, for the lowest layer of its parent and with no active layer. It mirrors the refusals `err:layer.not_image`, `err:layer.locked`, `err:layer.merge_hidden`, `err:layer.merge_no_target`, `err:layer.merge_reference` and `err:layer.merge_derived` of the command | PXL |
| `cel_selected`, `frame_selected`, `tag_selected` | session selection of a cel, frame and tag | |
| `timeline_selection_kind` | the variant of the primary selection item (`Cel`, `Frame`, `Layer`) and the slice selection of PXL (`Slice`); `None` with no selection | the resolver of focus-and-keyboard.md §4.1 reads it |
| `closed_documents_available` | `qry:sprite.closed_documents` is not empty | PXL |
| `tiled_mode` | `qry:tool.tiled_mode` of the active sprite, `Off` with no sprite | PXL |
| `show_options` | `ToolState.show` of `qry:tool.state` (the View > Show toggles, REQ-PXL-877) | PXL |
| `render_binding_focused` | the focused row of `ui:panel.render_bindings` names a binding of the active document | REN |
| `transfer_source_available` | another open sprite document of the project has a non-empty selection of frames, layers or cels for the actor (`qry:selection.get`, rulings-r1 R10.1) | PXL |
| `mask_active` | active document has a mask | |
| `clipboard_has_content` | session clipboard | |
| `undo_available`, `redo_available` | history stack heads | PER |
| `node_selected`, `asset_selected`, `bone_selected`, `generator_selected`, `clip_selected` | session selection by kind | |
| `scene_open` | active document is a scene | |
| `simulation_state` | simulation status: `None`, `Idle`, `Running`, `Paused` | PHY |
| `job_running` | the job list has a running job | ARCH |
| `palette_available` | no modal blocks the palette (`err:ui.palette_blocked_by_modal`) | UI |
| `grid_visible`, `rulers_visible`, `guides_visible`, `onion_enabled` | viewport overlay state | viewport |
| `fullscreen` | `UiState::fullscreen` | UI |
| `theme` | `Preferences::theme` | UI |
| `status_bar_shown`, `tool_strip_shown` | `Preferences::show_status_bar` and `Preferences::show_tool_strip` (types.md §2): persisted, global to all workspaces, not per workspace; no `UiState` or layout field carries either flag (DEF-UI-R11-548). They are copied into `MenuContext` as menus-predicates.md §2 states | UI |
| `log_level` | the diagnostics level | ARCH |
| `active_tool` | the tool state | PXL |
| `is_mcp_session_connected` | the MCP session list | MCP |

The fields are the complete source. A predicate of menus-predicates.md §2 reads only these fields, except the three generated-row predicates
(`panel_open`, `tool_active`, `workspace_active`), which read the row's own payload against `UiState`, `active_tool` and the workspace id.

### 3.3 Reason table

A disabled row shows `Not available: <reason>`. The reason is the text of the row of this table for the predicate; every predicate of `menus-predicates.md` §2 except `always` has a row.

| ID | Predicate | Reason text |
|---|---|---|
| `ui:reason.project_open` | `project_open` | needs an open project |
| `ui:reason.document_open` | `document_open` | needs an open document |
| `ui:reason.document_dirty` | `document_dirty` | no unsaved changes in the document |
| `ui:reason.layer_editable` | `layer_editable` | needs an editable layer |
| `ui:reason.layer_mergeable_down` | `layer_mergeable_down` | needs a visible, unlocked image layer above a visible image layer |
| `ui:reason.mask_active` | `mask_active` | needs an active selection |
| `ui:reason.simulation_active` | `simulation_active` | needs a simulation |
| `ui:reason.simulation_running` | `simulation_running` | needs a running simulation |
| `ui:reason.undo_available` | `undo_available` | nothing to undo |
| `ui:reason.redo_available` | `redo_available` | nothing to redo |
| `ui:reason.clipboard_has_content` | `clipboard_has_content` | the clipboard is empty |
| `ui:reason.project_dirty` | `project_dirty` | no unsaved changes in the project |
| `ui:reason.sprite_active` | `sprite_active` | needs an open sprite |
| `ui:reason.layer_selected` | `layer_selected` | needs a selected layer |
| `ui:reason.cel_selected` | `cel_selected` | needs a selected cel |
| `ui:reason.frame_selected` | `frame_selected` | needs a selected frame |
| `ui:reason.tag_selected` | `tag_selected` | needs a selected tag |
| `ui:reason.closed_documents_available` | `closed_documents_available` | no recently closed document to reopen |
| `ui:reason.tiled_off` | `tiled_off` | tiled mode is on |
| `ui:reason.tiled_both` | `tiled_both` | needs tiled mode on both axes |
| `ui:reason.tiled_x` | `tiled_x` | needs tiled mode on the x axis |
| `ui:reason.tiled_y` | `tiled_y` | needs tiled mode on the y axis |
| `ui:reason.render_binding_focused` | `render_binding_focused` | needs a focused render binding |
| `ui:reason.transfer_source_available` | `transfer_source_available` | needs another open sprite with a selection |
| `ui:reason.node_selected` | `node_selected` | needs a selected node or an open scene |
| `ui:reason.asset_selected` | `asset_selected` | needs a selected asset |
| `ui:reason.bone_selected` | `bone_selected` | needs a selected bone |
| `ui:reason.generator_selected` | `generator_selected` | needs a selected generator |
| `ui:reason.scene_open` | `scene_open` | needs an open scene |
| `ui:reason.clip_selected` | `clip_selected` | needs a selected clip |
| `ui:reason.simulation_idle` | `simulation_idle` | needs a stopped or paused simulation |
| `ui:reason.job_running` | `job_running` | no job is running |
| `ui:reason.grid_visible` | `grid_visible` | the grid is hidden |
| `ui:reason.rulers_visible` | `rulers_visible` | the rulers are hidden |
| `ui:reason.guides_visible` | `guides_visible` | the guides are hidden |
| `ui:reason.onion_enabled` | `onion_enabled` | onion skin is off |
| `ui:reason.canvas_fullscreen` | `canvas_fullscreen` | the canvas is not full screen |
| `ui:reason.window_fullscreen` | `window_fullscreen` | the window is not full screen |
| `ui:reason.theme_system` | `theme_system` | the theme is not the system theme |
| `ui:reason.theme_light` | `theme_light` | the theme is not light |
| `ui:reason.theme_dark` | `theme_dark` | the theme is not dark |
| `ui:reason.status_bar_shown` | `status_bar_shown` | the status bar is hidden |
| `ui:reason.tool_strip_shown` | `tool_strip_shown` | the tool strip is hidden |
| `ui:reason.mcp_connected` | `mcp_connected` | no MCP session is connected |
| `ui:reason.level_trace` | `level_trace` | the log level is not Trace |
| `ui:reason.level_debug` | `level_debug` | the log level is not Debug |
| `ui:reason.level_info` | `level_info` | the log level is not Info |
| `ui:reason.level_warn` | `level_warn` | the log level is not Warn |
| `ui:reason.level_error` | `level_error` | the log level is not Error |
| `ui:reason.panel_open` | `panel_open` | the panel is not open |
| `ui:reason.tool_active` | `tool_active` | the tool is not active |
| `ui:reason.workspace_active` | `workspace_active` | the workspace is not active |

## 4. Event classes

Every input event is one of the four classes of index.md §3. The shell applies these rules to the events it owns.

| Event | Class | Handling |
|---|---|---|
| Pointer hover over a toolbar button | presentation | `UiTransient` hover, no command |
| Press and drag of a tab or panel header | gesture | `UiState.interaction` (`PanelGesture::DockDrag`); release submits one `cmd:workspace.dock_move`; cancel (Escape during the drag) submits nothing |
| Press and drag of a tab group's title bar | gesture | `UiState.interaction` (`PanelGesture::DockDrag` of kind `Group`); release submits one `cmd:workspace.group_move`; cancel submits nothing |
| Splitter drag | gesture | `PanelGesture::Splitter` preview ratio; release submits one `cmd:workspace.resize_split` |
| Menu row activation | command | one envelope of the row's command |
| Palette execute | command | `cmd:ui.palette_close { ran }`, then the ran command as its own envelope |
| Window close request | host | boundary translates to `cmd:app.quit` (ARCH) |
| Canvas resize | host | boundary-only layout; no command |

## 5. Shell layout order

### 5.1 Regions

Top to bottom: menu bar, context bar (present only with content, REQ-UI-014), then the middle band of tool strip, workspace regions and
docked panels, then the status bar. Fullscreen modes hide the regions listed in documents-and-fullscreen.md §4.1.

### 5.2 Focus order

F6 cycles the regions in the order of focus-and-keyboard.md §2. The menu bar is reached by F10.

### 5.3 Context bar control order

`view_context_bar` returns controls in this order, and the boundary draws them left to right; the list is the complete set of
`ui:toolbar.context.*` controls of panel-registry.md §3.2 that apply to the active tool.

1. Brush size, brush shape (brush tools).
2. Ink mode (paint tools).
3. Fill tolerance, contiguous (fill and magic wand).
4. Selection mode (selection tools).
5. Dither (paint tools that dither).
6. Snap (transform and geometry tools).

A control is present or absent; it is never shown disabled.

## 6. UiTransient and the panel gesture

### type:PointerCaptureToken

- **Owner:** UI

An opaque boundary value (see below) that is only stored and cleared. Its image is a `u64`, the platform's handle widened.

```rust
pub struct PointerCaptureToken(pub u64);
```

### type:ImeCompositionHandle

- **Owner:** UI

An opaque boundary value (see below) that is only stored and cleared. Its image is a `u64`, the platform's handle widened.

```rust
pub struct ImeCompositionHandle(pub u64);
```

### type:UiTransient

- **Owner:** UI

```rust
/// Boundary state. Lives in eidovra-ui, never in AppState. It holds raw platform handles and presentation state, never a gesture state (rulings-r1 R11.1, ADR-0070).
pub struct UiTransient {
    pub pointer_capture: Option<PointerCaptureToken>,  // raw platform handle of the pointer that a running gesture captured
    pub ime_composition: Option<ImeCompositionHandle>, // raw platform handle of an open IME composition
    pub palette_query: SmolStr,          // live text of the palette field; at most 256 bytes
    pub hover: Option<PanelId>,          // presentation only
    pub tab_focus: Option<(NodeId, u32)>, // roving tab focus of the focused tab strip: group and tab index; moves with the arrow, Home and End keys and never changes TabGroup::active (docking.md section 6, DEF-UI-R11-543)
    pub column_widths: OrdMap<(PanelId, SmolStr, u16), u16>, // committed table column widths in points (section 6.1); session-only
    pub form: OrdMap<u32, FormValue>,    // draft value of each field of the open modal by its event id (50000..50099, WG-6781 R2); cleared when a modal opens or closes
    pub viewed: OrdSet<Id<Document>>,    // the documents the viewport has been bound to in this session (WG-6975, ADR-1644); a document in it keeps its zoom and pan when it is activated again, one not in it is set to Fit at its first bind
}
```

`PointerCaptureToken` and `ImeCompositionHandle` are opaque boundary values that no view function and no command reads. `UiTransient` is not persisted, not undoable and not visible to MCP. The keyboard-modality flag of the focus ring is not a field of it: it is `UiState.keyboard_modality` (types.md §1, focus-and-keyboard.md §7), because a pure view function reads it (rulings-r1 R1.2, R11.1; DEF-UI-R7-940).

### type:CanvasStroke

- **Owner:** UI

```rust
/// The canvas gesture in progress (WG-6781 F, F2): the `StrokeInput` fixed at the press (target, tool, settings, symmetry, colour, button, rotation and seed
/// are the snapshots of navigation-picking.md section 4A.1) with its points so far, the `Now` of the press, and the pixel of the press.
/// It is the payload of `InteractionState::PixelStroke` in `UiState.interaction` (WG-6781 F2).
/// The live preview (`runtime.md` section 2.3, WG-6867, WG-6874): `painted` the value the preview gave each cell of the
/// target layer so far, `shown` the number of points the preview has drawn, `marked` the rectangle of the composite
/// the preview changed (put back from the document at the release, or when a shape moves).
pub struct CanvasStroke { pub input: StrokeInput, pub started: u64, pub press_x: i32, pub press_y: i32,
                          pub painted: OrdMap<Position, PixelValue>, pub shown: u32, pub marked: RasterRect }
```

`InteractionState::PixelStroke { stroke }` in `UiState.interaction` holds it between the press and the release of one canvas pointer gesture (`runtime.md` section 2.2, the routing of `CanvasPointer`). The buffer lives in `UiState.interaction` and not in `UiTransient`, as rulings-r1 R11.1 and `interactions/state-machines.md` section 1.3 require (WG-6781 F2; `tools/eidovra-spec/ledger-WG-6781-f.md`, section F2).

### type:PanelGesture

- **Owner:** UI

```rust
/// The gesture of the panels. `InteractionState` is defined once in interactions/state-machines.md §1.2 (8 states) and holds this value in its variant `Panel { gesture }`
/// in `UiState.interaction` (rulings-r1 R11.1, ADR-0070); default `Idle` there. This file defines `PanelGesture` only and never `InteractionState`.
/// Every time value is a `Timestamp` of an explicit `Tick`. The raw pointer path is not state: the machine keeps the press point and the last point only.
pub enum PanelGesture {
    Pressed { press_at: ScreenPoint, since: Timestamp, source: PanelPressSource },           // docking.md §8.1 `Pressed`
    DockDrag { kind: DockDragKind, source: PanelPressSource, last: ScreenPoint, target: Option<DropTarget> }, // `Dragging` and `Targeting`
    Splitter { node: NodeId, press_permille: u16, preview_permille: u16 },                    // docking.md §8.2
    FieldScrub { field: SmolStr, start: f64, preview: f64 },                                  // ADR-0962: committed once on release
    TerrainStroke { terrain: Id<Terrain>, radius: u8, strength_pct: u8, mode: SmolStr, touched: SampleRect, heights: Vec<f64> }, // panel-registry.md §1.6, ADR-0071
    ColourDrag { control: SmolStr, part: ColourPart, start_rgba: [u8; 4], preview_rgba: [u8; 4] },  // components/controls.md §8 (DEF-UI-R9-645)
    CurveDrag { control: SmolStr, what: CurveHandle, press: ScreenPoint, last: ScreenPoint, preview_dx: f64, preview_dy: f64 }, // components/numeric-and-curves.md §3.3
    TimelineKeyMove { control: SmolStr, key: SmolStr, from_frame: u32, preview_frame: i64 },        // components/numeric-and-curves.md §4.2
    TimelineRect { control: SmolStr, from_track: u32, from_frame: u32, to_track: u32, to_frame: u32 }, // components/numeric-and-curves.md §4.2
    ColumnResize { table: SmolStr, boundary: u16, start_pt: u16, preview_pt: u16 },                  // components/structure.md §3.2
    RowDrag { table: SmolStr, rows: Vec<SmolStr>, last: ScreenPoint, drop: Option<RowDrop> },        // components/structure.md §2.5
}

pub enum ColourPart { Square, Hue, Alpha }
pub enum CurveHandle { Key { index: u32 }, TangentIn { index: u32 }, TangentOut { index: u32 } }
pub enum RowDrop { Before(SmolStr), After(SmolStr), Into(SmolStr) }  // the row key is the owner's opaque row key text, at most 128 bytes

pub enum DockDragKind { Tab, Panel, Group }
pub enum PanelPressSource { Tab(TabRef), GroupTitle(NodeId), Splitter(NodeId) }
```

A panel gesture ends in exactly one command or none: release issues `cmd:workspace.dock_move`, `cmd:workspace.group_move`, `cmd:workspace.resize_split`, the field's own command, or the one `cmd:terrain.set_heights` of the stroke; cancel (Escape, or the pointer capture lost) issues none and the state returns to `Idle`. The preview of a drag is a pure function of the start tree and this state (`apply_preview`, docking.md §8.6, TEST-UI-036), so a recorded `Tick` and pointer sequence replays it as data.

### type:ViewTransient

- **Owner:** UI

```rust
/// Plain-data copy of the transient fields the view functions read, built by the boundary each frame. Lives in eidovra-ui-model
/// because the core crate `eidovra-view` cannot name `UiTransient`.
pub struct ViewTransient {
    pub palette_query: SmolStr,              // copy of UiTransient::palette_query
    pub hover: Option<PanelId>,              // presentation only
    pub workspace_size: (f32, f32),              // the work-area size of this frame in points; the input `window` of `layout` (docking.md §5.5)
}
```

`ViewTransient` holds no gesture state: the drop target of a dock drag and the preview size of a splitter are read from `UiState.interaction` (`PanelGesture`), which is part of `AppState`. The boundary builds `ViewTransient` from `UiTransient` and discards it after the frame.

### type:FormValue

- **Owner:** UI

```rust
/// The draft value of one field of the open modal (WG-6781 R2). A text field holds `Text`, a number field `Number`. The draft is form state: it is never in AppState.
pub enum FormValue { Text(String), Number(i64) }
```

### type:AppWindow

- **Owner:** UI

```rust
/// The state of one application window (WG-6781 R2). The roots of the window (`app.init`, `app.step`, `app.view`, runtime.md section 2.2) take this value.
/// `app` is the AppState every command reads; `transient` is the boundary state of the window (UiTransient, section 6, including the form drafts);
/// `replica` is the writer namespace of the id allocator of the window's commands (the `Replica` of the context of a command, transition step 4); it is `None` until the host's `Started` event (runtime.md section 2.2).
/// `next_command` is the counter of the `CommandId` of the next envelope the window builds (`app.envelope`, runtime.md section 2.2); it starts at 1.
pub struct AppWindow { pub app: AppState, pub transient: UiTransient, pub replica: Option<ReplicaId>, pub next_command: u64 }
```

`AppWindow` is the boundary state of the window and of an `EidEditor` (runtime.md section 2.2). Only the roots, the routing of the window and the modal view read `transient`; every command and every other view function takes the `AppState` `app(W)`.

```noema app.window
def ui_transient.initial :: ui_transient.
ui_transient.initial := UiTransient(None(), None(), "", None(), None(), map.empty(), map.empty(), set.empty()).

def ui_transient.with_form :: ui_transient -> map(u32, form_value) -> ui_transient.
ui_transient.with_form(T, F) :=
    UiTransient(pointer_capture(T), ime_composition(T), palette_query(T), hover(T), tab_focus(T), column_widths(T), F, viewed(T)).

def ui_transient.with_viewed :: ui_transient -> set(id(document)) -> ui_transient.
ui_transient.with_viewed(T, V) :=
    UiTransient(pointer_capture(T), ime_composition(T), palette_query(T), hover(T), tab_focus(T), column_widths(T), form(T), V).

def app_window.with_app :: app_window -> app_state -> app_window.
app_window.with_app(W, A) := AppWindow(A, transient(W), replica(W), next_command(W)).

def app_window.with_transient :: app_window -> ui_transient -> app_window.
app_window.with_transient(W, T) := AppWindow(app(W), T, replica(W), next_command(W)).

def app_window.with_replica :: app_window -> option(replica_id) -> app_window.
app_window.with_replica(W, R) := AppWindow(app(W), transient(W), R, next_command(W)).

def app_window.with_next_command :: app_window -> u64 -> app_window.
app_window.with_next_command(W, N) := AppWindow(app(W), transient(W), replica(W), N).

def app.form_put :: app_window -> u32 -> form_value -> app_window.
app.form_put(W, Id, V) :=
    app_window.with_transient(W, ui_transient.with_form(transient(W), map.insert(form(transient(W)), Id, V))).

def app.form_drop :: app_window -> u32 -> app_window.
app.form_drop(W, Id) :=
    app_window.with_transient(W, ui_transient.with_form(transient(W), map.remove(form(transient(W)), Id))).

def app.form_text :: app_window -> u32 -> str -> str.
app.form_text(W, Id, D) :=
    case(map.find(form(transient(W)), Id), [ None() => D, Some(V) => case(V, [ Text(S) => S, Number(_) => D ]) ]).

def app.form_int :: app_window -> u32 -> int -> int.
app.form_int(W, Id, D) :=
    case(map.find(form(transient(W)), Id), [ None() => D, Some(V) => case(V, [ Number(N) => N, Text(_) => D ]) ]).
```

## 7. Requirements

### REQ-UI-110 — View functions are pure and total

- **Statement:** Every view function of §1 is pure (INV-UI-005) and returns a value for every `AppState` that the core can produce.
- **Priority:** must

#### AC-UI-110.1 — Purity

- **Criterion:** For 10 000 generated states, two evaluations with the same inputs produce equal outputs, byte for byte, with 0 differences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(10000, view_model_inputs(Inputs)), builds(["native"]), every_view_function()].
reference := first_evaluation_of(emitted_rust, Inputs).
expect := [bytes_equal(second_evaluation_of(emitted_rust, Inputs), first_evaluation_of(emitted_rust, Inputs)), differences == 0].
```

#### AC-UI-110.2 — Totality

- **Criterion:** No view function panics for the 10 000 generated states of AC-UI-110.1, with 0 panics.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(S, app_state, all(F, view_function, holds(ui.panics(F, S) == false))).
evidence := sampled(gen.AppState, 10000).
```

#### AC-UI-110.3 — One dispatch per panel gesture

- **Criterion:** For each of the 6 gesture variants of section 6.1, 200 generated sequences are drawn: 100 whose release changes the previewed value (`preview_rgba` differs from `start_rgba`, a non-zero `CurveDrag` offset, `preview_frame` differs from `from_frame`, a `TimelineRect` release, a `RowDrag` with `drop` `Some`) and 100 that are cancelled or whose release leaves the value unchanged (`drop` `None`, equal values). The release of a changing sequence records exactly 1 command of the table row (0 for `ColumnResize`, which records 0 commands in every sequence), the release of an unchanged or cancelled sequence records 0 commands, and no command is recorded before any release, in 1 200 of 1 200 sequences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [gesture_variants(6), generated_sequences(200, changing(100), unchanged_or_cancelled(100))].
expect := [commands_on_changing_release_five_variants == 1, commands_on_changing_release_column_resize == 0, commands_on_unchanged_or_cancelled_release == 0, commands_before_any_release == 0, sequences == 1200].
```

### REQ-UI-112 — Every frame is laid out clear of overlap and below-minimum controls

- **Statement:** In every panel and workspace, no two nodes that take space share area, no `Button`, `Number` or `Field` is smaller than the minimum control size (`ds.control_slot_h`, the `interact_size` of the style), no node lies outside its panel body or the window, and no separator, border or line reaches outside the bar or panel body it belongs to (WG-6995); the host draws every node in exactly its rectangle and reports an undersized one by name instead of growing it.
- **Priority:** must

#### AC-UI-112.1 — The whole view tree is clear at the three window sizes

- **Criterion:** For the start-up state, `view.tree_clear_in` holds at 1920 x 1080, 1366 x 768 and 1024 x 640 points, over the nodes of the dock, the five panel bodies, the tool strip, the context bar, the status bar and the menu bar; the check is one definition (`view.layout` of section 1) for every panel, so a panel added later is covered by it.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(view.tree_clear_in(app_state.initial(runtime_startup.desktop), 1920, 1080)
                   and view.tree_clear_in(app_state.initial(runtime_startup.desktop), 1366, 768)
                   and view.tree_clear_in(app_state.initial(runtime_startup.desktop), 1024, 640)).
evidence := concrete.
```

#### AC-UI-112.2 — The built application is clear and the host names what is not

- **Criterion:** The emitted application's frame at the three sizes of AC-UI-112.1, checked by the host's `expect layout` (`tools/layout_check.py`), has 0 findings; and a host test with a `Button`, a `Number` and a `Field` of 18 points high draws each at 18 points and reports each by kind, id and label as below the minimum 24 x 24, with 0 nodes enlarged.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
reference := clause("view-models.md section 1, the layout rule").
given := [built_application(), window_sizes([[1920, 1080], [1366, 768], [1024, 640]])].
expect := [host_layout_findings == 0, undersized_nodes_reported_by_name == true, nodes_enlarged_by_host == 0].
```

### TEST-UI-2230 — Layout rule over the whole view tree
- **Verifies:** AC-UI-112.1, AC-UI-112.2
- **Method:** unit, conformance

### REQ-UI-111 — MenuContext is the single source of menu facts

- **Statement:** Every field of `MenuContext` has exactly one source of §3.2, and `view_menus` and `qry:ui.menu_context` return equal contexts.
- **Priority:** must

#### AC-UI-111.1 — Equal contexts

- **Criterion:** For 5 000 generated states, `view_menus` and `qry:ui.menu_context` derive equal `MenuContext` values, with 0 differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, holds(ui.menu_context_from_view_menus(S) == ui.menu_context_from_query(S))).
evidence := sampled(gen.AppState, 5000).
```

#### AC-UI-111.3 — One implementation answers the queries

- **Criterion:** For 2 000 generated states and queries, `query(QueryRequest::Ui(UiQuery::PaletteSearch))`, `qry:ui.menu_state` and `qry:ui.menu_context` return values equal to those that `view_palette` (with the same query text and limit), `view_menus` and `derive_menu_context` produce, with 0 differences; and the crate graph has no edge from `eidovra-core` to `eidovra-view` and an edge from `eidovra-view` to `eidovra-core`, with 0 violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, state_and_query, holds(ui.query_palette_search(Q) == ui.view_palette_result(Q)) & holds(ui.query_menu_state(Q) == ui.view_menus_result(Q)) & holds(ui.query_menu_context(Q) == ui.derive_menu_context(Q))) & holds(crate.no_edge("eidovra-core", "eidovra-view") and crate.edge("eidovra-view", "eidovra-core")).
evidence := [sampled(gen.StateAndQuery, 2000), static("crate dependency graph of the workspace")].
```

#### AC-UI-111.2 — Reason text

- **Criterion:** Every disabled predicate of menus-predicates.md §2 has a reason text, given by the reason table or by the predicate-name rule, with 0 empty reasons.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, predicate_id, holds(ui.disabled_reason(P) \== "")).
evidence := static("the reason table of view-models.md section 3.3 and the predicate-name rule").
```

### 6.1 Release of each panel gesture (DEF-UI-R9-645)

The release command is the only dispatch of a gesture: no event during the drag submits a command, and the preview of each variant is a pure function of its fields (the start values and the pointer path summarised in `last`). The drag of one variant begins with `InteractionEvent::PanelBegin` and ends in `Idle` through release or cancel, as the other panel gestures do.

| Variant | Payload read by the preview | Release dispatches | Cancel |
|---|---|---|---|
| `ColourDrag` | `part` selects the square (saturation and value), the hue bar or the alpha bar; `preview_rgba` is the encoded RGBA computed by the formulas of `components/controls.md` section 18 | one `Execute` of the command that the control's binding names, with `preview_rgba`, only when it differs from `start_rgba` | Escape restores `start_rgba`, dispatches nothing |
| `CurveDrag` | `what` names a key or a tangent handle; `preview_dx` and `preview_dy` are the time and value offsets from the press, for `what` = `Key` the time is snapped to whole frames unless Alt is held, and for `TangentIn` and `TangentOut` no snapping applies (`numeric-and-curves.md` section 3.3 states both) | one `Execute` of the animation owner's key command (key move) or tangent command (handle edit) with the final key or tangent | nothing |
| `TimelineKeyMove` | `from_frame` and `preview_frame` (a signed frame, so that a drag before frame 0 is representable and then clamped to 0 by the owner's command) | one `Execute` of the animation key command that moves `key` to `preview_frame` | nothing |
| `TimelineRect` | the two corner cells of the selection rectangle in track and frame indices | one `cmd:selection.set` with the cells of the rectangle (selection is session state, `numeric-and-curves.md` section 4.2) | clears the rectangle, no selection change |
| `ColumnResize` | `boundary` is the index of the left column of the dragged boundary; `start_pt` and `preview_pt` are its widths in points, with `preview_pt` at least `TABLE_MIN_COL_PT` | none: a column width is presentation state. Release stores `preview_pt` in `UiTransient.column_widths` under `(panel, table, boundary)` and no pure view function or command reads it (`structure.md` section 3.2). The keyboard path (Shift+Left and Shift+Right on a focused header, `COLUMN_KEY_STEP_PT` 8 pt) has no gesture state: each press writes the stepped width, at least `TABLE_MIN_COL_PT`, to `UiTransient.column_widths` directly and issues no command | `preview_pt` is dropped, the stored width is unchanged |
| `RowDrag` | `rows` are the dragged rows and `drop` is the indicator position of `structure.md` section 2.5, `None` where the owner disallows the drop | one `Execute` of the owner's move command with `rows` and `drop`, only when `drop` is `Some` | nothing |

`UiTransient` gains the field `column_widths: OrdMap<(PanelId, SmolStr, u16), u16>` (width in points, session-only, default empty) for the committed widths of the `ColumnResize` row. Replaying a recorded `Tick` and pointer sequence reproduces each of the six previews, and the number of commands of a complete gesture that changes its value is 1 for five variants and 0 for `ColumnResize` (TEST-UI-036 covers the six variants with the dock and splitter drags).
