# Ledger WG-6766: the embedding ABI, the draw list, the frame, the live-canvas stream and the two modes

Scope: `platforms/embedding.md`, `platforms/requirements-embedding.md`, `platforms/tests-embedding.md`, the annex `platforms/embedding-godot.md` (WG-6767), ADR-1169, and the edits in `security/capabilities.md`, `security/grants.md`, `security/host-hardening.md`, `architecture/contracts.md`, `architecture/commands.md`, `architecture/queries.md`, `mcp/tool-generation.md` and the implementation counts. The owner required the embedding on 2026-12-12; the ABI details are drafted here.

Hard-to-reverse choices are not decided silently. Each is a question below, with its options, a recommendation with the reason, and the spec text it fixes. The spec carries the recommendation, marked with its ledger id `Q<n>`; all were approved on 2026-12-12. Reversible choices are decided and recorded as readings (R rows) at the end.

## Questions for the owner

**All answered (owner, 2026-12-12): Q1 to Q13 as recommended.** ADR-1169 is accepted; the spec text written as each recommendation stands and is no longer marked pending.

### Q1. Calling convention and type model — answered: as recommended (owner, 2026-12-12)

- **Question:** What is the ABI's calling convention and integer model, and which targets does version 1 cover?
- **Options:** (A) the platform's default C ABI (`extern "C"`), C11 header, fixed-width integers only, 64-bit targets only in version 1. (B) The same plus 32-bit targets (`size_t`-sized pointers in every struct, so every layout has two forms). (C) A stable layer that passes everything as canonical bytes through one entry point, `eid_call(bytes) -> bytes`.
- **Recommendation:** A. Every language binds a plain C ABI; fixed-width fields give one layout; 32-bit hosts are not a stated requirement, and a second layout form doubles every size assertion. Option C is the smallest ABI but makes every input event and frame an allocation and loses typed struct checks.
- **Spec text it fixes:** embedding section 2.1 and the struct sizes of section 2.2 (REQ-PLAT-037, AC-PLAT-037.1).

### Q2. Handle representation — answered: as recommended (owner, 2026-12-12)

- **Question:** How is an editor or stream handle represented?
- **Options:** (A) an opaque pointer to an incomplete struct (`EidEditor *`). (B) a 64-bit integer (a slot index plus a generation), so a stale handle is detected and bindings pass a plain integer.
- **Recommendation:** A. It is the usual C idiom, type-safe in C and C++, and the handle's lifetime is stated (section 2.4). B detects a use after destroy but needs a global table and a lock on every call.
- **Spec text it fixes:** section 2.1 (handles), the function table of 2.3.

### Q3. Error representation — answered: as recommended (owner, 2026-12-12)

- **Question:** How does a call report an error?
- **Options:** (A) every function returns a 32-bit status (0 ok, negative error) and the structured error (`CommandError` bytes) is fetched with `eid_last_error`. (B) every function returns a struct `{ status, error_bytes }`. (C) the spec's text code (`err:ns.code`) is returned directly as a string.
- **Recommendation:** A. A status is trivial to bind from any language; the spec's error codes stay the single vocabulary because each status names one `err:` code (section 2.8) and the full code and details are in the `CommandError` bytes, the same value MCP returns (ADR-0104). B needs a struct return, which several foreign-function layers handle badly. C allocates on every failure.
- **Spec text it fixes:** section 2.8 (the status table, with 10 fixed values), AC-PLAT-039.2.

### Q4. String encoding across the ABI — answered: as recommended (owner, 2026-12-12)

- **Question:** How is text passed?
- **Options:** (A) `(ptr, len)` UTF-8, not NUL-terminated, not normalized by the ABI; canonical byte payloads carry their own NFC rule. (B) NUL-terminated UTF-8. (C) UTF-16 for hosts whose strings are UTF-16.
- **Recommendation:** A. It matches the spec's text rule (UTF-8, NFC inside canonical bytes, `traceability/mechanical-forms.md` section 2), carries embedded zero bytes and needs no scan. B cannot carry a zero byte and costs a scan. C is a second encoding with no gain.
- **Spec text it fixes:** section 2.1 (`EidStr`), the `eid_input_text` and `project_path` fields.

