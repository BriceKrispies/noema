# Command-line interface

Owner: AUTO. Index: [index.md](index.md). Decisions: [ADR-0806](../decisions/ADR-0806.md) (binary name and command
grammar), [ADR-0807](../decisions/ADR-0807.md) (classic-equivalent options, provisional until PXL part D),
[ADR-0811](../decisions/ADR-0811.md) (CLI actor, no agent subcommands, exit-code precedence, in-process watch), as
amended by [ADR-0816](../decisions/ADR-0816.md) (the CLI actor's authority is the credential-gated Human base rights minus
every `host.*` capability; no profile; pairing leaves the CLI).
Binding: MCP [tool-generation.md](../mcp/tool-generation.md) (names, envelopes, result envelope `CommandOutcome`),
ARCH commands.md §2 (JSON shape), ADR-1237 (scripting is a binding over the commands; the `script` subcommand, ADR-1244), ADR-0201 (replica per writer), ADR-0010.

## 1. Executable

| Item | Rule |
|---|---|
| Binary | `eidovra-headless`, the only binary target of crate `eidovra-cli` (crate graph §2.2). The brief's "eidovra cmd" surface is this executable. |
| Window | None. No window, no GPU context and no display connection are created (headless.md H-1). |
| Invocation | `eidovra-headless <subcommand> [global options] [subcommand options]` |
| Output destination | The argument `--out <path>` (`render`: a PNG file or `-`; `export`: the directory that receives the compiled files) registers one destination token with the headless Files adapter before the run's first command executes (platforms/boundary-adapters.md §3.3 and §5, ADR-0920 §4). The adapter executes `Effect::WriteFiles` only to a token it holds. An `Effect::WriteFiles` whose token the adapter does not hold, including every `export` or `render` run that gives no `--out` and so registers none, returns `err:platform.file_handle_expired`, writes nothing, and exits 4 (§3, row 4: export and render write failures). `PickFile` and `PickDirectory` are refused in headless mode, so no dialog supplies a destination. A registered folder is written with the native protocol and `atomic` is true (headless.md §5) |
| Version | `eidovra-headless version --json` prints `{"cli": "...", "protocol": "2025-11-25", "registry": "<digest>"}` |

## 2. Global options

| Option | Default | Meaning |
|---|---|---|
| `--project <path>` | none | Project file or directory to open for this run. Required by project commands unless the command is `project new`. |
| `--document <id>` | the project's first open document | Document id for document commands |
| `--json` | off | Print machine output: the JSON of MCP `structuredContent` (tool-generation.md §4), exactly one JSON value per invocation (§7), UTF-8, to stdout |
| `--payload <object>`, `--payload-file <path>`, `--payload-stdin` | none | Payload of a `cmd` or `query` (§4.1). Exactly one of the three forms |
| `--dry-run` | off | `ExecutionMode::DryRun` for every command of the run |
| `--precondition-revision <id>` | none | `Precondition::DocumentHead` for the single command of the run |
| `--timeout-ms <n>` | 600000 | Wait limit for job-backed commands, `0` through 600000. `0` means do not wait (§3, exit 9 when the job is still running) |
| `--wait-lock <ms>` | 0 | How long a writing run waits for the project's write lock before it fails (headless.md §6) |
| `--log-level trace|debug|info|warn|error` | `warn` | Diagnostics to stderr |
| `--no-color` | off | Plain text output |

The CLI has no `--actor`, no `--profile` and no agent-session option. Its run actor is `cli` with Human trust only when the
run presents the CLI credential `ccr_` (host-hardening.md K1, K3). The credential is read from the file `cli.key` or from the
environment variable `EIDOVRA_CLI_CREDENTIAL`, never from a command-line argument. A run with a valid credential has the
Human base rights minus every `host.*` capability (capabilities.md §3.2, rulings-r1 R7.4), so the cli actor holds no
`host.*` capability. A run without one has actor `cli-unauthenticated` and no authority (ADR-1010). An agent session cannot
be used from the command line: agent sessions are opened, used and closed through MCP only (ADR-0809). `--payload` is the
only form of a payload, so `--json` has one meaning, output. ADR-0816 records this rule.

Every run creates a `ReplicaId` from OS entropy at start (ADR-0201), so two concurrent CLI runs never share a replica.

## 3. Exit codes

