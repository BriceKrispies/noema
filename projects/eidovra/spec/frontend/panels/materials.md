# Materials

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-380 to REQ-UI-384 and REQ-UI-1204. Materials are ART's
(`ART Material`, `material.*` commands in `rendering/art-direction/`); this panel edits them.

## ui:panel.materials — Materials

Lists the project's materials (shared library), edits a material's surface values (ramp reference, dither
pattern, outline policy, pattern list), and assigns materials to node surface parts. A pattern is a
procedural texture from ART's pattern library (ADR-0284), sampled in surface metric.

### Layout (px)

```
+-- Materials (project library: 5) -------------------------------------- [+] [dup] [del] --+ 24
| list (left, 160 px)            | Material "bark"                                          |
| * bark        ramp: forest_3   | Ramp        [ forest_3 v ]                              | 24
|   leaf        ramp: forest_5   | Dither      [ bayer_4 v ] strength [ 0.25 ]             | 24
|   fur_fox     ramp: fox_4      | Outline     [ dark, 1 px v ]                            | 24
|   stone       ramp: grey_4     | Patterns (2)                                            | 20
|                                |   1  bark_grain   cells 0.3   phase 0.0    [edit]       | 20
|                                |   2  knot_rings   cells 0.6   phase 0.5    [edit]       | 20
|                                |   [+ pattern]                                           | 24
| Assigned to: 14 parts          | Preview 64 × 64  (canonical render, cached)             | 96
+--------------------------------+---------------------------------------------------------+
```

- Left list 160 px wide (`ROW_H` rows); right column flexible. Preview 64 × 64 px, the same canonical render as
  the asset thumbnail (not a GPU preview).

### Window sizes

Workspace `ui:ws.material_lighting` (`workspaces/material-lighting.md` section 2): the left top group, tabs `gen_material_channels` and `materials`. The panel body is the group rectangle below its 24-point tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920 x 1080 | 40, 56, 300, 460 | Body 436 high. The list is 160 wide and the editor column takes the other 140. The 64 x 64 preview fits. |
| 1366 x 768 | 40, 56, 300, 460 | As 1920 x 1080. |
| 1024 x 640 | 64, 56, 200, 560 | Docked. Body 536 high. The 160-wide list leaves 40 points for the editor, too narrow for a field. The editor then opens as the panel body when a library row is activated (Enter), and Escape returns to the list. |

### Data source

- `qry:material.list` (library), `qry:material.get` (one material), `qry:material.sample_pattern` (preview
  of one pattern), `qry:artdir.effective` for the ramps and dither names available.
- `qry:palette.usage` is not used here.

### Controls

| Control | Command |
|---|---|
| `+` | `cmd:material.create` |
| `dup` | `cmd:material.create` with the current values (copy) |
| `del` | `cmd:material.remove` after the dry run lists the parts it is assigned to |
| Ramp, dither, strength, outline fields | `cmd:material.update` with the changed field |
| Pattern add | `cmd:material.pattern_create` |
| Pattern edit | `cmd:material.pattern_update` `{ id: Id<Pattern>, spec: PatternSpec }`, sent by the pattern editor below |
| Pattern remove | `cmd:material.pattern_remove` |
| Assign to part (drag library row onto a part row in the properties or hierarchy) | `cmd:material.assign` |

Strength range [0, 1] with two decimals; out of range shows `err:panel.invalid_number`.

### Selection

The library list selects materials as `SelectionTarget::Material(Id<Material>)` items of `selection.items`; the
single-material editor shows the primary item. Assignment targets come from the selected node's parts (`selection.items`, kind `Node`).

#### Pattern editor (DEF-UI-R1-351)

[edit] on a pattern row opens an inline editor under the row. It edits one `PatternSpec` (ART `materials-patterns.md`):

| Field | Control and range |
|---|---|
| `name` | text, non-empty, at most 64 bytes |
| `seed_key` | text, the stream key of the pattern's seed (ART) |
| `polarity` | drop-down `Light` or `Dark` |
| `kind` | drop-down of the `PatternKind` variants; the editor shows the field group of the chosen variant only: Stripes (`axis` U or V; `period_m` > 0; `duty` in (0, 1)), Spots (`cell_m` > 0; `radius_min_m` > 0 and ≤ `radius_max_m`; `probability` in [0, 1]), Scales (`row_height_m` > 0, `cell_width_m` > 0, `edge_m` ≥ 0), Bark (`streak_period_m` > 0, `threshold` in [0, 1]) |

