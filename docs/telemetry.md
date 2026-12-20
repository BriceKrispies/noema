# Telemetry

Spans and counters for diagnosing where Noema spends time (WG-6265). Every run is recorded by default into the run
journal (WG-6760, below). `--telemetry[=PATH]` still writes one process's trace to a file of your choosing, and
`NOEMA_JOURNAL=off` turns the default recording off. Traces are JSON Lines.

Code: `ffi/noema_telemetry.c` (the recording runtime), `NoemaShell/Telemetry.lean` (the Lean API,
the switch and the summary), and the call sites in `NoemaShell/` and `Noema/Backend/LeanGen.lean`.

## Automatic recording and Datalog (WG-7147)

Lake links `ffi/noema_entry.c` into the package executables. The shared entry
point opens one `process.main` span around the Lean main callback, including
tools with no explicit spans. It keeps the program's arguments, output and
exit code. Existing spans supply detail. This boundary excludes runtime
initialization and finalization. CPU gauges include process startup.
The test driver groups both lanes, warm-ups and child tools into one run.
It measures the build separately and prints the journal folder. Journal
inspection commands skip default recording so reading a run cannot evict it.

```sh
noema runs list
noema-query telemetry RUN
noema-query telemetry RUN scripts/profile-tests.dl
noema-query telemetry RUN scripts/profile-runtime.dl
noema-query telemetry RUN -e 'slow(T,M) :- telemetry_test(_,_,T,M,_), M > 2000. ? slow(T,M).'
noema-query datalog --run BEFORE --run AFTER -e 'slower(A,B,T,X,Y) :- telemetry_test(A,_,T,X,0), telemetry_test(B,_,T,Y,0), Y > X. ? slower(A,B,T,X,Y).'
noema-query --db store.db --repo project datalog --run RUN -e 'observed(K,F) :- telemetry_attr(_,_,_,"path",F), construct(K,_,F,_,_). ? observed(K,F).'
```

For a live or completed run, the following query selects operation totals without
building the detailed span, sample or frame relations.

```sh
noema-query telemetry RUN -e '? telemetry_summary(R,F,Name,Calls,Ns,Longest,Open).'
```

Each trace contributes its own totals. Overlapping and nested durations count
toward each span's inclusive time. Open spans are measured provisionally to
the last clock observed in their file. Use `telemetry_accounting` for wall time.

A driver can run `noema telemetry profile --follow-until FILE DIR` while writing
traces, then create FILE after all writers finish. Keep this signal outside
the writers' grants and record the observer separately. The reader folds
complete JSON lines as the journal grows. At finalization it lists the files
again, checks cached prefixes byte for byte and consumes the remaining records.
Changed inputs use a fresh read. The speculative prefix budget is 128 MiB per
file and 256 MiB in total. It limits retained bytes, not the size of decoded
records. A normal profile always reads the full journal from scratch.

Use a journal id or a folder path containing a separator. Relations are
read-only and scoped to this query. A run key is the folder name, a file key
is the trace basename within it. A matching path alone does not establish
revision identity. Check the recorded revision or snapshot before drawing
conclusions about a particular checkout. Trace data never enters the checker.

| Relation | Columns in order |
| --- | --- |
| `telemetry_run` | run, status, exit as text or `unknown` |
| `telemetry_summary` | run, file, span name, calls, inclusive ns, longest ns, truncated calls |
| `telemetry_process` | run, file, label, pid, epoch ns, last event ns |
| `telemetry_gauge` | run, file, metric, last value, maximum |
| `telemetry_span` | run, file, id, parent, thread, name, start ns, elapsed ns, self ns, closed/truncated |
| `telemetry_attr` | run, file, span id, key, value as text |
| `telemetry_count` | run, file, counter, sum |
| `telemetry_coverage` | run, file, covered ns, uncovered ns, open spans, dropped records, bad lines |
| `telemetry_sample` | run, file, thread, time ns, function RVA, resolution, symbol |
| `telemetry_stack` | run, file, sample index, thread, time ns, kind, weight |
| `telemetry_frame` | run, file, sample index, depth (leaf is 0), label |
| `telemetry_allocation` | run, file, requested or sample-estimate, bytes |
| `telemetry_wait` | run, file, span id, kind, elapsed ns, closed/truncated |
| `telemetry_repeat` | run, operation, key, value, closed call count, elapsed sum ns |
| `telemetry_accounting` | run, observed ns, operations ns, leaf ns, wait-only ns, gap ns, traces without clock |
| `telemetry_group` | run, file, test group |
| `telemetry_revision` | run, file, driver-supplied Git revision |
| `telemetry_test` | run, lane, test group, elapsed ms, exit code |
| `telemetry_phase` | run, phase, elapsed ms |

Coverage is the union of closed detail spans on a process timeline. It
excludes the main envelope. Self time subtracts direct children on a nested
span stack. Do not add child-process durations to a parent's elapsed time
or sum concurrent lanes to get suite wall time. Inspect drops, malformed
lines and open spans before interpreting results. Driver phases are outer
measurements. The timed phase includes both lanes.

On Windows x64, the existing drain thread periodically checks threads of
its own process for advancing CPU time, then captures their instruction
pointers. `NOEMA_SAMPLE_MS` selects the requested period (20 by default,
5–1000, or 0 to disable sampling). Scheduling and CPU accounting are coarse.
A `sample` record has `t`, `tid` and `rva`. At exit, `symbol` records map
exact executable function starts to COFF names. Samples with no matching
name remain `unresolved`, including leaf functions without unwind info.
Addresses outside the executable are `outside-image`. The counter
`sampling.missed` reports collection failures and capacity limits.
Samples indicate where a thread was observed. Counts cannot establish
exact durations, call counts or execution of an unobserved branch.

### Runtime observations and wall accounting (WG-7235)

`noema runs show RUN` and `noema-query telemetry RUN` report the observed
interval from the earliest trace epoch to the last timestamped event.
Within this window, operations + wait-only + gap = elapsed. Each term
counts overlapping processes and threads once. Closed operations exclude
process, stage, phase, test and sandbox launch/child envelopes and non-leaf
roots. Leaf time is the subset in childless operations. Wait-only is the
union of explicit waits outside those operations. Truncated spans supply
no coverage. Traces without an epoch are counted and excluded. Check for
clock skew and compare the window to an independent stopwatch. Time
before the first recorder and after the last flush is outside this window.

