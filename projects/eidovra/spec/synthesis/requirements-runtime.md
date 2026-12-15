# Eidos runtime, generator and catalog requirements

Owner: SYN. Requirements for evaluation, memoization, fuel and limits, errors, identity and seeds, generators and instances,
variation sets, commands and queries, the operation catalog, and determinism. Language requirements are in
`requirements-language.md`.

### REQ-SYN-010 — Evaluation is pure, demand-driven and evaluates each node once

- **Statement:** `evaluate` is a pure function of its request. It evaluates only the nodes that outputs transitively demand, and each demanded node at most once per run.
- **Priority:** must

#### AC-SYN-010.1 — Unreached nodes are never evaluated

- **Criterion:** For 1,000 generated graphs with at least one unreached node each, the evaluator's count of evaluated nodes (with an empty cache) equals the count of demanded nodes in 100% of cases (a demanded node is a node reachable from the outputs through the operands that evaluation demands: a lazy `select` or `choose` demands only the operand it selects, `semantics/evaluation.md` section 3), and unreached nodes are type-checked in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Req, eval_request,
        holds(nodes_computed(syn.evaluate_ok(syn.with_cache(Req, syn.empty_cache()))) == array.len(eval.demanded_nodes(Req)))
        & all(N, str,
            holds(array.any(syn.graph_nodes(graph(Req)), syn.same_value(N))
                  and (\+ array.any(syn.reachable_nodes(graph(Req)), syn.same_value(N))))
            => holds(syn.inferred_type(graph(Req), N) \== None()))).
evidence := sampled(gen.UnreachedNodeRequest, 1000).
```

#### AC-SYN-010.2 — Single evaluation per node

- **Criterion:** For the corpus, each demanded node is evaluated exactly once per run in 100% of runs (instrumented counter equals the demanded node count).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Req, syn.corpus_request,
        holds(syn.evaluation_counter(Req) == array.len(eval.demanded_nodes(Req)))
        & all(N, str,
            holds(array.any(eval.demanded_nodes(Req), syn.same_value(N)))
            => holds(syn.node_evaluation_count(Req, N) == 1))).
evidence := exhaustive.
```

### REQ-SYN-011 — Node keys are structural and computable without evaluation

- **Statement:** The node key of a demanded node is a function of its structure, its operand keys, its context, its stream seed and its art direction hash, and is computed without evaluating the node or its operands.
- **Priority:** must

#### AC-SYN-011.1 — Key equality implies value equality

- **Criterion:** For 100,000 pairs of runs drawn from the corpus, whenever two runs produce the same node key for a node, they produce equal values for that node in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.run_pair,
        all(N, str,
            holds(array.any(eval.demanded_nodes(request(first_run(P))), syn.same_value(N))
                  and array.any(eval.demanded_nodes(request(second_run(P))), syn.same_value(N))
                  and syn.node_key(first_run(P), N) == syn.node_key(second_run(P), N))
            => holds(syn.node_value(first_run(P), N) == syn.node_value(second_run(P), N)))).
evidence := sampled(gen.RunPair, 100000).
```

#### AC-SYN-011.2 — Keys are cache-independent

- **Criterion:** For the corpus, the set of node keys of a run is identical with an empty cache and with a full cache in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("corpus-requests")].
do := [EmptyKeys is syn.run_node_keys(syn.with_cache(Req, syn.empty_cache())), FullKeys is syn.run_node_keys(syn.with_cache(Req, cache_entries(syn.evaluate_ok(Req))))].
expect := [array.sort(EmptyKeys) == array.sort(FullKeys)].
```

### REQ-SYN-012 — Results and fuel are independent of the cache

- **Statement:** For a fixed request, outputs, `fuel_used`, the error (if any), and the content of every cache entry are identical with any cache content.
- **Priority:** must

#### AC-SYN-012.1 — Cache equivalence

- **Criterion:** For 10,000 requests with random partial caches, outputs, `fuel_used` and errors are identical to the empty-cache run, every new entry (key, value, fuel) equals the entry of the same key of the empty-cache run, and the keys of the new entries are exactly the keys of the empty-cache run that are not in the cache, in 100% of cases (`semantics/evaluation.md` sections 6.1 and 9.3).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(10000, "request-with-random-partial-cache")].
do := [Partial is syn.evaluate(Req), Empty is syn.evaluate(syn.with_cache(Req, syn.empty_cache()))].
expect := [outputs(Partial) == outputs(Empty), fuel_used(Partial) == fuel_used(Empty), syn.error_of(Partial) == syn.error_of(Empty), syn.subset(syn.entry_triples(cache_entries(Partial)), syn.entry_triples(cache_entries(Empty))), array.sort(eval.computed_keys(Partial)) == array.sort(syn.keys_not_in(eval.computed_keys(Empty), map.keys(cache(Req))))].
```

#### AC-SYN-012.2 — Failure leaves no entries

- **Criterion:** For 1,000 failing runs, the returned value contains no cache entries, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Req, eval_request,
        holds(syn.returned_cache_entries(syn.evaluate(Req)) == [])).
evidence := sampled(gen.FailingRequest, 1000).
```

### REQ-SYN-013 — Incremental regeneration recomputes exactly the downstream nodes

- **Statement:** After a single change of request input, the nodes recomputed are exactly the demanded nodes whose keys changed, which are the nodes that transitively depend on the changed input. Unrelated parts are not recomputed.
- **Priority:** must

#### AC-SYN-013.1 — Recomputed set equals the downstream set

- **Criterion:** For 10,000 single-parameter changes on corpus graphs, the set of nodes computed (the keys of `cache_entries`, which are exactly the demanded nodes whose key is not in the old cache, `semantics/evaluation.md` sections 6.1 and 10.1) equals the set of demanded nodes that transitively name the changed parameter, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(10000, "single-parameter-change-of-corpus-graph")].
do := [Old is syn.evaluate_ok(base_request(Change)), New is syn.evaluate_ok(syn.with_cache(changed_request(Change), cache_entries(Old)))].
expect := [array.sort(eval.computed_keys(New)) == array.sort(array.map(eval.node_key(changed_request(Change)), syn.demanded_nodes_naming(changed_request(Change), changed_parameter(Change))))].
```

#### AC-SYN-013.2 — Unrelated part keys and derived ids are unchanged

- **Criterion:** For a generator with 20 parts, changing the parameters of one part leaves the node keys and derived ids of the other 19 parts unchanged in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.part_change_case,
        holds(array.len(syn.part_keys(before(C))) == 20)
        => all(P, str,
            holds(array.any(syn.part_keys(before(C)), syn.same_value(P)) and P \== changed_part(C))
            => holds(syn.part_node_keys(before(C), P) == syn.part_node_keys(after(C), P)
                     and syn.derived_id_by_key(before(C), P) == syn.derived_id_by_key(after(C), P)))).
evidence := universal.
```

#### AC-SYN-013.3 — Unrelated part values are bit-identical

- **Criterion:** For the same 20-part generator, the values of the other 19 parts are bit-identical to the previous run in 100% of cases.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [fixture("generator-with-parts", 20)].
do := [Before is syn.evaluate_ok(Req), After is syn.evaluate_ok(syn.with_changed_part_parameters(Req, Part))].
golden := [syn.other_part_values(Before, Part)].
tolerance := exact.
expect := [array.len(syn.other_part_values(Before, Part)) == 19, bytes_equal(syn.other_part_values(After, Part), syn.other_part_values(Before, Part))].
```

#### AC-SYN-013.4 — Adding a part changes no existing key

- **Criterion:** For 1,000 generators, adding one `part` call that nothing else names leaves every node key of the previous version unchanged in 100% of cases, and only the new node has new keys.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, "generator")].
do := [Old is syn.graph_node_keys(graph(Req)), Added is syn.with_added_unnamed_part_call(Req), New is syn.graph_node_keys(graph(Added))].
expect := [syn.subset(Old, New), array.sort(syn.keys_not_in(New, Old)) == array.sort(syn.node_keys_of_added_node(Added))].
```

