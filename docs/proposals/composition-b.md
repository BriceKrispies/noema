# Composition and synthesis, derived from the construction loop (WG-6612, proposal B)

This note answers the owner's brief for a general software composition and synthesis architecture. It starts from what an
agent does when it builds something: it holds a goal, it looks in the store for what already satisfies parts of the goal,
and it writes the rest. The question it asks of every representation choice is whether that choice makes *"what already
exists that satisfies this?"* decidable or cheap to search, and whether it lowers the information the agent must add.

The conclusion, in short:

- The kernel already holds almost everything the loop needs. Definitions, generic instantiation, application,
  propositions, evidence, checked transactions, impact sets and authority closures are all there. The architecture adds no
  new kind of program unit.
- What is missing is mostly **derived and untrusted**: indexes that identify objects by structure (not by name), by
  behaviour (fingerprints on fixed probes), by type up to unification, and by stated laws. There is also a **goal**, which is a
  draft snapshot holding *holes*, written as existing objects.
- The thing synthesised is the **residual**: the holes left after the best composition plan, each with the specification
  carried back to it from the goal.
- Composition has five mechanisms: fill, instantiate, abstract, rewrite and translate. Everything else, including pipelines,
  actors, adapters, frameworks and "chassis", is an ordinary generic definition built with those five. Such definitions are
  discovered and reused like any other object.
- Two kernel extensions are justified against limitations shown in the code, and both are owner decisions. The first is
  effect variables on arrows. The second, deferred until a measurement asks for it, is in-language effect handlers. The
  other changes do not touch the kernel.

## 1. The construction loop

```
goal G  ──►  search the store L for objects that satisfy parts of G
        ──►  choose a plan: a composition term over L with holes
        ──►  carry G's specification back to each hole (the residual)
        ──►  for each hole: recurse (search again with the hole as the goal), or synthesise it
        ──►  submit one transaction Δ; the pipeline checks types, authority and every obligation
```

The loop is recursive: a hole is itself a goal. The same steps apply whether the hole is "an integer rounding function"
or "the booking service". Nothing in the loop depends on the level of abstraction. That is how the brief's "recursively at
arbitrary levels" is met without a hierarchy of unit kinds.

The loop needs four things from the representation:

1. **A goal must be data in the store.** Without that, search, planning and checking cannot be written as Noema
   definitions and queries.
2. **"Satisfies" must be checkable.** Every match the search proposes must be confirmed by evidence the pipeline accepts,
   never by the index that found it.
3. **Search must be indexable.** For each kind of goal fact (a type, an example, a law, a reference behaviour) there must be
   a key under which the store's objects with that fact are listed.
4. **The remainder must be measurable.** The agent must be able to compare plans by how much they leave to write.

The rest of this note derives each of these.

## 2. The measure: genuinely new semantic information

### 2.1 Definition

Fix the following:

- **The library `L`.** A `Snapshot` (`Noema/Graph/Object.lean`) at some revision.
- **The decoder `T`.** The Noema build at a content id: the kernel, the checkers, the rewrite registry
  (`Noema.Rewrite.registry`), the dialect translators and the index builders of §5. This is the rule `docs/VISION.md` already
  states for seeds: *"Seed size is counted with the decoder (a Noema version fixed before compression); anything added to
  the decoder afterwards is charged to the seed."*
- **The goal `G`.** A set of objects, written as in §4.1.

A **construction** is a transaction `Δ : List Op` (`Noema/Txn/Op.lean`) that meets two conditions:

- the pipeline (`Noema/Txn/Pipeline.lean`) accepts `applyOps (L ∪ G) Δ`, with every goal contract at a status the policy
  accepts;
- no hole is reachable (`Snapshot.closure`, `Noema/Graph/Deps.lean`) from the goal's roots.

**Cost of one object.** For each object `o` that `Δ` puts, the cost `c(o)` is `8 · |encObject o'|` bits, where
`encObject` is the canonical encoding (`Noema/Graph/Canon.lean`) and `o'` is `o` with these replacements:

- every reference to an object of `L` (an `Expr.ref d`, a `Ty.adt n`, an effect id) becomes a token of `⌈log₂ |L|⌉` bits,
  in place of the bytes of its name;
- every new identity introduced by `Δ` becomes a token of `⌈log₂ |L ∪ Δ|⌉` bits. Names are not semantics.

**Cost of a construction.**

```
N(Δ | L, G) = Σ c(o)   over objects o put by Δ, except:
              · an object whose structural identity (§5.1) equals that of an object of L costs one token;
              · a derivable object costs 0: one that T regenerates from L ∪ G and the rest of Δ (l2.link / l2.up
                objects, q.Fact objects, index entries, `decide` and `bounded` evidence, and `rewrite` certificates
                that T's bounded search (`Noema/Optimize/Search.lean`) finds under a budget fixed in T);
              · `leanTerm` proofs are charged at their bytes, because a proof is information the agent supplied;
              · an `assume` costs its bytes and is also entered in a separate trust ledger (§2.3).

N(G | L) = min over constructions Δ of N(Δ | L, G)
I_spec(G | L) = the same cost applied to G's own objects (a goal contract that restates one already in L costs a token)
```

`N(G | L)` is the quantity the architecture minimises. `I_spec + N` is the total new information an agent and its user
supply between them.

The minimum cannot be computed. What can be measured is `N(Δ)` for a construction someone actually produced. Every valid
`Δ` gives an upper bound, so the measure is used comparatively: for the same `G` and `L`, which architecture allows the
smaller valid `Δ`?

A refined variant, `N_τ`, charges a reference only `⌈log₂ k⌉` bits, where `k` is the number of objects of `L` whose type
unifies with the type expected at that position. It rewards references the context almost determines. It needs the
type index of §5.2. `N` is used below because it needs only `|L|` and the encoder.

### 2.2 Why these rules

- **Canonical encoding as the unit.** It exists, it is injective (`Canon.encObject_injective`, the basis of
  `Hash.sameContent_iff`), and it is the same for every source language. Source text is not, because layer 1 keeps
  comments and formatting by design.
- **References cost bits.** Choosing one object out of `L` is a choice, and the information in a choice is the logarithm
  of the alternatives. Without this charge, a construction made of a thousand references would look free.
