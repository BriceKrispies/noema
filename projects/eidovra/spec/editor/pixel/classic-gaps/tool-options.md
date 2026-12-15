# Parity gaps: context-bar options of the Eyedropper, Move, Paint Bucket and Gradient tools

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-850 to REQ-PXL-857 and TEST-PXL-850 to TEST-PXL-855. Decisions: ADR-1189 to ADR-1192.
The new commands are in the `color` and `cel` namespaces (contracts §9.1), whose owner is PXL. The tool settings they read are the additive fields of `ToolSettings` (`colour.md` §3), the new
types are declared in §2 below, and the paint bucket and gradient rules they change are in `tools/fill-gradient-effects.md` §1.2 to §1.4 and §3.3.

Sources, fetched 2026-12-12. The pixel editor Context Bar page (https://www.pixel-editor.org/docs/context-bar/) lists, for the Paint Bucket: Tolerance, Contiguous, Stop at grid, Refer to the active layer or to the visible layers, and 4 or 8 pixel
connectivity; for the Gradient: the same options plus the gradient type (linear or radial) and the dithering choice None, Bayer Matrix 2x2, 4x4 or 8x8; and, for the selection tools, a transparent colour and an Opaque or Transparent choice. The page names the options and
describes the connectivity, stop-at-grid and layer-reference options in one sentence each; it does not describe the dithering algorithm. The Eyedropper page (https://www.pixel-editor.org/docs/eyedropper/) names the pick mode (RGB by default, HSV or HSL)
and the sample choice All Layers (the composite), Current Layer (the active layer alone, blend modes ignored) and First Reference Layer, and the Move Tool page (https://www.pixel-editor.org/docs/move-tool/) names Auto Select Layer (Ctrl or Cmd with a
left click), the Shift axis lock, moving several cels at once by dragging one of them while they are selected in the timeline, and that the Background layer cannot be moved. The pixel editor issue tracker (issue 5685, closed in May 2026 by a commit
named "Fix eyedropper behavior without a reference layer") states that First Reference Layer behaves like All Layers when the sprite has no reference layer. Where these pages are silent, the file says so and records an Eidovra decision. Picking a colour from
outside the application window is not in this file.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-850 | Eyedropper pick mode: RGB, HSV or HSL |
| Requirement | REQ-PXL-851 | Eyedropper sample source: All Layers, Current Layer, First Reference Layer |
| Requirement | REQ-PXL-852 | Move tool Auto Select Layer |
| Requirement | REQ-PXL-853 | Move tool drag of several selected cels |
| Requirement | REQ-PXL-854 | Paint bucket: 4 or 8 pixel connectivity and Stop at grid |
| Requirement | REQ-PXL-855 | Paint bucket: refer to the active layer or to the visible layers |
| Requirement | REQ-PXL-856 | Gradient dithering: None, Bayer 2x2, 4x4, 8x8 |
| Requirement | REQ-PXL-857 | The new tool settings: storage, defaults and validation |
| Command | cmd:color.pick | Sample a pixel by the pick mode and the sample source, and assign it to the foreground or the background colour |
| Command | cmd:cel.translate | Move several cels by one offset, as one undo step |
| Type | type:PickMode, type:PickSource, type:ColourModel, type:GradientDither | the option types of this file (`Connectivity` is RAS's) |

## 2. Types

### type:PickMode

- **Owner:** PXL

The colour model in which an eyedropper pick is stored (the Eyedropper page: RGB by default, HSV or HSL). The pixel value of the picked colour does not depend on it (§3); the mode decides which model the colour bar edits from.

```rust
pub enum PickMode { Rgb, Hsv, Hsl }
```

### type:PickSource

- **Owner:** PXL

Where the eyedropper reads a pixel from. It is a different type from `SampleSource` (`colour.md` §2) because `SampleSource` is also the source of the paint bucket, the magic wand and select-by-colour, which have no reference-layer choice.

```rust
pub enum PickSource {
    AllLayers,             // the composite of the visible layers at the frame (SampleSource::VisibleComposite)
    CurrentLayer,          // the cel of the active layer alone; no composite, so no blend mode, opacity or visibility applies
    FirstReferenceLayer,   // the cel of the first reference layer of the sprite (§4.3)
}
```

### type:ColourModel

- **Owner:** PXL

The model in which a session colour is held: `mode` and three components. For `Rgb` the three components are `0.0` and unused (the pixel value is the colour). For `Hsv` and `Hsl`, `hue` is in degrees in `[0, 360)`, `sat` and `third` (the value `V` of HSV or the lightness `L` of HSL) are in `[0, 1]`.

```rust
pub struct ColourModel {
    pub mode: PickMode,
    pub hue: f64,
    pub sat: f64,
    pub third: f64,
}
```

`ColorState` (`colour.md` §2) gains two fields of this type, `foreground_model` and `background_model`, both `ColourModel { Rgb, 0.0, 0.0, 0.0 }` by default. Every command that sets a colour by its pixel value (`cmd:color.set_foreground`, `cmd:color.set_background`, `cmd:color.swap`, `cmd:color.reset`) leaves the slot it writes with the model `Rgb`; `cmd:color.swap` swaps the models together with the colours. Only `cmd:color.pick` stores another model.

### Connectivity

`Connectivity { Four, Eight }` is RAS's type (`raster/raster-algorithms.md`, `type:Connectivity`, also used by flood fill); this file does not define it again. It is the paint bucket's neighbourhood in Contiguous mode: 4 pixel or 8 pixel connectivity.

### type:GradientDither

- **Owner:** PXL

```rust
pub enum GradientDither { NoDither, Bayer2x2, Bayer4x4, Bayer8x8 }   // the dithering choice of the Gradient tool
```

`Bayer2x2`, `Bayer4x4` and `Bayer8x8` are the `BayerSize` values `B2`, `B4` and `B8` of RAS (`raster/dithering.md` §8.1).

### The new fields of ToolSettings

`ToolSettings` (`colour.md` §3) gains these fields, after `dynamics`, in this order. Each is additive: a field that a tool does not read keeps its stored value and is not validated against it (rule 7 of `colour.md` §3).

| Field | Type | Read by | Default | Serial form |
|---|---|---|---|---|
| `pick_mode` | `PickMode` | Eyedropper | `Rgb` | `rgb`, `hsv`, `hsl` |
| `pick_source` | `PickSource` | Eyedropper | `AllLayers` | `all_layers`, `current_layer`, `first_reference_layer` |
| `move_auto_select` | `bool` | Move | `false` | `true` / `false` |
| `fill_connectivity` | `Connectivity` | Paint Bucket | `Four` | `four`, `eight` |
| `fill_stop_at_grid` | `bool` | Paint Bucket | `false` | `true` / `false` |
| `gradient_dither` | `GradientDither` | Gradient | `NoDither` | `none`, `bayer2x2`, `bayer4x4`, `bayer8x8` |

The serial forms are the variant names in `snake_case` (ADR-0202). The defaults reproduce the behaviour before the fields existed (RGB pick of the composite, Move without Auto Select, 4 connectivity, no stop at grid, no dithering), so no stored settings value and no existing criterion changes meaning. The Move tool settings entry is the one that `cmd:tool.select` with `move` makes active; a temporary Ctrl switch reads `move_auto_select` as `true` whatever the stored value is (§5.1).

## 3. The Eyedropper (REQ-PXL-850, REQ-PXL-851)

The Eyedropper tool (`tools/navigation-picking.md` §2) reads the settings entry of `ToolId::Eyedropper`. On a press, and on each drag that enters a new cell, the boundary sends `cmd:color.pick` with `mode = pick_mode`, `source = pick_source`, the active layer of the document as `layer`, the active frame, the cell under the pointer, and `slot = Foreground` for the primary button or `Background` for the secondary button. The temporary Eyedropper of the Alt switch reads the same entry. With the default settings the assigned pixel is the composite sample of `qry:color.sample` (AC-PXL-020.1 is stated for the defaults). The Eyedropper page documents the right-click behaviour as a preference (Preferences, Editor); the preference is not in this file.

### ColorCommand addition

`ColorCommand` (`colour.md` §6) gains the variant

```rust
Pick { sprite: Id<Sprite>, frame: Id<Frame>, layer: Option<Id<Layer>>, x: i32, y: i32, slot: ColourSlot, mode: PickMode, source: PickSource }
```

after `Reset`.

### cmd:color.pick — Sample a pixel and assign it to a colour slot

- **Satisfies:** REQ-PXL-850, REQ-PXL-851
- **Gating:** REQ-PXL-036, REQ-PXL-850, REQ-PXL-851
- **Effects:** none
- **Limits:** none
- **Payload:** `{ sprite: Id<Sprite>, frame: Id<Frame>, layer: Option<Id<Layer>>, x: i32, y: i32, slot: ColourSlot, mode: PickMode, source: PickSource }`. `layer` is read only when `source` is `CurrentLayer`; it is ignored for the two other sources.
- **Result:** `ColorState` after the change.
- **Errors:** err:draw.target_not_found, err:color.sample_out_of_bounds
- **Undo:** Not undoable (session state, `colour.md`). It changes no document.
- **Surfaces:** The Eyedropper tool and the Alt temporary switch (§3); MCP tool `color.pick`; CLI `eidovra color pick`. UI: the tool options bar of the Eyedropper holds the pick mode and the sample choice.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite) or \+ frame.exists(State, Sprite, Frame)` | `err:draw.target_not_found` | `AC-PXL-851.4` |
| 2 | `\+ sprite.contains_point(State, Sprite, X, Y)` | `err:color.sample_out_of_bounds` | `AC-PXL-851.4` |
| 3 | `Source == CurrentLayer() and \+ sprite.layer_present(State, Sprite, Layer)` | `err:draw.target_not_found` | `AC-PXL-851.4` |
| 4 | `true` | `ok(pick.applied_state(State, Sprite, Frame, Layer, X, Y, Slot, Mode, Source), pick.state_after(State, Sprite, Frame, Layer, X, Y, Slot, Mode, Source), [])` | `REQ-PXL-850`, `REQ-PXL-851`, `AC-PXL-850.1` |

The rows are the checks of `qry:color.sample` (`colour.md` §6) in the same order and with the same codes, so a pick and a sample of the same pixel fail alike. `sprite.layer_present` holds when `Layer` is `Some` and names a layer of the sprite.

### 3.1 The picked value

For a sprite of colour mode `M`, the pixel `P` is `pick.pixel(State, Sprite, Frame, Layer, X, Y, Source)`, a value of `M` (`PixelValue`), by the sample rules of §4. `Rgba` and `Gray` pixels are stored as they are, `Indexed` pixels as the index. The slot receives `P` and the model `pick.model(Sprite, P, Mode)`: for `Rgb` the model `ColourModel { Rgb, 0.0, 0.0, 0.0 }`; for `Hsv` and `Hsl` the model of the pixel's colour. The colour of a pixel is its RGB: an `Rgba` pixel's `r, g, b` (alpha is not part of the model and stays in the pixel value), a `Gray` pixel's value `v` as `r = g = b = v` (`colour.gray_to_rgba`), an `Indexed` pixel's palette entry (`colour.indexed_to_rgba`; the transparent index and an index outside the palette give `0, 0, 0`). The conversion RGB to HSV or HSL is the one of `color-image/adjustments.md` §5 (the same `max`, `min`, `d` and hue formula), with the channels `v / 255` as `f64`. A grey (`d = 0`) has `hue = 0.0` and `sat = 0.0`.

The pixel does not depend on the mode: the pick of the same pixel in `Rgb`, `Hsv` and `Hsl` assigns the same `PixelValue`. The model is a held decomposition of it, so the colour bar can edit the saturation of a grey pick without losing its hue and so that a pick in HSV followed by an inverse conversion reproduces the pixel (AC-PXL-850.2). The Eyedropper page does not say how alpha is picked or stored; the Eidovra decision is that the whole pixel value including alpha is assigned, as before this file.

```noema pick.model
def pick.fmax :: f64 -> f64 -> f64.
pick.fmax(A, B) := ( A > B -> A ; B ).

def pick.fmin :: f64 -> f64 -> f64.
pick.fmin(A, B) := ( A < B -> A ; B ).

def pick.mod6 :: f64 -> f64.
pick.mod6(X) := X - 6.0 * f64.floor(X / 6.0).

def pick.hue :: f64 -> f64 -> f64 -> f64.
pick.hue(R, G, B) :=
    Mx is pick.fmax(R, pick.fmax(G, B)),
    D is Mx - pick.fmin(R, pick.fmin(G, B)),
    ( D == 0.0 -> 0.0
    ; Mx == R -> 60.0 * pick.mod6((G - B) / D)
    ; Mx == G -> 60.0 * ((B - R) / D + 2.0)
    ; 60.0 * ((R - G) / D + 4.0) ).

def pick.model_of_rgb :: pick_mode -> int -> int -> int -> colour_model.
pick.model_of_rgb(Mode, R8, G8, B8) :=
    R is f64.of_int(R8) / 255.0,
    G is f64.of_int(G8) / 255.0,
    B is f64.of_int(B8) / 255.0,
    Mx is pick.fmax(R, pick.fmax(G, B)),
    Mn is pick.fmin(R, pick.fmin(G, B)),
    D is Mx - Mn,
    H is pick.hue(R, G, B),
    case(Mode, [ Rgb() => ColourModel(Rgb(), 0.0, 0.0, 0.0)
               , Hsv() => ColourModel(Hsv(), H, ( Mx > 0.0 -> D / Mx ; 0.0 ), Mx)
               , Hsl() => ColourModel(Hsl(), H,
                                      ( D == 0.0 -> 0.0 ; D / (1.0 - f64.abs((Mx + Mn) - 1.0)) ),
                                      (Mx + Mn) / 2.0) ]).

def pick.rgb_of_model :: colour_model -> (int, int, int).
pick.rgb_of_model(M) :=
    H is hue(M),
    S is sat(M),
    T is third(M),
    C is case(mode(M), [ Hsv() => T * S, Hsl() => (1.0 - f64.abs(2.0 * T - 1.0)) * S, Rgb() => 0.0 ]),
    X is C * (1.0 - f64.abs(pick.mod2(H / 60.0) - 1.0)),
    Off is case(mode(M), [ Hsv() => T - C, Hsl() => T - C / 2.0, Rgb() => 0.0 ]),
    Sec is f64.floor_to_i64(H / 60.0),
    case(mode(M), [ Rgb() => unreachable("pick.rgb-model-has-no-components")
                  , Hsv() => pick.sector(Sec, C, X, Off)
                  , Hsl() => pick.sector(Sec, C, X, Off) ]).

def pick.mod2 :: f64 -> f64.
pick.mod2(X) := X - 2.0 * f64.floor(X / 2.0).

def pick.q8 :: f64 -> int.
pick.q8(X) := f64.round_half_even(pick.fmax(0.0, pick.fmin(255.0, X * 255.0))).

def pick.sector :: int -> f64 -> f64 -> f64 -> (int, int, int).
pick.sector(Sec, C, X, Off) :=
    ( Sec == 0 -> (pick.q8(C + Off), pick.q8(X + Off), pick.q8(Off))
    ; Sec == 1 -> (pick.q8(X + Off), pick.q8(C + Off), pick.q8(Off))
    ; Sec == 2 -> (pick.q8(Off), pick.q8(C + Off), pick.q8(X + Off))
    ; Sec == 3 -> (pick.q8(Off), pick.q8(X + Off), pick.q8(C + Off))
    ; Sec == 4 -> (pick.q8(X + Off), pick.q8(Off), pick.q8(C + Off))
    ; (pick.q8(C + Off), pick.q8(Off), pick.q8(X + Off)) ).
```

The inverse is the sector table of `color-image/adjustments.md` §5 (sector `Sec` of `hue / 60`, `C`, `X` and the offset as there); a hue of exactly `360.0` does not occur because `hue` is in `[0, 360)`.

## 4. The sample sources (REQ-PXL-851)

The sample `pick.pixel(State, Sprite, Frame, Layer, X, Y, Source)` is, for the cell `(X, Y)` of the canvas:

### 4.1 AllLayers

The value of `qry:color.sample` with `source = VisibleComposite` (`colour.md` §6): the RAS flatten of the visible layers at the frame (`raster/compositing.md` §8.5), in the sprite's mode.

### 4.2 CurrentLayer

The raw pixel of the cel of `Layer` at `Frame`, at the canvas cell `(X, Y)` (the cel origin is subtracted as in `fill.sample`, `tools/fill-gradient-effects.md` §1.4), with no compositing: the cel opacity, the layer opacity, the blend mode and the layer's visibility do not apply, as the Eyedropper page says of Current Layer. A cell outside the cel, a frame with no cel on the layer, and a layer that is a group or a tilemap layer give the transparent value of the mode (`Rgba(0, 0, 0, 0)`, `Gray(0, 0)`, `Indexed(t)`); a linked cel is read through its holder (`structure/cels.md` §5). A hidden or locked layer is read like any other: the pick reads and never writes.

### 4.3 FirstReferenceLayer

The reference layers of a sprite are its image layers with the reference flag (`flags.reference`, `structure/layers.md` §5). The **first** reference layer is the lowest one in the bottom-to-top, depth-first order of the layer tree (`structure/layers.md` §1), the order that the flatten uses. The pixel is read from its cel at `Frame` as in §4.2 (raw, no opacity or blend), whatever the layer's visibility. When the sprite has no reference layer, the pick behaves like `AllLayers`: the pixel editor issue 5685 asked for exactly this, so that the choice does not look broken, and its fix is cited above. The Eyedropper page does not say which of several reference layers is the first; the order above is an Eidovra decision.

```noema pick.sample
def pick.flat_rgba :: sprite -> id(frame) -> int -> int -> rgba8.
pick.flat_rgba(Sp, F, X, Y) := composite.flat(Sp, None(), F, X, Y).

def pick.reference_layers :: sprite -> array(id(layer)).
pick.reference_layers(Sp) :=
    array.filter(pick.layer_is_reference(Sp), layer.bottom_to_top_leaves(Sp)).

def pick.layer_is_reference :: sprite -> id(layer) -> bool.
pick.layer_is_reference(Sp, L) :=
    case(target.find_layer(Sp, L), [ None() => false, Some(Ly) => flags.reference(flags(Ly)) ]).

def pick.cel_pixel :: sprite -> id(frame) -> id(layer) -> int -> int -> pixel_value.
pick.cel_pixel(Sp, F, L, X, Y) :=
    case(cel.at(Sp, L, F), [ None() => ras.transparent_value(colour_mode(Sp))
                           , Some(C) => ras.pixel_at(cel.image_of(Sp, C), X - cel.origin_x(Sp, C), Y - cel.origin_y(Sp, C)) ]).

def pick.pixel_of_sprite :: sprite -> id(frame) -> option(id(layer)) -> int -> int -> pick_source -> pixel_value.
pick.pixel_of_sprite(Sp, F, L, X, Y, Source) :=
    case(Source,
         [ AllLayers() => Rgba(pick.flat_rgba(Sp, F, X, Y))
         , CurrentLayer() => case(L, [ Some(Ly) => pick.cel_pixel(Sp, F, Ly, X, Y), None() => unreachable("pick.layer-checked-by-row") ])
         , FirstReferenceLayer() =>
             case(pick.reference_layers(Sp),
                  [ [] => Rgba(pick.flat_rgba(Sp, F, X, Y))
                  , Refs => pick.cel_pixel(Sp, F, array.at(Refs, 0), X, Y) ]) ]).
```

`layer.bottom_to_top_leaves`, `cel.at`, `cel.image_of`, `cel.origin_x`, `cel.origin_y` and `ras.transparent_value` are the accessors of `structure/layers.md`, `structure/cels.md` and `raster/pixel-buffer.md`; where a name differs, the accessor with that meaning is meant.

## 5. The Move tool (REQ-PXL-852, REQ-PXL-853)

The Move tool moves cels; with a selection it moves the selected content (`tools/navigation-picking.md` §7, `transform/transform.md`, `selection/drop-and-modifiers.md`). This section is the cel gesture.

### 5.1 Auto Select Layer (REQ-PXL-852)

The Move page says that Ctrl (Cmd on macOS) with a left click selects the Move tool with Auto Select Layer. The Eidovra rule that follows is the same as the existing Ctrl switch of `tools/navigation-picking.md` §5.2, which already moves "the cel under the pointer": a Ctrl switch always runs with Auto Select Layer on, and the Move tool reached by its key `V` runs with it when `move_auto_select` is `true`.

At the press of a Move gesture with Auto Select Layer on, the boundary picks a layer at the cell `(X, Y)` of the active frame: the **picked layer** is the topmost layer, in the compositing order of `structure/cels.md` §3 (the z-index rule), that is a visible image layer (not a group, not a tilemap layer, not a reference layer) whose cel at the active frame has a non-transparent pixel at `(X, Y)` (alpha above 0 for Rgba and Gray, an index other than the transparent index for Indexed). A locked layer is picked like any other and the move is then refused (`err:layer.locked`), because the pick reads and never writes. When no layer is picked, the gesture is cancelled: no command, no change. The Move page does not describe the pick; the rules above are an Eidovra decision.

The picked layer becomes the active layer of the document (a UI state change, not a command), and the cels that the drag moves are those of §5.2.

```noema move.pick
def move.cel_hit :: sprite -> id(frame) -> id(layer) -> int -> int -> bool.
move.cel_hit(Sp, F, L, X, Y) := (\+ ras.is_transparent_value(pick.cel_pixel(Sp, F, L, X, Y))).

def move.pick_layer :: sprite -> id(frame) -> int -> int -> option(id(layer)).
move.pick_layer(Sp, F, X, Y) :=
    array.first(array.filter(L => move.cel_hit(Sp, F, L, X, Y) and move.layer_pickable(Sp, L),
                             array.reverse(layer.composite_order(Sp, F)))).

def move.layer_pickable :: sprite -> id(layer) -> bool.
move.layer_pickable(Sp, L) :=
    case(target.find_layer(Sp, L), [ None() => false
                                   , Some(Ly) => layer.is_image(Ly) and layer.is_visible(Ly) and (\+ flags.reference(flags(Ly))) ]).
```

### 5.2 The cels a drag moves (REQ-PXL-853)

With no selection mask (`selection/state.md`), a Move drag moves cels, not pixels:

1. Let `T` be the cel of the picked layer (Auto Select on) or of the active layer (Auto Select off) at the active frame.
2. If the timeline cel selection (`timeline/behaviour.md` §1) holds two or more cels and `T` is one of them, the moved set is the whole cel selection: the Move page says to select several cels in the timeline and drag one of them in the sprite editor. Otherwise the moved set is `{T}`.
3. On release the boundary sends one `cmd:cel.translate` with the moved set and the offset `(dx, dy)` of the pointer from the press cell to the release cell, in whole canvas cells. `Shift` held during the drag locks the offset to the axis of the larger absolute component (the Move page: Shift locks the x or the y axis); `dx` or `dy` of the other axis is `0`.
4. A drag whose offset is `(0, 0)` sends no command.

With a selection mask, a press inside the mask moves the selected content, not the cel (`selection/drop-and-modifiers.md` §3); a press outside the mask moves cels as above.

### CelCommand addition

`CelCommand` (`structure/cels.md` §1) gains the variant

```rust
Translate { document: Id<Document>, sprite: Id<Sprite>, cels: Vector<Id<Cel>>, dx: i32, dy: i32 }
```

after `Move`.

### cmd:cel.translate — Move several cels by one offset

- **Satisfies:** REQ-PXL-852, REQ-PXL-853
- **Gating:** REQ-PXL-404, REQ-PXL-416, REQ-PXL-423, REQ-PXL-497, REQ-PXL-852, REQ-PXL-853
- **Effects:** none
- **Limits:** limit.cel_position_abs_max, limit.cel_translate_max
- **Payload:** `CelTranslate { document: Id<Document>, sprite: Id<Sprite>, cels: Vector<Id<Cel>>, dx: i32, dy: i32 }`. `cels` has between 1 and 10,000 entries with no repeated id (`limit.cel_translate_max`).
- **Result:** `CelReceipt` of the first cel of `cels`, whose `changed` list holds every moved cel in the order of `cels` (`structure/cels.md` §8).
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.translate_count, err:cel.invalid_position, err:layer.locked, err:cel.background_immovable
- **Undo:** Undoable as one history entry holding the previous position of every moved cel. A single undo restores all of them.
- **Surfaces:** The Move tool (§5.2); MCP tool `cel_translate`; CLI `eidovra cel translate`. UI: no menu item.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.cel_translate_max` | `10000` | cels | `REQ-PXL-853` |

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `array.len(Cels) < 1 or array.len(Cels) > limit.cel_translate_max or array.has_repeat(Cels)` | `err:cel.translate_count` | `REQ-PXL-853`, `AC-PXL-853.2` |
| 4 | `\+ array.all(Cels, C => cel.exists(State, Document, Sprite, C))` | `err:cel.not_found` | `REQ-PXL-853`, `AC-PXL-853.2` |
| 5 | `array.any(Cels, C => layer.is_locked(State, Document, Sprite, cel.layer_of(State, Document, Sprite, C)))` | `err:layer.locked` | `REQ-PXL-416`, `AC-PXL-853.2` |
| 6 | `array.any(Cels, C => layer.is_background(State, Document, Sprite, cel.layer_of(State, Document, Sprite, C)))` | `err:cel.background_immovable` | `REQ-PXL-423`, `REQ-PXL-853`, `AC-PXL-853.2` |
| 7 | `array.any(Cels, C => cel.translate_out(State, Document, Sprite, C, Dx, Dy, limit.cel_position_abs_max))` | `err:cel.invalid_position` | `REQ-PXL-460`, `AC-PXL-853.2` |
| 8 | `true` | `ok(cel.translated_state(State, Document, Sprite, Cels, Dx, Dy), cel.translate_receipt(State, Document, Sprite, Cels), [])` | `REQ-PXL-853`, `AC-PXL-853.1` |

The rows are the `Errors` line in order, with `err:document.not_found` first (`AC-PXL-497.2`). The command is atomic: when any cel is refused, no cel moves. `cel.translate_out` holds when the new position of the cel (its position plus `(Dx, Dy)`) has an axis outside `-limit.cel_position_abs_max ..= limit.cel_position_abs_max`. The command changes each cel's `position` by `(Dx, Dy)` and nothing else; a linked cel's position is its own, so it does not move the other cels that share its pixels (`structure/cels.md` `cmd:cel.set_properties`, Semantics). The Background layer's cel stays at the origin (REQ-PXL-423), which is why a Background cel is refused: the Move page states that the Background layer cannot be moved.

```noema cel.translate
def cel.translate_position :: position -> int -> int -> position.
cel.translate_position(P, Dx, Dy) := Position(x(P) + Dx, y(P) + Dy).

def cel.translated_cels :: map(id(cel), cel) -> array(id(cel)) -> int -> int -> map(id(cel), cel).
cel.translated_cels(M, Ids, Dx, Dy) :=
    array.fold(( Acc, Id => map.insert(Acc, Id, cel.with_position(map.get(Acc, Id), cel.translate_position(position(map.get(Acc, Id)), Dx, Dy))) ), M, Ids).
```

## 6. The Paint Bucket (REQ-PXL-854, REQ-PXL-855)

### 6.1 Connectivity and Stop at grid (REQ-PXL-854)

The Contiguous region of `fill-gradient-effects.md` §1.3 is the set of matching cells reached from the seed by steps to the neighbouring cells. The neighbours of a cell `(x, y)` are, with `fill_connectivity`:

- `Four`: `(x - 1, y)`, `(x + 1, y)`, `(x, y - 1)`, `(x, y + 1)`. This is the rule of every version before this file.
- `Eight`: the four above and the four diagonal cells `(x - 1, y - 1)`, `(x + 1, y - 1)`, `(x - 1, y + 1)`, `(x + 1, y + 1)`.

`fill_connectivity` has no effect in Global mode (`fill_contiguous = false`), and none on the magic wand, which stays 4-connected (`selection/shapes-and-wand.md` §4).

**Stop at grid.** The Context Bar page says that with Contiguous mode on and the grid enabled the fill stops at the grid lines. The sprite's grid (`structure/types.md` `Grid`: `origin`, `cell`, `visible`) divides the canvas into grid cells: the cell `(x, y)` lies in the grid cell `(floor((x - ox) / w), floor((y - oy) / h))` with `(ox, oy)` the grid origin and `(w, h)` the grid cell size (floor division, so cells left of or above the origin lie in grid cells of negative index). `fill_stop_at_grid` is **in effect** when it is `true`, `fill_contiguous` is `true` and the sprite's grid is visible (`Grid.visible`; "enabled" on the page is read as the grid that is shown; an Eidovra decision, the page does not define it). While it is in effect, a step from a cell to a neighbour is allowed only when both cells lie in the same grid cell, so the region never contains a cell of another grid cell than the seed's. When it is not in effect, grid lines do not matter.

The region of §1.3 with these two rules is `fill.region_general` below. The scanline search of `fill-gradient-effects.md` §1.4 is the first-slice form for the case `Four` with `fill_stop_at_grid` not in effect; for that case both give the same set (AC-PXL-854.1), and any other case uses `fill.region_general`, a cell by cell search that visits each cell once.

```noema fill.region_general
def fill.grid_cell_of :: grid -> (int, int) -> (int, int).
fill.grid_cell_of(G, Q) :=
    case(Q, [ Mk(X, Y) => ( ras.floor_div(X - x(origin(G)), width(cell(G))), ras.floor_div(Y - y(origin(G)), height(cell(G))) ) ]).

def fill.stop_in_effect :: sprite -> tool_settings -> bool.
fill.stop_in_effect(Sp, Set) := fill_stop_at_grid(Set) and fill_contiguous(Set) and visible(grid(Sp)).

def fill.neighbour_offsets :: connectivity -> array((int, int)).
fill.neighbour_offsets(Four()) := [ (0 - 1, 0), (1, 0), (0, 0 - 1), (0, 1) ].
fill.neighbour_offsets(Eight()) := [ (0 - 1, 0), (1, 0), (0, 0 - 1), (0, 1), (0 - 1, 0 - 1), (1, 0 - 1), (0 - 1, 1), (1, 1) ].

def fill.scan_applies :: sprite -> tool_settings -> bool.
fill.scan_applies(Sp, Set) := fill_contiguous(Set) and fill_connectivity(Set) == Four() and (\+ fill.stop_in_effect(Sp, Set)).

def fill.may_step :: sprite -> tool_settings -> (int, int) -> (int, int) -> bool.
fill.may_step(Sp, Set, From, To) :=
    ( fill.stop_in_effect(Sp, Set) -> fill.grid_cell_of(grid(Sp), From) == fill.grid_cell_of(grid(Sp), To) ; true ).

def fill.step_cell :: (int, int) -> (int, int) -> (int, int).
fill.step_cell(Q, Off) := case(Q, [ Mk(X, Y) => case(Off, [ Mk(Dx, Dy) => (X + Dx, Y + Dy) ]) ]).

def fill.next_cells :: sprite -> draw_target -> tool_settings -> pixel_value -> (int, int) -> array(bool) -> array((int, int)).
fill.next_cells(Sp, T, Set, V0, Q, Vis) :=
    array.filter(N => draw.clip_cell(Sp, N)
                      and fill.may_step(Sp, Set, Q, N)
                      and (\+ array.at(Vis, fill.idx(Sp, fst(N), snd(N))))
                      and fill.matches(Sp, T, fill_sample(Set), V0, fill_tolerance(Set), N),
                 array.map(O => fill.step_cell(Q, O), fill.neighbour_offsets(fill_connectivity(Set)))).

def fill.flood_general :: sprite -> draw_target -> tool_settings -> pixel_value -> array((int, int)) -> array(bool) -> array((int, int)) -> array((int, int)).
fill.flood_general(Sp, T, Set, V0, Queue, Vis, Out) :=
    ( array.len(Queue) == 0 -> Out
    ; fill.flood_general(Sp, T, Set, V0, array.concat(array.tabulate(array.len(Queue) - 1, K, array.at(Queue, K + 1)), fill.next_cells(Sp, T, Set, V0, array.at(Queue, 0), Vis)),
                         fill.mark_all(Sp, Vis, fill.next_cells(Sp, T, Set, V0, array.at(Queue, 0), Vis)),
                         array.concat(Out, fill.next_cells(Sp, T, Set, V0, array.at(Queue, 0), Vis))) ).

def fill.mark_all :: sprite -> array(bool) -> array((int, int)) -> array(bool).
fill.mark_all(Sp, Vis, Cells) := array.fold(fill.mark_cell(Sp), Vis, Cells).

def fill.mark_cell :: sprite -> array(bool) -> (int, int) -> array(bool).
fill.mark_cell(Sp, V, C) := array.set(V, fill.idx(Sp, fst(C), snd(C)), true).

def fill.region_general :: sprite -> draw_target -> tool_settings -> int -> int -> array((int, int)).
fill.region_general(Sp, T, Set, X, Y) :=
    V0 is fill.sample_of(Sp, T, fill_sample(Set), X, Y),
    ( fill.matches(Sp, T, fill_sample(Set), V0, fill_tolerance(Set), (X, Y))
      -> fill.flood_general(Sp, T, Set, V0, [ (X, Y) ],
                            array.set(array.tabulate(width(size(Sp)) * height(size(Sp)), K, false), fill.idx(Sp, X, Y), true),
                            [ (X, Y) ])
      ; [] ).
```

`fill.region` of `fill-gradient-effects.md` §1.4 dispatches: when `fill.scan_applies` holds it is the scanline region (`fill.region_scan`, the former definition of `fill.region`); a contiguous fill otherwise uses `fill.region_general`; a global fill uses `fill.global`. The selection mask applies during the search exactly as §1.3 says: `fill.matches` is false outside the mask.

### 6.2 Refer to the visible layers (REQ-PXL-855)

The Context Bar page gives the paint bucket two references: the active layer, and the visible layers, in which case the fill is still written to the active layer and the visible layers only decide which cells match. These are `SampleSource::Layer` and `SampleSource::VisibleComposite` (`colour.md` §2), the settings value `fill_sample`. Before this file the visible-composite path of the bucket was `unreachable("draw.slice.sample-visible-composite")` (ledger WG-6781-C, "Remaining"); it is now defined by `fill.visible_sample`, and `fill.sample_of` of `fill-gradient-effects.md` §1.2 calls it. The sample image is the RAS flatten of the visible layers at the target frame, in the sprite's mode (§1.2 of that file), read at the canvas cell; a hidden layer does not take part, and the cel of the target layer does only if its layer is visible. The matching distance of §1.3 is the one of the sprite's mode, applied to composite values. The written values come from the target layer (§1.4); the search is bounded by the same work limit.

```noema fill.visible
def fill.visible_sample :: sprite -> draw_target -> int -> int -> pixel_value.
fill.visible_sample(Sp, T, X, Y) :=
    case(T, [ Cel(C) => Rgba(pick.flat_rgba(Sp, frame(C), X, Y)), Override(_, _, _) => Rgba(Rgba8(0, 0, 0, 0)) ]).
```

## 7. Gradient dithering (REQ-PXL-856)

The Gradient tool's dither choice is `gradient_dither`. With `NoDither` the colour of each cell is the interpolated colour of `tools/fill-gradient-effects.md` §3.3, as before. With a Bayer choice the cell is written with exactly one of the two endpoint colours, chosen by the ordered threshold of the cell:

1. `t` is the parameter of the cell (§3.2 of that file) and `level = round_half_even(t * 255.0)` as an integer in `0..=255` (`f64`, the float rule of `traceability/mechanical-forms.md` §2).
2. The threshold of the cell `(x, y)` (canvas coordinates, so the pattern is anchored to the canvas and does not move with the gradient) for the size `n` of the choice (2, 4 or 8) is `T = ((2 * M + 1) * 128) div (n * n)` with `M = M_n[y rem_euclid n][x rem_euclid n]` the Bayer matrix entry of `raster/dithering.md` §8.1: the rule of RAS `dither_select` (§8.6 of that file) with the same integer arithmetic.
3. The cell takes `end_colour` when `level > T`, and `start_colour` otherwise. The chosen colour is the `src` of `ink_apply` with `a8 = 255` as in §3.3, so the ink, the mask and the writing region of §3.4 apply unchanged.

`T <= 254` for every size, so `level = 0` selects `start_colour` in every cell and `level = 255` selects `end_colour` in every cell. Both colours are already values of the sprite's mode, so an Indexed sprite needs no palette lookup and no `nearest_index`: the dithered gradient of an Indexed sprite is a two-index pattern, which also keeps it inside the palette. the pixel editor's page lists the four dither choices and does not describe the algorithm (the matrices of the Bayer family are RAS's, `raster/dithering.md` §8.1); the two-colour rule above is an Eidovra decision (ADR-1190). The ink `Shading` is still refused for a gradient (`AC-PXL-015.3`), dithered or not.

```noema gradient.dither
def gradient.bayer_size :: gradient_dither -> option(bayer_size).
gradient.bayer_size(NoDither()) := None().
gradient.bayer_size(Bayer2x2()) := Some(B2()).
gradient.bayer_size(Bayer4x4()) := Some(B4()).
gradient.bayer_size(Bayer8x8()) := Some(B8()).

def gradient.dither_threshold :: bayer_size -> int -> int -> int.
gradient.dither_threshold(Size, X, Y) :=
    N is dither.side(Size),
    ((2 * dither.bayer_matrix_entry(Size, ras.rem_euclid(X, N), ras.rem_euclid(Y, N)) + 1) * 128) / (N * N).

def gradient.level :: f64 -> int.
gradient.level(T) := f64.round_half_even(T * 255.0).

def gradient.dither_pick :: bayer_size -> int -> int -> f64 -> bool.
gradient.dither_pick(Size, X, Y, T) := gradient.level(T) > gradient.dither_threshold(Size, X, Y).

def gradient.cell_colour :: gradient_dither -> gradient_kind -> vec2 -> vec2 -> pixel_value -> pixel_value -> color_mode -> int -> int -> pixel_value.
gradient.cell_colour(Dither, Kind, Start, End, StartColour, EndColour, Mode, I, J) :=
    T is gradient.parameter(Kind, Start, End, I, J),
    case(gradient.bayer_size(Dither),
         [ None() => gradient.rounded_colour(Mode, StartColour, EndColour, T)
         , Some(Size) => ( gradient.dither_pick(Size, I, J, T) -> EndColour ; StartColour ) ]).
```

## 8. Settings validation (REQ-PXL-857)

`cmd:tool.set_settings` accepts every value of the six new fields: each has a finite type, so there is no `err:tool.setting_out_of_range` for them. `fill_stop_at_grid` and `fill_connectivity` are read by the Paint Bucket only, `gradient_dither` by the Gradient only, `pick_mode` and `pick_source` by the Eyedropper only and `move_auto_select` by the Move tool only, as the table of §2 states (rule 7 of `colour.md` §3).

## 9. Requirements

### REQ-PXL-850 — Eyedropper pick mode: RGB, HSV or HSL

- **Statement:** `cmd:color.pick` assigns the sampled pixel value to the chosen slot whatever the pick mode, and stores with it the model of §3.1 for the mode; the model reproduces the pixel's RGB.
- **Priority:** must

#### AC-PXL-850.1 — The pixel does not depend on the mode

- **Criterion:** For 2,000 generated sprites (Rgba, Grayscale and Indexed), random cells, both slots and every sample source, the `PixelValue` assigned by `cmd:color.pick` with `Hsv` and with `Hsl` equals the one assigned with `Rgb`, and the other slot and every document are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_pick_case,
        holds(pixel_of_slot(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Hsv(), source(K))), slot(K))
              == pixel_of_slot(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Rgb(), source(K))), slot(K))
              and pixel_of_slot(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Hsl(), source(K))), slot(K))
                  == pixel_of_slot(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Rgb(), source(K))), slot(K))
              and other_slot_pixel(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Hsv(), source(K))), slot(K))
                  == other_slot_pixel(state(K), slot(K))
              and documents(cmd.after(state(K), Pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), Hsl(), source(K)))) == documents(state(K)))).
