# Performance profiling and job list

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-440 to REQ-UI-444. Budgets and reference workloads are
PERF's (`performance/`); the job model is ARCH's (`architecture/effects-jobs.md`). This file defines `ui:panel.performance`
(profiling) and `ui:panel.jobs` (the job list, a top-level panel of the panel registry, `application-shell/panel-registry.md`;
the workspace templates place it as a top-level tab).

## ui:panel.performance — Performance profiling

Shows the frame-time percentiles of the viewport and a per-pass profile of the slowest recent frames. The timings come
from the boundary's frame sampler (ADR-0967); nothing in the core is measured. The job list is `ui:panel.jobs`, a separate
panel, so this panel has no tabs.

### Layout (px)

```
+-- Performance ------------------------------------------------- sampler: running 00:12:04 --+ 24
| Frame time   p50 6.1 ms   p95 9.8 ms   p99 14.2 ms   budget 16.7 ms    frames 3 600           | 24
| +--------------------------------------------------------------------------------------------+ |
| | frame-time graph 480 × 96 px, 1 px per frame, budget line dashed                           | |
| +--------------------------------------------------------------------------------------------+ |
| Slowest frames (top 5)                                 pass breakdown                        | 20
| 1  frame 2271  24.7 ms   gpu.viewport 15.1  gpu.onion 4.2  cpu.ui 3.1                        | 20
| Jobs (summary of ui:panel.jobs): 2 running · 14 done · 0 failed                              | 20
+--------------------------------------------------------------------------------------------------+
```

- The graph is 480 × 96 px; columns of 1 px per frame for the last 480 frames; scale 0 to 33.4 ms (2 × budget) with the
  budget line at 16.7 ms.
- Percentiles are nearest-rank over the sampled window of `PERF_WINDOW_FRAMES = 3 600`.

### Data source

- Frame times are read from `HostSnapshot.frame_timings`, of type `type:FrameTimings` (PERF, `performance/measurement.md` §3;
  ADR-0147): the window of at most `PERF_WINDOW_FRAMES = 3 600` `FrameSample` values in order of `frame_index`, oldest first.
  The frame function receives the snapshot beside `AppState` (`architecture/runtime.md` §6.1), so the panel's view function
  takes it as an argument; no query returns the window and the panel sends none. The sampler's last sample time is
  `HostSnapshot.sampler_heartbeat` (`_interfaces.md` C-28).
- When `frame_timings.samples` is empty (the sampler has produced no sample yet, or it is stopped before the first sample),
  the panel shows its error line with `err:panel.no_samples` ("No frames sampled yet.", `common.md` §8) and no value in the
  frame graph, the percentile line and the slowest-frames list. It is not a query error and shows no Retry button (ADR-0147).
- The pass breakdown comes from REN's per-pass timers through `qry:render.pass_timings` (REN, `rendering/commands.md`);
  `qry:render.cache_status` holds only cache status and is not used here.
- Visible state is a function of `(AppState, last_tick)` (ADR-0972): the stale test uses the Tick time, never a wall
  clock inside the panel (DEF-UI-R1-312).
- Budgets from PERF (CR-4).

## ui:panel.jobs — Job list (top-level panel)

A table of jobs: kind, status (Queued, Running with percent, Done, Failed, Cancelled), requested by, elapsed time and
the error code for failed jobs. Its data source is `qry:job.list` and `qry:job.get` (ARCH, `_interfaces.md` C-3).
Controls: Cancel on a running row sends `cmd:job.cancel`; progress bars are display only
(`effects-jobs.md`: `job.progress` is not a panel command).

### Columns of the job table

| Column | Width px |
|---|---|
| Kind | 120 |
| Status | 96 |
| Progress | 96 (bar 80 px, 4 px high) |
| Requested by | flexible |
| Elapsed | 64 |

### Controls

| Control | Command |
|---|---|
| Cancel (ui:panel.jobs) | `cmd:job.cancel` `{ job }` (ARCH) |
| Pause sampler | `cmd:ui.sampler_pause` `{ paused: bool }` (UI shell, requested in `_interfaces.md` C-27). The sampler is boundary state; the command sets `UiState::sampler_paused`, which the host's sampler reads directly from the `UiState` it holds (`application-shell/commands-queries.md`; `_interfaces.md` CR-4); `HostSnapshot` has no `sampler_paused` field, and the panel reads the same `UiState::sampler_paused` to show "sampler paused". It is the only write of this panel's controls that is not a `job.*` command |

The Reset window action of the earlier draft is removed: the graph shows the last `PERF_WINDOW_FRAMES` samples of
the sampler and has no window of its own to reset (DEF-UI-R1-312 kept the sampler as the only source).

### Selection

A job row is a local row, not a selection target: the Jobs table has no selection; Cancel acts on the focused row.

### States

| State | Text |
|---|---|
| Sampler stopped | Header reads "sampler stopped", the graph freezes at its last value and says "stale" |
| No frames yet | Error line `panel.no_samples — No frames sampled yet.`, no Retry |
| No jobs | "No jobs have run in this session." |
| Loading, error | As `common.md` §2, §8 |

### Context menu

ui:panel.jobs: Cancel; Copy job id. ui:panel.performance: Copy percentiles; Pause sampler or Resume sampler (`cmd:ui.sampler_pause`).

### Keyboard

Up and Down move between rows of the job table and the frame list (`common.md` §11); Cancel acts on the focused row.

### Accessibility

The graph has a text alternative: the percentile line. Job progress is announced at each 25 % step.

