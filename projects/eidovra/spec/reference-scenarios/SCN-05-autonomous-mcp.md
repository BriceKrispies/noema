# Reference scenarios: SCN-05, autonomous MCP workflow (part 1 of 2)

Owner: SCN. Part 2 ([SCN-05-autonomous-mcp-2.md](SCN-05-autonomous-mcp-2.md)) holds the end-to-end requirements, the
acceptance criteria, the tests and the traceability table. Source: [source brief section 21](../requirements/source-brief.md),
"Autonomous MCP workflow". The MCP side of the same workflow, with example JSON for one session, is
[mcp/worked-session.md](../mcp/worked-session.md); where the two disagree, this scenario governs and the disagreement is
deficiency DEF-MCP-R3-876.

Conventions used in the steps:

- Completeness check of payloads (DEF-SCN-R11-640): a payload that is a value of an owner type, such as `ExportProfile`, `ExportSources`, each `ExportTarget` variant or a `GaitSpec`, names every field of that type as the owner defines it, with an empty list or a stated literal where the scenario has no content. A field is never omitted on the ground that its value is empty, because deserialization rejects missing fields (`data-model/serialization.md`). A reviewer compares each such payload field by field with the owner's type before accepting the row.
- Identifiers are shown in their text form (`<prefix>_<26 Crockford base32 characters>`, data-model/prefixes.md). The values
  are fixtures chosen for this scenario; the test harness creates them from the same ids.
- `R0` is the head revision of `main` at the start, `R1` the agent-branch head after step 9, `R2` after step 15 and `R3`
  after step 20. `B` is the agent branch `agent/creatures-a-3f9c01ab`, with BranchId `brn_01HZ7QN0A1B2C3D4E5F6G7H8J9`
  (created by `cmd:agent.open` in step 2). `M` is the BranchId of `main`, `brn_01HZ7QM0A1B2C3D4E5F6G7H8J9`, found
  by `qry:branch.list` from the branch name `main`. `A` is the agent actor `agent-7c1e0f4d9a2b3c5d8e6f1a2b`.
- The frontend column names the MCP tool and its arguments. This scenario has no graphical interaction for the agent; the
  native panels named in the expected result only observe it.
- A command is written `cmd:<id>` with its payload. Generated MCP tool names are the id with `.` replaced by `_` (ADR-0800,
  rulings-r1 R7.1). A generic tool (`txn_execute`, `dry_run`, `query`, `batch`, `render_preview`, `simulate`, `validate`,
  `export`, `promote`, `compare_revisions`) composes the commands shown in its row. `resources/read` and `tools/list` are
  protocol requests, not tool calls.
- Rows that change session or document state: 2, 4, 5, 6, 6a, 9, 15, 16, 17, 19, 20 and 22. Renders in rows 10 and 15 write only
  the derived store. Every other row is a query, a read or a dry run.

### SCN-05 — Autonomous MCP workflow

- **Actors:** The external AI agent (one MCP client, one agent session with label `creatures-a`, actor `agent-7c1e0f4d9a2b3c5d8e6f1a2b`,
  replica drawn by the host). The bootstrap connection (reserved actor `bootstrap`, trust none, no grants, MCP; security/capabilities.md §3.1). The human user (actor `user`, UI), who is
  idle except in the concurrent-edit failure row F6 and who installs the policy of P2. The runtime (`transition`, `query`, the effect
  runner, the job adapter) and the owners of the commands: SYN, REN, ART, RIG, PHY, DATA, EXP, PER and SEC.