### REQ-SYN-014 — Fuel is metered by exact per-class formulas

- **Statement:** Each demanded node charges its own fuel by the formula of its class (`semantics/limits-and-fuel.md` §3), once, before its operation runs. A run that would exceed `max_fuel` stops with `err:generator.fuel_exhausted`.
- **Priority:** must

#### AC-SYN-014.1 — Formula conformance

- **Criterion:** For every catalog operation and 1,000 random argument sizes, the fuel charged equals the class formula with the stated sizes in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, syn.catalog_operation,
        all(S, array(u64),
            holds(syn.own_fuel(O, S) == fuel.formula(syn.operation_class(O), S)))).
evidence := sampled_each(gen.ArgumentSizesOfOperation, 1000).
```

#### AC-SYN-014.3 — Scatter and polygon charge before work

- **Criterion:** For `scatter_dart` with `count` from 1 to 4096, the charge is `1 + 26 · count` and is made before the first draw, in 100% of cases. For `polygon` with `n` from 3 to 4096 points, the charge is `1 + ceil(n(n−1)/2 / 16)` and is made before the simplicity test, in 100% of cases. A run whose remaining budget is one unit short of a `scatter_dart` charge fails with `fuel_exhausted` with no draw made, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, u64,
        holds(1 =< C and C =< 4096)
        => holds(syn.charge_amount(syn.operation_trace(ScatterDart(), [C])) == 1 + 26 * C
                 and syn.charge_position(syn.operation_trace(ScatterDart(), [C])) < syn.first_draw_position(syn.operation_trace(ScatterDart(), [C]))))
    & all(N, u64,
        holds(3 =< N and N =< 4096)
        => holds(syn.charge_amount(syn.operation_trace(Polygon(), [N])) == 1 + fuel.ceil_div((N * (N - 1)) / 2, 16)
                 and syn.charge_position(syn.operation_trace(Polygon(), [N])) < syn.simplicity_test_position(syn.operation_trace(Polygon(), [N]))))
    & all(C, u64,
        holds(1 =< C and C =< 4096)
        => holds(syn.scatter_dart_run(C, 26 * C) == Err("generator.fuel_exhausted")
                 and syn.scatter_dart_draws_made(C, 26 * C) == 0)).
evidence := [exhaustive, exhaustive, exhaustive].
```

#### AC-SYN-014.2 — Budget boundary

- **Criterion:** A run whose total fuel equals `max_fuel` succeeds, and a run whose total exceeds it by one unit fails with `err:generator.fuel_exhausted` with `used` equal to the total at the failing charge, in 100% of 1,000 boundary tests.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Req, eval_request,
        holds(syn.error_code(syn.evaluate(syn.with_max_fuel(Req, fuel_used(syn.evaluate_ok(Req))))) == None()
              and syn.evaluate(syn.with_max_fuel(Req, fuel_used(syn.evaluate_ok(Req)) - 1)) == Err("generator.fuel_exhausted")
              and arch.error_detail(syn.evaluate(syn.with_max_fuel(Req, fuel_used(syn.evaluate_ok(Req)) - 1)), "used")
                  == syn.total_at_failing_charge(Req, fuel_used(syn.evaluate_ok(Req)) - 1))).
evidence := sampled(gen.BoundaryRequest, 1000).
```

### REQ-SYN-015 — Resource limits have fixed defaults and bounds, checked before allocation

- **Statement:** `ResourceLimits::DEFAULT` holds the values of `semantics/limits-and-fuel.md` §2. A limit is never raised above its maximum. Output sizes are checked before allocation.
- **Priority:** must

#### AC-SYN-015.1 — Defaults and validation

- **Criterion:** `ResourceLimits::DEFAULT` equals the table of `limits-and-fuel.md` §2 field by field in 100% of fields; `validate` rejects every value outside its `[min, max]` range in 100% of 10,000 random trials.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.default_limit(MaxSourceBytes()) == 1048576
              and syn.default_limit(MaxStringBytes()) == 4096
              and syn.default_limit(MaxNodes()) == 4096
              and syn.default_limit(MaxScopeDepth()) == 8
              and syn.default_limit(MaxGenPathDepth()) == 32
              and syn.default_limit(MaxOutputs()) == 16
              and syn.default_limit(MaxListLen()) == 4096
              and syn.default_limit(MaxRepeatCount()) == 4096
              and syn.default_limit(MaxMapItems()) == 4096
              and syn.default_limit(MaxParts()) == 4096
              and syn.default_limit(MaxMeshVertices()) == 1048576
              and syn.default_limit(MaxMeshTriangles()) == 2097152
              and syn.default_limit(MaxCurvePoints()) == 4096
              and syn.default_limit(MaxRasterPixels()) == 16777216
              and syn.default_limit(MaxOctaves()) == 8
              and syn.default_limit(MaxSubdivisionLevels()) == 4
              and syn.default_limit(MaxFuel()) == 50000000
              and syn.default_limit(MaxRunValueBytes()) == 268435456)
    & all(V, syn.limit_value_case,
        holds(value(V) < syn.limit_min(field(V)) or value(V) > syn.limit_max(field(V)))
        => holds(syn.validate(syn.limits_with_field(field(V), value(V))) \== Ok(unit()))).
evidence := [concrete, sampled(gen.LimitValue, 10000)].
```

#### AC-SYN-015.2 — No allocation beyond a limit

- **Criterion:** For 1,000 requests whose outputs would exceed a mesh, curve, raster, list, parts or octave limit, the operation fails with `err:generator.limit_exceeded` before allocating (the allocation counter does not increase) in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Req, eval_request,
        holds(syn.evaluate(Req) == Err("generator.limit_exceeded")
              and syn.allocation_counter(Req, After()) =< syn.allocation_counter(Req, Before()))).
evidence := sampled(gen.OverLimitRequest, 1000).
```

### REQ-SYN-016 — Errors are typed, located and atomic

- **Statement:** Every error is a `GenError` with a kind from the taxonomy of `semantics/errors.md` §2, a span when a source applies, and a graph path. Evaluation never panics on reachable input, and a failed command leaves the state unchanged.
- **Priority:** must

#### AC-SYN-016.1 — Location

- **Criterion:** For every validity error in the corpus, the span covers the offending source text and the graph path names the failing node, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, syn.corpus_validity_error,
        holds(start(span(E)) =< start(syn.offending_text_span(E))
              and end(syn.offending_text_span(E)) =< end(span(E))
              and graph_path(E) == syn.node_path(syn.failing_node(E)))).
evidence := exhaustive.
```

#### AC-SYN-016.2 — No panic

- **Criterion:** 1,000,000 random graphs and request inputs produce `Ok` or a `GenError` with no panic, in 100% of cases. Totality of the definitions is checked by Noema's kernel (ADR-0015); this run is the regression check of the emitted Rust and of the trusted runtime that calls it.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(In, syn.graph_or_request_input,
        holds(syn.emitted_outcome(In) == Ok() or syn.emitted_outcome(In) == GenError())).
evidence := sampled(gen.GraphOrRequestInput, 1000000).
```

#### AC-SYN-016.3 — Atomicity

- **Criterion:** For 1,000 commands that fail after partially preparing a change, the document state after the failure equals the state before in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, "command-failing-after-partial-preparation")].
do := [Before is syn.document_state(State), Outcome is syn.submit(Cmd, State), After is syn.document_state(arch.state_after(State, Outcome))].
expect := [After == Before].
```

### REQ-SYN-017 — Semantic keys and ordinals are stable under parameter changes

- **Statement:** A generated part's identity `(emitter, key, ordinal)` depends only on the graph structure and the part key strings, never on parameter values, seed or cache. Its derived id depends only on that identity and the instance.
- **Priority:** must

#### AC-SYN-017.1 — Identity invariance

