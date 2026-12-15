# Untrusted input, parser hardening and fuzzing

Owner: SEC. Index: [index.md](index.md). Format layouts are owned by their areas (ASE formats, DATA serialization, MCP protocol,
SYN language). This file owns the rules every parser of untrusted bytes must follow, the list of untrusted inputs, the fuzz
targets and their campaign sizes, and the rule that a malicious file cannot execute anything.
Decision: [ADR-1006](../decisions/ADR-1006.md). Under ADR-0015 the parsers that belong to the functional core are Noema definitions, and
the rules below bind those definitions; the fuzz targets of §4 and the panic tests run against the Rust that Noema emits, as a
regression of the definitions.

## 1. Untrusted inputs

| # | Input | Source of untrust | Parser owner | Entry point |
|---|---|---|---|---|
| U1 | `.eidovra` project objects and packs | Any file a user opens, a shared project, a project from another agent | DATA, PER | `decode_object`, `read_pack` |
| U2 | `.ase` and `.pixel-editor` files | Third-party assets, pixel editor exports | ASE | `decode_ase` |
| U3 | PNG files (import, and as palettes or sprites) | Any image | ASE (`png-gif.md`) | `decode_png` |
| U4 | GIF files | Any animated image | ASE (`png-gif.md`) | `decode_gif` |
| U5 | Withdrawn: archives (zip) are not an input kind in version 1, and no reader exists (ADR-1020) | none | none | none |
| U6 | Synthesis source (generator definitions, grammars) | Project files and shared libraries | SYN | `parse_gen`, `check_gen` |
| U7 | Command and query JSON | MCP clients, CLI, SDK, browser bridge | ARCH, MCP | `decode_command`, `decode_query` |
| U8 | HTTP requests and bridge frames | Local processes and browser pages | MCP (wire), SEC (edge) | `serve_request`, `read_frame` |
| U9 | Relative file paths | Any of the above that name files | SEC | `contain_text` and `contain_fs` (filesystem-scope.md §2) |
| U10 | Host preference file (`pairing.origins`, `pairing.port`, `pairing.token_ttl_ms`, `export.root`, `policy`) | The user's own file, which may be edited or copied from elsewhere | SEC (validation), PLAT (location) | `load_preferences` (audit-and-secrets.md §3) |
| U11 | CLI batch file (NDJSON of commands) | Files that users or scripts pass to the CLI (AUTO cli.md §6) | AUTO, parsed by ARCH and MCP decoders | `decode_batch_line` (one U7 command per line) |
| U12 | File bytes inside a browser `file` frame | The paired browser page (a bridge frame) | SEC (edge), EXP (contents) | `read_file_frame` (MCP hosting.md §4.5) |
| U13 | Palette files | Palettes shared with a project (every format that ASE's palette import accepts; the closed list is ASE's) | ASE (`palette` import), RAS | `decode_palette` |
| U14 | Clipboard image data | The operating system clipboard, written by any application | PLAT (boundary decode of platform formats to bounded RGBA8) | `decode_clipboard_image` |
| U15 | BMP files | Any image | ASE (`other-formats.md` §3.1) | BMP reader (other-formats.md §3.1) |
| U16 | TGA files | Any image | ASE (`other-formats.md` §3.2) | TGA reader (other-formats.md §3.2) |
| U17 | ICO files | Any image | ASE (`other-formats.md` §3.3) | ICO reader (other-formats.md §3.3) |
| U18 | JPEG files | Any image | ASE (`other-formats.md` §4.1) | JPEG reader (other-formats.md §4.1) |
| U19 | PCX files | Any image | ASE (`other-formats.md` §4.3) | PCX reader (other-formats.md §4.3) |
| U20 | FLI and FLC animations | Any animated image | ASE (`other-formats.md` §5) | FLI and FLC reader (other-formats.md §5) |
| U21 | JSON-RPC frames of the MCP stdio transport | Any local process that writes to the host's standard input | MCP (framing and message decoder), SEC (edge) | JSON-RPC framing and message decoder of the stdio transport (`fuzz_mcp_frame`, fuzzing.md §2.2) |
| U22 | Audio files (WAV, OGG Vorbis, MP3) | Any sound file | ANI (`markers-audio.md` §2.1), decoders vendored under ADR-1518 | `decode_audio` |

Every input reaches its parser as bytes (or text) passed by a boundary; the core never opens an input itself.

## 2. Parser rules

