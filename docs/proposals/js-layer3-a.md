# Proposal A: a faithful ECMAScript abstract machine at layer 3

Task-ID: WG-6549 (proposal A of three). Stance: the spec's own algorithms are the source of the JavaScript
semantics. They are written once, in the plugin, as Noema definitions over a small set of kernel additions,
and translated step by step from the text of ECMA-262 and the Node 24.15.0 behaviour it is checked against.
Read-only study: nothing was built, run or tested for this note. Sources: Noema `master` at `438b08c`; the
kernel under `Noema/Core/`; the Rust translation under `plugins/rust/translate/`; the TypeScript export under
`plugins/typescript/`; the Quarry contract `corpus/CONTRACT.md` and the web sources `corpus/web/`.

**The short answer.** Model JavaScript as the specification models it: a realm with intrinsics, an execution
context stack, environment records, object internal methods over property descriptors, completion records and a
job queue. Each of those is a plugin-side Noema definition, and each spec algorithm becomes a Noema definition by
a fixed translation rule. The kernel gains two general capabilities that any language needs: a mutable cell store
(JavaScript objects have identity and mutate) and delimited control (generators and async functions suspend a
frame stack up to their own boundary). Everything else (numbers, strings, symbols, BigInts, host effects) is built
from what the kernel already has. The highest-fidelity route is also the most expensive one: the translation is
mechanical, but the kernel changes are one-way and the agreement work is large. §10 says where the cost sits.

---

## 0. The questions this note answers

| WG-6549 question | Section |
|---|---|
| JS values (undefined, null, number, bigint, string, symbol, object) | §3.1 |
| property lookup and prototypes | §3.3 |
| closures and `this` | §3.4, §4 |
| exceptions | §3.2 (completion records) |
| generators, async and the job queue | §2.2, §3.6, §6.6 |
| host APIs as layer-3 effects | §7 |
| ECMAScript built-ins as library models with agreement evidence | §3.7, §1.3 |
| TypeScript types: erased or checked | §8 |
| oracle and test262 subset | §1 |
| refusal list | §9 |
| eval, with, `Function.prototype.toString`, getters and proxies, event loop | §6 |

## 1. Fidelity target, oracle and agreement

### 1.1 What "the same behaviour" means

The target is **Node 24.15.0's observable behaviour**. Where ECMA-262 fixes a behaviour, the model follows the
spec text and Node must agree. Where the spec leaves a choice to the implementation (the text of native function
`toString`, error message wording, the stack trace format, `Date.parse` of non-ISO strings, the output of
transcendental `Math` functions in the last bit, `Intl`), the model records Node's choice as a **stated assumption**
(VISION, "Rules that follow": stated assumptions, never "close enough"). Each such choice is a named entry in the
model's assumption list and is checked against the pinned binary.

### 1.2 The pinned oracle

- **Node 24.15.0**, the binary whose sha256 is pinned in `plugins/typescript/pins.json` (`node.files."node.exe"`).
  It is the same version `corpus/CONTRACT.md` names for the Quarry toolchain, so the oracle that runs the emitted
  JavaScript is the oracle that checks the model.
- **TypeScript 5.0.2**, whose `lib/typescript.js` and `lib/tsc.js` are pinned in the same file, for the emit step
  of the TypeScript sources (§8).
- The oracle runs in the sandbox with the harness's usual limits (Job Object memory and wall caps, the
  `EXIT` line of `docs/plugins.md`). An agent never runs it; agreement runs are coordinator checks, as the test
  budget in `docs/agents/BRIEF.md` requires.

### 1.3 Agreement method

1. **Per-function agreement.** Each translated function `F` has a fixture: a list of argument tuples, a canonical
   encoding of the observable result, and the Node result of running the same function under the same inputs.
   The canonical encoding records the result's type, its value (numbers as their 64-bit patterns, so `-0` and
   `NaN` are distinguished where the spec distinguishes them), the own property keys in the spec's order, and for
   a thrown completion the error's constructor name and message.
2. **Input sources, all fixed:** the test262 subset below, the Quarry functions of §5 with their `CONTRACT.md`
   fee table as ground truth, and sampled arguments from a fixed seed (edge classes first: `0`, `-0`, `NaN`,
   `±Infinity`, `2^53`, the empty string, lone surrogates, the empty array, a proxy).
3. **Fuel.** A run that exhausts fuel is not a result. It is reported as "not decided" and counted against the
   claim, never as agreement. Non-termination is therefore a stated gap, not a hidden one.
4. **Gate.** The agreement run is one coordinator run per round over the whole fixture set. The core test budget
   (`scripts/test.sh`, one run under 60 s) keeps only the cheap rules (for example, that the canonical encoding
   round-trips).

### 1.4 test262 subset

The subset is named by directory in the test262 tree. The pinned test262 revision is an owner decision (§11); this
note does not choose a commit. The subset is:

- `test/language/expressions/call/`, `test/language/expressions/property-accessors/`: evaluation order of calls and
  member access, `this` binding;
- `test/language/statements/with/`: object environment records (sloppy mode only, §6.2);
- `test/language/eval-code/direct/`: run only to confirm the refusal of §6.1 (the test must end as "refused", not
  as a pass);
