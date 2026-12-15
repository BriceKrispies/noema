# Platform requirements

Owner: PLAT. Index: [index.md](index.md). Test catalogue: [conformance.md](conformance.md) §7. Each requirement's acceptance criteria are the measurable conditions; the tests that verify them are listed in conformance §7.

Tolerances and numbers in this file are the ones fixed by the documents named in each requirement. Where a criterion is `approximate`, its tolerance is inside the criterion.

## 1. Technology and build

### REQ-PLAT-001 — Pinned technology baseline
- **Statement:** Every external crate, the Rust toolchain and the binaryen tool used by the application are pinned to the versions of technology-baseline §2, with exact requirements, and are used only where that document lists them.
- **Priority:** must

#### AC-PLAT-001.1 — Crate pins match the baseline table
- **Criterion:** For every crate row of technology-baseline §2.2, `[workspace.dependencies]` holds `=<pin>` and `Cargo.lock` holds exactly one version of that crate equal to `<pin>`. No other version of a pinned crate is in the lock file. For `naga`, which has no direct pin (tool-pins §1.1), `Cargo.lock` holds exactly one naga version, the one that `wgpu` `=31.0.1` resolves, and no workspace `Cargo.toml` names `naga`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, platform.baseline_crate, holds(workspace.dependency_requirement(C) == baseline.exact_requirement(C)
        and lock.versions_of(C) == [baseline.crate_pin(C)]))
    & holds(lock.versions_of("naga") == [lock.version_resolved_by("wgpu", "31.0.1", "naga")]
        and workspace.manifests_naming("naga") == []).
evidence := [static("Cargo.lock and the workspace Cargo.toml files against technology-baseline section 2.2"), static("Cargo.lock and the workspace Cargo.toml files for naga, resolved from wgpu =31.0.1")].
```

#### AC-PLAT-001.2 — Toolchain pin and MSRV agree
- **Criterion:** `rust-toolchain.toml` `channel` is `1.100.1`; `[workspace.package] rust-version` is `1.100.1`; `clippy.toml` `msrv` is `1.100.1`; the three values are byte-equal strings.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(toolchain.channel() == "1.100.1" and workspace.rust_version() == "1.100.1" and clippy.msrv() == "1.100.1").
evidence := static("rust-toolchain.toml, the workspace Cargo.toml and clippy.toml").
```

### REQ-PLAT-020 — Browser bundle size limits
- **Statement:** The browser bundle stays within the size limits of build-packaging §11, because they are part of the download contract.
- **Priority:** must

#### AC-PLAT-020.1 — Wasm and gzip sizes
- **Criterion:** After wasm-opt, `eidovra_app_web_bg.wasm` is at most 16 MiB (16,777,216 bytes) and its gzip (level 9) is at most 5 MiB (5,242,880 bytes).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(bundle.wasm_bytes("eidovra_app_web_bg.wasm") =< 16777216
        and bundle.wasm_gzip9_bytes("eidovra_app_web_bg.wasm") =< 5242880).
evidence := static("the wasm file of dist/ after wasm-opt and its gzip at level 9").
```

#### AC-PLAT-020.3 — Code bundle gzip
- **Criterion:** The gzip (level 9) of the wasm file and of every code and bootstrap file of `dist/` taken together (`index.html`, `eidovra_app_web.js`, `worker.js`, `sw.js` and the wasm file, excluding fonts) is at most `limit.browser_bundle_gzip_max_bytes` (8,388,608 bytes, `platforms/build-packaging.md` section 11).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(bundle.code_gzip9_bytes(["index.html", "eidovra_app_web.js", "worker.js", "sw.js", "eidovra_app_web_bg.wasm"]) =< limit.browser_bundle_gzip_max_bytes).
evidence := static("the code files of dist/ taken together, gzip at level 9").
```

#### AC-PLAT-020.2 — Bundle total
- **Criterion:** The total size of `dist/` excluding `fonts/` and `assets/` is at most 24 MiB (25,165,824 bytes); `fonts/` is at most 4 MiB (4,194,304 bytes).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(dist.bytes_excluding(["fonts", "assets"]) =< 25165824 and dist.bytes_of("fonts") =< 4194304).
evidence := static("the sizes of the directories of dist/").
```

### REQ-PLAT-021 — Bootstrap files only
- **Statement:** The browser bundle contains only the files of build-packaging §3 and the bootstrap files contain no application logic (ADR-0002).
- **Priority:** must

#### AC-PLAT-021.1 — Allowed file set
- **Criterion:** The set of files in `dist/` equals the set listed in build-packaging §3 (generated files included), and no `.js` or `.ts` file other than `eidovra_app_web.js`, `worker.js` and `sw.js` exists anywhere in `dist/`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(dist.file_set() == build_packaging.allowed_file_set()
        and dist.js_or_ts_files_except(["eidovra_app_web.js", "worker.js", "sw.js"]) == []).
evidence := static("the file listing of dist/ against build-packaging section 3").
```

#### AC-PLAT-021.2 — Bootstrap line limits
- **Criterion:** `dist/index.html`, `worker.js` and `sw.js`, each excluding generated code, have fewer than 100 lines (`wc -l` < 100).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, platform.bootstrap_file_case, holds(bootstrap.line_count_excluding_generated(F) < 100)).
evidence := static("wc -l of each file, excluding generated code").
```

#### AC-PLAT-021.3 — Manifest canonical form
- **Criterion:** The manifest serializer produces the canonical JSON of build-packaging §8 (sorted keys, no insignificant whitespace, the escaping rule stated there), and the test vector of conformance §7 (TEST-PLAT-035) serializes to its exact expected bytes. Parsing and re-serializing any manifest yields the same bytes. A manifest that does not parse, or whose canonical re-serialization differs from its bytes, returns `err:platform.manifest_invalid`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(M, platform.manifest, holds(platform.is_canonical_manifest_json(platform.manifest_serialize(M)) == true))
    & holds(platform.manifest_serialize(platform.conformance_vector_manifest()) == platform.conformance_vector_bytes())
    & all(B, array(u8), holds(platform.manifest_check(B) == (platform.manifest_parses(B) and platform.manifest_serialize(platform.manifest_parse(B)) == B -> Ok() ; Err("platform.manifest_invalid")))).
evidence := [universal, concrete, universal].
```

#### AC-PLAT-021.4 — Build id provenance and digest exclusion
- **Criterion:** `manifest.json` lists every file of `dist/` except `manifest.json`, `index.html` and `sw.js` (build-packaging §3), and its `build_id` equals the BLAKE3 of its canonical bytes without that member. The `eidovra-build-id` meta value of `index.html` and the constant `BUILD_ID` of `sw.js` equal `build_id` in 64 of 64 builds, and the `CapabilityReport.build_id` of the browser module equals it in 100 of 100 starts. A native process whose `build-manifest.json` is absent, unparsable or whose `build_id` member is wrong refuses start with `err:platform.manifest_invalid` in 3 of 3 cases (build-packaging §8.1).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [builds(64), browser_starts(100), native_manifest_cases(["absent", "unparsable", "build_id_wrong"])].
do := [build_each(64), start_browser_each(100), start_native_each(["absent", "unparsable", "build_id_wrong"])].
expect := [manifest_lists_every_file_except_three == 64, build_id_is_blake3_of_canonical_bytes == 64, index_html_meta_build_id_equal == 64, sw_build_id_constant_equal == 64, capability_report_build_id_equal == 100, native_refusals_manifest_invalid == 3].
```

### REQ-PLAT-016 — No process spawning in the browser
- **Statement:** The browser build calls no process-spawning or shell API and the browser host has no path to start a process.
- **Priority:** must

#### AC-PLAT-016.1 — No process symbols in the wasm module
- **Criterion:** The import section of the wasm module contains no import from a process, command or shell namespace (`std::process`, `Command::spawn` and equivalents); the list of imports is recorded in the build manifest and checked on each build.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(I, platform.wasm_import_case, holds((\+ wasm.is_process_import(I))))
    & holds(wasm.imports() == manifest.recorded_wasm_imports()).
evidence := [static("the import section of the wasm module"), static("the import list recorded in the build manifest, checked on each build")].
```

## 2. Determinism and conformance

### REQ-PLAT-002 — Cross-platform domain determinism
- **Statement:** The same command log yields bit-identical domain state and export bytes on every native target and on wasm32.
- **Priority:** must

