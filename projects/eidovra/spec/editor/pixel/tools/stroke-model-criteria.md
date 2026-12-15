# Stroke model: acceptance criteria and testing requirements

This file holds sections 9 and 10 of `stroke-model.md`, moved there so that each file stays near 30 KB. The
identifiers, criteria and tests are unchanged; they are the requirements, acceptance criteria and tests of the stroke model.

## 9. Acceptance criteria

Each requirement below carries its acceptance criteria. Testing requirements are in §10.

### REQ-ASE-002 — Stroke payload is complete and self-contained

- **Statement:** Every pixel change made by a stroke tool is produced by exactly one `draw.stroke` command whose payload contains every value the result depends on.
- **Priority:** must

#### AC-ASE-002.1 — Replay from payload alone

- **Criterion:** Applying the same `StrokeInput` to the same target cel bytes after setting the session tool settings and colour state to arbitrary other values yields bit-identical output bytes. Trials: 1,000 random strokes with random settings; zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, "ase_stroke_case"), session_tool_settings(arbitrary), session_colour_state(arbitrary)].
do := [cmd:draw.stroke(state, replica, payload), set_session_tool_settings(arbitrary), set_session_colour_state(arbitrary), cmd:draw.stroke(state, replica, payload)].
expect := [bytes_equal(output_bytes(first_run), output_bytes(second_run)), differences == 0].
```

#### AC-ASE-002.2 — Serialisation round trip

- **Criterion:** Every `StrokeInput` serialises to canonical bytes and deserialises to a value equal to the original, for 10,000 random inputs; zero mismatches.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(10000, "stroke_input")].
forward := [serialise_canonical(input)].
backward := [deserialise_canonical(bytes)].
expect := [deserialised == input, mismatches == 0].
```

### REQ-ASE-003 — Point and timing validation and sampling

- **Statement:** Every stroke point is validated before any pixel is computed, and the sample path is produced by the rule of §4 step 3 for every freehand tool.
- **Priority:** must

#### AC-ASE-002.3 — A stroke outside the first slice is refused by name

- **Criterion:** A `cmd:draw.stroke` and a `qry:draw.preview` whose payload names a tool, brush, symmetry, dynamics, pixel-perfect option, ink, colour mode or target that the first slice of the draw pipeline does not apply (`stroke-model.md` section 4.0) return `err:draw.not_supported` and write nothing; the Ellipse tool is the fixture. The same holds for `cmd:draw.fill` with a non-Simple ink (WG-6877).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        P is fx.stroke_input(F, Ellipse(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]),
        fx.refused(fx.stroke(F, P)) == "draw.not_supported"
        and fx.preview(F, P) == Err("draw.not_supported")
        and array.len(fx.effects(fx.stroke(F, P))) == 0))
    & holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        T is fx.with_ink(fx.settings(state(F), PaintBucket()), Shading()),
        Fi is FillInput(fixture.target(F), T, Rgba(Rgba8(0, 0, 0, 255)), Primary(), 0, 0, Off()),
        fx.refused(cmd:draw.fill(target(Fi), settings(Fi), colour(Fi), x(Fi), y(Fi), tiled(Fi), Fi, fx.replica, state(F))) == "draw.not_supported"
        and array.len(fx.effects(cmd:draw.fill(target(Fi), settings(Fi), colour(Fi), x(Fi), y(Fi), tiled(Fi), Fi, fx.replica, state(F)))) == 0)).
evidence := [concrete, concrete].
```

#### AC-ASE-003.1 — Invalid points rejected

- **Criterion:** A payload containing NaN, ±∞, a coordinate outside `[-65536.0, 65536.0]`, a pressure outside `[0.0, 1.0]`, or a `t_us` lower than its predecessor returns err:draw.invalid_point, and the state is unchanged. Tested for each of the five cases. The phase, eraser and tilt cases of §2 rules 7 to 9 are tested by AC-ASE-003.5.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]),
        fx.refused(fx.stroke(F, fx.with_sample(P, 0, fx.sample_xy(array.at(points(P), 0), 0.0 / 0.0, 1.0)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, fx.with_sample(P, 0, fx.sample_xy(array.at(points(P), 0), 1.0 / 0.0, 1.0)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, fx.with_sample(P, 0, fx.sample_xy(array.at(points(P), 0), 0.0 - 1.0 / 0.0, 1.0)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, fx.with_sample(P, 0, fx.sample_xy(array.at(points(P), 0), 65536.5, 1.0)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, fx.with_sample(P, 0, fx.sample_pressure(array.at(points(P), 0), 1.5)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, fx.with_sample(P, 1, fx.sample_t(array.at(points(P), 1), 0 - 1)))) == "draw.invalid_point"
        and fx.refused(fx.stroke(F, P)) == "")).
evidence := concrete.
```

