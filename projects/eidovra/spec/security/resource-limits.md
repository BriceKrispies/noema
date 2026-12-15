# Resource limits as a security control

Owner: SEC. Index: [index.md](index.md). The limits here are the security ceilings of untrusted input and of work
requested by untrusted actors. Owners state their own working limits (PXL §10, DATA `limits.md`, SYN `ResourceLimits`,
PERF budgets); each owner's value must be at most the ceiling set here, and a conflict is a deficiency against the owner.
Decisions: [ADR-1005](../decisions/ADR-1005.md) (fuel and byte budgets are deterministic, never wall-clock),
[ADR-1006](../decisions/ADR-1006.md) (untrusted parsers allocate only after a bound is checked).

## 1. Principles

1. Every limit of the core is a count, a number of bytes or fuel units. No core limit is a duration, because the core reads
   no clock (contracts §8) and a time limit would make results depend on the machine. Edge deadlines (header read, body
   read, unpaired idle) are boundary policy of the host edge, named and valued in host-hardening.md §6, and they never
   enter the core.
2. A bound is checked before the memory it protects is allocated (PXL §10 applies this rule to all nine of its limits).
3. Exceeding a limit is an ordinary typed error (contracts §16). It never panics, never truncates silently and never
   produces a partial value that a caller could mistake for a complete one.
4. Limits are the same on native and browser builds (contracts §10). A browser build has the same ceilings; its
   memory budget is additionally bounded by the wasm32 linear memory maximum (supply-chain-and-wasm.md §4).

## 2. Ceilings

### 2.1 Input and object sizes

| Name | Value | Applies to | Enforced by |
|---|---|---|---|
| `INPUT_BYTES_MAX` | 268,435,456 (256 MiB) | any `.pxl`/`.pixel-editor`, PNG or GIF byte input | the decoder's first step |
| `COMMAND_PAYLOAD_BYTES_MAX` | 4,194,304 (4 MiB) | canonical JSON of one command (DATA `MAX_COMMAND_PAYLOAD_BYTES`) | command ingestion |
| `OBJECT_BYTES_MAX` | 67,108,864 (64 MiB) | one encoded store object (DATA `MAX_OBJECT_BYTES`) | object decoding |
| `FRAME_MESSAGE_BYTES_MAX` | 4,194,304 (4 MiB) | one bridge or pairing frame (MCP) | frame reader |
| `HTTP_HEADER_BYTES_MAX` | 16,384 | HTTP header section | HTTP parser |
| `PATH_BYTES_MAX` | 1,024 | any relative path (filesystem-scope §2) | `contain` step 2 |
| `PATH_COMPONENT_BYTES_MAX` | 255 | one path component | `contain_text` step 2 |
| `SYN_SOURCE_BYTES_MAX` | 16,777,216 (16 MiB) | one synthesis source text (SYN `parse_gen`, `check_gen`) | SYN parser, before parsing |
| `COMMAND_JSON_DEPTH` | 128 | nesting depth of command and query JSON | the JSON decoder (`MAX_DECODE_DEPTH`) |

### 2.2 Images

| Name | Value | Applies to |
|---|---|---|
| `CANVAS_SIDE_MAX` | 65,535 px | width and height of a decoded sprite, PNG, GIF |
| `PIXELS_PER_FRAME_MAX` | 268,435,456 | `width × height` of one frame, checked as 64-bit multiplication before use |
| `FRAMES_MAX` | 65,535 | frames of an `.pxl` file, GIF image descriptors |
| `CHUNKS_PER_FRAME_MAX` | 1,048,576 | `.pxl` chunks in one frame (PXL §10) |
| `PNG_CHUNKS_MAX` | 4,096 | PNG chunks in one file |
| `PNG_ANCILLARY_BYTES_MAX` | 1,048,576 | sum of ancillary chunk payloads in one PNG |
| `PNG_TEXT_CHUNK_BYTES_MAX` | 65,536 | each `tEXt`, `zTXt` or `iTXt` payload |
| `PNG_PALETTE_ENTRIES_MAX` | 256 | `PLTE` entries |
| `GIF_EXTENSION_BYTES_MAX` | 1,048,576 | sum of all GIF extension payloads (comment, application, plain text) |
| `GIF_APPLICATION_BYTES_MAX` | 65,536 | each application extension payload |

