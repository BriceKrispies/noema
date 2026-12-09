# Adversarial round 1b: expected refusals and mistranslations

Expected outcome for each exported function, derived by reading `plugins/typescript/TypeScriptPlugin/JsTranslate.lean`
(and `JsLibStd.lean` for the runtime refusals). Nothing here was run; the coordinator's `scripts/ts-coverage.sh` run
is the check. Line numbers are in `JsTranslate.lean` unless a file is named. Confidence is `high` when the refusal
is a direct `refuse` on the construct, `medium` when it depends on the order in which the translator visits
sub-expressions, and `low` when the outcome is a guess from the dispatch shape.

Shorthand: `translated` = expected to be translated (agreement should pass); `mistranslated` = expected to be
translated but to give a wrong value.

## src/classes.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `privateFieldCounter` | private `#field`, `#method` | `js.refused.new-expression` at `new PrivateCounter()` | 934-936 | high |
| `staticBlockTable` | static field and static block | `js.refused.module-binding` at `SquareTable.table` (class identifier is not a function or variable) | 562-563 | medium |
| `accessorRoundTrip` | get/set accessors | `js.refused.new-expression` at `new Temperature(0)` | 934-936 | high |
| `abstractShapeDoubled` | abstract class, subclasses | `js.refused.new-expression` in the conditional | 934-936 | high |
| `superCallChain` | `super.chain()` calls | `js.refused.new-expression` at `new Leaf()` / `new Mid()` | 934-936 | high |
| `parameterPropertyPoint` | parameter properties | `js.refused.new-expression` at `new Point(x, y)` | 934-936 | high |
| `genericBoxMap` | generic class and generic method | `js.refused.new-expression` at `new Box(n)` | 934-936 | high |

## src/objects.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `aliasWriteThrough` | aliasing, property write through an alias | `js.refused.property-write` at `alias.count = ...` | 1412-1419 | medium |
| `identityComparison` | `===` on distinct arrays | translated by the strict-equality rule, then runtime `js.refused.object-identity` | `JsTranslate.lean` 599-600; `JsLibStd.lean` 16 and 366 | medium |
| `frozenWriteRejected` | `Object.freeze` | `js.refused.free-identifier` at ambient `Object` | 562-568 | medium |
| `doubleValues` | `Object.entries`, `Object.fromEntries`, destructured arrow parameter | `js.refused.free-identifier` at `Object`; the destructured parameter would be `js.refused.parameter-shape` | 562-568; 958-960 | medium |
| `objectKeysSorted` | `Object.keys`, default `sort()` | `js.refused.free-identifier` at `Object`; `.sort()` would be `js.refused.method-sort` | 562-568; 1159-1160 | medium |
| `objectAssignMerge` | `Object.assign` | `js.refused.free-identifier` at `Object` | 562-568 | medium |

Documentation gap: the module header (lines 25-26) names `js.refused.alias-mutation`, but no such string appears in
any `.lean` file under `plugins/typescript`. The refusals that exist are `js.refused.property-write` and
`js.refused.object-identity`.

## src/functions.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `composeMapped` | higher-order function returning a function | `js.refused.function-value` at the arrow-valued `const compose` | 705 | medium |
| `closureMutableCapture` | closure over mutable `let n` | `js.refused.function-value` at `const next = () => ...`; `js.refused.closure-captures-mutable` (952) would apply only to a callback passed to an array method | 705; 952 | medium |
| `makeAdders` | closure factory | `js.refused.function-value` for the arrow whose body is an arrow | 705 | medium |
| `generatorYieldStar` | `function*`, `yield*`, nested declaration | `js.refused.function-declaration` for the nested `function* twice`; top-level `range` would be `js.refused.generator` | 1374 (todoOf); 1708 | medium |
| `customIterableStrings` | `[Symbol.iterator]` computed method | `js.refused.computed-property-name` | 859 (also 247-248) | high |
| `iteratorEarlyExit` | iterator `return()`, `break` out of for-of | `js.refused.computed-property-name` | 859 | high |
| `generatorReturnValue` | generator, manual `next()` | `js.refused.generator` | 1708 | high |
| `formatPadded` | overloads | `js.refused.overload` if the export key resolves to a body-less signature; otherwise translated (`typeof`, `padStart` at 1115-1119) | 1714 | low |
| `sumWithBase` | default parameter, rest parameter | `js.refused.parameter-shape` for `base = 10`, then `js.refused.rest-parameter` for `...rest` | 1669-1670 (or 1701); 1666 | medium |

