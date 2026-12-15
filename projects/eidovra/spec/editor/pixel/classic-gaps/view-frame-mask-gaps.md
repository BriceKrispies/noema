# Parity gaps: frame navigation by tag, Duplicate View, Full Screen Preview, selection files and the script debugger

Owner: PXL (area PXL, parity gap files); the menu rows and the window behaviour are rendered by UI. Identifiers: REQ-PXL-1071 to REQ-PXL-1075 and TEST-PXL-1071 to TEST-PXL-1075. Decision: ADR-1251.
These behaviours were found by comparing the pixel editor menu definitions and commands with the spec (WG-6836 sweep); none had a spec row.

Sources, read 2026-12-12 from https://github.com/pixel-editor/pixel-editor: `data/gui.xml` (the menus and default chords), `data/strings/en.ini`, `src/app/commands/cmd_goto_frame.cpp`, `cmd_duplicate_view.cpp`, `cmd_fullscreen_preview.cpp`, `cmd_load_mask.cpp`, `cmd_save_mask.cpp`, `src/app/util/msk_file.cpp`, `src/app/util/pic_file.cpp`, and the Debugger strings of `en.ini`. The official pages do not describe them; the behaviour is read from the source and described here in other words.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-1071 | Go to first and last frame in the tag, next and previous frame with the same tag, Go to Frame |
| Requirement | REQ-PXL-1072 | Duplicate View |
| Requirement | REQ-PXL-1073 | Full Screen Preview |
| Requirement | REQ-PXL-1074 | Load the selection from a file and save it to a file (`.msk`) |
| Requirement | REQ-PXL-1075 | The script debugger window |
| Command | cmd:mask.load_file | Replace the selection from the bytes of an `.msk` file |
| Query | qry:mask.encode_file | The bytes of the `.msk` file of the selection |
| Error | err:mask.file_invalid, err:mask.file_empty_selection | table of section 7 |
| Type | type:FrameGo, type:DebuggerState | sections 2 and 6 |

## 2. Frame navigation (REQ-PXL-1071)

the pixel editor's Frame menu has "Jump to First Frame in Tag" and "Jump to Last Frame in Tag", the keys `,` and `.` go to the previous and next frame with the same tag, and `Alt+G` opens "Go to Frame". `,` and `.` do not collide with the clip step keys of the Animation menu: those apply with a clip selected, these with a sprite timeline focused. No new command is needed: each is a pure choice of a frame followed by `cmd:frame.seek` (REQ-PXL-533).

### type:FrameGo

- **Owner:** PXL

```rust
pub enum FrameGo {
    FirstInTag,
    LastInTag,
    PreviousSameTag,
    NextSameTag,
    ToNumber { text: String },    // the entry of the Go to Frame window
}
```

The **tag of a frame** is the innermost tag that contains it (the tag provider of the timeline: with nested tags the innermost wins; with equal extents the later one). With no tag the span is the whole sprite, `0..=last`.

```noema frame.go
def frame.go_target :: sprite -> int -> frame_go -> int.
frame.go_target(Sprite, Cur, Go) :=
    First is frame.span_first(Sprite, Cur),
    Last is frame.span_last(Sprite, Cur),
    case(Go, [ FirstInTag() => First,
               LastInTag() => Last,
               PreviousSameTag() => ( Cur > First -> Cur - 1 ; Last ),
               NextSameTag() => ( Cur < Last -> Cur + 1 ; First ),
               ToNumber(Text) => frame.go_from_text(Sprite, Cur, Text) ]).

def frame.go_from_text :: sprite -> int -> text -> int.
frame.go_from_text(Sprite, Cur, Text) :=
    ( text.is_decimal(Text) -> int.clamp(text.to_int(Text) - frame.first_number(Sprite), 0, frame.last_index(Sprite))
    ; ( frame.tag_by_words(Sprite, Text) is Some(T) -> frame.tag_from(T) ; Cur ) ).
```

