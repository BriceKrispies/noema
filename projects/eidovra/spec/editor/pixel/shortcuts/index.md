# Keyboard shortcuts (PXL part D)

Owner: PXL (part D). The `prefs` commands are owned by the application shell (UI, `frontend/application-shell/commands-queries.md`); the keymap data, the default table and the keymap rules are owned here (ruling R7.8: the `keymap` error namespace is PXL's). Identifiers: REQ-PXL-700..708 and TEST-PXL-700..708 (`classic/part-d.md`). Decision: ADR-0497 (default keymap, verified keys, portable `Mod`).

Single sources. Modifier meanings and tool keys are those of `tools/navigation-picking.md` §5 and §6; the `ToolId` names in §5 are the serial forms of `tools/stroke-model.md` §2. The owner-stated chords of parts A to C are rows of §5, the one place where a chord is bound.

## 1. Chord canonical form

A chord is a set of modifiers and one key. One function produces the canonical text, and every storage, comparison and sort uses it.

- Modifier order: `Mod`, `Shift`, `Alt`, joined with `+`. `Mod` is Ctrl on Windows and Linux and Cmd on macOS. The canonical text keeps the word `Mod` on every platform; it is never replaced by `Ctrl` or `Cmd` in storage, sorting or comparison. PLAT resolves `Mod` only when it matches a key event and when a label is shown (ADR-0497).
- Key names: letters upper case (`A`..`Z`), digits `0`..`9`, function keys `F1`..`F12`, and the named keys `Space`, `Enter`, `Tab`, `Backspace`, `Delete`, `Escape`, `Home`, `End`, `PageUp`, `PageDown`, `Up`, `Down`, `Left`, `Right`, `Comma`, `Period`, `Slash`, `Backslash`, `Minus`, `Equal`, `BracketLeft`, `BracketRight`, `Grave`, `Semicolon`, `Quote`, and the pointer keys `MouseBack` and `MouseForward` (the X1 and X2 mouse buttons, `classic-gaps/input-run-command.md` §5). `Apostrophe` is accepted by parsing as an alias of `Quote` and is never written (canonical text `Quote`). Other keys are refused with `err:keymap.unsupported_key`.
- `Space` is a key name and never a modifier. A combination such as `Space+Tab` is not a chord of this grammar and is refused.
- Parsing accepts any modifier order and case, and returns the canonical text.
- A chord with no key is refused. Hold-only bindings (§3) are written `Hold:<chord>`.

### 1.1 Types

The boundary types `Modifiers`, `KeyCode`, `Chord` (the chord of this section), `KeyBinding`, `KeymapContext` and `CommandRef` are kept by UI (`frontend/application-shell/types.md` §3, `focus-and-keyboard.md` §4.1; rulings-r1 R8) and used here by reference. PXL keeps the canonical text and the keymap data below. The text of a key maps to `KeyCode` one to one: letters, `F1`..`F12`, `Space`, `Enter`, `Tab`, `Backspace`, `Delete`, `Escape`, `Home`, `End`, `PageUp`, `PageDown`, `Comma`, `Period`, `Slash`, `Backslash`, `Semicolon`, `Quote`, `BracketLeft`, `BracketRight` and `Minus` keep their names; `0`..`9` are `Num0`..`Num9`; `Up`, `Down`, `Left`, `Right` are `ArrowUp`, `ArrowDown`, `ArrowLeft`, `ArrowRight`; `Equal` is `Equals`; `Grave` is `Backquote`. The stored text is the text of this section, whatever the enum names are.

### type:Keymap

- **Owner:** PXL

```rust
pub struct Keymap { pub binds: Vec<KeymapEntry>, pub unbinds: Vec<KeymapUnbind>, pub modifiers: Vec<ModifierBinding>, pub wheel: Vec<WheelBinding> }   // the stored records of §2.3, in the order written there; `modifiers` are the user overrides of the action modifiers (`selection/drop-and-modifiers.md` §4A), sorted by action, empty by default
pub struct KeymapEntry {
    pub chord: Chord, pub hold: bool,                     // hold: the chord is written `Hold:<chord>`
    pub context: KeymapContext, pub command: CommandRef,
    pub args: KeymapArgs,                                 // the Arguments column of §5
    pub drag: Option<DragValueSetup>,                     // hold entries only (§2.1)
}
pub struct KeymapUnbind { pub command: CommandRef, pub args: KeymapArgs, pub context: KeymapContext, pub chord: Option<Chord> }
pub struct KeymapArgs(pub Vec<(SmolStr, SmolStr)>);       // sorted by name; empty for `-`
pub struct DragValueSetup { pub direction: DragDirection, pub points_per_unit: u16, pub action: Option<WheelAction> }   // action absent means zoom (`classic-gaps/wheel-actions.md` §7)
pub enum DragDirection { Up, Down, Left, Right }
```

`KeymapArgs` replaces any use of `CanonicalArgs`: keymap arguments are short name and text pairs and need no canonical encoding of DATA.

## 2. Keymap rules

### 2.1 Binding, unbinding and conflicts

- `cmd:prefs.keymap_bind` binds a chord to a command in a context. Its errors are those of
  `frontend/application-shell/commands-queries.md` and the keymap error of this file:
  - `err:prefs.chord_reserved`: the chord is reserved (§4).
  - `err:prefs.chord_conflict`: the chord is already bound to another command in the same context. The
    binding is not replaced unless the request sets `replace: true`.
  - `err:prefs.unknown_command`: the command name is not registered.
  - `err:keymap.unsupported_key` (table below).
- A command may have several chords. A chord has at most one command in each context.
- Unbinding is `cmd:prefs.keymap_bind` with `unbind: true`; the payload is `{ command, args, chord, unbind, replace, profile, context }` (`frontend/application-shell/commands-queries.md`). With `chord: None` it removes every chord of that command (with the same arguments) in the context the request names, and no binding in any other context. With `chord: Some(c)` it removes only the entry at (`c`, context) when its command matches. `unbind: false` with `chord: None`, and `unbind: true` with `replace` set, are refused with `err:prefs.value_out_of_range`. An unbind in the Global context does not remove a Timeline or Tool binding.
- A `Hold:<chord>` binding may carry an optional `DragValueSetup { direction: DragDirection, points_per_unit: u16 }` (REQ-PXL-808, ADR-1155), stored in the same keymap record as the binding and written after the chord and context in the sorted record of §2.3. `DragDirection` is one of `Up`, `Down`, `Left`, `Right`, the direction in which the value increases. `points_per_unit` is in 4 to 200 logical points. When a Hold binding has no setup, the default of its target applies: for zoom `Up` and 24; a Hold chord with no setup and no target is a plain hold binding. A setup on a non-Hold chord and a `points_per_unit` outside 4 to 200 are refused with `err:prefs.value_out_of_range`. The semantics of the drag (step count `trunc(d / u)`) are in `classic-gaps/view.md` §2.2.
- Resetting is `cmd:prefs.reset` with scope `keymap`, which restores the default table (§5).

Keymap error owned by PXL (ruling R7.8, `keymap` namespace):

| Error | When | Detail |
|---|---|---|
| `err:keymap.unsupported_key` | the key of a chord is not one of the names of §1, or the chord contains `Space` as a modifier | `key` (the text given) |
| `err:keymap.modifier_conflict`, `err:keymap.modifier_invalid` | an action-modifier override breaks the conflict check, or is empty or includes Space (`selection/drop-and-modifiers.md` §4A) | `action` |

### 2.2 Resolution order

On a key event the resolver searches, in order: the focused text field (text keys win and no shortcut
fires; an open edit session of the Text tool is a focused text field, `tools/text-tool.md` section 5), the modal dialog, the active tool's bindings, the canvas bindings (context `Canvas`, the viewport
with the keyboard focus), the Timeline bindings of the selection kind (context `Timeline:cel`, `Timeline:frame`,
`Timeline:layer` or `Timeline:slice`, the kind of the selection in the Timeline), the Timeline bindings with no kind
(context `Timeline`), the global bindings. The first match runs and the event is consumed. Within one level a chord
cannot match twice (§2.1). The contexts are therefore `Global`, `Canvas`, `Timeline`, `Timeline:<kind>`, `Hold`, `Tooltip` (WG-6857, ADR-1553: it exists only while a tooltip target exists, holds `cmd:ui.explain` alone, and is looked up before `Global`) and, added by WG-6849 (ADR-1515, pending OQ-6849-uib-3), `Workspace:<id>` and `Panel:<id>`, resolved most specific first and below the modal and tool levels;
a `Timeline:<kind>` row is one Delete-style row per selection kind, so one chord has one command in each context.
The viewport resolves `Canvas` rows, and the Timeline resolves its rows; UI implements the resolver (raised as DEF-UI-R4-498).

