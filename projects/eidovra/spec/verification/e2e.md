# End-to-end scenarios: one scripted, human-driven proof per capability

Owner: VER. Subsystem index: [index.md](index.md). This document adds the one test layer that drives the whole application the way a
person does: through the platform's input events, into the running application, and reads the result the person would see. It extends
the layers it sits beside and does not repeat them:

| Layer | What it drives | What it cannot show |
|---|---|---|
| [command-conformance.md](command-conformance.md), [replay-conformance.md](replay-conformance.md) | commands into the core, no interface | that any control sends the command; that the window shows the result |
| [ui-mcp-tests.md](ui-mcp-tests.md) | one panel at a time through `egui_kittest`, the command a surface emits | the whole application with all panels; real pointer paths, timing and key sequences |
| [golden-snapshot-subjective.md](golden-snapshot-subjective.md) | canonical renders, text snapshots, the rubric | a result reached by using the interface |
| this document | the built application from an empty start, by input events | exhaustive behaviour (that is the layers above) |

**The rule of the layer: each capability is shown to work end to end once, with stored evidence, and no more.** A scenario is not a second
copy of a command test. Variants, boundaries, errors and combinations belong to the layers above.

## 1. Definitions

Term definitions used by this document:

- **Capability** (`term:e2e-capability`): One row of the generated end-to-end inventory: one thing the application lets a person do, named by a stable `cap:` identifier.
- **Scenario** (`term:e2e-scenario`): One YAML file of `tools/eidovra-e2e/scenarios/` that holds an intent script, the checks of its result and the capabilities it is the primary proof of.
- **Primary scenario** (`term:primary-scenario`): The one scenario that lists a capability in its `primary` field. A capability has exactly one.
- **Intent script** (`term:intent-script`): A text script of what a person does (click a widget, drag over canvas pixels, type, press a chord, open a menu entry), which the host turns into platform input events with the seeded human-input model.

## 2. The capability inventory

The inventory is generated, not written. `tools/e2e_inventory.py` (called by `tools/specval.py`) builds it from the specification tree on
every run, so a capability that the specification gains has a row at once and, when coverage is an error (section 7.3), a validator
failure until a scenario names it. No file of the inventory is committed: a committed generated file would conflict whenever another
area edits a source row.

### 2.1 Sources and grain

| Source | One capability per | Id form | Why this grain |
|---|---|---|---|
| pixel editor parity matrix, parts A to D | row of the `Feature` (part D: `Row`, `Feature`) table | `cap:ase.<part>.<slug of the feature>` | The owner's request is full pixel editor parity; a row is the finest unit the matrices state |
| Part D preferences and part D session | file | `cap:ase.part-d-preferences`, `cap:ase.part-d-session` | Lists of settings and session fields; one proof that they take effect and persist, not one per setting |
| Parity gap files (`editor/pixel-editor/parity-gaps/*.md`) | file | `cap:ase.gap.<stem>` | Each file is one themed group of gap rows |
| Product requirements of brief sections 5 to 7 and 9 to 17 | `REQ-PRD` of the coverage table of `requirements/product.md` that some criterion shows by a method a person can drive | `cap:prd.<number>` | Brief sections 1 to 4 and 18 to 24 are architecture, process, performance and verification obligations; section 8 is the parity rows. A requirement all of whose criteria use `inspection`, `static-analysis`, `perf-regression`, `fuzz`, `property`, `exhaustive` or `numerical` is not driven by a person |
| Panels | file of `frontend/panels/` that defines a `ui:` element | `cap:ui.panel.<stem>` | One proof that the panel opens and its primary control changes what the person sees |
| Workspaces | file of `frontend/workspaces/` that defines a `ui:` element | `cap:ui.workspace.<stem>` | One proof that the workspace is reachable and shows its panels |
| Journey variants | entry of the journey table of section 2.3 | `cap:journey.<slug>` | One full save, close, relaunch, load, edit, save lifecycle per distinct save or load path (section 3.5) |

A slug is the lower-case feature name with every run of other characters replaced by `-`, cut at 56 characters; a repeated slug in one part
takes `-2`, `-3` in file order, so a row inserted above a repeated one moves the suffixes: a reviewer rereads every scenario of a `-N` id when rows above it change (the owner decision on a stable row key is open, section 12). Renaming a row changes its id, which uncovers its scenario: that is intended, the scenario is reread against the new row.

**Overlap.** One person action can be the subject of a parity row, a product requirement and a panel at once. They stay separate capabilities, each proved by its own check on its own claim, and one scenario may list them together as `primary` (section 6 rule 2); there is no second gesture for the second row.

**Capabilities no input verb can produce.** Right button, middle button, modifier-held drags, pen pressure, drops from the operating system, an external clipboard, a restart (for the session and preferences files) and several windows are not in the verb list of section 3.1. A capability that needs one is never left out: its scenario is authored, names the missing input in `requires_host`, and is `not-built` until the host has it.

At the time of writing `python -I tools/e2e_inventory.py` lists 437 capabilities: 240 parity rows, 2 part-D files, 28 gap files, 74 product requirements, 78 panels and 15 workspaces.

### 2.3 Journey variants

