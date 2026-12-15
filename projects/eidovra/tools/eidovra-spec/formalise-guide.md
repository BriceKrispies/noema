# Writing the formal and test forms of acceptance criteria and invariants (ADR-1173, WG-6789)

You are given a batch of `AC-` and `INV-` ids. For each one you add **one block** to its section that states the same thing mechanically, or a question when you cannot. The forms are defined in `spec/traceability/mechanical-forms.md` section 10 and `spec/decisions/ADR-1173.md`; this guide is how to apply them. Follow the rules as written. When a rule and your judgement disagree, the rule wins; when the text is unclear, ask (rule 9), do not guess.

## 1. The job, in order

1. `python tools/eidovra-spec/formalise_batches.py list --area <AREA> --batch <N>` prints your ids, each with its form (`formal` or `test`), verification word and place. It prints only criteria still without a block, so after a commit it shows what is left.
2. For each id, read its whole section (criterion, verification, class) and the text it points to (the `REQ-`, the `TEST-`, the table or `noema` block it names).
3. Pick the form from the verification word (section 2 below) and write the block after the last bullet field of the section: a blank line, the fenced block, nothing else. Leave the criterion's prose, fields and every other line exactly as they are.
4. Before you name a function, a type, a generator or a limit, look it up: `python tools/eidovra-spec/formalise_batches.py defs --grep <text>` lists every `def` of a `noema` block and every `limit.*` with its type and file. Reuse a name that exists, exactly. If none exists, invent one by rule 6.
5. Check: `python -I tools/specval.py --check` must report `0 errors`. To see what your blocks translate to, `python tools/eidovra-spec/translate.py translate --out <fresh scratch directory> --only <spec path prefix>` and read `holes.json` in it: your criteria should be absent from the claim holes or hold a hole that names an undefined function or type (rule 6), never `spec.criterion-is-prose`. Do not build or run anything else.
6. Commit the batch: one commit, plain message `Formalise <area> batch <N>: <count> criteria, <count> questions`, ending with the `Task-ID:` trailer you were given. No other trailers.
7. Report: the count of blocks written, every `?` question (id and question), and the list of names you used that no `noema` block defines (functions, generators, types), each with the signature you assumed. The reviewer reads this list.

## 2. Which form

| Verification word | Block |
|---|---|
| `property`, `unit`, `exhaustive`, `numerical`, `static-analysis`, `fuzz` | `formal` |
| `integration`, `ui-interaction`, `golden-image`, `snapshot`, `replay`, `round-trip`, `mcp-contract`, `perf-regression`, `conformance`, `inspection`, `human-visual` | `test` |

The word is the first word of the `Verification` field (for an `INV-`, of its own field). The ids in the brackets after it are traceability links and are not part of the form. You never choose the form: the word does.

## 3. The `formal` block

Two clauses, each once, each ending in a dot:

```
statement := <statement>.
evidence := <evidence>.
```

**Statements.** `all(X, Type, S)`; `S1 => S2`; `S1 & S2`; `holds(Term)`; `A ~~ B`. A `Term` is a boolean Noema term: calls, `== \== < =< > >=`, `+ - * / rem`, `and`, `or`, `\+`, `( C -> T ; E )`, lists `[..]`, strings, numbers.

**Rules of terms.**

- Every variable is a capitalised word that an enclosing `all` quantifies. There are no other variables. Write `S`, `Case`, `Doc`, not `s`.
- A value constructor, including one with no fields, is written with parentheses: `Front()`, `None()`, `Some(X)`, `Err("code")`. A bare capitalised word is a variable.
- An error outcome of a command or query is `Err("<code without the err: prefix>")`: `err:sprite.invalid_size` is `Err("sprite.invalid_size")`. A success is `Ok(..)`.
- Floats are written with a decimal point (`4.0`, `1.0e-12`), integers without; the two are never mixed. Arithmetic on `f64` is the float rule of section 2 of the forms document.
- **A negation is always written `(\+ X)`, with its own parentheses.** `\+` binds looser than `and` and `or`, so `\+ A or B` means `\+ (A or B)`. The validator refuses the bare forms. To say "if A then B" write `holds(A) => holds(B)`, not `\+ A or B`. Several `=>` and `&` in one statement are fully parenthesised: `(holds(A) => holds(B)) & (holds(C) => holds(D))`.
- A table's function is `cmd:<id>(Args)` or `qry:<id>(Args)`. A limit is `limit.<name>`. A decision-table row guard exists as a function only when the table's section shows its name; do not invent one.
- No prose, no comments, no `...`, no "etc.". A string is a literal value of the criterion (a code, a name, a hash), never a description.

