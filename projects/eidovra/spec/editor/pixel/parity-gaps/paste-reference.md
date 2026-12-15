# Parity gaps: floating paste with a live preview, paste as reference layer, new reference layer from an image

Owner: ASE (area ASE, parity gap files). Identifiers: REQ-ASE-900 to REQ-ASE-903 and TEST-ASE-900 to TEST-ASE-902. Decisions: ADR-1205 (supersedes ADR-0477), ADR-1206.
The commands of §2 are in the `clipboard` namespace and the command of §4 is in the `layer` namespace (contracts §9.1), both owned by ASE. The clipboard, the paste rules and the cel types are
in `selection/clipboard.md`, `structure/layers.md` and `structure/cels.md`; this file adds to them and does not restate them.

Sources, fetched 2026-12-12. https://www.pixel-editor.org/docs/edit-menu/ lists Paste (Ctrl+V; the clipboard may hold a layer, a cel or part of a sprite) and Paste Special with three entries: Paste as New Sprite, Paste as New Layer and
Paste as New Reference Layer. https://www.pixel-editor.org/docs/reference-layer/ states that a reference layer is created either from a file (Layer > New > New Reference Layer from File) or from the clipboard (Edit > Paste Special >
Paste as New Reference Layer), that it shows a reference image at a higher resolution than the canvas, and that it cannot be drawn on or edited. Neither page, nor https://www.pixel-editor.org/docs/transformations/, describes how a pasted
selection floats before it is committed, how it is committed or cancelled, or which frames show a reference image. Those points are Eidovra decisions (ADR-1205, ADR-1206) and are stated as such below.
The pixel editor Select menu (https://www.pixel-editor.org/api/command/ModifySelection: modifiers border, expand and contract) has no Feather entry; see §6.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-ASE-900 | A floating paste session: begin, move, commit, cancel |
| Requirement | REQ-ASE-901 | The session is exclusive, its preview equals its commit, and commit is one undoable entry |
| Requirement | REQ-ASE-902 | Paste as a new reference layer |
| Requirement | REQ-ASE-903 | New reference layer from an image |
| Command | cmd:clipboard.paste_begin | Lift the clipboard into a floating paste session |
| Command | cmd:clipboard.paste_move | Move the floating content |
| Command | cmd:clipboard.paste_commit | Write the floating content into the target cel |
| Command | cmd:clipboard.paste_cancel | Drop the floating content |
| Command | cmd:clipboard.paste_as_reference_layer | Paste the clipboard as a new reference layer |
| Command | cmd:layer.create_reference | Create a reference layer from a decoded image |
| Query | qry:clipboard.paste_preview | Bounds and pixel count that the commit would write |
| Type | type:PasteSession | The floating content and its position |
| Type | type:PasteSessionInfo | Result of `paste_begin` and `paste_move` |
| Type | type:PastePreview | Result of `qry:clipboard.paste_preview` |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.paste_offset_max` | `65536` | pixels | `REQ-ASE-900` |
| `limit.reference_image_bytes_max` | `3145728` | bytes | `REQ-ASE-903` |

## 2. Floating paste (supersedes the atomic-only rule of ADR-0477 item 1)

### 2.1 Types

### type:PasteSession

- **Owner:** ASE

The one floating paste of the application. It is a field of `SessionState` (ARCH, `paste_session: Option<PasteSession>`), is never part of a document, and is not persisted: it is lost when the application closes, like the clipboard
(REQ-ASE-225). ARCH owns `SessionState`; this file defines the type it holds.

```rust
pub struct PasteSession {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub target: CelTarget,                 // the cel that the commit writes (`clipboard.md` §4.1 step 1)
    pub content: ClipboardContent,         // the clipboard value taken at begin, already converted to the sprite's mode (`clipboard.md` §4.1 step 3)
    pub offset: (i32, i32),                // the top-left of the floating content in canvas coordinates
}
```

Later changes to the clipboard do not change `content`: the session holds its own copy, so a copy or a cut made while a session is open (which the gating of §2.3 refuses for the document, and which another document may do)
never alters the floating pixels.

### type:PasteSessionInfo

- **Owner:** ASE

```rust
pub struct PasteSessionInfo {
    pub offset: (i32, i32),
    pub size: (u32, u32),                  // width and height of `content`
    pub visible_pixels: u64,               // non-transparent content pixels that lie inside the canvas at `offset`
}
```

### type:PastePreview

- **Owner:** ASE

```rust
pub struct PastePreview {
    pub dest_bounds: Option<RasterRect>,   // the paste rectangle clipped to the canvas; None when no pixel is inside the canvas
    pub changed_pixels: u64,               // pixels of the target cel whose stored value would change at commit
}
```

### 2.2 Behaviour

A session is the Eidovra form of what the pixel editor pages do not describe (§intro): the pasted pixels float above the target cel, the user places them, and one action writes them. The state machine has two states and four commands.

| State | `paste_begin` | `paste_move` | `paste_commit` | `paste_cancel` |
|---|---|---|---|---|
| no session | creates the session, state becomes floating | `err:clipboard.no_paste_session` | `err:clipboard.no_paste_session` | `err:clipboard.no_paste_session` |
| floating | `err:clipboard.paste_session_active` | sets `offset`, stays floating | writes the pixels, one history entry, state becomes no session | state becomes no session, document unchanged |

`paste_begin` validates exactly what `cmd:clipboard.paste` validates before it writes (`clipboard.md` §4.1 steps 1 to 3: target, content, position, conversion), and then writes nothing: the document is not changed and no history entry is made.
`paste_move` sets the absolute offset; the offset is not clipped to the canvas, so the user may drag the content partly or wholly outside the canvas and back. `paste_commit` performs `clipboard.md` §4.1 steps 2a to 6 with the session's `content`
at the session's `offset`, as one history entry. `cmd:clipboard.paste` stays as the one-shot form: it is equal to `paste_begin` followed at once by `paste_commit` (AC-ASE-901.2).

The user surfaces: Edit > Paste (Ctrl+V) calls `paste_begin`; dragging the floating content or the arrow keys call `paste_move`; Enter or a click outside the content calls `paste_commit`; Escape calls `paste_cancel`. Every other document-changing
action first commits the session (the boundary sends `paste_commit` before it sends that action), because the core refuses it while the session is open (§2.3).

### 2.3 Exclusivity (REQ-ASE-901)

While a session is open, every command that takes the session's `document` and changes it, and `cmd:history.undo` and `cmd:history.redo` on it, is refused with `err:clipboard.paste_session_active` and changes nothing. The commands of this
section, every query, every view or selection-display command, and every command on another document are not refused. Closing the session's document discards the session (`cmd:document.close` clears `paste_session`). Reason: a session is a
lifted value, not part of the history; letting the document change underneath it would make the commit depend on a state the user did not see in the preview.

### 2.4 Commands

```rust
pub enum PasteSessionCommand {
    Begin { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, position: Option<(i32, i32)> },
    Move { position: (i32, i32) },
    Commit,
    Cancel,
}
```

**Decision predicates of §2.4.** `clipboard.paste_session_open(State)` holds when `SessionState.paste_session` is `Some`. `clipboard.offset_abs_max(Position)` is the largest absolute value of a coordinate of `Position`. `clipboard.session_rect_outside_canvas(State)` holds when the session rectangle `(offset, content size)` has no pixel inside the canvas of the session's sprite. The target, locked, paintable, derived, empty,
offset and conversion predicates of `paste_begin` are those of `cmd:clipboard.paste` (`clipboard.md` §6).

#### cmd:clipboard.paste_begin — Lift the clipboard into a floating paste session

- **Satisfies:** REQ-ASE-900, REQ-ASE-901
- **Gating:** REQ-ASE-213, REQ-ASE-220, REQ-ASE-222, REQ-ASE-900, REQ-ASE-901
- **Effects:** none
- **Limits:** limit.paste_offset_max
- **Payload:** `PasteBegin { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, position: Option<(i32, i32)> }`. `position` is as in `cmd:clipboard.paste`: when omitted the offset is the clipboard `origin`, else `(0, 0)`.
- **Result:** `PasteSessionInfo` (`ClipboardReceipt::Session`).
- **Errors:** err:clipboard.paste_session_active, err:clipboard.empty, err:clipboard.target_not_found, err:clipboard.layer_locked, err:clipboard.layer_not_paintable, err:clipboard.derived_layer, err:clipboard.offset_out_of_range, err:clipboard.conversion_failed
- **Undo:** Not undoable: it changes session state only and makes no history entry.
- **Surfaces:** Edit > Paste (Ctrl+V) in the editor; MCP tool `clipboard_paste_begin`; CLI `eidovra clipboard paste-begin`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `clipboard.paste_session_open(State)` | `err:clipboard.paste_session_active` | `REQ-ASE-901` |
| 2 | `\+ target.exists(State, Document, Sprite, Target)` | `err:clipboard.target_not_found` | `REQ-ASE-900` |
| 3 | `target.layer_locked(State, Document, Target)` | `err:clipboard.layer_locked` | `REQ-ASE-900` |
| 4 | `target.layer_not_paintable(State, Document, Target)` | `err:clipboard.layer_not_paintable` | `REQ-ASE-900` |
| 5 | `target.layer_derived_bound(State, Document, Target)` | `err:clipboard.derived_layer` | `REQ-ASE-213` |
| 6 | `clipboard.is_empty(State)` | `err:clipboard.empty` | `REQ-ASE-900` |
| 7 | `clipboard.offset_abs_max(Position) > limit.paste_offset_max or paste.rect_outside_canvas(State, Document, Sprite, Position)` | `err:clipboard.offset_out_of_range` | `REQ-ASE-900` |
| 8 | `ras.convert_fails(State, Document, Sprite)` | `err:clipboard.conversion_failed` | `REQ-ASE-900`, `ADR-0478` |
| 9 | `true` | `ok(clipboard.session_begun_state(State, Document, Sprite, Target, Position), Session(clipboard.session_info(State, Document, Sprite, Target, Position)), [])` | `REQ-ASE-900` |

The rows follow the order of `cmd:clipboard.paste` (target, content, offset, conversion) after the session check, which comes first because it does not depend on the payload.

#### cmd:clipboard.paste_move — Move the floating content

- **Satisfies:** REQ-ASE-900
- **Gating:** REQ-ASE-900
- **Effects:** none
- **Limits:** limit.paste_offset_max
- **Payload:** `PasteMove { position: (i32, i32) }`. `position` is the new absolute offset, each coordinate in `-65536..=65536`.
- **Result:** `PasteSessionInfo` (`ClipboardReceipt::Session`).
- **Errors:** err:clipboard.no_paste_session, err:clipboard.offset_out_of_range
- **Undo:** Not undoable (session state).
- **Surfaces:** drag of the floating content and the arrow keys while a session is open; MCP tool `clipboard_paste_move`; CLI `eidovra clipboard paste-move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ clipboard.paste_session_open(State)` | `err:clipboard.no_paste_session` | `REQ-ASE-900` |
| 2 | `clipboard.offset_abs_max(Position) > limit.paste_offset_max` | `err:clipboard.offset_out_of_range` | `REQ-ASE-900` |
| 3 | `true` | `ok(clipboard.session_moved_state(State, Position), Session(clipboard.session_info_at(State, Position)), [])` | `REQ-ASE-900` |

A move to a position where no pixel is inside the canvas is accepted; the commit refuses it (§2.2).

#### cmd:clipboard.paste_commit — Write the floating content into the target cel

- **Satisfies:** REQ-ASE-900, REQ-ASE-901
- **Gating:** REQ-ASE-900, REQ-ASE-901
- **Effects:** none
- **Limits:** none
- **Payload:** none beyond the command envelope (the session names everything).
- **Result:** `DrawReceipt` (`ClipboardReceipt::Draw`).
- **Errors:** err:clipboard.no_paste_session, err:clipboard.offset_out_of_range
- **Undo:** Undoable, one history entry named `Paste`; undo restores the cel's pre-paste tiles, as for `cmd:clipboard.paste` (AC-ASE-222.2). The session is cleared by the commit and is not restored by undo.
- **Surfaces:** Enter or a click outside the floating content; MCP tool `clipboard_paste_commit`; CLI `eidovra clipboard paste-commit`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ clipboard.paste_session_open(State)` | `err:clipboard.no_paste_session` | `REQ-ASE-900` |
| 2 | `clipboard.session_rect_outside_canvas(State)` | `err:clipboard.offset_out_of_range` | `REQ-ASE-900` |
| 3 | `true` | `ok(clipboard.session_committed_state(State), Draw(clipboard.session_commit_receipt(State)), [])` | `REQ-ASE-900`, `REQ-ASE-901` |

The target cannot have become locked, derived or missing since `paste_begin`, because the gating of §2.3 refuses every command that could have changed it. On a refused commit the session stays open and the document is unchanged.

#### cmd:clipboard.paste_cancel — Drop the floating content

- **Satisfies:** REQ-ASE-900
- **Gating:** REQ-ASE-900
- **Effects:** none
- **Limits:** none
- **Payload:** none beyond the command envelope.
- **Result:** `ClipboardInfo` (`ClipboardReceipt::Info`) of the unchanged clipboard.
- **Errors:** err:clipboard.no_paste_session
- **Undo:** Not undoable (session state); the document and the history are not touched.
- **Surfaces:** Escape while a session is open; MCP tool `clipboard_paste_cancel`; CLI `eidovra clipboard paste-cancel`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ clipboard.paste_session_open(State)` | `err:clipboard.no_paste_session` | `REQ-ASE-900` |
| 2 | `true` | `ok(clipboard.session_cancelled_state(State), Info(clipboard.info_of(State)), [])` | `REQ-ASE-900` |

#### qry:clipboard.paste_preview — Bounds and pixel count that the commit would write

- **Satisfies:** REQ-ASE-901
- **Gating:** REQ-ASE-901
- **Limits:** none
- **Parameters:** none. The query envelope carries the actor (ARCH R2.2).
- **Result:** `PastePreview`.
- **Errors:** err:clipboard.no_paste_session
- **Surfaces:** the viewport draws the floating content from the session's `content` at `offset`, composited by RAS `composite_buffer` as `clipboard.md` §4.1 step 4 states; MCP tool `clipboard_paste_preview`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ clipboard.paste_session_open(State)` | `err:clipboard.no_paste_session` | `REQ-ASE-901` |
| 2 | `true` | `ok(clipboard.session_preview(State))` | `REQ-ASE-901` |

The query joins `type:ClipboardQuery` (`clipboard.md` §6): its variant `PastePreview` has no field.

## 3. Requirements and criteria for the session

### REQ-ASE-900 — A floating paste session: begin, move, commit, cancel

- **Statement:** The four commands of §2.4 implement the state machine of §2.2: begin validates like paste and writes nothing, move sets an absolute offset, commit writes the pixels of `clipboard.md` §4.1 steps 2a to 6 at the offset as one history entry, and cancel drops the session without touching the document.
- **Priority:** must

#### AC-ASE-900.1 — Begin and move change no document

- **Criterion:** For 500 generated clipboards, sprites and move sequences of 1 to 8 moves, after `paste_begin` and each `paste_move` the document equals its value before `paste_begin` (by `PartialEq`), the history length is unchanged, and the session offset equals the last position sent. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_paste_session_case,
        holds(ase.document_of(ase.after_moves(K)) == ase.document_of(ase.before(K))
              and history.length(ase.after_moves(K), document(K)) == history.length(ase.before(K), document(K))
              and clipboard.session_offset(ase.after_moves(K)) == last_position(K))).