| Code | Meaning | Errors that map here |
|---|---|---|
| 0 | Success: applied, dry run completed, query answered, job done within the timeout | none |
| 1 | Usage error: unknown subcommand, unknown command or query id, malformed option or JSON, a removed or unsupported option, or no project open (the message is "no project open") | `err:agent.invalid_arguments`, `err:agent.unsupported_option`; an unknown identifier and a missing project are reported as usage errors without a typed code |
| 2 | A command or query returned a typed error that no other row names | every `CommandError` and `QueryError` not listed in another row, including `err:txn.nested_transaction` and `err:txn.too_many_commands` |
| 3 | Precondition failure | `err:app.precondition_failed` |
| 4 | Store or file I/O error, or a project lock | `err:store.*` (including `err:store.locked` and `err:store.read_only`), export and render write failures |
| 5 | Interrupted by SIGINT or the console control event while waiting; applied commands stay applied | none |
| 6 | Refused by authority: permission denied, or a bind address that is not loopback | `err:permission.denied`; `err:permission.bind_refused` |
| 7 | Host unreachable, or browser not connected | `err:agent.browser_not_connected`; an unreachable `mcp` host is reported with the same exit code and no typed code |
| 8 | Internal fault. Always a defect; the message asks for a bug report with the `--log-level debug` log | any `err:app.internal` |
| 9 | Job still running at the wait limit (including `--timeout-ms 0`); the job id is printed | none |

Precedence: when one run produces several outcomes, the exit code is the first of them in this order: 8, 6, 7, 4, 3, 1,
2, 9, 5, 0. The failing line of a batch uses the same rule (§6.2 BF-5). Exit codes are part of the interface: a change
is a major version change of the CLI (AC-AUTO-003.2).

## 4. Subcommands

### 4.1 Generic command and query access

| Subcommand | Form | Behaviour |
|---|---|---|
| `cmd` | `cmd <ns>.<verb> [--payload <object> | --payload-file <path> | --payload-stdin]` | Applies one command. The payload is validated by the same decoder as MCP (tool-generation.md §5). Output `CommandOutcome` (with `--json`) or a one-line summary. |
| `query` | `query <ns>.<noun> [--payload <object> ...]` | Answers one query. Output `{"result": ...}` with `--json`. |
| `schema` | `schema cmd <id> | qry <id>` | Prints the JSON Schema of the payload or parameters, identical to the MCP input schema (tool-generation.md §3). |
| `tools` | `tools list [--json]` | Prints the generated tool names and titles, in name order. |

`cmd` and `query` accept the identifier text exactly as the registry has it (`layer.create` for `cmd:layer.create`);
the `cmd:`/`qry:` prefix is accepted and removed.

### 4.2 Project and document (convenience spellings of owner commands)

