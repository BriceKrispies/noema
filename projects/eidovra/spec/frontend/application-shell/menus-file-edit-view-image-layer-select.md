# Menus: headers, File, Edit, View, Image, Layer, Select

Owner: UI. Row format and predicate names: [menus-predicates.md](menus-predicates.md) §1 and §2. Every row names one
canonical command (menus-predicates.md §1, REQ-UI-020). Chords show the native default and the browser alternative in
parentheses (ADR-0497, ADR-0903). `—` in Checked means the row is not a toggle.

## 0. Menu headers

Each header opens its menu; it has no action. [checks: AC-UI-2660.1]

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.file` | File | submenu | F10 opens the bar | `always` | — | Project, document, import and export commands. |
| `ui:menu.edit` | Edit | submenu | — | `always` | — | Undo, clipboard, selection and transform commands. |
| `ui:menu.view` | View | submenu | — | `always` | — | Viewport, overlays, fullscreen and chrome visibility. |
| `ui:menu.image` | Image | submenu | — | `always` | — | Whole-image adjustments and canvas operations. |
| `ui:menu.layer` | Layer | submenu | — | `always` | — | Layer creation, grouping, ordering and properties. |
| `ui:menu.select` | Select | submenu | — | `always` | — | Pixel selection (mask) operations. |
| `ui:menu.sprite` | Sprite | submenu | — | `always` | — | Sprite, frame, tag, slice, tileset, onion and sheet operations. |
| `ui:menu.generate` | Generate | submenu | — | `always` | — | Procedural generators and variations. |
| `ui:menu.geometry` | Geometry | submenu | — | `always` | — | Mesh and shape editing of volumetric sources. |
| `ui:menu.three_d` | 3D | submenu | — | `always` | — | Models, camera presets, pixel renders, direction sets and 3D bakes. |
| `ui:menu.rig` | Rig | submenu | — | `always` | — | Skeletons, bones, IK, skinning, sockets and poses. |
| `ui:menu.animation` | Animation | submenu | — | `always` | — | Clips, keys, curves, playback and state machines. |
| `ui:menu.physics` | Physics | submenu | — | `always` | — | Physical bodies, colliders, constraints and simulation. |
| `ui:menu.scene` | Scene | submenu | — | `always` | — | Scenes, terrain, biomes and scatter. |
| `ui:menu.tools` | Tools | submenu | — | `always` | — | Tools, brushes, colours, palettes, materials and art direction. |
| `ui:menu.window` | Window | submenu | — | `always` | — | Panels, workspaces and command palette. |
| `ui:menu.settings` | Settings | submenu | — | `always` | — | Preferences, keymap, theme, GPU backend and agent access. |
| `ui:menu.help` | Help | submenu | — | `always` | — | Documentation, shortcuts, log and about. |

**The top-level menus as definitions (WG-6729).** `menu.title(I)` is the label of the header `I` of the table above (`I` in `0..17`, the order of the table; the `3D` menu is the tenth, owner-decided 2026-12-12, ADR-1521) and `menu.items(State, I)` the items
of that menu (`menu.<name>.items`, below the table of each menu, in this file and in the three files named at the top).

```noema menu.headers
def menu.title :: int -> ui.label.
menu.title(I) :=
    ( I == 0 -> view.label("File")
    ; I == 1 -> view.label("Edit")
    ; I == 2 -> view.label("View")
    ; I == 3 -> view.label("Image")
    ; I == 4 -> view.label("Layer")
    ; I == 5 -> view.label("Select")
    ; I == 6 -> view.label("Sprite")
    ; I == 7 -> view.label("Generate")
    ; I == 8 -> view.label("Geometry")
    ; I == 9 -> view.label("3D")
    ; I == 10 -> view.label("Rig")
    ; I == 11 -> view.label("Animation")
    ; I == 12 -> view.label("Physics")
    ; I == 13 -> view.label("Scene")
    ; I == 14 -> view.label("Tools")
    ; I == 15 -> view.label("Window")
    ; I == 16 -> view.label("Settings")
    ; view.label("Help") ).

def menu.number :: int -> int.
menu.number(I) := ( I < 9 -> I ; I == 9 -> 17 ; I - 1 ).

def menu.items :: app_state -> int -> array(ui.menu_item).
menu.items(State, I) :=
    ( I == 0 -> menu.file.items(State)
    ; I == 1 -> menu.edit.items(State)
    ; I == 2 -> menu.view.items(State)
    ; I == 3 -> menu.image.items(State)
    ; I == 4 -> menu.layer.items(State)
    ; I == 5 -> menu.select.items(State)
    ; I == 6 -> menu.sprite.items(State)
    ; I == 7 -> menu.generate.items(State)
    ; I == 8 -> menu.geometry.items(State)
    ; I == 9 -> menu.three_d.items(State)
    ; I == 10 -> menu.rig.items(State)
    ; I == 11 -> menu.animation.items(State)
    ; I == 12 -> menu.physics.items(State)
    ; I == 13 -> menu.scene.items(State)
    ; I == 14 -> menu.tools.items(State)
    ; I == 15 -> menu.window.items(State)
    ; I == 16 -> menu.settings.items(State)
    ; menu.help.items(State) ).
```

## 1. File

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.file.new_project` | New project… | `cmd:ui.modal_open { kind: NewProject }` | — (no default chord, by decision of DEF-UI-R7-981) | `always` | — | Opens the new-project form, which submits `cmd:project.new`. `cmd:project.new` has no default chord on either profile: `Mod+N` is New sprite (`shortcuts/index.md` §5, ADR-1156), and the keymap default table names no chord for New project, so the menu names none either. A user binds one through `cmd:prefs.keymap_bind`. |
| `ui:menu.file.new_sprite` | New sprite… | `cmd:sprite.create` (form) | `Mod+N` (browser `Mod+Alt+N`) | `project_open` | — | Creates a sprite in the active project (REQ-ASE-497). The chord is the `cmd:sprite.create` row of `editor/pixel-editor/shortcuts/index.md` §5. |
| `ui:menu.file.new_asset` | New asset | `cmd:asset.create` | — | `project_open` | — | Creates an empty asset in the active project. |
| `ui:menu.file.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.file.open` | Open… | `cmd:project.open` (file pick) | `Mod+O` (browser `Mod+Alt+O`) | `always` | — | Opens a project file or folder. |
| `ui:menu.file.open_recent` | Open recent | submenu | — | `always` | — | Recently opened projects, most recent first, and the Reopen Closed File row below them. |
| `ui:menu.file.reopen_closed` | Reopen Closed File | `cmd:sprite.reopen_closed { document: None }` | `Mod+Shift+T` (browser: not bound) | `closed_documents_available` | — | Reopens the newest retained closed document in a new tab (REQ-ASE-800, REQ-ASE-801). Last row of the Open recent submenu; disabled while `qry:sprite.closed_documents` is empty. On the web the row is the only surface, because `Mod+Shift+T` belongs to the browser (menus-predicates.md §4.2). |
| `ui:menu.file.import_sprite` | Import sprite… | `cmd:sprite.import` (file pick) | — | `project_open` | — | Imports an pixel editor-compatible sprite file. |
| `ui:menu.file.import_palette` | Import palette… | `cmd:palette.import` (file pick) | — | `project_open` | — | Imports a palette file. |
| `ui:menu.file.import_project` | Import project… | `cmd:project.import { source, mode }` (file pick of `FilePurpose::ProjectFile`; `mode` form field `ImportMode::KeepIds` or `ImportMode::Copy`, default `Copy`) | — | `always` | — | Imports a stored project as a new project (persistence/commands-project-document.md). `KeepIds` is refused by PER when a source id is open in the session. SCN-06 step 12. |
| `ui:menu.file.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.file.save` | Save | `cmd:project.save` | `Mod+S` | `project_dirty` | — | Saves the active project. |
| `ui:menu.file.revert` | Revert to saved | `cmd:document.revert { document: <active document>, confirmed: false }` (flow of documents-and-fullscreen.md §3.4; the confirmed form is submitted only after the Confirm modal) | — | `document_dirty` | — | Discards the unsaved changes of the active document and keeps it open (PER `cmd:document.revert`, ADR-0022 item 5). |
| `ui:menu.file.save_as` | Save as… | `cmd:project.save_as` (target choice of section 8) | `Mod+Shift+S` | `project_open` | — | Saves the project to a new location and rebinds the project to it. |
| `ui:menu.file.close_document` | Close document | `cmd:document.close` | `Mod+W` (browser `Mod+Alt+W`) | `document_open` | — | Closes the active document; asks when it is dirty. |
| `ui:menu.file.close_project` | Close project | `cmd:project.close` | — | `project_open` | — | Closes the project after the dirty check. |
| `ui:menu.file.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.file.export_sheet` | Export sprite sheet… | `cmd:sheet.export` | — | `sprite_active` | — | Exports a sprite sheet with its data file. |
| `ui:menu.file.export_package` | Export package… | `cmd:export.write` (profile form) | — | `project_open` | — | Writes the export profile's package to disk. |
| `ui:menu.file.export_profiles` | Export profiles… | `cmd:ui.modal_open { kind: ExportProfiles }` | — | `project_open` | — | Manages export profiles. |
| `ui:menu.file.export` | Export… | `cmd:export.compile` (profile form) | `Mod+E` (`ui:shortcut.export.compile`) | `project_open` | — | Compiles the selected export profile into a package; the package is written by `ui:menu.file.export_as`. |
| `ui:menu.file.export_as` | Export as… | `cmd:export.write` (file pick) | `Mod+Shift+E` | `project_open` | — | Writes the compiled package to a destination chosen in the picker (`cmd:ui.export_pick_destination`, section 5a of commands-queries.md). |
| `ui:menu.file.export_profile_new` | New export profile… | `cmd:export.profile_create` (form) | — | `project_open` | — | Creates an export profile. |
| `ui:menu.file.export_project` | Export project… | `cmd:project.export { project, location }` (target choice of section 8, save pick of `FilePurpose::ProjectFile`) | — | `project_open` | — | Copies the whole project store to the chosen target without rebinding it. SCN-06 step 19. |
| `ui:menu.file.export_area` | Export area… | `cmd:sprite.export_area { document: <active document>, sprite: <active sprite>, area: Selection }` (options form and file pick) | — (pixel editor names no chord) | `mask_active` | — | Exports the bounds of the selection of the active sprite as an image, with the options of Export as for a sprite (REQ-ASE-1120). Disabled while the sprite has no selection. |
| `ui:menu.file.sep_4` | — | — | — | — | — | Separator. |
| `ui:menu.file.quit` | Quit | `cmd:app.quit` | `Mod+Q` (browser `Mod+Alt+Q`) | `always` | — | Quits after the unsaved-changes check. |

