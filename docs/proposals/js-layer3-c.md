# Proposal C: a shared dynamic-language core for JavaScript and Python

Task-ID: WG-6549 (proposal C of three). Read-only design note: nothing was built, run or tested for this document.
Sources: Noema `master` at `438b08c`; the kernel under `Noema/Core/`; `plugins/rust/translate`; `plugins/typescript`
(WG-6541); `plugins/python` (WG-6551); `corpus/CONTRACT.md` and `corpus/web` (Quarry).

**The short answer.** Give JavaScript and Python one dynamic-language core, and keep every language rule in its
plugin. The core supplies four general machines that both languages need and that have no language in them: an
insertion-ordered property map, a heap of mutable objects threaded as a value, in-machine effect handlers with
continuations as data, and an event-loop driver with recorded host effects. Two kernel additions are proposed to the
owner: in-machine handlers (`K1`), needed for exceptions, generators and `await`, and IEEE 754 round-to-integral plus
floating remainder (`K2`), needed by Quarry's own fee code. A code-unit string type (`K3`) is deferred. No
dynamic-typing construct is added to the kernel: a dynamic value is a closed algebraic type in each plugin, which the
kernel already expresses. Prototype chains, MRO, coercions, property-key rules, `this`, and the event-loop ordering
policy stay in the plugins as library models, each checked against its own oracle.

---

## 1. What is shared, and what must stay per language

The question is how much of the dynamic machinery can be shared without giving up exactness. A shared rule is only
worth having when it means the same thing in both languages. Where the two languages differ, a shared abstraction
would be a lossy approximation, which `docs/VISION.md` (Rules that follow, "Refuse rather than approximate") forbids.

| Concept | Shared core (general, no language in it) | Plugin (language rule) | Why this split |
|---|---|---|---|
| Heap of mutable objects | Object table and threaded heap (`§3.1`) | Object kinds and internal slots | Both languages mutate objects in place with identity; the Rust translation already threads a heap this way (`docs/design/rust-memory-model.md`). |
| Property map | Insertion-ordered map with deletion (`§3.2`) | Key normalisation; integer-key ordering rule (JS) | Python `dict` and JS string-keyed properties both keep insertion order. `Noema/Graph/OMap.lean` is sorted, not insertion-ordered, so it is not reused for this. |
| Prototype or class lookup | Nothing | JS `[[Prototype]]` walk; Python MRO (C3) plus `__getattr__`, descriptors | The two lookup algorithms differ in result, not only in shape. A shared walker would be wrong for one of them. |
| Closures and environments | `Value.clo` and `Expr.fn` already exist (`Noema/Core/Machine.lean`, `Noema/Core/Syntax.lean`) | How `this`, `arguments`, `nonlocal` and sloppy-mode rules bind | No addition needed; see `§2.3`. |
| Exceptions | Effect handler frame (`K1`) | JS `throw`/`catch`/`finally` and V8 error objects; Python exception classes and `__exit__` | The mechanism is generic; the matching rules are per language. |
| Generators and async | Continuations as values (`K1`) | JS generator and promise objects; Python generator and coroutine objects | Both suspend a function and resume it later. The state objects differ. |
| Event loop and job queue | Driver run by `NoemaShell` with recorded host responses | JS microtask and timer ordering; Python `asyncio` loop | The queue data structure is shared; each language's ordering policy is its own. |
| Numbers | `Noema/Core/Num.lean` (binary64, fixed-width ints, unbounded `int`), `K2` | JS: `Number` is binary64 and `BigInt` is `int`; Python: `int` is `int`, `float` is binary64, floored `%` | The number types are close; the coercions and `%` rules differ. |
| Strings | `array u16` / `array u32` (no addition, `§2.3`) | JS: UTF-16 code units; Python: code points, lone surrogates allowed | The kernel `str` is a Lean `String`, which cannot hold a lone surrogate (see `§2.3`). |
| Coercions and equality | Nothing | JS `ToPrimitive`, `ToNumber`, `==`; Python `__eq__`, `__hash__`, `bool()` truthiness | These are exactly the language-specific semantics. |
| Types | Nothing | TS: erased (`§8`); Python: `typing` is erased by CPython | Types are not runtime behaviour in either case. |

The reuse case is strongest for the heap, the ordered map and the handler machinery. Those are where a shared core can
be made exact for both languages without a language-specific branch. For everything else, sharing would add an
abstraction that one language must work around, and the exactness argument would be harder to audit.

---