### Q5. Versioning rule — answered: as recommended (owner, 2026-12-12)

- **Question:** What is the compatibility rule?
- **Options:** (A) `(major, minor)`: the host built against `(M, m)` works with a library `(M', m')` when `M = M'` and `m <= m'`; structs grow at the end with `struct_size`; formats carry their own version. (B) a single integer version that must match exactly. (C) feature flags negotiated at create.
- **Recommendation:** A. It is the common rule, lets a library be upgraded under an old host, and makes the extension rule mechanical (`qry:embed.negotiate`, AC-PLAT-039.1 with 12 combinations). B forces a rebuild of the host for every library change. C is more flexible and harder to test.
- **Spec text it fixes:** section 2.7, `qry:embed.negotiate`, `qry:embed.abi_info`.

### Q6. Vertex format of the draw list — answered: as recommended (owner, 2026-12-12)

- **Question:** What is a vertex?
- **Options:** (A) the layout of egui 0.38's `epaint::Vertex`: position (2 x f32, points), texture coordinate (2 x f32), colour (4 x u8, premultiplied sRGBA): 20 bytes. (B) a wider vertex with f32 colour in linear space. (C) 16-bit positions in pixel space (a compact format).
- **Recommendation:** A. The native application draws egui meshes (ADR-0900), so the draw list is the meshes the application already produces and a host that already draws egui meshes uploads the bytes unchanged; the golden draw lists equal the native application's with no conversion. B and C need a conversion the native path does not have, and a conversion is a place where the goldens could differ.
- **Spec text it fixes:** section 4.2 (the vertex table), AC-PLAT-040.1.

### Q7. Index width — answered: as recommended (owner, 2026-12-12)

- **Question:** What is an index?
- **Options:** (A) `u32`, local to the mesh. (B) `u16`, with meshes split at 65,535 vertices. (C) either, chosen per mesh by a flag.
- **Recommendation:** A. egui's indices are `u32`; a flag (C) doubles every code path. B is smaller but the interface's large meshes (the font atlas text of a whole window) would split often. The spec also bounds a mesh at 65,536 vertices (`limit.embed_mesh_vertices_max`), so a host may narrow indices itself.
- **Spec text it fixes:** section 4.2 (the mesh record), `limit.embed_mesh_vertices_max`.

### Q8. Colour format and premultiplication — answered: as recommended (owner, 2026-12-12)