evidence := sampled(gen.PickCase, 2000).
```

#### AC-PXL-850.2 — The model reproduces the colour

- **Criterion:** For 100,000 random 8-bit RGB triples, `pick.rgb_of_model(pick.model_of_rgb(Hsv, r, g, b))` and the same with `Hsl` equal `(r, g, b)`, every `hue` is in `[0, 360)`, every `sat` and `third` is in `[0, 1]`, and a grey triple (`r = g = b`) has `hue = 0.0` and `sat = 0.0`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_rgb_triple_case,
        holds(pick.rgb_of_model(pick.model_of_rgb(Hsv(), r(C), g(C), b(C))) == (r(C), g(C), b(C))
              and pick.rgb_of_model(pick.model_of_rgb(Hsl(), r(C), g(C), b(C))) == (r(C), g(C), b(C))
              and hue(pick.model_of_rgb(Hsv(), r(C), g(C), b(C))) >= 0.0 and hue(pick.model_of_rgb(Hsv(), r(C), g(C), b(C))) < 360.0
              and hue(pick.model_of_rgb(Hsl(), r(C), g(C), b(C))) >= 0.0 and hue(pick.model_of_rgb(Hsl(), r(C), g(C), b(C))) < 360.0
              and sat(pick.model_of_rgb(Hsv(), r(C), g(C), b(C))) >= 0.0 and sat(pick.model_of_rgb(Hsv(), r(C), g(C), b(C))) =< 1.0
              and sat(pick.model_of_rgb(Hsl(), r(C), g(C), b(C))) >= 0.0 and sat(pick.model_of_rgb(Hsl(), r(C), g(C), b(C))) =< 1.0))
    & all(C, pxl_grey_triple_case,
        holds(hue(pick.model_of_rgb(Hsv(), v(C), v(C), v(C))) == 0.0 and sat(pick.model_of_rgb(Hsv(), v(C), v(C), v(C))) == 0.0
              and hue(pick.model_of_rgb(Hsl(), v(C), v(C), v(C))) == 0.0 and sat(pick.model_of_rgb(Hsl(), v(C), v(C), v(C))) == 0.0)).
evidence := [sampled(gen.RgbTriple, 100000), sampled(gen.GreyTriple, 256)].
```

