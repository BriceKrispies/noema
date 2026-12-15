# pixel editor parity (PXL): index

Owner: PXL. This directory specifies pixel editor feature parity for Eidovra. It is split into four parts
(this file, `baseline.md`, and the parts below). The area code is PXL; identifiers of this part (A) use
the numbers 001 to 199 for requirements, acceptance criteria, invariants and tests alike (rulings-r1 R6.3). Part B uses
200 to 399, part C 400 to 599 and part D 600 to 799 of the same area code. The partition is recorded in `_interfaces.md`.

## Parts

| Part | Scope | Where |
|---|---|---|
| A: tools | Drawing and painting tools, brushes, inks, dynamics, symmetry, colour and tool state | this part: `tools/`, `brushes.md`, `colour.md`, `classic/part-a.md` |
| B: selection, transform, colour and image operations | Selection and magic wand, masks, clipboard, transform, RotSprite, colour replacement, palette editing, indexed operations | part B files (other specialist) |
| C: sprite structure | Sprite, layers and groups, frames, cels, linked cels, tags, timeline, onion skin, tilemaps, slices, grid and guides | part C files (other specialist) |
| D: files, CLI and session | File formats, CLI, keyboard shortcut configuration, preferences, documents, undo storage, multiple documents | part D files (other specialist) |

The baseline, the stroke model and the parity matrix are shared by all parts. Part A owns `baseline.md`.

## Files of part A

| File | Content |
|---|---|
| `baseline.md` | Version, sources, scope, method, re-audit, licence |
| `tools/stroke-model.md` | The stroke command, its payload and pipeline |
| `tools/ink-modes.md` | The five inks, their formulas and the Shading ramp |
| `tools/pencil-eraser-spray.md` | Pencil, Eraser, Spray and pixel-perfect |
| `tools/shapes.md` | Line, Curve, Rectangle, Ellipse, Contour, Polygon, filled shapes, filled Contour and Polygon, corner radius |
| `tools/text-tool.md` | Text tool, Insert Text, fonts, edit session (ADR-1184) |
| `tools/fill-gradient-effects.md` | Paint bucket, gradient, blur and jumble |
| `tools/symmetry-dynamics.md` | Symmetry axes and copies; pressure and velocity dynamics |
| `tools/navigation-picking.md` | Eyedropper, Hand, Zoom, Move, pointer and stylus, modifiers, tool keys |
| `tools/errors.md` | Error codes of this part |
| `brushes.md` | Brush shapes, custom brushes, pattern alignment, the brush library |
| `colour.md` | Foreground and background colour, colour sampling, tool settings |
| `classic/part-a.md` | Parity matrix for part A |
| `_interfaces.md` | Consumes, provides and contract issues |

## Parity-matrix format

Every row of `classic/part-a.md` is one pixel editor feature with these columns: Feature, pixel editor source (an id of
`baseline.md` §2, or `silent`), REQ (the Eidovra requirement ids), cmd or qry (the command or query ids, or `none`
with its reason in the Status cell), and Status. Status is `specified`, or `deliberate-difference` followed by the
ADR that records the difference, and nothing else. A row whose pixel editor source is `silent` has its decision in the
cited file, with its rationale, and is `specified` unless Eidovra departs from a documented behaviour.

## Template coverage

The twenty sections of the subsystem template (`spec/README.md`) are covered as follows. The file named in each
item holds the detail. Sections that apply to the whole subsystem are answered here.

1. **Purpose.** Make every part-A tool, brush, ink and colour behaviour of pixel editor v1.3.18 reproducible in Eidovra
   by one command set, with the pixel editor behaviour as the baseline (`baseline.md`).
2. **Scope.** The tools and interactions of the table in `classic/part-a.md` §2. Out of scope: selection, layers,
   cels, files and preferences (parts B to D), and the viewport's own zoom levels (UI). The stabiliser is specified in `classic-gaps/stabilizer.md` (ADR-1260); it runs in the UI boundary that builds the stroke samples.
