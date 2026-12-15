# Keyboard shortcuts: requirements, tests and references (ASE part D)

Owner: ASE (part D). This file continues `shortcuts/index.md` (sections 1 to 5 there); the section numbers 6 to 9 are kept. The requirements REQ-ASE-700..708 and TEST-ASE-700..708 are defined here.

## 6. Requirements and acceptance criteria

### REQ-ASE-700 — Canonical chord form

- **Statement:** Every chord is stored and displayed in the canonical form of §1; parsing accepts any order and case.
- **Priority:** must

#### AC-ASE-700.1 — Canonical round trip

- **Criterion:** For 10,000 generated chords with modifiers in any order and any key of §1, parse then canonicalise then parse gives the same chord, and the canonical text orders modifiers `Mod`, `Shift`, `Alt`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, str,
        holds(case(chord.parse(T), [ Ok(C) => chord.parse(chord.canonical(C)) == Ok(C), Err(_) => false ]))
        & holds(case(chord.parse(T), [ Ok(C) => array.all(ase.pairs(chord.modifier_names(chord.canonical(C))), Q => chord.modifier_rank(fst(Q)) < chord.modifier_rank(snd(Q))), Err(_) => false ]))).
evidence := sampled(gen.ChordText, 10000).
```

#### AC-ASE-700.2 — Unsupported keys

- **Criterion:** For 500 keys outside §1, including `Space+Tab`, the bind request returns `err:keymap.unsupported_key`. Zero successes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_bind_case,
        holds(\+ keymap.key_supported(chord(K)))
        => holds(cmd:prefs.keymap_bind(command(K), args(K), chord(K), false, replace(K), profile(K), context(K), state(K)) == Err("keymap.unsupported_key"))).
evidence := sampled(gen.KeyOutsideSection1, 500).
```

#### AC-ASE-700.3 — The default table passes the key grammar

- **Criterion:** Loading the §5 default table through the §1 parser accepts every chord of every row (the keys include `Escape`, `Quote` and `Delete`) and refuses none with `err:keymap.unsupported_key`. Zero refused rows.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(keymap.default_rows(), R => case(chord.parse(chord_text(R)), [ Ok(_) => true, Err(_) => false ])))
    & holds(array.count(keymap.default_rows(), R => chord.parse(chord_text(R)) == Err("keymap.unsupported_key")) == 0).
evidence := [concrete, concrete].
```

### REQ-ASE-701 — Default table completeness

- **Statement:** The default table of §5 lists every command of `editor/pixel-editor/` and each of its chords, and no chord is assigned twice in one context.
- **Priority:** must

#### AC-ASE-701.1 — Set equality with the registry

- **Criterion:** The set of command identifiers in the §5 table equals the set of `cmd:` identifiers defined under `editor/pixel-editor/` plus the fifteen commands of other owners named in §5 (140 identifiers). Zero missing and zero extra. Checked by a traceability comparison against the command registry.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.sort(keymap.default_command_ids()) == array.sort(array.concat(registry.cmd_ids_under("editor/pixel-editor/"), keymap.other_owner_command_ids())))
    & holds(array.len(keymap.other_owner_command_ids()) == 15 and array.len(array.dedup(keymap.default_command_ids())) == 140).
evidence := [static("traceability comparison of the section 5 table against the command registry under editor/pixel-editor/"), static("count of the section 5 table rows")].
```

#### AC-ASE-701.2 — No duplicate chord

