# EDIT testing requirements

Owner: EDIT. Every test is an identifier `TEST-EDIT-NNN` with `Verifies` (the acceptance criteria and invariants it checks) and
`Method` (a verification method of `traceability/identifiers.md` §5). A test's `Method` equals the method of every criterion it
verifies (DEF-EDIT-R1-027). Tests run on the stack, not per change (coordinator checks; `_interfaces.md` Consumes VER-1). The
reference scenario of `worked-example.md` is the integration test set TEST-EDIT-042 to TEST-EDIT-046.

Under ADR-0015 the core is authored as Noema definitions and emitted as Rust. The tests of the core are therefore agreement
tests: the emitted Rust must agree with Noema's reference machine on every case below, and the criteria state the expected values.
Purity, totality and the absence of hidden state are kernel properties of Noema; the static-analysis tests here check the
definitions, and the Rust-level lints apply to the trusted runtime and to the emitted code as a regression check only.

## Model and identity

### TEST-EDIT-001 — Layer creation per host kind

- **Verifies:** AC-EDIT-001.1
- **Method:** exhaustive

### TEST-EDIT-002 — Disabled layers are transparent to composition and to pixels

- **Verifies:** AC-EDIT-001.2, AC-EDIT-001.4, INV-EDIT-001
- **Method:** property

### TEST-EDIT-003 — Anchor canonical round trip

- **Verifies:** AC-EDIT-002.1
- **Method:** round-trip

### TEST-EDIT-004 — Surface coordinate validation and sign normalization

- **Verifies:** AC-EDIT-002.3
- **Method:** property

### TEST-EDIT-005 — Anchor and payload compatibility table

- **Verifies:** AC-EDIT-003.1
- **Method:** exhaustive

### TEST-EDIT-051 — Layer count limit and pixel payload entry refusal

- **Verifies:** AC-EDIT-001.3, AC-EDIT-003.2
- **Method:** unit

## Precedence and composition

### TEST-EDIT-006 — Tier dominance and key-order application

- **Verifies:** AC-EDIT-004.1, AC-EDIT-004.2
- **Method:** property

### TEST-EDIT-007 — Effective trace agrees with composition

- **Verifies:** AC-EDIT-004.3
- **Method:** property

### TEST-EDIT-008 — Composition determinism across threads and construction order

- **Verifies:** AC-EDIT-005.1, AC-EDIT-005.2, INV-EDIT-008
- **Method:** property

### TEST-EDIT-009 — Cross-platform composition vectors

- **Verifies:** AC-EDIT-005.3, AC-EDIT-026.1
- **Method:** conformance

## Payloads

### TEST-EDIT-010 — Geometry falloff values

- **Verifies:** AC-EDIT-006.1
- **Method:** numerical

### TEST-EDIT-011 — Geometry offsets keep topology and leave outside vertices untouched

- **Verifies:** AC-EDIT-006.2, AC-EDIT-006.3
- **Method:** property

### TEST-EDIT-012 — Geometry per-node limit

- **Verifies:** AC-EDIT-006.4, AC-EDIT-006.5
- **Method:** unit

### TEST-EDIT-013 — Transform composition (Affine3) within tolerance

- **Verifies:** AC-EDIT-007.1, AC-EDIT-007.3, AC-EDIT-007.4
- **Method:** numerical

### TEST-EDIT-052 — Transform validation, conflict baselines and parked edits

- **Verifies:** AC-EDIT-007.2, AC-EDIT-014.4, AC-EDIT-014.5
- **Method:** property

### TEST-EDIT-014 — Surface region containment and rectangle validation

- **Verifies:** AC-EDIT-008.1, AC-EDIT-008.2
- **Method:** property

### TEST-EDIT-050 — Exhaustive surface bias, shaded band and pixel overlay

- **Verifies:** AC-EDIT-008.3, AC-EDIT-008.4, AC-EDIT-009.2, AC-EDIT-009.5
- **Method:** exhaustive

### TEST-EDIT-015 — Pixel merge semantics

- **Verifies:** AC-EDIT-009.1
- **Method:** property

### TEST-EDIT-049 — Pixel view mismatch refusal, painting scope and frame validity

- **Verifies:** AC-EDIT-009.3, AC-EDIT-009.4, AC-EDIT-009.6, AC-EDIT-009.7
- **Method:** unit

### TEST-EDIT-016 — Colour by ramp step and by palette index across art direction changes

- **Verifies:** AC-EDIT-010.1, AC-EDIT-010.2
- **Method:** property

### TEST-EDIT-047 — Static check that surface overrides hold no colour

