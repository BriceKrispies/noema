# Reference scenarios: SCN-04 Traditional pixel art, requirements, tests and traceability

This file continues [SCN-04-traditional-pixel-art.md](SCN-04-traditional-pixel-art.md), which holds the definition of `SCN-04` (its fields, the fixed identifiers and the steps). The requirements below are this scenario's end-to-end obligations. Each acceptance criterion is exact (`Class: exact`): the scenario has no tolerance, because the pixel pipeline of the sprite editor is integer and the export is deterministic (REQ-ASE-610).

Golden files of this scenario are written under `crates/eidovra-conformance/goldens/scn-04/`, and their manifest entries (`type:GoldenManifestEntry`, VER) go in `crates/eidovra-conformance/goldens/manifest.bin`. Each entry names the file and its BLAKE3 digest (ADR-1103). The digests are recorded when the golden is blessed. The goldens are:

| Golden file | Content | Used by |
|---|---|---|
| `scn-04/cel-l2-f1-step20.golden` | Canonical record of the pixels of `cel(L2,F1)` after step 20 | AC-SCN-401.4 |
| `scn-04/canvas-f1-step20.golden` | Canonical composite of frame 1 (L1 and L2) at 1:1 after step 20 | AC-SCN-401.4, AC-SCN-402.2 |
| `scn-04/canvas-f2-step34.golden` | Canonical composite of frame 2 (L1 and L2) after step 34 | AC-SCN-406.2 |
| `scn-04/sheet.png` | Bytes of the sheet PNG written by step 36 | AC-SCN-408.3, AC-SCN-408.4 |
| `scn-04/sheet.json` | Bytes of the sheet JSON written by step 36 | AC-SCN-408.3, AC-SCN-408.4 |
| `scn-04/recorded-run.golden` | Canonical record of the final project content hash, revision head and sheet output hashes of the recorded run after step 37 | AC-SCN-409.2 |

The sheet PNG is compared as bytes because it is the exported product, not a viewport preview. ADR-1103 covers previews only.

## Requirements

### REQ-SCN-400 — The sprite is made by manual commands only

- **Statement:** Steps 1 to 37 create the sprite, its palette, its layers, its cels, its frames, its tag and its selections by manual editing and sprite-structure commands. No generator, scene or asset command is issued, and the document holds no generator instance, scene or asset when the scenario ends.
- **Priority:** must

#### AC-SCN-400.1 — No synthesis command and no generated content

- **Criterion:** The command log of a run of steps 1 to 37 contains no entry whose command namespace is `generator`, `scene` or `asset`. After step 37, the document has zero generator instances, zero scenes and zero assets.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 37)].
expect := [array.any(array.map(command_log(), command_namespace), equals("generator")) == false,
    array.any(array.map(command_log(), command_namespace), equals("scene")) == false,
    array.any(array.map(command_log(), command_namespace), equals("asset")) == false,
    map.size(generators(document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"))) == 0,
    map.size(scenes(document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"))) == 0,
    map.size(assets(document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"))) == 0].
```

#### AC-SCN-400.2 — Fixed identifiers are allocated as stated

- **Criterion:** After steps 1 to 4, the project, document, sprite, L1 and F1 identifiers returned by the core equal the identifiers that the recorded run log binds to the names of the table of SCN-04: `prj_01HZZ4PX7T2K9M5QWB8RNV3D6G`, `doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC`, `spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD`, `lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE` and `frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG`. The replica of every envelope is 1 and the counter of replica 1 starts at 0.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 4)].
expect := [project(step_result(1)) == "prj_01HZZ4PX7T2K9M5QWB8RNV3D6G",
    document(step_result(2)) == "doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC",
    sprite(step_result(3)) == "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD",
    layer(step_result(3)) == Some("lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE"),
    frame(step_result(3)) == Some("frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG"),
    array.all(array.map(command_log(), envelope_replica), equals(1)),
    at(0, id_counter(1)) == 0].
```

#### AC-SCN-400.3 — Later identifiers are returned as stated

- **Criterion:** After step 17, the `LayerReceipt` of `cmd:layer.create` names L2 as `lay_01HZZ4Q4D8J3AR6XQ1VK5YP9TF`. After step 25, the `FrameReceipt` of `cmd:frame.create` names F2 as `frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH` in `created`. The cel identifiers that the core returns in steps 4, 18 and 27 are the identifiers `qry:cel.list` reports for cel(L1,F1), cel(L2,F1) and cel(L1,F2), and every later payload that names a cel uses the identifier returned for it (REQ-SCN-400).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 27)].
expect := [layer(step_result(17)) == "lay_01HZZ4Q4D8J3AR6XQ1VK5YP9TF",
    array.any(created(step_result(25)), equals("frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH")),
    step_result(4) == id(array.at(qry:cel.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Some("lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE"), Some("frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG")), 0)),
    step_result(18) == id(array.at(qry:cel.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Some("lay_01HZZ4Q4D8J3AR6XQ1VK5YP9TF"), Some("frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG")), 0)),
    step_result(27) == id(array.at(qry:cel.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Some("lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE"), Some("frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH")), 0))].
```

### REQ-SCN-401 — Brush strokes and fills write exact pixels

- **Statement:** Each stroke and each fill writes exactly the pixels its rule defines, with the brush of the step, and each drawing command is one undo step.
- **Priority:** must

#### AC-SCN-401.1 — The outline is the perimeter of the body

- **Criterion:** After step 11, the cel `(L1,F1)` has exactly 60 distinct pixels with index 1, and they are the cells of the perimeter of `x` 8 to 23 and `y` 8 to 23. Every other cell of that cel is index 0.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 11)].
expect := [array.len(cel.cells_with_index(cel("L1", "F1"), 1)) == 60,
    cel.cells_with_index(cel("L1", "F1"), 1) == rect_perimeter(8, 8, 23, 23),
    array.len(cel.cells_without_index(cel("L1", "F1"), 0)) == 60].
```

#### AC-SCN-401.2 — The interior fill is the transparent interior

- **Criterion:** After step 13, the cel `(L1,F1)` has exactly 196 pixels with index 2, and they are the cells `x` 9 to 22 and `y` 9 to 22. The 60 outline cells keep index 1. Every other cell keeps index 0.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 13)].
expect := [array.len(cel.cells_with_index(cel("L1", "F1"), 2)) == 196,
    cel.cells_with_index(cel("L1", "F1"), 2) == rect_cells(9, 9, 22, 22),
    array.len(cel.cells_with_index(cel("L1", "F1"), 1)) == 60,
    cel.cells_with_index(cel("L1", "F1"), 1) == rect_perimeter(8, 8, 23, 23),
    array.len(cel.cells_without_index(cel("L1", "F1"), 0)) == 60 + 196].
