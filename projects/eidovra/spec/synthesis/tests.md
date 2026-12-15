# Eidos test plan

Owner: SYN. Defines the test corpora, the test that verifies each acceptance criterion and invariant, the golden tests of
every catalog operation, and the cross-platform conformance vectors. Tests run on the coordinator's stack (`verification/`); an
implementation agent runs only the cheap checks of its own change.

## 1. Strategy

1. Every acceptance criterion of `requirements-language.md` and `requirements-runtime.md` has at least one `TEST-SYN-NNN` whose
   `Verifies` field names it. Every invariant of `invariants.md` has at least one test.
2. Each catalog operation is tested alone (REQ-SYN-030): its golden inputs are given as literal graphs with one `let` for the
   operation under test, and its output is compared bit-exactly with the stored golden value.
3. Golden values are produced by the canonical evaluator from the specification's formulas and are never traced from external
   output (ADR-0014 applies in spirit: no external images are used).
4. Numeric comparisons are bit-exact (`f64::to_bits`) unless a criterion names a tolerance; no criterion in this specification
   names a tolerance for Eidos values, because Eidos is exact (contracts §10).
5. The core is authored as Noema definitions and emitted as Rust (ADR-0015). Noema's kernel checks the definitions, so a test of
   the core is an agreement test: the emitted Rust and Noema's reference machine return the same result for the same request
   (TEST-SYN-095), and the acceptance criteria of this specification hold for that result. Tests that exercise the emitted Rust
   directly are regression checks of the emitted code and of the trusted runtime, and they are coordinator checks (`verification/`).

## 2. Corpora

| ID | Content | Size | Produced by |
|---|---|---|---|
| C-LIT | Decimal tokens: random digit strings with exponents, including subnormal and boundary values | 10,000 tokens | generator script in `verification/` |
| C-GRAM | Valid sources from the grammar, and single-mutation invalid sources; includes sources with a `param` declared after a binding and with an empty-list argument `[]` | 5,000 valid, 20,000 invalid | grammar-directed generator |
| C-VALID | Sources violating exactly one of G1 to G10, at least 10 each | at least 100 | hand-written and mutated |
| C-MIG | Migration blocks satisfying and violating M1 to M4 | at least 40 | hand-written |
| C-GRAPH | Random valid graphs (at least 500) and hand-written graphs (at least 40); includes graphs with a `param` after a binding | 540 | generator plus hand-written |
| C-REQ | Random requests (graph, params, seed, art, limits, cache) | 10,000 | generator |
| C-CMD | Random command payloads for each command and query | 100 per command | generator |
| C-CONF | Conformance requests with expected output hashes stored as vectors | 10,000 | `verification/vectors/eidos/` |

## 3. Test definitions

### TEST-SYN-001 — Parse and print round trip over generated graphs

- **Verifies:** AC-SYN-001.1
- **Method:** round-trip over C-GRAPH: `parse(print(G)) == G` for every G.

### TEST-SYN-002 — Node keys equal binding names

- **Verifies:** AC-SYN-001.2
- **Method:** property over C-GRAPH: each node key equals its source identifier.

### TEST-SYN-003 — Literal values and unit magnitudes are exact

- **Verifies:** AC-SYN-002.1
- **Method:** exhaustive over C-LIT: parsed value equals the correctly rounded parse; unit `value` equals `magnitude * factor` in f64.

### TEST-SYN-004 — Comment and doc attachment

- **Verifies:** AC-SYN-002.2
- **Method:** unit over the comment corpus of C-GRAM.

### TEST-SYN-005 — Grammar accept and reject decisions

- **Verifies:** AC-SYN-003.1
- **Method:** exhaustive over C-GRAM; the decision and code of each source are compared with its expected entry.

### TEST-SYN-006 — Parser fuzzing without panic and within time

- **Verifies:** AC-SYN-003.2
- **Method:** fuzz with 10,000,000 mutations of sources up to 4096 bytes; each parse is timed against the 50 ms bound.

### TEST-SYN-007 — Each validity rule rejects its violations

- **Verifies:** AC-SYN-004.1
- **Method:** exhaustive over C-VALID: each source yields the code of its single violated rule.