## 2. Kernel additions, each an owner proposal

The kernel's facts that matter here (`Noema/Core/Syntax.lean`, `Noema/Core/Machine.lean`):

* `Value` has literals, closures `clo env body`, constructor values `con` and arrays `arr`. There are no mutable
  references and no continuation values.
* `Expr.perform op arg` suspends the machine: `Step.request op arg k` returns the continuation `k : List Frame` to the
  host. The continuation is already first-order data.
* `Expr.fail ty msg` is a terminal `Step.failed`. Nothing in the kernel can catch it.
* `Ty.arrow dom eff cod` carries latent effects as `List EffId`. `EffDecl` gives the argument and result types of an
  operation.
* `Prim.callForeign` is the only route to foreign code, and the reference machine refuses it.

### 2.1 `K1`: effect handlers with continuations as values (proposed now)

**Addition.** A handler expression `Expr.handle op body handler` and a continuation value `Value.cont (k : List Frame)`,
with `Expr.resume kv e` applying a continuation value to a value. Frames and values become mutually inductive, as
`Expr` and `Ty` already are.

**Behaviour.** When `perform op arg` is reached and the nearest enclosing `handle` has the same `op`, the machine
pushes no request. It evaluates `handler` with the argument and `Value.cont k`, where `k` is the frames between the
`perform` and the `handle`. Otherwise the request goes to the host exactly as now. Resumption is pure, so a
continuation may be resumed more than once; JavaScript and Python never do, and the plugins do not rely on it.

**Justification.**
* JavaScript: `try`/`catch`/`finally` (`throw` becomes `perform js.throw`), generators (`yield` performs
  `js.yield`), `async` functions and `await` (`perform js.await`). Python: `try`/`except`/`finally`, generators,
  coroutines.
* The machine already reifies the continuation (`Step.request ... k`), so a handler is one frame kind and one rule for
  `perform`, not a new evaluation model.
* Without `K1`, exceptions would only reach the host, and each generator or `async` function would need a
  plugin-side CPS or state-machine conversion. That conversion is exact in principle but large, and it would be
  re-proved for every language that needs suspension.

**Impact.** New constructors in `Expr` and `Value`; one new `Frame` (`handleFrame op env handler`); a step rule in
`Noema/Core/Machine.lean`; `FrameTy` and `ConfigTy` in `Noema/Core/Safety.lean`; one `HasType` case in
`Noema/Core/Typing.lean`. No change to `Lit`, `Prim`, or the existing proofs' statements, though the proofs that case
on `Expr` or `Frame` must be extended. Under the BRIEF, the kernel change is proposed here and not made.

### 2.2 `K2`: IEEE 754 round-to-integral and floating remainder (proposed now)

**Addition.** `FloatUnOp.roundIntegral (mode)` with the five IEEE modes (ties-to-even, ties-to-away, toward +∞, toward
−∞, toward zero), and `FloatOp.rem` as the IEEE truncating remainder (C `fmod`, exact).

**Justification (general, both languages, and in the repo already).**
* Quarry's legacy fee code calls `Math.ceil` and `Math.round` (`corpus/web/src/fees/legacy-quote.js`). `Math.floor`
  is used by `Format.cents` in `corpus/web/src/format.ts`, and `Math.ceil` by `Format.minutesBetween` in the same file. Python's `math.floor`, `math.ceil` and
  `round` (ties to even) need the same modes.
* `%` on JavaScript numbers is the truncating remainder. The Rust translation refuses `rvalue:float-rem` at
  `plugins/rust/translate/RustTranslate/Body.lean:448` (listed in `plugins/rust/translate/COVERAGE.txt`), so the gap is
  already visible in another plugin. Python's floored `%` is built from `rem` with a sign correction in the plugin.
* `Noema/Core/Num.lean` already states IEEE binary32/binary64 with round-to-nearest-even; these modes are the same
  kind of general capability and are checked the same way.

**Impact.** New constructors in `FloatUnOp` and `FloatOp`; their `Prim.eval` cases and the unpacking in `Num.lean`.
JavaScript's `Math.round` (ties toward +∞, `-0` for inputs in `[-0.5, -0]`) is a plugin model built from
`roundIntegral(floor)`, a subtraction and a comparison, not a new mode (`§9`).

### 2.3 Considered and not proposed

