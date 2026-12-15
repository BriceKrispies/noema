# Reference scenarios: SCN-06 Cross-platform workflow, requirements, tests and traceability

This file continues `SCN-06-cross-platform.md`, which holds the definition, the preconditions, the step table and the expected result of SCN-06. The identifiers below are defined here and verify the scenario. Hash names (`H_A`, `H_B`, `CH_A`, `CH_B`, `P_A`, `P_B`) and the fixed identifiers are those of the first file.

The scenario is exact throughout. Platform rendering is compared bit for bit, not within a tolerance, because ADR-0016 makes every stage after the quantization boundary integer arithmetic and platforms/conformance §5 states no tolerance for any fallback. The brief's "rendering within specified tolerances" is therefore met with a tolerance of zero.

## REQ-SCN-601 — A browser copy keeps the native ids, head and history

- **Statement:** When the native project written in steps 1 to 9 is copied into the browser and imported with `KeepIds` (step 12), the browser project keeps every project, document and sprite id of the native host, its head and root equal the native checkpoint, and its undo history is available for undo and redo.
- **Priority:** must

### AC-SCN-601.1 — Ids, head and root after import

- **Criterion:** After step 12 and step 13 of SCN-06, in 100 % of runs: the project id is `prj_0000000000000G000000000001`, the document id is `doc_0000000000000G000000000002`, the sprite id is `spr_0000000000000G000000000004`, `qry:document.head` returns head `rev_5ZECMDDJ6W2TPSE4MPYY2M7YV2` with `saved: null` and `dirty: true` (the unsaved scratch copy of `persistence/import-export.md` §2.1, which writes no `Save` record), and `qry:revision.get` returns `root` equal to `H_A`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 13), qry:document.head("doc_0000000000000G000000000002"), qry:revision.get("rev_5ZECMDDJ6W2TPSE4MPYY2M7YV2")].
expect := [field(step_result(12), "project") == "prj_0000000000000G000000000001", field(step_result(12), "document") == "doc_0000000000000G000000000002", field(step_result(12), "sprite") == "spr_0000000000000G000000000004", field(result(2), "head") == "rev_5ZECMDDJ6W2TPSE4MPYY2M7YV2", field(result(2), "saved") == None(), field(result(2), "dirty") == true, field(result(3), "root") == H_A()].
```

### AC-SCN-601.2 — Undo and redo across the boundary

- **Criterion:** In 100 % of runs, after step 14 the content hash of the `bytes` that `qry:sprite.encode` returns differs from `CH_A`; after step 15 it equals `CH_A`; after the undo of step 25 it equals `CH_A` and after the redo of step 25 it equals `CH_B`.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 25)].
expect := [encoded_hash_after("browser", 14) \== CH_A(), encoded_hash_after("browser", 15) == CH_A(), encoded_hash_after("native", "25.undo") == CH_A(), encoded_hash_after("native", "25.redo") == CH_B()].
```

## REQ-SCN-602 — Domain behaviour is the same on both hosts

- **Statement:** The command envelopes that the desktop and the browser runs record are the same domain behaviour: replayed on the reference machine they produce the same state hash after every step, and the validators report the same result on both hosts.
- **Priority:** must

### AC-SCN-602.1 — Per-hop state hashes equal the conformance record

