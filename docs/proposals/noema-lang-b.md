# The Noema language, store-first: Prolog terms that are the layer-3 objects (WG-6688, proposal B)

This is one of three independent proposals for the Noema language. Its stance is **store-first**: the surface is Prolog
term syntax whose terms are exactly the layer-3 objects, in the way `.nmseed` (`docs/design/native-seed.md`) already
writes layer-1 objects as clauses. It adds the smallest set of sugar that makes the text humanly writable, and defines
each sugar as a total, invertible rewrite to the canonical term, so that printing and parsing are exact.

The conclusion, in short:

- **The grammar is Prolog's.** Six syntactic productions, four token classes, one fixed operator table. Nothing else is
  syntax. Every further decision is a table from terms to objects, written once in the language definition.
- **One clause is one stored object** (plus derived annotation objects). Every `SemObject` kind has a canonical term,
  derived from its Lean declaration (constructor and field order), so a kind added to the kernel is writable the day it
  exists. Sugar exists for the five kinds an Eidovra author writes all day: types, definitions, host commands, claims
  and notes.
- **Eleven sugars**, each with a stated inverse. Four of them (operators, constructor names, literal elision, array
  literals) are *typed*: they need the type environment, which the kernel's annotated binders already provide
  (`Noema.Check.infer`). This is
  the one place the stance bends: print and parse are functions of `(snapshot, text)`, not of text alone. The canonical
  term form is always accepted, so the bend never loses an object.
- **Binder names are not in the definition.** Definitions use de Bruijn indices, so alpha-equivalent bodies are equal and
  share one content id. Names live in a derived `note` object beside the definition (`<id>#names`). Renaming a variable
  is an annotation-class change that touches no behaviour and no definition id.
- **The six Eidovra slices are written** (palette model with its acceptance claims, `cmd:sprite.create` with its gating
  tests, `qry:job.list`, the timer-wake effect with its host commands, the `ui:statusbar.app` view-model function, and
  the integer source-over renderer function): 18,281 bytes, 384 lines, 4,374 lexical tokens, 193 clauses, all of which
  parse under the stated grammar (`noema-lang-b/termcheck.py`). The sugared text is about 2.0 to 2.4 times smaller than
  the canonical terms it stands for (measured on two definitions, section 7.2).
- **What does not become mechanical is prose.** Types, signatures, error lists, limits, links and test structure
  translate by rule from the WG-6671 spec store. Behaviour that the spec states only in prose (most `Semantics`
  paragraphs, the status-bar table, the finalisation steps) is authored, with the prose as the oracle, and each such
  passage is listed in section 8 with the clarification that would make it mechanical.

Everything here is a proposal. Nothing is built until the owner picks (WG-6688).

## 1. What a layer-3 object is, exactly

This is the account the print/parse correspondence is stated against. It is read from `Noema/Graph/Object.lean`,
`Noema/Core/Syntax.lean`, `Noema/Graph/Canon.lean`, `Noema/Graph/Hash.lean`, `Noema/Txn/Op.lean`.

| Item | Definition |
|---|---|
| Logical identity | `ObjId = String`, the key in a `Snapshot`. Stable across revisions. `noema.` and `host.` are trusted namespaces no role may write |
| Object | `SemObject`, a sum of 17 kinds: `type`, `effect`, `defn`, `machine`, `prop`, `evidence`, `resource`, `note`, `foreign`, `mir`, `spirv`, `tool`, `primitive`, `cmdschema`, `value`, `source`, `census` |
| Content identity | `contentIdOf o = sha256(Canon.encObject o)`; a tagged, length-prefixed binary encoding with a proved prefix decoder, so structural equality is decided by encoding equality and the hash is an index. `snapshotId` hashes the sorted `(ObjId, content id)` pairs |
| Definition | `DefDecl { params : Nat, ty : Ty, body : Expr }`; evaluated whenever referenced; references between objects go by `ObjId`, so cycles are direct |
| Type | `TypeDecl { arity, ctors : List { name, fields : List Ty } }`. Field types use `tvar i` for the parameters. Constructors have names, fields do not |
| `Ty` | 22 forms: `int bool str unit u8 u16 u32 u64 i8 i16 i32 i64 u128 i128 char f32 f64 bytes`, `array t`, `tvar i`, `arrow dom effs cod`, `adt name args` |
| `Expr` | 12 forms, de Bruijn: `var i`, `lit l`, `fn dom effs cod body`, `app f a`, `letE v b`, `ref d targs`, `con t targs k args`, `case s alts`, `prim p args`, `ite c t e`, `perform op a`, `fail ty msg`. In `fn`, index 0 is the argument and index 1 the function itself. In `case`, alternative `k` handles constructor `k`; its fields are bound with the last field at index 0 |
| Primitive | `Prim`: the typed integer, float, char, string, bytes and array families, `callForeign` |
| Claim | `PropDecl { role : contract / invariant m / property, stmt : PropExpr }`, with `PropExpr = holds e / all ty p / obsEq a b / imp / and` |
| Evidence | `EvidenceDecl { prop, evidence }`, `Evidence = decide fuel / bounded inputs fuel / leanTerm / assume / rewrite` |
| Host command schema | `CmdSchemaDecl { commands : List { name, fields : List { name, ty ∈ {int, str, path} } } }` |
| Note | `note target text`; its only dependency edge is `target`; classed `annotation` by the transaction pipeline (no behaviour, no obligations) |
| Edit | `Txn.ops : List Op`, `Op = put id obj / remove id`. A text edit is an `Op` list |

Two facts shape the design. **Binders are anonymous** (alpha-equivalent terms are equal), so any surface variable name
is extra information that must live somewhere other than the definition. **Constructor and field names are partly data**:
`CtorDecl.name` is stored, field names are not, and the Rust the emitter writes needs both.

## 2. The idea

```
text  --parse(snapshot)-->  [ put id obj ]  --commit-->  snapshot  --print(snapshot, id)-->  text
```

A `.nm` file is a sequence of Prolog clauses. Each clause is a term that denotes one object. The mapping from terms to
objects is a table, and it is the same table read both ways. Four layers, from the bottom:

1. **Terms.** Prolog's own: variables, atoms, numbers, strings, compounds, lists, operators.
2. **Canonical object terms.** For every `SemObject` kind and every `Ty`, `Expr`, `PropExpr` constructor there is exactly
   one canonical term, derived from the Lean inductive by one rule (section 4.1). `defn(eid.palette.len, 0, T, B)` is
   the canonical term of that definition. These terms are context-free: parsing needs no store.
3. **Sugar.** Eleven rewrites (section 5) from nicer terms to canonical terms. Each is total on the terms it claims and
   comes with its inverse, so the printer is a function and parse after print is the identity.
4. **Layout.** One deterministic pretty printer. The parser ignores layout; `noema lang fmt` is print after parse.