* **A dynamic value type** (`docs/design/kernel-proposal-existential-cells.md`, option 4, `dyn(ty, value)`). Not needed
  here. That document's problem is a heap that must hold values of many types at once, which forced one array per
  content type in the Rust translation. A dynamic language has one closed sum per plugin (`Js.Value` with constructors
  `undefined`, `null`, `bool`, `num`, `big`, `str`, `sym`, `obj`; `Py.Value` likewise). Every heap array then has one
  content type, and the kernel's `adt` and `array` already express it. The option would be needed only if a heap had
  to mix values of two plugins' sums. That is not a case the two languages need.
* **A mutable heap as a kernel store** (a field in `Config` read and written by `Prim`s). Not proposed now. The heap is
  threaded as a value instead, as in `plugins/rust/translate/RustTranslate/Heap.lean` (`§3.1`). Threading is exact
  because JavaScript and Python evaluate in one sequential order, and it leaves the kernel and its proofs unchanged.
  The trigger to propose a kernel store is a measured cost in the agreement runs (`§5`), recorded as an owner decision.
* **Code-unit strings** (`K3`, deferred). JavaScript strings are UTF-16 code units and may hold lone surrogates; the
  TypeScript export already encodes them that way (`plugins/typescript/TypeScriptPlugin/Export.lean`, `JsStr := Array
  UInt16`). Python `str` may hold lone surrogates too. The kernel `str` is a Lean `String` and cannot. The plugins use
  `array u16` (JS) and `array u32` with a range check (Python) instead, which needs no addition. A packed string type
  is proposed only if measured string cost requires it. This also bears on the Python plugin: whether its current use of
  kernel `str` (`plugins/python/PythonPlugin/Translate.lean`) refuses surrogate literals is for WG-6551 to confirm.
* **Closures over environments.** Already present: `Expr.fn` builds `Value.clo env body`. Mutable captured bindings
  (JavaScript closures over `let`, Python `nonlocal`) are heap slots, not environment cells, so the environment stays
  immutable and needs no change.
* **The job queue as a kernel effect.** Not proposed. Microtasks, timers and promise reactions are data in a Noema
  library, run by a driver in `NoemaShell` (`§7.5`). Only the host effects the driver answers are kernel-visible, and
  those are ordinary `EffDecl`s.

---

## 3. The shared core, as plugin-visible machinery

These are library definitions in the core, not kernel constructs. They are general and contain no JavaScript or Python
rule. Their names below are proposals.

### 3.1 Heap of objects (threaded)

```
structure Heap where
  objs : Array Obj        -- index = object id; ids are never reused
  -- other fields: the plugin's global state (realm, symbol table), threaded likewise
```