- **Criterion:** For 10,000 random parameter and seed changes that keep the part key strings and the stable names of every loop, the identity and derived id of every part whose key is kept are unchanged in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.identity_change_case,
        all(K, str,
            holds(array.any(syn.kept_part_keys(C), syn.same_value(K)))
            => holds(syn.identity_by_key(before(C), K) == syn.identity_by_key(after(C), K)
                     and syn.derived_id_by_key(before(C), K) == syn.derived_id_by_key(after(C), K)))).
evidence := sampled(gen.IdentityChangeCase, 10000).
```

#### AC-SYN-017.3 — Insertion before a named element keeps other identities

- **Criterion:** For 10,000 named loops (`key_of`, `map` over a literal `List<Str>`), inserting one name at the front leaves the identity and derived id of every other element unchanged in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.named_loop_case,
        all(E, str,
            holds(array.any(names(C), syn.same_value(E)))
            => holds(syn.identity(key_of, array.concat([inserted(C)], names(C)), E) == syn.identity(key_of, names(C), E)
                     and syn.derived_id(key_of, array.concat([inserted(C)], names(C)), E) == syn.derived_id(key_of, names(C), E)))).
evidence := sampled(gen.NamedLoopCase, 10000).
```

#### AC-SYN-017.4 — Positional keys renumber later elements

- **Criterion:** For 10,000 loops with `key_of_index`, inserting one element at a random position p (the front being p = 0) changes the key of every element at index p or above to its previous index plus one, and changes the key of no element below p, in 100% of cases (the documented positional rule of ADR-0261).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.positional_insertion_case,
        all(I, u64,
            holds(I < array.len(elements(C)))
            => ((holds(I < position(C)) => holds(syn.loop_key_at(after(C), I) == syn.loop_key_at(before(C), I)))
                & (holds(I >= position(C))
                   => holds(syn.loop_key_at(after(C), I + 1) == key_of_index(base(C), I + 1)
                            and syn.loop_key_at(after(C), I + 1) \== syn.loop_key_at(before(C), I)))))).
evidence := sampled(gen.PositionalInsertionCase, 10000).
```

#### AC-SYN-017.5 — Fingerprints detect a different element

- **Criterion:** For 10,000 insertions before an element in a `key_of_index` loop, the fingerprint of the element that now holds a previously overridden id differs from the recorded fingerprint in 100% of cases. For the same insertions under `key_of`, the fingerprint of every other element is equal to its previous fingerprint in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.positional_insertion_case,
        holds(syn.fingerprint(after(C), overridden_id(C)) \== syn.recorded_fingerprint(before(C), overridden_id(C))))
    & all(C, syn.named_insertion_case,
        all(E, str,
            holds(array.any(syn.other_element_names(C), syn.same_value(E)))
            => holds(syn.fingerprint(after(C), E) == syn.fingerprint(before(C), E)))).
evidence := [sampled(gen.PositionalInsertionCase, 10000), sampled(gen.NamedInsertionCase, 10000)].
```

#### AC-SYN-017.2 — Normalization gives unique identities

- **Criterion:** For 10,000 random collections of parts, `normalize_ordinals` yields unique identities in 100% of cases, and applying it twice is the identity in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ps, array(gen_part),
        all(I, u64,
            all(J, u64,
                holds(I < array.len(Ps) and J < array.len(Ps) and I \== J)
                => holds(syn.identity(array.get(syn.normalize_ordinals(Ps), I)) \== syn.identity(array.get(syn.normalize_ordinals(Ps), J))))))
    & all(Ps, array(gen_part),
        holds(syn.normalize_ordinals(syn.normalize_ordinals(Ps)) == syn.normalize_ordinals(Ps))).
evidence := [sampled(gen.PartCollection, 10000), sampled(gen.PartCollection, 10000)].
```

### REQ-SYN-018 — Random values come only from explicit seeds

- **Statement:** Every random value is `draw_unit_f64` or `draw_u64` of a stream seed derived from the instance seed and a stream key, with the indices stated by each operation. No other randomness exists.
- **Priority:** must

#### AC-SYN-018.1 — Draw reproduction

- **Criterion:** For 100,000 random (seed, stream, index) triples, the value of each random operation equals the value recomputed from the triple by the formulas of contracts §12 in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, syn.seed_stream_index_triple,
        holds(syn.random_operation_value(UnitF64(), seed(T), stream(T), index(T)) == draw_unit_f64(seed.derive(seed(T), stream(T)), index(T))
              and syn.random_operation_value(U64(), seed(T), stream(T), index(T)) == draw_u64(seed.derive(seed(T), stream(T)), index(T)))).
evidence := sampled(gen.SeedStreamIndexTriple, 100000).
```

#### AC-SYN-018.2 — Stream isolation

- **Criterion:** Changing the stream key of one random operation changes none of the values of random operations using other stream keys, in 100% of 10,000 trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, syn.stream_isolation_trial,
        all(O, str,
            holds(array.any(syn.random_operations(before(T)), syn.same_value(O))
                  and O \== changed_operation(T)
                  and syn.stream_key(before(T), O) \== syn.stream_key(before(T), changed_operation(T)))
            => holds(syn.operation_value(before(T), O) == syn.operation_value(after(T), O)))).
evidence := sampled(gen.StreamIsolationTrial, 10000).
```

### REQ-SYN-019 — The gradient noise function is exact and bounded

- **Statement:** `noise_gradient` equals the function of `nodes/noise-pattern-material.md` §1 exactly, and its value lies in `[−1, 1]`.
- **Priority:** must

#### AC-SYN-019.1 — Exact reference values

- **Criterion:** For 10,000 (point, scale, octaves, seed) test vectors stored in the test suite, the computed f64 bit pattern equals the stored value in 100% of cases on native x86-64, native aarch64 and wasm32.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("noise-test-vectors", 10000)].
reference := [syn.stored_noise_bits(V)].
tolerance := exact.
expect := [syn.noise_bits_on(native_x86_64(), V) == syn.stored_noise_bits(V), syn.noise_bits_on(native_aarch64(), V) == syn.stored_noise_bits(V), syn.noise_bits_on(wasm32(), V) == syn.stored_noise_bits(V)].
```

#### AC-SYN-019.3 — Lacunarity and gain bounds

- **Criterion:** `lacunarity` values 1 and 4 are accepted; 0.5, 4.000001, 1e200 and NaN are rejected with `err:generator.invalid_argument` (arg `lacunarity`) in 100% of cases. `gain` values in `(0, 1]` are accepted and 0 and 1.5 rejected in 100% of cases. With the accepted maximum (`lacunarity = 4`, 8 octaves) no intermediate value is infinite, checked for 1,000 random points in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.check_lacunarity(1.0) == Ok(unit())
              and syn.check_lacunarity(4.0) == Ok(unit())
              and syn.check_lacunarity(0.5) == Err("generator.invalid_argument")
              and syn.check_lacunarity(4.000001) == Err("generator.invalid_argument")
              and syn.check_lacunarity(1.0e200) == Err("generator.invalid_argument")
              and syn.check_lacunarity(f64.nan()) == Err("generator.invalid_argument")
              and arch.error_detail(syn.check_lacunarity(0.5), "arg") == "lacunarity"
              and arch.error_detail(syn.check_lacunarity(4.000001), "arg") == "lacunarity"
              and arch.error_detail(syn.check_lacunarity(1.0e200), "arg") == "lacunarity"
              and arch.error_detail(syn.check_lacunarity(f64.nan()), "arg") == "lacunarity")
    & all(G, f64,
        holds(0.0 < G and G =< 1.0)
        => holds(syn.check_gain(G) == Ok(unit())))
    & holds(syn.check_gain(0.0) \== Ok(unit()) and syn.check_gain(1.5) \== Ok(unit()))
    & all(P, syn.noise_point,
        all(V, f64,
            holds(array.any(syn.noise_intermediate_values(P, 4.0, 8), syn.same_value(V)))
            => holds(f64.finite(V)))).
