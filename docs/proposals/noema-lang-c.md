# The Noema language, proposal C: spec-first clauses (WG-6688)

Status: proposal, one of three independent designs in the WG-6688 round. Nothing is built; the slices were
translated by hand and are not machine-checked (no parser exists), so every figure below that depends on
typing is a claim to be tested by the first parser, not a result. Slice sources are in
`docs/proposals/noema-lang-c/`.

Stance, as assigned: spec-first. Start from what Eidovra's specification actually says (state, commands with
preconditions and effects, queries, invariants, acceptance tests), design the smallest Prolog-derivative
language in which those statements are written directly, make the spec's own REQ/AC/TEST ids first-class, make
tests clauses, and show the compilation into Noema's layer-3 objects exactly. Section 12 says where the slices
showed the stance failing.

## 1. The idea in one paragraph

A Noema program is a set of clauses `Head :- Body.` The head names what the clause is; when it implements
something the spec names, the head **is** the spec id: `type:Palette`, `cmd:sprite.create`, `qry:palette.nearest`,
`ui:panel.palette_remap`, `err:palette.min_size`, `AC-RAS-020.4`, `INV-RAS-020`, `TEST-ASE-498`. Spec ids are a
lexical class, not strings, and the id maps to an `ObjId` by one rule (section 3), so the spec store (WG-6671's
`eid.spec.*` notes) and the program share one vocabulary and traceability is a query, not a convention. A
definition body is Prolog goals read as a let/if/match expression: `X = e` binds or destructures, `( C -> A ; B )`
branches, a chain `( P1 = S -> A ; P2 = S -> B )` matches. An acceptance criterion is a clause whose head is the AC
id and whose body is the claim; a test is a clause that lists the ACs it verifies; a command is gated by the tests
that verify it. Everything else the kernel stores (types, effects, machines, evidence, command schemas) has one
clause shape each. What the clauses cannot say is stated as a `refused(Id, Code, Why)` fact, so every gap in
the translation is data.

What this buys over writing the kernel objects by hand (the existing `slice.py`): the spec's structure
(ids, `Satisfies`, `Errors`, `Verifies`, `Surfaces`, `Undo`) lands as clauses with no judgement, and the checks
the spec makes by script (`specval.py`: every REQ has an AC, every TEST verifies existing ACs) become checks
the store makes on its own clauses.

## 2. Surface grammar

### 2.1 Lexical classes (7)

| Class | Form | Why it exists |
|---|---|---|
| ATOM | `[a-z][a-z0-9_]*` with `.`-joined segments; `'quoted'` for the rest | names, ctors, kernel prims (`u8.add`), ObjIds |
| SPECID | `REQ-RAS-020`, `AC-RAS-020.4`, `INV-..`, `TEST-..`, `ADR-nnnn`, `SCN-nn`, `WP-nn`, `DEF-..` and `kind:name` for kind in `type cmd qry err eff evt ui term` | first-class spec ids, written exactly as `identifiers.md` section 2 writes them |
| VAR | `[A-Z_][A-Za-z0-9_]*` | binders and type parameters |
| INT | `-?123`, `-?0xFF`, optionally suffixed `u8 u16 u32 u64 u128 i8 i16 i32 i64 i128`; floats are bit patterns `0x3f800000f32` | kernel `int` and the fixed-width family; no decimal float text, so no float printing rule |
| STRING | `"..."` with `\"`, `\\`, `\n`, `\t`, `\xHH` | kernel `str`; bytes are `0x"hex"` |
| PUNCT | `( ) [ ] { } , ; . :- -> = : / @ =>` | |
| comments | `%` to end of line is dropped; `%%` before a clause is prose attached to it as a note | prose is data (section 5.4) |

### 2.2 Productions (18)

```
 1 file      ::= clause*
 2 clause    ::= term '.'  |  term ':-' body '.'  |  ':-' term '.'        % fact, rule, directive (only scope/1)
 3 body      ::= goal (',' goal)*                                         % the last goal is the value
 4 goal      ::= term '=' term                                            % bind or destructure; pattern on the left
 5           |  '(' body '->' body (';' body '->' body)* ';' body ')'      % if-then-else chain
 6           |  '(' term '=' term '->' body (';' term '=' term '->' body)* ')'  % match, one alternative per ctor
 7           |  term                                                      % a value, call, test or claim leaf
 8 term      ::= VAR | INT | STRING | ATOM | SPECID
 9           |  (ATOM|SPECID) '(' term,* ')'                              % call, ctor, type application, prim
10           |  term ':' term                                             % annotation x: T, ctor qualification T:c(..)
11           |  term '{' term,* '}'                                       % explicit type arguments
12           |  term '.' ATOM                                             % projection of a struct field (no spaces)
13           |  '[' term,* ']'                                            % lists in declarations and value data
14           |  term '/' ATOM                                             % address of a ctor inside a type, in links
15           |  term '->' term                                            % result type in a definition head
16           |  term '@' term                                             % latent effect list on a result type
17 (rule 5 and 6 share the parenthesis; they differ at the first test: a test of the form  term '=' term  is a match)
18 (rule 2's directive is the only clause without a head)
```

