# ui:ws.procedural_synthesis — Procedural synthesis workspace

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-670..679. Mockup: [../mockups/procedural-synthesis.svg](../mockups/procedural-synthesis.svg).

## 1. Purpose

Author and run generators: build or edit an Eidos generator graph, set its parameters and seed, evaluate it as a job, inspect the output, resolve conflicts with manual edits, and bake a result when the author wants it stored (brief scenarios "Creature synthesis", "Interactive vegetation"). The workspace never stores generated nodes: generator output lives in the derived store (ADR-0206) and only `cmd:bake.instance` copies it into the project.

## 2. Default panel arrangement

The default tree of this workspace is `preset(procedural_synthesis)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1). This document does not restate it. The groups of the preset, in tree order, are: the left dock, one group (`ui:panel.project_explorer`, `ui:panel.asset_browser`), `H[a=300, b=*]`; the centre column `V[a=*, b=300]` holding the Document group (DOC, with `ui:panel.viewport`, the live preview of the active output) above the generator group (`ui:panel.generator_graph`, `ui:panel.generator_source`, `ui:panel.gen_shader_editor`); and the right dock `H[a=*, b=340]`, `V[a=520, b=*]`, holding the parameters group (`ui:panel.generation_params`, `ui:panel.properties`, `ui:panel.gen_bake`) above the group `ui:panel.gen_graph_inspector` (the debugger), `ui:panel.performance`, `ui:panel.jobs`, `ui:panel.log`. WG-6849 changed two sizes of the shipped tree (generator group 300 instead of 260, first right group 520 instead of 600) and added the tabs `ui:panel.gen_shader_editor`, `ui:panel.gen_bake`, `ui:panel.gen_graph_inspector` and `ui:panel.jobs`; the node library is a drawer of `ui:panel.generator_graph` (`panels/gen-graph-editor.md`), not a panel (ADR-1509). The image, material and effect extension of this workspace is [procedural-synthesis-images.md](procedural-synthesis-images.md); it states no second arrangement.

Primary panel: `ui:panel.generator_graph`.

The job state and progress are always in the status bar (section 3); `ui:panel.jobs` lists every job of the workspace. Conflicts (section 7.1) are a section of `ui:panel.generation_params`. Mockup: [../mockups/procedural-synthesis.svg](../mockups/procedural-synthesis.svg).

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(procedural_synthesis)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Project explorer and asset browser | 48, 56, 300, 1000 | 48, 56, 300, 688 | 48, 56, 200, 560 |
| DOC group | 353, 56, 1222, 695 | 353, 56, 668, 383 | 253, 56, 542, 435 |
| Viewport | 353, 80, 1222, 671 | 353, 80, 668, 359 | 253, 80, 542, 411 |
| Generator graph, source and shader | 353, 756, 1222, 300 | 353, 444, 668, 300 | 253, 496, 542, 120 |
| Generation parameters, properties and bake | 1580, 56, 340, 520 | 1026, 56, 340, 520 | 800, 56, 200, 560 |
| Graph inspector, performance, jobs and log | 1580, 581, 340, 475 | 1026, 581, 340, 163 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 300 − 340 = 1222`; DOC height `995 − 300 = 695`; right groups 520 and `995 − 520 = 475`.
- 1366×768: no collapse step. Centre width `1308 − 640 = 668`; DOC height `683 − 300 = 383`, so the viewport is 359 high, above the 320-point floor and the floor rule of `index.md` section 10 does not fire. The right dock's first group is `clamp(520, 120, 563) = 520` (`docking.md` section 5.2) and the lower group is `683 − 520 = 163` high.
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The left dock has one group and no rail; the lower right group becomes the 24-point rail outside the 200-point right dock. Centre width `976 − 200 − 5 − 5 − 200 − 24 = 542`; DOC height `560 − 120 − 5 = 435`. Splitters: x 248 to 253, x 795 to 800, y 491 to 496. The viewport is 542 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Evaluate (runs `cmd:generator.evaluate` as a job), Cancel (`cmd:job.cancel` on the active job; enabled only while a job runs), Bake instance (`cmd:bake.instance`), Seed field with dice button (section 8), Output selector (`qry:generator.output` list), Show bounds, Show parts, Show colliders toggles (viewport display, session); the preview Frame field with Play and the Loop indicator (session, `qry:generator.probe` per released frame; `procedural-synthesis-images.md` section 3), and the Live preview toggle (session: the auto-evaluate of section 7).
- **Tool strip:** Select, Pan, Zoom, Measure (viewport tools only; no pixel tools). Measure is a session tool: a drag shows the distance between two points in world units in the status bar. It creates no command and no history entry.
- **Status bar:** job state and progress, output size in parts and triangles, fuel used against the `ResourceLimits` (from `qry:generator.status`).

