# Composition and synthesis, derived from extraction (WG-6612, proposal C)

This note answers the owner's brief for a general software composition and synthesis architecture. It works
from what Noema already holds. That is nyn's compiler and renderer translated from Rust MIR and NMIR, Quarry's
polyglot corpus (`corpus/`), and Ghidra-lifted binaries. The question it starts from is what turns tangled code
that was never meant for reuse into units that can be reused. Composition is then derived as the inverse of
those operations.

Status: a proposal for the owner. Nothing here changes code. Kernel and trusted-base changes are listed as owner
decisions in the last section, each with a recommendation.

## 1. Summary

- **Measure.** *New semantic information* (NSI) is the size of the smallest recipe that rebuilds the target from
  the library, with the decoder fixed. The recipe holds authored objects, derivation invocations, references
  and new claims. A reference is charged the bits needed to choose it among the type-compatible candidates.
  Evidence is not counted in NSI; it is reported separately as the *verification burden*. The rule is VISION's
  seed rule applied to a delta (section 3).
- **Units.** A unit is not a new object kind. It is a derived view of the store: a root object and its
  dependency closure, plus an interface that is also derived (type, required operations, state footprint,
  contracts). Seeds, kits, chassis and frameworks are not used. Section 10 shows that each of them is a unit
  whose required operations are left open, so none of them is privileged.
- **Required operations are effects.** What a unit needs from outside is its free effect operations. These
  are already typed (`EffDecl`), already carried in arrow types, already analysed for authority, and already
  produced by every translator for what it cannot resolve (`js.host`, `ghidra.call`, the host effects).
  Unresolved code, missing capabilities and plug-in points therefore all have one shape.
- **Seven extraction operations, seven inverses** (section 5):
  - slice ↔ link;
  - narrow the footprint ↔ embed;
  - isolate effects ↔ bind;
  - generalise ↔ instantiate;
  - separate policy ↔ supply policy;
  - de-duplicate up to equivalence ↔ substitute;
  - recover laws ↔ compose by contract.

  Four of the composition operators exist in the kernel today: application, instantiation, sequencing and
  substitution through transactions. Three are new: **bind**, **embed** and **generalise/instantiate with a
  witness**. All three are transformations in the core, each with a theorem proved once. None of them is a
  kernel construct.
- **Kernel.** No kernel change is required to start. The design needs these changes outside the kernel:
  - a stronger statement for the transaction equivalence obligation. Today's statement holds for any two
    function bodies (section 4.1). This is an owner decision because it changes what commits are accepted;
  - derivation records, kept as value objects;
  - indexes for discovery: by type up to adaptation, by effect footprint, by behaviour fingerprint;
  - quoting of more object kinds for metaprograms;
  - a rewrite rule for constructor values;
  - enumeration of guarded fixed-width domains in `Decide`.

  Three kernel extensions are evaluated and deferred, each with the evidence that would trigger it: effect
  variables, existential types, and `refines` in `PropExpr`.

## 2. The brief, clause by clause

| Clause of the brief | Where it is answered |
|---|---|
| Construct arbitrary executable software by discovering, composing, parameterizing, adapting, specializing, extending, transforming | §5 (operators), §9 (discovery), §6 (synthesis of the residue) |
| Synthesize only what is missing | §6.4 (the residue), §3 (what counts as missing) |
| Recursive composition from single operations to distributed systems | §11 |
| Ingested software eligible for extraction even if not designed for composition | §4, §5 |
| No privileged application category or runtime model | §11 |
| Minimum abstractions, operators, contracts, obligations, discovery, representation | §6, §7, §8, §9 |
| No assumed seeds, kits, chassis or frameworks; derive them only where they follow | §10 |
| Existing applications are validation subjects, not authorities | §14 |
| Fundamental mechanisms vs reusable patterns | §10 |
| How the existing kernel supports this; extensions justified by concrete limitations | §4, §12 |
| Minimize genuinely new semantic information; keep correctness and guarantees | §3, §13 |

## 3. The measure: new semantic information

### 3.1 Definition

Let `L` be the library: the snapshot at the base revision of the store, with every object in it. Let `Dz` be
the derivation registry of the Noema version that is fixed as the decoder. VISION's seed rule already says that
seed size is counted with the decoder fixed, and that anything added to the decoder afterwards is charged to the
seed. This note keeps that rule.

A **target** `T` is given by its specification: the claims (`PropDecl`) it must satisfy and the interface it
must expose (root types and permitted effects).

A **recipe** `R` is a list of steps:
- `put o`: an authored object;
- `derive r args`: an invocation of a registered derivation `r ∈ Dz` on objects and data;
- references to objects of `L`.

