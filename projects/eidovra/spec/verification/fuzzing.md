# Fuzz testing

Owner: VER. Subsystem index: [index.md](index.md). Fuzzing is the method for every decoder of
untrusted bytes or text and for the transition function applied to arbitrary command sequences.
The target set is bound by ADR-1111 as amended by ADR-1113 and ADR-1114 (the bijection covers the whole
registry of untrusted inputs, SEC U1 to U22) and is reconciled with that registry in
[security/untrusted-input.md](../security/untrusted-input.md) §1 (SEC). This file is the only
list of fuzz targets; SEC §4 must name the same targets (verification/_interfaces.md, contract issue 5; DEF-SEC-R2-820).

## 1. Principles

1. Every target has one **oracle**: a predicate over the input and the result that must hold for
   every input. A target without an oracle is a deficiency; a panic, abort, timeout or allocation
   failure is always a failure, whatever the oracle.
2. A target is a function of its input bytes only. It reads no clock, no environment variable and
   no file except its seed corpus, which libFuzzer provides.
3. Structured inputs use `arbitrary::Arbitrary` derives on the input types of the target; raw byte
   inputs are used where the decoder is the subject.
4. Each target has a seed corpus of at most 64 KiB per file, committed (test-data.md §1), and an
   optional dictionary of the tokens of its format. Seed inputs are taken from the format documents
   and from test files whose licence allows redistribution, recorded in the `data.manifest` of the target's corpus directory (test-data.md §1.1).
5. Crashes, sanitizer reports and out-of-memory events are failures. A hang is a failure: an input
   that runs longer than the per-input timeout of §3, or that runs more than 2 000 000 parser loop
   iterations without charging fuel (SEC untrusted-input.md §4, counted by an instrumented build), is
   a timeout.

## 2. Targets

### 2.1 Decoder targets

A **decoder entry point** is a function that receives untrusted bytes or text: each entry point named
in the Decoder column of SEC untrusted-input.md §1 (U1 to U14), each format reader of
editor/pixel-editor/formats (rows 18 to 23 of §2.1, registry rows U15 to U20), the audio decoder (row 24, registry row U22), and the palette readers of ADR-0355,
which are inside the U13 entry point. The stdio frame of U21 is the one entry point of §2.2 (`fuzz_mcp_frame`). A registry row whose functions are stages of one pipeline has one entry point (U6:
`parse_gen` with the stage `check_gen`; U9: `contain_text` with the stage `contain_fs`). Each entry
point has exactly one target (ADR-1111, rule 2; AC-VER-013.6). The name is the file name in
`fuzz/fuzz_targets/` and the `[[bin]]` name in `fuzz/Cargo.toml`; SEC's names are used where SEC names
a target.

