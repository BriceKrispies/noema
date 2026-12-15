# Menus: Animation, Physics, Scene

Owner: UI. Row format, predicate names and payload notes are in [menus-predicates.md](menus-predicates.md) §1 and §2, and in
the note of [menus-file-edit-view-image-layer-select.md](menus-file-edit-view-image-layer-select.md) §7. Headers are in that file's §0.

## 1. Animation

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.animation.new_clip` | New clip… | `cmd:clip.create` (form) | — | `asset_selected` | — | Creates an animation clip for the selected asset. |
| `ui:menu.animation.clip_from_tag` | Clip from tag | `cmd:clip.create_from_tag` | — | `tag_selected` | — | Creates a clip whose timing follows the selected tag. |
| `ui:menu.animation.duplicate_clip` | Duplicate clip | `cmd:clip.duplicate` | — | `clip_selected` | — | Copies the selected clip with its channels and keys. |
| `ui:menu.animation.clip_properties` | Clip properties… | `cmd:clip.set_timing` (form) | — | `clip_selected` | — | Edits duration, loop and reference fields of the clip. |
| `ui:menu.animation.delete_clip` | Delete clip | `cmd:clip.delete` | — | `clip_selected` | — | Deletes the clip after confirmation. |
| `ui:menu.animation.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.animation.bind` | Bind to asset… | `cmd:anim.bind` (form) | — | `asset_selected` | — | Binds the clip to the selected asset. |
| `ui:menu.animation.add_track` | Add track… | `cmd:clip.add_channel` (form) | — | `clip_selected` | — | Adds a channel track to the clip. |
| `ui:menu.animation.add_event` | Add event marker… | `cmd:clip.add_event` (form) | — | `clip_selected` | — | Adds an event marker at the playhead. |
| `ui:menu.animation.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.animation.insert_key` | Insert key | `cmd:key.insert` (form) | `K` (timeline focus) | `clip_selected` | — | Sets a key at the playhead on the selected tracks. |
| `ui:menu.animation.delete_key` | Delete key | `cmd:key.delete` | `Delete` (timeline focus) | `clip_selected` | — | Deletes the selected keys. |
| `ui:menu.animation.key_pose` | Key pose | `cmd:anim.key_pose` | `Mod+K` | `clip_selected` | — | Keys the current pose of the rig at the playhead. |
| `ui:menu.animation.simplify_curve` | Simplify curve… | `cmd:curve.simplify` (form) | — | `clip_selected` | — | Reduces the keys of the selected curve within a tolerance. |
| `ui:menu.animation.retime` | Scale timing… | `cmd:curve.scale_time` (form) | — | `clip_selected` | — | Scales the timing of the selected keys. |
| `ui:menu.animation.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.animation.play` | Play | `cmd:anim.play` | `Space` (timeline focus) | `clip_selected` | — | Starts playback of the clip. |
| `ui:menu.animation.pause` | Pause | `cmd:anim.pause` | — | `clip_selected` | — | Pauses playback. |
| `ui:menu.animation.stop` | Stop | `cmd:anim.stop` | — | `clip_selected` | — | Stops playback and returns to the start. |
| `ui:menu.animation.step_forward` | Step forward | `cmd:anim.step { direction: forward }` | `.` | `clip_selected` | — | Moves the playhead to the next key. |
| `ui:menu.animation.step_back` | Step back | `cmd:anim.step { direction: back }` | `,` | `clip_selected` | — | Moves the playhead to the previous key. |
| `ui:menu.animation.first_in_tag` | Jump to first frame in tag | `cmd:frame.seek` (frame of `frame.go_target(FirstInTag)`) | — | `sprite_active` | — | Shows the first frame of the tag that contains the current frame (REQ-ASE-1071). |
| `ui:menu.animation.last_in_tag` | Jump to last frame in tag | `cmd:frame.seek` (frame of `frame.go_target(LastInTag)`) | — | `sprite_active` | — | Shows the last frame of the tag that contains the current frame (REQ-ASE-1071). |
| `ui:menu.animation.go_to_frame` | Go to frame… | `cmd:frame.seek` (form: number or tag name) | `Alt+G` | `sprite_active` | — | Shows a frame by number or tag name (REQ-ASE-1071). With a sprite active, `,` and `.` go to the previous and next frame with the same tag (the sprite timeline context; the clip step keys above apply with a clip selected). |
| `ui:menu.animation.play_once` | Play once | `ui.playback_option { option: play_once, value: toggle }` | — | `sprite_active` | — | Toggles the pixel editor play-once option (REQ-ASE-1081). |
| `ui:menu.animation.play_all` | Play all frames (ignore tags) | `ui.playback_option { option: play_all, value: toggle }` | — | `sprite_active` | — | Toggles the play-all option (REQ-ASE-1081). |
| `ui:menu.animation.play_subtags` | Play subtags and repetitions | `ui.playback_option { option: play_subtags, value: toggle }` | — | `sprite_active` | — | Toggles the play-subtags option (REQ-ASE-1081). |
| `ui:menu.animation.speed` | Playback speed… | `cmd:anim.set_speed` (form) | — | `clip_selected` | — | Sets the playback speed multiplier. |
| `ui:menu.animation.bake` | Bake animation… | `cmd:anim.bake` (form) | — | `clip_selected` | — | Samples the clip into keys at a rate within a tolerance. |
| `ui:menu.animation.sep_4` | — | — | — | — | — | Separator. |
| `ui:menu.animation.new_state_machine` | New state machine… | `cmd:animstate.create` (form) | — | `asset_selected` | — | Creates an animation state machine for the asset. |

Note: chords written `(timeline focus)` are scoped to the timeline region (menus-predicates.md §4.4) and are not in the global keymap.
The chords `K`, `Mod+K`, `,` and `.` are Eidovra defaults recorded with the ADR-0497 §5.3 defaults, for later verification.

**The items of the menu as definitions (WG-6729).** `menu.animation.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.animation.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.animation
def menu.animation.item :: app_state -> int -> ui.menu_item.
menu.animation.item(State, I) :=
    ( I == 0 -> Entry(At(Name("new-clip"), NoKey(), Auto(), 11001), view.label("New clip…"), "", menu.pred.asset_selected(State), false, help.tip(11001), help.text(11001))
    ; I == 1 -> Entry(At(Name("clip-from-tag"), NoKey(), Auto(), 11002), view.label("Clip from tag"), "", menu.pred.tag_selected(State), false, help.tip(11002), help.text(11002))
    ; I == 2 -> Entry(At(Name("duplicate-clip"), NoKey(), Auto(), 11003), view.label("Duplicate clip"), "", menu.pred.clip_selected(State), false, help.tip(11003), help.text(11003))
    ; I == 3 -> Entry(At(Name("clip-properties"), NoKey(), Auto(), 11004), view.label("Clip properties…"), "", menu.pred.clip_selected(State), false, help.tip(11004), help.text(11004))
    ; I == 4 -> Entry(At(Name("delete-clip"), NoKey(), Auto(), 11005), view.label("Delete clip"), "", menu.pred.clip_selected(State), false, help.tip(11005), help.text(11005))
    ; I == 5 -> Separator()
    ; I == 6 -> Entry(At(Name("bind"), NoKey(), Auto(), 11006), view.label("Bind to asset…"), "", menu.pred.asset_selected(State), false, help.tip(11006), help.text(11006))
    ; I == 7 -> Entry(At(Name("add-track"), NoKey(), Auto(), 11007), view.label("Add track…"), "", menu.pred.clip_selected(State), false, help.tip(11007), help.text(11007))
    ; I == 8 -> Entry(At(Name("add-event"), NoKey(), Auto(), 11008), view.label("Add event marker…"), "", menu.pred.clip_selected(State), false, help.tip(11008), help.text(11008))
    ; I == 9 -> Separator()
    ; I == 10 -> Entry(At(Name("insert-key"), NoKey(), Auto(), 11009), view.label("Insert key"), "K", menu.pred.clip_selected(State), false, help.tip(11009), help.text(11009))
    ; I == 11 -> Entry(At(Name("delete-key"), NoKey(), Auto(), 11010), view.label("Delete key"), "Delete", menu.pred.clip_selected(State), false, help.tip(11010), help.text(11010))
    ; I == 12 -> Entry(At(Name("key-pose"), NoKey(), Auto(), 11011), view.label("Key pose"), "Mod+K", menu.pred.clip_selected(State), false, help.tip(11011), help.text(11011))
    ; I == 13 -> Entry(At(Name("simplify-curve"), NoKey(), Auto(), 11012), view.label("Simplify curve…"), "", menu.pred.clip_selected(State), false, help.tip(11012), help.text(11012))
    ; I == 14 -> Entry(At(Name("retime"), NoKey(), Auto(), 11013), view.label("Scale timing…"), "", menu.pred.clip_selected(State), false, help.tip(11013), help.text(11013))
    ; I == 15 -> Separator()
    ; I == 16 -> Entry(At(Name("play"), NoKey(), Auto(), 11014), view.label("Play"), "Space", menu.pred.clip_selected(State), false, help.tip(11014), help.text(11014))
    ; I == 17 -> Entry(At(Name("pause"), NoKey(), Auto(), 11015), view.label("Pause"), "", menu.pred.clip_selected(State), false, help.tip(11015), help.text(11015))
    ; I == 18 -> Entry(At(Name("stop"), NoKey(), Auto(), 11016), view.label("Stop"), "", menu.pred.clip_selected(State), false, help.tip(11016), help.text(11016))
    ; I == 19 -> Entry(At(Name("step-forward"), NoKey(), Auto(), 11017), view.label("Step forward"), ".", menu.pred.clip_selected(State), false, help.tip(11017), help.text(11017))
    ; I == 20 -> Entry(At(Name("step-back"), NoKey(), Auto(), 11018), view.label("Step back"), ",", menu.pred.clip_selected(State), false, help.tip(11018), help.text(11018))
    ; I == 21 -> Entry(At(Name("speed"), NoKey(), Auto(), 11019), view.label("Playback speed…"), "", menu.pred.clip_selected(State), false, help.tip(11019), help.text(11019))
    ; I == 22 -> Entry(At(Name("bake"), NoKey(), Auto(), 11020), view.label("Bake animation…"), "", menu.pred.clip_selected(State), false, help.tip(11020), help.text(11020))
    ; I == 23 -> Separator()
    ; I == 24 -> Entry(At(Name("new-state-machine"), NoKey(), Auto(), 11021), view.label("New state machine…"), "", menu.pred.asset_selected(State), false, help.tip(11021), help.text(11021))  ; Separator() ).