Unknown PNG chunks with the critical bit (uppercase first letter) are refused. Unknown ancillary chunks are skipped and
counted against `PNG_ANCILLARY_BYTES_MAX`.

### 2.3 Decoded output budget

| Name | Value |
|---|---|
| `IMPORT_OUTPUT_BYTES_MAX` | 1,073,741,824 (1 GiB) total decoded pixel and metadata bytes per import job |
| Per-cel decode bound | `w × h × bpp` of the cel (PXL §4.2); a stream producing one byte more is refused |
| PNG `IDAT` bound | total inflated bytes must equal `height × (1 + row_bytes)` of IHDR; any excess is refused |

The import job sums every decoded byte it allocates. The sum is checked before each allocation: an allocation that would
exceed `IMPORT_OUTPUT_BYTES_MAX` is refused with the decoder's limit code.

### 2.5 Session ceilings

These bound what one actor or one session can cause in total. They are counts, checked before the work is done; the
command that would exceed a ceiling is refused and changes nothing. Their refusal is `err:permission.limit_exceeded`
with `limit` set to the name below.

| Name | Value | Counted over | `limit` value |
|---|---|---|---|
| `SESSION_COMMANDS_MAX` | 1,000,000 | accepted commands of one agent session | `session_commands` |
| `SESSION_FUEL_MAX` | 32,000,000,000 units | fuel charged by pure calls of one session (sum of §3.2 budgets) | `session_fuel` |
| `REVISIONS_PER_DOCUMENT_MAX` | 100,000 | retained revisions of one document (PER retention) | `revisions_per_document` |
| `DOCUMENT_ENTITIES_MAX` | 1,000,000 | identifiers in one document, all kinds | `document_entities` |
| `SESSION_DERIVED_BYTES_MAX` | the `DERIVED_BUDGET_NATIVE` or `DERIVED_BUDGET_BROWSER` of PERF (`performance/budgets.md`) | derived-store bytes produced by generator runs of one session | `session_derived_bytes` |

Rules: a ceiling is checked after the command's effects are computed (dry run included) and before the state is
committed. A refused command changes no state. Fuel and derived-byte counters are session state; they are not persisted.