#### AC-PXL-850.3 — Model bookkeeping of the colour commands

- **Criterion:** After `cmd:color.pick` with `Hsv` into a slot, that slot's model has mode `Hsv`; after any of `cmd:color.set_foreground`, `cmd:color.set_background` or `cmd:color.reset` on the same slot the slot's model is `ColourModel { Rgb, 0.0, 0.0, 0.0 }`; `cmd:color.swap` exchanges the two models together with the two pixel values. Checked for 500 generated sequences, zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_pick_sequence_case,
        holds(mode(foreground_model(colour.state(cmd.after(state(S), Pick(sprite(S), frame(S), layer(S), x(S), y(S), Foreground(), Hsv(), source(S)))))) == Hsv())
        & holds(foreground_model(colour.state(cmd.after(cmd.after(state(S), Pick(sprite(S), frame(S), layer(S), x(S), y(S), Foreground(), Hsv(), source(S))), SetForeground(next_colour(S), None()))))
                == ColourModel(Rgb(), 0.0, 0.0, 0.0))
        & holds(foreground_model(colour.state(cmd.after(cmd.after(state(S), Pick(sprite(S), frame(S), layer(S), x(S), y(S), Foreground(), Hsl(), source(S))), Swap())))
                == background_model(colour.state(cmd.after(state(S), Pick(sprite(S), frame(S), layer(S), x(S), y(S), Foreground(), Hsl(), source(S))))))).
