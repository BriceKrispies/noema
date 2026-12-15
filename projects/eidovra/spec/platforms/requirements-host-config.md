# Platforms: presentation and host configuration requirements

Owner: PLAT. Index: [index.md](index.md). Continues [requirements.md](requirements.md). Decision: ADR-0921. Tests: [conformance.md](conformance.md) §7.

### REQ-PLAT-036 — Presentation, host configuration and clipboard read classification

- **Statement:** The interactive surface uses one fixed presentation configuration, the destructive-tool preference has one store with a safe default, and the clipboard read variant is named, so that the input-to-photon bound, the MCP destructive refusal and the effect egress check each rest on a stated platform fact.
- **Priority:** must

#### AC-PLAT-036.1 — Presentation configuration

- **Criterion:** On each native host class and on each browser host class, the `SurfaceConfig` passed to eframe has `present_mode = Fifo` and `desired_maximum_frame_latency = Some(1)`, and the values read back from the configuration are shown in Diagnostics and written to the run header as `Fifo` and `1`, in 100 of 100 starts. The swapchain texture is acquired once per frame inside stage S4, and a frame that acquires it outside S4 is a failure: 0 of 1000 recorded frames.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_host_classes(), browser_host_classes(), starts(100), recorded_frames(1000)].
do := [start_each_host_class(100), record_frames(1000)].
expect := [starts_with_surface_config_fifo_latency_one == 100, read_back_values_shown_in_diagnostics == 100, run_header_records_fifo_and_one == 100, frames_acquired_outside_s4 == 0].
```

#### AC-PLAT-036.2 — mcp.allow_destructive load path and validation

- **Criterion:** With no `host-config.json`, the loaded value is `false`. With the file holding `{"mcp.allow_destructive": true}` the loaded value is `true` for connections accepted after the read and unchanged for a session in progress. Each of the following yields `false` and exactly one `Effect::Log` record with the stated reason: a file of 65,537 bytes (`too_large`), invalid JSON (`invalid_json`), a duplicate `mcp.allow_destructive` key (`duplicate_key`), and the key set to `"true"`, `1` and `null` (`not_boolean`). The file is never written by the application: the count of writes to it over a full test run is 0.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("host-config", absent()), fixture("host-config", json_key_value("mcp.allow_destructive", true)), fixture("host-config", bytes(65537)), fixture("host-config", invalid_json()), fixture("host-config", duplicate_key("mcp.allow_destructive")), fixture("host-config", json_key_value("mcp.allow_destructive", "true")), fixture("host-config", json_key_value("mcp.allow_destructive", 1)), fixture("host-config", json_key_value("mcp.allow_destructive", json_null()))].
do := [load_allow_destructive_each_fixture(), accept_connection_after_read(), run_full_test_suite()].
expect := [loaded_value_without_file == false, loaded_value_true_file == true, in_progress_session_value_unchanged == true, refused_fixtures_load_false == 6, effect_log_records_per_refused_fixture == 1, refusal_log_reasons == ["too_large", "invalid_json", "duplicate_key", "not_boolean", "not_boolean", "not_boolean"], application_writes_to_host_config == 0].
```

#### AC-PLAT-036.3 — Clipboard read classification

- **Criterion:** `ClipboardRequest::reads_clipboard` returns `true` for `Read(Text)`, `Read(Image)` and `Read(Html)` and `false` for `WriteText`, `WriteImage` and `WriteHtml`, over all 6 variants, with no platform call.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, clipboard_request, holds(platform.clipboard_request_reads_clipboard(R) == (R == Read(Text()) or R == Read(Image()) or R == Read(Html()))
        and platform.platform_calls_of_reads_clipboard(R) == 0)).
evidence := exhaustive.
```
