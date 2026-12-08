# Composition and synthesis: synthesis of the three proposals

Task-ID: WG-6612. Compares `composition-a.md` (algebraic, specification first), `composition-b.md` (the construction
loop, information-theoretic) and `composition-c.md` (extraction first), checks every load-bearing kernel claim against
Noema `master` at `ceba070`, and recommends one architecture. This is a read-only study: nothing was built, run or tested.
Section 10 relates the result to the seed-chassis round (WG-6611) and is the only part that reads that round.

---

## 1. The problem

An agent should be able to build any executable software (an interactive or graphical application, a computational
pipeline, a distributed service, a real-time system, a headless tool) out of what Noema already holds. That means
finding existing semantic objects, whether authored or ingested from code never meant for reuse, and composing,
parameterising, adapting, specialising, extending and transforming them. It writes only what is genuinely missing, and
every result keeps checked behavioural guarantees. Composition has to work the same way at every scale, from one
primitive to a whole system. It must not depend on a predetermined unit (seed, kit, chassis, framework) or a
privileged runtime model. The objective is to minimise the genuinely new semantic information a construction needs.
The design must therefore fix three things: what is counted as information, what the minimum fundamental mechanisms
are, and which of today's kernel limitations must change for those mechanisms to carry guarantees.

---

## 2. Comparison

### 2.1 Summary table

| Dimension | A: algebraic, specification first | B: construction loop | C: extraction first |
|---|---|---|---|
| **Abstractions** | A component is any closed typed definition `∀ā. Cap → Prov`. Its interface is its type, its requirements are a record of capabilities (parameters), its contract is an assume–guarantee pair | Four: goal and hole (a `defn` with body `fail τ "hole"`), contract plus evidence, the component as a pure step function `σ × In → σ × list Out`, and the boundary | A unit is a derived view: a root set closed under `deps`, with a derived interface (type, required effect operations, state footprint, contracts, authority). Nothing is stored for it |
| **Operators** | The seven kernel term formers (`app`/`ref`, `fn`, `con`, `case`, `letE`, `fn` self-binding, `perform`). Everything else (`seq`, `par`, `map`, `adapt`, `spec`, `loop`, `fix`) is a library definition with laws | Five store-level mechanisms (fill, instantiate, abstract, rewrite, translate). Patterns (serial, parallel, feedback, adapter, actor, channel, framework) are generic `defn`s | Four existing (link, apply, sequence, substitute) and three new core transformations (`bind`, `embed`, generalise/instantiate with witness), each with a theorem proved once |
| **Contracts** | `all Cap (imp (A #0) (G #0 (app c #0)))`. Contract refinement `(A',G') ⊑ (A,G)`. Attached by link objects `c.about` | Existing `PropDecl` with `holds`, examples as `holds` contracts, reference behaviours by `obsEq`. No new proposition form | Pre/post, function equivalence in the extensional (`SemEq`) form, instantiation witnesses, lens laws, recovered laws promoted from `property` |
| **Obligations** | One implication per link (`G_b ⇒ A_c`), invariants for feedback, adapter refinement, cost composition, authority. Replace `equivStmt` | Hole contracts re-verified on fill. `obsEq` certificate for abstraction and specialisation. Per-rule translation proofs | `bind_sound` and `embed_frame` once, plus per use: the implementation's contract, lens laws, witnesses. Replace `equivStmt` |
| **Discovery** | Type (unification), contract (discharged implication), behaviour (probe fingerprints), composition search | An index tower: structural identity (`sid`), type key, behaviour fingerprint, law key, equivalence classes, provenance. Then residual computation | Type up to adaptation, required operations and footprint, behaviour fingerprint, contract shape, provenance and specification links |
| **Representation** | Derivation records `d.Derivation`, contract links `c.About`, and an interaction-tree library generated per signature | Goals as draft snapshots, derived index objects under `ix.`, holes by convention | Derivation records, `eq.Class` objects, policy values made visible to code through a derivation `value ↦ defn`, wider `quoteObj` |
| **Extraction** | Abstract a definition set over its free references; *effect lifting* turns `perform` into capability calls; specialise stringly interfaces; "proved by β" | Anti-unification (least general generalisation), effect slicing into pure core and shell, same-behaviour classes across languages | Seven extraction operations, each the inverse of a composition operator: slice, narrow footprint, isolate effects, generalise, separate policy, de-duplicate, recover laws |
| **Runtime neutrality** | One model: a deterministic strategy in a request/response game. Run to completion = `main` over host capabilities. Reactive = pure `step` with commands through `Gate.filter` | The pure step function is the universal component. Effects reach the world only at the edge, as `perform` or as gated commands | A runtime is only a binding target: host operations, a trusted runtime or a simulator. Applications are units whose remaining operations are host commands |
| **Kernel impact** | One kernel change: effect-row variables (adopt). Checker change: typed propositions. Acceptance change: non-vacuous `equivStmt`. A contextual refinement theory as a proof development | Kernel: effect variables (adopt after measurement) and handlers (defer). Core: fixed-width `enumTy`. Placement model (owner) | None to start. Acceptance change: `equivStmt`. Core: constructor β rule, guarded enumeration, wider `quoteObj`. Effect variables, existentials and `refines` deferred |
| **The measure** | `(N, E, K)`: canonical bits of authored objects, with references to the library charged `⌈log₂ n⌉` (`n` = discovery candidates). Evidence `E` and decoder additions `K` reported apart | `N(Δ)`: canonical bits of the smallest accepted transaction. References cost `⌈log₂ |L|⌉`, new names cost a token, `leanTerm` proofs are *charged*, certificates found by a fixed search are free. `I_spec` and a trust ledger beside it | `NSI`: the smallest recipe with the decoder fixed. Derivation calls are charged, references cost `⌈log₂ |L_τ|⌉`, names are free, evidence is excluded and reported as `VB` |
| **Validation results** | Four subjects (Quarry fee and ledger, Eidovra slice, nyn outline pass, Quarry concurrent booking). Node counts are estimates. nyn is blocked on NMIR having no layer 3, Quarry on WG-6598/6604/6605 | The same four. Bit counts are estimates. The same blockers, plus Eidovra's emit path (WG-6288, WG-6291) | The same four, plus Ghidra footprints. Estimates only. The same blockers |

