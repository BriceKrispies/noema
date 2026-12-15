# Eidos language requirements

Owner: SYN. Requirements for the Eidos canonical graph, its surface syntax, its static checks and its type system. Requirements
for evaluation, generators, variation, commands and the catalog are in `requirements-runtime.md`.

### REQ-SYN-001 — The canonical form is a typed graph with stable keys

- **Statement:** A generator is a typed directed acyclic graph of nodes, each with a stable `GenNodeKey` equal to its binding name. The
  text is a serialization of the graph, and the graph is the only semantics.
- **Priority:** must

#### AC-SYN-001.1 — Parse and print are inverse on graphs

- **Criterion:** For every graph in the corpus of `tests.md` §2 (at least 500 generated and 40 hand-written graphs), `parse(print(G)) == G` holds in 100% of cases under graph equality (`language/graph-model.md` §6).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [corpus("C-GRAPH", at_least(500, generated()), at_least(40, hand_written()))].
forward := [syn.print(graph)].
backward := [syn.parse(printed_source)].
expect := [syn.graph_equal(syn.parse(syn.print(graph)), graph)].
```

#### AC-SYN-001.2 — Keys are binding names

- **Criterion:** For every node of every corpus graph, its key equals the identifier that binds it in the source text, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.corpus_graph,
        holds(syn.node_keys(graph(C)) == syn.binding_identifiers(source(C)))).
evidence := exhaustive.
```

### REQ-SYN-002 — Literals, units and comments are exact

- **Statement:** Numeric literals denote the correctly rounded IEEE binary64 value of their decimal token; unit literals multiply the magnitude by the exact factor of `syntax.md` §4.1; comments and doc lines are preserved as graph data.
- **Priority:** must

#### AC-SYN-002.1 — Literal values

- **Criterion:** For the 10,000 decimal tokens of the literal corpus, the parsed value equals the value of Rust's correctly rounded `f64` parse of the same token in 100% of cases, and every unit literal's stored `value` equals `magnitude * factor(unit)` evaluated in f64 in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, syn.corpus_decimal_token,
        holds(f64.bits(syn.literal_value(T)) == f64.bits(f64.of_decimal(T))))
    & all(U, syn.corpus_unit_literal,
        holds(f64.bits(value(U)) == f64.bits(magnitude(U) * syn.unit_factor(unit(U))))).
evidence := [exhaustive, exhaustive].
```

#### AC-SYN-002.2 — Comment attachment

- **Criterion:** For the comment corpus, every `//` line is attached to the next node of its scope or to `trailing_comments`, and every `///` line to the `doc` of the next node, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, syn.corpus_comment_line,
        holds(kind(L) == Line())
        => holds(syn.comment_target(L) == case(syn.next_item_key(L), [ Some(K) => OnNode(K), None() => Trailing() ])))
    & all(L, syn.corpus_comment_line,
        holds(kind(L) == Doc())
        => holds(syn.comment_target(L) == case(syn.next_item_key(L), [ Some(K) => DocOf(K) ]))).
evidence := [exhaustive, exhaustive].
```

### REQ-SYN-003 — The grammar accepts exactly the specified language

- **Statement:** The parser accepts exactly the sources derivable from the EBNF of `syntax.md` §6 (including the empty list as an argument), with the restrictions of §7 (A-normal form, named arguments only, reserved names, nesting bound), and rejects all others with `err:generator.syntax` or a more specific code.
- **Priority:** must

#### AC-SYN-003.1 — Accept and reject corpus

- **Criterion:** On the grammar corpus of `tests.md` §2 (valid sources and single-mutation invalid sources), the accept/reject decision matches the specification in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, syn.corpus_grammar_source,
        holds(syn.parse_accepts(S) == syn.derivable(S))).
evidence := exhaustive.
```

#### AC-SYN-003.2 — Fuzzing does not panic

- **Criterion:** 10,000,000 mutated sources of length up to 4096 bytes are parsed with no panic and no unbounded time (each parse completes within 50 ms on the reference machine of `performance/`).
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(S, syn.mutated_source,
        holds(str.bytes(S) =< 4096)
        => holds((\+ syn.parse_panics(S)) and syn.parse_duration_ms(S, "HW-A") =< 50)).