### 2.3 Stored keymap and fold order

The keymap is stored as preferences (`classic/part-d-preferences.md`). Its effective value is folded in
this order: (1) the default table of §5; (1a) the `bind` records and then the `unbind` records of the selected key set, when `keymap.key_set` names one (`classic-gaps/extensions.md` §5.2, ADR-1241); (2) every user `bind` record, in file order; (3) every user
`unbind` record, in file order. The fold key is the pair (context, chord): a later `bind` replaces only the entry at its own (context, chord), so a command keeps every other chord it has in that context. An `unbind` with `chord: None` removes every entry of its command and arguments in its context, and one with `chord: Some(c)` removes only the entry at (context, `c`). Nothing else is removed (AC-PXL-702.3).
Stored records are written sorted by the canonical chord text of §1, then context, then command name (the `modifiers` overrides follow the unbind records, sorted by action; `selection/drop-and-modifiers.md` §4A),
so the same keymap has the same bytes on every platform.

## 3. Hold and modal keys

3.1 Hold keys are modal. While Alt, Space or Mod is held with a pointer action, the hold state takes
priority over press bindings of the same chord (ADR-0497):

| Hold key | Effect while held | Source |
|---|---|---|
| `Hold:Mod` (Ctrl; Cmd on macOS) | temporary Move (`cmd:tool.select`, `tool = move`); on every tool except the rectangle and ellipse tools, where Ctrl at press is the `Centred` constraint; released, the previous tool returns | `tools/navigation-picking.md` §5.2, §5.3 |
| `Hold:Alt` | temporary Eyedropper; released, the previous tool returns | `tools/navigation-picking.md` §5.2 |
| `Hold:Space` | temporary Hand (pan the view); released, the previous tool returns | `tools/navigation-picking.md` §5.2 |
| `Hold:Mod+Alt` drag over the canvas | Drag Value of the brush size (`BrushSize`, direction `Right`, 4 points per unit) | `classic-gaps/wheel-actions.md` §6.1 and §7 |
| `Hold:Space` with X, H, Y, V, D or R | flip, transpose or rotate the active custom brush (`cmd:brush.transform`); the pan and the previous tool are unchanged | `classic-gaps/brush-slots.md` §4 |