**Revert to saved (ADR-0022 item 5).** PER defines `cmd:document.revert` (persistence/commands-document-activate-revert.md, closing DEF-PER-R7-921), so the File menu has the row `ui:menu.file.revert` above, between Save and Save as. It sits after Save because both act on the unsaved state. The row runs the flow of documents-and-fullscreen.md §3.4, which is the single confirmation path for discarding edits without closing.

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.file.place_linked` is defined in `panels/edit-fx-smart.md`.

**The items of the menu as definitions (WG-6729).** `menu.file.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.file.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.file
def menu.file.item :: app_state -> int -> ui.menu_item.
menu.file.item(State, I) :=
    ( I == 0 -> Entry(At(Name("new-project"), NoKey(), Auto(), 1001), view.label("New project…"), "", true, false, help.tip(1001), help.text(1001))
    ; I == 1 -> Entry(At(Name("new-sprite"), NoKey(), Auto(), 1002), view.label("New sprite…"), "Mod+N", menu.pred.project_open(State), false, help.tip(1002), help.text(1002))
    ; I == 2 -> Entry(At(Name("new-asset"), NoKey(), Auto(), 1003), view.label("New asset"), "", menu.pred.project_open(State), false, help.tip(1003), help.text(1003))
    ; I == 3 -> Separator()
    ; I == 4 -> Entry(At(Name("open"), NoKey(), Auto(), 1004), view.label("Open…"), "Mod+O", true, false, help.tip(1004), help.text(1004))
    ; I == 5 -> Sub(Name("open-recent"), view.label("Open recent"), [ Entry(At(Name("reopen-closed"), NoKey(), Auto(), 1005), view.label("Reopen Closed File"), "Mod+Shift+T", menu.pred.closed_documents_available(State), false, help.tip(1005), help.text(1005)) ], "", "")
    ; I == 6 -> Entry(At(Name("import-sprite"), NoKey(), Auto(), 1006), view.label("Import sprite…"), "", menu.pred.project_open(State), false, help.tip(1006), help.text(1006))
    ; I == 7 -> Entry(At(Name("import-palette"), NoKey(), Auto(), 1007), view.label("Import palette…"), "", menu.pred.project_open(State), false, help.tip(1007), help.text(1007))
    ; I == 8 -> Entry(At(Name("import-project"), NoKey(), Auto(), 1008), view.label("Import project…"), "", true, false, help.tip(1008), help.text(1008))
    ; I == 9 -> Separator()
    ; I == 10 -> Entry(At(Name("save"), NoKey(), Auto(), 1009), view.label("Save"), "Mod+S", menu.pred.project_dirty(State), false, help.tip(1009), help.text(1009))
    ; I == 11 -> Entry(At(Name("revert"), NoKey(), Auto(), 1010), view.label("Revert to saved"), "", menu.pred.document_dirty(State), false, help.tip(1010), help.text(1010))
    ; I == 12 -> Entry(At(Name("save-as"), NoKey(), Auto(), 1011), view.label("Save as…"), "Mod+Shift+S", menu.pred.project_open(State), false, help.tip(1011), help.text(1011))
    ; I == 13 -> Entry(At(Name("close-document"), NoKey(), Auto(), 1012), view.label("Close document"), "Mod+W", menu.pred.document_open(State), false, help.tip(1012), help.text(1012))
    ; I == 14 -> Entry(At(Name("close-project"), NoKey(), Auto(), 1013), view.label("Close project"), "", menu.pred.project_open(State), false, help.tip(1013), help.text(1013))
    ; I == 15 -> Separator()
    ; I == 16 -> Entry(At(Name("export-sheet"), NoKey(), Auto(), 1014), view.label("Export sprite sheet…"), "", menu.pred.sprite_active(State), false, help.tip(1014), help.text(1014))
    ; I == 17 -> Entry(At(Name("export-package"), NoKey(), Auto(), 1015), view.label("Export package…"), "", menu.pred.project_open(State), false, help.tip(1015), help.text(1015))
    ; I == 18 -> Entry(At(Name("export-profiles"), NoKey(), Auto(), 1016), view.label("Export profiles…"), "", menu.pred.project_open(State), false, help.tip(1016), help.text(1016))
    ; I == 19 -> Entry(At(Name("export"), NoKey(), Auto(), 1017), view.label("Export…"), "Mod+E", menu.pred.project_open(State), false, help.tip(1017), help.text(1017))
    ; I == 20 -> Entry(At(Name("export-as"), NoKey(), Auto(), 1018), view.label("Export as…"), "Mod+Shift+E", menu.pred.project_open(State), false, help.tip(1018), help.text(1018))
    ; I == 21 -> Entry(At(Name("export-profile-new"), NoKey(), Auto(), 1019), view.label("New export profile…"), "", menu.pred.project_open(State), false, help.tip(1019), help.text(1019))
    ; I == 22 -> Entry(At(Name("export-project"), NoKey(), Auto(), 1020), view.label("Export project…"), "", menu.pred.project_open(State), false, help.tip(1020), help.text(1020))
    ; I == 23 -> Entry(At(Name("export-area"), NoKey(), Auto(), 1021), view.label("Export area…"), "", menu.pred.mask_active(State), false, help.tip(1021), help.text(1021))
    ; I == 24 -> Separator()
    ; I == 25 -> Entry(At(Name("quit"), NoKey(), Auto(), 1022), view.label("Quit"), "Mod+Q", true, false, help.tip(1022), help.text(1022))
    ; I == 26 -> Entry(At(Name("place-linked-smart-object"), NoKey(), Auto(), 1023), view.label("Place linked smart object…"), "", menu.pred.sprite_active(State), false, help.tip(1023), help.text(1023))  ; Separator() ).