#### AC-PLAT-002.1 — State hash equality
- **Criterion:** For every command log of conformance §2, `state_hash` of ADR-1109 §1 after replay is identical on all hosts of conformance §4, byte for byte (32 bytes), and equal to the reference value of Noema's reference machine for the same log (ADR-0015).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [conformance_command_logs(), conformance_hosts()].
do := [replay_each_log_on_each_host()].
expect := [state_hash_identical_on_all_hosts == true, state_hash_length_bytes == 32, state_hash_equals_noema_reference_machine == true].
```

#### AC-PLAT-002.2 — Export hash equality
- **Criterion:** For every export listed by a conformance log, the SHA-256 of each produced file is identical on all hosts of conformance §4.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [conformance_exports(), conformance_hosts()].
do := [replay_each_log_on_each_host(), hash_each_produced_file()].
expect := [export_file_sha256_identical_on_all_hosts == true].
```

#### AC-PLAT-002.3 — Cross-host move
- **Criterion:** For log `c13-cross-host-move` run in both orders (native save with browser open, and browser save with native open), the state hash after every hop and the export hash equal the values of its `expected.json` on every host, byte for byte (TEST-PLAT-040).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [log("c13-cross-host-move"), hop_order("native_save_browser_open"), hop_order("browser_save_native_open"), expected_json("c13-cross-host-move")].
do := [replay_each_hop_order_on_each_host()].
expect := [state_hash_after_every_hop_equals_expected == true, export_hash_equals_expected == true].
```

### REQ-PLAT-024 — Conformance run
- **Statement:** The cross-platform conformance suite runs the conformance set on every host class and reports its verdict per log.
- **Priority:** must

#### AC-PLAT-024.1 — Conformance set size and coverage
- **Criterion:** The conformance set contains at least 13 command logs as listed in conformance §2.1, each run on native Windows, native macOS, native Linux and the browser host; the run fails if any log is missing on any host.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [conformance_set(13)].
reference := [host("native_windows"), host("native_macos"), host("native_linux"), host("browser")].
expect := [conformance_log_count >= 13, every_log_run_on_every_host == true, run_fails_if_any_log_missing == true].
```

## 3. Host: native

### REQ-PLAT-003 — Native window
- **Statement:** The native application opens one window per process with a fixed initial size and title format, and shows it only after the first frame is drawn.
- **Priority:** must

#### AC-PLAT-003.1 — Initial size and title
- **Criterion:** On every native target the first window has logical size 1440 × 900, or the stored size clamped to the work area and never below 1024 × 640 (native-host §2.1). Its title equals the string of native-host §2.1 for the state: `Eidovra` with no project; `Eidovra — <project name>` with an open project, `Untitled` for an empty name; ` •` appended exactly when the project has unsaved changes. The browser `document.title` equals the same string (browser-host §2.1).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [native_targets(["windows", "macos", "linux"]), project_states([no_project(), project_named("Plan"), project_named(""), project_dirty("Plan")]), stored_window_size(), browser_host()].
do := [start_app(), open_project("Plan"), open_project(""), edit_project("Plan")].
expect := [first_window_size() == Size(1440, 900) or first_window_size() == clamp_to_work_area(stored_size(), Size(1024, 640)), window_title(no_project()) == "Eidovra", window_title(project_named("Plan")) == "Eidovra — Plan", window_title(project_named("")) == "Eidovra — Untitled", window_title(project_dirty("Plan")) == "Eidovra — Plan •", document_title_equals_window_title == true].
```

#### AC-PLAT-003.2 — Show after first frame
- **Criterion:** The window's visible flag is set only after the first frame has been presented; no frame in the first 500 ms shows a blank window.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [native_app_started(), first_500_ms_observed()].
do := [start_app(), record_window_visibility(500)].
expect := [visible_flag_set_only_after_first_frame_presented == true, blank_frames_in_first_500_ms == 0].
```

### REQ-PLAT-004 — Display scale handling
- **Statement:** Pointer positions are converted from physical to logical coordinates with the current scale factor; scale changes do not move the document.
- **Priority:** must

#### AC-PLAT-004.1 — Exact conversion at scale 1.25
- **Criterion:** With scale factor 1.25, the physical position (250, 125) converts to logical (200.0, 100.0) with absolute error at most 1/256 point.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(f64.abs(native.physical_to_logical(250.0, 1.25) - 200.0) =< 0.00390625
        and f64.abs(native.physical_to_logical(125.0, 1.25) - 100.0) =< 0.00390625).
evidence := concrete.
```

#### AC-PLAT-004.2 — Round trip at standard scales
- **Criterion:** For scale factors {1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0} and 1000 physical positions drawn from a fixed seed in [0, 7680) × [0, 4320), `|logical × s − physical|` is at most 0.5 device pixel.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, platform.position_case, all(S, platform.scale_factor,
        holds(f64.abs(native.physical_to_logical(x(P), S) * S - x(P)) =< 0.5
            and f64.abs(native.physical_to_logical(y(P), S) * S - y(P)) =< 0.5))).
evidence := sampled(gen.PlatformPosition(7680, 4320), 1000).
```

### REQ-PLAT-005 — Pen pressure
- **Statement:** Every pointer sample has a pressure in [0, 1]; when no source reports pressure, the pressure is 1.0 and the capability is Degraded (ADR-0916; REQ-PLAT-033 covers tilt and the eraser end).
- **Priority:** must