**What the statement says.** It says what the criterion says: every quantifier, bound, comparison, constant and exception in the text appears in the statement. "Zero violations", "in 100% of cases" and "for N random cases" are the meaning of `all` and the evidence; do not write them as terms. The statement is true or false of the system, not of the test: it never mentions "the test", "the generator" or "N".

**Evidence** says how the statement is checked, taken from the text:

| Text says | Evidence |
|---|---|
| "for 1000 random states", "10,000 generated cases", "in 500 of 500 runs" | `sampled(gen.Name, 1000)`; the number is the number of cases in the text |
| a seed or stream key is named in the text | `sampled(gen.Name, N, "key")` with that key |
| "runs for 10 minutes" (a time-boxed fuzz run) | `timed(gen.Name, 600)`, the seconds |
| every value of a finite set ("each of the 7 kinds and each of the 3 families", "all 16 subsets") | `exhaustive` |
| the text names no sample size and no finite set (typical of an invariant) | `universal` |
| specific values and no "for all" ("(65535, 256) is accepted") | `concrete`, and the statement has no `all` |
| a repository or document check by a tool ("archlint rule X", "a traceability comparison", "a static search") | `static("the tool or rule named in the text")` |

`sampled`, `timed`, `universal` and `exhaustive` need the statement to start with `all(X, Type, ..)`; the evidence covers that outermost quantifier and `Gen` produces a `Type`. Pick the outermost variable to be the whole generated case: if the text generates a pair, a sequence or a document, make `Type` that value (a record type or an `array(T)`), and draw its parts with accessors inside. Inner `all`s range over a finite domain: a finite type, or the elements of the outer value guarded by `holds(array.any(Xs, Same(E))) => ..`. `concrete` and `static` have no sample.

A statement of several top-level parts joined by `&`, each with its own number of cases, takes a list: `evidence := [sampled(gen.A, 1000), sampled(gen.B(50), 1000)]`, one entry per top-level conjunct, in order. A generator with fixed extra parameters is written `gen.B(50)`; it exists as `gen.B :: u64 -> u64 -> u64 -> T`.

## 4. The `test` block

A `test` criterion is a check a test performs; you describe the concrete check and do not turn it into a formula.

```
kind := <the verification word, `-` written `_`>.
<key> := <term>.
```

| `kind` | required keys | optional |
|---|---|---|
| `ui_interaction` | `given`, `do`, `expect` | |
| `golden_image` | `given`, `golden`, `tolerance` | `do`, `expect` |
| `snapshot` | `given`, `golden` | `do`, `expect`, `tolerance` |
| `integration` | `given`, `do`, `expect` | |
| `replay` | `given`, `expect` | `do` |
| `round_trip` | `given`, `forward`, `backward`, `expect` | `samples` |
| `perf_regression` | `workload`, `hardware`, `percentile`, `threshold` | `runs`, `pass_share`, `expect` |
| `mcp_contract` | `given`, `do`, `expect` | |
| `conformance` | `given`, `reference`, `expect` | `tolerance` |
| `inspection` | `procedure`, `expect` | |
| `human_visual` | `procedure`, `expect` | |

`given`, `do` and `expect` are non-empty lists `[a, b]`. What each holds:

- `given`: the inputs and fixtures the text names (a document of N assets, "a fixture with one slice", 1,000 generated sessions as `generated(1000, ..)`), with every count and range of the text. `do`: the script, in order, by widget id (`click("ui:panel.layers")`, `key("Mod+N")`, `drag(..)`, `type(..)`), or the calls made. `expect`: each observed value or property the text requires, one list entry each, as a boolean term (`envelopes_sent == 0`) or a call (`bytes_equal(A, B)`).
- `golden` is the reference the output is compared with (a file, the other build, the pixel editor's output). `tolerance` is `exact` when the text says zero tolerance, exactly, bit for bit or byte for byte, and otherwise the stated bound (`abs(1.0e-12)`, `max_channel_diff(1)`); a tolerance is never left out and never invented.
- `workload` and `hardware` are the `WL-` and `HW-` strings of the text; `percentile` is the integer of the percentile, or a list `[95, 99]` when the text states a bound at each of several percentiles, in which case `threshold` is a list of the same length paired element-wise; `threshold` is the bound or the id of the criterion that states it (`bound(cold_scatter, "AC-PERF-018.4")`); `pass_share` is the share of runs that must pass, when the text says one.
- `reference` of a conformance criterion is what the output is compared with (`native_build`, `pixel-editor("1.3.18")`).
- `procedure` of an inspection or a human judgement is the steps of the review in order, with who reviews and what is scored; `expect` is the pass rule.
- Identifiers are strings: `"ui:panel.palette_usage"`, `"AC-PERF-018.4"`, `"WL-FOR-M"`, `"HW-A"`. Each must be defined in the specification; the validator checks.
- Numbers, names and codes are copied from the text exactly. A count the text gives ("20 rows", "100 completed jobs", "3 cases") is in the block.

## 5. What counts as weakening, and is a defect

A reviewer compares your block with the prose and lists any of these as a defect:

1. **A dropped quantifier or case**: "for each of the 7 kinds and each of the 3 families" written for one kind; one of the three cases of a list omitted; "and" between two requirements written as one of them.
2. **A narrowed range**: `[0.05, 1000]` written `(0.05, 1000]`; "at least 128 bytes" written `> 128`; a generator domain smaller than the text's; a different open or closed end.
3. **A weaker relation**: "exactly" or "if and only if" written as "implies"; "equals" written as "within a tolerance" or the reverse; "at most" written as "less than"; "never" written as "usually"; "every" written as "some"; a tolerance the text does not give, or a bound looser than the text's.
4. **An added assumption**: a guard (`=>`) the text does not state; a precedence between rules the text lists independently; a restriction of the domain ("valid states only"); a default value; a fixed seed or order the text does not name; a condition copied from a neighbouring criterion.
5. **A changed number**: a count, bound, percentile or constant that differs from the text, or a count of cases in the evidence that differs from the text.
6. **A tautology or a vacuous statement**: `holds(true)`, a statement that is its own definition (`f(X) == f(X)`, a function compared with the very table row that defines it when the criterion is about that row's consequence), or a guard that is never satisfiable.
7. **Prose left in the block**: a string that describes instead of naming a value, a function named `works_correctly`, `is_ok`, `as_expected`.
8. **A different subject**: the block checks the implementation's helper while the text names the command, the type or the surface; a different `Err` code; a different id.
9. **A lost part**: the second sentence of the criterion is the one that dropped out. Count the sentences and clauses of the criterion and find each in the block.

Also: do not add what the text does not say, even when it is true and obvious, and do not remove what the text says, even when it is redundant.

## 6. Names

A function, type or generator the specification does not define is written anyway, by these rules, and becomes a hole of that name in the translation (the reviewer or the owner then defines it or renames it):

- Functions: the dotted lower-case form of the spec's own `noema` blocks, area prefix first: `viewport.set_perspective_result`, `sheet.takes_area`, `arch.transition_after_json`. A field of a record is the bare snake-case name of the field (`width(Size)`, `unique_count(Plan)`), as the decision tables write it.
- Types: the snake-case of the Rust type name: `ViewportState` is `viewport_state`, `Id<Layer>` is `id(layer)`, `Vec<u8>` is `array(u8)`, `Option<T>` is `option(T)`, `String` is `str`. A type the text names that has no Rust type is written `<area>.<noun>_case`.
- Entity lookups: before you invent an accessor for a thing that lives in a container of the state (`skeleton.of`, `sprite_by_id`, `layer.in_sprite`), look up the `entity` declarations (`defs --grep "entity <word>"`): `<word>.exists`, `get`, `lookup`, `check`, `ids`, `all`, `count` take the state and the full key path (`layer.exists(State, Document, Sprite, Layer)`), and the key-alone lookups are `find`, `known`, `owner`, `path` (`sprite.known(State, Sprite)`). A name of that family is never invented under another spelling.
- Generators: `gen.<PascalCase>` with the signature `u64 -> u64 -> ..Args -> T`. Reuse `gen.*` blocks (`defs --grep gen.`) before naming a new one.
- The same thing gets the same name in every criterion: before you name a function, search the names you and the `defs` list already use.
- Never put a requirement of the criterion into a name (`valid_and_never_panics`): a name denotes one concept and the statement states the property.

## 7. When the text is unclear

If you must guess to write the block, do not write it. Replace the block by one bullet after the criterion's fields:

```
- **Formal:** ? <the question: what is unclear and the readings you see>
```

(`- **Test:** ?` for a test criterion). Guess means any of: a number or bound the text does not state; two readings of a sentence that give different statements; a reference ("the table", "the rule") that you cannot find or that is not unique; a criterion that contradicts the section it points to; a quantifier whose domain you cannot tell. The question names the criterion's words that are unclear and the readings, in one or two sentences, so the owner can answer with a letter. A question is a correct result; a guessed block is a defect. A `?` and a block never stand together.

## 8. Worked examples

All are in the specification now; the files are named.

**`property`, `unit`: a statement over generated values** (`AC-UI-505.1`, `frontend/viewport/requirements.md`). Text: "For display zoom z and scale s, the grid is drawn if and only if `z * s >= 4`, checked for 1000 random pairs." The pair is the generated case, so it is the one quantified value. "If and only if" is `==` of booleans, not `=>`.

```formal
statement := all(P, ui.zoom_scale_pair,
        holds(ui.grid_drawn(zoom(P), scale(P)) == (zoom(P) * scale(P) >= 4.0))).
evidence := sampled(gen.ZoomScalePair, 1000).
```

The case is the pair (`ui.zoom_scale_pair`, generated by `gen.ZoomScalePair :: u64 -> u64 -> ui.zoom_scale_pair`), not two separate generated numbers: the evidence covers the outermost quantifier only, so a generated tuple of values is one record.

**`property` with two parts and a conditional chain** (`AC-UI-503.3`, same file). The criterion has two sentences with two generators; each is a conjunct with its own evidence entry, and "otherwise `Front`, `Dimetric2to1` or `Custom` by equality" is a chain:

```formal
statement := all(S, viewport_state,
        holds(( perspective_active(S) -> view_kind(S) == Perspective()
              ; projection(S) == ren.front_preset() -> view_kind(S) == Front()
              ; projection(S) == ren.default_projection() -> view_kind(S) == Dimetric2to1()
              ; view_kind(S) == Custom() )))
    & all(Run, viewport_view_run,
        holds(only_projection_and_perspective_hold_view(Run)
              and view_kind(final_state(Run)) == kind_of_last_projection(Run))).
evidence := [sampled(gen.ViewportState, 1000), sampled(gen.ViewportViewRun(50), 1000)].
```

**`unit` with fixed values: `concrete`, and `numerical`** (`AC-EDIT-006.1`, `editor/non-destructive/requirements-model.md`). "Exactly" at fixed points is `==` with no tolerance; "within 1e-12" over sampled values is `=<`; the range of `t` is a guard stated by the text, so it is an `=>`:

```formal
statement := holds(edit.weight(Smooth(), 0.0) == 1.0 and edit.weight(Smooth(), 0.5) == 0.5 and edit.weight(Smooth(), 1.0) == 0.0
              and edit.weight(Linear(), 0.25) == 0.75)
    & all(T, f64,
        holds(0.0 =< T and T =< 1.0)
        => holds(f64.abs(edit.weight(Smooth(), T) - (1.0 - (3.0 * T * T - 2.0 * T * T * T))) =< 1.0e-12
                 and f64.abs(edit.weight(Linear(), T) - (1.0 - T)) =< 1.0e-12)).
evidence := [concrete, sampled(gen.UnitInterval, 10000)].
```

**`exhaustive`** (`AC-ANI-003.2`, `animation/model.md`). The 7 x 3 cases are the finite types; accepted combinations return `Ok`, the rest the named error.

```formal
statement := all(K, value_kind, all(F, driver_family,
        holds(clip.set_driver_result(K, F) == (clip.driver_shape_allows(K, F) -> Ok() ; Err("clip.driver_kind_mismatch"))))).
evidence := exhaustive.
```

**independent implications, no invented precedence** (`AC-DATA-002.2`, `data-model/identity.md`). The text lists four rejection classes without an order; write four implications, not a chain (a chain would add a precedence the text does not state):

```formal
statement := all(T, data.id_text,
        (holds(prefix(T) \== type_prefix()) => holds(data.parse_id(T) == Err(Prefix())))
        & (holds(str.byte_len(body(T)) \== 26) => holds(data.parse_id(T) == Err(Length())))
        & (holds(data.has_digit_outside_alphabet(body(T))) => holds(data.parse_id(T) == Err(Digit())))
        & (holds(data.first_body_char_value(T) >= 8) => holds(data.parse_id(T) == Err(Overflow())))).
evidence := sampled(gen.MutatedIdText, 10000).
```

**`static-analysis`** (`AC-EDIT-002.2`, `editor/non-destructive/requirements-model.md`). The quantified domain is the set the tool scans:

```formal
statement := all(F, edit_anchor_field,
        holds(field_type(F) \== Vec2() and field_type(F) \== Vec3() and field_type(F) \== Transform() and field_type(F) \== Affine3())).
evidence := static("definitions of model.md section 5").
```

**`fuzz` with a duration** (`AC-ARCH-040.1`, `architecture/transition.md`). Two negations, each in its own parentheses; the duration is in seconds:

```formal
statement := all(B, bytes,
        holds((\+ arch.panics(arch.transition_after_json(B))) and (\+ arch.aborts(arch.transition_after_json(B))))).
evidence := timed(gen.ArbitraryBytes, 600).
```

**`invariant` with no sample size** (`INV-ASE-600`, `editor/pixel-editor/sheets/index.md`): `evidence := universal.` with the pairs of cells as inner `all`s over indices guarded by `=>`.

**A question** (`AC-ASE-600.1`, `editor/pixel-editor/formats/ase-chunks-requirements.md`): the text restricts the mutations to "whose magic is not 0xA5E0" but does not say whether the 10,000 random strings are restricted as well, and a random string has the magic with probability 2^-16. Two readings, two different statements, so:

```
- **Formal:** ? Does 'whose magic is not 0xA5E0' also apply to the 10,000 random byte strings of 128 bytes or more? ...
```

**`ui_interaction`** (`AC-UI-827.1`, `frontend/panels/palette-usage.md`): the input script by widget id, the observed value.

```test
kind := ui_interaction.
given := [fixture("palette-usage-rows", 20), panel("ui:panel.palette_usage"), dialog("ui:panel.palette_remap")].
do := [click(header_sort), click(row(1)), click(remap(row(1)))].
expect := [envelopes_sent == 0].
```

**`golden_image`** (`AC-ASE-578.4`, `editor/pixel-editor/parity/part-c.md`): the fixture, the golden, "zero tolerance" is `exact`, both expected facts are in `expect`:

```test
kind := golden_image.
given := [fixture("slice", one_slice(flags([nine_slice, pivot]), keys(2)), key(zero_width))].
do := [decode(pixel-editor_slice_chunk)].
golden := pixel-editor_keys(fields([frame, bounds, centre, pivot])).
tolerance := exact.
expect := [decoded_keys == pixel-editor_keys, decoded_zero_width_key == Hidden()].
```

**`perf_regression`** (`AC-ENV-120.1`, `environments/requirements-spatial-lod.md`): workload, hardware, percentile, the two thresholds by the criteria that state them, and the share of runs:

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := [bound(cold_scatter, "AC-PERF-018.4"), bound(rule_edit_regeneration, "AC-PERF-018.3")].
pass_share := 95.
```

**`round_trip`** (`AC-ANI-001.1`, `animation/model.md`), **`replay`** (`AC-ANI-014.1`, `animation/time.md`), **`conformance`** (`AC-ANI-017.1`, `animation/time.md`), **`integration`** (`AC-ARCH-051.1`, `architecture/queries.md`), **`mcp_contract`** (`AC-MCP-001.1`, `mcp/protocol.md`; `AC-ASE-044.1`), **`snapshot`** (`AC-GRM-014.1`, `synthesis/grammars/fauna/01-plan-model.md`), **`inspection`** (`AC-PRD-001.1`, `requirements/product-foundations.md`) and **`human_visual`** (`AC-ART-025.1`, `rendering/art-direction/requirements-constraints.md`) are written in the specification with the keys of the table in section 4; read them as models of the key names and of how a count in the text becomes a count in the block. In `AC-MCP-001.1` the three concrete requests and their expected answer are in `given` and `expect`; in `AC-GRM-014.1` the committed file is the `golden` and "never writes them" is an `expect`.

### Forms added by ADR-1176

One worked example each; the definitions are in section 10 of the forms document.

**Share** ("holds in at least 95 % of 1000 sampled cases"): the statement is what holds in one case; the share is in the evidence and is 1 to 99, never 100 (that is `sampled`).

```formal
statement := all(C, env.scatter_case, holds(env.member_count(C) >= 1)).
evidence := sampled_share(gen.ScatterCase, 1000, 95).
```

**Per stratum** ("20 cases of each of the 7 kinds"): the outer quantifier is the finite stratum type, the inner one the generated case; the generator takes the stratum as its last argument; the total is 20 x 7.

```formal
statement := all(K, value_kind, all(V, clip.value_case, holds(clip.sample_kind(V) == K))).
evidence := sampled_each(gen.ValueCaseOfKind, 20).
```

**Named vector** (`vector("V-..")` in `reference`, `golden` or `expect`; the id is defined in the generated-vectors table of `implementation/dependency-edges.md`):

```test
kind := conformance.
given := [fixed_inputs(x(1.5), z(-0.0), seed(0x0123456789ABCDEF))].
reference := vector("V-ENV-FINGERPRINT").
expect := [member_fingerprint_hex == vector("V-ENV-FINGERPRINT")].
```

**Counted performance** (an exact count of work units; no hardware, percentile or pass share):

```test
kind := counted.
workload := "WL-FOR-M".
unit := "cell_visit".
threshold := at_most(4096).
```

**Per element of a generated list** (`array.all` / `array.any` with a lambda `X => P`; no inner `all` over a non-finite type: the list is a field of the generated case):

```formal
statement := all(C, scatter.placements_case,
        holds(array.all(placements(C), P => f64.finite(x(P)) and f64.finite(z(P))))).
evidence := sampled(gen.PlacementsCase, 1000).
```

**Not this error; success with a value** (`not_err` for "does not return this code"; `== Ok(V)` for a success that carries `V`):

```formal
statement := all(S, sprite_size, holds(not_err(cmd:sprite.resize(S), "sprite.invalid_size"))).
evidence := sampled(gen.SpriteSize, 100).
```

```formal
statement := all(S, sprite_size, holds(width(S) =< 64) => holds(cmd:sprite.resize(S) == Ok(S))).
evidence := sampled(gen.SpriteSize, 100).
```

**Primitives** (`array.take`, `array.count`, `array.dedup`, `array.has_repeat`, `f64.finite`, `f64.of_int`, `f64.pow`, `v3.distance`) are defined in section 2 of the forms document; use them by those names, and write `f64.of_int`, never `f64.from_int`.

### Scenario test blocks (SCN)

The `test` blocks of the scenario files (`spec/reference-scenarios/SCN-01` to `SCN-06`) share these helpers. They are harness terms, not `def`s: each denotes one thing in every scenario file, and a block never defines a private variant of one.

- `fixture("scn-0N", K)` in `given`: the state of scenario `SCN-0N` after its step `K`, where `K` is a step number or a step label (`"2a"`, `"6a"`); `K = 0` is the preconditions, the state before step 1. As an entry of `do`, the same term restarts the run from that state. Any other `fixture("<name>", ..)` is a named fixture defined in the scenario part that uses it (`c13-cross-host-move` of SCN-06, `scn-05-failure-rows` and `scn-05-paging` of SCN-05, `golden-manifest`, `host clock T0`, `physics_enabled` of SCN-02).
- `run_steps("SCN-0N", A, B)`: a `do` entry that submits steps `A` to `B` of the scenario's step table in order, from the current state, which must be the state after step `A - 1` (a block that starts at the preconditions runs from step 1). The whole range is one entry of `do`.
- `result(K)`: the outcome of the `K`-th entry of `do`, counted from 1 in list order. For a command or a query it is `Ok(V)` or `Err("code")`: `result(K) == Err("code")` compares the refusal, and an accessor or `field(result(K), "name")` applied to it reads the value `V` of a success. The result of `fresh_session` is the list of the outcomes of its calls, in order, read with `array.at(.., I)` from 0.
- `step_result(N)`: the result that step `N` of the table returned (its Expected observable result), in the `run_steps` entry that ran step `N`.
- `step_call("SCN-0N", N, J)`: a `do` entry (or a call inside `fresh_session`) that submits the `J`-th `cmd:` or `qry:` call of the "Canonical command or query" cell of step `N`, counted from 1 in the order the cell lists them (an `eff:` item is not counted), with the payload the cell or the fenced payload it cites gives; it runs from the current state, so a block may resend a call of an earlier step (`step_call("SCN-04", 22, 1)` after step 23), and `result(K)` of it is that call's result. `step_payload("SCN-0N", N, J)` is the payload of the same call as a value, read with `field(.., "name")`. A payload that a block would otherwise write as a string of words (`"SCN-03 step 24 value"`) is one of these two terms, or a term of its constructors when it is short; a string argument names an id, a code or a literal text of the specification, never the description of a value.
- `recorded("name")`: the field `name` of the golden record that the criterion names as the recorded run of the block's own scenario (`project_content_hash`, `revision_head`, `sheet_output_hashes` of `scn-04/recorded-run.golden` for SCN-04, whose digest is an entry of the golden manifest `crates/eidovra-conformance/goldens/manifest.bin`).
- `at(K, Term)`: `Term` evaluated in the state after the `K`-th entry of `do`; `at(0, Term)` is the state of `given`. `Term` carries no state argument: it is a query, an accessor or a `def` applied to that state (`at(1, output_hash("gin_..")) == at(2, output_hash("gin_.."))`).
- `field(V, "name")`: the field of the record or JSON value `V` whose Rust field name is `name`; on `Ok(W)` it reads `W`.
- `fresh_session([Call, ..])`: a `do` entry that runs the calls in order in a new session started from the state of `given` (new host process, empty session state and derived store). `at(K, ..)` of such an entry is the state at the end of its last call.
- `await_job(K)`: a `do` entry that runs to its end the job that the `K`-th entry requested and applies its result to the state; `result` of it is `JobDone(Output)` or `JobFailed("code")`.

The formal and the test blocks of SCN-01 and SCN-02 may also name a state as a value, as the last argument of a `qry:`, a `cmd:` or an area function: `scn.state_after(K)` is the state of `fixture("scn-0N", K)` of the file's own scenario, `scn.state_after_call(K, J)`, `scn.state_at_sim_step(S)` and `scn.run_state_after(K, R)` are the states after the `J`-th call of step `K`, at simulation step `S` and after step `K` in run `R`. Both forms denote the same state; a `fixture` in `given` and the explicit state argument of the same block name the same step. `runs(N, "..")`, `repetitions(N, "..")` and `generated(N, "..")` in `given` state how many times the block is run or how many cases it draws. The other terms of a block are functions of the specification or accessors that the scenario's part 2 defines for its own values (`run_failure_rows`, `row_result`, `row_audit_outcome` and `state_around(Row, "before" | "after")` of SCN-05, `encoded_hash_after(Host, Step)` of SCN-06). SCN-03 and SCN-04 write `fixture`, `run_steps`, `step_call`, `step_payload`, `result`, `at` and `fresh_session` as above and `step_result(N)` for the step result; there is no `run_log` or `recorded_run` fixture: the run is `run_steps`, and the identifiers it returns are `step_result(N)`.

## 9. Self-check before you commit

For each block: (a) every number, range, constant, code and id of the criterion is in the block, and nothing else is; (b) every sentence of the criterion maps to a conjunct or a key; (c) the relation words ("exactly", "iff", "at most", "never", "every") are the relations written; (d) no guard or precedence the text does not state; (e) no bare `\+`; (f) constructors have parentheses; (g) the evidence number is the text's; (h) `python -I tools/specval.py --check` says `0 errors`; (i) the question form is used wherever you guessed.
