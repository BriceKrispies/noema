# Profile: Noema ingesting Angular, every stage traced (WG-6711)

What this is: one traced run of the whole TypeScript ingest (`scripts/ts-ingest.sh`) over the Angular framework's
`packages/` project, with a five-minute wall budget (the owner's limit for this task), every process under the sandbox
launcher with an 8 GB memory cap. The raw traces are in `out/wg6711-angular/telemetry/` (14 files, one run id
`ts-ingest-20261211T165759-14240`), the merged profile in `out/wg6711-angular/profile.txt`
(`noema telemetry profile out/wg6711-angular/telemetry`), and the stage outcomes in `out/wg6711-angular/stages.tsv`.

Machine: Intel i7-8700K (6 cores, 12 threads), 16 GB, Windows 10; one heavy process at a time.

There are three samples:

* The first (below, from "Input" on) ran without Angular's dependencies. It stopped at the export and at a
  store-commit rejection.
* The second ran after the dependencies were installed and after WG-6712 (region objects) and WG-6713 (tree grants)
  were fixed, with a 2-minute limit.
* The third is the second again, with the compiler Angular declares (WG-6726).
* The fourth checks each program Angular's workspace declares and refuses only the rejected files (WG-6725).
* The fifth follows WG-6733 (every `tsconfig*.json` of a package), WG-6732 and WG-6731.
* The sixth follows WG-6733 again (the project directory's configurations, tie groups), and WG-6734.

## Second sample: dependencies installed, WG-6712 and WG-6713 fixed, 2 minutes

Run `ts-ingest-20261211T185406-375`; traces `out/wg6711-angular-4/telemetry/`, profile `out/wg6711-angular-4/profile.txt`.
The driver and every process it started ran in one job object (`scripts/capped.ps1`) with a 120 s wall limit and a
4.5 GB memory cap for the whole tree (the owner's limits; another heavy job could run beside it); the stages had a
115 s budget. The job was stopped at 120 s, inside the store commit; every trace survived the stop (the profile marks
the three processes that were stopped as truncated).

**Dependencies.** Installed from Angular's own lockfile with the package manager it pins (pnpm 12.21.0,
`--frozen-lockfile --ignore-scripts`, public registry, store inside `ext/angular`): 2,092 packages, no integrity
failure, 1.8 GB in `node_modules`. Windows Defender scan of `node_modules` and of the pnpm binary: no threats
(`out/wg6711-install/`). Nothing from `node_modules` is executed: the export still runs Noema's pinned TypeScript
5.0.2, which only reads the dependencies' declaration files.

| stage | result | wall (job) | CPU | job peak memory | reached |
|---|---|---|---|---|---|
| files, kinds | ok | 12.4 s (15 kind-table launches: WG-6724) | | | |
| bundle | ok | 11.9 s | 10.0 s | 197 MiB | 6,733 of 6,733 claimed files |
| export | **refused**: `checker reports 1286 error(s)` (WG-6725, needs a decision) | 32.0 s | 43.4 s | 1.9 GiB | 3,761 files checked (the program grew with the dependencies' declarations); no export |
| commit | stopped at the 120 s limit, no rejection | 58.5 s (stopped) | 50.0 s | 2.1 GiB private at the stop | 4,870 of 7,127 files (68%), 28.0 of 46.4 MB (60%) |
| census, js-census, l2 | not reached (and no export to read) | | | | |

**WG-6713, measured.** The bundle's launcher spent 4 ms granting and 22 ms cleaning up (about 1.2 s each per launch in the
first sample; once `node_modules` existed, a bundle launch with per-launch grants took 102.7 s of wall for 12.2 s of
CPU, grant, revoke and the slow first reads below together); `sandbox.grant.tree` records `tree_reused`. The
one-time tree grant of `ext/angular` took 42.9 s (`out/wg6711-treegrant/`), done before the sample. The first launch
that read the tree after that grant read every file at about 10 ms (`nsyn.read` 69 s over 6,733 files, run
`out/wg6711-angular-3`); the next launch read them at 0.07 ms (11.6 s for the whole bundle). The slow first read
follows the ACL change of every file; its cause (most likely the virus scanner re-scanning files whose security
descriptor changed) is not proven by these traces.

**WG-6712, measured.** The commit went past file 640, where the first sample was rejected, to 4,870 files with no
rejection.

**Why the export still refuses.** With the dependencies the checker reports 1,286 errors instead of 70,764. The
largest groups: TS2339 186, TS2349 127, TS7031 112, TS2345 105, TS7006 102, TS2769 100, TS2304 84, TS2322 81, TS7018
73, TS2307 56 (modules not found: `vscode-languageserver` 14 and `vscode-jsonrpc/node` 9, which the workspace installs
only for its language-service packages since hoisting is off, and Bazel-generated `../../locales/*` files). Angular
builds with TypeScript 6.0.3 per package through Bazel; Noema checks the whole of `packages/` as one program with its
pinned 5.0.2. Options, for the owner (WG-6725): (a) pin and drive the project's own TypeScript version; (b) export a
program with errors, refusing by name each file the checker rejects (the export already carries diagnostics);
(c) ingest per package with Angular's per-package tsconfig files. Recommendation: (b), since it keeps every refusal
named and lets the translation, census and l2 stages run on everything that checks.

**Where the time went (2-minute sample).**

| span | calls | self | notes |
|---|---|---|---|
| `ts.check.file` | 3,761 | 21.4 s | p50 1.3 ms, p90 13.5 ms, max 380 ms per file |
| `syntax.classify` | 4,870 | 14.7 s | 29% of the commit's 50 s CPU; max 766 ms (WG-6714) |
| `rpc.pure txn.commit` | 216 | 12.5 s | p50 42 ms, max 398 ms per batch (WG-6714, WG-6717) |
| `nsyn.parse` | 6,733 | 9.4 s | one thread (WG-6716) |
| `store.persist.tx` (own) | 217 | 6.6 s | SQLite work outside the object and edit rows, up to 449 ms per batch (WG-6723) |
| `syntax.regions` | 4,032 | 5.9 s | the third decode of each tree (WG-6714) |
| `ts.program` | 1 | 5.5 s | |
| `store.persist.delta` | 217 | 4.2 s | rows and hashes again (WG-6714) |
| `syntax.batch.reused`, `.encode` | 216 | 3.8 s, 3.2 s | (WG-6714) |
| `store.persist.objects` | 217 | 1.9 s | |

Commit throughput: 83 files/s, 0.48 MB/s of source. Per batch of 50 objects: p50 94 ms, p90 332 ms, max 1,168 ms.

**Memory (2-minute sample).** Node reached 1.8 GiB working set (job peak 1.9 GiB) by the end of the check, rising
steadily from 924 MiB after `createProgram`. The commit's private bytes grew from 134 MiB after its first batch to
2.1 GiB at the stop, +9.5 MiB per batch of 50 objects, never freed (the whole store is held, WG-6715).

**Estimates for all of `packages/`** (labelled estimates, linear in source bytes from the 60% the commit reached):
the layer-1 commit would take about 95 s and end near 3.5 GiB private; any later reader of the store would load it
whole (WG-6715). With the 1.9 GiB of the export beside it, a whole ingest in one job would come close to the 4.5 GB
limit of this sample, under the 8 GB cap. The translation, census and l2 stages remain unmeasured on Angular until
WG-6725 is decided.

## Tenth sample: whole output (WG-6742), recorded lookups in the fixpoint (WG-6741)

Run of `out/wg6711-angular-12`, same limits (one job, 120 s, 4.5 GB). **A build was running when it started**: two
`lake` processes from other work, though CPU load was only 5%.

**Reached.**

| program | configuration | files | time | result |
|---|---|---|---|---|
| | bundle | 6,733 read | 11.8 s | `nsyn.read` fast this time (no first-read scan) |
| 0 | zone.js/test/typings | 1 | 2.1 s | exported; ranks 1 to 6 skipped |
| 7 | benchpress/tsconfig.json | 43 | 5.4 s | 29 exported, 14 passed on (TS2304, TS2593, TS7006) |
| 8 | tsconfig-legacy-saucelabs.json | 14 | 34.7 s, 2.3 GB peak | 14 exported; its own TS5101/TS5107 kept; ranks 9 to 11 skipped |
| 12 | service-worker/tsconfig.json | 54 | 8.5 s | 54 exported; census 3.2 s, js-census 3.1 s; ranks 13 to 16 skipped |
| 17 | language-service/tsconfig.json | 90 | 13.4 s, 1.2 GB peak | 90 exported; census cut at the outer limit (7 s left) |

Totals: **188 files exported, none refused**.

**Translation coverage by construct (js-census)**, for the record only: coverage work is a TypeScript round.

| construct | benchpress (29) | benchpress specs (14) | service-worker (54) |
|---|---|---|---|
| functions | 8 of 13 | 9 of 26 | 27 of 80 |
| classes | 18 of 28 | 0 of 15 | 19 of 56 |
| members | 69 of 162 | 0 of 40 | 49 of 307 |
| closures | 58 of 82 | 186 of 317 | 75 of 646 |
| module initialisers | 5 of 7 | 9 of 14 | 1 of 28 |
| nodes translated / refused | 1,152 / 3,386 | 2,650 / 3,291 | 1,775 / 24,032 |

The largest refusals:
- benchpress specs: `call-expression` (1,975 nodes), `class-extends` (489), `module-mutation` (463);
- service-worker: `call-expression` (8,721), `dangling-definition` (7,775), `collection-iterator` (901),
  `closure-async` (859).

**WG-6742: output is never cut short.**
- The launcher now keeps up to 256 MiB of a child's stdout and stderr.
- A child that writes more, or whose output is not drained after its job ends, is refused by name:
  `sandbox.output-limit`, `LAUNCH-ERROR`, exit 3. It is never an `EXIT 0` with part of the output.
- Collecting output was quadratic: the buffer was reallocated on every 8 KiB read. 20 MiB took 14.9 s and now takes
  0.13 s.
- The compiler-cli census now comes back whole through the sandbox: 51.6 MB, all 296,066 refused lines.
- `scripts/sandbox-demo.sh` checks both cases: 20 MiB kept whole, 300 MiB refused with no output.

**WG-6741: recorded lookups, on compiler-cli (12,221 constructs), before and after:**

| | before | after |
|---|---|---|
| partial rounds (constructs) | 7,615 / 4,622 / 1,532 / 304 / 231 | 6,336 / 2,929 / 546 / 192 / 8 |
| partial rounds (time) | 38.0 s | 27.6 s |
| fixpoint | 93.5 s | 87.0 s |
| round 1 (all constructs) | 18.3 s | 18.4 s |
| check round | 18.3 s, passes | 19.9 s, passes |

The translation records each callee entry it reads, in a state layer under the refusal, so a refused translation still
says what it read. Lookups made by pure analyses, which do not record, are listed statically:
- its own nodes (the host reach of its closures and arguments);
- the declarations its identifiers name;
- the class, constructor and members of a class among them.

The first version left out the own nodes. The check round caught it on service-worker: the miss span named two methods
of a mock class that call a handler through the host-reach invoker.

The census output is byte-identical, all 51.6 MB of compiler-cli and the five comparison exports.

The remaining fixpoint is translation work, not repeated work:
- round 1 translates everything (18.4 s);
- round 2 must redo the 6,336 constructs whose callees' outcomes the first round settled;
- the kept check round costs 20 s.

On language-service, three constructs change every round until the round limit. This happened the same way before the
change: the full rounds never converge there either. That is an observation for a later task.

## Ninth sample: verdicts and the census report (WG-6741)

Run of `out/wg6711-angular-11`, same limits (one job, 120 s, 4.5 GB). **A heavy build was running when it started**:
a `lake` build (two `lake` processes and a `lean` process, from other work), with CPU load at 33%.

**Reached.**

| stage | result |
|---|---|
| bundle | 42.0 s wall: `nsyn.read` at 4.5 ms a file, the first-read scan again (see the seventh sample) |
| program 0, zone.js/test/typings | 1 file exported, 2.5 s; ranks 1 to 6 skipped |
| program 7, benchpress | 29 files exported, 14 specs passed on, 8.0 s |
| program 8, the specs under legacy-saucelabs | cut at the outer limit after 40 s (it needed 37 s in the eighth sample) |

30 files were exported and none refused. The slow bundle took the time the specs' program needed. Coverage of the
stages that finished is the same as in the eighth sample.

**WG-6741, on the compiler-cli export (733,593 nodes), before and after:**

| | before | after |
|---|---|---|
| `ts.verdicts` | 39 s | 0.63 s |
| `ts.census.report` | cut at the limit after 26 s | 0.64 s |
| census | does not finish | finishes, 121 s wall |
| service-worker census CPU | 4.6 s | 2.7 s |
| language-service census CPU | 18.9 s | 7.9 s |

A probe run split the verdicts by phase:
- resolving the 13,781 module-level aliases took 0.37 s;
- judging them took 21.6 s, because `declaresType` scanned all 733,593 nodes for each name that does not resolve to a
  value;
- the module verdicts took 31 s, because each alias was judged again from the declaration and from the named list
  that contain it.

The declared type names are now collected once, and each alias is judged once. The report filtered every node once
per kind and appended each of its 296,066 refused lines to the end of a list; it now makes one pass.

Census, js-census and `up.tsv` are byte-identical before and after on corpus/web, the host-boundary fixture, and
Angular's benchpress, service-worker and language-service exports.

**The finished compiler-cli census lost output.** The sandbox launcher keeps at most 16 MiB of a child's output and
drops the rest without saying so (`OUT_CAP` in `ffi/noema_sandbox.c`). The census printed 296,066 refused lines; the
captured output stops mid-line at 97,838 of them, under an `EXIT 0` line. That is WG-6742.

**What is left of the compiler-cli census: the fixpoint, 109 s.**

| phase | time | constructs |
|---|---|---|
| round 1 (full) | 18.3 s | 12,221 |
| rounds 2 to 6 (partial) | 38 s | 7,615 / 4,622 / 1,532 / 304 / 231 |
| check round (full) | 18.3 s | 12,221 |

This is translation work, not a scan: about 1.6 ms a construct on average, with the 40 slowest taking 26% (up to
0.56 s each).

Ways to reduce it, not yet taken:
- track what each construct actually looked up during its translation, and re-translate only constructs whose
  lookups changed (the static dependency index over-approximates: round 2 redoes 7,615 constructs);
- profile inside the slowest constructs' translation;
- drop or thin the check round, which guarantees the result equals the full rounds' result. That is a decision for
  the owner, since it trades that guarantee for 18 s.

## Eighth sample: per-pass settle check (WG-6740), program-level errors kept (e7ed9a7)

Run of `out/wg6711-angular-10`, same limits (one job, 120 s, 4.5 GB). **A heavy build was running when it started**:
a `cargo` and a `rustc` process belonging to other work, with CPU load at 39%.

**Programs.**

| program | configuration | files | time | result |
|---|---|---|---|---|
| 0 | zone.js/test/typings | 1 | 2.2 s | exported; ranks 1 to 6 skipped |
| 7 | benchpress/tsconfig.json | 43 | 5.3 s | 29 exported, 14 specs passed on (TS2304, TS2593, TS7006) |
| 8 | tsconfig-legacy-saucelabs.json | 14 | 36.9 s, 2.4 GB peak | the 14 specs exported |
| 9 to 11 | umbrella configurations | | | **skipped**: nothing was passed on |
| 12 | service-worker/tsconfig.json | 54 | 8.8 s, 0.77 GB peak | 54 exported; census cut at the outer limit (7 s left) |

Program 8's own errors (TS5101 and TS5107, no file) stayed in `export-8.tsx1.refused.tsv`, and the chain stopped
there. That is the change in `e7ed9a7`: in the seventh sample, program 9 ran 23 s with no file to check.

Totals: **98 files exported, none refused**.

**Translation coverage by construct (js-census)**, for the record only: coverage work is a TypeScript round.

| construct | zone.js/test/typings | benchpress (29) | benchpress specs (14) |
|---|---|---|---|
| functions | 0 of 0 | 8 of 13 | 9 of 26 |
| classes | 0 of 0 | 18 of 28 | 0 of 15 |
| members | 0 of 0 | 69 of 162 | 0 of 40 |
| closures | 2 of 2 | 58 of 82 | 186 of 317 |
| module initialisers | 2 of 9 | 5 of 7 | 9 of 14 |
| nodes translated / refused | 15 / 39 | 1,152 / 3,386 | 2,650 / 3,291 |

The specs' largest refusals are `call-expression` (1,975 nodes), `class-extends` (489) and `module-mutation` (463).

**WG-6740, the settle check, measured before and after:**

| | before | after |
|---|---|---|
| settle on compiler-cli (12,221 rows) | about 1.6 s a row; cut after 30 rows | 4.8 s for all rows, second pass 10 ms |
| service-worker census CPU | 10.2 s | 4.6 s |
| language-service census CPU | 81.6 s | 18.9 s |

The trace split each row's check in two. All the time was in `missingDefsOf`, about 4 s for a row that reaches the
heap invokers; the type check was about 0 ms. `missingDefsOf` walked the row's whole transitive closure again for every
row, tracking what it had seen in a List. Rows reaching the invokers, which name every callable, walked most of the
program.

`danglingDefs` now walks every definition reachable from a pass's rows once, then propagates the missing ones back
along the reversed references.

Census, js-census and `up.tsv` are byte-identical before and after on corpus/web, the host-boundary fixture, and
Angular's benchpress, service-worker and language-service exports.

On compiler-cli the census still does not finish within the limit. The fixpoint takes about 113 s. After the settle,
`ts.verdicts` takes 39 s and `ts.census.report` more than 26 s: WG-6741.

**The read cost again.** This sample's bundle took 32.8 s of wall, in `nsyn.read` at 3.3 ms a file. The same tree was
read at 0.1 ms a file about 25 minutes earlier, and Defender's log shows no update in between (the last was at
18:35). A signature update is therefore not the only thing that makes Defender rescan. Its scan cache may age, or the
concurrent build may be loading Defender so each scan waits; that was not measured. The measurement in the seventh
sample stands: the slow read is Defender's on-access scan (first read 9.6 ms with Defender busy, second read 0.13 ms,
with or without the sandbox), not the reading code.