| Target | Entry point (registry) | Input | Owner | Oracle |
|---|---|---|---|---|
| `fuzz_store_object` | `decode_object` (U1) | Bytes | PER, DATA | No panic; kind checked before body decode (REQ-PER-003); on `Ok`, `encode_object` equals the input bytes |
| `fuzz_pack_read` | `read_pack` (U1) | Bytes | PER | No panic; every record checksum is verified; a torn tail is refused with `err:store.corrupt` (PER REQ-PER-015); an accepted record re-encodes to the same bytes |
| `fuzz_ase_decode` | `decode_ase` (U2) | Bytes | ASE | No panic; output, when `Ok`, satisfies the sprite invariants; allocation stays within the reader's `ResourceLimits`; every error is a code of the `err:` catalogue; re-encoding the subset the writer writes gives the same bytes |
| `fuzz_png_decode` | `decode_png` (U3) | Bytes | ASE (`png-gif.md`) | No panic; on `Ok`, pixel count and palette bounds hold (png-gif.md §2); a CRC failure is refused |
| `fuzz_gif_decode` | `decode_gif` (U4) | Bytes | ASE (`png-gif.md`) | No panic; frame count and sizes are bounded by `ResourceLimits`; LZW code widths never exceed 12 |
| `fuzz_archive_read` | `read_archive` (U5) | Bytes | EXP | Resource limits of resource-limits.md §4 hold; every archive name passes `contain` before any write |
| `fuzz_syn_parse` | `parse_gen`, stage `check_gen` (U6) | Bytes parsed as UTF-8 | SYN | No panic; `Ok` graphs satisfy SYN's graph invariants; fuel exhaustion returns the SYN code; an accepted program pretty-prints to text that parses to an equal syntax tree |
| `fuzz_command_json` | `decode_command` (U7) | Bytes parsed as UTF-8 JSON | ARCH, MCP | No panic; the transition oracle of §5 holds for the decoded envelope; on `Ok`, the re-encoded command is canonical JSON equal to its input's canonical form |
| `fuzz_query_json` | `decode_query` (U7) | Bytes parsed as UTF-8 JSON | ARCH, MCP | No panic; `query` returns `Ok` or a `QueryError`; an `Ok` request re-encodes to its canonical JSON |
| `fuzz_frame_reader` | `read_frame` (U8) | Bytes | MCP, SEC | Frame length is bounded by `FRAME_MESSAGE_BYTES_MAX`; `seq` rules of host-hardening.md §4.3 hold for every accepted frame |
| `fuzz_http_request` | `serve_request` (U8) | Bytes | MCP, SEC | Host, Origin and Content-Type rules of host-hardening.md §3 hold for every response; a disallowed Origin gets `err:permission.origin_refused` |
| `fuzz_path_contain` | `contain_text` (U9) | Relative path bytes | SEC | The corpus of filesystem-scope.md AC-SEC-015.1 never resolves outside the root (INV-SEC-005), with `contain_fs` as the filesystem stage |
| `fuzz_preferences` | `load_preferences` (U10) | Bytes of the preference file | SEC, PLAT | `load_preferences` either refuses or returns a value that passes the `set_policy` rules and the ranges of host-hardening.md §2.2 and §3.1; no `host.*` or `Write(permission)` in any profile |
| `fuzz_batch_ndjson` | `decode_batch_line` (U11) | Bytes, one line per command | AUTO | Every `Ok` line equals its canonical command form (the `fuzz_command_json` oracle); a bad line refuses only that line and the batch reports its index |
| `fuzz_file_frame` | `read_file_frame` (U12) | Bytes of a browser `file` frame | SEC, EXP | The declared length and the byte count agree; a path that fails `contain_text` is refused before any byte is written |
| `fuzz_palette` | `decode_palette` (U13), with the readers of ADR-0355 (`.gpl`, JASC-PAL, `.act`, `.hex`, `.ase-palette`) | Bytes | RAS | No panic; the 1 MiB limit is checked before parsing; on `Ok`, the palette has at most 256 entries and every entry is in range; a format that stores the palette's data re-encodes to the same bytes |
| `fuzz_clipboard_image` | `decode_clipboard_image` (U14) | Bytes | PLAT | No panic; `Ok` image satisfies `CANVAS_SIDE_MAX`, `PIXELS_PER_FRAME_MAX` and `INPUT_BYTES_MAX` |
| `fuzz_bmp_decode` | BMP reader (other-formats.md §3.1) | Bytes | ASE | No panic; on `Ok`, width, height and row stride are within the format's limits; the byte count of the pixel data is consistent with the header |
| `fuzz_tga_decode` | TGA reader (other-formats.md §3.2) | Bytes | ASE | No panic; on `Ok`, pixel count is within `ResourceLimits`; the RLE packet lengths never read past the input |
| `fuzz_ico_decode` | ICO reader (other-formats.md §3.3) | Bytes | ASE | No panic; the directory entry count is within its limit; every entry's image range lies inside the input |
| `fuzz_jpeg_decode` | JPEG reader (other-formats.md §4.1) | Bytes | ASE | No panic; the decoded dimensions and component count are within `ResourceLimits` before allocation; the marker segments never read past the input |
| `fuzz_pcx_decode` | PCX reader (other-formats.md §4.3) | Bytes | ASE | No panic; on `Ok`, the RLE output length equals the header's plane size; no output byte is written past it |
| `fuzz_fli_decode` | FLI and FLC reader (other-formats.md §5) | Bytes | ASE | No panic; frame count and frame sizes are bounded; a chunk length that exceeds the input is refused |
| `fuzz_audio_decode` | Audio decoder (animation/markers-audio.md §2.1) | Bytes | ANI | No panic; allocation stays within `MAX_AUDIO_BYTES` and `MAX_AUDIO_FRAMES` before the first sample is decoded; on `Ok`, 1 or 2 channels and an in-range rate, and two decodes of the same bytes give equal PCM bytes |

