# Properties inspector

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-345 to REQ-UI-349. Layer `ui:panel.properties`
is the inspector the other areas name for their per-kind property sheets (PXL, ANI, EXP). This file defines
the panel shell, the sheet selection and the rules every sheet follows; each sheet's fields are the
owner's.

## ui:panel.properties — Properties inspector

Shows the properties of the single selected item, or of the common properties of a multi-selection, as a
stack of sections. The sheet is chosen from the selected item's kind; each kind's sheet fields and
commands are the owner's (PXL for sprite, layer, frame, cel, tag and slice; ANI for clip and channel;
ENV for scene objects; DATA for nodes; ART for art direction). This panel only frames them.

### Layout (px)

```
+-- Properties: Layer "Shading" --------------------------------------------------- [i] --+ 24
| v General                                                                                |
|   Name       [ Shading          ]                                                       24 |
|   Visible    [x]        Locked [ ]                                                       24 |
| v Appearance                                                                             |
|   Opacity    [ 80 ] %                                                                   24 |
|   Blend      [ Multiply     v ]                                                         24 |
| v Reference                                                                              |
|   (none for this kind)                                                                   |
+------------------------------------------------------------------------------------------+
```

- Section header 20 px with a disclosure triangle; sections collapse and the collapse set is local state.
- Label column 120 px (`LABEL_W`); field rows 24 px (`PROP_ROW_H`); fields 22 px high.
- Multi-selection: fields show the common value; differing values show the placeholder "Mixed" and an edit
  applies to every selected item in one transaction (`cmd:txn.apply`, one history entry).