- `test/language/statements/generators/`, `test/language/statements/async-function/`,
  `test/built-ins/Promise/`: suspension, the job queue and promise reactions (§6.6);
- `test/built-ins/Proxy/`, `test/built-ins/Reflect/`, `test/built-ins/Object/defineProperty/`,
  `test/built-ins/Object/getOwnPropertyDescriptor/`: internal methods and invariants (§6.4);
- `test/built-ins/Function/prototype/toString/`: the assumption of §6.3;
- `test/built-ins/Math/round/`, `test/built-ins/Math/ceil/`, `test/built-ins/Number/prototype/toString/`,
  `test/built-ins/String/prototype/padStart/`: the Quarry functions' library calls (§5).

test262's `features` metadata names what a test needs. A test whose feature is on the refusal list (§9) is
excluded and counted as refused, never dropped silently.

## 2. Kernel additions

Each addition is an owner proposal with its justification. Neither is made until the owner chooses it
(`docs/agents/BRIEF.md`: large one-way changes to the kernel are proposed first).

### 2.1 Mutable cells with identity

**What is missing.** The kernel's `Value` (`Noema/Core/Machine.lean`, `inductive Value`) has `lit`, `clo`, `con` and
`arr`, and no reference. A JavaScript object is a mutable record with identity: `o.x = 1` changes `o` for every holder
of `o`, and `o === p` compares identity, not content. The spec's algorithms are written in these terms
(`OrdinarySet`, `Set(O, P, V, Throw)`, `CreateDataProperty`). Without identity and mutation, every spec algorithm
would have to return its updated heap as an extra result, which is the translation Noema already carries by hand
for Rust cells (`plugins/rust/translate/RustTranslate/Heap.lean`, "the heap, threaded as the last parameter and the
last result component of every body that uses one").

**Why the owner, not the plugin, should decide.** The threading works, but it rewrites the shape of every function
and makes the translation no longer the spec's shape. Rust's cell heap and the JavaScript object heap are the same
mechanism at two languages, so the mechanism belongs in the kernel (VISION: "Core primitives cover what languages
have"; `docs/plugins.md`: the core holds only general capabilities).

**Proposal.**
- A type `Ty.ref (elem : Ty)`, and values `Value.ref (addr : Nat)`.
- Primitives `refNew`, `refGet`, `refSet` (typed by their element type), with a store component in the machine's
  configuration, `Config.eval e env k` extended by a store `Array Value`, one array per element type as the Rust
  heap does (so no existential types are needed: the JavaScript heap has one element type, the plugin's `JsValue`
  sum, §3.1, and the existing `kernel-proposal-existential-cells.md` problem does not arise).
- Identity is `addr` equality. Reading an unallocated address is a stuck configuration, which the kernel's
  `Safety.lean` already rules out for well-typed programs once `ValTy` covers `ref`.

**Costs.** `Ty` gains a constructor (`Ty.beq`, `Ty.subst`, `Ty.fmt`, the `Ty.closed` family and
`Noema/Core/TySubst.lean` each need a case); `Config` gains a component, so `step`, `run`, `runTR`, `Outcome`
change shape; `ValTy`, `FrameTy`, `StackTy` and `ConfigTy` (`Noema/Core/Safety.lean`) and the theorems `step_safe`
and `run_safe` need the store invariant. `Semantics/Machine.lean` and the audited manifest change accordingly.

### 2.2 Delimited control

**What is missing.** A generator suspends exactly its own body. The machine's existing suspension, `Step.request op
arg k` (`Noema/Core/Machine.lean`), hands the *whole* frame stack `k` to the shell, so it can suspend the top-level
program, which is enough for the event loop of §6.6, but not for a generator called from inside another function:
the suspension must stop at the generator's frame and leave the caller's frames in place. The same is true of
`await` inside an async function called from a synchronous one.

**Proposal.** Delimited control over the existing first-order frame list (`Frame` is plain data, `deriving Repr`):
a frame `prompt (tag : Nat)`; an expression `reset tag body` that installs one; `shift tag body`, which captures the
frames above the nearest matching prompt as a value `Value.cont frames` and removes them; and applying a
`Value.cont` appends its frames back. This is the smallest control that lets a generator's body run to its next
`yield` and return the rest of itself as data. The spec's `GeneratorResume`, `GeneratorYield` and the `Await`
abstract operation are then translated one to one.

**Why general.** Rust's `async`, C#'s iterators and async methods, Python's generators and any effect-handler design
need the same capture. The kernel's machine already treats frames as data (SPEC §4: "machine configurations are
plain data"), so the capture is a list operation, not a new evaluator.

**Costs.** `Frame` gains a constructor; `Value` gains `cont`; `step` gains the capture and resume cases; `FrameTy`,
`StackTy` and `step_safe` gain the typing of prompts and captured continuations. Continuations are one-shot
(a captured continuation is used once); multi-shot control is not proposed, and the spec does not need it.

### 2.3 Considered and not proposed

| Need | Why no kernel change | Where it goes |
|---|---|---|
| JavaScript strings are UTF-16 code units, and may hold lone surrogates | `Lit.str` is a Lean `String`, which cannot hold a lone surrogate. `Ty.array` over `Lit.u16` exists (`Noema/Core/Arr.lean`, `ArrOp`), and the TypeScript export already uses `abbrev JsStr := Array UInt16` (`plugins/typescript/TypeScriptPlugin/Export.lean`). | plugin: `JsString := array[u16]`; cost is O(n) concatenation and comparison (§10) |
| Number | `f64` with `fBin`, `fCmp`, `fToInt`, `fOfInt` (`Noema/Core/Num.lean`, `Prim`). `NaN` is canonicalised in the plugin, since the spec has one `NaN`. | plugin: `Number` is `Lit.f64` |
| BigInt | the kernel's `int` is unbounded | plugin: `BigInt` is `Lit.int`; the spec's division and shift rules are written over it |
| Symbols, objects, property maps | plugin algebraic types over §2.1 | plugin |
| `ToInt32` and bitwise operators | `iBin`, `iConv` on `i32` exist; `fToInt` fails on NaN and infinity, so the spec's `ToInt32` first maps those to `0` | plugin, from the spec algorithm 7.1.6 |
| transcendental `Math` functions | the kernel has `fUn` with `neg abs sqrt` only; `Prim.callForeign` is refused by the reference machine (`Prim.eval_callForeign`) | plugin: a Noema port of the fdlibm code Node uses, agreement-tested bit for bit over the edge classes |
| `Date` and the clock, `Math.random` | these are non-deterministic and must be effects | host effects (§7) |
| the event loop | `perform` already suspends to the shell with `Step.request` | host effect plus plugin job queue (§6.6) |

## 3. Plugin-side models

Every model is a plugin definition over the kernel and the two additions. The names below are the proposed Noema
names, under the `js.` namespace of the plugin.

### 3.1 Values (ECMA-262 §6.1)

```
JsValue := undefined | null | bool(Bool) | number(f64) | string(array[u16])
         | symbol(ref SymbolRec) | bigint(int) | object(ref ObjRec)
```

- `undefined`, `null`, `bool` are constructors; `number` is `Lit.f64` (bit pattern, §2.3).
- `symbol` and `object` are references (§2.1); identity gives `===` on objects and symbols.
- Type conversions (`ToPrimitive`, `ToNumber`, `ToString`, `ToPropertyKey`, `ToBoolean`) are plugin definitions,
  each written from the spec algorithm of §7.1. `ToString` of a number is Number::toString (§7.1.12.1), a
  shortest-round-trip digit algorithm the plugin writes over `int`, checked against Node on the edge classes.

### 3.2 Completion records (ECMA-262 §6.2.4)

```
Completion := normal(JsValue) | throw(JsValue) | return(JsValue) | break(label) | continue(label)
```

A JavaScript exception is `throw(v)`, a value, never a kernel `fail`. The kernel's `fail` (`Expr.fail`,
`Step.failed`) is reserved for states the model itself cannot be in (a refused construct reached at run time, an
unbound address), so that a JavaScript `TypeError` can never be confused with a broken model. `ReturnIfAbrupt` and
`?`-propagation are one translation rule (§4, rule R2).

### 3.3 Property descriptors, objects and prototypes (ECMA-262 §6.2.6, §10.1)

```
PropDesc := data(value, writable, enumerable, configurable) | accessor(get, set, enumerable, configurable)
ObjRec   := { proto : JsValue, extensible : Bool, props : PropMap, class : ObjClass }
PropMap  := ordered map keyed by PropertyKey, in the spec's ownKeys order
```

- The object's internal methods (`[[GetPrototypeOf]]`, `[[Get]]`, `[[Set]]`, `[[DefineOwnProperty]]`,
  `[[HasProperty]]`, `[[Delete]]`, `[[OwnPropertyKeys]]`, and the rest) are plugin definitions over `ObjRec`, one per
  object class. The ordinary versions (§10.1) are written first; the exotic ones (Array §10.4.2, String §10.4.3,
  arguments §10.4.4, Proxy §10.5) override them as the spec does.
- **Property lookup** is `OrdinaryGet` over the prototype chain (§10.1.8): a `case` on the own descriptor, a
  recursive call on `proto`. The chain is finite because the spec forbids cycles (`SetPrototypeOf` returns false on
  a cycle), and that invariant is a checked precondition of the model's `[[SetPrototypeOf]]`.
- **Property order** is part of the observable behaviour (`for-in`, `Object.keys`, `JSON.stringify`). `ownKeys`
  orders integer keys ascending and then strings in creation order, as §10.1.11 says. Nothing about it is
  unspecified, so nothing is refused.

### 3.4 Environment records, `this` and closures (ECMA-262 §9.1, §9.2)

```
EnvRec := declarative(bindings, outer)            -- function and block scopes, let/const with TDZ
        | object(bindingObject, withEnv, outer)    -- global object, and the `with` statement (§6.2)
        | function(thisValue, thisStatus, home, newTarget, declarative)
        | module(...)                              -- ES modules, always strict
```

- A **closure** is a `clo` value (`Noema/Core/Machine.lean`, `Value.clo`) whose environment is the captured
  `EnvRec` reference. `this` is read from the function environment (`GetThisEnvironment`), so arrow functions
  inherit it, as the spec says.
- Identifier resolution (§9.1.2.1, `GetIdentifierReference`) walks the chain and returns a Reference Record
  (§6.2.5) with base, name and strictness. The reference is the only place the model's `Get` and `Set` differ
  for `with` and the global object.

### 3.5 Realm, execution contexts and the agent (ECMA-262 §9.3, §9.4)

A realm is one record of intrinsics (`%Object.prototype%`, `%Array.prototype%`, and so on) and a global environment.
The execution context stack is a list of contexts, each holding its running function, realm, lexical environment
and variable environment. Node runs one realm per module graph in the Quarry case; the model supports several, and
no cross-realm behaviour is refused.

### 3.6 Generators, async functions and promises (ECMA-262 §27.2, §27.5, §27.7)

- A generator object holds its state (`suspendedStart`, `suspendedYield`, `executing`, `completed`) and, while
  suspended, the continuation captured by §2.2. `GeneratorResume` and `GeneratorYield` are translated one to one.
- An async function is a generator-like coroutine that suspends at `await`; `Await` registers promise reactions
  (§27.7.5.3). A promise is a record with state and reaction lists (§27.2.6), and its reaction jobs go to the job
  queue (§3.8).

### 3.7 Built-ins as library models

Each built-in is a plugin definition with the spec's text as its source. Written once per language and shared by
every codebase in it (VISION, "How an ingestor is built", step 5), with the test262 subset of §1.4 as its agreement
evidence. The Rust translation's `StdStandIn` (`plugins/rust/translate/RustTranslate/StdStandIn.lean`) is the
precedent for the shape; the difference is that this model is the library, not a stand-in for an agreement run.

Built-ins in use by Quarry (§5, §9) come first: `Math` (`ceil`, `round`, `floor`, `max`), `Number`, `String`
(`padStart`, template conversion), `Array` (`length`, `push`, `slice`, the `Array.prototype` monkey patch of
`legacy.js`), `Object` (`keys`, `freeze`), `JSON`, `Promise` (`all`), `Error` types, `Symbol`, `Proxy` and `Reflect`,
`Date` (UTC functions only, §9), `Blob` and `URL` as host objects (§7). `RegExp` needs the spec's backtracking
matcher (§22.2) written as a Noema definition; it is in the model but is the largest single built-in.

### 3.8 The job queue (ECMA-262 §9.5)

The job queue is a value held by the host (a `ref` to a queue record, §2.1). `HostEnqueuePromiseJob` appends to it.
The shell's event loop (§6.6) drains it: run one job to completion, then take the next. Job execution is a
translation of `RunJobs` and `NewPromiseReactionJob`, with the spec's rule that a job's throw completion is reported
to the host hook and does not stop the queue.

## 4. Translation rules (stated once, applied mechanically)

These are the rules the translation of every spec algorithm uses. Each is stated once and tested once (VISION,
"How an ingestor is built", step 4). A construct no rule covers is a named refusal, never an approximation.

- **R1 Steps are bindings.** Each numbered step of an algorithm becomes a `let` in order; a step that says "return
  X" is the result expression; "if A, then B" is `ite`; "for each element of L" is a fold over the list in the
  spec's order.
- **R2 Abrupt completions propagate.** "ReturnIfAbrupt(x)" and "Let x be ? op" become a `case` on the `Completion`
  of §3.2 with `normal` continuing and every other constructor returning itself.
- **R3 Throws are values.** "Throw a TypeError exception" becomes `throw(js.makeError(TypeError, message))`, with the
  message text Node 24.15.0 uses (§1.1).
- **R4 Assertions are checked preconditions.** "Assert: X" becomes a precondition the model checks at run time, and
  a failure is a kernel `fail`, not a JavaScript exception, because it means the model is wrong.
- **R5 Evaluation of a production.** Each production's Evaluation (§13 to §15) becomes one definition per production
  kind, taking the environment, the running context and the statement or expression's child results. Statement
  completion values (`UpdateEmpty`, §14) are carried in `Completion`.
- **R6 References.** `GetValue`, `PutValue` and `InitializeReferencedBinding` operate on the §6.2.5 Reference Record,
  so the `with` and global cases of §3.4 come from the same rule.

The source of the translation is the text of the spec sections named in each model, and the emitted JavaScript
the translator reads is the output of the pinned tsc (§8), with its position map back to the TypeScript source.

## 5. Worked examples from Quarry

Quarry's web sources are in `corpus/web/`. The examples show the translation in a readable notation (`js.*` names
of §3, `prim` for kernel primitives); they are not compiled Lean.

### 5.1 `legacyQuote` (`corpus/web/src/fees/legacy-quote.js`)

```js
export function legacyQuote(toolClass, minutes, tier, weekend) {
  const base = BASE[toolClass];
  const discount = DISCOUNT[tier];
  return Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100));
}
```

Translation, step by step (R1, R5, R6):

```
legacyQuote(toolClass, minutes, tier, weekend) :=
  let base     := js.Get(BASE, js.ToPropertyKey(toolClass))           -- §7.3.2 GetV; BASE is an ordinary object
  let discount := js.Get(DISCOUNT, js.ToPropertyKey(tier))
  let m        := js.ToNumber(minutes)                                -- §7.1.4
  let q        := js.NumDiv(m, js.Number(15))                         -- prim (fBin div f64)
  let u        := js.Math.ceil(q)                                     -- §21.3.2.10, over fToInt on the integral part
  let a        := js.NumMul(u, js.ToNumber(base))                     -- base may be undefined: ToNumber gives NaN
  let w        := if weekend then js.Number(1.2) else js.Number(1)   -- 1.2 is the f64 bit pattern 0x3FF3333333333333
  let b        := js.NumMul(a, w)
  let d        := js.NumSub(js.Number(1), js.NumDiv(js.ToNumber(discount), js.Number(100)))
  js.Math.round(js.NumMul(b, d))                                      -- §21.3.2.28
