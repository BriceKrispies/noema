# Colour state, tool settings and colour sampling

Owner: PXL (Part A). Namespaces `color`, `tool`. The types here are session state (contracts.md
§3): they are never persisted in a document, and changing them is not an undoable command.
Persisted preferences (last used tool settings) are owned by PER and UI. [checks: PC-C1-1, PC-C1-2]

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-035 | Foreground and background colour |
| Requirement | REQ-PXL-036 | Colour sampling (eyedropper query) and assignment |
| Requirement | REQ-PXL-037 | Tool settings: storage, validation, defaults |
| Requirement | REQ-PXL-051 | Boundary conversion of session colours to the sprite mode |
| Command | cmd:color.set_foreground | Set the foreground colour |
| Command | cmd:color.set_background | Set the background colour |
| Command | cmd:color.swap | Swap foreground and background |
| Command | cmd:color.reset | Reset to the default black and white |
| Command | cmd:color.pick | Sample a pixel by the pick mode and the sample source, and assign it (`classic-gaps/tool-options.md`) |
| Command | cmd:tool.set_drop | Set the session selection drop mode (`selection/drop-and-modifiers.md`) |
| Command | cmd:tool.select | Make a tool the active tool |
| Command | cmd:tool.set_settings | Replace the settings of one tool |
| Command | cmd:tool.restore | Return to the tool active before a temporary switch |
| Command | cmd:tool.set_symmetry | Set the session symmetry (ADR-0472) |
| Query | qry:tool.state | Read the tool state (active tool, previous tool, symmetry) |
| Query | qry:color.sample | Read the colour of a pixel |
| Query | qry:tool.list | Read all tool settings |
| Invariant | INV-PXL-006 | Colour values always match their mode |

## 2. Colour types

The colour value of every drawing command is RAS's `type:PixelValue` (`raster/pixel-buffer.md`,
the enum of `Rgba(Rgba8)`, `Gray(Gray8)`, `Indexed(PaletteIndex)`). PXL does not define a second
colour value type. The variant must match the mode of the target sprite (ADR-0453).

### type:ColorState

- **Owner:** PXL

The session foreground and background colours.

```rust
pub struct ColorState {
    pub foreground: PixelValue,
    pub background: PixelValue,
    pub foreground_model: ColourModel,   // classic-gaps/tool-options.md §2; Rgb unless the last change was cmd:color.pick in HSV or HSL
    pub background_model: ColourModel,
}
```

### type:SampleSource

- **Owner:** PXL

Where a sample or a paint bucket fill reads its pixels from.

```rust
pub enum SampleSource {
    Layer,              // the target layer's cel only
    VisibleComposite,   // the composite of all visible layers at the frame (RAS compositing)
}
```

## 3. Tool settings

### type:ToolSettings

- **Owner:** PXL

The settings snapshot of one tool. `SessionState` (ARCH) holds
`tool_settings: OrdMap<ToolId, ToolSettings>` with one entry for every `ToolId`. A stroke copies
the entry for its tool into its payload (`stroke-model.md` §2).

```rust
pub struct ToolSettings {
    pub tool: ToolId,
    pub brush: BrushChoice,              // brushes.md §2; used by stroke tools
    pub ink: InkMode,                    // ink-modes.md §1; used by every tool that paints except Eraser, Blur, Jumble
    pub pixel_perfect: bool,             // Pencil and Eraser only
    pub shade_ramp: Vec<PixelValue>,      // Shading ink only; ordered, see ink-modes.md §4
    pub spray_density: u8,               // Spray only: dots per tick, 1..=100
    pub fill_tolerance: u8,              // PaintBucket only: 0..=255
    pub fill_contiguous: bool,           // PaintBucket only
    pub fill_sample: SampleSource,       // PaintBucket only
    pub gradient_kind: GradientKind,     // Gradient only (fill-gradient-effects.md §3)
    pub shape_rotation: f64,             // radians, finite, |θ| ≤ π; Rectangle, FilledRectangle, Ellipse, FilledEllipse only
    pub dynamics: DynamicsSettings,      // symmetry-dynamics.md §3; stroke tools only
    pub shape_filled: bool,              // Contour and Polygon only: true also fills the interior (shapes.md §4.2, ADR-1182)
    pub corner_radius: u16,              // pixels; Rectangle, FilledRectangle and RectangularMarquee only (shapes.md §4.3, ADR-1183)
    pub text: TextSettings,              // Text only (tools/text-tool.md §2)
    pub pick_mode: PickMode,             // Eyedropper only (classic-gaps/tool-options.md §2)
    pub pick_source: PickSource,         // Eyedropper only
    pub move_auto_select: bool,          // Move only
    pub fill_connectivity: Connectivity, // PaintBucket only
    pub fill_stop_at_grid: bool,         // PaintBucket only
    pub gradient_dither: GradientDither, // Gradient only
    pub ink_opacity: u8,                 // the Opacity field of the context bar, 0..=255 (tools/ink-modes.md §2.6, REQ-PXL-1100); the tools that use an ink
}
```

### type:ToolState

- **Owner:** PXL

Symmetry is not in `ToolSettings`: it is one session value in `ToolState` (ADR-0472), so switching tools does not
change the mirror axes. The selection drop mode (Opaque or Transparent and the transparent colour) is a session value too (`drop`): the pixel editor selection tools and the Move tool share one setting, so it is not a field of one tool's entry. [checks: PC-C1-3, AC-PXL-038.2]

```rust
pub struct ToolState {
    pub active: ToolId,                  // the active tool
    pub previous: Option<ToolId>,        // set only by a temporary switch (navigation-picking.md §5.2)
    pub symmetry: SymmetrySettings,      // symmetry-dynamics.md §2; one value for the session
    pub drop: SelectionDrop,             // selection/drop-and-modifiers.md §2; one value for the session, like symmetry
    pub show: ShowOptions,               // classic-gaps/view.md §3.3: the View > Show toggles (REQ-PXL-877); one value for the session
    pub brush_session: BrushSession,     // classic-gaps/brush-slots.md §2: the brush transform and the brush slots (REQ-PXL-872, REQ-PXL-873); session only
}
```

`SessionState` (ARCH) holds one `tool: ToolState` field and one `colour: ColorState` field. ARCH owns `SessionState`;
this part defines the two types it holds (`_interfaces.md`).

Validation (`err:tool.setting_out_of_range`, `err:tool.invalid_combination`), applied by
`cmd:tool.set_settings` and re-applied by every drawing command: [checks: AC-PXL-037.4]

1. `tool` equals the key under which the settings are stored.
2. `pixel_perfect` is `true` only for Pencil and Eraser; otherwise err:tool.invalid_combination.
3. A non-empty `shade_ramp` has 2 to 256 entries, all of one `PixelValue` variant, with no duplicate
   entries. If `ink` is `Shading` the ramp must have 2 to 256 entries. Violations return
   err:tool.setting_out_of_range.
4. `spray_density` is in `1..=100`; `fill_tolerance` is in `0..=255` (type-enforced).
5. `brush` passes `brushes.md` §2 validation.
6. `dynamics` passes `symmetry-dynamics.md` validation; `shape_rotation` is finite and `|θ| ≤ π`, else
   err:tool.setting_out_of_range.
7. The six option fields before `ink_opacity` (`pick_mode`, `pick_source`, `move_auto_select`, `fill_connectivity`, `fill_stop_at_grid`, `gradient_dither`) and `ink_opacity` itself (a `u8`, every value valid) have finite types and no validation rule; their meaning is in `classic-gaps/tool-options.md`.
8. Fields that a tool does not use keep their stored value. Rule 2 is the only rule that depends on the tool; every other rule is a range or shape rule on the field itself and is applied to a field whether or not the tool uses it (ADR-1643 item 1), so an unused `spray_density` outside `1..=100`, an unused non-finite `shape_rotation` and an unused `text` outside its ranges are refused with `err:tool.setting_out_of_range`. `shape_rotation` is stored for every tool and read only by the four rectangle and ellipse tools.
   `shape_filled` is read only by Contour and Polygon, `corner_radius` only by Rectangle, FilledRectangle and RectangularMarquee, and `text` only by Text; each is stored for every tool. `corner_radius` is a `u16` and every value is valid (the effective radius is clamped by the shape, `shapes.md` §4.3). [checks: AC-PXL-037.6]
8. `text` passes the ranges of `tools/text-tool.md` §2.2 (size, stroke width, fill or stroke on), else err:tool.setting_out_of_range; a `FontRef` that names no font is not a setting error and is refused by `cmd:draw.text` (err:draw.font_unavailable).
[checks: PC-C1-4, PC-C1-5, PC-C1-6, AC-PXL-037.5, AC-PXL-037.7, AC-PXL-037.8]

## 4. Defaults

| Field | Default |
|---|---|
| `foreground` | `Rgba(0, 0, 0, 255)` |
| `background` | `Rgba(255, 255, 255, 255)` |
| `brush` | `BrushChoice { source: BrushSource::BuiltIn(BuiltInBrush { shape: Round, diameter: 1, angle: 0.0 }), pattern_alignment: PatternAlignment::PaintBrush }` (`brushes.md` §2; the alignment is used only by Pattern bodies, and `PaintBrush` is the Eidovra default because it stamps the pattern like a regular brush) |
| `ink` | `Simple` |
| `pixel_perfect` | `false` |
| `shade_ramp` | empty |
| `spray_density` | 10 |
| `fill_tolerance` | 0 |
| `fill_contiguous` | `true` |
| `fill_sample` | `Layer` |
| `gradient_kind` | `Linear` |
| `shape_rotation` | `0.0` |
| `dynamics` | no sources (`symmetry-dynamics.md` §3.4) |
| `shape_filled` | `true` (pixel editor fills Contour and Polygon: ADR-1182) |
| `corner_radius` | `0` |
| `text` | `TextSettings` of `tools/text-tool.md` §2.2: bundled `InterRegular`, size 16, bold off, italic off, antialias on, hinting off, ligatures on, fill on, stroke off, stroke width 1 |
| `pick_mode` | `Rgb` |
| `pick_source` | `AllLayers` |
| `move_auto_select` | `false` |
| `fill_connectivity` | `Four` |
| `fill_stop_at_grid` | `false` |
| `gradient_dither` | `NoDither` |
| `ink_opacity` | `255` (the Opacity field shows 100 percent) |
| `foreground_model`, `background_model` | `ColourModel { Rgb, 0.0, 0.0, 0.0 }` |
| `ToolState.drop` | `SelectionDrop { Transparent, None, true }` (`selection/drop-and-modifiers.md` §2) |
| `ToolState.active` | `Pencil` |
| `ToolState.previous` | `None` |
| `ToolState.symmetry` | all four toggles off (the two axes and the two diagonals), both axes `None` (`symmetry-dynamics.md` §2) |
| `ToolState.show` | `ShowOptions` of `classic-gaps/view.md` §3.3: extras on, layer edges off, selection edges on, auto guides on, brush preview on, brush preview in the Preview window off |

