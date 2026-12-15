# Product-level test entries, part 3 (criteria AC-PRD-083 to AC-PRD-124)

Owner: PRD. Ruling R12.2: a product criterion is verified by a TEST-PRD that runs the conformance check
its criterion names. Each entry verifies one acceptance criterion. Part 1 is
[tests-prd-foundations.md](tests-prd-foundations.md), part 2 is [tests-prd-features.md](tests-prd-features.md).
The runner tests of the same criteria kept by VER are in [verification/tests-prd-surfaces.md](../verification/tests-prd-surfaces.md).

## Surfaces, export, security, persistence, performance and verification

### TEST-PRD-089 — Every command is reachable from the CLI and MCP

- **Verifies:** AC-PRD-084.1
- **Method:** mcp-contract. Checks that every command in the command registry is reachable from the CLI (REQ-AUTO-001) and as an MCP tool (REQ-MCP-016), and that the generated command suite of REQ-VER-014 passes for each command.

### TEST-PRD-090 — Each domain has at least one generated tool with the stated name

- **Verifies:** AC-PRD-085.1
- **Method:** mcp-contract. Each domain listed in REQ-PRD-085 must have at least one generated MCP tool. Each tool name must equal its command identifier with dots replaced by underscores (REQ-MCP-012).

### TEST-PRD-091 — Single-pixel and semantic calls succeed and match in-process results

- **Verifies:** AC-PRD-086.1
- **Method:** mcp-contract. A single-pixel stroke tool call and a semantic generation tool call must both succeed through MCP, and each result must equal the result of the same command made in-process.

### TEST-PRD-092 — Generated schemas equal payload types and lists are deterministic

- **Verifies:** AC-PRD-087.1
- **Method:** mcp-contract. Each generated input schema must equal the payload type of its command (REQ-MCP-013). Each tool must list its error codes. Two consecutive tool and resource list requests must return identical pages.

### TEST-PRD-093 — Failing batch reports its prefix; atomic transaction applies nothing

- **Verifies:** AC-PRD-088.1
- **Method:** mcp-contract. A batch with an injected failing command must report the applied prefix and the failing index (REQ-AUTO-015). An atomic transaction with an injected failure must leave the document unchanged.

### TEST-PRD-094 — Stale preconditions conflict and leave the branch unchanged

- **Verifies:** AC-PRD-089.1
- **Method:** mcp-contract. Two agent sessions write with one stale precondition. The second must receive a conflict from the optimistic precondition of REQ-MCP-028, its branch head must be unchanged under the promotion rule of REQ-MCP-026, and every agent call must appear exactly once in the audit record (REQ-MCP-025).

### TEST-PRD-095 — A preview returns the canonical render

- **Verifies:** AC-PRD-090.1
- **Method:** mcp-contract. A preview request must return image content whose pixels equal the canonical render of the same request. A revision comparison must return the bounded, paginated diff that REQ-MCP-021 states.

### TEST-PRD-096 — Headless renders equal native canonical renders

- **Verifies:** AC-PRD-091.1
- **Method:** conformance. The headless binary runs a batch on a machine with no display. Each rendered output's bytes must equal the native canonical render bytes for the same request (REQ-AUTO-009).

### TEST-PRD-097 — Foreign origins and missing tokens are refused and browser spawns nothing

- **Verifies:** AC-PRD-092.1
- **Method:** mcp-contract. A request from a foreign origin, and a request without a token, must each be refused under REQ-MCP-031 and REQ-MCP-032. The browser build must start no child process in the REQ-PLAT-016 conformance run.

### TEST-PRD-098 — Every threat maps to a mitigation and the audit chain verifies

- **Verifies:** AC-PRD-093.1
- **Method:** conformance. Every threat in the threat model must map to a mitigation requirement or to a recorded accepted risk (REQ-SEC-032). An audit chain with one altered record must fail verification under REQ-SEC-027.

### TEST-PRD-099 — Equal request hashes give byte-identical packages

- **Verifies:** AC-PRD-094.1
- **Method:** conformance. Two compile runs of the same request hash must produce byte-identical packages on native and on wasm32. A compile that fails must leave no partial package on disk.

### TEST-PRD-100 — Each export matches its golden output exactly

- **Verifies:** AC-PRD-095.1
- **Method:** golden-image. Each export golden fixture must decode to exactly the pixels, depth values, normals, masks, palette bytes or metadata that its stated export requirement defines.

### TEST-PRD-101 — Skinning sums to one and native packages round-trip

- **Verifies:** AC-PRD-096.1
- **Method:** round-trip. Skinning weights in each export must sum to one within the rule of REQ-EXP-043. A native package written and read back must reproduce every entity and digest exactly (REQ-EXP-037).

### TEST-PRD-102 — Manifests declare units and colour space and consumers refuse undeclared units

