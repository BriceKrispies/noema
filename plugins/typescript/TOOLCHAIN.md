# The TypeScript compiler of a repository (WG-6726)

## Query a TypeScript 7 snapshot during ingestion

The optional Windows x64 producer uses the TypeScript 7.1.2 native API. Install it
separately from the repository being read. The producer checks the client, executable
and library tree against `plugins/typescript/pins.json` before loading the client.

```sh
npm install --prefix ../ts7 --ignore-scripts --no-audit --no-fund --save-exact typescript@7.1.2
export NOEMA_TS7="$(cygpath -w ../ts7/node_modules)"
NOEMA_TS7_CONFIG=tsconfig-test.json NOEMA_TS7_FOCUS=core/src/render3/reactivity/signal.ts \
  bash scripts/ts-ingest.sh /c/dev/noema/ext/angular/packages ../angular-run 300000
```

`NOEMA_TS7_CONFIG` defaults to `tsconfig.json` under PROJECT. A focus path is
relative to the selected configuration and must be a compiler root. The preview
runs in its own AppContainer. The launcher supplies two private anonymous pipes
to the client and its compiler. Both share the same job limits. The existing
toolchain resolution, syntax, census and commit stages keep their checks.

For a single checked project, use the project frontend instead. It checks the
preview root file hashes and configuration against the inputs to the stored
project. Pick a fresh output directory outside the project.

```sh
noema-ts project ingest --db project.db --repo example --root ./example \
  --ts7 "$NOEMA_TS7" --preview ../facts --focus src/main.ts
```

In another shell, query the first published file immediately. For the Angular
command above, the Datalog join returns the declared type of `signal`.

```sh
cd ../angular-run/early/preview
noema-query --preview 0.json datalog -e 'answer(F,P,T) :- preview_identifier(F,P,E,"signal","FunctionDeclaration",I), preview_type(F,P,E,T). ? answer(F,P,T).'
noema-query --preview roots.json datalog -e '? preview_root("core/src/render3/reactivity/signal.ts",N).'
noema-query --preview diagnostics.json datalog -e '? preview_diagnostic(Phase,File,Start,End,Code,Category,Message,Json).'
```

The example assumes the executables are on PATH. Each JSON batch appears by
atomic rename. `roots.json` maps relative paths to numbered batches with
`preview_root(File,N)` and lists all compiler inputs with `preview_included(File)`.
The focus file is first. Diagnostics follow the focus batch, then remaining
roots. Each numbered file exposes these relations.

```
preview_source(File,Sha256)
preview_identifier(File,Start,End,Spelling,ParentKind,Symbol)
preview_type(File,Start,End,Display)
preview_symbol(Symbol,Name,Flags)
preview_declaration(Symbol,File,CompilerNodeIndex,Kind)
preview_alias(LocalSymbol,TargetSymbol)
```

Offsets are zero-based UTF-16 offsets into the compiler text, with an exclusive end.
An unresolved identifier has an empty symbol. Display strings describe types and
are unsuitable as type identities. The compiler owns symbol IDs within one snapshot.
Repeat `--preview FILE` to join files from that snapshot. `preview_batch(Snapshot,Producer,Scope,State)`
reports the selected scopes. A missing row says nothing about unselected files.
The loader rejects mixed snapshots, duplicate scopes, store or revision selection
and telemetry joins.

`status.json` records opening, queryable, observations-complete or failed. A
stopped process can leave partial batches. Even a complete preview can contain
diagnostics or differ from the repository compiler. Use the checked store for
writes, reconstruction, verified revision comparisons and behavior checks.
The preview cannot advance a store revision. Run `scripts/test.sh` with
`NOEMA_TS7` set to exercise both native transports and checked-store refusal.

## Request only the semantic facts a query uses

Set `NOEMA_TS7_DEMAND_MS=240000` alongside `NOEMA_TS7` for the repository
driver. For the project frontend add `--demand-ms 240000` to the ingest command.
Use `--demand` with the preview directory. A query can start once the directory
has an opening status. The compiler stays resident for the selected window
measured from preview startup. The driver also requests shutdown before store
commit. The project frontend waits for this window and the rechecks before
publishing a revision. Creating an empty `stop` file there releases the provider
early. All required input checks still run.

```sh
noema-query --demand ../angular-run/early/preview \
  --scope core/src/render3/reactivity/signal.ts datalog -e \
  'answer(F,P,T) :- preview_identifier(F,P,E,"signal","FunctionDeclaration",I), preview_type(F,P,E,T). ? answer(F,P,T).'
```

Queries can bind the file column directly instead of using `--scope`.
A symbol lookup requests identifiers, symbols, declarations and aliases for
the selected files. Types are an independent family. Unbound queries can
require the whole program. Roots and diagnostics are global. All roots still
undergo compiler text comparison and final hash checks. `sources.json`
contains the resulting hashes. A closed snapshot serves cached requests only.
See [the demand protocol](../../docs/design/query-datalog.md) for scope,
lifecycle and failure semantics.

## Selecting the checked compiler