Every `ToolId` variant has its own `ToolSettings` with the values of the table above. The defaults for the
pixel editor-documented facts (Simple ink as the default ink) follow S3 in `baseline.md`. The other defaults are
Eidovra decisions, recorded in the parity matrix. The default active tool `Pencil` is an Eidovra decision: the
baseline documents no default tool (`baseline.md` §2.2).

The defaults of the table, restated (`ToolState.active` `Pencil`, `previous` `None`, `symmetry` all toggles off, `drop` `SelectionDrop(Transparent, None, true)`, `show` the defaults of `classic-gaps/view.md` §3.3: `tool_state.default`, the initial value of `SessionState.tool`). A `ToolSettings` of tool `T` holds the defaults of every row; `tool_settings.initial` has one entry for every one of the 29 `ToolId` variants (`stroke-model.md` section 2), as section 3 states.
The `Dynamic` rows are those of `tools/symmetry-dynamics.md` section 3.4 and the brush is the built-in round brush of diameter 1 (`brushes.md` section 2).

```noema colour.defaults
def tool_state.default :: tool_state.
tool_state.default := ToolState(Pencil(), None(), SymmetrySettings(false, false, None(), None(), false, false), SelectionDrop(Transparent(), None(), true), show_options.default, BrushSession(BrushTransform(false, false, false), map.empty())).

def colour_state.default :: color_state.
colour_state.default := ColorState(Rgba(Rgba8(0, 0, 0, 255)), Rgba(Rgba8(255, 255, 255, 255)), ColourModel(Rgb(), 0.0, 0.0, 0.0), ColourModel(Rgb(), 0.0, 0.0, 0.0)).

def tool_settings.default :: tool_id -> tool_settings.
tool_settings.default(Tool) :=
    ToolSettings(Tool,
        BrushChoice(BuiltIn(BuiltInBrush(Round(), 1, 0.0)), PaintBrush()),
        Simple(), false, array.empty(), 10, 0, true, Layer(), Linear(), 0.0,
        DynamicsSettings(Dynamic(None(), 0.0, 1.0, 1.0, 1.0), Dynamic(None(), 0.0, 1.0, 0.0, 0.0), Dynamic(None(), 0.0, 1.0, 1.0, 1.0), Dynamic(None(), 0.0, 1.0, 0.0, 1.0)),
        true, 0, text_settings.default, Rgb(), AllLayers(), false, Four(), false, NoDither(), 255).

def tool_settings.with_default :: map(tool_id, tool_settings) -> tool_id -> map(tool_id, tool_settings).
tool_settings.with_default(M, Tool) := map.insert(M, Tool, tool_settings.default(Tool)).

def tool_settings.initial :: map(tool_id, tool_settings).
tool_settings.initial :=
    tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(tool_settings.with_default(map.empty(), Pencil()), Eraser()), Spray()), Line()), Curve()), Rectangle()), FilledRectangle()), Ellipse()), FilledEllipse()), Contour()), Polygon()), PaintBucket()), Gradient()), Blur()), Jumble()), Eyedropper()), Hand()), Zoom()), Move()), RectangularMarquee()), Lasso()), MagicWand()), Slice()), TileDraw()), EllipticalMarquee()), PolygonalLasso()), Text()), Brush()), SelectByColor()).
```


## 5. Mode conversion of colours

Session colours are stored in the mode they are given (RGBA, Gray or Indexed), with one condition: an `Indexed` colour is stored only with a `sprite` that names the palette its index is checked against, and without one the command returns `err:color.sprite_required` (the rule table of §6, ADR-1643 item 2). The boundary converts a colour to the target sprite's
mode when it builds a command payload; the core never converts (`stroke-model.md` §4 step 1 rejects
a mismatch). The conversion is RAS's, not PXL's: `raster/colour-modes.md` defines `rgba_to_gray`
(integer luminance), `gray_to_rgba`, `indexed_to_rgba` and `nearest_index` (squared Euclidean distance over the
integer Q12 OKLab tables, ties to the lowest index; contracts.md §11, ADR-0017, ADR-0361). PXL calls those functions
and adds no formula of its own.
Requirement REQ-PXL-051 covers the call sites. [checks: PC-C1-7, PC-C1-8, AC-PXL-035.3]

## 6. Commands and queries

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.shade_ramp_min` | `2` | entries | `REQ-PXL-037` |
| `limit.shade_ramp_max` | `256` | entries | `REQ-PXL-037` |
| `limit.spray_density_min` | `1` | dots per tick | `REQ-PXL-037` |
| `limit.spray_density_max` | `100` | dots per tick | `REQ-PXL-037` |
| `limit.symmetry_axis_max` | `131072` | pixels | `REQ-PXL-028` |
[checks: PC-C1-9, PC-C1-10, PC-C1-11, PC-C1-12, PC-C1-13]


### type:ColorCommand — Payload enum of the `color` namespace

- **Owner:** PXL

One variant per `cmd:color.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ColorCommand {
    SetForeground { colour: PixelValue, sprite: Option<Id<Sprite>> },
    SetBackground { colour: PixelValue, sprite: Option<Id<Sprite>> },
    Swap {  },
    Reset {  },
    Pick { sprite: Id<Sprite>, frame: Id<Frame>, layer: Option<Id<Layer>>, x: i32, y: i32, slot: ColourSlot, mode: PickMode, source: PickSource },
    PickScreen { sample: ScreenSample, slot: ColourSlot },
}
```

The variant `PickScreen` is defined in `classic-gaps/colour-ui.md` §9 (REQ-PXL-966).

### cmd:color.set_foreground — Set the foreground colour

- **Satisfies:** REQ-PXL-035, REQ-PXL-036
- **Gating:** REQ-PXL-035, REQ-PXL-036
- **Effects:** none
- **Limits:** none
- **Generator:** gen.SetForeground
- **Payload:** `{ colour: PixelValue, sprite: Option<Id<Sprite>> }`.
- **Result:** `ColorState` after the change.
- **Rule (every combination):**

  | `colour` variant | `sprite` | Outcome |
  |---|---|---|
  | RGBA or Gray | absent | stored |
  | RGBA or Gray | present | stored; the boundary converts it to the sprite mode when it builds a payload (ADR-0453) |
  | Indexed | absent | err:color.sprite_required |
  | Indexed | present, index valid for the sprite palette or the transparent index | stored |
  | Indexed | present, index not valid | err:color.index_out_of_range |
  | any | present, names no sprite | err:draw.target_not_found (checked first, before the variant and index rules; nothing is stored) |
[checks: AC-PXL-035.4, AC-PXL-035.5, AC-PXL-035.1]

- **Errors:** err:color.index_out_of_range, err:color.sprite_required, err:draw.target_not_found
- **Undo:** Not undoable (session state, contracts.md §3).
- **Surfaces:** Colour bar in the palette panel (click on a swatch, left button); MCP tool `color.set_foreground`; CLI `eidovra color set-foreground`. UI: the swatch handler of the colour bar; there is no menu item.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `colour.sprite_unknown(State, Sprite)` | `err:draw.target_not_found` | `AC-PXL-035.2` |
| 2 | `colour.is_indexed(Colour) and option.is_none(Sprite)` | `err:color.sprite_required` | `AC-PXL-035.2` |
| 3 | `colour.index_bad(State, Sprite, Colour)` | `err:color.index_out_of_range` | `AC-PXL-035.2` |
| 4 | `true` | `ok(colour.with_foreground(State, Colour), colour.state(colour.with_foreground(State, Colour)), [])` | `REQ-PXL-035`, `REQ-PXL-036`, `ADR-0453` |

The rows are the rule table of this command, in its order: the target check comes first (a `sprite` that names no sprite is refused before the variant and index rules), then the `Indexed` rules, then the stored case. `colour.index_valid` holds when the index is less than the palette length of the sprite or equals its transparent index. The result is the `ColorState` after the change. The colour is session state and emits no effect. [checks: PC-C1-14, PC-C1-15, AC-PXL-035.2, PC-C1-16]

```noema gen.SetForeground
def gen.SetForeground :: u64 -> u64 -> colour_payload.
gen.SetForeground(Seed, Case) :=
    colour_payload(rand.pick(seed.derive(Seed, "variant"), Case,
                       [ Rgba(Rgba8(rand.range(seed.derive(Seed, "r"), Case, 0, 255), rand.range(seed.derive(Seed, "g"), Case, 0, 255),
                                    rand.range(seed.derive(Seed, "b"), Case, 0, 255), 255))
                       , Gray(Gray8(rand.range(seed.derive(Seed, "v"), Case, 0, 255), 255)) ]),
                   None()).
```

The generator draws the valid cases of AC-PXL-035.1 (RGBA and Grayscale colours, no sprite). The `Indexed` cases and the named sprite of AC-PXL-035.2 are explicit values, not generated, because their validity depends on a sprite palette.

```noema color.set_foreground
def session_state.with_colour :: session_state -> color_state -> session_state.
session_state.with_colour(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), Value, animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def color_state.with_foreground :: color_state -> pixel_value -> color_state.
color_state.with_foreground(C, Value) := ColorState(Value, background(C), ColourModel(Rgb(), 0.0, 0.0, 0.0), background_model(C)).