evidence := sampled(gen.PasteSessionMoves, 500).
```

#### AC-ASE-900.2 — Commit equals the one-shot paste

- **Criterion:** For 1,000 generated clipboards, target cels and positions, `paste_begin` with `position` None, then `paste_move` to a position `p`, then `paste_commit`, produces a document equal by `PartialEq` to `cmd:clipboard.paste` with `position` Some(`p`) on the same state, and one history entry. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_paste_session_case,
        holds(ase.document_of(ase.after_commit(K))
              == ase.document_of(cmd.next(cmd:clipboard.paste(document(K), sprite(K), target(K), Some(final_position(K)), ase.before(K)))))
        & holds(history.length(ase.after_commit(K), document(K)) == history.length(ase.before(K), document(K)) + 1)).
evidence := sampled(gen.PasteSessionCommit, 1000).
```

#### AC-ASE-900.3 — Cancel restores the document and clears the session

- **Criterion:** For 500 generated sessions, `paste_cancel` leaves the document equal by `PartialEq` to its value before `paste_begin`, leaves the history length unchanged, and a second `paste_cancel` returns `err:clipboard.no_paste_session`. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_paste_session_case,
        holds(ase.document_of(ase.after_cancel(K)) == ase.document_of(ase.before(K))
              and history.length(ase.after_cancel(K), document(K)) == history.length(ase.before(K), document(K))
              and cmd.apply(ase.after_cancel(K), cmd:clipboard.paste_cancel()) == Err("clipboard.no_paste_session"))).
