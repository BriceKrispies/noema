# Pilot owner questions (WG-6982), by rewrite group

Copied from the six rewrite groups. Group A: stroke-model.md. B: stroke-model-criteria.md, pencil-eraser-spray.md, errors.md. C: text-tool.md. D: shapes.md. E: symmetry-dynamics.md, ink-modes.md. F: fill-gradient-effects.md, navigation-picking.md.

## Group A

### WG-6982 pilot A: owner questions for spec/editor/pixel-editor/tools/stroke-model.md

Only questions not already open in WG-6972 (`docs/wg-6972-owner-questions.md`, branch wg-6972). Those are cited in
`pilot.tsv` and not repeated here: A4 and D13 (AC-ASE-1464.4), D4 (AC-ASE-1461.2), D2 (AC-ASE-1475.1), D3 (AC-ASE-1475.3),
D5 (AC-ASE-1462.4), D6 (AC-ASE-1463.4), D7 (AC-ASE-1465.7, 1468.3, 1468.4), D8 (AC-ASE-1465.5), D9 (AC-ASE-1463.1, 1463.2),
D10 (AC-ASE-1470.3, 1473.3), D11 (AC-ASE-1466.5, colour_mode_of), D12 (AC-ASE-1466.2), D1 (AC-ASE-1470.1).

## N1. AC-ASE-1466.5: which payload field the table checks for a colour mode mismatch

- **Criterion:** a payload whose `colour_end` has a colour mode other than the sprite's, and is otherwise valid, returns err:draw.color_mode_mismatch.
- **Reading (a):** the decision table of cmd:draw.stroke row 6 also checks `colour_end`, as section 2 rule 6 requires. The criterion then holds as written.
- **Reading (b):** section 2 rule 6 requires `colour_end` to have the sprite's mode only as a boundary rule, and the table checks `colour` alone. The criterion is then false and must be restated.
- **Recommendation:** (a). The table row is the only place that can refuse a payload, and the prose already says so.
- **Evidence:** table row 6 tests `colour(Payload)`; section 2 rule 6 states `colour_end` "has the variant of the sprite's colour mode, as `colour` does".

## N2. AC-ASE-1464.8: which axes a folded visit must lie inside the canvas on

- **Criterion (prose):** with `tiled` other than Off, every visited cell is folded into the canvas on the wrapped axes before the clip. Fails when a folded visit lies outside the canvas on a wrapped axis.
- **Reading (a):** the block as written: every folded visit lies inside the canvas on both axes. Stronger than the prose; it is false for a non-wrapped axis, where step 9 clips visits instead of folding them.
- **Reading (b):** only the wrapped axes must be inside. Matches the prose and parity-gaps/tiled-drawing.md section 2.
- **Recommendation:** (b). Needs a predicate that gives the wrapped axes of a `TiledMode`, which the parity-gaps file already defines in prose.

## N3. AC-ASE-1464.1: the second half of the claim (a visit inside both canvas and selection is written)

- **Criterion (prose):** every cell that a stroke writes is inside the canvas and the selection, and a visit outside either is discarded. Fails when a written cell lies outside, or a visit inside both is not written.
- **Reading (a):** add the conjunct "every visit inside canvas and selection is written", observed through the layer image.
- **Reading (b):** keep the old block's one-sided form (writes lie inside the clip only). The second half of the prose is then not checked.
- **Recommendation:** (a). The old block never stated the second half either, so this is a gap in the criterion and not a rewrite choice.

## Not re-asked, but for the same class

- AC-ASE-1461.1 is a static claim on the ToolId declaration with no formal observable. It is in the class of WG-6972 D9, so it is marked `question` in pilot.tsv and not filed separately.

## Group B

### WG-6982 pilot B: owner questions raised by the rewrite

Questions already open in WG-6972 are cited, not re-asked: A1 (fixture AppState), A2 (bounded domains), A3 (translator gaps,
including `not_err`), A4 (receipt of a command row), F1 (raster.pixel_perfect), F2 (006.8 canonicalisation), F3 (027.11 clip),
F4 (spray.dots), F5 (spray density, diameter, radius), F6 (without_size_dynamic), F7 (visited elements), F8 (shade.visit_result),
F10 (tool.listed_settings), F12 (006.1 evidence label, resolved by this rewrite to sampled(10000)), H1 (error registry names).

