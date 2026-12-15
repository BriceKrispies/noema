# Menus: Sprite, Generate, Geometry, 3D, Rig

Owner: UI. Row format, predicate names and the rules of [menus-predicates.md](menus-predicates.md) §1 and §2 apply. The header
rows of all menus are in [menus-file-edit-view-image-layer-select.md](menus-file-edit-view-image-layer-select.md) §0.
Payload notes: `(form)` opens the command's parameter form; `toggle(x)` follows menus-predicates.md §1 rule 7.

## 1. Sprite

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.sprite.properties` | Sprite properties… | `cmd:sprite.set_properties` (form) | — | `sprite_active` | — | Edits the sprite's colour mode, pixel ratio and user data. |
| `ui:menu.sprite.duplicate` | Duplicate sprite | `cmd:sprite.duplicate` | — | `sprite_active` | — | Copies the sprite with its frames, layers and cels. |
| `ui:menu.sprite.delete` | Delete sprite | `cmd:sprite.delete` | — | `sprite_active` | — | Deletes the sprite after confirmation. |
| `ui:menu.sprite.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.sprite.new_frame` | New frame | `cmd:frame.create` | — | `sprite_active` | — | Adds a frame after the active frame. |
| `ui:menu.sprite.duplicate_frame` | Duplicate frame | `cmd:frame.duplicate` | — | `frame_selected` | — | Copies the active frame. |
| `ui:menu.sprite.delete_frame` | Delete frame | `cmd:frame.delete` | — | `frame_selected` | — | Deletes the selected frames. |
| `ui:menu.sprite.reverse_frames` | Reverse frames | `cmd:frame.reverse` | — | `frame_selected` | — | Reverses the order of the selected frames. |
| `ui:menu.sprite.frame_duration` | Frame duration… | `cmd:frame.set_duration` (form) | — | `frame_selected` | — | Sets the duration of the selected frames in milliseconds. |
| `ui:menu.sprite.play` | Play | `cmd:frame.play` | — | `sprite_active` | — | Starts playback of the active tag or the whole sprite. |
| `ui:menu.sprite.stop` | Stop | `cmd:frame.stop` | — | `sprite_active` | — | Stops playback. |
| `ui:menu.sprite.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.sprite.new_tag` | New tag… | `cmd:tag.create` (form) | — | `sprite_active` | — | Creates a tag over the selected frames. |
| `ui:menu.sprite.tag_properties` | Tag properties… | `cmd:tag.set_properties` (form) | — | `tag_selected` | — | Edits the name, direction, repeat and colour of the tag. |
| `ui:menu.sprite.delete_tag` | Delete tag | `cmd:tag.delete` | — | `tag_selected` | — | Deletes the tag; frames are kept. |
| `ui:menu.sprite.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.sprite.new_slice` | New slice… | `cmd:slice.create` (form) | — | `sprite_active` | — | Creates a slice from the selection. |
| `ui:menu.sprite.new_tileset` | New tileset… | `cmd:tileset.create` (form) | — | `sprite_active` | — | Creates a tileset with the tile size given. |
| `ui:menu.sprite.new_tilemap` | New tilemap layer | `cmd:tilemap.create` | — | `sprite_active` | — | Creates a tilemap layer over a tileset. |
| `ui:menu.sprite.new_guide` | New guide… | `cmd:guide.create` (form) | — | `sprite_active` | — | Adds a horizontal or vertical guide at a position. |
| `ui:menu.sprite.transfer_from_document` | Paste from another document… | `cmd:sprite.transfer` (form) | — | `transfer_source_available` | — | Copies the frames, layers or cels selected in the timeline of another open sprite into the active sprite (REQ-PXL-811 to REQ-PXL-813; form below). |
| `ui:menu.sprite.import_sheet` | Import sprite sheet… | `cmd:sheet.import` (file pick) | — | `project_open` | — | Imports frames from a sprite sheet and its data file. |
| `ui:menu.cel.new_cel` | New cel | `cmd:cel.create` | — | `sprite_active` | — | Creates an empty cel of the selected layer at the selected frame (PXL cels.md). |
| `ui:menu.cel.clear` | Clear cel | `cmd:cel.delete` | `Delete` (timeline focus) | `cel_selected` | — | Clears the selected cels (PXL cels.md, timeline behaviour §2). |
| `ui:menu.cel.link` | Link to cel… | `cmd:cel.link` (form) | — | `cel_selected` | — | Links the selected cels to a source cel (PXL cels.md). |
| `ui:menu.cel.unlink` | Unlink cel | `cmd:cel.unlink` | — | `cel_selected` | — | Makes a linked cel independent (PXL cels.md). |
| `ui:menu.slice.new_key` | New slice key | `cmd:slice.set_key` (form) | — | `sprite_active` | — | Sets the key of the selected slice at the current frame (PXL slices.md). |
| `ui:menu.slice.delete_key` | Delete slice key | `cmd:slice.delete_key` | — | `frame_selected` | — | Deletes the key of the selected slice at the current frame (PXL slices.md). |
| `ui:menu.slice.delete` | Delete slice | `cmd:slice.delete` | `Delete` (slice selected) | `sprite_active` | — | Deletes the selected slice (PXL slices.md). |
| `ui:menu.tileset.remove_unused` | Remove unused tiles | `cmd:tileset.remove_unused` | — | `sprite_active` | — | Removes unreferenced tiles from the tileset (PXL tilesets.md). |

**Slice rows added by WG-6836** (additional rows of the Slice submenu; the item definitions below index the table above and are not changed by them: the rows are appended to `menu.sprite.items` by the implementation that adds them).

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.slice.copy` | Copy slices | `cmd:slice.copy` | `Mod+C` (slice selected) | `sprite_active` | — | Copies the selected slices with their keys at the current frame (`classic-gaps/slice-ops.md`). |
| `ui:menu.slice.paste` | Paste slices | `cmd:slice.paste` | `Mod+V` (slice selected) | `sprite_active` | — | Pastes the copied slices at the current frame (`classic-gaps/slice-ops.md`). |
| `ui:menu.slice.duplicate` | Duplicate slices | `cmd:slice.duplicate` | — | `sprite_active` | — | Duplicates the selected slices with all their keys (`classic-gaps/slice-ops.md`). |