Honest count: 16 numbered productions plus the two disambiguation notes, so **18 lines, 16 distinct productions**.

Justification, each one:

* 1, 2, 3: the Prolog clause. Without them there is no language. 2's directive is `:- scope(eid).`, a view parameter:
  ObjIds under the scope print bare (`colour.canonical` for `eid.colour.canonical`; `type:Rgba8` is the scoped
  `eid.type.Rgba8`).
* 4: let and destructuring. It is Prolog unification restricted to one direction: the side with fresh variables
  is the pattern. Both sides fresh, or neither, is a mode error (a refusal, not a guess).
* 5: `ite`. The Prolog if-then-else, flattened: `( c1 -> a ; c2 -> b ; e )` is `ite c1 a (ite c2 b e)`.
* 6: `case`. The kernel's `case` is exhaustive by construction (one alternative per constructor), so a match is
  written as the chain of unification tests in constructor order, and the checker refuses a missing or reordered
  alternative. The scrutinee is written in each test (verbose, but it keeps the form a Prolog disjunction).
* 7: the value goal.
* 8, 9: Prolog terms. `f(args)` is application `app`, a prim, a constructor, or a type application, resolved by the
  head's declared kind; names do not collide because prims live in reserved roots (`int bool str u8 .. f64 array
  bytes char unit`, an ObjId may not start with one) and constructors are always qualified in expressions.
* 10: `X: T` annotates binders; `T:c(args)` qualifies a constructor (`type:Rgba8:mk(R,G,B,A)`); patterns are
  unqualified because the scrutinee's type is known.
* 11: type arguments, optional (section 4.3).
* 12: projection. Derived form with an inverse (section 5.3); it is in the count because the spec's payloads are
  accessed by field in nearly every body (53 `.field` uses in the slices).
* 13: lists, used only in meta positions (type parameters, effect lists, claim binders, link targets, value data).
  Arrays have no literal; they are `array.push` chains.
* 14: `type:Effect/notify` addresses one constructor, so a link can say which `eff:` id a variant implements.
* 15, 16: a definition head `name(P: T, ..) -> R @ [effects]`. The kernel's `arrow` carries a latent effect list on
  every arrow, so the surface must be able to write it; no slice uses `@` because Eidovra's core is pure.

Reserved functors (meaning, not grammar): declaration clauses `type/1 effect/3 value/2 cmdschema/1 machine/3
transition/5 invariant/2 resource/3 foreign/5 note/2 object/2`; link facts `implements/2 errors/2 undo/3 surface/3
gates/2 evidence/2 refused/3 target/4`; claim leaves `forall/2 imp/2 and/2 obs_eq/2 verifies/n`; expression
forms `fn/.. perform/2 fail/2 hole/1`. These are an inventory of heads, each checked by the section 4 table, not
productions.

### 2.3 Deferred sugar (not in the grammar, measured cost)

Infix arithmetic (`A + B`, `A < B`) needs type-directed overloading of the width; the slices write `u32.add(A, B)`.
In the slices, 53 prim and ctor qualifications (`std.result:`, `std.option:`, `.to_int`) and 100+ prim calls would
change. A later layer can add an operator table with an inverse; it is left out because each operator needs its own
printing rule and width resolution, and the first version should not need an elaborator beyond name resolution.

## 3. Names and spec ids

* **ObjId rule.** A scoped atom `a.b` is the ObjId `eid.a.b`. A SPECID `kind:rest` is the scoped atom `kind.rest`, so
  `type:Rgba8` is `eid.type.Rgba8` (exactly WG-6671's `eid.type.<Name>`), `cmd:sprite.create` is
  `eid.cmd.sprite.create`, `err:palette.min_size` is `eid.err.palette.min_size`. The id-style spec ids that name
  documents (`REQ-`, `AC-`, `TEST-`, `INV-`, `ADR-`) resolve to the existing spec notes `eid.spec.<slug>` (WG-6671's
  slug rule: lowercase, `:` to `.`); where a clause is *about* such an id it is stored at `eid.claim.<slug>` (a
  `prop`) or in a link note (section 5.4), so spec record and implementation are different objects with the same
  slug.
* **Resolution is the whole elaborator for names**: a VAR resolves to a de Bruijn index by scope; an ATOM resolves to
  a local, a prim, a store ObjId or a constructor by its declared kind. A name that resolves to nothing is a
  refusal that names it (`nm.unbound`).
* **Dangling spec ids are refused.** `implements(.., [REQ-X])` is checked against `eid.spec.*`; an id the spec does not
  define is `nm.spec_dangling`. This is the first thing spec-first buys: the spec's id space is the program's
  vocabulary, and a typo cannot create a link.

## 4. How every layer-3 object kind is written

### 4.1 Table

`SemObject` has 17 kinds (`Noema/Graph/Object.lean`). Each is written by one clause shape, or by the fallback.

| Kind | Clause | Notes on the exact object |
|---|---|---|
| `type` (arity, ctors) | `type:N(Ps) :- c1(l: T, ..) ; c2.` or `type(aux(Ps)) :- ..` | `arity` is the number of parameters; ctor index is declaration order; field labels `l:` go to a sidecar (kernel `CtorDecl` has only `name`, `fields`) |
| `effect` (arg, res) | `effect(Id, ArgTy, ResTy).` | kernel `perform` operations (host.*); Eidovra's own `Effect` values are data, not this kind (section 11) |
| `defn` (params, ty, body) | `name{As}(P: T, ..) -> R :- Body.` or `name : T :- Body.` | head sugar iff every outer arrow has no latent effect and every outer `fn` body is directly the next `fn`; otherwise the explicit `name : fnty :- fn(..)` form |
| `machine` | `machine(Id, StateTy, Init). transition(Id, Name, ParamTy, Guard, Update). invariant(Id, F).` | one object assembled from its clause family, in a fixed order |
| `prop` (role, stmt) | `AC-.. :- Claim.` (role `property`), `INV-.. :- invariant(M, F)` (role `invariant M`), `contract(Id) :- Claim` (role `contract`) | Claim leaves are bool bodies (`holds`); `forall`, `imp`, `and`, `obs_eq` are `PropExpr.all/imp/and/obsEq` |
| `evidence` | `evidence(PropId, decide(F) | bounded(Rows, F) | lean(Term) | assume(Why) | rewrite(Steps)).` | `bounded` rows are explicit literal lists, so sampled criteria print their rows (section 10) |
| `resource` | `resource(Target, steps(N) | allocations(N) | stack(N) | effect_calls(Op, N), proven|analytical|simulated|measured|assumed).` | |
| `note` | `%% prose` before a clause, or `note(Target, "text")` | the carrier of every sidecar (section 5.4) |
| `foreign` | `foreign(Id, [Params], Res, "symbol", "trust").` | |
| `value` | `value(Id, Ty) :- Data.` | `Data` is a literal, an array `[..]`, or a constructor application of data (`DataVal`) |
| `cmdschema` | `cmdschema(Id) :- cmd(f: int, g: str, h: path) ; ..` | |
| `tool`, `primitive`, `mir`, `spirv`, `source`, `census` | the fallback `object(Id, Term)` | the structural term encoding that `.nmseed` already uses; not authored in this language |

The fallback is what makes the correspondence total: every object prints, whether or not it has sugar. The sugar
forms are views over a subset; where the sugar's preconditions fail the printer uses `object/2` and the parser reads
it back to the same object.

### 4.2 Expressions

| Kernel `Expr` | Surface |
|---|---|
| `var i` | a VAR |
| `lit` | INT, STRING, `true`, `false`, `unit` |
| `fn dom eff cod body` | `fn(X: Dom, Cod @ Effs) => Body` as a term; the head sugar for top-level definitions |
| `app f a` | `f(a)`; `f(a, b)` is `app (app f a) b` |
| `letE v b` | `X = v, b` |
| `ref d targs` | `d` or `d{T, ..}` (in call position `d(args)`) |
| `con t targs k args` | `T:ctor(args)`, `T{targs}:ctor(args)` |
| `case s alts` | `( P1 = s -> B1 ; ..)`; alternative `i` binds constructor `i`'s fields, last field at index 0 (`Machine.lean`: `vs.reverse ++ env`) |
| `prim p args` | `u8.add(a, b)`; the table below |
| `ite c t e` | `( c -> t ; e )` |
| `perform op a` | `perform(op, a)` |
| `fail ty msg` | `fail(Ty, "msg")`; `hole(Msg)` is the hole form (section 6) |

Prim names are generated from the `Prim` inductive, not written by hand: `iBin op w` is `w.op` (`u32.add`,
`i32.shr`), `iCmp op w` is `w.eq w.ne w.lt w.le w.gt w.ge`, `iUn` `w.not w.neg`, `iConv s d` `s.to_d`, `iOfInt w`
`w.of_int`, `iToInt w` `w.to_int`, `fBin`/`fUn`/`fCmp` the same under `f32`/`f64`, `bool.*`, `int.*`, `str.*`,
`bytes.*`, and the array family as `array.len array.get array.set array.push array.slice array.fold array.map
array.make array.empty` with their element types as `{}` arguments when not recoverable. A new `Prim` constructor
gets a name by the same rule; a test checks the table is total.

### 4.3 Type arguments

Kernel `ref` and `con` carry explicit type arguments. The surface omits them when unification recovers them from the
expected type and the argument types (HM-style over type variables only; every binder is annotated, so nothing else
is inferred). The printer omits an occurrence exactly when parsing the shortened text gives the same object, checked
per occurrence in preorder; so the canonical form is "maximal omission", defined by a decidable test and not by a
hand-written rule. In the slices explicit `{}` arguments never occur. This is a departure from "name resolution is
the only elaboration" (section 12).

### 4.4 A worked, exact example

```
colour.canonical(C: type:Rgba8) -> type:Rgba8 :-
    ( u8.eq(C.a, 0u8) -> type:Rgba8:mk(0u8, 0u8, 0u8, 0u8) ; C ).
