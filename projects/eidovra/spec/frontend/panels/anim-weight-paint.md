# Weight painting

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-1330 to REQ-UI-1331. Extends the list editor `ui:panel.skin_weights` with brush painting for sprite meshes and meshes (`rigging/mesh2d.md` §5, ADR-1307).

## ui:panel.anim_weight_paint — Weight painting

The panel holds the brush settings, the bone list with lock toggles and the symmetry and smoothing actions; the strokes are painted in the viewport.

### Layout (px)

```
+-- Weight painting: arm -------------------------------------------------+ 24
| Bone         lock   weight at cursor                                    |
| upper_arm_l  [ ]    0.62 [======----]                                    | 20
| fore_arm_l   [x]    0.38 [====------]                                    | 20
| Brush  mode [Add v] radius [24] strength [50%] falloff [Smooth v]       | 24
| [x] normalize  [x] mirror X   max influences 4                           | 22
| [Smooth selection] iterations [3]   [Mirror weights L>R]                | 24
```

### Metrics (px and tokens)

| Element | Value |
|---|---|
| Bone list | `ROW_H` 20 rows; lock toggle `HIT_MIN` 22; weight bar 80 x 8 px in `accent` |
| Brush cursor | circle of the brush radius, 1 px `text_primary`, inner circle at 50 % falloff |
| Weight overlay | 0 to 1 mapped on a fixed ramp from `raised` to `accent`; unweighted vertices drawn with a hatch |
| Fields | `FIELD_H` 24 |

Colours use the tokens `accent`, `raised`, `text_primary`, `on_accent`; fonts `body`, `body_strong`, `small`, `numeric`; spacing `xs` 4, `s` 6, `m` 8, `l` 12. The header is `PANEL_HEADER_H` 24, a row is `ROW_H` 20, a property row `PROP_ROW_H` 24, a field `FIELD_H` 24, a label `LABEL_W` 120 and every hit target is at least `HIT_MIN` 22 (common.md §9).

### Data source

- `qry:skin.paint_preview` while the pointer is down for the exact result of the stroke so far.
- `qry:rig.validate` for skin issues.

### Controls

| Control | Command or query |
|---|---|
| Stroke (pointer release) | `cmd:skin.paint_stroke` once, all samples of the stroke |
| Lock toggles | `cmd:skin.set_locks` |
| Smooth selection | `cmd:skin.smooth_all` |
| Mirror weights | `cmd:skin.mirror_weights` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Auto weights (button) | `cmd:skin.auto_weights` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| List editing of a vertex | `cmd:skin.set_weights` |

### Selection

The skinned node is selected as `Node`; the active bone is the focused bone of the skeleton hierarchy.

### States

**Text table: ui:panel.anim_weight_paint.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a sprite to paint its weights."` | `-` | `REQ-UI-1330` |
| 2 | `no_skin(Node)` | `"No skin. Run Auto weights first."` | `-` | `REQ-UI-1330` |
| 3 | `loading` | `"Loading"` | `-` | `REQ-UI-1330` |
| 4 | `error(Code) and \+ own_row(Code)` | `"{code} - {message}"` | `-` | `REQ-UI-1330` |
| 5 | `locked_refusal(Refused)` | `"{count} {count, plural, one {vertex} other {vertices}} could not change because of locked bones."` | `count (en-1)` | `REQ-UI-1331` |
| 6 | `mirror_bones_unpaired(Bones)` | `"Left and right bones do not match."` | `-` | `REQ-UI-1331` |
| 7 | `stroke_invalid(Code, Field)` | `"{code} at field {field}"` | `-` | `REQ-UI-1330` |
| 8 | `true` | `"Weight painting: {node}"` | `-` | `REQ-UI-1330` |

Six states: ready (row 8), empty (rows 1 and 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (none, this panel disables no control), and the panel-specific states (rows 5 to 7).

| State | Text |
|---|---|
| No skin | row 2 of the text table |
| Locked refusal | row 5 of the text table (listed from `refused_vertices`) |
| Unpaired bones | row 6 of the text table (`err:skin.mirror_bones_unpaired`) |
| Invalid stroke | The error line shows `err:skin.stroke_invalid` and the field: row 7 of the text table |

Loading and error states follow `common.md` §2 and §8; a refused command shows its `err:` code and message in the error line and leaves the document unchanged.

### Context menu

Bone row: Lock; Unlock; Select vertices of this bone; Paint with this bone. Viewport: Set brush mode.

### Keyboard

Keymap context: `Panel:anim_weight_paint` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

- Bracket keys change the radius; Shift+bracket changes the strength.
- 1 to 5 choose Add, Subtract, Replace, Smooth, Erase.
- X toggles mirror; L toggles lock of the active bone.
- Up and Down move the active bone in the list.

Focus follows `common.md` §7: Tab moves between regions in the order of the layout, a focus ring of 2 px in `accent` shows the focused control, and Escape cancels a drag or a text edit with no command sent.

### Accessibility

- Each bone row reads "<bone>, weight <value>, locked or unlocked".
- The overlay has a numeric readout of the weight under the cursor in a live region.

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

### REQ-UI-1330 — A stroke is one command and exactly previewed
- **Statement:** The stroke sends one `cmd:skin.paint_stroke` on release; the overlay during the stroke equals `qry:skin.paint_preview` for the samples so far.
- **Priority:** must

#### AC-UI-1330.1 — One stroke, exact preview
- **Criterion:** A stroke with 400 samples sends one command; the vertices changed equal those of the last preview and undo restores them in one step.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1331 — Locks are honoured and reported
- **Statement:** Vertices refused because of locks are listed in the panel and left unchanged.
- **Priority:** must

#### AC-UI-1331.1 — Locks
- **Criterion:** With bone L locked, a stroke over L-weighted vertices leaves their L weight unchanged and the panel lists the refused vertices.
- **Verification:** ui-interaction
- **Class:** exact

### TEST-UI-1330 — Weight painting
- **Verifies:** AC-UI-1330.1, AC-UI-1331.1
- **Method:** ui-interaction
