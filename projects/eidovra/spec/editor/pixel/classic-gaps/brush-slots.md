# Parity gaps: brush slots with saved-parameter locks, and the space-key brush transform

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-872, REQ-PXL-873, TEST-PXL-872, TEST-PXL-873. Decisions: ADR-1199 (brush slots, saved parameters and locks), ADR-1200 (the space-key brush transform).

Sources, fetched 2026-12-12. The pixel editor Brushes page (https://www.pixel-editor.org/docs/brushes/) says that the brush bar saves a brush into a slot with Save Brush Here, that the dropdown next to that button holds a Parameters menu in which each parameter has a lock, that the parameters are Brush (type, size, angle), Color (the foreground and background colours for a type brush, the image colours for a pattern brush), Ink (type and opacity) and Extras (the shade gradient and the pixel-perfect state), that saving pixel-perfect records its state without turning it on, that to overwrite a locked parameter the user unlocks it in the brush's dropdown and then uses Save Brush Here, and that a blank custom brush shows that its parameters are incomplete. The pixel editor blog post for v1.3 (https://blog.pixel-editor.org/2023/11/27/pixel-editor-v13/) and the release notes of v1.3-rc7 (https://www.pixel-editor.org/release-notes/) say that, while a custom brush (or a tile) is selected, Space+X or Space+H flips it horizontally, Space+Y or Space+V vertically, Space+D diagonally, and Space+R rotates it; the application's menu definition (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) binds R to a rotate of 90 degrees clockwise. The pages do not say where the slots are stored, which parameters a slot restores when it is selected beyond the sentences above, or what the ink opacity is; those are Eidovra decisions (ADR-1199): the slots persist in the user's preferences (§2.1).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-872 | Brush slots, saved parameters, locks and the Save Brush Here overwrite flow |
| Requirement | REQ-PXL-873 | Flip and rotate of the active custom brush by the space key |
| Command | cmd:brush.save_slot | Save Brush Here: save the live brush into a new slot or into the unlocked parameters of a slot |
| Command | cmd:brush.set_slot_lock | Lock or unlock one parameter of a slot |
| Command | cmd:brush.apply_slot | Select a slot: restore its locked parameters |
| Command | cmd:brush.delete_slot | Delete a slot |
| Command | cmd:brush.transform | Flip or rotate the active custom brush |
| Query | qry:brush.slots | List the slots |
| Types | type:BrushParam, type:SavedExtras, type:BrushSaved, type:BrushSlot, type:BrushTransform, type:BrushTransformOp, type:BrushSession | The slot, its parameters and the transform |
| Limit | `limit.brush_slot_max` | 64 slots |
| Errors | err:brush.slot_not_found, err:brush.slot_full, err:brush.slot_all_locked | defined in `tools/errors.md` §1.2 |

## 2. Types

#### type:BrushParam

- **Owner:** PXL

```rust
pub enum BrushParam { Brush, Colour, Ink, Extras }
```

#### type:SavedExtras

- **Owner:** PXL

```rust
pub struct SavedExtras {
    pub shade_ramp: Vec<PixelValue>,    // the shade gradient of the active tool's settings
    pub pixel_perfect: bool,            // the recorded state
}
```

#### type:BrushTransform

- **Owner:** PXL

The element of the eight-element group of flips and quarter turns, in the representation of the tile cell flags (`tilemaps/tilesets.md` §3.1: the diagonal swaps the coordinates first, then `flip_x` mirrors x and `flip_y` mirrors y).

```rust
pub struct BrushTransform { pub diagonal: bool, pub flip_x: bool, pub flip_y: bool }
```

#### type:BrushTransformOp

- **Owner:** PXL

```rust
pub enum BrushTransformOp { FlipX, FlipY, FlipDiagonal, Rotate90Cw, Reset }
```

#### type:BrushSaved

- **Owner:** PXL

```rust
pub struct BrushSaved { pub choice: BrushChoice, pub transform: BrushTransform }
```

#### type:BrushSlot

- **Owner:** PXL

A slot holds the saved value of each parameter that is locked. A parameter is locked exactly when its field is `Some`; an unlocked parameter holds nothing, and selecting the slot leaves the live value of that parameter unchanged. A slot whose four fields are `None` is valid (it is the blank brush of the pixel editor page).

```rust
pub struct BrushSlot {
    pub brush: Option<BrushSaved>,       // the live BrushChoice (type, size, angle, pattern alignment) with its BrushTransform
    pub colour: Option<ColorState>,      // the foreground and background colours (a pattern brush keeps its image colours in the brush parameter)
    pub ink: Option<InkMode>,            // the ink type; the ink opacity is the alpha of the colour and is saved with the colour parameter
    pub extras: Option<SavedExtras>,
}
```

#### type:BrushSession

- **Owner:** PXL

The brush part of `ToolState` (`colour.md` §3). `transform` is a session value. `slots` is the in-memory copy of the preference `brush.slots` (§2.1): loaded when the preferences are loaded and written back by each slot command. Neither is saved in a document.

```rust
pub struct BrushSession {
    pub transform: BrushTransform,           // the transform of the active custom brush; reset by cmd:brush.set_active
    pub slots: OrdMap<u8, BrushSlot>,        // key 0 to 63; persisted in the user preferences as `brush.slots` (§2.1)
}
```

Defaults: `transform` is the identity (`false, false, false`) and `slots` is empty.

### 2.1 The preference `brush.slots`

Decided by the owner 2026-12-12 as recommended: the slots follow the user across projects, so they persist in the user preferences, not in a project (the pixel editor's slots belong to the user's brush bar, not to a document).

| Key | Type | Range | Default | Basis |
|---|---|---|---|---|
| `brush.slots` | object | at most `limit.brush_slot_max` entries, keys the decimal text of 0 to 63 | `{}` (empty) | decision |

The row is the group `brush` of `classic/part-d-preferences.md` §1 (added there as §1.15). The stored value is one JSON object in the user preference file (`platforms/native-host.md` §10; browser: OPFS) under `prefs.brush.slots`. Its members are the slots in ascending key order, each member the JSON of `BrushSlot` in the serialisation that the preference file uses for every structured value: field names as declared, a unit variant as its name text, any other enum variant as an object with the variant name as its single key, `None` as `null`, `Some(x)` as the JSON of `x`, a `u8`, `u16` or `u32` as a JSON integer, and a colour as the object of its channels. Unknown members of a slot are ignored on load and dropped on the next write; a member whose key is not a decimal 0 to 63, a slot that does not parse, or more than `limit.brush_slot_max` members is dropped, with the warning of the preference store, without refusing the file. The write is the coalesced write of the preference store (at most one file write per 500 ms). A library brush that a slot names is an `Id<Brush>` of the project that was open when the slot was saved: in another project that id does not resolve, so applying that parameter is refused by rule 4 of §3 with `err:brush.not_found`, which is the existing behaviour for a deleted brush.

## 3. Brush slots (REQ-PXL-872)

Live values. The live value of a parameter is read from the session: `Brush` is the `brush` of the active tool's `ToolSettings` with `BrushSession.transform`; `Colour` is `ColorState`; `Ink` is the `ink` of the active tool's settings; `Extras` is its `shade_ramp` with `pixel_perfect`.

```noema brush.slots
def brush.live_param :: app_state -> brush_param -> brush_slot.
brush.live_param(State, Param) :=
    case(Param,
         [ Brush() => BrushSlot(Some(BrushSaved(brush(tool.active_settings(State)), transform(brush_session(tool(session(State)))))), None(), None(), None()),
           Colour() => BrushSlot(None(), Some(colour(session(State))), None(), None()),
           Ink() => BrushSlot(None(), None(), Some(ink(tool.active_settings(State))), None()),
           Extras() => BrushSlot(None(), None(), None(), Some(SavedExtras(shade_ramp(tool.active_settings(State)), pixel_perfect(tool.active_settings(State))))) ]).

def brush.slot_locked :: brush_slot -> brush_param -> bool.
brush.slot_locked(S, Param) :=
    case(Param,
         [ Brush() => option.is_some(brush(S)),
           Colour() => option.is_some(colour(S)),
           Ink() => option.is_some(ink(S)),
           Extras() => option.is_some(extras(S)) ]).

def brush.slot_all_locked :: brush_slot -> bool.
brush.slot_all_locked(S) :=
    brush.slot_locked(S, Brush()) and brush.slot_locked(S, Colour()) and brush.slot_locked(S, Ink()) and brush.slot_locked(S, Extras()).

def brush.slot_filled :: app_state -> brush_slot -> brush_slot.
brush.slot_filled(State, S) :=
    BrushSlot(( brush.slot_locked(S, Brush()) -> brush(S) ; brush(brush.live_param(State, Brush())) ),
              ( brush.slot_locked(S, Colour()) -> colour(S) ; colour(brush.live_param(State, Colour())) ),
              ( brush.slot_locked(S, Ink()) -> ink(S) ; ink(brush.live_param(State, Ink())) ),
              ( brush.slot_locked(S, Extras()) -> extras(S) ; extras(brush.live_param(State, Extras())) )).

def brush.slot_new :: app_state -> brush_slot.
brush.slot_new(State) := brush.slot_filled(State, BrushSlot(None(), None(), None(), None())).
```

Rules:

1. **Save Brush Here, new slot.** `cmd:brush.save_slot` with no slot creates a slot at the lowest free key and saves all four live parameters, so a new slot has all four locked. There are at most `limit.brush_slot_max` slots.
2. **Save Brush Here, overwrite.** With a slot key, the command saves the live value of every unlocked parameter of that slot and leaves every locked parameter as it was; after it, every parameter of the slot is locked. To replace a locked parameter, unlock it with `cmd:brush.set_slot_lock` and save again (the flow of the pixel editor page). A slot with all four parameters locked returns `err:brush.slot_all_locked` and changes nothing.
3. **Locking.** `cmd:brush.set_slot_lock` with `locked = true` on an unlocked parameter saves its live value (the parameter becomes locked); on a locked parameter it changes nothing. With `locked = false` the saved value is dropped.
4. **Selecting a slot.** `cmd:brush.apply_slot` restores each locked parameter into the live settings: `Brush` replaces the active tool's `brush` and `BrushSession.transform` (skipped when the active tool takes no brush, `tool.takes_no_brush`); `Colour` replaces `ColorState`; `Ink` replaces the active tool's `ink`; `Extras` replaces its `shade_ramp` and, only for Pencil and Eraser, its `pixel_perfect` (the live flag of another tool is not changed). An unlocked parameter changes nothing. A `Brush` parameter that names a library brush which no longer exists returns `err:brush.not_found` and changes nothing.
5. **Pixel-perfect.** Saving records the state of the flag and never changes the live flag (the pixel editor page: saving records the state without turning it on).
6. **Deleting.** `cmd:brush.delete_slot` removes the slot; the keys of the other slots do not change.
7. **Library deletion.** `cmd:brush.delete` does not touch the slots; a slot whose `Brush` parameter names the deleted brush keeps it and fails at rule 4.
8. **Preference state.** No slot command is undoable, writes a document or a revision, or is part of an export (REQ-PXL-045 keeps the library undoable; the slots are a user preference, §2.1). Each slot command that changes `slots` writes the preference `brush.slots`.

### cmd:brush.save_slot — Save Brush Here

- **Satisfies:** REQ-PXL-872
- **Gating:** REQ-PXL-872
- **Effects:** none
- **Limits:** limit.brush_slot_max
- **Payload:** `SaveSlot { slot: Option<u8> }`. `None` creates a new slot; `Some(key)` overwrites the unlocked parameters of that slot.
- **Result:** `u8`, the key of the slot.
- **Errors:** err:brush.slot_not_found, err:brush.slot_full, err:brush.slot_all_locked
- **Undo:** NoEntry (preference state).
- **Surfaces:** UI: the Save Brush Here button of the brush bar (`frontend/panels/tool-options.md`) and the slot dropdown; MCP tool `brush_save_slot`; CLI `eidovra brush save-slot`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `brush.save_targets_missing(State, Slot)` | `err:brush.slot_not_found` | `AC-PXL-872.3` |
| 2 | `Slot == None() and map.size(brush.slots_of(State)) >= limit.brush_slot_max` | `err:brush.slot_full` | `AC-PXL-872.3` |
| 3 | `brush.save_targets_all_locked(State, Slot)` | `err:brush.slot_all_locked` | `AC-PXL-872.2` |
| 4 | `true` | `ok(brush.saved_state(State, Slot), brush.saved_key(State, Slot), [])` | `AC-PXL-872.1`, `AC-PXL-872.2` |

```noema brush.slot_commands
def brush.slots_of :: app_state -> map(u8, brush_slot).
brush.slots_of(State) := slots(brush_session(tool(session(State)))).

def brush.save_targets_missing :: app_state -> option(u8) -> bool.
brush.save_targets_missing(State, Slot) :=
    case(Slot, [ Some(K) => (\+ map.has(brush.slots_of(State), K)), None() => false ]).

def brush.save_targets_all_locked :: app_state -> option(u8) -> bool.
brush.save_targets_all_locked(State, Slot) :=
    case(Slot, [ Some(K) => brush.slot_all_locked(map.get(brush.slots_of(State), K)), None() => false ]).

def brush.saved_key :: app_state -> option(u8) -> u8.
brush.saved_key(State, Slot) :=
    case(Slot, [ Some(K) => K, None() => brush.lowest_free_key(brush.slots_of(State)) ]).

def brush.saved_state :: app_state -> option(u8) -> app_state.
brush.saved_state(State, Slot) :=
    tool.with_brush_session(State,
        BrushSession(transform(brush_session(tool(session(State)))),
            map.insert(brush.slots_of(State), brush.saved_key(State, Slot),
                case(Slot, [ Some(K) => brush.slot_filled(State, map.get(brush.slots_of(State), K)), None() => brush.slot_new(State) ])))).
```

### cmd:brush.set_slot_lock — Lock or unlock one parameter of a slot

- **Satisfies:** REQ-PXL-872
- **Gating:** REQ-PXL-872
- **Effects:** none
- **Limits:** none
- **Payload:** `SetSlotLock { slot: u8, param: BrushParam, locked: bool }`
- **Result:** `BrushSlot`, the slot after the change.
- **Errors:** err:brush.slot_not_found
- **Undo:** NoEntry (session state).
- **Surfaces:** UI: the lock toggles of the Parameters menu of the slot dropdown; MCP tool `brush_set_slot_lock`; CLI `eidovra brush set-slot-lock`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brush.slots_of(State), Slot)` | `err:brush.slot_not_found` | `AC-PXL-872.3` |
| 2 | `true` | `ok(brush.lock_state(State, Slot, Param, Locked), brush.slot_after_lock(State, Slot, Param, Locked), [])` | `AC-PXL-872.2` |

```noema brush.lock
def brush.slot_with_param :: brush_slot -> brush_param -> brush_slot -> brush_slot.
brush.slot_with_param(S, Param, From) :=
    case(Param,
         [ Brush() => BrushSlot(brush(From), colour(S), ink(S), extras(S)),
           Colour() => BrushSlot(brush(S), colour(From), ink(S), extras(S)),
           Ink() => BrushSlot(brush(S), colour(S), ink(From), extras(S)),
           Extras() => BrushSlot(brush(S), colour(S), ink(S), extras(From)) ]).

