# Product-level test entries, part 1 (criteria AC-PRD-001 to AC-PRD-030)

Owner: PRD. Ruling R12.2: a product criterion is verified by a TEST-PRD that runs the conformance check
its criterion names. Each entry below verifies one acceptance criterion of the product requirements in
this directory (`product-foundations.md`, `product-synthesis-render.md`, `product-platform-quality.md`,
`product-rig-physics-anim.md`, `product-environment-frontend.md`, `product-pixel-editor-editing.md`,
`product-surfaces-export.md`). The runner tests of the same criteria that VER keeps are listed in
[verification/tests-prd.md](../verification/tests-prd.md) and [verification/tests-prd-surfaces.md](../verification/tests-prd-surfaces.md);
the two sets do not replace each other. Method names follow `traceability/identifiers.md` section 5.

## Foundations, platforms and core

### TEST-PRD-130 — Capability coverage and product coverage table

- **Verifies:** AC-PRD-001.1
- **Method:** static-analysis. A script reads every `Realised by` field of `requirements/product-*.md` and fails when one of the twelve capabilities named in brief section 1 has no `REQ-` identifier in those fields, and when the coverage table of `product.md` maps brief section 1 or brief section 24 to no `REQ-PRD-` identifier. Seeded: one capability row with its `Realised by` emptied must fail.

### TEST-PRD-131 — Pinned technology baseline and absence of application JavaScript

- **Verifies:** AC-PRD-002.1
- **Method:** static-analysis. The script checks that the pinned baseline names Rust, wgpu, egui, eframe, wasm-bindgen and WGSL, then scans the browser bootstrap directory and fails on any file that contains application logic (a function definition, an event handler or a non-generated import) other than the generated bindings and the bootstrap named by REQ-PLAT-021. Seeded: a bootstrap file holding one function must fail.

### TEST-PRD-132 — Native and browser conformance runs agree

- **Verifies:** AC-PRD-003.1
- **Method:** conformance. Runs the conformance suite on the native target and on wasm32 and compares, for every shared fixture, the state hashes, the document serializations and the canonical render bytes. A single differing byte in any of the three fails the test.

### TEST-PRD-133 — Every capability has one stated outcome per platform

- **Verifies:** AC-PRD-004.1
- **Method:** conformance. Reads the platform capability matrix and fails on any row whose outcome on a supported platform is not exactly one of supported, degraded with a named fallback, or refused with a named error code. The conformance run of REQ-PLAT-024 must report no row with an unnamed outcome. Seeded: a row with an empty outcome cell must fail.

### TEST-PRD-006 — Core crates pass the static prohibition checks

- **Verifies:** AC-PRD-006.1
- **Method:** static-analysis. Parses the lint configuration of every core crate and fails unless interior mutability, global state and ambient-authority APIs are each denied. Runs the architecture check of REQ-ARCH-121 and fails when it reports any violation on the stack tip. Seeded: a crate with one `static mut` must fail.

### TEST-PRD-007 — Repeated runs are bit-identical for fixed inputs

- **Verifies:** AC-PRD-007.1
- **Method:** replay. For each generation and simulation fixture, runs twice on the same target with one fixed seed, parameter set and step count, and fails on any bit that differs between the two outputs.

### TEST-PRD-008 — Wall-clock input changes no recorded, generated, rendered or exported value

- **Verifies:** AC-PRD-007.2
- **Method:** replay. Runs two sessions whose `Tick` commands give the same owed step counts in the same order and differ only in the `now` values. Compares the generated outputs, the rendered bytes, the recorded simulation runs, the baked simulations and the export packages. Any difference fails. Seeded: a generator that reads the clock must fail.

### TEST-PRD-009 — Live sandbox state depends on time only through the owed step count

- **Verifies:** AC-PRD-007.3
- **Method:** replay. Runs two live sandbox sessions with an identical initial state and identical owed-step-count sequences. Compares every `SimState` field except `tick_accounted`, and fails on any other field that differs. The exclusion is limited to `tick_accounted` because `physics/sandbox-control.md` section 1 defines it as the only host-time field.

### TEST-PRD-010 — Every architecture rule has a passing and a failing fixture

- **Verifies:** AC-PRD-008.1
- **Method:** static-analysis. For each architecture rule, runs the fixture pair: the violating fixture must exit with the rule's stated code and the conforming fixture must exit 0. A rule with no fixture pair fails. The stack tip must pass the architecture check with the exit code of REQ-ARCH-122.