evidence := sampled(gen.PickSequence, 500).
```

### REQ-PXL-851 — Eyedropper sample source

- **Statement:** The Eyedropper samples the composite (All Layers), the raw cel of the active layer (Current Layer) or the raw cel of the first reference layer (First Reference Layer, and the composite when there is none), by the rules of §4.
- **Priority:** must

#### AC-PXL-851.1 — All Layers is the composite

- **Criterion:** For 1,000 generated sprites with random layers, blend modes, opacities and visibility, `cmd:color.pick` with `AllLayers` assigns the value of `qry:color.sample` with `VisibleComposite` at the same cell. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_pick_case,
        holds(pick.pixel_of_sprite(sprite_of(state(K), document(K), sprite(K)), frame(K), layer(K), x(K), y(K), AllLayers())
              == qry:color.sample(sprite(K), frame(K), VisibleComposite(), None(), x(K), y(K), state(K)))).
evidence := sampled(gen.PickCase, 1000).
```

#### AC-PXL-851.2 — Current Layer is the raw cel pixel

- **Criterion:** For 1,000 generated sprites, a random layer and cell, `CurrentLayer` assigns the raw pixel of that layer's cel at the cell (the transparent value where there is no cel or the cell is outside it), whatever the layer's visibility, opacity, blend mode and cel opacity, and equals the value of `qry:color.sample` with `Layer` and the same layer. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_pick_case,
        holds(pick.pixel_of_sprite(sprite_of(state(K), document(K), sprite(K)), frame(K), layer(K), x(K), y(K), CurrentLayer())
              == pick.cel_pixel(sprite_of(state(K), document(K), sprite(K)), frame(K), option.value(layer(K)), x(K), y(K))
              and pick.pixel_of_sprite(sprite_of(state(K), document(K), sprite(K)), frame(K), layer(K), x(K), y(K), CurrentLayer())
                  == qry:color.sample(sprite(K), frame(K), Layer(), layer(K), x(K), y(K), state(K)))).