def brush.slot_after_lock :: app_state -> u8 -> brush_param -> bool -> brush_slot.
brush.slot_after_lock(State, Slot, Param, Locked) :=
    ( Locked -> ( brush.slot_locked(map.get(brush.slots_of(State), Slot), Param) -> map.get(brush.slots_of(State), Slot) ; brush.slot_with_param(map.get(brush.slots_of(State), Slot), Param, brush.live_param(State, Param)) )
    ; brush.slot_with_param(map.get(brush.slots_of(State), Slot), Param, BrushSlot(None(), None(), None(), None())) ).

def brush.lock_state :: app_state -> u8 -> brush_param -> bool -> app_state.
brush.lock_state(State, Slot, Param, Locked) :=
    tool.with_brush_session(State,
        BrushSession(transform(brush_session(tool(session(State)))),
            map.insert(brush.slots_of(State), Slot, brush.slot_after_lock(State, Slot, Param, Locked)))).
```

### cmd:brush.apply_slot — Select a slot

- **Satisfies:** REQ-PXL-872
- **Gating:** REQ-PXL-872
- **Effects:** none
- **Limits:** none
- **Payload:** `ApplySlot { project: Id<Project>, slot: u8 }` (`project` is the library a `Library` brush of the slot is looked up in, as in `cmd:tool.set_settings`)
- **Result:** `ToolSettings`, the settings of the active tool after the change.
- **Errors:** err:brush.slot_not_found, err:brush.not_found
- **Undo:** NoEntry (session state).
- **Surfaces:** UI: a click on a slot of the brush bar; MCP tool `brush_apply_slot`; CLI `eidovra brush apply-slot`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brush.slots_of(State), Slot)` | `err:brush.slot_not_found` | `AC-PXL-872.3` |
| 2 | `brush.slot_names_missing_brush(State, Project, map.get(brush.slots_of(State), Slot))` | `err:brush.not_found` | `AC-PXL-872.4` |
| 3 | `true` | `ok(brush.applied_state(State, Slot), tool.active_settings(brush.applied_state(State, Slot)), [])` | `AC-PXL-872.1`, `AC-PXL-872.4` |

