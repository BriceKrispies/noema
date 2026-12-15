# Golden images, snapshots and subjective visual evaluation

Owner: VER. Subsystem index: [index.md](index.md). Golden images are produced by the canonical
renderer (contracts §13, ADR-0004) from reference scenes and from request corpora. Snapshots cover
text surfaces. Visual quality that cannot be measured is judged by a rubric and recorded in review
records. Goldens are keyed by render request and hashed as canonical raw pixels (ADR-1103, ADR-1112).

## 1. Reference scenes and request corpora

The reference scenes are authored scene documents named by ART (art direction) in its reference
scene list (ADR-0014). VER does not define scenes. VER requires that every reference scene named by
ART has exactly one golden record per view and width named by the scene, one rubric entry, and that
the palette corpus of [property-exhaustive.md](property-exhaustive.md) §2.4 contains the palette of
each scene.

A scene name is `[a-z0-9_]{1,48}`; a view name is `[a-z0-9_]{1,48}`. The conformance harness builds
each scene by a fixture (replay-conformance.md §2) and renders it with `eidovra-render-core` at the
view and width named by the scene.

A request corpus is a set of render requests that is not a scene list (for example the forty
headless requests of AUTO REQ-AUTO-009). Its goldens are records of the same type, keyed the same way,
and are stored under the non-scene category of test-data.md §1.

### 1.1 Scenario goldens

A **scenario** is a scenario document of reference-scenarios/ (SCN). Its fixture goldens are not reference
scenes of ART (reference-golden.md) and are registered here, in this section, so that every golden file a
scenario names has one key and one manifest entry. VER defines the keys and the record types; SCN defines
the steps that produce the values.

- **Scene names.** A scenario scene name is `[a-z0-9_-]{1,48}`; it may contain `-` (SCN-01 names
  `scn01-creature`, SCN-05 names `scn-05`). The same grammar (`type:SceneName` of types.md) covers the reference-scene names of ART (`RefSceneId`), so a reference golden and a scenario golden share one `GoldenKey` shape (scene, view, width).
- **Image scenario goldens.** A canonical render of a scenario is a `GoldenRecord` with a `GoldenKey` whose
  `scene` is the scenario scene name and whose `view` is one or more segments of `[a-z0-9_-]{1,48}` joined by
  `.` (for example `creature-01.before.side`). The file is
  `crates/eidovra-conformance/goldens/<scene>.<view>.<width>.golden`. The file name is parsed from its ends:
  `<scene>` is the text before the first `.`, `<width>` the text after the last `.`, and `<view>` the text
  between. An image scenario golden has one entry in `goldens/manifest.bin` (§2), sorted by `GoldenKey`.
- **Frame sequences.** A golden of several canonical frames (a walk of eight frames) is one `GoldenRecord`
  whose `height` is the frame count times the frame height and whose `pixels` are the frames concatenated in
  frame order, row-major, with no padding. Its key has the width of one frame.
- **Value scenario goldens.** A value that is not an image (a list of content hashes, a sandbox state hash with
  its event count, a count) is a `ValueGoldenRecord` (types.md, `type:ValueGoldenRecord`), stored as
  `crates/eidovra-conformance/goldens/values/<scene>.<name>.golden`, where `<scene>` is the text before the first
  `.` and `<name>` is the rest of the stem (it may contain `.` and digits). Its entries live in
  `crates/eidovra-conformance/goldens/values/manifest.bin` (canonical encoding of
  `Vec<ValueGoldenManifestEntry>`, sorted by `ValueGoldenKey`), with the same fields and the same review rule as
  `GoldenManifestEntry` (§4). The directory decides the kind: an image golden is never under `values/`.
- **Comparison.** An image scenario golden is compared as §2 states. A value golden passes when its canonical
  encoding equals the stored one, byte for byte.
- **Registered scenario goldens.** The scenario goldens named by the scenarios are the rows of this table. The
  harness generates each one by the golden update process of §2 (`conformance golden update`), with the scenario
  fixture named in the row.

