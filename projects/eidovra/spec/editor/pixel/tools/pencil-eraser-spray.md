# Pencil, eraser, spray and pixel-perfect mode

Owner: PXL (Part A). These three tools are stroke tools: each produces its change through
`cmd:draw.stroke` (`stroke-model.md`). Their brush and sampling rules are in `stroke-model.md` §4.
Pixel-perfect is a Pencil and Eraser option.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-005 | Pencil: freehand painting with the brush and ink |
| Requirement | REQ-PXL-006 | Eraser: alpha removal with the brush |
| Requirement | REQ-PXL-007 | Spray: seeded scatter of dots |
| Requirement | REQ-PXL-027 | Pixel-perfect mode |
| Requirement | REQ-PXL-1300 | Brush: freehand painting with a custom library brush (ADR-1552) |

## 2. Pencil and pixel-perfect mode

### 2.1 Pencil

- Input: a freehand path (`stroke-model.md` §3.2); `settings.brush`, `settings.ink`, `colour`, `button`.
- Pixel changes: for every stamp visit the ink of `ink-modes.md` §2 is applied with the source value of the
  stamp's body (`stroke-model.md` §4.1: `colour` for a built-in brush, the tint for a Silhouette, the pattern pixel
  for a Pattern). For the Shading ink, `ink-modes.md` §4 applies instead.
- Pencil has no shape constraint modifiers. A press with Shift and a last drawing point draws a straight line from the last point (with Ctrl, to the angle-snapped pointer cell), as for every freehand paint tool (`classic-gaps/action-modifiers.md` §5.1, ADR-1245); the Line tool draws a line between two pressed points (`shapes.md`).
- Pencil with `button = Secondary` uses the same rules; `colour` is the background colour
  (`navigation-picking.md` §4).
[checks: PC-C2-26, PC-C2-27, AC-PXL-005.3, AC-PXL-005.4, AC-PXL-005.5]

### 2.2 Pixel-perfect rule

Pixel-perfect is active when all of these hold, and only then (Eidovra decision, ADR-0454): [checks: PC-C2-28, AC-PXL-027.6]

1. `settings.pixel_perfect = true`;
2. `settings.brush` is a built-in Round or Square brush whose `BuiltInBrush.diameter` is 1 (the settings diameter,
   not a per-element diameter);
3. `settings.dynamics.size.source = None`, because a size dynamic can change the stamp width of individual
   elements, and the rule is defined only for a 1-pixel stamp.

Otherwise the flag is stored and has no effect. A Pencil stroke with a size dynamic therefore never uses §2.2. [checks: AC-PXL-027.7]

Input: the centre path of one symmetry copy (stroke-model §4 step 6, duplicates removed, consecutive entries
8-adjacent). Output: the path returned by RAS `pixel_perfect` (`raster/raster-algorithms.md` §8.2, AC-RAS-051.x). This
part defines no second algorithm: RAS removes an entry when it is 4-adjacent to the last kept entry and to the next entry
and those two are diagonal to each other (an L-corner), never removes the first or last entry, and keeps every other
entry in order. The centre path of PXL meets the RAS precondition by construction (§4 step 6 joins samples with
`bresenham` cells), so `raster.path_not_connected` cannot occur. The RAS limit of 2^20 path entries (`PATH_MAX_ENTRIES`) is a limit of
this command too: a centre path of more than 1,048,576 entries with pixel-perfect active returns
err:draw.work_limit_exceeded before any write (stroke-model §6), so `raster.area_limit_exceeded` cannot occur either. [checks: PC-C2-29, AC-PXL-027.8, AC-PXL-027.9, AC-PXL-027.10]

Pixel-perfect changes only which centre pixels are visited. Ink, dynamics and clipping are unchanged. [checks: AC-PXL-027.11]

### 2.3 Output properties

RAS guarantees (AC-RAS-051.x), and AC-PXL-027.1 and AC-PXL-027.2 check on PXL centre paths, that the output is the input
with some entries removed, that the first and last entries are kept, that every removed entry was an L-corner of its
neighbours as `raster-algorithms.md` §8.2 step 3 states, and that consecutive output entries are 8-connected.

## 3. Eraser

- Input: the stroke payload. `colour` and `ink` are not read. `settings.brush`, `pixel_perfect`,
  `symmetry` and `dynamics` apply as for the Pencil.
- Per visit at pixel `p` with dynamics alpha `a8`:
  - RGBA and Grayscale: `alpha' = rhe(alpha · (255 − a8), 255)`; colour unchanged; canonicalise.
  - Indexed: if the value is the transparent index, unchanged. Else if `a8 ≥ 128`, the index becomes the
    transparent index; otherwise unchanged.
- Erasing never adds colour. An erase on an already transparent pixel changes nothing.
[checks: PC-C2-30, AC-PXL-006.7, AC-PXL-006.8, AC-PXL-006.9, AC-PXL-006.10, AC-PXL-006.11, AC-PXL-006.2]

### 3.1 Eraser in the first slice (WG-6908)

- Cells: the centre path of the Pencil (`stroke-model.md` §4 step 6, the same `stroke.centre_path`), clipped by step 9 and
  written by step 10 (`draw.slice_tool`, `draw.slice_cells`).
- Pixel: with the dynamics alpha of the slice at `a8 = 255` (the slice has no dynamics), the RGBA arm above gives alpha 0 and
  canonical zero colour. The slice writes this through the Simple ink with the transparent colour as its source
  (`draw.ink_template`, `ink-modes.md` §2.1 mask-colour rule), so the Eraser and the mask colour share one rule. The Eraser
  erases to transparent. The exception is the Background layer (`structure/layers.md` §3, `flags.background`): an Eraser
  stroke on it paints the session background colour `background(colour.state(S))` (`colour.md`, `ColorState`) instead, with
  the Simple ink at `a8 = 255`, so an opaque background gets the background colour and no pixel becomes transparent. The
  layer's own stored `background_colour` is not read. The rule is `draw.eraser_src` in `stroke-model.md` §4.0, and the
  Eraser never reads the payload's `colour` in either case.
- Sprite mode: the slice is the RGBA arm only. An Eraser on a Grayscale or Indexed sprite is refused with
  `err:draw.not_supported` (`draw.eraser_mode_ok`) until the Grayscale arm above and the Indexed arm are blocks of their own.
- Opacity: the Eraser is refused when `ink_opacity` is not 255, as the other slice tools are (`stroke-model.md` §4.0), because
  the spec states the opacity rule only for the colour inks (`ink-modes.md` §2.6).
[checks: PC-C2-31, AC-PXL-006.12, AC-PXL-006.13, AC-PXL-006.14, AC-PXL-006.3]

## 4. Spray

Spray scatters dots within a disk around each centre. Its result depends only on the payload. [checks: AC-PXL-007.1]

- Parameters: `settings.spray_density` (`1..=100`, dots per tick), `settings.ink`, `colour`, the stroke `seed`,
  and the spray diameter `D` below.
