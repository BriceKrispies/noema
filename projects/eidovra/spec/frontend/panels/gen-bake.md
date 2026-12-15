# Bake and links

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_bake` (right-dock panel: the right bottom group of `ui:ws.material_lighting`). Requirements REQ-UI-1202 and REQ-UI-1403. Domain specification: `synthesis/procedural/bake.md`, `commands.md`. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_bake` | Bake and links | right | yes | yes | `panels/gen-bake.md` |

## 1. Purpose

Bakes a procedural output into a layer, a frame range, a tileset or a new sprite; lists the bake links of the sprite with their stale state and corrected-pixel counts; rebakes keeping manual corrections; unlinks.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Bake and links ---------------------------------------------- [x] --+ 24
| Output [ sprite v ]  Target [ New layer v ]  Sprite [ hero v ]        | 24
| Frame [ 0 ]  Anchor [ Top left v ]  Frames [ 24 ] fps [ 12 ]          | 24
| Plan: 24 cels · 1 new layer · no loss                  [ Bake ]       | 24
+----------------------------------------------------------------------+
| Links                                                                 | 20
|  fire_loop → hero/fire   24 cels  stale   corrected 312 px  [Rebake]  | 20
|  rock_tile → tiles       16 tiles current corrected 0 px    [Rebake]  | 20
+----------------------------------------------------------------------+
| Link detail: corrected pixels mask · 41 also changed in the source    |
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Form | 3 rows of `PROP_ROW_H` 24 | `control_fill` |
| Plan line | 24 | `text_secondary`; `warning` when loss is possible |
| Links list | `ROW_H` 20, virtualized | `panel`; stale rows `warning` marker |
| Detail | to the bottom, mask image 128 x 128 at integer zoom | `sunken` |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

Workspace `ui:ws.material_lighting` (`workspaces/material-lighting.md` section 2): the right bottom group, tabs `gen_bake`, `performance` and `revision_history`. The panel body is the group rectangle below its 24-point tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 541, 340, 515 | Body 491 high. The form (72) and plan line (24) take 96; the links list and the detail share the remaining 395. The 128 x 128 mask fits at integer zoom 1. |
| 1366 x 768 | 1026, 541, 340, 203 | Body 179 high. The form and plan line take 96; the links list takes what it needs and the detail region gets the rest. Below 128 points the mask is clipped to its region and scrolls; its zoom stays 1. |
| 1024 x 640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high. Body 536 high; the form and plan line take 96 and the mask fits. Each form row keeps its fields in order; a field that does not fit the 200-point width moves to the next 24-point row. |

## 3. Data sources

- `qry:generator.bake_plan` (refreshes on each form change), `qry:generator.bake_links`, `qry:generator.bake_diff` (selected link), `qry:generator.status`, `qry:generator.loop_status`.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Bake | `cmd:generator.bake_raster` | plan has no refusal | A job starts; the link appears when the job commits |
| Rebake | `cmd:generator.rebake` | a link is selected and its instance exists | Job; the counts of regenerated, kept, converged and outside-rect pixels are shown on completion |
| Unlink | `cmd:generator.bake_unlink` | a link is selected | Confirmation: "Pixels remain; they will no longer regenerate." Optional "Delete orphan cels" (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Show corrections | `qry:generator.bake_diff` | a link is selected | Mask overlay in the viewport (`local:overlay`) |
| Target, anchor, frames, fps fields | `local:bake_form` | always | Form draft; plan refreshed by `qry:generator.bake_plan` |

## 5. Selection

A selected link selects its cels in the timeline through `cmd:selection.set` (`SelectionTarget::Cel`).

## 6. States

**Text table: ui:panel.gen_bake.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a document to bake into."` | `-` | `REQ-UI-1403` |
| 2 | `no_sprite(Document)` | `"Open a sprite to bake into."` | `-` | `REQ-UI-1403` |
| 3 | `no_links(Links)` | `"No baked output yet."` | `-` | `REQ-UI-1403` |
| 4 | `loading(Job)` | `"Loading"` | `-` | `REQ-UI-1403` |
| 5 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1403` |
| 6 | `no_link_selected(Selection)` | `"Select a link first."` | `-` | `REQ-UI-1403` |
| 7 | `link_instance_missing(Link)` | `"The link instance is missing."` | `-` | `REQ-UI-1403` |
| 8 | `bake_disabled(Plan)` | `"Fix the plan refusal first."` | `-` | `REQ-UI-1403` |
| 9 | `plan_refused(Plan)` | `"{code} - {message}"` | `-` | `REQ-UI-1403` |
| 10 | `loss_possible(Plan)` | `"Indexed target: some colours will map to the nearest palette colour."` | `-` | `REQ-UI-1403` |
| 11 | `link_stale(Link)` | `"Source changed since the last bake"` | `-` | `REQ-UI-1403` |
| 12 | `unlink_confirm(Link)` | `"Pixels remain; they will no longer regenerate."` | `-` | `REQ-UI-1403` |
| 13 | `true` | `"Plan: {count} {count, plural, one {cel} other {cels}}, no loss"` | `count (en-1)` | `REQ-UI-1403` |

Six states: ready (row 13), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (rows 6 to 8), and the panel-specific states (rows 9 to 12).

| State | Text and placement |
|---|---|
| No sprite | "Open a sprite to bake into." |
| No links | "No baked output yet." |
| Plan refusal | Plan line in `error`: the code, e.g. `err:generator.bake_loop_count` "Loop needs 24 frames" |
| Loss possible | Plan line in `warning`: "Indexed target: some colours will map to the nearest palette colour." |
| Link stale | Row marker and text "Source changed since the last bake" |
| Loading | "Loading..." in the links list area, shown after 150 ms (`common.md` section 2, rule 1); the plan line shows "Planning..." while `qry:generator.bake_plan` is pending |
| Error | Query error: `code — message` with a Retry button that re-issues the query. Command error: `code — message` on the error line (20 px) at the bottom of the panel; the form draft is kept and the links list is unchanged |
| Stale | The "Link stale" row above. The plan line is re-read on every form change, so it shows no stale text of its own |
| Partial | "Showing first 512 of N" under the links list, when the links query returns more than 512 rows without a cursor (`common.md` section 4.1) |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` section 7).