`brush.slot_names_missing_brush` holds when the slot's `Brush` parameter is locked, names a `Library` brush that is absent from `Project`, and the active tool takes a brush. `brush.applied_state` follows rule 4 of this section.

### cmd:brush.delete_slot — Delete a slot

- **Satisfies:** REQ-PXL-872
- **Gating:** REQ-PXL-872
- **Effects:** none
- **Limits:** none
- **Payload:** `DeleteSlot { slot: u8 }`
- **Result:** `unit`
- **Errors:** err:brush.slot_not_found
- **Undo:** NoEntry (session state).
- **Surfaces:** UI: the slot dropdown; MCP tool `brush_delete_slot`; CLI `eidovra brush delete-slot`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(brush.slots_of(State), Slot)` | `err:brush.slot_not_found` | `AC-PXL-872.3` |
| 2 | `true` | `ok(brush.slot_removed_state(State, Slot), unit, [])` | `AC-PXL-872.3` |

### qry:brush.slots — List the slots

- **Satisfies:** REQ-PXL-872
- **Gating:** REQ-PXL-872
- **Limits:** none
- **Parameters:** `{}`
- **Result:** the slots in key order, each `(u8, BrushSlot)`; the lock of a parameter is the `Some` of its field.
- **Errors:** none
- **Surfaces:** UI: the brush bar; MCP tool `brush_slots`; CLI `eidovra brush slots`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(map.entries(brush.slots_of(State)))` | `AC-PXL-872.1` |

