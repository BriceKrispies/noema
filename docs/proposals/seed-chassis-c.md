# Seed chassis, proposal C: the application is a store

Task-ID: WG-6611 (proposal round on the seed chassis; this is one of the competing notes, written without reading
the others). First consumer: Eidovra (WG-6579). Related: native authoring (WG-6584), the target contract and Rust
emitter (WG-6288, WG-6291), the typed UI view model (WG-6583), the trusted egui/wgpu runtime interface (WG-6581).

**Status and method.** Design note only. Nothing was built, run or tested. Every Noema name below was checked by
reading the cited file on master. Eidovra facts are cited from its specification (`spec/` of the Eidovra
repository), by file and section. Where this note proposes a change to the kernel, the evolution layer or Eidovra's
contracts, it says so and lists it among the owner decisions at the end; nothing here is decided by this note.

---

## 0. The proposal in one page

An application built with Noema is **one typed, content-addressed store of rows**, with the same algebra Noema uses
for its own program store: immutable snapshots, transactions made of `put`/`remove` operations, revisions on
branches, three-way merge per key, and incremental derivation by dependency. A **seed** is a named, versioned
package of Noema definitions that contributes to that store:

| A seed contributes | As | Checked by |
|---|---|---|
| **Schemas**: the tables it owns (key type, row type, lifetime class) and the event relations it publishes | `type` objects plus table entries in its manifest | kernel typing (`Check.checkSnapshot`) and the composition check |
| **Constraints** | `prop` objects (invariants over its tables, claims about its commands) | the transaction pipeline's obligations, with stated evidence |
| **Rules**: derived relations and queries | pure `defn` objects over a *view* (a record of the tables it declared it reads) | kernel typing: a rule cannot read a table its view type does not contain |
| **Commands** | pure `defn` objects `view → payload → Except Error Delta`, where `Delta` names only the seed's own tables | kernel typing: a command cannot write a table it does not own |
| **Reactors** | commands triggered by another seed's event relation, writing the reacting seed's own tables | the composition check (acyclic, stratified) |
| **Views** | pure `defn` objects `view → ui.Node`, the typed view model the trusted runtime renders | kernel typing; per-combination check that every relation the view reads exists |

Undo is a move of a branch head to an earlier revision. Persistence is the store itself, written out. Schema
migration is a transaction produced by a total, kernel-typed function from the old row type to the new one. Seeds
never call each other: they interact only by **reading** each other's public relations, **contributing rules** to
each other's open relations, and **reacting** to each other's event relations. Because writes are typed per owner,
"the combination slots together" reduces to a short list of decidable checks over manifests, and "it works because
we built it before" is the statement that a seed's claims were proven once against its own tables, which no other
seed can touch.

The rest of this note pushes that model through every area WG-6611 names, works the two examples, and ends with the
decisions the owner must make.

---

## 1. What already exists and is reused

### 1.1 Noema definitions this proposal builds on

| Need | Existing definition | Path |
|---|---|---|
| Immutable map from identity to object, with a reverse-dependency index, structural sharing between revisions | `Snapshot` (over `DepMap SemObject SemObject.deps`); `DepMap α deps` is already parametric in the value type and its dependency function | `Noema/Graph/Object.lean`, `Noema/Graph/DepMap.lean` |
| Every kind of semantic object | `SemObject` (`type`, `defn`, `machine`, `prop`, `evidence`, `resource`, `cmdschema`, `value`, ...) | `Noema/Graph/Object.lean` |
| Edits as data | `Op.put`, `Op.remove`, `applyOps`; the frame lemma `applyOps_get_untouched`; `diffOps` with `applyOps_diffOps` (the inverse of a change, used for rollbacks and merges) | `Noema/Txn/Op.lean` |
| Transactions with optimistic concurrency, roles and evidence | `Txn` (`base`, `ops`, `authorizedChanges`, `protectedContracts`, `evidence`, `draft`), `CommitPolicy`, `Role.prefixes`, `trustedNs`, `Rejection.conflict` | `Noema/Txn/Types.lean` |
| The commit pipeline | `problems`, `analyse`, `obligations`, `verify` (capped by `clamp`, `verify_no_upgrade`), `preview`, `gates`, `commit`, `commitOrKeep`, `commit_reject_unchanged` | `Noema/Txn/Pipeline.lean` |
| Revisions and branches | `Revision` (parents, snapshot, `snapId`, `cids` reused from the parent), `Store.commitRev`, `Store.Valid` | `Noema/Rev/Store.lean` |
| Moving a transaction to a new head | `Txn.rebase`, `rebaseClash` (refused only when a written identity changed since the base) | `Noema/Txn/Rebase.lean` |
| Merging branches | `Merge.mergeOne` (`mergeOne_comm`), `ConflictClass`, resolution of dependency conflicts by re-verification | `Noema/Merge/ThreeWay.lean` |
| Review before landing | `propose`, `approve`, `land` (`land_requires_approval`) | `Noema/Txn/Proposal.lean` |
| What a change affects | `Snapshot.affected` (`affected_complete`), the incremental planner, the derivation cache (`dirtyOf`, `reuseDirty_sound`) | `Noema/Graph/Deps.lean`, `Noema/Incr/Plan.lean`, `Noema/Incr/Cache.lean` |
| State machines with guards and invariants | `MachineDecl`, `TransitionDecl`; semantics: a transition applies only if its guard holds and the post-state satisfies every invariant | `Noema/Graph/Object.lean`, `Noema/Semantics/Machine.lean` |
| State migration between revisions | `Deploy.activate` with a closed migration function `Old -[]-> New` typed by the verified checker, `rollback` exact | `Noema/Deploy/Model.lean` |
| Claims and evidence | `PropDecl`, `PropRole` (`contract`, `invariant`, `property`), `VStatus`, `Evidence` (`decide`, `bounded`, `leanTerm`, `assume`, `rewrite`), `ResourceDecl` | `Noema/Graph/Object.lean` |
| Typed data values | `ValueDecl`, `DataVal.check` (`check_sound`) | `Noema/Graph/DataVal.lean`, `Noema/Graph/DataEval.lean` |
| A closed vocabulary of host commands, default deny | `CmdSchemaDecl`, `Gate.filter`, `default_deny`, `filter_mono`, `allow_paths_safe` | `Noema/Graph/Object.lean`, `Noema/Gate/Filter.lean` |
| Authority | `Capability`, `Scope`, `Policy.attenuate` (`attenuate_mono`), `EffectiveAuthority`; startup grants only from switches, `manifestOf`, `startup_refuses_exceeding` | `Noema/Authority/Policy.lean`, `Noema/Authority/Startup.lean` |
| A contract checked across plugins by the audit | `Layer2.Dialect`, `Dialect.check`, `checkAll` (names distinct, id prefixes disjoint) | `Noema/Layer2/Contract.lean` |
| Relations as objects of their own | `l2.link`, `l2.up` (never rewriting the construct's object), `q.Fact` (`Edge`, `Unknown`) | `Noema/Layer2/Contract.lean`, `Noema/Query/Model.lean` |
| Deterministic multi-process simulation | `Sim.Sched` (virtual time, seeded choices, causal trace) | `Noema/Sim/Sched.lean` |

The design rules come from `docs/VISION.md`: "Authoring new systems natively" (WG-6584: the application is Noema
definitions in the store, edited by transactions, linked to its specification; surface syntax is a printed view);
"Rules that follow" (refuse rather than approximate; core primitives cover what languages have, including byte
buffers that stay bytes; every kernel addition proposed to the owner first); and the three layers (the chassis is
layer-3 definitions; it imports no dialect). From `docs/agents/BRIEF.md`: default-deny authority, determinism
(fixed reduction order, byte-identical results), hardware congruency (no threads, locks or shared mutable state;
bulk work as data-parallel operations), the core stays general, and problems are design flaws.

### 1.2 Why a store-shaped chassis fits Eidovra's specification

Eidovra's architecture is already this model, written as Rust shapes (ADR-0015 makes those shapes the printed form
of Noema definitions):

| Eidovra (spec) | Proposal C |
|---|---|
| One immutable `AppState` with four layers `project`, `session`, `ui`, `derived` (`architecture/contracts.md` §3, `state-model.md` §1) | Every table has a lifetime class: `document`, `session`, `ui`, `derived` (plus `prefs`, section 7.3) |
| A namespace's owner is the only one that defines its commands and queries; panels never get private namespaces (`contracts.md` §9.1) | A table's owner seed is its only writer; ownership is a type, checked by the kernel |
| `transition(state, envelope) -> Result<(AppState, Vec<Effect>), CommandError>`, `Err` leaves state unchanged (`contracts.md` §4) | A command returns a delta and effects; the chassis applies the delta; a rejection leaves the store unchanged (the analogue of `commit_reject_unchanged`) |
| `Command::Transaction`, atomic, one revision, one undo step (`transition.md` §4) | One top-level transaction, one revision of the document tables |
| `POST_TRANSITION_STEPS`, `WAKE_SOURCES`, `TICK_SUBSCRIBERS` as static registries sorted by name (`transition.md` §2.5, `state-model.md` §2.4) | Reactors (event-triggered, stratified) and open relations (`next_wake` is an open relation combined by `min`) |
| Effects as data, a closed vocabulary, executed by boundary adapters (`contracts.md` §5, `effects-jobs.md` §1) | Each seed declares an effect vocabulary (a `cmdschema`); the assembly's vocabulary is their union, filtered by `Gate.filter` |
| The project is a content-addressed object store with revisions and branches; undo moves a cursor (`contracts.md` §15, `persistence/object-model.md` §1, `persistence/history-undo.md` H1 to H3) | The document tables are a content-addressed store with revisions; undo moves a head |
| Migrations are decode-then-encode per object by a pure function (`persistence/migration.md` §2) | A migration is a total kernel-typed function per table, applied as one transaction |