```sh
noema-query telemetry RUN -e '? telemetry_accounting(R,Wall,Ops,Leaves,WaitOnly,Gap,Missing).'
noema-query telemetry RUN -e 'caller(F,I,A,B) :- telemetry_stack(R,F,I,_,_,"cpu",_), telemetry_frame(R,F,I,0,A), telemetry_frame(R,F,I,1,B). ? caller(F,I,A,B).'
noema-query telemetry RUN -e 'hot(Op,K,V,N,T) :- telemetry_repeat(_,Op,K,V,N,T), N > 5. ? hot(Op,K,V,N,T).'
```

* Native Windows x64 stacks follow unwind information for known images.
  CPU means the thread's CPU clock advanced since the last check. Idle
  samples give context when it did not advance. Neither identifies an
  exact blocking interval. Unknown frames and missing symbols survive.
  The syntax exporter takes cooperative Rust stacks at span boundaries
  (`boundary`), which are biased toward those boundaries.
* The sandbox records mutex, child and pipe waits for any tool, plus
  job-wide user and kernel CPU, process count and transferred bytes on
  `sandbox.child` when available. These totals include descendants.
  Read and write spans have kind `io-call` and include CPU and scheduling.
  A Node sync file read also records `thread.cpu_ns` where available.
  The difference is an upper bound on blocking, subject to clock resolution.
* Linked Lean object allocation calls and Rust exporter allocator requests
  have cumulative byte and call gauges. These omit foreign heaps and do
  not measure retained memory. The shared Node adapter
  (`node --require ./runtime/telemetry/node.cjs` in a run, or embedded by
  the launcher) uses in-process V8 CPU and heap sampling. Allocation stack
  weights estimate bytes. GC samples and delivered `gc.events` and
  `gc.elapsed_ns` counters can be incomplete during synchronous work.
  The CPU profiler checkpoints at span boundaries or timer ticks after
  15 seconds. The next window grows to at most 60 seconds based on the
  measured cost of stopping, recording and restarting the profiler.
  `profile.next_window_ms` records the selected interval. Heap sampling uses
  longer windows to avoid collecting a large heap at every CPU checkpoint.
  Inspect the `profile.start` and `profile.checkpoint` spans, window counts
  (`profile.windows`, `profile.heap_windows`) and `profile.unavailable`.
  A hard kill can lose the active window. Other stack weights carry no
  duration. Set `NOEMA_SAMPLE_MS=0` to disable stack sampling.
* The Node input batch records `input.lookup_observations`, `input.lookup_repeated`
  and `input.lookup_rechecks`. A synchronous path predicate checks every live
  answer, then replays each distinct absolute path once per predicate instance
  before publication. Conflicting observations invalidate the batch. The
  `input.validate-lookups` span separates that replay from byte revalidation.
* Repetitions group closed spans by operation and the first available
  digest, path, key, unit, file or definition within the run. The elapsed
  sum includes overlap. Check configuration and effects before reusing work.
  External programs without an adapter expose only host observations.

### Computation reuse (WG-7237)

`scripts/profile-runtime.dl` reads `compute.hit.NAME`, `compute.miss.NAME`,
`compute.invalidate.NAME`, `compute.evict.NAME` and `compute.bypass.NAME` from
`telemetry_count`. A bypass counts a miss served without displacing an
entry already used in the same bounded scan.
A hit is a saved derivation. Its cost varies with the input, so compare
enclosing spans for the same completed work. A miss counts an attempt,
including one that throws. The Node runtime flushes counters at export or
unit boundaries. An interrupted unit can have incomplete counts.

`NoemaShell.Computation` derives typed values from request-local sources.
Replacing a source advances its revision. A derived value depends on the
revisions of its direct inputs, including other derivations. During Datalog
queries, fact selection and evaluation share a parsed program while evaluation
still reads the selected facts. The Node equivalent in `runtime/compute/node.cjs`
checks a tuple of primitive values or scoped identities and bounds retention
by entries and weight. Use immutable inputs, one sequential owner, and a fixed
derivation for each key. Keep authorization, validation of live inputs,
side effects and publication outside the derivation.

### Checking reuse (WG-7241)

Set `NOEMA_VALIDATE_REUSE=1` in the process running a check. The TypeScript
ingestion script forwards `--validate-reuse` across its sandbox boundary.
The reference costs extra work. Leave the switch unset when measuring throughput.
Use the same source snapshot, toolchain and limits on both paths.

| Boundary | Comparison |
|---|---|
| Repository ingestion | Replay reused steps, including negative reads, directory walks, ordered objects, levels and refusals. Rebuild stored sources and check intact roots against the reconstructed census and step list. |
| Query | Reparse the Datalog program and rewalk cached syntax trees with the same repository, snapshot and grammar tables. Include errors. |
| Evidence | Recheck conclusive hits in the sandbox and compare the proof outcome, statement, axioms, checker identity and refusal details. |
| TypeScript export plan | Build new programs without shared source trees, verdict aliases or render caches. Compare all staged file names and bytes before publication. |
| TypeScript census and checked project edits | Run full translation rounds with scan lookups. Compare ordered native declarations, refusals and verdicts at census. Rebuild the edited runtime inventory with no prior effect summaries. |

The pure `incr.check` RPC takes `{"validate":true}` independently of the
environment. It returns `matchedFresh` and replaces a disputed result and cache
with fresh per-object checking. The shell rejects disputed answers. Look for
`compute.reference.NAME` spans and `compute.validated.NAME`,
`compute.mismatch.NAME` or `compute.validation_failed.NAME` counters.
A missing counter does not certify a hit.

For a new adapter, choose an immutable input and an independent reference.
Record absent lookups as well as present ones. Include context such as fuel
and toolchain identity. Compare the full answer before any repair, including
order, errors and effects. Use `Noema.Incr.Validation.firstMismatch` to replay
edits and `Computation.verify` for an IO reference. Node memo validation
defaults to `Object.is`. Supply an exact comparator for structured results.
The Lean equality proofs assume an accurate record of inputs and a correct
previous derivation for direct reuse. A differential test cannot detect a
bug shared by both paths. Arbitrary tool executions and external plugin
internals do not participate automatically.

### Input batches (WG-7236)

`scripts/profile-runtime.dl` reports `input.hits` for reused byte buffers,
`input.blob_hits` for repeated content-addressed tool inputs,
`input.bytes_reused`, `input.fills` and `input.rechecks`. An `io.read` span
measures an actual filesystem call, including independent verification.
The OS may satisfy that call from memory. A logical cache hit has an
`input.reuse` span including its access and metadata checks.

The shared Node reader is scoped to synchronous input loading. It retains
at most 128 MiB and 32,768 cached byte buffers. Every retained file must
match an independent byte read before publication, including single reads.
Overflow reads keep metadata and a SHA-256 digest. Missing reads must still
fail with the original code. File and directory probes must return their
original answers. Evidence for these checks scales with the lookups.
These checks cannot provide filesystem-wide atomicity. Verification and edits
use live reads.
Interrupted batches may leave a private `.pending-*` directory. Its files
have no validation status and must never be taken as completed exports.

