# Classic pixel editing, part B: selection, masks, clipboard, transform, colour and image operations (index)

Owner: PXL (Part B). This index covers the twenty sections of the subsystem template (`spec/README.md`), in order, for part
B. Each section links to the file that holds its detail. Part B's files are in four directories:

| Directory | Files |
|---|---|
| `selection/` (this directory) | `index.md`, `state.md`, `commands.md`, `shapes-and-wand.md`, `modify-and-slots.md`, `clipboard.md`, `drop-and-modifiers.md`, `errors.md`, `_interfaces.md` |
| `transform/` | `transform.md`, `resampling.md` |
| `color-image/` | `adjustments.md`, `filters.md`, `convert-replace.md`, `canvas-and-size.md` |
| `parity/` | `part-b.md` (the matrix and its sources) |

Parts A, C and D are in `editor/pixel/` (`index.md`, `tools/`, `brushes.md`, `colour.md`, and the part C and D files).
Shared identifiers are not redefined here; see §5 and `_interfaces.md`.

## 1. Purpose

Make every part-B selection, mask, clipboard, transform, colour-replacement, colour-mode, adjustment, filter and image-size
operation of the reference editor reproducible in Eidovra by one command set, with the documented behaviour of the reference editor as the
baseline (`classic/part-b.md`). Where the reference editor's documentation is silent, the behaviour is decided in the owning file and
recorded as an ADR (ADR-0473 to ADR-0480, ADR-0486 and ADR-0487, and ADR-0467 to ADR-0470; the allocation is in `_interfaces.md` §4).

## 2. Scope

In scope: the `mask.*`, `clipboard.*`, `transform.*` and `image.*` namespaces (contracts §9.1); the sprite selection
(`MaskState`) and its saved slots; the clipboard; the affine and quarter-turn transforms and their resampling; the
replacement, mode conversion and quantisation of colour; the adjustments, the outline, convolution and despeckle filters;
canvas size, sprite size, crop, trim and flatten.

Out of scope: tools that draw (Part A); the sprite, layer, cel and frame model and the layer structure (Part C); files,
CLI, shortcut configuration, preferences and undo storage (Part D); palette commands and palette file formats (RAS);
blend formulas, dithering, RotSprite and the flood-fill metric (RAS).

## 3. Responsibilities

- Define the state of the selection (`state.md`) and its commands and queries (`commands.md`).
- Define every selection algorithm: shapes, wand, select by colour, modification, saved slots (`shapes-and-wand.md`,
  `modify-and-slots.md`).
- Define the clipboard, its session holding and its system clipboard interaction (`clipboard.md`).
- Define transforms, their matrix and pivot handling, flips, quarter turns, and their sampling (`transform/`).
- Define colour replacement, colour mode conversion, quantisation, the Indexed rules and the palette-acting rules
  (`color-image/convert-replace.md`).
- Define adjustments and filters (`color-image/adjustments.md`, `color-image/filters.md`) and the image-size commands
  (`color-image/canvas-and-size.md`).
- Define every error code of the four namespaces (`selection/errors.md`).

## 4. Explicit non-responsibilities

- The brush, stroke, fill and shape tools are Part A. Part B's rectangle, ellipse and lasso selections do not draw.
- The palette data structure, palette file formats, blend modes, dithering and RotSprite algorithms are RAS's.
- Cel, layer, frame and sprite structure, and the creation and removal rules of cels, are Part C's.
- Document creation for paste as new sprite, file I/O, keymaps and preferences are Part D's.
- Rendering of the selection outline and the viewport are UI's (PLAT and UI own the GPU and the pointer).
- No scripting surface of its own: the script API binds to the command set (ADR-1237, `classic-gaps/scripting.md`).

## 5. Dependencies

Listed in full in `selection/_interfaces.md` §2. The main ones: ARCH (command routing, `SessionState`, errors, dry run,
`eidovra-math`); RAS (`RasterMask`, `PixelBuffer`, the flood-fill metric, compositing, colour conversion, dithering,
palette commands, scaling and RotSprite); Part A (`CelTarget`, `SampleSource`, `DrawReceipt`); Part C (`Sprite`, `Frame`,
`Layer`, `Cel`); PER (history); PLAT (clipboard effect); GEO (`Vec2`); DATA (identifiers, serialisation); MCP (generated
tools, ADR-0010).

