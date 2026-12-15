# Deterministic replay and cross-platform conformance

Owner: VER. Subsystem index: [index.md](index.md). A replay log is a recorded sequence of command
envelopes with the state hashes and effect hashes the core produced for them. Replaying it on any
platform must reproduce every hash. Conformance runs the same logs natively and in the browser and
compares the results. The core functions tested are `transition` and `query` (ARCH). The hashes
used here are defined in §1.1 and fixed by ADR-1109.

## 1. Replay log

A replay log is data. Its canonical encoding (ADR-0006 canonical postcard) is stored in the corpus.

The types of a log (`type:ReplayLog`, `type:ReplayHeader`, `type:ReplayStep`, `type:ExpectedOutcome`,
`type:LogId`, `type:FixtureId`, `type:ErrorCodeText`) are defined in [types.md](types.md). The header's
`fixture` names a code-built initial state (§2); `initial_state` is checked before step 0; every step's
`index` equals its position.

Effects are not executed by replay. Results of effects that a live session would feed back are
themselves recorded as steps whose envelope is a `Command::EffectResult` (ARCH §4), so a replay
needs no effect runner.

Only steps whose envelope has `ExecutionMode::Execute` are recorded. A step whose envelope has
`ExecutionMode::DryRun` is rejected with `ReplayRejection::DryRunStep` (ADR-1109, rule 4). A dry run
produces no state to hash, so `ExpectedOutcome` cannot describe it; the dry-run equality of
AC-VER-020.2 is tested by property, not by replay.

### 1.1 State hashes

Two hashes of an `AppState` are defined. Both are BLAKE3 digests (`blake3::hash`) of the canonical
encoding (ADR-0006: postcard with ordered maps only) of a value that VER names here. VER's definition
(ADR-1109) is the one every area uses: PLAT's platform contract references it and does not restate it
(rulings-r1 R7.7).

| Name | Input value | Used by |
|---|---|---|
| `state_hash(s)` | `s.project`, the whole `ProjectState` including `id_counters` | `ExpectedOutcome::Ok`, the state checks of the transition oracle (fuzzing.md §5), the conformance records (§5) |
| `undo_hash(s)` | `s.project` with `id_counters` replaced by the empty map | the undo and redo checks (command-conformance.md §2 steps 4 and 5), AC-VER-014.3 |

Rules:

1. The `derived` layer is excluded from both hashes (contracts §3: derived data is never undone and
   is a cache that may be absent). Compiled exports are checked by the export hash of §5, not by
   `state_hash`.
2. The `session` and `ui` layers are excluded from both hashes. Undo cursors and selection change
   on every undo, so including them would make an undo check fail on a correct undo.
3. `undo_hash` removes `id_counters` because undo never lowers them (REQ-DATA-028); an id allocated
   by an undone command is never reissued. Every other project field is restored by undo
   (REQ-PER-041), so `undo_hash` is restored exactly.
4. Both hashes are functions of the value only. They read no clock, no environment variable and no
   cache state.

## 2. Fixtures

A fixture is a function in `eidovra-conformance` that builds an `AppState` from code. Fixtures are
code, not stored files, so their results are checked by the initial-state hash in the header.
`fixtures::build(name)` is pure and returns `None` for an unknown name. The fixture set is
versioned: a change to a fixture's output changes its hash, and every log naming it is rejected with
`ReplayRejection::InitialStateMismatch` until the logs are regenerated under review (§6).

The fixture set is the table below. A name not in the table is unknown.

| Name | Construction from code | Initial `state_hash` |
|---|---|---|
| `empty_document` | One `ProjectState` with one project and one document that has no assets, sprites, generators, scenes, clips or overrides. The replica is `ReplicaId(1)`, all counters are zero, `session` holds the document open at its baseline revision, `ui` is the default layout, `derived` is empty. | The named vector `<V-EMPTY-DOCUMENT>`, line `V-EMPTY-DOCUMENT` of `vectors/fixture-hashes.tsv` (test-data.md §1), written by `conformance vectors fixture-hashes`; checked by TEST-VER-007 and TEST-VER-053 |
| `sprite_4x4` | `empty_document` with one sprite of one 4 × 4 RGBA frame and one normal layer, the cel filled with `Rgba8` value `(0, 0, 0, 255)`, and the sprite palette `[(0, 0, 0, 255)]`. | The named vector `<V-SPRITE-4X4>`, line `V-SPRITE-4X4` of the same file, written by the same command and checked the same way |

