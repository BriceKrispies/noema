# Tests of the product-level acceptance criteria, part two

Owner: VER. Subsystem index: [index.md](index.md). Continues [tests-prd.md](tests-prd.md) (same rules, ruling R12.2): the
runner tests of the product criteria `AC-PRD-*` for automation, MCP, security, export, frontend, performance, registry and scenario
requirements. Each test runs the check that the criterion's own `Criterion` field states and fails when the stated equality, count or
refusal does not hold.

## 1. Automation, MCP and security criteria

### TEST-VER-114 — Command reachability and tool naming

- **Verifies:** AC-PRD-084.1, AC-PRD-085.1
- **Method:** mcp-contract. For every command of the registry requires a CLI form (REQ-AUTO-001) and an MCP tool (REQ-MCP-016) and a pass of the generated command suite of REQ-VER-014; requires each domain listed in REQ-PRD-085 to have at least one tool and each tool name to equal its command identifier with dots replaced by underscores (REQ-MCP-012); a command with no tool fails.

### TEST-VER-115 — MCP results equal in-process results, schemas and list determinism

- **Verifies:** AC-PRD-086.1, AC-PRD-087.1, AC-PRD-090.1
- **Method:** mcp-contract. Calls a single-pixel stroke tool and a semantic generation tool through MCP and compares each result with the same command run in-process; compares each generated input schema with the payload type (REQ-MCP-013), checks each tool lists its error codes, and requests the tool and resource lists twice and compares the pages; requests a preview and compares its pixels with the canonical render of the same request and checks the revision comparison page is bounded and paginated as REQ-MCP-021 states.

### TEST-VER-116 — Batches, transactions, stale preconditions and audit

- **Verifies:** AC-PRD-088.1, AC-PRD-089.1
- **Method:** mcp-contract. Runs a batch with one injected failing command and requires the applied prefix and failing index of REQ-AUTO-015, and an atomic transaction with an injected failure and requires an unchanged document; runs two sessions writing with one stale precondition and requires a conflict error for the second (REQ-MCP-028), an unchanged branch head (REQ-MCP-026) and exactly one audit record per agent call (REQ-MCP-025).

### TEST-VER-117 — Headless renders, origin and token refusal, no browser spawn

- **Verifies:** AC-PRD-091.1, AC-PRD-092.1
- **Method:** conformance, mcp-contract. Runs the headless binary on a machine with no display and compares each output's bytes with the native canonical render for the same request (REQ-AUTO-009); sends a request from a foreign origin and a request without a token and requires the refusals of REQ-MCP-031 and REQ-MCP-032; runs the REQ-PLAT-016 conformance run on the browser build and requires zero child processes started.

### TEST-VER-118 — Threat model mapping and audit chain verification

- **Verifies:** AC-PRD-093.1
- **Method:** conformance. Maps every threat of the threat model to a mitigation requirement or a recorded accepted risk (REQ-SEC-032) and fails on an unmapped threat; alters one record of an audit chain and requires verification to fail under REQ-SEC-027.

## 2. Export criteria

### TEST-VER-119 — Package determinism, golden exports, manifests and skinning sums

- **Verifies:** AC-PRD-094.1, AC-PRD-095.1, AC-PRD-096.1, AC-PRD-097.1
- **Method:** conformance, golden-image, round-trip. Compiles one request hash twice on native and wasm32 and compares package bytes, and requires a failing compile to leave no partial package; decodes each export golden and compares pixels, depth values, normals, masks, palette bytes or metadata exactly; checks skinning weights sum to one within REQ-EXP-043 and a native package written and read back reproduces every entity and digest (REQ-EXP-037); checks every manifest declares units and colour space and the reference consumer refuses an undeclared unit (REQ-EXP-032).

### TEST-VER-120 — Reference consumer without the application

- **Verifies:** AC-PRD-098.1, AC-PRD-099.1
- **Method:** conformance. Builds the reference consumer with no dependency on an application crate, reconstructs each golden sprite exactly (REQ-EXP-050), draws depth-ordered layers in the stated order (REQ-EXP-051), plays each clip with the stated samples (REQ-EXP-053), reads the golden corpus of REQ-EXP-061 with zero differences and requires the native package conformance reader (REQ-EXP-062) to accept every package; a build with an application crate in its dependency list fails.

## 3. Frontend criteria

### TEST-VER-121 — Mockup chrome, design tokens and flat chrome