- **Verifies:** AC-PRD-097.1
- **Method:** conformance. Every export manifest must declare its units and colour space. The reference consumer must refuse a manifest with an undeclared unit, as REQ-EXP-032 states.

### TEST-PRD-103 — Reference consumer reconstructs and plays every golden asset

- **Verifies:** AC-PRD-098.1
- **Method:** conformance. The reference consumer must reconstruct each golden sprite exactly (REQ-EXP-050), draw depth-ordered layers in the stated order (REQ-EXP-051), and play each exported clip with the stated samples (REQ-EXP-053).

### TEST-PRD-104 — The reference consumer reads the golden corpus without the application

- **Verifies:** AC-PRD-099.1
- **Method:** conformance. Builds the reference consumer with no dependency on any application crate, reads the golden corpus of REQ-EXP-061 and fails on any difference from the reference outputs. The native package conformance reader of REQ-EXP-062 must accept every package.

### TEST-PRD-105 — Every revision replays to its stored hash and foreign versions are refused

- **Verifies:** AC-PRD-100.1
- **Method:** replay. Every stored revision in the replay fixture set must replay from its own pre-state to the stored result hash. A project store whose version is greater than the reader's maximum must be refused with `err:store.unsupported_format` (REQ-PER-094). An object whose header is newer than `CURRENT_SCHEMA` must be refused with `err:validate.schema_too_new` (REQ-DATA-026). Both refusals must write nothing.

### TEST-PRD-106 — Undo, redo and checkpoint restore recover exact states

- **Verifies:** AC-PRD-101.1
- **Method:** replay. For each fixture history, undo and redo must restore states equal to the recorded states. Restoring a checkpoint must yield the revision it names, and a multi-command transaction must be undone by one undo step (REQ-PER-101).

### TEST-PRD-107 — Overlapping edits report every conflict

- **Verifies:** AC-PRD-102.1
- **Method:** property. For each merge fixture with overlapping edits, every rule violation must be reported as a conflict under REQ-PER-082. The merged output must contain no value chosen silently for a conflicting entry.

### TEST-PRD-108 — Crash injection recovers exactly the last committed batch

- **Verifies:** AC-PRD-103.1
- **Method:** integration. Injects a crash at each point of the write sequence. Recovery must open a state equal to the last committed batch and to no later batch. In every fixture, autosave must leave the saved heads unchanged.

### TEST-PRD-109 — Migration fixtures reproduce expected objects

- **Verifies:** AC-PRD-104.1
- **Method:** unit. For each prior schema version fixture, the migration must produce the expected current objects exactly. Derived artifacts must never change heads or content (REQ-PER-093).

### TEST-PRD-110 — Directory and pack forms are equivalent

- **Verifies:** AC-PRD-105.1
- **Method:** conformance. A project written in directory form and in pack form must open to equal documents. Browser writes must meet the durability level stated by REQ-PER-021.

### TEST-PRD-111 — Each budget verdict is absolute on its reference class

- **Verifies:** AC-PRD-106.1
- **Method:** perf-regression. Each budget must be measured by the harness on its reference class with a matching manifest (REQ-PERF-004). Its verdict must be the absolute comparison against the budget stated in its requirement.

### TEST-PRD-112 — Each budget has a measured verdict on its reference class

- **Verifies:** AC-PRD-107.1
- **Method:** perf-regression. Each budget must have a verdict from the harness on its reference class, computed under REQ-PERF-061, and the run must be recorded with its manifest.

### TEST-PRD-113 — Edits copy only changed payloads and indexed queries match brute force

- **Verifies:** AC-PRD-108.1
- **Method:** property. An edit must copy only the payloads and map paths that it changes (REQ-PERF-040). Each indexed query answer must equal the brute-force answer on every fixture.

### TEST-PRD-114 — Each adopted budget has a recorded measured run

- **Verifies:** AC-PRD-109.1
- **Method:** static-analysis. Checks that every performance requirement names its reference class and workload (REQ-PERF-001 to REQ-PERF-003). Reads `traceability/registry.json` and fails unless every budget marked adopted has a run identifier and a manifest reference recorded by the harness (REQ-PERF-030). A budget marked adopted without both fails.

### TEST-PRD-115 — Every test kind has one tool and one placement

- **Verifies:** AC-PRD-110.1
- **Method:** static-analysis. Checks that each verification method named in the identifier rules has one tool and one placement in the verification specification, and that each test kind of brief section 19 is assigned to at least one of those methods.

### TEST-PRD-116 — Core coverage and mutation thresholds are enforced

- **Verifies:** AC-PRD-111.1
- **Method:** conformance. Every core crate must meet the line and branch thresholds of REQ-VER-018. The mutation run of REQ-VER-019 must report no more survivors than the requirement allows, and its result must be recorded per stack.