- **Tick model (recorded in `classic/part-a.md`).** the pixel editor's documentation does not give the spray tick model
  (S2 lists the tool only). Eidovra's model: one tick per element of the centre path of `stroke-model.md` §4 step 6
  (so the number of ticks is the number of distinct consecutive centres of the stroke), in path order. A tick
  places `spray_density` dots. The dot count therefore depends on the centre cells, not on elapsed time or distance.
- **Spray diameter `D`** (one rule for every brush shape, not a choice per shape): for a built-in brush `D` is its
  settings diameter; for a Silhouette or Pattern body `D = max(width, height)` of the body (`brushes.md` §2). The
  size dynamic does not apply to Spray. The radius is `R = D / 2`, so a Silhouette body 5 × 3 gives `R = 2.5`.
- **Disk centre.** The centre of tick element `(cx, cy)` (integer cell) is the pixel centre `(cx + 0.5, cy + 0.5)`
  in raster coordinates (contracts.md §7.2).
- Dot counter: a counter `n` starting at 0 that increases by one per dot over the whole stroke.
- For dot `n`: `u1 = draw_unit_f64(seed, 2n)`, `u2 = draw_unit_f64(seed, 2n + 1)` (contracts.md §12).
  `r = R · sqrt(u1)`, `θ = 2π · u2`, with `sin`, `cos` from libm. The continuous dot position is
  `(cx + 0.5 + r·cos θ, cy + 0.5 + r·sin θ)`, and its pixel is `(floor x, floor y)` of that position. The distance from
  the disk centre to the continuous position is `r ≤ R`, before flooring.
- The dot is a single pixel write with the ink of `ink-modes.md` §2 at `a8 = 255`. Brush masks are not
  stamped; the spray places single dots.
- Dots outside the canvas or the selection are discarded by the clip rule (stroke-model §4 step 9).
- Copies: the counter `n` runs over the symmetry copies in copy order (`symmetry-dynamics.md` §2), and
  within a copy over the ticks in path order. Each mirrored copy therefore has its own dots, drawn from
  the same seed.
- Spray is deterministic: the same payload gives the same dots on every platform (INV-PXL-001).
[checks: PC-C2-32, AC-PXL-007.4, AC-PXL-007.5, AC-PXL-007.6, AC-PXL-007.7, AC-PXL-007.8, AC-PXL-007.9]

## 4A. Brush (`ToolId::Brush`, ADR-1552)

The Brush is the tool of the strip's Brush slot (`frontend/workspaces/pixel-edit.md` section 3). It paints with a **custom brush**, a brush of the project's library (`brushes.md`: a `Pattern` or a `Silhouette` made from a cel rectangle or a selection by `cmd:brush.create_custom`); the Pencil is the tool for the built-in round and square brushes. It defines no brush of its own, no stroke algorithm and no command:

1. **Stroke model.** The Brush is a stroke tool (`stroke-model.md` section 3.1). Its stroke is `cmd:draw.stroke` with `tool` and `settings.tool` both `Brush`, the freehand path of the Pencil (§2.1: the points of §3.2, the centre path of step 6, the ink of `ink-modes.md` §2, the stamp of the brush body of `stroke-model.md` §4.1, dynamics, symmetry, the button and the clip) and nothing else: for the same path, brush, ink, colour and button a Brush stroke and a Pencil stroke change the same pixels (AC-PXL-1300.2). Shift-line and the secondary button follow §2.1.
2. **The brush is a custom one.** `settings.brush.source` of a Brush stroke is `Library(B)` with the body of `B` in `brush_body`. A built-in source returns `err:draw.invalid_settings` (the rule is `stroke.brush_tool_not_custom`), the same code as a Library brush with no body, and nothing changes. The Brush's settings are its own `ToolSettings` (`colour.md` section 3), whose default is the Pencil's: a new session therefore holds a built-in brush for the Brush tool, so a first Brush stroke is refused until a custom brush is chosen; the tool-options bar offers the library (`qry:brush.list`) in place of the built-in shapes.
3. **Choosing the brush reuses the brush commands.** `cmd:brush.set_active { tool: Brush, brush: Library(B), pattern_alignment }` stores it (`brushes.md` section 4); `cmd:brush.apply_slot` applies a saved brush slot to the active tool (`classic-gaps/brush-slots.md` section 3), so with the Brush active the slots of `brush.slots` (their `BrushSaved` parameters and locks) apply to it; `cmd:brush.create_custom` (Edit > New Brush, Tools > New custom brush, the brush panel) creates the brush from the selection or the rectangle; `cmd:brush.transform` flips or rotates the active custom brush. `cmd:brush.delete` resets the Brush tool's setting that names the deleted brush as it does for every tool (AC-PXL-045.4).
4. **No pixel-perfect.** `pixel_perfect = true` on a Brush stroke is `err:tool.invalid_combination` (`stroke.setting_combination_invalid`: §2.2 applies to the Pencil and the Eraser only), and the tool-options bar shows no pixel-perfect toggle for it.
5. **Surfaces.** The strip button (slot 9), Tools > Tool > Brush, no default key (`navigation-picking.md` section 6); the MCP tool `draw.stroke` with `tool: brush` and the MCP tool `brush.set_active` with `tool: brush`, and the CLI `eidovra draw stroke` and `eidovra brush set-active`. The Brush adds no command, so each surface is the existing one with the new value `brush` of `ToolId` (MCP parity by construction: the tool set is generated from the commands, ADR-1503).
[checks: PC-C2-33, AC-PXL-1300.1, AC-PXL-1300.4, AC-PXL-1300.5, AC-PXL-1300.7, AC-PXL-1300.6, AC-PXL-1300.8, AC-PXL-1300.9, AC-PXL-1300.10, AC-PXL-1300.2]

### REQ-PXL-1300 — Brush: freehand painting with a custom library brush

- **Statement:** The Brush tool paints the path of its payload as the Pencil does (§2.1), with a custom library brush, and refuses a built-in brush, as §4A states.
- **Priority:** must

#### AC-PXL-1300.1 — Only a custom brush paints

- **Criterion:** A `draw.stroke` payload of the Brush tool whose `settings.brush.source` is `BuiltIn` returns `err:draw.invalid_settings` and leaves the sprite unchanged; with a `Library` source and its body it is accepted. Checked for 2,000 generated payloads of one seed; zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              B is fx.with_settings(P, fx.with_brush_source(fx.settings(state(F), Brush()), brush.builtin_source())),
              fx.refused(fx.stroke(F, B)) == "draw.invalid_settings"
              and array.len(fx.effects(fx.stroke(F, B))) == 0)))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              L is fx.with_settings(P, fx.with_brush_source(fx.settings(state(F), Brush()), brush.library_source(brush.example_body()))),
              fx.refused(fx.stroke(F, L)) == ""))).
evidence := [sampled(2000), sampled(2000)].
```

#### AC-PXL-1300.2 — A Brush stroke equals the Pencil stroke of the same brush

- **Criterion:** For a Brush payload and the Pencil payload that differs from it only in `tool` and `settings.tool`, with the same `Library` brush and body, the pixel changes are equal; checked for 2,000 generated payloads of one seed; zero differing pixels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_brush_source(fx.settings(state(F), Brush()), brush.library_source(brush.example_body()))),
              Q is stroke.as_pencil(P),
              obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, Q), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(2000).
```