#### AC-PLAT-005.1 — Fallback semantics
- **Criterion:** When `PressureSource::Fallback` is the source of a sample, its `pressure` is exactly `1.0`, and `CAP-PLAT-PEN` is `Degraded` with handling `Degraded` in the capability report. For a touch sample (`PointerKind::Touch`), `source` is `Fallback`, `pressure` is exactly `1.0`, `tilt` is `(0.0, 0.0)` with `TiltSource::NoTilt`, `eraser` is `false`, and its `PointerSourceInfo.state` is `Degraded` (ADR-0920 §2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, pointer_sample, holds(capability.pressure_is_fallback(source(S)))
        => holds(pressure(S) == 1.0
            and capability.state_is_degraded(state(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN")))
            and capability.handling_is_degraded(handling(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN")))))
    & all(S, pointer_sample, holds(kind(platform.source_info_of(S)) == Touch())
        => holds(capability.pressure_is_fallback(source(S)) and pressure(S) == 1.0
            and tilt_x(S) == 0.0 and tilt_y(S) == 0.0 and platform.tilt_source_of(S) == NoTilt() and eraser(S) == false
            and capability.state_is_degraded(state(platform.source_info_of(S))))).
evidence := [universal, universal].
```

#### AC-PLAT-005.2 — Constructor totality
- **Criterion:** For every `f64` pressure (including NaN, ±infinity, subnormals, and values outside [0, 1]) with finite position, `PointerSample::new` returns a sample whose pressure is in [0.0, 1.0]; NaN and infinities yield `1.0` with source `Fallback`. For a non-finite position in either coordinate, `PointerSample::new` returns `None` for every pressure.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, platform.pointer_sample_case,
        holds(f64.finite(x(C)) and f64.finite(y(C)))
            => (holds(platform.new_pressure(C) >= 0.0 and platform.new_pressure(C) =< 1.0)
                & (holds((\+ f64.finite(pressure(C))))
                    => holds(platform.new_pressure(C) == 1.0 and capability.pressure_is_fallback(platform.new_source(C))))))
    & all(C, platform.pointer_sample_case,
        holds((\+ (f64.finite(x(C)) and f64.finite(y(C)))))
            => holds(case(platform.new_sample(C), [ None() => true, Some(_) => false ]))).
evidence := [universal, universal].
```

#### AC-PLAT-005.3 — Pinch constructor totality
- **Criterion:** `PinchInput::new` returns `None` when either position coordinate is not finite, when `delta` is not finite, or when `delta <= 0.0`; for every other input it returns `Some` with the same values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, platform.pinch_case,
        holds((\+ (f64.finite(x(C)) and f64.finite(y(C)) and f64.finite(delta(C)) and delta(C) > 0.0)))
            => holds(case(platform.pinch_input_new(x(C), y(C), delta(C)), [ None() => true, Some(_) => false ])))
    & all(C, platform.pinch_case,
        holds(f64.finite(x(C)) and f64.finite(y(C)) and f64.finite(delta(C)) and delta(C) > 0.0)
            => holds(platform.pinch_input_new(x(C), y(C), delta(C)) == Some(PinchInput(x(C), y(C), delta(C))))).
evidence := [universal, universal].
```

### REQ-PLAT-028 — Native GPU backend order
- **Statement:** Native backend selection follows ADR-0906 and honours the `gpu.backend` preference.
- **Priority:** must

#### AC-PLAT-028.1 — Backend order per OS
- **Criterion:** With preference `auto`, the adapter request order is DX12 then Vulkan on Windows, Metal on macOS, Vulkan then GL on Linux; with a non-auto preference only that backend is requested, and the report shows `gpu_backend` equal to the preference or `None` when it is absent.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [platform_os(["windows", "macos", "linux"]), gpu_backend_preference("auto"), gpu_backend_preference_each_non_auto_backend()].
do := [request_adapter_each_os("auto"), request_adapter_each_os_with_preference()].
expect := [request_order("windows", "auto") == ["DX12", "Vulkan"], request_order("macos", "auto") == ["Metal"], request_order("linux", "auto") == ["Vulkan", "GL"], non_auto_requests_only_preference == true, report_gpu_backend_equals_preference_or_none == true].
```

#### AC-PLAT-028.2 — Software adapter fallback
- **Criterion:** When every hardware request on the backend order fails, the adapter requests a fallback (software) adapter on the same order; when that succeeds the report shows `gpu_adapter` equal to `Software` and `CAP-PLAT-GPU` is `Available`; when it also fails, the start returns `err:platform.gpu_unavailable` with no window created (ADR-0917).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [hardware_requests_all_fail(), software_fallback(succeeds()), software_fallback(fails())].
do := [start_app_with_software_fallback_succeeding(), start_app_with_software_fallback_failing()].
expect := [software_requests_on_same_order == true, report_gpu_adapter == Software(), capability_gpu_state == Available(), start_result_when_fallback_fails == Err("platform.gpu_unavailable"), windows_created_when_fallback_fails == 0].
```

### REQ-PLAT-026 — Supported OS and browser floors
- **Statement:** A host below its floor refuses to start with a typed error before any window or canvas is created.
- **Priority:** must

#### AC-PLAT-026.1 — Native floors
- **Criterion:** On Windows builds below 19045 (Windows 10 22H2) the start returns `err:platform.os_unsupported`; on macOS below 13.0 likewise; no window is created in either case.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [windows_build_below(19045), macos_version_below("13.0")].
do := [start_native_on_each()].
expect := [windows_start_result == Err("platform.os_unsupported"), macos_start_result == Err("platform.os_unsupported"), windows_created == 0, macos_window_created == 0].
```

#### AC-PLAT-026.2 — Browser floors
- **Criterion:** In a browser lacking module workers or OPFS (the probes of browser-host §1.1), the start shows `err:platform.browser_unsupported` naming the failed probe, and the canvas is not made visible.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_without("module_workers"), browser_without("opfs")].
do := [start_app_in_each_browser()].
expect := [start_result == Err("platform.browser_unsupported"), message_names_failed_probe == true, canvas_visible == false].
```

### REQ-PLAT-029 — Headless operation
- **Statement:** `eidovra-cli` runs commands without a window, an event loop or a GPU device unless a command requests GPU work.
- **Priority:** must

#### AC-PLAT-029.1 — No window crates in the headless graph
- **Criterion:** `cargo tree -p eidovra-cli` (without rendering features) contains no `winit`, `eframe`, `egui`, `egui-wgpu` or `wgpu` package.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(cargo.forbidden_packages_in_tree("eidovra-cli", ["winit", "eframe", "egui", "egui-wgpu", "wgpu"]) == []).
evidence := static("cargo tree -p eidovra-cli without the rendering features").
```

#### AC-PLAT-029.2 — Headless file writes and refusals

- **Criterion:** In the headless profile, `WriteFiles` to a destination token registered from the `--out` argument writes and verifies the package with `atomic` `true`. `PickFile`, `PickDirectory` and `OpenExternal` each return `err:platform.capability_unavailable` with zero platform calls. `WriteFiles` to a token that is not registered returns `err:platform.file_handle_expired` and writes 0 bytes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [headless_profile(), destination_token_registered_from("--out"), destination_token_unregistered()].
do := [write_files(registered_token(), atomic_true()), pick_file(), pick_directory(), open_external(), write_files(unregistered_token())].
expect := [registered_write_verified == true, registered_write_atomic == true, pick_file_result == Err("platform.capability_unavailable"), pick_directory_result == Err("platform.capability_unavailable"), open_external_result == Err("platform.capability_unavailable"), platform_calls_for_refusals == 0, unregistered_result == Err("platform.file_handle_expired"), unregistered_bytes_written == 0].
```

## 4. Host: browser

### REQ-PLAT-006 — Browser GPU backend order
- **Withdrawn:** superseded by REQ-PLAT-060 (WebGPU only) and REQ-PLAT-053 (limits negotiation and the unsupported page), ADR-1640 decision 1.
- **Statement:** Withdrawn; see the Withdrawn line.
- **Priority:** must

#### AC-PLAT-006.1 — Selection and report
- **Withdrawn:** superseded by AC-PLAT-060.1 (ADR-1640 decision 1).
- **Criterion:** Withdrawn; see the Withdrawn line.
- **Verification:** integration
- **Class:** exact

#### AC-PLAT-006.2 — Withdrawn shader limits criterion
- **Withdrawn:** superseded by AC-PLAT-060.2 and TEST-PLAT-081 (ADR-1640 decision 1).
- **Criterion:** Withdrawn; see the Withdrawn line.
- **Verification:** static-analysis
- **Class:** exact

### REQ-PLAT-007 — Browser memory budget
- **Statement:** The browser host never grows linear memory beyond its 3 GiB budget and reports refusal with a typed error.
- **Priority:** must

#### AC-PLAT-007.1 — Initial and maximum sizes
- **Criterion:** The main module and each worker module start with 256 pages (16,777,216 bytes). The main instance budget is 49,152 pages (3,221,225,472 bytes) and each worker budget is 16,384 pages (1,073,741,824 bytes); a reservation that would exceed the budget of its instance is refused by the budget helper before any growth call.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, platform.wasm_instance,
        holds(platform.initial_pages(I) == 256 and platform.initial_pages(I) * 65536 == 16777216)
      & (holds(I == Main()) => holds(platform.budget_pages(I) == 49152 and platform.budget_pages(I) * 65536 == 3221225472))
      & (holds(I == Worker()) => holds(platform.budget_pages(I) == 16384 and platform.budget_pages(I) * 65536 == 1073741824)))
    & all(R, platform.reservation_case, holds(platform.reservation_bytes(R) > platform.budget_bytes(R))
        => holds(platform.refused_before_growth(R) == true)).
evidence := [exhaustive, universal].
```

#### AC-PLAT-007.3 — Worker refusal is a failed job
- **Criterion:** A worker whose reservation is refused sends `Failed` with `err:platform.memory_exhausted` and holds no memory beyond its size before the refusal; the job is retried once on another worker (AC-PLAT-014.3).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [worker_reservation_refused()].
do := [worker_reserve_refused(), retry_job_once_on_other_worker()].
expect := [worker_message == Failed(Err("platform.memory_exhausted")), worker_memory_beyond_size_before_refusal == 0, job_retried_once_on_another_worker == true].
```

#### AC-PLAT-007.2 — Refusal payload
- **Criterion:** A refused allocation returns `err:platform.memory_exhausted` with `details` holding the requested bytes and the current bytes, and leaves linear memory size unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [refused_allocation(requested_bytes(), current_bytes())].
do := [allocate_refused()].
expect := [allocation_result == Err("platform.memory_exhausted"), details_requested_bytes == requested_bytes(), details_current_bytes == current_bytes(), linear_memory_size_unchanged == true].
```

### REQ-PLAT-008 — Browser storage availability
- **Statement:** Failure to obtain OPFS never drops a save silently.
- **Priority:** must

#### AC-PLAT-008.1 — Fallback on OPFS failure
- **Criterion:** When `navigator.storage.getDirectory()` rejects, the start shows `err:platform.storage_unavailable`, the save action offers download, and the count of save requests that neither write nor offer download is 0.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [opfs_get_directory_rejects()].
do := [start_app(), click_save()].
expect := [start_error == Err("platform.storage_unavailable"), save_action_offers_download == true, save_requests_neither_written_nor_downloaded == 0].
```

#### AC-PLAT-008.2 — Second tab refused
- **Criterion:** When a project is open in one tab, a second tab that opens the same project receives `err:store.locked` (PER), shows the in-page message of browser-host §5, and writes 0 bytes to the project store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_in_tab("A"), second_tab_same_project()].
do := [open_same_project_in_second_tab()].
expect := [second_tab_result == Err("store.locked"), in_page_message_shown == true, store_bytes_written == 0].
```

#### AC-PLAT-008.3 — Refused open maps to err:store.locked

- **Criterion:** For 200 injected browser refusals of a `ReadOnly` open of an OPFS store, each as `NoModificationAllowedError` (and, in the WebKit profile, as `InvalidStateError`), every open returns `err:store.locked` with no `holder` detail, the start-up probe reports `autosave.probe_failed` for that location and does not list it, and 0 bytes are written; this holds in 100% of the 200 injections.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [injected_readonly_open_refusals(200, "NoModificationAllowedError"), injected_readonly_open_refusals(200, "InvalidStateError", "webkit_profile")].
do := [open_readonly_each_injection(), run_start_up_probe()].
expect := [opens_returning_locked == 200, opens_returning_locked_without_holder_detail == 200, probe_reports_autosave_probe_failed == true, probe_lists_location == false, bytes_written == 0].
```

#### AC-PLAT-008.4 — Store worker round trip

- **Criterion:** A write request of 1 MiB sent to the store worker of browser-store-worker.md, followed by a read of the same object, returns the same bytes; each `StoreRun` receives exactly one `StoreDone` or `StoreFailed` with the same request number; a store worker not Ready within 5000 ms makes the store request return `err:platform.storage_unavailable`; and the main thread performs no synchronous OPFS call during the session.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [write_request(1048576), store_worker_not_ready_within(5000)].
do := [write_then_read_same_object(), send_each_store_run(), request_with_store_worker_not_ready()].
expect := [read_back_bytes_equal_written == true, store_runs_with_one_done_or_failed_same_number == true, not_ready_request_result == Err("platform.storage_unavailable"), main_thread_synchronous_opfs_calls == 0].
```

### REQ-PLAT-025 — Storage quota
- **Statement:** A save larger than the estimated remaining quota is refused before any byte is written.
- **Priority:** must

#### AC-PLAT-025.1 — Pre-write refusal per batch
- **Criterion:** Before each append batch of the store and before each whole-file replacement, `estimate().quota − estimate().usage` is compared with the batch size. When it is less, the save returns `err:platform.storage_quota_exceeded` and the number of bytes written for that batch is 0. The trigger is the PER batch boundary (`persistence/layouts.md` §3.2).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [estimate(quota(), usage()), append_batch_larger_than_remaining(), whole_file_replacement_larger_than_remaining()].
do := [save_append_batch(), save_whole_file_replacement()].
expect := [append_result == Err("platform.storage_quota_exceeded"), replacement_result == Err("platform.storage_quota_exceeded"), bytes_written_for_refused_batch == 0].
```

### REQ-PLAT-011 — Browser clipboard
- **Statement:** Browser clipboard writes happen only inside a user gesture, and image writes are refused with a visible fallback where unsupported.
- **Priority:** must

#### AC-PLAT-011.1 — Gesture rule
- **Criterion:** Across a scripted session of 200 clipboard operations and 200 other gesture-bound calls (browser-host §9.5), the count of `navigator.clipboard.read`, `write` or `writeText`, `showOpenFilePicker`, `showSaveFilePicker`, `showDirectoryPicker`, `requestFullscreen` and `window.open` calls made while `navigator.userActivation.isActive` is false is 0, and the count of such calls whose frame was not started by an input from `pointerup`, `click`, `keydown` or `paste` is 0. A call refused by the flag returns its refusal of errors.md, without a platform call.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scripted_session(clipboard_operations(200), other_gesture_bound_calls(200))].
do := [run_session()].
expect := [calls_without_user_activation == 0, calls_not_from_pointerup_click_keydown_paste == 0, refused_calls_return_refusal_without_platform_call == true].
```

#### AC-PLAT-011.2 — Unsupported image format
- **Criterion:** When `ClipboardItem.supports("image/png")` is false, an image write returns `err:platform.clipboard_format_unsupported` and the UI shows a Download action for the same image.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [clipboard_item_without_support("image/png")].
do := [write_image_as_png(), show_actions()].
expect := [image_write_result == Err("platform.clipboard_format_unsupported"), download_action_shown_for_same_image == true].
```

#### AC-PLAT-011.3 — Completion of browser effects through the inbox
- **Criterion:** For 100 scripted `Clipboard` reads, `PickFile` opens and `WriteFiles` runs on the browser host, each effect returns `HandOff::Accepted` before its Promise settles, and exactly one `Command::EffectResult` for its `EffectId` is applied after it settles, with the output or the code of browser-host §6.5; a `Clipboard` write delivers no `EffectResult`. Zero effects are missing a result, and zero are delivered twice. The native build meets the same count with `HandOff` delivered before or after the return.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scripted_clipboard_reads(100), scripted_pick_file_opens(100), scripted_write_files_runs(100), scripted_clipboard_writes()].
do := [run_each_effect_on_browser_host(), run_same_script_on_native_build()].
expect := [handoffs_accepted_before_promise_settles == 300, effect_results_applied_once == 300, effects_missing_result == 0, effects_delivered_twice == 0, clipboard_writes_delivering_result == 0, native_build_same_count == true].
```

### REQ-PLAT-012 — Browser shortcut remap
- **Statement:** The browser keymap profile binds no browser-reserved chord and gives each affected command an alternative.
- **Priority:** must

#### AC-PLAT-012.1 — No reserved chord bound
- **Criterion:** No entry of the `browser` keymap profile binds a chord whose row in browser-host §9.1 is marked reserved "yes" in the default binding column.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, platform.browser_keymap_entry_case, holds(browser_host.default_reserved_column(chord(E)) \== "yes")).
evidence := static("the browser keymap profile against the default binding column of browser-host section 9.1").
```

#### AC-PLAT-012.2 — Alternatives present
- **Criterion:** Every command whose native default chord is a reserved chord has, in the `browser` profile, either the alternative of browser-host §9.1 or the state "not bound" with the reason shown in the menu.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, platform.native_default_command, holds(browser_host.native_default_reserved(C) == true)
        => holds(browser_keymap.binding(C) == browser_host.alternative(C)
            or (browser_keymap.binding(C) == NotBound() and browser_keymap.reason_shown_in_menu(C) == true))).
evidence := static("the browser keymap profile against the alternatives of browser-host section 9.1").
```

### REQ-PLAT-013 — Fullscreen and Escape
- **Statement:** Fullscreen requests need transient activation, and Escape is never bound while fullscreen is active.
- **Priority:** must

#### AC-PLAT-013.1 — Refusal without activation
- **Criterion:** A fullscreen request made while `navigator.userActivation.isActive` is false returns `err:platform.fullscreen_refused` and performs no change to the document element's fullscreen state (0 calls to `requestFullscreen` in 20 such requests).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fullscreen_requests_without_activation(20)].
do := [request_fullscreen_each(20)].
expect := [requests_refused_fullscreen == 20, request_fullscreen_calls == 0, document_fullscreen_state_unchanged == true].
```

#### AC-PLAT-013.3 — Browser outcome of a refusal
- **Criterion:** After a fullscreen refusal on the browser host, the canvas client size and backing store size are unchanged (measured before and after in 20 of 20 refusals), and exactly one in-app notice with the text of browser-host §9.3 is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fullscreen_refusals_on_browser_host(20)].
do := [request_fullscreen_each(20)].
expect := [canvas_client_size_unchanged == 20, backing_store_size_unchanged == 20, notices_with_browser_host_9_3_text_per_refusal == 1].
```

#### AC-PLAT-013.2 — Escape unbound in fullscreen
- **Criterion:** No keymap profile entry binds `Escape` for the state "fullscreen active".
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(B, platform.keymap_binding_case, holds(keymap.binding_state(B) == FullscreenActive())
        => holds(keymap.binding_key(B) \== "Escape")).
evidence := static("the keymap profiles against the state fullscreen active").
```

### REQ-PLAT-014 — Job worker pool
- **Statement:** The browser job pool has the size of ADR-0912, verifies worker builds, retries a failed job once, and bounds message size.
- **Priority:** must

#### AC-PLAT-014.1 — Pool size formula
- **Criterion:** For `hardware_concurrency` in 0..=64 the pool size is `clamp(hc − 1, 1, 4)` with the value `1` at hc = 0 handled as 1 worker; for `None` the size is 2. (The formula is evaluated for all 66 inputs.)
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(platform.pool_size(None()) == 2)
    & all(N, platform.hardware_concurrency_count, holds(platform.pool_size(Some(N)) == (N - 1 =< 1 -> 1 ; N - 1 >= 4 -> 4 ; N - 1))).
evidence := [concrete, exhaustive].
```

#### AC-PLAT-014.2 — Build and protocol check
- **Criterion:** A worker whose `Ready` reports a `build_id` or `protocol` different from the pool's is terminated at the moment its `Ready` is received, and receives no `Run` message (browser-host §7.1).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [worker_ready_with_other_build_id(), worker_ready_with_other_protocol()].
do := [deliver_ready_message_each()].
expect := [worker_terminated_at_ready == true, run_messages_sent_to_worker == 0].
```

#### AC-PLAT-014.3 — Single retry
- **Criterion:** A job whose first worker fails is run once more on another worker; a job whose second run also fails returns exactly one `err:platform.worker_failed` result and is not run a third time.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [job_whose_first_worker_fails(), second_run_also_fails()].
do := [run_job()].
expect := [job_runs == 2, worker_failed_results == 1, third_run_count == 0].
```

#### AC-PLAT-014.4 — Message size bound
- **Criterion:** A message whose transferred payload exceeds 134,217,728 bytes (128 MiB) is refused on the sender with `err:platform.message_too_large` and is not posted.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, platform.message_case, holds(platform.transferred_bytes(M) > 134217728)
        => holds(platform.post_result(M) == Err("platform.message_too_large") and platform.posted(M) == false)).
evidence := universal.
```

#### AC-PLAT-014.5 — Bundle update under an open page
- **Criterion:** When a new bundle is deployed while a page is open, every worker created afterwards with a different `build_id` is terminated as in AC-PLAT-014.2, every job completes on the remaining Ready workers or on the main thread, and the page shows "Reload to finish the update" (TEST-PLAT-039).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [page_open(), bundle_deployed_with_new_build_id(), jobs_in_flight()].
do := [deploy_new_bundle(), create_worker_after_deploy(), run_jobs()].
expect := [workers_with_other_build_terminated == true, every_job_completed_on_ready_worker_or_main_thread == true, page_message == "Reload to finish the update"].
```

#### AC-PLAT-014.6 — Main-thread fallback bound
- **Criterion:** With no worker Ready, the main thread executes at most 4 job steps per frame; the output of each job equals the output of the same job on a worker (TEST-PLAT-031).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [no_worker_ready(), job_cases()].
do := [run_job_on_main_thread(), run_job_on_worker()].
expect := [main_thread_steps_per_frame_max =< 4, main_thread_output_equals_worker_output == true].
```

#### AC-PLAT-014.7 — Progress cadence on every host
- **Criterion:** On the native pool and on a browser worker, a job run with `Run.step_budget` 16 records `Progress` after every 16 job steps (after steps 16, 32, 48, 64 and each further multiple of 16), and the `state_hash` of ADR-1109 after each command is the same on both hosts (TEST-PLAT-045; rulings-r1 R2.10).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [job_with_step_budget(16), native_pool(), browser_worker()].
do := [run_job_on_native_pool(), run_job_on_browser_worker()].
expect := [progress_recorded_exactly_after_multiples_of_16 == true, state_hash_after_each_command_equal_on_both_hosts == true].
```

#### AC-PLAT-014.8 — Undecodable message refused

- **Criterion:** A worker or store message that fails canonical decoding, has trailing bytes, or carries a variant of the other role is not interpreted: the receiving side terminates that worker, the job or request it held follows AC-PLAT-014.3 (one retry on another worker, then `err:platform.worker_failed`) or returns `err:platform.storage_unavailable` for a store request, and the pool reports `err:platform.message_decode_failed` with the message length.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [message_failing_canonical_decoding(), message_with_trailing_bytes(), message_of_other_role()].
do := [deliver_each_message_to_pool()].
expect := [receiving_worker_terminated == true, held_job_follows_single_retry == true, store_request_result == Err("platform.storage_unavailable"), pool_report == Err("platform.message_decode_failed"), pool_report_message_length == message_length()].
```

#### AC-PLAT-014.9 — Input cache mirror and miss
- **Criterion:** Over 10,000 scripted job sends to one worker, with inputs of 1 byte to 300 MiB and a cache bound of 256 MiB, the pool mirror equals the worker's cache (key set, byte total and recency order) before every `Run`, and the count of `Cached` runs that receive `err:platform.cache_miss` is 0. For a worker whose cache is forced to evict a hash the pool still mirrors, the miss returns `err:platform.cache_miss` once, the pool resends the input as `Bytes`, and the job completes with output equal to a `Bytes` run; a second miss of that job returns `err:platform.worker_failed` and no third run occurs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sends_to_one_worker(10000), input_sizes(1, 314572800), cache_bound(268435456), forced_eviction_of_mirrored_hash()].
do := [send_jobs_to_worker(10000), force_eviction_then_send(), send_again_after_second_miss()].
expect := [mirror_equals_worker_cache_before_each_run == 10000, cached_runs_with_cache_miss == 0, first_miss_result == Err("platform.cache_miss"), pool_resends_input_as_bytes == true, resent_job_output_equals_bytes_run == true, second_miss_result == Err("platform.worker_failed"), third_run_count == 0].
```

### REQ-PLAT-015 — Network and listener rules
- **Statement:** The browser contacts only its serving origin and the loopback pairing origin; the native MCP listener binds loopback only.
- **Priority:** must

#### AC-PLAT-015.1 — Origins contacted
- **Criterion:** Over a session that includes every adapter, the page contacts only its serving origin; the host's accepted-connection record contains one WebSocket connection, from the browser to `ws://127.0.0.1:<port>`, and only while paired. No other origin appears in the record.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [session_with_every_adapter(), paired_state()].
do := [run_session()].
expect := [origins_contacted_other_than_serving_origin == 0, accepted_websocket_connections == 1, websocket_from_browser == true, websocket_target_host == "127.0.0.1", websocket_only_while_paired == true, other_origins_in_record == 0].
```

#### AC-PLAT-015.2 — Loopback bind only
- **Criterion:** An attempt to configure any MCP or pairing listener on an address other than `127.0.0.1` returns a refusal before the socket is bound, and no socket is opened on any other interface.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [listener_config_address_other_than("127.0.0.1")].
do := [configure_mcp_listener(), configure_pairing_listener()].
expect := [config_refused_before_bind == true, sockets_opened_on_other_interfaces == 0].
```

### REQ-PLAT-017 — Unload warning
- **Statement:** `beforeunload` is registered exactly while there are unsaved changes.
- **Priority:** must

#### AC-PLAT-017.1 — Registration follows the dirty flag
- **Criterion:** After every transition that changes the dirty flag, the `beforeunload` listener is registered if and only if the dirty flag is set.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [every_transition_changing_dirty_flag()].
do := [apply_each_transition()].
expect := [beforeunload_registered_iff_dirty_flag_set == true].
```

### REQ-PLAT-018 — Timer precision
- **Statement:** A wake requested at time T is delivered at or after T, within the lateness bounds below. The wake mechanism, the timer request and the delivery of `Command::App(AppCommand::Tick { now })` are those of architecture/runtime.md §5 (the timer contract, parts (a) submission rule, (b) delivery rule and (c) measured bounds; REQ-ARCH-073); this requirement adds only the platform lateness bounds of AC-PLAT-018.1 and AC-PLAT-018.2, which are the bounds of §5 part (c).
- **Priority:** must

#### AC-PLAT-018.1 — Native lateness
- **Criterion:** Per architecture/runtime.md §5 and AC-ARCH-073.1, over 1000 wakes per native OS armed 100 ms ahead, each delivered at or after the requested time, the 99th percentile lateness is at most 2 ms.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [native_os_wakes(1000), armed_ahead_ms(100)].
do := [arm_wake_100_ms_ahead_each_native_os()].
expect := [wakes_delivered_at_or_after_requested == 1000, lateness_percentile_99_ms =< 2].
```

#### AC-PLAT-018.2 — Browser lateness
- **Criterion:** Per architecture/runtime.md §5 and AC-ARCH-073.2, over 1000 wakes in the browser armed 100 ms ahead, each delivered at or after the requested time, the 99th percentile lateness is at most 10 ms.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [browser_wakes(1000), armed_ahead_ms(100)].
do := [arm_wake_100_ms_ahead_each()].
expect := [wakes_delivered_at_or_after_requested == 1000, lateness_percentile_99_ms =< 10].
```

#### AC-PLAT-018.3 — Headless wake

- **Criterion:** In the headless profile a `WakeAt` effect is served by the runtime loop (runtime.md §6.3): a `Tick` is delivered at or after the requested time, with zero early deliveries, and no `Effect::Timer` returns `err:platform.timer_unavailable`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [headless_profile(), wake_at_effect()].
do := [serve_wake_at_effect(), request_timer_effects()].
expect := [tick_delivered_at_or_after_requested == true, early_deliveries == 0, timer_effects_returning_timer_unavailable == 0].
```

### REQ-PLAT-019 — External open allow-list
- **Statement:** Only `https` and `mailto` URLs are opened, and no other target reaches a platform call.
- **Priority:** must

#### AC-PLAT-019.1 — Exhaustive scheme check
- **Criterion:** For each of the schemes `http`, `https`, `mailto`, `file`, `javascript`, `data`, `ftp`, `ws`, `wss`, `tel`, the adapter opens `scheme://x` only for `https` and `mailto`; every other scheme returns `err:platform.open_external_refused` with zero platform calls.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, platform.url_scheme,
        (holds(S == "https" or S == "mailto") => holds(platform.open_external_opens(S) == true))
      & (holds((\+ (S == "https" or S == "mailto")))
          => holds(platform.open_external_result(S) == Err("platform.open_external_refused")
              and platform.open_external_platform_calls(S) == 0))).
evidence := exhaustive.
```

#### AC-PLAT-019.2 — URL length limit

- **Criterion:** `ExternalTarget::validate` refuses a `Url` of 2049 bytes with `err:platform.value_too_large` (field `url`, limit 2048) before any scheme check and with zero platform calls, and accepts a `Url` of 2048 bytes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.external_target_validate(Url(platform.text_of_bytes(2049))) == Err("platform.value_too_large")
        and platform.refusal_field(platform.external_target_validate(Url(platform.text_of_bytes(2049)))) == "url"
        and platform.refusal_limit(platform.external_target_validate(Url(platform.text_of_bytes(2049)))) == 2048
        and platform.scheme_checks_before_refusal(Url(platform.text_of_bytes(2049))) == 0
        and platform.platform_calls_before_refusal(Url(platform.text_of_bytes(2049))) == 0
        and platform.external_target_validate(Url(platform.text_of_bytes(2048))) == Ok()).
evidence := concrete.
```

## 5. Capabilities and boundaries

### REQ-PLAT-022 — Capability matrix completeness
- **Statement:** Every capability has a native implementation, a browser implementation and a non-empty handling for each missing case.
- **Priority:** must

#### AC-PLAT-022.1 — Matrix rows complete
- **Criterion:** Each row of capability-matrix §3 has non-empty cells in the native, browser and missing-handling columns, and the handling names one kind of capability-matrix §1.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, platform.matrix_row_case, all(Col, platform.matrix_column_case, holds(capability_matrix.cell_nonempty(R, Col)))
        & holds(capability_matrix.handling_names_one_kind(R) == true)).