The Regenerate button of earlier drafts is removed: Evaluate is the only evaluation control. Regenerate with the current seed is Evaluate.

## 4. Task-specific tools

- **Graph editor** (in `ui:panel.generator_graph`): node add (from the catalogue), node delete, edge connect and disconnect. Each change is a `cmd:generator.replace_source` built from the graph's text form (the canonical graph is `GenGraph`, ADR-0250; the editor writes the graph through the owner's command, never by editing text directly).
- **Node positions:** a node drag is the presentation record `Generator::layout` of SYN (`synthesis/instances-and-versioning.md` section 2.0; rulings-r1 R4.6). The position is part of the generator record next to its source, is saved with the document, is undoable, and is not hashed or part of any version. A node drag previews in the editor and commits once on release with `cmd:generator.graph_edit` carrying one `GraphEdit::MoveNode { key, pos }` (`synthesis/commands.md` section 1 and 3). Undo restores the previous position with the source, as `commands.md` section 3 states.
- **Source view** (`ui:panel.generator_source`): the Eidos text of the graph, produced by `qry:generator.format`. Editing the text commits on blur or Ctrl+Enter through `cmd:generator.replace_source`; a parse error keeps the text and shows the synthesis parse-error code inline under the text, with no command applied.
- **Parameter editor** (`ui:panel.generation_params`): one row per parameter of the instance, with a control chosen by its type (number field, slider, choice, colour index, boolean).

## 5. Components

```
ProceduralSynthesisWorkspace
├─ ToolOptionsBar: EvaluateButton, CancelButton, BakeButton, SeedField (with dice), OutputSelect, ViewToggles
├─ ToolStrip (viewport tools)
├─ DockArea
│  ├─ ProjectExplorer / AssetBrowser (drag an asset into the viewport: scene placement is out of this workspace)
│  ├─ Viewport (generator output, bounds and part overlays)
│  ├─ GeneratorGraph (node canvas, node library drawer, node previews) / GeneratorSource (text) / ShaderEditor
│  ├─ GenerationParameters (rows, Conflicts section) / Properties / Bake
│  ├─ GraphInspector (debugger: node, probes, environment) / Performance
│  └─ Jobs (ui:panel.jobs) / Log (diagnostics with location)
└─ StatusBar
```

## 6. Interaction state diagram (main task: change a parameter and regenerate)

`Idle` → (parameter committed) `Dirty` → (Evaluate, or the auto-evaluate timer of section 7) `Queued` (job created, `Effect::Job`) → `Running` (progress from `qry:generator.status`) → `Done` (viewport shows output) or `Failed` (log shows the error code and location) → `Idle`. Cancel from `Queued` or `Running` → `Cancelled` → `Idle`; a result of a cancelled job is ignored (contracts §14).

While `Running`, a second parameter commit makes the state `Dirty` again. The commit does not cancel the running job; its result is applied only if its input hash equals the current input hash. When the pending input becomes due, the job policy of index section 18 applies: `cmd:job.cancel` is issued for the running job, the pending input starts one new job, and at most one pending input is held per instance.

## 7. Parameter commit rules

