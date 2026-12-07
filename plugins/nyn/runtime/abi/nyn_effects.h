/*
 * The Effect Executor's ABI: the records a Nyn program builds, the batch header
 * it hands over, and the one entry point that consumes one.
 *
 * This header is the *C expression* of the agreement `crates/nyn-effects`
 * states in Rust and spec §114 states in Nyn. It is the same kind of document
 * `runtime/nyn_runtime.h` is: not documentation of a contract, but the contract.
 * Every structure below is asserted against the layout that crate declares, with
 * C11 `_Static_assert`, so a disagreement fails to compile rather than becoming
 * a wrong answer at run time. `examples/abi/oracle.c` (removed, WG-2420) established that habit in
 * this repository and it is the right one here for the same reason: three
 * languages have to agree about these bytes.
 *
 * ---------------------------------------------------------------------------
 * Why this component exists at all
 * ---------------------------------------------------------------------------
 *
 * A Nyn source program has no data-dependent control flow (spec §110). Runtime
 * data selects data; it never selects code, and it never selects *whether an
 * effect-producing expression executes*. So a Nyn program describes an external
 * interaction as **data** — a record carrying an `active` mask, built
 * unconditionally for every candidate (spec §114) — and hands a run of them to
 * something outside the program. §116 says that something is the host, and that
 * the host is **not** constrained by §110: it branches and loops freely.
 *
 * This translation unit is that host component, in its smallest possible form.
 * `nyn_effect_dispatch` in `nyn_effects.c` holds the one conditional in the
 * whole system through which runtime data decides whether an external effect
 * occurs. Everything else here exists to make sure that conditional is reached
 * only with arguments somebody already checked.
 *
 * ---------------------------------------------------------------------------
 * What is deliberately absent
 * ---------------------------------------------------------------------------
 *
 * **There is no registration function.** The operation table is `static const`
 * and complete at compile time. A `nyn_effects_register(code, handler)` would be
 * precisely the hole this design exists to close: it would let a caller install
 * a callable and have it dispatched by runtime data, which is §110's forbidden
 * shape wearing this component's clothes. Adding an operation is editing a table
 * and recompiling — a link-time fact, which is the only kind of authority
 * `crates/nyn-effects` recognises.
 *
 * **There is no handler visible from outside.** Nothing declared here is or
 * returns a function pointer. The handler type is private to `nyn_effects.c`.
 *
 * **There is no policy.** This component performs the mechanical operation a
 * request names. It does not score devices, choose one, retry, cache, or hold
 * application state. If it grows any of those, they belong on the Nyn side,
 * where they are ordinary total data transformations.
 *
 * That sentence used to begin "It does not enumerate devices", and
 * `graphics-submission.create_device` made the shorter form necessary rather
 * than the rule weaker. It **does** enumerate, and only in order to *address*:
 * a request names a physical device by an index, because a handle is an address
 * and an address may not travel in a request payload word, so turning the index
 * into the handle `vkCreateDevice` takes is a step somebody has to perform and
 * the program cannot. Enumerating to address is mechanical; ranking, preferring
 * or picking would be policy, and none of those happens here. Which index is
 * always the program's decision, arriving as data.
 *
 * **The headless-clear rows narrow it twice more, and both narrowings are
 * written here rather than left to be inferred.**
 *
 * *Filtering is not ranking.* `graphics-submission.memory_types` reads a
 * physical device's memory properties and answers **which type indices satisfy
 * the property flags the request named**, as a bitmask. It does not answer which
 * one to use. Picking among the acceptable — the lowest set bit, the largest
 * heap, any rule at all — is the program's, and a row that answered "the best
 * type" would be ranking memory. The same line as enumerating-to-address, one
 * object over.
 *
 * *A constant the request has no word for is the operation's identity, not a
 * preference.* `create_image_2d` fills its request payload exactly, at eight
 * words of eight, so it cannot be told a mip count, a layer count, a sample
 * count or a sharing mode — and it supplies one two-dimensional,
 * single-sampled, single-mip, single-layer, exclusively-owned image whose
 * initial layout is undefined. That is what the operation *is*; a program
 * wanting a different image wants a different row, which is a change to
 * `NYN_EFFECT_PAYLOAD_WORDS`. The two recording rows that constrain the colour
 * aspect carry it in their **names** —
 * `graphics-submission.cmd_color_image_barrier` and
 * `..._cmd_copy_color_image_to_buffer` — precisely so the constraint cannot read
 * as a default this file chose. `VK_QUEUE_FAMILY_IGNORED` on a barrier and
 * offset 0 on a binding that allocated its own memory are not choices at all:
 * the first is what the specification requires of a barrier transferring no
 * ownership, and the second is the only offset an allocation dedicated to one
 * object can occupy.
 *
 * The test that has teeth here is negative and it is worth naming: **the batch
 * is the command stream.** A single `record_clear` row would have been this
 * component deciding what a frame contains. It is five rows instead, and which
 * commands are recorded is data the program produced.
 *
 * **The draw rows narrow it once more, and this is the sharpest case in the
 * table.** `graphics-submission.create_graphics_pipelines` fixes nine pieces of
 * pipeline state it has no payload word for — two stages with entry point
 * `main`, no vertex input, one colour attachment with no blending, no depth or
 * stencil, one sample, fill mode, line width 1.0, dynamic viewport and scissor,
 * no base pipeline — and that is a longer list than any other row supplies for
 * itself. It is admissible for the reason `create_image_2d`'s four are: the
 * payload is **full at 8 of 8**, so there is no word left to be told any of
 * them, and a program that wants blending or a vertex buffer wants a different
 * row rather than a wider meaning for this one. The list is written out twice —
 * here and in `crates/nyn-effects/src/operations_pipeline.rs` (removed in 70e592ec0) — and
 * `apps/nyn/tests/effect_draw.rs` (removed in 48125d6e3) compares the two, because a fixed choice
 * stated in one place is a fixed choice that becomes a preference.
 *
 * The same block's six recording rows are six and not one `record_draw`, for
 * the reason the clear's five are five. A program that binds a pipeline and sets
 * a scissor without drawing is describable here; so is one that draws twice.
 *
 * ---------------------------------------------------------------------------
 * Two failure systems, which must not blur
 * ---------------------------------------------------------------------------
 *
 * **An expected external outcome is a value.** "No compatible device", "file not
 * found", "socket empty" are `nyn_effect_failure` categories written into the
 * result record. Nyn has no exceptions (§58), no unwinding and no `?` (§110), so
 * a value is not merely the preferred shape — it is the only one.
 *
 * **A violated invariant is a trap.** A record whose reserved bytes are not
 * zero, whose operation code names nothing, or whose `active` byte is not a
 * `mask` is not a record. Those are `nyn_effect_defect`s and they end the
 * process. The two vocabularies share no representation and there is no
 * conversion between them in either direction, here or in `crates/nyn-effects`.
 *
 * ---------------------------------------------------------------------------
 * Target
 * ---------------------------------------------------------------------------
 *
 * x86_64-pc-windows-gnu (MinGW-W64), Microsoft x64 calling convention, the same
 * target `runtime/nyn_runtime.h` names. The layout asserts below require a
 * 64-bit pointer and an 8-byte-aligned `uint64_t`; nothing else about the
 * platform is assumed, and this file contains no platform header.
 */

#ifndef NYN_EFFECTS_H
#define NYN_EFFECTS_H

#include <stddef.h>
#include <stdint.h>

/* ------------------------------------------------------------------------ */
/* Shapes                                                                     */
/* ------------------------------------------------------------------------ */

/*
 * How many 8-byte words a request or result payload holds.
 *
 * Eight is a cap chosen so the *descriptors* an operation needs — handles,
 * ranges, offsets, small scalars — fit without indirection, while anything bulk
 * goes to the batch's byte arena. See `crates/nyn-effects/src/request.rs`.
 */
#define NYN_EFFECT_PAYLOAD_WORDS 8

/* A request and a result are the same stride, so a capture is a pair array. */
#define NYN_EFFECT_REQUEST_BYTES 96
#define NYN_EFFECT_RESULT_BYTES  96

/* Where in a Nyn program a request came from. Zero `unit` means unattributed. */
typedef struct {
    uint64_t unit;   /* an unseeded FNV-1a fingerprint of the module path */
    uint32_t line;   /* 1-based, matching the compiler's diagnostics (§99) */
    uint32_t column; /* 1-based */
} nyn_effect_origin;

/*
 * One described external interaction.
 *
 * `active` is spec §111's `mask`: a one-byte value that is zero or one, and
 * nothing else. A byte of 7 is not "true", it is a defect.
 *
 * No pointer appears in this record. A payload word that refers to bytes holds a
 * packed range into the batch's arena — offset in the low 32 bits, length in the
 * high 32 — never an address. That is what makes a batch position-independent,
 * and therefore comparable, recordable and replayable.
 */
typedef struct {
    uint64_t          id;
    nyn_effect_origin origin;
    uint32_t          operation;
    uint8_t           active;
    uint8_t           payload_words;
    uint16_t          reserved; /* must be zero */
    uint64_t          payload[NYN_EFFECT_PAYLOAD_WORDS];
} nyn_effect_request;

/*
 * What one request produced. One per request, always — including an inactive
 * one and including every request in a batch that was refused, so there is no
 * absence for a reader to handle.
 *
 * Success is not stored. It is `failure == NYN_EFFECT_FAILURE_NONE`, derived, so
 * a record cannot contradict itself. `native_code == 0` is not "nothing was
 * reported" either: `ERROR_SUCCESS` is zero and so is `VK_SUCCESS`, so the
 * presence of an answer is its own byte.
 */
typedef struct {
    uint64_t request;     /* the request id this answers */
    int64_t  native_code; /* the external system's own status, when known */
    uint64_t detail;      /* a packed arena range holding a message */
    uint32_t operation;   /* echoed, so a result read apart from its batch says what it is */
    uint8_t  failure;     /* a `nyn_effect_failure` */
    uint8_t  payload_words;
    uint8_t  native_known; /* 1 when `native_code` was reported at all */
    uint8_t  reserved;     /* must be zero */
    uint64_t payload[NYN_EFFECT_PAYLOAD_WORDS];
} nyn_effect_result;

/*
 * The six-field header handed across the boundary, and the handle table it
 * names.
 *
 * `handles` is the one field that is **not** `const`: it is where an operation
 * writes a subject it created and where it reads one it was given. Every payload
 * word that names an external subject holds a **slot number** into this table,
 * never an address, for the reason a byte range exists — all eight request
 * payload words are folded into the request's identity, and an address moves
 * between runs.
 *
 * The table is the **caller's** memory, handed over per call, exactly as the
 * result vector is. An executor that owned one would be holding writable state
 * in the privileged component, which the privilege audit (no gate: `effect_privilege_audit.rs` was removed in 48125d6e3)
 * refuses by reading the shipped object.
 *
 * Nothing here is fingerprinted or compared: the header holds two addresses and
 * the table holds as many as it has slots, and none of them reaches an identity.
 */
typedef struct {
    const nyn_effect_request *requests;
    uint64_t                  request_count;
    const uint8_t            *bytes;
    uint64_t                  byte_count;
    uint64_t                 *handles;
    uint64_t                  handle_count;
} nyn_effect_batch;

/*
 * The step's input and output ABI (`crates/nyn-effects/src/program.rs`,
 * `docs/pure-nyn.md` §5.2). One envelope serves both the command array a step
 * returns and the event array a host delivers. The bytes it names live in a
 * separate byte region; the header holds only a range into it.
 */
#define NYN_PROGRAM_ENVELOPE_BYTES 24

typedef struct {
    uint32_t family;         /* the command or event family */
    uint32_t kind;           /* the member of that family */
    uint64_t identity;       /* the producer's request identity; zero is "none" */
    uint32_t payload_offset; /* start of the bytes in the byte region */
    uint32_t payload_length; /* number of those bytes */
} nyn_program_envelope;

/* ------------------------------------------------------------------------ */
/* The layout assertions, which are the agreement                             */
/* ------------------------------------------------------------------------ */

_Static_assert(sizeof(void *) == 8, "the effect ABI is a 64-bit ABI");

_Static_assert(sizeof(nyn_effect_origin) == 16, "nyn_effect_origin is 16 bytes");
_Static_assert(offsetof(nyn_effect_origin, unit) == 0, "origin.unit at 0");
_Static_assert(offsetof(nyn_effect_origin, line) == 8, "origin.line at 8");
_Static_assert(offsetof(nyn_effect_origin, column) == 12, "origin.column at 12");

_Static_assert(sizeof(nyn_effect_request) == NYN_EFFECT_REQUEST_BYTES,
               "a request is 96 bytes");
_Static_assert(_Alignof(nyn_effect_request) == 8, "a request is 8-aligned");
_Static_assert(offsetof(nyn_effect_request, id) == 0, "request.id at 0");
_Static_assert(offsetof(nyn_effect_request, origin) == 8, "request.origin at 8");
_Static_assert(offsetof(nyn_effect_request, operation) == 24, "request.operation at 24");
_Static_assert(offsetof(nyn_effect_request, active) == 28, "request.active at 28");
_Static_assert(offsetof(nyn_effect_request, payload_words) == 29, "request.payload_words at 29");
_Static_assert(offsetof(nyn_effect_request, reserved) == 30, "request.reserved at 30");
_Static_assert(offsetof(nyn_effect_request, payload) == 32, "request.payload at 32");

_Static_assert(sizeof(nyn_effect_result) == NYN_EFFECT_RESULT_BYTES, "a result is 96 bytes");
_Static_assert(_Alignof(nyn_effect_result) == 8, "a result is 8-aligned");
_Static_assert(offsetof(nyn_effect_result, request) == 0, "result.request at 0");
_Static_assert(offsetof(nyn_effect_result, native_code) == 8, "result.native_code at 8");
_Static_assert(offsetof(nyn_effect_result, detail) == 16, "result.detail at 16");
_Static_assert(offsetof(nyn_effect_result, operation) == 24, "result.operation at 24");
_Static_assert(offsetof(nyn_effect_result, failure) == 28, "result.failure at 28");
_Static_assert(offsetof(nyn_effect_result, payload_words) == 29, "result.payload_words at 29");
_Static_assert(offsetof(nyn_effect_result, native_known) == 30, "result.native_known at 30");
_Static_assert(offsetof(nyn_effect_result, reserved) == 31, "result.reserved at 31");
_Static_assert(offsetof(nyn_effect_result, payload) == 32, "result.payload at 32");

_Static_assert(sizeof(nyn_effect_request) == sizeof(nyn_effect_result),
               "a capture of requests and results strides evenly");
_Static_assert(sizeof(nyn_effect_batch) == 48, "the batch header is six 8-byte fields");

_Static_assert(sizeof(nyn_program_envelope) == NYN_PROGRAM_ENVELOPE_BYTES,
               "a program envelope is 24 bytes");
_Static_assert(_Alignof(nyn_program_envelope) == 8, "a program envelope is 8-aligned");
_Static_assert(offsetof(nyn_program_envelope, family) == 0, "envelope.family at 0");
_Static_assert(offsetof(nyn_program_envelope, kind) == 4, "envelope.kind at 4");
_Static_assert(offsetof(nyn_program_envelope, identity) == 8, "envelope.identity at 8");
_Static_assert(offsetof(nyn_program_envelope, payload_offset) == 16,
               "envelope.payload_offset at 16");
_Static_assert(offsetof(nyn_program_envelope, payload_length) == 20,
               "envelope.payload_length at 20");

/*
 * The event queue a step's results are written into (`docs/pure-nyn.md` §5.2,
 * spec §151.6): the events the host hands to the next step. Like the batch's
 * handle table it is the **caller's** memory, handed over per call, so the
 * executor keeps no writable state between calls.
 *
 * `events` holds `capacity` headers, `count` of them in use. `bytes` holds
 * `byte_capacity` bytes, `byte_count` of them in use; an event's payload is a
 * range into that region exactly as a command's payload is a range into the
 * step's.
 */
typedef struct {
    nyn_program_envelope *events;
    uint32_t              capacity;
    uint32_t              count;
    uint8_t              *bytes;
    uint32_t              byte_capacity;
    uint32_t              byte_count;
} nyn_program_queue;

/*
 * The kind a command answers with when its family has no handler in this build:
 * the `unsupported` outcome (spec §117), an expected external outcome and so a
 * value rather than a trap. It is reserved in every family, so no family numbers
 * one of its own kinds with it.
 */
#define NYN_PROGRAM_KIND_UNSUPPORTED 0xFFFFFFFFu

/*
 * The family codes. ONE table, stated in `crates/nyn-effects/src/program.rs`
 * (`FAMILY_CODES`) and mirrored, number for number, in `runtime/nyn_runtime.h`.
 * `crates/nyn-effects/src/program.rs`'s test reads both headers and fails when
 * any copy disagrees. Code 0 is reserved and is never dispatched: a zeroed
 * envelope names it, and a command that names it is a defect, exactly as
 * operation 0 is. Codes 1 to 9 are the families of spec §151.4 in table order;
 * code 9 (stop) is the host's own and is never sent to this executor. The two
 * test-only families sit outside that range. A family this build does not hold
 * a row for traps as `unknown-operation`; a row whose handler is `NULL` answers
 * `NYN_PROGRAM_KIND_UNSUPPORTED`.
 */
#define NYN_PROGRAM_FAMILY_RESERVED 0u
#define NYN_PROGRAM_FAMILY_TIME 1u
#define NYN_PROGRAM_FAMILY_INPUT 2u
#define NYN_PROGRAM_FAMILY_WINDOW 3u
#define NYN_PROGRAM_FAMILY_FILE 4u
#define NYN_PROGRAM_FAMILY_RENDER 5u
#define NYN_PROGRAM_FAMILY_WRITE 6u
#define NYN_PROGRAM_FAMILY_NETWORK 7u
#define NYN_PROGRAM_FAMILY_AUDIO 8u
#define NYN_PROGRAM_FAMILY_STOP 9u
/*
 * Host-owned storage (WG-2681). A record of this family, in a command batch, names a state-heap block
 * the program handed to the host with the command that precedes it: payload u64 address, u64 length
 * (16 bytes). The host releases it with nyn_buffer_release(address, length, NYN_ARENA_STATE) once the
 * list is performed or refused. Executors never see these records. A block the host hands to the program
 * travels the other way, by a reply that names it; the program takes it over and the host never releases it.
 */
#define NYN_PROGRAM_FAMILY_OWNED 10u
/*
 * The device family (code 11, `executors/effect/nyn_effect_device_stream.h`): replays a recorded device command stream
 * on Vulkan. Contract: `docs/map/device-stream.md` and `device-stream-2.md`. Commands (kind 1 to 7) are DS_LOAD,
 * DS_RUN, DS_RESET, DS_READBACK, DS_READBACK_FILE, DS_HASH, DS_CLOSE; replies (kind 11 to 18) are DS_LOADED, DS_RAN,
 * DS_RESET_DONE, DS_BYTES, DS_FILED, DS_HASHED, DS_CLOSED, DS_FAILED. Payload and reply words are in section 6 of the
 * contract; a reply word is a little-endian u64.
 */
#define NYN_PROGRAM_FAMILY_DEVICE 11u
/*
 * The inspect family (code 12, docs/inspect.md): a `nyn inspect` request the runtime delivers to a step (kind 1) and
 * the program's answer (kind 2: u32 status, then text). The runtime reads the answers itself; executors skip them.
 */
#define NYN_PROGRAM_FAMILY_INSPECT 12u

/* The device family's kinds: commands 1 to 7, replies 11 to 18 (a reply is never a request). */
#define NYN_DS_KIND_LOAD          1u
#define NYN_DS_KIND_RUN           2u
#define NYN_DS_KIND_RESET         3u
#define NYN_DS_KIND_READBACK      4u
#define NYN_DS_KIND_READBACK_FILE 5u
#define NYN_DS_KIND_HASH          6u
#define NYN_DS_KIND_CLOSE         7u

#define NYN_DS_KIND_LOADED        11u
#define NYN_DS_KIND_RAN           12u
#define NYN_DS_KIND_RESET_DONE    13u
#define NYN_DS_KIND_BYTES         14u
#define NYN_DS_KIND_FILED         15u
#define NYN_DS_KIND_HASHED        16u
#define NYN_DS_KIND_CLOSED        17u
#define NYN_DS_KIND_FAILED        18u

/*
 * Playable replay (`docs/map/device-stream-2.md`, "Playable replay"): commands 20 to 26, replies 30 to 35.
 * DS_WRITE writes bytes into a buffer, DS_OVERRIDE and DS_OVERRIDE_CLEAR mark byte ranges whose recorded writes a run
 * skips, DS_REWIND sets the run cursor back to command 0 without restoring the snapshot, DS_PRESENT_OPEN,
 * DS_PRESENT and DS_PRESENT_CLOSE show a texture in a window of the window family.
 */
#define NYN_DS_KIND_WRITE          20u
#define NYN_DS_KIND_OVERRIDE       21u
#define NYN_DS_KIND_OVERRIDE_CLEAR 22u
#define NYN_DS_KIND_REWIND         23u
#define NYN_DS_KIND_PRESENT_OPEN   24u
#define NYN_DS_KIND_PRESENT        25u
#define NYN_DS_KIND_PRESENT_CLOSE  26u
/*
 * DS_WRITE_OWNED (27): DS_WRITE for a block of any size. The payload is `u64 session; u32 resource; u32 0;
 * u64 byte_offset; u64 address; u64 length` (40 bytes): the bytes are not in the batch but in a host-owned block the
 * descriptor names (the family-10 mechanism of WG-2681, as PRESENT_PIXELS_REF), which the host releases after the
 * command list. Answered by DS_WRITTEN.
 */
#define NYN_DS_KIND_WRITE_OWNED    27u
/*
 * DS_RUN_STREAM (28): run a program-supplied command stream against a session. The payload is the DS_WRITE_OWNED
 * layout, 40 bytes: `u64 session; u32 0; u32 0; u64 0; u64 address; u64 length`, the stream being the host-owned block
 * (records only, the commands.bin record layout, no file header). The session's cursor is not moved. Answered by
 * DS_RAN (12): `session; records run; submits run; gpu_nanoseconds`.
 */
#define NYN_DS_KIND_RUN_STREAM     28u

#define NYN_DS_KIND_WRITTEN         30u
#define NYN_DS_KIND_OVERRIDDEN      31u
#define NYN_DS_KIND_REWOUND         32u
#define NYN_DS_KIND_PRESENT_OPENED  33u
#define NYN_DS_KIND_PRESENTED       34u
#define NYN_DS_KIND_PRESENT_CLOSED  35u

/*
 * Program-defined sessions (`device-stream-2.md`, "Program-defined sessions"): commands 36 to 39, reply 40.
 * DS_OPEN opens an empty session on the device, DS_DEFINE builds one table of it (resources, pipelines, bind groups)
 * from a host-owned block in exactly the recording's file layout, DS_WRITE_TEXTURE_OWNED uploads texels, and
 * DS_UPLOAD_FROM_FILE reads a byte range of a file straight into a buffer or a whole texture. DS_OPEN is answered by
 * DS_LOADED (11), the two uploads by DS_WRITTEN (30), DS_DEFINE by DS_DEFINED (40).
 */
#define NYN_DS_KIND_OPEN                36u
#define NYN_DS_KIND_DEFINE              37u
#define NYN_DS_KIND_WRITE_TEXTURE_OWNED 38u
#define NYN_DS_KIND_UPLOAD_FROM_FILE    39u

#define NYN_DS_KIND_DEFINED             40u
/* DS_PROBE (WG-5830): configures the A/B probe of a session; answered by DS_PROBED (u64 session, u64 alternative
 * pipelines built, u64 probed files). Its payload: u64 session, u32 out_dir length, out_dir, u32 probe_dir length,
 * probe_dir, then the probed file names, each u32 length and bytes, to the end of the payload. */