evidence := sampled(gen.PasteSessionMoves, 500).
```

#### AC-ASE-900.4 — State machine refusals

- **Criterion:** A table of the eight off-diagonal cells of the table of §2.2 (begin while floating, and move, commit and cancel with no session) and of the refusals of the decision tables (offset outside `-65536..=65536`, no pixel inside the canvas at commit, locked, not paintable, derived, empty clipboard, missing target) returns the stated code and leaves the state equal by `PartialEq`. 100 of 100 runs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, ase.paste_session_refusal_row,
        holds(cmd.apply(state(R), command(R)) == Err(code(R))
              and ase.after(R) == ase.before(R))).
evidence := exhaustive.
```

### REQ-ASE-901 — The session is exclusive, its preview equals its commit, and commit is one undoable entry

- **Statement:** While a session is open every document-changing command, undo and redo on its document is refused with `err:clipboard.paste_session_active`; `qry:clipboard.paste_preview` reports exactly the bounds and changed pixel count that the commit produces; the commit is undone and redone as one entry.
- **Priority:** must

#### AC-ASE-901.1 — Exclusivity

- **Criterion:** For 500 generated open sessions and 500 generated document-changing commands and undo or redo on the session's document, the result is `err:clipboard.paste_session_active` and the state is unchanged; for 200 generated commands on another document, and for every query, the result equals the result without a session. Zero exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_session_gate_case,
        holds(ase.targets_session_document(K) and ase.changes_document(command(K)))
        => holds(cmd.apply(state(K), command(K)) == Err("clipboard.paste_session_active")
                 and cmd.after(state(K), command(K)) == state(K)))
    & all(K, ase_session_gate_case,
        holds(\+ (ase.targets_session_document(K) and ase.changes_document(command(K))))
        => holds(cmd.apply(state(K), command(K)) == cmd.apply(ase.without_session(state(K)), command(K)))).
