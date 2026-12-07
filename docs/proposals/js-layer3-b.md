# JavaScript and TypeScript at layer 3, proposal B: a typed subset first

Task-ID: WG-6549 (proposal B of three, one of the competing design notes the owner asked for). This note was written
read-only: nothing was built, run, downloaded or tested. Figures marked *measured* are `wc`, `grep` or `sha256` results
taken for this note on the files named; they are text counts, not the WG-6541 checker export, and are labelled as such.
Everything else is design.

**Thesis.** JavaScript is too dynamic to translate whole in one step, and TypeScript's checker has already done the work of
telling us which part is well-behaved. Proposal B takes that part first. The checked program of `corpus/web` (one tsconfig,
`strict`, `checkJs`, target ES2022) is translated into existing kernel constructs: records for monomorphic objects, direct
calls for known targets, a closed-world case for virtual calls, a heap threaded as a parameter for mutable objects,
completions for exceptions, continuation-passing for `async`. Everything dynamic is refused by name, with a location, and
the refusal list is the coverage plan. The kernel gains **no** new constructor in the first cut. Two IEEE operations that JavaScript
needs (`Math.floor`, the `%` operator on numbers) are proposed as primitives-as-data (`docs/SPEC.md` section 5), not as kernel
edits. Section 12 says what this costs in coverage, measured.

---

## 1. Where this sits

- **Layer 1** is the lossless source tree of every `.ts`, `.js` and `.json` file, plus the emitted `dist/*.js`, `.js.map` and
  `.d.ts` files that `tsc` writes (`corpus/web/tsconfig.json`, `outDir: dist`). Layer 1 is shared (`plugins/syntax/FORMAT.md`).
- **Layer 2** is the JavaScript dialect (section 3.3): one construct per function, class and module top level, keyed
  `<file>:<symbol path>` as the TypeScript dialect already keys them (`plugins/typescript/TypeScriptPlugin/Layer2.lean`,
  dialect `ts-checked`, whose `rules` list is still empty). A plain `.js` file uses dialect `js-emitted` with the same keys. Files
  outside the checked program (`corpus/web/legacy/legacy.js`, which the tsconfig excludes) are plain `js-emitted` files, unchecked.
- **Layer 3** is the kernel (`Noema/Core/*`) plus definitions that the JavaScript plugin generates into the store: the value
  model, the heap, completions and the built-in models, all ordinary Noema definitions over `Noema/Core/Syntax.lean`. `docs/VISION.md`
  says layer 3 "is the core and stays general", so the place of these definitions is an owner decision (section 13). The Rust
  translation does the same for its `Heap` and `StdStandIn` (`plugins/rust/translate/RustTranslate/`), and the core never imports
  the plugin (`docs/plugins.md`).

This follows `docs/VISION.md` "Three layers of representation", its rule that layer 2 to layer 3 is "a stated translation per
dialect (mechanical rules, proved or tested once)", and the ingestor shape in "How an ingestor is built" (census, lossless
syntax, semantic export, translation, library models, gates).

---

## 2. Kernel additions (owner proposals)

**Proposed: none to `Noema/Core/*.lean` or `Noema/Graph/Object.lean` in the first cut.** Each JavaScript need below was checked against
the kernel and mapped as follows.

| JavaScript need | Kernel construct used | Why it is enough |
|---|---|---|
| numbers (binary64) | `Ty.f64`, `Prim.fBin`, `fCmp`, `fToInt`, `fOfInt` (`Noema/Core/Syntax.lean`, `Noema/Core/Num.lean`) | `FloatOp` is IEEE round-to-nearest-even; `FFmt.cmp` gives unordered NaN and equal zeros, the JavaScript `===` on numbers |
| BigInt | `Ty.int`, `Lit.int (v : Int)` | `Int` is unbounded, the BigInt value space |
| strings | `Ty.bytes`, `bytesGet (MemScalar.int .u16)`, `bytesSlice`, `bytesConcat` | a JavaScript string is UTF-16 code units, held as little-endian `u16` pairs in a byte buffer (section 4.2) |
| objects, arrays | `Ty.adt` for records and classes, `Ty.array` with `arrGet`, `arrSet`, `arrPush`, `arrMap` | a heap of objects, one array of slots (section 4.3) |
| functions, closures | `Expr.fn`, `Expr.app`, `Expr.letE`, `Value.clo` (`Noema/Core/Machine.lean`) | JavaScript arrows and functions are curried arrows; captured mutable bindings are boxed (rule `js.rule.capture-cell`) |
| method calls | `Expr.ref` with a closed world case, as in `plugins/rust/translate/RustTranslate/Dyn.lean` | virtual dispatch is a `case` over the finitely many concrete classes |
| loops and `goto` | definitions that call each other, as in `RustTranslate/Body.lean` | a loop header is a definition over its live locals; a back edge is a call |
| exceptions | a completion sum (`js.Completion`), threaded explicitly | `Expr.fail` (`Machine.lean`, `Step.failed`) ends the run and cannot be caught, so JavaScript `throw` is not mapped to it |
| `async`/`await` | continuation-passing in the translation, with promise jobs as data | no suspension is needed in the kernel; the kernel's `perform` already returns control to the shell (section 9.6) |
| host APIs | `Expr.perform op arg` with `EffDecl`, latent effects in `Ty.arrow dom eff cod`, `host.` prefix | `Noema/Core/Syntax.lean` `EffDecl`; `docs/SPEC.md` section 6 (authority) |
| nontermination | the machine's explicit fuel (`Machine.run`) | a JavaScript loop that does not end is a fuel outcome, as for any program |

### 2.1 Proposal to the owner: two float primitives, as primitives-as-data

JavaScript needs two IEEE operations the kernel does not have: `Math.floor` (and so `ceil`, `round`, `trunc`) and the `%`
operator on numbers (`fmod`, truncating). Both are general IEEE capabilities, which `docs/VISION.md` "Core primitives cover
what languages have" places in the core. The Rust translation also refuses `rvalue:float-rem`
(`plugins/rust/translate/RustTranslate/Refusal.lean`), so the same need appears there.

- **Route proposed:** admit each as a `PrimitiveDecl` object (`docs/SPEC.md` section 5, "Primitives as data", WG-6240):
  a reference definition over the binary64 bit model `FFmt.f64` (`Noema/Core/Num.lean`), and a fast implementation that is a
  backend intrinsic. The kernel is not edited. Admission needs agreement evidence accepted by `CommitPolicy.primAccept`
  (default `proven`, `bounded-verified`); a finite-domain `decide` does not apply to binary64, so the evidence is a Lean proof
  (`Evidence.leanTerm`) or a sampled differential run that the policy accepts (owner decision, section 13).
- **Alternative, if the owner prefers the kernel:** `FloatUnOp.floor` and `FloatOp.rem` as constructors with their meaning
  defined in `Num.lean`, plus the usual proofs. This is a one-way kernel change and is therefore the owner's call.
- **Justification:** `corpus/web/src/availability.ts` uses `Math.floor(minute / 60)` and `minute % 60`, and the first worked
  example (section 11.2) needs both. `Math.ceil` in `corpus/web/src/worker.ts` is derived from `floor` (section 5.2).
- **Not proposed:** `Math.round`, `ceil`, `trunc` as primitives. They are derived (section 5.2, rule `js.rule.math-round`).

### 2.2 Considered and not proposed

- **A catchable failure in the kernel** (a `catch` form that handles `Expr.fail`). The completion encoding (section 9.2)
  costs one discriminant per call. This is the only candidate that would change the kernel's exception model. It is held
  back until the Quarry benchmark (section 12) shows the completion overhead is real; then it is proposed on that evidence.
