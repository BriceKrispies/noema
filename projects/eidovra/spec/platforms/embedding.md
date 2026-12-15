# Embedding: the editor as a library and as a child window

Owner: PLAT. Index: [index.md](index.md). Requirements: [requirements-embedding.md](requirements-embedding.md). Tests: [tests-embedding.md](tests-embedding.md). Decision: ADR-1169 (accepted, owner-approved 2026-12-12: the requirement and the ABI choices Q1 to Q13 of `tools/eidovra-spec/ledger-WG-6766.md`, whose ids are marked beside the text they fix). Task: WG-6766.

This file states how any program that renders and runs a game, called here the **host**, embeds the Eidovra editor. It names no engine and depends on none. A host is any program that can call a C function, allocate memory, receive input and draw textured triangles or show an RGBA image. The spec's two modes are:

- **Mode 1, separate window.** The host starts the native Eidovra window as a child process, drives it over MCP and a loopback socket after pairing with a token, and receives the live canvas as a stream (section 7).
- **Mode 2, in-engine.** The host links the Eidovra library, calls the C ABI, draws the editor's interface itself from a draw list or shows a composited frame, and updates its own texture from the live canvas stream (section 8).

Both modes carry the same live-canvas stream (section 6), so the host keeps one texture live whichever mode runs.

A non-normative annex, listed in the platform index, names one engine as the first adapter; the ABI never depends on it.

## 1. Conventions

### 1.1 Byte layout convention

This file reuses the convention of `physics/encoding.md` section 1 for every byte layout of the draw list, the frame and the canvas stream, with these rules:

- All integers are **little-endian**. `u8`, `u16`, `u32`, `u64` are unsigned fixed width; `f32` is the IEEE 754 binary32 bit pattern, little-endian. A float field is finite (no NaN, no infinity) unless a table says otherwise; a decoder that reads a non-finite value in such a field refuses the buffer with `err:embed.layout_invalid`.
- A layout table lists `offset`, `size` and `field`. Offsets are byte offsets from the start of the record. A record that is followed by a variable part names the variable part's length field.
- Every record begins at an offset that is a multiple of 8 from the start of its buffer, and a padding of 0 bytes to 7 bytes of value `0x00` follows a record whose total size is not a multiple of 8. A reader refuses non-zero padding with `err:embed.layout_invalid`.
- A field marked `reserved` is written as 0 and is refused by the reader when not 0.
- Canonical form: decoding a buffer and encoding it again returns the same bytes. A buffer has no trailing byte after its declared total length.
- The commands, queries, events and errors that cross the ABI are carried as **canonical bytes**: the canonical encoding of the value (the postcard profile of DATA `serialization.md` section 2, ADR-0006; the same encoding as the store requests of `persistence/store-encoding.md`; the canonical value encoding of ADR-1163 item 1). This file defines no second encoding for them.

### 1.2 Terms

| Term | Meaning |
|---|---|
| host | the program that embeds the editor (an engine, a tool, or the reference host of section 10) |
| editor | one instance of the Eidovra core and its interface, created by `eid_editor_create` |
| point | the interface's logical unit; pixels = points x `pixels_per_point` |
| draw list | the engine-neutral description of one interface frame (section 4) |
| frame | the interface composited into an RGBA8 image (section 5) |
| canvas | the canonical composited RGBA8 image of the active sprite frame (section 6) |
| stream | the ordered messages that keep a host texture equal to the canvas |

### 1.3 Owner-approved ABI choices

The choices that fix public bytes or the ABI shape (ledger WG-6766 Q1 to Q13) were approved by the owner on 2026-12-12 as recommended (ADR-1169). The ledger ids are kept beside the text they fix.

## 2. The C ABI

### 2.1 Calling convention and types [ledger Q1, Q2, Q3, Q4]

- The library exports a C ABI: functions declared `extern "C"` in the library's header `eidovra_embed.h`, using the platform's default C calling convention (the C ABI of the target: System V AMD64, Windows x64, AAPCS64). No function is variadic. No function unwinds a panic across the boundary: a panic inside the library is caught at the boundary and returned as `EID_ERR_INTERNAL` (section 2.8). The header is valid C11 and valid C++17.
- Version 1 supports **64-bit targets** only (pointers and `size_t` are 8 bytes). A 32-bit target is a later ABI minor or major version (ledger Q1).
- Every integer is a fixed-width type (`uint8_t` to `uint64_t`, `int32_t`, `int64_t`) and every float is `float`. `bool` is `uint8_t` with the values 0 and 1. `size_t` is not used; a length is `uint64_t`.
- A **handle** is a pointer to an incomplete struct (`EidEditor *`, `EidCanvasStream *`). The host treats it as opaque and never dereferences it. A null handle is refused with `EID_ERR_INVALID_ARGUMENT`. A handle is valid from its create call until its destroy call; using a handle after its destroy is undefined and not detected [ledger Q2].
- A **string** is `EidStr { const uint8_t *ptr; uint64_t len; }`: UTF-8 bytes, not NUL-terminated, `len` bytes long, `ptr` may be null only when `len` is 0. The library refuses a string that is not valid UTF-8 with `EID_ERR_INVALID_ARGUMENT`. Text inside canonical command bytes is NFC as the canonical encoding states; an `EidStr` argument is not normalized by the ABI [ledger Q4].
- A **byte slice** is `EidBytes { const uint8_t *ptr; uint64_t len; }` with the same rules.
- A **library-owned buffer** is `EidBuffer { uint8_t *ptr; uint64_t len; uint64_t cap; uint64_t reserved; }`. The host zero-initializes it before a call that fills it. See ownership, section 2.4.

### 2.2 Structs of the ABI

Every input struct begins with `uint32_t struct_size`, set by the host to `sizeof` of the struct it was built against. The library reads `min(struct_size, its own size)` bytes, treats missing trailing fields as 0, and ignores unknown trailing fields; a `struct_size` below the size of version 1 is refused with `EID_ERR_INVALID_ARGUMENT`. This is the extension rule of section 2.7.

```c
typedef struct EidEditor EidEditor;            /* opaque */
typedef struct EidCanvasStream EidCanvasStream; /* opaque */

typedef int32_t EidStatus;

typedef struct EidStr   { const uint8_t *ptr; uint64_t len; } EidStr;       /* 16 bytes */
typedef struct EidBytes { const uint8_t *ptr; uint64_t len; } EidBytes;     /* 16 bytes */
typedef struct EidBuffer { uint8_t *ptr; uint64_t len; uint64_t cap; uint64_t reserved; } EidBuffer; /* 32 bytes */

typedef struct EidTime {             /* 24 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t reserved;               /* 4  */
    int64_t  unix_ms;                /* 8  Unix epoch milliseconds, UTC: the Timestamp of cmd:app.tick */
    uint64_t mono_us;                /* 16 monotonic microseconds, the pointer clock of PointerSample.time_us */
} EidTime;

typedef void (*EidWakeFn)(void *user);

typedef struct EidCreateInfo {       /* 88 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t abi_major;              /* 4  the major the host was built against */
    uint32_t abi_minor;              /* 8  the minor the host was built against */
    uint32_t flags;                  /* 12 bit0 create_project_if_missing; bit1 read_only; other bits reserved, must be 0 */
    EidStr   project_path;           /* 16 absolute UTF-8 path of the project store; empty: no project is opened */
    uint64_t replica_seed;           /* 32 0: the library draws a ReplicaId from the OS; otherwise the value is used (tests) */
    uint32_t event_mask;             /* 40 bits of section 2.6; 0 subscribes to none */
    uint32_t reserved0;              /* 44 */
    EidWakeFn wake;                  /* 48 may be null */
    void    *wake_user;              /* 56 */
    EidStr   data_dir;               /* 64 absolute UTF-8 path for preferences and caches; empty: the library uses no file outside the project */
    uint64_t reserved1;              /* 80 */
} EidCreateInfo;

typedef struct EidViewport {         /* 24 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t width_px;               /* 4  1 to 16384 */
    uint32_t height_px;              /* 8  1 to 16384 */
    float    pixels_per_point;       /* 12 finite, 0.5 to 8.0 */
    uint32_t theme;                  /* 16 0 dark, 1 light (ui prefs theme order) */
    uint32_t flags;                  /* 20 bit0 reset_textures: the next draw list sets textures_reset and carries every managed texture as a full set; other bits reserved, must be 0 */
} EidViewport;

typedef struct EidStepResult {       /* 24 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t flags;                  /* 4  bit0 draw_changed; bit1 canvas_changed; bit2 events_pending; bit3 quit_requested */
    uint32_t repaint_after_ms;       /* 8  0 now; 0xFFFFFFFF never (wait for input, a wake or the next step) */
    uint32_t reserved0;              /* 12 */
    uint64_t frame_number;           /* 16 the number of the draw list or frame the next eid_draw_list or eid_frame returns */
} EidStepResult;

typedef struct EidInputEvent {       /* 56 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t kind;                   /* 4  table of section 2.5 */
    uint32_t modifiers;              /* 8  bit0 mod_key, bit1 shift, bit2 alt (type:Modifiers) */
    uint32_t code;                   /* 12 pointer button 0 primary 1 secondary 2 middle; key: KeyCode ordinal */
    float    x;                      /* 16 points, relative to the viewport origin */
    float    y;                      /* 20 */
    float    dx;                     /* 24 scroll or pinch delta */
    float    dy;                     /* 28 */
    float    pressure;               /* 32 0.0 to 1.0; 1.0 when the device reports none (PressureSource::Fallback) */
    float    tilt_x;                 /* 36 degrees, -90.0 to 90.0 */
    float    tilt_y;                 /* 40 */
    uint32_t flags;                  /* 44 bit0 down; bit1 repeat; bit2 eraser; bit3 pen; bit4 touch; bits 16 to 31 the pointer device id */
    uint64_t time_us;                /* 48 the pointer clock of EidTime.mono_us at the event */
} EidInputEvent;

typedef struct EidFrameRequest {     /* 40 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t reserved0;              /* 4  */
    uint8_t *data;                   /* 8  host-allocated destination, at least width_px * height_px * 4 bytes */
    uint64_t data_capacity;          /* 16 bytes available at data */
    uint32_t clear_rgba;             /* 24 packed R,G,B,A in memory order, default 0x000000FF written as bytes 00 00 00 FF */
    uint32_t reserved1;              /* 28 */
    uint64_t reserved2;              /* 32 */
} EidFrameRequest;

typedef struct EidFrameInfo {        /* 32 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t width_px;               /* 4  */
    uint32_t height_px;              /* 8  */
    uint32_t stride_bytes;           /* 12 always width_px * 4 */
    uint32_t pixel_format;           /* 16 1: RGBA8, sRGB-encoded, premultiplied alpha, alpha 255 in every pixel */
    uint32_t row_order;              /* 20 0: first row is the top row */
    uint64_t frame_number;           /* 24 */
} EidFrameInfo;

typedef struct EidCanvasSubscribe {  /* 32 bytes */
    uint32_t struct_size;            /* 0  */
    uint32_t reserved0;              /* 4  */
    uint8_t  document[16];           /* 8  Id<Document> raw, little-endian; all zero: the active document at subscription */
    uint32_t flags;                  /* 24 bit0 start_with_full (always on; bit kept for later minors); bit1 follow_active (the stream follows the active sprite and frame) */
    uint32_t reserved1;              /* 28 */
} EidCanvasSubscribe;
```