#define NYN_DS_KIND_PROBE               41u
/*
 * Frames in flight (WG-5998). DS_OPEN may end with one more `u32 flags` after its two strings (absent = 0); bit 0,
 * NYN_DS_OPEN_FLIGHT, opens the session with two frames in flight: DS_RUN_STREAM submits and returns without waiting, host
 * writes and uploads of a frame are recorded into the frame's one command buffer, and DS_RAN reports the GPU span of the
 * newest frame already collected (a frame or two behind). DS_TAIL (44) names bytes of a buffer to copy at the end of the
 * next run: `u64 session; u32 resource; u32 0; u64 byte_offset; u64 length` (32 bytes), answered by DS_WRITTEN (30:
 * session, resource, offset, length); a later DS_READBACK of bytes inside the range is answered from that copy once the
 * run's fence has signalled, with no GPU work. Without the flag every command behaves exactly as before; DS_TAIL on a
 * session without it is refused `bad_state`.
 */
#define NYN_DS_OPEN_FLIGHT              1u
#define NYN_DS_KIND_TAIL                44u
#define NYN_DS_KIND_PROBED              42u
#define NYN_PROGRAM_FAMILY_TEST_LINKED 0xF0000001u
#define NYN_PROGRAM_FAMILY_TEST_UNLINKED 0xF0000002u
#define NYN_PROGRAM_TEST_KIND_ECHO 0u

/*
 * The write family (code NYN_PROGRAM_FAMILY_WRITE = 6): writes bytes to the
 * process's standard streams. Its one command kind is NYN_PROGRAM_WRITE_KIND_WRITE.
 *
 *   command payload: uint32 stream, little-endian (1 = stdout, 2 = stderr),
 *                    then the bytes to write (payload_length - 4 of them).
 *   success:         no event. The bytes are written and nothing is answered.
 *   failure event:   kind NYN_PROGRAM_WRITE_KIND_FAILED, identity echoed, empty
 *                    payload (4 bytes, the u32 stream, when the text is refused). Answered when the
 *                    bytes are not well-formed UTF-8 (nothing is written), the stream is neither 1 nor 2, the
 *                    payload is shorter than its 4-byte stream field, the command
 *                    kind is not WRITE, or the C library reports a failed write.
 */
#define NYN_PROGRAM_WRITE_KIND_WRITE 0u
#define NYN_PROGRAM_WRITE_KIND_FAILED 1u
#define NYN_PROGRAM_WRITE_STREAM_STDOUT 1u
#define NYN_PROGRAM_WRITE_STREAM_STDERR 2u
/*
 * The file family (`NYN_PROGRAM_FAMILY_FILE`, handled in `nyn_effect_file.h`).
 * Every command's reply carries the command's family, kind and identity.
 *
 * Command payloads (the bytes the envelope names):
 *   NYN_FILE_KIND_READ     the path's UTF-8 bytes
 *   NYN_FILE_KIND_WRITE    u32 path_length (little-endian), the path's UTF-8 bytes,
 *                          then the file's bytes to the end of the payload
 *   NYN_FILE_KIND_REPLACE  the same layout as WRITE; the bytes take the path's place
 *                          atomically, or the path keeps what it held
 *   NYN_FILE_KIND_CREATE_WRITE
 *                          the same layout as WRITE, but the path's missing parent
 *                          directories are created first (`file_write` in Nyn). A
 *                          directory that cannot be created is not itself reported:
 *                          the write that follows reports it as NOT_FOUND or DENIED.
 *
 * Reply payloads, all little-endian:
 *   u32 status    one of NYN_FILE_STATUS_*
 *   u32 os_error  the system's code when one is known, else 0
 *   then, for a successful READ only, the file's bytes; WRITE, REPLACE and
 *   CREATE_WRITE replies end after the eight header bytes.
 *
 * An unknown kind answers NYN_PROGRAM_KIND_UNSUPPORTED and runs nothing.
 */
#define NYN_FILE_KIND_READ 0u
#define NYN_FILE_KIND_WRITE 1u
#define NYN_FILE_KIND_REPLACE 2u
#define NYN_FILE_KIND_CREATE_WRITE 3u
/*
 * By-reference forms (the wire's `save_write`, `save_read`, `file_write`; WG-2681). The bytes are not
 * in the payload: the payload ends with a 16-byte descriptor, u64 address then u64 length, naming storage
 * the host releases after the command (NYN_PROGRAM_FAMILY_OWNED). A READ_REF reply is u32 status,
 * u32 os_error, and for a successful read a descriptor naming host storage (a state-heap block) that the
 * program's decode takes over as a Buffer it owns; the host never releases it. REPLACE_REF and
 * CREATE_WRITE_REF reply with the same kinds as REPLACE and CREATE_WRITE.
 */
#define NYN_FILE_KIND_READ_REF 4u
#define NYN_FILE_KIND_REPLACE_REF 5u
#define NYN_FILE_KIND_CREATE_WRITE_REF 6u
/*
 * The wire's `file_read`: a READ_REF of any path the program names (relative to the host's working
 * directory, or absolute), where `save_read` names a slot's path. The payload is the path, the reply is
 * a READ_REF reply, and it is answered with this kind rather than READ_REF's, so the program's decode
 * tells a file read (`file_loaded`) from a save read (`save_loaded`) by the record alone.
 */
#define NYN_FILE_KIND_READ_PATH_REF 7u
/*
 * The wire's `read_pack(id, path, range)` (WG-5815): a ranged read of `path`. The payload is the offset (u64),
 * the length (u64), then the path (the rest of the payload). The reply is a READ_REF-shaped reply (u32 status,
 * u32 os_error, then a descriptor of the block holding exactly `length` bytes), answered with this kind.
 * A range above NYN_FILE_RANGE_LIMIT is TOO_LARGE; one that ends past the file's last byte is OUT_OF_RANGE.
 */
#define NYN_FILE_KIND_READ_RANGE_REF 8u
/*
 * The wire's `file_write_at(id, path, offset, bytes)`: a ranged write of `bytes` into `path`, so a file larger than
 * one write can carry is written a piece at a time (a pak is written header first, then each blob at its offset).
 * The payload is u32 path_length, the path's UTF-8 bytes, u64 offset, then the 16-byte descriptor (u64 address,
 * u64 length) of host storage the host releases after the command (NYN_PROGRAM_FAMILY_OWNED). The file is
 * opened for update, not truncated, and created (with its missing parent directories) when it does not exist; the
 * bytes land at `offset` with 64-bit seeks. The reply is CREATE_WRITE's (u32 status, u32 os_error), so the wire
 * decodes it as `file_written`. A length above NYN_FILE_READ_LIMIT is TOO_LARGE; nothing is written for it.
 */
#define NYN_FILE_KIND_WRITE_AT_REF 9u
/*
 * The wire's `read_pack_async(id, path, range)` (WG-6055): `read_pack`'s payload, read on a reader thread
 * (`nyn_effect_file_async.h`). Nothing is answered in the step that sends it; the READ_RANGE_REF reply (kind 8) comes
 * with the events of the first step after the read finished.
 */
#define NYN_FILE_KIND_READ_RANGE_ASYNC 10u
#define NYN_FILE_DESCRIPTOR_BYTES 16u

#define NYN_FILE_STATUS_OK 0u
#define NYN_FILE_STATUS_NOT_FOUND 1u
#define NYN_FILE_STATUS_DENIED 2u
#define NYN_FILE_STATUS_DISK_FULL 3u
#define NYN_FILE_STATUS_OTHER 4u       /* os_error holds the system's code */
#define NYN_FILE_STATUS_BAD_PATH 5u    /* empty, not UTF-8, or longer than the path limit */
#define NYN_FILE_STATUS_TOO_LARGE 6u   /* a read's bytes do not fit the reply */
#define NYN_FILE_STATUS_OUT_OF_RANGE 7u /* a ranged read's range ends past the file's last byte */
/*
 * The device open and close members of the render family (code 5). Commands and
 * events share the family, so their kinds are numbered apart: a reply is never
 * mistaken for a request.
 *
 * NYN_GPU_KIND_OPEN takes NYN_GPU_OPEN_BYTES of payload: six little-endian 64-bit
 * words, in this order: instance layer mask, instance extension mask, API version,
 * physical device index, queue family index, device extension mask. Each mask is a
 * bit pattern over the closed name table its handler holds, so a program can only
 * name what that table spells.
 *
 * NYN_GPU_KIND_CLOSE takes NYN_GPU_CLOSE_BYTES: the handle NYN_GPU_KIND_OPENED named.
 *
 * Replies, every word little-endian 64-bit:
 *   NYN_GPU_KIND_OPENED  handle; instance native code; device native code
 *   NYN_GPU_KIND_FAILED  phase (NYN_GPU_PHASE_*); failure category (a
 *                        nyn_effect_failure value); native code; handle (zero when
 *                        none was made)
 *   NYN_GPU_KIND_CLOSED  handle; objects released (the device, its instance, and every
 *                        render object still alive on that device); device-wait native code
 *
 * Render objects: shader modules and pipelines (kinds 20 to 25). They are created on
 * an open device, named by the program by an integer handle, and cached by content:
 * creating the same object again returns the handle of the first and reports a cache
 * hit. Every create takes one reference and every destroy releases one; the object is
 * destroyed when the last reference goes. Close releases what the device still holds.
 * Handles come from a counter shared by both object kinds and are never reused.
 *
 *   NYN_GPU_KIND_SHADER_MODULE_CREATE (20)  u64 device handle, then the SPIR-V bytes
 *                                           (payload_length - 8: a non-zero multiple of
 *                                           4). The bytes are not inspected beyond that.
 *   NYN_GPU_KIND_PIPELINE_CREATE (21)       NYN_GPU_PIPELINE_BYTES, laid out below.
 *   NYN_GPU_KIND_OBJECT_DESTROY (22)        u64 handle of a shader module or pipeline.
 *   NYN_GPU_KIND_SHADER_MODULE_CREATED (23) u64 handle, u64 cache hit (1 when the handle
 *                                           is the one an earlier identical create made).
 *   NYN_GPU_KIND_PIPELINE_CREATED (24)      u64 handle, u64 cache hit, as above.
 *   NYN_GPU_KIND_OBJECT_DESTROYED (25)      u64 handle.
 *
 * A refusal, a missing handle or a failed Vulkan call answers NYN_GPU_KIND_FAILED with
 * the phase below. Kinds 26 to 29 are reserved for this family. Kinds 30 and 31 are the
 * frame submission (documented after the resource family); kinds 32 to 39 are reserved.
 *
 * The pipeline description is NYN_GPU_PIPELINE_WORDS little-endian u64 words. Every
 * word past the ones a description uses must be zero, so one description has exactly
 * one encoding and one cache key:
 *
 *   word  0  device handle
 *   word  1  kind: NYN_GPU_PIPELINE_COMPUTE (0) or NYN_GPU_PIPELINE_GRAPHICS (1)
 *   word  2  stage module: the compute shader, or the graphics vertex shader
 *   word  3  graphics fragment shader module; zero for compute
 *   word  4  push-constant range count, 0 to 4
 *   word  5  colour attachment count, 0 to 4 (graphics only)
 *   words 6-9  colour attachment formats, VkFormat in the low 32 bits, one per used slot
 *   word 10  depth attachment format, VkFormat; zero for no depth attachment
 *   word 11  depth state: bit 0 depth test, bit 1 depth write, bits 8-15 VkCompareOp.
 *            Zero when there is no depth attachment.
 *   word 12  primitive topology (VkPrimitiveTopology, 0 to 10)
 *   word 13  cull mode (VkCullModeFlags, 0 to 3)
 *   word 14  front face (VkFrontFace, 0 or 1)
 *   word 15  vertex stride in bytes, binding 0; zero when there are no attributes
 *   word 16  vertex attribute count, 0 to NYN_GPU_PIPE_ATTRIBUTE_MAX (9)
 *   words 17-20  push-constant ranges, one per used slot: bits 0-15 offset, bits 16-31
 *            size, bits 32-63 stage flags. Offset and size are multiples of four, the
 *            range lies within NYN_GPU_PIPE_PUSH_BYTES, and two ranges may not overlap.
 *            The stage flags must lie within the pipeline's stages: VERTEX|FRAGMENT for
 *            graphics, COMPUTE for compute.
 *   words 21-28  vertex attributes 0 to 7, one per used slot: bits 0-15 location, bits 16-31
 *            offset within the stride, bits 32-63 VkFormat (non-zero). Every attribute
 *            reads binding 0 at vertex rate.
 *   word 38  the ninth vertex attribute (slot 8), as the words 21-28; zero when the count is 8 or less.
 *            (The words 29 to 37 keep their places; the description grew by this one word.)
 *   words 39-42  binding entries 8 to 11, the entry i at word NYN_GPU_PIPE_ENTRY_WORD(i) (39 + i - 8), in the
 *            table below; zero unless the count exceeds 8. The description grew by these four words.
 *   word 29  binding count, 0 to NYN_GPU_PIPE_BINDING_MAX (12): the used entries of words 30 to 37 and 39 to 42.
 *            Compute and graphics alike.
 *   words 30-37  binding entries, entry i at word 30 + i, the pass's binding i (a draw or a
 *            dispatch names its resource handles in that order). One word per entry:
 *              bits 0-7    binding number within its descriptor set
 *              bits 8-15   descriptor set: 0 or 1 (NYN_GPU_PIPE_SET_MAX)
 *              bits 16-23  kind: NYN_GPU_BIND_STORAGE_BUFFER (0), NYN_GPU_BIND_UNIFORM_BUFFER (1),
 *                          NYN_GPU_BIND_SAMPLED_LINEAR (2: a sampled image read through the device's
 *                          linear-clamp sampler, a combined image sampler), NYN_GPU_BIND_SAMPLED_NEAREST
 *                          (3: the same through the nearest-clamp sampler), NYN_GPU_BIND_STORAGE_IMAGE (4)
 *                          or NYN_GPU_BIND_SAMPLED_SAMPLES (5: a four-sample image read sample by sample, a
 *                          combined image sampler of a `sampler2DMS`, through the nearest-clamp sampler).
 *                          Kinds 2, 3, 4, 7 and 8 take one-sample images, kind 5 four-sample ones.
 *                          NYN_GPU_BIND_SAMPLED_COMPARE (6) reads a one-sample depth image (D32_SFLOAT) through
 *                          the device's comparison sampler (LESS_OR_EQUAL, linear, clamped), a combined image
 *                          sampler of a `sampler2DShadow`: a texel passes when the reference is at or before it.
 *                          NYN_GPU_BIND_SAMPLED_MATERIAL (7) reads a one-sample colour image of any layers and
 *                          levels through the material sampler: linear magnification and minification, linear
 *                          between mip levels, REPEAT on u, v and w, anisotropic up to the device's
 *                          maxSamplerAnisotropy. The device must enable samplerAnisotropy: a pipeline naming
 *                          kind 7 on a device without it is refused with NYN_GPU_PHASE_PIPELINE and REJECTED.
 *                          NYN_GPU_BIND_SAMPLED_LINEAR_MIP (8) reads a one-sample colour image of any levels
 *                          through the trilinear sampler clamped to its edges, with no anisotropy.
 *              bits 24-31  shader stages: NYN_GPU_STAGE_VERTEX (1), NYN_GPU_STAGE_FRAGMENT (2),
 *                          NYN_GPU_STAGE_COMPUTE (4): a non-empty subset of the pipeline's stages
 *              bit 32      writable: a storage buffer or storage image the pass may write
 *            Two entries may not name the same set and binding number. A used entry is never zero
 *            (its stages are non-empty); the words past the count are zero.
 *
 * A compute description names only word 2, words 29 to 37 and the push-constant ranges. A graphics one
 * needs word 3, and at least one colour format or a depth format. Anything the table
 * above does not allow is refused with NYN_GPU_PHASE_PIPELINE and REJECTED, and no
 * Vulkan call is made. The entry point is "main". The descriptor set layouts are the entries' sets:
 * one VkDescriptorSetLayout for set 0 and one for set 1, each with the entries of that set.
 *
 * The failure reply's four words are phase, failure category, native code and handle
 * (zero when none), as for NYN_GPU_KIND_OPEN and CLOSE.
 */
#define NYN_GPU_KIND_OPEN      1u
#define NYN_GPU_KIND_CLOSE     2u
#define NYN_GPU_KIND_OPENED    3u
#define NYN_GPU_KIND_FAILED    4u
#define NYN_GPU_KIND_CLOSED    5u
#define NYN_GPU_KIND_SHADER_MODULE_CREATE  20u
#define NYN_GPU_KIND_PIPELINE_CREATE       21u
#define NYN_GPU_KIND_OBJECT_DESTROY        22u
#define NYN_GPU_KIND_SHADER_MODULE_CREATED 23u
#define NYN_GPU_KIND_PIPELINE_CREATED      24u
#define NYN_GPU_KIND_OBJECT_DESTROYED      25u
#define NYN_GPU_OPEN_BYTES     48u
#define NYN_GPU_CLOSE_BYTES    8u
#define NYN_GPU_PHASE_INSTANCE 0u
#define NYN_GPU_PHASE_DEVICE   1u
#define NYN_GPU_PHASE_CLOSE    2u
#define NYN_GPU_PHASE_SHADER_MODULE 3u
#define NYN_GPU_PHASE_PIPELINE      4u
#define NYN_GPU_PHASE_DESTROY       5u
#define NYN_GPU_PHASE_SUBMIT        6u /* the submission as a whole: its objects, the queue, the wait */
#define NYN_GPU_PHASE_PASS          7u /* one pass refused before anything was recorded; word 4 is its index */

#define NYN_GPU_PIPELINE_COMPUTE  0u
#define NYN_GPU_PIPELINE_GRAPHICS 1u
#define NYN_GPU_PIPELINE_WORDS    43u
#define NYN_GPU_PIPELINE_BYTES    (NYN_GPU_PIPELINE_WORDS * 8u)
#define NYN_GPU_PIPE_DEVICE       0u
#define NYN_GPU_PIPE_KIND         1u
#define NYN_GPU_PIPE_MODULE_A     2u
#define NYN_GPU_PIPE_MODULE_B     3u
#define NYN_GPU_PIPE_PUSH_COUNT   4u
#define NYN_GPU_PIPE_COLOUR_COUNT 5u
#define NYN_GPU_PIPE_COLOUR0      6u
#define NYN_GPU_PIPE_DEPTH_FORMAT 10u
#define NYN_GPU_PIPE_DEPTH_STATE  11u
#define NYN_GPU_PIPE_TOPOLOGY     12u
#define NYN_GPU_PIPE_CULL_MODE    13u
#define NYN_GPU_PIPE_FRONT_FACE   14u
#define NYN_GPU_PIPE_STRIDE       15u
#define NYN_GPU_PIPE_ATTRIBUTES   16u
#define NYN_GPU_PIPE_PUSH0        17u
#define NYN_GPU_PIPE_ATTRIBUTE0   21u
#define NYN_GPU_PIPE_COLOUR_MAX   4u
#define NYN_GPU_PIPE_PUSH_MAX     4u
#define NYN_GPU_PIPE_ATTRIBUTE_MAX 9u
#define NYN_GPU_PIPE_ATTRIBUTE_INLINE 8u  /* attributes 0 to 7 are words 21 to 28; the ninth is word 38 */
#define NYN_GPU_PIPE_ATTRIBUTE8   38u
#define NYN_GPU_PIPE_PUSH_BYTES   128u
#define NYN_GPU_DEPTH_TEST        0x1u
#define NYN_GPU_DEPTH_WRITE       0x2u
#define NYN_GPU_DEPTH_COMPARE_SHIFT 8u
#define NYN_GPU_PIPE_BINDINGS     29u
#define NYN_GPU_PIPE_BINDING_MAX  12u
#define NYN_GPU_PIPE_ENTRY_INLINE 8u  /* entries 0 to 7 are words 30 to 37; entries 8 to 11 are words 39 to 42 */
#define NYN_GPU_PIPE_ENTRY8       39u
#define NYN_GPU_PIPE_ENTRY_WORD(i) \
    ((i) < NYN_GPU_PIPE_ENTRY_INLINE ? NYN_GPU_PIPE_ENTRY0 + (i) : NYN_GPU_PIPE_ENTRY8 + ((i) - NYN_GPU_PIPE_ENTRY_INLINE))
#define NYN_GPU_PIPE_ENTRY0       30u  /* binding entry i at word 30 + i */
#define NYN_GPU_PIPE_SET_MAX      1u   /* descriptor sets 0 and 1 */
#define NYN_GPU_BIND_STORAGE_BUFFER  0u
#define NYN_GPU_BIND_UNIFORM_BUFFER  1u
#define NYN_GPU_BIND_SAMPLED_LINEAR  2u
#define NYN_GPU_BIND_SAMPLED_NEAREST 3u
#define NYN_GPU_BIND_STORAGE_IMAGE   4u
#define NYN_GPU_BIND_SAMPLED_SAMPLES 5u
#define NYN_GPU_BIND_SAMPLED_COMPARE 6u
#define NYN_GPU_BIND_SAMPLED_MATERIAL   7u /* a one-sample colour image through the material sampler (anisotropic, REPEAT) */
#define NYN_GPU_BIND_SAMPLED_LINEAR_MIP 8u /* a one-sample colour image through the trilinear clamp sampler */
#define NYN_GPU_BIND_KIND_MAX        8u
#define NYN_GPU_STAGE_VERTEX         1u
#define NYN_GPU_STAGE_FRAGMENT       2u
#define NYN_GPU_STAGE_COMPUTE        4u
#define NYN_GPU_BIND_ACCESS_READ     1u   /* a binding's access in a pass record: read */
#define NYN_GPU_BIND_ACCESS_WRITE    2u   /* a binding's access in a pass record: written */

