# Eidos closure requirements: run identity, query results and catalog typing

Owner: SYN. Requirements added by convergence round 7. They state the identity of a run (equal run keys give equal values, the cache
is keyed by node key alone), the result of every query and command in every status and input, and the typing and bounds of the
catalog operations that earlier text left open. The other requirements are in `requirements-language.md` and
`requirements-runtime.md`.

### REQ-SYN-041 — A run key identifies the values of a run, and the node cache is shared across versions

- **Statement:** Two requests with equal run keys produce equal outputs, including equal `Skeleton` values: no instance id is an input of evaluation, and the bone ids of evaluation are independent of it (`nodes/constraint-attach-deform.md` section 4.2). The node cache is keyed by `NodeKey` alone and is not partitioned by `semantic_hash` (`instances-and-versioning.md` section 5), so a source edit recomputes only the nodes whose keys change.
- **Priority:** must

#### AC-SYN-041.1 — Equal run keys give equal Skeleton values

- **Criterion:** For 1,000 pairs of instances of generators with a `joint_chain` output whose run keys are equal and whose instance ids differ, the two `GenerationOutput` values are byte-equal, every `Skeleton` bone id equals `Id::<Bone>::derived` with root `GeneratorInstance(EVAL_NEUTRAL_INSTANCE)`, and `bind_skeleton` (`semantics/seeds-and-keys.md` section 5.2) gives for each instance the ids of the rule there, pairwise distinct between the two instances, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.equal_run_key_pair,
        holds(canon.encode(first_output(P)) == canon.encode(second_output(P))))
    & all(P, syn.equal_run_key_pair,
        all(I, u64,
            holds(I < array.len(bones(first_skeleton(P))) + array.len(bones(second_skeleton(P))))
            => holds(id(array.at(array.concat(bones(first_skeleton(P)), bones(second_skeleton(P))), I))
                     == id.derived(DerivationKey(GeneratorInstance(eval_neutral_instance()), node_path(P),
                                                 SemanticKey(name(array.at(array.concat(bones(first_skeleton(P)), bones(second_skeleton(P))), I))), 0)))))
    & all(P, syn.equal_run_key_pair,
        all(I, u64,
            holds(I < array.len(bones(syn.bind_skeleton(first_skeleton(P), first_instance(P), output_name(P)))))
            => holds(id(array.at(bones(syn.bind_skeleton(first_skeleton(P), first_instance(P), output_name(P))), I))
                     == id.derived(DerivationKey(GeneratorInstance(first_instance(P)), [output_name(P)],
                                                 SemanticKey(name(array.at(bones(syn.bind_skeleton(first_skeleton(P), first_instance(P), output_name(P))), I))), 0))))
        & all(I, u64,
            holds(I < array.len(bones(syn.bind_skeleton(second_skeleton(P), second_instance(P), output_name(P)))))
            => holds(id(array.at(bones(syn.bind_skeleton(second_skeleton(P), second_instance(P), output_name(P))), I))
                     == id.derived(DerivationKey(GeneratorInstance(second_instance(P)), [output_name(P)],
                                                 SemanticKey(name(array.at(bones(syn.bind_skeleton(second_skeleton(P), second_instance(P), output_name(P))), I))), 0)))))
    & all(P, syn.equal_run_key_pair,
        all(I, u64,
            all(J, u64,
                holds(I < array.len(bones(syn.bind_skeleton(first_skeleton(P), first_instance(P), output_name(P))))
                      and J < array.len(bones(syn.bind_skeleton(second_skeleton(P), second_instance(P), output_name(P)))))
                => holds(id(array.at(bones(syn.bind_skeleton(first_skeleton(P), first_instance(P), output_name(P))), I))
                         \== id(array.at(bones(syn.bind_skeleton(second_skeleton(P), second_instance(P), output_name(P))), J)))))).
