# TypeScript and JavaScript plugin: formats and the agreement oracle

## Oracle environment (WG-6576)

Node 24.15.0 runs the agreement (`plugins/typescript/agreement/driver.mjs`) under the sandbox launcher
(`noema-sandbox-demo.exe`). The environment the oracle sees is the launcher's, not an empty one:

* added by the launcher: `LOCALAPPDATA` (the staging directory), `SystemRoot`, `TEMP` and `TMP`
  (the probe on 2026-12-07 showed all four);
* added by the agreement: `TZ=UTC` (`--env TZ=UTC`), nothing else;
* not provided: `Intl` is part of Node's build and is present, but no construct the agreement exercises
  calls it. A construct that does must be refused or run with that fact recorded.

The oracle is therefore "pinned Node under the launcher's minimal environment, `TZ=UTC`", never "empty
environment". `NoemaShell/Sandbox.lean` documents the launcher's environment rule.

## Case files

`agreement/<function>.cases.tsv`: one case per line, tab-separated:
`id TAB construct-key TAB argument TAB ...`. Each argument is one `js.Value`:
the forms of "Value forms of the agreement" below.

`agreement/<function>.node.tsv`: the expectations, `id TAB output`, produced by
`node driver.mjs call MODULE CASES`. Outputs: `undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex>`,
`num:nan` (any NaN), `str:<hex units>`, `throw:<name>:<message>`, and on the reference side `fail:<name>`
(a kernel refusal in the translated code) and `stuck:...`, `fuel`, `effect:...` (none expected).

Recorded sets for `legacyQuote` (`make_cases.py`):

* `e`-cases, the edge classes of each argument (NaN, signed zeros, out-of-domain classes and tiers, undefined, null);
* `d`-cases, the in-domain inputs of `corpus/CONTRACT.md`'s fee formula: classes 0..3, minutes 1..1440 (32
  boundary values plus 170 draws from `random.Random(20261207)`), tiers 0..2, both weekend values.

The owner values (`make_values.py`, `legacy-quote.values.node.tsv`), decoded from Node's bits:

| call | Node | contract (integer rule) |
|---|---|---|
| `legacyQuote(1, 15, 2, true)` | 68 | 67 |
| `legacyQuote(0, 15, 2, true)` | 23 | 22 |
| `legacyQuote(0, 15, 2, false)` | 19 | 18 |

The synthesis's 68 is the value Node gives: `75 * 1.2 * 0.75 = 67.5` rounds to 68. The contract gives 67 because
its integer division truncates 90 * 75 / 100 to 67.

## Refusals

Every refusal is named `js.refused.<name>` and counted by the census (`noema-ts js-census`): `STOP` counts the first
refusal of each construct (a top-level or namespace function or a class), `REFUSED` lists them with their location.

The TypeScript census (`noema-ts census EXPORT PROJECT`, WG-6618) takes its verdicts from this layer, so there is one
source of truth: a runtime node inside a translated function or module constant is `translated`; a runtime node inside a
refused one carries that construct's refusal name and the location layer 3 gives; module structure is classed by the
module records (`alias` refusals such as `external-module` and `unresolved-import`, otherwise linked). A module-level
statement or `let` that no construct or constant contains is `module-statement` or `module-binding`.

Type-only syntax is erased wherever it occurs (WG-6618): parenthesized types, type arguments, `void` in a type, the
non-null `x!` and the definite-assignment `let y!: T`. A `void` expression and a logical not are runtime operators and
are not erased. The fixtures are `plugins/typescript/fixtures/erasure` (agreement cases in its `cases.tsv`).
A refusal is either permanent by decision (the owner-level ones) or the next coverage work.

Permanent (owner-level): `eval`, `function-ctor`, `with`, `locale`, `gc-observable`, `shared-memory`,
`import-open` (dynamic import of a computed specifier).

**Date** (WG-6651, `TypeScriptPlugin.JsDate`, ECMA-262 21.4.1, decisions D19 and D20). A Date is the value `js.Value.date`
holding its time value. The oracle runs Node with `TZ=UTC`, so local time is UTC. Exact: `new Date(value)` and
`new Date(y, m, ...)` (with the two-digit year mapping), `Date.parse` and `Date.UTC`, the getters, the setters on a
temporary (`new Date(t).setHours(h)`), `toISOString` (a thrown `RangeError` for an invalid date), `toString` and
`toUTCString`. Refused by name: `js.refused.date-parse-non-iso` (a text outside the ISO forms of 21.4.1.32, at run time;
D20), `js.refused.date-clock` (`new Date()` and `Date.now()`, a host-relative input not yet modelled),
`js.refused.date-mutation` (a setter on a Date that is not the expression itself), `js.refused.date-year-format`
(`toString` of a year outside 0 to 9999), `js.refused.date-receiver` (a Date method on a value that is not a Date).
Fixture: `fixtures/date`.
Module syntax (WG-6619, ECMA-262 16.2): imports, exports, re-exports, `export *`, namespace imports and default exports
are resolved by `TypeScriptPlugin.JsModules` (module records and linking), not refused. A name a module provides is
its export; an alias that names no export is `unresolved-import`. Refused by name, with the reason:

| name | reason |
|---|---|
| `dynamic-import` | `import(specifier)` with a literal specifier: loading a module is host-defined, not modelled |
| `import-open` | `import(specifier)` with a computed specifier: the module graph is not known to the program |
| `import-meta` | `import.meta`: the module's URL is the host's |
| `external-module` | a binding of a module outside the project (a package, a library file, an ambient module) |
| `unresolved-import` | an imported name the imported project module does not export (or an ambiguous star export) |
| `namespace-object` | a namespace import (`import * as N`) used as a value; `N.x` members are resolved |
| `export-equals`, `export-default-expression` | `export =` (CommonJS) and `export default` of an expression other than a name |
| `module-mutation` | a write to a module-level binding (needs the object/heap model, WG-6620) |
| `module-binding` | a module-level binding that is not a translated constant: a `let`, a call result, a class, or a constant read before its module has evaluated (a reference that would throw a ReferenceError at run time) |

Module constants are evaluated in `JsModules.evalOrder`: a module after the modules it requests, a module still being
evaluated skipped (a cycle). Top-level statements other than declarations are not translated: no translated binding can
read the state they change, since a module binding that is written is refused (`module-mutation`).

By construct, the translation refuses (with the named reason), as of WG-6576:

| name | reason |
|---|---|
| `class-declaration`, `decorator`, `host-subclass`, `this-keyword`, `constructor`, ... | class semantics, custom elements, decorators (no model) |
| `free-identifier` | an ambient global the models do not cover (`document`, `window`, `location`, `URL`, `console`, ...) |
| `module-binding` | a module binding that is not a translated constant table or enum (a call result, a class, a `let`) |
| `new-expression` | a constructor other than `Set`, `Date` and the error constructors (`URLSearchParams`, `Worker`, ...) |
| `property-write` | `o.k = v` on anything but a local record (DOM and host objects) |
| `callee-refused` | a call of a function that did not translate, or a global with no model |
| `function-value` | a function used as a value other than a callback of `map`/`filter` |
| `method-<name>`, `builtin-<name>`, `math-builtin`, `number-builtin` | a builtin method with no model (`replace`, `reduce`, `find`, `toFixed`, ...) |
| `regexp`, `method-replace` | regular expressions: the regexp engine is not modelled |
| `prototype-property` | a name on `Object.prototype` or a string or array builtin used as data |
| `rest-parameter`, `rest-pattern`, `spread-element`, `spread-assignment` | rest and spread beyond arrays and records of values |
| `computed-property-name`, `object-key` | object keys beyond names and canonical indexes |
| `increment`, `loose-equality` | operators beyond the models (`x++` in an expression, `==` beyond `== null`); the definite-assignment `!` is type-only and erased (WG-6618); `<` on strings is IsLessThan on UTF-16 code units (WG-6624) |
| `promise-interleave` | `Promise.all` and other interleavings of promise jobs (only the sequential `await` is modelled) |
| `generator`, `labelled-break`, `labelled-continue`, `var-declaration` | forms beyond the typed subset |
| `callback-effect`, `callback-async`, `callback-arity`, `closure-captures-mutable` | a callback that is not a pure closure over immutable captures |
| `mutation-in-expression`, `nested-mutation`, `table-mutated`, `module-mutation` | in-place mutation outside the alias discipline (a local mutated in place has a fresh initializer) |
| `try-shape` | a `try` statement whose parts are not a block, a catch clause with a plain binding and a block |
| `pad-length` (runtime), `object-identity` (runtime) | a library model outside its exact domain: the reference run fails with this name; the agreement counts it as a disagreement, so no recorded case uses such an input |