A function of a dynamic language takes the heap and returns it with its result:
`def f (h : Heap) (args : ...) : Heap × Result`. Every operation that can reach user code (a getter, `valueOf`, a
proxy trap, a callback) threads the heap through. This is the shape of the Rust translation's cell heap
(`plugins/rust/translate/RustTranslate/Heap.lean`: "the heap is threaded as the last parameter and the last result
component"). It is exact because both languages order their effects, and the Lean machine applies updates in that
order. The kernel's byte buffers are updated in place when unshared (`Noema/Core/Syntax.lean`, `Lit.bytes`); the same
in-place rule is to be required of `Value.arr` so the threading does not copy the table at each step. That requirement
is a runtime property to be checked, not something the kernel states today.

### 3.2 Object with insertion-ordered properties

```
structure Obj (V : Type) where
  kind  : Kind        -- plugin tag: ordinary, array, function, arguments, class, ...
  props : OrdMap PropKey (Slot V)   -- insertion order kept; O(log n) lookup
  extensible : Bool
  -- no prototype field: the parent link is an internal slot the plugin defines

inductive Slot (V : Type) where
  | data (v : V) (writable enumerable configurable : Bool)
  | accessor (get set : Option V) (enumerable configurable : Bool)
```

`OrdMap` is an insertion-ordered map with deletion, a shared library type. `PropKey` is a plugin type. The core has no
parent (prototype) link, so each language's lookup is a plugin walk over its own internal slot. Ownership order
(`OwnPropertyKeys` in JavaScript, which lists integer keys in ascending order before strings in insertion order) is a
plugin function over `OrdMap`.

### 3.3 Handlers and continuations

`K1`, used through two library functions: `throwTo` (`perform js.throw v`, caught by the nearest `handle`) and
`suspendWith` (`perform op v`, returning the continuation as `Value.cont`). Generators, promises and `await` are built on
these.

### 3.4 Host effects and the driver

Host capabilities are `EffDecl`s, one per operation: `host.clock.now`, `host.random`, `host.timer.wait`, `host.io.*`. The
`NoemaShell` driver answers them and records each response in a trace, in the style of the recorded host traces of
`NoemaShell/Replay.lean`. A run is then a function of its inputs and the recorded responses.

---

## 4. The ECMAScript plugin (`plugins/js`, proposed name)

Plugin-side models, each a named Noema definition with its agreement evidence (`§5`):

* **Values.** The `Js.Value` sum above. `undefined` and `null` are distinct constructors. `num` holds a binary64 bit
  pattern (`Noema/Core/Num.lean`), so `-0` and each NaN payload class are distinct. `big` holds an unbounded `int`
  (BigInt).
* **Conversions.** `ToPrimitive` (with `valueOf` and `toString` lookups, which can run user code and therefore thread
  the heap), `ToNumber`, `ToNumeric`, `ToString` (Number-to-string is the shortest round-trip rule, already fixed by
  the oracle in `plugins/typescript/fixtures/numstr.cjs` and `plugins/typescript/TypeScriptPlugin/NumStr.lean`),
  `ToPropertyKey`, `ToBoolean`, `==`, `===`, `typeof`.
* **Lookup.** `[[Get]]`, `[[Set]]`, `[[HasProperty]]`, `[[Delete]]` as a walk along the parent slot, with accessor
  calls. A getter is a closure called with the receiver, threading the heap.
* **Functions.** `Expr.fn` for ordinary functions. `this` is a parameter whose binding depends on the call (method,
  plain call, `new`, `call`/`apply`/`bind`). Sloppy-mode `this` boxing and the mapped `arguments` object (aliasing with
  the parameters) are heap slots.
* **Classes, `new`, `super`, `new.target`.** Plugin lowering to functions with a home-object slot.
* **Exceptions.** `throw`, `try`/`catch`/`finally` on `K1`. Built-in errors (`TypeError`, `RangeError`) are objects whose
  messages are as in `§6.2`.
* **Generators and async functions.** A generator object holds a `Value.cont` and a state. `next(x)` runs
  `resume k x` inside a `handle js.yield`. An `async` function is a generator-like suspension on `js.await`, resumed by
  a promise reaction.
* **Built-ins**, one library model each: `Object`, `Array`, `String` (code units), `Number`, `Math`, `Set`, `Map`,
  `JSON`, `Symbol`, `BigInt`, `Promise`, `Date` (clock effect, `§7.4`). `RegExp` is refused at first (`§6`).
* **TypeScript.** The rules for namespaces, enums and parameter properties are the emitted JavaScript shapes of the
  pinned `tsc` 5.0.2 (`§8`).

Quarry's `format.ts` and `legacy-quote.js` are plain JavaScript and TypeScript and need only the models above and
`K2`.

---

## 5. Oracle and agreement method

### 5.1 The oracle

* **Engine.** Node 24.15.0, the version `corpus/CONTRACT.md` pins ("node | 24.15.0 | used for scripts only"). The pinned
  executable is recorded in `plugins/typescript/pins.json` with its SHA-256 (`3331e1ff…9b4a5`). The pin is extended to
  a `plugins/js/pins.json` file, and the harness refuses a different binary, as the Python plugin does for CPython
  (`plugins/python/FORMAT.md`, "The pinned interpreter").
* **Environment fixed by the harness, and recorded in the seed.** No inherited environment; a fixed working directory;
  `TZ=UTC` (the Date model assumes it, see `§6`); no network; `Intl` not loaded (`§6`). A program whose output depends on
  an unfixed input is refused, not run with a guessed value.
* **TypeScript.** `tsc` 5.0.2 from `plugins/typescript/pins.json` emits the JavaScript that runs. Node runs that
  emitted file, so TypeScript agreement is agreement of the emit.
* **Sandbox.** Each Node run is a sandboxed run under a memory cap of at most 8 GiB and a wall limit, as the agent
  rule requires.

### 5.2 Per-function agreement

For each function translated, a fixed-seed generator produces inputs from edge classes: `NaN` (each payload class),
`±0`, `±Infinity`, `±2^53`, values at the `.5` boundaries, `""`, `undefined`, `null`, lone surrogates, objects with
`valueOf` and `toString` that record their calls, and arrays and objects with accessors. Node runs the original function
and the harness serialises its result canonically: a tag, a binary64 bit pattern, string code units, or an object's
ordered property list with its kinds. The Noema machine runs the translation on the same inputs and serialises the
same way. The two outputs are compared byte for byte. The fixture pattern is the one `plugins/typescript/fixtures/numstr.cjs`
already uses.

### 5.3 test262 subset

A subset of tests from `test262`, at a commit recorded in `plugins/js/pins.json` (the commit is an owner choice and is
not chosen in this note). The subset, by directory:

* `test/language/expressions/division`, `multiplication`, `addition`, `typeof`, `equals`, `strict-equals`
* `test/language/expressions/call`, `test/language/statements/try`, `test/language/statements/generators`,
  `test/language/statements/async-function`
* `test/built-ins/Math/round`, `ceil`, `floor`, `min`, `max`
* `test/built-ins/Number/prototype/toString`
* `test/built-ins/String/prototype/padStart`, `test/built-ins/String/prototype/slice`
* `test/built-ins/Set`, `test/built-ins/Array/prototype/map`, `test/built-ins/Object/keys`
* `test/built-ins/Promise`, `test/built-ins/Date/prototype/toISOString`
* Refused, listed with their refusal names and not dropped: `test/language/eval-code`, `test/language/statements/with`,
  `test/built-ins/Function/prototype/toString` (for functions made by `eval` or `Function`), `test/built-ins/Proxy`,
  `test/built-ins/Intl`, `test/built-ins/RegExp`, `test/built-ins/WeakRef`, `test/built-ins/FinalizationRegistry`,
  `test/built-ins/Atomics`.

A test passes when the Noema model gives its stated outcome. Node is run on the same tests as a second check: a test
that Node 24.15.0 fails is recorded as an engine fact about the oracle, not as a Noema failure.

### 5.4 Gates

The repository's gates apply: text round trip, export twice gives identical bytes, per-function agreement, and the
rebuilt program's outputs against the original build. The agreement runs are coordinator checks on the stack, not tests
inside `scripts/test.sh`, which stays under its 60 s budget (`docs/agents/BRIEF.md`).

---

## 6. Refusal list

Each name is a named refusal with the construct's location, under the layer-2 contract (`docs/plugins.md`).

| Refusal name | Construct | Why | What would close it |
|---|---|---|---|
| `js.eval` | direct and indirect `eval(string)` | the code is made at run time; its meaning is not in the store | a run-time ingest effect that parses and checks the string, with its own agreement |
| `js.with` | `with (obj) stmt` | name resolution depends on the object's properties at each access | none planned; a `with` body is a dynamic scope |
| `js.function-ctor` | `new Function(string)`, and `setTimeout(string)` | string-to-code, as `eval` | as `js.eval` |
| `js.proxy` | `Proxy` objects and `Reflect` on them | every internal method dispatches to user traps | an internal-method dispatch that checks for a proxy; a plugin change, not a kernel one |
| `js.weakref` | `WeakRef`, `FinalizationRegistry` | observable collection order, not fixed by the spec | none; output depends on the collector |
| `js.shared-memory` | `SharedArrayBuffer`, `Atomics`, workers | shared mutable state across threads, which the language law forbids | none in the language; refused |
| `js.intl` | `Intl`, `toLocaleString` | locale data comes from ICU and changes with its version | a pinned locale data set as a recorded input |
| `js.regexp` | `RegExp` literals and methods | a regex engine with agreement is not yet written | a regex model with its own test262 subset (`built-ins/RegExp`) |
| `js.engine-message` | a printed built-in error message not in the pinned table | V8's text is observable when printed | a table of the pinned messages, each checked against the oracle |
| `js.stack-depth` | a program whose behaviour depends on hitting the call-depth limit | the limit depends on frame sizes | a stated depth as an input, once measured |
| `js.timer-order` | timers whose order depends on wall time | not reproducible | a recorded clock (`host.clock.now`) as a trace input |
| `js.host-zone` | local time zone or locale read from the host | depends on the machine | the zone as a recorded input; the harness fixes `UTC` |

**Supported, not refused.** `arguments` (mapped in sloppy code), sloppy `this` boxing, getters and setters, `new.target`,
`Function.prototype.toString` for ingested functions (§7.3), `Math.random` and `Date.now` (recorded effects, §7.4),
`async` and generators, the event loop with recorded clock and I/O (§7.5), and Node's host APIs. Each host API is an
effect with a default-denied grant, as the BRIEF requires, not a refusal.

---

## 7. Specific cases

### 7.1 `eval`

A direct or indirect `eval` is `js.eval`, refused with its location. The reason is structural: the string is code that
is not in the store, so the program's meaning cannot be the set of definitions Noema holds. Noema cannot "ingest" it
without running a parser and a checker on a value during execution, and that path is a separate design (a run-time
ingest effect, with its own agreement). `new Function` and string timers are the same case. A program that calls
`eval` is a whole-codebase question, so it stays a named refusal rather than a stated assumption (VISION.md, "Whole codebases, not the convenient part": code whose
meaning Noema cannot prove becomes objects with a stated evidence class, not a silent skip).

### 7.2 `with`

`with` changes name resolution at each access, depending on the object's current properties. The translation would need
a dynamic lookup at every free name in its body, and the body's free names are not known statically. It is refused
(`js.with`). Strict-mode code cannot contain it, so the refusal is precise.

### 7.3 `Function.prototype.toString`

Noema holds each ingested file's exact bytes (layer 1, `docs/VISION.md`, "Two levels of fidelity"). So a function that
the store ingested from source has its exact source text as a slice of its layer-1 node, and `toString` returns that
slice. This is supported, and it is more exact than an engine that re-serialises code. Two cases are refused:
functions created by `eval` or `new Function` (`js.eval`), and the text of functions the TypeScript emit rewrote (the
text of the emit is not the text of the source; the layer-2 node names which text is returned). Built-in functions
return the engine's `function name() { [native code] }` form, which is a model with a pinned text.

### 7.4 Getters, setters and proxies

A getter or setter is an accessor slot (§3.2). A property read that reaches an accessor calls its closure with the
receiver, threading the heap. Its side effects are ordinary. A proxy is refused (`js.proxy`): every internal method
would need a trap check, and the refusal names the operation that would need it. Object methods that take a
`Proxy` argument follow the same rule.

For `Date.now`, `new Date()` and `Math.random`: each reads a host effect (`host.clock.now`, `host.random`). The
response is recorded, so a run is reproducible. Quarry's `utcDay(date = new Date())` (`corpus/web/src/availability.ts`)
has that shape, shown in `§9`.

### 7.5 The event loop

The job queue is a Noema data structure: a FIFO of microtasks (promise reactions) and a timer table. The `NoemaShell`
driver runs it: it drains microtasks, then waits on `host.timer.wait` for the next timer, and each wait response is
recorded. Ordering inside the queue follows the spec (FIFO for microtasks; for timers, ascending due time, then
insertion order). Where Node's own ordering depends on wall time and is not fixed by the spec, the program is refused
as `js.timer-order`, unless the clock is recorded as an input. The oracle run uses a recorded clock, so the agreement
compares the same schedule in both.

Python's `asyncio` has its own loop policy, so its plugin uses the same queue structure with its own ordering rule.
The shared part is the queue and the driver. The ordering is not shared.

---

## 8. How TypeScript types relate: erased

**Decision in this proposal: types are erased at layer 3.** The meaning of a TypeScript program is the meaning of the
JavaScript that `tsc` emits (the oracle is `tsc` 5.0.2 plus Node 24.15.0). Types do not exist at run time, so a
translation that kept them would describe a different program. The checked export (`plugins/typescript`, `TSX1`)
records the checker's types as claims (`TYPE` lines, with the export's own comment saying "TypeScript's types are
unsound and erased"). Those claims are kept at layer 2 as annotations, and they are never used to justify a value
representation at layer 3 without an agreement check.

**Checked contracts, as an alternative, are not the default.** A contract inserts a run-time check that refuses a
value outside the declared type. That changes behaviour: the emitted JavaScript coerces where a contract would throw.
A contract is therefore a construct in the program that the author writes, declared as such (a `contract` form that
the seed records), not something inferred from the types. This is owner decision `D5` (`§11`).

The erasure rules are the emit rules of `tsc` 5.0.2, each a layer-2 rule with agreement evidence:
* type annotations, `as`, `!`, `satisfies` and type declarations are erased (census class `erased`,
  `plugins/typescript/TypeScriptPlugin/Census.lean`);
* `const enum` is inlined; an ordinary `enum` emits an object with reverse mappings, so `toolClassName` in
  `corpus/web/src/fees/flags.ts` (`ToolClassId[id]`) reads that object at run time;
* a `namespace` emits an IIFE that fills an object (`Format` in `corpus/web/src/format.ts`), so `Format.cents` is a
  property read on that object.

---

## 9. Worked examples from Quarry

These translations are illustrative: they show which rules apply and which library models and kernel additions each
needs. They are not checked Lean. Heap threading is written as `h`.

### 9.1 `legacyQuote`, `corpus/web/src/fees/legacy-quote.js`

Source (the legacy formula, kept on purpose):

```js
export function legacyQuote(toolClass, minutes, tier, weekend) {
  const base = BASE[toolClass];
  const discount = DISCOUNT[tier];
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}
```

Translation (`BASE` and `DISCOUNT` are module objects built once, with keys `"0".."3"` and `"0".."2"`):

```
legacyQuote h toolClass minutes tier weekend =
  let (h, base)     := get h BASE (toPropertyKey toolClass)      -- own data property, or undefined
  let (h, discount) := get h DISCOUNT (toPropertyKey tier)
  let (h, m)        := toNumber h minutes                        -- may run user valueOf
  let units         := roundIntegral ceil (f64div m 15.0)        -- K2
  let (h, b)        := toNumber h base                           -- undefined gives NaN
  let w             := if toBoolean weekend then 1.2 else 1.0    -- 1.2 is the correctly rounded binary64
  let (h, d)        := toNumber h discount
  let x             := f64mul (f64mul (f64mul units b) w) (f64sub 1.0 (f64div d 100.0))
  (h, Math.round x)                                              -- library model over roundIntegral floor
```

What this shows:
* `BASE[toolClass]` is a property read on a plain object. A tool class that is not `0..3` reads `undefined`, which
  `toNumber` turns into `NaN`, and `NaN` propagates through `Math.round` to the result. The translation does not
  special-case it; the model gives `NaN` because the spec does.
* The thread `h` is needed even though the arguments are numbers in practice. `toNumber` on an object argument runs a
  user `valueOf`, so the function is not provably effect-free from its types.
* `Math.round` needs `K2`. The plugin model is `round x = let f = floor x in if x - f >= 0.5 then f + 1 else f`, with
  `-0` for inputs in `[-0.5, -0]`, NaN and infinities passed through. `x - f` is exact for binary64 here, and the test262
  `Math/round` directory checks the edges.
* The result is a `Js.Value` of kind `num`.

Expected results, checked against the Quarry contract's table, to be confirmed by the agreement run:

| inputs | `legacyQuote` (Node 24.15.0) | the fee rule in `corpus/CONTRACT.md` |
|---|---|---|
| class 0, 15 minutes, tier 2, no weekend | 19 | 18 |
| class 2, 60 minutes, tier 1, no weekend | 720 | 720 |
| class 1, 45 minutes, tier 1, weekend | 243 (the rule gives 243) | 243 |

The first row is the wrong copy the contract describes. Its arithmetic is `1 * 25 * 1 * 0.75 = 18.75`, rounded to 19.
A query at layer 3 can state this difference as a fact: the two definitions, the legacy one and the rule's, are both
Noema objects, so the disagreement is a computed object, not a comment.

### 9.2 `Format.cents`, `corpus/web/src/format.ts`

Source:

```ts
export function cents(value: number | bigint): string {
  const n = Number(value);
  const sign = n < 0 ? "-" : "";
  const abs = Math.abs(n);
  return `${sign}$${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, "0")}`;
}
```

