# Tests of the product-level acceptance criteria

Owner: VER. Subsystem index: [index.md](index.md). Test ids of the other VER criteria are in
[tests.md](tests.md) and [tests-catalogue.md](tests-catalogue.md). This file holds the runner tests of
the product-level criteria `AC-PRD-*` of `requirements/` (ruling R12.2: a product criterion is verified
by a test that runs the conformance check its criterion names). Each test here runs the check that the
criterion's own `Criterion` field states, on the fixtures the criterion names, and fails when the stated
equality, count or refusal does not hold. The owner areas keep their own tests of the area criteria that
the product criteria cite; the two do not replace each other. A criterion of a withdrawn requirement is
not listed.

## 1. Product document and process criteria

### TEST-VER-083 — Product coverage, single document model and subsystem index shape

- **Verifies:** AC-PRD-001.1, AC-PRD-012.1, AC-PRD-110.1, AC-PRD-115.1
- **Method:** static-analysis. A script reads `requirements/` and the registry: it fails when one of the twelve capabilities of brief section 1 has no `Realised by` requirement, when the coverage table of `product.md` maps brief section 1 or 24 to no `REQ-PRD`, when `type:Document` is missing or one of the content kinds creature, sprite, tree or forest scene has no example that parses as that one type, when a verification method of identifiers.md section 5 has no tool and placement row in `verification/tiers-ci.md` or a test kind of brief section 19 maps to none of them, and when any `index.md` of a subsystem lacks one of the twenty headings in order or gives a not-applicable section other than exactly one sentence. Seeded checks: a copy of the tree with one `Realised by` field emptied, one example removed, one heading swapped, and one not-applicable section given two sentences, each failing the script.

### TEST-VER-084 — Verification matrix and criteria classes

- **Verifies:** AC-PRD-031.1, AC-PRD-112.1
- **Method:** static-analysis. Reads the parity matrix and the registry: fails when an option of the pixel editor option table has neither a requirement identifier nor a refusal reason, when an acceptance criterion has a class other than exact, approximate or subjective, and when a requirement has only subjective criteria; seeded by deleting the identifier of one matrix row and by changing one class to `unknown`.

### TEST-VER-085 — Product mockups, one per workspace

- **Verifies:** AC-PRD-079.1
- **Method:** static-analysis. Lists the twelve workspaces of `frontend/workspaces/` and checks that each has one mockup file with the 1920 by 1080 size stated in its header and at least one callout per REQ-UI-780, and that every panel named in REQ-PRD-073 has an acceptance criterion row in its requirement file; a workspace with its mockup removed fails the check.

## 2. Platform, architecture and determinism criteria

### TEST-VER-086 — Technology baseline and absence of application JavaScript

- **Verifies:** AC-PRD-002.1
- **Method:** static-analysis. Checks that the pinned baseline names Rust, wgpu, egui, eframe, wasm-bindgen and WGSL, and scans the browser bootstrap directory: any file other than the generated bindings and the bootstrap of REQ-PLAT-021 that contains a function definition, an event handler or an import of a non-generated module fails the scan; a seeded file holding one such function is reported.

### TEST-VER-087 — Native and wasm32 conformance agreement and platform capability outcomes

- **Verifies:** AC-PRD-003.1, AC-PRD-004.1, AC-PRD-053.1
- **Method:** conformance. Runs the conformance suite on native x86-64, native aarch64 and wasm32 and compares, for every shared fixture, the state hashes, the document serializations, the canonical render bytes and the physics state after the fixed step count; one differing byte fails. Reads the platform capability matrix and fails on any row whose outcome on a supported platform is not exactly one of supported, degraded with a named fallback, or refused with a named error code; a seeded row with an empty outcome fails.

### TEST-VER-088 — Core crate prohibitions and architecture rule fixtures

