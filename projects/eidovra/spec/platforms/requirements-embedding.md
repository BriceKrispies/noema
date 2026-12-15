# Platform requirements: embedding

Owner: PLAT. Index: [index.md](index.md). Specification: [embedding.md](embedding.md). Tests: [tests-embedding.md](tests-embedding.md). Decision: ADR-1169. Task: WG-6766.

Continues [requirements.md](requirements.md) and [requirements-host-config.md](requirements-host-config.md). REQ-PLAT-037 to REQ-PLAT-047 are normative and name no engine. REQ-PLAT-048 to REQ-PLAT-052 are **annex conformance** of the non-normative annex: they bind a first adapter's conformance run and never the ABI.

### REQ-PLAT-037 — The C ABI surface and its layouts

- **Statement:** The library exports the 19 functions and the 10 structs of embedding section 2 with the stated sizes and offsets, as a header valid in C11 and C++17, so that a host in any language that can call C binds it without further information.
- **Priority:** must

#### AC-PLAT-037.1 — Functions and struct layout

- **Criterion:** The header `eidovra_embed.h` declares exactly the 19 functions of embedding section 2.3 (names, argument order and types) and contains static assertions for the size of each of the 10 structs (`EidStr` 16, `EidBuffer` 32, `EidTime` 24, `EidCreateInfo` 88, `EidViewport` 24, `EidStepResult` 24, `EidInputEvent` 56, `EidFrameRequest` 40, `EidFrameInfo` 32, `EidCanvasSubscribe` 32 bytes; `EidBytes` 16) and for every field offset of section 2.2. The header compiles without warning as C11 and as C++17 with 3 compilers (MSVC, clang, GCC) on 64-bit targets, and the library's exported symbol list equals the 19 names: 0 missing and 0 extra.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(embed.header_function_names() == embed.abi_function_names()
        and array.len(embed.abi_function_names()) == 19
        and embed.header_signatures() == embed.abi_signatures()
        and embed.exported_symbol_names() == embed.abi_function_names()
        and embed.asserted_size("EidStr") == 16 and embed.asserted_size("EidBuffer") == 32
        and embed.asserted_size("EidTime") == 24 and embed.asserted_size("EidCreateInfo") == 88
        and embed.asserted_size("EidViewport") == 24 and embed.asserted_size("EidStepResult") == 24
        and embed.asserted_size("EidInputEvent") == 56 and embed.asserted_size("EidFrameRequest") == 40
        and embed.asserted_size("EidFrameInfo") == 32 and embed.asserted_size("EidCanvasSubscribe") == 32
        and embed.asserted_size("EidBytes") == 16)
    & all(F, embed.struct_field, holds(embed.asserted_offset(F) == embed.spec_offset(F)))
    & all(L, embed.c_language, all(K, embed.c_compiler, holds(embed.header_warning_count(L, K, "64-bit") == 0))).
evidence := [static("eidovra_embed.h against embedding sections 2.2 and 2.3"), static("the static assertions of eidovra_embed.h against the field offsets of embedding section 2.2"), static("eidovra_embed.h compiled as C11 and as C++17 with MSVC, clang and GCC on 64-bit targets")].
```

#### AC-PLAT-037.2 — struct_size extension

- **Criterion:** For each of the 6 input structs (`EidCreateInfo`, `EidViewport`, `EidTime`, `EidInputEvent`, `EidFrameRequest`, `EidCanvasSubscribe`), a call with `struct_size` equal to the version 1 size succeeds; a call with `struct_size` 4 bytes less than the version 1 size returns `EID_ERR_INVALID_ARGUMENT` (`err:embed.invalid_argument`); and a call with `struct_size` of the version 1 size plus 16 and 16 trailing non-zero bytes succeeds with the same result as the exact size: 18 of 18 cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, embed.input_struct,
        holds(embed.struct_call(S, embed.v1_size(S), 0) == Ok()
          and embed.struct_call(S, embed.v1_size(S) - 4, 0) == Err("embed.invalid_argument")
          and embed.struct_call(S, embed.v1_size(S) + 16, 16) == embed.struct_call(S, embed.v1_size(S), 0))).
evidence := exhaustive.
```

### REQ-PLAT-038 — Ownership, threading, time, input, events and GPU independence

- **Statement:** Every buffer has one allocator and one releaser, the threading rules T1 to T6 hold, time is passed in by the host, input events are engine-neutral and validated, events are pulled in order, and the library never owns the host's GPU device.
- **Priority:** must

#### AC-PLAT-038.1 — Buffer ownership

