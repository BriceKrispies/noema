# Selection drop mode (Opaque or Transparent) and the action modifiers

Owner: PXL (Part B). Identifiers: REQ-PXL-858 to REQ-PXL-863 and TEST-PXL-856 to TEST-PXL-861. Decisions: ADR-1193 and ADR-1194.
The commands are in the `tool` and `transform` namespaces (contracts §9.1). The settings value they read is `ToolState.drop` (`colour.md` §3), the transform write rule they change is
`transform/transform.md` §4.2, the key meanings they extend are those of `tools/navigation-picking.md` §5, and the combine rule is `state.md` §3.2.

Sources, fetched 2026-12-12. The pixel editor Context Bar page (https://www.pixel-editor.org/docs/context-bar/) lists, for the selection tools, a transparent colour and a choice whether that colour is opaque or transparent. The Move Selection page
(https://pixel-editor.org/docs/move-selection/) says that selected pixels are moved by dragging or with the arrow keys, that the area left behind is filled with the background colour when the pixels come from the Background layer and is transparent when they come from a transparent
layer, and that the context bar then shows the position, size, rotation and skew; it does not describe the two modes. The Preferences page (https://pixel-editor.org/docs/preferences/, Selection section) lists "Adjust opaque/transparent mode automatically": when a selection
is moved over a layer, the mode changes to suit that layer (a transparent layer gives the transparent mode). The Selecting page (https://www.pixel-editor.org/docs/selecting/) gives the combine modifiers: Shift adds, Alt with Shift or a right-button drag subtracts, Ctrl with Shift
intersects, and says that they can be changed under Edit, Keyboard Shortcuts, Action Modifiers. The Keyboard Shortcuts page (https://www.pixel-editor.org/docs/keyboard-shortcuts/, Action Modifiers) lists the default keys of the translating, scaling and rotating of a selection and of
Auto Select Layer (§4 below). Where these pages are silent, the file says so and records an Eidovra decision.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-858 | Selection drop mode: Opaque or Transparent, the transparent colour and the automatic choice |
| Requirement | REQ-PXL-859 | Moving and transforming a lifted selection with the drop mode, including copy and the Background clear |
| Requirement | REQ-PXL-860 | Selection combine modifiers: Add, Subtract, Intersect |
| Requirement | REQ-PXL-861 | The press resolution rule: combine chords against the Alt, Ctrl and Space tool switches |
| Requirement | REQ-PXL-862 | Translating a selection: snap to grid, lock axis, copy, fine |
| Requirement | REQ-PXL-863 | Scaling and rotating a selection: aspect ratio, from centre, fine, angle snap |
| Command | cmd:prefs.modifier_bind | Store or remove a user override of one action modifier (§4A) |
| Command | cmd:tool.set_drop | Set the session drop mode |
| Command | cmd:transform.move_drop | Move the scoped content and mask with a drop mode, optionally keeping the source |
| Command | cmd:transform.apply_drop | Free transform with a drop mode, optionally keeping the source |
| Type | type:DropMode, type:SelectionDrop, type:HeldModifiers, type:PressTarget, type:PressMeaning, type:ModifierAction, type:ModifierBinding | the types of this file |

## 2. Types and the session value

### type:DropMode

- **Owner:** PXL

```rust
pub enum DropMode { Opaque, Transparent }
```

`Opaque`: every pixel of the lifted content is written to the destination. `Transparent`: a pixel of the lifted content that equals the transparent colour is not written; the destination keeps the value it had.

### type:SelectionDrop

- **Owner:** PXL

```rust
pub struct SelectionDrop {
    pub mode: DropMode,
    pub transparent: Option<PixelValue>,   // the transparent colour; None: the transparent value of the sprite's mode
    pub auto: bool,                        // choose the mode by the layer type (the preference "Adjust opaque/transparent mode automatically")
}
```

`transparent = None` means the value that is transparent in the target sprite's mode: an `Rgba` pixel with alpha 0 (the colour channels do not matter), a `Gray` pixel with alpha 0, an `Indexed` pixel with the sprite's transparent index. `transparent = Some(c)` means exactly the value `c` (all channels, or the index), which the boundary converts to the sprite's mode (ADR-0453) and which is a mask colour in the sense of the Context Bar page. The default value is `SelectionDrop { Transparent, None, true }` (`colour.md` §4): the pixel editor page does not state a default; automatic choice on and the transparent mode are an Eidovra decision (ADR-1193), taken because the Preferences page presents the automatic mode as an option that moves the mode to the layer and the usual lifted selection of a transparent layer is transparent.

The effective mode of a drop onto the layer `L`, `drop.effective_mode(Drop, L)`, is the stored `mode` when `auto` is `false`; when `auto` is `true` it is `Opaque` for a layer with the Background flag and `Transparent` for every other layer (the Preferences page: the mode follows the layer; the Background layer has no transparency to keep).

### type:HeldModifiers

- **Owner:** PXL

```rust
pub struct HeldModifiers { pub shift: bool, pub alt: bool, pub ctrl: bool, pub space: bool }   // Ctrl is Cmd on macOS (Mod)
```

### type:PressTarget

- **Owner:** PXL

```rust
pub enum PressTarget { OutsideMask, InsideMask }   // the press cell is outside, or inside, the current selection mask; OutsideMask when there is no mask
```

### type:PressMeaning

- **Owner:** PXL

```rust
pub enum PressMeaning {
    Plain,                       // no special meaning: the tool's own gesture with the combine mode Replace
    Combine(MaskCombine),        // a selection gesture with that combine mode
    TemporaryTool(ToolId),       // the temporary switch of tools/navigation-picking.md §5.2
    CopyTranslate,               // translate the selected content and keep the source
    StraightLine { snap: bool }, // a straight line from the last drawing point; snap is the Ctrl angle snap (classic-gaps/action-modifiers.md §3)
}
```

### type:ModifierBinding

- **Owner:** PXL

The stored override of one action modifier (§4A).

```rust
pub struct ModifierBinding { pub action: ModifierAction, pub held: HeldModifiers }   // held.space is always false
```

### type:ModifierAction

- **Owner:** PXL

The actions that the pixel editor Action Modifiers page lists and that this file maps (§4).

```rust
pub enum ModifierAction {
    AddSelection, SubtractSelection, IntersectSelection,
    AutoSelectLayer,
    TranslateSnapToGrid, TranslateLockAxis, TranslateCopySelection, TranslateFine,
    ScaleMaintainAspectRatio, ScaleFromCenter, ScaleFine,
    RotateAngleSnap,
    LeftMouseButton, RightMouseButton,
}
```

### ToolCommand addition

`ToolCommand` (`colour.md` §6) gains the variant `SetDrop { drop: SelectionDrop }`, after `SetTiledMode`.

### cmd:tool.set_drop — Set the session drop mode

- **Satisfies:** REQ-PXL-858
- **Gating:** REQ-PXL-858
- **Effects:** none
- **Limits:** none
- **Payload:** `{ drop: SelectionDrop }`. The value replaces `ToolState.drop`.
- **Result:** `ToolState` after the change.
- **Errors:** none
- **Undo:** Not undoable (session state). It changes no tool setting, no colour, no symmetry and no document.
- **Surfaces:** The options bar of the Rectangular Marquee, Lasso, Magic Wand and Move tools (the drop mode button and the transparent colour swatch); MCP tool `tool.set_drop`; CLI `eidovra tool set-drop --input <file.json>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(tool.drop_state(State, Drop), tool.state_of(tool.drop_state(State, Drop)), [])` | `REQ-PXL-858`, `AC-PXL-858.1` |

The colour is not checked against a sprite here: a session value belongs to no sprite. It is checked when a drop uses it (`err:transform.drop_colour_mismatch`, §3). `tool.drop_state` replaces the `drop` of the `ToolState` and nothing else.

```noema tool.drop
def tool_state.with_drop :: tool_state -> selection_drop -> tool_state.
tool_state.with_drop(T, Value) := ToolState(active(T), previous(T), symmetry(T), Value).

def tool.drop_state :: app_state -> selection_drop -> app_state.
tool.drop_state(S, Drop) := app_state.with_session(S, session_state.with_tool(session(S), tool_state.with_drop(tool(session(S)), Drop))).

def drop.effective_mode :: selection_drop -> bool -> drop_mode.
drop.effective_mode(Drop, IsBackground) :=
    ( auto(Drop) -> ( IsBackground -> Opaque() ; Transparent() ) ; mode(Drop) ).

def drop.is_skipped :: drop_mode -> option(pixel_value) -> color_mode -> pixel_value -> bool.
drop.is_skipped(Mode, Colour, SpriteMode, V) :=
    case(Mode, [ Opaque() => false
               , Transparent() => case(Colour, [ None() => ras.is_transparent_value(V)
                                               , Some(C) => V == C ]) ]).
```

## 3. The lifted selection with a drop mode (REQ-PXL-858, REQ-PXL-859)

`cmd:transform.move` and `cmd:transform.apply` (`transform/transform.md` §5) write every sampled pixel of the destination: they are the Opaque drop with a copy of the source removed. The two commands below add what the Context Bar and Move Selection pages describe, and are the commands that the Move tool, the marquee handles and the free transform send for a lifted selection (`selection/drop-and-modifiers.md` §5). Their write rule is the rule of `transform/transform.md` §4.2 with these changes, and no other:

1. **Clear (step 1).** When `copy` is `true` nothing is cleared: the source stays. When `copy` is `false` every stored pixel of the cel is set to the clear value: the transparent value of the mode, except on a layer with the Background flag, where it is the `background` colour of the payload (the Move Selection page: the area left behind on the Background layer is the background colour). `background` is the session background colour converted to the sprite's mode by the boundary (ADR-0453), and is ignored for a layer without the Background flag.
2. **Write (step 4).** A destination pixel inside the canvas receives its sampled value, except that a sampled value for which `drop.is_skipped` holds is not written and the destination keeps the value it has after step 1. The mode is `drop.effective_mode(Drop, layer is Background)`, per cel. In `Opaque` mode `drop.is_skipped` is `false` everywhere.
3. **Cel update (step 5).** When `copy` is `true` the stored region of the cel after the command is the union of its stored region before and the part of `D_c` inside the canvas, because the source stays. The origin and size follow from that union.
4. **Mask (§4.3).** The mask moves or transforms as in `cmd:transform.move` and `cmd:transform.apply`, also when `copy` is `true` (the selection follows the moved copy).

With `copy = false` and an effective mode of `Opaque` on a layer without the Background flag, `cmd:transform.move_drop` equals `cmd:transform.move` and `cmd:transform.apply_drop` equals `cmd:transform.apply` with the same scope and operations, exactly (INV-PXL-204 extends to them; AC-PXL-859.1). The Move Selection page does not describe the modes or the copy; the rules above are Eidovra decisions (ADR-1193), the Opaque rule being the existing write rule.

### TransformCommand additions

`TransformCommand` (`transform/transform.md` §5) gains the variants

```rust
MoveDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, dx: i32, dy: i32, drop: SelectionDrop, copy: bool, background: PixelValue },
ApplyDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod, drop: SelectionDrop, copy: bool, background: PixelValue },
```

after `RotateQuarter`.

### cmd:transform.move_drop — Move the scoped content and mask with a drop mode

- **Satisfies:** REQ-PXL-858, REQ-PXL-859
- **Gating:** REQ-PXL-230, REQ-PXL-231, REQ-PXL-236, REQ-PXL-237, REQ-PXL-858, REQ-PXL-859
- **Effects:** none
- **Limits:** limit.translate_max, limit.dest_side_max, limit.dest_area_max
- **Payload:** `MoveContentDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, dx: i32, dy: i32, drop: SelectionDrop, copy: bool, background: PixelValue }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`).
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable, err:transform.derived_layer, err:transform.translate_out_of_range, err:transform.result_too_large, err:transform.work_limit_exceeded, err:transform.drop_colour_mismatch
- **Undo:** Undoable, one entry covering every changed cel and the mask.
- **Surfaces:** The Move tool drag inside the selection mask, and the arrow keys with a selection (commit on release or key press); MCP tool `transform_move_drop`; CLI `eidovra transform move-drop --input <file.json>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope)` | `err:transform.target_not_found` | `REQ-PXL-230` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `abs(Dx) > limit.translate_max or abs(Dy) > limit.translate_max` | `err:transform.translate_out_of_range` | `AC-PXL-231.5` |
| 6 | `move_dest_side(State, Document, Sprite, Scope, Dx, Dy) > limit.dest_side_max or move_dest_area(State, Document, Sprite, Scope, Dx, Dy) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-231` |
| 7 | `command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `ADR-1063` |
| 8 | `drop.colour_mismatch(State, Document, Sprite, Drop, Background)` | `err:transform.drop_colour_mismatch` | `REQ-PXL-858`, `AC-PXL-859.3` |
| 9 | `true` | `ok(drop.moved_state(State, Document, Sprite, Scope, Dx, Dy, Drop, Copy, Background), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-859`, `AC-PXL-859.1` |

The rows 1 to 7 are those of `cmd:transform.move` in the same order. `drop.colour_mismatch` holds when the transparent colour of `Drop` (when `Some`) or `Background` is not a value of the sprite's colour mode, or is an index past the palette that is not the transparent index (the rule of `colour.index_valid`, `colour.md` §6). A refusal changes nothing.

### cmd:transform.apply_drop — Free transform with a drop mode

- **Satisfies:** REQ-PXL-858, REQ-PXL-859
- **Gating:** REQ-PXL-231, REQ-PXL-232, REQ-PXL-235, REQ-PXL-237, REQ-PXL-858, REQ-PXL-859
- **Effects:** none
- **Limits:** limit.pivot_max, limit.scale_max, limit.skew_max, limit.translate_max, limit.ops_max, limit.dest_side_max, limit.dest_area_max, limit.rotsprite_side_max, limit.rotsprite_cels_max
- **Payload:** `ApplyTransformDrop { document: Id<Document>, sprite: Id<Sprite>, scope: OpScope, pivot: Vec2, ops: Vec<TransformOp>, method: ResampleMethod, drop: SelectionDrop, copy: bool, background: PixelValue }`.
- **Result:** `ScopeReceipt` (`CommandReceipt::Transform`).
- **Errors:** err:transform.target_not_found, err:transform.layer_locked, err:transform.layer_not_paintable, err:transform.derived_layer, err:transform.invalid_pivot, err:transform.invalid_matrix, err:transform.scale_out_of_range, err:transform.skew_out_of_range, err:transform.translate_out_of_range, err:transform.too_many_ops, err:transform.singular, err:transform.result_too_large, err:transform.work_limit_exceeded, err:transform.drop_colour_mismatch
- **Undo:** Undoable, one entry covering every changed cel and the mask.
- **Surfaces:** The selection handles of the Move tool and Edit > Transform (the commit of a lifted selection, when the drop mode is not the plain Opaque transform); MCP tool `transform_apply_drop`; CLI `eidovra transform apply-drop --input <file.json>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scope_target_exists(State, Document, Sprite, Scope)` | `err:transform.target_not_found` | `REQ-PXL-230`, `REQ-PXL-231` |
| 2 | `scope_has_locked_layer(State, Document, Sprite, Scope)` | `err:transform.layer_locked` | `REQ-PXL-416` |
| 3 | `scope_has_tilemap_layer(State, Document, Sprite, Scope)` | `err:transform.layer_not_paintable` | `REQ-PXL-412` |
| 4 | `scope_has_derived_cel(State, Document, Sprite, Scope)` | `err:transform.derived_layer` | `ADR-0486` |
| 5 | `\+ finite_pivot(Pivot) or pivot_x(Pivot) > limit.pivot_max or pivot_x(Pivot) < 0 - limit.pivot_max or pivot_y(Pivot) > limit.pivot_max or pivot_y(Pivot) < 0 - limit.pivot_max` | `err:transform.invalid_pivot` | `REQ-PXL-232` |
| 6 | `\+ finite_ops(Ops)` | `err:transform.invalid_matrix` | `REQ-PXL-231`, `AC-PXL-231.5` |
| 7 | `scale_out_of_range(Ops, limit.scale_max)` | `err:transform.scale_out_of_range` | `REQ-PXL-231` |
| 8 | `skew_out_of_range(Ops, limit.skew_max)` | `err:transform.skew_out_of_range` | `REQ-PXL-231` |
| 9 | `translate_out_of_range(Ops, limit.translate_max)` | `err:transform.translate_out_of_range` | `AC-PXL-231.5` |
| 10 | `list_len(Ops) > limit.ops_max` | `err:transform.too_many_ops` | `REQ-PXL-231` |
| 11 | `abs(matrix_det(Ops, Pivot)) < 1e-12` | `err:transform.singular` | `REQ-PXL-231` |
| 12 | `dest_side(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_side_max or dest_area(State, Document, Sprite, Scope, Ops, Pivot) > limit.dest_area_max` | `err:transform.result_too_large` | `REQ-PXL-231` |
| 13 | `method_is_rotsprite(Method) and (rotsprite_cels(State, Document, Sprite, Scope) > limit.rotsprite_cels_max or rotsprite_side(State, Document, Sprite, Scope) > limit.rotsprite_side_max) or command_work_exceeded(State, Document, Sprite, Scope)` | `err:transform.work_limit_exceeded` | `AC-PXL-235.2`, `ADR-1063` |
| 14 | `drop.colour_mismatch(State, Document, Sprite, Drop, Background)` | `err:transform.drop_colour_mismatch` | `REQ-PXL-858`, `AC-PXL-859.3` |
| 15 | `true` | `ok(drop.applied_state(State, Document, Sprite, Scope, Ops, Pivot, Method, Drop, Copy, Background), transform.scope_receipt(State, Document, Sprite, Scope), [])` | `REQ-PXL-859`, `AC-PXL-859.1` |

Rows 1 to 13 are those of `cmd:transform.apply` in the same order. The write rule is the one of §3 above.

```noema drop.write
def drop.clear_value :: color_mode -> bool -> pixel_value -> pixel_value.
drop.clear_value(Mode, IsBackground, Background) :=
    ( IsBackground -> Background ; ras.transparent_value(Mode) ).

def drop.written :: selection_drop -> color_mode -> bool -> pixel_value -> pixel_value -> pixel_value.
drop.written(Drop, Mode, IsBackground, Sampled, Kept) :=
    ( drop.is_skipped(drop.effective_mode(Drop, IsBackground), transparent(Drop), Mode, Sampled) -> Kept ; Sampled ).
```

`Kept` is the value of the destination cell after step 1 (the cleared value, or the old value when `copy` is `true`).

## 4. The action modifiers (REQ-PXL-860 to REQ-PXL-863)

The table maps every Action Modifier of the pixel editor Keyboard Shortcuts page that concerns the selection and the Move tool. The keys are the pixel editor defaults; Alt, Ctrl and Shift are written as the keys (Ctrl is `Mod`, Cmd on macOS). The phase is the phase of `tools/navigation-picking.md` §5.1: **press** modifiers are read once at the press, **drag** modifiers on every sample of the drag.

| Action (`ModifierAction`) | Default | Phase | Gesture | Rule |
|---|---|---|---|---|
| `AddSelection` | `Shift` | press | the selection tools | §5, `state.md` §3.2 |
| `SubtractSelection` | `Alt+Shift`, or the secondary button | press | the selection tools | §5 |
| `IntersectSelection` | `Ctrl+Shift`, and (Eidovra extension kept from ADR-0018) the secondary button with `Shift` | press | the selection tools | §5 |
| `AutoSelectLayer` | `Ctrl` | press | the Move tool | `classic-gaps/tool-options.md` §5.1 |
| `TranslateSnapToGrid` | `Alt` | drag | translating a selection | §6 |
| `TranslateLockAxis` | `Shift` | drag | translating a selection, and a Move drag of cels | §6, `classic-gaps/tool-options.md` §5.2 |
| `TranslateCopySelection` | `Ctrl`, held at the press, before the drag | press | translating a selection | §5, §6 |
| `TranslateFine` | `Ctrl`, pressed after the drag has begun | drag | translating a selection | §6 |
| `ScaleMaintainAspectRatio` | `Shift` | drag | scaling a selection | §7 |
| `ScaleFromCenter` | `Alt` | drag | scaling a selection | §7 |
| `ScaleFine` | `Ctrl` | drag | scaling a selection | §7 |
| `RotateAngleSnap` | `Shift` | drag | rotating a selection | §7 |
| `LeftMouseButton`, `RightMouseButton` | none | press | every gesture | the key makes a press count as the primary or secondary button; unbound by default |

The Action Modifiers page also lists the freehand modifiers (Straight Line from Last Point `Shift`, Angle Snap from Last Point `Ctrl`) and the shape modifiers (Square Aspect `Shift`, Draw From Center `Ctrl`, Rotate Shape `Alt`, Move Origin `Space`); they are not selection gestures and are mapped in `classic-gaps/action-modifiers.md` (ADR-1245 to ADR-1247), which also applies the shape modifiers to the marquees. The page states that the keys of the table can be changed. Eidovra offers that: the defaults above are the fixed starting values, and the user rebinding is a persisted map described in §4A.

### 4A. Rebinding the action modifiers (REQ-PXL-861)

Decided by the owner 2026-12-12 as recommended (ADR-1194): rebinding is a persisted `ModifierAction` to held-modifier-set map in the keymap preference record, with the conflict check below. The record is the extension point of the keymap record of `shortcuts/index.md` §1.1 (`Keymap` gains the field `modifiers`).

`Keymap` (`shortcuts/index.md` §1.1) gains `pub modifiers: Vec<ModifierBinding>`; `type:ModifierBinding` is defined with the types of §2.

Stored form (conservative choice, reversible by dropping the field): `modifiers` holds only the overrides of the user, one record per action, sorted by the declaration order of `ModifierAction` in this file (`AddSelection` 0 to `RightMouseButton` 13); an action with no record has the default of §4. The record is written in the keymap preference record after the unbind records, and `cmd:prefs.reset` with scope `keymap` removes every `ModifierBinding`. `held` is a non-empty subset of {Shift, Alt, Ctrl} (a bit set `shift` 1, `alt` 2, `ctrl` 4 in the stored text, `Mod` for Ctrl): Space is never a chord modifier (`shortcuts/index.md` §1).

### cmd:prefs.modifier_bind — Store or remove an override of one action modifier

- **Satisfies:** REQ-PXL-861
- **Gating:** REQ-PXL-861
- **Effects:** none
- **Limits:** none
- **Payload:** `{ action: ModifierAction, held: Option<HeldModifiers> }`. `held: Some(h)` stores the override (and removes the record when `h` equals the default); `held: None` removes the record, which restores the default. Owned by PXL beside `cmd:prefs.keymap_bind`.
- **Result:** the `Keymap` after the change.
- **Errors:** err:keymap.modifier_invalid, err:keymap.modifier_conflict
- **Undo:** Not undoable (a preference).
- **Surfaces:** the Action Modifiers section of the keyboard shortcuts dialog; MCP tool `prefs_modifier_bind`; CLI `eidovra prefs modifier-bind --input <file.json>`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `modifier.request_invalid(Action, Held)` | `err:keymap.modifier_invalid` | `AC-PXL-861.4` |
| 2 | `modifier.conflict(modifier.keymap_with(State, Action, Held))` | `err:keymap.modifier_conflict` | `AC-PXL-861.4` |
| 3 | `true` | `ok(modifier.bound_state(State, Action, Held), modifier.keymap_with(State, Action, Held), [])` | `AC-PXL-861.4` |

`modifier.request_invalid` holds when `held` is `Some` and its set is empty or includes Space.

**Conflict check.** The effective map after the change is checked as a whole, and the change is refused when any rule fails:

1. Within one conflict group, no two actions have the same effective set. The groups are: the press group of the selection tools {`AddSelection`, `SubtractSelection`, `IntersectSelection`}; the press group of the Move tool {`AutoSelectLayer`, `TranslateCopySelection`}; the translate drag group {`TranslateSnapToGrid`, `TranslateLockAxis`, `TranslateFine`}; the scale drag group {`ScaleMaintainAspectRatio`, `ScaleFromCenter`, `ScaleFine`}; the rotate group {`RotateAngleSnap`}.
2. No effective set of the selection press group equals `{Alt}` or `{Ctrl}`, which §5 keeps as the temporary Eyedropper and Move, and none is empty. A set of that group that includes the set of another action of the group as a proper subset is refused, because the exact-chord rule of §5 is decided by equality of the held set (rule 8 of §5 stays "anything else").
3. The two press actions of the Move tool differ from the selection press group only by tool, so they may equal a selection set; `AutoSelectLayer` and `TranslateCopySelection` must differ from each other.

The press resolution rule of §5 is then read with the effective sets: in the rules of §5 the literal chords are the defaults of §4, and a rebound action replaces its own literal with its effective set (`modifier.effective`). The drag-phase actions read their effective sets on every sample, as in §4.

```noema modifier.rebind
def modifier.default_held :: modifier_action -> held_modifiers.
def modifier.override :: keymap -> modifier_action -> option(held_modifiers).
def modifier.effective :: keymap -> modifier_action -> held_modifiers.
modifier.effective(K, A) := case(modifier.override(K, A), [ Some(H) => H, None() => modifier.default_held(A) ]).

def modifier.group :: modifier_action -> int.
def modifier.conflict :: keymap -> bool.
modifier.conflict(K) :=
    exists(A, modifier_action, exists(B, modifier_action,
        (\+ (A == B)) and modifier.group(A) == modifier.group(B) and modifier.effective(K, A) == modifier.effective(K, B)
        and modifier.group(A) > 0)).
```

`modifier.group` is 1 for the selection press group, 2 for the Move press group, 3 for the translate drag group, 4 for the scale drag group, and 0 for the others (which have no conflict check among themselves).

## 5. The press resolution rule (REQ-PXL-860, REQ-PXL-861)

pixel editor gives Alt and Ctrl two jobs: a quick tool (the Eyedropper for Alt, the Move tool for Ctrl) and, with Shift, a selection combine mode. Eidovra's `tools/navigation-picking.md` §5.2 made Alt and Ctrl tool switches at every press, which left no room for `Alt+Shift` and `Ctrl+Shift`, and ADR-0018 resolved it by dropping those two chords. ADR-1194 supersedes ADR-0018 and resolves the conflict by this rule, which gives every held chord exactly one meaning:

**The exact-chord rule for the selection tools.** When the active tool is the Rectangular Marquee, the Elliptical Marquee, the Lasso, the Polygonal Lasso or the Magic Wand (the five selection tools; ADR-1181 added the Elliptical Marquee and the Polygonal Lasso after ADR-1194, and pixel editor gives all five the same chords), the meaning of a press is decided from the whole set of held modifiers and the button, in this order, and the first line that matches decides:

1. `Space` held: `TemporaryTool(Hand)`, with any other modifier.
2. Primary button with exactly `Shift` and `Alt`: `Combine(Subtract)`.
3. Primary button with exactly `Shift` and `Ctrl`: `Combine(Intersect)`.
4. Primary button with exactly `Shift`: `Combine(Add)`.
5. Secondary button, with `Alt` and `Ctrl` not held: `Combine(Intersect)` when `Shift` is held, otherwise `Combine(Subtract)`.
6. Exactly `Alt`: `TemporaryTool(Eyedropper)`.
7. Exactly `Ctrl`: `TemporaryTool(Move)`.
8. Anything else (no modifier, `Alt` and `Ctrl` together, any chord that includes all of Shift, Alt and Ctrl): `Plain`.

A tool switch of §5.2 of `tools/navigation-picking.md` therefore applies to a selection tool only when its modifier is held **alone**, and a chord that includes `Shift` is never a switch (§5.2 already says Shift is never a switch). For every other tool §5.2 is unchanged: `Alt` alone or with other modifiers is the temporary Eyedropper, `Space` the temporary Hand, `Ctrl` the temporary Move except on the four rectangle and ellipse tools, and the combine modes do not exist (they are meaningless without a selection tool).

**The Move tool and a press inside the mask.** When the active tool is Move (reached by key, so Ctrl starts no switch, `navigation-picking.md` §5.2), the press is `CopyTranslate` when exactly `Ctrl` is held and the press cell is inside the current mask (the pixel editor Copy Selection modifier: Ctrl pressed before moving); otherwise `Plain`. A press with the Ctrl temporary switch from another tool is `TemporaryTool(Move)` and never a copy: Copy Selection needs the Move tool to be the active tool already.

**Drag-phase modifiers.** The press decides the gesture. The drag-phase modifiers of §4 (`Alt` snap, `Shift` lock axis and aspect ratio, `Ctrl` fine, `Alt` scale from centre, `Shift` angle snap) are read on every sample after the press and do not start a tool switch (`navigation-picking.md` §5.1: a tool-switch modifier pressed during a drag has no effect until the next press). A modifier that the press consumed as a switch or a combine chord is not read again as a drag modifier in the same gesture; the same key held for the whole gesture is therefore a combine chord or a switch at the press and nothing afterwards. This is how `Alt` is the Eyedropper at a press and the snap to grid during a translating drag, and `Ctrl` is the Move tool at a press and the fine translation during a drag.

```noema modifier.press
def modifier.exactly :: held_modifiers -> bool -> bool -> bool -> bool.
modifier.exactly(H, Shift, Alt, Ctrl) := shift(H) == Shift and alt(H) == Alt and ctrl(H) == Ctrl.

def modifier.is_selection_tool :: tool_id -> bool.
modifier.is_selection_tool(T) := ( T == RectangularMarquee() or T == EllipticalMarquee() or T == Lasso() or T == PolygonalLasso() or T == MagicWand() ).

def modifier.press_selection :: held_modifiers -> pointer_button -> press_meaning.
modifier.press_selection(H, B) :=
    ( space(H) -> TemporaryTool(Hand())
    ; B == Primary() and modifier.exactly(H, true, true, false) -> Combine(Subtract())
    ; B == Primary() and modifier.exactly(H, true, false, true) -> Combine(Intersect())
    ; B == Primary() and modifier.exactly(H, true, false, false) -> Combine(Add())
    ; B == Secondary() and (\+ alt(H)) and (\+ ctrl(H)) -> ( shift(H) -> Combine(Intersect()) ; Combine(Subtract()) )
    ; modifier.exactly(H, false, true, false) -> TemporaryTool(Eyedropper())
    ; modifier.exactly(H, false, false, true) -> TemporaryTool(Move())
    ; Plain() ).

def modifier.press_other :: tool_id -> held_modifiers -> press_target -> press_meaning.
modifier.press_other(T, H, Target) :=
    ( space(H) -> TemporaryTool(Hand())
    ; alt(H) -> TemporaryTool(Eyedropper())
    ; T == Move() and modifier.exactly(H, false, false, true) and Target == InsideMask() -> CopyTranslate()
    ; ctrl(H) and T \== Move() and T \== Rectangle() and T \== FilledRectangle() and T \== Ellipse() and T \== FilledEllipse() -> TemporaryTool(Move())
    ; Plain() ).

def modifier.press_meaning :: tool_id -> held_modifiers -> pointer_button -> press_target -> press_meaning.
modifier.press_meaning(T, H, B, Target) :=
    ( modifier.is_selection_tool(T) -> modifier.press_selection(H, B) ; modifier.press_other(T, H, Target) ).
```

## 6. Translating a selection (REQ-PXL-862)

A translating drag moves the selected content (`cmd:transform.move_drop`, §3) or, with the Move tool and a cel selection and no mask, cels (`classic-gaps/tool-options.md` §5.2). The offset of each drag sample is computed from the raw pointer offset `(rx, ry)` in whole canvas cells, by these steps in order. The pixel editor page names the modifiers and does not state their arithmetic; the values below are Eidovra decisions (ADR-1194).

1. **Fine (`Ctrl` held after the drag began).** Each component is divided by `4`, truncating toward zero: `fine(d) = d div 4` for `d >= 0` and `0 - ((0 - d) div 4)` for `d < 0`. The pointer therefore moves the content a quarter as fast.
2. **Lock axis (`Shift` held).** The component with the smaller absolute value becomes `0`; on equal absolute values `dy` becomes `0`.
3. **Snap to grid (`Alt` held, or the sprite grid's `snap` is on).** Let `(bx, by)` be the top-left of the bounds of the mask (or of the content when there is none) and `(ox, oy)` and `(w, h)` the grid's origin and cell size. The snapped destination coordinate on an axis is `o + s * floor((v - o + s div 2) / s)` with `v = b + d`, `s` the cell size on that axis and floor division; the offset on that axis becomes the snapped coordinate minus `b`. The result is the nearest grid line, ties to the larger coordinate. The Preferences page lists "Snap To Grid when the option is enabled"; the Action Modifier is the same snap held on demand, so the snap is in effect when either holds.

The result is the `(dx, dy)` of the command. With `Ctrl` held at the press (`CopyTranslate`) the command has `copy = true`; otherwise `copy = false`. The arrow keys with a selection move the content by one cell in that direction (the Move Selection page), as one `cmd:transform.move_drop` per key press with `copy = false`.

```noema modifier.translate
def modifier.fine :: int -> int.
modifier.fine(D) := ( D >= 0 -> D / 4 ; 0 - ((0 - D) / 4) ).

def modifier.lock_axis :: int -> int -> (int, int).
modifier.lock_axis(Dx, Dy) := ( abs(Dx) >= abs(Dy) -> (Dx, 0) ; (0, Dy) ).

def modifier.snap_axis :: int -> int -> int -> int -> int.
modifier.snap_axis(B, D, O, S) := O + S * ras.floor_div(B + D - O + S / 2, S) - B.

def modifier.translate_offset :: held_modifiers -> bool -> (int, int) -> (int, int) -> grid -> (int, int).
modifier.translate_offset(H, GridSnap, Bounds, Raw, G) :=
    F is ( ctrl(H) -> (modifier.fine(fst(Raw)), modifier.fine(snd(Raw))) ; Raw ),
    L is ( shift(H) -> modifier.lock_axis(fst(F), snd(F)) ; F ),
    ( alt(H) or GridSnap
      -> ( modifier.snap_axis(fst(Bounds), fst(L), x(origin(G)), width(cell(G))),
           modifier.snap_axis(snd(Bounds), snd(L), y(origin(G)), height(cell(G))) )
      ; L ).
```

`modifier.translate_offset` is called with the drag-phase held set; the `Ctrl` of a press that made the gesture a `CopyTranslate` is not part of it (§5, last paragraph), so a copy drag is not slowed by the `Ctrl` that started it.

## 7. Scaling and rotating a selection (REQ-PXL-863)

The handles of the lifted selection build the `ops` of `cmd:transform.apply_drop` (or `cmd:transform.apply`) from the pointer. The modifiers act on the factors and the pivot before the command is built; the command and its limits are those of `transform/transform.md`. The page names the modifiers; the arithmetic is an Eidovra decision (ADR-1194).

- **Maintain aspect ratio (`Shift`).** For a corner handle with the raw factors `(sx, sy)`, both factors become the one that differs more from `1.0`: `s = sx` when `abs(sx - 1.0) >= abs(sy - 1.0)` and `s = sy` otherwise, and `(sx, sy) = (s, s)`.
- **Scale from centre (`Alt`).** The pivot of the `Scale` is the centre of the bounds of the lifted content, `(bx + w / 2.0, by + h / 2.0)`. Without it the pivot is the point opposite the dragged handle.
- **Fine scaling (`Ctrl`).** Each factor moves a quarter as far from `1.0`: `s' = 1.0 + (s - 1.0) * 0.25`. It is applied before the aspect ratio rule.
- **Angle snap (`Shift` while rotating).** The angle in degrees, wrapped to `(-180, 180]`, snaps to the closest entry of the list `0, 26.565, 45, 63.435, 90, 116.565, 135, 153.435, 180, 180, -153.435, -135, -116, -90, -63.435, -45, -26.565`, the first entry in list order winning a tie (the pixel editor's `pixels_movement.cpp`; the 26.565 and 63.435 entries are the 1:2 and 2:1 pixel slopes; the entry `-116` is the pixel editor's, kept so that the snap matches its output, ADR-1253). It replaces the earlier multiple-of-15-degrees rule.

All operations are `f64` by the float rule of `traceability/mechanical-forms.md` §2.

```noema modifier.scale
def modifier.fine_factor :: f64 -> f64.
modifier.fine_factor(S) := 1.0 + (S - 1.0) * 0.25.

def modifier.keep_aspect :: f64 -> f64 -> (f64, f64).
modifier.keep_aspect(Sx, Sy) :=
    ( f64.abs(Sx - 1.0) >= f64.abs(Sy - 1.0) -> (Sx, Sx) ; (Sy, Sy) ).

def modifier.scale_factors :: held_modifiers -> f64 -> f64 -> (f64, f64).
modifier.scale_factors(H, Sx, Sy) :=
    Fx is ( ctrl(H) -> modifier.fine_factor(Sx) ; Sx ),
    Fy is ( ctrl(H) -> modifier.fine_factor(Sy) ; Sy ),
    ( shift(H) -> modifier.keep_aspect(Fx, Fy) ; (Fx, Fy) ).

def modifier.scale_pivot :: held_modifiers -> (f64, f64) -> (f64, f64) -> (f64, f64) -> (f64, f64).
modifier.scale_pivot(H, Origin, Size, Opposite) :=
    ( alt(H) -> (fst(Origin) + fst(Size) / 2.0, snd(Origin) + snd(Size) / 2.0) ; Opposite ).

def modifier.snap_angle :: f64 -> f64.
modifier.snap_angle(A) :=
    D is 180.0 * A / math.pi,
    math.pi * modifier.closest_key(D, [0.0, 26.565, 45.0, 63.435, 90.0, 116.565, 135.0, 153.435, 180.0, 180.0, 0.0 - 153.435, 0.0 - 135.0, 0.0 - 116.0, 0.0 - 90.0, 0.0 - 63.435, 0.0 - 45.0, 0.0 - 26.565]) / 180.0.

def modifier.closest_key :: f64 -> array(f64) -> f64.
modifier.closest_key(D, Keys) :=
    array.fold(Keys, array.get(Keys, 0), (Best, K) => ( f64.abs(D - Best) > f64.abs(D - K) -> K ; Best )).
```

## 8. Requirements

### REQ-PXL-858 — Selection drop mode: Opaque or Transparent, the transparent colour and the automatic choice

- **Statement:** `ToolState.drop` holds the mode, the transparent colour and the automatic choice of the Context Bar; `cmd:tool.set_drop` stores any value and the effective mode of a drop follows `drop.effective_mode`.
- **Priority:** must

#### AC-PXL-858.1 — The session value

- **Criterion:** For 500 generated values of `SelectionDrop`, `cmd:tool.set_drop` stores the value in `ToolState.drop`, changes no tool setting, colour, symmetry or document, and a new session holds `SelectionDrop { Transparent, None, true }`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_selection_drop_case,
        holds(drop(tool_state_of(cmd.after(state(D), SetDrop(value(D))))) == value(D))
        & holds(tool_settings_of(cmd.after(state(D), SetDrop(value(D)))) == tool_settings_of(state(D)))
        & holds(colour.state(cmd.after(state(D), SetDrop(value(D)))) == colour.state(state(D)))
        & holds(symmetry(tool_state_of(cmd.after(state(D), SetDrop(value(D))))) == symmetry(tool_state_of(state(D)))))
    & holds(drop(tool_state.default) == SelectionDrop(Transparent(), None(), true)).
evidence := [sampled(gen.SelectionDropCase, 500), concrete].
```

#### AC-PXL-858.2 — The effective mode

- **Criterion:** For each of the 2 stored modes, both values of `auto` and both kinds of layer (Background or not), `drop.effective_mode` is the stored mode when `auto` is false, `Opaque` for a Background layer and `Transparent` for any other layer when `auto` is true. Eight cases, zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, drop_mode, all(A, bool, all(B, bool,
        holds(drop.effective_mode(SelectionDrop(M, None(), A), B) == ( A -> ( B -> Opaque() ; Transparent() ) ; M ))))).
evidence := exhaustive.
```

### REQ-PXL-859 — Moving and transforming a lifted selection with the drop mode

- **Statement:** `cmd:transform.move_drop` and `cmd:transform.apply_drop` write the lifted content by the rule of §3: skip the transparent colour in the Transparent mode, keep the source when `copy` is set, clear to the background colour on a Background layer, and equal the plain commands in the Opaque, non-copy, non-Background case.
- **Priority:** must

#### AC-PXL-859.1 — The Opaque case equals the plain commands

- **Criterion:** For 1,000 generated sprites, scopes and offsets, `cmd:transform.move_drop` with `drop.auto = false`, `Opaque`, `copy = false` on sprites with no Background layer in scope produces a state equal to `cmd:transform.move`; and for 500 generated transforms `cmd:transform.apply_drop` with the same drop equals `cmd:transform.apply`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_move_drop_case,
        holds(cmd.after(state(K), MoveDrop(document(K), sprite(K), scope(K), dx(K), dy(K), SelectionDrop(Opaque(), None(), false), false, background(K)))
              == cmd.after(state(K), MoveContent(document(K), sprite(K), scope(K), dx(K), dy(K)))))
    & all(K, pxl_apply_drop_case,
        holds(cmd.after(state(K), ApplyDrop(document(K), sprite(K), scope(K), pivot(K), ops(K), method(K), SelectionDrop(Opaque(), None(), false), false, background(K)))
              == cmd.after(state(K), ApplyTransform(document(K), sprite(K), scope(K), pivot(K), ops(K), method(K))))).
evidence := [sampled(gen.MoveDropCase, 1000), sampled(gen.ApplyDropCase, 500)].
```

#### AC-PXL-859.2 — The Transparent write rule

- **Criterion:** For 1,000 generated moves in the Transparent mode (the transparent colour `None` or a random colour of the sprite's mode) on layers without the Background flag, every destination cell in the canvas holds the sampled value unless that value equals the transparent colour, in which case it holds the value after the clear; and with `copy = true` the cells of the source outside the destination box are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_move_drop_case,
        holds(array.all(destination_cells(K),
                        C => dest_value(K, C) == drop.written(drop_of(K), colour_mode(sprite_of(state(K), document(K), sprite(K))), false, sampled_value(K, C), kept_value(K, C))))
        & (holds(copy(K)) => holds(array.all(source_cells_outside_destination(K), C => value_after(K, C) == value_before(K, C))))).
evidence := sampled(gen.MoveDropCase, 1000).
```

#### AC-PXL-859.3 — Background clear, mode and colour refusals

- **Criterion:** For 500 generated moves of a Background-layer cel with `copy = false`, the cells left behind that no destination covers hold the `background` colour; for 500 generated payloads whose transparent colour or background colour is not a value of the sprite's mode, or is an index past the palette other than the transparent index, the command returns `err:transform.drop_colour_mismatch` and the state is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_background_move_case,
        holds(array.all(vacated_cells(K), C => value_after(K, C) == background(K))))
    & all(K, pxl_drop_colour_refusal_case,
        holds(cmd:transform.move_drop(document(K), sprite(K), scope(K), dx(K), dy(K), drop_of(K), copy(K), background(K), state(K)) == Err("transform.drop_colour_mismatch"))
        & holds(state_after_refusal(K) == state(K))).
evidence := [sampled(gen.BackgroundMoveCase, 500), sampled(gen.DropColourRefusalCase, 500)].
```

#### AC-PXL-859.4 — One entry and the mask follows

- **Criterion:** For 500 generated moves with `copy = true` and `copy = false`, the history grows by exactly one entry, one undo restores the sprite equal by `PartialEq`, and the new mask equals the old mask translated by `(dx, dy)` clipped to the canvas. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_move_drop_case,
        holds(history_length_after(K) - history_length_before(K) == 1)
        & holds(sprite_after_undo(K) == sprite_before(K))
        & holds(mask_after(K) == raster.clip_to_canvas(raster.translate(mask_before(K), dx(K), dy(K)), size(sprite_of(state(K), document(K), sprite(K)))))).
evidence := sampled(gen.MoveDropCase, 500).
```

### REQ-PXL-860 — Selection combine modifiers: Add, Subtract, Intersect

- **Statement:** The selection tools map Shift to Add, Alt with Shift or the secondary button to Subtract, and Ctrl with Shift to Intersect (and the secondary button with Shift to Intersect), by the press rule of §5.
- **Priority:** must

#### AC-PXL-860.1 — The combine table

- **Criterion:** For each selection tool (5), each button (2) and each of the 16 subsets of Shift, Alt, Ctrl and Space held, with both press targets, the `Combine` meaning of `modifier.press_meaning` is the one of the table of §5, and in particular the primary-button chords `Shift` (Add), `Alt+Shift` (Subtract) and `Ctrl+Shift` (Intersect), and on the secondary button no modifier (Subtract) and `Shift` (Intersect), are as stated. 320 cases, zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, selection_tool, all(B, pointer_button, all(H, held_modifiers, all(G, press_target,
        holds(modifier.press_meaning(T, H, B, G) == modifier.reference_selection_meaning(H, B)))))).
evidence := exhaustive.
```

#### AC-PXL-860.2 — The commands apply the chosen combine mode

- **Criterion:** For 500 generated drags with a selection tool and a held chord that maps to `Combine(X)`, the command the boundary sends carries `combine = X`, and the new mask equals the rule of `state.md` §3.2 for `X`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_combine_gesture_case,
        holds(combine_of_command(sent_command(K)) == combine_of_meaning(modifier.press_meaning(tool(K), held(K), button(K), target(K))))
        & holds(mask_after(K) == mask.combine(mask_before(K), shape_mask(K), combine_of_command(sent_command(K))))).
evidence := sampled(gen.CombineGesture, 500).
```

### REQ-PXL-861 — The press resolution rule

- **Statement:** For the selection tools a tool switch applies only when its modifier is held alone, a chord with Shift is a combine chord, and for every other tool the switches of `navigation-picking.md` §5.2 are unchanged; Copy Selection applies to the Move tool inside the mask.
- **Priority:** must

#### AC-PXL-861.1 — The switches of the selection tools

- **Criterion:** For each selection tool, each of the 16 subsets of held modifiers and the primary button, the press is `TemporaryTool(Hand)` exactly when Space is held, `TemporaryTool(Eyedropper)` exactly when Alt alone is held, `TemporaryTool(Move)` exactly when Ctrl alone is held, and never a temporary tool when Shift is held without Space. 48 cases, zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, selection_tool, all(H, held_modifiers,
        holds(( modifier.press_meaning(T, H, Primary(), OutsideMask()) == TemporaryTool(Hand()) ) == space(H))
        & holds(( modifier.press_meaning(T, H, Primary(), OutsideMask()) == TemporaryTool(Eyedropper()) ) == ((\+ space(H)) and modifier.exactly(H, false, true, false)))
        & holds(( modifier.press_meaning(T, H, Primary(), OutsideMask()) == TemporaryTool(Move()) ) == ((\+ space(H)) and modifier.exactly(H, false, false, true)))
        & (holds(shift(H) and (\+ space(H))) => holds(\+ modifier.is_temporary(modifier.press_meaning(T, H, Primary(), OutsideMask())))))).
evidence := exhaustive.
```

#### AC-PXL-861.2 — Other tools are unchanged

- **Criterion:** For each of the 22 tools that are not selection tools, each of the 16 subsets of held modifiers and both press targets, `modifier.press_meaning` (the switch layer, to which `modifier.press_resolved` of `classic-gaps/action-modifiers.md` §13 adds only the straight-line rows) equals the rule of `tools/navigation-picking.md` §5.2: Space is the Hand, Alt is the Eyedropper, Ctrl is the Move tool except on Rectangle, FilledRectangle, Ellipse, FilledEllipse and Move, and exactly Ctrl with the Move tool inside the mask is `CopyTranslate`. 704 cases, zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, non_selection_tool, all(H, held_modifiers, all(G, press_target,
        holds(modifier.press_meaning(T, H, Primary(), G) == modifier.reference_other_meaning(T, H, G))))).
evidence := exhaustive.
```

#### AC-PXL-861.4 — Rebinding and the conflict check

- **Criterion:** For 500 generated keymaps and rebind requests, `cmd:prefs.modifier_bind` stores exactly the requested override (and removes it for `held: None` or a set equal to the default) when the effective map has no conflict by the rules of §4A, and otherwise returns err:keymap.modifier_conflict (or err:keymap.modifier_invalid for an empty set or one that includes Space) and leaves the record unchanged; after a stored override the press meaning of a selection tool for the new set is the action's combine mode and for the old default is `Plain`; the records round trip through the stored keymap with the bytes of the sorted order of §4A; `cmd:prefs.reset` with scope `keymap` removes every override. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_modifier_rebind_case,
        holds(((\+ modifier.conflict(modifier.keymap_after(K))) and modifier.valid_request(request(K))))
        => holds(modifier.override(modifier.keymap_after(K), action(request(K))) == modifier.requested_override(request(K))))
    & all(K, pxl_modifier_rebind_case,
        holds((modifier.conflict(modifier.keymap_after(K)) or (\+ modifier.valid_request(request(K)))))
        => holds(modifier.keymap_after(K) == keymap(K))).
