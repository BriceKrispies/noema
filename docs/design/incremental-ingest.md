# Incremental ingest by construction (WG-7042)

## Selecting repository inputs (WG-7092)

The root `.noemaignore` at the selected Git revision defines the files in scope. Planning, ingestion,
compiler dependency reads and verification use that same selection. Checkout and census read the
stored selection. An uncommitted edit has no effect. Without this file the entire tree is visible.

Write one literal repository-relative path per line. Use a trailing slash for a directory and an
optional leading slash for the root. For example, `docs/` prunes that root directory before walking
it and keeps `lib/docs/` and `docs-old/`. A rule without a trailing slash selects a file. Paths are
case-sensitive and use forward slashes. Blank lines and lines starting with `#` are ignored. The
writer preserves comments, a UTF-8 BOM, LF or CRLF, and a missing final newline.

Only the root policy applies. Unsafe paths, globs, negation and attempts to exclude the policy
itself fail the request. A subtree request under an excluded directory fails explicitly. A compiler
that needs an excluded input sees it as absent. The `exclusions` array reports the active rules.
The root identity still includes the whole Git tree. Edits under ignored directories can therefore
produce a new root while reusing unchanged steps. The `--allow-shallow` option only changes depth
verification for files that remain in scope.

## The flaw

The rejected incremental ingest (PR #3, branch `incremental-git-ingest`) decided what to redo from two change detectors
(`git diff --name-only` for layer 1, the hashes of the files a TypeScript program had already loaded for layer 2) and kept
everything else. Nothing recorded *why* a stored result looked the way it did: which files a glob matched, which module
lookups failed, which `package.json` decided a resolution, which tool produced it. Every finding of its review (new files
never analysed, sibling manifests and `node_modules` unhashed, tool versions in no key, a wedged store after a failure,
case-only renames, a third pipeline, history silently reduced to a head, other plugins' facts deleted, no lock, cost
proportional to the store) follows from that one gap plus a second one: incremental was a *separate* procedure that had to
mirror, by hand, what the full procedure would not have written.

The fix is in the design, not in more detectors:

- There is **one definition**, `ingest(tree, toolchain)`. Incremental is not a procedure; it is a cache in front of the
  steps of that definition.
- Every step's result is stored under a **key that hashes everything the step read**. A step is skipped only when a stored
  result's recorded reads all still hold. A read the step did not report is a bug in that step, and the step interface is
  shaped so that a step cannot read the tree except through recorded reads.
- The result of an ingest is a **root object** committed in the **same transaction** as its content. Nothing else is
  written, nothing is removed, and history is kept.

## The definition

`ingest(T, K)` where

- `T` is a tree: the repository name, the git tree id of the whole tree, the optional subtree path, and the listing of
  the whole tree (path, git mode, git blob id for every file; for every submodule the **gitlink**: path, mode `160000`
  and the pinned commit id, see "Submodules"). For a subtree ingest the whole tree, not the subtree's own
  id, is part of `T`: steps read any file by its full repository path, so an edit outside the subtree can change the
  subtree's result (found by the proof on Noema's history: a subtree whose tree id did not change kept a stale root while
  its checked-contract steps read edited kernel modules outside it). The commit is **not** part of `T`: it only selects
  the tree, and it is recorded in the revision's metadata (author, message) and nowhere in the snapshot. Bytes are git
  blobs read by Noema's own reader (`Noema.Git`, WG-6554): no git process, no working tree, no ref and no `.gitattributes`
  are read, ever. The repository name is the directory name of the root given on the command line (one-way choice 4).
  **A project inside a larger repository** (WG-7063): when the directory given to `ingest` (or `ingest --plan/--verify`)
  is not itself a repository, Noema walks up to the nearest enclosing directory that is one and ingests the given
  directory as a subtree of it, exactly as if `--path <relative path>` had been given on that repository (an explicit
  `--path` is appended below it). The repository name is then the project directory's own name, not the enclosing
  repository's, so source ids (`source:<repo>:<mode>:<blob>:<path>`, path relative to the project), censuses and every
  later stage match what the same tree produced when it was a repository of its own. Only the tree key and root differ
  (`<tree>:<project path>`), as for any subtree. Only committed content is read, as always. A directory with no
  repository above it is refused with "no .git directory".
- `K` is the toolchain: the identity of the ingest executable (the SHA-256 of its bytes, which covers the core, every
  plugin compiled into it and their claimer order), plus the identity of every external tool and external input store a
  step uses (declared by that step and read like any other input, see "The step interface"), plus, for each submodule
  of the tree, the toolchain identity of its own ingest or the fact that it is absent (see "Submodules"). `K` also
  fixes every setting that could make a result depend on the host: case sensitivity of file lookups, path separator, locale, time
  zone, environment variables, memory and wall limits (see "Failures are results only when deterministic").

The value of `ingest(T, K)` is a set of objects: every object reachable from the root of `(T, K)` (below). Two runs of
`ingest(T, K)` give identical object sets whatever the store held before and whichever host ran them. An incremental run
is `ingest(T, K)` evaluated on a store that already holds results of other `(T', K')`: it reuses a stored step result
exactly when the definition would produce that same result.

**The equivalence statement** (checked by `scripts/check-incremental-ingest.py` and the fixture test): for commits `C0`,
`C1` and toolchains `K0`, `K1`, let store A be a fresh store after `ingest(C1, K1)`, and store B a fresh store after
`ingest(C0, K0)` then `ingest(C1, K1)` (the second ingest also run once more after a killed run, and once after the
head was moved back to `C0` and forward again). Then the objects of the ingest closure of B's head (the head, its root,
and everything the root reaches, see "Reachability") equal A's, id for id and content id for content id, with no
exception list; A's ingest-written objects are all in that closure; and B's ingest-written objects are all reachable from
its roots (the `C0` root and its closure stay: history is kept). The two stores' snapshot ids are **not** expected to be
equal, because B keeps `C0`'s history; what is equal is the closure. The snapshot-id statement is the separate one
under "Snapshot ids": fresh stores that ingest two commits with equal trees under the same `K` have equal snapshot ids.
The statement is also checked for `C1 = C0` with `K1 != K0`, for `C1` a revert to `C0`, and for `C1` a different subtree
path of the same commit. For a tree with submodules the statement holds for the submodules' roots as well, with the same
set of submodules present on the host: the closure of the parent's head contains the closure of each child root its
gitlinks name, so "everything the root reaches" includes the submodules (checked on a fixture with a moved pin by
`scripts/check-submodule-ingest.py`, with no exception list).