## 6. Data structures

| Type | File | Summary |
|---|---|---|
| `type:MaskState` | `state.md` §2 | Current selection, previous selection, saved slots |
| `type:MaskShape`, `type:MaskCombine` | `state.md` §2 | Shape of a new selection; combine mode |
| `type:SavedMaskSlot` | `state.md` §2 | Slot index 0 to 15 |
| `type:WandOptions` | `state.md` §2 | Seed, tolerance, contiguity and sample source |
| `type:OpScope` | `state.md` §2 | The cels a pixel operation writes |
| `type:MaskInfo` | `commands.md` §7 | Result of `qry:mask.get` |
| `type:ModifyKind` | `modify-and-slots.md` §2.1 | Border, Expand, Contract |
| `type:ClipboardContent`, `type:ClipboardState`, `type:ClipboardInfo` | `clipboard.md` §2 | The clipboard and its summary |
| `type:Affine2`, `type:TransformOp`, `type:ResampleMethod`, `type:FlipAxis`, `type:QuarterTurn`, `type:FlipTarget`, `type:TransformPreview` | `transform/transform.md` §2 | Transform values |
| `type:ChannelSet`, `type:HslModel`, `type:CurvePoint` | `color-image/adjustments.md` §2 | Adjustment parameters |
| `type:OutlinePlacement`, `type:OutlineShape`, `type:ConvolutionPreset` | `color-image/filters.md` §2 to §4 | Filter parameters |
| `type:ConvertTarget`, `type:QuantMethod`, `type:ConvertReceipt` | `color-image/convert-replace.md` §3 to §5 | Conversion values |
| `type:ResizeMethod` | `color-image/canvas-and-size.md` §3.1 | Nearest, Bilinear, RotSprite (ADR-1207) |
| `type:ScopeReceipt`, `type:ImageReceipt` | `selection/state.md` §2 | Receipts of scope writes and of the `image` namespace |
| `type:ClipboardReceipt` | `selection/clipboard.md` §2 | Receipt variants of the `clipboard` namespace |

Every type has its Rust block in the file named. Types of other owners are used by name (`selection/_interfaces.md`).

## 7. Public interfaces

Commands (each with Satisfies, Payload, Result, Errors, Undo, Surfaces in its file):

| Namespace | Commands | File |
|---|---|---|
| `mask` | `select_rect`, `select_ellipse`, `select_lasso`, `select_polygon`, `magic_wand`, `select_by_color`, `select_all`, `deselect`, `reselect`, `invert`, `modify`, `select_layer_content`, `move`, `save`, `load`, `delete_saved` | `commands.md` |
| `clipboard` | `copy`, `cut`, `copy_merged`, `paste`, `paste_as_new_layer`, `paste_as_new_sprite`, `layer_from_selection`, `import_system` | `clipboard.md` §6 |
| `transform` | `apply`, `move`, `flip`, `rotate_quarter` | `transform/transform.md` §5 |
| `image` | `brightness_contrast`, `hue_saturation`, `color_curve`, `invert`, `outline`, `convolution`, `despeckle`, `replace_color`, `convert_mode`, `quantize`, `canvas_size`, `sprite_size`, `crop`, `trim`, `flatten`, `clear` | `color-image/*`; `clear` in `commands.md` §5a |

Queries: `qry:mask.get`, `qry:clipboard.get`, `qry:transform.preview`. Every command and query is generated into MCP tools
and CLI forms from the registry (ADR-0010; REQ-PXL-259).

## 8. Functional transformations

Each command maps a payload and the current state to a new state or a typed error. Writing commands act on the cels of their
`OpScope`, clipped to the mask (`state.md` §3.3). Selection commands map `MaskState` to `MaskState` (`state.md` §3.1). The
transform matrix is composed in the order given by the payload (`transform/transform.md` §3). Colour and filter operations
map each pixel's channel values by a table or a formula (`color-image/adjustments.md`, `filters.md`).

## 9. Algorithms