```

#### AC-SCN-401.3 — One drawing command is one undo step

- **Criterion:** The history length increases by exactly one after each of steps 11, 13, 14, 15, 16, 20 and 29. The entry of each drawing step restores the cel bytes of the cel it changed, with no other cel changed (REQ-ASE-004, REQ-ASE-049). Steps 14 and 16 change no cel, and their entries restore the previous `MaskState` (`selection/commands.md`, Undo lines).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 10),
    run_steps("SCN-04", 11, 11),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 12, 12),
    run_steps("SCN-04", 13, 13),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 14, 14),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 15, 15),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 16, 16),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 17, 19),
    run_steps("SCN-04", 20, 20),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    run_steps("SCN-04", 21, 28),
    run_steps("SCN-04", 29, 29),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")].
expect := [at(2, history.length()) == at(1, history.length()) + 1,
    at(3, cel.bytes(cel("L1", "F1"))) == at(1, cel.bytes(cel("L1", "F1"))),
    at(2, cel.bytes_except([cel("L1", "F1")])) == at(1, cel.bytes_except([cel("L1", "F1")])),
    at(6, history.length()) == at(5, history.length()) + 1,
    at(7, cel.bytes(cel("L1", "F1"))) == at(5, cel.bytes(cel("L1", "F1"))),
    at(6, cel.bytes_except([cel("L1", "F1")])) == at(5, cel.bytes_except([cel("L1", "F1")])),
    at(9, history.length()) == at(8, history.length()) + 1,
    at(9, cel.bytes_except([])) == at(8, cel.bytes_except([])),
    at(10, mask.state()) == at(8, mask.state()),
    at(12, history.length()) == at(11, history.length()) + 1,
    at(13, cel.bytes(cel("L1", "F1"))) == at(11, cel.bytes(cel("L1", "F1"))),
    at(12, cel.bytes_except([cel("L1", "F1")])) == at(11, cel.bytes_except([cel("L1", "F1")])),
    at(15, history.length()) == at(14, history.length()) + 1,
    at(15, cel.bytes_except([])) == at(14, cel.bytes_except([])),
    at(16, mask.state()) == at(14, mask.state()),
    at(19, history.length()) == at(18, history.length()) + 1,
    at(20, cel.bytes(cel("L2", "F1"))) == at(18, cel.bytes(cel("L2", "F1"))),
    at(19, cel.bytes_except([cel("L2", "F1")])) == at(18, cel.bytes_except([cel("L2", "F1")])),
    at(23, history.length()) == at(22, history.length()) + 1,
    at(24, cel.bytes(cel("L1", "F2"))) == at(22, cel.bytes(cel("L1", "F2"))),
    at(23, cel.bytes_except([cel("L1", "F2")])) == at(22, cel.bytes_except([cel("L1", "F2")]))].
```

#### AC-SCN-401.4 — The shading stroke matches its golden

- **Criterion:** After step 20, `cel(L2,F1)` has index 3 on exactly the 18 cells `x` 12 to 20 and `y` 26 to 27, which are the four-offset square footprints of brush 2 at the centres `(12,26)` to `(19,26)` (`brushes.md` §3.2, `stroke-model.md` §4 step 6), and every other cell is index 0. The pixels of `cel(L2,F1)` equal the canonical record `scn-04/cel-l2-f1-step20.golden`, and the composite of frame 1 equals `scn-04/canvas-f1-step20.golden`. Both digests are the ones recorded in the manifest.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 20)].
golden := [golden("scn-04/cel-l2-f1-step20.golden"), golden("scn-04/canvas-f1-step20.golden")].
tolerance := exact.
expect := [cel.cells_with_index(cel("L2", "F1"), 3) == rect_cells(12, 26, 20, 27),
    array.len(cel.cells_with_index(cel("L2", "F1"), 3)) == 18,
    stroke.centre_path(pointer_samples(step_payload("SCN-04", 20, 1))) == [(12, 26), (13, 26), (14, 26), (15, 26), (16, 26), (17, 26), (18, 26), (19, 26)],
    brush.stamped_cells(Square(), 2, [(12, 26), (13, 26), (14, 26), (15, 26), (16, 26), (17, 26), (18, 26), (19, 26)]) == rect_cells(12, 26, 20, 27),
    array.len(cel.cells_without_index(cel("L2", "F1"), 0)) == 18,
    bytes_equal(cel.bytes(cel("L2", "F1")), golden("scn-04/cel-l2-f1-step20.golden")),
    bytes_equal(frame.composite("frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG"), golden("scn-04/canvas-f1-step20.golden")),
    blake3(golden("scn-04/cel-l2-f1-step20.golden")) == manifest_digest("scn-04/cel-l2-f1-step20.golden"),
    blake3(golden("scn-04/canvas-f1-step20.golden")) == manifest_digest("scn-04/canvas-f1-step20.golden")].
