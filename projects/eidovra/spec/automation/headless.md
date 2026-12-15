# Headless operation: runs, rendering and export

Owner: AUTO. Index: [index.md](index.md). Binding: MCP [hosting.md](../mcp/hosting.md) §3 (headless rules
H-1 to H-5), ADR-0004 (canonical renderer), ADR-0414 (integer zoom for canonical output), ADR-0102
(single writer), ADR-0811 (CLI actor and exit codes) as amended by ADR-0816 (CLI authority), ARCH effects-jobs.md (jobs), PER (store).

## 1. What headless means

Headless means the application runs without a window, display connection or GPU device. Every command,
query, render, simulation and export is available, and every canonical output is the same bytes as in the
native application (contracts §13: canonical renders are authoritative and bit-identical).

| Rule | Statement |
|---|---|
| HL-1 | The runtime, job pool, store, canonical renderer and MCP host are linked; UI, GPU and windowing crates are not (hosting.md H-1). |
| HL-2 | Jobs use the native thread pool with `JOB_WORKERS_MAX` workers (ARCH effects-jobs.md §3.5). |
| HL-3 | Timers are the headless wake loop of ARCH runtime §5 (`recv_timeout` on the inbox). |
| HL-4 | A headless run never writes a file the user did not name, other than the project store and its temporary files named in §5, and, for `eidovra-headless mcp --http`, the discovery file of MCP security.md §4.1 at the PLAT path (hosting.md §2.1), which the host creates after binding and deletes at clean shutdown. |

## 2. Run lifecycle

1. Parse arguments; create the run's `ReplicaId` from OS entropy (ADR-0201). The actor is `cli` (cli.md §2).

**Trust class.** Every `eidovra-headless` subcommand other than `mcp` runs as actor `cli` with Human trust, and only when the
run presents the `ccr_` credential (cli.md §2, ADR-0816). Its authority is the Human base rights minus every `host.*`
capability (capabilities.md §3.2). A run without a valid credential has actor `cli-unauthenticated` and no authority. No
headless subcommand runs with Host trust. The `mcp --stdio` and `mcp --http` subcommands start the MCP host process, whose
host actor has Host trust (mcp/agent-sessions.md §1); that is the only place a headless process holds a `host.*` capability.

**Autosave.** `eidovra-headless` arms no autosave timer in any subcommand, including `mcp`: it never calls `cmd:app.timer_set` for the key `autosave.<project>`, so no timer event reaches it and it never issues `cmd:autosave.run` by itself. Two CLI forms touch autosave, and they are the only ones (cli.md §4.5). `autosave probe` and `autosave recover` do not exist as subcommands, because PER removed both CLI forms (persistence/autosave-recovery.md §4.2). The CLI route to the Keep action is `project open <path>`, which runs `cmd:project.open` with `mode: ReadWrite` (cli.md §4.2, §4.5):

| Subcommand | Command | Outcome for the `cli` actor |
|---|---|---|
| `autosave run <project>` | `cmd:autosave.run` | Host trust only; needs `host.clock` (MCP security.md M-16), which `cli` does not hold. Refused with `err:permission.denied` before the store is touched, exit 6 |
| `autosave flush <project>` | `cmd:autosave.flush` | Applied under the `cli` actor's Human base rights; writes an `Autosave` checkpoint with a sync, saved heads unchanged, exit 0 |

The store is therefore written only by the commands the user runs and by `autosave flush`.

### REQ-AUTO-016 — The headless binary has no autosave authority
- **Statement:** `eidovra-headless` runs every subcommand other than `mcp` as the `cli` actor with Human trust and no `host.*` capability, never arms an autosave timer, refuses `autosave run <project>` with `err:permission.denied` (exit 6) before any store access, has no `autosave probe` or `autosave recover` subcommand (an unknown subcommand exits 1), and applies `autosave flush <project>` as `cmd:autosave.flush`.
- **Priority:** must

