# Ledger WG-6781-g: encoders, hashes and initial values under cmd:project.new and cmd:document.create

Agent g. Roots: `cmd:project.new`, `cmd:document.create`. Work: the canonical encoders and BLAKE3 content hashes as blocks beside the
prose that states them, `art_direction.initial`, the `DocumentView` field defaults, and the sprite replica typing check.

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Object bytes | `object.bytes(Kind, Body)` is the header followed by the canonical body with no length prefix; `ContentHash` is `hash_object` (BLAKE3 of those bytes, plain hash) | `data-model/serialization.md` §4 (`postcard(header) \|\| postcard(value)`), `persistence/object-model.md` §4 |
| 2 | `RevisionId` construction | `Lo` is the little-endian value of bytes 0 to 7 of the hash, `Hi` the little-endian value of bytes 8 to 15 taken modulo 2^63 with bit 63 then set | `data-model/identity.md` §3.1 steps 5 and 6; `persistence/revisions-branches.md` §2 (ADR-0861) |
| 3 | Tuples and pairs | a tuple is its members in order with no count, as a struct is; `cels` of `AffectedRefs` is a list of `(Id<Layer>, u32)` pairs | `serialization.md` §2 struct row; §2 `OrdMap` row (`(K, V)` pairs) |
| 4 | Schema written | every object is written with `CURRENT_SCHEMA` (major 1, minor 0); this is the smallest `(major, minor)` for every value of this build, because no variant is appended after 1.0 and no major 0 rules exist in the spec | `data-model/identity.md` §5; `serialization.md` §5 (writer minimality, AC-DATA-026.2) |
| 5 | `Timestamp` bytes | zigzag varint: the range `0..=MAX_MS` makes it the varint of `2 * ms`; the negative branch is written only so the function is total | `serialization.md` §2 `i64 (Timestamp)` row; `identity.md` §5 `MIN_MS` |
| 6 | `Id<T>` bytes | 16 bytes: `Hi` as 8 big-endian bytes, then `Lo` as 8 big-endian bytes; `T` is erased | `serialization.md` §2 `Id<T>` row; `mechanical-forms.md` §8 image `Id(Hi, Lo)` |
| 7 | Map and set bytes | count varint, then entries in key order; a map entry is the key bytes then the value bytes; a set element is its bytes | `serialization.md` §2 `OrdMap` and `OrdSet` rows; `mechanical-forms.md` §8 (arrays of pairs and of keys, ascending) |
| 8 | `ProjectRoot` body | the six fields in the struct order: id, scope (32 bytes), documents, branches, id_counters, pins (each pin is 32 bytes) | `persistence/object-model.md` §3 struct; `serialization.md` §4.1 (`ObjectRef` encodes its 32 hash bytes) |
| 9 | `art_direction.schema_version` | the table value `1` is read as `SchemaVersion(1, 0)` (= `CURRENT_SCHEMA`), because the field has type `SchemaVersion` | `rendering/art-direction/model.md` `ArtDirection`; `preset.md` scalar table |
| 10 | `DitherPattern.allowed_families` order | written in the declaration order of `MaterialFamily` (Foliage, Wood, Stone, Earth, Fur, Scale, Skin, Fabric), not in the table order | `pixel-rules.md` `DitherPattern` comment ("in declaration order of MaterialFamily"); the table lists a set |
| 11 | `OutlineColour::RampStep` | `RampStep(0)` positionally for `offset: 0` | `pixel-rules.md` `OutlineColour`; `preset.md` `outline.colour` |
| 12 | Palette of the preset | 50 entries in index order, `PaletteEntry(Rgba8(R, G, B, 255), None())`, hex literals as written in the table | `preset.md` palette table; `raster/palette.md` `Palette`, `PaletteEntry` |
| 13 | Ramp steps | ramp `r` has the steps `PaletteIndex(5r)` to `PaletteIndex(5r + 4)`, darkest first | `preset.md` palette section ("Ramp `r` ... occupies indices `5r` to `5r + 4`") |
| 14 | `ramps` and `family_ramps` maps | built by insertion; the map value is canonical whatever the insertion order; `family_ramps` has one entry per family from the family defaults list | `preset.md` family defaults; `model.md` `ArtDirection` comment (one entry per family) |
| 15 | `OnionSettings` default | `OnionSettings(false, 1, 0, 128, Normal(), Some(red), Some(blue), WholeSprite())` | `editor/pixel-editor/timeline/onion-skin.md` §1.1 "Defaults" line |
| 16 | `SpritePlayback` default | `SpritePlayback(S, Whole(), false, Paused(), Timestamp(0), 0)` with `S` as the argument, the rest as the owner's default line | `editor/pixel-editor/timeline/playback.md` §2 default line |
| 17 | `TileEditMode` default | `DrawPixels()`, the first variant; no default is stated in the text | `editor/pixel-editor/tilemaps/tilesets.md` §4.1 and `tilemap-edit.md` §2 state none; reading taken, owner to confirm (Question 8) |
| 18 | `TilesetEditMode` default | `Auto()` | `tilesets.md` §4.2 "Auto (default)" |
| 19 | `PreviewState` default | `PreviewState(false)`; the preview never shows onion skin | `playback.md` §4 (`show_onion` false in the type and in §10.2) |
| 20 | `BranchDef` encoding | six fields in declaration order: name (its text), project, document option, owner option, base option, created_at | `persistence/revisions-branches.md` §4 `BranchDef` struct |
| 21 | Revision encoding | the sixteen fields in declaration order; `label` and `message` are the `String` row; `undoable` is the `bool` row | `persistence/revisions-branches.md` §2 `Revision` struct; `serialization.md` §2 |
| 22 | `EntityKey` encoding | `ProjectScope` is variant 0, `Document(D)` is variant 1 then the id | `revisions-branches.md` §2 `EntityKey`; `serialization.md` §3 (variant index) |
| 23 | `RevisionKind` encoding | variant index in declaration order: Edit 0, Transaction 1, Baseline 2, Registry 3, Merge 4, Revert 5 | `revisions-branches.md` §2 `RevisionKind` |
| 24 | Sprite replica typing (item 5) | nothing to change: `sprite.ids_exhausted`, `sprite.created_ids` and `sprite.created_state` already take `replica_id` in `editor/pixel-editor/structure/sprite.md` (lines 95, 99, 183) and use `replica_id.value` through `alloc` | `data-model/identity.md` block `alloc`; `sprite.md` |
| 25 | Scratch location and Create request | not defined here (Questions 5 and 6) | `persistence/layouts.md` §3.4; `persistence/store-api.md` §2 |
| 26 | `history_append` | not defined, as instructed | task brief (waits on an owner decision) |
| 27 | Text in `CommandRecord` | `command.bytes` is not defined here (Question 1); `CommandRecord` is a `Vec<u8>` and its encoder is `command_record.bytes` | `revisions-branches.md` §2.2 |

