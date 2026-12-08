# Seed chassis: synthesis of the three proposals

Task-ID: WG-6611. Compares `seed-chassis-a.md` (functional application kernel, model/update/view),
`seed-chassis-b.md` (seeds as parameterised modules with signatures and laws) and `seed-chassis-c.md` (the
application is a store of typed relations), checks their claims against Noema `master` at `33687af` and the Eidovra
specification (the `spec/` directory of the Eidovra repository), and recommends one design. Read-only study: nothing
was built, run or tested. "Seed" is used as the round uses it; the name is decision 1.

---

## 1. The problem

The owner wants Noema to produce any application as data: a library of reusable, named pieces (primitives such as an
ordered map or a palette value; capabilities such as undo history, settings, docking panes, import and export;
assemblies such as a desktop shell) that an agent picks by name and combines, with Noema checking that the
combination slots together. "It works because we built it before" must be a checkable fact: the evidence a piece
earned once must carry over to every combination that uses it unchanged, and what a new combination adds must be
small, listed and checked. The **chassis** is the set of contracts every piece plugs into: how state is owned and
composed, how commands, queries, events and effects flow, how undo, persistence, migration, settings, permissions,
diagnostics and UI are provided once, how pieces and combinations are versioned, and which checks run once per piece
and which per combination. The first product is Eidovra (WG-6579, a 2.5D pixel-art studio whose specification is
already written as a functional core); a second, different application proves the reuse.

---

## 2. Comparison

### 2.1 Summary table