- **Verifies:** AC-PRD-006.1, AC-PRD-008.1
- **Method:** static-analysis. Reads the lint configuration of every core crate and fails when interior mutability, global state or an ambient-authority API is not denied; runs the architecture check on the stack tip and requires the exit code of REQ-ARCH-122 with zero violations; runs every rule's fixture pair and requires the violating fixture to exit with its stated code and the conforming fixture to exit 0. A rule with no fixture pair fails.

### TEST-VER-089 — Determinism of repeated runs and of time input

- **Verifies:** AC-PRD-007.1, AC-PRD-007.2, AC-PRD-007.3
- **Method:** replay. Runs each generator and simulation fixture twice on one target with a fixed seed, parameters and step count and compares outputs bit for bit; runs two sessions whose `Tick` commands give the same owed step counts and differ only in `now` and compares generated outputs, rendered bytes, recorded runs, baked simulations and export packages; runs two live sandbox sessions with equal initial state and equal owed step count sequences and compares every `SimState` field except `tick_accounted`. A seeded fixture that reads the clock into a generated value fails the second comparison.

## 3. Data model and domain criteria

### TEST-VER-090 — Canonical encoding round trip of every top-level type

- **Verifies:** AC-PRD-009.1
- **Method:** round-trip. For every top-level type of the data model, encodes a generated value to canonical JSON and to canonical binary, decodes each, compares the value with the original and re-encodes, comparing the bytes with the first encoding; any difference fails, and a type with no generator is reported.

### TEST-VER-091 — Derived representations come only from stored fields

- **Verifies:** AC-PRD-010.1
- **Method:** integration. For each example asset of the data model, computes the rendered, rigged, simulated and exported representations from the stored semantic fields, then checks that the stored document contains no raster payload and that deleting any raster cache leaves each representation byte-identical on recomputation; a seeded document that stores a raster used as a source fails.

### TEST-VER-092 — Lifecycle category table

- **Verifies:** AC-PRD-011.1, AC-PRD-011.2
- **Method:** static-analysis. Parses the category table of `domain/lifecycle.md` section 1: fails when a category C1 to C7 lacks a row (C5 needs two), when a row lacks one of the `Identity`, `Invalidated when`, `Persisted`, `Depends on` or `Versioning` cells, when a `Layer` cell differs from the layer that contracts.md section 3 assigns, or when a `Versioning` cell names none of the schema, generator, renderer, simulator or exporter version. A seeded row with an empty cell fails.

### TEST-VER-093 — Concept and representation fixtures validate

- **Verifies:** AC-PRD-013.1, AC-PRD-014.1
- **Method:** unit. Runs the asset fixture holding one instance of each listed concept and requires zero validation issues; applies each single-field mutation that breaks a stated rule and requires the error code named by the owner requirement; runs the accepted and rejected fixture of the skeleton, socket, joint limit, skin influence list, collider, constraint, animation channel and render layer and requires acceptance and the owner's stated code. A mutation that is accepted fails.

### TEST-VER-094 — No operation leaves a dangling reference

- **Verifies:** AC-PRD-015.1
- **Method:** property. Draws generated sequences of edit, regenerate, duplicate, delete, import, export and revert operations by the stream rule, validates after every step and requires zero dangling references; each deletion of a referenced target must produce the outcome of the reference field's declared policy. The failing sequence is reported with its seed.

## 4. Synthesis and rendering criteria

### TEST-VER-095 — Synthesis limits, golden operations and cross-target output

- **Verifies:** AC-PRD-016.1, AC-PRD-017.1, AC-PRD-018.1
- **Method:** conformance, snapshot, replay. Runs programs that exceed each resource limit by one unit and requires the typed error of the limit, programs at the limit and requires evaluation, and checks that every accepted program terminates inside the fuel of REQ-SYN-014; checks each operation family of brief section 6 appears in the catalogue and each catalogue operation has a golden snapshot matching exactly; runs every generator fixture on native and wasm32 and compares output bits, and re-parses each serialized graph and compares its graph hash.