`fixtures.rs` holds no hexadecimal value: `EMPTY_DOCUMENT_HASH` and `SPRITE_4X4_HASH` are the names of the two vectors above, read by the confined loader from `vectors/fixture-hashes.tsv`, and the `initial_state` of every corpus log is the value of the vector of its fixture.

`empty_document` is the fixture of `fuzz_command_json` and `fuzz_transaction_sequence` (fuzzing.md §2).

## 3. Replay algorithm

```text
replay(log):
  state := fixtures::build(log.header.fixture) or reject UnknownFixture
  if state_hash(state) != log.header.initial_state: reject InitialStateMismatch
  for (i, step) in log.steps:
      if step.index != i: reject IndexGap at i
      env := decode_canonical(step.envelope) or reject MalformedLog at i
      if env.mode == DryRun: reject DryRunStep at i
      result := transition(state, env)
      effects_hash := hash(canonical(effects of result))   // Ok case; empty list on Err
      match (step.expected, result):
        (Ok{state_hash}, Ok((new, _))):
            if state_hash(new) != state_hash: diverge StateHash at i
            if effects_hash != step.expected_effects_hash: diverge EffectsHash at i
            state := new
        (Err{code}, Err(e)):
            if e.code.text != code: diverge ErrorCode at i
            if effects_hash != step.expected_effects_hash: diverge EffectsHash at i
        (expected, actual):  diverge OutcomeKind at i
  return Match { steps: len }
```

`transition` is called as the total pure function; `query` is not part of a log, because queries
never change state and are verified by their own tests (ARCH). The function is pure and
deterministic: the same log gives the same verdict on every platform (INV-VER-002).

The verdict is `type:ReplayVerdict`. Its divergence carries the expected and actual values as
`type:DivergenceValue`, so that a hash, an error code and an outcome kind each have their own
representation ([types.md](types.md)). The field tells which representation is used:

| `DivergenceField` | Compared value | `DivergenceValue` variant |
|---|---|---|
| `StateHash` | `state_hash` of the expected and of the new state | `Hash` |
| `EffectsHash` | `effects_hash` of the expected and of the returned effects | `Hash` |
| `ErrorCode` | the expected code text and the code of the returned error | `Text` |
| `OutcomeKind` | the expected outcome (`Ok` or `Err`) and the returned outcome | `Kind` |

## 4. Corpus

The corpus is the directory `crates/eidovra-conformance/corpus/` with:

- `logs/<log_id>.replay`: canonical encoding of one `ReplayLog`;
- `corpus.manifest`: canonical encoding of `CorpusManifest` (below).

The manifest is `type:CorpusManifest` with entries of `type:CorpusEntry` ([types.md](types.md)). Its
`expected_report_hash` (§5) is the reference every platform must reproduce; each `file_hash` is the
BLAKE3 of the file bytes (INV-VER-001).

Size and subset rule (one rule for the heavy corpus and the routine subset):

1. The corpus holds at least 1000 steps in at least 50 logs.
2. The routine tier replays the first 50 logs by `log_id` order, which is the whole corpus when the
   corpus holds exactly 50 logs and a strict subset when it holds more.
3. The heavy tier replays every log.
4. A corpus with fewer than 50 logs or fewer than 1000 steps fails the routine tier (AC-VER-008.3).

Each `.replay` file is at most 256 KiB. Generation is done by `conformance corpus regenerate`, which
writes files to a fresh output directory first; a regenerated corpus replaces the committed one only
in a commit that carries a review record (golden-snapshot-subjective.md §4).

Corpus logs are generated by the random streams of property-exhaustive.md §1 rule 7, using the one
data-generation key that rule permits for the corpus, the key text `"corpus." + log_id`. A corpus is data and
not a test, so the key is not a test path. Regeneration is reproducible (AC-VER-012.5).

## 5. Conformance report

