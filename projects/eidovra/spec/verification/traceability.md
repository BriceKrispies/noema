# Traceability: acceptance criteria to tests

Owner: VER. Subsystem index: [index.md](index.md). Every requirement is verified through its
acceptance criteria; every criterion is verified by at least one test; every test is defined once in
the specification and once in code. This file defines the conventions that make that chain checkable
and the two stages of the check.

## 1. Identifiers

- A test id is `TEST-<AREA>-<NNN>`, with `<NNN>` three or more digits, allocated in increasing order
  by its owner (identifiers §2.1). The area is the owner of the test's subject, so an ARCH test is
  `TEST-ARCH-*` even when it runs in `eidovra-core`'s test binary.
- A test definition is a heading `### TEST-<AREA>-<NNN> — <title>` with the fields `Verifies` and
  `Method` (identifiers §4). `Verifies` lists one or more `AC-*` or `INV-*` ids. `Method` lists one or
  more methods of identifiers §5, separated by commas.
- In code, the test function carries a doc comment whose first token is the test id, for example
  `/// TEST-VER-005: exhaustive budget`. The id occurs exactly once in the test sources of the
  workspace.
- **Generated tests.** A test function that a generator writes (command-conformance.md §2,
  ui-mcp-tests.md §2.2) has no doc comment of its own. The generator carries each test id in one doc
  comment in its source, and the id occurs once there. The generator writes a `GeneratedCheckList`
  (types.md) that lists each id and the number of generated functions that carry it. Stage B (§3,
  step 1) reads that list and not the generated functions. A generated function is counted under the id
  of its generator; a generated function without an id, or with an id absent from the list, is an orphan.
  This is the one rule for generated tests; the other documents cite it as §1 of this file.

## 2. Method compatibility

A test verifies an acceptance criterion when the criterion's `Verification` method is one of the
test's `Method` values, or when the test's method is a stronger method that the table below allows.

| Criterion `Verification` | Accepted test `Method` values |
|---|---|
| `exhaustive` | `exhaustive` |
| `property` | `property`, `exhaustive`, `round-trip` |
| `round-trip` | `round-trip`, `property` |
| `numerical` | `numerical`, `property`, `exhaustive` |
| `unit` | `unit`, `integration` |
| `integration` | `integration` |
| `golden-image` | `golden-image` |
| `snapshot` | `snapshot` |
| `replay` | `replay`, `conformance` |
| `conformance` | `conformance` |
| `fuzz` | `fuzz` |
| `ui-interaction` | `ui-interaction` |
| `mcp-contract` | `mcp-contract` |
| `perf-regression` | `perf-regression` |
| `static-analysis` | `static-analysis` |
| `human-visual` | `human-visual` |
| `inspection` | `inspection` |

A criterion whose `Verification` is not in this table has no accepted test method and fails the
check. A test that lists a method its criteria do not accept is a deficiency of the test.

## 3. The two stages

**Stage A, specification side.** `tools/specval.py --check` reads every `Verifies` field and fails on
a reference to an undefined `AC-*` or `INV-*` id (identifiers §4 and §8). It also reports every
requirement without criteria and every criterion whose method is not in identifiers §5. The check
does not require a test for every criterion while an owner has not yet written its tests, so
Stage A is run on every change.

**Stage B, code side.** The traceability binary in `eidovra-conformance` (a tool, dev-dependency
only) runs at the stack tip. It performs the following steps:

1. Parse every test id from the doc comments of all test sources in the workspace, and every test
   definition from the `tests.md` files of all areas. For each generator of §1 (generated tests), read
   its `GeneratedCheckList` in place of the generated functions, and record the function count per id.
2. Report every test definition with no code occurrence (a missing test) and every code occurrence with
   no definition (an orphan test). Each id must occur exactly once in code, or, for a generated test, once
   in its generator's source.
3. For every criterion, collect the tests that `Verifies` it. A criterion with no test is reported.
4. For every test, check method compatibility (§2) against each of its criteria.
5. For every criterion with `Class: subjective`, require at least one test with `Method` containing
   `human-visual`.
6. Write the traceability report (§4).

Stage B fails the gate G2 (routine) on any reported item. No item is exempt: an area whose
implementation has not started is simply not on the stack, and the work-package order of IMPL decides
when its items enter the gate.

## 4. Traceability report

The report is a canonical JSON document written by the binary. It is a `type:TraceabilityReport` made of `type:CriterionCoverage` and `type:MethodMismatch`
values ([types.md](types.md)). It is machine-readable and is the source of the requirement coverage table of the generated
`requirements-index.md`. The report is written to the build output directory and is not committed.