/*
 * Resources of an open device (render family kinds 10 to 19; kinds 20 to 29 belong to
 * the pipeline commands). The shape follows `docs/pure-gpu.md` section 3 and
 * `libraries/gpu/pending/handles.nyn` (removed in 303f5cf63): a resource is named by an integer handle the
 * program chose, and the executor maps that handle to its own buffer or image. No Vulkan
 * handle, address or memory type index is ever chosen by, or shown to, the program.
 *
 * Commands. Every word is a little-endian 64-bit integer. `device` is the handle
 * NYN_GPU_KIND_OPENED named. `resource` is the program's handle; the executor requires
 * each new one to be **strictly greater than every resource handle it has created before**,
 * so a handle is never reused and a stale one names nothing. Zero is refused.
 *
 *   NYN_GPU_KIND_CREATE_BUFFER (10), 32 bytes:
 *       device, resource, size in bytes (1 .. the device's limits.maxStorageBufferRange, read when the
 *       device opened), usage mask
 *   NYN_GPU_KIND_CREATE_IMAGE  (11), 48 bytes:
 *       device, resource, format code (NYN_GPU_FORMAT_*), width, height, mask. The mask is the
 *       usage in its low word, with mip levels - 1 in bits 32 to 39, array layers - 1 in bits
 *       40 to 47 and samples - 1 in bits 48 to 55 (a zero lane is one level, one layer or one
 *       sample, so a mask with no lanes is as before). The samples are 1 or 4
 *       (NYN_GPU_IMAGE_SAMPLES_FOUR); a four-sample image has one level and one layer, carries
 *       COLOUR_ATTACHMENT or DEPTH_ATTACHMENT, and takes no texels: it is never uploaded, read back,
 *       copied or presented. A draw renders into it, and a later draw reads it sample by sample
 *       through a NYN_GPU_BIND_SAMPLED_SAMPLES binding.
 *   NYN_GPU_KIND_UPLOAD        (12), 32 + N bytes:
 *       device, resource, byte offset into the resource, N (1 .. NYN_GPU_TRANSFER_MAX_BYTES),
 *       then exactly N bytes of data. The data is the command's payload after its
 *       32-byte header. The bytes are written into a host-visible staging buffer, copied
 *       into the resource with one `cmd_copy_buffer`, and the copy is waited for before the
 *       reply. The resource must carry NYN_GPU_BUFFER_USAGE_TRANSFER_DST and be a buffer.
 *       An **image** is uploaded whole: its offset is zero, its N is the texel total of its
 *       levels and layers (every level of every layer, each tightly packed in the format, the
 *       layers in order, layer outer and level inner), and it must carry
 *       NYN_GPU_IMAGE_USAGE_TRANSFER_DST. Its texels are copied level by level and layer by
 *       layer with `cmd_copy_buffer_to_color_image`, between two transitions of the whole image
 *       (UNDEFINED to TRANSFER_DST, then to SHADER_READ_ONLY_OPTIMAL), and the image is left
 *       SHADER_READ_ONLY_OPTIMAL. The formats taking texels are R8G8B8A8_UNORM and _SRGB.
 *   NYN_GPU_KIND_READBACK      (13), 32 bytes:
 *       device, resource, byte offset, N (1 .. NYN_GPU_TRANSFER_MAX_BYTES). The resource
 *       must carry NYN_GPU_BUFFER_USAGE_TRANSFER_SRC and be a buffer. The reply's bytes
 *       must fit the event queue, or the command is left unperformed, as the render
 *       family's other commands are when the queue has no room.
 *   NYN_GPU_KIND_DESTROY       (14), 16 bytes:
 *       device, resource. The device is drained first; the resource's handle is then
 *       unknown, so a later command naming it is answered not-found.
 *
 * Usage masks are closed vocabularies, not Vulkan flags, and a buffer mask and an image
 * mask are different vocabularies: the same bit value may mean different things in each.
 * Any bit outside the named set is refused as rejected.
 *   buffer: NYN_GPU_BUFFER_USAGE_TRANSFER_SRC | _TRANSFER_DST | _UNIFORM | _STORAGE
 *           | _VERTEX | _INDEX
 *   image:  NYN_GPU_IMAGE_USAGE_TRANSFER_SRC | _TRANSFER_DST | _SAMPLED | _STORAGE
 *           | _COLOUR_ATTACHMENT | _DEPTH_ATTACHMENT
 *
 * Format codes: NYN_GPU_FORMAT_R8G8B8A8_UNORM (1), NYN_GPU_FORMAT_R8G8B8A8_SRGB (2),
 * NYN_GPU_FORMAT_D32_SFLOAT (3), NYN_GPU_FORMAT_R32G32B32A32_UINT (4: four 32-bit words a texel, drawn into
 * and read with texelFetch; it takes no texels, no copy and no read-back). Codes 5 to 8 are one-sample colour
 * formats that take texels: NYN_GPU_FORMAT_R32_SFLOAT (5, 4 bytes a texel), NYN_GPU_FORMAT_R16G16B16A16_SFLOAT
 * (6, 8 bytes), NYN_GPU_FORMAT_R8G8_UNORM (7, 2 bytes), NYN_GPU_FORMAT_R8_UNORM (8, 1 byte). A four-sample image
 * of codes 5 to 8 is refused as unsupported, and only codes 1 and 2 are read back (the copy-out is RGBA8). Any
 * other code is refused as unsupported.
 *
 * Replies. Every reply carries the command's family and identity. Every word is
 * little-endian 64-bit.
 *   NYN_GPU_KIND_CREATED          (15): resource; allocation size in bytes
 *   NYN_GPU_KIND_UPLOADED         (16): resource; bytes written; byte offset
 *   NYN_GPU_KIND_READBACK_BYTES   (17): resource, then N bytes of the resource's data
 *   NYN_GPU_KIND_DESTROYED        (18): resource
 *   NYN_GPU_KIND_RESOURCE_FAILED  (19): phase (NYN_GPU_RES_PHASE_*); failure category (a
 *                                       nyn_effect_failure value); native code; resource
 *                                       (zero when none was made)
 * A command that is malformed, names an unknown device or resource, or breaks a rule
 * above is answered RESOURCE_FAILED with the rejected, not-found or unsupported category
 * and nothing is performed.
 */
#define NYN_GPU_KIND_CREATE_BUFFER    10u
#define NYN_GPU_KIND_CREATE_IMAGE     11u
#define NYN_GPU_KIND_UPLOAD           12u
#define NYN_GPU_KIND_READBACK         13u
#define NYN_GPU_KIND_DESTROY          14u
#define NYN_GPU_KIND_CREATED          15u
#define NYN_GPU_KIND_UPLOADED         16u
#define NYN_GPU_KIND_READBACK_BYTES   17u
#define NYN_GPU_KIND_DESTROYED        18u
#define NYN_GPU_KIND_RESOURCE_FAILED  19u

#define NYN_GPU_CREATE_BUFFER_BYTES 32u
#define NYN_GPU_CREATE_IMAGE_BYTES  48u
#define NYN_GPU_TRANSFER_HEADER_BYTES 32u
#define NYN_GPU_READBACK_CMD_BYTES  32u
#define NYN_GPU_DESTROY_BYTES       16u
#define NYN_GPU_TRANSFER_MAX_BYTES  (1024u * 1024u)
#define NYN_GPU_RESOURCE_CAPACITY   64u

#define NYN_GPU_BUFFER_USAGE_TRANSFER_SRC 0x1u
#define NYN_GPU_BUFFER_USAGE_TRANSFER_DST 0x2u
#define NYN_GPU_BUFFER_USAGE_UNIFORM      0x4u
#define NYN_GPU_BUFFER_USAGE_STORAGE      0x8u
#define NYN_GPU_BUFFER_USAGE_VERTEX       0x10u
#define NYN_GPU_BUFFER_USAGE_INDEX        0x20u
#define NYN_GPU_BUFFER_USAGE_INDIRECT     0x40u /* the indirect draw's command buffer (WG-3181, form NYN_GRAPH_DRAW_INDIRECT) */
#define NYN_GPU_IMAGE_USAGE_TRANSFER_SRC       0x1u
#define NYN_GPU_IMAGE_USAGE_TRANSFER_DST       0x2u
#define NYN_GPU_IMAGE_USAGE_SAMPLED            0x4u
#define NYN_GPU_IMAGE_USAGE_STORAGE            0x8u
#define NYN_GPU_IMAGE_USAGE_COLOUR_ATTACHMENT  0x10u
#define NYN_GPU_IMAGE_USAGE_DEPTH_ATTACHMENT   0x20u

#define NYN_GPU_IMAGE_SAMPLES_FOUR             4u  /* the one sample count above one an image may have */

#define NYN_GPU_FORMAT_R8G8B8A8_UNORM 1u
#define NYN_GPU_FORMAT_R8G8B8A8_SRGB  2u
#define NYN_GPU_FORMAT_D32_SFLOAT     3u
#define NYN_GPU_FORMAT_R32G32B32A32_UINT 4u
#define NYN_GPU_FORMAT_R32_SFLOAT     5u
#define NYN_GPU_FORMAT_R16G16B16A16_SFLOAT 6u
#define NYN_GPU_FORMAT_R8G8_UNORM     7u
#define NYN_GPU_FORMAT_R8_UNORM       8u

#define NYN_GPU_RES_PHASE_CREATE   0u
#define NYN_GPU_RES_PHASE_MEMORY   1u
#define NYN_GPU_RES_PHASE_TRANSFER 2u
#define NYN_GPU_RES_PHASE_READBACK 3u
#define NYN_GPU_RES_PHASE_DESTROY  4u
#define NYN_GPU_RES_PHASE_REFUSED  5u

/*
 * Frame submission (render family kinds 30 and 31). The program describes a frame as an
 * ordered list of passes; the executor records them into one command buffer, submits it once,
 * waits, and reports the device time each pass took. Nothing about synchronisation is written
 * by the program: the barriers come from the declared reads and writes.
 *
 * Kinds 32 to 39 are reserved for this family. Draw passes are described here (NYN_GPU_PASS_DRAW)
 * but refused until the render-attachment part of the submission lands; a submission naming one
 * is refused whole, with nothing recorded.
 *
 *   NYN_GPU_KIND_SUBMIT (30): the payload is NYN_GPU_SUBMIT_HEADER_BYTES, then one
 *       NYN_GPU_PASS_BYTES record per pass, in execution order:
 *     header word 0  device handle
 *     header word 1  pass count, 1 to NYN_GPU_SUBMIT_PASS_MAX (8)
 *     header words 2, 3  zero
 *     pass word  0  pipeline handle: a compute pipeline on the same device
 *     pass word  1  kind: NYN_GPU_PASS_DISPATCH (0) or NYN_GPU_PASS_DRAW (1, refused here: a draw is a
 *                   render-graph pass, kind 50, which carries the attachments and the draw range)
 *     pass words 2-4  dispatch group counts x, y, z, each 0 to NYN_GPU_PASS_GROUPS_MAX
 *     pass word  5  binding count, 0 to NYN_GPU_SUBMIT_BINDING_MAX (8); must equal the pipeline's
 *                   word 29. Binding i is the pipeline's entry i (word 30 + i)
 *     pass word  6  reads: bit i set when binding i is read
 *     pass word  7  writes: bit i set when binding i is written
 *     pass word  8  push-constant byte count, 0 to NYN_GPU_PIPE_PUSH_BYTES, a multiple of four.
 *                   Every push-constant range of the pipeline must lie within these bytes.
 *     pass words 9-16  the resource handle bound to binding i (words 9 + i); zero beyond the
 *                   count. Each must suit the binding's kind: a storage buffer names a buffer with
 *                   NYN_GPU_BUFFER_USAGE_STORAGE, a uniform buffer one with UNIFORM, a sampled image
 *                   or a storage image an image with IMAGE_USAGE_SAMPLED or _STORAGE respectively.
 *                   A binding that is not writable must be read only (its write bit clear).
 *     pass words 17-18  zero
 *     pass words 19-34  the push-constant bytes, little-endian, starting at byte 152 of the
 *                   record; only the first `push-constant byte count` are used, the rest zero.
 *   Every bound binding must appear in the reads or the writes, so no access is hidden from
 *   the barriers. Any other mask bit, or a non-zero word a rule above leaves unused, is refused.
 *
 *   NYN_GPU_KIND_SUBMITTED (31): word 0 pass count; word 1 known (1 when every pass's span is
 *       known, 0 otherwise); words 2 .. 1+N the device span of each pass in nanoseconds, zero
 *       where the span is not known. The reply carries no handle: a submission makes none.
 *
 * Barriers. Before pass i (i >= 1) the executor records one buffer memory barrier per resource
 * that pass i-1 wrote and pass i reads or writes, or that pass i-1 read and pass i writes. Each
 * barrier runs from the COMPUTE stage to the COMPUTE stage, with the access the earlier pass made
 * (shader write or shader read) and the access the later pass makes (shader read, shader write,
 * or both). A resource no pass conflicts on gets no barrier.
 *
 * Timestamps. Each pass is bracketed by two timestamps, top of pipe and bottom of pipe, in a
 * query pool made for the submission and destroyed with it. A span is the bottom minus the top,
 * masked to the queue family's valid bits and scaled by the device's timestamp period. It is
 * known only when the valid-bit count is non-zero and the period is positive.
 *
 * Failures. A refused submission is answered NYN_GPU_KIND_FAILED. A rule broken by one pass
 * uses NYN_GPU_PHASE_PASS, and word 3 of the reply holds that pass's index. A failure of the
 * submission as a whole (its objects, the queue, the wait) uses NYN_GPU_PHASE_SUBMIT with the
 * Vulkan native code. A submission that cannot be answered for lack of reply room is not
 * performed at all, as the other render commands are not.
 */
#define NYN_GPU_KIND_SUBMIT         30u
#define NYN_GPU_KIND_SUBMITTED      31u
#define NYN_GPU_SUBMIT_HEADER_BYTES 32u
#define NYN_GPU_SUBMIT_PASS_MAX     8u
#define NYN_GPU_SUBMIT_BINDING_MAX  8u  /* a submitted pass names eight bindings: its record has words 9 to 16 for them */
#define NYN_GPU_PASS_WORDS          35u
#define NYN_GPU_PASS_BYTES          (NYN_GPU_PASS_WORDS * 8u)
#define NYN_GPU_PASS_PIPELINE       0u
#define NYN_GPU_PASS_KIND           1u
#define NYN_GPU_PASS_GROUP_X        2u
#define NYN_GPU_PASS_BINDINGS       5u
#define NYN_GPU_PASS_READS          6u
#define NYN_GPU_PASS_WRITES         7u
#define NYN_GPU_PASS_PUSH_BYTES     8u
#define NYN_GPU_PASS_BINDING0       9u
#define NYN_GPU_PASS_PUSH_DATA      19u
#define NYN_GPU_PASS_DISPATCH       0u
#define NYN_GPU_PASS_DRAW           1u
#define NYN_GPU_PASS_GROUPS_MAX     65535u

/*
 * Image readback, image clear and window presentation (render family kinds 38 to 49,
 * implemented in `nyn_effect_present.h`). Kinds 32 to 37 stay reserved for this family.
 *
 * Every command and reply carries the family and identity of its command, as above. Every word
 * is little-endian 64-bit. An image is named by the resource handle NYN_GPU_KIND_CREATE_IMAGE
 * (11) made; its usage mask must carry the bit its command needs, and the mask is judged as the
 * create command judged it. A layout is the image's own: the executor records each image's
 * layout after every command that changes it, starts a new image at UNDEFINED, and transitions
 * from the recorded layout, so a program never names a layout.
 *
 *   NYN_GPU_KIND_IMAGE_READBACK (40), 16 bytes: device, resource. The image must carry
 *       NYN_GPU_IMAGE_USAGE_TRANSFER_SRC. Its bytes are copied into a host-visible staging
 *       buffer, row by row from the top, tightly packed, and the reply carries them. The
 *       image's byte count (width x height x 4) must be at most NYN_GPU_TRANSFER_MAX_BYTES.
 *   NYN_GPU_KIND_IMAGE_READBACK_BYTES (41): resource, then width x height x 4 bytes.
 *   NYN_GPU_KIND_IMAGE_CLEAR (42), 24 bytes: device, resource, colour. The image must carry
 *       NYN_GPU_IMAGE_USAGE_TRANSFER_DST. The colour is four 8-bit channels, R in the lowest byte
 *       through A in the fourth; the bits above byte four must be zero. A channel is cleared to
 *       its value over 255, which is what a UNORM format reads back.
 *   NYN_GPU_KIND_IMAGE_CLEARED (43): resource.
 *
 *   NYN_GPU_KIND_ATTACH_WINDOW (44), 24 bytes: device, window handle, present (NYN_GPU_PRESENT_*, 0 to 3;
 *       any other value is refused). The window is the one the window family opened (kind 3), and it
 *       stays the program's: DETACH releases the presentation, CLOSE still destroys the window.
 *       The executor makes a surface on it and a swapchain with the rules below, then answers:
 *   NYN_GPU_KIND_WINDOW_ATTACHED (45): window, width, height, format (VkFormat), present mode
 *       (VkPresentModeKHR), image count. The extent is the surface's current extent, which for a
 *       Win32 window is its client area.
 *       Swapchain rules: the device's own queue family must present to the surface; the format
 *       is B8G8R8A8_UNORM or R8G8B8A8_UNORM in the sRGB non-linear colour space; the mode is the
 *       present word's: NYN_GPU_PRESENT_MAILBOX (0) MAILBOX, NYN_GPU_PRESENT_FIFO (1) FIFO (vsync),
 *       NYN_GPU_PRESENT_IMMEDIATE (2) IMMEDIATE, NYN_GPU_PRESENT_UNCAPPED (3) IMMEDIATE, else MAILBOX; a mode
 *       the surface does not offer falls back to FIFO, which every surface offers; the image
 *       count is the surface's minimum plus one, capped at its maximum; the images are used as
 *       TRANSFER_DST only, since a present blits into them. A minimised window (zero extent) is
 *       refused, as is a surface with no usable extent, composite alpha or transfer usage.
 *
 *   NYN_GPU_KIND_PRESENT (46), 16 bytes: window, resource. The image is blitted (nearest
 *       filter, scaled to the swapchain's extent, converting R8G8B8A8 to the swapchain's order)
 *       into the next swapchain image, and that image is presented. The present is synchronous:
 *       it acquires, records, submits, waits and presents before it replies, so nothing is in
 *       flight between commands. The reply carries the flight report's fields:
 *   NYN_GPU_KIND_PRESENTED (47): window; frame (the presents this window has made, this one
 *       included); previous; previous valid; slot; acquire ns; present ns; wait ns; submitted;
 *       acquired; presented; rebuild; lost; image index. Previous, previous valid and slot are
 *       zero: nothing is in flight to report. The three spans are zero: the executor takes no
 *       host clock, so none is measured here. `rebuild` is 1 when the swapchain is out of date:
 *       nothing was acquired, submitted or presented, and the program sends REBUILD_SWAPCHAIN.
 *       `lost` is 1 when the surface is gone: the program sends DETACH_WINDOW. Both are facts of
 *       the reply, not failures. A present whose image was acquired suboptimally is presented.
 *
 *   NYN_GPU_KIND_REBUILD_SWAPCHAIN (48), 8 bytes: window. The surface is kept and a new
 *       swapchain is made with the old one as its `oldSwapchain`, using the current extent
 *       and the rules above. The old one is destroyed after the new one exists.
 *   NYN_GPU_KIND_SWAPCHAIN_REBUILT (49): the same fields as WINDOW_ATTACHED.
 *
 *   NYN_GPU_KIND_DETACH_WINDOW (38), 8 bytes: window. Destroys the window's swapchain and
 *       surface. The device is drained first.
 *   NYN_GPU_KIND_WINDOW_DETACHED (39): window; live (1 when a presentation was released, 0 when
 *       the window had none, which is not a failure).
 *
 * Failures. A command the executor refuses or cannot finish is answered with a failure reply:
 *   image commands (40, 42): NYN_GPU_KIND_RESOURCE_FAILED (19) with the resource phases above;
 *   window commands (44, 46, 48, 38): NYN_GPU_KIND_FAILED (4), phase NYN_GPU_PHASE_WINDOW (8)
 *       for attach, rebuild and detach, or NYN_GPU_PHASE_PRESENT (9) for a present, with the
 *       failure category and the native code, and the handle the command named.
 * A command that cannot be answered for lack of reply room is not performed at all.
 */
#define NYN_GPU_KIND_DETACH_WINDOW         38u
#define NYN_GPU_KIND_WINDOW_DETACHED       39u
#define NYN_GPU_KIND_IMAGE_READBACK        40u
#define NYN_GPU_KIND_IMAGE_READBACK_BYTES  41u
#define NYN_GPU_KIND_IMAGE_CLEAR           42u
#define NYN_GPU_KIND_IMAGE_CLEARED         43u
#define NYN_GPU_KIND_ATTACH_WINDOW         44u
#define NYN_GPU_KIND_WINDOW_ATTACHED       45u
#define NYN_GPU_KIND_PRESENT               46u
#define NYN_GPU_KIND_PRESENTED             47u
#define NYN_GPU_KIND_REBUILD_SWAPCHAIN     48u
#define NYN_GPU_KIND_SWAPCHAIN_REBUILT     49u