evidence := static("the rows of the capability-matrix section 3 table").
```

#### AC-PLAT-022.2 — Report covers every row once
- **Criterion:** For every combination of platform profile and GPU backend, `CapabilityReport.entries` contains each row ID exactly once, ordered by ID.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, platform_profile, all(G, gpu_backend_name,
        holds(platform.report_entry_ids(P, G) == array.sort(platform.matrix_row_ids())))).
evidence := exhaustive.
```

#### AC-PLAT-022.3 — Identifiers round trip
- **Criterion:** Every row ID of capability-matrix §3 constructs a `CapabilityId`, serializes to JSON, and deserializes to an equal value; text that is not a row ID is refused with `err:platform.value_invalid` (field `capability_id`) (TEST-PLAT-042).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, platform.capability_row_id, holds(platform.capability_id_from_json(platform.capability_id_to_json(CapabilityId(R))) == Ok(CapabilityId(R))))
    & all(T, platform.capability_text, holds((\+ array.any(platform.matrix_row_ids(), I => I == T)))
        => holds(platform.capability_id_parse(T) == Err("platform.value_invalid")
            and platform.refusal_field(platform.capability_id_parse(T)) == "capability_id")).
evidence := [exhaustive, universal].
```

### REQ-PLAT-023 — Device loss recovery
- **Statement:** Device loss recreates the GPU device and never changes project state.
- **Priority:** must

#### AC-PLAT-023.1 — Recovery preserves state
- **Criterion:** After a simulated device loss, the device is recreated and `state_hash` of ADR-1109 §1 (the project layer) is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [device_loss_simulated(), state_hash_before_loss()].
do := [simulate_device_loss(), recreate_device()].
expect := [device_recreated == true, state_hash_after_equals_before == true].
```