- **Criterion:** For each context, no chord occurs in two rows of §5 with different commands or arguments. The Hold rows of §3 are a separate context, so `Hold:Space` and the Timeline row `Space` do not collide. The six zoom rows `1` to `6` sit in the Canvas context, where no other row binds a bare digit. The `Delete` rows sit in the contexts `Timeline:cel`, `Timeline:frame`, `Timeline:layer`, `Timeline:slice` and `Canvas`, one command each, and `Shift+H` and `Shift+V` each occur once, bound to `cmd:transform.flip` with `axis` Horizontal and Vertical. Zero collisions and zero missing rows.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(ase.pairs(keymap.default_rows()),
              Q => ( context(fst(Q)) == context(snd(Q)) and chord_text(fst(Q)) == chord_text(snd(Q))
                     -> command(fst(Q)) == command(snd(Q)) and args(fst(Q)) == args(snd(Q))
                   ; true )))
    & holds(array.all(["1", "2", "3", "4", "5", "6"], D => array.count(keymap.default_rows(), R => context(R) == "Canvas" and chord_text(R) == D) == 1)
            and array.all(["Timeline:cel", "Timeline:frame", "Timeline:layer", "Timeline:slice", "Canvas"],
                          X => array.count(keymap.default_rows(), R => context(R) == X and chord_text(R) == "Delete") == 1)
            and array.count(keymap.default_rows(), R => chord_text(R) == "Shift+H" and command(R) == "cmd:transform.flip" and args(R) == [("axis", "Horizontal")]) == 1
            and array.count(keymap.default_rows(), R => chord_text(R) == "Shift+V" and command(R) == "cmd:transform.flip" and args(R) == [("axis", "Vertical")]) == 1).
evidence := [static("section 5 table, per-context chord collisions"), static("section 5 table, zoom, delete and flip rows")].
```

#### AC-ASE-701.3 — Hold rows match the navigation table

- **Criterion:** The three Hold rows of §5 and the tool rows of §5 equal the keys of `tools/navigation-picking.md` §5.2 and §6, with each `ToolId` variant present once (27 of 27 serial names, zero missing). Zero differences.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.sort(array.map(array.filter(keymap.default_rows(), R => hold(R) or keymap.is_tool_row(R)), chord_text)) == array.sort(nav.keys_5_2_and_6()))
    & all(T, tool_id, holds(array.count(array.filter(keymap.default_rows(), R => keymap.is_tool_row(R)), R => tool_of_row(R) == T) == 1)).
evidence := [static("section 5 Hold rows against tools/navigation-picking.md section 5.2 and 6"), exhaustive].
```

#### AC-ASE-701.4 — No gesture modifier outside §3

- **Criterion:** Every row of §5 whose chord contains `Alt` is either `Alt+N` (`cmd:frame.create`), `Alt+B` (`cmd:frame.create_empty`), `Mod+Alt+N` (`cmd:clipboard.new_sprite_from_selection`), key chords with no pointer press, or one of the Hold rows of §3; no row of §5 binds a key that §3.5 uses as a combine modifier of a pointer gesture (the chords `Shift` alone and secondary-button gestures are not rows). Zero exceptions across the table.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(array.filter(keymap.default_rows(), R => chord.has_modifier(chord_of(R), "Alt")),
              R => hold(R) or (chord_text(R) == "Alt+N" and command(R) == "cmd:frame.create")
                   or (chord_text(R) == "Alt+B" and command(R) == "cmd:frame.create_empty")
                   or (chord_text(R) == "Mod+Alt+N" and command(R) == "cmd:clipboard.new_sprite_from_selection")))
    & holds(array.all(keymap.default_rows(), R => \+ array.any(nav.combine_modifier_keys(), X => X == chord_text(R)))).
evidence := [static("section 5 rows whose chord contains Alt"), static("section 5 rows against the combine modifiers of section 3.5")].
```

### REQ-ASE-702 — Conflicts

- **Statement:** Binding a chord already used in the same context returns `err:prefs.chord_conflict` unless `replace` is set.
- **Priority:** must

#### AC-ASE-702.1 — Conflict outcome

- **Criterion:** For 500 generated bind requests over the default table, a request on a used chord returns `err:prefs.chord_conflict` and leaves the keymap unchanged; with `replace` true, the old binding is removed and the new one set. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_bind_case,
        holds(keymap.chord_in_use(ase.keymap_in(state(K), profile(K)), context(K), chord(K)))
        => ((holds(replace(K) == false)
             => holds(cmd:prefs.keymap_bind(command(K), args(K), chord(K), false, false, profile(K), context(K), state(K)) == Err("prefs.chord_conflict")))
            & (holds(replace(K))
               => holds(array.count(binds(ase.keymap_in(cmd.next(cmd:prefs.keymap_bind(command(K), args(K), chord(K), false, true, profile(K), context(K), state(K))), profile(K))), E => context(E) == context(K) and chord_of(E) == chord(K)) == 1
                        and array.any(binds(ase.keymap_in(cmd.next(cmd:prefs.keymap_bind(command(K), args(K), chord(K), false, true, profile(K), context(K), state(K))), profile(K))), E => context(E) == context(K) and chord_of(E) == chord(K) and command(E) == command(K)))))).
evidence := sampled(gen.BindRequest, 500).
```

