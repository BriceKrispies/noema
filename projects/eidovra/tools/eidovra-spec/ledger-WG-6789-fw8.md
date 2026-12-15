# Ledger WG-6789, branch fw8: decisions of the follow-up review of SCN-1, SEC-1, SYN-1 and VER-1

Each row: criterion, the readings, the choice, the text that decided it. The first-review recommendations are adopted; rows saying NOT DECIDED are open.

## sec

| Id | Readings | Choice | Text |
|---|---|---|---|
| INV-SEC-002 | A: authorize and authorize_query only; B: every check incl. authorize_effects | B: statement says "before any commit"; trace block over `arch.transition_trace` | architecture/transition.md section 2 steps 1, 5, 5c, 6; grants.md section 4.1 |
| AC-SEC-023.3 | A: U1 to U9 entry points; B: the six non-job parsers; C: 29 fuzz targets | B: `sampled_each(gen.ParserInput(4096), 1000000)` over `non_job_parser`, as AC-SEC-020.2 | resource-limits.md AC-SEC-020.2 |
| AC-SEC-001.1 | A: requested sets ignored, profile `author` exact, "no profile" is an empty-set policy profile; B: no profile is refused | A | grants.md G8b (payload is a profile name, no capability list) |
| AC-SEC-005.7 | A: 1,500 envelopes; B: a fourth set missing | A: "1,500 of 1,500"; Host/Human clauses as `sampled_each` 500 and `sampled` 100 | criterion lists three 500-sets; TEST-SEC-040 |
| AC-SEC-012.1 | A: 500 (5 cases of 100); B: 400 | A; TEST-SEC-014 amended | criterion lists five cases times 100 bodies |
| AC-SEC-037.1 | A: non-valid token state gives no actor and 401 token_invalid for token-carrying kinds, tokenless kinds ignore it; B: other | A; rule "Token state" added to capabilities.md section 3.1; criterion, block and TEST-SEC-050 amended | host-hardening.md T7, T8; capabilities.md section 3.1 |
| AC-SEC-015.5 | success clause counts 200 further runs, or the 100 non-refused runs | the 100 non-refused runs; "same paths" by sdk/agent/bridge read as the 100 refused paths | criterion arithmetic 200 - 50 - 50; TEST-SEC-078 amended |
| AC-SEC-028.3 | "no-op commands produce none" or C1 (successful command records) | C1: a successful no-op also records exactly one PermissionChanged | audit-and-secrets.md rule C1 |
| AC-SEC-027.2 | 8 rotated files or 7 | 7 (`audit.1.log` to `audit.7.log`); generator `gen.AuditFileChainCase(7)` | audit-and-secrets.md A1, A4 |
| AC-SEC-027.1 | chains of 1 to 500 records, or a guard | minimum 3 records (middle deletion needs 3); `gen.AuditChainCase(3, 500)` | criterion's three mutation kinds in 3,000 of 3,000 cases |
| AC-SEC-008.1 | `session.permissions.revision` or the count of persisted project revisions | count of persisted project revisions (`persistence.project_revision_count`); the session field advances on change | grants.md section 3; REQ-SEC-008 "writes no revision" |
| AC-SEC-005.6 | path `[index]` plus field path, or no path | an Agent's denial has no path; block checks code and path equal to the top-level result and empty | grants.md section 4 step 2b "for an Agent, denied with no path"; AC-SEC-002.4 |
| AC-SEC-004.4 | which crate is "the runtime's connection code" | NOT DECIDED: left as is (see report) | architecture/crate-graph.md lines 151 and 191 |
| Limits | SEC constants as `limit.<name>` rows | Limits table in resource-limits.md; blocks use `limit.*` | mechanical-forms.md section 6.3 |
| parser_crates | list vs def | NOT DEFINED: untrusted-input.md section 1 names owners, not crates | supply-chain-and-wasm.md U1 |

