# Seed chassis, proposal B: seeds as parameterised modules with signatures and laws

Task: WG-6611 (proposal round for the seed chassis). One of three independent proposals; a synthesis note compares
them. This note proposes; nothing in it is decided until the owner rules on the decisions listed at the end.

## 0. Position in one paragraph

A seed is a **function from the capabilities it requires to the capabilities it provides**, in the style of an ML
functor. A capability is a **structure** of a **signature**: a set of abstract types, typed operations over them, and
laws (algebraic propositions such as `undo (apply c s) = s` or `decode (encode x) = some x`). A seed states what it
relies on (the laws of the structures it is given) and what it guarantees (the laws of the structures it returns).
An application is an **assembly**: a list of seed instances, their parameters, and the few bindings Noema cannot infer.
Noema generates everything else (the application state, the command sum, dispatch, the command gate policy, the
authority manifest, the persisted layout, the view function) from that list. Two mechanisms make a combination
trustworthy. **Parametricity**: a seed is polymorphic in every type it does not own, including the effect type, so
the kernel's type checker alone stops it from touching another seed's state or making an effect it was not handed.
**Rely/guarantee over laws**: every law a seed relies on must be guaranteed by the structure bound to it, so a
combination's claims hold by matching statements, not by re-proving them. What is left to re-check per combination is
small, decidable and listed in section 14.

## 1. What this builds on

From `docs/VISION.md`:

- **Authoring new systems natively (WG-6584).** Seeds, signatures and assemblies are Noema definitions and value objects,
  committed through transactions and checked by the kernel on commit. Any printed syntax in this note is a view of
  those objects, not a proposed surface language.
- **Three layers.** Seeds live at layer 3 (shared semantics). Nothing here touches layers 1 and 2. Emitted Rust and
  WGSL for an assembly are build outputs, derived and not stored.
- **Rules that follow.** "Refuse rather than approximate": a combination that fails a check is a named refusal, never
  an automatic patch. "The core stays general": the chassis signatures and the checker are general (no Eidovra name
  appears in them); seeds are objects in a store, never Lean code in `Noema/`.
- **Name collision.** VISION already uses "seed" for the smallest description from which a store is regenerated
  (WG-6479), and Eidovra uses `Seed` for random seeds (`spec/architecture/seeds.md`). This note keeps "seed" as the task
  does; the name is owner decision D1.

From `docs/agents/BRIEF.md`, the three language laws, which every seed and every generated wiring obeys:

- **Default-deny authority.** No seed holds authority. It holds abstract capabilities (section 7). Host authority belongs
  to the assembly and is granted only at start (`docs/SECURITY.md`, "Startup (WG-6427)").
- **Determinism.** Dispatch, reactions, subscribers and finalisation run in a fixed order (instance name order), over
  ordered collections only.
- **Hardware congruency.** Seeds contain no threads, locks or shared mutable state; they cannot introduce any, since a
  seed's definitions are pure (section 12).

From the kernel and store (cited by name and path):

| Noema definition | Path | Role in this proposal |
|---|---|---|
| `Ty` (`tvar`, `arrow dom eff cod`, `adt`), `Expr`, `DefDecl` (`params : Nat`), `TypeDecl`, `CtorDecl`, `EffDecl`, `Program` | `Noema/Core/Syntax.lean` | Signatures become dictionary ADTs; seeds become prenex-polymorphic definitions |
| `HasType` (rule `app` requires latent effects `L ⊆ E`) | `Noema/Core/Typing.lean` | Enforces both parametric confinement and empty effect rows |
| `SemObject` (`type`, `defn`, `machine`, `prop`, `evidence`, `resource`, `value`, `cmdschema`) | `Noema/Graph/Object.lean` | Every seed artefact is one of these; no new object kind is required |
| `MachineDecl`, `TransitionDecl` (guard, update, invariants) | `Noema/Graph/Object.lean`, semantics in `Noema/Semantics/Machine.lean` | Shape of a seed's command handler and slot invariants |
| `PropExpr` (`holds`, `all`, `obsEq`, `imp`, `and`), `PropDecl`, `PropRole.contract` | `Noema/Graph/Object.lean`, meaning in `Noema/Proof/Prop.lean` (`PropExpr.denote`) | Laws and rely/guarantee claims |
| `Evidence` (`decide`, `bounded`, `leanTerm`, `assume`, `rewrite`), `EvidenceDecl`, `VStatus` | `Noema/Graph/Object.lean` | Evidence attached to every claim; the weakest status bounds the combination |
| `ResourceDecl`, `ResourceBound.steps` | `Noema/Graph/Object.lean` | Bounded job steps and handler budgets |
| `ValueDecl`, `DataVal`, `DataVal.decode_encode` | `Noema/Graph/DataVal.lean` | Manifests and parameters are value objects; the generic codec round trip is already a theorem |
| `CmdSchemaDecl`, `Noema.Gate.Policy`, `filter`, `default_deny`, `filter_mono` | `Noema/Graph/Object.lean`, `Noema/Gate/Filter.lean` | Generated per assembly: the command vocabulary and the application permission gate |
| `Capability`, `Capability.delegate`, `delegate_le`, `authorize`, `authorize_sound`, `Kind` | `Noema/Authority/Policy.lean`, `Noema/Authority/Host.lean` | Host authority of the assembly's effect families |
| `AuthorityManifest` (required, requested, permitted, granted, enforced) | `Noema/Authority/Manifest.lean` | Generated per assembly from the effect families its seeds request |
| `Txn` (`authorizedChanges`, `protectedContracts`, `requiredProps`), `CommitPolicy`, `Role`, `TxnObligation`, `ObKind.reverify`, `Verifier` | `Noema/Txn/Types.lean` | Seed publication and assembly changes are ordinary transactions; laws are protected contracts |
| `Revision`, `RevInfo.summary`, `Revision.cids` | `Noema/Rev/Store.lean` | Model for the application's own revision store; the "built before" record |
| `Merge.mergeOne` and the conflict classes | `Noema/Merge/ThreeWay.lean` | Model for per-slot three-way merge |
| `EffEnv`, observational equivalence, closures observed as an opaque marker | `Noema/Semantics/Equiv.lean` | Why laws over dictionaries of functions are stated pointwise |
| `Noema.Layer2.Dialect`, `Dialect.check`, audit rule `dialect` | `Noema/Layer2/Contract.lean`, `docs/plugins.md` | Precedent: a general contract held as a library type and checked by the audit, with no kernel change |
| Polymorphic cells proposal (existential types, option 3) | `docs/design/kernel-proposal-existential-cells.md`, WG-6441 | Shown in section 16 not to be needed by this chassis |

From the Eidovra specification (`spec/` of the Eidovra repository): `README.md`, `architecture/contracts.md` (sections 2 to
5, 9, 14 to 16), `architecture/state-model.md`, `architecture/transition.md`, `architecture/commands.md`,
`architecture/effects-jobs.md`, `architecture/queries.md`, `decisions/ADR-0015.md`, and for the slice
`raster/palette.md`, `editor/pixel-editor/structure/sprite.md`, `persistence/history-undo.md`, `persistence/migration.md`,
`frontend/application-shell/view-models.md`, `frontend/application-shell/panel-registry.md`.

## 2. The model

### 2.1 Four kinds of thing

