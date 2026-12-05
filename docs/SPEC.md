# Noema — authoritative architecture specification

This document fixes the architecture, the module map and the rules every
contributor (human or agent) follows. **The Lean definitions are the formal
specification**: this file explains them and names them; where they disagree,
the Lean code is right and this file must be corrected.

Status of each capability (implemented / proven / tested / limitations) is
tracked in `manifest/implementation.json`, not here.

## 1. Principles

1. **One canonical semantic program.** A program is a `Noema.Snapshot`: a sorted
   map from logical identity (`ObjId`) to `SemObject`. Everything else (text,
   JSON, docs, graphs, IR, binaries, traces) is a derived projection of a
   snapshot or revision.
2. **The graph is the representation; the kernel defines meaning.** The
   meaning of programs is given by `Noema.Core` (`HasType`, `step`, `run`).
   Graph structure (references between objects) is derived from objects.
3. **Every accepted transformation preserves its required properties under
   explicit assumptions.**
4. **Computation grants no authority.** Effects are requests; authority is
   explicitly supplied, narrowly scoped and independently enforced.

## 2. Layers and dependency direction

Imports may only point *down* this list. `NoemaShell.*` may import anything
in `Noema.*`; nothing in `Noema.*` may import `NoemaShell.*` (audited).

| Layer | Modules | Contents |
|---|---|---|
| Core | `Noema.Core.Syntax`, `TySubst`, `Typing`, `Machine`, `Safety`, `Check`, `Binding` | kernel syntax, typing, CEK machine, type safety, type checker |
| Graph | `Noema.Graph.Object`, `Canon`, `Hash`, `Index`, `Deps` | semantic objects, snapshots, canonical encoding, content ids, dependency graph |
| Semantics | `Noema.Semantics.*` | state machines, equivalence/refinement, resources |
| Authority | `Noema.Authority.*` | capabilities, scopes, policies, manifests |
| Proof | `Noema.Proof.*` | proposition interpretation, evidence checking, obligations |
| Evolution | `Noema.Txn.*`, `Noema.Rev.*`, `Noema.Merge.*`, `Noema.Rewrite.*` | transactions, revisions, branches, merging, rewriting |
| Derived | `Noema.Compile.*`, `Noema.Wasm.*`, `Noema.Incr.*`, `Noema.Sim.*`, `Noema.Meta.*`, `Noema.Opt.*`, `Noema.Ingest.*`, `Noema.Project.*`, `Noema.Deploy.*` | compiler, Wasm backend + interpreter, incremental engine, simulation, metaprogramming, optimisation, ingestion, projections, deployment/hot reload |
| API | `Noema.Api.*` | the pure request → (response, effect plan) function behind JSON-RPC and the CLI |
| Soundness | `Noema.Soundness` | compositional system-wide theorems |
| Shell | `NoemaShell.*` | the only code that performs I/O: SQLite, files, processes, sandbox launch, stdin/stdout |

## 3. Identity

* **Logical identity**: the `ObjId` string key (e.g. `ledger.transfer`). Stable
  across revisions. Types, effects, definitions, machines, propositions share
  one namespace.
* **Structural identity**: Lean equality of `SemObject` values (decidable).
* **Content identity**: `ContentId` = SHA-256 of the canonical encoding
  (`Noema.Graph.Canon.encode`). Hashes index storage; they are **not** assumed
  collision free. Storage compares the full canonical encoding on every hit; a
  mismatch is reported as a detected collision and the write is refused.
* **Structural equivalence**: equality after canonicalisation (`Noema.Graph.Canon`).
* **Semantic equivalence**: equal denotation by the reference machine for all
  inputs (`Noema.Semantics.Equiv.SemEq`).
* **Observational equivalence**: indistinguishable by every observation
  (result values and effect-request traces) under every effect environment
  (`Noema.Semantics.Equiv.ObsEq`).
* **Refinement**: every observable behaviour of the refining program is a
  behaviour allowed by the refined one (`Noema.Semantics.Equiv.Refines`).

Cycles: objects refer to each other only by `ObjId`, so mutually recursive
definitions and recursive types are ordinary data; content ids hash the
referenced *ids*, never referenced contents, so hashing terminates on cycles.

## 4. Kernel (implemented, `Noema.Core`)

* `Ty`: `int | bool | str | unit | u64 | tvar i | arrow dom eff cod | adt name args`.
  `arrow` carries its latent effect list. Rank-1 polymorphism: definitions and
  algebraic types take type parameters `tvar 0..n-1`, instantiated explicitly
  (`ref d targs`, `con t targs k args`).
* `Expr`: de Bruijn `var`, `lit`, recursive `fn dom eff cod body` (index 0 =
  argument, 1 = self), `app`, `letE`, `ref`, `con`, `case` (exhaustive by
  construction: one alternative per constructor), `prim`, `ite`,
  `perform op arg`, `fail ty msg`.
* `HasType P Γ E e τ` (`Noema.Core.Typing`), `Program.WellTyped`.
* `step : Program → Config → Step` (CEK machine); `run P fuel c` returns an
  `Outcome` (`value | request | failed | stuck | exhausted c`) and steps used.
* Proven: `step_safe`, `run_safe` (progress + preservation + effect soundness),
  `pure_no_request` (pure isolation), `HasType.substTy`, `HasType.weaken`,
  `run_add` (fuel compositionality), `run_steps_le`.

