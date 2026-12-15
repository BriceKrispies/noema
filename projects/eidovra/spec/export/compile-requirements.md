# Compilation requirements: edge cases, invariants, acceptance criteria, tests

Owner: EXP. Continues `compile-pipeline.md` (sections 4 to 10 define the behaviour these requirements check).
Identifiers: REQ-EXP-001..008, INV-EXP-001..002, TEST-EXP-001..006.

## 11. Edge cases

1. A profile whose only target is a palette export does not require sources other than the sprite.
2. A `Png` target whose selection resolves to exactly one frame writes `{t}.png`. A selection of two or more
   frames writes the sequence `{t}/{frame:W}.png` of compile-pipeline.md section 5 (`W = max(3, digits(frame count))`).
3. Two equal `ExportTarget` values in one profile are rejected by the profile validator (`err:export.target_invalid`,
   reason `duplicate_name`), because they would write the same output paths (section 2 row 8).
4. A binding whose frame range is changed after the profile was compiled produces a different request hash
   (its `RenderBinding` value changed) and therefore a different package.
5. An empty atlas input list is `err:export.frames_empty`.
6. A package with zero diagnostics has an empty `diagnostics` vector, not an absent one.

## 12. Invariants

### INV-EXP-001 — Compile is total and pure

- **Statement:** `compile` returns `Ok` or an `ExportError` for every `CompileInput`; it never panics on reachable
  input, performs no I/O, and reads no clock or environment value.
- **Verification:** fuzz (structured inputs), static-analysis (dependency rule: no `std::fs`, `std::time`,
  `std::env`, networking in `eidovra-export` core modules).

```formal
statement := all(I, export.compile_input,
        holds((\+ export.panics(cmd:export.compile(I))) and (export.is_ok(cmd:export.compile(I)) or export.is_listed_error_code(export.error_code(cmd:export.compile(I))))))
    & all(M, export.core_module_import, holds((\+ export.forbidden_import(M)))).
evidence := [universal, static("dependency rule: no std::fs, std::time, std::env or networking in eidovra-export core modules")].
```

### INV-EXP-002 — Package paths are unique and portable

- **Statement:** In every `CompiledPackage`, no two `PackagePath` values are equal case-insensitively, and every
  path satisfies section 4's rules.
- **Verification:** property (over generated profiles).

```formal
statement := all(P, export.compiled_package,
        all(A, export.package_path, holds(array.any(export.paths_of(P), Same(A)))
            => holds(export.path_rule_violations(A) == [])
               & all(B, export.package_path, holds(array.any(export.paths_of(P), Same(B)) and export.ascii_lowercase(A) == export.ascii_lowercase(B)) => holds(A == B)))).
evidence := universal.
```

## 13. Requirements

### REQ-EXP-001 — Compilation is a pure job

- **Statement:** Compiling a profile is `compile(CompileInput)` run as the `JobKind::Compile` job. It writes no file.
  Files leave the system only through `cmd:export.write`.
- **Priority:** must

#### AC-EXP-001.1 — No I/O during compile

- **Criterion:** For 500 profiles covering all target kinds, a compile run under a file-system and clock trap
  (any access to `std::fs`, `std::time` or the environment fails the test) completes with zero trapped accesses
  and `Ok` or a typed error.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.profile_all_target_kinds,
        holds(export.trapped_accesses(cmd:export.compile(P)) == 0 and (export.is_ok(cmd:export.compile(P)) or export.is_listed_error_code(export.error_code(cmd:export.compile(P)))))).
evidence := sampled(gen.ProfileAllTargetKinds, 500).
```

#### AC-EXP-001.3 — Unaccepted sources need the grant

- **Criterion:** For 200 profiles whose sources include a source whose acceptance state is not `accepted`, a compile with
  `include_unaccepted = false` returns `err:export.unaccepted_source` in 100% of cases, with no job requested. For 200 such
  profiles issued by a prompt-injected agent session that lacks the capability `export.unaccepted` but sets
  `include_unaccepted = true` in its payload, the command is refused as `err:permission.denied` in 100% of cases, with no source
  read, no job requested and no package. With the capability and `include_unaccepted = true`, the same profile compiles to the
  same bytes as the accepted equivalent in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.profile_unaccepted_source,
        holds(export.include_unaccepted(P) == false)
        => holds(cmd:export.compile(P) == Err("export.unaccepted_source") and (\+ export.job_requested(P))))
    & all(P, export.profile_unaccepted_source,
        holds(export.include_unaccepted(P) == true and (\+ export.has_capability(P, "export.unaccepted")))
        => holds(cmd:export.compile(P) == Err("permission.denied") and (\+ export.source_read(P)) and (\+ export.job_requested(P)) and (\+ export.package_returned(P))))
    & all(P, export.profile_unaccepted_source,
        holds(export.include_unaccepted(P) == true and export.has_capability(P, "export.unaccepted"))
        => holds(export.compile_bytes(P) == export.compile_bytes(export.accepted_equivalent(P)))).
evidence := [sampled(gen.ProfileUnacceptedSource, 200), sampled(gen.ProfileUnacceptedSource, 200), sampled(gen.ProfileUnacceptedSource, 200)].
```