evidence := [sampled(gen.EqualRunKeyPair, 1000), sampled(gen.EqualRunKeyPair, 1000), sampled(gen.EqualRunKeyPair, 1000), sampled(gen.EqualRunKeyPair, 1000)].
```

#### AC-SYN-041.2 — An unrelated part addition recomputes only its own nodes

- **Criterion:** For 1,000 generators with at least 10 parts, adding one `part` call whose operands name no existing node and whose key is new, evaluated against the node cache of the run of the earlier version, computes exactly the demanded nodes of the added part and of the nodes that name them (`nodes_computed` equals that count and the computed key set equals that set), and reuses every other demanded node, in 100% of cases; the new version has a different `semantic_hash` and a different run key.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.unrelated_part_addition_case,
        all(R, eval_result,
            all(X, array(gen_node),
                holds(eval.evaluate(new_request(C)) == R
                      and array.filter(array.contains(graph.downstream_nodes(graph(new_request(C)), added_nodes(C))), eval.demanded_nodes(new_request(C))) == X)
                => holds(nodes_computed(R) == array.len(X)
                         and array.sort(eval.computed_keys(R)) == array.sort(array.map(eval.node_key(new_request(C)), X))
                         and nodes_reused(R) == array.len(eval.demanded_nodes(new_request(C))) - array.len(X))))
        & holds(semantic_hash(new_request(C)) \== semantic_hash(old_request(C)) and syn.run_key(new_request(C)) \== syn.run_key(old_request(C)))).
evidence := sampled(gen.UnrelatedPartAddition(10), 1000).
```

### REQ-SYN-042 — Commands and queries have a stated result in every status and input

- **Statement:** `qry:generator.check` lists errors in the validity order, so its first entry is the error of validation. `qry:generator.output`, `qry:generator.parts` and `qry:generator.artifacts` have a stated result for the status `Pending` with and without an earlier output. `cmd:generator.instance_set_version` with the pinned version is a no-op. `cmd:generator.create` refuses a malformed name.
- **Priority:** must

#### AC-SYN-042.1 — The first entry of the check query equals the validation error

- **Criterion:** For 1,000 sources with two or more violations, including at least 100 whose violations are in reverse rule order of declaration (a G2 forward reference on an earlier line and a G1 duplicate name on a later line), the first entry of `qry:generator.check` equals the error that validation returns, which is the duplicate name in the example, and the entries are ordered by rule G10, G1, ..., G9 and within a rule by declaration order, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, syn.multi_violation_source,
        holds(Some(code(array.at(syn.check_errors(S), 0))) == syn.first_error(S)))
    & all(S, syn.reverse_rule_order_source,
        holds(syn.first_error(S) == Some(err:generator.duplicate_name) and code(array.at(syn.check_errors(S), 0)) == err:generator.duplicate_name))
    & all(S, syn.multi_violation_source,
        all(I, u64,
            holds(I + 1 < array.len(syn.check_errors(S)))
            => holds(syn.rule_order_index(array.at(syn.check_errors(S), I)) < syn.rule_order_index(array.at(syn.check_errors(S), I + 1))
                     or (syn.rule_order_index(array.at(syn.check_errors(S), I)) == syn.rule_order_index(array.at(syn.check_errors(S), I + 1))
                         and syn.declaration_index(array.at(syn.check_errors(S), I)) =< syn.declaration_index(array.at(syn.check_errors(S), I + 1)))))).