```

### REQ-SCN-402 — Selections clip edits, and the palette keeps its indices

- **Statement:** A selection limits the fill to the selected pixels. The palette commands change entries in place and never move an index.
- **Priority:** must

#### AC-SCN-402.1 — The rectangle selection holds 64 pixels

- **Criterion:** After step 14, `qry:mask.get` for the sprite returns `MaskInfo` with `pixel_count` 64 and `bounds` covering `x` 10 to 17 and `y` 10 to 17 (`selection/commands.md`, type:MaskInfo), and the selected pixels are `x` 10 to 17 and `y` 10 to 17.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 14),
    qry:mask.get("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD")].
expect := [pixel_count(result(2)) == 64,
    bounds(result(2)) == Some(RasterRect(10, 10, 8, 8)),
    mask.selected_cells("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD") == rect_cells(10, 10, 17, 17)].
```

#### AC-SCN-402.2 — The fill is clipped to the selection

- **Criterion:** After step 15, `qry:palette.usage` for the sprite returns `pixels` 60 for index 1, 132 for index 2 and 64 for index 3. Exactly the 64 selected pixels changed, and no cell outside `x` 10 to 17 and `y` 10 to 17 changed (REQ-ASE-212).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 14),
    run_steps("SCN-04", 15, 15),
    qry:palette.usage(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"))].
expect := [array.at(pixels(result(3)), 1) == 60,
    array.at(pixels(result(3)), 2) == 132,
    array.at(pixels(result(3)), 3) == 64,
    array.len(cel.changed_cells(at(1, cel.bytes(cel("L1", "F1"))), at(2, cel.bytes(cel("L1", "F1"))))) == 64,
    cel.changed_cells(at(1, cel.bytes(cel("L1", "F1"))), at(2, cel.bytes(cel("L1", "F1")))) == rect_cells(10, 10, 17, 17),
    at(2, cel.bytes_except([cel("L1", "F1")])) == at(1, cel.bytes_except([cel("L1", "F1")]))].
```

#### AC-SCN-402.3 — The palette has five entries with the stated colours

- **Criterion:** After steps 5 to 7, the sprite palette has indices 0 to 4. Index 1 is `Rgba8 { r: 27, g: 27, b: 47, a: 255 }`, index 2 is `{ r: 232, g: 192, b: 125, a: 255 }`, index 3 is `{ r: 58, g: 125, b: 68, a: 255 }` and index 4 is `{ r: 244, g: 236, b: 210, a: 255 }`. Each `cmd:palette.edit` and `cmd:palette.add` returns no index map other than the identity.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 4),
    cmd:palette.resize(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"), 4),
    cmd:palette.edit(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"), 1, Rgba8(27, 27, 47, 255), None()),
    cmd:palette.edit(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"), 2, Rgba8(232, 192, 125, 255), None()),
    cmd:palette.edit(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"), 3, Rgba8(58, 125, 68, 255), None()),
    cmd:palette.add(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"), None(), Rgba8(244, 236, 210, 255), Some("highlight")),
    qry:palette.get(Sprite("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"))].
expect := [array.len(entries(result(7))) == 5,
    rgba(array.at(entries(result(7)), 1)) == Rgba8(27, 27, 47, 255),
    rgba(array.at(entries(result(7)), 2)) == Rgba8(232, 192, 125, 255),
    rgba(array.at(entries(result(7)), 3)) == Rgba8(58, 125, 68, 255),
    rgba(array.at(entries(result(7)), 4)) == Rgba8(244, 236, 210, 255),
    (palette_index_map(result(3)) == None() or palette_index_map(result(3)) == Some(palette.identity_map(4))),
    (palette_index_map(result(4)) == None() or palette_index_map(result(4)) == Some(palette.identity_map(4))),
    (palette_index_map(result(5)) == None() or palette_index_map(result(5)) == Some(palette.identity_map(4))),
    (palette_index_map(result(6)) == None() or palette_index_map(result(6)) == Some(palette.identity_map(4)))].
```

#### AC-SCN-402.4 — Deselect empties the selection

- **Criterion:** After step 16, `qry:mask.get` for the sprite returns `MaskInfo` with `pixel_count` 0 and `bounds` None, no pixel changed in step 16, and the history length increased by exactly one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 15)].
do := [cmd:mask.deselect("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"),
    qry:mask.get("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD")].
expect := [pixel_count(result(2)) == 0,
    bounds(result(2)) == None(),
    at(1, cel.bytes_except([])) == at(0, cel.bytes_except([])),
    at(1, history.length()) == at(0, history.length()) + 1].