- Number fields and sliders: a commit happens on release (slider) or Enter/blur (field). Dragging a slider shows the value only; no command is emitted until release.
- Choice and boolean controls commit at once.
- Auto-evaluate is a session preference, on by default. Each parameter commit that leaves the state `Dirty` with auto-evaluate on is one `Command::Transaction` (contracts §4) holding the parameter command and `cmd:app.timer_set` with key `ui.eval.` followed by the 26-character lowercase body of the instance id (`architecture/commands.md` section 5, `type:TimerKey`; the body is the text form of `Id<GeneratorInstance>` without its prefix, lowercased, as `data-model/identity.md` section 2 decodes it) and `due` = the commit's `issued_at` + 250 ms. The transaction also sets `UiState.pending_eval`, an `OrdMap<Id<GeneratorInstance>, (ContentHash, Timestamp)>` entry for the instance holding the new input hash and `deadline_tick`, with `deadline_tick` equal to that `due`. One entry per instance is held, so a second pending input of the same instance replaces the first, as the one timer per instance does. A later commit of the same instance replaces the keyed timer (`cmd:app.timer_set` replaces a timer with the same key), so one timer per instance is armed at any time. Finalisation of each such transaction emits `Effect::Timer(TimerRequest::WakeAt(e))` when the armed wake changes (`architecture/runtime.md` section 5), so every commit that moves the armed wake issues one `WakeAt` request. The tick subscriber `ui.pending_eval` (`architecture/state-model.md` section 2.4) reads and writes only `UiState.pending_eval` and `UiState.eval_due: OrdMap<Id<GeneratorInstance>, ContentHash>`. Its `on_tick(state, now')` acts on each entry whose `deadline_tick` is at most `now'`: it removes the entry from `pending_eval`, records the held input hash in `eval_due` for the instance. It emits no effect; the `DomainEvent::TimerFired` for the `ui.eval.` key is emitted by `cmd:app.tick` (`architecture/commands.md` section 5, step 3). An entry whose deadline is greater than `now'` is left as it is, and a Tick before every deadline returns the state unchanged with no effects. The boundary observes an `eval_due` entry and, as its own envelopes, issues `cmd:job.cancel` for a running job of that instance (section 6), then `cmd:generator.evaluate` with the instance and the held input hash, which starts exactly one job. When auto-evaluate is off, the user presses Evaluate, `pending_eval` is not set and no timer is set.

**`ui.pending_eval` as a definition (WG-6739).** The `on_tick` of the bullet above restated: `ui.pending_eval_on_tick(State, NowC)` is `Ok` of the pair of the state and no effects, where the state is `State` with every entry of `UiState.pending_eval` whose `deadline_tick` is at most the clamped `NowC` removed from `pending_eval` and its held input hash recorded in `UiState.eval_due` under the instance (an earlier `eval_due` entry of that instance is replaced). The entries are visited in the key order of `pending_eval`, which the result does not depend on (each key is its own entry); an entry whose deadline is greater than `NowC` is left as it is, so a tick before every deadline returns `State` unchanged. The subscriber returns no `Err`.

```noema ui.pending_eval
def ui.eval_step :: timestamp -> ui_state -> id(generator_instance) -> ui_state.
ui.eval_step(NowC, U, K) :=
    case(map.find(pending_eval(U), K), [
        None() => U,
        Some(E) => ( ui.ts(snd(E)) =< ui.ts(NowC)
                     -> ui_state.with_eval_due(ui_state.with_pending_eval(U, map.remove(pending_eval(U), K)), map.insert(eval_due(U), K, fst(E)))
                     ; U ) ]).

def ui.pending_eval_on_tick :: app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
ui.pending_eval_on_tick(State, NowC, Requester) :=
    Ok(( app_state.with_ui(State, array.fold(ui.eval_step(NowC), ui(State), map.keys(pending_eval(ui(State))))), tick.no_effects )).
