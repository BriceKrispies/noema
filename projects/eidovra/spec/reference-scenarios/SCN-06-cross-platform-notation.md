# Reference scenarios: SCN-06 notation and fixed identifiers

This file is the notation of the step table of `SCN-06-cross-platform.md` and the fixed identifiers that its steps and expected results name. The step table and the expected result are in that file. The requirements, acceptance criteria and tests are in `SCN-06-cross-platform-2.md`.

Notation used in the step table:

- `ui:` is the element the actor operates. Where the scenario needs an element or command that no area defines, the row cites the nearest real identifier that the owner defines.
- `cmd:` and `qry:` give the canonical identifier and a concrete payload. The envelope (`CommandEnvelope`, contracts §4) carries `actor`, `replica`, `issued_at` and `mode`; `mode` is `Execute` for every row, and the envelope is not repeated per row. A query carries the actor in its `QueryEnvelope` (rulings R2.2).
- JSON form: every payload and expected result uses the form of `data-model/serialization.md` §6. A unit variant is a snake_case string (`"pencil"`, `"down"`, `"rgba"`, `"read_write"`, `"keep_ids"`). A variant with a payload is a one-key object keyed in snake_case (`{"native": {"token": ...}}`, `{"browser_handle": {"token": ...}}`, `{"cel": {...}}`, `{"rgba": {"r": 0, "g": 0, "b": 0, "a": 255}}`). `Seed` is written as its `u64` value (`"seed": 1`). Field names are the Rust field names.
- `T_SAVE` and `T_OPEN` are the `FileToken` values (a `u64`, `platforms/types.md` section 2) that the native adapter issues for the files that the save dialog of step 8 and the open dialog of step 21 return; the adapter keeps the token-to-path binding, and the harness reads each token from the `FilePickOutput` of the same step. `StoreLocation::Native` carries a token and never a path (`persistence/store-api.md`, INV-PLAT-005).
- Effects are named by their `eff:<Name>` identifier (contracts §5, one table row per `Effect` variant, added by ADR-0017, which resolves DEF-ARCH-R3-894). The payload type of each variant is the one named in its row.
- `err:` codes are those of the command or query definition in its owner's document. A failing command leaves the state unchanged (contracts §4).
- A row whose command is a query changes no state and has no effects.
- Completeness check of payloads (DEF-SCN-R11-640): a payload that is a value of an owner type, such as `ExportProfile`, `ExportSources`, each `ExportTarget` variant or a `GaitSpec`, names every field of that type as the owner defines it, with an empty list or a stated literal where the scenario has no content. A field is never omitted on the ground that its value is empty, because deserialization rejects missing fields (`data-model/serialization.md`). A reviewer compares each such payload field by field with the owner's type before accepting the row.
- Hashes are named in the expected result. `H_N` is the `Revision::root` content hash of the project at the named hop, read by `qry:revision.get`. `CH_N` is the `EncodeResult::bytes` content hash of the sprite encoded as PNG, read by `qry:sprite.encode`. `P_N` is the SHA-256 of an exported PNG file. `CK_N` is the `ContentHash` that `cmd:revision.checkpoint` returns (commands-history-revision-branch.md, `cmd:revision.checkpoint` Result). The hop hashes `state_hash` of the conformance set (ADR-1109) are the `expected.json` values of the log `c13-cross-host-move` (platforms/conformance.md §2.1).

Fixed identifiers of this scenario. The authored ids are allocated by the native host, which is `ReplicaId` 1 (contracts §6.2); the browser run allocates no authored id, because every authored entity of SCN-06 is created in steps 1 to 3 on the native host. An authored id is `ReplicaId` in bits 64 to 126 and the counter in bits 0 to 63, with bit 127 clear (identity.md §1.1). The text form of the value with `ReplicaId` 1 and counter `n` is the body of the table below; its first character is `0`, so it decodes to 128 bits (identity.md §2). A derived id (bit 127 set) is not allocated from a counter; it is the `RevisionId` that `revision_id_of` returns (revisions-branches.md §2), and the harness records it. A checkpoint is a `ContentHash`, not a prefixed id.

| Name | Identifier | Meaning |
|---|---|---|
| project | `prj_0000000000000G000000000001` | project "cross-platform-demo", authored, `ReplicaId` 1, counter 1 (step 1) |
| document | `doc_0000000000000G000000000002` | document "pixel-sheet", kind `sprite`, authored, `ReplicaId` 1, counter 2 (step 2) |
| main branch | `brn_0000000000000G000000000003` | the `main` branch of the document, authored, `ReplicaId` 1, counter 3 (step 2) |
| sprite | `spr_0000000000000G000000000004` | sprite "tile", 16 by 16 pixels, colour mode `rgba`, pixel ratio 1:1, authored, `ReplicaId` 1, counter 4 (step 3) |
| frame | `frm_0000000000000G000000000005` | the single frame of the sprite, authored, `ReplicaId` 1, counter 5 (receipt of step 3) |
| layer | `lay_0000000000000G000000000006` | the single image layer of the sprite, authored, `ReplicaId` 1, counter 6 (receipt of step 3) |
| native checkpoint | `CK_A` | the `ContentHash` returned for the checkpoint "native-v1" (step 6); not a prefixed id |
| native revision | `rev_5ZECMDDJ6W2TPSE4MPYY2M7YV2` | the derived `RevisionId` (bit 127 set) of the head after step 5, which the checkpoint names (step 6) |
| browser checkpoint | `CK_B` | the `ContentHash` returned for the checkpoint "browser-v1" (step 17) |
| browser revision | `RB` | the derived `RevisionId` (bit 127 set) of the head after step 16, recorded by the harness (step 17) |