def menu.animation.items :: app_state -> array(ui.menu_item).
menu.animation.items(State) := array.tabulate(25, I, menu.animation.item(State, I)).
```

## 2. Physics

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.physics.body` | Physics body… | `cmd:physics.body_set` (form) | — | `node_selected` | — | Makes the selected node a physics body (particle chain, static or dynamic). |
| `ui:menu.physics.collider` | Add collider… | `cmd:physics.collider_add` (form) | — | `node_selected` | — | Adds a collider shape to the selected node. |
| `ui:menu.physics.constraint` | Add constraint… | `cmd:physics.constraint_add` (form) | — | `node_selected` | — | Adds a distance, bending or anchor constraint. |
| `ui:menu.physics.check` | Check physics setup | `qry:physics.check` (query) | — | `node_selected` | — | Reports physics setup problems in the diagnostics panel. |
| `ui:menu.physics.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.physics.sim_init` | Initialise simulation | `cmd:sim.init` | — | `document_open` | — | Creates a simulation for the document with the current configuration. |
| `ui:menu.physics.sim_play` | Play simulation | `cmd:sim.play` | — | `simulation_idle` | — | Advances the simulation in real time at the configured step rate. |
| `ui:menu.physics.sim_pause` | Pause simulation | `cmd:sim.pause` | — | `simulation_running` | — | Pauses the simulation. |
| `ui:menu.physics.sim_step` | Step simulation | `cmd:sim.step { count: 1 }` | — | `simulation_idle` | — | Advances the simulation by one step. |
| `ui:menu.physics.sim_reset` | Reset simulation | `cmd:sim.reset` | — | `simulation_active` | — | Returns the simulation to its initial state. |
| `ui:menu.physics.sim_config` | Simulation settings… | `cmd:sim.set_config` (form) | — | `simulation_active` | — | Sets step rate, gravity, solver iterations and damping. |
| `ui:menu.physics.apply_force` | Apply force… | `cmd:sim.apply_force` (form) | — | `simulation_active` | — | Applies a force to the selected body. |
| `ui:menu.physics.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.physics.record_start` | Start recording | `cmd:sim.record_start` | — | `simulation_running` | — | Starts recording the simulation to a replay. |
| `ui:menu.physics.record_stop` | Stop recording | `cmd:sim.record_stop` | — | `simulation_active` | — | Stops the recording. |
| `ui:menu.physics.replay` | Replay recording | `cmd:sim.replay` | — | `simulation_active` | — | Plays the recording back. |
| `ui:menu.physics.bake` | Bake simulation to keys | `cmd:sim.bake` (form) | — | `simulation_active` | — | Converts the recording to animation keys. |