The Cel, Slice and Tileset rows are rows of this menu's submenus. Their ids name the object kind that the owning PXL documents cite
(DEF-UI-R1-400); each row's command is the one those documents name.

Rows appended by the owner decisions of 2026-12-12 (ADR-1521), after the rows above, so no existing `Entry` id changes: `ui:menu.sprite.hardware_profile` is defined in `panels/edit-hardware-profile.md`.

**The items of the menu as definitions (WG-6729).** `menu.sprite.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.sprite.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.sprite
def menu.sprite.item :: app_state -> int -> ui.menu_item.
menu.sprite.item(State, I) :=
    ( I == 0 -> Entry(At(Name("properties"), NoKey(), Auto(), 7001), view.label("Sprite properties…"), "", menu.pred.sprite_active(State), false, help.tip(7001), help.text(7001))
    ; I == 1 -> Entry(At(Name("duplicate"), NoKey(), Auto(), 7002), view.label("Duplicate sprite"), "", menu.pred.sprite_active(State), false, help.tip(7002), help.text(7002))
    ; I == 2 -> Entry(At(Name("delete"), NoKey(), Auto(), 7003), view.label("Delete sprite"), "", menu.pred.sprite_active(State), false, help.tip(7003), help.text(7003))
    ; I == 3 -> Separator()
    ; I == 4 -> Entry(At(Name("new-frame"), NoKey(), Auto(), 7004), view.label("New frame"), "", menu.pred.sprite_active(State), false, help.tip(7004), help.text(7004))
    ; I == 5 -> Entry(At(Name("duplicate-frame"), NoKey(), Auto(), 7005), view.label("Duplicate frame"), "", menu.pred.frame_selected(State), false, help.tip(7005), help.text(7005))
    ; I == 6 -> Entry(At(Name("delete-frame"), NoKey(), Auto(), 7006), view.label("Delete frame"), "", menu.pred.frame_selected(State), false, help.tip(7006), help.text(7006))
    ; I == 7 -> Entry(At(Name("reverse-frames"), NoKey(), Auto(), 7007), view.label("Reverse frames"), "", menu.pred.frame_selected(State), false, help.tip(7007), help.text(7007))
    ; I == 8 -> Entry(At(Name("frame-duration"), NoKey(), Auto(), 7008), view.label("Frame duration…"), "", menu.pred.frame_selected(State), false, help.tip(7008), help.text(7008))
    ; I == 9 -> Entry(At(Name("play"), NoKey(), Auto(), 7009), view.label("Play"), "", menu.pred.sprite_active(State), false, help.tip(7009), help.text(7009))
    ; I == 10 -> Entry(At(Name("stop"), NoKey(), Auto(), 7010), view.label("Stop"), "", menu.pred.sprite_active(State), false, help.tip(7010), help.text(7010))
    ; I == 11 -> Separator()
    ; I == 12 -> Entry(At(Name("new-tag"), NoKey(), Auto(), 7011), view.label("New tag…"), "", menu.pred.sprite_active(State), false, help.tip(7011), help.text(7011))
    ; I == 13 -> Entry(At(Name("tag-properties"), NoKey(), Auto(), 7012), view.label("Tag properties…"), "", menu.pred.tag_selected(State), false, help.tip(7012), help.text(7012))
    ; I == 14 -> Entry(At(Name("delete-tag"), NoKey(), Auto(), 7013), view.label("Delete tag"), "", menu.pred.tag_selected(State), false, help.tip(7013), help.text(7013))
    ; I == 15 -> Separator()
    ; I == 16 -> Entry(At(Name("new-slice"), NoKey(), Auto(), 7014), view.label("New slice…"), "", menu.pred.sprite_active(State), false, help.tip(7014), help.text(7014))
    ; I == 17 -> Entry(At(Name("new-tileset"), NoKey(), Auto(), 7015), view.label("New tileset…"), "", menu.pred.sprite_active(State), false, help.tip(7015), help.text(7015))
    ; I == 18 -> Entry(At(Name("new-tilemap"), NoKey(), Auto(), 7016), view.label("New tilemap layer"), "", menu.pred.sprite_active(State), false, help.tip(7016), help.text(7016))
    ; I == 19 -> Entry(At(Name("new-guide"), NoKey(), Auto(), 7017), view.label("New guide…"), "", menu.pred.sprite_active(State), false, help.tip(7017), help.text(7017))
    ; I == 20 -> Entry(At(Name("transfer-from-document"), NoKey(), Auto(), 7018), view.label("Paste from another document…"), "", menu.pred.transfer_source_available(State), false, help.tip(7018), help.text(7018))
    ; I == 21 -> Entry(At(Name("import-sheet"), NoKey(), Auto(), 7019), view.label("Import sprite sheet…"), "", menu.pred.project_open(State), false, help.tip(7019), help.text(7019))
    ; I == 22 -> Entry(At(Name("hardware-profile"), NoKey(), Auto(), 7020), view.label("Hardware profile…"), "", menu.pred.sprite_active(State), false, help.tip(7020), help.text(7020))  ; Separator() ).

def menu.sprite.items :: app_state -> array(ui.menu_item).
menu.sprite.items(State) := array.tabulate(23, I, menu.sprite.item(State, I)).
```