```

### REQ-SCN-403 — Layers and locks

- **Statement:** A layer created above another is ordered above it. A locked layer refuses every paint command and keeps its pixels.
- **Priority:** must

#### AC-SCN-403.1 — The new layer is placed above L1

- **Criterion:** After step 17, the `LayerReceipt` of `cmd:layer.create` is `{ layer: L2, parent: null, index_in_parent: 1 }`, and `qry:layer.tree` for the sprite lists L1 at index 0 and L2 at index 1 (REQ-ASE-410).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 16)].
do := [step_call("SCN-04", 17, 1),
    qry:layer.tree("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD")].
expect := [layer(result(1)) == "lay_01HZZ4Q4D8J3AR6XQ1VK5YP9TF",
    parent(result(1)) == None(),
    index_in_parent(result(1)) == 1,
    id(array.at(result(2), 0)) == "lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE",
    id(array.at(result(2), 1)) == "lay_01HZZ4Q4D8J3AR6XQ1VK5YP9TF"].
```

#### AC-SCN-403.2 — A locked layer refuses a stroke and keeps its pixels

- **Criterion:** After step 21, with L1 locked, the stroke of step 22 returns `err:draw.layer_locked`. The content hash of `cel(L1,F1)` is equal before and after step 22, and the history length is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 21)].
do := [step_call("SCN-04", 22, 1)].
expect := [result(1) == Err("draw.layer_locked"),
    at(0, content_hash(cel("L1", "F1"))) == at(1, content_hash(cel("L1", "F1"))),
    at(1, history.length()) == at(0, history.length())].
```

#### AC-SCN-403.3 — Unlocking restores painting

- **Criterion:** After step 23, the `LayerReceipt` of L1 has `locked` false. A stroke on L1 then succeeds with the same payload as step 22.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 22)].
do := [step_call("SCN-04", 23, 1),
    step_call("SCN-04", 22, 1)].
expect := [locked(flags(qry:layer.get("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", "lay_01HZZ4Q3C7H2ZQ5WP9TK4XN8SE"))) == false,
    is_ok(result(2))].
```

### REQ-SCN-404 — Frames, durations, the tag and playback

- **Statement:** Frame durations are the stored values. Playback is a pure function of the clock values passed in. A tag names a contiguous range of frames.
- **Priority:** must

#### AC-SCN-404.1 — Durations are 100 and 120 milliseconds

- **Criterion:** After step 26, `qry:frame.list` reports F1 with 100 ms and F2 with 120 ms (REQ-ASE-446 for the durations), and the sprite's frame count is 2 after step 25 (REQ-ASE-440 for the insertion).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 25),
    qry:frame.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"),
    run_steps("SCN-04", 26, 26),
    qry:frame.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD")].
expect := [array.len(result(2)) == 2,
    id(array.at(result(4), 0)) == "frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG" and duration_ms(array.at(result(4), 0)) == 100,
    id(array.at(result(4), 1)) == "frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH" and duration_ms(array.at(result(4), 1)) == 120].
```

#### AC-SCN-404.2 — The shown frame follows the cycle

- **Criterion:** With playback started at 1796601600000 (step 31), `qry:frame.playback_at` returns F1 at offset 0 ms, F2 at offset 100 ms and F1 at offset 250 ms, the three offsets that step 32 reads (250 modulo the 220 ms cycle is 30, inside the 100 ms of F1) (REQ-ASE-530, REQ-ASE-531).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 31)].
do := [qry:frame.playback_at("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", SpritePlayback("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Whole(), false, Playing(), 1796601600000, 0), 1796601600000),
    qry:frame.playback_at("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", SpritePlayback("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Whole(), false, Playing(), 1796601600000, 0), 1796601600100),
    qry:frame.playback_at("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", SpritePlayback("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", Whole(), false, Playing(), 1796601600000, 0), 1796601600250)].
expect := [frame(result(1)) == "frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG",
    frame(result(2)) == "frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH",
    frame(result(3)) == "frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG"].
```

#### AC-SCN-404.3 — The tag covers frames 0 to 1

- **Criterion:** After step 30, `qry:tag.get` for `idle` returns frames 0 to 1, direction Forward and repeat 0 (REQ-ASE-490, REQ-ASE-491).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 29)].
do := [step_call("SCN-04", 30, 1),
    qry:tag.get("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", result(1))].
expect := [name(result(2)) == "idle",
    from_index(result(2)) == 0,
    to_index(result(2)) == 1,
    direction(result(2)) == Forward(),
    repeat(result(2)) == 0].
```

### REQ-SCN-405 — Onion skinning is a view and never edits the document

- **Statement:** Onion settings are session state. The onion overlay is drawn from frames that are not changed, and it is never written into a cel.
- **Priority:** must

#### AC-SCN-405.1 — Turning onion on leaves the document unchanged

- **Criterion:** `qry:document.head` for the document is the same before and after step 28 (REQ-ASE-544).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 27)].
do := [qry:document.head("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    step_call("SCN-04", 28, 1),
    qry:document.head("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")].
expect := [result(1) == result(3)].
```

#### AC-SCN-405.2 — The onion plan is F1 only