### TEST-SYN-008 — First error is deterministic

- **Verifies:** AC-SYN-004.2
- **Method:** property over 1,000 multi-violation sources; the first error equals the first violation in the order G10, G1, G2, ..., G9, and repeated checks agree.

### TEST-SYN-009 — Dimension arithmetic is exact

- **Verifies:** AC-SYN-005.1
- **Method:** exhaustive over all operand exponent pairs in `-4..=4` for each rule of `language/types.md` §7, plus 100,000 random combinations.

### TEST-SYN-010 — Literal widening only where specified

- **Verifies:** AC-SYN-005.2
- **Method:** exhaustive over the widening corpus of C-GRAM.

### TEST-SYN-011 — Comment-only edits keep the semantic hash

- **Verifies:** AC-SYN-006.1
- **Method:** property over 10,000 random comment and whitespace edits of C-GRAPH.

### TEST-SYN-012 — Semantic edits change the semantic hash

- **Verifies:** AC-SYN-006.2
- **Method:** property over 10,000 random single semantic edits of C-GRAPH.

### TEST-SYN-013 — Printing is idempotent

- **Verifies:** AC-SYN-007.1
- **Method:** round-trip over C-GRAM valid sources.

### TEST-SYN-014 — Formatter query equals canonical print

- **Verifies:** AC-SYN-007.2
- **Method:** mcp-contract: `qry:generator.format` over C-GRAM, compared with `print(parse(S))`.

### TEST-SYN-015 — Migration rules

- **Verifies:** AC-SYN-008.1
- **Method:** exhaustive over C-MIG.

### TEST-SYN-016 — Operator sugar maps to named calls

- **Verifies:** AC-SYN-009.1
- **Method:** property over the operator table: 100 random operand pairs for each row.

### TEST-SYN-017 — Unreached nodes are not evaluated

- **Verifies:** AC-SYN-010.1
- **Method:** property over 1,000 graphs with unreached nodes, counting evaluations by an instrumented evaluator build.

### TEST-SYN-018 — Each demanded node is evaluated once

- **Verifies:** AC-SYN-010.2, INV-SYN-003
- **Method:** unit: instrumented counter per node over the C-REQ corpus.

### TEST-SYN-019 — Equal keys imply equal values

- **Verifies:** AC-SYN-011.1
- **Method:** property over 100,000 pairs of C-REQ runs.

### TEST-SYN-020 — Keys are cache-independent

- **Verifies:** AC-SYN-011.2
- **Method:** replay of C-REQ with an empty cache and with a full cache; the key sets are compared.

### TEST-SYN-021 — Results, fuel and errors are cache-independent; failed runs leave no entries

- **Verifies:** AC-SYN-012.1, AC-SYN-012.2, INV-SYN-004
- **Method:** replay: 10,000 requests with random partial caches compared with empty-cache runs (outputs, fuel, errors, the content of each new entry, and the new keys as the empty-run keys not in the cache); 1,000 failing runs checked for empty entries.

### TEST-SYN-022 — Recomputed set equals the downstream set

- **Verifies:** AC-SYN-013.1
- **Method:** replay over 10,000 single-parameter changes; the computed set (the keys of `cache_entries`) is compared with the keys of the demanded transitive dependents.

### TEST-SYN-023 — Unrelated parts are not recomputed

- **Verifies:** AC-SYN-013.2, AC-SYN-013.3
- **Method:** property for keys and derived ids, snapshot for values: a 20-part generator with one part changed; the other parts' keys, derived ids and values are compared.

### TEST-SYN-024 — MCP and CLI parity with the direct transition

- **Verifies:** AC-SYN-028.1
- **Method:** mcp-contract over C-CMD for every command and query of `commands.md`: the MCP tool result and the CLI result equal the direct result.

### TEST-SYN-025 — Fuel formulas for every class

- **Verifies:** AC-SYN-014.1
- **Method:** property: for each catalog operation, 1,000 random argument sizes; the charged fuel equals the class formula.

### TEST-SYN-026 — Fuel budget boundary

- **Verifies:** AC-SYN-014.2
- **Method:** unit: 1,000 runs with totals equal to `max_fuel` and `max_fuel + 1`.