## 2. Generate

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.generate.new_generator` | New generator… | `cmd:generator.create` (form) | — | `project_open` | — | Creates a generator from the grammar or Eidos source. |
| `ui:menu.generate.new_instance` | New generator instance | `cmd:generator.instance_create` (form) | — | `generator_selected` | — | Creates an instance of the selected generator in the document. |
| `ui:menu.generate.evaluate` | Evaluate | `cmd:generator.evaluate` | — | `generator_selected` | — | Recomputes the selected instance's output. |
| `ui:menu.generate.new_seed` | New seed | `cmd:generator.instance_set_seed` (form) | — | `generator_selected` | — | Sets a new seed for the selected instance. |
| `ui:menu.generate.set_version` | Generator version… | `cmd:generator.instance_set_version` (form) | — | `generator_selected` | — | Pins the instance to a generator version. |
| `ui:menu.generate.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.generate.new_variation` | New variation set… | `cmd:variation.create` (form) | — | `generator_selected` | — | Creates a variation set over the instance. |
| `ui:menu.generate.generate_variations` | Generate variations | `cmd:variation.generate` | — | `generator_selected` | — | Computes the members of the variation set. |
| `ui:menu.generate.materialize` | Materialize member… | `cmd:variation.materialize` (form) | — | `generator_selected` | — | Turns one member into an authored instance. |
| `ui:menu.generate.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.generate.bake_instance` | Bake instance | `cmd:bake.instance` | — | `generator_selected` | — | Materializes the generated output as authored data. |
| `ui:menu.generate.check` | Check generator | `qry:generator.check` (query) | — | `generator_selected` | — | Runs the check and opens the diagnostics panel with the result. |
| `ui:menu.generate.inspect` | Inspect generator graph | `cmd:panel.open { panel: generator_graph, placement: Restore }` | — | `generator_selected` | — | Opens the generator graph panel. |

Rows whose action is a query (`qry:`) run it read-only; their results are shown in the diagnostics panel and never change state.

**The items of the menu as definitions (WG-6729).** `menu.generate.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.generate.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.generate
def menu.generate.item :: app_state -> int -> ui.menu_item.
menu.generate.item(State, I) :=
    ( I == 0 -> Entry(At(Name("new-generator"), NoKey(), Auto(), 8001), view.label("New generator…"), "", menu.pred.project_open(State), false, help.tip(8001), help.text(8001))
    ; I == 1 -> Entry(At(Name("new-instance"), NoKey(), Auto(), 8002), view.label("New generator instance"), "", menu.pred.generator_selected(State), false, help.tip(8002), help.text(8002))
    ; I == 2 -> Entry(At(Name("evaluate"), NoKey(), Auto(), 8003), view.label("Evaluate"), "", menu.pred.generator_selected(State), false, help.tip(8003), help.text(8003))
    ; I == 3 -> Entry(At(Name("new-seed"), NoKey(), Auto(), 8004), view.label("New seed"), "", menu.pred.generator_selected(State), false, help.tip(8004), help.text(8004))
    ; I == 4 -> Entry(At(Name("set-version"), NoKey(), Auto(), 8005), view.label("Generator version…"), "", menu.pred.generator_selected(State), false, help.tip(8005), help.text(8005))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("new-variation"), NoKey(), Auto(), 8006), view.label("New variation set…"), "", menu.pred.generator_selected(State), false, help.tip(8006), help.text(8006))
    ; I == 7 -> Entry(At(Name("generate-variations"), NoKey(), Auto(), 8007), view.label("Generate variations"), "", menu.pred.generator_selected(State), false, help.tip(8007), help.text(8007))
    ; I == 8 -> Entry(At(Name("materialize"), NoKey(), Auto(), 8008), view.label("Materialize member…"), "", menu.pred.generator_selected(State), false, help.tip(8008), help.text(8008))
    ; I == 9 -> Separator()
    ; I == 10 -> Entry(At(Name("bake-instance"), NoKey(), Auto(), 8009), view.label("Bake instance"), "", menu.pred.generator_selected(State), false, help.tip(8009), help.text(8009))
    ; I == 11 -> Entry(At(Name("check"), NoKey(), Auto(), 8010), view.label("Check generator"), "", menu.pred.generator_selected(State), false, help.tip(8010), help.text(8010))
    ; I == 12 -> Entry(At(Name("inspect"), NoKey(), Auto(), 8011), view.label("Inspect generator graph"), "", menu.pred.generator_selected(State), false, help.tip(8011), help.text(8011))  ; Separator() ).