#### AC-EXP-001.2 — Compile changes no project state

- **Criterion:** For 200 profiles, the `ProjectState` canonical encoding hash before and after `cmd:export.compile`
  is equal in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, export.profile,
        holds(export.project_state_hash_before(P) == export.project_state_hash_after_compile(P))).
evidence := sampled(gen.Profile, 200).
```

### REQ-EXP-002 — Equal request hashes give byte-identical packages

- **Statement:** Two compiles of requests with equal `request_hash` produce `CompiledPackage` values whose files are
  byte-identical, on native and wasm32 builds.
- **Priority:** must

#### AC-EXP-002.1 — Byte identity

- **Criterion:** For 500 random profiles over the fixture corpus, two compiles from equal requests produce equal
  file lists (paths, media types, bytes) in 100% of cases on each platform, and the cross-platform digests of the
  corpus match the recorded reference digests.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [random_profiles(500, fixture_corpus), requests_equal_pairs(2)].
reference := recorded_reference_digests_of_corpus.
expect := [file_lists_equal_per_platform == true, cross_platform_digests_equal_reference == true].
```

#### AC-EXP-002.2 — Every input changes the hash

- **Criterion:** For each field of `ExportRequest` and of every `ExportTarget` variant, changing that field alone in 100
  random requests changes `request_hash` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.export_request,
        all(F, export.export_request_field, holds(export.request_hash(export.change_field(R, F)) \== export.request_hash(R)))).
evidence := sampled(gen.ExportRequest, 100).
```

### REQ-EXP-003 — Writes are atomic per package

- **Statement:** On the native host, `cmd:export.write` leaves the destination either with the complete package or unchanged.
  On the browser host, which cannot rename a directory (compile-pipeline.md section 8), the destination is either unchanged or
  reported as `err:export.write_partial` with the list of files that remain; the result carries `atomic = false`.
- **Priority:** must

#### AC-EXP-003.1 — Failure injection leaves no partial package

- **Criterion:** For 300 native writes with a fault injected at a uniformly random file index (0 to files-1), the destination
  holds the complete package (all files, SHA-256 verified) or no new entry; no staging folder remains in 100% of cases, and the
  result has `atomic = true`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_writes(300), fault_injected_at_uniform_random_file_index(0, files_minus_1)].
do := [write_native_package_with_fault].
expect := [destination_complete_or_no_new_entry == true, no_staging_folder_remains == true, atomic == true].
```

#### AC-EXP-003.2 — Browser failure leaves no unreported partial package

- **Criterion:** For 300 browser writes with a fault injected at a uniformly random file index, with `overwrite` false: the
  destination holds no entry created by the command, or the error is `err:export.write_partial` whose `written` list equals
  exactly the entries present afterwards, in 100% of cases; no file is half-written (each present file passes its SHA-256 check).
  With `overwrite` true, every failure returns `err:export.write_partial` in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_writes(300), fault_injected_at_uniform_random_file_index, overwrite_values([false, true])].
do := [write_browser_package_with_fault].
expect := [overwrite_false_destination_holds_no_entry_created_by_command_or_error_is_write_partial_with_written_equal_to_present_entries == true, overwrite_false_every_present_file_passes_sha256 == true, overwrite_true_every_failure_returns_err_write_partial == true].
```

### REQ-EXP-004 — Profiles are validated values

- **Statement:** Every stored profile passes section 2 validation; invalid profiles are rejected by the command that
  would store them.
- **Priority:** must

#### AC-EXP-004.1 — Rule coverage

- **Criterion:** For each of the eleven rows of the section 2 table, a profile violating only that row is rejected with the
  stated error code in 100% of 50 generated cases per row.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, export.profile_row, all(C, export.row_violation_case,
        holds(cmd:export.profile_create(violating_profile(C)) == Err(export.row_error_code(K))))).
evidence := sampled_each(gen.RowViolationCaseOfRow, 50).
```

#### AC-EXP-004.3 — Source lists and package target lists