- **Verifies:** AC-EDIT-010.3
- **Method:** static-analysis

### TEST-EDIT-048 — Palette remap of parked and RGBA payloads; ramp steps stay colour-free

- **Verifies:** AC-EDIT-010.4, AC-EDIT-010.5, AC-EDIT-010.6
- **Method:** property

## Reconciliation and conflicts

### TEST-EDIT-017 — Derived-id recurrence, candidate order and candidate scope

- **Verifies:** AC-EDIT-011.1, AC-EDIT-011.2, AC-EDIT-011.3, AC-EDIT-011.4
- **Method:** property

### TEST-EDIT-018 — Reconciliation idempotence, dry-run equality and preview equality

- **Verifies:** AC-EDIT-012.1, AC-EDIT-012.2, AC-EDIT-015.2, INV-EDIT-007
- **Method:** property

### TEST-EDIT-019 — Conflict kind table

- **Verifies:** AC-EDIT-013.1
- **Method:** exhaustive

### TEST-EDIT-020 — Stretch thresholds and cumulative drift

- **Verifies:** AC-EDIT-013.2, AC-EDIT-013.4, AC-EDIT-013.7
- **Method:** property

### TEST-EDIT-021 — One conflict per entry, always queryable, stretch is informational

- **Verifies:** AC-EDIT-013.3, AC-EDIT-013.5, INV-EDIT-005, INV-EDIT-006
- **Method:** property

### TEST-EDIT-022 — Resolution permissions per kind

- **Verifies:** AC-EDIT-014.1
- **Method:** exhaustive

### TEST-EDIT-023 — Re-anchor validity, keep on view change and pixels leaving the view

- **Verifies:** AC-EDIT-014.2, AC-EDIT-014.3, AC-EDIT-014.6
- **Method:** unit

### TEST-EDIT-024 — Preview positions

- **Verifies:** AC-EDIT-015.1
- **Method:** numerical

### TEST-EDIT-025 — Dependency derivation

- **Verifies:** AC-EDIT-016.1
- **Method:** exhaustive

### TEST-EDIT-039 — Layer dependency trigger set

- **Verifies:** AC-EDIT-016.2
- **Method:** integration

### TEST-EDIT-054 — Layer list and layer get

- **Verifies:** AC-EDIT-016.3
- **Method:** unit

### TEST-EDIT-026 — Reconciliation deletes no data

- **Verifies:** INV-EDIT-004
- **Method:** property

## Behaviour under change

### TEST-EDIT-027 — Survival through skinned deformation, bone frames and rest-pose offsets

- **Verifies:** AC-EDIT-017.1, AC-EDIT-017.2, AC-EDIT-017.4
- **Method:** integration

### TEST-EDIT-028 — Pixel entries are frame-specific in the reference clip

- **Verifies:** AC-EDIT-017.3
- **Method:** golden-image

### TEST-EDIT-029 — Art direction never writes override content; frames can be added; pixel identity inputs

- **Verifies:** AC-EDIT-018.1, AC-EDIT-018.2, AC-EDIT-018.3, AC-EDIT-018.4, AC-EDIT-018.5, AC-EDIT-018.6, AC-EDIT-018.7, AC-EDIT-018.8
- **Method:** property

## Bake

### TEST-EDIT-030 — Node and instance bakes preserve the effective result and ids

- **Verifies:** AC-EDIT-019.1, AC-EDIT-019.2
- **Method:** property

### TEST-EDIT-031 — Baked nodes freeze under parameter change

- **Verifies:** AC-EDIT-019.3
- **Method:** property

### TEST-EDIT-032 — Layer flatten exactness, shared nodes, stretched geometry and transform storage

- **Verifies:** AC-EDIT-020.1, AC-EDIT-020.3, AC-EDIT-020.5, AC-EDIT-020.6
- **Method:** property

### TEST-EDIT-055 — Layer bake refusals: payload, conflicts, disabled layer

- **Verifies:** AC-EDIT-020.2, AC-EDIT-020.4
- **Method:** unit

### TEST-EDIT-033 — Destructive raster detach: exact pixels

- **Verifies:** AC-EDIT-021.2
- **Method:** golden-image

### TEST-EDIT-056 — Destructive raster detach: confirmation and parked-entry refusal

- **Verifies:** AC-EDIT-021.1, AC-EDIT-021.4
- **Method:** unit

### TEST-EDIT-057 — Detached frame stops being procedural; detach with Active pixel entries

- **Verifies:** AC-EDIT-021.3, AC-EDIT-021.6
- **Method:** integration