def menu.generate.items :: app_state -> array(ui.menu_item).
menu.generate.items(State) := array.tabulate(13, I, menu.generate.item(State, I)).
```

## 3. Geometry

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.geometry.set_shape` | Set shape… | `cmd:geometry.shape_set` (form) | — | `node_selected` | — | Assigns an analytic shape (sphere, box, capsule, frustum, tube, extrusion) to the node. |
| `ui:menu.geometry.bake_shape` | Bake shape to mesh | `cmd:geometry.bake_shape` | — | `node_selected` | — | Converts the analytic shape to an editable mesh. |
| `ui:menu.geometry.move_vertex` | Move vertex… | `cmd:geometry.vertex_move` (form) | — | `node_selected` | — | Moves a mesh vertex by an offset. |
| `ui:menu.geometry.add_triangles` | Add triangles… | `cmd:geometry.triangles_add` (form) | — | `node_selected` | — | Adds triangles from the given vertex indices. |
| `ui:menu.geometry.remove_triangles` | Remove triangles | `cmd:geometry.remove_triangles` | — | `node_selected` | — | Removes the selected triangles. |
| `ui:menu.geometry.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.geometry.extrude` | Extrude triangles… | `cmd:geometry.extrude_triangles` (form) | — | `node_selected` | — | Extrudes the selected triangles along their normals. |
| `ui:menu.geometry.subdivide` | Subdivide | `cmd:geometry.subdivide` | — | `node_selected` | — | Splits each triangle into four (Loop smoothing when selected). |
| `ui:menu.geometry.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.geometry.assign_parts` | Assign parts… | `cmd:geometry.assign_parts` (form) | — | `node_selected` | — | Assigns the selected triangles to a named surface part. |
| `ui:menu.geometry.corner_uv` | Set corner UVs… | `cmd:geometry.set_corner_uv` (form) | — | `node_selected` | — | Sets surface coordinates of the selected triangle corners. |
| `ui:menu.geometry.surface` | Surface parameters… | `cmd:geometry.set_surface` (form) | — | `node_selected` | — | Sets the surface metric extents of a part. |
| `ui:menu.geometry.check_mesh` | Check mesh | `qry:geometry.check_mesh` (query) | — | `node_selected` | — | Reports topology and validity problems of the selected mesh in the diagnostics panel. |