## 5. Rules for owners

1. Every requirement an owner writes has at least one criterion; every criterion has at least one
   test in the owner's `tests.md`.
2. A test's `Verifies` lists every criterion and invariant it checks, and nothing else.
3. A test that exists only to check another test's mechanism (for example a helper) is not a test
   definition and has no id.
4. A criterion whose class is `subjective` is verified by a `human-visual` test entry and paired with an
   exact or approximate criterion under the same requirement (identifiers §4).
5. A generated test function (command-conformance.md §2, ui-mcp-tests.md §2) carries one id from its
   generator's id list, as §1 states for generated tests. Stage B reports the counts in the traceability
   report (AC-VER-022.7).

## 6. Requirements

### REQ-VER-022 — Every criterion and invariant is verified by a defined, compatible, present test

- **Statement:** Every criterion and invariant of the specification is verified by at least one test; every test is defined in the specification and present exactly once in code; the method of each test is compatible with each criterion it verifies; subjective criteria have a human-visual test.
- **Priority:** must

#### AC-VER-022.1 — Every criterion has a test

- **Criterion:** Stage B reports zero criteria of the owner areas that have no test entry, for the criteria of the stack tip, in 100 % of criteria.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, criterion, holds(array.len(ver.tests_verifying(C)) >= 1)).
evidence := static("the stage B traceability report of the stack tip").
```

#### AC-VER-022.2 — Every invariant has a test

- **Criterion:** Stage B reports zero invariants without a test entry, in 100 % of invariants of the stack tip.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(I, invariant, holds(array.len(ver.tests_verifying(I)) >= 1)).
evidence := static("the stage B traceability report of the stack tip").
```

#### AC-VER-022.3 — Methods are compatible

- **Criterion:** Stage B reports zero method mismatches under the table of §2, for every test and criterion pair of the stack tip.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(P, test_criterion_pair,
        holds(array.any(ver.test_methods(test(P)), ver.is_accepted_method(verification(criterion(P)))))).
evidence := static("the stage B traceability report under the table of section 2").
```

#### AC-VER-022.4 — Each test id occurs exactly once in code

- **Criterion:** For every test definition of the specification, the id occurs in the test sources exactly once, and the report lists zero missing and zero duplicate ids, in 100 % of ids.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, test_definition, holds(ver.code_occurrences(T) == 1)).
evidence := static("the test sources and the test definitions of the specification").
```

#### AC-VER-022.5 — No orphan tests

- **Criterion:** Stage B reports zero test doc comments whose id has no definition in the specification, in 100 % of test ids in the workspace.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(D, test_doc_comment, holds(array.len(ver.test_definitions_named(id(D))) >= 1)).
evidence := static("the test doc comments of the workspace").
```

#### AC-VER-022.7 — Generated functions carry exactly one listed id

- **Criterion:** Every generated test function of command-conformance and ui-mcp-tests carries exactly one id from its generator's `GeneratedCheckList`, and the traceability report records the function count of each id equal to the count of generated functions with that id, in 100 % of generated functions.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(G, generated_test_function,
        holds(array.len(ver.carried_listed_ids(G)) == 1))
    & all(I, check_list_id,
        holds(ver.report_function_count(I) == ver.generated_function_count(I))).
evidence := [static("the generated test functions of command-conformance and ui-mcp-tests"), static("the traceability report")].
```

#### AC-VER-022.6 — Subjective criteria have human-visual tests

- **Criterion:** For every criterion with class `subjective`, at least one test with method `human-visual` verifies it, and the same requirement has an exact or approximate criterion, in 100 % of subjective criteria.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, criterion,
        holds(class(C) == "subjective")
        => holds(array.len(ver.human_visual_tests_verifying(C)) >= 1
                 and array.len(ver.exact_or_approximate_criteria_of_requirement(requirement(C))) >= 1)).