| Rule | Statement |
|---|---|
| P1 | No `unsafe` in any parser crate of U1 to U9 (INV-SEC-008 covers the core; this rule covers the parsers' crates, which are core crates emitted from Noema definitions, ADR-0015). |
| P2 | Every parser is total: on any byte sequence it returns `Ok` with a typed value or `Err` with a typed code, and never panics, aborts, or runs a loop that neither consumes an input byte nor charges fuel (resource-limits.md §3.1; ADR-1016; contracts §16). |
| P3 | Every length field is checked against the ceiling of [resource-limits.md](resource-limits.md) §2 and the remaining bytes of its container before any allocation or slice (REQ-SEC-018). |
| P4 | Every count field (entries, chunks, frames, nested containers) is checked against its ceiling before a loop uses it as a bound. |
| P5 | Recursion depth is at most `MAX_DECODE_DEPTH` = 128 (DATA) for any nested structure (user data nesting of ASE §10, JSON nesting, generator nesting). A structure nested deeper is refused with the code that resource-limits.md §5 gives for `COMMAND_JSON_DEPTH` or for the owner of the structure. |
| P6 | Integer arithmetic on sizes is checked (`checked_mul`, `checked_add`) or uses a 64-bit type with a prior bound; an overflow is a typed error. |
| P7 | Floating-point values from the input are rejected when NaN or infinite (contracts §10 rule 4) and when outside the domain of their field (`err` of the owner). |
| P8 | Regular expressions, if used on untrusted text, must use a linear-time engine. Backtracking engines are not used on untrusted input. |
| P9 | Unknown fields of a versioned object are refused (DATA `deny_unknown_fields`). Unknown ancillary data (PNG ancillary chunks, GIF extensions, ASE chunk types) is skipped only when it does not change the decoded pixels or the document, or when it changes them only as a warned, reported loss. A reported loss is a skip, not a refusal: the skipped data is counted in the import report and the warning is part of that report. An unknown chunk that could change the output in any other way is refused. The closed classification of PNG chunks is editor/pixel-editor/formats/png-gif.md §2.3 and of GIF extensions png-gif.md §4.4; a chunk marked refused there (`cICP`, `mDCv`, `cLLi`, `sTER`) is refused under this rule. |
| P10 | Diagnostics quote at most 64 bytes of input, escaped, in any error or log record. |
| P11 | Decoders hold no state between calls (contracts §2 rule 4). A decode is a pure function of its bytes, its fuel and its limits. |
| P12 | Parsers never fetch resources named by the input (no URL, no external colour profile, no external palette). An input that names an external resource is refused or its reference is kept as text and never resolved (ASE `Icc` chunk stays bytes). |

## 3. Malicious files cannot execute

| Rule | Statement |
|---|---|
| E1 | Loading any project, asset or image runs no code: the generator language is a pure data language (SYN) with no I/O, no clock and no randomness outside `Seed` (contracts §12). |
| E2 | A loaded file cannot schedule effects. Effects come only from commands and their owners' transitions (contracts §4), and a loaded document is data, never a command. |
| E3 | Loaded assets do not link to files. References are ids (contracts §6.4); the only file path in a document is none. |
| E4 | Import reports are data. A report never contains an instruction that the application or an agent executes. |
| E5 | Malformed input is refused without state change. A parser returns `Err`, and a `transition` returns `Err`; the session is kept. A panic that a defect causes is a defect of the emitted code (rulings-r1 R7.6 allows panics in test code only); it is caught at the request boundary on native builds as a backstop and answered with `err:app.internal`, with no state committed (ADR-1016). On wasm builds (`panic = "abort"`, W-S3) the module traps, the state is the last committed state, and the reloaded session starts from it. Every parser has a regression test that its panic-free rule holds (AC-SEC-023.3, AC-SEC-023.4). |

## 4. Fuzz targets

The fuzz targets are the set of verification/fuzzing.md §2: the 23 decoder targets of its §2.1 and the six function and
text targets of its §2.2. VER owns that list. Each target is a file in `fuzz/fuzz_targets/` (verification/fuzzing.md §2
and §3), and its name and oracle are the ones of the table below, which repeats fuzzing.md §2. The sanitizers and
assertions are those of verification/fuzzing.md §10: AddressSanitizer on every target, debug assertions and overflow checks
on in the fuzz build, and no undefined-behaviour sanitizer, because rule P1 excludes undefined behaviour from the parser
crates instead. Each target has a seed corpus of valid inputs taken from the format
documents and from test files whose licence allows redistribution (recorded in the corpus manifest). Crashes, hangs, out-of-memory events and sanitizer reports are failures. A hang is defined without a clock: the harness
wraps the input in a reader that counts read calls, and a parser call whose count exceeds `2 × input length + 1,024` is a
hang (ADR-1016; AC-SEC-020.2). The toolchain and the platform are named by VER (fuzzing.md §3 and §10).

| Target | Input | Entry point (registry) | Oracle |
|---|---|---|---|
| `fuzz_store_object` | U1 | `decode_object` | No panic; kind checked before body decode (REQ-PER-003); on `Ok`, `encode_object` equals the input bytes |
| `fuzz_pack_read` | U1 | `read_pack` | No panic; every record checksum is verified; a torn tail is refused with `err:store.corrupt` (PER REQ-PER-015); an accepted record re-encodes to the same bytes |
| `fuzz_ase_decode` | U2 | `decode_ase` | No panic; output, when `Ok`, satisfies the sprite invariants; allocation stays within the reader's `ResourceLimits`; every error is a code of the `err:` catalogue; re-encoding the subset the writer writes gives the same bytes |
| `fuzz_png_decode` | U3 | `decode_png` | No panic; on `Ok`, pixel count and palette bounds hold (png-gif.md §2); a CRC failure is refused |
| `fuzz_gif_decode` | U4 | `decode_gif` | No panic; frame count and sizes are bounded by `ResourceLimits`; LZW code widths never exceed 12 |
| `fuzz_syn_parse` | U6 | `parse_gen`, stage `check_gen` | No panic; `Ok` graphs satisfy SYN's graph invariants; fuel exhaustion returns the SYN code; an accepted program pretty-prints to text that parses to an equal syntax tree |
| `fuzz_command_json` | U7 | `decode_command` | No panic; the transition oracle of fuzzing.md §5 holds for the decoded envelope; on `Ok`, the re-encoded command is canonical JSON equal to its input's canonical form |
| `fuzz_query_json` | U7 | `decode_query` | No panic; `query` returns `Ok` or a `QueryError`; an `Ok` request re-encodes to its canonical JSON |
| `fuzz_frame_reader` | U8 | `read_frame` | Frame length is bounded by `FRAME_MESSAGE_BYTES_MAX`; `seq` rules of host-hardening.md §4.3 hold for every accepted frame |
| `fuzz_http_request` | U8 | `serve_request` | Host, Origin and Content-Type rules of host-hardening.md §3 hold for every response; a disallowed Origin gets `err:permission.origin_refused` |
| `fuzz_path_contain` | U9 | `contain_text` | The corpus of filesystem-scope.md AC-SEC-015.1 never resolves outside the root (INV-SEC-005), with `contain_fs` as the filesystem stage |
| `fuzz_preferences` | U10 | `load_preferences` | `load_preferences` either refuses or returns a value that passes the `set_policy` rules and the ranges of host-hardening.md §2.2 and §3.1; no `host.*` or `Write(permission)` in any profile |
| `fuzz_batch_ndjson` | U11 | `decode_batch_line` | Every `Ok` line equals its canonical command form (the `fuzz_command_json` oracle); a bad line refuses only that line and the batch reports its index |
| `fuzz_file_frame` | U12 | `read_file_frame` | The declared length and the byte count agree; a path that fails `contain_text` is refused before any byte is written |
| `fuzz_palette` | U13 | `decode_palette`, with the readers of ADR-0355 | No panic; the 1 MiB limit is checked before parsing; on `Ok`, the palette has at most 256 entries and every entry is in range; a format that stores the palette's data re-encodes to the same bytes |
| `fuzz_clipboard_image` | U14 | `decode_clipboard_image` | No panic; `Ok` image satisfies `CANVAS_SIDE_MAX`, `PIXELS_PER_FRAME_MAX` and `INPUT_BYTES_MAX` |
| `fuzz_bmp_decode` | U15 | BMP reader (other-formats.md §3.1) | No panic; on `Ok`, width, height and row stride are within the format's limits; the byte count of the pixel data is consistent with the header |
| `fuzz_tga_decode` | U16 | TGA reader (other-formats.md §3.2) | No panic; on `Ok`, pixel count is within `ResourceLimits`; the RLE packet lengths never read past the input |
| `fuzz_ico_decode` | U17 | ICO reader (other-formats.md §3.3) | No panic; the directory entry count is within its limit; every entry's image range lies inside the input |
| `fuzz_jpeg_decode` | U18 | JPEG reader (other-formats.md §4.1) | No panic; the decoded dimensions and component count are within `ResourceLimits` before allocation; the marker segments never read past the input |
| `fuzz_pcx_decode` | U19 | PCX reader (other-formats.md §4.3) | No panic; on `Ok`, the RLE output length equals the header's plane size; no output byte is written past it |
| `fuzz_fli_decode` | U20 | FLI and FLC reader (other-formats.md §5) | No panic; frame count and frame sizes are bounded; a chunk length that exceeds the input is refused |
| `fuzz_audio_decode` | U22 | Audio decoder (animation/markers-audio.md §2.1: WAV, OGG Vorbis, MP3 to the canonical PCM) | No panic; allocation stays within `MAX_AUDIO_BYTES` and `MAX_AUDIO_FRAMES` before the first sample is decoded; on `Ok`, the PCM has 1 or 2 channels and a rate in range, and decoding the same bytes twice gives equal PCM bytes |
| `fuzz_mcp_frame` | U21 | JSON-RPC framing and message decoder of the stdio transport | No panic; every rejected frame produces a JSON-RPC error response with a code of the protocol |
| `fuzz_canonical_decode` | Bytes (postcard) | Function under test: canonical postcard decoder of each type with a canonical encoding (contracts §15; DATA, PER) | No panic; on `Ok(v)`, `enc(v)` equals the input bytes exactly (canonical form) |
| `fuzz_id_text` | Text | Function under test: identifier text parser `<prefix>_<26 Crockford base32>` (DATA) | No panic; on `Ok(id)`, formatting `id` gives the input string; lowercase and out-of-range characters are rejected |
| `fuzz_cli_args` | Argument vector of at most 32 UTF-8 strings | Function under test: command-line parser (AUTO) | No panic; the parser returns a parsed invocation or a usage error |
| `fuzz_replay_log` | Bytes (replay log) | Function under test: replay log decoder and `replay` (replay-conformance.md §3; VER) | No panic; the verdict is `Match`, `Divergence` or `Rejected`; a `Divergence` or `Rejected` step index is within the log's steps |
| `fuzz_transaction_sequence` | Sequence of at most 64 `Command` values | Function under test: `transition` applied to `Command::Transaction` (ARCH) | No panic; the oracle of fuzzing.md §5 holds; a failing transaction leaves `state_hash` unchanged; the error index is within the sequence |

The table has 30 targets, the set of verification/fuzzing.md §2: the 24 decoder targets of its §2.1 (the 17 rows for U1 to U14,
where U1, U7 and U8 each have two targets, the six format readers of U15 to U20 and the audio decoder of U22) and the six targets of its §2.2
(`fuzz_mcp_frame`, the entry point U21, and the five function and text targets above). The palette readers of ADR-0355 are
inside the single U13 entry point and have one target. The name of each row and its oracle equal those of fuzzing.md §2, except that the two rows that cite
fuzzing.md §5 name the file in full here; if the two ever differ, fuzzing.md §2 governs and this table is corrected.

### REQ-SEC-023 — Parsers meet the parser rules and the fuzz campaigns
- **Statement:** Every parser of U1 to U9 follows P1 to P12, and each fuzz target of §4 runs its campaign with zero failures before a release.
- **Priority:** must

#### AC-SEC-023.1 — Gate smoke run
- **Criterion:** For each target of §4 (the set of verification/fuzzing.md §2, with no fixed count), the coordinator's gate runs 60,000 executions from the seed corpus with zero crashes, zero sanitizer reports and zero oracle failures. Zero exceptions.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(T, fuzz_target,
        holds(array.len(fuzz.inputs_with(fuzz.run(T, Gate()), Execution())) == 60000
              and array.len(fuzz.inputs_with(fuzz.run(T, Gate()), Crash())) == 0
              and array.len(fuzz.inputs_with(fuzz.run(T, Gate()), SanitizerReport())) == 0
              and array.len(fuzz.inputs_with(fuzz.run(T, Gate()), OracleFailure())) == 0)).