- **Criterion:** In 1,000 cycles of create, 20 commands, 20 queries, 5 draw lists, 5 frames, 1 canvas stream with 50 messages, and destroy, with every library-owned buffer released by `eid_buffer_free`, the allocation counter of a counting allocator installed under the library returns to its start value after each cycle (0 leaked allocations in 1,000 of 1,000), a buffer obtained before `eid_editor_destroy` is read correctly after it in 1,000 of 1,000 cycles, and a call that returns an error status leaves every output buffer zeroed in 200 of 200 error cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_cycles(1000, [create(), commands(20), queries(20), draw_lists(5), frames(5), canvas_stream(50), destroy()]), counting_allocator(), error_cases(200)].
do := [run_each_cycle(), read_buffers_after_destroy(), run_error_cases()].
expect := [cycles_allocation_count_back_to_start == 1000, buffers_read_correctly_after_destroy == 1000, error_cases_outputs_zeroed == 200].
```

#### AC-PLAT-038.2 — Threading

- **Criterion:** With one editor stepped on thread A, 8 threads call `eid_canvas_next`, `eid_canvas_request_full` and `eid_buffer_free` concurrently for 10,000 calls each: 0 crashes, 0 data races reported by a thread sanitizer, and every message sequence delivered to a stream's consumers is gapless. A second thread entering an `owner` call during one in progress returns `EID_ERR_BUSY` (`err:embed.busy`) or waits without corrupting state in 1,000 of 1,000 attempts, and a call from inside `wake` returns `EID_ERR_BUSY` in 100 of 100 attempts. After `eid_editor_destroy` returns, `wake` is called 0 times in a 1-second observation, in 100 of 100 cycles.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [editor_stepped_on_thread_a(), threads(8), calls_per_thread(10000), thread_sanitizer(), owner_call_in_progress(1000), wake_from_inside_wake(100), observation_seconds(1), cycles(100)].
do := [concurrent_calls(["canvas_next", "canvas_request_full", "buffer_free"]), owner_call_from_second_thread(1000), call_from_inside_wake(100), destroy_then_observe_wake()].
expect := [crashes == 0, data_races_reported == 0, streams_gapless == true, second_thread_busy_or_clean_waits == 1000, wake_inside_wake_busy == 100, cycles_with_zero_wake_calls_after_destroy == 100].
```

#### AC-PLAT-038.3 — Time and input

- **Criterion:** Two editors given the same sequence of 200 `eid_step` calls with identical `EidTime` values and the same 500 input events produce the same canonical state hash and byte-equal draw lists in 100 of 100 runs; a call whose `mono_us` is smaller than the previous returns `EID_ERR_INVALID_ARGUMENT` in 100 of 100 cases; the library reads no clock (a test build that makes the clock APIs of the platform fail runs all 200 steps unchanged). `qry:embed.check_input` returns `err:embed.event_invalid` for each of 4 refusal classes (unknown kind, non-finite position, key code above 72, non-positive pinch) with 100 generated events each (400 of 400), and for 1,000 valid events returns the event with pressure and tilt clamped as `qry:embed.check_input` states and every other field unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, embed.run_case, holds(embed.final_state_hash(embed.editor_a(R)) == embed.final_state_hash(embed.editor_b(R))
        and embed.draw_lists(embed.editor_a(R)) == embed.draw_lists(embed.editor_b(R))))
    & all(T, embed.time_pair_case, holds(embed.mono_us(T, 2) < embed.mono_us(T, 1))
        => holds(embed.step_result_after(T) == Err("embed.invalid_argument")))
    & holds(embed.steps_with_failing_clock(200) == embed.steps_with_clock(200))
    & all(K, embed.refusal_class, all(E, embed.input_event_case, holds(qry:embed.check_input(E) == Err("embed.event_invalid"))))
    & all(E, embed.valid_input_event_case, holds(qry:embed.check_input(E) == Ok(embed.clamp_pressure_and_tilt(E)))).
evidence := [sampled(gen.EmbedRun(200, 500), 100), sampled(gen.EmbedTimePair, 100), concrete, sampled_each(gen.EmbedInputEventOfClass, 100), sampled(gen.EmbedValidInputEvent, 1000)].
```

#### AC-PLAT-038.4 — Event queue

- **Criterion:** With `event_mask` selecting `CommandApplied` and `Lagged`, 3,000 commands without a poll leave exactly `limit.embed_events_max` = 1,024 entries queued: one `Lagged` at the head with `dropped` equal to 1,977, followed by the 1,023 newest `CommandApplied` events; events of unselected variants are queued 0 times in 1,000 commands; and events pop in application order in 100 of 100 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [event_mask(["CommandApplied", "Lagged"]), queue_limit(limit.embed_events_max), unselected_variant_commands(1000)].
do := [send_commands(3000), send_commands(1000, "unselected_variants"), poll_events_in_order()].
expect := [queued_entries == limit.embed_events_max, head_lagged_dropped == 1977, newest_command_applied_after_head == 1023, unselected_variant_queued_count == 0, pop_order_matches_application_runs == 100].
```

#### AC-PLAT-038.5 — No host GPU object and no graphics dependency

- **Criterion:** The dependency list of the crate `eidovra-embed` (the library in its embedding configuration) contains 0 crates of the set {`wgpu`, `eframe`, `egui-wgpu`, `winit`} and its exported and imported symbol lists contain 0 symbols of a graphics API (Direct3D, Vulkan, Metal, OpenGL, WebGPU), and 1,000 calls of every function of section 2.3 with a recording environment report 0 device, queue, surface, window or process creations.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(D, embed.forbidden_crate, holds(embed.depends_on("eidovra-embed", D) == false))
    & all(A, embed.graphics_api, holds(embed.exported_and_imported_symbols_of(A) == []))
    & all(F, embed.abi_function, all(C, embed.call_case, holds(embed.recorded_creations(C) == 0))).
