# UI interaction and MCP contract tests

Owner: VER. Subsystem index: [index.md](index.md). The application has two external surfaces that
send commands: the graphical interface (UI) and the MCP server (MCP, ADR-0010). Both must reach the
same canonical commands. The tests here check that every surface sends the command its definition
names, that the surfaces change no domain state themselves, and that the MCP tools match the
registry.

## 1. UI interaction tests

### 1.1 Harness

UI tests use `egui_kittest` (its `Harness`, with `get_by_label` to find a widget, `click`, typing
and key input, and `run` to let the frame settle). The egui version of `egui_kittest` is the version
of `egui` in the workspace (lockstep release, [test-kinds-tooling.md](test-kinds-tooling.md) §2).
Tests build the panel under test with a recording command sink:

The test doubles `type:RecordingSink` (every envelope the UI emits, in order) and `type:NullGpu` (every GPU
request, no outputs) are defined in [types.md](types.md).

Rules:

1. The harness is built with accessibility checking on. Disabling it (`with_accessibility_check(false)`)
   is refused by the review checklist.
2. The `wgpu` feature of `egui_kittest` and the GPU adapter are not used. The viewport uses `NullGpu`,
   so UI tests need no GPU and no window.
3. A UI test asserts on `RecordingSink::emitted` and on the state the test passed to the UI. The
   UI is never given a writable state; the state is a shared reference that the test compares before
   and after each action.
4. A test never calls `transition` to check a UI result. The command is the output; applying it is the
   runtime's job and is tested in ARCH.

### 1.2 Surface tests

For each `ui:` element named in the `Surfaces` field of a command (menu entry, shortcut, toolbar
control, panel control), the surface test performs the action through the harness and asserts that
exactly one `CommandEnvelope` is emitted whose command equals the command named by the definition.
A surface that emits no command, or a different one, fails.

A shortcut table test checks that each chord in the shortcut table of the UI maps to one command and
that no two chords for the same platform map to different commands in the same context.

### 1.3 Smoke and full sets

| Set | Contents | Tier |
|---|---|---|
| Smoke | One test per workspace (the start screen, the file menu, the layer panel, the viewport) and the shortcut table test | routine |
| Full | Every surface test, every panel's widget tree snapshot, every shortcut | heavy |

### 1.4 Widget tree snapshots

Each panel's accessibility tree (AccessKit node names, roles and states, without geometry) is an
`insta` snapshot. Geometry is excluded because layout is a visual property tested by the subjective
rubric, not by text comparison.

## 2. MCP contract tests

### 2.1 Tool generation

The MCP server generates one tool per command and one per query from the registry (ADR-0010), plus
the generic tools of MCP (`transaction`, `batch`, subscription tools). The generator is owned by MCP;
the tests here check its output against the rules below.

Each generated tool is read as a `type:ToolContract` with at least one `type:ToolSample` per command
([types.md](types.md)); the tool name follows the MCP naming rule, which MCP owns.

The protocol version is 2025-11-25, the latest published MCP specification at the time of this
document. Its `inputSchema` and `outputSchema` are JSON Schema 2020-12 documents, and a schema with
no `$schema` defaults to 2020-12 ([MCP tools specification](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)).
A release candidate of a later revision (2026-07-28) lifts tool output schemas further. The tests
pin 2025-11-25. When the later revision is final, the protocol version is changed by a new ADR, and
these tests are rerun against it.

### 2.2 Contract checks

The generator emits one test function per `ToolContract` (the function of `TEST-VER-021`), which runs the five checks
below without stopping at the first failure and reports each failure with its check number. The function lives in
`eidovra-conformance`, test binary `tests/integration/main.rs`, module `generated_commands`, and its id is carried
as traceability.md §1 states for generated tests. For every `ToolContract`:

