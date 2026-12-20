# Build units: each source file is processed once, under the unit that owns it (WG-6772)

## The defect

A repository is built as several units: a TypeScript project is a set of `tsconfig*.json` programs, a C# repository a set
of `.csproj` projects, a Rust workspace a set of crates. The ingest plans one export per unit and gives each unit every file
it includes. Two things follow from treating each unit as an independent program:

1. A unit checks every file its program loads, including files it only loaded to resolve imports and files a more specific
   unit owns. The checker of the last full Angular ingest ran `ts.check.file` 46,875 times (253 s) for about 7,100 files:
   the program of one tsconfig checks all 5,466 source files it reaches, and the work is thrown away for every file the
   program does not export.
2. A file is offered to the units that include it, the most specific first, and a unit hands on what it rejects. Units
   that differ only in name (same roots, same options) repeat the verdict of the first one. WG-6761 hides this with a
   signature cache; the cause, that identical units are planned as different ones, stays.

Both are one flaw: the plan has no notion of who owns a file, so the processing unit is the program, not the file.
Slowness here is not a cache problem; the redundant work should never be scheduled.

## The model

- A **unit** is something a language builds: an id, a name, a root directory (where it lives), the files it includes, and
  optionally a **fingerprint**: a digest of everything that decides its verdicts (the compiler, its options, its inputs).
  The provider computes it; the planner only compares it.
- A **file** is included by zero or more units. It has a **candidate chain**: the units that include it, most specific
  first. The rule is general and has no language in it: deeper root directory, then fewer files, then name order.
- A chain drops a unit whose fingerprint equals an earlier unit of the same chain: it would repeat that verdict. The
  dropped name stays on the unit as an **alias**, so the output rows that name the rejecting configuration are unchanged.
- **One owner per file at a time.** The file is offered to the head of its chain. The unit processes it with whatever it
  loads for resolution; if it accepts the file, the file is done and exported under that unit. If it rejects it, the file is
  offered to the next unit of the chain, and the last unit refuses it. The rejection fall-through is the information of the
  current pipeline (a file a tests-tsconfig rejects but the root tsconfig accepts is exported by the root one) and stays.
- A unit **processes only the files offered to it**. It may load any other file, but does not check, export or report
  on them. Per-file work is therefore: every file once for its first unit, plus once more per rejection that passes on to a
  distinct unit. For a file that is exported or refused with no fall-through, that is exactly once.
- A unit offered **no files** is not built: not read, not parsed, not started. Today's `has_files` skip becomes a property of
  the plan, decided before any unit runs (the fall-through case, where a later unit is offered files only if the earlier one
  rejected some, is decided at run time from the earlier unit's retry list, as now, but by the planner's own rule).

## Refinement found while implementing: one run per unit

Every chain is a subsequence of one global order of the units (the specificity order), so a unit can be run once, after all
units before it: the files offered to it are those it includes that no earlier unit accepted. The same configuration appears in
the chains of many groups (Angular: `tsconfig-build.json` in 20 groups), and the pipeline planned one program for each
appearance, creating the same program again and again. The plan keeps one program record per (group, rank) so that every
export file keeps its name and bytes, but a unit is one process: its program is created once, it checks the union of the files
offered to its programs, and it writes the export of each of its programs from that one checked program. Because the roots of
two configurations with equal fingerprints are equal, their chains always contain both, so an alias is always an exact
repeat of the earlier unit.

Files with no owner in the project (the default library, declarations of other packages) are checked by every unit that loads
them, as the program's own diagnostics; they are counted apart (`ts.check.external`) from the owned files (`ts.check.file`).

## Where it lives

The planner is language-neutral Lean in the shell layer (`NoemaShell/BuildUnits.lean`, a `noema units plan` command plus the
pure functions): it reads a **units manifest** (id, name, root, fingerprint, files; text, one record per unit) that a language
plugin writes, and emits the **plan** (ordered units, each with its alias list and the files offered to it, the chain
position of each unit, the next unit of each chain). It knows paths, counts and digests; it has no knowledge of tsconfig,
Angular or any language. The run-time hand-over (which of the offered files a unit rejected) is a plain list of
paths: the format `retry.tsv` already is.

The TypeScript plugin writes the manifest with `tsexport.cjs --tracked files.txt --units-out units.tsv`.
It starts with the project's configuration, discovers tracked `tsconfig*.json` files under the project outside
`node_modules`, and follows project references (WG-7273). It computes each fingerprint from the parsed
configuration at plan time (WG-6761). For each unit the plugin creates the program with the declared compiler, runs the checker only
on the offered files (syntactic, semantic and, if the options declare it, declaration diagnostics of those files, plus the
program-level diagnostics once), and exports the accepted ones. `ts-ingest.sh` drives the stages from the plan instead of from
`plan.txt`'s `PROGRAM` lines and `has_files`.

WG-6761's signature cache goes: with equal-fingerprint units folded in the plan, no unit repeats another's check. I will
remove it unless a capped measurement of a single stage shows it still saves real work.

## C#

A `.csproj` is a unit: root = its directory, files = its compile items (SDK globs expanded, `Compile Include` and
`Remove`), fingerprint = target framework, defines, nullable and language version, analyzer set and package references. A
file included by two projects (linked files, `Directory.Build` shared sources) is owned by the more specific one, and
projects that include no file of the repository are not built. Nothing in the planner changes; only the manifest writer and the
Roslyn driver (which today loads every project) are the provider's side. Rust crates map the same way (root = crate dir,
files = the module tree, fingerprint = edition, features, cfgs).

## Byte-identity

Output of a unit is (a) the export of its accepted files, (b) refusal rows for rejected files, (c) program-level errors.