- **Criterion:** The conformance state hash (ADR-1109, `state_hash` of `s.project`) after step 8 (hop 1), step 18 (hop 2) and step 21 (hop 3) equals the value in the `expected.json` of `c13-cross-host-move` for the same hop, in 100 % of runs on N-WIN and W-CHROME. `c13-cross-host-move` holds one entry per hop (`hop1`, `hop2`, `hop3`), and the hop 3 entry (step 21) holds the same value as the hop 2 entry (step 18).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("c13-cross-host-move", ["hop1", "hop2", "hop3"]), platforms(["N-WIN", "W-CHROME"])].
reference := "c13-cross-host-move/expected.json".
expect := [array.all(["N-WIN", "W-CHROME"], [P] => state_hash(P, 8) == expected_json("c13-cross-host-move", "hop1") and state_hash(P, 18) == expected_json("c13-cross-host-move", "hop2") and state_hash(P, 21) == expected_json("c13-cross-host-move", "hop3")), array.filter(expected_json_keys("c13-cross-host-move"), [K] => K == "hop1" or K == "hop2" or K == "hop3") == ["hop1", "hop2", "hop3"], expected_json("c13-cross-host-move", "hop3") == expected_json("c13-cross-host-move", "hop2")].
```

### AC-SCN-602.2 — Replay of the recorded envelopes and clean validation

- **Criterion:** The envelope log that the desktop and browser runs record replays on the reference machine with a `ReplayVerdict::Match` in 100 % of runs, and `qry:validate.project` (step 12) and `qry:validate.document` (step 22) report no finding in 100 % of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-06", 0), recorded_envelope_logs(["desktop", "browser"])].
do := [replay("desktop", "reference-machine"), replay("browser", "reference-machine"), run_steps("SCN-06", 1, 12), qry:validate.project("prj_0000000000000G000000000001"), run_steps("SCN-06", 13, 22), qry:validate.document("doc_0000000000000G000000000002")].
expect := [result(1) == Match(), result(2) == Match(), array.len(field(result(4), "findings")) == 0, array.len(field(result(6), "findings")) == 0].
```

## REQ-SCN-603 — History follows the stroke, not the checkpoint

- **Statement:** One undo step is one drawing stroke. A checkpoint is a name for a revision and records no undo entry. The undo entries of the two strokes survive the boundary in their order.
- **Priority:** must

### AC-SCN-603.1 — Checkpoints create no undo entry

- **Criterion:** In 100 % of runs, `qry:history.list` for the document returns the same `undo` entries before and after step 6 and before and after step 17.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 5), qry:history.list("doc_0000000000000G000000000002"), run_steps("SCN-06", 6, 6), qry:history.list("doc_0000000000000G000000000002"), run_steps("SCN-06", 7, 16), qry:history.list("doc_0000000000000G000000000002"), run_steps("SCN-06", 17, 17), qry:history.list("doc_0000000000000G000000000002")].
expect := [field(result(2), "undo") == field(result(4), "undo"), field(result(6), "undo") == field(result(8), "undo")].
```

### AC-SCN-603.2 — Stroke entries are listed once each, in order

- **Criterion:** After step 21, `qry:history.list` for the document lists the entry of the stroke of step 5 and then the entry of the stroke of step 16, each once, with no entry duplicated across the boundary, in 100 % of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 21), qry:history.list("doc_0000000000000G000000000002")].
expect := [array.filter(field(result(2), "undo"), [E] => E == undo_entry_of_step(5) or E == undo_entry_of_step(16)) == [undo_entry_of_step(5), undo_entry_of_step(16)], duplicate_count(field(result(2), "undo")) == 0].
```

## REQ-SCN-604 — Rendering and exported files are bit-identical on both hosts

- **Statement:** The canonical sprite encoding and every exported PNG file of the scenario are bit-identical on the desktop and the browser, for the same state.
- **Priority:** must

### AC-SCN-604.1 — Encoded sprite bytes equal on every host

- **Criterion:** The content hash of the `bytes` that `qry:sprite.encode` with the arguments of step 9 returns is the same on the desktop and the browser at steps 9, 15, 20, 24 and 25: it equals `CH_A` at steps 9, 15 and 25 (after the undo) and `CH_B` at steps 20, 24 and 25 (after the redo), in 100 % of runs, with zero tolerance (ADR-0016; platforms/conformance §5).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("scn-06", 25)].
reference := native_build.
tolerance := exact.
expect := [array.all(["desktop", "browser"], [H] => encoded_hash_after(H, 9) == CH_A() and encoded_hash_after(H, 15) == CH_A() and encoded_hash_after(H, "25.undo") == CH_A() and encoded_hash_after(H, 20) == CH_B() and encoded_hash_after(H, 24) == CH_B() and encoded_hash_after(H, "25.redo") == CH_B())].
```

### AC-SCN-604.2 — Exported PNG files equal the recorded SHA-256 values

- **Criterion:** The SHA-256 of `tile.png` (step 9) equals `P_A`, of `tile-browser.png` (step 20) equals `P_B`, and of `tile-final.png` (step 24) equals `P_B`; each value equals the entry of the same file name in the `expected.json` of `c13-cross-host-move`, in 100 % of runs.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 24)].
golden := "c13-cross-host-move/expected.json".
tolerance := exact.
expect := [sha256_of("tile.png") == P_A(), sha256_of("tile-browser.png") == P_B(), sha256_of("tile-final.png") == P_B(), sha256_of("tile.png") == expected_json("c13-cross-host-move", "tile.png"), sha256_of("tile-browser.png") == expected_json("c13-cross-host-move", "tile-browser.png"), sha256_of("tile-final.png") == expected_json("c13-cross-host-move", "tile-final.png")].
```

