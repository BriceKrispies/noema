# r3-a: wrong answers in classes, heap objects, aliasing, accessors, inheritance and identity

Round 3 of the adversarial track (WG-6617), first project (WG-6630). The target is a function that Noema translates
but answers differently from Node: class initialisation order, accessors with side effects, super chains,
aliasing through parameters, arrays and records, identity after a move, property order and mixed-type comparisons.
Constructs still refused are not used: static fields and blocks, decorators, classes extending built-ins, function
values passed as arguments (except inline arrows to array methods), `delete`, `switch`, labels, computed keys,
loose equality. See REFUSALS.md.

Each row names the edge probed and the translator rule it stresses (`JsTranslate.lean` unless a file is named).
"Expected" is the translation outcome predicted from the dispatch; the coordinator's `scripts/ts-coverage.sh` run
is the measurement. `~` marks a prediction traced only in the simple form.

## src/classes.ts

| # | Export | Edge probed | Translator rule stressed | Expected |
|---|---|---|---|---|
| 1 | `fieldDefaultsThenCtor` | field initialisers, then a constructor body overwriting one field; parameter property read back | `ClassDeclaration` fields and `constructor` body order (`JsClasses`), parameter-property assignment | translated (`~`: initialiser versus parameter-property order) |
| 2 | `paramPropertyCopies` | mutable parameter property changed after construction; `swapped()` builds a new instance that leaves the original alone | `Parameter` property field, `new` inside a method, `PropertyAccessExpression` write | translated |
| 3 | `privateNameIsolation` | a method reads and writes `#secret` of another instance, so the private name is per class not per instance | `PrivateIdentifier` lookup `JsClasses.privateKey`, private write through a parameter | translated (`~`) |
| 4 | `staticMethodChain` | static methods calling each other through the class name, with an argument subtracted after | `#sm:` static method dispatch, `callExpr` on a class-qualified name | translated (`~`: static dispatch is traced only in the simple form) |
| 5 | `getterSideEffectOrder` | a getter with a side effect read in a loop as a statement, then read again inside an expression | getter invocation `callN` with heap threading, `#g:` member lookup, expression statement | translated (`~`) |
| 6 | `setterClampsValue` | a setter clamps, then a get-add-set round trip through the same accessor pair | `SetAccessor` and `GetAccessor` on one key, `Math.min`/`Math.max` | translated |
| 7 | `subclassFieldNotYetSet` | base constructor calls an overridden method before the subclass field initialiser runs (`extra` is undefined then) | `super` construction order, `new` of a subclass, `this` in an overridden method, `undefined` comparison | predicted to be a wrong answer if field initialisers are hoisted; `~` |
| 8 | `superGetterAccess` | `super.scaled` inside a getter reads the base getter with the subclass instance as `this` | `SuperKeyword` property access (`JsTranslate` line near `SuperKeyword` property path), accessor chain | translated (`~`) |
| 9 | `instanceOfChain` | `instanceof` across a three-level chain in both directions and for a base-type value, with a conditional operand | `InstanceOfKeyword` (`instanceOfE`, `js.heap.instanceOf`), conditional with boolean arms | translated |
| 10 | `setterOnlyShadowsGetter` | a subclass accessor with only a setter hides the inherited getter, so the read is `undefined` | accessor lookup `findMember` by kind (`getter` versus `setter`), `typeof` of an absent property | predicted wrong if the inherited getter is found; `~` |
| 11 | `chainingReturnsThis` | a method declared `: this` returns the instance; three calls chained on a fresh object | method return of `this`, `ThisKeyword` value, `+=` on a field | translated (`~`) |
| 12 | `freshFieldPerInstance` | a field initialised with an array literal gives each instance its own array | field initialiser evaluated per construction, `heap` identity of fields | translated |

## src/heap.ts