evidence := [sampled(gen.MultiViolationSource, 1000), sampled(gen.ReverseRuleOrderSource, 100), sampled(gen.MultiViolationSource, 1000)].
```

#### AC-SYN-042.2 — Pending has a result with and without an earlier output

- **Criterion:** For each of `qry:generator.output`, `qry:generator.parts` and `qry:generator.artifacts` and 1,000 instances in status `Pending`, the query returns the value of the latest earlier run when one exists, and `err:generator.output_not_available` with details `status` = `Pending` when none exists, in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [generated(1000, gen.PendingInstance)].
do := [qry:generator.output(document, instance, output_name), qry:generator.parts(document, instance, None()), qry:generator.artifacts(document, instance)].
expect := [earlier_run_exists(instance) => qry:generator.output(document, instance, output_name) == Ok(latest_run_output(instance, output_name)),
           earlier_run_exists(instance) => qry:generator.parts(document, instance, None()) == Ok(syn.part_rows(latest_run_output(instance, "parts"))),
           earlier_run_exists(instance) => qry:generator.artifacts(document, instance) == Ok(artifacts_record(latest_run_output(instance, "artifacts"))),
           (\+ earlier_run_exists(instance)) => qry:generator.output(document, instance, output_name) == Err("generator.output_not_available"),
           (\+ earlier_run_exists(instance)) => qry:generator.parts(document, instance, None()) == Err("generator.output_not_available"),
           (\+ earlier_run_exists(instance)) => qry:generator.artifacts(document, instance) == Err("generator.output_not_available"),
           (\+ earlier_run_exists(instance)) => arch.error_detail(qry:generator.output(document, instance, output_name), "status") == "Pending"
                                                 and arch.error_detail(qry:generator.parts(document, instance, None()), "status") == "Pending"
                                                 and arch.error_detail(qry:generator.artifacts(document, instance), "status") == "Pending"].
```

#### AC-SYN-042.3 — A malformed generator name is refused by create

- **Criterion:** For 1,000 generated names outside `[a-z0-9][a-z0-9._-]*` or outside 1 to 64 bytes, `cmd:generator.create` returns `err:generator.invalid_argument` (arg `name`, reason `bad_name`) before parsing the source, even when the source is invalid or the name is taken, and leaves the state unchanged, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, syn.malformed_name_create_case,
        all(R, command_result,
            holds(cmd:generator.create(state(C), project(C), name(C), source(C)) == R
                  and ((\+ str.matches(name(C), "[a-z0-9][a-z0-9._-]*")) or str.bytes(name(C)) < limit.generator_name_bytes_min or str.bytes(name(C)) > limit.generator_name_bytes_max))
            => holds(R == Err("generator.invalid_argument")
                     and arch.error_detail(R, "arg") == "name"
                     and arch.error_detail(R, "reason") == "bad_name"
                     and arch.state_after(state(C), R) == state(C)))).
evidence := sampled(gen.MalformedNameCreateCase, 1000).
```

#### AC-SYN-042.4 — A migration never reports a post-migration check as a migration rule

- **Criterion:** For 1,000 upgrades whose migrated overrides fail validation, `cmd:generator.instance_set_version` returns the code of `instances-and-versioning.md` section 3.2 for the first failing override in ascending name order, never `err:generator.migration_invalid`, and leaves the instance unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(U, syn.upgrade_with_failing_overrides,
        all(R, command_result,
            all(E, error_code,
                holds(cmd:generator.instance_set_version(state(U), document(U), instance(U), version(U)) == R
                      and syn.override_error(version(U), syn.migrated_overrides(state(U), document(U), instance(U), version(U))) == Some(E))
                => holds(R == Err(E) and not_err(R, "generator.migration_invalid") and arch.state_after(state(U), R) == state(U))))).
evidence := sampled(gen.UpgradeWithFailingOverrides, 1000).
```

### REQ-SYN-043 — Catalog operations are typed and bounded without gaps

- **Statement:** Every catalog operation has a complete signature in the variables of `language/types.md` section 6.1 and states a bound or rule for every argument that it refuses, with the reason code of the refusal. A `Curve3` can be constructed, `div` has an `Int` form, the components of `vec2` and `vec3` may be `Int`, `concat` returns a sorted `Parts`, and one reason code covers a bad part key.
- **Priority:** must

#### AC-SYN-043.1 — Curves and tubes through catalog operations