### TEST-VER-096 — Variation sets and incremental recomputation

- **Verifies:** AC-PRD-019.1, AC-PRD-020.1
- **Method:** unit, property. Builds variation sets of N = 1, 2 and 16 members: every member validates, the shared art-direction fields equal the set's values, and a member's configuration equals the same member built in a set of another N. Changes one input of generated graphs and requires the recomputed node set to equal the downstream closure of the input exactly and the output to equal a full regeneration.

### TEST-VER-097 — Grammar fixtures: creature families and kind output contracts

- **Verifies:** AC-PRD-021.1, AC-PRD-022.1, AC-PRD-047.1, AC-PRD-048.1
- **Method:** integration, conformance. For each family template, builds the worked parameter set into a plan and a skeleton and requires grammar validity and the rigging validation of the family's anatomical constraints; for each named kind requires every count, bound and ordering rule of the output contract; requires the generated quadruped to contain every listed element with distinct rest and bind poses and zero rigging issues under REQ-RIG-072; builds the fictional plans of REQ-GRM-112 into valid skeletons and requires each rejected plan to fail with the code of REQ-GRM-113.

### TEST-VER-098 — Default projection and integer zoom

- **Verifies:** AC-PRD-023.1
- **Method:** golden-image. For every golden fixture, checks that world +X maps to raster +x and world +Y to raster -y with no perspective division, and that the render at integer zoom n equals the zoom-1 render with each pixel replicated into an n by n block, for n of 2, 3 and 4; a render that differs in one pixel fails.

### TEST-VER-099 — Golden palette, dither and outline outputs

- **Verifies:** AC-PRD-024.1, AC-PRD-025.1
- **Method:** golden-image. Renders the reference palette and ramp fixtures and compares byte for byte with the goldens; compares the Bayer matrices with the values of REQ-RAS-040; checks that nearest-colour ties resolve to the lowest index; renders each golden fixture with outlines on and off and requires equal covered pixel sets, and evaluates the REQ-ART-017 pattern formula on the fixture inputs and compares every pattern value.

### TEST-VER-100 — Band stability along a camera path and across poses

- **Verifies:** AC-PRD-026.1, AC-PRD-027.1
- **Method:** golden-image. Renders the fixed camera path and requires that no surface changes its shading band between adjacent frames except where the anchoring rule of REQ-ART-019 permits and that the frames equal the goldens; renders the articulated fixture at the poses of its reference clip and requires identical cell boundaries and the coverage fixtures of REQ-REN-020.

### TEST-VER-101 — Art direction resolution, preset and constraint reports

- **Verifies:** AC-PRD-028.1, AC-PRD-029.1, AC-PRD-029.2, AC-PRD-030.1
- **Method:** unit, integration, conformance. Resolves art direction for a project with a document-level override and requires the override value for each overridden field and the project value elsewhere; requires the initial preset to pass every REQ-ART-029 fixture and a procedural texture with no exemplar to pass the REQ-ART-028 fixtures; reads `rendering/art-direction/preset.md` and fails unless each of the six brief section 7 properties names measurable fields that exist with the stated values (`dither.kind` Bayer4, `dither.max_window_density` 0.5, 50 palette entries); fails when a constraint report measure lacks a class and tolerance, when a REQ-ART-025 subjective item has no paired measure, or when golden comparison is not exact.

### TEST-VER-102 — Human judgement of supplied reference images

- **Verifies:** AC-PRD-029.3
- **Method:** human-visual. A reviewer compares the canonical renders of the reference scenes of `rendering/art-direction/reference-scenes.md` with the supplied images on the six properties of AC-PRD-029.2 and records one judgement per property in the run record on the rubric of golden-snapshot-subjective.md; the test fails when a property has no record or when the run changes any preset value. It is paired with the exact criteria AC-PRD-029.1 and AC-PRD-029.2, which bound what is measured.

