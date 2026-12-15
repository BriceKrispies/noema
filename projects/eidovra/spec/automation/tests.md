# Automation testing requirements

Owner: AUTO. Index: [index.md](index.md). Strategy: verification area (VER). Tests run on the coordinator's stack.
Method names are the verification methods of identifiers.md §5.

| Identifier | Verifies | Method | Status |
|---|---|---|---|
| TEST-AUTO-001 | AC-AUTO-001.1 | integration | active |
| TEST-AUTO-002 | AC-AUTO-002.1 | integration | active |
| TEST-AUTO-003 | AC-AUTO-003.1, AC-AUTO-003.2 | integration | active |
| TEST-AUTO-004 | AC-AUTO-004.1 | integration | active |
| TEST-AUTO-005 | AC-AUTO-005.1 | integration | active |
| TEST-AUTO-006 | AC-AUTO-006.1 | integration | active |
| TEST-AUTO-007 | AC-AUTO-007.1, AC-AUTO-007.2 | integration | active |
| TEST-AUTO-008 | AC-AUTO-008.1 | round-trip | active |
| TEST-AUTO-009 | AC-AUTO-009.1 | golden-image | active |
| (number withdrawn) | none | none | The number of the first draft's CLI agent test is withdrawn with REQ-AUTO-010 and not reused; TEST-AUTO-013 covers the replacement |
| TEST-AUTO-011 | AC-AUTO-011.1, AC-AUTO-011.2, AC-AUTO-011.3, AC-AUTO-011.4 | integration | active |
| TEST-AUTO-012 | AC-AUTO-012.1 | integration | active |
| TEST-AUTO-013 | AC-AUTO-013.1 | integration | active |
| TEST-AUTO-014 | AC-AUTO-017.1 | integration | active |
| TEST-AUTO-015 | AC-AUTO-015.1 | integration | active |
| TEST-AUTO-016 | AC-AUTO-016.1 | integration | active |
| TEST-AUTO-018 | AC-AUTO-001.2 | integration | active |

### TEST-AUTO-001 — Every identifier is reachable from the CLI
- **Verifies:** AC-AUTO-001.1
- **Method:** integration

### TEST-AUTO-002 — CLI JSON equals MCP structured content (queries and dry runs)
- **Verifies:** AC-AUTO-002.1
- **Method:** integration

### TEST-AUTO-003 — Exit codes by outcome, precedence and job timeout
- **Verifies:** AC-AUTO-003.1, AC-AUTO-003.2
- **Method:** integration

### TEST-AUTO-004 — Batch result lines in input order; first failure decides the exit code
- **Verifies:** AC-AUTO-004.1
- **Method:** integration

### TEST-AUTO-005 — Atomic batch all-or-nothing and one revision
- **Verifies:** AC-AUTO-005.1
- **Method:** integration

### TEST-AUTO-006 — pixel editor option table: implemented or refused, never ignored
- **Verifies:** AC-AUTO-006.1
- **Method:** integration

### TEST-AUTO-007 — In-process and remote client equivalence, including the generic methods
- **Verifies:** AC-AUTO-007.1, AC-AUTO-007.2
- **Method:** integration

### TEST-AUTO-008 — Typed helper round trip and coverage
- **Verifies:** AC-AUTO-008.1
- **Method:** round-trip

### TEST-AUTO-009 — Headless canonical render bytes equal native
- **Verifies:** AC-AUTO-009.1
- **Method:** golden-image

### TEST-AUTO-011 — Atomic and durable write under injected failures and kills
- **Verifies:** AC-AUTO-011.1, AC-AUTO-011.2, AC-AUTO-011.3, AC-AUTO-011.4
- **Method:** integration

### TEST-AUTO-012 — Distinct replica per run, across concurrent processes
- **Verifies:** AC-AUTO-012.1
- **Method:** integration

The 1000 starts across 50 concurrent processes of AC-AUTO-012.1 are process-level, so the method is integration, not unit.

### TEST-AUTO-013 — CLI CommandIds allocated under the write lock
- **Verifies:** AC-AUTO-013.1
- **Method:** integration

### TEST-AUTO-014 — The reference scenario SCN-05 through the headless executable
- **Verifies:** AC-AUTO-017.1 (the steps 4 to 20 of SCN-05, reference-scenarios/SCN-05-autonomous-mcp.md, that have a CLI or SDK form, run on one project)
- **Method:** integration

The agent-session steps of SCN-05 (steps 1 to 3, 21 and 22: `tools/list`, `agent_open`, `agent_audit`, `agent_close`) are MCP-only (ADR-0811, cli.md §4.3). This test
therefore runs the owner steps of SCN-05 (the generator, render, validation, simulation, export and promotion
envelopes, steps 4 to 20) as CLI commands, and the MCP steps run as a separate MCP run (mcp/tests.md TEST-MCP-042, TEST-MCP-057 and TEST-MCP-064).

### TEST-AUTO-015 — Batch reports the applied prefix and the failing index
- **Verifies:** AC-AUTO-015.1
- **Method:** integration

### TEST-AUTO-016 — Autosave run refused, flush applied, no headless timer
- **Verifies:** AC-AUTO-016.1
- **Method:** integration

### TEST-AUTO-018 — Document activate and revert subcommands
- **Verifies:** AC-AUTO-001.2
- **Method:** integration

## Platform matrix

Windows, macOS and Linux: all tests above, on native targets. `wasm32` has no CLI and no SDK test.