Commit rule: Enter or focus loss on any field sends one `cmd:material.pattern_update` with the whole `spec` built from
the editor's values (draft values are kept until commit, `common.md` §4.3). A value outside its range shows
`err:panel.invalid_number` and sends nothing. Escape restores the stored spec and sends nothing. The undo granularity is
one entry per commit.

The preview is `qry:material.sample_pattern` with `origin = [0, 0]`, `step = [1/64, 1/64]` m, `width = 64`, `height = 64`;
the result is drawn as a 64 × 64 grid of cells, one per sample, in DS neutral tones for deltas of 0 and the polarity
colour for ±1.

### States

| State | Text |
|---|---|
| No materials | "The library has no materials. Use + to create one." |
| No material selected | "Select a material." |
| Preview pending | Preview shows the checker placeholder at 150 ms delay, then the render |
| Loading | "Loading..." in the library list and the editor, shown after 150 ms (`common.md` section 2, rule 1) |
| Error | `code — message` with Retry |
| Stale | Not applicable: the library and the preview are keyed by `AppState::epoch` and re-read after each command (`common.md` section 4.1), so no stale text is shown |
| Partial | "Showing first 512 of N" under the library list, when `qry:material.list` returns more rows without a cursor (`common.md` section 4.1) |

### Disabled controls

Each disabled control shows its reason as visible text beside it and as its tooltip. Focus never lands on a disabled control (`common.md` section 7).

| Control | Disabled when | Reason text |
|---|---|---|
| dup | no material is selected | "Select a material to duplicate." |
| del | no material is selected | "Select a material to delete." |
| Pattern add, edit, remove | no material is selected | "Select a material first." |
| Assign to selected parts | no node with parts is selected | "Select a node with parts to assign to." |

### Virtualization

The library can exceed 200 rows. The list renders only the rows in [scroll_row - 8, scroll_row + visible + 8), with `OVERSCAN_ROWS` 8 and `ROW_H` 20 (`common.md` section 9.2). The library holds at most 65 536 rows (`common.md` section 9.3); a query without a cursor shows its first 512 with the Partial notice above. The pattern rows of one material are rendered in full; the spec sets no per-material pattern limit, so none is virtualized.

### Context menu

Duplicate; Delete (dry-run listing parts); Assign to selected parts; Reset preview.

### Keyboard

List: tree-less listbox model (Up and Down). Fields: Tab order of the table.

Keymap context: this panel binds no chord of its own. Its keys are the shared keys of `common.md` section 7 and the Up and Down list keys; none is a default binding of a command. Users may give chords to its commands with `cmd:prefs.keymap_bind`; the conflict domain is `Panel:ui:panel.materials`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

### Accessibility

The library is a `listbox`; each entry's name includes its ramp and assigned count.

Selecting a material announces its name, ramp and assigned count once. "Preview pending" is announced once when the preview starts; the finished preview is not announced. The pattern preview's accessible name is "Pattern preview, 64 by 64 cells", and each cell's delta is its text value as well as its tone, so the polarity colour is never the only cue. Reduced motion: the checker placeholder does not animate; it appears at the 150 ms point and is replaced at once.

### Native and browser

Identical.

### REQ-UI-380 — Library list
- **Statement:** The library list shows every material of `qry:material.list` sorted by name, with its ramp name and the count of assigned parts.
- **Priority:** must

#### AC-UI-380.1 — Sort and counts
- **Criterion:** For 5 materials, the list is sorted by name with zero differences, and each count equals the number of parts that `qry:material.get` reports.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(list_names(library_fixture(5)) == array.sort(list_names(library_fixture(5)))
              and list_counts(library_fixture(5)) == array.map(list_names(library_fixture(5)), N => array.len(material.parts_reported(N)))).
