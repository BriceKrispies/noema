# Variations

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-854 to REQ-UI-855 and REQ-UI-1205. Variation sets, their definition and their
evaluation are the generation area's (`cmd:variation.create`, `cmd:variation.update`, `cmd:variation.delete`,
`cmd:variation.generate`; `qry:variation.list`, `qry:variation.get`). The registry row `ui:panel.variations` is in
`application-shell/panel-registry.md` §1. The members of a set are shown in `variation-set.md`.

## Variations panel (`ui:panel.variations`)

Lists the variation sets of the active document, edits each set's definition (its generator, the parameters that vary, and
the ranges and count), and asks for members to be generated. The panel shows the sets and their definitions; generated members
go to `ui:panel.variation_set`.

### Layout (px)

```
+-- Variations ------------------------------------ [+ set] [del] --+ 24
| Set            Generator     Varies            Count   Members  | 20
| trunks         trunk         height, taper     6       6        | 20
| leaves         leaf          angle             12      0        | 20
+-----------------------------------------------------------------------+
| Definition: trunks   height 4..8   taper 0.3..0.5   count 6 [generate] | 24
+-----------------------------------------------------------------------+
```

### Window sizes

Workspace `ui:ws.asset_management` (`workspaces/asset-management.md` section 2): the right top group, tabs `properties` and `variations`. The panel body is the group rectangle below its 24-point tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 56, 340, 500 | Body 476 high. The layout above (header 20, two set rows of 20, definition row 24) fits with room for more set rows. |
| 1366 x 768 | 1026, 56, 340, 500 | As 1920 x 1080. |
| 1024 x 640 | 800, 56, 200, 560 | Docked, not a rail. Body 536 high. Columns keep their order; at 200 wide the Generator and Varies columns are clipped with an ellipsis and show their full text in the row tooltip (`common.md` section 9.2). |

### Data source

- `qry:variation.list` for the sets; `qry:variation.get` for the focused set's definition and member count.

### Controls

| Control | Command |
|---|---|
| `+ set` | `cmd:variation.create` |
| `del` | `cmd:variation.delete` after confirmation |
| Definition fields | `cmd:variation.update` with the whole definition |
| Generate | `cmd:variation.generate` for the focused set |

### Selection

The focused set is panel-local focus. The panel writes no selection.

### States

| State | Text |
|---|---|
| No sets | "No variation sets. Use + set." |
| Generator missing | "The set's generator no longer exists. Choose another in the definition." |
| Loading | "Loading..." in the set list area, shown after 150 ms (`common.md` §2, rule 1) |
| Error | `code — message` with a Retry button that re-issues the query (`common.md` §8) |
| Stale | Not applicable: the list is keyed by `AppState::epoch` and re-reads after each command (`common.md` §4.1), so no stale text is shown |
| Partial | "Showing first 512 of N" under the set list, when `qry:variation.list` returns more rows without a cursor (`common.md` §4.1) |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` §7).

| Control | Disabled when | Reason text |
|---|---|---|
| Definition fields | no set is focused | "Select a variation set first." |
| del | no set is focused | "Select a variation set to delete." |
| Generate | the set's generator no longer exists | "The set's generator no longer exists. Choose another in the definition." |

### Virtualization

The set list can exceed 200 rows. It renders only the rows in [scroll_row - 8, scroll_row + visible + 8), with `OVERSCAN_ROWS` 8 and `ROW_H` 20 (`common.md` §9.2). The list is capped at 65 536 rows (`common.md` §9.3); a query without a cursor shows its first 512 with the Partial notice above.

### Context menu

Edit definition; Generate; Open members (`ui:panel.variation_set`); Delete.

### Keyboard

Listbox model; Enter opens the focused set's definition; Delete starts the deletion after confirmation.

Keymap context: this panel binds no chord of its own. Enter and Delete are shared keys of `common.md` section 7, not default bindings of a command. Users may give chords to its commands with `cmd:prefs.keymap_bind`; the conflict domain is `Panel:ui:panel.variations`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

### Accessibility

Each row name reads the set, its generator, the parameters that vary and the member count.

Moving focus to a set announces its name and member count once; the focused set is panel-local focus and selects nothing. A missing generator is the text "Generator missing" in the definition, never a colour alone. Reduced motion: no easing; the definition changes at once.

### Native and browser

Identical.

### REQ-UI-854 — Whole definition per edit
- **Statement:** Each field edit of a set's definition sends one `cmd:variation.update` with the whole definition.
- **Priority:** must

#### AC-UI-854.1 — Envelope per edit
- **Criterion:** Changing the count from 6 to 8 sends one `cmd:variation.update` whose definition has count 8 and the other fields unchanged, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [variation_set("trunks", count(6))].
do := [set_count(8)].
expect := [envelopes_sent == 1, envelope == cmd:variation.update(definition(count(8), other_fields_unchanged())), differences == 0].
```

### REQ-UI-855 — Generate sends one command
- **Statement:** Generate sends exactly one `cmd:variation.generate` for the focused set and changes no definition.
- **Priority:** must

#### AC-UI-855.1 — One envelope
- **Criterion:** Generate on a set sends exactly one `cmd:variation.generate` envelope, and the set's definition is unchanged afterwards, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [variation_set("trunks")].
do := [click("generate")].
expect := [envelopes_sent == 1, envelope == cmd:variation.generate(focused_set()), definition_after == definition_before, differences == 0].
```

### REQ-UI-1205 — Variations states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle at each window size is the Window sizes table, and no browser-reserved chord is bound in its keymap context `Panel:ui:panel.variations`.
- **Priority:** must

#### AC-UI-1205.1 — States, sizes and context

- **Criterion:** The four states no_sets, generator_missing, loading and error render the exact texts of the States table (4 of 4 by string equality); the three disabled reasons of the Disabled controls table render as tooltip text (3 of 3); the group rectangles in `ui:ws.asset_management` at 1920x1080, 1366x768 and 1024x640 are 1580,56,340,500, 1026,56,340,500 and 800,56,200,560 at tolerance 0; of the seven chords Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L and Ctrl+Shift+N, 0 are bound in `Panel:ui:panel.variations`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.variations"), variation_set("trunks"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_sets", "generator_missing", "loading", "error"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Ctrl+W", "Ctrl+T", "Ctrl+N", "Ctrl+Tab", "F5", "Ctrl+L", "Ctrl+Shift+N"])].
expect := [state_texts == table_texts, disabled_reason_texts == 3, group_rects == [[1580, 56, 340, 500], [1026, 56, 340, 500], [800, 56, 200, 560]], keymap_context == "Panel:ui:panel.variations", reserved_chords_bound == 0].
```

### TEST-UI-854 — Whole definition
- **Verifies:** AC-UI-854.1
- **Method:** ui-interaction

### TEST-UI-855 — Generate
- **Verifies:** AC-UI-855.1
- **Method:** ui-interaction

### TEST-UI-1205 — Variations states, sizes and keymap context
- **Verifies:** AC-UI-1205.1
- **Method:** ui-interaction