Erasure: `number | bigint` is erased, so the parameter is a `Js.Value`. The translation:

```
cents h value =
  let (h, n)    := toNumberFromNumeric h value    -- Number(v): BigInt goes to the nearest binary64
  let sign      := if f64lt n 0.0 then "-" else ""   -- NaN < 0 is false
  let abs       := f64abs n                         -- Noema fUn abs
  let dollars   := roundIntegral floor (f64div abs 100.0)   -- K2
  let cents     := padStart (numberToString (f64rem abs 100.0)) 2 "0"   -- K2 rem; ToString model
  concat [sign, "$", numberToString dollars, ".", cents]   -- template literal: ToString of each part
```

Results that the agreement run checks: `cents(-1)` gives `"-$0.01"`; `cents(NaN)` gives `"$NaN.NaN"`, because `NaN < 0`
is false, `abs % 100` is NaN, and `padStart` pads the three-character `"NaN"` to itself. The `numberToString` step is
the shortest round-trip rule of `§4`. The `Number(value)` step is where erasure meets the runtime: a `bigint` argument
and a `number` argument take different paths in `toNumberFromNumeric`, and the union type says nothing about which one
arrives. The translation has to handle both.

### 9.3 `slotGrid`, `corpus/web/src/availability.ts`

Source:

```ts
export function slotGrid(freeSlots: readonly string[]): SlotCell[] {
  const free = new Set(freeSlots);
  return allSlots().map((slot) => ({ slot, free: free.has(slot) }));
}
```

Translation:

```
slotGrid h freeSlots =
  let (h, free)  := newSet h (iterate h freeSlots)          -- Set(iterable): Symbol.iterator from Array.prototype
  let (h, slots) := allSlots h                              -- a fresh array
  let (h, mapFn) := get h (arrayProto) "map"                -- not an own property: prototype walk
  call h mapFn slots [closure (slot) => newObject h
        [ ("slot", slot), ("free", callMethod h free "has" [slot]) ] ]
```

What this shows:
* `allSlots().map` is a lookup that finds nothing on the array itself and returns `Array.prototype.map` from its parent
  slot. That is the prototype walk of `§4`. Python has no such walk; its `list.append` lookup goes through a type's MRO.
* The callback is a closure with `this` bound to `undefined` (module code is strict), and it captures `free` from the
  enclosing function's binding. `free` is immutable, so it stays in the environment; no heap slot is needed.
* `new Set(freeSlots)` iterates the array through its `Symbol.iterator`, a property keyed by a symbol. The symbol key
  is a `PropKey` variant (`§3.2`).
* The object literal `{ slot, free: ... }` builds an ordinary object with insertion-ordered keys, which the agreement
  run compares as an ordered list.

