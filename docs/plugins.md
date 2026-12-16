# Plugins

Noema's core (`Noema`, `NoemaShell`) holds only general capabilities. Code for one codebase or one
toolchain lives in a plugin: a directory with its own Lean libraries, executables and data. The
proposal for language plugins is `docs/proposals/codebase-plugins.md`; the first plugin is the
nyn plugin in `plugins/nyn`.

The core never imports a plugin. A plugin imports the core. `lake build Noema NoemaShell noemacore
noemaaudit` builds and audits the core alone (`noema-core`, the shell with no plugin). The `noema` command people run
(lake target `noemacli`, `dist/NoemaDist/Main.lean`) is the same shell with every plugin.

## What a plugin contributes

An existing language plugin can accept library semantics as data. See
[semantic packages](../plugins/packages/README.md) for the native model, compiler
binding, query facts and independent observation protocol.

1. **Lean modules.** A plugin adds a `lean_lib` whose `srcDir` is the plugin directory, for example
   `lean_lib NynPlugin where srcDir := "plugins/nyn"; globs := #[.submodules `NynPlugin]`. Its modules
   import the core's modules (and other libraries of the package) freely. Its names live under its own
   namespace (`NynPlugin.*`).
2. **Shell methods.** A `NoemaShell.Plugin` (`NoemaShell/Plugin.lean`) lists RPC methods as
   `methods : FilePath → List ShellMethod`, given the repository root the shell runs in. Core methods
   are registered by the core; plugin methods are only added by the plugin's executable.
3. **Benchmarks.** `Plugin.bench : Bench.Extension` adds a benchmark backend (a `backend` name and a
   function from a benchmark spec to a measurement), suite entries committed by `bench.init` (from its
   parameters), and CLI flags (`--flag VALUE` sets a parameter).
4. **Executables.** A plugin executable is the shell's `main` with the plugin list:
   `def main (args : List String) : IO UInt32 := mainWith [NynPlugin.plugin] args`, where `mainWith` is the shell's entry point in `NoemaShell/Shell.lean` (`NoemaShell/Main.lean` is the core executable: `mainWith []`)
   (`plugins/nyn/NynPlugin/Main.lean`, built as `noema-nyn`). Tools that are not shell commands
   (`noema-nmir-test`) are ordinary `lean_exe`s rooted in the plugin.
5. **Scripts and data.** Plugin-only files (PowerShell supervisors, golden manifests, example requests)
   live under the plugin directory. Its paths are passed to the core as parameters, never assumed.

## The layer-2 dialect contract (WG-6476)

Layer 2 of `docs/VISION.md` ("Three layers of representation") holds one language's own meaning after its front end.
Every dialect is a plugin and follows one contract, `Noema.Layer2` (`Noema/Layer2/Contract.lean`, core, pure), so every
language looks the same to tools. Layer 1 is the shared syntax model (`plugins/syntax/FORMAT.md`); layer 3 is the
core's own definitions.

**Constructs and stable keys.** A construct is one value object per function, type, impl, trait or alias, of a type the
dialect declares. Its object id is `<ConstructKind.idPrefix><key>`. A key is a stable name the language gives the
construct (rustc's unique def path, nyn's `<program>:<symbol>`), never a table index and never a content hash, so a
change to one construct changes that construct's object and nothing it calls or is called by. `keyProblem` refuses
empty, padded, control-character and all-digit keys. A dialect's support objects (a crate header, an NMIR module header,
a stub, a callee record) are not constructs: they are objects of other ids or other constructors of the same type, and
the dialect's `ConstructKind.ctor` says which constructors are constructs.

**The declaration.** A plugin declares each dialect once, as a public definition of type `Noema.Layer2.Dialect`:
`name` (lower case, `-`), `grammar` (the layer-1 grammar its constructs link down to), `kinds` (name, object type, id
prefix, optional constructor), `rules` (the translation-rule ids it may cite, each `<name>.<rule>`) and `keys` (one line
on how a key is made).

**Links, as objects of their own** (the construct's object is never rewritten by a link):

| object | type | written by | holds |
|---|---|---|---|
| `l2.link:<dialect>:<key>` | `l2.Link` (dialect, kind, key, down) | ingest | one `Node` per layer-1 node, or one `Unlinked` with a named reason |
| `l2.up:<dialect>:<key>` | `l2.Translation` (dialect, key, ups) | translation to layer 3 | one `Defined (def, rule)` per layer-3 definition, or a `Refused (rule, reason)` |

* `Node (item, how, sl, sc, el, ec)`: `item` is the object id of the layer-1 node, the `syn.Item` the construct comes
  from (or the `syn.File` when it sits outside any item); `how` is `1` exact (a node starts where the construct's own
  definition does), `2` by name (a node of that name at another position: the source moved since the export), `3`
  contained (the smallest node that holds the span: a macro call, a closure, generated code); the rest is the
  construct's span as its front end reports it (lines and columns from 1; zero when it reports none).
* A construct is never left without a `Link`: a construct with no layer-1 node has one `Unlinked` entry with a named
  reason (`no-span`, `no-syntax-item`, `no-file`, `no-item`, or the dialect's own), and a construct that came from an
  expansion has several `Node`s.
* `Defined.def` is the object id of the layer-3 definition and `rule` one of the dialect's rule ids; a construct the
  rules do not cover is `Refused` with the rule's own refusal name. A construct without an `l2.up` object is not
  translated yet; `Coverage` counts it, it is not an error.
* The other direction of the layer-1 link (a node to the constructs it produces) is derived from the `Link` objects
  (`constructsAt`), never stored.

**What checks it.**

* The audit (`lake exe noemaaudit`, rule `dialect`): every public definition of type `Dialect` in an audited module is
  evaluated and checked by `Dialect.check` (name, grammar, kinds, id prefixes not reserved and not under another
  kind's, rule ids `<name>.<rule>`), and `checkAll` checks the dialects together (names distinct, no id prefix of one
  dialect under another's). A new plugin module that declares a dialect is imported in `NoemaShell/AuditRoots.lean`;
  `NoemaAuditFixture/Bad.lean` holds a deliberately wrong dialect that the audit must refuse
  (`scripts/audit-fixture.sh`). The audit report lists the dialects it found under `dialects`.
* The plugin's check command runs `Noema.Layer2.conformsOne` on every construct of a store: a stable key, an
  `l2.link` that decodes and names the construct's dialect, kind and key, has at least one entry, whose layer-1 nodes
  exist and whose `how` is `1`, `2` or `3`; an `l2.up`, when present, decodes, names the same construct, its definitions
  exist and its rules are the dialect's.

**The dialects so far.**

| dialect | grammar | constructs | key | rule ids | check |
|---|---|---|---|---|---|
| `rust-mir` (`RustGraph.L2`, `plugins/rust/graph`) | `rust` | `fn`, `adt`, `impl`, `trait`, `alias`, `promoted`: the `rust.g.item:` objects (a `Stub` and a `Callee` record are references, not constructs) | rustc's unique def path, crate-prefixed | `rust-mir.body`, `.adt`, `.impl`, `.trait`, `.alias`, `.promoted` | `noema-rust-graph conform --db DB` |
| `nmir` (`NynPlugin.NmirObj`, `plugins/nyn`) | `nyn` | `fn`: `nmir.fn:<program>:<symbol>`, with the module header `nmir.module:<program>` as a support object | `<program>:<symbol>` | `nmir.lower` (defined), refusals `nmir.adapt`, `.opcode`, `.incoming-area`, `.width`, `.form`, `.callee` (`NynPlugin.Nmir3`, WG-6646) | `noema-nmir-test FILE --objects PROGRAM` (no store), `noema-nyn-syntax nmir-objects` then `nmir3-commit` (store) |

Rust's `rust.g.loc` object keeps the MIR's own span (part of the exporter's bytes); the `l2.link` is the contract's view,
derived from it, with Rust's "closure" link kind folded into `3` (contained). An NMIR module is no longer one value: one
`nmir.Function` object per function and an `nmir.Module` header holding the function keys in file order, and
`NmirObj.rebuild` plus `NMIR.encode` give the file's bytes back.

NMIR's layer 3 (WG-6646): `NynPlugin.Nmir3` gives every NMIR function one kernel definition
`nmir3.fn:<program>:<symbol>`, translated from the same lowered form the C build compiles (`NynPlugin.lowerFn`), with
memory explicit (`nmir3.Region`s of base, bytes and writability), the image addresses as an input, calls of the
program's own functions as references and calls of anything else as the effect `nmir3.host`.
`noema-nyn-syntax nmir3-commit` stores the definitions, the `l2.up` translations, an effect summary per function
(`nmir3.fx:`, `NynPlugin.Nmir3Fx`: writes, reads and the sources of outside information by class) and the program's
image (`nmir3.image:`); `noema-nyn-syntax field-query` answers a named field of what a function builds from the store
(the layout from the struct's layer-1 item, the value from evaluating the definition).  Agreement with execution:
`plugins/nyn/scripts/nmir3-agree.sh` runs the same cases through the built C and through the reference machine.

**Adding a dialect** (TypeScript/JavaScript, C#, Python and the rest): (1) pick the layer-1 grammar and write the front
end's export; (2) decide the key (a stable name the language already has) and one object type per construct kind, each
construct one object, with support data in other objects; (3) declare a `Noema.Layer2.Dialect`, import its module in
`NoemaShell/AuditRoots.lean`; (4) write an `l2.link` for every construct at ingest, using `how` `1`, `2`, `3` as above and
a named `Unlinked` reason where no node matches; (5) have the translation to layer 3 write `l2.up` objects citing the
dialect's rules, refusing with the rule's name; (6) give the plugin's check tool a `conformsOne` pass over its store.

## The general harness

`NoemaShell/Harness.lean` is the core's part of an equivalence harness: a run of a pinned executable
in the sandbox, with the inputs copied into a fresh directory, a fresh run directory that is never
reused, the GPU lock wrapper, the sandbox driver's `EXIT` line, the `SHUTDOWN` convention of
supervisor scripts, file hashes, manifest parsing and checks, and a contact sheet. A plugin describes a
run with a `Harness.Config` (the executable, grants, inputs, limits, driver, answer rules, environment
record) and calls `Harness.run`. The nyn plugin's `render.poses` is the first user
(`plugins/nyn/NynPlugin/Render.lean`).

## Run accounting and the golden-1 baseline (WG-6461)

The sandbox driver (`noema-sandbox-demo`) reads its Job Object's accounting after the run, also when a cap ended
the run, and prints it on the `EXIT` line:

    EXIT <code> timedOut=<b> mem=<b> cpu=<b> userMs=<n|?> kernelMs=<n|?> peakMemBytes=<n|?> wallMs=<n|?>

`userMs` and `kernelMs` are the job's total user and kernel CPU time (`TotalUserTime`, `TotalKernelTime` of
`JOBOBJECT_BASIC_ACCOUNTING_INFORMATION`, in milliseconds, all processes of the job). `peakMemBytes` is
`PeakJobMemoryUsed` of `JOBOBJECT_EXTENDED_LIMIT_INFORMATION`. `wallMs` is the time from before the launch to the
end of the wait. `?` means the job could not be queried. The `sandbox` member of a run's `result.json` carries the
same keys as numbers (or null). The figures are the job's, so they include every process of the run and
processes that already exited.

The render supervisor (`plugins/nyn/scripts/render-serve.ps1`) names the job `Local
oema-job.<profile>` and reads it
while the run is alive, so startup and the pose phase are separated:

- `READY userMs=.. kernelMs=.. peakMemBytes=.. wallMs=..` is printed and logged at server ready. Its `wallMs` is the
  supervisor's clock from the driver's start.
- `KILLED ...` is printed only when the supervisor ended the driver itself (a server that did not exit after quit).
- The driver's `EXIT` line is copied into `supervisor.log` at the end of the run.

Where each figure is recorded: the supervisor's `supervisor.log` (`READY`, `KILLED`, `EXIT`); the supervisor's stdout,
which the harness reads; `result.json` in the run directory, where the sandbox driver's figures are under `sandbox`,
the ready snapshot under `serverReady`, and the kill snapshot (if any) under `sandboxAtKill`. The pose phase is the
final figures minus `serverReady` (user and kernel time); the pose phase's wall time is the final `wallMs` minus the
ready `wallMs`, measured on two clocks, so read it as approximate.

### Baseline: nyn's golden-1 executable through the same harness

The golden-1 executable is `C:/dev/nyn-consolidate/stack2/build/nemora_render.exe` (SPIR-V in `.../stack2/build/spv`),
its inputs are `out/inputs/golden1/scenes/golden.ncam` (33 poses) and `golden1.scene`, and its world is
`out/world-final/world_imp` (the Noema bake chain, `plugins/nyn/BAKE.md`). The manifest is `out/inputs/golden1/manifest.txt` (its `## png`
section lists the 33 golden PNG hashes; its `## exe and spv` section the executable and shader hashes). Size
`1600x900` and warm-up 60 are the golden's. The executable is one of the nyn-built executables pinned in
`plugins/nyn/pins/render.json`, so `render.poses` refuses it unless the call sets `requireNoemaBuilt` to false (the
Noema-built gate is skipped for this call only; the launcher and the supervisor still must be the pinned files).
Pass `cpuMs` and `timeoutMin` large enough for the whole run: the default `cpuMs` of 600000 ended run 19 at pose 31 of 33.
Run it with a fresh `out` directory:

    .lake/build/bin/noema-nyn.exe call render.poses '{"exe":"C:/dev/nyn-consolidate/stack2/build/nemora_render.exe",
      "world":"C:/dev/noema/out/world-final/world_imp", "spv":"C:/dev/nyn-consolidate/stack2/build/spv",
      "ncam":"C:/dev/noema/out/inputs/golden1/scenes/golden.ncam", "scene":"C:/dev/noema/out/inputs/golden1/scenes/golden1.scene",
      "size":"1600x900", "warmup":60, "requireNoemaBuilt":false, "cpuMs":<ms>, "timeoutMin":<min>,
      "out":"<fresh run directory>"}'