- **A dedicated string primitive** (JavaScript string as `str`). `str` is valid UTF-8 (`Lit.str`, `str.ofBytes` fails on
  invalid input), so lone surrogates cannot be held in it. The TypeScript export already keeps them (`plugins/typescript/
  TypeScriptPlugin/Export.lean`, `u16` fields). Rejected.
- **A kernel object model** (properties, prototypes, accessors). Rejected: the typed subset resolves property access
  statically where it can, and the general model is a library over the same heap (section 9.5).
- **Byte-equality primitive for strings** (`bytesEq`). Not needed for correctness: equality is a library fold. Proposed only if
  the benchmark shows it matters.

---

## 3. The plugin side

### 3.1 Value model (`Noema.Js.Value`, a plugin data type over the kernel's types)

```
inductive Value where
  | undef                                  -- undefined
  | null
  | bool (b : Bool)                        -- Lit.bool
  | num (bits : UInt64)                    -- binary64 bit pattern (Lit.f64)
  | big (n : Int)                          -- Ty.int
  | str (s : Bytes)                        -- UTF-16LE code units, Ty.bytes
  | sym (id : Nat)                         -- a symbol: a fresh id from the heap counter
  | obj (ref : Nat)                        -- an index into the object heap (section 4.3)
```

The representation is a plugin type, not a kernel type. Its constructors are `adt` values with a fixed order, so the kernel
case and constructor forms (`Expr.con`, `Expr.case`) are used without change.

### 3.2 Numbers and strings: exact mappings

- `num` is binary64, the kernel's `Ty.f64`. Every JavaScript arithmetic operator on two numbers is one `fBin`, and the result
  is the same bit pattern V8 gives (round to nearest even, the same NaN class, signed zeros). The fixture
  `plugins/typescript/fixtures/numstr.txt` (pinned Node 24.15.0) already checks the bit classes against `FFmt.classify`
  (`plugins/typescript/TypeScriptPlugin/NumStr.lean`); it is the first agreement test for `num`.
- **Number to string** is a library model. It is exact for integral values with `|n| < 2^53` (decimal digits, the ECMAScript
  rule for integers), which is all that `corpus/web` needs (`String(Math.floor(...))` in `availability.ts`). Every other
  double is the named refusal `js.refused.number-to-string` until the shortest round-trip model is written and agreed with the
  pinned node (this is the same mapping WG-6500 needs for every target).

### 3.3 The layer-2 dialect (`docs/plugins.md`, "The layer-2 dialect contract")

```
dialect js-emitted:  grammar "javascript"
  kinds:  fn    : js.Fn object        "js.fn:"     (function declarations, arrows, methods, class constructors)
          class : js.Class             "js.class:"
          module: js.Module            "js.module:"   (top level of one emitted file: its imports, exports, body)
  keys:   <file>:<symbol path>, the file path in the project and the symbol's name path (never an index)
  rules:  js.rule.* (section 5)
```

`ts-checked` (`TypeScriptPlugin/Layer2.lean`) keeps its current name and kinds. Its constructs are the same functions and
classes, and its rules are the link from the checked source to the emitted JavaScript (section 10.2). Both dialects translate
through the same `Noema.Js` library, so a function is translated once whichever file it came from.

---

## 4. Representations chosen by the typed subset

### 4.1 Monomorphic objects are records; mutable objects are heap references

An object is a **record** when the checker and the census show that its shape is fixed: an object literal, or an instance of a
class whose constructor assigns the same fields in the same order and that is never given a new property (no computed write
with a non-literal key, no `delete`, no `Object.defineProperty`, no spread of an unknown shape). A record is a single-constructor
`adt`, `Ty.adt "js.rec.<shape key>" [...]`, with one field per property in JavaScript's own property order. Property order is
observable (`Object.keys`, `for...in`, `JSON.stringify`), so the shape key keeps it.

Identity is observable (`===` on objects, `WeakMap`, mutation seen through two references). Therefore every object that is
ever written to, or compared by identity, lives in the heap (section 4.3), and a heap reference is a `Value.obj ref`. A record
that is never written after construction and never compared may be a plain value; that optimisation is a later rule and is
not in the first cut.

### 4.2 Strings are UTF-16LE in a byte buffer

`str` cannot hold a lone surrogate (section 2.2). A JavaScript string is a `Ty.bytes` buffer of `2n` bytes. Index `i` is
`bytesGet (.int .u16) (2*i)`, length is `bytesLen / 2`, slicing is `bytesSlice`, and concatenation is `bytesConcat`, all existing
primitives (`Noema/Core/Syntax.lean`, `Prim.bytesGet`, `bytesSlice`, `bytesConcat`). Equality and ordering are library folds over
the buffers. The host boundary converts to UTF-8 for the shell; a string with a lone surrogate reaching a host API is the named
refusal `js.refused.lone-surrogate-host` (section 8).

### 4.3 The object heap

One heap value holds every object of a unit, in the way `RustTranslate/Heap.lean` holds cells: a record whose field is an
`array` of object slots, indexed by `Value.obj ref`. A slot holds the object's storage: its record value when its shape is fixed
(section 4.1), or a property map for an object the unit builds dynamically. The heap is threaded as the last parameter and the last result component of each definition that writes it, exactly as
the Rust translation threads its heap. A write is an `arrSet`. The heap is a plain value, so snapshots, replays and content hashes
cover it unchanged.

### 4.4 Arrays

A JavaScript array is an object with an `array Value` of its elements (`Ty.array`) plus a `length` that is the array's length
(holes are `Value.undef` with a presence bit in a parallel `array Bool`). `push`, `map`, `slice` and index access are `arrPush`, `arrMap`,
`arrSlice`, `arrGet`, `arrSet` (`Noema/Core/Syntax.lean`). `arrMap` applies a *pure* function (`Prim` comments on `arrFold`/`arrMap`),
so a `map` callback may be given to it only when its translated type has no latent effects and no completion other than `normal`
(rule `js.rule.map-pure`, section 5.3).

---

## 5. Translation rules (each stated once, tested once)

Rules are named `js.rule.<name>`, as the Rust rules are named `<name>.<rule>` (`docs/plugins.md`). A construct no rule covers is a
refusal, with its location, never an approximation (`docs/VISION.md`, "Refuse rather than approximate").

### 5.1 Types and representation choice

- `js.rule.type-number`: `number` is `Ty.f64` only where the translated value is produced by a rule that yields `num`
  (arithmetic, a numeric literal, a `Math` model). A value read from an object, an array index or a host API has the representation
  `Value` (the type claim does not decide representation: section 10.1).
- `js.rule.type-object`: an object type with a fixed shape (section 4.1) is the record type; an interface or structural type with
  several possible shapes is `Value`.
- `js.rule.type-erased`: `as`, `!`, `satisfies`, `interface`, `type`, type parameters and annotations are erased from meaning.
  They are kept as checked claims in the layer-1 links (section 10).
- `js.rule.type-generics`: a type parameter is `Ty.tvar i` (rank 1; `Ty.tvar` in `Noema/Core/Syntax.lean`). A generic function
  whose body needs a runtime type test (`typeof T`) is refused (`js.refused.generic-typeof`).

### 5.2 Expressions

- `js.rule.arith`: `+ - * /` on two translated `num` operands is `fBin`; on `Value` operands it is `js.add`, `js.sub`, `js.mul`,
  `js.div`, which apply `ToPrimitive` and `ToNumber` (or string concatenation for `+`). `ToPrimitive` calls user code
  (`valueOf`, `toString`), so an operand whose type is an object is a call, not a primitive.
- `js.rule.rem`: `%` on two `num` is the primitive `fmod` (section 2.1); on `Value` it is `js.rem`.
- `js.rule.math-floor`: `Math.floor` is the primitive `floor` (section 2.1). `ceil(x) = -floor(-x)`, `trunc(x) = x < 0 ? ceil(x) : floor(x)`
  (both give the sign of zero JavaScript gives).
