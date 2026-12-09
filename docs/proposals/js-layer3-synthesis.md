# JavaScript and TypeScript at layer 3: synthesis of the three proposals

Task-ID: WG-6549 (synthesis of the three design notes `js-layer3-a.md`, `js-layer3-b.md`, `js-layer3-c.md`).

**Status and method.** Read-only. Nothing was built, run or tested, and Node was not run. Every
"Node" value below is either quoted from `corpus/CONTRACT.md` or derived by hand from IEEE binary64
arithmetic; each such value is marked, and the oracle run must settle it. Repository facts were
checked by reading the cited files (section 3). Work is referred to by its Workgraph key (WG-6549).

---

## 1. Recommendation

Adopt the semantics of `js-layer3-a.md` (the ECMA-262 algorithms written once as plugin definitions,
under the rules R1 to R6 of that note, checked against the pinned Node 24.15.0), reached through the
sequence and kernel posture of `js-layer3-b.md`: the first increment is js-layer3-b's typed subset, restricted so
that each of its fixtures is also a fixture of the full model; it makes no kernel addition, with
`floor` and `fmod` admitted as primitives-as-data and strings as UTF-16LE bytes.

- The later increments add js-layer3-a's generic object model (proxies, accessors, prototype writes, `with`,
  regular expressions), then generators and async functions. A kernel addition (mutable cells, delimited
  control) is proposed to the owner only when a measured cost or a required feature arrives (decisions
  D1, D2 below). js-layer3-c's shared Python core is not adopted now.
- The recommendation follows VISION: named refusals with locations rather than approximations (the
  Number-to-string, `Date.parse` and stack-trace refusals are the interim form); Node as the oracle; no
  kernel addition in the first increment, and each later one is proposed first, as VISION's
  "Core primitives" and "Noema's own kernel" passages require.

---

## 2. Comparison

### 2.1 Fidelity

| Axis | `js-layer3-a` | `js-layer3-b` | `js-layer3-c` |
|---|---|---|---|
| Model | Full ECMA-262 shape: realm, environment records, internal methods over descriptors, completion records, job queue | Exact on a typed subset; records for closed shapes, heap references otherwise | Shared value sum and insertion-ordered property map; lookup and coercions in the plugin |
| Dynamic features | `with`, Proxy, accessors, prototype writes, `arguments` modelled. Refused: eval, `new Function`, shared memory, unmodelled host queues | Refused by name: eval, `with`, Proxy, regex, prototype writes, dynamic accessors, host subclasses, decorators, `this` on unknown receivers, generators | Refused: eval, `with`, Proxy, RegExp, Intl, WeakRef, host-zone reads. `arguments`, accessors, `this` boxing supported |
| Exceptions | Completion values | Completion values | Handler (`js.throw` performed to a `handle`) |
| Stack traces | Refused, with a position-map requirement | Refused (`js.refused.error-stack`) | Not addressed |
| Number-to-string | Needed; written as a model, checked against Node | Refused for non-integral values until written | Claimed as already fixed by the oracle. **Wrong** (section 3.2, claim 1) |

Fidelity ranks js-layer3-a, then js-layer3-c, then js-layer3-b on the full corpus. js-layer3-b is exact on its subset, and its refusals are
honest, but a refusal list this long means the first complete result covers a small part of the code.

### 2.2 Kernel impact

| | `js-layer3-a` | `js-layer3-b` | `js-layer3-c` |
|---|---|---|---|
| Kernel additions | Mutable cells (`Ty.ref`, a store in `Config`, three primitives); delimited control (prompt, `reset`, `shift`, `Value.cont`) | None. `floor` and `fmod` as `PrimitiveDecl` objects (`docs/SPEC.md` section 4) | Handler frames with continuations (`Expr.handle`, `Expr.resume`, `Value.cont`); five-mode round-to-integral and `rem` as `FloatUnOp`/`FloatOp` constructors |
| Proofs touched | `ValTy`, `FrameTy`, `StackTy`, `ConfigTy`, `step_safe`, `run_safe`, `Ty.beq`, `Ty.subst`, `Ty.fmt`, `Ty.closed` | None beyond the primitive admissions | `FrameTy`, `ConfigTy`, `HasType`, `step_safe`, `Prim.eval` cases |
| Route to owner | One-way; proposed | Admission through `CommitPolicy.primAccept` (default `proven`, `boundedVerified`) | One-way; proposed |

Only js-layer3-b's route needs no kernel change in the first increment. js-layer3-c's five modes are more than JavaScript
needs: `ceil` and `round` are derived from `floor` (js-layer3-b section 5.2, js-layer3-c section 9.1 both do this).

### 2.3 Mechanical translatability