- **Question:** What colour format and alpha convention do the draw list, the texture deltas, the frame and the canvas stream use?
- **Options:** (A) draw-list vertex colours and texture pixels: RGBA8, sRGB-encoded, **premultiplied** (egui 0.38's convention); frame: RGBA8 sRGB-encoded with alpha 255 in every pixel (so premultiplied and straight are the same bytes); canvas stream: RGBA8 sRGB-encoded **straight** alpha, the canonical colour of `raster/colour-modes.md` section 8.1. (B) everything straight alpha. (C) everything premultiplied, including the canvas.
- **Recommendation:** A. Each path keeps the convention of the source it carries: the interface library is premultiplied; the canonical canvas is straight (ADR-0016, RAS section 8.1), so the stream is byte-equal to the canonical image and a host converts only at its own texture upload. A premultiplied canvas (C) would not be byte-equal to the canonical bytes and could not represent every straight value (colour under alpha 0).
- **Spec text it fixes:** sections 4.2 (texture sets), 5.1 (frame), 6.1 and 6.2 (canvas), AC-PLAT-041.1, AC-PLAT-042.1.

### Q9. Pairing token format and delivery (mode 1) — answered: as recommended (owner, 2026-12-12)

- **Question:** What is the engine's pairing token and how does the child receive it?
- **Options:** (A) the browser token's format with another prefix: `ept_` + 52 Crockford base32 characters of 32 random bytes, valid 15 minutes, consumed by the first pairing; delivered on the child's standard input (first line). (B) the same token in an environment variable or an argument. (C) a token written to a file with a user-only ACL.
- **Recommendation:** A. One token format and one `TokenRecord` for every pairing (`mcp/hosting.md` section 4.3, `security/host-hardening.md`), 256 bits of entropy; a standard-input line is private to the two processes (an argument and an environment are readable by other processes of the user, and a file persists).
- **Spec text it fixes:** section 7.2, `qry:embed.check_token`, `cmd:embed.attach`, AC-PLAT-043.1 and AC-PLAT-043.2.

### Q10. Trust of the mode 1 engine connection — answered: as recommended (owner, 2026-12-12)

- **Question:** What connection kind and trust class does a host that drives a separate window have after pairing?
- **Options:** (A) a new `ConnectionKind::Embedder` mapped to actor `host`, trust `Host`; `AC-SEC-037.1` becomes 8 kinds by 6 token states (48). (B) the existing `Bridge` kind (actor `bridge`, trust `Agent`, profile `bridge`): the engine would hold only explicit grants and no `host.*` capability. (C) `CliVerified` (Human).
- **Recommendation:** A. The owner's requirement is that the embedding engine is Host trust for its session, so mode 1 must give the same trust as mode 2 (the engine started the child and holds the secret token); B and C would make the two modes differ in what the engine may do (B cannot send `cmd:app.tick`, C lacks `host.clock`). The cost of A is a new connection kind: the count of `AC-SEC-037.1` and `TEST-SEC` changes from 42 to 48, which this branch edits.
- **Spec text it fixes:** `security/capabilities.md` section 3.1 (the `Embedder` row and the paragraph on the embedding engine), `type:ConnectionKind`, `security/host-hardening.md` AC-SEC-037.1, `security/tests.md`, embedding section 9.

### Q11. A new command and query namespace `embed` — answered: as recommended (owner, 2026-12-12)

- **Question:** Are the embedding commands and queries in a new namespace, or in an existing one?
- **Options:** (A) a new namespace `embed`, owned by PLAT: contracts section 9.1 gains it, `Command` and `QueryRequest` gain a variant each, and the counts become 73 and 67. (B) the `agent` namespace (MCP). (C) no commands or queries: the ABI functions are the only surface, and the mechanical forms are written as blocks.
- **Recommendation:** A. A command or query may only be defined in its owner's namespace (contracts section 9.1), PLAT owns none that fits, and `agent` is the MCP host's session namespace. The cost is the cascade of counts which this branch edits (`commands-requirements.md`, `queries.md`, `architecture/tests.md`), and the exclusion of `embed` from the default profiles (`capabilities.md` section 9, rule G13). C is the smallest change but gives the owner's requirement ("new commands and queries in mechanical form") nothing to be in.
- **Spec text it fixes:** `architecture/contracts.md` section 9.1, `architecture/commands.md` section 1, `architecture/queries.md` section 1, embedding section 11.3.

### Q12. How a frame is judged equal to the native application's — answered: as recommended (owner, 2026-12-12)

- **Question:** The native application draws with a GPU renderer, so its pixels depend on the adapter. What does "golden frames equal the native app's" mean?
- **Options:** (A) the golden frame is the reference rasterizer's (CPU, deterministic, `embedding` section 5.2) output of the native application's golden draw list; byte equality, no tolerance; the native GPU render is compared to the draw list's rasterization by the golden-image rules of `platforms/conformance.md` section 5, not by this file. (B) the golden frame is a screenshot of the native GPU render; equality with a stated per-channel tolerance and a stated count of differing pixels. (C) draw lists only; no frames.
- **Recommendation:** A. It gives byte equality that holds on every host class (AC-PLAT-041.2, 18 comparisons) with no invented tolerance, and keeps the frame path independent of any GPU. B needs a tolerance number that the specification has not fixed for the interface (conformance section 5 states tolerances for feature previews only), and would have to be set by the owner from measurements.
- **Spec text it fixes:** section 5.2 (the rasterizer's steps), section 10.2 (how equality is judged), AC-PLAT-041.2, AC-PLAT-046.3.

### Q13. The container layout of the draw list and the canvas stream — answered: as recommended (owner, 2026-12-12)

- **Question:** Is the byte container (magic, 8-aligned records, 48-byte header, `format_version`, `total_len`, texture-set and mesh records) the owner's choice, or should the draw list be the postcard encoding used elsewhere?
- **Options:** (A) a fixed-layout binary container with 8-byte alignment (the convention of `physics/encoding.md` section 1 for numbers, fixed offsets for hosts that read it by pointer arithmetic). (B) the canonical postcard encoding of Rust types (varints, no alignment). (C) the interface library's own in-memory types serialized with a derive.
- **Recommendation:** A. Pixel and vertex data must be handed to a GPU without a per-element decode, which varints (B) prevent; a fixed layout is also read in any language with no schema library. Commands, queries, events and errors stay in the canonical postcard encoding (section 1.1), so each kind of data uses the form that suits it.
- **Spec text it fixes:** sections 1.1, 4.2 and 6.2 (every offset), AC-PLAT-040.1, AC-PLAT-042.2.

## Readings taken (reversible, decided)

| # | Point | Reading | Source |
|---|---|---|---|
| R1 | Event delivery | Pull: a bounded queue (`limit.embed_events_max` = 1,024), polled with `eid_poll_event`; the only call into host code is `wake`, which only signals. A callback delivery would make re-entrancy a rule for every event. | embedding section 2.6, T4 |
| R2 | Platform UI effects | The library answers `Clipboard`, `PickFile` and `OpenExternal` with `err:platform.capability_unavailable` (handling `Refuse`); the host passes files by path through commands. A host callback for these would be a second call into host code. | embedding section 2.12; `platforms/errors.md` |
| R3 | Stream tuning | At most 16 rectangles per Delta (`limit.embed_rects_max`); a Full when merged rectangles cover at least half the canvas; 64 MiB queue bound per stream. The numbers are changed by editing the Limits table and the rows of `qry:embed.damage_plan`. | embedding sections 6.4, 11.2 |
| R4 | Mode 1 transport | Control over the MCP Streamable HTTP of the host on a loopback port (the generated command set); the canvas over a binary WebSocket on the same listener (`/v1/embed/canvas`), one stream message per frame. | embedding section 7.3; `mcp/hosting.md` |
| R5 | Mode 1 timeouts | A connection must present the token within 5 seconds; a child closes itself 10 seconds after losing its control connection. | embedding sections 7.2 and 7.4 |
| R6 | Input queue | At most 4,096 queued input events; the oldest `PointerMove` samples are dropped first. | embedding section 2.10 |
| R7 | One writer per project | A second editor or child on a project that is open returns `err:store.locked` (ADR-0102 single writer). | embedding section 8 |
| R8 | Frame has no GPU | The frame path is the CPU reference rasterizer; the library has no graphics dependency (`eidovra-embed`). | embedding sections 3 and 5 |
| R9 | The pinned engine release | `fixtures/embedding/godot-pin.json` carries the exact version of the first adapter's engine. **The value is left for the owner or WG-6767 to fill in when WG-6767 starts**, from the publisher's official download page, with the SHA-512 from the publisher's checksum file and the signature check where the publisher provides one. Nothing was downloaded by WG-6766. | annex section 3 |
| R10 | Fixture counts | 12 draw lists, 6 frames, 3 traces (24, 10 and 12 steps, 46 in all), 8 screenshot points. Changing a count edits the table of embedding section 10.2 and the criteria that cite it. | embedding section 10; REQ-PLAT-046 |
| R11 | The canvas the stream carries | The canonical flattened image of the active frame at 1:1; overlays, selection and onion skin are drawn by the interface. | embedding section 6.1 |
| R12 | Draw-list textures | Managed ids (top bit 0) are library-owned; user id `0x8000000000000001` is the canvas texture the host binds; no other user id in version 1. | embedding section 4.3 |
| R13 | Time | The host passes `unix_ms` (the `Timestamp` of `cmd:app.tick`) and `mono_us` (the pointer clock); the library reads no clock. | embedding section 2.9 |
| R14 | Requirement numbering | REQ-PLAT-037 to REQ-PLAT-052 and TEST-PLAT-057 to TEST-PLAT-072 (the next free numbers of PLAT); all 16 requirements are listed in WP-39 and the implementation counts are 49 requirements and 70 gate tests for WP-39, 2066 in all. | `implementation/work-packages-3.md` |
| R15 | Default profiles | `author`, `exporter` and `bridge` exclude `Read(embed)` and `Write(embed)`, so no agent profile reaches the embedding namespace (rule G13). | `security/capabilities.md` section 9 |