def color_state.with_background :: color_state -> pixel_value -> color_state.
color_state.with_background(C, Value) := ColorState(foreground(C), Value, foreground_model(C), ColourModel(Rgb(), 0.0, 0.0, 0.0)).

def colour.state :: app_state -> color_state.
colour.state(S) := colour(session(S)).

def colour.with_foreground :: app_state -> pixel_value -> app_state.
colour.with_foreground(S, C) := app_state.with_session(S, session_state.with_colour(session(S), color_state.with_foreground(colour.state(S), C))).

def colour.is_indexed :: pixel_value -> bool.
colour.is_indexed(C) := case(C, [ Indexed(_) => true, Rgba(_) => false, Gray(_) => false ]).

def colour.is_transparent_index :: color_mode -> palette_index -> bool.
colour.is_transparent_index(M, I) := case(M, [ Indexed(T) => I == T, Rgba() => false, Grayscale() => false ]).

def palette.len :: palette -> int.
palette.len(P) := array.len(entries(P)).

def colour.index_int :: palette_index -> int.
colour.index_int(I) := case(I, [ PaletteIndex(V) => V ]).

def colour.index_in :: sprite -> pixel_value -> bool.
colour.index_in(Sp, C) :=
    case(C, [ Indexed(I) => ( palette.len(palette(Sp)) > colour.index_int(I) or colour.is_transparent_index(colour_mode(Sp), I) )
            , Rgba(_) => true, Gray(_) => true ]).

def colour.sprite_unknown :: app_state -> option(id(sprite)) -> bool.
colour.sprite_unknown(S, Sprite) := case(Sprite, [ None() => false, Some(Sp) => \+ sprite.known(S, Sp) ]).

def colour.index_bad :: app_state -> option(id(sprite)) -> pixel_value -> bool.
colour.index_bad(S, Sprite, C) :=
    colour.is_indexed(C) and case(Sprite, [ None() => false, Some(Sp) => \+ colour.index_valid(S, Sp, C) ]).

def colour.index_valid :: app_state -> id(sprite) -> pixel_value -> bool.
colour.index_valid(S, Sp, C) :=
    case(sprite.find(S, Sp), [ Some(X) => colour.index_in(X, C), None() => false ]).

```

### cmd:color.set_background — Set the background colour

- **Satisfies:** REQ-PXL-035, REQ-PXL-036
- **Gating:** REQ-PXL-035, REQ-PXL-036
- **Effects:** none
- **Limits:** none
- **Generator:** gen.SetBackground
- **Payload:** as `cmd:color.set_foreground`, with the same rule table.
- **Result:** `ColorState` after the change.
- **Errors:** err:color.index_out_of_range, err:color.sprite_required, err:draw.target_not_found
- **Undo:** Not undoable (session state).
- **Surfaces:** Colour bar (right-click on a swatch sets the background); MCP tool `color.set_background`; CLI `eidovra color set-background`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `colour.sprite_unknown(State, Sprite)` | `err:draw.target_not_found` | `AC-PXL-035.2` |
| 2 | `colour.is_indexed(Colour) and option.is_none(Sprite)` | `err:color.sprite_required` | `AC-PXL-035.2` |
| 3 | `colour.index_bad(State, Sprite, Colour)` | `err:color.index_out_of_range` | `AC-PXL-035.2` |
| 4 | `true` | `ok(colour.with_background(State, Colour), colour.state(colour.with_background(State, Colour)), [])` | `REQ-PXL-035`, `REQ-PXL-036`, `ADR-0453` |

The rows are the rule table of this command, in its order: the target check comes first (a `sprite` that names no sprite is refused before the variant and index rules), then the `Indexed` rules, then the stored case. `colour.index_valid` holds when the index is less than the palette length of the sprite or equals its transparent index. The result is the `ColorState` after the change. The colour is session state and emits no effect.

```noema gen.SetBackground
def gen.SetBackground :: u64 -> u64 -> colour_payload.
gen.SetBackground(Seed, Case) :=
    colour_payload(rand.pick(seed.derive(Seed, "variant"), Case,
                       [ Rgba(Rgba8(rand.range(seed.derive(Seed, "r"), Case, 0, 255), rand.range(seed.derive(Seed, "g"), Case, 0, 255),
                                    rand.range(seed.derive(Seed, "b"), Case, 0, 255), 255))
                       , Gray(Gray8(rand.range(seed.derive(Seed, "v"), Case, 0, 255), 255)) ]),
                   None()).
```

The generator draws the valid cases of AC-PXL-035.1 (RGBA and Grayscale colours, no sprite). The `Indexed` cases and the named sprite of AC-PXL-035.2 are explicit values, not generated, because their validity depends on a sprite palette.

### cmd:color.swap — Swap foreground and background

- **Satisfies:** REQ-PXL-035
- **Gating:** REQ-PXL-035
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`
- **Result:** `ColorState` after the swap.
- **Errors:** none
- **Undo:** Not undoable (session state).
- **Surfaces:** Colour bar swap control; MCP tool `color.swap`; CLI `eidovra color swap`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(colour.swapped(State), colour.state(colour.swapped(State)), [])` | `REQ-PXL-035`, `AC-PXL-035.1` |

The result is the `ColorState` after the swap: the foreground and background exchange their values (AC-PXL-035.1). Session state, no effect. [checks: PC-C1-17, AC-PXL-035.1]

### cmd:color.reset — Reset the colours to black and white

- **Satisfies:** REQ-PXL-035
- **Gating:** REQ-PXL-035
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`
- **Result:** `ColorState` with the §4 defaults for `foreground` and `background`.
- **Errors:** none
- **Undo:** Not undoable (session state).
- **Surfaces:** Colour bar reset control; MCP tool `color.reset`; CLI `eidovra color reset`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(colour.reset_state(State), colour.default_state(), [])` | `REQ-PXL-035`, `AC-PXL-035.1` |

The result is the `ColorState` with the defaults of section 4 (black foreground, white background). Session state, no effect. [checks: PC-C1-18, AC-PXL-035.1]

### type:ColorQuery — Payload enum of the `color` namespace

- **Owner:** PXL

One variant per `qry:color.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ColorQuery {
    Sample { sprite: Id<Sprite>, frame: Id<Frame>, source: SampleSource, layer: Option<Id<Layer>>, x: i32, y: i32 },
}
```

### qry:color.sample — Read the colour of one pixel

- **Satisfies:** REQ-PXL-036
- **Gating:** REQ-PXL-036
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, frame: Id<Frame>, source: SampleSource, layer: Option<Id<Layer>>, x: i32, y: i32 }`. `source` is the one `SampleSource` of §2. `layer` is required when `source` is `SampleSource::Layer` and ignored for `VisibleComposite`.
- **Result:** `PixelValue` in the sprite's colour mode. For `VisibleComposite` the value is the RAS composite of the visible layers at the frame.
- **Errors:** err:color.sample_out_of_bounds; err:draw.target_not_found when `source` is `Layer` and the layer is absent or does not exist (`errors.md` §1.1 and §1.3). No mode-mismatch code is returned: a sample reads a value in the sprite's own mode.
- **Surfaces:** Eyedropper tool with its default settings (`navigation-picking.md` §1; the tool reads its pick mode and sample choice through `cmd:color.pick`, `classic-gaps/tool-options.md` §3); MCP tool `color.sample`; CLI `eidovra color sample`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite) or \+ frame.exists(State, Sprite, Frame)` | `err:draw.target_not_found` | `AC-PXL-036.3` |
| 2 | `\+ sprite.contains_point(State, Sprite, X, Y)` | `err:color.sample_out_of_bounds` | `AC-PXL-036.2` |
| 3 | `Source == Layer() and \+ sprite.layer_present(State, Sprite, Layer)` | `err:draw.target_not_found` | `AC-PXL-036.3` |
| 4 | `true` | `ok(sample.pixel(State, Sprite, Frame, Source, Layer, X, Y))` | `REQ-PXL-036`, `AC-PXL-036.1` |

The rows follow the Errors field and the text of this section. The sprite and frame checks (row 1) return `err:draw.target_not_found`, the code `tools/errors.md` gives for an absent sprite, frame or layer named by the target. `sprite.layer_present` holds when `Layer` is `Some` and names a layer of the sprite; a `VisibleComposite` sample ignores `Layer` (AC-PXL-036.3). [checks: PC-C1-19, PC-C1-20, AC-PXL-036.4]

### type:ToolCommand — Payload enum of the `tool` namespace

- **Owner:** PXL

One variant per `cmd:tool.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ToolCommand {
    Select { tool: ToolId, temporary: bool },
    Restore {  },
    SetSymmetry { symmetry: SymmetrySettings },
    SetSettings { settings: ToolSettings },
    SetTiledMode { document: Id<Document>, sprite: Id<Sprite>, mode: TiledMode },
    SetDrop { drop: SelectionDrop },
    SetShow { option: ShowOption, visible: bool },
}
```

### cmd:tool.select — Make a tool active

- **Satisfies:** REQ-PXL-037, REQ-PXL-038
- **Gating:** REQ-PXL-032, REQ-PXL-037, REQ-PXL-038
- **Effects:** none
- **Limits:** none
- **Generator:** gen.ToolSelect
- **Payload:** `{ tool: ToolId, temporary: bool }`. With `temporary = false` the active tool changes and `previous` is cleared. With `temporary = true` the active tool before the call is stored in `previous` and `tool` becomes active (`navigation-picking.md` §5.2).
- **Result:** `ToolState` after the change.
- **Errors:** err:tool.unknown (an unknown name is refused at decoding with this code), err:tool.temporary_active (`temporary = true` while `previous` is `Some`)
- **Undo:** Not undoable (session state). Changes no tool setting, no colour and no symmetry (AC-PXL-038.1, AC-PXL-038.2).
- **Surfaces:** Toolbar buttons; keyboard shortcuts documented in `navigation-picking.md` §6; temporary switches of §5.2; MCP tool `tool.select`; CLI `eidovra tool select <name>`.
[checks: PC-C1-21, PC-C1-22, PC-C1-23, PC-C1-24, AC-PXL-038.3, AC-PXL-038.4, AC-PXL-038.5]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `false` | `err:tool.unknown` | `AC-PXL-037.3` |
| 2 | `Temporary == true and tool.previous_set(State)` | `err:tool.temporary_active` | `REQ-PXL-032` |
| 3 | `true` | `ok(tool.select_state(State, Tool, Temporary), tool.state_of(tool.select_state(State, Tool, Temporary)), [])` | `REQ-PXL-038`, `AC-PXL-038.1` |

Row 1 is `false` because an unknown name is refused at decoding, before the command (the `Errors` text above); The code stays in this table for the decoder's refusal. `tool.previous_set` holds when `ToolState.previous` is `Some`. Changing the active tool never changes a setting, a colour or the symmetry (AC-PXL-038.1, AC-PXL-038.2). [checks: PC-C1-25, PC-C1-26, AC-PXL-038.6]

```noema gen.ToolSelect
def gen.ToolSelect :: u64 -> u64 -> tool_select.
gen.ToolSelect(Seed, Case) :=
    ToolSelect(rand.pick(seed.derive(Seed, "tool"), Case, tool.all()),
               rand.pick(seed.derive(Seed, "temporary"), Case, [true, false])).