evidence := [sampled(gen.ModifierRebind, 500), sampled(gen.ModifierRebind, 500)].
```

#### AC-PXL-861.3 — Drag modifiers do not start switches

- **Criterion:** In the application, with the Move tool and a selection, pressing inside the mask and then pressing Alt during the drag snaps the offset to the grid and does not select the Eyedropper; pressing Ctrl after the press makes the drag fine and does not start a temporary Move; pressing Alt before the press on a marquee starts the temporary Eyedropper and no combine mode; and Alt with Shift before a marquee press subtracts and starts no switch.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite 64 by 64 with a visible grid 8 by 8 and a rectangular selection"), tool("move")].
do := [press("viewport", "inside_mask", "primary"), hold("Alt"), drag("viewport", "inside_mask", "offset(5, 3)"), release("viewport"), release("Alt"), press("viewport", "inside_mask", "primary"), drag("viewport", "inside_mask", "offset(2, 1)"), hold("Ctrl"), drag("viewport", "inside_mask", "offset(8, 8)"), release("viewport"), release("Ctrl"), select_tool("rectangular_marquee"), hold("Alt"), press("viewport", "outside_mask", "primary"), release("viewport"), release("Alt"), hold("Alt+Shift"), press("viewport", "inside_mask", "primary"), drag("viewport", "inside_mask", "offset(4, 4)"), release("viewport"), release("Alt+Shift")].
expect := [first_command("cmd:transform.move_drop", offset_on_grid), no_tool_switch_during_first_drag, second_command_offset_is_fine, no_tool_switch_during_second_drag, active_tool_during_third_press == "eyedropper", fourth_command_combine == "Subtract", no_tool_switch_for_fourth].
```