The fit is close enough that the Eidovra slice (section 16) needs no new architecture, only a different factoring of
some cross-subsystem calls (section 18).

---

## 2. The model

### 2.1 Two stores, one algebra

There are two stores and they must not be confused.

1. **The design-time store** is Noema's own store. It holds the seeds (their types, definitions, claims, evidence,
   manifests), the assemblies and their lock objects. Seeds are edited by Noema transactions, reviewed by proposals,
   merged by `Merge.mergeOne`, written by roles whose `Role.prefixes` confine each seed's author to the seed's
   identity prefix (for example `ras.palette.`). This store is reused **as is**.
2. **The run-time store** is the application's state while it runs: palettes, sprites, the dock layout, settings.
   It lives in the emitted program (Rust under ADR-0015), not in Noema's SQLite database. It uses the **same
   algebra** as the design-time store, applied to application rows instead of semantic objects.

"Same algebra" is meant literally. `DepMap α deps` is already parametric in its value type; `Snapshot`, `Op`,
`applyOps`, `diffOps`, `mergeOne` and `rebaseClash` are not, because they fix `α = SemObject`. Proposal C asks the
owner to generalise them over the value type (owner proposal 1, section 15), so that the frame, rollback, rebase and
merge theorems are stated once and hold for both stores. BRIEF forbids "a parallel model of ... snapshots"; the
generalisation is how the chassis avoids one.

The run-time store must also exist as **Noema definitions**, because the emitted program runs it: a persistent
ordered map, the operation list, apply, diff, merge, written in the kernel's language (library seed `chassis.store`,
section 15), emitted to Rust like any other definition, with agreement evidence against the Lean model.

### 2.2 Tables, rows, keys and lifetime classes

A **table** is a persistent ordered map from a key type to a row type, owned by exactly one seed instance. Its
declaration in the owner's manifest gives:

- `name` (under the seed's prefix), `key` type, `row` type;
- `class`: `document` (revisioned, undoable, persisted in the document), `session` (not revisioned, not persisted),
  `ui` (presentation state; layouts persisted as preferences), `prefs` (persisted per installation, not undoable),
  `derived` (a cache keyed by the content id of its inputs, never source). These are Eidovra's four layers of
  `contracts.md` §3 plus preferences, which Eidovra stores as part of `session`/`ui` with special persistence rules;
- `merge`: how two concurrent changes of one row combine (section 10): `whole-row` (the default: same key changed
  differently on both sides is a conflict, exactly `mergeOne`), or a named merge function with a claim;
- `refs`: foreign keys (columns that name another table's key), each with an on-delete policy (`cascade`,
  `nullify`, `reject`), as Eidovra requires for every reference (`contracts.md` §6.4);
- `content`: optionally `addressed`, meaning the key is the content id of the row (pixel tiles, imported blobs):
  such a table is append-only within a revision and structurally shared across revisions and branches.

Key types must have a total order and a canonical encoding (Eidovra's `Id<T>`, `(ActorId, Id<Document>)`, a
`TileHash`). Rows are kernel values with no closures (Eidovra INV-ARCH-002).

**Row granularity is a design decision of the owning seed, and the chassis states what it costs.** A row is the
unit of conflict, of undo sharing, of change notification and of hashing. A palette (at most 256 entries) is one row;
a cel's pixels are rows of 64x64 tiles in a content-addressed table, so a stroke writes the tiles it touched and
nothing else (Eidovra `persistence/object-model.md` §2 makes the same choice for its stored forms).

### 2.3 Rules, views and the read set

A **view type** is a record of tables (and derived relations) a definition may read, generated from the manifest
entry that declares the reads. A rule, query, command or panel view takes its view as its first argument. Because
the kernel's type checker sees only the record, a definition cannot read a table it did not declare: the read set is
enforced by typing, and the change propagation in section 5.4 uses the declared read set as an exact dependency.

Rules are pure, total `defn` objects. Recursive derived relations (a transitive closure, a reachability query) are
written as structurally recursive or fuel-bounded definitions, as the kernel requires; negation over a relation
must be stratified (no rule depends negatively on itself through other rules), which the composition check
verifies over the declared read sets.

### 2.4 Cross-seed interaction: exactly three mechanisms

Seeds never call each other's code and never write each other's tables. They interact in exactly three ways:

1. **Read a public relation.** A seed's manifest `requires` a relation that another seed `provides` as public
   (a table or a derived relation). The reader's view type includes it.
2. **Contribute rules to an open relation.** A seed may declare an **open relation**: a derived relation whose
   rows are the combination of rules contributed by other seeds, with a stated combinator (`union`, `sum`, `min`,
   `max`, or a named associative and commutative function with a claim). This is the extension point. Example: the
   palette seed declares `uses : Owner → [u64; 256]` combined by `sum`; the sprite seed contributes the index counts
   of its indexed cels; a table editor contributes the counts of its categorised cells. The palette never learns who
   uses it.
3. **React to an event relation.** A seed may publish an **event relation**: rows that exist only during the
   transaction that wrote them (`ras.palette.remapped(owner, map)`). Another seed may declare a **reactor**: a
   command of its own, triggered by those rows, writing its own tables. Reactors come in two phases (section 5.2):
   *immediate* (runs right after the command that emitted the event, inside the same transaction) and *deferred*
   (runs once, after the last command of the transaction, like Eidovra's `edit.reconcile`).

Two further kinds of contribution are static, decided when the assembly is composed rather than at run time:
**registries** (settings keys, rights, panels, menu items, file formats, job kinds) are open relations over
manifests, and the composer generates the dispatch code from them; and **bindings** are reactors written in the
assembly rather than in a seed, which connect an event of one seed to a command of another when neither seed knows
the other (section 16.3).

---

## 3. The seed manifest

### 3.1 How a manifest is stored

A manifest is a `defn` object at `<seed>.manifest` whose type is the library type `chassis.Manifest` and whose body
is a closed constructor tree. This needs no kernel change: the manifest is kernel-typed by `Check.checkSnapshot`,
it is referenced by `Expr.ref`, and every object that mentions it depends on it through `SemObject.deps`, so the
pipeline's `obligations` stage re-verifies every composition claim whose dependencies reach a changed manifest. (A
`value` object would be the more natural home, but `Snapshot.toProgram` exposes only types, effects, definitions and
foreign functions to programs, so a claim could not mention a `value` manifest. Owner decision 4 asks whether to keep
the `defn` form or to add a `seed` constructor to `SemObject`.)

Seed kinds follow the owner's vocabulary: **primitive** (types and pure functions, no tables: `prim.color`,
`prim.tile`), **capability** (tables, commands, rules, possibly views: `cap.history`, `ras.palette`), **assembly** (a
list of seeds with parameters and bindings; an assembly is itself a seed and can be used by another assembly:
`asm.desktop-shell`).

### 3.2 Fields

| Field | Content | Example (`ras.palette`) |
|---|---|---|
| `name`, `kind` | Identity prefix and kind | `ras.palette`, capability |
| `version` | Interface id and implementation id (section 11) | computed, never written by hand |
| `params` | Type parameters (with required properties: ordered, canonically encoded) and value parameters (each with a type and a constraint as a `prop`) | `type Owner : Key`; no value parameters |
| `provides.tables` | Section 2.2 entries; `public` or `private` | `palette : Owner → Palette` (document, public), `library : LibId → LibraryPalette` (document, public) |
| `provides.events` | Event relations with their row type and phase | `remapped : (Owner, PaletteIndexMap)` |
| `provides.open` | Open relations with their combinator | `uses : Owner → [u64; 256]`, `sum` |
| `provides.rules`, `provides.queries` | Derived relations and named queries (query namespace, parameters, result, errors) | `qry:palette.get`, `.nearest`, `.usage`, `.export` |
| `provides.commands` | Command namespace entries: payload type, error codes, undo class, required right | `cmd:palette.add`, `.remove`, `.move`, `.edit`, `.resize`, `.sort`, `.import`, `.library_create`, plus `palette.init` (used by bindings) |
| `provides.registries` | Contributions to static registries | file formats of `raster/palette-formats.md` to `io.format` |
| `requires` | Relations, open relations and events of other seeds, by name and interface id, with type-parameter bindings | `prim.id.allocate`, `prim.color.oklab_q12` |
| `reacts` | Reactors: trigger event, phase, the command they run | none in this seed |
| `effects` | The seed's effect vocabulary, as a `cmdschema` subset of the chassis effect schema | none (import bytes arrive in the payload; export is a query result) |
| `authority` | Host capabilities its effects need when executed (kinds and scope subjects of `Noema.Authority`) | none |
| `rights` | Application rights its commands and queries require (section 8.2) | `palette.write`, `palette.read` |
| `settings` | Settings keys it reads (section 8.1) | none |
| `claims` | `prop` ids, each with its role and the class of its evidence | INV-RAS-020 (`1 ≤ len ≤ 256` on every row, preserved by every command), INV-RAS-010 (canonical colour), "every emitted map is total over the old length" |
| `evidence` | `evidence` ids and their status as last checked (`VStatus`, never upgraded: `verify_no_upgrade`) | `leanTerm` for the bounds, `bounded` for the map totality, linked to REQ-RAS-020..024 |
| `links` | Specification identifiers the seed implements (ADR-0015 requires a link from every definition to its REQ/AC) | REQ-RAS-020 .. REQ-RAS-024 |

