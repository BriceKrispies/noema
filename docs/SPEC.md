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

### Representation layers (docs/VISION.md, owner decision 2026-12-07)

Orthogonal to the module layers above, every program is held in three representation layers: layer 1,
lossless source (one shared syntax object model with per-language node kinds, plus project configuration
and provenance); layer 2, a language-specific semantic dialect per language (plugins: Rust MIR, nyn NMIR);
layer 3, the shared computational semantics, which is the kernel and `Noema.Semantics`/`Noema.Authority`.
Objects record their layer; adjacent layers are linked both ways; dialect-to-kernel translation is a named,
checked rule set per dialect. The core (layer 3) imports no dialect. Status and gaps: WG-6474.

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

* `Ty`: `int | bool | str | unit | u64 | u8 | u16 | u32 | i32 | i64 | f32 | f64 |
  bytes | array τ | tvar i | arrow dom eff cod | adt name args`.
  `arrow` carries its latent effect list. Rank-1 polymorphism: definitions and
  algebraic types take type parameters `tvar 0..n-1`, instantiated explicitly
  (`ref d targs`, `con t targs k args`).
* `Expr`: de Bruijn `var`, `lit`, recursive `fn dom eff cod body` (index 0 =
  argument, 1 = self), `app`, `letE`, `ref`, `con`, `case` (exhaustive by
  construction: one alternative per constructor), `prim`, `ite`,
  `perform op arg`, `fail ty msg`.