Syntax bundle readers overlap each other and the parser. The two readers
each prefetch at most a 4 MiB prefix, continuing larger files on the same
handle in the consumer. Compare elapsed bundle time and foreground
`wait.input` spans. Summing parallel `nsyn.read` spans overstates wall time.
For a direct comparison, setting `NOEMA_INPUTS=off` in the exporter process
selects serial syntax reads or uncached Node compiler reads.

## Run journal (WG-6760)

Each run is recorded by default in the run journal:

```
%LOCALAPPDATA%\Noema\runs\<run-id>\        (NOEMA_RUNS_DIR overrides the folder)
  00-driver.jsonl, 01-bundle.jsonl, ...   one trace per process of the run (the schema below)
  run.json                                command, cwd, start and end, exit, peaks, killed flag (written once, at the end)
  lock                                    pid and identity of the live top-level process, and the start record
                                          (second line; removed at the end)
  peaks.log                               one line per process: its start, then its stop with its peaks
```

The run id is `YYYYMMDDTHHMMSSmmm-PID` (UTC), so the folder names sort by start time.

- A run is one top-level invocation of a Noema executable (or of a driver script, `scripts/ts-ingest.sh`). The
  top-level process reserves the folder and its lock on the calling thread, exports `NOEMA_RUN_DIR`, and arms the
  recorder: records are kept in memory until the trace file is open. Opening the trace, appending the start line to
  `peaks.log` and retention run on a background task that the exit waits for. Its unsandboxed children join the run
  through that variable, each writing a separate `NN-<process>.jsonl`. After eight occupied names the prefix uses a PID and a collision counter.
- The exit writes the peaks and CPU time the process kept in memory, and the peaks of each child from its stop line in
  `peaks.log`. A process with no stop line (killed, or a non-Lean writer) is summarised from its trace at that point.
- A sandboxed child gets `NOEMA_JOURNAL=off` (the sandbox environment is otherwise minimal, so it cannot join): it
  records only when it is given an explicit `--telemetry=PATH`. The sandbox launcher records the job's figures in its
  own trace, and the driver passes the stage traces explicit paths in the run folder.
- The Rust exporter (`nsyn-export`) and the Node checker (`telemetry.cjs`) join the same way (Node was checked by a manual run
  joining a run folder; the Rust join is compiled but was not run, see the WG-6760 report). A standalone run of them
  without a run folder records nothing unless given a path.
- **Retention.** When a new top-level run starts, it takes the journal lock (`.lock`), keeps the newest
  `NOEMA_RUNS_KEEP` folders (default 10; at least 1), and deletes the older ones. A folder whose run is live (its
  `lock` names a live process with the recorded identity) is never deleted, however old. Deletion is only of direct
  children of the journal folder, after resolving real paths; anything else is refused.
- **run.json** holds `status` (`running` while live; `done` after a normal end; `killed` when the top-level process
  died without ending the run), `killed`, `exit`, `command`, `cwd`, `pid`, `start`/`end` (ISO and ms), and
  `processes`: for each trace, `peak_ws_bytes`, `peak_private_bytes`, `cpu_ns` and `clean` (false when the trace has no
  stop record, i.e. the process was killed).
- **Measured (WG-6760, this machine, Windows 10, job-capped, median of wall time; `off` = NOEMA_JOURNAL=off, `tel` =
  off plus `--telemetry=PATH`, `on` = default journal):**
  - one `describe` request, 10 repetitions: off 47.9 ms, tel 47.9 ms, on 49.8 ms. The journal adds about 2 ms.
  - the store commit of the factorial script ten times over (90 requests), 7 repetitions: off 134.7 ms, tel 137.0 ms,
    on 140.3 ms. The journal adds about 4 percent.
  - a process that exits almost at once (no arguments), 10 repetitions: off 21.1 ms, on 30.8 ms. This is the worst
    case: the exit waits for the background trace start, so the journal adds about 10 ms.
- **Off:** `NOEMA_JOURNAL=off`. **Explicit file:** `--telemetry=PATH` writes that file only and creates no run folder.

Commands:

```
noema runs list            the runs, newest first: id, status, exit, start, wall s, peak MB, command
noema runs show ID         the profile of a run (the output of `noema telemetry profile FOLDER`)
noema runs path           the journal folder
noema runs begin PID CMD   (for drivers) start a run owned by process PID; prints its folder
noema runs end FOLDER EXIT (for drivers) finish a run started by `runs begin`
```

`runs` commands are not recorded themselves.

## Switch

```
noema --telemetry rpc < requests.jsonl                 # writes noema-telemetry.jsonl in the working directory
noema --telemetry=trace/run1.jsonl rpc < requests.jsonl
noema --db store.db --telemetry=t.jsonl call txn.commit '{...}'
```

- `--telemetry` anywhere on the command line turns recording on; `--telemetry=PATH` also sets the file.
  The last one wins. An empty path is an error.
- The switch is stripped before the rest of the arguments are parsed, so it works with every subcommand.
- Every Noema executable takes it (and records into the journal when it is not given): `noema` (all subcommands), `noema-audit`, `noema-ingest`,
  `noema-sandbox-demo`, `noema-evidence-test`, `noema-nmir-test`, `noema-tests` and the other
  `noema-*-test` executables, `noema-cemit-probe`, and the programs Noema generates.
- A generated program (`out/native/<hash>/<build-id>/prog.exe`, from `compile.native` or `exec.native`) takes the same
  switch when run directly. `exec.native` does not forward the switch to the program it runs in the sandbox.
