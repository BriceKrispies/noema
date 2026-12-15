# ui:ws.export_compilation — Export and compilation workspace

Area `UI`. Index: [index.md](index.md). Identifier blocks REQ-UI-760..769 (the first definition) and REQ-UI-1130..1136 (WG-6849 expansion). Mockups: [../mockups/export-compilation.svg](../mockups/export-compilation.svg) (the earlier drawing) and [../mockups/x-export-compilation.svg](../mockups/x-export-compilation.svg) (the tree of this document). Shared rules: [shared-rules.md](shared-rules.md). Domain: `export/` (profiles, pipelines, atlas sets, loss policy, sync), `architecture/derived-content.md`.

## 1. Purpose

Choose what to export, compile it into a package, check the package, and write it to disk or to browser storage. Compilation is a pure job that never touches the disk (ADR-0750); writing is a separate effect with a staged protocol. The workspace makes each stage explicit so that a user or agent always knows whether a file exists, is compiled, or is only previewed.

## 2. Default panel arrangement

The default tree is `preset(export_compilation)` in `application-shell/workspaces-presets.md` section 2.0b, the single source (rulings-r1 R10.3; `index.md` D-1; changed by WG-6849 phase B). Groups in tree order: the left dock, one group `Tabs(0)[ui:panel.document_hierarchy, ui:panel.asset_browser]`, `H[a=300, b=*]`; the centre column `V[a=*, b=280]` holding the Document group (DOC, which holds only `ui:panel.viewport`) above `Tabs(0)[ui:panel.scene_loss_report, ui:panel.jobs, ui:panel.performance]`; and the right dock `H[a=*, b=360]`, `V[a=520, b=*]`, holding `Tabs(0)[ui:panel.export_settings]` above `Tabs(0)[ui:panel.scene_pipelines, ui:panel.log]`.

Primary panel: `ui:panel.export_settings`. The package and validate sections are controls inside `ui:panel.export_settings` (`ui:control.export_settings.package` and `ui:control.export_settings.validate`, `frontend/panels/export-settings.md`); they are never tabs. Every sub-element is a `ui:control.<panel>.<name>` id defined once in its panel document; this document defines none.

The concepts of brief section 9 map to panels as follows, one panel per concept: export profiles, targets, sources, package preview and validation to `ui:panel.export_settings`; export pipelines, atlas packing, naming and engine synchronisation (one named group of the panel each) to `ui:panel.scene_pipelines`; the loss report and the loss policy to `ui:panel.scene_loss_report`; progress and cancellation to `ui:panel.jobs` and the progress toast of `application-shell/arch-workspace-system.md`. The Profile section of export settings and the Profiles list of pipelines show the same `qry:export.profile_list` result; profile edits are made in export settings and pipelines only reference a profile.

### Rectangles (points; x, y, width, height)

Derived by `index.md` section 11 from `preset(export_compilation)` and the reference work areas 1872×1000, 1318×688 and 976×560 (`application-shell/types.md` section 9.1a). The DOC group includes its 24-point document tab strip; the viewport is its body.

| Region | 1920×1080 | 1366×768 | 1024×640 (steps 1 to 4) |
|---|---|---|---|
| Document hierarchy and asset browser | 48, 56, 300, 1000 | 48, 56, 300, 688 | 48, 56, 200, 560 |
| DOC group | 353, 56, 1202, 715 | 353, 56, 648, 403 | 253, 56, 542, 435 |
| Viewport | 353, 80, 1202, 691 | 353, 80, 648, 379 | 253, 80, 542, 411 |
| Loss report, jobs and performance | 353, 776, 1202, 280 | 353, 464, 648, 280 | 253, 496, 542, 120 |
| Export panel (profiles, sources, targets, settings, package, validate) | 1560, 56, 360, 520 | 1006, 56, 360, 520 | 800, 56, 200, 560 |
| Pipelines and log | 1560, 581, 360, 475 | 1006, 581, 360, 163 | rail: 1000, 56, 24, 560 |

- 1920×1080: centre width `1862 − 300 − 360 = 1202`; DOC height `995 − 280 = 715`; right groups 520 and `995 − 520 = 475`.
- 1366×768: no collapse step. Centre width `1308 − 660 = 648`; DOC height `683 − 280 = 403`; right groups 520 and `683 − 520 = 163`. No clamp applies (`520 ≤ 683 − 120 = 563`).
- 1024×640: `W` compact applies steps 1, 2 and 4 and `H` minimal applies step 3. The left dock has one group and no rail; the pipelines group becomes the 24-point rail outside the 200-point right dock. Centre width `976 − 200 − 5 − 5 − 200 − 24 = 542`; DOC height `560 − 120 − 5 = 435`. Splitters: x 248 to 253, x 795 to 800, y 491 to 496. The viewport is 542 × 411, above the floor.