## scna

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-SCN-511.2 | (a) outcome by tool kind, with render_preview Queried; (b) an Outcome column in the step-to-MCP index fixing all 31 entries | (b), by the rule of the `AuditOutcome` type: Applied = Execute envelope, DryRun, Queried = read with no envelope. 17 Applied, 13 Queried, 1 DryRun. render_preview and simulate listed explicitly; render_preview is Applied, not Queried (see report) | mcp/agent-sessions.md 6.2 (`Applied // Execute, state changed or no change`); mcp/generic-tools.md G-4 (render_preview readOnlyHint false) and section 7 step 3 (submits `cmd:render.canonical`) |
| AC-SCN-106.3 | A: the four steps 0, 15, 30, 45 of step 25; B: random sample; C: foot = `Pose.ik[chain].position`; D: solved tip of `qry:rig.evaluate` | A and C; stance = leg phase below the duty (outside the phase window) | SCN-01 step 25 (steps 0, 15, 30, 45); rigging/retarget-locomotion.md 4.3 and 4.4 (`IkTargetState.position`); TEST-SCN-106 now names the four steps |
| AC-SCN-109.3 | A: encode_failed is the only job code of step 30; B: the four decision-table refusals are job codes; C: an unlisted set | A; clause deleted from the criterion; step 30 and TEST-SCN-109 already list no table refusal as a job outcome | export/compile-pipeline.md J5 (decision-table codes are decided before the job) and row 36 |
| AC-SCN-101.3 | exhaustive (formal) vs integration (test) | Verification word changed to integration, block is a `test` block with the same 50 / 17 / 32 / 1 counts and the golden list `grm.test_091_diagnostics()` | owner decision; guide section 2 |
| AC-SCN-605.1 | pixel list (8, 8), (9, 8) with colours vs the RenderDiff of diff-merge 4 | diff-merge 4 is the authority (defines the result type): one `RegionDiff { x: 0, y: 0, differing: 2 }` in a 16 by 16 view; criterion, SCN-06 step 23, expected result 4, TEST-SCN-608 and block rewritten; the pixel colours are no longer asserted (the result holds no pixel values) | persistence/diff-merge.md section 4 (`RenderDiff`, `DIFF_REGION_SIZE` = 16) |
| AC-SCN-601.2, AC-SCN-604.1 (and steps 9, 14, 15, 20, 24, 25) | `bytes` equal to CH_A vs content hash of the bytes | the notation file is the authority: `CH_N` is the content hash of `EncodeResult::bytes`; wording fixed everywhere | SCN-06-cross-platform-notation.md (`CH_N`) |
| AC-SCN-211.3 | "top first" vs append order | REQ-ENV-012 is the authority: `object_add` appends, last entry is the top; criterion now says the append order tree_01, bush_01, character_01 | environments/commands-scene.md `cmd:scene.object_add` algorithm (REQ-ENV-012) |
| TEST-SCN-201 / AC-SCN-201.2 | three instances in two fresh projects vs the same instance in a fresh project | the TEST method follows the criterion and REQ-SCN-201 (tree instance only), two fresh sessions of steps 1 to 4; block rewritten with `fresh_session` | REQ-SCN-201 statement (tree instance of step 4) |
| AC-SCN-109.2 | `unit` word | unit is a formal word and the block is a formal block with `concrete`: no change | guide section 2 |
| Scenario test blocks | step(N) in SCN-05/06 vs step_result(N) in SCN-04 | `step_result(N)` for all (SCN-05/06 renamed), `run` renamed `run_steps`, `scn-05-preconditions` and `cross-platform-run` fixtures replaced by `fixture("scn-0N", K)`, `at_step` removed | formalise-guide.md "Scenario test blocks (SCN)" |