```

Checks against the contract. `BASE[7]` is `undefined`, so the translation gives `NaN` and the function returns
`NaN`, which the model reproduces (the contract's `-2` is the Rust rule, not this function). For the row
`class 0, 15 minutes, tier 2, flags 0` of `corpus/CONTRACT.md`: `u = 1`, `a = 25`, `w = 1`, `d = 1 - 25/100 = 0.75`,
`b * d = 18.75`, and `Math.round(18.75) = 19`. The contract says the legacy copy gives 19 and the rule gives 18, so
this example is one of the fixtures of §1.3, with Node as the reference.

Where the model is most at risk is the last multiplication: IEEE binary64 rounding must be the kernel's
`fBin mul f64` exactly, and `Math.round` must be the spec's "closest integral value, ties toward +∞" rather than a
`floor(x + 0.5)` shortcut, because the two differ for `0.49999999999999994`.

### 5.2 `toolClassName` (`corpus/web/src/fees/flags.ts`)

```ts
export enum ToolClassId { Hand = 0, Laser = 1, Mill = 2, Plasma = 3 }
export function toolClassName(id: number): string {
  return ToolClassId[id] ?? `class ${id}`;
}
```

tsc 5.0.2 emits (ES2022 target, `enum` is not erased):

```js
var ToolClassId;
(function (ToolClassId) {
  ToolClassId[ToolClassId["Hand"] = 0] = "Hand";
  ...
})(ToolClassId || (ToolClassId = {}));
export function toolClassName(id) { return ToolClassId[id] ?? `class ${id}`; }
```

The enum is an ordinary object with both `"Hand"` to `0` and `"0"` to `"Hand"` entries; the translation uses
`js.Get` on it with `js.ToPropertyKey(id)`, so `toolClassName(1)` looks up the key `"1"` and gets `"Laser"`,
`toolClassName(9)` gets `undefined` and falls through to the `??` branch, giving `"class 9"`, and
`toolClassName(1.5)` gives `"class 1.5"` because `ToString(1.5)` is the key. The `??` is `case` on
`undefined` or `null`, and the template literal is `js.ToString` on the number (§7.1.12.1), which is where the
Number::toString model of §3.1 is exercised.

The TypeScript signature says `id: number`, so the checker refuses a call with a string. That refusal is a claim of
TypeScript about its own program, and it is what keeps the reverse lookup of a string key out of the checked
program (§8).

### 5.3 `legacyFormula` (`corpus/web/legacy/legacy.js`): refusal, host effects and the event loop

```js
function legacyFormula(minutes, base, weekend, discount) {
  var fromSettings = null;
  fetch("/api/settings").then(function (r) { return r.json(); })
    .then(function (settings) { fromSettings = settings["fees.formula"]; });
  if (fromSettings == null) {
    return eval(DEFAULT_FORMULA);
  }
  return new Function("minutes", "base", "weekend", "discount", "return " + fromSettings)(...);
}
```

Three hard cases in twelve lines:

- **Direct `eval` of a variable** (`eval(DEFAULT_FORMULA)`). `DEFAULT_FORMULA` is a global `var` that another classic
  script may reassign through `window`, so its value is not known at ingest, and direct `eval` can add bindings to
  the enclosing function's scope. Named refusal, §6.1.
- **`new Function` of a settings string.** The text is runtime data. Named refusal, §6.1.
- **The `fetch` race.** `fromSettings` is set in a promise callback, which runs in a later job after `legacyFormula`
  has returned. The check `fromSettings == null` therefore always sees `null`, so the `eval` branch is always taken.
  The model reproduces that exactly, because the callback is a job on the queue (§3.8) and the synchronous code
  runs first. The `fetch` itself is a host effect (§7) whose response is a recorded input, not something the model
  computes.

Quarry's behaviour is therefore determined by the event-loop model, not by the settings file, and the note says so
rather than hiding it: the eval refusal makes the whole function unreachable in layer 3 until the owner decides §11,
decision 3.

## 6. eval, with, `Function.prototype.toString`, getters and proxies, the event loop

### 6.1 `eval` and `new Function`

**Decision (recommended): refused by name, with the location, at layer 3.** Direct `eval`, indirect `eval` and the
`Function` constructor are `js.refused.eval` and `js.refused.function-ctor`. The reason is that their text is
program text that is not in the store at ingest, and the store holds every program (VISION, "Two levels of fidelity"):
a model that runs `eval` would be interpreting code it cannot hold as objects.

**The alternatives, for the owner (§11).** (a) A trusted-base effect `host.js.eval`, executed by the pinned Node with
the string as input, which the VISION "Whole codebases" rule allows as an object with an evidence class (`oracle
run`), at the price that the eval'd code's meaning is outside Noema. (b) A Noema interpreter for the spec's AST, so
the string is parsed by a model of the grammar (§22 of ECMA-262 and its Evaluation rules) and run by §3 and §4.
Option (b) is the highest fidelity and the largest cost (a parser written as Noema definitions, checked against
Node's parser on the test262 subset).

### 6.2 `with`

**Decision: modelled, not refused.** The `with` statement is sloppy-mode only (it is a syntax error in strict code,
and tsc refuses it in a strict file). Its meaning is an object environment record `object(bindingObject,
withEnv = true, outer)` (§9.1.1.2): `HasBinding` consults `HasProperty(bindingObject, name)` and then the object's
`@@unscopables`, and `GetBindingValue` calls `Get`. These are Proxy-observable: a proxy as the `with` object runs
its `has` and `get` traps in the spec's order, which is why `with` is modelled and not approximated.

The cost is that every identifier inside a `with` body is resolved at run time, and the static resolution the rest of
the codebase uses is not available there. Quarry's one use is `legacy.js` line 26: `with (QUARRY_BOOT) { out = page; }`,
which is `legacyPageName`; it is reached from `legacyArity`, so it is in scope.

### 6.3 `Function.prototype.toString`

- **For functions written in the program**: the result is the exact source text, a substring of the file's bytes. The
  model keeps the layer-1 span of each function (the layer-1 node named in "Three layers of representation" in `docs/VISION.md`) and returns the
  slice in UTF-16 code units, so the result is the same bytes the original file has, byte for byte. This is the
  VISION rule that source positions and source text are behaviour.
- **For native functions**: ECMA-262 allows any `NativeFunction` syntax. Node 24.15.0 prints `function name() { [native
  code] }`. This is recorded as an assumption (§1.1), with one fixture per built-in in the model.
- **For bound functions**: the spec's `function () { [native code] }` form, as Node prints it.

### 6.4 Getters, setters and proxies

**Decision: modelled in full.** An accessor descriptor (§3.3) calls its `get` or `set` function through
`Call`, so a getter is ordinary JavaScript code run inside a property access, with the spec's order of evaluation.
A `Proxy` (§10.5) overrides every internal method with a call to the handler's trap and checks the trap's invariants
(for example, a non-configurable property may not be reported as absent). Quarry's `store.ts` uses a proxy with a
`set` trap that calls `Reflect.set` and then the subscribers, which is why the model must run the trap, the
subscriber list and the `Object.is` comparison in the spec's order.

A getter or proxy trap can loop forever, or call back into the model. Both are ordinary JavaScript behaviour and are
modelled. The only limit is the fuel of §1.3.

### 6.5 Strict and sloppy code, and the global object

The model keeps both. Classic scripts (`legacy.js`, loaded with `<script>` and not `type="module"`) are sloppy and
share the global object: their `var` and function declarations become properties of the global object (§16.1.7),
and `arguments.callee` (`legacy.js` line 33) is the sloppy-mode `arguments` object of §10.4.4. Modules (`src/*.ts`
compiled to ES2022 modules) are strict, and their module environment is separate.

### 6.6 The event loop

**Decision: the ECMAScript job queue is modelled (§3.8). The host's queues are host models, one per host, and a host
queue without a model is a named refusal.**

- Promise jobs, `queueMicrotask` (in Node and browsers) and the reaction jobs of `await` are ES jobs and are modelled
  exactly.
- Node's `process.nextTick` queue, `setImmediate`, the timer phases and the I/O phase of libuv, and the browser's
  task queues and rendering steps are **host queues**. Their order is part of the observable behaviour when two
  callbacks are ready together. Each needs a host model written from the host's own source, with agreement against
  Node on fixtures. Until a model exists, the queue is `js.refused.host-queue`.
- Timers with the real clock are host effects (§7): the model receives a fire order from the recorded trace, not
  from a clock it computes.

## 7. Host APIs as layer-3 effects

The kernel's existing mechanism is an effect: `perform op arg` with an `EffDecl` signature (`Noema/Core/Syntax.lean`,
`structure EffDecl`), and the authority model of SPEC §6 grants or denies each operation by default-deny
(`requested ∩ permitted ∩ granted`). A host API is therefore `perform host.<area>.<member>` with its declared
signature, and a program that calls `fetch`, `document.getElementById`, `Date.now` or `Math.random` requests the
effect, and the shell answers it.

- `Date.now` and `new Date()` (`utcDay(date = new Date())` in `corpus/web/src/availability.ts`): `host.clock.now`.
- `Math.random`: `host.random.next`, seeded in the trace.
- `fetch` and `Response` (`corpus/web/src/api.ts`, `legacy.js`): `host.net.fetch`, its response a recorded input.
- DOM (`document`, `addEventListener`, `innerHTML`, `Blob`, `URL.createObjectURL`): `host.dom.*` and `host.blob.*`
  with signatures generated from the WebIDL of the target browser. **There is no DOM oracle**: Node does not have
  the DOM, so DOM agreement cannot be checked against Node. The evidence class of a DOM effect is therefore
  `trusted-host` (VISION: "code whose meaning Noema cannot prove becomes objects with a stated evidence class in the
  trusted base"), and the note states that the DOM is trusted, not proven.
- `Worker` and `postMessage` (`corpus/web/src/pages/index-page.ts`, `src/worker.ts`): `host.worker.*`, messages
  as data. `SharedArrayBuffer` and `Atomics` are refused (§9), because shared mutable memory between threads is
  the construct the language law of `docs/agents/BRIEF.md` forbids.
- `WebAssembly` (`src/fees/wasm-quote.ts`): `host.wasm.*` with the module's bytes as an object. The wasm module
  itself is a Rust build of `crates/fees` (Quarry contract); its meaning belongs to a wasm dialect that does not exist
  yet, so the JavaScript side of the call is modelled and the module's behaviour is `js.refused.wasm-instance` until
  it does.
- Dynamic module loading (`src/widgets/load.ts` `import(\`./${name}.js\`)`, `src/plugins/inline.ts` `import(blobUrl)`):
  a computed specifier is refused unless the set of candidate modules is closed in the codebase (then a `case` over
  the set, with the missing-module throw as the browser loader's behaviour is the host's), and a Blob URL is
  `js.refused.dynamic-import-blob`.

## 8. TypeScript types: erased

**Recommendation: TypeScript types are erased at layer 3; the checker's types are claims at layer 2.**

- The program that runs is the emitted JavaScript (tsc 5.0.2, target ES2022, `corpus/web/tsconfig.json`), and the
  types do not survive emit. Erasing them therefore keeps the model equal to the program the oracle runs.
- The checker's types are recorded as `TYPE` claims in the TSX1 export (`plugins/typescript/TypeScriptPlugin/Export.lean`,
  which says so: "TypeScript's types are unsound and erased"). They are used for queries (callers' argument types,
  the shape of a value), never as a proof of the layer-3 definition.
- **Checked contracts are not the default.** A checked contract is a runtime test of a type at a boundary. Adding
  one changes the behaviour of the ingested code (it adds throw sites), and VISION's first rule is that ingested
  code is not changed to suit the ingestor. A contract can be added by the owner as an explicit, named change to the
  program, with its own agreement evidence, never as a side effect of ingest.
- TypeScript constructs with runtime meaning (`enum`, `namespace`, parameter properties, decorators) are not erased:
  tsc emits JavaScript for them, and the model reads that output (§4). The census of `plugins/typescript/TypeScriptPlugin/Census.lean`
  already classes `enum` and `namespace` as runtime, and the TSX1 export gives the map back to the TypeScript positions.
- `const enum` is erased by tsc and its uses are inlined by the checker. Its inlining is a claim of the checker,
  so the model takes the emitted code, which has the inlined values, and the claim is checked by the agreement run.

## 9. Refusal list

Each refusal is a named construct with its location, its Quarry occurrence (where one exists) and what would close
it. The names follow the census's `ts.refused.<Kind>` form, with the `js.refused.<name>` namespace.

| refusal | construct | Quarry occurrence | closes by |
|---|---|---|---|
| `js.refused.eval` | direct and indirect `eval` of a runtime string | `legacy.js:53` | §6.1 decision |
| `js.refused.function-ctor` | `new Function` of a runtime string | `legacy.js:55` | §6.1 decision |
| `js.refused.shared-memory` | `SharedArrayBuffer`, `Atomics` | none | out of scope by the language law (BRIEF) |
| `js.refused.host-queue` | a host queue with no model (nextTick, setImmediate, timer phases, task queues) | none in browser code; Node tests only | a host model with agreement |
| `js.refused.local-time` | local-time `Date` functions and `Intl`, whose data depends on the host's time zone | none (Quarry uses UTC) | pinned time zone data, as a model input |
| `js.refused.date-parse-legacy` | `Date.parse` of a non-ISO string (implementation-defined) | `legacy.js:60` (`Date.parse` of the form fields) | a model of Node's legacy parser, or an input contract on the form's format |
| `js.refused.stack-trace` | `Error.prototype.stack` text | none | a V8 stack format model with the layer-1 position map (VISION: positions are behaviour) |
| `js.refused.wasm-instance` | behaviour of a WebAssembly instance | `src/fees/wasm-quote.ts` | a wasm dialect at layer 2 |
| `js.refused.dynamic-import-blob` | `import()` of a Blob URL | `src/plugins/inline.ts:6` | none planned; a host effect with a recorded module body would be a new decision |
| `js.refused.dynamic-import-computed` | `import()` with a computed specifier outside a closed set | `src/widgets/load.ts:28` | closed-set translation (§7) |
| `js.refused.dom-agreement` | a DOM effect that the agreement run cannot check | `index.html`, `admin.html` | not closable by Node; recorded as `trusted-host` |

Two kinds of construct are **not** refused, and the note says so explicitly because the refusal list is where
approximation would creep in: sloppy-mode `with` (§6.2) and `arguments.callee` (§6.5) are modelled, and `Proxy`
traps and getters (§6.4) are modelled in full.

## 10. Cost of this approach

Costs are stated as what each change touches, with measured quantities where I measured them.

- **Kernel.** §2.1 touches `Ty`, `Value`, `Config`, `step`, `run`, `runTR`, `Outcome`, `ValTy`, `FrameTy`, `StackTy`,
  `ConfigTy` and `step_safe` in `Noema/Core/`. §2.2 touches `Frame`, `Value`, `step` and the typing of frames. Both
  are one-way changes to the core and need the owner's decision before any work. The Lean proofs that depend on
  them are the largest part of the cost: the store invariant and the prompt invariant each extend `step_safe`.
- **The spec's algorithm count.** The translation is per algorithm, and each algorithm has its own agreement fixtures.
  The spec's object internal methods, the Evaluation rules of §13 to §15 and the built-ins listed in §3.7 are the
  bulk of it. I did not count them against the spec text for this note, so no count is given.
- **Quarry's JavaScript surface (measured).** `corpus/web/src` and `corpus/web/legacy` hold 1,331 lines of JavaScript
  and TypeScript in 32 files (`src` 1,230 lines in 31 files, `legacy` 101 lines). By `grep` over those files they
  contain 19 `async` and 34 `await`, 16 `class`, 3 `Proxy`, 2 `Reflect.`, 1 `Symbol`, 12 `Worker`, 4 `WebAssembly`,
  6 `Date`, 1 `eval` and 1 `with`. The vendored libraries are 761 files and 190,202 lines of JavaScript under
  `corpus/web/vendor`; `index.html` loads `three` through an import map and `src/widgets/laser-panel.ts` uses it.
  The model has to cover the vendored code's features as well, so the vendored library is in the agreement
  surface and not optional.
- **If §2.1 is refused.** The fallback is state threading as Rust's heap does (`RustTranslate/Heap.lean`): every
  JavaScript function gains a heap parameter and a heap result, and the spec's algorithms lose their shape. The
  cost moves from the kernel to every translated definition. This proposal does not recommend it.
- **Reference-machine speed.** The model runs on the CEK machine of `Noema/Core/Machine.lean`, with fuel. Agreement
  runs over the test262 subset and the vendored library are long, so they are coordinator runs (§1.3). Nothing
  here runs in a product: the emitted JavaScript is the original bytes (layer 1 is lossless, and the printer of §4
  is only used where a canonical form is proven, VISION "Canonical form only where proven"), so no end user pays the
  model's speed.
- **Maintenance.** Each Node version bump is a new oracle: the agreement run is repeated, and every assumption of §1.1
  is re-checked. The pin is in `plugins/typescript/pins.json` and is changed only by the owner.
- **Risk.** The largest risk is not the kernel. It is that the spec's algorithms are written in prose with many
  cases; a missed case in the translation shows up only in agreement, and the agreement gate covers the cases that
  the fixtures reach. The fixtures are therefore the real specification of the model's coverage, and their
  completeness is a claim that needs its own check.

## 11. Decisions for the owner

1. **Mutable cells (§2.1).** Add `Ty.ref`, the store in `Config`, and the three primitives? One-way, touches every
   core proof listed in §10. The recommendation is yes, because the spec's algorithms and Rust's heap both want it.
2. **Delimited control (§2.2).** Add prompt, `shift`, `reset` and `Value.cont`? One-way. Without it, generators and
   async functions need a CPS rewrite that is not the spec's shape. The recommendation is yes.
3. **`eval` and `new Function` (§6.1).** Refuse by name (recommended), a trusted-base oracle effect, or a Noema
   interpreter for the spec's grammar? Under the refusal, `legacyFormula` of §5.3 is unreachable in layer 3.
4. **The test262 revision.** The commit to pin, and whether the subset of §1.4 is exactly the one named.
5. **Anonymous functions and layer-2 keys.** The TypeScript dialect's key is `<file>:<symbol path>`, which is stable
   for named functions. Anonymous functions (arrows in `corpus/web/src/pages/index-page.ts`, callbacks in
   `legacy.js`) have no symbol path. A key by ordinal in the file breaks the rule that changing one construct changes
   only its own object. Proposed: a key from the enclosing symbol path and the callee's name at the call site, with
   a named refusal when neither is unique. The owner chooses the key rule.
6. **Host queues (§6.6).** Which host models are in scope for the first agreement round: Node's `nextTick` and
   timers, the browser's task queues, or neither (refuse both until a use needs them)?
7. **The DOM (§7).** Accept `trusted-host` evidence for DOM effects, which Node cannot check, or require a browser
   oracle for the DOM subset Quarry uses?
8. **Date parsing and local time (§9).** Model Node's legacy `Date.parse`, or make the form's date format an input
   contract (which changes the Quarry program's contract, so it is the owner's decision, not the ingestor's)?
9. **Fidelity against speed (§10).** The model is the highest-fidelity option. If the owner judges the spec-shaped
   translation too costly, the alternative is proposal B or C, which the owner compares on the synthesis note.

## 12. What this note does not claim

- It does not claim that the model is complete. The refusal list of §9 is the boundary, and the agreement fixtures
  are the evidence for the rest.
- It does not claim a count of spec algorithms, a test262 pass rate, or a runtime speed. None was measured.
- It does not claim that the DOM is proven. §7 says it is trusted.
- It does not change any file under `Noema/`, `plugins/` or `corpus/`.
