# Composition and synthesis: an algebraic, specification-first architecture (WG-6612, proposal A)

One of three independent proposals for WG-6612. Angle: start from what a component *means*, make composition an
algebra with laws over those meanings, and let discovery, extraction and synthesis follow from the algebra. Every claim
about the kernel cites the code; every extension is tied to a limitation shown in the code. Extensions that change the
kernel, the trusted base or what a commit accepts are marked **owner decision**.

## 0. The answer in brief

- **A component is any closed, typed layer-3 definition.** There is no separate unit. Its *interface* is its kernel
  type. Its *requirements* are its parameters, a record of capabilities (functions) it is given. Its *behaviour* is
  its interaction semantics on the reference machine (request/resume, `Noema.Semantics.Equiv.behave`). Its *contract*
  is a pair of typed propositions: an assumption on its capabilities and a guarantee on its result.
- **Composition is the typed λ-calculus the kernel already has.** The operators are application (linking),
  abstraction (making holes), records (products), case (sums), `let` (sequencing), self-binding `fn` (feedback) and
  `perform` (the host boundary only). Sequential, parallel, feedback, parameterisation, adaptation, specialisation,
  extension and hiding are *library definitions* over these, with laws. None of them is a new kernel construct.
- **Contracts compose by assume–guarantee.** A link needs one obligation: the provider's guarantee implies the
  consumer's assumption. The composite's guarantee then follows by instantiation. Resource contracts compose through
  the existing cost graph, and authority composes through the existing reference analysis.
- **Discovery, extraction and synthesis follow from the algebra.** Discovery searches the store for terms of a
  required type whose guarantee entails a required assumption. Extraction is the inverse of linking: abstract a
  definition set over its free references, which is proven correct once by β. Synthesis fills only the residual
  holes, and each hole's specification is the assumption its context places on it.
- **Minimal kernel change.** One kernel extension is needed: effect-row variables in arrow types. It is justified by
  the inability to write a component once and use it both with pure models (for contracts) and with host
  capabilities (for running). Three changes to what a commit checks are also needed: typed propositions, a
  non-vacuous equivalence obligation for functions, and a contextual refinement theory. Effect handlers are *not*
  needed in the kernel. The reasons, measured, are in section 12.
- **The objective function.** The new semantic information of a construction is the canonical size of the objects
  it commits that are not derived, with every reuse of a library object charged only the bits needed to select it
  (section 1). Proofs, kernel additions and derived objects are counted apart, so every alternative is compared on
  three figures: `(N, E, K)`.

## 1. The measure: genuinely new semantic information

### 1.1 Definition

Let `L` be the library: the snapshot of the store's current revision, with every ingested and authored layer-3
definition, type, proposition and evidence object in it. Let `Φ` be the requirement: a set of typed holes, each with a
contract, or one top-level contract. A **construction** of `Φ` is a transaction `T` (`Noema.Txn`, a list of `Op`) such
that in `L' = applyOps L T.ops` every obligation `Φ` generates (section 6) is at the status the policy requires.

Each object `o` that `T` puts is one of three kinds:

- **derived**: a *derivation record* names a library definition `g` and inputs `i`, and evaluating `g i` on the
  reference machine gives `o` exactly. Section 4.5 defines the record; it generalises the existing `l2.up` object;
- **evidence**: an `evidence` object (`SemObject.evidence`);
- **authored**: everything else.

The measure has three parts:

```
N(T | L) = Σ over authored objects o of  bits_L(o)
         + Σ over derivation records      bits_L(inputs not already counted)
E(T | L) = Σ over evidence objects         8 · |encObject o|
K        = the compressed size of any addition to the kernel or decoder, charged once
```

`bits_L(o)` is `8 · |encObject o|` (the canonical encoding, `Noema/Graph/Canon.lean`), with one change. Each
reference to an object already in `L` (an `ObjId` inside `Expr.ref`, `Ty.adt`, an effect id) is charged
`⌈log₂ n⌉` bits instead of the length of its name. Here `n` is the number of objects in `L` that the discovery index
(section 8) returns for the type and contract required at that position. When discovery returns exactly one
candidate, a reuse costs 0 bits. A reference to an object introduced in `T` itself is charged its encoded name, as
`Canon` does.

`N` is split into `N_spec` (the propositions stating `Φ` that no library proposition entails), `N_glue` (linking
and adaptation definitions) and `N_new` (new behaviour). The objective is to minimise `N` with every guarantee of
`Φ` held fixed. `E` and `K` are reported beside `N` and never traded against guarantees.

### 1.2 Why this measure and not another

- **Bits of specification not entailed by the library** is what `N_spec` measures, but entailment alone is not
  computable: it is a proof search. The measure therefore charges a proposition unless a library proposition
  entails it *by a recorded obligation*. An entailment nobody discharged is not counted as free.
- **Size of new definitions after reuse** is what `N_glue + N_new` measures. The canonical encoding is the natural
  unit because two objects are equal exactly when their encodings are (`encObject_injective`, `encSnapshot_injective`, `Canon.lean`).
- **Selection bits** make reuse cost what it actually costs. Picking one of 2,000 functions of the right type is 11
  bits of information that someone had to supply; picking the only one is none. A contract that narrows the
  candidates to one can therefore pay for itself, which is minimum description length behaving as it should.
- **Derived objects cost their inputs only.** This follows `docs/VISION.md` "Seeds": "everything derivable … is
  regenerated rather than stored" and "Seed size is counted with the decoder … anything added to the decoder
  afterwards is charged". A seed of a construction *is* its authored objects plus derivation inputs, so `N` is the
  seed size of `T` relative to `L`. `K` is the decoder charge.
- **Copying is penalised.** A definition pasted rather than referenced is authored and costs its full size, so the
  measure prefers linking to cloning without a separate rule.
- **Proofs are kept out of `N`.** A proof carries no information about behaviour; it certifies behaviour that is
  already stated. Folding it into `N` would reward weaker contracts, whose proofs are cheaper. Keeping `E` separate
  makes "fewer guarantees" never look like "less new information".

### 1.3 Applying it

The measure is computable from a transaction. The ingredients are: the canonical encoder (exists); the derivation
records (section 4.5); and, for selection bits, the discovery index (section 8). Until the index exists,
`⌈log₂ n⌉` is computed with `n` = the number of definitions whose type unifies with the position's type. That is an
upper bound, since contracts can only narrow `n`. The subjects in section 13 give estimated counts in *new expression
and type nodes*, a proxy for `N` of about 2 to 6 canonical bytes per node, plus encoded names. They are labelled
estimates.

## 2. What the kernel is: the parts composition rests on