**The items of the menu as definitions (WG-6729).** `menu.geometry.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.geometry.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.geometry
def menu.geometry.item :: app_state -> int -> ui.menu_item.
menu.geometry.item(State, I) :=
    ( I == 0 -> Entry(At(Name("set-shape"), NoKey(), Auto(), 9001), view.label("Set shape…"), "", menu.pred.node_selected(State), false, help.tip(9001), help.text(9001))
    ; I == 1 -> Entry(At(Name("bake-shape"), NoKey(), Auto(), 9002), view.label("Bake shape to mesh"), "", menu.pred.node_selected(State), false, help.tip(9002), help.text(9002))
    ; I == 2 -> Entry(At(Name("move-vertex"), NoKey(), Auto(), 9003), view.label("Move vertex…"), "", menu.pred.node_selected(State), false, help.tip(9003), help.text(9003))
    ; I == 3 -> Entry(At(Name("add-triangles"), NoKey(), Auto(), 9004), view.label("Add triangles…"), "", menu.pred.node_selected(State), false, help.tip(9004), help.text(9004))
    ; I == 4 -> Entry(At(Name("remove-triangles"), NoKey(), Auto(), 9005), view.label("Remove triangles"), "", menu.pred.node_selected(State), false, help.tip(9005), help.text(9005))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("extrude"), NoKey(), Auto(), 9006), view.label("Extrude triangles…"), "", menu.pred.node_selected(State), false, help.tip(9006), help.text(9006))
    ; I == 7 -> Entry(At(Name("subdivide"), NoKey(), Auto(), 9007), view.label("Subdivide"), "", menu.pred.node_selected(State), false, help.tip(9007), help.text(9007))
    ; I == 8 -> Separator()
    ; I == 9 -> Entry(At(Name("assign-parts"), NoKey(), Auto(), 9008), view.label("Assign parts…"), "", menu.pred.node_selected(State), false, help.tip(9008), help.text(9008))
    ; I == 10 -> Entry(At(Name("corner-uv"), NoKey(), Auto(), 9009), view.label("Set corner UVs…"), "", menu.pred.node_selected(State), false, help.tip(9009), help.text(9009))
    ; I == 11 -> Entry(At(Name("surface"), NoKey(), Auto(), 9010), view.label("Surface parameters…"), "", menu.pred.node_selected(State), false, help.tip(9010), help.text(9010))
    ; I == 12 -> Entry(At(Name("check-mesh"), NoKey(), Auto(), 9011), view.label("Check mesh"), "", menu.pred.node_selected(State), false, help.tip(9011), help.text(9011))  ; Separator() ).

def menu.geometry.items :: app_state -> array(ui.menu_item).
menu.geometry.items(State) := array.tabulate(13, I, menu.geometry.item(State, I)).
```

## 3a. 3D