```

compiles to the object at `eid.colour.canonical`:

```
defn { params := 0
       ty    := arrow (adt "eid.type.Rgba8" []) [] (adt "eid.type.Rgba8" [])
       body  := fn (adt "eid.type.Rgba8" []) [] (adt "eid.type.Rgba8" [])
                  (ite (prim (iCmp eq u8) [ case (var 0) [var 0], lit (u8 0) ])
                       (con "eid.type.Rgba8" [] 0 [lit (u8 0), lit (u8 0), lit (u8 0), lit (u8 0)])
                       (var 0)) }
```

`C` is index 0 inside the function; the projection `C.a` is a one-alternative `case` on the struct whose body is
the last field (index 0 inside the alternative, since fields are pushed reversed); the constructor index 0 is `mk`.
The content id is `sha256(encObject o)` of this value (`Noema.Hash.contentIdOf`); the binder name `C` is not in it.

## 5. The exact print/parse correspondence

### 5.1 Definitions

`print : Snapshot -> List Clause` and `parse : Text -> Except Refusal (List (ObjId × SemObject))`. A clause maps to
exactly one object, except the clause families of `machine` (one object) and the link facts (one note object each).
Nothing is in the text that is not in the objects, and nothing is in the objects that is not in the text:

* **Names** (binders, field labels, ctor-field names) are in sidecar notes (5.4). A binder whose name equals the
  canonical default (`X0, X1, ..` by depth) needs no sidecar; the parser creates a sidecar only when a name differs.
* **Layout** is a function of the objects: clauses in ObjId order, a sidecar and link notes printed right after their
  target, a fixed indentation and line-breaking rule, one canonical spelling of each literal (shortest decimal for
  ints, escapes for strings, hex for bytes and float bit patterns).
* **Scope** is a parameter of the view (`:- scope(eid).`), recorded in the file's first line.
* `%` comments are not in the store and are dropped by `parse`; `%%` prose is a note.

### 5.2 The two equations

* **P1, objects to text to objects**: for every snapshot `s`, `parse (print s) = s` as maps `ObjId -> SemObject`, hence
  every `contentIdOf` and the `snapshotId` agree. This holds without exception, because of the `object/2` fallback and
  because everything printed is read back by the one grammar.
* **P2, text to objects to text**: for every text `t` that `parse` accepts, `print (parse t) = t` **if `t` is canonical**.
  The language ships `noema fmt`, which is `print . parse`; `noema check` refuses a text that is not a fixed point of it and
  prints the canonical form. The acceptance criterion's "identical text" is therefore stated for canonical text; any
  other accepted text prints to its canonical form.

### 5.3 Where the two equations can fail, and the rule that prevents it

| Hazard | Rule |
|---|---|
| `ite` versus `case` | a chain whose first test has the shape `term '=' term` is a match; no `ite` test can have that shape because `=` is not a bool prim (there is no structural equality in the kernel; claims use `obs_eq`) |
| projection versus destructuring | a one-alternative `case` on a single-constructor type whose body is exactly one field variable prints as `E.f`; everything else prints as a destructuring; `E.f` always parses to that `case` |
| head sugar | used iff the arrow chain has no latent effects on outer arrows and each outer `fn` body is the next `fn`; otherwise explicit |
| flat `ite` chain | right-nested `ite` prints flat; flat parses right-nested |
| optional type arguments | 4.3 |
| a `case` alternative order | constructor order is the printed order; the parser refuses another order |
| ObjIds that are not atoms | printed `'quoted'`; SPECID only when the id matches `eid.kind.rest` and `rest` fits the spec's name grammar |
| de Bruijn index out of scope | cannot arise in a checked definition; an unchecked object prints with `object/2` |
| floats | bit patterns, so no rounding rule |
| duplicate clauses for one ObjId | refused |

P1 is provable in Lean over the kernel fragment by the same structural induction as `unquote_quote*` in
`Noema/Meta/Quote.lean`; P2 and the hazards are covered by a round-trip run over the 14,009 WG-6671 definitions
translated to clauses and over the slices. The printer lives with the derived projections (`Noema.Project`), the
parser is a front end to the transaction API; neither is in `Noema.Core`.

### 5.4 Sidecars, links and the commit rule

All metadata is `SemObject.note (target, text)` objects, whose text is the canonical clause in this language (the
note's own ObjId is `<target>#names`, `#doc`, `#implements`, ..). They are annotation-class: the transaction analysis
(`ChangeClass.annotation`, "Notes and evidence: no behaviour") does not re-verify behaviour for changing them, so
renaming a variable or relinking a REQ is a note-only commit and cannot change a content id. Cost: one extra object
per definition that has non-default names (every authored definition does, in practice), plus one per link family.