The report is `type:ConformanceReport`, whose records are `type:ConformanceRecord` and whose platform is
`type:PlatformId` ([types.md](types.md)). A record has, per step of every log, the `state_hash`, the
`effects_hash` and, when the step's new `derived` layer holds a compiled export, the `export_hash`: the
content hash of that compiled export as the derived store holds it (contracts §3, §5). `report_hash`
is the BLAKE3 of the canonical encoding of the records, and it excludes `platform` so that reports
from different platforms are comparable. The conformance binary writes the report and exits with
status 0 when every log returns `ReplayVerdict::Match` and the report hash equals
`CorpusManifest::expected_report_hash`.

Export steps are steps of the corpus whose command is an EXP export request (namespace `export`,
EXP). They are replayed by the same algorithm; their output is compared through `export_hash`, so an
export that differs on one platform changes the report hash.

Runners. Every `PlatformId` has one runner, and the runner belongs to the reference runner list of PLAT:

| `PlatformId` | Runner | Gate |
|---|---|---|
| `NativeX86_64Linux` | The Linux x86-64 reference runner | G3 |
| `NativeAarch64Linux` | The Linux aarch64 reference runner (PLAT must register one) | G3 |
| `NativeX86_64Windows` | The Windows x86-64 development host | G3 |
| `Wasm32HeadlessChrome` | Headless Chrome, `wasm-pack test --headless --chrome` | G3 |
| `Wasm32HeadlessFirefox` | Headless Firefox, `wasm-pack test --headless --firefox` | G3 |

A platform whose runner is not available blocks G3 acceptance of the stack. The gate records the
platform as `not run` by name; it never counts as a pass and no waiver exists in this file.

On wasm32 the same run executes inside `wasm-bindgen-test` in headless Chrome and headless Firefox,
in the integration test binary of `eidovra-conformance` under `cfg(target_arch = "wasm32")` (the
wasm test is not a fourth test binary; tiers-ci.md §1.1). The test asserts the report hash equals the
committed value. A failing assertion prints the first differing `ConformanceRecord` (log id and step)
and the two hashes.

## 6. Procedure for an intended change

1. The author changes the core, regenerates the corpus into a fresh directory, and runs the
   conformance binary on the native reference platform.
2. The regenerated logs and the new `expected_report_hash` are reviewed: the review names each
   changed `log_id`, the step of the first change, and the reason, in a review record
   ([golden-snapshot-subjective.md](golden-snapshot-subjective.md) §4).
3. Only then are the corpus files replaced. Any platform that does not reproduce the new hash
   blocks the change, and the platform difference is a deficiency against the core.

## 7. Requirements

### REQ-VER-007 — Command logs replay to identical hashes

- **Statement:** A replay log reproduces every recorded state hash, effect hash and error code of its `Execute` steps, and any difference is reported with the step index, the field that differs and both values.
- **Priority:** must

#### AC-VER-007.1 — Every corpus log replays to Match

- **Criterion:** Every `.replay` file of the corpus returns `ReplayVerdict::Match` with `steps` equal to its manifest step count, in 100 % of logs in the heavy tier and in the first 50 logs by `log_id` order in the routine tier.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("replay-corpus", "heavy tier: every log"), fixture("replay-corpus", "routine tier: the first 50 logs by log_id order")].
do := [replay(L)].
expect := [replay(L) == Match(steps(ver.manifest_entry(L)))].
```

#### AC-VER-007.2 — A single corrupted state hash is located exactly

- **Criterion:** For 1 000 mutations, each changing one byte of the `state_hash` of one `Ok` step of one corpus log (the step and the log chosen by the random stream rule of property-exhaustive.md §1 rule 7), `replay` returns `Divergence` with `step` equal to the mutated step and `field` equal to `StateHash` in 100 % of mutations. Steps with `Err` outcome have no state hash and are not chosen.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("replay-corpus", "every log"), generated(1000, "mutations M of one byte of the state_hash of one Ok step of one corpus log, log and step drawn with the key text \"test:\" + test_path")].
do := [replay(ver.mutated_log(M))].
expect := [ver.verdict_variant(replay(ver.mutated_log(M))) == "Divergence", step(replay(ver.mutated_log(M))) == ver.mutated_step(M), field(replay(ver.mutated_log(M))) == StateHash(), ver.outcome_tag(ver.mutated_step(M)) == 0].
```