- Without the switch, the process is recorded in the run journal (above), unless `NOEMA_JOURNAL=off`.
- If the file cannot be created, the executable exits with status 2 and a message on stderr.
- `--telemetry-run=ID` (WG-6711) writes `"run":ID` into the header, so the traces of the processes of one run (a
  driver script's stages) are recognised as one run. Like `--telemetry`, it is stripped before the other arguments are
  read; arguments after `--` are left for the program the tool runs.
- The TypeScript ingest's non-Lean programs take the same two switches and write the same schema: the layer-1
  exporter `nsyn-export` (Rust, `plugins/syntax/exporter/src/tel.rs`) and the Node checker export
  (`plugins/typescript/export/telemetry.cjs`, which also writes `PATH.sampler.jsonl` from a worker thread that samples
  the process memory and CPU every 100 ms while the main thread is inside a long synchronous call).

## Recording model (when on)

- Each thread has its own ring buffer of 65536 fixed-size records (48 bytes each), allocated on the thread's
  first record. A span begin and a span end are one record each.
- The hot path reads a timestamp (`QueryPerformanceCounter`), looks up the name id in a table that is
  append-only under a short critical section, and stores one record. It never waits for the file and never
  performs I/O.
- A background thread drains the rings, formats each record into a buffer and writes it in blocks. It sleeps
  when there is nothing to do.
- If a ring is full, the record is dropped and counted. The owner never blocks. The drop counts are written at
  the end of the run as `drop` records.
- Stopping happens when the executable returns from its `main` (the Lean side calls `stop` in a `finally`), and
  at process exit through `atexit`. Stopping turns the flag off, drains everything, writes the drop counts and
  closes the file. Spans still open when the file is closed have only their begin record.
- A killed process (a sandbox wall or memory limit ends it with `TerminateJobObject`, so neither the stop nor
  `atexit` runs) keeps its trace (WG-6711): the drain thread flushes the file at least every 100 ms, and writes the
  process gauges at the same period. At most the last 100 ms of records are lost. `noema telemetry profile` closes
  the spans still open at the process's last record and marks them truncated.
- Every 100 ms, and at the stop, the drain thread writes the process gauges: working set, private bytes (commit) and
  CPU time (user and kernel); at the stop also the peak working set and peak private bytes.
- Telemetry is Windows only. On other platforms the C side compiles to a no-op.

## Schema (version 1)

One JSON object per line. The first line is the header:

```
{"schema":"noema-telemetry","version":1,"unit":"ns","clock":"QueryPerformanceCounter","pid":14940}
```

Records, all times `t` in nanoseconds since the start of recording (monotonic clock). Parsers should ignore unknown keys
and unknown `k` values. Version 1 is the only version so far; the header's `epoch_ns`, `run` and `process`, the attribute
and the gauge were added by WG-6711 without a version change.

<!-- generated:telemetry -->
Schema version 1: one JSON object per line.

| record | fields | meaning |
| --- | --- | --- |
| header | `{"schema":"noema-telemetry","version":1,"unit":"ns","clock":"QueryPerformanceCounter","pid":PID}` and, since WG-6711, `"epoch_ns":E`, `"run":ID`, `"process":NAME` | the first line: the clock, the process, the wall clock (Unix ns) at `t` = 0, the run id, the program (non-Lean writers) |
| span begin | `{"k":"b","id":ID,"p":PARENT,"n":NAME,"t":T,"tid":TID}` | a span opened on thread `tid`; `p` is the id of the enclosing span on the same thread, `0` at top level |
| span end | `{"k":"e","id":ID,"t":T,"tid":TID}` | the span `id` closed |
| counter | `{"k":"c","n":NAME,"v":VALUE,"t":T,"tid":TID}` | a counter event adding `v` to `NAME` |
| runtime stack | `{"k":"stack","n":KIND,"tid":TID,"t":T,"frames":[FRAME,...]}` | leaf first. A frame is a symbol label or an executable RVA. For allocation samples v is estimated bytes. |
| native sample | `{"k":"sample","rva":RVA,"tid":TID,"t":T}` | the observed thread's function start relative to the executable, 0 outside it or 1 for an unknown start |
| native symbol | `{"k":"symbol","rva":RVA,"n":NAME}` | the executable's name for an observed function start, resolved when recording ends |
| drop | `{"k":"drop","tid":TID,"n":COUNT}` | `COUNT` records of thread `TID` were dropped (`tid` 0: threads that found no ring slot) |
| attribute | `{"k":"a","id":ID,"n":KEY,"s":STR}` or `{"k":"a","id":ID,"n":KEY,"v":N}` | a string or number attached to the span `id` (a file path, a node count, memory at a stage's begin and end) |
| gauge | `{"k":"g","n":NAME,"v":VALUE,"t":T}` | the value of `NAME` at `t` (not a sum): `proc.ws_bytes`, `proc.private_bytes`, `proc.cpu_ns`, `proc.peak_ws_bytes`, `proc.peak_private_bytes`; Node adds `node.heap_used_bytes`, `node.heap_total_bytes`, `node.external_bytes`, `node.array_buffers_bytes` |
<!-- end generated -->

- `id` is `(ring number << 40) | sequence`, unique across threads, below 2^53.
- `tid` is the operating system thread id.
- `NAME` is a JSON string; the names used are listed below.

A stage (`Telemetry.stage`, `stagePure`) is a span with the attributes `mem.begin.ws`, `mem.begin.private`,
`mem.end.ws`, `mem.end.private` and `mem.end.peak_private`: what the stage retained, and the peak so far.

Parsers should ignore unknown keys and unknown `k` values. Version 1 is the only version so far.

## Span names

| name | where |
|---|---|
| `rpc.request` | each request line on stdin (`Rpc.loop`) |
| `rpc.shell <method>` | a method implemented by the shell (`tool.run`, `compile.native`, `exec.native`, `evidence.check`, `render.*`, ...) |
| `rpc.prepare` | the shell's attestation step before a pure method (primitive proof checks for `txn.*`) |
| `rpc.pure <method>` | the pure handler of a method (the whole `Api.Server.handle` call for that line) |
| `rpc.persist`, `rpc.reload` | persisting a changed store, and reloading after a failed persist |
| `store.open`, `store.load`, `store.persist`, `store.persist.genesis` | SQLite store open, validation and load, commit append, first-revision commit |
| `check.entry`, `check.snapshot`, `specialize`, `lower`, `codegen` | the pure steps of preparing a program (`ExecMethods.prepare`, codegen) |
| `native.runtime`, `native.elaborate`, `native.link` | `lake build` of the runtime archives, `lean -c` on the generated module, `leanc` |
| `exec.broker`, `exec.run` | a brokered program run; a run of the native executable in the sandbox |
| `tool.run` | a tool run (`ToolRun.runRequest`) |
| `sandbox.launch` | every launch of an executable in the OS sandbox (proof checks, tools, native programs, renders in stills mode) |
| `evidence.check`, `evidence.lean` | a proof check; the sandboxed `lean` run inside it |
| `render.env`, `render.run` | render harness: environment record, the GPU-locked run |
| `program.run` | a generated program's `main` (`Telemetry.withSwitch` plus the run) |
| `rpc.parse` | the JSON parse of a request line (the span of `rpc.pure` is named from it, not from a second parse) |
| `store.persist.tx`, `.delta`, `.objects`, `.edits`, `.pairs` | a commit's transaction; the canonical encoding and hashing of the new rows (`rowsForCommit`); the object reads and inserts (`objects`, `bytes`); the entry edits of each new revision, and the two snapshots' pair lists they are diffed from (`base_pairs`, `new_pairs`) |
| `sandbox.run` | the launcher's launch, with the job's figures as attributes: `exe`, `exit`, `timed_out`, `mem_limit_hit`, `cpu_limit_hit`, `user_ms`, `kernel_ms`, `peak_mem_bytes`, `wall_ms` |
| `main`, `init_start`, `init_done`, `gpu.prepare` (`gpu.instance`, `gpu.adapter`, `gpu.device`, `gpu.prepared` with `backend`, `adapter`), `gpu.join`, `gpu.fallback`, `window_requested`, `event_loop`, `window_build`, `window_created` (`backend`, `adapter`, `format`), `frame1_begin`, `frame1_end`, `frame1_presented`, `input_fed`, `input_handled`, `input_visible`, `input_presented` | the egui host's startup (`runtime/noema-host-egui/src/telemetry.rs`; see "The egui host" below); instants are spans of no length, each recorded once |
| `sandbox.sweep`, `.profile`, `.stage`, `.grant`, `.grant.dir`, `.child`, `.cleanup` | the phases of a sandbox launch (C, `ffi/noema_sandbox.c`): finishing dead launches, the AppContainer profile, the staging copies, the directory grants (ACL), the child's run, the revocation and removal |
| `sandbox.grant.tree`, `sandbox.tree.grant` | a tree grant of a launch (WG-6713): the check that the tree's capability ACE is in place (attribute `tree_reused` 1 when it is) and, only when it is not, the one-time grant (`sandbox.tree.grant`) |
| `syntax.files`, `.bundle.read`, `.bundle.index`, `.store.open` | `noema-syntax commit`: its inputs and the store open (stages) |
| `syntax.file` (`path`, `bytes`, `tree_bytes`, `level`), `.classify`, `.regions` | each file: its classification and the split of its tree into region objects |
| `syntax.batch` (`objects`, `request_bytes`, `files_so_far`), `.reused`, `.encode`, `.render`; `syntax.census` | each batch commit: the reuse check, the encoding of the objects, the request text; then the RPC step's own spans; the census commit |
| `facts.batch`, `facts.batch.encode` | each batch of `FactStore.commitObjects` (the dialect constructs of every plugin) |
| `ts.export.read`, `.decode` (`files`, `nodes`, `types`, `symbols`), `.check`; `ts.tree`, `ts.source`, `ts.tree.index` | `noema-ts`: the checker export read and decoded; the sources read; the tree built |
| `ts.translate`; `js.run.*`, `js.round.*`, `js.fixpoint.*`, `js.settle.*` | the layer-3 translation (`JsCensus.runM`) by phase; `js.translate.construct` (`key`, `kind`, `file`, `chars`, `line`) is each construct of the first round, `js.settle.row` each row of the first settling pass |
| `ts.verdicts`, `ts.census.report`, `ts.jscensus.report`, `ts.typecheck` | the census verdicts, the reports, the type check of the translated definitions |
| `ts.l2.store.open`, `.files`, `.checker`, `.analyse`, `.objects`, `.commit` | `noema-ts query-l2` |
| `nsyn.bundle`, `nsyn.list`, `nsyn.files`, `nsyn.file` (`path`, `bytes`, `grammar`, `tree_bytes`, `refused`), `nsyn.write` | the layer-1 exporter |
| `node.export`, `ts.load`, `ts.config`, `ts.program`, `ts.checker`, `ts.check`, `ts.check.file` (`path`, `chars`), `ts.diagnostics`, `ts.export.nodes`, `ts.export.file` (`path`, `nodes`), `ts.export.write` | the Node checker export |
| `ts.project.frontend` | The Node project editor. Its immediate child spans time input loading, original compilation, stored-model comparison, edit application, edited compilation, binding checks, waiting for commit, and writing the checkout. |
| `ts.compiler.create-program`, `.diagnostics`, `.emit`, `.source-models`, `.query-facts` | Compiler work within each original or edited compilation. A batch records the edited compilation for each step. |
| `ts.project.read-source`, `.verify-original`, `.wait-for-compiler`, `.prepare`, `.persisted-readback` | Native workers. Input reads overlap compiler loading. Original verification overlaps the edit and recompilation. The foreground `ts.project.await-commit` measures the wait after the compiler authorizes publication. |

Counters: `ts.constructs`, `ts.translated`, `ts.refusal <name>` (layer-3 refusals by name), `ts.l2.constructs`,
`ts.error TS<code>` and `ts.missing-module <name>` (the checker's errors), `nsyn.files`, `nsyn.refusal parse-error <grammar>`.

The translation is pure. It takes a probe (`JsCensus.Probe`): `run` uses `Probe.none` in `Id`, `noema-ts` one that
records spans, so the timed code and the untimed code are the same definitions.

## Overhead

Measured on the machine used for this work: Intel i7-8700K, 6 cores, Windows 10. Other processes were using
67 to 97 percent of the CPU during the measurements, so process-level timings are noisy.

Per instrumented point (in-process loop, `Telemetry.span` around about 2 microseconds of work per iteration,
200000 iterations, compiled against the built runtime):

| | cost |
|---|---|
| telemetry off, `span` | within noise of the bare loop (the off path is one read of the flag, plus the call) |
| telemetry on, `span` | about 120 ns more than the bare loop per span; 0 records dropped |

The off path measured within noise of the bare loop (about 2 microseconds per iteration, the difference
between the two is below the noise of the run).

Process level, the repeatable workload `rpc` on 3000 `noema.describe` requests (9000 spans when on):

| configuration | CPU median (min) of 5 runs |
|---|---|
| base build (HEAD before WG-6265) | 4906 ms (3734 ms) |
| this build, telemetry off | 4734 ms (3750 ms) |
| this build, telemetry on | 4297 ms (3625 ms) |

These differences are within the noise of the shared machine, so they do not resolve a 5 percent effect in
either direction. The per-span cost bounds the effect instead: three spans per request at about 0.12
microseconds each is about 0.4 microseconds against roughly 1.5 milliseconds per describe request, under
0.03 percent. The pure handler is not instrumented inside, so the summary shows one span per method.
When telemetry is on, each request line is parsed a second time to name its span (`methodOf`); that cost is
part of the on figure above.

The per-record throughput is the limit. A thread producing more than about 4 million records per second
sustained will overflow its ring while the drain catches up, and the surplus is counted as dropped. The
work-paced measurement above dropped nothing (800000 records). A tight loop of spans with no work dropped most
records, which the summary reports.

### The TypeScript ingest instrumentation, switched off (WG-6711)

Same machine, same method at process level: each stage of `scripts/ts-ingest.sh` on `corpus/web` (812 files), run
under the sandbox launcher with telemetry off, five runs alternating the build before WG-6711 (base) and this one
(new). Job CPU (user + kernel) in ms, from the launcher's `EXIT` line; the machine was shared, so the noise is large.

| stage | base: median (range) | new: median (range) |
|---|---|---|
| `nsyn-export bundle` | 827 (812 to 890) | 874 (781 to 968) |
| node checker export | 2202 (2046 to 2827) | 2421 (2359 to 2718) |
| `noema-syntax commit` | 9890 (9265 to 10280) | 10233 (9640 to 10718) |
| `noema-ts census` | 546 (530 to 577) | 515 (499 to 608) |
| `noema-ts js-census` | 546 (484 to 639) | 593 (499 to 655) |

Every new range overlaps the base range: the difference is within the noise of the machine. Off, each added point
is one read of the flag (Lean, C), one atomic load (Rust) or one boolean test (Node); the translation's probe in `Id`
is the identity. The outputs are unchanged: the export of `corpus/web` is byte-identical to the base exporter's, and
the census and js-census reports and the `l2.up` rows are identical to the base build's.

## The egui host (WG-6833)

`noema-app` (the egui host, `runtime/noema-host-egui`) writes the same schema from Rust (`src/telemetry.rs`):
`--telemetry=PATH` anywhere on its command line, or a run folder of the run journal (`NOEMA_RUN_DIR`, the trace is
the next `NN-noema-app.jsonl`). It records nothing otherwise; a host launched by itself does not start a run. The
spans are its startup, each recorded once: process `main`, the app's `init`, the graphics device (`gpu.*`, made on
its own thread from the start of `main`, see `src/gpu.rs` for the backend policy), the window (`window_requested`
to `window_created`), the first frame (built, then presented: `frame1_presented` is the start of the second frame,
which eframe begins after presenting the first), and the first driven input (`input_fed` to `input_presented`, with
`window --drive TRACE`). `window --close-after-input` closes the window once that input's result is on screen, so a
launcher can time launch to first interaction. The trace is written when the window closes (and, for the frame windows below, at each window).

Cost per call, `examples/telemetry_cost.rs`, 10 million calls, three runs (release build, i7-8700K):

| | off | on |
|---|---|---|
| `mark` | 0.5 ns (bare loop 0.5 to 0.9 ns) | 57 to 64 ns |
| `span` | 0.5 ns | 101 to 108 ns |
| `has` | 0.7 ns | 11 ns |

Off, a call is one relaxed load of a flag: within the noise of the bare loop.

The counting allocator (`CountingAlloc`, WG-6840) is measured by the same example, which installs it: one `Box`
allocation and free per iteration, three runs each (i7-8700K): 51 to 54 ns per iteration with the counting allocator off, against 49 to 53 ns with the system allocator alone (the same within noise), and 59 to 66 ns with it on (about 10 ns more per allocation and free).

## Profile of a run (WG-6711)

```
noema telemetry profile [--top N] [--min-calls N] TRACE|DIR...
```

It reads every trace given (a directory: its `*.jsonl` files) and prints the processes on the run's timeline (wall,
CPU, peak working set and private bytes, truncated or clean), the jobs the sandbox launcher ran (exit, limits hit,
CPU, job peak memory, wall), top spans by self and total time over all processes, the distribution of every span name
with enough calls (p50, p90, p99, max, the time per KiB or per node where the span has a size attribute, and the
slowest instances with their path or key), memory by stage (begin, end, largest delta, peak; the growth over repeated
stages, per call), each process's memory timeline, the counters, and the distinct paths reached per span name.

`scripts/ts-ingest.sh PROJECT OUT [BUDGET_MS]` is the whole TypeScript ingest of one project with every stage traced
into `OUT/telemetry/` under one run id; it ends with the profile in `OUT/profile.txt`.

## Summary

```
noema telemetry summary FILE
```

It prints, in order:

1. the record totals: `records` (begin, end and counter records), `completed spans` (begin and end matched),
   `unmatched begins` and `unmatched ends` (should be 0 for a clean run; a non-zero count means a span was
   open at exit or records were dropped), `bad lines`, the wall time covered by the records, and the number of
   threads;
2. `dropped records`: the total of the drop records;
3. top spans by total time: `calls`, `total ms` (the span's own duration including its children), `self ms`
   (the total minus the durations of its direct children, so the self column adds up to the time spent
   under the root spans), `mean ms` and `max ms`;
4. top spans by self time (the same table sorted by self time, which is usually the one to read);
5. counters, if any;
6. threads: spans and root-span time per thread id (the root-span time is the sum of the durations of the
   spans opened with no enclosing span, a good measure of busy time), and drops per thread.

Read the self-time table first: it says where the time is spent, while the total column also counts time that
is spent in callees. A large self time on a span with no children points at work done directly in that
span's code or in the process it waits for (for `sandbox.launch`, the sandboxed process itself).

## Worked example: diagnosing a slow path

All runs were on the build with this change, on the machine described above. The file names are arbitrary.

### 1. The factorial script, in memory

```
noema --telemetry=fact.jsonl rpc < examples/rpc/factorial.jsonl
noema telemetry summary fact.jsonl
```

Summary (excerpt, nine requests, 3.5 ms of recorded time):

```
records: 56, completed spans: 28, unmatched begins: 0, unmatched ends: 0, bad lines: 0
  name                                  calls     total ms      self ms     mean ms      max ms
  rpc.request                               9        3.190        0.137       0.354       1.356
  rpc.pure txn.commit                       3        2.590        2.590       0.863       1.257
  rpc.pure project                          1        0.218        0.218       0.218       0.218
  rpc.prepare                               9        0.059        0.059       0.007       0.046
```

Reading: the three `txn.commit` requests take 74 percent of the recorded time, all of it in the pure handler
(`rpc.pure txn.commit` has the whole self time, because nothing else runs inside it). The shell's own
preparation step (`rpc.prepare`) is 0.007 ms per request. In memory there is no store
work, so `rpc.persist` is only the no-op hook.

### 2. The same script with a database

```
noema --db store.db --telemetry=fact-db.jsonl rpc < examples/rpc/factorial.jsonl
```

Summary (excerpt): `store.open` 14.8 ms (creating the file and its schema); `store.persist.genesis` 8.2 ms
(the first revision of a new file, written after the open); `store.load` 0.6 ms; `rpc.persist` (which contains
`store.persist`) 9.0 ms for the one request that changed the store; the pure `txn.commit` handler 4.0 ms over
three requests. On a database, the commit's own write (SQLite, in
`BEGIN IMMEDIATE`) costs about as much as the pure work of the commit.

### 3. A heavier workload: primitives with proofs

```
noema --telemetry=prim.jsonl rpc < examples/rpc/primitive-f32.jsonl
noema telemetry summary prim.jsonl
```

Summary (excerpt; the run took about 32 s of recorded time):

```
  name                                  calls     total ms      self ms     mean ms      max ms
  rpc.request                              13       31622.017        1.021    2432.463    7189.548
  sandbox.launch                            5       27803.568    27803.568    5560.714    7028.204
  evidence.lean                             4       27540.680        0.901    6885.170    7028.422
  rpc.shell evidence.check                  2       14128.757        0.024    7064.378    7189.447
  rpc.prepare                              10       14071.445      341.015    1407.144    7108.720
  rpc.shell exec.native                     1        3413.804       90.550    3413.804    3413.804
  native.runtime                            1        1411.766     1411.766    1411.766    1411.766
  native.elaborate                          1         893.119      893.119     893.119     893.119
  native.link                               1         754.252      754.252     754.252     754.252
  exec.run                                  1         263.984        0.194     263.984     263.984
  rpc.pure txn.commit                       7           6.662        6.662       0.952       2.009
```

Findings:

- Nearly all of the time is in `sandbox.launch`: 27.8 s of 31.6 s. Every one of the four `evidence.lean`
  calls is one sandboxed `lean` process checking a proof, and each takes about 7 s. Two of them are explicit
  `evidence.check` requests; the other two come from `rpc.prepare`, which checks the primitive proofs of a
  `txn.commit` before the commit: the 14.1 s `rpc.prepare` total over ten requests is those two checks,
  about 13.4 s of it.
- The pure core is not the cost: `rpc.pure txn.commit` is about 1 ms per request.
- The native path is about 3.4 s for `exec.native` on a warm runtime: 1.4 s for the `lake build` that checks
  the runtime archives (this run's number is the no-op check, since the archives were built before), 0.9 s for
  `lean -c`, 0.75 s for `leanc`, and 0.26 s for the run itself.
- What the telemetry does not show: the seven seconds of one sandboxed `lean` run are one span. Whether they go
  to loading the Noema oleans or to elaborating the obligation needs spans inside the checker, which are not
  there. That is the next thing to instrument if the proof checks are to be sped up.

## Profiling a Noema-built program (WG-6472)

The telemetry above is for Noema's own tools.  A program Noema built (the valley's `exec.o`: nyn's executor made from Noema
definitions and C, `plugins/nyn/runtime`, `codegen/runtime`) has its own, in `codegen/runtime/noema_tel.c`, because the
runtime may not import a clock and a program's main thread must not format, allocate or write.  Off by default: no thread
is started and a span edge is one byte test.

**Switch.**  `--telemetry FILE [--telemetry-hz N]` on the program's command line (the switches are read next to
`--allow-*`).  FILE must lie under an `--allow-write` directory: it is opened by the same gate-checked opener as every file
the program writes, and a refused file prints `noema runtime: --telemetry ...: ... telemetry is off` and runs on.  `N` is
the sampling rate, 1000 by default.  Telemetry starts when the program first calls into the executor (the grants are in
place), and ends at exit.  (`Noema.Telemetry.splitSwitch` leaves the arguments after `--` alone, so the sandbox driver
passes the program its switch.)