- **Criterion:** For 1,000 point lists, `polyline3` returns the `Curve::Polyline` through the points, refuses fewer than 2 points, a coordinate with `|x| > GEO_COORD_LIMIT` and a repeated consecutive point with the codes of its row (a non-finite coordinate cannot reach `polyline3`: it is refused earlier, when the value is built, by `checked_scalar` with `err:generator.non_finite`, `language/graph-model.md` section 3), and `tube_samples` over the result produces the mesh of GEO's `Shape::Tube` with `RadiusProfile::Samples` of the same radii, bit-exact, in 100% of cases.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [generated(1000, point_lists), fixture("short_list", points(1)), fixture("out_of_range", coordinate(limit.geo_coord_limit + 1.0)), fixture("repeated", repeated_consecutive_point), fixture("samples", radii_of_same_count)].
golden := stored_goldens("TEST-SYN-061").
tolerance := exact.
do := [catalog.polyline3(points, false), catalog.tube_samples(catalog.polyline3(points, false), radii, "flat", 0.0005), checked_scalar(non_finite, length_dim)].
expect := [catalog.polyline3(points, false) == Ok(Polyline(points, false)),
           catalog.polyline3(short_list, false) == Err("generator.invalid_argument"),
           catalog.polyline3(out_of_range, false) == Err("generator.invalid_argument"),
           catalog.polyline3(repeated, false) == Err("generator.degenerate_geometry"),
           checked_scalar(non_finite, length_dim) == Err("generator.non_finite"),
           bytes_equal(catalog.tube_samples(catalog.polyline3(points, false), radii, "flat", 0.0005), geo_tube_samples_mesh(points, radii))].
```

#### AC-SYN-043.2 — Int arithmetic and Int vector components type-check

- **Criterion:** `div` of two `Int` values returns the quotient truncated toward zero for 10,000 random pairs and `err:generator.arithmetic` for a zero divisor; `vec3` of three `Int` values is the `Vec3<Dimensionless>` of their exact values; `vec3` of an `Int` and a `Scalar<Length>` is `err:generator.type_mismatch`; the `hinge` axes and the `scatter_dart` axis are built by `vec3` calls; in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.int_pair,
        (holds(b(P) \== 0) => holds(catalog.div(a(P), b(P)) == Ok(syn.quotient_toward_zero(a(P), b(P)))))
        & (holds(b(P) == 0) => holds(catalog.div(a(P), b(P)) == Err("generator.arithmetic"))))
    & all(T, syn.int_triple,
        holds(catalog.vec3(x(T), y(T), z(T)) == Ok(Vec3([f64.of_int(x(T)), f64.of_int(y(T)), f64.of_int(z(T))], Dim([0, 0, 0, 0, 0])))))
    & all(M, syn.int_and_length_triple,
        holds(catalog.vec3(first(M), second(M), third(M)) == Err("generator.type_mismatch")))
    & holds(catalog.hinge_axis("x") == catalog.vec3(1, 0, 0)
            and catalog.hinge_axis("y") == catalog.vec3(0, 1, 0)
            and catalog.hinge_axis("z") == catalog.vec3(0, 0, 1)
            and catalog.scatter_dart_axis() == catalog.vec3(0, 1, 0)).
evidence := [sampled(gen.IntPair, 10000), universal, universal, concrete].
```

#### AC-SYN-043.3 — concat returns a sorted Parts

- **Criterion:** For 1,000 lists of `Parts` whose concatenation in input order is not sorted by `(key, emitter, ordinal)`, `concat` returns the `Parts` sorted by that order with normalized ordinals, equal to `compose` of the same parts, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, syn.unsorted_parts_list,
        all(I, u64,
            holds(I + 1 < array.len(catalog.concat(L)))
            => holds((\+ syn.part_identity_before(array.at(catalog.concat(L), I + 1), array.at(catalog.concat(L), I)))))
        & holds(catalog.concat(L) == array.sort(syn.normalize_ordinals(array.fold(array.concat, [], L)), syn.part_identity_before))
        & holds(catalog.concat(L) == catalog.compose(array.fold(array.concat, [], L)))).