#### AC-ASE-702.2 — Unbind scope

- **Criterion:** For 500 generated keymaps with one command bound in two contexts, an unbind request in one context removes that binding only; the binding in the other context remains. Zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_two_context_case,
        holds(array.count(binds(ase.keymap_in(cmd.next(cmd:prefs.keymap_bind(command(K), args(K), chord(K), true, false, profile(K), context1(K), state(K))), profile(K))), E => command(E) == command(K) and context(E) == context1(K)) == 0)
        & holds(array.count(binds(ase.keymap_in(cmd.next(cmd:prefs.keymap_bind(command(K), args(K), chord(K), true, false, profile(K), context1(K), state(K))), profile(K))), E => command(E) == command(K) and context(E) == context2(K))
                == array.count(binds(ase.keymap_in(state(K), profile(K))), E => command(E) == command(K) and context(E) == context2(K)))).
evidence := sampled(gen.KeymapTwoContexts, 500).
```

#### AC-ASE-702.3 — Fold keeps several chords of one command

- **Criterion:** Folding a default table plus user records in which one command is bound to two chords in one context keeps both chords; a later bind of a third chord of the same command keeps the first two; an unbind with `chord: Some` of one chord removes only that entry; an unbind with `chord: None` removes all entries of the command in that context and none in another context. Checked on 500 generated record sequences against a model of the §2.3 key (context, chord). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_record_sequence,
        holds(keymap.fold(keymap.default_table(), records(R)) == keymap.key_model(keymap.default_table(), records(R)))).
evidence := sampled(gen.KeymapRecordSequence, 500).
```

### REQ-ASE-703 — Reserved chords

- **Statement:** Chords in §4 are refused with `err:prefs.chord_reserved`, and default rows reserved on a platform are dropped with a report (§4.3).
- **Priority:** must

#### AC-ASE-703.1 — Reserved list

- **Criterion:** For every chord in §4, the bind request returns `err:prefs.chord_reserved`. Zero successes. On the web load, the default rows `Mod+T`, `Mod+J` and `Mod+Shift+I` are dropped and each drop is reported. Zero unreported drops.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, ase_bind_case,
        holds(cmd:prefs.keymap_bind(command(C), args(C), chord(C), false, false, profile(C), context(C), state(C)) == Err("prefs.chord_reserved")))
    & holds(array.sort(keymap.web_dropped_rows()) == array.sort(["Mod+T", "Mod+J", "Mod+Shift+I"])
            and array.sort(keymap.web_reported_drops()) == array.sort(keymap.web_dropped_rows())).
evidence := [exhaustive, concrete].
```

### REQ-ASE-704 — Unknown command

- **Statement:** Binding to a command that is not registered returns `err:prefs.unknown_command`.
- **Priority:** must

#### AC-ASE-704.1 — Unknown name

- **Criterion:** For 500 generated unregistered command names, the result is `err:prefs.unknown_command` in 500 of 500 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_bind_case,
        holds(\+ registry.has_command(command(K)))
        => holds(cmd:prefs.keymap_bind(command(K), args(K), chord(K), false, replace(K), profile(K), context(K), state(K)) == Err("prefs.unknown_command"))).
evidence := sampled(gen.UnregisteredCommandName, 500).
```

### REQ-ASE-705 — Resolution order

- **Statement:** Key events resolve in the order of §2.2; text fields consume keys first.
- **Priority:** must

#### AC-ASE-705.1 — Precedence

- **Criterion:** For 200 generated focus, modal and tool states with a key bound at several levels, the command run equals the first match of §2.2. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_focus_case,
        holds(app.key_command(state(K), chord(K)) == keymap.first_match(keymap.levels(state(K)), chord(K)))).