| Part | Where | What composition uses |
|---|---|---|
| Types | `Noema.Ty` (`Noema/Core/Syntax.lean:27`): base types, `array`, `tvar`, `arrow dom eff cod`, `adt name args` | Interfaces are types; records of functions are `adt` types with arrow fields (`CtorDecl.fields : List Ty`) |
| Terms | `Noema.Expr` (`Syntax.lean:680`): `var lit fn app letE ref con case prim ite perform fail` | The composition operators (section 5) |
| Definitions | `DefDecl` (`Syntax.lean:836`): `params : Nat` type parameters, `ty`, `body`; `Program.WellTyped.def_typed` (`Typing.lean`) types each body as `HasType P [] [] dd.body dd.ty` | A component is a closed definition, pure at the top level |
| Effects | `EffDecl` (closed `arg`, `res`); `HasType.perform` requires `op ∈ E`; `HasType.app` requires the callee's row `L ⊆ E` | The host boundary; the effect row is the component's authority footprint |
| Machine | `Noema.step`/`run` (`Noema/Core/Machine.lean`): `perform` pushes `Frame.performArg` and ends in `Outcome.request op arg k`; `resume k r` continues | Interaction semantics: a component is a strategy answering a world |
| Safety | `run_safe`, `resume_safe`, `pure_no_request` (`Noema/Core/Safety.lean`) | A well-typed composite is never stuck, and a pure one never asks the host for anything |
| Values | `Value.lit / clo / con / arr` (`Machine.lean:23`), `ValTy` (`Safety.lean:21`) | Closures carry hidden state (section 5.3) |
| Equivalence | `CObsEq`, `CRefines`, `ObsEq`, `Refines`, `SemEq`, effect environments `EffEnv` (`Noema/Semantics/Equiv.lean`) | Behaviour and refinement of components |
| Rewriting | `Rw.obsEq`, `Rw.obsEq_defBody` (`Noema/Rewrite/Sound.lean:210`), `ProgR` bisimulation (`Rewrite/Bisim.lean:27`), the verified `registry` (`Rewrite/Rules.lean`) | Specialisation and fusion with a certificate |
| Propositions | `PropExpr = holds / all / obsEq / imp / and` (`Noema/Graph/Object.lean:56`), `PropExpr.denote` (`Noema/Proof/Prop.lean`) | Contracts |
| Evidence | `Evidence = decide / bounded / leanTerm / assume / rewrite` (`Object.lean:93`), `checkEvidence` and its soundness theorems (`Noema/Proof/Obligation.lean`), `VStatus` | Discharging link obligations |
| Snapshots | `Snapshot` over `DepMap` with reverse dependencies (`Object.lean`), `Snapshot.toProgram` | The library and the composite are both snapshots |
| Change | `Op`, `applyOps`, `diffOps` (`Noema/Txn/Op.lean`); `Txn` with `protectedContracts`, `requiredProps`, `authorizedChanges` (`Txn/Types.lean:90`); `obligations`, `verify`, `gates` (`Txn/Pipeline.lean`) | A construction is a transaction; its obligations are generated |
| Revisions | `Store.commitRev` and `Store.Valid` (`Noema/Rev/Store.lean`); three-way semantic merge (`Noema/Merge/ThreeWay.lean`) | Composition over time |
| Machines | `MachineDecl` (state, init, transitions with guard and update, invariants; `Object.lean:43`); `applyTransition` (`Noema/Semantics/Machine.lean`) | One stateful pattern among several (section 7) |
| Deployment | `Deployment`, `activate` with an optional migration `Old -[]-> New` (`Noema/Deploy/Model.lean:119`) | Substituting a stateful component at run time |
| Gate | `CmdSchemaDecl` (`Object.lean:324`), `Noema.Gate.filter` (`Noema/Gate/Filter.lean`): "A program hosted as a pure step function emits commands … default deny" | Output vocabulary of reactive components |
| Authority | `Authority.authorize`, `Policy` ("programs cannot construct policies", `Noema/Authority/Policy.lean`), path and network scopes (`Authority/Scoped.lean`), `hostOpsOf` and `analyse.newHostOps` (`Txn/Pipeline.lean:142`) | The authority of a composite is the union of what its parts reference |
| Parallelism | fork–join model, "Only pure parts are forked" (`Noema/Parallel/Model.lean:20`), `parallel_eq_sequential`; unique ownership (`Parallel/Own.lean`) | Parallel composition of pure parts is free of schedule dependence |
| Cost | series–parallel cost graph on the reference machine, `cstep_erase`, work and span (`Noema/Cost/Machine.lean`) | Resource contracts compose |
| Simulation | `Handler σ` (`Noema/Sim/Drive.lean:27`), `drive`, `replay_faithful`, `drive_safe`; the seeded scheduler (`Noema/Sim/Sched.lean`) | Today the only place where effects are answered other than by the host |
| Layer 2 | `Noema.Layer2.Dialect`, `l2.link`, `l2.up` with `Defined (def, rule)` or `Refused (rule, reason)` (`Noema/Layer2/Contract.lean`) | Provenance of extracted components; the model for derivation records |
| Query | `q.Fact` edges `calls reads writes defines provides consumes effect` and `Unknown` (`Noema/Query/Model.lean`); `Index.matches` (`Query/Engine.lean:34`); `literals` search (`Query/Census.lean`) | Today's discovery |
| Meta | `quoteX`/`unquoteX` into `meta.` types (`Noema/Meta/Quote.lean`) | Transformations written as Noema definitions over quoted terms |
| Primitives as data | `PrimitiveDecl`, `Snapshot.toProgram_lowerPrims`, the rendered agreement statement (`Noema/Primitive/Agreement.lean`) | The pattern for "a fast or host implementation agrees with a reference" |

What this already gives: a closed, typed, pure-at-top-level term language with closures and algebraic data. Those
are the ingredients of a cartesian closed category, which is enough for linking by application. The kernel also gives
an interaction semantics with a type-safety proof covering requests; equivalence and refinement defined from the
one machine; contextual rewriting proved sound; and change as checked transactions with generated obligations.

## 3. Limitations, each shown in the code

Each limitation has a short name, used in the sections below.

- **no-linking** — effects can be answered only outside the store. `Expr` (`Syntax.lean:680`) has `perform` and no
  handling construct. The machine turns `perform` into `Outcome.request op arg k` (`Machine.lean`, the
  `Frame.performArg` case), which leaves the program. The only in-Lean answerer is `Handler σ`
  (`Sim/Drive.lean:27`), a Lean function and not a stored object. So a component that *uses* an operation cannot be
  joined, inside a snapshot, to a component that *implements* it, if the use is a `perform`.