#### AC-ASE-003.2 — Sample spacing bound

- **Criterion:** For 10,000 random consecutive point pairs, every pair of successive samples produced by §4 step 3 is at most 0.5 pixel apart (Euclidean, computed in `f64`). Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              array.len(points(P)) \== 2
              or array.all(stroke.step_within(0.5, stroke.sample_path(points(P))), array.range(1, array.len(stroke.sample_path(points(P)))))))).
evidence := sampled(10000).
```

#### AC-ASE-003.3 — Empty stroke

- **Criterion:** A payload with `points` of length 0 returns err:draw.stroke_empty for 1,000 random payloads otherwise valid; zero acceptances, state unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              E is fx.with_points(P, []),
              fx.refused(fx.stroke(F, P)) == ""
              and fx.refused(fx.stroke(F, E)) == "draw.stroke_empty"
              and array.len(fx.effects(fx.stroke(F, E))) == 0))).
evidence := sampled(1000).
```

#### AC-ASE-003.4 — Element attributes follow their producing sample

- **Criterion:** For 1,000 random diagonal strokes (every step with |dx| ≥ 3 and |dy| ≥ 3 pixels, and a pressure that varies per point) with a `size` dynamic on, every centre element's `d` and `a8` equal the values computed by §4 step 4 from the sample that emitted it (the sample `s_k` of §4 step 6, not its predecessor); a sample whose centre equals the previous centre emits nothing. For 1,000 random polygons whose consecutive vertices are at least 50 pixels apart, every Bresenham fill-in element carries the attributes of the vertex that ends its segment. Zero differences in both sets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.with_settings(fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells), fx.size_dynamic_on(fx.settings(state(F), Pencil()))),
              (fst(array.at(Cells, 0)) - fst(array.at(Cells, 1))) * (fst(array.at(Cells, 0)) - fst(array.at(Cells, 1))) < 9
              or (snd(array.at(Cells, 0)) - snd(array.at(Cells, 1))) * (snd(array.at(Cells, 0)) - snd(array.at(Cells, 1))) < 9
              or array.all(draw.centre_elements(P),
                  E => d(E) == draw.dynamics_d(P, sample_index(E)) and a8(E) == draw.dynamics_a8(P, sample_index(E))
                       and (sample_index(E) == 0
                            or stroke.floor_at(stroke.sample_path(points(P)), sample_index(E)) \== stroke.floor_at(stroke.sample_path(points(P)), sample_index(E) - 1))))))
    & all(Cells, array((range(int, 0, 127), range(int, 0, 127)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(128, 128), Rgba()),
              P is fx.stroke_input(F, Polygon(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              f64.sqrt(f64.of_int((fst(array.at(Cells, 0)) - fst(array.at(Cells, 1))) * (fst(array.at(Cells, 0)) - fst(array.at(Cells, 1)))
                                  + (snd(array.at(Cells, 0)) - snd(array.at(Cells, 1))) * (snd(array.at(Cells, 0)) - snd(array.at(Cells, 1))))) < 50.0
              or array.all(array.range(0, array.len(points(P)) - 1),
                  I => array.all(shape.edge_cell_attributes(P, I), A => A == shape.vertex_attributes(array.at(points(P), I + 1))))))).
evidence := [sampled(1000), sampled(1000)].
```

#### AC-ASE-003.5 — Phase, eraser end and tilt validation

- **Criterion:** For 1,000 random payloads of each kind, the payload returns err:draw.invalid_point and the state is unchanged when any one of these holds: a sample with phase `Cancel`; `Down` on a sample other than the first; `Up` on a sample other than the last; for `cmd:draw.stroke`, a last sample whose phase is not `Up`; samples whose `eraser` values differ; a tilt component that is not finite or lies outside `[−90.0, 90.0]`. Each payload with none of these faults is accepted, and a payload with `eraser = true` and a `tool` other than Eraser returns err:draw.invalid_settings. Zero misclassifications.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16), all(K, range(int, 0, 15),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              N is array.len(Cells),
              I is K rem N,
              J is 1 + K rem (N - 1),
              L is K rem (N - 1),
              fx.refused(fx.stroke(F, P)) == ""
              and array.len(fx.effects(fx.stroke(F, P))) == 0
              and fx.refused(fx.stroke(F, fx.with_sample(P, I, fx.sample_phase(array.at(points(P), I), Cancel())))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, J, fx.sample_phase(array.at(points(P), J), Down())))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, L, fx.sample_phase(array.at(points(P), L), Up())))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, N - 1, fx.sample_phase(array.at(points(P), N - 1), Move())))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, I, fx.sample_eraser(array.at(points(P), I), true)))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, I, fx.sample_tilt(array.at(points(P), I), (90.5, 0.0))))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, I, fx.sample_tilt(array.at(points(P), I), (0.0, 0.0 - 90.5))))) == "draw.invalid_point"
              and fx.refused(fx.stroke(F, fx.with_sample(P, I, fx.sample_tilt(array.at(points(P), I), (0.0 / 0.0, 0.0))))) == "draw.invalid_point"))))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16), all(T, tool_id,
        holds(T \== Eraser())
        => holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
                  P is fx.stroke_input(F, T, Rgba(Rgba8(0, 0, 0, 255)), Cells),
                  fx.refused(fx.stroke(F, fx.with_points(P, array.map(fx.sample_eraser_on, points(P))))) == "draw.invalid_settings")))).
evidence := [sampled(1000), sampled(1000)].
```

### REQ-ASE-004 — One stroke is one undo step

- **Statement:** A stroke, however many pixels and tiles it touches, is exactly one history entry.
- **Priority:** must

#### AC-ASE-004.1 — Undo and redo of a stroke

- **Criterion:** For 1,000 random strokes, one undo restores the pre-stroke tile contents bit-identically, one redo restores the post-stroke contents bit-identically, and the history length grows by exactly 1 per stroke.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, "ase_stroke_case")].
forward := [cmd:draw.stroke(state, replica, payload)].
backward := [undo(), redo()].
expect := [tile_contents_after_undo == tile_contents_before_stroke, tile_contents_after_redo == tile_contents_after_stroke, history_length_after == history_length_before + 1, mismatches == 0].
```

#### AC-ASE-004.2 — Missing target and missing cel

- **Criterion:** A stroke naming a sprite, frame or layer that does not exist returns err:draw.target_not_found and changes no state, for 1,000 random missing identifiers. A stroke on a frame that has no cel creates one and grows it to the written pixels, with no error, for 1,000 random cases. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              Q is fx.stroke_on(Cel(CelTarget(sprite(F), frame(F), fx.missing_layer(F))), P),
              fx.refused(cmd:draw.stroke(target(Q), points(Q), Q, fx.replica, state(F))) == "draw.target_not_found"
              and array.len(fx.effects(cmd:draw.stroke(target(Q), points(Q), Q, fx.replica, state(F)))) == 0)))
    & all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite_frame_without_cel(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              fx.refused(fx.stroke(F, P)) == ""
              and obs.pixel(fx.after(fx.stroke(F, P), state(F)), F, layer(F), 0, 0) ~~ Ok(Rgba(Rgba8(0, 0, 0, 255)))))).
evidence := [sampled(1000), sampled(1000)].
```