- Mixed kinds (DEF-UI-R1-332): a multi-selection whose items are of more than one kind shows the sheet of the
  properties common to all of the kinds present, by field identifier (the intersection of the kinds' sheet field sets).
  Its header reads "N items, K kinds". When the intersection is empty, the sheet is empty and its text reads "No
  properties are common to the K kinds selected; select items of one kind to edit them." The sheet of the primary item
  (the primary item of `SelectionSet`) is never shown for a mixed selection, so no edit can reach an item the user cannot see.

### Sheet selection

| Selected kind | Sheet owner | Sheet |
|---|---|---|
| Layer | PXL | Layer sheet (name, visibility, lock, opacity, blend, reference, group child) |
| Frame | PXL | Frame sheet (duration 1 to 65 535 ms, user data) |
| Cel | PXL | Cel sheet (position, opacity, z-index, link state) |
| Tag, slice | PXL | Tag and slice sheets |
| Node | DATA | Node sheet (name, semantic tags, transform button opens transform inspector) |
| Scene object | ENV | Object sheet (asset, transform, band, visibility) |
| Clip, channel | ANI | Clip and channel sheets |
| Art direction | ART | Art direction sheet opens `ui:panel.art_direction` |
| Nothing selected | UI | Document sheet: name (`cmd:document.rename` `{ document, name }`), kind hint (`cmd:document.set_kind` `{ document, kind }`, PER), and the read-only dimensions of the active sprite (`qry:sprite.info`, PXL) (DEF-UI-R1-332) |

A kind with no sheet (for example a bone, which has its own inspector) shows the Not applicable state
with a button "Open skeleton hierarchy".

### Data source

- `qry:layer.get`, `qry:frame.list`, `qry:cel.get`, `qry:tag.get`, `qry:slice.list`, `qry:node.get`,
  `qry:scene.inspect_object`, `qry:clip.get`, `qry:artdir.effective`, `qry:sprite.info`, each per the
  owner's sheet. The panel reads the item selected in `selection.items`; it does not choose items.

### Controls

Each field sends the command of its sheet owner, one envelope per committed change, following
`common.md` §4.3. The panel itself owns no command. Field rules of the sheet owner apply (ranges, errors).
A scene-object sheet displays `qry:scene.inspect_object` (effective values), but its edits replace the authored
`SceneObjectValue` read through `qry:scene.objects`, as `scene-hierarchy.md` requires; it never writes back an effective
value.

### Selection

Selection is `selection.items` (`common.md` §5). The header shows the item kind and name; with a
multi-selection it shows "N items". A selection change re-chooses the sheet on the next frame.

### States

| State | Text |
|---|---|
| Nothing selected | Document sheet (see table); the document sheet is never empty |
| Not applicable | "No properties for this item. Its kind is shown in the hierarchy panels." |
| Loading | Section skeleton 150 ms delay |
| Error | `code — message` with Retry; fields stay visible and disabled |

### Context menu

Context menu on a field: Reset to default (where the owner defines a default; the owner's field command), Copy value (local action `CopyText` of the displayed field text), Paste value
(local action `PasteText`: the clipboard text becomes the draft of the field and is committed by `common.md` §4.3, so the owner's field command is sent once on commit; text that does not parse shows `err:panel.invalid_number` and sends nothing).

### Keyboard

Tab moves field to field; Enter commits; Escape restores the stored value; Ctrl+Z and Ctrl+Y are not
handled by the panel (they are the document undo commands, owned by the shell and PER).

### Accessibility

Sections are `group` roles named by their header. Each field has a label and the unit in its name.
Mixed values announce "Mixed values, N items".

### Native and browser

Identical.

### REQ-UI-345 — Sheet by selected kind
- **Statement:** The panel shows the sheet of the table above for the single selected item, or the common-property sheet for a multi-selection of one kind, or, for a multi-selection of mixed kinds, the intersection sheet with the header and empty-intersection text of the Layout section. It never shows the primary item's sheet for a mixed selection.
- **Priority:** must

#### AC-UI-345.2 — Mixed kinds
- **Criterion:** A selection of one layer and one scene object shows the header "2 items, 2 kinds" and the intersection sheet of their field sets; with zero common fields the text "No properties are common to the 2 kinds selected; select items of one kind to edit them." is shown and zero envelopes are sent by the sheet.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [selection([layer("A"), scene_object("lamp")]), common_fields(0)].
do := [observe_sheet()].
expect := [header_text == "2 items, 2 kinds", sheet == intersection_sheet(layer("A"), scene_object("lamp")), (common_fields == 0 -> empty_text == "No properties are common to the 2 kinds selected; select items of one kind to edit them." ; true), envelopes_sent == 0].
```

#### AC-UI-345.1 — Sheet choice
- **Criterion:** For each row of the Sheet selection table, selecting one item of that kind shows that sheet and no other, with zero mismatches across the 11 cases: the 10 selectable kinds of the rows (Layer, Frame, Cel, Tag, Slice, Node, Scene object, Clip, Channel, Art direction) and the nothing-selected state.
- **Verification:** ui-interaction
- **Class:** exact
```test
kind := ui_interaction.
given := [kinds_of_sheet_selection_table(["Layer", "Frame", "Cel", "Tag", "Slice", "Node", "Scene object", "Clip", "Channel", "Art direction"]), nothing_selected()].
do := [select_one_item_of_each_kind(), clear_selection()].
expect := [sheet_shown_for_each_kind == sheet_of_table_row_for_each_kind, other_sheets_shown_for_each_kind == 0, sheet_shown_when_nothing_selected == document_sheet(), mismatches == 0, cases_checked == 11].
```

### REQ-UI-346 — Multi-selection transaction
- **Statement:** An edit on a multi-selection applies to every selected item in one `cmd:txn.apply` and produces one history entry.
- **Priority:** must

#### AC-UI-346.1 — One entry for N items
- **Criterion:** Setting opacity on 12 selected layers sends one transaction envelope of 12 commands and adds exactly one history entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [layers_selected(12)].
do := [set_opacity_on_selection()].
expect := [envelopes_sent == 1, envelope_name == "txn.apply", txn_command_count == 12, history_entries_added == 1].
```

### REQ-UI-347 — Mixed values
- **Statement:** A field whose values differ across a multi-selection shows "Mixed" and is not edited until the user types a value.
- **Priority:** must

#### AC-UI-347.1 — No accidental write
- **Criterion:** Focusing and leaving a Mixed field sends zero envelopes; typing a value and committing sends one transaction.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [multi_selection_with_mixed_field()].
do := [focus_mixed_field(), leave_mixed_field(), type_value(), commit()].
expect := [envelopes_after_focus_and_leave == 0, envelopes_after_commit == 1, envelope_name == "txn.apply"].
```

### REQ-UI-348 — Sections collapse locally
- **Statement:** Section collapse changes `PanelLocalState::collapsed` only and sends no command.
- **Priority:** must

#### AC-UI-348.1 — View only
- **Criterion:** Collapsing and expanding 10 sections sends zero envelopes and leaves the revision unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sections(10), revision_before()].
do := [collapse_then_expand_each_section(10)].
expect := [envelopes_sent == 0, revision_after == revision_before].
```

### REQ-UI-349 — Not-applicable kinds
- **Statement:** A selected kind with no sheet shows the Not applicable text and the button of this file, and sends nothing.
- **Priority:** must

#### AC-UI-349.1 — Message and button
- **Criterion:** Selecting a bone shows exactly the Not applicable text and the button "Open skeleton hierarchy", with zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [bone_selected()].
do := [observe_properties_panel()].
expect := [panel_text == "No properties for this item. Its kind is shown in the hierarchy panels.", button_label == "Open skeleton hierarchy", envelopes_sent == 0].
```

### TEST-UI-345 — Sheet choice
- **Verifies:** AC-UI-345.1, AC-UI-345.2
- **Method:** ui-interaction

### TEST-UI-346 — Transaction
- **Verifies:** AC-UI-346.1
- **Method:** integration

### TEST-UI-347 — Mixed
- **Verifies:** AC-UI-347.1
- **Method:** ui-interaction

### TEST-UI-348 — Collapse
- **Verifies:** AC-UI-348.1
- **Method:** integration

### TEST-UI-349 — Not applicable
- **Verifies:** AC-UI-349.1
- **Method:** ui-interaction

## 7. The body as definitions (WG-6736)

`view.properties(State, W, H)` is the body of `ui:panel.properties` in the first tab of the right group (group 4 of `preset(pixel_edit)`), at the body rectangle `view.body_x(W, 4)`, `view.side_body_y(H, 4)`, `view.body_w(W, 4)`,
`view.side_body_h(H, 4)`. The item it shows is the primary selected item of the active document (`UiState.selection_primary`, ADR-0027): the state holds the set of the interactive actor's selection nowhere a view can read it
(ledger of WG-6736), so a selection of several items is shown by its primary. The label column is `LABEL_W` (the labels start 8 points from the left of the body, the fields right of the label column), a field row is
`PROP_ROW_H` high and its field `FIELD_H`, a section header row `ROW_H`. The value column is one line (`design-system/tokens.md` section 4.1, WG-6997): a value shown as plain text starts `ds.content_inset` right of the column, where the text of a field in the column starts (the host pads a field's text by `Controls.pad_x`, which is `ds.content_inset`), so plain values and field text stand on one left line.

**States.** With no open document the body is the title `Properties` and nothing else: the Sheet selection table gives a sheet for "nothing selected" that is the sheet of the document, and a state with no document
has none (ledger of WG-6736). A primary item whose kind this section does not state (everything but a layer) also shows only the title.

**Nothing selected: the document sheet.** The title `Properties`, then the rows of the Sheet selection table, last row: the `Name` field of the document (`Field`, id 20210, `cmd:document.rename`), the `Kind` hint of the document
as text (the display name of its `DocumentKind`; `std.ui` has no drop-down node, so `cmd:document.set_kind` has no control) and, when the document has a sprite, the read-only `Size` of the sprite, "W × H".

**A palette entry is the primary item: the entry sheet.** A click on a swatch makes its entry the primary item (`palettes.md`, Selection), so the inspector shows it: the title `Properties: Palette entry <n>`, then `Index` and `Colour` (`panel.hex_text` of the entry) as text; the colour is edited in the palette's hex field (id 20101).

**Any other primary item, or one that is no longer in the sprite: the document sheet.** The inspector is never blank while a document is open: a primary item that has no sheet in this version, or that names a layer or an entry the active sprite no longer has, shows the document sheet. An inspector that showed only its title (the defect of the WG-6874 screenshot review, 2026-12-13, after a swatch click had made `PaletteEntry(5)` the primary item) is the case this rule removes.

**A layer is the primary item: the layer sheet.** The layout drawing: the title `Properties: Layer "<name>"`, the section `General` (header row `v General`) with `Name` (`Field`, id 20200), `Visible` and `Locked` (toggle
icon buttons, ids 20201 and 20202, `ui:glyph.eye` or `ui:glyph.eye_closed` and `ui:glyph.lock` or `ui:glyph.unlock` by the flag, selected when set, drawn disabled in this version because `cmd:layer.set_properties` is not formalised (WG-6872, route table of `architecture/runtime.md` section 2.2a), on one row), the section `Appearance` with `Opacity` (a `Number` of 0 to 100 percent, id 20203, followed by `%`) and `Blend` (a drop-down, id 20204, showing the layer's blend label; editing blend and opacity is not implemented yet: `cmd:layer.set_properties` is not formalised, so the drop-down is drawn disabled and its tooltip says so, WG-7010). Since ADR-1648 this
sheet and the Layer Properties dialog (`animation-timeline.md`, `ui:control.layer.properties`, Shift+P) are where a layer's opacity and blend are edited in the pixel editor. The opacity of a
background layer is drawn as text in `text_disabled`, not as a control, because it is disabled there (REQ-UI-327) and a `Number` has no disabled state. The `Reference` section is not drawn (ledger of WG-6736).

```noema view.properties
def view.kind_label :: document_kind -> str.
view.kind_label(K) :=
    case(K,
         [ Sprite() => "Sprite", Creature() => "Creature", Character() => "Character", Vegetation() => "Vegetation",
           Terrain() => "Terrain", Structure() => "Structure", Object() => "Object", Effect() => "Effect",
           Environment() => "Environment", Mixed() => "Mixed" ]).

def view.prop_label :: int -> int -> int -> int -> str -> ui.node.
view.prop_label(T, X, Y, W, Label) :=
    view.text(X, Y, W, panel.prop_row_h, Label, ds.size.body, Proportional(), theme.text_secondary(T), Start()).

def view.properties_title :: app_state -> i32 -> i32 -> str -> array(ui.node).
view.properties_title(State, W, H, Title) :=
    array.tabulate(1, I, view.title_node(ds.theme_id(State), view.body_x(W, 4), view.side_body_y(H, 4), view.body_w(W, 4), Title)).

def view.properties_doc_count :: option(sprite) -> int.
view.properties_doc_count(Sp) := case(Sp, [ None() => 5, Some(_) => 7 ]).

def view.properties_doc_node :: app_state -> document -> option(sprite) -> i32 -> i32 -> int -> ui.node.
view.properties_doc_node(State, Doc, Sp, W, H, I) :=
    T is ds.theme_id(State),
    Lx is view.body_x(W, 4) + ds.space.m,
    Fx is Lx + panel.label_w,
    Fw is view.body_w(W, 4) - 2 * ds.space.m - panel.label_w,
    Y0 is view.side_body_y(H, 4) + panel.header_h,
    ( I == 0 -> view.title_node(T, view.body_x(W, 4), view.side_body_y(H, 4), view.body_w(W, 4), "Properties")
    ; I == 1 -> view.prop_label(T, Lx, Y0, panel.label_w, "Name")
    ; I == 2 -> Field(At(Name("name"), NoKey(), Auto(), 20210), Rect(Fx, Y0, Fw, panel.field_h), view.label("Name"), case(name(metadata(Doc)), [ DocumentName(N) => N ]), help.tip(20210), help.text(20210))
    ; I == 3 -> view.prop_label(T, Lx, Y0 + panel.prop_row_h, panel.label_w, "Kind")
    ; I == 4 -> view.text(Fx + ds.content_inset, Y0 + panel.prop_row_h, Fw - ds.content_inset, panel.prop_row_h, view.kind_label(kind(Doc)),
                          ds.size.body, Proportional(), theme.text_primary(T), Start())
    ; I == 5 -> view.prop_label(T, Lx, Y0 + 2 * panel.prop_row_h, panel.label_w, "Size")
    ; view.text(Fx + ds.content_inset, Y0 + 2 * panel.prop_row_h, Fw - ds.content_inset, panel.prop_row_h,
                case(Sp, [ None() => "",
                           Some(S) => str.concat(str.concat(view.int_text(width(size(S))), " × "), view.int_text(height(size(S)))) ]),
                ds.size.body, Proportional(), theme.text_primary(T), Start()) ).

def view.properties_doc :: app_state -> document -> i32 -> i32 -> array(ui.node).
view.properties_doc(State, Doc, W, H) :=
    array.tabulate(view.properties_doc_count(view.active_sprite(State)), I,
                   view.properties_doc_node(State, Doc, view.active_sprite(State), W, H, I)).

def view.properties_layer_node :: app_state -> sprite -> id(layer) -> i32 -> i32 -> int -> ui.node.
view.properties_layer_node(State, S, L, W, H, I) :=
    T is ds.theme_id(State),
    Ly is view.layer_record(S, L),
    Lx is view.body_x(W, 4) + ds.space.m,
    Fx is Lx + panel.label_w,
    Fw is view.body_w(W, 4) - 2 * ds.space.m - panel.label_w,
    Y0 is view.side_body_y(H, 4) + panel.header_h,
    Pct is math.round_half_even_div(opacity(Ly) * 100, 255),
    ( I == 0 -> view.title_node(T, view.body_x(W, 4), view.side_body_y(H, 4), view.body_w(W, 4),
                                str.concat(str.concat("Properties: Layer \"", view.layer_name(Ly)), "\""))
    ; I == 1 -> view.text(Lx, Y0, view.body_w(W, 4) - 2 * ds.space.m, panel.row_h, "v General", ds.size.body, Proportional(),
                          theme.text_primary(T), Start())
    ; I == 2 -> view.prop_label(T, Lx, Y0 + panel.row_h, panel.label_w, "Name")
    ; I == 3 -> Field(At(Name("name"), NoKey(), Auto(), 20200), Rect(Fx, Y0 + panel.row_h, Fw, panel.field_h), view.label("Name"), view.layer_name(Ly), help.tip(20200), help.text(20200))
    ; I == 4 -> view.prop_label(T, Lx, Y0 + panel.row_h + panel.prop_row_h, panel.label_w, "Visible")
    ; I == 5 -> FaceButton(At(Name("visible"), NoKey(), Toggle(), 20201), Rect(Fx, Y0 + panel.row_h + panel.prop_row_h, panel.field_h, panel.field_h), view.label("Visible"),
                           view.face_icon(( visible(flags(Ly)) -> view.pic("ui:glyph.eye", ds.ui_glyph.eye) ; view.pic("ui:glyph.eye_closed", ds.ui_glyph.eye_closed) ),
                                          theme.text_primary(T), NoTrail()),
                           false, visible(flags(Ly)), help.tip(20201), help.text(20201))
    ; I == 6 -> view.prop_label(T, Fx + 40, Y0 + panel.row_h + panel.prop_row_h, 56, "Locked")
    ; I == 7 -> FaceButton(At(Name("locked"), NoKey(), Toggle(), 20202), Rect(Fx + 96, Y0 + panel.row_h + panel.prop_row_h, panel.field_h, panel.field_h), view.label("Locked"),
                           view.face_icon(( locked(flags(Ly)) -> view.pic("ui:glyph.lock", ds.ui_glyph.lock) ; view.pic("ui:glyph.unlock", ds.ui_glyph.unlock) ),
                                          theme.text_primary(T), NoTrail()),
                           false, locked(flags(Ly)), help.tip(20202), help.text(20202))
    ; I == 8 -> view.text(Lx, Y0 + panel.row_h + 2 * panel.prop_row_h, view.body_w(W, 4) - 2 * ds.space.m, panel.row_h,
                          "v Appearance", ds.size.body, Proportional(), theme.text_primary(T), Start())
    ; I == 9 -> view.prop_label(T, Lx, Y0 + 2 * panel.row_h + 2 * panel.prop_row_h, panel.label_w, "Opacity")
    ; I == 10 -> ( background(flags(Ly))
                   -> view.text(Fx, Y0 + 2 * panel.row_h + 2 * panel.prop_row_h, 64, panel.prop_row_h, view.int_text(Pct),
                                ds.size.body, Proportional(), theme.text_disabled(T), Start())
                   ; Number(At(Name("opacity"), NoKey(), Auto(), 20203), Rect(Fx, Y0 + 2 * panel.row_h + 2 * panel.prop_row_h, 64, panel.field_h), view.label("Opacity"), Pct, 0, 100, help.tip(20203), help.text(20203)) )
    ; I == 11 -> view.text(Fx + 64 + ds.space.xs, Y0 + 2 * panel.row_h + 2 * panel.prop_row_h, 16, panel.prop_row_h, "%",
                           ds.size.body, Proportional(), theme.text_secondary(T), Start())
    ; I == 12 -> view.prop_label(T, Lx, Y0 + 2 * panel.row_h + 3 * panel.prop_row_h, panel.label_w, "Blend")
    ; I == 13 -> Dropdown(At(Name("blend-mode"), NoKey(), Auto(), 20204), Rect(Fx, Y0 + 2 * panel.row_h + 3 * panel.prop_row_h, min(Fw, 160), panel.field_h), view.label("Blend"),
               view.face(NoPic(), view.blend_label(blend(Ly)), theme.text_primary(T), Chevron()),
               [ view.choice(view.blend_label(blend(Ly)), view.face(NoPic(), view.blend_label(blend(Ly)), theme.text_primary(T), NoTrail()), true) ], 0,
               false, "Blend mode: editing is not available in this version", help.text(20204))
    ; view.prop_label(T, Lx, Y0, panel.label_w, "") ).

def view.properties_layer :: app_state -> sprite -> id(layer) -> i32 -> i32 -> array(ui.node).
view.properties_layer(State, S, L, W, H) := array.tabulate(14, I, view.properties_layer_node(State, S, L, W, H, I)).

def view.properties_entry_node :: app_state -> sprite -> int -> i32 -> i32 -> int -> ui.node.
view.properties_entry_node(State, S, N, W, H, I) :=
    T is ds.theme_id(State),
    Lx is view.body_x(W, 4) + ds.space.m,
    Fx is Lx + panel.label_w,
    Fw is view.body_w(W, 4) - 2 * ds.space.m - panel.label_w,
    Y0 is view.side_body_y(H, 4) + panel.header_h,
    ( I == 0 -> view.title_node(T, view.body_x(W, 4), view.side_body_y(H, 4), view.body_w(W, 4),
                                str.concat("Properties: Palette entry ", view.int_text(N)))
    ; I == 1 -> view.prop_label(T, Lx, Y0, panel.label_w, "Index")
    ; I == 2 -> view.text(Fx + ds.content_inset, Y0, Fw - ds.content_inset, panel.prop_row_h, view.int_text(N), ds.size.body, Proportional(), theme.text_primary(T), Start())
    ; I == 3 -> view.prop_label(T, Lx, Y0 + panel.prop_row_h, panel.label_w, "Colour")
    ; view.text(Fx + ds.content_inset, Y0 + panel.prop_row_h, Fw - ds.content_inset, panel.prop_row_h, panel.hex_text(rgba(array.at(entries(palette(S)), N))),
                ds.size.body, Proportional(), theme.text_primary(T), Start()) ).

def view.properties_entry :: app_state -> sprite -> int -> i32 -> i32 -> array(ui.node).
view.properties_entry(State, S, N, W, H) := array.tabulate(5, I, view.properties_entry_node(State, S, N, W, H, I)).

def view.properties_target :: app_state -> document -> selection_target -> i32 -> i32 -> array(ui.node).
view.properties_target(State, Doc, Target, W, H) :=
    case(view.active_sprite(State),
         [ None() => view.properties_doc(State, Doc, W, H)
         , Some(S) => case(Target,
                           [ Layer(L) => ( map.has(layers(S), L)
                                           -> view.properties_layer(State, S, L, W, H)
                                           ; view.properties_doc(State, Doc, W, H) )
                           , PaletteEntry(N) => ( N < array.len(entries(palette(S)))
                                                  -> view.properties_entry(State, S, N, W, H)
                                                  ; view.properties_doc(State, Doc, W, H) )
                           , _ => view.properties_doc(State, Doc, W, H) ]) ]).

def view.properties :: app_state -> i32 -> i32 -> array(ui.node).
view.properties(State, W, H) :=
    case(view.open_document(State),
         [ None() => view.properties_title(State, W, H, "Properties")
         , Some(Doc) => case(view.primary_target(State),
                             [ None() => view.properties_doc(State, Doc, W, H)
                             , Some(Target) => view.properties_target(State, Doc, Target, W, H) ]) ]).
```