```

`tool.all()` is the list of the `ToolId` variants in declaration order (`qry:tool.list`). The generator draws valid payloads for the sequences of AC-PXL-038.1; the unknown-name cases of AC-PXL-037.3 are a refusal class and are not generated.

### cmd:tool.restore — Return to the tool before a temporary switch

- **Satisfies:** REQ-PXL-032, REQ-PXL-037
- **Gating:** REQ-PXL-032, REQ-PXL-037, REQ-PXL-038
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`
- **Result:** `ToolState` after the restore (`previous` is `None`).
- **Errors:** err:tool.no_previous
- **Undo:** Not undoable (session state).
- **Surfaces:** UI: release of a temporary Alt, Space or Ctrl switch (`navigation-picking.md` §5.2); MCP tool `tool.restore`; CLI `eidovra tool restore`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ tool.previous_set(State)` | `err:tool.no_previous` | `AC-PXL-032.2` |
| 2 | `true` | `ok(tool.restored_state(State), tool.state_of(tool.restored_state(State)), [])` | `REQ-PXL-032`, `AC-PXL-038.2` |

`tool.restored_state` makes `previous` the active tool and clears it. Session state, no effect. [checks: PC-C1-27, AC-PXL-038.7, AC-PXL-032.1]

### cmd:tool.set_symmetry — Set the session symmetry

- **Satisfies:** REQ-PXL-028, REQ-PXL-037
- **Gating:** REQ-PXL-028, REQ-PXL-037, REQ-PXL-038
- **Effects:** none
- **Limits:** limit.symmetry_axis_max
- **Payload:** `{ symmetry: SymmetrySettings }`. Axes may be `None` (canvas centre, resolved by the boundary as in `symmetry-dynamics.md` §2.1).
- **Result:** `ToolState` after the change.
- **Errors:** err:tool.setting_out_of_range (an axis outside `−131,072..=131,072`)
- **Undo:** Not undoable (session state, ADR-0472).
- **Surfaces:** View > Symmetry Options (S7), its horizontal, vertical, right-diagonal and left-diagonal toggles (the diagonals are REQ-PXL-870), the axis handle, and Reset Symmetry to Center (the `None` value of both axes, the four toggles unchanged); MCP tool `tool.set_symmetry`; CLI `eidovra tool set-symmetry --input <file.json>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `symmetry.max_abs_axis(Symmetry) > limit.symmetry_axis_max` | `err:tool.setting_out_of_range` | `REQ-PXL-028` |
| 2 | `true` | `ok(tool.symmetry_state(State, Symmetry), tool.state_of(tool.symmetry_state(State, Symmetry)), [])` | `REQ-PXL-028`, `AC-PXL-038.2` |

`symmetry.max_abs_axis` is the largest absolute value of the axes that are `Some`; an axis `None` is the canvas centre and is not checked here (the boundary resolves it). The result is the `ToolState` after the change.

**Next states of the tool commands as definitions (WG-6739).** The functions the decision tables of `cmd:tool.select`, `cmd:tool.set_symmetry` and `cmd:tool.set_settings` name, stated from their prose. `tool.previous_set` holds when `previous` is `Some`. `tool.select_state(State, Tool, Temporary)` is the state whose `ToolState` has `active` `Tool` and `previous` the active tool before the call when `Temporary` and `None` otherwise; the settings, the colours and the symmetry are unchanged (AC-PXL-038.1). `tool.symmetry_state` replaces the `symmetry` of the `ToolState`. `symmetry.max_abs_axis` is the largest absolute value of the axes that are `Some`, and `0` when both are `None`. `tool.with_settings(State, S)` stores `S` under `tool(S)` in `tool_settings`. `brush_source` is the `source` of the `brush` of the settings. `tool.library_brush_missing(State, Project, Source)` is row 4 and `tool.builtin_brush_invalid(Source, DimMin, DimMax)` is row 5 (the two limits are the arguments) as definitions, so that the constructor of each pattern is the one of `BrushSource` (`BuiltIn(BuiltInBrush)` and `Library(Id<Brush>)`, `brushes.md` section 2): a `Library` source holds when the project `Project` has no brush of that id in its libraries (`Libraries.brushes`, `data-model/project-document.md`), and also when `ProjectState` holds no project `Project` (a project that is not known has no library; the project gate of `architecture/transition.md` section 3.1 has already refused such a project before the table is read); no other project is searched (ledger WG-6739, row 23), a `BuiltIn` brush when its diameter is outside `DimMin..=DimMax` or its angle is not finite (`float.is_finite` is `std.f64.is_finite`: neither a NaN nor an infinity), and the other kind of source never. `pixel_values_one_variant` holds when every element of the ramp is the variant of the first; `pixel_values_repeat` when two elements are equal. `dynamics_invalid` is the validation of `tools/symmetry-dynamics.md` section 3.1 on each of the three rows: `low < high`, a pressure handle in `0.0..=1.0`, a velocity handle in `0.0..=1000.0`, and `min` and `max` inside the output range of the row (size `1.0..=256.0`, shape `0.0..=pi`, ink alpha `0.0..=1.0`, gradient `0.0..=1.0`); a row whose `source` is `None` is not dynamic and is not checked (ledger WG-6739).

```noema tool.next_states
def tool_state.with_active :: tool_state -> tool_id -> tool_state.
tool_state.with_active(T, Value) :=
    ToolState(Value, previous(T), symmetry(T), drop(T), show(T), brush_session(T)).

def tool_state.with_previous :: tool_state -> option(tool_id) -> tool_state.
tool_state.with_previous(T, Value) :=
    ToolState(active(T), Value, symmetry(T), drop(T), show(T), brush_session(T)).

def tool_state.with_symmetry :: tool_state -> symmetry_settings -> tool_state.
tool_state.with_symmetry(T, Value) :=
    ToolState(active(T), previous(T), Value, drop(T), show(T), brush_session(T)).

def tool_state.with_show :: tool_state -> show_options -> tool_state.
tool_state.with_show(T, Value) :=
    ToolState(active(T), previous(T), symmetry(T), drop(T), Value, brush_session(T)).

def tool_state.with_brush_session :: tool_state -> brush_session -> tool_state.
tool_state.with_brush_session(T, Value) :=
    ToolState(active(T), previous(T), symmetry(T), drop(T), show(T), Value).

def session_state.with_tool :: session_state -> tool_state -> session_state.
session_state.with_tool(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), Value, tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_tool_settings :: session_state -> map(tool_id, tool_settings) -> session_state.
session_state.with_tool_settings(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), Value, colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def tool.previous_set :: app_state -> bool.
tool.previous_set(State) := case(previous(tool(session(State))), [ Some(_) => true, None() => false ]).

def tool.with_tool :: app_state -> tool_state -> app_state.
tool.with_tool(State, T) := app_state.with_session(State, session_state.with_tool(session(State), T)).

def tool.select_state :: app_state -> tool_id -> bool -> app_state.
tool.select_state(State, Tool, Temporary) :=
    T is tool(session(State)),
    tool.with_tool(State, tool_state.with_previous(tool_state.with_active(T, Tool), ( Temporary -> Some(active(T)) ; None() ))).

def tool.symmetry_state :: app_state -> symmetry_settings -> app_state.
tool.symmetry_state(State, Sym) := tool.with_tool(State, tool_state.with_symmetry(tool(session(State)), Sym)).

def symmetry.abs_axis :: option(i32) -> i32.
symmetry.abs_axis(A) := case(A, [ Some(V) => ( V < 0 -> 0 - V ; V ), None() => 0 ]).

def symmetry.max_abs_axis :: symmetry_settings -> i32.
symmetry.max_abs_axis(S) :=
    X is symmetry.abs_axis(axis_x2(S)),
    Y is symmetry.abs_axis(axis_y2(S)),
    ( X > Y -> X ; Y ).

def tool.with_settings :: app_state -> tool_settings -> app_state.
tool.with_settings(State, S) :=
    app_state.with_session(State, session_state.with_tool_settings(session(State), map.insert(tool_settings(session(State)), tool(S), S))).

def brush_source :: tool_settings -> brush_source.
brush_source(S) := source(brush(S)).

def tool.library_brush_missing :: app_state -> id(project) -> brush_source -> bool.
tool.library_brush_missing(State, Project, Source) :=
    case(Source, [ Library(B) => case(map.find(projects(project(State)), Project),
                                      [ Some(P) => \+ tool.project_has_brush(B, P), None() => true ])
                 , BuiltIn(_) => false ]).

def tool.project_has_brush :: id(brush) -> project -> bool.
tool.project_has_brush(B, P) := map.has(brushes(libraries(P)), B).

def tool.builtin_brush_invalid :: brush_source -> int -> int -> bool.
tool.builtin_brush_invalid(Source, DimMin, DimMax) :=
    case(Source, [ BuiltIn(B) => ( diameter(B) < DimMin or diameter(B) > DimMax or \+ float.is_finite(angle(B)) ), Library(_) => false ]).

def pixel_values_one_variant :: array(pixel_value) -> bool.
pixel_values_one_variant(Vs) := pixel_values_same_from(Vs, 1).

def pixel_value_kind :: pixel_value -> int.
pixel_value_kind(V) := case(V, [ Rgba(_) => 0, Gray(_) => 1, Indexed(_) => 2 ]).

def pixel_values_same_from :: array(pixel_value) -> int -> bool.
pixel_values_same_from(Vs, I) :=
    ( I >= array.len(Vs) -> true
    ; pixel_value_kind(array.at(Vs, I)) == pixel_value_kind(array.at(Vs, 0)) -> pixel_values_same_from(Vs, I + 1)
    ; false ).

def pixel_values_repeat :: array(pixel_value) -> bool.
pixel_values_repeat(Vs) := pixel_values_repeat_from(Vs, 0, 1).

def pixel_values_repeat_from :: array(pixel_value) -> int -> int -> bool.
pixel_values_repeat_from(Vs, I, J) :=
    ( I >= array.len(Vs) -> false
    ; J >= array.len(Vs) -> pixel_values_repeat_from(Vs, I + 1, I + 2)
    ; array.at(Vs, I) == array.at(Vs, J) -> true
    ; pixel_values_repeat_from(Vs, I, J + 1) ).

def dynamic_invalid :: dynamic -> f64 -> f64 -> f64 -> bool.
dynamic_invalid(D, Lo, Hi, Unused) :=
    case(source(D), [ None() => false
                    , Pressure() => ( low(D) >= high(D) or low(D) < 0.0 or high(D) > 1.0 or min(D) < Lo or min(D) > Hi or max(D) < Lo or max(D) > Hi )
                    , Velocity() => ( low(D) >= high(D) or low(D) < 0.0 or high(D) > 1000.0 or min(D) < Lo or min(D) > Hi or max(D) < Lo or max(D) > Hi ) ]).

def dynamics_invalid :: tool_settings -> bool.
dynamics_invalid(S) :=
    Dy is dynamics(S),
    dynamic_invalid(size(Dy), 1.0, 256.0, 0.0) or dynamic_invalid(shape(Dy), 0.0, math.pi, 0.0) or dynamic_invalid(ink_alpha(Dy), 0.0, 1.0, 0.0) or dynamic_invalid(gradient(Dy), 0.0, 1.0, 0.0).
```