- **Criterion:** After step 29's `qry:onion.plan` for F2, the plan lists F1 as the only before-frame, with `before` 1 and `after` 0. F1 is drawn at opacity 128 (REQ-ASE-542, REQ-ASE-543).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 28)].
do := [cmd:frame.seek("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH"),
    qry:onion.get(),
    qry:onion.plan("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", "doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC", "frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH", None())].
expect := [array.map(result(3), frame) == ["frm_01HZZ4Q5E9K4BS7YR2WM6ZQ1VG"],
    array.map(result(3), role) == [Before()],
    before(result(2)) == 1,
    after(result(2)) == 0,
    opacity(array.at(result(3), 0)) == 128].
```

#### AC-SCN-405.3 — The overlay is not stored

- **Criterion:** After step 29, `cel(L1,F2)` has exactly 10 non-transparent pixels, `x` 11 to 20 at `y` 16, all index 1. No pixel of F1 appears in `cel(L1,F2)`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 29)].
expect := [array.len(cel.cells_without_index(cel("L1", "F2"), 0)) == 10,
    cel.cells_without_index(cel("L1", "F2"), 0) == rect_cells(11, 16, 20, 16),
    cel.cells_with_index(cel("L1", "F2"), 1) == rect_cells(11, 16, 20, 16),
    cel.shared_pixels(cel("L1", "F2"), cel("L1", "F1")) == [],
    cel.shared_pixels(cel("L1", "F2"), cel("L2", "F1")) == []].
```

### REQ-SCN-406 — Undo and redo restore the exact content

- **Statement:** Undo restores the cel bytes of the step it reverses, and redo restores the bytes after that step.
- **Priority:** must

#### AC-SCN-406.1 — Undo restores the empty cel

- **Criterion:** After the second undo of step 34, which reverses the tag creation of step 30 and then the stroke of step 29, the content hash of `cel(L1,F2)` equals the hash of an empty 32 by 32 cel.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 33)].
do := [cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")].
expect := [at(1, content_hash(cel("L1", "F2"))) == at(0, content_hash(cel("L1", "F2"))),
    at(1, array.len(qry:tag.list("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD"))) == 0,
    content_hash(cel("L1", "F2")) == content_hash(empty_cel(32, 32))].
```

#### AC-SCN-406.2 — Redo restores the stroke

- **Criterion:** After the second redo of step 34, the composite of frame 2 equals `scn-04/canvas-f2-step34.golden`, and the content hash of `cel(L1,F2)` equals the hash recorded after step 29.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 29),
    run_steps("SCN-04", 30, 33),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.undo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    cmd:history.redo("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")].
golden := golden("scn-04/canvas-f2-step34.golden").
tolerance := exact.
expect := [bytes_equal(at(6, frame.composite("frm_01HZZ4Q6F1M5CT8ZS3XM7AR2VH")), golden("scn-04/canvas-f2-step34.golden")),
    at(6, content_hash(cel("L1", "F2"))) == at(1, content_hash(cel("L1", "F2"))),
    blake3(golden("scn-04/canvas-f2-step34.golden")) == manifest_digest("scn-04/canvas-f2-step34.golden")].
```

### REQ-SCN-407 — Saving needs a location, and save_as sets it

- **Statement:** A project with no location refuses a plain save. Saving to a chosen location binds the project and records the saved heads.
- **Priority:** must

#### AC-SCN-407.1 — The first save is refused and changes nothing

- **Criterion:** The `cmd:project.save` of step 35 returns `err:project.no_location`, and the project, the document and the history are equal before and after the refused command (REQ-PER-052).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 34), project_has_no_location()].
do := [cmd:project.save("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G")].
expect := [result(1) == Err("project.no_location"),
    at(0, project_value("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G")) == at(1, project_value("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G")),
    at(0, document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")) == at(1, document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")),
    at(0, qry:history.list("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")) == at(1, qry:history.list("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"))].
```

#### AC-SCN-407.2 — save_as binds the project

- **Criterion:** After `cmd:project.save_as` of step 35, `qry:project.get` shows the chosen location, and the saved heads of the binding equal the current heads (REQ-PER-053).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 34), project_has_no_location()].
do := [cmd:project.save_as("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G", chosen_location(), Pack(), false),
    qry:project.get("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G")].
expect := [location(result(2)) == Some(chosen_location()),
    saved_heads(store_binding("prj_01HZZ4PX7T2K9M5QWB8RNV3D6G")) == heads(document_value("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"))].
```

### REQ-SCN-408 — The sprite sheet is a horizontal strip with exact data

- **Statement:** The sheet export lays out the frames side by side, writes a PNG and a JSON data file, and leaves the document unchanged.
- **Priority:** must

#### AC-SCN-408.1 — The strip is 64 by 32 with two cells

- **Criterion:** The sheet PNG is 64 pixels wide and 32 pixels high. The cell of F1 is at `x` 0, `y` 0, 32 by 32, and the cell of F2 is at `x` 32, `y` 0, 32 by 32 (REQ-ASE-650, REQ-ASE-651).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 35)].
do := [step_call("SCN-04", 36, 1),
    qry:sheet.plan("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", field(step_payload("SCN-04", 36, 1), "options"), "traditional_pixel_art")].
expect := [sheet.png_width(result(1)) == 64,
    sheet.png_height(result(1)) == 32,
    cell(array.at(cells(array.at(result(2), 0)), 0)) == RasterRect(0, 0, 32, 32),
    cell(array.at(cells(array.at(result(2), 0)), 1)) == RasterRect(32, 0, 32, 32),
    width(array.at(result(2), 0)) == 64,
    height(array.at(result(2), 0)) == 32].