```text
1. meta:   jsonschema(draft202012).validate_meta(input_schema) is Ok, and input_schema.type == "object"
2. sample: for each sample: validate(input_schema, sample.arguments) is Ok;
           decode(sample.arguments) yields a Command whose canonical bytes equal sample.expected_command
3. negative vectors (owner-supplied; at least one per required field and one unknown field):
           validate fails, and the JSON-RPC response has error code -32602 (invalid params)
           and the state hash is unchanged
4. output: if output_schema exists, the result value of every sample validates against it
5. naming: name matches ^[a-z][a-z0-9_]{0,63}$ and is unique in the tool list
```

The validator is the `jsonschema` crate with the `draft202012` entry point, with format assertion
off by default (the crate's default), and with `$ref` resolution limited to the schema's own
`$defs` (no remote references).

### 2.3 Tool list snapshot

The full tool list (names, input schemas, output schemas, in name order) is the `mcp_tools` snapshot
of [golden-snapshot-subjective.md](golden-snapshot-subjective.md) §5. A change to it is a public
surface change and needs its review record.

### 2.4 Transport conformance (heavy)

The heavy tier runs an MCP session over stdio and over the localhost HTTP transport of the native
host. Each session performs: `initialize` with protocol version 2025-11-25; `tools/list`; a
`tools/call` success; a `tools/call` with invalid arguments; and shutdown. The browser pairing
relay (ADR-0010) is tested with a WebSocket client that sends the same sequence through the
pairing token. The test client is a Rust test program; it uses no JavaScript.

## 3. Requirements

### REQ-VER-015 — Every UI surface sends its command and changes no state

- **Statement:** For every surface of a command, the UI emits exactly the command named by its definition; the UI changes no domain state; accessibility is checked for every interactive widget; the UI tests run without a GPU.
- **Priority:** must

#### AC-VER-015.1 — Each surface emits its command

- **Criterion:** For every `ui:` surface named in a command's `Surfaces` field, performing the action emits exactly one envelope whose command equals the named command, in 100 % of surfaces in the heavy tier and in the smoke set of the routine tier.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("surfaces", "every ui: surface named in a Surfaces field, heavy tier"), fixture("smoke-set", "routine tier"), panel(P), sink("RecordingSink")].
do := [act(S)].
expect := [array.len(emitted(Sink)) == 1, command(array.at(emitted(Sink), 0)) == ver.named_command(S)].
```

#### AC-VER-015.2 — No UI action changes domain state

- **Criterion:** For every surface test, the state passed to the UI is equal in canonical encoding before and after the action and after `run`, in 100 % of tests; the UI emits envelopes only.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("surface-tests", "every surface test"), fixture("ui-state", "the state passed to the UI as a shared reference")].
do := [act(S), run()].
expect := [ver.canonical_bytes(State) == ver.canonical_bytes(ver.state_after_action(S)), ver.canonical_bytes(State) == ver.canonical_bytes(ver.state_after_run(S)), array.len(ver.non_envelope_outputs(S)) == 0].
```

#### AC-VER-015.3 — Every interactive widget is named

- **Criterion:** The harness's accessibility check passes for every panel in the full set, and it reports zero interactive widgets without an accessible name, in 100 % of panels.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("panels", "the full set")].
do := [ver.accessibility_check(P)].
expect := [ver.accessibility_check(P) == Passed(), array.len(ver.unnamed_interactive_widgets(P)) == 0].
```

#### AC-VER-015.4 — Shortcut table is consistent

- **Criterion:** Every chord in the shortcut table maps to exactly one command in its context, and no chord for one platform maps to two commands in one context, checked over the full table with zero conflicts.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, shortcut_entry,
        holds(array.len(ver.commands_bound(chord(E), platform(E), context(E))) == 1))
    & all(A, shortcut_entry, all(B, shortcut_entry,
        holds(chord(A) == chord(B) and platform(A) == platform(B) and context(A) == context(B))
        => holds(command(A) == command(B)))).
evidence := [exhaustive, exhaustive].
```

#### AC-VER-015.5 — UI tests run without a GPU

- **Criterion:** The UI test binaries are built without the `wgpu` feature of `egui_kittest` and without a GPU adapter, and the `NullGpu` double receives every GPU request of the viewport tests; the static check of the test configuration finds zero GPU feature flags in the UI test targets.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ui-test-targets", "every UI test binary as the test configuration builds it"), fixture("viewport-tests", "every viewport test, run with the NullGpu double")].
do := [build(B), run(ViewportTests, NullGpu())].
expect := [array.contains(feature_flags(B), "egui_kittest/wgpu") == false, gpu_adapters_used(B) == 0, gpu_requests_received_by_another_receiver == 0, array.len(gpu_feature_flags(ui_test_targets)) == 0].
```

### REQ-VER-016 — MCP tools match the registry and the protocol

- **Statement:** Every generated tool has a schema that validates against the JSON Schema 2020-12 meta-schema, accepts its success samples and rejects its invalid arguments with the protocol error code and no state change; the tool list is snapshot-stable; the transports complete a session of the protocol version pinned in §2.1.
- **Priority:** must

#### AC-VER-016.1 — Input and output schemas are valid draft 2020-12

- **Criterion:** For every tool, `input_schema` validates against the draft 2020-12 meta-schema and has `type` equal to `object`, and every `output_schema` validates against the meta-schema, in 100 % of tools.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("tool-list", "every tool with its input_schema and every output_schema")].
do := [jsonschema.validate_meta(input_schema(T)), jsonschema.validate_meta(output_schema(T))].
expect := [jsonschema.validate_meta(input_schema(T)) == Ok(), ver.schema_type(input_schema(T)) == "object", ( output_schema(T) == None() or jsonschema.validate_meta(output_schema(T)) == Ok() )].
```

#### AC-VER-016.2 — Success samples round-trip to their commands

- **Criterion:** For every tool and every sample, the arguments validate against `input_schema` and decode to the command whose canonical bytes equal `expected_command`, in 100 % of samples.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("tool-list", "every tool"), fixture("tool-samples", "every success sample of every tool")].
do := [jsonschema.validate(input_schema(T), arguments(S)), decode(arguments(S))].
expect := [jsonschema.validate(input_schema(T), arguments(S)) == Ok(), ver.canonical_bytes(decode(arguments(S))) == expected_command(S)].
```

#### AC-VER-016.3 — Invalid arguments are rejected without state change

- **Criterion:** For every tool, every negative vector (at least one per required field and one unknown field) fails validation or returns the error code -32602, and the state hash after the call equals the hash before, in 100 % of vectors.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("tool-list", "every tool"), fixture("negative-vectors", "at least one per required field and one unknown field, for every tool")].
do := [ver.call_tool(T, V)].
expect := [( jsonschema.validate(input_schema(T), V) \== Ok() or ver.error_code(ver.call_tool(T, V)) == -32602 ), ver.state_hash_after(T, V) == ver.state_hash_before(T, V)].
```