### REQ-PXL-862 — Translating a selection: snap to grid, lock axis, copy, fine

- **Statement:** The offset of a translating drag is the result of `modifier.translate_offset` (fine, then lock axis, then snap to grid), and `Ctrl` at the press makes the drop a copy.
- **Priority:** must

#### AC-PXL-862.1 — The offset rules

- **Criterion:** For 5,000 generated pointer offsets, held sets, grids (origin anywhere, cells 1 to 32), bounds and `GridSnap` values, `modifier.translate_offset` returns: with Ctrl the components divided by 4 toward zero; then with Shift the smaller component zeroed (`dy` on a tie); then with Alt or `GridSnap` a result such that `bx + dx` and `by + dy` lie on grid lines and no grid line is nearer (ties to the larger coordinate). Zero differences against an independent implementation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_translate_modifier_case,
        holds(modifier.translate_offset(held(K), grid_snap(K), bounds(K), raw(K), grid(K)) == modifier.reference_translate(held(K), grid_snap(K), bounds(K), raw(K), grid(K)))).
evidence := sampled(gen.TranslateModifierCase, 5000).
```

#### AC-PXL-862.2 — Copy at the press

- **Criterion:** In the application, a Move drag inside the mask that began with Ctrl held sends `cmd:transform.move_drop` with `copy = true` and the source pixels stay; the same drag without Ctrl sends `copy = false`; and the arrow keys send one `cmd:transform.move_drop` per key press with an offset of one cell and `copy = false`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with a selection over opaque pixels"), tool("move")].
do := [hold("Ctrl"), press("viewport", "inside_mask", "primary"), drag("viewport", "inside_mask", "offset(10, 0)"), release("viewport"), release("Ctrl"), press("viewport", "inside_mask", "primary"), drag("viewport", "inside_mask", "offset(0, 6)"), release("viewport"), key("Right"), key("Down")].
expect := [first_command_copy == true, source_pixels_remain_after_first, second_command_copy == false, arrow_commands == 2, arrow_offsets == [(1, 0), (0, 1)]].
```