- **closed-rows** — no effect polymorphism. `Ty.arrow (dom) (eff : List EffId) (cod)` holds a concrete list
  (`Syntax.lean:43`), `Ty.subst` copies `eff` unchanged (`Syntax.lean:152`), and `DefDecl.params` counts type
  parameters only. A combinator over effectful functions (compose, map, retry, a logging wrapper) must be written
  once per effect row.
- **first-order-obs** — equivalence does not look inside functions. `Value.observe` maps every closure to `ObsVal.fn`,
  and the module says "Contextual equivalence for higher-order results … is future work; expressions of function
  type should be compared through `SemEq`" (`Semantics/Equiv.lean:31-34`). `Rw.obsEq_defBody` and `ProgR`
  (`Rewrite/Bisim.lean:27`) prove that a program context preserves behaviour only for registered rewrites. No theorem
  says that replacing a definition by one that refines it preserves the behaviour of every program using it.
- **vacuous-equiv** — the change obligation for a function definition is trivially true. `equivStmt`
  (`Txn/Pipeline.lean:218`) states `.obsEq a.body b.body` for a changed `defn`. A function's body is a `fn`, which
  steps at once to a closure (`Machine.lean:112`) and is observed as `ObsVal.fn`. Any two function bodies therefore
  satisfy the statement. Today nothing in the commit path proves it: `checkDecide` answers `unresolved` for a result
  that is not first order (`Proof/Decide.lean`, the `obsEq` case), and the pure `checkEvidence` answers `unresolved` for
  `leanTerm`. So the gate is conservative, but the statement is not the one a substitution needs, and a Lean-evidence
  path for it would make it unsound.
- **untyped-props** — propositions are never type checked. `Check.checkObject` (`Core/Check.lean:535-559`) checks
  effects, foreign declarations, tools, command schemas, definitions and primitives, and accepts everything else with
  `| _, _ => .ok ()`, `.prop` included. `PropExpr.denote` gives `all ty body` the meaning "for every `v` with
  `ValTy P v ty`". For an `adt` name that does not exist there is no such `v` (`ValTy.con` needs `P.type? t = some td`),
  so a contract over a mistyped or removed type is *vacuously true*. A contract with a wrong arity is not refused
  either; it is just never provable.
- **floating-contracts** — a contract is not attached to what it constrains. `PropDecl` is `role` and `stmt`
  (`Object.lean:75`). `PropRole` is `contract | invariant m | property`, and only `invariant` names a subject. The
  connection to a definition exists only through `PropExpr.refs`. So no query can ask "what does this component
  guarantee" or "which components guarantee this".
- **no-refinement-prop** — refinement and assumption cannot be stated. `PropExpr` has `obsEq` but no `refines`, and
  `holds e` "never holds" if `e` performs an effect (`Proof/Prop.lean` header). Assume–guarantee therefore has to be
  stated over *pure* capability values (section 6). That is possible today, but only if the same component can also be
  instantiated with effectful capabilities, which is **closed-rows** again.
- **name-discovery** — discovery is by name and by relation. `Index.matches` compares a query string with construct
  names (`Query/Engine.lean:34`). The relations are calls, reads, writes, defines, provides, consumes and effect
  (`Query/Model.lean`). The `literals` query finds constructs by the constants in their source span
  (`Query/Census.lean`). Nothing searches by type, by contract or by behaviour on layer-3 definitions.
- **thin-layer-3** — most ingested code has no layer-3 definition yet. The NMIR dialect declares "none: no translation
  to layer 3 exists yet" (`docs/plugins.md`, dialect table). In the Quarry report, 15 of the 18 claims read
  "layer-3 status: none: the implementing functions have no layer-3 definition (WG-6605, WG-6606, WG-6604)". The Rust
  `quote` is translated with "blocks bb6 and bb9 undefined for the error returns (WG-6598)"
  (`plugins/query/expected/quarry-gaps.txt`). Shaders are `SemObject.spirv (bytes)`, opaque to the kernel.
- **opaque-machines** — stateful components do not compose. `MachineDecl` has no output alphabet and no product or
  feedback (`Object.lean:43`). A `Deployment` runs one machine. The multi-process scheduler is Lean code
  (`Sim/Sched.lean`), and its `sim.*` operations are answered by it, not by stored definitions.
- **no-existentials** — no abstract types. The kernel has neither `∃T` nor a typed dynamic value
  (`docs/design/kernel-proposal-existential-cells.md`). This is *not* a limitation for composition: closures hide
  state and representation (section 5.3). No extension is proposed for it here.

## 4. Semantics of a component

### 4.1 Component

A **component** is a closed definition `c : DefDecl` in the library or in a construction, with type
`∀ā. Cap(ā, ρ) -[ρ]→ Prov(ā, ρ)`, where:

- `ā` are type parameters (`DefDecl.params`);
- `Cap` is a record type, a one-constructor `adt` whose fields are the capabilities `c` requires: functions, values
  or other components;
- `Prov` is what it provides: a value, a function, or a record of functions;
- `ρ` is an effect row. Today it is a concrete list; with the row-variable extension (section 12.1) it is a variable,
  and that variable is what makes a component reusable across worlds.

A component without requirements has `Cap = unit`, or no parameter. Every existing definition is therefore already a
component, from a single `prim` application to a whole program. **Recursion over abstraction levels is automatic:** a
component's body is a term, a term may link components, and a composite is a definition like any other.

### 4.2 Behaviour

The behaviour of `c` linked to capabilities `k` is the behaviour of the configuration `Config.start (app (ref c ā) k)`
under every effect environment: `behave P σ fuel [] _` (`Equiv.lean`). Two cases follow.

- If `k` is pure and `c` is pure apart from `k`, the behaviour is a value (or failure or divergence), and contracts
  are ordinary `PropExpr`s.
- If `k` contains host adapters (closures that `perform host.*`), the behaviour is a trace of host requests and
  responses. The machine's `Outcome.request` and `resume`, and `CRefines` over `EffEnv`, give it meaning.

There is one runtime model for every kind of software: a deterministic strategy in a request/response game with its
host. Run-to-completion programs and reactive programs are both strategies; the second kind simply never returns
(section 7).

### 4.3 Contract

A **contract** of `c` is a pair of typed propositions over the capability and provided types:

```
A(k)      : the assumption c makes of its capabilities k : Cap
G(k, p)   : the guarantee about its result p = c k, given k
⟦c ⊨ (A, G)⟧  =  all Cap (imp (A #0) (G #0 (app (ref c) #0)))          -- a PropExpr, today's constructors
```

`A` and `G` themselves quantify over arguments (`all dom (holds (pred …))`), so the assumption about a capability
function is a first-order statement about its input–output behaviour. Because `all` ranges over *values* of the
capability type, including every closure of that type (`ValTy.clo`), the contract is a statement about every possible
provider. That is what makes it reusable.

### 4.4 Refinement