#### AC-VER-016.4 — Tool names follow the rule and are unique

- **Criterion:** Every tool name matches `^[a-z][a-z0-9_]{0,63}$`, names are unique in the list, and the list equals the `mcp_tools` snapshot, in 100 % of tools.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("tool-list", "the tool name list of the server"), fixture("snapshot", "mcp_tools")].
do := [ver.list_tools()].
expect := [str.matches(name(T), "^[a-z][a-z0-9_]{0,63}$"), array.has_repeat(ver.tool_names()) == false, ver.list_tools() == ver.snapshot("mcp_tools")].
```

#### AC-VER-016.5 — Output values validate

- **Criterion:** For every sample of a tool with an `output_schema`, the structured result of the call validates against the schema, in 100 % of samples.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("tool-list", "every tool with an output_schema"), fixture("tool-samples", "every sample of those tools")].
do := [ver.call_tool_sample(T, S)].
expect := [jsonschema.validate(output_schema(T), structured_result(ver.call_tool_sample(T, S))) == Ok()].
```

#### AC-VER-016.6 — Transports complete a session

- **Criterion:** The stdio transport and the localhost HTTP transport each complete the session of §2.4 with the pinned protocol version, with zero protocol errors, and the browser pairing relay completes the same session through a valid pairing token and refuses a session without one, in 100 % of runs.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("transport", "stdio"), fixture("transport", "localhost HTTP"), fixture("transport", "browser pairing relay with a valid pairing token"), fixture("transport", "browser pairing relay without a pairing token")].
do := [session(T, "2025-11-25")].
expect := [ver.protocol_error_count(session(StdioOrHttp, "2025-11-25")) == 0, ver.session_completes(session(RelayWithToken, "2025-11-25")), ver.is_refused(session(RelayWithoutToken, "2025-11-25"))].
```

#### AC-VER-016.8 — Pairing tokens are single-use, expiring and origin-bound

- **Criterion:** For the browser pairing relay, in 100 % of attempts: a second use of a pairing token is refused with the protocol error, a token presented after its expiry is refused, and a connection whose Origin header is not on the pairing allowlist is refused before any `initialize`; each refusal leaves the state hash unchanged.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [fixture("transport", "browser pairing relay"), fixture("attempt", "second use of a pairing token"), fixture("attempt", "a pairing token presented after its expiry"), fixture("attempt", "a connection whose Origin header is not on the pairing allowlist")].
do := [present(Attempt)].
expect := [ver.refusal_error(SecondUse) == ProtocolError(), ver.is_refused(Expired), ver.is_refused(ForeignOrigin), ver.initialize_requests_received(ForeignOrigin) == 0, ver.state_hash_after(Attempt) == ver.state_hash_before(Attempt)].
```