### REQ-ASE-040 — Target resolution for draw commands

- **Statement:** A draw command writes only to an image layer that is not locked, whether the layer is visible or hidden; a write to a linked cel goes to its holder; and an absent cel is created by the growth rule (§4 step 2).
- **Priority:** must

```noema fixture.hidden_sprite
def fixture.hidden_sprite :: sprite_size -> color_mode -> fixture_sprite.
fixture.hidden_sprite(Size, Mode) :=
    F0 is fixture.sprite(Size, Mode),
    S is fx.next(cmd:layer.set_properties(document(F0), sprite(F0), layer(F0),
                 LayerPatch(None(), Some(false), None(), None(), None(), None(), None(), None(), None(), None(), None(), None()), state(F0))),
    FixtureSprite(S, document(F0), sprite(F0), frame(F0), layer(F0), layers(F0)).
```

#### AC-ASE-040.1 — Hidden layers accept drawing

- **Criterion:** For 1,000 random strokes, fills and gradients on a hidden image layer, the command succeeds, the receipt's `changed_pixels` equals the number of changed pixels, and the layer's visibility flag is unchanged. Zero refusals.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.hidden_sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              fx.refused(fx.stroke(F, P)) == ""
              and changed_pixels(fx.receipt_value(fx.stroke_receipt(F, P))) == obs.changed_count(state(F), A, F, layer(F), 32, 32)
              and obs.layer_visible(A, F, layer(F)) == false
              and obs.layer_visible(state(F), F, layer(F)) == false))).