Rows 1 to 17 are the entry points of SEC §1 U1 to U14 (with U1, U7 and U8 having two entry points
each), and rows 18 to 23 are the format readers, registry rows U15 to U20 of SEC §1 in the same order, and row 24 is the audio decoder, registry row U22. Rows 13,
14, 15 and 17 take their oracles from SEC §4; row 16 takes the stronger of SEC's and VER's oracles, which is the
one stated here. The stdio frame of registry row U21 is the target `fuzz_mcp_frame` of §2.2.

### 2.2 Function and text targets

These targets test a function or a text parser. Each has exactly one target and no decoder row. One of them,
`fuzz_mcp_frame`, is a registry entry point: SEC registers the stdio frame as row U21 of
security/untrusted-input.md §1, and this target is that entry point's target (ADR-1114, rule 2).

| Target | Function under test | Owner | Oracle |
|---|---|---|---|
| `fuzz_mcp_frame` | JSON-RPC framing and message decoder of the MCP stdio transport (registry row U21, SEC §1) | MCP | No panic; every rejected frame produces a JSON-RPC error response with a code of the protocol |
| `fuzz_canonical_decode` | Canonical postcard decoder of each type with a canonical encoding (contracts §15) | DATA, PER | No panic; on `Ok(v)`, `enc(v)` equals the input bytes exactly (canonical form) |
| `fuzz_id_text` | Identifier text parser `<prefix>_<26 Crockford base32>` | DATA | No panic; on `Ok(id)`, formatting `id` gives the input string; lowercase and out-of-range characters are rejected |
| `fuzz_cli_args` | Argument vector of at most 32 UTF-8 strings, parsed by the command-line parser | AUTO | No panic; the parser returns a parsed invocation or a usage error |
| `fuzz_replay_log` | Replay log decoder and `replay` (replay-conformance.md §3) | VER | No panic; the verdict is `Match`, `Divergence` or `Rejected`; a `Divergence` or `Rejected` step index is within the log's steps |
| `fuzz_transaction_sequence` | `transition` applied to `Command::Transaction` built from an arbitrary sequence of at most 64 `Command` values | ARCH | No panic; the oracle of §5 holds; a failing transaction leaves `state_hash` unchanged; the error index is within the sequence |

The set of targets is therefore 24 decoder targets (§2.1) and 6 function and text targets (§2.2): 30 at
this revision. The fixture `empty_document` is defined in replay-conformance.md §2. Adding or removing a
target is an edit of the table that holds it, together with the registry entry it covers (AC-VER-013.6).

## 3. Running

- Fuzz toolchain: the nightly toolchain pinned by PLAT (platforms/tool-pins.md §1). The
  sanitizer, build profile and platform are fixed in §10.
- Smoke (gate G4), for each target of §2.1 and §2.2:
  `cargo +nightly fuzz run --sanitizer address <target> -- -max_total_time=60 -rss_limit_mb=2048 -timeout=5 -use_value_profile=1`.
  The gate never passes `-O` to `cargo fuzz`, because `-O` removes the debug assertions and overflow
  checks that §10 requires.
- Campaign: the same command with a longer `-max_total_time`, run by the coordinator on the
  campaign schedule; its corpus is merged with `cargo fuzz cmin` and committed as the new seed
  corpus, never with the artifacts.
