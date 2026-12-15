# Implementation plan integrity

Owner: IMPL (round 4, writer `conv-r4-impl`). This document defines the requirement that the implementation
documents are complete and self-consistent, which realises the implementation-readiness obligation of the brief
(REQ-PRD-116, source brief section 22). The work package that owns the requirement is WP-49 in
[work-packages-3.md](work-packages-3.md). The packages and gates are in [dependency-graph.md](dependency-graph.md)
and [dependency-edges.md](dependency-edges.md).

### REQ-IMPL-001 — Implementation plan integrity

- **Statement:** The implementation documents define work packages that are complete and consistent with the
  registry. Every work package has the fields Requirements, Depends on and Completion gate. Every requirement of
  the registry, other than those of REQ-PRD and REQ-SCN, is listed in exactly one work package. Every test named in
  a completion gate is defined in the registry. Every dependency edge lies in the same or an earlier gate than the
  package that needs it, so the gate order can be followed without waiting.
- **Priority:** must

#### AC-IMPL-001.1 — Every package has its fields and every requirement has one owner

- **Criterion:** Each `### WP-NN` heading in `implementation/work-packages.md`, `work-packages-2.md` and
  `work-packages-3.md` has a Requirements field, a Depends on field and a Completion gate field. Each `REQ-` identifier
  in the registry whose prefix is not REQ-PRD or REQ-SCN appears in exactly one Requirements field, and no
  Requirements field names an identifier that the registry does not define. Each `TEST-` identifier named in a
  Completion gate field is defined in the registry. A requirement named in a Requirements field stands for every
  `AC-` identifier of that requirement (the binding reading of brief section 22 recorded in AC-PRD-116.1), so the
  acceptance criteria a package completes are those of the requirements it lists, and every `TEST-` identifier whose
  Verifies field names one of those criteria is named in the Completion gate of that package.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(W, impl.work_package,
        holds(impl.has_field(W, "Requirements") and impl.has_field(W, "Depends on") and impl.has_field(W, "Completion gate")))
    & all(R, impl.registry_requirement,
        holds(impl.prefix_of(R) \== "REQ-PRD" and impl.prefix_of(R) \== "REQ-SCN") => holds(array.count(impl.packages(), W => array.any(impl.requirements_field(W), X => X == R)) == 1))
    & all(W, impl.work_package, holds(array.all(impl.requirements_field(W), X => impl.registry_defines(X))))
    & all(W, impl.work_package, holds(array.all(impl.completion_gate_tests(W), T => impl.registry_defines(T))))
    & all(P, impl.work_package, all(T, impl.registry_test,
        holds(array.any(impl.verifies_field(T), A => array.any(impl.requirements_field(P), R => impl.criterion_of_requirement(A, R))))
        => holds(array.any(impl.completion_gate_tests(P), G => G == T)))).
evidence := [static("tools/specval.py --check"), static("tools/specval.py --check"), static("tools/specval.py --check"), static("tools/specval.py --check"), static("tools/specval.py --check")].
```

#### AC-IMPL-001.2 — Dependencies lie in the same or an earlier gate

- **Criterion:** For every package P and every package Q named in the Depends on field of P, Q is listed in the gate
  table of `dependency-graph.md` section 10 in the same gate as P or in an earlier gate. The Depends on fields contain
  no cycle. Noema task identifiers (`WG-` followed by digits) named in Depends on are not counted as packages.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, impl.work_package,
        holds(array.all(array.filter(impl.depends_on_field(P), Q => (\+ impl.is_task_identifier(Q))),
            Q => impl.gate_of(Q) =< impl.gate_of(P))))
    & holds(impl.depends_acyclic()).
evidence := [static("tools/specval.py --check"), static("tools/specval.py --check")].
```

### TEST-IMPL-001 — Work package and gate integrity check

- **Verifies:** AC-IMPL-001.1, AC-IMPL-001.2
- **Method:** static-analysis. `python tools/specval.py --check` reads the files and runs no program of the product. It
  reports every identifier and reference error, checks that each `### WP-NN` heading has the fields Requirements,
  Depends on and Completion gate, and applies the seven steps below as the rules of AC-VER-023.5
  (verification/traceability.md), each violation an error with the file and line of the offending field. The eight
  fixtures of verification/validator-fixtures.md section 6 seed one violation each (two for step 1, one for each other step), and TEST-VER-069 runs them. The
  steps are the definition of the rules; `tools/specval.py` is the mechanism and implements steps 1 to 7 (the function `check_plan` of that file and its fixture runner `run_fixtures`, which reads the fixtures of validator-fixtures.md). The steps read
  `implementation/work-packages.md`, `work-packages-2.md`, `work-packages-3.md` and the gate table of `dependency-graph.md` section 10:
  1. Collect the `### REQ-` headings of every specification file outside `implementation/`, `reviews/` and
        `traceability/`, without the prefixes REQ-PRD and REQ-SCN, and add REQ-IMPL-001. Each must appear in exactly
        one Requirements field, and no Requirements field names an identifier outside this set.
     2. Each `TEST-` identifier in a Completion gate must have a `### TEST-` heading.
     3. For each `### TEST-` heading whose Verifies field names `AC-<AREA>-<NNN>.<n>`, the package whose Requirements
        field lists `REQ-<AREA>-<NNN>` must name that test in its Completion gate. The step applies only when some package lists that requirement: the requirements of REQ-PRD and REQ-SCN are listed by no package (step 1), so a test whose Verifies names a criterion of one of them has no package to name it and is not a violation.
     4. Each package of the three files appears in exactly one gate row of section 10.
     5. Each package named in a Depends on field must appear in the same or an earlier gate row.
     6. The Depends on fields form no cycle (a topological order exists).
     7. The counts of `dependency-graph.md` section 5 (requirements, gate tests) equal the counts of the fields.
  The check passes when `python tools/specval.py --check` reports no error and no step reports a violation. The result of
  the last run is recorded in `dependency-graph.md` section 12.