```

### 7.1 Conflicts after regeneration

Brief section 21 requires the user to regenerate anatomy and reconcile the modifications. After a `Done` result, reconciliation has already run automatically (`editor/non-destructive/reconciliation.md` section 1), so the Conflicts section of `ui:panel.generation_params` lists every EDIT conflict left open for the instance (its override anchor, the old and new target, and its state). The user does not start a reconciliation; the section offers only the EDIT resolutions that the user chooses, each one command: `cmd:conflict.keep` (keep the override as is, `ui:control.generation_params.conflict_keep`), `cmd:conflict.reanchor` (attach it to the new structural key, `ui:control.generation_params.conflict_reanchor`), `cmd:conflict.discard` (remove the override, `ui:control.generation_params.conflict_discard`) and `cmd:conflict.bake` (store the conflict's output in the project, `ui:control.generation_params.conflict_bake`, offered for a conflict that the author wants stored). The Reconcile action is absent from this section, because `cmd:conflict.reconcile` has `UI: none` (`editor/non-destructive/conflicts-commands.md`, `cmd:conflict.reconcile`). The default placement is the first row; the keyboard path is Tab into the list and Enter on the chosen row's action. Each resolution is one history entry.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Parameter committed | `cmd:generator.instance_set_params` | one entry |
| Seed field committed | `cmd:generator.instance_set_seed` | one entry |
| Seed dice pressed | `cmd:generator.instance_set_seed` (section 8.1) | one entry |
| Version selector changed | `cmd:generator.instance_set_version` | one entry (catalog migration rules, ADR-0258) |
| Evaluate, or the auto-evaluate timer | `cmd:generator.evaluate` (job) | none (derived) |
| Cancel | `cmd:job.cancel` | none |
| Graph edit committed | `cmd:generator.replace_source` | one entry |
| Node position released | `cmd:generator.graph_edit` with one `GraphEdit::MoveNode` (SYN presentation record, section 4) | one entry (restores `Generator::layout`) |
| Bake instance | `cmd:bake.instance` | one entry (EDIT) |
| New generator | `cmd:generator.create` then `cmd:generator.instance_create` | one entry (one transaction) |
| Delete instance | `cmd:generator.instance_delete` | one entry |
| Conflict resolution (section 7.1) | `cmd:conflict.keep`, `cmd:conflict.reanchor`, `cmd:conflict.discard`, `cmd:conflict.bake` | one entry each |
| Output selector | none (session) | none |
| View toggles | none (session) | none |

### 8.1 Seed dice

The dice is a boundary action. The boundary draws a new 64-bit seed from OS entropy (or from a session counter, at the boundary's choice), then sends `cmd:generator.instance_set_seed` with that value as its payload. The core receives the value as data and never draws it (contracts §12). The same command entry records the seed value it set, so undo restores the previous seed exactly.

## 9. Focus and keyboard

- Opening the workspace focuses the graph canvas. Arrow keys move the node selection; Enter opens the selected node's parameters in the parameter editor and focuses its first control.
- Ctrl+Enter in the source view commits; Escape reverts uncommitted text to the last committed text.
- F5 evaluates; Shift+F5 cancels the running job (native profile; keymap defaults per ADR-0497; the chord is a rebindable keymap entry). The `browser` profile binds neither chord, because F5 is reserved for reload (platforms/browser-host.md section 9.1): Evaluate is the Evaluate button of the tool-options bar and `ui:menu.generate.evaluate`, and Cancel is the Cancel button (index.md section 18, AC-UI-656.2). A user may bind either chord in preferences.
- Tab order inside the parameter editor follows the parameter order of the instance; no control is skipped.
- Conflicts: Tab from the parameter list reaches the Conflicts section; Up and Down move between conflict rows; Enter runs the row's default action.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both side docks are 200 wide. The lower right group (graph inspector, performance, jobs, log) becomes a 24-point rail at the window's right edge.
- `H` minimal (640 to 719): step 3. The generator group (bottom dock) is 120 high; the graph panel then shows its node library drawer closed and scrolls the canvas.
- `1366×768`: no step; the viewport is 359 high. Rectangles are in section 2.

## 11. Native and browser

- Native jobs run on the thread pool; browser jobs run in the Web Worker pool (ADR-0908) and show the same progress rows.
- A worker crash shows `err:platform.worker_failed` in the Jobs panel and retries the job once (ADR-0908).
- Browser: a generator run requires no network; output is identical by construction: the generator is one definition emitted for both hosts (ADR-0015), with f64 domain numerics (ADR-0008).

## 12. End-to-end walkthrough (creature synthesis, steps 1 to 7)

1. The user chooses the workspace from Window > Workspace. `cmd:workspace.activate` applies the layout; no document changes.
2. The user creates a fauna generator instance from the catalogue: `cmd:generator.create` and `cmd:generator.instance_create` run in one transaction; the instance appears in the explorer.
3. The user sets the leg count to 4 in the parameter editor and releases the Enter key: `cmd:generator.instance_set_params`. The state goes `Dirty`, and the 250 ms auto-evaluate timer makes the state `Queued`.
4. The job runs; the Jobs panel shows progress; the viewport shows the output on `Done`. The output is not stored in the project.
5. The user edits a leg's modifications by hand in the sprite or override layers and then changes the leg count to 6, which regenerates the anatomy. The Conflicts section lists the two overrides whose structural keys changed.
6. Reconciliation has run automatically after the Done result. The user chooses Reanchor on the first conflict (`cmd:conflict.reanchor`) and Keep on the second (`cmd:conflict.keep`), each one history entry.
7. The user presses Bake instance (`cmd:bake.instance`), which stores the reconciled output as project content; the output is then in the project.

## 13. Requirements and acceptance criteria

### REQ-UI-670 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-670.1 — Rectangles

- **Criterion:** Each region's rectangle equals the tables of section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("procedural_synthesis")].
do := [open_workspace("ws.procedural_synthesis")].
expect := [region_rect("project_explorer_and_asset_browser", 1920, 1080) == rect(48, 56, 300, 1000), region_rect("project_explorer_and_asset_browser", 1366, 768) == rect(48, 56, 300, 688), region_rect("project_explorer_and_asset_browser", 1024, 640) == rect(48, 56, 200, 560), region_rect("doc_group", 1920, 1080) == rect(353, 56, 1222, 695), region_rect("doc_group", 1366, 768) == rect(353, 56, 668, 383), region_rect("doc_group", 1024, 640) == rect(253, 56, 542, 435), region_rect("viewport", 1920, 1080) == rect(353, 80, 1222, 671), region_rect("viewport", 1366, 768) == rect(353, 80, 668, 359), region_rect("viewport", 1024, 640) == rect(253, 80, 542, 411), region_rect("generator_graph_and_source", 1920, 1080) == rect(353, 756, 1222, 300), region_rect("generator_graph_and_source", 1366, 768) == rect(353, 444, 668, 300), region_rect("generator_graph_and_source", 1024, 640) == rect(253, 496, 542, 120), region_rect("generation_parameters_and_properties", 1920, 1080) == rect(1580, 56, 340, 520), region_rect("generation_parameters_and_properties", 1366, 768) == rect(1026, 56, 340, 520), region_rect("generation_parameters_and_properties", 1024, 640) == rect(800, 56, 200, 560), region_rect("performance_and_diagnostics", 1920, 1080) == rect(1580, 581, 340, 475), region_rect("performance_and_diagnostics", 1366, 768) == rect(1026, 581, 340, 163), region_rect("performance_and_diagnostics", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-670.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/procedural-synthesis.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("procedural_synthesis", Size)].
golden := stored_golden_image(workspace("procedural_synthesis"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [region_rects_of_image(golden) == section_2_rects("ws.procedural_synthesis", Size)].
```