evidence := sampled(1000).
```

#### AC-ASE-040.2 — Linked cels share the holder's pixels

- **Criterion:** For 1,000 random strokes, fills and gradients on a linked cel, afterwards the holder's pixels equal the output of the same command on an unlinked cel with the same pixels, and every linked cel of the group reads the same pixels. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.linked_sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              U is fixture.sprite(SpriteSize(32, 32), Rgba()),
              Q is fx.stroke_input(U, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              obs.layer_image(A, F, layer(F), 32, 32)
                  == obs.layer_image(fx.after(fx.stroke(U, Q), state(U)), U, layer(U), 32, 32)
              and array.all(fixture.linked_cels(F), L => obs.layer_image(A, F, L, 32, 32) == obs.layer_image(A, F, layer(F), 32, 32))))).
evidence := sampled(1000).
```

#### AC-ASE-040.3 — Absent cel grown by writes

- **Criterion:** For 1,000 random fills and strokes into frames without a cel, the created cel's bounds equal the bounding box of the written pixels whose value is not transparent (or no cel is created when there is none, and the frame's cel list and the history entry are unchanged except for the `empty` flag of §8), and cells outside it are transparent. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.sprite_frame_without_cel(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              A is fx.after(fx.stroke(F, P), state(F)),
              fx.refused(fx.stroke(F, P)) == ""
              and cel.bounds_of_written(A, F) == cel.created_bounds(A, F)
              and cel.outside_bounds_transparent(A, F, layer(F), cel.created_bounds(A, F))))).
evidence := sampled(1000).
```

#### AC-ASE-040.4 — Override targets write the same pixels

- **Criterion:** For 1,000 random strokes into an `Override` target (§4.2), the `override.pixel_paint` transition has `coverage` equal to the set of changed pixels and `pixels` equal to their post-stroke values; for the same pixels in a `Cel` target the changed set and values are equal. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              O is fx.stroke_on(fx.override_target(F), P),
              array.sort(coverage(override.pixel_paint_of(F, O))) == array.sort(obs.changed_cells(F, P))
              and pixels(override.pixel_paint_of(F, O)) == obs.changed_values(F, P)))).
evidence := sampled(1000).
```

### REQ-ASE-039 — Drawing performance budget

- **Statement:** The synchronous drawing commands meet the budgets of ADR-0471 on the reference class.
- **Priority:** must

#### AC-ASE-039.1 — Reference workload

- **Criterion:** The reference workload of §11 (10,000 points, 16-pixel round brush, 1024 × 1024 cel) commits with p95 ≤ 50 ms on HW-A, the verdict using the median of three runs (ADR-1052).
- **Verification:** perf-regression
- **Class:** approximate (50 ms)

```test
kind := perf_regression.
workload := "WL-STK".
hardware := "HW-A".
percentile := 95.
threshold := 50.
runs := 3.
```

#### AC-ASE-039.2 — Largest admitted workload

- **Criterion:** A stroke at the stamp-work limit (50,000,000 cells) commits with p95 ≤ 2,000 ms on HW-A, the verdict using the median of three runs (ADR-1052). A stroke one cell over the limit is refused before any write.
- **Verification:** perf-regression
- **Class:** approximate (2,000 ms)

```test
kind := perf_regression.
workload := "WL-STK-LIM".
hardware := "HW-A".
percentile := 95.
threshold := 2000.
runs := 3.
```

### REQ-ASE-050 — Stroke payload validation and seed origin

- **Statement:** Rules 3 to 6 of §2 (tool equality, rotation and closed flags, seed origin, symmetry) are enforced by the core, and the seed is drawn by the boundary.
- **Priority:** must

#### AC-ASE-050.1 — Validation of tool, rotation, closed and symmetry