**The items of the menu as definitions (WG-6729).** `menu.physics.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.physics.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.physics
def menu.physics.item :: app_state -> int -> ui.menu_item.
menu.physics.item(State, I) :=
    ( I == 0 -> Entry(At(Name("body"), NoKey(), Auto(), 12001), view.label("Physics body…"), "", menu.pred.node_selected(State), false, help.tip(12001), help.text(12001))
    ; I == 1 -> Entry(At(Name("collider"), NoKey(), Auto(), 12002), view.label("Add collider…"), "", menu.pred.node_selected(State), false, help.tip(12002), help.text(12002))
    ; I == 2 -> Entry(At(Name("constraint"), NoKey(), Auto(), 12003), view.label("Add constraint…"), "", menu.pred.node_selected(State), false, help.tip(12003), help.text(12003))
    ; I == 3 -> Entry(At(Name("check"), NoKey(), Auto(), 12004), view.label("Check physics setup"), "", menu.pred.node_selected(State), false, help.tip(12004), help.text(12004))
    ; I == 4 -> Separator()
    ; I == 5 -> Entry(At(Name("sim-init"), NoKey(), Auto(), 12005), view.label("Initialise simulation"), "", menu.pred.document_open(State), false, help.tip(12005), help.text(12005))
    ; I == 6 -> Entry(At(Name("sim-play"), NoKey(), Auto(), 12006), view.label("Play simulation"), "", menu.pred.simulation_idle(State), false, help.tip(12006), help.text(12006))
    ; I == 7 -> Entry(At(Name("sim-pause"), NoKey(), Auto(), 12007), view.label("Pause simulation"), "", menu.pred.simulation_running(State), false, help.tip(12007), help.text(12007))
    ; I == 8 -> Entry(At(Name("sim-step"), NoKey(), Auto(), 12008), view.label("Step simulation"), "", menu.pred.simulation_idle(State), false, help.tip(12008), help.text(12008))
    ; I == 9 -> Entry(At(Name("sim-reset"), NoKey(), Auto(), 12009), view.label("Reset simulation"), "", menu.pred.simulation_active(State), false, help.tip(12009), help.text(12009))
    ; I == 10 -> Entry(At(Name("sim-config"), NoKey(), Auto(), 12010), view.label("Simulation settings…"), "", menu.pred.simulation_active(State), false, help.tip(12010), help.text(12010))
    ; I == 11 -> Entry(At(Name("apply-force"), NoKey(), Auto(), 12011), view.label("Apply force…"), "", menu.pred.simulation_active(State), false, help.tip(12011), help.text(12011))
    ; I == 12 -> Separator()
    ; I == 13 -> Entry(At(Name("record-start"), NoKey(), Auto(), 12012), view.label("Start recording"), "", menu.pred.simulation_running(State), false, help.tip(12012), help.text(12012))
    ; I == 14 -> Entry(At(Name("record-stop"), NoKey(), Auto(), 12013), view.label("Stop recording"), "", menu.pred.simulation_active(State), false, help.tip(12013), help.text(12013))
    ; I == 15 -> Entry(At(Name("replay"), NoKey(), Auto(), 12014), view.label("Replay recording"), "", menu.pred.simulation_active(State), false, help.tip(12014), help.text(12014))
    ; I == 16 -> Entry(At(Name("bake"), NoKey(), Auto(), 12015), view.label("Bake simulation to keys"), "", menu.pred.simulation_active(State), false, help.tip(12015), help.text(12015))  ; Separator() ).

def menu.physics.items :: app_state -> array(ui.menu_item).
menu.physics.items(State) := array.tabulate(17, I, menu.physics.item(State, I)).
```