/*
 * Render graph (render family kinds 50 to 53, implemented in `nyn_effect_graph.h`, with draw
 * passes in `nyn_effect_draw.h`). One command carries a whole `FrameGraph` value
 * (`libraries/gpu/src/frame_graph.nyn`). The executor:
 *   1. parses the payload, refusing a malformed one;
 *   2. judges the graph with the rules of `libraries/gpu/src/hazard.nyn` (spec §135), against the
 *      handles the graph declares and the **resident** handles the device already holds (below);
 *   3. creates the declared resources, uploads their bytes and builds the declared pipelines, runs
 *      the passes in order, copies out the image the last pass writes when asked, presents it to a
 *      window when asked, destroys the declared resources that are not resident, and destroys the
 *      resident handles the graph releases. Each mapped kind is called as its own command: CREATE_BUFFER
 *      and CREATE_IMAGE (10, 11), UPLOAD (12), SUBMIT (30) for a dispatch, IMAGE_READBACK (40), or READBACK (13)
 *      for a buffer copy-out, PRESENT
 *      (46), DESTROY (14) and OBJECT_DESTROY (22). A graph whose passes are all draws, copies and clears
 *      records them into one command buffer, each pass between its own two device stamps, from the plan the
 *      executor compiled the first time it saw the graph's shape (`nyn_effect_plan.h`): before each pass
 *      only the image and buffer barriers its declared reads and writes need, none between passes that
 *      share no handle (`nyn_effect_barrier.h`). It submits and waits once (`nyn_graph_run_together`); a graph
 *      with a dispatch pass runs each pass as its own submission. A pipeline is built by the executor's
 *      own pipeline code (kind 21's path), without a command of its own.
 *
 * **Resident handles.** A declaration may be marked resident. A resident resource is not destroyed when
 * its graph ends: it stays on the device, with its contents, until a later graph releases it or
 * NYN_GPU_KIND_CLOSE destroys the device. A later graph names a resident handle in its passes without
 * declaring it, and the hazard rules treat it as live and already written (rule 2 is satisfied by it).
 * A resident handle is never redeclared: a declaration whose handle is already resident, or not greater
 * than every handle the executor has issued, is malformed. A pass that names a handle that is neither
 * declared by its graph nor resident on the device is refused (code 1). A release names a resident
 * handle; it takes effect after the graph's passes, copy-out and present, so the graph may still read
 * it. A release of a handle that is not resident is refused (code 1, with the pass index equal to the
 * pass count). A graph that fails destroys every resource it declared and built, resident or not;
 * resident handles it did not declare are left as they were.
 *
 * Every word is little-endian 64-bit. The payload is the header, then the resource records, then
 * the upload records, then the pass records, in that order, and any other length is refused.
 *
 * Header (8 words, 64 bytes):
 *     word 0  device handle
 *     word 1  sample count: 1 (NYN_GRAPH_SAMPLES_ONE) or 4 (NYN_GRAPH_SAMPLES_MSAA). Four makes every draw
 *             four-sample: its colour and depth attachments are four-sample images made for the draw, the
 *             colour is resolved (average) into the colour target, and the depth is not resolved, so the
 *             graph's depth target is not written. The pipeline must have a four-sample twin, which the
 *             device gives it when it takes four samples in each attachment format; a draw whose pipeline
 *             has none is not made, and the graph stops as a failed pass (NYN_GPU_KIND_GRAPH_FAILED). A
 *             four-sample graph whose draw sets a load bit (word 48) is refused as malformed.
 *             In a one-sample graph each draw pass has the sample count of its targets: a pass whose
 *             targets are four-sample images (NYN_GPU_KIND_CREATE_IMAGE) draws four samples a pixel straight
 *             into them, with the pipeline's four-sample twin, and resolves nothing, so a later pass reads
 *             every sample where it was drawn. Its colour and depth targets have the same sample count. A
 *             four-sample graph whose draw names four-sample targets is refused (the draw fails its checks).
 *     word 2  copy-out: 0 (none), 1 (the image the last pass writes is read back, its pixels inline in
 *             the reply) or 2 (NYN_GRAPH_COPY_OUT_REF: read back into a state-heap block the reply names,
 *             which the program takes over). An inline copy-out's pixels are at most
 *             NYN_GPU_TRANSFER_MAX_BYTES; a by-reference one is bounded by the device's limits
 *             (limits.maxImageDimension2D per side, limits.maxStorageBufferRange in texels)
 *             The copy-out reads back what the LAST pass writes (its first written handle). That is an image
 *             (a draw's or a clear's target: width x height x 4 bytes, as before), or a BUFFER when the last pass
 *             is a copy (kind 4): then the bytes read back are the copy's own, width x height x 4 of its source
 *             image from the copy's byte offset, and the buffer must carry TRANSFER_SRC. A buffer copy-out is
 *             refused as malformed (code 4) when the last pass is not a copy, when its source is not an R8G8B8A8
 *             image the graph declares or the device holds, or when the buffer is too small or lacks TRANSFER_SRC.
 *             It is refused as malformed in a frame in flight or a retained graph, which copy out by reference
 *             for images only.
 *     word 3  upload count: the declared buffers and pipelines that carry bytes, and the resident writes
 *     word 4  resource record count, 0 to NYN_GRAPH_RESOURCE_MAX (48): declarations and releases together
 *     word 5  pass count, 1 to NYN_GRAPH_PASS_MAX (16)
 *     word 6  present window: zero for none, or the window the window family opened and
 *             ATTACH_WINDOW (44) attached. The window must be attached before the graph runs.
 *     word 7  present target: the image resource presented to the window. Zero when word 6 is
 *             zero; otherwise a declared image that carries NYN_GPU_IMAGE_USAGE_TRANSFER_SRC.
 *
 * One resource record per declaration or release, NYN_GRAPH_RESOURCE_WORDS (6) words each, in any order,
 * each handle named once:
 *     word 0  resource handle, non-zero
 *     word 1  kind, with an optional flag: the kind is NYN_GRAPH_RESOURCE_KIND_BUFFER (0),
 *             NYN_GRAPH_RESOURCE_KIND_IMAGE (1), NYN_GRAPH_RESOURCE_KIND_PIPELINE (2) or
 *             NYN_GRAPH_RESOURCE_KIND_RELEASE (3); NYN_GRAPH_RESOURCE_RESIDENT (0x100) set in kinds 0 to 2
 *             makes the declaration resident
 *     buffer:   word 2 size in bytes, word 3 usage mask (the create buffer command's usage);
 *               words 4 and 5 zero
 *     image:    word 2 format code (NYN_GPU_FORMAT_*), word 3 width, word 4 height,
 *               word 5 the mask of the create image command: its usage in the low word, mip levels - 1
 *               in bits 32 to 39, array layers - 1 in bits 40 to 47, samples - 1 in bits 48 to 55 (zero
 *               lanes: one level, one layer, one sample; NYN_GPU_KIND_CREATE_IMAGE states the rules)
 *     pipeline: words 2 to 5 zero. Its bytes are its upload record (below), and the pipeline is built from
 *               them, in the upload stage, on the graph's device. A pipeline must carry bytes.
 *     release:  words 2 to 5 zero, the flag clear; the handle is a resident resource, buffer, image or
 *               pipeline, released after the graph.
 *
 * One upload record per declared buffer, image or pipeline that carries bytes, in order. It is one of two
 * forms, told apart by word 1:
 *     inline (word 1 zero), NYN_GRAPH_UPLOAD_WORDS (3) words, then its bytes padded with zeros to a
 *     multiple of eight:
 *     word 0  resource handle: a declared buffer, image or pipeline of this graph, or a RESIDENT WRITE (below)
 *     word 1  zero
 *     word 2  byte count N, 1 to NYN_GPU_TRANSFER_MAX_BYTES
 *     then    N bytes, padded to ceil(N / 8) * 8
 *     by reference (word 1 is NYN_GRAPH_UPLOAD_REF, 1), NYN_GRAPH_UPLOAD_REF_WORDS (4) words and no bytes:
 *     word 0  resource handle, as above
 *     word 1  NYN_GRAPH_UPLOAD_REF
 *     word 2  byte count N: for a buffer or an image 1 to the device's limits.maxStorageBufferRange, for a
 *             pipeline blob 1 to NYN_GPU_TRANSFER_MAX_BYTES
 *     word 3  the address of the N bytes, in the program's storage. The executor reads them in place and
 *             uploads a buffer in chunks of NYN_GPU_TRANSFER_MAX_BYTES, and an image whole (its texels are
 *             staged at once); the host releases the storage after the command (NYN_PROGRAM_FAMILY_OWNED), so
 *             the address is valid until then.
 * For a buffer the bytes are copied in by UPLOAD (12) after the resources are created, and the copy is
 * waited for before the next command. An image's bytes are its texels, every level of every layer, and N must
 * equal their total for the declared image (`NYN_GPU_KIND_UPLOAD`, "image"); inline N is at most
 * NYN_GPU_TRANSFER_MAX_BYTES, by reference at most the device's limits.maxStorageBufferRange (the same bound
 * judges an image's texel total; an image's width and height are bounded by limits.maxImageDimension2D). The
 * image must carry
 * NYN_GPU_IMAGE_USAGE_TRANSFER_DST and a colour format that takes texels. An uploaded resource counts as
 * written before the first pass (hazard rule 2).
 *
 * A RESIDENT WRITE (WG-2771) is an upload record whose handle this graph does not declare: it names a buffer the
 * device holds resident, and its bytes replace the buffer's first N bytes before the first pass. It is how a
 * frame's block reaches the device: one resident buffer, the same handle every frame. N is a multiple of four
 * (WG-2773: a write above 65536 bytes is recorded as several vkCmdUpdateBuffer commands of at most 65536 bytes, at
 * successive offsets), the buffer carries NYN_GPU_BUFFER_USAGE_TRANSFER_DST and at least N bytes, and the graph's
 * passes are all draws, copies and clears; the bytes are written by vkCmdUpdateBuffer in the graph's own command
 * buffer (they are copied into it when it is recorded, so a frame in flight never reads bytes a later frame
 * writes). A write whose handle is not a resident buffer of the device is refused (code 1); any other fault of
 * it is refused as malformed (code 4).
 *
 * The bytes of a pipeline (its upload) are the pipeline blob, NYN_GRAPH_PIPELINE_HEADER_WORDS (45) words
 * and then the two SPIR-V blobs:
 *     word 0  V: the vertex blob's byte count for a graphics pipeline, or the compute blob's for a compute
 *             one. A non-zero multiple of four.
 *     word 1  F: the fragment blob's byte count for a graphics pipeline (non-zero, a multiple of four); zero
 *             for a compute pipeline.
 *     words 2 to 44  the pipeline description words 0 to 42 of `nyn_effects.h`, "Pipelines", at word k + 2.
 *             Words 0 (device), 2 (module A) and 3 (module B) of the description are zero: the executor
 *             fills the device from the header and the modules from the blob. The rest are as
 *             NYN_GPU_KIND_PIPELINE_CREATE (21) states them, and are judged by the same rules.
 *     then    the V bytes, padded to a multiple of eight, then the F bytes, padded to a multiple of eight.
 *     The payload's byte count N must equal 360 + pad8(V) + pad8(F) exactly.
 * The SPIR-V is not inspected beyond its length: the driver checks it. The pipeline is cached by content
 * like a pipeline created by kind 21, but a resident pipeline is always built anew, so its handle is the
 * one the graph declared.
 *
 * One pass per record group, in execution order. A dispatch or a clear is one record of NYN_GRAPH_PASS_WORDS
 * (66) words. A draw pass is a **draw group**: its head record (kind 1) and then word 4 further records of
 * kind NYN_GRAPH_PASS_DRAW_EXTRA (3), each NYN_GRAPH_PASS_WORDS words, so the group is 1 + word 4 records long.
 * The group is one rendering: its attachments are begun once, and its draws run in record order, each with its
 * own pipeline, instance range, vertex range, viewport and scissor, as the reference renderer's classes and
 * sample draws do. The group's draws share its targets, load ops, clear colour, vertex and index buffers, form,
 * bindings, push-constant block and `after` (word 22 of the head only); a draw record that names any of them
 * differently is malformed (code 4). At most NYN_GRAPH_DRAW_MAX (8) draws make a group. A draw pass counts as
 * one pass in the pass count, the hazard rules and the report.
 *     word 0  kind: NYN_GRAPH_PASS_DISPATCH (0), NYN_GRAPH_PASS_DRAW (1), NYN_GRAPH_PASS_CLEAR (2),
 *             NYN_GRAPH_PASS_COPY (4), or
 *             NYN_GRAPH_PASS_DRAW_EXTRA (3) for a further draw of the group the preceding DRAW record heads
 *     dispatch: word 1 compute pipeline handle (declared pipeline of this graph, or one the device holds),
 *               words 2 to 4 group counts x, y, z (each at most NYN_GPU_PASS_GROUPS_MAX),
 *               word 5 binding count, 0 to NYN_GPU_SUBMIT_BINDING_MAX (8), the bindings a submission carries;
 *               words 6 to 13 the binding resource handles (binding i at 6 + i);
 *               words 14 to 21 the binding access (binding i at 14 + i): 1 read, 2 written,
 *               3 read and written. Unused binding words are zero.
 *               It runs as one SUBMIT (kind 30) of one pass.
 *     draw:     word 1 graphics pipeline handle (declared pipeline of this graph, or one the device holds);
 *               word 2 the draw form: NYN_GRAPH_DRAW_INDEXED (0), NYN_GRAPH_DRAW_PULLED (1) or
 *               NYN_GRAPH_DRAW_INDIRECT (2, below);
 *               word 3 the first instance (either form); word 4 the number of extra draws that follow
 *               this group's head (0 to NYN_GRAPH_DRAW_EXTRA_MAX, each a DRAW_EXTRA record);
 *               word 5 binding count, 0 to NYN_GPU_PIPE_BINDING_MAX (12), equal to the pipeline's word 29;
 *               bindings 8 to 11 are words 58 to 61 (handles) and 62 to 65 (access);
 *               words 6 to 13 the binding resource handles (binding i at 6 + i) and words 14 to 21
 *               the binding access (binding i at 14 + i: 1 read, 2 written, 3 both), as a dispatch
 *               states them. Each binding is read or written by the draw, in the hazard rules'
 *               terms, and a binding that is not writable is read only. Unused words are zero.
 *               A draw's image binding (kinds 2 to 5) may instead bind NOTHING: handle 0 with access 0,
 *               for a pass whose shaders do not read it. It is no read and no write in the hazard rules,
 *               and the executor binds a placeholder of the binding's kind (a one-texel image, one or four
 *               samples, that no pass writes) so the pipeline's layout is satisfied. Only a graph whose
 *               passes are all draws, copies and clears may bind nothing (a graph with a dispatch is
 *               refused when it runs, as a failed pass); a buffer binding always names a resource.
 *               words 40 colour target (an image with NYN_GPU_IMAGE_USAGE_COLOUR_ATTACHMENT; zero
 *               for none), 41 depth target (an image with NYN_GPU_IMAGE_USAGE_DEPTH_ATTACHMENT; zero
 *               for none), 42 the colour clear value (R in the lowest byte through A in the fourth;
 *               no bit above 32), 43 the vertex buffer (binding 0, offset 0), 44 the index buffer
 *               (uint32 indices, offset 0), 45 index count (at least 1), 46 instance count (at least
 *               1), 47 first index. At least one of 40 and 41 is non-zero. The colour and depth
 *               targets are cleared: colour to word 42, depth to 1.0, unless a load bit of word 48 is
 *               set for that attachment, in which case it keeps its contents. The draw reads the vertex
 *               and index buffers and writes the colour target then the depth target.
 *               NYN_GRAPH_DRAW_PULLED (word 2 = 1) is a non-indexed draw whose vertex shader pulls its
 *               vertices from a STORAGE buffer by vertex index: word 43 is that buffer (it is not bound
 *               as a vertex buffer), word 44 is zero, word 45 the vertex count (at least 1), word 46 the
 *               instance count (at least 1), word 47 the first vertex. The draw reads word 43 only.
 *               NYN_GRAPH_DRAW_INDIRECT (word 2 = 2, WG-3181) is an indexed draw, several at once, whose
 *               arguments are read from an indirect buffer: vkCmdDrawIndexedIndirect. Word 43 the vertex
 *               buffer, word 44 the index buffer (as indexed), word 45 the draw count (zero allowed: no draw),
 *               word 46 the indirect buffer handle (the group shares it), word 47 the byte offset of the first
 *               command, a multiple of four. Each command is a VkDrawIndexedIndirectCommand of
 *               NYN_GRAPH_INDIRECT_COMMAND_BYTES (20) bytes: indexCount, instanceCount, firstIndex, vertexOffset
 *               (zero), firstInstance, in that order. The commands occupy the buffer from word 47 for word 45 times
 *               20 bytes, and must lie within it. The buffer carries NYN_GPU_BUFFER_USAGE_INDIRECT and is read by
 *               the draw (the hazard rules). Word 3 (first instance) and word 46 as an instance count are not
 *               used by this form: word 3 is zero, and word 46 is the handle. The device must report
 *               multiDrawIndirect and drawIndirectFirstInstance, else the draw is rejected. A group's draws may
 *               differ in pipeline, word 45 and word 47, and retained replay (C.1) sets word 45 as the draw
 *               count and the first command index (the range's first_index, added to word 47 in units of 20
 *               bytes) for this frame only.
 *     draw (both forms), the per-draw words of every draw of the group (the head's and each DRAW_EXTRA's):
 *               word 1 pipeline, word 3 first instance, word 45 index count or vertex count, word 46 instance
 *               count, word 47 first index or first vertex: a draw of a group may differ from the group's
 *               head in these only. Words 49 to 52 are the draw's viewport, x, y, width and height in pixels
 *               (words 49 and 50 hold x and y, words 51 and 52 width and height), and words 53 to 56 its
 *               scissor in the same form. A draw whose width and height are both zero is the whole target
 *               (its x and y zero too); otherwise the rectangle must lie within the colour or depth target
 *               (a draw's targets have one size). One of the two zero is malformed.
 *     push (dispatch and draw): word 23 push-constant byte count, 0 to NYN_GPU_PIPE_PUSH_BYTES, a
 *               multiple of four, and every range of the pipeline must lie within it; words 24 to 39
 *               the push-constant bytes, little-endian, from byte 0. Zero words beyond the count.
 *     clear:    word 1 image handle to clear, word 2 colour (NYN_GPU_IMAGE_CLEAR's colour: R in the
 *               lowest byte through A in the fourth; no bit above 32). Other words zero.
 *               The image must carry NYN_GPU_IMAGE_USAGE_TRANSFER_DST. It is cleared in one submission of
 *               its own, stamped with the device span like a draw, and left in TRANSFER_SRC.
 *     copy (kind 4): word 1 the colour image copied from (R8G8B8A8, NYN_GPU_IMAGE_USAGE_TRANSFER_SRC), word 2
 *               the buffer copied into (NYN_GPU_BUFFER_USAGE_TRANSFER_DST), word 3 the byte offset in that
 *               buffer. Words 4 to 21 and 23 on are zero. The whole image is copied, its rows tightly packed,
 *               so the buffer receives width x height x 4 bytes from the offset, and the copy must end inside
 *               the buffer. It reads the image and writes the buffer in the hazard rules' terms, is one
 *               submission of its own stamped with the device span, and leaves the image in TRANSFER_SRC.
 *               A copy that is the last pass may be copied out (header word 2): its buffer is then read back.
 *     word 22 after: bit j set when earlier pass j must finish first. Bits at or above this
 *             pass's own index are refused. A DRAW_EXTRA record names none: zero.
 *     word 48 draw: load ops, bit 0 loads the colour target instead of clearing it, bit 1 the depth
 *             target. Other bits refused. Zero for a dispatch and a clear.
 *     word 57 draw (head only): the resolve image, a one-sample image the colour target resolves into, or zero
 *             for none. When it is non-zero: word 40 is a four-sample colour target; the resolve image has the
 *             colour target's width and height, one sample, COLOUR_ATTACHMENT usage, and the colour target's
 *             format, or format 1 (UNORM) when the colour target is format 2 (SRGB). Any other shape is
 *             malformed (code 4), and so is a resolve with no colour target. The pass writes the resolve image
 *             first among its written handles, then the colour target, the depth target and its written
 *             bindings; a copy-out reads the first written handle, so it reads the resolved image. Zero for a
 *             dispatch, a clear and a copy.
 *     DRAW_EXTRA (kind 3): the draw words above, with words 40 to 42, 43, 44 and 48, the bindings and the
 *             push block equal to the head's. Word 4 is zero. Its pipeline and draw words may differ.
 *             Word 57 is zero: a DRAW_EXTRA names no resolve, its group shares the head's. A DRAW_EXTRA whose
 *             word 57 is non-zero is a malformed pass (code 4), and so is one that follows no draw head.
 *   The payload is exactly header + resources + uploads + pass groups.
 *
 * Checks, before anything runs (libraries/gpu/src/hazard.nyn, spec §135, in pass order): every
 * handle a pass reads or writes is declared by this graph or resident (code 1); every read is written by
 * an earlier pass, uploaded, or resident (code 2); every earlier pass that shares a resource with this one,
 * where one of the two writes it, is named in this pass's `after` (code 3). A declared handle that is
 * already resident, or not greater than every handle the executor has issued, is malformed (code 4), and so
 * is any structural fault. A pipeline a pass names must be declared by this graph or held by the device (code 1,
 * with the pass index and the pipeline handle). A release of a handle that is not resident is code 1.
 *
 *   NYN_GPU_KIND_RENDERED (51): the flight report, then the copied-out bytes.
 *     word 0  passes run
 *     word 1  copied out: 1 when the image was read back, 0 otherwise
 *     word 2  spans known: 1 when every pass's device span is known (dispatch, draw and clear alike), 0
 *             otherwise
 *     word 3  gpu_ns: the sum of the known spans, in nanoseconds
 *     word 4  presented: 1 when the present target was presented, 0 otherwise
 *     word 5  readback length N: width x height x 4 when copied out, else 0
 *     words 6 to 5 + passes  the device span of each pass, in nanoseconds (zero for a span not known)
 *     then N bytes  the image's pixels, row by row from the top, tightly packed. When the header's copy-out
 *             word is NYN_GRAPH_COPY_OUT_REF the N bytes are not in the reply: in their place is one word,
 *             the address of a state-heap block (nyn_buffer_alloc, N bytes) holding them, which the program
 *             takes over. Word 5 is still N.
 *   NYN_GPU_KIND_GRAPH_REFUSED (52): the graph was judged and refused; nothing was run.
 *     word 0  code: 1 unknown handle, 2 read before write, 3 missing dependency, 4 malformed,
 *             5 unknown graph id (a replay; word 2 the id), 6 retained graphs full (word 2 the id)
 *     word 1  pass index the refusal was found in (zero for code 4; the pass count for a release)
 *     word 2  the handle named (the unknown or unwritten resource, or the shared one; for codes 5 and 6 the graph id)
 *     word 3  the earlier pass the missing dependency is on (code 3)
 *   NYN_GPU_KIND_GRAPH_FAILED (53): a mapped kind answered with a failure, and the graph stopped.
 *     word 0  index: the resource (stage 1, 5), the pass (stage 2), the release (stage 4), else zero
 *     word 1  stage: NYN_GRAPH_STAGE_CREATE (1), _PASS (2), _COPY_OUT (3), _DESTROY (4),
 *             _UPLOAD (5), _PRESENT (6)
 *     word 2  the kind the mapped handler answered with
 *     word 3  the first word of that answer (its failure's phase, or the reply's first word)
 *   The resources made by this graph before the failure are destroyed before this answer.
 *
 * A graph whose reply cannot be queued, for lack of reply room, is not performed at all.
 *
 * Every recordable graph (draws, copies and clears only) is recorded into one of the device's FRAME SLOTS (WG-2771,
 * `nyn_effect_flight.h`): a command pool and buffer that are reset, never remade, a fence, a timestamp query pool
 * and an acquire semaphore per slot, and a render-done semaphore per swapchain image of each attached window. A
 * graph that presents records its blit into the swapchain image in the same command buffer as its passes and is
 * submitted once. A RENDER_GRAPH (50) waits for its own fence before it replies; a frame in flight (below) does not.
 *
 * Frames in flight (render family kinds 54 to 57, WG-2771, docs/pure-gpu.md section 10.2).
 *   NYN_GPU_KIND_RENDER_IN_FLIGHT (54): a render graph payload, exactly as kind 50's, with four more rules,
 *       each refused as malformed (code 4): every pass is a draw, a copy or a clear; every declaration is
 *       resident (a frame in flight destroys nothing after its passes); the graph releases nothing; and its
 *       copy-out word is 0 or NYN_GRAPH_COPY_OUT_REF (2). The frame takes the device's next slot in turn and waits
 *       for nothing of its own: the slot's previous frame was retired before this command began. It acquires the
 *       window's next image with the slot's semaphore (no host wait), records its passes, its copy-out into the
 *       slot's own host-visible buffer, and its blit, submits once and presents. Then it RETIRES the oldest frame
 *       still pending while more than (slots - 1) are, waiting for that frame's fence (never this frame's) and
 *       reading its stamps and its copied-out pixels. The reply carries that retired frame as `previous`, so a
 *       frame's spans arrive one frame late with two slots. The slot count is two, or three when the environment
 *       variable NYN_FRAME_SLOTS is 3; it is fixed when the device's first slot is made.
 *   NYN_GPU_KIND_IN_FLIGHT (55): the flight report, NYN_FLIGHT_REPORT_HEADER_WORDS (12) words, then the previous
 *       frame's spans, then its copied-out pixels' block:
 *     word 0  previous request: the identity of the frame retired by this command, zero when none was
 *     word 1  previous passes P (zero when none)
 *     word 2  previous spans known: 1 when every span of the previous frame (its passes and its blit) is known
 *     word 3  previous gpu_ns: the sum of its known pass spans and its blit span
 *     word 4  previous blit ns: the span of its blit into the swapchain (zero when it presented nothing)
 *     word 5  previous readback length N: the bytes it copied out (zero for none)
 *     word 6  presented: 1 when this frame was presented
 *     word 7  rebuild: 1 when the swapchain is out of date (at the acquire, nothing of this frame was submitted;
 *             at the present, the frame was submitted and not shown). The program drains and rebuilds.
 *     word 8  lost: 1 when the surface is gone; the program detaches
 *     word 9  the swapchain image index this frame presented (zero when it presented nothing)
 *     word 10 the slot this frame was recorded into (NYN_FLIGHT_NO_SLOT when nothing was submitted)
 *     word 11 pending: frames still in flight after this reply
 *     words 12 to 11 + P  the previous frame's pass spans, in nanoseconds
 *     then, when N is non-zero, one word: the address of a state-heap block (nyn_buffer_alloc, N bytes) holding
 *             the previous frame's copied-out pixels, which the program takes over.
 *     then the previous frame's draw counters (WG-3191, docs/asset-synthesis.md 12.4), appended last, always
 *             NYN_FLIGHT_COUNT_WORDS * (1 + P) words: the frame's total block, then one block per pass 0 to P - 1.
 *             A block is NYN_FLIGHT_COUNT_WORDS (6) u64 words, in this order:
 *               block word 0  draw_calls: vkCmdDraw* calls recorded (one per direct draw, one per indirect draw)
 *               block word 1  draws: direct draws, plus each indirect draw's draw count
 *               block word 2  instances: direct instance counts; indirect: the sum of instanceCount of the commands
 *               block word 3  triangles: index_count / 3 * instances (indirect: per command, summed)
 *               block word 4  indices: index_count * instances, the index fetches (indirect: per command, summed)
 *               block word 5  flags: bit 0 inexact (an indirect command the graph wrote no bytes for: the counts of
 *                             that draw are lower bounds), bit 1 overflow (a sum passed 2^64 - 1; that counter is
 *                             then not exact). Both are joined over the block's draws.
 *             The total block is the sum of the pass blocks. A frame with no draws, and no frame, report zeros.
 *             The reply is NYN_FLIGHT_REPLY_BYTES at most. The pipeline statistics of a development build are
 *             reported separately (C.14) and are the independent cross-check of indices.
 *   NYN_GPU_KIND_DRAIN (56), 8 bytes: device. Waits for every frame still in flight on the device, oldest first.
 *   NYN_GPU_KIND_DRAINED (57): the flight report of the NEWEST frame it retired (words 0 to 5, the spans, the
 *       block and the draw counters as above), word 6 the number of frames it retired, word 11 the frames still
 *       pending (zero), words 7 to 10 zero. Its draw counters are summed over every frame the call retired (WG-3342:
 *       each pass block pass by pass, the total, flags joined, overflow detected), plus the counters of any frame
 *       whose report an earlier call or quiesce dropped. With three slots the older of two retired frames has its
 *       spans and pixels dropped, but not its counters.
 *   A frame in flight that fails is answered as kind 50's are (NYN_GPU_KIND_GRAPH_REFUSED, _GRAPH_FAILED). Any
 *   other render-family command first drains every device's pending frames, dropping their reports: a
 *   RENDER_GRAPH, a readback, a resource command, a rebuild, a detach and a close never race a frame in flight.
 *   The retained kinds 58 to 60 (below) join 54 and 56 in this exemption: they retire nothing.
 */
