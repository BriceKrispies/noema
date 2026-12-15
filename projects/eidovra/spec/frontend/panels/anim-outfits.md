# Slots and skin sets

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1335 to REQ-UI-1336. Slots, attachments and skin sets are RIG's (`rigging/outfits.md`, ADR-1308).

## ui:panel.anim_outfits — Slots and skin sets

The panel edits slots and attachments, assigns them to named skin sets and previews a set on the character.

### Layout (px)

```
+-- Skin sets ------------------------------------------ [+ slot] [+ set] -+ 24
| Slots            | Sets:  [base] [ranger] [winter]    (default: base)       |
| hand_r   order 5 |  slot     base       ranger      winter                  |
|  sword  shield   |  hand_r   sword      bow         (empty)                 | 24
| head     order 8 |  head     bare       hood        hood                    | 24
|  bare hood       |                                                          |
| Retarget: fox_rig > wolf_rig  Partial  2 unmapped  [Open report]            | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Slot tree | `NAME_COL_W` 200 px, rows `ROW_H` 20, attachments indented 16 px |
| Set matrix | columns 120 px, rows `PROP_ROW_H` 24, cells are drop targets |
| Preview | selecting a set column header previews it in the viewport |
| Report row | 24 px |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:rig.outfit_list` for slots, attachments and sets.
- `qry:rig.outfit_resolve` for the preview and the resolution of the active set.
- `qry:rig.retarget_report` for the compatibility row.

### Controls

| Control | Command or query |
|---|---|
| Add slot | `cmd:rig.slot_create` |
| Edit or reorder slot | `cmd:rig.slot_update` |
| Remove slot | `cmd:rig.slot_remove` |
| Add attachment (drop a node or asset) | `cmd:rig.attachment_add` |
| Rename or replace attachment | `cmd:rig.attachment_update` |
| Remove attachment | `cmd:rig.attachment_remove` |
| New, duplicate set | `cmd:rig.outfit_create` |
| Cell assignment, includes, rename | `cmd:rig.outfit_set` |
| Delete set | `cmd:rig.outfit_delete` |
| Make default | `cmd:rig.outfit_set_default` |
| Preview set (select column) | `cmd:rig.outfit_preview` (session) |
| Retarget clip onto the other rig | `cmd:clip.retarget` |
| Report row | `qry:rig.retarget_report` |

### Selection

The skeleton node is selected as `Node` and a slot socket as `Socket`; slots, attachments and the focused set column are panel-local focus.

### States

**Text table: ui:panel.anim_outfits.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to edit its skin sets."` | `-` | `REQ-UI-1335` |
| 2 | `no_skeleton(Asset)` | `"This asset has no skeleton."` | `-` | `REQ-UI-1335` |
| 3 | `no_slots(Slots)` | `"No slots yet. Add a slot on a socket."` | `-` | `REQ-UI-1335` |
| 4 | `loading` | `"Loading"` | `-` | `REQ-UI-1335` |
| 5 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1335` |
| 6 | `retarget_incompatible(Report)` | `"Incompatible"` | `-` | `REQ-UI-1335` |
| 7 | `in_use(Referrers)` | `"Used by {referrers}."` | `-` | `REQ-UI-1336` |
| 8 | `outfit_cycle(Sets)` | `"These sets include each other."` | `-` | `REQ-UI-1336` |
| 9 | `true` | `"(default: {default_set})"` | `-` | `REQ-UI-1335` |

Six states: ready (row 9), empty (rows 1 to 3), loading (row 4, shown after 150 ms), error (row 5, with Retry), disabled (row 6), and the panel-specific states (rows 7 and 8).

| State | Text |
|---|---|
| No skeleton | row 2 of the text table |
| No slots | row 3 of the text table |
| In use | row 7 of the text table (`err:rig.slot_in_use`, `err:rig.attachment_in_use`, `err:rig.outfit_in_use`) |
| Cycle | row 8 of the text table (`err:rig.outfit_cycle`) |
| Incompatible | Report row reads row 6 of the text table and the retarget button is disabled |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Slot: Add attachment; Rename; Remove. Attachment: Make default; Remove. Set: Duplicate; Make default; Delete.

### Keyboard

Keymap context: `Panel:anim_outfits` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Arrow keys move among matrix cells; Enter opens the attachment list of the cell; Delete assigns empty.
- Ctrl+D duplicates the focused set.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- The matrix is a `grid`; each cell reads "<slot>, <set>, <attachment or empty>".
- Preview state is announced as "Previewing <set>".

### Window sizes

| Panel width | Behaviour |
|---|---|
| 480 and wider | All regions of the layout are shown. |
| 320 to 479 | Secondary columns and the footer line are hidden; every control stays reachable through the header overflow menu "More". |
| Under 320 | The panel shows one region at a time with a segmented switch of `HIT_MIN` height; no control is removed. |

Home rectangle: the lower right group of `ui:ws.skeletal_rigging` (workspace file section 2).

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 401, 340, 655 | Default preset rectangle |
| 1366 x 768 | 1026, 401, 340, 343 | Same order of regions; the height follows the dock |
| 1024 x 640 | rail 1000, 56, 24, 560 | The group becomes a 24-point rail; the panel opens as an overlay from its rail tab |

At a group height of 120 points the panel shows its header and about three rows and scrolls vertically; every control stays reachable through the header overflow menu "More".

### Native and browser

Identical. All state shown is read through queries; no panel holds domain state.

### REQ-UI-1335 — Preview is session only
- **Statement:** Selecting a set sends `cmd:rig.outfit_preview` only and leaves history unchanged.
- **Priority:** must

#### AC-UI-1335.1 — Preview
- **Criterion:** After previewing 10 sets the history head and document encoding are unchanged and the viewport shows the resolved attachments of the last one.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1336 — Refusals name referrers
- **Statement:** A refused removal lists the referrers returned by the owner.
- **Priority:** must

#### AC-UI-1336.1 — Referrers
- **Criterion:** Removing an assigned attachment shows its error text with the set names and changes nothing.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1335 — Slots and skin sets
- **Verifies:** AC-UI-1335.1, AC-UI-1336.1
- **Method:** ui-interaction