### AC-SCN-604.3 — Viewport images equal the canonical render

- **Criterion:** At steps 5, 16 and 25, the viewport image that the GPU renderer presents on the browser host and on the native host, read back by the conformance harness at the viewport's current zoom, equals the canonical CPU render of the same cel state at that zoom, byte for byte, in 100 % of runs (the exact GPU path of contracts §13, ADR-0016, ADR-1561; this fixture is 2D pixel art; rulings R5.2 for the presentation path). Every browser class that runs this scenario is WebGPU (ADR-1640), and a feature whose capability a backend lacks would fall back to the canonical CPU output (contracts §13, ADR-1641); the same equality therefore holds on each browser class.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("scn-06", 25)].
reference := "canonical_cpu_render".
tolerance := exact.
expect := [array.all([5, 16, 25], [N] => array.all(["native", "browser"], [H] => bytes_equal(viewport_readback(H, N), canonical_render(cel_state(N), current_zoom(H, N)))))].
```

### AC-SCN-604.4 — Export file digest equals the conformance record

- **Criterion:** In 100 % of runs, the SHA-256 of the file `cross-platform-demo-browser.eidovra` written at step 19 equals the entry of that file name in the `expected.json` of `c13-cross-host-move`, and the file opened at step 21 yields the state hash of hop 3 (AC-SCN-602.1), whose `expected.json` entry is distinct from that of hop 2 and holds the same value, because reopening the saved pack restores the project state of hop 2. The entry is a requirement on the conformance record: `c13-cross-host-move` must hold it (platforms/conformance §2.1).
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 21)].
golden := "c13-cross-host-move/expected.json".
tolerance := exact.
expect := [sha256_of("cross-platform-demo-browser.eidovra") == expected_json("c13-cross-host-move", "cross-platform-demo-browser.eidovra"), state_hash("native", 21) == expected_json("c13-cross-host-move", "hop3"), array.len(array.filter(expected_json_keys("c13-cross-host-move"), [K] => K == "hop2" or K == "hop3")) == 2, expected_json("c13-cross-host-move", "hop3") == expected_json("c13-cross-host-move", "hop2")].
```

## REQ-SCN-605 — Document semantics: pixels, saved state and validation

- **Statement:** The browser stroke changes exactly the pixels it names, and every save leaves the document saved at its head.
- **Priority:** must

### AC-SCN-605.1 — Pixel comparison names exactly the stroke pixels