| Control | Disabled when | Reason text |
|---|---|---|
| Bake | the plan has a refusal | "The plan is refused: see the plan line." |
| Rebake | no link is selected | "Select a link to rebake." |
| Rebake | the link's instance no longer exists | "The link's instance no longer exists; unlink it." |
| Unlink | no link is selected | "Select a link to unlink." |
| Show corrections | no link is selected | "Select a link to show its corrections." |

### Virtualization

The links list is virtualized: it renders only the rows in [scroll_row - 8, scroll_row + visible + 8), with `OVERSCAN_ROWS` 8 and `ROW_H` 20 (`common.md` section 9.2). The list query has no cursor, so it shows its first 512 rows with the Partial notice above; the list never exceeds the 65 536-row limit (`common.md` section 9.3).

## 7. Interactions

- Rebake never overwrites corrected pixels (`INV-SYN-1430`); the result line says how many were kept.
- Bake into an existing layer shows a confirmation that names the cels it will replace.
- A rebake running while the source changes is not cancelled; its result is applied only when its inputs equal the current inputs (`workspaces/shared-rules.md` job policy).

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Rebake | `cmd:generator.rebake` | link |
| Show corrections | `qry:generator.bake_diff` | link |
| Select cels | `cmd:selection.set` | link |
| Unlink | `cmd:generator.bake_unlink` | link (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Open instance | `local:OpenPanel(generation_params)` | link |

## 9. Keyboard and focus

Keymap context: `Panel:gen_bake` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Ctrl+B | Bake |
| F2 | No rename (links are not named) |
| Alt+Up, Alt+Down | Move link focus |

Focus order: form fields in order, plan line, Bake, links list, link detail.

Keymap context: the chords of this panel (Ctrl+B to bake; Alt+Up and Alt+Down to move link focus) are default bindings of commands in the keymap context `Panel:ui:panel.gen_bake`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. The panel binds nothing in the workspace context `Workspace:material_lighting`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| Links list | role `listbox`; row name "<instance> to <target>, <n> cels, <stale or current>, <k> corrected pixels" | Announces rebake counts on completion |
| Plan line | role `status` | Announces refusals |
| Mask image | role `img`, name "Corrected pixels of <link>" | None |

Selecting a link exposes `selected = true` and announces its name, stale state and corrected-pixel count once. Progress of a bake or rebake is not announced per tick; only the completion counts are. The stale state is the text "Source changed since the last bake" and the warning marker has that text too; a plan refusal is the text of the plan line. Reduced motion: the progress indicator and the mask overlay take effect at once, with no easing.

## 11. Native and browser

Identical.

### REQ-UI-1403 — Baking uses bake commands and reports loss

- **Statement:** Bake, Rebake and Unlink send exactly `cmd:generator.bake_raster`, `cmd:generator.rebake` and `cmd:generator.bake_unlink`; the plan line is `qry:generator.bake_plan`; a plan with possible loss or a refusal is shown before the command is sent.
- **Priority:** must

#### AC-UI-1403.1 — Plan before bake

- **Criterion:** For a loop of 16 frames with count set to 15, the plan line shows `err:generator.bake_loop_count`, Bake is disabled and 0 `bake_raster` envelopes are sent; with count 16 it is enabled and 1 envelope is sent on press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("proc-loop-16-open")].
do := [set_count(15), observe_plan(), set_count(16), press_bake()].
expect := [plan_error_at_15 == "generator.bake_loop_count", bake_enabled_at_15 == false, bake_envelopes == 1].
```

### TEST-UI-1403 — Bake and links
- **Verifies:** AC-UI-1403.1
- **Method:** ui-interaction

### REQ-UI-1202 — Bake states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle at each window size is the Window sizes table, and its own chords are bindings in the keymap context `Panel:ui:panel.gen_bake`.
- **Priority:** must

#### AC-UI-1202.1 — States, sizes and context

- **Criterion:** The six states no_sprite, no_links, plan_refusal, loss_possible, link_stale and loading render the exact texts of the States table (6 of 6 by string equality); the five disabled reasons of the Disabled controls table render as tooltip text (5 of 5); the group rectangles at 1920x1080 and 1366x768 are 1580,541,340,515 and 1026,541,340,203 at tolerance 0; at 1024x640 the rail is 1000,56,24,560 and the overlay is 200 wide and 560 high; Ctrl+B, Alt+Up and Alt+Down are bound in `Panel:ui:panel.gen_bake` (3 of 3).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("proc-loop-16-open"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_sprite", "no_links", "plan_refusal", "loss_possible", "link_stale", "loading"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Ctrl+B", "Alt+Up", "Alt+Down"])].
expect := [state_texts == table_texts, disabled_reason_texts == 5, group_rects == [[1580, 541, 340, 515], [1026, 541, 340, 203]], rail_1024 == [1000, 56, 24, 560], overlay_1024 == [200, 560], keymap_context == "Panel:ui:panel.gen_bake", bound_in_context == 3].
```

### TEST-UI-1202 — Bake states, sizes and keymap context
- **Verifies:** AC-UI-1202.1
- **Method:** ui-interaction