| Scenario | Golden file | Kind | Source | Content |
|---|---|---|---|---|
| SCN-01 | `scn01-creature.side.64.golden` | image, `GoldenKey` (scene `scn01-creature`, view `side`, width 64) | step 12 of SCN-01 (rest pose, canonical render) | one canonical frame |
| SCN-01 | `scn01-creature-coloured.side.64.golden` | image (scene `scn01-creature-coloured`, view `side`, width 64) | step 15 (coloured creature) | one canonical frame |
| SCN-01 | `scn01-creature-walk.side.64.golden` | image (scene `scn01-creature-walk`, view `side`, width 64) | step 27 (walk, playhead at 250000 µs) | eight frames, §1.1 frame sequence rule |
| SCN-05 | `scn-05.creature-01.before.side.256.golden` | image (scene `scn-05`, view `creature-01.before.side`, width 256) | step 10 | one canonical frame |
| SCN-05 | `scn-05.creature-01.after.side.256.golden` | image (scene `scn-05`, view `creature-01.after.side`, width 256) | step 15 | one canonical frame |
| SCN-05 | `scn-05.creature-03.before.side.256.golden` | image (scene `scn-05`, view `creature-03.before.side`, width 256) | step 10 | one canonical frame |
| SCN-05 | `values/scn-05.family.members.golden` | `ValueGoldenRecord`, `Hashes` (three member content hashes, member order) | step 7 | three hashes |
| SCN-05 | `values/scn-05.creature-01.locomotion.1200.golden` | `ValueGoldenRecord`, `StateHash` | step 16, state at step 1200 | sandbox state hash and event count |
| SCN-05 | `values/scn-05.revisions.golden` | `ValueGoldenRecord`, `Count` | step 18 | entry count of the comparison |
| SCN-05 | `values/scn-05.creature-01.delta.golden` | `ValueGoldenRecord`, `Count` | AC-SCN-505.3 | count of differing pixels of the two creature-01 records |
| SCN-05 | `values/scn-05.creature-02.payload.golden` | `ValueGoldenRecord`, `Hash` | AC-SCN-508.1 | BLAKE3 hash of the compiled payload of creature-02 |

The step numbers name the steps of the scenario document that produces the golden; the scene inputs are the
scenario's preconditions and steps up to that step, executed by the harness on the scenario fixture of
replay-conformance.md §2. The golden update process records each golden's manifest entry, and a changed
golden needs a reviewed `GoldenChange` (§4) as for every other golden.

## 2. Golden records and comparison

The types `type:GoldenRecord`, `type:GoldenKey`, `type:GoldenColourMode`, `type:SceneName`,
`type:ViewName` and `type:GoldenManifestEntry` are defined in [types.md](types.md). A golden's
`pixels` is row-major from the top-left corner, with `bytes_per_pixel` bytes per pixel in its colour
mode (4, 2 or 1), and no padding; `pixels` length is checked on decode. `bytes_per_pixel` is 4, 2 or 1
for the three modes.

Files: `crates/eidovra-conformance/goldens/<scene>.<view>.<width>.golden` (canonical encoding of
`GoldenRecord`) and `crates/eidovra-conformance/goldens/manifest.bin` (canonical encoding of
`Vec<GoldenManifestEntry>`, sorted by `GoldenKey`). A PNG preview `<scene>.<view>.<width>.png` is written
beside each golden for human inspection. A PNG preview is never compared as bytes (ADR-1103); the
headless path is compared through its decoded pixels (§6, AC-VER-009.6).

Comparison:

- **Exact (canonical renders).** A golden passes when the rendered `GoldenRecord` has the same key,
  height and mode, and `pixels` is byte-equal, and the content hashes are equal. Zero differing bytes
  is required.
- **Exact (GPU previews).** A GPU render passes against the canonical golden when
  `pixel_delta(preview, golden)` gives zero mismatched pixels, that is zero differing bytes, for every
  feature (ADR-0016). The GPU path is integer arithmetic after the quantization boundary, shared with the
  canonical renderer, so no tolerance applies and none is defined ([numerics.md](numerics.md) §2.1).

**Hash function.** Every content hash of a golden, a manifest entry or a review is BLAKE3 (ADR-1103,
ADR-1112 rule 3). No SHA-256 is a VER hash: the SHA-256 of PNG bytes is EXP's encoder property and is
never compared by VER (ADR-1112 rule 2). Goldens are keyed by `GoldenKey` (scene, view, width), one key per
render request, so a reference scene and each request of a request corpus have the same key form.

## 3. Subjective rubric

A subjective evaluation scores each reference scene on six items. Each item is an integer from 1
to 5. The anchors are the anchor at 3 and the anchor at 5; the scores 2 and 4 are defined by the two
anchors:

| Score | Meaning for one item of one scene |
|---|---|
| 1 | The anchor at 3 fails for every element of the scene the item covers |
| 2 | The anchor at 3 is met for some elements of the scene and fails for the rest |
| 3 | The anchor at 3 is met for every element of the scene the item covers |
| 4 | The anchor at 3 is met for every element, and the anchor at 5 is met for some of them and fails for the rest |
| 5 | The anchor at 5 is met for every element, and no reviewer names a fault |

The item table gives each item's anchors, and says which part of each anchor a measurable sibling
tests. A part with no measurable sibling is judged by the reviewer only and is marked so; no
measurable claim is made for it.

| Item | Name | Anchor at 3 | Anchor at 5 | Measured part | Judged only |
|---|---|---|---|---|---|
| R1 | Silhouette legibility | The subject is identifiable from its outline at 1× scale | The outline alone separates every part of the subject | Anchor 3 by AC-VER-011.5 (silhouette coverage equals the geometry-derived mask) | Anchor 5 (separation of parts by outline alone) |
| R2 | Palette adherence | Colours are from the ART palette | Colour ramps step in the ART ramp order | Anchor 3 by AC-VER-011.3 (membership and count); anchor 5 by AC-VER-011.7 (ramp order) | None |
| R3 | Dither discipline | Dither appears only where the ART dither policy allows | Dither follows the ART pattern at every boundary where it is allowed | Anchor 3 by AC-VER-011.3 (dither regions); anchor 5 by AC-VER-011.8 (pattern at every allowed boundary) | None |
| R4 | Outline consistency | Outlines have the width of the ART outline policy | Outlines are continuous and use the policy's colour rule | Anchor 3 by AC-VER-011.4 (outline widths) | Anchor 5 (continuity and colour rule) |
| R5 | Scale and depth reading | A small figure reads against its environment layers | Foreground, midground and background separate by value and hue | Anchor 3 is judged; anchor 5 in value by AC-VER-011.5 (depth order) and AC-VER-011.10 (value separation of adjacent layers) | Anchor 3 (reading of a small figure) and anchor 5 in hue |
| R6 | Animation readability | Key poses of a clip are distinct at 1× scale | Each key pose reads without its neighbours | Anchor 3 by AC-VER-011.4 (every pair of key poses distinct); anchor 5 by AC-VER-011.9 (distinct from both neighbours) | None |

Pass rule for one scene: all six integers are at least 3 and their mean is at least 4.0. The rule
is evaluated by code on the recorded scores (TEST-VER-012), so a record that fails it cannot be
accepted.

### 3.1 ART view judgement (five items)

ART judges each golden view on five questions, R1 to R5 of rendering/art-direction/constraints-metrics.md
("Subjective judgement"): detail, creatures, layering, palette and dither. They are the five variants of
`type:RubricItem` named `DetailNature`, `CreaturePattern`, `LayerDepth`, `PaletteHarmony` and
`DitherDeliberate`, and the subject is `ReviewSubject::ArtViewJudgement { key, art_direction_hash }`, where
`key` is the view's `GoldenKey` and `art_direction_hash` is the hash of the art direction the judged golden
was rendered with. The scene rubric of this section (six items) is not applied to these records, and the
ART view rubric is not applied to scene records. The ART judgement has its own anchors and table in
constraints-metrics.md; this file defines only how its records are validated.

Review rule (ART AC-ART-025.1, applied by code to the `RubricScore` values of the records of one view and
one round):

1. Exactly two reviewers score each question. Each reviewer has its own `ReviewRecord`, whose `reviewer`
   and `implementer` labels differ (AC-VER-011.6). Scores are integers from 1 to 5.
2. Let `a` and `b` be the two scores. If `|a - b| <= 1`, the question's score is `(a + b) / 2` in `f64`.
3. If `|a - b| >= 2`, a third record from a third reviewer scores the question; the score is the median of
   the three integers. A third record is required exactly when the first two differ by 2 or more, and no
   other third record is accepted for the question.
4. A question passes when its score is at least 3.0.

The record check of AC-ART-025.2 is the validator of AC-VER-011.2 applied to `ArtViewJudgement` records
(item set of five, integer scores, label check) together with the count and median rule above.
The golden revision history and the art direction hash of a golden are held by ART's `GoldenRevision` store,
not by these records (types.md, `type:GoldenManifestEntry`).