## scnb

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-SCN-302.1 | A: add a declared kind field to the object model; B: kind is the plan kind of the instance | Not decided: `?` kept; the existing text contradicts A | REQ-ENV-093 statement ("ENV defines no separate kind for them"); model-scene.md `ObjectContent::Generated` ("The instance's plan determines the kind"); errors.md `err:scene.object_kind_mismatch` |
| AC-SCN-304.1 | A: values are the product rounded to 0.01 (diff <= 0.005); B: illustrative | A (owner); criterion reworded, concrete block with `scatter.density_ok` and the refusal by `cmd:scatter.rule_create` | commands-scatter.md row 7 and `scatter.density_ok`; steps 16 to 19 |
| AC-SCN-306.2 | `BandSelection.parallax` (integer `ParallaxOffset`) vs `BandSummary.parallax` (f64) | `BandSummary.parallax` of `qry:scene.layer_plan` holds the factor; criterion and block fixed, invented `scene.band_parallax` removed | depth-render.md `type:BandSelection`; queries.md `BandSummary` |
| AC-SCN-303.1 | add row to the table vs only list | Row 11 `env.water_level_mismatch` added to `cmd:scene.object_add` (rows 11 to 17 renumbered to 12 to 18), Errors line and vocabulary def added | interaction-physics.md section 5; errors.md `err:scene.water_level_mismatch`; REQ-ENV-103 |
| AC-SCN-404.2 | criterion has offsets 0,100,219,220,250; step 32 reads 0,100,250 | Steps are authority; criterion and block reduced to 0,100,250 (neither REQ nor TEST cites 219/220) | SCN-04-traditional-pixel-art-3.md step 32 |
| AC-SCN-409.3 | integration test vs static-analysis | static-analysis, `formal` block with two `static` evidence entries; TEST-SCN-400 method says the static check is separate from the replay | Owner decision |
| AC-SCN-305.2 | stage unstated in criterion | Criterion says stage `Final` citing steps 21 and 33 (REQ-SCN-305 does not state a stage) | steps 21, 33; AC-SCN-304.2 |
| Step 22 | stage `accepted` yet asks `MemberFingerprint` | queries.md authority: stage `final` | queries.md `qry:scatter.preview_tile` Result |
| AC-SCN-305.1 | Final placements are before overrides, block read effective members from them | Override shows in effective transform of `qry:scene.inspect_object` at the `Scatter` key; Final placements unchanged; criterion, block and TEST-SCN-304 method rewritten | scatter.md section 3; queries.md `ObjectInspection.transform` |

## syn

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-SYN-043.1 | polyline3 refuses non-finite itself, or it is refused earlier | earlier, by `checked_scalar` with `err:generator.non_finite`; polyline3 refuses fewer than 2 points, `\|x\| > GEO_COORD_LIMIT` (coordinate_range) and a repeated point (degenerate_geometry); criterion, block (snapshot, golden TEST-SYN-061) written | language/graph-model.md section 3; nodes/shape-and-topology.md polyline3 row |
| AC-SYN-017.4 | insertion at the front only, or at a random position p | random p (front is p = 0); elements below p keep their key, elements at or above p get index plus one; criterion, TEST-SYN-076 and block written | ADR-0261; seeds-and-keys.md lines 106-108, 131-133 |
| AC-SYN-018.1 | exhaustive or property | property (100,000 random triples over an unbounded domain); block unchanged (sampled) | criterion text |
| AC-SYN-005.1 | exhaustive or property | property (100,000 random combinations); the dot-arity conjunct stays `exhaustive` evidence over the finite `dim` type | criterion text |
| INV-SYN-006 | exhaustive or property | property; evidence stays `universal` | statement text |
| AC-SYN-014.1 | exhaustive or property | property: operations are a finite stratum, sizes are random; evidence `sampled_each(gen.ArgumentSizesOfOperation, 1000)`; TEST-SYN-025 edited | criterion text |
| AC-SYN-036.1 | exhaustive or property | property: 1,000 requests per declared budget; three `sampled_each` entries; TEST-SYN-096 edited | criterion text; TEST-SYN-096 |
| AC-SYN-009.1 | exhaustive or property | property: rows are finite, 100 operand pairs per row random; `sampled_each(gen.OperandPairOfRow, 100)`; TEST-SYN-016 edited | criterion text |
| AC-SYN-038.1 | exhaustive or property | property (100 sampled projects); finite part (fourteen kinds) is the inner index range | criterion text |
| AC-SYN-043.2 | snapshot or property | property: 10,000 random Int pairs over an unbounded domain; the block is a `formal` block with `sampled`, two `universal` and one `concrete` entry; zero-divisor refusal is read as part of the same pairs; TEST-SYN-104 edited | criterion text |
| 4a cache entries | section 6.1 (only computed nodes create entries) or section 9.3 / AC-SYN-012.1 / INV-SYN-004 (set of entries identical for any cache) | section 6.1: the EvalResult comment, section 10.1 and the AC-SYN-013.1 and AC-SYN-041.2 blocks implement it; section 9.3, AC-SYN-012.1, INV-SYN-004 and TEST-SYN-021/022 corrected: content of each entry is cache-independent, the set is the empty-run entries minus the cached keys | evaluation.md sections 1, 6.1, 10.1 |
| 4b AC-SYN-040.1 raw | `raw` equal to the renumbered value (PartId) or the raw value | `raw` is `Some` of the raw `Mesh3::parts` value that the renumbering replaced by `k` | generated-parts.md sections 1.2, 1.5 and the GeneratedSurface.raw comment |
| 4c AC-SYN-010.1 / 041.2 | reachable or demanded nodes | demanded (lazy `select` and `choose` demand only the selected operand); 010.1 corrected, 041.2 already says demanded | evaluation.md section 3 |
| 4d N1 / AC-SYN-038.1 | N1 ascending for the fourteen only, or the whole list | whole list ascending, natives first because replica 0; N1, criterion and block (`array.sort_by_id(L) == L`) aligned | commands.md qry:generator.list row 2 and result text |
| 5 helpers | spelling syn./eval./arch. | defined `eval.demanded_nodes`, `eval.evaluated_nodes`, `eval.computed_keys` (evaluation.md 3, 6.1), `syn.parse`, `syn.print` (syntax.md 8.1), `syn.semantic_hash`, `syn.graph_hash`, `syn.graph_equal` (graph-model.md 6), `arch.state_after`, `arch.error_detail` (architecture/commands.md section 4); `syn.demanded_nodes`, `syn.parse_graph`, `syn.error_detail`, `syn.state_after_outcome` renamed | the cited sections |