- `js.rule.math-round`: `round(x)`: `f = floor(x)`; `r = (x - f >= 0.5) ? f + 1 : f`; if `r = 0` and `x < 0` (or `x` is `-0`) the
  result is `-0`. The subtraction `x - f` is exact for every binary64 `x` (it is the fractional part), so the rule gives JavaScript's
  "closest integer, ties toward +infinity" exactly, including `Math.round(-0.5) = -0` and `Math.round(0.49999999999999994) = 0`.
- `js.rule.member-static`: `o.p` where the checker resolves `p` to a declared field of a record or a class is a field read.
- `js.rule.member-dynamic`: `o[k]` is a lookup by property key, `ToPropertyKey(k)`. The result is always `Value`, even where the
  checker types it `number` (the `legacyQuote` case, section 11.1). Two cases are exact without a number-formatting model:
  - `k` a `number`, and every own key of `o` a canonical integral numeric string (the keys of an object literal the unit
    builds). `ToString` is injective on doubles except that `±0` both give `"0"`, and an integral key `s` is `ToString` of exactly
    one number, so `ToPropertyKey(k) = s` holds iff `k` equals that number. The lookup is a numeric comparison with each key: total,
    and the result is the matching field or `Undef`.
  - `k` a `string` (any string), and `o` with statically known keys: a key-string comparison over the buffers.
  Any other case (a non-integral numeric key that may match a key of a dynamically built object, or a string key on a dynamic
  object) is `js.refused.number-to-string` until the Number-to-string model (section 3.2) covers it.
- `js.rule.call-direct`: `f(a)` where the checker resolves `f` to one declaration, and that declaration is not reassigned
  (`const`, or a function declaration never assigned), is `app` on the translated definition, one argument at a time (curried).
- `js.rule.call-method`: `o.m(a)` where the static type of `o` is a class `C` is a direct call to `C.m` when no subclass of `C` in
  the unit overrides `m`; otherwise it is a `case` over the concrete classes that can reach `m` (the same closed-world construction
  as `RustTranslate/Dyn.lean`). The receiver is passed as an explicit first argument (`this`).
- `js.rule.template`: a template literal is string concatenation with `String(v)` of each substitution (`js.str.ofValue`, a library
  model).
- `js.rule.object-literal`: `{a, b: e}` is the record of its shape key (section 4.1), with fields in source order.
- `js.rule.array-literal`: `[e1, e2]` is an array object with `arrMake` or an `arrPush` sequence.
- `js.rule.arrow`: an arrow or a function expression is `Expr.fn` over its parameters; captured variables are the closure's
  environment, and a captured variable that is assigned after capture is boxed (`js.rule.capture-cell`, a one-element heap cell).
- `js.rule.let-loop`: a `for (let ...)` loop creates a fresh binding per iteration (the ECMAScript `CreatePerIterationEnvironment`);
  a closure in the body captures that iteration's binding.

### 5.3 Statements and control

- `js.rule.counted-loop`: a `for` loop with one `number` induction variable, a literal step, and a bound that is not assigned in the
  loop is a recursion over the induction variable (`allSlots`, section 11.2). Any other loop is a definition over its live locals, with
  `break` and `continue` as calls (`js.rule.loop-goto`, the same shape as `RustTranslate/Body.lean`).
- `js.rule.if`, `js.rule.switch`: `Expr.ite` and `Expr.case` on the literal tag; `switch` over strings compares by `strEq` on
  buffers (library).
- `js.rule.return`: the function's result, through the completion (section 9.2).
- `js.rule.map-pure`: a callback passed to `arrMap` must have no latent effects and must not complete abruptly; otherwise the call is
  the ordinary library `Array.prototype.map` over the heap, which allows effects.
- `js.rule.destructure`: object and array destructuring with static shapes are field and index reads; with a dynamic shape, they are
  `js.rule.member-dynamic` reads.

### 5.4 Classes

- `js.rule.class-fields`: fields declared in the class are the record's fields, initialised in declaration order before the
  constructor body (ES2022 semantics, as the target sets them; the emitted JavaScript is the source of truth, section 10.2).
- `js.rule.class-private`: `#x` is a field keyed by a unique name (a private name is a fresh key, not a string).
- `js.rule.extends-unit`: `class B extends A` where `A` is in the unit is static inheritance: `B`'s methods are added to the chain.
  `instanceof` is the chain test over the closed hierarchy.
- `js.rule.accessor-static`: `get x()` and `set x(v)` declared in the unit and reached by `o.x` with a static target are calls of the
  accessor definitions. A dynamic accessor (defined at run time, or reached through a computed key) is `js.refused.accessor-dynamic`.

---

## 6. Built-in library models

Each built-in the unit calls is a Noema definition in `Noema.Js`, written once, with agreement evidence (section 7). Only the
built-ins `corpus/web` calls are listed here; the rest of the built-in set is refused until a model exists (section 8).

