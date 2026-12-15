# Render bindings

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-856 to REQ-UI-858. Render bindings, their canonical render and their
cache are REN's (`cmd:render.binding_create`, `cmd:render.binding_update`, `cmd:render.binding_delete`, `cmd:render.canonical`,
`cmd:render.request_preview`; `qry:render.cache_status`, `qry:render.source_bounds`, `qry:render.inspect_pixel`). `Document` holds the
bindings as `render_bindings` (rulings-r1 R4.5). This panel is the one DEF-UI-R3-818 required. It is the panel kind `PanelKind::RenderBindings` (`common.md` §1), and the heading
below is the definition of its id, as in every panel file. Its row in `application-shell/panel-registry.md` is the `see` form, so the registry does not define the id a second time.
The render menu row `ui:menu.render.render_canonical` (`application-shell/menus-animation-physics-scene.md`) sends the same
`cmd:render.canonical` for the focused binding as the control `ui:control.render_bindings.canonical`. The controls carry
`ui:control` ids, which are not registry rows (rulings-r1 R10.4), and each names the command it sends.

## ui:panel.render_bindings — Render bindings panel

Lists the render bindings of the active document: each binds a sprite's frames (a frame range of one source) to a render
configuration. The panel adds, edits and deletes bindings, and requests the canonical render of a binding's frames into the
derived store. The canonical render is the same result the viewport's canonical view shows (ADR-0016).

### Layout (px)

```
+-- Render bindings ------------------------------------ [+ binding] --+ 24
| Binding      Source        Frames    Rendered    View                | 20
| fox_front    fox_sprite    0-7       current     front               | 20
| fox_side     fox_sprite    0-7       stale       side                | 20
+------------------------------------------------------------------------+
| fox_front · source bounds 64 × 64 px · cache current         [render canonical] | 24
+------------------------------------------------------------------------+
```

### Data source

- The binding list of the active `Document` (`render_bindings`, REN) as document state.
- `qry:render.cache_status` for the rendered state of each binding (current, stale or missing).
- `qry:render.source_bounds` for the content box of the focused binding's source.
- `qry:render.inspect_pixel` for the pixel readout of a stored canonical render.

### Controls

`document` in every payload below is the document the panel shows (the active document); for a binding row it is the document that holds the binding (`Document::render_bindings`, rulings-r1 R3.6, `rendering/commands.md` §2). The panel never sends a payload without it.

| Identifier | Control | Command and payload |
|---|---|---|
| `ui:control.render_bindings.add` | Add a binding | `cmd:render.binding_create { document, value }` with `value: RenderBindingValue` (`sprite`, `source`, `camera`, `frame_range`, `output`, `shadows`) taken from the add form, `document` = the document the binding is added to. When the chosen sprite has no derived layer the control sends one `cmd:txn.apply` whose first item is `cmd:image.create_derived_layer` (ASE, REQ-ASE-262) and whose second is `cmd:render.binding_create`, one history entry; otherwise it sends the single command |
| `ui:control.render_bindings.edit` | Edit a binding | `cmd:render.binding_update { document, id, value }` with `document` = the document of the focused binding, `id` = its `Id<RenderBinding>` and `value` the whole `RenderBindingValue` of the binding as just read, with only the edited field replaced (`detached_frames` is not part of the value and is never sent) |
| `ui:control.render_bindings.delete` | Delete a binding, after confirmation | `cmd:render.binding_delete { document, id }` for the focused binding |
| `ui:control.render_bindings.canonical` | Render canonical for the focused binding's frames | `cmd:render.canonical { document, binding, frames: None }` with `binding` the focused binding's id (the whole `frame_range`; the render menu row sends the same payload) |

The detach control of a binding frame is the one control of this panel with a confirmation: the button `Detach to raster` (identifier `ui:control.render_bindings.detach_raster`, defined in `application-shell/panel-registry-edit-controls.md` §2 and cited here, not defined again) is enabled when a frame of a binding is focused, opens a `Confirm` modal (destructive, non-default) whose body states that the frame stops being produced by the procedural render and becomes a plain raster cel, and shows the dry-run count of the frame's Pixel entries and replaced layers before its confirm button is enabled; the modal sends `cmd:bake.raster_detach { project, document, binding, frame, confirm_lose }` with `confirm_lose` set to that count only from the modal's confirm button.

Render canonical runs as a job (ARCH); the row shows the job's progress and the cache state changes to current when it
completes. A preview request (`cmd:render.request_preview`) is the viewport's and is not sent from this panel.