evidence := sampled(gen.MutatedSource(4096), 10000000).
```

### REQ-SYN-004 — Static validity is checked in a fixed order

- **Statement:** A graph is valid when rules G1 to G10 of `language/graph-model.md` §8 hold. Validation runs in the order G10, G1, ..., G9 and returns the first violation, deterministically: the violation of the earliest failing rule, and within that rule the node declared first. `qry:generator.check` lists violations in the same order (`commands.md` §4, AC-SYN-042.1).
- **Priority:** must

#### AC-SYN-004.1 — Each rule rejects its violation

- **Criterion:** For each rule G1 to G10, the corpus contains at least 10 sources that violate only that rule; each is rejected with the code of that rule's row in `semantics/errors.md` §3 in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, syn.graph_rule,
        holds(array.len(syn.corpus_sources_violating_only(R)) >= 10))
    & all(S, syn.corpus_single_violation_source,
        holds(syn.first_error(source(S)) == Some(expected_code(S)) and syn.rule_of_code(expected_code(S)) == violated_rule(S))).
evidence := [exhaustive, exhaustive].
```

#### AC-SYN-004.2 — First error is deterministic

- **Criterion:** For 1,000 sources with two or more violations, the returned error equals the first violation in the order G10, G1, G2, ..., G9 in 100% of cases, and repeated checks return the same error in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, syn.multi_violation_source,
        holds(syn.first_error(S) == Some(syn.earliest_violation(S, ["G10", "G1", "G2", "G3", "G4", "G5", "G6", "G7", "G8", "G9"])))
        & all(N, u64, holds(syn.first_error_in_check(S, N) == syn.first_error(S)))).
evidence := sampled(gen.MultiViolationSource, 1000).
```

### REQ-SYN-005 — Type checking follows the judgments and dimension rules

- **Statement:** Every node is assigned exactly one type by the judgments of `language/types.md` §5 and the dimension rules of §7. Dimensions are exact integer exponents. Literal widening is the only implicit conversion.
- **Priority:** must

#### AC-SYN-005.1 — Dimension arithmetic is exact

- **Criterion:** For 100,000 random dimension combinations of operands with exponents in `-4..=4`, the synthesized dimension equals the integer exponent sum or difference of the rules of `language/types.md` §7 in 100% of cases, and results outside `-4..=4` are rejected in 100% of cases. The mixed-dimension call `dot(Vec3<Length>, Vec3<Dimensionless>)` is accepted with result `Scalar<Length>` in 100% of cases, and `dot` of vectors of different arity is `type_mismatch` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.dimension_combination,
        holds(array.all(syn.combined_exponents(form(C), left(C), right(C)), syn.exponent_in_range))
        => holds(syn.synthesized_dim(form(C), left(C), right(C)) == Ok(Dim(syn.combined_exponents(form(C), left(C), right(C))))))
    & all(C, syn.dimension_combination,
        holds((\+ array.all(syn.combined_exponents(form(C), left(C), right(C)), syn.exponent_in_range)))
        => holds(syn.synthesized_dim(form(C), left(C), right(C)) == Err("generator.unit_mismatch")))
    & holds(syn.call_type("dot", [Vec3(Dim([1, 0, 0, 0, 0])), Vec3(Dim([0, 0, 0, 0, 0]))]) == Ok(Scalar(Dim([1, 0, 0, 0, 0]))))
    & all(A, dim,
        all(B, dim,
            holds(syn.call_type("dot", [Vec2(A), Vec3(B)]) == Err("generator.type_mismatch")
                  and syn.call_type("dot", [Vec3(A), Vec2(B)]) == Err("generator.type_mismatch")))).
evidence := [sampled(gen.DimensionCombination, 100000), sampled(gen.DimensionCombination, 100000), concrete, exhaustive].
```

#### AC-SYN-005.2 — Widening only where specified

- **Criterion:** For the widening corpus, an unsuffixed integer is accepted exactly where `Scalar<Dimensionless>` is expected and rejected elsewhere (`unit_mismatch` for other dimensions), in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, syn.widening_case,
        holds(abs(literal(E)) =< 9007199254740992)
        => holds((syn.widened_value(literal(E), expected(E)) \== None()) == (expected(E) == Scalar(Dim([0, 0, 0, 0, 0])))))
    & all(E, syn.widening_case,
        all(D, dim,
            holds(expected(E) == Scalar(D) and D \== Dim([0, 0, 0, 0, 0]))
            => holds(syn.literal_error(literal(E), expected(E)) == Some(err:generator.unit_mismatch)))).