evidence := [sampled(gen.SessionGateOwn, 500), sampled(gen.SessionGateOther, 200)].
```

#### AC-ASE-901.2 — Preview equals commit

- **Criterion:** For 1,000 generated sessions, `qry:clipboard.paste_preview` returns `dest_bounds` equal to the bounds of the cel region that `paste_commit` changes (None when none) and `changed_pixels` equal to the `changed_pixels` of the commit's receipt. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_paste_session_case,
        holds(dest_bounds(qry:clipboard.paste_preview(ase.after_moves(K))) == ase.commit_bounds(K)
              and changed_pixels(qry:clipboard.paste_preview(ase.after_moves(K))) == changed_pixels(ase.commit_receipt(K)))).
evidence := sampled(gen.PasteSessionCommit, 1000).
```

#### AC-ASE-901.3 — Undo and redo of a commit

- **Criterion:** For 300 generated sessions, one `cmd:history.undo` after the commit restores a sprite equal by `PartialEq` to the sprite before `paste_begin`, one redo restores the sprite after the commit, no session is open after either, and the history grows by exactly one entry. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(300, paste_sessions(cmd("cmd:clipboard.paste_begin")))].
do := [cmd("cmd:clipboard.paste_begin"), cmd("cmd:clipboard.paste_move"), cmd("cmd:clipboard.paste_commit"), cmd("cmd:history.undo"), cmd("cmd:history.redo")].
expect := [sprite_after_undo == sprite_before_begin, sprite_after_redo == sprite_after_commit, session_open_after_undo == false, session_open_after_redo == false, history_length_after_commit - history_length_before_begin == 1].
```

#### AC-ASE-901.4 — Closing the document discards the session

- **Criterion:** In 100 of 100 runs, `cmd:document.close` on the session's document leaves `paste_session` None, and closing another document leaves the session unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-documents-one-paste-session", Scene())].
do := [cmd("cmd:document.close"), cmd("qry:clipboard.paste_preview")].
expect := [session_open_after_closing_other_document == true, session_open_after_closing_session_document == false, preview_result == Err("clipboard.no_paste_session")].
```

