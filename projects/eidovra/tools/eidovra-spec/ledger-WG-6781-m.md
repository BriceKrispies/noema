# Ledger WG-6781-m: the four gaps under `$app.step` (command bytes, sprite references, set order, text-table variables)

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | `command.bytes(C)` | a block in `revisions-branches.md` §2.2 that binds the name to the derived `canon.encode.Command(C)`; no encoder is written | ADR-1172 E1; the prose of §2.2 already says "`command.bytes(C)` is the derived encoder of type `Command`" |
| 2 | The E1 dispatcher | the derived `canon.encode.Command` is the dispatcher: the varint of the namespace variant, then the derived encoder of that namespace's payload enum | serialization.md §2.5 enum rule; ADR-1172 ("the namespace payload enums are encoded by it") |
| 3 | Uninhabited payload enum (`ValidateCommand {}`) | its derived encoder is `unreachable("canon.uninhabited")` (a named failure), not the hole `tr.canon-empty-enum` | operations.md: the enum is uninhabited, so `Command::Validate` cannot be constructed and the encoder is never applied; mechanical-forms.md §2 `unreachable` |
| 4 | `f32.bits` | mapped to the kernel's `fToBits` at width `f32` (a `u32`); `canon.f32` is no longer a hole | the Noema kernel has `Prim.fToBits .f32` (`Noema/Core/Syntax.lean`, `NumFacts.lean`); answers ledger WG-6781-l Q1 |
| 5 | `char.scalar` | stays `tr.no-kernel-mapping` | no `char` field is in the specification, so nothing calls `canon.char` (ledger WG-6781-l Q2) |
| 6 | `hash(...)` in `document_object.body` | the term applied `hash` to a `Sprite` value, not to an `ObjectRef`: the logical `Document` holds `Sprite` values. The reference is now `sprite.object_hash(Sp)`, the hash of the kind-20 object | serialization.md §4.1 ("the content hash of that sprite's kind-20 object"); object-model.md S3 and S5. The `ObjectRef` accessor `hash` itself translates (it is used by `root.document_entry`) |
| 7 | Stored forms S5 to S7 | blocks `pixel_tile.hash`, `cel_buffer.body`, `cel_buffer.hash`, `stored_cel.content_bytes`, `stored_cel.bytes`, `stored_sprite.body`, `sprite.object_hash` in `object-model.md` §3 | object-model.md rows S5, S6, S7 and the structs `StoredSprite`, `StoredPixelBuffer`, `PixelTile`; serialization.md §2.5 rows and §4.2 `object.bytes` |
| 8 | Which buffers S5 replaces | only the buffer of a `CelContent::Image` cel; the `PixelBuffer` values of `Tileset::tiles` stay inline under the derived encoder | S5 says "every cel buffer" and kind 22 is `CelBuffer`; a tileset tile is not a cel buffer. Reversible reading; see Q3 |
| 9 | `PixelTile` body | `canon.bytes(canon.encode.Tile(T))`: the one `payload: Vec<u8>` field, the byte string of the canonical encoding of the RAS `Tile` | S7; serialization.md §2.5 (`canon.bytes` for a byte sequence) |
| 10 | `array.map` over the `pins` set in `project_root.bytes` | the block now maps over `set.elements(pins(R))`; the translator maps `set.elements` to `std.set.elements` (ascending key order) | object-model.md §3 ("ordered by hash"); serialization.md §2.5 (a set in ascending key order) |
| 11 | Other set operations | `set.union`, `set.inter`, `set.diff` map to the library's functions with `cmp(K)` | the Noema std has them; general, no Eidovra-specific name |
| 12 | Text-table variables | a text table is a function of its variables in first-occurrence order; `State` is `app_state`; a view-model variable takes the parameter type of the first typed definition it is passed to; otherwise `spec.view-model-variable-untyped:<V>` | mechanical-forms.md §4 ("the variables of a text table are the fields of the view model and the context variable `State`") |
| 13 | Text-table placeholders | still `tr.template-placeholder`; the binding of `{name}` to a value is prose in every table | mechanical-forms.md §4 names the view model but no table states its fields as terms; see Q4 |
| 14 | `ui:panel.palette_remap` reached from `$app.init`/`$app.step` | a false reach: the id is a string literal in the workspace preset (`ui.add_tab(..., "ui:panel.palette_remap")`), not a call. The reach script used for this ledger ignores string literals | the emitted `.nl`: no `ref(ui:panel.palette_remap)` anywhere |

## Questions for the coordinator

Q1. **`project_root.empty_scope`** (ledger WG-6781-k1 Q2, now reached from `$app.step` through `project.baseline`). The pre-root of a new
project names a scope, but no bytes are stated for an absent `Project` object. Saved format, so not decided here. Options: (a) the hash
of a `Project` with empty name and libraries (invented); (b) `scope: Option<ObjectRef<Project>>`, `None` for the empty root (changes
the `ProjectRoot` shape and its bytes); (c) the pre-root of `project.new` is the all-zero `ContentHash` (no root object at all),
stated as the hash of "the empty state" of revisions-branches §5. Recommendation: (c) if the owner accepts a sentinel pre-root
(it leaves `ProjectRoot` unchanged and no object is invented); else (b).