evidence := [concrete, universal, concrete, sampled(gen.NoisePoint, 1000)].
```

#### AC-SYN-019.4 — Coordinate range

- **Criterion:** For `q * f` components of absolute value 2^53 + 2 and a non-finite `q`, `noise_gradient` returns `err:generator.arithmetic` with reason `coordinate_range` or `non_finite` in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, syn.out_of_range_coordinate_case,
        holds(syn.noise_gradient_result(Q) == Err("generator.arithmetic")
              and (arch.error_detail(syn.noise_gradient_result(Q), "reason") == "coordinate_range"
                   or arch.error_detail(syn.noise_gradient_result(Q), "reason") == "non_finite"))).
evidence := exhaustive.
```

#### AC-SYN-019.2 — Range

- **Criterion:** For 1,000,000 random inputs, the result lies in `[−1, 1]` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.noise_input,
        holds(f64.abs(noise.gradient(point(P), scale(P), octaves(P), lacunarity(P), gain(P), seed(P))) =< 1.0)).
evidence := sampled(gen.NoiseInput, 1000000).
```

### REQ-SYN-020 — Generators and instances are versioned and validated

- **Statement:** A generator is a library entry with consecutive immutable versions. An instance pins one version, stores only its overrides and seed, and every override is validated against the pinned version.
- **Priority:** must

#### AC-SYN-020.1 — Version numbering

- **Criterion:** For 1,000 random sequences of source replacements, version numbers are consecutive from 1, and a new number is added exactly when the canonical text changes, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, syn.replacement_sequence,
        all(K, u64,
            holds(K =< array.len(sources(S)))
            => holds(syn.version_numbers(syn.generator_after(S, K)) == array.tabulate(syn.latest_version(syn.generator_after(S, K)), I, I + 1)))
        & all(K, u64,
            holds(K < array.len(sources(S)))
            => holds(syn.latest_version(syn.generator_after(S, K + 1))
                     == syn.latest_version(syn.generator_after(S, K))
                        + (syn.canonical(array.get(sources(S), K)) \== syn.latest_source(syn.generator_after(S, K)) -> 1 ; 0)))).
evidence := sampled(gen.ReplacementSequence, 1000).
```

#### AC-SYN-020.2 — Override validation

- **Criterion:** For each row of the validation table of `instances-and-versioning.md` §3.2, the corresponding invalid override is rejected with its error code in 100% of cases, and valid overrides are accepted in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Row, syn.override_validation_row,
        holds(syn.override_error(version_of(Row), invalid_overrides_of(Row)) == Some(syn.row_error(Row))))
    & all(V, syn.valid_override_case,
        holds(syn.override_error(version_of(V), overrides_of(V)) == None())).
evidence := [exhaustive, universal].
```

#### AC-SYN-020.3 — Graph edit keys and layout are deterministic

- **Criterion:** For 10,000 random sequences of `GraphEdit` values applied to random valid graphs, two applications from the same generator record give equal results (source, `next_node_index`, `layout`, allocated keys) in 100% of cases; every allocated key is a valid `GenNodeKey` not bound in the graph before the edit; and the result of an edit list that changes nothing creates no version in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.graph_edit_case,
        holds(syn.edit_result_in_run(generator_record(C), edits(C), 1) == syn.edit_result_in_run(generator_record(C), edits(C), 2)))
    & all(C, syn.graph_edit_case,
        all(K, str,
            holds(array.any(syn.allocated_keys(generator_record(C), edits(C)), syn.same_value(K)))
            => holds(syn.is_gen_node_key(K) and (\+ graph.has_key_anywhere(syn.latest_graph(generator_record(C)), K)))))
    & all(C, syn.graph_edit_case,
        holds(syn.edit_changes_text(generator_record(C), edits(C)) == false)
        => holds(syn.edited_version(generator_record(C), edits(C)) == syn.latest_version(generator_record(C)))).
evidence := [sampled(gen.GraphEditCase, 10000), sampled(gen.GraphEditCase, 10000), sampled(gen.GraphEditCase, 10000)].
```

#### AC-SYN-020.4 — Connect source kinds

- **Criterion:** For one generator holding a `param`, a `let` constant, a `let` call node, an `output` declaration and a node inside a `map` scope block, `Connect` accepts each of the first three as `from` and produces the argument `GenOperand::Name(from)`, and refuses the `output` declaration and the scope-block node with `err:generator.invalid_argument` (reason `bad_source`) leaving the source unchanged, in 100% of cases; a `from` naming no node gives `err:generator.unknown_name`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.error_code(syn.connect_command("p")) == None()
              and syn.error_code(syn.connect_command("c")) == None()
              and syn.error_code(syn.connect_command("k")) == None()
              and syn.connect_operand("p") == Name("p")
              and syn.connect_operand("c") == Name("c")
              and syn.connect_operand("k") == Name("k")
              and syn.connect_command("o") == Err("generator.invalid_argument")
              and syn.connect_command("s") == Err("generator.invalid_argument")
              and arch.error_detail(syn.connect_command("o"), "reason") == "bad_source"
              and arch.error_detail(syn.connect_command("s"), "reason") == "bad_source"
              and syn.connect_source_after("o") == syn.connect_source_before()
              and syn.connect_source_after("s") == syn.connect_source_before()
              and syn.connect_command("missing") == Err("generator.unknown_name")).
evidence := concrete.
```

### REQ-SYN-021 — Migrations upgrade instances deterministically

- **Statement:** An instance upgraded along a version chain applies each block in ascending order with the operations of `instances-and-versioning.md` §4.3, then validates the result. Downgrades are refused.
- **Priority:** must

#### AC-SYN-021.1 — Behaviour is preserved for new defaults

- **Criterion:** For 1,000 random instances with a migration that adds a parameter with a `default` operation, the upgraded instance's effective parameters equal the old effective parameters for every pre-existing parameter in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, syn.default_migration_instance,
        all(P, str,
            holds(array.any(syn.pre_existing_params(I), syn.same_value(P)))
            => holds(syn.effective_param(syn.upgraded_instance(I), P) == syn.effective_param(I, P)))).
evidence := sampled(gen.DefaultMigrationInstance, 1000).
```

#### AC-SYN-021.2 — Downgrade refusal

- **Criterion:** For 1,000 random downgrade targets, the command fails with `err:generator.version_downgrade` and leaves the instance unchanged, in 100% of cases; and for 1,000 instances with a target equal to the pinned version the command returns `()`, leaves the state byte-equal, records no undo step and emits no job, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, syn.downgrade_case,
        holds(cmd:generator.instance_set_version(document(T), instance(T), version(T), state(T)) == Err("generator.version_downgrade")
              and arch.state_after(state(T), cmd:generator.instance_set_version(document(T), instance(T), version(T), state(T))) == state(T)))
    & all(I, syn.pinned_version_case,
        holds(cmd:generator.instance_set_version(document(I), instance(I), syn.instance_version(state(I), document(I), instance(I)), state(I)) == Ok((state(I), []))
              and syn.undo_step_count(arch.state_after(state(I), cmd:generator.instance_set_version(document(I), instance(I), syn.instance_version(state(I), document(I), instance(I)), state(I)))) == syn.undo_step_count(state(I)))).
evidence := [sampled(gen.DowngradeCase, 1000), sampled(gen.PinnedVersionCase, 1000)].
```

### REQ-SYN-022 — Generated entities receive derived ids

- **Statement:** A generated part becomes a document entity with the derived id of its `DerivationKey`; no generated entity receives an authored id, and no derived id depends on parameter values or seed.
- **Priority:** must

#### AC-SYN-022.1 — Id function

- **Criterion:** For 100,000 random derivation keys, the id created for a generated part equals `Id::derived` of its key in 100% of cases, and its origin bit is 1 in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, derivation_key,
        holds(syn.generated_part_id(K) == id.derived(K)
              and id.origin_bit(syn.generated_part_id(K)) == 1)).
evidence := sampled(gen.DerivationKey, 100000).
```