- **Criterion:** For 1,000 random payloads, each violation of rules 3, 4 and 6 returns err:draw.invalid_settings and each valid payload is accepted: a `tool` differing from `settings.tool`; `rotation` non-zero on a non-shape tool; `closed = true` on a non-Polygon; a symmetry axis `None`. Zero misclassifications.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 16),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              fx.refused(fx.stroke(F, P)) == "")))
    & all(K, one_of(int, [0, 1, 2, 3]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), [(1, 1), (2, 2)]),
              fx.refused(fx.stroke(F, fx.with_fault_settings(P, K))) == "draw.invalid_settings"))).
evidence := [sampled(1000), exhaustive].
```

#### AC-ASE-050.2 — Seed origin

- **Criterion:** Two UI presses with identical positions, times and settings give Spray strokes with different seeds and different dots; two identical payloads, one with an explicit seed, give identical dots. Zero violations in 100 trials.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "spray_press_pairs_with_identical_position_time_and_settings"), generated(100, "identical_spray_payload_pairs_one_with_explicit_seed")].
do := [ui_press("ui:panel.viewport", position, time), ui_release("ui:panel.viewport"), ui_press("ui:panel.viewport", position, time), ui_release("ui:panel.viewport"), cmd:draw.stroke(state, replica, payload_a), cmd:draw.stroke(state, replica, payload_b)].
expect := [seed(first_press) \== seed(second_press), dots(first_press) \== dots(second_press), dots(payload_a) == dots(payload_b), violations == 0].
```

### REQ-ASE-042 — Dry run and preview are exact

- **Statement:** `qry:draw.preview` and `ExecutionMode::DryRun` report exactly the changes that `Execute` would make, and neither changes state.
- **Priority:** must

#### AC-ASE-042.1 — Preview equals execution

- **Criterion:** For 1,000 random strokes, the set of `PixelChange` values from the preview equals the set of pixels whose value differs between the input and the executed output, with equal `after` values. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Cells, array((range(int, 0, 31), range(int, 0, 31)), 2, 2),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_input(F, Pencil(), Rgba(Rgba8(0, 0, 0, 255)), Cells),
              fx.preview(F, P) == Ok(DrawPreview(obs.executed_changes(F, P), fx.receipt_bounds(fx.stroke_receipt(F, P))))))).
evidence := sampled(1000).
```

### REQ-ASE-043 — Resource limits

- **Statement:** Every limit in §6 is enforced before work exceeds it.
- **Priority:** must

#### AC-ASE-043.1 — Limit rejections

- **Criterion:** A canonically encoded stroke with 65,537 points (body at most 3,408,000 bytes, so the decoder accepts it) returns err:draw.too_many_points, and a stroke with 65,536 points is accepted. A stroke of 200,001 points is refused with err:draw.payload_too_large by AC-ASE-043.2 before its point count is read, so no envelope reaches the point-count check with more than 65,536 points. A polygon with 10,001 vertices returns err:draw.too_many_points. A `qry:draw.preview` with 1,001 points returns err:draw.too_many_points, and one with 1,000 points is accepted. A stroke with brush diameter 257 returns err:draw.invalid_settings (and never err:tool.setting_out_of_range, which `tool.set_settings` and `brush.set_active` return for the same diameter). A stroke whose exact stamp-work count exceeds 50,000,000 returns err:draw.work_limit_exceeded without applying any stamp.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        P is fx.stroke_points_n(F, limit.stroke_points_max + 1),
        fx.refused(fx.stroke(F, P)) == "draw.too_many_points"
        and draw.payload_bytes(P) =< 3408000
        and fx.refused(fx.stroke(F, fx.stroke_points_n(F, limit.stroke_points_max))) == ""
        and fx.refused(fx.stroke(F, fx.stroke_points_n(F, 200001))) == "draw.payload_too_large"
        and fx.refused(fx.stroke(F, fx.polygon_vertices_n(F, limit.polygon_points_max + 1))) == "draw.too_many_points"
        and fx.preview(F, fx.stroke_points_n(F, limit.preview_points_max + 1)) == Err("draw.too_many_points")
        and fx.preview(F, fx.stroke_points_n(F, limit.preview_points_max)) \== Err("draw.too_many_points")
        and fx.refused(fx.stroke(F, fx.with_settings(fx.stroke_points_n(F, 2), fx.with_diameter(fx.settings(state(F), Pencil()), 257)))) == "draw.invalid_settings"
        and fx.refused(fx.stroke(F, fx.stamp_work_n(F, limit.stamp_cells_max + 1))) == "draw.work_limit_exceeded")).
evidence := concrete.
```