- **Criterion:** The result of `cmd:revision.compare` of step 23 with `threshold` 0 is a `RenderDiff` (persistence/diff-merge.md section 4) whose one `ViewDiff`, of 16 by 16 pixels (a single region of `DIFF_REGION_SIZE` = 16 pixels), lists exactly one `RegionDiff`, `{ x: 0, y: 0, differing: 2 }`: the two pixels (8, 8) and (9, 8) of the stroke differ and no other pixel of the sprite differs, in 100 % of runs. The result carries counts of differing pixels and no pixel values.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 22), cmd:revision.compare("doc_0000000000000G000000000002", "rev_5ZECMDDJ6W2TPSE4MPYY2M7YV2", "RB", 0)].
expect := [array.len(views(result(2))) == 1, width(array.at(views(result(2)), 0)) == 16, height(array.at(views(result(2)), 0)) == 16, array.len(regions(array.at(views(result(2)), 0))) == 1, array.at(regions(array.at(views(result(2)), 0)), 0) == RegionDiff(0, 0, 2)].
```

### AC-SCN-605.2 — Saves leave the document clean at its head

- **Criterion:** After steps 8, 18 and 26 in 100 % of runs, `qry:document.head` returns `dirty: false` and `saved` equal to `head`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-06", 0)].
do := [run_steps("SCN-06", 1, 8), qry:document.head("doc_0000000000000G000000000002"), run_steps("SCN-06", 9, 18), qry:document.head("doc_0000000000000G000000000002"), run_steps("SCN-06", 19, 26), qry:document.head("doc_0000000000000G000000000002")].
expect := [field(result(2), "dirty") == false, field(result(2), "saved") == field(result(2), "head"), field(result(4), "dirty") == false, field(result(4), "saved") == field(result(4), "head"), field(result(6), "dirty") == false, field(result(6), "saved") == field(result(6), "head")].
```

## REQ-SCN-606 — The hops agree with the conformance pair c13

- **Statement:** The interactive hops of SCN-06 are the same hops that the conformance log `c13-cross-host-move` replays, and the replay of that log returns a match at every hop.
- **Priority:** must

### AC-SCN-606.1 — The c13 pair replays to a match at every hop

- **Criterion:** Replaying `c13-cross-host-move` on the native host, on the browser and on the reference machine returns `ReplayVerdict::Match` at each of its three hops in 100 % of runs, and each hop's state hash equals the value in `expected.json` (platforms/conformance §2.1 and §3).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("c13-cross-host-move", ["hop1", "hop2", "hop3"])].
do := [replay("c13-cross-host-move", "native"), replay("c13-cross-host-move", "browser"), replay("c13-cross-host-move", "reference-machine")].
expect := [array.all([1, 2, 3], [I] => array.all(["hop1", "hop2", "hop3"], [K] => field(field(result(I), K), "verdict") == Match() and field(field(result(I), K), "state_hash") == expected_json("c13-cross-host-move", K)))].
```

## REQ-SCN-607 — Failures leave the state unchanged and recover as the table states

- **Statement:** Every failure named in the step table leaves the project state unchanged, leaves the saved heads as they were, and is recovered by the action its row states.
- **Priority:** must

### AC-SCN-607.1 — Quota refusal writes no byte and keeps the saved heads

- **Criterion:** With origin storage quota set below the size of the batch of step 18, in 100 % of runs the command returns `err:platform.storage_quota_exceeded`, zero bytes are written to `eidovra/projects/`, the saved heads are unchanged, and after the quota is raised the same `cmd:project.save_as` succeeds with the state of hop 2.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-06", 17), quota_below(batch_size(18))].
do := [cmd:project.save_as("prj_0000000000000G000000000001", "Opfs"), raise_origin_quota(), cmd:project.save_as("prj_0000000000000G000000000001", "Opfs")].
expect := [result(1) == Err("platform.storage_quota_exceeded"), bytes_written(1, "eidovra/projects/") == 0, at(0, saved_heads()) == at(1, saved_heads()), result(3) == Ok(), state_hash("browser", 18) == expected_json("c13-cross-host-move", "hop2")].
```

### AC-SCN-607.2 — A second tab is refused