### TEST-PRD-011 — Canonical encodings round-trip exactly

- **Verifies:** AC-PRD-009.1
- **Method:** round-trip. For every top-level data type named in the data model, encodes a generated value to canonical JSON and to canonical binary, decodes each encoding to a value equal to the original, and re-encodes it to bytes identical to the first encoding. A type with no generator fails.

### TEST-PRD-012 — Derived representations come from stored fields only

- **Verifies:** AC-PRD-010.1
- **Method:** integration. For each example asset in the data model, computes its rendered, rigged, simulated and exported representations, then scans the stored document for any raster payload that is the source of one of them. A stored raster payload used as a source fails the test.

### TEST-PRD-013 — Category table names state layer, identity, invalidation and persistence

- **Verifies:** AC-PRD-011.1
- **Method:** static-analysis. Parses the category table of `domain/lifecycle.md` section 1 and fails unless it has one row for each of categories C1 to C7, with C5 split into a live row and a recorded row. Each row must name one identity kind, one invalidation rule and one persistence rule, its `Layer` cell must equal the layer or layers that `architecture/contracts.md` section 3 assigns to that category, and its `Persisted` cell must agree with the contract's persistence column.

### TEST-PRD-014 — Every category states dependencies and a versioning rule

- **Verifies:** AC-PRD-011.2
- **Method:** static-analysis. Parses the category table of `domain/lifecycle.md` section 1 and fails on any row with an empty `Depends on` or `Versioning` cell. Each `Versioning` cell must name the schema, generator, renderer, simulator or exporter version that the category records with its data.

### TEST-PRD-015 — Every content kind uses the single document model

- **Verifies:** AC-PRD-012.1
- **Method:** static-analysis. Parses the data model and fails unless it defines exactly one top-level `Document` type. Each of the creature, sprite, tree and forest scene examples must parse as that one type. A second top-level document type fails.

### TEST-PRD-016 — Every listed concept has a validated fixture

- **Verifies:** AC-PRD-013.1
- **Method:** unit. Validates an asset fixture holding one instance of each listed concept, which must produce no issue. For each single-field mutation that breaks a stated rule, the validator must return the code that the owner requirement names. A mutation that is accepted, or rejected with another code, fails.

### TEST-PRD-017 — Each representation validates its accept and reject fixtures

- **Verifies:** AC-PRD-014.1
- **Method:** unit. Runs the accept and reject fixtures of skeleton, socket, joint limit, skin influence list, collider, constraint, animation channel and render layer. Each accepted fixture must pass the owner's validation, and each rejected fixture must fail with the owner's stated code.

### TEST-PRD-018 — No operation leaves a dangling reference

- **Verifies:** AC-PRD-015.1
- **Method:** property. Generates sequences of edit, regenerate, duplicate, delete, import, export and revert operations and validates the document after each step; any dangling reference fails. Each deletion of a referenced target must produce exactly the outcome that the reference field's declared policy states.

## Synthesis and rendering

### TEST-PRD-019 — Limits and termination hold at their stated bounds

- **Verifies:** AC-PRD-016.1
- **Method:** conformance. A program that exceeds each resource limit by one unit must return that limit's typed error. A program at exactly the limit must evaluate. Every accepted program must terminate within the fuel formulas of REQ-SYN-014.

### TEST-PRD-020 — Every operation family has a golden-output test

- **Verifies:** AC-PRD-017.1
- **Method:** snapshot. Checks that each operation family named in brief section 6 appears in the catalogue, and that each catalogue operation has a golden-output snapshot matching its stored expected output exactly. A missing family or one mismatching byte fails.

### TEST-PRD-021 — Same inputs give the same output on native and wasm32

- **Verifies:** AC-PRD-018.1
- **Method:** replay. For each generator fixture, compares the native output with the wasm32 output for the same graph hash, generator version, seed and parameters, requiring bit identity. Serializes the graph and re-parses it, and fails when the re-parsed graph has a different graph hash.

### TEST-PRD-022 — Variation set members are valid and share the family art direction

- **Verifies:** AC-PRD-019.1
- **Method:** unit. For a variation set of N members, fails when any member does not validate, when any member's shared art-direction fields differ from the set's values, or when a member's configuration changes with N (REQ-SYN-026).