The `3D` menu (owner-decided 2026-12-12, ADR-1521) sits between Geometry and Rig and is the menu surface of the `three_d` workspace. Its menu number is 17 (the ids of all other menus are unchanged). Its rows carry no default chord; the commands that have one are in `shortcuts/index.md` §5.

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.three_d.import_model` | Import model… | `cmd:model.import` (form) | — | `document_open` | — | Imports a 3D model file as an asset (the file comes from the platform picker). |
| `ui:menu.three_d.reimport_model` | Re-import model | `cmd:model.reimport` | — | `asset_selected` | — | Re-imports the changed model file of the selected asset, keeping overrides. (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| `ui:menu.three_d.add_modifier` | Add modifier… | `cmd:model.modifier_add` (form) | — | `asset_selected` | — | Adds a geometry modifier to the selected model. |
| `ui:menu.three_d.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.three_d.camera_preset_apply` | Apply camera preset… | `cmd:camera.preset_apply` (form) | — | `document_open` | — | Copies a camera preset into the active binding camera. |
| `ui:menu.three_d.camera_preset_save` | Save camera preset… | `cmd:camera.preset_create` (form) | — | `document_open` | — | Stores the active binding camera as a named preset in the project library. |
| `ui:menu.three_d.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.three_d.render_pixel_preview` | Render pixel preview | `cmd:render.canonical` | — | `asset_selected` | — | Renders the selected asset canonically at the camera and view size. |
| `ui:menu.three_d.directional_set` | New direction set… | `cmd:render.directional_create` (form) | — | `asset_selected` | — | Creates a directional set (4, 8 or custom headings) for the selected asset. |
| `ui:menu.three_d.render_directions` | Render all directions | `cmd:render.directional_render` | — | `asset_selected` | — | Renders every direction of the active set. |
| `ui:menu.three_d.reference_from_view` | Show view as reference | `cmd:render.reference_create` (form) | — | `document_open` | — | Shows the 3D view as a read-only reference image beside the sprite. |
| `ui:menu.three_d.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.three_d.bake_lighting` | Bake lit pixels to layers… | `cmd:lighting.bake` (form) | — | `document_open` | — | Bakes the lit result of the active lighting preset into new layers or frames. |
| `ui:menu.three_d.detach_range` | Detach frames to raster | `cmd:render.detach_range` | — | `document_open` | — | Turns the rendered frames of the active binding or set into plain raster. |

**The items of the menu as definitions.** `menu.three_d.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.three_d.item(State, I)`, by the rule of the other menus (the `Entry` id is `1000 * (17 + 1)` plus the position of the `Entry`).

```noema menu.three_d
def menu.three_d.item :: app_state -> int -> ui.menu_item.
menu.three_d.item(State, I) :=
    ( I == 0 -> Entry(At(Name("import-model"), NoKey(), Auto(), 18001), view.label("Import model…"), "", menu.pred.document_open(State), false, help.tip(18001), help.text(18001))
    ; I == 1 -> Entry(At(Name("reimport-model"), NoKey(), Auto(), 18002), view.label("Re-import model"), "", menu.pred.asset_selected(State), false, help.tip(18002), help.text(18002))
    ; I == 2 -> Entry(At(Name("add-modifier"), NoKey(), Auto(), 18003), view.label("Add modifier…"), "", menu.pred.asset_selected(State), false, help.tip(18003), help.text(18003))
    ; I == 3 -> Separator()
    ; I == 4 -> Entry(At(Name("camera-preset-apply"), NoKey(), Auto(), 18004), view.label("Apply camera preset…"), "", menu.pred.document_open(State), false, help.tip(18004), help.text(18004))
    ; I == 5 -> Entry(At(Name("camera-preset-save"), NoKey(), Auto(), 18005), view.label("Save camera preset…"), "", menu.pred.document_open(State), false, help.tip(18005), help.text(18005))
    ; I == 6 -> Separator()
    ; I == 7 -> Entry(At(Name("render-pixel-preview"), NoKey(), Auto(), 18006), view.label("Render pixel preview"), "", menu.pred.asset_selected(State), false, help.tip(18006), help.text(18006))
    ; I == 8 -> Entry(At(Name("directional-set"), NoKey(), Auto(), 18007), view.label("New direction set…"), "", menu.pred.asset_selected(State), false, help.tip(18007), help.text(18007))
    ; I == 9 -> Entry(At(Name("render-directions"), NoKey(), Auto(), 18008), view.label("Render all directions"), "", menu.pred.asset_selected(State), false, help.tip(18008), help.text(18008))
    ; I == 10 -> Entry(At(Name("reference-from-view"), NoKey(), Auto(), 18009), view.label("Show view as reference"), "", menu.pred.document_open(State), false, help.tip(18009), help.text(18009))
    ; I == 11 -> Separator()
    ; I == 12 -> Entry(At(Name("bake-lighting"), NoKey(), Auto(), 18010), view.label("Bake lit pixels to layers…"), "", menu.pred.document_open(State), false, help.tip(18010), help.text(18010))
    ; I == 13 -> Entry(At(Name("detach-range"), NoKey(), Auto(), 18011), view.label("Detach frames to raster"), "", menu.pred.document_open(State), false, help.tip(18011), help.text(18011))  ; Separator() ).