#### AC-PXL-1300.3 — The Brush is a stroke tool with no pixel-perfect

- **Criterion:** `Brush` is a stroke tool of `stroke.is_stroke_tool` and `SelectByColor` is not, and a Brush payload with `pixel_perfect = true` and a custom brush is an invalid combination (`err:tool.invalid_combination`).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(stroke.is_stroke_tool(Brush()) == true and stroke.is_stroke_tool(SelectByColor()) == false)
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              S is fx.with_pixel_perfect(fx.with_brush_source(fx.settings(state(F), Brush()), brush.library_source(brush.example_body())), true),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), S),
              fx.refused(fx.stroke(F, P)) == "tool.invalid_combination"))).
evidence := [concrete, sampled(2000)].
```

#### AC-PXL-1300.4 — A Library brush without a body is refused and changes nothing

- **Criterion:** A `draw.stroke` payload of the Brush tool whose `settings.brush.source` is `Library` with no brush body returns `err:draw.invalid_settings` and leaves the state unchanged. Fails when such a payload is accepted, refused with another code, or changes the state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_brush_source(fx.settings(state(F), Brush()), brush.library_without_body())),
              fx.refused(fx.stroke(F, P)) == "draw.invalid_settings"
              and array.len(fx.effects(fx.stroke(F, P))) == 0))).
evidence := universal.
```

#### AC-PXL-1300.5 — A new session holds a built-in brush for the Brush tool

- **Criterion:** In a new session the stored brush of the Brush tool is a built-in brush, and a first Brush stroke in that session is refused. Fails when the Brush tool holds a library brush in a new session, or a first Brush stroke is accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(case(brush_source(fx.settings(fx.fresh, Brush())), [ BuiltIn(_) => true, Library(_) => false ]) == true)
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]),
              fx.refused(fx.stroke(F, P)) == "draw.invalid_settings")).
evidence := [concrete, concrete].
```

#### AC-PXL-1300.6 — Pixel-perfect on a custom Brush stroke is an invalid combination

- **Criterion:** A Brush stroke with `pixel_perfect = true` and a custom brush returns `err:tool.invalid_combination`. Fails when such a stroke returns another result, or is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              S is fx.with_pixel_perfect(fx.with_brush_source(fx.settings(state(F), Brush()), brush.library_source(brush.example_body())), true),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), S),
              fx.refused(fx.stroke(F, P)) == "tool.invalid_combination"))).
evidence := universal.
```

#### AC-PXL-1300.7 — The options bar offers the library in place of the built-in shapes

- **Criterion:** With the Brush tool active, the tool-options bar offers the library brushes of `qry:brush.list` and does not offer the built-in shapes. Fails when the bar offers a built-in shape, or does not offer the library.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("pixel-edit"), panel("ui:panel.tool_options"), library_brushes("project P")].
do := [click("ui:tool.brush")].
expect := [offered_brushes == qry:brush.list(), builtin_shapes_offered == false].
```

#### AC-PXL-1300.8 — The Brush options bar has no pixel-perfect toggle

- **Criterion:** With the Brush tool active, the tool-options bar shows no pixel-perfect toggle. Fails when the bar shows a pixel-perfect toggle.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("pixel-edit"), panel("ui:panel.tool_options")].
do := [click("ui:tool.brush")].
expect := [pixel_perfect_toggle_shown == false].
```

#### AC-PXL-1300.9 — The Brush is the strip slot 9 with no default key

- **Criterion:** The Brush button is slot 9 of the strip, under Tools > Tool > Brush, and has no default key (`navigation-picking.md` §6). Fails when the Brush button is in another slot, under another menu path, or has a default key.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("pixel-edit")].
do := [open("ui:toolbar.tools")].
expect := [strip_slot("ui:tool.brush") == 9, menu_path("ui:tool.brush") == ["Tools", "Tool", "Brush"], default_key("ui:tool.brush") == none].
```

#### AC-PXL-1300.10 — Every surface accepts the value brush of ToolId

- **Criterion:** The MCP tools `draw.stroke` and `brush.set_active`, and the CLI commands `eidovra draw stroke` and `eidovra brush set-active`, each accept `tool: brush`. Fails when any of these four surfaces rejects the value `brush`.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [request("draw.stroke", tool("brush"), valid_path()), request("brush.set_active", tool("brush"), library_brush("B"))].
do := [mcp("draw.stroke", tool("brush")), mcp("brush.set_active", tool("brush")), cli("eidovra draw stroke", tool("brush")), cli("eidovra brush set-active", tool("brush"))].
expect := [accepted_by("draw.stroke") == true, accepted_by("brush.set_active") == true, accepted_by("eidovra draw stroke") == true, accepted_by("eidovra brush set-active") == true].
```

## 5. Invariant and limit

#### INV-PXL-009 — Spray dot count is bounded before dots are placed

- **Statement:** The number of dots of a spray stroke equals `spray_density · Σ_copies (centre elements of the copy)`. The core computes this sum before placing any dot and returns err:draw.work_limit_exceeded when it exceeds 20,000,000.
- **Verification:** property

The counter `n` never wraps: `2n + 1 < 2^64` holds because the dot count is at most 20,000,000.

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              spray.dot_count(F, P) == spray.density(F, P) * spray.centre_sum(F, P)
              and (spray.dot_count(F, P) =< 20000000 or fx.refused(fx.stroke(F, P)) == "draw.work_limit_exceeded")))).
evidence := universal.
```

## 6. Acceptance criteria

### REQ-PXL-005 — Pencil freehand painting

- **Statement:** The Pencil paints the path of its payload with the brush, ink and colour of §2.1.
- **Priority:** must

#### AC-PXL-005.1 — Single pixel

- **Criterion:** A one-point stroke of the Pencil with a 1-pixel Round brush and Simple ink changes exactly one pixel, the pixel `(floor x, floor y)`, to `colour` (opaque colour). Checked for 10,000 random points in the canvas; zero violations.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, (range(int, 0, 31), range(int, 0, 31)),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P0 is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [C]),
              P is fx.with_sample(P0, 0, fx.sample_phase(array.at(points(P0), 0), Up())),
              A is fx.after(fx.stroke(F, P), state(F)),
              fx.refused(fx.stroke(F, P)) == ""
              and obs.changed_count(state(F), A, F, layer(F), 32, 32) == 1
              and obs.pixel(A, F, layer(F), fst(C), snd(C)) ~~ Ok(Rgba(Rgba8(0, 0, 0, 255))))))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             S is fx.settings(state(F), Pencil()),
             Y is fx.symmetry(state(F)),
             ink(S) == Simple() and ink_opacity(S) == 255 and pixel_perfect(S) == false
             and fx.brush_is(brush(S), Round(), 1) and fx.dynamics_off(dynamics(S))
             and horizontal(Y) == false and vertical(Y) == false and right_diagonal(Y) == false and left_diagonal(Y) == false)).
evidence := [sampled(10000), concrete].
```