### type:ToolQuery — Payload enum of the `tool` namespace

- **Owner:** PXL

One variant per `qry:tool.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ToolQuery {
    State {  },
    List {  },
    TiledMode { document: Id<Document>, sprite: Id<Sprite> },
}
```

### qry:tool.state — Read the tool state

- **Satisfies:** REQ-PXL-037, REQ-PXL-038
- **Gating:** REQ-PXL-037, REQ-PXL-038
- **Limits:** none
- **Parameters:** `{}`
- **Result:** `ToolState`
- **Errors:** none
- **Surfaces:** MCP tool `tool.state`; CLI `eidovra tool state`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(tool.state_of(State))` | `REQ-PXL-037`, `REQ-PXL-038` |

The query returns the `ToolState` of the session and changes nothing. [checks: AC-PXL-037.9]

### cmd:tool.set_settings — Replace the settings of one tool

- **Satisfies:** REQ-PXL-037
- **Gating:** REQ-PXL-024, REQ-PXL-037
- **Effects:** none
- **Limits:** limit.shade_ramp_min, limit.shade_ramp_max, limit.spray_density_min, limit.spray_density_max, limit.brush_dim_min, limit.brush_dim_max
- **Payload:** `{ project: Id<Project>, settings: ToolSettings }`. The value replaces the entry for `settings.tool`. `project` is the project whose library a `Library` brush of the settings is looked up in (ADR-1160 rule 2: a command that acts on a project carries it as an explicit field, never "the currently open project"); the brush library is that project's `Libraries.brushes` and no other project is searched.
- **Result:** the stored `ToolSettings`.
- **Errors:** err:tool.setting_out_of_range, err:tool.invalid_combination, err:brush.not_found (the stored `BrushChoice` names a library brush that does not exist)
- **Undo:** Not undoable (session state). The previous value is available to the caller through `qry:tool.list` before the change.
- **Surfaces:** Tool options bar (context bar, including the shape angle field for `shape_rotation`), the Brush panel and the Dynamics popup owned by UI (symmetry is `cmd:tool.set_symmetry`); MCP tool `tool.set_settings`; CLI `eidovra tool set-settings --input <file.json>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `pixel_perfect(Settings) == true and \+ (tool(Settings) == Pencil() or tool(Settings) == Eraser())` | `err:tool.invalid_combination` | `AC-PXL-037.1` |
| 2 | `array.len(shade_ramp(Settings)) > 0 and (array.len(shade_ramp(Settings)) < limit.shade_ramp_min or array.len(shade_ramp(Settings)) > limit.shade_ramp_max or \+ pixel_values_one_variant(shade_ramp(Settings)) or pixel_values_repeat(shade_ramp(Settings))) or ink(Settings) == Shading() and array.len(shade_ramp(Settings)) < limit.shade_ramp_min` | `err:tool.setting_out_of_range` | `AC-PXL-037.1` |
| 3 | `spray_density(Settings) < limit.spray_density_min or spray_density(Settings) > limit.spray_density_max` | `err:tool.setting_out_of_range` | `AC-PXL-037.1` |
| 4 | `tool.library_brush_missing(State, Project, brush_source(Settings))` | `err:brush.not_found` | `REQ-PXL-037`, `REQ-PXL-045` |
| 5 | `tool.builtin_brush_invalid(brush_source(Settings), limit.brush_dim_min, limit.brush_dim_max)` | `err:tool.setting_out_of_range` | `AC-PXL-024.1` |
| 6 | `dynamics_invalid(Settings) or \+ float.is_finite(shape_rotation(Settings)) or float.abs(shape_rotation(Settings)) > math.pi` | `err:tool.setting_out_of_range` | `AC-PXL-037.1` |
| 7 | `true` | `ok(tool.with_settings(State, Settings), Settings, [])` | `REQ-PXL-037`, `AC-PXL-037.2` |

The rows are the numbered rules of section 3, in their order, and the first failing row decides. Rule 1 (the value is stored under `settings.tool`) is structural: the command replaces the entry of that key, so it has no row. Row 5 holds the brush rule of `brushes.md` section 2 for a built-in brush. `dynamics_invalid` is the validation of `symmetry-dynamics.md` section 3. The result is the stored `ToolSettings`. [checks: PC-C1-28, PC-C1-29, PC-C1-30, AC-PXL-037.11]

### qry:tool.list — Read all tool settings

- **Satisfies:** REQ-PXL-037
- **Gating:** REQ-PXL-037
- **Limits:** none
- **Parameters:** `{}`
- **Result:** `Vec<ToolSettings>` for every `ToolId` in declaration order (§ `stroke-model.md` §2).
- **Errors:** none
- **Surfaces:** MCP tool `tool.list`; CLI `eidovra tool list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(tool.all_settings(State))` | `REQ-PXL-037`, `AC-PXL-037.2` |

The result has one `ToolSettings` for every `ToolId`, in declaration order. The query changes nothing. [checks: AC-PXL-037.10, AC-PXL-037.2]

## 7. Invariants

#### INV-PXL-006 — Colour values match their mode

- **Statement:** A `PixelValue` in a drawing payload, and in a `ToolSettings` shade ramp, has the variant of the sprite's colour mode, and every `Indexed` value in them is less than the palette length or equal to the transparent index. A `ColorState` value is stored in the variant it was given (`cmd:color.set_foreground` rule table); when it is `Indexed` and a sprite is named, the same index condition holds.
- **Verification:** property

```formal
statement := all(K, pxl_command_case,
        holds((\+ draw.colour_mismatch(state(K), target(command(K)), colour(command(K))))
              and (\+ draw.palette_index_bad(state(K), target(command(K)), colour(command(K))))
              and array.all(shade_ramp(settings(command(K))),
                    V => (\+ draw.colour_mismatch(state(K), target(command(K)), V)) and (\+ draw.palette_index_bad(state(K), target(command(K)), V)))))
    & all(K, pxl_colour_set_case,
        (holds(result.is_ok(cmd:color.set_foreground(colour(K), sprite(K), state(K))))
         => holds(foreground(colour.state(cmd.next(cmd:color.set_foreground(colour(K), sprite(K), state(K))))) == colour(K)
                  and ( (colour.is_indexed(colour(K)) and option.is_some(sprite(K)))
                        -> colour.index_valid(state(K), option.value(sprite(K)), colour(K)) ; true )))
        & (holds(result.is_ok(cmd:color.set_background(colour(K), sprite(K), state(K))))
           => holds(background(colour.state(cmd.next(cmd:color.set_background(colour(K), sprite(K), state(K))))) == colour(K)
                    and ( (colour.is_indexed(colour(K)) and option.is_some(sprite(K)))
                          -> colour.index_valid(state(K), option.value(sprite(K)), colour(K)) ; true )))).
evidence := [universal, universal].
```

## 8. Acceptance criteria

### REQ-PXL-035 — Foreground and background colour

- **Statement:** The session holds exactly one foreground and one background colour; the commands of §6 change only those two values.
- **Priority:** must

#### AC-PXL-035.1 — Colour commands

- **Criterion:** After `set_foreground(c)`, `foreground == c` and `background` is unchanged; `swap` exchanges the two values; `reset` yields the §4 defaults. Checked for 1,000 random sequences of these commands; zero violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(array.all(array.range(0, array.len(commands(Q))),
                J => ( command.kind(array.at(commands(Q), J)) == SetForeground()
                       -> foreground(colour.state(cmd.state_before(state(Q), commands(Q), J + 1))) == colour(array.at(commands(Q), J))
                          and background(colour.state(cmd.state_before(state(Q), commands(Q), J + 1))) == background(colour.state(cmd.state_before(state(Q), commands(Q), J)))
                     ; command.kind(array.at(commands(Q), J)) == Swap()
                       -> foreground(colour.state(cmd.state_before(state(Q), commands(Q), J + 1))) == background(colour.state(cmd.state_before(state(Q), commands(Q), J)))
                          and background(colour.state(cmd.state_before(state(Q), commands(Q), J + 1))) == foreground(colour.state(cmd.state_before(state(Q), commands(Q), J)))
                     ; command.kind(array.at(commands(Q), J)) == Reset()
                       -> colour.state(cmd.state_before(state(Q), commands(Q), J + 1)) == colour_state.default
                     ; true )))).