- **js-layer3-a**: the translation is per spec algorithm, by six stated rules (R1 steps are bindings, R2
  completions propagate, R3 throws are values, R4 assertions are checks, R5 productions are
  definitions, R6 references). The rules are mechanical; the risk is the prose cases the rules do not
  reach, which only agreement finds.
- **js-layer3-b**: rules per construct (`js.rule.*`), several of which need whole-program analysis: closed-world
  method tables, shape closure, and flow-derived representation. These are sound only with those
  analyses, so the translator is less mechanical than its rule list suggests (js-layer3-b section 15 says so).
- **js-layer3-c**: a rule table from nodes to library calls with the heap threaded through. Mechanical, and the
  generated code is verbose, because every function carries the heap.

### 2.4 Coverage of corpus/web

Measured by this note (counts are text counts: `find`, `wc`, `grep`):

| Scope | Files | Lines | Notes |
|---|---|---|---|
| `corpus/web/src` (all, including `src/generated/api-types.ts`) | 31 | 1,230 | the checked program is this set less `generated/`: 30 files, 1,185 lines |
| `corpus/web/legacy` | 1 | 101 | `legacy.js`, a classic script, outside the tsconfig, loaded by `index.html:79` and `admin.html:51` |
| `corpus/web/vendor` (JavaScript) | 761 | 190,202 | `three` is imported through an import map (`index.html:8`) and used by `src/widgets/laser-panel.ts` |

Constructs in `src`: `async` 19 lines, `await` 34 lines (both proposals treat these as in scope); `Proxy`
only in `src/store.ts`; `Reflect` 2 lines, all in `store.ts`; `Symbol` 1 line (`templates.ts`). In
`legacy.js` only: `eval` (line 53), `new Function` (line 55), `with` (line 26), `arguments.callee` (line
33), a write to `Array.prototype` (line 9), a regex literal (line 81). None of these appears in `src`,
which is why js-layer3-b's counts of zero for them are true of `src` and false of `corpus/web`.

Coverage ranking: js-layer3-a covers the most, because it names every construct above and puts the vendored
library in its agreement surface. js-layer3-c covers the same features for the checked program but refuses Proxy
and `with`. js-layer3-b's own text count puts a large share of the 30 checked files behind a first-cut refusal; the
figure of 13 files that js-layer3-b gives was not reproduced here.

### 2.5 Oracle and agreement

All three pin Node 24.15.0 by the SHA-256 in `plugins/typescript/pins.json` (the same version as
`corpus/CONTRACT.md`, which says "used for scripts only") and tsc 5.0.2 for the emit. They differ in:

- **js-layer3-a**: test262 by directory; a canonical result encoding (numbers as bit patterns, own keys in spec
  order, error constructor and message); fuel exhaustion is "not decided", never agreement. The DOM has no
  oracle and is `trusted-host`.
- **js-layer3-b**: test262 subset defined by a rule over the pinned tree, with the file list committed; Node
  fixtures for event order and V8 error text; the `dist/` build hashes in `plugins/typescript/fixtures/web-build.sha256`
  as a gate (that file lists `.js.map`, so the reference build ran with source maps). Host behaviour is a
  stated assumption checked by the acceptance suite.
- **js-layer3-c**: test262 by directory; a fixed environment (`TZ=UTC`, no `Intl`, no inherited environment); an
  edge-class generator with objects whose `valueOf` and `toString` record their calls. The environment
  is the most explicit of the three.

---

## 3. Checks on the proposals' claims about existing Noema definitions

All cited paths exist. The checks below read the cited files.

### 3.1 Verified

- **Kernel** (`Noema/Core/`): `Machine.lean` `Value` has `lit`, `clo env body`, `con`, `arr`; `Step.request
  op arg k` and `Step.failed`; `Outcome`, `resume`, `run`, `runTR`; `Config.eval e env k`.
  `Syntax.lean`: `Ty` has `int`, `bool`, `str`, `unit`, `u64` and the fixed-width family, `f32`, `f64`,
  `bytes`, `array elem`, `tvar`, `arrow dom eff cod` with `List EffId`, `adt`; `Expr` has `fn`, `app`,
  `letE`, `ref`, `con`, `case`, `prim`, `ite`, `perform`, `fail`; `Prim` has `fBin`, `fCmp`, `fUn`,
  `fUno`, `fToInt`, `bytesGet`, `bytesSlice`, `bytesConcat`, `arrPush`, `arrMap` (commented as pure),
  `callForeign`; `Prim.eval_callForeign` is a theorem; `EffDecl` (line 829), `DefDecl`, `Program`;
  `Ty.fmt`, `Ty.beq`, `Ty.closed`; `Lit.u16`, `Lit.f64`, `Lit.bytes`.
- **Num**: `FloatOp` is `add sub mul div min max` (no `rem`); `FloatUnOp` is `neg abs sqrt`; `IntWidth`
  covers 8 to 128 bits signed and unsigned; `MemScalar.int (w : IntWidth)`; `FFmt.f64`; rounding is
  round-to-nearest, ties-to-even only (`Num.lean` line 29).
