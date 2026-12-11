# The Noema language: synthesis of the three proposals (WG-6688)

Task-ID: WG-6688 (synthesis of `noema-lang-a.md`, `noema-lang-b.md`, `noema-lang-c.md` and their slice directories,
all carried on this branch).

**Status and method.** Docs only. No parser, elaborator or printer exists, and none of the 18 slice files has been
parsed, elaborated or kernel-checked by any tool (B ships `termcheck.py`, which checks term grammar only). Every
measurement below is of text. Kernel facts were checked by reading `Noema/Core/Syntax.lean`, `Noema/Graph/Object.lean`,
`Noema/Txn/Pipeline.lean` and `Noema/Txn/Types.lean` (section 7 lists what was confirmed). Work is referred to by its
Workgraph key. Nothing is built until the owner decides (section 6).

---

## 1. Recommendation

Adopt **one language with three tiers over one canonical form**, B's skeleton with C's spec vocabulary and gating, and
none of A's relational machinery in the language itself.

- **Tier 0, canonical terms (B).** Every layer-3 object, of all 17 kinds, is one Prolog clause whose term is derived
  from its Lean declaration by one rule (`ctor f1..fn` is `ctor(F1..Fn)`). It is context-free, total and always
  accepted. It is also the next clause family of `.nmseed` (`docs/design/native-seed.md`, "Where the layers go next",
  item 1), so the native seed and the language are one format.