- **Criterion:** For 300 generated profiles, a `RuntimePackage` or `NativePackage` target naming an asset, scene or clip that is
  not in the same-named list of `sources` is rejected with `err:export.profile_invalid`, rule `target_not_in_sources` and the
  details `index`, `list` and `id`, in 100% of cases; a target that names the same id twice is rejected with rule
  `target_duplicate_id` in 100% of cases; a profile whose target lists are proper subsets of the source lists compiles and its
  package diagnostics hold one `source_unused` warning per unused source id, in ascending id order, in 100% of cases; and the
  profile of `SCN-05` step 19 (equal lists) compiles with no `source_unused` warning.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.profile_with_target_not_in_sources,
        holds(cmd:export.compile(P) == Err("export.profile_invalid") and export.error_rule(P) == "target_not_in_sources" and export.error_detail_keys(P) == ["index", "list", "id"]))
    & all(P, export.profile_with_duplicate_target_id,
        holds(export.error_rule(P) == "target_duplicate_id"))
    & all(P, export.profile_with_proper_subset_target_lists,
        holds(export.compiles(P) and export.source_unused_warning_ids(P) == export.unused_source_ids_ascending(P)))
    & holds(export.compiles(export.scn05_step19_profile()) and export.source_unused_warning_count(export.scn05_step19_profile()) == 0).
evidence := [sampled(gen.ProfileWithTargetNotInSources, 300), sampled(gen.ProfileWithDuplicateTargetId, 300), sampled(gen.ProfileWithProperSubsetTargetLists, 300), concrete].
```

#### AC-EXP-004.2 — Unresolved material is an error

- **Criterion:** For 300 generated profiles with a mesh material name missing from the project library, compile returns
  `err:export.material_unresolved` with the name and path in 100% of cases, and no package is returned.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.profile_with_missing_material,
        holds(cmd:export.compile(P) == Err("export.material_unresolved") and export.error_name_and_path(P) == export.missing_name_and_path(P) and (\+ export.package_returned(P)))).
evidence := sampled(gen.ProfileWithMissingMaterial, 300).
```

### REQ-EXP-005 — Output paths are derived and portable

- **Statement:** Output paths follow section 5 and satisfy section 4; they are unique case-insensitively.
- **Priority:** must

#### AC-EXP-005.1 — Path corpus

- **Criterion:** For a corpus of 10,000 generated layer and frame names (including non-ASCII, reserved device names,
  and names differing only by case), every produced path satisfies section 4 and no collision remains after
  case folding; 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Ns, array(export.layer_or_frame_name),
        holds(array.all(Ns, N => export.path_rule_violations(export.produced_path(N)) == []))
        & holds((\+ export.collision_after_case_folding(export.produced_paths(Ns))))).
evidence := sampled(gen.LayerOrFrameNameCorpus(10000), 1).
```

### REQ-EXP-006 — Limits are enforced before allocation

- **Statement:** The limits of section 7 are checked before the corresponding allocation, and a violation returns the
  stated error.
- **Priority:** must

#### AC-EXP-006.1 — Limit enforcement

- **Criterion:** For each limit of section 7, a request exceeding it by one unit fails with the stated code, and a
  request at the limit succeeds; 100% of 20 cases per limit.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.limit_case_of_section_7,
        holds(cmd:export.compile(export.request_over_limit_by_one(C)) == Err(export.limit_error_code(C)))
        & holds(export.compiles(export.request_at_limit(C)))).
evidence := sampled(gen.LimitCaseOfSection7(20), 220).
```

### REQ-EXP-007 — Manifests state digests of every file

- **Statement:** `ExportManifest` lists every file with its size and SHA-256, and the manifest matches the files.
- **Priority:** must

#### AC-EXP-007.1 — Manifest matches files

- **Criterion:** For 500 compiled packages, recomputing SHA-256 and sizes of every file yields the manifest values in
  100% of entries.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [compiled_packages(500)].