### REQ-UI-671 — Parameter commits emit one command per gesture

- **Statement:** A slider drag emits no command until release; a release emits exactly one `cmd:generator.instance_set_params`.
- **Priority:** must

#### AC-UI-671.1 — Slider

- **Criterion:** A scripted drag of 300 moves emits 0 commands before release and 1 on release, with the released value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.procedural_synthesis"), parameter_slider()].
do := [drag_slider(300), release()].
expect := [commands_before_release == 0, commands_on_release == 1, command_value_on_release == released_value()].
```

#### AC-UI-671.2 — Debounce

- **Criterion:** Three parameter commits of one instance with `issued_at` 0 ms, 100 ms and 200 ms, each a transaction of section 7 with auto-evaluate on, leave one keyed timer `ui.eval.` followed by the instance body with `due` 450 ms (the timer of the second commit is replaced by the third) and emit three `Effect::Timer(TimerRequest::WakeAt)` requests, one per change of the armed wake (at 250, 350 and 450 ms). A `Command::App(AppCommand::Tick { now })` with `now` below 450 ms starts no job; the Tick with `now` = 450 ms emits exactly one `DomainEvent::TimerFired` for that key (from `cmd:app.tick`) and the subscriber leaves one `eval_due` entry holding the last input hash, with no effect of its own; the boundary's `cmd:generator.evaluate` for that entry then starts exactly one evaluation job.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.eval_timers(ui.debounced_state([0, 100, 200]))) == 1
        and ui.eval_timer_key(ui.debounced_state([0, 100, 200])) == str.concat("ui.eval.", ui.instance_body())
        and ui.eval_timer_due(ui.debounced_state([0, 100, 200])) == 450
        and ui.wake_at_requests([0, 100, 200]) == [250, 350, 450]
        and ui.timer_fired_events(ui.debounced_state([0, 100, 200]), 450) == [TimerFired(str.concat("ui.eval.", ui.instance_body()))]
        and ui.eval_due_entries(ui.debounced_state([0, 100, 200]), 450) == [ui.last_input_hash()]
        and array.len(ui.tick_effects(ui.debounced_state([0, 100, 200]), 450)) == 0
        and ui.boundary_jobs_started(ui.debounced_state([0, 100, 200]), 450) == 1)
    & all(N, ui.tick_time_below_due, holds(ui.jobs_started_by_tick(ui.debounced_state([0, 100, 200]), N) == 0)).
evidence := [concrete, exhaustive].
```

