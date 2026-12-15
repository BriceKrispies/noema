# Export pipelines and naming conventions

Owner: EXP. Decisions: ADR-1475 (a pipeline is an ordered list of profiles and validations with one commit point), ADR-1476 (names are mapped by a convention over the derived paths, never chosen per file).
Requirements: REQ-EXP-160 to REQ-EXP-165. Builds on `compile-pipeline.md` (profiles, compile, write, derived paths §5).

## 1. Model

An **export profile** (`compile-pipeline.md` §2) compiles one set of sources to one package. A **pipeline** is a stored, named, ordered run of stages over profiles, with validation and a single commit of all outputs. It adds no encoder.

### type:ExportPipeline

- **Owner:** EXP

```rust
/// Prefix `epl`. Stored in `Project::export_pipelines` (DATA request CR-EXP-2): project content, so an agent may edit it on its branch.
pub struct ExportPipeline {
    pub id: Id<ExportPipeline>,
    pub name: ExportName,
    pub stages: Vec<PipelineStage>,          // 1..=32, run in order
    pub naming: NamingConvention,            // persistence/project-operations.md §2
    pub loss: LossPolicy,                    // loss-reports.md; applies to every compile stage
    pub on_failure: FailureMode,
}

pub enum PipelineStage {
    /// Compile a profile.
    Compile { profile: Id<ExportProfile> },
    /// Run validation rules over the packages compiled so far (§4).
    Validate { rules: Vec<ValidationRuleId>, severity: ValidationSeverity },
    /// Pack the listed atlas set (multi-atlas.md).
    PackAtlasSet { set: Id<AtlasSet> },
}

pub enum FailureMode { StopAndKeepNothing, StopAndKeepStaged }
pub enum ValidationSeverity { Error, Warning }
```

### type:ValidationRuleId

- **Owner:** EXP

```rust
pub struct ValidationRuleId(pub SmolStr);   // one of the closed set of section 4, for example `names.unique`
```

The destination is not stored as an absolute path: the platform grants it at run time (`PickFile`), so a project moves between machines. A sync target (`engine-sync.md`) may name a pipeline as its producer.

## 2. Naming convention over derived paths

`compile-pipeline.md` §5 derives every path from the profile and target positions, so names are injective and portable. A pipeline's `NamingConvention` is applied by a mapping layer after derivation: `map_name(convention, derived_path) -> Result<MappedPath, NameError>` is applied to the stem of each path segment that is not a fixed extension or a fixed sidecar suffix. It does not change the structure, so a package's internal references (the manifest, atlas metadata) are rewritten through the same mapping and stay consistent. Rules:

1. The mapping is a function of the derived path and the convention only and is injective on a package. A collision after mapping is `err:export.name_collision` (existing code) naming both derived paths, unless the convention's `collision` is `Number`, which appends `_2`, `_3` in derived-path order.
2. A fixed file (`erf.json`, `package.json`, `loss-report.json`, the manifest) is never renamed.
3. The mapped path obeys the path rules of `compile-pipeline.md` §4. A mapping that violates them is `err:export.path_invalid`.
4. The convention affects names only: pixels, ids and content digests are unchanged. The package digest includes the mapped names.

## 3. Commands and queries

### cmd:export.pipeline_create — Create a pipeline

- **Satisfies:** REQ-EXP-160
- **Payload:** `{ project: Id<Project>, pipeline: ExportPipelineSpec }` (the type of §1 without `id`)
- **Result:** `Id<ExportPipeline>`
- **Errors:** `err:project.not_found`, `err:export.pipeline_invalid`, `err:export.profile_not_found`, `err:export.name_invalid`, `err:export.name_taken`, `err:export.loss_category_unknown`, `err:validate.id_exhausted`
- **Undo:** One step removes it.
- **Surfaces:** MCP tool `export_pipeline_create`; CLI `eidovra export pipeline-create`; UI: `ui:panel.scene_pipelines` New pipeline.

### cmd:export.pipeline_update — Replace a pipeline

