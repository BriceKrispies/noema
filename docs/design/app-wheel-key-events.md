# std.app wheel and key events, and modifiers on pointer events (WG-6866)

Status: design, written before the implementation.  Scope: the `std.app.Event` type (`Noema/Lib/Stdlib/Ui.lean`) and the
general egui host (`runtime/noema-host-egui`); no application code.  Owner approval: wheel, key and modifier events
(2026-12-13).  Anything beyond them (text input from the OS, IME, the text of a paste) is out of scope and needs its own
decision.

## 1. Problem

`std.app.Event` reports widget results (`Click`, `NumberChanged`, ...) and a canvas press/release.  A program therefore
cannot see the mouse wheel, a key press that is not typing into a field, or which modifiers were held.  Zoom with
Ctrl+wheel and every keyboard shortcut are impossible for any application, not only for one editor.  The platform
recording vocabulary already carries wheels, keys and modifiers (`docs/design/input-injection.md` section 3) and both
the windowed and headless hosts already turn them into egui events; what is missing is the last step, from egui's events
to the program's events.

## 2. The events

`std.app.Event` gains two constructors at the end (so existing constructor indices do not move) and one field on an
existing constructor:

| Event | Fields | Meaning |
|---|---|---|
| `CanvasPointer(id, x, y, down, mods)` | `mods: u8` is new | the modifiers held when the canvas press or release was seen |
| `Wheel(x, y, w, h, dx, dy, unit, mods)` | `x, y, w, h: i32`, `dx, dy: i32`, `unit: u8`, `mods: u8` | one wheel (or trackpad scroll) delta |
| `Key(key, pressed, repeat, mods)` | `key: str`, `pressed: bool`, `repeat: bool`, `mods: u8` | one key press, auto-repeat or release |

Changing `CanvasPointer` is a breaking change of a public constructor: every pattern on it gains a fifth field.  It is
done now, with the other two, so that there is one break; the alternative (a separate modifiers event) would make a
program reassemble a click from two events.

### 2.1 Modifier bits

`mods` is the platform recording's encoding (`platform.rs`): shift `1`, ctrl `2`, alt `4`, logo `8`; the sum of the held
ones.  The logo bit is the Command key on macOS only (egui-winit reports no other logo key).  Left and right are not
distinguished.

### 2.2 Wheel

- `x, y`: the pointer position in the drawing area's points, rounded down (`floor`), the coordinates of `std.ui.Rect`.
  The program knows its own layout, so it decides what the wheel was over; the host does not.  A wheel event while the
  pointer position is unknown (no move seen yet, or the pointer left the window) is not reported.
- `w, h`: the size of the drawing area in points, rounded as `view` is called with it.  `step` is not told the area
  (only `view` is), and a position cannot be placed in a layout without it: a program that zooms about the pointer needs
  the centre of its view.  It is carried by the event so that `step` stays a function of its arguments, and no
  resize event is needed for it.
- `unit`: `0` points (a trackpad or high resolution wheel, already divided by the pixels per point), `1` lines (a
  notched wheel: one notch is one line), `2` pages.  These are egui's `MouseWheelUnit`s.
- `dx, dy`: the delta in thousandths of the unit, rounded to the nearest integer, so the event is integers and a
  recording of it is exact.  Positive `dy` is a scroll up (away from the user), positive `dx` is to the right: egui's and
  winit's own signs, unchanged.
- `mods`: the modifiers held for that wheel event.
- The host reports every `MouseWheel` event of the frame in its arrival order, after the widget events of the frame.
  It does not merge or smooth them, and it does not apply any wheel meaning (zoom, scroll) itself.

### 2.3 Key

- `key`: egui's `Key::name()` of the logical key (`A`..`Z`, `0`..`9`, `Plus`, `Minus`, `Equals`, `Enter`,
  `Escape`, `Tab`, `Space`, `Up`, `Down`, `Left`, `Right`, `F1`..`F35`, ...); `Key::from_name` reads it back.  A key egui has no name for is not reported.
- `pressed` is `true` for a press and for an auto-repeat press, `false` for a release; `repeat` is `true` only for an
  auto-repeat.
- `mods`: the modifiers egui holds for that event.
- The clipboard shortcuts are not key events in egui-winit (it turns Ctrl+C/X/V into `Copy`, `Cut` and `Paste`).  The
  host reports them as `Key("C" | "X" | "V", true, false, mods)` with the command modifier (ctrl, or logo on macOS) in
  `mods`, so a program sees every shortcut the same way.  The text a paste carries is not reported (text from the OS is
  out of scope); a program that needs the clipboard keeps its own.
- While a `Field` or a `Number` has keyboard focus at the start of the frame the host does not report keys: the field
  owns the keyboard (typing, Enter, Escape, Tab all belong to editing, and `FieldCommitted` already reports the end of an
  edit).  A program therefore never sees the letters typed into a field as shortcuts.
- The host disables egui's own Ctrl+`+`/`-`/`0` interface zoom (`Options::zoom_with_keyboard`): the keyboard is the
  program's.  The host's tooltip expand key (`Style.tooltips.expand_key`) is still handled by the host and is also
  reported.

## 3. Determinism, record and replay

Nothing new is recorded.  A trace records the input (platform events, `docs/design/input-injection.md`), and a wheel, a
key and a modifier change are platform events already (`wheel line|pixel`, `key`, `mods`).  Both modes translate them to
the same egui events (the windowed host through egui-winit, headless through the mirror translator, whose equality is
the conformance check), and the new step is a pure function of one frame's egui events, the pointer position and the
focus state; so a replay delivers the same program events.  The program's event log prints them as

```
wheel X Y W H DX DY UNIT MODS
key NAME PRESSED REPEAT MODS
pointer ID X Y DOWN MODS
```

## 4. Injection

The shim injects wheels and modifiers as winit events and keys through the mirror (input-injection.md 4.3), so the
windowed path needs no change.  The intent language (`intent.rs`) gains:

```text
wheel ui:ID DX DY [MODS]               # human wheel notches over a widget, MODS like ctrl or ctrl+shift
wheel canvas:ID X,Y DX DY [MODS]       # the same over the centre of a canvas pixel
```

The modifiers are pressed first and released last, as `key` does (the human model's `modifier_key`), the notches are
one line each with a person's gaps.  `key CHORD` exists already and covers keys with modifiers.  `scroll` is the
modifier-free form and stays.

## 5. What is not here

- Text from the OS (`Event::Text`, IME): `Field` and `Number` keep it.
- The paste text, drag and drop, touch, pinch (`Event::Zoom`) and gestures.
- A pointer move or hover event: a program that needs the pointer position has the position of a `Wheel` or a press; a
  hover event is a separate decision.