- A frame number typed in Go to Frame is shown with the timeline's first-frame number (the document preference `timeline.first_frame`, default 1) and clamped to the sprite; text that is not exactly a decimal number is matched against the tag names by words (every word of the text is a prefix of a word of the name, case-insensitive; the first tag in sprite order that matches), and the result is that tag's first frame; no match keeps the current frame. The window has an entry with a drop-down of the tag names that match the text, OK and Cancel; Cancel changes nothing. The first-frame number of the sprite is `frame.first_number`; the clamp applies after subtracting it.
- A `Go to Previous Frame` from frame 0 wraps to the last frame and `Next` from the last frame wraps to 0 (existing rule, REQ-PXL-533); the same-tag forms wrap within the span.
- The chords: `,` previous frame with the same tag, `.` next frame with the same tag, `Alt+G` Go to Frame; the two jump commands have no default chord (pixel editor: none). Rows: `ui:menu.animation.first_in_tag`, `ui:menu.animation.last_in_tag`, `ui:menu.animation.go_to_frame` in the frame group of the Animation menu (`menus-animation-physics-scene.md`, where the three rows are defined); each row is enabled when a sprite is open.

### REQ-PXL-1071 — Frame navigation by tag and Go to Frame

- **Statement:** The five navigation forms choose the frame of `frame.go_target` and show it with `cmd:frame.seek`; the surfaces are the three menu rows and the chords above.
- **Priority:** must

#### AC-PXL-1071.1 — Target choice

- **Criterion:** For 3,000 generated sprites (with and without tags, nested and overlapping tags), current frames and each form including numbers outside the range, numbers typed in the first-frame numbering 0 and 1, and tag-name words, the chosen frame equals the reference and is always a frame of the sprite. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_frame_go_case,
        holds(frame.go_target(sprite(C), current(C), go(C)) == frame.reference_go_target(sprite(C), current(C), go(C)))
        & holds(frame.go_target(sprite(C), current(C), go(C)) =< frame.last_index(sprite(C)))).
evidence := sampled(gen.FrameGoCase, 3000).
```

#### AC-PXL-1071.2 — The window

- **Criterion:** In the application, `Alt+G` opens the window with the current frame number in the entry, typing a tag name and pressing OK shows that tag's first frame, Cancel keeps the frame, and the `,` and `.` keys wrap inside the tag. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with tags Idle 1-3 and Run 4-8"), active_frame(6)].
do := [key("Alt+G"), type("run"), click("OK"), key("."), key("."), key("."), key("."), key("Alt+G"), click("Cancel")].
expect := [frame_after_ok == 4, frame_after_four_next == 4, frame_after_cancel == 4].
```

## 3. Duplicate View (REQ-PXL-1072)

the pixel editor's View menu and the tab menu have Duplicate View: a second tab that shows the same sprite (`DuplicateView` makes a new workspace view of the active one). Rules (Eidovra decisions where the source is silent):

- The new tab is bound to the same document: both views show and edit the one document, a change in either is shown in both at once, and the title is the document's name. There is one undo history (the document's).
- The new view starts with the source view's zoom, scroll, grid, onion-skin, tiled-mode and pixel-grid state and the current frame; from then on each view has its own zoom, scroll and current frame (the viewport state of `frontend/viewport/state.md`), and the active layer is shared (it is a document selection).
- Closing a view closes only that tab; the document closes (with the unsaved-changes confirmation) when its last view closes. Duplicate View is enabled whenever a document view is active, and never changes the document.
- Rows: `ui:menu.view.duplicate_view` (View menu) and `ui:tab.menu.duplicate_view` (the tab context menu, defined in `menus-file-edit-view-image-layer-select.md` beside it). No chord by default.

### REQ-PXL-1072 — Duplicate View

- **Statement:** Duplicate View opens a second tab bound to the same document with a copy of the view state, edits show in both views, and the document closes with its last view.
- **Priority:** must

#### AC-PXL-1072.1 — Two views of one document