def menu.file.items :: app_state -> array(ui.menu_item).
menu.file.items(State) := array.tabulate(27, I, menu.file.item(State, I)).
```

## 2. Edit

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.edit.undo` | Undo | `cmd:history.undo` | `Mod+Z` | `undo_available` | — | Undoes the last change of the active document. |
| `ui:menu.edit.redo` | Redo | `cmd:history.redo` | `Mod+Y` (also `Mod+Shift+Z`) | `redo_available` | — | Redoes the last undone change. |
| `ui:menu.edit.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.edit.cut` | Cut | `cmd:clipboard.cut` | `Mod+X` | `mask_active` | — | Cuts the selection or the active layer's content. |
| `ui:menu.edit.copy` | Copy | `cmd:clipboard.copy` | `Mod+C` | `sprite_active` | — | Copies the selection to the clipboard. |
| `ui:menu.edit.copy_merged` | Copy merged | `cmd:clipboard.copy_merged` | `Mod+Shift+C` | `sprite_active` | — | Copies the selection of all visible layers. |
| `ui:menu.edit.paste` | Paste | `cmd:clipboard.paste` | `Mod+V` | `clipboard_has_content` | — | Pastes the clipboard at its origin. |
| `ui:menu.edit.paste_as_layer` | Paste as new layer | `cmd:clipboard.paste_as_new_layer` | `Mod+Shift+V` | `clipboard_has_content` | — | Pastes into a new layer of the active sprite. |
| `ui:menu.edit.paste_as_sprite` | Paste as new sprite | `cmd:clipboard.paste_as_new_sprite` | — | `clipboard_has_content` | — | Pastes into a new sprite. |
| `ui:menu.edit.new_sprite_from_selection` | New sprite from selection | `cmd:clipboard.new_sprite_from_selection` | `Mod+Alt+N` (browser: not bound; the browser profile gives `Mod+Alt+N` to New sprite, menus-predicates.md §4.2) | `mask_active` | — | Creates a document from the merged visible pixels under the selection (REQ-ASE-814, ADR-1155). |
| `ui:menu.edit.paste_system` | Paste from system clipboard | `cmd:clipboard.import_system` | — | `always` | — | Imports an image from the system clipboard. |
| `ui:menu.edit.layer_from_selection` | New layer from selection | `cmd:clipboard.layer_from_selection` | `Mod+J` | `mask_active` | — | Copies the selection to a new layer. |
| `ui:menu.edit.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.edit.transform` | Transform selection | `cmd:transform.apply` | `Mod+T` (browser: not bound) | `mask_active` | — | Applies the pending transform of the selection. |
| `ui:menu.edit.flip_horizontal` | Flip horizontal | `cmd:transform.flip { axis: Horizontal }` | — | `layer_editable` | — | Flips the selection or layer horizontally. |
| `ui:menu.edit.flip_vertical` | Flip vertical | `cmd:transform.flip { axis: Vertical }` | — | `layer_editable` | — | Flips the selection or layer vertically. |
| `ui:menu.edit.rotate_quarter` | Rotate 90° clockwise | `cmd:transform.rotate_quarter { turns: Cw90 }` | — | `layer_editable` | — | Rotates the selection or layer by a quarter turn. |
| `ui:menu.edit.insert_text` | Insert Text… | `cmd:ui.modal_open { kind: ParameterForm { command: cmd:draw.text } }` | — | `layer_editable` | — | Opens the Insert Text form; its OK sends one `cmd:draw.text` that writes the text at the centre of the viewport (ASE tools/text-tool.md section 6; M28). |

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.edit.transform_layer` and `ui:menu.edit.dither_tile_from_selection` are defined in `panels/edit-fx-transform.md` and `edit-dither-tiles.md`.

**The items of the menu as definitions (WG-6729).** `menu.edit.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.edit.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.edit
def menu.edit.item :: app_state -> int -> ui.menu_item.
menu.edit.item(State, I) :=
    ( I == 0 -> Entry(At(Name("undo"), NoKey(), Auto(), 2001), view.label("Undo"), "Mod+Z", menu.pred.undo_available(State), false, help.tip(2001), help.text(2001))
    ; I == 1 -> Entry(At(Name("redo"), NoKey(), Auto(), 2002), view.label("Redo"), "Mod+Y", menu.pred.redo_available(State), false, help.tip(2002), help.text(2002))
    ; I == 2 -> Separator()
    ; I == 3 -> Entry(At(Name("cut"), NoKey(), Auto(), 2003), view.label("Cut"), "Mod+X", menu.pred.mask_active(State), false, help.tip(2003), help.text(2003))
    ; I == 4 -> Entry(At(Name("copy"), NoKey(), Auto(), 2004), view.label("Copy"), "Mod+C", menu.pred.sprite_active(State), false, help.tip(2004), help.text(2004))
    ; I == 5 -> Entry(At(Name("copy-merged"), NoKey(), Auto(), 2005), view.label("Copy merged"), "Mod+Shift+C", menu.pred.sprite_active(State), false, help.tip(2005), help.text(2005))
    ; I == 6 -> Entry(At(Name("paste"), NoKey(), Auto(), 2006), view.label("Paste"), "Mod+V", menu.pred.clipboard_has_content(State), false, help.tip(2006), help.text(2006))
    ; I == 7 -> Entry(At(Name("paste-as-layer"), NoKey(), Auto(), 2007), view.label("Paste as new layer"), "Mod+Shift+V", menu.pred.clipboard_has_content(State), false, help.tip(2007), help.text(2007))
    ; I == 8 -> Entry(At(Name("paste-as-sprite"), NoKey(), Auto(), 2008), view.label("Paste as new sprite"), "", menu.pred.clipboard_has_content(State), false, help.tip(2008), help.text(2008))
    ; I == 9 -> Entry(At(Name("new-sprite-from-selection"), NoKey(), Auto(), 2009), view.label("New sprite from selection"), "Mod+Alt+N", menu.pred.mask_active(State), false, help.tip(2009), help.text(2009))
    ; I == 10 -> Entry(At(Name("paste-system"), NoKey(), Auto(), 2010), view.label("Paste from system clipboard"), "", true, false, help.tip(2010), help.text(2010))
    ; I == 11 -> Entry(At(Name("layer-from-selection"), NoKey(), Auto(), 2011), view.label("New layer from selection"), "Mod+J", menu.pred.mask_active(State), false, help.tip(2011), help.text(2011))
    ; I == 12 -> Separator()
    ; I == 13 -> Entry(At(Name("transform"), NoKey(), Auto(), 2012), view.label("Transform selection"), "Mod+T", menu.pred.mask_active(State), false, help.tip(2012), help.text(2012))
    ; I == 14 -> Entry(At(Name("flip-horizontal"), NoKey(), Auto(), 2013), view.label("Flip horizontal"), "", menu.pred.layer_editable(State), false, help.tip(2013), help.text(2013))
    ; I == 15 -> Entry(At(Name("flip-vertical"), NoKey(), Auto(), 2014), view.label("Flip vertical"), "", menu.pred.layer_editable(State), false, help.tip(2014), help.text(2014))
    ; I == 16 -> Entry(At(Name("rotate-quarter"), NoKey(), Auto(), 2015), view.label("Rotate 90° clockwise"), "", menu.pred.layer_editable(State), false, help.tip(2015), help.text(2015))
    ; I == 17 -> Entry(At(Name("insert-text"), NoKey(), Auto(), 2090), view.label("Insert Text…"), "", menu.pred.layer_editable(State), false, help.tip(2090), help.text(2090))
    ; I == 18 -> Entry(At(Name("transform-layer"), NoKey(), Auto(), 2091), view.label("Transform layer"), "", menu.pred.layer_editable(State), false, help.tip(2091), help.text(2091))
    ; I == 19 -> Entry(At(Name("dither-tile-from-selection"), NoKey(), Auto(), 2092), view.label("Dither tile from selection"), "", menu.pred.mask_active(State), false, help.tip(2092), help.text(2092))  ; Separator() ).