- **Safety and typing**: `ValTy` (`lit`, `clo`, `con`, `arr`, no reference case), `FrameTy`, `StackTy`,
  `ConfigTy`, `step_safe`, `run_safe`; `TySubst.lean`; `HasType` in `Typing.lean`.
- **Libraries and primitives**: `OMap` is a sorted association list (not insertion-ordered); `Lib/Map`
  is a 2-3 tree with `OrdCmp`; `Lib/Str` has `strCmp`; `Txn/Types.lean` sets `primAccept := [.proven,
  .boundedVerified]`; `Primitive/Admit.lean` has `admission`; `Graph/Object.lean` exists.
- **Layer 2 contract**: `Layer2/Contract.lean` names constructs as "never a table index and never a
  content hash".
- **Rust plugin**: `Heap.lean` threads "the heap ... as the last parameter and the last result component";
  one array per content type; `Dyn.lean` makes the closed world explicit; `Body.lean` makes blocks
  definitions and `goto` a call; `Body.lean:448` refuses `rvalue:float-rem`, and `Refusal.lean` lists it;
  `StdStandIn.lean` is "test stand-ins", not a shared library.
- **TypeScript plugin**: `Export.lean` has `abbrev JsStr := Array UInt16` and the comment "TypeScript's
  types are unsound and erased"; `Layer2.lean` has the `ts-checked` dialect with `rules := []`;
  `pins.json` pins tsc 5.0.2 and Node 24.15.0 (`3331e1ff...9b4a5`); `fixtures/numstr.txt` holds bit
  patterns and `numstr.cjs` is its oracle script; the census refuses unlisted kinds by default.
- **Docs**: `docs/plugins.md` has the headings "What a plugin contributes", "The layer-2 dialect contract
  (WG-6476)", "The general harness", "Trace replay (WG-6271)"; `docs/SPEC.md` section 6 is Authority and
  section 8 is Purity and the shell; `docs/SECURITY.md` has "Primitives as data (WG-6240)" and "Primitive
  agreement (WG-6272)"; `docs/agents/BRIEF.md` states the one test run under 60 s and that each rule keeps a
  failing test.
- **Corpus**: `corpus/CONTRACT.md` pins Node 24.15.0 and gives the fee table and the "wrong copy" text;
  `legacy-quote.js` has `BASE` and `DISCOUNT` as stated; `flags.ts` has `export enum ToolClassId` and
  `export const enum FeeFlag`; `format.ts` has `export namespace Format` with `cents` and `minutesBetween`;
  `worker.ts` has `Math.ceil` (line 18) and `String(err)` (line 24); `index-page.ts` has `getDay` (line
  110) and `Promise.all` (line 170); `store.ts` has a Proxy with a `set` trap calling `Reflect.set` and the
  listeners; `tool-card.ts` has `@element` and `extends HTMLElement` and `set tool`; `inline.ts` has
  `importFromString` with `import(url)` on a Blob URL (line 6); `load.ts` line 28 imports
  ``./${name}.js``; `api.ts` has `as T` on `res.json()`; `legacy.js` lines 9, 26, 33, 53, 55, 60 as stated
  in section 2.4; `tsconfig.json` includes `src` and excludes `vendor`, `dist` and `legacy`.

### 3.2 Wrong or unsupported claims

- **claim 1 (js-layer3-c section 4).** "Number-to-string is the shortest round-trip rule, already fixed by the
  oracle in `numstr.cjs` and `NumStr.lean`." Neither file has a Number-to-string rule. `numstr.cjs` prints
  binary64 bit patterns and UTF-16 code units; `NumStr.lean` checks those. The shortest round-trip model is
  unwritten, as js-layer3-b says. This is the most consequential wrong claim, because js-layer3-a and js-layer3-c both depend on it.
- **claim 2 (js-layer3-a section 8).** "The census of `Census.lean` already classes `enum` and `namespace` as
  runtime." `Census.lean` names neither. An unlisted kind falls to the default `.refused` class in `classOf`,
  so `enum` is refused by default, not classed by name.
- **claim 3 (js-layer3-b sections 2.1 and 16).** "`docs/SPEC.md` section 5, Primitives as data." The bullet is
  at `SPEC.md` line 201, inside section 4 (Kernel). Section 5 is "State, contracts, propositions, evidence".
- **claim 4 (js-layer3-b sections 8, 9.1 and 12).** "The census of `corpus/web` finds no use" of eval, `new
  Function`, `with`, `arguments` and prototype writes. The counts are over `corpus/web/src`. `legacy.js`
  (in `corpus/web`) has all of them. The statement is wrong for `corpus/web`.