Reference material: the rubric is applied to the golden renders and to the reference images that a
person supplies, when they are supplied (ADR-0014). Reference images are recorded by content hash
in the review record and are never compared by pixel.

## 4. Review records and update procedure

The record is `type:ReviewRecord`; its subject, scores, rubric item, decision and identifier types are
`type:ReviewSubject`, `type:RubricScore`, `type:RubricItem`, `type:ReviewDecision`, `type:ReviewId` and
`type:ReviewerLabel` ([types.md](types.md)). `implementer` is the label of the agent or person who made
the change judged; `render_content_hash` is the hash of the render that was judged.

The subject kinds of `ReviewSubject` (types.md) and the rules that use them: `GoldenChange` (this section),
`CorpusChange` (replay-conformance.md §6), `PublicSurfaceChange` (§5), `RoundJudgement` (§3),
`ArtViewJudgement` (the ART view rule of §3), `WorkloadOutputChange` (performance.md §3: the review names the
workload and the new output hash, and resets the baseline output) and `ThirdPartyAdmission` (test-data.md §2:
the review names the file, its source URL and licence). Every review record takes one of these seven subjects.

Update procedure for a golden that changes:

1. The author regenerates the golden into a fresh directory with
   `conformance golden update --scene <name> --view <view> --width <width> --out <fresh dir>`; the
   command refuses to overwrite.
2. The author writes a `GoldenChange` review record with the previous hash and the reason.
3. A reviewer who is not the author renders the scene, judges it with the rubric, and records
   `Accept` or `Reject`. An accepted record is the only way `GoldenManifestEntry::review` is set.
4. The new golden and manifest entry replace the old ones in one commit that cites the review id.

A golden whose content hash changed and whose manifest `review` field is `None` fails the routine tier
(gate G2, AC-VER-009.4; tiers-ci.md §3).

## 5. Snapshot tests

Snapshot tests use `insta`. A snapshot is a committed text file under
`crates/eidovra-conformance/tests/integration/snapshots/` (`insta` is a tool-only crate, crate-graph §4). The surfaces snapshotted are:

| Surface | Source | Snapshot name |
|---|---|---|
| MCP tool list with JSON Schema of each tool | `eidovra-mcp` generator (ui-mcp-tests.md §2) | `mcp_tools` |
| Error catalogue: every `err:` code, its message template and its details keys | Registry walk of all owners' `err:` tables | `error_catalogue` |
| Identifier prefix table | `eidovra-base` (DATA prefix table) | `id_prefixes` |
| CLI help output for every subcommand | `eidovra-cli` | `cli_help` |
| Command variant names with their namespace | Command manifest of the emitted core (ADR-1108) | `command_names` |

CI runs with `INSTA_UPDATE=no` and with the `CI` variable set, so that a snapshot that differs
from the committed file fails the test and no `.snap.new` file is written. Local updates use
`cargo insta review`. A change to `mcp_tools`, `error_catalogue` or `cli_help` is a public-surface
change and needs a `PublicSurfaceChange` review record in the same commit.

## 6. Requirements

### REQ-VER-009 — Golden images are exact for canonical renders and bounded for previews

- **Statement:** Every reference scene and every request of a request corpus has one golden record keyed by its render request; canonical renders match their golden byte for byte; GPU renders of exact paths match their golden byte for byte and GPU previews carry no such claim (`contracts.md` §13); headless PNG output decodes to the golden's pixels; a golden changes only through a reviewed update.
- **Priority:** must

#### AC-VER-009.1 — Canonical renders match goldens exactly

- **Criterion:** For every reference scene named by ART, for every view and width of its key, the canonical render equals its golden record in key, height, mode, `pixels` (zero differing bytes) and `content_hash`, in 100 % of keys on every native platform and in the browser.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scenes_named_by_art, every_view_and_width_of_each_key, platforms([NativeX86_64Linux(), NativeAarch64Linux(), NativeX86_64Windows(), Wasm32HeadlessChrome(), Wasm32HeadlessFirefox()])].
do := [render_canonical(key)].
golden := golden_record_of(key).
tolerance := exact.
expect := [key_mismatches == 0, height_mismatches == 0, mode_mismatches == 0, differing_bytes == 0, content_hash_mismatches == 0].
```

#### AC-VER-009.2 — The manifest matches the files

- **Criterion:** For every entry of `manifest.bin` (and of each request corpus manifest), the BLAKE3 of the golden file equals `file_hash`, and the `content_hash` equals the hash recomputed from the decoded record; zero mismatches over all entries.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, golden_manifest_entry,
        holds(blake3(ver.golden_file_bytes(key(E))) == file_hash(E)
                 and content_hash(E) == ver.record_content_hash(ver.decode_golden(ver.golden_file_bytes(key(E)))))).
evidence := exhaustive.
```