- `-timeout=5` is the per-input limit. An input that takes longer is a failure.
- `-rss_limit_mb=2048` is the memory limit of one fuzz process.

## 4. Crash handling

1. A crash or timeout produces an artifact under `fuzz/artifacts/<target>/`. The artifact is not
   committed.
2. The artifact is minimised with `cargo +nightly fuzz tmin <target> <artifact>`.
3. The minimised input is committed to `fuzz/corpus/<target>/regressions/` and a unit test in the
   owning crate's `tests/integration/` replays it and asserts the oracle. Only then is the bug
   fixed.
4. The fix is a change of the owning area's code; VER does not change decoders.

## 5. The transition oracle

For `fuzz_command_json` and `fuzz_transaction_sequence`, the oracle is the check below. It depends only
on the input and the result (INV-VER-008). The state is passed by shared reference; the checks do not
rely on mutation, because a conforming transition cannot mutate its input (contracts §2 rule 2). On
`Err` the caller's state is checked by its hash and by an independent canonical reconstruction (ADR-1111,
rule 4).

```text
before := state_hash(state)                       // ADR-1109
result := transition(state, env)
match result:
  Err(e) ->
      assert e carries no AppState                // type check: CommandError has no state field
      copy := state.clone() with
              project := decode_canonical(encode_canonical(state.project))
      assert transition(copy, env) == Err(e)      // same code, same details, same effects (none)
      assert state_hash(state) == before          // the caller's value is unchanged
  Ok(s, _) ->
      assert decode_canonical(encode_canonical(s.project)) == s.project   // the new project is canonical
assert no panic at any point
```

Fault that the oracle detects (AC-VER-013.2): a test double of `transition` with a hidden call counter
in the double, which returns `Err` with one error code on its first call with an input and a different
error code on its second call with the same input. Its `Err` path is not a function of its input, so
the reconstruction check fails. The double is safe, pure Rust in the test crate; the core under test is
unchanged. The build that contains the double is the `seeded-fault` test-double build, which is never
the release build.

## 6. Requirements

### REQ-VER-013 — Every untrusted decoder and the transition are fuzzed with an oracle

- **Statement:** Each target of §2 exists, has an oracle, runs for the smoke time without any failure, runs under the memory and per-input limits, every decoder entry point of the registry corresponds to exactly one target, and every minimised crash is a committed regression.
- **Priority:** must

#### AC-VER-013.1 — Smoke runs are clean

- **Criterion:** Each target of §2 runs with `-max_total_time=60` on x86-64 Linux with zero crashes, zero timeouts and zero out-of-memory events, in 100 % of targets on the stack tip.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(T, fuzz_target,
        holds(max_total_time_seconds(fuzz.smoke_run(T)) == 60
              and platform(fuzz.smoke_run(T)) == NativeX86_64Linux()
              and crashes(fuzz.smoke_run(T)) == 0
              and timeouts(fuzz.smoke_run(T)) == 0
              and oom_events(fuzz.smoke_run(T)) == 0)).
evidence := exhaustive.
```

#### AC-VER-013.2 — The transition oracle detects a seeded fault

- **Criterion:** In the `seeded-fault` build, the fault double of §5 is detected by `fuzz_command_json` within 60 seconds of fuzzing in 100 % of 10 runs with distinct seeds (the libFuzzer seed of each run is recorded), and the failure names the oracle assertion of the `Err` branch.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(R, fuzz_run,
        holds(build(R) == "seeded-fault" and target(R) == "fuzz_command_json"
              and fuzz.failure_found(R) and elapsed_seconds(R) =< 60
              and libfuzzer_seed(R) \== None()
              and failed_assertion(R) == "assert transition(copy, env) == Err(e)")).
evidence := sampled(gen.SeededFaultRun, 10).
```

#### AC-VER-013.3 — Memory and input limits are enforced