### REQ-SYN-023 — Evaluation runs as resumable jobs with explicit status

- **Statement:** Every evaluation is an `Effect::Job` of kind `GeneratorEval` whose steps are deterministic, cancellable between steps, and whose status (`Current`, `Pending`, `Stale`, `NotRun`) is computed from the derived store.
- **Priority:** must

#### AC-SYN-023.1 — Step equivalence

- **Criterion:** For 1,000 corpus requests, the result of running the job in one step equals the result of running it with `step_units` of 1, 4,096 and 1,048,576, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("corpus-requests", 1000)].
do := [OneStep is syn.run_job_in_one_step(Req), Steps1 is syn.run_job(Req, 1), Steps4096 is syn.run_job(Req, 4096), Steps1048576 is syn.run_job(Req, 1048576)].
expect := [Steps1 == OneStep, Steps4096 == OneStep, Steps1048576 == OneStep].
```

#### AC-SYN-023.2 — Cancellation

- **Criterion:** For 1,000 cancellations at random step boundaries, no result is stored for the cancelled run, no query returns an error for it, and `qry:generator.status` returns the status computed without that run in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.cancelled_run_case,
        holds(syn.stored_result(C) == None()
              and syn.errors_of_queries_for_run(C) == []
              and qry:generator.status(document(C), instance(C), syn.state_after_cancel(C)) == Ok(syn.status_without_run(C)))).
evidence := sampled(gen.CancelledRun, 1000).
```

#### AC-SYN-023.3 — Failed status is visible

- **Criterion:** For 1,000 failing runs, `qry:generator.status` returns `Failed` with the same `GenError` as the run in 100% of cases; after a successful run for the same run key it returns `Current` in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.failing_then_succeeding_run,
        holds(qry:generator.status(document(C), instance(C), syn.state_after_failure(C)) == Ok(Failed(run_key(C), syn.run_error(C)))
              and qry:generator.status(document(C), instance(C), syn.state_after_success(C)) == Ok(Current(run_key(C))))).
evidence := sampled(gen.FailingThenSucceedingRun, 1000).
```

#### AC-SYN-023.4 — Cancellation latency

- **Criterion:** For the most expensive work item at default limits (one chunk of `displace` at 1,048,576 vertices and 8 octaves, 1,048,576 units, `evaluation.md` §11.1), the time from a cancel request to the end of the job is at most 500 ms on the reference machine of `performance/`, in 100% of 20 timed runs.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := [syn.displace_chunk(1048576, 8, 1048576), syn.cancel_request_to_job_end()].
hardware := "HW-A".
percentile := 100.
threshold := [bound(cancel_to_job_end_ms, 500)].
runs := 20.
pass_share := 100.
```

#### AC-SYN-023.5 — Step budget is a bounded parameter

- **Criterion:** A `step_units` of 0 or 1,048,577 is rejected with `err:generator.invalid_argument` (arg `step_units`, reason `step_budget`) in 100% of cases; 1, 4,096 and 1,048,576 are accepted in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(arch.error_detail(syn.eval_step(syn.initial_job_state(), 0), "arg") == "step_units"
              and syn.eval_step(syn.initial_job_state(), 0) == Err("generator.invalid_argument")
              and arch.error_detail(syn.eval_step(syn.initial_job_state(), 0), "reason") == "step_budget"
              and syn.eval_step(syn.initial_job_state(), 1048577) == Err("generator.invalid_argument")
              and arch.error_detail(syn.eval_step(syn.initial_job_state(), 1048577), "arg") == "step_units"
              and arch.error_detail(syn.eval_step(syn.initial_job_state(), 1048577), "reason") == "step_budget"
              and syn.error_code(syn.eval_step(syn.initial_job_state(), 1)) == None()
              and syn.error_code(syn.eval_step(syn.initial_job_state(), 4096)) == None()
              and syn.error_code(syn.eval_step(syn.initial_job_state(), 1048576)) == None()).
evidence := concrete.
```

#### AC-SYN-023.6 — Every step is within the job bound

- **Criterion:** For the corpus of 1,000 requests and for `displace` at 1,048,576 vertices and 8 octaves, run with `step_units` = 1,048,576, every step reports at most 1,048,576 units, the units of each chunked node sum to its own fuel, and the result equals the one-step result bit for bit, in 100% of steps and requests; a script over the class table of `limits-and-fuel.md` §3 confirms that no class other than `D` has an own fuel above 1,048,576 at the limit maxima.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("corpus-requests", 1000), fixture("displace-request", 1048576, 8)].
do := [Steps is syn.run_job_steps(Req, 1048576), OneStep is syn.run_job_in_one_step(Req)].
expect := [syn.max_step_units(Steps) =< 1048576, syn.chunk_units_sum(Steps) == syn.own_fuel_of_chunked_nodes(Req), syn.job_result(Steps) == OneStep, for_each(Class, ["C", "S", "L", "P", "G", "T", "Q", "N", "R", "K", "Y", "M"], fuel.class_at_limit_maxima(Class) =< 1048576)].
```

### REQ-SYN-024 — Authored changes are undoable and derived data is not

- **Statement:** Generator, instance and variation commands change authored data and are undoable as one history step. Evaluation changes only the derived store and is never undone.
- **Priority:** must

#### AC-SYN-024.1 — Undo restores the prior state

- **Criterion:** For 1,000 random sequences of authored commands followed by undo of each, the document equals its state before the sequence in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, "authored-command-sequence")].
do := [Before is syn.document_state(State), After is syn.document_state(syn.undo_each(syn.apply_commands(State, Seq), array.len(Seq)))].
expect := [After == Before].
```

### REQ-SYN-025 — Variation sets are validated families

- **Statement:** A variation set names a base instance, a count of 1 to 64, distributions over at most 32 varied parameters, and locked parameters, and is valid only when the rules V1 to V7 of `variation.md` §2 hold.
- **Priority:** must

#### AC-SYN-025.1 — Rule corpus

- **Criterion:** For each rule V1 to V7, the corpus contains at least 10 violating definitions; each is rejected with the code named in `variation.md` §2 in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, syn.variation_rule,
        holds(array.len(syn.corpus_violations(R)) >= 10))
    & all(D, syn.corpus_violating_definition,
        holds(array.any(syn.rule_error_codes(syn.violated_rule(D)), syn.same_value(syn.rejection_code(D))))).
evidence := [exhaustive, exhaustive].
```

### REQ-SYN-026 — Member configurations are pure and independent of count

- **Statement:** The configuration of member `k` is a pure function of the set, the base instance, its version and `k`. It does not depend on `count`.
- **Priority:** must

#### AC-SYN-026.1 — Count independence

- **Criterion:** For 10,000 random sets and member indices, the configuration of member `k` is identical for `count = k + 1` and for any larger `count` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, syn.set_member_case,
        all(Count, u64,
            holds(member_index(S) + 1 < Count and Count =< limit.variation_count_max)
            => holds(syn.variation_member(syn.with_count(set(S), member_index(S) + 1), base(S), version(S), member_index(S))
                     == syn.variation_member(syn.with_count(set(S), Count), base(S), version(S), member_index(S))))).
evidence := sampled(gen.SetMemberCase, 10000).
```

#### AC-SYN-026.3 — Full-range integer distribution

- **Criterion:** For `UniformInt` with `lo = i64::MIN` and `hi = i64::MAX`, and for 100,000 random `u`, the value lies in `[lo, hi]` and equals `lo + min(span − 1, floor(u · span))` computed in i128, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(U, syn.unit_draw,
        holds(-9223372036854775808 =< syn.uniform_int(-9223372036854775808, 9223372036854775807, U)
              and syn.uniform_int(-9223372036854775808, 9223372036854775807, U) =< 9223372036854775807
              and syn.uniform_int(-9223372036854775808, 9223372036854775807, U)
                  == -9223372036854775808 + i128.min(18446744073709551615, f64.floor_to_i128(U * f64.of_i128(18446744073709551616))))).
evidence := sampled(gen.UnitDraw, 100000).
```