| # | Export | Edge probed | Translator rule stressed | Expected |
|---|---|---|---|---|
| 13 | `aliasThroughParamMutation` | helper pushes through a parameter; the caller's name and a second alias see the same array, including empty input | array identity across a call (`needsHeapAlias`), `push` as a statement, `length` read after mutation | translated (`~`) |
| 14 | `returnedObjectIdentity` | two calls of a factory give distinct objects; a copy of a name is the same object | object literal per call (`heap`), `===` on objects (`identityComparison`) | translated |
| 15 | `arrayOfObjectsMutation` | objects built in a loop, mutated in a `for-of`, then the first element changed; `n = 0` guarded | `forOfStmt` over an array of heap objects, `cells[0].k` write, `map` with an inline arrow | translated (`~`) |
| 16 | `nestedRecordWrite` | a write through a name bound to the inner record; a shallow spread shares the inner record but not the top record | nested property write (`setProp`), spread copy of a record (`spreadCopyIndependent`), identity of a nested value | translated (`~`: spread of a nested heap value) |
| 17 | `sameRowPushedRepeatedly` | the same object pushed on every iteration and mutated between pushes, so every entry shows the final value | heap object stored by reference in an array inside a loop, `map` reading a property | translated (`~`) |
| 18 | `identityThroughHolder` | an object stored in a record field is the same object as the name it came from | object as a record field value (`heap`), `===` between a field and a name | translated |
| 19 | `sharedArrayTwoRecords` | one array held by two records, pushed through one, reassigned through the other with `concat` | array in a record field, `concat` producing a new array, `push` through a field | translated (`~`) |
| 20 | `sliceCopiesIndependent` | `slice()` in a loop gives snapshots; a later write to a copy does not reach the source | `slice` (copy), element write on a copy, `push` in a loop | translated |
| 21 | `objectIdentityInArrayAfterWrite` | `includes` on objects after an in-place write; `slice` shares its elements | `includes` on objects (`includesSameValueZero` on heap values), `slice` sharing elements, nested write | predicted wrong if `slice` copies elements; `~` |
| 22 | `recordOfArrayPush` | an array inside a record pushed through an alias and through the record; the count field is set after | array in record, `push` through alias, assignment of `length` to a record field | translated |
| 23 | `reverseCallerArray` | `reverse` mutates the caller's array in place; the same array is returned | `reverse` in `mutators`, returning a parameter array | translated (`~`) |
| 24 | `spliceAliasedArray` | `splice` through a second name removes an element; the removed array is a new array | `splice` in `mutators`, `removed[0]` guarded by length | translated (`~`) |
| 25 | `sortObjectsByKey` | objects sorted by a key with an inline comparator; equal keys keep input order (stable sort) | `sort` in `mutators`, inline arrow to an array method, object array stability | translated (`~`: sort stability) |
| 26 | `nestedArrayRowAlias` | a row taken from a grid is the row in the grid; a row put back is shared again; `slice` copies a row | arrays of arrays (`number[][]`), element write through a row alias, identity of a nested array | translated (`~`) |

## src/props.ts

| # | Export | Edge probed | Translator rule stressed | Expected |
|---|---|---|---|---|
| 27 | `keysFromStrings` | keys written from strings: `"1"`, `"2"` before word keys, `"01"`, `"+1"`, `"1.0"`, `"-0"` stay in insertion order | dynamic string-key write (`js.heap.put`), `ownKeys` ordering (`idxKeys` for canonical indices only) | translated (`~`: canonical-index test) |
| 28 | `dynamicKeyOverwrite` | a key written twice through a variable keeps its first position; the later value wins | `js.heap.set` on an existing key, property insertion order | translated |
| 29 | `literalAndDynamicKeys` | literal `"10"` (integer-like) then `zed`, then dynamic and quoted writes of `"2"` | literal integer-like keys (quoted form), key order with dynamic writes | translated (`~`) |
| 30 | `occurrenceCounts` | counts per name in a record read with `undefined` check; order is first appearance | absent-key read (undefined value), `===` against `undefined`, record write in a loop | translated (`~`: absent-key read) |

## src/compare.ts

| # | Export | Edge probed | Translator rule stressed | Expected |
|---|---|---|---|---|
| 31 | `objectRelationalWithNumber` | an object against a number in `<`, `>`, `>=`: ToPrimitive gives NaN, so all false | relational operator with an object operand (`binary` `LessThanToken`), `any` local | predicted wrong if objects go through the number path; `~` |
| 32 | `arrayRelational` | an empty array is 0 and a one-element array is its text, in relations | relational with array operands, ToNumber of arrays | predicted wrong if arrays convert as numbers; `~` |
| 33 | `stringVsNumberRelational` | a string against a number converts the string (`"10" < 9` false); string against string compares text | mixed string/number relational (`mixedComparison`), `any` local | translated (`~`) |
| 34 | `nullRelational` | `null >= 0` holds and `null > 0` does not; `-0` as input | `null` in a relational operator (`nullKeepsFalsy`-style), `-0` comparison | predicted wrong if `null` is treated as an absent number; `~` |
| 35 | `booleanArithmeticAny` | booleans in `+` convert to 1 and 0 when typed `any` | `binary` `PlusToken` on `any`, boolean to number conversion | predicted wrong if `+` on booleans stays boolean; `~` |
| 36 | `arrayPlusString` | an array in a string `+` joins its elements with commas | `+` with an array operand and a string (`ToPrimitive` then `ToString`) | predicted wrong if the array is printed as an object; `~` |
| 37 | `objectTemplate` | a template literal of an object gives `[object Object]` | `TemplateExpression` span of a heap value (`templateNullish`), `ToString` of an object | predicted wrong if objects are printed by their contents; `~` |
| 38 | `arrayTemplate` | a template literal of an array joins the elements with commas, with `-0` printed as `0` | `TemplateExpression` of an array, `ToString` of numbers in arrays | translated (`~`) |
| 39 | `objectStrictWithAny` | two equal-content objects compare unequal under `===`, and `!==` holds | `===` on heap values typed `any` (`identityComparison`), `!==` | translated |
| 40 | `undefinedRelational` | `undefined` against a number is NaN in relations, so `>=` is also false | `undefined` literal in a relational operator, `any` local | predicted wrong if `undefined >= x` is true; `~` |
| 41 | `objectIsSignedZero` | `Object.is` tells `-0` from `0` and `NaN` from `NaN` (`0 * x` is `-0` for negative `x`) | `Object.is` (`js.heap` operands path), numeric signed zero | translated (`~`) |
| 42 | `includesNaNAndZero` | `includes` is SameValueZero: `NaN` found, `0` finds `-0` | `includes` on numbers (`includesSameValueZero`), `NaN` from `0 / 0` | translated |