A **journey** is a scenario that carries a document through the files of one save and load path across application restarts (section 3.5).
The owner's rule is one journey per distinct path or variant, never one per feature: the paths below are the distinct ways the specification
writes a document to disk and reads it back. Each is a capability row `cap:journey.<slug>` with exactly one primary journey; the check that a spec
file of the table exists, and that every file of `editor/pixel-editor/formats/` that defines a format (not `_interfaces.md`, `index.md`, `types.md`, the
requirement files) is in the table, is made by `tools/e2e_inventory.py`, so a new format file without a journey row is a validator error.

| Slug | Path | Defined in |
|---|---|---|
| `native-project-save` | native project: new, save, close, open, edit, save | `persistence/project-operations.md`, `persistence/pack-format.md` |
| `native-project-save-as` | the same document saved under a second name; the first file unchanged | `persistence/project-operations.md` |
| `single-document-file` | one document stored as a single file, not a project | `persistence/import-export.md` |
| `pixel-editor-file` | `.pixel-editor` write and read | `editor/pixel-editor/formats/ase-chunks.md` |
| `png-flat` | PNG export of the flattened sprite and PNG import | `editor/pixel-editor/formats/png-gif.md` |
| `gif-animation` | GIF animation export and import | `editor/pixel-editor/formats/png-gif.md` |
| `modern-formats` | the formats of `modern-formats.md` | `editor/pixel-editor/formats/modern-formats.md` |
| `other-formats` | the formats of `other-formats.md` | `editor/pixel-editor/formats/other-formats.md` |
| `sprite-sheet` | sprite sheet export (image and data file) and import | `editor/pixel-editor/sheets/index.md` |
| `runtime-package` | engine-independent runtime package compile and read-back | `export/compile-pipeline.md` |
| `atlas-export` | atlas export | `export/atlas-sheet.md` |
| `autosave-recovery` | autosave, forced close, relaunch, recovery | `persistence/autosave-recovery.md` |
| `linked-external-asset` | a document that links an external file; the file changes on disk; relaunch | `persistence/external-changes.md` |

A feature shares a journey by being listed in its `shares` field (section 3.5): the journey proves the feature's save and load path, and its own
scenario proves the feature's behaviour. A feature whose edit, save or load path differs from every journey above is not listed in `shares`: it
gets a row of the table above (and so a journey of its own) in the change that adds the feature. The inventory report (`e2e.py list --journeys`)
prints, per journey, the capabilities that share it; a capability may share at most one journey (validator error otherwise).

### 2.2 What the inventory leaves out, and why that is not a coverage gap

- **Commands and queries are not capabilities.** 798 commands and 329 queries are the vocabulary of the core, each tested by the generated command suite. A capability names what a person does; the rows above name the commands they send in their `cmd / qry` and `Surfaces` fields, so a scenario's checks show a command's effect through the interface and need no list of commands of their own.
- **Menus are not listed entry by entry.** A menu entry is the surface of a parity row or a panel; the scenario of that capability opens it through the menu (the intent verb `menu`).
- **Non-driven requirements** (the list in section 2.1) keep their own tiers.

## 3. Scenario format

One file `tools/eidovra-e2e/scenarios/<area>/<id>.yaml`, `<area>` one of `ase`, `prd`, `ui`, and `<id>` equal to the `id` field. YAML, because a
scenario carries comments that say what the person is trying to do.

```yaml
id: pencil-stroke                      # file name without .yaml; lower-case letters, digits, hyphens
title: Draw a pencil stroke in a palette colour
primary: [cap:ase.part-a.pencil]       # 1 to 6 capabilities this scenario is the one proof of
also: []                               # capabilities it touches and does not prove (never counted as covered)
driver: intent                         # intent (the default) | cli | mcp   (section 3.3)
needs: [ui:107, ui:21003, ui:60000]    # widget ids the application must show; one missing id makes the result `not-built`
screen: 1920x1080                      # logical points; the headless default
seed: 6859                             # seed of the human-input model
start: startup                         # startup: the blank document of ADR-1550. Anything else is built in the intent
windowed: false                        # true: also run in a real window and compare the screenshot (section 5.3)
intent: |                              # one intent per line; the verbs are the host's (section 3.1)
  click ui:107
  click ui:21003
  stroke canvas:60000 4,4 9,6 14,8
checks:                                # section 4
  - id: waypoints-drawn
    kind: canvas
    proves: [cap:ase.part-a.pencil]
    canvas: 60000
    because: the pencil draws where the pointer passed, in the foreground colour
    assert:
      - pixel: {at: [4, 4], rgba: "333333ff"}
mutants:                               # section 3.1 rule 6
  - {id: no-gesture, edit: "delete line 3", fails: [waypoints-drawn]}
```

### 3.1 The intent script

The verbs are the host's intent verbs (`runtime/noema-host-egui/src/intent.rs`; the list is closed, section 2.1 names what it lacks): `click`, `double-click`, `move`, `drag`, `menu`, `stroke`,
`type`, `key`, `scroll`, `wait` and the `seed` line. Targets are `ui:<id>` (the widget ids of the specification: tool strip `100 + slot`,
palette swatches `21000 + index`, the hex field `20101`, menu entries `1001`...) and `canvas:<id>` with sprite pixels, resolved to the centre of the sprite pixel at the zoom on screen; a scenario that needs an endpoint on a given pixel runs at a zoom of at least 4 screen pixels per sprite pixel (set by the intent through the zoom control), so tremor cannot move the press to a neighbour. A scenario uses no
coordinate in screen pixels and no id the specification does not define: the intent is what a person means, resolved against the layout
on screen when each action starts, and a layout change that moves a widget changes no scenario.