#### AC-VER-009.3 — Exact GPU paths equal the canonical golden exactly

- **Criterion:** For every reference scene key, `pixel_delta` between the GPU render and the canonical golden gives zero mismatched pixels and zero differing bytes in the golden's colour mode (ADR-0016), in 100 % of keys where a GPU adapter exists and every stage of the key's render is an exact GPU path (`contracts.md` §13, ADR-1561); a key whose render uses a GPU preview stage (perspective, a shader node outside the exact subset) is excluded and its GPU image is labelled approximate.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_scene_keys, gpu_adapter_present].
do := [render_gpu(key)].
golden := canonical_golden_of(key).
tolerance := exact.
expect := [mismatched_pixels == 0, differing_bytes_in_golden_colour_mode == 0].
```

#### AC-VER-009.4 — Changed goldens carry a review

- **Criterion:** Every manifest entry whose `content_hash` differs from the previous committed manifest has a `review` field naming an accepted `ReviewRecord` of kind `GoldenChange`; the check fails any entry without one, in 100 % of entries. The check is a static-analysis check run by the routine tier (TEST-VER-013), so it blocks at gate G2.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, golden_manifest_entry,
            holds(ver.previous_content_hash(key(E)) \== None() and ver.previous_content_hash(key(E)) \== Some(content_hash(E)))
            => holds(review(E) \== None()
                     and ver.is_golden_change(subject(ver.entry_review_record(E)))
                     and decision(ver.entry_review_record(E)) == Accept()))
    & holds(ver.tier_of_test("TEST-VER-013") == Routine() and ver.gate_of_test("TEST-VER-013") == "G2").
evidence := [static("manifest diff against the previous committed manifest"), static("the test registry and the gate table of tiers-ci.md")].
```

#### AC-VER-009.5 — Golden sizes are bounded

- **Criterion:** Each `.golden` file is at most 4 MiB, and the sum of all golden files is at most 64 MiB; the unit test reads the file sizes and fails on any violation.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(G, ver.golden_file, holds(ver.file_size_bytes(G) =< 4194304))
    & holds(ver.total_golden_bytes() =< 67108864).
evidence := [exhaustive, concrete].
```

#### AC-VER-009.6 — Headless PNG output decodes to the golden's pixels

- **Criterion:** For every render request of the headless request corpus, the PNG the headless path produces decodes to pixels equal to the golden's `pixels` in the golden's colour mode, with zero differing bytes, in 100 % of requests (ADR-1112). The SHA-256 of the PNG bytes is not compared here; the PNG byte identity of the encoder is the test of EXP.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [headless_request_corpus].
do := [decode_png(headless_output(request))].
golden := golden_pixels_in_golden_colour_mode.
tolerance := exact.
expect := [differing_bytes == 0, sha256_of_png_bytes_compared == false].
```

### REQ-VER-010 — Public text surfaces are snapshot-tested and reviewed on change

- **Statement:** The text surfaces of §5 are snapshot-tested with `insta` in a mode that never writes in CI, and every change to a public surface snapshot is reviewed.
- **Priority:** must

#### AC-VER-010.1 — Stale snapshots fail in CI

- **Criterion:** With `CI` set and `INSTA_UPDATE=no`, a test whose output differs from its committed snapshot fails, and no `.snap.new` file is created, in 100 % of five seeded differences.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [env("CI", "set"), env("INSTA_UPDATE", "no"), seeded_snapshot_differences(5)].
do := [run_snapshot_tests].
golden := committed_snapshots.
expect := [tests_with_seeded_difference_that_pass == 0, snap_new_files_created == 0].
```

#### AC-VER-010.2 — Every listed surface has a snapshot

- **Criterion:** Each of the five surfaces of §5 has a committed snapshot file, and the static check finds all five; a missing surface fails the routine tier.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(ver.snapshot_surfaces()) == 5)
    & all(S, snapshot_surface, holds(ver.committed_snapshot_file(S) \== None()))
    & holds(array.len(ver.static_check_found_files()) == 5)
    & all(S, snapshot_surface, holds(ver.routine_tier_state_without_snapshot(S) == Failed())).
evidence := [static("the surface table of golden-snapshot-subjective.md section 5"), static("committed snapshot files of the five surfaces"), static("the static check of the snapshot files"), static("the routine tier with one snapshot file removed")].
```