evidence := [static("the dependency list of crate eidovra-embed in its embedding configuration"), static("the exported and imported symbol lists of crate eidovra-embed"), sampled_each(gen.EmbedCallOfFunction, 1000)].
```

### REQ-PLAT-039 — ABI versioning and errors as spec error codes

- **Statement:** The ABI version rule, the status values and their spec error codes are fixed, and a host learns the library's version before use.
- **Priority:** must

#### AC-PLAT-039.1 — Compatibility rule

- **Criterion:** `qry:embed.negotiate` and `eid_editor_create` agree on all 12 combinations of host major in {0, 1, 2} and host minor in {0, 1, 2, 3} against the library of version 1.0 (`embed.abi_major` 1 and `embed.abi_minor` 0, `platforms/embedding.md` section 11.2; the compatibility rule of section 2.7 accepts a host minor at most the library's minor): the combination (1,0) succeeds; the other 11 return `err:embed.abi_incompatible` (`EID_ERR_ABI_INCOMPATIBLE`); `eid_abi_version()` returns `0x00010000` for that library, and the success value of `qry:embed.abi_info` equals `eid_get_info`'s bytes.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Major, embed.abi_host_major, all(Minor, embed.abi_host_minor,
        holds(embed.negotiate_for_library(1, 0, Major, Minor) == (Major == 1 and Minor =< 0 -> Ok(NegotiateResult(1, 0, Minor)) ; Err("embed.abi_incompatible"))
          and (embed.editor_create_for_library(1, 0, Major, Minor) == Err("embed.abi_incompatible"))
              == (embed.negotiate_for_library(1, 0, Major, Minor) == Err("embed.abi_incompatible")))))
    & holds(embed.abi_version_of_library(1, 0) == 0x00010000 and qry:embed.abi_info() == Ok(embed.decode_info(embed.get_info_bytes()))).
evidence := [exhaustive, concrete].
```

#### AC-PLAT-039.2 — Status to error code

- **Criterion:** For each of the 10 error statuses of embedding section 2.8, a provoking call (a null handle, a short buffer, a wrong ABI, a concurrent call, trailing bytes, a destroyed stream, an invalid event, a forced internal panic, a project that does not exist, a refused command) returns the status of the table and, through `eid_last_error` or the stream, the `err:` code of the table row; the 10 codes are defined in `platforms/errors.md` or embedding section 12 and the panic case leaves the editor poisoned: every later call but destroy returns `EID_ERR_INTERNAL` in 100 of 100 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [provoking_calls(["null_handle", "short_buffer", "wrong_abi", "concurrent_call", "trailing_bytes", "destroyed_stream", "invalid_event", "forced_internal_panic", "missing_project", "refused_command"]), panic_cases(100)].
do := [provoke_each_status(), call_all_after_panic(100)].
expect := [status_matches_table_rows == 10, err_code_matches_table_rows == 10, later_calls_returning_internal_error == 100].
```

### REQ-PLAT-040 — The draw list byte format

- **Statement:** Path (a) produces the engine-neutral draw list of embedding section 4 with exact layouts, so that a host renders the interface with its own renderer.
- **Priority:** must

#### AC-PLAT-040.1 — Layout and round trip

- **Criterion:** For 20,000 generated draw lists covering every record type (header, texture set with `is_full` 0 and 1, texture free, mesh with 1 to 3 triangles), encoding then decoding returns an equal value and re-encoding returns identical bytes in 100%; each of 2,000 mutated buffers (a non-zero padding byte, a non-zero `reserved`, a bad `magic`, `total_len` too long, an index equal to `vertex_count`, a non-finite float, `data_len` not equal to `w * h * 4`, a trailing byte) is refused with `err:embed.layout_invalid`; the vertex is 20 bytes at the offsets of section 4.2 in 100% of 20,000 generated vertices.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_draw_lists(20000, [header(), texture_set(0), texture_set(1), texture_free(), mesh(1, 3)]), mutated_draw_list_buffers(2000, ["non_zero_padding", "non_zero_reserved", "bad_magic", "total_len_too_long", "index_equal_vertex_count", "non_finite_float", "data_len_not_w_h_4", "trailing_byte"]), generated_vertices(20000)].
forward := embed.draw_list_encode.
backward := embed.draw_list_decode.
expect := [decoded_equals_original == 20000, reencoded_bytes_identical == 20000, mutated_refused_layout_invalid == 2000, vertex_20_bytes_at_offsets == 20000].
samples := 20000.
```

#### AC-PLAT-040.2 — Clip rectangle and fragment rules

- **Criterion:** The clip-to-pixel table of embedding section 4.4 gives, for 10,000 generated clip rectangles at scales 0.5, 1.0, 1.25, 2.0 and 8.0, the pixel scissor of the table (round half to even, clamped, empty when degenerate) in 100%; the fragment rule gives, for 10,000 generated pixels and meshes, `dst = src + dst * (1 - src.a)` with the integer `mul8` of section 5.2 equal to the reference rasterizer in 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, embed.clip_case,
        holds(embed.clip_to_pixels(C) == (max_x(C) =< min_x(C) or max_y(C) =< min_y(C) -> NotDrawn()
          ; Scissor(min(max(embed.round_half_even_f32(min_x(C) * scale(C)), 0), width_px(C)),
                    min(max(embed.round_half_even_f32(min_y(C) * scale(C)), 0), height_px(C)),
                    min(max(embed.round_half_even_f32(max_x(C) * scale(C)), min(max(embed.round_half_even_f32(min_x(C) * scale(C)), 0), width_px(C))), width_px(C)),
                    min(max(embed.round_half_even_f32(max_y(C) * scale(C)), min(max(embed.round_half_even_f32(min_y(C) * scale(C)), 0), height_px(C))), height_px(C))))))
    & all(P, embed.fragment_case, all(Ch, embed.channel,
        holds(embed.rasterizer_dst(P, Ch) == min(255, ((embed.vertex_channel(P, Ch) * embed.texel_channel(P, Ch) + 127) / 255)
            + ((embed.dst_channel(P, Ch) * (255 - ((embed.vertex_channel(P, 3) * embed.texel_channel(P, 3) + 127) / 255)) + 127) / 255))))).