#### AC-SYN-026.2 — Distribution bounds

- **Criterion:** For 100,000 random members of uniform distributions, each sampled value lies within its distribution's bounds in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, syn.uniform_member_case,
        holds(lo(distribution_of(M)) =< syn.sampled_value(M) and syn.sampled_value(M) =< hi(distribution_of(M)))).
evidence := sampled(gen.UniformMemberCase, 100000).
```

### REQ-SYN-027 — Families are generated and materialized with shared art direction

- **Statement:** Every member of a set is evaluated with the document's art direction. Materialization creates one authored instance per requested member with the configuration of that member, undoable as one transaction.
- **Priority:** must

#### AC-SYN-027.1 — Shared art direction

- **Criterion:** For 1,000 generated families, every member's run key contains the document's art direction hash in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, syn.generated_family,
        all(K, u64,
            holds(K < array.len(syn.family_members(F)))
            => holds(syn.run_key_art_hash(F, K) == Some(syn.document_art_hash(document(F)))))).
evidence := sampled(gen.Family, 1000).
```

#### AC-SYN-027.2 — Materialized equals computed

- **Criterion:** For 1,000 random materializations, each created instance's overrides and seed equal the computed member configuration in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, syn.materialization_case,
        all(I, instance,
            holds(array.any(syn.created_instances(M), syn.same_value(I)))
            => holds(overrides(I) == overrides(syn.variation_member(set(M), base(M), version(M), syn.member_index_of(M, I)))
                     and seed(I) == seed(syn.variation_member(set(M), base(M), version(M), syn.member_index_of(M, I)))))).
evidence := sampled(gen.MaterializationCase, 1000).
```

#### AC-SYN-027.3 — No duplicate materialization

- **Criterion:** For 1,000 random materialization lists that contain one member already held by an instance of the document, the command returns `err:variation.already_materialized` naming that member and creates no instance, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, syn.materialization_list_case,
        holds(cmd:variation.materialize(document(L), set(L), members(L), state(L)) == Err("variation.already_materialized")
              and arch.error_detail(cmd:variation.materialize(document(L), set(L), members(L), state(L)), "index") == held_member(L)
              and syn.instances(arch.state_after(state(L), cmd:variation.materialize(document(L), set(L), members(L), state(L))), document(L)) == syn.instances(state(L), document(L)))).
evidence := sampled(gen.MaterializationListCase, 1000).
```

### REQ-SYN-028 — Every command and query is generated for MCP and the CLI

- **Statement:** Each command and query of `commands.md` is reachable through an MCP tool and a CLI form generated from the same definition, with identical behaviour.
- **Priority:** must

#### AC-SYN-028.2 — Rename

- **Criterion:** `cmd:generator.rename` to a name already in use is `err:generator.name_taken`, a malformed name is `err:generator.invalid_argument` (reason `bad_name`), and an undone rename restores the previous name, in 100% of 1,000 trials.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(T, syn.rename_trial,
        holds(cmd:generator.rename(project(T), generator(T), name_in_use(T), state(T)) == Err("generator.name_taken")
              and cmd:generator.rename(project(T), generator(T), malformed_name(T), state(T)) == Err("generator.invalid_argument")
              and arch.error_detail(cmd:generator.rename(project(T), generator(T), malformed_name(T), state(T)), "reason") == "bad_name"
              and syn.generator_name(syn.undo_last(arch.state_after(state(T), cmd:generator.rename(project(T), generator(T), new_name(T), state(T)))), project(T), generator(T))
                  == syn.generator_name(state(T), project(T), generator(T)))).
evidence := sampled(gen.RenameTrial, 1000).
```

#### AC-SYN-028.1 — Surface parity

- **Criterion:** For each command and query of `commands.md` and 100 random payloads each, the MCP tool and the CLI form return results equal to the direct transition or query in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("commands-md-operations"), generated(100, "payload")].
do := [Mcp is syn.mcp_tool_result(Operation, Payload), Cli is syn.cli_form_result(Operation, Payload), Direct is syn.direct_result(Operation, Payload)].
expect := [Mcp == Direct, Cli == Direct].
```

### REQ-SYN-029 — The catalog covers every required operation family

- **Statement:** The catalog provides operations for shape construction, branching, extrusion, tapering, segmentation, subdivision, articulation, mirroring, symmetry, scattering, repetition, noise, displacement, pattern generation, constraint application, attachment, deformation, material assignment, rasterization, conditional generation and semantic composition, each with the signature, defaults, class and errors of its catalog table.
- **Priority:** must

#### AC-SYN-029.1 — Family coverage

- **Criterion:** Each of the 21 families named in this requirement contains at least one operation in the catalog tables, checked by a script over the tables, in 100% of families.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(syn.requirement_families()) == 21)
    & all(F, syn.operation_family,
        holds(array.len(syn.family_operations(F)) >= 1)).
evidence := [static("script over the catalog tables"), static("script over the catalog tables")].
```

### REQ-SYN-030 — Each operation is independently testable with golden outputs

- **Statement:** Every catalog operation has golden inputs and outputs that test it without the other operations, and its golden outputs are produced by the canonical evaluator and stored in the test suite.
- **Priority:** must

#### AC-SYN-030.1 — Golden coverage

- **Criterion:** Every catalog operation has at least one golden test in `tests.md` §4, in 100% of operations, and each golden test passes bit-exactly on every supported platform.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [fixture("catalog-operations"), fixture("tests-md-section-4-golden-tests")].
golden := [syn.golden_test_outputs(Op)].
tolerance := exact.
expect := [array.len(syn.golden_tests_of(Op)) >= 1, for_each(Test, syn.golden_tests_of(Op), for_each(Platform, [native_x86_64(), native_aarch64(), wasm32()], syn.golden_output_bits(Test, Platform) == syn.stored_golden_bits(Test)))].
```

#### AC-SYN-030.2 — Transform composition rule

- **Criterion:** For 100,000 random pairs of transforms, `transform_compose` is defined exactly when the outer scale is uniform or the inner rotation is the identity, and each defined result equals the two-step application to 1,000 random points, bit-exact, in 100% of pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.transform_pair_case,
        holds((not_err(syn.transform_compose(outer(C), inner(C)), "generator.invalid_argument"))
              == ((x(scale(outer(C))) == y(scale(outer(C))) and y(scale(outer(C))) == z(scale(outer(C))))
                  or rotation(inner(C)) == quat.identity)))
    & all(C, syn.transform_pair_case,
        holds(not_err(syn.transform_compose(outer(C), inner(C)), "generator.invalid_argument"))
        => all(P, v3,
            holds(array.any(points(C), syn.same_value(P)))
            => holds(syn.bits(syn.transform_point(syn.transform_compose(outer(C), inner(C)), P))
                     == syn.bits(syn.transform_point(outer(C), syn.transform_point(inner(C), P)))))).
evidence := [sampled(gen.TransformPairCase(1000), 100000), sampled(gen.TransformPairCase(1000), 100000)].
```

#### AC-SYN-030.3 — Mirror quaternion

- **Criterion:** For 100,000 random transforms and reflections, `mirror` gives the transform `(F t, F R F, s)` whose quaternion is the `(w, v')` rule of `nodes/surface-and-composition.md` §3, and the mirrored transform applied to the mirrored body equals `F` applied to the original world point, bit-exact, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.mirror_case,
        holds(translation(syn.mirror_transform(transform(C), axis(C))) == syn.reflect(axis(C), translation(transform(C)))
              and quat.w(rotation(syn.mirror_transform(transform(C), axis(C)))) == quat.w(rotation(transform(C)))
              and quat.vec(rotation(syn.mirror_transform(transform(C), axis(C)))) == syn.negate_off_axis(axis(C), quat.vec(rotation(transform(C))))
              and scale(syn.mirror_transform(transform(C), axis(C))) == scale(transform(C))))
    & all(C, syn.mirror_case,
        holds(syn.bits(syn.transform_point(syn.mirror_transform(transform(C), axis(C)), syn.reflect(axis(C), body_point(C))))
              == syn.bits(syn.reflect(axis(C), syn.transform_point(transform(C), body_point(C)))))).