## 4. The space-key brush transform (REQ-PXL-873)

`BrushSession.transform` is the transform of the active custom brush (a Silhouette or Pattern body, `Library` source; a built-in brush is symmetric under every element and is not transformed). It applies where the stroke payload is built: the boundary resolves a library brush body into `StrokeInput.brush_body` (`tools/stroke-model.md` §2), and `brush_body` is the body with the transform applied by `brush.transformed_body`. The stroke model, the stamp and the payload shape do not change: a stroke is still replayable from its payload alone.

```noema brush.transform
def brush.transform_identity :: brush_transform.
brush.transform_identity := BrushTransform(false, false, false).

def brush.transform_apply :: brush_transform_op -> brush_transform -> brush_transform.
brush.transform_apply(Op, T) :=
    case(Op,
         [ FlipX() => BrushTransform(diagonal(T), (\+ flip_x(T)), flip_y(T)),
           FlipY() => BrushTransform(diagonal(T), flip_x(T), (\+ flip_y(T))),
           FlipDiagonal() => BrushTransform((\+ diagonal(T)), flip_y(T), flip_x(T)),
           Rotate90Cw() => BrushTransform((\+ diagonal(T)), (\+ flip_y(T)), flip_x(T)),
           Reset() => brush.transform_identity ]).
```