#### AC-PXL-005.2 — Secondary button uses background

- **Criterion:** For 1,000 random strokes, the stroke with `button = Secondary` and `colour` set to the background colour yields the same pixels as the stroke with `button = Primary` and `colour` set to the foreground colour when the two colours are equal. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              S is fx.with_button(P, Secondary()),
              obs.layer_image(fx.after(fx.stroke(F, S), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

#### AC-PXL-005.3 — Each Pencil stamp visit applies the §2 ink to the body source

- **Criterion:** For every stamp visit of a Pencil stroke whose ink is not Shading, the pixel written is the result of the ink of `ink-modes.md` §2 applied with the source value of the stamp body. Fails when a visit writes a pixel that differs from that result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              ink(settings(P)) == Shading()
              or array.all(stroke.visited_cells(P),
                    V => obs.pixel(A, F, layer(F), fst(V), snd(V))
                         == Ok(ink.apply(InkParams(ink(settings(P)), stroke.body_source(V), 255, None(), PaletteIndex(0)), stroke.dst_at(state(F), V))))))).
evidence := sampled(1000).
```

#### AC-PXL-005.4 — The source value of a stamp body by its kind

- **Criterion:** The source value of a stamp visit is `colour` for a built-in brush, the tint for a Silhouette body and the pattern pixel for a Pattern body. Fails when a visit of any of the three kinds takes a different source value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_brush_source(fx.settings(state(F), Brush()), brush.builtin_source())),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.visited_cells(P), V => obs.pixel(A, F, layer(F), fst(V), snd(V)) == Ok(colour(P))))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_brush_source(fx.settings(state(F), Brush()), brush.silhouette_source())),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.visited_cells(P), V => obs.pixel(A, F, layer(F), fst(V), snd(V)) == Ok(brush.tint(P))))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Brush(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_brush_source(fx.settings(state(F), Brush()), brush.pattern_source())),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.visited_cells(P), V => obs.pixel(A, F, layer(F), fst(V), snd(V)) == Ok(brush.pattern_pixel(P, V)))))).
evidence := [sampled(1000), sampled(1000), sampled(1000)].
```

#### AC-PXL-005.5 — A Shading visit applies ink-modes.md §4

- **Criterion:** For a Pencil stamp visit with the Shading ink, the pixel written is the result of the Shading rule of `ink-modes.md` §4, not of §2. Fails when such a visit writes the result of §2.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_ink(fx.settings(state(F), Pencil()), Shading())),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.visited_cells(P), V => obs.pixel(A, F, layer(F), fst(V), snd(V)) == Ok(shade.result(P, V)))
              and array.any(stroke.visited_cells(P),
                    V => shade.result(P, V) \== ink.apply(InkParams(Simple(), colour(P), 255, None(), PaletteIndex(0)), stroke.dst_at(state(F), V)))))).
evidence := sampled(1000).
```

### REQ-PXL-006 — Eraser alpha removal

- **Statement:** The Eraser lowers alpha by the rules of §3 and never reads `colour` or `ink`.
- **Priority:** must

#### AC-PXL-006.1 — Erase strength

- **Criterion:** For 10,000 random RGBA destinations and `a8` values, the erased alpha equals `rhe(alpha · (255 − a8), 255)` and the colour channels are unchanged. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Case, array(range(int, 0, 255), 5, 5),
        holds((R is array.at(Case, 0), G is array.at(Case, 1), B is array.at(Case, 2), A is array.at(Case, 3), N is array.at(Case, 4),
              E is eraser.visit(Rgba(Rgba8(R, G, B, A)), N),
              a(E) == math.round_half_even_div(A * (255 - N), 255)
              and (a(E) == 0 or (r(E) == R and g(E) == G and b(E) == B))))).
evidence := sampled(10000).
```

#### AC-PXL-006.2 — Colour and ink ignored

- **Criterion:** For 1,000 random eraser strokes, changing `colour` and `ink` in the payload leaves the output bytes unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              Q is fx.with_settings(fx.with_colour(P, Rgba(Rgba8(255, 0, 0, 255))), fx.with_ink(fx.settings(state(F), Eraser()), Shading())),
              obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, Q), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

#### AC-PXL-006.3 — Eraser cells and pixels in the first slice

- **Criterion:** For 1,000 random Eraser strokes on an RGBA cel of a layer that is not the Background layer (symmetry off, no
  dynamics, 1-pixel round brush, Simple ink opacity 255, no pixel-perfect), the cells written before clipping equal the centre
  path of the Pencil, every such pixel that is inside the canvas holds the transparent value afterwards (alpha 0, colour 0), and
  the changed cells are a subset of those cells. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.centre_path(points(P)), C => obs.pixel(A, F, layer(F), fst(C), snd(C)) == Ok(Rgba(Rgba8(0, 0, 0, 0))))
              and array.all(obs.changed_cells(state(F), P), X => array.any(stroke.centre_path(points(P)), C => cel.same_cell(X, C))))))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
             S is fx.settings(state(F), Eraser()),
             Y is fx.symmetry(state(F)),
             ink(S) == Simple() and ink_opacity(S) == 255 and pixel_perfect(S) == false
             and fx.brush_is(brush(S), Round(), 1) and fx.dynamics_off(dynamics(S))
             and horizontal(Y) == false and vertical(Y) == false and right_diagonal(Y) == false and left_diagonal(Y) == false)).
evidence := [sampled(1000), concrete].
```

#### AC-PXL-006.5 — Eraser on the Background layer paints the background colour

- **Criterion:** For 1,000 random Eraser strokes on an RGBA cel of the Background layer, with any payload `colour` and any
  session background colour, every cell of the clipped centre path holds the session background colour afterwards (the Simple
  ink of `stroke-model.md` §4.0 with that colour as source and `a8 = 255`), and the payload's `colour` does not change the
  result. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.background_sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(stroke.centre_path(points(P)), C => obs.pixel(A, F, layer(F), fst(C), snd(C)) == Ok(fx.session_background(F)))
              and obs.layer_image(A, F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, fx.with_colour(P, Rgba(Rgba8(255, 0, 0, 255)))), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

#### AC-PXL-006.4 — Eraser refuses sprites that are not RGBA

- **Criterion:** For 1,000 random Eraser strokes on Grayscale and on Indexed sprites, the stroke and the preview return
  `err:draw.not_supported` and the sprite is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Grayscale()),
              P is fx.stroke_input(F, Eraser(), Gray(Gray8(0, 255)), Cells),
              fx.refused(fx.stroke(F, P)) == "draw.not_supported"
              and fx.preview(F, P) == Err("draw.not_supported"))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Indexed(PaletteIndex(0))),
              P is fx.stroke_input(F, Eraser(), Indexed(PaletteIndex(0)), Cells),
              fx.refused(fx.stroke(F, P)) == "draw.not_supported"
              and fx.preview(F, P) == Err("draw.not_supported")))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-006.7 — Erase on an RGBA pixel

- **Criterion:** For every Eraser visit on an RGBA pixel, the result has alpha `rhe(alpha · (255 − a8), 255)` and the colour of the pixel, then canonicalised. Fails when the alpha or the colour of the result differs from that, or the result is not canonical.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, array(range(int, 0, 255), 5, 5),
        holds((R is array.at(Case, 0), G is array.at(Case, 1), B is array.at(Case, 2), A is array.at(Case, 3), N is array.at(Case, 4),
              eraser.visit(Rgba(Rgba8(R, G, B, A)), N)
              == Rgba(colour.canonicalise(Rgba8(R, G, B, math.round_half_even_div(A * (255 - N), 255))))))).
evidence := sampled(10000).
```