evidence := [sampled(gen.MirrorCase, 100000), sampled(gen.MirrorCase, 100000)].
```

#### AC-SYN-030.4 — scatter_dart grid equals brute force

- **Criterion:** For 10,000 random `(count, extent, min_spacing, stream)` requests, the accepted points of the grid evaluation equal the brute-force acceptance points, bit-exact, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, syn.scatter_dart_request,
        holds(syn.bits(syn.accepted_points_grid(R)) == syn.bits(syn.accepted_points_brute_force(R)))).
evidence := sampled(gen.ScatterDartRequest, 10000).
```

#### AC-SYN-030.6 — Rasterize camera

- **Criterion:** For 1,000 random parts and art directions, the raster position of each body corner computed by the equation of `nodes/noise-pattern-material.md` §5.1 equals the position REN uses for that point, bit-exact, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.part_and_art_direction,
        all(P, v3,
            holds(array.any(syn.body_corners(part(C)), syn.same_value(P)))
            => holds(syn.bits(syn.raster_position_equation(C, P)) == syn.bits(ren.raster_position(C, P))))).
evidence := sampled(gen.PartAndArtDirection, 1000).
```

#### AC-SYN-030.5 — Polygon predicate

- **Criterion:** For 100,000 random ring pairs including collinear and touching cases, the simplicity result equals the result of the exact `orient2d` predicate in 100% of cases; a collinear overlap is `degenerate_geometry` with reason `self_touching` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.ring_pair,
        holds(syn.polygon_simplicity(P) == syn.exact_orient2d_simplicity(P)))
    & all(P, syn.ring_pair,
        holds(syn.has_collinear_overlap(P))
        => holds(syn.polygon(P) == Err("generator.degenerate_geometry")
                 and arch.error_detail(syn.polygon(P), "reason") == "self_touching")).
evidence := [sampled(gen.RingPair, 100000), sampled(gen.RingPair, 100000)].
```

#### AC-SYN-030.7 — Primitives equal their GEO shapes

- **Criterion:** For every primitive operation of `nodes/shape-and-topology.md` §2 (`ellipsoid`, `sphere`, `capsule`, `box`, `frustum`, `tube`, `lathe`, `extrude`) and for 1,000 random argument sets within its bounds, the mesh of the operation equals, bit for bit, the `mesh` of GEO's tessellation of the corresponding `Shape` with the `Tessellation` of §1.1 (vertex order, vertex count, triangle count, part ids and UVs), in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, syn.primitive_op, all(A, syn.primitive_arguments,
        holds(syn.bits(syn.primitive_mesh(O, A)) == syn.bits(mesh(geo.tessellate(syn.primitive_shape(O, A), geo.tessellation(chord_error(A)))))))).
evidence := sampled_each(gen.PrimitiveArguments, 1000).
```

#### AC-SYN-030.8 — Clamped parts satisfy their box

- **Criterion:** For 10,000 random parts (translated, rotated and scaled transforms) and random boxes with `min <= max`, the part returned by `constrain` in `"clamp"` mode has the identity transform and passes `constrain` in `"reject"` mode with the same `min` and `max`, and a part that already passes `"reject"` is returned by `"clamp"` with the same world-space vertices, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.part_and_box_case,
        holds(x(box_min(C)) =< x(box_max(C)) and y(box_min(C)) =< y(box_max(C)) and z(box_min(C)) =< z(box_max(C)))
        => (holds(transform_of(syn.constrained_part(part(C), "clamp", box_min(C), box_max(C))) == transform.identity
                  and not_err(syn.constrain(syn.constrained_part(part(C), "clamp", box_min(C), box_max(C)), "reject", box_min(C), box_max(C)), "generator.constraint_violated"))
            & (holds(not_err(syn.constrain(part(C), "reject", box_min(C), box_max(C)), "generator.constraint_violated"))
               => holds(syn.world_vertices(syn.constrained_part(part(C), "clamp", box_min(C), box_max(C))) == syn.world_vertices(part(C)))))).
evidence := sampled(gen.PartAndBoxCase, 10000).
```

#### AC-SYN-030.9 — Segment clipping

- **Criterion:** For 10,000 random meshes, axes and strictly ascending cut lists of up to 255 values, the pieces of `segment` satisfy: the sum of the triangle areas of all pieces equals the area of the input within 1e-12 relative; every vertex created on a cut has that cut as its coordinate along the axis, exactly; every triangle of piece `j` lies in `lo_j <= c <= hi_j`; a triangle flat on a cut is in exactly one piece; the part ids and winding of the input triangles are kept; and a second run gives bit-identical pieces, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.segment_case,
        holds(f64.abs(syn.total_area(syn.segment_pieces(C)) - syn.mesh_area(mesh(C))) =< 1.0e-12 * syn.mesh_area(mesh(C)))
        & all(V, syn.cut_vertex,
            holds(array.any(syn.cut_created_vertices(C), syn.same_value(V)))
            => holds(syn.axis_coordinate(position(V), axis(C)) == cut_of(V)))
        & all(J, u64,
            all(T, syn.triangle,
                holds(J < array.len(syn.segment_pieces(C)) and array.any(syn.piece_triangles(C, J), syn.same_value(T)))
                => holds(syn.piece_lo(C, J) =< syn.triangle_axis_min(T, axis(C)) and syn.triangle_axis_max(T, axis(C)) =< syn.piece_hi(C, J))))
        & all(T, syn.triangle,
            holds(array.any(syn.input_triangles(C), syn.same_value(T)) and syn.triangle_on_cut(C, T))
            => holds(array.len(syn.pieces_containing(C, T)) == 1))
        & all(T, syn.triangle,
            all(U, syn.triangle,
                holds(array.any(syn.input_triangles(C), syn.same_value(T)) and array.any(syn.derived_triangles(C, T), syn.same_value(U)))
                => holds(part_id(U) == part_id(T) and syn.winding(U) == syn.winding(T))))
        & holds(syn.bits(syn.segment_pieces_in_run(C, 1)) == syn.bits(syn.segment_pieces_in_run(C, 2)))).
evidence := sampled(gen.SegmentCase(255), 10000).
```

#### AC-SYN-030.10 — Error code coverage

- **Criterion:** For each `err:generator.*` code of `semantics/errors.md` §3, at least one corpus case or golden test raises it with exactly the details keys of its row, in 100% of codes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Code, syn.generator_error_code,
        holds(array.any(syn.corpus_and_golden_cases(), syn.raises_with_details(Code, syn.row_details_keys(Code))))).
evidence := exhaustive.
```

### REQ-SYN-031 — Termination is guaranteed by construction

- **Statement:** The Eidos language has no recursion, no user functions and no unbounded loop. Every loop is bounded by a limit, and every run is bounded by fuel.
- **Priority:** must

#### AC-SYN-031.1 — Grammar and catalog conformance

- **Criterion:** No production of `syntax.md` §6 and no catalog operation takes a graph or a function as an argument other than a bounded scope, in 100% of checked productions and operations (static check).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, syn.grammar_production,
        all(K, syn.argument_kind,
            holds(array.any(syn.argument_kinds(P), syn.same_value(K)))
            => holds(K \== Graph() and K \== Function())))
    & all(O, syn.catalog_operation,
        all(K, syn.argument_kind,
            holds(array.any(syn.argument_kinds(O), syn.same_value(K)))
            => holds(K \== Graph() and K \== Function()))).
