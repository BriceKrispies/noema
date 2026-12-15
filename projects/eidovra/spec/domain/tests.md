# Tests: DOM verification requirements

Owner: DOM. Each `TEST-DOM-NNN` verifies the acceptance criteria of the requirement with the same number, except where
the Verifies field names other criteria. Tests run in the `eidovra-data` crate test suite, with the fixtures of DATA
(`data-model/tests.md`), unless the Method says otherwise.

### TEST-DOM-001 — Closed category classification

- **Verifies:** AC-DOM-001.1, AC-DOM-001.2, INV-DOM-001
- **Method:** Unit test over the eight `ContentCategory` variants (lifecycle.md §1.1; C5 has the variants `SimulationState` and `SimulationRecording`) and their `layer`, `identity_kind` and `invalidation` functions, compared row by row with the table of `lifecycle.md` §1 (eight rows, the two C5 rows included); property test over generated states for the layer rule.

### TEST-DOM-002 — Generated data is deterministic and never stored

- **Verifies:** AC-DOM-002.1, AC-DOM-002.2
- **Method:** Property test: two evaluations of 1,000 generator instances per run with equal inputs compared by content hash; state-machine test over generator changes, regenerations and overrides checking the stored form after each step.

### TEST-DOM-003 — Id stability under parameter change

- **Verifies:** AC-DOM-003.1
- **Method:** Property test over generator instances; the derived id set is compared before and after a parameter change that keeps the semantic keys.

### TEST-DOM-004 — Manual modifications survive regeneration

- **Verifies:** AC-DOM-004.1, INV-DOM-003
- **Method:** Property test over random sequences of overrides and regenerations, counting applied overrides and conflicts after each regeneration.

### TEST-DOM-005 — Simulation replay and time independence

- **Verifies:** AC-DOM-005.1, AC-DOM-005.2
- **Method:** Replay test: 1,000 recorded runs of 100 steps compared state by state; two wall-clock sources injected into the boundary must give equal recordings. AC-DOM-005.2 also runs live sandbox runs with random `Tick { now }` sequences against the same counts delivered as explicit step commands.

### TEST-DOM-006 — Export reproducibility

- **Verifies:** AC-DOM-006.1
- **Method:** Conformance test: 500 export requests compiled on native and wasm32 targets; output files compared byte for byte.

### TEST-DOM-007 — Queries never return stale derived data

- **Verifies:** AC-DOM-007.1
- **Method:** Property test: random input changes followed by queries; each returned derived value's recorded input hash compared to the current hash.

### TEST-DOM-008 — Exact invalidation propagation

- **Verifies:** AC-DOM-008.1, INV-DOM-002
- **Method:** Property test over random dependency graphs of up to 200 derived values; the invalidated set compared with the transitive dependent set.

### TEST-DOM-009 — Containment and reference scope

- **Verifies:** AC-DOM-009.1, AC-DOM-009.2
- **Method:** Property test over random project states, checking every reference field against its scope; injected cross-project placements must be refused.

### TEST-DOM-010 — Worked examples validate

- **Verifies:** AC-DOM-010.1, AC-DOM-010.2, AC-DOM-010.3
- **Method:** Integration fixture that decodes the documents `doc_CREATURES`, `doc_TREES` and `doc_FOREST` of `examples.md` §2.1, §3.1 and §4.2 from the JSON given there under `deny_unknown_fields`, supplies the library values named in `examples.md` §0.2 (`gen_…N`, `mat_…P`) from their owners' fixtures, and validates each project; kind-independence property test over the ten kinds; parameter-change id test on generated oak instances, recomputing each derived id with `Id::<Node>::derived`.

### TEST-DOM-011 — Scene resolution through the project index

- **Verifies:** AC-DOM-011.1, AC-DOM-011.2, AC-DOM-011.3
- **Method:** Property test: 10 documents and 1,000 assets per project, each placement's resolved document compared with ownership; a counting comparator measures the key comparisons of `locate` on a million-asset `AssetLocator` (at most 20); for AC-DOM-011.3, a project in which document F places an asset of document T is generated, a `cmd:document.delete` of T is issued, and the refusal with `err:document.referenced` and its referrer list `{F}` is checked.