## Seventh sample: fall-back across configurations (WG-6733), incremental fixpoint (WG-6735), the slow first read

Run of `out/wg6711-angular-9`, same limits (one job, 120 s, 4.5 GB). **A heavy build was running when it started**: a
`cargo` and a `rustc` process belonging to other work, with CPU load at 30%.

**Programs (WG-6733, fall-back).** Each file is tried against every configuration that includes it, from the most
specific level outwards. A file is refused only when every level rejects it, with each configuration's errors. The
plan has 59 programs: 22 chains of up to 7 ranks.

| program | configuration | files | result |
|---|---|---|---|
| 0 | zone.js/test/typings | 1 | exported; ranks 1 to 6 skipped (nothing passed on) |
| 7 | benchpress/tsconfig.json | 43 | 29 exported, 14 passed on (TS2593, the specs) |
| 8 | tsconfig-legacy-saucelabs.json | 14 | **the 14 specs exported**; 1 program-level error (TS5101) |
| 9 | tsconfig.json | | cut at the outer limit (23 s) |

Program 9 had no file to check: legacy-saucelabs's own deprecated-option error (TS5101, no file) had been passed on
as if it were a file. Fixed in `e7ed9a7`: such errors stay in that configuration's refusals, and a later
configuration runs only when a file was passed on.

