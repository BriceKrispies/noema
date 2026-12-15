# Masks, clipping and layer transform panels

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2103 to REQ-UI-2105. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/fx-masks.md`, `fx-transform.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Masks and clipping (`ui:panel.fx_masks`)

Creates, paints and edits the layer mask, group mask and per-effect masks of the active layer, and sets clipping to the layer below. A mask is painted with the ordinary drawing tools; the panel selects which mask the tools paint (the mask target, session state).

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_masks` | Masks and clipping | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Masks and clipping ------------------------------------------------------+ 24
| Layer: Armour                                                              | 20
| Clip to layer below  [x]       Chain: Base, Armour, Trim (3)               | 24
+----------------------------------------------------------------------------+
| (o) Layer mask   [ thumb 32x32 ]  Source: Painted                          | 40
|     [x] Enabled  [ ] Invert  Density [ 100 ]  [ ] Linked                    | 24
|     Mode: Alpha v          Outside: [ 255 ]                                  | 24
|     [Paint mask]  [Create v]  [Apply]  [Delete]                             | 28
+----------------------------------------------------------------------------+
| ( ) Effect mask: Drop shadow  [ thumb ]                                    | 32
+----------------------------------------------------------------------------+
```

Mask thumbnails are 32 by 32 px, drawn with nearest-neighbour scaling over a `checker` token background. Rows are `PROP_ROW_H` 24 px unless stated. Buttons are `FIELD_H` 24 px high with a 22 px minimum hit height. The radio selects the mask target that painting tools write; the target is shown in the status bar as "Painting: layer mask".

**Text table: ui:panel.fx_masks.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_layer(Sel)` | `"Select a layer to edit its masks."` | `-` | `REQ-UI-2103` |
| 2 | `chain_len(Chain) > 1` | `"Chain: {names}"` | `-` | `REQ-UI-2103` |
| 3 | `true` | `"No mask. Use Create."` | `-` | `REQ-UI-2103` |

### Data source

- `qry:fx.mask_get` for the mask of the active layer and of each effect (properties and resolved source).
- `qry:fx.clip_chain` for the chain line.
- `qry:fx.stack_get` for the effect list.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Clip to layer below checkbox | `cmd:fx.clip_set` `{ clip_to_below }` | The layer has a layer below in its parent |
| Create menu (Reveal all, Hide all, From selection, From alpha, From luma) | `cmd:fx.mask_create` `{ from }` | The target has no mask; From selection needs a selection |
| Enabled, Invert, Linked, Density, Mode, Outside, Source | `cmd:fx.mask_set` with the field | The target has a mask |
| Paint mask | `cmd:tool.select` for the last drawing tool, with the mask target set as session state; no document command | The target has a Painted mask |
| Apply | `cmd:fx.mask_apply` `{ confirm_lose }` after the dry run shows the count | The layer is a raster layer with a mask |
| Delete | `cmd:fx.mask_delete` `{ confirm_painted }` after the inline confirmation when the mask has painted pixels | The target has a mask |
| Mask target radio | Local session state; sends no command | Always |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active layer through `qry:selection.get`; the mask target (layer mask or one effect mask) is panel-local session state and is read by the drawing boundary to choose the `DrawTarget`. The panel writes no selection.

### States

| State | Text |
|---|---|
| No layer | "Select a layer to edit its masks." |
| No mask | "No mask. Use Create." with the Create menu enabled |
| Group layer | The Apply control is disabled with the reason of `err:fx.apply_needs_bake` |
| Chain too long | The clip checkbox refuses with `err:fx.clip_chain_too_long` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Invert mask | `cmd:fx.mask_set` (invert) | The target has a mask |
| Disable mask | `cmd:fx.mask_set` (enabled) | The target has a mask |
| Apply mask | `cmd:fx.mask_apply` | Raster layer with a mask (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Delete mask | `cmd:fx.mask_delete` | The target has a mask |
| Unclip | `cmd:fx.clip_set` | The layer is clipped |

### Keyboard

Keymap context: `Panel:fx_masks`, `Panel:fx_transform` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move between the mask rows |
| Space | Toggle Enabled on the focused row |
| I | Toggle Invert on the focused row (this panel only) |
| Delete | Delete the focused mask (confirmation inline) |
| Enter | Start painting the focused mask |

### Accessibility

The mask rows form a `radiogroup` named "Mask target"; the thumbnail has the name "Mask preview" and is not focusable; the state of Enabled and Invert is announced with the row. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2103 — Mask edits are single commands and painting targets the mask
- **Statement:** Each mask control sends one command of the controls table; while a mask is the target, the pixel tools paint the mask and never the layer's pixels, and the status bar names the target.
- **Priority:** must

#### AC-UI-2103.1 — Create and edit
- **Criterion:** Choosing Create > From selection sends one `cmd:fx.mask_create` with `from` `FromSelection`; toggling Invert sends one `cmd:fx.mask_set` with `invert` true; a Delete of a painted mask without confirming sends no command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("raster-layer"), selection_rect(8, 8, 16, 16), panel("ui:panel.fx_masks")].
do := [choose_menu("Create", "From selection"), toggle("Invert"), click("Delete"), press("Escape")].
expect := [commands_sent == ["cmd:fx.mask_create", "cmd:fx.mask_set"], create_from == "FromSelection", invert == true].
```