## 3. Toolbar contents

- **Tool-options bar:** Source scope (Document, Scene, Selection, Project; session), Profile selector, Compile (`cmd:export.compile`, job), Write (`cmd:export.write`, effect), Validate (`qry:export.validate_package`), Destination field (folder or browser storage name), Overwrite policy (Ask, Keep both, Refuse), New profile (`cmd:export.profile_create`), Save profile (`cmd:export.profile_update`), Delete profile (`cmd:export.profile_delete`).
- **Tool strip:** Select, Pan, Zoom (preview only).
- **Status bar:** compile state (none, compiling, compiled, awaiting confirmation, written, write failed), package size in bytes, file count, validation result, loss summary (`N lossy items` from `qry:export.loss_preview`, a link to the loss report), sync state (`qry:export.sync_status`: off, watching, pending change, conflict).

## 4. Task-specific tools

- **Profiles** (Profiles section of `ui:panel.export_settings`): named export profiles (`ExportProfile`, EXP). A profile fixes the target, the atlas and sheet options, the frame and tag selection and the output name pattern.
- **Sources** (Sources section of `ui:panel.export_settings`): the assets, sprites and scenes included in the profile, with an include and exclude list. A source with the unaccepted status is shown with a warning badge (section 7.3).
- **Targets** (Targets section of `ui:panel.export_settings`): the target list (engine runtime format ERF 1.0, PNG, GIF, sprite sheet and the other formats of the export owner). Each target shows its option set.
- **Package preview** (the package section of `ui:panel.export_settings`, `frontend/panels/export-settings.md` Sub-elements table): the manifest of the compiled package (`qry:export.package`): files, sizes, SHA-256 digests (ADR-0751), declared conventions (ADR-0755).
- **Validation** (the Validate sub-element of `ui:panel.export_settings`, `frontend/panels/export-settings.md` Sub-elements table): the findings of `qry:export.validate_package`, each with a severity, a code and a location.

- **Pipelines** (`ui:panel.scene_pipelines`): named pipelines of steps (profile, atlas set, naming, destination), dry-run plan with the files each step writes (`qry:export.pipeline_plan`, `qry:export.atlas_set_plan`), run (`cmd:export.pipeline_run`, job), clean (`cmd:export.pipeline_clean`), atlas sets (`cmd:export.atlas_set_create`, `cmd:export.atlas_set_update`, `cmd:export.atlas_set_delete`), and engine synchronisation (`cmd:export.sync_target_set`, `cmd:export.sync_start`, `cmd:export.sync_stop`, `cmd:export.sync_run_now`, `cmd:export.sync_resolve`).
- **Loss report** (`ui:panel.scene_loss_report`): what a profile would drop or approximate (`qry:export.loss_preview`) and the loss policy (`cmd:export.loss_policy_set`). **Lossy output is refused by default** (owner decision 2026-12-12): with policy Refuse, Compile and Run stop with the report and name the policy as the reason; the user chooses Allow for this profile in the panel, an explicit setting that is stored in the profile, never a one-time prompt.
- **Engine sync overwrite:** when a synchronisation would overwrite a file that changed in the engine project since the last sync, nothing is written; the pipelines panel shows the file with Keep engine copy, Overwrite with backup and Merge later (`cmd:export.sync_resolve`); Overwrite with backup first copies the engine file to a timestamped backup beside it. This is an inline choice, not a dialog.
- **Source scope:** the export source is a document, a selection, a scene or the whole project; the scope selector sets the sources list of the profile run and is session state until saved into the profile.
- **Validation before write:** Write is enabled only after a compile whose validation has no error finding; findings of severity warning are listed and do not block.

## 5. Components

```
ExportCompilationWorkspace
├─ ToolOptionsBar: SourceScope, ProfileSelect, Compile, Write, Validate, Destination, OverwritePolicy, ProfileButtons
├─ DockArea
│  ├─ DocumentHierarchy / AssetBrowser
│  ├─ ExportPanel (Profiles, Sources, Targets, Settings, package and validation sub-elements; inline confirmation row)
│  ├─ DocumentGroup (DOC) → Viewport (preview of the first frame or asset)
│  ├─ LossReport / Jobs / Performance
│  ├─ Pipelines (pipelines, atlas sets, naming, engine sync)
│  └─ Log (ui:panel.log, diagnostics)
└─ StatusBar
```