evidence := sampled(gen.PickCase, 1000).
```

#### AC-PXL-851.3 — First Reference Layer

- **Criterion:** For 1,000 generated sprites with zero to three reference layers placed at random in the layer tree, `FirstReferenceLayer` assigns the raw pixel of the lowest reference layer in the bottom-to-top depth-first order when there is one, and the value of the `AllLayers` pick when there is none. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_pick_reference_case,
        holds(pick.pixel_of_sprite(sprite_of(state(K), document(K), sprite(K)), frame(K), None(), x(K), y(K), FirstReferenceLayer())
              == ( array.len(pick.reference_layers(sprite_of(state(K), document(K), sprite(K)))) == 0
                   -> pick.pixel_of_sprite(sprite_of(state(K), document(K), sprite(K)), frame(K), None(), x(K), y(K), AllLayers())
                   ; pick.cel_pixel(sprite_of(state(K), document(K), sprite(K)), frame(K), array.at(pick.reference_layers(sprite_of(state(K), document(K), sprite(K))), 0), x(K), y(K)) ))).
evidence := sampled(gen.PickReferenceCase, 1000).
```

#### AC-PXL-851.4 — Refusals change nothing

- **Criterion:** `cmd:color.pick` returns `err:draw.target_not_found` for an absent sprite or frame, and for `CurrentLayer` with an absent or unknown layer, and `err:color.sample_out_of_bounds` for a cell outside the canvas, in that order of precedence, for 1,000 generated payloads, and the state is unchanged after every refusal. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_pick_refusal_case,
        holds(cmd:color.pick(sprite(K), frame(K), layer(K), x(K), y(K), slot(K), mode(K), source(K), state(K)) == Err(expected_code(K)))
        & holds(state_after_refusal(K) == state(K))).