evidence := [static("grammar productions of syntax.md section 6"), static("catalog operations")].
```

### REQ-SYN-032 — Results are bit-identical across platforms

- **Statement:** For every request, the outputs of `evaluate` are bit-identical on native x86-64, native aarch64 and wasm32.
- **Priority:** must

#### AC-SYN-032.1 — Conformance vectors

- **Criterion:** For the 10,000 conformance requests of `tests.md` §5, the output hashes are equal on all three targets in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("conformance-requests", 10000)].
reference := [syn.output_hash(Req, native_x86_64())].
expect := [syn.output_hash(Req, native_aarch64()) == syn.output_hash(Req, native_x86_64()), syn.output_hash(Req, wasm32()) == syn.output_hash(Req, native_x86_64())].
```

#### AC-SYN-032.2 — Emitted code agrees with the reference machine

- **Criterion:** For the 10,000 conformance requests of `tests.md` §5, the output hash of the Rust code emitted from the Eidos definitions (ADR-0015) equals the output hash of Noema's reference machine for the same definitions, in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("conformance-requests", 10000)].
reference := [syn.noema_reference_output_hash(Req)].
expect := [syn.emitted_rust_output_hash(Req) == syn.noema_reference_output_hash(Req)].
```

### REQ-SYN-033 — Graphs and outputs are inspectable

- **Statement:** The node list of any instance's graph and the status and output of any instance are available through queries, without evaluation of anything except the output query.
- **Priority:** must

#### AC-SYN-033.1 — Inspection completeness

- **Criterion:** For 1,000 corpus graphs, `qry:generator.inspect` returns one `NodeView` per declared node, in declaration order, with the inferred type of every node, in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("corpus-graph-instances", 1000)].
do := [Views is qry:generator.inspect(document(Corpus), instance(Corpus), state(Corpus))].
expect := [array.len(Views) == array.len(syn.declared_nodes(Corpus)), syn.view_keys(Views) == syn.declared_node_keys(Corpus), syn.view_types(Views) == syn.inferred_types(Corpus)].
```

### REQ-SYN-034 — Library definitions are stored canonically

- **Statement:** A generator version stores the canonical text of its graph. Parsing the stored text reproduces the graph exactly.
- **Priority:** must

#### AC-SYN-034.1 — Stored text reproduces the graph

- **Criterion:** For every version in the corpus, parsing the stored source yields a graph equal to the graph that was stored, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("corpus-versions")].
forward := [syn.stored_source(Version)].
backward := [syn.parse(syn.stored_source(Version))].
expect := [syn.parse(syn.stored_source(Version)) == syn.stored_graph(Version)].
```

### REQ-SYN-035 — Evaluation has no ambient authority

- **Statement:** Evaluation reads no file, network, clock, environment variable or process state, and creates no thread. Its only inputs are the fields of `EvalRequest`.
- **Priority:** must

#### AC-SYN-035.2 — Dependency graph is acyclic

- **Criterion:** The crate dependency graph of `architecture/crate-graph.md`, including `eidovra-synth-render`, contains no cycle; the set of crates that `eidovra-synth` depends on is exactly `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art` and `eidovra-rig`, so it has no dependency on `eidovra-render-core` or `eidovra-env`; and `eidovra-synth-render` depends on `eidovra-synth` and `eidovra-render-core` only. Checked in 100% of checks (DEF-SYN-R1-002; the recorded graph is ARCH's, DEF-ARCH-R2-160).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(arch.crate_graph_cycles() == [])
    & holds(array.sort(arch.crate_dependencies("eidovra-synth")) == array.sort(["eidovra-math", "eidovra-seed", "eidovra-base", "eidovra-geometry", "eidovra-raster", "eidovra-art", "eidovra-rig"])
            and (\+ array.any(arch.crate_dependencies("eidovra-synth"), syn.same_value("eidovra-render-core")))
            and (\+ array.any(arch.crate_dependencies("eidovra-synth"), syn.same_value("eidovra-env"))))
    & holds(array.sort(arch.crate_dependencies("eidovra-synth-render")) == array.sort(["eidovra-synth", "eidovra-render-core"])).
evidence := [static("crate-graph of architecture/crate-graph.md"), static("crate-graph of architecture/crate-graph.md"), static("crate-graph of architecture/crate-graph.md")].
```

#### AC-SYN-035.1 — Static check

- **Criterion:** The emitted `eidovra-synth` source contains no use of the forbidden APIs of contracts §2 (checked by the lint configuration of ARCH as a regression check; the definitions are checked by Noema's kernel, ADR-0015), in 100% of files.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, syn.emitted_synth_source_file,
        all(A, str,
            holds(array.any(syn.apis_used(F), syn.same_value(A)))
            => holds((\+ array.any(contracts.forbidden_apis(), syn.same_value(A)))))).
evidence := static("lint configuration of ARCH over the emitted eidovra-synth source").
```

### REQ-SYN-036 — Native library budgets may be lowered for one run and never raised

- **Statement:** A caller may pass, for one run, a lower value of any budget that a native generator library declares. A raised value is refused before any work, and the value of a run that succeeds does not depend on the budgets it was given (`semantics/limits-and-fuel.md` §2.1, ADR-0272).
- **Priority:** must

#### AC-SYN-036.1 — Raised values are refused, lowered values accepted

- **Criterion:** For 1,000 requests per declared budget, a value above the declared upper bound, submitted through `cmd:generator.evaluate` (the only entry of a SYN surface, `semantics/limits-and-fuel.md` rule LB2), is refused with `err:generator.limit_exceeded` (details `limit`, `value`, `max`; the one code of ADR-0021, which amends ADR-0296 item 4) before any node is evaluated, and never with `err:grm.param_out_of_range`, in 100% of cases; a value at or below the bound, including 0, is accepted by the registry in 100% of cases; and a name the library does not declare is refused with `err:generator.unknown_name` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, syn.declared_budget,
        all(V, u64,
            holds(V > upper(B))
            => holds(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B)) == Err("generator.limit_exceeded")
                     and arch.error_detail(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B)), "limit") == name(B)
                     and arch.error_detail(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B)), "value") == V
                     and arch.error_detail(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B)), "max") == upper(B)
                     and syn.nodes_evaluated_by(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B))) == 0
                     and not_err(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map(B, V), state(B)), "grm.param_out_of_range"))))
    & all(B, syn.declared_budget,
        all(V, u64,
            holds(V =< upper(B))
            => holds(syn.budget_above_declared(state(B), document(B), instance(B), syn.budget_map(B, V)) == false
                     and syn.budget_unknown(state(B), document(B), instance(B), syn.budget_map(B, V)) == false)))
    & all(B, syn.declared_budget,
        all(N, str,
            holds((\+ syn.budget_declares(B, N)))
            => holds(cmd:generator.evaluate(document(B), instance(B), None(), syn.budget_map_named(N, 0), state(B)) == Err("generator.unknown_name")))).
evidence := [sampled_each(gen.BudgetValueAbove, 1000), sampled_each(gen.BudgetValueAtOrBelow, 1000), sampled_each(gen.UndeclaredBudgetName, 1000)].
```

#### AC-SYN-036.2 — Lowering changes only which runs fail

- **Criterion:** For 10,000 generated inputs of a native library and every pair of admissible budget vectors under which both runs succeed, the output hashes are equal in 100% of cases; and the run key of §5 is the same for both requests, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.budget_pair_case,
        holds(syn.error_code(syn.evaluate(syn.request_with_budgets(input(C), budgets_a(C)))) == None()
              and syn.error_code(syn.evaluate(syn.request_with_budgets(input(C), budgets_b(C)))) == None())
        => holds(output_hash(syn.evaluate_ok(syn.request_with_budgets(input(C), budgets_a(C)))) == output_hash(syn.evaluate_ok(syn.request_with_budgets(input(C), budgets_b(C))))
                 and syn.run_key(syn.request_with_budgets(input(C), budgets_a(C))) == syn.run_key(syn.request_with_budgets(input(C), budgets_b(C))))).
evidence := sampled(gen.BudgetPairCase, 10000).
```