#define NYN_GPU_KIND_RENDER_GRAPH          50u
#define NYN_GPU_KIND_RENDERED              51u
#define NYN_GPU_KIND_GRAPH_REFUSED         52u
#define NYN_GPU_KIND_GRAPH_FAILED          53u
#define NYN_GRAPH_HEADER_WORDS             8u
#define NYN_GRAPH_RESOURCE_WORDS           6u
#define NYN_GRAPH_UPLOAD_WORDS             3u
#define NYN_GRAPH_UPLOAD_REF_WORDS         4u
#define NYN_GRAPH_UPLOAD_REF               1u
#define NYN_GRAPH_COPY_OUT_REF             2u
#define NYN_GRAPH_PASS_WORDS               66u
#define NYN_GRAPH_PIPELINE_HEADER_WORDS    45u
#define NYN_GRAPH_RESOURCE_MAX             48u
#define NYN_GRAPH_PASS_MAX                 16u  /* a four-sample frame with shadow maps and its copies is ten passes */
#define NYN_GRAPH_REPORT_HEADER_WORDS      6u
#define NYN_GRAPH_REFUSAL_BYTES            32u
#define NYN_GRAPH_FAILED_BYTES             32u
#define NYN_GRAPH_BINDING_COUNT            5u   /* dispatch and draw pass words: binding count */
#define NYN_GRAPH_HANDLE0                  6u   /* dispatch and draw pass words: binding handle i at 6 + i */
#define NYN_GRAPH_ACCESS0                  14u  /* dispatch pass words: binding access of i at 14 + i */
#define NYN_GRAPH_BINDING_INLINE           8u   /* bindings 0 to 7 use words 6 to 13 and 14 to 21 */
#define NYN_GRAPH_HANDLE8                  58u  /* binding 8 to 11 handles at words 58 to 61 */
#define NYN_GRAPH_ACCESS8                  62u  /* binding 8 to 11 access at words 62 to 65 */
#define NYN_GRAPH_HANDLE_WORD(i) \
    ((i) < NYN_GRAPH_BINDING_INLINE ? NYN_GRAPH_HANDLE0 + (i) : NYN_GRAPH_HANDLE8 + ((i) - NYN_GRAPH_BINDING_INLINE))
#define NYN_GRAPH_ACCESS_WORD(i) \
    ((i) < NYN_GRAPH_BINDING_INLINE ? NYN_GRAPH_ACCESS0 + (i) : NYN_GRAPH_ACCESS8 + ((i) - NYN_GRAPH_BINDING_INLINE))
#define NYN_GRAPH_AFTER                    22u  /* pass word: earlier passes it depends on, as bits */
#define NYN_GRAPH_PUSH_COUNT               23u  /* pass word: push-constant byte count */
#define NYN_GRAPH_PUSH0                    24u  /* pass words: push-constant bytes, 16 words */
#define NYN_GRAPH_PUSH_WORDS               16u
#define NYN_GRAPH_COLOUR_TARGET            40u
#define NYN_GRAPH_DEPTH_TARGET             41u
#define NYN_GRAPH_DRAW_CLEAR               42u
#define NYN_GRAPH_VERTEX_BUFFER            43u
#define NYN_GRAPH_INDEX_BUFFER             44u
#define NYN_GRAPH_INDEX_COUNT              45u
#define NYN_GRAPH_INSTANCE_COUNT           46u
#define NYN_GRAPH_FIRST_INDEX              47u
#define NYN_GRAPH_DRAW_FORM                2u   /* draw pass word: NYN_GRAPH_DRAW_INDEXED or _PULLED */
#define NYN_GRAPH_FIRST_INSTANCE           3u   /* draw pass word: the first instance, both forms */
#define NYN_GRAPH_DRAW_INDEXED             0u
#define NYN_GRAPH_DRAW_PULLED              1u
#define NYN_GRAPH_DRAW_INDIRECT            2u   /* indexed, several at once, from an indirect buffer (WG-3181) */
#define NYN_GRAPH_DRAW_COUNT               45u  /* indirect form: word 45 the draw count (the index count word) */
#define NYN_GRAPH_INDIRECT_BUFFER          46u  /* indirect form: word 46 the indirect buffer handle */
#define NYN_GRAPH_INDIRECT_OFFSET          47u  /* indirect form: word 47 the byte offset of the first command */
#define NYN_GRAPH_INDIRECT_COMMAND_BYTES   20u  /* VkDrawIndexedIndirectCommand */
#define NYN_GRAPH_LOAD_OPS                 48u  /* draw pass word: load ops, bit 0 colour, bit 1 depth */
#define NYN_GRAPH_LOAD_COLOUR              1u
#define NYN_GRAPH_LOAD_DEPTH               2u
#define NYN_GRAPH_SAMPLES_ONE              1u
#define NYN_GRAPH_SAMPLES_MSAA             4u
#define NYN_GRAPH_RESOURCE_KIND_BUFFER     0u
#define NYN_GRAPH_RESOURCE_KIND_IMAGE      1u
#define NYN_GRAPH_RESOURCE_KIND_PIPELINE   2u
#define NYN_GRAPH_RESOURCE_KIND_RELEASE    3u
#define NYN_GRAPH_RESOURCE_KIND_MASK       0xFFu
#define NYN_GRAPH_RESOURCE_RESIDENT        0x100u  /* resource word 1 flag: kinds 0 to 2 only */
#define NYN_GRAPH_PASS_DISPATCH            0u
#define NYN_GRAPH_PASS_DRAW                1u
#define NYN_GRAPH_PASS_CLEAR               2u
#define NYN_GRAPH_PASS_DRAW_EXTRA          3u   /* a further draw of the draw group its preceding DRAW record heads */
#define NYN_GRAPH_PASS_COPY                4u   /* copy a colour image into a buffer: word 1 the image, 2 the buffer, 3 the byte offset */
#define NYN_GRAPH_DRAW_MAX                 8u   /* draws in one draw group: the head and its extras */
#define NYN_GRAPH_DRAW_EXTRA_MAX           (NYN_GRAPH_DRAW_MAX - 1u)
#define NYN_GRAPH_EXTRA_COUNT              4u   /* draw pass word: the DRAW_EXTRA records that follow the head */
#define NYN_GRAPH_VIEWPORT                 49u  /* draw pass words 49 to 52: viewport x, y, width, height */
#define NYN_GRAPH_SCISSOR                  53u  /* draw pass words 53 to 56: scissor x, y, width, height */
#define NYN_GRAPH_RESOLVE                  57u  /* draw pass word: the one-sample resolve image, or zero (none) */
#define NYN_GRAPH_ACCESS_READ              1u
#define NYN_GRAPH_ACCESS_WRITE             2u
#define NYN_GRAPH_STAGE_CREATE             1u
#define NYN_GRAPH_STAGE_PASS               2u
#define NYN_GRAPH_STAGE_COPY_OUT           3u
#define NYN_GRAPH_STAGE_DESTROY            4u
#define NYN_GRAPH_STAGE_UPLOAD             5u
#define NYN_GRAPH_STAGE_PRESENT            6u
#define NYN_GPU_IMAGE_READBACK_BYTES       16u
#define NYN_GPU_IMAGE_CLEAR_BYTES          24u
#define NYN_GPU_ATTACH_WINDOW_BYTES        24u
#define NYN_GPU_PRESENT_BYTES              16u
#define NYN_GPU_WINDOW_ONLY_BYTES          8u
#define NYN_GPU_PHASE_WINDOW               8u  /* attach, rebuild or detach refused or failed */
#define NYN_GPU_PHASE_PRESENT              9u  /* a present refused or failed */
#define NYN_GPU_PRESENT_MAILBOX            0u  /* attach: MAILBOX (FIFO when not offered) */
#define NYN_GPU_PRESENT_FIFO               1u  /* attach: FIFO, the display's refresh (vsync) */
#define NYN_GPU_PRESENT_IMMEDIATE          2u  /* attach: IMMEDIATE (FIFO when not offered) */
#define NYN_GPU_PRESENT_UNCAPPED           3u  /* attach: IMMEDIATE, else MAILBOX, else FIFO */
#define NYN_GPU_KIND_RENDER_IN_FLIGHT      54u
#define NYN_GPU_KIND_IN_FLIGHT             55u
#define NYN_GPU_KIND_DRAIN                 56u
#define NYN_GPU_KIND_DRAINED               57u
#define NYN_GPU_DRAIN_BYTES                8u
#define NYN_FLIGHT_REPORT_HEADER_WORDS     12u
#define NYN_FLIGHT_COUNT_WORDS             6u   /* a draw counter block (WG-3191), layout under kind 55 above */
/* The largest flight report: the header, the pass spans, the copied-out block word, then the counter blocks (the
 * total and one per pass). */
#define NYN_FLIGHT_REPLY_BYTES (8u * (NYN_FLIGHT_REPORT_HEADER_WORDS + NYN_GRAPH_PASS_MAX + 1u \
                                      + NYN_FLIGHT_COUNT_WORDS * (1u + NYN_GRAPH_PASS_MAX)))
#define NYN_FLIGHT_NO_SLOT                 0xFFFFFFFFu

/*
 * Retained graphs (kinds 58 to 61, stage T5, docs/gpu-renderer.md C.1 "Retained graphs"). A program describes a
 * graph once; the executor keeps it (parsed, judged, with the digest of its plan shape) under a program-chosen
 * graph id, a non-zero u32 per device. A retained frame is a frame in flight: same slots, same reply (kind 55),
 * same rules for what it may contain.
 *   NYN_GPU_KIND_RENDER_RETAIN (58): u64 graph_id, then kind 54's payload. Answers kind 55, or 52 / 53.
 *       The graph declares no resource and every upload is a resident write. The executor keeps the graph with the
 *       write bytes dropped and only the write handles (in order), the shape words and the digest. Registering an id
 *       the device holds replaces it. A refused register stores nothing and leaves an existing entry untouched.
 *   NYN_GPU_KIND_RENDER_RETAINED (59): a 32-byte header, u64 device, graph_id, W, R; then W write records of 4 words
 *       (handle, NYN_GRAPH_UPLOAD_REF (1), N, address, as a by-reference upload record); then R range records of
 *       NYN_GRAPH_RANGE_WORDS (6) words (pass, draw, index_count, instance_count, first_index, first_instance); then
 *       family-10 owned records for the W writes, in order, as kind 50's `render`. Answers kind 55, or 52 / 53.
 *       No parse, no freshness, validation, pipeline check or resolve: those were done at registration. Checks: the id
 *       is held; W equals the stored write count and each handle equals the stored one; each N is non-zero and a
 *       multiple of four; each range names a draw pass of the graph and a draw below 1 + extra_count of its group
 *       (draw 0 is the head, draw k the k-th extra). Ranges apply to this frame only; the stored graph is the baseline
 *       and is never changed. The plan is found by the stored digest and shape words (cached, else compiled from them).
 *       A range's index_count and first_index are the draw's vertex_count and first_vertex when the draw is pulled
 *       (a non-indexed draw that pulls its vertices, NYN_GRAPH_DRAW_PULLED): the executor stores both in the
 *       index_count and first_index fields, so one range record serves both forms.
 *   NYN_GPU_KIND_GRAPH_RELEASE (60): NYN_GPU_GRAPH_RELEASE_BYTES (16): device, graph_id. Answers kind 61.
 *   NYN_GPU_KIND_GRAPH_RELEASED (61): graph_id, held (graphs the device still holds), found (1 when it held the id).
 *   Capacity: NYN_GPU_RETAINED_MAX (8) per device, refusal not eviction. The executor never forgets a graph on its
 *       own: a register of a ninth id is refused (code NYN_GRAPH_REFUSAL_RETAINED_FULL, word 2 the id), a replace of
 *       a held id always succeeds.
 *   Refusals (kind 52, word 0): NYN_GRAPH_REFUSAL_UNKNOWN_GRAPH (5), a replay of an id the device does not hold
 *       (word 2 the graph id); NYN_GRAPH_REFUSAL_RETAINED_FULL (6), (word 2 the id). Everything else is code 4,
 *       malformed: id 0, a write set that differs from the registered one, a range out of bounds, a range word
 *       above 0xFFFFFFFF (refused by name in the development trace, never truncated; WG-3342), a graph that
 *       declares resources or is not a frame in flight.
 *   Invalidation: C.1 states that anything that could invalidate a stored graph drops it. The program's side of that
 *       rule (docs/gpu-renderer.md C.11 "Forgetting") forgets the graph on a swapchain rebuild or window detach, on
 *       destroying a resident resource the graph names, on a flight report of rebuild or lost, and on a refusal of
 *       unknown_graph; the next frame registers. A close drops every graph. A refused replay renders nothing.
 */
#define NYN_GPU_KIND_RENDER_RETAIN         58u
#define NYN_GPU_KIND_RENDER_RETAINED       59u
#define NYN_GPU_KIND_GRAPH_RELEASE         60u
#define NYN_GPU_KIND_GRAPH_RELEASED        61u
#define NYN_GRAPH_REFUSAL_UNKNOWN_GRAPH    5u
#define NYN_GRAPH_REFUSAL_RETAINED_FULL    6u
#define NYN_GPU_RETAINED_MAX               8u
#define NYN_GRAPH_RANGE_WORDS              6u
#define NYN_GRAPH_RETAINED_HEADER_BYTES    32u
#define NYN_GPU_GRAPH_RELEASE_BYTES        16u

/*
 * The window family (code 3, `NYN_PROGRAM_FAMILY_WINDOW`), implemented in this
 * file's window section. A window is named to a program by an integer **handle**,
 * never an address: the low byte is the executor's slot number plus one and the
 * rest is a generation, so a closed handle names nothing and is never reused. The
 * handle 0 names no window and is what a refused open answers with.
 *
 * Commands (payloads little-endian):
 *   WINDOW_OPEN       u32 width, u32 height, UTF-8 title (the rest of the payload)
 *   WINDOW_SET_TITLE  u64 handle, UTF-8 title (the rest of the payload)
 *   WINDOW_CLOSE      u64 handle
 *   WINDOW_PRESENT_PIXELS  u64 handle, u32 width, u32 height, then exactly
 *                     width * height * 4 bytes of 32-bit BGRA pixels, top row
 *                     first (the rest of the payload). Stretched to the client
 *                     area by StretchDIBits. Capped by the 64 KB batch.
 *   WINDOW_PRESENT_PIXELS_REF  u64 handle, u32 width, u32 height, then a 16-byte descriptor, u64
 *                     address then u64 length, of width * height * 4 bytes of pixels in the program's
 *                     storage, read in place and released by the host after the command
 *                     (NYN_PROGRAM_FAMILY_OWNED). Answers WINDOW_PRESENTED like the inline form.
 *
 * Replies, one per command:
 *   WINDOW_OPENED     u64 handle (0 when refused); answers WINDOW_OPEN
 *   WINDOW_ANSWERED   u64 handle, u32 status; answers SET_TITLE and CLOSE, with
 *                     WINDOW_ANSWER_* below. One kind answers both, so the Nyn wire
 *                     (`libraries/program/src/wire.nyn`) maps it to one event,
 *                     `window_answered(id, status)`, and the program tells the two apart by
 *                     the identity it gave each command.
 *   WINDOW_PRESENTED  u64 handle, u32 status (WINDOW_ANSWER_*), u32 scan lines
 *                     copied; answers WINDOW_PRESENT_PIXELS. A minimised window
 *                     (empty client area) is refused, with no lines copied.
 *
 * Events, delivered to the next step, produced by the executor's window thread (which
 * owns every window and pumps its messages all the time) and handed over by
 * `nyn_program_poll`, carrying identity zero (they answer no command):
 *   WINDOW_RESIZED          u64 handle, u32 client width, u32 client height
 *   WINDOW_CLOSE_REQUESTED  u64 handle. The window is **not** destroyed: the
 *                           program decides, by sending WINDOW_CLOSE.
 *   WINDOW_FOCUS            u64 handle, u8 gained (1) or lost (0)
 */
#define NYN_PROGRAM_WINDOW_KIND_OPEN 0u
#define NYN_PROGRAM_WINDOW_KIND_SET_TITLE 1u
#define NYN_PROGRAM_WINDOW_KIND_CLOSE 2u
#define NYN_PROGRAM_WINDOW_KIND_OPENED 3u
#define NYN_PROGRAM_WINDOW_KIND_ANSWERED 4u
#define NYN_PROGRAM_WINDOW_KIND_RESIZED 5u
#define NYN_PROGRAM_WINDOW_KIND_CLOSE_REQUESTED 6u
#define NYN_PROGRAM_WINDOW_KIND_FOCUS 7u
#define NYN_PROGRAM_WINDOW_KIND_PRESENT_PIXELS 8u
#define NYN_PROGRAM_WINDOW_KIND_PRESENTED 9u
#define NYN_PROGRAM_WINDOW_KIND_PRESENT_PIXELS_REF 10u

/* The status a WINDOW_ANSWERED reply carries. */
#define NYN_PROGRAM_WINDOW_ANSWER_DONE 0u
#define NYN_PROGRAM_WINDOW_ANSWER_NO_SUCH_WINDOW 1u
#define NYN_PROGRAM_WINDOW_ANSWER_REFUSED 2u

/*
 * Dispatch a step's command list, in list order (spec §117, §151.6): judge every
 * envelope, then perform each command and queue its result event.
 *
 * The whole list is judged before anything runs. A family code that is reserved
 * or not in the table traps as `unknown-operation`; a payload range that runs
 * past `byte_count` traps as `arena-reference-out-of-range`. A family the table
 * holds with no handler answers `NYN_PROGRAM_KIND_UNSUPPORTED` and runs nothing.
 * Every event carries its command's family and identity; its payload, if any, is
 * the handler's, copied into the queue's byte region.
 *
 * Returns how many events were queued. If the queue has no room for `count` more
 * event headers, nothing is run or written and the answer is zero. A reply whose
 * payload does not fit the queue's byte region is not queued and is not counted,
 * so a short answer is the caller's to detect in both cases. A null `queue`, a
 * null `commands` with a non-zero `count`, or a null `bytes` with a non-zero
 * `byte_count` is a misuse and traps.
 *
 * This is the list dispatcher. The runtime's entry is `nyn_program_dispatch`
 * (defined in `nyn_effects.c`), which unpacks a `nyn_program_batch`, calls this,
 * and keeps the replies for `nyn_program_take_results` to deliver to the next step.
 */
extern uint32_t nyn_effect_dispatch_commands(const nyn_program_envelope *commands,
                                             uint32_t count, const uint8_t *bytes,
                                             uint32_t byte_count, nyn_program_queue *queue);

/* ------------------------------------------------------------------------ */
/* Failure categories — expected outcomes, and therefore values               */
/* ------------------------------------------------------------------------ */

/*
 * Mirrors `nyn_effects::FailureCategory` slot for slot. Appended, never
 * inserted: the slot is written into the record's `failure` byte, so it appears
 * in every capture and every observability record.
 *
 * Slot 0 is `UNRECORDED` and not `NONE`, so that a zeroed result never reads as
 * a success.
 */
typedef enum {
    NYN_EFFECT_FAILURE_UNRECORDED    = 0,
    NYN_EFFECT_FAILURE_NONE          = 1,
    NYN_EFFECT_FAILURE_NOT_ATTEMPTED = 2,
    NYN_EFFECT_FAILURE_UNSUPPORTED   = 3,
    NYN_EFFECT_FAILURE_NOT_PERMITTED = 4,
    NYN_EFFECT_FAILURE_NOT_FOUND     = 5,
    NYN_EFFECT_FAILURE_UNAVAILABLE   = 6,
    NYN_EFFECT_FAILURE_REJECTED      = 7,
    NYN_EFFECT_FAILURE_EXHAUSTED     = 8,
    NYN_EFFECT_FAILURE_INTERRUPTED   = 9,
    NYN_EFFECT_FAILURE_LOST          = 10,
    NYN_EFFECT_FAILURE_FAULTED       = 11
} nyn_effect_failure;

#define NYN_EFFECT_FAILURE_CATEGORY_COUNT 12

/* ------------------------------------------------------------------------ */
/* Defects — violated invariants, and therefore traps                         */
/* ------------------------------------------------------------------------ */

/*
 * Mirrors `nyn_effects::BatchDefect` slot for slot. **Not** a failure category,
 * and there is no conversion in either direction: the moment "the file was
 * missing" and "the reserved bytes were not zero" share a representation, a
 * program can be handed the second wearing the first's clothes.
 *
 * `IDENTITY_MISMATCH` is declared and is **not checked here**; see
 * `nyn_effect_unchecked_rules` in `nyn_effects.c` for the reason, which is
 * recorded rather than left as a silent absence.
 */
typedef enum {
    NYN_EFFECT_DEFECT_UNKNOWN_OPERATION                  = 0,
    NYN_EFFECT_DEFECT_RESERVED_OPERATION                 = 1,
    NYN_EFFECT_DEFECT_RESERVED_FIELD_NOT_ZERO            = 2,
    NYN_EFFECT_DEFECT_ACTIVE_NOT_ZERO_OR_ONE             = 3,
    NYN_EFFECT_DEFECT_PAYLOAD_WORD_COUNT_TOO_LARGE       = 4,
    NYN_EFFECT_DEFECT_PAYLOAD_WORD_COUNT_BELOW_OPERATION = 5,
    NYN_EFFECT_DEFECT_ARENA_REFERENCE_OUT_OF_RANGE       = 6,
    NYN_EFFECT_DEFECT_IDENTITY_MISMATCH                  = 7,
    /*
     * A payload word the row marks as a handle slot names a slot at or past
     * `handle_count`. A defect and **not** a failure category: a request
     * pointing outside its own batch is a record that is not a record. A slot
     * that exists and holds zero is the other vocabulary entirely — the subject
     * does not exist, which is `NYN_EFFECT_FAILURE_NOT_FOUND` with the native
     * command never entered.
     */
    NYN_EFFECT_DEFECT_HANDLE_SLOT_OUT_OF_RANGE           = 8,
    /*
     * The three ADR-002 added, appended because the slot addresses the label
     * table on both sides of the boundary.
     *
     * `ARENA_WORD_NOT_DECLARED`: the record's own arena-word mask is not the one
     * its operation's row declares. The registry is the authority on what an
     * operation means and the record on what this instance is; a disagreement is
     * a record that would be folded one way by a reader and read another way by
     * a handler, and neither reading is safe to prefer.
     *
     * `ARENA_WORD_IS_ALSO_HANDLE_SLOT`: one word declared both a range into the
     * batch's bytes and a slot into its table, which would be bounds-checked
     * against two different lengths.
     *
     * `ARENA_SCHEMA_VIOLATED`: the bytes a declared range names are not the
     * length the operation's arena schema computes. **A length claim and nothing
     * else** — no field's meaning is read — which is what keeps this component
     * striding a registered table rather than parsing a stream.
     */
    NYN_EFFECT_DEFECT_ARENA_WORD_NOT_DECLARED            = 9,
    NYN_EFFECT_DEFECT_ARENA_WORD_IS_ALSO_HANDLE_SLOT     = 10,
    NYN_EFFECT_DEFECT_ARENA_SCHEMA_VIOLATED              = 11,
    /*
     * An element of a described array names a handle slot the batch does not
     * have. `NYN_EFFECT_DEFECT_HANDLE_SLOT_OUT_OF_RANGE` one level in: that one
     * is a payload word a producer wrote, this one is a command inside a stream.
     * Two names because the fix is in two different places, and ADR-001 §7.2's
     * `element_handle_words` column is what makes the second checkable at all.
     */
    NYN_EFFECT_DEFECT_ELEMENT_HANDLE_SLOT_OUT_OF_RANGE   = 12
} nyn_effect_defect;

#define NYN_EFFECT_DEFECT_COUNT 13

