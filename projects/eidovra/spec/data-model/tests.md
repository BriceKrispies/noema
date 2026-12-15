# Tests: DATA verification requirements

Owner: DATA. Verification strategy and tooling are owned by VER (`verification/`); this file names the DATA tests
that must exist, what each verifies, and how. Numbering convention: `TEST-DATA-NNN` verifies the acceptance criteria
of `REQ-DATA-NNN`, except `TEST-DATA-035`, which verifies the limits of `limits.md` (INV-DATA-005, 019, 031).

Every test runs in the `eidovra-data` or `eidovra-base` crate test suite unless the Method says otherwise. Under ADR-0015
the crates are emitted from Noema definitions, so a test checks the emitted Rust against the acceptance criterion and,
where the Method says so, against Noema's reference machine (agreement evidence). Purity, totality and the absence of
hidden state are guaranteed by Noema's kernel and audit for the core; no test here re-proves them. Generated inputs use
the seeded generators of the test fixtures crate with the seed recorded in the test output, so every failure is
reproducible from its seed (contracts §12).

### TEST-DATA-001 — Id layout

- **Verifies:** AC-DATA-001.1, AC-DATA-001.2, AC-DATA-001.3, AC-DATA-001.4, AC-DATA-001.5, AC-DATA-001.6, AC-DATA-001.7, INV-DATA-001, INV-DATA-027, INV-DATA-028 (built-in exemption)
- **Method:** Property tests over generated replicas, counters and derivation keys. AC-DATA-001.4 is a property test: 1,000,000 uniform random 16-byte patterns plus 1,000,000 boundary patterns (bit 127 flipped; replica field `0`, `1`, `REPLICA_MAX`, `REPLICA_MAX + 1`), classified against the rule in the AC. AC-DATA-001.5 enumerates the fourteen built-in counters and the rejected neighbours (counters 0 and 15, every other `T`). AC-DATA-001.6 checks the evaluation instance id: construction, decoder acceptance for `Id<GeneratorInstance>` only, `Id::derived` over the root, and the INV-DATA-001 error for a document holding it. AC-DATA-001.7 generates documents with the native generators and the evaluation instance and checks that `validate.document` and `validate.project` report no INV-DATA-027 or INV-DATA-028 issue for them.

### TEST-DATA-002 — Text form

- **Verifies:** AC-DATA-002.1, AC-DATA-002.2, INV-DATA-003
- **Method:** Round-trip property over every prefix of the table; mutation test on 10,000 strings.

### TEST-DATA-003 — Derived id determinism and sensitivity

- **Verifies:** AC-DATA-003.1, AC-DATA-003.2, AC-DATA-003.3, AC-DATA-003.4
- **Method:** Conformance vectors: 10,000 stored (kind, key, id) triples run on each target platform in CI. The vectors are generated from identity.md §3.1 under ADR-0214 (BLAKE3 derive-key mode, context `eidovra.derived-id.v1`) and regenerated once, before any project is written. Sensitivity test changes one field of 100,000 random keys, including the root variant.

### TEST-DATA-004 — Authored id uniqueness

- **Verifies:** AC-DATA-004.1, AC-DATA-004.2
- **Method:** Randomized interleavings over eight replicas; equality of `ContentHash` before and after a dry-run allocation.

### TEST-DATA-005 — Hashes and timestamps

- **Verifies:** AC-DATA-005.1, AC-DATA-005.2
- **Method:** BLAKE3 test-vector comparison for 20 inputs; boundary and random classification of `Timestamp::new`.

### TEST-DATA-006 — Prefix table

- **Verifies:** AC-DATA-006.1, AC-DATA-006.2, INV-DATA-002
- **Method:** Unit tests `prefix_table_is_unique` and `every_entity_has_prefix` over the table constant and the set of `IdKind` implementors.

### TEST-DATA-007 — ProjectState composition

- **Verifies:** AC-DATA-007.1, AC-DATA-007.2, INV-DATA-024
- **Method:** Property tests over generated states; reachability and locator comparison (`build_asset_locator` against the reachable asset set); field inventory of encoded objects. A state in which one asset or scene id is held by two documents makes `build_asset_locator` fail with `err:validate.duplicate_id` (`id` set to that id), and the locator is not served, in 100% of generated duplicates.

### TEST-DATA-008 — One document type for every kind

- **Verifies:** AC-DATA-008.1, AC-DATA-008.2
- **Method:** Property test over the 10 kinds with identical contents; round trip of generated mixed documents.