Determinism is definitional: `step` and `run` are functions, so equal inputs
give equal outputs; with effects, the response sequence is an explicit input
(`Noema.Sim.Replay`).

## 5. State, contracts, propositions, evidence

* `MachineDecl`: state type, `init`, transitions (guard `state → param → bool`,
  update `state → param -[eff]→ state`), invariants (`state → bool`).
  Semantics in `Noema.Semantics.Machine`: a transition is applied only when the
  guard evaluates to `true`; the post-state is accepted only when every
  invariant evaluates to `true` (runtime enforcement); otherwise the transition
  is rejected and the state is unchanged.
* `PropExpr` → Lean `Prop` via `Noema.Proof.Prop.denote`.
* `VStatus`: `proven | disproven | runtimeEnforced | boundedVerified | assumed | unresolved`.
  Only checked evidence produces `proven`/`disproven`. Tests and property
  checks produce at most `boundedVerified` (for exhaustive bounded domains) and
  are otherwise reported as test results, never as proof.
* Evidence checkers have soundness theorems: `check ev p = .proven → p.denote`.
* `Evidence.leanTerm proof` (WG-6238): checked in the shell by `evidence.check` against a
  generated Lean statement of an obligation (`Noema.Evidence.Obligation`: rewrite-rule soundness,
  primitive agreement), by the pinned Lean in the OS sandbox. Mapping: accepted (exit 0, no sorry,
  axioms within `propext`/`Classical.choice`/`Quot.sound`, theorem exactly the generated
  statement) is `proven`, recorded with the checker identity (lean path, SHA-256, version, oleans)
  and the statement hash; every other outcome is `unresolved` with a structured reason
  (`forbidden-token`, `malformed`, `statement-mismatch`, `extra-declaration`, `sorry`, `axiom`,
  `timeout`, `memory-limit`, `elaboration-error`, `checker-failure`), never `disproven`. The pure
  `checkEvidence` still answers `unresolved` for `leanTerm`: only the shell can run Lean.
  Trust argument: docs/SECURITY.md.

## 6. Authority

Four distinct sets per executable (`Noema.Authority`):
1. **requested** — effect operations reachable from the entry point;
2. **permitted** — allowed by the compilation policy;
3. **granted** — allowed by the execution policy;
4. **enforced** — what the runtime/sandbox actually allows.

Effective authority = requested ∩ permitted ∩ granted, each entry with the
narrowest scope. Default policies grant nothing: no filesystem, no network
(including loopback), no environment, no subprocess, no FFI, no database, no
credentials. Host effect operations live under the reserved `host.` prefix
(`host.fs.read`, `host.net.connect`, …); their argument carries the scope
subject (path, destination) checked by `Noema.Authority.authorize` at runtime,
by a pure function with a non-escalation theorem. Programs cannot construct
grants: grants exist only in policies supplied by the shell's caller.

## 7. Evolution

* **Transaction** (`Noema.Txn`): base revision, operations (add / remove /
  replace object), declared behavioural changes, protected contracts, required
  properties, evidence. Lifecycle: construct → validate → analyse → generate
  obligations → verify → preview → commit | reject. `commit` is a pure function
  `Store → Txn → Except Rejection Store`; rejection returns the input store
  unchanged (theorem).
* **Revision** (`Noema.Rev`): immutable; parents, snapshot content id, author,
  message, logical time, verification summary. Branches are named pointers to
  revisions (structural sharing: unchanged objects share content ids).
* **Merge** (`Noema.Merge`): three-way semantic merge on object maps with
  semantic conflict classes (type, state, constraint, effect, authority,
  dependency, protected-behaviour); never drops invariants or weakens contracts.

## 8. Purity and the shell

* `Noema.*`: no `IO`, no `unsafe`, no `partial`, no `implemented_by`, no
  `@[extern]`, no axioms beyond `propext`, `Classical.choice`, `Quot.sound`;
  no `sorry`. Checked transitively by `noema-audit` (`NoemaShell.Audit`).
* `NoemaShell.*`: interprets effect plans produced by the pure core and feeds
  results back as data. It contains no semantic decisions.
* The pure API is `Noema.Api.handle : ApiState → Request → ApiState × Response × List ShellCmd`
  shape: the shell executes `ShellCmd`s (database reads/writes, file output,
  process launch) and re-enters the core with their results.

## 9. Proof rules

* No `sorry`, `admit`, `sorryAx`, unapproved axioms, vacuous premises or
  weakened statements. Theorems are about the executable definitions.
* Every theorem a module exports as a guarantee is listed in
  `manifest/theorems.json` (identity, statement summary, intent, dependencies,
  assumptions, status). `noema-audit` checks every listed theorem exists and
  its axioms are approved.
* An unfinished result is recorded as an open item in the manifest, never as
  a theorem.

## 10. Conventions

* Lean 4 `v4.36.0` (pinned in `lean-toolchain`); no Mathlib.
* `-DwarningAsError=true`: warnings fail the build.
* Mutual / nested inductives: prove by structural recursion with explicit
  term-mode matches (the `induction` tactic does not support them).
* Lists over maps in the semantic model; indexed structures are refinements
  with proven agreement.
* Commit messages: plain, imperative; no tool or model attribution.