evidence := [sampled(gen.EmbedClipCase, 10000), sampled(gen.EmbedFragmentCase, 10000)].
```

#### AC-PLAT-040.3 — Determinism and texture protocol

- **Criterion:** Two editors given the same 24 steps of trace `t01` produce byte-equal draw lists at every step in 100 of 100 runs; the first draw list has `textures_reset` set and carries texture id 0; the draw list of a step that changes only the canvas has `texture_set_count` 0; after `eid_set_viewport` with a changed `pixels_per_point` the next draw list has `textures_reset` set in 100 of 100 cases; and `frame_number` increases by exactly 1 for each step whose `draw_changed` flag is set, in 100% of the steps of the 3 traces.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [trace("t01", 24), trace("t02", 10), trace("t03", 12), runs(100), viewport_pixels_per_point_changed()].
expect := [draw_lists_byte_equal_runs == 100, first_draw_list_textures_reset == true, first_draw_list_texture_id == 0, canvas_only_change_texture_set_count == 0, textures_reset_after_viewport_change_runs == 100, frame_number_increments_match_draw_changed == true].
```

### REQ-PLAT-041 — The composited RGBA8 frame

- **Statement:** Path (b) produces an RGBA8 frame with the layout of embedding section 5.1 by the reference rasterizer, byte-identical on every host class.
- **Priority:** must

#### AC-PLAT-041.1 — Layout

- **Criterion:** For viewports 1920 x 1080, 1366 x 768 and 2560 x 1440, `eid_frame` writes `width * height * 4` bytes, `stride_bytes` equals `width * 4`, `pixel_format` equals 1, `row_order` equals 0, and the alpha byte is 255 in every pixel: 3 of 3 sizes and 0 pixels with another alpha; a capacity one byte short returns `EID_ERR_BUFFER_TOO_SMALL` (`err:embed.buffer_too_small`) with `required_bytes` equal to the size in 3 of 3 sizes, and writes 0 bytes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(V, embed.standard_viewport, holds(
        embed.frame_bytes_written(V, width(V) * height(V) * 4) == width(V) * height(V) * 4
    and stride_bytes(embed.frame_info(V)) == width(V) * 4
    and pixel_format(embed.frame_info(V)) == 1 and row_order(embed.frame_info(V)) == 0
    and array.count(embed.frame_pixels(V), P => alpha(P) \== 255) == 0
    and embed.frame_call(V, width(V) * height(V) * 4 - 1) == Err("embed.buffer_too_small")
    and required_bytes(embed.frame_details(V, width(V) * height(V) * 4 - 1)) == width(V) * height(V) * 4
    and embed.frame_bytes_written(V, width(V) * height(V) * 4 - 1) == 0)).
evidence := exhaustive.
```

#### AC-PLAT-041.2 — Rasterizer determinism across host classes

- **Criterion:** The reference rasterizer's output for the 6 golden draw lists of embedding section 10.2 is byte-identical on native Windows x86-64, native Linux x86-64 and native macOS arm64 (6 frames x 3 hosts = 18 comparisons, 18 of 18 equal), with no tolerance.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [golden_draw_lists(6)].
reference := [native_build("windows-x86_64"), native_build("linux-x86_64"), native_build("macos-arm64")].
tolerance := exact.
expect := [byte_identical_comparisons == 18].
```

### REQ-PLAT-042 — The live-canvas stream

- **Statement:** The stream of embedding section 6 keeps a host texture byte-equal to the canonical canvas after every change, with full and dirty-rectangle messages, a fixed ordering, one coalescing decision and seven forced-full conditions.
- **Priority:** must

#### AC-PLAT-042.1 — The texture equals the canvas after every step

- **Criterion:** A host texture updated only by stream messages equals the canonical canvas (the canonical flattened image of the active frame at 1:1, straight-alpha sRGB RGBA8) byte for byte after each of the 24 steps of trace `t01`, each of the 10 steps of `t02` and each of the 12 steps of `t03` (46 of 46 comparisons), whether the messages are read by `eid_canvas_next` or over the mode 1 socket.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [trace("t01", 24), trace("t02", 10), trace("t03", 12), host_texture_from_stream_messages()].
do := [read_messages_by("eid_canvas_next"), read_messages_by("mode1_socket")].
expect := [texture_equals_canvas_comparisons_canvas_next == 46, texture_equals_canvas_comparisons_mode1_socket == 46].
```

#### AC-PLAT-042.2 — Message layout

- **Criterion:** For 20,000 generated stream messages (Full, Delta of 1 to 16 rectangles, Closed), encoding then decoding returns an equal value and re-encoding returns identical bytes in 100%; each of 1,000 mutated buffers (a bad `magic`, `sequence` of 0, a rectangle outside the canvas, overlapping rectangles in a Delta, unsorted rectangles, `rect_count` 0 in a Full, a non-zero padding byte) is refused with `err:embed.layout_invalid`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_stream_messages(20000, [full(), delta(1, 16), closed()]), mutated_stream_buffers(1000, ["bad_magic", "sequence_zero", "rect_outside_canvas", "overlapping_delta_rects", "unsorted_rects", "full_with_zero_rect_count", "non_zero_padding"])].
forward := embed.stream_encode.
backward := embed.stream_decode.
expect := [decoded_equals_original == 20000, reencoded_bytes_identical == 20000, mutated_refused_layout_invalid == 1000].
samples := 20000.
```