## 4. Paste as a reference layer and new reference layer from an image

Both commands create an image layer with the `reference` flag (`structure/types.md` §5, ADR-0461) and one cel that shows the image. the pixel editor's reference layer page says that the image may be larger than the canvas and cannot be edited; it does not say
in which frames the image shows. **Eidovra decision (ADR-1206):** the layer shows the image in every frame. The layer is created with `prefer_linked_cels` true, and its cels are one image cel at the first frame and, at every other frame
of the sprite, a cel linked to it (`structure/cels.md` §5), so the pixels are stored once and a later `cmd:frame.create` extends the reference by `cels.md` §4.1. The cel keeps `position` as given, opacity 255 and z-index 0. The image is stored at its
own pixel size, which may exceed the canvas (the cel-size limit of `structure/cels.md` §11 applies, not the canvas); nothing of it is clipped to the canvas (a reference is not paintable, so INV-ASE-202 does not apply to it).

The reference image is stored in the sprite's colour mode: a clipboard or decoded image is converted as `clipboard.md` §4.1 step 3 states (RAS `convert_buffer`, default options). A reference layer is not part of an export flatten
(ADR-0461) whatever its mode.

### 4.1 cmd:clipboard.paste_as_reference_layer

#### cmd:clipboard.paste_as_reference_layer — Paste the clipboard as a new reference layer