3. **Responsibilities.** Define the drawing command set (`draw.*`), the brush library (`brush.*`), the tool
   settings and colour state (`tool.*`, `color.*`), the ink and dynamics formulas, and the stroke pipeline.
4. **Explicit non-responsibilities.** Pixel compositing of layers (RAS, `raster/compositing.md`); colour conversion
   (RAS); selection masks and transforms (part B); cel creation and layer locking (part C); the device handling and
   the viewport (PLAT and UI); scripting, which is a binding over the commands (ADR-1237, `classic-gaps/scripting.md`).
5. **Dependencies.** contracts.md §4 (transition), §10 (numerics), §11 (colour), §12 (seeds), §14 (jobs, not used
   by part A's synchronous commands); RAS (`PixelValue`, `Rgba8`, `Gray8`, `PaletteIndex`, `RasterRect`,
   `PixelBuffer`, the colour conversion and compositing); GEO (`Vec2`); DATA (ids, `prj`, `spr`, `brs` prefixes);
   PER (the history entry); ARCH (session state); PLAT and UI (pointer events, shortcut bindings).
6. **Data structures.** `ToolId`, `ToolState`, `ToolSettings`, `StrokeInput`, `StrokeSample`, `PointerButton`,
   `DrawTarget`, `CelTarget`, `DrawReceipt`, `PixelChange`, `DrawPreview`, `InkMode`, `InkParams`, `ShadeStep`, `FillInput`,
   `GradientInput`, `GradientKind`, `ShapeConstraint`, `SymmetrySettings`, `DynamicsSettings`, `Dynamic`, `DynSource`,
   `BrushChoice`, `BrushSource`, `BuiltInBrush`, `BuiltInShape`, `BrushArea`, `BrushSummary`, `Brush`, `BrushBody`,
   `Silhouette`, `BrushImage`, `PatternAlignment`, `BrushKindRequest`, `ColorState`, `SampleSource`. Each is defined with
   a Rust block in the file named in its section. Rectangles and masks are RAS's `RasterRect` and `RasterMask`; colour
   values are RAS's `PixelValue`. Device samples are PLAT's `PointerSample` and `PointerKind` (rulings-r1 R5.5); PXL
   defines no input type. `Pattern` is ART's type and is not defined here (rulings-r1 R6.6).
7. **Public interfaces.** The commands `cmd:draw.stroke`, `cmd:draw.fill`, `cmd:draw.gradient`,
   `cmd:brush.create_custom`, `cmd:brush.recolour`, `cmd:brush.delete`, `cmd:brush.set_active`,
   `cmd:color.set_foreground`, `cmd:color.set_background`, `cmd:color.swap`, `cmd:color.reset`, `cmd:tool.select`,
   `cmd:tool.restore`, `cmd:tool.set_settings`, `cmd:tool.set_symmetry`, and the queries `qry:draw.preview`,
   `qry:brush.list`, `qry:brush.get`, `qry:color.sample`, `qry:tool.list`, `qry:tool.state`. Each is generated into
   MCP tools and the CLI (ADR-0010).
8. **Functional transformations.** The stroke pipeline (`stroke-model.md` §4), the fill and gradient (`fill-gradient-effects.md`),
   the ink application (`ink-modes.md` §2), the mapping of dynamics and symmetry (`symmetry-dynamics.md`).
9. **Algorithms.** line cells by RAS `line_pixels` (`raster/raster-algorithms.md` §8.1; S13 is the background) in the canonical direction of `tools/stroke-model.md` §4 step 6; Bézier sampling of `shapes.md` §3.2 (a construction of this specification; S12 is cited for the curve family only); the circle, square and line
   masks (`brushes.md` §3); spray dots (`pencil-eraser-spray.md` §4); pixel-perfect L-corner removal
   (RAS `pixel_perfect`, called by `pencil-eraser-spray.md` §2.2); flood fill, gradient and blur and jumble formulas (`fill-gradient-effects.md`).