| Built-in | Model | Basis |
|---|---|---|
| `Math.floor`, `Math.ceil`, `Math.round`, `Math.trunc`, `Math.max`, `Math.min`, `Math.abs`, `Math.sqrt` | `floor` primitive; `round`, `ceil`, `trunc` derived (section 5.2); `max`/`min` as `fBin` `max`/`min` with NaN and signed-zero rules | test262 subset T1 (section 7.2) |
| `Number.isFinite`, `Number.isNaN`, `Number(x)` on strings | `fCmp`, `fUno`; string to number is the ECMAScript grammar (decimal and hex integers; other forms refused) | test262 |
| `String(v)` | integral numbers and strings only in the first cut (section 3.2) | test262, numstr fixture |
| `String.prototype.padStart`, `slice`, `charCodeAt`, `length` | buffer arithmetic over `bytesSlice`, `bytesGet` | test262 |
| `Map`, `Set` (insertion order) | an ordered map: a sorted index over keys (`Noema/Lib/Map.lean`, a 2-3 tree with `OrdCmp` comparisons such as `strCmp`) plus the insertion sequence; iteration follows insertion order | test262 (insertion order is observable and differs from `Noema.Lib.Map`'s own sorted `toList`, so the model is not `toList`) |
| `Array.prototype.push`, `map`, `slice`, `length` | `arrPush`, `arrMap` (pure callbacks only, rule `js.rule.map-pure`), `arrSlice` | test262 |
| `Date` (`new Date()`, `new Date(ms)`, `Date.parse`, `toISOString`, `getTime`) | a time value over binary64, `TimeClip`, the ISO format; `new Date()` reads the clock (effect, section 9.7); `getDay`, `getHours` and other local-time methods read the timezone effect `host.tz.offset` | test262 `built-ins/Date` subset |
| `Promise`, `Promise.all`, `then`, `await` | jobs as data in the program's state (section 9.6) | test262 `built-ins/Promise` subset and node ordering fixtures |
| `Error`, `TypeError`, `RangeError`, `String(err)` | the error object with its message text as V8 prints it (section 7.3) | node 24.15.0 |
| `Object.keys`, `Object.entries`, `Object.is` | own enumerable keys in property order | test262 |
| `JSON.parse`, `JSON.stringify` (plain data) | a parser and printer over the value model; `JSON.parse` of a response is a boundary validator (section 10.3) | test262 `built-ins/JSON` subset |
| `console.*`, `document.*`, `fetch`, `Worker`, `customElements`, `WebAssembly.*` | host effects (section 9.7), not models | the host's own contract (section 7.4) |

---

## 7. The oracle and the agreement method

### 7.1 Pinned runtime and compiler

- **Node 24.15.0**, pinned by `plugins/typescript/pins.json`: `node.exe` with SHA-256
  `3331e1ffe19874215472217c5e94f5a0c6d8e18c4ac7111d3937aa0ad5e9b4a5`. `corpus/CONTRACT.md` names the same version for the
  Quarry toolchain. The export also records the V8 version in its `HOST` line, so a change of V8 is visible in every agreement record.
- **tsc 5.0.2**, pinned by the same file: `lib/typescript.js` (SHA-256 `a7c60341…1e23a`) and `lib/tsc.js` (`7a699a6d…b5da5b455`).
  The emitted `dist/` files are the reference build output (section 7.5), and their hashes are already fixed in
  `plugins/typescript/fixtures/web-build.sha256`.
- **Run policy.** Every node run is launched through the sandbox driver with a Job Object memory cap of at most 8 GiB and a wall
  limit, as `docs/SECURITY.md` requires for agent-run programs. Node runs for agreement are coordinator checks, not agent tests.

### 7.2 The test262 subset (named)

test262 is not in this repository or under `third_party/` (checked for this note). Its pin is an owner decision, and obtaining it is
a download under the verify-downloads rule (official source, digest check, no install from the network at run time). The subset is
defined by a rule, not a list, so it can be regenerated from the pinned tree:

**T1 = every test file under** `test/built-ins/{Math, Number, String, Array, Map, Set, Object, Date, Promise, JSON, Error}` **and**
`test/language/{expressions, statements}` **whose front-matter `features` list contains only features in the allowed set** (none of
`Proxy`, `Reflect`, `Intl`, `Atomics`, `SharedArrayBuffer`, `WeakRef`, `FinalizationRegistry`, `regexp-*`, `generators`,
`async-iteration`, `decorators`, `tail-call-optimization`, `Symbol.species`, `caller`, `arguments-object` in sloppy mode), **and**
and which do not carry the `raw` flag. The generated file list is committed with the pin.
A test in T1 is run once through the translated function and once through Node 24.15.0, and the two results must be equal. Tests that
use a refused feature are not in T1 by construction, so a refusal is never reported as a pass.

Regular expressions (`test/built-ins/RegExp`, `String.prototype.replace` with a regex) are outside T1 until the regex model exists
(section 12).

### 7.3 Node fixtures for what test262 does not cover

- **Event ordering.** Microtasks, `process.nextTick`, `setImmediate` and promise reactions, run with a fixed schedule. Timers with a
  positive delay are not in agreement; the schedule of real timers is a recorded host input (section 9.6).
- **Error text.** `String(err)` and `err.message` for every error the models raise. V8's text is the oracle, because Quarry
  prints `String(err)` to the page (`corpus/web/src/worker.ts`: `error: String(err)`). Each message is a pinned table entry checked by
  a fixture that forces the error and compares the text.
- **Numbers and strings.** `plugins/typescript/fixtures/numstr.txt` (bit patterns) and a new string fixture (`u16` code units),
  the same canonical renderers as the export.

### 7.4 Host APIs have no oracle in the repository

`document`, `customElements`, `fetch`, `Worker` and the rest of the browser surface need a browser. None is pinned in this
repository (`corpus/CONTRACT.md` names none). Host behaviour is therefore a **stated assumption**: a trusted host whose answers are
recorded in traces (`docs/plugins.md`, Trace replay), and whose behaviour the acceptance suite (`corpus/tests/acceptance`, one test per
claim in `corpus/CLAIMS.md`) checks end to end. Choosing a pinned browser is an owner decision (section 13).

### 7.5 Gates per unit

- Text round trip of layer 1 (the `.ts`, `.js`, `.map` bytes print back exactly).
- Export twice gives identical bytes (the WG-6541 export already has this property, `Export.lean`).
- Emitted `dist/` bytes equal the SHA-256 in `web-build.sha256` on the pinned tsc.
- Per-function agreement: for every translated function, a generated input set (section 7.6) run through the Noema reference
  machine and through Node, outputs compared.
- Per-rule fixtures: each `js.rule.*` has at least one fixture that fails if the rule is wrong (`docs/agents/BRIEF.md`: each rule keeps one test
  that can fail for it).
- Coverage: the census prints each refusal name with its count and location (section 8).

### 7.6 Input sets

Inputs are drawn from the checked parameter types, with a fixed rule: numbers from {`±0`, `±1`, `±Infinity`, `NaN`, `2^53 ± 1`, `1e21`,
`0.1`, `1.2`, a fixed-seed sample}; strings from {empty, ASCII, a lone surrogate, a surrogate pair, a 2-byte and a 3-byte character};
booleans both values; objects from a finite set of shapes. The sample is fixed-seed and keeps the edge classes in every argument position
(the test budget rule in `docs/agents/BRIEF.md`). Outputs are rendered by the export's `u16` and bit renderers; exceptions are compared
by their constructor and message.

---

## 8. The refusal list

Every refusal has a fixed name in a closed list (the `RustTranslate.Refusal.names` pattern, `plugins/rust/translate/RustTranslate/
Refusal.lean`), the file, line and column, and the counts the census prints. "Corpus" counts are `grep` results on
`corpus/web/src` (section 12), so they are text counts.

| Refusal | What is refused | Corpus, measured as text | What would lift it |
|---|---|---|---|
| `js.refused.eval` | direct or indirect `eval`; string forms of `setTimeout`/`setInterval` | 0 | not planned: code not in the store cannot be ingested (`docs/VISION.md`, "Whole codebases") |
| `js.refused.function-ctor` | `new Function`, `GeneratorFunction`, `AsyncFunction` constructors | 0 | not planned, as `eval` |
| `js.refused.import-open` | `import(e)` where the specifier is not a literal or a member of a closed module set in the unit | 2 (`plugins/inline.ts` `importFromString`; `widgets/load.ts` `import(\`./${name}.js\`)`) | a closed set: the widget directory is finite, so `load.ts` lifts to a case over the named modules; `importFromString` stays refused (it runs text) |
| `js.refused.with` | the `with` statement | 0 | classic scripts only; ES modules are strict and reject it |
| `js.refused.proxy` | `new Proxy`, and any object whose property operations may reach a proxy trap | 3 (`src/store.ts`) | later-model generic object model (section 9.5): each property operation consults an object tag and calls the trap |
| `js.refused.reflect-dynamic` | `Reflect.*` on objects that may be proxies or have accessors | 2 (`store.ts`) | with the proxy model |
| `js.refused.prototype-write` | writes to any `prototype`, `__proto__`, `Object.setPrototypeOf`, `Object.create` with an unknown prototype, `defineProperty` on a built-in | 0 | not planned for built-ins; per class, after the closed-world check |
| `js.refused.accessor-dynamic` | accessors defined at run time or reached by a computed key | 0 | a model of the accessor table (section 9.5) |
| `js.refused.this-dynamic` | `this` in a function that is called with no receiver the census can see, when the body uses `this` | not measured (needs the census) | a call-site census; the common cases (methods on known receivers) are rule `js.rule.call-method` |
| `js.refused.generator` | `function*`, `yield`, `yield*` | 0 | generators as CPS, like `async` (section 9.6); not in the first cut because nothing uses them |
| `js.refused.async-generator` | `async function*`, `for await` | 0 | as above |
| `js.refused.host-subclass` | a class that extends a host constructor (`HTMLElement`) | 4 lines in `elements/` | a host-class protocol: the host calls the class's callbacks through effects, which needs the reentrancy rules of section 9.7 |
| `js.refused.decorator` | decorators, emitted by tsc through its helpers | 3 lines in `elements/` (`@element`) | a decorator rule that reproduces the helper's exact call order |
| `js.refused.regexp` | regular-expression literals and every call that takes a regex | 4 files: `export.ts`, `format.ts`, `router.ts`, `templates.ts` | a regex model that is the ECMAScript matcher (backtracking, specified step by step), agreed on test262 `built-ins/RegExp` (section 13) |
| `js.refused.number-to-string` | printing a number as a string when it is non-integral or at least `2^53` in magnitude (key lookups are exact without it, rule `js.rule.member-dynamic`) | not separately counted | the shortest round-trip model (section 3.2) |
| `js.refused.lone-surrogate-host` | a string with a lone surrogate passed to a host API | not measured | host API encodes it, or the call refuses at the boundary |
| `js.refused.sort-comparator` | `Array.prototype.sort` with a comparator not proven consistent (its result is implementation-defined) | 0 | V8's TimSort as the model (a library of its own), or a consistency proof |
| `js.refused.gc-observable` | `WeakRef`, `FinalizationRegistry` | 0 | not planned |
| `js.refused.locale` | `toLocaleString`, `Intl.*` (locale is a host input) | 0 | an explicit host effect `host.locale` (section 9.7) |
| `js.refused.shared-memory` | `SharedArrayBuffer`, `Atomics` | 0 | not planned: the language law forbids shared mutable state (`docs/agents/BRIEF.md`) |
| `js.refused.error-stack` | reads of `err.stack` | not measured | positions of the emitted file, which are kept (section 9.8); first-cut refuses the read |
| `js.refused.typeof-generic` | a runtime type test on a type parameter | not measured | a dictionary passed at the call site |

Not refused, and handled as host effects or stated assumptions: `document`, `customElements.define`, `innerHTML`, `fetch`, `Worker`,
`WebAssembly.instantiate` (the module bytes are trusted until a WebAssembly plugin exists, `Noema/Wasm`), `Date` with the clock and
timezone effects, `Math.random` (an effect with a recorded answer).

---

## 9. How the hard features are handled

### 9.1 `eval`, `new Function` and string code

Refused by name (`js.refused.eval`, `js.refused.function-ctor`). The reason is in `docs/VISION.md`: every program the codebase runs
must be ingested and held in the store, and code produced at run time from a string is not. The census of `corpus/web` finds no use
(`grep` counts 0). A unit that calls `eval` is not translated, and the refusal names the call.

### 9.2 Exceptions

A JavaScript `throw` is not `Expr.fail`: `Machine.lean` makes `fail` end the run (`Step.failed`), and a kernel `catch` does not exist
(section 2.2). The translation therefore returns a completion from every function that can throw:

```
js.Completion A := normal (v : A) | throw (e : Value)
```

Each call is a bind (`match` on the discriminant); `try`/`catch`/`finally` are the case on it. A function whose body contains no
`throw`, no call that can throw and no `Expr.fail` is translated without the wrapper, so the cost is paid only on the paths that
can throw. The census gives whether a function can throw from its callees' completion types, so the overhead is measured per unit.
An unhandled throw at a turn boundary is the host effect `host.report-error` (section 9.6).

### 9.3 Getters, setters and accessors

- Accessors declared in the unit and reached by a static target are calls (rule `js.rule.accessor-static`). The Quarry accessor
  `set tool(tool)` in `corpus/web/src/elements/tool-card.ts` is of this kind, though its class also extends a host class, which is
  refused separately (`js.refused.host-subclass`).
- Accessors reached through a computed key, defined at run time, or on a host object outside the host table are refused
  (`js.refused.accessor-dynamic`).
- Host accessors (`el.innerHTML`, `el.dataset`, `document.title`) are host effects whose names come from the TypeScript DOM
  declarations (`lib.dom.d.ts`, the checked `lib` of the tsconfig): each property read is `host.dom.get` and each write
  `host.dom.set` with the node handle and the property name, with the declared type as the effect's response type. The response is
  checked against that type at the boundary (section 10.3).

### 9.4 Proxies

Refused (`js.refused.proxy`). Quarry's `src/store.ts` builds a reactive store with a `Proxy` whose `set` trap notifies listeners. It is
the only Proxy in `corpus/web`, so the refusal costs one file. Under VISION's rule the ingested code is not rewritten to suit the
ingestor. The two lifts are: the later-model object model with tags (section 9.5), where the trap is called exactly as the ECMAScript object
internal methods call it; or an owner decision that the reactive store is out of scope (section 13).

### 9.5 Prototypes, the generic object model, and why it is later-model

The typed subset resolves property access statically, through the shape key (section 4.1), the class chain (rule
`js.rule.extends-unit`) and the closed-world method table (rule `js.rule.call-method`). The generic model is then a library over the
same heap: each object carries a tag (ordinary, array, function, proxy, string wrapper, host handle) and a property table with
descriptors, and each property operation is the ECMAScript internal method for that tag. The typed subset is valid for an object only
when its tag is ordinary and its shape is closed. Whole-program prototype writes to built-ins (`js.refused.prototype-write`) would change
every object's lookup, so they refuse the unit: this is what makes the static resolution sound.

The later model is therefore the same model with more tags, not a second model. It is not in the first cut because, by text count, one
file (`src/store.ts`) uses a proxy and no file uses a dynamic accessor; the cost of the tag check on every property access is a measured
question for the benchmark.

### 9.6 `async`, `await`, promises and the event loop

- **`await`** is continuation-passing in the translation. The continuation of an `await` is a function value stored in the promise's
  reaction list (a data value in the heap). No kernel suspension is needed.
- **Promise jobs are data.** The job queue (microtasks) is a FIFO held in the program's state. Resolving a promise appends its reactions.
- **A turn runs to completion.** The shell delivers one macrotask at a time (a DOM event, a message from a worker, a fetch answer, a
  timer), calls the program's turn entry, and the entry drains the microtask queue before it returns. This is the browser's and Node's
  order, and the order of macrotasks is a host input recorded in the trace, so the same trace gives the same result. The shell is the
  event loop; the program's job queue is data; neither is in the kernel.
- **Asynchronous host calls are two steps.** `fetch(url)` performs the synchronous effect `host.net.fetch` with the URL, which returns a
  request id at once (the machine's request and resume protocol answers synchronously, `Machine.lean` `resume`). The response arrives as
  a later turn's event carrying that id. The promise is resolved in that turn's microtask drain.
- **Ordering agreement** is the node fixtures of section 7.3. Timers with positive delays are not agreed by node runs (their real times
  are the host's); they are agreed by replaying the recorded macrotask order.

Quarry's `refreshMember` (`corpus/web/src/pages/index-page.ts`, `Promise.all` of two API calls) is this case: two `host.net.fetch`
effects, two answers as events, one `Promise.all` job.

### 9.7 Host APIs as effects

`docs/SPEC.md` section 6: host operations live under the reserved `host.` prefix, and the arrow types of the translated functions
carry their latent effects. So `utcDay` in `availability.ts` (section 11.3) has the latent effect `host.clock.now`, and any caller
that reaches it needs that grant. The host effects of the web unit:

| Effect | Used by | Authority scope |
|---|---|---|
| `host.dom.get`, `host.dom.set`, `host.dom.call` (per DOM member, from `lib.dom.d.ts`) | pages, elements | a document or node handle |
| `host.net.fetch` | `api.ts`, `router.ts` | origin |
| `host.worker.post`, `host.worker.onmessage` | `index-page.ts`, `worker.ts` | the worker's script |
| `host.clock.now` | `new Date()`, `Date.now()` | none beyond the grant |
| `host.tz.offset` | `getDay()`, `getHours()` in `index-page.ts` | the timezone is a platform input, recorded per trace |
| `host.random` | `Math.random` | the seed is recorded |
| `host.wasm.instantiate` | `fees/wasm-quote.ts` | the module hash |
| `host.report-error` | an uncaught throw at a turn | none |

Reentrancy: a host that calls back into the program during a synchronous effect (a custom element's `connectedCallback`, or an
event listener run by `dispatchEvent`) would start a turn nested inside the effect. The first cut refuses that nesting for the class
form (`js.refused.host-subclass`). For listeners, `dispatchEvent` runs them synchronously, so queuing them as later turns changes the
order of effects; the owner chooses between nested and queued turns for the web unit (section 13).

### 9.8 `Function.prototype.toString` and source positions

`Function.prototype.toString` returns the text of the emitted function (`dist/*.js`), not the TypeScript source, because the browser and
Node run the emitted file. Layer 1 keeps the emitted bytes, so the text of a function is an exact slice of a layer-1 object, and a
function's `toString` is that slice. That is a faithful model, not a refusal, for functions the unit defines. Built-in functions print
`function name() { [native code] }`, a pinned table entry checked by the node fixture (section 7.3). Functions made by a refused
construct are refused with it. Positions are behaviour (`docs/VISION.md`, "Source positions count as behaviour"): the emitted positions
and the source map are both kept, so stack traces (refused in the first cut, section 8) can be added with the same positions.

### 9.9 `with`, sloppy mode and `arguments`

Module code is strict, and `tsconfig` compiles to ES modules with `strict: true`, so `with` is a syntax error and `arguments` is unmapped
(rule `js.rule.arguments-unmapped`: an array of the call's arguments). A classic script (a file with no `import` or `export`) is translated
only with its strictness known; a sloppy-mode function that uses `arguments` or `this` as a global is refused (`js.refused.this-dynamic`).

---

## 10. TypeScript types: erased, and where they are checked

TypeScript's types are unsound by design: `any`, method bivariance, `as` assertions, index signatures without
`noUncheckedIndexedAccess`, and declaration merging all let a checked program hold a value that its type denies. So the answer is
both, in different places, and never "trusted as proof".

### 10.1 Erased for meaning

Every type-level construct is erased from the translated meaning (`js.rule.type-erased`). The checker's types of nodes are **claims**
(as the WG-6541 export says of `TYPE` records, `plugins/typescript/TypeScriptPlugin/Export.lean`). A claim may select a representation
only where the translation derives the value's shape from its own flow: a literal, a field of a record whose shape is fixed, a result of
a `num`-producing rule. It never selects a representation for a value read from an object, an array index, a host response, or a
parameter of a function that is called from outside the unit.

The legacy formula in `corpus/web/src/fees/legacy-quote.js` shows why. `BASE[toolClass]` is typed `number` by the JSDoc, and the lookup is
total only for keys 0 to 3. The translation returns `Value` there (section 11.1), so the claim `number` is not used for soundness.

### 10.2 The checked program is the contract, and the emitted file is the unit

- The unit of JavaScript semantics is the **emitted** JavaScript (`dist/*.js`), because it is what runs in the browser and in Node, and
  the positions and `toString` of section 9.8 refer to it. The TypeScript checker's types are attached to it through the source map
  (`dist/*.js.map`. `corpus/web/tsconfig.json` does not set `sourceMap`, but `plugins/typescript/fixtures/web-build.sha256` lists
  `.js.map` and `.d.ts.map` files, so the reference build ran with source maps on. The flag must be part of the export's `OPTIONS`
  record, so the configuration that produced the maps is checked rather than assumed). Each emitted function is joined to its source function by the map and by the symbol key
  (`<file>:<symbol path>`), so the `ts-checked` construct and the `js-emitted` construct of one function are linked by rule
  `js.rule.link-checked`.
- Emit semantics (enums with their reverse mapping, class fields under `target: ES2022`, parameter properties, `const enum` inlining)
  are therefore tsc's own, not re-implemented. `corpus/web/src/fees/flags.ts` shows the reverse mapping: `ToolClassId[id]` reads the
  object tsc emits for `enum ToolClassId`, which has both `"0"` and `"Hand"` keys. Reproducing tsc's emit by a Noema rule would be the
  "hand-written front end" fallback that `docs/VISION.md` says to avoid.

### 10.3 Checked contracts at the boundary

A TypeScript type is a **checked** contract where a value crosses from outside the unit into the program:

- `res.json() as T` (`api.ts`) and `JSON.parse` of a host answer: the translation generates a **validator** from `T` (structural: each
  field's presence, type and, for literal types, the literal). A value that fails validation is a completion `throw` of a validation error
  naming the path. The validator is generated, not written per call site, so one type has one validator.
- Host answers (`host.dom.get`, `host.net.fetch` responses, worker messages): the declared TypeScript type of the effect is the contract,
  checked by the same generated validator, and a mismatch is a refused answer at the shell, not a value in the program.
- Exported functions called from outside the checked program: the parameter types are the contract, checked on entry.

Validators are the only runtime cost TypeScript types add in the first cut. They are generated code over `Value` and are agreed by a generated
input set (section 7.6) per type.

### 10.4 What the checker does not give us

`any` (explicit) is `Value` everywhere; `unknown` is `Value` with no operation except a checked test; a `number` typed by a claim alone
is `Value`. This is the cost named in section 12, and it is why the subset is defined by the translation's own flow rather than by the
checker's types.

---

## 11. Worked examples from `corpus/web`

Each example gives the source, the translation (in the notation of this note, not Lean syntax), the rules used, and values to agree.

### 11.1 `src/fees/legacy-quote.js`: `legacyQuote`

Source (abridged; checked by `checkJs`, since `src/**/*.js` is in the tsconfig's `include`):

```js
const BASE = { 0: 25, 1: 75, 2: 200, 3: 350 };
const DISCOUNT = { 0: 0, 1: 10, 2: 25 };
export function legacyQuote(toolClass, minutes, tier, weekend) {
  const base = BASE[toolClass];
  const discount = DISCOUNT[tier];
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}
```

Translation:

```
BASE     = js.rec.obj0 [("0", num 25), ("1", num 75), ("2", num 200), ("3", num 350)]      -- rule object-literal
DISCOUNT = js.rec.obj1 [("0", num 0), ("1", num 10), ("2", num 25)]
legacyQuote = λ toolClass:num. λ minutes:num. λ tier:num. λ weekend:bool.
  base     = js.member-dyn BASE toolClass                  -- rule member-dynamic (numeric case): Value, Undef when absent
  disc     = js.member-dyn DISCOUNT tier
  units    = floor-neg-ceil (fBin div minutes 15)          -- rule math-floor: ceil(x) = -floor(-x)
  factor   = if weekend then num 1.2 else num 1           -- literals are the binary64 constants
  inner    = js.mul (js.mul (js.mul (num units) base) factor) (js.sub (num 1) (js.div disc (num 100)))
  result   = js.math-round inner                           -- rule math-round, over Value -> num
  return result                                            -- a num: no throw is possible on these paths
```

Notes on the translation:

- `js.member-dyn` on `BASE` with key `toolClass` is the numeric case of rule `js.rule.member-dynamic`: the keys of `BASE` are the
  integral strings `"0"` to `"3"`, so the lookup is a numeric comparison. `toolClass = 7` matches none, so `base` is `Undef`. No
  number-formatting model is needed, and the rule is exact for every double, including non-integral ones (which match none).
- `js.mul` on `Undef` applies `ToNumber(undefined) = NaN`, so the result is `NaN`, which V8 gives too (`1 * undefined` is `NaN`).
  The claim `number` for `base` plays no part.
- `legacyQuote` cannot throw on any input: its operations are `fBin` on numbers and `Value` coercions that do not throw, so the
  function has no completion wrapper (section 9.2).

Values to agree with Node 24.15.0 (the rule's own values are in `CONTRACT.md`, "Fee rule"):

| call | Node 24.15.0 | rule answer (`CONTRACT.md`) | notes |
|---|---|---|---|
| `legacyQuote(0, 15, 2, false)` | 19 | 18 | the documented difference: `25 * 1 * 1 * 0.75 = 18.75`, rounded to 19 |
| `legacyQuote(7, 15, 0, false)` | NaN | -2 | an unknown class |
| `legacyQuote(1, 7, 1, true)` | 81 | 81 | every intermediate lies near an integer, so the rounding step is exercised on a value that is not exactly integral |

The first row checks the tie rule of `js.math-round` (18.75 rounds up). The second checks the `NaN` path. The third exercises
rounding of a value that is close to, but not exactly, an integer. The expected values are to be confirmed by the agreement run
(section 7.5); they are not taken from the rule's table.

### 11.2 `src/availability.ts`: `allSlots` and `slotGrid`

Source:

```ts
export function allSlots(): string[] {
  const out: string[] = [];
  for (let minute = 8 * 60; minute <= 21 * 60 + 45; minute += 15) {
    const hh = String(Math.floor(minute / 60)).padStart(2, "0");
    const mm = String(minute % 60).padStart(2, "0");
    out.push(`${hh}:${mm}`);
  }
  return out;
}
export function slotGrid(freeSlots: readonly string[]): SlotCell[] {
  const free = new Set(freeSlots);
  return allSlots().map((slot) => ({ slot, free: free.has(slot) }));
}
```

Translation (the loop, the `Set`, the callback):

```
allSlots = λ unit. allSlotsLoop 480 (arrMake string-empty)        -- counted loop, rule counted-loop
allSlotsLoop = λ minute:num. λ out:arr.
  if minute <= 1305 then                                           -- 21*60+45 is the literal bound
    let hh = js.padStart2 (js.str.ofNum (floor (fBin div minute 60)))   -- floor: primitive; String: integral model
    let mm = js.padStart2 (js.str.ofNum (fmod minute 60))              -- fmod: primitive, % on num
    allSlotsLoop (fBin add minute 15) (arrPush out (js.concat hh (":" ++ mm)))
  else out
slotGrid = λ freeSlots:arr. let free = js.setOf freeSlots in           -- Set model, insertion order
  arrMap (allSlots unit) (λ slot. js.rec.cell [("slot", slot), ("free", bool (js.setHas free slot))])
    -- rule map-pure: the callback has no latent effect and cannot complete abruptly (setHas is total)
```

Notes:

- The loop is a counted loop (`js.rule.counted-loop`): the induction variable is `number`, the step is the literal `15`, the bound is the literal
  `21*60+45`, and it is not assigned in the body. The `%` and `Math.floor` use the two float primitives of section 2.1, so `allSlots` depends on
  the proposal; without it the translation refuses at `minute % 60` (the census would name `js.refused.rem-not-proposed`).
- `String(n)` for these integers is the integral model (`|n| < 2^53`, section 3.2).
- The result is a `SlotCell` record per slot, field order `slot`, `free` (from the object literal, rule `js.rule.object-literal`).
- `freeSlots` is `readonly string[]`: an array parameter from outside the unit is checked by its validator on entry (section 10.3).

Values to agree: `allSlots()` has 56 entries, from `"08:00"` to `"21:45"` ((1305 - 480) / 15 + 1 = 56, a derived count); `slotGrid(["08:15"])`
marks exactly the `"08:15"` entry free.

### 11.3 `src/availability.ts`: `utcDay`

Source:

```ts
export function utcDay(date: Date = new Date()): string {
  return date.toISOString().slice(0, 10);
}
```

Translation:

```
utcDay = λ date:Value. (if date is undef then perform "host.clock.now" unit else no effect)
  -- the translated type is   arrow Value ["host.clock.now"] (js.Completion str)
  -- so every caller, even one that passes a date, carries the latent effect (conservative, default-deny)
  let d   = if undef date then js.Date.ofMs (perform "host.clock.now" unit) else date
  let iso = js.Date.toISOString d          -- library: ISO format; RangeError completion for invalid time values
  return normal (bytesSlice iso 0 (2*10))  -- .slice(0, 10): code units, so bytes 0..19
```

Notes:

- `date: Date = new Date()` is the default-parameter rule: the default runs only when the argument is `undefined`.
- The effect is in the function's type, so the authority check sees `host.clock.now` at every call site, not only the default path.
  Its response is recorded in the trace, so the output is reproducible from the trace.
- `toISOString` on an invalid date throws a `RangeError`; the function's type therefore contains a completion, and the callers wrap it (section 9.2).
- The timezone is not involved: `toISOString` is UTC. The timezone enters through `getDay()` in `src/pages/index-page.ts` (line 110,
  `new Date(startsAt).getDay()`), which is the effect `host.tz.offset` (section 9.7), not a refusal.

Values to agree: with the clock answer `0`, `utcDay()` is `"1970-01-01"`; with a date value of `2027-03-14T12:00:00Z`, `utcDay(d)` is
`"2027-03-14"`, and the second call performs no clock read on the path that uses the argument, while its type still lists the effect.

---

## 12. Coverage, measured, and the cost of B

All figures are `grep` or `wc` text counts over `corpus/web/src` excluding `generated/`, which are 30 files and 1185 lines (`wc -l`).
They are not the WG-6541 checker export. The first milestone (section 14) replaces them with the export's census.

- **Files that contain a pattern first-cut refuses, by text match.** 13 of 30 files match a first-cut-refusal pattern (`Proxy`, `Reflect.`, `import(`,
  `extends HTMLElement`, `@element`, `getDay`, regex literals and regex calls, `function*`, `WeakRef`). This overstates the refusal: the
  `import(` pattern also matches a type-only `typeof import("fflate")` in `src/globals.ts`, and `getDay` is an effect, not a refusal. The
  files with a real first-cut refusal are `store.ts` (Proxy), `templates.ts`, `router.ts`, `format.ts`, `export.ts` (regex), `elements/*` (host
  subclass and decorators) and `plugins/inline.ts` (open import). The text count does not say how many files a real census would block;
  it is the first step's job to say so. What the count does show is that the first cut would block a large share of the web unit,
  and that this is the honest cost of B.
- **Constructs that are in the first cut.** `async`/`await` (34 `await` lines, 19 `async` lines), promises (`Promise.all`), classes (16
  `class` lines), private fields (5 lines), `Map`/`Set` (7 lines), `Math.*` (10 lines), `String(`/`Number(` (33 lines), `innerHTML` and
  `document.*` as host effects (5 and 14 lines), `Worker` as a host effect (12 lines), `JSON.*` (2 lines; 4 with `.json()`), `Date`
  (5 lines), `instanceof` (5 lines), template literals and tagged templates (`html` in `templates.ts`).
- **Constructs with no occurrences, so no first-cut cost:** `eval`, `new Function`, `with`, generators, `arguments`, `sort`, `Intl`, `toLocaleString`,
  `WeakRef`, `prototype` writes.

The largest single cost is `RegExp` (four files, including `templates.ts`, which every page uses for escaping). The second is the
element classes (`extends HTMLElement`, `@element`). The third is the proxy store. Each has a named lift in section 8, and the owner
chooses the order (section 13). Dependency order decides the milestones, not these counts.

**Where B breaks.** The typed subset is sound only for what the checker and the flow can prove, so every dynamic corner is a refusal.
That is what VISION allows (a named refusal with a location, never an approximation), but it is not "the whole codebase" until the refusals
are lifted. The vendored libraries under `corpus/web/vendor` (`fflate`, `nanoid`, `three`) are excluded from the checked program and are
third-party code; B would refuse any that use prototype assignment (`prototype-write`) and would need their semantics as stated trusted
objects. Their use was not measured for this note.

---

## 13. Decisions the owner must make

- **The two float primitives** (`floor`, `fmod`): admit as primitives-as-data (proposed), or as kernel constructors in `Num.lean`. Choose the
  evidence class accepted for them: a Lean proof, or a sampled differential run that `CommitPolicy` accepts.
- **String representation**: UTF-16LE bytes (proposed, section 4.2), or a dedicated kernel string type. Accepting the bytes route means
  string equality and ordering are library code, and the first benchmark decides whether `bytesEq` is proposed.
- **Exceptions**: the completion encoding (proposed, section 9.2), with a kernel `catch` held until the benchmark shows the cost.
- **Event loop**: shell-driven turns with the job queue as program data (proposed, section 9.6), or the host driving microtasks.
- **Nested host dispatch**: whether `dispatchEvent` listeners run as nested turns or queued turns for the web unit (section 9.7).
- **test262**: which commit to pin, and whether the subset rule of section 7.2 is accepted as written. The download follows the
  verify-downloads rule.
- **Browser oracle**: pin a browser build for host agreement, or keep host behaviour as a stated assumption checked by the acceptance suite
  (section 7.4).
- **RegExp**: a first-cut model that is the ECMAScript matcher (four files unblocked, including `templates.ts`), or a later milestone.
- **Proxies and the reactive store**: a later-model object model with tags (section 9.5), or an owner decision that `src/store.ts` stays refused.
- **Local timezone**: the `host.tz.offset` effect (proposed), or refusing `getDay` in `index-page.ts`.
- **Eval**: refusal accepted as written (section 9.1). The text count finds no use.
- **Where the JavaScript library's definitions live.** The value model, heap, completions and built-in models are layer-3 objects that
  the plugin generates into the store (section 1). `docs/VISION.md` says layer 3 is the core and stays general. Choose: plugin-generated
  objects in the store (proposed, as the Rust translation does), or a general "host language library" in the core, which would need its
  own kernel proposal.

---

## 14. Steps, in dependency order

Each step depends on the one above it. None has a duration.

- **Layer 1 for the web unit.** Ingest every `.ts`, `.js`, `dist/*.js`, `dist/*.js.map` and `.d.ts` file of `corpus/web` with its bytes. Gate:
  text round trip, export twice gives identical bytes, `web-build.sha256` matches.
- **Export census.** Replace the `ts.refused.*` census (`TypeScriptPlugin/Census.lean`) with the section 8 closed list: one count per refusal name
  and each location. Gate: the census prints, and every refused node is located.
- **Float primitives.** Owner decision on section 2.1, then the two primitive objects with their evidence. Gate: admission accepted by the
  transaction gate (`Noema.Primitive.admission`).
- **Value model, heap and strings.** `Noema.Js` values, the heap, UTF-16 strings, completions. Gate: the numstr fixture and a new string fixture
  agree with node.
- **Built-in models for the three worked examples** (section 6, the rows used by section 11). Gate: test262 T1 subset for those built-ins agrees.
- **Translation rules for the subset** (section 5), one rule at a time with its failing fixture. Gate: section 7.5 gates for each function.
- **The three worked examples** (section 11) as the first translated functions. Gate: the values of section 11 agree with node.
- **The fee and availability modules** (`fees/*`, `availability.ts`, `format.ts`), then the rest of the non-DOM modules.
- **Host effects table** (section 9.7) generated from the DOM declarations, and the validators of section 10.3.
- **Lifts of refusals**, in the order the owner chooses in section 13: regex, then the element classes, then the proxy model.
- **Whole web unit**: the acceptance suite of `corpus/tests/acceptance` run against the emitted code, with the agreement of each function.

---

## 15. Risks

- **Coverage is the main risk.** Section 12: the text count puts a large share of the 30 web files behind a first-cut refusal. A refusal list this
  long is honest, but it can make the first complete result a small one.
- **Completion overhead.** Every throwing path pays a discriminant. Unmeasured for Quarry. This is the one place a kernel `catch` would
  change the design (section 2.2).
- **Unsound claims.** Any rule that uses a checker type for representation must derive it from flow (section 10.1). A rule that does not
  will be caught by a fixture like `legacyQuote(7, ...)`, but only if the fixtures include the claim-breaking inputs.
- **Shape closure.** The record representation assumes the shape of a class instance is closed. A write that the census does not see (a
  `this[k] = v` through a call) would break it. The closed-world check must be whole-program across the unit.

---

## 16. Files relied on

- `docs/VISION.md`: "Two levels of fidelity", "Three layers of representation", "Canonical form only where proven; positions are behaviour",
  "How an ingestor is built", "Rules that follow".
- `docs/agents/BRIEF.md`: the language laws, the test budget, the rule that each rule keeps one failing test, the kernel rules.
- `AGENTS.md`: ambiguity goes to the owner.
- `docs/plugins.md`: "What a plugin contributes", "The layer-2 dialect contract", "The general harness", "Trace replay".
- `docs/SPEC.md`: sections 5 (primitives as data), 6 (authority, `host.` prefix), 8 (purity and the shell).
- `docs/SECURITY.md`: "Primitive agreement" (WG-6272) and process trees (sandbox caps).
- `Noema/Core/Syntax.lean`: `Ty` (`int`, `f64`, `bytes`, `array`, `arrow` with latent effects, `adt`, `tvar`), `Lit`, `Prim` (`fBin`, `fCmp`,
  `bytesGet`, `bytesSlice`, `bytesConcat`, `arrPush`, `arrMap`, `callForeign`), `Expr` (`fn`, `app`, `letE`, `ref`, `con`, `case`, `ite`,
  `perform`, `fail`), `DefDecl`, `Program`, `EffDecl`.
- `Noema/Core/Machine.lean`: `Value`, `Step.request`, `Step.failed`, `resume`, `run`.
- `Noema/Core/Num.lean`: `FloatOp` (add, sub, mul, div, min, max), `FloatUnOp` (neg, abs, sqrt), `FFmt.cmp`, `FFmt.f64`.
- `Noema/Core/Typing.lean`: `HasType` (rank-1 definitions, effect subset check at `app`).
- `Noema/Primitive/Agreement.lean`, `Noema/Primitive/Admit.lean`: primitive agreement statements and admission.
- `Noema/Lib/Map.lean`: sorted finite maps, `OrdCmp`; `Noema/Lib/Str.lean`.
- `Noema/Layer2/Contract.lean` and `plugins/rust/translate/RustTranslate/`: `Heap.lean` (heap threaded as a parameter), `Dyn.lean` (closed-world
  dispatch), `Body.lean` (blocks as definitions, `goto` as a call), `Refusal.lean` (closed refusal list), `Ty.lean` (types), `COVERAGE.txt`.
- `plugins/typescript/TypeScriptPlugin/Export.lean`, `Census.lean`, `Layer2.lean`, `NumStr.lean`, `plugins/typescript/export/tsexport.cjs`,
  `plugins/typescript/pins.json`, `plugins/typescript/fixtures/numstr.txt`, `plugins/typescript/fixtures/web-build.sha256`.
- `corpus/CONTRACT.md` (toolchain, fee rule, product behaviour, directory ownership), `corpus/CLAIMS.md`, `corpus/web/tsconfig.json`,
  `corpus/web/src/**` (the worked examples: `fees/legacy-quote.js`, `availability.ts`, `fees/flags.ts`, `worker.ts`, `store.ts`,
  `elements/tool-card.ts`, `pages/index-page.ts`, `plugins/inline.ts`, `widgets/load.ts`, `api.ts`).
- Workgraph keys referred to: WG-6240 (primitives as data), WG-6272 (primitive agreement), WG-6441 (Rust translation rules), WG-6476
  (layer-2 contract), WG-6500 (number and string mapping for every target), WG-6531 (Quarry), WG-6541 (TypeScript export), WG-6549 (this design).