## 6. Interaction state diagram (main task: compile and write a profile)

States: `NoPackage`, `Compiling`, `Compiled`, `Validated`, `AwaitingConfirmation`, `Writing`, `Written`, `WriteFailed`.

| From | Trigger | To | Effect or command |
|---|---|---|---|
| `NoPackage` | Compile | `Compiling` | job `JobKind::Compile` (pure) |
| `Compiling` | job completes | `Compiled` | package stored in the derived store under its request hash |
| `Compiling` | Cancel (`cmd:job.cancel`) | `NoPackage` | the compile is discarded |
| `Compiled` | Validate | `Validated` | findings shown |
| `Compiled`, `Validated` | Write, policy Ask, existing files found | `AwaitingConfirmation` | none yet: the list of existing files is shown inline |
| `AwaitingConfirmation` | Confirm | `Writing` | `cmd:export.write` with the replacement list |
| `AwaitingConfirmation` | Dismiss | `Compiled` (or `Validated`) | nothing is written |
| `Compiled`, `Validated` | Write, policy Keep both or Refuse, or no existing file | `Writing` | `cmd:export.write` (effect, `Effect::WriteFiles`) |
| `Writing` | all files written | `Written` | status "written" |
| `Writing` | a step fails | `WriteFailed` → `Compiled` | section 7.2 rollback or partial state |
| any | change to a profile, source or target | `NoPackage` | the request hash changed |

Write precondition: a `Compiled` or `Validated` package whose request hash equals the current request hash. Write is disabled in `NoPackage`, `Compiling` and `Writing`; it is not queued during `Compiling`. Cancel during `Writing` is disabled.

`WriteFailed` on the native host leaves no partial output: the staging folder is removed and the destination is unchanged (section 7.2). On the browser the state is the partial state of section 7.5 when the host cannot guarantee atomicity.

## 7. Operations

### 7.1 Compile
- Input: the profile and its sources. Output: a `CompiledPackage` and manifest, stored under the request hash (`cmd:export.compile`). Compiling the same request twice returns the same package by hash and does not recompile.

### 7.2 Write (native)
- Input: a compiled package and a destination. The destination policy (section 3) decides what happens when files exist: Ask shows the list of existing files inline and enters `AwaitingConfirmation` (section 6); Keep both appends a numeric suffix `_2`, `_3`, … to the new file names; Refuse fails with `err:export.destination_exists` and writes nothing.
- Output: `cmd:export.write` requests `Effect::WriteFiles` (the effect added by EXP, `export/_interfaces.md`). The file write runs in the effect runner, never in the transition. The native protocol: write all files into a staging folder, verify their digests against the manifest, then rename the staging folder's files into place. Any failure removes the staging folder and leaves the destination unchanged.

### 7.3 Unaccepted sources
- A source that is not accepted (its stack status is not `accepted`) is **refused**, not silently dropped. A compile request with `include_unaccepted = false` (the default) that includes such a source returns `err:export.unaccepted_source` for that source (`export/compile-pipeline.md` section 8); no package is produced. A request with `include_unaccepted = true` by an actor without the capability `export.unaccepted` (MCP ADR-0804; SEC `capabilities.md` section 4.2) is refused by SEC authorization with `err:permission.denied`; no package is produced. The status bar shows "compile refused", the Compile row names the source, and the code `err:permission.denied` is shown inline in the Sources section.
- A human session holds `export.unaccepted` by default. For that session the Sources section shows the warning badge on the unaccepted source and the Compile row shows an inline confirmation: "Include unaccepted source NAME?" with Confirm and Cancel. Confirm is remembered for the session for that source only; Cancel compiles nothing. The package then includes the source, and its manifest entry carries the unaccepted flag.

### 7.4 Destination in the browser
- The destination is chosen with the File System Access API when present, otherwise the package is offered as a download (ADR-0904). The browser never writes to a path the user did not choose.

### 7.5 Write (browser)
- **Download (no directory handle):** the whole package is one archive download. The download is the atomic unit: the user receives all files or none. The status shows "written" when the download starts and the file count of the archive.
- **Directory handle chosen (File System Access):** the browser write protocol is `export/compile-pipeline.md` section 8 (per file, not set-atomic; the result reports `atomic = false`). Each file is written with a writable stream that replaces the file on close. If a file fails, the state is `WriteFailed` with the partial state `Partial`: the status shows "N of M files written; the failed file was not written", and the list of written files is shown. If a replaced file cannot be restored, the request returns `err:export.write_partial` (details `written`, `failed`), which is shown inline with the same list. The destination is never left with a half-written file, because each file's stream is closed or aborted as one unit. No rollback is offered for files already closed.
- REQ-UI-764 holds completely on the native host (`atomic = true`) and for the download form (one archive). On a browser directory handle it holds per file (`atomic = false`), and the partial state of this section is the stated behaviour. The UI shows the `atomic` flag of the result and any `err:export.write_partial` state.