- **Derivable objects are free.** Anything `T` regenerates is not new. This is the seed principle again: layers 2 and 3,
  build outputs and baked data are regenerated, not stored.
- **Changes to the decoder are charged.** If they were not, the cheapest way to "construct" an application would be to add
  a generator for it to `T`. That is exactly the predetermined-unit trap the brief warns against, and the charge makes it
  visible: a privileged construct costs its full size in `T` and is repaid only if many goals use it.

### 2.3 What the measure deliberately does not count

- **Search effort** (tokens spent, candidates examined). That is cost, not information. It is reported beside `N`.
- **Trust.** An `assume` (`Evidence.assume`, `Noema/Graph/Object.lean`) or a new `foreign` object makes `Δ` shorter by
  moving a claim out of the checked part. The trust ledger counts these per construction (`VStatus.assumed`, foreign symbols,
  `runtimeEnforced` contracts). Plans are compared on `N` only among plans with the same ledger, or the ledger difference is
  stated.

### 2.4 Measures considered and rejected

| Measure | Why rejected |
|---|---|
| Lines or tokens of source | Depend on the language and the formatting; layer 1 keeps both by design, and a Rust line and a Noema node are not comparable. |
| Number of new definitions | One large definition counts the same as one small one; inlining games it. |
| Kolmogorov complexity of the program given the library | Cannot be computed. `N` is a computable upper bound on it, for a fixed decoder `T`. |
| Bits of specification not entailed by the library, alone | Entailment cannot be decided in general, and implementation bits are real whenever synthesis is not automatic. `I_spec` keeps the specification side, measured syntactically up to structural identity. |
| Agent tokens or wall time | Measure search effort, not information, and depend on the agent. |

## 3. What the kernel gives, and where it stops

### 3.1 Already there, used as is

| Need of the loop | Kernel object | Where |
|---|---|---|
| Typed terms, application, abstraction, local binding | `Expr` (`fn`, `app`, `letE`, de Bruijn `var`) | `Noema/Core/Syntax.lean` |
| Parameterisation over types | `DefDecl.params`, `Expr.ref d targs`, `Ty.subst` | `Syntax.lean`, `Typing.lean` (`HasType.ref`) |
| Data composition | `Ty.adt`, `Expr.con`, `Expr.case`, `TypeDecl` | `Syntax.lean` |
| Data-parallel bulk work (and so GPU placement) | `Prim.arrMap`, `arrFold` on pure arrows | `Syntax.lean`, `Noema/Core/Arr.lean` |
| Boundary to the world | `Expr.perform`, `Step.request`, `resume`; configurations are plain data | `Noema/Core/Machine.lean` |
| Stateful components with checked invariants | `MachineDecl`, `TransitionDecl`, `applyTransition` | `Graph/Object.lean`, `Noema/Semantics/Machine.lean` |
| Contracts | `PropDecl` with `PropRole.contract`, `PropExpr` (`holds`, `all`, `obsEq`, `imp`, `and`) | `Graph/Object.lean`, `Noema/Proof/Prop.lean` |
| Evidence, never trusted | `Evidence` (`decide`, `bounded`, `leanTerm`, `assume`, `rewrite`), `VStatus`, `clamp` | `Graph/Object.lean`, `Noema/Proof/Obligation.lean`, `Noema/Optimize/Cert.lean` |
| Equivalence and refinement | `ObsEq`, `SemEq`, `Refines`, `CObsEq`, `behave`, `EffEnv` | `Noema/Semantics/Equiv.lean` |
| Sound rewriting with certificates | `RewriteRule`, `registry`, `checkCert_obsEq` | `Noema/Rewrite/Rules.lean`, `Optimize/Cert.lean` |
| Checked change | `Txn`, `problems` / `analyse` / `obligations` / `verify` / `commit`, `authorizedChanges` | `Noema/Txn/Types.lean`, `Txn/Pipeline.lean` |
| Impact of a change | `Snapshot.dependents`, `Snapshot.affected`, `Snapshot.closure` | `Graph/Object.lean`, `Graph/Deps.lean` |
| Authority of a composition | `Analysis.newHostOps`, `Role.hostOps`, `authorize` (default deny), the command `Gate.filter` | `Txn/Types.lean`, `Noema/Authority/Policy.lean`, `Noema/Gate/Filter.lean` |
| Language links | `Noema.Layer2.Dialect`, `l2.link`, `l2.up` (`Defined (def, rule)` / `Refused`) | `Noema/Layer2/Contract.lean` |
| Cross-language relations | `q.Fact` (`calls`, `reads`, `writes`, `provides`, `consumes`, `effect`) and `Unknown` | `Noema/Query/Model.lean`, `Query/Engine.lean` |
| Deterministic simulation of many processes | `Sim.Sched` (virtual time, seeded choice, faults, causal log) | `Noema/Sim/Sched.lean` |
| Resource contracts | `ResourceDecl` (`steps`, `allocations`, `stackDepth`, `effectCalls`; `basis`) | `Graph/Object.lean` |
| Live state across revisions | `Deployment`, `activate` with migration, `rollback` | `Noema/Deploy/Model.lean` |
| Programs as data | the `meta.` package, `Meta.Propose` (results are proposals, never applied directly) | `Noema/Meta/Package.lean`, `Meta/Propose.lean` |

### 3.2 Limitations, each shown in the code

Each limitation below is named for what it blocks in the loop.

**Identity is by name, so the store cannot see that it already holds something.**
`Hash.contentIdOf o = ⟨sha256Hex (encObject o)⟩` (`Noema/Graph/Hash.lean`). An `Expr.ref d` inside `o` is encoded as the
*string* `d`. `docs/SPEC.md` §3 says so outright: "content ids hash the referenced *ids*, never referenced contents".
As a result:

- two identical helpers under different names get different content ids;
- so do two callers that differ only in which of those helpers they call.

Across ingested languages, every copy of a rule is distinct content, so the store cannot deduplicate them.

**No stored relation says that two definitions behave the same.**
The Quarry gap report records this as `no-same-rule-relation` (WG-6608): *"copies of the fee rule are found by a number
search; no stored relation or matrix links definitions that agree"*. The search it refers to is `literalHits`
(`Noema/Query/Census.lean`). The agreement matrix exists only as script output: `plugins/query/gaps/fee`, the
`fee-agreement` section of `plugins/query/expected/quarry-gaps.txt`.