#### AC-ASE-043.2 — Request size and the payload-size error

- **Criterion:** A request body of 4,194,305 bytes is refused with err:draw.payload_too_large before decoding; a body of exactly 4,194,304 bytes is decoded. A 10,000-point stroke is accepted in both the canonical and the JSON encoding: its points are at most 520,000 bytes canonically (52 bytes per sample) and at most 2,000,000 bytes in JSON (200 bytes per sample). A 200,000-point stroke is refused with err:draw.payload_too_large in both encodings, because its points alone are at least 8,600,000 bytes canonically (43 bytes per sample). No other outcome is allowed. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
        fx.refused(fx.stroke_body(F, limit.command_body_max + 1)) == "draw.payload_too_large"
        and fx.refused(fx.stroke_body(F, limit.command_body_max)) \== "draw.payload_too_large"
        and fx.refused(fx.stroke(F, fx.stroke_points_n(F, 10000))) == ""
        and fx.refused(fx.stroke_json(F, fx.stroke_points_n(F, 10000))) == ""
        and draw.payload_bytes(fx.stroke_points_n(F, 10000)) =< 520000
        and draw.payload_bytes(fx.stroke_points_json(F, 10000)) =< 2000000
        and fx.refused(fx.stroke(F, fx.stroke_points_n(F, 200000))) == "draw.payload_too_large"
        and fx.refused(fx.stroke_json(F, fx.stroke_points_n(F, 200000))) == "draw.payload_too_large"
        and draw.payload_bytes(fx.stroke_points_n(F, 200000)) >= 8600000)).
evidence := concrete.
```

#### AC-ASE-043.3 — Preview size bound

- **Criterion:** A preview whose changed count would be 1,000,001 is refused with err:draw.work_limit_exceeded; a preview with exactly 1,000,000 changes is accepted and its canonical serialisation is at most 20,000,000 bytes. Zero exceptions in 100 random trials.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, one_of(int, [1000000, 1000001]),
        holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()),
              P is fx.stroke_changes_n(F, N),
              N \== 1000001 or fx.preview(F, P) == Err("draw.work_limit_exceeded"),
              N \== 1000000 or (fx.refused(fx.preview(F, P)) \== "draw.work_limit_exceeded"
                                and draw.preview_bytes(F, P) =< 20000000)))).
evidence := exhaustive.
```

### REQ-ASE-044 — Generated command exposure

- **Statement:** `draw.stroke` and `qry:draw.preview` are exposed as MCP tools and CLI subcommands generated from their Rust definitions (ADR-0010).
- **Priority:** must

#### AC-ASE-044.1 — Generated surfaces match the registry

- **Criterion:** The MCP tool list contains `draw.stroke` and `draw.preview` with input schemas equal to the Rust payload types, and the CLI lists `eidovra draw stroke`. Zero differences in the generated schema comparison.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [mcp_tool_list(), cli_command_list(), rust_payload_types(["StrokeInput"])].
do := [compare_generated_schema(tool("draw.stroke"), "StrokeInput"), compare_generated_schema(tool("draw.preview"), "StrokeInput")].
expect := [tool_listed("draw.stroke"), tool_listed("draw.preview"), cli_listed("eidovra draw stroke"), schema_differences == 0].
```

### REQ-ASE-047 — Determinism across platforms

- **Statement:** A stroke produces bit-identical results on native x86-64, native aarch64 and wasm32.
- **Priority:** must

#### AC-ASE-047.1 — Cross-platform golden agreed with the reference machine

- **Criterion:** A fixed suite of 50 strokes (covering every stroke tool with each option set) produces, on native x86-64, native aarch64 and wasm32, output hashes (BLAKE3 of the canonical pixel bytes) equal to the hashes that Noema's reference machine computes from the same Noema definitions (ADR-0015). The emitted Rust core is the code under test; agreement with the reference machine is the primary evidence and the three-target equality is the regression check. Zero mismatches.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("stroke-golden-suite", 50), targets([native_x86_64, native_aarch64, wasm32]), hash("BLAKE3", canonical_pixel_bytes)].
reference := noema_reference_machine("ADR-0015").
expect := [output_hash(native_x86_64) == reference_hash, output_hash(native_aarch64) == reference_hash, output_hash(wasm32) == reference_hash, mismatches == 0].
```