#### AC-PLAT-023.2 — Canonical fallback replaced by refusal after three failures
- **Criterion:** After three consecutive failed device recreations the host autosaves the project, CAP-PLAT-CONTEXT and CAP-PLAT-GPU are `Unavailable` with handling `Refuse`, the error panel shows `err:platform.gpu_device_lost`, and the canvas is hidden (ADR-0909). While recreating, CAP-PLAT-CONTEXT is `Degraded` with handling `Fallback`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [three_consecutive_failed_recreations()].
do := [attempt_device_recreation(3)].
expect := [project_autosaved == true, capability_context_state == Unavailable(), capability_context_handling == Refuse(), capability_gpu_state == Unavailable(), capability_gpu_handling == Refuse(), error_panel_result == Err("platform.gpu_device_lost"), canvas_hidden == true, context_state_while_recreating == Degraded(), context_handling_while_recreating == Fallback()].
```

### REQ-PLAT-027 — Notification fallback
- **Statement:** Every notification appears in the in-app notification area. Version 1 has no other delivery path (ADR-0920 §2).
- **Priority:** must

#### AC-PLAT-027.1 — Always in-app
- **Criterion:** For every `Notify` effect, the in-app notification area shows the notification's `message`, `detail` and `action` as the UI defines them, and `NotifyAdapter::deliver` returns `Ok(())` with no platform call (TEST-PLAT-033).
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [notify_effect_with_message_detail_action()].
do := [run_notify_effect()].
expect := [in_app_area_shows_message_detail_action == true, notify_deliver_result == Ok(), platform_calls_for_notify == 0].
```