### TEST-SYN-027 — Limit defaults and validation

- **Verifies:** AC-SYN-015.1
- **Method:** unit: field-by-field comparison with the table of `limits-and-fuel.md` §2; 10,000 random out-of-range values.

### TEST-SYN-028 — Output checks happen before allocation

- **Verifies:** AC-SYN-015.2, INV-SYN-005
- **Method:** unit: an allocation-counting allocator; 1,000 over-limit requests must not increase the count.

### TEST-SYN-029 — Error spans and graph paths

- **Verifies:** AC-SYN-016.1
- **Method:** unit over the validity corpus: the span covers the offending text and the path names the failing node.

### TEST-SYN-030 — No panic on random inputs

- **Verifies:** AC-SYN-016.2
- **Method:** fuzz with 1,000,000 random graphs and request inputs.

### TEST-SYN-031 — Failed commands are atomic

- **Verifies:** AC-SYN-016.3
- **Method:** replay of 1,000 commands failing after partial preparation; the state equals the prior state.

### TEST-SYN-032 — Part identity and derived id are invariant under parameter and seed changes

- **Verifies:** AC-SYN-017.1
- **Method:** property over 10,000 random parameter and seed changes that keep part keys.

### TEST-SYN-033 — Ordinal normalization gives unique, idempotent identities

- **Verifies:** AC-SYN-017.2
- **Method:** property over 10,000 random part collections.

### TEST-SYN-034 — Random draws are reproduced from their inputs

- **Verifies:** AC-SYN-018.1, INV-SYN-006
- **Method:** property over 100,000 random (seed, stream, index) triples against the formulas of contracts §12.

### TEST-SYN-035 — Stream isolation

- **Verifies:** AC-SYN-018.2
- **Method:** property over 10,000 trials that change one stream key.

### TEST-SYN-036 — Noise reference vectors

- **Verifies:** AC-SYN-019.1
- **Method:** conformance: 10,000 stored (point, scale, octaves, seed) vectors with their f64 bit patterns; run on all three targets.

### TEST-SYN-037 — Noise range

- **Verifies:** AC-SYN-019.2
- **Method:** property over 1,000,000 random inputs.

### TEST-SYN-038 — Version numbering

- **Verifies:** AC-SYN-020.1
- **Method:** property over 1,000 random sequences of source replacements.

### TEST-SYN-039 — Override validation table

- **Verifies:** AC-SYN-020.2
- **Method:** unit: one invalid and one valid override for each row of `instances-and-versioning.md` §3.2.

### TEST-SYN-040 — Migration preserves behaviour for new parameters

- **Verifies:** AC-SYN-021.1
- **Method:** property over 1,000 random instances with `default` migrations.

### TEST-SYN-041 — Downgrade refusal

- **Verifies:** AC-SYN-021.2
- **Method:** unit over 1,000 random downgrade targets, and over 1,000 targets equal to the pinned version (no state change, no undo step, no job).

### TEST-SYN-042 — Derived id of a generated part

- **Verifies:** AC-SYN-022.1
- **Method:** unit over 100,000 random derivation keys.

### TEST-SYN-043 — Step equivalence of jobs

- **Verifies:** AC-SYN-023.1, AC-SYN-023.6
- **Method:** replay of 1,000 corpus requests with `step_units` of 1, 4,096 and 1,048,576 and one step. Also replay of the corpus and of `displace` at 1,048,576 vertices and 8 octaves with `step_units` = 1,048,576, recording the units of every step and of every chunk, and a script over the class table for the own fuel of each class at its limit maximum.

### TEST-SYN-044 — Cancellation

- **Verifies:** AC-SYN-023.2
- **Method:** unit: 1,000 cancellations at random step boundaries; each status is compared with the status computed without the cancelled run.

### TEST-SYN-045 — Undo restores prior state

- **Verifies:** AC-SYN-024.1
- **Method:** replay of 1,000 random command sequences followed by undo of each.

### TEST-SYN-046 — Variation rule corpus

- **Verifies:** AC-SYN-025.1
- **Method:** exhaustive over at least 10 violating definitions for each rule V1 to V7.

### TEST-SYN-047 — Member configurations are independent of count