/*
 * How many of `nyn_effects::BATCH_CHECKS`'s rules this component judges.
 *
 * Declared here rather than in `nyn_effects.c` so `self_test.c` prints the
 * number the compiled rule table actually has — it used to print a literal `7`
 * beside a table of seven, which is a figure with no gate behind it in a file
 * whose whole job is gates. `nyn_effect_checks`'s length is asserted against it.
 *
 * `checked + unchecked == nyn_effects::BATCH_CHECKS` is the agreement
 * `apps/nyn/tests/effect_executor.rs` (removed in 48125d6e3) holds the two sides to; the identity rule
 * is the one this component does not judge, and `nyn_effect_unchecked_rules`
 * says why.
 */
#define NYN_EFFECT_CHECK_COUNT 11

/* ------------------------------------------------------------------------ */
/* The reserved halfword, and what ADR-002 spent of it                        */
/* ------------------------------------------------------------------------ */

/*
 * `nyn_effect_request::reserved` is two bytes at offset 30. Its **low eight
 * bits** are the arena-word mask — bit i set means payload word i is a packed
 * `(offset, length)` into the batch's arena rather than a number — and its high
 * eight remain reserved and must still be zero.
 *
 * Mirrors `nyn_effects::ARENA_WORDS_MASK` and `RESERVED_ZERO_MASK`. The mask is
 * folded into every request identity by both the Rust and the Nyn
 * implementations of `nyn.effect.request.v2`; this component never recomputes an
 * identity and reads the mask only to decide which words to bounds-check.
 */
#define NYN_EFFECT_ARENA_WORDS_MASK   0x00FFu
#define NYN_EFFECT_RESERVED_ZERO_MASK 0xFF00u

/* ------------------------------------------------------------------------ */
/* The result's envelope, and asynchronous tickets (NYN-02-036)              */
/* ------------------------------------------------------------------------ */

/*
 * `nyn_effect_result::reserved`, byte 31, is the result's **envelope**. Its low
 * nibble is the result schema version and, in a v2 record, its high nibble is
 * spec §131's slot state. Mirrors `nyn_effects::outcome`, whose module
 * documentation is the account of why; what is here is the numbers.
 *
 * **Version 0 is `nyn.effect.result.v1`**, which is every record this executor
 * wrote before NYN-02-036 and every record a row that answers in v1 still
 * writes: byte 31 zero, exactly as before. No byte of an existing capture gains
 * a meaning. **Version 2 is `nyn.effect.result.v2`.** Which one a row answers
 * in is `nyn_effects_operation_result_schema` below.
 */
#define NYN_EFFECT_RESULT_VERSION_MASK  0x0Fu
#define NYN_EFFECT_RESULT_STATE_SHIFT   4
#define NYN_EFFECT_RESULT_SCHEMA_LEGACY 0u
#define NYN_EFFECT_RESULT_SCHEMA_V2     2u
#define NYN_EFFECT_RESULT_ENVELOPE(version, state) \
    ((uint8_t)((((unsigned)(state)) << NYN_EFFECT_RESULT_STATE_SHIFT) | ((unsigned)(version))))

/*
 * §131's four slot states, behind the zero that means none was written.
 * Mirrors `nyn_effects::SlotState` slot for slot.
 */
typedef enum {
    NYN_EFFECT_SLOT_UNRECORDED = 0,
    NYN_EFFECT_SLOT_INACTIVE   = 1,
    NYN_EFFECT_SLOT_COMPLETE   = 2,
    NYN_EFFECT_SLOT_PENDING    = 3,
    NYN_EFFECT_SLOT_FAILED     = 4
} nyn_effect_slot_state;

#define NYN_EFFECT_SLOT_STATE_COUNT 5

/*
 * What happened to a ticket: payload word 2 of a ticket-bearing v2 result,
 * whose words 0 and 1 are the ticket's handle-table slot and generation.
 * Mirrors `nyn_effects::AsyncEvent`.
 */
typedef enum {
    NYN_EFFECT_ASYNC_NONE                      = 0,
    NYN_EFFECT_ASYNC_ACCEPTED                  = 1,
    NYN_EFFECT_ASYNC_PROGRESSED                = 2,
    NYN_EFFECT_ASYNC_CANCEL_REQUESTED          = 3,
    NYN_EFFECT_ASYNC_DELIVERED                 = 4,
    NYN_EFFECT_ASYNC_CANCELLATION_ACKNOWLEDGED = 5,
    NYN_EFFECT_ASYNC_RELEASED                  = 6,
    NYN_EFFECT_ASYNC_RETIRED                   = 7,
    NYN_EFFECT_ASYNC_REFUSED                   = 8
} nyn_effect_async_event;

#define NYN_EFFECT_ASYNC_EVENT_COUNT 9
#define NYN_EFFECT_TICKET_WORDS      3

/*
 * One handle-table word holding an asynchronous operation's state — the
 * **caller's** memory, which is how an operation outlives one crossing while
 * this component holds no writable state of its own:
 *
 *   bits  0..31  generation   0 = never issued
 *        32..47  progress     the family's own field
 *        48..55  phase        a `nyn_effect_async_phase`
 *            56  final        this generation is the slot's last
 *        57..63  reserved     must be zero
 *
 * Generations step by one and never wrap: at the slot's limit the release
 * retires the slot, and a retired slot never accepts again. So a ticket — a
 * slot and a generation — names one acceptance for the life of the table, and
 * a stale ticket cannot resolve to a reused resource. Mirrors
 * `nyn_effects::TicketSlot`.
 */
typedef enum {
    NYN_EFFECT_PHASE_IDLE             = 0,
    NYN_EFFECT_PHASE_PENDING          = 1,
    NYN_EFFECT_PHASE_CANCEL_REQUESTED = 2,
    NYN_EFFECT_PHASE_DELIVERED        = 3,
    NYN_EFFECT_PHASE_RETIRED          = 4
} nyn_effect_async_phase;

#define NYN_EFFECT_ASYNC_PHASE_COUNT     5
#define NYN_EFFECT_TICKET_PROGRESS_SHIFT 32
#define NYN_EFFECT_TICKET_PHASE_SHIFT    48
#define NYN_EFFECT_TICKET_FINAL_BIT      56
#define NYN_EFFECT_TICKET_RESERVED_MASK  0xFE00000000000000ull

#define NYN_EFFECT_TICKET_GENERATION(word) ((uint32_t)((word) & 0xFFFFFFFFull))
#define NYN_EFFECT_TICKET_PROGRESS(word) \
    ((uint32_t)(((word) >> NYN_EFFECT_TICKET_PROGRESS_SHIFT) & 0xFFFFull))
#define NYN_EFFECT_TICKET_PHASE(word) \
    ((uint32_t)(((word) >> NYN_EFFECT_TICKET_PHASE_SHIFT) & 0xFFull))
#define NYN_EFFECT_TICKET_FINAL(word) \
    ((uint32_t)(((word) >> NYN_EFFECT_TICKET_FINAL_BIT) & 1ull))
#define NYN_EFFECT_TICKET_COMPOSE(generation, phase, progress, last)                      \
    (((uint64_t)(uint32_t)(generation))                                                   \
     | (((uint64_t)((progress) & 0xFFFFu)) << NYN_EFFECT_TICKET_PROGRESS_SHIFT)           \
     | (((uint64_t)((phase) & 0xFFu)) << NYN_EFFECT_TICKET_PHASE_SHIFT)                   \
     | (((uint64_t)((last) & 1u)) << NYN_EFFECT_TICKET_FINAL_BIT))

/*
 * How many words `nyn_effects_outcome_contract` publishes: every number above,
 * plus the two admissibility tables (which failure categories each slot state
 * admits, which states each event admits), in `nyn_effects::OUTCOME_CONTRACT`'s
 * order, so `apps/nyn/tests/spec02_036.rs` (removed in 4cbf1be92) compares compiled array against
 * compiled array.
 */
#define NYN_EFFECT_OUTCOME_CONTRACT_WORDS 26

/* ------------------------------------------------------------------------ */
/* Arena schemas — the shape of a described payload, as data                  */
/* ------------------------------------------------------------------------ */

/*
 * ADR-001 §4's B-3 draws the line this table is on:
 *
 *   It is admissible for the privileged component to *stride a table whose
 *   shape a registry column declares*. It is not admissible for it to parse a
 *   self-describing stream whose grammar lives only in the decoder.
 *
 * A schema states, entirely in numbers a **registry** holds: a fixed header
 * size, and up to `NYN_EFFECT_ARENA_SCHEMA_SECTIONS` arrays, each with a stride
 * and a maximum count the registry states and an element count read from a byte
 * offset inside the header. From that alone the inspector computes the exact
 * length a conforming description has and refuses anything else **before** a
 * handler runs. A stride never comes out of the data; only a count does, and a
 * count is bounded by the registry and summed against the declared range.
 *
 * Mirrors `nyn_effects::schema::ARENA_SCHEMAS` id for id, and
 * `nyn_effects_arena_schema` below is what a Rust test reads to compare them.
 */
#define NYN_EFFECT_ARENA_SCHEMA_SECTIONS 2
#define NYN_EFFECT_ARENA_SCHEMA_COUNT    4

#define NYN_EFFECT_SCHEMA_NONE         0
#define NYN_EFFECT_SCHEMA_PIPELINE_V1  1
/*
 * `graphics.rendering_description.v1` — a header of fifty-six bytes and **no
 * section**, which is the second thing a schema is for and was unexercised until
 * `cmd_begin_rendering` gained a depth attachment. The pipeline description
 * needed the arena because it carries two arrays; this one needs it because it
 * carries more fixed fields than the payload words it was allowed to spend. Both
 * are one mechanism answering two pressures, and a schema with no array means
 * the length rule is an *equality* against a constant.
 */
#define NYN_EFFECT_SCHEMA_RENDERING_V1 2

/*
 * `graphics.command_stream.v1` — a byte header carrying a count, then a
 * fixed-stride array of commands whose words 1 and 2 the section's fourth column
 * declares to be **handle slots**. It is the first schema to use that column,
 * which ADR-002 §8.3 recorded as *not built, because no element in any
 * registered schema names a handle slot*. One does now.
 */
#define NYN_EFFECT_SCHEMA_COMMAND_STREAM_V1 3

/*
 * How a caller can be wrong about the *call* rather than about a record.
 *
 * A separate, high-numbered vocabulary on purpose. `nyn_effect_defect`'s codes
 * belong to `crates/nyn-effects`, which appends to them; taking slot 8 here for
 * a null pointer would collide with the next defect that crate declares.
 */
typedef enum {
    NYN_EFFECT_MISUSE_NULL_BATCH    = 1000,
    NYN_EFFECT_MISUSE_NULL_REQUESTS = 1001,
    NYN_EFFECT_MISUSE_NULL_RESULTS  = 1002,
    NYN_EFFECT_MISUSE_NULL_ARENA    = 1003,
    NYN_EFFECT_MISUSE_UNKNOWN_MODE  = 1004,
    NYN_EFFECT_MISUSE_NULL_HANDLES  = 1005
} nyn_effect_misuse;

#define NYN_EFFECT_MISUSE_FIRST 1000
#define NYN_EFFECT_MISUSE_COUNT 6

/* ------------------------------------------------------------------------ */
/* Modes                                                                      */
/* ------------------------------------------------------------------------ */

/*
 * Mode 0 names nothing, for the same reason operation code 0 does and
 * `FailureCategory::Unrecorded` is slot 0: a zeroed or never-written mode must
 * not be a valid instruction to perform anything. Submitting one is a misuse and
 * traps.
 *
 * `DRY_RUN` walks the batch, validates it, admits it, and writes a complete
 * result vector in which nothing was attempted — and calls no handler. It is not
 * a separate traversal: `nyn_effect_dispatch` takes the identical path and
 * differs by one term in one predicate, because a dry run down a *different*
 * path would prove nothing about the executing one.
 */
typedef enum {
    NYN_EFFECT_MODE_UNSPECIFIED = 0,
    NYN_EFFECT_MODE_DRY_RUN     = 1,
    NYN_EFFECT_MODE_EXECUTE     = 2
} nyn_effect_mode;

#define NYN_EFFECT_MODE_COUNT 3

/* ------------------------------------------------------------------------ */
/* Families                                                                   */
/* ------------------------------------------------------------------------ */

/*
 * Mirrors `nyn_effects::EffectFamily`. A family is the unit of *authority*: an
 * executor is linked in per family, so a program that links a filesystem
 * executor has not thereby authorised graphics submission.
 *
 * `RESERVED` is not a placeholder — it is the family of code 0, which names no
 * interaction, and it is also what a test-only operation belongs to: an
 * operation that touches nothing outside the process claims no authority, and
 * "no family" is the honest column for it.
 */
typedef enum {
    NYN_EFFECT_FAMILY_RESERVED            = 0,
    NYN_EFFECT_FAMILY_PLATFORM            = 1,
    NYN_EFFECT_FAMILY_FILESYSTEM          = 2,
    NYN_EFFECT_FAMILY_NETWORK             = 3,
    NYN_EFFECT_FAMILY_AUDIO               = 4,
    NYN_EFFECT_FAMILY_DYNAMIC_LIBRARY     = 5,
    NYN_EFFECT_FAMILY_PROCESS             = 6,
    NYN_EFFECT_FAMILY_GRAPHICS_SUBMISSION = 7
} nyn_effect_family;

#define NYN_EFFECT_FAMILY_COUNT 8

/* ------------------------------------------------------------------------ */
/* The operation table's size                                                 */
/* ------------------------------------------------------------------------ */

/*
 * How many operations this executor's shipped table holds.
 *
 * **Forty-two: slot 0, the reserved one, whose handler is `NULL`; slots 1 and
 * 2, instance and logical device creation; slots 3 to 18, everything a headless
 * clear needs; slots 19 to 28, everything presentation to a window needs; and
 * slots 29 to 41, everything a draw needs.**
 * The admission test every one of them passed is §117's, and it
 * is *not* "is this a Vulkan call": it is **has this call an argument that makes
 * it harmless**. `vkCreateInstance` or `vkCreateDevice` on a malformed input is
 * undefined behaviour rather than a defined no-op, and §117's "Neutralization is
 * not the general answer" names device creation as its own example.
 *
 * The test cuts both ways and both directions were measured rather than reasoned
 * about. Every destruction a clear owes returns normally on a null object
 * handle, so **not one destruction is a row**; and
 * `vkGetImageMemoryRequirements` on a null image is a segmentation fault rather
 * than an empty answer, so a *query* with no neutral argument **is** one. The
 * figures are in `nyn_effect_vulkan.h`.
 *
 * This must equal `nyn_effects::OPERATION_COUNT`, and
 * `apps/nyn/tests/effect_executor.rs` (removed in 48125d6e3) compares the two rather than letting a
 * reader believe a comment.
 */
#define NYN_EFFECT_REGISTERED_OPERATIONS 74

/*
 * `graphics-submission.create_instance` — code 1.
 *
 * Mirrors `nyn_effects::registry::GRAPHICS_CREATE_INSTANCE`, and the two are
 * compared by `apps/nyn/tests/effect_executor.rs` (removed in 48125d6e3).
 *
 * # The request, word by word
 *
 * | word | is |
 * |---|---|
 * | 0 | `layers` — a bitmask over `nyn_vk_layer_names`, the closed table below |
 * | 1 | `extensions` — a bitmask over `nyn_vk_extension_names` |
 * | 2 | `api_version` — the packed Vulkan API version for `VkApplicationInfo` |
 * | 3 | `message_severity` — debug-messenger severity bits; **zero installs no messenger, and is what a program that means to keep its instance passes** |
 * | 4 | `message_type` — debug-messenger type bits |
 * | 5 | `instance_slot` — the handle-table slot the created `VkInstance` is written into |
 *
 * **No word holds an address and no word names arena bytes**, and both are
 * decisions rather than omissions. `executors/effect/nyn_effect_vulkan.h`
 * carries the three reasons no address crosses; the arena is avoided because
 * `crates/nyn-effects/src/entry.rs` records that the Nyn identity fold cannot
 * read the registry, so the Nyn and Rust identity schemes agree only over rows
 * that declare no arena words — and
 * `apps/nyn/tests/effect_describes_without_performing.rs` (removed in 1e2988d52) fails the day one does.
 *
 * Word 5 is a **slot number** and not an address: it is a small integer the
 * program chose, so it is the same on every run and belongs in the identity that
 * folds it. The handle it names lives in the batch's handle table, which nothing
 * folds.
 *
 * A bit set past the end of a name table is a request this component cannot
 * honour, and it answers `UNSUPPORTED` **having called nothing** rather than
 * quietly enabling a shorter list than the program asked for.
 *
 * # The result, word by word
 *
 * | word | is |
 * |---|---|
 * | 0 | `created` — 1 when `vkCreateInstance` produced an instance |
 * | 1 | how many debug messages the callback saw, at any severity |
 * | 2 | how many of those were error-severity, of any type |
 * | 3 | how many of those were error-severity **and** validation-type |
 * | 4 | how many were validation-type, at any severity |
 * | 5 | `retained` — 1 when the caller now owns what is in `instance_slot` |
 *
 * `native_code` carries the `VkResult` itself and `native_known` is 1 exactly
 * when `vkCreateInstance` was entered — which is what lets a reader tell "the
 * command was never reached" apart from "the command was reached and said no".
 *
 * Words 2 and 3 are two figures and not one because the Vulkan **loader** also
 * reports through a debug messenger, at `GENERAL` type, and a host with a stale
 * third-party layer manifest produces loader errors that say nothing about the
 * program. Measured on the reference host: 199 messages during one creation,
 * 198 of them `GENERAL` from the loader — including both error-severity ones,
 * which are unreadable third-party layer manifests — and exactly 1 `VALIDATION`.
 * Folding the two together would make a property about validation unmeasurable
 * on any machine that has ever installed a game overlay.
 *
 * Those counts now also cover the **destruction** a watched creation performs
 * for itself (see word 6 below): 5 further messages on the same host, all
 * `VERBOSE`/`GENERAL`, so 204 seen, 1 validation-type, 2 error-severity, 0
 * error-severity validation. The shape of the report is unchanged and the
 * window it covers is wider, which is the right direction — a validation error
 * raised while tearing an instance down used to be invisible.
 *
 * Word 4 exists so that "zero validation errors" can be **non-vacuous**. A
 * callback nobody installed also reports zero errors, and so does one installed
 * against a layer that never loaded; a floor on validation-type messages *seen*
 * is what separates a clean report from a silent one.
 *
 * # The instance goes into a slot, and into no result word
 *
 * This block has been rewritten twice and the direction of travel is the point.
 * It first said the handle was deliberately not returned at all, and named the
 * seam that left open: every instance-level command takes the instance as its
 * first operand, so nothing device-level could be built. It then said the handle
 * travelled **as a value in a result word**, on the argument that nothing folds
 * a result. That argument was correct and it is now unnecessary.
 *
 * **The handle goes into the batch's handle table, at the slot request word 5
 * names, and no payload word in either direction holds an address.** The table
 * is the *caller's* memory — not this component's, which is what
 * The privilege audit (no gate: `effect_privilege_audit.rs` was removed in 48125d6e3) reads the shipped object to
 * confirm — and it is handed over in the same call as the requests.
 *
 * The result word is **gone rather than kept beside it**. Two ways to learn one
 * address is a parallel mechanism, and the result word only ever existed because
 * there was nowhere else to put one.
 *
 * The consequence, stated rather than left to be discovered: **an instance is
 * destroyed by a direct call and not by a second operation.** Destruction does
 * not need a boundary at all, because `vkDestroyInstance` has the neutral
 * argument `vkCreateInstance` does not ("If instance is not NULL, instance must
 * be a valid VkInstance handle"), and §117 says an operation with a neutral
 * argument needs none. `libraries/vulkan/src/command_instance_destroy.nyn` (removed in 0746ce833) is
 * that call.
 *
 * # Word 5 is the guard, and word 0 is not
 *
 * The first attempt at this made word 0 — `created` — the guard on the handle,
 * on the reasoning that "an instance exists" and "you have one" are the same
 * fact. **They are not**, and the thing that separates them is a lifetime the
 * Vulkan specification fixes:
 *
 * A `VkDebugUtilsMessengerCreateInfoEXT` chained into
 * `VkInstanceCreateInfo.pNext` is used *during `vkCreateInstance` **and**
 * `vkDestroyInstance`*. This executor's message tally is a local of the handler
 * — it must be, because the object audit forbids writable state — so an
 * instance handed back while carrying that callback arms a write into a dead
 * stack frame for whoever destroys it later. Measured, rather than reasoned:
 * five such calls on the reference host, with the original `pUserData`. See
 * `nyn_effect_vulkan.h`'s last section.
 *
 * So a creation that asked to be watched (`message_severity != 0`) **destroys
 * its own instance before returning**, inside the frame the tally lives in, and
 * its counts therefore cover the destruction too. It answers `created = 1`,
 * `retained = 0`, and writes **zero** into `instance_slot`. A creation that
 * asked for no messenger installs no callback, keeps its instance, and writes it
 * into the slot: `created = 1`, `retained = 1`. **A program may have the report
 * or the instance, and the exclusion is structural rather than documentary.**
 *
 * Note the exclusion is *this row's* and does not generalise: it exists because
 * a `pNext`-chained messenger cannot be removed without destroying the instance
 * it was chained into. `graphics-submission.create_device` borrows its instance
 * and installs a *removable* messenger, so it has no such trade — see that row.
 *
 * `retained` is `native_known`'s discipline applied to a payload word — a handle
 * that is not there is *unavailable*, never zero — and neither bit can be
 * `native_known` itself, which says only that `vkCreateInstance` was entered.
 * The slot cannot serve either: it is zero for a creation that failed and zero
 * for one that was withheld, and those are different facts.
 */
#define NYN_EFFECT_GRAPHICS_CREATE_INSTANCE 1