### TEST-PRD-117 — Every acceptance criterion has a valid class

- **Verifies:** AC-PRD-112.1
- **Method:** static-analysis. Every acceptance criterion in the registry must have class `exact`, `approximate` or `subjective`. The validator must report no requirement whose only criteria are subjective.

### TEST-PRD-120 — Each subsystem index has the twenty sections in order

- **Verifies:** AC-PRD-115.1
- **Method:** static-analysis. Each subsystem `index.md` must contain the twenty section headings in the stated order. Each section that does not apply must contain exactly one sentence giving the reason.

### TEST-PRD-121 — Every work package cites its requirements and its completion gate

- **Verifies:** AC-PRD-116.1
- **Method:** static-analysis. Every work package must have a `Requirements` field, and each requirement reference in it must include every AC identifier of that requirement, as AC-IMPL-001.1 enforces. Every completion gate must name a TEST identifier defined in the registry.

### TEST-PRD-122 — Every deficiency entry carries its review fields

- **Verifies:** AC-PRD-117.1
- **Method:** static-analysis. Every deficiency entry in the registry must have the fields stated in the identifier rules. Every entry that is not open must have a `reviewed_by` label different from its `resolved_by` label.

### TEST-PRD-123 — Completion is reported with every remaining blocker

- **Verifies:** AC-PRD-118.1
- **Method:** static-analysis. The specification status report must list every open critical or high deficiency. The report may state the specification complete only when that list is empty and every row of the coverage table in `product.md` maps to at least one requirement.

### TEST-PRD-124 — The creature synthesis scenario passes end to end, with a refused parent cycle

- **Verifies:** AC-PRD-119.1
- **Method:** conformance. Runs the creature synthesis scenario as one end-to-end acceptance test. Every step must complete with its stated expected result, and each step's command must be one listed in the command registry. A skeleton given a parent cycle must be refused with `err:rig.invalid_skeleton` and `details.rule = "parent_cycle"` (REQ-RIG-072, rule V03), and the anatomy and the reconciled modifications must be unchanged.

### TEST-PRD-125 — The vegetation scenario passes end to end, with a refused wind parameter

- **Verifies:** AC-PRD-120.1
- **Method:** conformance. Runs the interactive vegetation scenario as one end-to-end acceptance test. Every step must complete with its stated expected result, and the replayed physical response must match its recording. A wind parameter outside its stated range must be refused with `err:physics.invalid_parameter` and a `path` naming the field, and the physical state must be unchanged.

### TEST-PRD-126 — The environment scenario passes end to end, with a refused export target

- **Verifies:** AC-PRD-121.1
- **Method:** conformance. Runs the environment synthesis scenario as one end-to-end acceptance test. Every step must complete with its stated expected result, and the art-direction change must leave every override payload unchanged (REQ-EDIT-018). An export target naming an object removed from the scene must be refused with `err:export.source_not_found`, and no output may be written for that target.

### TEST-PRD-127 — The pixel art scenario passes end to end, with a refused oversized sheet

- **Verifies:** AC-PRD-122.1
- **Method:** conformance. Runs the traditional pixel art scenario as one end-to-end acceptance test. Every step must complete with its stated expected result, every palette operation must yield the indices stated by REQ-RAS-021, and the exported sheet must equal the golden sheet exactly. A sheet whose packing cannot fit within the stated maximum side must be refused with `err:export.atlas_overflow`, carrying `max_side` and `required_area`, and no sheet may be written.

### TEST-PRD-128 — The autonomous MCP scenario passes through MCP alone

- **Verifies:** AC-PRD-123.1
- **Method:** mcp-contract. Runs the autonomous MCP scenario as one end-to-end test through the MCP server alone. Each step's result must equal the in-process result of the same command (REQ-AUTO-002). A promotion with a stale expected head must be refused with `err:branch.head_moved` carrying `expected` and `actual`, with the target branch head unchanged. A tool call whose capability is not granted must be refused with `err:permission.denied`. The stale document precondition case is not exercised here.

### TEST-PRD-129 — Native and browser results agree for the scenario

- **Verifies:** AC-PRD-124.1
- **Method:** conformance. Each step of the cross-platform scenario must produce equal domain state hashes, equal serialized documents and equal history on native and on browser. Export packages must be byte-identical across the two targets. The canonical render bytes (REQ-REN-012) of every scenario view must be equal on native and wasm32, with no tolerance applied. A project store whose version is greater than the reader's maximum must be refused with `err:store.unsupported_format` (REQ-PER-094), and a project containing an object whose header is newer than `CURRENT_SCHEMA` must be refused with `err:validate.schema_too_new` (REQ-DATA-026). Each refusal must carry the same code on both targets.