### REQ-PLAT-030 — Paths stay out of the core
- **Statement:** Platform values visible to the core carry no filesystem path, drive letter or handle.
- **Priority:** must

#### AC-PLAT-030.1 — Serialized values hold no path
- **Criterion:** For generated values of `FileRef`, `FilePickOutput`, `PointerSample`, `ClipboardOutput` and `CapabilityReport`, the JSON encoding contains no `/`, no `\` and no `..` character in any string value, except the text payloads of `ClipboardOutput::Text` and `ClipboardOutput::Html`. The `display_name` of `FileRef` may contain `:`. The postcard encoding is not checked, because arbitrary bytes do not have a decidable meaning (ADR-0006).
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, platform.core_value_case,
        holds(array.count(platform.json_strings_outside_text_payloads(V), S => platform.has_path_text(S)) == 0)).
evidence := universal.
```

### REQ-PLAT-031 — Canvas dimension clamp
- **Statement:** The browser canvas backing store never exceeds the adapter's 2D texture limit.
- **Priority:** must

#### AC-PLAT-031.1 — Backing store size
- **Criterion:** The backing store width and height equal `min(round(css × devicePixelRatio), limits.max_texture_dimension_2d)` for every CSS size in {1, 1280, 4000, 8192} × the same set and device pixel ratios {1, 1.25, 2, 3}.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(W, platform.css_extent_sample, all(H, platform.css_extent_sample, all(D, platform.pixel_ratio_sample,
        holds(platform.backing_store_width(W, D) == min(platform.round_to_device_pixels(W, D), platform.max_texture_dimension_2d())
            and platform.backing_store_height(H, D) == min(platform.round_to_device_pixels(H, D), platform.max_texture_dimension_2d()))))).
evidence := exhaustive.
```

### REQ-PLAT-032 — Input queue overflow is recorded
- **Statement:** When the pointer queue overflows, the dropped samples are not silent and the stroke that they belonged to is ended in the command log, so replay reproduces it.
- **Priority:** must

#### AC-PLAT-032.1 — Pointer overflow ends the stroke
- **Criterion:** When 4097 pointer samples are queued before one frame, exactly one `Effect::Log` records the drop count and exactly one stroke-end command is issued at the last delivered sample (native-host §12). Replaying the command log reproduces the same stroke (TEST-PLAT-036).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pointer_samples_queued_before_frame(4097)].
do := [queue_samples(4097), run_frame(), replay_command_log()].
expect := [effect_log_drop_count_records == 1, stroke_end_commands == 1, stroke_end_at_last_delivered_sample == true, replay_reproduces_same_stroke == true].
```

### REQ-PLAT-009 — File access
- **Statement:** Files cross the boundary as bytes with a display name and a token; both browser and native paths deliver identical bytes, and sizes are bounded.
- **Priority:** must

#### AC-PLAT-009.1 — Equal bytes on both paths
- **Criterion:** Opening and saving a fixture of 1 MiB through the File System Access path and through the fallback path produces identical bytes in both directions.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_file(1048576)].
do := [open_via_file_system_access(), open_via_fallback(), save_via_file_system_access(), save_via_fallback()].
expect := [opened_bytes_equal_across_paths == true, saved_bytes_equal_across_paths == true].
```

#### AC-PLAT-009.2 — Size bound
- **Criterion:** A save request larger than 536,870,912 bytes (512 MiB) is refused with `err:platform.file_too_large` before its dialog opens. An opened file larger than 536,870,912 bytes is refused with the same error after the pick, using the file's metadata size, and before any byte is read.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, file_pick_request, holds(platform.save_request_bytes(R) > 536870912)
        => holds(platform.save_result(R) == Err("platform.file_too_large") and platform.dialog_opened(R) == false))
    & all(F, platform.opened_file_case, holds(platform.file_metadata_size(F) > 536870912)
        => holds(platform.open_result(F) == Err("platform.file_too_large") and platform.bytes_read(F) == 0)).
evidence := [universal, universal].
```