- **Component refinement** `c' ⊑ c`: for every `k`, `c' k` refines `c k` (`CRefines`). For pure terms this is
  `SemEq` lifted through the capability argument.
- **Contract refinement** `(A', G') ⊑ (A, G)`: `A ⇒ A'` and `A ∧ G' ⇒ G`. A component satisfying the stronger contract
  satisfies the weaker one. This is the substitution rule of the store: a component may replace another wherever its
  contract refines the contract *used* at that place, not the old component's whole behaviour.
- The two meet: if `c ⊨ C` and `C ⊑ C'` then `c ⊨ C'` (by `imp`). The theorem that is missing is the converse
  direction for *contexts*: if `c' ⊑ c` then `D[c'] ⊑ D[c]` for every context `D`. That needs the contextual
  refinement theory of section 12.3, because of **first-order-obs**.

### 4.5 Derivation records

A derived object carries a value object `derive:<id>` of type `d.Derivation = Derivation (gen : str) (inputs : str*)
(rule : str)`. It names the generator definition, the object ids of its inputs, and the rule or theorem that makes the
derivation sound. It is the generalisation of `l2.up` (`Defined (def, rule)`), which already records "this layer-3
definition was made by this rule". The derivation is re-checkable: run `gen` on `inputs` with the reference machine
and compare canonical encodings. Records cost no kernel change; they are value objects of a library type, like
`l2.Link`.

## 5. The algebra

### 5.1 Fundamental operators: the kernel's term formers

| Operator | Kernel construct | Meaning for components |
|---|---|---|
| link | `app f a`, `ref d ā` | Supply capabilities; instantiate type parameters |
| abstract | `fn dom ρ cod body` | Make a hole: turn a free reference into a parameter |
| pair / record | `con t ā 0 [..]` | Put components side by side |
| project / choose | `case` | Select a field; branch on a sum |
| sequence | `letE v b` | Run one, then the other with its result |
| feedback | `fn`'s self-binding (`HasType.fn` binds `.arrow dom L cod` at index 1) | Recursion, including a record that refers to itself |
| boundary | `perform op a` | Ask the host; used only by host adapters |

There are seven of them, and the kernel has every one. **No composition operator needs a new term former.** The
remaining operators are definitions, and their laws are theorems about those definitions.

### 5.2 Derived operators: library definitions with laws

Each derived operator is one generic library definition (once the extension of section 12.1 makes it generic in `ρ`).
`f ; g` is `fn x. g (f x)`, written in the kernel with `app` and `fn`.

| Operator | Definition (sketch) | Laws |
|---|---|---|
| sequential `seq f g` | `fn x. app g (app f x)` | associativity; `id` is a unit on both sides |
| parallel `par f g` | `fn (x, y). (app f x, app g y)` | functoriality `par (f;f') (g;g') = par f g ; par f' g'` (interchange); symmetry; with pure `f`, `g`, schedule independence from `parallel_eq_sequential` |
| fan-out `both f g` | `fn x. (f x, g x)` | `both f g ; fst = f` when `g` is total and pure |
| choice `alt f g` | `fn s. case s [f, g]` | coproduct laws |
| lift over data `map f` | `prim (arrMap ..) [xs, f]` | `map (f;g) = map f ; map g` (fusion); pure `f` makes it data-parallel (`Prim.costMode`, `Cost/Machine.lean`) |
| parameterise | `fn caps. body` | β: `(fn caps. b) k = b[k/caps]`, from the registry's beta rule |
| specialise `spec c k₀` | `app c k₀`, then verified rewrites (`Optimize.Search`) | `spec c k₀ ≅ c k₀` by `search_obsEq`; never adds authority (`search_refs`) |
| adapt `adapt pre c post` | `pre ; c ; post` on values; capability adaptation re-packs the record | identity adapters vanish; adapters compose |
| extend / override | build a new record from the old one's fields plus or minus fields | projection of an untouched field is unchanged |
| hide | a closure capturing state, returned in place of the state | a client sees only the closure's input–output behaviour; that is all `ValTy` and `ObsVal.fn` let it see |
| Mealy feedback `loop m` | step `S × I → S × O` iterated over an input stream, with the state fed back | the trace laws (vanishing, superposing, yanking) hold with a unit delay, which keeps feedback well defined |
| cyclic link `fix` | `fn self. fn _. { a = A (self ()).b, b = B (self ()).a }` | least fixed point; well defined when each use goes through a function |
| refine-substitute | a transaction replacing `c` by `c'` | allowed where `C(c') ⊑ C(use)` (section 4.4) |

Most of these laws are β/η-level facts about the kernel and follow from `Rw` soundness, or from a direct proof over
`HasType`/`run`. The interchange and fusion laws for effectful parts need the contextual theory of section 12.3.

### 5.3 Why closures are enough for abstraction

**no-existentials** would matter if a component had to export an abstract type with operations on it. A component
that returns `{ get : unit → A, put : A → unit }` as closures over private state does export an abstraction: clients
cannot see the representation, since a closure is observed only as `ObsVal.fn`. They cannot depend on it either,
since a different implementation of the same record type is substitutable wherever the contract on `get` and `put`
holds. This is the standard encoding of existentials by closures. Under the measure it costs nothing beyond the
record type, and it adds nothing to `K`. The cell case that motivated the existential proposal is a *translation*
concern for Rust ingestion, not a composition one.

### 5.4 Transformations are components too

A transformation is a definition over quoted terms, of type `meta.Expr → meta.Expr` (`Meta/Quote.lean`). It is
trusted in one of two ways:

- **generic**: a Lean theorem about all inputs, like the rewrite `registry`;
- **per use**, by translation validation: each output carries `Evidence.rewrite` steps or an equivalence obligation
  of its own.

Agent-written transformations default to per-use validation. A transformation earns generic trust only through a
Lean proof.

## 6. Contracts that compose, and the obligations they generate

### 6.1 The linking rule

```
c ⊨ (A_c, G_c)                       -- c : Cap → Prov
b ⊨ G_b                              -- b : Cap   (a provider, itself possibly c'(k'))
G_b ⇒ A_c                            -- the link obligation
─────────────────────────────────────
app c b ⊨ G_c(b, ·)
```

The rule is modus ponens after instantiating `all Cap` at the value of `b`. Its only per-link cost is the
implication `G_b ⇒ A_c`, a `PropExpr` discharged with ordinary evidence (`decide` on finite domains, `bounded` rows
as test evidence, `leanTerm`, `assume`). Composites compose again: `G_c(b, ·)` is the guarantee the next consumer's
assumption is checked against. So guarantees about a composite follow from the parts' contracts and one implication
per link, never from re-verifying the parts.

### 6.2 Feedback and cycles