**Starts only once the grants are in.**  The trace file is opened through the gate, so telemetry starts at the first executor entry after the prologue's `nrt_auth_done` (`nrt_grants_ready`); an entry before that retries at the next one.  (Before this, a valley build started it too early, the gate refused the file, and the run recorded nothing.)  `noema-nyn-build` logs `telemetry: built in` or `NOT built in` (the marker `NMATEL01-telemetry-built-in` in the executable), and `render.poses` with `telemetry: true` refuses an executable without the marker, and marks a run not ok (`ok: false`, with the runtime's own reason from `sandbox.err`) when the program wrote no trace.

**Threads.**

| thread | does | ring |
|---|---|---|
| program (the thread that reaches the executor) | writes span and counter events | 0, 4 MiB |
| sampler | every 1/N s: suspend the program thread, read its instruction pointer and 512 words above its stack pointer, resume; keeps nothing but the words | 1, 512 KiB |
| telemetry | drains the three rings into the file, writes a clock pair every 200 ms, flushes every 250 ms | 2 (its own spans) |

A ring is single-producer single-consumer over fixed 16-byte events; the producer stores the event, then publishes the head
with a release store.  It never waits: a full ring counts a drop (reported) and returns.  Nothing is formatted, allocated or
written on the program thread.  The drain thread writes the file; an unfinished file (the process was killed) is valid up to
its last record.