#### AC-PXL-006.8 — Erase on a Grayscale pixel

- **Criterion:** For every Eraser visit on a Grayscale pixel, the result has alpha `rhe(alpha · (255 − a8), 255)` and the grey value of the pixel unchanged. Fails when the alpha of the result differs from that, or the grey value changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, array(range(int, 0, 255), 3, 3),
        holds((V is array.at(Case, 0), A is array.at(Case, 1), N is array.at(Case, 2),
              eraser.visit(Gray(Gray8(V, A)), N) == Gray(Gray8(V, math.round_half_even_div(A * (255 - N), 255)))))).
evidence := sampled(10000).
```

#### AC-PXL-006.9 — Erase on an Indexed pixel

- **Criterion:** For every Eraser visit on an Indexed pixel whose value is not the transparent index, the index becomes the transparent index when `a8 ≥ 128` and is unchanged otherwise. Fails when a non-transparent index changes to any index other than the transparent one, or changes when `a8 < 128`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, (range(int, 1, 255), range(int, 0, 255)),
        holds((I is fst(Case), N is snd(Case),
              eraser.visit(Indexed(PaletteIndex(I)), N) == (N >= 128 -> Indexed(PaletteIndex(0)) ; Indexed(PaletteIndex(I)))))).
evidence := exhaustive.
```

#### AC-PXL-006.10 — An erase never adds colour

- **Criterion:** For every Eraser visit on an RGBA pixel, the alpha of the result is not greater than the alpha of the pixel, and the colour channels are unchanged unless the result is fully transparent. Fails when the alpha rises, or a colour channel changes while the result is not fully transparent.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, array(range(int, 0, 255), 5, 5),
        holds((R is array.at(Case, 0), G is array.at(Case, 1), B is array.at(Case, 2), A is array.at(Case, 3), N is array.at(Case, 4),
              E is eraser.visit(Rgba(Rgba8(R, G, B, A)), N),
              a(E) =< A
              and (a(E) == 0 or (r(E) == R and g(E) == G and b(E) == B))))).
evidence := sampled(10000).
```

#### AC-PXL-006.11 — An erase on a transparent pixel changes nothing

- **Criterion:** For every Eraser visit on a pixel that is already transparent, the pixel is unchanged. Fails when the result of such a visit differs from the pixel.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, array(range(int, 0, 255), 4, 4),
        holds(eraser.visit(Rgba(Rgba8(array.at(Case, 0), array.at(Case, 1), array.at(Case, 2), 0)), array.at(Case, 3))
              == Rgba(Rgba8(array.at(Case, 0), array.at(Case, 1), array.at(Case, 2), 0)))).
evidence := sampled(10000).
```

#### AC-PXL-006.12 — The layer's own background colour is not read

- **Criterion:** For every Eraser stroke on the Background layer, the result does not depend on the layer's own stored `background_colour`. Fails when changing that stored colour changes the pixels of the stroke.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.background_sprite(SpriteSize(32, 32), Rgba()),
              G is fixture.background_with_colour(SpriteSize(32, 32), Rgba(), Rgba(Rgba8(255, 0, 0, 255))),
              P is fx.stroke_input(F, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              Q is fx.stroke_input(G, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(G, Q), state(G)), G, layer(G), 32, 32)))).
evidence := universal.
```

#### AC-PXL-006.13 — An Eraser on a Grayscale or Indexed sprite is refused and changes nothing

- **Criterion:** An Eraser stroke on a Grayscale sprite, and one on an Indexed sprite, each returns `err:draw.not_supported` and leaves the sprite unchanged. Fails when either returns another result, or changes the sprite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("grayscale-sprite", sprite_mode("Grayscale")), fixture("indexed-sprite", sprite_mode("Indexed")), eraser_stroke()].
do := [cmd:draw.stroke(eraser_stroke_on("grayscale-sprite")), cmd:draw.stroke(eraser_stroke_on("indexed-sprite"))].
expect := [result(1) == Err("draw.not_supported"), result(2) == Err("draw.not_supported"), at(2, pixels("grayscale-sprite")) == at(0, pixels("grayscale-sprite")), at(2, pixels("indexed-sprite")) == at(0, pixels("indexed-sprite"))].
```

#### AC-PXL-006.14 — The Eraser is refused when the opacity is not 255

- **Criterion:** For every Eraser stroke whose `ink_opacity` is other than 255, `cmd:draw.stroke` does not return `Ok`. Fails when such an Eraser stroke is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(O, range(int, 0, 254),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Eraser(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_ink_opacity(fx.settings(state(F), Eraser()), O)),
              fx.refused(fx.stroke(F, P)) \== "")))).
evidence := sampled(1000).
```

### REQ-PXL-007 — Spray seeded scatter

- **Statement:** The Spray places dots by the rules of §4 from the payload seed only.
- **Priority:** must

#### AC-PXL-007.1 — Dot placement

- **Criterion:** For 1,000 random spray strokes, computed with the built-in, Silhouette and Pattern bodies, every continuous dot position (before flooring) lies within distance `R = D/2` of its tick's pixel centre `(cx + 0.5, cy + 0.5)` (`f64` distance, tolerance 1e−9), and recomputing the dots from the payload reproduces the output exactly. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(Kind, one_of(int, [0, 1, 2]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_body(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells), Kind),
              array.all(spray.dots(P),
                  D => f64.sqrt((x(D) - (f64.of_int(tick_x(D)) + 0.5)) * (x(D) - (f64.of_int(tick_x(D)) + 0.5))
                               + (y(D) - (f64.of_int(tick_y(D)) + 0.5)) * (y(D) - (f64.of_int(tick_y(D)) + 0.5)))
                       =< spray.radius(P) + 1.0e-9)
              and obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                  == spray.paint_dots(F, P))))).
evidence := sampled(1000).
```

#### AC-PXL-007.2 — Reproducibility