#### AC-PLAT-042.3 — Coalescing decision

- **Criterion:** `qry:embed.damage_plan` returns, for 100 generated cases of each of the 7 rows of its decision table (700 cases), the outcome of that row, including `Nothing` for an empty change list, `Full` for a merged area of at least half the canvas, a Delta of one bounding rectangle for more than 16 merged rectangles, and the merged and `(y, x)`-sorted rectangles otherwise; and a Delta produced from a random sequence of 200 changes, applied to a copy, equals the canvas in 100 of 100 sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, embed.damage_row, all(C, embed.damage_case,
        (holds(K == Row1()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Err("embed.canvas_invalid")))
      & (holds(K == Row2()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Err("embed.rect_invalid")))
      & (holds(K == Row3()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Ok(Full())))
      & (holds(K == Row4()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Ok(Nothing())))
      & (holds(K == Row5()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Ok(Full())))
      & (holds(K == Row6()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Ok(Delta([embed.bounds(rects(C))]))))
      & (holds(K == Row7()) => holds(qry:embed.damage_plan(width(C), height(C), rects(C), force_full(C)) == Ok(Delta(embed.merge(rects(C))))))))
    & all(Q, embed.change_sequence, holds(embed.plan_is_delta(Q)) => holds(embed.delta_applied_to_copy(Q) == embed.canvas_after(Q))).
evidence := [sampled_each(gen.EmbedDamageCaseOfRow, 100), sampled(gen.EmbedChangeSequence(200), 100)].
```

#### AC-PLAT-042.4 — Forced full frames and gaps

- **Criterion:** For each of the 7 conditions of embedding section 6.5, a scenario produces a Full as the next message in 7 of 7 scenarios (first message, a resize, an active-sprite switch, a palette edit of an indexed sprite, `eid_canvas_request_full`, a queue of more than `limit.embed_canvas_queue_bytes` = 67,108,864 bytes, a mode 1 reconnect); a stream handle used after its editor was destroyed returns `EID_ERR_STREAM_CLOSED` (`err:embed.stream_closed`) in 100 of 100 cases; a consumer that is given a message with a skipped `sequence` discards its state and recovers through `request_full` to an equal texture in 100 of 100 injected gaps; and no Delta is produced before the first Full in 100 of 100 streams.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [forced_full_scenarios(["first_message", "resize", "active_sprite_switch", "indexed_palette_edit", "request_full", "queue_over_limit", "mode1_reconnect"]), queued_bytes_over(limit.embed_canvas_queue_bytes), destroyed_editor_streams(100), injected_sequence_gaps(100), streams(100)].
do := [run_forced_scenarios(), use_stream_after_destroy(100), inject_skipped_sequence(100), start_streams_and_observe(100)].
expect := [scenarios_with_next_message_full == 7, stream_after_destroy_closed == 100, gap_recovery_equal_texture == 100, streams_with_delta_before_first_full == 0].
```

### REQ-PLAT-043 — Mode 1: a separate window over MCP and a loopback socket

- **Statement:** The host starts the native application as a child, pairs with a token that never leaves the private channel, drives it through the generated command set, and receives the same canvas stream as mode 2.
- **Priority:** must

#### AC-PLAT-043.1 — Token format and pairing gate

- **Criterion:** `qry:embed.check_token` accepts 1,000 generated tokens (`ept_` and 52 Crockford base32 characters with the 4 low bits of the last character 0) and refuses with `err:embed.token_malformed` each of 1,000 mutated tokens (wrong length, wrong prefix, a character outside the alphabet, non-zero low bits); a pairing with a valid token succeeds in 100 of 100 runs; a wrong token, an expired token (clock moved past `limit.embed_pair_ttl_ms` = 900,000 ms) and a used token each close the socket with code 4403 and the stated `reason` in 100 of 100 attempts per class (300 of 300), and the token text is absent from the child's log, standard error, state, results and audit records in 100 of 100 runs (string search over the captured output).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_valid_tokens(1000), mutated_tokens(1000, ["wrong_length", "wrong_prefix", "character_outside_alphabet", "non_zero_low_bits"]), pairing_attempts(valid_token(), 100), pairing_attempts(wrong_token(), 100), pairing_attempts(expired_token(clock_moved_past(limit.embed_pair_ttl_ms)), 100), pairing_attempts(used_token(), 100)].
do := [check_token_each(), pair_each_class()].
expect := [valid_tokens_accepted == 1000, mutated_tokens_refused_malformed == 1000, valid_pairings_succeeded == 100, wrong_token_closed_4403 == 100, expired_token_closed_4403 == 100, used_token_closed_4403 == 100, close_reason_as_stated == 300, token_text_absent_from_output_runs == 100].
```

#### AC-PLAT-043.2 — Loopback bind and private delivery

- **Criterion:** In 100 child starts, the child's listener is bound only to `127.0.0.1` (0 listeners on another interface), the token is read from the first line of standard input and appears in 0 of 100 child command lines and 0 of 100 child environments, and a second pairing while one is attached is refused with `err:embed.already_attached` in 100 of 100 attempts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [child_starts(100), second_pairing_while_attached(100)].
do := [start_child_each_time(100), inspect_child_listeners(), read_child_command_lines_and_environments(), second_pairing_while_attached_each(100)].
expect := [listeners_on_other_interfaces == 0, listeners_bound_to_loopback_only == 100, token_in_command_lines == 0, token_in_environments == 0, token_read_from_first_stdin_line == 100, second_pairing_already_attached == 100].
```

