# Proposal A: a relational-first Noema language (WG-6688)

Status: design proposal, docs only. Nothing here has been parsed, elaborated or checked by any tool: no
parser exists. The slice sources in `noema-lang-a/` are hand-written against the grammar below and are
unchecked. Every measurement is of those files.

Stance: Prolog/Datalog clauses; relations with declared modes and determinism in the spirit of Mercury;
declared types; explicit effects. Departures from the stance are listed in section 9.

## 1. Key idea

A definition is a set of ordered clauses over a declared predicate. A predicate has one mode (`in` args,
`out` args), a determinism (`det`, `semidet`, `nondet`) and a type signature. There are no logic
variables at run time: the elaborator compiles each predicate to one kernel `defn` by a fixed map.

| Declared determinism | Kernel result type |
|---|---|
| `det`, one out | the out type (a function) |
| `det`, several outs | tuple ADT of the outs |
| `semidet`, one out | `option(out)` |
| `semidet`, no out | `bool` |
| `nondet` | `array(out)` of all solutions, in clause order |

Clauses are tried in order. For `det` and `semidet` the first clause whose head patterns match and whose
body goals do not fail commits. A `det` predicate whose last clause is not total is rejected at elaboration.
Failure is therefore the guard: there is no guard bar. Effects are data: a predicate whose outs include
`array(effect)` is a pure step function, and an effect row on the final arrow is the only effect
annotation (the kernel `perform` form is used only for host-executed commands).

## 2. Surface grammar

Lexical classes (7): lowercase atom (with `.` qualification), variable (capital or `_`), integer or float
literal with optional width suffix, string, quoted atom (spec ids such as `'AC-RAS-020.1'`), punctuation,
comment (`%` to end of line).

Context-free productions (8):

```
file     ::= item*
item     ::= ':-' keyword body '.'  |  clause '.'
clause   ::= term ( ':-' goals )?
goals    ::= goal ( ',' goal )*          goal ::= term | '\+' goal | '(' goals ( ';' goals )* ')' | term '->' goals ';' goals
term     ::= atom | var | literal | atom '(' term,* ')' | atom '{' (name ':' term),* '}' | term op term | '[' term,* ']' | '(' term ')'
type     ::= atom | var | atom '(' type,* ')'
mode     ::= ('in' | 'out') type
pred     ::= name '(' mode,* ')' 'is' determinism
ctor     ::= atom ( '(' (name ':')? type,* ')' )?
```

`item` keywords (14): `open`, `type`, `pred`, `value`, `effect`, `cmdschema`, `property`, `contract`,
`evidence`, `link`, `refused`, `resource`, `foreign`, `note`. Each introduces exactly one layer-3 object
kind (or a layer-2 value for `link` and `refused`).

Operators (21 rows, fixed table, no user operators): `:-` `;` `->` `,` `=` `\=` `<` `>` `=<` `>=` `+` `-`
`*` `/` `as` `=>` `--->` `is` `\+` `:` `.`. Reserved functors (about 12): `ok err some none true false
pair hole refuse implies and forall`.

Total: 7 lexical + 8 context-free + 21 operator rows + 14 keywords + about 12 reserved functors. The
language proper is the 8 productions. Justification of each:
- `file`, `item`: needed to hold objects; one rule, no module construct (VISION has none).
- `clause`, `goals`, `goal`: the relational core; `goal` folds negation, disjunction and if-then-else, so
  no separate expression sublanguage exists.
- `term`: one rule for patterns, construction, calls, records and operators, as in Prolog.
- `type`, `mode`, `pred`: declarations; types reuse the term shape, so `type` is almost `term`.
- `ctor`: ADT constructors, positional or named (names are sidecar only, section 4).

Ablation: removing `->` forces `(\+ C, A ; C, B)` and doubles evaluation of C in 18 of the slices'
conditionals; removing records forces positional patterns on a 17-field Sprite and a 41-field
MenuContext. Both stay.

Typing is forward-only: literals take the expected type, `as` converts, type arguments are elided exactly
when determined. Nested det calls use functional notation (`f(g(X))`).

## 3. Mapping to layer-3 objects

| Object kind | Surface | Notes |
|---|---|---|
| type | `:- type t(P) ---> c1(...) ; c2.` | constructor order is the ADT order and the canonical encoding order |
| defn | `:- pred` plus clauses | elaborates to `fn` (index 0 argument, index 1 self); clauses become nested `case`/`ite`; `fail` kernel form is the last clause of a semidet |
| effect | `:- type effect ---> ...` and `:- cmdschema name: [cmd(field: ty), ...]` | effects as returned data; cmdschema gives the gate its closed vocabulary |
| value | `:- value n: ty = term.` | generated tables are values with a hole until WG-6582 |
| prop (property) | `:- property 'ID': formula.` | formula is a goal over `forall`; kernel prop |
| prop (contract) | `:- contract 'ID': formula.` | a property promoted when evidence is `decide` |
| evidence | `:- evidence 'ID': decide(N)` or `bounded(spec, N)` | ceilings: decide = proven, bounded = boundedVerified, assume = assumed |
| spec link | `:- link(subject, rel, ['id', ...]).` | a `value` of declared ADT `nm.Link`, as for existing layer-2 links; rels: implements, satisfies, gated_by, verifies |
| refusal | `:- refused(Subject, Rule, Reason).` | a `nm.Refusal` value |
| resource, foreign, note | keyword forms | structural; not exercised by the slices |
| machine, tool, mir, spirv, source, census | not surface | produced by tools, printed as kernel-term text only |