#### AC-VER-010.3 — Public surface changes carry a diff hash

- **Criterion:** Every commit that changes `mcp_tools`, `error_catalogue` or `cli_help` contains a `PublicSurfaceChange` review record whose `diff_hash` is the BLAKE3 of the snapshot diff; the static check (the validator of TEST-VER-045) fails a commit without one, in 100 % of such commits. The reviewer's reading of the diff is AC-VER-010.4.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, ver.commit,
            holds(ver.changes_snapshot(C, "mcp_tools") or ver.changes_snapshot(C, "error_catalogue") or ver.changes_snapshot(C, "cli_help"))
            => holds(option.is_some(ver.public_surface_record(C))
                     and diff_hash(subject(option.get(ver.public_surface_record(C)))) == blake3(ver.snapshot_diff(C))))
    & all(C, ver.commit,
            holds((ver.changes_snapshot(C, "mcp_tools") or ver.changes_snapshot(C, "error_catalogue") or ver.changes_snapshot(C, "cli_help"))
                  and ver.public_surface_record(C) == None())
            => holds(ver.validator_of_test("TEST-VER-045", C) == Failed())).
evidence := [static("the validator of TEST-VER-045 over commits that change the public surface snapshots"), static("the validator of TEST-VER-045 over commits that change the public surface snapshots")].
```

#### AC-VER-010.4 — A reviewer accepts each public surface change

- **Criterion:** For every `PublicSurfaceChange` record of a round, a reviewer other than the implementer reads the snapshot diff and records `Accept` or `Reject` with a note of at most 4096 bytes, in 100 % of records.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [public_surface_change_records_of_round, reviewer_other_than_implementer_reads(snapshot_diff), records(decision, note)].
expect := [records_with_reviewer_equal_to_implementer == 0, records_without_accept_or_reject == 0, longest_note_bytes =< 4096].
```

### REQ-VER-011 — Visual quality is judged by a recorded rubric with measurable siblings

- **Statement:** Each reference scene is judged on the six-item rubric; scores are recorded in review records and the pass rule is applied by code; the measurable parts named in §3 test the palette, dither, outline, silhouette, ramp, key-pose and depth constraints independently of the judgement.
- **Priority:** must

#### AC-VER-011.1 — Subjective judgement against the rubric

- **Criterion:** For every reference scene, a review record exists with one integer score from 1 to 5 for each of the six items of §3 and a decision, with the scene's golden content hash as `render_content_hash`, and the scene passes the pass rule of §3 (all items at least 3, mean at least 4.0) in 100 % of scenes at a round's judgement; reference images, when supplied, are recorded by hash. Rubric name: "Subjective rubric of §3"; reference material: the golden renders of the round.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := [rubric("Subjective rubric of section 3"), reference_material(golden_renders_of_round), score(items(6), scale(1, 5)), record(decision, render_content_hash), record_by_hash(reference_images, when_supplied)].
expect := [scenes_without_review_record == 0, scores_per_record == 6, lowest_score >= 1, highest_score =< 5, render_content_hash_mismatches_with_golden == 0, lowest_item_score_per_scene >= 3, mean_score_per_scene >= 4.0].
```

#### AC-VER-011.2 — Records are valid and the pass rule is applied by code

- **Criterion:** For 1 000 generated review records, the validator accepts exactly the records whose scores are integers in 1 to 5, whose item set is the six items of §3 for a scene record or the five items of §3.1 for an `ArtViewJudgement` record, whose `reviewer` and `implementer` labels are both valid `ReviewerLabel` values and differ from each other, and whose decision equals `Accept` if and only if the pass rule holds (for a scene record, the rule of §3; for an `ArtViewJudgement` record, the count and median rule of §3.1 applied to the records of the view, with the decision `Accept` only when every question passes); zero disagreements. The label check is the mechanical part of AC-VER-011.6.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, review_record,
        holds(ver.validator_accepts(R)
              == (ver.min_score(R) >= 1 and ver.max_score(R) =< 5
                  and (ver.is_art_view_judgement(subject(R)) -> ver.item_set(R) == ver.art_rubric_items() ; ver.item_set(R) == ver.scene_rubric_items())
                  and ver.valid_label(reviewer(R)) and ver.valid_label(implementer(R)) and reviewer(R) \== implementer(R)
                  and ((decision(R) == Accept())
                       == (ver.is_art_view_judgement(subject(R)) -> ver.art_view_min_question_score(R) >= 3.0 ; ver.min_score(R) >= 3 and ver.mean_score(R) >= 4.0))))).
evidence := sampled(gen.ReviewRecord, 1000).
```