### 2.3 Functions

All functions return `EidStatus` unless the table says otherwise. `T` is the thread rule of section 2.5; `O` the ownership rule of section 2.4.

| Function | Purpose | Arguments (in order) | T |
|---|---|---|---|
| `uint32_t eid_abi_version(void)` | the library's ABI version, `(major << 16) \| minor` | none; returns the value | any |
| `EidStatus eid_get_info(EidBuffer *out)` | the library's `EmbedInfo` (section 11.1) as canonical bytes | `out` | any |
| `EidStatus eid_editor_create(const EidCreateInfo *info, EidEditor **out)` | creates an editor on a project; checks the ABI rule of section 2.7 first | `info`, `out` | any |
| `EidStatus eid_editor_destroy(EidEditor *e)` | flushes the store, ends every stream of the editor, frees the editor; `e` is invalid afterwards | `e` | owner |
| `EidStatus eid_set_viewport(EidEditor *e, const EidViewport *v)` | sets the pixel size, the scale and the theme of the interface | `e`, `v` | owner |
| `EidStatus eid_step(EidEditor *e, const EidTime *t, EidStepResult *out)` | passes the time, delivers `cmd:app.tick` as actor `host`, runs due jobs and input handling, and lays out the next interface frame | `e`, `t`, `out` | owner |
| `EidStatus eid_input_event(EidEditor *e, const EidInputEvent *ev)` | queues one engine-neutral input event; processed by the next `eid_step` | `e`, `ev` | owner |
| `EidStatus eid_input_text(EidEditor *e, EidStr text)` | queues typed text (UTF-8, at most 256 bytes) | `e`, `text` | owner |
| `EidStatus eid_command(EidEditor *e, EidBytes command, uint32_t mode, const EidBytes *precondition, EidBuffer *out)` | applies one `Command` (canonical bytes) as actor `host`; `mode` 0 Execute, 1 DryRun; `precondition` may be null; `out` receives the `CommandOutcome` bytes | `e`, `command`, `mode`, `precondition`, `out` | owner |
| `EidStatus eid_query(EidEditor *e, EidBytes request, EidBuffer *out)` | answers one `QueryRequest` (canonical bytes) as actor `host`; `out` receives the `QueryResult` bytes | `e`, `request`, `out` | owner |
| `EidStatus eid_poll_event(EidEditor *e, EidBuffer *out)` | pops the oldest queued `DomainEvent` as canonical bytes; `out->len` is 0 when the queue is empty | `e`, `out` | owner |
| `EidStatus eid_draw_list(EidEditor *e, EidBuffer *out)` | the draw list of the last `eid_step` (section 4) | `e`, `out` | owner |
| `EidStatus eid_frame(EidEditor *e, const EidFrameRequest *req, EidFrameInfo *info)` | composites the same interface frame into `req->data` (section 5) | `e`, `req`, `info` | owner |
| `EidStatus eid_canvas_subscribe(EidEditor *e, const EidCanvasSubscribe *s, EidCanvasStream **out)` | starts a canvas stream; the first message is a Full | `e`, `s`, `out` | owner |
| `EidStatus eid_canvas_next(EidCanvasStream *s, EidBuffer *out)` | pops the next stream message (section 6); `out->len` is 0 when none | `s`, `out` | any |
| `EidStatus eid_canvas_request_full(EidCanvasStream *s)` | asks for a Full as the next message | `s` | any |
| `EidStatus eid_canvas_unsubscribe(EidCanvasStream *s)` | ends the stream and frees it | `s` | any, not concurrent with another call on `s` |
| `EidStatus eid_last_error(EidEditor *e, EidBuffer *out)` | the `CommandError` bytes of the last call of this editor that returned `EID_ERR_COMMAND`, or of the last ABI failure | `e`, `out` | owner |
| `void eid_buffer_free(EidBuffer *b)` | frees a library-owned buffer; zeroes `*b`; accepts a zeroed buffer | `b` | any |

### 2.4 Ownership of every buffer

| Memory | Allocated by | Freed by | Lifetime |
|---|---|---|---|
| a struct or `EidStr`, `EidBytes` argument | the host | the host | borrowed for the call only; the library keeps no pointer to it after the call returns |
| `EidBuffer` filled by `eid_get_info`, `eid_command`, `eid_query`, `eid_poll_event`, `eid_draw_list`, `eid_canvas_next`, `eid_last_error` | the library | the host calls `eid_buffer_free`; the host never calls the host's own deallocator on it | valid until `eid_buffer_free`; independent of the editor: it stays valid after `eid_editor_destroy` and `eid_canvas_unsubscribe` |
| `EidFrameRequest.data` | the host | the host | written by `eid_frame` during the call only; the library keeps no pointer to it |
| `EidEditor`, `EidCanvasStream` | the library | `eid_editor_destroy`, `eid_canvas_unsubscribe` | until that call; `eid_editor_destroy` ends every stream of the editor, and a stream handle used after that returns `EID_ERR_STREAM_CLOSED` as long as the host has not called `eid_canvas_unsubscribe` on it |
| `EidWakeFn`, `wake_user` | the host | the host | the host keeps both valid until `eid_editor_destroy` returns |

A library-owned buffer that is not freed is a leak and nothing else. A buffer freed twice, or a pointer that did not come from the library, is undefined. A call that returns an error status leaves every output buffer zeroed.

### 2.5 Threading and re-entrancy

| Rule | Statement |
|---|---|
| T1 | An editor handle is used by **one thread at a time**. Calls marked `owner` on the same editor are never concurrent. The library detects a concurrent entry on a best-effort basis and returns `EID_ERR_BUSY` without effect; it does not guarantee detection. |
| T2 | The library has no thread affinity: consecutive calls on one editor may come from different threads if T1 holds, with a happens-before relation between them supplied by the host. |
| T3 | A call marked `any` is safe from any thread, concurrently with every other call, including `owner` calls on the editor of the stream. `eid_canvas_next`, `eid_canvas_request_full` and `eid_buffer_free` are therefore callable from a render thread while an editor thread steps. |
| T4 | The library may run its own worker threads (jobs, the store). It calls host code from exactly one place: the `wake` callback. `wake` may be called from any library thread at any time, including inside an `eid_step`. It only signals the host. It must not call any library function, block, or throw. |
| T5 | No library call invokes host code other than `wake`. Re-entrancy is therefore not possible except through `wake`, which is forbidden to re-enter (T4). A re-entrant call returns `EID_ERR_BUSY`. |
| T6 | `eid_editor_destroy` is an `owner` call and also waits for the library's worker threads. After it returns, `wake` is not called again. |

### 2.6 Event subscription