The three flag bits of `BrushTransform` are composed after the previous transform: a flip toggles the flag of its axis (the flags act after the diagonal, `tilemaps/tilesets.md` §3.1), `FlipDiagonal` is the transpose (it toggles `diagonal` and exchanges the two flip flags), and `Rotate90Cw` is the transpose followed by `FlipX`, a quarter turn clockwise as the pixel editor menu definition names it.

Rules:

1. **Body.** For a Silhouette body of `width` by `height`, and for a Pattern body (its pixels), the transformed image is the image of `tile.transformed(image, diagonal, flip_x, flip_y)` (`tilemaps/tilesets.md` §3.1). With `diagonal` the transformed width is the old height and the transformed height the old width. The anchor of the result is `(floor(w' / 2), floor(h' / 2))`; the tint and the Pattern `origin` are unchanged. A Pattern brush with `Source` alignment keeps `origin` as the canvas position of the original corner, so the alignment (`brushes.md` §3.7) uses the transformed width and height.
2. **Reset.** `cmd:brush.set_active` sets the transform to the identity when the brush source changes, `cmd:brush.apply_slot` replaces it with the saved one, and `cmd:brush.delete` of the active brush resets it with the settings (`brushes.md` AC-PXL-045.4).
3. **Tiles.** With the tilemap edit mode `DrawTiles` (`tilemaps/tilesets.md` §4.1), a tile placed by the pointer carries `diagonal`, `flip_x` and `flip_y` equal to the three flags of `BrushSession.transform` in the cell it writes; a transform with `diagonal` on a tilemap whose tileset is not square is refused by `cmd:brush.transform` with `err:tilemap.non_square_transform`, and the transform is unchanged.
4. **The gesture.** While the pointer is over the canvas, Space is held and no other tool switch is in progress, a press of X or H sends `FlipX`, Y or V sends `FlipY`, D sends `FlipDiagonal`, and R sends `Rotate90Cw`. Space keeps its meaning of the temporary Hand (`shortcuts/index.md` §3.1; the pan is not interrupted); the letter does not select the tool bound to it. The gesture is a fixed viewport gesture and not a keymap chord: Space stays a hold key and never a chord modifier (`shortcuts/index.md` §1; `tilemaps/tilesets.md` §4.3). Decided by the owner 2026-12-12 as recommended: it stays a fixed, non-rebindable viewport gesture; the rebindable form (a keymap context with a hold-plus-key grammar) is not specified.
5. **Display.** The brush preview (REQ-PXL-877) and the stamp show the transformed body.

