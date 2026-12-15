# Ledger WG-6789, branch fw6: review of the formalisation of IMPL-1, MCP-1, PER-1, PERF-1 and PLAT-1

Each section: what was changed, which questions the text answered, what stays open.

## IMPL-1
AC-IMPL-001.1 and 001.2 rewritten with explicit prefixes, list quantifiers (`array.count`, `array.any`) and the exclusion of `WG-` task identifiers. Spec contradiction, gate not changed: AC-IMPL-001.1 requires every `TEST-` whose Verifies names a criterion of a listed requirement to be in the package gate, and only requirements a package lists count; TEST-IMPL-001 step 3 requires "the package whose Requirements field lists REQ-<AREA>-<NNN>" to name the test, which no package can satisfy for PRD and SCN criteria (they are listed nowhere). Recommendation: amend step 3 to apply only when some package lists the requirement (reversible, prose only).

## MCP-1
Changed: inner `all` over non-finite values replaced by `array.all` / `array.has_repeat` (INV-MCP-002, AC-MCP-022.1); AC-MCP-016.1 checked set equality in one direction only, second conjunct added; AC-MCP-025.2, 026.1 (uses `cmd:branch.fast_forward` and `branch.head`/`branch.ff_walk` of its table), 020.1 (`document.object_hash`, `command.error_path` as ARCH uses them) and the lint family (one `mcp.lint` and `mcp.fixture` instead of five helpers). The generic `violations == 0`-style term removed from 55 test blocks; `agent_open`/`agent_close` calls renamed `cmd:agent.open`/`cmd:agent.close`.
Resolved: INV-MCP-001 (first word of Verification gives the form; no sample size gives `universal`). AC-MCP-003.2, 010.1, 011.2, 031.2, 038.2: the statement is the same under both readings (generated cases or hand-written ones); the evidence takes `sampled(gen.X, N)` with N from the text. Reversible.
Open: AC-MCP-001.2 "over 4 cases" names three request kinds. Recommendation: the four are header `2024-11-05`, header `2099-01-01`, header absent, header `2025-11-25` after `initialize`. Reversible (test data).
Noted reading: AC-MCP-049.1 "500 calls that fail at each decode step" taken as 500 in total across the steps.