### 3.3 Printed form

Printed views in this note follow one illustrative syntax. The store holds the objects; the text is a view of them
(VISION, "Authoring new systems natively").

```
seed ras.palette : capability
  params   type Owner : Key
  tables   palette : Owner -> Palette              document  public  merge whole-row
           library : LibId -> LibraryPalette        document  public  merge whole-row
  events   remapped : { owner : Owner, map : PaletteIndexMap }
  open     uses : Owner -> [u64; 256]               combine sum
  commands palette.init    { owner : Owner, palette : Palette }                         right palette.write
           palette.add     { owner : Owner, at : Option PaletteIndex, rgba : Rgba8,
                             name : Option PaletteName }  -> { index, map }             right palette.write  undo edit
           palette.remove  { owner : Owner, index : PaletteIndex, remap_to : Option PaletteIndex }
           ... (move, edit, resize, sort, import, library_create)
  queries  palette.get, palette.nearest, palette.usage, palette.export                  right palette.read
  requires prim.id.allocate, prim.color.{canonicalise, oklab_q12, nearest}
  registry io.format += [gpl, pal, act, ...]  (decode, encode)
  claims   inv.len_bounds        invariant   proven    (leanTerm)
           inv.canonical_rgba    invariant   proven    (leanTerm)
           cmd.maps_total        contract    boundedVerified (bounded)
  links    REQ-RAS-020 .. REQ-RAS-024
```

---

## 4. State ownership and composition

### 4.1 Ownership is a type