evidence := concrete.
```

### REQ-UI-381 — Field commands
- **Statement:** Each material field commits through one `cmd:material.update` with the changed field only.
- **Priority:** must

#### AC-UI-381.1 — Field-only payload
- **Criterion:** Changing dither strength sends one envelope naming only the dither strength.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.materials"), material("bark")].
do := [change_dither_strength("bark")].
expect := [envelopes_sent == 1, envelope_fields == ["dither_strength"]].
```

### REQ-UI-382 — Strength range
- **Statement:** Dither strength accepts [0, 1] and rejects other values without an envelope.
- **Priority:** must

#### AC-UI-382.1 — Range
- **Criterion:** 1.01 and −0.01 send zero envelopes; 0 and 1 are accepted.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [material("bark")].
do := [enter_dither_strength(1.01), enter_dither_strength(-0.01), enter_dither_strength(0.0), enter_dither_strength(1.0)].
expect := [envelopes_after(1.01) == 0, envelopes_after(-0.01) == 0, accepted(0.0) == true, accepted(1.0) == true].
```

### REQ-UI-383 — Delete with assignments
- **Statement:** Delete sends a dry run first and sends `cmd:material.remove` only after the user confirms the list of assigned parts.
- **Priority:** must

#### AC-UI-383.1 — Dry run first
- **Criterion:** Each delete sends one dry-run envelope before any real envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [materials_with_assignments()].
do := [delete_each_material()].
expect := [dry_run_envelopes_before_each_real == 1, first_envelope_per_delete == cmd:material.remove(DryRun())].
```

### REQ-UI-384 — Preview is canonical
- **Statement:** The preview is the canonical render of the material on its reference sphere, never a GPU preview.
- **Priority:** must

#### AC-UI-384.1 — Canonical source
- **Criterion:** The preview's pixel hash equals the canonical render hash in `qry:render.cache_status` for the same request, with zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [material("bark"), reference_sphere(), request("material_preview")].
do := [render_preview()].
golden := qry:render.cache_status(request("material_preview")).
tolerance := exact.
expect := [preview_pixel_hash == canonical_render_hash].
```

### REQ-UI-1204 — Materials states, sizes and keymap context

- **Statement:** The panel shows the exact texts of its States table and of its Disabled controls table, its group rectangle at each window size is the Window sizes table, and no browser-reserved chord is bound in its keymap context `Panel:ui:panel.materials`.
- **Priority:** must

#### AC-UI-1204.1 — States, sizes and context

- **Criterion:** The four states no_materials, no_material_selected, loading and error render the exact texts of the States table (4 of 4 by string equality); the four disabled reasons of the Disabled controls table render as tooltip text (4 of 4); the group rectangles in `ui:ws.material_lighting` at 1920x1080, 1366x768 and 1024x640 are 40,56,300,460, 40,56,300,460 and 64,56,200,560 at tolerance 0; of the seven chords Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L and Ctrl+Shift+N, 0 are bound in `Panel:ui:panel.materials`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.materials"), material("bark"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_materials", "no_material_selected", "loading", "error"]), render_disabled_reasons(), read_group_rects(), read_keymap_context(["Ctrl+W", "Ctrl+T", "Ctrl+N", "Ctrl+Tab", "F5", "Ctrl+L", "Ctrl+Shift+N"])].
expect := [state_texts == table_texts, disabled_reason_texts == 4, group_rects == [[40, 56, 300, 460], [40, 56, 300, 460], [64, 56, 200, 560]], keymap_context == "Panel:ui:panel.materials", reserved_chords_bound == 0].
```

### TEST-UI-380 — Library
- **Verifies:** AC-UI-380.1
- **Method:** unit

### TEST-UI-381 — Field payloads
- **Verifies:** AC-UI-381.1
- **Method:** ui-interaction

### TEST-UI-382 — Strength range
- **Verifies:** AC-UI-382.1
- **Method:** ui-interaction

### TEST-UI-383 — Delete dry run
- **Verifies:** AC-UI-383.1
- **Method:** ui-interaction

### TEST-UI-384 — Canonical preview
- **Verifies:** AC-UI-384.1
- **Method:** golden-image

### TEST-UI-1204 — Materials states, sizes and keymap context
- **Verifies:** AC-UI-1204.1
- **Method:** ui-interaction