## 8. Event → command mapping

| Event | Command | Undo |
|---|---|---|
| Compile button | `cmd:export.compile` (job) | none (derived package) |
| Write button | `cmd:export.write` (effect) | none (writes files; not an authored change) |
| Validate button | `qry:export.validate_package` | not applicable |
| Profile field commit | `cmd:export.profile_update` | one entry |
| New profile | `cmd:export.profile_create` | one entry |
| Delete profile | `cmd:export.profile_delete` | one entry |
| Source include or exclude | `cmd:export.profile_update` (source list) | one entry |
| Unaccepted-source confirmation (Confirm) | none (session) | none |
| Cancel compile, pipeline run or sync | `cmd:job.cancel` | none |
| Pipeline create, edit, delete | `cmd:export.pipeline_create`, `cmd:export.pipeline_update`, `cmd:export.pipeline_delete` | one entry each |
| Dry-run plan | `qry:export.pipeline_plan`, `qry:export.atlas_set_plan` | not applicable |
| Run pipeline, clean outputs | `cmd:export.pipeline_run` (job), `cmd:export.pipeline_clean` (effect) | none (writes files) |
| Atlas set create, edit, delete | `cmd:export.atlas_set_create`, `cmd:export.atlas_set_update`, `cmd:export.atlas_set_delete` | one entry each |
| Loss policy change | `cmd:export.loss_policy_set` | one entry |
| Loss preview | `qry:export.loss_preview` | not applicable |
| Sync target set, remove, start, stop, run now, resolve | `cmd:export.sync_target_set`, `cmd:export.sync_target_remove`, `cmd:export.sync_start`, `cmd:export.sync_stop`, `cmd:export.sync_run_now`, `cmd:export.sync_resolve` | none (effects), target edits one entry (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Profile selector | none (session) | none |

## 9. Focus and keyboard

- Ctrl+E runs Compile for the selected profile; Ctrl+Shift+E runs Write after a successful compile (keymap default per ADR-0497; `Mod` resolves per platform).
- Escape cancels a compile in progress, and dismisses an open inline confirmation (section 6, Dismiss).
- Keymap context `Workspace:export_compilation` holds the defaults (rebindable with `cmd:prefs.keymap_bind`; conflict domain this context and `Global`): Ctrl+E and Ctrl+Shift+E as above, Ctrl+Alt+P run the selected pipeline, Ctrl+Alt+L focus the loss report. Panel chords are in the panel files under `Panel:<id>`; none is added to `Global` or `Canvas` (`REQ-UI-2207`).
- Tab order: profile selector, profile fields, sources list, targets list, validation list, destination, write, then the lower centre group and the pipelines group.

## 10. Responsive behaviour

The collapse rules are those of index section 10. The rectangles of section 2 apply at `standard` and `wide` widths and at `short` and `tall` heights.

- `W` compact (1024 to 1279): steps 1, 2 and 4. Both columns are 200 wide. The pipelines and log group of the right column becomes a 24-point rail at the window's right edge, opening as a 200 × 560 overlay. The document hierarchy group stays in the left dock.
- `H` minimal (640 to 719): step 3. The group of the loss report, jobs and performance is 120 high (the loss report then shows its summary line and 3 rows); the Write button stays in the tool-options bar.
- `1366×768`: no step. Rectangles are in section 2.

## 11. Native and browser

- Native: destinations are folders chosen with the platform dialog; writes use the staging protocol on the file system (section 7.2).
- Native: the write is atomic (staging folder, `export/compile-pipeline.md` section 8). Browser: the write protocol is per file with `atomic = false` for a directory handle, and one archive download is the atomic unit (`export/compile-pipeline.md` section 8; section 7.5 of this document). Storage is OPFS for the store (ADR-0904). The package bytes are identical on both hosts (ADR-0750, ADR-0751).
- The `Ctrl+E` and `Ctrl+Shift+E` chords are checked against the browser-reserved list by the conformance test TEST-PLAT-011 (ADR-0903); if either is reserved in a browser the keymap `browser` profile uses its alternative from `platforms/browser-host.md` §9.1.

## 12. End-to-end walkthrough (export a creature for an engine)

1. The user activates the workspace (`cmd:workspace.activate`) and selects the creature profile in the export panel.
2. The user checks the sources: the creature asset is accepted; the badge is absent.
3. The user presses Compile: the job runs; the status shows "compiled" with the byte size and file count from the manifest.
4. The user presses Validate: zero errors; one warning about a texture name is shown with its location.
5. The user presses Write with Overwrite policy Ask: the existing files are listed inline and the state is `AwaitingConfirmation`; the user presses Confirm; the effect writes the staged package and renames it into place; the status shows "written".

## 13. Requirements and acceptance criteria

### REQ-UI-760 — Default arrangement at all reference sizes

- **Statement:** The workspace opens with the tree of section 2 and its rectangles at 1920×1080, 1366×768 and 1024×640.
- **Priority:** must

#### AC-UI-760.1 — Rectangles

- **Criterion:** Each region's rectangle equals section 2 with tolerance 0 points on every edge at all three sizes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [window(1920, 1080), window(1366, 768), window(1024, 640), preset("export_compilation")].
do := [open_workspace("ws.export_compilation")].
expect := [region_rect("left_dock", 1920, 1080) == rect(48, 56, 300, 1000), region_rect("left_dock", 1366, 768) == rect(48, 56, 300, 688), region_rect("left_dock", 1024, 640) == rect(48, 56, 200, 560), region_rect("doc_group", 1920, 1080) == rect(353, 56, 1202, 715), region_rect("doc_group", 1366, 768) == rect(353, 56, 648, 403), region_rect("doc_group", 1024, 640) == rect(253, 56, 542, 435), region_rect("viewport", 1920, 1080) == rect(353, 80, 1202, 691), region_rect("viewport", 1366, 768) == rect(353, 80, 648, 379), region_rect("viewport", 1024, 640) == rect(253, 80, 542, 411), region_rect("loss_jobs_performance", 1920, 1080) == rect(353, 776, 1202, 280), region_rect("loss_jobs_performance", 1366, 768) == rect(353, 464, 648, 280), region_rect("loss_jobs_performance", 1024, 640) == rect(253, 496, 542, 120), region_rect("export_panel", 1920, 1080) == rect(1560, 56, 360, 520), region_rect("export_panel", 1366, 768) == rect(1006, 56, 360, 520), region_rect("export_panel", 1024, 640) == rect(800, 56, 200, 560), region_rect("pipelines_log", 1920, 1080) == rect(1560, 581, 360, 475), region_rect("pipelines_log", 1366, 768) == rect(1006, 581, 360, 163), region_rect("pipelines_log", 1024, 640) == rect(1000, 56, 24, 560)].
```

#### AC-UI-760.2 — Golden

- **Criterion:** The screenshot at each size matches the stored golden image of this workspace at that size (TEST-UI-651), with at most 0.5 % of pixels differing by more than 2 per channel; the golden's region rectangles equal the tables of section 2. `../mockups/x-export-compilation.svg` is the design reference for the content and callouts of the 1920×1080 golden (`../mockups/index.md` section 1a).
- **Verification:** golden-image
- **Class:** approximate

```test
kind := golden_image.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [screenshot_workspace("export_compilation", Size)].
golden := stored_golden_image(workspace("export_compilation"), Size).
tolerance := pixel_share_over(0.5, max_channel_diff(2)).
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => golden_region_rects("export_compilation", S) == section_2_rects("export_compilation", S))].
```

### REQ-UI-761 — Compile never writes files

- **Statement:** Compile issues no file write; only Write issues `Effect::WriteFiles`.
- **Priority:** must

#### AC-UI-761.1 — No file effects

- **Criterion:** A Compile of a profile produces zero `WriteFiles` effects and the destination folder listing is unchanged (count and names).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("export profile"), fixture("destination folder with known listing")].
do := [cmd:export.compile(Profile)].
expect := [write_files_effects == 0, destination_listing_after == destination_listing_before].
```