- **Criterion:** Every target runs with `-rss_limit_mb=2048` and `-timeout=5`; a seeded input that allocates 2049 MiB is reported as out-of-memory in 100 % of 5 runs, and the smoke run reports zero such events on the stack tip.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(T, fuzz_target,
            holds(rss_limit_mb(fuzz.run_flags(T)) == 2048 and timeout_seconds(fuzz.run_flags(T)) == 5))
    & all(R, fuzz_run,
            holds(allocated_mib(input(R)) == 2049) => holds(oom_events(R) >= 1))
    & all(T, fuzz_target,
            holds(oom_events(fuzz.smoke_run(T)) == 0)).
evidence := [exhaustive, sampled(gen.SeededAllocationRun, 5), exhaustive].
```

#### AC-VER-013.4 — Fuzzing runs on Linux only

- **Criterion:** The CI configuration runs fuzz targets only on the x86-64 Linux runner and contains no Windows fuzz job; the configuration check finds exactly one fuzz job per stack, and no target of §2 is run on Windows.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(J, ci.job,
            holds(array.len(ci.targets_run(J)) >= 1) => holds(ci.platform(J) == NativeX86_64Linux()))
    & all(J, ci.job,
            holds(ci.platform(J) == NativeX86_64Windows()) => holds(array.len(ci.targets_run(J)) == 0))
    & holds(array.len(ci.fuzz_jobs()) == 1)
    & all(T, fuzz_target, all(J, ci.job,
            holds(array.contains(ci.targets_run(J), T))
            => holds(ci.platform(J) \== NativeX86_64Windows()))).
evidence := [static("CI configuration of the stack"), static("CI configuration of the stack"), static("CI configuration of the stack"), static("CI configuration of the stack")].
```

#### AC-VER-013.5 — Crash regressions are committed and replayed

- **Criterion:** Every file under `fuzz/corpus/<target>/regressions/` is replayed by a unit test in the owning crate, and each replay satisfies the oracle of the target, in 100 % of files.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, fuzz_regression_file,
        holds(array.len(fuzz.replay_tests_in_crate(F, fuzz.owning_crate(F))) >= 1
              and fuzz.oracle(target(F), contents(F), fuzz.run_target(target(F), contents(F))))).
evidence := exhaustive.
```

#### AC-VER-013.6 — Every decoder entry point has exactly one target

- **Criterion:** Let E be the decoder entry points of SEC untrusted-input.md §1, rows U1 to U22, counted as §2.1 counts them, with the stdio frame of row U21 counted as one entry point (the target `fuzz_mcp_frame` of §2.2). The format readers of rows 18 to 23 of §2.1 are the registry rows U15 to U20. Each entry of E has exactly one target whose row names it: the static check reports, in 100 % of entries, zero entries of E without a target, zero entries of E with two targets, and zero targets of §2.1 or §2.2 that name no entry of E. The set of targets in `fuzz/fuzz_targets/`, the `[[bin]]` entries of `fuzz/Cargo.toml` and the rows of §2.1 and §2.2 are equal. The count of targets is a consequence of E and is not fixed by this criterion (ADR-1111 rule 2, as amended by ADR-1113 rule 1 and ADR-1114 rule 1).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, untrusted_entry_point,
            holds(array.len(fuzz.targets_naming(E)) == 1))
    & all(T, fuzz_target,
            holds(array.len(fuzz.entries_named_by(T)) >= 1))
    & holds(array.sort(fuzz.target_files()) == array.sort(fuzz.bin_entries())
            and array.sort(fuzz.bin_entries()) == array.sort(fuzz.section_rows())).
evidence := [static("untrusted-input.md section 1 rows U1 to U22 against the target rows of fuzzing.md section 2"), static("the target rows of fuzzing.md section 2 against untrusted-input.md section 1"), static("fuzz/fuzz_targets, fuzz/Cargo.toml and the rows of fuzzing.md sections 2.1 and 2.2")].
```

#### AC-VER-013.7 — Every target has an oracle row