## Questions for the coordinator

1. **`command.bytes` (the canonical encoding of the top-level `Command`).** `revisions-branches.md` §2.2 says `CommandRecord.bytes` is the
   canonical encoding of the top-level `Command` as submitted, which is the sum of every namespace's payload enum. No prose gives those
   encodings, so the gap cannot be closed from the text. `commands-project-document.md` (`project.baseline`, `document.baseline`) calls
   `command.bytes(Env)` with the envelope, not the command, which disagrees with §2.2. Options: (a) per-namespace command encoders written beside
   each command table, plus one `command.bytes` that dispatches on the envelope's command (recommended; large, one owner per namespace);
   (b) store the envelope's bytes instead (changes the saved format and the replay input; hard to reverse). Left as a hole.
2. **`ObjectRef<T>` is not translatable.** `persistence/object-model.md` §3 gives `pub hash: ContentHash` plus `PhantomData<fn() -> T>`. The
   translator reports `lang.no-function-or-trait-object-in-data` for `ObjectRef`, so `ProjectRoot`, `StoredDocument` and every definition that
   takes an `ObjectRef` hold, including the new `root.*` and `project_root.*` blocks. `serialization.md` §4.1 already states that its bytes are
   the 32 bytes of its `ContentHash` and the parameter adds no bytes. Recommendation: the kernel image of `ObjectRef<T>` is `ContentHash`
   (owner PER with DATA), so the type is a newtype with no phantom field. Hard to reverse only in the sense of a public type shape; left open.
3. **`project_scope.hash` (the `Project` scope encoding).** The `Project` body (`serialization.md` §4.1) holds `libraries` (six maps of
   `LibraryPalette`, `Material`, `Brush`, `Generator`, `ColorRamp`, `Pattern`), `art_direction` (now defined above) and `export_profiles`
   (`ExportProfile`, `export/compile-pipeline.md`). Those element encodings belong to RAS, ART, ASE, SYN and EXP and are not written in
   their prose. Options: one encoder task per owner, then the `Project` encoder (recommended). Left as a hole; it holds both roots.
4. **`document_object.hash` (the kind-3 `Document` body).** Every `Document` field must be encoded: assets with their nodes and components,
   sprite references, generators, scenes, clips, render bindings, overrides, conflicts, the art direction option, export profiles and metadata.
   The same per-owner split as Question 3. Left as a hole; it holds `document.created_state` through `document.object_hash`.