- **Criterion:** In the application, after Duplicate View of a document with zoom 400 percent and frame 3, the second tab has zoom 400 and frame 3; a pencil stroke in either view appears in both; changing zoom in one leaves the other; closing one leaves the document open and closing the last asks about unsaved changes once. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite, zoom 400, frame 3, one unsaved change")].
do := [invoke("ui:menu.view.duplicate_view"), draw_in_view(2), set_zoom_in_view(2, 800), close_view(2), close_view(1)].
expect := [view2_zoom_at_open == 400, view2_frame_at_open == 3, stroke_visible_in_both == true, view1_zoom_after_view2_change == 400, document_open_after_first_close == true, unsaved_prompts == 1].
```

## 4. Full Screen Preview (REQ-PXL-1073)

`View > Full Screen Preview` (default chord `F8`) opens a window over the whole screen that shows the active sprite at the editor's current zoom, rendered as it exports (reference layers hidden, onion skin off, the current frame, the tiled mode of the document repeats the sprite in the axes it is tiled in). Behaviour (source `cmd_fullscreen_preview.cpp`):

- The sprite is drawn on the checkered background; `+` (also `Num +`) steps the background to the next palette colour (starting from the checkers, the index 0 first) up to the last palette entry, `-` steps back down to the checkers.
- Moving the mouse scrolls the image by the pointer's movement (the sprite follows the pointer, so a sprite larger than the screen is explored by moving); in a tiled axis the position wraps modulo the sprite's drawn size. The cursor is hidden.
- The frame keys change the frame and re-render: the keymap chords of Go to First, Previous, Next and Last Frame. Every other key and any mouse button release close the window. Closing leaves the document and the editor's state unchanged; the preview never edits.
- The window is available whenever a sprite is open. Row `ui:menu.view.full_screen_preview`, chord `F8` (native and browser; the browser may refuse the full-screen request, in which case the preview fills the document area).

### REQ-PXL-1073 — Full Screen Preview

- **Statement:** The preview shows the sprite as exported at the editor zoom, follows the pointer, steps the background with `+` and `-`, changes frames with the frame keys and closes on any other key or a mouse release, changing nothing.
- **Priority:** must

#### AC-PXL-1073.1 — Preview behaviour

- **Criterion:** In the application, `F8` opens the preview of the active frame with reference layers hidden and onion skin off; `+` three times selects palette entry 2 as the background and `-` four times returns to the checkers; the frame key moves one frame; `Escape` closes it; the document hash before and after is identical. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("three-frame sprite with a reference layer, onion skin on")].
do := [key("F8"), key("+"), key("+"), key("+"), key("-"), key("-"), key("-"), key("-"), key("Right"), key("Escape")].
expect := [reference_layers_drawn == false, onion_drawn == false, background_after_three_plus == "palette 2", background_after_minus == "checkers", frame_after_right == 1, window_closed == true, document_hash_changed == false].
```

## 5. Selection files (REQ-PXL-1074)

Select > Load from MSK file and Select > Save to MSK file read and write the selection mask as a file of the pixel editor's mask format. The format is the Animator Pro picture format, little endian, and is read and written exactly as pixel editor does so that files interchange (source `src/app/util/msk_file.cpp`, `src/app/util/pic_file.cpp`).