#### AC-PLAT-043.3 — Same canvas bytes as mode 2

- **Criterion:** The canvas bytes after each of the 24 steps of trace `t01` driven through mode 1 (commands over the control connection and the canvas socket) equal those of mode 2 at the same steps, 24 of 24; and the child exits within 10 seconds after the control connection is lost, with its store flushed, in 20 of 20 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [trace("t01", 24), mode1_child(), mode2_editor(), control_connection_loss(20)].
do := [drive_steps_via_mode1(24), drive_steps_via_mode2(24), lose_control_connection(20)].
expect := [canvas_bytes_equal_mode2_steps == 24, child_exit_seconds_after_control_loss =< 10, child_store_flushed_at_exit == true, cases_meeting_exit_bound_and_flush == 20].
```

### REQ-PLAT-044 — Mode 2: in-engine and in-place editing

- **Statement:** The host edits pixels in place: the host texture of the canvas changes as the user draws, with no export step, and one project has one writer.
- **Priority:** must

#### AC-PLAT-044.1 — Edit in place and writer lock

- **Criterion:** After each of the 10 strokes of trace `t01`, the host texture equals the canvas before the next `eid_step` returns (10 of 10), `cmd:project.save` followed by a destroy and a create on the same path restores a canvas equal to the last texture in 20 of 20 cycles, and an editor created on a project that another editor holds returns `EID_ERR_PROJECT` with `err:store.locked` in 20 of 20 attempts, including a mode 1 child and a mode 2 editor on the same project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [trace("t01", 10), project_at_path(), held_by(mode1_child(), mode2_editor()), held_project_attempts(20), save_cycles(20)].
do := [draw_stroke_each(10), save_destroy_create_cycles(20), create_editor_on_held_project(20)].
expect := [texture_equals_canvas_before_next_step == 10, restore_equals_last_texture == 20, held_create_refused_locked == 20, held_create_status == "EID_ERR_PROJECT"].
```

### REQ-PLAT-045 — Trust classes of the embedding

- **Statement:** The embedding host is Host trust for its session; the interface's input is Human; MCP agents stay Agent and cannot reach the embedding commands.
- **Priority:** must

#### AC-PLAT-045.1 — Connection matrix of the embedding

- **Criterion:** The 4 connections of embedding section 9 map to the actor and trust of its table in 4 of 4 cases; an `Agent` actor calling each of `cmd:embed.attach`, `cmd:embed.detach` and each of the 5 `qry:embed.*` is refused with `err:permission.denied` in 100 of 100 attempts per identifier (700 of 700), and `cmd:embed.attach` from the `cli` and `sdk` actors is refused in 100 of 100 attempts each (200 of 200); `eid_command` with `host.clock` content (`cmd:app.tick`) is accepted in 100 of 100 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [embedding_connections(4), agent_actor(), cli_actor(), sdk_actor(), host_clock_content("cmd:app.tick")].
do := [connect_each_connection(), call_as_agent(["cmd:embed.attach", "cmd:embed.detach", "qry:embed.abi_info", "qry:embed.negotiate", "qry:embed.check_input", "qry:embed.check_token", "qry:embed.damage_plan"], 100), call_as_actor(["cli", "sdk"], "cmd:embed.attach", 100), eid_command("cmd:app.tick", 100)].
expect := [connection_actor_and_trust_match_table == 4, agent_calls_refused == Err("permission.denied"), agent_refusals == 700, cli_sdk_attach_refusals == 200, host_clock_tick_accepted == 100].
```

### REQ-PLAT-046 — The reference embedding and the golden fixtures

- **Statement:** A reference host with no engine dependency replays recorded traces through the ABI, and its draw lists and frames equal the golden fixtures produced by the native application.
- **Priority:** must

#### AC-PLAT-046.1 — Fixtures and manifest

- **Criterion:** `fixtures/embedding/` holds exactly 12 draw lists, 6 frames, 3 traces and a canvas golden for each of the 46 trace steps, and `MANIFEST.json` lists every file of the directory except itself (it does not list itself) with its size and BLAKE3, sorted by path, with 0 files missing and 0 files unlisted; the 12 draw lists are named by the table of embedding section 10.2 and cover the `ui:ws.pixel_edit` workspace (7 of them: `d01`, `d02`, `d03`, `d04`, `d09`, `d10`, `d11`), 2 menus open (`d05`, `d06`), 1 dialog (`d07`), 1 command palette (`d08`) and 1 Home view (`d12`).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(fixtures.draw_lists()) == 12 and array.len(fixtures.frames()) == 6 and array.len(fixtures.traces()) == 3
        and array.len(fixtures.canvas_goldens()) == 46
        and fixtures.draw_lists() == ["d01", "d02", "d03", "d04", "d05", "d06", "d07", "d08", "d09", "d10", "d11", "d12"]
        and fixtures.draw_list_ids_in_state("ui:ws.pixel_edit") == ["d01", "d02", "d03", "d04", "d09", "d10", "d11"]
        and fixtures.draw_list_ids_in_state("menus_open") == ["d05", "d06"]
        and fixtures.draw_list_ids_in_state("dialog") == ["d07"]
        and fixtures.draw_list_ids_in_state("command_palette") == ["d08"]
        and fixtures.draw_list_ids_in_state("home_view") == ["d12"])
    & holds(fixtures.manifest_paths() == array.sort(array.filter(fixtures.file_paths(), P => P \== "MANIFEST.json")))
    & all(F, fixtures.file, holds(fixtures.manifest_entry(F) == fixtures.size_and_blake3(F))).
evidence := [static("the directory listing of fixtures/embedding against embedding section 10.2"), static("MANIFEST.json against the directory listing of fixtures/embedding (every file other than MANIFEST.json listed, sorted by path)"), static("MANIFEST.json (size and BLAKE3 of each file)")].
```