Runtime refusals (an `Expr.fail` in a library model) are listed with each model in `JsLibStd.lean`. Each model is
exact on its domain and a named refusal outside it:

| model | exact domain | outside it |
|---|---|---|
| `numToStr` (`String(x)`) | every number: NaN, the infinities, `-0` (gives `0`), and every finite value in the ECMAScript layout of the shortest round-trip digits (`Noema.Lib.Num`, WG-6629) | none (`TypeScriptPlugin.JsNumStr`) |
| `strToNum` (`Number(s)`) | every string: white space, sign, fractions, exponents, `Infinity`, `0x`/`0o`/`0b`, the empty string (0); text in no numeric form is NaN; the value is correctly rounded (`num.decToF64`, WG-6629) | none (`TypeScriptPlugin.JsNumStr`) |
| `padStart` | a NaN or finite length | `js.refused.pad-length` (infinite or oversized length) |
| `fmod` (`%`) | every pair of binary64 values, within the reference run's 2,000,000 steps | fuel exhaustion (huge exponent gap, e.g. `1e300 % 0.1`) |
| `slice`, `startsWith`, `endsWith`, `strIncludes`, `split` (string separator), `trim` | strings and every numeric index (NaN, negative, infinite, fractional) | none; a non-string receiver is `js.refused.shape-mismatch` |
| `trunc`, `floor`, `ceil`, `round`, `min`, `max`, `isInteger`, `isFinite` | every binary64 value | none |
| `toStr`, `toPrim`, `plusV`, `seq`, `svz` | undefined, null, booleans, numbers, strings, arrays (`join` with `,`), sets and records (`[object Set]`, `[object Object]`), and `+` on them through `ToPrimitive` | `js.refused.to-string` (functions, host values, promises), `js.refused.object-to-primitive`, `js.refused.object-identity` |
| `push`, `arrMap1/2`, `arrFilter1`, `arrFilterTruthy`, `arrJoin`, `includesV`, `arrAt`, `iterArr`, `arrSpread` | array values (sets for `iterArr` and `arrSpread`) | `js.refused.not-an-array`, `js.refused.not-iterable`, `js.refused.spread-source` |
| `getProp`, `idxGet`, `setProp`, `recMerge`, `recGet` | records (own properties in insertion order, no integer-like keys), arrays, strings (`length`), sets (`size`), errors (`name`, `message`) | `js.refused.property-of-host-value`, `js.refused.set-property` (a read of `undefined` or `null` is a TypeError, WG-6633) |
| `setFrom`, `setHas` | arrays (and undefined, null) as the source; SameValueZero with `-0` stored as `+0` | `js.refused.set-source`, `js.refused.not-a-set` |
| `awaitV`, `finishAsync` | the sequential `await` of a value, promise or rejection | interleaved promise jobs are refused by the translator (`js.refused.promise-interleave`) |

The translator's own limit is its depth fuel (`fuelOf`: eight nested calls per node of the program): past it a
function is refused with `js.refused.depth`.

## Value forms of the agreement (WG-6576)

Arguments and outputs, one `js.Value` each: `undef`, `null`, `bool:0|1`, `num:<16 hex>` (`num:nan`),
`str:<hex units>`, `arr:[v,...]`, `set:[v,...]`, `rec:{<hex key>=v,...}` (insertion order; no integer-like keys),
`err:<hex name>:<hex message>`, `hostfn:<hex name>`, `prom:v`, `rej:v`. Library models take raw arguments: `rf:<16 hex>`
(binary64), `rs:<hex units>` (string), `rb:0|1`. A case may end with `host:a|a|...`, the answers to the host requests
in order (see "The host boundary (WG-6643)" below); the expectation line then carries the host log
(`[op,operand,...]`, `;`-separated) after a tab. A rejected promise or a thrown error is `throw:<hex name>:<hex message>`.

`agreement/web.cases.tsv` and `agreement/web.node.tsv` (from `make_web_cases.py`) hold the recorded cases and Node's
answers for the translated functions of `corpus/web` and for the library models. To produce the Node side, emit the web
program with the pinned `tsc.js -p tsconfig --outDir DIST` (the emit has no source maps, so its hashes differ from
`web-build.sha256`), put `{"type":"module"}` in `DIST/package.json`, and run under the sandbox launcher
`node driver.mjs call DIST cases.tsv`; the reference side is `noema-ts js-agree EXPORT corpus/web cases.tsv expected.tsv`.

## Round 1 correctness fixes (WG-6624)