evidence := static("the criteria of class subjective and the traceability report").
```

### REQ-VER-023 — The specification validator enforces the identifier, coverage and reference rules per area

- **Statement:** `tools/specval.py --check --area <CODE>` reports, with file and line, every identifier written inside a backtick-quoted fragment in an identifier position, every identifier defined in a file of another area or defined twice, every criterion or invariant of the area that no TEST names, every code in a command's or query's `Errors` field that resolves to no defined `err:` identifier, every defined `err:` code that no `Errors` field, acceptance criterion or test names, every violation of the seven steps of the work package and gate integrity check (TEST-IMPL-001), and every finding of the anti-tautology and harness rules of the formal criteria that the ratchet baseline does not hold (AC-VER-023.6); each rule has a negative fixture set, listed in [validator-fixtures.md](validator-fixtures.md), that the validator must reject.
- **Priority:** must

#### AC-VER-023.1 — Backtick-quoted identifier fragments are rejected

- **Criterion:** The validator reports an error at the line of each identifier position of an owner document that is written as a backtick-quoted fragment (a backtick inside an identifier token, or an identifier with a missing or empty segment such as `AC-ASE-` or `cmd:`). On the negative fixture set, which holds one seeded fragment for each identifier form of identifiers.md §2 in each of the two positions (heading and field value), the validator reports the seeded line in 100 % of the fixtures; on the committed tree it reports zero such errors.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, specval_fixture,
        holds(rule(F) == "AC-VER-023.1")
        => holds(array.all(expected_lines(F), L => ver.validator_error_at(directory(F), L))))
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.1")) == 0).
evidence := [exhaustive, static("the validator on the committed tree")].
```

#### AC-VER-023.2 — Area-scoped checks report definitions of other areas

- **Criterion:** `tools/specval.py --check --area X` reports an error, naming both files, for every identifier that is defined in a file of an area other than X, and for every heading that defines an identifier already defined elsewhere in the same area; a negative fixture in which two areas define the type name `Pattern` makes the area-scoped check of each of the two areas fail, in 100 % of the fixtures; the committed tree reports zero such errors in a whole-spec run.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(X, area, all(D, identifier_definition,
        holds(ver.is_defined_in_other_area(D, X) or ver.duplicates_heading_in_area(D, X))
        => holds(array.len(ver.reported_files(X, D)) == 2)))
    & holds(ver.check_exit_status("ART", "pattern-two-areas") \== 0 and ver.check_exit_status("ASE", "pattern-two-areas") \== 0)
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.2")) == 0).
evidence := [static("the area-scoped checks of the validator"), concrete, static("the whole-spec run of the validator on the committed tree")].
```

#### AC-VER-023.3 — Every criterion and invariant of an area is named by a TEST

- **Criterion:** For each area, the area-scoped check reports each `AC-<AREA>-<NNN>.<n>` and `INV-<AREA>-<NNN>` heading that no `TEST-*` `Verifies` field names, with its file and line; on the negative fixture set (one criterion and one invariant with no TEST, in each of 10 areas) every seeded criterion and invariant is reported in 100 % of the fixtures; on the committed tree the report lists zero unnamed criteria and invariants.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, criterion_or_invariant_heading,
        holds(array.len(ver.tests_verifying(C)) == 0)
        => holds(ver.area_check_report_of(C) == Some(ver.heading_position(C))))
    & all(F, seeded_unnamed_heading,
        holds(ver.area_check_report_of(F) == Some(ver.heading_position(F))))
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.3")) == 0).
evidence := [static("the area-scoped check of each area"), exhaustive, static("the committed tree")].
```

#### AC-VER-023.4 — Errors fields resolve to defined codes and no defined code is orphaned