#### AC-UI-2103.2 — Painting goes to the mask
- **Criterion:** With the layer mask as the target, a pencil stroke of 5 pixels changes 5 mask pixels and 0 layer pixels; with the layer as the target it changes 5 layer pixels and 0 mask pixels.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("raster-layer-with-mask"), tool("pencil")].
do := [select_mask_target("layer_mask"), stroke(5), select_mask_target("layer"), stroke(5)].
expect := [mask_pixels_changed_first == 5, layer_pixels_changed_first == 0, mask_pixels_changed_second == 0, layer_pixels_changed_second == 5].
```


## Layer transform (`ui:panel.fx_transform`)

Edits the non-destructive transform and crop of the active layer: translation, scale ratio, rotation (stored in radians), flips, pivot and resample method, and the crop rectangle. The source pixels stay intact; the panel shows a live preview from `qry:fx.transform_preview` and commits the transform only on request.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_transform` | Layer transform | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Layer transform ---------------------------------------------------------+ 24
| Move      X [  12 ]  Y [  -4 ]                                             | 24
| Scale     W [ 3 / 2 ]  H [ 3 / 2 ]  [x] Lock ratio                         | 24
| Rotate    [ 45.00 ] deg   Pivot: Centre v                                  | 24
| Flip      [Horizontal] [Vertical]                                          | 24
| Resample  Nearest v                                                        | 24
| Crop      X [ 0 ] Y [ 0 ] W [ 32 ] H [ 32 ]        [Set] [Clear]           | 24
| [Reset]   [Commit transform]   [Commit crop]                               | 28
+----------------------------------------------------------------------------+
```

Rows are `PROP_ROW_H` 24 px; label column `LABEL_W` 120 px reduced to 64 px in this panel; ratio fields are two numeric fields (numerator, denominator) of 40 px each separated by a slash. The rotation field shows degrees with 2 decimals and stores radians (`angle`); the shown value is the stored value times `180 / pi`, rounded for display only, and an edit multiplies by `pi / 180` and is canonicalised to the nearest `ANGLE_STEP` (`fx-transform.md` section 3 rule 2); this is the conversion at the edge of `contracts.md` section 7.1.

**Text table: ui:panel.fx_transform.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_layer(Sel)` | `"Select a layer to transform it."` | `-` | `REQ-UI-2105` |
| 2 | `has_crop_outside(Crop) > 0` | `"{count} {count, plural, one {pixel} other {pixels}} hidden by the crop"` | `count (en-1)` | `REQ-UI-2105` |
| 3 | `true` | `"Transform of {name}"` | `-` | `REQ-UI-2105` |

### Data source