- (a) The exported records of a file come from the checker's symbol and type data, which does not depend on which other files
  of the program were checked. Files, order of files and ids are as now (same program, same traversal); only the diagnostics
  loop is narrowed.
- (b) Today the refusal rows of a file are the errors of `getPreEmitDiagnostics` attributed to that file. For an offered file
  these are the same calls restricted to that file (`getSyntacticDiagnostics`, `getSemanticDiagnostics`, declaration
  diagnostics when `declaration` is on); the code already filters rows to exported files, so errors in loaded files were
  dropped before and are not computed now. Aliases keep the configuration names in the rows.
- (c) Program-level errors (options, config parse, missing global types) are computed once as now. One real risk: a
  global (file-less) diagnostic that the checker raises lazily while checking a file the unit does not own would no longer
  appear. If the Angular comparison shows such a row, it is a row that belonged to the other file's owner; I would name it and
  the fixture that shows it rather than keep checking those files.

Verification: stage outputs of each unit (`export-N.tsx1`, `*.refused.tsv`, `*.retry.tsv`) from the current pipeline are
compared byte for byte with the new ones on the TypeScript fixtures and, as a capped single-stage run each, on Angular
programs. Per-file checks equal exported plus refused plus rejections that pass to a distinct unit, from the journal
(`ts.check.file` count against `ts.export.file` and the refusal counters).

## Points for the owner

1. The acceptance criterion "per-file checks equal exported plus refused" holds with the fall-through term above: a file one
   unit rejects and a later, differently configured unit accepts is checked twice because the two verdicts can differ. I read
   the criterion that way.
2. Each owning unit still creates its program (parse and bind of everything it loads). The per-unit program cost is outside
   this task; the check, the larger part of the 253 s, is what goes away.

## Second stage: each source file parsed once per process (WG-6772)

A unit's program parses every file it loads, so a file that several units load (the library, the packages every unit imports)
is read and parsed again for each unit: `ts.program` was 66 s over 17 programs. The units run in one process per compiler
(`--unit 0,1,2,...`, in plan order; the driver starts a new process when a unit declares another compiler), and with
`--share-sources` a unit's program takes a file's syntax tree from a registry keyed by file name, exact decoded source,
language version, module and JSX settings, the
implied module format, the JS doc parsing mode and the document registry's key for the compilation settings (the options that
affect a source file or its binding). Two programs under one key get one tree. The registry is the compiler host's
`getSourceFile`; nothing else in the program changes. The counters `ts.source.parsed` and `ts.source.shared` in the journal
show the reuse. The byte comparison of the exports decides whether sharing is safe: the checker binds a tree once, and a
difference in any export would mean a bound tree is not program-independent for that option set, in which case the
registry key has to name the option that differs.

## The export does not depend on check order (WG-6772)

Checking only the files offered to a unit showed that the export of master depended on the order and extent of the checks:
`getSymbolAtLocation` answers a property access (`names.length`) with the declared member or with an instantiated copy of it
(symbol flag `Transient`), according to what the checker had resolved before. The copy has the same name and declaration, and
its instantiation is carried by the TYPE of each node, which was identical in every case compared. The export now writes one
SYM row per name, flags without the Transient bit and declaration, and a symbol without a declaration by identity, so the
rows no longer depend on which files were checked first. `scripts/ts-order-check.sh` exports units with the files checked in
plan order, in reverse order and with every file of the program checked, and requires identical files.

### Known: the printed text of a type depends on check order

After the symbol and node-flag canonicalization the exports of a unit are identical under any order of the checks except in
the TYPE rows: TypeScript fixes the property order of a normalised object-literal type (`{ provide: X; deps?: undefined }`
against `{ deps?: undefined; provide: X }`) when it first meets it, so the text depends on which files were checked first,
and on a program whose files another unit owns, on whether those were checked. For a given unit, scope and plan order the export
is deterministic, and equal to the pipeline before the build-unit model on the programs compared. Making the printed text
independent of the check set is its own task (needed by incremental ingest, which must not depend on what was checked);
`scripts/ts-order-check.sh` reports these rows and is its acceptance test.

### Releasing trees

Which files a unit loads is known only once its program is created, so the last unit that uses a tree cannot be named ahead:
the plan knows each unit's roots, not what module resolution reaches. A tree is therefore released once it has not been used
by the last `--share-window` units (default 2); a released tree is parsed again if a later unit needs it, so the policy changes
the time, never the bytes.

### Request-local reuse (WG-7237)

The driver enables source sharing within a compiler batch. Every request
still reads through the compiler host and participates in input validation.
A changed dependency, a forced fresh source, a missing file or an exception
cannot produce a cache hit. The registry retains at most 6,000 files and
24 Mi UTF-16 code units of source. Tree memory depends on the syntax.
Earlier Angular measurements with the unbounded registry showed an additional
0.7 to 1.4 GB of peak memory. Use `NOEMA_SHARE_SOURCES=0` to disable tree reuse.

Each active unit creates its own program and checker. Diagnostics, refusal
chains, file hashes and per-export identifiers are computed as before.
Type rendering depends on checker identity, type identity and formatting
flags. Only code-unit encoding can cross checker boundaries, keyed by the
exact string. The driver runs `census-both` to check and translate each
export once, then emits both reports, checks the native definitions and
writes the same up-rows. The combined launcher result is in `04-both-N.out`.

Use `NOEMA_COMPUTE=off` with `scripts/ts-ingest.sh` for a comparison with
separate census processes and no compiler computation reuse. Input byte
verification is independent of this setting. See [telemetry](../telemetry.md)
for the counters.