/*
 * `graphics-submission.create_device` — code 2.
 *
 * Mirrors `nyn_effects::registry::GRAPHICS_CREATE_DEVICE`.
 *
 * # How the request names the instance it did not create
 *
 * **By a handle-table slot**, and that is the whole of what changed here.
 *
 * `vkCreateDevice` takes a `VkPhysicalDevice`, which comes out of
 * `vkEnumeratePhysicalDevices`, which needs a `VkInstance`. Both are
 * **addresses**, and an address may not be a request payload word:
 * `crates/nyn-effects/src/identity.rs` folds all eight of them and an address
 * moves between runs, which is exactly what stops a batch being comparable,
 * recordable and replayable. That reasoning is unchanged.
 *
 * What changed is that a batch now carries a third array. Request word 0 is a
 * **slot number** into it — a small integer the program chose, so it is the same
 * on every run and folds into the identity exactly as it should, while the
 * handle it names is in a table nothing folds. Words 4 and 5 are the slots this
 * operation *writes*: the device and the queue.
 *
 * **This row used to create its own instance.** It had to: there was no way to
 * be handed one. The cost was measured and written down — a program that already
 * had an instance and asked for a device held **two**, and owed three
 * destructions — and it is deleted rather than softened. Gone with it: the layer
 * bitmask, the instance extension bitmask and the API version, three words that
 * described a creation this operation no longer performs.
 *
 * **Enumerating is not choosing**, and the distinction is what keeps "there is
 * no policy" true: the handler does not rank devices, prefer a discrete one or
 * fall back. It enumerates the instance it was handed in order to convert the
 * index the program wrote into the handle the command takes. An index the
 * enumeration does not reach is `NOT_FOUND` with `vkCreateDevice` never entered,
 * and so is a queue family index at or past the chosen device's family count —
 * both of which would be undefined behaviour rather than a defined error return
 * if they were passed through.
 *
 * **A slot holding zero is absent, not empty.** A request naming a slot nobody
 * wrote answers `NOT_FOUND` with `vkCreateDevice` never entered and *no Vulkan
 * command entered at all* — the instance is what the enumeration needs, and a
 * null instance is undefined behaviour rather than an empty answer. A slot at or
 * past `handle_count` is the other vocabulary: a batch defect, refused before
 * anything runs.
 *
 * # The request, word by word
 *
 * | word | is |
 * |---|---|
 * | 0 | `instance_slot` — the handle-table slot holding the `VkInstance` to use |
 * | 1 | `device_index` — which physical device, in that instance's enumeration |
 * | 2 | `queue_family` — which queue family, in that device's own ordering |
 * | 3 | `device_extensions` — a bitmask over `nyn_vk_device_extension_names` |
 * | 4 | `device_slot` — the slot the created `VkDevice` is written into |
 * | 5 | `queue_slot` — the slot the obtained `VkQueue` is written into |
 * | 6 | `message_severity` — **zero installs no messenger** |
 * | 7 | `message_type` |
 *
 * **Eight words is the whole payload again.** The handle table freed three and
 * the three slot numbers spent them, so the pressure the previous shape recorded
 * is real and unrelieved: the next thing anyone wants to ask for — a second
 * queue, a feature, a priority — has nowhere to go without widening
 * `NYN_EFFECT_PAYLOAD_WORDS`, which is asserted in three languages and sits
 * inside the 96-byte stride.
 *
 * No word holds an address and no word names arena bytes.
 *
 * # The result, word by word
 *
 * | word | is |
 * |---|---|
 * | 0 | `created` — 1 when `vkCreateDevice` produced a device |
 * | 1 | error-severity messages, of any type |
 * | 2 | error-severity **and** validation-type messages |
 * | 3 | validation-type messages, at any severity |
 * | 4 | every message seen, at any severity and any type |
 *
 * **Five words, and not one of them a handle.** The device and the queue are in
 * the slots the request named. `retained` is gone too, and its absence is the
 * point: it existed because a watched creation could not hand its handles back,
 * and this row no longer has that trade (see below).
 *
 * Word 2 is the claim and word 1 is beside it because the Vulkan **loader**
 * reports through the same messenger at `GENERAL` type, and folding the two
 * together would make a property about validation unmeasurable on any machine
 * that has ever installed a game overlay.
 *
 * **Word 4 is the floor, and which floor it is was measured rather than
 * assumed.** Row 1's window contains `vkCreateInstance`, where this host's
 * validation layer emits exactly one validation-type message, so word 3 is a
 * usable floor *there*. This row's window contains no instance creation, and a
 * clean device creation makes the layer say **nothing at all**: measured, 46
 * messages arrive and every one is `GENERAL`/`INFO` from the loader. A floor on
 * word 3 would therefore be unreachable on a correct run, and word 3 being zero
 * on its own is indistinguishable from a messenger nobody installed. `seen` is
 * the floor this window can supply — the messenger was live and delivering —
 * and it is why the figure that was dropped when this row was full at 8/8 came
 * back the moment there was room.
 *
 * `native_code` carries `vkCreateDevice`'s own `VkResult` and `native_known` is 1
 * exactly when `vkCreateDevice` was **entered**. A request that failed earlier —
 * no loader, a slot nobody wrote, an unknown extension bit, an index out of
 * range — leaves `native_known` at zero and says why in the failure category. So
 * "the command was never reached" and "the command was reached and said no" stay
 * different facts, which is proof M's whole shape.
 *
 * # A watched creation keeps its device, and re-deriving that was the work
 *
 * The old answer was that a watched device creation destroyed the device, the
 * messenger and the instance and handed nothing back. **Do not port it.** It
 * existed for one reason: the handler owned the instance, so the only messenger
 * that could cover `vkCreateInstance` was one chained into
 * `VkInstanceCreateInfo.pNext`, and the Vulkan specification keeps such a
 * messenger live until the instance is destroyed. Since its `pUserData` is a
 * local of the handler frame — it must be, because the object audit forbids this
 * translation unit any writable state — the instance could not outlive the call.
 *
 * The handler does not own an instance now. It **borrows** one, so the only
 * messenger it installs is a real one, created with
 * `vkCreateDebugUtilsMessengerEXT` and **removable**: it is destroyed with
 * `vkDestroyDebugUtilsMessengerEXT` before this frame goes away. The constraint
 * is satisfied by destroying the *messenger*, which was always the object that
 * pointed at the frame — and the device, the queue and the borrowed instance are
 * untouched by it.
 *
 * So `message_severity != 0` costs a program nothing here. It gets the device
 * **and** the report, and the counts cover the window a chained messenger could
 * never see: everything between `vkCreateInstance` and `vkDestroyInstance`,
 * which is where `vkCreateDevice` happens. Row 1's exclusion stands, unchanged
 * and for its own reason.
 *
 * A caller owes the device a `vkDestroyDevice`, and the instance's owner owes it
 * a `vkDestroyInstance` — in that order. Both are **direct calls** rather than
 * rows here: `vkDestroyDevice(NULL, NULL)` and `vkDestroyInstance(NULL, NULL)`
 * are defined no-ops — measured on the reference host, not read — so §117 says
 * neither needs a boundary. `libraries/vulkan/src/command_device_destroy.nyn` (removed in 0746ce833)
 * and `command_instance_destroy.nyn` are those calls.
 */
#define NYN_EFFECT_GRAPHICS_CREATE_DEVICE 2

/*
 * ---------------------------------------------------------------------------
 * Codes 3 to 18 — everything a headless clear needs
 * ---------------------------------------------------------------------------
 *
 * Sixteen rows, appended in the order a clear uses them. `nyn_effects.c`'s
 * section of the same name carries the reasoning for the granularity; this block
 * is the word-by-word agreement, and it is what
 * `apps/nyn/tests/effect_headless_clear.rs` (removed in 48125d6e3) reads.
 *
 * # Three rules that hold across every one of them
 *
 * 1. **Request word 0 is the instance slot**, on all sixteen. A
 *    `VkDebugUtilsMessengerEXT` is an instance-level object and the tally it
 *    writes into is a handler-frame local — it must be, because the object audit
 *    forbids this translation unit writable state — so a row that can be watched
 *    has to be handed an instance to install one on, and destroys it before
 *    returning.
 *
 * 2. **The last two request words are `message_severity` and `message_type`**,
 *    on all sixteen; a severity of zero installs no messenger and is not a
 *    refusal. A request that *asked* to be watched and could not be is
 *    `unsupported` with nothing entered.
 *
 * 3. **The last four result words are the tally**, in this order: error-severity
 *    messages of any type, error-severity **and** validation-type,
 *    validation-type at any severity, and every message seen. That holds from
 *    code 2 onward, so the tally always begins at `result_words - 4`. The fourth
 *    is the floor: measured on the reference host, a *correct* device-level
 *    window produces 46 messages and **zero** validation-type ones, so a zero in
 *    the third figure says nothing about validation until the fourth is read.
 *
 * # The rows
 *
 * | code | name | request words | result words |
 * |---|---|---|---|
 * | 3 | `memory_types` | instance, physical-device index, `memoryTypeBits`, required property flags, severity, type | type count, acceptable-type bitmask, tally |
 * | 4 | `create_image_2d` | instance, device, `format \| tiling<<32`, `width \| height<<32`, usage, image slot, severity, type | created, size, alignment, `memoryTypeBits`, tally |
 * | 5 | `create_buffer` | instance, device, size, usage, buffer slot, severity, type | created, size, alignment, `memoryTypeBits`, tally |
 * | 6 | `bind_image_memory` | instance, device, image slot, size, memory type index, memory slot, severity, type | bound, tally |
 * | 7 | `bind_buffer_memory` | instance, device, buffer slot, size, memory type index, memory slot, severity, type | bound, tally |
 * | 8 | `create_command_pool` | instance, device, queue family, flags, pool slot, severity, type | created, tally |
 * | 9 | `allocate_command_buffer` | instance, device, pool slot, buffer slot, severity, type | allocated, tally |
 * | 10 | `begin_command_buffer` | instance, command buffer slot, flags, severity, type | begun, tally |
 * | 11 | `cmd_color_image_barrier` | instance, command buffer, image, `old \| new<<32` layout, `src \| dst<<32` access, `src \| dst<<32` stage, severity, type | recorded, tally |
 * | 12 | `cmd_clear_color_image` | instance, command buffer, image, layout, colour words 0–1, colour words 2–3, severity, type | recorded, tally |
 * | 13 | `cmd_copy_color_image_to_buffer` | instance, command buffer, image, buffer, layout, `width \| height<<32`, severity, type | recorded, tally |
 * | 14 | `end_command_buffer` | instance, command buffer, severity, type | ended, tally |
 * | 15 | `create_fence` | instance, device, flags, fence slot, severity, type | created, tally |
 * | 16 | `queue_submit` | instance, queue, command buffer, fence, severity, type | submitted, tally |
 * | 17 | `wait_for_fence` | instance, device, fence, timeout in nanoseconds, severity, type | signalled, tally |
 * | 18 | `read_memory` | instance, device, memory, offset, length, allocation size, severity, type | words read, three data words, tally |
 *
 * # Four things that are *not* here, and were measured rather than assumed
 *
 * `vkDestroyImage`, `vkFreeMemory`, `vkDestroyBuffer`, `vkDestroyCommandPool`,
 * `vkDestroyFence` and `vkFreeCommandBuffers` all **return normally on a null
 * object handle** — measured with a real device on the reference host, 204
 * messages over the window, 0 error-severity validation-type — so §117 says none
 * of them needs a boundary and none of them is a row. They are direct calls, as
 * `vkDestroyInstance` and `vkDestroyDevice` already are.
 *
 * The converse was measured too, because "it only reads" is not an exemption:
 * `vkGetImageMemoryRequirements(device, VK_NULL_HANDLE, &requirements)` is two
 * validation errors and then a segmentation fault. So a *query* with no neutral
 * argument is a row, which is why code 3 exists.
 *
 * # What each row does **not** decide
 *
 * Code 3 filters memory types; it does not rank them. Codes 4 and 5 create the
 * object the program described and report what memory it needs; they do not pick
 * a format, a usage or a size. Codes 6 and 7 allocate the size and type the
 * program named and bind at offset 0, which is the only offset an allocation
 * dedicated to one object can have. Codes 10 to 14 record the commands the
 * program wrote, one row each — **the batch is the command stream**, and a
 * single `record_clear` row would have been this file deciding what a frame
 * contains. Codes 15 to 17 are three rows and not one, because folding a fence,
 * a submit and a wait together is a synchronisation policy.
 *
 * # A slot *number* of zero is not "no fence", and codes 16 and 17 refuse it
 *
 * A program meaning "no fence" names a slot it never filled. Slot **0** is not
 * such a slot, because request word 0 of every row from code 2 up is the
 * instance slot — so a request naming its own instance slot as its fence hands
 * `vkQueueSubmit` a `VkInstance` wearing a `VkFence`'s clothes.
 *
 * **`vkQueueSubmit` returns `VK_SUCCESS` when it does.** Measured:
 * `VUID-vkQueueSubmit-fence-parameter`, `UNASSIGNED-Threading-Info` twice, and
 * `result = 0`. That is worse than the same mistake on code 27, which
 * segmentation-faulted and was therefore found: here the executor reports
 * success, the fence is never signalled, and with no validation layer nothing
 * says anything. Code 17 carries the same check because it compounded this one
 * — it judged only `fence == 0`, so the following wait handed the same instance
 * to `vkWaitForFences`. Both are `rejected` with nothing entered, and both
 * compare against word 0 rather than against the literal 0, so the check is
 * exact rather than a rule about which number a slot happens to be.
 *
 * Codes 4, 11, 12 and 13 supply the colour aspect, and codes 11 and 13 carry it
 * in their **names** so it reads as part of what the operation is rather than as
 * a default somebody chose. Code 4 also fixes 2-D, exclusive sharing and an
 * undefined initial layout — its request payload is full at 8 of 8, so there is
 * no word left to be told, and a different image is a different row rather
 * than a hidden preference. Its mip, layer and sample counts are minus-one
 * lanes of word 2 (bits 40, 48 and 56), so a word with none spelled is the
 * one-level, one-layer, one-sample image; the samples are one or four.
 */
#define NYN_EFFECT_GRAPHICS_MEMORY_TYPES                    3
#define NYN_EFFECT_GRAPHICS_CREATE_IMAGE_2D                 4
#define NYN_EFFECT_GRAPHICS_CREATE_BUFFER                   5
#define NYN_EFFECT_GRAPHICS_BIND_IMAGE_MEMORY               6
#define NYN_EFFECT_GRAPHICS_BIND_BUFFER_MEMORY              7
#define NYN_EFFECT_GRAPHICS_CREATE_COMMAND_POOL             8
#define NYN_EFFECT_GRAPHICS_ALLOCATE_COMMAND_BUFFER         9
#define NYN_EFFECT_GRAPHICS_BEGIN_COMMAND_BUFFER           10
#define NYN_EFFECT_GRAPHICS_CMD_COLOR_IMAGE_BARRIER        11
#define NYN_EFFECT_GRAPHICS_CMD_CLEAR_COLOR_IMAGE          12
#define NYN_EFFECT_GRAPHICS_CMD_COPY_COLOR_IMAGE_TO_BUFFER 13
#define NYN_EFFECT_GRAPHICS_END_COMMAND_BUFFER             14
#define NYN_EFFECT_GRAPHICS_CREATE_FENCE                   15
#define NYN_EFFECT_GRAPHICS_QUEUE_SUBMIT                   16
#define NYN_EFFECT_GRAPHICS_WAIT_FOR_FENCE                 17

/*
 * ---------------------------------------------------------------------------
 * Codes 19 to 28 — everything presentation to a window needs
 * ---------------------------------------------------------------------------
 *
 * Ten rows, appended in the order a frame uses them.
 * `libraries/gpu-vk/src/present/` is the decision model whose
 * `SURFACE_NOT_PERFORMED`, `SWAPCHAIN_NOT_PERFORMED` and `ACQUIRE_NOT_PERFORMED`
 * rungs these make performable; `nyn_effect_vulkan.h` carries the §117
 * measurement that admitted each and excluded three destructions.
 *
 * # What is **not** here, measured rather than assumed
 *
 * `vkDestroySurfaceKHR(instance, VK_NULL_HANDLE, NULL)`,
 * `vkDestroySwapchainKHR(device, VK_NULL_HANDLE, NULL)` and
 * `vkDestroySemaphore(device, VK_NULL_HANDLE, NULL)` each **returned normally**
 * on the reference host, over a window of 199 debug messages carrying 1
 * validation-type and **0 error-severity validation-type**. So none of the three
 * is a row: they are direct calls, exactly as the eight destructions already off
 * this boundary are. The 199 is the floor that makes the zero readable.
 *
 * # Two rules that hold across all ten, and one of them is new
 *
 * 1. **Request word 0 is the instance slot**, as it is on codes 3 to 18 and for
 *    the same reason: a `VkDebugUtilsMessengerEXT` is an instance-level object
 *    and the tally it writes into is a handler-frame local.
 *
 * 2. **The last request word carries the messenger in its low two 16-bit
 *    lanes** — `severity | type << 16` — where codes 3 to 18 spend two whole
 *    words on the pair. This block packs them because a
 *    `VkDebugUtilsMessageSeverityFlagsEXT` mask cannot exceed `0x1111` and a
 *    `...TypeFlagsEXT` mask cannot exceed `0xF`, both of which are named closed
 *    vocabularies, and because `graphics-submission.create_swapchain` needs the
 *    word it buys. A severity of zero still installs no messenger and is still
 *    not a refusal.
 *
 * The tally rule is unchanged: **the last four result words** are error-severity
 * messages, error-severity *and* validation-type, validation-type at any
 * severity, and every message seen — in that order, on every row from code 2
 * onward.
 *
 * # The rows
 *
 * | code | name | request words | result words |
 * |---|---|---|---|
 * | 19 | `create_win32_surface` | instance slot, `HWND` slot, `HINSTANCE` slot, surface slot, messenger | created, tally |
 * | 20 | `surface_support` | instance slot, physical-device index, queue family, surface slot, messenger | supported, tally |
 * | 21 | `surface_capabilities` | instance slot, physical-device index, surface slot, messenger | min\|max image count, current extent, min extent, max extent, tally |
 * | 22 | `surface_composition` | instance slot, physical-device index, surface slot, messenger | current\|supported transforms, composite alpha\|usage flags, max array layers, tally |
 * | 23 | `surface_formats` | instance slot, physical-device index, surface slot, first index, messenger | available\|returned, three `format \| colorSpace<<32`, tally |
 * | 24 | `surface_present_modes` | instance slot, physical-device index, surface slot, first index, messenger | available\|returned, three modes, tally |
 * | 25 | `create_swapchain` | instance slot, device slot, surface slot, swapchain slot, `format\|colorSpace`, `usage\|presentMode`, packed extent, packed messenger | created, tally |
 * | 26 | `swapchain_images` | instance slot, device slot, swapchain slot, image index, image slot, messenger | image count, written, tally |
 * | 27 | `acquire_next_image` | instance slot, device slot, swapchain slot, semaphore slot, fence slot, timeout, messenger | acquired, image index, tally |
 * | 28 | `queue_present` | instance slot, queue slot, swapchain slot, wait-semaphore slot, image index, messenger | presented, tally |
 *
 * # Why `surface_capabilities` and `surface_composition` are two rows over one
 * # Vulkan call
 *
 * `VkSurfaceCapabilitiesKHR` is **thirteen `uint32_t`** — 52 bytes, asserted —
 * which is seven payload words, and seven plus the four-word tally is eleven
 * against a ceiling of eight. It does not fit one result. It is split rather
 * than truncated, and **between the two rows every one of the thirteen fields is
 * reported**: 21 carries `minImageCount`, `maxImageCount` and all three extents,
 * 22 carries `maxImageArrayLayers`, `supportedTransforms`, `currentTransform`,
 * `supportedCompositeAlpha` and `supportedUsageFlags`. A row that dropped a
 * field would be this component deciding which capabilities matter, and
 * `capabilities.nyn` reads eleven of the thirteen.
 *
 * Calling twice is not a cost worth avoiding here:
 * `libraries/gpu-vk/src/present/capabilities.nyn` (removed in 0746ce833) opens by stating that
 * capabilities are **re-read before every creation and never cached**, because
 * `currentExtent` and `currentTransform` move when a window does.
 *
 * # Why `surface_formats` and `surface_present_modes` are windowed
 *
 * Four result words after the tally hold **three** entries, so the request names
 * a `first index` and the result reports the **total available** beside the
 * **number returned**. Both figures, never one: `available` alone cannot say how
 * many of the words below it were written, and a zero entry word is a real value
 * (`VK_FORMAT_UNDEFINED` with `VK_COLOR_SPACE_SRGB_NONLINEAR_KHR` is `0`), so
 * absence has to be counted rather than inferred. An index past the end answers
 * `returned = 0` with `available` still correct, which is a value and not a
 * refusal.
 *
 * # `create_swapchain`, word by word, and what it packs
 *
 * | word | is |
 * |---|---|
 * | 0 | `instance_slot` |
 * | 1 | `device_slot` |
 * | 2 | `surface_slot` |
 * | 3 | `swapchain_slot` — **read for `oldSwapchain`, then written with the new handle** |
 * | 4 | `imageFormat \| imageColorSpace << 32` |
 * | 5 | `imageUsage \| presentMode << 32` |
 * | 6 | `width \| height << 16 \| minImageCount << 32 \| preTransform << 48` |
 * | 7 | `severity \| type << 16 \| compositeAlpha << 32` |
 *
 * **One slot, not two, and that is the model's own design.**
 * `libraries/gpu-vk/src/present/surface.nyn` (removed in 0746ce833) reserves exactly one slot for the
 * swapchain and says why: *"A recreate writes the new handle here and passes the
 * old one as `oldSwapchain` out of the batch's own ordering, which is why one
 * slot is enough and a second would be a second answer to which swapchain is
 * live."* A first creation finds the slot empty, which is `VK_NULL_HANDLE`,
 * which is what `oldSwapchain` takes when there was no previous swapchain — so
 * the empty slot is **not** the absent-subject case on this row, and it is the
 * second place in this table where that is true (`queue_submit`'s fence is the
 * first).
 *
 * **The 16-bit lanes are this row's ABI and are the price of eight words.**
 * Four slots, four data words, and nine `VkSwapchainCreateInfoKHR` fields to
 * carry. Four of them — format, colour space, usage and present mode — are
 * 32-bit vocabularies with values above 1 000 000 000 and get whole lanes; the
 * other five are an extent bounded by `maxImageExtent`, an image count bounded
 * by `maxImageCount`, and two **single flag bits** (`VkSurfaceTransformFlagBits`
 * tops out at `0x100`, `VkCompositeAlphaFlagBits` at `0x8`). Those five share
 * 16-bit lanes.
 *
 * The cost is stated rather than hidden: **a producer that packs a value wider
 * than its lane corrupts the lane above it, and the executor cannot see that it
 * happened** — it receives the packed word and nothing else. What the executor
 * *can* check it does check, before entering anything: `preTransform` and
 * `compositeAlpha` must each be a single set bit inside their own defined range,
 * word 7's top lane must be zero, and neither extent component may be zero. Each
 * is `rejected` with `vkCreateSwapchainKHR` never entered. A wider payload is
 * the only real fix and it is a change to `NYN_EFFECT_PAYLOAD_WORDS`, which is
 * asserted in three languages and sits inside the 96-byte stride.
 *
 * What the row fixes, because it is what the operation *is*: `imageArrayLayers =
 * 1`, `imageSharingMode = EXCLUSIVE` with no family list, `clipped = VK_TRUE`,
 * `flags = 0`, `pNext = NULL`. `swapchain.nyn` fixes the same three and gives
 * the same three reasons.
 *
 * # `acquire_next_image` and `queue_present`
 *
 * Both take a swapchain by slot and neither takes an image by one: an image
 * index is a **number the presentation engine chose**, small and dense, and it
 * travels in a payload word in both directions because it is not an address.
 *
 * **No row in this table creates a semaphore.** `create_fence` is code 15 and
 * there is no `create_semaphore`, so nothing can put a `VkSemaphore` into a
 * handle slot through this boundary at all. The semaphore words on codes 27 and
 * 28 are therefore **declared and unperformed**: their only executed path is the
 * refusal, and every frame proved through this boundary so far synchronises on
 * the host with fences. They are declared rather than deferred because adding a
 * word later moves every payload position after it, and a semaphore row is what
 * frames in flight will need first.
 *
 * `acquire_next_image` names a semaphore slot and a fence slot, and **at least
 * one of them must be filled**: `vkAcquireNextImageKHR` with both null is
 * `VUID-vkAcquireNextImageKHR-semaphore-01780`, so a request naming two empty
 * slots is `rejected` with nothing entered. A slot holding zero is
 * `VK_NULL_HANDLE`, which is what the specification documents for "no semaphore"
 * and "no fence" — as on `queue_submit` — so an empty slot is not the
 * absent-subject case for either of those two words.
 *
 * **A slot *number* of zero is a different thing from a slot holding zero, and
 * both rows refuse to confuse them.** A program meaning "no semaphore" names a
 * slot it never filled; slot **0** is not such a slot, because request word 0 of
 * every row in this block is the instance slot. A request naming its own
 * instance slot as its semaphore, its fence or its wait semaphore is `rejected`
 * with nothing entered. That is measured rather than anticipated: the first run
 * of `apps/nyn/tests/effect_presentation_probe.c` (removed in ca4619784) wrote `0` for "no semaphore",
 * `vkAcquireNextImageKHR` was handed the `VkInstance`, validation reported
 * `VUID-vkAcquireNextImageKHR-semaphore-parameter` and `UNASSIGNED-Threading-Info`
 * twice, and the process later took a segmentation fault inside
 * `vkQueuePresentKHR`. The comparison is against word 0 rather than against the
 * literal 0, so it is exact and needs no convention about which number the
 * instance's slot is.
 *
 * `VK_SUBOPTIMAL_KHR` is a success on both rows: the image **was** acquired, or
 * the image **was** presented, and `acquired`/`presented` is 1 while
 * `native_code` carries the 1000001003 a program recreates on.
 * `VK_ERROR_OUT_OF_DATE_KHR` is `unavailable` and `VK_ERROR_SURFACE_LOST_KHR` is
 * `lost`; neither is a fault, because a program that met one did nothing wrong.
 */