The checker export (`export/tsexport.cjs`) checks a program with the TypeScript compiler the repository declares, in
exactly that version. A repository built with TypeScript 6.0.3 is checked by 6.0.3, not by the version Noema pins. The
pinned compiler (5.0.2, `pins.json`) is the fallback for a repository that declares none.

`export/toolchain.cjs` finds the version and supplies the compiler. It belongs to the TypeScript plugin; Noema's core
knows nothing of it. `scripts/ts-ingest.sh` runs it as its `toolchain` step, before the stages over the codebase.

```
node plugins/typescript/export/toolchain.cjs resolve --repo DIR --project DIR --pinned DIR --out FILE [--telemetry=PATH]
node plugins/typescript/export/toolchain.cjs list
node plugins/typescript/export/toolchain.cjs clear [VERSION]
```

## The declared version

It walks from the project directory up to the repository root and uses the first declaration it can read exactly:

1. the nearest lockfile:
   * `pnpm-lock.yaml`: the importer of the project's package (else the root importer `.`), its resolved
     `typescript` version, and that package's `integrity`;
   * `package-lock.json`: `packages["node_modules/typescript"]`, with its `version` and `integrity`;
   * `yarn.lock`: the `typescript@` entries, which must name one version, with a sha512 integrity;
   * `bun.lock` (text form): the workspace's own `"<name>/typescript"` entry of `packages`, else the hoisted
     `"typescript"` entry, its version and sha512 integrity;
2. else the nearest `package.json` whose `devDependencies` or `dependencies` names `typescript` with an exact version.

Some declarations are refused by name, never guessed:

* a range with no lockfile to fix it (`ts.toolchain.range-without-lockfile`);
* a lockfile naming several versions (`ts.toolchain.ambiguous`);
* an entry without integrity (`ts.toolchain.lockfile-unreadable`).

With no declaration at all, the pinned compiler is used and the export is exactly what it was before.

The export records a declared compiler. `TOOL` gives its version as before. A `TOOLCHAIN` line follows it with:

* the file the version was declared in;
* the package's integrity;
* the registry tarball it came from.

A pinned export has no `TOOLCHAIN` line.

## The store

Verified compilers live under `%LOCALAPPDATA%\Noema\toolchains\npm\typescript\<version>+<first 16 hex digits of the
sha512>`. An entry holds `package/` (the unpacked tarball) and `entry.json`, which records:

* the name, version, integrity, sha1 shasum and tarball URL;
* where the version was declared;
* the registry signature's key id;
* the provenance attestation's URL, when the registry offers one;
* the Defender results;
* the SHA-256 of every file.

An entry is immutable. Every use rehashes every file of the entry and compares the hashes with that record. A
difference is refused by name (`ts.toolchain.store-changed`), and nothing repairs the entry: clear it and let the
next run fetch it again.

A hit makes no network request. Telemetry shows this: the `ts.toolchain.resolve` span carries `store hit` and
`network_requests 0`.

## A miss: downloading once

Only the official registry (`https://registry.npmjs.org`) is asked, and only over HTTPS. A redirect elsewhere is
refused. The download is refused by name unless every check passes:

* the registry's `dist.integrity` for that version equals the lockfile's (`ts.toolchain.integrity-mismatch`);
* the tarball's sha512 equals that integrity, and its sha1 equals the registry's `shasum`;
* at least one of the registry's ECDSA signatures over `typescript@<version>:<integrity>` verifies with the keys the
  registry publishes at `/-/npm/v1/keys` (`ts.toolchain.unsigned`, `ts.toolchain.bad-signature`);
* Windows Defender (`MpCmdRun -Scan -ScanType 3 -File`) reports no threat in the tarball, and none in the unpacked
  package (`ts.toolchain.defender-threat`).

The tarball is unpacked by `toolchain.cjs` itself. Nothing is installed and no script of the package runs. Only
regular files and directories under `package/` are accepted; a link or a path that leaves the package is refused
(`ts.toolchain.bad-tarball`).

The entry is built in a staging directory next to its final name and renamed into place only after every check
passed. A refused download leaves nothing behind.

Nothing in the repository's own `node_modules` is executed. The export reads the repository's dependencies only as
declaration files, through the compiler from the store.

The exporter runs under the sandbox and reads the store entry's `lib` directory through a read-only grant. Only the
`toolchain` step reaches the network, and it runs outside the sandbox, inside the ingest's job object.

Not verified: the Sigstore provenance attestations the registry may offer. Their URL is recorded in `entry.json` with
`verified: false`.

## Clearing the store

* `node toolchain.cjs list` prints every entry.
* `node toolchain.cjs clear VERSION` removes the entries of one version.
* `node toolchain.cjs clear` removes them all.

You can also delete the directory above by hand. The next ingest that needs a removed version fetches and verifies
it again.

## The programs of a repository (WG-6725, WG-6733)

The export checks the programs the repository's build declares, each as its own program with the compiler its
directory declares, not the project as one program. `tsexport.cjs --units-out` reports the build units (WG-6772, `docs/design/build-units.md`) and `noema units plan` makes the plan. These are the owner's
choices (WG-6733, options (i) and (ii)): they are reversible, and none needs knowledge of a build system (Bazel, Nx,
tsc -b). A reader per build system can replace them if they assign files wrongly.