| Criterion | A: application kernel (MVU) | B: parameterised modules with laws | C: application is a store |
|---|---|---|---|
| **Statically, once per seed** | Handler types fix read and write sets (generated `Reads`/`Writes` tuples); per-seed effect type with an injection into `chassis.Effect`; empty effect rows; `NoEntry` commands write no document slice; migration chains typed | Same typing facts, obtained by making each seed polymorphic in every type it does not own (host state, effect type, message type); laws as schemas; syntactic `step_total` and "does not branch on `Ctx`" | Delta type per seed (writes only its own tables), view type (reads only what it declared), effect vocabulary per seed; claims over own tables |
| **Re-checked per combination** | Bindings type-check; disjoint names; hook-law evidence for hand-written hooks; reaction graph acyclic; generated objects equal generator output; authority and gate; cross-slice invariants | Signature unification and sharing; each relied law matched by a guarantee (statement equality), status = weakest link; disjoint names; `References[T]` covered by `Deleted[T]` reactions; glue seal check; agent-written cross-seed contracts | `wiring_ok` over manifests (one owner per table, names, stratified reactors, open-relation types, foreign keys, settings, UI, authority); cross-seed claims; migration coverage of referenced key types; run-time invariants |
| **How the per-combination result is enforced** | Shell command and audit over `value` manifests; A concedes a transaction can commit an assembly that does not check (its K2) | Library checker run by the audit over `value` manifests | A `contract` prop `holds (wiring_ok ...)` with `decide` evidence, re-verified by the commit pipeline whenever a manifest changes (manifests are `defn` constants) |
| **Strength of evidence today** | Typing facts real; "proved once about the generator" theorems do not exist yet (section 4) | Typing facts real; parametricity meta-theorem `assumed` until proven (B says so); generator theorems do not exist yet | Typing facts real; frame, separation and undo theorems need the store generalisation and do not exist yet; `decide` on `wiring_ok` is real once written |
| **Kernel impact** | None to start. Proposes K1 (`app` object kind), K2 (`seed`/`assembly` kinds), K3 (host kinds incl. powerbox), K4 (structured `cmdschema` fields) | None to start (one new obligation kind in the evolution layer). Proposes K1 (type-quantified props), K2 (parametricity theorem plus a standing "no type-inspecting primitive" commitment), K3 (powerbox), K4 (structured gate fields, core library) | Proposes generalising `Snapshot`, `Op`, `applyOps`, `diffOps`, `mergeOne`, `rebaseClash` over the value type (touches `Noema/Graph/Object.lean` and the evolution layer); optional `seed` kind; structured `cmdschema` fields |
| **Wiring, example 1 (Eidovra slice)** | 11 listing entries + 3 glue definitions (`eid.pal_locate`, `eid.pal_store`, and `eid.selected_palette`, which is bound but not shown) + 3 hook-law evidence objects = **17** | 14 listing entries + 0 glue + 0 per-combination evidence = **14**, but the slice has no documents and no active-sprite binding (section 4, item 12) | 15 listing entries + a stored-form join and split with a round-trip claim (3, written but not shown) = **18**; the cross-seed claim rests on an unproven library lemma |
| **Wiring, example 2 (second app)** | Text editor: 13 entries + 1 glue (`txt.save_transform`) + 0 evidence = **14** | Table editor: 16 entries + 1 roles value + 1 agent-written contract with evidence = **18** | Table editor: **19** entries + 0 glue; the cross-seed claim reuses the same library lemma |
| **Where host-adapter code lives** | In the assembly (hooks and their law evidence, per combination) | In the owner seed (it provides `PaletteHost` and proves its laws once) | In the referencing seed (a reactor plus an open-relation contribution) |
| **Performance risk** | Low to medium. One state value; dispatch is a `case`; product rebuild is one constructor. Risks: structural sharing and in-place reuse are backend work; views recomputed per frame need content-id memoisation; history snapshots | Lowest at run time if specialisation works (no dictionaries in emitted code); same backend dependencies as A. The specialiser needs a rule not yet registered (section 4, item 9) | Highest. Per command a delta, O(log n) per row in a persistent map, reactor dispatch, run-time invariants; nested Eidovra types become joins over tables; the emitted map's constant factor against Eidovra's `imbl::OrdMap` is unknown. Gains exact change sets for views and GPU uploads |
| **Hot loops, GPU, large state** | Gestures as session previews committed on release; pixel work inside handlers; `Gpu` effects; large `SessionState` is a product | As A; jobs with `ResourceDecl` step bounds | Pixel work inside commands as data-parallel byte operations; tiles as content-addressed rows; GPU cache keyed by tile content id; coarse rows for high-rate session state |
| **Eidovra fit** | Close: its dispatcher is Eidovra's transition.md §2 algorithm. Owner functions become mounts (A decision 6) | Closest: the four-field `AppState` stays, owner functions (`transition.md` §2.2, ADR-0520) are exactly host signatures, registries are generated with the same rules | Weakest: palette moves out of `Sprite` into its own table, owner functions become reactors (crate dependency reverses), nested `Document` and `Sprite` become joins, handlers return deltas |
| **Eidovra ADRs that would change** (estimate from the ADRs the proposals touch, not a sweep of all 625) | 1 new (ARCH tables generated from manifests) + about 5 amended: ADR-0116, ADR-0127, ADR-0149 (registries), ADR-0520 and ADR-0364 (owner function calls become mounts) | 1 new (namespace owners are seed instances; each `AppState` layer generated); none of ADR-0116/0127/0149/0520 changes its rule | 4 new (C's own list) + about 7 amended: ADR-0520, ADR-0364, ADR-0516 (remap becomes a reactor), ADR-0127, ADR-0116, ADR-0121, ADR-0149; plus contracts §3.1 and `raster/palette.md` §6 (palette leaves `Sprite`) and a fix for H7 (section 4, item 7) |
| **Fit with VISION** | Layer-3 definitions authored natively (WG-6584); core contract module like `Layer2.Contract`; async flows as state machines sit uneasily with BRIEF's "concurrent effects through structured tasks or actors" (A says so) | Same layer-3 fit; core stays general (`Noema.Seed.*` names no application); "refuse rather than approximate" built in (named refusals for every failed check); parametricity commitment constrains future kernel work | Reuses Noema's own algebra literally, which VISION favours ("never a parallel model"), but needs a change to `Object.lean` and still re-implements the store as emitted definitions (section 4, item 9); C also opens "application documents as Noema stores" (its decision 10), which fits VISION's "query and change everything through Noema" |

### 2.2 How the wiring was counted

Same rule for all six examples: one per line or binding of the assembly listing (each seed instance, each
requirement or hook binding, each reaction or event binding, each layout, menu, rights, persistence-map, host-mapping
or settings-override line, each claim); plus each definition the agent writes outside any seed; plus each evidence
object supplied for this combination. Domain seeds (`eid.sprite`, `ase.sprite`, `txt.buffer`, `data.table`,
`tab.grid`, codecs) are application code and are not counted. Parameters written inside a seed line are part of that
line. Parts a proposal names but does not show (A's `eid.selected_palette`, C's join and split) are counted.

The totals are close (14 to 19). The difference between the proposals is not how much wiring is left but **where the
host-adapter work sits and how it is checked**: A asks the assembly author for hooks and per-combination law
evidence; B moves the same work into the owner seed, proved once; C moves it into the referencing seed as a reactor.

---

## 3. Where the three agree: the settled core

These points are common to all three and are taken as settled, subject to the owner decisions in section 8.

1. **A seed is a package of ordinary typed objects plus a manifest**, under its own identity prefix, written by a
   commit role confined to that prefix (`Role.prefixes`, `CommitPolicy.writable`, `Noema/Txn/Types.lean`). Kinds are
   primitive, capability and assembly; an assembly is itself usable as a seed.
2. **Single owner per piece of state, enforced by typing.** A's generated `Writes` tuple, B's polymorphism in unowned
   types and C's per-seed delta type all make "a seed writes only what it owns" a kernel typing fact, not a lint.
3. **The composite is generated, never hand-edited**: state, command and query sums (Eidovra's `cmd:<ns>.<verb>`
   mapping of commands.md §1.1 as the naming rule), the dispatcher in the order of Eidovra `transition.md` §2, the
   effect-egress `CmdSchemaDecl` and `Gate.Policy`, the authority manifest, the settings schema. Generated objects are
   checked by regenerating and comparing content ids.
4. **Pure handlers with empty effect rows; effects are returned data** from a closed vocabulary (the general part of
   Eidovra's `Effect`, contracts §5), filtered by `Gate.filter` before any runs, executed by the trusted runtime under
   `Authority.authorize`. No seed holds authority; host authority is the union of what seeds declare, granted only at
   start (`Startup.manifestOf`, `startup_refuses_exceeding`, WG-6427).
5. **Undo is exact restore, never replay** (Eidovra H1); session state is never undone (H6).
6. **Persistence is per owned slice or table, migration per slice** under the `Deploy.migrate` rule (closed
   `Old -[]-> New`, refused on `stateTypeChanged` without one); only data moving between seeds needs an
   assembly-level migration.
7. **Settings, permissions, diagnostics, jobs and timers are chassis services**: settings keys collected from
   manifests, a generated settings form, typed accessors; application rights separate from host authority.
8. **UI is a pure view into WG-6583's typed view model**; a panel can only issue its own seed's commands (by typing);
   panel ids and shortcuts are checked unique per combination.
9. **Concurrency adds nothing to the language**: serial transition, pure resumable jobs guarded by a base revision,
   per-slot or per-row three-way merge in the style of `Merge.mergeOne`.
10. **Versioning by content id**: an implementation id and an interface id; no version ranges; "reusable" is a query
    over recorded assemblies (two different applications, same seed content id, all checks passed).
11. **No kernel change is required for the first increment.**
12. **"Seed" collides** with VISION's seeds (WG-6479) and Eidovra's random `Seed` (`architecture/seeds.md`).
13. **The second application is a settings-heavy editor** (A: text; B and C: tables, "Tabula").

---

## 4. Claims that did not survive verification

Every Noema file and name the three proposals cite exists, with the minor exceptions noted at the end of this section.
The following claims are wrong or not established.

1. **"Pure by typing, therefore total" (A §2; also Eidovra ADR-0015's Consequences).** The kernel proves progress,
   preservation and effect soundness (`run_safe`, `docs/SPEC.md` §4), not termination: `run P fuel` can end in
   `exhausted` (`Noema/Core/Machine.lean`), definitions may refer to themselves (SPEC §3: hashing "terminates on
   cycles"), primitives can fail (`Prim.eval` returning `.error` becomes `.failed`, `Machine.lean` line 103), and
   `Expr.fail` exists at every type. An empty effect row gives purity and determinism, not totality.
2. **B's `step_total` "no `Expr.fail` reachable" as a totality law (B §2.2, §14 "proven (syntactic)").** For the same
   reasons it does not establish totality: checked arithmetic and other primitives fail without `Expr.fail`, and a
   recursive handler can exhaust fuel. The "does not branch on `Ctx`" check is syntactic over the handler body and
   misses a helper that branches on a passed `Ctx` unless it is transitive.
3. **"`find_insert_self` and `find_insert_other` of `Noema.Lib.Map` already give the map half" of the lens laws
   (A §5.3).** The lemmas exist (`Noema/Lib/MapBalance.lean`), but they are about the Lean definitions; `Lib/Map.lean`
   says "the kernel objects are the ingest translation of them". A claim about a seed is `PropExpr.denote`, which runs
   the kernel objects on the reference machine (`Noema/Proof/Prop.lean`), so a correspondence between the Lean map
   and its kernel translation is needed first. `Noema.Lib.Map` also has **no remove**: closing a document, deleting a
   sprite, `Op.remove` in C's run-time store and every cascade need a deletion operation with its laws.
4. **"Proved once about the generator" (A §5.3 and §7, B §5.2 and §14, C §4.3).** No such theorem exists in any
   form. Each is a Lean proof, over `PropExpr.denote`, that the generator's output satisfies a property for every
   manifest: a verified generator. Until each is written, the generated claims carry the evidence actually supplied
   (regenerate-and-compare plus bounded checks), not `proven`.
5. **B's frame theorem (B §5.2: "a command of instance `a` leaves every slot of every other instance unchanged;
   commands of two instances touch disjoint slots and so commute")** contradicts B §5.3, where `ras.palette-commands`
   owns no slot and writes the `sprites` slot through `PaletteHost`. The commutation that B §12 uses to reorder
   commands in merge and replay does not hold for seeds applied to a host. The correct statement is per write set:
   a command leaves every slot outside its (own plus host) write set unchanged.
6. **The palette examples of A and B cover only the easy commands.** `palette.remove`, `.resize` and `.import` must
   count index usage over every cel buffer and every Indexed pixel payload of the target before remapping
   (`raster/palette.md` §8.3 step 4, §8.4 RAS-2, `palette.entry_in_use`). A's hooks (`locate`, `store`) and B's
   `PaletteHost` (`get`, `apply`) have no usage operation, so "three lines over abstract σ" holds for `move`, `add`
   and `edit` only. A's `store` hook also returns `pal.Err`, but a host remap fails with `raster.tile_limit_exceeded`
   or `override.palette_remap_invalid` (§8.4); the error type must be a parameter of the hook, as B's `E` is.
7. **C's slice violates Eidovra H7 (C §16.2).** `prim.id.counters` is declared `document` class, and C states "undo
   removes all five [rows, including the counter] by moving the head". H7: "Undo never lowers
   `ProjectState::id_counters`" (`persistence/history-undo.md` §1). B handles this with an `undo: excluded` slot
   attribute; A does not mention counters.
8. **C's "proven once, needs no wiring" for `tab.grid`'s `inv.category_index_in_range` (C §17.2, §17.4).** The
   invariant reads `cat_palette.palette`, which another seed writes. C's separation theorem (§4.3) covers invariants
   that each of the seed's own commands preserves "under any values of the required relations"; this one is broken by
   `ras.palette`'s commands and restored only by `tab.grid`'s immediate reactor. It is a cross-seed claim that depends
   on `ras.palette` emitting `remapped` with a total map on every length change (an interface claim nobody stated) and
   on no binding re-initialising a palette, so it needs per-combination evidence.
9. **"The generalisation is how the chassis avoids a parallel model" (C §2.1, §13).** Generalising `Snapshot`, `Op`
   and `mergeOne` shares theorem statements, but the running store must still be written again as emitted Noema
   definitions (`chassis.store`, C decision 3) with agreement evidence against the Lean model. That is a second
   implementation with a correspondence obligation, not reuse of the code. B's specialisation claim has a similar
   gap: `Evidence.rewrite` and `Noema.Optimize.checkCert` exist, and `beta-let` and `case-of-constructor` are
   registered rules (`Noema/Rewrite/Rules.lean`), but there is no rule that unfolds a `ref` to its definition with type
   arguments, which removing dictionaries requires; that rule and its soundness proof are new work.
10. **Manifests as `value` objects (A §4, B §3) cannot appear in claims.** `Snapshot.toProgram`
    (`Noema/Graph/Object.lean`) exposes only types, effects, definitions (primitives as their reference definitions)
    and foreign functions, so no `prop` can mention a `value` manifest, and the per-combination checks cannot ride the
    commit pipeline. C's observation is correct, and A concedes the consequence in its K2 row.
11. **Generic laws "in H and T" as single props (A §15.2 "P1..P3: leanTerm, generic in H and T").** `PropExpr.all`
    quantifies over a type through `ValTy`, which has no rule for `Ty.tvar` (`Noema/Core/Safety.lean`), so `all (tvar
    i) body` is **vacuously true**. A law written over an open type would pass any check. Laws must be instantiated per
    structure (B's `lawInstance` route) and the chassis checker must refuse a prop whose types contain `tvar`.
12. **B's slice is narrower than presented.** It has no document level (the `sprites` slot stands for the project),
    no active-sprite or selection binding for the palette panel, and no `document` field on payloads (Eidovra
    commands.md J9). "Left to evidence per combination: none" (B §17.3) is partly because these parts are missing. B's
    slice also sets `undo_limit = 256`; Eidovra's `UNDO_LIMIT_DEFAULT` is 100 (`history-undo.md` §3).
13. **A's history is keyed per document (A §7).** Eidovra's `Transaction` class over several documents is **one**
    entry that moves every changed branch (`history-undo.md` §2, AC-PER-041.2). Per-key entries give one entry per
    document. B's single undoable product satisfies it; C needs undo entries that name several heads (its
    `cap.history` record can, but C does not say so).

Claims checked and found correct, for the record: `DepMap` is parametric while `Snapshot`, `Op` and `mergeOne` fix
`SemObject` (C); host kinds for picker, clipboard and notifications do not exist (`Authority.Kind`, A K3); gate fields
are only `int`, `str`, `path` (`FieldTy`) and the gate has no cross-field constraints (`docs/SECURITY.md`, "Command
gate"); SPEC §6 says programs cannot construct grants (A, B); `callForeign` is restricted to base types and there is
no type-case, so B's parametricity argument has no known counterexample in the kernel (its meta-theorem is still
unproven); `DataVal.decode_encode` exists (B); `Deploy.migrate`, `activate_atomic`, `rollback_restores`,
`commit_reject_unchanged`, `verify_no_upgrade`, `affected_complete`, `reuseDirty_sound` exist as cited. Minor: `Sim.Sched`
and `Meta.Propose` are modules, not definitions of those names; `stateTypeChanged` is a `DeployError` constructor.

---

## 5. Where they really differ, and what each difference costs

| Question | A | B | C | Cost of each |
|---|---|---|---|---|
| How a seed changes data another seed owns | Mount with hooks the **assembly** writes, with laws proved per binding | Host signature the **owner** provides, with laws proved once | It does not: the owner reacts to an event; data is split so each part has one owner | A: evidence per combination, the cost "proved once" was meant to remove. B: the owner seed grows one signature per kind of collaborator. C: data model and crate dependencies change; Eidovra's owner functions (ADR-0520) are rewritten |
| Run-time state | One immutable product value | Same, grouped by Eidovra's four layers | Tables of rows in a run-time store with revisions | C pays per-row overhead and a store generalisation; it gains row-level merge and rebase and exact change sets |
| Where per-combination checks are enforced | Audit and shell | Audit | Commit pipeline, as a `contract` prop with `decide` evidence | A, B: a failing assembly can be committed and is only reported. C: refused at commit, no new pipeline stage |
| Effect confinement | Per-seed effect type with an injection | Parametricity in the effect type | Per-seed effect vocabulary in the result type | All three are typing facts; B's is the most general and needs a meta-theorem to be stated as proven |
| Cross-seed events | Reactions inside the step, chains allowed, acyclic, depth bound | One round after dispatch; reactions cannot emit events | Immediate and deferred reactors, stratified | A: an acyclicity proof per combination. B: simplest, deterministic by construction. C: needed only because C forbids foreign writes; with host signatures the immediate phase is not needed |
| Aggregation over contributors | None | None | Open relations with a declared combinator (`uses` summed, wake by `min`) | A and B cannot express palette usage across several holders (section 4, item 6) without one more hook per holder |
| Undo representation | Per-key snapshots in a history slice | Snapshot of the whole undoable product, slot attribute `undo: excluded` | Moving revision heads | A breaks multi-document transactions (item 13); C breaks H7 (item 7); B satisfies both |
| Kernel asks | Object kinds (`app`, `seed`, `assembly`) | Type-quantified props, parametricity theorem | Store generalisation in `Object.lean` | A's and C's asks change the object model or its core types; B's add a theorem and a prop form |

---

## 6. Recommended design

A hybrid with **B as the backbone**, **A's dispatcher and effect model**, and **C's open relations and
pipeline-carried checks**. C's run-time store is not adopted now.

**From B (the seed model and its laws).**
- A seed is a function from required structures to provided structures. Signatures are dictionary ADTs, laws are
  schemas instantiated per structure and discharged by a new `lawInstance` obligation (a generic Lean proof applied to
  the instance). Reason: it is the only proposal whose cross-seed write path (host signatures provided by the owner,
  Eidovra's owner functions made typed) is proved once in the owner, so reusing a pair of seeds costs a statement
  match, not new evidence; and it changes no Eidovra rule.
- Seeds are polymorphic in every type they do not own, including the effect type. Reason: confinement by typing for
  state, effects and messages with one mechanism.
- State is the product of owned slots grouped by Eidovra's four layers, with `prefs` as a persistence attribute and
  `undo: included | excluded` per slot (id counters excluded, H7). The undoable part is one product, so one top-level
  command or `txn.apply` over several documents is one entry (AC-PER-041.2).
- `References[T]` with a required reaction to `Deleted[T]` (Eidovra S10 as a coverage check); named refusals for
  every failed check; auto-wiring only for chassis services.
- Frame theorem restated per write set (section 4, item 5).

**From A (the application kernel).**
- The application tuple `⟨S, C, Q, init, step, query, view, invariants⟩`, `step` with the empty effect row returning
  effects as data, and the dispatcher steps of A §6.2 (authorize, validate, precondition, dispatch, reactions,
  services, egress, finalise, invariants). Reason: it is Eidovra's `transition.md` §2 already, and dry run, egress
  checking and replay follow from it.
- The closed `chassis.Effect` vocabulary mapped to host kinds (A §6.5), per-seed effect injections generated.
- Gestures as session previews committed on release (A §7, Eidovra ADR-0956); persisted slice records keyed by seed
  instance and slot so files are portable between applications that share seeds (A §8.1).
- Exact content-id pins with an interface hash, and the obligation that generalising app code into a seed preserves
  the first app's behaviour (`obsEq` of the old and new composite `step`, A §12.1).

**From C (contributions and enforcement).**
- **Open relations** with a declared associative and commutative combinator, for anything many seeds contribute to:
  palette usage counts (`uses`, summed: this closes the gap of section 4, item 6 without a hook per holder), wake times
  (`min`, Eidovra `WAKE_SOURCES`), settings keys, panels, menus, file formats, rights.
- **Manifests as `defn` constants** of a library type, and **per-combination checks carried by a `contract` prop**
  `holds (chassis.wiring_ok [manifests] bindings)` with `decide` evidence, so the commit pipeline refuses an assembly
  that does not check and re-verifies it when any manifest changes. Reason: section 4, item 10.
- Compatibility computed from interface ids; the assembly **lock** object listing interface id, implementation id and
  evidence status per instance; content ids computed at save, not per commit.

**Event semantics.** One round of reactions after dispatch, in instance-name order, each writing only its own slots
and emitting no events (B). Same-transaction consistency between owners goes through host signatures inside the
command, so C's immediate phase is not needed.

**Not adopted now.** C's generalised run-time store and the change to `Object.lean` (revisit with decision 13); A's
`app`, `seed` and `assembly` object kinds; type-quantified props; the powerbox; structured gate fields. None blocks the
first increment.

**Two extra rules the verification forces.** The chassis checker refuses any prop whose types contain `tvar`
(section 4, item 11). Handler termination is not claimed from typing: handlers carry `ResourceDecl` step bounds and fuel
exhaustion maps to a typed internal error (decision 27).

**Why this is coherent.** B and A describe the same runtime shape (a pure step over a generated product); B supplies
how seeds are typed and how their evidence composes, A supplies the runtime contract that Eidovra already specifies.
C's open relations are one more kind of provided structure (a contribution with a combinator law), and C's prop is
only the place where B's combination checker runs. Nothing from C requires its store model.

**The examples under the hybrid.** Eidovra slice: B's assembly plus an active-sprite context binding, a document
seed, and `ase.sprite` contributing to `ras.palette`'s `uses`; `PaletteHost` gains no usage operation. Second app:
Tabula (B and C), whose `data.table` provides `PaletteHost` for category sets and contributes to `uses`, so the
palette is reused on a second, unrelated host at the same content id.

---

## 7. Tasks to build it, in dependency order

Each item depends on the ones it names. No durations are given. Decisions 1 to 5 (section 8) come before item 1, since
the name and the manifest form fix object ids.

1. **Primitive seeds of the Eidovra slice.** `prim.ordmap` over `Noema.Lib.Map`, after adding removal with its laws
   and the Lean-to-kernel correspondence of section 4, item 3; `prim.idalloc` (law `fresh`, counters `undo: excluded`);
   `ras.palette` value model (`Palette`, `PaletteIndexMap`, `apply_add/remove/move/edit/resize/sort/import`, laws
   `len_bounds`, `map_valid`, `map_preserves_colour`, `canonicalise_idem`). Needs only the native authoring interface
   (WG-6584).
2. **Primitive seeds of the second app.** `io.csv` (`Format` with `round_trip_representable` and named refusals) and
   the table value types. Depends on item 1 (`prim.ordmap`, `prim.idalloc`).
3. **Manifest library type and combination checker** in `Noema.Seed.*`: manifest as a `defn` constant,
   `wiring_ok`, the `contract` prop route, the audit rule, refusal of props over open types. Depends on decisions 3
   to 5.
4. **Signatures and the `lawInstance` obligation kind** (`Noema/Evidence/Obligation.lean`), with `Component`,
   `Panel`, `Codec`, `Format`, `KeyedMap`, `IdAlloc`, `PaletteHost` and the open-relation signature. Depends on item 3.
5. **Wiring generator**: state product by layer, command and query sums, dispatcher (section 6), effect injections,
   egress `CmdSchemaDecl` and `Gate.Policy`, authority manifest, settings record, persisted layout, lock object; the
   regenerate-and-compare check. Depends on items 3 and 4.
6. **Chassis service seeds**: permissions, diagnostics, settings, jobs and timers (wake as an open relation by
   `min`), history (one undoable product, `undo` attribute), persistence (slot records, `DataVal` codec). Depends on
   item 5.
7. **Capability seeds of the slice**: `ase.sprite` (slot, `sprite.create`, provides `PaletteHost` with an error
   parameter, contributes to `uses`) and `ras.palette-commands` over `PaletteHost` and `uses`; a document seed with the
   `document` payload field (J9) and an active-sprite context. Depends on items 1, 5 and 6.
8. **Eidovra codec seed** for the fixed stored forms (S5 sprite object, postcard, BLAKE3) with per-type evidence.
   Depends on item 6 and decision 19.
9. **UI seeds**: `Panel` signature, `ui.panel.palette`, `ui.shell.desktop` with the dock. Depends on item 5 and WG-6583.
10. **The Eidovra slice assembly and lock**, emitted as Rust and agreeing with the reference machine; the Eidovra
    ADR of decision 26. Depends on items 7 to 9, WG-6288, WG-6291 and WG-6581 (ADR-0015 build order item 2).
11. **The second app, Tabula**: `data.table` (provides `PaletteHost` for category sets, contributes to `uses`),
    `io.import-export` with fixed roots, `ui.panel.table`, the generated `ui.panel.settings`, assembly `tabula.app`,
    reusing every shared seed at the content id item 10 locked. Depends on items 2, 6, 9 and 10.
12. **Reuse records and the admission rule**: the query "same content id, two assemblies with different domain seeds,
    all checks passed" over locks; library publishing role. Depends on items 10 and 11.
13. **Generator theorems** (frame per write set, lens laws of generated projections, history correctness, one-round
    reaction determinism), each raising the corresponding generated claim from its bounded status. Depends on item 5;
    blocks nothing above.
14. **Measurements on Eidovra's budgets** (AC-PERF-012.1 stroke commit, AC-PERF-013.1 undo latency, AC-PERF-013.2 undo
    as a pointer change): dispatch, product rebuild, view memoisation, history sharing. Measured, not estimated.
    Depends on item 10.
15. **Owner-gated kernel and trusted-base work**, each only after its decision: parametricity theorem (decision 15),
    type-quantified props (14), host kinds and powerbox (16), structured gate fields (17), `app` object kind (13), store
    generalisation (12). None blocks items 1 to 14.

---

## 8. Owner decisions

Merged from A's 12, B's 14 and C's 15, de-duplicated, plus one raised by the verification (27). Marks: **one-way**
(hard to reverse once data or ids exist), **kernel** (changes `Noema/Core` or `Noema/Graph/Object.lean`), **trusted
base** (authority, gate or runtime trust).

1. **Name of the reusable unit** (B D1, C 12, collision). "Seed" already means the regenerable description of a store
   (VISION, WG-6479) and Eidovra's random seed. Recommendation: rename the unit to **kit** and keep VISION's "seed";
   three meanings of one word in the same store and the same product invite wrong queries and wrong ids. **One-way**:
   the name becomes an id prefix of every committed object.
2. **Adopt the hybrid of section 6** (A's model, B D2, C 1). Recommendation: adopt; it keeps Eidovra's architecture,
   proves cross-seed laws once in the owner and enforces combination checks at commit.
3. **Where the chassis lives** (A 1, B D14). Recommendation: manifest types, checker, generator and generic theorems
   in the core as `Noema.Seed.*`, general and free of application names (precedent `Noema.Layer2.Contract`); UI
   signatures with the view-model plugin (WG-6583); seeds only in the store.
4. **Manifest representation** (A 3/K2, C 4/proposal 2). Options: `value` object, `defn` constant, new `SemObject`
   kind. Recommendation: `defn` constant, since only definitions can be mentioned by claims (`Snapshot.toProgram`); no
   new kind. A new kind would be **one-way, kernel**.
5. **Per-combination checks as a `contract` prop with `decide` evidence** (C 8), versus audit only (A, B) or a new
   pipeline stage. Recommendation: the prop; it is refused at commit and re-verified on change with no new stage.
6. **Cross-seed writes** (A 6). Recommendation: single owner per slot; foreign writes only through a host signature
   the owner provides with its laws (Eidovra owner functions, ADR-0520, kept); no assembly-written hooks except where a
   signature does not exist yet.
7. **Granularity** (B D7, A 10 second half). Recommendation: keep two seeds apart while a second host of their
   signature is plausible; add an operation to a host signature only when two assemblies need it.
8. **Event semantics** (C 5). Recommendation: one round after dispatch, name order, reactions write only their own
   slots and emit no events; no immediate phase.
9. **Open relations** (C §2.4). Recommendation: adopt for contributions (usage counts, wake, registries), each
   combinator with an associativity and commutativity claim.
10. **Lifetime classes** (C 6, A §5.1, B §5.1). Recommendation: Eidovra's four layers, `prefs` as a persistence
    attribute, `undo: included | excluded` per slot; adding a layer is an owner decision. **One-way** for persisted data.
11. **Undo strategy** (A 7, B D8). Recommendation: exact restore of the whole undoable product, one entry per
    top-level command or transaction across documents, counters excluded; never inverse commands. Revision head moves
    are an allowed representation inside the history seed.
12. **Generalise Noema's store model over the value type and run applications on it** (C 1, 2, 3). Recommendation:
    not now; the application state stays a value. Revisit together with decision 21 if application documents are to be
    Noema stores. **Kernel** (touches `Object.lean` and the evolution layer).
13. **An `app` object kind** (A 2/K1). Recommendation: not now; the emitted program runs the application and no
    `Deploy` theorem about applications is needed by the first slice. **One-way, kernel.**
14. **Type-quantified propositions** (B D3/K1). Recommendation: `lawInstance` instantiation now, with props over open
    types refused; add `allTy` only if law-instance object counts become a measured problem. **One-way, kernel.**
15. **Parametricity theorem and the standing commitment that no kernel primitive inspects types** (B D4/K2).
    Recommendation: adopt the commitment now and prove the theorem as owner-gated work; until then confinement is a
    typing fact with its meta-theorem `assumed`. **One-way, kernel, trusted base** (it constrains every later kernel
    change).
16. **User-chosen files and new host kinds** (A 4/K3, B D5/K3). Recommendation: fixed roots granted at start for the
    slice and the second app; host kinds for clipboard, notifications and open-external added when an application
    needs them; a powerbox only with its own security design, since SPEC §6 says programs cannot construct grants.
    **Trusted base**; the powerbox is **one-way**.
17. **Structured effect payloads and gate fields** (A 5/K4, B D6/K4, C 7). Recommendation: flatten into `int`, `str`,
    `path` with Noema validators before the gate; extend `FieldTy` when a flattening loses a check the gate should make.
    **Trusted base** (gate and its C mirror).
18. **Versioning and compatibility** (A 9, C 9, B §13). Recommendation: exact content-id pins, interface id versus
    implementation id, compatibility computed, no declared ranges.
19. **Persisted encoding and keying** (A 8, B D9, C 10). Recommendation: records keyed by seed instance and slot;
    Noema's canonical `DataVal` encoding as the default codec; Eidovra keeps its specified pack, postcard and BLAKE3
    forms through a codec seed with per-type evidence. **One-way** for files users hold.
20. **When content ids are computed** (C 11). Recommendation: at save, not at every commit.
21. **Application documents as Noema stores** (C 10). Recommendation: not for Eidovra, whose format is specified;
    revisit for new products together with decision 12.
22. **Auto-wiring** (B D10). Recommendation: automatic for chassis services, explicit for host signatures and context
    bindings.
23. **Asynchronous flows** (A 11). Recommendation: protocols as small state machines in session slots for the first
    assemblies; revisit with WG-6291's actor semantics.
24. **Run-time extensibility** (B D11). Recommendation: out of scope; assemblies are fixed at build time.
25. **Library location, publishing and admission** (B D12, C 15). Recommendation: one shared library under the unit's
    prefix, one commit role per seed prefix; `boundedVerified` admitted and shown in every lock.
26. **Eidovra's adoption** (A 12, C 13). Recommendation: author the WG-6579 slice through the chassis from the start,
    with one Eidovra ADR stating that namespace owners are seed instances and each `AppState` layer's contents are
    generated, plus the ADR-0015 amendment of decision 27; no other ADR changes its rule under the hybrid.
27. **What "total" means for handlers** (new, section 4 items 1 and 2). The kernel does not guarantee termination,
    yet Eidovra REQ-ARCH-040 and ADR-0015 rely on it. Recommendation: every handler carries a `ResourceDecl` step bound;
    fuel exhaustion and primitive failure map to a typed internal error with the state unchanged; amend ADR-0015's
    Consequences to say purity and determinism come from the kernel and totality from these bounds.
28. **What counts as proven reusable** (A 10, B D13). Recommendation: a second application with a different domain
    seed instantiates the seed at the same content id and every per-combination check passes; recorded in the lock.
29. **The second application** (C 14). Recommendation: Tabula, the table editor; it reuses the palette on an unrelated
    host and exercises settings, import and export paths the slice does not.