## 5. Raster and pixel editor parity criteria

### TEST-VER-103 — Stroke, shape, selection and blend fixtures

- **Verifies:** AC-PRD-032.1, AC-PRD-033.1, AC-PRD-034.1, AC-PRD-036.1
- **Method:** golden-image. Runs the pixel-perfect filter on each fixture against the expected output of REQ-RAS-051, every brush, eraser, line, rectangle, ellipse, fill and gradient fixture against its golden image, the symmetry fixture against the mirrored golden, each magic wand fixture against the mask of REQ-RAS-056, each RotSprite fixture against its stated pixels, and each blend mode of REQ-RAS-035 and the layer-tree fixtures against the 8-bit results of its formula; one differing pixel fails.

### TEST-VER-104 — Indexed conversion, tiles, slices and linked cels

- **Verifies:** AC-PRD-035.1, AC-PRD-037.1, AC-PRD-038.1
- **Method:** unit, integration. Runs each colour replacement and indexed conversion fixture against the indices of REQ-RAS-021 and REQ-PXL-240 and the nearest-colour fixtures of REQ-RAS-013; edits one link of a linked cel and requires equal pixels in every linked cel; resolves each tag fixture to the frame range of REQ-PXL-490; resolves every tilemap cell against REQ-PXL-560 and REQ-PXL-570 and duplicates a frame to check slice keys against REQ-PXL-500.

### TEST-VER-105 — Format round trips and sheet metadata

- **Verifies:** AC-PRD-039.1
- **Method:** round-trip. Imports, exports and re-imports each pixel editor-format and PNG fixture and compares pixels, frame durations and layer data for equality, and compares the key set of each generated sheet's metadata with the pixel editor key set of REQ-EXP-023; a dropped duration fails.

## 6. History, editing and persistence criteria

### TEST-VER-106 — Undo, redo, destructive bake and recorded history

- **Verifies:** AC-PRD-040.1, AC-PRD-045.1, AC-PRD-100.1, AC-PRD-101.1
- **Method:** replay. For every authored command class applies, undoes and redoes the command and compares the document with the post-application state and, after the undo, with the pre-command state; applies each destructive raster bake fixture, undoes it and compares with the pre-bake document, and requires refusal without the explicit flag; replays every stored revision of the replay fixture set to its stored result hash, requires `err:store.unsupported_format` for a store newer than the reader and `err:validate.schema_too_new` for an object newer than `CURRENT_SCHEMA` with nothing written; restores each fixture history's undo, redo and checkpoint states and requires one undo step for a multi-command transaction.

### TEST-VER-107 — Override composition, anchors, survival and bake output

- **Verifies:** AC-PRD-041.1, AC-PRD-042.1, AC-PRD-043.1, AC-PRD-044.1, AC-PRD-046.1
- **Method:** integration, property. Composes the REQ-EDIT-005 fixtures and requires overridden entries to take the override value and the others the generated value; regenerates after an edit in each of the five spaces and requires the same anchor identity; applies regeneration, animation, deformation and art-direction changes and requires surviving anchors to keep their value and override payloads to stay byte-identical; removes an anchor and requires a conflict record with the payload present until an explicit resolution command; requires each EDIT fixture's derived dependency set to equal its exact input set and each bake output to equal the pre-bake composition on every sampled entry.

### TEST-VER-108 — Merge conflicts, crash recovery, migration and storage forms

- **Verifies:** AC-PRD-102.1, AC-PRD-103.1, AC-PRD-104.1, AC-PRD-105.1
- **Method:** property, integration, unit, conformance. Merges each overlapping-edit fixture and requires every REQ-PER-082 rule violation as a conflict and no silently chosen value; injects a crash at each point of the write sequence and requires recovery to the last committed batch only with saved heads unchanged by autosave; migrates each prior-schema fixture to its expected objects with heads and content of derived artifacts unchanged (REQ-PER-093); writes a project in directory form and in pack form and requires equal documents on reopening and the durability level of REQ-PER-021 for browser writes.