The numeric ceilings of §2.1, §2.3, §2.5 and §3.2 that the criteria and decision tables of this area use are declared here, once each. Each value is the value of the row of the same name in those sections. `SESSION_DERIVED_BYTES_MAX` has no row: its value is the performance budget `DERIVED_BUDGET_NATIVE` or `DERIVED_BUDGET_BROWSER` of PERF, which differs by profile.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.input_bytes_max` | `268435456` | bytes | `REQ-SEC-022` |
| `limit.frame_message_bytes_max` | `4194304` | bytes | `REQ-SEC-022` |
| `limit.http_body_bytes_max` | `4194304` | bytes | `REQ-SEC-022` |
| `limit.import_output_bytes_max` | `1073741824` | bytes | `REQ-SEC-019` |
| `limit.parse_fuel_max` | `2147483648` | units | `REQ-SEC-020` |
| `limit.session_commands_max` | `1000000` | commands | `REQ-SEC-033` |
| `limit.session_fuel_max` | `32000000000` | units | `REQ-SEC-033` |
| `limit.revisions_per_document_max` | `100000` | revisions | `REQ-SEC-033` |
| `limit.document_entities_max` | `1000000` | identifiers | `REQ-SEC-033` |

## 3. Fuel

Fuel is a deterministic count of work. Each metered operation charges the units of §3.1; when the remaining fuel is
insufficient for an operation, the operation is not started and the operation returns the code that §5 gives for it.

### 3.1 Charging rules

| Operation | Charge |
|---|---|
| One input byte read by a decoder | 1 |
| One output byte written by a decoder | 1 |
| One LZW code or DEFLATE symbol group decoded | 64 |
| One structural element (chunk, layer, cel, tag, slice, extension block, GIF descriptor) parsed | 16 |
| One generator node evaluated (SYN graph node) | 1,024 |
| One step of a resumable job (contracts §14) | the job's declared step cost (PERF) |
| One input byte read by a non-job parser (command JSON, query JSON, frame, HTTP header, synthesis source, store object decode) | 1 |
| One element parsed by a non-job parser (JSON value or member, synthesis token group, central directory entry, header line) | 16 |

Every loop of a parser either consumes at least one input byte or charges one of these units (ADR-1016).

### 3.2 Budgets

| Name | Value | Applies to |
|---|---|---|
| `IMPORT_FUEL_MAX` | 4,000,000,000 units | one import job (decode of one file) |
| `GENERATOR_FUEL_MAX` | 1,000,000,000 units | one generator evaluation (SYN `GenerationOutput`); SYN's default `ResourceLimits` must not exceed it |
| `TOOL_FUEL_MAX` | 500,000,000 units | one MCP-initiated command or query that runs a pure job synchronously (MCP limits the call) |
| `PARSE_FUEL_MAX` | 2,147,483,648 units | one call of a non-job parser (command JSON, query JSON, frame, HTTP header, synthesis source, store object decode) |

`PARSE_FUEL_MAX` exceeds the largest charge of a legal input under the byte ceilings: a 4 MiB command payload charges at
most 4,194,304 + 16 × 2,097,152 ≈ 37.7 × 10⁶; a 64 MiB store object charges at most 64 MiB + 16 × 32 MiB ≈ 0.6 × 10⁹;
a 16 MiB synthesis source charges at most 16 MiB + 16 × 8 MiB ≈ 0.15 × 10⁹.

Fuel is a parameter of the pure call (`fuel: u64` in the input), never a global counter. The same input with the same
fuel gives the same result or the same exhaustion point on every platform (contracts §10).

### 3.3 Exhaustion point

The exhaustion point is the first operation whose charge exceeds the remaining fuel. The error details carry
`charged` (units used before the failing operation) and `budget`. Because charging is deterministic, the exhaustion point
of a given input is reproducible and is a regression test (TEST-SEC-020).

## 4. Archives and packs

Archive input (zip) is not read in version 1: no area defines an archive reader, and the archive ceilings of earlier
drafts (`ARCHIVE_ENTRIES_MAX`, `ARCHIVE_ENTRY_BYTES_MAX`, `ARCHIVE_TOTAL_BYTES_MAX`, `ARCHIVE_NESTING_MAX`, the method
and name rules) are withdrawn with REQ-SEC-021 (ADR-1020; DEF-SEC-R11-505). Project packs are read under PER's limits
(`OBJECT_BYTES_MAX`, `PARSE_FUEL_MAX`, `persistence/`), which §2 and §5 already state.

## 5. Mapping of refusals to owner codes

SEC does not define the codes of formats or generators. Each refusal returns the code of the area that owns the decoder
or generator. The mapping is fixed here:

| Refusal | Area | Code (owner) |
|---|---|---|
| `INPUT_BYTES_MAX`, `CANVAS_SIDE_MAX`, `PIXELS_PER_FRAME_MAX`, `FRAMES_MAX`, `CHUNKS_PER_FRAME_MAX` for `.pxl` | PXL | `err:sprite.format_limit_exceeded` (PXL `pxl-chunks.md` §10) |
| Decompressed bytes above a cel's bound (`.pxl`) | PXL | `err:sprite.format_zlib` |
| Any PNG limit, bad PNG structure | PXL (`png-gif.md`) | `err:sprite.format_png_invalid` |
| Any GIF limit or structure failure | PXL (`png-gif.md`) | the GIF code named in `png-gif.md` |
| `IMPORT_FUEL_MAX`, `IMPORT_OUTPUT_BYTES_MAX` | the importing area | its limit code; when none exists, `err:sprite.format_limit_exceeded` |
| `GENERATOR_FUEL_MAX` | SYN | the generator error code of `GenError` (SYN) |
| `OBJECT_BYTES_MAX`, `COMMAND_PAYLOAD_BYTES_MAX` | DATA and ARCH | `err:validate.decode_failed` and `err:app.invalid_payload` |
| `FRAME_MESSAGE_BYTES_MAX`, `HTTP_HEADER_BYTES_MAX` | SEC (edge) | `err:permission.content_type_refused` for type; size refusal closes the connection with 413 and no code |
| `HTTP_BODY_BYTES_MAX` (the edge's `max_body_bytes`, 4 MiB, host-hardening.md §6) | SEC (edge) | size refusal: status 413, no body, no code, the connection is closed, and the decoder is not called (DEF-SEC-R11-506) |
| `PATH_BYTES_MAX` and the path rules | SEC | `err:permission.path_refused` |
| `PARSE_FUEL_MAX` exhaustion of a store object, pack record or recovery scan | PER | `err:store.corrupt` (PER REQ-PER-010, REQ-PER-015) |
| Pack or store object with an unknown version | PER | `err:store.unsupported_format` (REQ-PER-094) |
| `SYN_SOURCE_BYTES_MAX` or `PARSE_FUEL_MAX` exhaustion of a synthesis source | SYN | the SYN parse error code (`GenError`, `_interfaces.md`) |
| `COMMAND_JSON_DEPTH` (`MAX_DECODE_DEPTH`) or `PARSE_FUEL_MAX` exhaustion of command JSON | ARCH | `err:app.invalid_payload` (transition.md §7; `limit` = 128 for depth) |
| `COMMAND_JSON_DEPTH` or `PARSE_FUEL_MAX` exhaustion of query JSON | ARCH | `err:app.invalid_payload`, the decode code of a query envelope (DEF-ARCH-R7-902 asks ARCH to confirm it for `QueryError`) |
| `PARSE_FUEL_MAX` exhaustion of a bridge or pairing frame | SEC (edge) | the refusal of `FRAME_MESSAGE_BYTES_MAX`: the frame is refused and the connection closed with 413 and no code |
| `PARSE_FUEL_MAX` exhaustion of an HTTP header | SEC (edge) | the refusal of `HTTP_HEADER_BYTES_MAX`: the connection is closed with 413 and no code |
| `TOOL_FUEL_MAX` exhaustion of a synchronous MCP-initiated job | ARCH (`job` namespace) | the job fuel-exhaustion code, with details `charged` and `budget` (ARCH defines it, DEF-ARCH-R7-903) |

## 6. Requirements

### REQ-SEC-018 — Bounds before allocation
- **Statement:** Every decoder and parser checks each ceiling of §2 and §4 before allocating the memory that the ceiling protects, and a refused size allocates nothing.
- **Priority:** must

#### AC-SEC-018.1 — No allocation on refusal
- **Criterion:** For 1,000 generated inputs whose declared sizes exceed one ceiling each (by one unit), a counting global allocator records zero bytes allocated after the refusal point, and the refusal code is the one of §5. Zero deviations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, oversize_input,
        holds(declared_size(I) == ceiling_value(I) + 1)
        => holds(decode.allocated_bytes_after_refusal(I) == 0
                 and decode.outcome(I) == Err(refusal_code_for(ceiling(I))))).
evidence := sampled(gen.OversizeInput, 1000).
```

