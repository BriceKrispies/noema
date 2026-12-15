# Hardware profile panel

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2113. The domain data and commands are EDIT's and RAS's (`raster/hardware-profiles.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Hardware profile (`ui:panel.hardware_profile`)

Chooses the retro hardware profile a sprite targets, shows its rules and the validation report, applies it (palette and canvas) and edits custom profiles. Validation reports violations with locations and never edits pixels; fixing is an explicit command.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.hardware_profile` | Hardware profile | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Hardware profile -------------------------------------------- [Validate] --+ 24
| Profile: [ NES v ]   [Apply...]  [New from...]                               | 24
| Rules: 56 colours master, 4 sub-palettes of 4, 16x16 sprites                  | 20
+-------------------------------------------------------------------------------+
| Report: 2 violations                                                          | 20
| CellTooManyColours   frame 1  (16, 0)   4 > 3                                  | 20
| ResolutionMismatch   canvas 260x240 vs 256x240                                 | 20
+-------------------------------------------------------------------------------+
| [Snap colours]                                                                | 28
+-------------------------------------------------------------------------------+
```

Rows are 20 or 24 px as drawn; the report list is virtualised above 200 rows. The profile drop-down lists the 11 built-in profiles then custom ones. The rules list for a custom profile is an editable table (rule kind, values) with `ROW_H` 20 px.

**Text table: ui:panel.hardware_profile.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Sprite)` | `"Open a sprite to validate it against a hardware profile."` | `-` | `REQ-UI-2113` |
| 2 | `no_profile(Sprite)` | `"No hardware profile. Choose one to validate against it."` | `-` | `REQ-UI-2113` |
| 3 | `loading(Report)` | `"Loading"` | `-` | `REQ-UI-2113` |
| 4 | `error(Report, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2113` |
| 5 | `no_colour_rule(Profile)` | `"This profile has no colour rule to snap to."` | `-` | `REQ-UI-2113` |
| 6 | `built_in_profile(Profile)` | `"Built-in profiles are not editable. Use New from."` | `-` | `REQ-UI-2113` |
| 7 | `no_location(Violation)` | `"This violation has no location to go to."` | `-` | `REQ-UI-2113` |
| 8 | `needs_indexed(Rule)` | `"Needs an indexed sprite"` | `-` | `REQ-UI-2113` |
| 9 | `clean(Report)` | `"No violations"` | `-` | `REQ-UI-2113` |
| 10 | `true` | `"{count} {count, plural, one {violation} other {violations}}"` | `count (en-1)` | `REQ-UI-2113` |

Six states: ready (rows 9 to 10), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 7), and the panel-specific states (row 8).

### Data source

- `qry:hw.profile_list` for the profiles; `qry:hw.profile_get` for the rules of the chosen one.
- `qry:hw.validate` for the report.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Profile drop-down + Apply | `cmd:hw.apply` `{ profile, set_palette, resize_canvas }` after the inline options | A sprite is active |
| Validate | Runs `qry:hw.validate`; sends no command | A profile is set |
| Snap colours | `cmd:hw.snap_colours` `{ entries }` | The profile has a colour rule |
| New from | `cmd:hw.profile_create` `{ name, from }` | Always |
| Custom rules table edits | `cmd:hw.profile_update` `{ profile, rules }` | The profile is custom |
| Delete profile | `cmd:hw.profile_delete` `{ profile, replace_with }` | The profile is custom |
| Violation row click | `cmd:viewport.pan` to the location | A location exists |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

Reads the active sprite and frames through `qry:selection.get`; the panel writes no selection.

### States

| State | Text |
|---|---|
| No profile | row 2 of the text table |
| Needs indexed | The affected rule rows show row 8 of the text table (`err:hw.needs_indexed` detail) |
| Built-in | Rule table read-only with the reason row 6 of the text table |
| Profile in use | Delete refused with `err:hw.profile_in_use` inline |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Go to location | `cmd:viewport.pan` | The row has a location |
| Copy report | Local action | Always |
| New from this profile | `cmd:hw.profile_create` | Always |

### Keyboard

Keymap context: `Panel:hardware_profile` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| F5 | Validate |
| Up, Down | Move between violations |
| Enter | Go to the location |

### Accessibility

The report is a `list` named "Hardware violations"; the count line is a live region announced after Validate; rule rows name their kind and values. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2113 — Validate is read-only; fixes are explicit
- **Statement:** Validate sends no command and changes no pixel; Apply and Snap colours each send one command with the values of the inline options.
- **Priority:** must

#### AC-UI-2113.1 — Validate and apply
- **Criterion:** Validating twice sends 0 commands and leaves the document hash unchanged; Apply with 'set palette' on and 'resize canvas' off sends one `cmd:hw.apply` with those two flags.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("indexed-nes-260x240"), panel("ui:panel.hardware_profile")].
do := [click("Validate"), click("Validate"), choose_profile("NES"), set_option("set palette", true), set_option("resize canvas", false), click("Apply")].
expect := [commands_sent == ["cmd:hw.apply"], set_palette == true, resize_canvas == false, document_hash_unchanged_by_validate == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.sprite.hardware_profile` | Hardware profile... | `cmd:panel.open { panel: hardware_profile }` | — | `sprite_active` | — | Opens the Hardware profile panel for the active sprite. |

## Tests

### TEST-UI-2113 — Validate is read-only; fixes are explicit
- **Verifies:** AC-UI-2113.1
- **Method:** ui-interaction