### TEST-DATA-009 — Render binding references

- **Verifies:** AC-DATA-009.1, INV-DATA-023
- **Method:** Property test with injected cross-document references and out-of-range frame ranges; zero false positives on valid bindings.

### TEST-DATA-010 — Names

- **Verifies:** AC-DATA-010.1, INV-DATA-006
- **Method:** Exhaustive classification of 100,000 generated strings against the grammar, including NFD forms and control characters.

### TEST-DATA-011 — Asset tree shape

- **Verifies:** AC-DATA-011.1, AC-DATA-011.2, INV-DATA-004
- **Method:** Random command sequences; after each step, `validate.asset` and a reachability recomputation are compared; creation defaults checked on 10,000 creations.

### TEST-DATA-012 — World transforms

- **Verifies:** AC-DATA-012.1, AC-DATA-012.2
- **Method:** Numerical comparison with a 4x4 f64 reference (tolerance 1e-12 relative); bitwise rerun comparison on native and wasm32.

### TEST-DATA-013 — Transform validation

- **Verifies:** AC-DATA-013.1, INV-DATA-008
- **Method:** Exhaustive classification of generated transforms including boundary scales and rotation lengths. For
  the `Affine` variant (ADR-0215): exhaustive classification of matrices with determinant at exactly `GEO_EPS_DET`, one
  ulp either side, and translation components at `MAX_TRANSLATION_M` and one ulp above.

### TEST-DATA-014 — Generator-owned nodes

- **Verifies:** AC-DATA-014.1, AC-DATA-014.2, INV-DATA-014
- **Method:** Property tests with derived ids absent from the stored tree; state-hash comparison after each rejection; stored-form check over generated sequences.

### TEST-DATA-015 — Closed component enum

- **Verifies:** AC-DATA-015.1, AC-DATA-015.2, INV-DATA-010, INV-DATA-011
- **Method:** Exhaustive `match` in the test crate (compile-time coverage); decode test with duplicated keys in the map encoding.

### TEST-DATA-016 — Owner validators

- **Verifies:** AC-DATA-016.1, AC-DATA-016.2, INV-DATA-012, INV-DATA-016
- **Method:** Integration test with owner validator spies; property test of the cross-component prerequisites over generated assets.

### TEST-DATA-017 — Provenance

- **Verifies:** AC-DATA-017.1, AC-DATA-017.2, AC-DATA-017.3, INV-DATA-007, INV-DATA-017
- **Method:** Property tests over generated nodes and over stored nodes with each provenance variant.

### TEST-DATA-018 — Semantic tags

- **Verifies:** AC-DATA-018.1, AC-DATA-018.2, INV-DATA-009, INV-DATA-018
- **Method:** Exhaustive grammar classification; property test for category placement on generated assets.

### TEST-DATA-019 — Extensions

- **Verifies:** AC-DATA-019.1, AC-DATA-019.2, AC-DATA-019.3, INV-DATA-020, INV-DATA-021
- **Method:** Round-trip of 10,000 random payloads of 0 to 1 MiB; exhaustive bound tests at 1,048,576 and 1,048,577 bytes; reserved-name property test.

### TEST-DATA-020 — Reference resolution

- **Verifies:** AC-DATA-020.1, AC-DATA-020.2, AC-DATA-020.3, INV-DATA-015, INV-DATA-033
- **Method:** Random command sequences with `validate.document` after each `Ok`; decode test with one replaced reference field; for AC-DATA-020.3, generated multi-document projects with cross-document placements, the stored `outgoing` sets compared with the derived sets of INV-DATA-033 (`validate.project`), and the deletion of the named document through PER's `cmd:document.delete` checked for `err:document.referenced` with the referrer list.

### TEST-DATA-021 — Deletion policies

- **Verifies:** AC-DATA-021.1
- **Method:** Property test over generated documents and one deletion each, checking the post-state against the policy table.

### TEST-DATA-022 — Duplication and import remap

- **Verifies:** AC-DATA-022.1, AC-DATA-022.2, AC-DATA-022.3
- **Method:** Property test over assets for leaked source ids; round-trip import of documents into an empty-overlap destination; import of an id whose counter is at or above the destination counter `k`, then `alloc_authored` for that replica (must return `c + 1`); import with counter `u64::MAX` (must return `err:validate.id_exhausted`).

### TEST-DATA-023 — Canonical encoding