5. **`store_location.scratch` (where an unsaved project's scratch store lives).** `layouts.md` §3.4 says the native scratch is
   `<platform temporary directory>/eidovra-scratch/<project-text>.eidovra` and the browser scratch is `eidovra/drafts/<project-text>.eidovra`.
   `StoreLocation` (`store-api.md` §2) has no variant for a scratch store: `Native` needs an adapter-issued `FileToken` the core cannot name,
   and `Opfs { name }` does not say `drafts/`. Options: (a) add `StoreLocation::Scratch { project }` that the boundary resolves to the
   platform path or the draft file (recommended; public enum change); (b) the boundary issues a `Native` token when `project.new` runs (a
   boundary input, not in the table). Left as a hole.
6. **`store_request.create` (the Create request of `project.new` and `document.create`).** The decision-table rows write
   `Store(create(project.scratch_location(...)))` with the location only, but `StoreRequest::Create` needs `layout`, `project`, `created_at`,
   `initial` (the `Object` records of the root, the scope, the baseline revision, the `project` head `RefUpdate` and the `Save` checkpoint)
   and `purpose` (`Append { project, revision: Some(...) }`). The text gives the purpose and the records; the layout reading is `Pack`
   (`layouts.md` §3.4 names a `.eidovra` pack). Options: (a) change the table cell to pass the state and envelope to `create` (a cell
   change, owner PER); (b) keep the location-only call and leave the constructor a hole (current). Left as a hole.
7. **`document_view.initial()` and the `SpritePlayback.sprite` default.** `commands-project-document.md` `document.created_state` calls
   `document_view.initial()` with no argument. The `SpritePlayback` default names "the document's first sprite" (`playback.md` §2), but a new
   document has no sprite and the field has type `Id<Sprite>`, not an option. The other four defaults are written (`onion_settings.default`,
   `preview_state.default`, `tile_edit_mode.default`, `tileset_edit_mode.default`, `sprite_playback.initial(S)`). Options: (a) make the field
   `Option<Id<Sprite>>`, `None` until the first `cmd:frame.play` (the text already says the field is "set by the first `cmd:frame.play`";
   recommended; owner ASE with ARCH); (b) a placeholder sprite id (rejected: it is invented). Left as a hole.
8. **`TileEditMode` default.** No text states it; the reading taken is `DrawPixels` (row 17). Owner ASE to confirm.
9. **`project_root.hash(project(State))` takes the wrong argument.** The registry projection of `ProjectRoot` is per project, but
   `ProjectState` holds every project and the id counters globally (`data-model/project-document.md` §1), and `pins` is not a field of
   `ProjectState`. Document hashes need `document_object.hash` (Question 4). Owner PER to state the projection function (which project, and
   where the pins are read from). Left as a hole.
10. **`CURRENT_SCHEMA` for every object (row 4).** Writer minimality (AC-DATA-026.2) makes the header the smallest version whose rules contain
    the variants used; the text has only the 1.0 rules, so this is 1.0 for every value. Owner DATA to confirm when a variant is appended.
11. **`history_append`.** Not defined, as instructed. The `Store(history_append(D))` rows of `document.create` and `sprite.create` still hold on
    `store_request.append_history` (no state argument; `history_append(D)` shorthand). Owner decision pending (ledger WG-6739 and the repo
    question list).

## Holes that remain

Reach over the two roots after this work (translation of this worktree; before this work `cmd:project.new` reached 20 holding 3 and
`cmd:document.create` reached 26 holding 2 with `revision.object_hash` among the unknowns):

- `cmd:project.new`: reached 83, holding 3.
  - `$create`: `store_request.create` (Question 6).
  - `$project.scratch_location`: `store_location.scratch` (Question 5).
  - `$project.baseline`: `project_root.hash` (Question 9). Its body also calls `command.bytes` (Question 1), and `project.scope_hash` calls
    `project_scope.hash` (Question 3); reach reports only the first unknown per definition.
- `cmd:document.create`: reached 26, holding 2.
  - `$document.created_state`: `document_view.initial` (Question 7). Its body also calls `document.baseline`, which calls `project_root.hash`
    (Question 9) and `command.bytes` (Question 1), and `document.object_hash`, which calls `document_object.hash` (Question 4).
  - `$history_append`: `store_request.append_history` (Question 11; not defined, as instructed).
- Holes inside the new definitions (allowed, they follow from the unknowns above): `$root.document_entry`, `$root.pin_bytes`,
  `$project_root.bytes` and `$project_root.object_hash` hold `lang.no-function-or-trait-object-in-data` through `ObjectRef` (Question 2).
- Closed by this work: `revision.object_hash`, `revision.id_of`, `revision.bytes` and its parts, `affected_refs.bytes`, `branch_def.bytes`,
  `canon.*` and `object.*`, `hash_object`, `art_direction.initial` and its `art_preset.*` helpers, the four `DocumentView` default blocks.
- `sprite.created_state`, `sprite.created_ids`, `sprite.ids_exhausted`: no longer hold (row 24).