- **Criterion:** Every row of §2.1 and §2.2 has a non-empty oracle cell that names a predicate over the input and the result, and the static check finds zero empty oracle cells, in 100 % of rows.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, fuzz_target_row,
        holds(str.byte_len(oracle_cell(R)) >= 1 and array.len(fuzz.oracle_predicates(R)) >= 1)
        & all(A, str, holds(array.contains(fuzz.oracle_argument_names(R), A)) => holds(A == "input" or A == "result"))).
evidence := static("the oracle column of fuzzing.md sections 2.1 and 2.2").
```

## 7. Invariants

INV-VER-008 (a fuzz target's oracle never depends on the run's ordering or timing) is defined in
[invariants.md](invariants.md).

## 8. Error behaviour

A failing target writes the artifact and exits non-zero; the gate reports the target name, the
artifact path and the oracle assertion text. A target never catches its own panic to continue.

## 9. Edge cases

- An empty input is valid for every target and must satisfy its oracle; the seed corpus includes it.
- Input larger than 64 KiB is not generated by the seed corpus but is generated by libFuzzer; the
  oracle still applies.
- A decoder that accepts a non-canonical encoding violates the `fuzz_canonical_decode` oracle; the
  fix is in the decoder, not in the oracle.

## 10. Platform considerations

Fuzz targets are native only and run on x86-64 Linux with the nightly toolchain pinned by PLAT. The
development host is Windows, and `cargo-fuzz` does not support it, so no target runs on Windows; the
gate runs every target of §2 on Linux (AC-VER-013.4). macOS may run the targets but the gate uses Linux only.

Sanitizers and assertions of the fuzz build (the defaults of `cargo-fuzz`, which §3 passes explicitly):

- **AddressSanitizer** (`--sanitizer address`), the libFuzzer default for `cargo-fuzz`. It detects
  memory errors and is kept on for every target.
- **Debug assertions and overflow checks** are on in the fuzz build, which is the default of
  `cargo-fuzz` (not `-O`). An arithmetic overflow in a parser is a panic and therefore a failure.
- **No undefined-behaviour sanitizer.** Rust has no UndefinedBehaviorSanitizer equivalent of the C and C++
  one. Undefined behaviour in the parser crates is excluded by the rule that forbids `unsafe` in them
  (SEC untrusted-input.md P1), not by a fuzz sanitizer.

## 11. Security considerations

Every decoder in §2.1 is a boundary to untrusted input. The fuzz gate is the evidence that those
boundaries return typed errors rather than abort. The memory cap of §3 keeps a fuzz run from exhausting
the machine (tiers-ci.md §2 gives the test memory policy).

## 12. Interaction behaviour

Not applicable: fuzzing has no user interaction.

## 13. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-016` (smoke runs), `TEST-VER-017` (seeded fault),
`TEST-VER-018` (crash regressions), `TEST-VER-055` (target bijection, oracle rows),
`TEST-VER-050` (Linux only).

## 14. Limits

- Smoke: 60 s per target. Per-input timeout: 5 s. RSS limit: 2048 MiB.
- Seed file: at most 65 536 bytes. Command sequence in `fuzz_transaction_sequence`: at most 64 commands.
- Targets: 30 at this revision (24 decoder targets and 6 function or text targets). The count follows
  the registry entry points (AC-VER-013.6).

## 15. References

- [cargo-fuzz guide](https://rust-fuzz.github.io/book/cargo-fuzz.html) (installation, `fuzz init`, `fuzz run`, `tmin`, `cmin`); Linux and macOS are the supported hosts.
- [cargo-fuzz source](https://github.com/rust-fuzz/cargo-fuzz/blob/main/src/main.rs): default sanitizer (address), debug assertions and overflow checks in the fuzz build; the `--sanitizer` option of [PR 98](https://github.com/rust-fuzz/cargo-fuzz/pull/98/files).
- [libFuzzer options](https://llvm.org/docs/LibFuzzer.html) (`-max_total_time`, `-rss_limit_mb`, `-timeout`, `-use_value_profile`).