**Event (16 bytes, little endian).**  `u64 t` (TSC ticks) | `u16 name` | `u8 kind` | `u8 ring` | `u32 arg`.  Kinds: 1 begin,
2 end (`arg`: a size, a count or a kind, per span), 3 counter, 4 sample (`arg`: instruction pointer minus the image base,
`0xFFFFFFFF` outside the image; `name`: the frames that follow), 5 frame (`arg`: a return address minus the image base), 6
name definition (followed by the text in raw 16-byte records), 7 ring definition, 8/9 clock reading (TSC then QPC
nanoseconds), 10 drops, 11 end, 12 image (size, then base).  The file starts with `NMATEL01`.  The time of an event is its
TSC mapped by the clock readings, piecewise linearly.

**Spans.**  The window pump, input and window step (`win.*`, `exec.window_step`), `exec.dispatch`, one span per command
family (`exec.family.N`, `arg`: the command kind), `exec.take_results` and its delivery, `exec.submit_batch` and one per
effect operation (`exec.request.opN`), the Lean entry calls (`lean.fx_call`, `lean.fx_call_heap`, `lean.device_entry`), the
device command by kind (`dev.command.kindN`), its file requests (`dev.files`, `dev.read_file`), the glue's marshalling
(`glue.bytes_to_array`, `glue.array_to_bytes`, `glue.plan_words`), the machine (`machine.exec`, one `machine.opN` per plan
operation, `machine.queue_submit`, `machine.fence_wait`, `machine.staging_copy`, `machine.file_read`), the file executor
(`file.op`, `arg`: the kind) and the collector (`gc.collect` with `gc.mark` and `gc.sweep`).  Counters: collector live,
allocated and footprint (KiB) at each collection, the windows run, the events queued per step, the file's size, drops.  What
no span covers is named by the sampler.