**Write** (`qry:mask.encode_file`): a selection exists (else `err:mask.file_empty_selection`; pixel editor writes nothing and shows an error). The file is a 64-byte header followed by one bit-per-pixel image block. Header: `size` as u32 (the whole file length); the magic `0x9500` as u16; `width` and `height` as u16 (the selection bounds); `x` and `y` as u16 (the bounds origin, a negative origin is written as its two's-complement u16); `0` as u32 (user id); the bits per pixel byte `1`; 45 zero bytes. Block: the block size as u32 (`4 + 2 + ceil(width / 8) · height`), the block type `2` as u16, then each row as `ceil(width / 8)` bytes with the leftmost pixel in the most significant bit, a bit set where the pixel is selected, unused bits 0. Width and height are at most 9,999 for the reader to accept the file, so a selection larger than 9,999 in either bounds extent is refused with `err:mask.file_invalid` rather than writing a file the reader refuses (pixel editor writes it and then cannot read it back; this is a difference that keeps the round trip).

**Read** (`cmd:mask.load_file`): the bytes are classified as follows. (1) Animator Pro: the u32 at 0 equals the byte length and the u16 at 4 is `0x9500`: the header gives width, height (each 1 to 9,999), x and y (signed 16-bit as read; pixel editor reads these as unsigned 16-bit and a negative origin comes back positive, which is a defect that the spec does not copy: they are read as signed), the bits per pixel (1 or 8) and the 45 reserved bytes; then blocks to the end: block type 0 (palette: version u16 must be 0, then 256 RGB triples), type 1 (width × height bytes) and type 2 (bits). An image of 8 bits per pixel gives no mask (the reader requires a one-bit image: `err:mask.file_invalid`). (2) The 8,000-byte old Animator format: a 320 × 200 bitmap at the origin, most significant bit first, 8,000 bytes. Anything else, a truncated block, or a block size that does not reach the end exactly is `err:mask.file_invalid`. The result bitmap is shrunk to the bounds of its set pixels; a file with no set pixel gives an empty selection, which clears the selection (pixel editor sets an empty mask; Eidovra's invariant INV-PXL-200 forbids an empty current mask, so the selection becomes `None`).

The load replaces the current selection like Select All replaces it (the `previous` update of `selection/state.md` §3.1 applies), is one undo entry, does not modify the document's pixels, and applies to the active sprite. The file chooser is the host's (`eff:PickFile`/`ReadFile` stay outside the core: the surface reads the bytes and calls the command with them; the writer writes the query's bytes), with the extension `msk`.

**Stored format (decided by the owner 2026-12-12 as recommended, ADR-1251).** The selection file is exactly the pixel editor's `.msk` file, so files interchange. The layout, all integers little endian (verified 2026-12-12 against `src/app/util/msk_file.cpp` and `src/app/util/pic_file.cpp`):

| Offset | Size | Field | Value written |
|---|---|---|---|
| 0 | 4 | `size` | the whole file length in bytes |
| 4 | 2 | magic | `0x9500` |
| 6 | 2 | `width` | selection bounds width, 1 to 9,999 |
| 8 | 2 | `height` | selection bounds height, 1 to 9,999 |
| 10 | 2 | `x` | bounds origin x as the u16 of its two's complement |
| 12 | 2 | `y` | bounds origin y, same |
| 14 | 4 | user id | `0` |
| 18 | 1 | bits per pixel | `1` |
| 19 | 45 | reserved | zeros |
| 64 | 4 | block size | `6 + ceil(width / 8) * height` |
| 68 | 2 | block type | `2` (bit-per-pixel image) |
| 70 | `ceil(width / 8) * height` | rows | row by row from the top; leftmost pixel in the most significant bit; bit set where selected; unused bits of a row 0 |

The file length is `64 + 6 + ceil(width / 8) * height`. A written file has exactly one block, type 2. The reader accepts the other forms of the pixel editor's reader (a palette block type 0, a byte block type 1, an 8-bit image that is refused as a mask, the 8,000-byte old Animator layout) as stated above, and treats a block type other than 0, 1 and 2 as `err:mask.file_invalid`. The Animator picture signature `0x9119` is not a mask and is `err:mask.file_invalid`. Nothing about the project's own stores changes: the file is written only through `qry:mask.encode_file` and the host.

```rust
// cmd:mask.load_file payload
pub struct LoadMaskFile { pub document: Id<Document>, pub sprite: Id<Sprite>, pub bytes: Vec<u8> }   // bytes at most 4_194_304 (limit.mask_file_bytes_max)
```

### cmd:mask.load_file — Replace the selection from an `.msk` file

- **Satisfies:** REQ-PXL-1074
- **Gating:** REQ-PXL-200, REQ-PXL-1074
- **Effects:** none
- **Limits:** limit.mask_file_bytes_max
- **Payload:** `LoadMaskFile { document: Id<Document>, sprite: Id<Sprite>, bytes: Bytes }`.
- **Result:** `MaskInfo`.
- **Errors:** err:mask.target_not_found, err:mask.file_invalid
- **Undo:** Undoable, one entry.
- **Surfaces:** Menu Select > Load from MSK file; MCP tool `mask_load_file`; CLI `eidovra mask load-file`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `array.len(Bytes) > limit.mask_file_bytes_max or mask.file_invalid(Bytes)` | `err:mask.file_invalid` | `REQ-PXL-1074` |
| 3 | `true` | `ok(mask.after_file_load(State, Document, Sprite, Bytes), mask.info_of(mask.after_file_load(State, Document, Sprite, Bytes)), [])` | `REQ-PXL-1074` |

### qry:mask.encode_file — The `.msk` bytes of the selection

- **Satisfies:** REQ-PXL-1074
- **Gating:** REQ-PXL-200, REQ-PXL-1074
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `Bytes`, exactly as written above.
- **Errors:** err:mask.target_not_found, err:mask.file_empty_selection, err:mask.file_invalid
- **Surfaces:** Menu Select > Save to MSK file; MCP tool `mask_encode_file`; CLI `eidovra mask save-file`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:mask.target_not_found` | `REQ-PXL-200` |
| 2 | `\+ mask.has_current(State, Document, Sprite)` | `err:mask.file_empty_selection` | `REQ-PXL-1074` |
| 3 | `mask.too_large_for_file(State, Document, Sprite)` | `err:mask.file_invalid` | `REQ-PXL-1074` |
| 4 | `true` | `ok(mask.encode_file_bytes(mask.current_of(State, Document, Sprite)))` | `REQ-PXL-1074` |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.mask_file_bytes_max` | `4194304` | bytes | `REQ-PXL-1074` |

### REQ-PXL-1074 — Selection files

- **Statement:** The selection is saved to and loaded from the Animator Pro mask format by the rules above; load replaces the selection in one undo entry and changes no pixel, and a saved selection loads back equal.
- **Priority:** must

#### AC-PXL-1074.1 — Round trip

- **Criterion:** For 1,000 generated selections (negative and positive origins, widths from 1 to 9,999 up to 64 × 64 sampled, holes, one pixel) save then load gives the same selection mask; a selection larger than 9,999 on an axis is refused at save; an empty selection is refused at save. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, selection_masks)].
forward := [qry_mask_encode_file()].
backward := [cmd_mask_load_file()].
expect := [selection_after == selection_before, oversize_refused == true, empty_refused == true].
```

#### AC-PXL-1074.2 — Byte layout and the readable variants

- **Criterion:** The bytes of a saved 10 × 3 selection with origin (-2, 5) equal the header and block of section 5 (file length 64 + 6 + 2 · 3 = 76), and loading each of the three readable files (this layout, an Animator Pro 8-bit image, the 8,000-byte old format) gives the expected result (a mask, `err:mask.file_invalid`, a 320 × 200 mask). Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(mask.encode_file_bytes(pxl.fixture_mask_10x3_at(0 - 2, 5))) == 76)
    & holds(mask.file_header(mask.encode_file_bytes(pxl.fixture_mask_10x3_at(0 - 2, 5))) == pxl.reference_msk_header_10x3)
    & holds(mask.decode_file(pxl.fixture_pic_8bit()) == Err("mask.file_invalid"))
    & holds(mask.decode_file(pxl.fixture_old_msk()) == Ok(pxl.reference_old_msk_mask)).
evidence := [concrete, concrete, concrete, concrete].
```

## 6. The script debugger (REQ-PXL-1075)

`File > Debugger` (the pixel editor's scripting debugger) opens a window with the buttons Start or Continue Debugging, Step Into, Step Over, Step Out, Toggle Breakpoint and Cancel, and the lists Stacktrace, Locals and a Console. The scripting engine is the Lua 5.4 module in WebAssembly of `classic-gaps/scripting.md` §1.1; the debugger uses the line, call and return hooks, the stack inspection and the local-variable reads that the module exports to the host for this purpose only (a script cannot reach them: the `debug` library is not present, `scripting.md` §1.1 item 4). The File > Debugger row is enabled on every build.

### type:DebuggerState

- **Owner:** PXL

```rust
pub enum DebuggerState {
    Idle,                                                                   // no script is being debugged
    Running,                                                                // running to the next stop
    Paused { frames: Vec<StackFrame>, locals: Vec<(String, String)> },      // stopped at a line
}
pub struct StackFrame { pub function: String, pub source: String, pub line: u32 }
```

| State | Action | Result |
|---|---|---|
| `Idle` | Start or Continue | the chosen script starts under the debugger (the script runner of REQ-PXL-1015; the file chooser first when none is chosen): `Running` |
| `Paused` | Start or Continue | `Running` until the next breakpoint, error or the end |
| `Paused` | Step Into | `Running`, then `Paused` at the next line, entering a call |
| `Paused` | Step Over | `Running`, then `Paused` at the next line of the same or an outer frame |
| `Paused` | Step Out | `Running`, then `Paused` at the next line of an outer frame |
| any | Toggle Breakpoint | adds or removes a breakpoint at the cursor line of the source shown; breakpoints persist for the session and are listed by (source, line) |
| `Running` | breakpoint reached, or an error | `Paused` with the stack and the locals shown; an error shows its message in the Console |
| `Running`, `Paused` | Cancel | the script is stopped as `app.alert`-less termination (the run of REQ-PXL-1015 ends with `err:script.aborted`) and the state is `Idle` |
| `Running`, `Paused` | the script ends | `Idle` |

The Console shows the script's printed output while debugging and accepts an expression line when `Paused`, evaluated in the current frame with the locals in scope (the result or the error is printed). The debugger gives a script no capability that a run does not: the same sandbox, permissions and limits of `classic-gaps/scripting.md` apply, and no extra file or network access.

### REQ-PXL-1075 — The script debugger

- **Statement:** The debugger window implements the state table above over the Lua module of `scripting.md` §1.1, with the same sandbox, grants and limits as a normal run.
- **Priority:** must

#### AC-PXL-1075.1 — State table

- **Criterion:** For 500 generated action sequences over the states Idle, Running and Paused, each transition equals the table of §6, the state after Cancel and after the script ends is Idle, a step action is refused with no change in Idle, and no sequence gives the script a capability that a normal run lacks. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_debugger_sequence,
        holds(debugger.run(S) == debugger.reference_run(S))).
evidence := sampled(gen.DebuggerSequence, 500).
```

### TEST-PXL-1071 — Verification of frame navigation

- **Verifies:** AC-PXL-1071.1, AC-PXL-1071.2
- **Method:** property test against a reference; scripted interaction test.

### TEST-PXL-1072 — Verification of Duplicate View

- **Verifies:** AC-PXL-1072.1
- **Method:** scripted interaction test over two views.

### TEST-PXL-1073 — Verification of Full Screen Preview

- **Verifies:** AC-PXL-1073.1
- **Method:** scripted interaction test with a document hash check.

### TEST-PXL-1074 — Verification of selection files

- **Verifies:** AC-PXL-1074.1, AC-PXL-1074.2
- **Method:** round-trip over generated selections; byte-level unit cases for the three readable layouts.

### TEST-PXL-1075 — Verification of the debugger

- **Verifies:** AC-PXL-1075.1
- **Method:** property test of the state table over a recording engine stub.

## 7. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:mask.file_invalid` | The bytes are not a readable `.msk` layout, a block is truncated, the image is not one bit per pixel, a size is outside 1..=9,999, or a selection to save is larger than 9,999 on an axis | `cmd:mask.load_file`, `qry:mask.encode_file` |
| `err:mask.file_empty_selection` | There is no selection to save | `qry:mask.encode_file` |
