# Telemetry

Spans and counters for diagnosing where Noema spends time (WG-6265). Telemetry is off by default.
It is switched on per run by `--telemetry[=PATH]`, and it records to a JSON Lines file.

Code: `ffi/noema_telemetry.c` (the recording runtime), `NoemaShell/Telemetry.lean` (the Lean API,
the switch and the summary), and the call sites in `NoemaShell/` and `Noema/Backend/LeanGen.lean`.

## Switch

```
noema --telemetry rpc < requests.jsonl                 # writes noema-telemetry.jsonl in the working directory
noema --telemetry=trace/run1.jsonl rpc < requests.jsonl
noema --db store.db --telemetry=t.jsonl call txn.commit '{...}'
```

- `--telemetry` anywhere on the command line turns recording on; `--telemetry=PATH` also sets the file.
  The last one wins. An empty path is an error.
- The switch is stripped before the rest of the arguments are parsed, so it works with every subcommand.
- Every Noema executable takes it: `noema` (all subcommands), `noema-audit`, `noema-ingest`,
  `noema-sandbox-demo`, `noema-evidence-test`, `noema-nmir-test`, `noema-tests` and the other
  `noema-*-test` executables, `noema-cemit-probe`, and the programs Noema generates.
- A generated program (`out/native/<hash>/prog.exe`, from `compile.native` or `exec.native`) takes the same
  switch when run directly. `exec.native` does not forward the switch to the program it runs in the sandbox.
- Without the switch nothing is recorded and no file is written.
- If the file cannot be created, the executable exits with status 2 and a message on stderr.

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
- Telemetry is Windows only. On other platforms the C side compiles to a no-op.

## Schema (version 1)

One JSON object per line. The first line is the header:

```
{"schema":"noema-telemetry","version":1,"unit":"ns","clock":"QueryPerformanceCounter","pid":14940}
```

Records, all times `t` in nanoseconds since the start of recording (monotonic clock):

| record | fields | meaning |
|---|---|---|
| span begin | `{"k":"b","id":ID,"p":PARENT,"n":NAME,"t":T,"tid":TID}` | a span opened on thread `tid`; `p` is the id of the enclosing span on the same thread, `0` at top level |
| span end | `{"k":"e","id":ID,"t":T,"tid":TID}` | the span `id` closed |
| counter | `{"k":"c","n":NAME,"v":VALUE,"t":T,"tid":TID}` | a counter event adding `v` to `NAME` |
| drop | `{"k":"drop","tid":TID,"n":COUNT}` | `COUNT` records of thread `TID` were dropped (`tid` 0: threads that found no ring slot) |

- `id` is `(ring number << 40) | sequence`, unique across threads, below 2^53.
- `tid` is the operating system thread id.
- `NAME` is a JSON string; the names used are listed below.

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

The counter API `Telemetry.count` exists but no call site uses it yet.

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

## Limitations

- The pure core (`Noema.*`) has no I/O, so it is timed from the shell: one span per method, not per internal
  phase. Incremental type checking inside `txn.*` is part of `rpc.pure <method>`; it cannot be separated.
- Spans nest per thread only. A span opened on one thread and closed on another is not supported; the shell
  does not do that.
- `exec.native` runs a generated program in the sandbox and does not pass the switch. To record a generated
  program, run its `prog.exe` directly with `--telemetry=PATH`.
- The drain thread's rate is the limit described under overhead. Dropped records are counted, not
  reconstructed.
- Span ids are 53-bit safe; a process with more than 255 threads that record spans shares the dead ring
  (counted as drops, `tid` 0).
- Windows only. The file format is the same wherever it is written.