Rules, which the runner enforces by refusing the file:

1. The intent reaches every state it needs through the interface. No scenario loads a prepared document, writes a command, or sets a setting any other way, unless the capability is the loading itself (then it opens a file named in `files`, section 3.2).
2. A gesture on the canvas gives only its endpoints a guaranteed pixel. The human model curves and overshoots a long drag, so a scenario that needs an exact set of pixels uses a two-point tool (Line, Rectangle, Ellipse: press, release) and a scenario that draws freehand asserts the properties of section 4.2, not an exact set.
3. A scenario does not wait on wall-clock time: `wait` is virtual time, the run is a function of the script and the seed.
4. `needs` is exactly the set of `ui:` ids the intent names, each an id the specification defines; the runner refuses a `needs` with an extra, a missing or an undefined id (an extra id would turn any gap into `not-built`).
5. `windowed` scenarios keep one code check that is not a `screenshot` (section 5.3).
6. `mutants`, a list of `{id, edit, fails}`: `edit` is a change to the intent (a line deleted, a colour, a tool or a point changed) and `fails` the check ids it must make fail. Every check of the scenario is in the `fails` of at least one mutant, and one mutant is always `no-gesture` (every line that acts on the capability deleted, keeping the set-up), which must make every positive check fail (an `empty` check is failed by the mutant of its row in section 4.2 instead): a check that still passes on it is vacuous. The runner runs the mutants with `run --mutants` (record only, no replay) and refuses a scenario in which a mutant does not fail its listed checks.
7. `unrun: true` marks a scenario committed while its capability is `not-built` (section 8 step 4), so its checks were never shown against a result. Until an author runs steps 3 and 6 on a built application and removes the flag, a run that would be `pass` is reported `unreviewed`.

### 3.2 Optional fields