- **Criterion:** While the first tab holds the store of the project of step 18, a second tab that opens the same project receives `err:store.locked`, shows the in-page message "This project is open in another tab. Switch to that tab to keep working on it.", and opens nothing (AC-PLAT-008.2), in 100 % of runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scn-06", 18), tab_holds_store("first", "prj_0000000000000G000000000001")].
do := [in_tab("second", click("ui:menu.file.open"))].
expect := [result(1) == Err("store.locked"), in_page_message("second") == "This project is open in another tab. Switch to that tab to keep working on it.", array.len(open_projects("second")) == 0].
```

## Tests

### TEST-SCN-601 — Native-to-browser import keeps the ids and the head

- **Verifies:** AC-SCN-601.1
- **Method:** replay. Runs steps 1 to 13 with the `c13` envelopes on the native and browser builds and compares the ids, the head and the root of each step.

### TEST-SCN-602 — Undo and redo across the boundary

- **Verifies:** AC-SCN-601.2
- **Method:** replay. Runs steps 14, 15 and 25 and compares the encoded bytes after each command.

### TEST-SCN-603 — History entries follow strokes

- **Verifies:** AC-SCN-603.1, AC-SCN-603.2
- **Method:** replay. Compares `qry:history.list` after steps 5, 6, 16, 17 and 21.

### TEST-SCN-604 — Encoded sprite bytes on both hosts

- **Verifies:** AC-SCN-604.1
- **Method:** conformance. Compares the `bytes` content hash returned by `qry:sprite.encode` at steps 9, 15, 20, 24 and 25 on both hosts with `CH_A` and `CH_B`, under the zero-tolerance comparison of platforms/conformance §5.

### TEST-SCN-605 — Exported PNG files against the recorded digests

- **Verifies:** AC-SCN-604.2
- **Method:** golden-image. Compares the SHA-256 of `tile.png`, `tile-browser.png` and `tile-final.png` with the `expected.json` of `c13-cross-host-move`.

### TEST-SCN-606 — Hop state hashes against the conformance record

- **Verifies:** AC-SCN-602.1
- **Method:** conformance. Compares the hop hashes of steps 8, 18 and 21 with the `expected.json` of `c13-cross-host-move` on N-WIN and W-CHROME.

### TEST-SCN-607 — Recorded envelopes replay to a match and validate clean

- **Verifies:** AC-SCN-602.2
- **Method:** replay. Replays the recorded envelope log on the reference machine and runs `qry:validate.project` and `qry:validate.document`.

### TEST-SCN-608 — Revision comparison names the stroke pixels

- **Verifies:** AC-SCN-605.1
- **Method:** integration. Runs `cmd:revision.compare` of step 23 and checks the region list of the `ViewDiff` and the `differing` count of its region.

### TEST-SCN-609 — Saved state after each save

- **Verifies:** AC-SCN-605.2
- **Method:** integration. Reads `qry:document.head` after steps 8, 18 and 26.

### TEST-SCN-610 — The c13 pair replays to a match

- **Verifies:** AC-SCN-606.1
- **Method:** replay. Replays `c13-cross-host-move` in its three halves on the three hosts and compares each hop.

### TEST-SCN-611 — Quota refusal in the browser

- **Verifies:** AC-SCN-607.1
- **Method:** integration. Injects a quota below the batch size of step 18 and checks the refusal, the absence of written bytes and the saved heads.

### TEST-SCN-612 — Second tab refused in the browser

- **Verifies:** AC-SCN-607.2
- **Method:** ui-interaction. Opens the project in a second tab while the first holds it and checks the message and the empty result.

### TEST-SCN-613 — Viewport images against the canonical render

- **Verifies:** AC-SCN-604.3
- **Method:** conformance. Reads the viewport readback at steps 5, 16 and 25 on N-WIN and on W-CHROME (WebGPU, the stack gate's headless Chromium) and compares each with the canonical CPU render of the same cel state.

### TEST-SCN-614 — Export file digest and reopened state

- **Verifies:** AC-SCN-604.4
- **Method:** golden-image. Compares the SHA-256 of the file written by step 19 with the `expected.json` entry of that file name, then runs the open of step 21 and compares the state hash with the hop 3 entry, which equals the hop 2 value.

## Traceability

Each row names the steps of SCN-06 (first file), the commands and queries they use, and the requirements of the areas involved. Requirements of this file are listed in the last column with the scenario's own identifiers.

| Steps | Commands and queries | Requirements of the areas involved |
|---|---|---|
| 1 to 3 | `cmd:project.new`, `cmd:document.create`, `cmd:document.open`, `cmd:sprite.create`, `qry:project.get`, `qry:document.head`, `qry:sprite.info` | REQ-PER-050, REQ-PER-030, REQ-DATA-004, REQ-SCN-601 |
| 4 to 5 | `cmd:tool.select`, `qry:tool.state`, `cmd:draw.stroke` | REQ-PXL-002, REQ-PXL-004, REQ-PXL-005, REQ-PXL-037, REQ-PXL-038, REQ-PXL-047, REQ-PXL-050, REQ-SCN-603 |
| 6 to 7 | `cmd:revision.checkpoint`, `qry:document.head`, `qry:revision.get` | REQ-PER-061, REQ-PER-030, REQ-SCN-603 |
| 8 | `cmd:project.save_as` | REQ-PER-053, REQ-PER-052, REQ-PLAT-009, REQ-SCN-602, REQ-SCN-605 |
| 9 | `cmd:sprite.export_file`, `qry:sprite.encode` | REQ-PXL-610, REQ-PXL-611, REQ-PXL-612, REQ-PXL-614, REQ-EXP-002, REQ-EXP-003, REQ-SCN-604 (AC-SCN-604.1, AC-SCN-604.2) |
| 5 and 16 (viewport) | `cmd:draw.stroke`, viewport readback | REQ-REN-012, REQ-SCN-604 (AC-SCN-604.3, TEST-SCN-613) |
| 10 | `cmd:project.close`, `qry:project.list` | REQ-PER-056 |
| 11 | `qry:app.status` | REQ-PLAT-006, REQ-PLAT-008, REQ-PLAT-026 |
| 12 to 13 | `cmd:project.import` with `KeepIds` from `BrowserHandle` (`ui:menu.file.import_project`), `qry:document.head`, `qry:revision.get`, `qry:validate.project` | REQ-PER-055, REQ-PER-099, REQ-PER-028, REQ-PER-119, REQ-PLAT-009, REQ-SCN-601, REQ-SCN-602 |
| 14 to 15 | `cmd:history.undo`, `cmd:history.redo`, `qry:sprite.encode` | REQ-PER-041, REQ-PER-045, REQ-SCN-601, REQ-SCN-604 |
| 16 to 17 | `cmd:draw.stroke`, `cmd:revision.checkpoint` | REQ-PXL-004, REQ-PXL-005, REQ-PER-061, REQ-SCN-603 |
| 18 | `cmd:project.save_as` with `Opfs` (`ui:menu.file.save_as`, Browser row 1) | REQ-PER-053, REQ-PLAT-008, REQ-PLAT-025, AC-PLAT-008.2, AC-PLAT-025.1, REQ-SCN-607 |
| 19 | `cmd:project.export` with `Download` (`ui:menu.file.export_project`, Browser row 3) | REQ-PER-054, REQ-PLAT-009, REQ-SCN-604 (AC-SCN-604.4, TEST-SCN-614) |
| 20 | `cmd:sprite.export_file`, `qry:sprite.encode` | REQ-PXL-610, REQ-EXP-002, REQ-PLAT-009, REQ-SCN-604 |
| 21 | `cmd:project.open` with `Native { token }` | REQ-PER-051, REQ-PER-028, REQ-SCN-601 |
| 22 | `qry:document.head`, `qry:revision.get`, `qry:validate.document` | REQ-PER-030, REQ-VER-007, REQ-SCN-602 |
| 23 | `cmd:revision.compare` | REQ-PER-030, REQ-REN-012, REQ-SCN-605 |
| 24 | `cmd:sprite.export_file`, `qry:sprite.encode` | REQ-PXL-610, REQ-EXP-002, REQ-REN-012, REQ-SCN-604 |
| 25 | `cmd:history.undo`, `cmd:history.redo`, `qry:sprite.encode` | REQ-PER-041, REQ-SCN-601 |
| 26 | `cmd:project.save`, `cmd:project.close` | REQ-PER-052, REQ-PER-056, REQ-SCN-605 |
| Whole scenario | the `c13-cross-host-move` pair | REQ-VER-007, REQ-VER-008, TEST-PLAT-016, TEST-PLAT-017, TEST-PLAT-040, REQ-SCN-602, REQ-SCN-606 |