evidence := sampled(gen.ColourCommandSequence, 1000).
```

#### AC-PXL-035.3 — Session colour of any mode is stored

- **Criterion:** `cmd:color.set_foreground` and `cmd:color.set_background` store a session colour of every mode the rule table of §6 admits: an `RGBA` or `Gray` colour with or without a sprite, and an `Indexed` colour with a sprite whose palette admits the index; an `Indexed` colour with no sprite is refused with `err:color.sprite_required` and nothing is stored (`colour.md` §5, ADR-1643 item 2). Fails when an admitted colour is not stored, or an `Indexed` colour with no sprite is stored.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_colour_set_case,
        holds(colour.storable(state(K), colour(K), sprite(K))
              => foreground(colour.state(cmd.next(cmd:color.set_foreground(colour(K), sprite(K), state(K))))) == colour(K)
                 and background(colour.state(cmd.next(cmd:color.set_background(colour(K), sprite(K), state(K))))) == colour(K)))
    & all(K, pxl_colour_set_case,
        holds(colour.is_indexed(colour(K)) and option.is_none(sprite(K))
              => cmd:color.set_foreground(colour(K), sprite(K), state(K)) == Err("color.sprite_required")
                 and cmd:color.set_background(colour(K), sprite(K), state(K)) == Err("color.sprite_required"))).
evidence := [sampled(gen.ColourSetCase, 1000), sampled(gen.ColourSetCase, 1000)].
```

#### AC-PXL-035.4 — RGBA or Gray colour with an existing sprite is stored

- **Criterion:** For every `cmd:color.set_foreground` whose colour is `RGBA` or `Gray` and whose sprite is present in the state, the command returns `Ok` and the foreground colour afterwards equals the colour given, with no conversion to the sprite mode. Fails when such a command is refused, or stores a value other than the colour given.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_colour_set_case,
        holds((colour.is_rgba_or_gray(colour(K)) and option.is_some(sprite(K)) and sprite.known(state(K), option.value(sprite(K)))))
        => holds(result.is_ok(cmd:color.set_foreground(colour(K), sprite(K), state(K)))
                 and foreground(colour.state(cmd.next(cmd:color.set_foreground(colour(K), sprite(K), state(K))))) == colour(K))).
evidence := universal.
```

#### AC-PXL-035.5 — Absent sprite is refused before the colour variant is checked

- **Criterion:** For every colour of any variant and every `sprite` that names no sprite of the state, `cmd:color.set_foreground` and `cmd:color.set_background` return `err:draw.target_not_found` and leave the `ColorState` unchanged. Fails when either command returns another result, or changes the `ColorState` for such a sprite.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_colour_set_case,
        holds((option.is_some(sprite(K)) and (\+ sprite.known(state(K), option.value(sprite(K))))))
        => holds(cmd:color.set_foreground(colour(K), sprite(K), state(K)) == Err("draw.target_not_found")
                 and colour.state(cmd.next(cmd:color.set_foreground(colour(K), sprite(K), state(K)))) == colour.state(state(K)))
           & holds(cmd:color.set_background(colour(K), sprite(K), state(K)) == Err("draw.target_not_found")
                   and colour.state(cmd.next(cmd:color.set_background(colour(K), sprite(K), state(K)))) == colour.state(state(K)))).
evidence := universal.
```

### REQ-PXL-036 — Colour sampling and assignment

- **Statement:** `qry:color.sample` returns the colour of one pixel in the sprite's mode; the Eyedropper assigns the result to the foreground or background colour.
- **Priority:** must

#### AC-PXL-036.1 — Sample matches pixel value

- **Criterion:** For 10,000 random pixels of random sprites in each of the three modes, `qry:color.sample` returns the stored pixel value (Layer source) or the RAS composite value (VisibleComposite source). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, pxl_convert_kind, all(K, pxl_sample_case,
        (holds(colour.mode_kind(colour_mode(option.value(sprite.find(state(K), sprite(K))))) == Kind))
        => ((holds(source(K) == Layer())
             => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K))
                      == Ok(pxl.pixel_at(option.value(sprite.find(state(K), sprite(K))), option.value(layer(K)), frame(K), x(K), y(K)))))
            & (holds(source(K) == VisibleComposite())
               => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K))
                        == Ok(ras.composite_at(option.value(sprite.find(state(K), sprite(K))), frame(K), x(K), y(K)))))))).
evidence := sampled_each(gen.SamplePixel, 10000).
```

#### AC-PXL-036.2 — Out-of-bounds sample

- **Criterion:** Sampling at `x` or `y` outside the canvas returns err:color.sample_out_of_bounds for 1,000 random out-of-range coordinates including `i32::MIN` and `i32::MAX`; no panic.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sample_case,
        (holds((\+ sprite.contains_point(state(K), sprite(K), x(K), y(K)))))
        => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K)) == Err("color.sample_out_of_bounds"))).
evidence := sampled(gen.OutOfRangeSample, 1000).
```

#### AC-PXL-036.4 — Absent sprite or frame

- **Criterion:** For every sample whose sprite is absent, or whose frame is absent from its sprite, `qry:color.sample` returns `err:draw.target_not_found`. Fails when such a sample returns any other result, including a pixel value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sample_case,
        holds(((\+ sprite.known(state(K), sprite(K))) or (\+ frame.exists(state(K), sprite(K), frame(K)))))
        => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K)) == Err("draw.target_not_found"))).
evidence := universal.
```

#### AC-PXL-036.5 — A sample depends only on the named sprite

- **Criterion:** The result of `qry:color.sample` on sprite `S` is the same before and after a stroke on another sprite `T` of the same document. Fails when the sample of `S` changes after the change to `T`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-sprites", sprite("S", frame(1), layer("L")), sprite("T", frame(1), layer("L")))].
do := [qry:color.sample(sprite("S"), frame(1), source(Layer()), layer("L"), x(3), y(4)), cmd:draw.stroke(stroke_on("T")), qry:color.sample(sprite("S"), frame(1), source(Layer()), layer("L"), x(3), y(4))].
expect := [result(1) == result(3)].
```

### REQ-PXL-037 — Tool settings storage, validation and defaults

- **Statement:** Every tool has exactly one stored `ToolSettings`, validated by §3 on every write, initialised by §4.
- **Priority:** must

#### AC-PXL-037.1 — Validation rules

- **Criterion:** Each of the seven rules of §3 rejects its violating example with the stated code. The 40 cases include, for rule 6, `shape_rotation` NaN, positive infinity, negative infinity, and an absolute value above π, each rejected with err:tool.setting_out_of_range; a `shape_rotation` of π and of -π is accepted. Zero acceptances of violating examples in a table of 40 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl.tool_violation_case,
        holds(cmd:tool.set_settings(project(E), settings(E), state(E)) == Err(code(E))))
    & all(E, pxl.tool_boundary_case,
        holds(cmd:tool.set_settings(project(E), settings(E), state(E)) == Ok(settings(E)))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-037.2 — Defaults

- **Criterion:** A new session's `qry:tool.list` equals the §4 table for every `ToolId`, field by field; the `brush` field equals the complete `BrushChoice` of §4 (source, built-in shape, diameter and angle, and `pattern_alignment`).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Su, runtime_startup,
        holds(qry:tool.list(app_state.initial(Su))
              == Ok(array.map(tool.all(), T => tool_settings.default(T))))).
evidence := universal.
```

#### AC-PXL-037.4 — A drawing command refuses a snapshot that breaks a section 3 rule

- **Criterion:** For every drawing command whose settings snapshot breaks a rule of §3, the command is refused with the code that §3 gives for that rule. Fails when such a command returns a result other than that code, or returns `Ok`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(tool.settings_failed(settings(command(K))))
        => holds(draw.apply(command(K), state(K)) == tool.settings_error(settings(command(K))))).
evidence := universal.
```

#### AC-PXL-037.5 — A stored setting is listed under its tool key

- **Criterion:** After `cmd:tool.set_settings` stores a `ToolSettings` value, `qry:tool.list` lists that value under the key `settings.tool`. Fails when the listed entry for that key differs from the stored value, or is absent.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl.tool_violation_case,
        holds(result.is_ok(cmd:tool.set_settings(project(E), settings(E), state(E)))
              => tool.listed_settings(qry:tool.list(cmd.next(cmd:tool.set_settings(project(E), settings(E), state(E)))), tool(settings(E))) == settings(E))).
evidence := universal.
```

#### AC-PXL-037.6 — Unused fields are stored, and only rule 2 depends on the tool

- **Criterion:** A field of `ToolSettings` that the active tool does not use keeps its stored value, and the range rules of §3 apply to it as to a used field (§3 rule 8, ADR-1643 item 1): for an entry whose tool does not use the field, a `spray_density` outside `1..=100`, a `shape_rotation` that is NaN, infinite or of absolute value above π, and a `text` outside the ranges of `tools/text-tool.md` §2.2 are each refused with err:tool.setting_out_of_range, and a valid value of such a field is accepted and listed unchanged. Fails when an out-of-range value of an unused field is accepted, or a valid value of an unused field is refused or changed.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl.tool_unused_field_violation_case,
        holds(cmd:tool.set_settings(project(E), settings(E), state(E)) == Err("tool.setting_out_of_range")))
    & all(E, pxl.tool_unused_field_valid_case,
        holds(cmd:tool.set_settings(project(E), settings(E), state(E)) == Ok(settings(E)))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-037.7 — Text setting outside the text-tool ranges is refused

- **Criterion:** A `ToolSettings` whose `text` does not pass the ranges of `tools/text-tool.md` §2.2 (size, stroke width, fill or stroke on) is refused by `cmd:tool.set_settings` with `err:tool.setting_out_of_range`. Fails when such a value is accepted, or refused with another code.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl.tool_violation_case,
        holds((\+ text.in_range(text(settings(E)))))
        => holds(cmd:tool.set_settings(project(E), settings(E), state(E)) == Err("tool.setting_out_of_range"))).
evidence := universal.
```