3.2 A hold binding is active only while its chord is held and ends on release (REQ-PXL-706).

3.3 Ctrl while Move is active. When Move is the active tool, a Ctrl press starts no temporary switch,
records no previous tool, and its release issues no `cmd:tool.restore` (`tools/navigation-picking.md`
§5.2). Ctrl then has no meaning beyond Move's own behaviour: Auto Select Layer when it is on, and Copy Selection when the press is inside the selection
(`selection/drop-and-modifiers.md` §5). The layer or cel under the pointer is picked
by Ctrl-click on a timeline layer, a pointer gesture and not a chord (§5).

3.4 Shift is never a tool switch (`tools/navigation-picking.md` §5.2); it is a constraint of the shape
tools (§5.3 of that file) and, on the freehand paint tools, Straight Line from the last point (`classic-gaps/action-modifiers.md` §3, ADR-1245). Alt pressed after the press rotates a shape and Space moves its origin (ADR-1246); the Action Modifiers of the reference editor (Straight Line from Last Point `Shift`, Angle Snap from Last Point `Ctrl`, Square Aspect `Shift`, Draw From Center `Ctrl`, Rotate Shape `Alt`, Move Origin `Space`) are pointer modifiers with no row in §5, and their rebinding is the `modifiers` field of the keymap record (`selection/drop-and-modifiers.md` §4A, ADR-1194), applied to these rows as well. `C` held during a drag of Rectangle, FilledRectangle or RectangularMarquee sets the corner radius (§5.3 of that file, ADR-1183); like Shift it is a drag-phase modifier and not a row of §5.

3.5 Selection combine modifiers are pointer modifiers of `selection/state.md` (`MaskCombine`: Shift Add, Alt with Shift or a secondary-button drag Subtract, Ctrl with Shift Intersect, and Shift with the secondary button Intersect). They have no row in §5. Alt and Ctrl at a canvas press of a selection tool are the temporary switches of §3.1 only when held alone; with Shift they are combine chords (`selection/drop-and-modifiers.md` §5, ADR-1194). The other action modifiers (translate, scale, rotate, Auto Select Layer) are listed in `selection/drop-and-modifiers.md` §4.

## 4. Reserved chords

4.1 Reserved by the application, and not bindable: `Mod+Q` and `Alt+F4`.

4.2 Reserved by the platform, and not bindable: on the web, `Mod+T`, `Mod+Shift+T`, `Mod+R`, `Mod+L`,
`Mod+P`, `Mod+H`, `Mod+J`, `Mod+Shift+I`; on Windows, `Alt+Tab`, `Alt+F4` and the Windows key (the table of `platforms/technology-baseline.md`, not extended here). On macOS, `Mod+Space` (Spotlight): the second default chord of `cmd:ui.palette_open` (`classic-gaps/input-run-command.md` §2.1), which the command palette owns, is dropped there.

4.3 A default row that the platform reserves (`Mod+T`, `Mod+J`, `Mod+Shift+I` and `Mod+Shift+T`, `Mod+Shift+W` and the macOS chord `Mod+Space` on their platforms) or that the browser profile already assigns to another command (`Mod+Alt+N`, the browser alternative of `Mod+N`, which runs `cmd:sprite.create`: ADR-0024 item 2) is dropped
when the keymap is loaded on that platform, and the load reports the dropped row. The stored default
table is the same on every platform, so the saved keymap bytes of §2.3 do not change.

## 5. Default table

The table lists every command of `editor/pixel/` (127 identifiers) and the sixteen commands of other
owners with a default here (`cmd:history.*`, `cmd:project.*`, `cmd:document.create`, `cmd:ui.explain`, `cmd:viewport.*`). Each row is a command, its arguments, its context, and a chord or `unbound` with the reason. Tool keys are `cmd:tool.select` with the serial `ToolId` of `tools/stroke-model.md` §2; the default-key rules are `tools/navigation-picking.md` §6.

Rules applied to the owner-stated chords (the `Surfaces` lines of parts A to C):

- A chord that an owner states for a command is bound to that command when it is a chord of §1 and does
  not collide with a row above it: `Shift+C` is the slice tool (`cmd:tool.select`), and the slice drag is its gesture, so `cmd:slice.create` is unbound.
