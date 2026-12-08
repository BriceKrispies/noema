# Proposal A: the seed chassis as a functional application kernel (model, update, view)

Task-ID: WG-6611 (proposal A of three). Stance: an application is one immutable state value that is a product of
seed-owned slices, one pure `step(state, command) -> (state, effects)`, one pure `query`, and one pure
`view(state) -> view model`. Effects are a closed vocabulary of data that a trusted runtime executes. Seeds compose by
contributing slices, command namespaces, queries, events, panels and settings. The composite state type, command type,
dispatcher and view are generated from the seeds' manifests. This is The Elm Architecture (model, update, view), pushed
until undo, persistence, migration, cross-seed commands, settings and permissions are all chassis services inside it.

Read-only study: nothing was built, run or tested for this note. Sources: Noema `master` at `33687af`; the kernel and
store under `Noema/`; `docs/VISION.md`, `docs/SPEC.md`, `docs/agents/BRIEF.md`, `docs/plugins.md`, `docs/SECURITY.md`; and
the Eidovra specification (the `spec/` directory of the Eidovra repository: `README.md`,
`architecture/contracts.md`, `state-model.md`, `transition.md`, `commands.md`, `effects-jobs.md`, `queries.md`,
`decisions/ADR-0015.md`, plus `raster/palette.md`, `persistence/history-undo.md`, `persistence/migration.md` and
`frontend/application-shell/view-models.md` for the worked example). Surface syntax below is an illustrative printed
view; the authoring surface is WG-6584's decision, and every listing stands for typed objects in the store.

**The short answer.** Eidovra's specification already is this architecture, written by hand for one application:
`transition(&AppState, &CommandEnvelope) -> Result<(AppState, Vec<Effect>), CommandError>` (contracts §4), a closed
`Effect` enum executed by boundary adapters (contracts §5), namespaces with single owners (contracts §9), registries of
owner contributions (`WAKE_SOURCES`, `TICK_SUBSCRIBERS`, `POST_TRANSITION_STEPS`, state-model §2.4, transition.md §2.5) and
a pure view (`view-models.md` §1). The chassis is that architecture made generic and checked: a seed is the unit that
owns a namespace and a slice, its manifest is the registry entry, the composite `AppState` and `Command` types are
generated instead of edited by ADR, and Noema's kernel types the generated wiring, so "the seeds slot together" is a
type-checking result plus a short list of per-combination obligations. No kernel change is needed to start. Three are
proposed to the owner because they remove a convention (§14). The model strains in five places (§17): data that two
seeds both need to write, ordering-sensitive cross-seed behaviour, high-frequency input, the size of the generated
sums, and asynchronous flows that become state machines.

---

## 0. The questions this note answers

| WG-6611 acceptance item | Section |
|---|---|
| Cites VISION.md and existing Noema definitions | §1 (and throughout) |
| Seed manifest: provides, requires, effects/authority, claims, parameters, evidence | §4 |
| State ownership and composition | §5 |
| Command, query and event model | §6 |
| Undo and history | §7 |
| Persistence and schema migration across seeds | §8 |
| Settings, permissions, diagnostics as chassis services | §9 |
| UI composition | §10 |
| Concurrency | §11 |
| Versioning of seeds and of combinations | §12 |
| What is checked statically and what is re-checked per combination | §13 |
| Kernel additions (owner proposals) versus library | §14 |
| Example 1: Eidovra slice (raster palette, one sprite command, UI panel, persistence), with the wiring the agent writes | §15 |
| Example 2: a different app from the same seeds, with the wiring the agent writes | §16 |
| Where the model strains | §17 |
| Fit with Eidovra's spec architecture | §18 |
| Decisions for the owner | §19 |

---

## 1. What the chassis stands on

VISION's "Authoring new systems natively" (WG-6584) fixes the frame: a new application is Noema definitions authored
through the API, each type, function and claim a typed object checked by the kernel at commit, edited by transactions,
linked to its specification, with targets emitted (Rust over the target contract, WG-6288 and WG-6291). VISION's three
layers put applications at layer 3: "functions, types, state transitions, effects and authority, constraints and
contracts". BRIEF's laws bind what is produced: default-deny authority, determinism (fixed reduction order,
byte-identical results), and hardware congruency (no threads, locks or shared mutable state; concurrent effects through
structured tasks or actors). The chassis uses only what exists:

| Need | Existing definition | Where |
|---|---|---|
| Typed objects in a store, by logical id | `SemObject` (`type`, `effect`, `defn`, `machine`, `prop`, `evidence`, `cmdschema`, `value`, ...), `Snapshot` | `Noema/Graph/Object.lean` |
| Types for slices, commands, effects | `Ty` (`adt`, `arrow dom eff cod` with an effect row, `array`, fixed-width integers, `bytes`), `TypeDecl` (arity, positional constructors), `DefDecl` (type parameters `params`) | `Noema/Core/Syntax.lean` |
| Pure code, effects as requests | `Expr` (`perform op arg` is the only effectful form); `Noema.run` suspends at each request; `Handler`, `drive`, `replay_faithful`, `drive_safe` | `Noema/Core/Machine.lean`, `Noema/Sim/Drive.lean` |
| State machines with invariants | `MachineDecl`, `TransitionDecl` (guard, update, effect row); `applyTransition`, `reject_unchanged`, `accepted_invariants`, `run_transitions_invariant` | `Noema/Graph/Object.lean`, `Noema/Semantics/Machine.lean` |
| Live state across versions, migration, rollback | `Noema.Deploy`: `create`, `activate` (hot reload when the state type is unchanged, or a closed migration `Old -[]-> New` typed by the checker), `rollback`; `migrate_typed`, `activate_atomic`, `activate_hot_reload`, `rollback_restores` | `Noema/Deploy/Model.lean` |
| Default-deny host authority | `Authority.Kind`, `Capability`, `Policy.attenuate`, `effective` (requested ∩ permitted ∩ granted), `authorize`, `authorize_sound`, `default_deny`; `AuthorityManifest` | `Noema/Authority/Policy.lean`, `Host.lean`, `Manifest.lean` |
| A closed command vocabulary to a host, filtered | `CmdSchemaDecl`, `Gate.Policy`, `Gate.filter`, `filter_eq_allow_iff`, `default_deny`, `filter_mono`, `allow_paths_safe` | `Noema/Gate/Filter.lean` |
| Checked change, roles by id prefix | `Txn`, `CommitPolicy` (`Role.prefixes`, `writable`, `trusted_never_writable`), obligations including `equivalence`, `commit_atomic`, `commit_contracts` | `Noema/Txn/Types.lean`, `Pipeline.lean` |
| Semantic merge | `Merge.ThreeWay` (conflict classes: type, machine, constraint, effect, authority, dependency, protected behaviour) | `Noema/Merge/ThreeWay.lean` |
| Claims and evidence | `PropDecl` (`contract`, `invariant`, `property`), `PropExpr` (`all` over any type, function types included: `Noema.Proof.Prop.denote`), `Evidence` (`decide`, `bounded`, `leanTerm`, `assume`, `rewrite`), `VStatus`, `clamp`, `verify_no_upgrade` | `Noema/Graph/Object.lean`, `Noema/Proof/Prop.lean`, `Noema/Txn/Pipeline.lean` |
| Canonical typed data at rest | `ValueDecl` (declared `Ty` and a `DataVal`), compact canonical encoding | `Noema/Graph/DataVal.lean` |
| A core contract that plugins follow, checked by the audit | `Noema.Layer2.Dialect`, `Dialect.check`, `checkAll` | `Noema/Layer2/Contract.lean`, `docs/plugins.md` |
| Generators whose output is a proposal | `Noema.Meta.Propose` (a metaprogram's result is a list of operations, applied only through the pipeline) | `Noema/Meta/Propose.lean` |
| Untrusted computation checked by a certificate | `Incr.Dirty` (`certOk_sound`: the worklist is not trusted, its result is checked) | `Noema/Incr/Dirty.lean` |
| Primitive library data structures | `Noema.Lib.Map` (2-3 tree, WG-6259), `Noema.Lib.Text` (rope, WG-6260) | `Noema/Lib/` |
| Race freedom of owned writes | `Parallel.Own.run_shuffle`, `run_isolated` (WG-6306) | `Noema/Parallel/Tasks.lean` |

---

## 2. The model in one page

An **application** is the tuple

```
App = ⟨ S, C, Q, R, E, Err,
        init  : S,
        step  : S -> Envelope C -[]-> Result Err (S × List E),
        query : S -> QEnvelope Q -[]-> Result Err R,
        view  : S -> Transient -[]-> View C,
        invariants : List (S -[]-> bool) ⟩
```

* `S` is the generated product of the slices of the seeds in the combination (§5).
* `C` is the generated sum with one constructor per namespace (§6); `Envelope C` carries actor, command id, replica,
  issue time (metadata only), precondition and mode, exactly Eidovra's `CommandEnvelope` (contracts §4).
* `E` is the chassis effect vocabulary (§6.5), a closed `adt`. `step` has the **empty effect row**: it performs nothing.
  Effects are values it returns. This is the MVU choice, and in Noema terms it is the strongest one available: a
  function of type `S -> Envelope C -[]-> ...` is pure by the kernel's typing, so purity, totality (`fail` is a typed
  error, not a hidden effect), determinism and replay need no audit beyond the kernel's.