evidence := [exhaustive, exhaustive].
```

### REQ-SYN-006 — Hashes identify generator versions and graphs

- **Statement:** `semantic_hash` is equal for two graphs that differ only in comments, doc lines or spans, and different for graphs that differ in any node, key, argument, default, range or migration. `graph_hash` differs whenever comments or doc lines differ.
- **Priority:** must

#### AC-SYN-006.1 — Comment-only edits keep the semantic hash

- **Criterion:** For 10,000 random comment and whitespace edits of corpus sources, `semantic_hash` is unchanged and `graph_hash` changes in 100% of edits that changed a comment, and is unchanged for whitespace-only edits.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, syn.comment_or_whitespace_edit,
        holds(syn.semantic_hash(syn.parse(edited_source(E))) == syn.semantic_hash(syn.parse(source(E))))
        & (holds(syn.comment_lines(syn.parse(edited_source(E))) \== syn.comment_lines(syn.parse(source(E))))
           => holds(syn.graph_hash(syn.parse(edited_source(E))) \== syn.graph_hash(syn.parse(source(E)))))
        & (holds(edit_kind(E) == WhitespaceEdit())
           => holds(syn.graph_hash(syn.parse(edited_source(E))) == syn.graph_hash(syn.parse(source(E)))))).
evidence := sampled(gen.CommentOrWhitespaceEdit, 10000).
```

#### AC-SYN-006.2 — Semantic edits change the semantic hash

- **Criterion:** For 10,000 random single semantic edits (one key, one argument literal, one default, one range bound, one migration op), `semantic_hash` differs in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, syn.semantic_edit,
        holds(edit_kind(E) == Key() or edit_kind(E) == ArgumentLiteral() or edit_kind(E) == Default() or edit_kind(E) == RangeBound() or edit_kind(E) == MigrationOp())
        => holds(syn.semantic_hash(syn.parse(edited_source(E))) \== syn.semantic_hash(syn.parse(source(E))))).
evidence := sampled(gen.SemanticEdit, 10000).
```

### REQ-SYN-007 — Canonical printing is idempotent and is the formatter

- **Statement:** `print` is defined by `syntax.md` §8.1. Printing a parsed canonical text returns the same text. The formatter query returns `print(G)`.
- **Priority:** must

#### AC-SYN-007.1 — Idempotence

- **Criterion:** For every corpus source `S`, `print(parse(print(parse(S)))) == print(parse(S))` in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [corpus("C-GRAM", valid_sources())].
forward := [syn.canonical(source)].
backward := [syn.canonical(syn.canonical(source))].
expect := [syn.canonical(syn.canonical(source)) == syn.canonical(source)].
```

#### AC-SYN-007.2 — Formatter query

- **Criterion:** `qry:generator.format` on each corpus source returns the same string as `print(parse(S))` in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [corpus("C-GRAM", valid_sources())].
do := [qry:generator.format(source)].
expect := [qry:generator.format(source) == Ok(syn.canonical(source))].
```

### REQ-SYN-008 — Migration blocks are checked statically

- **Statement:** Migration blocks satisfy rules M1 to M4 of `language/graph-model.md` §8 (G9), and their operations refer to declared parameters of the correct versions.
- **Priority:** must

#### AC-SYN-008.1 — Migration rule corpus

- **Criterion:** For each of rules M1, M2, M3 and M4, the corpus contains at least 10 violating sources; each is rejected with `err:generator.migration_invalid` in 100% of cases, and the valid migration corpus is accepted in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, syn.migration_rule,
        holds(array.len(syn.corpus_sources_violating_only(R)) >= 10))
    & all(S, syn.corpus_migration_violating_source,
        holds(syn.first_error(source(S)) == Some(err:generator.migration_invalid)))
    & all(S, syn.corpus_valid_migration_source,
        holds(syn.first_error(source(S)) == None())).
evidence := [exhaustive, exhaustive, exhaustive].
```

### REQ-SYN-009 — Operator sugar maps to the named catalog calls

- **Statement:** Each operator form of `language/types.md` §5.3 parses to the call form it names, with arguments `lhs`, `rhs` or `value`, and prints back as the operator form.
- **Priority:** must

#### AC-SYN-009.1 — Mapping table

- **Criterion:** For each row of the operator table of `language/types.md` §5.3 and each of 100 random operand pairs, the parsed graph equals the graph of the explicit call form in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, syn.operator_row,
        all(P, syn.operand_pair,
            holds(syn.graph_equal(syn.parse(syn.operator_source(R, P)), syn.explicit_call_graph(R, P))))).
evidence := sampled_each(gen.OperandPairOfRow, 100).
```
