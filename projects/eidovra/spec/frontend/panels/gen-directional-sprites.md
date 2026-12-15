# Directional sprite sets

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_directional_sprites` (right-dock panel). Requirements REQ-UI-1408. Domain specification: `rendering/pixel-3d.md` section 5. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_directional_sprites` | Directional sprites | right | yes | yes | `panels/gen-directional-sprites.md` |

## 1. Purpose

Defines and renders four-directional, eight-directional or arbitrary-direction sprite sets from one asset and clip, shows per-direction status, mirrors directions, and exports through the sprite tags.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Directional sprites ------------------------------------------- [x] --+ 24
| Set [ knight-walk v ] [+ New] [Delete]    Asset [ knight ] Clip [walk]  | 24
| Directions (o) 4 ( ) 8 ( ) Custom [ 12 ] start [ 0 ]   Frames [0..5]     | 24
| Sprite [ knight_sheet ]  Camera [ iso-2-1 v ]   Mirror [W <- E] [+]      | 24
+-------------------------------------------------------------------------+
|  S      yaw 0      6 frames  rendered  overlays 14   [Render]            | 20
|  E      yaw 16384  6 frames  rendered  overlays 2    [Render]            | 20
|  N      yaw 32768  6 frames  stale                    [Render]            | 20
|  W      mirror of E (flip)                                               | 20
+-------------------------------------------------------------------------+
| [Render all directions]   [Bake to pixels]   [Export sheet...]           | 24
+-------------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Header rows | 3 x `PROP_ROW_H` 24 | `control_fill` |
| Direction list | `ROW_H` 20, virtualized, one row per direction (64 at most) | `panel`; stale `warning`; conflict count `error` |
| Action row | 24 | `accent` primary on Render all |
| Preview strip (optional, when width >= 340) | thumbnails 48 x 48 per direction, nearest neighbour | checker tokens |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 345, 756, 1230, 300 | Default preset rectangle of `ui:ws.three_d` (workspace file section 2) |
| 1366 x 768 | 345, 444, 676, 300 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 269, 496, 526, 120 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:render.directional_status`, `qry:camera.preset_list`, `qry:render.cache_status`, `qry:render.source_bounds`, `qry:clip.list` (clip choice).

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| New set, Save changes | `cmd:render.directional_create`, `cmd:render.directional_update` | sprite has a derived layer of the camera view size | Bindings and tags created or replaced; refusals show `err:render.invalid_direction`, `err:render.invalid_view`, `err:render.sprite_layer_missing`, `err:render.binding_overlap` |
| Delete set | `cmd:render.directional_delete` | set exists | Bindings and tags removed; cels and overlays stay |
| Direction count and custom names | `local:set_draft` | always | Draft; yaws shown from the formula (65536 / count turns) |
| Mirror pair (add, remove) | `local:set_draft`, committed with Save changes | both names exist | Target direction marked "mirror of <source> (flip)" |
| Render (row), Render all directions | `cmd:render.directional_render` | set exists | Jobs per rendered binding; row status updates from `qry:render.directional_status` |
| Bake to pixels | `cmd:render.detach_range` with the set | all frames rendered | One history entry; confirmation names the frame count |
| Export sheet | `local:OpenPanel(export_settings)` with the sprite and its tags preselected | sprite exists | Opens the export panel (EXP commands there) |
| Open direction in editor | `cmd:selection.set` of the direction frames | row selected | Timeline selects the direction tag |

## 5. Selection

A direction row selects its tag and frames through `cmd:selection.set`.

## 6. States

**Text table: ui:panel.gen_directional_sprites.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a document to define directional sets."` | `-` | `REQ-UI-1408` |
| 2 | `no_sets(Sprite)` | `"No directional sets. Create one to render an asset from several headings."` | `-` | `REQ-UI-1408` |
| 3 | `loading(Sets)` | `"Loading"` | `-` | `REQ-UI-1408` |
| 4 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1408` |
| 5 | `no_derived_layer(Sprite)` | `"Create the derived layer first."` | `-` | `REQ-UI-1408` |
| 6 | `no_set(Sprite)` | `"Create a set first."` | `-` | `REQ-UI-1408` |
| 7 | `not_all_rendered(Set)` | `"Render every direction first."` | `-` | `REQ-UI-1408` |
| 8 | `no_direction_selected(Row)` | `"Select a direction first."` | `-` | `REQ-UI-1408` |
| 9 | `mirror_names_missing(Pair)` | `"Both directions must exist."` | `-` | `REQ-UI-1408` |
| 10 | `no_sprite(Document)` | `"Open a sprite first."` | `-` | `REQ-UI-1408` |
| 11 | `step_rounded(Directions)` | `"Step rounded: 65536 is not divisible by {directions}"` | `-` | `REQ-UI-1408` |
| 12 | `true` | `"{count} {count, plural, one {direction} other {directions}}"` | `count (en-1)` | `REQ-UI-1408` |

Six states: ready (row 12), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 10), and the panel-specific states (row 11).

| State | Text and placement |
|---|---|
| No sets | row 2 of the text table |
| Sprite lacks derived layer | Header line `error`: row 5 of the text table, with a button sending `cmd:image.create_derived_layer` |
| Rendering | Row progress; Render buttons disabled for rows in flight |
| Conflicts | Row shows the count; clicking opens the conflicts list of the selected binding (`ui:panel.document_overrides`) |
| Step rounded | Header badge row 11 of the text table in `warning` |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Corrections painted on a direction survive re-rendering (tier-4 overlays anchor per binding and frame); the overlay count of each row is shown.
- Editing a mirrored cel asks to detach it (`cmd:bake.raster_detach`) first; the dialog names the source direction.
- Changing the camera preset re-renders every direction (stale until rendered; never automatic).
- The yaw list is shown as degrees and turns; rotating a set by 90 degrees changes only `start_turns`.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Render this direction | `cmd:render.directional_render` | row, set exists |
| Make mirror of... | `local:set_draft` | row |
| Detach to plain raster | `cmd:bake.raster_detach` | mirrored or rendered row (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Select frames | `cmd:selection.set` | row |

## 9. Keyboard and focus

Keymap context: `Panel:gen_directional_sprites` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Ctrl+Enter | Render all directions |
| Alt+Up, Alt+Down | Move direction focus |
| M | Make the focused direction a mirror (opens the pair editor) |

Focus order: set selector, header fields in order, direction list, action row, preview strip.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Direction list | role `listbox`; row name "<direction>, yaw <deg> degrees, <n> frames, <rendered, stale or mirror of X>, <k> corrections" | Announces render completion per direction |
| Count radio group | role `radiogroup`, name "Number of directions" | Announces the resulting yaw step |
| Render all | role `button` | Announces "<n> of <m> directions rendered" |

## 11. Native and browser

Identical.

### REQ-UI-1408 — Directional sets are driven by directional commands

- **Statement:** Create, update, delete, render and bake from this panel send exactly `cmd:render.directional_create`, `cmd:render.directional_update`, `cmd:render.directional_delete`, `cmd:render.directional_render` and `cmd:render.detach_range`; draft edits send nothing.
- **Priority:** must

#### AC-UI-1408.1 — Eight directions

- **Criterion:** Choosing 8 directions, adding the pair `W <- E` and pressing Create sends 1 `cmd:render.directional_create` whose value has 8 directions and 1 mirror pair; pressing Render all sends 1 `cmd:render.directional_render`; the draft edits sent 0 envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("character-asset-sprite-ready")].
do := [choose_eight(), add_mirror("W", "E"), press_create(), press_render_all()].
expect := [draft_envelopes == 0, create_envelopes == 1, created_direction_count == 8, created_mirror_pairs == 1, render_envelopes == 1].
```

### TEST-UI-1408 — Directional sprite sets
- **Verifies:** AC-UI-1408.1
- **Method:** ui-interaction

