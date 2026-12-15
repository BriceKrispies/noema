# Automation of scene, catalog, project operation and export-pipeline commands

Owner: AUTO. Decisions: ADR-1482 (the CLI sync mode is a long-running run control of one project, not a daemon). Requirements: REQ-AUTO-030 to REQ-AUTO-033.
Extends `cli.md` §4 (subcommand table), §3 (exit codes), `headless.md` and `sdk.md`. Every command and query below is an ordinary command or query of its owner; this file adds only their command-line and SDK forms. It adds no behaviour of its own.

## 1. Subcommand forms

The mapping is mechanical: `eidovra <group> <verb>` runs the `cmd:` or `qry:` named, with the payload from `--json <file|->` or from the named options, prints the result (JSON with `--json`, a table otherwise) and returns the exit code of `cli.md` §3. A command honours `--dry-run` (`ExecutionMode::DryRun`: effects shown, nothing stored).

| Group and verb | Mirrors | Notes |
|---|---|---|
| `scene tree|resolve|overrides|containing|stats` | `qry:scene.tree`, `scene.resolve_object`, `scene.overrides`, `scene.containing`, `scene.resolved_stats` | paged with `--after` and `--limit` |
| `scene override set|clear|prune|promote` | `cmd:scene.override_set`, `override_clear`, `overrides_prune`, `override_promote` | |
| `scene group|ungroup|reparent|detach` | `cmd:scene.object_group`, `object_ungroup`, `object_reparent`, `instance_detach` | |
| `scene template set|instantiate|detach|rebase` | `cmd:scene.template_set`, `template_instantiate`, `template_detach`, `template_rebase` | |
| `scene snap|align|distribute|collider` | `qry:scene.snap`, `cmd:scene.snap_set`, `object_align`, `object_distribute`, `collider_edit` | |
| `scene camera|timeline|track|marker|pose` | `cmd:scene.camera_set`, `timeline_set`, `track_add`, `track_update`, `track_remove`, `track_move`, `marker_set`, `qry:scene.pose`, `scene.timeline_get` | |
| `tiles layer create|delete|set|reorder|convert` | `cmd:tilelayer.create`, `delete`, `set_properties`, `reorder`, `convert` | |
| `tiles edit|fill|pin|cells|info|convert-coords|colliders` | `cmd:tilelayer.edit_cells`, `fill`, `pin_region`, `qry:tilelayer.cells`, `cell_info`, `convert_coords`, `colliders` | `edit` reads `--cells <file>` (cell list JSON) |
| `tilekit create|update|delete|duplicate|generate-set|generate-flips|get|list|preview|validate` | `cmd:tilerule.*`, `qry:tilerule.*` | |
| `catalog set|search|get|tags|folders|thumbnail|variants` | `cmd:catalog.info_set`, `qry:catalog.search`, `get`, `tags`, `folders`, `thumbnail`, `variants` | thumbnails write a PNG with `--out` |
| `catalog variant create|override|clear|rebase|detach`, `catalog instantiate` | `cmd:catalog.variant_create`, `variant_override_set`, `variant_override_clear`, `variant_rebase`, `variant_detach`, `template_instantiate` | |
| `dep graph|impact|unused|missing` | `qry:dep.graph`, `qry:dep.impact`, `qry:dep.unused`, `qry:dep.missing` | `graph --direction reverse` lists referrers and `--direction forward` lists dependencies; `graph --format dot|json` prints Graphviz DOT or JSON |
| `dep repair` | `cmd:dep.repair` | reads `--repairs <file>`; `--plan-from-missing` computes `expected_plan` from the current missing set |
| `project plan` | `qry:project.batch_plan` | reads `--ops <file>`; prints the plan and its hash |
| `project apply` | `cmd:project.batch_apply` | `--ops <file> --expected-plan <hash>`; without `--expected-plan` and without `--yes` the command refuses with exit 1 and prints the plan |
| `revisions asset-history|asset-compare|asset-restore` | `qry:revision.asset_history`, `cmd:revision.asset_compare`, `cmd:revision.asset_restore` | |
| `external link-set|link-remove|check|resolve|links` | `cmd:external.link_set`, `link_remove`, `check`, `resolve`, `qry:external.links` | `observe` has no CLI form (host-issued) |
| `export pipeline-create|pipeline-update|pipeline-delete|run|pipeline-clean|pipelines|pipeline|plan` | `cmd:export.pipeline_create`, `pipeline_update`, `pipeline_delete`, `pipeline_run`, `pipeline_clean`, `qry:export.pipeline_list`, `pipeline_get`, `pipeline_plan` | `run` blocks until the job ends or `--timeout-ms` (exit 9) |
| `export atlas-set-create|atlas-set-update|atlas-set-delete|atlas-sets|atlas-set-plan` | `cmd:export.atlas_set_create`, `atlas_set_update`, `atlas_set_delete`, `qry:export.atlas_set_list`, `atlas_set_plan` | |
| `export loss-preview|loss-policy` | `qry:export.loss_preview`, `cmd:export.loss_policy_set` | |
| `export sync-target|sync-target-remove|sync-once|sync-resolve|sync-status` | `cmd:export.sync_target_set`, `sync_target_remove`, `sync_run_now`, `sync_resolve`, `qry:export.sync_status` | |
| `sync <target>` | the run control of §2 | |

The per-command argument names are the payload member names with `_` written `-`; a member that is a structured value is read from `--json`. A payload member that no option names is a usage error (exit 1) listing the missing members.

## 2. The sync run control