- **Tier 1, syntactic sugar (B, with C's clause and note shapes).** Binder names, equations with pattern heads,
  conditional chains, let sequences, declarators, holes and refusals. Needs only the binder structure, no types.
- **Tier 2, typed sugar (B and C agree it is needed).** Constructor names, literal elision, operators, array literals,
  type-argument omission, through one expected-type pushdown elaborator built on `Noema.Check`. Always optional:
  Tier 0 is the fallback for any object, so a failure costs readability, never an object.
- **Spec vocabulary (C).** REQ, AC, TEST, INV, ADR and `kind:name` ids are a lexical class that maps to the WG-6671
  ObjIds (`type:Rgba8` is `eid.type.Rgba8`). ACs and INVs are claim clauses; a TEST is a clause that lists the ACs it
  verifies; a command is gated by tests, and the gate becomes the transaction's `requiredProps`.
- **From A, only what the slices supported:** each predicate is a total function with one clause per constructor
  (B's S2 shape), the `nondet` rule form belongs to the translator and is better served by the existing Datalog
  engine, and the hole inventory (A has the most explicit holes in bodies: 19). Modes and determinism are **not**
  adopted: A's own section 9 reports that no slice needs backtracking, that 90 percent of heads use functional
  notation, and that the result is "a functional language in clause clothing".
- **Spec edit that makes behaviour mechanical** (section 3): fixed-form decision tables for `cmd:` and `qry:`, text
  tables with a precedence column for `ui:`, tagged formula blocks for numeric passages, and a `Gating`, `Effects`,
  `Limits` and per-type `Generator` field. Without these the translator yields types, signatures, links, tests and a
  hole ledger, not an application (all three proposals reach this independently).

Why not each proposal alone: A pays for a mode and determinism checker that no slice uses and has the weakest print/parse
argument (clause boundaries in a sidecar). C has the right vocabulary and the cheapest elaborator but no infix, no
constructor elision (verbose: 1,720 to 2,080 tokens for sprite.create, the largest of the three) and prints
type-argument omission through an elaborator anyway. B has the strongest exactness argument and the least verbose
text but, alone, has no spec-id class and its `$`-relative atoms differ from WG-6671's id scheme.

---

## 2. Comparison on the same slices

### 2.1 Grammar size

| | A relational | B store-first | C spec-first |
|---|---|---|---|
| Lexical classes | 7 | 4 (+ `end`) | 7 (incl. SPECID) |
| Syntactic productions | 8 | 6 (Prolog's own) | 16 distinct (18 lines) |
| Operators | 21-row fixed table | 40 reserved, 28 exercised | none (infix deferred; `u32.add(A,B)`) |
| Keywords or declarators | 14 `item` keywords, about 12 reserved functors | 8 declarators, 12 expression formers (reserved atoms) | about 30 reserved functor heads |
| Sugars or departures to count | modes, determinism, sidecar | 11 sugars, each with a stated inverse | type-argument omission, projection, head sugar |
| Prolog fidelity | `as`, `=>`, modes are not Prolog; no run-time logic variables | Capitalised functor atom is a departure; otherwise standard operator-precedence Prolog | `=` is one-way unification; `->` chains double as `case` |

### 2.2 Measured size, normalised

Each proposal self-reports sizes with its own tokenizer (A 6,447, B 4,374, C 5,249 tokens). One common tokenizer was run
over all 18 files (strings, quoted atoms, numbers with suffix, dotted words, multi-character operators and single
punctuation as one token each; `%` comments removed first). Script: `count.py` in the session scratchpad, run once per
directory; reproduced here in method only, not committed. Normalised totals:

| Proposal | Files | Code bytes (no comments) | Code lines | Tokens | Self-reported tokens |
|---|---|---|---|---|---|
| A | 8 (incl. `common.nm`, `translate.nm`) | 23,894 | 357 | 6,450 | 6,447 |
| B | 6 | 18,275 | 317 | 4,877 | 4,374 |
| C | 6 | 23,406 | 386 | 5,938 | 5,249 |

The slice choices differ (different query, different UI surface, different numeric function), so totals do not compare
the languages directly. The three slices that are the same content in all three:

| Slice | A tokens (bytes) | B tokens (bytes) | C tokens (bytes) | What differs in scope |
|---|---|---|---|---|
| RAS palette model | 1,162 (4,473) + 152 shared types | 1,085 (3,917) | 1,018 (3,675) | all state AC-RAS-020.1, .4 and evidence; C adds TEST-RAS-020 and 028 clauses |
| `cmd:sprite.create` and gating | 1,383 (5,291) | 1,820 (7,263) | 2,075 (8,453) | B and C write the gate and links in full; C adds 8 TEST clauses and 8 refusal facts; A narrows Sprite to 11 of 17 fields |
| timer-wake effect | 481 (2,270) | 521 (1,806) | 408 (1,830) | A and C carry the closed `Effect` ADT and cmdschema; A's 13 payload types are holes |

Reading: on equal content the three are within about 15 percent of each other on tokens, except sprite.create where the
gap (1,383 against 2,075) is mostly what each chose to state (A leaves the gating TESTs as links and holes; C states
eight tests and its explicit-prim call syntax adds tokens). **Size does not discriminate between the proposals.**
Tokens per code line are 18.1 (A), 15.4 (B), 15.4 (C). The Python-builder baseline (`slice.py`, 442 lines) is cited by
A, B and C as 2 to 4 times larger for less content (no claims, links or gates), which is the comparison that matters.
B's canonical-to-sugar measurement (2.03 and 2.36 times on two definitions) is the only measure of Tier 2's worth, and
two definitions is a sample, not a result.

### 2.3 Exactness, names, holes, links, tests

| Question | A | B | C |
|---|---|---|---|
| Objects to text to objects (same content ids) | Asserted; depends on a complete `nm.Surface` sidecar value per definition; kernel-term fallback prints any object | Stated and argued (T1 to T5); holds for all objects, ill-typed drafts included, because every sugar has a context-free fallback; parse takes the snapshot | Stated (P1), total because of the `object/2` fallback; provable by the induction used for `unquote_quote*` in `Noema/Meta/Quote.lean` |
| Text to objects to text | By canonical layout | Only on formatted text (T2); other text normalises | Only on canonical text; `noema check` refuses non-fixed points (P2) |
| Binder and field names | Sidecar `nm.Surface` value | `<id>#names` note, binder pre-order, `_` for unused; shadowed use prints as `#k` | `#names` note, created only when a name differs from the default |
| Holes | `hole("reason")` is `fail ty "nm.hole:reason"`; emission refuses a reachable hole | `hole(T)` is `fail T "hole"` plus derived `#holes` note | `hole(Msg)` is `fail τ "hole: Msg"` plus marker note |
| Refusals | `refused(Subject, Rule, Reason)` as a `nm.Refusal` value | `refused(T, "code")` in a body; `refused(Code)` note on the spec object for a unit | `refused(Id, Code, Why)` fact (note); gating makes a refused claim block the command |
| Spec links | `link(subject, rel, [ids])` as a `value` of ADT `nm.Link` (no dependency edge) | `note` with a schema (`satisfies`, `verifies`, `gate`, `assumes`, `surface`, `emit`, `doc`); a note's `target` is a real dependency edge | notes whose text is a clause (`implements`, `errors`, `undo`, `gates`, `surface`, `target`) |
| Tests | claims (`property`, `contract`) with `decide` or `bounded` evidence | `contract` claims plus `evidence(...)` clauses and a `verifies` note | AC is a clause, TEST is a clause listing the ACs it verifies, `evidence/2` |
| Gate to `requiredProps` | `gated_by` links | `gate([TEST..])` note | `gates(cmd, Tests)` note |

### 2.4 Elaborator, trusted base, expressiveness gaps, path to emit

| | A | B | C |
|---|---|---|---|
| Elaborator | Largest: clause compile to `case` or `ite` with clause boundaries recorded, mode and determinism checking, result-type mapping | Medium: one pushdown function for four typed sugars over `Check.infer`, `checkArgs`, `checkAlts` | Smallest: name resolution, plus type-argument recovery added after the slices showed explicit arguments unreadable |
| Trusted-base impact | None if outside `Noema.Core`; kernel rechecks every commit | Same; a derive handler generates printer and parser from the Lean inductives | Same; printer with `Noema.Project`, parser as a front end to the transaction API |
| Could not express | Generated tables (`lin16`, `cbrt15`), cel pixel buffers (Sprite 11 of 17 fields, MenuContext 10 of 41), prose algorithms, test generators; recursion across items only through `ref` | `OrdMap`, `Vector`, 128-bit ids, private constructors, tiled `PixelBuffer`, rich host command payloads, random tests, 3 of 6 gating claims, floats | Sampled criteria, 16.7M-case exhaustive criteria, private constructors, transcendentals, effects with byte payloads, `OrdMap`, `Id<T>`, structural equality |
| Path to Rust | WG-6291 over WG-6288; predicates become functions, `nondet` a `Vec` | WG-6288 must fix type shape, id to path, `array` representation, and whether notes are in the build hash | `type:Command`, `step`, `type:Effect`; roots chosen by link facts; command registry generated from `surface/3` |
| Path to WGSL | `link(.., gpu, kernel(map, workgroup(64,1,1)))` | `emit(wgsl(function))` note; `u8` widened to `u32` | `target(shader:.., wgsl, entry(..), layout(type:..))`; layout derived once for host and shader |
| Path to host | Closed `effect` ADT plus `cmdschema`; view model WG-6583 | `step` returns commands, gate filters, `view` returns a typed ViewModel, rich effects flattened to `int/str/path` by `lower_effect` | Same; effect-result re-enters as a `Command` |

---

## 3. Spec gaps, consolidated

Sources: A section 11 (`C1` to `C7` there), B section 8.2 (`assumes` keys), C section 8 (`C1` to `C14` there). Labels
here are by passage. "Agree" counts how many of the three raised it independently.

| Passage and ids | Gap | Raised by |
|---|---|---|
| `sprite.md` section 1, `cmd:sprite.create` Errors; REQ-ASE-404, AC-ASE-404.1 | Order of validation when several checks fail; the slices follow the Errors line | B, C (A: error ordering held as holes). Agree: 2 |
| REQ-ASE-401, AC-ASE-401.1, ADR-0152, `identity.md`, `types.md` section 3 and 3.2, `contracts.md` 6.2 | Which ids are allocated and in what order; counter increments (stated only in an example); the background layer's name | A, B, C. Agree: 3 |
| REQ-ASE-497, 498, 499 versus `Satisfies` of `cmd:sprite.create` (REQ-ASE-400, 401, 404) | Gating by `Satisfies` misses the REQs that constrain creation without naming it; B lists all six by hand; A asks whether error-only REQs gate | A, B, C. Agree: 3 |
| REQ-ASE-498, REQ-ASE-499; `err:sprite.pixel_budget_exceeded` | Listed for create but unreachable (at most 16,777,216 pixels against a 67,108,864 budget) | B, C. Agree: 2 |
| `sprite.md` Semantics, ADR-0453 | What an `Option<Rgba8>` background means for Grayscale and Indexed | B |
| AC-ASE-497.1, 400.2, 401.1, 499.1, AC-RAS-013.2, 020.2, 020.3, TEST-ARCH-135; `architecture/seeds.md`, `contracts.md` 12 | "N random cases" and "every limit" have no generator, seed convention or limits table, so no evidence form is derivable | A, B, C. Agree: 3 |
| `panel-registry.md` section 2 (`ui:statusbar.app`); `view-models.md` 3.3; `palette-remap.md`; REQ-UI-824, 825, AC-UI-824.1; `qry:app.status` | Status text has four strings and no precedence and no source for `Saving...`; reason text for four predicates is missing; the "used by 14 pixels in 3 cels" sentence needs a cel count and a plural rule; no view-model types exist, only layouts | A, B, C. Agree: 3 |
| ADR-0015, `data-model/identity.md`, `contracts.md` numerics | Kernel image of `OrdMap`, `Vector`, `Id<T>` (64 or 128 bits), `[T; N]`, `usize` and `isize` width; `qry:job.list` needs an ordered job table | B, C (A narrows the data). Agree: 2 |
| INV-RAS-010, INV-RAS-020, `Palette::new`, `PaletteName::new` | "Every value" invariants rely on Rust privacy; the kernel has none. Restate as invariants of reachable states | B, C. Agree: 2 |
| `contracts.md` section 5, `eff:WriteBlob` (cited in SCN-04, undefined), `eff:WriteFiles` (`platforms/types.md`), 13 effect payload types | Which effects a command emits is not stated per command; one effect is undefined; byte payloads and rich enums have no `cmdschema` field type (`FieldTy` is `int`, `str`, `path`) | A, B, C. Agree: 3 |
| `transition.md` section 2.3 step 1 and "earliest contribution"; AC-ARCH-045.1 | `WAKE_SOURCES` is a trait-object list, not data; equal-time tie-break unstated | A, B. Agree: 2 |
| `colour-modes.md` 8.2, 8.4, 8.5; AC-RAS-013.1, 013.3, 031.4, 031.6, 021.3, 021.6; `compositing.md` sections 3, 8.3, 16; `palette.md` sections 6 and 8.8 | Rounding of `lin16` and `cbrt15` (half-even) against Q-format shifts (floor); 50-digit generation rule for tables; domain of `divr` unstated (all calls non-negative); the 2^24 bound asserted without derivation; AC-RAS-031.4 samples three values of `cs`; `atan2` in f64 for Hue sort; index at or beyond `old_len` in a `PaletteIndexMap`; `PaletteName` whitespace character set (AC-RAS-020.2) | A, B, C. Agree: 3 (each on a different subset) |
| `crate-graph.md`, ADR-0015 | Which type is a Rust `struct` and which an `enum`, and which functions are public, is convention only | B |

### 3.1 The shared finding: behaviour in prose yields holes

All three reach the same wall. C: translating `cmd:` and `qry:` gives a signature and a hole body, "about 660 command and
query bodies" (480 plus 185 in WG-6671) that are authoring, not translation. B: only 41 of 480 `### cmd:` sections carry a
`**Semantics**` paragraph, and the rest is other prose (the status-bar table, numbered finalisation steps). A: the finalise
steps from 2a onward, error ordering across the command set and the test oracles are typed holes. Types, signatures,
error lists, limits, links and test structure translate by rule in all three. **The language cannot make the spec mechanical;
only a spec edit can.** That edit may be made because it changes no decision:

| Fixed form | Where | What it contains | Makes mechanical |
|---|---|---|---|
| Decision table | every `cmd:` and `qry:` | Ordered rows `# \| when \| outcome`; `when` is a boolean formula over payload and state; `outcome` is an `err:` id or the new state, receipt and effects as a constructor expression; first matching row wins | check order, the whole handler body |
| Text table | every `ui:` surface | Rows `precedence \| condition \| text template`; a plural rule per template; the typed view-model variant list per `States` table | view-model functions (status bar, palette remap) |
| Formula block | numeric and shader passages | A fenced block tagged `noema`, self-contained with a signature and types, beside the existing Rust or pseudo-formula (`colour-modes.md` 8.2 and 8.4, `compositing.md` 8.1 to 8.3, `palette.md` 8.8, `gpu-shaders` section 5 steps 4 to 7) | `colour.oklab`, over, luma, `divr`, shader bands |
| `Gating` field | every `cmd:` | The REQs whose ACs constrain the command, including those that only constrain its class | gating without the miss shown for REQ-ASE-497, 498, 499 |
| `Effects` field | every `cmd:` | The `eff:` ids the command may emit | the step function's effect list |
| `Limits` table and `Generator` | per area, per type used in a property test | Numeric limits; `gen_T: Seed -> u64 -> T` with the seed convention of `seeds.md` | sampled ACs become `bounded` evidence with generated rows |
| Totality notes | `Id<T>`, `OrdMap`, `usize`, fixed arrays | One stated kernel image each | the type mapping with no refusal |

Cells of the decision and text tables are Noema expressions (Tier 1 and 2 text), so the spec carries the language only in
cells and tagged blocks, not as a second spec. Whether the spec may carry the language at all is decision D11.

---

## 4. What each proposal gets wrong or leaves open

- **A.** The relational stance is not used: `nondet` appears only in `translate.nm`, out-mode arguments are written
  functionally, and logic variables are dropped because the kernel has none. The mode and determinism checker is cost with
  no slice that needs it. Its `fail`-as-guard design (first matching clause commits) is a different semantics from B's
  exhaustive per-constructor equations, and the kernel `case` is exhaustive, so a det predicate whose last clause is not
  total must be rejected; B's shape avoids the rule. A's `value`-typed links give no dependency edge, which impact analysis needs.
- **B.** The slices are the thinnest on behaviour (3 of 6 gating tests have no claim, a few holes, PixelBuffer a uniform
  placeholder), so its small size is partly narrow scope. Print and parse take the snapshot as an argument; the canonical
  form stays context-free so no object is lost, but typed sugar is only as good as one shared pushdown function. Comments are
  refused by `fmt`. The `$` relative atom is the one sugar B itself marks "cut first".
- **C.** Spec-first holds for structure and fails for behaviour (its own section 12). Gating by rule is incomplete without a
  spec edit. The surface has no infix and no constructor elision, so tokens per slice are highest. Its P2 equation holds only
  for canonical text, like B's. A one-sidecar-note-per-definition cost is acknowledged.

---

## 5. Recommended design

### 5.1 Surface

Prolog term syntax (B's six productions and four token classes), plus C's SPECID class. One clause is one object (plus
derived annotation notes). Operators: start from the 28 B exercises; the other 12 stay reserved. A capitalised word directly
before `(` is a functor atom (constructors), the only departure from standard Prolog lexing. File-level scope directive and
`$` relative atoms are alternatives (decision D4).

### 5.2 Mapping, exactness and sidecars

| Kind | Form |
|---|---|
| All 17 `SemObject` kinds | Tier 0 canonical clause, derived from the Lean inductives by a derive handler, so a kernel kind added later is writable the day it exists |
| type, defn, claim (contract or property), host command schema, note | Tier 1 and Tier 2 sugar forms (B section 4.2) |
| spec link, test link, gate, emit, assumption, surface, doc, refusal | `note` objects whose text is the canonical clause of a fixed schema; id `<target>#<kind>`; dependency edge to `target` |
| evidence | canonical clause; written by tools |
| names (binder, field) | `<id>#names` note, annotation class |

Exactness, stated as C and B state it, with their fallback structure:

- Objects to text to objects gives identical `contentIdOf` and `snapshotId` for **every** object, because Tier 0 is always
  available and context-free. This is the correctness property and the first gate.
- Text to objects to text gives identical text for **canonical** text (the output of `noema fmt`); other accepted text
  normalises layout and sugar choice but never changes objects. The criterion's literal wording ("parse, print gives identical
  text") is therefore met for canonical text; D8 asks the owner to accept that reading.

### 5.3 Holes, refusals and the application's completeness

A hole is `fail ty "hole:<reason>"` plus a `#holes` marker note, and emission refuses a hole reachable from an emitted
root, listing them. A refusal is a note with a code, the spec position and the reason, on the spec object when a unit cannot
be translated and in a body when a definition exists but its body is refused. **A complete application is an emitted
closure with zero holes and zero refusals**; the counts per spec area are the hole ledger, queried by Datalog
(`refusal(Spec, Code)` and `hole(Def)`).

### 5.4 From a program to Rust, WGSL and the host

All three agree on this and add no emitter of their own:

1. Parse and commit as one transaction; the kernel checks every definition. The front end builds `requiredProps` (below).
2. Roots: the application `step : State -> Command -> (State, array(Effect))`, `view : State -> ViewModel`, each shader
   entry. The root set is the build manifest, one `emit(Target)` note per root.
3. Rust through WG-6288 (target contract) then WG-6291 (emitter). WG-6288 must state: struct versus enum shape of a type,
   id to path, `array` representation, and that `#names` notes are part of the build hash (renaming a binder or field changes
   emitted Rust with no definition change; B names this as its second risk).
4. WGSL through WG-6580: definitions marked `emit(wgsl(..))` stay in the integer fragment (`u8` widened to `u32`); agreement
   with the reference machine over the `decide` inputs is the evidence. WG-6582 supplies exact floats only for the OKLab
   tables and the Hue sort.
5. Trusted egui/eframe/wgpu host (WG-6581, WG-6583): `step` returns data commands, `Noema.Gate.filter` applies default deny
   over the `cmdschema`, `view` returns a typed ViewModel that egui renders, input events re-enter as `Command` values.
   Rich effects are flattened to `int`, `str`, `path` fields by a stated `lower_effect` (no kernel change).

### 5.5 Gating, and one trust point the proposals did not state

Confirmed in `Noema/Txn/Pipeline.lean` and `Types.lean`: `requiredProps : List PropId` is a per-transaction field. The kernel
checks that each id resolves to a `prop` in the resulting snapshot (`requiredMissing` otherwise) and raises a `.required`
obligation that must be discharged by evidence. It is not stored on a definition, and no `CommitPolicy` field enforces it
across later transactions. Two consequences for all three proposals, which each write `gated_by` or `gates` as if durable:

- The gate is enforced by the **front end**: the commit tool must read `gate` notes of every touched definition and compute
  `requiredProps` from them. A bug there fails open, so this is the one place the language adds to what must be trusted.
  Mitigation proposed: a Datalog audit (C's `unproven(C)` rule) that runs over the store, plus, as a separate owner decision,
  a `CommitPolicy` rule (a one-way change).
- `requiredProps` takes `PropId`s, so the list is the **ACs** those tests verify (as C's translation states), not TEST ids.

---

## 6. Owner decisions

**Recorded owner decision (2026-12-11).** D1 = (d), the recommended design: B's canonical Tier-0 clause form for every
layer-3 object kind, Tier-1 sugar, Tier-2 typed sugar staged later, with C's spec vocabulary and gating. D2 = (c), no
modes or determinism in the language; relational rules stay in `Noema.Query.Datalog`. D7 = front-end `requiredProps` plus a
Datalog gate audit now, a stored `CommitPolicy` field proposed later as a separate kernel/trusted-base change. D11 = yes:
the Eidovra spec is edited into the fixed mechanical forms, meaning preserved, each edit citing its REQ/AC id for owner
review, and the consolidated gaps of section 3 are fixed. Every other decision takes the recommendation below.

**D1. Stance.** Options: (a) relational-first (A); (b) store-first with tiers (B); (c) spec-first (C); (d) B's skeleton with
C's vocabulary and gating. Recommendation: (d). Evidence: A's modes were unused by every slice; C's omission of infix and
elision is the largest text; B's exactness argument is the only one with a context-free total fallback and named
equations. VISION: "any syntax is a printed view of the store" (WG-6584) favours (b).

**D2. Modes and determinism in the language.** Options: (a) mandatory as A; (b) optional totality annotation later; (c) none,
relations stay in the Datalog engine. Recommendation: (c), revisit (b) if a slice needs a partial function result as option.

**D3. Typed sugar (Tier 2) in the first language version.** Options: (a) none, Tier 0 and 1 only; (b) all four typed sugars;
(c) staged: constructor names and operators first, literal elision and array literals after, each kept only if the whole-store
round trip keeps its fallback count low. Recommendation: (a) first, then (c). Tier 2 is the whole risk (B risk 1); the fallback
count per sugar on the 19,984-object Eidovra store is the measurement.

**D4. Id syntax.** Options: (a) C: SPECID tokens bare and `kind:name` mapped to `eid.kind.name`, scope directive; (b) B: quoted
atoms and `$`-relative atoms; (c) bare SPECID for spec ids, `$` explicit for other ids. Recommendation: (c). The ObjId rule is
C's, so the translator needs no renaming against WG-6671; `$` never needs a context to resolve, which keeps the printer exact.

**D5. Where names live.** Options: (a) `#names` sidecar notes, no kernel change; (b) field and binder names in `CtorDecl` and
`Expr` (kernel change, all content ids change). Recommendation: (a), with the build hash covering notes of the closure.
Sidecar notes double the object count of authored code; measured on the full translation before any change.

**D6. Spec links, tests, gates.** Options: (a) notes with a parsed schema (B, C); (b) typed `value` objects (A); (c) a
first-class link object (kernel). Recommendation: (a); a note's `target` is a real dependency edge and `value` has none. A
dangling spec id is a front-end refusal.

**D7. Gate enforcement.** Options: (a) front-end `requiredProps` from `gate` notes; (b) (a) plus a Datalog audit; (c) (b) plus
a `CommitPolicy` field (kernel-adjacent, one-way). Recommendation: (b) now, propose (c) after the audit has run on the store.

**D8. Print and parse exactness wording.** Options: (a) identical text on canonical text, identical objects always; (b) identical
text on every accepted text (requires a lossless layout layer, which comments and sugar choice defeat). Recommendation: (a).
Comments: `fmt` refuses a bare `%` comment (store is the source; B), and a `%%` line before a clause is a `doc` note (C).

**D9. Holes and refusals.** Options: A's, B's or C's representation. Recommendation: `fail ty "hole:<reason>"` with a `#holes`
marker, refusals as coded notes, emission refuses reachable holes. This follows `composition-synthesis.md` section 7.2.

**D10. Sampled and generated evidence.** Options: (a) no kernel change: `bounded` takes explicit rows, so a generator
written as a Noema definition is expanded by tooling into rows; (b) a new evidence form for generator plus seed (kernel,
one-way). Recommendation: (a) until a measured fuel or size problem; the 16.7M-case exhaustive ACs are checked against the
`decide` fuel first.

**D11. Spec edits that make behaviour mechanical.** Options: (a) the fixed forms of section 3.1 with Noema expressions in
cells; (b) fenced `noema` blocks only; (c) none, behaviour authored in `.nm` beside the prose. Recommendation: (a) plus (b)
for numeric passages. The edits are made in the Eidovra repository by its owner; this round edits nothing there. Under (c)
the owner's stated intent (the spec is translated into the language) is not met for behaviour.

**D12. Host command vocabulary.** Options: (a) flatten rich payloads to `int/str/path` by a stated rule (A, B); (b) add a
`bytes` or structured field type to `FieldTy` (kernel, C raises it). Recommendation: (a).

**D13. Data structures the spec leaves unresolved.** Options for `OrdMap`, `Vector`, `Id<T>`, `usize`: ordinary Noema library
definitions with laws as claims (B), or refusals (today). Private constructors: claims (all) or a kernel visibility notion.
Recommendation: library definitions, claims, no kernel change; the spec states one width for `Id<T>` and `usize` (B, C).

**D14. Translator home and form.** Options: rules as Datalog over the WG-6671 store with a fixed emitter per rule (B, C), or
`nondet` Noema predicates (A). Recommendation: Datalog, in the Eidovra repository (Noema stays project-agnostic), with each
rule that does not fire writing a refusal note.

**D15. Build manifest.** Options: `emit` notes (B, C's `target/4`), or one typed `value`. Recommendation: one note per root,
decided finally with WG-6288.

Not decided here, named because they came up: kernel proposals (field names in `CtorDecl`, visibility, a `CommitPolicy`
gate field, a generator evidence form, a richer `FieldTy`). Each stays unproposed unless the owner picks the option above.
The owner's decision is to be recorded on WG-6688 and in `docs/VISION.md` after the pick.

---

## 7. Kernel facts checked for this note

| Claim in the proposals | Checked against | Result |
|---|---|---|
| `DefDecl` is `{ params, ty, body }`; a content id is over the encoding | `Noema/Core/Syntax.lean` line 836; `Noema/Graph/Hash.lean` (B) | Confirmed for the structure; hash read from B's account |
| `CtorDecl` has `name` and `fields`; field names are not stored | `Noema/Core/Syntax.lean` line 818 | Confirmed |
| `SemObject` has a `note (target, text)` kind with a dependency edge on `target` | `Noema/Graph/Object.lean` lines 359 to 368, 474 | Confirmed; the note id is free, so `<id>#names` needs no kernel change |
| A note change is annotation class | `Noema/Txn/Pipeline.lean` lines 117 to 129 | Confirmed: `isAnnotation` is true for `note` and `evidence`; a change is `annotation` only if both old and new are annotations |
| `requiredProps` | `Noema/Txn/Types.lean` line 105, `Pipeline.lean` lines 65 to 70 and 231 | Confirmed as a per-transaction `List PropId`; resolved against the resulting snapshot, raises `.required` obligations (section 5.5) |
| `cmdschema` field types are `int`, `str`, `path` | `Noema/Graph/Object.lean` lines 311 to 326 | Structure confirmed; `FieldTy` constructors read from the proposals |
| `intLt`, `intLe`, `intEq` are the only `int` comparisons | `Noema/Core/Syntax.lean` line 320 | Confirmed; so `>=` on `int` is not a primitive (B S3) |
| `Expr` has `letE`, `ite`, `perform`, `fail` | `Noema/Core/Syntax.lean` lines 685 to 692 | Confirmed |

---

## 8. Build order, by dependency

Names, not numbers. Each item lists what it needs; nothing implies a schedule.

1. **Canonical term reader and printer, derived from the Lean inductives, for all 17 kinds.** No dependency. Outside
   `Noema.Core`. Gate: objects to text to objects over `.nmseed`'s existing clause family and the 19,984-object Eidovra store
   (identical `snapshotId`). This is the layer-2 and layer-3 clause family `native-seed.md` lists as next.
2. **Tier 1 front end: names notes, equations, conditional chains, lets, declarators, holes and refusals, `check`, `fmt`,
   commit through `txn.commit`, and the `requiredProps` builder.** Needs the canonical reader. Gate: the 18 slices elaborate
   to objects and `expr.check`; the fallback count per construct is recorded.
3. **Spec vocabulary: SPECID, `$` ids, link, test, gate, surface, emit, doc and refusal notes, dangling-id refusal, Datalog
   relations over the clause store, and the gate audit.** Needs the Tier 1 front end and the WG-6671 spec store. Gate: the
   audit reports `unproven` and `untested` over the slices.
4. **Tier 2 typed sugar behind the pushdown elaborator.** Needs the Tier 1 front end; independent of the spec vocabulary.
   Gate: fallback count per sugar over the whole store; each sugar is kept or cut by that number (D3).
5. **Spec to Noema translator in the Eidovra repository** (rules over the store: types, errors, signatures, links, tests,
   gating, holes, refusals). Needs the spec vocabulary. Output: the hole ledger over 14,009 definitions, the first measure of
   how far the spec is from mechanical.
6. **Spec mechanical forms in the Eidovra spec (D11)** and the translator rules for decision tables, text tables and formula
   blocks. Needs the owner decision D11 and the hole ledger (to order which passages go first). Each rule closes holes in the ledger.
7. **Rust target contract WG-6288, then the Rust emitter WG-6291.** The contract states what the language relies on (type
   shape, id to path, `array`, names in the build hash). Needs the Tier 1 front end for the first slice; Tier 2 not required.
8. **WGSL emitter WG-6580** for the integer renderer function (`over`, `div255`, shader bands). Needs WG-6288 and the Tier 1
   front end. Float tables (OKLab `lin16`, `cbrt15`, Hue sort) wait for WG-6582.
9. **Trusted host WG-6581 and view-model contract WG-6583:** closed `Effect`, flattened `cmdschema`, gate filter, egui rendering of
   a typed ViewModel. Needs the Rust emitter and the Command and Effect shape of the translator.
10. **First emitted runnable slice.** The palette model, `cmd:sprite.create`, the status-bar view-model function and the
    timer-wake effect, emitted as one crate plus the host, run against the reference machine on the claims' evidence inputs.
    Needs the Rust emitter, the host, the Tier 1 front end and the translator's output for those units. Criterion: zero holes and
    zero refusals in that closure (the slices' own holes, from sprite pixel buffers to the saving-state source, are listed and
    closed or recorded as spec gaps from section 3).
11. **Widening the closure** unit by unit, ordered by the hole ledger and by which spec edits have landed, until every `cmd:`,
    `qry:` and `ui:` closure is hole-free. WGSL joins when WG-6580 and WG-6582 are in.

The first emitted runnable slice does not need Tier 2 sugar, the spec translator over the whole spec, or WGSL; it needs the
canonical reader, the Tier 1 front end, the Rust emitter and the host. That is the shortest dependency path to a first
running result, and the rest widens it.