def menu.edit.items :: app_state -> array(ui.menu_item).
menu.edit.items(State) := array.tabulate(20, I, menu.edit.item(State, I)).
```

## 3. View

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.view.zoom_in` | Zoom in | `cmd:viewport.set_zoom { step: in }` | `Mod+=` | `document_open` | — | Increases the viewport's integer zoom level. |
| `ui:menu.view.zoom_out` | Zoom out | `cmd:viewport.set_zoom { step: out }` | `Mod+-` | `document_open` | — | Decreases the viewport's integer zoom level. |
| `ui:menu.view.zoom_actual` | Actual size (100 %) | `cmd:viewport.set_zoom { step: actual }` | `Mod+1` | `document_open` | — | Sets the display zoom to 1 (ADR-0976, input-mapping.md G-10, chord Ctrl+1). |
| `ui:menu.view.zoom_fit` | Fit to window | `cmd:viewport.fit` | `Mod+0` | `document_open` | — | Sets the display zoom by the single fit rule of viewport/state.md §3.5: the largest integer level not above the fit value, capped at 64 when the fit value is 1.0 or more; below 1.0, the largest of 0.0625, 0.125, 0.25 or 0.5 not above it; 0.0625 when none fits (input-mapping.md G-09, chord Ctrl+0). |
| `ui:menu.view.zoom_levels` | Zoom level | submenu | — | `document_open` | — | Pixel-perfect integer zoom levels; the submenu lists the six levels 1, 2, 4, 8, 16 and 32 of the levels 1 to 64 (rulings-r1 R5.3, REQ-ASE-807). |
| `ui:menu.view.zoom_level_1` | 1× | `cmd:viewport.set_zoom { step: Level(1) }` | `1` (canvas focus) | `document_open` | — | Zoom level 1. |
| `ui:menu.view.zoom_level_2` | 2× | `cmd:viewport.set_zoom { step: Level(2) }` | `2` (canvas focus) | `document_open` | — | Zoom level 2. |
| `ui:menu.view.zoom_level_4` | 4× | `cmd:viewport.set_zoom { step: Level(4) }` | `3` (canvas focus) | `document_open` | — | Zoom level 4. |
| `ui:menu.view.zoom_level_8` | 8× | `cmd:viewport.set_zoom { step: Level(8) }` | `4` (canvas focus) | `document_open` | — | Zoom level 8. |
| `ui:menu.view.zoom_level_16` | 16× | `cmd:viewport.set_zoom { step: Level(16) }` | `5` (canvas focus) | `document_open` | — | Zoom level 16 (REQ-ASE-807). |
| `ui:menu.view.zoom_level_32` | 32× | `cmd:viewport.set_zoom { step: Level(32) }` | `6` (canvas focus) | `document_open` | — | Zoom level 32 (REQ-ASE-807). |
| `ui:menu.view.tiled_mode` | Tiled mode | submenu | — | `sprite_active` | — | Repetition of the sprite in the viewport (REQ-ASE-809); drawing, selection, move and paste wrap into the canvas by the one rule of REQ-ASE-874 to REQ-ASE-876 (ADR-1201); session state, never saved. |
| `ui:menu.view.tiled_off` | None | `cmd:tool.set_tiled_mode { mode: Off }` | — | `sprite_active` | `ui:predicate.tiled_off` | Draws the sprite once. |
| `ui:menu.view.tiled_both` | Both axes | `cmd:tool.set_tiled_mode { mode: Both }` | — | `sprite_active` | `ui:predicate.tiled_both` | Repeats the sprite along x and y. |
| `ui:menu.view.tiled_x` | X axis | `cmd:tool.set_tiled_mode { mode: XAxis }` | — | `sprite_active` | `ui:predicate.tiled_x` | Repeats the sprite along x. |
| `ui:menu.view.tiled_y` | Y axis | `cmd:tool.set_tiled_mode { mode: YAxis }` | — | `sprite_active` | `ui:predicate.tiled_y` | Repeats the sprite along y. |
| `ui:menu.view.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.view.grid` | Show grid | `cmd:grid.set { visible: toggle }` | `Mod+'` | `document_open` | `ui:predicate.grid_visible` | Shows or hides the pixel grid overlay. |
| `ui:menu.view.rulers` | Show rulers | `cmd:viewport.set_overlay { overlay: rulers, visible: toggle }` | `Mod+R` (browser: not bound) | `document_open` | `ui:predicate.rulers_visible` | Shows or hides the rulers. |
| `ui:menu.view.guides` | Show guides | `cmd:viewport.set_overlay { overlay: guides, visible: toggle }` | `Mod+;` | `document_open` | `ui:predicate.guides_visible` | Shows or hides guides. |
| `ui:menu.view.grid_settings` | Grid settings… | `cmd:grid.set` (form) | — | `document_open` | — | Opens the grid settings dialog: size, offset and colour of the sprite grid (ASE `grid.set`). |
| `ui:menu.view.grid_reset` | Reset grid | `cmd:grid.reset` | — | `document_open` | — | Restores the default grid of the sprite (ASE `grid.reset`). |
| `ui:menu.view.clear_guides` | Clear guides | `cmd:guide.clear` | — | `document_open` | — | Deletes every guide of the sprite after confirmation (ASE `guide.clear`).
| `ui:menu.view.onion` | Onion skin | `cmd:onion.set { patch: OnionPatch.enabled }` | `Mod+Shift+O` | `sprite_active` | `ui:predicate.onion_enabled` | Shows neighbouring frames as overlays. |
| `ui:menu.view.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.view.canvas_fullscreen` | Canvas fullscreen | `cmd:ui.fullscreen_set { mode: toggle(Canvas) }` | `Mod+Shift+F` | `always` | `ui:predicate.canvas_fullscreen` | Hides panels and the menu bar to focus on the canvas. |
| `ui:menu.view.window_fullscreen` | Full screen window | `cmd:ui.fullscreen_set { mode: toggle(Window) }` | `F11` (native; not bound in the browser profile) | `always` | `ui:predicate.window_fullscreen` | Makes the window or page fill the screen. |
| `ui:menu.view.full_screen_preview` | Full screen preview | `ui.full_screen_preview` (opens the preview window) | `F8` | `sprite_active` | — | Shows the sprite as exported over the whole screen (REQ-ASE-1073). |
| `ui:menu.view.duplicate_view` | Duplicate view | `ui.duplicate_view` (opens a second tab on the same document) | — | `document_open` | — | A second view of the document with a copy of the view state (REQ-ASE-1072). |
| `ui:tab.menu.duplicate_view` | Duplicate view | `ui.duplicate_view` | — | `document_open` | — | The same entry in the context menu of a document tab. |
| `ui:menu.view.scroll_to_centre` | Scroll to center of canvas | `cmd:viewport.pan` (centre the sprite) | `Shift+Z` | `sprite_active` | — | Centres the sprite in the view keeping the zoom (REQ-ASE-1079). |
| `ui:tab.menu.copy_path` | Copy path | `ui.copy_document_path` | — | `document_saved` | — | Copies the document's file path as text (REQ-ASE-1079). |
| `ui:menu.view.status_bar` | Status bar | `cmd:prefs.set { change: ShowStatusBar(toggle) }` | — | `always` | `ui:predicate.status_bar_shown` | Shows or hides the status bar. |
| `ui:menu.view.tool_strip` | Tool strip | `cmd:prefs.set { change: ShowToolStrip(toggle) }` | — | `always` | `ui:predicate.tool_strip_shown` | Shows or hides the tool strip. |
| `ui:menu.view.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.view.show_extras` | Show extras | `cmd:tool.set_show { option: Extras, visible: toggle }` | `Mod+H` | `document_open` | `ui:predicate.show_extras` | Master switch of the helpers drawn over the canvas (REQ-ASE-877, ADR-1202); session state, never saved. |
| `ui:menu.view.show` | Show | submenu | — | `document_open` | — | The display toggles of the canvas helpers. |
| `ui:menu.view.show_layer_edges` | Layer edges | `cmd:tool.set_show { option: LayerEdges, visible: toggle }` | — | `document_open` | `ui:predicate.show_layer_edges` | Outlines the bounds of the active cel. |
| `ui:menu.view.show_selection_edges` | Selection edges | `cmd:tool.set_show { option: SelectionEdges, visible: toggle }` | — | `document_open` | `ui:predicate.show_selection_edges` | Shows the outline of the selection. |
| `ui:menu.view.show_auto_guides` | Auto guides | `cmd:tool.set_show { option: AutoGuides, visible: toggle }` | — | `document_open` | `ui:predicate.show_auto_guides` | Shows alignment lines to the cels of other layers while a move is in progress. |
| `ui:menu.view.show_brush_preview` | Brush preview | `cmd:tool.set_show { option: BrushPreview, visible: toggle }` | — | `document_open` | `ui:predicate.show_brush_preview` | Shows the stamp of the active brush at the pointer. |
| `ui:menu.view.show_brush_preview_in_preview` | Brush preview in Preview window | `cmd:tool.set_show { option: BrushPreviewInPreview, visible: toggle }` | — | `document_open` | `ui:predicate.show_brush_preview_in_preview` | Shows the stamp preview in the Preview window too (REQ-ASE-042). |

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.view.reference_boards` is defined in `panels/edit-reference-board.md`.

**The items of the menu as definitions (WG-6729).** `menu.view.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.view.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.view
def menu.view.item :: app_state -> int -> ui.menu_item.
menu.view.item(State, I) :=
    ( I == 0 -> Entry(At(Name("zoom-in"), NoKey(), Auto(), 3001), view.label("Zoom in"), "Mod+=", menu.pred.document_open(State), false, help.tip(3001), help.text(3001))
    ; I == 1 -> Entry(At(Name("zoom-out"), NoKey(), Auto(), 3002), view.label("Zoom out"), "Mod+-", menu.pred.document_open(State), false, help.tip(3002), help.text(3002))
    ; I == 2 -> Entry(At(Name("zoom-actual"), NoKey(), Auto(), 3003), view.label("Actual size (100 %)"), "Mod+1", menu.pred.document_open(State), false, help.tip(3003), help.text(3003))
    ; I == 3 -> Entry(At(Name("zoom-fit"), NoKey(), Auto(), 3004), view.label("Fit to window"), "Mod+0", menu.pred.document_open(State), false, help.tip(3004), help.text(3004))
    ; I == 4 -> Sub(Name("zoom-levels"), view.label("Zoom level"), [ Entry(At(Name("zoom-level-1"), NoKey(), Auto(), 3005), view.label("1×"), "1", menu.pred.document_open(State), false, help.tip(3005), help.text(3005))
                         , Entry(At(Name("zoom-level-2"), NoKey(), Auto(), 3006), view.label("2×"), "2", menu.pred.document_open(State), false, help.tip(3006), help.text(3006))
                         , Entry(At(Name("zoom-level-4"), NoKey(), Auto(), 3007), view.label("4×"), "3", menu.pred.document_open(State), false, help.tip(3007), help.text(3007))
                         , Entry(At(Name("zoom-level-8"), NoKey(), Auto(), 3008), view.label("8×"), "4", menu.pred.document_open(State), false, help.tip(3008), help.text(3008))
                         , Entry(At(Name("zoom-level-16"), NoKey(), Auto(), 3009), view.label("16×"), "5", menu.pred.document_open(State), false, help.tip(3009), help.text(3009))
                         , Entry(At(Name("zoom-level-32"), NoKey(), Auto(), 3010), view.label("32×"), "6", menu.pred.document_open(State), false, help.tip(3010), help.text(3010)) ], "", "")
    ; I == 5 -> Sub(Name("tiled-mode"), view.label("Tiled mode"), [ Entry(At(Name("tiled-off"), NoKey(), Auto(), 3011), view.label("None"), "", menu.pred.sprite_active(State), menu.pred.tiled_off(State), help.tip(3011), help.text(3011))
                         , Entry(At(Name("tiled-both"), NoKey(), Auto(), 3012), view.label("Both axes"), "", menu.pred.sprite_active(State), menu.pred.tiled_both(State), help.tip(3012), help.text(3012))
                         , Entry(At(Name("tiled-x"), NoKey(), Auto(), 3013), view.label("X axis"), "", menu.pred.sprite_active(State), menu.pred.tiled_x(State), help.tip(3013), help.text(3013))
                         , Entry(At(Name("tiled-y"), NoKey(), Auto(), 3014), view.label("Y axis"), "", menu.pred.sprite_active(State), menu.pred.tiled_y(State), help.tip(3014), help.text(3014)) ], "", "")
    ; I == 6 -> Separator()
    ; I == 7 -> Entry(At(Name("grid"), NoKey(), Auto(), 3015), view.label("Show grid"), "Mod+'", menu.pred.document_open(State), menu.pred.grid_visible(State), help.tip(3015), help.text(3015))
    ; I == 8 -> Entry(At(Name("rulers"), NoKey(), Auto(), 3016), view.label("Show rulers"), "Mod+R", menu.pred.document_open(State), menu.pred.rulers_visible(State), help.tip(3016), help.text(3016))
    ; I == 9 -> Entry(At(Name("guides"), NoKey(), Auto(), 3017), view.label("Show guides"), "Mod+;", menu.pred.document_open(State), menu.pred.guides_visible(State), help.tip(3017), help.text(3017))
    ; I == 10 -> Entry(At(Name("grid-settings"), NoKey(), Auto(), 3018), view.label("Grid settings…"), "", menu.pred.document_open(State), false, help.tip(3018), help.text(3018))
    ; I == 11 -> Entry(At(Name("grid-reset"), NoKey(), Auto(), 3019), view.label("Reset grid"), "", menu.pred.document_open(State), false, help.tip(3019), help.text(3019))
    ; I == 12 -> Entry(At(Name("clear-guides"), NoKey(), Auto(), 3020), view.label("Clear guides"), "", menu.pred.document_open(State), false, help.tip(3020), help.text(3020))
    ; I == 13 -> Entry(At(Name("onion"), NoKey(), Auto(), 3021), view.label("Onion skin"), "Mod+Shift+O", menu.pred.sprite_active(State), menu.pred.onion_enabled(State), help.tip(3021), help.text(3021))
    ; I == 14 -> Separator()
    ; I == 15 -> Entry(At(Name("canvas-fullscreen"), NoKey(), Auto(), 3022), view.label("Canvas fullscreen"), "Mod+Shift+F", true, menu.pred.canvas_fullscreen(State), help.tip(3022), help.text(3022))
    ; I == 16 -> Entry(At(Name("window-fullscreen"), NoKey(), Auto(), 3023), view.label("Full screen window"), "F11", true, menu.pred.window_fullscreen(State), help.tip(3023), help.text(3023))
    ; I == 17 -> Entry(At(Name("status-bar"), NoKey(), Auto(), 3024), view.label("Status bar"), "", true, menu.pred.status_bar_shown(State), help.tip(3024), help.text(3024))
    ; I == 18 -> Entry(At(Name("tool-strip"), NoKey(), Auto(), 3025), view.label("Tool strip"), "", true, menu.pred.tool_strip_shown(State), help.tip(3025), help.text(3025))
    ; I == 19 -> Separator()
    ; I == 20 -> Entry(At(Name("show-extras"), NoKey(), Auto(), 3026), view.label("Show extras"), "Mod+H", menu.pred.document_open(State), menu.pred.show_extras(State), help.tip(3026), help.text(3026))
    ; I == 21 -> Sub(Name("show"), view.label("Show"), [ Entry(At(Name("show-layer-edges"), NoKey(), Auto(), 3027), view.label("Layer edges"), "", menu.pred.document_open(State), menu.pred.show_layer_edges(State), help.tip(3027), help.text(3027))
                         , Entry(At(Name("show-selection-edges"), NoKey(), Auto(), 3028), view.label("Selection edges"), "", menu.pred.document_open(State), menu.pred.show_selection_edges(State), help.tip(3028), help.text(3028))
                         , Entry(At(Name("show-auto-guides"), NoKey(), Auto(), 3029), view.label("Auto guides"), "", menu.pred.document_open(State), menu.pred.show_auto_guides(State), help.tip(3029), help.text(3029))
                         , Entry(At(Name("show-brush-preview"), NoKey(), Auto(), 3030), view.label("Brush preview"), "", menu.pred.document_open(State), menu.pred.show_brush_preview(State), help.tip(3030), help.text(3030)) ], "", "")
    ; I == 22 -> Entry(At(Name("show-brush-preview-in-preview"), NoKey(), Auto(), 3031), view.label("Brush preview in Preview window"), "", menu.pred.document_open(State), menu.pred.show_brush_preview_in_preview(State), help.tip(3031), help.text(3031))
    ; I == 23 -> Entry(At(Name("reference-boards"), NoKey(), Auto(), 3032), view.label("Reference boards"), "", menu.pred.document_open(State), false, help.tip(3032), help.text(3032))  ; Separator() ).