#### AC-PLAT-046.2 — Draw lists equal the native application's

- **Criterion:** The reference host's draw list for each of the 12 states is byte-equal to the golden of the same name produced by `eidovra-app-native --embed-capture`: 12 of 12 byte-equal files, compared by BLAKE3 and, on a difference, by first differing offset; and the draw lists of the 24 steps of `t01` equal the native application's capture of the same steps in 24 of 24.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [reference_host_states(12), trace("t01", 24)].
golden := native_app_embed_capture().
tolerance := exact.
do := [run_reference_host_each_state(), replay_trace("t01")].
expect := [byte_equal_states_by_blake3 == 12, difference_reported_at_first_offset == true, t01_draw_lists_equal_steps == 24].
```

#### AC-PLAT-046.3 — Frames equal the native application's

- **Criterion:** The reference host's frame for each of the 6 frame fixtures is byte-equal to the golden frame (the reference rasterizer's output for the golden draw list): 6 of 6 byte-equal files with no tolerance.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [golden_draw_lists(6)].
golden := golden_frames(6).
tolerance := exact.
do := [run_reference_rasterizer_on_each_draw_list()].
expect := [byte_equal_frames == 6].
```

#### AC-PLAT-046.4 — No engine dependency

- **Criterion:** The reference host's build has a dependency list of the C runtime, the library and the standard library of its language only: 0 crates or libraries from the set of graphics, windowing and engine packages named in `fixtures/embedding/forbidden-deps.txt`, and the reference host runs on a machine with no GPU and no display in 20 of 20 runs.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(embed.reference_host_dependencies(), D => array.any(["c_runtime", "eidovra_embed", "language_standard_library"], A => A == D))
        and array.count(embed.reference_host_dependencies(), D => array.any(fixtures.forbidden_dependency_names(), N => N == D)) == 0)
    & all(R, embed.reference_run, holds(embed.reference_run_completes(R) == true)).
evidence := [static("the dependency list of the reference host's build against fixtures/embedding/forbidden-deps.txt"), sampled(gen.EmbedReferenceRunWithoutGpuOrDisplay, 20)].
```

### REQ-PLAT-047 — Normative text names no engine

- **Statement:** `embedding.md`, its requirements and its tests name no game engine and depend on none; engine names appear only in the annex.
- **Priority:** must

#### AC-PLAT-047.1 — No engine named

- **Criterion:** A scan of `spec/platforms/embedding.md`, `spec/platforms/requirements-embedding.md` (the normative part, REQ-PLAT-037 to REQ-PLAT-047), `spec/platforms/tests-embedding.md` (the normative part) and ADR-1169 for the names in `fixtures/embedding/engine-names.txt` (at least 8 engine names) finds 0 matches outside quotations of external sources.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.len(fixtures.engine_names()) >= 8)
    & all(F, embed.normative_text, all(N, embed.engine_name, holds(embed.unquoted_matches(F, N) == 0))).
evidence := [static("fixtures/embedding/engine-names.txt"), static("a scan of spec/platforms/embedding.md, the normative part of spec/platforms/requirements-embedding.md (REQ-PLAT-037 to REQ-PLAT-047), the normative part of spec/platforms/tests-embedding.md and ADR-1169 for the names in fixtures/embedding/engine-names.txt, outside quotations of external sources")].
```

## Annex conformance (non-normative)

The requirements below are the conformance of the annex [embedding-godot.md](embedding-godot.md). They are annex conformance: they bind an adapter's run, they name an engine, and no part of the ABI depends on them. They have priority `should`.

### REQ-PLAT-048 — Annex conformance: the engine release is pinned and verified

- **Statement:** The engine release that the adapter's conformance run uses is fixed by an exact version, fetched from the official source, and verified by checksum and by signature where the publisher provides one, with no network access at test time.
- **Priority:** should

#### AC-PLAT-048.1 — Pin and verification

