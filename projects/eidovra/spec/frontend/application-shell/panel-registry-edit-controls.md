# Panel registry: controls of the non-destructive editing commands

Owner: UI. Continuation of [panel-registry.md](panel-registry.md) §1.3: a control of a panel that another area's command lists as its surface is defined in the registry, so that the
other area can cite it, and the panel's own directory defines layout and states without a second identifier. This file defines the controls that run the commands of
`editor/non-destructive/` (DEF-UI-R7-870, cross-area need UI-1 of `editor/non-destructive/_interfaces.md`). Every row names the command it runs; the payload fields `project` and `document`
are the project and the active document of the shell, and no control sends a command that is not in its row.

## 1. Override layers group of `ui:panel.document_hierarchy`

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.document_hierarchy.override_layer_new` | Button `New layer` in the header row of the Override layers group; it opens a one-field form for the layer name (`OverrideLayerName`) | the host is the focused node row of the hierarchy, or the document root when the focus is not on a node row; refused names show the error text in the form and send nothing further | `Enter` on the focused button, `Enter` in the form submits, `Escape` closes the form | `cmd:override.layer_create { project, document, name, host }` |
| `ui:control.document_hierarchy.override_layer_name` | Name field of a layer row, edited in place | commits on `Enter` or on loss of focus when the text changed; a refusal shows the error text and restores the committed name | `F2` on the focused layer row starts the edit, `Escape` cancels | `cmd:override.layer_rename { project, document, layer, name }` |
| `ui:control.document_hierarchy.override_layer_enabled` | Visibility toggle of a layer row (the eye) | checked when the layer is enabled; one activation sends the negation of the committed value | `Space` on the focused toggle is not used: `Enter` toggles (shortcuts/index.md §1 and §3) | `cmd:override.layer_set_enabled { project, document, layer, enabled }` |
| `ui:control.document_hierarchy.override_layer_delete` | Button `Delete layer` of a layer row, behind a `Confirm` modal (destructive, non-default) that names the layer and its entry count | enabled for every layer; the modal body is `This deletes the layer and its entries.` | `Delete` on the focused layer row, then the modal | `cmd:override.layer_delete { project, document, layer }` |
| `ui:control.document_hierarchy.override_entry_delete` | Delete action of an entry row inside an expanded layer | no confirmation (the command is undoable) | `Delete` on the focused entry row | `cmd:override.entry_remove { project, document, layer, entry }` |
| `ui:control.document_hierarchy.bake_node` | Context action `Bake node` of a generated node row (Context menu of the row) | enabled for a node of the effective tree of an asset, with the asset of the row; the shell shows the `EditReceipt` count of baked nodes in an `Info` notification | `ContextMenu` key or `Shift+F10` on the focused row, then the action | `cmd:bake.node { project, document, asset, node }` |
| `ui:control.document_hierarchy.bake_layer` | Context action `Bake override layer` of a layer row | enabled exactly when `qry:bake.plan` for `BakeRequest::Layer` has no refusal (editor/non-destructive/bake.md §7); otherwise disabled with the refusal text as the tooltip | as the row above | `cmd:bake.layer { project, document, layer }` |

## 2. Detach control of `ui:panel.render_bindings`

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.render_bindings.detach_raster` | Button `Detach to raster` of the focused binding frame, behind a `Confirm` modal (destructive, non-default) whose body states that the frame stops being produced by the procedural render and becomes a plain raster cel | enabled when a frame of a binding is focused; the modal shows the dry-run count of the frame's Pixel entries and replaced layers before its confirm button is enabled, and sends `confirm_lose` equal to that count only on its confirm button, and no other path sends it | `Enter` on the focused button, then the modal | `cmd:bake.raster_detach { project, document, binding, frame, confirm_lose }` |

## 3. Conflicts section of `ui:panel.generation_params`