- **Verifies:** AC-SYN-026.1
- **Method:** property over 10,000 random sets and indices, comparing `count = k + 1` with larger counts.

### TEST-SYN-048 — Sampled values lie within distribution bounds

- **Verifies:** AC-SYN-026.2
- **Method:** property over 100,000 random members of uniform distributions.

### TEST-SYN-049 — Members use the document art direction

- **Verifies:** AC-SYN-027.1
- **Method:** unit over 1,000 generated families: run keys contain the art hash.

### TEST-SYN-050 — Materialized instances equal computed configurations

- **Verifies:** AC-SYN-027.2
- **Method:** unit over 1,000 random materializations.

### TEST-SYN-051 — Family coverage of the catalog

- **Verifies:** AC-SYN-029.1
- **Method:** static-analysis: a script reads the catalog tables and checks the 21 families.

### TEST-SYN-052 — Golden coverage of every operation

- **Verifies:** AC-SYN-030.1, AC-SYN-030.10
- **Method:** snapshot: TEST-SYN-060 to TEST-SYN-073 together cover every catalog operation (checked by a script). Also one corpus case per code of `semantics/errors.md` §3, with its details keys, including `err:generator.syntax`, `err:generator.unsupported_language_version`, `err:generator.duplicate_name`, `err:generator.forward_reference`, `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.duplicate_argument`, `err:generator.unit_mismatch`, `err:generator.invalid_literal`, `err:generator.no_output`, `err:generator.index_out_of_range`, `err:generator.degenerate_geometry`, `err:generator.constraint_violated`, `err:generator.part_not_found`, `err:generator.ambiguous_part`, `err:generator.scatter_exhausted`, `err:generator.cancelled` and `err:generator.internal` (the last by an injected evaluator fault in a test build).

### TEST-SYN-053 — Termination by construction

- **Verifies:** AC-SYN-031.1
- **Method:** static-analysis of the grammar and of the catalog argument kinds.

### TEST-SYN-054 — Cross-platform bit identity

- **Verifies:** AC-SYN-032.1
- **Method:** conformance: the 10,000 requests of C-CONF on native x86-64, native aarch64 and wasm32, with the output hashes compared.
  The vectors are the same ones that TEST-SYN-095 checks against the reference machine.

### TEST-SYN-055 — Inspection completeness

- **Verifies:** AC-SYN-033.1
- **Method:** mcp-contract: `qry:generator.inspect` over 1,000 corpus graphs.

### TEST-SYN-056 — Stored text reproduces the graph

- **Verifies:** AC-SYN-034.1
- **Method:** round-trip over every stored version of the corpus.

### TEST-SYN-057 — No ambient authority in the synthesis crate

- **Verifies:** AC-SYN-035.1
- **Method:** static-analysis of the emitted `eidovra-synth` source against the lint configuration of ARCH, as a regression check, and inspection of Noema's capability record for the definitions (the kernel rejects any definition that reads ambient state).

### TEST-SYN-058 — Invariants of the type system and the evaluator

- **Verifies:** INV-SYN-001, INV-SYN-002, INV-SYN-007
- **Method:** property over C-GRAPH (types), unit (checking), property over stored versions (derived facts).

## 4. Golden tests of the catalog

Each golden test is a literal graph with one operation under test, the golden inputs, the stored bit-exact output, and the fuel.
The operations listed are exactly those of the catalog file named in the test.

### TEST-SYN-060 — Core family golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over every operation of `nodes/catalog-core.md` §2 to §7, including error cases for each error code in its table, `div` of `Int` by `Int` (truncation toward zero, zero divisor), `vec2` and `vec3` with `Int` components and with mixed components, and `concat` of unsorted `Parts`.

### TEST-SYN-061 — Shape construction golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `ellipsoid`, `sphere`, `capsule`, `box`, `frustum`, `lathe`, `tube` (flat and none caps), `polygon_regular`, `polygon`, `polyline`, `polyline3`, `tube_samples` and `extrude` from `nodes/shape-and-topology.md` §2, with the boundary values of `radius` and `sides` of `polygon_regular`. Primitive meshes are compared with GEO's tessellation of the same shape (TEST-SYN-092), so the snapshot checks only the argument mapping and the polygon and polyline rules.