## Q1. AC-ASE-1421.2: which command breaks two checks, and which code wins

- Criterion: for every command whose payload breaks two or more checks of its validation order, the command returns the code of the first failing check.
- Reading (a): every pair of failing checks, drawn from the whole rule set of stroke-model section 2 and section 6.
- Reading (b): the rewrite as written, pairs of one settings-class fault (rules 3, 4, 6) and one point-class fault (rules 7 to 9). The rule order puts the settings class first, so the expected code is always `draw.invalid_settings`. Pairs inside one class are not covered.
- Recommendation: (a), written as a finite table of fault kinds in rule order, so the expected code is read from that table and not from `payload_violation_codes`. The old block used that helper on both sides (a tautology), which is why it is not kept.

## Q2. AC-ASE-040.3: the case where no cel is created

- Criterion (prose): for fills and strokes into frames without a cel, the created cel's bounds equal the bounding box of the written non-transparent pixels, or no cel is created when there is none, and then the frame's cel list and the history entry are unchanged except for the `empty` flag of section 8.
- Reading (a): a second conjunct for the no-cel case, with a fixture whose frame has no cel and a query of the cel list (needs `qry:` for cels, not in the vocabulary).
- Reading (b): the bounded case only, as the rewrite does now (a weakening, listed here so it is not accepted silently).
- Recommendation: (a). The no-cel branch is the one the prose spends most words on.

## Q3. AC-ASE-043.1, 043.2, 043.3: codec byte bounds

- Criterion: the canonical and JSON encodings of a stroke are at most 520,000 and 2,000,000 bytes for 10,000 points, the request body limit is 4,194,304 bytes, and a preview serialises to at most 20,000,000 bytes.
- Reading (a): keep them as rule-layer claims with a named codec query (`draw.payload_bytes`, `draw.preview_bytes`, needed, not in the spec).
- Reading (b): move them to a test block (conformance of the codec), since the vocabulary can observe a state and an error code but not a byte length; the verification word would change from `concrete` to a test kind.
- Recommendation: (b). The bounds are properties of a serialisation, not of the application state, and the codec's byte length is not an observation the harness defines (see also WG-6972 D10).

## Q4. AC-ASE-005.1 and 006.3: the default Pencil and Eraser settings

