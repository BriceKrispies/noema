# AUTO — Automation: CLI, SDK and headless operation

Owner: AUTO (area code `AUTO`, identifier range `REQ-AUTO-001`–`999`, ADR range `0800`–`0849` shared with MCP).
Files: [cli.md](cli.md) (command grammar, exit codes, batch, pixel editor-equivalent options), [sdk.md](sdk.md) (typed
client, in-process and remote), [headless.md](headless.md) (headless runs, render, export, atomic writes),
[tests.md](tests.md), [_interfaces.md](_interfaces.md). Decisions: ADR-0806, ADR-0807, ADR-0808, ADR-0811.

Binding inputs: [contracts.md](../architecture/contracts.md) (highest authority), ADR-1237 (scripting is a binding over the
commands; the CLI `script` subcommand), ADR-0004, ADR-0102, ADR-0201; [MCP](../mcp/index.md) for every envelope and result shape.
ADR-0811 records the CLI decisions (CLI actor, no agent subcommands, exit-code precedence, in-process watch).
Source: brief §15 (headless operation) and §21 (scenarios).

## 1. Purpose

Automation gives people and build pipelines the same operations as the UI and MCP: every command and query from a
terminal, a batch file or a Rust program, and headless rendering and export with the canonical renderer.

## 2. Scope

The `eidovra-headless` executable (crate `eidovra-cli`), the `eidovra-sdk` crate, batch files, headless
renders, simulations, exports with the pixel editor-equivalent options, and the exit-code contract. Out of scope:
the command semantics (owners), the MCP protocol (MCP), the UI.

## 3. Responsibilities

1. Make every `cmd:` and `qry:` identifier runnable from the command line (REQ-AUTO-001).
2. Make CLI JSON equal MCP structured content (REQ-AUTO-002).
3. Define exit codes and their precedence (REQ-AUTO-003) and batch semantics (REQ-AUTO-004, 005).
4. Provide the pixel editor-equivalent options or refuse them explicitly (REQ-AUTO-006).
5. Provide the typed Rust client with equal in-process and remote behaviour (REQ-AUTO-007, 008) and batch results (REQ-AUTO-015).
6. Run headless with canonical output equal to the native app (REQ-AUTO-009), durable atomic writes (REQ-AUTO-011), per-run replicas (REQ-AUTO-012) and CommandIds allocated under the write lock (REQ-AUTO-013), and no autosave authority in the headless binary (REQ-AUTO-016).

## 4. Explicit non-responsibilities

- No automation command of its own: the CLI and SDK add no operation outside the registry, except the mirrors of generic tools and the run controls (`mcp`, `watch`, `version`). Browser pairing is a native-app function of the `user` actor (mcp/hosting.md §8), not a CLI command.
- No scripting engine of its own: the `script` subcommand runs `cmd:script.run` of ASE (ADR-1237, ADR-1244); the engine is the Lua 5.4 module in WebAssembly of `editor/pixel-editor/parity-gaps/scripting.md` §1.1, hosted in the application and the headless host.
- No GUI, no GPU use in headless mode.
- No scheduling of recurring runs (external schedulers call the CLI).

## 5. Dependencies

ARCH (envelopes, runtime, jobs), MCP (envelopes and result shapes, transports, pairing), PER (store, locks),
DATA (identity, limits), REN (render), EXP (export), ASE and RAS (pixel editor option meanings), PHY (simulation),
PLAT (platform rules), SEC (capabilities), VER (tests). Full list in [_interfaces.md](_interfaces.md).

## 6. Data structures

The CLI has no persistent data structure of its own. Its outputs are the MCP types (`CommandOutcome`,
`McpErrorPayload`) and the query results of the owners. The SDK's types are `Client`, `ExecOpts`, `Outcome`,
`SdkError`, `TransportReason`, `InProcess`, `Remote` (sdk.md §3–§6). Batch files are NDJSON (cli.md §6.1).

## 7. Public interfaces

- Executable `eidovra-headless` with subcommands of cli.md §4.
- Rust crate `eidovra-sdk` with the trait and types of sdk.md.
- Batch format (cli.md §6).

## 8. Functional transformations