## PER-1
Reviewed 136 criteria and invariants of persistence (95 formal, 36 test, 5 questions). Changed: AC-PER-061.1 (strengthened, fixed), AC-PER-059.3, 036.1, INV-PER-006, 131.1, 070.2, 025.1, 123.1, 112.1, 052.1, 059.2 (not formal, wrong form or naming, fixed). Questions resolved: AC-PER-059.2 (cmd:document.revert decision table rows 3 and 4), AC-PER-033.1 (BranchNameError::Reserved, revisions-branches.md section 4), AC-PER-056.1 (cmd:project.close table rows 6 to 9), AC-PER-045.2 (WL-OPEN-HIST, AC-PERF-066.1 and 066.2). Open: AC-PER-015.3 (WL-PACK-A or 256 MiB; recommendation WL-PACK-A, reversible). Contradictions: AC-PER-015.3 against AC-PERF-065.1 on pack size; BranchName::new against REQ-PER-033 on reserved names. Open item: AC-PER-001.2 restates a pure function as a tautology. Invented names in formal blocks stay high (552 by the names.py count) because persistence has no defs for the state projections its criteria read.
## PERF-1
Reviewed 146 PERF criteria and invariants. Formal names 245 -> 225 (own metric); claim holes in performance/ 78 -> 67; none left as criterion-is-prose. Weakened: AC-PERF-050.2, 030.1, 054.2. Wrong form: 045.2, 060.1; 11 count/byte criteria moved to `counted` (014.4, 029.4, 051.2, 048.1, 049.1, 049.2, 045.1, 040.3, 031.2, 025.3, 066.2). Hidden prose rewritten: INV-PERF-001, 003, 005, 006, 008; AC-PERF-027.1, 052.2, 060.2, 062.3, 064.1. Questions: 11 of 18 resolved (counted form; INV-PERF-007 from TEST-PERF-032); kept AC-PERF-010.1, 010.3, 016.3, 026.1, 028.3, 046.2, 051.3 (all reversible).
## PLAT-1
- Reviewed 128 AC-PLAT/INV-PLAT criteria (51 formal, 75 test, 2 questions). Defects: 6 weakened, 3 strengthened, about 14 not formal, 2 tautology, 3 wrong form (per-stratum counts), 4 malformed, about 12 naming.
- AC-PLAT-042.3: all seven damage_plan rows is the text ("each of the 7 rows ... 700 cases"); the four named outcomes are examples. No strengthening; per-row `sampled_each`, outcomes wrapped in `Ok`.
- AC-PLAT-021.3 resolved: build-packaging section 8 (a non-canonical manifest is refused with `err:platform.manifest_invalid`, so round-trip identity is for accepted manifests). AC-PLAT-033.2 resolved: native-host section 4.3 table and TEST-PLAT-043 (tilt is the binding's mapped degrees, within [-90, 90]).
- AC-PLAT-035.1 now refuses 17 filters and 17 extensions with `err:platform.value_too_large` (types.md FilePickRequest::validate). AC-PLAT-010.2 length refusal guarded by the dimension rules (types.md ClipboardImage::validate order). AC-PLAT-005.1 and AC-PLAT-033.1 capability rows are conditional on the device, as the text.
- Test blocks: 043.3, 045.1, 052.1, 036.2 corrected.
- Open: AC-PLAT-039.1 fixture library 1.2 vs `embed.abi_minor` 1.0; AC-PLAT-046.1 MANIFEST.json self-listing.
- Invented names in formal blocks: 254 to 264 by atom count (functions 199 to 190, types 56 to 74); floor reached, the subjects are Rust API methods and file scans with no noema def.

## Follow-up (branch fw6-followup)

Recommendations adopted for the nine open questions:

| Id | Choice | Text changed |
|---|---|---|
| AC-MCP-001.2 | the four cases are header `2024-11-05`, header `2099-01-01`, header absent, header `2025-11-25` after `initialize` | criterion states them; `mcp_contract` block |
| AC-PER-015.3 | the pack is `WL-PACK-A` (300 000 064 bytes, about 286 MiB); the 256 MiB wording is dropped, as is the mismatch note in performance/budgets.md | criterion names `WL-PACK-A`; `perf_regression` block with HW-A, p95, 20 runs, bound of AC-PERF-065.1 and the `MAX_PACK_OBJECTS + 1` refusal |
| AC-PERF-010.1, 010.3, 028.3 | new workload `WL-EMPTY` (the application with no project open; the `qry:app.status` round trip is measured on it) | performance/workloads.md row and family `Application`; three `perf_regression` blocks |
| AC-PERF-026.1 | new workload `WL-BUNDLE` (the release browser bundle, gzip level 9); `counted`, unit `gzip_byte`, `at_most(limit.browser_module_gzip_max_bytes)` | workloads.md row; `counted` block |
| AC-PERF-016.3 | insert index 100 (frame count / 2) | criterion text and block |
| AC-PERF-046.2 | `op(a, b) = a + b * 0.5` | criterion text; the statement fixes that function |
| AC-PERF-051.3 | strokes from the seeded stream with sample key `AC-PERF-051.3`, each of 1 to 1000 points | criterion text; `sampled(gen.PreviewStroke(1000), 1000, "AC-PERF-051.3")` |

Contradictions:

| Item | Choice | Text |
|---|---|---|
| TEST-IMPL-001 step 3 | applies only when some package lists the requirement; PRD and SCN requirements have no package | implementation/plan-integrity.md step 3 (prose only; `tools/specval.py` unchanged) |
| AC-PLAT-039.1 | the library is version 1.0, because `embed.abi_major` is 1 and `embed.abi_minor` is 0 (embedding.md section 11.2) and `eid_abi_version()` of version 1.0 is `0x00010000` (embedding.md section 5); so (1,0) succeeds and the other 11 of the 12 combinations return `err:embed.abi_incompatible` (rule of section 2.7) | requirements-embedding.md AC-PLAT-039.1 and block; tests-embedding.md |
| AC-PLAT-046.1 | MANIFEST.json does not list itself | criterion, block and the packaging row of embedding.md |
| BranchName::new against REQ-PER-033 | REQ-PER-033 already says a branch may take a reserved name only through the command that owns it; added `BranchName::reserved`, which accepts the reserved names and prefixes and is called only by `agent.open`, the undo system and the baseline | persistence/revisions-branches.md type and paragraph. AC-PER-033.2 compares `agent.open` with "a direct `cmd:branch.create` with the same arguments", which `new` refuses for an `agent/` name: still to be worded by PER |
| budgets.md section 2 constants | added a Limits table (`limit.<name>` for all 25 constants); blocks use `limit.stroke_inline_points_max`, `limit.fill_inline_cells_max`, `limit.ui_inline_txn_commands_max`, `limit.ui_inline_txn_stroke_points_max`, `limit.inline_flatten_tiles_max`, `limit.atlas_pages_max`, `limit.browser_module_gzip_max_bytes`, `limit.upload_bytes_per_frame_max`, `limit.job_step_budget_units`, `limit.derived_budget_native`, `limit.derived_budget_browser` | performance/budgets.md |
| `Degraded()`, `Fallback()`, `None()` ambiguous | the comparison `X == Degraded()` gives the constructor no expected type, so the blocks call five typed functions (`capability.state_is_degraded`, `handling_is_degraded`, `has_handling`, `pressure_is_fallback`, `tilt_is_fallback`) defined in capability-matrix.md section 5; `None()` results use `case(.., [None() => true, Some(_) => false])`. No `spec.ambiguous-constructor` hole is left in platforms | capability-matrix.md, requirements.md |

Not possible as asked: AC-PERF-011.1 keeps one `perf_regression` block. Section 10.3 gives a criterion at most one block and the key `percentile` takes one integer (1 to 100, `tools/noema_forms.py`), so the p95 and p99 bounds stay as two `perf.bound_at` entries of `threshold` with `percentile := 95`. A form with a list of percentiles, or several blocks, needs an owner decision.

## Last items (branch fw6-last)

| Item | Choice | Text |
|---|---|---|
| AC-PERF-011.1 | `percentile := [95, 99]` with the two `perf.bound_at` entries of `threshold` paired element-wise; a list `percentile` needs a `threshold` list of the same length, each element an integer 1 to 100 | `tools/noema_forms.py` (validator and selftest), `tools/eidovra-spec/translate.py` (selftest fixture; the row text is unchanged), mechanical-forms.md section 10.3, formalise-guide.md, ADR-1176 decision 9, budgets-interactive.md |
| AC-PER-033.2 | The intent is that the registry change of `agent.open` is the one `cmd:branch.create` makes (agent.open's transaction contains that command, `owner` set; commands-history-revision-branch.md). Its name starts with `agent/`, which a direct user call refuses (decision table row 6), so the comparison is with `cmd:branch.create` on the name built with `BranchName::reserved` (revisions-branches.md section 4), not with a non-reserved name | criterion, block (`agent_open_branch_create_args(E)`), and the definition of `branch.name_reserved` in commands-history-revision-branch.md, which excepts that name |