| Thing | What it is | Held in Noema as |
|---|---|---|
| **Signature** `S@v` | Type slots `α₁..αₖ`, operations `oᵢ : τᵢ` over the slots, laws `Lⱼ` over the operations | A dictionary type (`TypeDecl` of arity `k`, one constructor whose fields are the `τᵢ`), one projection `DefDecl` per operation, one law schema per law (section 4.2) |
| **Structure** of `S` | A choice of closed types for the slots and of definitions for the operations | A value of the dictionary type built by a definition, plus the instantiated laws with evidence |
| **Seed** `F@v` | A function `requires × params → provides` | One `DefDecl` (the functor body, polymorphic in every type it does not own), its owned types, its claims and evidence, and a manifest value object |
| **Assembly** `A` | Instances of seeds, their parameters and bindings, the host mapping, spec links | A manifest value object; everything else is generated and checked |

A **primitive** seed requires nothing (an ordered map, an id allocator, a palette value type). A **capability** seed
requires and provides (sprite store, undo history, settings). An **assembly seed** is a seed whose provides is a whole
application shell and whose requires are lists of panels, menus and components (desktop application shell). The kinds
differ only in what they require; the chassis treats them alike.

### 2.2 The central signature: `Component`

Every seed that holds state or answers commands provides one `Component` structure. Written as a printed view:

```
signature Component@1 [σ, C, Q, R, Ev, Err, ε]
  -- σ: the seed's state; C/Q/R: commands, queries, results; Ev: events it publishes;
  -- Err: its error type; ε: the effect type (always a parameter, never owned; section 7)
  op init    : Params -> σ
  op step    : σ -> Ctx -> C -[]-> Outcome[σ, ε, Ev, Err]      -- Outcome = Ok(σ, array ε, array Ev) | Fail(Err)
  op query   : σ -> Q -[]-> Result[R, Err]
  op classOf : C -[]-> UndoClass                               -- Edit | Registry | Baseline | NoEntry (Eidovra history-undo §2)
  op code    : Err -[]-> ErrorCode
  law step_total     : step never reaches `fail` (static: no `Expr.fail` reachable from step's body)
  law fail_keeps     : by type: Fail carries no state, so an error cannot change state (contracts §4 "On Err the state is unchanged")
  law query_pure     : by type: query's effect row is [] and it returns no σ (queries.md INV-ARCH-008)
  law code_namespaced: ∀ e. prefix(code e) = <instance namespace>        -- decidable for finite Err
  law noentry_frame  : ∀ s x c s' fx ev. step s x c = Ok(s', fx, ev) ∧ classOf c = NoEntry → undoPart s' = undoPart s
```

`Ctx` is the chassis's command context (actor, command id, replica, issued_at), Eidovra's `CommandContext`
(transition.md §2.2). A handler may record it as metadata but must not branch on it; that is a law of the chassis
checked like `step_total` (no `case` on the fields of `Ctx` in the handler, a static query), not a promise.

Every arrow in a seed's operations has the empty effect row `[]`. Effects are values of the abstract type `ε`
(section 7). `HasType` rule `app` (`L ⊆ E`) then guarantees that no seed definition performs a host operation; the
check is the kernel's own typing.

### 2.3 Composition is application

A seed `F` with requires `r₁ : S₁ … rₙ : Sₙ` is applied to structures `s₁ … sₙ`. Applying it is a checked step:

1. each `sᵢ`'s types unify with `Sᵢ`'s slots as `F` constrains them (a sharing constraint, for example "the host
   state of `palette-commands` is the state of the `sprite` instance");
2. each law `F` relies on is guaranteed by the structure bound to it (statement equality after instantiation);
3. the result is a new structure, whose guarantees carry evidence status `min(F's own evidence, the evidence of every
   relied law)` in the order `proven > boundedVerified > runtimeEnforced > assumed > unresolved` (the same capping
   rule as the transaction pipeline's `Verifier` and clamp in `Noema/Txn/Types.lean`).

Application happens at **build time**. The emitted program contains no dictionaries: the generator specialises every
functor application (inlines the dictionary projections) and records an `Evidence.rewrite` certificate that the
specialised definition is observationally equal to the functor application (section 13.3). There is no run-time cost
and no run-time composition.

## 3. The seed manifest

A manifest is a value object (`SemObject.value`, type `seed.Manifest@1`, a library type like `l2.Link` in
`Noema/Layer2/Contract.lean`). It is checked by a pure library checker, `Noema.Seed.Manifest.check`, run by the audit
(a rule `seed`, as `dialect` is today) and by the combination checker.

| Field | Contents | Checked |
|---|---|---|
| `id`, `version` | Stable name (`ase.sprite`), semantic version, content id of the seed's object set | Name syntax like `Layer2.keyProblem`; content id recomputed |
| `provides` | For each provided structure: signature `S@v`, the type assignment, the definition that builds it | Kernel typing of the builder against the dictionary type |
| `requires` | For each requirement: local name, signature `S@v`, multiplicity (`one`, `optional`, `list`), sharing constraints | Signatures exist; constraints well-formed |
| `params` | Name, `Ty` (first-order, so a `DataVal`), default, constraint (the `Noema.Gate.Cons` vocabulary: `intRange`, `strIn`, `strMaxLen`, or a closed boolean `PropExpr.holds` predicate), `settable` (runtime setting or fixed at assembly) | Default satisfies constraint (`Evidence.decide`) |
| `slots` | Owned state: name, type, layer (`project`, `session`, `ui`, `derived`), persisted (codec structure, schema version), undo (`included` or `excluded`), foreign keys it holds (`References[T]`) | Persisted slots have a codec; foreign keys are declared |
| `commands`, `queries`, `events`, `errors` | Namespace(s) claimed, the ADTs, the right each command needs | Names `<ns>.<verb>`; namespaces unique per assembly |
| `effects` | Effect families required (`StoreCap`, `JobCap`, `TimerCap`, `ClipboardCap`, `PickFileCap`, `WriteFilesCap`, `NotifyCap`, `EmitCap`, `LogCap`), each with the host kinds the family may map to (`host.file.read` under a parameter root, and so on) | Families exist; host kinds are `Noema.Authority.Kind`s |
| `claims` | Each claim: `PropId`, kind (`law` of a provided signature, `invariant` of a slot, `resource` bound, `contract` of the seed), relies (laws of requirements it assumes), statement or law schema | Statement typechecks; relies name laws of `requires` |
| `evidence` | Per claim: `Evidence`, claimed `VStatus`, checker identity for `leanTerm` | Recomputed by the `Verifier`; over-claims refused |
| `links` | Spec ids implemented (`REQ-RAS-020`), provenance (product and revision it was harvested from), reuse record (assemblies that instantiate it, with their verification summaries) | Spec ids exist in the linked spec registry when one is configured |
| `ui` | Panels, menu contributions, shortcuts (section 11) | Accessibility rules of WG-6583; ids unique |

The manifest is redundant with the definitions on purpose for the fields an agent reads (namespaces, families,
claims); the checker refuses a manifest that disagrees with the objects it describes, so the manifest can be trusted
as an index.

## 4. Signatures and laws in today's kernel

### 4.1 Encoding

- **Dictionary.** `S@v` with slots `α₁..αₖ` and operations `τ₁..τₙ` is `TypeDecl { arity := k, ctors := [⟨"mk", [τ₁..τₙ]⟩] }`
  with `Ty.tvar i` for slot `i`. A field of arrow type is an ordinary `Ty.arrow`.
- **Operations.** One `DefDecl { params := k, ty := .arrow (.adt S [tvar 0..k-1]) [] τᵢ, body := case … }` per operation.
- **Seed body.** `DefDecl { params := m, ty := Dict_S₁[..] → … → Dict_Sₙ[..] → Params → Dict_P[..], body }`, where `m`
  counts the types the seed does not own (the effect type, its hosts' state types, the application's command type
  for panels). Prenex polymorphism (`DefDecl.params : Nat`) is exactly what a first-order functor needs.
- **No higher kinds.** `Ty` has no type constructors as parameters, so a signature cannot abstract over a container
  kind (`F[_]`). Chassis signatures avoid them; section 15 lists this as a strain.

### 4.2 Laws as schemas, and how they are instantiated

`PropExpr.all ty body` quantifies over values of a closed type (`ValTy`, `Noema/Proof/Prop.lean`); there is no
quantifier over types. A law of a signature mentions its slots, so it cannot be one `PropDecl` today. It is a
**law schema**: a `PropExpr` with type holes and a dictionary hole, held in the signature's manifest. Two routes:

- **Without a kernel change (recommended first).** For each structure in an assembly, the combination checker
  instantiates the schema into a closed `PropDecl` (`role := .contract`). Its evidence is a new obligation kind
  `lawInstance` in `Noema/Evidence/Obligation.lean`: the Lean statement is the generic theorem (proved once, over all
  types, by the seed's author) applied to the instance's types and definitions. The pinned Lean checker then accepts
  the instance by application, without a new proof. This is library work in the core plus one obligation kind.
- **With a kernel change (owner proposal K1).** A type-quantified proposition (`PropExpr.allTy`) so a law is one
  object for all instantiations, and a seed's rely-implies-guarantee claim is one proposition proved once.

### 4.3 Laws over functions are pointwise

Observation in `Noema/Semantics/Equiv.lean` sees a closure only as an opaque marker. A law such as "this dictionary's
`undo` inverts its `apply`" is therefore stated by applying both sides to bound values
(`all σ (all C (obsEq (undo (apply s c)) s))`), never as equality of function values. Every chassis law is written
this way.

## 5. State ownership and composition

### 5.1 Slots

Every piece of state is owned by exactly one seed instance, as a **slot** declared in its manifest. The application
state is the product of all slots, grouped by layer:

```
AppState = { project : { <slot> : <type> | layer = project }    -- generated record per layer
           , session : { ... } , ui : { ... } , derived : { ... } }
```

This keeps Eidovra's four-field `AppState` (contracts §3, state-model §1: "the four fields are the only fields") and
generates what goes inside each field from the assembly. The layer decides persistence and undo exactly as Eidovra's
table does: `project` persisted and undoable, `session` and `ui` not undoable and persisted only as preferences,
`derived` never.

### 5.2 Lifting and the frame theorem

The generator lifts each seed's `step` to the application: `lift_s c app = app with slot_s := step_s app.slot_s ctx c`.
Two consequences are **proved once**, about the generator, not per assembly (library theorems in `Noema.Seed.Gen`):

- **Lens laws** for every generated slot projection (get-put, put-get, put-put); they follow from projections of a
  record.
- **Frame.** A command of instance `a` leaves every slot of every other instance unchanged; commands of two instances
  touch disjoint slots and so commute in their state effect (effects lists concatenate in dispatch order).

Per assembly, the checker only confirms that the generated definitions are the generator's output (regenerate and
compare content ids). That is what "holds by construction" means here.

### 5.3 Reading and writing another seed's state

A seed never sees another seed's state type. It is polymorphic in it (section 2.1), so the kernel's typing forbids
constructing, matching or projecting it. Interaction goes through structures:

- **Read** another seed's state: require its `Query` or a narrower read signature (`PaletteRead[σ]`).
- **Write** another seed's state: require a **host signature** the owner provides, whose operations are the owner's
  pure state functions. This is Eidovra's "owner functions" rule (transition.md §2.2: a handler may call an owner's
  pure state function; it never dispatches another namespace's top-level handler), made a typed requirement.
  Example: palette commands change the sprite's palette and remap its cels; the sprite seed provides
  `PaletteHost[σ]` (section 17), and the palette-commands seed is applied to it.
- A seed applied to a host **owns no slot**. Its commands are lifted onto the host's slot. Ownership of the bytes stays
  with the host; the right to change them in the host's lawful ways is passed in.

### 5.4 References across seeds

A slot that holds keys of another seed's entities (selections holding document ids, bindings holding branch ids)
declares `References[T]`. The owner of `T` publishes a deletion event (`Deleted[T]`). The combination checker requires,
for every declared `References[T]`, a reaction to `Deleted[T]` with the guarantee "after the reaction no key of this
slot names the deleted entity". Eidovra's rule S10 (closing a document removes its bindings, selections, animation
entries and tiled-mode entries in the same transition) then holds for any assembly as the conjunction of local
guarantees, and a seed that holds document ids without reacting is refused by name (`references-unhandled`).

## 6. Command, query and event model

- **Commands.** Each instance claims one or more namespaces. The generated `Command` is the sum of instance command
  types tagged by namespace, plus the chassis's `txn` and `effect.result` forms; this is Eidovra's `Command` enum
  (commands.md §1) generated, with the mechanical `<ns>.<verb>` mapping (§1.1) as the generator's naming rule and the
  registry check (§1.2) as a by-product.
- **Transition.** The generated `transition` follows Eidovra's algorithm (transition.md §2) as chassis code, the same
  for every assembly: authorize, validate envelope, precondition, dispatch, reactions, effect egress authorization,
  bookkeeping, finalise. Each step is a chassis definition with chassis laws (authorization first, `Err` keeps state,
  dry run equals execute). The seed contributes only `step`.
- **Transactions.** `txn.apply` runs sub-commands through dispatch on a working value; atomicity is immediate from
  immutability (transition.md §4.1). One revision, one undo entry.
- **Queries.** `query_s : σ_s → Q_s → Result` per instance, summed like commands. Authorization of queries is the same
  gate as commands (queries.md, rulings R2.2).
- **Events.** A step returns events `Ev`. After dispatch, events are delivered once, in instance-name order, to every
  instance that requires `Reacts[Ev, σ]` (operation `react : σ → Ev → Outcome`). Reactions emit effects but no further
  events in the same transition (one round), so termination and order need no acyclicity proof. This generalises
  Eidovra's `POST_TRANSITION_STEPS`, `TICK_SUBSCRIBERS` and `WAKE_SOURCES` registries (transition.md §2.5,
  state-model §2.4), which are hand-written instances of exactly this pattern: name-ordered, owner-named, pure.
- **Receipts and external events.** A value returned to the caller (a created id) is an `EmitCap` effect, as
  Eidovra's `CommandReceipt` travels as `Effect::Emit` (commands.md §4.2), so the transition signature never grows.

## 7. Effects and authority

### 7.1 Capabilities by parametricity

Every seed is polymorphic in the effect type `ε`. An effect family is a signature whose operations construct `ε`
values and read results:

```
signature StoreCap@1 [ε, Res]
  op request : StoreReq -[]-> ε
  op result  : Res -[]-> Option[StoreResult]
```

