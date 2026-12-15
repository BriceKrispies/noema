# Mechanical forms: decision tables, text tables, formula blocks and behaviour fields

Decision: ADR-1116. Validated by `tools/specval.py` (module `tools/noema_forms.py`). Work: WG-6695, owner decision D11 of WG-6688.

The specification states behaviour in prose. A translator (Noema, WG-6688) cannot turn prose into a function, so this document fixes the
forms in which behaviour is written down. **A form restates a decision the specification already makes; it never makes one.** Every row of a
form cites, in its `Ref` cell, the `REQ-`, `AC-`, `INV-` or `ADR-` id that carries the decision. Where the specification leaves a choice open, the
row is written with the reading the nearest text supports and carries an open-question marker `OQ-<work>-<n>` in its `Ref` cell. The marker means
"owner to confirm"; the review ledgers `tools/eidovra-spec/ledger-WG-*.md` list each marker with its options and a recommendation. A marker is
removed when the owner decides; the owner decided every marker of WG-6698 to WG-6701 on 2026-12-11 (WG-6704) and each ledger row records the resolution.

This file contains example identifiers and is exempt from the identifier rules of `identifiers.md`, as that file is.

## 1. Where each form lives

| Form | Belongs to | Written as |
|---|---|---|
| Decision table | every `cmd:` and `qry:` section | the line `**Decision table.**` and the pipe table below it (section 3) |
| Text table | every `ui:` surface that shows text | the line `**Text table: ui:<id>.**` and the pipe table below it (section 4) |
| Formula block | a numeric, structural or shader passage | a fenced block opened by `` ```noema <name> `` (section 5) |
| `Gating`, `Effects`, `Limits` | every `cmd:` that has a decision table; `Gating` and `Limits` for a `qry:` | bullet fields of the `cmd:` or `qry:` section (section 6) |
| `Limits table` | a file that states numeric limits | the line `**Limits table.**` and the pipe table below it (section 6.3) |
| `Generator` | a command payload or a type used by a property test | a bullet field naming a formula block `gen.<Name>` of the same section (section 7) |
| Kernel images | the four types of section 8 | stated once, here |
| Formal block | an `AC-` or `INV-` whose verification word is a statement kind | a fenced block opened by ```` ```formal ```` in the criterion's section (section 10) |
| Test block | an `AC-` or `INV-` whose verification word is a test kind | a fenced block opened by ```` ```test ```` in the criterion's section (section 10) |

## 2. The term grammar of cells and blocks

Until the Noema parser exists (WG-6693) every formula cell and block is checked against this grammar and nothing else: it must be one balanced
Prolog term under the operator table below. The checker does not type or evaluate a term. When the Noema parser exists, a cell is read by it,
and the grammar here is its Tier 0 and Tier 1 subset (the owner's decision D1 of WG-6688).

Tokens: a variable is a capitalised word (`Size`); a word directly followed by `(` is a functor even when capitalised (`Some(C)`, `Store(R)`);
an atom is a lower-case word with optional dotted segments (`sprite.name_ok`, `limit.sprite_dim_max`); a number is decimal or `0x` hexadecimal,
written without separators (`16777216`); a string is double-quoted with `\"`, `\\`, `\n`, `\t` and `\xHH` escapes, any other character taken
literally as UTF-8; a quoted atom is single-quoted. `%` comments do not exist. A clause of a block ends with a dot followed by white space or the
end of the block. A term in a pipe-table cell is written in backticks and contains no `|` character (disjunction is `or`, alternatives are `;`).

| Priority | Type | Operators | Meaning |
|---|---|---|---|
| 1200 | xfx | `:=` | equation: head defined as body |
| 1150 | fx | `type def contract property note command module effect` | declarators (blocks only) |
| 1100 | xfy | `;` | else, in a conditional chain |
| 1099 | xfx | `::` | has shape (signatures) |
| 1050 | xfy | `->` | arrow type, and then in a conditional chain |
| 1000 | xfy | `,` | sequencing of bindings |
| 995 | xfx | `=>` | case alternative; implication in a claim |
| 900 | fy | `\+` | boolean not |
| 740, 730, 720 | yfx, xfy, yfx | `or`, `&`, `and` | boolean or, claim conjunction, boolean and |
| 700 | xfx | `is == \== < =< > >= ~~` | binding, comparison, observational equivalence |
| 500 | yfx | `+ - /\ \/ xor` | arithmetic and bitwise |
| 400 | yfx | `* / rem << >>` | arithmetic and shifts |
| 200 | xfy, fy | `:`; `-` `\` | qualification (`err:sprite.invalid_size`), negation |
| 100 | xfx | `@` | generic instantiation |

Arithmetic on integers in a cell is exact: it does not wrap. The domain of a block, where a width matters, is stated in the prose beside it, and a value
outside the domain of the declared width is outside the specification of the block. `/` on integers is truncating division and `rem` its remainder; both
are used only on non-negative operands in this specification, and each block that uses them says so (the `divr` domain is a gap of the consolidated list).
`>=` and `=<` compare integers; `==` compares values structurally.

**The float rule (owner decision of 2026-12-11, ADR-1160).** This is the one statement of what `+ - * /` mean on `f64` operands in any cell or block, and every file refers to it
instead of repeating it. Each operation is one IEEE 754-2019 binary64 operation, rounded to nearest, ties to even, and is rounded separately: the result of an operation is a
binary64 value before the next operation reads it. Operations are performed in the written order, left to right as the parentheses and the operator priorities of the table above
group them; an implementation does not reassociate, does not fuse a multiplication with an addition (no fused multiply-add), does not use extended precision and does not
reorder operands. A numeric constant is the binary64 value nearest to the written decimal (ties to even). `sqrt` is the correctly rounded IEEE operation; a function that is not
one of `+ - * /` and `sqrt` (such as `floor`, `fract` or a trigonometric function) is stated in its own block from those operations, or is outside the block. A comparison of
`f64` values is the IEEE comparison; a `NaN` operand makes every comparison but `\==` false, and a block that can produce a `NaN` or an infinity says what it does with it. The
type of each operand is given by the signature of the block, so a reader never has to guess whether `+` is exact or binary64.

**Short type names of block signatures.** A `def` signature names a type by its snake-case name (`quat` is `Quat`, `vec3` is `Vec3`, `id(document)` is `Id<Document>`). The physics blocks
write the three-component vector as `v3`: `v3` is `Vec3` (`geometry/vectors-transform.md`). No other short name exists.

A function written in a cell or block is a pure function of its arguments: it reads no clock, no random source and no state other than its
arguments (contracts section 2). State is passed in as a variable (`State`) and read by the accessor atoms named in the section.

**Arrays and text in a block (WG-6737).** `[A, B, C]` is the array of its elements in that order (`[]` the empty array, of the type the position expects). `array.concat(A, B)` is `A` then `B`;
`array.filter(F, A)` keeps the elements for which `F` holds, in order; `array.any(A, F)` and `array.all(A, F)` hold when `F` holds for some, respectively every, element; the function and the array may be written in either
order, the one of function type is the function, and a function is a named definition or a partial application (`array.filter(document_is_dirty(State), Ds)`). `array.fold(F, Init, A)` (or `array.fold(A, Init, F)`)
is the left-to-right fold `F(...F(F(Init, A[0]), A[1])..., A[N-1])`. `array.sort(A, Before)` is the stable sort of `A` by the strict order `Before(X, Y)` (equal elements keep their order); `array.sort(A)` sorts by the
order of the element type. `array.tabulate(N, F)` is the array of length `N` whose element at index `I` is `F(I)`. `str.slice(S, Off, Len)` is the `Len` bytes of `S` from byte `Off`, both ends on character boundaries
(otherwise the block is outside its domain), and `int.to_text(N)` (and `u64.to_text`, `i64.to_text` and so on) is the decimal text of `N`, with a minus sign for a negative value and no padding.

**Lists, floats and vectors: the primitives a block may use (ADR-1176).** The language card of Noema (`docs/noema-lang.md`, `noema-lang std`) names none of the functions below as a Tier 0 or Tier 1 term, so each is defined here, by the float rule above where it computes on `f64`; the names `array.len`, `array.map`, `array.get`, `array.sort`, `array.tabulate`, `f64.abs`, `f64.sqrt`, `f64.floor`, `f64.neg`, `f64.sin`, `f64.acos` and `v3.add`, `v3.sub`, `v3.scale`, `v3.dot`, `v3.cross`, `v3.make`, `v3.zero`, `v3.neg`, `v3.div` keep the meaning the blocks already give them and are not redefined. A block uses no name of these families that is neither defined in this section or in section 2's earlier paragraphs nor a `def` of a `noema` block.

| Name | Type | Meaning |
|---|---|---|
| `array.take(A, N)` | `array(T) -> int -> array(T)` | the first `min(N, array.len(A))` elements of `A`, in order; `N` is not negative |
| `array.count(A, F)` | `array(T) -> (T -> bool) -> int` | the number of elements for which `F` holds (the function and the array may be written in either order, as for `array.filter`); `F` may be written `X => P` (below) |
| `array.dedup(A)` | `array(T) -> array(T)` | `A` with every element removed that equals an earlier element of `A` (the first occurrence stays); equality is `==` |
| `array.has_repeat(A)` | `array(T) -> bool` | two distinct indices of `A` hold equal elements, equivalently `array.len(array.dedup(A)) \== array.len(A)` |
| `array.sort(A)`, `array.sort(A, Before)` | | as in the paragraph above; there is no other sort |
| `f64.finite(X)` | `f64 -> bool` | `X` is neither a `NaN` nor an infinity |
| `f64.of_int(N)` | `int -> f64` | the binary64 value nearest to the integer `N` (ties to even); `N` of any width, including `u64`. `f64.from_int` is the same function under an older spelling and is renamed to `f64.of_int` wherever it is found |
| `f64.pow(X, N)` | `f64 -> int -> f64` | `N` is a non-negative integer constant or variable; the left-to-right product `((1.0 * X) * X) ... * X` of `N` factors, each product rounded separately, and `1.0` for `N == 0`. There is no power with a non-integer exponent in a block |
| `v3.distance(A, B)` | `v3 -> v3 -> f64` | `f64.sqrt(v3.dot(D, D))` with `D` is `v3.sub(A, B)`, the three products and two sums of `v3.dot` and the root each rounded separately |

A function argument of `array.all`, `array.any`, `array.filter`, `array.count` and `array.map` may be written as a one-variable lambda `X => P` (the `=>` of priority 995 with a variable to its left): `X` is bound in `P` and in nothing else, and `P` is a term of this section. The checker (`tools/noema_forms.py`) treats `X` as bound; the translator leaves a lambda a named hole, as before. `Ok(V)` is the success outcome of a command or query that carries the value `V` (`Ok()` carries the unit value); `F(Args) == Ok(V)` states that the call succeeds with the value `V`, `F(Args) == Err("code")` that it fails with that code, and `not_err(F(Args), "code")` (section 10.2) that it does not fail with that code (it may succeed, or fail with another code).

**Unreachable arms (WG-6769).** `unreachable("reason")` is a term of a block that names an arm which cannot be reached, or a refusal that the block does not compute. It takes exactly one argument, a string literal whose text is a reason in lower-case dotted form: segments of `[a-z][a-z0-9_-]*` joined by `.`, such as `"sim.state_after.run-failed"`. Any other form is refused by the checker (`tools/noema_forms.py`): a bare `unreachable`, a call with no argument or with two, an argument that is not a string literal, a reason outside the form. The checker refuses it in every block and in the `When` and `Outcome` cells of a decision table; an `Outcome` remains `err:`, `pass(...)` or `ok(...)`, so `unreachable` is never an outcome of a row. Its type is the type the position expects, given by the signature of the enclosing definition or by the other arms of the same `case`; it has no type of its own. It is a **named failure, never a value**: where it is evaluated the evaluation fails with the reason, as `fail(T, "reason")` does in Noema. A block that writes a placeholder value for an arm that cannot happen writes `unreachable` instead. A position that expects no type is a named hole of the translation (`tr.unreachable-without-type`, `tools/eidovra-spec/translate.py`).

## 3. The decision table of a `cmd:` or `qry:`

```
**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `<guard formula>` | `err:<code>` | `AC-...` |
| 2 | `true` | `ok(<new state>, <result>, <effects>)` | `REQ-...` |
```

- The rows are ordered. Row 1 is tested first, and **the first row whose `When` formula holds decides the outcome**; no later row is read.
  The numbers run 1..n without gaps. The last row has `When` equal to `true`, so the table is total.
- `When` is a boolean term over the payload fields (named as in the `Payload` field, in capitalised form), the accessors of the section and the
  limits of section 6.3.
- `Outcome` is `err:<namespace>.<name>` (an `err:` id defined in the specification) or, for a `cmd:`, `ok(State2, Result, Effects)`: the new state, the
  `Result` value and the list of effects, in the order they are produced. For a `qry:` it is `ok(Result)`. A command that returns `err:` changes no state
  and produces no effect (REQ-ARCH-050 for queries, contracts section 2 for commands).
- Every code of the section's `Errors` field is the outcome of at least one row, and every `err:` outcome is in the `Errors` field. A code listed in
  `Errors` that no row can produce is therefore visible as a row with an unsatisfiable guard, and is reported to the owner in the ledger.
- `Ref` names the `REQ-`, `AC-`, `INV-` or `ADR-` ids that state the row (at least one id, or an open-question marker).
- The effect heads in the third argument of `ok(...)` are the `eff:` ids of the `Effects` field, without the `eff:` prefix (`Store(R)` for `eff:Store`).

### 3.1 Outcomes whose effects or error are not fixed

Three further forms state an outcome that the literal forms above cannot (owner decision of 2026-12-11, ADR-1116 item 6):

- **`each(Xs, X, Effect)`** is one element of the effect list. It stands for one effect `Effect` (a constructor call in which the variable `X` occurs) for every element `X` of the list
  `Xs`, in the order of `Xs`; the list `[Store(R), each(Requests, Q, Job(Q))]` is the `Store` effect followed by one `Job` effect per element of `Requests`. An `each` is checked
  as the effect head of its third argument, so `Effects` lists that head. It is the only way an effect list has a variable length.
- **`pass(Error)`** is an outcome of a `cmd:` whose error comes from elsewhere: the error value `Error` (a variable or an accessor term bound by the guard) is returned unchanged,
  no state changes and no effect is produced, as for an `err:` outcome. A row with `pass(...)` is the way a table states that a subscriber's or a sub-command's error is passed through.
  The codes that it can carry are those of the `Errors` field of the section and of the commands it names; the checker does not read them.
- **The effect-result table** of `cmd:effect.result` states what the owner handler of a returned effect does. It is written as the line `**Effect-result table.**` followed by a pipe table
  with the header `# | Effect | Result | Outcome | Ref`. `Effect` is the effect constructor pattern that was requested (`Timer(Id)`), `Result` the result pattern that returned
  (`Fired(At)`), and `Outcome` an `ok(...)`, `err:` or `pass(...)` term as in a decision table. The rows are ordered and the first row whose `Effect` and `Result` patterns both match
  decides; the table sits after the decision table, which decides the checks that come before the owner handler runs, and its last row has `Effect` and `Result` equal to `_`.

### 3.2 The payload, the context and the variables of a table

A decision table is a function of three things and of nothing else: the **payload** of the command or query, the **context** the transition binds, and the variables the row itself binds.

**The payload field.** A `cmd:` section states `- **Payload:**` and a `qry:` section states `- **Parameters:**`. The field is one of these forms, and in each every field of the payload has a type:

| Form | Written as | Fields |
|---|---|---|
| Record | the first backtick span is `{ name: Type, ... }`, optionally after a type or variant name (`` `AnimCommand::Bind` — `{ ... }` ``, `` `Create { ... }` ``) | the listed fields; a field without `: Type` is an error |
| Named type | the first span is a type name, `` `FillInput` `` or `` `type:FillInput` `` | the fields of that `struct` (a Rust block of the specification declares it; a fieldless struct, `pub struct SimScopeArgs {}`, is an empty payload) |
| None | `none` or `()` (a payload that has no fields) | no fields |
| Alias | `as `cmd:x.y`` | the fields of the named section |

A field type is the Rust type of the specification (`Id<Project>`, `Option<Id<Node>>`, `u32`, a type the specification defines). A type that no section defines is stated once in the ledger of the area as an open question and never guessed.

**The variable of a payload field.** The field `speed_permille` is the variable `SpeedPermille`: the field name with each word capitalised and the underscores removed. A field whose capitalised name is a context variable (below) takes the suffix `Arg`: the field `state` is `StateArg`, the field `actor` is `ActorArg`. A payload that is a named type is also the single variable `Payload`, which has that type.

**The context.** The variables below are bound by the transition for every table and by nothing else; a payload field never shadows one of them (that is what the suffix `Arg` is for). They are the data of `architecture/transition.md` section 2.2 (the command context) and `architecture/state-model.md` section 1:

| Variable | Type | Bound to | Bound by |
|---|---|---|---|
| `State` | `AppState` | the state the command or query is applied to; a query reads it and does not change it | transition step 5, `query` |
| `Envelope` | `CommandEnvelope` | the envelope of the call (`commands.md` section 3) | transition step 1 |
| `Actor` | `ActorId` | `envelope.actor(Envelope)`, the actor that issued the call | transition step 4, `CommandContext.actor` |
| `Replica` | `ReplicaId` | `envelope.replica(Envelope)`, the writer namespace of the id allocator | transition step 4, `CommandContext.replica` |
| `Requester` | `CommandId` | `envelope.id(Envelope)`, the id of the command, which a command's table passes on as the `requested_by` of a job it starts (`physics/commands.md` `cmd:sim.step`; ADR-1164) | transition step 4, `CommandContext.command_id` |
| `McpHost` | `HostState` | the state of the MCP host, for a command or query that the host answers (`mcp/hosting.md`); a table that does not name `McpHost` does not use it | the host (OQ-6707-3) |

The project and document of a command are **not** context: they are payload fields (`project: Id<Project>`, `document: Id<Document>`), as `commands.md` J9 and the project gate of `transition.md` section 3.1 require, and the gate has already refused a project that is unknown or not open before the table is read. The clock is not context: a command that needs a time has a payload field `now: Timestamp`, and `CommandContext.issued_at` is metadata; a table may read `envelope.issued_at` only to stamp a metadata `Timestamp` field, and the fields are the complete list of ADR-1171 consequence (6) (ADR-1171, decision D3; `transition.md` section 2.2).

**Bound in the row.** A variable that is neither payload nor context must be bound in the row it is used in:

- by `Expr1 is Expr2, Rest`, in `Rest`;
- by a pattern `Subject == Ctor(V1, ...)`, whose variables that are not bound before are bound for the rest of the enclosing `and` chain (`Target == Library(L) and \+ lib.exists(State, L)`); a constant of an enumeration is written as a call, `Reject()`, never as a bare capitalised word;
- by an alternative `Pattern => Body` of `case`, in `Body`;
- by the variable of `each(Xs, X, Effect)`, in `Effect`.

A value derived from the payload that a row needs is written as a call of a helper atom (`blob.bytes(State, Source)`), not as a free variable. A variable used anywhere in a decision table (a `When` cell, an `Outcome` cell) that is not payload, context or bound is an error (check 10 of section 9).

### 3.3 The function of a table (WG-6739)

A block applies a table as the function it is: `cmd:<ns>.<verb>(A1, ..., An)` and `qry:<ns>.<verb>(A1, ..., An)` are the table of that section applied to its arguments, written in a term as the qualified name followed by the argument list (the term of section 2 with the qualifier `cmd:` or `qry:` before the dotted name; no argument, no parentheses). The parameters of the function are the variables of section 3.2 that the rows of the table use, in this order: the fields of the payload in the order of the `Payload` (or `Parameters`) field, then the context variables that the table uses in alphabetical order (`Actor`, `Envelope`, `McpHost`, `Replica`, `Requester`, `State`). A payload field that no row of the table reads is not a parameter, and a context variable the table does not use is not one either, so `cmd:ui.palette_close` of a table that reads only `State` is applied as `cmd:ui.palette_close(State)`.

The value of a command's function is `Ok(Next)` or `Err(Code)`: `Next` is the pair `(State2, Effects)` of the `ok(State2, Result, Effects)` row that decided, with `Effects` the array of the effect list in its order, and `Code` the text of the `err:` code (the `<namespace>.<name>` of `err:<namespace>.<name>`) or the value of the `pass(Error)` row. The `Result` of the row is not part of the pair: it is the definition `<table>.value.<n>` of the row `<n>` when the section's `Result` field states its type in its first backtick span, and it does not exist when the field states none. The value of a query's function is `Ok(Result)` or `Err(Code)`. A table whose rows read a variable of no type, or call a function no block defines, is a function that holds that gap as a hole (the translation of `tools/eidovra-spec/README.md`); it is still applied by name, so a block that names it carries the gap with it.

## 4. The text table of a `ui:` surface

```
**Text table: ui:statusbar.app.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `<condition>` | `"Quitting…"` | `-` | `REQ-...` |
| 2 | `true` | `"Ready"` | `-` | `REQ-...` |
```

- The rows are ordered by **precedence**: row 1 is tested first and the first row whose `When` holds gives the text. The last row is `true`.
- `Template` is a double-quoted string. A placeholder `{name}` is replaced by the decimal text of the integer or the text of the string bound to `name`
  in the view model. A plural placeholder is `{count, plural, one {pixel} other {pixels}}`.
- The plural rule `en-1` is the only rule: the word `one` is chosen when the integer `count` equals 1, and `other` for every other value including 0.
  The `Plural` cell is `-` when the template has no plural placeholder, and otherwise lists every counted name as `count (en-1)`.
- `Ref` as in section 3.
- The variables of a text table are the fields of the view model and the context variable `State` of section 3.2 (the application state the view model is built from); the validator does not check them yet.

## 5. Formula blocks

A fenced block ```` ```noema <name> ```` holds clauses. A block name is unique in its file, written in the lower-case dotted form of an atom
(`palette.default`, `transition.wake`). A clause is a signature `def <name> :: <types>.` or an equation `<head> := <body>.`. The block sits beside the existing prose or
Rust text that states the same passage and does not replace it; the block and the text must agree, and a disagreement is a deficiency.

A block may also hold **entity clauses** (WG-6827; Noema `docs/design/entity-queries.md`), which state where an entity lives in the state instead of
defining a function:

    entity <word> :: [of(<type>), in(<parent>, [<path>]) | via(<resolver>, key(<type>)), code("<area>.<name>"), <option>, ..].

`<word>` is one lower-case segment (`sprite`, `export_profile`) and is unique across the specification. `<parent>` is the word of another entity or a root type
(`app_state`); `<path>` is a list of field names, with `at(<value>)` to read a map at a constant key and `as('<Ctor>')` to read one variant of a sum type. Options:
`unique(root)` or `unique(<ancestor word>)` (own keys are unique under that ancestor: derives `find`, `known`, `owner`, `path` and the claim `<word>#unique`),
`order([<path>])` (an array of own keys that orders them: derives `ordered`, `index`), `home(<name>, in(..) | via(..), code(..))` (a further home, whose members are named
`<word>.<name>.<member>`), `distinct` and `except([<member>, ..])` (members that a hand-written definition replaces). From the clause the translator derives, and registers
with their signatures, the members `<word>.lookup`, `exists`, `get`, `check`, `ids`, `all`, `count` (the full key path after the state: `sprite.exists(State, Document, Sprite)`),
the local members `has`, `lookup_in`, `get_in`, `ids_in`, `all_in`, `count_in` (the container first), and the unique-key members above (`sprite.known(State, Sprite)`).
A hand-written definition under a derived name is a duplicate unless the clause lists the member in `except`. A resolver named by `via` is total: it returns
Noema's option (`std.option(E)`) and never fails. A `note unique(<word>) :: satisfies(["INV-X-001"])` or `note unique(<word>) :: doc("text")` links the derived claim to
the invariant that evidences it. `python tools/eidovra-spec/formalise_batches.py defs --grep <word>` lists the derived members, and `python tools/eidovra-spec/translate.py
entities --out <dir>` writes them to `<dir>/entities.txt`.

## 6. Behaviour fields

### 6.1 Gating

`- **Gating:** REQ-..., REQ-...` lists every requirement whose acceptance criteria constrain the command, **including** those that constrain it only as a member
of a class (REQ-ASE-497 and 498 constrain `cmd:sprite.create` through "created sprite" without naming it in `Satisfies`). It contains every id of
`Satisfies`. The acceptance criteria of the listed requirements are the gate of the command (the translator turns them into `requiredProps`).

### 6.2 Effects

`- **Effects:** eff:Store, eff:Timer` lists the `eff:` ids the command may emit, or `none`. The effect heads of the decision table are a subset of the list.

### 6.3 Limits

`- **Limits:** limit.sprite_dim_max, limit.sprite_area_max` lists the named limits the decision table uses, or `none`. A file that states a numeric limit
declares it once:

```
**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.sprite_dim_max` | `65535` | pixels | `REQ-ASE-498` |
```

A limit name is global, unique, and declared in the file of the area that owns the value. A decision table names a limit by its atom and never writes
the number again.

## 7. Generators

A property test that says "N random cases" needs a function from a seed to a value. `- **Generator:** gen.SpriteCreate` names the formula block
`gen.SpriteCreate` of the same section, of the shape

```
def gen.T :: u64 -> u64 -> T.
gen.T(Seed, Case) := <term built from rand.range(Seed, Case, Lo, Hi), rand.pick(Seed, Case, List) and sub-seeds>.
```

The primitives are `draw_u64(Seed, Index)` and `Seed::derive` of `architecture/seeds.md` section 1. `rand.u64(S, K)` is `draw_u64(S, K)`.
`rand.range(S, K, Lo, Hi)` is `Lo + rand.u64(S, K) rem (Hi - Lo + 1)` for `Lo =< Hi`; `Lo` and `Hi` may be negative (they are `i64`), the arithmetic is exact, and `Hi - Lo + 1` is at most 2^64, so a signed range draws exactly as an unsigned one, and `rand.pick(S, K, List)` is the element of `List` at the index `rand.range(S, K, 0, array.len(List) - 1)`.
A part of the value draws from the sub-seed of its semantic key (`seeds.md`: `seed.derive(S, "name")`), so adding a part does not move the others. A test depends only on the criterion of the acceptance criterion that
names the generator, not on a particular generated value.

Two more helpers (owner decision of 2026-12-11, ADR-1116 item 6): `seed.derive(S, "name", K)` is the sub-seed of the semantic key `"name"` with the index `K`, which is
`seed.derive(seed.derive(S, "name"), str.of_u64(K))`, so the elements of a repeated part do not move one another; and `array.tabulate(N, I, Term)` is the array of length `N`
whose element at index `I` is `Term` with the variable `I` bound to that index (`N` is a non-negative integer drawn first, and the index runs `0..N-1` in order).

## 8. Kernel images

The Noema kernel has fixed-width unsigned and signed integers up to 64 bits, booleans, strings, arrays and algebraic types. The Rust
shapes the specification uses and the kernel lacks have one stated image each. An image is exact: it states how the Rust value maps and which
operations agree.

| Rust shape | Kernel image | Agreement |
|---|---|---|
| `Id<T>` (`identity.md` section 1: `raw: u128`) | the record `Id(Hi, Lo)` of two `u64`: `Hi = raw >> 64`, `Lo = raw & (2^64 - 1)`. `T` is a phantom parameter and does not appear in the value | equality is equality of both fields; order is the order of `(Hi, Lo)` compared as `Hi` then `Lo`, which is the order of `raw` (`identity.md`: `Ord` is `raw.cmp`); an authored id is `Id(replica, counter)` with bit 63 of `Hi` clear, as `Id::authored` places the 63-bit replica in bits 64..=126 and the counter in bits 0..=63 |
| `OrdMap<K, V>`, `OrdSet<K>`, `Vector<T>` | an array of `(K, V)` pairs (of `K`, of `T`) in strictly ascending key order for the maps and sets, in index order for `Vector` | `map.get(M, K)`, `map.insert(M, K, V)`, `map.remove(M, K)` and `map.has(M, K)` return the same result as the Rust methods (`map.get` of an absent key is outside its domain and fails; the application's own definitions never call it, because the application is refused at build time for any failure it can reach, WG-6877); `map.find(M, K)` is the total lookup, `Some(V)` at a present key and `None()` at an absent one, and `map.get_or(M, K, D)` is `D` at an absent key; iteration is in ascending key order (contracts section 2 rule 7); the logarithmic cost of the Rust type is not part of the image |
| `usize`, `isize` | `u64`, `i64` | every `usize` of the specification is a length, an index or a count whose stated limit is below 2^32 (the `Limits` tables), so native and wasm32 hosts compute the same values. the width is the owner's decision of 2026-12-11 |
| `[T; N]` | an array of `T` whose length is the constant `N` | the length `N` is an invariant of every value of the type; a function that returns a `[T; N]` returns an array of length `N`; indexing outside `0..N` is outside the domain, as in Rust |
| `[T]` behind `Box`, `Arc` or `Rc` (`Arc<[u8]>`, `Box<[T]>`) | the image of `Vec<T>`: an array of `T` in index order | an unsized slice has no value of its own; the owning pointer is erased (`Box<T>`, `Arc<T>`, `Rc<T>` are `T`), so `Arc<[T]>` and `Vec<T>` have the same equality, order and encoding (owner request of 2026-12-11, WG-6709) |
| `std::path::PathBuf`, `Path` | the image of `str`: the path's text | the specification states every path as UTF-8 text (store names, package-relative paths, canonical roots); a path that is not valid UTF-8 is outside the domain (WG-6709) |
| `&'static str`, `&'static [T]`, `&'static T` | the image of `str`, of `Vec<T>` (an array of `T` in index order) and of `T` | a `'static` borrow denotes its target: equality, order and encoding are those of the value, and the lifetime is a Rust-only property that a value in the kernel does not carry (owner request of 2026-12-11, WG-6707, for `RasError` and the other `&'static str` fields). A borrow with a named lifetime parameter (`Input<'a>`) is a function-argument bundle, not data, and has no image |

## 9. What the validator checks

`python tools/specval.py --check` reports, with the prefix `form:`:

1. a `**Decision table.**` outside a `cmd:` or `qry:` section, or whose header is not `# | When | Outcome | Ref`;
2. row numbers that are not 1..n; a `When` or `Outcome` cell that is not a term of section 2; a last row whose `When` is not `true`;
3. an outcome that is neither `err:<code>` of a defined code nor `ok(...)` of the right arity; an `Errors` code that is no row's outcome; an `err:` outcome
   missing from `Errors`;
4. an empty `Ref` cell, or a `Ref` id that is not defined;
5. a `cmd:` with a decision table and no `Gating`, `Effects` or `Limits` field; a `qry:` with one and no `Gating` or `Limits`; a `Gating` that omits a `Satisfies` id;
   an effect head not in `Effects`; a limit atom not in `Limits`, a listed limit that no row uses, a limit no `Limits table` declares, a limit declared twice;
6. a text table whose header is not `# | When | Template | Plural | Ref`, whose template has a malformed placeholder, whose plural placeholders and `Plural` cell differ, or whose last row is not `true`;
7. a `noema` block with no name, a duplicate name, no clause, or a clause that is not one balanced term under section 2;
8. a `Generator` field whose block is missing;
9. a `pass(...)` outcome with other than one argument or in a `qry:`; an `each(...)` element that is not `each(list, variable, constructor call)`; an effect-result table outside `cmd:effect.result`, with a header other than `# | Effect | Result | Outcome | Ref`, or with an invalid row.
10. a `cmd:` or `qry:` with a decision table whose `Payload` (`Parameters` for a `qry:`) is in none of the forms of section 3.2, whose type is a name no Rust block declares or a name that is not a struct with named fields, or one of whose fields has no type; and a variable of the table that is not a payload variable, a context variable, `Payload` or bound in the row (section 3.2).

11. an `AC-` or `INV-` section with a `formal` or `test` block that does not follow section 10: more than one block, the wrong block for the verification word, a clause or key that is not one of the form, a statement that is not one of the forms of section 10.2 or that has a variable no `all` quantifies, evidence that does not fit its statement (section 10.2), a `kind` that is not the verification word, a missing required key, a `?` field with no question or together with a block, or an identifier in the block that is not defined. ADR-1176 adds: a `sampled_share` whose share is not 1 to 99, a `sampled_each` whose statement is not `all(K, Stratum, all(X, T, ..))`, a `counted` test with `hardware`, `percentile` or `pass_share`, a `vector(..)` outside the keys `reference`, `golden` and `expect` of a `test` block or naming an undefined vector, and a `not_err` whose code is not a string without `err:`.

`python tools/eidovra-spec/census.py` counts what a closure still lacks (`tools/eidovra-spec/closure-first-slice.json`).

## 10. Acceptance criteria and invariants: the `formal` and `test` blocks (ADR-1173)

An `AC-` or `INV-` section states its criterion in prose and, beside it, in one block. The prose is the human statement and stays; the block restates it mechanically and states nothing the prose does not. A disagreement between the two is a deficiency. The translator (`tools/eidovra-spec/translate.py`) emits the block as a claim and an evidence row, and a criterion with no block is still the hole `spec.criterion-is-prose:<kind>`. The writer's guide is `tools/eidovra-spec/formalise-guide.md`; `python tools/eidovra-spec/formalise_batches.py` lists what is still without a form.

### 10.1 Which form

The verification word of the criterion (the first word of its `Verification` field; an `INV-` has its own) decides.

| Verification word | Block |
|---|---|
| `property`, `unit`, `exhaustive`, `numerical`, `static-analysis`, `fuzz` | `formal` |
| `integration`, `ui-interaction`, `golden-image`, `snapshot`, `replay`, `round-trip`, `mcp-contract`, `perf-regression`, `conformance`, `inspection`, `human-visual` | `test` |

A criterion has at most one block, written after its fields. When the text cannot be stated without a guess, the field `- **Formal:** ? <question>` (a `test` criterion: `- **Test:** ? <question>`) stands in place of the block; the question names the two readings.

### 10.2 The `formal` block

```
statement := all(S, viewport_state, holds(view_kind(S) == Perspective() or \+ perspective_active(S))).
evidence := sampled(gen.ViewportState, 1000).
```

Two clauses, each once. `statement` is a Noema statement:

| Statement | Meaning |
|---|---|
| `all(X, Type, S)` | for every `X` of `Type` (a type of the specification, in the short snake-case names of section 2: `viewport_state`, `array(u8)`, `id(layer)`), `S` |
| `S1 => S2` | `S1` implies `S2` (995, as in section 2) |
| `S1 & S2` | both (730) |
| `holds(Term)` | the boolean `Term` is true; `Term` is a term of section 2 |
| `A ~~ B` | `A` and `B` are observationally equal values |

Every variable of a `Term` is quantified by an enclosing `all`; a value constructor is written with parentheses (`Front()`, `None()`, `Err("code")`: a bare capitalised word is a variable); an error outcome of a command or query is `Err("<code without err:>")`. A spec function is named exactly as its `def` of a `noema` block (`python tools/eidovra-spec/formalise_batches.py defs --grep NAME` lists them), a table function is `cmd:<id>(Args)` or `qry:<id>(Args)` (section 3.3), a limit is `limit.<name>`. A name no block defines is written all the same, in the dotted form of section 2; the translator makes it a hole of that name and the report lists it.

`evidence` says how the statement is checked, from the text of the criterion:

| Evidence | Use | Needs |
|---|---|---|
| `sampled(Gen, N)`, `sampled(Gen, N, "Key")` | "N random cases" | the outermost form of the statement is `all(X, T, ..)`; `Gen` is `gen.Name` or `gen.Name(Args)` of type `u64 -> u64 -> ..Args -> T` (section 7) |
| `sampled_share(Gen, N, P)`, `sampled_share(Gen, N, P, "Key")` | "holds in at least `P` % of `N` sampled cases" (ADR-1176) | the same; `P` is an integer 1 to 99 |
| `sampled_each(Gen, N)`, `sampled_each(Gen, N, "Key")` | "`N` cases of each row or kind" (ADR-1176) | the statement is `all(K, Stratum, all(X, T, ..))` with `Stratum` a finite type; `Gen` has the type `u64 -> u64 -> ..Args -> Stratum -> T` |
| `timed(Gen, Seconds)` | a run of stated duration (fuzz) | the same |
| `universal` | the statement holds for every value and the text states no sample size (an invariant) | the outermost form is `all(X, T, ..)` |
| `exhaustive` | every value of a finite domain is checked | the outermost form is `all(X, T, ..)` over a finite type |
| `concrete` | specific values, no quantifier | no `all` in the statement |
| `static("Tool")` | a check of the repository (lint, type, dependency graph, document) | none |

The case `I` of a `sampled` statement is `Gen(S, I)` for `I` in `0..N-1`, with `S = seed.derive(Root, Key)`, `Root` the fixed test seed and `Key` the criterion id unless the third argument names another (ADR-0110). The evidence covers the outermost quantifier; an inner `all` ranges over a finite domain (a finite type, or the elements of a value of the outer variable guarded by `array.any`). A statement of several top-level conjuncts (`S1 & S2`) takes `evidence := [E1, E2]`, one entry per conjunct; "zero violations" and "in 100% of cases" are the meaning of `all` and are not written.

**Forms added by ADR-1176.**

- *Share.* `sampled_share(Gen, N, P)` checks that the statement `S` of `all(X, T, S)` holds for at least `P` percent of the `N` cases `Gen(Seed, I)` (that is, for at least `ceil(N * P / 100)` of them); the cases are drawn as for `sampled`, and the statement is what holds in one case. `P` is written 1 to 99: a statement that must hold in every case is `sampled(Gen, N)`, and `P` equal to 100 is refused, so a share can never state "always".
- *Per stratum.* `sampled_each(Gen, N)` over `all(K, Stratum, all(X, T, S))` draws `N` cases for each value `K` of the finite type `Stratum`, the case `I` of stratum `K` being `Gen(seed.derive(Root, Key), I, K)` with the arguments of `Gen` in the order `Seed, Index, ..Args, K`; the total is `N` times the number of values of `Stratum`. The outer variable ranges over the whole finite type (as `exhaustive` does), the inner one over the sample.
- *Elements of a generated list.* `array.all(Xs, X => P)` and `array.any(Xs, X => P)` (section 2) are terms of `holds`; this is the one pattern for "every element of the generated list" and "some element". An inner `all(X, T, ..)` ranges over a finite type only. A quantification over a value of a non-finite type (`f64`, a text, a sequence) is never an inner `all`: the generated case is a record that carries it (`all(C, scatter_case, ..)` with `value(C)`, `items(C)` and so on read by accessors), or the elements are quantified with `array.all` over a list the case carries.
- *Errors.* `not_err(F(Args), "code")` is true when the call `F(Args)` of a `cmd:` or `qry:` function does not return `Err("code")` (`code` without `err:`); `F(Args) == Ok(V)` states the success with its value (section 2).

### 10.3 The `test` block

```
kind := ui_interaction.
given := [fixture("palette-usage-rows", 20), panel("ui:panel.palette_usage")].
do := [click(header_sort), click(row(1)), click(remap(row(1)))].
expect := [envelopes_sent == 0].
```

The first clause is `kind := K.` with `K` the verification word written with `_` for `-`. The other clauses are `key := Term.`, each key once; `given`, `do` and `expect` are non-empty lists `[..]`. A value is a term of section 2 and is copied from the criterion: widget ids as `"ui:..."` strings, ids as `"AC-.."`, `"WL-.."`, `"HW-.."` strings, numbers exactly as written, a zero tolerance as `exact`. Every `ui:`, `AC-`, `REQ-`, `INV-`, `TEST-` and `ADR-` id named in the block is defined.

| `kind` | required keys | optional keys |
|---|---|---|
| `ui_interaction` | `given` (document, fixture, panel, dialog), `do` (the input script, by widget id), `expect` (the observed values) | |
| `golden_image` | `given` (scene, fixture), `golden` (the reference), `tolerance` (`exact` or the stated bound) | `do`, `expect` |
| `snapshot` | `given`, `golden` | `do`, `expect`, `tolerance` |
| `integration` | `given`, `do`, `expect` | |
| `replay` | `given` (the recorded or generated runs), `expect` | `do` |
| `round_trip` | `given` (the values), `forward`, `backward`, `expect` | `samples` |
| `perf_regression` | `workload`, `hardware`, `percentile` (1 to 100, or a list of them), `threshold` | `runs`, `pass_share`, `expect` |
| `counted` | `workload`, `unit` (the work unit counted), `threshold` | `given`, `runs`, `expect` |
| `mcp_contract` | `given`, `do`, `expect` | |
| `conformance` | `given`, `reference` (the other build, platform or tool), `expect` | `tolerance` |
| `inspection` | `procedure`, `expect` | |
| `human_visual` | `procedure`, `expect` | |

**Several percentiles (ADR-1176, note of WG-6789).** A criterion with a bound at more than one percentile (p95 and p99 of the same run) writes `percentile := [95, 99].` and a `threshold` list of the same length, paired element-wise: the bound `I` of `threshold` is the bound at percentile `I`. Every element is an integer 1 to 100; a list `percentile` with a `threshold` that is not a list of the same length is refused. A single integer `percentile` keeps its meaning, with `threshold` one bound or a list of bounds as before (for one percentile at several hardware classes).

**Counted criteria and named vectors (ADR-1176).** The kind `counted` is a `perf-regression` criterion whose measure is an exact count of work units (cell visits, hash computations, bytes read), which does not vary with the machine: it has no `hardware`, `percentile` or `pass_share`, and the validator refuses those keys in it. `threshold` is the bound on the count (`at_most(4096)`, `exact(12)`, or `bound(name, "AC-..")` as in `perf_regression`); `unit` is the string name of the unit counted. The verification word stays `perf-regression`; `kind := counted.` is allowed for it besides `kind := perf_regression.`. A criterion whose measure is time on named hardware stays `perf_regression`.

A term `vector("V-ENV-FINGERPRINT")` names a vector of generated test data, the value on the line of the vector file that its producing command writes. It is allowed in the keys `reference`, `golden` and `expect` of a `test` block (and in no `formal` block), takes one string, and the id must be defined: it is named in backticks in the generated-vectors table of `implementation/dependency-edges.md` or in `verification/test-data.md`. An id defined in neither is refused.

### 10.4 Translation

A `formal` block becomes `property <id> :: <statement>` and the definition `$evidence.<id>` (the canonical text of the evidence); a `test` block becomes `property <id> :: holds(ref($test.<id>))`, `$test.<id>` (`hole(bool, "test.run:<kind>")`, the outcome of a run) and `$test.<id>.row` (the canonical text of the check). The names `<id>` are the criterion id in lower case with every run of other characters written `_`. The evidence `sampled_share` and `sampled_each` are held in `$evidence.<id>` as `sampled_share(Gen, N, P, "Key")` and `sampled_each(Gen, N, "Key")`, the same named stand-in as `sampled` and `timed` (ADR-1173, WG-6792); a `counted` block is `$test.<id>` as `hole(bool, "test.run:counted")` with the row `counted(workload: .., unit: .., threshold: ..)`. A name the statement uses and the specification does not define makes the claim `holds(hole(bool, "spec.unknown-function:<name>"))` (`spec.unknown-type:<name>` for a type, `spec.generator-type-mismatch:<name>` for a generator whose type is not the quantified one).