evidence := sampled(gen.FocusModalToolState, 200).
```

### REQ-ASE-706 — Hold bindings

- **Statement:** A hold binding (§3) is active only while its chord is held, and returns to the previous tool on release. While Move is active, Ctrl starts no switch (§3.3).
- **Priority:** must

#### AC-ASE-706.1 — Hold cycle

- **Criterion:** For 500 generated press and release sequences of `Hold:Mod`, the active tool is the move tool exactly while the key is held and the previous tool afterwards. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase.hold_sequence, all(I, int,
        holds(0 =< I and I =< array.len(events(K)))
        => (holds(ase.mod_held(K, I) == (ase.active_tool_after(K, I) == Move()))
            & (holds((\+ ase.mod_held(K, I)) and ase.pressed_before(K, I))
               => holds(ase.active_tool_after(K, I) == ase.tool_before_last_press(K, I)))))).
evidence := sampled(gen.HoldModSequence, 500).
```

#### AC-ASE-706.2 — Ctrl while Move is active

- **Criterion:** For 500 generated sequences in which Move is active and Ctrl is pressed and released, the tool history records no switch and no `cmd:tool.restore` is issued. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase.move_ctrl_sequence,
        holds(array.len(ase.tool_history_after(K)) == array.len(ase.tool_history_before(K)))
        & holds(array.count(ase.issued_commands(K), C => name(C) == "cmd:tool.restore") == 0)).
evidence := sampled(gen.MoveCtrlSequence, 500).
```

### REQ-ASE-707 — Fold, display and storage order

- **Statement:** The keyboard editor lists bound commands in canonical chord order, then unbound commands in name order. A stored keymap is written in the order of §2.3, and the same keymap has the same bytes on every platform.
- **Priority:** must

#### AC-ASE-707.1 — Display order

- **Criterion:** For 500 generated keymaps, the listed order equals that rule. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_keymap_case,
        holds(keymap.listing(K) == array.concat(keymap.bound_commands_by_chord(K), keymap.unbound_commands_by_name(K)))).
evidence := sampled(gen.Keymap, 500).
```

#### AC-ASE-707.2 — Byte-identical keymap on Windows and macOS

- **Criterion:** For 500 generated keymaps, the stored bytes produced with the platform `Mod` resolved as Ctrl and as Cmd are identical. The fold of §2.3 applied to the same records gives the same effective keymap on both. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_keymap_case,
        holds(keymap.stored_bytes(K, Ctrl()) == keymap.stored_bytes(K, Cmd()))
        & holds(keymap.fold(Ctrl(), keymap.default_table(), records(K)) == keymap.fold(Cmd(), keymap.default_table(), records(K)))).
evidence := sampled(gen.Keymap, 500).
```

### REQ-ASE-708 — Reset

- **Statement:** `cmd:prefs.reset` with scope `keymap` restores the default table of §5 exactly.
- **Priority:** must

#### AC-ASE-708.1 — Reset equality

- **Criterion:** For 200 generated keymaps, after reset the keymap equals the default table of §5. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_keymap_case,
        holds(ase.keymap_in(cmd.after(state(K), PrefsReset(Keymap())), profile(K)) == keymap.default_table())).
evidence := sampled(gen.KeymapReset, 200).
```

## 7. Tests

### TEST-ASE-700 — Verification of AC-ASE-700.1, AC-ASE-700.2 and AC-ASE-700.3
- **Verifies:** AC-ASE-700.1, AC-ASE-700.2, AC-ASE-700.3
- **Method:** property test on chord parsing; unit test on unsupported keys; unit test that loads the default table through the parser.

### TEST-ASE-701 — Verification of AC-ASE-701.1, AC-ASE-701.2, AC-ASE-701.3, AC-ASE-701.4
- **Verifies:** AC-ASE-701.1, AC-ASE-701.2, AC-ASE-701.3, AC-ASE-701.4
- **Method:** registry-generated table comparison; static check of contexts and chords.

### TEST-ASE-702 — Verification of AC-ASE-702.1, AC-ASE-702.2 and AC-ASE-702.3
- **Verifies:** AC-ASE-702.1, AC-ASE-702.2, AC-ASE-702.3
- **Method:** unit tests with generated requests.