### REQ-UI-762 — Compile is cached by request hash

- **Statement:** Compiling an unchanged request returns the stored package without recompiling.
- **Priority:** must

#### AC-UI-762.1 — Cache

- **Criterion:** A second Compile of an unchanged profile reports the same request hash and performs zero compile steps (job step count 0).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("export profile unchanged since last compile")].
do := [cmd:export.compile(Profile), cmd:export.compile(Profile)].
expect := [request_hash_second == request_hash_first, compile_steps_in_second_compile == 0].
```

### REQ-UI-763 — Destination policy

- **Statement:** The overwrite policy determines the behaviour when a target file exists: Ask waits for an inline confirmation, Keep both suffixes the new name, Refuse fails.
- **Priority:** must

#### AC-UI-763.1 — Suffix

- **Criterion:** With Keep both and an existing `hero.png`, the write produces `hero_2.png` and leaves `hero.png` byte-identical.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("destination containing hero.png"), overwrite_policy(KeepBoth())].
do := [write_package()].
expect := [written_file_name == "hero_2.png", file_bytes_after("hero.png") == file_bytes_before("hero.png")].
```

#### AC-UI-763.2 — Refuse

- **Criterion:** With Refuse and an existing file, the write emits `err:export.destination_exists` and writes zero files.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("destination containing an existing file"), overwrite_policy(Refuse())].
do := [write_package()].
expect := [write_result == Err("export.destination_exists"), files_written == 0].
```

#### AC-UI-763.3 — Ask waits

- **Criterion:** With Ask and an existing file, Write moves to `AwaitingConfirmation` with zero files written; Dismiss returns to `Compiled` with zero files written; Confirm writes and replaces the listed files.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("destination containing an existing file"), overwrite_policy(Ask())].
do := [write_package(), dismiss(), write_package(), confirm()].
expect := [state_after_write == AwaitingConfirmation(), files_written_after_write == 0, state_after_dismiss == Compiled(), files_written_after_dismiss == 0, files_replaced_by_confirm == listed_files].
```