#### AC-PLAT-009.4 — Save is atomic
- **Criterion:** After an injected failure at each of three points (after the temporary file is written, after `sync_all`, after the rename), the target file holds either its previous bytes or the complete new bytes, and no truncated target exists (TEST-PLAT-038). Every point on the native path calls the operations of native-host §5.4.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [injected_failure_at(["after_temporary_file_written", "after_sync_all", "after_rename"])].
do := [save_with_failure_at_each_point()].
expect := [target_previous_or_complete_new_bytes == 3, truncated_target_exists == 0, native_calls_match_native_host_5_4 == true].
```

#### AC-PLAT-009.3 — Download route states its limit
- **Criterion:** On the download route, the save dialog displays the text "The browser chooses the download folder" before the save is confirmed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [download_route_save_dialog()].
do := [open_save_dialog()].
expect := [dialog_shows_text == "The browser chooses the download folder", text_shown_before_save_confirmed == true].
```

### REQ-PLAT-010 — Native clipboard
- **Statement:** Native clipboard text round-trips unchanged and images follow the RGBA8 size limits.
- **Priority:** must

#### AC-PLAT-010.1 — Text round trip
- **Criterion:** A string of 10,000 Unicode scalar values written with `WriteText` and read with `Read(Text)` is equal to the original in every byte.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [unicode_string(10000)].
do := [write_text(original), read_text()].
expect := [read_text_equals_original_bytes == true].
```

#### AC-PLAT-010.2 — Image size limits
- **Criterion:** `ClipboardImage::validate` accepts 4096 × 4096 and refuses 4097 × 1 with `err:platform.clipboard_image_too_large`; it refuses a buffer whose length is not `4 × width × height` with `err:platform.clipboard_format_unsupported`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.clipboard_image_validate(4096, 4096, 4 * 4096 * 4096) == Ok()
        and platform.clipboard_image_validate(4097, 1, 4 * 4097) == Err("platform.clipboard_image_too_large"))
    & all(B, platform.clipboard_image_case,
        holds(width(B) >= 1 and width(B) =< 4096 and height(B) >= 1 and height(B) =< 4096 and array.len(rgba(B)) \== 4 * width(B) * height(B))
        => holds(platform.clipboard_image_validate(width(B), height(B), array.len(rgba(B))) == Err("platform.clipboard_format_unsupported"))).
evidence := [concrete, universal].
```

#### AC-PLAT-010.3 — Clipboard text limit

- **Criterion:** `ClipboardRequest::validate` accepts `WriteText` and `WriteHtml` whose texts are 1,048,576 bytes long (each text of `WriteHtml` checked alone), and refuses a text of 1,048,577 bytes with `err:platform.value_too_large` (field `clipboard_text`, limit 1048576) before any platform call.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.clipboard_request_validate(WriteText(platform.text_of_bytes(1048576))) == Ok()
        and platform.clipboard_request_validate(WriteHtml(platform.text_of_bytes(1048576), platform.text_of_bytes(1048576))) == Ok()
        and platform.clipboard_request_validate(WriteText(platform.text_of_bytes(1048577))) == Err("platform.value_too_large")
        and platform.refusal_field(platform.clipboard_request_validate(WriteText(platform.text_of_bytes(1048577)))) == "clipboard_text"
        and platform.refusal_limit(platform.clipboard_request_validate(WriteText(platform.text_of_bytes(1048577)))) == 1048576
        and platform.platform_calls_before_refusal(WriteText(platform.text_of_bytes(1048577))) == 0).
evidence := concrete.
```

#### AC-PLAT-010.4 — Clipboard write has no output

- **Criterion:** Each of `WriteText`, `WriteImage` and `WriteHtml` returns `Ok(HandOff::Accepted)` from `ClipboardAdapter::start` and delivers no `EffectResult` (effects-jobs §2, `expects_result` false); a write refused before its platform call returns an `EffectFailure` carrying an `err:platform` code as the `Err` of `start`, and the runtime records it as an `Effect::Log` record (boundary-adapters §2.1). No clipboard write produces an `EffectOutput` value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [write_text_request(), write_image_request(), write_html_request(), write_refused_before_platform_call()].
do := [start_each_write()].
expect := [start_result_accepted == Ok(Accepted()), effect_results_delivered == 0, refused_start_carries_platform_code == true, runtime_recorded_effect_log == true, clipboard_effect_outputs == 0].
```

### REQ-PLAT-033 — Pen pressure, tilt and eraser
- **Statement:** Pen input is required: every native host (Windows, macOS, Linux) and the browser delivers pressure, tilt and the eraser end of a pen when its binding reports them, and a host without a binding reports the capability as Degraded with the defined fallback (ADR-0916; rulings-r1 R5.4).
- **Priority:** must

