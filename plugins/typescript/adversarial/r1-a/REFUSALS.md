# r1-a: core-language constructs and the expected refusals

Expected outcome of each exported function under the JavaScript layer 3 translation
(`plugins/typescript/TypeScriptPlugin/JsTranslate.lean`, with the runtime models in `JsLib.lean` and
`JsLibStd.lean`). The coordinator's run of `scripts/ts-coverage.sh` (PROJECT set to this directory) is the
measurement; this table is the prediction it is checked against.

Confidence: **high** = the refusal arm was read directly; **medium** = follows from the dispatch but a branch was
not traced to the end; **low** = inferred from neighbouring code.

"Control" = expected to translate; included so the run shows the boundary of the construct.
Line numbers are from `JsTranslate.lean` unless a file is named. `~` marks a line read from context, not grepped.

## Per function

### src/operators.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 1 | `looseEquals` | `==` between unrelated types | refused `js.refused.loose-equality` | `binary`, line 615 | high |
| 2 | `sameArrayIdentity` | `===` on two arrays | translated to `js.lib.seq`; runtime `js.refused.object-identity` | `binary` (~609-614); `JsLibStd.lean` 366 | medium |
| 3 | `concatStringNumber` | `"s" + n` | translated; fraction -> runtime `js.refused.number-to-string` (integers agree) | `binary` PlusToken arm; `JsLibStd.lean` 161 | high |
| 4 | `concatArray` | `string + array` (ToPrimitive of an object) | runtime `js.refused.object-to-primitive` | `JsLibStd.lean` 351 | medium |
| 5 | `dynamicAdd` | `+` on any values | translated to `js.lib.plusV`; object operands -> `js.refused.object-to-primitive` | `binary` PlusToken arm | high |
| 6 | `remainderSigned` | `%` on negatives and fractions | control: translated to `js.lib.fmod` (exact) | `binary` PercentToken arm | high |
| 7 | `power` | `**` | refused `js.refused.binary-operator` | `binary`, line 617 | high |
| 8 | `shiftLeft` | `<<` | refused `js.refused.binary-operator` | line 617 | high |
| 9 | `unsignedShift` | `>>>` | refused `js.refused.binary-operator` | line 617 | high |
| 10 | `bitwiseNot` | `~` | refused `js.refused.prefix-operator` | lines 669-671 | high |
| 11 | `unaryPlusString` | unary `+` on a string | translated to ToNumber; runtime `js.refused.string-to-number` for `"1.5"` and `"0x10"` | `PrefixUnaryExpression` arm (657-671); `JsLibStd.lean` 646-669 | medium |
| 12 | `postfixIncrement` | `i++` as a statement | refused `js.refused.increment` | line 1438 (statement); 662 (expression) | high |
| 13 | `nullishAssign` | `??=` | refused `js.refused.expression-statement` (not an `=` assignment) | line 1421 | medium |
| 14 | `commaOperator` | the comma operator with an assignment in its left operand | refused `js.refused.assignment`: operands are translated before the operator, and the parenthesised `c = c * 2` is refused at line 616 | line 616 | medium |
| 15 | `hasKey` | `in` | refused `js.refused.binary-operator` | line 617 | high |
| 16 | `isArrayInstance` | `instanceof` | refused `js.refused.free-identifier`: the right operand `Array` is translated first and is not a declared name | line 568 | medium |
| 17 | `deleteOwnKey` | `delete` as a statement | refused `js.refused.expression-statement` (a DeleteExpression is not a call, assignment or update) | line 1421 | medium |
| 18 | `typeName` | `typeof` | control: translated to `js.lib.typeOf` | `TypeOfExpression` arm (645-650) | high |
| 19 | `nullishDefault` | `??` on a string | control: translated (`??` branch of `BinaryExpression`) | `BinaryExpression` arm (672-685) | high |
| 20 | `isNaNBySelfInequality` | `!==` on numbers | control: translated (`fCmp` negated) | `binary`, `ExclamationEqualsEqualsToken` arm | high |
| 21 | `divideByZero` | `/` by zero | control: translated (`fBin .div`) | `binary`, `SlashToken` arm | high |
| 22 | `deepOptional` | `o?.a?.b` | control: translated by the optional branch of `propExpr` | `QuestionDotToken` at line 762 | medium |