## 3. Scene

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.scene.new` | New scene… | `cmd:scene.create` (form) | — | `project_open` | — | Creates a scene with an extent and seed. |
| `ui:menu.scene.delete` | Delete scene | `cmd:scene.delete` | — | `scene_open` | — | Deletes the active scene after confirmation. |
| `ui:menu.scene.sep_1` | — | — | — | — | — | Separator. |
| `ui:menu.scene.add_object` | Add object… | `cmd:scene.object_add` (form) | — | `scene_open` | — | Places an asset instance in the scene. |
| `ui:menu.scene.duplicate_object` | Duplicate object | `cmd:scene.object_duplicate` | `Mod+D` (in scene focus) | `node_selected` | — | Copies the selected scene objects. |
| `ui:menu.scene.delete_object` | Delete object | `cmd:scene.object_delete` | `Delete` (scene focus) | `node_selected` | — | Removes the selected scene objects. |
| `ui:menu.scene.sep_2` | — | — | — | — | — | Separator. |
| `ui:menu.scene.extent` | Scene extent… | `cmd:scene.set_extent` (form) | — | `scene_open` | — | Sets the world extent of the scene. |
| `ui:menu.scene.climate` | Climate… | `cmd:scene.set_climate` (form) | — | `scene_open` | — | Sets the climate parameters that drive biomes. |
| `ui:menu.scene.lights` | Add light… | `cmd:scene.object_add` (form, `kind: Light`) | — | `scene_open` | — | Places a light scene object (`SceneObjectKind::Light`) in the scene (rulings-r1 R9.1; ADR-0132 superseded on this point; ADR-0417 key light is not a scene object). |
| `ui:menu.scene.wind` | Wind… | `cmd:scene.set_wind` (form of §3.1) | — | `scene_open` | — | Sets the wind zones used by foliage response; the form of §3.1 is the Wind zones section of `ui:panel.scene_settings`. |
| `ui:menu.scene.chunking` | Chunking… | `cmd:scene.set_chunking` (form) | — | `scene_open` | — | Sets chunk size for spatial indexing. |
| `ui:menu.scene.lod` | Level of detail… | `cmd:scene.set_lod` (form) | — | `scene_open` | — | Sets the LOD policy of the scene. |
| `ui:menu.scene.sep_3` | — | — | — | — | — | Separator. |
| `ui:menu.scene.terrain` | New terrain… | `cmd:terrain.create` (form) | — | `scene_open` | — | Creates a terrain for the scene. |
| `ui:menu.scene.biome` | New biome… | `cmd:biome.create` (form) | — | `scene_open` | — | Creates a biome rule set. |
| `ui:menu.scene.bake_scatter` | Bake scatter tile | `cmd:scatter.bake_tile` | — | `scene_open` | — | Bakes the scatter placements of one tile into instances. |
| `ui:menu.scene.render` | Render scene preview | `cmd:render.request_preview { document, target: <viewport camera target>, source: RenderSource::Scene(<active scene>), art: <active art direction hash>, shadows: <viewport shadows setting>, mode: <viewport preview mode> }` (REN `cmd:render.request_preview`, renamed from the generic `render_preview` tool name by DEF-REN-R7-861) | — | `scene_open` | — | Requests a preview of the scene in the viewport. |
| `ui:menu.render.render_canonical` | Render canonical | `cmd:render.canonical { document, binding: <focused binding>, frames: None }` | — | `render_binding_focused` | — | Renders the whole frame range of the focused render binding canonically into the derived store (REN `cmd:render.canonical`; the bindings are listed in `ui:panel.render_bindings`). Last row of the Scene menu; it is the "render menu entry" that REN names. |

### 3.1 Wind form (`ui:menu.scene.wind`)

The form builds the whole `wind: [WindZone]` value of `cmd:scene.set_wind` (environments/commands-scene.md; `WindZone` of environments/interaction-physics.md §2, mapping of §2.2). It is
the Wind zones section of `ui:panel.scene_settings` and the `ParameterForm` that the menu row opens, one set of controls with one set of identifiers. Every control edits a local
draft list; **Apply** sends one `cmd:scene.set_wind` envelope that carries the complete zone list (the command replaces the list), and no control sends a command by itself.

| ID | Control | Input and range | Written to `WindZone` |
|---|---|---|---|
| `ui:menu.scene.wind.zone_list` | List of zones in order, one row each, at most `MAX_WIND_ZONES` (16) | row selection | the list order is the order of `wind` |
| `ui:menu.scene.wind.add_zone` | Button `Add zone`; disabled at 16 zones | appends the new-zone defaults: `bounds` the scene extent by 0 to 64 m of height, `az` 90, `el` 0, speed 5, amplitude 0.25, period 4, a drawn seed | a new element |
| `ui:menu.scene.wind.remove_zone` | Button `Remove`; disabled with no selection | removes the selected row | the element is dropped |
| `ui:menu.scene.wind.move_up` | Button `Up` | moves the selected row up one place | the order of `wind` |
| `ui:menu.scene.wind.move_down` | Button `Down` | moves the selected row down one place | the order of `wind` |
| `ui:menu.scene.wind.name` | Text, 1 to 64 UTF-8 bytes | `EnvName` | `name`, NFC normalised |
| `ui:menu.scene.wind.bounds` | Six numeric fields, min x, y, z and max x, y, z, metres, finite, min not above max on each axis | six numbers | `bounds` as `Aabb3` |
| `ui:menu.scene.wind.direction_az` | Numeric field, degrees in `[0, 360)` | azimuth | `direction = [sin(az)cos(el), sin(el), cos(az)cos(el)]`, +y up, length within 1e-12 of 1 |
| `ui:menu.scene.wind.direction_el` | Numeric field, degrees in `[-90, 90]` | elevation | `direction` as above |
| `ui:menu.scene.wind.speed` | Numeric field, `[0, 60]` m/s (`MAX_WIND_SPEED_MPS`) | mean speed | `speed_mps` |
| `ui:menu.scene.wind.gust_amplitude` | Numeric field, `[0, 1]` | relative gust amplitude | `gust_amplitude` |
| `ui:menu.scene.wind.gust_period` | Numeric field, `[0.1, 600]` s | gust period | `gust_period_s` |
| `ui:menu.scene.wind.seed` | Integer field, `u64` | explicit seed | `seed` |
| `ui:menu.scene.wind.new_seed` | Button `New seed` | draws a seed, shows it in the field | `seed`, so the stored seed is always explicit (contracts §12) |
| `ui:menu.scene.wind.apply` | Button `Apply`; disabled while any control is out of range | sends the envelope | the whole `wind` list |
| `ui:menu.scene.wind.cancel` | Button `Cancel` and `Escape` | discards the draft, no command | none |

A control whose value is out of its range shows the field name in an inline message and keeps Apply disabled, so an Apply from the form cannot produce an out-of-range value. A value that still
reaches the command is refused: `err:scene.wind_invalid` is shown beside the control that `details.field` names, and `err:scene.limit_exceeded` with `details.field = "wind"` is shown beside
`ui:menu.scene.wind.add_zone` with the text `At most 16 wind zones.`; in both cases the draft is kept. The draft is `UiTransient` form state and the list in `AppState` changes only when Apply succeeds. The
Scene settings group of `ui:panel.scene_hierarchy` shows the zone count and opens this form (`cmd:panel.open { panel: scene_settings }`).

**Test (TEST-UI-131).** Drive the form with one added zone: name `east`, bounds equal to the scene extent over 0 to 64 m, `az` 90, `el` 0, speed 4.0, amplitude 0.5, period 6 and seed 9001, then Apply. One
`cmd:scene.set_wind` envelope is sent whose `wind` holds exactly that zone with `direction = [1, 0, 0]`, which is the SCN-02 wind (4.0 m/s, 50 % gusts over 6 s).

#### REQ-UI-142 — The wind form builds a valid whole wind value

- **Statement:** The wind form of §3.1 sends one `cmd:scene.set_wind` envelope with the complete zone list on each Apply, cannot produce an out-of-range zone, and shows the wind errors beside their controls.
- **Priority:** must

##### AC-UI-142.1 — SCN-02 wind from the form

- **Criterion:** Driving the form as the test of §3.1 states sends exactly 1 envelope whose `wind` has 1 zone equal to the SCN-02 wind in every field (speed 4.0, amplitude 0.5, period 6, seed 9001, direction `[1, 0, 0]`), with 0 differences in 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [wind_form(zone(name("east"), bounds(scene_extent(), range(0, 64)), az(90), el(0), speed(4.0), amplitude(0.5), period(6), seed(9001))), repeated_runs(20)].
do := [fill_wind_form("east", 90, 0, 4.0, 0.5, 6, 9001), click(apply_button)].
expect := [envelopes_sent == 1, wind_zone_count == 1, wind_speed == 4.0, wind_amplitude == 0.5, wind_period == 6, wind_seed == 9001, wind_direction == [1, 0, 0], differences == 0].
```