#### AC-PLAT-033.1 — Fallback values and Degraded rows
- **Criterion:** For a sample whose tilt source is `Fallback` or `NoTilt`, `tilt` equals `(0.0, 0.0)` exactly; for a sample without an eraser report, `eraser` is `false`; `CAP-PLAT-PEN-TILT` and `CAP-PLAT-PEN-ERASER` are `Degraded` with handling `Degraded` in the report of such a device. Mouse and trackpad samples are not Degraded.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, pointer_sample, holds(capability.tilt_is_fallback(platform.tilt_source_of(S)) or platform.tilt_source_of(S) == NoTilt())
        => holds(tilt_x(S) == 0.0 and tilt_y(S) == 0.0))
    & all(S, pointer_sample, holds(has_eraser_report(S) == false) => holds(eraser(S) == false))
    & all(S, pointer_sample, holds(capability.tilt_is_fallback(platform.tilt_source_of(S)) or platform.tilt_source_of(S) == NoTilt() or has_eraser_report(S) == false)
        => holds(capability.state_is_degraded(state(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN-TILT")))
            and capability.handling_is_degraded(handling(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN-TILT")))
            and capability.state_is_degraded(state(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN-ERASER")))
            and capability.handling_is_degraded(handling(platform.report_entry(platform.report_of(S), "CAP-PLAT-PEN-ERASER")))))
    & all(S, pointer_sample, holds(kind(platform.source_info_of(S)) == Mouse() or kind(platform.source_info_of(S)) == Trackpad())
        => holds((\+ capability.state_is_degraded(state(platform.source_info_of(S)))))).
evidence := [universal, universal, universal, universal].
```

#### AC-PLAT-033.2 — Binding delivers the pen end and tilt
- **Criterion:** On a recorded stream from each native binding (Windows pen packets, macOS tablet points, X11 XInput2, Wayland `zwp_tablet_v2`) and from the browser pointer events, the produced `PointerSample` values have the phase, pressure, tilt in degrees within [-90, 90], and the eraser flag of the recorded packet (TEST-PLAT-043 and TEST-PLAT-006).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, platform.pen_binding, all(P, platform.recorded_packet,
        holds(phase(platform.binding_sample(B, P)) == packet_phase(P)
            and pressure(platform.binding_sample(B, P)) == platform.mapped_pressure(B, P)
            and tilt_x(platform.binding_sample(B, P)) == platform.mapped_tilt_x(B, P)
            and tilt_y(platform.binding_sample(B, P)) == platform.mapped_tilt_y(B, P)
            and 0.0 - 90.0 =< tilt_x(platform.binding_sample(B, P)) and tilt_x(platform.binding_sample(B, P)) =< 90.0
            and 0.0 - 90.0 =< tilt_y(platform.binding_sample(B, P)) and tilt_y(platform.binding_sample(B, P)) =< 90.0
            and eraser(platform.binding_sample(B, P)) == packet_eraser(P)))).
evidence := exhaustive.
```

#### AC-PLAT-033.3 — X11 valuator mapping

- **Criterion:** For the X11 mapping of native-host §4.3 (ADR-0920 §3), computed in `f64` with no rounding: a pressure valuator with range `[0, 2047]` and value `1023` gives pressure `1023 / 2047`; a tilt valuator with range `[-64, 64]` gives `45.0` for value `32` and `-90.0` for value `-64`; a tilt valuator with range `[-64, 64]` and value `64` gives `90.0`; a valuator whose range has `max <= min`, or that is absent, yields the Fallback values of AC-PLAT-033.1 (pressure `1.0` with `Fallback`; tilt `(0.0, 0.0)` with `Fallback`).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.x11_valuator_pressure(1023.0, 0.0, 2047.0) == 1023.0 / 2047.0
        and platform.x11_valuator_tilt(32.0, 0.0 - 64.0, 64.0) == 45.0
        and platform.x11_valuator_tilt(0.0 - 64.0, 0.0 - 64.0, 64.0) == 0.0 - 90.0
        and platform.x11_valuator_tilt(64.0, 0.0 - 64.0, 64.0) == 90.0)
    & all(R, platform.x11_valuator_case, holds(x11_range_max(R) =< x11_range_min(R) or x11_valuator_absent(R))
        => holds(capability.pressure_is_fallback(platform.x11_pressure_source(R)) and platform.x11_pressure(R) == 1.0
            and capability.tilt_is_fallback(platform.x11_tilt_source(R)) and platform.x11_tilt_x(R) == 0.0 and platform.x11_tilt_y(R) == 0.0)).
evidence := [concrete, universal].
```

### REQ-PLAT-034 — File writes of a package
- **Statement:** `Effect::WriteFiles` writes a validated `FileWriteRequest` into a folder picked by the user, verifies every file's SHA-256, and never leaves a partial native write behind (rulings-r1 R2.6; compile-pipeline §8).
- **Priority:** must

#### AC-PLAT-034.1 — Refusal before any write
- **Criterion:** A `FileWriteRequest` that fails `FileWriteRequest::validate` (a bad relative path, a duplicate path, a total above 512 MiB, or a SHA-256 mismatch of an entry) returns `err:platform.file_write_failed` or `err:platform.file_too_large` and writes 0 bytes. The refusal covers the whole request: when one entry fails, no entry is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [invalid_write_requests(["bad_relative_path", "duplicate_path", "total_above_512_mib", "sha256_mismatch_entry"])].
do := [write_files_each_request()].
expect := [result_code_in_file_write_failed_or_too_large == 4, bytes_written == 0, one_bad_entry_writes_no_entry == true].
```

#### AC-PLAT-034.2 — Verified write
- **Criterion:** A valid request writes every file in the order of `files`, reads each back, and returns a `FileWriteOutput` whose per-file `sha256` equals the request's `sha256`; `atomic` is `true` on the native host and `false` in the browser (TEST-PLAT-044). Bytes read back that differ from the entry's `bytes` return `err:platform.file_write_failed` with reason `read back mismatch`, and the adapter computes no digest.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [valid_request_with_files(), readback_mismatch_case()].
do := [write_valid_request(), read_back_each_file(), write_with_readback_mismatch()].
expect := [files_written_in_request_order == true, output_sha256_equals_request_sha256 == true, native_atomic == true, browser_atomic == false, mismatch_result == Err("platform.file_write_failed"), mismatch_reason == "read back mismatch", digest_computations_on_mismatch == 0].
```

### REQ-PLAT-035 — Declared value limits refuse with typed errors

- **Statement:** Every size, count and range that the types of types.md declare is enforced at a named validation point, and a value outside it is refused with its `err:platform` code before any platform call.
- **Priority:** must

#### AC-PLAT-035.1 — File filter and display-name limits

- **Criterion:** `FilePickRequest::validate` refuses a filter list of 17 filters, a filter of 17 extensions, a label of 65 bytes (`err:platform.value_too_large`), and an extension outside `[a-z0-9]{1,16}` (`err:platform.value_invalid`); it accepts 16 filters, 16 extensions and a label of 64 bytes. `FileRef::new` refuses a display name of 256 bytes (`err:platform.value_too_large`, limit 255) and a name containing `/` or `\` (`err:platform.value_invalid`), and accepts 255 bytes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.file_pick_request_validate(platform.file_pick_request(17, 1, 1)) == Err("platform.value_too_large")
        and platform.file_pick_request_validate(platform.file_pick_request(1, 17, 1)) == Err("platform.value_too_large")
        and platform.file_pick_request_validate(platform.file_pick_request(1, 1, 65)) == Err("platform.value_too_large")
        and platform.file_pick_request_validate(platform.file_pick_request(16, 16, 64)) == Ok()
        and platform.file_ref_new(platform.text_of_bytes(256)) == Err("platform.value_too_large")
        and platform.refusal_limit(platform.file_ref_new(platform.text_of_bytes(256))) == 255
        and platform.file_ref_accepted(platform.text_of_bytes(255)) == true)
    & all(E, platform.extension_text, holds((\+ platform.matches_extension_pattern(E)))
        => holds(platform.file_pick_request_validate(platform.file_pick_request_with_extension(E)) == Err("platform.value_invalid")))
    & all(N, platform.display_name_text, holds(platform.has_path_separator(N))
        => holds(platform.file_ref_new(N) == Err("platform.value_invalid"))).
evidence := [concrete, universal, universal].
```

#### AC-PLAT-035.2 — Worker step budget range

- **Criterion:** The pool's `Run` constructor refuses a `step_budget` of 0 and of 1025 with `err:platform.value_invalid` (field `step_budget`) before posting, accepts 1 and 1024, and applies the default of 16 when the pool sets no value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(platform.run_new(0) == Err("platform.value_invalid")
        and platform.refusal_field(platform.run_new(0)) == "step_budget"
        and platform.run_new(1025) == Err("platform.value_invalid")
        and platform.refusal_field(platform.run_new(1025)) == "step_budget"
        and platform.run_new_accepts(1) == true
        and platform.run_new_accepts(1024) == true
        and platform.run_step_budget_default() == 16).
evidence := concrete.
```

## 6. Invariants

### INV-PLAT-001 — Platform code only in boundary crates
- **Statement:** Code that names a platform API (`winit`, `eframe` runners, `web_sys`, `wasm_bindgen`, `arboard`, `rfd`, `open`, `wgpu` device creation, `std::fs`, `std::process`) exists only in boundary crates and in the composition roots.
- **Verification:** static-analysis (TEST-PLAT-014)

```formal
statement := all(F, platform.source_file_case, all(A, platform.api_name_case, holds(source.names(F, A) == true)
        => holds(source.in_boundary_crate(F) == true or source.in_composition_root(F) == true))).
evidence := static("TEST-PLAT-014").
```

### INV-PLAT-002 — No capability is removed silently
- **Statement:** A `CapabilityEntry` with state `Degraded` or `Unavailable` has a handling, and no feature of the product is absent from any host because of a capability; a feature absent from a host is shown as Unavailable with its handling.
- **Verification:** property (TEST-PLAT-028)

```formal
statement := all(E, capability_entry, holds(capability.state_is_degraded(state(E)) or state(E) == Unavailable())
        => holds(capability.has_handling(handling(E))))
    & all(F, platform.product_feature_case, all(H, platform.host_profile_case, holds(platform.feature_absent_on(F, H) == true)
        => holds(state(platform.feature_entry(F, H)) == Unavailable() and capability.has_handling(handling(platform.feature_entry(F, H)))))).
evidence := [universal, universal].
```

### INV-PLAT-003 — No reserved chord bound in the browser
- **Statement:** The browser keymap profile never binds a chord of browser-host §9.1 marked reserved "yes".
- **Verification:** static-analysis (TEST-PLAT-011)

```formal
statement := all(B, platform.browser_keymap_entry_case, holds(browser_host.default_reserved_column(chord(B)) \== "yes")).
evidence := static("TEST-PLAT-011").
```

### INV-PLAT-004 — Adapters execute each effect at most once
- **Statement:** Each `EffectId` produces at most one platform call in each adapter, including after a retry decided by the runtime.
- **Verification:** property (TEST-PLAT-012)

```formal
statement := all(E, effect_id, all(A, platform.adapter_kind, holds(platform.calls_for_effect(A, E) =< 1))).
evidence := universal.
```

### INV-PLAT-005 — Handles and paths never reach the core
- **Statement:** The core receives only the values of types.md; tokens are opaque integers and paths exist only in adapter tables.
- **Verification:** property (TEST-PLAT-027)

```formal
statement := all(V, platform.core_received_value, holds(array.any(platform.types_md_types(), T => T == platform.type_of(V))))
    & all(T, platform.token_case, holds(platform.token_representation(T) == U64()))
    & all(P, platform.file_path_case, holds(platform.path_holders(P) == [AdapterTable()])).
evidence := [universal, universal, universal].
```

### INV-PLAT-006 — Transport independence of job results
- **Statement:** A job run on a native thread and the same job run on a browser worker produce byte-equal output.
- **Verification:** replay (TEST-PLAT-012)

```test
kind := replay.
given := [recorded_job_runs()].
do := [run_job_on_native_thread(), run_same_job_on_browser_worker()].
expect := [native_output_bytes == worker_output_bytes].
```