| Fact | Text of the note | Effect on commits |
|---|---|---|
| `implements(T, [ids])` | the clause | none; queries |
| `errors(T, [err:..])` | the clause | checked: the error constants constructed in the body of `T` must be a subset |
| `verifies(..)` as a TEST body | the clause | the TEST passes iff each listed AC's `prop` has evidence the commit policy accepts |
| `gates(T, [tests])` | the clause | **a transaction that touches `T` gets `requiredProps` of the ACs those tests verify** (`Txn.requiredProps`; a missing one is `Problem.requiredMissing`), so the gate fails closed |
| `surface/3`, `undo/3` | the clause | generate the command registry (section 11) |
| `refused(Id, Code, Why)` | the clause | counted by queries, never silent |

## 6. Holes and refusals

* **Hole.** `hole(Msg)` as an expression elaborates to `fail τ "hole: Msg"` at the type expected there, plus a marker
  link note, as `composition-synthesis.md` recommends (holes are `fail`-bodied definitions with a marker; the commit
  rule refuses a marked hole reachable from a non-goal branch). `hole` is also what the spec translator emits for every
  command or claim whose behaviour is prose (section 7).
* **Refusal.** `refused(Id, Code, Why)` records that `Id` was not written, with a machine code and the passage. A
  tool that translates a passage it cannot translate emits the same fact, so the gap is a row in the store that Datalog
  can count. A claim without a clause is `unresolved`; because `gates` makes it a required prop, a command whose gating
  claim is a refusal cannot commit.