### REQ-UI-672 — Stale job results are discarded

- **Statement:** A job result is applied only when its input hash equals the current instance input hash.
- **Priority:** must

#### AC-UI-672.1 — Discard

- **Criterion:** Committing a parameter while a job runs and then delivering the old job's result leaves the viewport showing no result for the old hash and starts a new job.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.procedural_synthesis"), job_running(hash_old)].
do := [commit_parameter(new_value), deliver_result(hash_old)].
expect := [viewport_shows_result_for(hash_old) == false, new_jobs_started == 1].
```

### REQ-UI-673 — Derived output is never stored by this workspace

- **Statement:** Evaluate and the auto-evaluate timer never write nodes into the stored tree; only `cmd:bake.instance` does.
- **Priority:** must

#### AC-UI-673.1 — No stored nodes

- **Criterion:** After 10 evaluations with different seeds, the stored asset node count and canonical encoding of the document equal the values before the evaluations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.procedural_synthesis"), document_with_stored_nodes(), evaluation_seeds(10, distinct)].
do := [evaluate_with_seed(10)].
expect := [stored_asset_node_count_after == stored_asset_node_count_before, canonical_encoding_after == canonical_encoding_before].
```

### REQ-UI-674 — Source edits are atomic

- **Statement:** A source text that fails to parse applies no command and keeps the text in the editor.
- **Priority:** must

#### AC-UI-674.1 — Parse failure

- **Criterion:** Committing text with a syntax error emits zero commands, shows the parse-error code with a line and column under the text, and leaves the committed graph unchanged.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? "Committing text with a syntax error" names no text and no sample: it could mean every text that fails to parse (a universal claim that needs a generator and a sample size, which the text does not give), or one example text with a syntax error (a concrete check); which reading is intended, and if the first, what generates the invalid texts?