## src/symbols_bigint.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `symbolKeyedRecord` | `Symbol("hidden")`, symbol-keyed write | `js.refused.builtin-symbol` at the `Symbol(...)` call | 1064 | high |
| `symbolRegistry` | `Symbol.for`, `Symbol(...)` | `js.refused.free-identifier` at ambient `Symbol` (first reached); `builtin-symbol` at 1064 for the call | 562-568; 1064 | medium |
| `bigintFactorial` | BigInt literal `1n`, `BigInt(n)`, `*=`, `++` on BigInt | `js.refused.big-int-literal` (via `todoOf` on the expression kind) | 707 | high |
| `bigintBoundary` | `BigInt(...)` conversion | `js.refused.builtin-big-int` | 1064 | high |
| `bigintMaskByte` | BigInt bitwise `&` and literal `0xffn` | `js.refused.builtin-big-int` or `js.refused.big-int-literal`, whichever is visited first; `&` would be `js.refused.binary-operator` | 1064; 707; 617 | medium |

## src/ts_features.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `numericEnumReverse` | numeric enum, reverse mapping `Level[n]` | translated: the enum element access builds both name-to-value and value-to-name entries | 815-834 | medium (mistranslation check) |
| `stringEnumCode` | string enum member | `js.refused.enum-initializer` when `Color.Red` is read | 295-297 via 776-779 | high |
| `constEnumMask` | const enum with `1 << 0` initializers, `&`, `\|` | `js.refused.enum-initializer` (initializer is not a numeric literal) | 295-297 | high |
| `Stats.twice` | merged `export namespace Stats`, `Stats.scale` read | key resolves (namespace keys handled at 51-55); the read of `Stats.scale` is `js.refused.module-binding` | 51-55; 562-563 | medium |
| `maxId` | generic with constraint, for-of over `T[]` | translated | - | low |
| `satisfiesLookup` | `satisfies` on a module-level const | `js.refused.module-binding` for `weights`, or translated as a module constant through `translateConst`; the code does not settle which | 562-563; `translateConst` (line 28 area) | low |

## src/builtins.ts

| Function | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|
| `reduceSum` | `Array.prototype.reduce` | `js.refused.method-reduce` | 1159-1160 | high |
| `flatOneLevel` | `Array.prototype.flat` | not refused: `flat` is not in the explicit list, so the fallback treats it as a host call (`markHost`, `hostCall`) when the function is not a callback. **mistranslated** | 1161-1170 | medium |
| `flatMapPairs` | `Array.prototype.flatMap` with arrow | `js.refused.function-value` for the arrow argument (the fallback translates its arguments) | 705; 1161-1170 | medium |
| `sortDescending` | `sort` with comparator | `js.refused.method-sort` | 1159-1160 | high |
| `spliceRemoveMiddle` | `[...xs]` spread, `splice` | `js.refused.spread-element` | 900 | high |
| `lastEven` | `findLast` with arrow (reached through `as unknown as`) | `js.refused.function-value` for the arrow; without the arrow it would fall to the host-call path | 705; 1161-1170 | medium |
| `mapKeyNormalisation` | `new Map` | `js.refused.new-expression` (only `Set` and `Error` are constructed) | 934-936 | high |
| `setDedupeOrder` | `new Set(xs)` then `s.add` | `new Set` is translated (919-922); `s.add(NaN)` is `js.refused.method-add` | 919-922; 1159-1160 | high |
| `jsonStringifyDoubled` | `JSON.stringify` with replacer | `js.refused.free-identifier` at ambient `JSON` | 562-568 | medium |
| `jsonParseDropOdd` | `JSON.parse` with reviver | `js.refused.free-identifier` at ambient `JSON` | 562-568 | medium |
| `mathRoundingFamily` | `Math.floor`, `ceil`, `round`, `trunc` | translated | 1081-1084 | medium |
| `mathMaxSpread` | `Math.max(...xs)` | `js.refused.spread-element` for the spread argument | 707 (todoOf); 900 | medium |
| `numberPredicates` | `Number.isInteger`, `Number.isFinite`, global `isNaN` | translated | 1052, 1100-1104 | medium |
| `numberConstantTable` | `Number.*` constants; `table[k] ?? 0` | `js.refused.binary-operator` for `??` | 617 | high |
| `padZeroNegative` | `String(n).padStart(5, "0")` | translated | 1043-1044, 1115-1119 | high |
| `csvTrimmedFields` | `trim`, `split` | translated | 1129-1130 | high |
| `utf16Length` | `.length` on a string | translated (`js.lib.ofIntLen`) | propExpr, 752-800 (`length` branch) | high |

## Summary

* 50 exported functions, 218 cases, every function has at least 4 cases including the edge values (NaN, -0,
  Infinity, empty strings, non-ASCII, surrogate pairs, missing or null arguments).
* The refusal names expected per function are in the tables above. The most frequent are
  `js.refused.new-expression` (every class-based function, `Map`), `js.refused.free-identifier` (`Object`, `JSON`,
  `Symbol` as values), `js.refused.function-value` (arrows returned or bound to a local), and
  `js.refused.builtin-symbol` / `js.refused.builtin-big-int`.
* Expected to translate: `mathRoundingFamily`, `numberPredicates`, `padZeroNegative`, `csvTrimmedFields`,
  `utf16Length`, `numericEnumReverse`, `maxId`.
* Expected mistranslation: `flatOneLevel` (`flat()` falls to the host-call path). `findLast` has the same fallback
  when it has no arrow.