#### AC-VER-007.3 — Replay is a function of the log

- **Criterion:** For every corpus log, two calls to `replay` in one process and one call in each of two processes give equal `ReplayVerdict` values (derived `PartialEq`), in 100 % of logs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("replay-corpus", "every log")].
do := [ver.replay_call(L, 1, 1), ver.replay_call(L, 1, 2), ver.replay_call(L, 2, 1), ver.replay_call(L, 3, 1)].
expect := [ver.replay_call(L, 1, 1) == ver.replay_call(L, 1, 2), ver.replay_call(L, 1, 1) == ver.replay_call(L, 2, 1), ver.replay_call(L, 1, 1) == ver.replay_call(L, 3, 1)].
```

#### AC-VER-007.4 — Replay executes no effects

- **Criterion:** A replay over the whole corpus performs zero calls to any effect runner, counted by a test double that panics on call; the double records zero calls in 100 % of logs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(L, replay_log, holds(ver.effect_runner_calls(L) == 0)).
evidence := exhaustive.
```

#### AC-VER-007.5 — Behaviour changes come with a log

- **Criterion:** Each change to the result of a command or query carries at least one new or modified corpus log, named in the review record of that change; the review checklist item is checked for every change that alters `expected_report_hash`.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["the reviewer reads the review record of each change that alters the result of a command or a query", "the reviewer finds in the record at least one new or modified corpus log, named by log_id", "the reviewer checks the review checklist item of each change that alters expected_report_hash"].
expect := [array.len(ver.named_corpus_logs(C)) >= 1, ( ver.alters_expected_report_hash(C) -> ver.checklist_item_checked(C) ; true )].
```

#### AC-VER-007.6 — Dry-run steps are rejected

- **Criterion:** For 1 000 logs in which one step's envelope is set to `ExecutionMode::DryRun`, `replay` returns `Rejected` with `ReplayRejection::DryRunStep` and the index of that step, in 100 % of logs, and no log of the committed corpus contains a `DryRun` envelope.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, "corpus logs in which the envelope of one step is set to ExecutionMode::DryRun"), fixture("replay-corpus", "every committed log")].
do := [replay(L)].
expect := [replay(L) == Rejected(Some(ver.dry_run_step_index(L)), DryRunStep()), array.len(ver.dry_run_steps(ver.committed_corpus())) == 0].
```

### REQ-VER-008 — Native and browser builds produce identical conformance reports

- **Statement:** The same corpus, run natively on every required platform and in the browser, produces conformance reports with identical `report_hash`, which equals the committed expected hash, and the same export hashes.
- **Priority:** must

#### AC-VER-008.1 — Native platforms agree

- **Criterion:** `NativeX86_64Linux`, `NativeAarch64Linux` and `NativeX86_64Windows` each produce a report whose `report_hash` equals `CorpusManifest::expected_report_hash`, and the three reports have identical record lists, in 100 % of runs; a platform whose runner is not available is recorded as `not run` and blocks G3 (§5).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [NativeX86_64Linux(), NativeAarch64Linux(), NativeX86_64Windows()].
reference := [expected_report_hash(ver.manifest)].
expect := [report_hash(ver.report(P)) == expected_report_hash(ver.manifest), records(ver.report(NativeX86_64Linux())) == records(ver.report(NativeAarch64Linux())), records(ver.report(NativeX86_64Linux())) == records(ver.report(NativeX86_64Windows())), ( ver.runner_available(P) or (ver.run_record(P) == "not run" and ver.blocks_gate("G3", P)) )].
```

#### AC-VER-008.2 — Browsers agree

- **Criterion:** `Wasm32HeadlessChrome` and `Wasm32HeadlessFirefox` each pass the wasm conformance test, which asserts the report hash equals the expected hash, in 100 % of runs on the two browsers.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [Wasm32HeadlessChrome(), Wasm32HeadlessFirefox()].
reference := [expected_report_hash(ver.manifest)].
expect := [ver.wasm_conformance_result(P) == Passed(), report_hash(ver.report(P)) == expected_report_hash(ver.manifest)].
```

#### AC-VER-008.3 — The corpus meets its size