- Criterion: a one-point Pencil stroke with a 1-pixel Round brush and Simple ink changes exactly one pixel; an Eraser stroke on an RGBA cel uses symmetry off, no dynamics, a 1-pixel round brush, Simple ink at opacity 255 and no pixel-perfect.
- Reading (a): the fixture sets these settings explicitly (`fx.with_settings` over the defaults), so the claim does not depend on the defaults.
- Reading (b): the claim relies on the default tool settings, as the rewrite does (a hidden assumption; the defaults are a transcription of colour.md's table, WG-6972 D14).
- Recommendation: (a), so a change of the defaults cannot silently change what the criterion checks.

## Q5. AC-ASE-1420.2: the palette-index clause

- Criterion (prose): each condition has one code, and the palette-index condition on a payload does not use `err:color.index_out_of_range`.
- The old block checked only the first clause. The rewrite adds the second as `error_registry.palette_index_code()`, which is a needed name.
- Reading (a): the clause stays (the rewrite).
- Reading (b): the clause belongs to the registry check (H1) and not to this criterion.
- Recommendation: (a), and the name follows H1.

## Not questions, findings for the harness owner

- `fx.after(R, S)` returns `S` on `Err`, so any "state unchanged after a refusal" conjunct written with `fx.after` is true by construction. The rewrites say so where they use it (003.1). A real observation needs the command's own state when refused, which the decision tables do not give; the criterion can only observe the refusal code and the absence of effects.
- The vocabulary has no `fx.refused` for a preview (`qry:draw.preview` returns `result(draw_preview, str)`, and `fx.refused` takes `result(pair(app_state, array(effect)), str)`). The rewrites compare the preview with `Err("...")` instead; a `fx.preview_refused` would be the uniform form.
- `fx.stroke` always targets the fixture cel. Missing targets, Override targets and frames without a cel therefore go through `cmd:draw.stroke` with `fx.stroke_on`, which is correct but is not what the vocabulary's own helper is for.

## Group C

### WG-6982 pilot: owner questions for spec/editor/pixel-editor/tools/text-tool.md

Each item: the criterion, the two readings, and a recommendation. Already-open questions in the file (AC-ASE-1500.11, AC-ASE-1500.16, AC-ASE-1508.12) are left as they are.

## Q1. AC-ASE-835.6 (engine steps equal an independent reference): kept as written

- Block kept unchanged. It names `gen.TextEngineStep`, `ase_text_engine_case`, `text.engine_step` and `text.engine_reference`.
- Reading (a): keep one oracle per engine step, each written from a cited source (oracle blocks may only cite published algorithms).
- Reading (b): drop the single "reference" claim and state each step as its own criterion with literal vectors (the step 2 scale, step 8 flattening, step 9 stroke, step 5 bold, step 6 shear, step 4 rounding, step 3 liga on JetBrainsMonoRegular).
- Recommendation: (b). Steps 2, 4, 5, 6, 8 and 9 are fixed-point rules of this spec with no published algorithm to cite, so an oracle would be the spec's own formula, which the design forbids (R3).

## Q2. Text rows that precede the invalid-settings row: AC-ASE-835.7, 835.8, 835.10, 838.1 (and row 3 of 835.3)

- The decision table (cmd:draw.text) checks text length (rows 2 and 3) before settings (row 4) and font (row 10) before layout (row 11). The prose says an invalid setting is refused with `draw.invalid_settings` and a missing font with `draw.font_unavailable`, without a condition on the text.
- As written, the claim is false for an empty text with invalid settings, or an empty text with a missing font: the command returns `draw.text_empty`.
- Reading (a): keep the prose and move row 4 (and row 10) above rows 2 and 3 in the table.
- Reading (b): keep the table, and state in the prose that the claim holds for text whose length is valid.
- The rewrite adds the length guard (reading b) for 835.7, 835.8, 835.10 and 838.1. That is a weakening (W3) and is only correct if the owner picks (b). Recommendation: (a), because a refusal should report the settings error first; then drop the guard.

## Q3. AC-ASE-1505.1 (write order): kept as written

- The claim needs the sequence of `ink_apply` writes. No public query gives it: `qry:color.sample` reads pixels, not writes. The block still uses `ase_text_case` and `array.strictly_increasing`, which are not spec definitions.
- Reading (a): state the write order as an engine trace, with an observable (the order of changed pixels in `DrawReceipt`, or a `qry:draw.text_preview` list in order).
- Reading (b): keep it as an engine-internal claim (needed name `text.write_calls`) and check it by the engine's own tests.
- Recommendation: (a), so the claim is checked through a public receipt.

## Q4. Bounded domains that narrow the prose (W3)

- AC-ASE-835.5 (placement): the prose gives sizes 1 to 4096 and origins in [-65536, 65536]^2. The rewrite uses origins from `one_of(int, [-65536, -1, 0, 1, 65536])` per axis, because a nested tuple refinement is refused by the checker (see the tooling note). Reading (a): accept the narrower origin set as a bounded choice. Reading (b): keep the full range as a sampled outer quantity and fix the checker. Recommendation: (b), after the checker is fixed.
- AC-ASE-835.20 (preview cap): no fixture of at most 64 pixels can produce more than 1,000,000 changes. The rewrite states one concrete 1024 by 1024 instance, which is a restatement of the universal claim. Reading (a): keep one concrete instance. Reading (b): add a fixture class with large sprites and a sampled budget. Recommendation: (a) now, (b) when the harness budget allows.
- The other K-criteria (835.2, 835.4, 835.11, 835.12, 1501.1, 1502.x, 1503.2, 1503.5, 1504.8, 1504.9, 836.3) draw the sprite width from 1 to 64 with height 32, because the prose names no size. Reading (a): accept the bounded size. Reading (b): sample width and height as separate outer quantities once the checker accepts them. Recommendation: (a).

## Q5. AC-ASE-838.2 (import, limits and saved form): kept as written

- The claim has 15 table cases with CFF and truncated files, a font with 4,000 and 4,001 points, the 17th font, a saved and loaded project, and an agent envelope. None of these fixtures exists, and `cmd:text.font_import` has no decision table (see Q6).
- Reading (a): test-data font vectors with a provenance record (design section 3.2 F3), one criterion per row, and a persistence criterion through the project round trip (needed names).
- Reading (b): keep the 15-row table as one criterion with the vectors as needed names.
- Recommendation: (a). Split into one criterion per row, so each row can fail on its own.

## Q6. Missing decision tables: cmd:text.font_import, cmd:text.font_remove (spec form, not edited)

- Both sections have a `Payload` and a `| # | When | Outcome |` table, but no `**Decision table.**` label before the table. The translator therefore produces no function for them: holes `spec.unknown-table:cmd:text.font_import` (AC-ASE-838.2) and the same for `cmd:text.font_remove` (AC-ASE-1512.1), and `cmd:text.font_import` is unknown in AC-ASE-1510.1 and 1510.3.
- Reading (a): add the label line (a form fix, not prose); the tables then translate, and the criteria above can use `cmd:text.font_import(bytes, state)` and `cmd:text.font_remove(hash, state)`.
- Reading (b): leave them, and state the functions as needed names.
- Recommendation: (a). I did not make this edit, because the file's form is the owner's to change.

## Q7. AC-ASE-1513.8 (no command payload carries a path): kept as written

- The quantified type `command_payload` is not a spec type, and the claim is a scan of the type definitions of the command registry (static evidence), not a rule-layer claim (design section 2).
- Reading (a): a `static-analysis` criterion that names the registry scan as its evidence.
- Reading (b): a rule-layer statement over a list of payload type names, checked by the translator.
- Recommendation: (a).

## Q8. AC-ASE-1512.8 (font list in key order): kept as written

- The claim needs a fixture with N embedded fonts and a query `qry:text.fonts`, which has no decision table (it takes `{ project }` and gives a list). `text_font_list_case` is not a spec type.
- Reading (a): a fixture `fixture.fonts_imported(N)` built by `cmd:text.font_import` (depends on Q5 and Q6), and a query table.
- Reading (b): state key order over `array(hash)` only.
- Recommendation: (a), after Q5 and Q6.

## Dropped conjunct (W2) to review

- AC-ASE-835.3, last sentence: "the order of the rows is the order of the table". Not expressed in the rewrite (it needs a payload that violates two rows at once). Recommendation: a separate criterion over payloads with two violated rows, after Q2 is answered, because the answer to Q2 changes which row wins.

## Group D

### WG-6982 pilot-D: owner questions for editor/pixel-editor/tools/shapes.md

Existing WG-6972 questions are cited, not re-asked: B1 (rotated and rounded refusal), B3 (canvas size), B4, B5, B6,
B7, B8, B9 (interior and degeneracy), B10 (settings update), B11 (AC-ASE-832.2 ceil), B12 (draw.slice_cells), B13 (symmetry
accessor names), B14 (source_input), A3 (array.dedup translator gap), D7 (ink application counts).
B10 is partly answered by the pilot: a full `ToolSettings(...)` constructor call (22 fields) is a constructor, which the
rule layer allows, so a record update is written out inline. Only a per-field setter would still be missing.

## Q1. AC-ASE-008.2, Shift snap (new)

- Criterion: a Line drawn with Shift has its second point snapped by `gesture.snap_point` of the two cells.
- Problem: `shape.shift_snap` (defined in this file) already converts both samples to cells and calls
  `gesture.snap_point`. The original block compared it with `shape.reference_shift_snap`, which no definition gives. Any
  expectation rebuilt from `gesture.snap_point` on the cells repeats the body of `shape.shift_snap`, which is a tautology.
- Reading (a): keep a function rule that compares `shape.shift_snap` with the parity-gaps definition as an independent
  subject. Reading (b): observe the snap through the drawn Line: the last written cell (receipt and pixels) equals
  `gesture.snap_point` of the cells, and the direction is observed on the segment.
- Recommendation: (b). The block is kept unchanged in this pilot (rule 6). A rewrite needs the owner to pick the observable.

## Q2. AC-ASE-010.3, rotation comes from the tool setting (new, extends B10)

- Criterion: the payload `rotation` equals `settings.shape_rotation`; a non-zero rotation on Line is refused.
- Problem: `fx.stroke_input` fixes rotation to 0.0 (vocabulary), so the first conjunct cannot be stated from the fixture.
  The pilot writes the missing helper as `fx.with_shape_rotation(P, Th)` and reports it as a gap. It is not written.
- Reading (a): add `fx.with_shape_rotation`, which writes the setting and sets the payload rotation exactly as the canvas
  does. Reading (b): derive `rotation` in `fx.stroke_input` from the setting. Reading (c): move the claim to a behaviour
  scenario.
- Recommendation: (a) with the payload derived by the same function the canvas uses. If the criterion sets both sides itself
  it is a tautology.

## Q3. AC-ASE-011.4, 831.9, 1440.1: ink applications (new, instance of D7)

- Criterion: a copy of a filled shape, or a cell of a filled path, receives one ink application per copy that contains it.
- Problem: the vocabulary has no observation of ink applications (no `obs.*` for them). The original conjunct used
  `draw.ink_count`, whose body (in this file's criteria block) is exactly the criterion's right-hand side. That is a tautology.
- Reading (a): observe applications through `fx.effects` with the ink effect constructor (the effect name is not in the
  vocabulary). Reading (b): keep `draw.ink_count` as a stated restatement (the criterion then restates the formula).
- Recommendation: (a), and add the observation to the vocabulary. The pilot keeps (b) for AC-ASE-011.4 and marks it.

## Q4. AC-ASE-011.1, the distance helpers of the criteria block (new)

- Criterion: every outline cell is within 1.5 px of the continuous ellipse, and the reverse.
- Problem: `shape.cells_to_ellipse_distance` and `shape.ellipse_to_cells_distance` (and their helpers `shape.ell_dense`,
  `shape.cell_to_ellipse`, `shape.point_to_cells`, and others) are defined in the `shape.criteria` block of this file. They
  serve this criterion only. Under R1 a genuine domain helper is a subject and must be grounded (R6). None of them is reached by
  an application root, so the criterion is `ungrounded`.
- Reading (a): treat the sampled distance as an oracle. No published algorithm gives it, so R3 does not allow it. Reading (b):
  ground the rasterisation by making the application use the ellipse functions. Reading (c): keep them as criterion-only
  helpers and accept the `ungrounded` verdict as a finding.
- Recommendation: (c), recorded as a finding, unless the owner wants the application to use the distance functions.

## Q5. AC-ASE-832.9, every corner_radius value is valid (new)

- Criterion: every `u16` radius is accepted, and a radius above half the shorter side is drawn as that half.
- Problem: the original used `shape.radius_valid`, which no definition gives. The pilot observes acceptance through
  `fx.refused(fx.stroke(F, P)) == ""` for every `u16`, and the half-side clamp through `shape.effective_radius`.
- Reading (a): the observed form (no refusal for any radius). Reading (b): a stated validity rule, which would be a new
  domain definition.
- Recommendation: (a). Cost: `exhaustive` over `u16` is 65,536 fixture builds per run. Owner to choose exhaustive or boundary
  values plus a sample (0, 1, the half sides ± 1, 65535, and N random).

## Q6. AC-ASE-1441.1, cells asked for (new)

- Criterion: a refused rotated or rounded Rectangle asks for no cell.
- Problem: no observation reports the cells a command reads. The conjunct `shape.cells_asked(P) == 0` is kept as a named
  need, so the criterion is not finished.
- Reading (a): static evidence (the refusal branch of the table reads no cell; `static("Tool")`). Reading (b): an observable
  effect count (no effect and no state change on refusal, which the vocabulary already observes).
- Recommendation: (a) for the cells read, and the observable refusal (already rewritten) as the formal part. This relates to
  B1, which decides whether refusal stays in this slice.

## Q7. AC-ASE-832.2, the circle conjunct (new, extends B11)

- The original block omitted the prose's third claim (a square with a radius at least its half side has the circle cells).
  The pilot restores it as `shape.circle_cells(S)` (needed name). Readings: (a) keep it, and the owner names
  `shape.circle_cells` (the prose gives `q.x² + q.y² ≤ a² + 1e-9` with `a` the half side); (b) drop it, which is a weakening
  and needs a question under W2.
- Recommendation: (a).

## Group E

### Owner questions, pilot E (WG-6982)

Files: spec/editor/pixel-editor/tools/symmetry-dynamics.md, spec/editor/pixel-editor/tools/ink-modes.md.
Each question gives the criterion, the two readings, and a recommendation. Nothing here changes prose.

## Q1 Stratified sampling (AC-ASE-028.1, 870.1)
- Criterion: the original used sampled_each (1000 per setting). That form needs a generator, which is no longer valid.
- Reading A: sampled(1000) over all four settings together (what was written; not stratified, so one setting can get few cases).
- Reading B: a stratified form that gives each setting its own 1000 cases.
- Recommendation: B, and add the stratified form to the vocabulary. Until then A is weaker per setting (question, not a silent narrowing).

## Q2 Canvas size (AC-ASE-028.2, ink 019.2)
- Criterion: the prose says any canvas size. The rewrite uses a square canvas of side 32..63.
- Reading A: square canvases only, side 32..63 (what was written).
- Reading B: any width and height, which needs a non-square centre rule in the oracle.
- Recommendation: A for this round, and add a non-square criterion as a backlog task.

## Q3 Doubled axis centre (AC-ASE-870.9)
- Criterion: a doubled axis centre is written as width/2 in the original.
- Reading A: the centre is width/2 for every case (what the original says).
- Reading B: the centre follows the doubled-axis rule (2 * axis / 2), which differs by one cell at odd sizes.
- Recommendation: decide the rule once in the spec and reference it here; this criterion is a boundary claim and is needed-only.

## Q4 Move versus drag (AC-ASE-1105.1)
- Criterion: the original describes a drag sequence with release. The rewrite checks one move per case.
- Reading A: single move (what was written).
- Reading B: the full drag sequence, including the release point.
- Recommendation: B is the claim in the prose; keep A only as a narrowing marked needed-only until the drag form exists.

## Q5 Vocabulary gaps (needed names)
- fx.project, fx.with_ink, fx.with_shade_ramp, fx.with_rotation, fx.gradient_input, fx.fill_input, history.length, type.has_field. These are payload or state helpers the harness does not define.
- Recommendation: add them to the harness vocabulary before these criteria can run (see the needed column).

## Q6 Palette argument (INV-ASE-008, 018.8)
- Criterion: channels_in_range and the Indexed ink need a palette, which the fixture does not pass.
- Reading A: palette as a fixed argument of the fixture.
- Reading B: palette as an input of each criterion.
- Recommendation: A, through fixture.sprite.

## Q7 Oracles (AC-ASE-018.1, 019.x, Indexed ink)
- ink.rgba_reference and ink.indexed_truth_table are needed oracles. The spec's own section 2.1 and 2.3 cannot be cited as the oracle, since the subject would then be checked against itself.
- Recommendation: name a published compositing algorithm (for example the Porter-Duff over operator) as the reference, or mark the criteria needed-only until one is chosen.

## Q8 Session start (AC-ASE-1100.4)
- Reading A: one fresh fixture per criterion (what was written; "each session start" narrowed).
- Reading B: a replayed session with restarts.
- Recommendation: A, with the restart form added to the vocabulary later.

## Q9 Named failure arm (AC-ASE-1100.7)
- The arm that expects a named failure is not observable through the vocabulary (no failure record is exposed).
- Recommendation: expose the failure through fx.refused, which exists, or mark needed-only.

## Q10 Visit values in the shade step (AC-ASE-019.3)
- Narrowed to weak visit values 0 or 127 and strong 128 or 255 (boundary values). The rule is only checked at the boundaries.
- Recommendation: sample every visit value in 0..255 once the ramp generator exists.

## Q11 Toggle combinations (AC-ASE-870.3)
- The 16 toggle combinations are exhaustive, and the points are sampled from f64 -1024..1024 (not multiples of 0.5).
- Recommendation: owner to confirm the point range is the intended claim domain.

## Q12 Constructor ambiguity (AC-ASE-028.10, 029.12 / 871.4)
- Off, Silhouette and Pattern exist as constructors of more than one type (the translator reports ambiguity).
- Recommendation: qualify the constructor by type in the spec (for example ase_symmetry_setting::Off). 028.10 still reports this after the final translation run (residual hole).

## Residual translator holes after the final run (in my files)
- AC-ASE-028.10: ambiguous constructor Off.
- AC-ASE-029.7: unknown type dyn_target (the spec has no such type; the criterion uses it for the target dynamic).
- These two are unfixed because the translator run limit was reached. Both are small edits for the next pass.

## Group F

### WG-6982 pilot F: owner questions

Owner questions only. Vocabulary gaps and behaviour claims are in pilot.tsv (notes) and in the report, not here.
WG-6972 questions are not repeated; the three below are new.

## Q1. Work limit: search visits or canvas cell count (AC-ASE-052.3, with 1.3 and 1.5)

- **Criterion:** AC-ASE-052.3 "A fill over the canvas cell limit returns err:draw.work_limit_exceeded: the work bound of REQ-ASE-052 applies to the canvas cell count."
- **Readings:**
  - (a) The limit counts the cells the search visits (`fill.search_visits`, row 8 of `cmd:draw.fill`, section 1.5 "canvas cells visited by the search"). For a contiguous fill a small region on a large canvas is not refused; for a global fill the two readings coincide.
  - (b) The limit counts the canvas cell count for every fill (AC-ASE-052.3 and the sentence at the end of section 1.3). A contiguous fill of a small region on a canvas above the limit is refused.
- **Why it matters:** the table and the prose disagree for contiguous fills on a large canvas. The rule layer cannot state AC-ASE-052.3 until one reading is chosen.
- **Recommendation:** (a). Section 1.5 defines the limit as cells visited, and row 8 and AC-ASE-052.1 use it. Reword the sentence in section 1.3 and AC-ASE-052.3 to "the cells the search visits". This is a prose change for the owner; nothing was edited here.

## Q2. Work-limit premise reads the internal region (AC-ASE-052.2, AC-ASE-052.4)

- **Criterion:** AC-ASE-052.2 and the second conjunct of AC-ASE-052.4: "a fill whose search visits more than limit.fill_cells_max cells returns err before any write".
- **Readings:**
  - (a) Expose a public query for the search visit count of a fill (for example a `qry:draw.fill_visits` over the same payload). The criterion then observes the premise through a `qry:`, as O1 requires.
  - (b) State the premise by canvas size only, which is observable without a new query. That narrows the claim to canvases above the limit, the case AC-ASE-052.1 already checks.
- **Why it matters:** `fill.search_visits` takes `app_state`, so O2 refuses it as a premise (`criterion.internal-state-read`). Both blocks were left unchanged and listed as questions.
- **Recommendation:** (a). The premise is the command's own row-8 guard, so only a public query lets a criterion check the refusal without deciding the expectation by the guard under test. Until then (b) is acceptable for the first conjunct, which is already the rewritten AC-ASE-052.1.

## Q3. Domain of AC-ASE-032.2 ("for 1,000 random states")

- **Criterion:** AC-ASE-032.2 "A `cmd:tool.restore` issued when `ToolState.previous` is `None` returns err:tool.no_previous and changes no state, for 1,000 random states."
- **Readings:**
  - (a) Every state reachable by commands from the blank document in which no temporary switch has run (`previous` is `None`). The rule layer checks these with fixtures.
  - (b) Any value of `app_state` with `previous` `None`. Not expressible without an arbitrary state, which the harness refuses.
- **Recommendation:** (a), and say so in the prose ("for every state reached by commands with no temporary switch"). The refusal depends only on `previous`, so the fixtures cover it. Block left unchanged.