### TEST-PRD-023 — Recomputed set equals the downstream closure

- **Verifies:** AC-PRD-020.1
- **Method:** property. After changing one input, compares the set of recomputed nodes with the downstream closure of that input in the dependency graph, and compares the output with a full regeneration of the same inputs. A difference in either comparison fails.

### TEST-PRD-024 — Each creature family yields a valid plan and skeleton

- **Verifies:** AC-PRD-021.1
- **Method:** integration. For each family template, the worked parameter set must produce a plan that validates under the grammar's rules, and the skeleton it produces must pass the rigging validation of that family's anatomical constraints.

### TEST-PRD-025 — Each kind's worked fixture passes its output contract

- **Verifies:** AC-PRD-022.1
- **Method:** conformance. For each named kind, the worked parameter set must produce output that satisfies the output contract of its grammar requirement. Every count, bound and ordering rule is compared exactly.

### TEST-PRD-026 — Default projection maps axes and integer zoom is exact

- **Verifies:** AC-PRD-023.1
- **Method:** golden-image. Checks that the default projection maps world +X to raster +x and world +Y to raster -y without perspective division. For every golden fixture, the render at integer zoom n must equal the zoom-1 render with each pixel replicated into an n by n block, compared byte for byte.

### TEST-PRD-027 — Golden palette and dither outputs match exactly

- **Verifies:** AC-PRD-024.1
- **Method:** golden-image. Renders the reference palette and ramp fixtures and compares them byte for byte with their golden images. Checks the Bayer matrices against the values stated in REQ-RAS-040, and checks that every nearest-colour tie fixture resolves to the lowest palette index.

### TEST-PRD-028 — Outline pass never removes coverage

- **Verifies:** AC-PRD-025.1
- **Method:** golden-image. For every golden fixture with outlines enabled, the covered pixel set must equal the covered set with outlines disabled. Every pattern value must equal the REQ-ART-017 formula evaluated on the fixture inputs.

### TEST-PRD-029 — No band flicker along a fixed camera path

- **Verifies:** AC-PRD-026.1
- **Method:** golden-image. Over the fixed camera path of the fixture, fails when a surface changes its shading band between adjacent frames at a point where the anchoring rule of REQ-ART-019 does not permit it. Every frame must match its golden image exactly.

### TEST-PRD-030 — Cell boundaries are stable across sampled poses

- **Verifies:** AC-PRD-027.1
- **Method:** golden-image. For the articulated fixture sampled at the poses of its reference clip, fails when the cell boundaries differ between poses. Each frame must pass the coverage fixtures of REQ-REN-020.

### TEST-PRD-031 — Resolution returns the override where present

- **Verifies:** AC-PRD-028.1
- **Method:** unit. For a project with a document-level override, art-direction resolution must return the override value for every overridden field and the project value for every other field. The REQ-ART-001 fixtures are the reference.

### TEST-PRD-032 — Initial preset is valid and a non-preset style renders

- **Verifies:** AC-PRD-029.1
- **Method:** integration. The initial preset must pass every REQ-ART-029 fixture. A procedural texture rendered with no exemplar image must pass the REQ-ART-028 fixtures.

### TEST-PRD-033 — Brief section 7 visual properties map to measurable preset fields

- **Verifies:** AC-PRD-029.2
- **Method:** static-analysis. Parses `rendering/art-direction/preset.md` and fails unless each of the six visual properties of brief section 7 names at least one preset field, every named field exists in the preset tables with the value stated there, `dither.kind` is `Bayer4`, `dither.max_window_density` is `0.5`, and the palette has 50 entries.

### TEST-PRD-034 — Reference images are judged against the golden scenes

- **Verifies:** AC-PRD-029.3
- **Method:** human-visual. When reference images are supplied, a human judge compares the canonical renders of the reference scenes in `rendering/art-direction/reference-scenes.md` with those images on the six properties of AC-PRD-029.2 and records one judgement per property. The test also fails when the preset file changed during the review, because a judgement may not change a preset value.

### TEST-PRD-035 — Constraint reports hold exact or approximate measures only

- **Verifies:** AC-PRD-030.1
- **Method:** conformance. Every measure in a constraint report must declare class `exact` or `approximate`, and an approximate measure must state its tolerance. Every subjective review item of REQ-ART-025 must be paired with at least one measure in the same requirement. Golden comparison must be exact under REQ-ART-023.