- **Verifies:** AC-DATA-023.1, AC-DATA-023.2, AC-DATA-023.3, INV-DATA-026
- **Method:** Round-trip property test; fuzzing of canonical bytes with the mutation classes listed in the AC. Conformance vector set of fixed sample values (bytes and BLAKE3 digests) checked on every target platform.

### TEST-DATA-024 — JSON form

- **Verifies:** AC-DATA-024.1, AC-DATA-024.2
- **Method:** Round-trip property test to canonical bytes; fuzzing of JSON documents with the mutation classes of the AC.

### TEST-DATA-025 — Finite floats

- **Verifies:** AC-DATA-025.1, INV-DATA-025
- **Method:** Exhaustive over the listed bit-pattern classes plus 1,000,000 random patterns.

### TEST-DATA-026 — Schema gate

- **Verifies:** AC-DATA-026.1, AC-DATA-026.2
- **Method:** Property test over headers spanning majors and minors 0 to 3; writer-schema property over generated values.

### TEST-DATA-027 — Typed errors

- **Verifies:** AC-DATA-027.1, AC-DATA-027.2
- **Method:** Property test over 50,000 failing inputs for every command: code and detail-key agreement, and state-hash equality after `Err`.

### TEST-DATA-028 — Counter monotonicity and no reissue

- **Verifies:** AC-DATA-028.1, AC-DATA-028.2, INV-DATA-027
- **Method:** Random sequences of create, undo, redo and branch switch over 10,000 runs, checking counter monotonicity after each step.

### TEST-DATA-029 — Asset commands

- **Verifies:** AC-DATA-029.1, AC-DATA-029.2, AC-DATA-029.3, AC-DATA-029.4, AC-DATA-029.5, AC-DATA-029.6, AC-DATA-029.7, INV-DATA-024
- **Method:** Property tests over the five asset commands (create, delete, duplicate, rename, set_export_metadata) with generated documents, including R21 export-profile roots; duplicate determinism test; locator-consistency check after each step; for `set_export_metadata`, an identical payload is a no-op and an owner-invalid payload leaves the state unchanged.

### TEST-DATA-030 — Node commands

- **Verifies:** AC-DATA-030.1, AC-DATA-030.2, AC-DATA-030.3, AC-DATA-030.4, AC-DATA-030.5
- **Method:** Property tests over random trees with reparent, delete and set commands; reject-rule tests with injected colliders; transform fidelity round-trip.

### TEST-DATA-031 — Component commands

- **Verifies:** AC-DATA-031.1, AC-DATA-031.2, AC-DATA-031.3
- **Method:** Property tests over random payloads for add, set and remove; reference-removal tests with Skin and Skeleton.

### TEST-DATA-032 — Validation queries

- **Verifies:** AC-DATA-032.1, AC-DATA-032.2
- **Method:** Fault injection of six rule families into generated documents, checking the exact rule set in the report; byte-equal report comparison over repeated runs.

### TEST-DATA-033 — Read queries

- **Verifies:** AC-DATA-033.1, AC-DATA-033.2, AC-DATA-033.3
- **Method:** Canonical-bytes comparison of `qry:asset.get` with the stored asset; content-hash comparison before and after 10,000 random queries.

### TEST-DATA-034 — Command contract

- **Verifies:** AC-DATA-034.1, AC-DATA-034.2, AC-DATA-034.3, AC-DATA-034.4
- **Method:** Property tests over 100,000 random commands for atomicity and dry-run equivalence; `mcp-contract` test comparing the generated MCP, CLI and SDK surfaces to the `Surfaces` fields; instrumented node-visit counter on a 65,536-node asset (AC-DATA-034.4).

### TEST-DATA-035 — Limits

- **Verifies:** INV-DATA-005, INV-DATA-008, INV-DATA-019, INV-DATA-031
- **Method:** Unit tests at each boundary of `limits.md` §1 (one below, at, and one above the limit) for every row with a unit or exhaustive enforcement point, including `MIN_SCALE` 1e-8, `MAX_SCALE` 1e8, `MAX_TRANSLATION_M` 1e6 and the rotation tolerance 1e-12 (ADR-0213).

### TEST-DATA-036 — Export profile id disjointness

- **Verifies:** INV-DATA-013
- **Method:** Unit test: a project and a document that share one `Id<ExportProfile>` key are rejected by `validate.project` with rule INV-DATA-013; disjoint ids pass.

### TEST-DATA-037 — Document metadata order and kind