### Selection

The focused binding is panel-local focus. The bound source is the sprite of the document; the panel writes no selection.

### States

| State | Text |
|---|---|
| No bindings | "No render bindings. Use + binding to add one." |
| Source missing | "The binding's sprite no longer exists. Delete the binding or choose another source." |
| Rendering | The row shows the job's progress and the cache state reads "rendering" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Edit binding; Render canonical; Delete binding (each as the Controls table); Copy binding id (local action `CopyText` of the binding id).

### Keyboard

Listbox model; Enter opens the binding editor; Ctrl+Enter starts Render canonical for the focused binding.

### Accessibility

Each row name reads the binding, its source, its frame range and its cache state, for example "fox_side, stale, frames 0 to 7".

### Native and browser

The canonical render is produced by the same integer pipeline in both builds (ADR-0016). A backend that reports neither compute nor atomics reports the
compute-based features `Degraded` and shows canonical CPU output for them (rulings-r1 R9.4).

### REQ-UI-856 — Binding edits send one command
- **Statement:** Add, edit and delete each send exactly one render binding command; edit sends the whole binding value.
- **Priority:** must

#### AC-UI-856.1 — Envelope per action
- **Criterion:** For a binding `b1` of document `d1`, Add sends one `cmd:render.binding_create` whose `document` is `d1` and whose `value` equals the add form; a field edit sends one `cmd:render.binding_update` with `document` `d1`, `id` `b1` and a `value` equal to the stored value except the edited field (so `binding_update` is never sent without `document` or `id`); Delete after confirmation sends one `cmd:render.binding_delete` with `document` `d1` and `id` `b1`; Cancel on Delete sends nothing; for a sprite without a derived layer, Add sends one `cmd:txn.apply` of `cmd:image.create_derived_layer` then `cmd:render.binding_create`; zero differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [document("d1"), binding("b1"), add_form(), sprite_without_derived_layer(), runs(20)].
do := [click("Add"), edit_field(binding("b1")), click("Delete"), confirm_delete(), click("Delete"), cancel_delete(), add_sprite_without_derived_layer()].
expect := [add_envelope == cmd:render.binding_create(document("d1"), value(add_form())), update_envelope == cmd:render.binding_update(document("d1"), id("b1"), value_with_only_edited_field()), delete_envelope == cmd:render.binding_delete(document("d1"), id("b1")), cancel_delete_envelopes == 0, derived_layer_envelope == cmd:txn.apply([cmd:image.create_derived_layer(), cmd:render.binding_create(document("d1"), value(add_form()))]), differences_over_runs == 0].
```

### REQ-UI-857 — Canonical render updates the cache state
- **Statement:** Render canonical sends one `cmd:render.canonical` for the focused binding, and the row's cache state reads "current" only after `qry:render.cache_status` reports it.
- **Priority:** must

#### AC-UI-857.1 — Cache state follows the query
- **Criterion:** Render canonical on a stale binding `b1` of document `d1` sends one `cmd:render.canonical` with `document` `d1`, `binding` `b1` and `frames` `None`; the row reads "rendering" until the job completes and then reads "current" exactly when `qry:render.cache_status` returns current, with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document("d1"), binding("b1", stale)].
do := [click("Render canonical")].
expect := [envelopes_sent == 1, envelope == cmd:render.canonical(document("d1"), binding("b1"), frames(None())), row_state_during_job == "rendering", row_state_after_job == "current", (row_state_after_job == "current") == (qry:render.cache_status(binding("b1")) == Current()), differences == 0].
```

### REQ-UI-858 — Pixel readout reads only
- **Statement:** The pixel readout calls `qry:render.inspect_pixel` and sends no command.
- **Priority:** must

#### AC-UI-858.1 — No envelope from readout
- **Criterion:** Moving the readout over 20 pixels sends zero envelopes and makes 20 `qry:render.inspect_pixel` calls.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [stored_canonical_render()].
do := [move_readout_over(pixels(20))].
expect := [envelopes_sent == 0, inspect_pixel_calls == 20].
```

### TEST-UI-856 — Binding envelopes
- **Verifies:** AC-UI-856.1
- **Method:** ui-interaction

### TEST-UI-857 — Cache state
- **Verifies:** AC-UI-857.1
- **Method:** integration

### TEST-UI-858 — Readout read only
- **Verifies:** AC-UI-858.1
- **Method:** ui-interaction