#### AC-AUTO-016.1 — Run refused, flush applied
- **Criterion:** In 100 runs of `autosave run <project>` with a valid credential, each exits 6 with `err:permission.denied`, and the project store bytes are identical before and after. In 100 runs each of `autosave probe <path>` and `autosave recover <path>`, each exits 1 as an unknown subcommand and the store bytes are identical before and after. In 100 runs of `project open <path>` on a store that has an uncommitted working state from a crash, each opens the project at the heads of its last committed batch with `recovery_pending` true. In 100 runs of `autosave flush <project>` on a project with unsaved changes, each exits 0 and the store gains exactly one `Autosave` checkpoint with the saved heads unchanged. In 100 `mcp --stdio` runs of 10 minutes of injected clock time with autosave enabled, zero `cmd:autosave.run` envelopes are issued. Zero deviations.
- **Verification:** integration (TEST-AUTO-016)
- **Class:** exact

```test
kind := integration.
given := [valid_credential, runs(100), store_with_uncommitted_crash_state, runs(100), project_with_unsaved_changes, runs(100), injected_clock(600), autosave_enabled, runs(100)].
do := [run_cli("autosave run <project>"), run_cli("autosave probe <path>"), run_cli("autosave recover <path>"), run_cli("project open <path>"), run_cli("autosave flush <project>"), run_mcp_stdio_session(injected_clock(600))].
expect := [exit_code(autosave_run) == 6, error_code(autosave_run) == "permission.denied", store_bytes_after(autosave_run) == store_bytes_before(autosave_run), exit_code(autosave_probe) == 1, unknown_subcommand(autosave_probe) == true, store_bytes_after(autosave_probe) == store_bytes_before(autosave_probe), exit_code(autosave_recover) == 1, unknown_subcommand(autosave_recover) == true, store_bytes_after(autosave_recover) == store_bytes_before(autosave_recover), opened_at_last_committed_heads(project_open) == true, recovery_pending(project_open) == true, exit_code(autosave_flush) == 0, autosave_checkpoints_added(autosave_flush) == 1, saved_heads_after(autosave_flush) == saved_heads_before(autosave_flush), autosave_run_envelopes_issued(mcp_stdio_session) == 0].
```
2. Open the project (`--project`) through `Effect::Store` (PER). A run that writes takes the project's write lock, waiting up to `--wait-lock` milliseconds (§6). If it cannot take the lock, it exits 4 with `err:store.locked`. A run that only queries opens the project without the lock.
3. For a writing run, read the highest CommandId recorded for `cli` in the history under the lock (the CommandId PER records with each revision, DEF-PER-R11-860) and start the run's commands one above it (REQ-AUTO-013).
4. Apply the requested commands or start the requested host (`mcp`, `watch`).
5. Wait for every job the run requested, bounded by `--timeout-ms` (cli.md §2). When the bound is reached with a job still running, the run exits 9 and prints the job id, including for `--timeout-ms 0`.
6. Flush the store (ARCH quit rule: pending store writes complete before exit), release the lock, close the project and exit with the code of cli.md §3.

The exit code of every outcome of a run is the code of cli.md §3 (REQ-AUTO-003 is defined there).

The document subcommands of a headless run are `eidovra-headless document activate <document-id>` and
`eidovra-headless document revert <document-id> --confirmed`, the CLI forms of PER's `cmd:document.activate` and
`cmd:document.revert` (cli.md §4.2, AC-AUTO-001.2). `document revert` requires the flag `--confirmed`; without it the run changes
nothing and exits 4 with `err:store.confirmation_required`. Both run under the `cli` actor, and the revert flushes the store
before exit as every writing run does (step 6 above).

## 3. Render

`eidovra-headless render` drives `render_preview` (MCP generic-tools.md §7) with the canonical renderer. The render binding
fixes the view, the source and the size, so the command takes an existing binding and creates none (no
`cmd:render.binding_create` step is run by the CLI).

| Option | Rule |
|---|---|
| `--document <id>` | Required. The document that holds the binding (the `document` input of `render_preview`) |
| `--binding <id>` | Required. An existing `Id<RenderBinding>` of that document. A missing binding is `err:render.not_found` (exit 2) |
| `--frame <n>` | Frame index in the binding's frame range; default 0 |
| `--out <file.png>` or `--out -` | Required. A file is written atomically (§5), and its parent directory must exist. `-` writes the PNG bytes to stdout; it is allowed only when `--json` is off, because stdout must otherwise carry one JSON value. Without `--out` the run is a usage error (exit 1) |