### REQ-SEC-019 — Decoded output is bounded by declared sizes and a job budget
- **Statement:** A decoder never produces more bytes than the bound of §2.3, and an import job never produces more than `IMPORT_OUTPUT_BYTES_MAX` in total.
- **Priority:** must

#### AC-SEC-019.1 — Expansion bombs
- **Criterion:** For 500 DEFLATE, LZW and PNG IDAT streams that expand to 1 GiB or more from inputs of 1 MiB or less, each decode stops after writing at most the declared bound plus 1 byte, the counting reader records at most that many bytes, and the error is refused with the §5 code. Zero exceedances.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(S, expansion_stream,
        holds(decode.expanded_bytes(S) >= 1073741824 and array.len(input_bytes(S)) =< 1048576)
        => holds(decode.bytes_written(S) =< declared_bound(S) + 1
                 and decode.reader_bytes(S) =< declared_bound(S) + 1
                 and decode.outcome(S) == Err(refusal_code_for(ceiling(S))))).
evidence := sampled(gen.ExpansionStream, 500).
```

#### AC-SEC-019.2 — Job budget
- **Criterion:** For 100 imports of valid files whose summed output is 1 GiB plus 1 byte, the import returns the limit code at the allocation that crosses `IMPORT_OUTPUT_BYTES_MAX`, and the peak counted allocation is at most `IMPORT_OUTPUT_BYTES_MAX` plus one allocation of the crossing size. Zero exceedances.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "import_of_valid_files"), fixture("summed_output_bytes", limit.import_output_bytes_max + 1)].
do := [each_import_run].
expect := [refusal_point == crossing_allocation,
           import_result == Err(refusal_code_for("IMPORT_OUTPUT_BYTES_MAX")),
           peak_counted_allocation =< limit.import_output_bytes_max + crossing_allocation_size,
           exceedances == 0].
```

