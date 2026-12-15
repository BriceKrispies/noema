# Ledger WG-6857: tooltips, the F1 explainer and the help table

Decisions are in `spec/decisions/ADR-1553.md`; the behaviour is `spec/frontend/design-system/chrome.md` section 3; the text is `spec/frontend/application-shell/help.md`; the Noema side is `docs/design/std-ui-tooltips.md` of the Noema repository (branch `wg-6857`).

## Overlaps with concurrent work

- ADR number: 1552 is used by two other branches (WG-6849 fix, WG-6856); this branch uses 1553. Renumber on merge if either of them lands as something else.
- The four menu files and `view-models.md` take 317 new constructor arguments (`help.tip(K), help.text(K)`); any other branch that adds a node constructor or a menu row must pass the two arguments. `help_table.py --check` and `specval` fail when a row is missing.
- `types.md` (`Preferences` gains a last field and every setter passes it), `commands-queries.md` (`UiCommand::Explain`, `UiQuery::HelpText`, `ui.preference_set`, `ui.group_reset`), `focus-and-keyboard.md` (`KeymapContext::Tooltip`), `shortcuts/index.md` and `cross-workspace-ui.md` (F1): the wg-6849-review branch edits the same files.
- The tool strip (WG-6856): the tips of the 23 tool buttons are keyed `100 + slot` in `help.md` section 5; a slot change there needs the same change in that table.

## Still needs text

`help-menus.md` lists the menu entries with no description row. `help.md` section 7 lists the other classes: the menu bar titles, the option chips, the dialog controls, the property rows, and the reserved `Hint` keys for rulers, guides, panel headers and slice and tile edges (the view draws none of them yet). The tool tips show the default chord; a rebound key is not shown until the table reads the keymap.

## Defects found and their root fixes

- `chrome.md` had lost its `## 3.` heading (the tooltip table sat inside section 2.1), so no requirement could point at section 3. Fixed: the section is restored and rewritten.
- The old rule "a disabled control shows a tooltip only when a reason exists" left most controls with no name for a person or an agent. Fixed in the rule: every element shows a tip, the reason when there is one, else the label.
- `F1` was bound in `Global` to the palette's Help and settings chip and the owner asked for it as the explain key. Fixed in the keymap design, not by a special case: a context `Tooltip` that exists only while a target exists, looked up before `Global`; rebindable to any function key.
- `std-ui-types.txt` is a copy of Noema's `std.ui` declarations; a Noema type change makes `translate commit` refuse until it is regenerated (`translate.py std-ui`). Regenerated here. It stays a copy; the lasting fix is to read the types from the Noema build the translator runs with.
- `AudioSession` and `AudioSyncMode` were named by `state-model.md` and `markers-audio.md` and never declared, so `app_state` could not be translated. Declared in `markers-audio.md`. The same is true of the types listed below, and of many more in the expansion (WG-6849): the master specification is not translatable end to end, so no application can be emitted from it. This is a spec design flaw for the owner of that work: every `pub struct` or `pub enum` named by `AppState` needs its own `### type:` heading. The first ones: `OutfitPreview`, `AuthoringSession`, `PaintAdvance`, `PersistenceSession`, `SkinLocks`, `SpriteSize`, `Timelapse`, `Vector`.
- Because of the previous item the running application was emitted from the same change applied to the commit the tool strip work (WG-6851) was emitted from (`04591d8`), in the worktree `wg-6857-verify`, branch `wg-6857-verify`. No emitted file was edited anywhere.