evidence := sampled(gen.PickRefusalCase, 1000).
```

#### AC-PXL-851.5 — The Eyedropper tool uses its settings

- **Criterion:** In the application, with the Eyedropper options set to each of the 3 pick modes and each of the 3 sample choices (9 combinations), a left press on a known cell of a fixture sprite with a reference layer sends `cmd:color.pick` with that `mode`, that `source`, slot `Foreground` and the cell, and a right press the same with slot `Background`; holding Alt on another tool and pressing does the same with the Eyedropper's settings, and releasing Alt restores the first tool.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with a reference layer, a hidden layer and a blended layer"), eyedropper_options(each(pick_mode), each(pick_source)), tool("pencil")].
do := [select_options(pick_mode, pick_source), press("viewport", cell, "primary"), press("viewport", cell, "secondary"), hold("Alt"), press("viewport", cell, "primary"), release("Alt")].
expect := [command_sent("cmd:color.pick", slot == "Foreground", mode == pick_mode, source == pick_source), command_sent("cmd:color.pick", slot == "Background"), active_tool_after_release == "pencil"].
```

### REQ-PXL-852 — Move tool Auto Select Layer

- **Statement:** With Auto Select Layer on (the Ctrl switch always, or `move_auto_select` on the Move tool), a press picks the topmost visible image layer with a non-transparent pixel at the cell, and the drag moves that layer's cel.
- **Priority:** must

#### AC-PXL-852.1 — The pick rule

- **Criterion:** For 1,000 generated sprites with random layer order, z-indices, visibility, groups, reference layers and cel positions, and random cells, `move.pick_layer` returns the topmost layer of the compositing order that is a visible image layer without the reference flag and whose cel pixel at the cell is not transparent, and `None` when there is none. Zero differences against an independent scan of the compositing order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_move_pick_case,
        holds(move.pick_layer(sprite(K), frame(K), x(K), y(K)) == move.reference_pick(sprite(K), frame(K), x(K), y(K)))).
evidence := sampled(gen.MovePickCase, 1000).
```

#### AC-PXL-852.2 — Auto Select in the tool

- **Criterion:** In the application, with a sprite of three overlapping layers, a Ctrl press on a pixel of the lowest layer that the upper layers leave uncovered, then a drag, moves only the cel of the lowest layer, makes it the active layer, and sends one `cmd:cel.translate`; the same press and drag with the Move tool selected by `V` and `move_auto_select` off moves the active layer's cel; a Ctrl press on a cell where every layer is transparent sends no command. With `move_auto_select` on and the tool selected by `V`, the first behaviour holds.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with three overlapping layers; lowest layer exposed at cell A; every layer transparent at cell E"), tool("move")].
do := [hold("Mod"), press("viewport", "A", "primary"), drag("viewport", "A", "B"), release("viewport"), release("Mod"), select_tool("move"), press("viewport", "A", "primary"), drag("viewport", "A", "B"), release("viewport"), set_option("move_auto_select", true), press("viewport", "A", "primary"), drag("viewport", "A", "B"), release("viewport"), hold("Mod"), press("viewport", "E", "primary"), release("viewport"), release("Mod")].
expect := [commands_sent("cmd:cel.translate") == 3, first_command_cels == ["lowest"], second_command_cels == ["active"], third_command_cels == ["lowest"], active_layer_after_first == "lowest", no_command_for_press_at("E")].
```