### 2.2 How to read the validation results

All three use the same four subjects, which makes them comparable. None of the figures is measured: every proposal
labels its counts as estimates. They agree on three things. Each subject's genuinely new part is its domain content,
meaning the mismatch predicate, the blend formulas, the pass kernel and the no-overlap invariant. Glue is small. Every
subject that reuses ingested code is blocked by layer-3 coverage, not by the composition design. The subjects
therefore validate that the architectures *can express* the cases. They do not yet validate the measure, and the first
measured `N` is a task (section 8, task 9).

---

## 3. Where the three agree: the settled core

These points are common to all three, survive verification (section 5) and are adopted without further argument.

1. **No new unit kind.** Components, units, frameworks, kits and chassis are ordinary definitions (or derived views of
   them). A framework is a higher-order definition, or a unit with open requirements. A kit is a record of
   components. A seed keeps its VISION meaning, a regenerable description, and that meaning *is* the measure. A
   privileged construct costs decoder bits and saves nothing.
2. **Composition is the kernel's typed λ-calculus.** Application with type arguments, abstraction, records and sums,
   and `let` are enough to link components at every level of abstraction. No composition operator needs a new term
   former.
3. **The stateful and reactive shape is a pure step function.** `σ × In → σ × list Out`, with effects returned as
   data and filtered by `Gate.filter` against a `CmdSchemaDecl`. Run-to-completion programs are the other shape, and
   both are one request/response strategy on the reference machine. The gate already assumes this shape
   (`Noema/Gate/Filter.lean` header), and so does Eidovra's `transition`.
4. **No effect handlers in the kernel now.** Capability passing (A), static binding (C) or the step pattern (B) covers
   every static composition. Handlers would change observations, every backend and the safety proofs.
5. **No `refines` and no existential in `PropExpr`; no existential types.** Predicates and extensional equivalence
   cover the subjects. Hidden state is handled by closures or unrolling (but see section 5.2).
6. **Derived objects cost nothing beyond their inputs, and the decoder is fixed.** This is VISION's seed rule:
   "anything added to the decoder afterwards is charged to the seed". All three count canonical-encoding bits and
   charge a reference to the library for the choice it makes, not for the bytes of its name.