This example needs no kernel addition. It needs the shared object table and ordered map (`§3`), and the array,
`Set` and object models of `§4`.

---

## 10. Comparison of the approach

Measured by the three axes the note is judged on:

* **Fidelity.** Shared machinery is language-neutral, so exactness is argued once for the heap, the ordered map and the
  handlers. Language rules live in the plugin where each is tested against its own engine. The risk is a shared
  abstraction hiding a difference. The split above avoids that by not sharing the lookup and the coercions.
* **Kernel impact.** One kernel change with a real case (`K1`, handlers and continuations, touching `Syntax`, `Machine`,
  `Safety` and `Typing`) and one general float extension (`K2`). The heap, the ordered map, dynamic values and strings
  need no kernel change. That is smaller than a dynamic-value kernel type, and it keeps the proofs of the existing
  kernel intact apart from the cases `K1` adds.
* **Mechanical translatability.** Each rule in `§4` is a stated mapping from a TypeScript or JavaScript node to a library
  call with a heap thread, so the translator is a rule table, as the Rust translation is. The cost is verbosity in the
  translated code: every function carries the heap. The prototype walk and coercions are library code, so they are
  translated once, not per program.

Weak points, stated plainly. Threading the heap through every function makes the translated code large. The
alternative (a kernel store) is faster and larger in the kernel. Whichever is chosen, the trigger is measured. And the
`K1` addition changes four kernel modules, so it is the one change that needs the owner's sign-off before anything
else in this proposal is built.