### REQ-UI-764 — Failed write leaves no partial output

- **Statement:** On the native host and for the browser download, a write that fails at any step leaves the destination with no new or changed files. For a browser directory handle, each file is all-or-nothing and the partial state of section 7.5 is shown.
- **Priority:** must

#### AC-UI-764.1 — Rollback (native)

- **Criterion:** A native write interrupted after the second of five files leaves the destination's file list and checksums unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_host(), fixture("five-file package and destination with known file list and checksums")].
do := [write_package_interrupted_after(2)].
expect := [destination_file_list_after == destination_file_list_before, destination_checksums_after == destination_checksums_before].
```

#### AC-UI-764.2 — Partial state (browser directory handle)

- **Criterion:** A browser write to a directory handle that fails at the third of five files shows the state `Partial` with "2 of 5 files written", lists the two written files, and leaves no file of the third in a half-written form.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_directory_handle(), fixture("five-file package"), fault_at_file(3)].
do := [write_package()].
expect := [state == Partial(), status_text == "2 of 5 files written", listed_written_files_count == 2, third_file_half_written == false].
```

### REQ-UI-765 — Unaccepted sources are refused without the capability

- **Statement:** An unaccepted source is included only when the request sets `include_unaccepted = true` and the actor holds `export.unaccepted`; otherwise Compile fails for the profile and produces no package.
- **Priority:** must

#### AC-UI-765.1 — Gate

- **Criterion:** Compile of a profile with one unaccepted source and `include_unaccepted = false` emits `err:export.unaccepted_source` for that source; with `include_unaccepted = true` and without the capability it emits `err:permission.denied`; in both cases it produces no package and shows the code inline in the Sources section. With the capability and a Confirm, the package includes the source with its unaccepted flag in the manifest.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("profile with one unaccepted source")].
do := [compile_with(include_unaccepted(false)), compile_with(include_unaccepted(true)), grant_capability("export.unaccepted"), compile_with(include_unaccepted(true)), confirm()].
expect := [unaccepted_source_error_without_include == Err("export.unaccepted_source"), permission_error_with_include_without_capability == Err("permission.denied"), packages_produced_in_refusals == 0, inline_codes_in_sources_section == ["export.unaccepted_source", "permission.denied"], package_sources_after_confirm == [unaccepted_source], manifest_unaccepted_flag(unaccepted_source) == true].
```

### REQ-UI-766 — Browser never writes to an unchosen path

- **Statement:** In the browser, output goes only to a user-chosen destination or to a download.
- **Priority:** must

#### AC-UI-766.1 — Destination

- **Criterion:** With the File System Access API unavailable, Write produces one download and zero writes to OPFS outside the store.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [file_system_access_api_unavailable(), fixture("export profile")].
do := [write_package()].
expect := [downloads_produced == 1, writes_to_opfs_outside_store == 0].
```

### REQ-UI-767 — Validation findings are located

- **Statement:** Every validation finding names its severity, code and location.
- **Priority:** must

#### AC-UI-767.1 — Fields present

