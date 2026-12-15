# Ledger WG-6859: the end-to-end layer

Design: `spec/verification/e2e.md` (REQ-VER-025, REQ-VER-026; TEST-VER-135, TEST-VER-136; owner WP-48).
Inventory and coverage check: `tools/e2e_inventory.py`, called from `tools/specval.py`.
Runner: `tools/eidovra-e2e/e2e.py` (standard library only, run with `-I`). Scenarios: `tools/eidovra-e2e/scenarios/<area>/<id>.yaml`.
Known gaps: `tools/eidovra-e2e/known-gaps.yaml`.

## Inventory

450 capabilities, generated from the spec and never hand-kept:

| Source | Rows |
|---|---|
| Parity matrix of the reference editor, parts A to D (feature rows) | 240 |
| Part D files (preferences, session) | 2 |
| Parity-gap files | 28 |
| PRD requirements with at least one driven acceptance criterion (brief sections 5 to 7, 9 to 17) | 74 |
| Panel files (each defines a `ui:` element) | 78 |
| Workspace files | 15 |
| Journey variants (`cap:journey.<slug>`) | 13 |

Scenarios: 16 files (13 single-launch, 3 journeys). Capabilities with a primary scenario: 16 of 450; missing 434.
`specval --check` prints `e2e capabilities: 450, with a primary scenario: 16, missing: 434 (tracked mode)`.
The coverage rule is in `tracked` mode (`COVERAGE_MODE` in `tools/e2e_inventory.py`): the missing ones are a count, not errors. It flips to
`error` by changing that constant to `"error"` once the count is 0; from then a new capability with no primary scenario is a specval error.
The same check already errors (in both modes) on a scenario naming an unknown capability, two scenarios claiming one capability, a `needs` list
that is not the set of ids the intent names, a check with no `because`, a canvas check that holds on an empty canvas, a missing mutants list, and a
journey sharing a capability with another journey. Its negative fixtures run in `specval --fixtures` (91 + 11 + 2 = 93 passed, 0 failed) and
are described in `spec/verification/validator-fixtures.md` section 4.

## Pilot results

App: Noema master host (`f34db288`) with the Eidovra app emitted for WG-6851 (27 crates), built in a Noema worktree
(`C:/dev/noema/.claude/worktrees/wg-6859`, `CARGO_BUILD_JOBS=2`, memory-capped, own target dir; 9 m 30 s build). `C:/dev/noema` main was on another
branch, so I did not touch it; master's own host carries only the demo app, so the Eidovra app from the WG-6851 worktree was copied over it.

Verdicts of the last run of each scenario (headless, seeded, `--screen 1920x1080`, evidence per scenario under the run directory):

| Scenario | Primary capability | Verdict | Why |
|---|---|---|---|
| foreground-colour-from-swatch | foreground and background colour | pass | mutants `no-gesture`, `same-swatch` both fail the check |
| line-tool | line | pass | mutants `no-gesture`, `moved-endpoint` fail |
| rectangle-tool | rectangle | pass | mutants `no-gesture`, `moved-corner` fail |
| paint-bucket-fill | paint bucket | pass | mutants `no-gesture`, `fill-outline` (bucket clicked on the outline: fills the outline colour, fails `interior-filled`) fail |
| pencil-stroke | pencil | pass | mutants `no-gesture`, `wrong-swatch` fail |
| palette-hex-edit | palettes panel | pass | mutants `no-gesture`, `wrong-colour` fail |
| new-sprite-transparent | sprite creation | pass | mutants `no-gesture`, `scribble` fail the check |
| undo-drawing | undo of a drawing operation | not-built | known gap: Edit > Undo (2001) has no route in `app.click` |
| ellipse-tool | ellipse | not-built | known gap: the stroke ends the run with outcome `draw.slice.tool.ellipse` (exit 10): `draw.slice_tool` in `editor/pixel/tools/stroke-model.md` leaves Ellipse unreachable in the first slice |
| filled-ellipse-tool | filled ellipse | not-built | same slice gap; also the intent `menu` verb opens a menu title, not a submenu entry (Tool > Filled ellipse), so the scenario needs the host to reach submenus (`requires_host: submenu-intent`) |
| filled-rectangle-tool | filled rectangle | not-built | needs `submenu-intent`: the tool strip has no filled-rectangle button, only Tool > Filled rectangle (14007) |
| eraser-tool | eraser | not-built | known gap: eraser deferred by the first slice, outcome `draw.slice.tool.eraser` |
| tool-keys-line | tool keys | not-built | known gap: `std.app.Event` has no key variant, so no shortcut reaches the application |
| journey-native-project-save, journey-classic-sprite-file, journey-png-flat | journeys | not-built | host lacks `pick-script`, `read-file`, `binary-write` |