## Steps and their keys

### The step interface

A step is a deterministic function of what it reads. It reads only through a **trace**:

| Read | What the trace records | How it is checked on reuse |
|---|---|---|
| `blob path` | the git mode and blob id at the full repository path `path` (relative to the repository root, not to the subtree), or `absent`. Symbolic links are never followed: reading a link reads its target text, and resolving it is the step's own recorded reads | the current tree has the same mode and blob id at `path` (or still none) |
| `entries dir` | the SHA-256 of the sorted `(name, kind, mode)` entries directly inside `dir`, or `absent` (answers `directoryExists`, `getDirectories`, `readDirectory` of one level). Blob ids are not part of it, so editing a file's bytes does not change it | the same digest over the current tree |
| `walk prefix filter` | the SHA-256 of the sorted `(path, mode)` of every file under `prefix` that the `filter` (the include and exclude globs, as written) matches. Blob ids are not part of it | the same digest over the current tree |
| `output id` | the content id of an object another step of this ingest produced (a step that consumes another step's result) | the producing step's output has the same content id |
| `ext name digest` | the digest of an external input that is not in the tree: a package from the dependency store, a pinned binary | the same digest is the one the current toolchain supplies |
| `tool name` | the identity of an external tool the step runs | the same identity in the current toolchain |

A failed lookup is a read like any other: probing `src/util.ts` and finding nothing records `blob src/util.ts = absent`, so
adding that file later invalidates the step. A glob is a `walk` read of the directory it walks, with the filter, so adding
a matching file invalidates exactly the steps whose globs match it. Every read names a full repository path: the subtree
path of a subtree ingest is a prefix inside the repository, so a step that reads outside the subtree (a `tsconfig` or
`package.json` above it, a sibling package) reads the repository's tree, and only those reads, not the whole tree's
digest, decide reuse.

**Why a recorded trace is enough.** A step is a deterministic function of what it reads, so replaying it on any tree that
agrees with every recorded read performs the same reads in the same order (the next read is a function of the earlier
values) and produces the same result. The set of reads therefore has to be complete, which the interface enforces rather
than hopes for:

- A step runs against a **host** that answers reads from the tree and the toolchain only (the tree listing and git blobs,
  the dependency store, the pinned tools) and records every answer. Nothing else is reachable: no working tree, no
  environment variable, no clock, no network, no absolute host path. A host is case sensitive and uses `/` on every
  platform; a path that would need case folding is a miss. Host settings of this kind are part of `K`.
- A tool that cannot be run against such a host (it opens files itself) runs in a sandbox whose file system is a read-only
  projection of only the tree and the declared external inputs, and the sandbox reports every open and every failed open.
  A tool that can do neither is **uncacheable**: its step always runs, and a step that has no identity-stable trace never
  claims reuse. Uncacheable is correct but not incremental, and it is listed in `noema ingest --plan` so the cost is
  visible.
- The check for an unreported read is mechanical: `noema ingest --replay-check` re-runs a sample of steps against a tree
  reduced to exactly the step's recorded reads and compares the outputs byte for byte; a difference names the step and the
  unreported read. The equivalence script runs it on every fixture step.

A step has an **identity** (step name, toolchain identity, the full repository path of the subject, its mode and blob id)
and a **trace** (the reads in order, with their recorded values). Its stored result, the **step record**, is

```
ingest.step:<sha256(identity)>:<sha256(trace)>  =  { name, tool, path, blob, reads, outputs, level, reason }
```

where `outputs` lists every object the step produced as `(id, content id)`. The key is therefore a hash of everything the
step read: the subject (path and blob), the tool, and every other read with its value.

**Failures are results only when deterministic.** A step may end in a refusal that is a function of its trace (a parse
error, a type error, an unresolved module, a writer that differs from the blob, a source the format cannot hold): that is
its result, recorded as `bytes` with the reason, and cached. A failure that is not a function of the trace (out of memory,
the wall limit, a crashed or missing tool, a full disk, an interrupted read) is **not** a result. It aborts the ingest,
which commits nothing, so a transient fault is never kept by a later incremental run and never differs from a full run on
a larger machine. The limits themselves are part of `K` only as a ceiling a deterministic step never reaches; a step that
needs more than the ceiling aborts the ingest rather than recording a refusal.

**Reuse.** For a step identity, the candidates are the step records of the same identity in the previous head root of the
same repository and subtree. A candidate is reused when every read in its trace still holds against the current tree and
toolchain, and every output it lists is still stored (with the recorded content id and with every object its kernel
dependencies name). Otherwise the step runs. Reuse never needs the step's own bytes or the store beyond the candidates, and
a reused step contributes exactly the record and outputs a fresh run would have produced, because the step is a function of
its trace. Candidates are looked up in the previous head only: a revert to an older commit reuses nothing from the old root
and runs its steps again (a cost, never a difference; looking up older roots by identity is a later cost improvement).
Steps are validated and run in dependency order (a step that reads `output` of another goes after it), and a step that
reads an `output` is validated against the content id the producer has in **this** run, whether the producer was reused or
rerun.

**Outputs are checked against the run, not the store.** A step that validates its output (a writer reproducing the blob)
does so against a snapshot made of the trusted genesis objects and this run's outputs only, never against whatever else the
store holds, so a result never depends on the store's history. The same holds for a step's decision to "keep" an earlier
level or object: nothing a step does may branch on what the store holds beyond its reused candidate. (The code today
branches on the head snapshot in `formatObjects` and `elaborateSources`; both are changed to this rule.)

**Output conflicts are decided on the run's whole output set, in canonical order.** After every step has a result, the
run's outputs are merged in canonical order (full path, then step name). An id produced by two steps must have the same
content id; if not, both steps' files are held at `bytes` with the reason `conflicting output <id>`, in a full and in an
incremental run alike. An id already stored with different content is handled by "Other plugins' objects" below. Neither
decision depends on which step ran and which was reused, or on the order they finished in.

**One level per file.** A file's level and reason are the highest level any of its steps reached, with ties broken in the
fixed order claim, format, elaborator, taken from the step results of this run, never from a stored census. When the
file is above bytes, the reason also lists, in canonical order, the reason of every step of the file that refused (a
check at a deeper level then says why the deeper step did not reach it).

**Ordering.** The root lists step records, and the census lists entries, in canonical order (full path, then step name),
never in the order steps ran or finished, so parallel execution and reuse cannot change an id.

### The steps of the core ingest (implemented, WG-7042)

| Step | Unit | Key (identity; trace) | Output |
|---|---|---|---|
| list | the (sub)tree | the git tree id of the (sub)tree and its path (git's own content address) | the listing (not stored; recomputed from the tree objects, O(tree)) |
| source | file | `(repo, mode, blob, path)`, the path relative to the subtree | `source:<repo>:<mode>:<blob>:<path>`: path, mode, blob, SHA-256, bytes. No commit (see "Snapshot ids"). The content is a function of the id (the blob id fixes the bytes), so no toolchain can store different content under it |
| claim | file | the full repository path (subtree path joined to the file path, the form elaborators already use) and the claimer set, which is part of `K` | the file's level and reason when no step claims it. Claims are decided from the full path alone (the contract changes from path and bytes; no claimer used the bytes). Format and elaborator claims are decided the same way, from the same full path |
| format `F` (tsv, JSON source, Noema language `.nl`) | file | `(F, K, full path, mode, blob)`; no other read | the format's types and the file's typed model; level `syntax`, or `bytes` with the reason. Model objects are named by the blob's SHA-256, which fixes the content for one `K` |
| elaborator `E` (Lean checked contracts, Lean audit fixture, Noema-language diagnostic fixture, configuration oracle, capability documents) | file | `(E, K, full path, mode, blob)`; every `blob` read of its declared inputs and of what it resolves, every `entries`/`walk` it uses, every `output` of another step it consumes | the elaborator's objects; its level and reason, or `bytes` with the reason. A compiler input that differs from git (`checkInputs`) is a recorded refusal that is a function of the reads |
| census | the (sub)tree | content-addressed: `census:<repo>:<sha256 of its encoding>` | each file's and each gitlink's path, source, level, reason, and the tree key (the whole tree's git tree id, with the subtree path). Entries are in git tree order, levels come from this run's step results. A gitlink's source is its gitlink record (see "Submodules"), its level `bytes` (ingested below it) or `reference` (a gap) |
| root | `(T, K)` | `ingest.root:<repo>:<tree key>:<sha256 of the executable>`; the tree key is the git tree id of the whole tree, with `:<subtree path>` for a subtree | the tree key, census, tool and the list of step records. It names no commit |
| head | repository and subtree | `ingest.head:<repo>[:<path>]` | the root of the last ingest. It is rewritten to name the root on every ingest, including an ingest whose root already exists |
| tool | `K` | `ingest.tool:<sha256 of the executable>` | the executable digest, the Lean version, and the digests of the host settings that `K` fixes |

Layer 3 for these units is what their elaborators produce (Lean checked contracts reach `meaning`); a unit that does not
reach a layer is held at the level it reached with its reason, which is the named refusal VISION asks for.

### The steps of the other pipelines (keys stated; moving them into `noema ingest` is follow-up work)

Today several languages are ingested by separate commands driven by scripts (survey in WG-7042). Each becomes steps of
`noema ingest` with the interface above, so it inherits the cache, the root and the lock instead of re-implementing them.
The keys each step must have, and the reads its tool must report through the trace:

| Pipeline today | Step and unit | Identity | Reads the trace must hold |
|---|---|---|---|
| `noema-syntax commit` (tree-sitter layer 1, every grammar) | syntax tree per file | grammar name, exporter identity (binary digest; grammar pins of `plugins/syntax/grammars.json` are inside it), kinds table digest, path, blob | none besides the subject. The exporter reads one blob |
| `noema-ts` export, `query-l2`, `project-commit` (TypeScript layer 2 and facts) | build unit (WG-6772 plan) | unit id, its tsconfig chain digests, compiler identity (resolved `typescript` package digest, from the declared toolchain WG-6726), node identity, Noema plugin identity | every file the compiler host read or probed (`fileExists` and `readFile` as `blob`, `directoryExists` and `getDirectories` as `entries`, `realpath` as the `blob` reads of each link it follows), including failed module lookups (`failedLookupLocations`) and `getMissingFilePaths`, the include and exclude globs as `walk` reads, every `package.json`, `.npmrc`, `pnpm-workspace.yaml`, `.yarnrc.yml`, lockfile and `patches/` file read. `node_modules` is not in the tree: packages are read as `ext` inputs from a content-addressed dependency store filled from the lockfile's integrity digests (one-way choice 11), with no install scripts run; a package the lockfile does not name is an `absent` lookup. The host is served from the tree and that store through the trace, never from a checkout or an installed `node_modules`, and is case sensitive on every platform |
| `noema-ts census`, `js-census` (TypeScript layer 3) | build unit | the layer-2 step key and the translator identity | the layer-2 outputs, as `output` reads (by content id), and the translator identity as a `tool` read |
| `noema-python` (layer 2 and facts) | file, with the corpus module set | interpreter digest (pinned SHA-256), exporter format version, path, blob | every module the interpreter resolved or failed to resolve (the `sys.path` probes, each as `blob` or `entries`), the `walk` of the corpus, the interpreter's standard library and any site packages as `ext` inputs by digest |
| `noema-csharp` (Roslyn, layer 2 and facts) | project (`.csproj`) | Roslyn identity (4.11.0 package digest), dotnet SDK digest, project path and blob | the project file chain (`Directory.Build.props`, imports), every source the compile included (`walk` of the default globs), every NuGet package read (`ext`, by digest from the project's lock file or a declared feed snapshot) |
| `noema-rust-store`, `noema-rust-mir`, `noema-rust-graph` | crate | rustc driver identity (the nightly pin and its binary digest), MIR format version, crate root | `Cargo.toml`, `Cargo.lock`, `build.rs` outputs, every source file rustc read (its dep-info), every dependency crate read |
| `noema` Lean index (`lean.ingestModule`) | module | Lean version and toolchain digest, module name, path, blob | the `.olean`/source of every import, the `lean-toolchain` and `lake-manifest.json` blobs |
| `plugins/lean/ingest_project.py` (Lean project index, driven by Lake and `git ls-tree` today) | module | as the row above | the same reads; it is replaced by the `noema` Lean index step and the script is removed, not kept beside it |
| `noema-nyn-syntax` | root directory | nyn syntax tool identity, root | the `walk` of the root, each file read |
| SQL and settings facts (`facts.sh`) | fact file | SQLite identity (binary digest), script digests | `corpus/db/schema.sql`, the `walk` of the files `links.sh` searches, each file read |
| Ghidra | binary | Ghidra and JDK digests (`plugins/ghidra/pins.json`) | the PE and map files. These are not repository files; the step reads them as declared external inputs by digest |

The objects these pipelines write today are mostly named by path or name (`syn.file:<repo>:<path>`, `ts.project.file:`,
`csharp.type:`), which cannot be shared by two commits that differ at that path. Inside `noema ingest` each such output is
named under its step key (or by its content), so history can hold both. This is plugin territory and is listed under
"Follow-up".

## Submodules (WG-7309)

A tree entry of mode `160000` is a **gitlink**: a pointer to a commit of another repository. It is part of the tree (the
parent's git tree id includes it), so an ingest that dropped it could not reproduce the tree. `noema ingest` stores it
exactly and ingests the submodule it points to, with no flag and no refusal.

- **Census entry.** The census of the parent lists the gitlink at its path. Its source is a *gitlink record*
  (`ingest.gitlink:<repo>:160000:<commit>:<path>:<child root>`, type `ingest.Gitlink`): path, mode `160000`, the pinned
  commit, and the root of the submodule's ingest (empty for a gap). `noema census` shows these three as the entry's
  `gitlink` object. `.gitmodules` stays an ordinary ingested file, read by the data plugin's `gitconfig` format (also `.gitconfig`): a
  line-preserving source model (indentation, spacing around `=`, quotes, comments, line endings) with an independent
  reference decoder, so checkout writes it back exactly. Syntax it cannot reproduce (continuations, unknown escapes, a
  BOM, a bare CR) is refused by name.
- **Available submodule (owner decision D2).** A submodule whose pinned commit is readable on the machine is ingested
  automatically and recursively: `ingest(T_child, K_child)` where `T_child` is the submodule's tree at the pinned
  commit, named after its directory, with its own ignore policy (its own root `.noemaignore`), census, steps and root.
  The gitlink record names that root and reachability follows it. Content addressing gives the rest: two parents that
  pin the same commit under the same directory name share one child root; moving a pin reruns only the new child
  tree's steps whose reads changed (the previous child root, found through the previous parent census, is the
  candidate list), plus the parent's census and root; nested submodules are the same step one level down.
  Where a commit is read from: the submodule's own repository at `<root>/<path>`, else git's store for it at
  `<git dir>/modules/<path>`; committed objects only, read by `Noema.Git`, no git process. A store that names a
  submodule differently from its path is not found there, so the submodule is a gap unless its working directory holds
  the repository.
- **Unavailable submodule (owner decision D1).** A submodule whose commit is not readable locally is a **named gap**,
  and the ingest succeeds. The gitlink record is stored exactly with an empty child; the census entry's level is
  `reference` (below `bytes`) and its reason is `submodule pinned at <sha>: commit <sha> not present locally`;
  `noema ingest ROOT --verify --depth bytes` lists it in `belowDepth` and reports no other problem. A step that reads
  a path under a gap fails by name (`'<path>' lies in submodule '<gitlink>' at commit <sha>, which is not present
  locally`) and the ingest commits nothing: the step needs bytes that do not exist, and a step that silently saw the
  path as absent would mis-analyse. A path excluded by `.noemaignore` is absent to a step; a gap is not. A walk lists
  the files that are present and cannot list a gap's; which submodules are absent is part of `K`, so its result stays a
  function of the tree and `K`.
- **Reads through a gitlink.** The step view of a tree lists its own files and, at their full paths below each gitlink,
  the files of every available submodule (so a path dependency into a submodule resolves). A read of such a path
  records the pin of every gitlink above it, then the file: `blob <gitlink path> 160000 <commit>` and
  `blob <path> <mode> <blob>`; that is the (child commit, path, blob) of the trace. The trace therefore holds exactly
  when the pin and the file are unchanged, and the equivalence statement needs nothing new. A walk records the paths
  and modes of the files under its prefix, submodule files included, as for any directory.
- **`K`.** For each gitlink the parent's `K` gets one line: `submodule <path> <K of the child ingest>`, or
  `submodule <path> absent`. So a submodule becoming present, or its toolchain identity changing, makes another parent
  root instead of rewriting a stored one (a root's census never changes in place). The pin is not in `K`: it is in the
  tree, and in the traces of the steps that read through it.
- **Checkout.** `noema checkout` writes a gitlink as a pointer: an empty directory at its path, with its path, mode
  `160000` and pinned commit in the receipt's `gitlinks`, which is how the parent's tree id is reproduced (the files, and
  `git update-index --cacheinfo 160000,<commit>,<path>` for each gitlink, give the parent's tree). With `--submodules`
  (`submodules: true`) each ingested child is also printed below its gitlink from its own root, recursively, byte for
  byte as git's checkout of the pinned commit. A gap stays an empty directory.
- **Verification.** `--verify` compares the census with the tree's files and gitlinks (path, mode, blob or pinned
  commit), checks each gitlink record, and lists in `submodules` every submodule with its pin, root or gap. For each
  ingested child it checks the stored census and steps and reports the child's entries below the requested depth
  (nested gaps included) in `belowDepth`, at their full paths; the exact-writer requirement of `--depth meaning` is not
  evaluated for a child's files. `--inventory` refuses a tree with a submodule by name: its rows describe sources, and a
  gitlink has none.
- **Not covered.** Ownership graphs (`NoemaShell.Ownership`) refuse a census that has a gitlink; the Lean catalog skips a
  gitlink. Submodule names that differ from their paths in `.gitmodules` are not read.

## One code path

- A full ingest is `ingest(T, K)` on a store whose head has no root for this repository: every step's candidate list is
  empty, so every step runs. An incremental ingest is the same call with a previous root. There is no flag, mode or script
  that selects one or the other.
- `scripts/ingest-git.sh --full` is not introduced. The proof script (`scripts/check-incremental-ingest.py`) calls
  `noema ingest` only.
- The separate pipelines above are moved into `noema ingest` as steps (follow-up); until then they are not incremental, and
  nothing in them pretends to be.

## Objects, roots and garbage

- **Root.** `ingest.root:<repo>:<tree key>:<sha256 of the executable>` names the tree key, the census, the tool and every
  step record. It names no commit: the commit that selected the tree is in the revision's metadata only (message
  `ingest <repo> at <commit>`), and `noema checkout C0` and `noema census --commit C0` resolve `C0` to its tree with the git
  reader and then look the root up by tree key.
- **Head.** `ingest.head:<repo>[:<path>]` names the root of the last ingest. It is written in the same transaction as the
  root and all content, so the store is always either before or after a complete ingest: there is no side file, no
  `ingest.head` outside the store, and no state in which a census was removed but the head not moved. An ingest whose root
  is already stored and intact (its census, sources, step records and step outputs, with their recorded content ids,
  all still stored; the same tree and toolchain again, or a revert to an older tree) writes nothing but the head: it
  rewrites the head to name that root, so the head always names the root of the last requested ingest. A root
  something was removed under runs again: its intact steps are reused and the rest restored. An ingest whose
  head already names the root changes nothing and commits nothing. The head is the only object an ingest rewrites in
  place; it is the only id passed as an authorized change, together with the ids "Other plugins' objects" allows.
- **History is kept.** Every root stays. Ingesting `C1` after `C0` adds `C1`'s root and moves the head; `C0` stays
  checkable and printable. Ingesting the same tree with another toolchain adds a second root (the executable digest is part
  of its id), so no root is ever replaced.
- **Garbage** is whatever no root reaches. The ingest never writes an object no root reaches (every output is listed by a
  step record, every step record by the root, every source and the census by the root's census), so an ingest makes no
  garbage. Garbage appears only when roots are dropped on purpose; collecting it is a mark from the remaining roots
  (`noema ingest --ids roots` lists the marked set). The ingest never removes an object, so it never deletes another
  plugin's objects. "Ingest-written" means ids with the prefixes `ingest.`, `source:` and `census:`, and the outputs that
  step records list; objects of other plugins in the same store are outside the closure and outside every garbage check.
- **Reachability** follows: head to root; root to census, tool and step records; census to sources (a gitlink record is
  the source of a gitlink entry); gitlink record to the root of the submodule's ingest, when it has one (root, census,
  gitlink, child root, and so on down nested submodules); step record to outputs; any object to its kernel dependencies
  (`SemObject.deps`, which reach the types of values).
- **Old-layout objects.** Existing stores hold `source:` and `census:` objects with a `commit` field. Reading that layout
  as legacy needs a legacy object kind in the kernel's object model (decoding it into the new structure would change its
  content id, which the store checks on read). That is not done: a store with old-layout objects no longer opens, and is
  re-made by ingesting again, since an ingest store is derived data (one-way choice 15).

## Snapshot ids

- The source object loses its `commit` field. A source is named and filled by `(repo, mode, blob, path)` and its bytes, so
  an unchanged file is the same object, with the same content, at every commit.
- The census loses its commit: its second field holds the tree key (the whole tree's git tree id, with `:path` for a subtree), and it is
  named by its own content hash. The root is keyed by the tree key and holds no commit. Equal trees ingested with the same
  toolchain therefore give the same census, the same step records, the same root and the same head, so **a fresh store
  that ingested commit `A` and a fresh store that ingested commit `B` with an equal tree have the same snapshot id** (the
  snapshot id is a function of the entries' ids and content ids, `Noema.Graph.Hash.snapshotId`; the revisions differ in
  message and parents, which are outside it). The fixture test checks this with two commits of one tree.
- The repository name stays in the source, census and root identities (one-way choice 4).

## Correctness

- **Lock.** `noema ingest` takes an exclusive OS lock on `<db>.ingest.lock` (`IO.FS.Handle.tryLock`) for the whole run,
  named from the canonical path of the database (resolved to an absolute path, links followed, lower-cased where the file
  system is case insensitive, so two spellings of one file take one lock), and refuses with a named error when another
  ingest holds it. The OS releases the lock when the process dies, so a killed run never leaves a stale lock. The lock
  stops two ingests only. Any other writer (a plugin command, another ingest on a copy) is stopped by the store's own
  check: `Store.appendCommit` refuses a commit prepared on a base that moved (revision count, clock, branch heads). All
  reuse validation (candidates stored, outputs stored, no conflicting id) is made on the base snapshot the commit is
  prepared on, so it holds exactly when the commit is accepted. A refused commit is reported as a named conflict and
  commits nothing; the caller re-runs, and the re-run re-reads the head and validates again.
- **A killed run** commits nothing (one transaction, SQLite's atomic commit). The re-run sees the old head and converges
  to the same objects. Tested by killing a run at a step boundary, mid-step and during the commit, and re-running. Work
  done by steps before the kill is lost with it (one-way choice 12 states the alternative).
- **Failure.** A step whose failure is a function of its trace is recorded as its file's level and reason (`bytes,
  <reason>`), the same in a full and an incremental run. Every other failure (see "Failures are results only when
  deterministic") and any failure of the ingest itself (git read, store, a tool that cannot be run) commits nothing.
- **Case-only renames.** Nothing reads the working tree, so `Foo.ts` → `foo.ts` is a different path in the tree, a different
  source and step identity, and the old file's records stay only in the old root. Case-insensitive file systems play no
  part: hosts are case sensitive on every platform, store ids compare as bytes, and the lock name is the only place a file
  system's case rules matter. `noema checkout` refuses a census whose paths collide case-insensitively, since it cannot
  write them, and does so on every platform so a result never depends on the host.
- **Line endings and filters.** Blobs are git's stored bytes; `.gitattributes` and checkout filters play no part.
- **Non-ASCII paths** are git tree entries, read without quoting, and compared as bytes.
- **The git repository changing during a run.** The run reads objects by id from a fixed tree id. If a repack or prune
  removes an object it needs, the read fails and the ingest commits nothing (an environmental failure, not a result).
- **Other plugins' objects** are never removed. An output id that is already stored with different content is overwritten
  only when the stored object is listed in a step record of the repository's previous head root (it is ingest-owned and
  this toolchain supersedes it, for example fixed-name format types after a plugin change); the older root's step record
  still lists the old content id, so `noema ingest --verify` of that older root reports it as stale instead of silently
  using it. Any other id stored with different content (a fact or object another plugin committed) is a refusal: the file
  is held at `bytes` with the reason `output <id> is stored by another producer`, in a full and an incremental run alike,
  and the stored object is left alone. Ids built from the step key or from content never collide, so for them the refusal
  cannot happen. Plugins that name outputs by input rather than by content are listed under "Follow-up".

## Checkout publication (WG-7196)

`noema checkout TREE DIR` resolves a unique root, checks its toolchain and
projects every writer before publication. The exact tree key takes precedence
over a subtree with the same prefix. With `--root REPO [--path P]` the first
argument is a revision. The `--writers-only` flag remains valid. Every checkout
requires writers, including when the flag is absent.

For a release projection use
`noema checkout TREE DIR --selection FILE --selection-sha256 HEX`. The
caller must obtain HEX independently from the authority that approved the
complete input set. It is the lowercase SHA-256 of the exact UTF-8 file.
Hashing a file supplied by the renderer would give no assurance of completeness.
The corresponding `checkout.print` arguments are `selection` (JSON text) and
`selectionSha256`. This path takes an exact stored tree key and no Git root.

The object has exactly `snapshot`, `root`, `rootContent`, `toolHashes` and
`entries`. Copy the first four values from a verified generation inventory.
The first tool hash identifies the running reader. Each further element
is a lowercase SHA-256 digest or the literal `absent` for a missing worker.
For each required entry keep exactly `path`, `mode`, `gitBlob`, `sha256` and
`writer`, then add `step` containing the ID of the step for that writer.
For an independent writer use a null `step` and a receipt binding its declared
input identities to this root and subject. Missing or stale receipts fail
before publication. The pin covers these fields and
every entry. The full inventory is never passed to the renderer. The selected
root and reader are checked against the current snapshot. Only selected
steps and declared outputs are projected. The receipt identifies the
`sourceTree` and `selectionSha256` separately. It makes no full-tree claim.

Each database-backed selection opens a fresh SQLite read-only transaction,
including after writes in the same RPC session. It checks the main branch
head and reconstructs the ordered object ID and content ID listing from
revision edits. That listing must hash to the pinned snapshot. Checking it
requires the ID metadata for the snapshot. The only object rows fetched
are the selected root, tool, steps and declared outputs, or scoped inputs
and receipts for independent writers. Each row must decode canonically
with the expected content ID and kind. The transaction closes before
publication. The pin identifies the head observed in that transaction.
Another process can advance the branch before publication. Selected reads
never create or migrate a database and leave any ordinary RPC session's
cached state unchanged. Use `integrity` for a full store check.

Each directory uses one set of collision keys for both raw and NFC-normalized
spellings after full case folding. A match across the two forms also rejects
different names. Checkout preserves the supplied spelling in the output.

The destination must have an existing local parent with no symlinks or
reparse points. It may be absent or an empty directory. A fresh sibling
holds the entire output until the publisher reopens each regular file,
compares its bytes and checks the entry count. POSIX probes a new destination
basename inside that sibling to detect filesystem normalization and verifies
0644 or 0755 by descriptor. Windows refuses executable mode and reports
`modesCertified: false` for ordinary files. Require `--certify-modes`
(`certifyModes` in RPC) to refuse any uncertified checkout. Publication is
a same-parent rename. On Windows the empty destination placeholder has to
be removed before rename, so readers can observe absence during replacement.
Use a private parent. Other processes with the same write authority can
change output after verification. This protocol does not provide crash
durability or process isolation.

## Cost

| Work | Full | Incremental |
|---|---|---|
| Tree listing (git trees) | O(tree) | O(tree): the trees are read, not the blobs |
| Blob reads, source objects | every file | changed files only |
| Steps | every claimed file | steps whose reads changed |
| Trace validation | none | O(sum of the reused steps' reads); each distinct `entries`, `walk` and `blob` answer is computed once per run and shared by every step that reads it, and holds names and modes only, so a byte edit inside a walked directory invalidates the step that reads the file, not every step that walks the directory |
| External input identity (tools, dependency store) | hashed once per run | hashed once per run, memoized by content digest, never by modification time |
| Census, root | O(tree) entries | O(tree) entries (data, no work per entry) |
| Store open and commit | O(store) | O(store): `openServer` loads the store and `appendCommit` diffs full snapshot listings |

Two costs are not proportional to the change. The last row is the store layer's (WG-6473 lazy store, edits by delta), not
the ingest's. The second is a rebuilt ingest executable: `K` contains its digest, so a new build re-runs every step until
the finer-grained tool identity of "Follow-up" lands. This is the safe direction (never a difference) and is stated so the
fixture and the measured numbers include a same-toolchain pair. The run keeps every step's outputs in memory until the one
commit, so memory is O(output of the run), which is O(change) for an incremental run. Measured numbers are in "Proof".

## One-way choices

| # | Choice | Options | Recommendation | Status |
|---|---|---|---|---|
| 1 | Source object without `commit` | (a) drop the field; (b) keep it and make full ingest stamp the first commit (impossible to know) | (a) | Taken: implied by the task ("commit out of the source object"). It changes a stored layout, so the legacy decoder stays (see "Old-layout objects") |
| 2 | Census named by content, field 2 holds the tree key | (a) content hash; (b) `census:<repo>:<git tree id>:<tool>` | (a): equal content, equal id, nothing to keep in step with | Taken: implied ("equal trees give equal snapshot ids") |
| 3 | Root, head, step and tool records as typed values (`ingest.Root`, `ingest.Head`, `ingest.Step`, `ingest.Tool`) | (a) values of ADT types stored as objects; (b) new `SemObject` kinds | (a): no kernel change, readable by any value tool | Taken: implied ("head is a census root", "step outputs stored under keys"); no kernel edit. The type declarations are persistent, so they are one-way once stored: owner to confirm the field lists |
| 4 | Repository name in source, census and root ids | (a) keep the directory name of the given root; (b) an explicit name in the repository's own configuration or a `--repo` flag; (c) drop it, so the same tree in two repositories shares objects | (b) with (a) as the default: the directory name is not an identity (a worktree named `wg-7042` gets another name than its main checkout, and two unrelated repositories in directories of one name share ids and a head); (c) changes every id plugins build from `sourceId` | Owner decided 2026-12-15: (b), an explicit name in the repository's configuration or `--repo`, with the directory name as the default (follow-up task) |
| 5 | Root ids include the executable digest | (a) one root per `(tree, toolchain)`; (b) one root per tree, replaced | (a): nothing is ever replaced, so no garbage and no lost history | Taken (follows from "history is kept") |
| 6 | Claims decided from the full repository path alone | (a) path only; (b) path and bytes (needs every blob read for the census) | (a) | Taken: changes the plugin contract; no claimer used bytes. One-way for plugins |
| 7 | `SourceInputs` reads through a trace (`blob`, `entries`, `walk`, `output`, `ext`, `tool`), no raw path array | — | required by the step interface | Taken: plugin contract |
| 8 | Command line: `noema ingest --ids all\|closure\|roots` (content id and id of every object beyond the trusted foundation, of what the heads reach, of what every root reaches); `--replay-check`; `--root REPO` for `noema checkout` and `noema census` to name a revision (otherwise they take a tree key) | flags of `noema ingest` or a separate command | flags of `noema ingest` | Taken (small, additive); `--replay-check` not built yet |
| 9 | Store layout | unchanged: the ingest uses ordinary objects and one transaction | — | No change |
| 10 | Root names the tree, not the commit | (a) root keyed by tree key, commit only in revision metadata; (b) root keyed by commit, so equal trees give different snapshots; (c) commit in a separate `ingest.at:<repo>:<commit>` object | (a): the only option under which equal trees give equal snapshot ids with the head in the snapshot; (c) adds an object per commit that again differs between equal trees | Taken: required by "equal trees give equal snapshot ids"; the commit is then not queryable from the snapshot, only from revision history |
| 11 | Where a build gets dependencies that are not in the tree (`node_modules`, NuGet, site packages) | (a) tree only, no dependencies, so imports of packages are absent lookups; (b) a content-addressed dependency store filled from the lockfile's integrity digests, read as `ext` inputs, install scripts never run; (c) an installed directory hashed as a whole | (b): keys are exact, results do not depend on a machine's install state, and a lockfile edit invalidates exactly the affected units; (a) loses types; (c) hashes gigabytes per run and depends on install history | Owner decided 2026-12-15: (b), a content-addressed dependency store filled from the lockfile's integrity digests (follow-up task) |
| 12 | One transaction per ingest or checkpoints | (a) one transaction: a killed run loses all step work; (b) checkpoint transactions that commit finished step records under a pending root that the final root supersedes | (a) now: it is the simplest statement of "nothing is half-ingested"; (b) when a single ingest's work is large enough that losing it is a cost, because pending step records are reachable from a root and so make no garbage | Owner decided 2026-12-15: (a), one transaction; checkpoints only when an ingest is large enough that losing it costs real time |
| 13 | A failure that is not a function of the trace aborts the ingest instead of being recorded | (a) abort; (b) record as `bytes` with the reason | (a): (b) makes an incremental run keep a transient fault a full run would not have | Taken: follows from "incremental equals full" |
| 14 | A refusal when another producer stored a different object under an output id | (a) refuse the file; (b) overwrite; (c) abort the ingest | (a): never deletes or rewrites another plugin's facts | Taken: follows from "no deletion of other plugins' facts" |
| 15 | Stores with the old source and census layout | (a) re-made by ingesting again (the old layout no longer decodes); (b) a legacy object kind in the kernel object model, decoded and never written | (a): ingest stores are derived from git; (b) is a kernel change for data that can be regenerated | Owner confirmed 2026-12-15: (a), old stores are re-made by ingesting again |

Existing stores keep their old source and census objects (see "Old-layout objects"); an ingest store is derived data and is
re-made by ingesting again. This is part of choice 1.

## Implementation status (WG-7042)

Implemented in `Noema/Ingest/Steps.lean` (records, ids, `holds`, `closure`) and `NoemaShell/Repo.lean` (`ingest.run`):
the single code path; step records for formats and elaborators with `blob` reads (mode and blob id, absent recorded) and
`walk` reads (filter `**`, every file under a prefix, paths and modes only); reuse from the previous head root with every
read and every output (content id and kernel dependencies) checked; writers checked against the trusted foundation and the
step's own outputs; outputs merged in canonical order with conflicting and foreign ids refused per file; one level per
file; the content-addressed census; the root keyed by tree key and executable digest; the head rewritten in the same
transaction; the OS lock (`NoemaShell/Shell.lean`, `withIngestLock`); `noema ingest --ids all|closure|roots`; status,
verification (including stale step outputs) and checkout by tree key, or by revision with `--root`; case collisions refused
by checkout. Claims, formats and elaborators decide from the full repository path. `SourceInputs` offers `list` (a `walk`
with filter `**`) and `bytes` (a `blob` read); every elaborator has a name.

Specified here and not yet built, each with its first user: the `entries`, `output`, `ext` and `tool` reads and walk
filters other than `**` (the TypeScript and other pipelines below); `--replay-check`; recording host settings in the tool
object (it holds the executable digest and the Lean version); uncacheable steps in `--plan`.

Known gaps in the elaborators of `noema`, recorded rather than hidden:
- The Lean checked-contract and audit-fixture elaborators run a worker process (the same executable) that loads compiled
  modules from the build's `lib/lean`. Those files are not traced reads; the cache relies on their being the build the
  executable came from (the elaborator also refuses unless the git sources equal the linked sources). Making them `ext`
  reads by digest closes this.
- Those workers report any non-zero exit as a refusal. The contract is that a deterministic refusal is an `.error`
  result and a transient failure is an exception (which aborts the ingest); the workers do not yet tell the two apart.

## Follow-up (Workgraph tasks)

- WG-7043: TypeScript layer 2 and facts as traced steps (compiler host through the trace, dependency store).
- WG-7044: the tree-sitter layer 1 (`noema-syntax commit`) as a traced step.
- WG-7045: the Python, C#, Rust, Lean index, nyn, SQL/settings and Ghidra pipelines as traced steps.
- WG-7046: `--replay-check`, host settings in the tool record, `ext` reads for the Lean workers' compiled modules and a
  transient-versus-refusal exit contract for worker processes.
- WG-7047: cost proportional to the change (lazy store reads and commits by delta in ingest, per-plugin tool identity).
- Candidate lookup in older roots by step identity, so a revert reuses the older root's steps (part of WG-7047).

## Proof

Two checks state the equivalence: `full(C1)` equals `full(C0)` followed by `incremental(C0 -> C1)`, compared id for id
and content id for content id (`noema ingest --ids all,closure,roots`), with no exception list.

- `scripts/check-incremental-ingest.py`, a coordinator check on Noema's own history (not part of the test run). Six
  commit pairs, consecutive and spanning: a TypeScript plugin change; renames across directories, a deleted file, new
  files and a `lakefile.lean` edit on the whole tree; an edit to `Noema/Core/Syntax.lean` and `Num.lean` outside the
  ingested subtree `Noema/Lib`, which its checked-contract steps read; an edit to `Noema/Graph/Object.lean`; a span of 3
  commits with deletions; a span of 12 first-parent commits with manifest changes. Each pair is ingested on the subtree
  that holds its change, and one pair on the whole tree, so the check fits its time budget; the pair list states the
  subtree of each. On the first pair it also kills the incremental run part way (the store is unchanged, and the re-run
  converges) and changes the toolchain (a copy of the executable with a different digest: every step runs again and the
  result equals a full run with it). It prints wall time and peak memory, from a Job Object capped at 6 GiB, of full
  and incremental per pair; the results are recorded on WG-7042.
- `scripts/check-submodule-ingest.py`, a coordinator check on a generated fixture (WG-7309): a superproject with three
  gitlinks (one initialised, one uninitialised, one initialised whose child has a submodule of its own). It checks the
  census entries and child roots, the named gap and `--verify --depth bytes`, checkout by tree id (pointers and
  `--submodules`), a child shared by two parents, a moved pin (only that child's changed step runs) and the equivalence
  statement above on the fixture with no exception list.
- `NoemaTests/IngestTest.lean` (`noema-ingest-test`, in `scripts/test.sh`), a fixture repository with an edited file, a
  new file, a deleted file, a move across directories, a case-only rename, a non-ASCII path and a file an elaborator
  lists; it checks the same equivalence, that only the changed file's step runs, that the same commit again writes
  nothing, that moving the head back and forth keeps the closure, and that a commit with an equal tree gives the same
  store.

Not covered yet, with the work that brings them: the TypeScript and other pipelines' cases from the review of the
rejected attempt (an added global declaration file, a resolution-shadowing file, a cross-project move, a sibling
`package.json` change, a dependency-store change, an include-glob change; WG-7043 to WG-7045); concurrent ingests, a
store with another plugin's facts, a transient tool failure, `--replay-check` and host settings (WG-7046).