- **claim 5 (js-layer3-b sections 8 and 9.1).** "Not planned: code not in the store cannot be ingested
  (`docs/VISION.md`, 'Whole codebases')." VISION says the opposite for unprovable code: it "becomes objects
  with a stated evidence class in the trusted base". VISION does not settle the eval question (decision D11).
- **claim 6 (js-layer3-c section 3.1).** "The kernel's byte buffers are updated in place when unshared
  (`Syntax.lean`, `Lit.bytes`)." `Lit.bytes` is a value and the file states no in-place rule. Lean's
  reference-counted `ByteArray` may do this at runtime, but that is not a kernel fact.
- **claim 7 (js-layer3-a sections 6.3 and 8).** For "functions written in the program", `Function.prototype.toString`
  is said to return "a substring of the file's bytes" of the source. Section 8 of the same note makes the
  emitted JavaScript the unit, and the running code is the emitted text. For TypeScript-defined functions the
  observable text is the emitted text. The two sections disagree.
- **claim 8 (js-layer3-a section 2.1 and 3.1).** "`Ty.array` over `Lit.u16` ... `Noema/Core/Arr.lean`, `ArrOp`."
  `ArrOp` is defined in `Syntax.lean` (line 600); `Arr.lean` gives its generic meaning. Minor citation error.
- **claim 9 (js-layer3-a section 5.3).** "`import(blobUrl)`." The source is `import(url)` inside `importFromString`.
  Paraphrase, not wrong in substance.
- **claim 10 (js-layer3-c sections 6 and 7.3).** Function `toString` is "supported" in section 6 and refused for
  functions "the TypeScript emit rewrote" in section 7.3. Since most typed TypeScript functions are rewritten by
  emit, the two statements together do not say what is returned. The layer-2 node named there must be defined.

### 3.3 Gaps the proposals do not address

- **gap 1.** `legacy.js` lines 36 to 42 (`legacyDefaults`) are `return` followed by a newline and then `{
  tierDefault: 0, weekendDefault: false }`. Automatic semicolon insertion ends the `return`, so the brace
  becomes a block whose first statement is the label `tierDefault:` on the expression `0, weekendDefault`,
  and the `:` after `weekendDefault` is not valid there. Read against the grammar, that is an early
  SyntaxError for the whole classic script. `index.html:79` and `admin.html:51` both load the file. If so,
  none of its functions exists at run time, and the proposals' analysis of `legacyFormula` (js-layer3-a 5.3)
  describes code that does not load. The coordinator's syntax check settles it. This is a finding about
  Quarry, not only about the proposals.
- **gap 2.** The contract row `legacyQuote(1, 15, 2, weekend)` is not in any proposal. Worked by hand (section 4.1):
  the legacy formula gives 68 and the contract's integer rule gives 67. The disagreement is in a valid row,
  not in an error row.
- **gap 3.** js-layer3-b's `Date.parse` row ("`Date` ... `Date.parse`") models the function with no refusal for non-ISO
  strings. `legacy.js:60` calls it on form fields. js-layer3-a names this refusal (`js.refused.date-parse-legacy`). js-layer3-b's
  row risks an approximation, which VISION forbids.
- **gap 4.** `toolClassName(id)` (`flags.ts`) with a non-integral key is refused in js-layer3-b by rule
  `js.rule.member-dynamic`, which needs the Number-to-string model. js-layer3-a and js-layer3-c need the same model, and nobody
  has written it.
- **gap 5.** js-layer3-c does not address stack traces (`Error.stack`), the vendored library, or the `legacy.js` prototype
  write. js-layer3-a addresses all three; js-layer3-b refuses the prototype write in general.
- **gap 6.** Nobody addresses the ASI and coercion cases in `legacy.js` (`legacyIsOn`, `flag == "1"`).

---

## 4. Quarry examples: expected values and what the oracle settles

### 4.1 `legacyQuote` (`corpus/web/src/fees/legacy-quote.js`) against the fee table

The contract table is in `corpus/CONTRACT.md` (Fee rule). "Legacy" is the JavaScript formula, evaluated in
IEEE binary64, by hand, in the order of the source expression. Node must confirm every legacy value.

| Call (class, minutes, tier, weekend) | Contract | js-layer3-a | js-layer3-b | js-layer3-c | Legacy (hand, to confirm) |
|---|---|---|---|---|---|
| (0, 15, 0, false) | 25 | | | | 25 |
| (1, 16, 0, false) | 150 | | | | 150 |
| (2, 60, 1, false) | 720 | | | 720 | 720 |
| (3, 90, 2, true) | 1890 | | | | 1890 |
| (1, 45, 1, true) | 243 | | | 243 | 243 |
| (0, 1440, 2, false) | 1800 | | | | 1800 |
| (1, 7, 1, true) | 81 | | 81 | | 81 |
| **(0, 15, 2, false)** | **18** | **19** | **19** | **19** | **19** |
| **(1, 15, 2, true)** | **67** | | | | **68** |
| (2, 10, 0, flags 2) | 0 | | | | outside the signature: there is no waiver input |
| (7, 15, 0, false) | -2 | NaN | NaN | | NaN |
| (0, 0, 0, false) | -1 | | | | 0 (no range check; error row) |
| (3, 1441, 0, false) | -1 | | | | 33950 (no range check; error row) |
| (0, 15, 5, false) | -3 | | | | NaN (`DISCOUNT[5]` undefined; error row) |