forward := [recompute_sha256_and_sizes_of_files].
backward := [manifest_values].
expect := [every_entry_matches == true].
```

#### AC-EXP-007.2 — Inexact band composition is reported

- **Criterion:** For 300 scene targets whose `ExportPlan` has `composition_flattened = false` (a straddling object, a non-zero
  parallax offset or band haze; ENV `depth-render.md` section 5.3), the compiled package carries one `composition_inexact` warning per
  such target with `target_index` of that target and `keys` equal to the plan's `straddling` list (empty when only parallax or haze
  differs) in 100% of cases. For 300 targets with `composition_flattened = true` no `composition_inexact` warning is present in 100%
  of cases. `ExportManifest.scene_targets` holds `composition_exact` and `composition_flattened` equal to the plan's values for every
  scene of every runtime target in 100% of cases, and a default partition at a camera delta with a non-zero offset carries the
  warning in 100% of 100 generated cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, export.scene_target_inexact,
        holds(export.composition_flattened(T) == false)
        => holds(export.composition_inexact_warning_count(T) == 1 and export.warning_target_index(T) == export.target_index(T)
                 and export.warning_keys(T) == export.straddling_list(T)))
    & all(T, export.scene_target_flattened,
        holds(export.composition_flattened(T) == true) => holds(export.composition_inexact_warning_count(T) == 0))
    & all(T, export.runtime_target_scene,
        holds(export.manifest_composition_exact(T) == export.plan_composition_exact(T) and export.manifest_composition_flattened(T) == export.plan_composition_flattened(T)))
    & all(D, export.default_partition_non_zero_offset,
        holds(export.composition_inexact_warning_count(D) >= 1)).
evidence := [sampled(gen.SceneTargetInexact, 300), sampled(gen.SceneTargetFlattened, 300), universal, sampled(gen.DefaultPartitionNonZeroOffset, 100)].
```

### REQ-EXP-008 — Profile edits are undoable; external files are not

- **Statement:** Profile commands are undoable through PER history. Writes to external storage are not undone and the
  command result says so.
- **Priority:** must

#### AC-EXP-008.1 — Undo of profile commands

- **Criterion:** For 200 random sequences of profile create, update and delete followed by undo of every step, the
  project state hash equals the hash before the sequence in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, export.profile_command_sequence,
        holds(export.project_state_hash_after_undo_all(S) == export.project_state_hash_before(S))).
evidence := sampled(gen.ProfileCommandSequence, 200).
```

## 14. Testing requirements

### TEST-EXP-001 — Purity and totality suite

- **Verifies:** AC-EXP-001.1, AC-EXP-001.2, AC-EXP-001.3, INV-EXP-001
- **Method:** trapped-I/O property tests and a fuzzing target over `CompileInput`.

### TEST-EXP-002 — Determinism suite

- **Verifies:** AC-EXP-002.1, AC-EXP-002.2
- **Method:** conformance run of the fixture corpus on native and wasm32, digests compared to the reference file.

### TEST-EXP-003 — Atomic write fault injection

- **Verifies:** AC-EXP-003.1, AC-EXP-003.2
- **Method:** integration test with a fault-injecting adapter for the native and browser-storage backends.

### TEST-EXP-004 — Profile validation and undo

- **Verifies:** AC-EXP-004.1, AC-EXP-004.2, AC-EXP-004.3, AC-EXP-008.1, INV-EXP-002
- **Method:** exhaustive per-rule cases and property tests over command sequences.

### TEST-EXP-005 — Paths and manifests

- **Verifies:** AC-EXP-005.1, AC-EXP-007.1, AC-EXP-007.2
- **Method:** the 10,000-name corpus and digest recomputation.

### TEST-EXP-006 — Limits

- **Verifies:** AC-EXP-006.1
- **Method:** exhaustive boundary cases per limit of section 7.

## 15. Platform and security notes

- Native writes use the OS file system (`Effect::WriteFiles`); browser writes use PER's storage path (`Effect::Store`, DEF-PER-R3-480). Each follows its host's write protocol of
  section 8; only the native protocol is atomic for the whole package. Path rules of section 4 are applied on every platform, so browser-created packages extract
  identically on native systems.
- `ExportDestination::Directory` carries a `FileToken` issued by PLAT for a user-chosen folder. The core never
  receives a raw path string from an agent; MCP callers obtain a token through the file-pick capability (SEC).
- Package contents contain no absolute paths, host names or user names. Manifests carry the `exporter_version` and
  the `request_hash` only.
- Writes require the `export.write` capability (SEC `Capability`), granted per session.

## 16. Acceptance criteria summary

Each REQ above lists its ACs. The verification methods and classes are stated per AC. Approximate criteria do
not occur in this file.

## 17. References

- pixel editor CLI documentation, sprite sheet and data options: https://www.pixel-editor.org/docs/cli/
- pixel editor sprite sheet documentation: https://www.pixel-editor.org/docs/sprite-sheet/
- FIPS 180-4, Secure Hash Standard (SHA-256), NIST, 2015.
- `miniz_oxide` crate, pure-Rust DEFLATE: https://crates.io/crates/miniz_oxide
- ADR-0355 (palette file formats), ADR-0751 (package digests), ADR-0750 (pure compile job).