### TEST-SYN-062 — Tapering, segmentation and subdivision golden tests

- **Verifies:** AC-SYN-030.1, AC-SYN-030.9
- **Method:** snapshot over `taper`, `segment` and `subdivide` (both modes, levels 0 to 4) from `nodes/shape-and-topology.md` §3. Also property over 10,000 random meshes, axes and cut lists for `segment`: area sum, exact cut coordinates, slab containment, flat-triangle placement, part ids, winding and bit-identical repetition.

### TEST-SYN-063 — Branch golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `branch` with three streams and the boundary values of `at`, `angle` and `length`.

### TEST-SYN-064 — Control golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `map`, `repeat`, `select` and `choose` from `nodes/surface-and-composition.md` §1, including the laziness check that an unselected branch is not evaluated.

### TEST-SYN-065 — Parts and composition golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `part`, `part_empty`, `parts_of`, `compose`, `group` and `select_part` from `nodes/surface-and-composition.md` §2, including a bad key, a bad tag and a bad material name (reasons `bad_stream_key` and `bad_material_name`).

### TEST-SYN-066 — Mirroring and symmetry golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `mirror`, `radial` and `array` from `nodes/surface-and-composition.md` §3, with winding checks for mirrored meshes and the quaternion of a mirrored rotation.

### TEST-SYN-067 — Scatter golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `scatter_dart` for three streams, one exhausted case and one accepted boundary spacing, and the grid-versus-brute-force check of AC-SYN-030.4 (TEST-SYN-086).

### TEST-SYN-068 — Noise and displacement golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `noise_gradient` and `displace` from `nodes/noise-pattern-material.md` §1 and §2.

### TEST-SYN-069 — Pattern and material golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over the five `pattern_*` operations and `material` from `nodes/noise-pattern-material.md` §3 and §4.

### TEST-SYN-070 — Rasterization golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** golden-image over `rasterize` with the default projection, one alternative projection and one art direction, with bit-exact pixel comparison, using the camera of `nodes/noise-pattern-material.md` §5.1.

### TEST-SYN-071 — Constraint and attachment golden tests

- **Verifies:** AC-SYN-030.1, AC-SYN-030.8
- **Method:** snapshot over `constrain` (both modes, and an `Empty` body) and `attach` from `nodes/constraint-attach-deform.md` §1 and §2, including `attach` of a rotated child to a parent with scale `(2, 1, 1)`, which must fail with `non_trs`. Also property over 10,000 random parts and boxes: `constrain` in `"clamp"` mode, then in `"reject"` mode with the same box, and the identity transform of the clamped result.

### TEST-SYN-072 — Deformation and articulation golden tests

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `twist`, `bend`, `hinge` and `joint_chain` from `nodes/constraint-attach-deform.md` §3 and §4, with the bend arc checked at the centreline and at the extension beyond `length`.

### TEST-SYN-073 — Key generation and stream helpers

- **Verifies:** AC-SYN-030.1
- **Method:** snapshot over `key_of`, `key_of_index` and `range` and their error cases.

### TEST-SYN-074 — New part keys are unchanged by an added part

- **Verifies:** AC-SYN-013.4
- **Method:** replay over 1,000 generators, each compared with its version plus one unrelated `part` call.

### TEST-SYN-075 — Named insertion keeps other identities

- **Verifies:** AC-SYN-017.3
- **Method:** unit over 10,000 named loops: insert a name at the front and compare identities and derived ids of the others.

### TEST-SYN-076 — Positional keys renumber later elements

- **Verifies:** AC-SYN-017.4
- **Method:** unit over 10,000 `key_of_index` loops with one insertion at a random position p (the front being p = 0): the keys of the elements at index p or above are their previous index plus one, the keys of the elements below p are unchanged.

### TEST-SYN-077 — Fingerprints detect a different element

- **Verifies:** AC-SYN-017.5
- **Method:** property over 10,000 insertions before an overridden element, under both `key_of_index` and `key_of`.

### TEST-SYN-078 — Lacunarity and gain bounds