def menu.view.items :: app_state -> array(ui.menu_item).
menu.view.items(State) := array.tabulate(24, I, menu.view.item(State, I)).
```

## 4. Image

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.image.brightness_contrast` | Brightness and contrast… | `cmd:image.brightness_contrast` (form) | — | `layer_editable` | — | Adjusts brightness and contrast of the selection or layer. |
| `ui:menu.image.hue_saturation` | Hue and saturation… | `cmd:image.hue_saturation` (form) | `Mod+U` | `layer_editable` | — | Adjusts hue, saturation and lightness. |
| `ui:menu.image.color_curves` | Color curves… | `cmd:image.color_curve` (form) | `Mod+M` | `layer_editable` | — | Applies a monotone colour curve. |
| `ui:menu.image.invert` | Invert colors | `cmd:image.invert` | — | `layer_editable` | — | Inverts colours of the selection or layer. |
| `ui:menu.image.replace_color` | Replace color… | `cmd:image.replace_color` (form) | — | `layer_editable` | — | Replaces one colour with another within a tolerance. |
| `ui:menu.image.outline` | Outline… | `cmd:image.outline` (form) | — | `layer_editable` | — | Adds a one-pixel outline around the content. |
| `ui:menu.image.despeckle` | Despeckle | `cmd:image.despeckle` | — | `layer_editable` | — | Removes isolated pixels. |
| `ui:menu.image.convolution` | Convolution filter… | `cmd:image.convolution` (form) | — | `layer_editable` | — | Applies a convolution kernel. |
| `ui:menu.image.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.image.convert_mode` | Color mode… | `cmd:image.convert_mode` (form) | — | `sprite_active` | — | Converts the sprite's colour mode. |
| `ui:menu.image.quantize` | Quantize… | `cmd:image.quantize` (form) | — | `sprite_active` | — | Reduces the colours to a palette with the dithering of ART. |
| `ui:menu.image.flatten` | Flatten | `cmd:image.flatten` | — | `sprite_active` | — | Merges all layers into one. |
| `ui:menu.image.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.image.canvas_size` | Canvas size… | `cmd:image.canvas_size` (form) | — | `sprite_active` | — | Changes the canvas size with an anchor. The one menu entry for canvas size: the command delegates to `cmd:sprite.resize_canvas`, which has no menu row of its own (structure/sprite.md section 1, DEF-UI-R4-483). |
| `ui:menu.image.sprite_size` | Sprite size… | `cmd:image.sprite_size` (form) | — | `sprite_active` | — | Scales the whole sprite. |
| `ui:menu.image.crop` | Crop to selection | `cmd:image.crop` | — | `mask_active` | — | Crops the canvas to the selection bounds. |
| `ui:menu.image.trim` | Trim | `cmd:image.trim` | — | `sprite_active` | — | Crops the canvas to the non-transparent content. |

**The items of the menu as definitions (WG-6729).** `menu.image.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.image.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.image
def menu.image.item :: app_state -> int -> ui.menu_item.
menu.image.item(State, I) :=
    ( I == 0 -> Entry(At(Name("brightness-contrast"), NoKey(), Auto(), 4001), view.label("Brightness and contrast…"), "", menu.pred.layer_editable(State), false, help.tip(4001), help.text(4001))
    ; I == 1 -> Entry(At(Name("hue-saturation"), NoKey(), Auto(), 4002), view.label("Hue and saturation…"), "Mod+U", menu.pred.layer_editable(State), false, help.tip(4002), help.text(4002))
    ; I == 2 -> Entry(At(Name("color-curves"), NoKey(), Auto(), 4003), view.label("Color curves…"), "Mod+M", menu.pred.layer_editable(State), false, help.tip(4003), help.text(4003))
    ; I == 3 -> Entry(At(Name("invert"), NoKey(), Auto(), 4004), view.label("Invert colors"), "", menu.pred.layer_editable(State), false, help.tip(4004), help.text(4004))
    ; I == 4 -> Entry(At(Name("replace-color"), NoKey(), Auto(), 4005), view.label("Replace color…"), "", menu.pred.layer_editable(State), false, help.tip(4005), help.text(4005))
    ; I == 5 -> Entry(At(Name("outline"), NoKey(), Auto(), 4006), view.label("Outline…"), "", menu.pred.layer_editable(State), false, help.tip(4006), help.text(4006))
    ; I == 6 -> Entry(At(Name("despeckle"), NoKey(), Auto(), 4007), view.label("Despeckle"), "", menu.pred.layer_editable(State), false, help.tip(4007), help.text(4007))
    ; I == 7 -> Entry(At(Name("convolution"), NoKey(), Auto(), 4008), view.label("Convolution filter…"), "", menu.pred.layer_editable(State), false, help.tip(4008), help.text(4008))
    ; I == 8 -> Separator()
    ; I == 9 -> Entry(At(Name("convert-mode"), NoKey(), Auto(), 4009), view.label("Color mode…"), "", menu.pred.sprite_active(State), false, help.tip(4009), help.text(4009))
    ; I == 10 -> Entry(At(Name("quantize"), NoKey(), Auto(), 4010), view.label("Quantize…"), "", menu.pred.sprite_active(State), false, help.tip(4010), help.text(4010))
    ; I == 11 -> Entry(At(Name("flatten"), NoKey(), Auto(), 4011), view.label("Flatten"), "", menu.pred.sprite_active(State), false, help.tip(4011), help.text(4011))
    ; I == 12 -> Separator()
    ; I == 13 -> Entry(At(Name("canvas-size"), NoKey(), Auto(), 4012), view.label("Canvas size…"), "", menu.pred.sprite_active(State), false, help.tip(4012), help.text(4012))
    ; I == 14 -> Entry(At(Name("sprite-size"), NoKey(), Auto(), 4013), view.label("Sprite size…"), "", menu.pred.sprite_active(State), false, help.tip(4013), help.text(4013))
    ; I == 15 -> Entry(At(Name("crop"), NoKey(), Auto(), 4014), view.label("Crop to selection"), "", menu.pred.mask_active(State), false, help.tip(4014), help.text(4014))
    ; I == 16 -> Entry(At(Name("trim"), NoKey(), Auto(), 4015), view.label("Trim"), "", menu.pred.sprite_active(State), false, help.tip(4015), help.text(4015))  ; Separator() ).

def menu.image.items :: app_state -> array(ui.menu_item).
menu.image.items(State) := array.tabulate(17, I, menu.image.item(State, I)).
```

## 5. Layer

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.new` | New layer | `cmd:layer.create` | `Mod+Shift+L` | `sprite_active` | — | Adds a layer above the active layer. |
| `ui:menu.layer.new_group` | New group | `cmd:layer.group` | — | `sprite_active` | — | Groups the selected layers. |
| `ui:menu.layer.ungroup` | Ungroup | `cmd:layer.ungroup` | — | `layer_selected` | — | Dissolves the active group. |
| `ui:menu.layer.go_to_next` | Go to next layer | `ui.layer_step { offset: 1 }` | `Up` (canvas focus) | `sprite_active` | — | Makes the next layer in browse order active, wrapping (REQ-ASE-1079). |
| `ui:menu.layer.go_to_previous` | Go to previous layer | `ui.layer_step { offset: -1 }` | `Down` (canvas focus) | `sprite_active` | — | Makes the previous layer in browse order active, wrapping (REQ-ASE-1079). |
| `ui:menu.layer.duplicate` | Duplicate layer | `cmd:layer.duplicate` | — | `layer_selected` | — | Copies the active layer. |
| `ui:menu.layer.delete` | Delete layer | `cmd:layer.delete` | `Delete` (layer focus) | `layer_editable` | — | Deletes the active layer after confirmation of its content. |
| `ui:menu.layer.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.layer.move_up` | Move up | `cmd:layer.move { placement: above the next sibling }` | — | `layer_editable` | — | Moves the layer above its neighbour. |
| `ui:menu.layer.move_down` | Move down | `cmd:layer.move { placement: below the previous sibling }` | — | `layer_editable` | — | Moves the layer below its neighbour. |
| `ui:menu.layer.merge_down` | Merge down | `cmd:layer.merge_down { document: <active document>, sprite: <active sprite>, layer: <active layer> }` (editor/pixel-editor/parity-gaps/layer-merge.md, REQ-ASE-821) | — (no default chord, because `Mod+E` is `cmd:sprite.export_file`) | `layer_mergeable_down` | — | Composites the active layer into the sibling layer directly below it and removes the active layer, as one undo entry. |
| `ui:menu.layer.properties` | Layer properties… | `cmd:ui.modal_open { kind: ParameterForm(layer.set_properties) }` | Shift+P | `layer_selected` | — | Edits name, visibility, opacity, blend mode and lock state: the Layer Properties dialog `ui:control.layer.properties` (`panels/animation-timeline.md`, ADR-1648). |
| `ui:menu.layer.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.layer.convert_background` | Convert background | `cmd:layer.convert_background` | — | `layer_selected` | — | Converts a locked background layer to a normal layer. |
| `ui:menu.layer.to_tilemap` | Convert to tilemap | `cmd:layer.convert_to_tilemap` | — | `layer_editable` | — | Converts the layer's cels to a tilemap layer. |

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.layer.new_adjustment`, `ui:menu.layer.new_vector`, `ui:menu.layer.new_text`, `ui:menu.layer.mask.add`, `ui:menu.layer.clip`, `ui:menu.layer.clone`, `ui:menu.layer.convert_to_smart_object` and `ui:menu.layer.rasterize` are defined (id, command, predicate, description) in `panels/edit-fx-stack.md`, `edit-fx-masks.md`, `edit-fx-smart.md` and `edit-vector-inspector.md`; the entries above are in that order.