Totals: **44 files exported, none refused**. The benchpress specs, refused in every earlier sample, are now exported.

**Translation coverage by construct (js-census):**

| construct | zone.js/test/typings | benchpress (29) | benchpress specs (14) |
|---|---|---|---|
| functions | 0 of 0 | 8 of 13 | 9 of 26 |
| classes | 0 of 0 | 18 of 28 | 0 of 15 |
| members | 0 of 0 | 69 of 162 | 0 of 40 |
| closures | 2 of 2 | 58 of 82 | 186 of 317 |
| module initialisers | 2 of 9 | 5 of 7 | 9 of 14 |
| nodes translated / refused | 15 / 39 | 1,152 / 3,386 | 2,650 / 3,291 |

The specs' largest refusals are `call-expression` (1,975 nodes), `class-extends` (489) and `module-mutation` (463).

**Time and memory.**
- Bundle: 14.5 s wall, 13.2 s CPU, 205 MB.
- Exports: 3.0 s, 8.3 s and 41.9 s. The last is the specs' program: 2.6 GB peak, with 43.6 s in `ts.check.file` over
  the whole run.
- Each census and js-census took under 3 s.
- The profile is in `out/wg6711-angular-9/profile.txt`.

**WG-6735, the translation fixpoint, compiler-cli export (12,221 constructs), before and after:**

| | before | after |
|---|---|---|
| host boundary | 2.9 s every round | 3.1 s once |
| rounds | 7 full rounds of about 19.5 s | 1 full; partial 7,615 / 4,622 / 1,532 / 304 / 231; 1 full check |
| fixpoint total | about 137 s | about 95 s |

A partial round re-translates only the constructs that can look up something that changed. The dependency index
(`js.fixpoint.deps`, 1.2 s) maps a construct to:
- its own nodes;
- the declarations its identifiers name;
- the constructors and members of those classes, of its enclosing class and of their ancestors;
- class members under a name it uses.

Readers of module cells are redone when a piece of module evaluation changes. Everything is redone when a function
escapes to unknown callers.

A final full round must reproduce the fixpoint, and its result is the one used. If it does not reproduce it, the
rounds rerun in full as before. That has not happened on any input measured.

On language-service, the census took 82 s of CPU instead of 139 s. Census, js-census and `up.tsv` are byte-identical
before and after on corpus/web, the host-boundary fixture, and Angular's benchpress, service-worker and
language-service exports.

compiler-cli still does not finish in the limit, now because of `js.settle.row`: about 1.6 s a row. This is WG-6740.

**The slow first read is Defender's on-access scan, not ours.** The bundle reads with a plain `fs::read`. Measured on
the same 6,733 files (`out/wg6736-read/`):