- **Criterion:** Each finding row in the validation panel shows a non-empty severity, code and location.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("profile with validation findings")].
do := [validate_profile()].
expect := [array.all(finding_rows, R => severity(R) \== "" and code(R) \== "" and location(R) \== "")].
```

### REQ-UI-768 — Keyboard reach

- **Statement:** Compile, validate, write and profile actions are reachable by keyboard.
- **Priority:** must

#### AC-UI-768.1 — Keyboard only

- **Criterion:** A keyboard-only script compiles, validates and writes a profile with zero pointer events.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("export profile")].
do := [compile_by_keyboard(), validate_by_keyboard(), write_by_keyboard()].
expect := [pointer_events == 0, commands_issued == ["cmd:export.compile", "cmd:export.write"], validation_runs == 1].
```

### REQ-UI-769 — Layout floors at breakpoints

- **Statement:** The viewport keeps at least 480×320 at every breakpoint.
- **Priority:** must

#### AC-UI-769.1 — Floor

- **Criterion:** At 1024×640, 1366×768 and 1920×1080 the viewport rectangle is at least 480×320.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sizes([size(1920, 1080), size(1366, 768), size(1024, 640)])].
do := [open_workspace("export_compilation")].
expect := [array.all([size(1920, 1080), size(1366, 768), size(1024, 640)], S => width(viewport_rect(S)) >= 480 and height(viewport_rect(S)) >= 320)].
```

### REQ-UI-1130 — Lossy output is refused by default
- **Statement:** A profile whose compilation would drop or approximate anything is refused under the default loss policy; the loss report lists every lossy item with its reason, and only an explicit policy change stored in the profile lets the output proceed.
- **Priority:** must

#### AC-UI-1130.1 — Refusal and allow
- **Criterion:** For a profile with 3 lossy items under the default policy, Compile sends `cmd:export.compile` and the job ends refused with the report listing 3 items, no file is written, and the policy is Refuse; after `cmd:export.loss_policy_set` to Allow for the profile, Compile succeeds and the loss report still lists the same 3 items marked "Allowed".
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("profile with 3 lossy items"), default_loss_policy()].
do := [compile(), read_report(), set_loss_policy("Allow"), compile(), read_report()].
expect := [first_compile_refused == true, report_items_first == 3, files_written_first == 0, policy_default == "Refuse", second_compile_succeeds == true, report_items_second == 3, allowed_marks_second == 3].
```

### REQ-UI-1131 — The pipeline plan is shown before a run
- **Statement:** Run is preceded by a dry-run plan that lists every file the pipeline would write, its size estimate, and any file it would overwrite; the run writes exactly the planned files.
- **Priority:** must

#### AC-UI-1131.1 — Plan equals run
- **Criterion:** For a pipeline of 4 steps writing 11 files, `qry:export.pipeline_plan` lists 11 files, 2 marked "will overwrite", and after the run the set of written paths equals the planned set (0 differences).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pipeline of 4 steps, 11 outputs, 2 existing")].
do := [read_plan(), run_pipeline(), read_written_paths()].
expect := [planned_files == 11, planned_overwrites == 2, path_set_differences == 0].
```

### REQ-UI-1132 — Engine sync asks before overwriting and keeps a backup
- **Statement:** A synchronisation that would overwrite a file changed in the engine project since the last sync writes nothing for that file until the user chooses; Overwrite with backup copies the engine file first.
- **Priority:** must

#### AC-UI-1132.1 — Conflict
- **Criterion:** With 1 engine file modified after the last sync, `cmd:export.sync_run_now` writes the other files, lists the modified file as "conflict" and writes 0 bytes to it; choosing Overwrite with backup sends 1 `cmd:export.sync_resolve`, creates 1 backup file whose bytes equal the engine file before, and then writes the new bytes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sync target with one engine file modified")].
do := [sync_run_now(), read_conflicts(), choose_overwrite_with_backup()].
expect := [conflicts == 1, bytes_written_to_conflict_before_choice == 0, resolve_envelopes == 1, backup_bytes_equal_engine_before == true, final_bytes_equal_new == true].
```

### REQ-UI-1133 — Atlas packing preview equals the packed result
- **Statement:** The atlas plan shown in the pipelines panel equals the packed atlas written by the run: sheet count, sheet sizes and each frame's placement.
- **Priority:** must