A seed given `StoreCap` can make store requests and nothing else: it has no other way to produce a value of type
`ε`, because `ε` is a type variable and the kernel has no type-case. Its effects are a subset of the families it was
handed, **by typing**. This is the free theorem of parametric polymorphism. Noema's kernel does not state it today;
proving it once for `Noema.Core.Typing` is owner proposal K2. Until then the confinement is enforced by typing and
its meta-theorem is recorded as an assumption, and the run-time layers below still apply.

### 7.2 From families to host authority

The assembly maps each family to the boundary runtime's executors and to host kinds (`host.file.read` under a
parameter root, and so on). From that map the generator produces:

- the `AuthorityManifest` (`Noema/Authority/Manifest.lean`): `requested` is the union of the families' host kinds
  over the instances that request them; `required` comes from the manifests; `permitted` from the build policy;
  `granted` only from start-up switches (`docs/SECURITY.md`, WG-6427);
- a `CmdSchemaDecl` for the effect egress vocabulary and a `Noema.Gate.Policy` granting each instance exactly its
  families (Eidovra's `authorize_effects`, transition.md §2.4 step 5c). `default_deny` and `filter_mono` are already
  proven, so the generated gate inherits them.

Three layers, as the security document already arranges them elsewhere: typing (a seed cannot make an effect it was
not handed), the gate (an effect not granted to that instance is refused), the OS sandbox (a request outside the
granted roots fails at the broker).

### 7.3 Delegation

A seed that passes a capability on to a seed it applies may only narrow it (`Capability.delegate`, `delegate_le`).
In signature terms a seed can pass a structure it holds, or a structure it builds from it; it cannot widen it,
since it has nothing wider.

## 8. Undo and history

### 8.1 The history functor

```
seed chassis.history@1
  requires comp : Component[σ, C, Q, R, Ev, Err, ε]           -- the whole generated application component
           revs : Revisions[σ_p, ε]                           -- revision store of the project part
  params   undo_limit : u32 (1..=65536, default 256)
  provides Component[History[σ], C ⊕ HistoryCmd, ...]
  relies   comp.noentry_frame, revs.restore_exact
  guarantees
    undo_after_edit : ∀ s c. classOf c ∈ {Edit, Transaction} ∧ step s c = Ok(s',..) → undoPart (undo s') = undoPart s
    redo_after_undo : ∀ h. canUndo h → redo (undo h) = h      (on the undo part and the cursor)
    no_replay       : undo restores stored values; it never calls step              (Eidovra H1)
    no_new_revision : undo and redo create no revision; they move heads             (H2, H3)
```

The strategy is **snapshot restore**, not inverse commands: undo moves the head to the stored previous value of the
undoable part. Persistent structures make this cheap, and it is the strategy Eidovra fixes (`persistence/history-undo.md`
rule H1). Inverse commands would need an `Invertible[σ, C]` law per seed (`step (step s c) (inv s c) = s`), a heavy
obligation on every seed author and the most common source of undo bugs; this proposal does not use them.

### 8.2 Undo across seeds

The undoable part is the product of every `project`-layer slot whose `undo` attribute is `included`. Because it is one
product, one top-level command (or one `txn.apply`) that touches the palette, the cels and the id counters of several
seeds is **one** history entry, and undo restores all of them at once. The law `undo_after_edit` holds for any
assembly, by a generic proof about the history functor, given each instance's `noentry_frame`. Per assembly nothing is
proved: the checker only matches the relied laws to the guarantees of the instances.

Slot attributes cover Eidovra's special cases without special code:

- **Id counters** (`undo: excluded`, project layer): undo never lowers them (H7). The id allocator's freshness law
  ("an id is never returned twice for one replica") holds across undo because counters only grow.
- **Session values** (selection, view, tool settings) are session slots, never in a stack (H6).
- **Registry commands** (`classOf = Registry`) create a revision with `undoable = false` (history-undo.md §2).
- **Per-branch stacks** (H4): `Revisions` is keyed by branch; the actor's branch binding selects it.

## 9. Persistence and schema migration across seeds

### 9.1 Codecs

A persisted slot names a structure of

```
signature Codec@1 [T]
  op encode : T -[]-> bytes
  op decode : bytes -[]-> Result[T, DecodeErr]
  law round_trip : ∀ x. decode (encode x) = Ok x
  law canonical  : ∀ b x. decode b = Ok x → encode x = b         -- needed for content addressing
```

For a first-order slot type the generic structure is Noema's canonical value encoding, whose round trip is already a
theorem (`Noema.DataVal.decode_encode`, `Noema/Graph/DataVal.lean`); its canonicity theorem is library work. An
application with a fixed external format (Eidovra's postcard encoding and BLAKE3 addressing, contracts §15) binds its
own codec structure and brings per-type evidence: a proof, or bounded evidence that is honestly `boundedVerified`.

### 9.2 Store layout

The persistence seed (`chassis.persist`, requires `StoreCap`, a `Codec` per persisted slot) stores one object per
persisted slot per revision, keyed by `<instance>/<slot>@<schema version>`, content-addressed, so an unchanged slot
shares its object with the parent revision (the same reuse as `Revision.cids` in `Noema/Rev/Store.lean`). A revision
is the map from slot keys to content hashes, plus parents and metadata.

### 9.3 Migration

- **Per slot.** A seed version that changes a persisted slot's type must provide `migrate : T_v → Result[T_{v+1}, MigrationErr]`
  for every version in its compatibility window, with claims: total on every value its old codec decodes, and
  refusal by named error instead of loss (Eidovra `persistence/migration.md` rules 1 and 4). The checker refuses an
  upgrade whose chain has a gap (`migration-missing`). Slots are disjoint, so migrating an assembly is migrating each
  slot independently; this composes by construction.
- **Across slots.** Moving data between instances (splitting a seed, merging two) is not per slot. The assembly then
  carries an **assembly migration** `A_v → A_{v+1}` over the product of the affected slots, written by the agent,
  with fixture evidence (Eidovra's per-version fixtures, REQ-PER-095). This is the main persistence item that is
  re-checked per combination.
- **Renaming an instance** changes slot keys; it is an identity migration of the bytes with a key change, and the
  migration map (old hash, new hash) is written in the same batch (Eidovra `MigrationMap`, migration.md §2.1).

## 10. Settings, permissions and diagnostics as chassis services

### 10.1 Settings

- A seed declares its settings as `params` with `settable: true`. The settings seed is a functor over the **collected
  schema**: the generator gathers every instance's settable parameters into one settings record per instance, held
  in a `session` slot persisted as preferences.
- Each seed receives `SettingsView[K_s]`, a read of its own record only. It never sees another seed's settings unless
  it requires that seed's view by name.
- The settings seed provides the command `prefs.set { key, value }`, decided by the parameter's constraint (the
  `Noema.Gate.Cons` vocabulary, a total decision), and a generated settings panel (section 11).
- Laws (generic, proved once): `get k (set k v s) = v` when `v` satisfies `k`'s constraint, `set k v s = Fail` and
  state unchanged otherwise, defaults satisfy constraints (checked per seed by `Evidence.decide`).
- A seed's claims that depend on a settable parameter must hold for **every** value its constraint admits; the
  checker refuses a claim whose evidence covers only the default (`setting-not-covered`).

### 10.2 Permissions

Application permissions (which actor may issue which command) are separate from host authority (what the program may
do to the machine), as Eidovra separates `authorize` from the boundary. The generator produces a `CmdSchemaDecl` with
one command per `<ns>.<verb>` and a `Noema.Gate.Policy` per actor from the permissions seed's session slot. The
decision is `Noema.Gate.filter`, already proven total, default-deny and monotone. The permissions seed contributes the
grant commands and the actor table; the chassis puts authorization first in the transition (Eidovra ADR-1000).

Limit: the gate's field types are `int`, `str` and `path` (`FieldTy`). A rule that constrains a structured payload
field needs the gate's fields typed by `DataVal` types; that is a core library change, not a kernel change (K4).

### 10.3 Diagnostics

The diagnostics seed owns a bounded ring (`session` slot, a slot invariant `len ≤ capacity` in the style of
`MachineDecl.invariants`) and provides `DiagCap[ε]` to every instance. Error codes are namespaced by the instance's
namespace (law `code_namespaced`, decidable for an enumerated error type). The combination checker refuses two
instances whose code sets intersect.

## 11. UI composition

The UI is a pure function from the application state to a typed view model (Eidovra ADR-0983,
`frontend/application-shell/view-models.md` §1 and §2; the general view model is WG-6583, plugin territory).

```
signature Panel@1 [V, msg]
  op descriptor : PanelDescriptor                     -- data: id, title, default side, dockable, singleton, requires_document
  op view       : V -> ViewCtx -[]-> Widget[msg]
  op menus      : array MenuItem[msg]                 -- each with an enable predicate over V
  law labelled  : every interactive widget of view v x carries an accessible label   (static, WG-6583)
```

- A panel seed is polymorphic in `msg`; it is given `inj : C_s → msg` for the commands it may issue and a read
  structure that produces `V` from the application state. It therefore issues only commands of the namespaces it was
  handed: Eidovra's rule "panels never get private command namespaces; a palette panel issues `palette.*` commands"
  (contracts §9.1) is enforced by typing.
- The desktop shell (an assembly seed, `ui.shell.desktop`) requires `list Panel`, owns the dock tree, workspace and
  focus slots (`ui` layer), and provides the generated `view : AppState → ViewModel` and the input mapping from view
  events to commands. `Widget.map` obeys the functor laws (`map id = id`, `map (f ∘ g) = map f ∘ map g`), proved once.
- Per combination: panel ids unique, menu paths unique, **keyboard shortcuts unique** (a real combination-level
  conflict no single seed can see), every menu item's command is in the generated command schema.

## 12. Concurrency

- **Seeds add none.** A seed is pure definitions. The transition is sequential; the runtime serialises commands from
  every actor. Parallelism comes only from data-parallel operations inside definitions, placed by the compiler under
  the BRIEF's law, and from jobs.
- **Jobs.** A seed with expensive work provides `Job[I, S, O]`: `start : bytes → Result[S]`, `step : S → Step[S, O]`
  with a `ResourceDecl` bound per step (Eidovra's step protocol and `JOB_STEP_BUDGET_UNITS`, effects-jobs.md §3.3).
  It requires `JobCap[ε]` to submit itself. The job seed (chassis service) owns the job table slot and turns results
  into `effect.result` commands. A job's commit is guarded by its base revision (Eidovra `BaseRevision`); a seed that
  wants rebase instead provides `Rebase[σ, O]` with a law that rebasing onto the unchanged base is the identity.
- **Actors and branches.** Concurrent human and agent work is separated by branch bindings per (actor, document), as in
  Eidovra (state-model §2.2). Merging branches is per slot: a seed may provide `Merge3[σ]` (laws `merge o a o = a`,
  `merge o a b = merge o b a`, conflicts as values). For slots that are keyed maps, a generic `Merge3` (per-key
  three-way, the rule of `Merge.mergeOne`) is proved once and reused. A slot without `Merge3` makes branch merge refuse
  for that slot by name.
- **Commutation.** The frame theorem (section 5.2) says commands of different instances commute in their state
  effect, which is what lets a merge or a replay reorder them safely.

## 13. Versioning of seeds and of combinations

### 13.1 Seeds

- **Identity** is the content id of the seed's object set; the version label is for people.
- **Compatibility unit is the signature.** A seed version is a drop-in replacement in an assembly when it provides
  the same signatures at the same or a refining version. A signature refines another when it adds operations, adds
  laws, or strengthens a law (the new law implies the old). Changing an operation's type is a new major signature.
- **Behaviour within a signature.** A seed's laws are protected contracts of its definitions (`Txn.protectedContracts`).
  An edit that breaks a law is rejected by the ordinary commit pipeline; an edit that changes behaviour but keeps the
  laws must name the changed objects in `authorizedChanges`, so every behaviour change is declared.
- **Persisted types** follow section 9.3: a changed slot type without a migration chain is refused.

### 13.2 Combinations

- An assembly's identity is the content id of its manifest. A **known-good record** is that id plus the verification
  summary of the combination (status of every obligation, as `RevInfo.summary`) and the agreement evidence of the
  emitted targets.
- "It works because we built it before" is a query: find a recorded assembly whose instances (by seed content id and
  parameters) cover the new one; the obligations that mention only unchanged instances keep their status; the rest are
  re-verified (`ObKind.reverify`).

### 13.3 Specialisation and its evidence

The emitted program is the specialised application (no dictionaries). The specialiser records, per generated
definition, an `Evidence.rewrite` certificate (registered rules: beta reduction, dictionary projection of a known
constructor) that the specialised body is `obsEq` to the functor application, replayed by `Noema.Optimize.checkCert`.
Agreement of the emitted Rust with the reference machine is then evidence about one program, as for any other build.

## 14. What is checked statically, once, and per combination

| When | What | Mechanism | Status it can reach |
|---|---|---|---|
| Per seed, at publication | All definitions typecheck; every operation's effect row is `[]` | Kernel (`HasType`) | proven |
| Per seed | Effects confined to the families handed in; no access to unowned state | Parametricity (typing) | enforced by typing; its meta-theorem `assumed` until K2 |
| Per seed | `step_total` (no reachable `fail`), handler does not branch on `Ctx` | Library static queries over `Expr` | proven (syntactic) |
| Per seed | Its guarantees given its relies (law schemas) | `leanTerm` generic proofs, `decide`, or `bounded` | as evidenced |
| Per seed | Defaults satisfy constraints; error codes namespaced | `Evidence.decide` | proven |
| Per seed | Panels labelled; manifest agrees with objects | WG-6583 static check; manifest checker | proven (syntactic) |
| Once, about the chassis | Lens and frame laws, history correctness given frame, settings laws, one-round event dispatch is deterministic, `Widget.map` functor laws, generic `Merge3` laws, DataVal codec round trip | Lean theorems in `Noema.Seed.*` about the generator | proven (once written) |
| Per combination | Signature matching and sharing constraints | Unification over `Ty` | decided |
| Per combination | Every relied law matched by a guarantee; combination status = weakest link | Statement equality after instantiation | decided; status computed |
| Per combination | Namespaces, error codes, settings keys, slot names, panel ids, shortcuts unique | Set disjointness | decided |
| Per combination | Every `References[T]` has a reaction to `Deleted[T]` | Manifest query | decided |
| Per combination | Generated code is the generator's output | Regenerate, compare content ids | decided |
| Per combination | Effect families mapped; requested authority within the build policy; generated gate | `AuthorityManifest`, `Noema.Gate` | decided; gate laws proven once |
| Per combination | Persisted slots have codecs; migration chains complete; assembly migrations have fixtures | Manifest query; fixtures | decided; fixtures `boundedVerified` |
| Per combination | Assembly glue respects abstraction (section 15, S4) | Library seal check over glue definitions | decided |
| Per combination | Cross-seed contracts not derivable from relies (written by the agent) | Evidence as supplied | as evidenced |
| Per build | Specialisation certificates; emitted target agreement | `Evidence.rewrite`; agreement runs | proven; agreement per target |

The per-combination checks are all decidable from manifests and generated objects, except the last two
per-combination rows, which are exactly the claims the combination makes that no seed made.

## 15. Where the model strains

- **S1. Cross-seed writes couple seeds.** The palette commands must be applied to a host that implements remapping of
  pixels, so "palette" is reusable only with hosts that provide `PaletteHost`. The model makes the coupling explicit
  and typed, but it does not remove it. The granularity rule (when two seeds should become one) is owner decision D7.
- **S2. Laws need quantification over types.** Without K1, each law is instantiated per structure, with a generic Lean
  proof applied through the `lawInstance` obligation. It works; the object count grows with the assembly.
- **S3. The security argument rests on parametricity.** It holds only while the kernel has no type-case, reflection or
  type-dependent primitive. Adopting K2 commits future kernel changes to keep it. Run-time layers (gate, OS) stay
  regardless, so a wrong free theorem would weaken an early guarantee, not open the host.
- **S4. Assembly glue sees concrete types.** Glue the agent writes (an adapter between two signatures) is not
  polymorphic and could break a seed's abstraction. A library seal check refuses glue that constructs, matches or
  projects a type owned by a seed instance other than through its operations. Existential types (WG-6441 option 3)
  would make this a typing fact; this proposal does not need them (section 16).
- **S5. Signature arity hurts ergonomics.** `Component` has seven type slots. Agents do not write them: the generator
  infers them, and auto-wiring binds a requirement when exactly one instance provides that signature (a coherence
  rule, D10). Error messages must speak in manifest terms ("instance `palcmd` requires `PaletteHost`; two instances
  provide it: `sprites`, `libraries`"), not unification terms; that is checker work.
- **S6. Global invariants spanning slots** (referential integrity) are not local. Section 5.4 turns the common case into
  local reactions plus a coverage check; a genuinely global invariant (a sum over all slots) is an agent-written
  combination contract.
- **S7. No higher kinds.** A seed generic over a container kind cannot be written. Chassis signatures avoid them; a
  seed library that wants them would need a kernel change not proposed here.
- **S8. Fixed external formats.** Where the spec fixes the bytes (Eidovra's pack and postcard), the generic codec proof
  does not apply and evidence is per type.
- **S9. User-chosen files are dynamic authority.** A file picked in a dialog is a grant from the user at run time.
  Noema's grants come only from start-up switches (WG-6427). Import and export in both examples hit this. Owner
  proposal K3 (a "powerbox" grant scoped to the picked file, made by the trusted runtime) or a fixed import root.
- **S10. Laws about the host's behaviour** ("save then load gives the same state") involve the trusted runtime. They
  are statable only under an `EffEnv` model (`Noema/Semantics/Equiv.lean`) and are `assumed` about the runtime, plus an
  integration test. The model does not hide this.
- **S11. Run-time extension.** Functors are applied at build time; user-installed extensions loaded at run time are
  outside the model. Neither example needs them (D11).

## 16. Kernel additions (owner proposals) versus library

Nothing in this chassis requires a new `SemObject` constructor: signatures, seeds, manifests and assemblies are
`type`, `defn`, `prop`, `evidence` and `value` objects with library types, checked by a library checker run by the audit,
as the layer-2 contract already is.

**Owner proposals (one-way or trusted-base changes, proposed with evidence, not started):**

| Key | Proposal | Why | Without it |
|---|---|---|---|
| K1 | Type-quantified propositions (`PropExpr.allTy`, with `denote` over all closed types) | A law of a signature becomes one object; a seed's rely-implies-guarantee claim is proved once for all instantiations | Law schemas instantiated per structure, discharged by the `lawInstance` obligation (section 4.2) |
| K2 | A parametricity theorem for `Noema.Core.Typing` (a relational interpretation of `Ty`; a theorem, no syntax change) and the commitment that no future kernel primitive inspects types | Turns effect confinement and state abstraction into proven statements | Confinement enforced by typing, meta-theorem `assumed`; gate and OS layers unchanged |
| K3 | Powerbox grants in `Noema.Authority`: the trusted runtime's file picker returns a grant scoped to the chosen path, recorded in the authority manifest as a user grant | Import, export and open dialogs in any desktop application | Fixed import and export roots granted at start |
| K4 | (core library, not kernel) Gate fields typed by `DataVal` types, with constraints on structured fields | Command permissions that constrain payloads | Permissions decided on command name and scalar fields only |

**Not proposed:** existential types (WG-6441 option 3). Seeds are polymorphic in what they consume, so abstraction on
the consumer side is parametricity, and the generator builds products, never heterogeneous lists of seed states, so no
packing is needed. The one place abstraction could leak is assembly glue, covered by the seal check (S4).

**Library, in the core (`Noema.Seed.*`, pure, audited, no plugin names):** manifest types and checker (audit rule
`seed`), signature encoding, the combination checker, the wiring generator (state product, command and query sums,
transition, gate schema and policies, authority manifest, settings record, store layout, view function), the generic
theorems of section 14, the glue seal check, the specialiser and its rewrite certificates, the `lawInstance` obligation
kind.

**Plugins:** the view model and egui runtime (WG-6583), the Rust emitter (WG-6291 over WG-6288), application-specific
codecs (Eidovra's pack format).

**In a store, never in Lean code:** every seed and signature of the library, published under the `seed.` prefix by a
committer role whose `Role.prefixes` is `["seed."]`, with evidence required at commit.

## 17. Example 1: the Eidovra slice

Scope (ADR-0015 build order item 2, extended by the task): the RAS palette model, one ASE sprite command
(`sprite.create`), the palette commands that remap cels (`palette.add` as the representative), the Palettes panel
(`ui:panel.palettes`), undo, and persistence.

### 17.1 Seeds used

| Seed | Kind | Requires | Provides | Slots |
|---|---|---|---|---|
| `prim.ordmap@1` | primitive | none | `KeyedMap[k, v]` (get/put/remove laws, ordered iteration) | none |
| `prim.idalloc@1` | primitive | `KeyedMap` | `IdAlloc[ι]`; law `fresh`: never returns an id twice per replica | `counters` (project, undo excluded) |
| `ras.palette@1` | primitive | none | `PaletteOps`: the `Palette` type (1 to 256 canonical entries), `add`, `remove`, `move`, `edit` each returning `(Palette, IndexMap)`; laws `len_bounds`, `canonicalise_idem`, `map_preserves_colour` (`∀ i. colour p' (m i) = colour p i` for every mapped `i`), `map_valid` (every image index `< len p'`) | none |
| `ase.sprite@1` | capability | `PaletteOps`, `IdAlloc`, `KeyedMap`, `DiagCap`, `EmitCap` | `Component` (namespace `sprite`), `PaletteHost[σ]`, `PaletteRead[σ]`, `Codec` for its slot | `sprites : KeyedMap[Id Sprite, Sprite]` (project) |
| `ras.palette-commands@1` | capability over a host | `PaletteOps`, `PaletteHost[σ]` | `Component[σ, PaletteCmd, ...]` (namespace `palette`) | none (writes the host's slot through `PaletteHost`) |
| `chassis.history@1`, `chassis.persist@1`, `chassis.diag@1`, `chassis.settings@1`, `chassis.permissions@1`, `chassis.jobs@1` | chassis services | as sections 8 to 12 | as sections 8 to 12 | their own |
| `ui.panel.palette@1` | panel | `PaletteRead[σ]`, `inj : PaletteCmd → msg` | `Panel` | none |
| `ui.shell.desktop@1` | assembly seed | `list Panel` | shell, dock tree, view | `dock`, `workspace` (ui) |

The host signature, provided by `ase.sprite`:

```
signature PaletteHost@1 [σ, Target, E]
  op get   : σ -> Target -[]-> Result[Palette, E]
  op apply : σ -> Target -> Palette -> IndexMap -[]-> Result[σ, E]   -- sets the palette and remaps every cel of the target
  law put_get    : apply s t p m = Ok s' → get s' t = Ok p
  law remap_safe : map_valid m p → apply s t p m = Ok s' → every cel index of t in s' is < len p   (INV of the sprite)
  law frame      : apply s t p m = Ok s' → every target other than t is unchanged
```

`palette.add`'s handler is then three lines of logic over abstract `σ`: `get` the palette, `PaletteOps.add` it, `apply`
the result with its map. Its guarantee "after `palette.add`, every cel index is valid and every pixel keeps its colour"
follows from `map_valid` and `map_preserves_colour` (relied on `PaletteOps`) and `remap_safe` (relied on `PaletteHost`),
which is exactly Eidovra's requirement that undo restores the previous palette and cels and that a used index keeps its
colour (`raster/palette.md`, `cmd:palette.add`). No assembly-specific proof is needed.

### 17.2 The wiring the agent writes

```
assembly eidovra.slice                                      -- links: REQ-RAS-020, REQ-RAS-021, REQ-ASE-400, REQ-ASE-401
  instance palette  = ras.palette@1
  instance ids      = prim.idalloc@1
  instance sprites  = ase.sprite@1 { limits = value eidovra.limits }      -- SPRITE_AREA_MAX etc., one value object
  instance palcmd   = ras.palette-commands@1 (host = sprites)
  instance history  = chassis.history@1 { undo_limit = 256 }
  instance store    = chassis.persist@1 (codec.sprites = eidovra.pack.sprites)
  instance diag     = chassis.diag@1 { capacity = 1024 }
  instance settings = chassis.settings@1
  instance perms    = chassis.permissions@1
  instance jobs     = chassis.jobs@1
  instance palpanel = ui.panel.palette@1 (host = sprites) { descriptor = ui:panel.palettes }
  instance shell    = ui.shell.desktop@1
  host StoreCap  -> host.file.read, host.file.write under param project_root
  host EmitCap, DiagCap, NotifyCap -> runtime (no host kind)
```

That is all of it: twelve instance lines, two host lines, and the spec links. A stateless primitive that is only
required by other seeds (`prim.ordmap` here) is instantiated once by the resolver and need not be listed. Explicit bindings appear only where
auto-wiring would be ambiguous or where a structure must be chosen: `palcmd`'s host (several seeds could provide
`PaletteHost` in a full Eidovra; naming it is required by D10 even when one does), the panel's read host, and the
Eidovra-specific codec, which replaces the generic DataVal codec because the spec fixes the pack bytes (S8). That
codec structure is a separate Eidovra seed with its own round-trip evidence.

### 17.3 What Noema generates and checks

- **Generated:** `AppState` with `project = { sprites, ids.counters }`, `session = { history.cursor, diag.ring,
  settings.values, perms.grants, jobs.table }`, `ui = { shell.dock, shell.workspace }`, `derived = {}`; `Command` =
  `sprite | palette | history | prefs | permission | diag | job | txn | effect.result`; the transition (section 6); the
  command schema and the per-actor gate policy; the effect egress policy; the `AuthorityManifest` (requested: file read
  and write under `project_root`; nothing else); the store layout (`sprites/sprites@1`, `ids/counters@1`); the
  view function with one panel at its descriptor's default side (left).
- **Matched relies (decided):** `palcmd` relies on `PaletteHost.put_get`, `remap_safe`, `frame` → guaranteed by
  `sprites`; on `PaletteOps.map_valid`, `map_preserves_colour` → guaranteed by `palette`; `history` relies on
  `noentry_frame` of `sprites` and `palcmd` → each guaranteed at publication; `store` relies on `Codec.round_trip` of
  `eidovra.pack.sprites` → its evidence status caps the persistence claims.
- **Decided:** namespaces `sprite`, `palette`, `history`, `prefs`, `permission`, `diag`, `job` disjoint; error codes
  disjoint; no `References[T]` without a reaction (the slice has no document close yet; a full Eidovra adds
  `References[Document]` on selections and the reactions of S10); one panel id; no shortcuts yet; persisted slots have
  codecs; no migrations (version 1 everywhere).
- **Undo:** `palette.add` and `sprite.create` are `Edit`; one `txn.apply` of both is one entry; undo restores the
  palette, the cels and the sprite map together and leaves `ids.counters` where it is (H7), by the history functor's
  generic law.
- **Left to evidence per combination:** none for the slice beyond the codec's per-type evidence and the emitted Rust's
  agreement with the reference machine (ADR-0015 item 2).

## 18. Example 2: a settings-heavy table editor

A deliberately different application: **Tabula**, an editor for typed tables (columns with types, rows of cells), with
many user settings (number formatting, date format, locale, column defaults, wrapping, autosave interval, theme,
undo depth), CSV import and export, undo, docking panes and a read-only mode for some actors. It shares no domain with
Eidovra.

### 18.1 Seeds reused unchanged (same content ids as example 1)

`prim.ordmap`, `prim.idalloc`, `chassis.history`, `chassis.persist`, `chassis.diag`, `chassis.settings`,
`chassis.permissions`, `chassis.jobs`, `ui.shell.desktop`. None of `ras.palette`, `ase.sprite`, `ras.palette-commands`
or `ui.panel.palette` is pulled in: nothing in Tabula requires `PaletteHost` or `PaletteOps`, so the resolver never
reaches them.

### 18.2 New seeds Tabula needs (and what they add to the library)

| Seed | Kind | Requires | Provides | Slots |
|---|---|---|---|---|
| `data.table@1` | capability | `KeyedMap`, `IdAlloc`, `DiagCap` | `Component` (namespaces `table`, `cell`, `column`), `TableRead[σ]`, `Codec`; settable params `decimal_places : u8 (0..=10, default 2)`, `date_format : str (strIn {"iso", "dmy", "mdy"})`, `wrap : bool`, `default_width : u16 (16..=2048)` | `tables : KeyedMap[Id Table, Table]` (project) |
| `io.import-export@1` | capability, generic | `Format[D, FErr]`, `PickFileCap`, `WriteFilesCap`, `Host[D, σ]` (put a decoded document into a host, read one out) | `Component` (namespace `io`) | `pending` (session) |
| `io.csv@1` | primitive | none | `Format[Table, CsvErr]`: `decode`, `encode`, law `round_trip_representable`: `representable t → decode (encode t) = Ok t`, named refusals for unrepresentable tables | none |
| `ui.panel.table@1` | panel | `TableRead[σ]`, `SettingsView[data.table]`, `inj` | `Panel` | none |
| `ui.panel.settings@1` | panel, generic | the collected settings schema | `Panel` generated from the schema (every setting gets a labelled widget from its type and constraint) | none |

`io.import-export` and `ui.panel.settings` are general; once published they are reusable by Eidovra too (Eidovra's
preferences dialog and its palette file import are instances of the same two functors with another `Format`).

### 18.3 The wiring the agent writes

```
assembly tabula.app
  instance ids      = prim.idalloc@1
  instance table    = data.table@1
  instance csv      = io.csv@1
  instance io       = io.import-export@1 (format = csv, host = table)
  instance history  = chassis.history@1 { undo_limit = settable(default 1000, 1..=100000) }
  instance store    = chassis.persist@1                                   -- generic DataVal codec: table's slot is first-order
  instance diag     = chassis.diag@1 { capacity = 512 }
  instance settings = chassis.settings@1
  instance perms    = chassis.permissions@1 { roles = value tabula.roles }   -- "viewer" lacks table.*, cell.*, column.*, io.import
  instance jobs     = chassis.jobs@1
  instance grid     = ui.panel.table@1 (host = table) { side = document }
  instance prefs    = ui.panel.settings@1 { side = right }
  instance shell    = ui.shell.desktop@1
  host StoreCap      -> host.file.read, host.file.write under param store_root
  host PickFileCap   -> host.file.read under param import_root             -- until K3: a fixed import root
  host WriteFilesCap -> host.file.write under param export_root
```

Thirteen instance lines and three host lines. The differences from example 1 are the point:

- `history.undo_limit` is a **setting** here and a fixed parameter in Eidovra. The same seed serves both because the
  manifest marks the parameter settable; the history functor's laws are proved for every value in `1..=100000`, so the
  checker accepts it (it would refuse with `setting-not-covered` if the evidence covered only the default).
- `store` uses the generic codec: the table slot is first-order, so `Codec.round_trip` is `Noema.DataVal.decode_encode`
  and needs no per-type evidence.
- The settings panel is generated from the collected schema (data.table's four settings, history's undo limit,
  shell's theme, diag's level); the agent writes no settings UI.

### 18.4 What Noema generates and checks

- **Generated:** `AppState` with `project = { table.tables, ids.counters }`, `session = { history.cursor, settings.values
  (six settings), perms.grants, io.pending, diag.ring, jobs.table }`, `ui = { shell.* }`; command namespaces `table`,
  `cell`, `column`, `io`, `history`, `prefs`, `permission`, `diag`, `job`; the gate policy per role (the viewer role
  is refused every write command by `Noema.Gate.filter`, with `default_deny` and `filter_mono` already proven); the
  authority manifest (read under `store_root` and `import_root`, write under `store_root` and `export_root`).
- **Matched relies:** `io` relies on `Format.round_trip_representable` (guaranteed by `csv`) and on `Host.put_get`
  (guaranteed by `table`); `history` on `noentry_frame` of `table` and `io` (`io.import` is `Edit`: it puts a table;
  `io.export` is `NoEntry`); `grid` on `TableRead`.
- **Decided per combination:** namespaces and codes disjoint; settings keys unique (`table.decimal_places`, ...); panel
  ids unique; shortcuts unique (Tabula's `Ctrl+;` insert-date on `grid` against the shell's bindings); every claim that
  depends on a setting covers its whole range.
- **Agent-written contract (the one claim no seed makes):** "a CSV import followed by export of an unchanged table gives
  the same bytes when the input was produced by this application's export", a property of `csv` with this table seed's
  column types and the user's `date_format` setting together. The agent supplies it with bounded evidence over a
  fixture set (`boundedVerified`), or proves it from `round_trip_representable` plus the table seed's guarantee that
  every column type it holds is representable, in which case it falls out by rely/guarantee as the palette law did.

### 18.5 What the second application proves

Nine seeds instantiated by two different applications without a change of content id, each with its evidence
reused and only the per-combination checks run, is the reuse claim of the owner's intent made checkable: the reuse
record in each seed's manifest lists both assemblies and their verification summaries.

## 19. Fit with Eidovra's spec architecture

- Eidovra's namespace owners (contracts §9) are seed instances; its namespace table is the combination's namespace
  check; its type ownership table (§9.2) is the slot and type ownership of the manifests.
- Its hand-written registries (`POST_TRANSITION_STEPS`, `TICK_SUBSCRIBERS`, `WAKE_SOURCES`, `job_registry`) are the
  generated reaction, subscriber and job wiring of sections 6 and 12, with the same rules (owner-named, name-ordered,
  pure).
- "Handlers never call other top-level handlers; they may call owner functions" (transition.md §2.2) is the host
  signature rule of section 5.3, enforced by typing instead of archlint.
- The four-field `AppState` stays; the ADR rule for adding a top-level field stays; the contents of each field are
  generated. Eidovra needs one ADR stating that namespace owners are seed instances and that each `AppState` layer is
  generated from the assembly.
- Where Eidovra's spec fixes bytes or encodings (pack format, postcard, BLAKE3 ids), those are Eidovra seeds with
  per-type evidence, not chassis rules.

## 20. Decisions the owner must make

- **D1. Name.** "Seed" already means the regenerable description of a store (VISION, WG-6479) and Eidovra's random
  seed. Keep "seed" for both meanings, or rename one (options: "kit", "part", "module" for the reusable unit).
  Recommendation: rename the reusable unit; keep VISION's meaning.
- **D2. Adopt the functor model** (signatures, structures, seeds as functions, assemblies generated) as the chassis.
- **D3. K1, type-quantified propositions in the kernel**, or law schemas with the `lawInstance` obligation only.
  Recommendation: `lawInstance` now; K1 if the object count of law instances becomes a measured problem.
- **D4. K2, parametricity as a kernel theorem**, and with it the standing commitment that no kernel primitive will
  inspect types. Recommendation: adopt; it is the foundation of the confinement argument.
- **D5. K3, powerbox grants** for user-chosen files, or fixed import and export roots granted at start.
- **D6. K4, structured gate fields** for command permissions, or name-and-scalar permissions only.
- **D7. Granularity rule.** When cross-seed writes make two seeds always used together, merge them into one seed, or
  keep them apart joined by a host signature. Recommendation: keep apart while a second host of the signature is
  plausible (sprite palettes and library palettes are two hosts of `PaletteHost`), merge otherwise.
- **D8. Undo strategy.** Snapshot restore of the undoable product (Eidovra H1), not inverse commands.
- **D9. Persisted encoding default.** Noema's canonical value encoding as the generic codec (round trip already a
  theorem), with application codecs allowed by per-type evidence; and whether Eidovra keeps its postcard pack format
  or adopts the generic codec.
- **D10. Auto-wiring coherence.** Bind a requirement automatically when exactly one instance provides the signature,
  or require every binding to be explicit. Recommendation: automatic for chassis services, explicit for host signatures.
- **D11. Run-time extensibility.** Out of scope (build-time application only), or required later.
- **D12. Where the seed library lives.** One shared store branch under the `seed.` prefix with a publishing role and
  required evidence, or a copy per application store.
- **D13. What counts as proven reusable.** Proposed: a second, different application instantiates the seed with the
  same content id and every per-combination check passes; recorded in the seed's reuse record.
- **D14. Core or plugin for the chassis.** Proposed: `Noema.Seed.*` (manifest, checker, generator, generic theorems) in
  the core as a general contract like `Noema.Layer2`; UI signatures (`Panel`, shell) with the view model plugin
  (WG-6583); seeds only in the store.