Argument string → payload JSON → `Command` (the MCP decoder, tool-generation.md §5) → envelope → runtime →
`CommandOutcome` JSON → stdout. Render request → canonical PNG bytes → atomic file write. Batch lines → one
result line each.

## 9. Algorithms

Atomic write (headless.md §5: temporary file in the target directory, flush, rename with replace). Batch
stop rule (cli.md §6.2 BF-2). Job wait with timeout (cli.md §2). Replica draw (ADR-0201, sdk.md §5). Option
mapping of cli.md §5 (table-driven).

## 10. State transitions

A run: `Parsed → Opened → Applied → Waited → Flushed → Exited(code)` (headless.md §2). A job wait:
`Waiting → Done | Cancelled | Timeout`.

## 11. Mathematical semantics

Not applicable: the area performs no numerical computation of its own. Numerical results are owners' results, and
determinism is inherited from them (contracts §10). The exit code is a function of the outcome class (cli.md §3).

## 12. Invariants

- Each run's `ReplicaId` is distinct from every other writer's (REQ-AUTO-012).
- No two writing runs against one project produce an equal (actor, CommandId) pair (REQ-AUTO-013).
- A failed run leaves no new file at a final output path (REQ-AUTO-011).
- CLI JSON and MCP structured content are the same value for queries and dry runs (REQ-AUTO-002).

## 13. Error behaviour

Exit codes (cli.md §3). Errors are printed as the typed error of the owner (ARCH `CommandError`) with the
message and path; usage errors name the flag. Internal faults exit 8 and never print a file system path
outside the project.

## 14. Edge cases

- A batch line that is not JSON: usage error with the line number, exit 1, no line applied after it under the stop rule.
- `--atomic` with a `query` line: refused, exit 1, nothing applied.
- A render target that does not exist: command error exit 2.
- `--timeout-ms 0` with a running export: exit 9 and the job id; the job completes later only if the process stays alive (headless runs are short-lived; the store records the job as cancelled on exit, ARCH job lifecycle).
- Two concurrent writing runs on one project: the second waits up to `--wait-lock`, then exits 4 with `err:store.locked` (headless.md §6).
- `--out` absent on `render`: usage error exit 1 (cli.md §4.5).
- `--palette` on a project with a different colour mode: the RAS conversion rule applies; no CLI-specific conversion exists (ADR-0453 principle).

## 15. Resource constraints

Job workers `min(8, parallelism)`; render PNG 4 194 304 bytes; batch 4096 commands per atomic batch; export files bounded by
the platform (headless.md §7); CLI memory is that of the runtime with lazy store loading (PER). No numeric budget
for CLI start-up is set in this version; the performance area (PERF) owns budgets.

## 16. Platform considerations

Windows, macOS, Linux native builds; `wasm32` has no CLI (cli.md §10). Atomic rename and fsync rules per
platform (headless.md §8). Exit codes identical across platforms.

## 17. Security considerations

The CLI acts with the user's authority; agent sessions started from the CLI are bound by MCP capabilities
(cli.md §9). The CLI has no agent-session option, so a shell cannot act as an agent session (ADR-0809, ADR-0811). Headless network
listeners bind loopback only.

## 18. Interaction behaviour

People use the CLI from a terminal (text output) or scripts (`--json`). The output format of text mode is not
part of the interface; its exit codes are.

## 19. Testing requirements

TEST-AUTO-001 to TEST-AUTO-016 in [tests.md](tests.md), except the one number that is withdrawn with REQ-AUTO-010 and not reused.

## 20. Acceptance criteria

The `AC-AUTO-…` headings in cli.md, sdk.md and headless.md. The headless scenario check is the autonomous MCP
scenario SCN-05 (steps 4 to 20) run through `eidovra-headless` with the same sequence of envelopes (reference-scenarios/SCN-05-autonomous-mcp.md; mcp/worked-session.md maps its MCP exchanges).

## Requirement index

| Requirement | File |
|---|---|
| REQ-AUTO-001, 002, 003, 004, 005, 006, 010 (withdrawn), 013 | cli.md |
| REQ-AUTO-007, 008, 015 | sdk.md |
| REQ-AUTO-009, 011, 012 | headless.md |

## Files added by the scene slice

| Requirement | File |
|---|---|
| REQ-AUTO-030, 031, 032, 033 | scene-automation.md |