Output: the PNG bytes of the render (identical to the MCP `image` content and to the native app's canonical output for
the same request hash). With `--json` and a file `--out`, the `render_preview` structured result of
MCP generic-tools.md §7 is printed; the PNG goes to the file only.

### REQ-AUTO-009 — Headless renders equal native canonical renders
- **Statement:** For the render requests of the golden corpus, the headless PNG bytes equal the native application's canonical PNG bytes for the same request hash, on every supported platform.
- **Priority:** must

#### AC-AUTO-009.1 — Byte equality with native
- **Criterion:** For each request of the golden corpus, the decoded pixels of the headless PNG equal the pixels of the golden with the same `GoldenKey`, compared as ADR-1112 rule 2 and AC-VER-009.6 state (BLAKE3 is the only VER hash; no PNG byte comparison is made here, since the byte identity of the PNG encoder is EXP's REQ-EXP-010 alone). The corpus is exactly the four golden views of ART `reference-golden.md` (Four golden views exist in version 1): scene `meadow-edge`, views `main` and `close`, canvas 320 by 240; scene `creature-grove`, view `main`, canvas 160 by 160; scene `small-character-depth`, view `main`, canvas 256 by 192. Each is rendered with `render --document <id> --binding <id>` against a render binding of the reference scene of ART `reference-scenes.md`, which the test fixture creates beforehand with `cmd:render.binding_create` for that view (the golden is at zoom 1, ADR-0421; the CLI has no scale option), and its `GoldenKey` width is the canvas width. Zero pixel differences on each platform in the matrix.
- **Verification:** golden-image (TEST-AUTO-009)
- **Class:** exact

```test
kind := golden_image.
given := [golden_view("meadow-edge", "main", canvas(320, 240)), golden_view("meadow-edge", "close", canvas(320, 240)), golden_view("creature-grove", "main", canvas(160, 160)), golden_view("small-character-depth", "main", canvas(256, 192)), render_binding_created_per_view(cmd:render.binding_create), zoom(1), platform_matrix].
do := [render(document, binding, view)].
golden := golden_for_key(golden_key(view)).
tolerance := exact.
expect := [decoded_pixels(headless_png) == golden_pixels(golden), pixel_differences == 0].
```

## 4. Simulation and revisions

`sim run --source asset:<id>|scene:<id> --steps <n>` drives `simulate` (MCP generic-tools.md §10): the sandbox
`cmd:sim.init` then `cmd:sim.step`. Simulation results are deterministic and independent of wall-clock time (contracts §8,
PHY). `revisions diff` drives `compare_revisions`, which pages at 1000 entries; with `--json` the output is one JSON
array of the pages (cli.md §7).

## 5. Export and atomic writes

`export` writes assets, sprite sheets and profiles to the paths the user names, with the options of cli.md §5.

### REQ-AUTO-011 — Writes are atomic and durable
- **Statement:** An export or render output file appears at its final path only when complete. The bytes are written to a temporary file in the same directory as `.eidovra-tmp-<replica hex>-<name>`, the file is flushed, the file is renamed over the final name, and the directory is flushed on POSIX. On failure the temporary file is removed and no file exists at the final path unless it existed before the run. A run killed before its rename leaves only its temporary file, which the next run in that directory removes when its replica is not live.
- **Priority:** must

Durability by platform:

| Platform | Sequence |
|---|---|
| Windows | write temporary file, `FlushFileBuffers`, `MoveFileExW` with `MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH` |
| macOS, Linux | write temporary file, `fsync` the file, `rename(2)`, `fsync` the directory |

#### AC-AUTO-011.1 — No partial file after failure
- **Criterion:** For 200 runs with injected failures at 10 random byte offsets each (a write error at offset k), no final path exists after a failed run that did not exist before it, and no temporary file remains. Zero violations.
- **Verification:** integration (TEST-AUTO-011)
- **Class:** exact

```test
kind := integration.
given := [runs(200), write_error_offsets_per_run(10, random)].
do := [run_export_with_injected_write_error(run, offset)].
expect := [(failed(run) == false or final_path_existed_before(run) == true or final_path_exists_after(run) == false), temp_files_remaining == 0, violations == 0].
```

#### AC-AUTO-011.3 — User-named output paths are created without following links
- **Criterion:** For 200 `export` and `render --out` runs whose output path the user names, the final component is created with the creation procedure of MCP security.md §5 (`O_EXCL`, no link followed on the final component, `CREATE_NEW` on Windows); for 50 paths whose final component is an existing symbolic link or junction, the run is refused with `err:permission.path_refused` and nothing is written through the link; for 50 paths whose final component is a reserved device name (`CON`, `NUL`, `COM1`), the run is refused with the same code. In every successful run the audit record `ExportWritten` names the path class (`user-named-absolute` or `user-named-relative`) and no other path text. Zero violations.
- **Verification:** integration (TEST-AUTO-011)
- **Class:** exact

```test
kind := integration.
given := [runs(200, export_or_render_user_named_path), links(50, existing_symlink_or_junction_final_component), device_name_paths(50, ["CON", "NUL", "COM1"])].
do := [run_export_or_render_out(user_named_path), run_export_or_render_out(link_path), run_export_or_render_out(device_name_path)].
expect := [o_excl_used == true, link_followed_on_final_component == false, create_new_used_on_windows == true, error_code(link_run) == "permission.path_refused", target_written_through_link == false, error_code(device_name_run) == "permission.path_refused", path_class(successful_run) == "user-named-absolute" or path_class(successful_run) == "user-named-relative", audit_record_contains_path_text == false].
```

#### AC-AUTO-011.4 — Only the registered destination is written
- **Criterion:** For 100 `export` runs and 100 `render` runs that give `--out`, the Files adapter holds exactly one destination token before the first command and every written file lies under that destination. For 100 `export` runs and 100 `render` runs whose `Effect::WriteFiles` names a token the adapter does not hold (no `--out`, or a token from another run), each returns `err:platform.file_handle_expired`, exits 4, and creates no file and no temporary file. Zero violations.
- **Verification:** integration (TEST-AUTO-011)
- **Class:** exact

```test
kind := integration.
given := [export_runs_with_out(100), render_runs_with_out(100), export_runs_with_unheld_token(100), render_runs_with_unheld_token(100)].
do := [run_export(run), run_render(run)].
expect := [destination_tokens_held_before_first_command == 1, every_written_file_under_destination == true, error_code(unheld_run) == "platform.file_handle_expired", exit_code(unheld_run) == 4, files_created_by_unheld_run == 0, temp_files_created_by_unheld_run == 0].
```

#### AC-AUTO-011.2 — Killed run leaves only its temporary file
- **Criterion:** For 100 runs killed (SIGKILL or process termination) at a random point of an export, the final path does not exist unless it existed before the run, the only new file is a temporary file of §5 name pattern, and the next run in that directory removes it. Zero violations.
- **Verification:** integration (TEST-AUTO-011)
- **Class:** exact

```test
kind := integration.
given := [runs(100, export_killed_at_random_point)].
do := [kill_export_at_random_point(run), run_next_in_same_directory(run)].
expect := [final_path_exists == false or final_path_existed_before == true, new_files_all_match_temp_pattern == true, temp_file_removed_by_next_run == true, violations == 0].
```

## 6. Concurrency across runs

Two writing runs on one project file: the store's write lock (PER) decides. A writing run waits for the lock for
`--wait-lock` milliseconds (default 0) and then exits 4 with `err:store.locked`. A query run opens the project without
the lock and reads the state of its open; a command in a query run fails with `err:store.read_only`, exit 4. Concurrent
writing runs never produce colliding ids because the id is read under the lock (REQ-AUTO-013) and each run has its own
replica (ADR-0201, REQ-AUTO-012).

### REQ-AUTO-012 — Each run has its own replica
- **Statement:** Every headless run draws a new `ReplicaId` at start, and no two runs that write to a project share a replica.
- **Priority:** must

#### AC-AUTO-012.1 — Distinct replicas
- **Criterion:** For 1000 starts across 50 concurrent processes, the drawn replicas are pairwise distinct, all in `1..=2^63-1`. Zero collisions.
- **Verification:** integration (TEST-AUTO-012)
- **Class:** exact

```test
kind := integration.
given := [starts(1000), concurrent_processes(50)].
do := [start_headless_runs(1000, 50)].
expect := [replicas_pairwise_distinct == true, collisions == 0, min_replica >= 1, max_replica =< 9223372036854775807].
```

## 7. Resource constraints

| Quantity | Value |
|---|---|
| Job workers | `min(8, available parallelism)` (ARCH) |
| Render size | The binding's canonical size at zoom 1 (REN); a PNG above 4 194 304 bytes is refused (MCP protocol.md AC-MCP-011.2) |
| Render PNG | 4 MiB (MCP) |
| Export file | 64 MiB per file in browser `file` frames (MCP hosting.md §4.5); native exports have no size limit of their own, and store objects are bounded by DATA `MAX_OBJECT_BYTES` (64 MiB) |
| Batch file | at most 4096 command lines per `--atomic` batch (one flat transaction, ARCH limit) |
| Memory | The project is opened with the store's lazy object loading (PER); no whole-project load is required |

## 8. Platform considerations

- Windows: the atomic rename uses `MoveFileExW` with replace and write-through flags (§5); the temporary file is created in the target directory.
- macOS and Linux: `rename(2)` over the target after `fsync` of the file, then `fsync` of the directory.
- Headless runs on machines without a display server and without a GPU (MCP REQ-MCP-034). The canonical renderer is CPU code (ADR-0004).

## 9. Security considerations

The CLI writes only where the user names (HL-4). Agent-initiated exports follow MCP containment (MCP security.md §5).
A headless run never opens a network listener unless `mcp --http` is given, and it binds loopback only (MCP REQ-MCP-031).

## 10. Interaction behaviour

Headless runs print progress to stderr when `--log-level info` is given and a job runs longer than one second.
Ctrl-C (SIGINT) during a wait exits 5; applied commands remain applied. `watch` observes only the events of its own
runtime (cli.md §4.5): it is not a view of another process, and the MCP `subscribe` tool of a running host is the
way to observe agent work.

## 11. Testing

TEST-AUTO-003, TEST-AUTO-009, TEST-AUTO-011, TEST-AUTO-012, TEST-AUTO-013 and TEST-AUTO-014 in [tests.md](tests.md).

### REQ-AUTO-017 — The worked MCP session runs through the headless executable
- **Statement:** The steps 4 to 20 of reference-scenarios/SCN-05-autonomous-mcp.md (the single acceptance source; mcp/worked-session.md maps each step to its MCP exchange) run through `eidovra-headless` and the SDK on one project, and each step's outcome equals the expected result of the same step in that scenario. Steps 1 to 3, 21 and 22 and the `resources/read` of step 11 are MCP-only (ADR-0811, cli.md §4.3).
- **Priority:** should

#### AC-AUTO-017.1 — Worked session equals SCN-05 steps
- **Criterion:** For each of the steps 4 to 20 of SCN-05 that has a CLI or SDK form (steps 4, 5, 6, 6a, 7 to 10, the `qry:render.cache_status` of step 11, and steps 12 to 20), the executable's outcome (`applied`, error code or exit code, and the `written` list of export) equals the SCN-05 expectation of the matching step. Zero differences over the steps; steps without a CLI form are listed as MCP-only in tests.md and are not counted.
- **Verification:** integration (TEST-AUTO-014)
- **Class:** exact

```test
kind := integration.
given := [scn05_cli_steps([4, 5, 6, "6a", 7, 8, 9, 10, "11:qry:render.cache_status", 12, 13, 14, 15, 16, 17, 18, 19, 20]), project(one)].
do := [run_cli_or_sdk_step(step)].
expect := [outcome_applied == scn05_expected_applied(step), outcome_error_code == scn05_expected_error_code(step), outcome_exit_code == scn05_expected_exit_code(step), export_written_list == scn05_expected_written_list(step), differing_steps == 0].
```
