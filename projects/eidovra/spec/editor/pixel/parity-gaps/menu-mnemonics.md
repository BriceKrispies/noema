# Parity gaps: menu mnemonics

Owner: ASE (area ASE, parity gap files); the menu bar behaviour is rendered by UI (`frontend/application-shell/window-and-chrome.md` section 5). Identifiers: REQ-ASE-1060 and TEST-ASE-1060. Decision: ADR-1249.

Sources, read 2026-12-12. the pixel editor's menu strings (https://github.com/pixel-editor/pixel-editor, `data/strings/en.ini`) mark a mnemonic letter with `&` in every top-level menu title and in most items: File is `&File`, Edit `&Edit`, Sprite `&Sprite`, Layer `&Layer`, Frame `F&rame`, Select `Selec&t`, View `&View`, Help `&Help`, and items such as `&New...` and `&Open...`. The release notes of 1.2.40 (https://github.com/pixel-editor/pixel-editor/blob/main/docs/release-notes.md) add mnemonic keys without a modifier in alert dialogs, and 1.3.15 makes mnemonics consistent for plugin menus. The earlier Eidovra text ("Mnemonic letters are not provided in version 1") dropped this behaviour; ADR-1249 supersedes it.

## 1. The rule

- **Assignment.** Every top-level menu, every menu row and every button of an alert dialog has at most one mnemonic: a letter of its label. The letter is the pinned one of the table below when the label is listed, otherwise the first letter of the label (case-insensitive, letters only) that no earlier sibling of the same list has; a label with no free letter has none. Siblings are assigned in table order, so the assignment is a pure function of the labels (`menu.mnemonic_of`).
- **Pinned top-level letters** (the pixel editor's where the menu exists there): File F, Edit E, View V, Layer L, Select t, Sprite S, Help H; Eidovra's other menus: Image I, Generate G, Geometry m, 3D D, Rig R, Animation A, Physics P, Scene c, Tools o, Window W, Settings n. All 18 are distinct. Pinned rows: New N and Open O in File (the pixel editor's `&New...` and `&Open...`); every other row uses the derivation.
- **Display.** The mnemonic letter is underlined in the label while the menu bar is active (after `F10`, after Alt is pressed alone and released, or while a menu is open) and not otherwise.
- **Operation.** With the menu bar active or a menu open, a plain letter key whose letter is a mnemonic of the open list activates that row (opens a submenu or runs the command); in the bar it opens that top-level menu. On the native profiles `Alt+letter` also opens the top-level menu with that mnemonic, unless the keymap binds `Alt+letter` in a context that is active (the keymap wins; the shortcuts file lists these). On the browser profile Alt chords are left to the browser and mnemonics work only after `F10` or a click on the bar activates it. A letter that is a mnemonic of two rows cannot occur (siblings are distinct); a letter that is no mnemonic does nothing and the bar stays active.
- **Alert dialogs.** A plain letter key activates the button whose mnemonic it is, when no text field has focus (pixel editor 1.2.40). Dialog buttons follow the same derivation over the button labels in order.

```noema menu.mnemonic
def menu.mnemonic_of :: array(text) -> int -> option(text).
menu.mnemonic_of(Labels, I) :=
    menu.first_free(array.get(Labels, I), menu.letters_taken(array.slice(Labels, 0, I))).

def menu.letters_taken :: array(text) -> array(text).
menu.letters_taken(Labels) := array.filter_map(Labels, L => menu.mnemonic_of(Labels, array.index_of(Labels, L))).

def menu.first_free :: text -> array(text) -> option(text).
menu.first_free(Label, Taken) :=
    array.find(text.letters_lower(Label), C => \+ array.contains(Taken, C)).

def menu.activates :: array(text) -> text -> option(int).
menu.activates(Labels, Key) :=
    array.find_index(array.range(0, array.len(Labels)), I => menu.mnemonic_of(Labels, I) == Some(text.lower(Key))).
```

### REQ-ASE-1060 — Menu and dialog mnemonics

- **Statement:** Menus, menu rows and alert-dialog buttons have mnemonics by section 1: assigned by the pure rule, shown while the bar is active, and activated by the plain letter inside an open menu or alert dialog and by Alt+letter on the native profiles when the keymap does not bind that chord.
- **Priority:** must

#### AC-ASE-1060.1 — Assignment

- **Criterion:** For the 18 top-level menus and every row table of the menus, and 500 generated label lists, the assigned mnemonics are distinct within a list, each is a letter of its label, the pinned letters hold, and the assignment equals the reference derivation. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, label_list,
        holds(menu.assignment(L) == menu.reference_assignment(L))
        & holds(array.distinct(menu.assigned_letters(L)))).
evidence := sampled(gen.LabelList, 500).
```

#### AC-ASE-1060.2 — Operation

- **Criterion:** In the application on the native profile, `F10` then the letter `E` opens Edit, a plain letter inside the open Edit menu runs the row with that mnemonic, `Alt+F` opens File when the keymap binds no `Alt+F`, and does not when it does (the bound command runs); on the browser profile `Alt+F` is not handled and `F10` then `F` opens File; in an alert dialog the plain letter of a button activates it unless a text field has focus. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [profile("native"), profile("browser"), keymap_with_and_without("Alt+F")].
do := [key("F10"), key("E"), key("Alt+F"), alert_dialog_key_letters()].
expect := [edit_opens_on_F10_E == true, row_runs_on_plain_letter == true, alt_f_opens_file_when_unbound == true, alt_f_runs_bound_command_when_bound == true, browser_alt_f_unhandled == true, dialog_letter_activates_button == true, dialog_letter_with_text_focus_ignored == true].
```

### TEST-ASE-1060 — Verification of mnemonics

- **Verifies:** AC-ASE-1060.1, AC-ASE-1060.2
- **Method:** property test of the assignment against a reference; scripted interaction test on both profiles.
