# Scatter rules

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-840 to REQ-UI-841 and REQ-UI-1229. Scatter rules, their members and the tile bake are
ENV's (`cmd:scatter.rule_create`, `cmd:scatter.rule_update`, `cmd:scatter.rule_delete`, `cmd:scatter.override_set`,
`cmd:scatter.override_clear`, `cmd:scatter.bake_tile`; `qry:scatter.preview_tile`, `qry:scatter.override_status`). The
registry row `ui:panel.scatter_rules` is in `application-shell/panel-registry.md` §1.

## Scatter rules panel (`ui:panel.scatter_rules`)

Lists the scatter rules of the active scene, edits the focused rule's density, spacing and the object sets it places, and
shows a preview of one tile. Individual scattered members can be overridden by hand and the override cleared; baking a tile
turns its members into authored scene objects.

### Layout (px)

```
+-- Scatter rules ------------------------------ [+ rule] [del] --+ 24
| Rule            Biome        Density     Members  Overrides   | 20
| pines           forest       0.08 /m²    3 kinds  2           | 20
| rocks           hill         0.01 /m²    1 kind   0           | 20
+-------------------------------------------------------------------+
| Tile preview 32 × 32 m (member count 84)        [bake tile]       | 24
+-------------------------------------------------------------------+
```

### Window sizes

Workspace `ui:ws.scene_composition`, group centre bottom (tabs timeline (scene view), scene_tile_editor, scatter_rules, log). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 345, 816, 1230, 240 | Full layout as drawn: the rule table and the tile preview bar; body 216 px, the rule table scrolls. |
| 1366x768 | 345, 504, 676, 240 | Full layout as drawn; body 216 px. |
| 1024x640 | 269, 496, 526, 120 | Body 96 px: the rule table shows its header and 2 rows; the preview bar keeps Bake tile, and the member count moves to the bar's tooltip. |

Virtualization: the rule table can exceed 200 rows. It builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A list with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3). A tile preview with more than 200 members draws only the members inside its visible canvas rectangle, plus 8 members of overscan ordered by position.

### Data source

- `qry:scene.get` for the rules of the active scene and the biomes they reference.
- `qry:scatter.preview_tile` for the tile preview at the focused tile.
- `qry:scatter.override_status` for the override count of each rule.

### Controls

| Control | Command |
|---|---|
| `+ rule`, `del` | `cmd:scatter.rule_create`, `cmd:scatter.rule_delete` (after confirmation) (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Rule fields (density, spacing, biome, members) | `cmd:scatter.rule_update` with the whole rule value |
| Override a member (in the preview) | `cmd:scatter.override_set` |
| Clear an override | `cmd:scatter.override_clear` |
| Bake tile | `cmd:scatter.bake_tile` for the focused tile, after confirmation that names the member count |

### Selection

The focused rule is panel-local focus. The members of a baked tile become scene objects, which are selected through the
scene hierarchy, not here.

### States

| State | Text |
|---|---|
| No rules (Empty) | "No scatter rules. Use + rule." |
| No biome set | "This rule places nothing without a biome." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Partial | The rule table reads "Showing first 512 of N" when it has more rows than it shows |
| Stale | The rule table and the tile preview keep their last answers, with no text, until the answers for the new `AppState::epoch` arrive |
| Error | `<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Delete rule with no rule focused "Select a rule to delete"; Bake tile with no tile focused "Select a tile to bake"; Bake tile of a tile with no members "The tile has no members to bake" |

### Context menu

Edit rule; Duplicate; Delete; Bake tile; Clear overrides of the rule.

### Keyboard

Listbox model; Enter opens the rule's editor; Delete starts the rule deletion.

Keymap context: the chords of this panel (Enter and Delete) are default bindings of commands in the keymap context `Panel:ui:panel.scatter_rules`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

Each row name reads the rule, its biome, its density and its override count. Selecting a rule announces "<rule>, selected" once per change. The bake confirmation states the member count in text. Reduced motion: the preview redraws at once, with no easing.

### Native and browser

Identical.

### REQ-UI-840 — Whole-rule edits
- **Statement:** Each field edit of a rule sends one `cmd:scatter.rule_update` with the whole rule value.
- **Priority:** must

#### AC-UI-840.1 — Envelope per edit
- **Criterion:** Changing density twice sends two `cmd:scatter.rule_update` envelopes, each with the whole rule value, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [rule("pines")].
do := [change_density_twice("pines")].
expect := [envelopes_sent == 2, each_envelope == cmd:scatter.rule_update(whole_rule("pines")), differences == 0].
```

### REQ-UI-841 — Bake needs confirmation of the count
- **Statement:** Bake tile sends `cmd:scatter.bake_tile` only after a confirmation that states the member count of the tile; Cancel sends nothing.
- **Priority:** must

#### AC-UI-841.1 — Count in the confirmation
- **Criterion:** For a tile with 84 members, the confirmation reads "Bake 84 members into scene objects?"; Cancel sends zero envelopes and Confirm sends one `cmd:scatter.bake_tile`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tile_with_members(84), bake_confirmation()].
do := [click("Bake tile"), click("Cancel"), click("Bake tile"), click("Confirm")].
expect := [confirmation_text == "Bake 84 members into scene objects?", envelopes_after_cancel == 0, envelopes_after_confirm == 1, envelope == cmd:scatter.bake_tile(tile())].
```

### REQ-UI-1229 — Scatter rules states, sizes and keymap context
- **Statement:** The scatter rules panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and Enter and Delete are default bindings in `Panel:ui:panel.scatter_rules`.
- **Priority:** must

#### AC-UI-1229.1 — States, sizes and context
- **Criterion:** The group rectangle is 345, 816, 1230, 240 at 1920x1080, 345, 504, 676, 240 at 1366x768 and 269, 496, 526, 120 at 1024x640, at tolerance 0; with no rules the list shows "No scatter rules. Use + rule."; with no rule focused Delete sends zero envelopes and shows "Select a rule to delete"; Enter and Delete resolve in `Panel:ui:panel.scatter_rules`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_rules(0), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), read_state(), press("Delete"), read_keymap_context(["Enter", "Delete"])].
expect := [rect_1920 == (345, 816, 1230, 240), rect_1366 == (345, 504, 676, 240), rect_1024 == (269, 496, 526, 120), empty_text == "No scatter rules. Use + rule.", delete_disabled_text == "Select a rule to delete", envelopes_sent == 0, keymap_context == "Panel:ui:panel.scatter_rules"].
```

### TEST-UI-840 — Whole rule edit
- **Verifies:** AC-UI-840.1
- **Method:** ui-interaction

### TEST-UI-841 — Bake confirmation
- **Verifies:** AC-UI-841.1
- **Method:** ui-interaction

### TEST-UI-1229 — Scatter rules states, sizes and keymap context
- **Verifies:** AC-UI-1229.1
- **Method:** ui-interaction
