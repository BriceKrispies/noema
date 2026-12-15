# Product-level test entries, part 2 (criteria AC-PRD-031 to AC-PRD-082)

Owner: PRD. Ruling R12.2: a product criterion is verified by a TEST-PRD that runs the conformance check
its criterion names. Each entry verifies one acceptance criterion. Part 1 is
[tests-prd-foundations.md](tests-prd-foundations.md), part 3 is [tests-prd-surfaces.md](tests-prd-surfaces.md).
The runner tests of the same criteria kept by VER are in [verification/tests-prd.md](../verification/tests-prd.md).

## pixel editor-parity editing, environment and frontend

### TEST-PRD-036 — Parity matrix has no unmapped option

- **Verifies:** AC-PRD-031.1
- **Method:** static-analysis. Reads the pixel editor option table of the parity specification and the matrix, and fails when an option has neither the identifier of an area requirement nor a stated refusal reason, or when a matrix row has neither.

### TEST-PRD-037 — Stroke and brush fixtures produce their stated pixels

- **Verifies:** AC-PRD-032.1
- **Method:** golden-image. The pixel-perfect stroke filter output on each fixture must equal the REQ-RAS-051 expected output exactly. Each brush and eraser fixture must render the golden image that its requirement states.

### TEST-PRD-038 — Shape and fill fixtures match their golden images

- **Verifies:** AC-PRD-033.1
- **Method:** golden-image. Each line, rectangle, ellipse, fill and gradient fixture must render the golden image of its requirement. The symmetry fixture must equal the mirrored golden image pixel for pixel.

### TEST-PRD-039 — Magic wand and RotSprite fixtures match exactly

- **Verifies:** AC-PRD-034.1
- **Method:** golden-image. Each magic wand fixture must select exactly the mask stated by REQ-RAS-056. Each RotSprite rotation fixture must equal its stated pixel output exactly.

### TEST-PRD-040 — Indexed conversion and replacement produce stated indices

- **Verifies:** AC-PRD-035.1
- **Method:** unit. Each colour replacement and indexed conversion fixture must yield exactly the palette indices stated by REQ-RAS-021 and REQ-PXL-240. Nearest-colour selection must equal the REQ-RAS-013 fixture results.

### TEST-PRD-041 — Each blend mode composites to its stated value

- **Verifies:** AC-PRD-036.1
- **Method:** golden-image. Each blend mode named in REQ-RAS-035 must composite the fixture layers to the 8-bit result that its formula states, exactly. The layer-tree fixtures must match their expected composition.

### TEST-PRD-042 — Linked cels and tags behave as specified

- **Verifies:** AC-PRD-037.1
- **Method:** integration. After an edit to one link of a linked cel, the pixels of every linked cel must be equal. Each tag fixture must resolve to exactly the contiguous frame range stated by REQ-PXL-490.

### TEST-PRD-043 — Tile references and slice keys hold under edits

- **Verifies:** AC-PRD-038.1
- **Method:** unit. Every tilemap cell must resolve to the tile stated by REQ-PXL-560 and REQ-PXL-570 for each fixture. Slice keys must follow REQ-PXL-500 exactly under frame duplication.

### TEST-PRD-044 — Format round trips are exact

- **Verifies:** AC-PRD-039.1
- **Method:** round-trip. Each pixel editor-format and PNG fixture must import, export and re-import with identical pixels, frame durations and layer data. Each generated sheet's metadata must equal the pixel editor key set of REQ-EXP-023.

### TEST-PRD-045 — Undo then redo restores the exact state

- **Verifies:** AC-PRD-040.1
- **Method:** replay. For every authored command class, applies the command, then undoes it and redoes it. The state after redo must equal the state after the first application, and the state after undo must equal the state before the command.

### TEST-PRD-046 — Override composes over generated output by precedence

- **Verifies:** AC-PRD-041.1
- **Method:** integration. For a document with a generator instance and an override layer, the composition must equal the REQ-EDIT-005 fixtures: each overridden entry takes the override value and each other entry takes the generated value.

### TEST-PRD-047 — An edit in each space re-resolves after regeneration

- **Verifies:** AC-PRD-042.1
- **Method:** integration. For each of the five spaces, a fixture edit anchored in that space must re-resolve to the same anchor identity after a regeneration, as the REQ-EDIT-011 fixtures state.

### TEST-PRD-048 — Survival rule holds across the listed changes