def menu.three_d.items :: app_state -> array(ui.menu_item).
menu.three_d.items(State) := array.tabulate(14, I, menu.three_d.item(State, I)).
```

## 4. Rig

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.rig.generate_skeleton` | Generate skeleton… | `cmd:rig.generate_skeleton` (form) | — | `node_selected` | — | Creates a skeleton for the asset from its nodes. |
| `ui:menu.rig.bind_pose` | Set bind pose | `cmd:rig.set_bind_pose` | — | `bone_selected` | — | Makes the current pose the bind pose. |
| `ui:menu.rig.add_bone` | Add bone | `cmd:bone.create` (form) | — | `bone_selected` | — | Adds a bone as a child of the selected bone. |
| `ui:menu.rig.remove_bone` | Remove bone | `cmd:bone.remove` | — | `bone_selected` | — | Removes the bone; references follow the rules of DATA. (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| `ui:menu.rig.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.rig.ik_chain` | Create IK chain… | `cmd:ik.chain_create` (form) | — | `bone_selected` | — | Creates a two-bone or longer IK chain ending at the selected bone. |
| `ui:menu.rig.ik_contact` | Set foot contact… | `cmd:ik.contact_set` (form) | — | `bone_selected` | — | Marks the selected bone as a ground contact. |
| `ui:menu.rig.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.rig.auto_weights` | Automatic skin weights | `cmd:skin.auto_weights` | — | `node_selected` | — | Computes skin weights from the bones (the rule of RIG). (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| `ui:menu.rig.set_weights` | Set skin weights… | `cmd:skin.set_weights` (form) | — | `node_selected` | — | Sets the weights of the selected vertices. |
| `ui:menu.rig.socket` | Create socket… | `cmd:socket.create` (form) | — | `bone_selected` | — | Adds an attachment socket to the selected bone. |
| `ui:menu.rig.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.rig.reset_pose` | Reset pose | `cmd:pose.reset` | — | `asset_selected` | — | Returns every bone to its bind pose. |
| `ui:menu.rig.retarget` | Retarget pose… | `cmd:pose.retarget` (form) | — | `asset_selected` | — | Retargets the pose to another skeleton. |
| `ui:menu.rig.validate` | Validate rig | `qry:rig.validate` (query) | — | `bone_selected` | — | Reports rig validity problems in the diagnostics panel. |

**The items of the menu as definitions (WG-6729).** `menu.rig.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.rig.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.rig
def menu.rig.item :: app_state -> int -> ui.menu_item.
menu.rig.item(State, I) :=
    ( I == 0 -> Entry(At(Name("generate-skeleton"), NoKey(), Auto(), 10001), view.label("Generate skeleton…"), "", menu.pred.node_selected(State), false, help.tip(10001), help.text(10001))
    ; I == 1 -> Entry(At(Name("bind-pose"), NoKey(), Auto(), 10002), view.label("Set bind pose"), "", menu.pred.bone_selected(State), false, help.tip(10002), help.text(10002))
    ; I == 2 -> Entry(At(Name("add-bone"), NoKey(), Auto(), 10003), view.label("Add bone"), "", menu.pred.bone_selected(State), false, help.tip(10003), help.text(10003))
    ; I == 3 -> Entry(At(Name("remove-bone"), NoKey(), Auto(), 10004), view.label("Remove bone"), "", menu.pred.bone_selected(State), false, help.tip(10004), help.text(10004))
    ; I == 4 -> Separator()
    ; I == 5 -> Entry(At(Name("ik-chain"), NoKey(), Auto(), 10005), view.label("Create IK chain…"), "", menu.pred.bone_selected(State), false, help.tip(10005), help.text(10005))
    ; I == 6 -> Entry(At(Name("ik-contact"), NoKey(), Auto(), 10006), view.label("Set foot contact…"), "", menu.pred.bone_selected(State), false, help.tip(10006), help.text(10006))
    ; I == 7 -> Separator()
    ; I == 8 -> Entry(At(Name("auto-weights"), NoKey(), Auto(), 10007), view.label("Automatic skin weights"), "", menu.pred.node_selected(State), false, help.tip(10007), help.text(10007))
    ; I == 9 -> Entry(At(Name("set-weights"), NoKey(), Auto(), 10008), view.label("Set skin weights…"), "", menu.pred.node_selected(State), false, help.tip(10008), help.text(10008))
    ; I == 10 -> Entry(At(Name("socket"), NoKey(), Auto(), 10009), view.label("Create socket…"), "", menu.pred.bone_selected(State), false, help.tip(10009), help.text(10009))
    ; I == 11 -> Separator()
    ; I == 12 -> Entry(At(Name("reset-pose"), NoKey(), Auto(), 10010), view.label("Reset pose"), "", menu.pred.asset_selected(State), false, help.tip(10010), help.text(10010))
    ; I == 13 -> Entry(At(Name("retarget"), NoKey(), Auto(), 10011), view.label("Retarget pose…"), "", menu.pred.asset_selected(State), false, help.tip(10011), help.text(10011))
    ; I == 14 -> Entry(At(Name("validate"), NoKey(), Auto(), 10012), view.label("Validate rig"), "", menu.pred.bone_selected(State), false, help.tip(10012), help.text(10012))  ; Separator() ).

def menu.rig.items :: app_state -> array(ui.menu_item).
menu.rig.items(State) := array.tabulate(15, I, menu.rig.item(State, I)).
```

## 5. Notes

- Rows marked `(query)` name a query, which is read-only; the menu opens the result in the diagnostics panel (`ui:panel.diagnostics`, the Diagnostics row of panel-registry.md section 1; distinct from `ui:panel.log`).
- Shortcut cells show `—` where ADR-0497 gives no default. Note 1 corrects a draft cell: the frame row has no chord.
- `ui:menu.sprite.play` and `ui:menu.sprite.stop` use the playback commands of PXL (`frame.play`, `frame.stop`), which the timeline panel also
  issues; the animation menu's playback rows are the ANI playback commands (`anim.play`), and the two families are separate.

### 5.1 Paste from another document (`ui:menu.sprite.transfer_from_document`)

The timeline copy of one document and the paste into another (REQ-PXL-811, classic-gaps/transfer-profile.md section 2) use the selection that rulings-r1 R10.1
already stores per actor and document, so the shell keeps no copy buffer. "Copy" is the selection of frames, layers or cels in the timeline of the source document (the
source stays open); "Paste" is this row in the target document. The row is enabled when `transfer_source_available` is true, and it opens a `ParameterForm` whose controls are:

| ID | Control | Value |
|---|---|---|
| `ui:menu.sprite.transfer_from_document.source` | Select: the other open sprite documents whose selection holds frames, layers or cels | `source_document` and `source_sprite` of `cmd:sprite.transfer`; default: the most recently active such document |
| `ui:menu.sprite.transfer_from_document.items` | Select: Frames, Layers, Cels (only the kinds the source selection holds) | `items` of `cmd:sprite.transfer`, taken from `qry:selection.get` of the source: the frame ids, the layer ids or the (layer, frame) cel pairs; default: Frames, then Layers, then Cels |
| `ui:menu.sprite.transfer_from_document.place` | Read-only text naming the landing place | `after_frame` is the frame selected in the target timeline (None when none), `above_layer` is the layer selected in the target (None when none) |
| `ui:menu.sprite.transfer_from_document.apply` | Button `Paste` | one `cmd:sprite.transfer` envelope with `target_document` and `target_sprite` of the active sprite |
| `ui:menu.sprite.transfer_from_document.cancel` | Button `Cancel` and `Escape` | closes the form, no command |

An error of the command is shown in the form beside the control that names it: `err:sprite.transfer_mode_mismatch`, `err:sprite.transfer_palette_mismatch`,
`err:sprite.transfer_tilemap_unsupported`, `err:sprite.transfer_target_layer_refused` and `err:sprite.transfer_frame_missing` at the `items` control, `err:sprite.transfer_same_sprite` at the
`source` control (the select never offers the active sprite), and the limit errors as a notification. The command is one entry of the target document's history, and the source document is unchanged (REQ-PXL-813).