`gated_by` links become the transaction's `requiredProps`: the TEST ids listed must have evidence at the
level the Txn demands before the command definition commits. `verifies` links bind a TEST to the ACs it
exercises. Surface-only information (variable names, field names, in/out split, determinism) lives in a
`nm.Surface` sidecar value per authored definition, elided when it equals the default.

## 4. Print/parse correspondence

Canonical text order is (kind, ObjId). `print` is total: any kernel term that has no clause form is
printed in kernel-term syntax (`fn`, `app`, `case` with de Bruijn indices), which the same parser reads.
- parse then print gives identical text, because the printer regenerates layout only from the sidecar
  and the objects, and the text is canonical (one layout per object).
- print then parse gives identical content ids, because the elaborator is deterministic, the sidecar is
  part of the object, and the kernel check at commit rejects anything the untrusted elaborator got wrong.
Risk: the property needs the sidecar to be complete. A clause compiled to `case` loses source clause
boundaries unless recorded; the sidecar records them.

## 5. Holes and refusals

`hole("reason")` elaborates to `fail ty "nm.hole:reason"`. `refuse("message")` elaborates to
`fail ty message`. Emission refuses when a hole is reachable from an emitted root. The slices contain 19
holes: 13 are the `effect` payload types owned by other areas, two are generated tables, one is the
`creation_valid` test oracle, one is the menu reason catch-all, one is the effect-command catch-all, and
one is the wake test double. A hole in a type is allowed; a hole reached by `lower` is not.

## 6. From a program to Rust, WGSL and the host

1. Parse and elaborate to kernel objects; commit through a Txn (requiredProps from `gated_by`).
2. `lower` to MIR (multi-level IR, per docs/design/multi-level-ir.md).
3. Rust emission: WG-6291 over WG-6288. Predicates become functions; `nondet` becomes a Vec.
4. WGSL: WG-6580. Only u8/u32/i32 arithmetic and arrays lower to WGSL; `composite_normal` carries a
   `link(.., gpu, kernel(map, workgroup(64,1,1)))` marking it a data-parallel kernel.
5. Trusted host: WG-6581 consumes the closed `effect` ADT and `cmdschema`; WG-6583 the view model;
   WG-6582 supplies exact floats (the two OKLab tables); WG-6584 is this authoring surface.

Dependencies not yet available: the host and the float tables. The slices are written assuming them.

## 7. Slices

Sources are in `noema-lang-a/`. Sizes exclude nothing (comments included in bytes; tokens count code only,
by a regex tokenizer in the scratchpad). Spec prose is the line range of the cited sections.

| Slice | File | Bytes | Lines | Tokens | Spec prose bytes |
|---|---|---|---|---|---|
| shared types | common.nm | 1,238 | 20 | 152 | n/a |
| RAS palette model | ras-palette.nm | 5,322 | 100 | 1,162 | 7,057 |
| cmd:sprite.create | sprite-create.nm | 6,251 | 96 | 1,383 | 4,164 |
| query palette.nearest | palette-nearest.nm | 3,968 | 66 | 1,094 | 4,203 |
| effect (timer wake) | timer-wake.nm | 3,057 | 49 | 481 | 3,026 |
| UI view model | menu-view.nm | 4,184 | 62 | 662 | 8,376 |
| numeric/GPU | composite.nm | 2,512 | 42 | 574 | 2,817 |
| translation rules | translate.nm | 4,262 | 62 | 939 | n/a |
| total | | 30,794 | 497 | 6,447 | 29,643 |

Comparison: the WG-6671 `slice.py` baseline is 442 lines and 18,670 bytes of Python builders for a
comparable slice (its object-building part is 116 lines, 6,829 bytes). The `.nm` slices are comparable
to the spec prose in size and 1-2 orders of magnitude denser than a kernel-term dump; the largest
saving is UI (about half the prose), the smallest is the effect slice (parity, because it is mostly
12 hole payload types). Literal-suffix elision applies to 218 numeric literals; 42 `as` conversions remain
(arithmetic widths are explicit), 26 record patterns, 97 comparisons.