This is VISION's three layers with the middle one empty. The `.nm` file is layer 1 (the ingestor is the existing
`.nmseed`-style clause reader plus the term grammar), the objects are layer 3, and the translation between them is the
table above. There is no layer-2 dialect: the language's own constructs *are* the kernel's, so layer 2 is the identity
and nothing is lost by omitting it. A refusal appears as a named hole or refusal note (section 6), never silently.

## 3. The surface grammar

### 3.1 Productions

Lexical (four token classes):

```
var     ::= [A-Z_][A-Za-z0-9_]*            % a capitalised word directly followed by '(' is a functor atom
atom    ::= [a-z][A-Za-z0-9_]*('.'[A-Za-z0-9_]+)*   % dotted: a store id is one atom
          | "'" quoted "'"                 % ids with other characters: 'TEST-ASE-498'
          | '$' (atom-body | quoted)       % relative to the file's home prefix (sugar S8)
number  ::= decimal | '0x' hex | decimal '.' decimal [ 'e' [sign] decimal ]
string  ::= '"' ... '"'                    % escapes \" \\ \n \t \xHH; UTF-8 otherwise literal
end     ::= '.' followed by white space or end of input
```

Syntactic (six productions; this is Prolog's grammar with no change except the functor rule above):

```
text     ::= { clause }
clause   ::= term(1200) end
term(n)  ::= primary { infix-op term(rhs) }          % standard operator-precedence, priorities <= n
primary  ::= var | atom | number | string | compound | list | '(' term(1200) ')' | prefix-op term(arg)
compound ::= atom '(' [ term(999) { ',' term(999) } ] ')'
list     ::= '[' [ term(999) { ',' term(999) } ] ']'
```

`term`, `primary` and `compound` are one mutually recursive family; counting each separately is the generous count.
Comments are not part of the language (section 5, S9); documentation is a `note`.

### 3.2 Operator table (fixed, part of the language definition)

| Priority | Type | Operators | What they stand for |
|---|---|---|---|
| 1200 | xfx | `:=` | an equation of a definition |
| 1150 | fx | `type def contract property note command module effect` | the object declarators (S9) |
| 1100 | xfy | `;` | else, in a conditional chain (S6) |
| 1099 | xfx | `::` | "has shape": signature, type alternatives, claim statement, note payload |
| 1090 | xfy | `\|` | alternatives of a type or command declaration |
| 1050 | xfy | `->` | arrow type, and "then" in a conditional chain (position decides) |
| 1000 | xfy | `,` | sequencing of `is` bindings (S7); argument separator below 999 |
| 995 | xfx | `=>` | `case` alternative, and implication in a claim |
| 900 | fy | `\+` | boolean not |
| 740, 730, 720 | yfx, xfy, yfx | `or`, `&`, `and` | boolean or, claim conjunction, boolean and |
| 700 | xfx | `is == \== < =< > >= ~~` | let binding, numeric comparison, observational equivalence |
| 500 | yfx | `+ - /\ \/ xor` | arithmetic and bitwise |
| 400 | yfx | `* / rem << >>` | arithmetic and shifts |
| 200 | xfy, fy | `:` ; `-` `\` | qualification (`T:C(..)`, `X:T`, `name: Ty`), negation |
| 100 | xfx | `@` | generic instantiation `f@[int]` |

40 distinct operators. The six Eidovra slices exercise 28 of them; the other 12 (`& /\ \/ xor << rem \ \== ~~ @`,
`effect`, `property`) are reserved because each is the one-to-one name of a kernel former or primitive family
(`PropExpr.and`, `obsEq`, the bitwise `IntOp`s, `ne`, `ref` with type arguments, `EffDecl`, `PropRole.property`). The
Eidovra core declares no `effect` operation because ADR-0015 makes effects data (`docs/proposals/composition-synthesis.md`
section 7: step functions returning commands).

### 3.3 Productions counted, and why each exists

| Item | Count | Why it cannot be removed |
|---|---|---|
| Lexical classes | 4 (+ `end`) | var, atom, number, string. Prolog's. The dotted atom is what lets a store id be written bare |
| Syntactic productions | 6 | Prolog's; each has an object-level job (clause = object, compound = constructor application, list = list-typed field) |
| Operators | 40 (28 exercised) | Each replaces a longer canonical compound (`prim(iCmp(lt,u8),[A,B])` becomes `A < B`) |
| Declarator clause shapes | 8 | one per object kind an author writes by hand (section 4); the other 11 kinds use the canonical term |
| Sugars | 11 | section 5, with the ledger in section 10 |

There are no keywords beyond the eight declarators and the 12 expression formers; neither is reserved syntax, only
reserved atoms: a user id may not begin with a reserved first segment (`lang.reserved_namespace`).

## 4. How every layer-3 object kind is written

### 4.1 The canonical term of any object (derived)

One rule, applied to the Lean declarations: **an inductive constructor `C f1 .. fn` is the compound `c(F1, .., Fn)`** with
the constructor name in lower camel case; a structure is a compound of its fields in declaration order; `List` is a list;
`Option` is `none` / `some(X)`; `Nat`/`Int`/fixed-width integers are numbers; `String` a string; `Bool` `true`/`false`;
`ByteArray`/`List UInt8` is `bytes(0x...)`; an object is `kind(Id, ...fields)`. A derive handler generates both printer
and parser from the Lean inductive, so the canonical table is not hand-maintained. Examples:

```
defn(eid.palette.len, 0, arrow(adt(eid.Palette,[]),[],int),
     fn(adt(eid.Palette,[]),[],int, case(var(0),[prim(arrLen(adt(eid.PaletteEntry,[])),[var(0)])]))).
type(eid.Option, 1, [ctor('None',[]), ctor('Some',[tvar(0)])]).
prop(eid.'AC-RAS-031.3', contract, holds(ref(eid.test.low_alpha,[]))).
evidence(eid.'TEST-RAS-031@AC-RAS-031.3', eid.'AC-RAS-031.3', decide(1000000)).
note(eid.palette.len#names, "_ _ Es").
```

This covers all 17 kinds. `machine`, `resource`, `foreign`, `primitive`, `tool`, `value`, `mir`, `spirv` are written only
in canonical form: no Eidovra author writes them by hand and nothing is lost. `source` and `census` are layer-1 objects
already carried by the `.nmseed` clause family (`file(...)`); this language does not duplicate them.

### 4.2 The kinds with sugar

| Object kind | Written as | Notes |
|---|---|---|
| `type` | `type $Option(A) :: None() \| Some(A).` | Params are variables of the head. Constructors have parentheses even when nullary. A field may carry a name, `Rgba8(r: u8, g: u8, b: u8, a: u8)`; field names go to `<type>#names` (they name the emitted Rust fields, not the type's identity) |
| `defn` (function) | `def $palette.len :: $Palette -> int.` then `$palette.len(Palette(Es)) := arr.len($PaletteEntry, Es).` | The `def` gives `ty` (and `params`: `def $id(A) :: A -> A.`). The equation clauses give `body`, section S2 |
| `defn` (constant) | `def $palette.default_ramp :: array($PaletteEntry).` then `$palette.default_ramp := ...` | A definition with no head arguments |
| `effect` (operation) | `effect $log.write :: str -> unit.` | `EffDecl`. Not used by the Eidovra core |
| host command schema | `command $host :: timer.wake_at(at: int) \| timer.cancel() \| ui.notify(text: str).` | One `cmdschema` object; the field types are the three the gate admits. Same shape as a `type` declaration on purpose |
| contract / claim | `contract $'AC-ASE-498.1' :: Stmt.` ; `property id :: Stmt.` | Role from the declarator. `Stmt` is a `PropExpr`: `all(X: T, P)`, `P => Q`, `P & Q`, `A ~~ B`; any other term is a boolean `Expr`, which means `holds(E)` |
| evidence | `evidence($'TEST-RAS-028@AC-RAS-020.4', $'AC-RAS-020.4', decide(1000000)).` | Canonical form; evidence is written rarely and by tools |
| spec link, test link, gate, assumption, surface, emit | `note $sprite.create :: satisfies(['REQ-ASE-400', 'REQ-ASE-401']).` | A `note` whose text is the canonical print of a term of a fixed schema (below) |
| **module** | `module eid.` | **There is no module construct** (VISION: no privileged unit). A module is an id prefix. The directive only names the file's home prefix, which S8 abbreviates. Authority over a module is the existing `CommitPolicy` role prefixes |
| **modes** | none | Prolog's `+`/`-` modes are replaced by the kernel's types; a signature carries them |

**Note schemas** (the text of a note of kind `K` is the canonical term of `K`'s schema, checked at parse, `lang.note_schema`):

| Kind | Term | Meaning | Edge |
|---|---|---|---|
| `satisfies` | `satisfies([SpecId...])` | the definition implements these REQ/INV/ui ids | def to spec |
| `verifies` | `verifies([SpecId...])` | an AC claim is discharged by these TEST ids | claim to test |
| `gate` | `gate([TestId...])` | tests that must pass for the command to land; the builder puts them in `Txn.requiredProps` | def to tests |
| `assumes` | `assumes([Key...])` | places the spec was silent and an assumption was made (section 8.2) | def to clarification key |
| `surface` | `surface([Ref...])` | UI / MCP / CLI surfaces named by the spec | def to surface |
| `emit` | `emit(Target)` | target manifest entry, for example `emit(wgsl(function))` | def to target |
| `doc` | `doc("text")` | prose documentation of the target, replacing comments | doc to def |
| `bounded` | `bounded(depth(N))` | the definition's recursion stays within `N` nested calls, N from 1 to 512 | def to bound |
| `refused` | `refused(Code)` | the unit could not be translated; names the reason (section 6) | spec unit to reason |
| `hole` | derived | marks a definition containing a hole (section 6) | def |
| `names` | derived | binder names (S1) | def |

A note's identity is `<target>#<kind>`; two `satisfies` for one target are one note with the merged, sorted list.
Because note schemas are parsed, a link to a spec id that is not in the store is a refusal by the language's `check`
(it is not a kernel property; the kernel only sees a string). Whether spec links should be typed `value` objects
instead of notes is open (section 11); notes were chosen because a note's `target` is a real dependency edge, which
impact analysis needs and a `value` does not give.

## 5. The sugars, each with its rewrite and inverse

Notation: `⟦t⟧` is the object a term denotes. A sugar is **total** if print is defined on every object that has the
canonical form and **invertible** if parsing print's output gives that object back. For every sugar the fallback is the
canonical term, which every parser accepts, so a case where the sugar does not apply costs readability, never an
object.

Four of the sugars read types. They use one shared elaboration function with expected-type pushdown, built on
`Noema.Check.infer`, `checkArgs` and `checkAlts` (already in `Noema/Core/Check.lean`; the pushdown driver is new
library code, not a kernel change). The pushdown contexts are fixed and listed: the declared result of an equation, a
function's parameters at an application of a reference, the fields of a `con`, the branches of `ite`/`case`, the body
of `letE`, a primitive's parameters, and operands of an operator.

| # | Sugar | Rewrite | Inverse (the printer) and fallback |
|---|---|---|---|
| S1 | **Binder names.** Variables are names | name to de Bruijn index by lexical scope; the names are recorded in `<id>#names` in binder pre-order (`fn`: self, arg; `letE`: var; `case` alt: fields in order); a binder never referenced is recorded as `_` | print from the note; if the note is absent print `X<depth>`; if a recorded name is shadowed where it is referenced, print that occurrence as `#k` (the de Bruijn index), which always parses. `_` for unused makes the note a function of the definition, so parse then print is exact |
| S2 | **Equations with pattern heads** | `f(P1..Pn) := B` becomes `fn` nested `n` deep, with the argument types and result types read from the `def` signature. Patterns: a variable, or a constructor pattern `C(Q..)`. A **refutable** pattern (type with more than one constructor) may occur at the top of at most one argument and needs one clause per constructor in constructor order (a `case` on that argument). **Irrefutable** patterns (single-constructor type) may nest anywhere and become single-alternative `case`s in argument order | strip the maximal run of `fn`s whose self binders are unused; then, if the body is a `case` on an argument with 2 or more alternatives and the scrutinee argument is not otherwise referenced, print one clause per alternative; else if the body begins with single-alternative `case`s on distinct arguments in ascending order, print them as nested patterns; else print `f(X1..Xn) := B`. A function using its own self index prints as the canonical `fn(Self, Arg, Dom, Effs, Cod, Body)` for that level. Anything outside the stated shapes (a non-exhaustive clause set, an overlapping pattern, a nested refutable pattern) is a parse refusal (`lang.pattern_shape`) and prints, when it arises from objects, in the explicit `case` form |
| S3 | **Operators on primitives** | `A + B` becomes the primitive named by the operator and the common type of the operands (`int.add`, `u8.add`, `f32.add`, ...); `A < B`, `==`, `and`, `or`, `\+`, `>>`, `-`(unary). A bare numeric literal takes the type of the other operand; two bare literals are `int` | print the operator form iff the primitive is in the operator's family and both operands synthesize the same type; otherwise print the dotted-name call `u8.add(A, B)`. Primitive names are `<type>.<op>` generated from the `Prim` constructors (`iBin op w`, `iCmp op w`, `fBin`, `iConv src dst` as `u8.as_u32`, `iOfInt` as `u8.of_int`, array families as `arr.len(T, A)` with the type parameters first). An operator with no primitive (for example `>=` on `int`, which has only `intLt`, `intLe`, `intEq`) is not sugar there; no operand is swapped |
| S4 | **Constructor names.** `Mk(A, B)` for `con t targs k [A, B]`; patterns and nullary constructors the same | the constructor name is resolved against the type from the pushdown context (so `targs` are read from the expected type too); `T:Ctor(args)` is the explicitly qualified form for when no type is pushed down, for example the value of an `is` binding. In a `case`, alternative `k` is written `Ctor_k(X..)` by name in constructor order | print the elided form iff the pushdown type of that position equals the `con`'s type with its arguments and the name is not bound in scope; else the qualified form; for an alternative whose scrutinee type cannot be synthesized, `'#k'(X..)` |
| S5 | **Literal elision.** `17` for a typed literal | an integer literal with a fixed-width expected type is that width's literal; an integer with an `int` expected type, or no expected type, is `lit (int n)`. Other literals: `f32(1.5)`, `char(0x41)`, `bytes(0x..)`, `i32(-5)` (signed reading of the stored two's-complement pattern); `u128(Lo, Hi)` is `u128(0x...)` | print bare iff the pushdown type equals the literal's type, else the wrapped form. Floats print as the shortest decimal that reads back to the same bit pattern (round to nearest even) and `f32(bits:0x7FC00000)` for NaN and the infinities. This pair is the one place sugar relies on a numeric algorithm: a named obligation (section 11) |
| S6 | **Conditional chains.** `( C1 -> T1 ; C2 -> T2 ; E )` | right-nested `ite C1 T1 (ite C2 T2 E)` | print `ite` in else position as another arm |
| S7 | **Let sequences.** `X is V, Body` | `letE V Body` with `X` bound at index 0 | print a `letE` chain as `is` clauses joined by `,`; the last term is the result |
| S8 | **Relative atoms.** `$palette.len` | the home prefix of the file (`module eid.`) followed by `.` and the atom | print `$rest` iff the id starts with `home + "."`; otherwise the full atom or quoted atom |
| S9 | **Declarators.** `type`, `def`, `contract`, `property`, `note`, `command`, `module`, `effect`, and the `Id :: Shape` form | each is a fixed term to canonical term map (section 4.2). Comments are not accepted by `noema lang fmt` (it refuses with `lang.comment`, offering to convert a comment into a `doc` note), because a dropped comment is lost information | print the declarator whose kind and role match; one clause per object |
| S10 | **Array literals.** `[A, B, C]` where an array is expected | `arrPush (arrPush (arrPush (arrEmpty T) A) B) C`, `T` from the expected type | print a chain of `arrPush` rooted at `arrEmpty` as a literal; any other `arrPush` use stays a call |
| S11 | **Holes and refusals.** `hole(T)`, `refused(T, "code")` | `fail T "hole"`, `fail T "refused:code"` | print a `fail` whose message is exactly `hole` or starts with `refused:` in the sugared form; any other `fail` is the canonical `fail(T, "msg")` |

### 5.1 The exactness statements

Let `S` be a snapshot, `print(S, id)` the text of the clause(s) of `id` and of its derived notes, and `parse(S, text)`
the list of `put` operations the text denotes (dependency order inside a file is by clause order, as for `.nmseed`).

- **T1 (objects to text to objects).** For every object `o` at `id` in `S`: `parse(S, print(S, id)) = [put id o] ++ puts of
  the derived notes of id`. Hence `contentIdOf` is equal for every object and `snapshotId` of a re-committed store is
  equal. This holds for *all* objects, ill-typed drafts included, because every sugar has a canonical fallback and the
  fallbacks are context-free.
- **T2 (text to objects to text).** For text in the printer's image (`noema lang fmt` output): `print(parse(text)) = text`
  byte for byte. For other text that parses, `parse(print(parse(text))) = parse(text)`: the same objects and ids; only
  layout and sugar choice are normalised. The criterion's literal reading "parse, then print, gives identical text"
  therefore holds on formatted text, which is also how every formatter's guarantee reads; unformatted text can differ in
  layout only, never in objects.
- **T3 (names do not change ids).** `contentIdOf` of a `defn` does not depend on any name; changing `<id>#names` is a
  one-note, annotation-class transaction (`Noema.Txn.ChangeClass.annotation`) with no obligations. A type's constructor
  names are part of the type object and therefore of its id; a renamed constructor changes that one object and the text
  of every user, and no user's id.
- **T4 (context).** `parse` of a file against a snapshot that lacks a type or constructor it names refuses with
  `lang.unknown_ctor` or `lang.unknown_ref` and writes nothing. Resolution reads only objects the file's own clauses or
  the snapshot hold; it never reads a mutable global.
- **T5 (determinism).** `print` and `parse` are pure; layout is a pure function of the object (a Wadler-style printer at
  width 100, four-space indent, one arm per line in conditional chains).

What the proofs rest on: `Canon.encObject` is injective (proved, `encodeSnapshot_injective`), so T1 is a statement about
`Expr`/`Ty` equality, decidable. The sugars S2 to S5 and S10 need a Lean proof of `parse(print(e)) = e` per rule (the
fallbacks make the statement true for every `e`); the gate for all of them, before any proof exists, is a round trip
over a whole store (section 11).

## 6. Holes and refusals

- **Hole.** `hole(T)` is `fail T "hole"`. This is the representation the composition round recommends
  (`composition-synthesis.md` section 7.2: holes as `fail`-bodied definitions plus a marker). The marker is derived: the
  parser adds `<id>#holes`, a note listing the paths of the holes, so the author writes nothing extra and the text
  round-trips. The commit rule the composition round proposes (a marked hole reachable from a non-goal branch is
  refused) applies unchanged. Example: `$ui.is_saving(_) := hole(bool).` in `ui-status.nm`.
- **Refusal in a body.** `refused(T, "code")` is `fail T "refused:code"`, a definition that exists but whose body is a
  named refusal (the Rust translation's pattern).
- **Refusal of a unit.** When the spec-to-Noema translation cannot produce a unit it emits no definition and writes a
  `refused(Code)` note on the spec object (`eid.spec.<slug>#refused`), so "what is not translated and why" is a query:
  `refusal(Spec, Code) :- note_kind(Spec, refused, Code).`
- **Language errors** are named, with the clause and position: `lang.unknown_ctor`, `lang.unknown_ref`,
  `lang.reserved_namespace`, `lang.pattern_shape`, `lang.ambiguous_operator` (operands whose types differ or cannot be
  synthesized), `lang.note_schema`, `lang.comment`. Each is a refusal of the whole file; nothing is committed.

## 7. The Eidovra slices

All six are in `docs/proposals/noema-lang-b/`. They are `.nm` files and parse as terms under the stated grammar:

```
python docs/proposals/noema-lang-b/termcheck.py docs/proposals/noema-lang-b/*.nm
```

`termcheck.py` checks the term grammar and operator table only. It does not elaborate into objects, so type-dependent
claims in this section (that each definition checks, that the sugar choices are the printer's) are not mechanically
verified here; they are the first thing the implementation tests (section 11).

### 7.1 Measurements

| Slice | File | Bytes | Lines | Lexical tokens | Clauses | Content |
|---|---|---|---|---|---|---|
| RAS palette model | `ras-palette.nm` | 3,918 | 87 | 972 | 42 | 9 types, canonicalise, `Palette::new` (1..=256), `default_palette` for three modes, `indexed_to_rgba`, ramp checker, 2 contracts (AC-RAS-020.1, AC-RAS-020.4), 2 evidence |
| `cmd:sprite.create` and gating tests | `sprite-create.nm` | 7,264 | 135 | 1,627 | 65 | 21 types (sprite, frame, layer, cel, ids), size/name/ratio/budget validation, `create`, error codes, 3 contracts (AC-ASE-498.1, 498.2, 497.1), 3 evidence, gate and link notes |
| one query | `query-job-list.nm` | 1,570 | 36 | 380 | 22 | `qry:job.list`: limit check, status filter, take, via `arr.fold` |
| one effect | `effect-wake.nm` | 1,807 | 39 | 464 | 23 | finalisation wake rule (REQ-ARCH-045), `Effect`, host command schema, lowering to host commands |
| one UI view-model function | `ui-status.nm` | 1,112 | 26 | 212 | 12 | `ui:statusbar.app` from `AppStatus`, with a hole |
| one numeric / renderer function | `render-over.nm` | 2,610 | 61 | 719 | 29 | `div255`, `mul255`, `divr`, Normal source-over (compositing section 8.3), luma, 2 contracts |
| **Total** | | **18,281** | **384** | **4,374** | **193** | |

Clause kinds across the six files: 41 `type`, 47 `def` signatures, 61 equations, 7 `contract`, 7 `evidence`, 1 `command`,
23 `note`, 6 `module`. The 103 primary objects (41 types, 47 definitions, 7 claims, 7 evidence, 1 command schema) come
with 23 link notes, plus derived `names` notes. Mean clause size is 95 bytes. Token counts are lexical tokens of the
language, not model tokens (about 3.2 bytes per model token would put the whole set near 5,700; an estimate).

For scale only: the existing JSON-RPC route (`tools/eidovra-spec/slice.py`) spends 8,824 bytes of builders and objects on
a smaller palette-plus-create model that has no test claims, no spec links, no binder names and a counter-only sprite.

### 7.2 Sugared against canonical (measured on two definitions)

| Definition | Sugared (bytes) | Canonical terms including the `names` note (bytes) | Ratio |
|---|---|---|---|
| `$palette.len` | 94 | 191 | 2.03 |
| `$colour.canonicalise` | 147 | 347 | 2.36 |

The canonical forms were written by hand following section 4.1 (they are in the section 4.1 example for the first). Two
definitions is a sample, not a measurement of the whole set; the ratio widens with nesting depth, since canonical terms
repeat `adt(eid.Palette,[])` at every binder and constructor.

### 7.3 Excerpts

The RAS palette constructor (`ras-palette.nm`); note the type-driven elision of constructors and literals, and that the
ordinary Prolog clause shape carries the whole definition:

```
def $palette.new :: array($PaletteEntry) -> $PaletteResult.
$palette.new(Es) :=
    N is arr.len($PaletteEntry, Es),
    (   N == 0  -> Err("palette.min_size")
    ;   256 < N -> Err("palette.size_limit")
    ;   Ok(Palette(arr.map($PaletteEntry, $PaletteEntry, Es, $palette.canonicalise_entry))) ).
```

The default palette is a multi-clause definition with a refutable pattern on the colour mode and an irrefutable nested
pattern (`PaletteIndex(T)`):

```
def $palette.default :: $ColorMode -> $Palette.
$palette.default(Rgba())      := Palette($palette.ramp(0, arr.empty($PaletteEntry))).
$palette.default(Grayscale()) := Palette($palette.ramp(0, arr.empty($PaletteEntry))).
$palette.default(Indexed(PaletteIndex(T))) :=
    R is $palette.ramp(0, arr.empty($PaletteEntry)),
    (   T < 16
    ->  Palette(arr.set($PaletteEntry, R, u8.to_int(T), PaletteEntry(Rgba8(0, 0, 0, 0), None())))
    ;   Palette(R) ).
```

`cmd:sprite.create`'s handler, validation first in the order of the spec's Errors line (`sprite.md` section 1):

```
$sprite.create(Document(Next, Sprites), SpriteCreate(Name, Size, Mode, Ratio, Bg)) :=
    (   \+ $sprite.size_ok(Size)   -> Refused(InvalidSize())
    ;   \+ $sprite.name_ok(Name)   -> Refused(InvalidName())
    ;   \+ $sprite.ratio_ok(Ratio) -> Refused(InvalidPixelRatio())
    ;   $sprite.pixels(Size, Bg) > 67108864 -> Refused(PixelBudgetExceeded())
    ;   Created(
            Document(Next + $sprite.id_count(Bg),
                     arr.push($Sprite, Sprites,
                         Sprite(Id(Next), Name, Size, Mode, Ratio, $palette.default(Mode),
                                [Frame(Id(Next + 1), 100)], [Id(Next + 1)],
                                [$sprite.layer_for(Next + 2, Bg)], [Id(Next + 2)],
                                $sprite.cels_for(Next, Size, Bg)))),
            SpriteReceipt(Id(Next), Id(Next + 1), Id(Next + 2))) ).
```

Its gate and links, and one gating claim (the table test of REQ-ASE-498; the tests of REQ-ASE-497 and 499 follow the
same shape):

```
contract $'AC-ASE-498.1' ::
    $test.size_case(0, 1, false) and $test.size_case(1, 0, false)
    and $test.size_case(65536, 1, false) and $test.size_case(65535, 256, true)
    and $test.size_case(4096, 4096, true) and $test.size_case(4097, 4096, false).
note $sprite.create :: gate(['TEST-ASE-400', 'TEST-ASE-403', 'TEST-ASE-406',
                             'TEST-ASE-497', 'TEST-ASE-498', 'TEST-ASE-499']).
evidence($'TEST-ASE-498@AC-ASE-498.1', $'AC-ASE-498.1', decide(1000000)).
```

The gating TEST ids of `cmd:sprite.create`: it satisfies REQ-ASE-400, 401, 404 (`sprite.md`), whose tests are
TEST-ASE-400 (structural consistency), TEST-ASE-403 (id uniqueness across undo) and TEST-ASE-406 (limits table), and it
sits under REQ-ASE-497, 498, 499 with TEST-ASE-497, 498, 499. Of these, TEST-ASE-498 and the size part of 406 are
written in full; TEST-ASE-497 is written with two holes (`$test.gen_args`, `$test.sprite_valid`) because the spec gives
no generator and `qry:sprite.validate` is not in the slice; TEST-ASE-400, 403 and 499 are named in the gate but have no
claim here (section 7.5).

The UI view-model function (`ui-status.nm`) is a pure function from `AppStatus` to a typed `StatusSegment`; the
`Saving…` condition is a hole, because `AppStatus` has no field that says a save is running:

```
def $ui.is_saving :: $AppStatus -> bool.
$ui.is_saving(_) := hole(bool).
```

The numeric function (`render-over.nm`) is all `u32` arithmetic on widened `u8`, no division by a variable that can be
zero, no float:

```
$raster.over(Rgba8(Rs, Gs, Bs, Asrc), Rgba8(Rb, Gb, Bb, Abk), CelOp, LayerOp) :=
    As is u8.as_u32($raster.mul255($raster.mul255(Asrc, CelOp), LayerOp)),
    Ab is u8.as_u32(Abk),
    (   As == 0 -> Rgba8(Rb, Gb, Bb, Abk)
    ;   A is As + $raster.div255(Ab * (255 - As)),
        D is 255 * As + Ab * (255 - As),
        Rgba8(u32.as_u8($raster.over_channel(As, Ab, u8.as_u32(Rs), u8.as_u32(Rb), D)),
              ... ) ).
```

### 7.4 What each slice shows about the language

- The two holes (`$test.gen_args`, `$ui.is_saving`) are written, not hidden: a goal with a typed hole is ordinary text.
- Recursion is by `ref` (`$palette.ramp`, `$sprite.no_control`); the self index appears only in the canonical `fn` form.
- Higher-order use (`arr.map`, `arr.fold` with a partially applied function, `$job.take(Want, Limit)`) needs no lambda
  syntax in any slice. A lambda remains the canonical `fn(Self, X, Dom, Effs, Cod, Body)`; I did not find a use for a
  shorter spelling and added none.
- Exhaustive claims over finite types (`all(T: u8, ...)`, `all(N: u16, ...)`) use `decide` evidence, which the kernel
  checks by enumeration; claims over `u16` index spaces stand in for the spec's "random" tests (section 8.2).

### 7.5 What could not be expressed

Each item is a gap in the language, the kernel, or the spec, not hidden by a stub.

1. **Ordered maps and vectors.** `OrdMap`, `Vector` and `Id<T>` as specified are named refusals in the WG-6671 load.
   The slices use sorted arrays of records (`Sprite.frames`, `Sprite.layers`, `Document.sprites`) and `Id(u64)` with a
   phantom parameter. This loses the O(log n) bound and the map invariants, which then become claims. It is correct but
   not the spec's data structure; `OrdMap` as ordinary Noema definitions (a balanced tree plus its laws) is the
   uniform fix and is a library task, not syntax.
2. **128-bit ids.** `Id<T>` layout (ADR-0015 lists it as a dependency) is `u64` here and `u128` for `JobRecord.job`;
   which one the emitted Rust uses is the spec's decision.
3. **Private fields and smart constructors.** `Palette::new` returning a validated value, `PaletteName::new`, and the
   invariants INV-RAS-010 and INV-RAS-020 are enforced in Rust by privacy. The kernel has no visibility. The slices state
   the invariants as claims; nothing stops a user constructing `Palette([])` directly. A named-constructor or
   refinement-type feature would be a kernel proposal; not made here.
4. **`PixelBuffer`.** The tiled, mode-dependent pixel store of `raster/pixel-buffer.md` is replaced by a uniform-image
   placeholder (`PixelBuffer(width, height, fill)`); the sprite subset omits tilemaps, tilesets, tags, slices, grid,
   guides, user data and the full `BlendMode` enumeration. The slice is a vertical cut, not the whole `Sprite`.
5. **Rich host commands.** The gate admits only `int`, `str` and `path` fields. The Eidovra `cmd:` payloads (enum
   `ColorMode`, `Option<Rgba8>`) cannot be a `cmdschema` command, as the WG-6671 report already shows (216
   `payload-field-type`, 187 `payload-field-shape`). The effect slice shows the only available route: the program emits
   *flat* host commands and a pure `lower_effect` function flattens its rich `Effect`. Whether the *inbound* agent-facing
   commands should use the same flattening is an owner decision (section 11).
6. **Random tests.** AC-ASE-497.1 ("300 random creates") needs a generator of `SpriteCreate` from a seed. The spec has
   seeds and streams (`architecture/seeds.md`) but defines no generator per type. The slice uses `all(Seed: u16, ...)`
   over a hole `$test.gen_args`. The same applies to the 10,000 random strings of AC-RAS-020.2, not written.
7. **Claims the slice omits.** TEST-ASE-400 (structural consistency over generated sprites), 403 (id uniqueness across
   undo; needs the undo model) and 499 (pixel budget over command sequences) have no claim: they need the whole
   command set and `qry:sprite.validate`. TEST-ASE-499 is also vacuous for create alone (section 8.2).
8. **Floating-point transcendentals** (WG-6582) are not in any slice; the renderer slice is integer-only on purpose
   (ADR-0016 makes the canonical pixel pipeline integer).
9. **The seven `decide` evidences** are written, not checked: no engine was run, and whether `decide` accepts a claim
   over `u16` with array construction inside (fuel) is untested. The evidence for AC-ASE-497.1 cannot be `proven` until
   its two holes are filled, which is how a goal with holes should behave.

## 8. The mechanical translation, spec store to Noema

### 8.1 Rules over the WG-6671 store

The input is the store WG-6671 builds: every definition as a `note` `eid.spec.<slug>` with its record (kind, name,
fields, Rust block, prose hash, `file:line`). The output is a set of `put` operations. The rules are Datalog rules over
a base relation family `spec(...)` read from those notes (the engine is `Noema.Query.Datalog`, `query-datalog.md`; the
base relations are a small addition), and a fixed *emitter* per rule that prints the clause. A rule that does not fire
writes a `refused(Code)` note instead (section 6). Rule names are descriptive; none is numbered.

| Rule | From | To |
|---|---|---|
| `type-struct` | `type:` record whose Rust block is `struct S { f: T, .. }` over translatable `T` | `type $S :: S(f: T, ..).` one constructor named like the type; field names to `names` |
| `type-newtype` | `struct N(T)` | `type $N :: N(T).` |
| `type-enum` | `enum E { A, B(T), C { x: T } }` | `type $E :: A() \| B(T) \| C(x: T).` |
| `type-generic` | `<A, B>` on any of the above | head variables; `tvar` indices by order |
| `ty-map` | Rust type to `Ty`: fixed-width integers and `bool`, `char`, `f32`, `f64`, `String`/`SmolStr` to `str`, `Vec<T>`/`Vector<T>` to `array(T)`, `Option<T>`/`Result<T,E>` to the library ADTs, `Id<T>` to `$Id(T)`, tuples to a generated product type | `usize`/`isize` and `OrdMap` are unresolved today (section 8.2) |
| `error-enum` | the `Errors:` line of a `cmd:`/`qry:` and the `err:` table (`errors.md`) | `type $<Cmd>Error :: ...` plus `$<cmd>.error_code` mapping each constructor to its `err:` string, from the table |
| `cmd` | `### cmd:ns.name` with Payload, Result, Errors | payload type, result type (`Created(State, Receipt) \| Refused(Error)`), `def $ns.name :: State -> Payload -> Result.` |
| `qry` | `### qry:ns.name` with Parameters, Result, Errors | the same shape with a result sum |
| `satisfies-link` | `Satisfies:` / `Statement` references | `note $def :: satisfies([...]).` |
| `surface-link` | `Surfaces:` | `note $def :: surface([...]).` |
| `ac-claim` | `#### AC-...` with a formal criterion (exhaustive, unit, round-trip) | `contract $'AC-..' :: Stmt.` where `Stmt` is read from the criterion by the formula rules below |
| `test-evidence` | `### TEST-...` `Verifies:` and `Method:` | `evidence($'TEST-..@AC-..', $'AC-..', E).` plus `note $'AC-..' :: verifies([..]).`; `E` is `decide` for exhaustive methods, a bounded-input list for sampled ones |
| `gate` | a command's `Satisfies` REQs, their ACs and the tests that verify them | `note $def :: gate([...]).` |
| `const-limit` | named constants and limit tables | `def $name :: T.` constants |
| `formula` | a fenced block in the spec's own Rust subset (`colour-modes.md` section 8.2, `compositing.md` sections 8.1 to 8.3, `palette.md` section 8.8) | a definition whose body is the block translated expression for expression |
| `ui-surface` | a `ui:` row of a table (`panel-registry.md` section 2) | a view-model type and an empty definition `def $ui.<name> :: Model -> View.` with a hole body (the table is data, the function is authored) |

### 8.2 What is mechanical and what is not, with the passages that need clarifying

The rules above are mechanical for *types, signatures, errors, constants, links and the test structure*. They are not
mechanical for **behaviour stated in prose**, which is most of it: only 41 of the 480 `### cmd:` sections carry a
`**Semantics**` paragraph, and the rest state behaviour in other prose (the status-bar table, the numbered finalisation steps). The sprite create
handler, the wake rule and the status text were authored from prose in the slices; the prose is the oracle and the
`assumes` notes mark every place the author had to decide. Making them mechanical is a spec edit, and the proposal is one
uniform edit: give each `cmd:`/`qry:` a **decision table** (an ordered list of `condition -> outcome` rows over the
payload and state), and give each `ui:` surface a **text table** (condition, text) with an explicit precedence column.
Then `cmd`, `qry` and `ui-surface` rules produce the whole `defn`, not a signature. That edit changes no behaviour.

Passages that need clarifying, with ids (these are the `assumes` keys used in the slices):

| Key | Passage | The question |
|---|---|---|
| `create-check-order` | `sprite.md` section 1 `cmd:sprite.create` Errors; REQ-ASE-404, AC-ASE-404.1 | The order of validation when several apply (a 0 x 0 sprite with an empty name). The slice follows the Errors line |
| `create-id-order` | REQ-ASE-401, AC-ASE-401.1, ADR-0152, `data-model/identity.md` | The order and rule of id allocation for sprite, frame, layer, cel. Byte-equal states between the emitted Rust and the reference machine need it. The slice allocates sprite, frame, layer, cel from one counter |
| `create-background-colour-mode` | `sprite.md` Semantics "converted ... by the boundary" (ADR-0453) | What `Option<Rgba8>` background means when the mode is Grayscale or Indexed: the core receives an `Rgba8` and a cel in the mode's pixel type, so who converts is unspecified. The slice stores the colour unchanged |
| `create-budget-unreachable` | REQ-ASE-499 against REQ-ASE-498 | `err:sprite.pixel_budget_exceeded` is listed for create, but a new sprite is at most 16,777,216 pixels against a 67,108,864 budget, so the error cannot occur. Either the budget is per document, or the code should be dropped from create's Errors line |
| `status-app-precedence` | `panel-registry.md` section 2, row `ui:statusbar.app`; REQ id for the status bar | Four texts (`Ready`, `Unsaved changes`, `Saving…`, `Quitting…`) and no precedence. The slice uses Quitting, Saving, Unsaved, Ready |
| `status-app-saving-source` | same row; `qry:app.status` fields | `AppStatus` has no saving field; `Saving…` needs a source (a job kind, a session flag) |
| `job-list-order-and-ids` | `queries.md` `qry:job.list`, REQ-ARCH-051; `state-model.md` section 2 | "ascending `JobId`" requires the job table to be a sorted structure (`OrdMap`, unresolved) and `JobId` to be an ordered 128-bit id; the slice assumes a sorted array |
| `finalise-timers` | `transition.md` section 2.3 step 1; AC-ARCH-045.1 | `earliest` is a minimum over a `timers` map and `WAKE_SOURCES`, a trait-object list; the slice takes the two optional minima as arguments. Needs `WakeSource` as data |
| `divr-domain` | `compositing.md` section 3 (`divr` over `i32`, `div_euclid`); AC-RAS-031.6 | Every call has a non-negative numerator, so unsigned division equals the signed one; the slice uses `u32`. The spec should state the domain so the translation need not prove it |
| `usize-width` | `contracts.md` numerics | `usize`/`isize` width on wasm32 versus native; the kernel needs one width |
| `random-tests` | AC-ASE-497.1, AC-RAS-020.2, `architecture/seeds.md` | No generator per type is defined, so "N random" tests have no translation. A rule "every type that appears in a property test has a stream generator `gen_T: Seed -> u64 -> T`" would make them mechanical |
| `emit-shapes` | `crate-graph.md`; ADR-0015 | Which type becomes a Rust `struct` and which an `enum`, and which functions are public: today a convention (section 9) |

## 9. How a program reaches Rust, WGSL and the trusted host

The language adds no new emitter; it fixes what the emitters read. The path is:

1. **Parse and commit.** `noema lang commit eid/*.nm` parses against the snapshot (T4) and commits the `put`s as one
   transaction (`txn.commit`, the existing API). The kernel checks each definition, authority and obligations; the gate
   `requiredProps` of a command come from its `gate` note. WG-6584's "authoring surface that scales" is this step.
2. **Closure.** A build is a root set closed under `SemObject.deps`: for the application the roots are
   `eid.app.step : State -> Input -> StepResult` (state and the `host.Command` list it emits), `eid.app.view : State ->
   ViewModel`, and each shader entry. The root set is the build manifest; today a `note` of kind `emit`, and a typed
   `value` is the alternative (section 11).
3. **Rust (WG-6288 target contract, WG-6291 emitter).** The emitter lowers the closure to a Rust crate. Contract
   requirements this language relies on, to be fixed in WG-6288: (a) type shape: a type with one constructor named like
   its id's last segment is a `struct` whose fields are the `names`-note field names; any other type is an `enum` with
   the constructor names as variants; (b) id to path: `eid.palette.new` is `palette::new`, a capitalised last segment is
   a type, a `host.` id is the host crate's; (c) `array` is a persistent vector with in-place update under unique
   ownership; (d) no `perform` is reached from the core (effects are data), so no effect-handler lowering is needed;
   (e) fixed-width wrapping arithmetic is the kernel's; and (f) agreement of the emitted crate with the reference machine
   on the claims' evidence inputs is the test harness (ADR-0015 Consequences).
4. **WGSL (WG-6580).** Definitions marked `emit(wgsl(function))` or `emit(wgsl(entry(...)))` lower to WGSL. The
   language-side requirement is only that those definitions stay inside the target's fragment (here: arithmetic on
   `u32`; `u8` operands widened with `u8.as_u32` as the slice does, so the WGSL target needs no 8-bit type). Agreement of
   the WGSL result with the reference machine over the `decide` inputs is the evidence. Elementary float functions
   (WG-6582) are needed only by physics, animation and synthesis, none of which the slices touch.
5. **Trusted host (WG-6581, WG-6583).** The host crate is hand-written Rust, listed in the trusted base, that depends on
   the emitted crate's types. Its contract is four things, all data on the Noema side: `step` returns commands, and the
   gate filters them against the `command` schema (default deny, `Noema.Gate.filter`); `view` returns a typed
   `ViewModel` ADT that egui renders (the status-bar function is the model for every `ui:` surface); input events become
   `Input` constructor values built by the host; and the host provides the effects' executors (timer, storage, GPU
   submit). Nothing in the language is host-specific; a new host capability is a new `command` alternative and a
   `lower_effect` clause.

Dependencies, by key: this language needs **WG-6584** (it is the authoring surface and replaces the API-JSON builders);
the emitted application needs **WG-6288** then **WG-6291** (Rust), **WG-6580** (WGSL), **WG-6581** and **WG-6583** (host
and view model); **WG-6582** for float work; **WG-6579** is the umbrella. The slices need none of the emitters to be
written and checked, and are blocked from *emission* by the same keys as the existing slice.

## 10. Minimality

| Count | Value |
|---|---|
| Lexical token classes | 4 (var, atom, number, string) |
| Syntactic productions | 6 |
| Operators (reserved) | 40, of which 28 appear in the slices |
| Declarator clause shapes with sugar | 8 (`type def contract property note command module effect`); evidence uses the canonical term |
| Expression formers (the kernel's own) | 12 |
| Sugars | 11 |
| Note schemas | 10 (8 authored, 2 derived) |

The sugars are not equally earned. Ordered by how much text each removes in the slices, with the first measurement of
the effect of each being the very first step of the implementation (section 11):

| Sugar | Earned by | Cut first if the owner wants fewer |
|---|---|---|
| S1 binder names | Without it every variable is `var(3)`; unreadable | never |
| S2 equations | the shape of every function; also replaces `case` boilerplate | never |
| S4 constructor names, S5 literal elision | remove `adt(...)`/`lit(u8(..))` noise; the 2.0 to 2.4 factor | S5 before S4 |
| S3 operators | arithmetic and comparison in nearly every body | keep |
| S9 declarators | readability of the clause head | keep |
| S6, S7 | conditionals and lets | keep |
| S8 relative atoms | saves about 4 bytes per id use; the only sugar that is pure convenience | first |
| S10 array literals | 16 pushes become one list; shorter claims | second |
| S11 holes | hole in text is the goal-statement mechanism | keep |

To count what the typed sugars cost: S3, S4, S5 and S10 together need the pushdown elaborator; S1, S2, S6 to S9 and S11
are syntactic or need only the binder structure. A minimal variant has S1, S2, S6, S7, S9, S11 and the canonical term
for everything typed; it is the fallback that always exists, at the 2.0 to 2.4 times size.

## 11. Departures from the stance, risks, and the first checks

**Departures from "store-first, sugar only where invertible".**
1. Print and parse take the snapshot as an argument (T4). A purely textual correspondence is impossible once constructor
   names and operator overloads are written, because `con t targs k` stores an index and `iBin op w` stores a width. The
   canonical form remains context-free and always accepted.
2. Text identity is "on formatted text" (T2), not "on all accepted text".
3. Comments are not language text; a `doc` note replaces them (S9). This is a deliberate loss of the `%` comment, which
   the existing `.nmseed` also has no use for, and the Datalog engine (`query-datalog.md`) does.
4. Binder names are a derived note, not part of the definition (S1, T3). The alternative that puts names inside `Expr`
   would change every content id and is a kernel change, rejected.

**Risks, most to least serious.**
1. *The typed sugars are the whole risk.* Parser and printer must agree on expected-type pushdown. Mitigation: one shared
   function, the canonical fallback, and the gate below. If it fails, the language is still complete in canonical form.
2. *Coupling emitted Rust to view-level names.* The `names` notes (field names, binder names) shape generated code
   while not changing identities, so a rename changes the build output with no definition change. The build hash must
   include notes of the closure; WG-6288 must state whether it does.
3. *Prose semantics.* The language cannot make the spec mechanical; only a spec edit can (section 8.2). If it is not
   made, authoring from prose is the work, and the `assumes` notes are the audit trail.
4. *Ryu-style float print/parse* (S5) is a named numeric obligation; a float literal that does not round-trip must fall
   back to the `bits:` form, and the printer must check it.
5. *Whole-spec scale.* 14,009 definitions; 480 type ADTs, 185 commands already in the store. The translation rules are
   per kind; scale is a function of how many definitions have decision tables, not of the language.

**First checks, in dependency order (each is a test or a measurement, no schedule implied).**
1. Elaborate the six `.nm` files to objects and `expr.check` each (this resolves every typed claim in section 7).
2. Print every definition of the existing 19,984-object Eidovra store, parse the result, and compare `snapshotId`
   (T1 over a real store), with the number of definitions that fall back to canonical form per sugar. That number is the
   ledger of section 10, measured.
3. Count the `assumes` notes after a full translation of one spec area.
4. Run the seven `decide` evidences; record which exceed fuel.
5. Measure the canonical/sugared ratio over the whole store, not two definitions.

**Owner decisions this proposal asks for.**
- Whether spec links stay `note`s (an edge to the target, free-form text parsed by schema) or become typed `value`
  objects (checked by `DataVal`, no edge). Recommendation: notes.
- Whether the build manifest (`emit`) is a note or a typed value. Recommendation: a typed `value`, decided with WG-6288.
- Whether host commands for the inbound (agent-facing) `cmd:` vocabulary flatten rich payloads to `int/str/path` fields
  by a stated rule, or the gate schema grows richer field types (kernel). The effect slice assumes flattening.
- Whether to drop S8 and S10 to hold the sugar count at nine.
- Kernel: none required. Not proposed here, listed because they came up: field names in `CtorDecl`; a visibility or
  refinement-type notion for smart constructors; an `OrdMap` library.

## 12. Files

- `docs/proposals/noema-lang-b.md`: this note.
- `docs/proposals/noema-lang-b/ras-palette.nm`, `sprite-create.nm`, `query-job-list.nm`, `effect-wake.nm`,
  `ui-status.nm`, `render-over.nm`: the six slices.
- `docs/proposals/noema-lang-b/termcheck.py`: the grammar and size checker described in section 7.