### cmd:brush.transform — Flip or rotate the active custom brush

- **Satisfies:** REQ-PXL-873
- **Gating:** REQ-PXL-873
- **Effects:** none
- **Limits:** none
- **Payload:** `Transform { op: BrushTransformOp }`
- **Result:** `BrushTransform`, the stored transform after the change.
- **Errors:** err:tilemap.non_square_transform
- **Undo:** NoEntry (session state).
- **Surfaces:** UI: the gesture of rule 4 and the transform buttons of the brush options; MCP tool `brush_transform`; CLI `eidovra brush transform`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `brush.tiles_transform_non_square(State, brush.transform_apply(Op, transform(brush_session(tool(session(State))))))` | `err:tilemap.non_square_transform` | `AC-PXL-873.3` |
| 2 | `true` | `ok(brush.transform_state(State, Op), brush.transform_apply(Op, transform(brush_session(tool(session(State))))), [])` | `AC-PXL-873.1`, `AC-PXL-873.2` |

`brush.tiles_transform_non_square(State, T)` holds when the tilemap edit mode is `DrawTiles`, the active layer is a tilemap layer whose tileset has a tile width different from its tile height, and `diagonal(T)` is true.

## 5. Requirements

### REQ-PXL-872 — Brush slots, saved parameters and locks

- **Statement:** `cmd:brush.save_slot` saves the live brush, colour, ink and extras into a new slot or into the unlocked parameters of a slot; `cmd:brush.set_slot_lock` locks and unlocks a parameter; `cmd:brush.apply_slot` restores the locked parameters; `cmd:brush.delete_slot` and `qry:brush.slots` complete the set; all by §3.
- **Priority:** should

#### AC-PXL-872.1 — New slot, listing and selection

- **Criterion:** From 500 generated session states, `cmd:brush.save_slot` with no slot creates a slot at the lowest free key whose four parameters equal the four live parameters (`brush.live_param`), `qry:brush.slots` lists it in key order, and `cmd:brush.apply_slot` on a slot saved from a state, applied to a state that differs in any live parameter, makes every locked parameter of the live settings equal the saved one, leaves the live value of every unlocked parameter, never changes `pixel_perfect` of a tool other than Pencil and Eraser, and never changes the live `pixel_perfect` at save. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_slot_case,
        holds(brush.slots_of(brush.saved_state(state(C), None())) == map.insert(brush.slots_of(state(C)), brush.lowest_free_key(brush.slots_of(state(C))), brush.slot_new(state(C))))
        & holds(tool.active_settings(brush.saved_state(state(C), None())) == tool.active_settings(state(C)))
        & holds(brush.applied_locked_equal(brush.applied_state(state(C), slot(C)), map.get(brush.slots_of(state(C)), slot(C))))
        & holds(brush.applied_unlocked_unchanged(state(C), brush.applied_state(state(C), slot(C)), map.get(brush.slots_of(state(C)), slot(C))))).