`eidovra sync <project> --target <name|id> [--once] [--no-initial] [--debounce-ms <n>]` runs `cmd:export.sync_start` for the target and then **stays in the foreground** serving it until interrupted: it watches the project's directory for changes to the project's store through the platform file notification (and polls every 2,000 ms where notifications are unavailable), reloads the committed heads when another process (the application, an agent host) commits, and runs the target's pipeline as `cmd:export.sync_run_now` does. It is an in-process run control of one project, like `watch` (ADR-0811): it observes the store files, **not** other processes' memory, and it exits on SIGINT with code 5.

| Option | Meaning |
|---|---|
| `--once` | do the initial full run, then exit with the run's code (same as `eidovra export sync-once`) |
| `--no-initial` | skip the initial full run (use when the destination is known to be current) |
| `--debounce-ms <n>` | override the target's debounce for this run, `100..=10000` |
| `--on-modified ask|overwrite|skip` | override `on_modified`; `ask` in a non-interactive run (no TTY) is replaced by `skip` with a printed warning, so a script never hangs |

The run prints NDJSON events to stdout, one per line, flushed per line, with the kinds `started`, `run_started`, `file_written`, `file_skipped`, `modified`, `run_finished`, `error`, `stopped`. A sync of a project that an application instance holds open for writing reads the committed heads only and never writes the project (it writes only the destination), so it can run beside the editor; `err:store.locked` is returned only if the target's pipeline needs a write (it does not: compile reads).

Exit codes: 0 after `--once` success or SIGINT with no failed run; 5 on SIGINT while a run was in flight; 2 when a run failed with a typed error (the first one is printed); 4 on a store or destination I/O error. `modified` events with the `ask` policy make the final code 3 (precondition failure: a decision is pending) when the process exits with files still blocked.

## 3. SDK forms

The SDK (`sdk.md`) exposes one method per command and query of §1 with the typed payload of its owner, and the run control as `Project.sync(target, options) -> SyncSession` with `events()` (an async iterator of the NDJSON events), `status()` and `stop()`. Behaviour equals the CLI: same errors, same ordering, same events.

## 4. Requirements

### REQ-AUTO-030 — Every new command and query has a command-line form
- **Statement:** Every `cmd:` and `qry:` of the namespaces `scene` (override, hierarchy, template, snap, collider, camera, timeline), `tilelayer`, `tilerule`, `catalog`, `deps`, `project` (`batch_plan`, `batch_apply`), `external`, `revision.asset_*`, and `export` (pipelines, atlas sets, loss, sync) is reachable by the table of §1, except those marked host-issued.
- **Priority:** must

#### AC-AUTO-030.1 — Coverage
- **Criterion:** The traceability registry lists every command and query of those namespaces; each appears in the table of §1 or is marked host-issued in its definition, with zero missing.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, scene_namespace_command, holds(auto.has_cli_form(C) or auto.is_host_issued(C))).
evidence := static("traceability registry diff against the table of automation/scene-automation.md section 1").
```

### REQ-AUTO-031 — Project operations are explicit on the command line
- **Statement:** `eidovra project apply` never applies a plan the caller has not named: it requires `--expected-plan <hash>` or `--yes`; with neither it prints the plan and exits 1; a stale hash exits 2 with `err:project.plan_stale`.
- **Priority:** must

#### AC-AUTO-031.1 — Plan gate
- **Criterion:** `project apply --ops f` with neither option changes nothing, prints the plan with its hash and exits 1; with the printed hash it applies and exits 0; with a changed project and the old hash it exits 2 and changes nothing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_assets(20), ops_file("catalog_assign")].
do := [cli("project apply --ops f"), cli("project apply --ops f --expected-plan <printed>"), edit_a_target(), cli("project apply --ops f --expected-plan <old>")].
expect := [exit_code(1) == 1, store_unchanged_by(1), plan_printed(1), exit_code(2) == 0, exit_code(4) == 2, error_code(4) == "project.plan_stale", store_unchanged_by(4)].
```

### REQ-AUTO-032 — The sync run control
- **Statement:** `eidovra sync` serves a sync target in the foreground as §2 states, reads committed heads only, never blocks on a decision in a non-interactive run, and exits with the stated codes.
- **Priority:** must

#### AC-AUTO-032.1 — Foreground sync
- **Criterion:** With a target and a second process committing an edit to a source document, `eidovra sync` writes the changed destination files and prints `file_written` events for exactly them; SIGINT during idle exits 0; an externally modified destination file in a non-interactive run is skipped with the `ask` policy replaced by `skip`, a warning is printed, and the final code is 3.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_sync_target, second_process_committing, destination_file_edited_externally].
do := [run_sync_foreground(), second_process_commits_edit(), send_sigint_idle(), run_sync_non_interactive_with_blocked_file()].
expect := [file_written_events(2) == changed_files, exit_code(3) == 0, warning_printed(4), file_skipped(4), exit_code(4) == 3].
```

### REQ-AUTO-033 — Identical SDK and CLI behaviour
- **Statement:** For every command and query of §1 the SDK result and error equal the CLI's for equal inputs.
- **Priority:** should

#### AC-AUTO-033.1 — Parity
- **Criterion:** For 500 generated invocations over the commands of §1, the SDK result and the CLI's JSON result are equal and the SDK error code equals the CLI's typed code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, automation_invocation, holds(auto.sdk_result(I) == auto.cli_result(I)) & holds(auto.sdk_error(I) == auto.cli_error(I))).
evidence := sampled(gen.AutomationInvocation, 500).
```

## 5. Tests

### TEST-AUTO-030 — Coverage and parity
- **Verifies:** AC-AUTO-030.1, AC-AUTO-033.1
- **Method:** a registry diff; a property test of SDK and CLI equality.

### TEST-AUTO-031 — Plan gate and sync
- **Verifies:** AC-AUTO-031.1, AC-AUTO-032.1
- **Method:** integration tests through the CLI process with a second committing process.
