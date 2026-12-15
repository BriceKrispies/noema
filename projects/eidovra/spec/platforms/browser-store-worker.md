# Browser store worker

Owner: PLAT. Index: [index.md](index.md). Parent: [browser-host.md](browser-host.md) §5 (OPFS rules) and §4 (memory). Decision: ADR-0919 (the store worker entry point, budget and messages), ADR-0912 (worker transport). Requirements: AC-PLAT-008.4 and AC-PLAT-014.8 in [requirements.md](requirements.md); tests in [conformance.md](conformance.md) §7 (TEST-PLAT-046).

The OPFS sync access handle exists only in dedicated workers (technology-baseline §4.4), and the main thread must never touch OPFS synchronously (browser-host §5). The store worker is the one worker that holds sync access handles for the browser store. The OPFS adapter `eidovra-store-opfs` (PER) runs inside it; PLAT owns only the worker, its messages and its failure rules.

## 1. Creation

- One store worker exists per page. The main thread creates it at start-up, before the start-up probe of browser-host §5.1, with `new Worker("./worker.js?build=" + buildIdHex, { type: "module", name: "store" })` (browser-host §2.4).
- `worker.js` (browser-host §1) reads `self.name`. When it is `"store"` it calls `store_worker_main(build_id_hex)` (browser-host §2.3). Otherwise it calls `worker_main(build_id_hex)`, with the build id of its own URL (browser-host §2.4). The bundle has no second script, so the file set of AC-PLAT-021.1 is unchanged.
- The store worker instantiates the same module file as the main thread and the job workers (AC-PLAT-014.2 build check applies).
- Linear memory: initial 256 pages; budget 1 GiB = 16,384 pages (browser-host §4.1). The reservation helper of browser-host §4.2 covers every store read and write buffer.

## 2. Start-up handshake

1. The worker posts `Ready { protocol: 1, build_id }` as its first message, as a job worker does (browser-host §7.1).
2. The main thread compares `build_id` with its own. A different `build_id` or protocol terminates the store worker and is handled as a failed start.
3. A store worker that is not Ready within `WorkerPoolConfig.startup_timeout_ms` (5000) is terminated and counts as a failed start.
4. A failed start is one failure event of §5. Until the second failure event of the session, a replacement is started; after the second, the store is unavailable: each store request returns `err:platform.storage_unavailable` with reason "store worker not ready", and the save action offers download (browser-host §5, `Redirect`).

## 3. Requests

- The main thread sends `WorkerMessage::StoreRun { request, bytes }`. `request` is a number that the main thread assigns, unique per page session. `bytes` is the canonical encoding (ADR-0006) of PER's `StoreRequest`; PER owns that encoding (DEF-PER-R7-876). PLAT transfers the bytes and does not interpret them.
- The store worker decodes the bytes, runs the request on `eidovra-store-opfs`, and replies with exactly one of:
  - `StoreDone { request, bytes }`, where `bytes` is the canonical encoding of PER's `StoreOutput`;
  - `StoreFailed { request, code }`, where `code` is the `err:` code of the failure (the PER code, or `err:platform.*` of errors.md).
- Requests are served in the order sent. One request is in flight at a time, so the batch order of PER (layouts §3.2) is the order of the calls.
- Every `Vec<u8>` is transferred (not copied). A payload over 128 MiB is refused on the sender with `err:platform.message_too_large` (browser-host §7.3).
- Sync access handles are held only by the store worker. A writable open keeps its handle inside the worker until the matching `Close` request (persistence/store-api.md). The main thread holds no handle.
- A completion re-enters the core as `Command::EffectResult` through the runtime (runtime.md §6.2). The main thread does not wait for a reply.

## 4. Decode failure

A `StoreRun` whose bytes fail canonical decoding, or a message of a job variant, is a protocol failure: the store worker is terminated by the main thread, the request returns `err:platform.message_decode_failed`, and §5 applies. The worker side never posts a partial reply.

## 5. Failure

- A store worker that errors, runs out of its budget (`err:platform.memory_exhausted`), or is terminated while a request is in flight: the in-flight request returns `err:platform.storage_unavailable` with reason "store worker failed". Termination releases every sync access handle the worker held.
- Each such event is a failure event of the session. After the first failure event the main thread starts one replacement store worker, under §2; store requests wait for its `Ready`.
- A store that was open in the failed worker is not reopened automatically. The recovery of an unsaved change follows PER's pending-batch rule (layouts §3.2 and §4), so the state of the last committed batch is the state that survives.
- After the second failure event of the session the store is unavailable for the rest of the session: each store request returns `err:platform.storage_unavailable`, the save action offers download, and the page shows the in-page message of browser-host §5 for the store.

## 6. Limits

| Item | Value |
|---|---|
| Store workers per page | 1 |
| Budget | 1 GiB (16,384 pages) |
| Start timeout | 5000 ms |
| Failure events per session before the store is unavailable | 2 (a failed start or a worker failure in flight, §5) |
| In-flight requests | 1 |