- `qry:fx.stack_get` for the stored `SourceTransform` and `CropRect`.
- `qry:fx.transform_preview` for the preview pixels while a field is being edited (before release).
- `qry:fx.crop_outside` for the hidden pixel count.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Move, Scale, Rotate, Flip, Pivot, Resample fields | `cmd:fx.transform_set` `{ transform }` on release or Enter | A layer is active |
| Scale ratio fields | `cmd:fx.transform_set` with the reduced ratio | A layer is active |
| Reset | `cmd:fx.transform_set` with the identity transform | The transform is not the identity |
| Commit transform | `cmd:fx.transform_commit` `{ confirm_lose }` after the dry run shows the count | The transform is not the identity |
| Crop Set | `cmd:fx.crop_set` `{ rect: Some }` | The rectangle is valid |
| Crop Clear | `cmd:fx.crop_set` `{ rect: None }` | The layer has a crop |
| Commit crop | `cmd:fx.crop_commit` `{ confirm_lose }` after the dry run shows the count | The layer has a crop |
| Canvas handles (drag, session) | `qry:fx.transform_preview` while dragging; `cmd:fx.transform_compose` on release | The Transform layer tool is active |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active layer through `qry:selection.get`; the panel writes no selection.

### States

| State | Text |
|---|---|
| No layer | "Select a layer to transform it." |
| Identity | Reset and Commit transform disabled with the reason "No transform to commit" |
| Refused | The refusal line of `err:fx.transform_unsupported` inline; the transform is unchanged |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Reset transform | `cmd:fx.transform_set` | Transform is not the identity |
| Commit transform | `cmd:fx.transform_commit` | Transform is not the identity (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Clear crop | `cmd:fx.crop_set` | The layer has a crop |

### Keyboard

Keymap context: `Panel:fx_masks`, `Panel:fx_transform` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Tab | Next field |
| Arrow keys on the canvas with the Transform layer tool | Move by 1 pixel (Shift 8) and send `cmd:fx.transform_compose` on key release |
| Enter | Send the typed value |
| Escape | Cancel the drag or the field, sending nothing |

### Accessibility

Each field is a `spinbutton` with its unit named; the preview announces nothing per frame; the commit confirmation is announced as an alert. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2105 — Transform edits never degrade the source
- **Statement:** Repeated edits of the panel send one command per release and leave the source pixels unchanged until a commit; the preview equals the evaluated result.
- **Priority:** must

#### AC-UI-2105.1 — Repeated edits
- **Criterion:** After 20 successive transform edits in the panel (alternating scale 3/2 and 2/3 and rotation of 45 degrees and back), the layer's evaluated pixels equal the pixels for the final stored transform applied once to the source, and the source cel hash is unchanged; 20 envelopes were sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("raster-layer"), panel("ui:panel.fx_transform")].
do := [repeat(10, [type_in("Scale W", "3/2"), type_in("Scale W", "2/3")]), source_hash_read()].
expect := [envelopes_sent == 20, evaluated_equals_single_application == true, source_hash_unchanged == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.mask.add` | Add layer mask | `cmd:fx.mask_create` | — | `layer_selected` | — | Creates a Reveal-all layer mask on the active layer (submenu: reveal all, hide all, from selection, from alpha, from luma). |
| `ui:menu.layer.clip` | Clip to layer below | `cmd:fx.clip_set` | — | `layer_selected` | — | Toggles clipping of the active layer to the layer below. |
| `ui:menu.edit.transform_layer` | Transform layer | `cmd:tool.select { tool: transform_layer }` | — | `layer_selected` | `ui:predicate.tool_active` | Starts the non-destructive layer transform with canvas handles. |

Requested for the Layer and Edit menus of `application-shell/menus-file-edit-view-image-layer-select.md`; — is requested with them (it is true when the active layer has `clip_to_below`).

## Tests

### TEST-UI-2103 — Mask edits are single commands and painting targets the mask
- **Verifies:** AC-UI-2103.1, AC-UI-2103.2
- **Method:** ui-interaction

### TEST-UI-2105 — Transform edits never degrade the source
- **Verifies:** AC-UI-2105.1
- **Method:** ui-interaction