#### AC-PXL-037.8 — An unknown font is accepted by the setting and refused by draw.text

- **Criterion:** A text setting whose `FontRef` names no font is accepted by `cmd:tool.set_settings`, and the following `cmd:draw.text` with it returns `err:draw.font_unavailable`. Fails when the setting is refused, or `cmd:draw.text` returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project", project("P")), "session with the Text tool active", font_ref("names-no-font")].
do := [cmd:tool.set_settings(project("P"), tool_settings("Text", font_ref("names-no-font"))), cmd:draw.text(project("P"), font_ref("names-no-font"))].
expect := [result(1) == Ok(tool_settings("Text", font_ref("names-no-font"))), result(2) == Err("draw.font_unavailable")].
```

#### AC-PXL-037.9 — qry:tool.state returns the tool state and changes nothing

- **Criterion:** `qry:tool.state` returns `Ok` with the `ToolState` of the session and leaves the session state unchanged. Fails when the returned value is not the session's `ToolState`, or the state after the call differs from the state before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("session", "any reachable session state")].
do := [qry:tool.state()].
expect := [result(1) == Ok(tool.state_of(at(0, session))), at(1, session) == at(0, session)].
```

#### AC-PXL-037.10 — qry:tool.list changes nothing

- **Criterion:** Running `qry:tool.list` leaves the session state unchanged. Fails when the state after the call differs from the state before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("session", "any reachable session state")].
do := [qry:tool.list()].
expect := [at(1, session) == at(0, session)].
```

#### AC-PXL-037.11 — The first failing row decides the code

- **Criterion:** For every settings value that breaks two or more rules of §3, `cmd:tool.set_settings` returns the code of the lowest-numbered broken rule. Fails when the returned code belongs to a later broken rule, or to no broken rule.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl.tool_violation_case,
        holds(array.len(tool.violated_rows(settings(E))) >= 2)
        => holds(cmd:tool.set_settings(project(E), settings(E), state(E))
                 == Err(tool.rule_code(array.at(tool.violated_rows(settings(E)), 0))))).
evidence := universal.
```

### REQ-PXL-038 — Tool selection

- **Statement:** Selecting a tool changes only the active tool identity; it never changes any tool's stored settings or any colour.
- **Priority:** must

#### AC-PXL-038.1 — Selection is isolated

- **Criterion:** For 1,000 random selection sequences, the stored settings and colours before and after equal each other exactly. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(tool_settings(session(pxl.run(state(Q), commands(Q)))) == tool_settings(session(state(Q)))
              and colour(session(pxl.run(state(Q), commands(Q)))) == colour(session(state(Q))))).
evidence := sampled(gen.SelectionSequence, 1000).
```

#### AC-PXL-038.3 — Selecting a tool without temporary clears previous

- **Criterion:** For every tool and every session state, `cmd:tool.select` with `temporary = false` makes that tool the active tool and clears `previous`. Fails when the active tool afterwards differs from the tool given, or `previous` is `Some` afterwards.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, all(T, tool_id,
        holds(active(tool.state_of(cmd.next(cmd:tool.select(T, false, S)))) == T
              and previous(tool.state_of(cmd.next(cmd:tool.select(T, false, S)))) == None()))).
evidence := universal.
```

#### AC-PXL-038.4 — A temporary selection stores the previous tool

- **Criterion:** For every tool and every session state with `previous` `None`, `cmd:tool.select` with `temporary = true` stores the tool active before the call in `previous` and makes the given tool active. Fails when `previous` afterwards is not that tool, or the given tool is not active afterwards.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, all(T, tool_id,
        holds(tool.previous_set(S)) => holds(previous(tool.state_of(cmd.next(cmd:tool.select(T, true, S)))) == Some(active(tool.state_of(S)))
                                             and active(tool.state_of(cmd.next(cmd:tool.select(T, true, S)))) == T))).
evidence := universal.
```

#### AC-PXL-038.5 — Selecting a tool changes no setting, colour or symmetry

- **Criterion:** For every tool and either value of `temporary`, `cmd:tool.select` leaves every stored `ToolSettings`, the `ColorState` and the symmetry unchanged. Fails when any of them differs after the call.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, all(T, tool_id, all(Temp, bool,
        holds(tool_settings(session(cmd.next(cmd:tool.select(T, Temp, S)))) == tool_settings(session(S))
              and colour(session(cmd.next(cmd:tool.select(T, Temp, S)))) == colour(session(S))
              and symmetry(tool.state_of(cmd.next(cmd:tool.select(T, Temp, S)))) == symmetry(tool.state_of(S)))))).
evidence := universal.
```

#### AC-PXL-038.6 — Changing the active tool changes no setting, colour or symmetry

- **Criterion:** A change of the active tool, by `cmd:tool.select` or by `cmd:tool.restore`, changes no stored `ToolSettings`, no colour and no symmetry. Fails when either command changes any of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, all(T, tool_id,
        holds(tool_settings(session(cmd.next(cmd:tool.select(T, false, S)))) == tool_settings(session(S))
              and colour(session(cmd.next(cmd:tool.select(T, false, S)))) == colour(session(S))
              and symmetry(tool.state_of(cmd.next(cmd:tool.select(T, false, S)))) == symmetry(tool.state_of(S)))))
    & all(S, app_state,
        holds(tool_settings(session(cmd.next(cmd:tool.restore(S)))) == tool_settings(session(S))
              and colour(session(cmd.next(cmd:tool.restore(S)))) == colour(session(S))
              and symmetry(tool.state_of(cmd.next(cmd:tool.restore(S)))) == symmetry(tool.state_of(S)))).
evidence := [universal, universal].
```

#### AC-PXL-038.7 — Restoring clears previous

- **Criterion:** After `cmd:tool.restore` on a session whose `previous` is `Some`, `previous` is `None`. Fails when `previous` is still `Some` after the call.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(tool.previous_set(S)) => holds(previous(tool.state_of(cmd.next(cmd:tool.restore(S)))) == None())).
evidence := universal.
```

### REQ-PXL-051 — Boundary conversion of session colours

- **Statement:** Every colour in a drawing or palette payload has the variant of the target sprite's mode. The boundary converts session colours with the RAS functions of §5 before it builds the payload; the core rejects any mismatch with err:draw.color_mode_mismatch and never converts.
- **Priority:** must

#### AC-PXL-051.1 — Conversion equals RAS

- **Criterion:** For 10,000 random session colours and each target mode, the boundary's payload colour equals the RAS conversion output of §5, bit for bit. A payload with a wrong variant is rejected with err:draw.color_mode_mismatch in 1,000 of 1,000 trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Kind, pxl_convert_kind, all(K, pxl_boundary_colour_case,
        (holds(colour.mode_kind(mode(K)) == Kind))
        => holds(draw.boundary_colour(state(K), colour(K), mode(K)) == colour.to_mode(colour(K), mode(K), palette(K)))))
    & all(K, pxl_command_case,
        (holds(draw.colour_mismatch(state(K), target(command(K)), colour(command(K)))))
        => holds(cmd.apply(state(K), command(K)) == Err("draw.color_mode_mismatch"))).
evidence := [sampled_each(gen.SessionColour, 10000), sampled(gen.WrongVariantPayload, 1000)].
```

#### AC-PXL-035.2 — Palette index of a session colour

- **Criterion:** For 1,000 random `Indexed` session colours with a sprite palette of random length, `set_foreground` (and `set_background`) returns err:color.index_out_of_range when the index is not less than the palette length and is not the transparent index, and stores the colour otherwise. An `Indexed` colour without a sprite returns err:color.sprite_required in 1,000 of 1,000 trials. For 1,000 random colours of any variant with a `sprite` id that names no sprite, both commands return err:draw.target_not_found and the stored `ColorState` is unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_colour_set_case,
        (holds(colour.is_indexed(colour(K)) and option.is_some(sprite(K)) and sprite.known(state(K), option.value(sprite(K))))
         => (((holds((\+ colour.index_valid(state(K), option.value(sprite(K)), colour(K)))))
              => (holds(cmd:color.set_foreground(colour(K), sprite(K), state(K)) == Err("color.index_out_of_range"))
                  & holds(cmd:color.set_background(colour(K), sprite(K), state(K)) == Err("color.index_out_of_range"))))
             & (holds(colour.index_valid(state(K), option.value(sprite(K)), colour(K)))
                => (holds(foreground(colour.state(cmd.next(cmd:color.set_foreground(colour(K), sprite(K), state(K))))) == colour(K))
                    & holds(background(colour.state(cmd.next(cmd:color.set_background(colour(K), sprite(K), state(K))))) == colour(K)))))))
    & all(K, pxl_colour_set_case,
        (holds(colour.is_indexed(colour(K)) and option.is_none(sprite(K)))
         => (holds(cmd:color.set_foreground(colour(K), sprite(K), state(K)) == Err("color.sprite_required"))
             & holds(cmd:color.set_background(colour(K), sprite(K), state(K)) == Err("color.sprite_required")))))
    & all(K, pxl_colour_set_case,
        (holds(option.is_some(sprite(K)) and (\+ sprite.known(state(K), option.value(sprite(K)))))
         => (holds(cmd:color.set_foreground(colour(K), sprite(K), state(K)) == Err("draw.target_not_found"))
             & holds(cmd:color.set_background(colour(K), sprite(K), state(K)) == Err("draw.target_not_found"))))).
evidence := [sampled(gen.IndexedSessionColour, 1000), sampled(gen.IndexedColourNoSprite, 1000), sampled(gen.ColourUnknownSprite, 1000)].
```

#### AC-PXL-036.3 — Sample source of a layer without a layer