For each seed instance the composer generates its **delta type**: a sum with one `put` and one `remove`
constructor per table the instance owns. A command's result type is `Except Error (Delta_S × List Effect_S × List
Diag × Events_S)`, where `Effect_S` is the seed's effect vocabulary and `Events_S` its event rows. A command of seed
`S` therefore cannot produce an operation on a table of seed `T`: the program does not type-check. No run-time
ownership check exists or is needed.

The chassis turns a `Delta_S` into operations of the generic run-time store (table name, key, row), so every
generic operation (apply, diff, merge, undo, persistence) is written once, and the typed deltas are only the
interface seeds see.

### 4.2 The only generic writers

Exactly one class of code writes tables of every seed: the **structural operations** of the chassis, which act on
whole revisions, never on rows chosen by a seed. They are: undo and redo (move a head), checkout of a branch, load
from a file (install a decoded revision), merge (a three-way merge producing a revision), migration (a transaction
generated from the seeds' own migration functions). Each either moves to a revision that already passed the
pipeline, or re-checks every seed's invariants on the result (load from untrusted bytes, merge, migration).

### 4.3 Composition theorems, proven once for the chassis

These are properties of the chassis library, stated over the generalised store (owner proposal 1). They are proven
once and instantiated for every assembly; they are not per-combination work.

| Theorem (to prove) | Statement | Builds on |
|---|---|---|
| Frame | Applying the delta of a seed's command leaves every row of every other seed's tables unchanged | `applyOps_get_untouched` |
| Atomicity | A rejected transaction leaves the store unchanged; an accepted one is exactly the composition of its deltas | `commit_reject_unchanged`, `applyOps_append` |
| Separation of invariants | If every invariant of seed `S` reads only `S`'s own tables and the public relations in `S`'s requires, and every command and reactor of `S` preserves `S`'s invariants under any values of those required relations, then every transaction of the assembly preserves `S`'s invariants | the frame theorem; the read set is the view type |
| Undo exactness | Undo followed by redo returns the head to the same revision; undo restores every document row of the target revision exactly | revisions are immutable (`commitRev_immutable`) |
| Merge symmetry | Merging is independent of which side is "ours", for whole-row tables | `mergeOne_comm` |
| Reactor termination | With an acyclic reactor graph (checked per combination), each transaction runs each reactor at most once per triggering command (immediate) or once (deferred), so a transaction terminates | the stratification order |

The separation theorem is what makes reuse checkable: a seed's own claims are proven against its own tables, and no
combination can invalidate them, because no other seed can write those tables. Only **cross-seed** claims (a claim
that mentions tables of two seeds) need work per combination (section 12).

### 4.4 Instances

A seed can be used more than once in one assembly under distinct instance names (`ras.palette as cat_palette`):
each instance has its own tables (prefixed by the instance name), its own type-parameter bindings and its own
delta type. The second example uses one palette instance per purpose.

---

## 5. Command, query and event model

### 5.1 The envelope

The chassis envelope is Eidovra's `CommandEnvelope` (`contracts.md` §4) with Noema's transaction fields:
`id` (unique per actor, increasing: Eidovra rule E4), `actor`, `replica` (id allocation namespace), `issued_at`
(metadata only), `precondition` (an expected head revision: Noema's `Txn.base`), `mode` (`Execute` or `DryRun`:
Noema's `preview`), and either one command or a transaction (a list of commands, no nesting: Eidovra ADR-0101).

### 5.2 The pipeline

Every top-level command goes through one pure function. Its stages mirror Noema's commit pipeline and Eidovra's
dispatch algorithm (`transition.md` §2):

| Stage | Chassis | Eidovra `transition.md` §2 | Noema pipeline |
|---|---|---|---|
| 1. Authorize | `cap.permissions` rule `has_right(actor, right_of(command))` on the current store | step 1 `authorize` | `CommitPolicy.writable`, roles |
| 2. Validate envelope, precondition | id increasing per actor; `precondition` equals the branch head, else rejected (or rebased, section 10) | steps 2, 3 | `Rejection.conflict`, `Txn.rebase` |
| 3. Guard and run | the command's definition on its view; `Err` aborts | step 5 `dispatch` | `problems` |
| 4. Apply delta, run immediate reactors | apply `Delta_S` to the working store; for each event row emitted, run the immediate reactors of that event in stratification order, each on the working store, each producing its own delta and events | (owner functions inside handlers, §2.2) | `applyOps` |
| 5. Next command | for a transaction, stages 3 and 4 for each command in order, on the working store | §4.1 | |
| 6. Deferred reactors | once, in stratification order, over the accumulated events | step 5b post-transition steps | |
| 7. Invariants | evaluate the run-time-enforced invariants whose read set meets a changed table; invariants with `proven` evidence are not evaluated (their proof covers every transaction) | test-only `check_session_rules` | `MachineDecl` invariant semantics; `verify` |
| 8. Effect egress | every effect against the assembly's effect schema and policy with `Gate.filter`; a denial rejects the whole transaction | step 5c `authorize_effects` | `Gate.filter`, `default_deny` |
| 9. Commit | if a `document` table changed: one new revision on the actor's branch; `session`/`ui` tables replaced; derived entries invalidated (section 5.4); events published | steps 6 to 10 | `Store.commitRev` |

Any rejection returns the input store and no effects. `DryRun` runs every stage and returns the same delta, effects
and events without committing (Eidovra ADR-0111).

**Why two reactor phases.** A reactor that keeps another seed's data consistent with a change must see that change
before the next command of the same transaction. Eidovra's palette commands remap pixel indices inside the command
(`raster/palette.md` §6.4 and the RAS-2 rule): if the remap ran once at the end, a transaction "`palette.add` at index
3, then `draw.stroke` with index 4" would remap the stroke's freshly written index 4 a second time. Immediate
reactors run in stage 4, before the next command; deferred reactors (reconciliation, summaries) run in stage 6.

### 5.3 Queries

A query is a rule exposed under the seed's query namespace with parameters, a result type and error codes. It runs
on the current store (or a named revision), authorized like a command with the seed's read right (Eidovra
`queries.md` §1: `authorize_query` first), and never changes state. Host-answered queries (Eidovra `queries.md` §7)
are not seed queries; they belong to the trusted runtime.

### 5.4 Events and change propagation

Three things are called events here, and they are kept apart:

1. **Event relations** (section 2.4): transaction-scoped rows, consumed by reactors.
2. **The change set** of a committed transaction: the (table, key) pairs it wrote. Derived relations, views and
   subscribers are re-evaluated only if their declared read set meets the change set. This is `Snapshot.affected`
   and the derivation cache (`dirtyOf`, `reuseDirty_sound`) applied to tables instead of objects, with the read set
   from the view type as the exact dependency.
3. **Domain events to the outside** (Eidovra's `Effect::Emit(DomainEvent)`: MCP clients, automation): the chassis
   emits `CommandApplied` with the change set; a seed may emit its own domain events as effects.

### 5.5 Effects and their results

An effect is a value of the seed's effect vocabulary, emitted in the command's result. Its identity is derived from
the command (Eidovra `EffectId { actor, command, index }`). An effect that expects a result (a file read, a job) is
recorded by the chassis in a `session` table of in-flight effects owned by the chassis; the result re-enters as the
chassis command `effect.result`, which the chassis routes to the issuing seed's result handler, a command of that
seed. The core never waits (Eidovra `contracts.md` §4).

---

## 6. Undo and history

- **Undoable means `document` class.** One top-level transaction that changes a `document` table makes one revision;
  undo moves the head of the actor's branch to the revision's parent; redo moves it back. No command is replayed
  (Eidovra `history-undo.md` H1 to H3).
- **Per branch, per actor.** The branch an actor works on is session state (Eidovra branch bindings,
  `state-model.md` §2.2). Undo stacks are per branch (H4).
- **Undo history is revision structure.** `cap.history` owns a `session` table of undo cursors and a `document`-class
  record of which revisions are undo entries (Eidovra's `UndoClass`: not every revision is an undo step, for example
  a registry change, H7). The rule "which commands make undo entries" is the `undo` class of each command in the
  manifest.
- **What undo costs.** Moving a head is a pointer change; no row is copied, so Eidovra AC-PERF-013.2 ("undo creates
  no new tile payload") holds by construction. The derived and view updates after undo follow from the change set
  between the two revisions (`diffOps`), which is the set of rows that differ.
- **Session state is never undone** (H6): selection, view, tool settings live in `session` or `ui` tables.
- **Exact restore of cross-seed effects.** Because reactors write within the same transaction, the remapped pixels
  of a palette change are in the same revision as the palette (Eidovra's RAS-2 rule), and one undo restores both.

---

## 7. Persistence and schema migration

### 7.1 Persistence is the store, written out

`cap.persist` writes the `document` tables of a revision as content-addressed objects (one object per row, or per
chunk of rows for small rows), plus a root object naming the table set, each table's schema id and the head. Saving
emits one store effect (Eidovra `Effect::Store`) with the objects the target does not already hold; because rows are
content-addressed and shared between revisions, a save after a stroke writes the new tiles, the new cel row and a
new root. Opening reads the root, decodes every table, checks each row against its declared type
(`DataVal.check_sound` is the model for that check) and every run-time-enforced invariant, and installs the result
as a revision (a structural operation, section 4.2). An unknown schema id refuses the open with a named error, as
Eidovra's `err:store.unsupported_format` does.

The **stored form** is a function of the tables. Eidovra fixes its own stored forms (`persistence/object-model.md`
§3: a `Sprite` object embeds its palette; cels and tiles are separate objects). Where a product's file format nests
data that proposal C keeps in separate tables, the persist seed is given a **stored-form binding** (a pure join and
its inverse split, with a round-trip claim) by the assembly. That is wiring, and it is listed in section 16.

### 7.2 Schema ids and migrations

A table's **schema id** is the content id of its row and key types (with everything they reference). When a seed's
new version changes a table's schema, it must provide a **migration**: a total, kernel-typed function
`OldRow -[]-> NewRow` (or `OldTable -[]-> NewTable` when keys change), the same shape as `Deploy.activate`'s
migration function. Applying migrations is a structural transaction produced by the chassis; the migrated rows must
satisfy the new invariants, or the migration is refused and nothing changes (as `activateOrKeep`).

**Migrations of different seeds commute** (by the frame theorem: each touches only its own tables), so the chassis
applies them in any fixed order, and the result is the same. A migration that changes a **key type** that other
seeds reference by foreign key cannot be applied alone: every referencing seed must provide a reference migration
for the same version step, or the combination is refused. That is a per-combination check (section 12). The chain
of migrations from every schema id still in use to the current one must be complete; a gap refuses the upgrade.

Noema's own store migration (`Persist.migrate`, the SQLite table layout) is a different level: it migrates Noema's
database, not an application's tables, and is not involved.

### 7.3 Preferences and multiple roots

A running application has several persisted roots, each a revision line of its own: the open documents (`document`
class, one root per document file), the installation's preferences (`prefs` class: settings at user scope, recent
files, saved layouts), and optionally per-agent preferences. Each root has its own heads, so saving a document never
writes preferences and undo never touches them (Eidovra H8).

---

## 8. Chassis services: settings, permissions, diagnostics

These are capability seeds that every assembly includes through `asm.desktop-shell` or the smaller `asm.core`; they
are services because every other seed contributes to their registries.

### 8.1 Settings (`cap.settings`)

- **Keys are a registry.** Each seed declares the settings keys it reads in its manifest: key (under the seed's
  prefix), type, default (a value of that type), scopes it may be set at (`app`, `user`, `document`, `session`),
  a constraint (`prop` over the value, decided at composition for the default), label and group for the settings
  form, and whether a change applies live or on restart.
- **Values are rows.** `cap.settings` owns one table per scope: `prefs` class for `user`, `document` class for
  `document` (undoable: changing a document setting is an edit), `session` class for `session`. A value row is
  `(key, value)`; the value is checked against the key's type and constraint by the `settings.set` command.
- **Effective value is a rule.** `settings.effective(key) = first present of session, document, user, app default`
  (the order is a parameter of `cap.settings`). A seed reads its settings through generated typed accessors over this
  rule in its view; its rules and views recompute when a setting they read changes, because the setting table is in
  their read set.
- **The settings form is generated.** `cap.settings` provides a view that renders every registered key, grouped,
  with editors chosen by type. An assembly may override defaults (`asm.desktop-shell.autosave.interval_s := 60`),
  which is wiring checked against the key's type and constraint.
- **Checked per combination:** keys unique; every default satisfies its constraint; every key a seed reads is
  registered; no assembly override names an unknown key.

### 8.2 Permissions (`cap.permissions`)

Two different things, kept apart:

1. **Application rights** decide which actor may run which command or query. Every command and query names one right
   in the manifest; rights are registered per namespace (`palette.read`, `palette.write`). `cap.permissions` owns a
   `session` table of grants (actor, right), and the rule `has_right` is stage 1 of the pipeline. Grants are given by
   the trusted runtime at session start (an agent session token, a human user) and by `permission.*` commands,
   matching Eidovra's SEC model (grants not persisted, `state-model.md` §2: `permissions`).
2. **Host authority** decides what the emitted program may do to the machine. It is Noema's model unchanged: each
   seed's `authority` field lists the host kinds its effects need; the assembly's requested set is their union; the
   build computes the authority manifest from it (`Startup.manifestOf`); grants come only from startup switches
   (`startup_grants_from_switches`) and anything beyond the manifest refuses startup (`startup_refuses_exceeding`).
   The effect vocabulary of the assembly is a `cmdschema` and its policy is applied by `Gate.filter` in stage 8.

**Checked per combination:** every right named by a command is registered; the assembly's default grants name
registered rights; the effect schemas of the seeds are disjoint by name or identical where shared; the assembly's
requested host authority is exactly the union of what its seeds declare (a seed cannot acquire authority by being
combined).

### 8.3 Diagnostics (`cap.diag`)

Every command result carries a list of diagnostic records (level, code, message, source seed, path), the standard
output channel of every command. The chassis appends them to `cap.diag`'s bounded ring table (`session` class,
Eidovra `DiagRing`, rule S6). No seed writes the diagnostics table; every seed can report. Refusals of the pipeline
(authorization, egress, invariant, migration) are diagnostics of the chassis itself, with the refusing stage named.
`cap.diag` provides a diagnostics panel view and the query `diag.list`. Diagnostics records never feed a domain
result (Eidovra contracts §8 applies to them as to timestamps).

---

## 9. UI composition

- **Views are data.** A panel view is a pure function from its view (the relations it declared, its own panel-state
  row, the effective settings it reads) to `ui.Node`, the typed view model of `ui.viewmodel` (WG-6583: containers,
  lists, grids, swatches, form fields, buttons, menus, canvases, with accessible names required by type). The
  trusted runtime renders `ui.Node` with egui (ADR-0015).
- **Interaction is intents, not callbacks.** An interactive node carries an **intent**: a command name and a payload
  template whose holes are filled from the input event (the clicked index, the edited text). The runtime turns an
  intent into an envelope. Intents are checked statically: the command exists, its payload type matches the template
  with its holes, and the panel's seed lists the command's right among those its views may request.
- **Panel state is owned.** Transient state of a panel (the selected swatch, a scroll position) is a `ui`-class table
  owned by the seed that provides the panel, changed by that seed's `ui`-class commands.
- **Docking is a capability.** `ui.dock` owns the dock tree table (`ui` class, persisted as a saved layout in
  `prefs`), the commands to split, tab, move and close panes, and the registry of panels (id, providing seed, view,
  title, default placement, minimum size). Workspace presets are rows contributed by assemblies. The composer
  generates the dispatch from panel id to view definition, so the dock tree stores panel ids, never functions.
- **Context is an open relation.** Many panels need "the active thing" (the active sprite, the active table). A
  panel seed declares an open context relation (`ras.palette-ui.active_owner : Option Owner`), and the assembly binds
  it to a rule of another seed (`ase.sprite.active_sprite`). This is the main piece of UI wiring.
- **Menus, command palette, shortcuts** are registries of `ui.shell`: rows of (path, label, intent, shortcut,
  enabled rule). The enabled rule is a derived boolean over the store (Eidovra greys out commands the same way).
- **Checked per combination:** panel ids unique; every panel's view requirements bound; every intent well typed;
  every context relation bound exactly once; shortcut collisions refused; every node kind accessible (labels present)
  as the typed model requires.

---

## 10. Concurrency

- **One writer per branch head, deterministic order.** Transactions on one branch are applied one at a time in the
  order the runtime admits them. Inside a command, bulk work is data-parallel (map, reduce, scan over tiles and
  rows) with fixed reduction trees, as BRIEF's hardware congruency law requires; the language has no threads or
  locks, and the chassis adds none.
- **Optimistic concurrency.** An envelope with a precondition (a base revision) whose head has moved is refused,
  unless its write set (the (table, key) pairs of its delta) is disjoint from the rows changed between base and head,
  in which case it is rebased: re-run on the head and committed (the run-time analogue of `Txn.rebase` and
  `rebaseClash`, at row granularity).
- **Actors on branches.** An agent works on its own branch of a document (Eidovra branch bindings), never blocking the
  human. Bringing work together is a three-way merge per row: unchanged on one side takes the other; same change on
  both is kept; different changes are a conflict (`mergeOne`). A table may declare a merge function instead of
  `whole-row` (for example set-union for a tag set), with a claim that it is commutative and idempotent and agrees
  with `mergeOne` where one side is unchanged; the claim needs `proven` or `boundedVerified` evidence before the
  assembly admits it. Unresolved conflicts become rows of the owning seed's conflict table (Eidovra's EDIT
  `Conflict` entities are such a table), never silent choices.
- **Cross-seed consistency under merge.** A merge of two individually valid revisions can violate a cross-seed
  invariant (two branches each add a reference to a palette index that the other removed). The merged revision goes
  through stage 7 like any transaction; a violation is a conflict listing the invariant, as Noema's merge resolves
  dependency conflicts only when the merged snapshot re-verifies.
- **Jobs.** Expensive pure work runs as a job (Eidovra `contracts.md` §14): a pure, resumable step function, run off
  the frame loop by the runtime, whose result re-enters through `effect.result` with the job's base revision as the
  precondition. If the head moved, the result is rebased when its write set is disjoint, otherwise the job is re-run
  or its result is offered as a conflict, by the job kind's declared policy.
- **Evidence for concurrency behaviour** is produced with Noema's deterministic simulator (`Sim.Sched`): actors as
  processes, seeded interleavings, merges as events; a scenario replayed from its seed is a `bounded` evidence item of
  the assembly.

---

## 11. Versioning of seeds and combinations

- **Implementation id**: the content id of the set of objects under the seed's prefix (the snapshot restricted to the
  prefix). Any change changes it.
- **Interface id**: the content id of the seed's *provided surface* only: public table schemas, event and open
  relation schemas, command and query signatures with error codes and rights, registry contributions, settings keys,
  effect vocabulary and authority, and the statements (not the evidence) of its public claims. An implementation
  change that keeps the interface keeps the interface id.
- **Compatibility is computed, not declared.** A new interface is compatible with an old one when it provides a
  superset (new tables, new commands, new optional payload fields with stated defaults, new events), keeps every
  schema id or ships a migration for it, and keeps every public claim statement. Anything else is breaking. There are
  no hand-written version numbers to drift from the content.
- **The assembly lock**: `<assembly>.lock` lists, for every seed instance, its interface id, implementation id and
  the evidence summary of the per-combination checks at the time of locking. Upgrading a seed is a transaction on the
  lock; the pipeline's `obligations` stage then re-verifies exactly the composition claims whose dependencies reach
  the changed manifests (`Snapshot.affected`). An implementation-only change re-checks the seed's own claims (once,
  for every assembly that uses it) and the cross-seed claims that mention its tables.
- **Reuse evidence**: "seed X is reused" is a query over lock objects: the assemblies whose locks name X with the same
  implementation id and all composition claims accepted. The second application of this round is that evidence for
  every shared seed.

---

## 12. What is checked statically, and what is re-checked per combination

| Check | When | How |
|---|---|---|
| Every definition is well typed; commands, rules, views total and pure | per seed, at commit | kernel (`checkSnapshot`), audit rules (no `partial`, no `IO`) |
| A seed writes only its own tables | per seed | the delta type (section 4.1) |
| A seed reads only what it declared | per seed | the view type (section 2.3) |
| Effects stay within the seed's vocabulary | per seed | the effect type in the command's result |
| Each command preserves the seed's invariants | per seed, once | its claims and evidence (`proven`, `boundedVerified`, `assumed`, never upgraded) |
| Each table's merge function is commutative and idempotent | per seed | claim with evidence |
| Migrations are total and produce rows satisfying the new invariants | per seed version | kernel typing plus claim |
| Every `requires` is met by exactly one `provides` of a compatible interface, with type parameters bound | per combination | `chassis.wiring_ok` (below) |
| Seed and instance prefixes disjoint; table, event, command, query, right, settings-key and panel names unique | per combination | as `Layer2.checkAll` does for dialects |
| Every table has exactly one owner instance | per combination | manifest check |
| Reactor and binding graph acyclic; derived relations stratified | per combination | graph check over manifests |
| Open relations: contributions have the declared row type; combinator claims present | per combination | manifest check and claim |
| Every foreign key names an existing table of matching key type with an on-delete policy, and every cascade terminates | per combination | manifest check |
| Settings defaults satisfy constraints; assembly overrides well typed | per combination | `decide` on the constraint |
| UI: panel ids, intents, context bindings, shortcut collisions | per combination | manifest check |
| Requested host authority equals the union of seed declarations; effect schemas compatible | per combination | manifest check; `manifestOf` at build |
| Cross-seed claims (claims mentioning tables of two seeds) | per combination | stated by the seed or assembly that needs them, with evidence; many are discharged by library lemmas (section 16.4) |
| Migration chains complete; key-type changes migrated by every referencing seed | per combination, on upgrade | manifest check |
| Resource bounds of commands run in the frame loop | per combination (they depend on parameters) | `ResourceDecl` with its `ResourceBasis`; measured figures stay `measured` |
| Run-time-enforced invariants (those without `proven` evidence) | per transaction, at run time | stage 7 of the pipeline |

**How the per-combination checks are carried by the existing pipeline.** The composer writes one `prop` object per
assembly, role `contract`: `holds (chassis.wiring_ok [ref m₁, ..., ref mₙ] bindings)`, where `chassis.wiring_ok` is a
library definition implementing the manifest checks above and the `mᵢ` are the manifests. Its evidence is
`Evidence.decide`: the checker evaluates the closed expression. Because the prop references the manifests, the
pipeline re-verifies it whenever any manifest or binding changes, and the assembly's protected contracts
(`Txn.protectedContracts`, `CommitPolicy.requireProofs`) refuse a commit that leaves it unresolved or false. No new
pipeline stage is needed.

---

## 13. How far Noema's store is reused as the application runtime model

| Level | Reused directly? | What is needed |
|---|---|---|
| The design-time store for seeds and assemblies | Yes, unchanged: transactions, roles per seed prefix, proposals, merge, evidence, incremental re-verification | nothing |
| The model: snapshot, operations, rollback, rebase, merge, affected set, derivation cache | Yes, if generalised over the value type | owner proposal 1: `Snapshot`, `Op`, `applyOps`, `diffOps`, `mergeOne`, `rebaseClash` parametric in the value type (`DepMap` already is); Noema's own store becomes the instance at `SemObject` |
| The theorems | Yes, through the same generalisation: the frame, rollback and merge lemmas are stated once | the proofs are re-stated over the parameter; existing statements and content ids kept |
| The pipeline's shape | Yes, as a pattern; not the Lean function itself | the run-time pipeline is a chassis definition with the same stages, specialised (no proof obligations at run time; run-time invariants instead of `Verifier`) |
| The running code | No: Noema's store runs in Lean and the shell, the application runs emitted Rust | library seed `chassis.store`: the map, operations, apply, diff and merge written as Noema definitions and emitted, with agreement evidence against the Lean model (owner decision 3) |
| The persisted format | Not by default | each product keeps its own file format through `cap.persist` and a stored-form binding; owner decision 10 asks whether application documents should instead be Noema stores, which would let Noema query a user's documents with its own tools |
| Hashing | Partly | Noema uses SHA-256 content ids; Eidovra fixes BLAKE3 (`contracts.md` §15). The chassis takes the hash as a parameter of `cap.persist`; content ids inside the run-time store are not needed at commit (decision 11) |

---

## 14. Where the model strains

**Per-transaction overhead.** Every command allocates a delta, applies it (O(log n) per row in a persistent map),
runs the reactors that its events trigger, evaluates the run-time invariants whose read set it touched, and filters
its effects. Eidovra's budgets set the bar: a 10,000-point stroke commit in 50 ms at p95 on its reference hardware
(AC-PERF-012.1), undo and redo in 20 ms (AC-PERF-013.1), zero new tile allocations on undo (AC-PERF-013.2). The design
answers: ownership costs nothing at run time (it is a type); reactors are indexed by event relation, so a command
whose events nobody reacts to pays nothing for them; proven invariants are not evaluated; content ids are computed at
save, not per commit (decision 11). What is not known until measured: the constant factor of the emitted persistent
map against Eidovra's `imbl::OrdMap`, and the cost of the change-set propagation for views on a large document. These
are measured on the slice; they are not estimated here.

**Hot loops: pixel painting.** A stroke does per-pixel work over many pixels. In proposal C that work happens
**inside** the command, as data-parallel operations on tile byte buffers; the store sees only the result, one `put`
per touched tile in the content-addressed tile table plus one cel row. The pointer-down live preview never touches
the store: it is a query (Eidovra `qry:draw.preview`, at most 1,000 points) on the current store plus session state,
rendered by the GPU overlay. This needs byte buffers that stay bytes and data-parallel operations over them in the
kernel and its emitters (VISION, "Core primitives cover what languages have"), which the chassis depends on but does
not provide.

**GPU data.** GPU resources never enter the store (Eidovra `contracts.md` §10 rule 1: GPU data is never fed back into
domain state). The store holds content ids of tiles; the GPU adapter of the trusted runtime keeps a cache from content
id to GPU resource and uploads only tiles it does not hold. The change set of each transaction tells it exactly which
tiles are new, which is better than a whole-state comparison.

**High-rate session state.** Physics stepping and animation playback advance at a fixed rate through tick commands.
Their state is `session` class (no revisions, no undo, no persistence), and their owners choose coarse rows (a
simulation's state as one row in structure-of-arrays form, not one row per body), so a tick is one `put`. A design
that made every body a row would pay map overhead per body per tick; the chassis documents this and the seed author
chooses.

**Ordered and nested data.** Relations are flat; product types nest (Eidovra's `Sprite` contains frames, layers,
tags, a palette). Proposal C keeps small ordered collections inside one row (a palette's entries, a sprite's layer
order) and splits large or independently edited parts into tables (cels, tiles). Where a product's own contract nests
data across what C splits (the sprite's palette, section 16), a stored-form binding is wiring, and Eidovra's
`Document` type is a join over tables, not a stored value.

**Indirection.** "Relations, not calls" makes some flows harder to read: the remap of pixels after a palette change
is a reactor in another seed, not a line in the palette command. The mitigation is tooling, not a call: the
composer's manifest graph answers "who reacts to `ras.palette.remapped`", in the same way `noema-query` answers
callers and readers from the store (WG-6596).

**Large imports.** A transaction holds its delta in memory until commit. Importing a large file is done as a job that
produces content-addressed rows (tiles, chunks of a table) outside the transaction, followed by a small transaction
that references them.

**Run-time invariants that are expensive.** An invariant over a whole table (every cell's category index below its
palette's length) evaluated at run time costs a scan. Such invariants must be incremental (evaluated over the
changed rows, with a claim that the incremental form agrees with the whole form) or proven, or the assembly refuses
them for commands that run in the frame loop. This is a rule of the chassis, checked through `ResourceDecl` bounds.

---

## 15. Kernel additions (owner proposals) versus library

### 15.1 Owner proposals

None of these changes `Noema/Core/*`. Proposals 1 and 2 touch `Noema/Graph/Object.lean` or the evolution layer,
which BRIEF reserves to the owner.

1. **Generalise the store model over the value type.** Make `Snapshot`, `Op`, `applyOps`, `diffOps`, `mergeOne` and
   `rebaseClash` parametric in the value type and its dependency function (`DepMap` already is), with Noema's own
   store as the instance at `SemObject`, keeping every existing content id and theorem statement. Without it the
   chassis would need a parallel model of snapshots, which BRIEF forbids. Evidence of need: section 13.
2. **Optional: a `seed` constructor of `SemObject`.** Only if the owner prefers manifests as first-class objects over
   `defn` constants (section 3.1). This proposal recommends against it until a check needs something a `defn`
   manifest cannot express.
3. **Richer command schema field types, if effects carry structured payloads.** `CmdSchemaDecl` fields are `int`,
   `str` and `path`, and the gate has no cross-field constraints (`docs/SECURITY.md`, "Command gate", not
   guaranteed). Eidovra's effects carry structured requests (`StoreRequest`, `GpuRequest`). Either the effect
   vocabulary is flattened into the existing field types (bytes as `str`, structure in an encoding validated by a
   Noema definition before the gate, as the nyn GPU validators do), or the field types gain `bytes`, nested records and
   enumerations. Recommendation: flatten first; propose the extension when a flattening loses a check the gate should
   make.

Dependencies on core work already filed or required by VISION (not proposed here): byte buffers and bulk
data-parallel operations over them; 128-bit integers or a change of Eidovra's `Id` layout (ADR-0015 lists it); the
Rust target (WG-6288, WG-6291); in-place update under unique ownership in emitted code, without which every `put`
into a persistent map copies a path of nodes (acceptable) and every tile edit copies a whole buffer (the tile is
small, so also acceptable, but measured).

### 15.2 Library (no kernel change)

All authored in the store as Noema definitions, under their own prefixes, edited by transactions:

- `chassis.store`: persistent ordered map, generic operations, apply, diff, merge, change sets, the run-time pipeline;
  agreement evidence against the generalised Lean model.
- `chassis.manifest`: the `Manifest` type, the composer (generating delta types, view types, dispatch from
  registries, the wiring claim), `chassis.wiring_ok`, library lemmas for common cross-seed claims.
- `prim.*`: ids (replica and counter allocation, Eidovra `contracts.md` §6.2), colour (Rgba8, OKLab Q12 tables), tiles
  and pixel buffers, text.
- `cap.*`: history, persist, settings, permissions, diag, jobs, timers (owner-named wake contributions as an open
  relation combined by `min`), selection (per actor and document), clipboard, io (import and export by format
  registry).
- `ui.*`: `ui.viewmodel`, `ui.dock`, `ui.shell`; `asm.desktop-shell` and `asm.core` assemblies.
- Product seeds: Eidovra's subsystems (`ras.*`, `ase.*`, `edit.*`, ...) and the second application's seeds.

The chassis is general across applications but is not Noema's core: it lives as library seeds, and the core gains
only the generalisation of proposal 1. No Lean plugin is required for the checks, because they are carried by props
in the pipeline; an authoring command that prints and composes assemblies is a shell method of the native authoring
interface (WG-6584).

---

## 16. Worked example 1: an Eidovra slice

Scope (ADR-0015 build order, step 2, plus a panel and persistence): the RAS palette model and its commands, one ASE
sprite command (`cmd:sprite.create`, `editor/pixel-editor/structure/sprite.md`), the palettes panel
(`frontend/panels/palettes.md`, `ui:panel.palettes`), and saving and opening a project.

### 16.1 Seeds used

| Seed | Kind | From the library or written for Eidovra | Owns |
|---|---|---|---|
| `asm.desktop-shell` | assembly | library | (its seeds own) |
| `cap.history`, `cap.persist`, `cap.settings`, `cap.permissions`, `cap.diag`, `cap.io`, `ui.viewmodel`, `ui.dock`, `ui.shell` | capability | library, through the shell | cursors, roots, settings, grants, ring, dock tree, menus |
| `prim.id`, `prim.color`, `prim.tile` | primitive / capability | library | `prim.id.counters` (document) |
| `ras.palette` | capability | Eidovra, reusable | `palette`, `library` |
| `ras.palette-ui` | capability | Eidovra, reusable | `selected` (ui): the selected swatch per owner |
| `ase.sprite` | capability | Eidovra | `sprite`, `frame`, `layer`, `cel` (document), `tile` (document, content-addressed), `active` (session, per actor) |

`ras.palette`'s manifest is section 3.3. `ase.sprite`'s relevant part:

```
seed ase.sprite : capability
  tables   sprite : SpriteId -> SpriteRow       document  public
           frame  : FrameId -> FrameRow         document
           layer  : LayerId -> LayerRow         document
           cel    : CelId -> CelRow             document  refs tile
           tile   : TileHash -> Tile            document  content addressed
           active : ActorId -> Option SpriteId  session
  events   created : { sprite : SpriteId, mode : ColorMode }
           deleted : { sprite : SpriteId }
  requires ras.palette [Owner := SpriteId]                   -- the sprite seed binds the palette's owner type
           ras.palette.palette (read), ras.palette.remapped (event)
           prim.id.allocate, prim.tile
  open     contributes ras.palette.uses : index counts of indexed cels, per sprite
  reacts   on ras.palette.remapped (immediate) do sprite.remap_cels   -- remap_indices over the sprite's cels
  rules    active_sprite(actor) = active[actor]
  commands sprite.create { document, name, size, colour_mode, pixel_ratio, background }
             -> SpriteReceipt { sprite, frame, layer }      right sprite.write  undo edit
  claims   inv.cel_refs_exist   invariant  proven
           cmd.remap_preserves_pixels_colour  contract  boundedVerified   -- REQ-RAS-021 under remap
  links    REQ-ASE-400, REQ-ASE-401, REQ-ASE-404
```

`ras.palette-ui` declares the panel `ui:panel.palettes`: view `palette.panel` reading `ras.palette.palette`,
`ras.palette.uses` (for the footer counts), `ras.palette.nearest` (the readout), its own `selected` table, and the
open context relation `active_owner : Option Owner`. Its intents send `palette.add`, `.remove`, `.move`, `.edit`,
`.resize`, `.sort`, and the library commands, each with the owner taken from `active_owner`.

### 16.2 Runs on paper

**`cmd:sprite.create` with `colour_mode = Indexed`.**

1. Stage 1: `has_right(human, sprite.write)` holds (the assembly's default grant).
2. Stage 3: `ase.sprite`'s command needs three new authored ids. Id allocation is a pure function of state that also
   advances a counter (Eidovra `contracts.md` §6.2), and the counter table belongs to `prim.id`, so the sprite seed
   may not write it. The model forces an explicit answer: allocation is **a derivation inside the command plus an
   event**. The command reads `counter(replica)` through its view, takes `counter + 1 .. counter + 3`, and emits
   `prim.id.used(replica, 3)`; `prim.id` advances its counter in an immediate reactor. A later command of the same
   transaction sees the advanced counter because the reactor is immediate. Every seed that allocates ids does the
   same through `prim.id.allocate`, a library rule that returns the ids and the event together.
3. Stage 4: delta `put sprite[s]`, `put frame[f]`, `put layer[l]`; events `prim.id.used(r, 3)` and
   `ase.sprite.created(s, Indexed)`. Immediate reactors: `prim.id` advances the counter. The binding of section 16.3
   reacts to `created` by running `palette.init(owner := s, palette := default_palette(Indexed))`, a `ras.palette`
   command, so the palette row is written by its owner.
4. Stage 7: run-time invariants touched: none unproven in this slice.
5. Stage 9: one revision with five rows changed (sprite, frame, layer, palette, counter). Receipt emitted. Undo removes
   all five by moving the head.

**`cmd:palette.add` from the panel's "+" button** on the active indexed sprite `s`, appending.

1. The runtime fills the intent `palette.add { owner := active_owner, at := None, rgba := editor_colour, name := None }`
   and submits the envelope.
2. Stage 3: `apply_add` (`raster/palette.md` §7) on `palette[s]` gives the new palette and the identity map; the
   command checks `palette.size_limit` against the row; result `{ index := len, map := identity }`.
3. Stage 4: delta `put palette[s]`; event `remapped(s, identity)`. `ase.sprite`'s immediate reactor runs
   `remap_indices` over the cels of `s`; with the identity map every buffer is returned shared
   (`raster/palette.md` §6.4), so its delta is empty.
4. Stage 9: one revision, one row changed. Views whose read set contains `ras.palette.palette` re-render: the panel.

**`cmd:palette.remove` of a used index without `remap_to`** reads `uses[s]` (the open relation, summed over the
contributions; here only `ase.sprite`'s), finds a count above zero and returns `palette.entry_in_use` with
`{ index, count }`. Stage 3 fails; the store is unchanged; a diagnostic records the refusal.

**Save.** The File menu's Save intent runs `persist.save`. `cap.persist` builds the stored objects of the document
tables of the head revision, using the stored-form binding (section 16.3) so that the palette row is stored inside
the sprite object as `persistence/object-model.md` S5 requires, and emits one `Store` effect with the objects the
pack does not hold. Stage 8 admits it: `cap.persist` declared `host.file.write` scoped to the project root that the
user granted at startup or through the file picker. The result re-enters through `effect.result` and `cap.persist`
records `saved_at`.

**Open.** `persist.open` emits a read effect; its result enters as bytes; `cap.persist` splits each sprite object into
the `ase.sprite` rows and the `ras.palette` row (the binding's split), checks types and the invariants without proven
evidence, and installs the revision. Eidovra's validation-at-every-boundary rule (`contracts.md` §10 rule 4) is this
check.

### 16.3 The wiring the agent writes for the slice

Everything else above is either a seed (library, or Eidovra's reusable `ras.*`/`ase.*` seeds, which are domain code,
not wiring) or derived by the composer. The wiring is the assembly object:

```
assembly eidovra.slice
  use asm.desktop-shell { app_name := "Eidovra", undo_limit := 100 }          -- (1) seeds and parameters
  use prim.id, prim.color, prim.tile, ras.palette, ras.palette-ui, ase.sprite
  bind ras.palette-ui.active_owner := ase.sprite.active_sprite                  -- (2) UI context
  on ase.sprite.created(s, mode) do palette.init(s, ras.default_palette(mode))  -- (3) creation binding
  on ase.sprite.deleted(s) cascade ras.palette.palette[s]                       -- (4) deletion binding
  persist.stored_form ase.sprite.sprite embeds ras.palette.palette              -- (5) Eidovra's S5 form
  layout default { right := [ras.palette-ui.panel] }                            -- (6) dock placement
  menu "File/Import Palette..." := io.import(ras.palette.formats, palette.import, owner := active)  -- (7)
  grant human : *;  grant agent : palette.*, sprite.*, qry:*                    -- (8) default rights
  claim every_sprite_has_palette :
    forall s in ase.sprite.sprite, ras.palette.palette[s] present              -- (9) cross-seed claim
    evidence library.lemma.bound_create_cascade (3, 4)
```

Nine items. Host authority is not written: it is the union of what `cap.persist` and `cap.io` declare, and the build
computes the manifest. Nothing about undo, the pipeline, the settings form, diagnostics or the panel's rendering is
written.

### 16.4 Notes on the slice

- **Item 9 is discharged by a library lemma.** "A creation binding plus a cascade binding make the relation total" is
  a lemma of `chassis.manifest` over the binding forms (3) and (4), with the precondition that the bound command
  (`palette.init`) cannot fail on a fresh owner and that no other command removes the row except under the cascade.
  The second precondition is a property of `ras.palette` (`palette.remove` removes entries, never the row) stated as
  a claim of that seed. The lemma is proven once; this claim then costs nothing per combination.
- **What moved compared with Eidovra's spec.** Eidovra puts the palette inside `Sprite` (`ASE Sprite field palette`,
  `raster/palette.md` §6) and has palette commands call EDIT's `remap_pixel_payloads` and the sprite-target remap
  directly (§8.4, RAS-2). Proposal C keeps the palette in its own table keyed by owner, so `ras.palette` does not
  depend on `ase.sprite`; the sprite seed reacts to `remapped` instead. In the full product, EDIT's override layers
  react to the same event, as a second immediate reactor. The observable behaviour (one revision, exact undo, the same
  errors in the same order) is unchanged, and Eidovra's file format is kept by item 5. Section 18 lists the Eidovra
  ADRs this needs.

---

## 17. Worked example 2: Tabula, a settings-heavy table editor

A deliberately different application: a desktop editor for tabular data (CSV and JSON files), with typed columns,
per-column number and date formats, colour-coded categories, many settings (delimiter, quoting, encoding, header row,
decimal separator, date format, autosave interval, theme, grid density), undo, import and export, a settings panel and
a diagnostics panel. No pixels, no sprites, no GPU beyond the shell's presentation.

### 17.1 Seeds used

| Seed | Status |
|---|---|
| `asm.desktop-shell` (history, persist, settings, permissions, diag, io, view model, dock, shell) | reused unchanged: same implementation id as in the Eidovra slice |
| `prim.id`, `prim.color`, `prim.text` | reused (`prim.text` new to this app but library) |
| `ras.palette` (one instance, `cat_palette`, `Owner := CategorySetId`) | reused unchanged |
| `ras.palette-ui` | reused unchanged, as the category colour panel |
| `tab.grid` | written for Tabula: sheets, columns, rows, cells, category sets; commands `cell.set`, `column.add`, `column.set_format`, `row.insert`, `category.assign`; queries; the grid panel |
| `fmt.csv`, `fmt.json` | written for Tabula: codecs contributed to `cap.io`'s format registry, each with its settings keys |

### 17.2 The domain seed, in the parts that touch reused seeds

```
seed tab.grid : capability
  tables   sheet   : SheetId -> SheetRow             document
           column  : ColumnId -> ColumnRow           document   -- type, format, category set
           cell    : (ColumnId, RowKey) -> Cell      document   -- value, optional category index
           catset  : CategorySetId -> CatSetRow      document
           active  : ActorId -> Option CategorySetId session
  requires ras.palette as cat_palette [Owner := CategorySetId]
           cat_palette.palette (read), cat_palette.remapped (event)
  open     contributes cat_palette.uses : category index counts per category set
  reacts   on cat_palette.remapped (immediate) do category.remap      -- rewrite cell category indices
  events   catset_created, catset_deleted
  settings grid.density : enum {compact, normal} = normal   scopes user        group "Grid"
           grid.decimal_separator : char = '.'               scopes user, document
           grid.date_format : DateFormat = iso8601           scopes user, document
  claims   inv.category_index_in_range :
             forall cell with category c in set k, c < len(cat_palette.palette[k])   invariant  proven
           (proof: the immediate reactor keeps indices in range under every map; remove is refused
            while an index is used, through uses)
```

`fmt.csv` contributes to `io.format` the codec `csv` (decode bytes to `tab.grid` import rows, encode a sheet to
bytes) and the settings keys `csv.delimiter` (char, default `,`), `csv.quote` (char, default `"`), `csv.encoding`
(enum, default UTF-8), `csv.header` (bool, default true), all at user and document scope. Decoding is a job (large
files), whose result becomes one `tab.grid.import` transaction referencing content-addressed chunks (section 14,
large imports).

### 17.3 What the shared seeds do here without change

- **Settings.** `cap.settings` collects the keys of `tab.grid`, `fmt.csv`, `fmt.json` and the shell, generates
  the settings panel grouped by `group`, checks every default against its constraint at composition, stores user-scope
  values in the preferences root and document-scope values in the document (so a CSV dialect travels with the file
  and changing it is undoable). `fmt.csv` reads `settings.effective(csv.delimiter)` in its view, so re-encoding uses
  the document's dialect when present, else the user's.
- **Palette.** The same `ras.palette` code that holds a sprite's palette holds a category set's colours. Removing a
  used category colour is refused with the same `palette.entry_in_use`, because `tab.grid` contributes to `uses`.
  Moving or sorting colours remaps cell categories through `tab.grid`'s immediate reactor, in the same revision.
- **Undo, persist, diag, permissions, dock**: unchanged. Tabula's document file is the persist seed's default stored
  form (one object per row chunk); it needs no stored-form binding because no product contract fixes another layout.

### 17.4 The wiring the agent writes for Tabula

```
assembly tabula
  use asm.desktop-shell { app_name := "Tabula", undo_limit := 500 }            -- (1)
  use prim.id, prim.color, prim.text, ras.palette as cat_palette, ras.palette-ui, tab.grid, fmt.csv, fmt.json
  bind ras.palette-ui.active_owner := tab.grid.active                           -- (2)
  on tab.grid.catset_created(k) do cat_palette.init(k, tabula.default_categories)   -- (3)
  on tab.grid.catset_deleted(k) cascade cat_palette.palette[k]                  -- (4)
  settings default asm.desktop-shell.autosave.interval_s := 60                  -- (5) overrides, type-checked
  settings default asm.desktop-shell.theme := light
  layout default { center := [tab.grid.panel], right := [ras.palette-ui.panel, cap.settings.panel],
                   bottom := [cap.diag.panel] }                                 -- (6)
  menu "File/Import CSV..." := io.import(fmt.csv, tab.grid.import)              -- (7)
  menu "File/Export CSV..." := io.export(fmt.csv, tab.grid.sheet_bytes)
  grant human : *                                                               -- (8)
  claim every_catset_has_palette : forall k in tab.grid.catset, cat_palette.palette[k] present   -- (9)
    evidence library.lemma.bound_create_cascade (3, 4)
```

The same nine kinds of item as the slice, and the same library lemma discharges the cross-seed claim. The category
index invariant needs no wiring: it is a claim of `tab.grid` against `ras.palette`'s interface, proven once.

### 17.5 What the second application proves about the seeds

Every shared seed in 17.1 appears in both locks with the same implementation id, and both assemblies' wiring claims
are accepted. That is the reuse evidence of section 11, recorded in the store. The palette seed in particular is used
with two different owner types and two different referencing seeds, with no change: its only coupling to either app
is the open relation `uses` and the event `remapped`.

### 17.6 The general shape of wiring

Across both examples the agent wrote only:

1. the seeds and their parameter values;
2. bindings of open context relations (the active owner);
3. event-to-command bindings between seeds that do not know each other (creation and deletion);
4. stored-form bindings where a product fixes a file layout;
5. layout and menus, as data;
6. default rights;
7. setting default overrides;
8. cross-seed claims not already proven inside a seed, usually discharged by a library lemma.

Domain seeds (`ase.sprite`, `tab.grid`, codecs) are application code, not wiring; once written they join the library
for the next application.

---

## 18. Fit with Eidovra's specification

Strong fits (no change to Eidovra needed): the four state layers, namespace ownership, one transition with atomic
transactions and dry run, effects as data with a closed vocabulary, effect-result re-entry, the content-addressed
project store with revisions and branches, undo by moving heads, branch bindings and selection per actor, jobs as
resumable pure step functions, the post-transition step registry, wake sources as state-derived contributions.

Changes Eidovra would need, each an ADR of its own if the owner adopts this proposal:

- **Owner functions become reactors.** `transition.md` §2.2 lets a handler call another owner's pure state function
  inside its transaction (`cmd:bake.raster_detach` calls ASE's functions, ADR-0520; palette commands call EDIT's
  `remap_pixel_payloads`). Proposal C replaces those calls with events and immediate reactors in the other owner.
  Same atomicity, one revision, one undo step; the dependency between crates reverses (EDIT depends on RAS's event,
  RAS no longer calls EDIT).
- **Handlers return deltas.** `contracts.md` §4 fixes `transition` to return a new `AppState`. Under C the emitted
  `transition` keeps that signature (it applies the deltas and returns the new state), so the contract text stays;
  the handler signature of `transition.md` §2.2 changes from `(State, Vec<Effect>)` to a typed delta.
- **Nested product types are joins.** `Document` and `Sprite` (`contracts.md` §3.1) become views over tables; their
  stored forms are kept by stored-form bindings.
- **The four layers become table classes,** and the field list of `SessionState` (`state-model.md` §2) becomes the
  union of the `session` tables of the seeds. Eidovra's rule "adding a field of `AppState` requires an ADR" becomes
  "adding a lifetime class requires an ADR"; adding a table is a seed change checked by the composer.
- **Name collision.** Eidovra uses "seed" for randomness (`architecture/seeds.md`, `type:Seed`); Noema uses "seed" for
  the description a store is regenerated from (VISION, "Seeds", WG-6479); the owner's library pieces would be a third
  meaning (decision 12).

---

## 19. Decisions for the owner

1. **Adopt the store model for applications.** Application state is typed tables of rows with lifetime classes;
   commands return typed deltas; seeds interact only by reading public relations, contributing to open relations and
   reacting to events (no cross-seed calls, no foreign writes). Recommendation: adopt.
2. **Generalise Noema's store model over the value type** (owner proposal 1: `Snapshot`, `Op`, `applyOps`,
   `diffOps`, `mergeOne`, `rebaseClash`), so the application runtime reuses the model and its theorems instead of a
   parallel copy. Recommendation: adopt; it touches `Noema/Graph/Object.lean` and the evolution modules, keeps every
   content id and theorem statement.
3. **The run-time store as emitted Noema definitions** (`chassis.store`), and the evidence required for its agreement
   with the Lean model: `proven` (a correspondence proof, as WG-6452 does for the kernel) or `boundedVerified`
   (differential tests) to start. The alternative is a trusted Rust map in the runtime, which adds to the trusted base.
   Recommendation: emitted definitions, `boundedVerified` first, proof as a follow-up.
4. **Manifests as `defn` constants of a library type** (no kernel change) or a new `seed` constructor of `SemObject`.
   Recommendation: `defn` constants.
5. **Two reactor phases**, immediate and deferred, with a statically checked acyclic, stratified graph; bindings
   written in assemblies are reactors too. Recommendation: adopt.
6. **The lifetime classes** are exactly `document`, `session`, `ui`, `prefs`, `derived`, and adding one is an owner
   decision. Recommendation: adopt.
7. **Effects with structured payloads**: flatten into the existing `cmdschema` field types with Noema validators
   before the gate, or extend `FieldTy` (owner proposal 3). Recommendation: flatten first.
8. **Per-combination checks carried as a `contract` prop with `decide` evidence** in each assembly (no new pipeline
   stage), versus a dedicated composition stage in the commit pipeline. Recommendation: the prop.
9. **Compatibility computed from interface ids** (structural superset, migrations present, claim statements kept)
   instead of declared version numbers. Recommendation: adopt.
10. **Application document formats**: each product keeps its own (Eidovra's pack and BLAKE3) through `cap.persist`
    bindings, or application documents are Noema stores, queryable by Noema's own tools. Recommendation: product
    formats for Eidovra, whose format is specified; revisit for new products.
11. **Content ids computed at save, not at every commit**, for the run-time store. Recommendation: at save; commits keep
    pointer identity, as `Revision.cids` reuse already avoids rehashing unchanged objects.
12. **The name "seed"**: keep it for library pieces despite the two existing meanings (Noema's store seeds, Eidovra's
    random seeds), or choose another word for one of them. Recommendation: the owner's choice; this note uses "seed" as
    the round does.
13. **Eidovra ADRs** for the changes in section 18 (owner functions become reactors, handlers return deltas, nested
    types become joins with stored-form bindings, layers become table classes). Recommendation: write them only if
    decision 1 is adopted, before the slice is authored.
14. **The second application**: Tabula as described (settings-heavy table editor sharing the shell, settings,
    persistence, history, io and the palette seed) or another app. Recommendation: Tabula, because it reuses the
    palette with a different owner and exercises settings and import paths the slice does not.
15. **Admission rule for library seeds**: which evidence classes a seed's claims need before other assemblies may use
    it (`proven` only, or `boundedVerified` accepted with the class shown in every lock), and which roles may write
    under library prefixes. Recommendation: accept `boundedVerified`, show the class in locks, one role per seed
    prefix.