Events are pulled, not pushed [reversible choice R1 of the ledger]. `event_mask` of `EidCreateInfo` selects the `DomainEvent` variants (`architecture/domain-events.md`) that are queued: bit0 `CommandApplied`, bit1 `TimerFired`, bit2 `JobChanged`, bit3 `Lagged`, bit4 `Receipt`, bit5 `Owned`. An unselected variant is never queued. The queue holds at most `limit.embed_events_max` events. When it is full, the oldest events are dropped and a single `Lagged { dropped }` event stands at the head of the queue, its `dropped` counting every event dropped since the last poll that popped it (it is queued even when bit3 is not set, because the loss is visible only through it); the queue never holds more than `limit.embed_events_max` entries including that `Lagged`. `EidStepResult.flags` bit2 is set while the queue is not empty, and `wake` is called when it changes from empty to not empty. Events are delivered in the order the commands were applied. The events of commands issued by the host and the events of commands issued by the interface are in one queue.

### 2.7 Versioning [ledger Q5]

- `eid_abi_version()` returns `(major << 16) | minor`. Version 1.0 is `0x00010000`.
- **Compatibility rule.** A host built against `(M, m)` works with a library of version `(M', m')` if and only if `M == M'` and `m <= m'`. `eid_editor_create` checks `EidCreateInfo.abi_major` and `abi_minor` against the library's version, and returns `EID_ERR_ABI_INCOMPATIBLE` when the rule fails. `qry:embed.negotiate` (section 11.3) is the same rule as a decision table.
- Within a major version the library only adds functions, adds trailing fields to structs (the `struct_size` rule of section 2.2), adds values to enumerated fields that are documented as open, and adds bits to flag fields whose reserved bits are documented. It never removes or reorders a function, a field, a status value or a layout offset. A host built against `(M, m)` that never sets a field added after `m` behaves as under the library of version `(M, m)`.
- A change that breaks any of these is a new major version and a new ADR that supersedes ADR-1169.
- The draw-list, frame and canvas-stream byte formats carry their own `format_version` (sections 4 to 6). A library of ABI version `(M, m')` produces the format versions that its documentation of that minor lists; a format version changes only with an ABI major or with an opt-in flag of a later minor.

### 2.8 Errors [ledger Q3]

Every function but `eid_abi_version` and `eid_buffer_free` returns a status. `0` is success. A negative value is an error. The statuses and their spec error codes (the `err:` ids of PLAT's namespace `embed`, `platform` and the owners' namespaces) are:

| Status | Name | Spec error | Detail |
|---|---|---|---|
| 0 | `EID_OK` | none | |
| -1 | `EID_ERR_COMMAND` | the `err:` code of the command or query | `eid_last_error` returns the canonical `CommandError` (code text, message, path, details) |
| -2 | `EID_ERR_INVALID_ARGUMENT` | `err:embed.invalid_argument` | a null pointer, a bad `struct_size`, an invalid UTF-8 string, a reserved bit set, an out-of-range value; `details.field` names the argument |
| -3 | `EID_ERR_BUFFER_TOO_SMALL` | `err:embed.buffer_too_small` | `eid_frame` only; `details.required_bytes` |
| -4 | `EID_ERR_ABI_INCOMPATIBLE` | `err:embed.abi_incompatible` | the rule of section 2.7 failed |
| -5 | `EID_ERR_BUSY` | `err:embed.busy` | T1 or T5 violated |
| -6 | `EID_ERR_DECODE` | `err:validate.decode_failed` | a canonical byte argument did not decode (trailing bytes, unknown variant index, non-minimal varint, non-NFC text) |
| -7 | `EID_ERR_STREAM_CLOSED` | `err:embed.stream_closed` | the stream's editor was destroyed |
| -8 | `EID_ERR_EVENT` | `err:embed.event_invalid` | an input event failed `qry:embed.check_input` |
| -9 | `EID_ERR_INTERNAL` | `err:app.internal` | a caught panic; the editor is poisoned: every later call but destroy returns this status |
| -10 | `EID_ERR_PROJECT` | the `err:store.*` or `err:project.*` code | `eid_editor_create` could not open the project and returns no handle; `eid_last_error` with a null editor returns the `CommandError` of the last failed create of the calling thread |

The status values are fixed numbers; a later minor adds values below -10 only. A command that the core refuses (`ok` with `applied = false` or an `err:` outcome) is `EID_ERR_COMMAND` with the code in `eid_last_error`; the `CommandOutcome` of an accepted command is in `out` with status 0. Messages are English, one sentence, and contain no path (`platforms/errors.md`).

### 2.9 Time

The host passes time; the library never reads a clock (contracts section 2, `architecture/transition.md`). `eid_step` takes `EidTime`: `unix_ms` becomes the `now` of `cmd:app.tick` (`Timestamp`, milliseconds), `mono_us` becomes the `time_us` base of pointer samples and the source of animation playback time. `mono_us` never decreases between calls; a call with a smaller `mono_us` than the previous returns `EID_ERR_INVALID_ARGUMENT`. The library arms no timer of its own: timers requested by the core (`eff:Timer`) are due-checked at each `eid_step`, and `EidStepResult.repaint_after_ms` tells the host when the next due time is.

### 2.10 Engine-neutral input events

`EidInputEvent.kind` (open enumeration, version 1 defines 0 to 9):

| kind | Name | Fields read | Maps to |
|---|---|---|---|
| 0 | `PointerMove` | `x`, `y`, `pressure`, `tilt_x`, `tilt_y`, `flags` (bits 2 to 4 and the device id in bits 16 to 31), `time_us` | `PointerSample` phase `Move` |
| 1 | `PointerDown` | as 0 plus `code` = the button (0 primary, 1 secondary, 2 middle) | `PointerSample` phase `Down` |
| 2 | `PointerUp` | as 1 | `PointerSample` phase `Up` |
| 3 | `PointerCancel` | `flags` (the device id in bits 16 to 31) | `PointerSample` phase `Cancel` |
| 4 | `PointerLeave` | none | the pointer leaves the viewport |
| 5 | `Scroll` | `x`, `y`, `dx`, `dy` (points, positive `dy` scrolls content down) | wheel input |
| 6 | `Pinch` | `x`, `y`, `dx` (the multiplicative step, greater than 0) | `PinchInput { pos, delta }` |
| 7 | `KeyDown` | `code` (KeyCode ordinal of `frontend/application-shell/types.md` section 3), `modifiers`, `flags` bit1 repeat | key press |
| 8 | `KeyUp` | `code`, `modifiers` | key release |
| 9 | `FocusChanged` | `flags` bit0 = the viewport has focus | focus |

A `PointerMove` is the only kind that may be sent many times between two steps; the library keeps all samples in order, up to `limit.embed_input_queue_max`, and drops the oldest `PointerMove` samples first when full (recorded as `err:embed.event_invalid` in the log, not returned). Text is `eid_input_text`. Positions are in points relative to the viewport origin (top-left), y down. The `KeyCode` table of ordinals is the order of the enum: `A` to `Z` 0 to 25, `Num0` to `Num9` 26 to 35, `F1` to `F12` 36 to 47, `ArrowLeft` 48, `ArrowRight` 49, `ArrowUp` 50, `ArrowDown` 51, `Enter` 52, `Escape` 53, `Space` 54, `Tab` 55, `Backspace` 56, `Delete` 57, `Home` 58, `End` 59, `PageUp` 60, `PageDown` 61, `Comma` 62, `Period` 63, `Slash` 64, `Backslash` 65, `Semicolon` 66, `Quote` 67, `BracketLeft` 68, `BracketRight` 69, `Minus` 70, `Equals` 71, `Backquote` 72. An unmapped key is not sent. The event validation is `qry:embed.check_input` (section 11.3); a refused event changes nothing.

### 2.11 Commands and queries

`eid_command` takes the canonical bytes of a `Command` (`architecture/commands.md` section 1) and `eid_query` the canonical bytes of a `QueryRequest` (`architecture/queries.md` section 1). These are the generated command set of ADR-0010 and ADR-0011: every `cmd:` and `qry:` of the registry is reachable, with the same payloads, errors and decision tables as MCP, CLI and SDK. The library builds the `CommandEnvelope` itself: `actor` = `host`, `replica` = the editor's `ReplicaId`, `id` = the next `CommandId` after the editor's last `host` id, `issued_at` = the `unix_ms` of the last `eid_step`, `mode` as passed, `precondition` as passed. The host never writes an actor. Authorization runs as for any command (`security/grants.md` section 4) with actor `host`, trust `Host` (section 9).

### 2.12 What the library does not do

- It creates no window, opens no GPU device, reads no clock and starts no process.
- It performs no clipboard, file-picker or external-open effect: an `Effect::Clipboard`, `Effect::PickFile` or `Effect::OpenExternal` of the editor is answered with `err:platform.capability_unavailable` (`platforms/errors.md`, handling `Refuse`) [reversible choice R2]. The host passes files by path through commands (`cmd:project.open`, `cmd:sprite.import`, `cmd:export.*` with destinations under the filesystem scope of `security/filesystem-scope.md`).
- It writes files only through the store and the export commands (`REQ-PLAT-030`).

## 3. GPU-device ownership