evidence := exhaustive.
```

#### AC-SEC-023.2 — Release campaign
- **Criterion:** Before each release, each target runs 10,000,000 executions with zero crashes, zero sanitizer reports and zero oracle failures; every crash found in any run is added to the regression corpus, and the regression corpus replays with zero failures. Zero exceptions.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(T, fuzz_target,
        holds(array.len(fuzz.inputs_with(fuzz.run(T, Release()), Execution())) == 10000000
              and array.len(fuzz.inputs_with(fuzz.run(T, Release()), Crash())) == 0
              and array.len(fuzz.inputs_with(fuzz.run(T, Release()), SanitizerReport())) == 0
              and array.len(fuzz.inputs_with(fuzz.run(T, Release()), OracleFailure())) == 0))
    & all(R, fuzz_run,
        all(I, fuzz_input,
            holds(array.any(fuzz.inputs_with(R, Crash()), Same(I))) => holds(array.any(fuzz.regression_corpus(), Same(I)))))
    & holds(array.len(fuzz.inputs_with(fuzz.replay(fuzz.regression_corpus()), Failure())) == 0).
evidence := [exhaustive, universal, concrete].
```

#### AC-SEC-023.3 — Panic-free decoding under a generated corpus
- **Criterion:** For 1,000,000 generated byte strings of lengths 0 to 4,096 per non-job parser (the six of AC-SEC-020.2: command JSON, query JSON, frame reader, HTTP header reader, synthesis source parser, store object decoder), no call panics (checked by `catch_unwind` in the test harness, which must observe zero unwinds). Zero panics.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, non_job_parser, all(B, bytes,
        holds(array.len(B) =< 4096)
        => holds(parser.unwind_count(K, B) == 0))).