- **Satisfies:** REQ-ASE-902
- **Gating:** REQ-ASE-902, REQ-ASE-424, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.layer_count_max, limit.paste_offset_max
- **Payload:** `PasteReference { document: Id<Document>, sprite: Id<Sprite>, position: Option<(i32, i32)> }`. `position` is the cel position; when omitted it is the clipboard `origin` when `Some`, else `(0, 0)` (the rule of `clipboard.md` §4.1 step 2); unlike a paste into a cel, no position is refused for lying outside the canvas.
- **Result:** `LayerReceipt` (`structure/layers.md` §2: `layer`, `parent`, `index_in_parent`), as `ClipboardReceipt::Layer`.
- **Errors:** err:clipboard.empty, err:clipboard.target_not_found, err:clipboard.conversion_failed, err:clipboard.offset_out_of_range, err:clipboard.paste_session_active, err:layer.limit_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one history entry; undo removes the layer and every cel it created. Redo recreates them with the same ids.
- **Surfaces:** Edit > Paste Special > Paste as New Reference Layer (the menu row is requested from the UI owner), no default chord; MCP tool `clipboard_paste_as_reference_layer`; CLI `eidovra clipboard paste-reference`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `clipboard.paste_session_open(State)` | `err:clipboard.paste_session_active` | `REQ-ASE-901` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:clipboard.target_not_found` | `REQ-ASE-902` |
| 3 | `clipboard.is_empty(State)` | `err:clipboard.empty` | `REQ-ASE-902` |
| 4 | `clipboard.offset_abs_max(Position) > limit.paste_offset_max` | `err:clipboard.offset_out_of_range` | `REQ-ASE-902` |
| 5 | `ras.convert_fails(State, Document, Sprite)` | `err:clipboard.conversion_failed` | `REQ-ASE-902`, `ADR-0478` |
| 6 | `layer.total(State, Document, Sprite) >= limit.layer_count_max` | `err:layer.limit_exceeded` | `REQ-ASE-411` |
| 7 | `id.exhausted(State, Replica, 1 + layer.reference_cel_count(State, Document, Sprite))` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 8 | `true` | `ok(clipboard.reference_pasted_state(State, Replica, Document, Sprite, Position), Layer(clipboard.reference_receipt(State, Replica, Document, Sprite, Position)), [])` | `REQ-ASE-902` |

The layer is placed at the top of the root list, named `Reference`, visible, unlocked, `reference` true, opacity 255, blend `Normal`. `layer.reference_cel_count` is the frame count of the sprite, the number of cels the command creates.

### 4.2 cmd:layer.create_reference

#### cmd:layer.create_reference — Create a reference layer from a decoded image

- **Satisfies:** REQ-ASE-903
- **Gating:** REQ-ASE-903, REQ-ASE-410, REQ-ASE-424, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.layer_count_max, limit.reference_image_bytes_max
- **Payload:** `LayerCreateReference { document: Id<Document>, sprite: Id<Sprite>, name: LayerName, placement: LayerPlacement, position: (i32, i32), width: u32, height: u32, rgba: Vec<u8> }`. `rgba` is straight-alpha RGBA8, row-major, top row first, `4 · width · height` bytes at most `limit.reference_image_bytes_max` (the command-envelope bound of `clipboard.md` §5.2, ADR-0487). The boundary reads the file through the platform file effect and decodes it; the core never receives a path and never reads a file. The limit is a rule decided by the owner on 2026-12-12: an image whose RGBA size exceeds the limit is refused whole (no blob route, no streaming route and no downscale step exists), and `err:layer.reference_image_too_large` (§4 refusal row 9).
- **Result:** `LayerReceipt`.
- **Errors:** err:sprite.not_found, err:document.not_found, err:layer.invalid_name, err:layer.not_group, err:layer.invalid_placement, err:layer.limit_exceeded, err:layer.invalid_reference_image, err:layer.reference_image_too_large, err:clipboard.conversion_failed, err:clipboard.paste_session_active, err:validate.id_exhausted
- **Undo:** Undoable as one history entry; undo removes the layer and its cels.
- **Surfaces:** Layer > New > New Reference Layer from File (pixel-editor.org/docs/reference-layer/; the menu row is requested from the UI owner), no default chord; MCP tool `layer_create_reference`; CLI `eidovra layer create-reference`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-903` |
| 3 | `clipboard.paste_session_open(State)` | `err:clipboard.paste_session_active` | `REQ-ASE-901` |
| 4 | `layer.name_invalid(Name)` | `err:layer.invalid_name` | `REQ-ASE-415` |
| 5 | `layer.placement_group_not_group(State, Document, Sprite, Placement)` | `err:layer.not_group` | `REQ-ASE-410` |
| 6 | `layer.placement_invalid(State, Document, Sprite, Placement)` | `err:layer.invalid_placement` | `REQ-ASE-410` |
| 7 | `layer.total(State, Document, Sprite) >= limit.layer_count_max` | `err:layer.limit_exceeded` | `REQ-ASE-411` |
| 8 | `Width < 1 or Height < 1 or array.len(Rgba) \== 4 * Width * Height` | `err:layer.invalid_reference_image` | `REQ-ASE-903` |
| 9 | `4 * Width * Height > limit.reference_image_bytes_max` | `err:layer.reference_image_too_large` | `REQ-ASE-903` |
| 10 | `ras.convert_fails(State, Document, Sprite)` | `err:clipboard.conversion_failed` | `REQ-ASE-903`, `ADR-0478` |
| 11 | `id.exhausted(State, Replica, 1 + layer.reference_cel_count(State, Document, Sprite))` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 12 | `true` | `ok(layer.reference_created_state(State, Replica, Document, Sprite, Name, Placement, Position, Width, Height, Rgba), layer.created_receipt(State, Replica, Document, Sprite, Placement), [])` | `REQ-ASE-903` |