* **Candidates:**
  * the project's own `tsconfig.json`;
  * every tracked `tsconfig*.json` under the project's directory, outside `node_modules` (WG-7273).
    The planner requires `--tracked files.txt`, the same UTF-8 list the syntax bundle reads, with one checkout-relative
    path per line. This finds nested packages even when no workspace pattern names them. Untracked configurations
    are excluded from discovery. A missing tracked configuration or an unreadable configuration stops the plan
    before a partial unit list can be published.
  * explicit project references inside the project. References and the root configuration are read directly, even
    when their names do not match the discovery list.

  A package often checks its sources and its tests with different configurations (`tsconfig-build.json`,
  `tsconfig-test.json`). A project may also keep the test configuration of all its packages beside its own (Angular's
  `packages/tsconfig-test.json`).
* **Order:** each source file is tried with the configurations that include it, the most specific first. The deepest
  directory comes first; among configurations in one directory, the one that includes the fewest files comes first.
* **Ties:** configurations equal on both counts are tried in name order.
* **Fall-back:** a file a configuration rejects is passed to the next one (`<export>.retry.tsv`), which checks only
  those files. When every configuration of the most specific level rejects it, the next less specific level is tried,
  and so on up to the project's directory (the owner's choice, WG-6733; reversible). Files with the same chain of
  configurations form a group. Each configuration of a group is its own export (`export-<program>.tsx1`); a configuration
  is run once (`--unit N`), its program created once and checking only the files offered to it, and a later one whose earlier
  ones accepted every file is not built. A configuration with the same fingerprint (roots, options, references) as an earlier one
  of its chain is planned as its alias and reads that unit's check.
* **Provenance:** an export of a plan records the configuration that checked and accepted all its files, and that
  configuration's place in its group: `PROGRAM <u16 tsconfig> <rank> <ranks>` (`FORMAT` table in
  `TypeScriptPlugin/Export.lean`).
* **Paths:** `scripts/ts-ingest.sh` takes the checkout root and project prefix from Git (`rev-parse --show-toplevel`
  and `--show-prefix`) so both resolve junctions and symlinks consistently (WG-6782). It uses
  `git -c core.quotePath=false ls-files` to preserve non-ASCII paths in the tracked list.
* **Refusals:** a file every configuration of its chain rejects, at every level, is refused by name. It is left out of the export, and
  its errors from every configuration it was checked with go to `<export>.refused.tsv`. The columns are path, line,
  column, code, message and configuration. Errors of a configuration's program itself (an option, a type library: no
  file) are listed under path `-` in that configuration's own `<export>.refused.tsv` and are not passed on. Every other file
  is exported and goes on to census, translation and l2.

## Shared parser inputs (WG-7288)

The batch memoizer can retain several dependency tuples for a key under
one entry and weight budget. The TypeScript host keeps up to two variants
per path, bounded across all paths by 6,000 trees and 24 Mi source code
units. An alternating configuration can reuse a previous tree only after
reading its text again and matching the complete parser settings. A forced
fresh parse invalidates every variant of that path. Each unit runs its own
checker unless it independently qualifies for the checked alias rule above.
The `compute.alternate.ts.parse` counter records hits on an older retained
variant. Validation compares every staged output with a fresh export.

The workspace uses the active settings and syntax nodes per retained character
to decide which entries to keep under pressure. These scores only affect
eviction. Reuse also checks parser-owned root fields, top-level statement
identity and order, and redirect status. Trees stay private to the compiler
host. These checks do not certify arbitrary third-party edits within a tree.
The `ts.source.parsed_nodes` and `ts.source.shared_nodes` counters count syntax
work, while `ts.source.retained_chars` records the current weight after each unit.

The input batch evaluates every live filesystem predicate. It records the
reader, exact absolute path and answer together for ordered final replay.
Changed negative answers, caught exceptions and restored inputs still block
publication when a lookup observed the change. Every saved file is compared
against a fresh read, even if all file stamps agreed.

## Checked document handoff (WG-7283)

After the source commit, `scripts/ts-ingest.sh` runs `noema-ts checked-batch` in
program order. Each program has one decoded compiler export. The census checks
its references and translates the source. Before deriving facts, Noema rereads
the export, compares the full input and checks the references again. A change
aborts the batch. Only the current program's syntax is expanded for queries.
Every program, including an empty one, retains its normal transactions.

`stages.tsv` records one sandbox exit for `l2-batch`. Each `both-N` row records
the native census result for program N. A `RESULT 1` with `UNTYPED` entries in
`05-jscensus-N.out` means native type checking failed even if the checked
compiler facts were stored. The `ts.census.program` spans in the batch trace
include the program and its status. Use `NOEMA_COMPUTE=off` to run the
consumers separately, or `NOEMA_VALIDATE_REUSE=1` to check the shared result
against a fresh decode and the full translation path.