### REQ-PXL-853 — Move tool drag of several selected cels

- **Statement:** `cmd:cel.translate` moves every named cel by the same offset in one undo step and refuses the whole command when any cel is locked, on the Background layer, missing or would leave the position range.
- **Priority:** must

#### AC-PXL-853.1 — One offset, one entry

- **Criterion:** For 1,000 generated sprites and random sets of 1 to 12 cels (including linked cels) and offsets, `cmd:cel.translate` changes the position of each named cel by exactly `(dx, dy)`, changes no other cel and no other property of any cel, and appends exactly one history entry; one undo restores the sprite equal by `PartialEq`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_cel_translate_case,
        holds(array.all(cel_ids(command(K)),
                C => position(cel_after(K, C)) == cel.translate_position(position(cel_before(K, C)), dx(command(K)), dy(command(K)))
                     and cel.without_position(cel_after(K, C)) == cel.without_position(cel_before(K, C))))
        & holds(array.all(other_cel_ids(K), C => cel_after(K, C) == cel_before(K, C)))
        & holds(history_length_after(K) - history_length_before(K) == 1)
        & holds(sprite_after_undo(K) == sprite_before(K))).
evidence := sampled(gen.CelTranslateCase, 1000).
```

#### AC-PXL-853.2 — Every refusal is atomic

- **Criterion:** For 1,000 generated payloads, `cmd:cel.translate` returns `err:cel.translate_count` for zero, more than 10,000 or repeated ids, `err:cel.not_found` when any id is absent, `err:layer.locked` when any cel's layer is locked, `err:cel.background_immovable` when any cel is on the Background layer, and `err:cel.invalid_position` when any new position leaves the range of `limit.cel_position_abs_max`, in that order of precedence, and the sprite is equal to the one before. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_cel_translate_refusal_case,
        holds(cmd:cel.translate(document(K), sprite(K), cels(K), dx(K), dy(K), state(K)) == Err(expected_code(K)))
        & holds(state_after_refusal(K) == state(K))).
evidence := sampled(gen.CelTranslateRefusalCase, 1000).
```

#### AC-PXL-853.3 — The drag of a cel selection

- **Criterion:** In the application, with three cels selected in the timeline, a Move drag that starts on a pixel of one of them sends one `cmd:cel.translate` naming all three cels with the drag offset; with Shift held during the drag the offset has `dx = 0` or `dy = 0` (the larger component stays); a drag that starts on a cel outside the selection moves that cel alone; a drag with offset `(0, 0)` sends no command; and one undo restores the three positions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with four image layers, one frame, three cels selected in the timeline"), tool("move")].
do := [press("viewport", "inside_selected_cel", "primary"), drag("viewport", "inside_selected_cel", "offset(5, 2)"), release("viewport"), key("Mod+Z"), hold("Shift"), press("viewport", "inside_selected_cel", "primary"), drag("viewport", "inside_selected_cel", "offset(5, 2)"), release("viewport"), release("Shift"), press("viewport", "inside_unselected_cel", "primary"), drag("viewport", "inside_unselected_cel", "offset(1, 1)"), release("viewport"), press("viewport", "inside_selected_cel", "primary"), release("viewport")].
expect := [first_command_cels == 3, first_command_offset == (5, 2), undo_restores_three_positions, second_command_offset == (5, 0), third_command_cels == 1, commands_sent_for_zero_offset == 0].
```

### REQ-PXL-854 — Paint bucket: 4 or 8 pixel connectivity and Stop at grid

- **Statement:** A contiguous fill reaches the neighbours of §6.1 by `fill_connectivity`, never crosses a grid line while Stop at grid is in effect, and with `Four` and no stop reproduces the scanline region.
- **Priority:** must

#### AC-PXL-854.1 — Regions equal the reference floods

- **Criterion:** For 2,000 random images (up to 64 x 64, every colour mode), random seeds, tolerances, masks, connectivities and grids, `fill.region_general` equals the component of matching cells found by an independent flood fill with the neighbour set of the connectivity and the grid rule, and for `Four` without stop at grid it equals `fill.scan_region`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_fill_general_case,
        holds(array.sort(fill.region_general(sprite(I), target(I), settings(I), x(I), y(I)))
              == array.sort(pxl.flood_reference_general(sprite(I), target(I), settings(I), x(I), y(I))))
        & (holds(fill.scan_applies(sprite(I), settings(I)))
           => holds(array.sort(fill.region_general(sprite(I), target(I), settings(I), x(I), y(I)))
                    == array.sort(fill.region_scan(sprite(I), target(I), settings(I), x(I), y(I)))))).
evidence := sampled(gen.FillGeneralCase, 2000).
```

#### AC-PXL-854.2 — Eight contains Four

- **Criterion:** For the same generated cases with `fill_stop_at_grid` off, the region with `Eight` contains the region with `Four`, and the two are equal when no two matching cells touch only diagonally. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_fill_general_case,
        holds(array.all(fill.region_general(sprite(I), target(I), with_connectivity(settings(I), Four(), false), x(I), y(I)),
                        C => array.any(fill.region_general(sprite(I), target(I), with_connectivity(settings(I), Eight(), false), x(I), y(I)), D => D == C)))).
evidence := sampled(gen.FillGeneralCase, 2000).
```

#### AC-PXL-854.3 — Stop at grid confines the fill to one grid cell

- **Criterion:** For 1,000 random images, grids (origin anywhere, cells 1 to 32 by 1 to 32, visible and hidden) and seeds, with `fill_contiguous` on and `fill_stop_at_grid` on, every cell of the region lies in the grid cell of the seed when the grid is visible, the region equals the region with the stop off when the grid is hidden, and with `fill_contiguous` off the setting has no effect. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_fill_grid_case,
        holds(array.all(fill.region_general(sprite(I), target(I), settings(I), x(I), y(I)),
                        C => ( fill.stop_in_effect(sprite(I), settings(I))
                               -> fill.grid_cell_of(grid(sprite(I)), C) == fill.grid_cell_of(grid(sprite(I)), (x(I), y(I)))
                               ; true )))
        & (holds(\+ fill.stop_in_effect(sprite(I), settings(I)))
           => holds(array.sort(fill.region_general(sprite(I), target(I), settings(I), x(I), y(I)))
                    == array.sort(fill.region_general(sprite(I), target(I), with_stop_at_grid(settings(I), false), x(I), y(I)))))).
evidence := sampled(gen.FillGridCase, 1000).
```

### REQ-PXL-855 — Paint bucket: refer to the active layer or to the visible layers

- **Statement:** With `fill_sample = VisibleComposite` the cells match by the flattened visible layers at the target frame and the written values come from the target layer; with `Layer` they match by the target layer's cel.
- **Priority:** must

#### AC-PXL-855.1 — Visible composite matching

- **Criterion:** For 1,000 generated sprites with 2 to 5 layers (random visibility, opacity and blend modes), a random target layer, seeds, tolerances and both contiguity modes, `fill.cells` with `VisibleComposite` equals the cells of the independent flood over `image.ras_flatten_frame(sprite, frame, true)`, and the pixels written to the target layer equal the ink application of the foreground colour on those cells of the target cel only; no other layer changes. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_fill_visible_case,
        holds(array.sort(fill.cells(state(I), input(I)))
              == array.sort(pxl.flood_reference_composite(sprite(I), target(I), settings(I), x(I), y(I))))
        & holds(array.all(other_layers(I), L => layer_cels_after(I, L) == layer_cels_before(I, L)))).
evidence := sampled(gen.FillVisibleCase, 1000).
```

#### AC-PXL-855.2 — Hidden layers do not take part

- **Criterion:** For 500 generated sprites in which one layer other than the target is hidden, the region with `VisibleComposite` equals the region of the same sprite with that layer deleted, and for a sprite whose only visible layer is the target layer it equals the region with `Layer`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, pxl_fill_hidden_case,
        holds(array.sort(fill.cells(state(I), input(I))) == array.sort(fill.cells(state_without_hidden(I), input_without_hidden(I))))
        & holds(array.sort(fill.cells(state_single_visible(I), input_visible(I))) == array.sort(fill.cells(state_single_visible(I), input_layer(I))))).
evidence := sampled(gen.FillHiddenCase, 500).
```