**File reads.**  Every ranged read the program thread asks for (the file family's kind 24 with a range, and `read_begin`, kind 28,
which a reader thread then performs) and every read of the device blob file is recorded as events 13 (READ: length) and 14
(READX: byte offset and a file key) and, the first time a key is seen, up to 32 events of kind 15 that carry the path eight
characters at a time.  The key is an FNV-1a hash of the path computed in place; nothing is formatted or allocated on the program
thread.  The report's "file reads" section gives the number of reads, the total bytes read, the distinct bytes (the union of the
ranges per file), the re-read factor (total over distinct), a table per file, and the ranges read most often (exact offset and
length), with the bytes the repeats alone cost.

**Report.**  `noema-telreport TRACE [--exe prog.exe] [--map prog.link.map] [--chrome OUT.json] [--since S] [--until S]
[--top N] [--depth D] [--min-pct P] [--bucket S] [--chrome-min-us U]` (`lake build noematelreport`).  Symbols: the
executable's COFF table (every function, statics included) and the link map's global symbols
(`<name>.link.map`, written by the build).  It prints, for the program thread:

* the accounting: wall, time inside spans, time outside every span, and `named`, the share of the wall that is a span or a
  symbolised sample (the criterion of WG-6472: at least 95%);
* the top-down tree of spans by call path (total, share, self, count) and, under it, the outside-span time by the function
  the sampler found (a sample in system or driver code is named by its caller in the image: `(system code) via f`);