Per slice:
- Palette: types, `canonical`, `palette.new` with the length check before canonicalisation, the default
  palette, index maps, and claims INV-RAS-020, AC-RAS-020.1 and 020.4 as `decide` evidence.
- sprite.create: three-clause `cmd.sprite.create` (missing document, refusal, build); counters threaded
  through `project`; the error set is the clause set. AC-ASE-498.1 is a 6-row `bounded` table; AC-ASE-497.1
  is a seed property with a hole.
- palette.nearest: the OKLab pipeline with two generated tables as holes; scan ascending, strict-less
  replacement, transparent index skipped; `resolve` handles both palette targets.
- timer wake: closed `effect` ADT, `finalise.wake`, `effect.command` mapping to gate commands, a
  cmdschema, and a 10,000-seed bounded property for AC-ARCH-126.1.
- UI: each table row of the predicate table is one clause; the "Not available" tooltip; `mergeable_down`.
- numeric: `div255`, `divr` (non-negative only), 8.3 channel formula, and AC-RAS-031.4 as a
  `decide(3,145,728)` claim over 16*256*256*3 cases.

## 8. What could not be expressed

- Generated tables (`lin16`, `cbrt15`): held as value holes; exact `pow` and `cbrt` are WG-6582.
- Cel pixel buffers: the sprite slice uses a solid fill; Sprite is cut to 11 of 17 fields, MenuContext to
  10 of 41.
- Prose algorithms (finalise steps 2a onward, error ordering across the whole command set): typed holes.
- Test doubles and random generators of TEST-ARCH-135: a hole in the property.
- Reason strings for the 5 predicates outside the 3.3 table: refused, see C3.
- Negative literals with width suffix in table coefficients need parenthesis in two places.
- Mutual recursion between predicates in different items: allowed only through `ref`, so no clause-level
  guarantee of totality; det predicates in a cycle are rejected.

## 9. Relational-first assessment and departures

What held: clause order as guard, mode per predicate, tuple/option/array results, and `nondet` for
the translation rules. Facts and table rows (menu predicates, err codes, rules over the spec store) are
the best fit in the language.

What failed or was bent:
- General nondeterminism and backtracking: no slice needs a solver. `nondet` is used only in
  `translate.nm`; everywhere else the relational form is a notation for pattern-matching functions.
- Out-mode arguments: nested functional notation is used in 90 percent of heads, so a Prolog reader
  would see functions with extra syntax. This is a departure: the surface is a functional language in
  clause clothing.
- Operators: the fixed table keeps the grammar small, but `as` and `=>` are not Prolog.
- Logic variables at run time: dropped, because the kernel has none.

## 10. Mechanical spec to Noema translation

Rules are `translate.nm` and run over the WG-6671 store.
- T-ty: Rust type to Noema type by table; anything outside the table is refused, never approximated.
- T-type: struct to one-constructor type, enum to one constructor per variant in source order.
- T-array: `[T; N]` becomes `array(T)` plus a length property.
- T-err: err rows to nullary constructors of `err_code` in id order.
- T-sig: `cmd:` and `qry:` to predicate signatures with a hole body, plus an error-closure property.
- T-link, T-gate, T-claim: list fields to links; the gating tests of a command; AC and INV to properties
  with hole statements until formalised.
- T-table: `| id | expression |` rows to clauses.
Ids: `cmd:X` becomes definition `cmd.X`; REQ/AC/TEST/INV are quoted atoms. The translation is mechanical
for signatures, types, links and tables; algorithm bodies stay holes.

## 11. Spec passages needing clarification

- C1: effects-jobs and cmd pages: whether a command is gated by tests of REQs it only lists error codes
  for (the translation includes them; the spec is silent).
- C2: palette.md 6 (PaletteIndexMap): the meaning of an index at or beyond old_len when the map holds
  256 entries; the slice passes it through.
- C3: view-models.md 3.3: no rule for converting remaining predicate names to words; four predicates
  have no reason text.
- C4: types.md 3 Sprite: field list and the sprite.create counter increments (cel counter only with a
  background); stated only in an example.
- C5: transition.md 2.3: the "earliest contribution" tie-break when two contributions have equal time.
- C6: compositing.md 16: the bound 2^24 on `num` is asserted without a derivation; AC-RAS-031.4 only
  samples cs in {0, 128, 255}.
- C7: AC-RAS-013.1 and colour-modes.md 8.4: the rounding of `lin16` and `cbrt15` (half-even) versus
  the Q-format shifts (floor); both appear in one pipeline.

## 12. Risks

- Biggest: the elaborator from clauses to kernel is a large untrusted component with no implementation;
  the print/parse bijection depends on its sidecar being complete. Nothing in this proposal has been
  run.
- The relational surface gives nothing over a functional one in the slices (section 9), and costs a
  mode and determinism checker.
- Size estimates for the spec-wide translation (14,009 definitions) are extrapolations, not measured.