* `view` produces the typed view model of WG-6583, parameterised by the command type `C` it can emit.

**The runtime loop** (the trusted runtime of WG-6581; the only effectful part):

```
  input / effect result / tick ──► Envelope ──► step(S, env) ──► Ok (S', effects) ──► Gate.filter each effect ──► execute
                                                    │                                         (Authority.authorize)   │
                                                    └── Err e: S unchanged, diagnostic         ◄── results re-enter ───┘
  S' ──► view(S', transient) ──► view model ──► renderer (egui on Eidovra)
```

Why effects as returned data rather than `perform` inside `step`: (1) a dry run is the same call with the effects not
executed (Eidovra ADR-0111 and transition.md §5 get this for free); (2) every effect can be checked by `Gate.filter` and
`Authority.authorize` *before any of them runs*, which is Eidovra's effect-egress step 5c; (3) the replay log is the list
of envelopes, effect results included, so a run is reproduced by refolding `step` (the app-level analogue of
`replay_faithful`); (4) an emitted Rust `step` is an ordinary pure function. `perform` remains the mechanism *inside
the runtime*, where an executed chassis effect becomes a `host.*` request decided by `authorize` (§9.2).

---

## 3. Three kinds of seed

| Kind | Owns a slice | Example | What it contributes |
|---|---|---|---|
| **Primitive** | no | `seed.map` (wraps `Noema.Lib.Map`), `seed.text` (wraps `Noema.Lib.Text`), the value part of `seed.palette` | types, pure functions, claims about them |
| **Capability** | usually | `seed.settings`, `seed.history`, `seed.documents`, `seed.dock`, `seed.import-export`, the command part of `seed.palette` | a slice and/or *mounted* commands, queries, events, panels, settings, effects |
| **Assembly** | through its members | `seed.desktop-shell` = documents + history + settings + dock + diag + permissions | a pinned combination with its wiring, itself usable as a seed with parameters left open |

**Mounting** is what lets a capability work on data it does not own. A mounted seed has no slice of its own: its
commands run against a *host slice* chosen by the assembly, through hooks the assembly binds (§5.3). The palette seed
is the canonical example: in Eidovra the palette is a field of a sprite inside a document (contracts §3.1, `Sprite`
field `palette`), so the palette seed cannot own it, yet `palette.*` is RAS's namespace (contracts §9.1). Mounted on the
document slice, its commands write the document and inherit the document's undo and persistence class.

---

## 4. The seed manifest

A manifest is a `value` object (`ValueDecl` of the chassis type `chassis.Manifest`) under the seed's id prefix
`seed.<name>.`; its definitions (handlers, views, migrations, laws) are ordinary `defn`, `type`, `prop` and `evidence`
objects under the same prefix. A `CommitPolicy` role per seed author with that prefix (`Role.prefixes`,
`CommitPolicy.writable`) means only the seed's maintainers write its objects. Fields:

```
chassis.Manifest =
  Manifest
    (name        : str)                 -- "palette"; the seed id is seed.<name>
    (kind        : Kind)                -- primitive | capability | assembly
    (params      : List Param)          -- instantiation-time parameters
    (provides    : Provides)
    (requires    : Requires)
    (effects     : List EffectUse)      -- the chassis effect constructors the seed may return, with constraints
    (authority   : List CapTemplate)    -- host capability templates those effects need, scoped by parameters
    (claims      : List PropId)         -- contracts the seed guarantees, under its requires-laws
    (evidence    : List EvidenceRef)    -- evidence objects for the claims, and usage records (§12.3)

Param    = TypeParam (name)                                    -- becomes a DefDecl type parameter
         | ValueParam (name, ty : Ty, default : Option DataVal, check : Option DefId)
Provides = Provides
    (types     : List TypeId)
    (functions : List DefId)                                   -- the pure API ("owner functions", Eidovra transition.md §2.2)
    (slices    : List Slice)                                   -- at most one per persistence class (§5.1)
    (mount     : Option MountSpec)                             -- commands that run against a host slice (§5.3)
    (commands  : List CmdSpec)                                 -- name, payload Ty, writes (slice names), undo class, error Ty
    (queries   : List QrySpec)                                 -- name, parameter Ty, result Ty, error Ty
    (events    : List EvtSpec)                                 -- name, payload Ty
    (panels    : List PanelSpec)                               -- panel id, view DefId, reads
    (settings  : List SettingSpec)                             -- key, Ty, default, range check, scope
    (services  : List ServiceSpec)                             -- for chassis services only: what other seeds may require
Requires = Requires
    (reads     : List (str × Ty))                              -- read-only views of other slices, bound per assembly
    (hooks     : List (str × Ty × List PropId))                -- functions the assembly supplies, each with its laws
    (services  : List (str × InterfaceHash))                   -- chassis services used (settings, history, diag, clock)
    (settings  : List str)                                     -- other seeds' settings it reads
```

What each field is for and how it is checked:

| Field | Meaning | Checked |
|---|---|---|
| `params` | Type parameters (the document type of `seed.documents`, the target type of `seed.palette`) and value parameters (an undo limit default, a file extension). Fixed when the assembly is built; run-time choices are settings, not parameters. | Statically: type parameters become `DefDecl.params`; value defaults pass their `check`. Per combination: the supplied values pass `check`. |
| `provides.slices` | The state the seed owns, one slice per persistence class at most: its `Ty`, `init`, schema version, migration chain, persistence class, undo class. | Statically: `init : Ty` with no effects (as `Deploy.initialState`); each migration `V(i) -[]-> V(i+1)` (as `Deploy.migrate`). |
| `provides.commands` | Each command: payload type, the slices it writes (a subset of the seed's own, or `host` for a mounted command), undo class (`Edit`, `NoEntry`, `Registry`, `Baseline`, after Eidovra `history-undo.md` §2), error type. | Statically: the handler's type is exactly `Reads -> Writes -> Payload -[]-> Result Err (Writes × List SeedEffect)`, where `Writes` holds only the declared slices; the write set is a typing fact, not an analysis. |
| `provides.queries`, `events` | Read-only answers and out-messages. | Statically: query handler type has no `Writes`. |
| `provides.panels` | Pure views over the seed's slices and reads, emitting the seed's own commands. | Statically: typing; the WG-6583 accessibility check on the view's widgets. |
| `provides.settings` | Settings the seed reads, with type, default, range and scope (user, project, session). | Statically: default within range. Per combination: keys are unique (they are prefixed by the seed name, so collisions are impossible by construction). |
| `requires.reads` | Data owned elsewhere that the seed reads (the palette panel reads the current selection). | Per combination: bound to a provided slice or derived value of the same type. |
| `requires.hooks` | Functions the host provides, each with **laws** (`prop` objects). The palette seed requires `locate` and `store` with put-get and get-put laws (§15.2). | Per combination: the bound function has the type; each law has evidence for the concrete binding. |
| `effects` | The chassis effect constructors the seed's handlers may return, with argument constraints. | Statically: each seed has its own effect type `seed.<name>.Effect` and a generated injection into `chassis.Effect`; the image of the injection is the declared list, so a handler cannot return an undeclared effect (typing). |
| `authority` | Capability templates (`Authority.Capability` with scopes expressed over parameters: "write under the documents root"). | Per combination: instantiated; the assembly's requested authority is their union; the effective authority is `effective requested permitted granted`. |
| `claims` | `prop` objects with role `contract`, stated under the requires-laws: `all hooks, laws -> property`. | Statically: evidence; Per combination: the instantiated claim is re-discharged by applying the seed-level proof (§13). |
| `evidence` | `EvidenceDecl` ids for the claims, plus usage records: the assemblies that included this exact seed and passed their per-combination checks. | Statically: `verify` with `clamp` (evidence never upgrades its own status). |

**Interface hash.** The content id of the manifest's `provides` and `requires` (types, signatures, laws, effects,
authority) with definition bodies left out. Two seed versions with the same interface hash are interchangeable for every
per-combination check that does not depend on bodies (§12).