#### AC-VER-011.3 — Palette and dither constraints are measured

- **Criterion:** For every reference scene render, the number of distinct colours is at most the number of entries of the ART palette, every pixel colour is an entry of that palette, and dither is present only in regions the ART dither policy allows; zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render,
            holds(ver.distinct_colour_count(S) =< array.len(art.palette(S))))
    & all(S, ver.scene_render, all(I, u64,
            holds(0 =< I and I < array.len(ver.pixel_colours(S)))
            => holds(array.contains(art.palette(S), array.at(ver.pixel_colours(S), I)))))
    & all(S, ver.scene_render, all(G, ver.region,
            holds(array.contains(ver.dither_regions(S), G))
            => holds(array.contains(art.dither_allowed_regions(S), G)))).
evidence := [exhaustive, exhaustive, exhaustive].
```

#### AC-VER-011.4 — Outline widths and key-pose distinctness are measured

- **Criterion:** For every reference scene, every outline run in the render has the width stated by the ART outline policy (zero runs outside it), and every pair of key poses of a clip in the scene has a different silhouette coverage mask; zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(I, u64,
            holds(0 =< I and I < array.len(ver.outline_runs(S)))
            => holds(ver.run_width(array.at(ver.outline_runs(S), I)) == art.outline_width(S))))
    & all(S, ver.scene_render, all(C, str, all(I, u64, all(J, u64,
            holds(array.contains(ver.clips(S), C) and 0 =< I and I < J and J < array.len(ver.key_poses(S, C)))
            => holds(ver.silhouette_mask(S, array.at(ver.key_poses(S, C), I)) \== ver.silhouette_mask(S, array.at(ver.key_poses(S, C), J))))))).
evidence := [exhaustive, exhaustive].
```

#### AC-VER-011.5 — Silhouette coverage and depth order are measured

- **Criterion:** For every reference scene, the silhouette coverage mask of each subject equals the mask derived from its geometry at the scene's view (zero differing pixels), and the depth order of the layers of the environment equals the layer partition order (zero inversions); zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(U, str,
            holds(array.contains(ver.subjects(S), U))
            => holds(ver.silhouette_mask(S, U) == ver.geometry_mask(S, U))))
    & all(S, ver.scene_render,
            holds(ver.depth_order(S) == ver.layer_partition_order(S))).
evidence := [exhaustive, exhaustive].
```

#### AC-VER-011.6 — The judge is not the implementer, by validator

- **Criterion:** Every review record's `reviewer` differs from its `implementer`, checked by the label check of the validator of AC-VER-011.2 on each record in 100 % of records. The reviewer's own confirmation that the labels name the people who acted is the reviewer step of AC-VER-011.1, not this criterion.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, review_record, holds(reviewer(R) \== implementer(R))).
evidence := static("the label check of the validator of AC-VER-011.2 on each review record").
```

#### AC-VER-011.7 — Colour ramps step in the ART ramp order

- **Criterion:** For every reference scene render and every colour ramp of the ART palette used by the render, the colours of the ramp that appear in the render, ordered by their OKLab lightness, have the ramp's index order (zero inversions), with the lightness ties resolved by the lower ramp index; zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(K, art.colour_ramp,
        holds(array.contains(ver.ramps_used(S), K))
        => holds(ver.lightness_order(S, K) == ver.index_order(S, K)))).
evidence := exhaustive.
```

#### AC-VER-011.8 — Dither follows the ART pattern at every allowed boundary

- **Criterion:** For every reference scene render, at every pixel boundary between two palette regions where the ART dither policy allows dither, the dither pattern of the policy is present in the boundary region (the pattern's cells are the cells of the boundary), with zero boundaries that the policy allows and lacks the pattern; zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(G, ver.boundary,
        holds(array.contains(ver.boundaries_allowing_dither(S), G))
        => holds(ver.dither_pixels_in_boundary(S, G) == ver.pattern_pixels(art.dither_pattern(S), ver.boundary_cells(S, G))))).
evidence := exhaustive.
```