- **Preconditions:** The state below holds before the first call. Each item is checked by the harness before step 1.
  - P1. Fresh host process. No agent session is open: `qry:agent.sessions` returns an empty open list. The connection acts as
    the bootstrap actor `bootstrap`, which holds no grants; its only permitted command is `cmd:agent.open`, under rule G8b
    (agent-sessions.md §1 and §3.1, security.md §1). No ReplicaId is bound to it.
  - P2. The grant policy holds the profile `exporter-promote`, installed by the user actor with `cmd:permission.set_policy` before
    step 1. Its capability set is the `exporter` profile of capabilities.md §9 (`author` plus `Write(export)`) plus `BranchPromote`
    (`branch.promote`). This is a valid policy profile: §9 forbids only `Read(permission)`, `Write(permission)` and `host.*` in a
    policy. The connection's policy entry names this profile at the scope `Document { project: prj_01HZ7Q2A8B4C6D8E0F2G4H6J8K,
    document: doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A }`. `mcp.allow_destructive` is false. The profile does not contain
    `ExportUnaccepted`.
  - P3. Document `doc_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A` is open for actor `user`, bound to branch `main` (BranchId `M`). `main` is the only
    branch. Its head is `R0` = `rev_01HZ7Q3K8M2R5T9V1W3X5Y7Z9A`. No unsaved edit exists and `qry:job.list` returns no active job.
  - P4. The project library holds the native Fauna library generator `gen_00000000000000000000000001` (`synthesis/libraries-and-mounts.md` §2, position 1) (grammar `ref-quad-patterned`, GRM fauna quadruped,
    version 1) and two patterns of ART: `pat_01HZ7QB0C1D2E3F4G5H6J7K8M9` named `reference-quadruped-bars` (`Stripes`, axis `U`,
    `period_m` 0.09, `duty` 0.42, polarity `Dark`, `circumferential_period_m` 0.0899658203125, so that K = 256 · 32 · 0.0899658203125
    = 737) and `pat_01HZ7QB1C1D2E3F4G5H6J7K8M9` named `reference-quadruped-spots` (`Spots`, `cell_m` 0.07, `radius_min_m` 0.012,
    `radius_max_m` 0.028, `probability` 0.6, polarity `Dark`, `circumferential_period_m` 0.5595703125, so that K = 4584 = 8 · 573,
    where 573 is the lattice length Q(0.07) of the cell). Both `circumferential_period_m` values are exact binary fractions. The
    family parameters and the seed are those of step 4.
  - P5. Three sprites exist in the document, each 256 by 256 pixels, colour mode RGBA:
    `spr_01HZ7QS1A2B3C4D5E6F7G8H9J0`, `spr_01HZ7QS2A2B3C4D5E6F7G8H9J0` and `spr_01HZ7QS3A2B3C4D5E6F7G8H9J0`. A render binding
    writes its derived layers to its sprite, so each family member gets one sprite.
  - P6. Export profile `exp_01HZ7QE0A1B2C3D4E5F6G7H8J9` named `creatures` exists with one target `RuntimePackage` (EXP,
    export/runtime-format.md) and an empty `sources.assets`. Its `runtime` field is the stored `ErfOptions` value, which step 19
    reads with `qry:export.profile_get` and does not change. The profile has no destination field: the destination is the
    `FileToken` that the host holds for the export directory of the profile (platforms/types.md), supplied to `cmd:export.write`.
    Its source list is explicit: no source is included by a filter (compile-pipeline.md §1).
  - P7. The document art direction is a complete `ArtDirection` value equal to the project fixture of
    rendering/art-direction/fixtures.md except `pixels_per_metre` 32.0 and `zoom` 1.0 (the reference input `ref-quad-patterned`
    of fauna 05 §3.4). It is installed as the document override of that fixture's rule (`Document::art_direction`). The goldens
    read this value.
  - P8. Root nodes: the root node of `creature-01` (member 0) is `nod_01HZ7QD0A1B2C3D4E5F6G7H8J9`, of `creature-02` (member 1)
    `nod_01HZ7QD1A1B2C3D4E5F6G7H8J9` and of `creature-03` (member 2) `nod_01HZ7QD2A1B2C3D4E5F6G7H8J9`. Step 6a creates the three
    assets (`ast_01HZ7QA1B2C3D4E5F6G7H8J9K0` to `…K2`) with these root nodes and mounts the member instances at them. The harness reads each
    value from `qry:asset.get` after step 7 and checks it against this fixture.
  - P9. Gait fixture, called `walk-4` in prose only: it is a label for a `GaitSpec` value and never a parameter value, and step 13 sends the complete value (retarget-locomotion.md §3.1): `GaitSpec { preset: Walk, legs, cycle_steps: 60, step_rate: 120,
    stride: 0.5, step_height: 0.04, duty: 0.75, bob: 0.01, heading: (0.0, 0.0, 1.0), step_threshold: 0.05 }`. `legs` lists the
    chains of the four legs of each member, in the order `trunk.leg_front.right`, `trunk.leg_front.left`, `trunk.leg_hind.right`,
    `trunk.leg_hind.left`, with phases 0.0, 0.25, 0.5 and 0.75 (the `Walk` rule `i / N`, §3.2). Each `rest_offset` is the vector
    from the root node to that foot's rest target in the rest pose, read by the agent from the `rig.evaluate` result of step 12 at `Pose::rest()` (named reads `<RO_m_X>` of step 13). `duty` 0.75 is the `Walk` duty.
  - P10. The reference SCN-05 fixture of the test harness sets the sandbox and golden inputs listed in part 2, so that every
    expected value named there is reproducible from the same seed.
- **Steps:** The numbered table of part 3 ([SCN-05-autonomous-mcp-3.md](SCN-05-autonomous-mcp-3.md)). Each row is one call or one envelope of the agent, in order. Steps 14 and 17 contain the agent's judgments, which the test fixes as recorded decisions so that the run is reproducible. The expected result of the run is in part 3.
- **Expected result:** Steps 14 and 15 correct the stripe duty with `cmd:artdir.set_pattern_tune`, the document-scoped carrier
  that ART names (rendering/art-direction/pattern-tunes.md, REQ-ART-035). It is a document-content command, so the change lands on the
  agent branch; a library command such as `cmd:material.pattern_update` would instead change the shared entry for every document and
  branch at once (persistence/library-scope.md REQ-PER-118), which this run does not want. The tune lives in the document override installed by P7, so the shared pattern
  entry keeps duty 0.42 and `ProjectState` is unchanged by step 15. At the end of the run, with every step satisfied and no
  failure row triggered:
  - `main` has head `R3` (the fast-forward of step 20). The agent's branch `agent/creatures-a-3f9c01ab` is kept and has head `R3`.
  - The export directory of profile `exp_01HZ7QE0A1B2C3D4E5F6G7H8J9` holds `erf.json` and the payload files it names, for `creature-01` and `creature-03` only. `creature-02` is absent from every written file and remains a `Draft` asset in the document.
  - The three bindings, the variation set and the three generator instances are in the document of `main`, because the fast-forward moved `main` to `R3`.
  - The agent session is `Closed` with reason `agent_request`. The audit read of step 21 held the 31 final entries of steps 4 to 20, none `Pending`.
  - In the native application, the panel `ui:panel.agent_sessions` lists the session as `Closed` and `ui:panel.agent_changes` lists the changes that branch `B` made from `R0` to `R3` (observed, not operated by the agent; AC-SCN-512.3 checks both).
  - The golden records of part 2 (`before`, `after`, the family hashes, the locomotion record, the delta count and the creature-02 payload hash) match their files with zero mismatches.

### Step-to-MCP index

This index gives, for every step of part 3, the MCP requests the step sends, in the order the agent sends them. It is the
reference that `mcp/worked-session.md` section 10 cites by step number (DEF-MCP-R8-765). "Protocol" means a JSON-RPC request
that is not a tool call (`tools/list`, `resources/read`). "Audited" is the number of audit entries the step adds under
AC-SCN-511.1 (steps 4 to 20; 31 in total).

| Step | Protocol requests | MCP tool calls, in order (generic tool and the commands it composes) | Audited | Outcome |
|---|---|---|---|---|
| 1 | `tools/list` | `txn_execute` without a token (refused with `err:agent.session_required`) | 0 (no session) | none (no entry) |
| 2 | none | `agent_open` (sends the single command `cmd:agent.open` under the bootstrap actor; the branch is created inside that command) | 0 (no session) | none (no entry) |
| 3 | `tools/list` | none: the only step of this run with no tool call | 0 | none |
| 4 | none | `generator_instance_create` | 1 | `Applied` |
| 5 | none | `variation_create` | 1 | `Applied` |
| 6 | none | `variation_materialize` | 1 | `Applied` |
| 6a | none | `batch` (three `asset_create` items, then three `generator_instance_mount` items; one request) | 1 | `Applied` |
| 7 | none (`resources/read` of `eidovra://job/{job}` only while a status is `Pending`, not audited) | `query` (three `generator.status` and one `asset.get`) | 1 | `Queried` |
| 8 | none | `validate` once per asset (three calls) | 3 | `Queried`, `Queried`, `Queried` |
| 9 | none | `batch` (three `image_create_derived_layer` items, then three `render_binding_create` items; one request) | 1 | `Applied` |
| 10 | none | `render_preview` once per binding (three calls, frame 0) | 3 | `Applied`, `Applied`, `Applied` |
| 11 | `resources/read` of the step 10 render (not audited) | `query` (`render.cache_status`) | 1 | `Queried` |
| 12 | none | `query` once per member (four queries each; three calls) | 3 | `Queried`, `Queried`, `Queried` |
| 13 | none | `query` once per member and round (round 1 and round 2; four calls for two members) | 4 | `Queried`, `Queried`, `Queried`, `Queried` |
| 14 | none | `dry_run` (`artdir.set_pattern_tune`) | 1 | `DryRun` |
| 15 | none | `txn_execute` (`artdir.set_pattern_tune`), then `render_preview` once per binding | 4 | `Applied`, then `Applied`, `Applied`, `Applied` |
| 16 | none | `simulate` (`sim.init`, then `sim.step` of 1200 steps) | 1 | `Applied` |
| 17 | none | `txn_execute` (two `asset.set_export_metadata`) | 1 | `Applied` |
| 18 | none | `compare_revisions` (one page) | 1 | `Queried` |
| 19 | none | `txn_execute` (`export.profile_update`), then `export` (`export.compile`, `export.write`) | 2 | `Applied`, `Applied` |
| 20 | none | `promote` (`branch.fast_forward`) | 1 | `Applied` |
| 21 | none | `agent_audit` (answered by the host; its own entry is `seq` 32 and is not counted) | 0 | none (entry `seq` 32 is `Pending` when read) |
| 22 | none | `agent_close` (`agent.close`; entry `seq` 33) | 0 | none (entry `seq` 33 is written after the read) |