- **Verifies:** AC-PRD-043.1
- **Method:** integration. A fixture edit whose anchor still exists must keep its value under regeneration, animation, deformation and art-direction changes. After an art-direction change, every override payload must be byte-identical to its earlier bytes (REQ-EDIT-018).

### TEST-PRD-049 — No payload is dropped without an explicit resolution

- **Verifies:** AC-PRD-044.1
- **Method:** integration. A fixture whose anchor disappears must produce a conflict record, and its override payload must remain present in the document until an explicit resolution command is applied, as the REQ-EDIT-014 fixtures state.

### TEST-PRD-050 — Destructive bake then undo restores the document

- **Verifies:** AC-PRD-045.1
- **Method:** replay. Applies a destructive raster bake fixture and then undoes it; the document must equal the pre-bake document. Applying the bake without an explicit flag must be refused.

### TEST-PRD-051 — Derived dependency sets are exact and bakes preserve output

- **Verifies:** AC-PRD-046.1
- **Method:** property. The derived dependency set of each EDIT fixture must equal its exact input set. The output of each bake must equal the pre-bake composition on every sampled entry.

### TEST-PRD-052 — A generated quadruped carries every element with defined poses

- **Verifies:** AC-PRD-047.1
- **Method:** integration. The generated quadruped fixture must contain every listed element, with rest and bind poses both defined and distinct, and must pass the rigging validation of REQ-RIG-072 with zero issues.

### TEST-PRD-053 — Fictional plans with varied limb counts build valid skeletons

- **Verifies:** AC-PRD-048.1
- **Method:** integration. Each worked fictional plan of REQ-GRM-112 must build a skeleton that passes the REQ-RIG-041 validation. Each rejected plan must fail with the code stated by REQ-GRM-113.

### TEST-PRD-054 — Reference consumer reproduces the pose from metadata

- **Verifies:** AC-PRD-049.1
- **Method:** conformance. For each creature fixture, the reference consumer applies the exported skeleton, joint-limit and skinning metadata to a sampled pose. The pose and the skinned vertex positions must equal those stated by REQ-EXP-052 exactly.

### TEST-PRD-055 — Two-bone IK and skinning meet their criteria

- **Verifies:** AC-PRD-050.1, AC-PRD-050.2
- **Method:** numerical. For AC-PRD-050.1, run every two-bone fixture with `|l1 - l2| < d < l1 + l2`, a `JointLimit::Free` root joint and weight 1, and check that the end effector of the evaluation is within 1e-9 m of the target and that `reached` is true; the test fails on any violation. For AC-PRD-050.2, run every skinning fixture and compare each vertex's linear blend skinning result with the palette evaluation of AC-RIG-030.1 and AC-RIG-030.2 bit for bit.

### TEST-PRD-056 — Each body kind compiles to its fixed entity set

- **Verifies:** AC-PRD-051.1
- **Method:** unit. Each body kind fixture must compile to exactly the entity set of REQ-PHY-004, and each listed element must pass its PHY validation for the accepted fixture and fail with the stated code for the rejected fixture. For `BeamChain`, `n` particles must give `n - 1` `Distance` constraints, `max(0, n - 2)` `Bending` constraints and one `Anchor` when the root is `Pinned`. For `ParticleChain`, `n` particles must give `n - 1` `Distance` constraints and one `Anchor` when the root is `Pinned`, and `max(0, n - 2)` `Bending` constraints when `bending_compliance` is `Some` or none when it is `None`, as AC-PHY-066.1 states (REQ-PHY-066).

### TEST-PRD-057 — Each phenomenon replays bit-identically from its step count

- **Verifies:** AC-PRD-052.1
- **Method:** replay. For each phenomenon fixture, the scenario run for its stated step count must reproduce its recorded trajectory bit for bit, and the stated physical response (bending, recovery, break or displacement) must occur.

### TEST-PRD-058 — Fixed-step results are bit-identical across targets

- **Verifies:** AC-PRD-053.1
- **Method:** conformance. For each physics fixture, the state after the fixed step count at the stated step rate must be bit-identical on native x86-64, native aarch64 and wasm32.

### TEST-PRD-059 — Sandbox actions and reset restore the initial state

- **Verifies:** AC-PRD-054.1
- **Method:** integration. The sandbox fixture applies one impulse, moves one collider and attaches one point. After the reset command, the state hash must equal the initial state hash stated by REQ-PHY-057.

### TEST-PRD-060 — Recordings replay to identical hashes and result kinds stay distinct