evidence := sampled_each(gen.ParserInput(4096), 1000000).
```

#### AC-SEC-023.4 — Panic becomes an internal error
- **Criterion:** For 100 injected panics in a parser or in a command handler on the native build, the boundary answers each request with `err:app.internal` in 100 of 100 cases, and the session's committed state hash is unchanged in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("build", "native"), generated(100, "injected_panic"), fixture("panic_sites", ["parser", "command_handler"])].
do := [request_submitted_per_injected_panic].
expect := [responses_with_err_app_internal == 100, committed_state_hash_unchanged == 100].
```

### REQ-SEC-024 — Malicious input executes nothing and writes nothing
- **Statement:** Loading any untrusted file performs no effect other than its own data result, and the decoded value holds no reference to any file, network address or code.
- **Priority:** must

#### AC-SEC-024.1 — Effect-free load
- **Criterion:** For 1,000 malicious corpus files (including synthesis sources with `include`-style and I/O-style constructs, PNG files naming external profiles, ASE files with oversize user data), loading produces zero effects other than the declared import result and zero filesystem or network calls (recorded by a denying adapter). Zero violations.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("malicious_corpus", 1000), fixture("corpus_includes", ["synthesis_source_include_style", "synthesis_source_io_style", "png_external_profile", "ase_oversize_user_data"]), fixture("adapter", "denying")].
do := [each_corpus_file_loaded].
expect := [effects_other_than_declared_import_result == 0, filesystem_calls == 0, network_calls == 0].
```

### REQ-SEC-025 — Errors and logs carry no secrets and no outside paths
- **Statement:** No error, diagnostic record, domain event, audit record or report contains a token, a token hash, a pairing text, a file path outside the project or export root, or more than 64 bytes of quoted input.
- **Priority:** must

#### AC-SEC-025.1 — Redaction corpus
- **Criterion:** For 5,000 generated failing inputs across U1 to U8 that include embedded token-shaped strings (`ppt_`, `ags_`, `mct_` or `ccr_` followed by 52 base32 characters) and absolute paths, the serialized error, diagnostic and audit outputs contain zero token-shaped strings and zero absolute paths outside the roots, and no quoted input longer than 64 bytes. Zero violations.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(I, failing_input,
        holds(array.len(token_shaped_matches(serialized_outputs(I), ["ppt_", "ags_", "mct_", "ccr_"], 52)) == 0
              and array.len(array.filter(outside_roots, absolute_paths(serialized_outputs(I)))) == 0
              and max_quoted_input_bytes(serialized_outputs(I)) =< 64)).
evidence := sampled(gen.FailingInputU1ToU8, 5000).
```

## 5. Testing

See [tests.md](tests.md) (TEST-SEC-028 to TEST-SEC-032 and TEST-SEC-057). The panic-free and round-trip oracles of the
format readers U15 to U20 are the fuzz targets of §4; their own parser rules are those of editor/pixel-editor/formats/other-formats.md.