The section lists the conflicts of the active document (`qry:conflict.list` of EDIT) with the kind, the entry and the candidate anchors. The controls act on the focused conflict row.

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.generation_params.conflict_keep` | Button `Keep` | acknowledges the conflict and leaves the entry as it is | `Enter` on the focused button | `cmd:conflict.keep { project, document, conflict }` |
| `ui:control.generation_params.conflict_reanchor` | Candidate list with a thumbnail per candidate anchor; choosing a candidate moves the entry to it | one candidate is chosen by activation; the list is empty and the control absent when the conflict has no candidates | `ArrowUp`, `ArrowDown` move the candidate, `Enter` chooses it | `cmd:conflict.reanchor { project, document, conflict, candidate }` |
| `ui:control.generation_params.conflict_discard` | Button `Discard`, behind a `Confirm` modal (destructive, non-default) | removes the entry of the conflict | `Delete` on the focused conflict row, then the modal | `cmd:conflict.discard { project, document, conflict }` |
| `ui:control.generation_params.conflict_bake` | Button `Bake`, shown only for the kinds of conflict that EDIT states are bakeable (parked or stretched entries) | absent for every other kind | `Enter` on the focused button | `cmd:conflict.bake { project, document, conflict }` |

`cmd:conflict.reconcile` has no control: its Surfaces field states `UI: none`, because reconciliation runs automatically after every relevant transition (editor/non-destructive/reconciliation.md §1), and the command serves automation and replay.

## 4. Override entry controls of `ui:panel.viewport` and `ui:panel.surface_inspector` (DEF-UI-R9-480)

The controls act on the active override layer of the document (`ui:control.document_hierarchy.override_layer_enabled` selects which layer is active for editing) and on the entry anchor that the shell resolves from the selection: a node, a surface part, a bone or a scene object. Without an active override layer every control of this section is absent, never disabled.

| ID | Control | States and mapping | Keyboard operation | Command |
|---|---|---|---|---|
| `ui:control.viewport.override_gizmo_commit` | Commit of the transform gizmo of `ui:panel.viewport` while an override layer is active: the release of a gizmo drag, or `Enter` on a gizmo armed by the keyboard, creates one entry on the active layer for the selected anchor | the drag is a viewport drag, the `Dragging` state of `UiState.interaction` with the `ManipulationKind` of the gizmo (`interactions/state-machines.md` sections 1.2 and 1.3), not a `PanelGesture` variant, and its release (row 12 of the transition table there) is the only dispatch, so no command is sent during the drag; absent when the selected anchor already has an entry on the active layer, because that entry is then edited by the value fields below; a refusal (for example `err:override.anchor_incompatible`) shows its error text in a notification and the preview returns to the committed state | `Enter` commits, `Escape` cancels with no command | `cmd:override.entry_add { project, document, layer, input }` |
| `ui:control.surface_inspector.override_entry_create` | Button `Add override` of the surface inspector, shown for a selected surface part that has no entry on the active layer; the input is the current value of the part's fields | enabled for a selected surface part with an anchor that resolves in the base tree of the host asset; a refusal shows its error text under the button | `Enter` on the focused button | `cmd:override.entry_add { project, document, layer, input }` |
| `ui:control.surface_inspector.override_entry_value` | The value fields of the surface inspector for a part that has an entry on the active layer (colour, material parameters and the other surface payload fields), committed per field | commits on `Enter` or on loss of focus when the text changed, and for a numeric field once at the end of a field scrub (view-models.md section 6); a refused value restores the committed value and shows the error text | `Enter` commits, `Escape` restores the committed value | `cmd:override.entry_set { project, document, layer, entry, payload }` |
| `ui:control.viewport.override_pixel_target` | Draw target of the pixel editor of `ui:panel.viewport`: choosing the active override layer and a binding frame as the target of the strokes (DEF-UI-R10-450); each stroke sends one `pixel_paint` with the `PixelPatch` that the tool computed | present only while the active layer is an override layer whose host is the binding of the focused frame; a refusal `err:override.pixel_entry_parked` or `err:override.pixel_view_mismatch` shows its error text in a notification, the stroke preview is dropped and the committed pixels stay | the pointer stroke is the only input path; the keyboard canvas cursor of `accessibility/keyboard-focus.md` commits a stroke with `Enter`, `Escape` cancels | `cmd:override.pixel_paint { project, document, layer, binding, frame, patch }` |

## 5. Requirement

### REQ-UI-148 — Every non-destructive editing command with a graphical surface has a control identifier

- **Statement:** The commands `cmd:override.layer_create`, `cmd:override.layer_rename`, `cmd:override.layer_set_enabled`, `cmd:override.layer_delete`, `cmd:override.entry_remove`, `cmd:override.entry_set`, `cmd:override.pixel_paint`, `cmd:bake.node`, `cmd:bake.layer`, `cmd:bake.raster_detach`, `cmd:conflict.keep`, `cmd:conflict.reanchor`, `cmd:conflict.discard` and `cmd:conflict.bake` are each run by exactly one control of §1 to §4, `cmd:override.entry_add` is run by exactly two controls of §4 (the gizmo commit and the entry-create button), and no control sends a different command.
- **Priority:** must

#### AC-UI-148.1 — Controls send their command

- **Criterion:** For each of the 16 controls of §1 to §4, 20 generated activations (with a confirmation where the row has one) issue exactly 1 envelope of the command named in the row, with the payload fields of the row and the identifiers of the focused layer, entry, node, binding frame or conflict, and a cancelled confirmation issues 0 envelopes, in 320 of 320 activations.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [controls(16), generated_activations(20), documents_with_override_layers(1, 4), conflicts(0, 3)].
do := [for_each_control(activate(control)), confirm_where_row_has_confirmation(), cancel_confirmation_where_present()].
expect := [activations == 320, envelopes_per_activation == 1, command_named_in_row == true, payload_fields_match_row == true, identifiers_match_focused_layer_entry_node_frame_or_conflict == true, cancelled_confirmation_envelopes == 0, activations_passing == 320].
```

### TEST-UI-169 — Non-destructive editing controls

- **Verifies:** AC-UI-148.1
- **Method:** ui-interaction
- **Procedure:** For each of the 16 controls of `panel-registry-edit-controls.md` §1 to §4 drive 20 generated activations over documents with 1 to 4 override layers and 0 to 3 conflicts, check the one envelope and its payload against the row, check that an `Escape` during the gizmo drag issues nothing, that a cancelled confirmation of each of the 3 controls with one (`override_layer_delete`, `detach_raster`, `conflict_discard`) issues nothing, that `bake_layer` is disabled while its plan has a refusal, and check that the `ui:` identifier of each row is named in the `Surfaces` field of the command it runs.