* Machine numbers and buffers (`Noema.Core.Num`, WG-6232), all defined in pure
  Lean over bit patterns (no hardware `Float`):
  * fixed-width integers `u8 u16 u32 u64` (unsigned) and `i32 i64` (two's
    complement), primitive families `iBin op w` (wrapping `add sub mul`,
    checked `addChecked subChecked mulChecked`, truncating `div rem`, `and or
    xor`, `shl shr`), `iUn` (`not`, wrapping `neg`), `iCmp`, `iConv src dst`
    (zext/sext/trunc/reinterpret), `iOfInt` (range-checked), `iToInt`. Division
    by zero and signed `MIN / -1` (also for `rem`) are structured failures; a
    shift amount that is negative or ≥ the width is a structured failure (nyn
    §36/§96), never masked; `shr` is arithmetic on signed widths.
  * IEEE-754 binary32/binary64 (`f32`, `f64`): `fBin` (`add sub mul div min
    max`), `fUn` (`neg abs sqrt`), `fFma` (one rounding), `fCmp` (ordered `eq lt
    le gt ge`; `ne` is unordered-or-unequal), `fUno`, `fExt` (f32→f64), `fTrunc`
    (f64→f32), `fOfInt`, `fToInt` (truncation to `int`, NaN/∞ fail),
    `fToIntSat w dst` (truncate and saturate, NaN → 0: nyn §37, LLVM
    `fpto[su]i.sat`), `fToBits`/`fOfBits`. Round to nearest even only;
    subnormals supported. NaN policy = x86-64 SSE: NaN operands give the first
    NaN operand quieted; invalid operations give the default NaN
    `0xFFC00000`/`0xFFF8000000000000`; `min`/`max` are `minss`/`maxss`
    (= nyn's `select(a < b, a, b)`), not IEEE `minNum`/`minimum`. Bit-exact
    vectors are `#guard`ed in `Noema.Core.NumVectors`.
  * immutable byte buffers `bytes`: `bytesMake len fill`, `bytesLen`,
    `bytesGet k`/`bytesSet k` (scalar `k` at a byte offset, little endian),
    `bytesSlice`, `bytesConcat`; out of bounds is a structured failure; `set`
    returns a new buffer. A buffer literal holds a Lean `ByteArray` (WG-6253):
    length, reads and writes are `O(1)` per byte and a write updates the buffer
    in place when it is not shared. The meaning is the list specification
    (`Prim.eval_bytesGet`/`eval_bytesSet`/`eval_bytesSlice`/`eval_bytesMake`/
    `eval_bytesLen`/`eval_bytesConcat` relate every primitive to the functions on
    `List UInt8` in `Noema.Core.Num`), so value semantics did not change.
* **Arrays** (`array τ`, WG-6253, `Noema.Core.Arr`): a runtime value
  `Value.arr` holding a Lean `Array` of values. Primitives carry their element
  type(s): `arrEmpty t` (`[] → array t`), `arrMake t` (`n, x`; negative `n` fails
  with `array: negative length`), `arrLen t`, `arrGet t` (`a, i`), `arrSet t`
  (`a, i, x`), `arrPush t`, `arrSlice t` (`a, off, len`), `arrFold t s`
  (`a, init, f : s → t → s`) and `arrMap t s` (`a, f : t → s`); an index or
  range outside the array is the structured failure `array: out of bounds`.
  `fold`/`map` take **pure** functions and run them with the machine's own
  application frames: the primitive returns "apply `f`, then resume with
  `arrFoldK`/`arrMapK`" (`ArrAct.call1`/`call2`), and those resumption
  primitives are ordinary total primitives, so no new machine frame exists.
  One generic step `arrStep (I : ValOps V)` serves the kernel machine, the IR
  machine and the native runtime; `arrStep_rel` (representation independence)
  carries every simulation proof (IR lowering, rewriting bisimulation,
  locality). Arrays have value semantics: `set`/`push` return a new array, and
  the Lean runtime performs the update in place exactly when the array is
  unshared; no proof mentions sharing. The type-erased IR keeps `Prim.erase`
  (element types `unit`). Arrays have no literal form: an array constant is an
  expression (`arrPush` over `arrEmpty`). Canonical, JSON (`{"array": τ}`,
  `{"arrGet": τ}`, values `{"array": [...]}`) and meta encodings exist with
  round trips for types and primitives (`decTyF_enc`, `decTy_encTy`,
  `decPrimJ_encPrimJ`, `unquote_quotePrim`); the native backend supports them,
  the Wasm backend refuses them at generation time. Vectors are `#guard`ed in
  `Noema.Core.ArrVectors`.
* **Foreign functions** (`SemObject.foreign`, `Prim.callForeign id params res`):
  a `foreign` object declares a pure function implemented by a trusted C symbol
  (parameter and result types must be base types). It is pure *by
  declaration*: foreign declarations and the symbols linked for them are part
  of the **trusted base**, like the Lean kernel and the shell. A call carries
  the signature it is typed at; `Check.wfSnapshot` reports calls whose
  signature differs from the object's. The reference machine never runs
  foreign code: a foreign call is a structured failure there
  (`Prim.eval_callForeign`), so the kernel stays pure; backends that link the
  symbol may run it (none does yet: the native and Wasm backends refuse foreign
  calls at generation time). `SemObject.mir version bytes` and
  `SemObject.spirv bytes` hold opaque nyn MIR and SPIR-V modules (no semantics
  yet; canonical, JSON and persisted encodings only).
* **Command schemas** (`SemObject.cmdschema`, `CmdSchemaDecl`): the closed vocabulary of commands a
  pure-step-function program may emit towards its host, each with ordered, named, typed fields
  (`int`, `str`, `path`). A policy over it (grants with per-field constraints) is applied by the pure
  gate `Noema.Gate.filter` (default deny, proofs in `Noema/Gate/Filter.lean`), with a C mirror in
  `ffi/gate`; see `docs/SECURITY.md`, "Command gate". A `cmdschema` has canonical, JSON and
  persisted encodings (`decCmdSchemaDecl_enc`) and a well-formedness check (diagnostic `cmdSchemaDecl`).
* **Value objects** (`SemObject.value`, `ValueDecl`, WG-6261): structured data stored as data.
  A `DataVal` is a first-order value (a literal, or a constructor applied to data values: the
  closure-free part of the machine's `Value`, `DataVal.toValue`); a value object holds one with
  its declared type. Its canonical encoding is a compact binary format (`Noema.Graph.DataVal`):
  a constructor table of the distinct `(type, ctor, arity)` triples, then the value in pre-order,
  one byte per constructor node (tables under 114 entries), integers as LEB128/zigzag, floats as
  their 4/8 bit-pattern bytes, strings and byte buffers length-prefixed. Round trip:
  `DataVal.decode_encode`, `DataVal.dec_encode` (prefix form, used by `Canon.decObject_enc`, so
  persistence and content ids cover value objects unchanged). JSON form: `{"value": {"ty", "hex"}}`
  (hex of the compact encoding). A value is checked against its type where it is used
  (`DataVal.check`; sound: `DataVal.check_sound` gives `ValTy`), not at commit time (the commit
  checker is in `Noema.Core.Check`). **Run-time arguments**: `expr.eval` accepts `arg`
  (`{value: <value object id>}` or `{ty, hex}`) and evaluates `applyConfig e v`
  (`applyConfig_typed`, `applyData_safe`: type safety covers it); `compile.native`/`exec.native`
  accept entries `A -[E]-> τ` (`A ≠ unit`) whose argument is supplied to `exec.native` as `input`,
  checked against `A`, and handed to the executable on the first line of its standard input (hex of
  the compact encoding, `NoemaShell.Rt.runMainInput`). The generated program does not embed the
  input, so its build is independent of the input. Supplying an input is not authority: no
  capability is requested or granted for it, and the program cannot choose what it reads.
* **External tools** (`SemObject.tool`, `ToolDecl`): a `tool` object is an external binary
  as data: its SHA-256 (the only thing that makes a file on disk *this* tool), candidate
  locations (hints), an **argument schema**, declared input/output path scopes, environment
  variables, read-only roots, companion files pinned by SHA-256 (staged beside the binary),
  and resource limits. The argument schema is a list of argument templates; an argument is a
  concatenation of pieces: a literal, an input-blob path hole, an output path hole, or a
  string hole with a declared charset (`digits`, `alnum`, `ident`, `dashed`, `any`) and
  maximum length. The caller supplies one value per hole and nothing else; a path hole must
  parse (`parsePath`: no `..`, drive, absolute path) and lie within a declared scope, a string
  hole must consist of its charset (a hole that begins an argument may not start with `-`
  unless the charset is `any`, which a tool author must write explicitly), so a caller cannot
  add a flag, an argument or an escaping path unless the tool object allows a free string
  (`Noema.Tool.instantiate`, `instantiate_argc`, `strOk_no_flag`, `pathOk_sound`). A tool
  object is a leaf for dependencies, checked for well-formedness (`ToolDecl.wf`, diagnostic
  `toolDecl`), and has canonical, JSON and persisted encodings with a round-trip proof
  (`decToolDecl_enc`). A tool may also declare a bounded process tree (WG-6245): `maxProcs`
  (the Job Object's active-process limit; default 1 = the binary alone) and `children`, pinned
  child files (path hint + SHA-256, optionally `SRC>DEST`) that the runner hash-checks and stages
  at the same relative places as on disk; memory and CPU limits cover the whole tree, nothing
  else is executable (docs/SECURITY.md, "Process trees"). Its `tier` says where it runs (WG-6277):
  `appContainer` (the default, the host AppContainer) or `container <image> <digest>`, a binary in
  a pinned container image run under podman with no network (docs/SECURITY.md, "Isolated toolchain
  tier"). It has no semantics in the kernel: running it is the host effect below.
* **Primitives as data** (`SemObject.primitive`, `PrimitiveDecl`, WG-6240): a new primitive is an
  object admitted by a transaction, not a kernel edit. It carries a *reference definition* (a
  closed Noema definition whose type is a curried pure function type over base types; this is
  the semantics), an optional *fast implementation* (`FastImpl`: an existing kernel `Prim`, a
  `foreign` object, or a backend intrinsic name) and *agreement evidence* (`PrimAgreement`: a
  claimed `VStatus`, an `Evidence`, and the `binders/fast/reference` text, which must be the statement
  rendered from the object: `Noema.Primitive.renderStatement`, WG-6272).
  Programs call it by `ref` like a definition; the kernel's view of a snapshot
  (`Snapshot.toProgram`) gives a primitive object its reference definition, so the checker types
  it by the declared type, the reference machine evaluates the reference body and every kernel
  theorem is untouched (`Snapshot.toProgram_lowerPrims`: a snapshot with primitives has the same
  kernel program as the one with each primitive replaced by the plain definition).
  **Admission rule** (transaction gate, `Noema.Primitive.admission`): the declaration must type
  check (`Check.checkPrimitiveShape` and the reference body, the ordinary validation); a fast path
  needs agreement evidence whose status the commit policy accepts (`CommitPolicy.primAccept`,
  default `proven`, `bounded-verified`), whose stored text is the rendered statement of this
  object (`statementCheck`), and that supports its label: `proven` needs
  `Evidence.leanTerm` that the shell's sandboxed Lean accepted for this request
  (`CommitPolicy.primAttested`, set by `NoemaShell.ProofCheck.attestPrimitives`, empty for the pure
  core) and a clean kernel differential probe over boundary values, or `Evidence.decide` on a finite
  domain that the kernel primitive and the reference agree on for every argument tuple; `bounded-verified` needs
  `Evidence.bounded` rows on which the kernel primitive and the reference definition (run on the
  reference machine) agree; `assumed` needs `Evidence.assume`. Anything else is a structured
  `primitiveRefused` rejection (or `invalid` with the type error). **Backends**
  (`Noema.Primitive.Plan`): the operator's policy (`--prim-accept`, default `proven` only) decides
  whether a backend compiles the fast path (the eta-expanded kernel primitive) or the reference
  definition; the choice and its reason are reported by `primitive.plan` and in
  `compile.native` / `exec.native` / `compile.wasm` output; Wasm compiles reference definitions
  only; the compiled snapshot is re-checked and falls back to the reference definitions if the
  substitution does not type check (`specializeChecked_typed`).
* `HasType P Γ E e τ` (`Noema.Core.Typing`), `Program.WellTyped`.
* `step : Program → Config → Step` (CEK machine); `run P fuel c` returns an
  `Outcome` (`value | request | failed | stuck | exhausted c`) and steps used.
* Proven: `step_safe`, `run_safe` (progress + preservation + effect soundness),
  `pure_no_request` (pure isolation), `HasType.substTy`, `HasType.weaken`,
  `run_add` (fuel compositionality), `run_steps_le`.

* **Finite maps and string order (WG-6259, `Noema.Lib`, library code in the
  ingest subset; no new value kind).** `Noema.Lib.Map κ τ` is a 2-3 tree keyed by
  a total order `cmp : κ → κ → Cmp` satisfying `OrdCmp` (equality, swap and
  transitivity). Operations: `empty`, `insert cmp t k v`, `find? cmp t k`,
  `toList t` (entries in key order), `size`. The order comes from `intCmp` (integers)
  or `strCmp` (strings, the kernel primitive `str.lt`, code point order, which is
  the UTF-8 byte order). Reference semantics: sorted association lists (`insL`,
  `lookupL`, `Sorted`); the tree operations agree with them (`ins_list`,
  `find_eq_lookup`, `toList_insert`). Theorems: `find_insert_self`,
  `find_insert_other`, `insert_sorted`, `insert_depth` (balance: leaves stay at
  one depth), `depth_log` (`2^d ≤ size + 1`, so the depth is at most log₂(n+1)).
  Measured kernel steps per operation (`noema-map-bench`, slope over 100 operations
  on one map): `find?` 494 / 651 / 816 steps at 10³ / 10⁴ / 10⁵ keys, insertion
  699 / 922 / 1147. Not expressible yet: fixed-width integer keys in the ingest
  subset. The correspondence of the kernel objects with the Lean definitions is
  checked by the differential run of `noema-ingest` (`Samples.Maps.*`), not proven.
  `str.lt` is a kernel primitive: `Prim.strLt` (tag 63), native `Sc.strLt`, and the
  Wasm backend refuses it with the usual structured error.
* **Byte access to strings and the text builder (WG-6260, `Noema.Core.StrBytes`,
  `Noema.Lib.Text`).** Four primitives on UTF-8 byte offsets: `str.byteLen s`
  (`Prim.strByteLen`, tag 64), `str.byteAt s i` (tag 65, `u8`, fails outside the
  string), `str.ofBytes b` (tag 66, fails on invalid UTF-8), `str.slice s off len`
  (tag 67, fails out of range or off a character boundary). Their meaning is
  `strByteAtSpec`, `strOfBytesSpec`, `strSliceSpec`; `Noema.Lib.StrBytes` proves
  each primitive computes its meaning (`eval_*`). `Noema.Lib.Text` is a rope with
  O(1) append, `byteLen` in O(leaves), and `render` in O(bytes + leaves): one byte
  buffer of the output's size, each byte written once (`bytesSet`), read back with
  `str.ofBytes`. `byteLen_flat` is proven; `render = flat` is checked by the
  code generator's probe, not proven. Measured: the kernel step count of the render
  is exactly linear (19.9M, 198.5M, 595.5M steps at 10^4, 10^5, 3·10^5 leaves of 20
  bytes); native wall time is 0.29, 1.04, 2.7, 8.5 s at 10^4, 10^5, 3·10^5, 10^6
  leaves (20 MB). The codegen probe's output is byte-identical (202412 bytes).
  Ingest: `UInt8` and `ByteArray` are supported types and the wrappers
  (`strByteAt`, `bytesSet`, ...) map to the primitives; the render is translated and
  agrees with the compiled Lean. Not proven: correctness of the render's copy loop.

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

`host.tool.run` (`Kind.toolRun`, argument `host.ToolReq(tool, values, inputs)`: the identity of
a `tool` object, the JSON array of hole values and the JSON object of input blobs) is the
host effect that runs an external tool. It is one more kind of the same table, so the
effective-authority, `default_deny` and `authorize_sound` theorems cover it unchanged. Its scope
subject is the tool id read as a single path component: a grant scoped `{path: <id>}` admits
exactly that tool, `any` admits every tool (`Noema.Tool.grant_allows_granted_tool`,
`grant_denies_other_tool`, `tool_default_deny`). The shell runs a permitted request only if the
binary on disk hashes to the object's SHA-256 (`binaryMismatch` otherwise), in the OS sandbox
with exactly the declared grants, in a fresh work directory; outputs come back hashed and
content-addressed (`NoemaShell.ToolRun`, API method `tool.run`; programs perform
`host.tool.run` under `exec.native`, where the shell brokers the request because a sandboxed
executable cannot start processes).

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

### Reuse at a trust boundary (WG-7305)

An optimization may authorize a result only through a proof of equivalence,
an isolated computation over fully identified immutable inputs, or independent
verification before publication. This applies to success, absence and refusal.
A filename, timestamp, object identity, root-level comparison or cache key
alone is insufficient. If none of the three conditions holds, compute afresh.

* Keep mutable compiler objects inside the operation that created them.
  Bind derived indexes to their exact sources. Rebuild after an edit.
* Use pure derivations for versioned nodes. Observe IO anew, including
  when the explicit input revision has not changed. A live proof request
  obtains a fresh verdict from the configured toolchain.
* Check input witnesses and output sets at publication. A changed input or
  failed comparison invalidates the candidate even when a caller catches
  the error. Extra validation modes can add checks, never remove the baseline.
* Exercise a fresh control and a deliberately changed input in regression
  tests. Preserve negative results, output ordering and the failure path.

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