- **Criterion:** The pin record of the annex section 3 has 6 fields (version, source URL, archive name, SHA-512 digest, signature file, signature key id) all non-empty or marked `none provided` for the signature; the archive's SHA-512 equals the publisher's published digest in 5 of 5 downloads of the verification test (the same bytes each time); a tampered archive (1 flipped byte) is refused in 5 of 5 attempts; and a test run with the network disabled completes in 3 of 3 runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pin_record(), downloads(5), tampered_archive(1, 5), network_disabled_runs(3)].
do := [download_and_verify_each(5), verify_tampered_archive_each(5), run_test_with_network_disabled(3)].
expect := [pin_record_fields_valid == true, sha512_equals_publisher_digest == 5, tampered_archive_refused == 5, network_disabled_runs_completed == 3].
```

### REQ-PLAT-049 — Annex conformance: the adapter loads and is bound to the ABI

- **Statement:** The adapter binds the 19 functions of the ABI, shows the docked editor and keeps an engine texture live.
- **Priority:** should

#### AC-PLAT-049.1 — Binding and docked editor

- **Criterion:** The adapter resolves 19 of 19 exported functions at load and refuses a library of another ABI major with the error of `qry:embed.negotiate` in 3 of 3 attempts; in docked mode the editor's draw list is drawn into a control of the engine editor in 3 of 3 viewport sizes (1920 x 1080, 1366 x 768, 2560 x 1440 at scale 2.0), and engine input events forwarded to the control produce the same draw lists as the reference host's replay for the 24 steps of `t01` in 24 of 24 steps.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_exports(19), library_other_abi_major(), docked_viewport_sizes(["1920x1080", "1366x768", "2560x1440"]), scale(2.0), trace("t01", 24)].
do := [load_adapter(), load_other_major_library(), dock_editor_at_each_size(), forward_engine_input_events(trace("t01"))].
expect := [resolved_exports == 19, other_major_negotiate_refusals == 3, docked_draw_lists_drawn == 3, engine_event_draw_lists_equal_reference_steps == 24].
```

### REQ-PLAT-050 — Annex conformance: the engine texture equals the canvas after every step

- **Statement:** An automated runner drives a recorded trace through the embedded editor, and the engine's texture bytes equal Eidovra's canvas bytes after every step.
- **Priority:** should

#### AC-PLAT-050.1 — Texture equality per step

- **Criterion:** In mode 2 the engine texture's bytes, read back from the engine, equal the canonical canvas bytes after each of the 24 steps of `t01`, each of the 10 steps of `t02` and each of the 12 steps of `t03` (46 of 46 comparisons), and the scene's sprite that uses the texture shows those bytes in a viewport capture at the 4 named points of the annex section 5 (4 of 4 captures equal the expected pixels for the sprite's rectangle).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [trace("t01", 24), trace("t02", 10), trace("t03", 12), sprite_capture_points(4)].
do := [drive_trace("t01"), drive_trace("t02"), drive_trace("t03"), capture_viewport_at_points(4)].
expect := [engine_texture_equals_canvas_steps == 46, captured_pixels_equal_expected == 4].
```

#### AC-PLAT-050.2 — Goldens and mode 1

- **Criterion:** The adapter's draw list for each of the 12 states of embedding section 10.2 is byte-equal to the golden (12 of 12) and its frame for each of the 6 frame fixtures is byte-equal (6 of 6); the separate-window mode (mode 1) produces canvas bytes equal to mode 2 after each of the 24 steps of `t01` (24 of 24).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [draw_list_states(12), frame_fixtures(6), trace("t01", 24)].
do := [run_adapter_draw_lists(12), run_adapter_frames(6), run_mode1_trace("t01")].
expect := [draw_lists_byte_equal_golden == 12, frames_byte_equal_golden == 6, mode1_canvas_equal_mode2_steps == 24].
```

### REQ-PLAT-051 — Annex conformance: persistence

- **Statement:** Art drawn through the embedded editor is saved and reappears when the engine project is reopened.
- **Priority:** should

#### AC-PLAT-051.1 — Reopen shows the saved art

- **Criterion:** After trace `t01` and `cmd:project.save`, closing the engine editor and starting it again opens the same scene, and the engine texture equals the canvas saved (byte-equal) in 5 of 5 reopen cycles, with the scene's sprite showing it in 5 of 5 captures.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [trace("t01", 24), engine_project_path(), reopen_cycles(5)].
do := [run_trace("t01"), command("cmd:project.save"), close_and_reopen_engine_editor(5)].
expect := [reopened_scene_same == 5, reopened_texture_equals_saved_canvas == 5, sprite_shows_saved_art_in_capture == 5].
```

### REQ-PLAT-052 — Annex conformance: evidence screenshots

- **Statement:** The run saves screenshots at fixed named points as evidence.
- **Priority:** should

#### AC-PLAT-052.1 — Screenshots at named points

- **Criterion:** One run of the conformance suite saves 8 PNG screenshots at the 8 named points of the annex section 5.3 (4 of the docked editor, 4 of the scene viewport), each of the size stated there, each non-blank (more than 1% of pixels differ from the first pixel), and lists them in the run report with their BLAKE3: 8 of 8 present, 0 missing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [conformance_suite_run(1), annex_points(["docked_editor", "docked_editor", "docked_editor", "docked_editor", "scene_viewport", "scene_viewport", "scene_viewport", "scene_viewport"])].
do := [run_conformance_suite(), save_screenshots_at_named_points()].
expect := [screenshots_saved == 8, docked_editor_screenshots == 4, scene_viewport_screenshots == 4, screenshots_of_stated_size == 8, screenshots_with_over_1_percent_pixels_differing_from_first_pixel == 8, screenshots_listed_in_run_report_with_blake3 == 8].
```