**Outcome column (AC-SCN-511.2).** The value is the `AuditOutcome` (`mcp/agent-sessions.md` section 6.2) of the entry that the call leaves. It follows the mode of the envelope the tool submits, as the definition of the type states: `Applied` is an `Execute` envelope (state changed or no change), `DryRun` is `ExecutionMode::DryRun` (`dry_run`, `generic-tools.md` section 4), and `Queried` is a read that submits no envelope (`query`, `validate`, `compare_revisions`: `readOnlyHint` true, `generic-tools.md` G-4). Each tool of the run is checked against its definition: `txn_execute`, `batch`, `promote`, `export` and `simulate` submit `Execute` envelopes, as do the generated command tools (`generator_instance_create`, `variation_create`, `variation_materialize`); `render_preview` submits `cmd:render.canonical` in `Execute` mode (`generic-tools.md` section 7, algorithm step 3; its `readOnlyHint` is false by G-4) and in this run no preview is a cache hit, so each of its six calls submits an envelope and is `Applied`, although it changes only the derived store. A refused call is `Rejected { code }` with the `err:` code of its failure row (part 2, F2 to F7); the run without a failure row has no `Rejected` entry. The outcomes of the 31 entries, in `seq` order, are the entries of this column read top to bottom: 17 `Applied`, 13 `Queried` and 1 `DryRun`.

The audited counts sum to 31 (steps 4 to 20), so the audit read of step 21 returns `seq` 1 to 31.