Result: 7 pass (below the 10 the brief asked for: the other pilot capabilities are not built in the app, so they report not-built, which the design treats as the true verdict) with stored mutants that fail the checks, 9 not-built, 0 fail (each of the 7 passes was run once by the batch; the runs are kept as run directories 2, 3 and 5 because a heavy-slot wait and scenario fixes interrupted the single batch). Passing scenarios were verified by the runner alone
(record, replay of the recorded trace giving the same transcript, canvas decode, oracle asserts, mutant runs) with no human in the loop.

Measured cost (a machine that was shared with other agents' cargo builds during these runs, so the upper end): 11 to 40 s wall per single-launch
scenario for record plus replay, 70 to 80 s for the longest (paint bucket, three launches per mutant); peak working set of the application at most
0.01 GiB as seen by the job object; `--mutants` adds one record per mutant. A scenario that stops at the first not-on-screen widget costs under 1 s.
The full pilot with mutants took about 10 minutes of wall under load. At 450 capabilities the full headless run, extrapolated from these per-scenario
costs, is of the order of 450 x (30 s + 2 x 20 s), about 9 hours of machine time with mutants and about 4 hours without; the runner therefore
supports `--area`, `--only` and runs mutants only on request (tier split in e2e.md section 6). These are measured costs scaled, not a promise.

## App and spec defects found by the pilot

1. Drawing slice gaps: Ellipse, Filled ellipse and Eraser end the run (outcome `draw.slice.tool.*`, exit 10) instead of drawing. Design flaw: the slice
   table of `stroke-model.md` lists tools as `unreachable`, but the strip routes the tool buttons, so a person can select a tool the application
   then aborts on. Root fix is to make `draw.slice_tool` total or have `app.click` refuse the selection; it is outside spec/verification, not changed
   here. Filed in `known-gaps.yaml`.
2. No keyboard route: tool keys, Ctrl+Z and every shortcut cannot work until `std.app.Event` carries keys (WG-6857 owns keymap).
3. Edit > Undo and Redo (2001, 2002) are not routed in `app.click`.
4. The sprite-creation dialog was only reachable after a settle `wait`; without it the click on 50010 found no widget. Fixed in the scenario, not the app.
5. The intent `menu` verb cannot open a submenu entry (Tool > Filled rectangle / Filled ellipse, with no strip button). A Noema host need.
6. The Edit-menu, tool-strip and palette ids used here can change under WG-6856, WG-6857 and WG-6858; `needs` lists make a stale id fail loudly
   as not-built rather than pass on the wrong control.

## Journeys: what the first one needs

The journey scenarios are fully written and report not-built. To make `journey-native-project-save` pass, the following are needed, each as its own task:

Application and spec:
- File > Save (1009), Save as (1011), Open (1004) and Quit (1022) routed in `app.click`/`app.routed`, each issuing the host operation (`PickFile`,
  `WriteFile`) and handling `FilePicked`, `FileWritten`, `HostRefused`.
- A project document encoder and decoder wired to those operations (the pack format of `spec/data-model`, with the document, not a view).
- Open must replace the start-up document with the loaded one, and Save must write the project file bytes.

Noema host:
- a read operation for a granted file (`read_file`), with the same grant discipline as `write_file`;
- binary write: `write_file` takes `&str`, so a pack, classic-sprite or png file cannot be written byte-exactly;
- a repeatable `--pick PATH` flag so `record` answers each `PickFile` in order (it has one fixed scripted answer today), with answers recorded in the trace;
- `--grant-read DIR` and `--grant-write DIR` on `record` (the runner already passes them);
- a view dump (`--view-dump`) so a restart check can read widget text if needed.
Runner: decoders for pack and classic-sprite (the png decoder exists).
Picker equivalence: the scripted double and the native dialog return one `PickResult` through one `file_picked` path; one `human` check per release
records the native dialog (e2e.md section 3.5).

## Authoring plan for the rest (434 capabilities)

Haiku writers, one batch per area, each batch a fixed brief: the scenario format, the check kinds, the oracle list, the 10 passing pilots as examples,
and the bootstrap loop of e2e.md section 8 (write, run, read the canvas image, turn what the agent judged into an assert, add mutants, rerun). Writers do not
run suites; the coordinator runs each batch once. Because most capabilities beyond the strip are not built, most scenarios will report not-built until
the app grows; they are still authored in full so they run the day the capability lands.

1. Parity part A (tools and drawing): remaining rows, about 60 (select, move, gradient, text, shapes with options, symmetry, tiled mode).
2. Parity part B (layers, frames, tags, cels, timeline): about 70.
3. Parity part C (sprite, canvas, colour mode, filters, effects): about 60.
4. Parity part D and part-D files (preferences, session, file handling): about 50.
5. Parity-gap files: 28, one scenario each, many `human`-free.
6. PRD rows: 74, grouped by brief section; those already covered by a parity scenario are `also`, not primary.
7. Panels (78) and workspaces (15): one scenario per panel proving the panel's primary affordance.
8. Journeys: 10 remaining of 13 variants (single file vs project, each format, save vs save as, export, autosave and crash recovery, linked assets).

A writer takes at most 6 capabilities per primary list and a scenario of at most 200 intent lines.

## Open questions

1. Coverage flip: `tracked` to `error` only after authoring is complete. Who owns the final flip commit?
2. Reviewer points left open in e2e.md section 12: stable key for repeated slugs, grain of part-D and gap files, `start` after a restart, the `needs`
   boundary for dialog ids, the 6-primary cap, no e2e rows in validator-fixtures beyond section 4.
3. Windowed mode: `--windowed` is parsed but not implemented in the runner; the plan is `noema-app window --drive TRACE --strict --close-after-drive`
   over the recorded trace.
4. BLAKE3 (ADR-1112) is not in Python; evidence hashes are SHA-256 and recorded only as an integrity note, goldens compare decoded pixels. Confirm.
5. Evidence directory layout (`<out>/<run>/<scenario>/{intent.txt,trace,transcript,canvas-*.png,checks.json,result.json,mutants/...}`) is the format others
   depend on; I did not freeze it as public CLI. Decision needed before other tools read it.
6. The per-run 20 minute wait budget for the shared heavy slot: another agent's cargo build held the slot for the whole later run, so scenarios reported
   `blocked`; the runner now spends the budget once per run, not per scenario.

## Overlaps with other work

- Edited outside `spec/verification` and specval: `spec/implementation/work-packages-3.md` (WP-48 lists REQ-VER-025/026 and TEST-VER-135/136) and
  `spec/implementation/dependency-graph.md` (WP-48 counts 23 to 25 and 85 to 87; requirement total 2689 to 2691), because specval requires an owner.
- Scenario ids (tool strip 100 + slot, palette 21000 + n, hex field 20101) depend on WG-6856 and WG-6858; Edit menu and shortcuts on WG-6857.
- Commits are on branch `wg-6859` of `C:/dev/eidovra-wt/wg-6859`; not merged, not pushed.