evidence := sampled(gen.BrushSlotCase, 500).
```

#### AC-PXL-872.2 — The overwrite flow and locks

- **Criterion:** From 500 generated slots, Save Brush Here on a slot replaces exactly the unlocked parameters by their live values and keeps the locked ones, afterwards all four are locked; a slot with all four locked returns err:brush.slot_all_locked and is unchanged; locking an unlocked parameter saves its live value, locking a locked one changes nothing, and unlocking drops the value; unlocking one parameter and saving replaces that parameter and no other. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_slot_case,
        (holds(brush.slot_all_locked(map.get(brush.slots_of(state(C)), slot(C))) == false)
         => (holds(brush.slot_all_locked(map.get(brush.slots_of(brush.saved_state(state(C), Some(slot(C)))), slot(C))))
             & holds(brush.locked_params_kept(map.get(brush.slots_of(state(C)), slot(C)), map.get(brush.slots_of(brush.saved_state(state(C), Some(slot(C)))), slot(C))))
             & holds(brush.unlocked_params_live(state(C), map.get(brush.slots_of(state(C)), slot(C)), map.get(brush.slots_of(brush.saved_state(state(C), Some(slot(C)))), slot(C))))))
        & (holds(brush.slot_all_locked(map.get(brush.slots_of(state(C)), slot(C))))
           => holds(cmd:brush.save_slot(Some(slot(C)), state(C)) == Err("brush.slot_all_locked")))).
evidence := sampled(gen.BrushSlotCase, 500).
```

#### AC-PXL-872.3 — Errors

- **Criterion:** An unknown slot key returns err:brush.slot_not_found from `save_slot`, `set_slot_lock`, `apply_slot` and `delete_slot`, a 65th new slot returns err:brush.slot_full, a `delete_slot` removes only its own key, and no slot command adds a history entry or changes a document hash (200 of 200 generated sessions).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "sessions with 0 to 64 slots and a document")].
do := [cmd:brush.save_slot(unknown_key), cmd:brush.set_slot_lock(unknown_key), cmd:brush.apply_slot(unknown_key), cmd:brush.delete_slot(unknown_key), cmd:brush.save_slot(new_when_full), cmd:brush.delete_slot(existing_key)].
expect := [errors == ["brush.slot_not_found", "brush.slot_not_found", "brush.slot_not_found", "brush.slot_not_found", "brush.slot_full"], other_keys_unchanged == true, history_length_unchanged == true, document_hash_unchanged == true].
```

#### AC-PXL-872.5 — The slots persist in the user preferences

- **Criterion:** From 200 generated slot maps of 0 to 64 slots, writing the preference `brush.slots` and loading it in a fresh session gives an equal `slots` map (every locked and unlocked parameter of every slot); the written object lists the keys in ascending order; a member with the key "64", a member that does not parse and a 65th member are dropped on load without refusing the file; loading with no `brush.slots` gives the empty map; and no document hash, history entry or revision changes by a slot command. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_brush_slot_prefs_case,
        holds(brush.slots_loaded(brush.slots_written(slots(C))) == brush.slots_valid_part(slots(C)))
        & holds(brush.slots_keys_ascending(brush.slots_written(slots(C))))).
evidence := sampled(gen.BrushSlotPrefs, 200).
```

#### AC-PXL-872.4 — A slot that names a deleted library brush

- **Criterion:** After `cmd:brush.delete` of a library brush that a locked `Brush` parameter of a slot names, `cmd:brush.apply_slot` returns err:brush.not_found and changes nothing, `qry:brush.slots` still lists the slot, and the slot's other parameters can be applied after the `Brush` parameter is unlocked (200 of 200 generated sessions).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "sessions with a slot that names a library brush")].
do := [cmd:brush.delete(library_brush), cmd:brush.apply_slot(slot), cmd:brush.set_slot_lock(slot, "Brush", false), cmd:brush.apply_slot(slot)].
expect := [first_apply == "brush.not_found", state_after_first_apply == state_before, slot_still_listed == true, second_apply_ok == true].
```

### REQ-PXL-873 — The space-key brush transform

- **Statement:** `cmd:brush.transform` flips, transposes and rotates the active custom brush by the eight-element group of `BrushTransform`, the stroke payload carries the transformed body, DrawTiles gestures carry the flags into the tile cells, and the viewport gesture of §4 rule 4 sends the command.
- **Priority:** should

#### AC-PXL-873.1 — The group

- **Criterion:** For each of the 8 elements and each of the 4 operations other than Reset, `brush.transform_apply` gives the element of the group whose action on a generated image equals the operation applied to the image of the previous element (flip horizontally, vertically, transpose, rotate 90 degrees clockwise); two equal flips give the previous element; four `Rotate90Cw` give the previous element; `Reset` gives the identity. Zero differences over 8 by 5 elements and 500 generated images.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_brush_transform, all(Op, brush_transform_op, all(I, pxl_brush_image,
        holds(Op == Reset() or tile.transformed(I, diagonal(brush.transform_apply(Op, T)), flip_x(brush.transform_apply(Op, T)), flip_y(brush.transform_apply(Op, T)))
                 == brush.op_image(Op, tile.transformed(I, diagonal(T), flip_x(T), flip_y(T)))))))
    & all(T, pxl_brush_transform, holds(brush.transform_apply(Reset(), T) == brush.transform_identity)).
evidence := [sampled(gen.BrushTransformCase, 500), sampled(gen.BrushTransformCase, 500)].
```