**The items of the menu as definitions (WG-6729).** `menu.layer.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.layer.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.layer
def menu.layer.item :: app_state -> int -> ui.menu_item.
menu.layer.item(State, I) :=
    ( I == 0 -> Entry(At(Name("new"), NoKey(), Auto(), 5001), view.label("New layer"), "Mod+Shift+L", menu.pred.sprite_active(State), false, help.tip(5001), help.text(5001))
    ; I == 1 -> Entry(At(Name("new-group"), NoKey(), Auto(), 5002), view.label("New group"), "", menu.pred.sprite_active(State), false, help.tip(5002), help.text(5002))
    ; I == 2 -> Entry(At(Name("ungroup"), NoKey(), Auto(), 5003), view.label("Ungroup"), "", menu.pred.layer_selected(State), false, help.tip(5003), help.text(5003))
    ; I == 3 -> Entry(At(Name("duplicate"), NoKey(), Auto(), 5004), view.label("Duplicate layer"), "", menu.pred.layer_selected(State), false, help.tip(5004), help.text(5004))
    ; I == 4 -> Entry(At(Name("delete"), NoKey(), Auto(), 5005), view.label("Delete layer"), "Delete", menu.pred.layer_editable(State), false, help.tip(5005), help.text(5005))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("move-up"), NoKey(), Auto(), 5006), view.label("Move up"), "", menu.pred.layer_editable(State), false, help.tip(5006), help.text(5006))
    ; I == 7 -> Entry(At(Name("move-down"), NoKey(), Auto(), 5007), view.label("Move down"), "", menu.pred.layer_editable(State), false, help.tip(5007), help.text(5007))
    ; I == 8 -> Entry(At(Name("merge-down"), NoKey(), Auto(), 5008), view.label("Merge down"), "", menu.pred.layer_mergeable_down(State), false, help.tip(5008), help.text(5008))
    ; I == 9 -> Entry(At(Name("properties"), NoKey(), Auto(), 5009), view.label("Layer properties…"), "", menu.pred.layer_selected(State), false, help.tip(5009), help.text(5009))
    ; I == 10 -> Separator()
    ; I == 11 -> Entry(At(Name("convert-background"), NoKey(), Auto(), 5010), view.label("Convert background"), "", menu.pred.layer_selected(State), false, help.tip(5010), help.text(5010))
    ; I == 12 -> Entry(At(Name("to-tilemap"), NoKey(), Auto(), 5011), view.label("Convert to tilemap"), "", menu.pred.layer_editable(State), false, help.tip(5011), help.text(5011))
    ; I == 13 -> Entry(At(Name("new-adjustment-layer"), NoKey(), Auto(), 5012), view.label("New adjustment layer"), "", menu.pred.sprite_active(State), false, help.tip(5012), help.text(5012))
    ; I == 14 -> Entry(At(Name("new-vector-layer"), NoKey(), Auto(), 5013), view.label("New vector layer"), "", menu.pred.sprite_active(State), false, help.tip(5013), help.text(5013))
    ; I == 15 -> Entry(At(Name("new-text-layer"), NoKey(), Auto(), 5014), view.label("New text layer"), "", menu.pred.sprite_active(State), false, help.tip(5014), help.text(5014))
    ; I == 16 -> Entry(At(Name("add-mask"), NoKey(), Auto(), 5015), view.label("Add mask"), "", menu.pred.layer_selected(State), false, help.tip(5015), help.text(5015))
    ; I == 17 -> Entry(At(Name("clip-to-layer-below"), NoKey(), Auto(), 5016), view.label("Clip to layer below"), "", menu.pred.layer_selected(State), false, help.tip(5016), help.text(5016))
    ; I == 18 -> Entry(At(Name("clone-layer"), NoKey(), Auto(), 5017), view.label("Clone layer"), "", menu.pred.layer_selected(State), false, help.tip(5017), help.text(5017))
    ; I == 19 -> Entry(At(Name("convert-to-smart-object"), NoKey(), Auto(), 5018), view.label("Convert to smart object"), "", menu.pred.layer_selected(State), false, help.tip(5018), help.text(5018))
    ; I == 20 -> Entry(At(Name("rasterize"), NoKey(), Auto(), 5019), view.label("Rasterize"), "", menu.pred.layer_selected(State), false, help.tip(5019), help.text(5019))  ; Separator() ).

def menu.layer.items :: app_state -> array(ui.menu_item).
menu.layer.items(State) := array.tabulate(21, I, menu.layer.item(State, I)).
```

## 6. Select

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.select.all` | All | `cmd:mask.select_all` | `Mod+A` | `sprite_active` | — | Selects the whole canvas. |
| `ui:menu.select.none` | None | `cmd:mask.deselect` | `Mod+D` | `mask_active` | — | Clears the selection. |
| `ui:menu.select.reselect` | Reselect | `cmd:mask.reselect` | `Mod+Shift+D` | `sprite_active` | — | Restores the previous selection. |
| `ui:menu.select.invert` | Invert | `cmd:mask.invert` | `Mod+Shift+I` | `sprite_active` | — | Inverts the selection. |
| `ui:menu.select.modify` | Modify… | `cmd:mask.modify` (form) | — | `mask_active` | — | Expands, contracts or borders the selection. |
| `ui:menu.select.by_color` | Select by color… | `cmd:mask.select_by_color` (form) | — | `cel_selected` | — | Selects pixels of the given colour within a tolerance. |
| `ui:menu.select.layer_content` | Select layer content | `cmd:mask.select_layer_content` | — | `layer_selected` | — | Selects the non-transparent content of the active layer. |
| `ui:menu.select.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.select.save` | Save selection… | `cmd:mask.save` (form) | — | `sprite_active` | — | Stores the selection under a name. |
| `ui:menu.select.load` | Load selection… | `cmd:mask.load` (form) | — | `sprite_active` | — | Loads a stored selection. |
| `ui:menu.select.load_file` | Load from MSK file… | `cmd:mask.load_file` | — | `sprite_active` | — | Replaces the selection from a `.msk` file (REQ-ASE-1074). |
| `ui:menu.select.save_file` | Save to MSK file… | `qry:mask.encode_file` | — | `mask_active` | — | Writes the selection to a `.msk` file (REQ-ASE-1074). |
| `ui:menu.select.delete_saved` | Delete saved selection… | `cmd:mask.delete_saved` (form) | — | `sprite_active` | — | Deletes a stored selection. |
| `ui:menu.select.move` | Move selection… | `cmd:mask.move` (form) | — | `mask_active` | — | Moves the selection outline by an offset. |

**The items of the menu as definitions (WG-6729).** `menu.select.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.select.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.select
def menu.select.item :: app_state -> int -> ui.menu_item.
menu.select.item(State, I) :=
    ( I == 0 -> Entry(At(Name("all"), NoKey(), Auto(), 6001), view.label("All"), "Mod+A", menu.pred.sprite_active(State), false, help.tip(6001), help.text(6001))
    ; I == 1 -> Entry(At(Name("none"), NoKey(), Auto(), 6002), view.label("None"), "Mod+D", menu.pred.mask_active(State), false, help.tip(6002), help.text(6002))
    ; I == 2 -> Entry(At(Name("reselect"), NoKey(), Auto(), 6003), view.label("Reselect"), "Mod+Shift+D", menu.pred.sprite_active(State), false, help.tip(6003), help.text(6003))
    ; I == 3 -> Entry(At(Name("invert"), NoKey(), Auto(), 6004), view.label("Invert"), "Mod+Shift+I", menu.pred.sprite_active(State), false, help.tip(6004), help.text(6004))
    ; I == 4 -> Entry(At(Name("modify"), NoKey(), Auto(), 6005), view.label("Modify…"), "", menu.pred.mask_active(State), false, help.tip(6005), help.text(6005))
    ; I == 5 -> Entry(At(Name("by-color"), NoKey(), Auto(), 6006), view.label("Select by color…"), "", menu.pred.cel_selected(State), false, help.tip(6006), help.text(6006))
    ; I == 6 -> Entry(At(Name("layer-content"), NoKey(), Auto(), 6007), view.label("Select layer content"), "", menu.pred.layer_selected(State), false, help.tip(6007), help.text(6007))
    ; I == 7 -> Separator()
    ; I == 8 -> Entry(At(Name("save"), NoKey(), Auto(), 6008), view.label("Save selection…"), "", menu.pred.sprite_active(State), false, help.tip(6008), help.text(6008))
    ; I == 9 -> Entry(At(Name("load"), NoKey(), Auto(), 6009), view.label("Load selection…"), "", menu.pred.sprite_active(State), false, help.tip(6009), help.text(6009))
    ; I == 10 -> Entry(At(Name("delete-saved"), NoKey(), Auto(), 6010), view.label("Delete saved selection…"), "", menu.pred.sprite_active(State), false, help.tip(6010), help.text(6010))
    ; I == 11 -> Entry(At(Name("move"), NoKey(), Auto(), 6011), view.label("Move selection…"), "", menu.pred.mask_active(State), false, help.tip(6011), help.text(6011))  ; Separator() ).