- **Criterion:** The corpus holds at least 1000 steps in at least 50 logs, and the manifest lists every file in `logs/` with a matching `file_hash`; a corpus that fails either condition fails the routine tier.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ver.corpus_step_count() >= 1000)
    & holds(ver.corpus_log_count() >= 50)
    & holds(ver.log_files_not_matching_manifest() == [])
    & (holds(ver.corpus_step_count() < 1000 or ver.corpus_log_count() < 50 or ver.log_files_not_matching_manifest() \== [])
        => holds((\+ ver.routine_tier_passes()))).
evidence := [concrete, concrete, static("the manifest of the corpus logs directory"), concrete].
```

#### AC-VER-008.4 — A mismatch names its first difference

- **Criterion:** For 100 seeded mismatches (one altered record in a copy of a report), the conformance output names the first differing `(log_id, step)` and both hashes, and the output is at most 1024 bytes, in 100 % of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(100, "copies of a report with one altered record")].
reference := [ver.report(NativeX86_64Linux())].
expect := [ver.output_position(ver.mismatch_output(M)) == ver.first_difference(M), ver.output_hashes(ver.mismatch_output(M)) == [ver.expected_hash(M), ver.actual_hash(M)], array.len(ver.mismatch_output(M)) =< 1024].
```

#### AC-VER-008.5 — Export hashes agree across platforms

- **Criterion:** For every export step of the corpus, the `export_hash` in each platform's report equals the hash of the same step on the native reference platform, in 100 % of export steps on every platform of §5.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("replay-corpus", "every export step"), NativeX86_64Linux(), NativeAarch64Linux(), NativeX86_64Windows(), Wasm32HeadlessChrome(), Wasm32HeadlessFirefox()].
reference := [export_hash(ver.record(ver.report(NativeX86_64Linux()), S))].
expect := [export_hash(ver.record(ver.report(P), S)) == export_hash(ver.record(ver.report(NativeX86_64Linux()), S))].
```

## 8. Invariants

INV-VER-002 (replay is a function of the log) and INV-VER-007 (conformance reports are equal across
platforms) are defined in [invariants.md](invariants.md).

## 9. Error behaviour

A malformed or rejected log is a test failure, reported with its `ReplayRejection`. The conformance
binary never repairs a corpus: a `Rejected` verdict is never converted into a `Match`. A platform
that cannot run is a `not run` record, which fails the gate (§5).

## 10. Edge cases

- A log with zero steps replays to `Match { steps: 0 }` and its report contributes no records.
- A step whose envelope is valid but whose command is a `Transaction` replays as one step; its
  inner commands are not separate steps.
- An `Err` step leaves the state unchanged (ARCH §4). Replay carries the state before the step
  forward, and the corpus generator asserts that `state_hash` before and after every `Err` step is
  equal before it writes a log.
- An `Ok` step whose new state equals its old state (a no-op, REQ-PER-031) still records a
  `state_hash`; the comparison is the same.

## 11. Platform considerations

Native and wasm32 use the same `transition` code (ARCH). Platform differences are not expected in
the core, so any difference found by this file is a defect of the core or of a platform adapter
that leaked into it (contracts §17 rule 7).

## 12. Security considerations

The `.replay` files are untrusted input for the decoder. The decoder is a fuzz target
([fuzzing.md](fuzzing.md) §2, target `fuzz_replay_log`). The conformance binary opens only paths given
on its command line and writes only to the output directory it is given.

## 13. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-007` (replay), `TEST-VER-008` (conformance),
`TEST-VER-009` (corpus size and listing), `TEST-VER-053` (dry-run rejection and fixtures),
`TEST-VER-054` (export hashes).

## 14. Limits

- Steps per log: 4096 (the envelope count limit of ARCH transactions); logs over the limit are split.
- Corpus total: at least 1000 steps in at least 50 logs; each file at most 256 KiB.
- Routine replay subset: the first 50 logs by `log_id`.
- Conformance output: at most 1024 bytes on failure.

## 15. Platform matrix references

- Chrome and Firefox headless runs are described in the wasm-bindgen guide, [testing in headless browsers](https://rustwasm.github.io/docs/wasm-bindgen/wasm-bindgen-test/browsers.html).