#### AC-PXL-873.2 — The transformed body and the stroke

- **Criterion:** For 500 generated Silhouette and Pattern library brushes and every element of the group, `brush.transformed_body` has the image of `tile.transformed`, swaps width and height exactly when `diagonal` is set, has the anchor `(floor(w' / 2), floor(h' / 2))`, keeps tint and origin, and a stroke built from the library brush with the transform has `brush_body` equal to the transformed body; with the identity the payload equals the payload without a transform. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, pxl_library_brush, all(T, pxl_brush_transform,
        holds(tile.image_of_body(brush.transformed_body(B, T)) == tile.transformed(tile.image_of_body(B), diagonal(T), flip_x(T), flip_y(T)))
        & holds(brush.body_width(brush.transformed_body(B, T)) == ( diagonal(T) -> brush.body_height(B) ; brush.body_width(B) ))
        & holds(brush.body_anchor(brush.transformed_body(B, T)) == (brush.body_width(brush.transformed_body(B, T)) / 2, brush.body_height(brush.transformed_body(B, T)) / 2))
        & (holds(T == brush.transform_identity) => holds(brush.transformed_body(B, T) == B)))).
evidence := sampled(gen.BrushTransformCase, 500).
```

#### AC-PXL-873.3 — Tiles, the gesture and the refusal

- **Criterion:** In `DrawTiles` mode a tile placed with a transform carries the same three flags; `cmd:brush.transform` returns err:tilemap.non_square_transform for a result with `diagonal` on a non-square tileset and leaves the transform unchanged, and succeeds for flips on any tileset; the gesture sends exactly one command per letter press while Space is held (X, H, Y, V, D, R), pans and switches no tool, and with Space not held the letters keep their keymap meaning. Zero differences in 200 of 200 generated sessions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(200, "sessions with a custom brush selected, square and non-square tilesets, DrawTiles on and off")].
do := [hold("Space"), press("X"), press("H"), press("Y"), press("V"), press("D"), press("R"), release("Space"), press("R")].
expect := [commands_with_space == 6, command_of_each == "cmd:brush.transform", tool_unchanged_during_gesture == true, commands_without_space == 0, placed_tile_flags == transform_flags, diagonal_on_non_square == "tilemap.non_square_transform"].
```

## 6. Tests

### TEST-PXL-872 — Verification of brush slots

- **Verifies:** AC-PXL-872.1, AC-PXL-872.2, AC-PXL-872.3, AC-PXL-872.4, AC-PXL-872.5
- **Method:** property tests of the save, lock and apply functions; unit tests of the errors, of the deleted-brush case and of the preference round trip.

### TEST-PXL-873 — Verification of the brush transform

- **Verifies:** AC-PXL-873.1, AC-PXL-873.2, AC-PXL-873.3
- **Method:** property check of the group over all elements and operations, property test of the transformed body and the payload, UI interaction test of the gesture and the tile flags.

## Generated cases of the criteria

### type:PxlBrushSlotPrefsCase

- **Owner:** PXL

```rust
pub struct PxlBrushSlotPrefsCase { pub slots: OrdMap<u8, BrushSlot>, pub extra: Vec<(String, String)> }   // extra: members with bad keys or bad values, to be dropped on load
```

### type:PxlBrushSlotCase

- **Owner:** PXL

```rust
pub struct PxlBrushSlotCase { pub state: AppState, pub slot: u8 }
```

### type:PxlBrushTransform

- **Owner:** PXL

One of the eight elements of the group.

```rust
pub struct PxlBrushTransform(pub BrushTransform);
```

### type:PxlBrushImage

- **Owner:** PXL

A generated image of 1 to 16 pixels per side.

```rust
pub struct PxlBrushImage(pub PixelBuffer);
```

### type:PxlLibraryBrush

- **Owner:** PXL

A generated Silhouette or Pattern body.

```rust
pub struct PxlLibraryBrush(pub BrushBody);
```
