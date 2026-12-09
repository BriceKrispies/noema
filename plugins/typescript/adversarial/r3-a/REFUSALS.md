# r3-a refusals: constructs deliberately not used

This project targets wrong answers, so no export uses a construct the translator refuses. Each row names a construct
that was left out, the refusal name it carries in `JsTranslate.lean` or `JsClasses.lean` where one exists, and why.
No row is a case: a refusal would show up as a missing row in the coverage census, not as a wrong answer.

| Construct left out | Refusal name in the translator | Why |
|---|---|---|
| `static` fields | not translated (`JsClasses` static field path) | Policy: classes use only static methods here. |
| `static { }` blocks | `js.refused.class-static-block` | Refused by name. |
| Decorators | not used | Refused by policy. |
| Classes extending built-ins (`extends Array`, `extends Error`) | `js.refused.new-expression` / `js.refused.error-options` on `new` | Refused by name. |
| Function values as arguments or results (other than inline arrows to array methods) | `js.refused.function-value`, `js.refused.callback-shape` | Refused by name. |
| Closures capturing a mutable local | `js.refused.closure-captures-mutable` | Refused by name. |
| `delete` | no translation path (no `DeleteKeyword` case in `JsTranslate.lean`) | Not translated; refusal name not verified. Property order is probed without it. |
| Computed property names (`{ [k]: v }`) | `js.refused.computed-property-name` | Refused by name. Dynamic keys are written as `r[name] = v` instead. |
| Shorthand properties (`{ v }`) | `js.refused.shorthand-property-assignment` (in some positions) | Avoided; written as `{ v: v }`. |
| Loose equality (`==`, `!=`) | `js.refused.loose-equality` | Refused by name. Comparisons with `any` use `<`, `>`, `===`. |
| `Object.keys`, `Object.entries`, `in` operator | not modelled | Not used; the key order is observed through the output record. |
| `switch`, labels, `do`, `var`, `finally` | refused by policy (see round 2 notes) | Not used. |
| Chained assignment (`a.v = b.v = x`) | `js.refused.assignment` in binary position | Avoided; assignments are statements. |
| Rest and spread in call arguments | `js.refused.spread-element` | Avoided; `concat` and `slice` are used instead. |

Constructs used that the translator accepts: class fields with initialisers, parameter properties, `#private`
fields and methods, instance and static methods, getters and setters, `super` calls and `super.prop` reads,
`instanceof`, `this` return, `Object.is`, `typeof`, `any`-typed operands, template literals, array methods
`push`, `reverse`, `splice`, `sort` (inline arrow), `slice`, `concat`, `includes`, `map`, record spread.