The checks of rows 1, 2, 4 to 7 and 11 are those of `cmd:layer.create` (`structure/layers.md` §2), and the layer created is the result of `cmd:layer.create` with `kind` `Image`, `flags.reference` true, `flags.prefer_linked_cels` true, opacity 255 and blend `Normal`,
followed by the creation of the cels described above in the same transition. An image whose bytes are all alpha 0 is accepted: the reference is then invisible, like any empty layer.

### REQ-ASE-902 — Paste as a new reference layer

- **Statement:** `cmd:clipboard.paste_as_reference_layer` creates one reference image layer holding the clipboard, converted to the sprite's mode, as an image cel at every frame (the first independent, the others linked to it), changes no existing layer or cel, and is one history entry.
- **Priority:** must

#### AC-ASE-902.1 — Layer and cels

- **Criterion:** For 500 generated clipboards and sprites of 1 to 12 frames in the three colour modes, the command creates exactly one layer with the reference flag true, `prefer_linked_cels` true, opacity 255 and blend Normal, and exactly one cel per frame on it, whose pixels equal RAS `convert_buffer` of the clipboard to the sprite's mode at the cel position; the cel of frame 0 is independent and every other cel is linked to it; every other layer and cel is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_paste_reference_case,
        holds(ase.new_layers(ase.before(K), ase.after(K)) == [layer(receipt(K))]
              and reference(flags(ase.layer_of(ase.after(K), layer(receipt(K))))) == true
              and array.all(frame_order(ase.before(K)),
                    F => image.cel_image(ase.cel_at(ase.after(K), layer(receipt(K)), F))
                         == ras.convert_buffer_to_mode(clipboard.content_pixels(ase.before(K)), sprite_mode(ase.before(K))))
              and array.all(ase.other_layers(ase.before(K), layer(receipt(K))),
                    L => ase.cels_of_layer(ase.after(K), L) == ase.cels_of_layer(ase.before(K), L)))).
evidence := sampled(gen.PasteReferenceCase, 500).
```

#### AC-ASE-902.2 — Not a paste into a cel

- **Criterion:** In 300 of 300 generated cases the command succeeds with a position that has no pixel inside the canvas, never returns `err:clipboard.offset_out_of_range` for such a position, and a later `cmd:clipboard.paste` targeting the new layer returns `err:clipboard.layer_not_paintable`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, ase_paste_reference_case,
        holds(result.is_ok(cmd.apply(state(K), command(K)))
              and cmd.apply(cmd.after(state(K), command(K)), cmd:clipboard.paste(document(K), sprite(K), ase.reference_target(K), None()))
                  == Err("clipboard.layer_not_paintable"))).
evidence := sampled(gen.PasteReferenceOutside, 300).
```

#### AC-ASE-902.3 — Export excludes it, undo removes it

- **Criterion:** For 200 generated sprites, the export flatten after the command equals the export flatten before it on every frame (zero tolerance, ADR-0461); one `cmd:history.undo` restores a sprite equal by `PartialEq` to the sprite before the command and the history grows by one entry.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, paste_reference_sprites(cmd("cmd:clipboard.paste_as_reference_layer")))].
do := [cmd("cmd:clipboard.paste_as_reference_layer"), cmd("cmd:history.undo")].
expect := [export_flatten_after_paste == export_flatten_before_paste, sprite_after_undo == sprite_before_paste, history_length_after_paste - history_length_before_paste == 1].
```

### REQ-ASE-903 — New reference layer from an image

- **Statement:** `cmd:layer.create_reference` creates a reference image layer from a decoded RGBA image of at most 3,145,728 bytes as `cmd:clipboard.paste_as_reference_layer` does for the clipboard, refuses malformed or oversized images without any change, and is one history entry.
- **Priority:** must

#### AC-ASE-903.1 — Layer and cels from an image

- **Criterion:** For 500 generated images of 1 to 786,432 pixels (including images larger than the canvas) and sprites of 1 to 12 frames in the three colour modes, the command creates the layer and the per-frame cels of §4 with pixels equal to RAS `convert_buffer` of the image to the sprite's mode, and the cel keeps the full image size when it exceeds the canvas. Zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_reference_image_case,
        holds(array.all(frame_order(ase.before(K)),
                F => image.cel_image(ase.cel_at(ase.after(K), layer(receipt(K)), F))
                     == ras.convert_buffer_to_mode(ase.decoded_image(K), sprite_mode(ase.before(K))))
              and reference(flags(ase.layer_of(ase.after(K), layer(receipt(K))))) == true
              and image.cel_size(ase.cel_at(ase.after(K), layer(receipt(K)), 0)) == (width(command(K)), height(command(K))))).
evidence := sampled(gen.ReferenceImageCase, 500).
```