| run | where | `nsyn.read` median | total read | Defender (MsMpEng) CPU during the run |
|---|---|---|---|---|
| fresh copy, 1st read | no sandbox | 9.6 ms | 72.3 s | +170 s |
| same copy, 2nd read | no sandbox | 0.13 ms | 1.0 s | +13 s |
| same copy | sandbox | 0.15 ms | 1.6 s | +37 s |
| same copy, again | sandbox | 0.17 ms | 1.5 s | +35 s |
| ext/angular, 1st read today | sandbox | 9.3 ms | 61.3 s | (not captured) |
| ext/angular, then | direct / sandbox / direct | 0.11 / 0.08 / 0.14 ms | 0.6 to 1.0 s | |

- A file's first read after it is written, or after Defender's cache is invalidated, costs about 9 ms. The cost is
  the same with and without the sandbox, and Defender burns the CPU while it happens.
- Later reads cost about 0.1 ms in both modes.
- The sandbox adds about 0.03 ms a read.
- Defender's log shows signature and configuration updates through the day (events 2000 and 5007, the last at
  18:35), which can invalidate its cache; the eighth sample shows a rescan without an update as well. That is why the
  samples' bundle times wander: 12 s, 66 s, 31.6 s, 14.5 s, 32.8 s.
- The tree-grant oddity seen earlier (about 10 ms a file once, after an ACL change) is the same effect, since a
  changed file is rescanned.
- Defender's settings were not changed. There is nothing in the reading code to fix.

## Sixth sample: tie groups (WG-6733) and indexed translation lookups (WG-6734)

Run of `out/wg6711-angular-8`, same limits (one job, 120 s, 4.5 GB). **No heavy build was running when it started**:
CPU load was 2%, with no rustc, cargo, lake or lean process.

**Programs (WG-6733, options i and ii).** The project directory's own `tsconfig*.json` files are candidates now.
Configurations that tie on depth and file count form a group, tried in name order. The plan has 15 programs:

* 5 single programs: zone.js/test/typings 1 file, benchpress 43, service-worker 54, language-service 90, router 120;
* 5 tie groups of two:
  * zone.js `tsconfig-test` / `tsconfig` (220 files);
  * core `tsconfig-build` / `tsconfig-test` (1,094);
  * compiler-cli `tsconfig-test` / `tsconfig` (1,934);
  * `packages/tsconfig-legacy-saucelabs` / `tsconfig` (1,012);
  * `packages/tsconfig-build` / `tsconfig-test` (156).

The benchpress specs are still refused (14, TS2593). `benchpress/tsconfig.json` is deeper than the umbrella
`packages/tsconfig-test.json`, so it is the specs' only most specific configuration and the umbrella one is never
tried. Making them reach it would need a fall-back past the most specific tier, which the rule does not have.

**Reached.**

| stage | program 0 | 1 benchpress | 2 service-worker | 3 language-service |
|---|---|---|---|---|
| export | 1 file, 2.0 s | 29 files (14 refused), 7.2 s | 54 files, 8.0 s | 90 files, 13.3 s, 1.0 GiB peak |
| census | 0.5 s | 0.9 s | 10.4 s | cut at the outer limit |
| js-census | 0.5 s | 0.9 s | 9.1 s | |

Totals: **174 files exported, 14 refused** (TS2593), none waiting in a retry list. The bundle took 31.6 s of wall for
11.4 s of CPU, in `nsyn.read` at 3.2 ms per file, with the machine idle. Reading the tree is slow on its first pass
even without contention. The bundle code did not change, so this stays an observation; the profile is in
`out/wg6711-angular-8/profile.txt`.

**Translation coverage by construct (js-census):**

| construct | zone.js/test/typings | benchpress | service-worker |
|---|---|---|---|
| functions | 0 of 0 | 8 of 13 | 27 of 80 |
| classes | 0 of 0 | 18 of 28 | 19 of 56 |
| members | 0 of 0 | 69 of 162 | 49 of 307 |
| closures | 2 of 2 | 58 of 82 | 75 of 646 |
| module initialisers | 2 of 9 | 5 of 7 | 1 of 28 |
| nodes translated / refused | 15 / 39 | 1,152 / 3,386 | 1,775 / 24,032 |

The largest service-worker refusals are `call-expression` (8,721 nodes), `dangling-definition` (7,775),
`collection-iterator` (901), `closure-async` (859) and `destructure-of-nullish` (610).

**WG-6734, on the compiler-cli export, census, 110 s limit, before and after:**

| | before | after |
|---|---|---|
| constructs translated in the limit | 198 | 12,221 |
| `js.translate.construct` median | 72 ms | 0.17 ms |
| `js.run.consts` | 1.2 s | 0.06 s |
| `ts.source` per file | 8.9 ms | 0.12 ms |

The root was `memberNonNullish`: it scanned all 55,564 types of the program, converting each one's text, for each
union member checked. The tree now keeps those type texts as a set. The class table is indexed once it is final; it
was scanned per lookup.

The `ts.source` figure did not come from code: the reading code is unchanged, and the before run had another agent's
build loading the machine.

The census still does not finish on compiler-cli. Each fixpoint round re-translates every construct (16 s a round),
and the host boundary is rebuilt every round (2.9 s): WG-6735. In this sample, `js.settle.row` (the type check of each
translated row) was 10.6 s for 2,840 rows, 3.7 ms a row, and is the largest translation cost on service-worker.

## Fifth sample: every tsconfig of a package, WG-6732 and WG-6731 fixed

Run of `out/wg6711-angular-7`, same limits as before (one job, 120 s, 4.5 GB).

**Programs (WG-6733).** Every `tsconfig*.json` of a workspace package is now a candidate. The plan has 9 programs:

| # | program | files |
|---|---|---|
| 0 | zone.js/test/typings | 1 |
| 1 | benchpress | 43 |
| 2 | service-worker | 54 |
| 3 | language-service | 90 |
| 4 | router | 120 |
| 5 | zone.js/tsconfig-test | 220 |
| 6 | core/tsconfig-build | 1,094 |
| 7 | compiler-cli/tsconfig-test | 1,934 |
| 8 | the umbrella tsconfig | the rest |

Two limits of the rule, both left to the owner:

* Angular's build and test configs of one package include the same files. Neither is more specific, so the tie goes
  by name: `tsconfig-build` for core, `tsconfig-test` for compiler-cli and zone.js.
* The benchpress specs are built with the umbrella `packages/tsconfig-test.json`, which is not in a package
  directory. So they are still refused for missing jasmine types.

**Reached.** Programs 0 to 2 were exported, and census and translation finished for 0 and 1. The census of program 2
(service-worker) was cut at the outer limit.

The bundle took 66.6 s of wall for 13 s of CPU, against 12.3 s in the fourth sample. `nsyn.read` took 54.4 s, 8.1 ms
per file, while another agent's Rust build was loading the machine (CPU 53%). That slowdown comes from the
environment, not this code: the bundle code did not change. The compiler-cli census was therefore measured on its
own, from the fourth sample's export (below).

| program | exported | refused |
|---|---|---|
| zone.js/test/typings | 1 | 0 |
| benchpress | 29 | 14 (TS2593, jasmine types, see above) |
| service-worker | 54 | 0 |

**Translation coverage by construct:**

| construct | zone.js/test/typings | benchpress |
|---|---|---|
| functions | 0 of 0 | 8 of 13 |
| classes | 0 of 0 | 18 of 28 |
| members | 0 of 0 | 69 of 162 |
| closures | 2 of 2 | 58 of 82 |
| module initialisers | 2 of 9 | 5 of 7 |
| nodes translated / refused / erased / lexical | 15 / 39 / 5 / 50 | 1,152 / 3,386 / 828 / 4,267 |
| js-census exit | 0 | **0** (was 1 before WG-6732) |