- **Satisfies:** REQ-EXP-160
- **Payload:** `{ project, id: Id<ExportPipeline>, pipeline: ExportPipelineSpec }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.pipeline_not_found`, `err:export.pipeline_invalid`, `err:export.profile_not_found`, `err:export.name_invalid`, `err:export.name_taken`, `err:export.loss_category_unknown`
- **Undo:** One step restores the previous pipeline.
- **Surfaces:** MCP tool `export_pipeline_update`; CLI `eidovra export pipeline-update`; UI: `ui:panel.scene_pipelines` stage editor.

Validation: 1..=32 stages; at least one `Compile`; a `Validate` or `PackAtlasSet` stage follows at least one `Compile`; every referenced profile and set exists; `Validate.rules` known; the convention satisfies its own limits (`project-operations.md` §2). A failure is `err:export.pipeline_invalid` with `index` and `reason`.

### cmd:export.pipeline_delete — Delete a pipeline

- **Satisfies:** REQ-EXP-160
- **Payload:** `{ project, id }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.pipeline_not_found`, `err:export.pipeline_in_use`
- **Undo:** One step restores it.
- **Surfaces:** MCP tool `export_pipeline_delete`; CLI `eidovra export pipeline-delete`; UI: `ui:panel.scene_pipelines` context menu Delete.

A pipeline named by a sync target is in use.

### cmd:export.pipeline_run — Run a pipeline

- **Satisfies:** REQ-EXP-161, REQ-EXP-162
- **Payload:** `{ project, id: Id<ExportPipeline>, destination: ExportDestination, overwrite: bool }`
- **Result:** `PipelineRunId`; a cancelable job whose progress and `PipelineReport` (§5) arrive as job events and the domain event `export.pipeline_finished`.
- **Errors:** `err:project.not_found`, `err:export.pipeline_not_found`, `err:export.pipeline_invalid`
- **Undo:** None (`NoEntry`; output is outside the project).
- **Surfaces:** MCP tool `export_pipeline_run`; CLI `eidovra export run`; UI: `ui:panel.scene_pipelines` Run.

Stage errors are carried in the report, not as the command's error; the command refuses only what it can check synchronously.

### cmd:export.pipeline_clean — Remove staged output

- **Satisfies:** REQ-EXP-165
- **Payload:** `{ project, destination: ExportDestination }`
- **Result:** `u32`, the number of staging entries removed.
- **Errors:** `err:project.not_found`, `err:export.write_failed`
- **Undo:** None (`NoEntry`).
- **Surfaces:** MCP tool `export_pipeline_clean`; CLI `eidovra export pipeline-clean`; UI: `ui:panel.scene_pipelines` overflow menu Remove staged files.

### qry:export.pipeline_list — List pipelines

- **Satisfies:** REQ-EXP-160
- **Parameters:** `{ project }`
- **Result:** `Vec<PipelineSummary { id, name, stages: u32, last_run: Option<PipelineRunSummary> }>` ordered by name then id.
- **Errors:** `err:project.not_found`

### qry:export.pipeline_get — Read a pipeline

- **Satisfies:** REQ-EXP-160
- **Parameters:** `{ project, id }`
- **Result:** `ExportPipeline`
- **Errors:** `err:project.not_found`, `err:export.pipeline_not_found`

### qry:export.pipeline_plan — Preview a run

- **Satisfies:** REQ-EXP-161
- **Parameters:** `{ project, id, destination: ExportDestination }`
- **Result:** `PipelinePlan { stages: Vec<StagePlan { stage: PipelineStage, sources: Vec<AnyId>, files: Vec<MappedPath>, loss: LossReport }>, total_files: u64, collisions: Vec<NameCollision>, would_refuse: Vec<LossCategoryId> }`
- **Errors:** `err:project.not_found`, `err:export.pipeline_not_found`, `err:export.pipeline_invalid`

The plan lists every file the run will write with its mapped path (derivation only, no encoding), the loss of each stage, and the collisions. It is pure and deterministic.

## 4. Validation stage

`Validate` runs rules over the packages compiled so far. A rule is a pure function from the packages to issues; the set is closed:

| Rule id | Checks |
|---|---|
| `names.unique` | no two outputs of the pipeline share a mapped path, case-insensitively |
| `atlas.fits` | every atlas texture is within the profile's `max_side` and, when `pot`, a power of two |
| `atlas.channels_aligned` | every channel atlas of an atlas set has identical placements (`multi-atlas.md`) |
| `refs.resolved` | every cross-file reference in manifests and metadata names a file of the package set |
| `tiles.grid_consistent` | scene data's tile sizes match the referenced tilesets |
| `loss.accepted` | no unaccepted loss (compile already refused it; the rule lists it in Warning mode) |
| `size.budget` | the total bytes are within `limit.exp_pipeline_bytes_max` = 1 GiB |

`Error` severity makes a stage with issues fail the pipeline; `Warning` records the issues and continues. Validation reads compiled packages only.

## 5. Atomic output and the report

The run compiles every stage into memory first, validates, and only then writes. Writing is two-phase: all files go to a staging area under the destination (`.eidovra-staging/<run id>/`), are verified by size and digest, then moved into place together. On a native filesystem the move is a sequence of renames after the staging check, with each package's manifest moved last; on browser origin-private storage the move is one `Effect::Store` batch. A failure before the move leaves the destination untouched. A failure during the move is reported as `err:export.write_partial` with the files moved; under `StopAndKeepNothing` the pipeline then restores them from staging backups where it can and the report says which it could not. This is the guarantee of `cmd:export.write` applied to the set.

```rust
pub struct PipelineReport {
    pub run: PipelineRunId,
    pub stages: Vec<StageResult>,           // Ok | Failed{ error } | Skipped, per stage
    pub files_written: u64, pub bytes_written: u64,
    pub validation: Vec<ValidationIssue>,
    pub loss: LossReport,                   // union over compile stages
    pub digest: ContentHash,                // BLAKE3 over the mapped names and package digests, ascending
}
```

## 6. Requirements

### REQ-EXP-160 — Pipelines are stored values with checked structure
- **Statement:** Pipelines are project content, created, updated and deleted by commands with the stated validation and undo; a pipeline in use cannot be deleted.
- **Priority:** must

#### AC-EXP-160.1 — Validation and undo
- **Criterion:** `pipeline_create` rejects 0 and 33 stages, a stage list with no `Compile`, a `Validate` before any `Compile`, an unknown profile and an unknown rule id with `err:export.pipeline_invalid` or `err:export.profile_not_found`; a success is undone by one `history.undo`; deleting a pipeline used by a sync target returns `err:export.pipeline_in_use`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_profiles(3), sync_target_naming_pipeline("p1")].
do := [create_with_stages(0), create_with_stages(33), create_without_compile(), create_validate_first(), create_unknown_rule(), create_valid(), undo(), delete("p1")].
expect := [error_codes_1_to_5_all("export.pipeline_invalid"), pipelines_after(6) == 1, pipelines_after(7) == 0, error_code(8) == "export.pipeline_in_use"].
```

### REQ-EXP-161 — Plan equals the run
- **Statement:** `qry:export.pipeline_plan` lists exactly the files, mapped names and loss that the run produces.
- **Priority:** must

#### AC-EXP-161.1 — Plan equals output
- **Criterion:** For 1,000 generated pipelines, the set of written files with their mapped paths equals the plan's file list, the loss equals the plan's, and the run digest is equal for equal inputs on native and wasm32.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pipeline_case, holds(exp.written_files(P) == exp.plan_files(P)) & holds(exp.run_loss(P) == exp.plan_loss(P)) & holds(exp.run_digest(P) == exp.run_digest_other_platform(P))).
evidence := sampled(gen.PipelineCase, 1000).
```

### REQ-EXP-162 — All-or-nothing output
- **Statement:** A pipeline writes nothing to the destination unless every compile and validation stage succeeded; the move is staged and verified; a failure leaves the destination as before or reports exactly what was moved.
- **Priority:** must