#### AC-VER-011.9 — Key poses read without their neighbours

- **Criterion:** For every clip of a reference scene and every key pose that has a previous and a next key pose, the silhouette coverage mask of the key pose differs from the mask of both neighbours, zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(C, str, all(I, u64,
        holds(array.contains(ver.clips(S), C) and 1 =< I and I + 1 < array.len(ver.key_poses(S, C)))
        => holds(ver.silhouette_mask(S, array.at(ver.key_poses(S, C), I)) \== ver.silhouette_mask(S, array.at(ver.key_poses(S, C), I - 1))
                 and ver.silhouette_mask(S, array.at(ver.key_poses(S, C), I)) \== ver.silhouette_mask(S, array.at(ver.key_poses(S, C), I + 1)))))).
evidence := exhaustive.
```

#### AC-VER-011.10 — Adjacent depth layers separate in value

- **Criterion:** For every reference scene render and every pair of adjacent depth layers of the environment, the difference of the mean OKLab lightness `L` of the two layers is at least 0.10 (the threshold of this criterion, in OKLab `L` units on `[0, 1]`), zero violations in every scene.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ver.scene_render, all(I, u64,
        holds(0 =< I and I + 1 < array.len(ver.depth_layers(S)))
        => holds(f64.abs(ver.mean_oklab_l(S, array.at(ver.depth_layers(S), I)) - ver.mean_oklab_l(S, array.at(ver.depth_layers(S), I + 1))) >= 0.10))).
evidence := exhaustive.
```

## 7. Invariants

INV-VER-001 (manifest and corpus hash integrity) is defined in [invariants.md](invariants.md).

## 8. Error behaviour

- A golden decode failure (length mismatch of `pixels`, unknown mode, hash mismatch) fails the test
  with the file name and the failing field. The harness never regenerates a golden to make a test
  pass.
- A review record that fails validation is rejected by the review tool; the rejected record is not
  stored.

## 9. Edge cases

- A scene whose render is empty (zero width or zero height) is a valid golden with zero pixel bytes
  only if ART states it; otherwise the scene fails the fixture check.
- A golden with `Indexed8` mode compares index bytes exactly; the palette used by the index is part
  of the scene's fixture hash.
- A reviewer's `Reject` on a scene with no golden change is a failing scene in the round record.

## 10. Platform considerations

Golden comparison of canonical renders runs on every native platform and in the browser (the
browser runs the same goldens through the conformance corpus). GPU previews run only where a GPU
adapter exists. Where the machine's probe record reports no GPU adapter, the preview test is `Skipped`
with the probe as its recorded reason, and the canonical golden test still runs. A skip is accepted by
gate G3 only on a machine whose probe reports no adapter; on a machine that reports an adapter, a
skipped preview test fails (types.md `TestState`). A feature whose capability is missing renders from the canonical path under
contracts §13 (ADR-1641), and that fallback is not a preview; the same exact
rule (AC-VER-009.3) applies to every backend.

## 11. Security considerations

Golden and review files are data in the repository. Review notes are limited to 4096 bytes and
contain no paths outside the repository; the review tool rejects other content.

## 12. Interaction behaviour

The review workflow is a human task. The review tool presents a scene, the rubric and the golden
side by side; it does not expose a command of the application. The application is not involved.

## 13. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-002` (manifest), `TEST-VER-010` (golden comparison),
`TEST-VER-012` (record validation), `TEST-VER-013` (changed golden carries a review),
`TEST-VER-043` to `TEST-VER-045` (snapshots), `TEST-VER-046` to `TEST-VER-048` (rubric and judge),
`TEST-VER-063` (headless PNG decoded pixels), `TEST-VER-064` (ramp, dither, key-pose and layer
measurements).

## 14. Limits

- Golden size: at most 4 MiB each; 64 MiB in total (with the test data budget).
- Preview bound: zero mismatched pixels (exact, ADR-0016); no tolerance.
- Rubric: six items, scores 1 to 5, pass at all items at least 3 and mean at least 4.0.
- Review note: at most 4096 bytes.
- Layer value separation threshold: 0.10 in OKLab `L`.