---

## 5. State ownership and composition

### 5.1 Slices and persistence classes

Eidovra's four layers (contracts §3: `project`, `session`, `ui`, `derived`) become **persistence classes of slices**:

| Class | Persisted | Undoable | Eidovra layer |
|---|---|---|---|
| `document` | in a document file, through the document seed's codec | yes, by the history service | `project` |
| `preference` | in the user's preference file | no | the persisted part of `session` and `ui` (tool settings, layouts) |
| `session` | no | no | `session` |
| `ui` | layouts only, as `preference` | no | `ui` |
| `derived` | optional cache, never source | never | `derived` |

A seed owns at most one slice per class (`seed.palette` owns none; `seed.history` owns one `session` slice of stacks;
`seed.documents` owns a `document` slice of open documents and a `session` slice of per-document view state).

### 5.2 The generated state product and the single-writer rule

For an assembly with seeds `s1 ... sn`, the wiring generator emits

```
type app.<A>.State = State (s1.Doc) (s1.Session) (s2.Session) ... (sn.Pref)     -- one positional field per slice
def  app.<A>.init  : app.<A>.State = State s1.init_doc s1.init_session ...
```

(`TypeDecl` constructors are positional; field names live in the manifest, not in the kernel type.) The rules:

* **Single writer.** Each slice is written only by its owning seed's handlers, or by handlers mounted on it (§5.3).
  The generated dispatcher passes a handler its declared `Writes` and nothing else, and it rebuilds the product with
  the returned values in those positions only, so a handler that tries to write another slice does not type-check.
  This makes Eidovra's ownership tables (contracts §9) a typing fact.
* **Reads are explicit.** A handler receives `Reads`, a generated tuple of the values its manifest's `requires.reads`
  were bound to. Reading the whole state is impossible for the same reason.
* **Invariants per slice and across slices.** Each seed states its slice invariants (`S -[]-> bool`, as
  `MachineDecl.invariants`); the assembly can add cross-slice invariants (Eidovra S1, S10, S11: "every key of `selection`
  is an open document"). The composite's invariants are the conjunction; a step whose result violates one is rejected
  with the state unchanged, as `applyTransition` does (`accepted_invariants`).

### 5.3 Mounts, lenses and hooks

A mounted seed declares the hooks it needs over an abstract host type `H`:

```
mount palette on H with
  locate : H -> T -[]-> Option pal.Palette
  store  : H -> T -> pal.Palette -> pal.IndexMap -[]-> Result pal.Err H
laws
  L1 put-get   : locate h t = some p0 -> store h t p m = ok h' -> locate h' t = some p
  L2 get-put   : locate h t = some p  -> store h t p pal.identity = ok h
  L3 remap     : store h t p m = ok h' -> every index that h's dependants used at t is mapped by m, and h''s dependants
                 use exactly the mapped indices (the host remaps its data by m)
```

`H` is a type parameter of the mounted handlers (`DefDecl.params`), instantiated per assembly. The assembly binds `H`
to a slice or to a **mount point** that a capability provides: `seed.documents` provides the mount point "the document
named by the payload's `document` field" (Eidovra commands.md J9: every payload that addresses document content carries
`document`). The generated dispatcher composes the mount point's lens with the hooks, so the palette handler sees one
document and writes one document.

**Generated lenses satisfy their laws by construction.** Projection into and out of a generated product, and lookup
and insert in a `Lib.Map` keyed by document id, satisfy put-get and get-put once for every instance: they are Lean
theorems about the generator (`find_insert_self` and `find_insert_other` of `Noema.Lib.Map` already give the map half).
Hand-written hooks (the palette's `store` on a sprite, which must remap cels) need their own evidence per assembly
(§13). This is the boundary between "slots together because we built it before" (generated) and "slots together
because the agent proved this binding" (hand-written).

---

## 6. Commands, queries and events

### 6.1 The generated command type

```
type app.<A>.Command = App chassis.AppCmd | Txn (List app.<A>.Command) | EffectResult chassis.EffectResult
                     | Palette pal.Command | Sprite eid.SpriteCommand | Document doc.Command | History hist.Command | ...
```

One constructor per namespace, in the manifest's namespace order, exactly Eidovra's mapping rule (commands.md §1.1:
`cmd:<ns>.<verb>` is `Command::<Pascal(ns)>(<Pascal(ns)>Command::<Pascal(verb)>)`), with Eidovra's exceptions E1 to E3
as chassis constructors. The JSON form `{"cmd": "palette.move", "args": {...}}`, the MCP tool name and the CLI verb
are derived from the same table (Eidovra ADR-0800), so a namespace that exists in the manifest exists on every surface.
Namespaces are `<seed>` or `<seed>.<sub>`; two seeds cannot both provide a namespace (checked per combination, and
impossible by construction when namespaces carry the seed name).

### 6.2 The dispatcher

The generated `step` is Eidovra's transition.md §2 algorithm with every registry replaced by manifest data:

```
step(S, env):
  1. authorize(S.permissions, env)              -- permissions service guard (§9.2)
  2. validate_envelope(S.chassis, env)          -- id, actor, replica, replay guard
  3. check_precondition(S, env.precondition)    -- per-seed precondition variants (document head, content hash)
  4. dispatch: case env.command of             -- one alternative per namespace, generated
       Palette c => mount(documents.doc(c.document), palette.handle c)
       Sprite  c => mount(documents.doc(c.document), sprite.handle c)
       History c => history.handle (reads) c
       ...
  5. reactions: for each event the handlers emitted, in order, run the reaction table (§6.4), bounded depth
  6. services:  history.record(class(env.command), S_before, S_after); diag.record(...)
  7. effect egress: Gate.filter policy each effect; any deny -> Err permission.denied, S unchanged
  8. finalise: wake (minimum over timers and each seed's next_wake), epoch, last command per actor
  9. invariants: every slice and cross-slice invariant holds on the result, else Err, S unchanged
```

Every step that fails returns `Err` with the input state unchanged; atomicity follows from immutability (no rollback
log, as Eidovra transition.md §4.1 notes). `Txn` applies its sub-commands through step 4 in order with one 5 to 9 at the
end, so a transaction is one undo entry and one revision (Eidovra §4.3). `DryRun` is the same computation; the runtime
discards the effects.

### 6.3 Queries

```
query(S, qenv) = authorize_query(S.permissions, qenv); case qenv.request of Palette q => palette.query (reads) q | ...
```

Queries are pure and have no `Writes`. Panels and agents read through the same functions (Eidovra view-models.md §1:
"one implementation answers both the UI and the queries").

### 6.4 Events and cross-seed commands

A seed never calls another seed's handler (Eidovra REQ-ARCH-169). Cross-seed behaviour has exactly three mechanisms,
each checked differently:

| Mechanism | When | Atomic | Checked |
|---|---|---|---|
| **Mount** | the seed's commands operate on data another seed owns | yes, one handler | hook types and laws (§5.3) |
| **Hook** | the host must do something in the middle of the seed's own logic (the palette's index remap; a pre-save transform) | yes | hook types and laws |
| **Reaction** | something should follow an event, and order relative to the emitter's own work does not matter | yes: reactions run inside the same `step`, and any failure fails the whole step | per combination: the reaction table's target commands exist and payload adaptors type-check; the reaction graph is acyclic; depth bound |