- **Criterion:** `qry:color.sample` with `source = Layer` and no layer, or with a layer id that does not exist, returns err:draw.target_not_found for 1,000 random coordinates; with `source = VisibleComposite` the layer argument is ignored and the result is unchanged. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_sample_case,
        (holds(source(K) == Layer() and (option.is_none(layer(K)) or (\+ sprite.layer_present(state(K), sprite(K), option.value(layer(K)))))))
        => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K)) == Err("draw.target_not_found")))
    & all(K, pxl_sample_case,
        (holds(source(K) == VisibleComposite()))
        => holds(qry:color.sample(sprite(K), frame(K), source(K), layer(K), x(K), y(K), state(K))
                 == qry:color.sample(sprite(K), frame(K), source(K), None(), x(K), y(K), state(K)))).
evidence := [sampled(gen.MissingLayerSample, 1000), sampled(gen.CompositeSample, 1000)].
```

#### AC-PXL-037.3 — Unknown tool identity

- **Criterion:** A `tool.select` whose name is not a serial form of `type:ToolId` (`stroke-model.md` §2) is refused with err:tool.unknown for 1,000 random strings that are not variant names; zero acceptances. Every variant name is accepted in 100 of 100 trials.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, str,
        (holds((\+ tool.is_name(S))))
        => holds(tool.decode_name(S) == Err("tool.unknown")))
    & all(T, tool_id,
        holds(tool.decode_name(tool.name(T)) == Ok(T))).
evidence := [sampled(gen.NonVariantToolName, 1000), sampled(gen.ToolVariantName, 100)].
```

#### AC-PXL-051.2 — Payload colour checks

- **Criterion:** For 1,000 random drawing payloads, a colour whose variant differs from the sprite's mode returns err:draw.color_mode_mismatch, and an `Indexed` colour whose index is not less than the palette length and is not the transparent index returns err:draw.palette_index_out_of_range; in 1,000 valid payloads both checks pass. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        (holds(draw.colour_mismatch(state(K), target(command(K)), colour(command(K))))
         => holds(cmd.apply(state(K), command(K)) == Err("draw.color_mode_mismatch")))
        & (holds(draw.palette_index_bad(state(K), target(command(K)), colour(command(K))))
           => holds(cmd.apply(state(K), command(K)) == Err("draw.palette_index_out_of_range"))))
    & all(K, pxl_command_case,
        holds(not_err(cmd.apply(state(K), command(K)), "draw.color_mode_mismatch")
              and not_err(cmd.apply(state(K), command(K)), "draw.palette_index_out_of_range"))).
evidence := [sampled(gen.DrawingPayload, 1000), sampled(gen.ValidPayload, 1000)].
```

#### AC-PXL-038.2 — Tool change does not change symmetry

- **Criterion:** For 1,000 random sequences of `tool.select` (temporary and not), `tool.restore` and `tool.set_symmetry`, the symmetry value after each `select` or `restore` equals the value before it. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_sequence_case,
        holds(array.all(array.range(0, array.len(commands(Q))),
                J => ( (command.kind(array.at(commands(Q), J)) == Select() or command.kind(array.at(commands(Q), J)) == Restore())
                       -> symmetry(tool(session(cmd.state_before(state(Q), commands(Q), J + 1))))
                          == symmetry(tool(session(cmd.state_before(state(Q), commands(Q), J)))) ; true )))).
evidence := sampled(gen.ToolSymmetrySequence, 1000).
```

### REQ-PXL-1800 — Session colour and tool settings are not saved and not undone

- **Statement:** The session foreground and background colours and the tool settings are never written into a document, and changing them is not an undoable command.
- **Priority:** must

#### AC-PXL-1800.1 — Save and reopen keep no session state

- **Criterion:** After a change of the foreground colour, the background colour and the Pencil size setting, the document is saved again, closed and reopened: the second saved bytes equal the first, the reopened document holds no colour or tool setting value, and the changes add no entry to the undo stack. Fails when the second saved bytes differ from the first, a colour or tool setting value is found in the reopened document, or the changes add an undo entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("RGBA sprite 64 x 32, one image layer, foreground (255, 0, 0, 255), background (0, 0, 0, 255), Pencil size 4")].
do := [cmd:project.save(), cmd:color.set_foreground((0, 0, 255, 255)), cmd:color.set_background((255, 255, 0, 255)), cmd:tool.set_settings("Pencil", size_px(9)), cmd:project.save(), cmd:project.close(), cmd:project.open("saved sprite")].
expect := [saved_bytes(2) == saved_bytes(1), colour_or_tool_setting_in_reopened_document == false, undo_entries_added_by_changes == 0].
```

## 9. Testing requirements

### TEST-PXL-011 — Verification of AC-PXL-035.1, AC-PXL-035.2

- **Verifies:** AC-PXL-035.1, AC-PXL-035.2
- **Method:** unit sequences of colour commands, including the palette-index rule table.

### TEST-PXL-012 — Verification of AC-PXL-036.1, INV-PXL-006

- **Verifies:** AC-PXL-036.1, INV-PXL-006
- **Method:** property test over the three modes.

### TEST-PXL-013 — Verification of AC-PXL-036.2, AC-PXL-036.3

- **Verifies:** AC-PXL-036.2, AC-PXL-036.3
- **Method:** unit test with extreme coordinates and missing layers.

### TEST-PXL-014 — Verification of AC-PXL-037.1, AC-PXL-037.3

- **Verifies:** AC-PXL-037.1, AC-PXL-037.3
- **Method:** unit table; unit test of tool names.

### TEST-PXL-015 — Verification of AC-PXL-037.2

- **Verifies:** AC-PXL-037.2
- **Method:** unit comparison with the default table.

### TEST-PXL-016 — Verification of AC-PXL-038.1, AC-PXL-038.2

- **Verifies:** AC-PXL-038.1, AC-PXL-038.2
- **Method:** property test.

### TEST-PXL-050 — Verification of AC-PXL-051.1, AC-PXL-051.2

- **Verifies:** AC-PXL-051.1, AC-PXL-051.2
- **Method:** property test over the three modes against the RAS conversion functions.


### TEST-PXL-1422 — Verification of AC-PXL-035.3, AC-PXL-035.4, AC-PXL-035.5

- **Verifies:** AC-PXL-035.3, AC-PXL-035.4, AC-PXL-035.5
- **Method:** unit tests of the colour commands over RGBA, Gray and Indexed colours, with and without an existing sprite.

### TEST-PXL-1423 — Verification of AC-PXL-036.4, AC-PXL-036.5

- **Verifies:** AC-PXL-036.4, AC-PXL-036.5
- **Method:** unit test with an absent sprite and an absent frame; integration test of a sample across a stroke on another sprite.

### TEST-PXL-1424 — Verification of AC-PXL-037.4 to AC-PXL-037.11

- **Verifies:** AC-PXL-037.4, AC-PXL-037.5, AC-PXL-037.6, AC-PXL-037.7, AC-PXL-037.8, AC-PXL-037.9, AC-PXL-037.10, AC-PXL-037.11
- **Method:** property test of drawing commands with invalid snapshots; unit tests of the validation table and the text ranges; integration tests of the font refusal and of the two queries.

### TEST-PXL-1425 — Verification of AC-PXL-038.3 to AC-PXL-038.7

- **Verifies:** AC-PXL-038.3, AC-PXL-038.4, AC-PXL-038.5, AC-PXL-038.6, AC-PXL-038.7
- **Method:** property tests over every tool and both values of `temporary`, and over the session states with `previous` set and unset.

### TEST-PXL-1800 — Verification of AC-PXL-1800.1

- **Verifies:** AC-PXL-1800.1
- **Method:** integration test: a scripted change of colours and a tool setting between two saves, then close and reopen; byte comparison of the two saved files and a count of undo entries.

## 10. Error behaviour

Codes are defined in `errors.md`. Session commands never change document state. On any error the
state is unchanged (contracts.md §4). [checks: PC-C1-31, PC-C1-32, PC-C1-33]

## 11. Security

Colour values are bounded by their types; no field names a resource. The sampling query reads only
the named sprite. [checks: PC-C1-34, PC-C1-35, AC-PXL-036.5]

## 12. Platform considerations

None beyond the sRGB encoding rule of contracts.md §11, which is platform-independent. [checks: PC-C1-36]

## 13. References

- contracts.md §3, §11; RAS (`raster/pixel-buffer.md`, `raster/colour-modes.md`: `PixelValue`, `Rgba8`, `Gray8`, `PaletteIndex`, `nearest_index`).
- S3 (pixel editor ink documentation) for the default ink.

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlSequenceCase

- **Owner:** PXL

```rust
/// A session state and the commands applied to it in order (AC-PXL-035.1, AC-PXL-038.1, AC-PXL-038.2).
pub struct PxlSequenceCase {
    pub commands: Vec<Command>,
    pub state: AppState,
}
```

### type:PxlColourSetCase

- **Owner:** PXL

```rust
/// A colour set as foreground or background, with the sprite whose mode checks it, if any (INV-PXL-006, AC-PXL-035.2).
pub struct PxlColourSetCase {
    pub colour: PixelValue,
    pub sprite: Option<Id<Sprite>>,
    pub state: AppState,
}
```

### type:PxlSampleCase

- **Owner:** PXL

```rust
/// The parameters of one `qry:color.sample` (AC-PXL-036.1 to AC-PXL-036.3).
pub struct PxlSampleCase {
    pub frame: Id<Frame>,
    pub layer: Option<Id<Layer>>,
    pub source: SampleSource,
    pub sprite: Id<Sprite>,
    pub state: AppState,
    pub x: i32,
    pub y: i32,
}
```

### type:PxlBoundaryColourCase

- **Owner:** PXL

```rust
/// A session colour and the mode and palette of the sprite a stroke is drawn on (AC-PXL-051.1).
pub struct PxlBoundaryColourCase {
    pub colour: PixelValue,
    pub mode: ColorMode,
    pub palette: Palette,
    pub state: AppState,
}
```

```noema colour.mode_kind
def colour.mode_kind :: color_mode -> pxl_convert_kind.
colour.mode_kind(M) := case(M, [ Rgba() => ToRgba(), Grayscale() => ToGrayscale(), Indexed(_) => ToIndexed() ]).
```