### REQ-UI-675 — Jobs show every active and recent job

- **Statement:** The Jobs view lists active jobs and the 50 most recent finished jobs with state and duration in milliseconds.
- **Priority:** should

#### AC-UI-675.1 — List bounds

- **Criterion:** With `ui:panel.jobs` open and 60 finished jobs, exactly 50 rows are shown; a running job appears above all finished rows.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.procedural_synthesis"), fixture("60 finished jobs"), fixture("60 finished jobs and one running job")].
do := [open_panel("ui:panel.jobs")].
expect := [array.len(job_rows(fixture("60 finished jobs"))) == 50, array.all(finished_rows(fixture("60 finished jobs and one running job")), R => row_index(running_row(fixture("60 finished jobs and one running job"))) < row_index(R))].
```

### REQ-UI-676 — Keyboard reach of the graph

- **Statement:** Every node, edge, parameter and conflict action is reachable from the keyboard.
- **Priority:** must

#### AC-UI-676.1 — Keyboard only

- **Criterion:** A keyboard-only script adds a node, connects it, sets one parameter, evaluates and resolves one conflict, with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.procedural_synthesis"), keyboard_only(true)].
do := [add_node_by_keyboard(), connect_edge_by_keyboard(), set_one_parameter_by_keyboard(), evaluate_by_keyboard(), resolve_one_conflict_by_keyboard()].
expect := [pointer_events == 0, node_added == true, edge_connected == true, parameter_set == true, evaluated == true, conflict_resolved == true].
```

### REQ-UI-677 — Layout at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint of the index.
- **Priority:** must

#### AC-UI-677.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1024, 640), window(1366, 768), window(1920, 1080)].
do := [open_workspace("ws.procedural_synthesis")].
expect := [width(region_rect("viewport", 1024, 640)) >= 480, height(region_rect("viewport", 1024, 640)) >= 320, width(region_rect("viewport", 1366, 768)) >= 480, height(region_rect("viewport", 1366, 768)) >= 320, width(region_rect("viewport", 1920, 1080)) >= 480, height(region_rect("viewport", 1920, 1080)) >= 320].
```

### REQ-UI-678 — Conflicts after regeneration are resolved in this workspace

- **Statement:** Every EDIT conflict created by a regeneration is listed in this workspace and resolved with one EDIT command per action.
- **Priority:** must

#### AC-UI-678.1 — Conflict list

- **Criterion:** After a regeneration that changes two structural keys with one override on each, the Conflicts section lists exactly two rows, each with one enabled resolution command; choosing Keep on one row emits one `cmd:conflict.keep` and leaves the other row unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.procedural_synthesis"), regeneration_changed_keys(2), override_on_each_changed_key(1)].
do := [choose_keep(row(1))].
expect := [array.len(conflict_rows) == 2, enabled_resolutions_per_row == [1, 1], emitted_command_ids == ["cmd:conflict.keep"], row_unchanged(row(2))].
```

#### AC-UI-678.2 — Dice draws in the boundary

- **Criterion:** Pressing the dice emits one `cmd:generator.instance_set_seed` whose payload seed equals the value the boundary drew; the core's transition function is called with that payload and makes no draw (checked by the replay of the command log: the logged seed equals the payload).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [workspace("ws.procedural_synthesis"), boundary_drawn_seed()].
do := [press_dice()].
expect := [instance_set_seed_count == 1, instance_set_seed_payload == boundary_drawn_seed(), core_draws == 0, logged_seed == instance_set_seed_payload].
```

### REQ-UI-950 — The preview and the debugger read, they do not write

- **Statement:** Scrubbing the preview frame, probing a node, stepping to a node, setting a breakpoint, opening the node library and changing the preview zoom send queries or change session state only. They append no history entry and leave the canonical document encoding unchanged.
- **Priority:** must

#### AC-UI-950.1 — No history

- **Criterion:** After 100 generated scrub, probe, step, breakpoint, library-open and zoom actions on a generator with an output of 24 frames, the history head and the canonical encoding of the document are unchanged, and no `cmd:` envelope other than `cmd:app.timer_set` and `cmd:job.cancel` was submitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("procedural workspace with a looping flame output"), generated(100, debugger_action(Action))].
do := [apply_each(Action)].
expect := [history_head_after == history_head_before, document_canonical_encoding_after == document_canonical_encoding_before, domain_envelopes_submitted == 0].
```