10. **State transitions.** Stroke and fill are atomic: one command, one history entry, no partial state
    (REQ-PXL-004, REQ-PXL-049). Session commands change only session state. The active tool changes only by
    `cmd:tool.select` and `cmd:tool.restore`, and a temporary switch is decided at the press (REQ-PXL-032). Synchronous
    drawing commands and their budgets are decided in ADR-0471 (contracts.md §14 does not apply to them).
11. **Mathematical semantics.** Exact integer ink formulas with round-half-even (`ink-modes.md` §1, §2); f64 geometry
    with libm trigonometry (contracts.md §10.3); symmetry as exact f64 mirroring with doubled axis storage
    (`symmetry-dynamics.md` §2.3).
12. **Invariants.** INV-PXL-001 to INV-PXL-010, defined in the files named by their section headings.
13. **Error behaviour.** Codes in `tools/errors.md`. Errors are values and leave the state unchanged.
14. **Edge cases.** Listed per file: strokes outside the canvas (`stroke-model.md` §8), degenerate shapes
    (`shapes.md` §3.4), Shading on a missing ramp value (`ink-modes.md` §4), zero-length shading ramps.
15. **Resource constraints.** Stroke points 65,536 per committed stroke (1,000 per `qry:draw.preview`; `tools/stroke-model.md` §6, err:draw.too_many_points; a body of 200,000 points is refused earlier by the 4,194,304-byte limit, err:draw.payload_too_large), polygon vertices 10,000, the serialised command body 4,194,304 bytes (one command envelope, rulings-r1 R2.11), brush diameter 256, brush bodies 65,536
    cells, library 1,000 brushes, stamp work 50,000,000 cells, samples 20,000,000, spray dots 20,000,000, fill cells
    16,777,216 (`stroke-model.md` §6, `fill-gradient-effects.md` §1.5).
16. **Platform considerations.** The commands are platform-independent and bit-identical (REQ-PXL-047, REQ-PXL-048).
    Stylus and touch differences are handled in `navigation-picking.md` §4 at the boundary.
    **Emission (ADR-0015).** Part A's command bodies are Noema definitions emitted as Rust. The Rust-level types and
    payloads of this part describe the shape of the emitted code. Its conformance tests (AC-PXL-047.1, AC-PXL-007.2)
    agree the emitted core with Noema's reference machine on native and wasm32; no Rust-level lint is the primary
    evidence for purity, which Noema's kernel guarantees for the core.
    **Numerics (ADR-0016).** PXL draws into cel pixels, which are integers (RAS). The only floating-point steps are
    the sampling of stroke samples and gradient parameters before the integer cell and palette steps (§4 steps 3 and 6
    of `stroke-model.md`; `fill-gradient-effects.md` §3). Their outputs are integer cells and palette indices, so the
    viewport's display of them is an exact copy of canonical pixels, and part A adds no GPU float path.
    **Transitions (ADR-1063, ADR-0471).** Drawing commands are synchronous transitions bounded by counts (item 10 above and `stroke-model.md` §6).
17. **Security considerations.** Payloads are untrusted agent input: every numeric field is validated before use,
    and no field names a path or a process (`brushes.md` §9, `stroke-model.md` §12).
18. **Interaction behaviour.** Pointer, stylus, modifier and key rules in `navigation-picking.md`; tool options and
    colour bar behaviour in `colour.md` §6 and `brushes.md` §4.
19. **Testing requirements.** Each file lists TEST-PXL identifiers with their Verifies fields (tests 001 to 199 by the partition above).
20. **Acceptance criteria.** Each REQ in the files carries its AC blocks; the requirement index is generated into
    `traceability/requirements-index.md`.

## Document rule for this part

Every behaviour is specified in exactly one file. Shared types are defined once: colour values are RAS's
`PixelValue`, rectangles are RAS's `RasterRect`, continuous vectors are GEO's `Vec2`, and seeds are ARCH's `Seed`.