- `F2` is `cmd:tag.create` only. The tag properties dialog has no chord: it opens by a double-click on the tag
  header (`timeline/behaviour.md` §4.2), so `cmd:tag.set_properties` is unbound.
- `Delete` has one row per context: `Timeline:cel` removes the selected cels (`cmd:cel.delete`), `Timeline:frame`
  the selected frames (`cmd:frame.delete`), `Timeline:layer` the selected layers (`cmd:layer.delete`), `Timeline:slice`
  the selected slice (`cmd:slice.delete`, `timeline/behaviour.md` §2), and `Canvas` clears the masked pixels of the active
  cel (`cmd:image.clear`, `selection/commands.md` §5a, the reference editor's Edit > Delete, Del). The Canvas row clears pixels and
  keeps the selection; it never deselects (`Mod+D` is `cmd:mask.deselect`).
- `Space+Tab`, `Space+1..3` and `Space+N` are not chords of §1 and are unbound here (the tileset and tilemap modes are
  pointer controls, `tilemaps/tilesets.md` §4.3).
- `Mod+Delete` removes a frame (`cmd:frame.delete`) in the Global context. `Shift+H` and `Shift+V` flip the content
  horizontally and vertically (`cmd:transform.flip`, the reference editor's Edit > Flip Horizontal and Flip Vertical;
  verified 2026-12-07). Their Shift is a chord modifier outside a canvas gesture, so §3.4 is not affected.
- A modifier at a canvas press keeps the meaning of §3 (Alt, Space, Mod as holds; Shift as a constraint or
  a combine modifier of §3.5). A row that would give such a modifier another meaning during a gesture is
  unbound.

| Command | Arguments | Context | Chord | Source or reason |
|---|---|---|---|---|
| `cmd:brush.create_custom` | - | Global | `Mod+B` | brushes.md (owner-stated, S5) |
| `cmd:brush.delete` | - | Global | unbound | Delete in the brush panel context menu only |
| `cmd:brush.recolour` | - | Global | unbound | no default chord; reached by panel, tool, MCP, CLI |
| `cmd:brush.set_active` | - | Global | unbound | no default chord; reached by panel, tool, MCP, CLI |
| `cmd:cel.create` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:cel.delete` | - | Timeline:cel | `Delete` | timeline/behaviour.md §2 (Delete with cels selected) |
| `cmd:cel.link` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:cel.move` | - | Global | unbound | Ctrl-drag is a pointer gesture, not a key chord (ADR-0462); it is the temporary Move of §3.1 |
| `cmd:cel.set_properties` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:cel.unlink` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:clipboard.copy` | - | Global | `Mod+C` | S-KEYS |
| `cmd:clipboard.copy_merged` | - | Global | `Mod+Shift+C` | selection/clipboard.md (owner-stated) |
| `cmd:clipboard.cut` | - | Global | `Mod+X` | S-KEYS |
| `cmd:clipboard.import_system` | - | Global | unbound | no default chord; reached by gesture or dialog, MCP, CLI |
| `cmd:clipboard.layer_from_selection` | - | Global | `Mod+J` | selection/clipboard.md (owner-stated; reserved on web, §4.2) |
| `cmd:clipboard.layer_from_selection` | cut = true | Global | `Mod+Shift+J` | selection/clipboard.md (owner-stated) |
| `cmd:clipboard.paste` | - | Global | `Mod+V` | S-KEYS |
| `cmd:clipboard.new_sprite_from_selection` | - | Global | `Mod+Alt+N` | classic-gaps/transfer-profile.md (owner-stated, ADR-1153); dropped on the web, where `Mod+Alt+N` is the browser alternative of `Mod+N`, New sprite (`cmd:sprite.create`, §4.3), and the menu entry is the surface |
| `cmd:clipboard.paste_as_new_layer` | - | Global | `Mod+Shift+V` | selection/clipboard.md (owner-stated) |
| `cmd:clipboard.paste_as_new_sprite` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:color.pick_screen` | - | Global | unbound | no default chord; reached by the pick button of the colour popup (classic-gaps/colour-ui.md) |
| `cmd:color.reset` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:color.set_background` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:color.set_foreground` | - | Global | unbound | no default chord; reached by gesture or dialog, MCP, CLI |
| `cmd:color.swap` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:document.create` | - | Global | unbound | no default chord; `Mod+N` is New sprite (`cmd:sprite.create`, ADR-1156); reached by the project explorer, MCP, CLI |
| `cmd:draw.fill` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:draw.gradient` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:draw.stroke` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:draw.text` | - | Global | unbound | no default chord; Edit > Insert Text and the Text tool (`T` selects the tool) reach it (the reference editor's documentation names no chord for Insert Text); MCP, CLI |
| `cmd:frame.create` | - | Global | `Mod+Shift+F` | Verified S-KEYS |
| `cmd:frame.create` | - | Global | `Alt+N` | cmd surfaces (timeline/menu) |
| `cmd:frame.create_empty` | - | Global | `Alt+B` | classic-gaps/frame-layer-tag-commands.md §3 (the reference editor's New Empty Frame, Alt+B) |
| `cmd:frame.delete` | - | Global | `Mod+Delete` | Eidovra decision (§5.3) |
| `cmd:frame.delete` | - | Timeline:frame | `Delete` | timeline/behaviour.md §2 (Delete with frames selected) |
| `cmd:frame.duplicate` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:frame.move` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:frame.play` | - | Timeline | `Space` | timeline/behaviour.md (Space plays; a hold of Space is the Hand, shortcuts §3) |
| `cmd:frame.reverse` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:frame.seek` | first | Global | `Home` | Verified S-KEYS |
| `cmd:frame.seek` | last | Global | `End` | Verified S-KEYS |
| `cmd:frame.seek` | next | Global | `Period` | Verified S-KEYS |
| `cmd:frame.seek` | previous | Global | `Comma` | Verified S-KEYS |
| `cmd:frame.set_duration` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:frame.set_user_data` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:frame.stop` | - | Timeline | `Escape` | timeline/behaviour.md §2 (Escape stops playback), timeline/playback.md |
| `cmd:grid.reset` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:grid.set` | - | Global | `Mod+Shift+G` | Eidovra decision (§5.3) |
| `cmd:guide.clear` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:guide.create` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:guide.delete` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:guide.move` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:history.redo` | - | Global | `Mod+Shift+Z` | S-KEYS; ui:menu.edit.redo |
| `cmd:history.undo` | - | Global | `Mod+Z` | S-KEYS; ui:menu.edit.undo |
| `cmd:image.brightness_contrast` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.canvas_size` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.clear` | - | Canvas | `Delete` | selection/commands.md §5a; the reference editor's Edit > Delete (Del); clears the masked pixels of the active cel (`OpScope::Cels`) |
| `cmd:image.color_curve` | - | Global | `Mod+M` | Edit > Adjustments (owner-stated) |
| `cmd:image.convert_mode` | - | Global | unbound | no default chord; reached by gesture or dialog, MCP, CLI |
| `cmd:image.convolution` | - | Global | `F9` | Edit > FX (owner-stated) |
| `cmd:image.create_derived_layer` | - | Global | unbound | no default chord; reached by panel (render bindings), MCP, CLI |
| `cmd:image.crop` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.despeckle` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.flatten` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.hue_saturation` | - | Global | `Mod+U` | Edit > Adjustments (owner-stated) |
| `cmd:image.invert` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:image.outline` | - | Global | `Shift+O` | Edit > FX (owner-stated) |
| `cmd:image.quantize` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:image.replace_color` | - | Global | unbound | no default chord; reached by gesture or dialog, MCP, CLI |
| `cmd:image.sprite_size` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:image.trim` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:layer.convert_background` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:layer.convert_to_tilemap` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:layer.create` | - | Global | `Shift+N` | layers.md / timeline/index.md (owner-stated) |
| `cmd:layer.delete` | - | Timeline:layer | `Delete` | timeline/behaviour.md §2 (Delete with layers selected); no Global chord; reached by menu, panel, MCP, CLI |
| `cmd:layer.duplicate` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:layer.group` | - | Global | `Mod+G` | layers (owner-stated; decision) |
| `cmd:layer.move` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:layer.set_properties` | - | Global | `Shift+P` | layers (owner-stated); the key opens the Layer Properties dialog `ui:control.layer.properties` of the active layer, which sends the command on OK (ADR-1648) |
| `cmd:layer.solo` | - | Global | unbound | no default chord; the reference editor's sources name none (classic-gaps/frame-layer-tag-commands.md §2); reached by menu, the Alt-click on the eye icon, MCP, CLI |
| `cmd:layer.ungroup` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:mask.delete_saved` | - | Global | unbound | menu only; Delete on the canvas is `cmd:image.clear` (its own row), which clears the pixels and keeps the selection |
| `cmd:mask.deselect` | - | Global | `Mod+D` | S-KEYS |
| `cmd:mask.invert` | - | Global | `Mod+Shift+I` | selection/commands.md (owner-stated; reserved on web, §4.2) |
| `cmd:mask.load` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:mask.magic_wand` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:mask.modify` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:mask.move` | - | Global | unbound | no default chord; reached by gesture or dialog, MCP, CLI |
| `cmd:mask.reselect` | - | Global | `Mod+Shift+D` | selection/commands.md (owner-stated) |
| `cmd:mask.save` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:mask.select_all` | - | Global | `Mod+A` | S-KEYS |
| `cmd:mask.select_by_color` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:mask.select_rounded_rect` | - | Global | unbound | no default chord; reached by the Rectangular Marquee tool with a corner radius, MCP, CLI |
| `cmd:mask.select_ellipse` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:mask.select_lasso` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:mask.select_layer_content` | - | Global | unbound | Ctrl at a canvas press is the temporary Move (navigation-picking §5.2), so no canvas chord picks layer content; the Ctrl-click that picks a layer or cel is a Timeline gesture (timeline/behaviour.md), not a row of this table |
| `cmd:mask.select_polygon` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:mask.select_rect` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:onion.set` | toggle | Global | `F3` | timeline (owner-stated) |
| `cmd:project.new` | - | Global | unbound | no default chord on either profile (ADR-0024 item 2): `Mod+N` is New sprite and `Mod+Alt+N` is its browser alternative; New project is reached by `ui:menu.file.new_project`, MCP and CLI, and a user binds a chord with `cmd:prefs.keymap_bind` |
| `cmd:project.close` | - | Global | `Mod+W` | Eidovra decision (§5.3) |
| `cmd:project.open` | - | Global | `Mod+O` | S-KEYS; ui:menu.file.open |
| `cmd:project.save` | - | Global | `Mod+S` | S-KEYS; ui:menu.file.save |
| `cmd:project.save_as` | - | Global | `Mod+Shift+S` | S-KEYS; ui:menu.file.save_as |
| `cmd:sheet.export` | - | Global | `Mod+Shift+E` | Eidovra decision (§5.3) |
| `cmd:sheet.import` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:slice.copy` | - | Timeline:slice | `Mod+C` | classic-gaps/slice-ops.md (a slice selection; `Global` `Mod+C` stays `cmd:clipboard.copy`) |
| `cmd:slice.duplicate` | - | Global | unbound | no default chord (`Mod+D` is `cmd:mask.deselect`); reached by menu, MCP, CLI |
| `cmd:slice.move` | - | Global | unbound | the drag is the tool gesture (slice-ops.md); reached by tool, MCP, CLI |
| `cmd:slice.paste` | - | Timeline:slice | `Mod+V` | classic-gaps/slice-ops.md (a slice selection; `Global` `Mod+V` stays `cmd:clipboard.paste`) |
| `cmd:slice.create` | - | Global | unbound | Shift+C selects the slice tool; the drag is the tool gesture (slices.md) |
| `cmd:slice.delete` | - | Timeline:slice | `Delete` | timeline/behaviour.md §2 (Delete with a slice selected) |
| `cmd:slice.delete_key` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:slice.set_key` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:slice.set_properties` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:sprite.assign_profile` | - | Global | unbound | no default chord; reached by dialog, MCP, CLI |
| `cmd:sprite.close_all` | - | Global | `Mod+Shift+W` | classic-gaps/file-commands.md §4 (the reference editor's Close All, Ctrl+Shift+W); dropped on the web, where `Mod+Shift+W` is reserved (§4.3), and the menu row is the surface |
| `cmd:sprite.convert_profile` | - | Global | unbound | no default chord; reached by dialog, MCP, CLI |
| `cmd:sprite.create` | - | Global | `Mod+N` | the reference editor's File > New (Ctrl+N), the New Sprite command of REQ-PXL-497 (ADR-1156) |
| `cmd:sprite.delete` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:sprite.duplicate` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:sprite.export_file` | - | Global | `Mod+E` | Eidovra decision (§5.3) |
| `cmd:sprite.import` | - | Global | unbound | no default chord; reached by menu, tool, MCP, CLI |
| `cmd:sprite.import_drop` | - | Global | unbound | no default chord; reached by a file drop on the timeline, MCP, CLI (classic-gaps/frame-layer-tag-commands.md §6) |
| `cmd:sprite.import_sequence` | - | Global | unbound | no default chord; reached by File > Open with confirmation, MCP, CLI |
| `cmd:sprite.reopen_closed` | - | Global | `Mod+Shift+T` | classic-gaps/session-help.md (owner-stated, ADR-1150); dropped on the web (§4.2, §4.3), where the menu entry is the surface |
| `cmd:sprite.repeat_last_export` | - | Global | `Mod+Shift+X` | classic-gaps/file-commands.md §3 (the reference editor's Repeat Last Export, Ctrl+Shift+X) |
| `cmd:sprite.resize_canvas` | - | Global | `Mod+Shift+R` | Eidovra decision (§5.3) |
| `cmd:sprite.set_properties` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:sprite.transfer` | - | Global | unbound | no default chord; reached by timeline copy and paste, MCP, CLI |
| `cmd:tag.create` | - | Global | `F2` | timeline/tags (owner-stated) |
| `cmd:tag.delete` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:tag.set_properties` | - | Global | unbound | double-click on the tag header (timeline/behaviour.md §4.2); F2 is `cmd:tag.create` only |
| `cmd:tilemap.create` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:tilemap.resize` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:tilemap.set_cells` | - | Global | unbound | no default chord; reached by panel, tool, MCP, CLI |
| `cmd:tilemap.set_edit_mode` | - | Global | unbound | pointer controls of the tileset panel (tilemaps/tilesets.md §4.3); no Space chord, since Space+Tab and Space+1..3 are not chords of §1 |
| `cmd:tileset.create` | - | Global | unbound | pointer control of the tileset panel (tilemaps/tilesets.md §4.3); no Space chord, since Space+N is not a chord of §1 |
| `cmd:tileset.delete` | - | Global | unbound | no default chord; reached by menu, panel, MCP, CLI |
| `cmd:tileset.remove_unused` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:tileset.set_properties` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:tileset.write_tile` | - | Global | unbound | no default chord; reached by panel, MCP, CLI |
| `cmd:tool.restore` | - | Hold | unbound | issued by the release of a Hold binding, not by a key (navigation-picking.md §5.2) |
| `cmd:tool.restore` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:tool.select` | temporary, Eyedropper | Hold | `Hold:Alt` | navigation-picking.md §5.2 |
| `cmd:tool.select` | temporary, Hand | Hold | `Hold:Space` | navigation-picking.md §5.2 |
| `cmd:tool.select` | temporary, Move | Hold | `Hold:Mod` | navigation-picking.md §5.2 (not on rectangle or ellipse tools) |
| `cmd:tool.select` | tool = contour | Global | `D` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = curve | Global | `Shift+L` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = ellipse (second press: filled_ellipse) | Global | `Shift+U` | navigation-picking.md §6 (Eidovra decision) |
| `cmd:tool.select` | tool = eraser | Global | `E` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = eyedropper | Global | `I` | navigation-picking.md §6 (S2, S8) |
| `cmd:tool.select` | tool = hand | Global | `H` | navigation-picking.md §6 (S8) |
| `cmd:tool.select` | tool = line | Global | `L` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = move | Global | `V` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = pencil | Global | `B` | navigation-picking.md §6 (S2; ADR-0455) |
| `cmd:tool.select` | tool = polygon | Global | `Shift+D` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = rectangle (second press: filled_rectangle) | Global | `U` | navigation-picking.md §6 (S2, S8) |
| `cmd:tool.select` | tool = rectangular_marquee | Global | `M` | navigation-picking.md §6 (S2) |
| `cmd:tool.select` | tool = slice | Global | `Shift+C` | navigation-picking.md §6 (S2); slices.md |
| `cmd:tool.select` | tool = spray | Global | `Shift+B` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = paint_bucket | Global | `G` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = gradient | Global | `Shift+G` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = blur (second press: jumble) | Global | `R` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = lasso | Global | `Q` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = elliptical_marquee | Global | `Shift+M` | navigation-picking.md §6 (data/gui.xml, ADR-1181) |
| `cmd:tool.select` | tool = polygonal_lasso | Global | `Shift+Q` | navigation-picking.md §6 (data/gui.xml, ADR-1181) |
| `cmd:tool.select` | tool = magic_wand | Global | `W` | navigation-picking.md §6 (data/gui.xml) |
| `cmd:tool.select` | tool = text | Global | `T` | navigation-picking.md §6 (Text Tool page, data/gui.xml, ADR-1181) |
| `cmd:tool.select` | tool = tile_draw | Global | unbound | navigation-picking.md §6: no default key documented |
| `cmd:tool.select` | tool = brush | Global | unbound | navigation-picking.md §6: no default key (ADR-1552) |
| `cmd:tool.select` | tool = select_by_color | Global | unbound | navigation-picking.md §6: no default key (ADR-1552) |
| `cmd:tool.select` | tool = zoom | Global | `Z` | navigation-picking.md §6 (S2) |
| `cmd:tool.simulate_button` | button = primary | Hold | unbound | classic-gaps/input-run-command.md §6 (REQ-PXL-941): the reference editor's "Trigger Left Mouse Button" has no key; a user binds a `Hold:<chord>` in the Canvas context |
| `cmd:tool.simulate_button` | button = secondary | Hold | unbound | classic-gaps/input-run-command.md §6 (REQ-PXL-941): the reference editor's "Trigger Right Mouse Button" has no key; a user binds a `Hold:<chord>` in the Canvas context |
| `cmd:tool.set_settings` | - | Global | unbound | no default chord; reached by panel, tool, MCP, CLI |
| `cmd:tool.set_symmetry` | - | Global | unbound | no default chord; reached by tool options bar, Brush panel, MCP, CLI |
| `cmd:tool.set_show` | option Extras, Toggle | Global | `Mod+H` | the reference editor's Show Extras (Ctrl+H); `ui:menu.view.show_extras` (classic-gaps/view.md §3.3) |
| `cmd:tool.set_show` | option LayerEdges, SelectionEdges, AutoGuides, BrushPreview, BrushPreviewInPreview | Global | unbound | The reference editor binds no chord to these; reached by the View > Show submenu, MCP, CLI |
| `cmd:brush.save_slot`, `cmd:brush.set_slot_lock`, `cmd:brush.apply_slot`, `cmd:brush.delete_slot`, `qry:brush.slots` | - | Global | unbound | no default chord; reached by the brush bar, MCP, CLI (classic-gaps/brush-slots.md) |
| `cmd:brush.transform` | op FlipX, FlipY, FlipDiagonal, Rotate90Cw | Canvas, `Hold:Space` | unbound | fixed gesture while Space is held: X or H, Y or V, D, R (classic-gaps/brush-slots.md §4 rule 4); a fixed, non-rebindable viewport gesture and not a keymap chord (ADR-1200) |
| `cmd:tool.set_tiled_mode` | - | Global | unbound | no default chord; the reference editor's documentation names none (classic-gaps/view.md §3); reached by View menu, MCP, CLI |
| `cmd:ui.explain` | - | Tooltip | `F1` | WG-6857 (ADR-1553, owner decision of 2026-12-13): expands the tooltip of the element under the pointer or in focus; the context `Tooltip` exists only while a tooltip target exists, so `F1` stays `cmd:ui.palette_open` in `Global` with no target (`frontend/design-system/chrome.md` section 3.4); only a function key, alone or with `Mod`, `Shift` or `Alt`, may be bound |
| `cmd:transform.apply` | - | Global | `Mod+T` | Edit > Transform (owner-stated; reserved on web, §4.2) |
| `cmd:transform.flip` | axis = Horizontal, target = Mask | Global | `Shift+H` | the reference editor's Edit > Flip Horizontal (Shift+H, verified 2026-12-07); the target is the payload rule of transform/transform.md §5 |
| `cmd:transform.flip` | axis = Vertical, target = Mask | Global | `Shift+V` | the reference editor's Edit > Flip Vertical (Shift+V, verified 2026-12-07); the target is the payload rule of transform/transform.md §5 |
| `cmd:transform.move` | - | Global | unbound | no default chord; reached by tool, MCP, CLI |
| `cmd:transform.rotate_quarter` | - | Global | unbound | no default chord; reached by menu, MCP, CLI |
| `cmd:viewport.fit` | - | Global | `Mod+0` | frontend/viewport/commands.md |
| `cmd:viewport.set_overlay` | overlay Grid, Toggle | Global | `Mod+Quote` | Eidovra decision (§5.3) |
| `cmd:viewport.set_zoom` | step Actual | Global | `Mod+1` | frontend/viewport/commands.md |
| `cmd:viewport.set_zoom` | step Level(1) | Canvas | `1` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151; Eidovra decision) |
| `cmd:viewport.set_zoom` | step Level(2) | Canvas | `2` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151) |
| `cmd:viewport.set_zoom` | step Level(4) | Canvas | `3` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151) |
| `cmd:viewport.set_zoom` | step Level(8) | Canvas | `4` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151) |
| `cmd:viewport.set_zoom` | step Level(16) | Canvas | `5` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151) |
| `cmd:viewport.set_zoom` | step Level(32) | Canvas | `6` | classic-gaps/view.md §2.1 (REQ-PXL-807, ADR-1151) |
| `cmd:viewport.set_zoom` | hold-zoom gesture | Hold | unbound | classic-gaps/view.md §2.2 (REQ-PXL-808): the Zoom page names no chord, so a user binds a `Hold:<chord>` in the Canvas context |
| `cmd:viewport.set_zoom` | step In | Global | `Mod+Equal` | S-KEYS; frontend/viewport/commands.md |
| `cmd:viewport.set_zoom` | step Out | Global | `Mod+Minus` | S-KEYS; frontend/viewport/commands.md |
| `cmd:model.import` | - | Global | `Mod+Shift+M` | I13, owner-decided 2026-12-12 (the reference editor's convention: Mod+Shift for the import-class commands, as `Mod+Shift+O` is not free on the web; no shadowing: `Mod+M` is `cmd:mask.*`, `Shift+M` is a tool) |
| `cmd:render.canonical` | - | Global | `F4` | I13: render the pixel preview; a bare function key like `F2` (tag) and `F3`; `F5` to `F7` and `F12` are browser keys, `F8` the canvas cursor, `F10` the menu bar, `F11` fullscreen |
| `cmd:render.directional_render` | - | Global | `Shift+F4` | I13: the all-directions variant of `F4` |
| `cmd:bake.rebake` | - | Global | `Mod+Shift+B` | I13: re-bake the cels of the layer from their source product; `Mod+B` is `cmd:brush.create_custom`, `Shift+B` the spray tool, and `Mod+Shift+B` is free in §5 |


Default chords of the commands added by the expansion (I13, owner-decided 2026-12-12; the owner may rebind any of them later, and no owner review gate holds the merge): only the four rows of `cmd:model.import`, `cmd:render.canonical`, `cmd:render.directional_render` and `cmd:bake.rebake` above have one, chosen so that none shadows an existing row or the Alt rules of AC-PXL-701.4. Every other new command (the `fx`, `smart`, `vector`, `dither`, `hw`, `font`, `refboard`, `input`, `catalog`, `dep`, `scene`, `tilelayer`, `tilerule`, `anim` and `rig` additions, the camera, lighting, material and channel commands, and the project batch commands) has no default chord and is reached by menu, panel, MCP and CLI; a user binds one with `cmd:prefs.keymap_bind`. The gizmo keys `W`, `E`, `R` of `frontend/viewport/shared-rules.md` and the animation keys `K`, `[` and `]` are unchanged.

Keys in the default table that the platform reserves are handled by §4.3. Scripting commands have no
default chord (ADR-1237, `classic-gaps/scripting.md` §6); a script or a plugin command can be bound with `cmd:prefs.keymap_bind`.

Sections 6 to 9 (requirements, tests, platform notes and references) are in `shortcuts/requirements.md`; their numbering is kept, so a reference to `shortcuts/index.md` §6 to §9 reads there.