### REQ-PXL-856 — Gradient dithering: None, Bayer 2x2, 4x4, 8x8

- **Statement:** With `NoDither` the gradient is the interpolation of `fill-gradient-effects.md` §3.3; with a Bayer choice each cell takes `end_colour` when `level > T` and `start_colour` otherwise, by §7.
- **Priority:** must

#### AC-PXL-856.1 — NoDither is unchanged

- **Criterion:** For 1,000 random gradients (every kind, mode and ink but Shading) with `gradient_dither = NoDither`, the written colour of every cell equals `gradient.rounded_colour` of its parameter, as before this file. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_gradient_dither_case,
        holds(gradient.cell_colour(NoDither(), kind(G), start(G), end(G), start_colour(G), end_colour(G), colour_mode(sprite(G)), cell_i(G), cell_j(G))
              == gradient.rounded_colour(colour_mode(sprite(G)), start_colour(G), end_colour(G), gradient.parameter(kind(G), start(G), end(G), cell_i(G), cell_j(G))))).
evidence := sampled(gen.GradientDitherCase, 1000).
```

#### AC-PXL-856.2 — The two-colour rule

- **Criterion:** For 1,000 random gradients and each of the three Bayer choices, every written cell is `start_colour` or `end_colour`, equals `end_colour` exactly when `round_half_even(t * 255) > T` with `T = ((2 * M + 1) * 128) div (n * n)` of the cell's matrix entry, and a cell with `t = 0.0` is `start_colour` and a cell with `t = 1.0` is `end_colour` at every position. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_gradient_dither_case,
        holds(array.any([start_colour(G), end_colour(G)], V => V == gradient.cell_colour(dither(G), kind(G), start(G), end(G), start_colour(G), end_colour(G), colour_mode(sprite(G)), cell_i(G), cell_j(G)))
              and ( gradient.cell_colour(dither(G), kind(G), start(G), end(G), start_colour(G), end_colour(G), colour_mode(sprite(G)), cell_i(G), cell_j(G)) == end_colour(G) )
                  == ( gradient.level(gradient.parameter(kind(G), start(G), end(G), cell_i(G), cell_j(G)))
                       > gradient.dither_threshold(option.value(gradient.bayer_size(dither(G))), cell_i(G), cell_j(G)) )))
    & all(P, pxl_bayer_position_case,
        holds(gradient.dither_pick(size(P), x(P), y(P), 0.0) == false and gradient.dither_pick(size(P), x(P), y(P), 1.0) == true)).
evidence := [sampled(gen.GradientBayerCase, 1000), sampled(gen.BayerPosition, 1000)].
```

#### AC-PXL-856.3 — Monotone, and the Indexed sprite stays in the palette

- **Criterion:** For 1,000 random positions and parameters `t1 <= t2`, a cell that takes `end_colour` at `t1` takes it at `t2`; for 500 Indexed sprites a dithered gradient writes only the two endpoint indices. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_bayer_monotone_case,
        holds(( gradient.dither_pick(size(P), x(P), y(P), t1(P)) -> gradient.dither_pick(size(P), x(P), y(P), t2(P)) ; true )))
    & all(G, pxl_gradient_indexed_case,
        holds(array.all(gradient.cells(state(G), input(G)),
                        C => array.any([start_colour(G), end_colour(G)], V => V == gradient.written_colour(state(G), input(G), fst(C), snd(C)))))).
evidence := [sampled(gen.BayerMonotone, 1000), sampled(gen.GradientIndexedCase, 500)].
```

### REQ-PXL-857 — The new tool settings: storage, defaults and validation

- **Statement:** Every `ToolId` has the six new fields of §2 with the defaults of the table; `cmd:tool.set_settings` stores any value of them and `qry:tool.list` returns it.
- **Priority:** must

#### AC-PXL-857.1 — Defaults and round trip

- **Criterion:** In a new session `qry:tool.list` returns for each of the 24 `ToolId` entries the defaults of §2; for 1,000 generated values of the six fields, `cmd:tool.set_settings` succeeds, `qry:tool.list` returns the stored value, and the other 23 entries are unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_tool_option_case,
        holds(array.all(map.values(tool_settings.initial), T => pxl.new_option_defaults(T)))
        & holds(cmd:tool.set_settings(project(S), settings(S), state(S)) == Ok(tool.stored_result(state(S), settings(S))))
        & holds(array.all(other_tools(S), T => tool.settings_of(after(S), T) == tool.settings_of(state(S), T)))).
evidence := sampled(gen.ToolOptionCase, 1000).
```

## 10. Tests

### TEST-PXL-850 — Verification of the pick mode and the colour model

- **Verifies:** AC-PXL-850.1, AC-PXL-850.2, AC-PXL-850.3
- **Method:** property test against a reference RGB to HSV and HSL conversion written from `color-image/adjustments.md` §5, with the 24-bit colour space covered by a stride and the 256 greys exhaustively.

### TEST-PXL-851 — Verification of the sample sources

- **Verifies:** AC-PXL-851.1, AC-PXL-851.2, AC-PXL-851.3, AC-PXL-851.4, AC-PXL-851.5
- **Method:** property tests against `qry:color.sample` and a direct cel read, a refusal table test with state equality, and a UI test of the Eyedropper options bar over the nine combinations.

### TEST-PXL-852 — Verification of Auto Select Layer and the cel drag

- **Verifies:** AC-PXL-852.1, AC-PXL-852.2, AC-PXL-853.1, AC-PXL-853.2, AC-PXL-853.3
- **Method:** property test of the pick against an independent scan of the compositing order, a table test of the refusals, and UI tests of the Move gestures.

### TEST-PXL-853 — Verification of connectivity and stop at grid

- **Verifies:** AC-PXL-854.1, AC-PXL-854.2, AC-PXL-854.3
- **Method:** property tests against an independent breadth-first flood with the neighbour set and the grid rule written separately from `fill.region_general`.

### TEST-PXL-854 — Verification of the visible-layer fill

- **Verifies:** AC-PXL-855.1, AC-PXL-855.2
- **Method:** property tests against a flood over the RAS flatten of the visible layers.

### TEST-PXL-855 — Verification of gradient dithering and the new settings

- **Verifies:** AC-PXL-856.1, AC-PXL-856.2, AC-PXL-856.3, AC-PXL-857.1
- **Method:** property tests of the threshold rule against RAS `dither_select` (`raster/dithering.md` §8.6) evaluated directly, and a round trip test of the settings.

## 11. Changes to other tables, and errors

The lock table of `structure/layers.md` §4.1 gains the row `cmd:cel.translate` (it refuses a locked layer, `err:layer.locked`, as `cmd:cel.set_properties` does). `ToolSettings`, `ColorState` and the defaults of `colour.md`, the `SampleSource` users of `fill-gradient-effects.md` §1.2, and the modifier meanings of `tools/navigation-picking.md` §2, §5.2 and §7 are changed in the same commit as this file.

| Code | Meaning | Returned by |
|---|---|---|
| `err:cel.translate_count` | The list of cels is empty, longer than `limit.cel_translate_max`, or names a cel twice. | `cmd:cel.translate` |
| `err:cel.background_immovable` | A named cel is on the Background layer, which cannot be moved. | `cmd:cel.translate` |

## Generated cases of the criteria

### type:PxlPickCase

- **Owner:** PXL

```rust
/// A pick on a generated sprite (AC-PXL-850.1, AC-PXL-851.1, AC-PXL-851.2).
pub struct PxlPickCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub layer: Option<Id<Layer>>,
    pub x: i32,
    pub y: i32,
    pub slot: ColourSlot,
    pub source: PickSource,
}
```

### type:PxlFillGeneralCase

- **Owner:** PXL

```rust
/// A paint bucket fill with every connectivity and grid choice (AC-PXL-854.1, AC-PXL-854.2).
pub struct PxlFillGeneralCase {
    pub state: AppState,
    pub sprite: Sprite,
    pub target: DrawTarget,
    pub settings: ToolSettings,
    pub x: i32,
    pub y: i32,
}
```

### type:PxlGradientDitherCase

- **Owner:** PXL

```rust
/// A gradient with a dither choice and one cell (AC-PXL-856.1, AC-PXL-856.2).
pub struct PxlGradientDitherCase {
    pub sprite: Sprite,
    pub kind: GradientKind,
    pub dither: GradientDither,
    pub start: Vec2,
    pub end: Vec2,
    pub start_colour: PixelValue,
    pub end_colour: PixelValue,
    pub cell_i: i32,
    pub cell_j: i32,
}
```