### REQ-PXL-863 — Scaling and rotating a selection: aspect ratio, from centre, fine, angle snap

- **Statement:** The scaling factors, pivot and rotation angle of a selection handle drag follow `modifier.scale_factors`, `modifier.scale_pivot` and `modifier.snap_angle`.
- **Priority:** must

#### AC-PXL-863.1 — The factor, pivot and angle rules

- **Criterion:** For 5,000 generated factor pairs and held sets, `modifier.scale_factors` applies the fine rule (each factor a quarter as far from `1.0`) when Ctrl is held and then the aspect rule (both factors the one farther from `1.0`, `sx` on a tie) when Shift is held; for 2,000 generated bounds, `modifier.scale_pivot` is the centre of the bounds when Alt is held and the opposite point otherwise; and for 5,000 generated angles `modifier.snap_angle` is the nearest multiple of `pi / 12`, ties to even. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_scale_modifier_case,
        holds(modifier.scale_factors(held(K), sx(K), sy(K)) == modifier.reference_scale(held(K), sx(K), sy(K))))
    & all(K, pxl_scale_pivot_case,
        holds(modifier.scale_pivot(held(K), origin(K), size(K), opposite(K))
              == ( alt(held(K)) -> (fst(origin(K)) + fst(size(K)) / 2.0, snd(origin(K)) + snd(size(K)) / 2.0) ; opposite(K) )))
    & all(K, pxl_angle_snap_case,
        holds(modifier.snap_angle(angle(K)) == modifier.reference_snap_angle(angle(K)))).
