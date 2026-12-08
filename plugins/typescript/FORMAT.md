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
`undef`, `null`, `bool:0`, `bool:1`, `num:<16 hex digits of the binary64 bits>`, `str:<4 hex digits per UTF-16 unit>`.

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

Every refusal is named `js.refused.<name>` and is counted by the census (`noema-ts js-census`). The owner-level
refusals are permanent by decision; all others are outside the increment and are the next coverage work. The census
counts a node-level name for every node of the program whose kind the translation does not cover; the construct
counts (`STOP`, `REFUSED`) are the first refusal of each top-level function or class.

| name | reason |
|---|---|
| `js.refused.property-access-expression` | calls and member access: calls to unit functions, builtins beyond the Math models, and method calls (not yet translated) |
| `js.refused.call-expression` | calls and member access: calls to unit functions, builtins beyond the Math models, and method calls (not yet translated) |
| `js.refused.parameter` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.binary-expression` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.variable-declaration` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.expression-statement` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.block` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.variable-declaration-list` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.variable-statement` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.export-keyword` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.property-assignment` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.template-span` | template literals: string building beyond literal strings (not yet translated) |
| `js.refused.import-specifier` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.function-declaration` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.return-statement` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.arrow-function` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.import-declaration` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.import-clause` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.named-imports` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.object-literal-expression` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.template-expression` | template literals: string building beyond literal strings (not yet translated) |
| `js.refused.void-keyword` | operators beyond the typed subset (not yet translated) |
| `js.refused.await-expression` | async: CPS of the synthesis (not yet in the kernel translation) |
| `js.refused.new-expression` | calls and member access: calls to unit functions, builtins beyond the Math models, and method calls (not yet translated) |
| `js.refused.conditional-expression` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.parenthesized-expression` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.if-statement` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.prefix-unary-expression` | operators beyond the typed subset (not yet translated) |
| `js.refused.shorthand-property-assignment` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.element-access-expression` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.array-literal-expression` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.method-declaration` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.try-statement` | completions: exceptions as completions (not yet translated) |
| `js.refused.catch-clause` | completions: exceptions as completions (not yet translated) |
| `js.refused.computed-property-name` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.class-declaration` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.property-declaration` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.binding-element` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.this-keyword` | calls and member access: calls to unit functions, builtins beyond the Math models, and method calls (not yet translated) |
| `js.refused.void-expression` | operators beyond the typed subset (not yet translated) |
| `js.refused.constructor` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.heritage-clause` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.spread-element` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.enum-member` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.module-block` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.module-declaration` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.tagged-template-expression` | template literals: string building beyond literal strings (not yet translated) |
| `js.refused.instance-of-keyword` | operators beyond the typed subset (not yet translated) |
| `js.refused.date-parse` | owner-level: Date.parse of non-ISO text (decision of the synthesis) |
| `js.refused.regexp` | regular expressions: the regexp engine is not modelled |
| `js.refused.spread-assignment` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.throw-statement` | completions: exceptions as completions (not yet translated) |
| `js.refused.for-of-statement` | loops: need a recursive helper per loop (not yet translated) |
| `js.refused.host-subclass` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.import-keyword` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.parenthesized-type` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.array-binding-pattern` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.continue-statement` | loops: need a recursive helper per loop (not yet translated) |
| `js.refused.decorator` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.enum-declaration` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.for-statement` | loops: need a recursive helper per loop (not yet translated) |
| `js.refused.function-expression` | statements and expressions: a construct of the subset whose surrounding shape is not yet translated (not yet translated) |
| `js.refused.import-open` | owner-level: dynamic import of a computed specifier |
| `js.refused.object-binding-pattern` | records and arrays: object and array values beyond constant tables (not yet translated) |
| `js.refused.super-keyword` | calls and member access: calls to unit functions, builtins beyond the Math models, and method calls (not yet translated) |
| `js.refused.break-statement` | loops: need a recursive helper per loop (not yet translated) |
| `js.refused.export-declaration` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.in-keyword` | operators beyond the typed subset (not yet translated) |
| `js.refused.meta-property` | meta properties and void expressions (not yet translated) |
| `js.refused.named-exports` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.namespace-import` | modules: import and export forms beyond the checked-program export (not yet translated) |
| `js.refused.postfix-unary-expression` | operators beyond the typed subset (not yet translated) |
| `js.refused.set-accessor` | classes and decorators: class semantics, custom elements and decorators (not yet translated) |
| `js.refused.type-of-expression` | operators beyond the typed subset (not yet translated) |

Names the translation produces from its own rules (not all of them are node kinds):

| name | reason |
|---|---|
| `js.refused.eval` | owner-level: `eval` (dynamic code) |
| `js.refused.function-ctor` | owner-level: the `Function` constructor (dynamic code) |
| `js.refused.with` | owner-level: `with` statement (dynamic scope) |
| `js.refused.locale` | owner-level: `Intl` and locale-dependent calls |
| `js.refused.gc-observable` | owner-level: `WeakRef` and `FinalizationRegistry` (observable collection) |
| `js.refused.shared-memory` | owner-level: `SharedArrayBuffer` and `Atomics` |
| `js.refused.generator` | generator functions (not yet translated) |
| `js.refused.async` | async functions: CPS (not yet translated; the synthesis's rule) |
| `js.refused.string-to-number` | `ToNumber` of a string: a runtime refusal in the reference definitions |
| `js.refused.string-truthiness` | `ToBoolean` of a string: a runtime refusal in the reference definitions |
| `js.refused.loose-equality` | `==` and `!=` (coercion rules not yet modelled) |
| `js.refused.strict-equality-value` | `===` and `!==` on values beyond numbers and booleans |
| `js.refused.string-compare` | string comparison (not yet modelled) |
| `js.refused.string-key-lookup` | string-keyed lookup in a constant table (not yet modelled) |
| `js.refused.plus-mixed` | `+` mixing a string and a number (not yet modelled) |
| `js.refused.remainder` | `%` (`fmod` is a primitive-as-data candidate; not yet translated) |
| `js.refused.increment` | `++` and `--` on values beyond the subset (not yet translated) |
| `js.refused.prefix-operator` | prefix operators beyond `-`, `+`, `!` (not yet translated) |
| `js.refused.assignment` | assignment expressions (not yet translated) |
| `js.refused.destructuring` | destructuring declarations (not yet translated) |
| `js.refused.uninitialized` | declarations without an initializer (not yet translated) |
| `js.refused.declaration-shape` | declaration forms beyond the plain binding (not yet translated) |
| `js.refused.if-fallthrough` | `if` branches that fall through to the next statement (not yet translated) |
| `js.refused.if-shape` | `if` forms beyond the typed subset (not yet translated) |
| `js.refused.conditional-shape` | conditional expressions beyond the typed subset (not yet translated) |
| `js.refused.binary-shape` | binary expressions beyond the typed subset (not yet translated) |
| `js.refused.binary-operator` | binary operators beyond the typed subset (not yet translated) |
| `js.refused.empty-wrapper` | parenthesized or wrapper expression with no inner expression (malformed input) |
| `js.refused.literal-text` | literal text not present in the export (malformed input) |
| `js.refused.literal-range` | numeric literal outside the binary64 normal range (refused rather than rounded) |
| `js.refused.missing-node` | node id not present in the export (malformed input) |
| `js.refused.depth` | expression nesting beyond the fuel bound (the translation refuses rather than guesses) |
| `js.refused.overload` | function with no body (an overload signature) |
| `js.refused.object-key` | object key that is not a canonical index (not yet translated) |
| `js.refused.object-member` | object member that is not a property assignment (not yet translated) |
| `js.refused.table-value` | constant-table value that is not a numeric literal (not yet translated) |
| `js.refused.parameter-shape` | parameter with a default value, rest marker or pattern (not yet translated) |
| `js.refused.call-direct` | direct call to a translated function (calls between definitions not yet translated) |
| `js.refused.math-builtin` | `Math` function beyond floor, ceil, round, abs (models not yet written) |
| `js.refused.builtin-call` | call of a builtin beyond the Math functions (models not yet written) |