The largest benchpress refusals by node count are `class-declaration` (2,442), `method-all` (127),
`module-initialiser-refused` (122), `module-state-unknown` (105) and `method-to-upper-case` (96).

**WG-6732.** A static field initialiser that makes host requests (`static SAMPLE_ID = new InjectionToken(...)`, with
`InjectionToken` from another package) was chained into `js.heap.start`, which has no host effect. It is now left out
of the starting heap and runs in its module's evaluation, as module-level host pieces already did. The fixture
`host-boundary/src/statics.ts` reproduces the bug: exit 1 before the fix, exit 0 after.

**WG-6731, on the compiler-cli export (1,914 files, 733,593 nodes), measured alone:** `js.run.consts` went from over
40.3 s (still running at the stop) to 1.2 s. It had scanned every node once per file; it now groups by file once.
The census still does not finish in 110 s. The time now goes to:

* `js.translate.construct`: 74.6 s for 198 constructs, median 72 ms each, max 5.6 s;
* `ts.source`: 17 s, 8.9 ms per file read;
* export decode: 6.8 s.

This is WG-6734. Census memory was 1.1 GiB at the stop; the compiler-cli export peaked at 2.1 GiB. corpus/web's
census, js-census and up.tsv are byte-identical before and after WG-6731.

## Fourth sample: one program per package, rejected files refused by name (WG-6725)

Run of `out/wg6711-angular-6`, with the same limits as before: one job, 120 s, 4.5 GB. The export now checks each
program the project's build declares (`tsexport.cjs --plan-out`):

* the `tsconfig.json` of every workspace package in `pnpm-workspace.yaml` inside `packages/`, and every project
  reference, the most specific first;
* then the umbrella `packages/tsconfig.json`, for the files no other program claimed.

Each program is checked with the compiler its directory declares (6.0.3 for all of them, all from the store). A file
its checker rejects is left out of the export, and its errors go to `export-N.tsx1.refused.tsv`. Every other file goes
on. The stages now run per program: export, census and js-census, smallest first, then the commit, then l2 per
program.

Eight programs were found: zone.js/test/typings (1 file), benchpress (43), compiler-cli (1,934), language-service
(90), router (120), service-worker (54), zone.js (220), and the rest under the umbrella tsconfig.

| stage | result | wall | job peak |
|---|---|---|---|
| plan | 8 programs | 3.8 s | |
| bundle | ok, 6,733 files | 12.3 s | 195 MiB |
| export 0, zone.js/test/typings | 1 exported, 0 refused | 4.2 s | 298 MiB |
| census 0 / js-census 0 | ok | 1.3 s / 1.1 s | 23 MiB |
| export 1, benchpress | 29 exported, 14 refused | 7.0 s | 486 MiB |
| census 1 / js-census 1 | census ok; js-census **exit 1**: `UNTYPED js.heap.start` (WG-6732) | 1.8 s / 1.4 s | 55 MiB |
| export 2, compiler-cli | 1,914 exported, 20 refused (733,593 nodes, 88.8 MB export) | 26.5 s | 2.1 GiB |
| census 2 | stopped at the budget, inside `js.run.consts` | 49.6 s (stopped) | 1.1 GiB |

Programs 3 to 7, the commit and l2 were not reached.

**Files exported vs refused: 1,944 exported, 34 refused** (in the 3 programs reached). Refused, by the first error of
each file:

| files | cause |
|---|---|
| 14 | TS2593, test-runner globals missing (`describe`): the benchpress specs. `benchpress/tsconfig.json` has no jasmine types, and the build checks its tests with another config (decision: WG-6733) |
| 14 | TS2305, `vscode-languageserver` has no such export: `compiler-cli/preprocessor/language-service`, a sub-workspace whose own dependency version is not the one resolved here |
| 3 | TS7006, implicit any: `compiler-cli/linker/babel` (Babel types) |
| 2 | TS2307: compliance test cases that import modules on purpose that do not exist (`./external`, `external_library`) |
| 1 | TS2451, `ngDevMode` declared twice: `compiler-cli/src/ngtsc/testing/fake_common/http/index.ts` |

**Census and translation** (first numbers):

* Program 0 (1 file, 109 nodes): 15 nodes translated, 39 refused, 5 erased, 50 lexical. js-census found 11
  constructs; 2 closures and 2 of 9 module initialisers were translated.
* Program 1, benchpress (29 files, 9,633 nodes): 1,152 nodes translated, 3,386 refused, 828 erased, 4,267
  lexical. js-census:

  | construct | translated |
  |---|---|
  | functions | 8 of 13 |
  | classes | 18 of 28 |
  | members | 69 of 162 |
  | closures | 58 of 82 |
  | inits | 5 of 7 |

  Evidence: exact 131, host-relative 27, refused 134. The largest refusal names are `class-declaration` (2,442 nodes),
  `method-all` (127), `module-initialiser-refused` (122) and `module-state-unknown` (105).
* l2: not reached.

**Hotspot.** Census of the compiler-cli program spent 40.3 s in `js.run.consts`, the layer-3 translation of module
constants, before the budget stopped it. On the 29-file program the same step took under 0.7 s (WG-6731). Decoding the
88.8 MB export took 5.5 s.

**Memory.** The largest job was the compiler-cli export, with node at 2.1 GiB peak. The census of that program held
1.1 GiB when it was stopped. Nothing came near the 4.5 GB stop.

## Third sample: the compiler Angular declares, TypeScript 6.0.3 (WG-6726)

Run of `out/wg6711-angular-5` (same limits as the second: one job, 120 s, 4.5 GB). The TypeScript plugin now checks a
repository with the compiler it declares (`plugins/typescript/TOOLCHAIN.md`). For Angular that is TypeScript 6.0.3,
from its `pnpm-lock.yaml`.

The first resolve fetched it from the npm registry, in 4.3 s. That covered three requests (4.5 MB tarball), the
integrity, shasum and registry signature checks, and a Defender scan of the tarball and of the unpacked package, all
clean. The entry was then stored at `%LOCALAPPDATA%\Noema\toolchains\npm\typescript\6.0.3+cb64efbb14993c3c`.

In the sample, the toolchain step took 86 ms with `store hit` and `network_requests 0`: it rehashed 140 files and made
no request.

| stage | result | wall | CPU | job peak memory | reached |
|---|---|---|---|---|---|
| toolchain | 6.0.3 from the store | 0.09 s | | 72 MiB | |
| bundle | ok | 11.9 s | 10.0 s | 193 MiB | 6,733 files |
| export | **refused: 325 errors** under 6.0.3 (1,286 under the pinned 5.0.2) | 36.6 s | 47.4 s | 2.1 GiB | 3,761 files checked |
| commit | stopped at the limit, no rejection | 49.7 s (stopped) | 35.8 s | 1.5 GiB private at the stop | 4,079 files |

Every error is listed in `out/wg6711-angular-5/export-diag.tsx1.errors.tsv`. A refused export now writes
`<out>.errors.tsv` beside it. Grouped by cause:

| errors | cause | where |
|---|---|---|
| 114 | TS2550: an API newer than the `lib` the umbrella `packages/tsconfig.json` sets (`Promise.withResolvers`, es2024) | tests in `forms/signals`, `router`, `core/primitives`, `common` |
| 112 | the zone.js sources and tests checked in one program with DOM, worker and Node globals (TS2345 `DedicatedWorkerGlobalScopeEventMap`, TS2339, TS2883) | `zone.js/lib`, `zone.js/test` |
| 31 | TS2307: locale modules that Bazel generates at build time (`common/locales/*`) | `common/test/i18n`, `common/test/pipes` |
| 25 | TS2307: modules a sub-workspace installs, which do not resolve from `packages/` because pnpm hoisting is off (`vscode-languageserver` 14, `vscode-jsonrpc/node` 9, `chalk`, `@angular/ssr/node`) | `compiler-cli/preprocessor/language-service` and others |
| 28 | TS7006 implicit any, following from those unresolved packages' types | `compiler-cli/linker/babel`, the language service, `localize/tools` |
| 4 | TS2451: the same global (`ngDevMode`, `ngI18nClosureMode`) declared by two packages of the one program | `core/src/util`, `compiler-cli` test fakes |
| 3 | TS5101, TS5107: `baseUrl`, `downlevelIteration` and `moduleResolution=node10` are deprecated in 6.0, so the umbrella tsconfig itself is an error | `packages/tsconfig.json` |
| 8 | other: a missing `override` (TS4114), two test classes that no longer match `ErrorHandler` (TS2720, TS2741), and `router/test` event names checked against the worker lib (TS2345, TS2339) | tests |

So with the right compiler, almost every remaining error comes from checking all of `packages/` as one program
through the umbrella tsconfig. Angular never builds that program: Bazel builds each package with its own
configuration, lib and environment, and generates the locale files first. These errors are not Noema's to decide
away. Which program to check, and whether the export proceeds with files the checker rejects, is the owner's question
(WG-6725). Measured memory with 6.0.3: node 2.0 GiB working set, a job peak of 2.1 GiB.

## First sample (without dependencies, 5 minutes)

## Input

- Angular `v22.3.3` (latest stable tag on 2026-12-11), commit `82eacbd7a99dd4e93d9716ed21fceb4278b9eadd`, cloned
  with `--depth 1` into `ext/angular` (gitignored, `/ext/`). No install script or package install was run.
- The whole repository: 11,749 tracked files; 6,464 `.ts`/`.tsx` files with 1,163,067 lines.
- Project ingested: `packages/` with `packages/tsconfig.json`, the framework itself (core, common, compiler,
  compiler-cli, forms, router, platform-*, animations, service-worker, upgrade, zone.js, ...). The other top-level
  trees (`adev` docs site, `devtools`, `modules` benchmarks, `integration` tests) are applications built on it.
  `packages/` holds 7,127 tracked files (46.4 MB): 4,723 `.ts` files with 999,390 lines, 913 `.md`, 805 `.js`,
  341 `.bazel`, 169 `.json`, 79 `.rs`.
- The whole of `packages/` is one TypeScript program (3,092 source files once resolved), checked in one process.

## Outcome by stage

All reachable stages finished in 96 s of the 300 s budget. Two stages refuse by name, and the stages that need
their outputs then fail at once, so the sample covers every stage that can run on Angular as it is.

| stage | program | result | wall (job) | CPU (user+kernel) | job peak memory | reached |
|---|---|---|---|---|---|---|
| files, kinds | git, 15 x `nsyn-export kinds` | ok | 5.8 s (kinds) | | | |
| bundle (layer-1 parse) | `nsyn-export bundle` | ok | 13.8 s | 11.7 s | 195 MiB | 6,733 of 6,733 claimed files (394 unclaimed: `.bazel`, images, ...) |
| export (checker) | node + `tsexport.cjs` | **refused**: `checker reports 70764 error(s)` | 33.8 s | 46.7 s | 1.6 GiB | the whole program parsed and checked (3,092 files); no export written |
| commit (layer 1 to store) | `noema-syntax commit` | **rejected** at its 27th batch: `transaction rejected: unauthorizedChange` on an `equiv:syn.region:...` obligation | 19.2 s | 16.1 s | 797 MiB | 640 of 7,127 files (9.0%; 8.1 of 46.4 MB of source, 17.4%) |
| census | `noema-ts census` | no export to read | 1.1 s | | 21 MiB | 0 |
| js-census (layer-3 translation) | `noema-ts js-census` | no export to read | 1.0 s | | 21 MiB | 0 |
| l2 (ts-checked constructs) | `noema-ts query-l2` | no export to read (after loading the partial store) | 4.9 s | 4.8 s | 1000 MiB | store of 640 files loaded |

No stage hit the memory cap or its wall limit. The trace of every process is complete (no truncated spans, nothing
dropped); the kill path was checked separately (below).

### Why the export refuses (missing inputs, not a Noema fault)

`tsexport.cjs` refuses a program the checker reports errors for (a file with errors is not an export of a program
that builds). Angular's `packages/` cannot type-check without its npm dependencies, which were not installed (task
rule: no package installs without the owner). The counters name what is missing:

| error | count | meaning |
|---|---|---|
| TS2304 | 38,690 | cannot find name (test globals and Node globals) |
| TS2593 | 22,754 | cannot find `describe`/`it`/`expect`: no test-runner types (`@types/jasmine`) |
| TS2339 | 4,310 | property does not exist (types of the missing packages) |
| TS2307 | 1,094 | cannot find module, by module: `typescript` 441, `rxjs` 197, `rxjs/operators` 90, `path` 63, `node:fs/promises` 27, `fs` 25, `@babel/core` 23, `assert` 14, `vscode-languageserver` 14, `node:path` 13, `node:fs` 11, `selenium-webdriver` 10, `zone.js` 8, `semver` 7, `magic-string` 6, `yargs` 5, `tinyglobby` 4, `source-map` 3, ... |
| TS2688 | 27 | `Cannot find type definition file for 'angular'` (`compilerOptions.types: ["angular"]`) |