A reaction is an assembly entry `on <seed>.<event> => <namespace>.<verb> (adaptor)`, where the adaptor is a pure
function from the event payload to the command payload. Reactions replace Eidovra's post-transition steps (transition.md
§2.5) and tick subscribers where the behaviour is a response to an event; a step that must run after every command
(Eidovra's `edit.reconcile`) is a service (§9) with its order fixed by name, as Eidovra fixes it.

**Outgoing events** (MCP subscribers, automation) are `Emit` effects, not reactions.

### 6.5 The chassis effect vocabulary

A closed `adt`, `chassis.Effect`, chosen as the general part of Eidovra's `Effect` (contracts §5) and mapped to host
authority:

| Constructor | Expects a result | Host authority it needs (`Noema/Authority/Host.lean`) |
|---|---|---|
| `Store (StoreReq)`: read, write, list a key under the app's data root | yes | `host.file.read`, `host.file.write`, `host.file.list` with a path root (WG-6426) |
| `WriteFiles (FileWriteReq)`: export outside the store | yes | `host.file.write` under an operator- or picker-granted root |
| `PickFile (PickReq)`: open or save dialog | yes | none exists: proposed kind (§14, K3) |
| `Clipboard (ClipReq)` | read only | none exists: proposed kind (K3) |
| `Job (JobReq)`: run a pure job function by `DefId`, in resumable steps | yes | none: pure (Eidovra contracts §14) |
| `CancelJob`, `Timer (WakeAt | Cancel)` | no | none (runtime-internal) |
| `Notify`, `Emit (event)`, `Log (record)` | no | `host.stream.write` for `Log`; `Notify` proposed (K3) |
| `Gpu (GpuReq)` | yes | `host.gpu.*` (WG-6309) |
| `OpenExternal` | no | proposed (K3) |

An application domain adds no constructors. Eidovra-specific requests live inside the general ones: a canonical render
is a `Job`; a viewport submission is `Gpu`. Results re-enter as `EffectResult` commands with an `EffectId` derived from
`(actor, command id, index)` (Eidovra effects-jobs.md §2), so correlation is deterministic. The in-flight table that
correlates them is chassis state (§9.4), generated, not written per seed.

---

## 7. Undo and history

**The history service** is the capability `seed.history`, required by every seed that has `document`-class commands.

* **What is recorded.** For a step whose command class is `Edit` or `Txn` (from the manifest), the service stores the
  previous value of the **document-class slices the step wrote**, keyed by a key the assembly chooses (the document
  id, or `(document, branch)` as Eidovra `history-undo.md` H4 requires). Because the write set is a typing fact (§5.2),
  "which slices to snapshot" is known statically per command; `NoEntry` commands write no `document` slice by
  construction (a `NoEntry` command whose `Writes` contains a `document` slice is refused statically, which turns
  Eidovra's "a command that changes project content and is `NoEntry` is an error in the class table" into a check).
* **Undo restores, it never replays** (Eidovra H1). `history.undo {key}` replaces the slice values with the stored ones
  and moves the cursor; session, preference and ui slices are untouched (H6) because they are never recorded.
* **Representation.** Snapshots of immutable values share structure (`Lib.Map` subtrees are shared between versions),
  so a stack of N entries costs the changed paths, not N copies. When the document seed persists into a
  content-addressed store, the entry can hold the revision id instead of the value (Eidovra's revision mode, contracts
  §15); the claim is the same.
* **Claims** (proved once, generic in the slice type):
  `undo_after_do`: for every state `s` and command `c` of class `Edit` that succeeds, `undo (step s c)` equals `s` on
  every `document` slice of the key and on nothing else changes except the history slice and the session cursor;
  `redo_after_undo`: `redo (undo s') = s'` on the same slices. These are `obsEq` propositions over the generated types,
  discharged by a Lean proof of the generator (one `leanTerm` per assembly applies it).
* **Mounted commands** are recorded under the host slice's class: `palette.move` on a document is an `Edit` on that
  document, one entry, restoring palette and cels together (Eidovra `raster/palette.md` "undo restores the previous
  palette and cels exactly").
* **Gestures.** A drag or stroke produces many inputs. They update a `session`-class preview (or the view's transient
  state, Eidovra ADR-0956 "gestures are transient until release") and the release issues one `Edit` command. The chassis
  provides this as a pattern in `seed.gesture` (a session slice holding the gesture in progress and a commit verb), so
  history is never flooded and the preview is never undoable.
* **Non-linear undo, limits.** Stack limit and linear or non-linear mode are settings of the history seed (Eidovra
  `UNDO_LIMIT_DEFAULT = 100`, range 1 to 1000).

---

## 8. Persistence and schema migration across seeds

### 8.1 What is written

Each persisted slice is written as a **slice record**:

```
chassis.SliceRecord = SliceRecord (seed : str) (slice : str) (schema : u32) (body : bytes)   -- body = DataVal encoding of the slice type
```

A document file is a list of slice records of the `document` class for that document (one per seed that keeps
per-document data: the domain seed's document body, the palette library if a library seed is present, ...); the
preference file is the list of `preference`-class records. Records are keyed by **seed and slice name, not by
assembly**, so a file written by one application opens in another that contains the same seeds (the settings file of
example 2 and a future app share every record of `seed.settings`). The encoding is Noema's canonical value encoding
(`ValueDecl`), which is deterministic and typed; the emitted Rust uses the same byte layout, checked by agreement.

Persistence is a capability, not magic: `seed.documents` issues `Store` effects from `document.save`, `document.open`
and autosave, and decodes records in the `EffectResult` handler. A seed with no persisted slices does nothing.

### 8.2 Migration

* **Per slice, per seed.** Each persisted slice carries a schema version and a chain of closed migrations
  `V(i) -[]-> V(i+1)`, the exact rule `Deploy.migrate` already enforces for a machine's state: a changed state type
  without a migration is refused (`stateTypeChanged`), a migration must type-check with no effects, and its result must
  satisfy the new invariants. Eidovra's PER rule (decode with the old schema, transform purely, encode with the new,
  `persistence/migration.md` §2) is this, per slice.
* **Across seeds in one file.** Records migrate independently; a cross-seed migration (data moving from one seed's
  slice to another's) is an assembly-level migration `List SliceRecord -[]-> List SliceRecord` declared with the
  assembly version that needs it, and it runs after the per-slice chains. It is the only kind that needs the assembly.
* **Seeds added or removed.** A record for a seed the file lacks starts at the seed's `init`. A record for a seed the
  application lacks is kept verbatim and written back unchanged (round-trip without loss, in the spirit of VISION's
  "ingesting loses nothing"), unless the assembly declares the seed `dropped`, which is a visible one-way decision.
* **Unknown future versions** are refused with the found and known versions (Eidovra `err:store.unsupported_format`).
* **Live upgrade.** Moving a running application to a new assembly revision is `Deploy.activate` on the composite
  state: hot reload when `app.State` is unchanged, or the composed migration (the product of the per-slice migrations,
  a closed function generated with the assembly) when it changed. `activate_atomic` and `rollback_restores` then hold
  for applications as they hold for machines today.

---

## 9. Chassis services

A **service** is a capability seed that every assembly includes through the base assembly `seed.chassis-base`, with a
fixed position in the dispatcher (§6.2). Services are seeds like any other (manifests, slices, claims); only their
position is special.

### 9.1 Settings

`seed.settings` owns a `preference` slice (user scope) and a `session` slice (session scope); project-scoped settings
live in the document seed's records. The **settings schema** of an assembly is the union of every seed's
`provides.settings`: key (prefixed by the seed name), type, default, range check (a pure `Ty -[]-> bool`), scope,
label and group for the generated UI.

* Commands: `settings.set {key, value}` (validated against the declared type and range; a wrong type or an
  out-of-range value is an error, never stored), `settings.reset {key}`, `settings.import`, `settings.export`.
* Reading: a seed that declares a setting gets a generated typed accessor `setting_<key> : Reads -[]-> τ` in its
  `Reads`; it never sees the settings map. The default applies when the key is absent, so adding a setting needs no
  migration of the preference file.
* The settings panel is generated from the schema (one form, grouped by seed and group, each control chosen by type and
  range), which is what makes a settings-heavy app cheap (§16).
* Claim: `get k (set k v s) = v` when `check k v`; `set` on one key leaves every other key unchanged.

### 9.2 Permissions (two levels)

* **Host authority** (what the process may do to the machine): the assembly's requested authority is the union of its
  seeds' `authority` templates, instantiated; the build embeds it as the authority manifest (`manifestOf`,
  `AuthorityManifest`), and the operator grants at start (`--allow-read`, `--allow-write`, WG-6427). The runtime
  executes each chassis effect by performing `host.*` requests decided by `Authority.authorize` on the effective
  authority. No seed can construct a grant (SPEC §6).
* **Effect egress** (what this app may ask its runtime for): a `CmdSchemaDecl` generated from the chassis effect
  vocabulary and a `Gate.Policy` generated from the union of the seeds' `effects` declarations; step 7 of the dispatcher
  is `Gate.filter`, so an effect outside the declarations is denied before anything runs (`default_deny`,
  `filter_eq_allow_iff`). Today a schema field is only `int`, `str` or `path`; §14 K4 covers structured payloads.
* **Actor permissions** (what a human, an agent session or a CLI run may do inside the app, Eidovra SEC): `seed.permissions`
  owns a `session` slice of grants per actor over namespaces and verbs, generated from the command table, default deny
  for agent actors, and provides `authorize` and `authorize_query`, the guard of step 1. The reserved `system` actor
  (effect results, ticks) is the runtime's alone (Eidovra ADR-0118).

### 9.3 Diagnostics

`seed.diag` owns a bounded `session` ring of records (Eidovra `DiagRing`), commands `diag.*`, and the `Log` effect. The
dispatcher appends a record for every rejected step (code, path, actor, command id) and every effect failure. Errors
are typed per seed (`provides.commands[i].error` is an `adt`); the chassis error shape (code, message, path, details,
Eidovra contracts §16) is generated from the constructor names, so "every command lists its errors" is the type of the
handler.

### 9.4 Clock, timers, jobs, in-flight effects

Also services: the wake (minimum over timers and each seed's optional `next_wake : Reads -[]-> Option Timestamp`,
Eidovra `WAKE_SOURCES`), tick dispatch to seeds that declare `on_tick` (Eidovra `TICK_SUBSCRIBERS`, in name order), the
job table and the in-flight effect table (Eidovra state-model S3, S4). They are written once, in the chassis, and no
application seed writes them.

---

## 10. UI composition

* **View model.** `view : S -> Transient -[]-> View C` returns WG-6583's typed view model (layout, menus, numeric
  fields, canvas). A seed's panel is `panel : Reads -> Slices -> Transient -[]-> View SeedCmd`; the generated view maps
  it into `View C` with the namespace constructor (Elm's `Html.map`), so a panel can only emit its own seed's commands.
  Eidovra's rule "panels never get private command namespaces: a panel that edits layers issues `layer.*` commands"
  (contracts §9.1) holds by typing.
* **Docking.** `seed.dock` owns a `ui` slice (dock tree, persisted as a preference) and renders the panels of the
  assembly by panel id; its presets are an assembly parameter (Eidovra `workspaces-presets.md`). The panel registry is
  the list of `provides.panels` of the assembly (unique ids per combination).
* **Menus and the command palette** are generated from the command table plus per-seed labels and enable predicates
  (`Reads -[]-> bool`), as Eidovra `view-models.md` §3 derives `MenuContext`.
* **Transient state** (text being typed, a drag in progress) is the boundary's, passed in as plain data and never
  stored (Eidovra view-models rule 2.2); gestures commit through `seed.gesture` (§7).
* **Checks.** Each panel passes the WG-6583 accessibility check statically (every interactive widget labelled); the
  assembly's generated view is checked again because placement can hide labels (a tab strip).
* **Cost.** A panel's view is a pure function of its reads and slices, so the runtime memoises it on their content ids
  (the same reuse argument as `Incr.Dirty`: reuse only when every input is unchanged).

---

## 11. Concurrency

* **One writer per application instance.** `step` is applied serially by the runtime to one state value. There are no
  threads, locks or shared mutable state in application code (BRIEF's hardware-congruency law). The order of envelopes,
  including effect results in completion order, is recorded in the replay log, so a live run is nondeterministic only in
  arrival order and that order is data.
* **Parallel work is pure jobs.** Expensive pure functions run as `Job` effects in resumable steps (Eidovra contracts
  §14), on a thread pool natively or Web Workers in the browser; inside them, data-parallel placement is the compiler's
  (BRIEF). A job's input is a value (an immutable snapshot), so it can never race with later edits.
* **Stale results.** A job that writes back carries its base (Eidovra `BaseRevision`); the receiving handler checks the
  base and either applies, rebases by a seed-declared pure function, or rejects with a diagnostic. This is optimistic
  concurrency in data, not a lock.
* **Several actors** (a human and agent sessions) share one state and are serialised; selection and branch bindings
  are keyed by actor (Eidovra R10.1, R4.2) so they do not disturb one another.
* **Several replicas** (two processes or machines) never share a state value. They diverge on branches and merge
  documents through a seed-provided `merge3 : Doc -> Doc -> Doc -[]-> Result Conflicts Doc` with its laws (merge of
  identical sides is identity; one-sided change is taken), the application-data analogue of `Merge.ThreeWay`. A seed
  without `merge3` makes its documents unmergeable, which the manifest states.
* **Effects run in list order** by default; a seed may declare two of its effect kinds independent, and only then may
  the runtime overlap them (Eidovra contracts §5).

---

## 12. Versioning of seeds and of combinations

### 12.1 Seeds

* A seed version is the content id of its manifest plus the closure of its objects (`Hash.contentIdOf`, the snapshot
  id machinery). There are no version-number ranges: an assembly pins exact content ids, so "the same seed" is a
  checkable equality, not a promise.
* The **interface hash** (§4) separates two kinds of change. Same interface, new bodies: per-combination checks that
  depend only on the interface are reused; the seed's own claims are re-verified at its commit (a `Txn` that changes a
  handler's behaviour carries an `equivalence` obligation or names the handler in `authorizedChanges`, which is how
  `Noema.Txn` already treats behavioural change). New interface: every assembly that pins the seed must be re-checked
  before it moves to the new version.
* **Generalising a seed out of an app.** A seed starts as app code (`eid.*`). When a second app needs it, it is
  generalised (concrete types become type parameters, constants become parameters) and published as `seed.*`; the first
  app re-pins it, and the change must preserve the first app's behaviour: the old and new composite `step` are
  observationally equal (`obsEq`), discharged as a transaction obligation. That obligation is what makes "we built it
  before" checkable when a seed is born.

### 12.2 Combinations

An assembly is a `value` object `chassis.Assembly` under `app.<name>.`: pinned seeds with parameter values, bindings
(requires to provides), mounts, reactions, panels and presets, the persistence map (which slices go in which file) and
cross-seed migrations. Its version is its content id. The generated objects (`app.<A>.State`, `.Command`, `.step`,
`.query`, `.view`, the gate policy, the authority manifest) are derived: committed with the assembly and checked to be
exactly the generator's output (recompute and compare, the certificate pattern of `Incr.Dirty`), never hand-edited.

### 12.3 Usage evidence

Each seed's manifest accumulates usage records: the assembly content ids that pinned this exact seed version and passed
their per-combination checks. "Proven reusable" (the owner's second-app rule) is then a query: at least two assemblies
with different domain seeds.

---

## 13. Checked statically versus re-checked per combination

| Check | Once per seed version (at its commit) | Per combination (at the assembly's commit) |
|---|---|---|
| Manifest well-formed: names, prefixes, namespaces carry the seed name, one slice per class | yes | — |
| Handlers, queries, panels, migrations, laws type-check against declared types, with the empty effect row | yes (kernel `Check`) | — |
| Write set and read set of each handler | yes, by its type | — |
| Effects a handler can return ⊆ declared | yes, by the injection's type | — |
| `NoEntry` commands write no `document` slice | yes | — |
| Migration chain total from every supported version | yes | cross-seed migrations only |
| Setting defaults in range; error types listed | yes | — |
| Panel accessibility | yes | yes (placement) |
| Seed claims under their requires-laws | yes (evidence, `clamp`) | instantiated claim re-discharged by applying the seed-level proof: one `leanTerm` |
| Every `requires` bound, types match | — | yes: the generated wiring type-checks |
| Namespaces, panel ids, setting keys, event names disjoint | — | yes (impossible by construction when prefixed) |
| Hook laws for hand-written hooks | — | yes: evidence per binding (`decide` or `bounded` for finite cases, `leanTerm` otherwise) |
| Hook laws for generated lenses | proved once about the generator | nothing to do |
| Reaction graph acyclic, depth bounded, adaptors type-check | — | yes |
| Generated objects equal the generator's output | — | yes (recompute and compare) |
| Authority: union of templates; effective authority; gate policy | — | yes (`effective`, `effective_sound`, `filter`) |
| Persistence: every persisted slice has a place; migration from the previous assembly's persisted schema exists | — | yes (`Deploy.migrate` rule) |
| Cross-slice invariants of the assembly | — | stated per combination; runtime-enforced (`runtimeEnforced`) or proved |
| Target agreement of the emitted code | — | per build (WG-6288 harness), not per combination |

A seed upgrade with an unchanged interface hash re-runs the left column for the seed and, on the right, only the hook
laws whose statements mention changed bodies (none, when the seed's hooks are unchanged) and the generator comparison.

---

## 14. Kernel additions (owner proposals) versus library

Everything in this note can start as library code: chassis types and checks as pure Lean in a contract module (the
precedent is `Noema.Layer2.Contract`, a core contract checked by the audit), the wiring generator as pure Lean whose
output is a proposal (`Noema.Meta.Propose`), and seeds as store content authored per WG-6584. Four kernel additions
would remove a convention; each is proposed, none is required for the first increment.

| | Proposal | What it removes | Cost and risk |
|---|---|---|---|
| **K1** | A new object kind `SemObject.app (AppDecl)`: state type, init, a `step` of type `S -> Env -[]-> Result Err (S × List E)`, query, view, invariants. `Deploy` and `Semantics.Machine` generalised to it. A new constructor, so existing `MachineDecl` content ids are kept. | Without it an app is a `MachineDecl` only through an **outbox convention** (the effect list stored in the state and drained by the runtime; typed errors folded into `fail` strings, which loses `RejectReason` structure). With it, `activate_atomic`, `rollback_restores`, `accepted_invariants` hold for applications directly. | One-way change to the object model and canonical encoding (new tag). Theorems of `Noema.Deploy` and `Semantics.Machine` to be restated for the new kind. |
| **K2** | Object kinds `seed` and `assembly` checked by the commit pipeline (as `cmdschema` is checked today). | Without it, manifests are `value` objects and their checks run in a shell command and the audit; a transaction can commit a manifest that does not check. | One-way. Adds the chassis vocabulary to the kernel; argues against "the core stays general" unless the manifest is general enough to describe any application. |
| **K3** | Host kinds for the file picker (a powerbox: a user choice in the trusted runtime yields a one-shot path capability), clipboard read and write, notifications, open-external. New `Authority.Kind` constructors after the existing codes. | Without them `PickFile`, `Clipboard`, `Notify` and `OpenExternal` are effects the runtime executes outside `Authority.authorize`, trusted by declaration. | The powerbox is a change to the authority model: SPEC §6 says programs cannot construct grants; with a powerbox a grant is made by the *user* through the runtime, never by the program. Needs the owner's ruling. |
| **K4** | `cmdschema` fields of any closed `Ty` (through `DataVal`), with gate constraints on scalar fields only. | Without it the effect-egress schema flattens structured effects into `int`, `str`, `path` fields; constraints on nested data are impossible. | Changes `CmdSchemaDecl`, `Gate.filter` and the C mirror `ffi/gate`; `filter_eq_allow_iff` restated. |

**Not proposed.** Records with named fields, row polymorphism and type classes would make composition terser, but the
generator produces positional products and sums that the existing kernel types, and its laws are proved once; adding
them is a large kernel change for ergonomics only. Mutable state or effect handlers in the kernel are not needed: the
MVU model keeps the application pure and the runtime does the effects.

**Library (chassis package and seed library):** `chassis.Envelope`, `chassis.Effect`, `chassis.Manifest`,
`chassis.Assembly`, `chassis.SliceRecord`; the wiring generator and its Lean theorems (lens laws, history claims,
product migration); the manifest and assembly checks; the runtime contract for WG-6581; the seeds themselves.

---

## 15. Example 1: an Eidovra slice

Scope (ADR-0015 build order item 2, WG-6579): the raster palette, one sprite command, a palette panel, and persistence
of the document. Seeds used: `seed.chassis-base` (permissions, diag, settings, clock), `seed.documents`, `seed.history`,
`seed.dock`, `seed.palette`, and one domain seed written for Eidovra, `eid.sprite`.

### 15.1 The domain seed (Eidovra-specific, written by the agent)

```
type eid.Sprite = Sprite (name : str) (w : u16) (h : u16) (mode : eid.ColorMode) (palette : pal.Palette)
                         (cels : seed.map.Map eid.CelKey bytes)
type eid.Doc    = Doc (sprites : seed.map.Map eid.SpriteId eid.Sprite) (counter : u64)
type eid.PalTarget = SpritePalette (sprite : eid.SpriteId)

seed eid.sprite : capability
  provides
    types    eid.Doc, eid.Sprite, eid.PalTarget, eid.SpriteErr
    mount commands on (doc : documents.Doc eid.Doc)
      sprite.create { document : DocId, name : str, w : u16, h : u16, mode : eid.ColorMode }
                    writes host   undo Edit   errors eid.SpriteErr   effects Emit
    queries  sprite.get { document : DocId, sprite : eid.SpriteId } -> eid.Sprite
    panels   sprite.canvas  reads (selected : Option eid.SpriteId)
  claims     C-create: sprite.create adds exactly one sprite, with the default palette of its mode
  evidence   C-create: bounded (sizes 1x1, 64x64, 65535x1; each mode)
```

`sprite.create`'s handler is the RAS/ASE semantics of `cmd:sprite.create` (one frame, one layer, default palette of
the colour mode): a pure function `eid.Doc -> SpriteCreate -[]-> Result eid.SpriteErr (eid.Doc × List eid.sprite.Effect)`.

### 15.2 The palette seed (reusable, extracted from RAS)

```
seed palette : primitive + capability
  params   T : type                                        -- what a palette command addresses
  provides
    types     pal.Rgba8, pal.Entry, pal.Palette, pal.IndexMap, pal.Err
    functions pal.apply_move, pal.apply_edit, pal.identity, pal.remap_bytes, pal.nearest
    mount commands on (H : type)
      palette.move { target : T, from : u16, to : u16 }               writes host  undo host  errors pal.Err  effects Emit
      palette.edit { target : T, index : u16, rgba : pal.Rgba8 }      writes host  undo host  errors pal.Err  effects Emit
    queries   palette.get { target : T } -> pal.Palette
    events    palette.remapped { target : T, map : pal.IndexMap }
    panels    palette.panel  reads (target : Option T)
    settings  palette.swatch_size : u8 = 16, range 8..64, scope user
  requires
    hook locate : H -> T -[]-> Option pal.Palette
    hook store  : H -> T -> pal.Palette -> pal.IndexMap -[]-> Result pal.Err H     laws L1 L2 L3 (§5.3)
    read target : Option T
  effects   Emit
  authority none
  claims    P1 move then move back is the identity on H (under L1, L2)
            P2 move preserves the colour every dependant pixel shows (under L3)
            P3 edit never changes an index (indices do not move, raster/palette.md §8.2)
  evidence  P1..P3: leanTerm, generic in H and T (one Lean theorem per claim, applied per combination)
```

The handler of `palette.move` is three lines of logic: `locate` the palette, compute `(p', m) = pal.apply_move p from
to` (the index-preserving rules of `raster/palette.md` §8.1), call `store h t p' m`, emit `palette.remapped`.
Everything Eidovra-specific about *which data uses indices* is behind `store`.

### 15.3 The assembly: the wiring the agent writes

```
assembly app.eidovra-slice
  base     seed.chassis-base                                       -- permissions, diag, settings, clock: no wiring
  seed     documents  { D := eid.Doc, empty := eid.doc_empty, ext := "eidovra", codec := derived }
  seed     history    { over := documents.doc, key := documents.DocId }
  seed     eid.sprite mount documents.doc
  seed     palette    { T := eid.PalTarget } mount documents.doc
             locate := eid.pal_locate
             store  := eid.pal_store
             target := eid.selected_palette                          -- from the sprite selection in documents' session slice
  seed     dock       { preset := H( Tabs[palette.panel] 260, Tabs[sprite.canvas] * ) }
  actors   human: all;  agent: palette.*, sprite.*, document.save, history.*
  persist  document: documents.doc, history.none;   preference: settings, dock
```

and the two hooks, the only logic the agent writes beyond the domain seed:

```
def eid.pal_locate (d : eid.Doc) (t : eid.PalTarget) : Option pal.Palette :=
  (seed.map.find? d.sprites t.sprite).map (·.palette)

def eid.pal_store (d : eid.Doc) (t : eid.PalTarget) (p : pal.Palette) (m : pal.IndexMap) : Result pal.Err eid.Doc :=
  match seed.map.find? d.sprites t.sprite with
  | none   => err pal.Err.target_not_found
  | some s =>
    let cels' := if s.mode = Indexed then seed.map.mapValues (pal.remap_bytes m) s.cels else s.cels
    ok { d with sprites := seed.map.insert d.sprites t.sprite { s with palette := p, cels := cels' } }
```

plus evidence for L1 to L3 on `eid.pal_store`: L1 and L2 follow from `find_insert_self` and the identity map leaving
bytes unchanged (`leanTerm`); L3 is `pal.remap_bytes`'s own lemma (provided by the palette seed) applied to every cel
(`leanTerm`). In this slice the Eidovra rule that pixel overrides of render bindings are also remapped (EDIT,
`raster/palette.md` §8.4) is absent because the slice has no bindings; when EDIT arrives, `eid.pal_store` gains one
call (`remap_pixel_payloads`) and L3's evidence is re-discharged. That is exactly the per-combination re-check of §13.

**Count of what the agent writes:** the domain seed (types, one handler, one panel, one claim with bounded evidence),
two hooks (about 12 lines), one assembly listing (about 12 entries), three hook-law evidence objects. Everything else
(state product, command sum, dispatcher, query, view placement, menus, MCP tools, CLI verbs, settings form, gate policy,
authority manifest, codec, migrations, undo) is generated or provided.

### 15.4 One command, end to end

A click on the palette panel's "move entry 3 to 1" control:

1. The panel's view emitted `palette.move {target = SpritePalette s, from = 3, to = 1}`, mapped by the generated view
   into `Command.Palette (...)`; the runtime wraps it in an envelope (human actor, next command id).
2. `step`: `authorize` (permissions grants the human actor `palette.*`); envelope validation; no precondition.
3. Dispatch: `Palette c` → mount point `documents.doc(c.document)` gives `d : eid.Doc` → palette handler: `locate d t =
   some p`; `apply_move p 3 1 = (p', m)` where `m` maps old index 0 to 0, 1 to 2, 2 to 3, 3 to 1 and every other index to itself; `eid.pal_store d t p' m = ok d'`
   (cels remapped); returns `d'` and `[Emit palette.remapped]`. The mount writes `d'` into the documents slice.
4. No reactions in this assembly.
5. Services: the command class is `Edit` on host `documents.doc`: history pushes `(docId, d)`; diag records nothing.
6. Egress: `Emit` is declared by `palette`; `Gate.filter` allows it.
7. Finalise: wake unchanged; epoch + 1; invariants hold (palette length 1 to 256, INV-RAS-020, stated by the palette seed
   as a slice-independent invariant on `pal.Palette`, checked here on the document).
8. The runtime delivers `Emit` to MCP subscribers; the view is recomputed; the palette panel's memo misses (its
   inputs changed), the canvas panel's memo misses too (cels changed): both redraw.

`history.undo {key = docId}` restores `d` exactly: palette and cels together, one entry.

### 15.5 Persistence, end to end

* `document.save {document}`: the documents seed encodes the slice record
  `SliceRecord "eid.sprite" "doc" 1 (encode eid.Doc d)` (the domain seed owns the document body type, the documents seed
  owns the file) and returns `Store (Write key bytes)`; the runtime performs `host.file.write` under the data root the
  operator granted; the result re-enters as `EffectResult`; the documents seed marks the document saved.
* Opening: `PickFile` (the K3 powerbox, or an operator-granted root until K3 lands) → `Store (Read ...)` →
  `EffectResult` → decode by record: `eid.sprite` record at schema 1 → `eid.Doc`. A file from a later Eidovra release
  with schema 2 (say, `pixel_ratio` added to `eid.Sprite`) is refused with the found and known versions; a file at
  schema 1 opened by a release at schema 2 runs `eid.migrate_1_2 : eid.Doc1 -[]-> eid.Doc2` (adds `pixel_ratio = 1x1`),
  declared in `eid.sprite`'s manifest and typed by the checker at the seed's commit.

---

## 16. Example 2: a settings-heavy text editor from the same seeds

A plain-text and Markdown editor with many settings: font family and size, tab width, soft wrap, ruler column, show
whitespace, line endings, trim trailing whitespace on save, insert final newline, autosave interval, theme palette,
recent-files count, default extension, spell-check language, encoding. Seeds: `seed.chassis-base`, `seed.documents`,
`seed.history`, `seed.dock`, `seed.import-export`, `seed.palette` (for the theme colours), and one new domain seed,
`txt.buffer`. Every shared seed is pinned at **the same content id** as in example 1.

### 16.1 The domain seed

```
type txt.Doc = Doc (lines : array str) (ending : txt.Ending)
seed txt.buffer : capability
  provides
    types    txt.Doc, txt.Pos, txt.Range, txt.Err
    functions txt.trim_trailing, txt.ensure_final_newline
    mount commands on (doc : documents.Doc txt.Doc)
      text.insert  { document : DocId, at : txt.Pos, s : str }        writes host undo Edit errors txt.Err
      text.delete  { document : DocId, range : txt.Range }            writes host undo Edit errors txt.Err
      text.replace { document : DocId, find : str, with : str }       writes host undo Edit errors txt.Err
    panels   text.editor  reads (font, size, tab, wrap, ruler, whitespace, theme : pal.Palette)
    settings text.tab_width : u8 = 4, 1..16; text.wrap : bool = true; text.ruler : u16 = 80, 0..400;
             text.show_whitespace : bool = false; text.trim_on_save : bool = false; text.final_newline : bool = true;
             text.font : str = "monospace"; text.size : u8 = 13, 6..72; text.ending : txt.Ending = LF; ...
  claims     T1 insert then delete of the inserted range is the identity
  evidence   T1: leanTerm (over the rope primitive, seed.text)
```

### 16.2 The assembly: the wiring the agent writes

```
assembly app.text-editor
  base     seed.chassis-base
  seed     documents     { D := txt.Doc, empty := txt.doc_empty, ext := "txt", codec := derived,
                           before_save := txt.save_transform }                      -- a hook, not a reaction (§17.2)
  seed     history       { over := documents.doc, key := documents.DocId }
  seed     txt.buffer    mount documents.doc
  seed     import-export { formats := [txt.plain, txt.markdown], into := documents }
  seed     palette       { T := unit } mount settings.value "theme.palette"
             locate := settings.palette_locate                                       -- generated by seed.settings
             store  := settings.palette_store                                        -- generated: identity remap, nothing indexed
             target := const (some ())
  seed     dock          { preset := H( Tabs[documents.files] 220, Tabs[text.editor] *, Tabs[settings.panel, palette.panel] 320 ) }
  actors   human: all;  agent: text.*, document.*, settings.set
  persist  document: documents.doc;   preference: settings, dock, documents.recent

def txt.save_transform (r : Reads) (d : txt.Doc) : txt.Doc :=
  let d := if r.setting_text_trim_on_save then txt.trim_trailing d else d
  if r.setting_text_final_newline then txt.ensure_final_newline d else d
```

What is new relative to example 1: the domain seed, one hook (`txt.save_transform`, four lines, its law: the result
is a valid `txt.Doc`, which is its type), the assembly listing, and the import-export format list (two format
descriptors the domain seed provides: a decoder `bytes -[]-> Result txt.Err txt.Doc` and an encoder, each with a
round-trip claim). The palette seed is reused on a host that has no indexed data: `settings.palette_store` passes the
identity remap through, so L3 holds vacuously (`decide`: the host has no dependants), and P1 to P3 are re-discharged by
the same generic proofs as in example 1. The settings panel for fifteen settings is **generated** from the schema; the
agent writes no settings UI and no settings persistence.

### 16.3 What the second app proves

| Seed | Example 1 | Example 2 | Per-combination work in example 2 |
|---|---|---|---|
| `seed.documents` | D := `eid.Doc` | D := `txt.Doc`, plus `before_save` | typing of the instantiation; generated lens laws need nothing |
| `seed.history` | over documents | over documents | nothing beyond the generator comparison; `undo_after_do` applied |
| `seed.palette` | mounted on sprites, cels remapped | mounted on a setting, nothing remapped | L1 to L3 evidence for the new hooks (generated by settings: proved once) |
| `seed.dock`, `seed.chassis-base` | preset | preset | nothing |
| `seed.import-export` | absent | formats | format round-trip claims belong to the formats' seed |

After example 2 commits, `seed.documents`, `seed.history`, `seed.palette`, `seed.dock` and `seed.chassis-base` each have
two usage records with different domain seeds: reusable by the owner's rule (§12.3).

---

## 17. Where the model strains

1. **Data that two seeds both need to write.** The single-writer rule forces every shared datum to have one owner.
   The palette lives inside the sprite, so palette commands must be mounted and the host must supply a remapping
   `store`. When three seeds touch one datum (palette, cels, EDIT's pixel overrides), the hook grows and its law
   evidence must be redone each time a writer is added. This is the price of checkability; the alternative (shared
   mutable regions) breaks BRIEF's laws. Mitigation: hooks compose (a host `store` is a sequence of per-dependant
   remaps, each with its own lemma), so evidence is per dependant, not per combination of dependants.
2. **Ordering-sensitive cross-seed behaviour.** Reactions run after the emitter's handler, so "trim whitespace before
   the save bytes are computed" cannot be a reaction on `document.saving`; it must be a hook on the documents seed
   (§16.2). Each such need adds a hook parameter to a reusable seed, and a seed with many hooks is a framework, not a
   brick. Rule proposed: a hook is added to a seed only when two assemblies need it.
3. **High-frequency input.** One command per pointer event would flood history, the replay log and the dispatcher.
   The gesture pattern (§7) solves it but requires every interactive seed to split preview from commit, which is
   discipline the manifest can state (`gesture` commands are `NoEntry` and write only `session` slices) but cannot
   design for the seed author.
4. **The size of the generated sums and the cost of `step`.** Eidovra has about seventy namespaces and a large
   `SessionState`. Every step rebuilds the product (one constructor application) and dispatches by `case` (one jump).
   The real cost is memory: unchanged slices must be shared, not copied, and in-place update must happen where a value
   is uniquely owned. That is the backend's job (the in-place reuse that `Noema.Lib.Text`'s rope already relies on, and
   `Parallel.Own`'s ownership rule), and it must be measured on Eidovra's reference workloads, not assumed.
5. **Asynchronous flows become state machines.** Open a file: `PickFile` → result → `Store Read` → result → decode →
   migrate → insert. Each hop is a command and an in-flight entry; the seed's handler is a small state machine in its
   session slice. The chassis generates the in-flight table and correlation, but the protocol is still spelled out per
   seed. Structured tasks or actors with ordering in their types (BRIEF; the actor model of WG-6291) would express this
   as one sequential program; the MVU stance does not, and this is its main ergonomic cost.
6. **Typed rejections in a `MachineDecl`.** Until K1, an application deployed as a `MachineDecl` carries its effects in
   an outbox and its typed errors as `fail` messages. The generator hides it, but `Deploy`'s theorems then speak about
   the outbox state, not the application's.
7. **Views over large states.** Recomputing views each frame is correct by construction and slow without memoisation;
   memoisation keyed by content id needs cheap content ids of slices, which the runtime must maintain incrementally.

---

## 18. Fit with Eidovra's specification architecture

| Eidovra (spec) | Chassis |
|---|---|
| `AppState` with four layers; "adding a field requires an ADR" (state-model §1) | generated product of slices; a new slice is a new assembly version, checked by the migration rule |
| `transition` and its algorithm (transition.md §2) | the generated dispatcher (§6.2), same steps |
| `Command` enum, mapping rule, registry check (commands.md §1) | generated sum from manifests; the registry check is the generator comparison |
| Namespace and type ownership (contracts §9) | manifest `provides`; enforced by typing |
| Owner functions (transition.md §2.2) | `provides.functions` |
| `POST_TRANSITION_STEPS`, `TICK_SUBSCRIBERS`, `WAKE_SOURCES` | services, `on_tick`, `next_wake` manifest entries, ordered by name |
| `Effect` enum and owners (contracts §5) | `chassis.Effect` plus per-seed effect types and injections |
| `authorize`, `authorize_effects` (transition.md §2.4) | permissions guard; `Gate.filter` egress over the generated policy |
| Undo classes and revisions (history-undo.md) | history service with classes in the manifest |
| Migration chain (migration.md §2) | per-slice migrations under the `Deploy.migrate` rule |
| Pure view functions (view-models.md §1) | generated view from panel views |
| Receipts as `Emit(DomainEvent::Receipt)` (commands.md §4.2) | events; receipts are an event per namespace |

The fit is close because Eidovra was designed as a functional core; the main change to the specification would be an
ADR that makes ARCH's hand-maintained tables (the `Command` enum, the `SessionState` field list, the registries) generated
from seed manifests, and that moves each subsystem's session fields into its seed's `session` slice. Eidovra's crate
graph (crate-graph.md) becomes the seed dependency graph; archlint's ownership rules become typing facts for the core
and remain lints only for the trusted runtime (as ADR-0015's "Consequences" already anticipates).

---

## 19. Decisions for the owner

1. **Where the chassis lives.** (a) A core contract module, like `Noema.Layer2.Contract`, with seeds as store content;
   (b) a plugin (`plugins/seeds`), with the core unaware of applications. Recommendation: (a) for the manifest types and
   checks, which are general to any application; seeds and the runtime contract outside the core.
2. **K1, an `app` object kind.** Adopt it, or keep applications as `MachineDecl`s with an outbox convention.
   Recommendation: start with the outbox, adopt K1 when Eidovra's first deployed slice needs `Deploy` theorems about
   the application rather than the outbox.
3. **K2, `seed` and `assembly` object kinds checked at commit.** Or `value` objects checked by a shell command and the
   audit. Recommendation: `value` objects first; K2 only if a manifest that does not check is ever committed.
4. **K3, host kinds for the picker, clipboard, notifications and open-external, including a powerbox.** The powerbox
   lets a user's choice create a grant, which SPEC §6 does not allow today. Needs a ruling either way.
5. **K4, structured `cmdschema` fields.** Or keep effect egress flat. Recommendation: defer until a constraint on a
   nested field is needed.
6. **Ownership rule.** Single writer per slice, with mounts, hooks and reactions as the only cross-seed paths (this
   note), or allow owner functions that write another seed's slice inside one handler (Eidovra's current
   `bake.raster_detach` pattern). Recommendation: single writer; Eidovra's owner-function cases become mounts.
7. **Undo model.** Exact restore by snapshot or revision (this note, Eidovra H1), or inverse commands. Recommendation:
   exact restore.
8. **Persistence keying.** Slice records keyed by seed and slice (files portable between applications that share
   seeds), or by assembly (simpler, not portable). Recommendation: by seed.
9. **Seed versioning.** Exact content-id pins with an interface hash (this note), or declared version ranges.
   Recommendation: exact pins.
10. **The reuse rule.** A seed is "reusable" when two assemblies with different domain seeds pinned the same version and
    passed their checks (usage records), and a hook is added to a seed only when two assemblies need it.
11. **Async flows.** Accept the MVU cost (protocols as state machines in session slices), or plan to host long flows
    as structured tasks or actors once WG-6291 defines them. Recommendation: MVU for the first assemblies; revisit with
    WG-6291's actor semantics.
12. **Eidovra's specification.** Whether Eidovra adopts the chassis by ADR (its ARCH tables become generated from
    manifests) for the WG-6579 slice, or the slice is authored first against the current specification and the chassis
    is extracted from it afterwards. Recommendation: author the WG-6579 slice through the chassis from the start, since
    the slice is small and its two capabilities (palette, documents) are the first reuse test.