The library, in every call of section 2.3, **never owns, creates, wraps or touches a GPU device, queue, surface or texture of the host.** The draw list path (section 4) hands the host plain bytes; the host uploads them to whatever device it owns. The frame path (section 5) is a CPU rasterization with no GPU. The canvas stream (section 6) is plain bytes. The library therefore has no dependency on `wgpu` or any graphics API in its embedding configuration (crate `eidovra-embed`), and its link set is the core, the store, the canonical renderer and the reference rasterizer. The GPU preview modes of `rendering/gpu-architecture.md` are not part of the embedded interface: the embedded viewport shows the canonical canvas (ADR-0004), and its draw list shows the canvas as a textured quad of the user texture of section 4.4.

## 4. Drawing path (a): the engine-neutral draw list

### 4.1 What a draw list is

`eid_draw_list` returns the interface of the last `eid_step` as: the texture changes to apply, then the triangle meshes in painter's order. The mesh model is the model of the interface library the native application uses (egui 0.38, ADR-0900): a clipped list of indexed triangle meshes with premultiplied colour and a texture per mesh, plus texture deltas. The byte layout below is this spec's own and does not require the host to link that library. A draw list is a pure function of the editor state, the viewport and the last step; two editors with equal state and viewport produce equal bytes.

### 4.2 Container layout (format version 1)

All records are 8-aligned (section 1.1). A draw list is: header, `texture_set_count` texture-set records, `texture_free_count` texture-free records, `mesh_count` mesh records.

**Header (48 bytes)**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | `magic` | the bytes `45 44 4C 31` (`EDL1`) |
| 4 | 2 | `format_version` | 1 |
| 6 | 2 | `flags` | bit0 `textures_reset`: the host drops every managed texture before applying the sets below. Other bits reserved. |
| 8 | 8 | `frame_number` | equals `EidStepResult.frame_number` of the step |
| 16 | 4 | `pixels_per_point` | `f32`, equals the viewport's |
| 20 | 4 | `width_px` | `u32`, equals the viewport's |
| 24 | 4 | `height_px` | `u32` |
| 28 | 4 | `texture_set_count` | `u32` |
| 32 | 4 | `texture_free_count` | `u32` |
| 36 | 4 | `mesh_count` | `u32` |
| 40 | 8 | `total_len` | `u64`, the length of the whole draw list including this header |

**Texture-set record (48-byte header, then pixels, padded to 8)**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 8 | `texture_id` | `u64` of section 4.3 |
| 8 | 4 | `x` | `u32`, left of the patch in the texture |
| 12 | 4 | `y` | `u32`, top of the patch |
| 16 | 4 | `w` | `u32`, patch width, at least 1 |
| 20 | 4 | `h` | `u32`, patch height, at least 1 |
| 24 | 4 | `full_w` | `u32`, width of the whole texture after this record |
| 28 | 4 | `full_h` | `u32`, height of the whole texture after this record |
| 32 | 1 | `is_full` | `u8`: 1 creates or replaces the whole texture (then `x = y = 0`, `w = full_w`, `h = full_h`); 0 patches a rectangle inside an existing texture |
| 33 | 1 | `filter_min` | `u8`: 0 nearest, 1 linear |
| 34 | 1 | `filter_mag` | `u8`: 0 nearest, 1 linear |
| 35 | 1 | `wrap` | `u8`: 0 clamp to edge (the only value in version 1) |
| 36 | 4 | `pixel_format` | `u32`: 1 = RGBA8, sRGB-encoded, **premultiplied** alpha [ledger Q8] |
| 40 | 8 | `data_len` | `u64`, equals `w * h * 4` |
| 48 | `data_len` | `data` | rows top to bottom, each row `w * 4` bytes, no row padding |

**Texture-free record (8 bytes):** `texture_id` `u64`. The host releases the texture after drawing this frame.

**Mesh record (40-byte header, vertices, indices, padded to 8)**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | `clip_min_x` | `f32`, points |
| 4 | 4 | `clip_min_y` | `f32` |
| 8 | 4 | `clip_max_x` | `f32` |
| 12 | 4 | `clip_max_y` | `f32` |
| 16 | 8 | `texture_id` | `u64` of section 4.3 |
| 24 | 4 | `vertex_count` | `u32`, at least 3 |
| 28 | 4 | `index_count` | `u32`, a multiple of 3, at least 3 |
| 32 | 8 | `reserved` | 0 |
| 40 | `vertex_count * 20` | `vertices` | the vertex format below |
| 40 + `vertex_count * 20` | `index_count * 4` | `indices` | each a `u32` that is less than `vertex_count`; every three form one triangle |

**Vertex (20 bytes) [ledger Q6, Q8]**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | `pos_x` | `f32`, points, relative to the viewport origin, y down |
| 4 | 4 | `pos_y` | `f32` |
| 8 | 4 | `u` | `f32`, texture coordinate in 0..1 over the texture size (not clamped) |
| 12 | 4 | `v` | `f32` |
| 16 | 1 | `r` | `u8`, premultiplied, sRGB-encoded |
| 17 | 1 | `g` | `u8` |
| 18 | 1 | `b` | `u8` |
| 19 | 1 | `a` | `u8` |

The vertex format is the memory layout of the interface library's own vertex type (position, texture coordinate, premultiplied sRGBA colour; 20 bytes; egui 0.38 `epaint::Vertex`), so a host that already draws that library's meshes uploads the vertex bytes unchanged. The index width is `u32` (ledger Q7); an index is local to its mesh. A mesh's vertex count is at most `limit.embed_mesh_vertices_max`; the library splits a larger mesh into several records with the same clip rect and texture, in order.

### 4.3 Texture identifiers

A `texture_id` is a `u64`. The top bit selects the namespace:

| Bit 63 | Namespace | Meaning |
|---|---|---|
| 0 | managed | textures the library owns the content of: the font atlas and the interface images. The host stores their pixels as given by the texture-set records. Id 0 is the font atlas. |
| 1 | user | textures whose pixels the host owns. User id `0x8000000000000001` is the **canvas texture** of the viewport: the host binds it to the host texture that the live-canvas stream keeps equal to the canvas (section 6). Other user ids are not produced in version 1. |

A mesh that names a user id the host has not bound is not drawn, and the host logs it. A texture-set or free record never names a user id.

### 4.4 Meaning of a draw list, and the decision tables

The host draws, for each mesh in order, the triangles of the mesh with the following rules. These rules are the same rules the reference rasterizer of section 5 applies, so the host's result equals the frame path's up to the host's own rasterization.

**Clip rectangle to pixels.** For a mesh with clip `(min_x, min_y, max_x, max_y)` points, scale `s = pixels_per_point`:

| # | When | Result |
|---|---|---|
| 1 | `max_x =< min_x` or `max_y =< min_y` | the mesh is not drawn |
| 2 | otherwise | the scissor in pixels is `x0 = clamp(round(min_x * s), 0, width_px)`, `y0 = clamp(round(min_y * s), 0, height_px)`, `x1 = clamp(round(max_x * s), x0, width_px)`, `y1 = clamp(round(max_y * s), y0, height_px)`, where `round` is round half to even on the `f32` product; an empty scissor draws nothing |

**Fragment colour.** For every pixel covered by a triangle and inside the scissor: `src = vertex_colour * texel` per channel, both premultiplied; the destination is then `dst = src + dst * (1 - src.a)` per channel, blended in the sRGB-encoded values (not linearized), with `texel` read per the texture's `filter_min` and `filter_mag`. Triangle winding is not significant: the host does not cull. The texture has no mipmaps.

**Texture application order.** The host applies, in this order: the `textures_reset` flag, every texture-set record in record order, the meshes (drawing), then every texture-free record.

**Steady state.** The first draw list of an editor, the first after `eid_set_viewport` with a different `pixels_per_point`, and the first after `eid_set_viewport` with `flags` bit0 set, have `textures_reset` set and carry the font atlas and the interface images as full sets. Later draw lists carry only the sets that changed. A host that lost its textures (a lost device) sets `flags` bit0 in its next `eid_set_viewport`.

**Frame number rule.** `frame_number` starts at 1 at the first step after `eid_set_viewport`. It increases by 1 for each `eid_step` whose `EidStepResult.flags` bit0 (`draw_changed`) is set. A `eid_draw_list` call returns the list of the last such step; the same call twice returns equal bytes.

## 5. Drawing path (b): the composited RGBA8 frame

### 5.1 Layout

`eid_frame` writes into `EidFrameRequest.data`:

| Property | Value [ledger Q8] |
|---|---|
| format | RGBA8, 4 bytes per pixel in the memory order R, G, B, A |
| size | `width_px` x `height_px` of the viewport |
| row order | top row first (`row_order` 0) |
| stride | exactly `width_px * 4` bytes, no padding between rows |
| colour space | sRGB-encoded values; no linearization |
| alpha | every pixel has alpha 255 in version 1; the premultiplied and the straight form are therefore the same bytes |
| total | `width_px * height_px * 4` bytes; a capacity below it returns `EID_ERR_BUFFER_TOO_SMALL` with `required_bytes` |