#### AC-EXP-162.1 — Failure injection
- **Criterion:** For 1,000 generated pipelines with a failure injected in a compile stage, a validation stage or at a write position, the destination listing equals its listing before the run (stage failures), or equals the full output (success), or the report lists exactly the files moved (mid-move failure).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pipeline_failure_case, holds(exp.destination_after(P) == exp.destination_before(P) or exp.destination_after(P) == exp.full_output(P) or exp.report_lists_moved(P))).
evidence := sampled(gen.PipelineFailureCase, 1000).
```

### REQ-EXP-163 — Naming conventions map derived paths injectively
- **Statement:** A convention maps derived paths to portable names, keeps cross-file references consistent, renames no fixed file, and refuses or numbers collisions by its policy.
- **Priority:** must

#### AC-EXP-163.1 — Mapping properties
- **Criterion:** For 5,000 generated packages and conventions, every reference in manifests and metadata resolves to a file after mapping, fixed files keep their names, mapped paths are portable, and a collision yields `err:export.name_collision` under `Error` and distinct numbered names under `Number`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, naming_map_case, holds(exp.references_resolve_after_mapping(M)) & holds(exp.fixed_files_unrenamed(M)) & holds(exp.mapped_paths_portable(M)) & holds(exp.collision_handled_by_policy(M))).
evidence := sampled(gen.NamingMapCase, 5000).
```

### REQ-EXP-164 — Validation rules
- **Statement:** The validation rules of §4 report exactly their issues, severity decides failure, and validation reads compiled packages only.
- **Priority:** must

#### AC-EXP-164.1 — Rule outcomes
- **Criterion:** For a pipeline with an atlas of side 4096 against `max_side` 2048, a dangling manifest reference and two outputs mapped to one path, `Validate` with `Error` fails with three issues named `atlas.fits`, `refs.resolved` and `names.unique`; with `Warning` the run completes and the report lists the same three.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pipeline_with_three_injected_defects].
do := [run_validate_error(), run_validate_warning()].
expect := [issue_rules(1) == ["atlas.fits", "refs.resolved", "names.unique"], run_failed(1), run_completed(2), issue_rules(2) == ["atlas.fits", "refs.resolved", "names.unique"]].
```

### REQ-EXP-165 — Cancel and staging recovery
- **Statement:** A running pipeline is cancelable before the move; cancel leaves the destination untouched; a crash leaves only staging, which the next run reports and `cmd:export.pipeline_clean` removes.
- **Priority:** must

#### AC-EXP-165.1 — Cancel and crash
- **Criterion:** Cancelling at 1,000 random points before the move leaves the destination listing unchanged; a simulated crash during the move leaves a `.eidovra-staging` folder that the next run reports and `cmd:export.pipeline_clean` removes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pipeline_of_ten_files, crash_injection_during_move].
do := [cancel_at_random_points(1000), run_with_crash(), next_run(), pipeline_clean()].
expect := [destination_unchanged_after(1), staging_present_after(2), staging_reported_by(3), staging_absent_after(4)].
```

## 7. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:export.pipeline_not_found` | No pipeline with the id. | `id` |
| `err:export.pipeline_invalid` | A structure rule of §3 failed. | `index`, `reason` |
| `err:export.pipeline_in_use` | A sync target names the pipeline. | `holders` |

## 8. Tests

### TEST-EXP-160 — Pipeline definition suite
- **Verifies:** AC-EXP-160.1, AC-EXP-163.1
- **Method:** integration test of validation and undo; property test of the mapping.

### TEST-EXP-161 — Pipeline run suite
- **Verifies:** AC-EXP-161.1, AC-EXP-162.1, AC-EXP-164.1, AC-EXP-165.1
- **Method:** property tests of plan equality and failure injection; integration tests of validation and cancel.

## Owned event

| Event | Payload (`DetailValue::Map`) | Emitted by |
|---|---|---|
| `evt:export.pipeline_finished` | `pipeline: Id`; `run: Text`; `status: Text`; `dropped: Int`, the number of loss entries | `cmd:export.pipeline_run` |

Emitted by `cmd:export.pipeline_run` when the run job ends.

## Terms (WG-6849)

- **Export pipeline** (`term:export-pipeline`): A project record of ordered stages (pack, compile, validate, write) run as one cancelable job (`ExportPipeline`).