**Normal forms identify too little to be the search key.**
The designated normaliser `NStep` (`Noema/Rewrite/Normal.lean`) does only two things:

- constant folding of non-failing primitives;
- `if true` and `if false`.

The whole registry has ten rules: `ruleIteTrue`, `ruleIteFalse`, `ruleLetElim`, `ruleBeta`, `ruleCaseCon`, `ruleFold`
and four integer identities (`registry`, `Noema/Rewrite/Rules.lean`). Two independently written implementations of the
same rule almost never normalise to the same term. Normal forms are a useful first key, but behaviour must be indexed
separately.

**The verified decision procedure stops at `bool`, `unit` and finite ADTs.**
`enumTy` (`Noema/Proof/Decide.lean`) refuses with an error for:

- `int`, `str`, `u64`, `bytes`, `char`, floats, arrays, type variables and functions;
- every fixed-width integer ("fixed-width integer types are not enumerated"), `u8` included.

Primitive agreement already enumerates `u8` and `u16` domains, up to 65,536 argument tuples (`Noema/Primitive/Agreement.lean`).
The general procedure does not.

**Arrow types carry concrete effect lists, so generic code is copied once per effect set.**
The constructor is `Ty.arrow (dom) (eff : List EffId) (cod)`, and `Ty.subst` (`Noema/Core/Syntax.lean`) substitutes type
variables but leaves `eff` untouched. No definition can be generic in the effects of a function it takes. The Rust
translation works around this (`docs/design/rust-translation.md`, "Effects and inputs on the NMIR path"): *"A
standard-library model given an effectful closure uses its `@eff` variant, which `harness/lift.py` generates with the
program's full effect list; a function with fewer effects is wrapped up to that list where it is passed."*

Each `@eff` variant repeats a model's information, and each wrapper is glue. Under §2, both are charged.

**Effect handlers live outside the store.**
`Noema.Sim.Drive` defines `structure Handler (σ : Type) where handle : σ → EffId → Value → σ × HandlerResult`
(`Noema/Sim/Drive.lean`). That is a Lean value, not a Noema object. `Sim.Sched` answers `sim.send`, `sim.recv`, `sim.choose`
and `sim.now` in Lean code too. An adapter that connects one component's requests to another component therefore lives in
`T` (charged in full) or in the host. It cannot be queried, proved or reused as a Noema definition. `Expr` has `perform`
and no construct that handles a request (`Noema/Core/Syntax.lean`).

**A deployment is one machine.**
*"A `Deployment` is a running instance of one machine of a snapshot"* (`Noema/Deploy/Model.lean`). Nothing places a
composition of components on several hosts, and nothing derives the network authority one placement needs.

**Contracts over effectful code must go through a pure view.**
`holds e` is true only when `e` runs to `true` with no effect request (`Noema/Proof/Prop.lean`). Equivalence observes every
closure as the same opaque `ObsVal.fn` (`Noema/Semantics/Equiv.lean`, "Observations"). A contract about an effectful or
higher-order component has to be stated in one of two ways:

- over a pure step function;
- by `obsEq` against a reference under every `EffEnv`.

This shapes the component pattern of §4.3. It does not call for an extension.

**Metaprograms can propose only definitions, types and effects.**
`Meta.Propose`: *"Only definitions, types and effects are quotable (`Noema.Meta.quoteObj`), so only they can be proposed."*
A synthesiser written in Noema cannot emit the contract of the hole it fills. This is minor: the agent's transaction
carries the contracts.

**Several layer-3 gaps block the validation subjects.**

- **No layer-3 translation for NMIR.** The dialect table in `docs/plugins.md` says of `nmir`: "none declared: no translation
  to layer 3 exists yet".
- **SPIR-V has no semantics.** `SemObject.spirv` is opaque bytes.
- **Partial layer 3 for Quarry.** C# has 17 of 35 member bodies (WG-6605). TS and Python have 9 of 59 and 1 of 71
  (WG-6604). Two Rust blocks of `quote` are left undefined (WG-6598).

The architecture does not depend on these gaps being closed. The subjects in §8 show how much each gap costs under the measure.

## 4. The minimum abstractions

There are four abstractions. Each follows from a step of the loop, and each is either an existing object or a convention
over existing objects.

### 4.1 Goal and hole (from step 1: the goal must be data)

A **hole** is a `defn` (`DefDecl`) with a declared type and the body `Expr.fail τ "hole"`. It type checks today, because
`HasType.fail` gives `fail` any type (`Noema/Core/Typing.lean`). Its id lies in the goal's namespace.

A **goal** is a draft snapshot made of the holes plus three kinds of object:

- **Contracts.** `PropDecl` objects with `role := .contract` that mention the holes. Their dependencies make the link, so
  no new field is needed.
- **Examples.** These are contracts too, of the form `holds (eq (app hole x) y)`, or `bounded` evidence rows. They are not
  a second kind of specification.
- **Reference behaviours.** These are `obsEq hole r`, where `r` is a library definition or an executable specification
  (`SemEq` for functions).

Two further things go with a goal:

- an **authority bound**, the `Role.hostOps` of the committing role (`Noema/Txn/Types.lean`);
- optional **resource bounds** (`ResourceDecl`).

A goal can be informal at first, in two ways:

- **A goal given by example** is just a set of `holds` contracts on concrete inputs.
- **A goal given in prose** becomes one only after the agent writes it as such objects. The prose itself is not
  checkable, and §2's `I_spec` charges its translation.

A goal is previewed with `Txn.draft := true` or committed on a goal branch whose policy has `requireProofs := false`. The
pipeline's `obligations` stage then lists exactly the open work. Holes need no kernel construct. Whether to make them one is
open question Q1.

### 4.2 Contract plus evidence (from step 2: satisfaction must be checkable)

These are the existing `PropDecl`, `EvidenceDecl` and the `Verifier` behind them. The loop adds no proposition form:

- **`Refines` is not needed as a proposition.** The machine is deterministic (`converges_unique`). For a deterministic
  specification, refinement adds nothing beyond equivalence except permission to diverge. "Don't care" behaviour is better
  stated as a predicate (`all x, imp (pre x) (holds (post x (f x)))`), which `PropExpr` already expresses.
- **An existential quantifier is not needed.** Goals ask for a definition, and the definition is the witness.

### 4.3 The component: a pattern, not a construct (from the recursion requirement)

The loop composes things that have internal state and talk to the outside: services, editors, render loops. It needs one
shape that every composition operator can treat alike. The shape that follows from the kernel's rules is the **pure step
function**:

```
step : pair σ In  -[]->  pair σ (list Out)
```

Four observations single it out:

- **It is already the convergent shape.** The command gate hosts *"a program hosted as a pure step function [that] emits
  commands"* (`Noema/Gate/Filter.lean`). Eidovra's canonical transition is `transition(state, envelope) -> (state,
  Vec<Effect>)` with effects as data (Eidovra spec, `architecture/contracts.md` §4, §5). The Rust translation threads an
  explicit heap through every body ("Heap threading", `docs/design/rust-translation.md`), which is state passing.
- **It is pure.** `holds` contracts, `decide` and `bounded` evidence, and `SemEq` apply to it directly, which works around
  the observation limitation of §3.2.
- **It needs no effect polymorphism.** Combinators over pure arrows (`.arrow t [] s`) are writable today as generic
  `DefDecl`s.
- **`MachineDecl` is one presentation of it.** A machine whose single transition takes a sum-typed parameter is a step
  function with guard and invariants. So the kernel's machine is kept as a view, not as a separate unit.

A component's state type `σ` shows in its type. That would make the type index distinguish components that behave the same
with different state. The fix needs no existential types, which `docs/design/kernel-proposal-existential-cells.md` defers.
The **observable behaviour** of a component is its unrolled stream function
`unroll step s₀ : list In -[]-> list (list Out)`, in which `σ` does not appear. The type and behaviour indexes (§5) key
components by that.

A plain function is the stateless component (`σ = unit`, one output). So "individual computational operation" and
"complete application" are the same thing at two sizes. This is the recursion the brief asks for, and it uses no new
construct.

### 4.4 The boundary (from the authority rules)

Effects reach the world only at the edge of a composition. Two existing mechanisms cover the two kinds of effect:

- **`perform`-style code.** Its authority is the closure of the host operations it references. The pipeline computes this
  already (`Analysis.newHostOps`, checked against `Role.hostOps`), and `authorize` decides it at run time (default deny).
- **Step-style code.** Its output commands pass through `Gate.filter` against a `CmdSchemaDecl` and the policy's grants.

The authority of a composite is the union of what its parts reach. It is computed from the dependency closure, never
declared. This is how default-deny survives composition without a new mechanism.

## 5. Discovery: making "what already exists?" decidable or cheap

### 5.1 The index tower

Each level is a **derived object** under a reserved prefix (`ix.`, regenerated by `T`, free under §2). No level is ever
evidence. A hit is a *candidate*, and it is confirmed by checked evidence before a plan uses it. The rule is the same one
`docs/SPEC.md` §3 applies to content hashes: an index, never proof of equality.

| Level | Key | Decidable? | Cost per object | Confirmation of a hit |
|---|---|---|---|---|
| Structural identity | `sid(o)`: the hash of `encObject o` with each reference replaced by the `sid` of its target. Mutually recursive groups are hashed as one strongly connected component (the planner's `sccOf`, `Noema/Incr/Plan.lean`), after `norm` (`Rewrite/Normal.lean`) | Yes, exact | One encode per object | `sameContent` of the substituted forms (`Hash.sameContent_iff`): a proof of equality up to naming |
| Type | The signature with type variables renumbered, the effect list sorted, `unit` arguments dropped, and the argument order normalised for first-order tuples. Components are keyed by their unrolled type (§4.3) | Exact lookup yes; generic candidates by first-order unification. This is new code, but small: the kernel has substitution and its laws (`Ty.subst`, `Ty.subst_subst`, `Noema/Core/TySubst.lean`) and no unifier | One `infer` | The type checker on the filled plan |
| Behaviour | A **fingerprint**: the SHA-256 of the observed outcomes (`Value.observe`, `behave` under a fixed canonical `EffEnv`) on a **probe set** fixed in `T` per type. The probes are sampled by the rule the BRIEF already sets for sweeps: edge classes in both operand positions, fixed seed | Yes, under fuel; exhaustion is its own outcome, not a match | Runs on the probe set | `obsEq` or `SemEq` with `decide` (finite domains), `bounded` (where a counterexample is a sound disproof, `checkEvidence_disproven_sound`), `rewrite` certificates or `leanTerm` |
| Laws | Each contract normalised and keyed by its shape with the subject abstracted: for example "associative", "identity element", "inverse of", "monotone in argument i", "idempotent step" | Yes, syntactic | Per proposition | The law's own evidence status |
| Equivalence classes | A union-find over pairs with `obsEq` / `SemEq` evidence at `proven` or `boundedVerified`, each edge carrying its status and count (WG-6608's "same-rule relation with agreement counts") | Yes | Per evidence object | Already evidence, kept at the weakest status on the path (`clamp`) |
| Provenance and relations | `q.Fact` and `l2.link` (existing) | Yes | Existing | Existing |

Two properties make the tower sound, and cheap where it can be:

- **The keys are monotone in information.** Structural identity implies behavioural identity, which implies type
  compatibility. A search narrows from the cheapest key down, and every hit at a lower level is a candidate at the levels
  above.
- **Fingerprints are only one-way evidence.**
  - Different fingerprints *disprove* equivalence soundly: the probe that differs is a counterexample, the same argument as
    `bounded`.
  - Equal fingerprints only *propose* it.

  So the behaviour index can never wrongly merge two definitions. It can only fail to separate two that the probes do not
  tell apart, and the confirmation step then refuses.

### 5.2 Specification matching

The loop needs to answer "which objects of `L` satisfy this hole's contracts?". It does so in four stages, cheapest first:

1. **Types.** Look up the type key, then unify generic candidates.
2. **Examples.** Run the hole's example contracts on each candidate. That is `decide` on closed instances, at the cost of a
   handful of runs. Most candidates fall here.
3. **Laws.** Intersect the law keys. A candidate that already carries the goal's laws, with evidence, costs no new proof.
4. **Reference behaviour.** Where the goal names a reference `r`, look up `r`'s equivalence class. Its members are the
   matches, already at the status of their evidence.

What remains is the confirmation proof. It is decidable only in the finite fragment (`enumTy`) and is otherwise the agent's
or the prover's job. The architecture makes the *search* decidable and leaves *proof* to evidence, which is the boundary
Noema already draws.

### 5.3 The residual: the object that gets synthesised

A **plan** is a composition term `t[?h₁ … ?hₙ]` over objects of `L` and holes. Its **residual** is the list of holes, each
carrying:

- its type, from the checker's `infer` on `t`;
- its effect and authority bound, which is the goal's bound minus what `t`'s fixed parts already use;
- its **carried-back specification**:
  - **Examples carried forward.** A goal example `(x, y)` becomes an input example for `?h` by running the known part of
    `t` in front of `?h` on `x`. That is a run, so it is decidable under fuel.
  - **Examples carried backward.** The expected output of `?h` is known only where the part after `?h` is invertible on the
    example: a lookup in the behaviour index of that part's probe table, or a search. Where it is not, the example stays on
    the whole term and `?h` gets only the forward half.
  - **Laws carried through the combinator laws** (§6.2). For example, if `t = serial a ?h` and the goal is associative in
    some argument that `a` preserves, then `?h` must be too.

The agent picks the plan with the smallest **estimated** `N`: the cost of `t` (its glue) plus, for each hole, the cost of
its cheapest known filling, or the hole's specification size where nothing in `L` matches. It then recurses on each hole.
A hole with no match at any level is where synthesis happens. Its specification is exactly the information the goal adds
beyond the library.

## 6. Composition operators

### 6.1 The five mechanisms

Each mechanism is an existing transaction shape. None needs a new object kind. A mechanism is *fundamental* when it cannot
be expressed as a Noema definition, because it changes the store or the meaning of references rather than computing a
value.

| Mechanism | What it does | Obligation it raises | Existing support |
|---|---|---|---|
| **fill** | Replace a hole's body with a term, or point the hole at a library object (`put hole (defn {body := ref d targs})`) | The hole's contracts, re-verified because they now reach a changed identity (pipeline stage 3, `reverify`) | `Op.put`, `Txn.obligations` |
| **instantiate** | Specialise a generic definition: types by `ref d targs`; values by application followed by normalisation (partial evaluation) | None beyond typing; a specialised copy kept as its own object needs `obsEq` to `app d c`, discharged by a `rewrite` certificate (`ruleBeta`, `ruleFold`, `ruleLetElim`) | `HasType.ref`, `Optimize.search`, `checkCert` |
| **abstract** | Turn a subterm of a definition into a parameter: `d` becomes `d' := fn x. body[x/sub]` and `d := app d' sub` | `obsEq d (app d' sub)`, by a `rewrite` certificate (one `ruleBeta` step). The old identity keeps its behaviour, so no `authorizedChanges` entry is needed | `ruleBeta`, `checkCert`; the anti-unifier is new code (§7.1) |
| **rewrite** | Replace a term with an equivalent one (optimisation, adaptation to an expected shape) | `obsEq` by certificate or proof | `registry`, `Optimize.search` |
| **translate** | Move a construct between layers: layer 2 to layer 3 by a dialect's stated rules, and layer 3 to a target by an emitter | The dialect's per-rule proof or test, made once (VISION, "How an ingestor is built"); per-function agreement | `l2.up`, `Layer2.Dialect.rules`, the emitters |

Recursion needs nothing more. A filled hole may itself be a term with holes, and abstraction applies to definitions of any
size.

### 6.2 Patterns expressed with the mechanisms

Each pattern below is an ordinary generic `defn`, generic in its type parameters, stored in the library. It is found by
the index like any other object and charged one reference when used. Its laws are contracts proved once, by `leanTerm` over
`all` binders of arrow type (`ValTy.clo` covers every well-typed closure). Those laws are what carry specifications through
plans (§5.3).

| Pattern | Definition shape | Laws proved once |
|---|---|---|
| Sequential (function) | `compose f g` | associativity; `id` unit |
| Serial (components) | state `pair σ₁ σ₂`; outputs of the first become inputs of the second | associativity up to state reassociation, stated on `unroll` |
| Parallel / product | state `pair σ₁ σ₂`; input a sum, routed by tag | commutativity up to state swap |
| Feedback | an output fed back as the next step's input (one-step delay) | well-defined by construction (the delay) |
| Adapter | pre-map on inputs, post-map on outputs | functoriality |
| Extension | handle the new inputs, delegate the rest (parallel plus routing) | the old inputs behave as before: `unroll` agreement restricted to old inputs |
| Data-parallel stage | `arrMap` / `arrFold` with a pure body | `arrFold` order is fixed (BRIEF: fixed tree order), so placement on CPU or GPU does not change results |
| Endpoint (request/response) | a component whose inputs are requests and whose outputs are tagged responses | response correlation |
| Actor / mailbox | a component plus a queue state; messages are inputs | FIFO per sender |
| Channel (for distribution) | a component with delay, loss and reorder chosen from a seed input | none; this is where faults are modelled |
| Interface (a trait or dictionary) | an ADT whose fields are arrows; implementations are values of it | the interface's laws as `all` contracts over the dictionary |
| Framework, kit or "chassis" | a higher-order definition taking the application-specific components as arguments | its own laws, carried to whatever fills it |

The last row is the brief's question about predetermined units, answered from the architecture. A framework is not a new
kind of thing. It is a composition term that the index found used often enough to be worth naming, and abstraction (§6.1)
turns it into a parameterised definition.

Under §2 it pays for itself exactly when the plans that reference it save more glue than its own encoding costs. If it is
not referenced, it costs nothing. If it is made a privileged construct of `T`, it costs its full size in the decoder whether
it is used or not.

**Seeds** follow too. A seed (VISION) is a small `Δ` against the decoder from which a store regenerates. The construction
measure and the seed measure are therefore the same measure, which is why §2 adopts the seed's decoder rule.

## 7. Extraction from software not designed for reuse

Ingested code arrives as layer-3 definitions shaped by their source: long functions mixing I/O and logic, constants inlined,
copies of one rule in several languages. Extraction is the loop run backwards. The goal is to *lower* `N` for future goals
by restructuring what is already there, without changing its behaviour. The ingested source stays the fixed point (VISION,
"The ingested code is not changed to suit the ingestor"). Extraction writes new layer-3 objects and links. It never edits the
layer-1 bytes or the original layer-3 translation.

### 7.1 Anti-unification: shared structure becomes a definition

Take a group of definitions that the structural or behaviour index puts near each other: equal or similar fingerprints, or
shared law keys. Their **least general generalisation** is the term they share, with a parameter at every position where they
differ. The abstract mechanism (§6.1) then writes:

- the generalisation as a new definition;
- each original as an application of it, with an `obsEq` certificate to the original (one `ruleBeta` step plus folding).

The extraction is worth it when the group's members cost less afterwards than before, by §2:

```
saving = Σ c(member) − c(generalisation) − Σ c(member as application)
```

The saving is measurable before anything is committed.

### 7.2 Effect slicing: a pure core under an effectful shell

Take a definition whose body interleaves `perform` with pure computation. Its maximal pure subterms (those with no `perform`,
whose arrows carry `[]`) are lifted out by abstraction. They become pure definitions, which then enter the type, behaviour and
law indexes. The shell keeps the `perform`s.

This needs the source's effects to be kernel effects (`EffDecl`, `perform`) at layer 3. A `q.Fact` of relation `effect` is a
*name* (`effect:KIND:DETAIL`, `Noema/Query/Model.lean`), not something a term can be cut around. Effect slicing therefore
works only where layer 3 exists.

### 7.3 Same-behaviour classes across languages

The behaviour index (§5.1) runs every translated definition on the probes of its type. It puts the five agreeing fee
implementations in one class and the four legacy JavaScript copies in another, one counterexample apart. This is the stored
form of WG-6608's same-rule relation. The `fee-agreement` sweep of `plugins/query/gaps/fee` (144,200 points) is the same
computation done once by a script. Under this architecture it is done for every definition, by `T`.

## 8. Validation subjects

Each subject gives the goal, the plan the loop finds, the new information under §2, and what blocks it today.

All bit counts in this section are **estimates** derived from the canonical encoding's layout, not measurements:

- a tag below 128 is one byte;
- a string is its length plus its bytes;
- a reference token is `⌈log₂ |L|⌉`, taken as 20 bits for a store of about 10⁶ objects.

They are given to compare plans, not as targets. Measuring them is the first acceptance check of the index work (§10).

### 8.1 Quarry's fee rule and ledger: extraction from a polyglot codebase

`L` is the Quarry store (`scripts/quarry-store.sh`): Rust, C#, TypeScript, Python and SQL, ingested as they are.

**Goal A, a fee quote for a new headless consumer.** The consumer is a command-line tool that prints the fee for given
arguments, behaving like `CONTRACT.md`'s rule. The goal holds:

- one hole `quote.cli : str -[host.consoleWrite]-> unit`, plus an argument-parsing hole;
- one contract `obsEq` against the rule's class representative;
- the fee table's 15 rows as examples, which restate `fees.table`.

Each part is found by a different level of the index:

- **The rule.** The behaviour level finds the rule's equivalence class: the Rust `quote` (partial at layer 3, WG-6598), the
  Python `seed.fee_quote` (translated, 11,524 recorded inputs agree) and the C ABI and wasm builds through their links
  (WG-6599). The representative is a reference: about 20 bits.
- **The fee table.** The examples match the claim `fees.table` already in the store, so `I_spec` charges them a reference.
- **The argument parsing.** It is found by type, `str -> option (u32 × u32 × u32 × u32)`, only if some ingested parser
  translates (TS and Python coverage, WG-6604). Otherwise it is the residual.

New information:

- `N` ≈ the glue term: a few references and one `perform`. That is a few hundred bits (estimated).
- The residual parser, if nothing matches, is on the order of one to two kilobits.
- Re-deriving the rule from `CONTRACT.md` would cost on the order of one to two kilobits as well (estimated: four checks,
  two tables, about a dozen arithmetic nodes). The reuse saves that, and saves the proof of agreement, which is already
  evidence.

**Goal B, the ledger total per member (`fees.ledger-consistent`).** The implementing code is
`Quarry.Service.Reports.FeeReports.ForMemberAsync`. It is C#, mixes a Dapper query with summation, and has no layer-3
definition (WG-6605). After translation, effect slicing (§7.2) yields two parts:

- **A pure fold.** Its type is `array i64 -> i64` and its law is "sum". It matches the kernel's `arrFold` with `iBin add` by
  type and law, so `N` ≈ 0 for the logic.
- **A shell.** It holds one effect: a read of `sql.column:fee_ledger.amount_cents`. That entity name is already a `q.Fact`.

What is left is genuinely new: the binding of the query to the typed effect, about one reference and a small term. Today,
the whole report would have to be rewritten. `N` is its full size, because nothing below layer 2 can be cut.

**What the subject shows.**

- Extraction works through behaviour, not names: the copies of the rule have different names in five languages.
- The quality of the result is bounded by layer-3 coverage. That is the right dependency: the architecture's gain on
  ingested code is exactly the gain of WG-6598, WG-6604, WG-6605 and WG-6608, and the measure states it in bits.

### 8.2 An Eidovra slice: interactive and graphical, with nothing to reuse

The slice is layer compositing with blend modes, plus the commands that edit a layer's opacity and blend mode. It draws on
the Eidovra specification, `raster/blend-modes.md`, `raster/compositing.md` and `architecture/contracts.md` §4 and §5. Eidovra
is authored natively in Noema (VISION, WG-6584; WG-6579). `L` holds the kernel and whatever libraries exist, but no Eidovra
code.

**Goal.** The goal is mostly executable, because the specification gives exact integer formulas. It consists of:

- the 19 blend functions `B(cb, cs)` as reference definitions;
- the rounding helpers `div255`, `div255s` and `divr`;
- the composite operator and the opacity order (cel before layer, ADR-0354);
- the command transition as a step function `pair AppState CommandEnvelope -[]-> pair AppState (list Effect)`.

**Plan.** The planner finds several pieces in the library:

- the data-parallel stage pattern (`arrMap` over tiles);
- the serial and parallel patterns for the transition;
- the gate for effects as data. Eidovra's `Effect` enum maps onto commands filtered by `Gate.filter`, and the GPU and window
  effects map onto the host kinds (`gpuSubmit`, `windowPresent`; `Noema/Authority/Host.lean`).

Abstraction (§7.1) is applied to the specification itself. The 15 separable modes share one per-channel lift (`sep B`).
Overlay is `HardLight` with its arguments swapped, which is an `instantiate` of `HardLight` with an argument adapter. The
four non-separable modes share `Lum`, `SetLum`, `Sat` and `SetSat`.

**New information.**

- `N` ≈ the formula table (the genuinely new content: the W3C definitions with integer rounding, plus the three pixel editor-named
  formulas of ADR-0354), the lift, the composite and the opacity order.
- The lift saves about 14 copies of the per-channel scaffolding (estimated, against writing each mode as a full pixel
  function).
- The interactive part adds only the transition's case analysis over its commands.
- Nothing about "being an interactive application" costs bits. No application framework is in `T`.

This is the subject that tests the brief's "minimise new information" for genuinely new software. The architecture's
obligation here is to add **no overhead** beyond the specification. Its claim is that once the specification is executable,
the specification *is* the program: `I_spec` carries the information and `N` is glue.

**Blocked by:** the emit path to Rust and WGSL over the target contract (WG-6288, WG-6291). The composition does not depend on it.

### 8.3 nyn's renderer and bake pipeline: a computational pipeline with GPU work

The pipeline is the frame of nyn's renderer and the world bake (`plugins/nyn/BAKE.md`): a sequence of data-parallel passes
over buffers, with shaders generated as SPIR-V (`NynPlugin/SpirvEmit.lean`).

**Goal.** Add one pass, for example an outline pass, to the existing frame, with the golden-1 PNGs unchanged where the pass
is off.

**Plan.** The frame is a serial composition over a list of stage components, and each stage is an `arrMap` or `arrFold`
whose placement on GPU, SIMD lanes or threads the compiler chooses (BRIEF, hardware congruency). The goal fills one hole,
the pass, and inserts one reference into the stage list.

**New information.**

- `N` ≈ the pass body, plus one reference (about 20 bits), plus its position in the list (`⌈log₂ n⌉` bits for `n` stages).
- GPU placement costs nothing, because it is a lowering decision of `T`, not part of the composition.

**Blocked by:**

- NMIR has no layer-3 translation (no rules declared, `docs/plugins.md`).
- SPIR-V is opaque (`SemObject.spirv`).

Today the pass would be written in nyn and rebuilt through NMIR to C, which VISION calls "a transitional state to close".
Until layer 3 exists, `N` for this goal is the size of the edit to nyn source plus a rebuild, and nothing in the pipeline
can be found by the index. That is the measured cost of the gap.

### 8.4 A distributed, real-time case: Quarry booking under concurrency

The claim is `booking.concurrent-one-wins`: two booking requests for the same tool and time, possibly through the Rust server
and the C# service on one SQLite file, leave exactly one reservation.

**Plan.** Each service is a component. The database is a component whose state is the tables, and whose inputs are
statements answered in a fixed order. The network is a channel component. The composite is one serial and parallel term.
The claim is an invariant of the composite's state (no overlap), verified as follows:

- `bounded` over seeded schedules in `Sim.Sched`, with faults on (`Env.withFaults`, `SimConfig.msgFaults`), giving
  `boundedVerified` and never `proven`;
- `leanTerm` where a proof is reachable.

**Real time.** Each step function carries a `ResourceDecl` `steps n` with a stated basis. A deadline is "work per step at
most `n`", checked against the work/span cost semantics. The same mechanism covers Eidovra's playback tick and nyn's frame.

**New information.**

- If the services' layer 3 existed, `N` would be the wiring (a few references) and the invariant (a small proposition). The
  channel and the database model are library patterns.
- Placement, meaning which component runs on which host, is new information that the deployment model cannot hold today
  (§3.2, "A deployment is one machine"). That is extension E3 below.

## 9. Kernel and core extensions

Each extension below is justified against a limitation in §3.2, compared with the alternatives under §2, and marked by who
decides. "Owner decision" means it changes the kernel (`Noema/Core/*`, `Noema/Graph/Object.lean`) or the trusted base.

| # | Extension | Limitation it answers | Touches | Owner decision? |
|---|---|---|---|---|
| E1 | **The index tower** (§5.1): structural identity, type key, behaviour fingerprint, law key, equivalence classes. Derived objects under `ix.`, built by pure modules, regenerated per revision through `Incr` | Identity by name; no same-behaviour relation (WG-6608); normal forms too weak to be keys | New pure modules beside `Noema/Query`; no kernel change; nothing trusted (every hit is confirmed by existing checks) | No |
| E2 | **Fixed-width enumeration in `Proof.Decide`.** `enumTy` enumerates `u8`, `u16`, `i8`, `i16` and `char` ranges under a total cap, with `enumTy_sound` and `enumTy_complete` extended | `enumTy` refuses every fixed-width type, so contracts over small integer domains (opacities, flags, tiers) cannot be `proven` by the verified procedure | `Noema/Proof/Decide.lean`; proved like the rest of the procedure | No: the procedure stays verified and the trusted base does not grow. Reported to the owner as a core change |
| E3 | **Placement.** A pure model of a composition deployed over several hosts: components mapped to hosts, channels mapped to network effects, and the network authority each host needs derived from the wiring | A deployment is one machine (`Deploy/Model.lean`); multi-host authority is hand-granted | `Noema/Deploy/*`, `Noema/Authority/*` | Yes: it changes what a deployment is and how authority is derived |
| E4 | **Effect variables on arrows.** `DefDecl` gains effect parameters; `Ty.arrow`'s `eff` may mention them; `Ty.subst` and `HasType.ref` instantiate them; the effect-weakening and substitution theorems extend | `Ty.subst` leaves `eff` untouched; the Rust translation generates `@eff` variants of library models and wraps functions up to the full effect list (`docs/design/rust-translation.md`) | `Noema/Core/Syntax.lean`, `Typing.lean`, `TySubst.lean`, `Check.lean`, `Safety.lean`, the canonical encoding | **Yes.** Kernel change |
| E5 | **In-language effect handlers.** An `Expr.handle` that answers a set of operations of its body with Noema code | `Sim.Drive.Handler` and `Sim.Sched` are Lean values; adapters between components that use `perform` cannot be stored, queried or proved | `Noema/Core/*`, `Semantics/Equiv.lean` (handlers change what an observation is), `Sim/*` | **Yes.** Kernel change; recommended to be deferred (Q4) |

E4 and E5 compared under §2:

- **Without E4,** each library model used at `k` different effect sets costs up to `k` copies plus a wrapper per call site.
  With it, one generic definition costs one copy plus a type argument per use. Ingested code is in `perform` style (the Rust
  translation carries "its exact effect set on its innermost arrow"), so E4 is what makes ingested effectful code reusable
  without copies.
- **E5 is needed only when two `perform`-style components must be connected inside the store.** The step-function pattern
  (§4.3) avoids that for new code. For ingested code, effect slicing (§7.2) leaves a thin shell that is usually not worth
  reusing. Whether E5 pays is therefore a measurable question: how many plans have a residual hole that is an adapter between
  `perform` protocols? Q4 asks for that measurement first.

**Considered and not proposed:**

- **A `refines` proposition.** Not needed; see §4.2.
- **An existential quantifier in `PropExpr`.** Not needed; see §4.2.
- **Existential types.** Not needed for composition, because component state is hidden by unrolling (§4.3). The separate
  case for them stays with `docs/design/kernel-proposal-existential-cells.md`.
- **A hole constructor in `Expr`.** Not needed; see Q1.
- **A component or module construct.** Not needed; components are a pattern (§4.3).
- **A privileged framework or chassis construct.** Charged in full to `T` under §2, and §6.2 derives frameworks without it.

## 10. Order of work, by dependency

1. **E1's structural identity and type keys.** They depend only on the existing snapshot.
   - Acceptance: measure `N` and the duplicate count on the Quarry and nyn stores.
2. **E1's behaviour fingerprints and equivalence classes.** They depend on (1) for keys and on layer-3 coverage for content.
   - This closes WG-6608.
   - The fee class of §8.1 is the first fixture: five agreeing implementations in one class, the four legacy copies in
     another, one counterexample recorded.
3. **The goal and hole convention (§4.1) and the residual computation (§5.3).** They depend on (1) and (2). After this the
   loop runs end to end on the §8.1 goals.
4. **Layer-3 coverage.** It feeds (2) and §7: WG-6598, WG-6604, WG-6605, WG-6599, WG-6601, and an NMIR translation for §8.3.
   It runs beside (1) to (3).
5. **E2.** It is independent and unblocks `proven` contracts on small domains (Eidovra opacities, Quarry flags and tiers).
6. **E4.** This is an owner decision. Once decided, it removes the `@eff` copies, and the measure of (1) shows how much it
   saves.
7. **E3.** This is an owner decision. It depends on (3) for the composite to place. §8.4 is its validation.
8. **E5.** Taken up only if the measurement asked for in Q4 shows adapter holes are common.

## 11. Open questions and owner decisions

**Q1. Holes: a convention or a kernel construct? (owner decision)**

A hole as `fail τ "hole"` works today. However, the pipeline cannot tell a hole from a real structured failure except by the
message, and a hole could be committed outside a goal branch. The alternative is an `Expr.hole` constructor, which is a
kernel change touching the typing, the machine (stuck or failed?) and the canonical encoding.

**Recommendation:** use the convention, with the `ix.` builder and the pipeline report naming holes by their message and by
the goal branch. Revisit only if a hole escapes onto a non-goal branch in practice.

**Q2. The probe sets for behaviour fingerprints: where are they defined, and who may change them?**

Probes are part of `T`. Changing them changes every fingerprint, and under §2 the change is charged.

**Recommendation:** one probe rule per type, fixed in a core module, following the BRIEF's sweep rule (edge classes in both
operand positions, fixed seed). Changes go through the ordinary review. A fingerprint records the probe rule's content id, so
stale fingerprints are detected, never silently compared.