### Native and browser

Native and browser use the same sampler interface. Browser timings are `requestAnimationFrame` intervals at the boundary
and are labelled "browser frame time" in the header; the pass breakdown is unavailable where the backend reports no timestamp queries, and the row says so.

## Requirements of ui:panel.performance and ui:panel.jobs

### REQ-UI-440 — Percentiles
- **Statement:** The percentile line shows p50, p95 and p99 by nearest rank over the sampled window and the budget value.
- **Priority:** must

#### AC-UI-440.1 — Nearest rank
- **Criterion:** For a window of 100 known frame times, p50, p95 and p99 equal the 50th, 95th and 99th sorted values exactly, with zero differences.
- **Verification:** unit
- **Class:** exact
```formal
statement := all(W, ui.frame_window_100,
        holds(ui.percentile_nearest_rank(W, 50) == array.get(array.sort(W), 49)
              and ui.percentile_nearest_rank(W, 95) == array.get(array.sort(W), 94)
              and ui.percentile_nearest_rank(W, 99) == array.get(array.sort(W), 98))).
evidence := universal.
```

### REQ-UI-441 — Graph scale
- **Statement:** The graph uses 1 px per frame over its 480 px width and a vertical scale of 0 to 33.4 ms, with the budget line at 16.7 ms.
- **Priority:** must

#### AC-UI-441.1 — Budget line position
- **Criterion:** The dashed budget line is drawn at y = 96 − round(16.7 / 33.4 × 96) = 48 px, with zero pixel differences in the golden render.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.performance"), budget_line_fixture(budget_ms(16.7), scale_ms(33.4), height_px(96))].
golden := stored_golden_image(criterion("AC-UI-441.1")).
tolerance := exact.
expect := [budget_line_y_px == 48].
```

### REQ-UI-442 — Jobs table content
- **Statement:** The ui:panel.jobs table lists each job of `qry:job.list` with its kind, status, progress, requester and elapsed time.
- **Priority:** must

#### AC-UI-442.1 — Row count
- **Criterion:** For 16 jobs (2 running, 14 done) the table has 16 rows and the summary reads "2 running · 14 done · 0 failed".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(job_rows(jobs_fixture(2, 14))) == 16 and summary_text(jobs_fixture(2, 14)) == "2 running · 14 done · 0 failed").
evidence := concrete.
```

### REQ-UI-443 — Cancel sends one command
- **Statement:** Cancel on a running job sends exactly one `cmd:job.cancel` with that job's id.
- **Priority:** must

#### AC-UI-443.1 — One envelope
- **Criterion:** Cancelling one of two running jobs sends one envelope naming that job.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [jobs_running(2)].
do := [cancel(job_row(1))].
expect := [envelopes_sent == 1, envelope == cmd:job.cancel(job(1))].
```

### REQ-UI-444 — Sampler stopped is shown
- **Statement:** When `last_tick − sampler_heartbeat ≥ SAMPLER_STALE_MS = 2 000` (both Unix ms of Tick time, the sample time is `HostSnapshot.sampler_heartbeat`, an `Option<Timestamp>`; `None` before the first sample is never stale and shows the error line `err:panel.no_samples`), the header reads "sampler stopped" and the graph is marked stale. A paused sampler (`UiState::sampler_paused`) reads "sampler paused" and is never stale.
- **Priority:** must

#### AC-UI-444.1 — Stale detection on Tick time
- **Criterion:** With scripted values: sampler_heartbeat = `Some(1 000 000)` ms and last_tick values 1 001 999 (header "running"), 1 002 000 (header "sampler stopped", graph stale). A new `sampler_heartbeat` of `Some(1 002 010)` with last_tick 1 002 010 returns the header to "running" at that Tick, and `sampler_heartbeat = None` with last_tick 5 000 000 never reads "sampler stopped". Zero mismatches over the script; the test drives Ticks only and never reads a wall clock.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sampler_header(1001999, Some(1000000), false) == "running" and sampler_header(1002000, Some(1000000), false) == "sampler stopped" and graph_stale(1002000, Some(1000000), false) == true and sampler_header(1002010, Some(1002010), false) == "running" and sampler_header(5000000, None(), false) \== "sampler stopped").
evidence := concrete.
```

#### AC-UI-444.2 — Pause is not stale
- **Criterion:** With `sampler_paused = true` and last_tick 1 010 000 ms, sampler_heartbeat `Some(1 000 000)` ms, the header reads "sampler paused", the graph is not stale, and the frames stay visible; zero envelopes other than the single `cmd:ui.sampler_pause` of the Pause control.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(sampler_header(1010000, Some(1000000), true) == "sampler paused" and graph_stale(1010000, Some(1000000), true) == false and frames_visible(1010000, Some(1000000), true) == true and envelopes_besides_pause(1010000, Some(1000000), true) == 0).
evidence := concrete.
```

### TEST-UI-440 — Percentiles
- **Verifies:** AC-UI-440.1
- **Method:** unit

### TEST-UI-441 — Budget line
- **Verifies:** AC-UI-441.1
- **Method:** golden-image

### TEST-UI-442 — Jobs rows
- **Verifies:** AC-UI-442.1
- **Method:** unit

### TEST-UI-443 — Cancel
- **Verifies:** AC-UI-443.1
- **Method:** ui-interaction

### TEST-UI-444 — Stale sampler
- **Verifies:** AC-UI-444.1, AC-UI-444.2
- **Method:** ui-interaction
