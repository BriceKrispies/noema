# r2-a: wrong-answer probes over constructs that translate

Round 2a of the adversarial track (WG-6617, task WG-6626). Each function is built only from constructs that the
translator already handles (the TRANSLATED list of the coordinator's round-1 runs), and each probes one IEEE edge, one
coercion edge, or one combination of them. The question is not whether Noema refuses (a refusal is recorded as such)
but whether a translated function answers differently from Node.

How to read the table:

* **Edge** is what the function's cases push to.
* **Rule** names the translator path it stresses (names in `plugins/typescript/TypeScriptPlugin/`: `JsTranslate.lean`
  for expression and statement lowering, `JsLib.lean`, `JsLibStd.lean`, `JsStrings.lean`, `JsArrays.lean`,
  `JsCompare.lean`).
* **Predict** is the outcome the code reading predicts: `agree` (translates and matches Node), `WRONG?` (a suspected
  wrong answer, the most valuable kind to confirm), `refuse` (a named refusal is expected on some cases; the cases
  that refuse are the fractional, out-of-domain or empty-reduce ones noted in the row).

The predictions are a reading, not a run. The coordinator's `scripts/ts-coverage.sh` run against this directory and
the Node answers in `node.tsv` are the measurement.

## Suspected wrong answers (read from the translator, to be confirmed)

1. **Enum folding drops the sign of zero.** `enumExpr` folds integers and `bitsOfInt` (JsTranslate.lean) gives `0` for
   the integer zero, so a member written `-0` (or `0 * -1`, or `-0 + 0 * -1` through a chain) becomes `+0`. Node keeps
   `-0`, so `1 / NegZero.A` is `-Infinity` in Node and `Infinity` in Noema. Functions: `enumNegZero`,
   `enumNegZeroInverse`, `enumZeroTimesNegOne`, `enumChainNegZero`.
2. **Enum folding of literals above 2^53.** `enumExpr` reads a `NumericLiteral` as an exact integer and checks only the
   result against 2^53. Node rounds the literal to binary64 first (9007199254740993 is 9007199254740992), so
   `9007199254740993 - 1` is 9007199254740991 in Node and 9007199254740992 in Noema, and `9007199254740993 - 2` is
   9007199254740990 in Node and 9007199254740991 in Noema. Functions: `enumBigMinusOne`, `enumBigMinusTwo`.

## Table

### numbers.ts (Math, `%`, `*`, `/`, `Number.*`, literals)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `roundHalf` | half-way values: -0.5 gives -0, 2.5 gives 3, -2.5 gives -2, 0.49999999999999994, NaN, infinities, 2^52+1 | `roundBody` (JsLib.lean) via `Math.round` dispatch | agree |
| `floorCeilTrunc` | sign of zero of floor, ceil and trunc on -0.5, -0, subnormals, 2^53, infinities | `floorBody`, `ceilBody`, `truncDef` | agree |
| `minWithEmpty` | `Math.min()` (no arguments) as an operand: +Infinity, and -0 against it | `"min", []` dispatch, `mathMin` | agree |
| `maxWithEmpty` | `Math.max()` (no arguments) as an operand: -Infinity | `"max", []` dispatch, `mathMax` | agree |
| `minZeroOrder` | Math.min of zeros of different sign; NaN and -0 | `mathMin` sign rule (`1/x < 0`) | agree |
| `maxZeroOrder` | Math.max of zeros of different sign | `mathMax` sign rule | agree |
| `minThreeNaN` | three-argument Math.min with NaN in each position, -0 before +0 | left fold of `libApp2 js.lib.min` | agree |
| `minOfMax` | Math.min of a Math.max result against 0, with -0 and NaN | nested Math calls, `numArg` | agree |
| `absSignedZero` | Math.abs of -0 and -Infinity | `fAbs` | agree |
| `sqrtSignedZero` | sqrt(-0) is -0, sqrt of negatives is NaN | `fUn .sqrt` | agree |
| `remainderZeroSign` | `a % 2` where the result is a zero of the dividend's sign (-4 and -0) | `js.lib.fmod` (`fmodDef`) | agree |
| `remainderInfinite` | `%` with infinite dividend or divisor, zero divisor, -0 dividend | `fmodDef` early exits | agree |
| `remainderLarge` | `%` of 1e308, 5e-324 and 2^53 by 3 (one integer remainder of the significands) | `fmodAbs`, `fracMant`, `fracExp`, `pow2Int` | agree (exact by construction) |
| `negateString` | unary minus of "0", "", "  " and "Infinity" through `any` (ToNumber of a string) | unary minus on `.val`, `strToNum` | agree; "abc" and "\u00a0" agree as NaN and 0 |
| `timesMinusOneString` | `"0" * -1` and `"" * -1` give -0 | `binary` arith with `toNum` of `.val` | agree |
| `isIntegerNum` | Number.isInteger on -0 (true), infinities and NaN (false), 5e-324 (false) | `isIntegerV`, `isIntegerNum` | agree |
| `isIntegerString` | Number.isInteger of a numeric string is false (no coercion) | `isIntegerV` else-branch | agree |
| `safeAddBoundary` | `MAX_SAFE_INTEGER + n` rounding at 2^53 compared with one more addition | `Number.MAX_SAFE_INTEGER` constant, float add | agree |
| `twoFiftyThreeRound` | `(2^53 + n) - 2^53` with odd n loses the 1 | float add and subtract, literal 9007199254740992 | agree |
| `bigLiteralRemainder` | literal 9007199254740993 (= 2^53 after rounding) as a `%` dividend | `NumericLiteral` as an `f64` constant (`decimalBits`) | agree (control: the literal itself, not a fold) |
| `bigLiteralSum` | the same literal as an addend, including +Infinity and NaN | float add of a literal | agree |
| `infinityProducts` | `x * Infinity + x / -Infinity`: NaN for zeros, Infinity for others | `Number.POSITIVE_INFINITY`, `Number.NEGATIVE_INFINITY` | agree |
| `zeroTimesInfinity` | 0 times Infinity is NaN; -0 times a positive keeps -0; 5e-324 times 0.5 | float mul | agree |
| `quotientSignedZero` | 0/0, -0/1, 1/-0, 0/-Infinity: signs of zero quotients | float div | agree |
| `nanConstantCompare` | `x !== x` and `Number.NaN === x`: only NaN is true | `fUno`, `Number.NaN` constant, `fCmp eq` | agree |
| `circleSquare` | `Math.PI * r * r` with r = -0, infinities, NaN | `Math.PI` constant, float mul | agree |

### enums.ts (constant folding in `enumExpr`, member access in `propExpr`)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `enumNegZero` | member `-0` returns negative zero | `enumExpr` `PrefixUnaryExpression` `-`, `bitsOfInt 0` | WRONG? (suspected 1) |
| `enumNegZeroInverse` | `1 / NegZero.A` is -Infinity | same, then `fBin .div` | WRONG? (suspected 1) |
| `enumBigMinusOne` | literal above 2^53 minus 1 | `enumExpr` `NumericLiteral` exact `Int`, `BinaryExpression` | WRONG? (suspected 2) |
| `enumBigMinusTwo` | literal above 2^53 minus 2 | same | WRONG? (suspected 2) |
| `enumShiftWrap` | `1 << 32` is 1 (count modulo 32) | `intBinOp` `LessThanLessThanToken` | agree |
| `enumSignedShiftDown` | `-7 >> 1` is -4 (arithmetic) | `intBinOp` `GreaterThanGreaterThanToken` (`Int.fdiv`) | agree |
| `enumNegCountShift` | `5 >> -1` is 0 (count 31) | `intBinOp` count `toU32 b &&& 31` | agree |
| `enumUnsignedShift` | `-1 >>> 0` is 4294967295 | `intBinOp` `>>>` | agree |
| `enumUnsignedShiftHigh` | `-1 >>> 31` is 1 | `intBinOp` `>>>` | agree |
| `enumComplement` | `~2147483647` is -2147483648 | `PrefixUnaryExpression` `~`, `ofS32 (~~~ (toU32 i))` | agree |
| `enumComplementZero` | `~-1` is 0 | same | agree |
| `enumOverflowOr` | `2147483648 \| 0` wraps to -2147483648 | `intBinOp` `BarToken` | agree |
| `enumZeroTimesNegOne` | `0 * -1` is -0 | `intBinOp` `AsteriskToken` on `Int`, no sign of zero | WRONG? (suspected 1) |
| `enumChainNegZero` | `Chain.C = B * -1` with `B = A + 0`, `A = -0`: -0 | enum references (`Identifier` in `enumExpr`), `Int` arithmetic | WRONG? (suspected 1) |

### strings.ts (String methods, comparisons, templates, iteration)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `trimStartEdges` | U+FEFF, U+3000, U+2028 trimmed; U+0085, U+180E, U+200B kept; lone high surrogate kept | `trimStartStr`, `isWs` (JsStrings, JsLibStd) | agree |
| `trimEndEdges` | trailing white space and a trailing lone surrogate | `trimEndStr`, `trimEnd` | agree |
| `trimBothLength` | `trim()` then `.length` counts code units after trimming | `strTrim`, `ofIntLen` | agree |
| `repeatCount` | count 0, -0, 0.9, 2.9, NaN, -0.5 (ToIntegerOrInfinity), and a fraction on a surrogate pair | `strRepeat` | agree (count -1 is not used: refusal) |
| `repeatEmptyReceiver` | `"".repeat(n)` for 0, -0, 2.5, NaN, 0.99 | `strRepeat` empty-receiver branch | agree; -0.5 agrees; a negative count would refuse |
| `padWithFill` | padStart with a two-unit fill; NaN, -0 and fractional targets; fill on a surrogate receiver | `padStart`, `repeatTo` | agree |
| `padDefaultFill` | padStart with the default space fill | `padStart` with `strLitE " "` | agree |
| `codePointAtIndex` | code point at a high and a low surrogate, a pair at 1.9, -0, NaN, out of range | `codePointAtStr`, `cpWidth` | agree |
| `unitLength` | `.length` of a pair (2), a lone surrogate (1), and the empty string | `ofIntLen` | agree |
| `lessThanSurrogates` | U+D83D U+DE00 against U+FFFF: a code-unit order, not a code-point order | `ltV`, `strLt` (JsCompare) | agree |
| `lessEqualPrefix` | `<=` on proper prefixes, equal strings, and the empty string against NUL | `leV`, `strLtFrom` | agree |
| `greaterThanCodeUnits` | `>` swaps the operands of `ltV` on surrogate and BMP pairs | `cmp` with `swap` | agree |
| `startsWithEmpty` | the empty pattern, a longer pattern, and a split pair | `strStartsWith`, `matchAt` | agree |
| `endsWithOverlong` | a pattern longer than the string, the empty pattern | `strEndsWith` | agree |
| `includesEmpty` | `includes("")` is true even for the empty string | `strIncludes`, `indexFrom` | agree |
| `splitByUnits` | `split("")` gives one piece per unit (a pair becomes two lone surrogates); the empty string | `strSplit`, `splitUnitsFwd`, `arrJoin` | agree |
| `splitCount` | pieces of "" split by "" (0) and by "," (1), and trailing separators | `strSplit`, `splitFrom` | agree |
| `templateNumber` | `${x}` of -0 is "0", 2^52+1, 2^53, NaN, infinities; fractions refuse (`numToStr`) | `templateExpr`, `toStrOf .num`, `numToStr` | agree on the integral edges; fractional edges refuse |
| `templateNumberSum` | sum at the 2^53 boundary printed in a template; 0.1 + 0.2 refuses (fraction) | `templateExpr` over a float add | agree on integral cases; 0.1+0.2 refuses |
| `concatSignedZero` | `"" + x * 0` is "0" for negative zero and "NaN" for infinity times zero | `bytesConcat` with `numToStr` | agree |
| `templateNullish` | `${b}-${null}-${undefined}-${n * 0}`: boolean, null and undefined in a template | `toStrOf .bool`, `toStr` of `.val` | agree |
| `forOfSurrogatePairs` | a pair is one iteration, a lone high surrogate is one iteration | `forOfString`, `strCodePointsFrom`, `cpWidth` | agree |
| `forOfJoined` | a lone high surrogate followed by a space is its own code point | `cpWidth` lookahead | agree |
| `bumpStringValue` | `n++` on a string-valued `any`: "" is 1, "-0" is 1, "Infinity", "\u00a09\u00a0" is 10; "0x" and "1e2" refuse | postfix increment on `.val`, `strToNum` | agree; "0x" and "1e2" refuse by name |

### operators.ts (mixed `+`, `??` and `||`, `== null`, `===`, truthiness, `typeof`, unary `+`)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `plusDynamicMixed` | array literal with null, -0, undefined and an array element, joined with `+ ""` | `arrayLit`, `toStr` of arrays (`arrJoin`), `binary` PlusToken string branch | agree |
| `nullishKeepsZero` | `x ?? 7` keeps 0, -0 and NaN | `nullishDefault` (`??` branch of `expr`) | agree |
| `orReplacesZero` | `x \|\| 7` replaces 0, -0 and NaN | `logical` with `truthyVal` on `.num` | agree |
| `nullishKeepsEmpty` | `s ?? "dflt"` keeps "" and NUL | `nullishDefault` with `.str` | agree |
| `orReplacesEmpty` | `s \|\| "dflt"` replaces "" | `logical`, `truthyVal` on `.str` | agree |
| `looseNullEq` | `x == null` true for null and undefined only (not 0, -0, NaN, "", false, "null") | `binary` `EqualsEqualsToken` nullish branch, `isNullish` | agree |
| `looseNullNe` | `x != null` is the negation | same, `ExclamationEqualsToken` | agree |
| `sameNullishness` | `(a == null) === (b == null)` for undefined against null, 0 against null | nullish test on both sides, `boolEq` | agree |
| `strictZeroSign` | `===` on -0 and +0 is true; NaN is unequal to everything | `fCmp .eq` on `.num` shapes | agree |
| `strictMixedTypes` | `===` across types: "1" vs 1, null vs undefined, true vs 1 | `binary` `EqualsEqualsEqualsToken` shape mismatch (false), `seq` on `.val` | agree |
| `strictNaNSelf` | `x === x` is false only for NaN | `fCmp .eq` with the same operand | agree |
| `truthyDouble` | `!!x` on 0, -0, NaN, "", "0", " ", null, undefined | `truthyVal`, `truthyNum`, `!` | agree |
| `andKeepsFalsy` | `a && b` returns -0, NaN or 0 unchanged | `logical` `isAnd`, bound left operand | agree |
| `orPicksRight` | `a \|\| b` returns the right operand when a is NaN or -0 | `logical` `\|\|` | agree |
| `typeOfEdges` | `typeof` of null (object), NaN and -0 (number), "" (string), arrays (object) | `typeOfV`, `TypeOfExpression` | agree |
| `unaryPlusEdges` | `+x` on null (0), undefined (NaN), booleans, "", blanks, NBSP, "-0" (-0), "Infinity", "abc" | unary plus on `.val` (`toNumber`), `strToNum` | agree |
| `addBoolAny` | `true + b` for null (1), undefined (NaN), "2" ("true2"), "" ("true"), false (1) | `binary` PlusToken through `plusV` | agree |
| `plusTemplateMix` | untyped `+` a string: -0 is "0", NaN, null, true, an array with null | `binary` string branch, `toStr` | agree |

### patterns.ts (destructuring defaults, rest, spread, object spread)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `defaultOnlyUndefined` | object destructuring default applies to undefined only: null, NaN, -0, "" and false are kept | `bindElems` default branch (`js.refused`-free default), `valueCase` | agree |
| `arrayDefaultNull` | array destructuring default: null is kept, undefined takes 5 | `bindElems` with a default | agree |
| `defaultNaNSlot` | default on NaN and -0 elements is not taken | same, `.num` shape | agree |
| `restCount` | rest parameter with zero, one, three and an infinite argument count | `restSym`, rest parameter lowering | agree |
| `spreadTwice` | `[...xs, ...xs]` of [], [-0], [NaN, 1], [INF, -INF] | `arrSpread` / `restConcat` | agree |
| `spreadStringUnits` | `[...s]` of a pair, a lone surrogate and a BMP character | `strCodePoints`, `arrSpread` string branch | agree |
| `spreadOverride` | `{...base, a: v}` with v undefined keeps the key as undefined | `objectLit` `SpreadAssignment`, `recMerge`, `setProp` | agree |

### arrays.ts (reduce, flat, flatMap, Set, includes, join, map, filter)

| Function | Edge | Rule | Predict |
|---|---|---|---|
| `reduceNoInitSum` | one element is returned as is (-0 stays -0); [] refuses (`reduce-empty`, a TypeError in Node) | `arrReduce1` | agree; [] refuses by name |
| `reduceWithInitSum` | `0 + -0` is +0; infinities cancel to NaN; 0.1 + 0.2; 2^53 + 1 + 1 | `arrReduce`, float add | agree |
| `reduceConcatUnits` | concatenating two lone surrogates makes a pair; NFC against NFD | `arrReduce` with `bytesConcat` | agree |
| `reduceProductOne` | 1 times 0 times Infinity is NaN; a -0 element gives -0 | `arrReduce` with `fBin .mul` | agree |
| `flatOneLevel` | depth-1 flat: a nested array with null and undefined, a deeper array stays | `arrFlat1`, `flatAppend` | agree |
| `flatMapPairs` | `flatMap(x => [x, -x])` of -0 gives [-0, 0] | `arrFlatMap1`, `flatAppend` | agree |
| `flatMapScalars` | `flatMap(x => x)`: a string result is not spread, a nested array is spread once | `arrFlatMap1` with the scalar `flatAppend` branch | agree |
| `setSizeSameValueZero` | `new Set` of NaN, NaN is one; 0 and -0 are one; infinities | `setFrom`, `normZero`, `svz` | agree |
| `setHasSignedZero` | `has(-0)` on a set of 0 and `has(NaN)` on a set of NaN | `setHas`, `svz` | agree |
| `includesNaNZero` | `includes` finds NaN and matches -0 with 0 (SameValueZero) | `arrIncludes`, `svz` | agree |
| `joinNestedNulls` | join with nested arrays, null and undefined (empty), and -0 and NaN | `arrJoin`, `toStr` of nested arrays | agree |
| `mapWithIndexSum` | `map((x, i) => x + i)`: -0 at index 0 gives +0; NaN and infinity elements | `arrMap2` | agree |
| `filterFalsyEdges` | `filter(Boolean)` drops 0, -0, NaN, "", null, undefined; keeps "0", " " and false-free strings | `arrFilterTruthy`, `truthyVal` | agree |
| `filterPredicateNaN` | `filter(x => x)` drops NaN and -0 | `arrFilter1`, `truthyNum` | agree |

## Counts

* Functions: 102 (`numbers.ts` 25, `enums.ts` 14, `strings.ts` 24, `operators.ts` 18, `patterns.ts` 7, `arrays.ts` 14).
* Cases: see `cases.tsv`, generated by `python -I make_cases.py`; at least 6 per function.
* Expected refusals (not wrong answers): `reduceNoInitSum` on []; `repeatEmptyReceiver` and `repeatCount` only for
  negative counts beyond the listed ones; `templateNumber` and `templateNumberSum` on fractions (`numToStr` refuses a
  non-integer); `bumpStringValue` on "0x" and "1e2" (`strToNum` refuses those forms by name); `unaryPlusEdges` and
  `negateString` on text that is a number in a form the model does not read (none in the chosen cases).