## ver

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-VER-006.2 | A: the two codes of AC-DATA-023.2; B: a fixed code per vector | Per vector: non_canonical for duplicate keys, keys out of order, overlong integer, trailing bytes; decode_failed for a length prefix above the limit; criterion text now names them; block `concrete` | data-model/errors.md (non_canonical = overlong varint, unsorted map, trailing bytes); serialization.md section 2 (strictly ascending keys); limits.md (exceeded decode limit = decode_failed) |
| AC-VER-020.9 | 1 000 positions per record, or 1 000 in all | 1 000 per record (inner list of 1 000 positions in the generated case, 10 000 cases); reject code `store.corrupt` named | owner decision; persistence/errors.md, object-model.md section 3.1 |
| AC-VER-020.10 | (a) merge(base, X, X) == X; (b) merge(base, R, ours) == R | (a); text fixed, block written | owner decision; persistence/diff-merge.md section 3 table |
| INV-VER-009 | keep perf-regression with invented hardware/percentile; or replay | word replay, `test` block kind replay; TEST-VER-052 method replay; INV removed from TEST-VER-028 Verifies | TEST-VER-052 (cold/warm, 1, 2, 4, 8 threads) |
| AC-VER-017.2 | perf-regression; integration | integration, invented hardware/percentile keys dropped | performance.md section 8 (differing output = Regressed) |
| AC-VER-017.6 | perf-regression; integration | integration | performance.md section 4 |
| AC-VER-017.7 | perf-regression; replay | replay (per recorded frame comparison, no timing) | types.md PixelDelta |
| AC-VER-017.8 | perf-regression; integration | integration | performance.md section 3 |
| AC-VER-002.1 | time on named hardware; integration | stays perf-regression, block unchanged (hardware HW-A is the reference runner, percentile 100 = every run within 120 s) | tiers-ci.md section 2; ADR-1071 |
| AC-VER-017.1, 017.10 | counted | already `counted`; unchanged | performance.md section 5 |
| AC-VER-023.5 | seven or eight steps | seven: steps of TEST-IMPL-001; "outside the requirement set" belongs to step 1; criterion text regrouped | implementation/plan-integrity.md TEST-IMPL-001; validator-fixtures.md section 6 (seven fixtures) |
| AC-VER-015.5 | static-analysis; integration | integration (NullGpu receives every GPU request is a runtime property); TEST-VER-025 method updated | ui-mcp-tests.md section 2 |
| AC-VER-023.1 to 023.4 | static-analysis; integration | stay static-analysis: the validator reads files and runs no product program | test-kinds-tooling.md (`tools/specval.py` is a static-analysis tool); TEST-IMPL-001 |
| AC-VER-005.4 | exhaustive; sampled_each | sampled_each(gen.JobRequestOfKind, 500) over parallel job kinds | criterion text (500 per kind) |
| AC-VER-020.11 | exhaustive; sampled_each | sampled_each(gen.ObjectAtVersion, 10000) over stale schema versions | criterion text (10 000 per version) |
| Helpers | | `ver.helpers` block in types.md; types TestFunction, DataFile, SpecvalFixture added | sections cited in the table of types.md |
