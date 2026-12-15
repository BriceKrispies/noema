# Platform error codes

Owner: PLAT. Index: [index.md](index.md). Error model: contracts §16. Namespace: `platform` (PLAT's own `err:` namespace; `_interfaces.md` lists the addition to contracts §9.1).

Every code is returned as `EffectFailure.code` (ARCH) or, for start-up and boundary calls, as `ErrorCode` (ADR-0104). Messages are English, one sentence, and contain no path. `retryable` is the value placed in `EffectFailure.retryable`.

| Code | Raised when | Retryable | Handling (capability-matrix §1) | Details payload |
|---|---|---|---|---|
| `err:platform.os_unsupported` | native start on an OS below ADR-0906 floor | no | `Refuse` | `{ "found": string, "minimum": string }` |
| `err:platform.browser_unsupported` | browser lacks module workers, OPFS or the probes of browser-host §1.1 | no | `Refuse` | `{ "missing_probe": string }` |
| `err:platform.gpu_unavailable` | no hardware adapter and no software adapter on any backend of the host's order; raised at start, before any window or canvas (ADR-0909, ADR-0917) | no | `Refuse` at start | `{ "tried": [string] }` |
| `err:platform.gpu_device_lost` | device or context lost (browser-host §3.3, §3.4) | yes, up to three recreations | after the third failed recreation the host autosaves and shows this error in the error panel, then stops presenting (ADR-0909) | `{ "attempt": u32 }` |
| `err:platform.memory_exhausted` | a reservation by the budget helper (browser-host §4.2) would exceed the budget of the instance: 3 GiB main, 1 GiB per worker or store worker (ADR-0915, ADR-0919) | no | `Refuse` | `{ "requested_bytes": u64, "current_bytes": u64, "budget_bytes": u64 }` |
| `err:platform.storage_unavailable` | `navigator.storage.getDirectory()` rejects, OPFS is denied, or the store worker is not Ready or failed twice (browser-store-worker.md §2, §5) | no | `Redirect` (download-on-save) | `{ "reason": string }` |
| `err:platform.storage_quota_exceeded` | estimated remaining quota is below the save size (AC-PLAT-025.1) | no | `Refuse` | `{ "needed_bytes": u64, "available_bytes": u64 }` |
| `err:platform.file_too_large` | a save request exceeds 512 MiB before its dialog opens, or an opened file exceeds 512 MiB before any byte is read (AC-PLAT-009.2) | no | `Refuse` | `{ "limit_bytes": u64 }` |
| `err:platform.file_handle_expired` | a `FileToken` no longer maps to a handle, or a `WriteFiles` destination token is not registered in this session | no | `Refuse` | `{ "token": u64 }` |
| `err:platform.file_read_failed` | the platform refused or failed to read the chosen file | yes | `Refuse` | `{ "reason": string }` |
| `err:platform.file_write_failed` | the platform refused or failed to write the chosen file. Reasons: "path invalid", "duplicate path", "sha256 mismatch" (refused before the first write, types §2), "read back mismatch" (after a write). No partial file is left | yes | `Refuse` | `{ "reason": string }` |
| `err:platform.directory_pick_unsupported` | `FilePickRequest::PickDirectory` on a browser without `showDirectoryPicker` | no | `Redirect` (export destination `BrowserStorage`, compile-pipeline §8) | `{}` |
| `err:platform.path_not_utf8` | a native path is not valid UTF-8 (native-host §10) | no | `Refuse` | `{}` |
| `err:platform.clipboard_unavailable` | read or write refused by the platform (permission, gesture, OS lock) | yes | `Refuse` with message to retry from a gesture | `{ "reason": string }` |
| `err:platform.clipboard_format_unsupported` | the requested MIME type, layout or buffer length is not supported | no | `Redirect` to download (image) or `Degraded` (HTML) | `{ "format": string }` |
| `err:platform.clipboard_image_too_large` | image wider or taller than 4096 pixels (ClipboardImage::validate) | no | `Refuse` | `{ "width": u32, "height": u32, "limit": u32 }` |
| `err:platform.open_external_refused` | target scheme is outside the allow-list (native-host §5.2) | no | `Refuse` | `{ "scheme": string }` |
| `err:platform.external_unsupported` | the host cannot perform the target kind (reveal in the browser) | no | `Redirect` (download) | `{ "target": string }` |
| `err:platform.fullscreen_refused` | fullscreen request while `navigator.userActivation.isActive` is false, or denied by Permissions-Policy (browser-host §9.5) | yes, from a gesture | native: `Redirect` (maximize); browser: `Redirect` to an in-app notice, canvas size unchanged (browser-host §9.3) | `{ "reason": string }` |
| `err:platform.worker_failed` | a job failed on two workers in succession (browser-host §7.4); there is no main-thread retry after this error. The main-thread run of browser-host §7.5 applies only when no worker is Ready | no | `Refuse` for that job | `{ "job": u64, "attempts": u32 }` |
| `err:platform.worker_protocol_mismatch` | a worker's `Ready` reports another protocol or build (AC-PLAT-014.2); the pool then reloads only on user consent (build-packaging §10) | no | `Refuse` for that worker; pool continues with the others | `{ "expected_protocol": u32, "found_protocol": u32 }` |
| `err:platform.cache_miss` | a worker receives `Run` with `WorkerInput::Cached(hash)` for a hash it does not hold (types §7, browser-host §7.2) | yes, once, with `Bytes` on the same worker | the pool resends the job's input as `Bytes`; the resend is the job's single retry (AC-PLAT-014.9) | `{ "hash": string }` |
| `err:platform.message_too_large` | a worker message payload exceeds 128 MiB (AC-PLAT-014.4) | no | `Refuse` | `{ "bytes": u64, "limit_bytes": u64 }` |
| `err:platform.message_decode_failed` | a worker or store message fails canonical decoding (trailing bytes included), or carries a variant of the other role (browser-host §7.4, browser-store-worker.md §4). The receiving side terminates that worker | no | `Refuse` for the job or request it held | `{ "bytes": u64 }` |
| `err:platform.value_too_large` | a declared size limit is exceeded: clipboard text or HTML over 1,048,576 bytes, a `Url` over 2048 bytes, a `display_name` over 255 bytes, a filter label over 64 bytes, more than 16 filters or 16 extensions (types §1 to §3) | no | `Refuse` | `{ "field": string, "limit": u64, "actual": u64 }` |
| `err:platform.value_invalid` | a value fails its shape rule: an extension outside `[a-z0-9]{1,16}`, a display name with a separator, a `step_budget` outside 1..=1024, a text that is not a capability row ID (types §2, §5, §6) | no | `Refuse` | `{ "field": string, "reason": string }` |
| `err:platform.manifest_invalid` | a build manifest does not parse, or does not re-serialize to its own bytes (build-packaging §8, AC-PLAT-021.3); at native start, a `build-manifest.json` that is absent, changed, or whose `build_id` member is wrong (build-packaging §8.1, reason "absent", "invalid" or "build_id mismatch") | no | `Refuse`; the build fails, or native start is refused | `{ "reason": string }` |
| `err:platform.capability_unavailable` | an effect of a kind the host does not provide (for example Clipboard in `eidovra-cli`) | no | `Refuse` | `{ "capability": string }` |
| `err:platform.timer_unavailable` | the native or browser profile cannot arm a wake (for example the event loop has ended). Not raised in the headless profile, whose runtime loop serves wakes (capability-matrix §3.1) | yes | `Degraded` (playback uses frame ticks) | `{}` |

No notification error code exists in version 1: every notification has the in-app area as its only route (ADR-0920 §2). A later ADR that pins a native notification crate defines its code.

## 1. Rust error enum

```rust
pub enum PlatformError {
    OsUnsupported { found: String, minimum: String },
    BrowserUnsupported { missing_probe: String },
    GpuUnavailable { tried: Vec<String> },
    GpuDeviceLost { attempt: u32 },
    MemoryExhausted { requested_bytes: u64, current_bytes: u64, budget_bytes: u64 },
    StorageUnavailable { reason: String },
    StorageQuotaExceeded { needed_bytes: u64, available_bytes: u64 },
    FileTooLarge { limit_bytes: u64 },
    FileHandleExpired { token: u64 },
    FileReadFailed { reason: String },
    FileWriteFailed { reason: String },
    PathNotUtf8,
    DirectoryPickUnsupported,
    ClipboardUnavailable { reason: String },
    ClipboardFormatUnsupported { format: String },
    ClipboardImageTooLarge { width: u32, height: u32, limit: u32 },
    OpenExternalRefused { scheme: String },
    ExternalUnsupported { target: String },
    FullscreenRefused { reason: String },
    WorkerFailed { job: u64, attempts: u32 },
    WorkerProtocolMismatch { expected_protocol: u32, found_protocol: u32 },
    CacheMiss { hash: String },
    MessageTooLarge { bytes: u64, limit_bytes: u64 },
    MessageDecodeFailed { bytes: u64 },
    ValueTooLarge { field: String, limit: u64, actual: u64 },
    ValueInvalid { field: String, reason: String },
    ManifestInvalid { reason: String },
    CapabilityUnavailable { capability: String },
    TimerUnavailable,
}

impl PlatformError {
    /// The err: code of the variant; one-to-one with the table above.
    pub fn code(&self) -> ErrorCode;
    /// retryable flag of the table above.
    pub fn retryable(&self) -> bool;
}
```

Invariants: `code()` is injective over variants; every variant has exactly one row in the table; the `details` JSON of each variant is the payload of its row (INV-PLAT-002 and AC-PLAT-022.1 cover coverage through the matrix).

## 2. Mapping rules

1. Adapters map platform errors to a `PlatformError` variant; the message is the variant's English sentence, never the raw platform message if the raw message contains a path.
2. A platform error that has no variant is mapped to `FileReadFailed`, `FileWriteFailed` or `ClipboardUnavailable` by the operation it belongs to, with the raw reason truncated to 128 bytes and path-stripped.
3. The store lock outcome (a project already open in another browser tab, browser-host §5) is the owner's code `err:store.locked` (PER). PLAT does not define it; the store adapter reports it and the browser shows the in-page message of browser-host §5.
4. Errors never abort the application (contracts §5); they surface as `EffectResult` failures or start-up panels.
5. A rejected browser Promise maps to a code by the table of browser-host §6.5 (for example `AbortError` on a picker is `Cancelled`, not an error). The DOM exception name is never placed in a message unless it is the `reason` of the row, truncated to 128 bytes.