* **Parse refusals** are structured and carry a position: `nm.unbound`, `nm.spec_dangling`, `nm.mode` (both or neither
  side fresh in `=`), `nm.partial_match` (missing constructor alternative), `nm.noncanonical` (with the canonical
  text), `nm.reserved_root`.

## 7. The mechanical spec to Noema translation

The inputs are the WG-6671 spec store (`eid.spec.*` notes with `id kind file line title fields rust referencedFrom`)
and `traceability/registry.json`. Rules, each over one record kind; "M" is mechanical now, "C" needs a spec clarification
(section 8) before it is.

| # | Record | Output clauses | |
|---|---|---|---|
| T1 | `type:X` with a `rust` block | `type:X(Ps) :- ctors` with field labels kept in the sidecar. Rust to kernel: `u8..u128 i8..i128 bool str char f32 f64` direct; `String SmolStr` to `str`; `Vec<T> Vector<T>` to `array(T)`; `Option<T>` to `std.option(T)`; `Result` to `std.result`; `[T; N]` and tuples to a record `type:X.fixed_N`; `Id<T>` per DATA; `OrdMap` to the library map, not the kernel; lifetimes, trait objects, generics with bounds refused with the code | M for plain structs and enums (480 of 1,114 today; the rest are the counted refusals of WG-6671), C for `Id<T>`, maps, fixed arrays |
| T2 | `err:x` table row | `err:x.` and the row's condition as `%%` prose | M; the condition's prose is C (T3) |
| T3 | `cmd:x.y` | payload type; `cmd:x.y(S: type:AppState, P: Payload) -> type:CommandResult :- hole("sprite.md:22")`; `implements(.., Satisfies)`; `errors(.., Errors)`; `undo/3` from `Undo`; one `surface/3` per `Surfaces` item | signature, links, surfaces M; body C |
| T4 | `qry:x.y` | the same with `Parameters` and `Result`, no state change | signature M; body C |
| T5 | `REQ-` | nothing new (the spec note exists); check: every REQ has an AC (`specval`'s rule) | M |
| T6 | `AC-` | `AC-x :- hole(..)` and `evidence(AC-x, K)` where `Verification` gives `K`: `exhaustive` and `unit` to `decide`, `property` to `bounded`, `golden-image`, `human-visual`, `inspection` to `assume` with the criterion as the reason; the `Class` approximate must carry a tolerance in the `Criterion` | evidence kind M, claim body C |
| T7 | `TEST-` | `TEST-x :- verifies(ACs)` from `Verifies`; refused if the clause list differs from the spec's | M |
| T8 | `INV-` | `INV-x :- hole(..)` as an invariant of the application machine | body C |
| T9 | gating | `gates(cmd, Tests)` = tests verifying (a) ACs of REQs in `Satisfies`, plus (b) ACs whose `Criterion` names the command id (the registry's `referenced_from`) | M, incomplete (8) |
| T10 | `ui:panel.*` | `ui:panel.x(S: type:AppState, L: type:PanelLocal) -> type:XView :- hole(..)` and a view type whose variants are the panel's `States` table rows | signature M once the view types exist (C) |
| T11 | `eff:Name` | one variant of `type:Effect` per row, `implements(type:Effect/name, [eff:Name])`; payload type from the owner's `type:` record | M for the variant, the cmdschema lowering has limits (8) |
| T12 | `ADR-`, `WP-`, `SCN-`, `DEF-` | notes only | M |

Gating by T9, computed over the registry for `cmd:sprite.create`: `Satisfies` is REQ-ASE-400, 401, 404, giving
AC-ASE-400.1, 400.2, 401.1, 404.1 and TEST-ASE-401, 402, 403, 406. ACs naming the command: AC-ASE-498.2,
AC-RAS-020.4, AC-UI-144.1, AC-UI-318.2, giving TEST-ASE-498, TEST-RAS-028 and the UI tests TEST-UI-130, TEST-UI-318
(consumers of the command, not gates of its body: classified by area code `UI`). So the rule yields six gating tests.
TEST-ASE-497 and TEST-ASE-499, whose REQs constrain creation without naming it, are missed; see C2.

A Datalog form of T9, over the existing query engine's relations extended with the clause store's
(`implements/2`, `verifies/2`, `satisfies/2` from the spec record):

```
gating(C, T) :- satisfies(C, R), ac_of(A, R), verifies(T, A).
gating(C, T) :- mentions(A, C), verifies(T, A), !consumer(T).
untested(R)  :- req(R), !has_ac(R).
unproven(C)  :- gating(C, T), verifies(T, A), !evidence_ok(A).
```

## 8. Spec passages that need clarifying to be mechanical

Each item is a change that makes a passage mechanical; none changes a decision.

| # | Passage | Problem | Clarification |
|---|---|---|---|
| C1 | `cmd:sprite.create` (`editor/pixel-editor/structure/sprite.md`, Errors line; REQ-ASE-404, AC-ASE-404.1) | the order in which the five checks run is not stated, so which error is returned for a request with two faults is open | an ordered `Checks` field: `condition -> err:..`; the slice assumes the order of the Errors line |
| C2 | `Satisfies` of `cmd:sprite.create` (REQ-ASE-497, 498, 499) | the REQs that constrain creation (valid and fresh ids, size limits, pixel budget) are not in `Satisfies`; AC-ASE-497.1 says "creates" without the id | list them; or define gating as "REQs whose ACs name the command class" |
| C3 | `cmd:sprite.create` Semantics; REQ-ASE-401, AC-ASE-401.1; `contracts.md` 6.2 | which ids are allocated, and in what order, is not stated; the background layer's name is not stated (`layers.md` 3 gives `background_colour` only) | state the allocation order and the layer name |
| C4 | `err:sprite.pixel_budget_exceeded` in the Errors of `cmd:sprite.create`; REQ-ASE-498, REQ-ASE-499 | a created sprite holds at most one canvas cel, 16,777,216 pixels, under the 67,108,864 budget, so the error cannot occur | remove it from `sprite.create` or say it is a uniform placeholder |
| C5 | `type:PaletteName`; AC-RAS-020.2, INV-RAS-020 | "leading or trailing whitespace" names no character set | name it (Unicode `White_Space`, or ASCII) |
| C6 | INV-RAS-020 ("every `Palette` value") | the kernel has no private constructors, so a statement about every value is false of the type | restate as an invariant of every reachable state, which the slice writes |
| C7 | `contracts.md` section 5; `cmd:sprite.create` | no passage says which effects a command emits; the notification rule is not tied to a command | an `Effects` field per command |
| C8 | `eff:WriteBlob` (cited in SCN-04, defined nowhere); `eff:WriteFiles` (`platforms/types.md` `FileWriteEntry.bytes`) | an undefined effect; a byte payload with no command field type (`FieldTy` is `int`, `str`, `path`) | define or delete the first; decide a bytes field (kernel, owner decision) or a path-to-blob indirection |
| C9 | `palette-remap.md` Layout and Data source; REQ-UI-824, REQ-UI-825, AC-UI-824.1 | the text "used by 14 pixels in 3 cels" needs a cel count that `qry:palette.usage` (`[u64; 256]`) does not return; singular forms and unnamed entries are not specified | add the cel count to the query result; give the sentence as a template with its plural rule |
| C10 | AC-ASE-404.1 "every limit in part C"; AC-ASE-400.2, 401.1, 497.1, 499.1; AC-RAS-013.2, 020.3, 022.1 | "N random cases" and "every limit" are not statements a checker can run: no generator, no seed, no limits table | a `Generator` and seed convention in `contracts.md` 12; a `limits` table per area |
| C11 | AC-RAS-021.3, 021.6 (Hue key) | `libm::atan2` in f64 where the rest of colour handling is integer | a fixed-point angle, or depend on WG-6582 |
| C12 | AC-RAS-013.1 (a) | equality with the generation rule in 50-digit arithmetic | state the tables' check as a hash of a published table, or accept an `assumed` status with a pinned tool |
| C13 | `type:PaletteLut` `Vec<[i32; 3]>`; `Id<T>` layout (ADR-0015 consequences) | fixed arrays and `Id<T>` have no stated kernel image | the T1 mapping rule above |
| C14 | UI panels generally; ADR-0015 | no view-model types exist in the spec, only layouts | per panel, the variant list of `States` as a typed table (WG-6583) |

To make the formula passages mechanical, mark them: a fenced block tagged `noema` beside the existing Rust or
pseudo-formula (colour-modes 8.2 `Y(r,g,b)`, 8.4 procedure, 8.5; gpu-shaders section 5 steps 4 to 7; palette 8.8)
would let T3 to T8 extract the bodies instead of leaving holes. This is the main proposed edit to the spec.

## 9. The slices and their sizes

All six are in `docs/proposals/noema-lang-c/`. Lexer: the classes of 2.1 (counting script run over the files; tokens
exclude comments). "Code lines" excludes blank and comment lines. The two value tables of slice 3 are elided and
not counted (256 and 65,537 integers).

| File | Contents | Bytes | Code lines | Tokens | Clauses |
|---|---|---|---|---|---|
| `1-ras-palette.nm` | Rgba8, PaletteIndex, ColorMode, PaletteEntry, Palette, `canonical`, `palette.new`, `palette.default`, AC-RAS-020.1/.3/.4, TEST-RAS-020, TEST-RAS-028, INV via slice 2 | 4,348 | 72 | 878 | 30 |
| `2-sprite-create.nm` | sprite types, `cmd:sprite.create` with 5 checks, install, links, gating, AC-ASE-498.1/.2, 8 TESTs, INV-RAS-020, 7 refusals | 9,868 | 133 | 1,718 | 64 |
| `3-numeric-query.nm` | `colour.oklab` (fixed-point), `colour.d2`, `qry:palette.nearest`, `colour.luma`, AC-RAS-013.3, AC-RAS-011.1 | 5,459 | 74 | 1,152 | 27 |
| `4-effect.nm` | Notification, `type:Effect`, notice, `cmdschema host.effects`, lowering | 2,792 | 29 | 370 | 15 |
| `5-ui-view.nm` | `ui:panel.palette_remap` view model and its helpers | 4,091 | 55 | 749 | 15 |
| `6-renderer.nm` | `shader:shade_bands.band` steps 4 to 7 | 2,300 | 23 | 382 | 9 |
| **Total** | | **28,858** | **386** | **5,249** | **160** |

Mapping to the six required slices: RAS palette model is file 1; `cmd:sprite.create` with its gating TEST ids is file
2; the query is `qry:palette.nearest` in file 3; the effect is file 4; the UI view-model function is file 5; the
numeric function is `colour.oklab` and `colour.luma` (file 3) and the renderer function is file 6.

Comparison point, not a like-for-like: the existing `slice.py` writes the palette model and a smaller `sprite.create`
(no name, pixel-ratio or document checks, no links, no claims) as 115 lines and 6,803 bytes of JSON-builder Python.
The same content in this language (file 1 plus the definitions of file 2) is about 120 code lines; the other half of
the byte count is what `slice.py` does not state at all: claims, links, gating, refusals.

Slice statistics: 53 explicit prim and constructor qualifications (`u8.to_int`, `std.result:err`, `std.option:some`),
about 100 prim calls that infix sugar would shorten, 4 uses of a repeated scrutinee in a match, 0 explicit type
arguments. Test status of the ACs under the eight gating tests of `cmd:sprite.create`: 10 ACs, 3 written (AC-ASE-498.1,
498.2, AC-RAS-020.4) and 7 named refusals (AC-ASE-400.1, 400.2, 401.1, 404.1, 497.1, 497.2, 499.1; see C3, C10).

## 10. What could not be expressed

* **Sampled criteria** (AC-RAS-020.3's 10,000 random entries, AC-RAS-013.2's 100,000, AC-ASE-400.2, 401.1, 497.1,
  499.1). `Evidence.bounded` takes explicit literal rows, so a sample is its rows, printed in the text. A generator
  plus seed evidence form would be a kernel addition (owner decision). The slice proves the exhaustive finite
  versions (all `u8` triples) and refuses the sampled ones.
* **Exhaustive criteria at scale**: AC-RAS-011.1 and 020.3 ask for 16,777,216 cases; written as `forall([R,G,B]: u8)`
  with `decide(20000000)`, they are expressible, and whether the checker's fuel budget admits them is for the
  verifier to say.
* **Private constructors** (INV-RAS-020 as "every value"): written as a state invariant (C6).
* **Generated tables with a transcendental definition** (LIN16, CBRT15; AC-RAS-013.1 a): the values are `value`
  objects; the check against the 50-digit rule needs `pow`, `cbrt` and arbitrary precision, which the kernel does not
  have (WG-6582 covers f64 elementary functions only).
* **Hue sort** (`atan2`, AC-RAS-021.3): same.
* **Steps 1 to 3 of `fs_shade`** (receiver map, shadow lookup): `Wide<3>` 64-bit products; the slice writes steps 4 to 7.
* **Effects with byte payloads** (`eff:WriteFiles`): the host command vocabulary has no `bytes` field (C8). Options
  and enums are lowered lossily (`""` for none, ctor index for an enum).
* **Undo** (`Undo: one entry`): recorded as a fact; undo as a behaviour is a transaction-history feature, not a clause.
* **Document and sprite shapes**: `OrdMap`, `Id<T>`, the full `Sprite`; the slice narrows them (arrays and `u64` ids)
  and says so.
* **Structural equality**: the kernel has none; claims use `obs_eq`, bodies use per-type prims.
* **Comments and layout** are not stored, by the "store is the source" rule (5.1).

## 11. From program to Rust, WGSL and the trusted host

1. **Commit.** `parse` yields a transaction of `put` operations; the kernel checks every definition; `gates` adds
   `requiredProps`; refusals and holes are counted. The program is the snapshot.
2. **Roots.** The emitted application's roots are chosen by link facts, not by a framework: every `cmd:` and `qry:`
   definition, the `ui:` view functions, and `type:Effect`. The command registry is generated from `surface/3`:
   the MCP tool names (`sprite_create`), CLI forms and menu ids are rows, so the "generated from the command
   registry" statement of `identifiers.md` 4 is literally true. The application step is the spec's `transition`:
   a `type:Command` ADT over the `cmd:` payloads, a `step` that dispatches to the `cmd:` definition and returns
   `(AppState, array(Effect))`; `ADR-0015`'s "effects are a closed command vocabulary" is `type:Effect` plus the
   `cmdschema` and its lowering function.
3. **Rust.** The Rust target (WG-6291, over the target contract WG-6288, not yet built: both backlog) prints the closure
   of the roots as a crate: ADTs become Rust enums and structs (field labels from the sidecar give readable names),
   definitions become functions, arrays `Vec`, the effect lowering a `fn lower(Effect) -> HostCmd`. Agreement evidence
   is the reference machine, per the contract.
4. **WGSL.** `target(shader:shade_bands.band, wgsl, entry(fs_shade), layout(type:ShadeUniform))` selects an entry point;
   the WGSL printer (WG-6580, proposed) emits the integer subset (u32 and i32, bounded loops), and derives the uniform
   layout from `type:ShadeUniform` once for the host and the shader (its acceptance criterion). The elementary float
   functions (WG-6582) are needed only by the passages in C11, C12.
5. **Trusted host.** The trusted runtime crate (egui, eframe, wgpu; WG-6581, proposed, depends on WG-6291) is declared as
   data with its pinned versions; its typed interface is the view-model types of `ui:` functions (what egui renders,
   WG-6583) in, and `HostCmd` out, filtered by `Noema.Gate.filter` over `cmdschema host.effects` under default deny.
   Input events re-enter as `type:Command` values; `Command::EffectResult` re-enters the same way, as the spec says.
6. **Dependencies in order.** parser/printer and round-trip (no dependency) -> translator T1..T12 (needs the spec store
   of WG-6671) -> gating in the transaction layer -> target contract WG-6288 -> Rust WG-6291 -> host WG-6581 and view
   models WG-6583; WGSL WG-6580 after the contract; WG-6582 only for C11 and C12.

The application is complete only when every `hole` in the `cmd:`, `qry:`, `ui:` closure is written. The language
does not make those bodies; it makes them checkable against the spec and addressable by id (section 12).

## 12. Where the stance holds, and where it fails

Holds:
* The spec's structure maps without judgement: `Satisfies`, `Errors`, `Verifies`, `Surfaces`, `Undo`, the `err:`
  rows, the `eff:` variants, and the evidence kind implied by `Verification`.
* The check order of a command is a flat `ite` chain, which is the shape the `Errors` line suggests, and reads like the spec.
* Traceability and gating become clauses; the refusals of the slices (22 `refused` facts) are data.

Fails, shown by the slices:
1. **Behaviour is not in the spec's structure.** Every `cmd:` body is prose ("Semantics"); T3 emits a hole, not a program. The
   language makes holes visible and gated, but the work of writing about 660 command and query bodies is authoring,
   not translation, unless the spec's formula passages are tagged (section 8). A spec-first design cannot be more
   mechanical than the spec.
2. **Gating by rule is incomplete** (C2): it needs a spec edit or a human-curated `gates` list.
3. **Tests as clauses stop at the sample.** Fully exhaustive and example criteria become claims; the "N random" ones need
   a kernel evidence form.
4. **No elaboration beyond names** did not survive: explicit type arguments on every `std.result:`/`std.option:` were
   unreadable, so section 4.3 adds unification-based omission with a decidable print rule. This puts the elaborator on
   the printer's path; an elaborator bug is a round-trip failure, caught by P1's test, not a soundness hole, since the kernel
   rechecks.
5. **Explicit prims are verbose** (53 qualifications, no infix). The deferral is a measured cost, not a design claim.

## 13. Risks and owner decisions

Biggest risk: the translation yields the spec's skeleton and a list of holes, not an application; the owner's
expectation that the spec "is translated into" the language and the application then emitted is true of types,
signatures, links and tests, and false of behaviour, until the spec carries formula blocks. Others: the printer's
dependence on the elaborator (4.3); one sidecar note per definition doubles the object count of authored code; the
repeated scrutinee in a match; `decide` budgets for the 16.7M-case criteria.

One-way items for the owner (not decided here): sidecar notes versus field labels in `CtorDecl` and binder names in the
kernel (kernel change); link notes versus a first-class link object; an evidence form for generated samples; a `bytes`
field type in `cmdschema`; the hole commit rule; the spec edits of section 8 (including `noema` blocks).

Build order, by dependency: the lexer, parser and printer with P1 over the kernel fragment; name resolution and
type-argument recovery; sidecars and links with the gating rule in the transaction layer; the spec translator T1 to T12
(in the Eidovra repository, as WG-6671's tools are, since Noema stays project-agnostic); Datalog relations over the
clause store; then the emit chain WG-6288, WG-6291, WG-6580, WG-6581, WG-6583.