- `files:` a mapping from a name to the path of a fixture under `tools/fixtures/`, copied into the run's input directory; the intent names it through the file dialog result (`pick`), never by a path the host does not grant. Absent in the pilot.
- `grants:` host authorities the run needs (`write: <name>` grants writes to the run's output directory). A scenario that exports names it; one that does not name it cannot write.
- `requires_host:` host features the checks need (`view-dump`, section 4.3); the result is `not-built` until the host has them.

### 3.3 Drivers

`intent` drives the graphical application. `cli` runs the application's command line (REQ-AUTO) and `mcp` runs an MCP session over stdio (REQ-MCP) with a
fixed client script; both are the person-equivalents for the capabilities of the automation and MCP areas, and both read the same check kinds.
Neither driver is built in the application yet; a scenario that names one is accepted by the validator and reported `not-built` by the runner.

### 3.4 Mutants

`mutants` is a list of `{id, delete: [line numbers], replace: {line number: new line}, fails: [check ids]}`; line numbers count the lines of the `intent` block from 1 (comments and blanks included). `no-gesture` is required and deletes every line that acts on the capability. A scenario with `unrun: true` may omit `mutants`; any other scenario without them is refused by the validator.

### 3.5 Journey scenarios

A journey (`kind: journey`) replaces `intent` and `checks` by `phases`, a list; each phase is one application process, started cold, and the
processes run one after the other against one per-run directory:

```yaml
id: journey-native-project
kind: journey
title: New sprite, save, close, relaunch, open, edit, save
primary: [cap:journey.native-project-save]
shares: [cap:ase.part-c.sprite-creation-with-background-or-transparent-layer]   # features whose save and load path this journey is
requires_host: [pick-script, read-file, binary-write]
phases:
  - id: create-and-save
    intent: |                          # as `intent` of section 3, starting from the start-up document
      ...
      menu 1008                        # File > Save
    picks: [fs:sketch.eidovra]         # the answers of the file dialog, in order; a path inside the run directory
    checks:                            # as `checks` of section 4, run when the phase's process has ended
      - {id: saved-file, kind: file, path: sketch.eidovra, decoder: pack, assert: [...], proves: [cap:journey.native-project-save], because: ...}
  - id: relaunch-open-edit-save
    intent: |
      menu 1003                        # File > Open
      ...
    picks: [fs:sketch.eidovra]
    checks: [...]                      # canvas after open, then the file again after the edit and save
```

Rules:

1. **One directory, granted and confined.** The runner creates `<evidence>/<scenario id>/fs/` fresh, grants the host read and write inside it and nowhere else (`--grant-write` and `--grant-read` of that directory), and every `fs:` path and every `path:` of a `file` check resolves inside it; a path that leaves it, or any other path, refuses the file. Nothing outside the run's directory is read or written, and the directory is not reused by the next run.
2. **A restart is a new process.** Each phase is `noema-app record` on its own trace and transcript (`phase-<n>/`); no state crosses except the files under `fs/`. The evidence of a journey is the evidence of section 5.1 per phase, plus `fs/` as it stood at the end of each phase (`fs-after-<phase>/`, a copy), so the bytes a later phase read are kept.
3. **Pick answers are scripted and deterministic.** The host's file dialog is answered by the host's scripted double (`ScriptedIo`), whose answers the runner sets from `picks` (`--pick PATH`, one flag per answer). The answer is recorded in the trace, so a replay and a windowed replay of the phase give the application the same `file_picked` event without asking anything. A journey never uses the operating system's own dialog: that dialog is a modal window of the OS that only OS-level input can drive, which this layer never uses (section 5.4). Equivalence of the double and the native dialog is not shown by a journey; it is the host's own test (the `PickResult` of `native_pick` and of `ScriptedIo` are one type and reach the application through one code path, `file_picked`, `file_pick_cancelled` or `host_refused`), and one `human` check per release records a person using the native dialog.
4. **Disk assertions read what the application wrote, by decoding it.** A `file` check names a `decoder` (`png`, `pixel-editor`, `pack`, `gif`, `json`) and asserts on the decoded content: sprite size, layer and frame counts, names, palette, and the pixels with the assertions of section 4.2, written from the specification of the format; `sha256` only for a format whose bytes the specification fixes (section 4.1). The check must also show that the file is the one the phase saved: its decoded content differs from the file's content after the previous phase when the phase edited it, and is unchanged when it did not.
5. **What the second process shows is read by the same checks.** After `open` the phase's canvas checks assert the loaded pixels and size; state that no canvas shows (the document name, the layer list, the palette) waits for `view` checks (section 9).
6. **A phase boundary is a close.** The phase ends by the application's own close or quit command through the interface, not by the runner killing the process, except in `autosave-recovery`, whose second phase starts after the first was killed by the runner at a stated virtual time (the one case of a forced close) and checks the recovery.
7. **Variants, not features.** The journey's `shares` names the capabilities that use its path. A journey that is about a feature's own behaviour is a scenario of section 3, not a journey.

## 4. Checks

A check reads what the application produced and decides pass or fail by code. A capability is proved when a check lists it in `proves`; a
scenario whose `primary` names a capability that no check proves, or whose check proves a capability that is neither `primary` nor `also`,
is refused. Each check carries `because`, one sentence that says what the result shows about the capability; a check without it is refused.

### 4.1 Check kinds

| Kind | Reads | Passes when | Built |
|---|---|---|---|
| `canvas` | the pixels of canvas node `canvas` at the end of the run (`noema-app record --canvas ID:PNG`), at 1 pixel per sprite pixel | every `assert` item holds (section 4.2) and at least one is positive (`pixel`, `set`, `exactly`, `connected`, `count` with `min` at least 1, or non-empty `colours`); `blank`, `within` and `count` with `min` 0 hold on an empty canvas, so alone they are vacuous and refused | yes |
| `canvas-size` | the same file's width and height | equal to `size` | yes |
| `replay` | the recorded trace and transcript | `noema-app replay` reports `replay identical` (the run is a function of its input) | yes; the runner adds it to every scenario |
| `view` | the final frame as a node tree (ids, kinds, text, enabled, selected, canvas sizes) | each `assert` item holds: `selected`, `enabled`, `text`, `exists`, `absent` | needs host support (`--view-dump`, section 9) |
| `file` | a file the run wrote under its output directory | its bytes decode and match: `size`, `sha256` only for a non-PNG format whose bytes the specification fixes, or a decoded `pixels` assert as `canvas` (PNG files are compared through decoded pixels only, `ADR-1112`) | needs `grants` and the export workflow |
| `screenshot` | the window's pixels (`window --shot`) | `pixel_delta` to the stored golden within the stated tolerance (section 5.3) | windowed subset |
| `query` | the answer of a state query through the `cli` or `mcp` driver | the answer equals `expect` | needs the drivers |
| `human` | nothing | never passes by itself: it is the rubric of [golden-snapshot-subjective.md](golden-snapshot-subjective.md) for a result no code can decide | records a review, never a pass; it and `screenshot` do not count as proving a capability (7.1) |

A check kind not in this table is refused. A `replay` check shows that the run is a function of its input, not that the application is right: it never proves a capability. A `view` `exists` on an id of `needs` is true by construction and proves nothing. A check on the transcript of the input events is not a kind. The transcript repeats what the script sent, so a check on it tests the
script (`transcript-echo` is refused by name). The transcript is kept as evidence and is read only by `replay`.

### 4.2 Canvas assertions

The assertions are properties a correct result has for any human-shaped input, ordered from the exact to the tolerant. Each is computed by the runner from the PNG by code that does not use the application (the oracle is independent: its own Bresenham, its own ellipse and fill, its own colour arithmetic, following [numerics.md](numerics.md) for rounding; a scenario that blends uses colours whose blend the specification states, otherwise opaque colours only).

| Assert | Meaning |
|---|---|
| `pixel: {at, rgba}` | the pixel equals the colour; `rgba` is 8 hex digits |
| `empty: true` | every pixel is fully transparent. It holds on a run that did nothing, so a check made only of it needs a mutant that deletes just the last action of the capability (the Undo, the clear) and makes the check fail, which shows the earlier steps drew something; the runner refuses the scenario without it |
| `blank: {outside: [x0, y0, x1, y1]}` | every pixel outside the rectangle is fully transparent (nothing was drawn where the person did not go) |
| `set: [{at, rgba}...]` | each listed pixel has its colour; only the press pixel and the release pixel of a gesture (the first and last point of a `stroke`) may be listed, since the model curves the path between them |
| `exactly: {oracle: line|rect|ellipse|rect_filled|ellipse_filled|fill, from, to, rgba}` | the set of non-transparent pixels equals the oracle's set for the two endpoints; used only with two-point tools and fill (section 3.1 rule 2), and only where the specification states the algorithm or the pixel set (the oracle implements that statement, not a reading of the application); where it does not, use the property asserts |
| `connected: {from, to}` | the non-transparent pixels form one 8-connected component that contains both pixels |
| `within: {path, distance}` | every non-transparent pixel is within `distance` sprite pixels of the polyline through `path`. `distance` is at least the host's declared bound for the path (8 percent of the longest segment in screen pixels plus the tremor, divided by the zoom, rounded up) and the runner refuses a path whose bound exceeds 3: strokes stay short or the zoom high |
| `count: {rgba, min, max}` | the number of pixels of the colour lies in the range |
| `colours: [rgba...]` | the set of distinct non-transparent colours equals the list |
| `transparent: [[x, y]...]` | each listed pixel has alpha 0 |
| `bbox: [x0, y0, x1, y1]` | the bounding box of the non-transparent pixels equals the box (a shape tool touches the sides of the box between its press and release pixels) |
| `symmetric: [horizontal, vertical]` | the set of non-transparent pixels is its own mirror image about the vertical and the horizontal axis of its bounding box (an ellipse inscribed in a box) |
| `changed_since: <phase id>` | (journeys, `file` checks) the decoded content differs from the file's content at the end of that phase |

A colour a check expects comes from the specification (the palette or the colour table the swatch index selects), not from the colour the script clicked. A number the check states was derived from the specification or from the oracle, not read off the first successful run. The oracle that
produced it is named in `because`. **A golden recorded from the application's own output is not an assertion**: it would encode whatever
the application does, bugs included. The only goldens in this layer are the screenshots of section 5.3, each with a review record, and a
`sha256` of a file whose bytes a format fixes.

### 4.3 What an agent's judgement becomes

An authoring agent looks at the evidence (the canvas PNG enlarged, the screenshot, the transcript) and judges that the result is right. That judgement is
captured as a check before the scenario is committed, by one rule: **the agent writes down what it saw as an assertion that would have failed had
the result been wrong, and shows the check failing against a deliberately wrong input** (the mutation step of section 8). Agent opinion that no
assertion can state (a colour looks off, a layout feels wrong) is a `human` check, which records a review and never counts the capability
as proved; the capability stays uncovered until a code check exists or the specification states the property so that one can.

## 5. Evidence and the runner

### 5.1 Layout

`tools/eidovra-e2e/e2e.py` writes, per run, `<out>/<run id>/<scenario id>/`:

| File | Contents |
|---|---|
| `scenario.yaml` | the scenario as run (copy) |
| `intent.txt` | the intent script as run |
| `trace` | the platform recording (`format 2`) of the run |
| `transcript` | the event and effect transcript |
| `egui.log` | per-frame egui input (`--egui-log`) |
| `canvas-<id>.png` | each canvas a `canvas` check names, at the end of the run |
| `view.json` | the final frame as nodes, when the host dumps it |
| `shot.png`, `shot.delta.json` | the window screenshot and its delta to the golden (windowed subset) |
| `checks.json` | each check: id, kind, proves, verdict, the measured values and, on failure, the first differing item |
| `result.json` | the scenario verdict (section 5.2), wall time, peak memory, exit codes, the sha256 of every file above |

`<out>/<run id>/report.json` and `report.md` hold the per-capability table. A run id is the UTC date and a counter. Evidence is data of the run, not of the repository: it is not
committed. The SHA-256 of an evidence file is the file's integrity record for that run, not a VER content hash (`ADR-1112` governs goldens and reviews);
the runner is standard-library Python and the standard library has no BLAKE3.

### 5.2 Verdicts

| Verdict | Meaning |
|---|---|
| `pass` | the run finished, `replay` is identical and every check holds |
| `fail` | the application ran and a check does not hold, the replay differs, or the application exited with an error that is not a missing widget |
| `not-built` | a `needs` id is not on screen (the intent stops with `widget N is not on screen` or `no menu holds entry N`, and N is in `needs`), the driver is not built, or `requires_host` is missing |
| `unauthored` | the capability has no primary scenario (counted from the inventory, never run) |
| `unreviewed` | the run would be `pass` but the scenario is `unrun` (section 3.1 rule 7); it does not count as proof |
| `blocked` | the run could not start (no application, heavy slot busy for the limit, memory cap hit); the report names the reason |

The runner keeps the last verdict of each scenario and reports a scenario that was `pass` and is now `not-built` as `regressed`, so a removed widget is not a quiet gap. `tools/eidovra-e2e/known-gaps.yaml` lists the scenarios whose capability the application does not build although every widget they name is on screen (a menu entry with no route): a listed scenario that fails is reported `not-built` with the entry's reason, and one that passes is reported `fail` until the entry is removed, so the list cannot hide a built capability. `not-built` is for the application's gap, `fail` for a defect. A scenario that stops on a widget that is not in its `needs` fails: it names a widget the author did not expect to be missing. A `needs` list is therefore the author's statement of what the capability is built on, and a scenario whose `needs` are all present
and still stops is an application defect. The line between the two is fuzzy for a widget that exists only after an earlier step (a dialog field): the runner reports the missing id and the last step that ran, and the author lists in `needs` the id of that opener as well.

### 5.3 The windowed subset

A scenario with `windowed: true` is run once more in a real window (`noema-app window --drive <trace> --strict --close-after-drive --one-pixel-per-point --size WxH --shot shot.png`), driven by the trace the headless run recorded,
and its screenshot is compared, through decoded pixels and never PNG bytes (`ADR-1112`), with the stored golden `tools/eidovra-e2e/goldens/<adapter>/<id>.png`. The windowed run proves two things the headless run cannot: that the real window,
GPU and egui-winit translation give the same result (`--strict` fails the run when the injected events differ from the mirror translation), and that what is drawn is what the check read.

- A golden is per GPU adapter (the pixels depend on it; the host's input-injection notes). A missing golden for the adapter is `not-built`, never a pass, and the run writes the candidate to `shot.png` for review.
- Tolerance is a `PixelDelta` ([numerics.md](numerics.md) section 2): `max_channel_delta` at most 2 and `mismatched_fraction` at most 0.002 unless the scenario states tighter. A golden is accepted by a review record as in [golden-snapshot-subjective.md](golden-snapshot-subjective.md) section 4, and a code check of the same scenario (`canvas`, `view` or `file`) must hold, so a golden never stands for a result alone; until the host dumps the view tree, a scenario whose subject is only chrome (tool strip, theme) has no code check and stays `not-built` with `requires_host: view-dump`.
- The subset is the scenarios whose capability is about what the window draws (theme, zoom, the tool strip, a panel's layout): at most one in ten of the scenarios, and none whose only proving check is a canvas pixel (that proof is already made headless).

### 5.4 Running

```
python -I tools/eidovra-e2e/e2e.py run   --app <noema-app.exe> --out <dir> [--only ID,...] [--area ase|prd|ui] [--windowed] [--mem-gb 6] [--wall 300]
python -I tools/eidovra-e2e/e2e.py report --out <dir>/<run id>
python -I tools/eidovra-e2e/e2e.py list                      # the inventory with its primary scenario and last verdict
python -I tools/eidovra-e2e/e2e.py selftest                  # the runner's own checks (oracles, PNG decoder, verdict rules)
```

- **The runner builds nothing.** The application is named by `--app`; the coordinator builds it from the Noema master that emitted the specification under test (the build recipe is the round's, `tools/eidovra-spec/ledger-WG-6851.md`).
- **Heavy-slot rules.** An application run is a heavy step. The runner refuses to start while a `lake`, `lean`, `cargo`, `rustc` or `noema-app` process is running that is not its own and waits up to 20 minutes, re-checking each minute, then reports `blocked`. It runs scenarios one at a time, each in one process under a Windows job object with a memory cap (at most 6 GB) and a wall limit, with `CARGO_BUILD_JOBS=2` in the environment for anything it spawns.
- **No real-OS driver.** The runner never uses the `os-input` driver, `SendInput` or the person's mouse and keyboard; the window run replays the recorded trace through the host's injection (input-injection.md section 4).
- **The run is deterministic.** The same scenario, seed, application and screen give the same trace, canvas and verdict. A scenario whose verdict changes between two runs is a defect of the scenario or the application and is reported as `flaky` with both verdicts, never retried until it passes.
- **Order and batching.** A run executes the selected scenarios in id order, one application process per scenario (a scenario starts from the blank start-up document, so no state crosses). A round runs the whole headless set once, then the windowed subset once, then the mutants of the passing scenarios, then only the failures again.

## 6. Budget

The cost of a run is its application runs, and a headless scenario is one `record` and one `replay` of the same trace. Measured by the pilot, on a machine shared with other builds: 12 to 40 s wall for a single-launch scenario (one `record`, one `replay`), 70 to 80 s for the longest (a stroke, a fill, three drawing steps), under 1 s for a scenario that stops at a widget that is not on screen, and a peak working set of the application of at most 0.01 GiB as the job object reports it. Each stored mutant adds one `record`. The ledger of the work that introduced this layer records the numbers.
The cost model is: `scenario cost = start + frames * per-frame` for `record`, the same for `replay`, plus decoding and checking (a few milliseconds). The rules that keep a full run practical, whatever the numbers:

1. A scenario reaches its state by the shortest sequence of intents a person would use, and starts from the start-up document. A scenario that creates a project, a sprite, a layer and a palette entry before its own subject is wrong when the subject can be reached from the start-up document.
2. At most 6 primary capabilities per scenario; most have 1. A scenario that proves several shares one set-up: for example one drawing session proves Line, Rectangle and Ellipse in turn on one canvas.
3. At most 200 intent lines (the validator counts them) and at most 60 s of virtual time (the runner measures it from the trace) per scenario.
4. The windowed subset is at most one in ten scenarios.
5. A failing scenario is rerun once to detect flakiness; both verdicts are reported and a differing pair is `flaky` (section 5.4), never retried until it passes. A passing one is not rerun in the same round. Mutants run only on scenarios that pass, record only, and are not part of the routine headless set.

## 7. The coverage check

### 7.1 What `specval` checks

`tools/specval.py` generates the inventory (section 2), loads every scenario file, and reports:

1. a scenario file that does not parse, lacks a field of section 3, has an `id` that is not its file name, lists more than 6 primary capabilities, lists a capability that is not in the inventory, has a check without `proves` and `because`, of an unknown kind, or a `canvas` check with no positive assert, has more than 200 intent lines, or has a primary capability that no check proves (`human`, `screenshot` and `replay` checks do not prove);
2. a capability that is the primary capability of two scenarios (always an error: one proof only);
3. a capability that is the primary capability of no scenario: **tracked, not an error, until the flip below**, and printed as the line `e2e capabilities: N, with a primary scenario: M, missing: K`.

### 7.2 The tracked count

While scenarios are being authored the line above is the measure. It is printed on every run so that the count of missing capabilities is monotone: a change that adds a capability adds a missing one, which is visible in review.

### 7.3 The flip to an error

`COVERAGE_MODE` in `tools/e2e_inventory.py` is `tracked` until the authoring programme reaches `missing: 0`. The coordinator then sets it to `error` in the same change that records the programme as complete; from then on rule 3 of section 7.1 is an error naming the file and line of the row, and a new capability without a scenario fails `specval --check`. The negative fixtures
of [validator-fixtures.md](validator-fixtures.md) for this rule run in `error` mode.

## 8. The agent loop that authors a scenario

Agents author, run and check first; then everything is a script. For one capability (or a small group of related ones):

1. **Read** the capability's sources (the parity row and its cited files, or the product requirement and its criteria, or the panel file) and find the widget ids and the visible result the specification states, and derive each expected value from them before running anything.
2. **Write** the intent as a person would do the task from the start-up document, and `needs` from the ids it uses.
3. **Run** it with the runner on the real application (`run --only <id>`), inspect the evidence files, and decide whether the application did the right thing by the specification, not by what it did.
4. **If the application is wrong or the capability is not built:** a missing widget is `not-built` and is left that way (the scenario is committed with `unrun: true`, its intent and checks, so that it flips to `unreviewed` when the capability is built and is reviewed then). A wrong result is an application defect: diagnose it as a flaw of the specification (an under-specified rule, an inconsistent table), fix it in the specification at the root, regenerate; never patch the scenario to agree with the defect, never weaken a check. A flaw outside the author's area is filed with the check that shows it, as a task.
5. **Capture the judgement** as checks (section 4.3): an assertion per claim, each `because` an oracle or a rule of the specification.
6. **Mutate**: write the `mutants` of section 3.1 rule 6 (the `no-gesture` mutant, and a wrong colour, a wrong tool or a point moved by one pixel), run them, and show each failing its checks. A check that does not fail on its mutants is rewritten. The mutants are stored in the scenario, so a gamed or missing mutation is a runner refusal, not a claim in a report.
7. **Commit** the scenario file only. From here the scenario runs without an agent; a later failure is read from `checks.json`.

A reviewer of a batch of scenarios reads each for the three failures of this layer: a check that reads the script (it would pass whatever the application did), a golden that came from the application, and a scenario that tests more than its capability.

## 9. What the host must provide, and what it does not yet

| Need | State | Consequence |
|---|---|---|
| Intent scripts with the human-input model, recorded as platform traces, replayable headless and windowed | built (WG-6850) | all scenarios |
| Canvas readback at the end of a headless run (`record --canvas ID:PNG`) | built | the `canvas` kinds |
| A dump of the final frame's widget tree (`record --view-dump FILE`: id, kind, label, enabled, selected, canvas size) | not built | `view` checks; the pilot shows tool selection and palette state through their canvas consequence instead; filed as a host gap in the ledger |
| Writing an exported file under a granted directory in a recorded run | built for `app.write_file` grants (`--grant-write DIR`); the export workflow is not in the application | `file` checks of the export capabilities are `not-built` |
| CLI and MCP drivers in the application | not built | `cli`, `mcp` scenarios are `not-built` |
| Save, open, close and relaunch (journeys, section 3.5): File > Save, Save as, Open and Close routed in the application with their file dialogs; a host read operation (`read_file`, granted by directory); a host write that takes bytes (`write_file` takes a string today); the scripted picker driven from the command line (`--pick PATH`, repeated; `record` has one fixed answer today); a read grant (`--grant-read DIR`) | none built: ledger WG-6851 row 3 states there is no open, save or host read yet | every journey is `not-built`; the first journey needs exactly the list in the ledger of WG-6859 |
| Undo and redo through the Edit menu | not routed in the application at this point (the ledger of the pilot records the check) | the scenario for them is `not-built` while the entries are absent |

## 10. Requirements

### REQ-VER-025 — Every capability has one primary end-to-end scenario

- **Statement:** The specification tree generates an inventory of end-to-end capabilities, and the validator checks that each capability is the primary capability of exactly one scenario, that every scenario file follows the format of section 3, and that every claimed capability is proved by a check.
- **Priority:** must

#### AC-VER-025.1 — The inventory is generated and stable

- **Criterion:** `tools/e2e_inventory.py` generates the same inventory (same ids, sources and order) in two runs over the same tree, every id matches `cap:<source>.<name>` with lower-case letters, digits and hyphens, no two rows have one id, and the count of rows equals the sum of the rows of the sources of section 2.1, in 100 % of runs.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("spec-tree", "the committed specification tree")].
reference := [ver.e2e_source_row_count()].
expect := [ver.e2e_inventory_count() == ver.e2e_source_row_count(), ver.e2e_inventory_ids(1) == ver.e2e_inventory_ids(2), ver.e2e_inventory_ids_unique()].
```

#### AC-VER-025.2 — A missing, doubled or unproved scenario is reported

- **Criterion:** On the negative fixtures of the validator (a capability with no scenario in `error` mode, a capability that two scenarios claim, a scenario that names an unknown capability, a primary capability that no check proves, a check of kind `transcript-echo`, a scenario with seven primary capabilities), `tools/specval.py` reports exactly the stated error for each fixture, and in `tracked` mode reports the count of missing capabilities and no error for a missing one, in 100 % of fixtures.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("validator-fixtures", "the e2e fixtures of validator-fixtures.md")].
reference := [ver.e2e_expected_reports()].
expect := [ver.specval_report(F) == ver.e2e_expected_report(F)].
```

#### AC-VER-025.3 — The specification tree has a scenario for every capability

- **Criterion:** In `error` mode, `tools/specval.py --check` over the committed specification tree and scenario directory reports zero capabilities without a primary scenario.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("spec-tree", "the committed specification tree"), fixture("e2e-scenarios", "the committed scenario directory")].
reference := [ver.e2e_inventory_count()].
expect := [ver.e2e_uncovered_count() == 0].
```

### REQ-VER-026 — Scenarios run from scripts alone and leave evidence

- **Statement:** The runner executes every scenario headless from its script without an agent, stores the evidence of section 5.1 for each, decides each verdict by its checks, reports per capability the verdicts `pass`, `fail`, `not-built`, `unauthored`, `unreviewed` and `blocked`, and a scenario for a capability the application does not build is `not-built`, never `fail` and never `pass`.
- **Priority:** must

#### AC-VER-026.1 — A built capability passes from the script alone

- **Criterion:** For every scenario whose `needs` are all shown by the application, the run gives verdict `pass`, the replay of its trace gives an identical transcript, and the evidence files of section 5.1 exist with their recorded SHA-256, in 100 % of such scenarios.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("e2e-scenarios", "the committed scenario directory"), fixture("application", "the built application")].
do := [ver.e2e_run(S)].
expect := [ver.e2e_verdict(S) == "pass", ver.e2e_replay_identical(S), ver.e2e_evidence_complete(S)].
```

#### AC-VER-026.2 — A check fails when the result is wrong

- **Criterion:** For every mutant of each scenario of the pilot set (the `no-gesture` mutant and each stored mutant), the run gives verdict `fail` with the failing check named in `checks.json`, in 100 % of the mutations of the set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("e2e-scenarios", "the pilot set"), fixture("application", "the built application")].
do := [ver.e2e_run(ver.e2e_mutated(S))].
expect := [ver.e2e_verdict(ver.e2e_mutated(S)) == "fail", ver.e2e_failed_check_named(ver.e2e_mutated(S))].
```

#### AC-VER-026.3 — A capability that is not built is reported as not built

- **Criterion:** A scenario whose `needs` list names a widget id the application does not show gives verdict `not-built`, a scenario whose intent stops on a widget outside its `needs` gives `fail`, and a capability with no scenario gives `unauthored`, in 100 % of the fixtures.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("e2e-scenarios", "the verdict fixtures: a missing needed widget, a missing unlisted widget, no scenario"), fixture("application", "the built application")].
do := [ver.e2e_run(S)].
expect := [ver.e2e_verdict(S) == ver.e2e_expected_verdict(S)].
```

#### AC-VER-026.4 — A journey carries a document across restarts and the files are what the format says

- **Criterion:** For every journey whose host needs are built, the phases run in order as separate processes against one per-run directory, no path outside that directory is read or written, each `file` check decodes the file the phase left and its assertions hold, the next phase's canvas check shows the loaded pixels equal to the pixels saved, and the final file differs from the first by exactly the edit, in 100 % of such journeys; a journey whose host needs are missing is `not-built`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("e2e-scenarios", "the committed journeys"), fixture("application", "the built application")].
do := [ver.e2e_run(J)].
expect := [ver.e2e_verdict(J) == "pass", ver.e2e_paths_confined(J), ver.e2e_loaded_equals_saved(J), ver.e2e_final_file_is_edit(J)].
```

## 11. Tests

### TEST-VER-135 — Inventory and coverage rules

- **Verifies:** AC-VER-025.1, AC-VER-025.2, AC-VER-025.3
- **Method:** conformance. Generates the inventory twice and compares ids and the source row counts; runs the validator on the e2e negative fixtures in both modes; in `error` mode runs it over the committed tree and scenario directory.

### TEST-VER-136 — Scenario runs, mutations and verdicts

- **Verifies:** AC-VER-026.1, AC-VER-026.2, AC-VER-026.3, AC-VER-026.4
- **Method:** integration. Runs the headless set and the journeys on the built application with `e2e.py run`; reruns the pilot set with one mutation each; runs the verdict fixtures. Runs in the heavy tier by the coordinator on the stack tip, once per round (section 5.4); never in the routine tier.

## 12. Limits and open points

- The inventory has 437 rows at the time of writing and the rows that the specification gains are added by the generator, not by hand.
- The grain of the parity rows (240 capabilities from the matrices) is the owner's reading of "every capability". It is a parameter of `inventory()`: changing it to one capability per matrix section changes no scenario file format, only which ids exist.
- A capability that no person can drive at the application's current state is `not-built`; the count of `not-built` scenarios is the programme's measure of how much of the specification the application has.
- Open for the owner: a stable row key for repeated slugs; the grain of the part-D preferences and session files and of each parity-gap file (one capability each, so one scenario must hold one check per setting group or gap row, which a reviewer enforces and the validator cannot); a capability that needs a restart has no `start` other than `startup`.
- The decoders of the `file` check (`pixel-editor`, `pack`, `gif`) are written from the format specifications when the first journey of that format is authored; a journey whose decoder is missing is `not-built`.
- The `view`, `cli`, `mcp` and `file` kinds are specified here and wait for the host and the application (section 9).