`project new <path>`, `project open <path>`, `project save`, `project save-as <path>`,
`project close <path> [--discard-scratch] [--confirmed]`, `document new`, `document activate <document-id>`,
`document revert <document-id> --confirmed`, and `history undo | redo` are spellings that run
`cmd` with the owner's command ids (PER). They add no behaviour of their own and their payloads are the JSON of the same
commands. The spellings of `project save-as` and `project close` are the Surfaces of PER commands-project-document.md
(`cmd:project.save_as`, `cmd:project.close`); `--discard-scratch` and `--confirmed` set the payload fields
`discard_scratch` and `confirmed` of `cmd:project.close` (the earlier `--discard` is withdrawn). Where PER writes the
program name as `eidovra`, it means the executable `eidovra-headless` of §1 (the brief's `eidovra` surface); the subcommand
spelling is the one PER gives, with `save-as` written with a hyphen as the PER Surfaces do for the CLI form.

| Subcommand | Command run | Rule |
|---|---|---|
| `document activate <document-id>` | `cmd:document.activate { document }` (PER persistence/commands-document-activate-revert.md) | Sets `SessionState.active_document` for the life of this run; exit 2 with `err:document.not_open` or `err:document.not_found` otherwise |
| `document revert <document-id> --confirmed` | `cmd:document.revert { document, confirmed: true }` (same file) | The flag `--confirmed` is required: without it the run sends `confirmed: false`, the command returns `err:store.confirmation_required`, the run changes nothing and exits 4 (`err:store.*`, §3). `err:document.not_dirty` exits 2; `err:document.in_use` exits 2. The `cli` actor holds Human base rights, so `DestructiveConfirm` is covered (security/capabilities.md §4.2); an agent session cannot call it (mcp/security.md §2.2) |

### 4.3 Agent sessions

There are no `agent` subcommands. `eidovra-headless agent ...` is an unknown subcommand (exit 1). Agent sessions
are created, read and closed through MCP `agent_open`, `agent_session`, `agent_sessions`, `agent_audit` and `agent_close`
(mcp/agent-sessions.md §8–§10). A session opened by an MCP host is not visible to a CLI process, because sessions live
in the host's session state and are not persisted (mcp/agent-sessions.md §12). This is the resolution of DEF-AUTO-R1-001.

### 4.4 Batch

`batch <file>` runs a newline-delimited JSON file (§6).

### 4.5 Previews, simulation, revisions, promotion, watch

| Subcommand | Generic tool it mirrors |
|---|---|
| `render --document <id> --binding <id> [--frame <n>] --out <file.png | ->` | `render_preview` (headless.md §3; the binding fixes the view, source and size) |
| `sim run --source asset:<id>|scene:<id> --steps <n>` | `simulate` (MCP generic-tools.md §10) |
| `revisions diff <from> <to> [--scope document|project]` | `compare_revisions` (paged; §7) |
| `promote --source <branch> --target <branch> --expected-head <rev>` | `promote` (MCP generic-tools.md §6; `--target` must be the document's base branch, otherwise exit 1) |
| `validate --scope asset|document|project [--id <id>]` | `validate` |
| `autosave run <project>` | `cmd:autosave.run` (PER). It is Host trust only and needs `host.clock` (MCP security.md M-16; PER §8). The `cli` actor never holds a `host.*` capability (ADR-0816), so every invocation is refused with `err:permission.denied` (exit 6) and no details, before the store is touched (headless.md §2). The subcommand is listed so that the command's CLI surface is complete and its refusal is testable (AC-AUTO-016.1) |
| `project open <path>` as the recovery route | There is no `autosave probe` and no `autosave recover` subcommand. PER removed both CLI forms (persistence/autosave-recovery.md §4.2): `cmd:autosave.probe` needs `host.clock`, which the `cli` actor never holds, and `cmd:autosave.recover` needs a recovery list that only a host probe fills. A user recovers a crashed store with `project open <path>` (§4.2), which runs `cmd:project.open` with `mode: ReadWrite`. That opens the project at the heads of its last committed batch with `recovery_pending` set, which is the Keep action (REQ-PER-072). Its exits are the exits of `project open`: `err:store.locked`, `err:store.corrupt`, `err:store.not_found` and `err:store.unsupported_format` exit 4 (§3 row 4); `err:project.limit_exceeded`, `err:project.opening` and `err:project.already_open` exit 2 |
| `autosave flush <project>` | `cmd:autosave.flush` (PER): writes an `Autosave` checkpoint with a sync and leaves the saved heads unchanged. It is the headless form of an explicit durable pass; it needs the namespace write right of `autosave` (MCP security.md M-1), which the Human base rights contain, and no `host.*` capability. Exit 0 when applied |
| `watch [--uri <uri>]... [--kind <k>]...` | `subscribe`, in-process only: a streaming loop over the events of the CLI's own runtime, NDJSON to stdout, until SIGINT (exit 5). It does not observe other processes (DEF-AUTO-R1-019, ADR-0811) |
| `script [--script <file>]... [--script-param <name>=<value>]... [--shell]` | `cmd:script.run` per file and the shell session (`editor/pixel/classic-gaps/scripting.md` §7); `script rescan` is `cmd:script.rescan` and `script list` is `qry:script.list` |
| `extension install <file>`, `extension enable <id>`, `extension disable <id>`, `extension uninstall <id> --confirmed`, `extension list` | `cmd:extension.install`, `cmd:extension.set_enabled`, `cmd:extension.uninstall`, `qry:extension.list` (`editor/pixel/classic-gaps/extensions.md` §3.3) |
| `mcp --stdio` | MCP over stdio (mcp/hosting.md §2.2) |
| `mcp --http 127.0.0.1:<port>` | MCP over Streamable HTTP (mcp/hosting.md §2.1); the discovery file is written. The address must be loopback (MCP REQ-MCP-031, exit 6 otherwise) |

`sim run` has no `--sim` and no `--record` option: the source is the asset or scene, and the run is the sandbox
`cmd:sim.init` followed by `cmd:sim.step` (PHY). A recording is not a CLI output in version 1.

### 4.6 Export

`export` is the headless form of the generic `export` tool and carries the classic-equivalent options of §5. Its
options are `--document`, `--profile-id <id>` (the export profile, MCP generic-tools.md §12) and the options of §5. It has
`--include-unaccepted` (default off), which sets the `include_unaccepted` field of `cmd:export.compile` (MCP generic-tools.md
§12). The `cli` actor holds `export.unaccepted` as a Human base right (capabilities.md §3.2; it is not a `host.*` capability),
so the flag is honoured for this actor. Without the flag, a compile that meets an asset whose `ExportMeta.acceptance` is not `Accepted` is refused with `err:export.unaccepted_source` and nothing is exported (compile-pipeline.md §4.1 step 2a; it does not filter).
No CLI run holds a profile, so no profile keeps unaccepted assets out: the only barrier is the default-off flag, and a run
that passes `--include-unaccepted` exports them (ADR-0816).

Writes are atomic: the output goes to a temporary file in the target directory and is renamed on success (REQ-AUTO-011).

### 4.7 Identifiers without a CLI success path

Every `cmd:` and `qry:` identifier is runnable through `cmd` or `query`, except the identifiers of this table. Each row
states the outcome that replaces success; no other identifier is refused for registry reasons.

| Identifiers | Outcome | Exit | Error |
|---|---|---|---|
| `cmd:app.tick`, `cmd:effect.result`, `cmd:autosave.probe`, `cmd:agent.pair_browser`, `cmd:agent.unpair_browser`, `qry:agent.bridge`, `qry:agent.audit` | Host-only (mcp/tool-generation.md §8). The CLI registry omits them, so each is reported as an unknown identifier | 1 | none (usage error) |
| `cmd:agent.open`, `cmd:agent.close` | The decoder of mcp/tool-generation.md §5 runs on the payload. The host-filled fields (`profile`, `scope`, `token_record`, `replica` and `branch_name` of `AgentOpenPayload`; `session` of the close) cannot be supplied from the command line, so the payload is refused before the transition | 1 | `err:agent.invalid_arguments` (details `field`) |
| `cmd:script.open_folder`, `cmd:extension.open_folder` | Host-only (mcp/tool-generation.md §8): they reveal the host's file system, so the CLI registry omits them and each is reported as an unknown identifier | 1 | none (usage error) |
| `cmd:autosave.run` | Refused for the `cli` actor, which holds no `host.clock` (§4.5) | 6 | `err:permission.denied`, no details |

## 5. Classic-equivalent options (provisional)

Scripting parity is by the `script` subcommand (§4.5, ADR-1244; `editor/pixel/classic-gaps/scripting.md` §7), the SDK and MCP (ADR-1237). The CLI flags below mirror the command-line options of
The classic command line as documented in the reference editor's command-line documentation (no address kept; retrieved 2026-12-07). Their meanings are the meanings of the
eidovra commands they drive. The table is provisional until PXL part D fixes the file-option semantics (ADR-0807); a
row marked *deviation* is recorded in the parity matrix.

| Classic option | eidovra form | Semantics |
|---|---|---|
| `-b`, `--batch` | `--batch` (accepted; the default) | Headless run (headless.md §1) |
| `--save-as <file>` | `export --save-as <file>` | Save the composite of the sprite in the format of the extension (PNG first; formats listed by EXP) |
| `--palette <file>` | `export --palette <file>` | Replace the palette of the sprite from a palette file (RAS palette import, ADR-0355) |
| `--scale <factor>` | `export --scale <n or n/d>` | Nearest-neighbour scale (EXP) |
| `--color-mode rgb|grayscale|indexed` | `--color-mode rgba|gray|indexed` | `rgb` is spelled `rgba` (RAS mode names); *deviation*: `rgb` accepted as an alias for one major version |
| `--dithering-algorithm none|ordered|old` | `--dithering none|ordered|error-diffusion` | `old` maps to integer error diffusion (ADR-0357); *deviation* in the name only |
| `--dithering-matrix bayer8x8|bayer4x4|bayer2x2|<id>` | `--dithering-matrix <name>` | Bayer matrices (ADR-0357), or the id `publisher/name#id` of an enabled extension matrix (REQ-PXL-1030, ADR-1241) |
| `--script <file>`, `--script-param <name>=<value>` | `script --script <file> [--script-param <name>=<value>]...` | Runs `cmd:script.run` for each file in the order given; the parameters become `app.params` (REQ-PXL-1015, `editor/pixel/classic-gaps/scripting.md` §7); the exit codes are those of that section on the table of §3 |
| `--shell` | `script --shell` | The interactive session of REQ-PXL-1016; `--script-grant <capability>` (repeatable) names the capabilities a headless run holds, none by default (`editor/pixel/classic-gaps/scripting.md` §1.2, §7) |
| `--oneframe` | `--frame-range 0,0` | Only the first frame (the inclusive range of §5 `--frame-range`) |
| `--export-tileset` | `export --tilesets` | Tileset export (PXL part D) |
| `--sheet <file>` | `export --sheet <file>` | Sprite sheet image, written by the same `export` command (there is no `export sheet` subcommand) |
| `--data <file>` | `export --data <file>` | Metadata written with `--sheet`; `--data -` writes to stdout, which requires `--json` to be off |
| `--format json-hash|json-array` | `--format json-hash|json-array` | Metadata layout (default `json-hash`) |
| `--sheet-type horizontal|vertical|rows|columns|packed` | `--sheet-type <t>` | Frame arrangement. The default is `horizontal` (ADR-0807; PXL part D may change it by a later decision, which then changes this row) |
| `--sheet-pack` | `--sheet-type packed` | Packing algorithm; *deviation*: the flag is an alias of `packed` |
| `--sheet-width|--sheet-height|--sheet-columns|--sheet-rows <n>` | same | Fixed dimensions |
| `--border-padding|--shape-padding|--inner-padding <n>` | same | Padding around, between and inside frames |
| `--extrude` | `--extrude` | Duplicate edge pixels by one |
| `--split-layers` | `--split-layers` | One output per layer. *Deviation*: in the classic command line the flag applies to the next file argument by position; here it is an option of the export command, so argument order has no meaning. |
| `--split-tags`, `--split-slices`, `--split-grid` | same | As above, per tag, slice or grid cell |
| `--layer <name>` / `--import-layer <name>` | `--layer <name>` | Only the named layer (repeatable) |
| `--all-layers` | `--all-layers` | Include hidden layers |
| `--ignore-layer <name>` | `--ignore-layer <name>` | Exclude a layer |
| `--tag <name>` / `--frame-tag <name>` | `--tag <name>` | Frames of a tag |
| `--frame-range from,to` | `--frame-range <from>,<to>` | Inclusive frame range |
| `--slice <name>` | `--slice <name>` | Crop to a slice |
| `--crop x,y,w,h` | `--crop x,y,w,h` | Crop to a rectangle (raster pixels, ARCH units) |
| `--ignore-empty` | `--ignore-empty` | Skip empty frames and cels |
| `--merge-duplicates` | `--merge-duplicates` | Merge identical frames in the sheet |
| `--trim` | `--trim` | Trim each image |
| `--trim-sprite` | `--trim-sprite` | Trim the whole sprite |
| `--trim-by-grid` | `--trim-by-grid` | Trim to grid boundaries |
| `--filename-format <fmt>` | same | Placeholders `{layer}`, `{frame}`, `{tag}`, `{slice}` (EXP) |
| `--tagname-format <fmt>` | same | Tag name template in metadata |
| `--list-layers`, `--list-layer-hierarchy`, `--list-tags`, `--list-slices` | `err:agent.unsupported_option`, exit 1 | Listing is not a CLI form in version 1; the message points to `query` with the asset summary query (DATA `qry:asset.*`) |
| `-v`, `--verbose`, `--debug` | `--log-level info|debug` | Diagnostics |
| `-p`, `--preview` | `--dry-run` | Show effects, do not execute |
| `--version`, `-?`, `--help` | `version`, `--help` | |
| `--noinapp` | `--noinapp` (accepted in any position) | The classic command line's Steam option (no Steam connection, no "in game" status, no playtime). This product has no launcher presence, so the flag changes nothing and the exit code stays 0; `--batch` has the same effect (ADR-1231; PXL `classic/part-d.md` REQ-PXL-988) |
| `--power-of-two-size` | `export --power-of-two-size` | Round the sheet width and height up to powers of two (`SpriteSheetOptions.power_of_two`, ADR-1232; PXL `sheets/index.md` §2.9, REQ-PXL-987) |

Per-file option repetition, positional file semantics and the `--ui` flag are not provided; each is a usage error with a
message naming the replacement.

### REQ-AUTO-006 — Every classic option in the table is mapped or refused
- **Statement:** Every option row of §5 is either implemented with the stated meaning or refused with `err:agent.unsupported_option` (exit 1), and no option is silently ignored.
- **Priority:** must

#### AC-AUTO-006.1 — No silent ignore
- **Criterion:** For each option row of §5 that is implemented, a test run with the option set to a non-default value changes the output in the expected way; for each refused row, the run exits with code 1 and the error code that the row names (for example `err:agent.unsupported_option`). Zero silent ignores over the table.
- **Verification:** integration (TEST-AUTO-006)
- **Class:** exact

```test
kind := integration.
given := [fixture("cli-classic-option-table", 1), implemented_rows(cli_option_table), refused_rows(cli_option_table)].
do := [run_with_non_default_value(implemented_row), run_refused_option(refused_row)].
expect := [output_changed_as_row_states(implemented_row), exit_code(refused_row) == 1, error_code(refused_row) == row_error_code(refused_row), silent_ignores == 0].
```

## 6. Batch files

### 6.1 Format

One JSON object per line (NDJSON), UTF-8, LF line endings. Each line is one of:

| Line shape | Meaning |
|---|---|
| `{"cmd": "layer.create", "payload": {...}}` | one command (commands.md §2 J1–J7) |
| `{"query": "job.get", "payload": {...}}` | one query |
| `{"tool": "render_preview", "arguments": {...}}` | one generic tool call (MCP generic-tools.md) |
| `{"cmd": "...", "payload": {...}, "dry_run": true}` | a command with dry run |

Blank lines are ignored. Comment lines are not part of the format. A line that is not one JSON object is a usage error
reported with its line number. `"tool"` lines carry the MCP argument object, which has no session key (the session is carried by the connection, ADR-0815); a batch run never acts for an agent session.

### 6.2 Semantics

| Rule | Statement |
|---|---|
| BF-1 | Lines are applied in file order, one envelope per line (non-atomic by default). |
| BF-2 | `--stop-on-error` is the default; `--continue` runs every line. |
| BF-3 | `--atomic` puts all `cmd` lines in one flat `cmd:txn.apply` (ARCH; no nested transaction). `query` and `tool` lines are refused in atomic mode (exit 1). The list holds at most 4096 commands, the ARCH limit of one flat transaction; the commands run on the `cli` actor's branch binding (agent-sessions.md §5.1, rulings R4.2), so no checkout entry is added. |
| BF-4 | Each line produces one result line on stdout (NDJSON): the outcome or the error, with `line` and `exit` fields. |
| BF-5 | The exit code of the run is the code of the first outcome in the precedence order of §3 (8, 6, 7, 4, 3, 1, 2, 9, 5, 0) among the failing lines of the run, or 0 if no line failed. Under `--stop-on-error` the run stops at the first failing line (BF-2), so that line's code is the run's code. Under `--continue` every failing line counts. |

### REQ-AUTO-004 — Batch results are ordered and complete
- **Statement:** The batch produces exactly one result line per input line, in input order, and applies lines in order under the stop rule of BF-2.
- **Priority:** must

#### AC-AUTO-004.1 — One result per line; first failure decides the exit code
- **Criterion:** For 200 generated batch files of 1 to 500 lines with one failing line at a random index, the result file has the number of lines equal to the input (with `--continue`) or to the failing index plus one (with `--stop-on-error`), in input order. For 100 files with two failing lines whose exit codes differ, under `--continue` the run exit code is the one earlier in the precedence order of cli.md §3 (for example a precondition failure, exit 3, on an earlier line and a permission refusal, exit 6, on a later line give 6); under `--stop-on-error` the later line is never applied and the run exit code is the earlier line's. Zero violations.
- **Verification:** integration (TEST-AUTO-004)
- **Class:** exact

```test
kind := integration.
given := [generated(200, batch_file(lines(1, 500), one_failing_line(random_index))), generated(100, batch_file(two_failing_lines(exit_codes_differ)))].
do := [run_batch(file, continue), run_batch(file, stop_on_error)].
expect := [result_lines_continue == input_lines, result_lines_stop_on_error == failing_index + 1, result_lines_in_input_order == true, run_exit_code_continue == first_by_precedence(exit_codes_of_failing_lines), later_line_applied_stop_on_error == false, run_exit_code_stop_on_error == exit_code_of_earlier_failing_line, violations == 0].
```

### REQ-AUTO-005 — Atomic batch is one transaction
- **Statement:** With `--atomic`, either every command line applies or none does, and the undo history gains one revision for the batch.
- **Priority:** must

#### AC-AUTO-005.1 — All or nothing
- **Criterion:** For 500 generated atomic batches with one failing command at index i, the document hash after the run equals the hash before, and the failing line is reported with exit 2. For successful batches the revision count increases by exactly 1. Zero violations.
- **Verification:** integration (TEST-AUTO-005)
- **Class:** exact

```test
kind := integration.
given := [generated(500, atomic_batch(failing_command_at_index(random_index))), successful_atomic_batch].
do := [run_atomic_batch(batch)].
expect := [document_hash_after == document_hash_before, failing_line_exit_code == 2, revision_count_after_successful == revision_count_before_successful + 1].
```

## 7. Output and streaming

- With `--json`, stdout carries exactly one JSON value per invocation and nothing else; diagnostics go to stderr.
- A paged result (`revisions diff`, which pages at 1000 entries, MCP generic-tools.md §9) is one JSON array of page objects, `[{"entries": [...], "nextCursor": "..."}, ...]`, in page order. The array is the one value. Without `--json` each page is printed as text in order.
- Batch and `watch` produce NDJSON, one object per line, flushed after each line, with `--json` or without it. Their NDJSON is the only multi-value output, and it is named in this table.
- Text mode is for people: its wording is not part of the interface and may change; its exit codes are.

### REQ-AUTO-002 — CLI JSON equals MCP structured content for queries and dry runs
- **Statement:** For every query, and for every dry run of a command whose outcome contains no id allocated by the caller, the `--json` output of the CLI equals the `structuredContent` of the MCP tool with the same arguments on the same state (byte-equal canonical JSON). Applied outcomes are not compared, because they carry ids allocated from the caller's replica and actor (DEF-AUTO-R1-006).
- **Priority:** must

#### AC-AUTO-002.1 — Equality with MCP for queries and dry runs
- **Criterion:** For every generated query tool and every generated command tool in dry run, and 200 random argument sets each, the CLI JSON and the MCP `structuredContent` are byte-equal after canonicalization, on the same state. Zero differences.
- **Verification:** integration (TEST-AUTO-002)
- **Class:** exact

```test
kind := integration.
given := [generated(200, query_tool_arguments), generated(200, dry_run_command_tool_arguments)].
do := [run_cli_json(tool, arguments), call_mcp_tool(tool, arguments)].
expect := [bytes_equal(canonical(cli_json), canonical(structured_content))].
```

### REQ-AUTO-001 — Every command and query is reachable from the CLI
- **Statement:** Every `cmd:` and `qry:` identifier is runnable through `cmd` or `query` (or is host-only and refused with exit 1 as an unknown identifier), with the payload accepted from JSON.
- **Priority:** must

#### AC-AUTO-001.1 — Full reachability
- **Criterion:** For every identifier of the registry that §4.7 does not list, `schema <id>` succeeds, and `cmd`/`query` with a generated valid payload exits 0 or 2 (typed error), never 1 for a valid payload and never 8. For each identifier that §4.7 lists, the run exits with the code and error that its row gives, in 100 of 100 runs. Zero exceptions outside §4.7.
- **Verification:** integration (TEST-AUTO-001)
- **Class:** exact

```test
kind := integration.
given := [registry_identifiers_not_listed_in_4_7, generated(1, valid_payload_for_each_identifier), identifiers_listed_in_4_7, runs(100)].
do := [schema(identifier), run_cmd_or_query(identifier, valid_payload), run_cmd_or_query(listed_identifier, 100)].
expect := [schema_exit_code(identifier) == 0, exit_code(valid_payload_run) == 0 or exit_code(valid_payload_run) == 2, exit_code(valid_payload_run) \== 1, exit_code(valid_payload_run) \== 8, exit_code(listed_run) == row_exit_code(listed_identifier), error_code(listed_run) == row_error_code(listed_identifier), matching_runs(listed_identifier) == 100, exceptions_outside_4_7 == 0].
```

#### AC-AUTO-001.2 — Document subcommands run the PER commands
- **Criterion:** In 100 runs each, `document activate` of an open document exits 0 and the `active_document` of `qry:app.status`, read by a second line of the batch of §6 in the same run, names it, of a closed document exits 2 with `err:document.not_open`; `document revert --confirmed` of a dirty document exits 0 and the document hash equals the saved head's, of a clean document exits 2 with `err:document.not_dirty`; and `document revert` without `--confirmed` exits 4 with `err:store.confirmation_required` and an unchanged document hash. Zero deviations.
- **Verification:** integration (TEST-AUTO-018)
- **Class:** exact

```test
kind := integration.
given := [runs_per_case(100), open_document(document), closed_document(document), dirty_document(document), clean_document(document)].
do := [batch([cmd:document.activate(open_document), qry:app.status()]), cmd:document.activate(closed_document), cmd:document.revert(dirty_document, confirmed), cmd:document.revert(clean_document, confirmed), cmd:document.revert(document, unconfirmed)].
expect := [exit_code(activate_open) == 0, active_document_read_by_status == open_document, exit_code(activate_closed) == 2, error_code(activate_closed) == "document.not_open", exit_code(revert_dirty_confirmed) == 0, document_hash_after(revert_dirty_confirmed) == saved_head_hash(dirty_document), exit_code(revert_clean_confirmed) == 2, error_code(revert_clean_confirmed) == "document.not_dirty", exit_code(revert_unconfirmed) == 4, error_code(revert_unconfirmed) == "store.confirmation_required", document_hash_after(revert_unconfirmed) == document_hash_before(revert_unconfirmed)].
```

### REQ-AUTO-013 — CLI commands allocate CommandIds from the project history under the write lock
- **Statement:** A writing CLI run is the actor `cli` and takes its first CommandId as one more than the highest CommandId recorded for `cli` in the project's history, read after the write lock is taken; each further command of the run takes the next id. The CommandId of each applied command is recorded with its revision by PER (DEF-PER-R11-860). No two writing runs against one project ever produce an equal (actor, CommandId) pair.
- **Priority:** must

#### AC-AUTO-013.1 — No duplicate (actor, CommandId) across runs
- **Criterion:** For 100 sequential runs and 20 concurrent runs (each with 5 commands) against one project, all (actor, CommandId) pairs in the history are distinct, the ids of each run are consecutive, and each run's first id is one more than the previous run's last id. Zero duplicates.
- **Verification:** integration (TEST-AUTO-013)
- **Class:** exact

```test
kind := integration.
given := [project(one), runs_sequential(100), runs_concurrent(20), commands_per_run(5)].
do := [run_writing_cli_sequentially(100, 5), run_writing_cli_concurrently(20, 5)].
expect := [pairs_distinct(history_actor_command_pairs) == true, duplicate_pairs == 0, ids_consecutive_per_run == true, first_id(run) == last_id(previous_run(run)) + 1].
```

### REQ-AUTO-010 — Withdrawn
- **Statement:** Withdrawn. The CLI's agent-session subcommands and the `--actor` option of the first draft are removed (ADR-0811); the replacement requirements are REQ-AUTO-013 and cli.md §2 and §4.3. The identifier is kept so that the number is not reused.
- **Priority:** must

## 8. Exit-code and error behaviour

Usage errors (exit 1) are printed with the flag name and the expected form. Command errors (exit 2) print the
`CommandError` text (ARCH E2 message) and, with `--json`, the full error object. The CLI never prints a file system
path outside the project in a message (commands.md E2).

### REQ-AUTO-003 — Exit codes match the table, with the precedence rule
- **Statement:** Each run exits with the code of cli.md §3 for its outcome; when several outcomes apply, the first in the precedence order of cli.md §3 decides. The code is the same on every platform for the same outcome.
- **Priority:** must

#### AC-AUTO-003.1 — Outcome to code table
- **Criterion:** For 500 generated runs covering each outcome of cli.md §3 (success, usage error, command error, precondition failure, I/O failure, interrupt, refusal, unreachable host, job timeout, and no project open, which exits 1), the exit code equals the table entry. Zero deviations on Windows, macOS and Linux.
- **Verification:** integration (TEST-AUTO-003)
- **Class:** exact

```test
kind := integration.
given := [generated(500, run_covering_each_outcome(["success", "usage_error", "command_error", "precondition_failure", "io_failure", "interrupt", "refusal", "unreachable_host", "job_timeout", "no_project_open"])), platforms(["windows", "macos", "linux"])].
do := [run_cli(generated_run, platform)].
expect := [exit_code(run) == table_exit_code(outcome_of(run)), deviations == 0].
```

#### AC-AUTO-003.2 — Precedence and job timeout
- **Criterion:** For 200 generated runs that produce two outcomes at once (for example a permission refusal, exit 6, and a precondition failure, exit 3), the exit code is the one earlier in the precedence order of §3 (6 here). A run with `--timeout-ms 0` whose job is running exits 9 and prints the job id, in 100 of 100 runs. Zero violations.
- **Verification:** integration (TEST-AUTO-003)
- **Class:** exact

```test
kind := integration.
given := [generated(200, run_with_two_outcomes_at_once), runs(100, run_with_timeout_zero_and_running_job)].
do := [run_cli(two_outcome_run), run_cli_timeout_zero(running_job_run)].
expect := [exit_code(two_outcome_run) == first_by_precedence(outcome_codes(two_outcome_run)), exit_code(timeout_run) == 9, job_id_printed(timeout_run) == true].
```

## 9. Security

- The CLI runs with the authority of the `cli` actor: Human base rights minus every `host.*` capability, with the `ccr_` credential (ADR-0816). Its file writes
  (`export`, `render --out`) are a documented exception to the containment rule of MCP security.md §5 and of SEC's
  filesystem scope: the trust basis is the user's own explicit path argument in this run. Such a write (a) is atomic
  (REQ-AUTO-011), (b) never follows a symbolic link, junction or reparse point at the final component and refuses a
  reserved device name, with `err:permission.path_refused`, and (c) appends an `ExportWritten` audit record naming the path
  class (`user-named-absolute` or `user-named-relative`) and not the path text. The exception is limited to the CLI actor;
  MCP paths stay contained (security.md §5). The SEC side of the exception is AC-SEC-015.5 (security/filesystem-scope.md, the
  statement of REQ-SEC-015); the AUTO side is AC-AUTO-011.3.
- The CLI cannot act for an agent session: it has no session option, so no CLI run can use or bypass an agent's grants (ADR-0809, ADR-0811, ADR-0816).
- `--payload` may hold secrets only in the form the owner's payload defines; the CLI never prints the payload back in a message.

## 10. Platform

Windows, macOS and Linux: identical grammar. Paths are native paths; project-relative paths in JSON use `/` on every
platform. Exit codes are identical on every platform. The executable is built for the native targets; `wasm32` has no CLI.

## 11. Testing

TEST-AUTO-001 to TEST-AUTO-006, TEST-AUTO-013 and TEST-AUTO-014 in [tests.md](tests.md). The number of the withdrawn CLI agent test is not reused (REQ-AUTO-010).