def menu.select.items :: app_state -> array(ui.menu_item).
menu.select.items(State) := array.tabulate(12, I, menu.select.item(State, I)).
```

## 7. Notes on this file

- Commands `history.*`, `project.*`, `document.*` are owned by PER; the rows above name the commands PER must define (`_interfaces.md`).
- `cmd:viewport.*` rows are owned by the viewport directory; `_interfaces.md` lists the names this file depends on.
- A row whose action says `(form)` opens the command's parameter form (`ModalKind::ParameterForm`, command-palette.md §6) and submits the command
  with the entered payload. A row whose action says `(file pick)` submits the command after the boundary completes `Effect::PickFile`.
- The View chords follow the viewport keymap: `Mod+0` fit (row G-09) and `Mod+1` actual size (row G-10) (ADR-0976; input-mapping.md section 5).
- The shortcut elements named by other directories are defined here, one row each. `ui:shortcut.export.compile` is `Mod+E` (Ctrl+E), the
  Compile chord of `workspaces/export-compilation.md`; it runs `cmd:export.compile` for the selected profile, as `ui:menu.file.export` does.
[checks: PC-C3-1, PC-C3-2, PC-C3-3, AC-UI-2420.1]

The identifiers `ui:menu.file.export`, `ui:menu.file.export_as`, `ui:menu.file.export_profile_new` and `ui:shortcut.export.compile` are defined only in this file (section 1 and this table). The export area refers to them and defines no second row (DEF-UI-R2-972). [checks: AC-UI-2421.1, AC-UI-2421.2]

| Element | Chord | Command | Notes |
|---|---|---|---|
| `ui:shortcut.export.compile` | `Mod+E` | `cmd:export.compile` | Same action as `ui:menu.file.export`; a chord, not a menu row. |
  The chords `Mod+D`, `Mod+Shift+L`, `Mod+B`, `Mod+U`, `Mod+M`, `Mod+J`, `Mod+Shift+O`, `Mod+Shift+D`, `Mod+Shift+I`, `Mod+=`, `Mod+-`, `Mod+0`,
  `Mod+'`, `Mod+;` and `Mod+Y` are the Eidovra defaults of ADR-0497 §5.3; each is recorded there as an Eidovra decision for later verification.

## 8. Save and export targets (File > Save as, File > Export project)

`ui:menu.file.save_as` and `ui:menu.file.export_project` first show one target choice (a `ParameterForm` list, command-palette.md §6). The
choice sets the `StoreLocation` of PER (persistence/store-api.md `type:StoreLocation`) that goes into the command payload. The order is
the order of the rows below; the first row is the default. [checks: AC-UI-018.2, AC-UI-018.3, AC-UI-018.4]

| Host | Order | Choice label | `StoreLocation` set | Offered by |
|---|---|---|---|---|
| Native | 1 | File or folder on this computer | `Native { path }` from the picker answer (`Effect::PickFile`, save request of `FilePurpose::ProjectFile`) | `save_as` and `export_project` |
| Browser | 1 | Browser storage (this site) | `Opfs { name }`, where `name` is the text typed in the form, `[a-z0-9._-]{1,128}` | `save_as` and `export_project` |
| Browser | 2 | A file on this computer | `BrowserHandle { token }` from the browser save picker; offered only when the host reports the picker capability, otherwise the row is omitted | `save_as` and `export_project` |
| Browser | 3 | Download | `Download { file_name }`, write-only | `export_project` only |

`Download` is never offered by `save_as`, because `save_as` rebinds the project to its location and a download cannot be read back
(store-api.md). A browser save into the origin-private store is therefore `save_as` with row 1, and the export of the same project as a
download is `export_project` with row 3; both are reachable from the File menu. A `StoreLocation` refused by the host is reported with
`err:store.location_invalid`; a path outside SEC's scope is reported as `err:permission.path_refused` (commands-queries.md §6). After a
successful `save_as` the status bar segment `ui:statusbar.app` shows `Ready` and the title of the project shows the new location. [checks: AC-UI-018.5, AC-UI-018.6, AC-UI-018.7, AC-UI-018.8]

## 9. Requirements

### REQ-UI-018 — Project import and export are reachable from the File menu

- **Statement:** `cmd:project.import` and `cmd:project.export` each have one File menu row, and the browser save choice offers the targets of section 8 in that order.
- **Priority:** must

#### AC-UI-018.1 — Rows and targets

- **Criterion:** In each of the 2 profiles and in both capability states of the browser save picker, the File menu contains `ui:menu.file.import_project` and `ui:menu.file.export_project` with the commands of section 1, and the target choices of `save_as` and `export_project` equal the rows of section 8 for that host and capability, in that order, with 0 deviations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profiles(2), browser_save_picker_capability_states(2)].
do := [open_file_menu(each_profile_and_capability)].
expect := [file_menu_contains("ui:menu.file.import_project") == true, file_menu_contains("ui:menu.file.export_project") == true, row_commands_match_section_1 == true, save_as_target_choices == section_8_rows_for_host, export_project_target_choices == section_8_rows_for_host, target_choices_in_section_8_order == true, deviations == 0].
```

#### AC-UI-018.2 — Save as and export project show a target choice first
- **Criterion:** In each of the 2 profiles, activating `ui:menu.file.save_as` and `ui:menu.file.export_project` shows a `ParameterForm` target choice list before any command is sent, in 100 percent of the 2 activations. Fails when either activation sends a command before the choice list is shown or shows a different modal kind.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profiles(2), host("native"), host("browser")].
do := [click("ui:menu.file.save_as"), click("ui:menu.file.export_project")].
expect := [first_modal_kind_save_as == ParameterForm(), first_modal_kind_export_project == ParameterForm(), envelopes_before_choice == 0].
```

#### AC-UI-018.3 — The chosen target sets the payload's StoreLocation
- **Criterion:** For each target row of section 8 offered by `ui:menu.file.save_as` and `ui:menu.file.export_project`, the `StoreLocation` in the command payload equals the `StoreLocation` set by the chosen row, in every case. Fails when any payload holds a different `StoreLocation` from the chosen row's.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host("native"), host("browser"), target_choice_rows_of_section_8()].
do := [choose_row("ui:menu.file.save_as", Row), choose_row("ui:menu.file.export_project", Row)].
expect := [payload_store_location == chosen_store_location].
```

#### AC-UI-018.4 — Target choices are in row order with row 1 as default
- **Criterion:** For each host of section 8 the target choice list of `save_as` and `export_project` equals the rows of section 8 for that host in row order, and its first element is the default. Fails when any host's list is in another order or its default is not row 1.

- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(H, store_host,
        holds(target_choice_labels(H) == target_rows_in_order(H)
              and default_target(H) == array.at(target_choice_labels(H), 0))).
evidence := exhaustive.
```

#### AC-UI-018.5 — Download is never offered by save as
- **Criterion:** In the browser host, the target choice list of `ui:menu.file.save_as` contains no `Download` row, in 100 percent of the 2 profiles. Fails when the list contains a row whose `StoreLocation` is `Download`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profiles(2), host("browser")].
do := [click("ui:menu.file.save_as")].
expect := [save_as_choice_rows_contain_download == false].
```

#### AC-UI-018.6 — Both browser save targets are reachable from the File menu
- **Criterion:** In the browser host the File menu reaches the origin-private browser save as `ui:menu.file.save_as` with row 1, and the download as `ui:menu.file.export_project` with row 3, both from the File menu. Fails when either path is missing from the File menu or reaches another row.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [host("browser")].
do := [open_menu("ui:menu.file"), choose_row("ui:menu.file.save_as", 1), choose_row("ui:menu.file.export_project", 3)].
expect := [origin_private_save_reached_by_save_as_row_1 == true, download_reached_by_export_project_row_3 == true].
```

#### AC-UI-018.7 — A refused StoreLocation is reported with its code
- **Criterion:** When the host refuses a `StoreLocation` sent by `save_as` or `export_project`, the command returns `Err("store.location_invalid")`. Fails when the host refusal is reported with any other code or is not reported.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_double("refuses every StoreLocation")].
do := [submit("ui:menu.file.save_as", refused_location), submit("ui:menu.file.export_project", refused_location)].
expect := [command_result_save_as == Err("store.location_invalid"), command_result_export_project == Err("store.location_invalid")].
```

#### AC-UI-018.8 — A save outside the SEC scope is refused with its code
- **Criterion:** A save of `save_as` to a path outside the scope of SEC is reported as `Err("permission.path_refused")`, in every case of 100 generated paths outside the scope. Fails when any such path is accepted or reported with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "paths outside the SEC scope")].
do := [submit("ui:menu.file.save_as", generated_path)].
expect := [command_result == Err("permission.path_refused")].
```

## 9. Parity rows (REQ-ASE-800, REQ-ASE-807, REQ-ASE-809, REQ-ASE-814)

### REQ-UI-144 — The menus carry the parity commands

- **Statement:** The rows `ui:menu.file.reopen_closed`, `ui:menu.edit.new_sprite_from_selection`, `ui:menu.view.zoom_level_16`, `ui:menu.view.zoom_level_32`, the four rows of the Tiled mode submenu, `ui:menu.sprite.transfer_from_document` and `ui:menu.render.render_canonical` exist, each names the one canonical command of its owner, and each is enabled only by its predicate.
- **Priority:** must

#### AC-UI-144.1 — Rows, commands and predicates