The frame is the draw list of the same step, rasterized by the reference rasterizer of section 5.2 over the opaque clear colour `0x00 0x00 0x00 0xFF` (or `EidFrameRequest.clear_rgba`), so alpha is 255 after any mesh or none. The canvas appears in the frame as the textured quad of user id `0x8000000000000001`, sampled from the canonical canvas bytes the library holds.

### 5.2 The reference rasterizer

The reference rasterizer is a CPU, integer-composited, deterministic function from a draw list and the canvas to a frame. It is the rule the golden frames record. Its steps for each mesh in order, for each triangle `(i0, i1, i2)`:

1. Transform vertices to pixel space: `px = pos_x * s`, `py = pos_y * s`, each one `f32` multiplication. All `f32` operations are single IEEE 754 binary32 operations rounded to nearest, ties to even, in the written order, with no fused multiply-add and no extended precision (the float rule of `traceability/mechanical-forms.md` section 2, ADR-1160, applied to `f32`).
2. `area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)` as `f32`. When `area` is 0, skip the triangle. When `area` is negative, swap vertices 1 and 2 (and their attributes).
3. A pixel `(i, j)` is sampled at its centre `(i + 0.5, j + 0.5)`. Its edge values `e0, e1, e2` are the three edge functions of the oriented triangle as `f32`. The pixel is covered when all three are greater than 0, or equal to 0 on a top edge or a left edge of the oriented triangle (the top-left rule, y down: a top edge is horizontal with the interior below it, a left edge has the interior to its right).
4. Weights `w_k = e_k / area` as `f32`. `u = w0*u0 + w1*u1 + w2*u2` and `v` likewise, `f32`; colour channels likewise interpolated as `f32` from the `u8` values, then `c = floor(value + 0.5)` clamped to 0..255.
5. Texel: with texture size `(tw, th)`, `tx = u * tw`, `ty = v * th`. Nearest: `floor(tx)`, `floor(ty)`, clamped to the texture. Linear: the four texels around `(tx - 0.5, ty - 0.5)`, weights `fx, fy` as `f32`, each channel `floor(sum + 0.5)` clamped, clamp to edge.
6. `mul8(a, b) = (a * b + 127) / 255` in integer arithmetic (truncating division). `src_c = mul8(vertex_c, texel_c)` for each of R, G, B, A. The result of blending is `dst_c = min(255, src_c + mul8(dst_c, 255 - src_a))`.
7. The pixel is written only when inside the scissor of section 4.4.

The canvas quad is read from the canvas bytes as a texture with `filter_min` and `filter_mag` of 0 (nearest). The rule is normative for the golden frames; a host that rasterizes the draw list itself on a GPU is not bound to it (the equality criteria of section 10 say what is compared).

## 6. The live-canvas stream

### 6.1 What it keeps equal

A stream keeps a host texture equal to the **canvas**: the canonical composite (`raster/compositing.md` section 8, the canonical renderer of ADR-0004) of the visible layers of the active frame of the active sprite of the stream's document, at 1:1 scale, as RGBA8 with **straight (non-premultiplied) alpha** in sRGB-encoded values, the canonical colour of `raster/colour-modes.md` section 8.1 (`Rgba8`) [ledger Q8]. Overlays, selection outlines and onion skins are not in the canvas; the interface draws them. The stream's equality is on bytes: after the host applies every message up to sequence `n`, its texture equals the library's canvas at the revision of message `n`.

### 6.2 Message layout (format version 1)

A message is a **Full** or a **Delta**, an optional **Closed**. All integers little-endian, records 8-aligned.

**Header (48 bytes)**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | `magic` | the bytes `45 4C 43 31` (`ELC1`) |
| 4 | 2 | `format_version` | 1 |
| 6 | 2 | `kind` | 1 Full, 2 Delta, 3 Closed |
| 8 | 4 | `stream_id` | `u32`, assigned by the library per stream, starting at 1 |
| 12 | 4 | `reserved` | 0 |
| 16 | 8 | `sequence` | `u64`, 1 for the first message of a stream, +1 for each message, no gap |
| 24 | 8 | `revision` | `u64`, the canvas revision after the change: increases by at least 1 for each message that follows a pixel change and never decreases |
| 32 | 4 | `width` | `u32`, canvas width, 1 to `limit.embed_canvas_dim_max` |
| 36 | 4 | `height` | `u32` |
| 40 | 4 | `rect_count` | `u32`: Full 1, Delta 1 to `limit.embed_rects_max`, Closed 0 |
| 44 | 4 | `pixel_format` | `u32`: 1 = RGBA8, straight alpha, sRGB-encoded |

Then `rect_count` rect records.

**Rect record (16-byte header, then pixels)**

| Offset | Size | Field | Notes |
|---|---|---|---|
| 0 | 4 | `x` | `u32` |
| 4 | 4 | `y` | `u32` |
| 8 | 4 | `w` | `u32`, at least 1 |
| 12 | 4 | `h` | `u32`, at least 1 |
| 16 | `w * h * 4` | `data` | rows top to bottom, `w * 4` bytes each, no padding; 4-aligned and padded to 8 |

A Full has the one rect `(0, 0, width, height)`. A Delta's rects lie inside `width` x `height`, do not overlap, and are sorted by `(y, x)`. A Closed has the stream's last `sequence` and tells the host that the editor was destroyed or the document closed.

### 6.3 Ordering

The messages of one stream are produced in the order of the applied changes and delivered by `eid_canvas_next` (or over the socket, section 7) in `sequence` order. A consumer applies a message only when `sequence` is the previous plus 1; a gap (a missing or repeated sequence) means the consumer discards the stream state, calls `eid_canvas_request_full` (or sends the `request_full` control message in mode 1), and applies the next Full, which carries the current `sequence`. The consumer never applies a Delta before the first Full.

### 6.4 Coalescing

Changes that occur between two `eid_step` calls (and, in mode 1, between two socket flushes) are coalesced into one message. `qry:embed.damage_plan` (section 11.3) is the decision of what to emit from the changed rectangles:

| # | When | Message |
|---|---|---|
| 1 | the canvas size is 0 or beyond `limit.embed_canvas_dim_max` | none, `err:embed.canvas_invalid` |
| 2 | a changed rectangle lies outside the canvas | none, `err:embed.rect_invalid` |
| 3 | a full frame is forced (section 6.5) | Full |
| 4 | no pixel changed | no message |
| 5 | the area of the merged rectangles is at least half of the canvas area | Full |
| 6 | the merged rectangles number more than `limit.embed_rects_max` | Delta of the single bounding rectangle |
| 7 | otherwise | Delta of the merged rectangles |

**Merging** (rows 5 to 7): rectangles that overlap with positive area or share an edge segment of positive length are replaced by their bounding rectangle, repeatedly until no two rectangles qualify; the result is sorted by `(y, x)`. The merged area is the sum of the areas of the result. Pixels inside a merged rectangle that did not change are sent with their (equal) current values.

### 6.5 When a full frame is forced

A Full is the next message, instead of a Delta, when any of these holds:

1. It is the first message of the stream.
2. The canvas size changed (the sprite was resized, cropped, or the active sprite changed).
3. The active sprite, frame or document of a `follow_active` stream changed.
4. A change touches every pixel or cannot be bounded: a palette edit of an indexed sprite, a colour-mode change, a blend-mode or opacity change of a layer, a layer visibility change that alters the composite, a tile change of a tiled sprite whose rectangle the library cannot bound, a revert or an undo that restores a state whose damage the library does not hold.
5. The host called `eid_canvas_request_full`, or the consumer sent `request_full`.
6. The stream's pending bytes exceeded `limit.embed_canvas_queue_bytes` and older messages were dropped: the dropped messages are replaced by one Full.
7. A stream in mode 1 was reconnected.

### 6.6 Stream and draw list

The library produces a canvas message for a pixel change in the same `eid_step` or `eid_command` that applied the change, so after the call returns the message is available from `eid_canvas_next`. The draw list of the next step shows the canvas quad with the same pixels. A host updates its texture before it draws the draw list of the same step, so that the canvas texture and the interface agree within one frame.

## 7. Mode 1: a separate window, a child process

### 7.1 Roles

The host starts the native Eidovra application (`eidovra-app-native`, `platforms/native-host.md`) with the argument `--embed-child` as a child process, hands it a pairing token privately, and drives it over the MCP connection of `mcp/hosting.md` plus the canvas socket below. The child owns its window, its GPU device and its project store. The host owns nothing of the child's window.

### 7.2 Start and pairing token [ledger Q9]