A cyclic link (`fix`) or a Mealy loop needs an *invariant*, because circular assume–guarantee is unsound without
induction. The obligation is: `Inv(init)`, and every step preserves `Inv` under the components' contracts. This is
`MachineDecl.invariants` and `applyTransition`'s check (`Semantics/Machine.lean`), stated as a proposition instead of
enforced only at run time.

### 6.3 Resources

The cost semantics (`Cost/Machine.lean`) builds a series–parallel graph whose step leaves count exactly the
machine's steps (`crun_steps`). Resource contracts therefore compose by the graph: `seq` adds work and adds span;
`par` adds work and takes the maximum span. A real-time bound on a composite (`ResourceDecl` with
`ResourceBound.steps` and `ResourceBasis.proven`) follows from the parts' bounds. On `P` processors the BRIEF's
scheduling bound (`W/P + S`) applies.

### 6.4 Authority

The requested authority of a composite is the set of host operations reachable from its entry point
(`hostOpsOf`, `analyse.newHostOps`). With capability passing it is the union of the authority of the host adapters
actually linked in, and no part can widen it: a component that is not an adapter references no `host.*`
operation. That rule is checked over `Expr.refs` (section 12.5). Grants stay outside programs ("programs cannot
construct policies").

### 6.5 Obligations per operator

| Operation | Obligation | Discharged by |
|---|---|---|
| any commit | every definition typed (`checkSnapshot`) **and every proposition typed** (section 12.2) | the checker |
| link `app c b` | `G_b ⇒ A_c` | evidence on the implication |
| adapt | the adapter's own contract (a coercion law, or `post ; pre = id` where round-tripping is promised) | evidence |
| substitute `c ↦ c'` | `C(c') ⊑ C(use)` at every use, replacing the vacuous `equivStmt` (section 12.4) | evidence; the contextual theorem makes it sufficient |
| specialise | none per use: `search_obsEq` | the certificate (`Evidence.rewrite`) |
| extract (section 9) | `app (abstract D) F ≅ D`: β | a rewrite certificate; the theorem is proved once |
| feedback / loop | an invariant and its preservation | evidence |
| host adapter | it refines its pure model under its host assumption | agreement evidence, as for primitives (`Primitive/Agreement.lean`), or `assume` in the trusted base |
| resource | composite bound from part bounds | the cost graph |
| authority | no `host.*` reference outside adapters; requested ⊆ permitted | the commit check and the existing authority analysis |

## 7. The host boundary, and every kind of software through one model

Two host forms cover everything, and both are the same request/response strategy (section 4.2).

- **Run to completion.** `main : HostCaps -[ρ]→ Exit`. The trusted host builds `HostCaps`, a record of adapters that
  `perform host.*`, and drives the machine through `Outcome.request` and `resume`.
- **Reactive.** `step : S × In → S × List Cmd`, pure. The host loop feeds inputs and interprets the commands, which are
  typed against a `CmdSchemaDecl` and filtered by `Gate.filter`. Outputs are data, so a reactive component needs no
  effects at all. This is the shape `Gate/Filter.lean` already assumes ("a program hosted as a pure step function"),
  and the shape Eidovra's specification fixes (`transition(state, envelope) -> (state, Vec<Effect>)`, its
  `architecture/contracts.md`).

| Kind | Its composition in this algebra | What is reused generically |
|---|---|---|
| Headless executable | `main` over host capabilities | argument parsing, file and stream adapters |
| Computational pipeline | `seq` of pure functions over arrays; `map`/`fold` for bulk data | every pass whose contract fits |
| Interactive application | Mealy `step` + a pure `view : S → ViewModel`; input events are `In` | Mealy combinators: undo history, replay, record |
| Graphical application | `view` produces frame descriptions; per-pixel and per-vertex work is pure `map` over arrays | placement on the GPU is the compiler's choice, as the BRIEF's hardware law demands; schedule independence makes it unobservable |
| Real-time system | a Mealy `step` with a proven `ResourceBound.steps` per step | the cost algebra (section 6.3) |
| Distributed service | several Mealy machines `par`-composed with a *network component*, itself a machine with stated delivery assumptions; nondeterminism is a capability (an oracle function), and specifications quantify over it with `all` | the network models (reliable FIFO, lossy, partitioned), written once; `Sim.Sched` as the executable reference |

No kind is privileged: the kernel sees closed terms, and the host sees requests or commands. Where a machine runs
(which process, which node, CPU or GPU) is a placement, like the GPU placement of pure data-parallel work. It is not
part of the semantics, because composition goes through capabilities and message components whose assumptions are
stated.

## 8. Discovery, from the algebra

A hole is a position `□ : τ` with an assumption `A_□` that its context places on it (section 6.1). Discovery returns
the library terms that can fill it, in order of cost:

1. **By type.** Definitions whose type unifies with `τ` up to type-parameter instantiation and record-field order,
   in a normal form fixed once (open question 3). The index is derived from the snapshot, like `Query.Index`: one row
   per definition, keyed by the normalised type.
2. **By contract.** Among those, the ones with a guarantee `G` attached (section 12.6) such that `G ⇒ A_□` is
   *already discharged* (cost 0) or *decidable now*, through `decide` on finite domains or `bounded` rows as a filter.
3. **By behaviour.** Run the candidates on probe vectors on the reference machine and group them by output
   fingerprint. This is how the Quarry report found the four JavaScript copies of the fee rule and showed that they
   disagree with the five implementations that agree with `CONTRACT.md` (`fee-agreement`: 5,040 of 34,560 points
   differ). Behavioural classes are the library's empirical equivalence classes, and they shrink `n` in the selection
   cost.
4. **By composition.** If nothing fits, search for small compositions `adapt pre c post` or `seq c₁ c₂` whose type
   fits, ordered by the measure. The adapters are drawn from the library first.

What makes discovery work here is the algebra, not a catalogue. Types are interfaces, contracts are attached, and
the selection cost in `N` rewards stating contracts that narrow the search.

## 9. Extraction from code not designed for reuse

Ingested code reaches layer 3 through its dialect's translation (`l2.up`). Extraction then needs no cooperation from
the original design.

1. **Choose a definition set `D`.** Usually the closure of one function under `calls`, cut at the boundary the user
   asks for.