Then compare the PNGs with the golden manifest, bound to that run:

    .lake/build/bin/noema-nyn.exe call render.compare '{"run":"<fresh run directory>",
      "manifest":"C:/dev/noema/out/inputs/golden1/manifest.txt"}'

Running it takes the GPU lock and uses the GPU; it is a run for the coordinator, not a check for an agent. The
executable is not started by this document, and nothing in this change runs it.

## Trace replay (WG-6271)

`NoemaShell/Replay.lean` replays a recorded host trace through a pinned executable: the executable gets the
recorded host responses and its emitted commands are compared with the recorded command stream. A plugin converts
its own trace to the format below and calls `NoemaShell.Replay.replay`.

- **Trace file** (`trace.jsonl`, UTF-8): one JSON object per line, one line per step, in order:
  `{"in": "<the step's host responses, one line>", "out": ["<command>", ...]}`. `in` has no line break; each
  command is one non-empty line, not `END`.
- **Protocol to the executable**: stdin carries one line per step (the `in` text, then a line break), all steps,
  then end of input. stdout carries, per step, its commands one per line and then one line `END`, and nothing else.
  Exit code 0 and no sandbox limit hit are required.
- **Verdicts**: `refused` (the trace lies inside a read grant, which is checked before launch; the run ended
  abnormally), `divergent` (the first differing command, or a different step count, or output after the last
  `END`; the step, command index, expected and actual line are reported), `replayed` (every step equal; the
  command count and the SHA-256 stream hash are computed by the harness from the bytes received and from the trace).