**Q3. Is `N` the reported measure for constructions? (owner decision)**

The brief asks for a measure to optimise. If `N` (with `I_spec` and the trust ledger beside it) is adopted, every
construction transaction reports it, and design changes to the composition machinery are judged by it on the validation
subjects.

**Recommendation:** adopt `N` as defined in §2.1, with the seed's decoder rule, and report the trust ledger beside it always.

**Q4. Effect handlers (E5) now or later? (owner decision)**

**Recommendation:** later. First measure, over the residuals of the §8 subjects and the nyn store, how many holes are
adapters between `perform` protocols. Propose E5 with that count if it is material.

**Q5. Effect variables (E4)? (owner decision)**

This is a kernel change with evidence in the Rust translation's `@eff` workaround.

**Recommendation:** yes, after (1) of §10 has measured the duplicated information it would remove, so the proposal states
the saving in bits. Keep the effect weakening theorem's statement, extended by substitution.

**Q6. Placement (E3)? (owner decision)**

**Recommendation:** yes, as a pure model with derived authority, validated on §8.4's booking claim under `Sim.Sched` before
any real multi-host run.

**Q7. Extraction writes new layer-3 objects beside ingested ones. Which one does a later query or emitter treat as the
definition?**

**Recommendation:** the original translation stays the definition of record for the ingested codebase, because it is what
reproduces the source. The extracted generalisation is the definition of record for new constructions. The `obsEq`
certificate between them is what lets a change at one be carried to the other.

This touches VISION's rule that a layer-3 change is printed back into the source. Printing an extraction back into the
original language is a separate question for the owner.

**Q8. Does the measure count evidence that a bounded search would find?**

§2.1 makes certificates free when `T`'s fixed search finds them, so a larger search budget lowers `N`.

**Recommendation:** fix the budget in `T` as the seed rule does, so raising it is a charged decoder change and not a way to
lower `N` silently.