2. **Abstract its free references.** `F = refs(D) \ D` (`Expr.refs`). Every reference to something outside `D` (a
   database handle's methods, a settings reader, a clock) becomes a field of `Cap`. Every `perform host.*` inside `D`
   becomes a call to a capability field: this is *effect lifting*. The extracted component is `abstract D : Cap → Prov`.
3. **Prove it once, for every extraction.** `app (abstract D) F` reduces to `D` by β. That is a registered rewrite
   with a soundness theorem, so the per-extraction evidence is a certificate (`Evidence.rewrite`) and costs nothing in
   `N`.
4. **Narrow stringly interfaces by specialisation.** Code written against a generic capability (`execute(sql: str,
   params)`) uses it at constant arguments. Specialising the capability on each literal statement text gives one typed
   operation per statement (`insert_ledger_row`, `sum_ledger_for_member`). Partial evaluation on a literal is
   `spec`, with `search_obsEq`.
5. **State its contract.** At first the contract is the strongest one available, "behaves as the original"
   (equivalence with the ingested definition, true by construction). It is weakened to a property when a new use
   needs substitutability. Properties come from the codebase's own claims (Quarry's `CLAIMS.md`), from agreement sweeps
   (`bounded` evidence), or from proofs.
6. **Refuse instead of approximating.** A construct the translation refused (`l2.up … Refused`) makes the extraction
   of every definition reaching it a named refusal. This is `Ingested.close`'s rule (`Noema/Ingest/IR.lean`) applied to
   components.

Existing applications are subjects here, not authorities. The extracted component's contract is what the new
construction relies on; the original program's architecture (its module boundaries, its framework) is not kept
unless a contract needs it.

## 10. Synthesis of only what is missing

1. State `Φ` as typed holes with contracts. `N_spec` is paid here, and only for the parts no library proposition
   entails.
2. For each hole, run discovery (section 8). A hit costs selection bits and a link obligation.
3. For a miss, take the **residual specification**: the hole's `A_□`, weakened by whatever the surrounding composites
   already guarantee. In assume–guarantee terms this is the contract quotient `C_□ = C_Φ / C_context`. Its typical
   form is exactly the assumption the context places on the hole.
4. Search compositions and specialisations against the residual (step 4 of section 8).
5. Only then write a new definition for the residual. That definition is the only `N_new` of the construction, and it
   is checked against a contract that is already stated.
6. If the residual specification is itself executable (a pure total function, as many business rules are), it *is*
   the implementation: `N_new = 0` beyond `N_spec`, and a faster implementation is a later refinement with an
   obligation, done only if a resource contract demands it.

## 11. Organisational units, derived rather than assumed

- **A "chassis" or "framework"** is a component whose type is `Holes → App`: a higher-order definition. It is
  reused like any definition (selection bits) and needs no object kind of its own.
- **A "kit"** is a record of components that share interface types: a value of a record type.
- **A "seed"** is the measure itself: the authored objects and derivation inputs of a construction relative to its
  library (section 1.2).
- **A "plugin"** keeps its meaning in `docs/plugins.md`: a unit of *Noema's* code (layers 1–2), not of composed
  software.

A privileged construct for any of these would add to `K` and leave `N` unchanged, because each is already
expressible as a definition. The measure therefore rules them out (section 14).

## 12. Extensions, each against a limitation

### 12.1 Effect-row variables in arrow types — **owner decision** (kernel, trusted base)

- **Limitation.** **closed-rows**, and through it **no-refinement-prop**. A component must be instantiated with *pure*
  capability models so that its contract can be stated with `holds` and checked, and with *host* adapters so that it
  can run. Today those are two different types.
  - Typing a pure model at the host row is possible (`HasType.weaken`), but then `all` over that capability type
    includes effectful closures, for which `holds` is false. The contract becomes unprovable.
  - A component therefore has to be written twice, or generated per row.
- **Change.**
  - `Ty.arrow dom eff cod` gains row variables: `eff` becomes a list of operations plus optional row variables.
  - `DefDecl` gains a count of row parameters, and `Expr.ref` instantiates them alongside `targs`.
  - Typing checks row inclusion modulo the variables.
  - **The machine does not change**: rows are erased at run time, which `step` ignores today already. Backends do
    not change either.
- **Proof work.**
  - `Typing`, `TySubst`, `Check` (soundness and completeness of `infer`), `Safety` (the `L ⊆ E` premises) and
    `Canon` (encoding).
  - A *row-parametricity* theorem: since `step` never reads a row, instantiating rows changes no behaviour. That
    theorem transfers a contract proved at the pure instance to the host instance, through the adapter's refinement
    obligation.
- **Compared by the measure.**

  | Option | N per extra row | E | K |
  |---|---|---|---|
  | row variables | 0 (one definition) | one proof per component | one kernel change |
  | monomorphise by a generator | 0 (derived) | one proof per instance, unless a Lean meta-theorem covers the generator | a generator per combinator |
  | copy by hand | `|c|` per row | per copy | 0 |

  `N` does not decide between the first two options; `E`, store size and the cost of keeping the copies consistent
  do. **Recommendation: adopt.**

### 12.2 Typed propositions at commit — **owner decision** (core checker; changes what a commit accepts)

- **Limitation.** **untyped-props**: a contract over a missing type is vacuously true.
- **Change.**
  - `checkObject` gains a `.prop` case: each `holds e` must type `bool` under the binders' types with `E = []`; each
    `all ty` must range over a well-formed type; each `obsEq a b` must give both sides the same type.
  - A theorem: typed propositions are not vacuous through missing types.
  - Removing or retyping a type that a proposition uses becomes a commit problem (`Problem.typeErrors`), not a silent
    weakening.
- **Recommendation: adopt.** No other extension is meaningful without it.

### 12.3 Contextual refinement theory — no trusted-base change, a proof development

- **Limitation.** **first-order-obs**: the monotonicity law (`c' ⊑ c ⇒ D[c'] ⊑ D[c]`) and the interchange and fusion
  laws for effectful parts have no theorem.
- **Change.**
  - A step-indexed logical relation over the existing machine in `Noema.Semantics`, with the fundamental lemma
    (compatibility for every `Expr` constructor) and soundness with respect to `CRefines`.
  - The kernel does not change. The proofs grow `manifest/theorems.json`, and `noema-audit` checks them as usual.
- **Recommendation: adopt.** It is what turns per-link obligations into guarantees about whole programs.

### 12.4 A non-vacuous substitution obligation — **owner decision** (changes what a commit accepts)

- **Limitation.** **vacuous-equiv**.
- **Change.** `equivStmt` for a changed function definition becomes one of two statements:
  - the *extensional* statement `all dom₁ … all domₙ (obsEq (app … (ref old) #…) (app … (ref new) #…))`, applied up
    to a first-order result;
  - where the use sites rely only on contracts, the contract refinement `C(new) ⊑ C(use)` (section 4.4).
  For results that stay higher order, the obligation is the logical relation of 12.3.
- **Recommendation: adopt.** Until then, leave the gate as it is (conservative: such changes need
  `authorizedChanges`).

### 12.5 The capability rule — commit policy, not kernel

- **Limitation.** None in the code; this is a rule of the architecture.
  - Authority must not widen inside composition (section 6.4).
  - Contracts quantify over capabilities, which is only meaningful if components reach the host *through* them.