## 10. Testing requirements

### TEST-ASE-001 — Verification of INV-ASE-001, AC-ASE-002.1, AC-ASE-047.1

- **Verifies:** INV-ASE-001, AC-ASE-002.1, AC-ASE-047.1
- **Method:** conformance run of the emitted Rust core on the three platform targets against Noema's reference machine, using the 50-stroke golden suite of AC-ASE-047.1 (BLAKE3 of canonical pixel bytes), plus the replay of AC-ASE-002.1.

### TEST-ASE-002 — Verification of AC-ASE-002.2, AC-ASE-002.3

- **Verifies:** AC-ASE-002.2, AC-ASE-002.3
- **Method:** round-trip over 10,000 generated payloads; one unit test of a stroke with the Ellipse tool (`err:draw.not_supported`).

### TEST-ASE-003 — Verification of AC-ASE-003.1, AC-ASE-003.3

- **Verifies:** AC-ASE-003.1, AC-ASE-003.3, AC-ASE-003.5
- **Method:** unit tests for each invalid-point case, for the phase, eraser and tilt cases of §2 rules 7 to 9, and for the empty payload.

### TEST-ASE-004 — Verification of AC-ASE-003.2, AC-ASE-003.4

- **Verifies:** AC-ASE-003.2, AC-ASE-003.4
- **Method:** property test with fixed seeds, including the element-attribute check of §4 step 6.

### TEST-ASE-005 — Verification of AC-ASE-004.1, AC-ASE-004.2, INV-ASE-005

- **Verifies:** AC-ASE-004.1, AC-ASE-004.2, INV-ASE-005
- **Method:** round-trip of 1,000 strokes; unit tests for missing targets and absent cels.

### TEST-ASE-006 — Verification of AC-ASE-042.1, INV-ASE-004, AC-ASE-040.1, AC-ASE-040.2, AC-ASE-040.3

- **Verifies:** AC-ASE-042.1, INV-ASE-004, AC-ASE-040.1, AC-ASE-040.2, AC-ASE-040.3
- **Method:** property comparison of preview and execute; property tests of hidden, linked and absent cels.

### TEST-ASE-007 — Verification of INV-ASE-003

- **Verifies:** INV-ASE-003
- **Method:** property test that changed pixels lie in the clip region for random masks and cel bounds.

### TEST-ASE-008 — Verification of AC-ASE-043.1, AC-ASE-043.2, AC-ASE-043.3

- **Verifies:** AC-ASE-043.1, AC-ASE-043.2, AC-ASE-043.3
- **Method:** unit tests for each limit, the request-size boundary and the preview size bound.

### TEST-ASE-009 — Verification of AC-ASE-044.1

- **Verifies:** AC-ASE-044.1
- **Method:** mcp-contract comparison.

### TEST-ASE-010 — Verification of INV-ASE-002, AC-ASE-050.1, AC-ASE-050.2

- **Verifies:** INV-ASE-002, AC-ASE-050.1, AC-ASE-050.2
- **Method:** property test that varies session settings with the payload fixed; unit tests of the validation rules; integration test of the seed origin.

### TEST-ASE-074 — Verification of AC-ASE-040.4

- **Verifies:** AC-ASE-040.4
- **Method:** property test comparing the `Override` and `Cel` outputs of the same random strokes (§4.2).

### TEST-ASE-049 — Verification of AC-ASE-039.1, AC-ASE-039.2

- **Verifies:** AC-ASE-039.1, AC-ASE-039.2
- **Method:** perf-regression run on HW-A with the reference harness (ADR-1059, once per stack); median of three runs (ADR-1052).

## Generated cases of the criteria

The record types below are the cases that the generators of this file's criteria produce. They are verification inputs, not part of the product model; a criterion draws the parts of a case with the accessors named here.

### type:AsePointFault

- **Owner:** ASE

The five faults of a stroke sample that make a payload invalid (`AC-ASE-003.1`): a `NaN`, an infinity, a coordinate outside `[-65536.0, 65536.0]`, a pressure outside `[0.0, 1.0]`, a `t_us` lower than its predecessor.

```rust
pub enum AsePointFault { NotANumber, Infinite, CoordinateOutOfRange, PressureOutOfRange, TimeRegressed }
```