- **Verifies:** AC-PRD-068.1, AC-PRD-077.1, AC-PRD-078.1
- **Method:** snapshot. Renders the mockup fixture of each workspace with the dark default theme of REQ-DS-010 and flat chrome of REQ-DS-008 and compares chrome colours with the design-system token values exactly; resolves every token used by a component from the single source of REQ-DS-001 and compares each theme's snapshot with its golden token table; requires the chrome style builder to emit no gradient, decorative shadow or transition in the snapshot fixtures and accent colour only where REQ-DS-015 lists it.

### TEST-VER-122 — Shell elements, docking, menus, workspaces and panels

- **Verifies:** AC-PRD-069.1, AC-PRD-070.1, AC-PRD-071.1, AC-PRD-072.1, AC-PRD-073.1, AC-PRD-074.1
- **Method:** ui-interaction. Runs the modal stack (REQ-UI-070), notification (REQ-UI-080) and command palette (REQ-UI-060) suites; each docking fixture must yield the stated tree, move focus to the pane of REQ-UI-090 and undo to the prior tree; each menu registry row must map to exactly one canonical command or shell action and each named top-level menu must exist, with REQ-VER-015 passing on each menu surface; each of the twelve workspaces must meet its layout floors at both reference sizes and a layout exported and imported under REQ-UI-055 must equal the original; each named panel must pass one fixture on data source and empty, loading and error states; each selection mirror must reach its stated state in one selection command.

### TEST-VER-123 — Viewport zoom, input modalities, canonical commands, keyboard access and window behaviour

- **Verifies:** AC-PRD-075.1, AC-PRD-076.1, AC-PRD-080.1, AC-PRD-081.1, AC-PRD-082.1
- **Method:** ui-interaction. Requires display zoom to accept exactly 0.0625 to 64.0 inclusive and pixel-perfect levels 1 to 64 (REQ-REN-051, REQ-UI-501) and every viewport fixture of REQ-UI-500 to REQ-UI-518 to pass; requires each mouse, keyboard, stylus, trackpad and touch fixture to give the command of REQ-UI-550 to REQ-UI-554, Escape to cancel every drag lifecycle (REQ-UI-556) and keyboard drag to equal pointer drag (REQ-UI-559); requires every surface to emit exactly its mapped canonical command and no state field to change without it (REQ-VER-015); reaches each registry command by keyboard alone and measures the focus indicator contrast of REQ-DS-013 on every focusable control; checks layout floors at every breakpoint and window close and fullscreen behaviour per host (REQ-UI-010, REQ-UI-040, REQ-PLAT-013).

## 4. Performance, coverage and registry criteria

### TEST-VER-124 — Budget verdicts and recorded runs

- **Verifies:** AC-PRD-106.1, AC-PRD-107.1, AC-PRD-109.1
- **Method:** perf-regression, static-analysis. Measures each budget on its reference class with a matching manifest (REQ-PERF-004) and requires the verdict to be the absolute comparison with the stated budget, computed under REQ-PERF-061 and recorded with its manifest; reads `traceability/registry.json` and fails for every budget marked adopted that lacks a run identifier or a manifest reference (REQ-PERF-030), seeded by removing one.

### TEST-VER-125 — Payload copying and indexed queries

- **Verifies:** AC-PRD-108.1
- **Method:** property. Counts the payloads and map paths copied by generated edits and requires only the changed ones (REQ-PERF-040), and compares each indexed query answer with the brute-force answer on every fixture; one extra copy or one differing answer fails.

### TEST-VER-126 — Core coverage and mutation thresholds are enforced

- **Verifies:** AC-PRD-111.1
- **Method:** conformance. Runs the coverage and mutation runs of REQ-VER-018 and REQ-VER-019 on the stack and requires every core crate to meet the line and branch thresholds, the survivor count to be within the allowance and the result to be recorded per stack; a crate below a threshold fails the run.

## 5. Plan, deficiency, status and scenario criteria

### TEST-VER-127 — Work packages cite requirements and completion gates name tests

- **Verifies:** AC-PRD-116.1
- **Method:** static-analysis. Reads `implementation/`: fails when a work package has no `Requirements` field, when a requirement named there has no acceptance criterion, when a completion gate names a `TEST-` identifier that has no heading in the registry, or when the dependency graph document is absent; the same checks run on the eight fixtures of validator-fixtures.md section 6, each failing at its seeded line.