- **Criterion:** For the 10 rows named in the statement, the row exists with the stated command and payload note, and over 200 generated `MenuContext` values the enabled state equals its predicate (`closed_documents_available`, `mask_active`, `document_open`, `sprite_active`, `transfer_source_available`, `render_binding_focused`), the Tiled mode rows are checked exactly when `tiled_mode` equals their mode (one checked row of four), and `Mod+Shift+T` and `Mod+Alt+N` are bound to their rows in the native profile (`Mod+Alt+N` to `cmd:clipboard.new_sprite_from_selection`) and `Mod+Alt+N` is bound to `cmd:sprite.create` only in the browser profile, with 0 differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, parity_row, holds(ui.row_exists(R) and ui.row_names_command(R))) & all(C, menu_context, all(R, parity_row, holds(ui.row_enabled(R, C) == ui.row_predicate_value(R, C)))) & all(C, menu_context, all(M, tiled_mode_value, holds(ui.tiled_row_checked(M, C) == (ui.tiled_mode(C) == M))) & holds(ui.checked_tiled_row_count(C) == 1)) & holds(ui.chord_bound_to("Mod+Shift+T", native_profile()) == ui.row_command("ui:menu.file.reopen_closed") and ui.chord_bound_to("Mod+Alt+N", native_profile()) == "cmd:clipboard.new_sprite_from_selection" and ui.chord_bound_to("Mod+Alt+N", browser_profile()) == "cmd:sprite.create").
evidence := [exhaustive, sampled(gen.MenuContext, 200), sampled(gen.MenuContext, 200), concrete].
```

## 10. Merge Down row

### REQ-UI-149 — The Layer menu and the layer context menu carry Merge Down

- **Statement:** The row `ui:menu.layer.merge_down` exists in the Layer menu and in `ui:context.layer`, runs `cmd:layer.merge_down` (REQ-ASE-821) for the active layer, has no default chord, and is enabled exactly when `layer_mergeable_down` holds.
- **Priority:** must

#### AC-UI-149.1 — Row, command and predicate

- **Criterion:** Over 300 generated sprites with 1 to 8 layers (image, group, tilemap and reference layers, locked and hidden flags set at random, nested groups to depth 3) and each layer made active in turn, the row `ui:menu.layer.merge_down` is enabled exactly when the active layer is an unlocked, visible image layer and the sibling directly below it in the same parent is a visible image layer (the preconditions of `cmd:layer.merge_down`), 0 differences between the predicate and the refusal-free outcome of the command, activating an enabled row issues exactly 1 envelope of `cmd:layer.merge_down` with the active document, sprite and layer, no chord of the native or the browser profile is bound to the row, and `ui:context.layer` lists the row between `ui:menu.layer.move_down` and `ui:menu.layer.properties`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, sprite_layers_case, holds(array.all(ui.layers_of(S), L => ui.merge_down_enabled(S, L) == (ui.unlocked_visible_image(L) and ui.below_visible_image(S, L)) and ui.merge_down_enabled(S, L) == ui.merge_down_not_refused(S, L) and ((\+ ui.merge_down_enabled(S, L)) or (ui.envelope_count_on_activation(S, L) == 1 and ui.envelope_command(S, L) == "cmd:layer.merge_down" and ui.envelope_target(S, L) == ui.target_of(S, L))))))
    & holds(ui.no_chord_bound_to_row("ui:menu.layer.merge_down"))
    & holds(ui.context_layer_between("ui:menu.layer.merge_down", "ui:menu.layer.move_down", "ui:menu.layer.properties")).
evidence := [sampled(gen.SpriteLayers(8), 300), concrete, concrete].
```

### REQ-UI-2420 — A menu row with a file pick submits after the pick
- **Statement:** A row whose action says `(file pick)` submits its command only after the boundary completes `Effect::PickFile`, and never before.
- **Priority:** must

#### AC-UI-2420.1 — Submission order
- **Criterion:** For each row of the File menu whose action says `(file pick)`, activating the row sends the command only after `Effect::PickFile` has completed, with zero commands sent before the pick completes. Fails when any row sends its command before the pick completes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [file_pick_rows_of("ui:menu.file")].
do := [activate(file_pick_row), complete_effect("PickFile")].
expect := [commands_sent_before_pick_completed == 0, command_submitted_after_pick_completed == true].
```

### REQ-UI-2421 — Export row identifiers are defined once
- **Statement:** The identifiers `ui:menu.file.export`, `ui:menu.file.export_as`, `ui:menu.file.export_profile_new` and `ui:shortcut.export.compile` are defined in this file only, and the export area defines no second row for them.
- **Priority:** must

#### AC-UI-2421.1 — Defined in this file only
- **Criterion:** Each of the four identifiers `ui:menu.file.export`, `ui:menu.file.export_as`, `ui:menu.file.export_profile_new` and `ui:shortcut.export.compile` has its definition in this file and in no other file of the specification. Fails when a definition of any of the four is found in another file.

```formal
statement := all(I, export_menu_identifier,
        holds(identifier.defining_files(I) == ["spec/frontend/application-shell/menus-file-edit-view-image-layer-select.md"])).
evidence := static("definition scan of the four identifiers across spec/").
```
- **Verification:** static-analysis
- **Class:** exact

#### AC-UI-2421.2 — No second row in the export area
- **Criterion:** The export area of `spec/frontend/workspaces/export-compilation.md` defines no table row for any of the four identifiers of REQ-UI-2421, so the count of such rows is zero. Fails when the export area holds a table row whose id is one of the four identifiers.

```formal
statement := all(I, export_menu_identifier,
        holds(identifier.rows_in_export_area(I) == 0)).
evidence := static("row scan of the export area against the four identifiers").
```
- **Verification:** static-analysis
- **Class:** exact

### REQ-UI-2660 — Menu headers open their menus and form rows open their forms

- **Statement:** Each menu header opens its menu and runs no action, and a row whose action says `(form)` opens the command's parameter form and submits the command with the payload entered in the form.
- **Priority:** must

#### AC-UI-2660.1 — Headers open their menus and run nothing

- **Criterion:** Activating each of the 18 menu headers of section 0 in turn opens its menu and submits no command. Fails when a header does not open its menu or any command is submitted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [app_state_initial(), menu_headers(["ui:menu.file", "ui:menu.edit", "ui:menu.view", "ui:menu.image", "ui:menu.layer", "ui:menu.select", "ui:menu.sprite", "ui:menu.generate", "ui:menu.geometry", "ui:menu.three_d", "ui:menu.rig", "ui:menu.animation", "ui:menu.physics", "ui:menu.scene", "ui:menu.tools", "ui:menu.window", "ui:menu.settings", "ui:menu.help"])].
do := [for_each(H, menu_headers, [click(H)])].
expect := [menus_opened == 18, commands_submitted == 0].
```

#### AC-UI-2660.2 — Form rows open the parameter form and submit the entered payload

- **Criterion:** Activating each row of sections 1 to 6 of this file whose action says `(form)` opens the parameter form of its command, and submitting the form submits that command with the payload entered in the form. Fails when a `(form)` row opens no form, submits another command, or submits a payload other than the one entered.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [form_rows("sections 1 to 6 of this file, rows whose action says (form)"), payloads_entered("one valid payload per form row")].
do := [for_each(R, form_rows, [click(R), submit_form(R)])].
expect := [parameter_form_opened_for_each == true, submitted_command_equals_row_command == true, submitted_payload_equals_entered == true].
```

### REQ-UI-2661 — The View chords and the export compile chord act as their rows state

- **Statement:** The View chords `Mod+0` and `Mod+1` act on the viewport as the viewport keymap states, and `ui:shortcut.export.compile` runs `cmd:export.compile` for the selected profile, as `ui:menu.file.export` does.
- **Priority:** must

#### AC-UI-2661.1 — View chords fit the view and show actual size

- **Criterion:** With a document open, `Mod+0` fits the view to the document and `Mod+1` sets the display zoom to 1 (actual size, 100 %). Fails when `Mod+0` leaves the view unfitted or `Mod+1` leaves the display zoom at any other value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [document_open(), viewport_not_fitted()].
do := [key("Mod+0"), key("Mod+1")].
expect := [view_fitted_after_mod0 == true, display_zoom_after_mod1 == 1].
```

#### AC-UI-2661.2 — The export compile chord runs the export of the selected profile

- **Criterion:** With an export profile selected, pressing `ui:shortcut.export.compile` (`Mod+E`) runs `cmd:export.compile` for the selected profile, the same command and profile that `ui:menu.file.export` runs. Fails when the chord runs another command or runs it for another profile.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profile_selected("selected export profile")].
do := [key("ui:shortcut.export.compile"), click("ui:menu.file.export")].
expect := [chord_command == "cmd:export.compile", chord_profile == selected_profile, chord_command == menu_command, chord_profile == menu_profile].
```

### REQ-UI-2662 — Save as shows Ready and the new location after a successful save

- **Statement:** After a successful `ui:menu.file.save_as`, the status bar segment `ui:statusbar.app` shows `Ready` and the title of the project shows the new location.
- **Priority:** must

#### AC-UI-2662.1 — Status segment and title after save as

- **Criterion:** After `ui:menu.file.save_as` succeeds for a new location, the status bar segment `ui:statusbar.app` shows `Ready` and the title of the project shows that location. Fails when the segment shows any other text or the title shows another location.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_open(), save_target_rows("section 8 of this file")].
do := [click("ui:menu.file.save_as"), choose_row("ui:menu.file.save_as", 1), submit("ui:menu.file.save_as", new_location)].
expect := [statusbar_app_text == "Ready", project_title_location == new_location].
```

### TEST-UI-2420 — File pick submission order
- **Verifies:** AC-UI-2420.1
- **Method:** ui-interaction

### TEST-UI-2421 — Export identifiers defined once
- **Verifies:** AC-UI-2421.1, AC-UI-2421.2
- **Method:** static-analysis

### TEST-UI-2422 — Save and export targets
- **Verifies:** AC-UI-018.2, AC-UI-018.3, AC-UI-018.4, AC-UI-018.5, AC-UI-018.6, AC-UI-018.7, AC-UI-018.8
- **Method:** ui-interaction and integration tests of the File menu targets, with a static check of the row order

### TEST-UI-2660 — Menu headers and form rows

- **Verifies:** AC-UI-2660.1, AC-UI-2660.2
- **Method:** ui-interaction

### TEST-UI-2661 — View chords and the export compile chord

- **Verifies:** AC-UI-2661.1, AC-UI-2661.2
- **Method:** ui-interaction

### TEST-UI-2662 — Save as status and title

- **Verifies:** AC-UI-2662.1
- **Method:** ui-interaction