- **Verifies:** INV-DATA-022
- **Method:** Unit test over `created_at` equal to, one less than, and one more than `modified_at`; a `DocumentKind` value outside the <!--n:variants:DocumentKind-->10 variants is rejected at decode.

### TEST-DATA-038 — Replica validity

- **Verifies:** INV-DATA-028
- **Method:** Unit test over replica values `0`, `1`, `REPLICA_MAX` and `REPLICA_MAX + 1`. Replica `0` is accepted only inside a built-in id (AC-DATA-001.5, AC-DATA-001.6) and rejected as an `id_counters` key; `1` and `REPLICA_MAX` are accepted in both places; `REPLICA_MAX + 1` is rejected in both places.

### TEST-DATA-039 — Id uniqueness within a project

- **Verifies:** INV-DATA-029, AC-DATA-003.3
- **Method:** Property test: one `DerivationKey` derives a `Bone`, a `Collider` and a `Node` with three distinct ids; an injected duplicate authored id across two entity maps is reported by `validate.project` with INV-DATA-029. The rule set of `validate.project` is the one listed in operations.md §3 (`qry:validate.project`), and the test checks that the report contains no rule outside that list.

### TEST-DATA-040 — Generator mounts

- **Verifies:** INV-DATA-032
- **Method:** Property test over documents with mounts: a mount whose key is not an instance of the document, whose value is a generated or missing node, or whose instance is mounted in two assets is reported with INV-DATA-032; valid mounts pass.

### TEST-DATA-041 — Bake closure and traversal error classes

- **Verifies:** REQ-DATA-035, AC-DATA-035.1, AC-DATA-035.2
- **Method:** Property tests over generated subtrees (bake closure), and over node maps with an injected back edge or a shared child (`err:node.cycle` versus `err:node.multiple_parents`).

### TEST-DATA-042 — Open set is a subset of the projects

- **Verifies:** INV-DATA-030
- **Method:** Unit test over `AppState` values: an `open_projects` entry absent from `ProjectState::projects` is reported by the state check with rule INV-DATA-030; every entry present passes; a closed project that stays in `projects` passes.

### TEST-DATA-043 — Stored forms of Project and Document

- **Verifies:** ADR-0216 (serialization.md §4.1), REQ-DATA-023, AC-DATA-023.1
- **Method:** Conformance vectors: one `Document` value (with two assets, one of them carrying a `Skeleton`-free component set and the `Provenance` and `Semantic` components, and one sprite, and an `outgoing` set of two document ids in ascending order, encoded as the last field of the kind-3 body) and one `Project` value with its documents removed, each encoded as the kind-3 and kind-2 body with its header; the bytes and the BLAKE3 digests are compared on native x86-64, native aarch64 and wasm32. A `Project` body that contains a `documents` entry is refused by the decoder with `err:validate.decode_failed`. A project whose stored `outgoing` set of a document differs from the set derived by INV-DATA-033 (through the project's `AssetLocator`) is refused on open with `err:store.corrupt`; the decoder of the kind-3 body itself does not recompute `outgoing`, so a body with a non-canonical set is refused with `err:validate.non_canonical` (DEF-DATA-R7-120).

### TEST-DATA-044 — Id-normalised content hash

- **Verifies:** REQ-DATA-036, AC-DATA-036.1, AC-DATA-036.2, AC-DATA-036.3, AC-DATA-036.4
- **Method:** Property tests over generated command lists applied from two replicas (equal normalised hash, different `ContentHash`), over single-difference pairs (different hash) and over timestamp and counter changes (equal hash); conformance vectors of 20 fixed states with stored 32-byte hashes, run on native x86-64, native aarch64 and wasm32.

### TEST-DATA-045 — The user_authored annotation

- **Verifies:** REQ-DATA-037, AC-DATA-037.1, AC-DATA-037.2
- **Method:** Static analysis of the generated registry: the `user_authored` lists of all DATA types compared with the expected fields of AC-DATA-037.1 (the six annotated fields and the inherited fields typed by an annotated newtype, annotations.md §2); round-trip comparison of canonical bytes and JSON of 10,000 generated documents with and without the attribute.

### TEST-DATA-046 — Tagged fields

- **Verifies:** AC-DATA-038.1, AC-DATA-038.2, AC-DATA-038.3
- **Method:** Property tests over 10,000 generated records each: round trip and absent-when-empty, unknown-tag skip, and refusal of duplicate and descending tags with the named codes.