So the export needs at least `typescript`, `rxjs`, `@types/node`, `@types/jasmine`, `@babel/*`, the `vscode-*`
language-server packages, `selenium-webdriver`, `semver`, `magic-string`, `yargs`, `tinyglobby`, `source-map` and
the `angular` type library (Angular's `package.json` pins them). Installing them needs the owner's decision.

### Why the store commit is rejected (a design flaw)

`Noema/Layer1/Regions.lean:23` names a region object by the content of its child blob (`regionId rb.child`) but
stores, as its value, the child tree with the host file's source id (`fileOfTree ct src ""`). Two files that contain
the same embedded region (the same code block in two Markdown files, for example) produce the same object id with
different values; the second put is a change of an existing object, and the commit is rejected (`unauthorizedChange`).
The rejected batch holds the `compiler-cli/preprocessor/test/golden/*/source.md` and `golden.md` files; the exact pair
of files was not traced. The object's id is content addressed and its value is not. Filed as a follow-up (below).

## Where the time goes (all processes, 96 s run)

| where | wall | share of the job time | notes |
|---|---|---|---|
| sandbox launches: ACL grant and revoke on the codebase root | 14.4 s (7.1 s grant, 7.2 s cleanup, 6 launches) | 18% of the 81 s of jobs | up to 1.9 s per grant of `ext/angular` |
| node: TypeScript checker, per file (`ts.check.file`) | 22.5 s | 73% of node's 30.9 s | p50 2.1 ms, p90 16 ms, p99 94 ms, max 495 ms per file |
| node: `createProgram` (`ts.program`, read, parse, resolve) | 5.7 s | 19% of node | |
| node: `getTypeChecker` | 1.3 s | | |
| nsyn: tree-sitter parse + encode (`nsyn.parse`) | 11.0 s | 94% of the exporter's 11.8 s | single thread; reading is 0.08 ms per file |
| commit: `syntax.classify` | 5.4 s | 33% of the commit's 16.2 s | p50 2.3 ms, max 370 ms per file |
| commit: `rpc.pure txn.commit` (the pure commit: checking, encoding, hashing) | 2.8 s | 17% | grows with the request size, p50 60 ms, max 393 ms |
| commit: `syntax.regions` | 2.3 s | 14% | |
| commit: `syntax.batch.reused` (content ids of the batch's objects) | 1.4 s | 9% | |
| commit: `syntax.batch.encode` (objects to JSON) | 1.2 s | 7% | |
| commit: `store.persist.delta` (canonical rows and hashes again) | 1.1 s | 7% | |
| commit: `store.load` + `rpc.parse` + `store.persist.objects` | 0.3 + 0.3 + 0.3 s | | |
| l2: `store.load` of the 640-file store | 3.1 s | 63% of the l2 process | |
| kinds: 15 sandbox launches for the kind tables | 5.8 s | | about 0.4 s per launch, mostly the sandbox |

Top spans by self time (from `profile.txt`; `stage.*` are the driver's stage spans and `sandbox.child` is the
launched program's wall seen from the launcher, so they overlap the programs' own spans):

| span | calls | self ms | mean ms | max ms |
|---|---|---|---|---|
| `ts.check.file` | 3,092 | 22,530 | 7.3 | 495.1 |
| `nsyn.parse` | 6,733 | 10,990 | 1.6 | 121.6 |
| `sandbox.cleanup` | 6 | 7,248 | 1,208.0 | 1,881.0 |
| `sandbox.grant.dir` | 17 | 7,129 | 419.4 | 1,874.4 |
| `ts.program` | 1 | 5,721 | 5,721.4 | 5,721.4 |
| `syntax.classify` | 640 | 5,395 | 8.4 | 369.6 |
| `store.load` | 2 | 3,074 | 1,536.9 | 3,072.7 |
| `rpc.pure txn.commit` | 27 | 2,829 | 104.8 | 392.7 |
| `syntax.regions` | 580 | 2,343 | 4.0 | 146.5 |
| `syntax.batch.reused` | 27 | 1,396 | 51.7 | 200.4 |
| `ts.checker` | 1 | 1,336 | 1,336.1 | 1,336.1 |
| `syntax.batch.encode` | 27 | 1,169 | 43.3 | 192.8 |
| `store.persist.delta` | 27 | 1,134 | 42.0 | 166.2 |
| `sandbox.launch` (own work) | 6 | 1,075 | 179.2 | |
| `ts.l2.files` | 1 | 927 | 927.5 | 927.5 |
| `ts.diagnostics` | 1 | 823 | 823.0 | 823.0 |
| `syntax.file` (own work: read, source id) | 640 | 703 | 1.1 | |

### Per file and per byte

| span | p50 | p90 | p99 | max | per KiB p50 / p90 / p99 |
|---|---|---|---|---|---|
| `ts.check.file` (3,092 files) | 2.1 ms | 16.1 ms | 94.1 ms | 495.1 ms | 0.55 / 1.20 / 3.83 ms |
| `nsyn.file` (6,733 files) | 0.54 ms | 4.0 ms | 19.6 ms | 122.2 ms | 0.29 / 0.94 / 1.95 ms |
| `syntax.file` (640 files) | 3.7 ms | 29.6 ms | 148.3 ms | 530.2 ms | 1.15 / 2.12 / 3.80 ms |
| `syntax.batch` (27 batches of 50 objects) | 147 ms | 703 ms | 1,058 ms | 1,058 ms | |

Slowest files: checker `forms/test/reactive_integration_spec.ts` 495 ms, `forms/signals/test/web/form_field.spec.ts`
396 ms, `core/test/acceptance/di_spec.ts` 237 ms, `platform-server/test/full_app_hydration_spec.ts` 208 ms; parse
`compiler-cli/test/compliance/test_cases/r3_view_compiler_i18n/many_i18n_attributes.js` (530 KB) 122 ms,
`common/locales/closure-locale.ts` 88 ms; layer-1 commit `common/locales/closure-locale.ts` 530 ms (classify 370 ms),
`compiler-cli/preprocessor/ng-analyze/src/compiler/tests.rs` 295 ms.

The per-node distribution of the translation (`js.translate.construct`, `js.settle.row`) and of the export's node walk
(`ts.export.file` with `nodes`) are recorded by the instrumentation but have no Angular data: those stages need the
export. On `corpus/web` (the instrumentation check, `out/wg6711-smoke-web/profile.txt`) they are: `ts.export.file`
p50 3.4 ms per file, `js.settle.row` p50 0.17 ms, p90 4.2 ms per row.

## Memory

| process | peak private / working set | how it grows |
|---|---|---|
| nsyn-export | 189 MiB | the whole bundle is built in one `Vec`, then copied into a second one to rewrite the header (`plugins/syntax/exporter/src/main.rs:1049-1054`): twice the 69 MB bundle at the end |
| node | 1.6 GiB working set (job peak 1.6 GiB) | rises steadily through the check (75 MiB at start, 828 MiB after `createProgram`, 1.0 GiB at 9 s, 1.6 GiB at 31 s): the checker's caches over 3,092 files |
| noema-syntax commit | 790 MiB private at its last batch | 134 MiB after the first batch, +25.8 MiB per batch of 50 objects (about 1.07 MiB per file, 85 bytes retained per source byte); retained, never freed between batches |
| noema-ts query-l2 | 994 MiB | `store.open` of the 640-file store takes 801 MiB (`ts.l2.store.open`: begin 15 MiB, end 816 MiB); `loadFiles` adds 172 MiB |
| launcher | 10 MiB | |

What retains it: the whole store is held in memory. `openServer` (`NoemaShell/Shell.lean:47-54`) builds the full
pure store (`lz.toStore`: every revision's snapshot and every object) before the first request, and each batch's
`txn.commit` adds a revision whose objects stay in the `Server` value. The commit tool's memory is therefore the store
built so far, and a reader of the store (`query-l2`) pays the whole store up front.

Would the 8 GB cap be hit on the whole framework? Estimates, labelled as such, scaling the measured growth by source
bytes (the commit reached 17.4% of the bytes):

| stage | estimate for all of `packages/` | basis |
|---|---|---|
| layer-1 commit | about 4 GB private (85 bytes per source byte x 46.4 MB, plus 100 MiB) | linear in bytes; under the cap |
| any later reader of the store (`query-l2`, `noema-ts`, `noema` sessions) | about 4.6 GB just to open the store (801 MiB x 46.4/8.1), plus the export and the analysis | linear; close to the cap once the export is decoded beside it |
| node export (checker plus the node walk, once the dependencies are present) | about 2.5 to 4 GB (1.6 GiB after the check, plus the type strings and the TSX1 lines held in memory before the write) | the walk calls `typeToString` on every expression; not measured on Angular |
| `noema-ts census`/`js-census` decoding the export | unknown; the TSX1 export of `corpus/web` (31 files, 7,054 nodes) is 650 KB, and the decode holds every node, type and symbol record as Lean lists | not measured; most likely place for the cap to be reached |

## Coverage of the five minutes, and throughput (estimates)

| stage | reached in the sample | measured rate | estimate for the whole of `packages/` |
|---|---|---|---|
| layer-1 parse | 100% (6,733 files) | 570 files/s, 3.9 MB/s of source | 11.8 s (measured) |
| checker (node) | 100% of the check; the export walk not run | 137 files/s checked | export walk about 15 s more (on `corpus/web` the walk took 0.65 of the check time) |
| layer-1 commit | 9.0% of files, 17.4% of bytes | 40 files/s, 0.50 MB/s | about 95 s if linear in bytes; the per-batch time follows the request size (147 ms p50, up to 1,058 ms for an 8.9 MB request), with no growth in the number of files stored so far over this range |
| census, translation, l2 | 0% | | not estimable without the export |

## Hotspots, with the code responsible

1. **ACL grant and revoke on the codebase root, every launch.** `codegen/runtime/noema_appc.c:146-161`
   (`nappc_acl_edit_unlocked`): the AppContainer's read grant is an inheritable ACE set on the root with
   `SetNamedSecurityInfoW`, which makes Windows propagate it to every file and directory below (O(files) per grant),
   and the same again to revoke it. 14.4 s of the run (18% of job time), up to 1.9 s per grant of `ext/angular`; it
   repeats for every stage that reads the codebase, and the stage's wall limit does not include it. Why slow: I/O,
   repeated work (the same tree re-ACL'd by every launch).
2. **TypeScript checker over test files.** `plugins/typescript/export/tsexport.cjs:58-70` (the check) on the program of
   `packages/tsconfig.json`: 22.5 s, dominated by `*_spec.ts` files (the slowest ten are all tests). Not Noema's code:
   the export checks the whole program the tsconfig names. Why slow: the work itself (type checking); the remedy is a
   question of what program is ingested (the tsconfig's choice), recorded as a follow-up rather than a fix.
3. **Layer-1 exporter is single-threaded.** `plugins/syntax/exporter/src/main.rs:1020-1046`: 6,733 files parsed one
   after another (11.0 s CPU on 1 of 12 threads); files are independent. Why slow: sequential loop over independent
   work (the hardware-congruency law).
4. **The same tree decoded three times per file.** `Noema/Layer1/Ingest.lean:27` (`untrusted`), `:59` (`classify`) and
   `plugins/syntax/SyntaxMain.lean:221` (regions) each `decode` the file's blob; `untrusted` also prints the tree to
   compare it with the bytes. `syntax.classify` + `syntax.regions` are 7.7 s of the commit's 16.2 s. Why slow:
   repeated work.
5. **Each object is encoded and hashed three times and goes through JSON text.** `plugins/syntax/SyntaxMain.lean:238`
   (`existingId`/`Hash.contentIdOf` for the reuse count), `:242` (`encObject` to JSON, then the request rendered as
   text, 8.9 MB for one batch), `NoemaShell/Rpc.lean:57` (`rpc.parse` parses it back), the pure commit hashes and
   encodes again, and `NoemaShell/Store.lean` `rowsForCommit` (`store.persist.delta`) encodes and hashes again for the
   rows. 1.4 + 1.2 + 0.3 + 1.1 s plus part of `rpc.pure` 2.8 s. Why slow: repeated work and serialisation of an
   in-process call.
6. **The whole store is held in memory and loaded whole.** `NoemaShell/Shell.lean:47-54` (`openServer`:
   `lz.toStore`), used by `noema-syntax commit` and `noema-ts query-l2`: 801 MiB and 3.1 s to open a 640-file store;
   the commit retains about 1.07 MiB per file. Why slow and large: allocation and retention of every revision's
   snapshot and object; it scales with the store, not with the work asked.
7. **Region objects are content-addressed by id but not by value** (correctness, blocks the ingest).
   `Noema/Layer1/Regions.lean:23`: the second file with an identical embedded region is rejected.
8. **The pure commit's cost follows the request size.** `rpc.pure txn.commit` 2.8 s over 27 batches, up to 393 ms for
   an 8.9 MB batch: the batch size is a count of objects (`--batch 50`), not of bytes, so a batch of large trees costs
   20 times one of small files (`plugins/syntax/SyntaxMain.lean:188`). Why slow: per-request checking and encoding over
   large values in one transaction; no measurement inside the pure handler (see limitations).
9. **`query-l2` builds its file list with a quadratic append.** `plugins/typescript/TypeScriptMain.lean:136`
   (`out := out ++ [...]` over every stored file), `ts.l2.files` 0.93 s for a 640-file store; quadratic in the number
   of TypeScript files (4,723 for Angular). Why slow: list append in a loop.
10. **Node holds the whole export in memory before writing.** `plugins/typescript/export/tsexport.cjs:102-244`:
    `typeLines`, `symLines`, `nodeLines` and `lines` keep every line until the end; with the checker's 1.6 GiB this
    is the export's memory risk for Angular. Why: allocation (not measured on Angular, the export refused first).

Not reached on Angular, visible in the code and worth measuring once the export exists: the translation's
whole-program passes in `plugins/typescript/TypeScriptPlugin/JsCensus.lean` (`constsOf` filters `moduleConsts` per file
and appends with `acc.1 ++ [...]`; `reachMap` computes `reachFiles` for every file; `missingDefsOf` keeps `seen` as a
list; `extraOf` searches rows with `rs.find?` per class member). The probe records each of these phases.

## Follow-up tasks

WG-6712 region ids (blocks the commit), WG-6713 sandbox ACL propagation, WG-6714 repeated decode/encode/hash in the
layer-1 commit, WG-6715 whole store loaded and retained, WG-6716 sequential exporter and bundle copy, WG-6717 batches
by count not bytes, WG-6718 quadratic file list in query-l2, WG-6719 export memory and checker scope. From the
second sample: WG-6723 SQLite transaction time in the store commit, WG-6724 kind tables launched per grammar,
WG-6725 the export's whole-program refusal (decided and implemented on this branch). From the fourth sample: WG-6731
module-constant translation time, WG-6732 benchpress translation untyped, WG-6733 which tsconfig checks a package's
tests (decided: option b), WG-6734 per-construct translation cost on large programs, WG-6735 the translation fixpoint re-translating every
construct per round, WG-6740 the per-row settle check, WG-6741 the verdict map and report after translation, WG-6742 the launcher's silent 16 MiB output cap. WG-6712,
WG-6713, WG-6731, WG-6732, WG-6733, WG-6735, WG-6740, WG-6741 and WG-6742 are done on this branch.

## Refusals

- Layer-1 parse refusals (kept as exact bytes, named): 646 files, by grammar: markdown 508, javascript 103,
  typescript 29, json 6 (`nsyn.refusal parse-error <grammar>`; the list is `out/wg6711-angular/refusals.tsv`).
- Checker: the export refused with 70,764 errors (above).
- Layer-1 store commit: rejected, `unauthorizedChange` on `equiv:syn.region:2e116767...` (above).
- Layer-3 translation refusals by name: none recorded (the stage needs the export).

## The instrumentation (what was added)

Every program of the ingest records spans when `--telemetry=PATH` is given, with `--telemetry-run=ID` naming the run;
the driver passes both to every launch (`scripts/ts-ingest.sh`), and the sandbox launcher records its own phases and
the job's figures. Details, span names and the new record kinds (attributes, gauges) are in `docs/telemetry.md`.

- The trace survives a kill: tested by killing `noema-syntax commit` at a 7 s wall limit
  (`out/wg6711-killtest/`): 5,635 records written, the last gauges 100 ms before the kill, 4 spans reported as
  truncated by the profile.
- Off-path cost: within the noise of the machine on every stage (`docs/telemetry.md`, the WG-6711 table), outputs
  unchanged (the export of `corpus/web` byte-identical, the census and js-census reports and `l2.up` rows identical).

## Limitations of this profile

- The pure commit is one span (`rpc.pure txn.commit`): its checking, canonical encoding and hashing cannot be
  separated from the shell (the pure core has no I/O).
- Lean's runtime exposes no allocator statistics; memory is attributed by stage (begin, end, peak) and by process
  gauges every 100 ms.
- The machine was shared with other work, so the CPU figures are noisy; the shares and the per-file distributions are
  the reliable part.