- **Criterion:** The spray output of the 50-stroke golden suite of `stroke-model.md` (AC-PXL-047.1) agrees with Noema's reference machine on the three platforms (ADR-0015). Zero mismatches.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [golden_suite("AC-PXL-047.1", 50), platforms(3)].
reference := noema_reference_machine("ADR-0015").
tolerance := exact.
expect := [spray_output_hash_per_platform == reference_hash, mismatches == 0].
```

#### AC-PXL-007.4 — Spray density is in 1 to 100

- **Criterion:** For every `u8` value of `settings.spray_density`, the value is accepted if and only if it is in `limit.spray_density_min` to `limit.spray_density_max` (1 to 100 dots per tick). Fails when a value outside 1 to 100 is accepted, or a value inside it is refused.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, range(int, 0, 255),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]), fx.with_density(fx.settings(state(F), Spray()), D)),
              (fx.refused(fx.stroke(F, P)) == "") == (D >= limit.spray_density_min and D =< limit.spray_density_max)))).
evidence := exhaustive.
```

#### AC-PXL-007.5 — The spray diameter by body kind

- **Criterion:** For a built-in brush the spray diameter `D` is the settings diameter; for a Silhouette or a Pattern body `D` is the larger of the body's width and height. Fails when a built-in brush uses another value, or a Silhouette or Pattern body uses another value.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(Kind, one_of(int, [0, 1, 2]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_body(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells), Kind),
              spray.diameter(P) == (Kind == 0 -> fx.diameter_setting(P) ; int.max(width(spray.body(P)), height(spray.body(P)))))))).
evidence := sampled(1000).
```

#### AC-PXL-007.6 — The size dynamic does not change the spray diameter

- **Criterion:** For every Spray stroke with a size dynamic configured, the spray diameter equals the diameter of the same stroke without the size dynamic. Fails when the size dynamic changes the diameter.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.size_dynamic_on(fx.settings(state(F), Spray()))),
              spray.diameter(P) == spray.diameter(fx.with_settings(P, fx.without_size_dynamic(fx.settings(state(F), Spray()))))))).
evidence := sampled(1000).
```

#### AC-PXL-007.7 — The dot counter starts at 0 and counts dots

- **Criterion:** For every Spray stroke, the counter `n` of the dot with index `J` in the stroke is `J`, so the counter starts at 0 and increases by one per dot over the whole stroke. Fails when the counter of any dot is not its index.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              array.all(array.range(0, array.len(spray.dots(P))),
                    J => spray.dot_counter(array.at(spray.dots(P), J)) == J)))).
evidence := universal.
```

#### AC-PXL-007.8 — A spray dot is a single pixel write with the §2 ink

- **Criterion:** For every dot of a Spray stroke, the dot writes one cell, and the pixel written is the ink of `ink-modes.md` §2 applied at `a8 = 255` with the colour of the stroke. Brush masks are not stamped. Fails when a dot writes another number of cells, or the pixel differs from that ink result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              array.all(spray.dots(P),
                    D => array.len(spray.dot_cells(D)) == 1
                         and obs.pixel(A, F, layer(F), fst(spray.dot_cell(D)), snd(spray.dot_cell(D)))
                             == Ok(ink.apply(InkParams(Simple(), colour(P), 255, None(), PaletteIndex(0)), spray.dot_dst(state(F), D))))))).
evidence := universal.
```

#### AC-PXL-007.9 — Each mirrored copy has its own dots from the same seed

- **Criterion:** For a Spray stroke with several symmetry copies, the dot counter runs over all copies in copy order, and each copy has its own dots drawn from the same seed. Fails when the counter restarts in a copy, or a copy's dots differ from the dots of that copy drawn alone.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_symmetry(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells), Mirror()),
              spray.counter_runs_over_copies(P) == true
              and array.all(symmetry.copies(P), C => spray.copy_dots(P, C) == spray.dots(spray.single_copy(P, C)))))).
evidence := universal.
```

### REQ-PXL-027 — Pixel-perfect mode

- **Statement:** With pixel-perfect on and a 1-pixel Round or Square brush, the Pencil and Eraser remove L-corners by §2.2; with any other brush the flag has no effect.
- **Priority:** must

#### AC-PXL-027.1 — No L-corners remain

- **Criterion:** For 10,000 random 8-connected centre paths of up to 1,000 points, the output of §2.2 is a subsequence of the input that keeps the first and last entries, and every removed entry is 4-adjacent to the last kept entry and to its successor in the input, which are diagonal to each other (the removal test of `raster-algorithms.md` §8.2 step 3). Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Path, array((range(int, 0, 31), range(int, 0, 31)), 1, 1000),
        holds((\+ raster.is_8_connected(Path))
              or array.all([raster.pixel_perfect(Path)],
                    Out => array.subsequence(Out, Path)
                           and array.get(Out, 0) == array.get(Path, 0)
                           and array.get(Out, array.len(Out) - 1) == array.get(Path, array.len(Path) - 1)
                           and array.all(raster.removed_entries(Path, Out),
                                 R => cell.adjacent4(entry(R), last_kept(R)) and cell.adjacent4(entry(R), successor(R))
                                      and cell.diagonal(last_kept(R), successor(R)))))).
evidence := sampled(10000).
```

#### AC-PXL-027.5 — One algorithm, owned by RAS

- **Criterion:** For 10,000 random Pencil strokes with pixel-perfect active, the centre path that the stamp step visits equals, entry for entry, the output of RAS `pixel_perfect` applied to the centre path of §4 step 6, and each kept element has the attributes of the sample that produced it. A centre path of 1,048,577 entries returns err:draw.work_limit_exceeded and writes nothing. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_pixel_perfect_on(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells)),
              array.map(stroke.visited_elements(P), E => cell(E)) == raster.pixel_perfect(stroke.centre_path(points(P)))
              and array.all(stroke.visited_elements(P), E => attributes(E) == attributes(array.get(points(P), source(E)))))))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        fx.refused(fx.stroke(F, fx.stroke_points_n(F, limit.centre_path_max + 1))) == "draw.work_limit_exceeded")).
evidence := [sampled(10000), concrete].
```

#### AC-PXL-027.2 — Connectivity preserved

- **Criterion:** For the same 10,000 paths, consecutive output elements are 4-connected or 8-connected neighbours (Chebyshev distance 1), and the first and last elements equal the input's first and last. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Path, array((range(int, 0, 31), range(int, 0, 31)), 1, 1000),
        holds((\+ raster.is_8_connected(Path))
              or array.all([raster.pixel_perfect(Path)],
                    Out => array.all(raster.consecutive_pairs(Out), Q => cell.chebyshev(fst(Q), snd(Q)) == 1)
                           and array.get(Out, 0) == array.get(Path, 0)
                           and array.get(Out, array.len(Out) - 1) == array.get(Path, array.len(Path) - 1)))).
evidence := sampled(10000).
```

#### AC-PXL-027.3 — Flag ignored for wide brushes

- **Criterion:** For 1,000 random strokes with a 2-to-256-pixel brush, output with `pixel_perfect` true equals output with it false. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, (range(int, 2, 256), array((range(int, 0, 31), range(int, 0, 31)), 2, 16)),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), snd(Case)), fx.with_diameter(fx.settings(state(F), Pencil()), fst(Case))),
              obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_on(P)), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_off(P)), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

#### AC-PXL-027.4 — Size dynamic disables the rule