#### AC-ASE-903.2 — Refusals

- **Criterion:** A table of one row per refusal code of §4.2 (byte count not `4 * width * height`, width or height 0, bytes above 3,145,728, invalid name, group placement that is not a group, layer limit, open session) returns the stated code and leaves the state equal by `PartialEq`. 100 of 100 runs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, ase.reference_refusal_row,
        holds(cmd.apply(state(R), command(R)) == Err(code(R))
              and ase.after(R) == ase.before(R))).
evidence := exhaustive.
```

#### AC-ASE-903.3 — A later frame extends the reference

- **Criterion:** For 200 generated sprites with a reference layer made by this command, `cmd:frame.create` at the end creates at the new frame a cel linked to the holder with the pixels of the holder (`structure/cels.md` §4.1), so the reference shows in the new frame; zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, sprites_with_reference_layer(cmd("cmd:layer.create_reference")))].
do := [cmd("cmd:frame.create")].
expect := [new_frame_cel_linked_to_holder == true, new_frame_cel_pixels == holder_pixels].
```

## 5. Tests

### TEST-ASE-900 — Verification of the session

- **Verifies:** AC-ASE-900.1, AC-ASE-900.2, AC-ASE-900.3, AC-ASE-900.4
- **Method:** property tests of begin, move and commit against `cmd:clipboard.paste` as the reference; table unit test of the refusals with a state-equality check after each refused command.

### TEST-ASE-901 — Verification of exclusivity, preview and undo

- **Verifies:** AC-ASE-901.1, AC-ASE-901.2, AC-ASE-901.3, AC-ASE-901.4
- **Method:** property tests over generated commands for the gate and the preview, a replay test of undo and redo, an integration test of document close.

### TEST-ASE-902 — Verification of the reference layers

- **Verifies:** AC-ASE-902.1, AC-ASE-902.2, AC-ASE-902.3, AC-ASE-903.1, AC-ASE-903.2, AC-ASE-903.3
- **Method:** property tests of the layer and the cels against RAS `convert_buffer`, a table unit test of the refusals, a replay test of undo and export, an integration test of frame creation.

## 6. Feather is not an pixel editor feature (audit row M103)

The audit row M103 listed Feather as an unverified item. The pixel editor documentation of selection modification names three modifiers only: `border`, `expand` and `contract` (https://www.pixel-editor.org/api/command/ModifySelection, parameters `modifier`, `quantity`
and `brush`, fetched 2026-12-12), and the Selecting page (https://www.pixel-editor.org/docs/selecting/) and the release notes (https://www.pixel-editor.org/release-notes/) do not mention feathering. A feather needs partial coverage, which an pixel editor selection
mask (one bit per pixel) cannot hold. Eidovra therefore specifies no Feather command; `cmd:mask.modify` (Border, Expand, Contract) is the full set.

## 7. Errors, and changes to other tables

| Code | Meaning | Returned by |
|---|---|---|
| `err:clipboard.paste_session_active` | A floating paste session is open: `paste_begin` was sent again, or a document-changing command, undo or redo reached the session's document (§2.3), or a reference-layer command was sent while a session is open. | `clipboard.paste_begin`, `clipboard.paste_as_reference_layer`, `layer.create_reference`, every document-changing command on the session's document, `history.undo`, `history.redo` |
| `err:clipboard.no_paste_session` | No floating paste session is open. | `clipboard.paste_move`, `clipboard.paste_commit`, `clipboard.paste_cancel`, `qry:clipboard.paste_preview` |
| `err:layer.invalid_reference_image` | A reference image has width or height 0, or `rgba` does not hold `4 · width · height` bytes. | `layer.create_reference` |
| `err:layer.reference_image_too_large` | A reference image has `4 · width · height` above 3,145,728 bytes. | `layer.create_reference` |

The code rows of `selection/errors.md` §2 gain the two `clipboard` codes above and list `paste_begin`, `paste_move`, `paste_commit`, `paste_cancel` and `paste_as_reference_layer` where they say which commands return the existing `clipboard` codes. The `layer`
codes are added to `structure/errors.md` by the owner of that file. `ClipboardReceipt` (`clipboard.md` §2) gains the variants `Session(PasteSessionInfo)` and `Layer(LayerReceipt)`. `SessionState` (ARCH) gains `paste_session: Option<PasteSession>`.
The lock table of `structure/layers.md` §4.1 is not changed: neither command edits an existing layer. The menu rows (Paste Special > Paste as New Reference Layer, Layer > New > New Reference Layer from File) and the shortcut rows of `shortcuts/index.md` §5 (unbound; the
session keys Enter and Escape are not keymap rows because they act only while a session is open and are handled by the viewport) are requested from the UI and ASE shortcut owners.