Three translated functions gave wrong answers before this change. Each is now exact, and each is pinned by a negative
fixture: a recorded Node case that the previous translation disagreed with (the adversarial projects' cases, which
the coordinator's `ts-coverage` runs check):

* relational comparison of strings (`<`, `<=`, `>`, `>=`): `IsLessThan` (ECMA-262 7.2.13), strings by UTF-16 code
  units, other pairs by `ToNumber` (`TypeScriptPlugin.JsCompare`, `js.lib.ltV`, `js.lib.leV`). Previously a string pair
  went through `ToNumber` and compared as NaN, so `'a' < 'b'` was false. Fixtures: `r1-a` `a0171`, `a0172`, `a0174`.
* elisions in array patterns (`const [, second] = xs`): an `OmittedExpression` occupies an index and binds nothing.
  Previously the holes were dropped, so the first element was bound. Fixtures: `r1-a` `a0280`, `a0281`, `a0283`.
* overloads: the signatures of an overloaded function are not constructs; a call or reference resolves to the
  implementation (the declaration with a body, `TypeScriptPlugin.JsTree`, `Tree.implOf`). Previously the first declaration,
  a signature, was the callee and was refused as `js.refused.overload`. Fixtures: `r1-b` `b0086`, `b0087`.

String truthiness is exact: a string value is true when it has at least one code unit (`js.lib.truthyVal`). The former
refusal `js.refused.string-truthiness` no longer exists.

String conversion of arrays (WG-6624): `ToString` of an array is `join(",")` of its elements (`Array.prototype.toString`),
with `undefined` and `null` elements empty; `ToPrimitive` of an array, a set, a record or an error is that string, so
`'s' + [1, 2]` and `[1] + 1` agree with Node. A set is `[object Set]`.

String methods and iteration as modelled builtins (WG-6624, `TypeScriptPlugin.JsStrings`): `trimStart`, `trimEnd`,
`repeat` and `codePointAt` are translated (no longer opaque host calls); `for...of` and spread of a string walk its code
points (a surrogate pair is one element). A `repeat` count below zero or above 2^31 is the runtime refusal
`js.refused.repeat-count` (JavaScript throws a RangeError; the model does not throw). The other string methods of the
"any other method" arm stay opaque host calls until each is modelled.

Array `reduce` (WG-6624, `TypeScriptPlugin.JsArrays`): `a.reduce(f, init)` and `a.reduce(f)` with a function-literal
callback of two parameters (accumulator, element), pure as every callback. `reduce` on an empty array without an initial
value is the thrown completion of a `TypeError` (`Reduce of empty array with no initial value`, WG-6629); a call that may throw is sequenced wherever it is (WG-6633, see "Completions in expression position"). Not yet modelled (the refusal names
stay): `sort` and `splice`; `flat` and `flatMap` are modelled in round 2 (WG-6625).

## Round 2 correctness and coverage (WG-6625)

The four wrong values of round 1 and their root causes:

* `concatArray` (`xs + "!"`) and `dynamicAdd` (array plus number) were "case on a non-constructor": `js.lib.toStr` and
  `js.lib.toPrim` passed the raw element list of an array to `js.lib.arrJoin`, which takes a value. Both now pass the value.
* `formatPadded` (`formatPadded(-7)`, one argument of a two-parameter function with a default) and `typeArgsNew`
  (`new Set<number>().size + 2`, no parameters) rendered `?`: the agreement runner passed only the arguments written in the
  case line, so the call answered a closure. The runner now completes a call the way ECMA-262 10.4.3 does, with `undefined`
  for each missing parameter; a default parameter then takes its default.
* `js.lib.toNumber` and `js.lib.truthyVal` were raw `case`s with 5 alternatives for the 14 constructors of `js.Value`.
  They are built with `valueAlts`, one alternative per constructor in constructor order; an object is refused by name.

Guard: `TypeScriptPlugin.JsTranslate` has a build-time `#guard` that every library definition (`JsLib`, `JsLibStd`,
`JsCompare`, `JsStrings`, `JsArrays`, `JsHeap`) has its declared type under the library program. The kernel checker
requires one alternative per constructor, in order, and the argument types, so a mistyped library call or a short `case`
fails the build.

Coverage added:

* enum initializers (`TypeScriptPlugin.JsTranslate`, `enumExpr`): integer and string literals, parentheses, unary `+`,
  `-`, `~`, binary bitwise operators (ToInt32 and ToUint32), shifts, `+`, `-`, `*` on integers below 2^53, `+` on strings,
  and an earlier member. A member without an initializer is the previous value plus one. A numeric member keeps its reverse
  mapping; a string member has none; `const enum` translates as `enum`. Division and any other constant form are refused by
  name (`js.refused.enum-initializer`).
* rest parameters: the last kernel parameter, of type array of values; the body binds the array as a value. A direct call
  packs the arguments after the fixed parameters into that array. A spread argument in the rest region is appended element
  by element (`js.lib.restConcat`). A rest parameter in a callback or a pattern, a spread among the fixed parameters, and a
  spread into a function without a rest parameter are refused by name (`js.refused.rest-parameter`,
  `js.refused.spread-element`).
* `flat()` (depth 1) and `flatMap(f)` with a one-argument callback (`js.lib.arrFlat1`, `js.lib.arrFlatMap1`): an array
  element is spread one level, a set or any other value is appended as it is. A callback with an index parameter is refused
  by the callback arity check.

Not done in this round (the refusal names stay; each is the next work on the same list):

* `sort` (stable; the default compares by ToString), `splice`, and `sort` with a comparator: a comparator that is not a
  total order makes the result implementation-defined (V8's TimSort), so a comparator sort is refused unless it is exact.
* functions as values and callbacks without mutable captures (`js.refused.function-value`,
  `js.refused.closure-captures-mutable`); classes, `this`, `new` on user classes and mutable captures belong to WG-6620.
* BigInt literals and arithmetic (`js.refused.big-int-literal`, `js.refused.builtin-big-int`): an integer model of the
  kernel is needed first.

## Functions that thread the heap (WG-6620)

A translated function whose definition takes the heap as its last parameter (`js.Heap`) answers a `js.Res`: the value and
the final heap. The agreement runs it on `js.heap.start`, with every `arr:` and `rec:` argument turned into an object of that
heap (the nested ones first), and renders the returned value by reading references through the final heap: an ordinary object
as `rec:{...}` (own enumerable data properties, array indices ascending then insertion order), an array as `arr:[...]`.
The Node driver prints the same text for the same value, so the case files and the expectations keep their form.

## Completions in expression position (WG-6633)

A thrown completion (D9) is the value `js.Value.throw`, and it is checked wherever a may-throw node sits, not only at a
statement. The nodes that may throw are: a call of a function of the program whose `throws` flag is set (and `reduce` on
an array, which throws on an empty array without an initial value), and a property read or element read `o.p` / `o[k]`
whose receiver the checker types as possibly `undefined` or `null` (a union with one of those members, an unresolved type,
or an untyped receiver; `x!` takes the type of `x`). Optional reads are not such reads.

The translation sequences them with the expression (`needsEff`, `effExpr`, as the heap effects of WG-6620): the operands
of a node are bound in source order under `preSlot` slots that `expr` reads back, a call's checked completion propagates
(`checkThen`) to the handler or the result, and the function's `throws` flag is set, so a caller checks it in turn. A
function with no may-throw node is translated as before: its definition does not change.

A read of `undefined` or `null` throws `TypeError` with V8's message (`Cannot read properties of undefined (reading 'k')`,
`js.lib.getProp`, and `js.lib.checkNullish` for a method's receiver before its arguments are evaluated). A destructuring
pattern of a source that may be nullish is refused (`js.refused.destructure-of-nullish`), and so is a compound assignment
to a property of a nullish receiver (`js.refused.compound-on-nullable`). A call of a value that is not a function (a
parameter holding a function) is still refused by its name.

The fixture `plugins/typescript/fixtures/throw-order` records Node's answers for each operand position, the order of two
throwing operands, the reads of `undefined` and `null`, a method on an undefined receiver, element reads, `reduce` on an
empty array, and try/catch around them.

## Operators and statements of round 6 (WG-6634)

The bitwise operators `&`, `|`, `^`, `<<`, `>>`, `>>>` and the unary `~` are `js.lib.bitAnd`, `js.lib.bitOr`,
`js.lib.bitXor`, `js.lib.shl`, `js.lib.sar`, `js.lib.shr` and `js.lib.bitNot` (`TypeScriptPlugin.JsBitwise`): `ToNumber` of
each operand, then `ToInt32` or `ToUint32` (trunc modulo 2^32; NaN and the infinities give 0), shift counts modulo 32.
Their `#guard` vectors are in `TypeScriptPlugin.JsBitwiseVectors`.

`==` and `!=` are `js.lib.looseEq` (IsLooselyEqual) on the two values; numbers and strings are compared directly. An
object against a primitive is `js.refused.object-to-primitive`, and two objects of different kinds are unequal.

`do body while (cnd)` is a loop whose first pass starts at the body (`doLoopCore`); a `break` or `continue` in the body
jumps to the exit or to the test, as in `while`.

`var` is translated as `let` when no identifier with the binding's symbol starts before the declaration (`varHoisted`).
A read before the declaration is the hoisted `undefined` (ECMA-262 10.2.11) and is refused as `js.refused.var-hoisting`;
a destructuring `var` is refused the same way.

A captured, assigned `for (let ...)` binding is a cell: before each increment its value is copied into a fresh cell
(CreatePerIterationEnvironment), so closures keep their iteration's binding.

`++x`, `x--` and the rest of the increments on a local binding are sequenced as effects (`incEff`): the old `ToNumber`
is the value of a postfix expression, the new number that of a prefix one.

A labelled loop takes its label (`pushLoop`): `break L` and `continue L` go to the innermost enclosing loop with that
label. A labelled block that a `break` names is refused (`js.refused.labelled-break`).

`**` is `js.lib.powExact`: `x ** 0` is 1, and an integer power `b ** e` with `1 <= e <= 60` is answered when `|b^e| < 2^53`.
Every other power is `js.refused.power-approximated`, since ECMA-262 leaves its precision to the implementation.

## Built-ins of strings, numbers and parsing (WG-6635)

Each built-in is modelled once, as a kernel definition in `TypeScriptPlugin.JsStrings` (strings as UTF-16 units) or
`TypeScriptPlugin.JsNumStr` and `JsLibStd` (numbers), and follows ECMA-262 as Node runs it. A rule that the
specification leaves to the implementation is refused by name, never approximated.

* `s.substring(a[, b])`: both bounds are `ToIntegerOrInfinity` clamped into `0..len` (NaN is 0), then swapped so the
  lower comes first (`js.lib.substring`, `js.lib.posClamp`).
* `s.indexOf(p[, x])`: the first index at or after the clamped position `x` where `p` occurs, or `-1`
  (`js.lib.indexOfFrom`). A value receiver that is not a string is the runtime refusal `js.refused.shape-mismatch`.
* `s.charCodeAt(x)`: the code unit at the truncated index, NaN outside the string (`js.lib.charCodeAt`).
* `s.replaceAll(p, r)` with a string `p` and a string literal `r` that contains no `$`: every non-overlapping occurrence,
  left to right; an empty `p` matches before each unit and at the end (`js.lib.replaceAllFrom`). Refused by name: a
  regular expression `p` (`js.refused.method-replace-all`), a replacement that is not a literal
  (`js.refused.replace-all-argument`), and a replacement with `$` (`js.refused.replace-all-pattern`), since `$&` and
  `$1` are replacement patterns that are not modelled.
* `x.toFixed(f)` with a literal `f` from 0 to 20 on a number: exact on binary64, the count `floor(x * 10^f + 1/2)` taken
  in integers from the significand and exponent (`js.lib.toFixedAbs`, ties go up as the specification's "larger n");
  `NaN` gives `"NaN"`, a magnitude of `10^21` or more gives `ToString(x)`, and a negative `x` gives its magnitude with a
  sign (`-0.001` gives `"-0.00"`, `-0` gives `"0.00"`). A non-literal or larger `f` is refused
  (`js.refused.to-fixed-digits`).
* `parseFloat(s)`: the leading white space is removed, then the longest prefix that is a signed decimal literal
  (digits with an optional fraction and an optional exponent) or `Infinity` is read as `ToNumber` reads it, with the
  correctly rounded decimal reader (`js.lib.parseFloat`). No prefix is `NaN`. The argument is a string (`asStr`).
* `parseInt(s, 10)` only: the radix must be the literal `10`. A missing radix, or any other radix, is refused by name,
  since a missing radix reads `0x` prefixes. Digits beyond 15 are the runtime refusal `js.refused.parse-int-digits`
  (the value is not exact in binary64 from there on).
* `Math.sign(x)`: NaN stays NaN, a zero keeps its sign, otherwise `1` or `-1` (`js.lib.sign`). `Math.abs`, `floor`,
  `ceil`, `trunc`, `round`, `min`, `max` and `sqrt` were already modelled; they are exactly specified.
* `Math.pow` stays refused (`js.refused.math-builtin`): ECMA-262 leaves the result of `Number::exponentiate` to the
  implementation, so it is not an exact rule. The same holds for every other `Math` function that ECMA-262 marks
  implementation-approximated (`sin`, `cos`, `exp`, `log`, ...).
* `Number.EPSILON`, `Number.MIN_SAFE_INTEGER`, `Number.MAX_VALUE` and `Number.MIN_VALUE` are constants (exact binary64
  bit patterns); `Number.isSafeInteger(x)` is an integer with absolute value at most `2^53 - 1`.

Not modelled in this round (still refused by name): `Set` and `Map` methods (`js.refused.method-add`) and `new` on a
constructor (`js.refused.new-expression`), which need the heap of `JsHeap` for identity and insertion order; `Symbol`
and `BigInt` (`js.refused.builtin-symbol`, `js.refused.builtin-big-int`, `js.refused.big-int-literal`); a class static
block (`js.refused.class-static-block`), which runs statements at class definition; and spread arguments
(`js.refused.spread-element`).

## BigInt (WG-6635)

A BigInt is the constructor `big` (number 14, last) of `js.Value`, holding the kernel integer (`TypeScriptPlugin.JsBigInt`).
The agreement writes it as `big:<decimal>` (`driver.mjs`, `JsAgree.renderF`). Modelled: decimal literals (`123n`, the
export records the text of a BigInt literal); `+ - * / % **` on BigInt values (division and remainder truncate toward
zero, the remainder has the sign of the dividend, `**` needs a non-negative exponent); `<`, `<=`, `===` between BigInts
and between a BigInt and a number (exact: the number's floor is compared with the integer, and NaN is unordered); `BigInt(n)`
for an integer-valued number, a BigInt or a boolean; `x.toString()` with no argument; `typeof` is `"bigint"`; a BigInt is
truthy unless it is `0n`; `String(x)` and string concatenation of a BigInt give its decimal text.

Thrown completions: a BigInt mixed with another value in arithmetic throws a TypeError (`Cannot mix BigInt and other types,
use explicit conversions`), and a BigInt division or remainder by zero throws a RangeError (`Division by zero`), both with
V8's messages. The arithmetic operators on a value operand are sequenced with the completions (`mayThrowArith`, checked in
`binEff`), so the throw reaches the enclosing handler. Outside a callback only; in a callback the operator is not checked
yet. A negative exponent is still the named refusal `js.refused.bigint-negative-exponent`, a non-integer number given to
`BigInt` `js.refused.bigint-not-integer`, a binary, octal or hexadecimal BigInt literal `js.refused.big-int-literal`, and
`BigInt` of a string `js.refused.bigint-conversion`.

A labelled statement that is not a loop and that a `break` naming its label leaves is a join (`bj` at `1200000 + node`):
its end and each such `break` continue with the statement's continuation. An unlabelled `break` or `continue` skips it.

An object literal key `[e]` is `ToPropertyKey(e)` (`js.lib.toStr` of a primitive), evaluated before its value, when `e`
needs no effect. An array pattern whose last element is `...r` binds `r` to `js.lib.arrRest` of the array from that
position (clamped to its length). Object rest is still `js.refused.rest-pattern`.

## Set, Map, Symbol and static class members on the heap (WG-6635)

`TypeScriptPlugin.JsCollections`, `JsSymbols` and the static part of `JsClasses`. A function that uses a `Map`, or changes
or enumerates a `Set` (`add`, `delete`, `clear`, `forEach`, `keys`, `values`, `entries`), or hands a `Set` or `Map` to a
call, or calls `Symbol` or `Symbol.for`, threads the heap. The checker's type of the receiver (`Set<...>`, `Map<...>`,
`ReadonlySet`, `ReadonlyMap`) tells a collection method from a class method of the same name. A set that is only built,
tested and measured stays a set value; one handed to a function that does not thread the heap is read into a set value
(`demote`).

* A `Set` is a heap object of class 3 and a `Map` one of class 4. Its own properties are the entry list of ECMA-262
  24.1/24.2: one slot `%e` per entry ever added, in insertion order; `delete` and `clear` mark the slot absent and keep
  it, so the list keeps its holes. Keys are found by `SameValueZero` (`NaN` is one key; references by identity) and stored
  with `-0` as `+0`; `size` is the number of present entries. `add`, `set`, `get`, `has`, `delete`, `clear`, `forEach`
  (one function argument, called with value, key and the collection) and `size` are carried; `new Set(iterable)` and
  `new Map(entries)` take an array (a reference or a value), a set value, `undefined`/`null`, or a collection of the same
  class, anything else is the runtime refusal `js.refused.collection-source`.
* An iteration is a position in the list read again at every step: it skips an entry deleted before it is reached and
  visits one added meanwhile. `for (const x of s)`, `for (const x of m)` (a pair `[key, value]` held as an array value) and
  `for (const x of c.keys() | c.values() | c.entries())` walk the list live. A spread `[...c]`, `[...c.keys()]` copies
  the entries into an array literal (this also carries a spread of an array into an array literal on the heap). `keys()`,
  `values()` and `entries()` are not objects: used anywhere but as the source of one of these two forms they are refused
  as `js.refused.collection-iterator`. A destructuring pattern as the `for...of` variable is still `for-of-pattern`.
* A `Symbol` is a heap object of class 5 whose only property is `description`; `Symbol(d)` makes a new one (identity is
  the reference), `Symbol.for(k)` returns the registered one (the registry is a hidden property of `Object.prototype`), and
  `typeof` of it is `"symbol"` in a function that threads the heap. As a property key (`o[sym]`) a symbol is a byte string
  of odd length, which no string key can equal. Well-known symbols other than `Symbol.iterator` (WG-6638), `Symbol.keyFor`, `toString`
  of a symbol and `Object.keys`/`getOwnPropertySymbols` stay refused by name.
* A class's static fields live on a per-class object of the starting heap; each initialiser and each `static { }` block is
  translated as a definition and run, in order, when the starting heap is built (`js.heap.start`); one that makes host
  requests (WG-6643) runs only in its module's evaluation, as any other piece does (WG-6732). `Class.field` reads and
  writes go through the heap. When one of the initialisers of a class is refused, an access to its static fields is
  `js.refused.module-binding`. A static field is not inherited by a subclass here (`Sub.field` is refused).
* A namespace-level `const` is a module constant, and `Ns.name` reads it.
* `new f()` of an ordinary function is `js.refused.new-constructor-function`: the checker does not accept `new` on a
  function declaration under `noImplicitAny` (TS7009), and `f.prototype.m = ...` is a module-level statement.

## Mutable module bindings and top-level statements (WG-6636)

`TypeScriptPlugin.JsCensus` (`moduleCellDecls`, `initConstructs`) with `JsClasses.CellInfo` and `JsTranslate.bindCells`.

* A top-level `let` or `var`, a top-level `const` whose object is changed in place somewhere (`x.k = v`, `x[i] = v`,
  `x.push(v)`), and a top-level `const` whose initialiser is not a pure constant, is a cell of the starting heap: an object
  with one slot `v`, allocated after the objects of the classes, in module evaluation order (`JsModules.evalOrder`, each
  module after the modules it requests) and in source order within a module. A `const` that translates as a pure constant
  and is never changed in place stays a constant.
* A function that names a cell binds its reference at entry, once per name (the alias of an import included), as a
  captured assigned variable does; so every read, write, `+=`, `++` and `push` is the rule of such a variable, and an
  importer sees the exporter's reassignment (a live binding). A function that names a cell threads the heap.
* The initialiser of a cell and every top-level statement (an expression statement, `if`, a loop, `try`, a block) is a
  construct (`<file>:<name>#cell`, `<file>:#stmt<offset>`) whose definition takes the heap and answers a `js.Res`; the
  translated ones run, in module evaluation order, when `js.heap.start` is built, after the static initialisers of the
  classes that precede them. A piece that makes host requests (WG-6643) is left out of `js.heap.start` and runs only in
  its module's evaluation `js.mod.eval:<file>`, which answers its requests from the case.
* A cell whose initialiser is refused is `js.refused.module-initialiser-refused` where it is used. A refused piece of module
  evaluation that can change state (it calls, constructs, assigns, increments, awaits or tags a template) leaves the cells of
  every module its module reaches through imports unknown: a function that names one is `js.refused.module-state-unknown`.
* Temporal dead zone (ECMA-262 9.1.1.1.1). A `let` or `const` cell that code can read before its declaration has run
  (a piece of module evaluation that runs code precedes the declaration, or is it, in an evaluation order, in a module that
  reaches the cell's module through imports) starts without its slot `v`; the declaration's piece defines it (`undefined`
  for `let x;`). A read of such a cell in a function (`js.heap.cellHas`, then the value) or a write to it before that is the
  thrown ReferenceError "Cannot access 'x' before initialization", checked where the read or write is (a `try`/`catch`
  sees it). A read directly in a piece that follows the declaration in the evaluation order needs no check. A `var` cell
  starts as `undefined`. Where the check cannot be placed (a compound assignment or an increment of such a cell) the
  function is `js.refused.module-tdz-read`.
* `pop`, `shift` and `unshift` on an array that threads the heap are `splice` (`js.heap.popF`, `shiftF`, `unshiftF`).

## Iteration protocol, generators and Error objects (WG-6638)

`TypeScriptPlugin.JsIter` holds the library; the translation is in `JsTranslate.lean` (`yieldEff`, `forOfProto`, `iterToArr`).

* **The protocol.** `for (const x of e)`, `[...e]` and `const [a, b] = e` walk `e` through `GetIterator`, `IteratorStep` and
  `IteratorClose` (ECMA-262 7.4) when the checker types `e` as `Generator`, `Iterator`, `IterableIterator`, `Iterable`, an
  object type with a `[Symbol.iterator]` member, or a class or interface of the program; arrays, strings, tuples, sets and
  maps keep their own walks (a protocol walk of an array value at run time uses a list iterator, object class 7, that reads the
  length at every step). `break` and a `return` through the loop call the iterator's `return()`, an exception out of the body
  calls it and ignores an error of the call, an iterator that is done is not closed, array destructuring closes an iterator
  that has more values than the pattern has positions and a pattern with a rest element reads it to the end. A `break` or
  `continue` that names the label of a loop outside a protocol loop is `js.refused.iterator-close-labelled`; a destructuring
  pattern as the `for...of` variable is still `for-of-pattern`; the iteration of a `Set` or `Map` through the protocol (typed
  as `Iterable`) is the run-time refusal `js.refused.collection-iterator`. `it.next(v)`, `it.throw(e)` and `it.return(v)` on a
  value typed as an iterator resume a generator natively (the answer is an iterator-result object `{ value, done }`) and call
  the method of any other object.
* **`Symbol.iterator`** is the well-known symbol object, made on first use and kept as a hidden property of
  `Object.prototype`; the property key it names is the byte `2` followed by the name `iterator` (a byte string of odd length,
  so a class prototype of the starting heap names it without the heap index of the symbol). A method `[Symbol.iterator]() {}`
  or `*[Symbol.iterator]() {}` of a class is carried; `{ [Symbol.iterator]: ... }` and any computed key of an object
  literal in a function that threads the heap is evaluated, then the value, then the property is defined. The other
  well-known symbols are `js.refused.well-known-symbol`.
* **Generators.** A generator function or method (`function*`, `*name() {}`) threads the heap and, when called, evaluates the
  parameters (defaults and patterns), allocates the generator object (class 6, hidden properties `%st` and `%k`) and answers
  it. `js.Value` has a last constructor `kont`: a kernel function of the heap, the sent value and the resumption mode that
  holds *the rest of the body* after the `yield`, closed over the variables it uses (loops are join points, which the closure
  captures, so a `yield` inside a loop, a `try`, a `for...of` or a `switch` is the same rule). `yield e` answers
  `genYield value continuation`; `yield* e` is a loop of continuations over the inner iterator, with the mode and the sent value
  it was resumed with, and its value is the inner return value. `js.heap.genStep` is `GeneratorResume`: a generator that is
  done answers `{ done: true }`, and a `throw(e)` is delivered at the `yield` (the `catch` and `finally` blocks run), a
  `return(v)` as the thrown marker `genRetMark v` that no `catch` catches and every `finally` runs under, which `genStep` turns
  into `{ value: v, done: true }`. A suspended generator is a value of the heap: the continuation is closed over the heap
  variable too, but the heap it resumes with is the one it is given. Refused by name: `js.refused.async-generator`,
  `js.refused.generator-host` (a generator whose function calls the host), `js.refused.yield-outside-generator`; a generator
  closure (`function*` expression) is still `js.refused.generator`; a `return`, `break` or `continue` inside a `try` with a
  `finally` runs the block first (WG-6639, below). `generatorYieldStar` of `adversarial/r1-b` declares its generators inside the
  function, which stays `js.refused.function-declaration` (a function declaration inside a function is not translated); the
  same program written with the generators at module level is in `fixtures/iteration`.
* **Error objects.** `new Error(m)`, `TypeError`, `RangeError`, `SyntaxError`, `ReferenceError`, `EvalError`, `URIError` are
  error values (`js.Value.err name message`, as before); the TypeErrors and RangeErrors of the translation are the same
  values. `e instanceof Error` holds for every error value, `e instanceof TypeError` (and the others) for the values of that
  name; `e.message` and `e.name` are read as before. A class that `extends Error` is carried: the heap has an `Error.prototype`
  object (index 2, with `name` `"Error"` and `message` `""`) that the prototype of such a class inherits from, `super(message)`
  (or the implicit constructor) defines the own non-enumerable property `message` unless the argument is `undefined`, the
  instance is an ordinary object whose prototype chain holds `Error.prototype`, so `e instanceof Error` and
  `e instanceof ApiFailure` hold and `e.name` is `"Error"` unless set. `stack` is host (not modelled); `new Error(m, options)`
  and `super(m, options)` are `js.refused.error-options`; a class extending another built-in or a host class is
  `js.refused.class-extends` as before. The instances of the built-in error constructors are values, not heap objects: an
  `Error` stored in a property keeps no identity (`e1 === e2` is a comparison of values).
* A protocol `for...of`, a `yield` or a user-iterable walk inside a local arrow or function expression (a closure) is still
  `js.refused.effect-position`; the same loop in a function of the module is translated (`fixtures/iteration`).
* A generator that is resumed (`next`, `return` or `throw`) while it runs throws the TypeError "Generator is already running"
  (GeneratorValidate): `js.heap.genStep` marks the generator executing (state 3) while its continuation runs.
* A class declared inside a function (`classIterator` of `adversarial/r1-a`) stays `js.refused.class-declaration`; it is a
  local class declaration, not an iteration form.

## `return`, `break` and `continue` through `finally`, and JSON (WG-6639)

* **`try ... finally`** (ECMA-262 14.15.3). The finally block is translated once for the normal completion and once for a throw
  that is propagated again after it, and once more *at each* `return`, `break` and `continue` inside the `try` or `catch`
  block, in the context outside the statement (`Ctx.retHook`, `LoopCtx.brkK`, `LoopCtx.cont`): the returned value is computed
  first and bound, the iterators of protocol loops inside the statement are closed, the block runs, and then the completion
  continues to where it was going, through the enclosing `finally` blocks in turn. A `return`, `break`, `continue` or `throw`
  in the finally block is a completion of the outer context, so it replaces the pending one with no further rule. The
  `js.refused.finally-abrupt` refusal is gone. Fixture `fixtures/finally-routing`.
* **`JSON.stringify`, `JSON.parse`** (`TypeScriptPlugin.JsJson`; calls are effects over the heap: `jsonEff`). Stringify is
  SerializeJSONProperty/Object/Array of ECMA-262 25.5.2: `toJSON`, a replacer function or array, `space` (number or string),
  `QuoteJSONString` with lone surrogates as `\uXXXX`, numbers by `numToStr` (`null` when not finite), omission of `undefined`
  and functions in objects and `null` in arrays, the keys in `[[OwnPropertyKeys]]` order (integer keys first), and the V8
  TypeError of a cycle (`Converting circular structure to JSON` with its path lines) and of a BigInt. Parse is the grammar of
  ECMA-404 with V8's SyntaxError message for each failure (its position, line and column, the context of an unexpected token),
  objects built with `CreateDataProperty` in order, and a reviver (`InternalizeJSONProperty`). Refused by name: a reviver that is
  not a function expression of at most two parameters without `arguments` (`js.refused.json-reviver-context`: V8 passes a
  third argument, the source text of a primitive); at run time an object of a class other than ordinary objects, arrays and
  functions (`js.refused.json-object-class`) and a cycle through an object whose constructor is neither `Object` nor `Array`
  (`js.refused.json-constructor-name`). Fixture `fixtures/json`.
* A numeric literal key of an object literal on the heap (`{ 2: x }`) is the key `"2"`; the record (value-model) literal still
  refuses it.

## Module-internal functions, class instances and error objects (WG-6640)

* The run's instrumented copy: `scripts/ts-coverage.sh` writes `OUT/webdist-inst` with `driver.mjs instrument`, a copy of the
  emitted JavaScript in the run's out directory (the corpus is only read). Each module gets an export list of its
  module-internal top-level `function` and `class` declarations (tsc emits them at column 0; a name the module already
  exports is not added twice), so a case can call a function that no export reaches. Bare import specifiers that the
  project's import map (the `<script type="importmap">` of its HTML pages) names are rewritten to the mapped files. The
  host the modules see is the recording stub host generated from the declarations (WG-6643, below); no hand-written
  stubs remain.
* A case key `new:<key>` constructs the class (`new C(args)`); its result is the instance. The agreement runs the class's
  constructor definition (`newEff` builds it the same way) and renders the instance.
* A value `new:<hex class key>(v,...)` is an instance of the class built with the values before the call, for a function
  that threads the heap (`JsAgree.importAll`); the class key is written as `str:` hex units. The class is loaded by the driver
  before the line is read (`preloaded`).
* An object whose prototype chain holds `Error.prototype` is an error to both sides: the Node driver renders
  `err:<name>:<message>` for `v instanceof Error` (and `throw:<name>:<message>` when thrown), and `JsAgree.errParts`
  reads `name` and `message` through the heap (own, then along the chain) for the same text. `Error.prototype` is the
  intrinsic object of the starting heap whose own `name` is `"Error"` and `message` is `""`.
* `corpus/web`'s `src/pages/index-page.ts` cannot be loaded by Node 24.15.0, so its functions have no Node answer to agree
  with: `src/plugins/inline.ts` evaluates `new Blob(["quarry"], "text/plain")` at load time, and the second argument must
  be a dictionary (`TypeError: The "options" argument must be...`). The `failureText` cases (`web.cases.tsv`) record that
  load error as Node's answer and are reported as disagreements until the corpus is corrected (the corpus is not edited
  by the agreement). The cases of `admin-page.ts` (`failure`) load, since its imports are only `export.ts` (`fflate`) and
  the pure modules.

## Optional chains and tagged-template identity (WG-6692)

* An optional chain (ECMA-262 OptionalChain) is translated by splitting it at each `?.` from the inside out (`chainExpr` in
  a pure position, `chainEff` in an effect position, both entered from the gates `expr` / `effExpr`): the receiver of the
  innermost `?.` is evaluated once into its slot, a nullish value ends the whole chain with `undefined` (the arguments and
  the rest of the chain are not evaluated), and otherwise the chain is translated again with that `?.` read as a plain
  access over the evaluated receiver. The translation hides the `?.` token of the link it has tested (`Tree.hideQDot`), so
  every rule for an ordinary access, call or element access applies to the rest of the chain, and a link whose `?.` is still
  visible cannot reach a rule that would ignore it. `delete a?.b` answers `true` when the chain ends. `o.f?.(x)` evaluates `o`
  and `o.f` for the test and calls with `o` as `this`; a member that may be an accessor, or a host member, is refused
  (`js.refused.optional-call-accessor`), and so is an element callee (`js.refused.optional-call-element`). Fixture
  `chain-collisions`.
* A tag that returns, stores, compares or passes on its `strings` parameter, or writes to it, is refused
  (`js.refused.template-object-identity`): ECMA-262 GetTemplateObject makes one frozen array per site, an identity the
  translation does not model. A tag that only reads the length and the elements is exact. A tag that is a namespace member
  (`N.tag`) or is parenthesised is a function of the program like an identifier tag; a tag computed at run time is refused
  (`js.refused.tagged-template-tag`).

## Tagged templates, reduce with an index, and call results in heap functions (WG-6641)

* A tagged template in a heap-threading function translates where its call's result is bound or returned
  (`taggedTemplateHeap`, through `exprTop`): the tag is called as a call expression is, with the heap appended when it
  threads it. Nested in another expression, or as the value of a host property write, it still refuses by name
  (`js.refused.tagged-template-heap`). Fixture `tagged-heap`.
* A tag with a rest parameter takes the substitutions past its fixed parameters as its rest array (`tagArgs`). Fixture
  `tagged-rest`.
* `String.raw` of a template is the source text of each part (`rawTemplate`): a backslash stays two characters. A source
  with a CRLF line terminator inside a template is not normalised to LF as the raw strings require (not modelled).
  Fixture `string-raw`.
* `reduce(f, init)` with a callback of three parameters folds over the elements paired with their indexes
  (`js.lib.arrReduceI`). `reduce(f)` with an index still refuses (`js.refused.callback-arity`). Fixture `reduce-index`.
* A call that may throw, as the value of a property write of a heap function, is checked before the write (`heapWrite`).
  Fixture `call-write`.
* `a.join(sep)` on an array-typed receiver that needs an effect sequence (a map call, say) joins the receiver's
  elements after evaluating it (`callEff`). Its receiver with a nested callback that is itself an effect (a map of a
  map inside a heap map) fails at run time with `js.refused.not-an-array` in the agreement, which is not yet diagnosed.
  Fixture `join-effect` covers the cases that agree.
* `x instanceof Array`: decided by the checker's type of `x` (an array or a primitive), otherwise by the value's tag
  (`js.lib.isArrayV`) outside a heap function. Fixture `instance-array`.
* `o.k++` and `o.k--` as statements of a heap function change the property (`heapWrite` with `PlusPlus`/`MinusMinus`),
  and such an increment makes the function thread the heap (`needsHeapSyntax`). In an expression position they still
  refuse. Fixture `incr-property`.
* A callback's destructuring parameter (`([k, v]) => ...`) binds its pattern from the element (`cbPatterns`). Fixture
  `param-pattern`.
* Still refused by name, with the census location: a spread argument of a host (DOM) method call such as
  `tbody.replaceChildren(...rows.map(...))` (the DOM host is not modelled); local class and generator declarations inside
  a function; `[Symbol.iterator]()` members of object literals; the effect-position refusals listed by the census.

## The host boundary (WG-6643)

Owner decision D18 (`docs/proposals/js-layer3-synthesis.md`): the host is what the declarations the program compiles
against declare and Noema does not model. Nothing in the translation or the agreement names a browser API.

* **Where it comes from.** The checker export records, for every symbol declared outside the project, its declaration
  file (`ORIGIN <sym> <hex origin>`: `lib/<file>` for TypeScript's default library, `pkg/<path>` for a package under
  `node_modules`, `file/<name>` otherwise). `TypeScriptPlugin.JsHost.Boundary.of` classes a symbol as host when its origin
  is a default-library file that is not ECMAScript (`lib/lib.es*`, `lib/lib.decorators*` are ECMAScript: `lib.dom`,
  `lib.webworker`, `lib.scripthost` are not), a package's declaration (`@types/node` included), or an ambient declaration
  of the project (`declare`, a `.d.ts` file); and a binding imported from a module with no project target is a host
  module binding. ECMAScript built-ins stay exact where they are modelled and refused by name where they are not (`Date` with no argument, which reads the host clock,
  `Intl`): they are never host.
* **Requests.** A host access is the effect `js.host` with an array request whose first element is the operation:
  `[global,name]` (a host global variable read), `[get,h,key]`, `[set,h,key,v]`, `[apply,f,this,args...]`,
  `[new,f,args...]`, and the reports of a call-back `[ret,v]` and `[thrown,v]`. A method call `o.m(args)` is a `get`
  made before the arguments are evaluated, then an `apply` with `this` the receiver (ECMA-262 13.3.6.1). A host global function or class and a host module binding are constant
  handles (`hostfn:<name>`, `hostfn:<module>.<export>`); reading them is not a request. Handles are identical exactly
  when their names are. On a value of the program (a record the host answered), `js.host.getV/getH`, `setV/setH` and
  `methodH` do the ordinary operation; a call of a non-host value is `js.refused.host-call-of-program-value` at run time.
* **Answers** (`host:` field of a case): a value; `thr:v` (the host throws `v`); `cb:<i>(v,...)` (the host calls the
  request's argument `i` with the values); `new:<i>(v,...)` (fewer than four digits, so never a class key of the
  `new:<hex key>(...)` argument form: the host constructs the request's argument `i`, a class of the program); and
  `call:<v>.<hex method>(v,...)` (the host calls the method of the instance of the program that holds the handle `v`).
  The program's result of the last three is reported as `[ret,v]` or `[thrown,v]`, and the next answer continues the
  original request. When the answers run out the output is `nohost`, on both sides.
* **Logs.** Both sides log every request: the operation's name as text, each operand in the value form, a function of
  the program as `fn:<k>` (the order in which the case's requests first name it). A case agrees only when the output and
  the log are both identical.
* **The stub host.** `noema-ts host-boundary EXPORT PROJECT OUT` lists the boundary the program refers to:
  `GLOBAL var|const <hex name>` and `MODULE <hex specifier> <hex export>`. A host global function or class, and a
  declared variable that is also an interface (the declaration files' pattern for a constructor such as `HTMLElement`),
  is `const`: a handle, not read by a request. `driver.mjs instrument` writes a stub module for
  each host module and `driver.mjs call` installs the globals: a `var` is read by a request, a function or class is a
  handle (a `Proxy` whose every access is a request). Each case runs on a fresh module graph (`module.registerHooks`
  appends the case to every module URL), so module evaluation and its host requests happen in every case, as in the
  translation, which drives `js.mod.eval:<file>` with the case's answers before the call.
* **Evidence classes.** The census prints `EVIDENCE exact=N host-relative=N refused=N` and marks constructs
  `TRANSLATED` (exact), `HOST-RELATIVE` (its type carries `js.host`: exact only given the host's answers) or `REFUSED`;
  `scripts/ts-coverage.sh` prints the three counts. A host-relative construct is never counted as exact.
* **Refusal names.** `js.refused.host-access-position` (a host access where its request cannot be sequenced, such as a
  host read in a parameter default), `js.refused.host-module-namespace` (a host module's binding used as a value other
  than a handle), `js.refused.host-optional-chain`, `js.refused.host-compound-assignment`, `js.refused.host-subclass` (a
  class extending a host class: its instances are made by the host's constructor and inherit host members; not modelled),
  `js.refused.host-callback-without-function` (a call-back answer in a function without the heap),
  `js.refused.host-function-in-exact-call` (at run time: a function that makes host requests reached through the invoker
  without effects, where the static reach below did not foresee it). Decorators are ECMAScript semantics, not host, and stay `js.refused.decorator`.
* **Fixtures.** `fixtures/host-boundary`: call order and arguments, a host throw caught and uncaught, a host global read,
  handle identity (same and different handles), a member write then read, an event callback the host calls (`cb:1()`),
  answers that run out; `src/element.ts` is a host subclass with `super()` and a lifecycle callback, refused
  (`js.refused.host-subclass`) and so without a case. `src/statics.ts` is a static field whose initialiser makes a host request (WG-6732), without a case: its js-census must print no `UNTYPED` line. `fixtures/host-log-negative`: the same functions against
  expectations whose results are Node's and whose logs differ (requests swapped, a request missing, a call-back report
  missing); every case must DISAGREE:
  `noema-ts js-agree <export of host-boundary> plugins/typescript/fixtures/host-boundary
  plugins/typescript/fixtures/host-log-negative/cases.tsv plugins/typescript/fixtures/host-log-negative/expected.tsv`.
* **Functions that make host requests, called by the program** (owner decision: two invokers). A closure, an
  object-literal method or a class member that makes host requests is translated with the host effect.
  `js.heap.invokeH` carries the host effect and calls every function; `js.heap.invoke` has none and refuses such a
  function at run time. A call uses `invokeH` (and its caller becomes host-relative) only where its callee may be one of
  them (`JsHost.Reach`): a method call whose property name is that of a host-requesting method or property value, a call of
  a variable bound to one, or a call of a parameter or other unknown binding when such a function escapes into the
  program (passed to a function of the program, returned, stored). A function given to the host or to a built-in does not
  escape. The built-ins that call a function value (`map`, `filter`, `forEach`, `reduce`, `sort`, collection `forEach`)
  have lifted copies `<name>.host` (`JsHost.liftHost`, made from their definitions by renaming the invoker and putting the
  host effect on the last arrow); a call passes a host-requesting callback to the lifted copy. Such a callback is never
  inlined, so its function threads the heap. Fixture `host-closures`.
* **Classes that extend a host class.** `class C extends H` where `H` is a host constructor is a class of the table
  (`ClassInfo.hostBase`). `super(args)` (or an implicit constructor) is the request `[new,H,args...]`; the instance `this`
  is an object of the program's heap, with `C.prototype`, that holds the handle the host answers under a key no program
  can name (`js.host.link`). A member the host's declarations give (`this.title`, `this.dataset`) is read, written and
  called on that handle (`js.host.getH`, `setH`); the class's own fields and methods are the program object's, exact. An
  instance sent to the host is sent as its handle. A class is a value (its constructor object, `classObjIdx`), so it can be
  given to the host, which may construct it (`new:i()`, through `js.heap.constructH`) and call its lifecycle callbacks
  (`call:v.connectedCallback()`, the instance found by its handle, `js.host.findInst`). On the Node side a handle's
  `prototype` is the handle `<name>.prototype` (no request); `new` with another new target makes an object with the new
  target's prototype linked to the answered handle, and a member read or written through the prototype handle on a
  linked instance is a request on its handle. Fixture `host-element` (`super()`, a field, a host member write, the
  callback invoked by the host, a host throw in the constructor and in the callback). Decorators stay
  `js.refused.decorator` (ECMAScript semantics, not host).
* **Positions.** A call that may throw is checked where the effect sequencing binds its value (the value of a host write,
  an argument of a request). A parameter default with effects (a host read) is evaluated in sequence only when the
  argument is `undefined`. Fixture `host-positions`. Still refused: iterating a host value (`for (const x of
  root.querySelectorAll(...))`, `js.refused.host-access-position`). Carrying it would take symbol-keyed requests
  (`[get,h,@@iterator]`) and the iterator protocol run as requests on the iterator handle; the instance link above does
  not provide that, so it is not general by the same mechanism and stays refused.
* **The no-hand-list check.** This must print nothing:

  ```sh
  grep -nE "[\"'](document|window|fetch|HTMLElement|customElements|localStorage|sessionStorage|Worker|requestAnimationFrame|querySelector(All)?|addEventListener|console|location|navigator|Blob|CSSStyleSheet|setTimeout|setInterval)[\"']" \
    plugins/typescript/TypeScriptPlugin/Js*.lean plugins/typescript/agreement/driver.mjs \
    plugins/typescript/export/tsexport.cjs scripts/ts-coverage.sh
  ```

  It covers the translation, the census, the agreement and the Node driver. `TypeScriptPlugin/Query.lean` (the
  tree-sitter query classifier, outside the ingestion path) still classes effects by callee text and is not covered.

## Local classes, the join of a nested map, and their sub-cases (WG-6641, second part)

* A class declared in a function body is a construct of its own (`constructs`, keyed by its node), in the class table of
  the program; its statement binds nothing (`stmt`), and `new C` reads the class through the table. A reference to the
  class name before its declaration in the source is refused (`js.refused.class-use-before-declaration`). Fixture
  `local-class`. Not modelled: a class that captures a variable of its function (its member refuses with
  `js.refused.free-identifier`), and the identity of the class across calls of its function (each call makes a new class
  object in JavaScript; here it is one class, so `instanceof` on an instance of an earlier call answers as the same class).
* An effect-position join of a map's result in a heap-threading function reads the heap array through `js.heap.toArr`
  (the join of a map of a map is fixed; fixture `join-nested`).
* A function (a generator too) declared in a function body is a construct of its own, keyed by its node, and a call reads
  it through the callees of the program; its declaration statement binds nothing (hoisting). A nested function that
  captures a variable of its function refuses by name in its body; the identity of a nested function across calls of its
  enclosing function is not modelled (each call makes a new function object in JavaScript). Fixture `local-function`.
* `a.reduce(f)` without an initial value, with a callback of three parameters, folds over the (element, index) pairs
  after the first element (`js.lib.arrReduce1I`); the empty array throws as before. Fixture `reduce-index-noinit`.
* Computed method names in an object literal (`[Symbol.iterator]() {}`, `[key]() {}`) evaluate the key expression first,
  then store the function under `ToPropertyKey` of it (fillLit, heap path). Fixture `wk-iterator-method`.
* Fixture `cases.tsv` lines carry the arguments only; the expected answers are in `node.tsv`. A fourth field is passed
  to the function as an argument.
* `a.findLast(f)` of an array, with the receiver reached through type-only wrappers (`(xs as unknown as T).findLast`):
  a pure fold (`js.lib.arrFindLast1`), read as a value (`isArrayFindLast`, `genCall`). A cast answers the value of its
  operand, so `recvIsArray` and `receiverNullableF` look through `as`, `satisfies`, `!` and parentheses. Fixture
  `find-last`.
* A tagged template of a heap-threading tag nested in another expression (an operand, an argument, an array element) is
  an effect node (`isEffNode`) sequenced in `effExpr` like a call: its completion is checked, then its value is the
  operand. A pure function of the program that cannot throw is called as a value after its arguments are sequenced
  (`callEff`, identifier callee). Fixture `nested-tagged`. Still refused: a tagged template under `pure` (a callback that
  threads no heap), and a host property value (`js.refused.tagged-template-heap` in a host effect).

## Evaluation order of expressions with effects (WG-6689)

An expression with an effectful subexpression (a call that threads the heap or may throw, an `await`, an assignment, a
`++`/`--` on a property) is translated by lifting each effect into a sequence, left to right, in the order ECMA-262
prescribes, and binding its value at a slot (`preSlot`) that the surrounding expression then reads. `needsEff` decides
whether a node has such a part; `effExpr` sequences it; a node without one stays a plain kernel expression.

* **Covered positions.** Call arguments (member read, then arguments, then the call), operands of binary and unary
  operators, object and array literal members, computed keys, template parts, `&&` `||` `??` (the right operand only when
  it is reached), the conditional, `new` arguments, spread arguments, `switch` discriminant and case tests (a test runs only
  when the earlier ones have not matched), a `for-of` iterable, and `await` inside any of these.
* **Assignment as a value.** `x = e`, `o.k = e`, `o[k] = e`, and the compound forms read the target's object and key first
  and bind them, read the old value, then evaluate the right operand, then write (13.15.2). `o.k++`, `++o.k`, `o[k]--` give
  the old number (postfix) or the new one (prefix) after the write. `&&=` `||=` `??=` write only when the short circuit
  does not apply. A simple array or object destructuring assignment to locals sequences its initializer reads in order.
* **Optional chains** sequence their effects only; the short circuit of `?.` is not part of this capability.
* **Named refusals** (each has a negative case in `fixtures/eval-order`): `js.refused.host-iteration` (iterating a host
  value), `js.refused.destructuring-assignment` (a destructuring assignment whose target is a property),
  `js.refused.logical-assignment-target`, `js.refused.assignment-position` (an assignment target of another shape),
  `js.refused.compound-on-nullable`.
* Fixture `eval-order`: 65 functions, 133 cases, Node's answers recorded in `node.tsv`; every case agrees.

## Coverage aimed at large programs (WG-6752)

* **Calls of a function value that is neither a name nor a member** (`valueCallee?`, `callEff`): an immediately invoked
  function `(function () {...})()` or `(() => ...)()`, a call of what a call answers `f()()`, a function chosen by `?:`,
  `||` or `,`, under parentheses, `as` and `!`. The callee is evaluated first, then the arguments, and the value is called
  with `this` undefined (ECMA-262 13.3.6.1: the callee is not a Reference to a property; a module is strict code). A
  function written in place is exactly that closure; any other value is called through the host-capable invoker. A value
  that is not callable is refused at run time (`js.refused.not-callable`), and a callee that is a member under parentheses,
  `(o.f)()`, or an element access, `o[k]()`, is still refused (`js.refused.call-expression`). A function expression that
  reads `this` is a closure the translation refuses (`js.refused.closure-this`). Fixture `value-call`.
* **A class that implements a host interface** (`class R extends Body implements Response`): only the `extends` clause
  makes a base class, so an `implements` clause, which names a type and is erased, no longer makes the class a host
  subclass (`js.refused.host-subclass` stays for an `extends` of a host class). Fixture `implements-host`.
* **A shorthand property of a module binding** (`{ logger }` where `logger` is an import or a module constant,
  `JsTree.resolveShorthands`): the checker's symbol of the identifier is the property's own, so the value is resolved by
  lexical scope where that is certain: the file declares the name exactly once (property and member names do not count)
  and at module level, so every reference to the name in the file is that binding. A name the file declares more than
  once, or only in a nested scope, is found among the locals by name as before, or refused
  (`js.refused.shorthand-property-assignment`). Fixture `shorthand-module`.
* **Dangling definitions, by root** (telemetry): the span `js.settle.dangling-roots` of a `js-census --telemetry` run names
  the definitions missing from the program that take rows down, with the number of rows each takes down
  (`danglingRoots`). `js.refused.dangling-definition` is never a cause of its own: it propagates the refusal of the
  missing definition, which the census names on that construct's own row.
* **A class of another program of the ingest** (interim, until WG-6758 links the programs): an ingest exports each
  program's own files, so a name imported from a project source file that another program exports (import target
  `E<file>`, `Tree.otherProgOf`), or a symbol whose declaration is in such a file (`ORIGIN file/<name>`, not a `.d.ts`),
  names code this program cannot translate (`fromOtherProgram`). A class whose base, or an ancestor's, is one is refused
  as `js.refused.base-in-other-program` (was `js.refused.class-extends`); `instanceof` and `new` of one as
  `js.refused.class-in-other-program` (were `js.refused.instance-of` and `js.refused.new-expression`). Only the name of
  the refusal changes.
* **A function declared in a function body that captures bindings around it** (`JsTree.closureFnDecls`): a function
  declaration that is a statement of a function body and uses a variable or parameter of a function around it (or
  another such declaration) is a closure over them, made when its declaration statement runs and bound to its name; a
  captured binding that is rebound is a cell, as for any closure. This is exact only when the hoisting of the declaration
  (ECMA-262 FunctionDeclarationInstantiation) cannot be observed: every reference to the name comes after the
  declaration, every binding it captures is declared before it, it does not refer to itself, and it is neither a
  generator nor async. Any other function declaration in a body is a function construct of its own, as before, and a
  capture there stays refused by name (`js.refused.module-mutation`, `js.refused.free-identifier`, ...). Fixture
  `closure-function` (its last case is the negative one).
* **`Promise.resolve(v)`** (`js.heap.promiseResolve`, in a function that threads the heap): a promise is answered as it
  is, a primitive is fulfilled, and an object is read for `then` through the invoker (synchronously, as the resolve
  function does): without one it is fulfilled with the object, with one it would be adopted through a promise job, which
  the model does not run (`js.refused.promise-thenable` at run time). A value-model object or a host handle is refused
  (`js.refused.promise-resolve-value`), and so is `Promise.resolve` where the heap is not threaded
  (`js.refused.promise-resolve`). The identity of promises is not modelled: `===` on them stays
  `js.refused.object-identity`. Fixture `promise-resolve` (its last case is the negative one).