Q2. **`document.named_assets` and `asset_locator.holder`** (ledger WG-6781-k1 Q5), now reached through `document_object.outgoing`.
The walk of rows R17, R21, R33, R35 over a document and the locator of project-document.md §1.3 are stated in prose and Rust signatures,
not as blocks. They restate stated rules (reversible), so they can be written as blocks like the others.

Q3. **Tileset tile buffers in the stored sprite** (row 8). Literal reading of S5 keeps them inline. Confirm, or state that kind 22 also
holds tileset tiles.

Q4. **Placeholders of text tables** (row 13). Eleven text tables hold on `tr.template-placeholder`, among them the five status-bar
tables. None is called by `$app.view` (the view writes its own `ui.statusbar.*_text` blocks). A binding form is needed to translate
them, e.g. a `Binds` line under each table (`{index} = Index`, `{count} = pixels(Usage)`). This is a change to the mechanical forms.

## Holes that remain

Reach (string literals ignored): `$app.init` reached 55 holding 0; `$app.view` reached 407 holding 0; `$app.step` reached 2417 holding 4:
- `$document_object.outgoing`: `spec.unknown-function:document.named_assets` (Q2; behind it `$document_object.outgoing_add`,
  `spec.unknown-function:asset_locator.holder`).
- `$project_root.empty`: `spec.unknown-name:project_root.empty_scope` (Q1).
- `$override.fill_limit_hit`, `$override.stroke_limit_hit`: the tile-count rules of WG-6794, left as holes because the
  specification does not state them.

Before this work (`master` at c12a1ff, same reach script): `$app.step` reached 1825 holding 6. Total holes 8697 before, 8691 after.

## Decisions applied (2026-12-12)

| Row | Point | Choice | Basis |
|---|---|---|---|
| 15 | Q1, pre-root of `project.new` | the all-zero `ContentHash`; `project_root.empty` removed, `project_root.empty_hash(P)` is 32 zero bytes | owner decision, ADR-1175 |
| 16 | Q2, `document.named_assets`, `document.named_scenes` | the walk of R17 (placements of kind `Asset`), R33 (scatter members of kind `Asset`), R35 (override `content` of kind `Asset`) over every scene, and R21 (`sources.assets`, `sources.scenes`) over every export profile of the document | data-model/references.md rows R17, R21, R33, R35; serialization.md §4.1 |
| 17 | Q2, `asset_locator.holder`, `asset_locator.scene_holder` | the one document of the project whose `assets` (`scenes`) has the key; none is `unreachable("reference.dangling-checked")` | project-document.md §1.3 (`locate`, unique by INV-DATA-024); every row refuses a dangling reference |
| 18 | `outgoing` over scenes | `document_object.outgoing` folds the scenes too, with `outgoing_scene_add` | serialization.md §4.1 and DEF-DATA-R7-120: the outgoing set names scenes too |
| 19 | WG-6794 tile terms | `override.stroke_tiles_exceed` and `override.fill_tiles_exceed`: `false` for a cel target, `unreachable("draw.slice.override-target")` for an `Override` target, the deferral of `target.layer`/`target.frame` | coordinator decision 2026-12-12; the rule is `MAX_PIXEL_TILES_PER_EDIT` of editor/non-destructive/model.md when the override slice is built |
| 20 | Q3 | confirmed: S5 replaces cel buffers only | owner, 2026-12-12 |

After these: `$app.init` reached 55 holding 0, `$app.step` reached 2442 holding 0, `$app.view` reached 407 holding 0. Total holes 8686.

## Found running the trace (WG-6811)

| # | Question | Taken | Why |
|---|---|---|---|
| 21 | The New sprite form named "the first open project in id order" in prose, but its formula used only `ws.pixel_edit.active_project`. | `app.sprite_project` adds that fallback; `ws.pixel_edit.active_project` is unchanged. | Prose and formula now agree; other callers keep their meaning. |
| 22 | After the form's `cmd:sprite.create`, `active[D]` kept the empty entry that `cmd:document.activate` recorded before the sprite existed, so no panel showed the sprite. | The form writes `ActiveSelection(sprite, layer, frame)` of `sprite.created_receipt` with `active.put` after the command; `cmd:sprite.create` itself is unchanged. | Reversible, UI flow only; the form is the user's action (writes to `active` are the user's, ADR-1163 item 4). |
| 23 | The canvas gesture sent every sample (press, moves, release) for Line and Rectangle, which `stroke.vertices_bad` refuses (exactly 2 vertices), so the shape tools logged `draw.invalid_settings` and drew nothing. | `app.canvas_vertices` keeps the press and release samples for the five two-vertex shape tools; other tools keep every sample. | Reversible, UI flow only; `cmd:draw.stroke` is unchanged. |
| 24 | `\+` binds looser than `and` and `or` (mechanical-forms grammar), so `stroke.rotation_bad`'s `\+ (rotation == 0.0) and (\+ shape)` read as `\+ (A and B)`: every rotation-0 Rectangle was refused with `draw.invalid_settings`. 27 other definitions had the same shape; the existing negation lint only ran on formal and test blocks. | Each flagged negation is parenthesised as `(\+ A) op B`, the reading its guard means (42 sites in 18 files; wraps before `->` and `;` change nothing). The lint now runs on every noema block (specval error) and the translator refuses such a block (`spec.bare-negation`). | Reversible; no definition's intended meaning changes, only the parse now matches it. |