## 7. Environment criteria

### TEST-VER-109 — Placement, scatter, parallax, colliders, culling and partitions

- **Verifies:** AC-PRD-061.1, AC-PRD-062.1, AC-PRD-063.1, AC-PRD-064.1, AC-PRD-065.1, AC-PRD-066.1
- **Method:** unit, replay, property, golden-image, integration. Validates the fractional placement under REQ-ENV-006 and rejects the out-of-extent placement under REQ-ENV-002; runs the fixed-seed scatter fixture twice and requires equal instance sets per tile and the water rule of REQ-ENV-103; requires whole-pixel parallax offsets and the collider region query of REQ-ENV-079 to return exactly the stated set; compares the instanced draw set with the non-instanced one and the indexed visible set with the brute-force set for every sampled camera; exports partitions of depth 1 to N in the order of REQ-ENV-089 with exact layer goldens; overrides one object and requires every neighbouring instance byte-identical (REQ-ENV-063).

### TEST-VER-110 — Environment budgets on the reference forest

- **Verifies:** AC-PRD-067.1
- **Method:** perf-regression. Runs the scatter-tile, one-object-edit and visible-set workloads of REQ-ENV-120 to REQ-ENV-122 on the reference forest in the PERF harness and requires a passing budget verdict for each on its reference class; a verdict taken on a class with a mismatched manifest is refused.

## 8. Rigging, physics and animation criteria

### TEST-VER-111 — Two-bone IK, skinning and the reference consumer pose

- **Verifies:** AC-PRD-049.1, AC-PRD-050.1
- **Method:** numerical, conformance. Places the end effector with the two-bone solver for every reachable fixture target and requires it on the target within the owner's tolerance of exactness stated in numerics.md; evaluates linear blend skinning for every skinning fixture against the stated palette evaluation; applies the exported skeleton, joint-limit and skinning metadata in the reference consumer to a sampled pose and requires the pose and skinned vertices of REQ-EXP-052 exactly.

### TEST-VER-112 — Physics body kinds, replayed phenomena and sandbox reset

- **Verifies:** AC-PRD-051.1, AC-PRD-052.1, AC-PRD-054.1, AC-PRD-055.1
- **Method:** unit, replay, integration. Compiles each body kind and requires the entity set of REQ-PHY-004, accepted and rejected fixtures with the stated codes, and for `BeamChain` and `ParticleChain` of n particles n - 1 `Distance`, max(0, n - 2) `Bending` and one `Anchor` for a `Pinned` root; replays each phenomenon scenario for its step count against the recorded trajectory bit for bit and checks the stated response; applies one impulse, one collider move and one point attachment in the sandbox and requires the state hash after reset to equal the initial hash; replays each recording to its stored hash and requires every command to refuse a preview result where a baked or exportable one is needed (REQ-PHY-038).

### TEST-VER-113 — Animation channels, conflicts, loops, machines and exported clips

- **Verifies:** AC-PRD-056.1, AC-PRD-057.1, AC-PRD-058.1, AC-PRD-059.1, AC-PRD-060.1
- **Method:** unit, exhaustive, property, replay. Expresses each animation kind as channels with exactly one driver and evaluates the five-class blend order of REQ-ANI-026; checks, for every conflicting channel fixture, the winner by class then index (REQ-ANI-031) and the blended values by the override and additive formulas; checks Once, Loop and PingPong against the mapping of REQ-ANI-011 at every sampled time and every retarget mapping against REQ-ANI-049; checks each machine tick selects the single transition of REQ-ANI-036 and consumes each trigger once (REQ-ANI-038); evaluates each animation twice at the same time and compares the exported clip samples with the evaluated samples at every exported time (REQ-EXP-045).