### REQ-SEC-020 — Fuel is deterministic
- **Statement:** Fuel is charged by the rules of §3.1 in the order the operations occur, the exhaustion point depends only on the input and the fuel value, and no wall-clock or thread-scheduling input enters the charge.
- **Priority:** must

#### AC-SEC-020.1 — Reproducible exhaustion point
- **Criterion:** For 500 generated inputs and 4 fuel values each, the exhaustion point (charged value and failing operation index) is identical across 10 repeated runs and across the native and wasm32 builds in 2,000 of 2,000 comparisons. Zero deviations.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, "input"), fixture("fuel_values_per_input", 4), fixture("repeated_runs", 10), fixture("builds", ["native", "wasm32"]), fixture("exhaustion_point", ["charged", "failing_operation_index"])].
expect := [comparisons == 2000, comparisons_with_identical_exhaustion_point == 2000, deviations == 0].
```

#### AC-SEC-020.2 — Parser step bound
- **Criterion:** For 1,000,000 generated inputs of lengths 0 to 4,096 per non-job parser (command JSON, query JSON, frame reader, HTTP header reader, synthesis source parser, store object decoder), the wrapping reader records at most 2 × input length + 1,024 read calls per call of the parser in 1,000,000 of 1,000,000 cases, and no call charges more than `PARSE_FUEL_MAX`. Zero exceedances.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, non_job_parser, all(B, bytes,
        holds(array.len(B) =< 4096)
        => holds(parser.read_calls(K, B) =< 2 * array.len(B) + 1024
                 and parser.charged_fuel(K, B) =< limit.parse_fuel_max))).
evidence := sampled_each(gen.ParserInput(4096), 1000000).
```

### REQ-SEC-021 — Archive limits hold against declared and actual sizes
Withdrawn: no archive input is read in version 1; superseded by ADR-1020 (§4).
- **Statement:** Withdrawn (ADR-1020): no archive input is read in version 1, so no archive limit applies.
- **Priority:** must

#### AC-SEC-021.1 — Lying headers
Withdrawn: no archive reader exists in version 1; superseded by ADR-1020.
- **Criterion:** Withdrawn (ADR-1020).
- **Verification:** fuzz
- **Class:** exact