### TEST-ASE-703 — Verification of AC-ASE-703.1
- **Verifies:** AC-ASE-703.1
- **Method:** unit test over the reserved list and the web load.

### TEST-ASE-704 — Verification of AC-ASE-704.1
- **Verifies:** AC-ASE-704.1
- **Method:** unit test with generated names.

### TEST-ASE-705 — Verification of AC-ASE-705.1
- **Verifies:** AC-ASE-705.1
- **Method:** property test on resolution.

### TEST-ASE-706 — Verification of AC-ASE-706.1 and AC-ASE-706.2
- **Verifies:** AC-ASE-706.1, AC-ASE-706.2
- **Method:** property test on press and release sequences.

### TEST-ASE-707 — Verification of AC-ASE-707.1 and AC-ASE-707.2
- **Verifies:** AC-ASE-707.1, AC-ASE-707.2
- **Method:** property test on ordering; unit test comparing stored bytes for both values of `Mod`.

### TEST-ASE-708 — Verification of AC-ASE-708.1
- **Verifies:** AC-ASE-708.1
- **Method:** property test on reset.

## 8. Platform and interaction notes

- Mod resolves per platform (§1). The keyboard editor shows the platform name for Mod.
- Keymap changes persist as preferences (`parity/part-d-preferences.md`).

## 9. References

- S-KEYS: pixel editor keyboard shortcuts, https://www.pixel-editor.org/docs/keyboard-shortcuts/ (fetched 2026-12-07)
- S-DRAW: pixel editor drawing page, https://www.pixel-editor.org/docs/drawing/ (fetched 2026-12-07; tool keys)
- ADR-1237 (scripting is a binding over the commands), ADR-0455 (Pencil B), ADR-0462 (cel move), ADR-0482 (keyboard rows without an official default are Eidovra decisions), ADR-0497 (default keymap)
- `tools/navigation-picking.md` §5 (modifier meanings), §6 (tool keys); `tools/stroke-model.md` §2 (`ToolId`)
- `editor/pixel-editor/selection/state.md` (`MaskCombine`, the combine modifiers of §3.5)

## Generated cases of the criteria

The `formal` blocks of the criteria of this file quantify over generated cases. Each case below is the record that its generator produces; its fields are read by the accessors of the blocks (`state(K)`, `document(K)`, `sprite(K)`).

### type:AseBindCase

- **Owner:** ASE

```rust
/// A state, a profile, a context and the arguments of a bind command.
pub struct AseBindCase {
    pub state: AppState,   // the state the command is applied to
    pub command: CommandRef,
    pub args: KeymapArgs,
    pub chord: Chord,
    pub replace: bool,
    pub profile: KeymapProfile,
    pub context: KeymapContext,
}
```

### type:AseTwoContextCase

- **Owner:** ASE

```rust
/// A bind case with a second context.
pub struct AseTwoContextCase {
    pub state: AppState,   // the state the command is applied to
    pub command: CommandRef,
    pub args: KeymapArgs,
    pub chord: Chord,
    pub profile: KeymapProfile,
    pub context1: KeymapContext,
    pub context2: KeymapContext,
}
```

### type:AseFocusCase

- **Owner:** ASE

```rust
/// A state with a focus and a chord pressed in it.
pub struct AseFocusCase {
    pub state: AppState,   // the state the command is applied to
    pub chord: Chord,
}
```

### type:AseKeymapCase

- **Owner:** ASE

```rust
/// A state, a profile and the stored records of a keymap.
pub struct AseKeymapCase {
    pub state: AppState,   // the state the command is applied to
    pub profile: KeymapProfile,
    pub records: Vec<AseKeymapRecord>,
}
```

### type:AseRecordSequence

- **Owner:** ASE

```rust
/// The stored records of a keymap, in the order written.
pub struct AseRecordSequence {
    pub records: Vec<AseKeymapRecord>,
}
```

### type:AseKeymapRecord

- **Owner:** ASE

```rust
/// One stored record of a keymap (§2.3): a bind or an unbind.
pub enum AseKeymapRecord {
    Bind(KeymapEntry),
    Unbind(KeymapUnbind),
}
```