#### AC-VER-016.7 — The protocol version is pinned

- **Criterion:** The protocol version constant in the MCP server and the version in the test client are both `2025-11-25`, and the version is recorded in an ADR before any change, checked by the static check on each stack.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(ver.protocol_version("MCP server") == "2025-11-25" and ver.protocol_version("test client") == "2025-11-25")
    & all(C, protocol_version_change,
        holds(array.len(ver.adrs_recording(C)) >= 1 and ver.adr_precedes_change(C))).
evidence := [static("the MCP server source and the test client source"), static("the ADR record on each stack")].
```

## 4. Invariants

INV-VER-005 is in [invariants.md](invariants.md); the MCP-specific invariant (tool list equals
registry) is checked by AC-VER-016.4.

## 5. Types

`RecordingSink`, `NullGpu`, `ToolContract` and `ToolSample` are defined in [types.md](types.md).
`CommandEnvelope` and `Command` are defined by ARCH; `GpuRequest` is defined by REN.

## 6. Error behaviour

- A UI test whose expected command is not emitted fails with the emitted list printed in canonical
  form. A UI test that times out in `run` fails; the harness never retries a frame.
- An MCP contract failure prints the tool name, the sample index and the validator's message.

## 7. Edge cases

- A command with two surfaces (for example a menu entry and a shortcut) is tested once per surface;
  both must emit the same envelope shape.
- A tool with no success sample is a failure of AC-VER-014.5 for that command.
- An MCP call with a valid payload but an unknown pairing token fails the transport test with the
  protocol error, never with a success.

## 8. Platform considerations

UI tests run on native targets. The browser build's UI is tested by the same UI tests on native
(the code is shared, contracts §1) plus the wasm conformance corpus for the core. MCP transports
other than stdio and HTTP are out of this file's scope.

## 9. Security considerations

Invalid arguments are the attack surface of MCP. The negative vectors cover unknown fields, wrong
types, oversize strings and pairing-token absence; the `mcp_frame` fuzz target
([fuzzing.md](fuzzing.md) §2) covers framing. MCP reads no resources outside the sandbox the SEC area
defines.

## 10. Interaction behaviour

The UI tests drive the UI with synthetic input (click, type, key) and assert on emitted commands.
No test drives a real window or a real pointer.

## 11. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-024` and `TEST-VER-025` (UI), `TEST-VER-021` and
`TEST-VER-022` (MCP contracts), `TEST-VER-023` (transport session and pinned version).

## 12. Limits

- MCP tool name: at most 64 characters, pattern `^[a-z][a-z0-9_]{0,63}$`.
- Negative vectors: at least one per required field and one per unknown field.
- Widget tree snapshots: names, roles and states only.