#define NYN_EFFECT_GRAPHICS_CREATE_WIN32_SURFACE  19
#define NYN_EFFECT_GRAPHICS_SURFACE_SUPPORT       20
#define NYN_EFFECT_GRAPHICS_SURFACE_CAPABILITIES  21
#define NYN_EFFECT_GRAPHICS_SURFACE_COMPOSITION   22
#define NYN_EFFECT_GRAPHICS_SURFACE_FORMATS       23
#define NYN_EFFECT_GRAPHICS_SURFACE_PRESENT_MODES 24
#define NYN_EFFECT_GRAPHICS_CREATE_SWAPCHAIN      25
#define NYN_EFFECT_GRAPHICS_SWAPCHAIN_IMAGES      26
#define NYN_EFFECT_GRAPHICS_ACQUIRE_NEXT_IMAGE    27
#define NYN_EFFECT_GRAPHICS_QUEUE_PRESENT         28

/*
 * Code 49 — `graphics-submission.write_memory`, the half of the memory path that
 * was missing, and it is out of its block's numeric order on purpose.
 *
 * It was found while the three geometry rows above were being *proved*: the
 * block was written, the registries agreed, and a mesh still could not be drawn,
 * because nothing could put a vertex into a vertex buffer.
 * `graphics-submission.read_memory` maps, invalidates, copies **out** and unmaps,
 * with a three-word ceiling that is the result payload's, so it could not be
 * turned around even in principle. This is its mirror: map, copy **in**, flush
 * `VK_WHOLE_SIZE`, unmap.
 *
 * Codes 45 to 48 had already been appended by then, and an operation's code is
 * its identity, so the row is 49 rather than tidily beside 44.
 *
 * The source is an **address in a handle slot** — where every address in this
 * design lives, and exactly how `create_shader_module` is handed its SPIR-V —
 * the length is a payload word, and word 6 is the allocation's own size as the
 * program stated it, which is what lets the row refuse a range outside the
 * allocation before `vkMapMemory` is entered. There is no per-request byte
 * ceiling, and that is what makes this a transport rather than a reader.
 */
#define NYN_EFFECT_GRAPHICS_WRITE_MEMORY                 49

/*
 * `graphics-submission.cmd_image_barrier` — code 50, and the one row a
 * depth-tested frame was missing.
 *
 * Mirrors `nyn_effects::registry::GRAPHICS_CMD_IMAGE_BARRIER`, and the two are
 * compared by `apps/nyn/tests/effect_executor.rs` (removed in 48125d6e3).
 *
 *     word 0  instance slot
 *     word 1  command buffer slot
 *     word 2  image slot
 *     word 3  oldLayout | newLayout << 32
 *     word 4  srcAccessMask | dstAccessMask << 32
 *     word 5  srcStageMask | dstStageMask << 32
 *     word 6  aspectMask
 *     word 7  severity | type << 16
 *
 * This is code 11 with the messenger packed the way every row from code 19
 * onward packs it, and the one word that frees spent on the **aspect** — which
 * code 11 carries in its own name and can therefore never be told. Code 11 is
 * unchanged and still means the colour aspect.
 *
 * The aspect is data rather than a second row's name because a barrier on a
 * combined depth/stencil format must name both aspects and one on a depth-only
 * format must name only depth, and which applies is decided by the image's
 * **format** — the program's choice, which this component was never told. See
 * `nyn_effect_depth.h` for the full argument and the measured admission test.
 */
#define NYN_EFFECT_GRAPHICS_CMD_IMAGE_BARRIER            50

/*
 * Codes 51 to 54 — everything a **texture** needs to reach a shader, and the
 * buffer-to-buffer copy that makes the geometry path real.
 *
 * Mirrors `nyn_effects::operations_transfer`, which holds the §117 measurement
 * that admitted each of them. In short: `vkCreateSampler` on a null *device*,
 * and `vkCmdCopyBuffer` and `vkCmdCopyBufferToImage` on a null *command
 * buffer*, are each a Vulkan loader abort — exit 127, no validation layer
 * involved — and the two copies were called a **second** time with a
 * `regionCount` of zero, the shape a neutral argument would take, and aborted
 * identically. The loader dereferences the dispatchable handle to find its
 * dispatch table before it reads a single count.
 *
 * `graphics-submission.update_descriptor_image` needs no measurement of its own:
 * its command is `vkUpdateDescriptorSets`, which
 * `graphics-submission.update_descriptor_buffer` already crossed the boundary
 * for. It is a new **row** over an admitted command, and what a new row needs
 * argued is the row.
 *
 * **Why four rows and not one `create_texture`.** Because which commands a frame
 * records is the program's whole decision, and a row that allocated, staged,
 * transitioned twice, sampled-configured and wrote a descriptor would let a
 * program record exactly the sequence this component happens to spell. Every
 * step of a texture upload that already had a row keeps it: the staging buffer
 * is `create_buffer`, its bytes arrive through `write_memory`, both layout
 * transitions are `cmd_color_image_barrier` with the program's own layouts,
 * access masks and stage masks, and the view is `create_image_view`. A texture
 * upload is eight requests in one batch and the program wrote every number in
 * all eight.
 *
 * **There is no mip generation here and that is a prerequisite, not a
 * preference.** A chain is a blit per level, each preceded by a barrier over
 * *one* level, and `cmd_color_image_barrier`'s subresource range is
 * `nyn_vk_whole_colour` — level 0, one level — written by this component and
 * named by nothing in the request. So a blit row would be a command whose
 * prerequisite has no row. Two rows are missing, in this order: a barrier that
 * takes a subresource range, then the blit.
 */
#define NYN_EFFECT_GRAPHICS_CMD_COPY_BUFFER              51
#define NYN_EFFECT_GRAPHICS_CMD_COPY_BUFFER_TO_COLOR_IMAGE 52

/*
 * The bulk read — `NYN_EFFECT_GRAPHICS_WRITE_MEMORY` (code 49) reflected, and the one that makes a whole
 * readback cost one crossing.
 *
 * `NYN_EFFECT_GRAPHICS_READ_MEMORY` answers into three result payload words, so
 * `examples/native/mesh` (removed, WG-2420) paid **683 crossings** for one 262 144-byte picture and
 * printed the figure. This row takes a **destination address out of a handle
 * slot**, exactly as the writer takes a source address out of one, so its bound
 * is the memory rather than the record and the whole picture crosses once.
 *
 * It carries one column the writer does not, and the asymmetry is the point:
 * the high 32-bit lane of request word 4 is the **destination's own capacity**,
 * because this is the direction in which this component *writes* into memory the
 * program owns. A length exceeding it is `REJECTED` with `vkMapMemory` never
 * entered. See `nyn_effect_bulk.h` for what that buys and what it does not.
 */
#define NYN_EFFECT_GRAPHICS_READ_MEMORY_BULK             55
#define NYN_EFFECT_GRAPHICS_TIMING_PROPERTIES             65
/* 73 — one scaled, filtered blit of the colour aspect of one image into
 * another (c4-A10: a rendered picture into a presentable image, converting
 * component order and extent on the device). Instance, command buffer, source,
 * destination, layouts, the two extents, messenger with the filter in lane 2.
 * See `nyn_effect_blit.h`. */
#define NYN_EFFECT_GRAPHICS_CMD_BLIT_COLOR_IMAGE          73
/* Instance extension masks append 8=VK_KHR_get_surface_capabilities2 and
 * 16=VK_EXT_surface_maintenance1 (requires surface bit2 and capabilities2 bit8).
 * Device extension mask4=VK_EXT_swapchain_maintenance1 requires swapchain bit1
 * and those instance extensions. Use API>=1.1. The executor queries the device
 * feature and refuses UNSUPPORTED before vkCreateDevice if it is unavailable.
 * Result word0 is presented; word1 is retirement state: 0 not queued, 1 queued,
 * 2 unknown (device loss/unclassified native error). Tally is words2..5.
 * SUCCESS/SUBOPTIMAL/OUT_OF_DATE/SURFACE_LOST/FULL_SCREEN_EXCLUSIVE_LOST queue;
 * OOM does not. A boundary refusal before the native call is also not queued.
 * Present SUCCESS/SUBOPTIMAL establishes a submitted present, not completion;
 * wait_for_fence must observe its fence before presentation resources retire.
 * Native present errors retain their VkResult; callers must follow Vulkan's
 * error-specific presentation-fence semantics rather than treating all as queued.
 * Spec: https://docs.vulkan.org/refpages/latest/refpages/source/VK_EXT_swapchain_maintenance1.html */

/*
 * The lane accessors the presentation block's packed words are read through.
 *
 * One spelling, used by the executor that reads a request and by anything that
 * builds one, because two spellings of a shift are two chances to disagree about
 * which half is which. `NYN_EFFECT_LANE16` is deliberately not a "safe" packer:
 * it cannot be, since the producer's value is already truncated by the time a
 * word arrives here. What it is is the *one* place the lane order is written.
 */
#define NYN_EFFECT_LANE16(word, lane) ((uint32_t)(((word) >> ((lane) * 16)) & 0xFFFFu))
#define NYN_EFFECT_LANE32(word, lane) ((uint32_t)(((word) >> ((lane) * 32)) & 0xFFFFFFFFu))
#define NYN_EFFECT_PACK16(a, b, c, d)                                                    \
    (((uint64_t)((a) & 0xFFFFu)) | ((uint64_t)((b) & 0xFFFFu) << 16)                      \
     | ((uint64_t)((c) & 0xFFFFu) << 32) | ((uint64_t)((d) & 0xFFFFu) << 48))
#define NYN_EFFECT_PACK32(a, b) (((uint64_t)(uint32_t)(a)) | ((uint64_t)(uint32_t)(b) << 32))

/*
 * The image lanes of the texture rows (codes 4, 50 and 52, and the image record of a render graph). Each
 * lane holds one byte of a count or an index, and a zero count lane means one, so a payload that spells no
 * lane is the single-level, single-layer image it always was. The lanes are:
 *   create_image_2d word 2:        format (0 to 31) | tiling (32 to 39) | levels - 1 (40 to 47) | layers - 1 (48 to 55)
 *   cmd_image_barrier word 6:      aspect (0 to 31) | base mip (32 to 39) | levels - 1 (40 to 47)
 *                                  | base layer (48 to 55) | layers - 1 (56 to 63)
 *   cmd_copy_buffer_to_color_image word 6: layout (0 to 31) | mip (32 to 39) | layer (40 to 47)
 * A byte above a row's lanes is refused.
 */
#define NYN_EFFECT_LANE8(word, shift) ((uint32_t)(((word) >> (shift)) & 0xFFu))
#define NYN_EFFECT_IMAGE_TILING(word) NYN_EFFECT_LANE8((word), 32)
#define NYN_EFFECT_IMAGE_LEVELS(word) (NYN_EFFECT_LANE8((word), 40) + 1u)
#define NYN_EFFECT_IMAGE_LAYERS(word) (NYN_EFFECT_LANE8((word), 48) + 1u)
#define NYN_EFFECT_IMAGE_SAMPLES(word) (NYN_EFFECT_LANE8((word), 56) + 1u)

/*
 * The test-only operations, present only under `-DNYN_EFFECTS_TEST_OPERATION`.
 *
 * They occupy the codes immediately after the shipped ones, so appending a real
 * operation moves them without any edit here. `NYN_EFFECT_TEST_COUNTER` counts
 * its own calls; `NYN_EFFECT_TEST_UNSUPPORTED` is registered with **no handler**
 * so that refusal is reachable; `NYN_EFFECT_TEST_ARENA` reads bytes out of the
 * batch arena so the range path is exercised; `NYN_EFFECT_TEST_HANDLE` reads the
 * handle in the slot request word 0 names and writes it back, plus one, into the
 * slot word 1 names — so the handle path is exercised by something that would
 * notice a wrong slot, on a host with no graphics driver at all. None of them
 * touches anything outside the process.
 *
 * **The four `NYN_EFFECT_TEST_ASYNC_*` rows are a deterministic asynchronous
 * family, and test-only** (NYN-02-036). No shipped family completes later, so
 * these exist to put `pending(ticket)` through the real inspection, admission
 * and dispatch rather than faking it in Rust. They answer in
 * `nyn.effect.result.v2`, keep their state in the ticket slot request word 0
 * names (the caller's handle table), and their "external completion" is a
 * countdown: `begin` stores request word 1 as the slot's progress field and each
 * `poll` consumes one, completing on the poll that would reach zero.
 *
 *   begin        words: slot, polls to completion (1..65535), generation limit
 *   poll         words: slot, generation — progress, deliver, or deliver the
 *                cancellation
 *   cancel       words: slot, generation — request it; releases nothing
 *   acknowledge  words: slot, generation — release a delivered completion
 *
 * Every rule they follow is `nyn_effects::TicketSlot`'s, and the agreement is
 * judged by `apps/nyn/tests/spec02_036.rs` (removed in 4cbf1be92) against that model.
 */
#ifdef NYN_EFFECTS_TEST_OPERATION
#define NYN_EFFECT_TEST_OPERATIONS 8
#define NYN_EFFECT_TEST_COUNTER     (NYN_EFFECT_REGISTERED_OPERATIONS + 0)
#define NYN_EFFECT_TEST_UNSUPPORTED (NYN_EFFECT_REGISTERED_OPERATIONS + 1)
#define NYN_EFFECT_TEST_ARENA       (NYN_EFFECT_REGISTERED_OPERATIONS + 2)
#define NYN_EFFECT_TEST_HANDLE      (NYN_EFFECT_REGISTERED_OPERATIONS + 3)
#define NYN_EFFECT_TEST_ASYNC_BEGIN       (NYN_EFFECT_REGISTERED_OPERATIONS + 4)
#define NYN_EFFECT_TEST_ASYNC_POLL        (NYN_EFFECT_REGISTERED_OPERATIONS + 5)
#define NYN_EFFECT_TEST_ASYNC_CANCEL      (NYN_EFFECT_REGISTERED_OPERATIONS + 6)
#define NYN_EFFECT_TEST_ASYNC_ACKNOWLEDGE (NYN_EFFECT_REGISTERED_OPERATIONS + 7)
#else
#define NYN_EFFECT_TEST_OPERATIONS 0
#endif

/* The table's length. `nyn_effects.c` asserts the array matches it. */
#define NYN_EFFECT_OPERATION_COUNT \
    (NYN_EFFECT_REGISTERED_OPERATIONS + NYN_EFFECT_TEST_OPERATIONS)

/* ------------------------------------------------------------------------ */
/* The entry — the one symbol that crosses the boundary                       */
/* ------------------------------------------------------------------------ */

/*
 * Perform (or dry-run) a batch, and answer **how many results were written**.
 *
 * This declaration is not this file's to make. It is
 * `crates/nyn-effects/src/entry.rs`, in the crate neither side of the boundary
 * owns, and `crates/nyn-effects/tests/the_boundary_entry.rs` (removed in 8e23442c7) reads the line
 * below and requires it to be that module's rendering character for character
 * once whitespace is collapsed. It is stated there for a measured reason: the
 * records were specified in three languages down to the byte and this call was
 * specified nowhere, so this executor exported one shape and
 * `libraries/effect/src/boundary/records.nyn` (removed in 917ae380d) declared another, and the two did
 * not link. That was a hole in the contract, not a mistake by either side.
 *
 * The six leading values are `nyn_effect_batch`'s six fields passed flat
 * rather than as a header struct: a struct here would make the *header's*
 * layout a third thing three languages have to agree about, and the records
 * already are such a thing. `handles` and `handle_count` are the batch's handle
 * table — the caller's memory, which this component **writes** and which is the
 * only non-`const` pointer among the batch's own fields. `results` and
 * `result_capacity` are where the answers go and how much room there is for
 * them, so the callee can refuse rather than overrun. `mode` is an `int32_t`
 * rather than `nyn_effect_mode` so
 * that a value from outside this translation unit — from a Nyn `i32`, from a
 * capture file — is *checked* rather than assumed to be one of the three; an
 * unrecognised mode is a misuse and traps.
 *
 * The answer is the number of results written, never a status and never a
 * negative sentinel. It equals `request_count` whenever the call was made with
 * room for the answers, including for an empty batch, a batch of inactive
 * records, a refused batch and a dry run — every one of which still writes a
 * complete, self-describing result vector, and the *results* say which happened.
 * A `result_capacity` below `request_count` writes nothing and answers zero: it
 * is the one caller mistake the caller can detect from the return value alone,
 * so it is a value rather than a trap. How many handlers actually ran is a
 * question about the results, not about this number.
 *
 * A null `requests` or `results` with a non-zero `request_count`, a null
 * `bytes` with a non-zero `byte_count`, or a null `handles` with a non-zero
 * `handle_count`, is a misuse and traps.
 */
extern uint64_t nyn_effect_execute(const nyn_effect_request *requests, uint64_t request_count,
                                   const uint8_t *bytes, uint64_t byte_count,
                                   uint64_t *handles, uint64_t handle_count,
                                   nyn_effect_result *results, uint64_t result_capacity,
                                   int32_t mode);

/*
 * The executor's internal shape, over a batch header it assembles for itself.
 *
 * **Not part of the boundary.** `nyn_effect_execute` above is the whole of what
 * a Nyn program links against; this is the form the entry is written in terms
 * of, declared here rather than made `static` for two reasons that are both
 * about being able to judge it: `self_test.c` is a separate translation unit and
 * has to reach it, and `NYN_EFFECT_MISUSE_NULL_BATCH` is a rule about *this*
 * argument, which a flat entry has no way to violate. Nothing outside this
 * directory may call it.
 *
 * Answers with the number of requests for which a handler ran — a different
 * question from the entry's, and deliberately not the same number.
 */
extern uint64_t nyn_effects_submit_batch(const nyn_effect_batch *batch, int32_t mode,
                                         nyn_effect_result *results);

#ifdef NYN_DEV_TRACE
/*
 * The development build's recording entry: `nyn_effects_submit_batch` with a capture the caller
 * owns (executors/effect/nyn_effect_trace.h). A NULL or disabled trace records nothing.
 */
struct nyn_effect_trace;
extern uint64_t nyn_effects_submit_batch_traced(const nyn_effect_batch *batch, int32_t mode,
                                                nyn_effect_result *results,
                                                struct nyn_effect_trace *trace);
#endif

/* ------------------------------------------------------------------------ */
/* Read-only questions about the table                                        */
/* ------------------------------------------------------------------------ */

/* How many operations this build's table holds. */
extern uint32_t nyn_effects_operation_count(void);

/*
 * An operation's `family.operation` name, or `NULL` when the table does not hold
 * the code. A string, never a callable: nothing in this header hands out a
 * function pointer.
 */
extern const char *nyn_effects_operation_name(uint32_t code);

/*
 * How many of `nyn_effect_defect`'s rules this executor declares and does not
 * check, and the reason for each — a string, one per unchecked rule.
 *
 * A rule that is not checked is *published* rather than left as a silent
 * absence, following `06-acceptance-gates.md`: a subject a gate could not judge
 * is reported unavailable with a reason, never as a pass and never as a measured
 * zero. `apps/nyn/tests/effect_executor.rs` (removed in 48125d6e3) requires this list to name exactly
 * the defects the check table does not produce, so an unchecked rule cannot
 * become an undocumented one by being forgotten.
 *
 * `nyn_effects_unchecked_rule` answers `NULL` for a slot outside the list.
 */
extern uint32_t nyn_effects_unchecked_rule_count(void);
extern const char *nyn_effects_unchecked_rule(uint32_t slot);

/*
 * Whether this program can perform `code`: 1 when the table holds it **and** it
 * carries a handler, 0 otherwise.
 *
 * This is the link-time authority fact `crates/nyn-effects` describes, realised.
 * That crate asks "was an object defining this family's executor symbol linked
 * into this program"; here, on the other side of that link, the answer is
 * "does this table's row for the code carry a handler". Code 0 always answers 0.
 */
extern int32_t nyn_effects_is_performable(uint32_t code);

/*
 * The six shape columns this executor's table gives `code`, written into `into`
 * in one fixed order: request words, request arena words, request handle words,
 * result words, result arena words, result handle words. Answers 1 when the
 * table holds the code and 0 otherwise, writing nothing in that case.
 *
 * # Why this exists
 *
 * `crates/nyn-effects`'s `OPERATIONS` and this file's `nyn_effect_operations`
 * are **the same table written twice**, and until this accessor existed only
 * their *names* were compared row for row. The shapes were compared for sixteen
 * of them — `apps/nyn/tests/effect_headless_clear.rs` (removed in 48125d6e3) reads them out of the
 * executor's own **source text** — and for the other rows not at all, so a
 * handle mask, a word count or an arena mask could differ between the two
 * registries and every gate would stay green.
 *
 * That matters more than a naming disagreement would. The masks are what the
 * batch inspector range-checks a slot number against, and the word counts are
 * what `nyn_effect_check_payload_count` traps on; two registries disagreeing
 * about them means one side refuses a batch the other side built.
 *
 * A source-text reader could not close it either, because the text is not the
 * table: a `#define` renamed, a row commented out, a formatting change and the
 * reader silently measures nothing. This answers from the **compiled** array, so
 * what is compared is what will run. `apps/nyn/tests/effect_presentation.rs` (removed in ca4619784)
 * compares all of them and carries a planted mismatch, because a comparison that
 * cannot fail is not a comparison.
 *
 * **Seven** `uint8_t` out of a `const` array — the six shape columns and the
 * arena schema id ADR-002 added: no callable, no address of a handler, nothing
 * that could install one. It is the same shape as
 * `nyn_effects_operation_name`, one column wider.
 */
#define NYN_EFFECT_SHAPE_COLUMNS 7

extern int32_t nyn_effects_operation_shape(uint32_t code, uint8_t *into);

/*
 * One arena schema, out of the compiled table, for the same reason
 * `nyn_effects_operation_shape` exists: the schema table is written twice and
 * only a comparison of the compiled arrays can find a stride that drifted.
 *
 * `into` receives `NYN_EFFECT_SCHEMA_COLUMNS` values in this fixed order:
 * header_bytes, section_count, then per section stride, count_offset, maximum,
 * handle_words — `NYN_EFFECT_ARENA_SCHEMA_SECTIONS` quadruples, zero for a
 * section this schema does not declare. Answers 0 for an id the table does not
 * hold.
 *
 * The fourth per-section column is ADR-001 §7.2's `element_handle_words`: a bit
 * per `uint64_t` of an element saying that word is a handle slot number, so the
 * inspector can bound it before a handler strides it.
 *
 * A stride is a `uint16_t` because a description's arrays are wider than 255
 * bytes per element in no schema written so far and might be; a count offset is
 * one for the same reason. The maximum is a count of elements and is a byte,
 * which is what a header field holding one is.
 */
#define NYN_EFFECT_SCHEMA_COLUMNS (2 + 4 * NYN_EFFECT_ARENA_SCHEMA_SECTIONS)

extern int32_t nyn_effects_arena_schema(uint32_t id, uint16_t *into);

/*
 * Which result schema `code`'s row answers in — `NYN_EFFECT_RESULT_SCHEMA_LEGACY`
 * or `NYN_EFFECT_RESULT_SCHEMA_V2` — or -1 when the table does not hold the
 * code. Mirrors `nyn_effects::OperationRow::result_schema`, and is read out of
 * this build for the same reason `nyn_effects_operation_shape` is: a Rust test
 * compares the two for every row.
 */
extern int32_t nyn_effects_operation_result_schema(uint32_t code);

/*
 * One word of the outcome contract (see `NYN_EFFECT_OUTCOME_CONTRACT_WORDS`),
 * written into `into`. Answers 1, or 0 for an index past the contract, writing
 * nothing. A number out of a `const` array: no callable, no address.
 */
extern int32_t nyn_effects_outcome_contract(uint32_t index, uint64_t *into);

#endif /* NYN_EFFECTS_H */