```

#### AC-SCN-408.2 — The JSON lists frames, durations and the tag

- **Criterion:** The JSON data file follows REQ-ASE-669 and lists both frames with durations 100 and 120 ms, and the tag `idle` from frame 0 to frame 1. The tag `repeat` is not written, because it is 0 (REQ-ASE-669, REQ-ASE-670).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-04", 35)].
do := [step_call("SCN-04", 36, 1),
    qry:sheet.plan("spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD", field(step_payload("SCN-04", 36, 1), "options"), "traditional_pixel_art")].
expect := [sheet.json_text(result(1)) == sheet.json_of_plan(array.at(result(2), 0)),
    sheet.json_frame_durations(result(1)) == [100, 120],
    sheet.json_tags(result(1)) == [("idle", 0, 1)],
    sheet.json_tag_has_key(result(1), "idle", "repeat") == false].
```

#### AC-SCN-408.3 — The files match the goldens

- **Criterion:** The sheet is written to the chosen folder as `traditional_pixel_art.png` and `traditional_pixel_art.json`. The bytes of the sheet PNG equal `scn-04/sheet.png`, and the bytes of the JSON equal `scn-04/sheet.json`. Both digests are the ones recorded in the manifest.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-04", 35), fs.exists(fs.chosen_folder())].
do := [step_call("SCN-04", 36, 1),
    cmd:export.write(request_hash(result(1)), Directory(fs.chosen_folder_token()), false)].
golden := [golden("scn-04/sheet.png"), golden("scn-04/sheet.json")].
tolerance := exact.
expect := [fs.file_names(fs.chosen_folder()) == ["traditional_pixel_art.json", "traditional_pixel_art.png"],
    bytes_equal(fs.read_bytes(fs.chosen_folder(), "traditional_pixel_art.png"), golden("scn-04/sheet.png")),
    bytes_equal(fs.read_bytes(fs.chosen_folder(), "traditional_pixel_art.json"), golden("scn-04/sheet.json")),
    blake3(golden("scn-04/sheet.png")) == manifest_digest("scn-04/sheet.png"),
    blake3(golden("scn-04/sheet.json")) == manifest_digest("scn-04/sheet.json")].
```

#### AC-SCN-408.4 — Export is deterministic and leaves the document unchanged

- **Criterion:** Two exports of the same sprite with the same options, each to an empty folder, write byte-identical PNG and JSON files (REQ-ASE-610). The document head after the export of step 36 equals HEAD35, the head read after step 35 (REQ-ASE-668).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-04", 35), fs.is_empty(fs.folder(1)), fs.is_empty(fs.folder(2))].
do := [qry:document.head("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC"),
    step_call("SCN-04", 36, 1),
    cmd:export.write(request_hash(result(2)), Directory(fs.folder_token(1)), false),
    step_call("SCN-04", 36, 1),
    cmd:export.write(request_hash(result(4)), Directory(fs.folder_token(2)), false),
    qry:document.head("doc_01HZZ4Q1A9F3WN6TK2XR8VB5MC")].
expect := [bytes_equal(fs.read_bytes(fs.folder(1), "traditional_pixel_art.png"), fs.read_bytes(fs.folder(2), "traditional_pixel_art.png")),
    bytes_equal(fs.read_bytes(fs.folder(1), "traditional_pixel_art.json"), fs.read_bytes(fs.folder(2), "traditional_pixel_art.json")),
    result(6) == result(1)].
```

### REQ-SCN-409 — Every failure row refuses cleanly, and the whole run replays

- **Statement:** Each failure that this run reaches returns the stated `err:` code and leaves the state unchanged. The failure cells that this run does not reach are not claimed by this requirement. The whole command log replays to the same final state.
- **Priority:** must

#### AC-SCN-409.1 — Each refused command leaves the state unchanged

- **Criterion:** For each of the two failures this run reaches, step 22 (`cmd:draw.stroke` on the locked L1, `err:draw.layer_locked`, with the payload of step 22 in SCN-04-traditional-pixel-art-3.md) and step 35 (`cmd:project.save` before a location exists, `err:project.no_location`), applying the failing command to the state before it returns the stated code, and the state hash after the refusal equals the state hash before it (contracts §4).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scn-04", 21)].
do := [click("ui:panel.timeline"),
    drag("ui:panel.viewport", (2, 2), (4, 2)),
    run_steps("SCN-04", 23, 34),
    click("ui:menu.file.save")].
expect := [sent_command(2) == "draw.stroke",
    sent_payload(2) == step_payload("SCN-04", 22, 1),
    command_result(2) == Err("draw.layer_locked"),
    at(1, state_hash()) == at(2, state_hash()),
    sent_command(4) == "project.save",
    command_result(4) == Err("project.no_location"),
    at(3, state_hash()) == at(4, state_hash())].
```

#### AC-SCN-409.2 — The command log replays to the same final state

- **Criterion:** Applying the commands of steps 1 to 37, in order, to the empty project gives a final `AppState` project content hash, revision head and sheet output hashes equal to those of the recorded run. The recorded values are the fields `project_content_hash`, `revision_head` and `sheet_output_hashes` of the golden record `scn-04/recorded-run.golden`, whose digest is in the manifest `crates/eidovra-conformance/goldens/manifest.bin`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-04", 0)].
do := [run_steps("SCN-04", 1, 37)].
expect := [project_content_hash() == recorded("project_content_hash"),
    revision_head() == recorded("revision_head"),
    sheet_output_hashes() == recorded("sheet_output_hashes")].
```