7. **Discovery indexes are derived and never trusted.** Every hit is a candidate confirmed by evidence, the rule
   `docs/SPEC.md` §3 already applies to content hashes. All three want a type index and a behaviour fingerprint on
   fixed, seeded probes that keep edge classes (BRIEF's sampling rule).
8. **Same-behaviour classes across languages are stored relations.** This closes WG-6608's `no-same-rule-relation`,
   with the Quarry fee rule as the first fixture: five agreeing implementations, four legacy copies, and one
   counterexample recorded.
9. **Derivation records as value objects** (`l2.up` generalised). Replaying a record reproduces its outputs byte for
   byte, which is what makes "derived is free" checkable.
10. **The function-level equivalence statement must change** (A and C; B relies on it indirectly). Section 4 gives the
    exact status.
11. **Effect-row polymorphism is the one kernel extension with a concrete limitation behind it.** The evidence is the
    `@eff` variants and wrappers of the Rust translation (`docs/design/rust-translation.md` line 354), the TypeScript
    refusal `js.refused.callback-effect`, and Rust's `type:closure-fnmut`. They disagree only on *when* to adopt it.
12. **Real-time is a resource contract** (`ResourceDecl` steps, composed through the work/span cost semantics). GPU
    placement is a compiler decision under the hardware-congruency law, not part of composition.
13. **Layer-3 coverage is a dependency, not a design question.** This covers NMIR to layer 3, WG-6598, WG-6604, WG-6605,
    and shaders as layer-3 kernels.

---

## 4. Soundness findings

### 4.1 The function equivalence statement is vacuous, but not exploitable today

**The statement is vacuous.** For a changed definition, `Txn.equivStmt` yields `.obsEq a.body b.body`
(`Noema/Txn/Pipeline.lean:218-221`). `obligations` raises it for every behavioural or removed change not listed in
`authorizedChanges` (`:225-236`). A function body is a `fn`, which takes one step to a closure
(`Noema/Core/Machine.lean:112`). `Value.observe` maps every closure to `ObsVal.fn`
(`Noema/Semantics/Equiv.lean:144-146`). `PropExpr.denote` of `obsEq` is `CObsEq` (`Noema/Proof/Prop.lean:25`;
`Equiv.lean:266`). Both configurations therefore converge, with an empty trace, to the same observation under every
environment. **For any two function bodies the statement is true.** A and C are right. The Lean proof is a few lines,
and `commit_equivalence` (`Pipeline.lean:643`) is correspondingly weaker than its docstring: for a function it
certifies nothing about behaviour.

**It cannot be exploited today.** A commit is accepted only if every equivalence obligation is `proven`
(`Pipeline.lean:371-372`). The commit path's verifier is `Api.verifier = ⟨Optimize.checkEvidenceCert⟩`
(`Noema/Api/Handle.lean:85`). It is the only verifier besides `certVerifier`, which is the same function
(`Noema/Optimize/Cert.lean:123`), and a test stub. Taking each evidence kind in turn:

| Evidence | What the commit verifier answers for `obsEq fnA fnB` | Where |
|---|---|---|
| `decide` | `unresolved`: equal observations that are not first order are never `proven` | `Noema/Proof/Decide.lean:302-307` |
| `bounded` | at most `boundedVerified`, never `proven` | `Noema/Proof/Obligation.lean` (`checkBounded_not_proven`) |
| `leanTerm` | `unresolved`: "requires the isolated Lean kernel checker (shell)" | `Obligation.lean:78` |
| `assume` | `assumed` | `Obligation.lean` |
| `rewrite` | `proven` only if the steps replay `a` to exactly `b`, which is a real `RwStar` and hence a real equivalence (`checkCert_obsEq`) | `Cert.lean:66-83` |

The shell's sandboxed Lean checker is used only for primitive-agreement and rule-soundness obligations
(`NoemaShell/ProofCheck.lean:368`, `:394-400`), never for transaction obligations. So no accepted commit rests on the
vacuous statement. A function change passes today only with a sound rewrite certificate or by being declared in
`authorizedChanges`. A is right that "the gate is conservative". C's decision 1 ("today they can pass on a statement
that holds for every pair of bodies") overstates it.

**It becomes a real acceptance hole the moment Lean evidence is accepted for transaction obligations.** All three
proposals need that step (section 5.1). From then on a single short proof would let any unauthorised change to any
function commit as "proven equivalent". **The statement must be fixed before `leanTerm` is wired into the commit
verifier.** That is the first task and the first owner decision.

A related point: `authorizedChanges` is a field the transaction sets itself, and no gate restricts it (`gates`,
`Pipeline.lean:355-373`). The equivalence obligation therefore guards only against *undeclared* behavioural change. The
fix keeps that scope and makes the declaration mean something.

**The fix, and its limit.** For a function definition, generate the extensional statement
`all dom₁ … all domₙ (obsEq (app … (ref old) #…) (app … (ref new) #…))` up to a first-order result. That is `SemEq`
iterated over the curried arguments, as both A and C propose. Where the result is still a function or contains one,
there is no non-vacuous statement yet: the obligation should be `none` (statement unavailable, so not `proven`), not
the vacuous one. One further gap remains. `SemEq` quantifies only over well-typed arguments, while `CObsEq` lets
environments answer with ill-typed values (`Noema/Rewrite/Sound.lean` header, the `x + 0` example). Extensional
equality of a function therefore does not imply that every program behaves the same under *every* environment. The
theorem that makes the fixed statement sufficient is the contextual development (task 12), stated for well-typed
environments (C's open question).

### 4.2 Propositions are not type checked, and vacuous contracts are accepted as `proven` today

- `Check.checkObject` checks effects, foreign declarations, tools, command schemas, definitions and primitives, and
  accepts every other object, `.prop` included, through `| _, _ => .ok ()` (`Noema/Core/Check.lean:535-559`). **A is
  right.**
- A's example is a contract over a *removed* type. It is already caught: `PropExpr.refs` includes `Ty.refs`, which
  includes `adt` names (`Noema/Graph/Object.lean:413-415, 453-455`), and `refProblems` refuses dangling references
  (`Pipeline.lean:51-53`). What is not caught is a name that exists but is not a type (`all (adt <a defn id>) …`), a
  wrong arity, an ill-typed `holds` body, and `all (tvar i)` (`ValTy` has no `tvar` rule, `Noema/Core/Safety.lean:20-26`,
  first found by WG-6611).
- **Vacuous contracts are accepted as `proven` now, through `decide`.** `holdsVerdict` treats every final outcome
  other than `true`, including *stuck*, as `disproven` (`Decide.lean:261-264`). `impVerdict` makes `disproven ⇒ _`
  `proven` (`:286-290`). So `imp (holds <ill-typed e>) Q` is decided `proven` for any `Q`, and under `all bool` it
  needs only enumeration. This is not unsound with respect to `denote`, because the proposition really is true. It is
  a **specification hole**: a protected contract can be "proven" and say nothing, and every later change passes it.
  Type checking closes the ill-typed form. It does not close a well-typed false antecedent (`imp (holds false) Q`), so
  a non-vacuity check (section 8, task 2) is needed too.

### 4.3 Summary of every kernel claim checked

| Claim | By | Verdict | Evidence |
|---|---|---|---|
| `equivStmt` holds for any two function bodies | A, C | **True**; latent, not exploitable today (4.1) | `Pipeline.lean:218`, `Machine.lean:112`, `Equiv.lean:144-146`, `Handle.lean:85`, `Decide.lean:302-307`, `Obligation.lean:78` |
| `checkObject` accepts `.prop` via catch-all | A | **True** | `Check.lean:559` |
| A contract over a removed type is vacuously true and accepted | A | **Partly wrong**: dangling names are refused. Wrong-kind names, `tvar` and ill-typed antecedents are not, and the last is decided `proven` | `Pipeline.lean:51-53`, `Decide.lean:261-264, 286-290` |
| Content ids hash names, not contents | B | **True**, and documented | `Hash.lean:164`, `Canon.lean:683` (`encStr d`), `docs/SPEC.md:72-73` |
| `enumTy` refuses every fixed-width integer | B | **True**, `u8` included | `Decide.lean:85-86` |
| Effect rows are fixed lists | A, B, C | **True**. `Ty.arrow (eff : List EffId)` and `Ty.subst` copy `eff`. `HasType.app` needs the argument's type *exactly*, so row order matters and there is no arrow subsumption | `Syntax.lean:43, 152`, `Typing.lean:21` |
| Handlers exist only as Lean values | A, B, C | **True**. `structure Handler (σ)` is in `Sim/Drive.lean:27`. `Expr` has no handling construct | `Syntax.lean:680-692` |
| A `Deployment` runs one machine | A, B, C | **True**, and its `step` has no host effects | `Deploy/Model.lean:7, 32-40` |
| Code cannot reference stored data | C | **True**. `toProgram` exposes types, effects, definitions (and primitives as their reference definitions) and foreign signatures only | `Object.lean:586-590` |
| Extraction or abstraction is proved by one β step / a rewrite certificate | A, B, C | **False today** (5.1) | `Rules.lean:592-597, 642-644`, `Subst.lean:105-107`, `Cert.lean:31-42` |
| Metaprograms quote only definitions, types, effects | B, C | **True** | `Meta/Quote.lean:457-461` |
| β needs a value form, so a constructor argument has no certificate | C | **True**, and the problem is wider (5.1) | `Subst.lean:105-107` |

---

## 5. Where the claims of generality, minimality or "by construction" break

### 5.1 Shared failures

1. **No construction's contracts can reach `proven` in the commit path today.** Assume–guarantee contracts quantify
   over capability records whose fields are arrows (A §4.3). Laws are proved "once by `leanTerm` over binders of arrow
   type" (B §6.2). Lens laws and witnesses quantify over infinite domains (C §8.1). `enumTy` refuses arrow types, type
   variables and every infinite or fixed-width domain (`Decide.lean:79-92`). `bounded` rows bind only literals whose
   type equals the binder's (`Obligation.lean:41-42`). `leanTerm` is `unresolved` (`:78`). So every contract central
   to the three architectures is `assumed` at best. **A Lean-term verifier for `PropExpr.denote` obligations in the
   commit path is a prerequisite**, and none of the proposals lists it. By 4.1 it must come *after* the `equivStmt`
   fix and typed propositions.
2. **"Proved once by β" does not hold.** All three rest extraction or generalisation on a rewrite certificate:
   - A §9 step 3: `app (abstract D) F ≅ D` "by β … a registered rewrite";
   - B §6.1: abstraction "by a rewrite certificate (one `ruleBeta` step)";
   - C §5 and §8.1: witnesses `g p_i ≡ d_i` by β "after the constructor-value rule".

   Against the code:
   - **No rule unfolds a `ref`.** The registry has ten rules (`Rules.lean:642-644`) and none of them does. `g` is
     reached through `ref g`, so β never sees a `fn`. WG-6611 found the same gap.
   - **β is `app f v → let v in body`** for a *non-recursive* `fn` and a value form `v` (`var | lit | fn`,
     `Subst.lean:105-107`; `Rules.lean:592-597`). There is **no let-substitution rule**, because `let-elim` removes
     only an *unused* total binding. A capability record is a `con`, not a value form.
   - **Certificates are directed.** `checkCert old new` replays from `old` to exactly `new` (`Cert.lean:31-42`), so
     proving `d ≅ app (ref g) p` from `d` needs an *expansion*, which no rule provides.
   - **The witness statement is the vacuous one.** For a function-typed `d`, both C's witness `obsEq (app g p_i) d_i`
     and A's `≅` are the 4.1 statement.

   Closing this takes four verified additions to the rewrite layer: a program-relative δ rule, let-substitution of
   value forms, β for constructor values, and **join certificates** (both sides replayed to a common term). It also
   needs the fixed statement. None of these is a kernel change.
3. **Abstracting an arbitrary subterm is not one step** (B §6.1 "turn a subterm into a parameter", C generalise). A
   subterm that mentions variables bound around it cannot become a parameter without closure conversion (lambda
   lifting). A non-value subterm hoisted to a call argument is evaluated earlier, and possibly where the original
   never reached it. If it fails, diverges or performs, behaviour changes. The sound form lifts only closed value
   forms, or passes the subterm as a thunk.
4. **Fingerprints do not "soundly disprove" under fuel** (B §5.1, C §9). Two equivalent definitions that take
   different numbers of steps can differ only in that one exhausts the probe fuel. Only *terminating* differing
   outcomes are counterexamples. That is the `bounded` rule, where exhaustion is `unresolved`.

### 5.2 Proposal A

- **"Closures hide state" (§5.3) is wrong for mutable state.** `{ get : unit → A, put : A → unit }` "over private
  state" needs mutation, and the kernel has none. A pure `put` can only return a new object, `{ get, put : A → Self }`.
  That is a recursive record type: the coalgebraic encoding, or B's explicit step. A's existential-by-closure argument
  holds for immutable abstraction only.
- **Row parametricity is not enough to transfer contracts** (§12.1). Erasure shows that instantiating a *row* changes
  no behaviour. But the pure and the host instances also differ in the *capabilities supplied*. The transfer needs the
  adapter refinement plus the contextual theory (§12.3), which A lists later as a separate item.
- **The measure depends on an index that is not fixed** (§1.1). `n` is "the number of objects the discovery index
  returns for the type *and contract*". Contract matching is entailment, which is not computable, and the index
  changes as it improves, so `N` moves without the construction changing. A's own fallback (the count of
  type-unifying definitions) is the computable version.
- **"Typed propositions are not vacuous"** (§12.2) overclaims (4.2): type checking leaves false antecedents and needs
  the `tvar` refusal.
- **Interaction trees "cost 0, derived"** (§12.7): the per-signature generator is decoder code and is charged to `K`.

### 5.3 Proposal B

- **The measure charges proofs** (`leanTerm` at its bytes), so a weaker contract with a cheaper proof scores better.
  That is A's objection, and it is right. Making certificates free when "`T`'s bounded search finds them" ties `N` to
  a search budget, which B itself flags (Q8).
- **References cost a flat `⌈log₂ |L|⌉`** (20 bits each in §8). So discovery quality never shows in `N`, though B
  defines the refined `N_τ` and then sets it aside.
- **Holes as `fail τ "hole"`:** with `decide` evidence, example contracts over a hole are *disproven* (`fail` is a
  final outcome, `Decide.lean:261-264`), and a disproven obligation is refused under every policy (`Pipeline.lean:366`).
  A goal can therefore be committed only without evidence. It cannot be told from a real failure (B says so), and it
  can escape onto a non-goal branch.
- **Comparing components by `unroll`** (§4.3) with `obsEq` is the vacuous statement again, because `unroll s₀` is a
  function. It needs the extensional form over input lists.
- **"Needs no effect polymorphism"** holds for new code only. Ingested code is `perform`-style, which B concedes by
  proposing E4.

### 5.4 Proposal C

- **`bind` is not a local transformation** (§7). Replacing `perform op` with a call removes `op` from arrow rows. But
  rows also appear in `TypeDecl` constructor fields and in the types of closures stored in data, so binding rewrites
  shared type declarations. A stateful implementation needs state threaded through every function on every path to a
  `perform`, a global state-passing transformation. Neither form expresses non-tail-resumptive uses (generators,
  backtracking). `bind_sound` is a real and valuable theorem, but its preconditions are wider than "well-typed `U`".
- **"Static binding produces effect-specialised copies at zero NSI"** (decision 4) moves the cost rather than removing
  it. The copies are derived, but each is checked and verified separately, so `VB` grows with every binding and
  storage grows too. Deferring effect variables is defensible only if that growth is measured.
- **`L_τ` is defined two ways** (§3.1 by interface fit; §9 "type, footprint and contract"). The second is not
  computable.
- **"Today they can pass"** (decision 1): wrong, see 4.1.
- **Footprint inference on Ghidra code** assumes constant offsets. C states this. Computed addresses fall back to the
  whole state, so "narrow the footprint" is partial by construction, and it should say so as a named refusal.

---

## 6. The real differences, and what each costs

| Question | A | B | C | Cost, and the resolution taken |
|---|---|---|---|---|
| How a component states what it needs | Parameters (capability records) | Pure step plus edge effects; holes | Free effect operations, bound by `bind` | Parameters compose by `app` and make contracts quantify over providers, but generic effectful combinators need row variables. Effects are what extraction produces and what authority analyses, but binding is a global transformation. **Resolution:** parameters are the canonical form of *authored and extracted* components. Effects are the form at the *host boundary* and in *ingested* code. Effect lifting (A) and `bind` (C) are one transformation read in two directions (section 7.3) |
| How state composes | Mealy `loop`, closures | Pure step, `unroll` | Lenses (`embed`), derived product machines | B's step is the shape; C's lens is the extraction tool for state that is too wide (Ghidra, Rust heap); A's closures only for immutable hiding (5.2) |
| The measure | `(N,E,K)`, `n` from discovery | `N` with proofs inside, flat references | `NSI`, evidence outside, interface-fit references | Merged in section 7.1 |
| When to add effect-row variables | Now | After measuring `@eff` duplication | Defer; derive copies | Kernel and one-way. Measure first (B), using the structural-identity index, which is cheap and comes first anyway. Then propose it with the figure |
| Holes and goals | Typed holes with contracts, no representation | `fail`-bodied `defn` convention | Residue = open operations + unmet claims | B's convention plus a marker link object (7.2) and a commit rule that refuses a marked hole reachable from a non-goal branch's roots |
| Contract attachment | Link objects | Dependencies suffice | Derived: props mentioning a root | Dependencies cannot tell an assumption from a guarantee, or which of two mentioned components a contract is *about*. **Link objects** (A) |
| Multi-host placement | Not semantics | Owner-level placement model (E3) | Product machine derivation; `Deploy` unchanged | Patterns (network and channel components, `Sim.Sched` as evidence) carry the distributed subject now. A placement model with derived per-host authority waits for a subject that runs on several hosts. It changes the authority model, so it is an owner decision then |
| Data visible to code | Silent | Silent | Derivation `value ↦ defn` | Adopt C's derivation. No kernel change |
| Fixed-width decision | Silent | Enumerate small widths (E2) | Guarded enumeration | Both: plain enumeration for `u8`, `i8`, `char` ranges under a cap, guarded enumeration when an `imp (holds g)` bounds a wider type |

---

## 7. Recommended architecture

### 7.1 The measure

The three measures agree in kind. Each counts the canonical bits of what the construction authors, makes derived
objects free, fixes the decoder, and charges library references by choice. They disagree on evidence, on names and on
the base of the reference charge. They are well defined *per construction*. The minimum over constructions is
conditional description length and is not computable; all three say so. So each is used as an upper bound, to
compare constructions with the same guarantees. Merged definition:

```
For a construction Δ (a transaction) of goal G against library L, decoder T fixed:

N(Δ)  = Σ over authored objects o put by Δ:  8·|encTok(o)|
      + Σ over derivation records:            bits of inputs not already counted
  encTok = the canonical encoding (Canon.encObject) with
    · each reference to an object of L replaced by a token of ⌈log₂ k⌉ bits, where k is the number of
      structural-identity classes of L whose generalised type unifies with the type the reference is used at
      (first-order unification by a type index fixed in T; computable);
    · each fresh identity introduced by Δ replaced by a 0-bit token (names are free; alpha-equivalent
      constructions cost the same). Names that are observable behaviour (exported symbols, CLI flags,
      printed strings) are literals and are charged as such;
    · an authored object whose structural identity equals one in L charged as a reference.
  N is split, as A does, into N_spec (goal propositions not entailed by a recorded obligation),
  N_glue and N_new.

E(Δ)  = bytes of non-derivable evidence (leanTerm text, bounded rows, assume reasons), reported, never in N.
Trust = the ledger: assumed obligations, foreign symbols, runtimeEnforced contracts (B).
K     = canonical size of any decoder addition (kernel, checker, rewrite rule, index builder, generator).
```

The reasons for each choice follow.

- **Evidence stays out of `N`.** That is A and C against B. Counting proofs would reward weaker contracts. Plans are
  compared only at equal guarantees and an equal trust ledger, so nothing is hidden by leaving `E` out.
- **The reference charge is type-only.** Selection by contract would need entailment. The type index is
  deterministic, fixed in `T`, and an upper bound on the conditional information given typing. Counting
  structural-identity classes instead of objects stops duplicated copies from making reuse look dearer.
- **Names are free** (C), with the observable-names exception that VISION's "positions are behaviour" rule
  implies.
- **`K` is charged as VISION requires.** When architectures are compared, `N + K` is summed over the whole set of
  validation subjects, so a decoder addition is paid once for the set. That is VISION's rule applied to the set as
  one seed. For a single construction, `K` is reported beside `N`.

### 7.2 Minimum mechanisms

These are fundamental: each either changes what the store or the commit accepts, or carries a guarantee no library
definition can.

| # | Mechanism | Status | Lives in |
|---|---|---|---|
| M1 | The kernel term formers as the composition algebra (`app`, `ref`+targs, `fn`, `con`/`case`, `letE`, `perform` at the boundary only) | Exists | Kernel |
| M2 | Checked transactions with generated obligations, with the extensional `equivStmt` (4.1) and typed propositions (4.2) | Fix | Core (`Noema/Txn`, `Noema/Core/Check.lean`), acceptance-changing |
| M3 | A Lean-term verifier for `PropExpr.denote` obligations in the commit path, after M2 | New | Shell (`NoemaShell/ProofCheck.lean`), trusted base: the already-trusted Lean checker |
| M4 | Verified rewrite additions: δ (program-relative), let-substitution of value forms, constructor β, join certificates | New | Core (`Noema/Rewrite`, `Noema/Optimize/Cert.lean`), each rule with its soundness theorem |
| M5 | Derivation records (`d.Derivation`) with a regenerate-and-compare check; contract links (`c.About`, assume/guarantee); hole markers (`goal.Hole`); equivalence classes (`eq.Class`) | New value types | Core library types; objects in the store |
| M6 | Derived, untrusted indexes: structural identity, type key, footprint, behaviour fingerprint (terminating outcomes only), law key, equivalence classes, provenance | New | Core (pure modules beside `Noema/Query`); outputs as derived `ix.` objects, free under 7.1 |
| M7 | Effect-row variables in `Ty.arrow` and `DefDecl`, with row parametricity | Owner decision, after measurement | Kernel |

Not mechanisms, and kept out: kernel handlers, `refines`, existential types, a hole constructor, a module or unit
construct, and any organisational unit.

### 7.3 Transformations (core library, each with a theorem proved once or a per-use certificate)

- **Lift / bind.** `perform op a ↦ app (cap.op) a` with the capability record abstracted. Read one way it is A's
  effect lifting; applied to an implementation it is C's `bind`. `bind_sound` is stated against `Sim.Drive.drive`, as
  C proposes, with its real precondition: the operation's row occurrences in type declarations are rewritten too, and
  stateful implementations are threaded explicitly.
- **Abstract / lambda-lift** with closure conversion; only closed value forms are hoisted, otherwise thunks (5.1 item 3).
- **Anti-unify / generalise** (B §7.1), with witnesses in the extensional form proved by join certificates (M4).
- **Specialise** (partial evaluation by the registry, `search_obsEq`, never adding authority).
- **Embed / narrow footprint** with lens laws (C), refusing by name where the footprint is not static.
- **Separate policy** and `value ↦ defn` (C).
- **Translate** (existing dialect rules, `l2.up`), the only route from layer 2.

### 7.4 Patterns, built from the mechanisms (ordinary store definitions)

`seq`, `par`, `both`, `alt`, `map`/`fold` (data-parallel), `adapt`, `extend`/`override`, the immutable abstraction by
closure record, the coalgebraic object `{ get, put : A → Self }`, the Mealy step and `loop`, serial and parallel step
composition, feedback with a unit delay, endpoint, actor/mailbox, channel and network models (reliable, lossy,
partitioned), nondeterminism as an oracle capability, interaction trees per signature, undo history over a step,
and open relations with an associative and commutative combinator. Framework, kit and chassis are higher-order
definitions or records of components. Each pattern is generic in type parameters now and in rows after M7. Each
carries its laws as contracts proved once (M3). Each is found by discovery and charged one reference.

### 7.5 The construction loop

This is B's loop, with A's assume–guarantee obligations and C's extraction feeding the library:

1. **State the goal.** Typed holes (`fail` bodies with `goal.Hole` markers), contracts attached by `c.About` links,
   examples, a reference behaviour, an authority bound and resource bounds. `N_spec` is paid here.
2. **Discover**, cheapest key first:
   1. structural identity, then type;
   2. footprint and required operations;
   3. examples, by `decide` on closed instances;
   4. laws;
   5. the fingerprint and `eq.Class`;
   6. small compositions of adapters.

   Every candidate is confirmed by obligations, never by the index.
3. **Plan** a composition term with holes. Carry specifications back to each hole: examples forward by running, laws
   through combinator laws, and A's residual assumption.
4. **Recurse** on each hole. Synthesise only where nothing matches, and check the result against the residual contract
   already stated. An executable residual specification *is* the implementation.
5. **Commit one transaction.** The pipeline checks types, propositions, authority and every obligation: one implication
   per link, invariants for feedback, adapter refinement, cost composition, and the extensional equivalence for any
   substitution.

Extraction runs the same loop backwards. It lowers `N` for future goals by restructuring ingested code into new
objects beside the originals. The ingested translation stays the definition of record for reproducing the source.

### 7.6 Where every capability lives

| Capability | Kernel | Core (Lean, `Noema.*`) | Core library (store, general) | Plugins | Store (per codebase or product) |
|---|---|---|---|---|---|
| Term formers, typing, machine, safety | ✓ (M7 adds rows) | | | | |
| Equivalence statement, typed props, gates | | ✓ M2 | | | |
| Lean evidence for obligations | | (statement rendering) | | | shell checker (trusted base) |
| Rewrite rules and certificates | | ✓ M4 | | | |
| Transformation theorems (`bind_sound`, `embed_frame`, lambda-lift) | | ✓ | | | |
| Transformations as runnable derivations | | | ✓ (authored in Noema once `quoteObj` is wider) | | |
| Index builders and probe rules | | ✓ (fixed in `T`) | | | derived `ix.` objects |
| Value types: `d.Derivation`, `c.About`, `goal.Hole`, `eq.Class` | | type declarations | | | instances |
| Generic patterns (7.4) and their laws | | | ✓ | | |
| Host adapters with agreement evidence | | | ✓ generic models | per-target runtimes | |
| Dialect-specific extraction (Rust heap narrowing, `js.host` splitting, Ghidra footprints, `dyn` sums as derivations) | | | | ✓ | |
| Components, contracts, goals, plans, derivation records | | | | | ✓ |

---

## 8. Tasks, in dependency order

Soundness first. Each task names what it depends on. No durations are given.

1. **Extensional `equivStmt`** for function-valued definitions, up to a first-order result; `none` for higher-order
   results (4.1). Depends on nothing. Owner decision 1.
2. **Typed propositions at commit:**
   - each `holds` body typed `bool` with `E = []`;
   - each `all` over a well-formed type that names a *type*;
   - both sides of each `obsEq` of one type;
   - refusal of `tvar` in a proposition;
   - plus a non-vacuity report for `imp` contracts: one input satisfying the antecedent, found by `decide` or `bounded`,
     or the contract is flagged.

   Depends on nothing. Owner decision 2.
3. **Lean-term verification of `PropExpr.denote` obligations in the commit path:**
   - a statement renderer;
   - the sandboxed checker, as for primitive agreement;
   - verdict caching by statement.

   Depends on 1 and 2. Owner decision 3.
4. **Rewrite additions (M4):** δ, let-substitution, constructor β, join certificates, each with its soundness
   theorem. Depends on nothing; extraction witnesses need 1 as well.
5. **Value types and records (M5):**
   - `d.Derivation` with regenerate-and-compare;
   - `c.About` contract links;
   - `goal.Hole` markers and the refusal of marked holes outside goal branches;
   - `eq.Class`.

   Depends on nothing.
6. **Structural identity and type key indexes (M6, first part).** Depends on nothing. Acceptance:
   - the duplicate count on the Quarry and nyn stores;
   - the count of `@eff` copies that M7 would remove.
7. **The measure calculator:** `N` (split), `E`, `K` and the trust ledger, from a transaction. Depends on 5 and 6.
8. **Fixed-width and guarded enumeration in `Decide`**, with `enumTy_sound` and `enumTy_complete` extended. Independent.
9. **Footprint, behaviour fingerprint (terminating outcomes only), law key and `eq.Class` population.** Depends on 5,
   6 and layer-3 coverage. Closes WG-6608, with the fee class as the first fixture and its first measured `N`.
10. **Transformations (7.3) with their theorems:**
    - lift/bind and `bind_sound`;
    - lambda-lift;
    - anti-unification with witnesses;
    - embed with lens laws;
    - `value ↦ defn`;
    - wider `quoteObj`.

    Depends on 1, 4 and 5.
11. **Core library patterns (7.4)** over pure arrows, with their laws as contracts. Depends on 2 and 3, for laws that
    can be `proven`.
12. **Contextual refinement theory:** a step-indexed logical relation over the existing machine, for well-typed
    environments. It makes the fixed `equivStmt` and the link rule sufficient for whole programs. Depends on 1; runs
    beside 5 to 11.
13. **Effect-row variables (M7)**, with row parametricity, proposed with the figure from 6. Depends on 6 and owner
    decision 5. After it, the effectful versions of the patterns in 11.
14. **Validation subjects**, each reporting measured `(N, E, K, trust)`:
    - Quarry fee and ledger, after 9, 10 and WG-6598/6604/6605;
    - the Eidovra slice, after 11 and WG-6584;
    - the nyn outline pass, after NMIR and kernel HIR reach layer 3;
    - concurrent booking, after 10 and a database model.
15. **Placement model** with derived per-host authority, only when a subject needs more than one host. Owner
    decision 17.

---

## 9. Owner decisions

These are merged from A's 8 decisions and 6 open questions, B's 8 questions and C's 7 decisions and 4 open questions,
de-duplicated, plus decisions raised by the verification. Marks: **one-way** (hard to reverse once data or ids
exist), **kernel** (changes `Noema/Core` or `Noema/Graph/Object.lean`), **trusted base** (authority, gate, runtime or
proof-checker trust), **acceptance** (changes what a commit accepts).

1. **Replace the function equivalence statement** with the extensional form up to a first-order result; no statement
   (so no acceptance by proof) for higher-order results (A 3, C 1). **Recommendation: adopt, first.** The current
   statement is true of every pair of function bodies (4.1). It is harmless only while no verifier accepts Lean
   proofs for it. **Acceptance.**
2. **Type-check propositions at commit, refuse `tvar` and non-type names in them, and report vacuous implications**
   (A 2; WG-6611 item 11). **Recommendation: adopt, with refusal for ill-typed propositions and a report, not a
   refusal, for vacuity** until the report's false-positive rate is known. Vacuous contracts are decided `proven`
   today (4.2). **Acceptance.**
3. **Accept Lean-term evidence for transaction obligations** (implied by A, B and C; stated by none).
   **Recommendation: adopt, strictly after 1 and 2.** Without it no assume–guarantee contract or law can be `proven`;
   before 1 it would open the hole of 4.1. **Trusted base** (it reuses the Lean checker already trusted for primitive
   agreement).
4. **Which environments equivalence claims quantify over** (C's open question). **Recommendation:** leave
   `PropExpr.denote` unchanged; state the contextual theorem (task 12) for well-typed environments and document that
   the gate's guarantee is relative to them. Changing `denote` itself would be **kernel, one-way** for every stored
   claim and is not recommended.
5. **Effect-row variables in `Ty.arrow` and `DefDecl`** (A 1, B Q5, C 4). **Recommendation: adopt, but propose it with
   the measured figure from task 6**, the `@eff` copies and wrappers it removes. Keep the weakening theorem's statement,
   extended by substitution. **Kernel, one-way** (encoding and every content id of an arrow type).
6. **No effect handlers in the kernel** (A 4, B Q4, C §13). **Recommendation: confirm.** Use capability passing and
   static binding, Mealy steps for suspension across the host boundary, and interaction trees inside a component.
   Revisit only with a count of residual adapter holes between `perform` protocols (B's measurement). **Kernel** if
   ever reversed.
7. **The canonical required interface:** parameters for authored and extracted components, with effects only at the
   host boundary and in ingested code. Authored namespaces may not reference `host.*` outside marked adapters (A 5, C
   §6.2). **Recommendation: adopt as a commit policy on authored namespaces;** ingested code is exempt so ingestion
   stays faithful. **Trusted base** (authority policy).
8. **Contract attachment by link objects, not a `PropDecl` field** (A 6). **Recommendation: link objects.** A field
   changes `Canon` and `Object.lean` for no gain in `N`; a field would be **kernel, one-way**.
9. **Adopt the merged measure of section 7.1** as the figure every construction and every architecture change reports
   (A 7, B Q3, B Q8, C's selection-cost question). **Recommendation: adopt.** With evidence outside `N`, B's search-budget
   question is moot.
10. **Holes as a convention with a marker, not an `Expr` constructor** (B Q1). **Recommendation: convention plus
    `goal.Hole` and the commit rule of task 5.** An `Expr.hole` would be **kernel, one-way**.
11. **Rewrite registry additions** (δ, let-substitution, constructor β, join certificates; C §12). **Recommendation:
    adopt.** Each rule is proved in Lean, so the trusted base does not grow. **Acceptance** (more equivalences become
    provable, soundly).
12. **Derivation records and equivalence classes as declared value types** (C 7). **Recommendation: adopt.** They make
    "derived is free" checkable and close WG-6608.
13. **Data visible to code** (C 3). **Recommendation: the derivation `value ↦ defn`.** Exposing values in `toProgram`
    is **kernel** and not needed.
14. **`refines` in `PropExpr`** (A §14, B §4.2, C 6). **Recommendation: no.** Predicates plus extensional equivalence
    cover every subject. **Kernel, one-way** if adopted.
15. **Existential types** (C 5). **Recommendation: defer**, as `docs/design/kernel-proposal-existential-cells.md`
    already does. Immutable abstraction uses closures, and state uses explicit steps or coalgebraic records. **Kernel,
    one-way.**
16. **Fixed-width and guarded enumeration in the verified decision procedure** (B E2, C §12). **Recommendation:
    adopt.** The procedure stays verified and the trusted base does not change.
17. **Multi-host placement with derived per-host authority** (B Q6/E3). **Recommendation: defer until a subject runs
    on more than one host.** Model distribution with library network components and `Sim.Sched` evidence meanwhile.
    **Trusted base** (authority model) when adopted.
18. **Which definition is of record after extraction** (B Q7). **Recommendation:** the ingested translation stays the
    definition of record for reproducing the codebase, and the extracted form is of record for new constructions, with
    the extensional certificate between them. Printing an extraction back into the original language is a separate,
    later decision. **One-way** for the layer-3-to-layer-1 path.
19. **At what status an extracted component may be reused** (A open question 2). **Recommendation:** at
    `boundedVerified` for test-class guarantees, marked in every composite that inherits it, never counted as
    `proven`.
20. **Probe sets for fingerprints** (B Q2). **Recommendation:** one rule per type, fixed in the decoder, following
    BRIEF's sampling rule, with the rule's content id recorded in every fingerprint; only terminating outcomes are
    compared (5.1 item 4).
21. **Interface normal form for discovery** (A open question 3). **Recommendation:** field names are part of the
    interface, parameter order is normalised, and isomorphic records are linked by adapters that discovery finds, not
    identified.
22. **The contextual refinement theory as a proof development** (A §12.3). **Recommendation: adopt.** It adds theorems,
    not trust.
23. **Identity of extracted components** (A open question 6). **Recommendation:** an id derived from the root
    construct's `<dialect>:<key>` and the extraction rule, recorded in its derivation record, so that re-extraction
    after a source change updates the same component. **One-way** (ids).
24. **Nondeterminism in specifications** (A open question 5). **Recommendation:** model it as an oracle capability
    that contracts quantify over, with `Sim.Sched` seeds as bounded evidence and Lean proofs for network patterns.
25. **Granularity of Rust extraction** (C open question). **Recommendation:** slice at block level (`::bb<n>`), since
    the closure already includes the blocks, and reassemble only for printing.

---

## 10. Relation to WG-6611's seed-chassis decisions

WG-6611 designed a chassis for Eidovra-like applications. This round's brief rules out assuming such a unit. Read
against the architecture above, its 29 decisions fall into three groups.

**Superseded** (the architecture answers the question differently):

- **1, the name "kit".** No unit kind is introduced, so no prefix is needed. "Seed" keeps VISION's meaning, which is
  now also the measure. "Kit" survives only as the informal name of a record of components.
- **2, adopt the hybrid.** The hybrid's parts become library patterns: B's host signatures are capability records
  provided by the owner, A's dispatcher is a Mealy step, and C's open relations are folds with a combinator law. They
  are no longer a privileged chassis.
- **3, `Noema.Seed.*` in the core.** No chassis namespace. Generic checkers and patterns are core-library definitions in
  the store, and only general theorems and transformations are Lean core.
- **13, an `app` object kind.** Rejected for the same reason as any unit kind (`K > 0` for `ΔN = 0`).
- **22, auto-wiring.** Replaced by discovery. A binding whose type and contract leave one candidate costs 0 selection
  bits, and it is still confirmed by its obligations.
- **25, library location and admission.** The library is the store. Admission status follows decision 19 here.
- **26, Eidovra adopts the chassis.** Eidovra is authored natively (WG-6584) and is a validation subject. Its reuse
  comes from discovery and patterns.
- **28, what counts as proven reusable.** Reuse is measured by `N` and confirmed by obligations. "A second application
  at the same content id" remains a good acceptance case but is not the definition.

**Kept** (they hold under this architecture, some generalised):

- **4, manifests as `defn` constants.** Generalised to decision 13 here: data reaches code as derived definitions.
- **5, per-combination checks as a `contract` prop.** This is how every composition obligation rides the pipeline.
  Note that `decide` on such props needs decision 2, because of vacuous implications.
- **14, no type-quantified propositions.** Kept, and its `tvar` refusal moves into decision 2 as a general rule.
- **15, the parametricity commitment.** Kept. Row parametricity for decision 5 extends it to effect rows.
- **16 and 17, host kinds and structured gate fields.** Trusted-base questions, unaffected.
- **18, exact content-id pins with an interface id.** Kept. Because content ids hash names (4.3), the interface id
  should be the structural-identity and type key, not a content id.
- **20, when content ids are computed.** Unaffected.
- **24, no run-time extensibility.** Consistent with decisions 6 and 15.
- **27, totality from resource bounds.** Kept unchanged. It is the same `ResourceDecl` mechanism this architecture uses
  for real time.

**Moot at the architecture level** (application choices for Eidovra, decided when its slice is built, as pattern
parameters):

- **6**, single owner and host signatures;
- **7**, granularity, now decided by the measure: generalise when the saving exceeds the generalisation's cost;
- **8**, event semantics;
- **9**, open relations, which survive as a pattern;
- **10**, lifetime classes;
- **11**, undo strategy, now the history transformation over a step;
- **12 and 21**, store generalisation and documents as stores, still "not now";
- **19**, persisted encoding;
- **23**, asynchronous flows, now Mealy protocols and the actor pattern;
- **29**, the second application, a validation subject if wanted.