| Algorithm | File and section |
|---|---|
| Rectangle, ellipse by exact integer centre test, polygon and lasso by even-odd centre test | `shapes-and-wand.md` §2 |
| Magic wand: 4-connected flood, global match, sample source | `shapes-and-wand.md` §4 |
| Select by colour | `shapes-and-wand.md` §5 |
| Morphology: Expand, Contract, Border with a Chebyshev square | `modify-and-slots.md` §2 |
| Matrix composition about a pivot; output box; Nearest sampling; flips and quarter turns | `transform/transform.md` §3 to §5, `transform/resampling.md` §1 |
| RotSprite (RAS) and its use for rotation | `transform/resampling.md` §3 |
| Colour replacement match | `color-image/convert-replace.md` §2 |
| Octree and Rgb5a3 quantisation | `color-image/convert-replace.md` §4 |
| Brightness and contrast table; HSL and HSV conversion; monotone cubic colour curve | `color-image/adjustments.md` §4 to §6 |
| Outline neighbourhoods and rule; convolution; median | `color-image/filters.md` §2, §4, §5 |
| Canvas, sprite size, crop, trim and flatten arithmetic | `color-image/canvas-and-size.md` §2 to §6 |

## 10. State transitions

- `MaskState`: each command in `commands.md` changes `current` and `previous` as §3.1 of `state.md` states; saved slots
  change only in `save`, `load` and `delete_saved`.
- Clipboard: copy, copy merged and import replace the content; cut replaces it and also changes the cel (one command);
  paste does not change the clipboard.
- Document: every writing command is one history entry (REQ-PXL-257). Undo restores the document value exactly; the
  clipboard is not restored (REQ-PXL-225).
- There is no floating or preview state in the core. Previews are queries (`qry:transform.preview`) and UI state.

## 11. Mathematical semantics

- Shapes and masks: exact integer tests (`shapes-and-wand.md` §2.2) and set operations (`state.md` §3.2).
- Transforms: `f64` affine maps with `+ − × ÷` and `eidovra-math` for `sin` and `cos`; sampling by floor (`transform/transform.md` §4).
- Colour: 8-bit encoded values; `f64` with round-half-even and clamping (contracts §10.7); HSL and HSV with the formulas of
  `adjustments.md` §5; monotone cubic Hermite for curves.
- Morphology and filters: integer sums and medians.
- Exactness: every integer-only operation is bit-exact; every `f64` operation is one of the correctly rounded primitives
  (contracts §10.2).

## 12. Invariants

INV-PXL-200 (mask well-formed), INV-PXL-201 (mask commands never change pixels), INV-PXL-202 (pixel operations write only
inside the mask), INV-PXL-203 (the clipboard holds no document id), INV-PXL-204 (integer transforms are exact), INV-PXL-205
(preview equals apply), INV-PXL-206 (adjustments keep channels), INV-PXL-207 (index-only results on Indexed cels). Defined in
`state.md` §5, `clipboard.md` §8, `transform/transform.md` §7, `color-image/adjustments.md` §10 and
`color-image/convert-replace.md` §9.

## 13. Error behaviour

Every error code of the four namespaces is in `selection/errors.md`. Errors are values; a failed command changes nothing
(contracts §4). Each command validates its payload before reading any cel, in the order its file states. Limits are checked
before any pixel is read (REQ-PXL-258).

Bound sprites (`contracts.md` §3.1, REQ-PXL-213, ADR-0486). Every writing command reads the layer kind and the derived flag of
each target layer (the flag is defined in `derived-layers.md` §2, and the command that creates a derived layer is `cmd:image.create_derived_layer`, `derived-layers.md` §4). The rules are these, for every writing command of Part B:

- **Scoped writes.** A `Cels` scope, or a target, that names a derived cel is refused before any pixel is read, with the
  derived-layer error of its namespace: `err:image.derived_layer` (`image.*`, including `image.clear`),
  `err:transform.derived_layer` (`transform.*`) or `err:clipboard.derived_layer` (`clipboard.cut`, `clipboard.paste`,
  `clipboard.layer_from_selection` with `cut`). `clipboard.paste_as_new_layer` is never refused for this reason, because it
  creates a plain layer; `clipboard.copy` and `clipboard.copy_merged` read derived cels and change nothing.
- **`OpScope::Sprite` on a bound sprite.** The scope skips every derived layer, leaves its cels bit-identical and counts it in
  `skipped_layers`; it writes every override and plain image layer that is paintable and unlocked (`state.md` §2).