### REQ-SEC-022 — Input sizes are bounded at the boundary
- **Statement:** The boundary refuses an input larger than `INPUT_BYTES_MAX` before reading it into memory, and refuses a frame or body larger than its limit before decoding it.
- **Priority:** must

#### AC-SEC-022.1 — Size gate before read
- **Criterion:** For 200 files, 200 frames and 200 HTTP request bodies one unit above each limit, the reader issues no read beyond the limit (counted by a wrapping reader). Files and frames return the refusal code of §5 in 400 of 400 cases. Each body is answered with status 413, no body and no error code, its connection is closed, and the decoder is not called (counting wrapper), in 200 of 200 cases. Zero exceedances.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "file", limit.input_bytes_max + 1), generated(200, "frame", limit.frame_message_bytes_max + 1), generated(200, "http_request_body", limit.http_body_bytes_max + 1)].
do := [files_read, frames_decoded, http_request_bodies_sent].
expect := [reads_beyond_limit == 0,
           files_and_frames_refused_with_section_5_code == 400,
           bodies_answered_with_status_413 == 200,
           bodies_answered_with_no_body_and_no_error_code == 200,
           bodies_with_connection_closed == 200,
           decoder_calls_on_bodies == 0].
```

### REQ-SEC-033 — Per-actor and per-session ceilings refuse the next command
- **Statement:** Every session ceiling of §2.5 refuses the command that would exceed it, with `err:permission.limit_exceeded` and the `limit` name, and changes no state.
- **Priority:** must

#### AC-SEC-033.1 — Command count
- **Criterion:** An agent session that issues 1,000,000 accepted commands, and then one more, has the 1,000,001st refused with `limit = "session_commands"` in 100 of 100 scripted sessions; the state is unchanged by the refused command in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "scripted_session"), fixture("accepted_commands", limit.session_commands_max)].
do := [command_submitted(limit.session_commands_max + 1)].
expect := [refusal_code == "permission.limit_exceeded", refusal_limit == "session_commands", sessions_refused == 100, sessions_with_state_unchanged == 100].
```

#### AC-SEC-033.2 — Fuel and derived bytes
- **Criterion:** For 100 scripted sessions that run pure calls until the budget sum of `SESSION_FUEL_MAX` or `SESSION_DERIVED_BYTES_MAX` would be exceeded by the next call, the next call is refused with `limit = "session_fuel"` or `"session_derived_bytes"` in 100 of 100 cases, and the derived store is unchanged by it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "scripted_session"), fixture("pure_calls_until_next_call_exceeds", limit.session_fuel_max), fixture("pure_calls_until_next_call_exceeds", "SESSION_DERIVED_BYTES_MAX")].
do := [next_pure_call_submitted].
expect := [sessions_refused == 100, refusal_limit_is_session_fuel_or_session_derived_bytes == 100, sessions_with_derived_store_unchanged == 100].
```

#### AC-SEC-033.3 — Entities and revisions
- **Criterion:** At `DOCUMENT_ENTITIES_MAX` identifiers, an insertion is refused with `limit = "document_entities"` in 100 of 100 cases; at `REVISIONS_PER_DOCUMENT_MAX` retained revisions, a new revision is refused with `limit = "revisions_per_document"` in 100 of 100 cases, and the document is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "document", entities(limit.document_entities_max)), generated(100, "document", revisions(limit.revisions_per_document_max))].
do := [identifier_inserted_in_each_entity_document, revision_created_in_each_revision_document].
expect := [insertion_refusal_limit == "document_entities", insertions_refused == 100,
           revision_refusal_limit == "revisions_per_document", revisions_refused == 100,
           documents_unchanged == 200].
```

## 7. Testing

See [tests.md](tests.md) (TEST-SEC-022 to TEST-SEC-027, TEST-SEC-052 to TEST-SEC-054, TEST-SEC-056).