- **Criterion:** For 1,000 random Pencil strokes with a 1-pixel Round brush, `pixel_perfect` true and a size dynamic with `source` not `None` whose output passes through 1 and 2, the output equals the output with `pixel_perfect` false. For 1,000 random Pencil strokes with a 1-pixel brush, `pixel_perfect` true and no size dynamic, the output equals the §2.2 result. Zero differences in both sets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.size_dynamic_on(fx.settings(state(F), Pencil()))),
              (\+ dynamic.passes_1_and_2(P))
              or obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_on(P)), state(F)), F, layer(F), 32, 32)
                 == obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_off(P)), state(F)), F, layer(F), 32, 32))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_on(P)), state(F)), F, layer(F), 32, 32)
                  == stroke.image_over_centres(state(F), P, raster.pixel_perfect(stroke.centre_path(points(P))))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-PXL-007.3 — Spray tick count and radius for every body

- **Criterion:** For 1,000 random spray strokes, the number of dots equals `spray_density` times the number of distinct consecutive centre elements, and dot `i` belongs to the tick of centre element `i / spray_density` (path order); for Silhouette bodies with `width × height` as in `brushes.md` §2 the radius is `max(width, height) / 2`. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(Kind, one_of(int, [0, 1, 2]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_body(fx.stroke_input(F, Spray(), Rgba(Rgba8(0, 0, 0, 255)), Cells), Kind),
              array.len(spray.dots(P)) == spray.density(P) * array.len(stroke.centre_path(points(P)))
              and array.all(array.range(0, array.len(spray.dots(P))),
                    I => (spray.tick_x(array.at(spray.dots(P), I)), spray.tick_y(array.at(spray.dots(P), I)))
                         == cell(array.at(stroke.centre_path(points(P)), I / spray.density(P))))
              and (Kind \== 1
                   or spray.radius(P) == f64.of_int((width(spray.body(P)) >= height(spray.body(P)) -> width(spray.body(P)) ; height(spray.body(P)))) / 2.0))))).
evidence := sampled(1000).
```

#### AC-PXL-027.6 — Pixel-perfect is active exactly when its three conditions hold

- **Criterion:** Pixel-perfect is active for a Pencil stroke if and only if `settings.pixel_perfect` is true, the brush is a built-in Round or Square brush of diameter 1, and the size dynamic source is `None`, and only then (§2.2, ADR-0454). Fails when a stroke meeting all three conditions is not active, or a stroke missing one is active.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        all(PP, one_of(bool, [true, false]),
        all(Kind, one_of(int, [0, 1]),
        all(Size, one_of(int, [0, 1, 2]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              S0 is fx.settings(state(F), Pencil()),
              S is fx.with_size_source(fx.with_diameter(fx.with_pixel_perfect(S0, PP), 1 + (Size == 0 -> 0 ; Size)), Size),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), S),
              pixel_perfect.active(S) == (PP == true and Kind == 0 and Size == 0))))))).
evidence := exhaustive.
```

#### AC-PXL-027.7 — A flag without its conditions is stored and has no effect

- **Criterion:** For a Pencil stroke with `pixel_perfect` true whose conditions of §2.2 do not hold, the output equals the output with `pixel_perfect` false. Fails when the output differs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.with_diameter(fx.with_pixel_perfect(fx.settings(state(F), Pencil()), true), 2)),
              obs.layer_image(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(F, fx.with_pixel_perfect_off(P)), state(F)), F, layer(F), 32, 32)))).
evidence := sampled(1000).
```

#### AC-PXL-027.8 — Every removed entry of a path is an L-corner

- **Criterion:** For every entry of a path that is 4-adjacent to the last kept entry and to its successor, which are diagonal to each other, RAS `pixel_perfect` removes that entry (`raster-algorithms.md` §8.2, the L-corner test). Fails when such an entry is kept.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Path, array((range(int, 0, 31), range(int, 0, 31)), 1, 1000),
        holds(array.all(raster.l_corner_entries(Path),
                  R => array.any(raster.removed_entries(Path, raster.pixel_perfect(Path)),
                                 Q => entry(Q) == entry(R))))).
evidence := universal.
```

#### AC-PXL-027.9 — A centre path never gives raster.path_not_connected

- **Criterion:** RAS `pixel_perfect` never returns `raster.path_not_connected` for a centre path of PXL built by §4 step 6 with bresenham joins. Fails when such a call returns that code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds(raster.pixel_perfect(stroke.centre_path(points(fx.stroke_input(fixture.sprite(SpriteSize(32, 32), Rgba()), Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells)))) \== Err("raster.path_not_connected"))).
evidence := universal.
```

#### AC-PXL-027.10 — RAS pixel_perfect never gives raster.area_limit_exceeded

- **Criterion:** No `cmd:draw.stroke` with pixel-perfect active returns `raster.area_limit_exceeded`, including a centre path of more than `limit.centre_path_max` entries, which returns `err:draw.work_limit_exceeded` before any write. Fails when some call returns that code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_pixel_perfect_on(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells)),
              fx.refused(fx.stroke(F, P)) \== "raster.area_limit_exceeded")))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        P is fx.with_pixel_perfect_on(fx.stroke_points_n(F, limit.centre_path_max + 1)),
        fx.refused(fx.stroke(F, P)) == "draw.work_limit_exceeded")).
evidence := [sampled(1000), concrete].
```

#### AC-PXL-027.11 — Pixel-perfect changes only the visited centre pixels

- **Criterion:** For every Pencil stroke with pixel-perfect active, the ink, the dynamics and the clipping are the same as those of the stroke with pixel-perfect false; only the centre pixels visited differ. Fails when the ink, the dynamics or the clipped cells differ.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_pixel_perfect_on(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells)),
              Q is fx.with_pixel_perfect_off(P),
              stroke.ink_of(P) == stroke.ink_of(Q)
              and stroke.dynamics_of(P) == stroke.dynamics_of(Q)
              and stroke.clip_of(state(F), P) == stroke.clip_of(state(F), Q)
              and array.all(obs.changed_cells(state(F), P), X => array.any(stroke.visited_cells(P), V => cel.same_cell(X, V)))))).