- **Whole-sprite writes.** `image.canvas_size`, `image.sprite_size`, `image.crop`, `image.trim`, `image.flatten`,
  `image.convert_mode`, `image.quantize`, and `transform.flip` or `transform.rotate_quarter` with `FlipTarget::Sprite` move,
  resample or recolour every cel. On a sprite that has any derived layer they refuse with the derived-layer error of their
  namespace and change nothing, because skipping a derived cel would leave it misaligned with the canvas.
- **Override and plain layers** are written as ordinary image layers in their stored space. For an override layer that stored
  space is its edit space, which EDIT defines (REQ-EDIT-002, REQ-EDIT-009). Part B neither converts spaces nor creates
  entries; EDIT's anchoring and conflict rules apply to the result.
- **Regeneration.** The writes of this part change only override and plain layers, never a derived layer, so a regenerated
  derived layer does not undo them. The only destructive raster path of a bound sprite is EDIT's `bake.raster_detach`
  (REQ-EDIT-021, `editor/non-destructive/bake.md` §6); the commands here are explicit user operations and say so in their
  Surfaces.
- **Checks.** AC-PXL-213.1 and AC-PXL-213.2 (`state.md` §6) cover the image and transform commands, AC-PXL-220.4
  (`clipboard.md` §7) the clipboard commands, and AC-PXL-226.2 (`commands.md` §8) `image.clear`. The canvas change of a bound
  sprite through `cmd:sprite.resize_canvas` of part C takes the same whole-sprite rule (`_interfaces.md` Contract issue 8);
  the rule text is ADR-0486 and is cited, not restated, by each file.

## 14. Edge cases

Listed per file: empty and off-canvas selections (`state.md` §3, `shapes-and-wand.md` §7); degenerate polygons and ellipses
(`shapes-and-wand.md` §2); Indexed wand and colour (`shapes-and-wand.md` §4.2); canvas-edge behaviour of Contract and Border
(`modify-and-slots.md` §2.2); paste outside the canvas (`clipboard.md` §4.1); transform edge cases (`transform/transform.md`
§9); adjustment edge cases (`color-image/adjustments.md` §12); filter edge cases (`color-image/filters.md` §8); canvas and
flatten rules (`color-image/canvas-and-size.md`).

## 15. Resource constraints

| Constraint | Value | Where |
|---|---|---|
| Saved selection slots | 16 per sprite | `state.md` §4 |
| Lasso points | 200,000 | `state.md` §4 |
| Polygon vertices | 10,000 (3 minimum) | `state.md` §4 |
| Modify amount | 1 to 64 | `modify-and-slots.md` §2.1 |
| Clipboard rectangle (internal) | side 8192, area 16,777,216; system write only when both sides are at most 4096 | `clipboard.md` §2, §5.1, ADR-0487 |
| Imported system image | `4 · width · height` at most 3,145,728 bytes | `clipboard.md` §5.2, ADR-0487 |
| Transform operations | 64 | `transform/transform.md` §3 |
| Transform destination | side 8192, area 16,777,216 | `transform/transform.md` §4 |
| RotSprite source region of one cel | side 256, area 65,536 | `transform/resampling.md` §3.3 |
| Sprite size method | Nearest, Bilinear or RotSprite, each defined by Part B (`classic-gaps/resize-rotate.md` §2) | `color-image/canvas-and-size.md` §3.1, ADR-1207 |
| Canvas | side 65535, area 16,777,216 per frame (total authored pixels 67,108,864, `structure/sprite.md` REQ-PXL-499) | `color-image/canvas-and-size.md` §8 |
| Work per command | 16,777,216 × cels in scope | `color-image/canvas-and-size.md` §8 |
| Curve points | 2 to 16 | `color-image/adjustments.md` §2.3 |
| Despeckle window | odd, 3 to 9 | `color-image/filters.md` §5.1 |
| Quantisation colours | 1 to 256 | `color-image/convert-replace.md` §4.4 |

## 16. Platform considerations

All commands are platform-independent and bit-identical (REQ-PXL-260, ADR-0008). Floating
point is restricted to correctly rounded operations, with `eidovra-math` for sine and cosine. The system clipboard is reached
only through effects (`clipboard.md` §5); WebAssembly and native platforms differ only inside PLAT's adapters.

