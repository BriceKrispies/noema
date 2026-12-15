# Eidos invariants

Owner: SYN. Properties that hold in every state and for every input, checked by the tests of `tests.md`. Each invariant is
verified by at least one test there.

### INV-SYN-001 — The type of a node is a function of the graph alone

- **Statement:** For a valid graph, the type of every node is determined by the graph and does not depend on parameter values, seed, cache content or evaluation.
- **Verification:** property

```formal
statement := all(R, syn.valid_graph_request,
        all(I, u64,
            holds(I < array.len(eval.evaluated_nodes(R)))
            => holds(syn.value_type(eval.node_value(R, array.at(eval.evaluated_nodes(R), I)))
                     == syn.node_type(graph(R), array.at(eval.evaluated_nodes(R), I))))).
evidence := universal.
```

### INV-SYN-002 — Checking never evaluates a node

- **Statement:** Type checking and validity checking run without invoking any operation's evaluation. The only evaluation is `evaluate`, and only over demanded nodes.
- **Verification:** unit

```formal
statement := all(S, str, holds(syn.operation_evaluations_during_check(S) == 0))
    & all(R, syn.valid_graph_request,
        all(I, u64,
            holds(I < array.len(eval.evaluated_nodes(R)))
            => holds(array.contains(eval.demanded_nodes(R), array.at(eval.evaluated_nodes(R), I))))).
evidence := [universal, universal].
```

### INV-SYN-003 — Evaluation is pure and evaluates each demanded node once

- **Statement:** `evaluate` returns the same result for the same request regardless of how many times, in what thread, or on what platform it is called, and each demanded node is evaluated at most once per run.
- **Verification:** replay

```test
kind := replay.
given := [corpus("C-REQ"), platforms([native_x86_64, native_aarch64, wasm32])].
do := [eval.evaluate(request), repeat(eval.evaluate(request)), in_thread(eval.evaluate(request), thread), on_platform(eval.evaluate(request), platform)].
expect := [result(call) == result(first_call), node_evaluation_count(run, node) =< 1].
```

### INV-SYN-004 — Results and fuel are independent of the cache

- **Statement:** For every request, outputs, `fuel_used`, errors and the content of new cache entries are identical for every cache content, and the keys of the new cache entries are exactly the keys of the empty-cache run that are not in the cache (`semantics/evaluation.md` sections 6.1 and 9.3).
- **Verification:** replay

```test
kind := replay.
given := [corpus("C-REQ"), caches([empty(), random_partial(), full()])].
do := [eval.evaluate(request, cache), eval.evaluate(request, empty())].
expect := [outputs(result_with_cache) == outputs(result_with_empty_cache),
           fuel_used(result_with_cache) == fuel_used(result_with_empty_cache),
           error(result_with_cache) == error(result_with_empty_cache),
           syn.subset(syn.entry_triples(cache_entries(result_with_cache)), syn.entry_triples(cache_entries(result_with_empty_cache))),
           array.sort(eval.computed_keys(result_with_cache)) == array.sort(syn.keys_not_in(eval.computed_keys(result_with_empty_cache), map.keys(cache)))].
```

### INV-SYN-005 — No run exceeds its resource limits

- **Statement:** A successful run has `fuel_used <= max_fuel` and `value_bytes <= max_run_value_bytes`, and every output it produces is within the bounds of `semantics/limits-and-fuel.md` §4.4.
- **Verification:** property

```formal
statement := all(R, syn.successful_run,
        holds(fuel_used(R) =< max_fuel(limits(R)) and value_bytes(R) =< max_run_value_bytes(limits(R)))
        & all(I, u64,
            holds(I < array.len(map.values(outputs(R))))
            => holds(case(array.at(map.values(outputs(R)), I),
                 [ Mesh3(M) => vertex_count(M) =< max_mesh_vertices(limits(R)) and triangle_count(M) =< max_mesh_triangles(limits(R)),
                   Curve2(C) => array.len(points(C)) =< max_curve_points(limits(R)),
                   Curve3(C) => array.len(points(C)) =< max_curve_points(limits(R)),
                   Raster(_, P) => width(P) * height(P) =< max_raster_pixels(limits(R)),
                   List(_, Items) => array.len(Items) =< max_list_len(limits(R)),
                   Parts(Ps) => array.len(Ps) =< max_parts(limits(R)),
                   _ => true ])))).
evidence := universal.
```

### INV-SYN-006 — Random values are determined by the seed, the stream key and the index

- **Statement:** Every random value of a run equals `draw_unit_f64` or `draw_u64` of the stream seed of its stream key and its draw index, and of nothing else.
- **Verification:** property

```formal
statement := all(R, syn.run_case,
        all(I, u64,
            holds(I < array.len(unit_draws(R)))
            => holds(drawn(array.at(unit_draws(R), I))
                     == draw_unit_f64(seed.derive(seed(R), stream_key(array.at(unit_draws(R), I))), draw_index(array.at(unit_draws(R), I)))))
        & all(I, u64,
            holds(I < array.len(u64_draws(R)))
            => holds(drawn(array.at(u64_draws(R), I))
                     == draw_u64(seed.derive(seed(R), stream_key(array.at(u64_draws(R), I))), draw_index(array.at(u64_draws(R), I)))))).
evidence := universal.
```

### INV-SYN-007 — Stored derived facts match the stored source, and overrides match their version

- **Statement:** For every stored generator version, its hashes, parameter list and output list are equal to those recomputed from its stored source. For every instance, its overrides validate against its pinned version and its version exists.
- **Verification:** property

```formal
statement := all(S, app_state,
        all(V, generator_version,
            holds(array.contains(syn.stored_versions(S), V))
            => holds(semantic_hash(V) == syn.semantic_hash(syn.parse(source(V)))
                     and graph_hash(V) == syn.graph_hash(syn.parse(source(V)))
                     and params(V) == syn.param_specs(syn.parse(source(V)))
                     and outputs(V) == syn.output_specs(syn.parse(source(V))))))
    & all(S, app_state,
        all(D, id(document),
            all(I, id(instance),
                holds(map.has(syn.instances(S, D), I))
                => holds(syn.override_error(syn.instance_version(S, D, I), syn.instance_overrides(S, D, I)) == None()
                         and (\+ syn.version_unknown(S, syn.instance_generator(S, D, I), Some(syn.instance_version(S, D, I)))))))).
evidence := [universal, universal].
```