`R` *builds* `T` when replaying it on `L` gives a snapshot in which these four things hold:
- the roots of `T` exist;
- the snapshot type-checks (`Check.checkSnapshot` through the pipeline's `problems`);
- every claim of `T` has evidence at a status the commit policy accepts (`CommitPolicy.accepted`);
- the authority requested by the roots is no more than `T` permits (`Authority.requestedOfEntry`).

```
NSI(T | L) = min over recipes R that build T of bits(R)

bits(R) =   Σ_{put o}         8 · |Canon.encode o|, with every reference inside o replaced by its choice cost
          + Σ_{derive r args}  ⌈log2 |Dz|⌉ + bits(args)
          + Σ_{references}     ⌈log2 |L_τ|⌉, where L_τ = the objects of L whose derived interface fits the use site
          + Σ_{new claims}     8 · |Canon.encode claim|, except claims entailed by L (see below)
```

Conventions:
- **Names are free.** An object id is logical identity, but meaning does not depend on which id was chosen.
  So inside an authored object a reference costs its choice cost, not the bytes of the id string.
- **Text is free.** Layer 1 is printed from layer 3 (VISION, "Three layers"), so its bytes are derived.
- **Evidence is not information.** A proof or an agreement table checks a claim and adds no behaviour. It is
  reported as the **verification burden** (VB): the obligations of `R`, each with the strongest status
  available. Where an automatic procedure discharges an obligation (`Evidence.decide`, rewrite certificates
  checked by `Noema.Optimize.checkCert`, bounded agreement), VB records that. Where a `leanTerm` must be
  written, VB records that instead.
- **Entailed claims are free.** A claim entailed by `L` costs nothing, but only once evidence shows the
  entailment. "Bits of specification not entailed by the library" is therefore checkable. A claim that has
  no such evidence yet is charged.

### 3.2 Properties, and how to apply it

- `NSI(T | L) ≤ NSI(T | ∅)`, the authored size of `T`. Writing everything by hand is always a recipe.
- The minimum cannot be computed in general (it is conditional description length). Applied, the measure is
  the size of the recipe actually produced, which is an upper bound. Alternatives are compared by the recipes
  they lead to. Everything in `bits(R)` is computable from objects Noema already encodes (`Canon.encode`).
- The selection term `⌈log2 |L_τ|⌉` grows with the library. **This is deliberate.** It makes discovery a cost:
  a library that is large but badly indexed raises NSI, and narrowing by type, footprint and behaviour
  (section 9) lowers it.
- Derived output is free only if replaying it gives the same object. That is why derivation records
  (section 8.2) are a representation requirement.
- **Evolution.** Fixing a rule that exists in `k` unrelated copies has NSI `k·δ`. With one unit and `k`
  references it has NSI `δ`. The fee corpus has nine copies (section 14.1).

### 3.3 Why not the other measures the brief suggests

- **"Size of new definitions after reuse"** charges nothing for choosing among library units, so it rewards
  libraries that cannot be searched. It also counts derived code as new when a generator produced it, or as
  zero when it was copied by hand. The recipe measure separates those two cases.
- **"Bits of specification not entailed by the library"** is part of the definition above, the claims term.
  On its own it charges nothing for implementations that were synthesised but never checked. With VB beside
  it, nothing is hidden.

## 4. What Noema holds, and why it does not compose today

These are the ingested forms, read in the code. Every limitation below is cited.

### 4.1 Kernel and evolution layer

1. **The equivalence obligation for a changed function holds for any two function bodies.**
   - What the pipeline generates: `Txn.equivStmt` (`Noema/Txn/Pipeline.lean:218`) gives
     `.obsEq a.body b.body` for two `.defn` objects. `commit_equivalence` (`:643`) then requires that
     statement to be proven when a behavioural change is not authorized.
   - Why it is weak: a `fn` body steps in one machine step to a closure
     (`Noema/Core/Machine.lean:112`, `.eval (.fn _ _ _ b) env k => .next (.ret (.clo env b) k)`), and
     `Value.observe` maps every closure to the opaque `ObsVal.fn` (`Noema/Semantics/Equiv.lean`). So `CObsEq`
     holds between any two `fn` bodies.
   - What protects commits today: `Evidence.decide` refuses non-first-order observations
     (`Noema/Proof/Decide.lean` header), and rewrite certificates prove the stronger `Rw.obsEq_defBody`
     (`Noema/Rewrite/Sound.lean`).
   - Why composition needs more: substitution of one unit for another (section 5.6) needs a statement that
     constrains function behaviour. The module's own documentation already says to compare functions through
     `SemEq`.
2. **Effects cannot be abstracted.**
   - `Ty.arrow` carries a concrete `List EffId`, and `Ty.subst` leaves it unchanged
     (`Noema/Core/Syntax.lean:152`, `.arrow a e b => .arrow (Ty.subst σ a) e (Ty.subst σ b)`).
   - Typing `app` requires the argument's type to be the parameter type exactly
     (`Noema/Core/Typing.lean:21`), so effect lists must also agree in order.
   - `arrFold`/`arrMap` take pure functions only (`Noema/Core/Syntax.lean:366`, signature at `:432`).
   - The translators feel it. TypeScript has the `pure` flag ("Inside a callback closure: no effect, no
     completion", `plugins/typescript/TypeScriptPlugin/JsTranslate.lean:135`) and the refusal
     `js.refused.callback-effect` (`:977` and after). Rust has `type:closure-fnmut`
     (`plugins/rust/translate/RustTranslate/Refusal.lean`).
3. **Effect handlers live in Lean, not in the store.**
   - `Handler σ` is a Lean structure (`Noema/Sim/Drive.lean:27`), and `Expr` has no handling construct
     (`Noema/Core/Syntax.lean:680`).
   - `Authority.authorize` denies every operation that is not `host.`. Such operations are "answered by the
     program's own handlers, simulators or tests, or fail" (`Noema/Authority/Policy.lean` header).
   - Consequence: one stored unit cannot interpret another unit's effects. That is exactly the operation
     needed to plug an implementation into a required operation.
4. **Data cannot be referenced from code.** `Snapshot.toProgram` (`Noema/Graph/Object.lean:586`) exposes types,
   effects, definitions, primitives and foreign signatures. A `value` object, such as a policy table, is
   invisible to `ref`. It reaches code only as a run-time argument (`applyConfig`,
   `Noema/Graph/DataEval.lean:152`).
5. **Propositions have no refinement and no existential.** `PropExpr` is `holds | all | obsEq | imp | and`
   (`Noema/Graph/Object.lean:56`). `Refines` exists as a Lean definition (`Noema/Semantics/Equiv.lean:280`)
   but no stored claim can state it.
6. **One machine at a time.** `MachineDecl` (`Noema/Graph/Object.lean:43`) is a single machine. Deployments run
   one machine of one snapshot (`Noema/Deploy/Model.lean`). No product or connection of machines exists.
7. **Rewriting covers only some instantiation witnesses.** The beta base rule needs a value form
   (`isValueForm`: `var | lit | fn`, `Noema/Rewrite/Subst.lean:105`). A generalised definition instantiated with
   a constructor tree, such as a fee table, has no rewrite certificate.
8. **Metaprograms can propose only definitions, types and effects** (`quoteObj`,
   `Noema/Meta/Quote.lean:456`). A derivation written in Noema cannot propose a machine, a claim or a policy
   value.
9. **Finite enumeration does not cover guarded integers.** `checkDecide` enumerates `bool`, `unit` and finite
   algebraic types only; it rejects `int`, `u64` and the other fixed widths (`Noema/Proof/Decide.lean` header).
   So the fee rule's domain is finite in practice (4 × 1440 × 3 × 4 points inside its guards) yet not decidable
   by `decide`. The 144,200-point fee sweep lives as report rows (`Noema/Query/Report.lean`,
   `plugins/query/gaps/*.py`), not as `Evidence` attached to a claim.

### 4.2 Translators: encodings that assume a closed world

| Translator | Encoding | Why it blocks reuse | Where |
|---|---|---|---|
| Rust MIR | The heap is "a record of arrays, one array per cell content type found in the workspace", threaded through every body that uses one | Every heap-using unit mentions a type that is specific to its workspace, so it cannot move to another workspace | `plugins/rust/translate/RustTranslate/Heap.lean` |
| Rust MIR | A `dyn Trait` is a sum with one constructor per concrete type found at an unsizing cast | A new implementor changes the sum and every virtual call, so the code is closed to extension | `RustTranslate/Dyn.lean` |
| Rust MIR | Basic blocks are definitions `<body>::bb<n>`; instance names "stable only for one export" | Units are cut at block level; names drift between exports; blocks bb6 and bb9 of `quote` are undefined (57,600 STUCK points, WG-6598) | `plugins/rust/translate/NAMING.md`, `plugins/query/expected/quarry-gaps.txt` |
| TypeScript | One host effect `js.host` with argument `[name, args...]` | The required interface is untyped and has one entry, so nothing can be bound per operation | `JsTranslate.lean:71` |
| C# | Host input `h:TOKEN` per n-th effect; SQL as a statement trace | Effects are positional, with no named signature | `plugins/csharp/CsharpExport/Layer3.lean` header |
| Ghidra | A function is a transition `bytes -> bytes` over the whole register file and memory; calls to imports are the unhandled effect `ghidra.call` | The interface is the whole machine state; the footprint is unknown | `plugins/ghidra/GhidraPlugin/Translate.lean` header, `plugins/ghidra/GAPS.md` |
| nyn | NMIR has no translation to layer 3; SPIR-V is `SemObject.spirv bytes` "no semantics yet" | The renderer's kernels cannot be composed at layer 3 | `docs/plugins.md` (dialect table), `Noema/Graph/Object.lean:375` |

None of these encodings is wrong: each is faithful for the code it translated. The flaw is in the design: each
is produced **in one shot**, for one closed world, with no record of how to regenerate it when the world
changes. The fix is in section 8.2: closed-world encodings become **derivations over a member set**, and
regenerating them costs no NSI.

### 4.3 Discovery today

- `Noema/Query/Engine.lean` answers `callers`, `users`, `readers` and `effects` over `q.Fact` edges, matching
  by name or key suffix (`Index.matches`, `:34`).
- The fee copies were found by `literals 15 100 120|1.2`, a search for numbers. Four of the nine copies are
  file-level hits with no construct.
- The report states the missing relation itself: "no stored relation or matrix links definitions that agree"
  (`no-same-rule-relation`, WG-6608).
- No query asks for "a function of this type", "a unit that writes only this state" or "a unit that behaves
  like this one".

### 4.4 What already composes

These are the parts the architecture builds on:
- `ref d targs` and `app` are application and rank-1 instantiation.
- `letE` is sequencing.
- `perform`, `EffDecl` and the latent effects of arrows give typed required operations.
- `Op.put/remove` and `applyOps` substitute objects. The pipeline's `reverify` obligations re-check every
  proposition that reaches a changed identity (`Txn.obligations`), so dependents of a replaced unit are
  re-verified.
- `Merge.ThreeWay` classifies semantic conflicts.
- `Incr.Cache` reuses derived values by dependency, with no hashes trusted.
- `Authority` computes the effective authority of any entry, and `Gate.filter` applies a default-deny
  command vocabulary.
- `Sim.Sched` is a deterministic multi-process simulator with `sim.send/recv`.
- `Cost` and `Parallel` carry work/span and schedule independence.
- `Layer2` and `Query` show how new relations are added as value objects of declared types without touching
  the kernel (`l2.Link`, `l2.Translation`, `q.Fact`, `q.Row`). This note uses the same pattern for its own
  records.

## 5. Extraction operations and their inverses

Each operation takes stored objects and gives stored objects plus an obligation. Read backwards, each one is a
composition operator.

| Extraction | Input | Output | Inverse (composition) | Obligation | Today |
|---|---|---|---|---|---|
| **Slice** | An entry and an observation of interest | The dependency closure relevant to it (`Snapshot.affected`, `SemObject.deps`) | **Link**: put the closures of several units into one snapshot | Closure is complete: no dangling reference (`Problem.danglingRef`) | Exists |
| **Narrow the footprint** | A unit over a large state (Ghidra `bytes`, the Rust heap record) | A unit over the components it reads and writes, plus a lens `(get, put)` | **Embed**: run a unit over a component of a larger state | Frame law: `put s (f (get s))` equals the original; components outside the footprint are unchanged | Missing |
| **Isolate effects** | A body that mixes decisions with effects (`booking::book`) | A pure core plus a shell that performs the effects, or a unit with typed required operations in place of a catch-all (`js.host`) | **Bind**: answer a unit's required operations with another unit, a host operation or a simulator | Under every effect environment, the bound program behaves like the original driven by the binding as a handler | Missing (handlers are Lean) |
| **Generalise** | `k` definitions equal up to constants, types or subterms | `g` with parameters `p`, and witnesses `p_i` with `g p_i ≡ d_i` | **Instantiate / specialise**: apply to parameters; partial evaluation | Witness `g p_i ≡ d_i`, checked by a rewrite certificate (beta) | Types: rank-1 params exist; constants: beta certificate for `lit`/`fn` only (§4.1.7); effects: blocked (§4.1.2) |
| **Separate policy** | A mechanism with constants or decision tables woven in | The mechanism, plus the policy as a `value` object | **Supply policy** | Same as generalise; the policy is checked against its type (`DataVal.check_sound`) | Values cannot be referenced (§4.1.4) |
| **De-duplicate up to equivalence** | Definitions in many languages that agree | Equivalence classes, each with a representative, and adapters for signatures | **Substitute**: replace a reference with an equivalent or refining unit | Equivalence at function type (§4.1.1), with its evidence status | Relation missing (WG-6608) |
| **Recover laws** | Agreement runs, sweeps, recorded traces | Conjectured claims (`PropRole.property`), promoted to `contract` once proven | **Compose by contract**: assume the laws of the parts, prove those of the whole | Each law at its status; promotion only on checked evidence | Sweeps are outside the store (§4.1.9) |

### 5.1 Worked on Quarry: the fee rule and the booking path

- **De-duplicate.** The sweep already partitions the nine fee implementations
  (`plugins/query/expected/quarry-gaps.txt`, `fee-agreement`). Five agree on all 144,200 points: the Rust
  rlib, the cdylib, wasm32, .NET P/Invoke and `tools/seed.py:fee_quote`. Four legacy JavaScript copies agree
  with one another and differ from the rule on 5,040 of 34,560 claim-domain points. That gives two classes.
  - The cdylib, wasm and P/Invoke entries are wrappers of one body. Their adapters are identity up to the C
    ABI, which the dialect links already record.
  - Python is a separate body in the same class, at `boundedVerified` over the sweep.
  - `legacyQuote` has a different signature (`weekend : boolean` in place of a flags word, and no validation)
    and different arithmetic (`Math.round` of a float product). It is its own unit.

  Whether legacy equals the rule's mechanism with a different rounding policy is a **conjecture**. The
  sweep's 5,040 points are the data to test it. If it holds, the legacy class is one instantiation of the
  generalised mechanism. If it does not, the class stays separate.
- **Separate policy, then generalise.** `quote` (`corpus/crates/fees/src/lib.rs:61`) splits into a mechanism
  and a policy value. The mechanism is: guard, unit count `ceil(minutes / u)`, base by class, the waiver, the
  weekend factor, the tier discount, each division floored. The policy value holds:
  - `CLASS_BASE [25,75,200,350]` and `TIER_DISCOUNT [0,10,25]`;
  - `u = 15`, the minutes range `1..1440` and the weekend factor `120/100`;
  - the flag bits `1` and `2` and the error codes `-1..-4`.

  `fee_quote` in `seed.py` is the same mechanism with the same policy. Today the witness check would fail at
  the policy argument, because the tables are constructor trees and so not value forms (§4.1.7). Fixing that
  is one rewrite rule.
- **Isolate effects.** `booking::book` (`corpus/server/src/booking.rs:33`) interleaves seven contract checks
  with SQL reads, an `IMMEDIATE` transaction and JSON parsing. Isolation gives:
  - required operations: `tools.byId`, `members.tier`, `reservations.overlapping`,
    `reservations.activeCount`, `reservations.insert` and `ledger.append`, each typed, plus `txn.begin`
    and `txn.commit`;
  - a pure core: `decide(req, tool, tier, clash, active) -> Result<(fee, row), (status, code)>`. The core
    *is* the contract's refusal table (CONTRACT.md "booking rules"): the check order and the codes are
    policy, and the arithmetic is the fee unit.

  The C# rules show the same split: `LaserHoursRule.Apply` uses `LimitMinutes = 600` and `LaserClass = 3` as
  policy, and its mechanism is scan, sum, threshold, log. They also show an effect hidden in a library call:
  `hours.ToString()` is "culture-sensitive on purpose". Isolation must surface the host culture as a required
  operation (`host.locale`), never fold it into the core. That is VISION's rule of modelling platform
  dependence explicitly.
- **Recover laws.** The service already holds a law as code. `/reports/fees/{memberId}` compares the ledger sum
  against fees recomputed for reservations that are not cancelled (CONTRACT.md). Lifted, it is a machine
  invariant: `Σ ledger(member) = Σ quote(r) over active r`. The sweep supports more candidate laws:
  - waived ⇒ 0 for valid inputs;
  - monotone in minutes;
  - weekend ≥ weekday;
  - discount order by tier.

  Each is stored as `property` and promoted when `decide` can enumerate the guarded domain (§4.1.9).

### 5.2 Worked on Ghidra-lifted code and the Rust heap

- **Narrow the footprint.** A lifted function `ghidra.fn:<entry> : bytes -> bytes` reads and writes some
  register offsets and some memory ranges. Footprint inference is a static analysis of `bytesGet`/`bytesSet`
  offsets, which are constants in P-code after the `ghidra.off` layout mapping. It gives:
  - a narrowed unit over a record of exactly those components;
  - a lens into `S`;
  - a frame obligation, checked by the existing agreement oracle on the 458 cases, and proved where offsets
    are constant.

  The same operation turns the Rust heap record into the cell arrays a body actually uses, which makes the
  body movable between workspaces.
- **Bind the unknowns.** `ghidra.call` (403 translated valley functions) is a required operation. Binding it
  to the translated callee, to a library model or to a synthesised stub is the same operation as binding a
  booking query to a database model.

### 5.3 Worked on nyn

- The render-graph parser is already Noema definitions (`plugins/nyn/NynPlugin/FxGpuGraph.lean`). It is a pure
  function of the payload bytes and two device facts, so the device facts are a required operation and the
  rest is reusable as is.
- The kernels are data in the kernel HIR format (`SpirvKir.lean`), lowered by Noema to SPIR-V. They become
  composable units only once NMIR and kernel HIR translate to layer 3. That is the precondition, not a
  composition gap.
- Once they are at layer 3, passes are functions over arrays (`arrMap`/`arrFold`), and fusing passes is
  rewriting. Placing work on the GPU is a compiler decision under BRIEF's hardware-congruency law, not a
  construct of the composition architecture.

## 6. The minimum abstractions

### 6.1 Unit, derived and not stored

A **unit** is a set of root identities in a snapshot, closed under `SemObject.deps`. Its **interface** is
derived from the snapshot:

| Part | Derived from |
|---|---|
| Provided type | `DefDecl.ty` / `MachineDecl.state` and transition params of the roots |
| Required operations | The free effect operations of the roots' closure (latent effects of arrows, `perform` ops), each with its `EffDecl` signature |
| State footprint | The components of threaded state read and written (§5.2), when the unit is a state transformer |
| Contracts | The `PropDecl`s whose dependencies are inside the closure and mention a root |
| Authority | `Authority.requestedOfEntry` of the roots' type |
| Resources | `ResourceDecl`s targeting the roots |
| Provenance | `l2.link` / `l2.up` objects and derivation records (§8.2) |

Nothing new is stored for a unit, so a unit has no NSI cost. Any object can be the root of one. A primitive, a
function, a machine, a whole application (a machine whose effects are bound to a runtime) and a set of
processes are all units of the same shape. That is the recursion the brief asks for (section 11).

### 6.2 Required operations are effects

When a unit needs something from outside, there are two places the need could be represented:

- **as parameters** (dictionary passing): `app` and rank-1 type parameters. This already works for values,
  types and pure code. An algebraic type whose constructor fields are arrows is a signature record, so
  "module parameterised by an interface" needs nothing new while the functions are pure;
- **as effect operations**: `perform op arg`, where `op` is declared by an `EffDecl`.

This design takes **effects as the universal required interface, with parameters as their static
specialisation**. Four reasons:
1. Effects are what extraction produces. Every translator turns what it cannot resolve into an operation:
   `js.host`, `ghidra.call`, the C# host inputs, the `host.*` effects.
2. Effects are already analysed for authority. `requested ∩ permitted ∩ granted` is computed from latent
   effects, so a binding that introduces a host operation is caught by `analyse.newHostOps` (theorem
   `mem_newHostOps`).
3. Effects have replay evidence already: `Sim.Replay`, `NoemaShell.Replay`, and the C# and TypeScript
   recorded traces. A unit can be checked against recorded answers before anything is bound.
4. Binding with a *pure* implementation turns `perform op a` into `app (ref impl) a`. That is the parameter
   form, so the two coincide where both apply.

### 6.3 State

State is an explicit value, threaded either through `MachineDecl` or through a function's parameters and
results (the Rust heap, the Ghidra state). Composition of state is **embedding** by a lens. A product of
machines is a derivation: one machine over the product state, with one transition per component transition.
It is a pattern, not a construct, so `Deploy.Model` stays unchanged.

### 6.4 The residue, and synthesis

After discovery and binding, what is left is a set of **open required operations** and **unmet claims**. That
residue is exactly what is missing, and synthesis fills only it:
- an agent writes it (`put`, charged);
- a registered derivation produces it (`derive`, charged the invocation);
- a bounded, seeded search over typed compositions of library units meets the claim (a derivation; its output
  is free if replay reproduces it).

Whichever route is taken, the result is admitted like any other object, and its claims carry VB.

## 7. Composition operators

The **fundamental** operators are the minimum set. Every other operator in section 10 is built from them.

| Operator | Meaning | Mechanism | Kernel today |
|---|---|---|---|
| Link | Union of closures in one snapshot, with ids renamed where they collide | `applyOps` plus a renaming derivation | Exists (the renaming is new, in the core) |
| Apply / instantiate | `app`, `ref d targs` | Kernel | Exists |
| Sequence | `letE`, data flow | Kernel | Exists |
| **Bind** `bind U op I` | Answer `op` in `U` with `I`: a definition (stateless), a machine (stateful, state threaded), a host operation, or a simulator | A core transformation: `perform op a ↦ app (ref I) a`, with the arrow effect lists rewritten (remove `op`, add `I`'s effects); state-passing form for stateful `I` | Missing; Lean `Handler` only |
| **Embed** `embed U lens` | Run `U` over a component of a larger state | A core transformation and a lens pair with its laws | Missing |
| **Generalise / instantiate with witness** | Make `g` and `p_i` from copies; apply | A core derivation; the witness is a rewrite certificate | Beta for `lit`/`fn` only |
| Substitute | Replace a reference to `A` with `B` | `Op.put`, plus an equivalence or contract obligation | Exists, but the obligation is too weak (§4.1.1) |

`bind` and `embed` are each proved once, as a theorem about every program, not once per program. This is the
same approach as VISION's translation rules ("stated once and proved or tested once").

- `bind_sound`: for a well-typed `U` and an `I` whose type matches `op`'s `EffDecl`, the transformed program's
  behaviour under any environment equals `drive` of `U` with the handler that answers `op` by running `I`. The
  environment answers the remaining operations.
- `embed_frame`: the components outside the lens are unchanged, and the embedded unit's view is the original's.

These are new theorems in `Noema.Semantics`/`Noema.Rewrite`. They change no kernel definition.

## 8. Semantic contracts, verification obligations, representation

### 8.1 Contracts and obligations

| What | Stated as | Discharged by |
|---|---|---|
| Pre/post of a unit | `all τ (imp (holds pre) (holds post))` | `decide` (finite or guarded domains), `bounded`, `leanTerm` |
| Equivalence at function type | `all dom (obsEq (app a #0) (app b #0))`, iterated per curried argument: the `SemEq` form | The same, plus rewrite certificates |
| Instantiation witness | `obsEq (app g p_i) d_i` per witness | Rewrite certificate (beta, after the constructor-value rule) |
| Binding | `bind_sound` (once), plus `I` meets the contract `U` assumes of `op` | The theorem, plus `I`'s own contract |
| Embedding | `embed_frame` (once), plus the lens laws of the specific lens | `decide`/`leanTerm` on the lens laws |
| Machine invariants | `PropRole.invariant`, enforced at runtime by `Semantics.Machine` | Runtime enforcement, or a proof |
| Resources (real time) | `ResourceDecl` with `basis = proven`; for parallel work the `Cost` work/span statement | Steps of a composition ≤ the parts plus the binding overhead (a derived rule for sequencing and binding) |
| Authority | Effective authority of the composed entry ≤ what the target permits | `Authority` (pure), the gate for commands |
| Laws recovered from evidence | `PropRole.property` until proven | Promotion only by checked evidence; `VStatus` never upgraded (`clamp`) |

The pipeline already turns these into transaction obligations: protected contracts, required props, `reverify`
of props reaching changed ids, and equivalence for unauthorized changes. The one change it needs is the
`equivStmt` statement at function type. That is an owner decision because it changes acceptance (section 15).

### 8.2 Representation requirements

1. **Derivation records.** Each derived object gets a value object
   `d.Derivation(rule, inputs : content ids, args, outputs)` of a declared type, exactly as `l2.Translation`
   records `Defined (def, rule)`. Replaying the record must reproduce the outputs byte for byte. Without
   this, NSI cannot treat derived code as free, and closed-world encodings (§4.2) cannot be regenerated when
   their member set changes. This uses `SemObject.value` and needs no kernel change.
2. **Equivalence classes.** A value object `eq.Class(members, representative, relation, evidence)`, where
   `relation` is `equal`, `refines` or `agrees-on(domain)` and evidence carries its status and counts. It
   closes WG-6608 and is what substitution reads.
3. **Policies as data that code can use.** A `value` object becomes visible to code through a derivation
   `value ↦ defn` whose body is the constructor expression of the `DataVal` (`DataVal.toValue`), at zero
   NSI. The alternative, letting `toProgram` expose values, is a change to the kernel's view and is listed
   as an owner decision.
4. **Interfaces derived, never authored** (§6.1). They are cached by `Incr.Cache`.
5. **Moving a unit between stores.** A unit is exported with its closure and content ids and imported under
   a renaming map. Collisions are detected by content, as storage already does for content ids.
6. **Metaprograms quote every object kind they may need to propose.** `quoteObj` is extended to machines,
   propositions and value objects (§4.1.8), so derivations can be written in Noema and stored, not only in
   Lean.

## 9. Discovery

All indexes are derived (cached by `Incr.Cache`, keyed by dependency), never authoritative. A candidate is
accepted only through the obligations of section 8.

| Index | Key | Built from | Finds |
|---|---|---|---|
| Type up to adaptation | Normal form of an arrow: argument order, currying, wrapping in a record, unit fields | `Ty` | Units usable at a use site; the adapter (a permutation is a derived adapter: Eidovra's `Overlay = HardLight` with swapped arguments) |
| Required operations / footprint | Set of `EffDecl` signatures; footprint components | §6.1 | Units that need only what is available; units that write only given state |
| Behaviour fingerprint | Hash of outputs on a fixed seeded probe set per type (edge classes kept, as BRIEF's sampling rule requires), run on the reference machine; for effectful units, under recorded traces | `run`, `Sim.Replay` | Copies regardless of language or constants: the fee copies without a number search; candidate laws |
| Contract | Props mentioning the unit, by statement shape | `PropDecl` | Units satisfying a needed claim |
| Provenance and specification | `l2.link`/`l2.up`, `q.Fact`, derivation records, links to specification ids (Eidovra's REQ/AC, per WG-6584) | Existing objects | What implements a requirement; where a unit came from |

Discovery lowers `⌈log2 |L_τ|⌉`. With all five indexes, `L_τ` is the set of units that match type, footprint
and contract.

## 10. Fundamental mechanisms vs patterns

Fundamental mechanisms:
- application, instantiation and sequencing (kernel);
- effects as required operations (kernel);
- **bind**, **embed** and **generalise/instantiate** (core transformations with theorems);
- substitution under an obligation (pipeline);
- derivation records (convention);
- the discovery indexes (derived);
- evidence and statuses (existing).

Every pattern below is expressed in those terms. None is a privileged construct.

| Pattern | Expressed as |
|---|---|
| Framework, chassis, kit, application skeleton | A unit with many open required operations; using it = binding them. It is a library unit like any other, found by discovery, and costs its selection bits |
| Seed (as a unit of reuse) | A recipe: authored objects + derivation invocations; VISION's lossless seed is the case `L = ∅` |
| Plug-in point, extension point, open trait | A required operation with several bindings, dispatched by a unit that is *derived* over the member set (the Rust `dyn` sum regenerated by its derivation record when a member is added; zero NSI) |
| Dependency injection, configuration | Bind / supply policy |
| Middleware, decorator, interposition, mocking | A binding whose implementation performs the same operation again (wraps it) |
| MVC / functional core with imperative shell (Eidovra `transition`) | A machine whose effects are a command vocabulary (`cmdschema`) bound to a trusted runtime through `Gate.filter` |
| Pipeline (compiler passes, render passes) | Sequencing of units over values or arrays; fusion is rewriting |
| Actor, service, distributed system | Units with `send`/`recv` operations, bound to a network runtime (trusted) or to `Sim.Sched` (evidence) |
| Product of machines, subsystems | A derived product machine, plus embed |
| Library of language models (`rust.std.*`, JS models) | Units with agreement evidence, substituted for required operations |

The table derives a framework as "a unit with open required operations". So a framework appears where it
follows from the architecture, as the brief requires, and is never assumed.

## 11. Levels and application categories

**Recursion.** The interface of a composite is derived the same way as the interface of its parts. Binding
`op` removes `op` from the required set and adds the operations the implementation requires. So composition
closes at every level:

| Level | Unit | Typical operator |
|---|---|---|
| Operation | `primitive` object (reference definition + fast path + agreement) | Substitute (fast for reference) |
| Function | `defn` | Apply, generalise, bind |
| Stateful component | `machine`, or a state-threading function | Embed, product |
| Application | A machine whose remaining operations are host commands | Bind to the trusted runtime (gate) |
| Distributed system | A set of machines with `send/recv` | Bind to a network or to `Sim.Sched` |

**No privileged category or runtime.** A runtime is only a binding target: host operations under `Authority`,
a trusted runtime listed in the trusted base, or a simulator. Applying this to each category:

| Category | Its distinguishing need | Where it lives |
|---|---|---|
| Interactive / graphical (Eidovra) | Input as commands, a view model as output, GPU work | Command schema + gate; the view is a pure function; GPU placement by the compiler |
| Computational pipeline (nyn compiler, bake) | Throughput, determinism | Sequencing over arrays; `Cost` work/span; schedule independence (`Parallel`) |
| Distributed service (Quarry server and C# service) | Concurrency, partial failure | `send/recv`, `Sim.Sched` with seeded faults; invariants checked in simulation (`boundedVerified`) |
| Real-time (frame budget) | Bounded steps per tick | `ResourceDecl` proven, composed by the derived rule; measured wall time stays `measured` |
| Headless executable | Exit code, files | Host file operations under authority (`exec.native` input, file executor) |

None of these needs a construct the others lack.

## 12. The kernel: support, limitations, extensions

| Limitation (shown in §4) | Extension | Changes kernel or trusted base? |
|---|---|---|
| Function-level equivalence statement is weak (§4.1.1) | `equivStmt` generates the `SemEq` form at arrow types | No kernel change; changes commit acceptance: **owner decision** |
| No stored handler (§4.1.3) | `bind` transformation + `bind_sound` | No |
| No state embedding (§4.1.6, §4.2 Ghidra/heap) | Footprint inference, `embed` + `embed_frame`, derived product machines | No |
| Beta only for `lit`/`fn` (§4.1.7) | Base rule: beta with a closed constructor value (`con` of value forms), with its bisimulation case in `Rewrite.Bisim` | No (a new verified rule in the registry) |
| Metaprograms cannot propose machines, props, values (§4.1.8) | Extend `quoteObj` / `meta.Obj` | No |
| `decide` cannot enumerate guarded fixed-width domains (§4.1.9) | Enumerate a fixed-width type under a guard `imp (holds g)` when `g` bounds it within a budget, with a soundness theorem | No |
| Data invisible to `ref` (§4.1.4) | Derivation `value ↦ defn` now; alternatively `toProgram` exposes values | The alternative changes the kernel's view: **owner decision** |
| Closed-world translator encodings (§4.2) | Derivation records; the encodings become re-runnable derivations | No (plugins) |
| Effect lists cannot be abstracted (§4.1.2) | Effect variables in `Ty.arrow` | **Kernel: owner decision**, deferred (§15) |
| Heterogeneous open collections (`type:cell-generic`, open `dyn`) | Existential types (`docs/design/kernel-proposal-existential-cells.md`, option 3) | **Kernel: owner decision**, deferred |
| No stored refinement claim (§4.1.5) | `PropExpr.refines` | **Kernel (Graph/Object encodings): owner decision**, deferred |
| SPIR-V and NMIR have no layer-3 meaning (§4.2) | Translate NMIR and kernel HIR to layer 3 | No (plugin); SPIR-V semantics is not proposed |

What the kernel supports unchanged:
- typed effects with authority;
- rank-1 polymorphism (enough for signature records of pure functions);
- value objects for every new relation;
- transactions with dependency-aware obligations;
- three-way semantic merge;
- incremental derivation;
- the deterministic simulator;
- the cost model.

## 13. Alternatives rejected, compared by NSI

| Alternative | NSI consequence | Verdict |
|---|---|---|
| **Predetermined organizational units** (seeds, kits, chassis, frameworks as constructs) | A category the units did not anticipate needs a new unit to be authored first; NSI includes building it. Where one exists, it costs the same selection bits as an ordinary unit (§10) | Rejected as constructs; kept as patterns |
| **Copy and adapt** (textual reuse) | The first use is cheap (the diff). Each later fix costs `k·δ` over `k` copies, and the link and evidence are lost: the nine fee copies, four of them wrong | Rejected; de-duplication up to equivalence instead |
| **A module system in the kernel** (signatures, functors) | For pure units, the same NSI as a signature record passed as a parameter (§6.2). Adds kernel and trusted base | Rejected; existentials deferred to evidence |
| **First-class handlers in the kernel** (`Expr.handle`) | Same NSI as static `bind` for every static composition. Gains only rebinding at run time | Deferred (§15) |
| **Synthesis first** (generate from the specification) | NSI is the specification alone, the minimum. But VB is the whole program, and ingested code's existing agreement evidence is discarded | Rejected as the default; used for the residue (§6.4) |
| **An IDL component model** (declared interfaces) | Every unit pays for an authored interface | Rejected; interfaces are derived (§6.1) |

## 14. Validation subjects

Figures marked *estimated* are counts read from the sources. They are not `Canon.encode` measurements; the
measured figures come from the first recipes built (section 16).

### 14.1 Quarry fees and ledger (extraction from code not designed for reuse)

- **Library after extraction:**
  - the unit `fee.quote` (mechanism) with policy `P_fee`: 4 class bases, 3 tier discounts, unit 15, range
    1..1440, weekend 120/100, 2 flag bits, 4 error codes;
  - an equivalence class with 5 members (four as derived adapters of one body, plus Python at
    `boundedVerified`);
  - a separate legacy class with 4 members;
  - the booking core `decide` with the refusal table as policy;
  - required operations for SQL and the culture;
  - the ledger invariant.
- **Target: the fee rule of a second site with one extra tool class.** For example, class 4 at 500 cents per
  started 15 minutes, weekend factor 150/100.
  - Recipe: select `fee.quote` and supply `P_fee` with one entry added and one value changed.
  - NSI, estimated: one reference, chosen among the units of type `u32⁴ → i64` with a matching footprint (one
    candidate class after de-duplication, so close to 0 bits), plus 2 integers of data (a few bytes in the
    compact `DataVal` encoding).
  - From scratch, the whole rule is authored: estimated 16 statements in its Python form. Copy and adapt has
    the same first NSI as the recipe but creates a tenth copy.
  - VB: the witness for the instantiation (a rewrite certificate, after the constructor-value rule), plus
    re-running the existing laws on the new domain (`decide` once guarded enumeration exists:
    5 × 1440 × 3 × 4 = 86,400 points).
- **Target: a booking service with one new rule.** For example, tier 0 may not book class 3.
  - NSI: one predicate, one error code, and its position in the rule order. All three are policy data plus a
    small predicate.
  - The mechanism, the SQL binding and the ledger are reused.

### 14.2 An Eidovra slice (interactive, graphical)

The slice: the 19 blend modes and the source-over composite (`raster/blend-modes.md`, `raster/compositing.md` of
the Eidovra specification), and one editor command through `transition` (`architecture/transition.md`).
- **Genuinely new:** the formulas the specification states. The specification is the authority for them, so
  they are charged as authored.
- **Reused or derived:**
  - The 15 separable modes are one lifting `lift3 f` over channels (a derived pattern, its selection bits
    only).
  - `Overlay(cb, cs) = HardLight(cs, cb)` is a derived argument permutation, at zero NSI beyond its
    reference.
  - `Darken`/`Lighten` are kernel `min`/`max`.
  - `div255`, `divr` and `div255s` are written once and referenced by every mode.
  - The dispatcher is a machine with the command vocabulary as a `cmdschema`, so `authorize` and
    `authorize_effects` map to `Authority` and `Gate.filter`.
  - Ordered maps come from `Noema.Lib.Map`, already in the ingest subset.
- **NSI, estimated:**
  - the 15 separable formulas and the 4 non-separable helpers as stated, plus the `transition` steps that are
    Eidovra policy (the order of the 10 steps of §2 of the dispatcher, the error codes);
  - not the map, history, authority, gate or command plumbing.
- **VB:**
  - pixel-level laws (result range `0..=255`, INV-RAS-030), by guarded enumeration over `u8` pairs (65,536
    points per mode);
  - agreement of the emitted Rust and WGSL with the reference machine (per WG-6288 and WG-6580).

### 14.3 nyn's renderer pipeline (computational, GPU)

- **Precondition, not a composition gap:** NMIR and kernel HIR at layer 3 (§5.3).
- **Target: a new post-process pass over the existing frame.**
  - NSI: the pass's kernel body, plus one render-graph pass record (data).
  - Reused: the graph parser (already Noema definitions), resource declarations, the submission path and the
    fused neighbours (derived by rewriting).
- **VB:**
  - per-function agreement with the reference machine, as for every emitted target;
  - the golden frames, which stay a coordinator run.

### 14.4 A distributed, real-time case: Quarry's concurrent booking

The claim `booking.concurrent-one-wins` (`plugins/query/expected/quarry-gaps.txt`, claims) involves two
services, the Rust server and the C# service, writing one SQLite file.
- **Composition:**
  - bind the booking core's SQL operations to a database machine model, with the `IMMEDIATE` transaction as
    one transition;
  - give each service its own process in `Sim.Sched`;
  - give the services `send/recv` for HTTP.
- **NSI:**
  - the database model is new once, then shared by every SQL-using unit (the C# rules,
    `/reports/fees`);
  - the claim itself;
  - nothing for the services, which are extracted.
- **VB:** `boundedVerified` by seeded exploration of interleavings; the real services stay acceptance tests.
- **Real-time variant:** a `ResourceDecl` steps bound on `decide`, composed with the binding overhead.

## 15. Open questions and owner decisions

**Owner decisions**, each with a recommendation:

1. **Strengthen the equivalence obligation at function type** (`Txn.equivStmt` →
   `all dom (obsEq (app a #0) (app b #0))`, iterated per curried argument).
   - Affects: commits that change a function body without authorization. Today they can pass on a statement
     that holds for every pair of bodies.
   - **Recommendation: adopt.** It is a correctness fix, and substitution depends on it.
2. **Make `bind`, `embed` and generalisation with witnesses core transformations, each with a theorem proved
   once, rather than kernel constructs.**
   - **Recommendation: adopt.** There is no kernel change and they serve every application category.
3. **Data visible to code.** The options are a derivation `value ↦ defn` (no kernel change) or `toProgram`
   exposing values (a change to the kernel's view).
   - **Recommendation: the derivation.** Revisit only if the duplicated encodings become measurably large.
4. **Effect variables in `Ty.arrow`** (kernel).
   - **Recommendation: defer.** Static binding produces effect-specialised copies as derivations, at zero NSI.
   - Trigger: the count of derived effect-specialised copies, together with the refusals
     `js.refused.callback-effect` and `type:closure-fnmut`, shows storage or checking cost that matters.
5. **Existential types** (kernel).
   - **Recommendation: defer**, as `kernel-proposal-existential-cells.md` already does. Open extension points
     are served by regenerated dispatch.
   - Trigger: rebinding at run time (hot-loaded plugins) is needed.
6. **`PropExpr.refines`** (kernel encodings).
   - **Recommendation: defer.** Pre/post contracts and function-level equivalence cover the subjects above.
   - Trigger: a specification that allows nondeterminism or partiality has to be stated as a stored claim.
7. **Derivation records and equivalence classes as declared value types** (`d.Derivation`, `eq.Class`).
   - These are not kernel changes, but they fix how NSI is accounted for in the store.
   - **Recommendation: adopt.** `eq.Class` closes WG-6608.

**Open questions:**

- **Typed observational equivalence.** Environments may answer requests with ill-typed values, which makes
  laws such as `x + 0 = x` false for variables (`Noema/Rewrite/Sound.lean` header). Should claims over
  effectful units quantify only over well-typed environments (`HandlerWT`, `Noema/Sim/Drive.lean:251`)? That
  would change `PropExpr.denote` (kernel semantics). **Recommendation:** first measure how many recovered
  laws fail only because of this. Bring a proposal to the owner if the number is material.
- **Selection cost in NSI.** Is `⌈log2 |L_τ|⌉` the right charge, or should discovery be charged by the index
  path actually taken? **Recommendation:** keep `log2 |L_τ|`. It is computable from the indexes and penalises
  libraries that cannot be searched.
- **Legacy fee class.** Is it the rule's mechanism with rounding to nearest? **Recommendation:** test it on the
  sweep's 5,040 points before merging the classes.
- **Granularity of Rust extraction.** Blocks are definitions (`::bb<n>`). Should extraction reassemble bodies
  before slicing? **Recommendation:** slice at block level (the closure already includes the blocks), and
  reassemble only for printing.

## 16. Order of work, by dependency

Each item lists what it needs first. It does not say how long anything takes.

1. **Owner decision 1** (equivalence at function type) and the **constructor-value beta rule**. These are
   independent, and substitution and generalisation witnesses rest on them.
2. **Derivation records and `eq.Class`.** They need nothing. They make NSI computable and close WG-6608.
3. **Discovery indexes:** type up to adaptation, footprint, and behaviour fingerprint. They need 2 (to record
   what they find). The fingerprint index needs the guarded `decide` enumeration only for promotion, not for
   indexing.
4. **`bind` with `bind_sound`.** It needs nothing above. It unblocks the Quarry booking subject and the
   Ghidra unknowns.
5. **Footprint inference and `embed` with `embed_frame`.** They need 4 for units whose footprint includes
   operations. They unblock the Ghidra and Rust-heap subjects.
6. **Generalisation with witnesses, and policy as derived definitions.** These need 1 and 2. They unblock the
   fee subject.
7. **Wider `quoteObj`.** It needs nothing. It lets derivations 2–6 be written in Noema and stored.
8. **Validation subjects:**
   - fees and booking after 4–6;
   - the Eidovra slice after 4 and WG-6584;
   - the nyn pipeline after NMIR and kernel HIR reach layer 3;
   - concurrent booking after 4 and a database model.

   Each subject records its recipe's measured NSI and its VB beside the estimates of section 14.