### src/numbers.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 23 | `numberToText` | `String(x)` on a number | runtime `js.refused.number-to-string` for fractions and `1e21`; integers up to 2^53, NaN and Infinity agree | `"String"` arm of the ambient call; `JsLibStd.lean` 161 | high |
| 24 | `toFixedTwo` | `toFixed` | refused `js.refused.method-to-fixed` | `methodCall` refused-name list, 1156-1160 | high |
| 25 | `parseIntRadix` | `parseInt` | refused `js.refused.builtin-parse-int` | ambient-call fallthrough, line 1064 | high |
| 26 | `parseFloatText` | `parseFloat` | refused `js.refused.builtin-parse-float` | line 1064 | high |
| 27 | `numberFromText` | `Number(s)` on a string | translated to `js.lib.strToNum`; runtime `js.refused.string-to-number` for hex, exponent and 20-digit text | `"Number"` arm (~1045-1050); `JsLibStd.lean` 646-669 | medium |
| 28 | `isSafeInt` | `Number.isSafeInteger` | refused `js.refused.number-builtin` | line 1106 | high |
| 29 | `epsilon` | `Number.EPSILON` | refused `js.refused.number-constant` | line 795 | high |
| 30 | `mathPow` | `Math.pow` | refused `js.refused.math-builtin` | line 1097 | high |
| 31 | `maxOfArray` | spread argument `Math.max(...xs)` | refused `js.refused.spread-element` (the SpreadElement falls to `expr`'s default arm) | `expr` default arm, line 707 (via `methodCall`, ~1085-1090) | medium |
| 32 | `floorNegative` | `Math.floor` | control: translated | `methodCall` floor arm (~1080) | high |
| 33 | `utf16Length` | `.length` on a surrogate pair | control: translated (`js.lib.ofIntLen`); the answer is 2 | `propExpr` length arm (~790) | high |
| 34 | `firstCharCode` | `charCodeAt` | refused `js.refused.method-char-code-at` | line 1156-1160 | high |
| 35 | `firstCodePoint` | `codePointAt`, not in the refused list | **not refused by name**: the "any other method" arm makes it an opaque host call (`markHost`, `needsCheck`), so the case needs `host:` answers | lines 1161-1175 | medium-high |
| 36 | `fromCode` | `String.fromCharCode` | refused `js.refused.free-identifier`: `String` is translated as a receiver and is not declared | line 568 | medium |
| 37 | `literalForms` | `0x`, `0o`, `0b`, `1_000`, `1e3` | refused at the literal (`js.refused.literal-text` or `literal-range`), if the separator or a radix form is not read | `numberLit`, lines 202-206 | low |

### src/strings.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 38 | `lessThanStrings` | `<` on two strings | refused `js.refused.string-compare` | `binary`, line 577 | high |
| 39 | `templateWithFraction` | `` `v=${x}` `` with a fraction | runtime `js.refused.number-to-string` for `0.5`; `3` and `-0` agree | `templateExpr` (~720-735); `JsLibStd.lean` 161 | medium |
| 40 | `templateOfStrings` | template with string substitutions | control: translated | `templateExpr` | high |
| 41 | `taggedUser` | user-defined tag | refused `js.refused.tagged-template-expression` | `expr` default arm, line 707 | high |
| 42 | `stringRawNewline` | `String.raw` tag | refused `js.refused.tagged-template-expression` (same arm; the tag is not reached) | line 707 | high |
| 43 | `sliceSurrogatePair` | `slice` cutting a surrogate pair | control: translated to `js.lib.slice` over UTF-16 units; the result is a lone surrogate | `methodCall` slice arm (~1118-1121) | high |
| 44 | `substringLegacy` | `substring` | refused `js.refused.method-substring` | line 1156-1160 | high |
| 45 | `trimStartHost` | `trimStart`, not in the refused list | **not refused by name**: opaque host call (the "any other method" arm) | lines 1161-1175 | medium-high |
| 46 | `repeatHost` | `repeat`, not in the refused list | **not refused by name**: opaque host call | lines 1161-1175 | medium-high |
| 47 | `indexOfText` | `indexOf` | refused `js.refused.method-index-of` | line 1156-1160 | high |
| 48 | `replaceAllText` | `replaceAll` | refused `js.refused.method-replace-all` | line 1156-1160 | high |
| 49 | `orDefaultString` | `||` on a string value | runtime `js.refused.string-truthiness` for non-empty strings: the parameter is a `js.Value`, `truthy` on `.val` calls `truthyVal`, whose string arm fails | `truthy` lines 173-177; `JsLib.lean` 131 | medium-high |
| 50 | `ternaryString` | `?:` on a string value | runtime `js.refused.string-truthiness` (as 49) | `truthy` 173-177; `JsLib.lean` 131 | medium-high |
| 51 | `spreadString` | `[...s]` | runtime `js.refused.spread-source` (`arrSpread` of a string) | `arrayLit` spread arm, 893-903; `JsLibStd.lean` 603, 613 | medium |

### src/statements.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 52 | `doWhileCount` | `do`/`while` | refused `js.refused.do-statement` | statement default arm, line 1374 | high |
| 53 | `switchFallthrough` | `switch` with fallthrough | refused `js.refused.switch-statement` | line 1374 | high |
| 54 | `labelledBreak` | labelled `break` | refused `js.refused.labeled-statement` | line 1374 | high |
| 55 | `forInKeys` | `for`-`in` | refused `js.refused.for-in-statement` | line 1374 | high |
| 56 | `varBinding` | `var` | refused `js.refused.var-declaration` | line 1337 | high |
| 57 | `closuresOverLoopVariable` | arrow function passed to `push` | refused `js.refused.function-value` at the arrow (`expr` arm 705, or the argument checks at 1147/1154) | lines 705, 1147, 1154 | medium |
| 58 | `mutableCaptureInMap` | callback capturing a reassigned `let` | refused `js.refused.closure-captures-mutable` | line 952 | high |
| 59 | `tryFinallyReturn` | `finally` with `return` | refused `js.refused.try-shape` (three children) | `tryStmt`, line 1655 | high |
| 60 | `catchWithoutBinding` | `catch` without a binding | control: translated (the `[b]` arm) | line 1636 | high |
| 61 | `nestedRethrow` | nested `try`, `throw e` from a catch | control: translated | `tryStmt`; throw arm ~1369-1372 | medium |

### src/patterns.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 62 | `destructureNestedDefaults` | nested object pattern with defaults | control: translated; a `undefined` argument gives runtime `js.refused.property-of-nullish`, where JavaScript throws a TypeError | `bindElems` (~1240-1275); `JsLibStd.lean` 486 | medium |
| 63 | `objectRest` | rest in an object pattern | refused `js.refused.rest-pattern` | line 1246 | high |
| 64 | `arrayHole` | elision in an array pattern | refused `js.refused.binding-element` (an OmittedExpression has no children) | line 1254 | medium-high |
| 65 | `arrayRest` | rest in an array pattern | refused `js.refused.rest-pattern` | line 1246 | high |
| 66 | `defaultParam` | parameter with a default | control: translated (`withDefault`) | parameter handling (~1685-1695) | high |
| 67 | `restParam` | rest parameter | refused `js.refused.rest-parameter` | line 1666 | high |
| 68 | `objectSpreadLiteral` | spread in an object literal | refused `js.refused.spread-assignment` | line 882 | high |
| 69 | `getterLiteral` | getter in an object literal | refused `js.refused.get-accessor` (the member kind through `todoOf`) | line 883 | medium |
| 70 | `computedKeyLiteral` | computed property name | refused `js.refused.computed-property-name` | line 859 | high |
| 71 | `methodLiteral` | method in an object literal | refused `js.refused.method-declaration` | line 883 | medium-high |

### src/iteration.ts

| # | Export | Construct | Expected outcome | Location | Confidence |
|---|---|---|---|---|---|
| 72 | `forOfArray` | `for`-`of` over an array | control: translated | `forOfStmt` (1570-1615) | high |
| 73 | `forOfString` | `for`-`of` over a string | runtime `js.refused.not-an-array` (the array length check on a string) | `forOfStmt` (1570-1615); `JsLibStd.lean` 589 | medium |
| 74 | `handWrittenIterator` | object literal with a `next` method | refused `js.refused.method-declaration` | line 883 | medium-high |
| 75 | `classIterator` | class declared in a function | refused `js.refused.class-declaration` | statement default arm, line 1374 | high |
| 76 | `countUp` | generator function | refused `js.refused.generator` | `translateFnBody`, line 1708 | high |
| 77 | `symbolKey` | computed key `[Symbol.iterator]` | refused `js.refused.computed-property-name` | line 859; `memberKey` line 247 | high |

## Summary by refusal name

| Refusal (expected) | Functions |
|---|---|
| `js.refused.loose-equality` | 1 |
| `js.refused.binary-operator` | 7, 8, 9, 15 |
| `js.refused.prefix-operator` | 10 |
| `js.refused.increment` | 12 |
| `js.refused.expression-statement` | 13, 17 |
| `js.refused.assignment` | 14 |
| `js.refused.free-identifier` | 16, 36 |
| `js.refused.string-compare` | 38 |
| `js.refused.tagged-template-expression` | 41, 42 |
| `js.refused.method-*` (to-fixed, char-code-at, substring, index-of, replace-all) | 24, 34, 44, 47, 48 |
| `js.refused.builtin-*` (parse-int, parse-float) | 25, 26 |
| `js.refused.number-builtin` / `number-constant` / `math-builtin` | 28, 29, 30 |
| `js.refused.spread-element` | 31 |
| `js.refused.closure-captures-mutable` | 58 |
| `js.refused.function-value` | 57 |
| `js.refused.do-statement` / `switch-statement` / `labeled-statement` / `for-in-statement` / `class-declaration` | 52, 53, 54, 55, 75 |
| `js.refused.var-declaration` | 56 |
| `js.refused.try-shape` | 59 |
| `js.refused.rest-pattern` / `rest-parameter` | 63, 65, 67 |
| `js.refused.binding-element` | 64 |
| `js.refused.spread-assignment` | 68 |
| `js.refused.get-accessor` / `method-declaration` | 69, 71, 74 |
| `js.refused.computed-property-name` | 70, 77 |
| `js.refused.generator` | 76 |
| `js.refused.literal-text` / `literal-range` (low) | 37 |
| runtime: `js.refused.number-to-string` | 3, 23, 39 |
| runtime: `js.refused.string-to-number` | 11, 27 |
| runtime: `js.refused.object-to-primitive` | 4, 5 (objects) |
| runtime: `js.refused.object-identity` | 2 |
| runtime: `js.refused.string-truthiness` | 49, 50 |
| runtime: `js.refused.spread-source` | 51 |
| runtime: `js.refused.not-an-array` | 73 |
| runtime: `js.refused.property-of-nullish` | 62 (undefined argument) |
| opaque host call, not refused by name (mistranslation candidates) | 35, 45, 46 |

Controls expected to translate: 6, 18, 19, 20, 21, 22, 32, 33, 40, 43, 60, 61, 66, 72.

## Notes for the next round

- Functions 49 and 50 are the most consequential: any string tested for truthiness in a function parameter should
  fail at run time, and nothing in the refusal list names it.
- Functions 35, 45 and 46 are not refusals: an unmodelled string method becomes an opaque host call. A pure
  caller would refuse it as `js.refused.callback-effect`; a top-level export does not.
- Function 62 shows a refusal where JavaScript throws: the model has no TypeError for a property read on
  `undefined`.