- **Verifies:** AC-PRD-055.1
- **Method:** replay. Each recording must replay to the state hash stored in it. No command may accept a preview result where a baked or exportable result is required (REQ-PHY-038); a fixture that passes one must fail.

### TEST-PRD-061 — Each kind is a channel with exactly one driver

- **Verifies:** AC-PRD-056.1
- **Method:** unit. Each animation kind fixture must be expressed as channels. Each channel must have exactly one driver (REQ-ANI-003), and the blend pipeline of REQ-ANI-026 must evaluate the fixture in its fixed five-class order.

### TEST-PRD-062 — Conflict winner follows class then index

- **Verifies:** AC-PRD-057.1
- **Method:** exhaustive. For each conflicting channel fixture, the winning channel must equal the class-then-index rule of REQ-ANI-031, and the blended values must equal the override and additive formulas of REQ-ANI-027 and REQ-ANI-028 exactly.

### TEST-PRD-063 — Loop modes and retarget mapping match their tables

- **Verifies:** AC-PRD-058.1
- **Method:** exhaustive. Loop fixtures for Once, Loop and PingPong must match the mapping of REQ-ANI-011 at every sampled time. Retarget fixtures must map every target by the REQ-ANI-049 rule exactly.

### TEST-PRD-064 — Each machine chooses one transition and consumes each trigger once

- **Verifies:** AC-PRD-059.1
- **Method:** property. For each machine fixture, the transition chosen at each tick must be the single transition that REQ-ANI-036 selects. Each trigger must be consumed exactly once, as REQ-ANI-038 states.

### TEST-PRD-065 — Exported clip samples equal evaluated samples

- **Verifies:** AC-PRD-060.1
- **Method:** replay. Repeated evaluation of each animation at the same time must yield identical output. The exported clip samples must equal the evaluated samples at every exported time, as REQ-EXP-045 states.

### TEST-PRD-066 — Fractional placements validate

- **Verifies:** AC-PRD-061.1
- **Method:** unit. A scene fixture that places an asset at a fractional world position must validate under REQ-ENV-006. The same placement at an out-of-extent position must be rejected by REQ-ENV-002.

### TEST-PRD-067 — Scatter is deterministic per tile and water is consistent

- **Verifies:** AC-PRD-062.1
- **Method:** replay. A scatter fixture with a fixed seed must produce identical instance sets per tile on repeated runs. The water-level consistency rule of REQ-ENV-103 must hold for every water fixture.

### TEST-PRD-068 — Parallax offsets are whole pixels and region colliders are exact

- **Verifies:** AC-PRD-063.1
- **Method:** unit. Every parallax offset in the fixtures must be a whole number of pixels (REQ-ENV-087). A collider query over a region must return exactly the set stated by REQ-ENV-079.

### TEST-PRD-069 — Instancing and culling equal their brute-force references

- **Verifies:** AC-PRD-064.1
- **Method:** property. The instanced draw set of a forest fixture must equal the non-instanced draw set. The visible set from the spatial index must equal the brute-force visible set for every sampled camera.

### TEST-PRD-070 — Partitions with any depth export in the stated order

- **Verifies:** AC-PRD-065.1
- **Method:** golden-image. Partitions of depth 1 through N of an arbitrary-depth fixture must export layers in the composition order of REQ-ENV-089, and each exported layer must match its golden image exactly.

### TEST-PRD-071 — Neighbours are unchanged by a single object edit

- **Verifies:** AC-PRD-066.1
- **Method:** integration. After an override on one generated object, every neighbouring instance must be byte-identical to its pre-edit value, as REQ-ENV-063 states.

### TEST-PRD-072 — Environment budgets are met on the reference forest

- **Verifies:** AC-PRD-067.1
- **Method:** perf-regression. On the reference forest workload, the scatter-tile, one-object-edit and visible-set latencies of REQ-ENV-120 to REQ-ENV-122 must each pass their budget verdict in the PERF harness.

### TEST-PRD-073 — Dark default theme and flat chrome hold in the mockups

- **Verifies:** AC-PRD-068.1
- **Method:** snapshot. The mockup fixture of each workspace must render with the dark default theme of REQ-DS-010 and flat chrome of REQ-DS-008. Its chrome colours must equal the design-system token values exactly.

### TEST-PRD-074 — Each shell element has a requirement and its interaction test

- **Verifies:** AC-PRD-069.1
- **Method:** ui-interaction. Each element named in REQ-PRD-069 must be realised by a listed shell requirement. The ui-interaction suite must pass the modal stack (REQ-UI-070), notifications (REQ-UI-080) and the command palette (REQ-UI-060).