- **Change.**
  - A commit check: a definition that is not marked as a host adapter references no `host.*` operation.
  - Ingested definitions are exempt, so that ingestion stays faithful (VISION: the ingested source is the fixed
    point). Extraction (section 9) lifts their effects into capabilities.
- **Recommendation: adopt, as a policy flag on authored namespaces.**

### 12.6 Contract attachment — no kernel change

- **Limitation.** **floating-contracts**.
- **Change.**
  - A value object `c.about:<prop>` of type `c.About = About (subject : str) (kind : str)`, where `kind` is
    `assume` or `guarantee`.
  - It is written like `l2.link`: a link object of its own, so a contract is never rewritten when it is attached.
  - The discovery index reads these links.
- **Alternative.** A `subject` field in `PropDecl`. It is a kernel data change with the same information. It is
  rejected because it changes `Canon` and `Graph/Object.lean` for no gain in `N`.

### 12.7 Effect handlers in the kernel — not proposed

- **Limitation they would address.** **no-linking**.
- **Why they are not needed.** Linking is application under capability passing (sections 5.1, 6.1).
- **What capability passing does not express.**
  - *Non-tail-resumptive* handlers: generators, backtracking, coroutine suspension.
  - Those are expressed in two ways. A Mealy machine covers suspension that crosses the host boundary (the host loop
    is the scheduler). A library interaction-tree type, generated per signature (`Ret r | Op_i A_i (B_i → T)`, a
    plain recursive `adt` with arrow fields), covers suspension inside a component.
- **Compared by the measure.**

  | Option | N | E | K and blast radius |
  |---|---|---|---|
  | kernel `handle` | equal to capability passing for tail-resumptive uses | extra proof work on safety, equivalence, parallel and cost | a continuation `Value` constructor; every backend (C, Wasm, generated Lean) must implement delimited continuations |
  | capability passing + interaction-tree library | equal | per-signature types are derived (cost 0); laws proved once for the generator | none |

- **Recommendation: no kernel handlers now.** Revisit only if a subject needs in-component suspension at a scale where
  interaction trees fail the hardware law after fusion (open question 4).

### 12.8 Layer-3 coverage — existing work, a dependency rather than an extension