---

## 11. Owner decisions

* **D1. Accept `K1`** (handlers with continuations as values). Needed for exceptions, generators and `await` in either
  language. Without it, each suspending construct needs a plugin-side state-machine conversion.
* **D2. Accept `K2`** (IEEE round-to-integral and floating remainder). Needed by Quarry's own fee code.
* **D3. Defer `K3`** (code-unit strings) until a measured string cost exists. The plugins use `array u16` and `array u32`.
* **D4. Heap as a threaded value, not a kernel store.** Recorded as the default, with the measured cost as the trigger
  for proposing a kernel store.
* **D5. TypeScript erased at layer 3**, with checked contracts only as a construct the author writes and the seed
  records, never inferred from annotations.
* **D6. Oracle environment**: `TZ=UTC`, no `Intl`, no inherited environment, Node 24.15.0 by SHA-256. The `plugins/js/pins.json`
  file needs its own sign-off.
* **D7. The test262 commit.** Not chosen here. The subset in `§5.3` is the proposal; the commit is the owner's pin.
* **D8. Placement of the shared machinery.** Proposed: the heap, the ordered map and the driver in the core
  (`Noema/Core/` or `NoemaShell/`), since they contain no language. Alternative: a shared dynamic-language library
  under `plugins/`, which keeps the core smaller but makes the core's proofs depend on a plugin, against
  `docs/plugins.md`.

Nothing in this note has been built or run. The kernel and plugin statements above are the proposal, and each named
definition is to be written and checked by the follow-up tasks the owner chooses.