#### AC-SCN-409.3 — Every JSON payload uses the wire spelling of variant keys

- **Criterion:** Parsing every JSON payload of SCN-01 to SCN-06 (the fenced json blocks and the inline command payloads of the step tables), every key of a one-key object that encodes an enum variant, such as `cel`, `indexed`, `rgba`, `built_in` and `source`, matches the regular expression `^[a-z][a-z0-9_]*$`, which is the snake_case form that serialization section 6 requires. The count of keys matching `^[A-Z]` in those payloads is 0. The scenario payloads of SCN-04 write the target as `{"cel":{...}}` and the colour as `{"indexed":N}`, the same spelling SCN-06 uses for the same variants.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, scn.json_payload,
        holds(array.all(json.one_key_variant_keys(P), K => regex.matches(K, "^[a-z][a-z0-9_]*$"))
              and array.count(json.all_keys(P), K => regex.matches(K, "^[A-Z]")) == 0))
    & holds(json.payload_keys("SCN-04", "target") == ["cel"]
            and json.payload_keys("SCN-04", "colour") == ["indexed"]
            and json.payload_keys("SCN-06", "target") == json.payload_keys("SCN-04", "target")
            and json.payload_keys("SCN-06", "colour") == json.payload_keys("SCN-04", "colour")).