1. The host draws 32 bytes from its OS entropy source and forms the **pairing token** `ept_` + 52 Crockford base32 characters of those bytes (5 bits per character, the 4 low bits of the last character are 0), the format of the browser pairing token with the prefix `ept_` (`mcp/hosting.md` section 4.3).
2. The host starts the child with the argument `--embed-child` and passes the token as the **first line of the child's standard input** (terminated by a line feed). The token is never an argument, never an environment variable and never a file (a process list, an environment dump and a file are readable by other processes of the user).
3. The child reads the line, checks it with `qry:embed.check_token` (section 11.3), computes `cmd:embed.attach` with the digest (`BLAKE3 derive-key` of the 32 raw bytes under the context `eidovra.token.v1`, as the browser token's `TokenRecord`, `security/host-hardening.md`), opens its listener, and writes one line to its standard output: `eidovra-embed-ready <port>` (decimal loopback port). The child then ignores its standard input.
4. The token is valid for `limit.embed_pair_ttl_ms` milliseconds, is consumed by the first successful pairing, and never appears in a log, a state, a result, an audit record or a revision (the rules of the browser token).
5. The host connects to `127.0.0.1:<port>` (loopback only, never another interface: REQ-PLAT-015). A connection that does not present the token within 5 seconds is closed.

### 7.3 Channels

| Channel | Transport | Carries |
|---|---|---|
| control | the MCP transport of `mcp/hosting.md` section 3 (Streamable HTTP on the loopback port, the discovery bearer of `security/host-hardening.md` section 4.1 replaced by the pairing token for this connection) | the generated command set: every `cmd:` and `qry:` as MCP tools, with `CommandOutcome` and errors as in `mcp/tool-generation.md`; `qry:embed.negotiate` first |
| canvas | a binary WebSocket (`ws://127.0.0.1:<port>/v1/embed/canvas`), the library `tungstenite` of `mcp/hosting.md` section 7 | the messages of section 6, one message per WebSocket binary frame, in `sequence` order; text frames from the host: `{"type":"request_full"}` and `{"type":"pause"}`, `{"type":"resume"}` |

The first frame the host sends on the canvas socket is the text frame `{"type":"pair","token":"ept_...","abi_major":1,"abi_minor":0}`. The child answers `{"type":"paired","stream_id":1}` and then sends a Full. A wrong token, an expired token or a second pairing closes the socket with code 4403 and sends `{"type":"refused","reason":"token"|"expired"|"used"}`. Heartbeats are WebSocket ping every 15 seconds, closed after 45 seconds without pong (the rule of `mcp/hosting.md` section 4.3).

### 7.4 Behaviour

- The child's window is shown and driven by the user as in the native application; commands from the host appear in it. The host and the user are different actors: commands from the host are applied as actor `host`; the interface's own commands as `user`.
- The canvas stream carries the same messages as `eid_canvas_next` with the rules of section 6; a host texture fed by mode 1 equals one fed by mode 2 for the same sequence of commands.
- The child closes when the control connection closes, after it flushes the store, or when the user closes the window; the host sees the socket close and the child's exit code. A host that dies leaves the child running with no controller: the child closes itself when the control connection has been absent for 10 seconds after pairing.
- Only one host pairs with one child at a time (as R-5 of the browser bridge).

## 8. Mode 2: in-engine

The host links the library and calls section 2. The loop of one host frame is:

1. Collect the host's input and call `eid_input_event` (and `eid_input_text`) for each event, positions in points relative to the editor viewport's origin.
2. Call `eid_step` with the host's time. When `EidStepResult.flags` bit1 is set, drain the canvas stream with `eid_canvas_next` until `out->len` is 0 and apply each message to the host texture of the canvas.
3. When bit0 is set, either call `eid_draw_list` and draw it (path a), or call `eid_frame` and show the image (path b).
4. Drain `eid_poll_event` when bit2 is set.
5. Wait for `repaint_after_ms`, the next input event or a `wake`.

Editing in place: the host owns the texture that sprites in its scenes use. The host binds that texture to the user texture id of section 4.3 and to the stream of the active document, so every edit (a stroke, an undo, a palette change) updates the texture and the sprites that show it change as the user draws, with no export step. Saving is the command `cmd:project.save`; the host never reads or writes the store files.

Project lock: the project's store allows one writer (ADR-0102). Mode 1 and mode 2 on the same project at once, or two editors on one project, return `err:store.locked` from the second open.

## 9. Trust and security

| Connection | `ConnectionKind` | `ActorId` | Trust |
|---|---|---|---|
| the library's commands and queries (`eid_command`, `eid_query`) in mode 2 | `HostInternal` | `host` | `Host` |
| the library's interface input (`eid_input_event`, `eid_input_text`) in mode 2, and the child's own window in mode 1 | `NativeUi` | `user` | `Human` |
| the control connection of the mode-1 host after pairing [ledger Q10] | `Embedder` | `host` | `Host` |
| an MCP agent session, in any mode | `AgentSession` | the session's actor | `Agent` |

The embedding engine is **Host trust for its session** (`security/capabilities.md` section 3.1). MCP agents stay `Agent` trust: they hold only explicit grants of a profile, they cannot call `cmd:embed.*` (their namespace `embed` is held by no profile), and they never receive the pairing token (it is a secret held by the host and the child). Host trust means the base rights of `Host`: every capability at scope `Host`, including `host.clock` for the tick the library applies in `eid_step`. The library treats the host as trusted for the commands it sends (the host can already read and write its own memory) and untrusted for the bytes it sends: every argument is checked (section 2) and a refused argument changes nothing.

The loopback bind, the origin and token rules of the browser pairing apply to mode 1: the child binds `127.0.0.1` only; no other interface. The pairing token has 256 bits of entropy.

## 10. The reference embedding and the golden fixtures

### 10.1 The reference host

The **reference host** is a minimal program, `eidovra-embed-ref`, with no engine, window, GPU or graphics dependency. It links only the library through the C ABI of section 2 and the C runtime. It has three subcommands:

| Subcommand | Behaviour |
|---|---|
| `replay <trace> <out-dir>` | reads a recorded trace (section 10.3), calls the ABI step by step, and after each step writes the draw list (`eid_draw_list`), the frame (`eid_frame`) when the step asks for one, and the canvas texture (the host's copy kept up to date from the stream) |
| `compare <out-dir> <golden-dir>` | compares every output with the goldens of section 10.2 as stated there and prints the first difference |
| `child <trace> <out-dir>` | mode 1: starts the native child, pairs with a token, replays the same trace through MCP and the canvas socket, and writes the same outputs |

The host's own texture is a plain byte array `canvas_texture` of `width * height * 4` bytes, updated only by the stream messages of section 6; it is the "host texture" of every criterion that says "equals the canvas".

### 10.2 Golden fixtures

The fixtures live in `fixtures/embedding/` of the repository (the layout of `fixtures/conformance/`, conformance section 2):

| Directory | Content |
|---|---|
| `fixtures/embedding/draw/` | 12 golden draw lists, one `.edl` file each (the bytes of section 4.2) |
| `fixtures/embedding/frames/` | 6 golden frames, one `.rgba` file each (the bytes of section 5.1) and a `.json` with `width_px`, `height_px` |
| `fixtures/embedding/canvas/` | the golden canvas bytes of the trace steps (section 10.3), one `.rgba` per step |
| `fixtures/embedding/traces/` | 3 recorded traces |
| `fixtures/embedding/MANIFEST.json` | the name, size and BLAKE3 of every other file of the directory, sorted by path; the manifest does not list itself |

The 12 golden draw lists, with the viewport and the editor state they are produced from (`pixels_per_point` 1.0 and the dark theme unless stated; sprite `fixture-sprite`, 64 x 64, one layer, one frame):

| # | File | Screen | Viewport (px) |
|---|---|---|---|
| 1 | `d01-pixel-edit-1920` | `ui:ws.pixel_edit` with the sprite open, including the font atlas as full sets | 1920 x 1080 |
| 2 | `d02-pixel-edit-1366` | `ui:ws.pixel_edit` | 1366 x 768 |
| 3 | `d03-pixel-edit-ppp2` | `ui:ws.pixel_edit` at `pixels_per_point` 2.0 | 2560 x 1440 |
| 4 | `d04-pixel-edit-light` | `ui:ws.pixel_edit`, light theme | 1920 x 1080 |
| 5 | `d05-menu-file-open` | the File menu open over `ui:ws.pixel_edit` (the entry `ui:menu.file.new_sprite` visible) | 1920 x 1080 |
| 6 | `d06-menu-edit-open` | the Edit menu open | 1920 x 1080 |
| 7 | `d07-dialog-sequence-confirm` | the modal `ui:modal.sequence_confirm` over `ui:ws.pixel_edit` | 1920 x 1080 |
| 8 | `d08-command-palette` | the command palette open | 1920 x 1080 |
| 9 | `d09-pixel-edit-after-strokes` | `ui:ws.pixel_edit` after the strokes of trace `t01` step 12 | 1920 x 1080 |
| 10 | `d10-pixel-edit-palette-changed` | after the palette change of trace `t01` step 20 | 1920 x 1080 |
| 11 | `d11-pixel-edit-zoom-16` | the viewport at 16x zoom | 1920 x 1080 |
| 12 | `d12-home-no-project` | the Home view with no project open | 1920 x 1080 |

The 6 golden frames are the reference rasterization (section 5.2) of the draw lists `d01`, `d02`, `d05`, `d07`, `d08` and `d09`, named `f01-pixel-edit-1920`, `f02-pixel-edit-1366`, `f03-menu-file-open`, `f04-dialog-sequence-confirm`, `f05-command-palette`, `f06-pixel-edit-after-strokes`.

**Equal to the native app's.** The fixtures are produced by the native application, not by the library under test: `eidovra-app-native --embed-capture <fixture-name> <out-dir>` builds the same editor state through the same commands, calls the shared function that turns the interface frame into the draw list of section 4 (the function that `eid_draw_list` also calls), and writes the draw list; the frame is the rasterization of that draw list by the reference rasterizer. The reference host's output of the same state must equal the golden.

**How equality is judged.**

| Item | Judgement |
|---|---|
| a draw list | **byte equality** of the whole file (all records, including texture-set pixels), compared with BLAKE3 of the file and, on a difference, the first differing byte offset |
| a frame | **byte equality** of all `width_px * height_px * 4` bytes with the golden frame produced by the reference rasterizer (the rasterizer is deterministic, so no tolerance applies; none is defined) [ledger Q12] |
| the native app's GPU render of the same draw list | not a byte comparison: judged by the golden-image rules of `platforms/conformance.md` section 5 for the interface (no tolerance of this file) [ledger Q12] |
| the canvas texture | **byte equality** with the canonical canvas of the same step, which is the canonical flattened image of the active frame at 1:1 (the canonical composite of `raster/compositing.md` section 8, ADR-0004) |

### 10.3 Traces

A trace is a list of steps; each step is one ABI call with its inputs. Trace `t01-paint` has 24 steps: create sprite (step 1), set the viewport (2), 10 brush strokes (3 to 12, each a `PointerDown`, 4 `PointerMove` and a `PointerUp` through `eid_input_event`), undo (13), undo (14), redo (15), change the palette (16 to 20), save (21), and three steps that each open and close a menu (22 to 24). Trace `t02-menu-dialog` has 10 steps (open the menus, open the dialog, close it). Trace `t03-edits-by-command` has 12 steps that make the same strokes as `t01` by `eid_command` instead of input events, to compare path (command) with path (input). A step line is `<n> <call> <hex of canonical bytes or fields>`; the format is in `fixtures/embedding/traces/FORMAT.md`.

## 11. Mechanical forms

### 11.1 Types

#### type:EmbedInfo

- **Owner:** PLAT

```rust
pub struct EmbedInfo {
    pub abi_major: u32,           // 1
    pub abi_minor: u32,           // 0
    pub draw_list_format: u16,    // 1
    pub canvas_format: u16,       // 1
    pub library_version: SmolStr, // the build id of the library
}
```

#### type:NegotiateResult

- **Owner:** PLAT

```rust
pub struct NegotiateResult {
    pub library_major: u32,
    pub library_minor: u32,
    pub effective_minor: u32,    // the host's minor: the library behaves as that minor
}
```

#### type:EmbedInputKind

- **Owner:** PLAT

```rust
/// The values of EidInputEvent.kind (section 2.10).
pub enum EmbedInputKind {
    PointerMove, PointerDown, PointerUp, PointerCancel, PointerLeave,
    Scroll, Pinch, KeyDown, KeyUp, FocusChanged,
}
```

#### type:EmbedInputEvent

- **Owner:** PLAT

```rust
/// The Rust image of EidInputEvent (section 2.2).
pub struct EmbedInputEvent {
    pub kind: u32,
    pub modifiers: u32,
    pub code: u32,
    pub x: f32,
    pub y: f32,
    pub dx: f32,
    pub dy: f32,
    pub pressure: f32,
    pub tilt_x: f32,
    pub tilt_y: f32,
    pub flags: u32,
    pub time_us: u64,
}
```

#### type:CanvasRect

- **Owner:** PLAT

```rust
pub struct CanvasRect {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
}
```

#### type:DamagePlan

- **Owner:** PLAT

```rust
pub enum DamagePlan {
    Nothing,                    // no message
    Full,                       // a Full message
    Delta(Vec<CanvasRect>),     // a Delta message with these rectangles
}
```

#### type:CanvasMessageKind

- **Owner:** PLAT

```rust
pub enum CanvasMessageKind { Full, Delta, Closed }   // the values 1, 2, 3 of the header field `kind`
```

#### type:AttachResult

- **Owner:** PLAT

```rust
pub struct AttachResult {
    pub expires_at: Timestamp,
}
```

#### type:EmbedCommand

- **Owner:** PLAT
- **Placement:** `Command::Embed(EmbedCommand)` in `architecture/commands.md` section 1 names it (ADR-1169, ledger Q11).

```rust
pub enum EmbedCommand {
    Attach { token_digest: ContentHash }, // cmd:embed.attach (section 11.3)
    Detach,                              // cmd:embed.detach (section 11.3)
}
```

#### type:EmbedQuery

- **Owner:** PLAT
- **Placement:** `QueryRequest::Embed(EmbedQuery)` in `architecture/queries.md` names it.

```rust
pub enum EmbedQuery {
    AbiInfo,                                                                 // qry:embed.abi_info
    Negotiate { host_major: u32, host_minor: u32 },                          // qry:embed.negotiate
    CheckInput { event: EmbedInputEvent },                                   // qry:embed.check_input
    CheckToken { token: SmolStr },                                           // qry:embed.check_token
    DamagePlan { width: u32, height: u32, rects: Vec<CanvasRect>, force_full: bool }, // qry:embed.damage_plan
}
```

#### type:EmbedQueryResult

- **Owner:** PLAT
- **Placement:** `QueryResult::Embed(EmbedQueryResult)` in `architecture/queries.md` names it. One variant per query of section 11.3, in the same order, carrying that query's result type.

```rust
pub enum EmbedQueryResult {
    AbiInfo(EmbedInfo),
    Negotiate(NegotiateResult),
    CheckInput(EmbedInputEvent),
    CheckToken(ContentHash),
    DamagePlan(DamagePlan),
}
```

### 11.2 Limits and constants

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.embed_rects_max` | `16` | rectangles per Delta | `REQ-PLAT-042` |
| `limit.embed_canvas_dim_max` | `65535` | pixels per side (the sprite dimension limit) | `REQ-PLAT-042` |
| `limit.embed_events_max` | `1024` | queued events | `REQ-PLAT-038` |
| `limit.embed_canvas_queue_bytes` | `67108864` | bytes pending per stream (64 MiB) | `REQ-PLAT-042` |
| `limit.embed_input_queue_max` | `4096` | queued input events | `REQ-PLAT-038` |
| `limit.embed_mesh_vertices_max` | `65536` | vertices per mesh record | `REQ-PLAT-040` |
| `limit.embed_pair_ttl_ms` | `900000` | milliseconds (15 minutes, the browser token's lifetime) | `REQ-PLAT-043` |

```noema embed.abi
def embed.abi_major :: u32.
embed.abi_major := 1.
def embed.abi_minor :: u32.
embed.abi_minor := 0.
```

### 11.3 Queries and commands

The namespace `embed` is owned by PLAT (contracts section 9.1, ADR-1169, ledger Q11). The queries are answered from their parameters; the commands change host state. Errors added to PLAT's codes are in section 12.

### qry:embed.abi_info — The library's ABI information

- **Satisfies:** REQ-PLAT-039
- **Gating:** REQ-PLAT-039
- **Limits:** none
- **Parameters:** `{}`.
- **Result:** `type:EmbedInfo`.
- **Errors:** none beyond the envelope errors of ARCH.
- **Surfaces:** MCP tool `embed_abi_info` (hidden from agents without `read.embed`); the ABI function `eid_get_info`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(EmbedInfo(embed.abi_major(), embed.abi_minor(), 1, 1, embed.build_id()))` | `REQ-PLAT-039` |

`embed.build_id()` is the build id of the library (`platforms/build-packaging.md` section 8).

### qry:embed.negotiate — The ABI compatibility rule

- **Satisfies:** REQ-PLAT-039
- **Gating:** REQ-PLAT-039
- **Limits:** none
- **Parameters:** `{ host_major: u32, host_minor: u32 }`.
- **Result:** `type:NegotiateResult`.
- **Errors:** `err:embed.abi_incompatible`.
- **Surfaces:** MCP tool `embed_negotiate`; the check inside `eid_editor_create`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `HostMajor \== embed.abi_major()` | `err:embed.abi_incompatible` | `REQ-PLAT-039` |
| 2 | `HostMinor > embed.abi_minor()` | `err:embed.abi_incompatible` | `REQ-PLAT-039` |
| 3 | `true` | `ok(NegotiateResult(embed.abi_major(), embed.abi_minor(), HostMinor))` | `REQ-PLAT-039` |

### qry:embed.check_input — Validate and normalise one input event

- **Satisfies:** REQ-PLAT-038
- **Gating:** REQ-PLAT-038
- **Limits:** none
- **Parameters:** `{ event: EmbedInputEvent }`.
- **Result:** `type:EmbedInputEvent`, the event with pressure and tilt clamped as `PointerSample::new` does.
- **Errors:** `err:embed.event_invalid`.
- **Surfaces:** the check inside `eid_input_event`; MCP tool `embed_check_input`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ embed.input_kind_known(Event)` | `err:embed.event_invalid` | `REQ-PLAT-038` |
| 2 | `embed.input_nonfinite_position(Event)` | `err:embed.event_invalid` | `REQ-PLAT-038` |
| 3 | `embed.input_key_unknown(Event)` | `err:embed.event_invalid` | `REQ-PLAT-038` |
| 4 | `embed.input_pinch_not_positive(Event)` | `err:embed.event_invalid` | `REQ-PLAT-038` |
| 5 | `true` | `ok(embed.input_normalise(Event))` | `REQ-PLAT-038` |

`embed.input_kind_known(E)` holds for a `kind` of 0 to 9. `embed.input_nonfinite_position(E)` holds when `x` or `y` is not finite, for the kinds that read them (0, 1, 2, 5, 6). `embed.input_key_unknown(E)` holds for kinds 7 and 8 with `code` above 72. `embed.input_pinch_not_positive(E)` holds for kind 6 when `dx` is not finite or not greater than 0. `embed.input_normalise(E)` clamps `pressure` to 0.0..1.0 (a non-finite pressure becomes 1.0), each tilt component to -90.0..90.0 (a non-finite component makes both 0.0), and leaves every other field.

### qry:embed.check_token — Validate the pairing token text

- **Satisfies:** REQ-PLAT-043
- **Gating:** REQ-PLAT-043
- **Limits:** none
- **Parameters:** `{ token: SmolStr }`.
- **Result:** `type:ContentHash`, the BLAKE3 derive-key digest of the 32 raw bytes under `eidovra.token.v1`.
- **Errors:** `err:embed.token_malformed`.
- **Surfaces:** the child's start (section 7.2 step 3); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `str.len(Token) \== 56` | `err:embed.token_malformed` | `REQ-PLAT-043` |
| 2 | `\+ str.starts_with(Token, "ept_")` | `err:embed.token_malformed` | `REQ-PLAT-043` |
| 3 | `\+ embed.crockford_ok(str.slice(Token, 4, 52))` | `err:embed.token_malformed` | `REQ-PLAT-043` |
| 4 | `true` | `ok(embed.token_digest(str.slice(Token, 4, 52)))` | `REQ-PLAT-043` |

`embed.crockford_ok(S)` holds when every character of `S` is in the Crockford base32 alphabet (upper case, without `I`, `L`, `O`, `U`) and the 4 low bits of the last character are 0. `embed.token_digest(S)` decodes `S` to 32 bytes and applies the BLAKE3 derive-key of `eidovra.token.v1`.

### qry:embed.damage_plan — What a canvas stream emits for a set of changed rectangles

- **Satisfies:** REQ-PLAT-042
- **Gating:** REQ-PLAT-042
- **Limits:** limit.embed_canvas_dim_max, limit.embed_rects_max
- **Parameters:** `{ width: u32, height: u32, rects: Vec<CanvasRect>, force_full: bool }`.
- **Result:** `type:DamagePlan`.
- **Errors:** `err:embed.canvas_invalid`; `err:embed.rect_invalid`.
- **Surfaces:** the stream producer of section 6; MCP tool `embed_damage_plan`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Width == 0 or Height == 0 or Width > limit.embed_canvas_dim_max or Height > limit.embed_canvas_dim_max` | `err:embed.canvas_invalid` | `REQ-PLAT-042` |
| 2 | `embed.rect_out_of_bounds(Width, Height, Rects)` | `err:embed.rect_invalid` | `REQ-PLAT-042` |
| 3 | `ForceFull` | `ok(Full())` | `REQ-PLAT-042` |
| 4 | `array.len(Rects) == 0` | `ok(Nothing())` | `REQ-PLAT-042` |
| 5 | `embed.merged_area(Rects) * 2 >= Width * Height` | `ok(Full())` | `REQ-PLAT-042` |
| 6 | `array.len(embed.merge(Rects)) > limit.embed_rects_max` | `ok(Delta([embed.bounds(Rects)]))` | `REQ-PLAT-042` |
| 7 | `true` | `ok(Delta(embed.merge(Rects)))` | `REQ-PLAT-042` |

`embed.rect_out_of_bounds(W, H, Rs)` holds when a rectangle has `w` or `h` equal to 0, or `x + w > W`, or `y + h > H`. `embed.merge(Rs)` and `embed.merged_area(Rs)` are the merge of section 6.4 and the sum of the areas of its result. `embed.bounds(Rs)` is the smallest rectangle that contains every rectangle of `Rs`.

### cmd:embed.attach — Register the pairing token digest of the embedding host

- **Satisfies:** REQ-PLAT-043, REQ-PLAT-045
- **Gating:** REQ-PLAT-043, REQ-PLAT-045
- **Effects:** none
- **Limits:** limit.embed_pair_ttl_ms
- **Payload:** `{ token_digest: ContentHash }`. The digest is the result of `qry:embed.check_token`; the token text is never a payload.
- **Result:** `type:AttachResult`. `expires_at` is the issue time plus `limit.embed_pair_ttl_ms`.
- **Errors:** `err:permission.denied` without `host.user`; `err:embed.already_attached` while one embedding host is attached.
- **Undo:** None (host state).
- **Surfaces:** the child's start in mode 1 (issued by the host actor of the child); MCP tool `embed_attach` (host-only, not listed for agents); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ has_host_user(Envelope)` | `err:permission.denied` | `REQ-PLAT-045` |
| 2 | `embed.attached(McpHost)` | `err:embed.already_attached` | `REQ-PLAT-043` |
| 3 | `true` | `ok(embed.attach_state(McpHost, TokenDigest, limit.embed_pair_ttl_ms), embed.attach_result(McpHost, limit.embed_pair_ttl_ms), [])` | `REQ-PLAT-043`, `REQ-PLAT-045` |

`has_host_user(E)` is the atom of `cmd:agent.pair_browser`. `embed.attached(H)` holds while a pairing of kind `ept_` is attached to host `H`. `embed.attach_state(H, D, T)` is the host state with the `TokenRecord` of digest `D` in the state `Issued`, expiring `T` milliseconds after the call; the token text is in no state, result, log, audit record or revision. `embed.attach_result(H, T)` is the `AttachResult` with that expiry.

### cmd:embed.detach — End the embedding host's pairing

- **Satisfies:** REQ-PLAT-043, REQ-PLAT-045
- **Gating:** REQ-PLAT-043, REQ-PLAT-045
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`.
- **Result:** `()`. Closes the control connection and the canvas socket, and discards the token record.
- **Errors:** `err:permission.denied` without `host.user`; `err:embed.not_attached` when none is attached.
- **Undo:** None (host state).
- **Surfaces:** MCP tool `embed_detach` (host-only); CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ has_host_user(Envelope)` | `err:permission.denied` | `REQ-PLAT-045` |
| 2 | `\+ embed.attached(McpHost)` | `err:embed.not_attached` | `REQ-PLAT-043` |
| 3 | `true` | `ok(embed.detached(McpHost), none(), [])` | `REQ-PLAT-043`, `REQ-PLAT-045` |

`embed.detached(H)` is the host state with the control connection and the canvas socket closed and the `TokenRecord` discarded.

## 12. Error codes

PLAT's embedding codes, `err:embed.*` (details, handling and retry as `platforms/errors.md`):

| Code | Raised when | Retryable | Handling | Details payload |
|---|---|---|---|---|
| `err:embed.invalid_argument` | a null pointer, a bad `struct_size`, invalid UTF-8, a reserved bit, an out-of-range value (section 2) | no | `Refuse` | `{ "field": string }` |
| `err:embed.buffer_too_small` | `eid_frame` capacity below the frame size | yes, with a larger buffer | `Refuse` | `{ "required_bytes": u64 }` |
| `err:embed.abi_incompatible` | the rule of section 2.7 failed | no | `Refuse` | `{ "host_major": u32, "host_minor": u32, "library_major": u32, "library_minor": u32 }` |
| `err:embed.busy` | a concurrent or re-entrant call (T1, T5) | yes | `Refuse` | `{}` |
| `err:embed.event_invalid` | an input event failed `qry:embed.check_input` | no | `Refuse` | `{ "kind": u32 }` |
| `err:embed.layout_invalid` | a draw-list, frame or stream buffer breaks section 1.1 (read side) | no | `Refuse` | `{ "offset": u64 }` |
| `err:embed.stream_closed` | a stream handle whose editor was destroyed | no | `Refuse` | `{}` |
| `err:embed.canvas_invalid` | a canvas size of 0 or beyond the limit | no | `Refuse` | `{ "width": u32, "height": u32 }` |
| `err:embed.rect_invalid` | a changed rectangle outside the canvas or empty | no | `Refuse` | `{ "index": u32 }` |
| `err:embed.token_malformed` | the pairing token text breaks section 7.2 | no | `Refuse` | `{}` |
| `err:embed.already_attached` | a second embedding host attaches | no | `Refuse` | `{}` |
| `err:embed.not_attached` | detach with none attached | no | `Refuse` | `{}` |

## 13. Requirements and tests

The requirements are REQ-PLAT-037 to REQ-PLAT-047 in [requirements-embedding.md](requirements-embedding.md) and the tests TEST-PLAT-057 to TEST-PLAT-067 in [tests-embedding.md](tests-embedding.md). The annex conformance of the annex listed in the platform index is REQ-PLAT-048 to REQ-PLAT-052 in the same requirements file, marked as annex conformance, with TEST-PLAT-068 to TEST-PLAT-072.