### TEST-PRD-075 — Each dock operation yields the stated tree and focus

- **Verifies:** AC-PRD-070.1
- **Method:** ui-interaction. For each docking fixture, the resulting dock tree must equal the stated tree, focus must move to the pane that REQ-UI-090 names, and undoing the operation must restore the prior tree.

### TEST-PRD-076 — Each menu row maps to one canonical command

- **Verifies:** AC-PRD-071.1
- **Method:** ui-interaction. Every row of the menu registry must map to exactly one canonical command or shell action. Every top-level menu named in REQ-PRD-071 must be present, and REQ-VER-015 must pass for each menu surface.

### TEST-PRD-077 — Each workspace default arrangement passes at both reference sizes

- **Verifies:** AC-PRD-072.1
- **Method:** ui-interaction. For each of the twelve workspaces, the default layout fixture must pass the layout floors of its workspace requirement at both reference sizes. A customized layout exported and imported under REQ-UI-055 must equal the original.

### TEST-PRD-078 — Each named panel has a requirement and a fixture

- **Verifies:** AC-PRD-073.1
- **Method:** ui-interaction. Each panel named in REQ-PRD-073 must have at least one listed panel requirement. The suite must pass one fixture per panel that checks its data source and its empty, loading and error states.

### TEST-PRD-079 — Selection changes propagate per the mirror rules

- **Verifies:** AC-PRD-074.1
- **Method:** ui-interaction. For each panel with a selection mirror, a selection change made in the viewport or another panel must update the panel, in one selection command, to the state its mirror requirement states.

### TEST-PRD-080 — Display zoom levels and fixtures match their ranges

- **Verifies:** AC-PRD-075.1
- **Method:** ui-interaction. Display zoom must accept exactly the range 0.0625 to 64.0 inclusive, the pixel-perfect levels must be the integers 1 to 64 (REQ-REN-051, REQ-UI-501), and each viewport fixture listed in REQ-UI-500 to REQ-UI-518 must pass its verdict.

### TEST-PRD-081 — Each input modality maps as specified

- **Verifies:** AC-PRD-076.1
- **Method:** ui-interaction. Each input fixture for mouse, keyboard, stylus, trackpad and touch must produce the command stated by REQ-UI-550 to REQ-UI-554. Escape must cancel every drag lifecycle (REQ-UI-556), and keyboard drag must equal pointer drag (REQ-UI-559).

### TEST-PRD-082 — Every token resolves from the single source

- **Verifies:** AC-PRD-077.1
- **Method:** snapshot. Every design token used by a component must resolve from the single token source of REQ-DS-001 to the value stated in its requirement. The snapshot of each theme must match its golden token table exactly.

### TEST-PRD-083 — Chrome has no gradient, shadow or transition

- **Verifies:** AC-PRD-078.1
- **Method:** snapshot. The chrome style builder must emit no gradient, decorative shadow or transition for any chrome element in the snapshot fixtures. Accent colour must appear only where REQ-DS-015 lists it.

### TEST-PRD-084 — Every workspace has an annotated 1920 by 1080 mockup

- **Verifies:** AC-PRD-079.1
- **Method:** static-analysis. Lists the twelve workspaces of `frontend/workspaces/` and fails unless each has one mockup file at 1920 by 1080 with callouts (REQ-UI-780). Every panel named in REQ-PRD-073 must have an acceptance criterion row in its requirement file.

### TEST-PRD-085 — Every UI surface sends a canonical command and changes no state directly

- **Verifies:** AC-PRD-080.1
- **Method:** ui-interaction. For every UI surface, REQ-VER-015 must pass: the surface emits exactly its mapped canonical command, and no state field changes without that command.

### TEST-PRD-086 — Every function is keyboard operable and focus is visible

- **Verifies:** AC-PRD-081.1
- **Method:** ui-interaction. Each function in the command registry must be reachable by keyboard alone in the ui-interaction fixtures. The focus indicator on every focusable control must meet the contrast stated by REQ-DS-013.

### TEST-PRD-087 — Layout floors hold and window behaviour follows the host

- **Verifies:** AC-PRD-082.1
- **Method:** ui-interaction. The workspace layout floors must hold at every breakpoint in the layout fixtures. Window close and fullscreen transitions on each host must follow REQ-UI-010, REQ-UI-040 and REQ-PLAT-013.