### REQ-UI-951 — A node dropped from the library is one command

- **Statement:** Dropping a library row on the graph canvas sends one `cmd:generator.graph_edit` with one `GraphEdit::AddNode` at the drop point; Escape during the drag sends nothing; a drop on a wire never connects it silently (a connection is a separate gesture).
- **Priority:** must

#### AC-UI-951.1 — Drop count

- **Criterion:** A drag of 120 frames from the library followed by release sends 1 envelope of `cmd:generator.graph_edit` holding 1 edit; the same drag cancelled with Escape sends 0.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("procedural workspace with an open graph"), library_row("Perlin noise")].
do := [drag(library_row("Perlin noise"), canvas_point(400, 120), frames(120)), release(), begin_drag(library_row("Worley")), key("Escape")].
expect := [envelopes_of("cmd:generator.graph_edit") == 1, edits_in_envelope == 1, envelopes_after_escape == 0].
```

### REQ-UI-952 — Evaluation never blocks the workspace

- **Statement:** While a job runs, every control of the workspace except the Evaluate button stays enabled, the viewport keeps showing the last applied result, and the status bar shows the job state and progress; the job policy of `shared-rules.md` governs supersession.
- **Priority:** must

#### AC-UI-952.1 — Controls during a job

- **Criterion:** With a job in state `Running`, 12 of 12 non-evaluate controls of the tool-options bar answer a click, the viewport pixels equal the pixels of the previous result, and the status bar text equals the template of the job state.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("procedural workspace"), job_state("Running")].
do := [click_each(tool_options_controls_except("Evaluate"))].
expect := [answered == 12, viewport_pixels == previous_result_pixels, status_bar_job_text == job_state_template("Running")].
```

## 14. Errors

Command errors surface from `cmd:generator.*`, `cmd:conflict.*` and `cmd:bake.*` (SYN and EDIT owners). The parse-error code of the synthesis owner is shown inline under the source text (section 4). Workspace-level: `err:workspace.layout_invalid` is the only workspace code that can appear here (see [errors.md](errors.md)).

## 15. Accessibility

- The graph canvas announces the selected node's name and kind; the Conflicts rows announce their state and anchor.
- Job state changes are announced once per transition (Queued, Running, Done, Failed), not per progress tick.
- Reduced motion removes the progress animation; the progress text is still updated.

## 16. Test identifiers

### TEST-UI-670 — Layout, parameter commits, job list and keyboard

- **Verifies:** AC-UI-670.1, AC-UI-671.1, AC-UI-675.1, AC-UI-676.1, AC-UI-677.1
- **Method:** ui-interaction

### TEST-UI-671 — Debounce, stale results and derived output

- **Verifies:** AC-UI-671.2, AC-UI-672.1, AC-UI-673.1
- **Method:** integration

### TEST-UI-672 — Source parse failure

- **Verifies:** AC-UI-674.1
- **Method:** unit

### TEST-UI-673 — Conflicts and seed boundary

- **Verifies:** AC-UI-678.1, AC-UI-678.2
- **Method:** integration

### TEST-UI-950 — Debugger and preview are read-only
- **Verifies:** AC-UI-950.1
- **Method:** integration

### TEST-UI-951 — Library drop
- **Verifies:** AC-UI-951.1
- **Method:** ui-interaction

### TEST-UI-952 — Controls during a job
- **Verifies:** AC-UI-952.1
- **Method:** ui-interaction

### TEST-UI-674 — Golden screenshots at three sizes

- **Verifies:** AC-UI-670.2
- **Method:** golden-image