Authoring and emission (ADR-0015). The functional core of Part B is authored as Noema definitions and emitted as Rust. The Rust
blocks of this part (`type:` blocks and the `#[derive]` lists) describe the shape of the emitted code, not hand-written code.
Purity, totality and the absence of hidden state are the kernel's guarantees for this core, so this part states no
hand-written enforcement of them; the no-panic and no-global-state rules of contracts §2 and §16 are discharged by Noema. The
only Part B code in the trusted runtime is the mapping of `Effect::Clipboard` to the platform (`clipboard.md` §5, PLAT).

Exact pixels (ADR-0016). Part B writes only 8-bit encoded values and indices, and every `qry:transform.preview` value is the
canonical result. The viewport shows that result through REN's integer pipeline, so no Part B result has a GPU tolerance; a
preview equals the applied result exactly (REQ-PXL-236, INV-PXL-205).

## 17. Security considerations

Payloads are untrusted agent input. Every numeric field is range-checked before use (the tables of §15); every coordinate
is checked against the coordinate range before `i64` arithmetic; `OpScope` lists are bounded; the decoder rejects values
outside the `u8` or enum domains (`err:mask.invalid_tolerance`, and an unknown convolution preset name). No payload names a file or a
process. Clipboard bytes from the system are length-checked before use (`err:clipboard.invalid_rgba`). Capabilities for
these commands are SEC's (§2 of `_interfaces.md`).

## 18. Interaction behaviour

Boundary rules, not core rules: modifiers for combine modes (`state.md` §3.2), marquee and lasso gestures and the closing
rule of the polygon tool (`shapes-and-wand.md` §6), the Ctrl+click content selection (`commands.md` §4), the Move tool and
the free-transform handles with live previews (`transform/transform.md` §5), and the menu surfaces named in each command's
`Surfaces` field. Menus are named by the reference editor's documentation where it describes them; otherwise by Eidovra.

## 19. Testing requirements

Test identifiers TEST-PXL-200 to TEST-PXL-227, each with its `Verifies` and `Method`:

| Tests | File |
|---|---|
| TEST-PXL-200 to 202 | `state.md` §7 |
| TEST-PXL-203 to 207 | `commands.md` §9 |
| TEST-PXL-208, 209 | `modify-and-slots.md` §5 |
| TEST-PXL-210 to 213 | `clipboard.md` §9 |
| TEST-PXL-214 to 217 | `transform/transform.md` §8 |
| TEST-PXL-218, 219 | `color-image/adjustments.md` §11 |
| TEST-PXL-220 | `color-image/filters.md` §7 |
| TEST-PXL-221, 222 | `color-image/convert-replace.md` §9 |
| TEST-PXL-223 to 225 | `color-image/canvas-and-size.md` §9 |
| TEST-PXL-226 | `selection/commands.md` §9 |
| TEST-PXL-227 | `selection/derived-layers.md` §7 |

Golden suites of the algorithms are provided to VER (`_interfaces.md` §3).

Test method under ADR-0015: the property, exhaustive, unit and golden tests of this part are agreement tests between the
emitted Rust and Noema's reference machine, each with the expected values its criterion states (the reference definitions
named in each file). The cross-platform suite (REQ-PXL-260) still compares native and wasm32 runs of the emitted code.

## 20. Acceptance criteria

Each requirement carries its acceptance criteria in the file that defines it. Requirements: REQ-PXL-200 to REQ-PXL-213 (in
`state.md`, `commands.md`), REQ-PXL-226 (`commands.md`), REQ-PXL-220 to REQ-PXL-225 (`clipboard.md`), REQ-PXL-230 to REQ-PXL-237 (`transform/transform.md`),
REQ-PXL-240 to REQ-PXL-244 (`convert-replace.md`), REQ-PXL-245 to REQ-PXL-248 and REQ-PXL-261 (`adjustments.md`),
REQ-PXL-249 to REQ-PXL-251 (`filters.md`), REQ-PXL-262 (`derived-layers.md`), REQ-PXL-252 to REQ-PXL-260 (`canvas-and-size.md`). The generated requirement
index is `traceability/requirements-index.md`.

Document rule (part of this section): every behaviour is specified in exactly one file. Shared types are defined by their
owner and referenced by name. Each parity row in `classic/part-b.md` names its requirement and command, so the matrix is
checked by the validator.
