# AUTO interfaces

Owner: AUTO. Index: [index.md](index.md). What AUTO needs from other areas, what it provides, and contract issues.

## Consumes

| Owner | Identifier or name | What AUTO needs |
|---|---|---|
| ARCH | `type:Command`, `type:CommandEnvelope`, `type:ExecutionMode`, `type:Precondition`, `type:CommandError`, `type:QueryRequest`, `type:QueryResult`, `type:QueryError`, `type:CommandId`, `type:ActorId`, `type:JobId` | SDK types and CLI envelopes |
| ARCH | `cmd:txn.apply` (flat list of at most 4096 entries; `err:txn.nested_transaction`, `err:txn.too_many_commands`), `fn describe_effects`, `type:EffectDescription` | Atomic batch; dry-run effect lists |
| ARCH | `eidovra-runtime` (`Runtime`, `apply`, inbox, R1–R6, the preview slot of runtime R4), `eidovra-jobs` pool, `eidovra-macros` generation of `Command` constructors and `NAMES` tables | In-process client, job waits, typed helpers |
| ARCH | Crate graph: `eidovra-cli` is a binary crate; `eidovra-sdk` library row (CI-AUTO-01, CI-MCP-07) | Packaging |
| ARCH | Process-exit rule: only the host exits (REQ-ARCH-036) | CLI exit is the host's, not the core's |
| ARCH | Replay guard (transition check 4) and strictly increasing CommandIds across applied commands (ARCH rule E4) | CommandId base rule of REQ-AUTO-013 and sdk.md I-2 (`next_id` advances only on `Ok`, which is the SDK's own rule) and I-6 |
| MCP | tool-generation.md (names, input and output schemas, `CommandOutcome`, `McpErrorPayload`), protocol.md §11 limits, hosting.md §3 (headless rules), §4 (pairing protocol) | CLI and SDK surfaces; the remote client |
| MCP | generic-tools.md (`render_preview` with its `binding` and `frame` inputs, `simulate`, `compare_revisions`, `promote`, `validate`, `export`, `batch`, `txn_execute`, `query`) | Subcommands and SDK methods that mirror them |
| MCP | agent-sessions.md §2.2 (token format), §8–§10 (agent commands and queries), §12 (sessions not persisted) | The remote client's session requirement (sdk.md R-0); no agent option in the CLI |
| PER | `cmd:project.*`, `cmd:document.*`, `cmd:history.*`, `cmd:branch.*`; store write lock and read-only open; `err:store.locked`, `err:store.read_only`; lazy object loading; atomic store writes | Project commands, locking, memory budget, CommandId base read under the lock (REQ-AUTO-013) |
| PER | Persistence of the applied envelope's CommandId and actor in the revision history (CommandRecord) | CommandId base read (REQ-AUTO-013) |
| SEC | ActorTrust `Human` for the actors `cli` and `sdk`, with the Human base rights minus every `host.*` capability and no profile (security/capabilities.md §1, §3.2; ADR-0816, ADR-1017 item 5) | Authority of CLI and in-process SDK runs (ADR-0811 as amended by ADR-0816; CI-AUTO-04) |
| SEC | `ConnectionKind::SdkRun` is removed: security/capabilities.md §4 and §3.1 (DEF-SEC-R4-602). The in-process SDK client runs as actor `sdk` with the Human base rights minus every `host.*` capability and has no connection and no `ConnectionKind` value. A remote SDK client is an agent session under ADR-0817 decision 1: bound to one session, holding that session's grants (agent-sessions.md §4). The request is answered; no SEC decision is open | Remote SDK authority (automation/sdk.md §2, §6) and the in-process SDK actor (sdk.md §2) |
| PLAT | One HTTP client crate pinned in `platforms/technology-baseline.md` §2.2, for the SDK's Streamable HTTP transport (DEF-PLAT-R4-600) | The SDK remote transport (sdk.md §2; ADR-0817 point 2) |
| ARCH | The crate-graph §4 row that allows that HTTP client crate, by ADR (DEF-ARCH-R4-601) | The SDK remote transport (sdk.md §2) |
| SEC | Capability names used by MCP tools; no `agent` option exists in the CLI | None directly |
| DATA | `type:ContentHash`, `type:ReplicaId`, `MAX_OBJECT_BYTES`, id text forms | Identity and limits |
| REN | `type:RenderRequest`, `type:RenderBinding`, `type:ViewSpec`, CPU canonical renderer (`eidovra-render-core`), `RenderOutput`, PNG encoder rules, integer zoom (ADR-0414) | `render` subcommand, golden corpus |
| EXP | `cmd:export.compile`, `cmd:export.write`, `type:ExportProfile`, `type:ExportManifest`, option semantics of cli.md §5, supported save-as formats, filename placeholders | `export` subcommand and flags equivalent to the classic command line |
| PXL | Part D: file options and sprite sheet semantics; default sheet type and default frame arrangement (ADR-0807 records the provisional default `horizontal`) | Provisional rows of cli.md §5 |
| RAS | Palette import and colour mode names (`rgba`, `gray`, `indexed`), ADR-0355 formats | `--palette`, `--color-mode` |
| ART | Golden corpus scenes (reference scenes) | REQ-AUTO-009 corpus |
| PHY | `cmd:sim.init`, `cmd:sim.step`, `SimReceipt::Stepped`, `SimReceipt::JobStarted`, `err:sim.not_initialised`, `err:sim.limit_exceeded`, recording semantics | `sim run` (the composition of init and step, cli.md §4.5) and the SDK `simulate` method |
| PLAT | Exit-code conventions per platform, atomic rename and flush behaviour per platform (`MoveFileExW` with write-through; `fsync` of the directory on POSIX), path forms, signal handling | headless.md §5, §8, cli.md §10 |
| VER | Harness for CLI integration, golden images, platform matrix, fixed-id harness of sdk.md §7 | Test methods |
| SCN | `reference-scenarios/SCN-05-autonomous-mcp.md`, the expected result of each step of the autonomous MCP workflow | AC-AUTO-017.1 (TEST-AUTO-014) runs steps 4 to 20 of SCN-05 through the CLI and SDK and compares each step with SCN-05 |
| IMPL | Work package for CLI and SDK | None yet |

## Provides

| Consumer | AUTO identifier | What is provided |
|---|---|---|
| MCP, SCN, VER | REQ-AUTO-001 to REQ-AUTO-016 (REQ-AUTO-010 withdrawn) | Requirements of this area |
| VER | TEST-AUTO-001 to TEST-AUTO-016 (one withdrawn number, see tests.md) | Test identifiers (tests.md) |
| all areas | The classic option table (cli.md §5), provisional | Naming that owners' export and sprite options must accept |
| MCP | Exit-code table and precedence (cli.md §3) | Mapping of host errors to process exit codes |
| MCP | `render_preview` has no `scale` input (MCP generic-tools.md §7): canonical output is at zoom 1 (REN), so `render` has no scale option, and integer zoom is EXP's `export --scale` | Parity of CLI `render` with the MCP tool (headless.md §3) |

## Contract issues

| ID | Contract | Issue | AUTO position |
|---|---|---|---|
| CI-AUTO-01 | crate graph §2.1–§2.2, §2.3 | The brief names a headless binary `eidovra-headless` and the CLI form `eidovra cmd`. The crate graph lists `eidovra-cli` as a binary crate, with no binary name. Crate graph also has no `eidovra-sdk`. | Binary target of `eidovra-cli` is named `eidovra-headless` (ADR-0806). **Resolved by rulings R7.4** (the `eidovra-headless` binary and the `eidovra-sdk` crate exist). The `eidovra-sdk` row is in crate graph §2.2; its dependency list is incomplete (DEF-ARCH-R2-680). The SDK's remote transport is inside that crate, so no dependency on `eidovra-mcp-host` is needed (DEF-AUTO-R1-023, sdk.md §2). |
| CI-AUTO-02 | contracts §9.2 (types) | `AgentSession` and related MCP types are referenced by ARCH state. AUTO defines none. | No AUTO type is referenced by ARCH. Nothing to resolve. |
| CI-AUTO-03 | ADR-1237, ADR-1244 (classic-editing scripting) | The classic command-line options are matched by flags here, including `--script`, `--script-param` and `--shell` through the `script` subcommand. | Accepted as ADR-1244 states; the rows are in cli.md §5. |
| CI-AUTO-04 | SEC security/capabilities.md §1, §3 | The actors `cli` and `sdk` need a trust level and grant set. The CLI's authority is the user's, and no table of SEC gives a grant set for a Human actor that is not the host. | Both actors take ActorTrust Human with the Human base rights minus every `host.*` capability, and hold no profile (cli.md §2; ADR-0816). The CLI run needs the `ccr_` credential (host-hardening.md K3). A remote SDK client is an agent session (ADR-0817). **Resolved by rulings R7.4:** the `cli` and `sdk` actors take Human trust with no host capability. ADR-0811's profile consequence is withdrawn (ADR-0816 point 2). |
| CI-AUTO-05 | PER store lock and history | REQ-AUTO-013 reads the highest CommandId of actor `cli` (and `sdk`) from the history under the write lock. The history must therefore keep the actor and CommandId of every applied envelope. | PER to confirm that CommandRecord keeps the envelope's actor and id, and that the lock is held from the read to the commit. Decision requested. |
| CI-AUTO-06 | PXL part D | The default sheet frame arrangement is provisional (ADR-0807). | The CLI default is `horizontal` until PXL part D decides; the change is then one row of cli.md §5 and one ADR. |

## Additions of the scene slice

**Provides (new).** The command-line and SDK forms of the scene, tile, catalog, dependency, project operation, external, pipeline, atlas set, loss and sync commands, and the foreground run control `eidovra sync` (`scene-automation.md`).

**Consumes (new).** The commands and queries of ENV, PER and EXP named in `scene-automation.md` §1.