- **Limitation.** **thin-layer-3**: extraction cannot start below layer 3.
- **The existing tasks are the route.** NMIR to layer 3 (WG-6474's scope), the Rust error-return blocks (WG-6598),
  Quarry's functions (WG-6604, WG-6605, WG-6606), and shaders authored as layer-3 kernels with a SPIR-V/WGSL printer
  (WG-6580) instead of `SemObject.spirv` blobs.

## 13. Validation subjects

The figures are estimates, in new expression and type nodes (section 1.3). "Selection" means a reuse charged
`⌈log₂ n⌉` bits.

### 13.1 Quarry fee and ledger: extraction from a polyglot codebase

- **Construction.** A new headless executable `statement MEMBER` that prints each non-cancelled reservation with its
  recomputed fee and flags the ones whose ledger row differs. That is the behaviour of the C# report
  `FeeReports.ForMemberAsync`, rebuilt from parts; the existing report is a subject, not a template.
- **Reused.**
  - The fee rule `quote`. It is closed and pure, with no capabilities, and is already at layer 3 (Rust, with WG-6598
    open). Five implementations agree with `CONTRACT.md` and four legacy copies disagree. Behavioural discovery
    separates them, and the contract picks the rule, so the legacy copies are never candidates. Cost: selection,
    `n = 1` once the contract is attached.
  - The ledger sum (`booking.rs` `balance`) and the reservation listing. They are extracted (section 9): `&Connection`
    becomes a capability, and each literal SQL text becomes a typed operation by specialisation. This depends on the
    SQL dialect reaching layer 3 (WG-6604..6606).
  - The host adapters for console output and the database, written once.
- **New.**
  - `N_spec`: the mismatch predicate, `mismatch(r) ⇔ ledger_server(r) ≠ quote(class(tool r), minutes r, tier(member),
    flags r)`. About 25–35 nodes.
  - `N_glue`: the per-reservation comparison and formatting composition. About 30–50 nodes.
  - `N_new = 0`: the predicate is executable, so it is the implementation (section 10, step 6).
- **Obligations.** A link implication for `quote`'s contract (proved once and reused); the extraction certificates
  (β); the adapter refinement for the database, by agreement against the SQL dialect's layer-3 model of `fee_ledger`.
- **What it validates.** Extraction from code not built for reuse, contract-based discovery that rejects wrong
  copies, and executable specifications.

### 13.2 Eidovra slice: interactive and graphical

- **Construction.** The slice the Eidovra specification orders first (its ADR-0015, step 2): the raster palette model
  and one sprite command, as Noema definitions, hosted reactively.
- **Reused (once the library holds it).**
  - The generic Mealy host pattern: envelope validation, a `step` that runs `authorize`, the domain transition and
    `authorize_effects`, and command output through `CmdSchemaDecl` and `Gate.filter`.
  - The generic undo history: a transformation `history : Mealy S I O → Mealy (Hist S) (I + Undo) O`, written once.
  - Arrays and maps from the library models.
- **New.**
  - `N_spec`: the palette invariants from the palette requirements (size bound, colour validity, index stability)
    and the command's pre- and postconditions. About 60–120 nodes.
  - `N_new`: the palette type and its operations, and the command's transition. About 150–300 nodes.
  - `N_glue`: one instantiation of the host pattern. About 10–20 nodes.
  - The first subject also pays for the generic Mealy, undo and history definitions themselves (about 150–250 nodes).
    Every later Eidovra subsystem reuses them for selection bits.
- **Obligations.** Invariant preservation per transition (section 6.2); the effect-list contract against the command
  schema; the view projection's typing.
- **What it validates.** Interactive and graphical software without a framework object. The *genuinely new*
  information here is mostly the domain, as it should be: no palette editor exists in the store.

### 13.3 nyn renderer pipeline: computation with GPU work

- **Construction.** Add one post-processing pass (an outline pass) to the frame pipeline, under a per-frame step
  budget.
- **Reused.**
  - The frame as a `seq` of passes over structure-of-arrays buffers.
  - Every existing pass.
  - GPU placement by the compiler, made unobservable by `parallel_eq_sequential`.
- **New.**
  - `N_new`: the pass kernel, a pure `map` over pixels with a neighbourhood read. About 50–120 nodes.
  - `N_glue`: one insertion into the `seq`. About 3–5 nodes.
  - `N_spec`: its resource bound and its output contract. About 15–30 nodes.
- **Obligations.** The link typing; the composite step bound from the cost graph (section 6.3); agreement of the
  printed shader with the reference machine (the target's agreement evidence).
- **Blocked on.** **thin-layer-3** for nyn (NMIR has no layer-3 translation; shaders are `spirv` bytes). Until that
  is closed, the existing passes cannot be reused, `N` for this subject is the whole pipeline, and the measure says so
  plainly.
- **What it validates.** Pipelines, data-parallel work, and resource contracts that compose.

### 13.4 Quarry booking under concurrency: a distributed service

- **Construction.** The claim `booking.concurrent-one-wins`: two services (Rust and C#) book against one database, and
  for any two concurrent requests for overlapping slots of one tool exactly one succeeds.
- **Model.**
  - Each service's handler is a Mealy component over requests, extracted from `booking.rs` `book` and the C# route.
  - The database is a component with a stated assumption: serialisable transactions, recorded as `assume` evidence
    and listed in the trusted base, as SQLite is today in `docs/SECURITY.md`.
  - The scheduler is an oracle capability, and the contract quantifies over it (`all` over the oracle's function
    type). `Sim.Sched` gives a seeded executable reference for `bounded` evidence.
- **New.**
  - `N_spec`: the no-overlap invariant over the reservations state (about 20–30 nodes) and the serialisability
    assumption (about 10 nodes).
  - `N_glue`: the network composition. About 15–25 nodes.
  - `N_new = 0`.
- **Obligations.** Each handler transaction preserves the invariant (local); serialisability turns local
  preservation into global preservation. That rule is proved once in Lean for the network pattern.
- **What it validates.** Distributed services, nondeterminism as a capability, and assumptions recorded as trust,
  not hidden.

## 14. Rejected alternatives, compared on `(N, E, K)`

| Alternative | N | E | K | Verdict |
|---|---|---|---|---|
| A privileged chassis, kit or seed object kind | same as a higher-order definition | same | a new `SemObject` constructor, codec, checker case and merge class | rejected: `K > 0` for `ΔN = 0` |
| A separate module or functor language over definitions | same as records of closures | same or more | a second binding structure in the kernel | rejected for the same reason |
| Kernel effect handlers | same for tail-resumptive linking | more | continuations in every backend | not now (section 12.7) |
| Monomorphising generators instead of row variables | same | multiplied per instance | generators | second choice (section 12.1) |
| Reuse by copying source across languages | `|c|` per copy | per copy | 0 | rejected: the measure charges the copy; the Quarry legacy copies show the cost in correctness |
| Contracts as program-level specifications (refinement to a spec program) | specification programs are larger than predicates, and must be deterministic (`CRefines` over a deterministic machine) | similar | `refines` in `PropExpr` | rejected in favour of predicates plus contract refinement |
| Keeping existing applications' architecture for compatibility | pays for structure no contract needs | more | 0 | rejected by the brief; extraction keeps only contracts |

## 15. Order of work, by dependency

What unblocks what. Each item is a scope, not a size.

1. Typed propositions (12.2) and contract attachment (12.6). Everything that reads contracts depends on them.
2. Derivation records (4.5) and the measure's calculator, which reads a transaction and prints `N`, `E` and `K` with
   the split. These make every later step measurable.
3. Effect-row variables (12.1), with row parametricity. Generic library components depend on them.
4. The generic library: the operators of section 5.2, the Mealy host pattern, the network models, and host adapters
   with their pure models and agreement evidence.
5. The contextual refinement theory (12.3), then the substitution obligation (12.4) built on it.
6. The discovery index (section 8), by type, then by contract, then by behaviour.
7. Extraction (section 9) on Quarry, which needs layer-3 coverage (12.8) for the SQL and the Rust error blocks.
8. The subjects of section 13 as acceptance cases, each reporting its measured `(N, E, K)`.

## 16. Open questions and owner decisions

### Owner decisions

1. **Effect-row variables in the kernel's arrow types (12.1).** Recommendation: adopt. It is the only kernel change
   this architecture needs. The machine and the backends do not change.
2. **Typed propositions at commit (12.2).** Recommendation: adopt, first. It closes a vacuity hole independent of
   composition.
3. **Replace the function-definition equivalence obligation (12.4).** Recommendation: adopt, after 12.3. Until then,
   keep the conservative gate.
4. **No effect handlers in the kernel (12.7).** Recommendation: capability passing for linking, Mealy machines for
   suspension across the host boundary, a generated interaction-tree library for suspension inside a component.
5. **The capability rule for authored code (12.5).** Recommendation: adopt as a commit policy on authored namespaces.
   Ingested code is exempt, and extraction lifts its effects.
6. **Contract attachment by link objects, not a `PropDecl` field (12.6).** Recommendation: link objects.
7. **The measure `(N, E, K)` as the reported figure of every composition task (section 1).** Recommendation: adopt.
   Selection bits are computed from the discovery index once it exists, and from type-unification counts before that.
8. **Evidence class of host adapters.** Recommendation: agreement evidence against their pure models, by the
   primitive-agreement route. Adapters that cannot be compared (the GPU driver, the OS) are listed as trusted, as
   `docs/SECURITY.md` lists them today.

### Open questions

1. **How strong should commit-level equivalence be for higher-order results?** The extensional form (12.4) covers
   first-order results. The logical relation covers the rest, at a proof cost. Recommendation: require the logical
   relation only where a use site depends on a function-valued result, and use the extensional form elsewhere.
2. **At what status may an extracted component be reused?** Its "behaves as the original" contract is proven by
   construction, but properties inferred from sweeps are `boundedVerified`. Recommendation: allow reuse at
   `boundedVerified` for test-class guarantees, mark composites that inherit them in the report, and never let them
   count as `proven`.
3. **What is the normal form of interface types for discovery?** Field order of records, type-parameter order, and
   whether isomorphic records (same fields, different names) are one interface. Recommendation: field names are part
   of the interface; parameter order is normalised; isomorphism is an adapter found by discovery step 4, not an
   identity.
4. **Do capability passing and interaction trees meet the hardware law after specialisation?** Indirect calls through
   capability records, and tree allocation, are removed by specialising on known providers. Recommendation: measure on
   subject 13.3 once a pipeline is at layer 3; if fusion leaves a residue, treat it as a design flaw in the
   specialiser, not as a reason for kernel handlers.
5. **How do contracts over nondeterministic networks interact with the deterministic machine?** Quantifying over an
   oracle function makes every schedule an input. Recommendation: adopt that, with `Sim.Sched` seeds as bounded
   evidence and Lean proofs for the network patterns.
6. **What is the identity of a component extracted from several dialect constructs?** Recommendation: the id is
   derived from the root construct's `<dialect>:<key>` and the extraction rule, recorded in its derivation record, so
   re-extraction after a source change updates the same component.