- **Verifies:** AC-SYN-019.3
- **Method:** unit: boundary values 1, 4, 4.000001, 0.5, 1e200, NaN for `lacunarity`; 0, 1, 1.5 for `gain`; 1,000 random points at `lacunarity = 4`, 8 octaves.

### TEST-SYN-079 — Noise coordinate range

- **Verifies:** AC-SYN-019.4
- **Method:** unit: `q * f` components of 2^53 + 2 and a non-finite `q`.

### TEST-SYN-080 — Failed status is visible

- **Verifies:** AC-SYN-023.3
- **Method:** unit over 1,000 failing runs and a later success for the same run key.

### TEST-SYN-081 — Cancellation latency

- **Verifies:** AC-SYN-023.4
- **Method:** perf-regression: 20 timed cancellations of the most expensive node at default limits on the reference machine.

### TEST-SYN-082 — Step budget bounds

- **Verifies:** AC-SYN-023.5
- **Method:** unit: `step_units` values 0, 1, 4,096, 1,048,576, 1,048,577. The chunk bound of AC-SYN-023.6 is checked in TEST-SYN-043.

### TEST-SYN-083 — Dependency graph is acyclic

- **Verifies:** AC-SYN-035.2
- **Method:** static-analysis of `architecture/crate-graph.md` with `eidovra-synth-render`.

### TEST-SYN-084 — Transform composition rule

- **Verifies:** AC-SYN-030.2
- **Method:** property over 100,000 random transform pairs, with goldens for a non-uniform outer scale and a rotated inner transform (`non_trs`).

### TEST-SYN-085 — Mirror quaternion and body reflection

- **Verifies:** AC-SYN-030.3
- **Method:** property over 100,000 random transforms and reflections on each axis.

### TEST-SYN-086 — scatter_dart grid equals brute force

- **Verifies:** AC-SYN-030.4
- **Method:** property over 10,000 random requests, comparing grid and brute-force acceptance.

### TEST-SYN-087 — Polygon predicate

- **Verifies:** AC-SYN-030.5
- **Method:** property over 100,000 ring pairs including collinear and touching cases, against the exact `orient2d` sign.

### TEST-SYN-088 — Rasterize camera

- **Verifies:** AC-SYN-030.6
- **Method:** unit over 1,000 random parts and art directions: camera positions against REN's positions.

### TEST-SYN-089 — Charges before work

- **Verifies:** AC-SYN-014.3
- **Method:** unit: `scatter_dart` for count 1 to 4096 and `polygon` for 3 to 4096 points, with one-unit-short budgets.

### TEST-SYN-090 — Full-range integer distribution

- **Verifies:** AC-SYN-026.3
- **Method:** unit: `UniformInt` over `i64::MIN..=i64::MAX` for 100,000 values of `u`.

### TEST-SYN-091 — Rename

- **Verifies:** AC-SYN-028.2
- **Method:** unit over 1,000 trials: taken names, malformed names, undo.

## 5. Conformance

The conformance vectors of C-CONF are stored with their expected output hashes. Each vector is run on native x86-64, native aarch64 and
wasm32. A mismatch in any target fails the stack gate. The vectors are regenerated only by a change that is recorded as an ADR,
because a changed vector means a changed meaning (`semantics/evaluation.md` §4.4).

### TEST-SYN-092 — Primitives equal their GEO shapes

- **Verifies:** AC-SYN-030.7
- **Method:** exhaustive over the primitive operations of `nodes/shape-and-topology.md` §2 with 1,000 random argument sets each, comparing with GEO's tessellation of the same `Shape` and `Tessellation`.

### TEST-SYN-093 — Graph edit keys and layout are deterministic

- **Verifies:** AC-SYN-020.3, AC-SYN-020.4
- **Method:** property over 10,000 random `GraphEdit` lists on random valid graphs, run twice from the same generator record. Also `Connect` from a `param`, a `let` constant and a `let` call node (accepted) and from an `output` and a `map` scope node (refused with `err:generator.invalid_argument`, reason `bad_source`), and from an unknown key (`err:generator.unknown_name`).

### TEST-SYN-094 — No duplicate materialization