## Round 7 additions

### TEST-EDIT-060 — Host identity of entries

- **Verifies:** AC-EDIT-001.5
- **Method:** property

### TEST-EDIT-061 — Reconciliation against the base tree

- **Verifies:** AC-EDIT-013.8
- **Method:** property

### TEST-EDIT-062 — Regeneration is reconciled where the output is stored

- **Verifies:** AC-EDIT-012.3
- **Method:** property

### TEST-EDIT-063 — Id exhaustion, unknown instance and detach errors

- **Verifies:** AC-EDIT-012.4, AC-EDIT-019.4, AC-EDIT-021.5
- **Method:** unit

### TEST-EDIT-064 — Merge limits

- **Verifies:** AC-EDIT-027.4
- **Method:** property

### TEST-EDIT-065 — Deletion of hosts and anchored nodes parks entries

- **Verifies:** AC-EDIT-013.9
- **Method:** integration

### TEST-EDIT-066 — The layer bake plan predicts the refusal

- **Verifies:** AC-EDIT-020.7
- **Method:** property

## Merge across branches

### TEST-EDIT-053 — Two replicas editing one layer merge without collisions; both-sided differences are reported

- **Verifies:** AC-EDIT-027.1, AC-EDIT-027.2, AC-EDIT-027.3
- **Method:** property

## Commands, limits, totality, surfaces

### TEST-EDIT-034 — Byte-identical undo of EDIT command sequences

- **Verifies:** AC-EDIT-022.1
- **Method:** replay

### TEST-EDIT-058 — Ids are not reissued; surface corner invariant

- **Verifies:** AC-EDIT-022.2, INV-EDIT-011
- **Method:** property

### TEST-EDIT-035 — Limit boundaries, conflict limit and output unavailable

- **Verifies:** AC-EDIT-023.1, AC-EDIT-023.3, AC-EDIT-023.4
- **Method:** unit

### TEST-EDIT-059 — Refusal changes nothing; non-finite values rejected

- **Verifies:** AC-EDIT-023.2, AC-EDIT-024.2
- **Method:** property

### TEST-EDIT-036 — Transition totality under fuzzing

- **Verifies:** AC-EDIT-024.1
- **Method:** fuzz

### TEST-EDIT-037 — Generated MCP and CLI names

- **Verifies:** AC-EDIT-025.1
- **Method:** mcp-contract

## Invariants

### TEST-EDIT-038 — Entry key monotonicity per replica and pixel uniqueness

- **Verifies:** INV-EDIT-002, INV-EDIT-003
- **Method:** property

### TEST-EDIT-040 — Bake exactness invariant over all bake commands, including the forced baseline

- **Verifies:** INV-EDIT-009
- **Method:** property

### TEST-EDIT-041 — Overrides never write the stored tree; no shear-capable stored transform

- **Verifies:** INV-EDIT-010, AC-EDIT-002.2
- **Method:** static-analysis

## Reference scenario

### TEST-EDIT-042 — Scenario 1 sequence: recolour, regenerate with longer legs, reconcile

- **Verifies:** AC-EDIT-017.1
- **Method:** integration

The recurrence of ids, the recolour and the reconciliation of this sequence are checked by TEST-EDIT-017, TEST-EDIT-016 and
TEST-EDIT-018, whose methods are those of their own criteria.

### TEST-EDIT-043 — Scenario 1 failure branch: removed joint parks an entry and the author resolves it

- **Verifies:** AC-EDIT-013.6, AC-EDIT-014.7
- **Method:** integration

The kind table and the permitted resolutions of this branch are checked by TEST-EDIT-019 and TEST-EDIT-022 (exhaustive).

### TEST-EDIT-044 — Scenario 1 full path on native and browser builds

- **Verifies:** AC-EDIT-026.1, AC-EDIT-005.3
- **Method:** conformance

### TEST-EDIT-045 — Scenario 1 bake of the geometry of the paw layer and undo

- **Verifies:** AC-EDIT-022.1
- **Method:** replay

The effective-result equality of this bake is checked by TEST-EDIT-030 and TEST-EDIT-032 (property).

### TEST-EDIT-046 — Scenario 1 export of the reconciled asset is identical to the effective result

- **Verifies:** AC-EDIT-005.1, INV-EDIT-008
- **Method:** property

## Budget

The EDIT suite is part of the stack's routine tier. Its test set runs within the stack's gate budget (VER owns the budget).
Property tests use the case counts stated in their acceptance criteria; the fuzz run of TEST-EDIT-036 is the only long run
and runs as a coordinator check (VER-1).