- **Limits**: the executable is never granted the trace and never sees it except through stdin; stdout is capped at
  16 MiB by the sandbox, so a larger stream is divergent (its `END` markers are lost) and must be split into steps
  per run. The comparison covers the recorded trace only.

Stand-ins for tests: `tools/replay/*.c`, run by `noema-replay-test`.

## Adding a plugin

1. Create `plugins/<name>/<Name>Plugin/` with its modules, and a `lean_lib <Name>Plugin` in
   `lakefile.lean` with `srcDir := "plugins/<name>"`.
2. Write `<Name>Plugin.plugin : NoemaShell.Plugin` with the methods and benchmark contributions.
3. Add a `lean_exe` whose root is a `Main` module calling `mainWith [...]` from `NoemaShell.Shell`, if the plugin
   needs the shell.
4. Keep the core free of the plugin's names. Check with
   `grep -ri "<name>" Noema/ NoemaShell/`; a comment that names a plugin as an example is the only
   allowed hit.
5. Register the plugin's theorems and capabilities in `manifest/` as for the core. The audit covers
   the `Noema` modules only; a plugin's own checks are its own.

## Cross-language queries (WG-6596)

`noema-query --db DB callers|users|readers|effects NAME` answers from the store only, every answer with sites and an `unresolved`
section. What it reads: the layer-2 constructs (`l2.link`) and the `q.Fact` objects (`Noema/Query/Model.lean`). A plugin's link step
writes facts as a tab-separated fact file (`Noema/Query/Facts.lean`: `edge rel src dst how path site`, `unknown rel src hint reason
path site`, `src` may be `@enclosing`) and `noema-query commit-facts --repo R FILE...` checks each site against the stored layer-1
bytes and commits them. Entity names: `sql.table:T`, `sql.column:T.C`, `setting:K`, `http:METHOD /path/{}`, `ffi:SYM`,
`effect:KIND:DETAIL`. `scripts/quarry-store.sh` builds the Quarry store; `plugins/query/examples.sh` checks the named examples.

## The Quarry gap report (WG-6553)

`noema-query report quarry-gaps [SECTION]` prints a stored object, not a file: the rows are `q.Row` objects (`Noema/Query/Report.lean`)
committed by `noema-query commit-report FILE...` from `plugins/query/gaps/report.tsv`. Sections: `summary`, `noema-gaps`, `code-gaps`,
`fee-implementations`, `fee-agreement`, `scenarios` (one row per scenario of the corpus), `claims`, `function-agreement`. New queries behind it:
`file-census` (what the store holds per file: tree, tree with regions, bytes, config, with construct, fact and unknown counts),
`constructs`, `literals N|M ...` (the constructs whose span holds all the numbers; the way a copy of a rule is found by meaning of its
constants), `batch FILE` (one query per line). `scripts/quarry-gaps.sh sweep|query|agree|report|print OUT` rebuilds it: the fee sweep
(`plugins/query/gaps/fee`, classes 0-4, tiers 0-3, flags 0-4, minutes 0-1441 on the cdylib, wasm32 under Node, .NET and Python, and the
translated definitions), the queries, the recorded agreements, then the report. The printed report is `plugins/query/expected/quarry-gaps.txt`.