### TEST-VER-128 — Deficiency entries carry their review fields

- **Verifies:** AC-PRD-117.1, AC-PRD-118.1
- **Method:** static-analysis. Loads every file of `reviews/deficiencies/` and `reviews/resolutions/` and fails on an entry that lacks one of the fields of identifiers.md section 7 and on a non-open entry whose `reviewed_by` is empty or equals its `resolved_by`; generates the status report and fails when its list of open critical and high deficiencies differs from the registry's, when it states the specification complete while that list is not empty, or when a row of the coverage table in `product.md` maps to no requirement. Seeded entries (one without `reviewed_by`, one with equal labels) fail.

### TEST-VER-129 — Scenario acceptance tests with their failure paths

- **Verifies:** AC-PRD-119.1, AC-PRD-120.1, AC-PRD-121.1, AC-PRD-122.1
- **Method:** conformance. Runs each scenario (creature synthesis, interactive vegetation, environment synthesis, traditional pixel art) as one end-to-end test: every step completes with its stated expected result and its command is in the registry; scenario-specific checks hold (the replayed physical response equals the recording, override payloads unchanged after the art-direction change, palette indices of REQ-RAS-021 and the golden sheet exactly). Each failure path is run and must give exactly the stated outcome: a parent cycle gives `err:rig.invalid_skeleton` with `details.rule = "parent_cycle"` and unchanged anatomy, an out-of-range wind parameter gives `err:physics.invalid_parameter` with a `path` and unchanged state, a removed export source gives `err:export.source_not_found` and no output, an oversize packing gives `err:export.atlas_overflow` carrying `max_side` and `required_area` and no sheet.

### TEST-VER-130 — MCP-only scenario and cross-platform scenario

- **Verifies:** AC-PRD-123.1, AC-PRD-124.1
- **Method:** mcp-contract, conformance. Runs the autonomous scenario through the MCP server alone and compares every step's result with the in-process result of the same command (REQ-AUTO-002); a promotion with a stale expected head must give `err:branch.head_moved` with `expected` and `actual` and an unchanged target head, and an ungranted capability must give `err:permission.denied`. Runs the cross-platform scenario on native and browser and requires equal state hashes, serialized documents, history, byte-identical export packages and canonical render bytes (REQ-REN-012) for every view with no tolerance, and the same code on both targets for `err:store.unsupported_format` and `err:validate.schema_too_new`.

## 6. Transition, surface-equality and validator criteria

### TEST-VER-131 — The transition is total and an Err leaves the state unchanged

- **Verifies:** AC-PRD-005.1
- **Method:** fuzz. Runs the targets `fuzz_command_json` and `fuzz_transaction_sequence` of fuzzing.md section 2 on their seed corpora and, in the heavy tier, for their campaign time; for every input the state-equality oracle of fuzzing.md section 5 holds: the result is `Ok` or a typed `CommandError` and never a panic, and for every `Err` the canonical encoding of the input `AppState` is byte-equal to its encoding before the call. A seeded transition that mutates the state before returning `Err` makes the oracle fail.

### TEST-VER-132 — One command gives one result on every surface

- **Verifies:** AC-PRD-083.1
- **Method:** mcp-contract. For each command of the fixture set of command-conformance.md section 1, runs its success fixture through the in-process call, through the MCP tool and through the CLI form, and requires the three structured results to be equal in canonical encoding (REQ-AUTO-002, REQ-AUTO-007); a command whose result differs on one surface is reported by name, and a command with no surface form fails.

### TEST-VER-133 — The validator exits zero on the complete specification

- **Verifies:** AC-PRD-113.1
- **Method:** static-analysis. Runs `python tools/specval.py --check` on the committed specification tree and requires exit status zero and an empty error list for every file; runs it with `--spec-root tools/fixtures/specval/r3/arch-ac/spec --area ARCH` and requires a non-zero status, so that a validator that always exits zero fails.

### TEST-VER-134 — Each identifier is defined once and registries are regenerated

- **Verifies:** AC-PRD-114.1
- **Method:** static-analysis. Counts, for every identifier of the registry, its defining headings and table rows and requires exactly one; regenerates `traceability/registry.json` and the requirements index into a fresh output directory with the validator and requires them to equal the committed files byte for byte, so that a stale entry or a missing entry fails. A copy of the tree with one heading duplicated and a copy with one registry entry removed each fail.