##### AC-UI-142.2 — Limits and errors

- **Criterion:** With 16 zones `ui:menu.scene.wind.add_zone` is disabled; for each of the 5 range-limited numeric fields (`direction_az`, `direction_el`, `speed`, `gust_amplitude`, `gust_period`) a value 1 beyond its range disables Apply and names the field; a forced `err:scene.wind_invalid` with `details.field = "speed_mps"` marks `ui:menu.scene.wind.speed`, and a forced `err:scene.limit_exceeded` with `details.field = "wind"` shows the message of §3.1, with 0 mismatches over the 8 cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [wind_form(zones(16)), range_limited_fields(["ui:menu.scene.wind.direction_az", "ui:menu.scene.wind.direction_el", "ui:menu.scene.wind.speed", "ui:menu.scene.wind.gust_amplitude", "ui:menu.scene.wind.gust_period"])].
do := [set_beyond_range_by_one(Field), force_error(Err("scene.wind_invalid"), "speed_mps"), force_error(Err("scene.limit_exceeded"), "wind")].
expect := [enabled("ui:menu.scene.wind.add_zone") == false, array.all(range_limited_fields, F => enabled("ui:menu.scene.wind.apply") == false and field_named_in_message(F)), marked("ui:menu.scene.wind.speed") == true, message_beside("ui:menu.scene.wind.add_zone") == "At most 16 wind zones.", mismatches == 0].
```

**The items of the menu as definitions (WG-6729).** `menu.scene.items(State)` is the `std.ui.MenuItem` array of the table above, in table order, built by `menu.scene.item(State, I)`: a row is an `Entry` (id, label, native chord, enabled, checked), a separator row a `Separator`, a submenu header a `Sub` over the rows that follow it. The `Entry` id is `1000 * (menu number + 1)` plus the position of the `Entry` among the entries of the menu counted from 1 (the entries of a submenu counted where they appear), the menu number being `menu.number(I)` of `menus-file-edit-view-image-layer-select.md` section 0 (the index of the menu in `menu.title` before the `3D` menu was added, so no existing id changes, and 17 for `3D`); the label is the English label (`view.label`, `view-models.md`: the `Label` of its first byte and the rest of its text); the chord is the native chord of the row (`menus-predicates.md` section 4: the browser alternative in parentheses is not shown); the enabled and checked states are `menu.pred.<name>(State)` of the predicate named by the cells (`menus-predicates.md` section 2), or `true` for `always` and `false` for a row that is not a toggle.

```noema menu.scene
def menu.scene.item :: app_state -> int -> ui.menu_item.
menu.scene.item(State, I) :=
    ( I == 0 -> Entry(At(Name("new"), NoKey(), Auto(), 13001), view.label("New scene…"), "", menu.pred.project_open(State), false, help.tip(13001), help.text(13001))
    ; I == 1 -> Entry(At(Name("delete"), NoKey(), Auto(), 13002), view.label("Delete scene"), "", menu.pred.scene_open(State), false, help.tip(13002), help.text(13002))
    ; I == 2 -> Separator()
    ; I == 3 -> Entry(At(Name("add-object"), NoKey(), Auto(), 13003), view.label("Add object…"), "", menu.pred.scene_open(State), false, help.tip(13003), help.text(13003))
    ; I == 4 -> Entry(At(Name("duplicate-object"), NoKey(), Auto(), 13004), view.label("Duplicate object"), "Mod+D", menu.pred.node_selected(State), false, help.tip(13004), help.text(13004))
    ; I == 5 -> Entry(At(Name("delete-object"), NoKey(), Auto(), 13005), view.label("Delete object"), "Delete", menu.pred.node_selected(State), false, help.tip(13005), help.text(13005))
    ; I == 6 -> Separator()
    ; I == 7 -> Entry(At(Name("extent"), NoKey(), Auto(), 13006), view.label("Scene extent…"), "", menu.pred.scene_open(State), false, help.tip(13006), help.text(13006))
    ; I == 8 -> Entry(At(Name("climate"), NoKey(), Auto(), 13007), view.label("Climate…"), "", menu.pred.scene_open(State), false, help.tip(13007), help.text(13007))
    ; I == 9 -> Entry(At(Name("lights"), NoKey(), Auto(), 13008), view.label("Add light…"), "", menu.pred.scene_open(State), false, help.tip(13008), help.text(13008))
    ; I == 10 -> Entry(At(Name("wind"), NoKey(), Auto(), 13009), view.label("Wind…"), "", menu.pred.scene_open(State), false, help.tip(13009), help.text(13009))
    ; I == 11 -> Entry(At(Name("chunking"), NoKey(), Auto(), 13010), view.label("Chunking…"), "", menu.pred.scene_open(State), false, help.tip(13010), help.text(13010))
    ; I == 12 -> Entry(At(Name("lod"), NoKey(), Auto(), 13011), view.label("Level of detail…"), "", menu.pred.scene_open(State), false, help.tip(13011), help.text(13011))
    ; I == 13 -> Separator()
    ; I == 14 -> Entry(At(Name("terrain"), NoKey(), Auto(), 13012), view.label("New terrain…"), "", menu.pred.scene_open(State), false, help.tip(13012), help.text(13012))
    ; I == 15 -> Entry(At(Name("biome"), NoKey(), Auto(), 13013), view.label("New biome…"), "", menu.pred.scene_open(State), false, help.tip(13013), help.text(13013))
    ; I == 16 -> Entry(At(Name("bake-scatter"), NoKey(), Auto(), 13014), view.label("Bake scatter tile"), "", menu.pred.scene_open(State), false, help.tip(13014), help.text(13014))
    ; I == 17 -> Entry(At(Name("render"), NoKey(), Auto(), 13015), view.label("Render scene preview"), "", menu.pred.scene_open(State), false, help.tip(13015), help.text(13015))  ; Separator() ).

def menu.scene.items :: app_state -> array(ui.menu_item).
menu.scene.items(State) := array.tabulate(18, I, menu.scene.item(State, I)).
```