evidence := [sampled(gen.ScaleModifierCase, 5000), sampled(gen.ScalePivotCase, 2000), sampled(gen.AngleSnapCase, 5000)].
```

## 9. Tests

### TEST-PXL-856 — Verification of the drop mode

- **Verifies:** AC-PXL-858.1, AC-PXL-858.2
- **Method:** property test of the session command and an exhaustive table test of the effective mode.

### TEST-PXL-857 — Verification of the drop write rule

- **Verifies:** AC-PXL-859.1, AC-PXL-859.2, AC-PXL-859.3, AC-PXL-859.4
- **Method:** property tests against a reference move that clears, samples and writes with a separately written skip test, with state equality against `cmd:transform.move` and `cmd:transform.apply` for the Opaque case.

### TEST-PXL-858 — Verification of the combine modifiers

- **Verifies:** AC-PXL-860.1, AC-PXL-860.2
- **Method:** exhaustive table test of the press rule for the selection tools and a property test of the commands the boundary sends.

### TEST-PXL-859 — Verification of the press resolution rule

- **Verifies:** AC-PXL-861.1, AC-PXL-861.2, AC-PXL-861.3, AC-PXL-861.4
- **Method:** exhaustive tests of the rule over tools, held subsets and targets, a UI test of the drag-phase modifiers, and a property test of the rebind command and its conflict check.

### TEST-PXL-860 — Verification of translating a selection

- **Verifies:** AC-PXL-862.1, AC-PXL-862.2
- **Method:** property test against an independent offset implementation and a UI test of the copy and the arrow keys.

### TEST-PXL-861 — Verification of scaling and rotating

- **Verifies:** AC-PXL-863.1
- **Method:** property tests against reference implementations of the factor, pivot and angle rules.

## 10. Changes to other tables, and errors

`tools/navigation-picking.md` §5.2 gains the exact-chord rule for the selection tools (a pointer to §5 above), `selection/state.md` §3.2 states the modifier mapping of REQ-PXL-860, `shortcuts/index.md` §3.5 repeats it, and the parity rows of `classic/part-b.md` and `classic/part-a.md` change in the same commit as this file. ADR-0018 is superseded by ADR-1194.

| Code | Meaning | Returned by |
|---|---|---|
| `err:keymap.modifier_conflict` | The effective modifier map after the change breaks a rule of §4A (two actions of one group on one set, a selection press set equal to Alt alone or Ctrl alone, or a proper-subset overlap in the selection press group). Field `action`. | `cmd:prefs.modifier_bind` |
| `err:keymap.modifier_invalid` | The set is empty or includes Space. Field `action`. | `cmd:prefs.modifier_bind` |
| `err:transform.drop_colour_mismatch` | The transparent colour or the background colour of a drop is not a value of the sprite's colour mode, or is an index past the palette that is not the transparent index. | `cmd:transform.move_drop`, `cmd:transform.apply_drop` |

## Generated cases of the criteria

### type:PxlModifierRebindCase

- **Owner:** PXL

A keymap and a rebind request.

```rust
pub struct PxlModifierRebindCase {
    pub keymap: Keymap,
    pub request: (ModifierAction, Option<HeldModifiers>),
}
```

### type:PxlSelectionDropCase

- **Owner:** PXL

```rust
/// A session state and a drop value (AC-PXL-858.1).
pub struct PxlSelectionDropCase {
    pub state: AppState,
    pub value: SelectionDrop,
}
```

### type:PxlMoveDropCase

- **Owner:** PXL

```rust
/// A move or lifted copy with a drop mode (AC-PXL-859.1, AC-PXL-859.2, AC-PXL-859.4).
pub struct PxlMoveDropCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: OpScope,
    pub dx: i32,
    pub dy: i32,
    pub drop: SelectionDrop,
    pub copy: bool,
    pub background: PixelValue,
}
```

### type:PxlTranslateModifierCase

- **Owner:** PXL

```rust
/// A translating drag sample (AC-PXL-862.1).
pub struct PxlTranslateModifierCase {
    pub held: HeldModifiers,
    pub grid_snap: bool,
    pub bounds: (i32, i32),
    pub raw: (i32, i32),
    pub grid: Grid,
}
```