How the hand values were derived. `(0, 15, 2, false)`: `1 * 25 * 1 * (1 - 25/100)` is `18.75`, which
`Math.round` takes to `19`. `(1, 15, 2, true)`: `1 * 75 = 75`; `75 * 1.2` rounds to exactly `90` in
binary64, because the error (about 3.3e-15) is below half an ulp of 90 (about 7.1e-15); `90 * 0.75 = 67.5`
exactly; `Math.round(67.5) = 68`, ties toward +infinity. The contract's integer rule gives `75 * 120 / 100 =
90`, then `90 * 75 / 100 = 67` (truncated). So the two differ on this row too.

What this shows:

- The three proposals agree on the rows they list. They do not list the row `(1, 15, 2, true)`, which
  disagrees with the contract. The contract says "which inputs differ is measured, not listed"; this is the
  measurement the oracle must make.
- The fee table's flag rows (`flags` 2 and 4) and its error rows are outside `legacyQuote`'s signature,
  which takes a boolean `weekend`. The fixtures for `legacyQuote` should use the signature's domain; the
  contract's rows with flags 2 or 4 belong to the Rust rule.

### 4.2 `legacy.js`: `legacyDefaults` and the load question

Section 3.3, gap 1. If the syntax check fails, the whole file is a load error. The proposals' examples in
`legacyFormula` (eval, `new Function`, the fetch race) then describe code that never runs in either page.

### 4.3 Other examples with differing or missing values

- `legacyFormula`'s eval branch (js-layer3-a 5.3): the default formula is evaluated with `base` fixed to
  `25` and `discount` fixed to `0` by `legacyShowFeePreview`, so it is a different fee function from
  `legacyQuote`. None of the proposals notes this. Conditional on gap 1.
- `toolClassName(1.5)` (`flags.ts`): `ToolClassId[1.5]` reads the key `"1.5"` and gives `undefined`, so the
  result is `"class 1.5"` (js-layer3-a 5.2 says the same). js-layer3-b refuses it (gap 4).
- `Format.cents(1.5)` (`format.ts`): `"$0.1.5"` by the code (`abs % 100 = 1.5`, `String(1.5) = "1.5"`,
  `padStart` leaves it unchanged). js-layer3-b refuses; js-layer3-a and js-layer3-c require the Number-to-string model.
- `Format.cents(-1)` gives `"-$0.01"` and `Format.cents(NaN)` gives `"$NaN.NaN"` (js-layer3-c 9.2 says
  both; they follow from the code).
- `allSlots()` (`availability.ts`) has 56 entries from `"08:00"` to `"21:45"` ((1305 - 480) / 15 + 1 = 56);
  js-layer3-b derives the same count.
- `utcDay()` with a clock reading of `0` gives `"1970-01-01"` (js-layer3-b 11.3).
- `legacyIsOn(1)` is `true` (`1 == "1"`), and `legacyIsOn("1")` is `true`. No proposal lists it.

### 4.4 What the Node oracle must settle

1. Whether `legacy.js` parses (gap 1), and therefore whether `legacyFormula`, `legacyDefaults`, `legacyArity` and
   the rest of the file run at all.
2. The legacy value for `(1, 15, 2, true)`: predicted 68 (section 4.1).
3. The legacy value for `(0, 15, 2, false)`: predicted 19, as all three proposals say.
4. `legacyQuote` with a `BASE` miss (`7`): NaN, as js-layer3-a and js-layer3-b say.
5. The format of `Format.cents(1.5)` and `toolClassName(1.5)` once a Number-to-string model is written.

---

## 5. The recommended plan, in dependency order

Each increment depends on the one above it. No durations are given.

1. **Layer 1 for the web unit.** The `.ts`, `.js`, `dist/*.js`, `dist/*.js.map` and `.d.ts` files, with `legacy/`
   and `vendor/` as bytes in layer 1. Gates: text round trip, export twice gives the same bytes, the `web-build.sha256`
   hashes match.
2. **The Node checks.** A syntax check of `legacy.js` (gap 1), and the legacy values in section 4.4. Coordinator run.
3. **The float primitives (decision D3).** `floor` and `fmod` as `PrimitiveDecl` objects, admitted under the
   default `primAccept`. Gate: admission accepted.
4. **The value model, the heap, the strings and the completions** (decisions D4, D5, D9, D10). The numstr
   fixture and a new code-unit fixture must agree with Node.
5. **The typed-subset increment.** The rules of js-layer3-b section 5, each with its failing fixture, and the
   built-ins of section 6 for the functions used by the fee and availability modules. Each fixture of this increment is
   also run against the full model (the object-model increment below), so the subset is a restriction of it, not a separate semantics.
6. **The acceptance of the checked functions.** `legacyQuote`, `allSlots`, `slotGrid`, `utcDay`, `Format.cents`,
   `toolClassName`, against the values of section 4.
7. **The object-model increment** (decisions D12 to D15). The generic object model of js-layer3-a 3.3: tags,
   accessors, Proxy for `store.ts`, `with` and the prototype write in `legacy.js`, and the regex matcher.
8. **The number-to-string model** (decision D16), needed by `toolClassName` and `Format.cents` with fractions.
9. **The control increment** (decision D2), needed for generators, async functions and `await`.
10. **The host effects and the whole unit**, with the acceptance suite of `corpus/tests/acceptance`.

---

## 6. Owner decisions

Each entry gives the question, the options, a recommendation, and the VISION passage that settles it, if one does.
Kernel additions come first, each with its own justification.

### 6.1 Kernel additions

**D1. Mutable cells with identity (js-layer3-a 2.1).** Options: (a) add `Ty.ref`, a store in `Config` and
the primitives `refNew`, `refGet`, `refSet`; (b) thread the heap as a value, as `RustTranslate/Heap.lean` does.
Justification for (a): JavaScript objects have identity and mutate, and the spec's algorithms are written
that way; the Rust heap has the same need (`docs/design/kernel-proposal-existential-cells.md`). Against: it changes
`Ty`, `Config`, `step`, `run`, `runTR`, `Outcome` and every `Safety` invariant. Recommendation: (b) now, with
(a) proposed when the threaded heap has a measured cost in the agreement runs. VISION: not settled. VISION's
"Core primitives" list (integers, Unicode scalars, IEEE formats, byte buffers) does not name cells, and
"Noema's own kernel" requires every kernel change to be proposed first.

**D2. Delimited control or handlers, for generators, async and `await` (js-layer3-a 2.2, js-layer3-c handler form).**
Options: (a) delimited capture (prompt, `reset`, `shift`, `Value.cont` one-shot); (c) handler with `resume`,
which also carries exceptions. Justification: without one of them, generators and `await` need a CPS or state-machine
rewrite per language. Recommendation: not in the first increment. When generators are needed, accept (a): it
does not route exceptions through the kernel, and exceptions stay completion values (D9). VISION: not settled
beyond the rule that a kernel change is proposed first.
*Decision change (WG-6638): generators are implemented now, and by neither route: a generator function is a state machine
over the heap whose resumption point and saved locals are a *continuation*, a kernel function of the heap, the sent
value and the resumption mode, stored as the last constructor of `js.Value` (`kont`) in the generator object. The kernel
is not changed (the constructor is a plugin type, `TypeScriptPlugin.JsLib.valueDecl`); exceptions stay completion
values (D9), and `return()` is a marker thrown value. `await` stays the sequential case of D17; delimited control is
still needed for interleaved promise jobs, not for generators.*

**D3. IEEE operations: primitives-as-data or kernel constructors (js-layer3-b 2.1, js-layer3-c 2.2).** Options:
(b) `floor` and `fmod` admitted as `PrimitiveDecl` objects (`docs/SPEC.md` section 4), with evidence accepted by
the default `primAccept`; (c) five-mode `roundIntegral` and `rem` as `FloatUnOp`/`FloatOp` constructors.
Recommendation: (b), with `floor` and `fmod` only. `ceil` and `round` are derived from `floor` and a
subtraction, and js-layer3-c's five modes are not needed by JavaScript. VISION: "Core primitives cover what languages have"
lists the float formats, not the operations; the primitives-as-data route is the existing mechanism.

**D4. A catchable failure in the kernel (js-layer3-b 2.2).** Options: none now, or a `catch` form for `Expr.fail`.
Recommendation: none. Completion values carry JavaScript exceptions; propose a catch only if a benchmark shows
the completion cost. VISION: not settled ("refuse rather than approximate" is about ingestion, not cost).

**D5. A kernel string type (js-layer3-c string type, deferred).** Options: a packed code-unit string type; `Ty.bytes`
UTF-16LE (js-layer3-b); an array of `u16` (js-layer3-a, js-layer3-c). Recommendation: `Ty.bytes`, which needs no kernel change and uses
`bytesGet`, `bytesSlice`, `bytesConcat`. VISION: "byte buffers that stay bytes" lists byte buffers among the
core primitives, which supports this choice.

### 6.2 Library placement and representation

**D6. An ordered map in the core (js-layer3-c 3.2).** Options: a new insertion-ordered map in `Noema/Core`; or
`Noema/Lib/Map` with an insertion sequence (js-layer3-b section 6). Recommendation: the second, with no new core type,
until a second consumer such as the Python plugin needs the map. VISION: "Layer 3 is the core and stays general";
a new general type is an owner call.

**D7. A shared dynamic-language core for JavaScript and Python (js-layer3-c section 8, D8).** Options: a
shared heap, ordered map and driver in the core, with Python joining; or language-specific plugins only.
Recommendation: language-specific plugins now. Sharing the heap and map is possible later, when Python needs them
and the sharing does not hide a difference in the lookup or coercion rules. VISION: layer 3 is "one, shared by
every language", and layer 2 is "one dialect per language, as plugins", so sharing is allowed but the coercion and
lookup rules stay per language. This settles the structure, not the timing.

**D8. Where the JavaScript library models live (js-layer3-b 13, js-layer3-a 3.7).** Options: plugin-generated
definitions in the store; a general "host language library" in the core. Recommendation: the plugin. VISION
settles it: "Layer 3 is the core and stays general; layers 1 and 2 are plugin territory", and the library
models are "written once per language".

**D9. Exception representation (js-layer3-a 3.2, js-layer3-b 9.2 against js-layer3-c's handler).** Options:
completion values; handler-based throw. Recommendation: completion values, which need no kernel change.
VISION: not settled.

Status (WG-6633): the completion model applies in expression position as well. A may-throw call or read of a nullable
receiver is sequenced with its expression and checked where it stands, in evaluation order; see
`plugins/typescript/FORMAT.md`, "Completions in expression position".

**D10. String representation (js-layer3-b 4.2, js-layer3-a 2.3, js-layer3-c 2.3).** Options: `Ty.bytes` UTF-16LE;
an array of `u16` values. Recommendation: `Ty.bytes` (D5). VISION: as D5.

### 6.3 Refusal and modelling scope

**D11. `eval` and `new Function` (all three).** Options: (a) refuse by name (all three); (b) a trusted-base
effect that runs the pinned Node on the string, with an "oracle run" evidence class (js-layer3-a 6.1); (c) a
Noema interpreter for the ECMAScript grammar. Recommendation: (a) now, recorded as a named refusal with
its locations (`legacy.js` 53 and 55); the owner chooses later. VISION: "Whole codebases" says unprovable code
"becomes objects with a stated evidence class in the trusted base", which points at (b). VISION does not settle
whether a run-time string is code of the codebase.

**D12. `with` (`legacy.js` line 26).** Options: model it (a); refuse it (b, c). Recommendation: refuse in the
first increment, model it in the object-model increment. VISION: "Whole codebases, not the convenient part" means
it is owed; the timing is the owner's.

**D13. Proxy (`src/store.ts`).** Options: model it with the generic object model (a); refuse it (b, c).
Recommendation: refuse first, model it in the object-model increment. VISION: as D12.

**D14. Prototype writes to built-ins (`legacy.js` line 9, `Array.prototype.last`).** Options: model (a), which
changes every array's lookup; refuse (b). Recommendation: model it in the object-model increment, with the
closed-world check of the typed subset refusing the unit only where the write is seen. VISION: as D12.

**D15. Regular expressions.** Options: a backtracking matcher written as Noema definitions (a); refuse (b).
Recommendation: (a), after the object model, checked against test262 `built-ins/RegExp`. Four `src` files and
`legacy.js` line 81 use regex. VISION: as D12.

**D16. Number-to-string for non-integral numbers.** Options: write the shortest round-trip model and check it
against Node (a); refuse until written (b). Recommendation: (a), with the refusal kept until it is written. VISION
settles the interim form: "refuse rather than approximate" with a location. The model is the one WG-6500 needs for
every target (js-layer3-b cites it).

**D17. Order of macrotasks (timers, I/O, `nextTick`).** Options: a recorded trace replayed by the shell
(js-layer3-b, js-layer3-c); modelled host queues (js-layer3-a 6.6). Recommendation: the recorded trace, with
promise jobs modelled. The trace mechanism exists (`docs/plugins.md`, "Trace replay"). VISION: the language laws in
`docs/agents/BRIEF.md` require determinism; the mechanism is the owner's.

**D18. Host APIs and the DOM, which Node cannot check (all three).** Options: a `trusted-host` evidence class with
the acceptance suite as check (a); a stated assumption (b); a pinned browser as oracle (c). Recommendation: (a),
with (c) proposed later if a DOM use needs agreement. VISION: "a stated evidence class in the trusted base"
settles the form; the owner picks the class name and whether a browser is pinned.

**Decided (owner, 2026-12-09): uninterpreted host.** Host APIs are not modelled. The host boundary is read from
the TypeScript declarations the project already ships with (`lib.dom.d.ts`, `@types/node`, ambient declarations):
every access across it is a named effect on opaque handles. Agreement runs the original under Node against a
recording stub host that answers from the case's script, runs the translation with the same answers, and requires
the same host calls (order, arguments) and the same result or throw. The evidence class is `host-relative`: exact
given the host's answers, never counted as unconditionally proved. Code that depends on real browser semantics
stays refused by name; a pinned browser (c) is not adopted now. The census reports exact, host-relative and refused
separately. Task WG-6643.

**D19. Time zone, locale and the oracle environment (js-layer3-c D6, js-layer3-b 9.7).** Options: fixed
`TZ=UTC`, no `Intl`, empty environment for the oracle, with the host zone recorded as a trace input in production;
or other. Recommendation: that combination, and `Intl` refused by name. VISION: the determinism law in
`docs/agents/BRIEF.md` settles that the oracle must be reproducible; the choice of values is the owner's.

**Decided (owner, 2026-12-09):** the recommendation. The oracle runs with `TZ=UTC`, no `Intl` and an empty
environment; `Intl` is refused by name; the host zone is a recorded trace input in production.

**D20. `Date.parse` of non-ISO strings (`legacy.js` 60).** Options: refuse by name (a); model Node's legacy
parser (b); make the form's date format an input contract (c). Recommendation: (a). Option (c) changes the Quarry
program's contract, so it is the owner's decision, not the ingestor's. VISION: "refuse rather than approximate"
settles the interim refusal.

**Decided (owner, 2026-12-09):** (a), refuse non-ISO `Date.parse` input by name.

**D21. Stack traces (`Error.stack`).** Options: refuse until a V8-format model exists (a); model it now with a
position map (b). Recommendation: (a). VISION: "Source positions count as behaviour" settles that a position map
is required once the format is modelled; it does not require that now.

**D22. `Function.prototype.toString` for TypeScript functions.** Options: the emitted text, which is what runs,
with source-map positions (js-layer3-b 9.8); the source text (js-layer3-a 6.3, see claim 7). Recommendation: the emitted
text. VISION: positions are behaviour, and the ingested code is not changed; the emitted file is the program the
oracle runs.

**D23. TypeScript types at the boundary (js-layer3-b 10.3 against js-layer3-a and js-layer3-c).** Options: erase
all types (a, c); generated validators at host and JSON boundaries that throw on mismatch (b). Recommendation: erase
(a). Host answers may be checked only as trace assertions, not as program behaviour. VISION: "The ingested code is not
changed to suit the ingestor" settles this against inserted validators.

### 6.4 Keys, tests and scope

**D24. Layer-2 keys for anonymous functions (js-layer3-a 11.5).** Options: a key from the enclosing symbol path and the
callee name at the call site, with a named refusal when neither is unique (a); a key by ordinal in the file (rejected by
js-layer3-a, because it breaks "changing one construct changes only its own object"). Recommendation: (a). VISION: the layer-2
contract (`Layer2/Contract.lean`) says keys are name paths, "never a table index"; the anonymous case is not settled.

**D25. The test262 revision and subset (all three).** Options: the commit to pin; the subset by directory (js-layer3-a, js-layer3-c) or by
rule (js-layer3-b 7.2). Recommendation: pin one commit, use js-layer3-b's rule to generate the file list and commit that list with the
pin, and use js-layer3-a's directory list as a cross-check. The download follows the verify-downloads rule in the repository
memory. VISION does not settle this.

**D26. Whether `legacy/legacy.js` is in the first increment's acceptance (section 3.3, gap 1).** Options: yes; no,
after the syntax check. Recommendation: no. The checked program is the first acceptance, and `legacyQuote` is in it. The
file is ingested at layer 1 now, and its layers 2 and 3 follow the object-model increment and the outcome of the
syntax check. VISION: "Whole codebases, not the convenient part" means it is owed eventually; the timing is the owner's.

**D27. Generators and async generators in the first increment.** Recommendation: refused by name in the first increment,
with D2 deciding the route. This is listed separately because js-layer3-b and js-layer3-c differ on the timing, not the design.
*Decision change (WG-6638): generators are translated (not async generators, which stay `js.refused.async-generator`); see
D2 and `plugins/typescript/FORMAT.md`, "Iteration protocol, generators and Error objects".*

---

## 7. What this synthesis does not claim

- It does not claim the JavaScript model is complete, that test262 passes, or any speed. None was measured.
- The legacy values in section 4 are hand derivations from IEEE arithmetic and the source text. They are predictions
  for the oracle to settle, not agreed results.
- The gap 1 parse finding is a reading of the grammar. It has not been checked by running Node here.
- The DOM is trusted, not proven (section 6.3, D18).