evidence := sampled(1000).
```

## 7. Testing requirements

### TEST-PXL-028 — Verification of AC-PXL-005.1

- **Verifies:** AC-PXL-005.1
- **Method:** unit test.

### TEST-PXL-029 — Verification of AC-PXL-005.2

- **Verifies:** AC-PXL-005.2
- **Method:** property test.

### TEST-PXL-030 — Verification of AC-PXL-006.1

- **Verifies:** AC-PXL-006.1
- **Method:** exhaustive table test.

### TEST-PXL-1310 — Verification of AC-PXL-006.3, AC-PXL-006.4, AC-PXL-006.5

- **Verifies:** AC-PXL-006.3, AC-PXL-006.4, AC-PXL-006.5
- **Method:** property test with fixed seeds on the RGBA cel, and on Grayscale and Indexed sprites; the preview and the commit of each payload are compared with INV-PXL-004.

### TEST-PXL-031 — Verification of AC-PXL-006.2

- **Verifies:** AC-PXL-006.2
- **Method:** property test.

### TEST-PXL-032 — Verification of AC-PXL-007.1, AC-PXL-007.3, INV-PXL-009

- **Verifies:** AC-PXL-007.1, AC-PXL-007.3, INV-PXL-009
- **Method:** property test with fixed seeds.

### TEST-PXL-033 — Verification of AC-PXL-007.2

- **Verifies:** AC-PXL-007.2
- **Method:** conformance run of the emitted core against Noema's reference machine on three platforms (ADR-0015).

### TEST-PXL-034 — Verification of AC-PXL-027.1, AC-PXL-027.2, AC-PXL-027.4, AC-PXL-027.5

- **Verifies:** AC-PXL-027.1, AC-PXL-027.2, AC-PXL-027.4, AC-PXL-027.5
- **Method:** property test.

### TEST-PXL-035 — Verification of AC-PXL-027.3

- **Verifies:** AC-PXL-027.3
- **Method:** property test.

### TEST-PXL-1300 — Verification of AC-PXL-1300.1, AC-PXL-1300.2, AC-PXL-1300.3

- **Verifies:** AC-PXL-1300.1, AC-PXL-1300.2, AC-PXL-1300.3
- **Method:** property test with fixed seeds.

### TEST-PXL-1432 — Verification of AC-PXL-005.3 to AC-PXL-005.5

- **Verifies:** AC-PXL-005.3, AC-PXL-005.4, AC-PXL-005.5
- **Method:** property test of Pencil stamp visits over the three body kinds and the Shading ink.

### TEST-PXL-1433 — Verification of AC-PXL-006.7 to AC-PXL-006.14

- **Verifies:** AC-PXL-006.7, AC-PXL-006.8, AC-PXL-006.9, AC-PXL-006.10, AC-PXL-006.11, AC-PXL-006.12, AC-PXL-006.13, AC-PXL-006.14
- **Method:** property tests of Eraser visits over RGBA, Grayscale and Indexed pixels; integration test of the refusals on Grayscale and Indexed sprites.

### TEST-PXL-1434 — Verification of AC-PXL-007.4 to AC-PXL-007.9

- **Verifies:** AC-PXL-007.4, AC-PXL-007.5, AC-PXL-007.6, AC-PXL-007.7, AC-PXL-007.8, AC-PXL-007.9
- **Method:** exhaustive test of the density range; property tests of the spray diameter, the dot counter, the dot writes and the copies.

### TEST-PXL-1435 — Verification of AC-PXL-027.6 to AC-PXL-027.11

- **Verifies:** AC-PXL-027.6, AC-PXL-027.7, AC-PXL-027.8, AC-PXL-027.9, AC-PXL-027.10, AC-PXL-027.11
- **Method:** property tests of the activation condition, of the flag without its conditions, of the RAS removal, and of the RAS error codes on generated paths.

### TEST-PXL-1436 — Verification of AC-PXL-1300.4 to AC-PXL-1300.10

- **Verifies:** AC-PXL-1300.4, AC-PXL-1300.5, AC-PXL-1300.6, AC-PXL-1300.7, AC-PXL-1300.8, AC-PXL-1300.9, AC-PXL-1300.10
- **Method:** property and unit tests of the Brush payload rules; UI interaction tests of the Brush options bar and the strip slot; MCP and CLI contract test of the value `brush`.

## 8. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlSprayStrokeCase

- **Owner:** PXL

```rust
/// A Spray stroke (AC-PXL-007.1, INV-PXL-009).
pub struct PxlSprayStrokeCase {
    pub input: StrokeInput,
    pub replica: ReplicaId,
    pub state: AppState,
}
```

### type:PxlBrushToolCase

- **Owner:** PXL

```rust
/// A Brush stroke with a library or a built-in brush (AC-PXL-1300.1 to AC-PXL-1300.3).
pub struct PxlBrushToolCase {
    pub state: AppState,
    pub input: StrokeInput,
    pub replica: ReplicaId,
}
```

### type:PxlOnePointPencilCase

- **Owner:** PXL

```rust
/// A Pencil stroke of one point (AC-PXL-005.1).
pub struct PxlOnePointPencilCase {
    pub state: AppState,
    pub input: StrokeInput,
    pub replica: ReplicaId,
}
```

### type:PxlSecondaryPrimaryStrokeCase

- **Owner:** PXL

```rust
/// Two Pencil strokes that differ in the button (AC-PXL-005.2).
pub struct PxlSecondaryPrimaryStrokeCase {
    pub secondary: StrokeInput,
    pub primary: StrokeInput,
    pub state: AppState,
    pub replica: ReplicaId,
}
```

### type:PxlEraseCase

- **Owner:** PXL

```rust
/// One Eraser visit: the destination pixel and the dynamics alpha (AC-PXL-006.1).
pub struct PxlEraseCase {
    pub dest: Rgba8,
    pub a8: u8,
}
```

### type:PxlEraserStrokeCase

- **Owner:** PXL

```rust
/// An Eraser stroke and a second colour and ink it must ignore (AC-PXL-006.2).
pub struct PxlEraserStrokeCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub input: StrokeInput,
    pub other_colour: PixelValue,
    pub other_ink: InkMode,
}
```

### type:PxlCentrePathCase

- **Owner:** PXL

```rust
/// A path of cells (AC-PXL-027.1, AC-PXL-027.2).
pub struct PxlCentrePathCase {
    pub path: Vec<(i32, i32)>,
}
```

### type:PxlPixelPerfectPencilCase

- **Owner:** PXL

```rust
/// A Pencil stroke with pixel-perfect on (AC-PXL-027.5).
pub struct PxlPixelPerfectPencilCase {
    pub input: StrokeInput,
}
```

### type:PxlPixelPerfectLongPathCase

- **Owner:** PXL

```rust
/// A Pencil stroke whose centre path is one cell over `limit.centre_path_max` (AC-PXL-027.5).
pub struct PxlPixelPerfectLongPathCase {
    pub input: StrokeInput,
    pub replica: ReplicaId,
    pub state: AppState,
}
```

### type:PxlWideBrushStrokeCase

- **Owner:** PXL

```rust
/// A Pencil stroke with a brush wider than one cell (AC-PXL-027.3).
pub struct PxlWideBrushStrokeCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub input: StrokeInput,
}
```

### type:PxlSizeDynamicPixelPerfectCase

- **Owner:** PXL

```rust
/// A Pencil stroke with a size dynamic (AC-PXL-027.4).
pub struct PxlSizeDynamicPixelPerfectCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub input: StrokeInput,
}
```

### type:PxlNoSizeDynamicPixelPerfectCase

- **Owner:** PXL

```rust
/// A Pencil stroke with no size dynamic (AC-PXL-027.4).
pub struct PxlNoSizeDynamicPixelPerfectCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub input: StrokeInput,
}
```

### type:PxlSprayEveryBodyCase

- **Owner:** PXL

```rust
/// A Spray stroke with each brush body (AC-PXL-007.3).
pub struct PxlSprayEveryBodyCase {
    pub input: StrokeInput,
}
```