- **Criterion:** Per ruling R12.1 (error catalogues carry no required `Returned-by` column), the check is one-directional in two parts. First, it reports each code named in the `Errors` field of a command or query that resolves to no defined `err:` identifier, with the file and line of the `Errors` field. Second, it reports each defined `err:` code that no `Errors` field, acceptance criterion or test names, with the file and line of its definition. The negative fixture set holds one seeded dangling code for each of 10 commands and one seeded orphaned code for each of 10 catalogues; every seeded defect is reported in 100 % of the fixtures, and on the committed tree the report lists zero dangling and zero orphaned codes.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, errors_field_code,
        holds(array.len(ver.err_definitions(code(E))) == 0)
        => holds(ver.check_report_of(E) == Some(ver.errors_field_position(E))))
    & all(D, defined_err_code,
        holds(array.len(ver.err_mentions(D)) == 0)
        => holds(ver.check_report_of(D) == Some(ver.definition_position(D))))
    & all(F, seeded_dangling_code,
        holds(ver.check_report_of(F) == Some(ver.errors_field_position(F))))
    & all(F, seeded_orphaned_code,
        holds(ver.check_report_of(F) == Some(ver.definition_position(F))))
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.4")) == 0).
evidence := [static("the validator over the specification"), static("the validator over the specification"), exhaustive, exhaustive, static("the committed tree")].
```

#### AC-VER-023.5 — The seven steps of the plan integrity check run in the validator

- **Criterion:** `python tools/specval.py --check` applies the seven steps of the Method of TEST-IMPL-001 (implementation/plan-integrity.md), each step reporting one class of violation: step 1, a requirement owned by no work package or by two, or a `Requirements` field naming an identifier outside the requirement set; step 2, a `TEST-` identifier in a Completion gate with no `### TEST-` heading; step 3, a verifying test missing from the Completion gate of the package that owns its requirement; step 4, a package in no gate row or in two; step 5, a dependency in a later gate row; step 6, a dependency cycle; step 7, a count of `dependency-graph.md` section 5 that differs from the fields. Each violation is an error with the file and line of the offending field. The eight fixtures of validator-fixtures.md section 6 (one seeded violation each: two for step 1, one for each of the steps 2 to 7) are each reported at their seeded line in 100 % of the fixtures, and the committed tree reports zero violations.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, specval_fixture,
        holds(rule(F) == "AC-VER-023.5")
        => holds(array.all(expected_lines(F), L => ver.validator_error_at(directory(F), L))))
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.5")) == 0).
evidence := [exhaustive, static("the validator on the committed tree")].
```

#### AC-VER-023.6 — The anti-tautology and harness rules of the formal criteria

- **Criterion:** `python tools/specval.py --check` applies the rules of `tools/criterion_rules.py` (design
  `docs/design/criterion-harness.md` sections 3.2, 4.4 and 6; ADR-1645) to every `formal` block and every `fixture.*`
  definition. A criterion is reported, at its heading line, when it names a generator or a case type, uses an undefined
  vocabulary name or applies an undefined name to a fixture (`criterion.harness-name`); runs a command and names a guard
  of that command's decision table (`criterion.guard-in-claim`); compares with no concrete value (`criterion.no-anchor`,
  unless its evidence is only `static`); applies a table directly and observes the composite or the effects
  (`criterion.table-path-observation`); quantifies with fixtures of one literal size (`criterion.fixed-fixture-size`); or
  names pressure, tilt, velocity or the eraser end while its strokes are unchanged mouse gestures
  (`criterion.input-narrower-than-text`). A definition is reported, at its line, when it is outside the vocabulary and takes a
  `fixture_sprite` (`criterion.subject-takes-fixture`), or when it is a `fixture.*` that calls a non-public definition
  (`fixture.internal-call`), returns something other than a state or takes an `app_state` (`fixture.not-a-state`), or has
  no `FIX-` record (`fixture.no-record`). On the committed tree a finding is an error unless the ratchet baseline
  `tools/criterion-rules-baseline.tsv` holds it, and a baseline line that no finding matches is an error, so the baseline
  only shrinks. The twelve fixtures of validator-fixtures.md section 7, one per kind of finding, are each reported at their
  seeded line in 100 % of the fixtures, and the committed tree reports zero errors of this rule.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, specval_fixture,
        holds(rule(F) == "AC-VER-023.6")
        => holds(array.all(expected_lines(F), L => ver.validator_error_at(directory(F), L))))
    & holds(array.len(ver.validator_errors("spec", "AC-VER-023.6")) == 0).
evidence := [exhaustive, static("the validator on the committed tree")].
```

## 7. Invariants

INV-VER-005 (every criterion has a test) is defined in [invariants.md](invariants.md).

## 8. Error behaviour

Stage B never modifies a file. A report with any item is a failed gate, and the failure names the
item, the test or criterion id, and the file and line of the definition.

## 9. Edge cases

- A criterion verified by a test in another area's test binary counts; the test id, not the binary, is the link.
- A test that verifies a criterion of a withdrawn requirement is an orphan of the withdrawn id and fails
  Stage A, because a withdrawn identifier keeps only its heading (identifiers.md, introduction).
- A test id re-used after its test is deleted is forbidden (identifiers: identifiers are never reused).

## 10. Platform considerations

Stage A runs on Windows and Linux with Python. Stage B is a Rust binary and runs on every platform
that builds the workspace; the gate runs it on the Linux runner.

## 11. Security considerations

Stage B reads source files and writes a report. It performs no network access and does not execute
test code.

## 12. Interaction behaviour

Not applicable.

## 13. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-026` (catalogue structure), `TEST-VER-034` to
`TEST-VER-036` (Stage B checks), `TEST-VER-069` (validator rules of REQ-VER-023).

## 14. Limits

- One test id per definition; ids are never reused.
- Doc comment token: the test id must be the first token of the doc comment of the test function.