evidence := sampled(gen.UnsortedPartsList, 1000).
```

#### AC-SYN-043.4 — Bounds and reasons are those of the catalog rows

- **Criterion:** `polygon_regular` refuses `radius` of 0, a negative `radius`, `radius` below `SHAPE_DIM_MIN` and above `SHAPE_DIM_MAX` with reason `radius_range`, and `sides` outside `3..=256` with reason `sides_range`; `branch` refuses `length` of 0, negative, below `SHAPE_DIM_MIN` and above `SHAPE_DIM_MAX` with reason `length_range`; `part`, `part_empty` and `group` refuse a bad key, and `part` a bad tag, with reason `bad_stream_key`, and `part` refuses a bad material name with reason `bad_material_name`; each boundary value just inside the bound is accepted; in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, syn.valid_catalog_arguments,
        all(R, f64,
            holds(R =< 0.0 or R < limit.geo_shape_dim_min or R > limit.geo_shape_dim_max)
            => holds(catalog.polygon_regular(sides(A), R) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.polygon_regular(sides(A), R), "reason") == "radius_range")))
    & all(A, syn.valid_catalog_arguments,
        all(N, i64,
            holds(N < 3 or N > 256)
            => holds(catalog.polygon_regular(N, radius(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.polygon_regular(N, radius(A)), "reason") == "sides_range")))
    & all(A, syn.valid_catalog_arguments,
        all(L, f64,
            holds(L =< 0.0 or L < limit.geo_shape_dim_min or L > limit.geo_shape_dim_max)
            => holds(catalog.branch(parent(A), count(A), at(A), L, angle(A), spread(A), stream(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.branch(parent(A), count(A), at(A), L, angle(A), spread(A), stream(A)), "reason") == "length_range")))
    & all(A, syn.valid_catalog_arguments,
        all(K, str,
            holds((\+ str.matches(K, "[a-z0-9][a-z0-9._-]*")) or str.bytes(K) < 1 or str.bytes(K) > 64)
            => holds(catalog.part(K, body(A), transform(A), tags(A), material(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.part(K, body(A), transform(A), tags(A), material(A)), "reason") == "bad_stream_key"
                     and catalog.part_empty(K, transform(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.part_empty(K, transform(A)), "reason") == "bad_stream_key"
                     and catalog.group(K, items(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.group(K, items(A)), "reason") == "bad_stream_key")))
    & all(A, syn.valid_catalog_arguments,
        all(T, str,
            holds((\+ str.matches(T, "[a-z0-9][a-z0-9._-]*")) or str.bytes(T) < 1 or str.bytes(T) > 64)
            => holds(catalog.part(key(A), body(A), transform(A), [T], material(A)) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.part(key(A), body(A), transform(A), [T], material(A)), "reason") == "bad_stream_key")))
    & all(A, syn.valid_catalog_arguments,
        all(M, str,
            holds(M \== "" and ((\+ str.matches(M, "[a-z0-9._-]*")) or str.bytes(M) > 64))
            => holds(catalog.part(key(A), body(A), transform(A), tags(A), M) == Err("generator.invalid_argument")
                     and arch.error_detail(catalog.part(key(A), body(A), transform(A), tags(A), M), "reason") == "bad_material_name")))
    & all(A, syn.valid_catalog_arguments,
        holds(result.is_ok(catalog.polygon_regular(sides(A), limit.geo_shape_dim_min))
              and result.is_ok(catalog.polygon_regular(sides(A), limit.geo_shape_dim_max))
              and result.is_ok(catalog.polygon_regular(3, radius(A)))
              and result.is_ok(catalog.polygon_regular(256, radius(A)))
              and result.is_ok(catalog.branch(parent(A), count(A), at(A), limit.geo_shape_dim_min, angle(A), spread(A), stream(A)))
              and result.is_ok(catalog.branch(parent(A), count(A), at(A), limit.geo_shape_dim_max, angle(A), spread(A), stream(A))))).
evidence := [universal, universal, universal, universal, universal, universal, universal].
```