evidence := [static("every fenced json block and every inline command payload of the step tables of SCN-01 to SCN-06"), static("the target and colour payload keys of SCN-04 and SCN-06")].
```

## Tests

### TEST-SCN-400 — Replay of the whole run

- **Verifies:** AC-SCN-400.1, AC-SCN-400.2, AC-SCN-400.3, AC-SCN-409.2, AC-SCN-409.3
- **Method:** replay. The run is recorded once with the envelopes of steps 1 to 37. Replay applies the log to the empty project and asserts the identifiers, the command namespaces and the final hashes. A separate static analysis (the `formal` block of AC-SCN-409.3, verification static-analysis) parses every JSON payload of SCN-01 to SCN-06 and checks the variant key spelling; it is not part of the replay.

### TEST-SCN-401 — Pixel assertions after the drawing steps

- **Verifies:** AC-SCN-401.1, AC-SCN-401.2, AC-SCN-401.3, AC-SCN-402.1, AC-SCN-402.2, AC-SCN-402.4
- **Method:** integration. After steps 11, 13, 14, 15 and 16, the test reads the cels and the palette usage through the queries and compares them with the counts stated in the criteria.

### TEST-SCN-402 — Golden images of the shading and the frame composites

- **Verifies:** AC-SCN-401.4, AC-SCN-406.2
- **Method:** golden-image. The composites and cel records of `scn-04/` are compared with the manifest digests as canonical GoldenRecord bytes (VER, golden-snapshot-subjective.md). Exact comparison, no tolerance.

### TEST-SCN-403 — Layers, frames, tag and playback

- **Verifies:** AC-SCN-402.3, AC-SCN-403.1, AC-SCN-403.2, AC-SCN-403.3, AC-SCN-404.1, AC-SCN-404.2, AC-SCN-404.3
- **Method:** integration. The test runs steps 5 to 7 and 17 to 31 and reads back each stated value at the stated clock values.

### TEST-SCN-404 — Onion, undo, redo and save

- **Verifies:** AC-SCN-405.1, AC-SCN-405.2, AC-SCN-405.3, AC-SCN-406.1, AC-SCN-407.1, AC-SCN-407.2
- **Method:** integration. The test checks the onion plan, the cel hashes after undo and redo, and the refused and accepted save.

### TEST-SCN-405 — Sheet export golden and determinism

- **Verifies:** AC-SCN-408.1, AC-SCN-408.2, AC-SCN-408.3, AC-SCN-408.4
- **Method:** golden-image. The export of step 36 is compared with `scn-04/sheet.png` and `scn-04/sheet.json`, and the export is run twice for the determinism check.

### TEST-SCN-406 — Each step is reachable through its interface

- **Verifies:** AC-SCN-409.1
- **Method:** ui-interaction. The test drives each `ui:` element of the steps through the egui test harness (ui-mcp-tests.md) and asserts that the command it sends is the one in the step row.

## Traceability

Each row lists the steps, the canonical commands and queries they send, and the requirements of the areas involved. SCN-04 requirements are in the first column of the last column's list; area requirements are cited by their own identifiers.

| Steps | Commands and queries | Requirements |
|---|---|---|
| 1 | `cmd:project.new`, `qry:project.get`, `qry:project.list` | REQ-SCN-400 (AC 400.2); PER: REQ-PER-050 |
| 2 | `cmd:document.create`, `qry:document.list` | REQ-SCN-400; PER: REQ-PER-059, REQ-PER-032 |
| 3 | `cmd:sprite.create`, `qry:sprite.info` | REQ-SCN-400 (AC 400.2); ASE: REQ-ASE-400, REQ-ASE-401, REQ-ASE-404 |
| 4 | `cmd:cel.create`, `qry:cel.list` | REQ-SCN-400; ASE: REQ-ASE-468, REQ-ASE-412 |
| 5 to 7 | `cmd:palette.resize`, `cmd:palette.edit`, `cmd:palette.add` | REQ-SCN-402 (AC 402.3); RAS: REQ-RAS-020, REQ-RAS-021 |
| 8 and 12 | `cmd:color.set_foreground` | ASE: REQ-ASE-035, REQ-ASE-036; no criterion checks the colour choice itself, the pixel criteria of steps 11, 13 and 15 check its effect |
| 9 | `cmd:brush.set_active` | REQ-SCN-401 (AC 401.1 uses the brush of step 9); ASE: REQ-ASE-045, REQ-ASE-037, REQ-ASE-023, REQ-ASE-024 |
| 19 | `cmd:brush.set_active` | REQ-SCN-401 (AC 401.4 uses the brush of step 19); ASE: REQ-ASE-045, REQ-ASE-037, REQ-ASE-023, REQ-ASE-024 |
| 10 and 24 | `cmd:tool.select`, and `cmd:brush.set_active` in step 24 | ASE: REQ-ASE-037, REQ-ASE-038, REQ-ASE-045 |
| 11 and 20 | `cmd:draw.stroke` | REQ-SCN-401 (AC 401.1, 401.3, 401.4); ASE: REQ-ASE-002, REQ-ASE-004, REQ-ASE-005, REQ-ASE-049 |
| 13 and 15 | `cmd:draw.fill`, `qry:palette.usage` | REQ-SCN-401, REQ-SCN-402; ASE: REQ-ASE-014, REQ-ASE-049, REQ-ASE-051, REQ-ASE-052; RAS: REQ-RAS-022 |
| 14 and 16 | `cmd:mask.select_rect`, `cmd:mask.deselect`, `qry:mask.get` | REQ-SCN-402; ASE: REQ-ASE-200, REQ-ASE-201, REQ-ASE-204, REQ-ASE-207, REQ-ASE-212 |
| 17 | `cmd:layer.create`, `qry:layer.tree` | REQ-SCN-403; ASE: REQ-ASE-410, REQ-ASE-411, REQ-ASE-412 |
| 18 and 27 | `cmd:cel.create` | REQ-SCN-400; ASE: REQ-ASE-468, REQ-ASE-441 |
| 21 to 23 | `cmd:layer.set_properties` | REQ-SCN-403; ASE: REQ-ASE-415, REQ-ASE-416, REQ-ASE-417, REQ-ASE-418 |
| 22 | `cmd:draw.stroke` (refused) | REQ-SCN-403 (AC 403.2); ASE: REQ-ASE-002 |
| 25 | `cmd:frame.create` | REQ-SCN-404; ASE: REQ-ASE-440, REQ-ASE-441 |
| 26 | `cmd:frame.set_duration`, `qry:frame.list` | REQ-SCN-404 (AC 404.1); ASE: REQ-ASE-446, REQ-ASE-440 |
| 28 | `cmd:onion.set` | REQ-SCN-405; ASE: REQ-ASE-540, REQ-ASE-541, REQ-ASE-544 |
| 29 | `cmd:frame.seek`, `qry:onion.plan`, `cmd:draw.stroke` | REQ-SCN-405 (AC 405.2, 405.3); ASE: REQ-ASE-533, REQ-ASE-542, REQ-ASE-543 |
| 30 | `cmd:tag.create`, `qry:tag.get` | REQ-SCN-404 (AC 404.3); ASE: REQ-ASE-490, REQ-ASE-491, REQ-ASE-493 |
| 31 to 33 | `cmd:frame.seek`, `cmd:frame.play`, `qry:frame.playback_at`, `cmd:frame.stop`, `cmd:frame.seek` | REQ-SCN-404 (AC 404.2); ASE: REQ-ASE-530, REQ-ASE-531, REQ-ASE-532, REQ-ASE-533 |
| 34 | `cmd:history.undo`, `cmd:history.redo` | REQ-SCN-406; PER: REQ-PER-040, REQ-PER-041, REQ-PER-046; ASE: REQ-ASE-257 |
| 35 | `cmd:project.save`, `cmd:project.save_as`, `qry:project.get`, `qry:document.head` | REQ-SCN-407; PER: REQ-PER-052, REQ-PER-053 |
| 36 | `cmd:sheet.export`, `cmd:export.compile`, `cmd:export.write` | REQ-SCN-408; ASE: REQ-ASE-650, REQ-ASE-651, REQ-ASE-667, REQ-ASE-668, REQ-ASE-669, REQ-ASE-670, REQ-ASE-682; EXP: REQ-EXP-001, REQ-EXP-002, REQ-EXP-003 |
| 37 | `qry:document.head`, `qry:validate.document` | REQ-SCN-400, REQ-SCN-408 (AC 408.4); ASE: REQ-ASE-668 |
| All | The two failures this run reaches (steps 22 and 35) | REQ-SCN-409 |

## Deficiencies raised

The deficiencies of this scenario are recorded in [spec/reviews/resolutions/r3-scn-04.yaml](../reviews/resolutions/r3-scn-04.yaml) and in [spec/reviews/resolutions/r4-scn-04.yaml](../reviews/resolutions/r4-scn-04.yaml). Open and owned by RAS: the starting palette (DEF-RAS-R3-860). The sheet file names follow `editor/pixel-editor/sheets/index.md` §6.2 (DEF-ASE-R3-861), and the `eff:` identifiers are defined by contracts §5 (DEF-ARCH-R3-862).