- **Verifies:** AC-SYN-027.3
- **Method:** unit over 1,000 materialization lists, one of which names a member already held by an instance.

### TEST-SYN-095 — Emitted code agrees with the reference machine

- **Verifies:** AC-SYN-032.2
- **Method:** conformance: the 10,000 requests of C-CONF run through the Rust emitted from the Eidos definitions and through Noema's reference machine, with the output hashes compared bit for bit.

### TEST-SYN-096 — Library budgets: refusal of raised values and invariance of output

- **Verifies:** AC-SYN-036.1, AC-SYN-036.2
- **Method:** property over the declared budgets of each native library, 1,000 requests per budget (raised, equal and lowered values, including 0, and an undeclared name), then property over 10,000 generated inputs with pairs of admissible budget vectors, comparing output hashes and run keys.

### TEST-SYN-097 — Instance mounts: validity, refusal order and undo

- **Verifies:** AC-SYN-037.1, AC-SYN-037.2
- **Method:** property over 10,000 random documents and mount requests: every request is classified by the first failing check of `libraries-and-mounts.md` §5, the state after each refusal equals the state before it, `validate.document` runs after every step, and undo of each accepted mount is compared with the state before it by canonical encoding.

### TEST-SYN-098 — Native libraries: fixed ids, read-only and version 1

- **Verifies:** AC-SYN-038.1, AC-SYN-038.2, AC-SYN-038.3
- **Method:** exhaustive over the fourteen native ids of `libraries-and-mounts.md` §2, each command of §3 rule N4, and versions `None`, `1` and `2`, with the ids of the listing compared with the table of §2.

### TEST-SYN-099 — Artifact query: record and statuses

- **Verifies:** AC-SYN-039.1
- **Method:** integration: for each native library, an instance is driven through the statuses `NotRun`, `Pending` (with and without an earlier output), `Current` and `Failed`, and `qry:generator.artifacts` is compared with the record of the run's `GenerationOutput`; an Eidos instance is queried once.

### TEST-SYN-100 — Generated parts: node ids and PartId values

- **Verifies:** AC-SYN-040.1, AC-SYN-040.2, AC-SYN-040.3
- **Method:** mcp-contract over 1,000 corpus instances, comparing every row of `qry:generator.parts` (including `raw`) with the rule of `generated-parts.md` section 1 computed independently from the part bodies; then property over 10,000 random parameter and seed changes that keep a part key, comparing the node id and the `PartId` values before and after, and for `Mesh` bodies comparing the `raw` sequences as AC-SYN-040.3 states (the guarantee of one direction; the converse is recorded, not asserted); the query is also called in the status `Pending` with and without an earlier output.

### TEST-SYN-101 — Equal run keys give equal Skeleton values

- **Verifies:** AC-SYN-041.1
- **Method:** property over 1,000 pairs of instances with equal run keys and a `joint_chain` output: the stored outputs are byte-compared, the bone ids are compared with the evaluation-id rule, and `bind_skeleton` is compared with `semantics/seeds-and-keys.md` section 5.2.

### TEST-SYN-102 — Unrelated part addition recomputes only the added nodes

- **Verifies:** AC-SYN-041.2
- **Method:** property over 1,000 generators: evaluate a version, add an unrelated part, evaluate the new version against the cache of the first run, and compare the computed key set with the nodes of the added part and the nodes that name them.

### TEST-SYN-103 — Check query order and the pending, same-version and name cases

- **Verifies:** AC-SYN-042.1, AC-SYN-042.2, AC-SYN-042.3, AC-SYN-042.4
- **Method:** property and mcp-contract: sources with a G2 violation before a G1 violation in declaration order; instances in status `Pending` with and without an earlier output for the three queries; malformed create names; upgrades whose migrated overrides fail validation.

### TEST-SYN-104 — Catalog typing and bounds closure

- **Verifies:** AC-SYN-043.1, AC-SYN-043.2, AC-SYN-043.3, AC-SYN-043.4
- **Method:** property, unit and snapshot: AC-SYN-043.1 runs through the TEST-SYN-061 goldens and is compared bit-exactly, AC-SYN-043.2 and AC-SYN-043.3 are properties over generated values, AC-SYN-043.4 is a unit test.