#### AC-UI-1133.1 — Plan equals pack
- **Criterion:** For an atlas set of 120 frames with maximum sheet 1024 × 1024 and 2 points padding, `qry:export.atlas_set_plan` and the packed output agree on the sheet count and every frame rectangle (0 differences in 120 frames), and no frame overlaps another or leaves its sheet.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("atlas set of 120 frames, 1024 sheet, padding 2")].
do := [read_atlas_plan(), run_pipeline(), read_packed_sheets()].
expect := [sheet_count_equal == true, frame_rect_differences == 0, overlaps == 0, out_of_sheet == 0].
```

### REQ-UI-1134 — Progress and cancellation of export jobs
- **Statement:** Compile, pipeline run and sync show progress in the Jobs panel and the progress toast, and Cancel sends `cmd:job.cancel` once and leaves no partial output.
- **Priority:** must

#### AC-UI-1134.1 — Cancel
- **Criterion:** Cancelling a pipeline run at 40 % sends 1 `cmd:job.cancel` envelope, the job ends cancelled within 1000 ms, the files written by the run are removed or restored to their prior bytes, and the status line says "Cancelled. No files changed."
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("pipeline of 4 steps"), run_started(), progress_at_least(0.4)].
do := [press_cancel()].
expect := [cancel_envelopes == 1, job_state == "cancelled", ms_to_cancel_at_most == 1000, files_changed_by_run == 0, status_text == "Cancelled. No files changed."].
```

### REQ-UI-1135 — Naming rules preview the final file names
- **Statement:** The naming pattern field shows the file name of the first 5 outputs as it is edited and refuses a pattern that makes two outputs collide.
- **Priority:** must

#### AC-UI-1135.1 — Collision
- **Criterion:** For a pattern producing 2 equal names among 20 outputs, the field shows the error "2 outputs would be named hero_0.png" naming the colliding name, and `cmd:export.profile_update` is not sent until the pattern is changed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("profile with 20 outputs, 2 colliding names")].
do := [type_pattern("{name}_{frame}"), commit_field()].
expect := [error_text == "2 outputs would be named hero_0.png", profile_update_envelopes == 0, preview_rows == 5].
```

### REQ-UI-1136 — Keyboard reach of pipelines and loss report
- **Statement:** Plan, run, loss policy, atlas edit and sync actions are reachable without a pointer.
- **Priority:** must

#### AC-UI-1136.1 — Keyboard only
- **Criterion:** A keyboard-only script reads the plan, sets the loss policy, runs a pipeline and cancels another run with zero pointer events and sends the envelopes of section 8 only.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("pipeline and lossy profile"), keyboard_only(true)].
do := [read_plan_by_keyboard(), set_policy_by_keyboard(), run_by_keyboard(), cancel_by_keyboard()].
expect := [pointer_events == 0, emitted_command_ids == ["cmd:export.loss_policy_set", "cmd:export.pipeline_run", "cmd:job.cancel"]].
```

## 14. Errors

`err:export.destination_exists` and `err:permission.denied` (SEC) are shown inline (section 7.3, section 7.2). The EXP codes of compilation and writing are shown inline on the row that raised them; a refusal for lossy output is shown in the loss report with its policy control; a sync conflict is shown on the file row of the pipelines panel with its three choices. No error is shown in a modal dialog. Workspace layout errors: see [errors.md](errors.md).

## 15. Accessibility

- Validation findings are announced with severity, code and location; severity is text, not colour alone.
- The Ask confirmation and the unaccepted-source confirmation are keyboard reachable: Tab reaches Confirm and Cancel, and Escape dismisses.
- Reduced motion removes the progress animation of Compile; the status text still updates.

## 16. Test identifiers

### TEST-UI-760 — Layout, findings, keyboard reach and floors

- **Verifies:** AC-UI-760.1, AC-UI-767.1, AC-UI-768.1, AC-UI-769.1
- **Method:** ui-interaction

### TEST-UI-761 — Compile without writes, cache and capability gate

- **Verifies:** AC-UI-761.1, AC-UI-762.1, AC-UI-765.1
- **Method:** integration

### TEST-UI-762 — Destination policy and rollback

- **Verifies:** AC-UI-763.1, AC-UI-763.2, AC-UI-763.3, AC-UI-764.1
- **Method:** integration

### TEST-UI-763 — Browser destination and partial state

- **Verifies:** AC-UI-764.2, AC-UI-766.1
- **Method:** ui-interaction

### TEST-UI-764 — Golden screenshots at three sizes

- **Verifies:** AC-UI-760.2
- **Method:** golden-image

### TEST-UI-1130 — Loss, pipeline plan, sync and atlas
- **Verifies:** AC-UI-1130.1, AC-UI-1131.1, AC-UI-1132.1, AC-UI-1133.1
- **Method:** integration

### TEST-UI-1134 — Cancellation, naming and keyboard reach
- **Verifies:** AC-UI-1134.1, AC-UI-1135.1, AC-UI-1136.1
- **Method:** ui-interaction