* the bottom-up table: span names by self time, with count, mean and longest;
* samples by function (self and inclusive; inclusive uses the return addresses found above the stack pointer, a heuristic
  that can be fooled by stale words), and by innermost span;
* a timeline in buckets (`--bucket`), the counters, and the telemetry's own cost: the longest the sampler can have held the
  program thread suspended, and the drops.

`--chrome` writes Chrome trace-event JSON (spans, counters, one 'X' event per sample on the sampler's track): open it in
`ui.perfetto.dev` or `chrome://tracing`.  Spans shorter than `--chrome-min-us` (20) are left out of the JSON.

**Harness.**  `render.poses` with `telemetry: true` (and `telemetryHz`) passes the switch (the supervisor's `-Telemetry`,
or the one-shot's arguments) and stores `serve/telemetry.ntel`, `telemetry-report.txt` and `telemetry.chrome.json` in the run
directory; the sealed record gets a `telemetry` field with their paths and the trace's hash.

**The replay.**  `scripts/devtel.sh [RUNS [HZ]]` runs the device replay (no GPU) with and without the switch, under the sandbox
driver with an 8 GiB cap, and prints the overhead; the last trace stays in `out/devcalls/tel.ntel`.

**PE policy.**  The telemetry is in the unit `nyn_effects`, the executor role.  `Noema.Pe.telemetryExtra` is every OS
function it adds to `nynExecutorAllow`: `GetCurrentThread`, `GetCurrentThreadId`, `DuplicateHandle`, `SuspendThread`,
`ResumeThread`, `GetThreadContext`, `CreateWaitableTimerExW`, `SetWaitableTimer`.  Thread creation, events, the clock and the
file open were already allowed.

## Limitations

- The pure core (`Noema.*`) has no I/O, so it is timed from the shell: one span per method, not per internal
  phase. Incremental type checking inside `txn.*` is part of `rpc.pure <method>`; it cannot be separated.
- Spans nest per thread only. A span opened on one thread and closed on another is not supported; the shell
  does not do that.
- `exec.native` runs a generated program in the sandbox and does not pass the switch. To record a generated
  program, run its `prog.exe` directly with `--telemetry=PATH`. (The TypeScript ingest does not use `exec.native`:
  its driver passes the switch to every program it launches.)
- The pure core's phases inside `rpc.pure txn.commit` (checking, canonical encoding, hashing of the request's objects)
  are one span; Lean's runtime does not expose allocator statistics, so memory is attributed by stage, not by
  allocation site.
- The drain thread's rate is the limit described under overhead. Dropped records are counted, not
  reconstructed.
- Span ids are 53-bit safe; a process with more than 255 threads that record spans shares the dead ring
  (counted as drops, `tid` 0).
- Windows only. The file format is the same wherever it is written.

## Host frame telemetry (WG-6834)

The same trace (one writer, `runtime/noema-host-egui/src/telemetry.rs`) carries the host's long-session measurements,
next to the startup spans above. They are written when telemetry is on (`--telemetry=PATH`, a run folder of the run
journal, or `NOEMA_TELEMETRY=PATH`, which is the same switch as `--telemetry=PATH`) and the host runs frames: the
`window` loop and the headless `record` and `replay` loops. Every N frames (`NOEMA_TELEMETRY_WINDOW`, default 120)
and once more for the last partial window, one span `frames` is recorded, from the window's first frame to its last,
with numeric attributes (`"v"`):

| attribute | meaning |
|---|---|
| `frame`, `frames` | frames run so far; frames in this window |
| `ms.PHASE.p50`, `.p95`, `.p99`, `.max`, `.mean` | milliseconds per frame; `PHASE` is `total` (the host's work in a frame), `interval` (start of the previous frame to the start of this one: what the user sees, presentation included), `advance` (due timers and platform answers), `view` (the program's view and its conversion), `validate`, `draw` (egui layout and painting), `dispatch` (the program's steps for this frame's input), `step` (all program steps of the frame) |
| `per_frame.steps`, `.views`, `.nodes`, `.canvas_px`, `.allocs` | window means: steps run, calls of the program's `view` (a frame served from the host's view cache, because no step ran and the size is unchanged, is not one: an idle frame has 0), nodes in the frame, canvas pixels it carries, heap allocations |
| `phase` | the label a run's loop gave the window (`Frames::cut`): a scripted live resize (`noema-app window --resize-drag`, `docs/design/input-injection.md` section 6.1) labels 1 idle at the first size, 2 the drag, 3 idle at the last size; 0 otherwise |
| `ms.cpu.*`, `ms.paint.*` | eframe's CPU time of the previous frame (egui pass, tessellation, paint, surface reconfigure, submit), and that minus `total` (what the host does after `ui` returns) |
| `ms.upload_texels.*`, `per_frame.uploads`, `.screen_w`, `.screen_h` | canvas texels uploaded per frame, canvas texture uploads per frame, and the mean screen size in points |
| `size.NAME` | the size at the window's end of every structure the host keeps that grows with use (`Host::sizes`, `Layout::sizes`, egui textures and memory entries, the headless session's trace), and `size.heap_live_bytes` and `size.heap_allocs_total` |

Unlike the startup spans these are recorded every time, and the trace file is appended to at each window (the
startup spans are written with the first), so a run that is killed keeps the windows so far. Nothing in them names an
application. Off, the host pays one flag test per frame loop step and the allocator one relaxed load of the flag per
allocation; measured below. The heap figures come from `telemetry::CountingAlloc`, which `noema-app` installs as its
global allocator: it counts only while telemetry is on, from `init`, so the live figure is relative to the start of
the process's telemetry.
