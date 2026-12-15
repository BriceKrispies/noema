# Sprite commands: create, delete, duplicate, canvas, properties, validation

Owner: PXL (part C). Defines `cmd:sprite.*` and `qry:sprite.*` for the sprite as a whole. The sprite value is
`types.md` §3. A sprite lives in one document (`type:Document`, DATA); creating and deleting sprites change the
document's `sprites` map and nothing else.

Sources: the pixel editor New Sprite and canvas-size behaviour is described in the documentation's File and Sprite
pages (`https://www.pixel-editor.org/docs/`); the canvas anchor options and pixel ratio are not described on the pages read
on 2026-12-07 and are decided here (ADR-0457 for the structure, the anchor rule below is a decision).

## 1. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.sprite_dim_max` | `65535` | pixels | `REQ-PXL-498` |
| `limit.sprite_area_max` | `16777216` | pixels | `REQ-PXL-498` |
| `limit.sprite_name_max` | `128` | bytes | `REQ-PXL-404` |
| `limit.pixel_ratio_min` | `1` | none | `REQ-PXL-404` |
| `limit.authored_pixels_max` | `67108864` | pixels | `REQ-PXL-499` |

### cmd:sprite.create — Create a sprite in a document

- **Satisfies:** REQ-PXL-400, REQ-PXL-401, REQ-PXL-404, REQ-PXL-497, REQ-PXL-498, REQ-PXL-499
- **Gating:** REQ-PXL-400, REQ-PXL-401, REQ-PXL-404, REQ-PXL-422, REQ-PXL-497, REQ-PXL-498, REQ-PXL-499, REQ-PXL-510, REQ-RAS-020
- **Effects:** none
- **Limits:** limit.sprite_dim_max, limit.sprite_area_max, limit.sprite_name_max, limit.pixel_ratio_min, limit.id_counter_max
- **Generator:** gen.SpriteCreate
- **Payload:** `SpriteCreate { document: Id<Document>, name: SpriteName, size: SpriteSize, colour_mode: ColorMode, pixel_ratio: PixelRatio, background: Option<PixelValue> }`. `ColorMode` and `PixelValue` are RAS's; the variant of a `Some` background equals the mode of `colour_mode` (ADR-0453).
- **Result:** `SpriteReceipt { sprite: Id<Sprite>, frame: Some(first frame), layer: Some(first layer) }` (type §3).
- **Errors:** err:document.not_found, err:sprite.invalid_size, err:sprite.invalid_name, err:sprite.invalid_pixel_ratio, err:draw.color_mode_mismatch, err:validate.id_exhausted
- **Undo:** Undoable as one entry: removes the sprite.
- **Surfaces:** UI: `ui:menu.file.new_sprite` (New sprite dialog); MCP `sprite_create`; CLI `eidovra sprite create`.

**Semantics.** The new sprite has one frame of 100 milliseconds and one layer. When `background` is `Some(c)`, the layer is the
background layer (`layers.md` §3) with `background_colour = Some(c)` and an opaque background cel of the canvas size filled with `c`. The colour `c` is a `PixelValue` of the
colour mode: the boundary converts a session colour to the mode, and the core refuses any other variant with `err:draw.color_mode_mismatch` (ADR-0453). The canvas-sized cel is always within
the cel limit, because the sprite area limit equals the cel area limit (REQ-PXL-498). Otherwise the layer is a transparent image layer named `Layer 1`
with one cel at the frame: an image cel of the canvas size at position (0, 0) whose pixels all hold the colour mode's empty value, so its buffer stores no
tile (`raster/pixel-buffer.md` §7), as a new transparent sprite in pixel editor has one cel at (Layer 1, frame 1) (ADR-1648). Either way the sprite has exactly one cel. The palette is the RAS default palette for the colour mode (`raster/palette.md`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `width(Size) < 1 or width(Size) > limit.sprite_dim_max or height(Size) < 1 or height(Size) > limit.sprite_dim_max or width(Size) * height(Size) > limit.sprite_area_max` | `err:sprite.invalid_size` | `AC-PXL-498.1` |
| 3 | `str.byte_len(sprite.name_text(Name)) < 1 or str.byte_len(sprite.name_text(Name)) > limit.sprite_name_max or sprite.name_has_control(sprite.name_text(Name), 0)` | `err:sprite.invalid_name` | `REQ-PXL-404` |
| 4 | `x(PixelRatio) < limit.pixel_ratio_min or y(PixelRatio) < limit.pixel_ratio_min` | `err:sprite.invalid_pixel_ratio` | `REQ-PXL-404` |
| 5 | `sprite.background_mismatch(ColourMode, Background)` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 6 | `sprite.ids_exhausted(State, Replica, Background)` | `err:validate.id_exhausted` | `REQ-PXL-401`, `ADR-0201` |
| 7 | `true` | `ok(sprite.created_state(State, Replica, Document, Name, Size, ColourMode, PixelRatio, Background), sprite.created_receipt(State, Replica, Background), [])` | `REQ-PXL-497`, `REQ-PXL-401` |

The payload fields are the variables `Document`, `Name`, `Size`, `ColourMode`, `PixelRatio` and `Background`; `State` is the application state before the
command and `Replica` the replica of the command envelope. The rows are tested in order, which is the order of the `Errors` field, so when several checks fail the first row decides.
Every check runs before the first id is allocated, so a refused command allocates nothing (`pure-functions.md` section 1). `err:sprite.pixel_budget_exceeded` is not an outcome of
this command: a created sprite holds one cel of at most `limit.sprite_area_max` pixels, which is below `limit.authored_pixels_max`, so REQ-PXL-499 is never at risk here and binds the commands that add pixels.
The ids of a created sprite are allocated by `alloc_authored` from the counter of `Replica` in the order sprite, frame, layer and cel; the cel id is taken with and without a background (ADR-1648). `alloc.sequence(P, Replica, N)` is the array of the `N`
ids `Id::authored(Replica, next + k)` for `k` in `0..N` where `next` is the counter of `Replica` (an absent counter is 0), and `alloc.advance(S, Replica, N)` sets that counter to `next + N` (`data-model/identity.md` section 4.1, ADR-0152).

**Order of allocated ids.** Every command that allocates several ids takes them in one walk of its sources, in this fixed order: the sprite; the frames in `frame_order`; the layers depth-first, each group followed by its members in their list order; the cels by frame in `frame_order` and, within a frame, by layer in the walk order of the layers; then, for `cmd:cel.link`, the targets in payload order. The walk of `cmd:sprite.duplicate` continues after the cels with the tilesets, tilemaps, tags, slices and guides, each kind in the iteration order of its list or map in the sprite (a map in ascending id order). Each new entity takes the next id of the walk, so one command on one state yields the same ids and the resulting states compare byte for byte. The walk of `cmd:sprite.create` is sprite, frame, layer and then cel, as stated above.

**Id exhaustion.** `id.exhausted(State, Replica, N)` holds when `map.get_or(id_counters(project(State)), Replica, 0) + N - 1 >= limit.id_counter_max`, that is, when the `N` ids a command needs cannot all be allocated below the counter limit. Every command that allocates ids lists `err:validate.id_exhausted` and has a row for this check, placed before its first allocation (`data-model/identity.md` section 4.1); the row's `N` is the number of ids the command allocates.

```noema sprite.create
def sprite.id_count :: option(pixel_value) -> u64.
sprite.id_count(_) := 4.

def sprite.name_has_control :: str -> u64 -> bool.
sprite.name_has_control(S, I) :=
    (   I >= str.byte_len(S) -> false
    ;   C is str.byte_at(S, I),
        (   C =< 31 or C == 127 -> true
        ;   sprite.name_has_control(S, I + 1) ) ).

def pixel_value.in_mode :: color_mode -> pixel_value -> bool.
pixel_value.in_mode(Mode, V) :=
    case(Mode,
         [ Rgba() => case(V, [Rgba(_) => true, _ => false])
         , Grayscale() => case(V, [Gray(_) => true, _ => false])
         , Indexed(_) => case(V, [Indexed(_) => true, _ => false]) ]).

def sprite.background_mismatch :: color_mode -> option(pixel_value) -> bool.
sprite.background_mismatch(_, None()) := false.
sprite.background_mismatch(Mode, Some(V)) := \+ pixel_value.in_mode(Mode, V).

def id.exhausted :: app_state -> replica_id -> u64 -> bool.
id.exhausted(State, Replica, N) :=
    alloc.counter(project(State), Replica) + N - 1 >= limit.id_counter_max.

def sprite.name_text :: sprite_name -> str.
sprite.name_text(SpriteName(N)) := N.

def sprite.ids_exhausted :: app_state -> replica_id -> option(pixel_value) -> bool.
sprite.ids_exhausted(State, Replica, Background) :=
    id.exhausted(State, Replica, sprite.id_count(Background)).

def sprite.created_ids :: app_state -> replica_id -> option(pixel_value) -> array(id(any)).
sprite.created_ids(State, Replica, Background) :=
    alloc.sequence(project(State), Replica, sprite.id_count(Background)).

def sprite.layer_for :: id(layer) -> option(pixel_value) -> layer.
sprite.layer_for(L, None()) :=
    Layer(L, LayerName("Layer 1"), Image(), LayerFlags(true, false, false, false, false, false, false, false, false),
          255, Normal(), None(), [], user_data.empty()).
sprite.layer_for(L, Some(V)) :=
    Layer(L, LayerName("Background"), Image(), LayerFlags(true, false, false, true, false, false, false, false, false),
          255, Normal(), Some(V), [], user_data.empty()).

def sprite.background_cel :: id(cel) -> id(layer) -> id(frame) -> color_mode -> sprite_size -> pixel_value -> cel.
sprite.background_cel(C, L, F, Mode, Size, V) :=
    Cel(C, L, F, Image(pixel_buffer.filled(Mode, Size, V)), Position(0, 0), 255, 0, user_data.empty()).

def sprite.created_cels :: array(id(any)) -> id(frame) -> id(layer) -> color_mode -> sprite_size -> option(pixel_value) -> map(id(cel), cel).
sprite.created_cels(Ids, F, L, Mode, Size, None()) :=
    C is array.at(Ids, 3),
    map.singleton(C, sprite.background_cel(C, L, F, Mode, Size, color_mode.empty_value(Mode))).
sprite.created_cels(Ids, F, L, Mode, Size, Some(V)) :=
    C is array.at(Ids, 3),
    map.singleton(C, sprite.background_cel(C, L, F, Mode, Size, V)).

def sprite.created_sprite :: array(id(any)) -> sprite_name -> sprite_size -> color_mode -> pixel_ratio -> option(pixel_value) -> sprite.
sprite.created_sprite(Ids, Name, Size, Mode, Ratio, Background) :=
    S is array.at(Ids, 0),
    F is array.at(Ids, 1),
    L is array.at(Ids, 2),
    Sprite(S, Name, Size, Mode, Ratio, palette.default(Mode),
           map.singleton(F, Frame(F, 100, user_data.empty())), [F],
           map.singleton(L, sprite.layer_for(L, Background)), [L],
           sprite.created_cels(Ids, F, L, Mode, Size, Background),
           map.empty(), map.empty(), map.empty(), map.empty(),
           grid.default(), map.empty(), user_data.empty(), MaskState(None(), None(), map.empty()), map.empty(), None(), array.empty(), None(), map.empty(), map.empty(), map.empty(), map.empty()).

def sprite.written :: app_state -> id(document) -> sprite -> app_state.
sprite.written(State, Document, S) :=
    with_sprites(State, Document, map.insert(sprites(document_of(State, Document)), id(S), S)).

def sprite.with_sprite :: app_state -> id(document) -> sprite -> app_state.
sprite.with_sprite(State, Document, S) :=
    app_state.with_derived(sprite.written(State, Document, S), composite.mark_all(derived(State), Document, id(S))).

def sprite.with_sprite_in :: app_state -> id(document) -> sprite -> raster_rect -> app_state.
sprite.with_sprite_in(State, Document, S, R) :=
    app_state.with_derived(sprite.written(State, Document, S), composite.mark(derived(State), Document, id(S), R)).

def sprite.with_cel_written :: app_state -> id(document) -> sprite -> id(cel) -> app_state.
sprite.with_cel_written(State, Document, S, C) :=
    S0 is sprite_of(State, Document, id(S)),
    ( composite.cel_linked(S0, C) or composite.cel_linked(S, C)
      -> sprite.with_sprite(State, Document, S)
      ; sprite.with_sprite_in(State, Document, S, composite.rect_union(composite.cel_rect(S0, C), composite.cel_rect(S, C))) ).

def sprite.vacant :: id(sprite) -> sprite.
sprite.vacant(Sp) :=
    Sprite(Sp, SpriteName(""), SpriteSize(0, 0), Rgba(), PixelRatio(1, 1), palette.default(Rgba()),
           map.empty(), [], map.empty(), [], map.empty(),
           map.empty(), map.empty(), map.empty(), map.empty(),
           grid.default(), map.empty(), user_data.empty(), MaskState(None(), None(), map.empty()), map.empty(), None(), array.empty(), None(),
           map.empty(), map.empty(), map.empty(), map.empty()).

def sprite_of :: app_state -> id(document) -> id(sprite) -> sprite.
sprite_of(S, D, Sp) :=
    case(sprite.lookup(S, D, Sp), [ Some(X) => X, None() => sprite.vacant(Sp) ]).

```

The lookup of a sprite by its id alone (the sprite argument of `cmd:color.set_foreground` names no document) searches the documents of
every project of the state, in the order of the ordered maps (`pure-functions.md` section 1 states the same rule). Sprite ids are unique in a state,
so the first match is the match. The search is derived from the `entity sprite` clause (`data-model/project-document.md` section 2.1,
`unique(root)`): `sprite.find(State, Sprite)` is the first holder in key order of projects, then of documents, and `sprite.known(State,
Sprite)` holds when there is one. `sprite.exists(State, Document, Sprite)` is the derived member that takes the document too.

```noema sprite.setters
def sprite.with_layers :: sprite -> map(id(layer), layer) -> sprite.
sprite.with_layers(S, V) := Sprite(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S), palette(S), frames(S), frame_order(S), V, root_layers(S), cels(S), tilemaps(S), tilesets(S), tags(S), slices(S), grid(S), guides(S), user_data(S), mask(S), fx(S), hardware(S), cycles(S), palette_policy(S), material_groups(S), bake_links(S), directional_sets(S), render_references(S)).

def sprite.with_root_layers :: sprite -> array(id(layer)) -> sprite.
sprite.with_root_layers(S, V) := Sprite(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S), palette(S), frames(S), frame_order(S), layers(S), V, cels(S), tilemaps(S), tilesets(S), tags(S), slices(S), grid(S), guides(S), user_data(S), mask(S), fx(S), hardware(S), cycles(S), palette_policy(S), material_groups(S), bake_links(S), directional_sets(S), render_references(S)).

def sprite.with_cels :: sprite -> map(id(cel), cel) -> sprite.
sprite.with_cels(S, V) := Sprite(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S), palette(S), frames(S), frame_order(S), layers(S), root_layers(S), V, tilemaps(S), tilesets(S), tags(S), slices(S), grid(S), guides(S), user_data(S), mask(S), fx(S), hardware(S), cycles(S), palette_policy(S), material_groups(S), bake_links(S), directional_sets(S), render_references(S)).

def with_sprites :: app_state -> id(document) -> map(id(sprite), sprite) -> app_state.
with_sprites(State, Document, Sprites) :=
    app_state.with_document(State, Document, document.with_sprites(document_of(State, Document), Sprites)).

def document.with_sprites :: document -> map(id(sprite), sprite) -> document.
document.with_sprites(D, Value) :=
    Document(id(D), kind(D), assets(D), Value, generators(D), scenes(D), clips(D), render_bindings(D), overrides(D), conflicts(D), art_direction(D), export_profiles(D), metadata(D), timelapses(D), catalog(D), asset_lineages(D), external_links(D), tile_kits(D)).

def sprite.created_state :: app_state -> replica_id -> id(document) -> sprite_name -> sprite_size -> color_mode -> pixel_ratio -> option(pixel_value) -> app_state.
sprite.created_state(State, Replica, Document, Name, Size, Mode, Ratio, Background) :=
    Ids is sprite.created_ids(State, Replica, Background),
    alloc.advance(
        sprite.with_sprite(State, Document, sprite.created_sprite(Ids, Name, Size, Mode, Ratio, Background)),
        Replica, array.len(Ids)).

def sprite.created_receipt :: app_state -> replica_id -> option(pixel_value) -> sprite_receipt.
sprite.created_receipt(State, Replica, Background) :=
    Ids is sprite.created_ids(State, Replica, Background),
    SpriteReceipt(array.at(Ids, 0), Some(array.at(Ids, 1)), Some(array.at(Ids, 2))).
```

The fields of the new entities that no other text fixes take these values (owner decision of 2026-12-11): the new layer has the flags of `sprite_add_raster_layer` (`visible` true, every other flag false, `pure-functions.md` section 3); the background layer is named `Background`, is `visible`, has `background` true and every other flag false,
and has opacity 255 and blend `Normal` (REQ-PXL-422); the background cel and the transparent cel of a sprite without a background have position (0, 0), opacity 255 and z-index 0; every `user_data` is empty; the grid is the default of `grid-guides.md` section 1.2; the selection `mask` is `MaskState::default()` (`selection/state.md` section 2); every other collection is empty. The history entry of the command's single undo step (SCN-04 step 3) is appended by the transition (ADR-1171, decision D1).

```noema gen.SpriteCreate
def gen.PixelValue :: u64 -> u64 -> color_mode -> pixel_value.
gen.PixelValue(Seed, Case, Mode) :=
    case(Mode,
         [ Rgba() => Rgba(Rgba8(rand.range(seed.derive(Seed, "r"), Case, 0, 255), rand.range(seed.derive(Seed, "g"), Case, 0, 255),
                                rand.range(seed.derive(Seed, "b"), Case, 0, 255), 255))
         , Grayscale() => Gray(Gray8(rand.range(seed.derive(Seed, "v"), Case, 0, 255), 255))
         , Indexed(_) => Indexed(rand.range(seed.derive(Seed, "i"), Case, 0, 255)) ]).

def gen.SpriteCreate :: u64 -> u64 -> id(document) -> sprite_create.
gen.SpriteCreate(Seed, Case, Document) :=
    Mode is rand.pick(seed.derive(Seed, "mode"), Case,
        [Rgba(), Grayscale(), Indexed(rand.range(seed.derive(Seed, "transparent"), Case, 0, 255))]),
    SpriteCreate(Document,
        SpriteName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.sprite_name_max))),
        SpriteSize(rand.range(seed.derive(Seed, "width"), Case, 1, 4096), rand.range(seed.derive(Seed, "height"), Case, 1, 4096)),
        Mode,
        PixelRatio(rand.range(seed.derive(Seed, "ratio_x"), Case, 1, 255), rand.range(seed.derive(Seed, "ratio_y"), Case, 1, 255)),
        rand.pick(seed.derive(Seed, "background"), Case, [None(), Some(gen.PixelValue(seed.derive(Seed, "bg"), Case, Mode))])).
```

The generator draws only valid payloads (the width and the height are at most 4096, so the area is at most `limit.sprite_area_max`, and a background has the variant of the mode), which is what AC-PXL-497.1 requires of "300 random creates";
the refusal cases of AC-PXL-498.1 and AC-PXL-404.1 are tables of explicit values, not generated. `rand.range` and `rand.pick` are defined in `traceability/mechanical-forms.md` section 7.

### cmd:sprite.delete — Delete a sprite

- **Satisfies:** REQ-PXL-400
- **Gating:** REQ-PXL-400, REQ-PXL-401, REQ-PXL-497
- **Effects:** none
- **Limits:** none
- **Payload:** `SpriteDelete { document: Id<Document>, sprite: Id<Sprite> }`.
- **Result:** `SpriteReceipt` with `sprite` set to the deleted id.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.in_use
- **Undo:** Undoable as one entry: restores the whole sprite value with its ids.
- **Surfaces:** UI: `ui:menu.sprite.delete`; MCP `sprite_delete`; CLI `eidovra sprite delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `array.len(sprite.referrers(State, Document, Sprite)) > 0` | `err:sprite.in_use` | `REQ-PXL-400`, `data-model/references.md` R12 |
| 4 | `true` | `ok(active.after_delete_sprite(sprite.removed_state(State, Document, Sprite), Document, Sprite), SpriteReceipt(Sprite, None(), None()), [])` | `REQ-PXL-400`, `AC-PXL-401.1`, ADR-1163 |

```noema sprite.delete
def sprite.removed_state :: app_state -> id(document) -> id(sprite) -> app_state.
sprite.removed_state(State, Document, Sprite) :=
    with_sprites(State, Document, map.remove(sprites(document_of(State, Document)), Sprite)).
```

`sprite.referrers(State, Document, Sprite)` is the list of rows of `data-model/references.md` that name the sprite and are `Reject` rows (R12, `Component::Surface` sprite target of a `PixelSurface`; R14, `RenderBinding::sprite`; R38, `ExportSources::sprites`), as `{ rule, id }` sorted by rule and then id; row 3 returns `err:sprite.in_use` with `details.referrers` set to that list and the state unchanged, before any change, as the `Reject` rule of that file states.

The id counters are not changed by the command, and the deleted id is never allocated again (REQ-PXL-401, ADR-0152). `REQ-PXL-497` is in `Gating` because `AC-PXL-497.2` constrains every command of part C that takes a `document`.

### cmd:sprite.duplicate — Duplicate a sprite

- **Satisfies:** REQ-PXL-401, REQ-PXL-403
- **Gating:** REQ-PXL-401, REQ-PXL-403, REQ-PXL-404, REQ-PXL-497, REQ-PXL-499
- **Effects:** none
- **Limits:** limit.sprite_name_max, limit.authored_pixels_max, limit.id_counter_max
- **Payload:** `SpriteDuplicate { document: Id<Document>, sprite: Id<Sprite>, name: SpriteName }`.
- **Result:** `SpriteReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.invalid_name, err:sprite.pixel_budget_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.sprite.duplicate`; MCP `sprite_duplicate`; CLI `eidovra sprite duplicate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `str.byte_len(sprite.name_text(Name)) < 1 or str.byte_len(sprite.name_text(Name)) > limit.sprite_name_max or sprite.name_has_control(sprite.name_text(Name), 0)` | `err:sprite.invalid_name` | `REQ-PXL-404` |
| 4 | `sprite.authored_pixels(State, Document, Sprite) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 5 | `sprite.duplicate_ids_exhausted(State, Replica, Document, Sprite, limit.id_counter_max)` | `err:validate.id_exhausted` | `ADR-0201` |
| 6 | `true` | `ok(sprite.duplicated_state(State, Replica, Document, Sprite, Name), sprite.duplicate_receipt(State, Replica, Document, Sprite), [])` | `REQ-PXL-401`, `REQ-PXL-403`, `REQ-PXL-497` |

The rows follow the `Errors` line with `err:document.not_found` first, as `AC-PXL-497.2` requires for every command that takes a document. Row 4 is the
condition the Semantics paragraph states: the copy has the authored pixel total of its source, so the command is refused only when the source already exceeds the budget.
Under REQ-PXL-499 no valid sprite does, so row 4 is kept because the Errors line lists the code and cannot match in a valid state. Row 5 counts the ids the copy
needs (one per new entity, as the Semantics paragraph lists them) and tests them against the counter of `Replica` (`data-model/identity.md` section 4.1) before any allocation.
Row 6 returns `SpriteReceipt(copy, Some(first frame), Some(first layer))`: `sprite.duplicate_receipt` names the copy with the first frame of its `frame_order` and the first layer of the walk of the layers (§1, order of allocated ids), as `cmd:sprite.create` does for a new sprite.

**Semantics.** Every id of the copy is new (frames, layers, cels, tilemaps, tilesets, tags, slices, guides), allocated in the walk order of §1. Linked cels are re-pointed to the
copied holders. Tileset tile images and tilemap cells are copied; tile indices are unchanged because they index the copied tileset.
User data is copied by value. The copy has the same authored pixel total as the source, so it is refused only if the source already exceeds the budget.

### cmd:sprite.resize_canvas — Change the canvas size

- **Satisfies:** REQ-PXL-496
- **Gating:** REQ-PXL-404, REQ-PXL-496, REQ-PXL-497, REQ-PXL-498
- **Effects:** none
- **Limits:** limit.sprite_dim_max, limit.sprite_area_max
- **Payload:** `SpriteResizeCanvas { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement }` (type §3.3).
- **Result:** `SpriteReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.invalid_size, err:image.tileset_present, err:image.derived_layer
- **Undo:** Undoable as one entry: restores the size, every cel position, the grid origin, every guide position, every slice key, and the pixel selection of part B.
- **Surfaces:** UI: none. The canvas-size dialog of part B's `cmd:image.canvas_size` (`ui:menu.image.canvas_size`) is the only menu entry for canvas size and it delegates here, so this command has no menu entry of its own; MCP `sprite_resize_canvas`; CLI `eidovra sprite resize`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `canvas.new_width(State, Document, Sprite, Placement) < 1 or canvas.new_width(State, Document, Sprite, Placement) > limit.sprite_dim_max or canvas.new_height(State, Document, Sprite, Placement) < 1 or canvas.new_height(State, Document, Sprite, Placement) > limit.sprite_dim_max or canvas.new_width(State, Document, Sprite, Placement) * canvas.new_height(State, Document, Sprite, Placement) > limit.sprite_area_max` | `err:sprite.invalid_size` | `AC-PXL-496.7` |
| 4 | `sprite.has_tileset_or_tilemap(State, Document, Sprite)` | `err:image.tileset_present` | `AC-PXL-496.3`, `ADR-0470` |
| 5 | `sprite.has_derived_layer(State, Document, Sprite)` | `err:image.derived_layer` | `AC-PXL-496.6`, `ADR-0486` |
| 6 | `true` | `ok(canvas.resized_state(State, Document, Sprite, Placement), sprite.receipt_of(Sprite), [])` | `REQ-PXL-496`, `AC-PXL-496.1`, `AC-PXL-496.5` |

The rows follow the `Errors` line. `canvas.new_width` is `size` of `CanvasPlacement::Anchor` and `w + left + right` of `Insets`; `canvas.new_height` is the
same for the height. Row 3 tests the two dimensions (`1..=65535`, the Semantics paragraph) and the area (`limit.sprite_area_max`, REQ-PXL-498): a resize whose result exceeds 16,777,216 pixels is refused, as the area bound of every sprite applies to a resize too.
`sprite.receipt_of(Sprite)` is a `SpriteReceipt` that names the sprite with no frame and no layer, as the type comment of section 3 reserves those fields for a created sprite.
Rows 4 and 5 test the whole sprite, so a refused command changes nothing.


**Semantics.** `CanvasPlacement::Anchor { size, anchor }` gives the new size `size`. The canvas origin moves by the offset implied by the anchor: for a new
width `W` and old width `w`, the horizontal offset is `0` for left, `(W - w) div 2` for centre (floor division, decision), and `W - w` for right;
vertical is analogous. `CanvasPlacement::Insets { left, top, right, bottom }` is the general form: the new width is `w + left + right`, the new height
is `h + top + bottom`, and the offset is `(left, top)`; an inset may be negative (a crop), and a result outside `1..=65535` in either dimension, or with an area above `limit.sprite_area_max`, is `err:sprite.invalid_size`.
An anchor is exactly the insets it implies, so AC-PXL-496.4 holds for both forms.

For an offset `(dx, dy)` the following move by the same offset, and nothing else moves: every cel `position`, the grid `origin`, every guide `position`
on its orientation's axis, the bounds origin of every slice key, and the pixel selection (part B's `mask.*`, translated as a whole). Pivots and
nine-slice centres are relative to their bounds origin and do not change. Nothing is clipped by this command: cel pixels, slice bounds, guides and the
selection outside the new canvas are kept (`cels.md` §2, `slices.md` §5.4, `grid-guides.md` §2.1), so the offset is invertible by the inverse insets.
Pixels are not changed. Removing what lies outside the new canvas is a separate step owned by part B (`color-image/canvas-and-size.md` §2, its
`trim_outside` value); this command never performs it. `_interfaces.md` Contract issue 6 names the part B owner that must state which of its values removes the selection.

A sprite with any tileset or any tilemap layer is refused with `err:image.tileset_present` (ADR-0470 item 3), because tileset resizing is not
specified; the sprite is unchanged. A sprite with any derived layer is refused with `err:image.derived_layer` and is unchanged, whether or not a
render binding references it, because a derived layer is read-only and a whole-sprite command must not move it (ADR-0486 item 3,
`selection/index.md` §13, `selection/state.md` REQ-PXL-213). A derived layer exists from the moment `cmd:image.create_derived_layer` creates it, before and independently of any render binding (`selection/derived-layers.md` §2); a binding of `Document.render_bindings` requires it but does not make it exist.

This command is the only primitive that changes the canvas size by an offset with a crop or an extension, without resampling pixels; the user command that invokes it is part B's `cmd:image.canvas_size` (REQ-PXL-252, Undo class `Edit` named `Canvas Size`), which applies it as its delegated step. A size change that
resamples pixels is part B's `image.sprite_size` (`../color-image/canvas-and-size.md` §3, ADR-1207); it does not call this command, and its undo restores
the whole sprite. Part B's `image.canvas_size` (`../color-image/canvas-and-size.md` §2) is the user operation for placement and must delegate to this
command with `CanvasPlacement::Insets` (`_interfaces.md` Consumes, Contract issue 6).

```noema sprite.resize_offset
def floor_half :: i64 -> i64.
floor_half(X) := (X - (X /\ 1)) >> 1.

def canvas.offset_x :: anchor -> i64 -> i64 -> i64.
canvas.offset_x(Anchor, NewW, OldW) :=
    case(Anchor,
         [ TopLeft() => 0, CentreLeft() => 0, BottomLeft() => 0
         , TopCentre() => floor_half(NewW - OldW), Centre() => floor_half(NewW - OldW), BottomCentre() => floor_half(NewW - OldW)
         , TopRight() => NewW - OldW, CentreRight() => NewW - OldW, BottomRight() => NewW - OldW ]).

def canvas.offset_y :: anchor -> i64 -> i64 -> i64.
canvas.offset_y(Anchor, NewH, OldH) :=
    case(Anchor,
         [ TopLeft() => 0, TopCentre() => 0, TopRight() => 0
         , CentreLeft() => floor_half(NewH - OldH), Centre() => floor_half(NewH - OldH), CentreRight() => floor_half(NewH - OldH)
         , BottomLeft() => NewH - OldH, BottomCentre() => NewH - OldH, BottomRight() => NewH - OldH ]).
```

The noema block restates the offset rule of the Semantics paragraph. The division there is floor division, written as `floor_half`: `>>` on a signed integer
is the arithmetic shift and `/\ 1` is the parity bit of the two's complement form, so `floor_half(X)` equals the floor of `X / 2` for every integer `X`. The
offset `(dx, dy)` for `Insets` is `(left, top)`, and the new size is `w + left + right` by `h + top + bottom`; an anchor gives the insets
`left = offset_x`, `top = offset_y`, `right = W - w - offset_x`, `bottom = H - h - offset_y`.


### cmd:sprite.set_properties — Set sprite properties

- **Satisfies:** REQ-PXL-402, REQ-PXL-403
- **Gating:** REQ-PXL-402, REQ-PXL-403, REQ-PXL-404, REQ-PXL-497
- **Effects:** none
- **Limits:** limit.sprite_name_max, limit.pixel_ratio_min
- **Payload:** `SpriteSetProperties { document: Id<Document>, sprite: Id<Sprite>, patch: SpritePatch }` with optional `name`, `pixel_ratio`, `user_data`.
- **Result:** `SpriteReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.invalid_name, err:sprite.invalid_pixel_ratio, err:sprite.invalid_property
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:panel.properties` of a sprite, `ui:menu.sprite.properties`; MCP `sprite_set_properties`; CLI `eidovra sprite set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `sprite.patch_name_invalid(Patch, limit.sprite_name_max)` | `err:sprite.invalid_name` | `REQ-PXL-404` |
| 4 | `sprite.patch_pixel_ratio_invalid(Patch, limit.pixel_ratio_min)` | `err:sprite.invalid_pixel_ratio` | `REQ-PXL-404` |
| 5 | `sprite.patch_empty(Patch)` | `err:sprite.invalid_property` | `REQ-PXL-404` |
| 6 | `true` | `ok(sprite.patched_state(State, Document, Sprite, Patch), sprite.receipt_of(Sprite), [])` | `REQ-PXL-402`, `REQ-PXL-403` |

The rows follow the `Errors` line. A guard named `sprite.patch_*` is true only when the patch holds the field (`Some`) and the field breaks its rule: the name
rule is the rule of row 3 of `cmd:sprite.create`, and the pixel ratio rule is that of row 4 of `cmd:sprite.create`. An absent field never refuses, and a patch
with no field at all is refused with `err:sprite.invalid_property` (`structure/errors.md`, sprite section).


Colour mode changes are part B (`_interfaces.md` Consumes), not this command.

## 2. Validation query

### qry:sprite.validate — Check the structure of a sprite

- **Satisfies:** REQ-PXL-402
- **Gating:** REQ-PXL-402
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<StructureIssue>` where `StructureIssue { rule: StructureRule, subject: SmolStr, message: String }` (type §3). `rule` is one
  of the closed set of `types.md` §15.1: an invariant name or a reference rule name.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 2 | `true` | `ok(sprite.structure_issues(State, Sprite))` | `REQ-PXL-402`, `AC-PXL-402.1` |

The query takes the sprite alone, so the sprite is looked up in the state with `sprite.exists`, as in `qry:sprite.info`.

An empty result means the sprite satisfies every invariant of `types.md` §11 and the reference rules of `types.md` §15. The query never changes state.
Subjects are the ids of the entities concerned, written in their text form.

### qry:sprite.info — Read sprite summary

- **Satisfies:** REQ-PXL-400
- **Gating:** REQ-PXL-400
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `SpriteInfo { id, name, size, colour_mode, pixel_ratio, frame_count: u32, layer_count: u32, cel_count: u32, tag_count: u32, slice_count: u32, tileset_count: u32, total_duration_ms: u64, user_data }`.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 2 | `true` | `ok(sprite.info_of(option.value(sprite.find(State, Sprite))))` | `REQ-PXL-400` |

```noema sprite.info
def sprite.info_of :: sprite -> sprite_info.
sprite.info_of(S) :=
    SpriteInfo(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S),
               map.size(frames(S)), map.size(layers(S)), map.size(cels(S)), map.size(tags(S)),
               map.size(slices(S)), map.size(tilesets(S)),
               array.sum(array.map(duration_ms, map.values(frames(S)))), user_data(S)).
```

The counts are the sizes of the maps of the sprite (`types.md` section 3), and `total_duration_ms` is the sum of the durations of every frame.

## 3. Types

### type:SpriteReceipt

- **Owner:** PXL

```rust
pub struct SpriteReceipt {
    pub sprite: Id<Sprite>,
    pub frame: Option<Id<Frame>>,    // the first frame of a created or duplicated sprite
    pub layer: Option<Id<Layer>>,    // the first layer of a created or duplicated sprite
}
```

### type:Anchor

- **Owner:** PXL

```rust
pub enum Anchor {
    TopLeft, TopCentre, TopRight,
    CentreLeft, Centre, CentreRight,
    BottomLeft, BottomCentre, BottomRight,
}
```

### type:CanvasPlacement

- **Owner:** PXL

```rust
pub enum CanvasPlacement {
    Anchor { size: SpriteSize, anchor: Anchor },        // the new size; the offset follows the anchor (§1)
    Insets { left: i32, top: i32, right: i32, bottom: i32 }, // new size w + left + right by h + top + bottom; offset (left, top)
}
```

### type:SpritePatch

- **Owner:** PXL

```rust
pub struct SpritePatch {
    pub name: Option<SpriteName>,
    pub pixel_ratio: Option<PixelRatio>,
    pub user_data: Option<UserData>,
}
```

### type:StructureIssue

- **Owner:** PXL

```rust
pub struct StructureIssue { pub rule: StructureRule, pub subject: SmolStr, pub message: String }   // StructureRule: types.md §15.1
```

## 4. Requirements

### REQ-PXL-496 — Canvas resize keeps every pixel and moves cels by the anchor offset

- **Statement:** Resizing the canvas changes the size and the cel positions by the anchor offset of §1, and changes no pixel.
- **Priority:** must

#### AC-PXL-496.1 — Offset rule

- **Criterion:** For 500 random sizes, anchors and sprites, the new position of every cel equals its old position plus the offset of the anchor (integer, floor division), and every cel's pixel buffer is unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_resize_case,
        all(C, id(cel),
            holds(map.has(cels(sprite_of(state(R), document(R), sprite(R))), C))
            => holds(position(map.get(cels(canvas.after_resize(R)), C))
                     == Position(x(position(map.get(cels(sprite_of(state(R), document(R), sprite(R))), C))) + canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), y(position(map.get(cels(sprite_of(state(R), document(R), sprite(R))), C))) + canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R))))))
                     and content(map.get(cels(canvas.after_resize(R)), C)) == content(map.get(cels(sprite_of(state(R), document(R), sprite(R))), C))))).
evidence := sampled(gen.ResizeCase, 500).
```

#### AC-PXL-496.2 — Grid, guides and slices move with the canvas

- **Criterion:** For 500 random resizes of sprites with a grid, guides and slices, the new grid origin, each guide position on its axis and each slice key's bounds
  origin equal the old value plus the same offset as the cels; pivots and nine-slice centres are unchanged; no slice key or guide is removed or clipped to the new canvas (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_resize_case,
        holds(origin(grid(canvas.after_resize(R))) == Position(x(origin(grid(sprite_of(state(R), document(R), sprite(R))))) + canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), y(origin(grid(sprite_of(state(R), document(R), sprite(R))))) + canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R)))))))
        & all(G, id(guide),
            holds(map.has(guides(sprite_of(state(R), document(R), sprite(R))), G))
            => holds(map.has(guides(canvas.after_resize(R)), G)
                     and position(map.get(guides(canvas.after_resize(R)), G))
                         == position(map.get(guides(sprite_of(state(R), document(R), sprite(R))), G))
                            + case(orientation(map.get(guides(sprite_of(state(R), document(R), sprite(R))), G)), [Horizontal() => canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R))))), Vertical() => canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R)))))])))
        & all(Sl, id(slice),
            holds(map.has(slices(sprite_of(state(R), document(R), sprite(R))), Sl))
            => holds(map.has(slices(canvas.after_resize(R)), Sl))
               & all(F, id(frame),
                   holds(map.has(keys(map.get(slices(sprite_of(state(R), document(R), sprite(R))), Sl)), F))
                   => holds(map.has(keys(map.get(slices(canvas.after_resize(R)), Sl)), F)
                            and case(bounds(map.get(keys(map.get(slices(sprite_of(state(R), document(R), sprite(R))), Sl)), F)),
                                     [ Rect(Q) => bounds(map.get(keys(map.get(slices(canvas.after_resize(R)), Sl)), F)) == Rect(RasterRect(x(Q) + canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), y(Q) + canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R))))), w(Q), h(Q)))
                                     , Hidden() => bounds(map.get(keys(map.get(slices(canvas.after_resize(R)), Sl)), F)) == Hidden() ])
                            and nine_slice(map.get(keys(map.get(slices(canvas.after_resize(R)), Sl)), F)) == nine_slice(map.get(keys(map.get(slices(sprite_of(state(R), document(R), sprite(R))), Sl)), F))
                            and pivot(map.get(keys(map.get(slices(canvas.after_resize(R)), Sl)), F)) == pivot(map.get(keys(map.get(slices(sprite_of(state(R), document(R), sprite(R))), Sl)), F)))))).
evidence := sampled(gen.ResizeWithGridGuidesSlices, 500).
```

#### AC-PXL-496.3 — Tileset sprites are refused

- **Criterion:** For 300 random sprites with at least one tileset or tilemap layer, `cmd:sprite.resize_canvas` returns `err:image.tileset_present` and the state is
  unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_tileset_or_tilemap_sprite_case,
        holds(cmd:sprite.resize_canvas(document(S), sprite(S), placement(S), state(S)) == Err("image.tileset_present"))).
evidence := sampled(gen.TilesetOrTilemapSprite, 300).
```

#### AC-PXL-496.4 — Anchor and insets are one rule

- **Criterion:** For 500 random sprites, sizes and the nine anchors, `CanvasPlacement::Anchor { size, anchor }` and `CanvasPlacement::Insets` with the insets
  that the anchor implies (`left = offset_x`, `top = offset_y`, `right = W - w - offset_x`, `bottom = H - h - offset_y`) produce equal states; an inset that
  gives a size outside `1..=65535` or an area above 16,777,216 is refused with `err:sprite.invalid_size` (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_anchor_and_insets_case,
        holds(canvas.resized_state(state(R), document(R), sprite(R), Anchor(new_size(R), anchor(R)))
              == canvas.resized_state(state(R), document(R), sprite(R), Insets(canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R))))), width(new_size(R)) - width(size(sprite_of(state(R), document(R), sprite(R)))) - canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), height(new_size(R)) - height(size(sprite_of(state(R), document(R), sprite(R)))) - canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R))))))))
        & (holds((canvas.new_width(state(R), document(R), sprite(R), placement(R)) < 1 or canvas.new_width(state(R), document(R), sprite(R), placement(R)) > limit.sprite_dim_max or canvas.new_height(state(R), document(R), sprite(R), placement(R)) < 1 or canvas.new_height(state(R), document(R), sprite(R), placement(R)) > limit.sprite_dim_max or canvas.new_width(state(R), document(R), sprite(R), placement(R)) * canvas.new_height(state(R), document(R), sprite(R), placement(R)) > limit.sprite_area_max))
           => holds(cmd:sprite.resize_canvas(document(R), sprite(R), placement(R), state(R)) == Err("sprite.invalid_size")))).
evidence := sampled(gen.AnchorAndInsetsCase, 500).
```

#### AC-PXL-496.5 — Selection moves and is not clipped

- **Criterion:** For 300 random resizes of sprites with a pixel selection (part B `mask.*`) placed partly outside the new canvas, every selected pixel of the old selection
  is still selected at its position plus the offset of §1, and no selected pixel is removed or clipped (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_selection_resize_case,
        all(X, i32,
            all(Y, i32,
                holds(raster.mask_contains(option.get(current(mask(sprite_of(state(R), document(R), sprite(R))))), X, Y))
                => holds(raster.mask_contains(option.get(current(mask(canvas.after_resize(R)))), X + canvas.offset_x(anchor(R), width(new_size(R)), width(size(sprite_of(state(R), document(R), sprite(R))))), Y + canvas.offset_y(anchor(R), height(new_size(R)), height(size(sprite_of(state(R), document(R), sprite(R)))))))))).
evidence := sampled(gen.SelectionResize, 300).
```

#### AC-PXL-496.6 — Sprites with a derived layer are refused

- **Criterion:** For 300 random sprites that each have a derived layer (created by `cmd:image.create_derived_layer`, with or without a render binding) and 150 random sprites with no derived layer, `cmd:sprite.resize_canvas` returns `err:image.derived_layer` for every sprite of the first kind with the state unchanged (zero tolerance), and succeeds for every sprite of the second kind.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_sprite_with_derived_layer_case,
        holds(cmd:sprite.resize_canvas(document(S), sprite(S), placement(S), state(S)) == Err("image.derived_layer")))
    & all(S, pxl_sprite_without_derived_layer_case,
        holds(case(cmd:sprite.resize_canvas(document(S), sprite(S), placement(S), state(S)), [Ok(_) => true, Err(_) => false]))).
evidence := [sampled(gen.SpriteWithDerivedLayer, 300), sampled(gen.SpriteWithoutDerivedLayer, 150)].
```

#### AC-PXL-496.7 — The new size is the requested size

- **Criterion:** For 500 random sprites with random `CanvasPlacement` values, the new width and height equal `size` for `Anchor`, and `w + left + right` by `h + top + bottom` for `Insets`; a result outside `1..=65535` in either dimension, or whose area exceeds 16,777,216 pixels, is refused with `err:sprite.invalid_size` and the state is unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_random_canvas_placement_case,
        (holds(\+ (canvas.new_width(state(P), document(P), sprite(P), placement(P)) < 1 or canvas.new_width(state(P), document(P), sprite(P), placement(P)) > limit.sprite_dim_max or canvas.new_height(state(P), document(P), sprite(P), placement(P)) < 1 or canvas.new_height(state(P), document(P), sprite(P), placement(P)) > limit.sprite_dim_max or canvas.new_width(state(P), document(P), sprite(P), placement(P)) * canvas.new_height(state(P), document(P), sprite(P), placement(P)) > limit.sprite_area_max))
         => holds(size(sprite_of(canvas.resized_state(state(P), document(P), sprite(P), placement(P)), document(P), sprite(P)))
                  == SpriteSize(case(placement(P), [Anchor(Z, _) => width(Z), Insets(L, _, Rr, _) => width(size(sprite_of(state(P), document(P), sprite(P)))) + L + Rr]), case(placement(P), [Anchor(Z, _) => height(Z), Insets(_, T, _, B) => height(size(sprite_of(state(P), document(P), sprite(P)))) + T + B]))))
        & (holds((canvas.new_width(state(P), document(P), sprite(P), placement(P)) < 1 or canvas.new_width(state(P), document(P), sprite(P), placement(P)) > limit.sprite_dim_max or canvas.new_height(state(P), document(P), sprite(P), placement(P)) < 1 or canvas.new_height(state(P), document(P), sprite(P), placement(P)) > limit.sprite_dim_max or canvas.new_width(state(P), document(P), sprite(P), placement(P)) * canvas.new_height(state(P), document(P), sprite(P), placement(P)) > limit.sprite_area_max))
           => holds(cmd:sprite.resize_canvas(document(P), sprite(P), placement(P), state(P)) == Err("sprite.invalid_size")))).
evidence := sampled(gen.RandomCanvasPlacement, 500).
```

### REQ-PXL-497 — Sprite creation and duplication produce valid structure

- **Statement:** A created or duplicated sprite satisfies every invariant of `types.md` §11 and has fresh ids.
- **Priority:** must

#### AC-PXL-497.1 — Valid and fresh

- **Criterion:** For 300 random creates and duplicates, `qry:sprite.validate` returns no issues and no id of the copy equals an id of the source, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_create_or_duplicate_case,
        holds(qry:sprite.validate(sprite(sprite.created_receipt(state(C), replica(C), background(C))), sprite.created_state(state(C), replica(C), document(C), name(C), size(C), colour_mode(C), pixel_ratio(C), background(C))) == Ok([])
              and qry:sprite.validate(sprite(sprite.duplicate_receipt(state(C), replica(C), document(C), sprite(C))), sprite.duplicated_state(state(C), replica(C), document(C), sprite(C), name(C))) == Ok([])
              and (\+ array.any(sprite.ids_of(sprite_of(sprite.duplicated_state(state(C), replica(C), document(C), sprite(C), name(C)), document(C), sprite(sprite.duplicate_receipt(state(C), replica(C), document(C), sprite(C))))), X => array.any(sprite.ids_of(sprite_of(state(C), document(C), sprite(C))), Y => X == Y))))).
evidence := sampled(gen.CreateOrDuplicate, 300).
```

#### AC-PXL-497.2 — An absent document is refused by every command class

- **Criterion:** For one command of each class of part C (sprite, frame, layer, cel, tag, slice, grid and guide, tileset, tilemap, onion, playback) sent with a `document` id that names no open document, the result is `err:document.not_found` and the state is unchanged. Each such command lists `err:document.not_found` in its Errors line. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_command_class,
        holds(pxl.unknown_document_call(C) == Err("document.not_found")))
    & all(C, pxl_command_class,
        holds(array.any(pxl.errors_line(C), E => E == "document.not_found"))).
evidence := [exhaustive, static("the Errors line of each part C command that takes a document")].
```

### REQ-PXL-498 — Sprite size limits

- **Statement:** Width and height are each 1..=65535 and the area is at most 16,777,216 pixels (4096 x 4096). This is the area limit of one image cel
  (`cels.md` §11), so a canvas-sized cel of any allowed sprite is valid (`cels.md` §11).
- **Priority:** must

#### AC-PXL-498.1 — Size bounds

- **Criterion:** Sizes (0, 1), (1, 0), (65536, 1), (65535, 256), (4096, 4096) are accepted or refused exactly as stated: (65535, 256) (area 16,776,960) and
  (4096, 4096) are accepted, (65536, 1) and (4097, 4096) are refused with `err:sprite.invalid_size`, and (0, 1) and (1, 0) are refused.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(case(cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(65535, 256), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())), [Ok(_) => true, Err(_) => false])
              and case(cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())), [Ok(_) => true, Err(_) => false])
              and cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(65536, 1), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())) == Err("sprite.invalid_size")
              and cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4097, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())) == Err("sprite.invalid_size")
              and cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(0, 1), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())) == Err("sprite.invalid_size")
              and cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(1, 0), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())) == Err("sprite.invalid_size")).
evidence := concrete.
```

#### AC-PXL-498.2 — The largest sprite takes a full canvas cel

- **Criterion:** A sprite of 4096 x 4096 is created with a background (`cmd:sprite.create`), a full canvas size transparent cel is created by `cmd:cel.create` on a second layer
  (no part C command fills a cel, so the pixels are not written), and `qry:sprite.validate` reports no issue. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(case(cmd:sprite.create(document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture()), replica(pxl.create_fixture()), state(pxl.create_fixture())), [Ok(_) => true, Err(_) => false]))
    & holds(case(cmd:cel.create(document(pxl.create_fixture()), sprite(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture()))), layer.new_id(sprite.created_state(state(pxl.create_fixture()), replica(pxl.create_fixture()), document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture())), replica(pxl.create_fixture())), option.get(frame(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture())))), Position(0, 0), Empty((4096, 4096)), replica(pxl.create_fixture()), layer.created_state(sprite.created_state(state(pxl.create_fixture()), replica(pxl.create_fixture()), document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture())), replica(pxl.create_fixture()), document(pxl.create_fixture()), sprite(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture()))), Image(), LayerName("Layer 2"), Root(None()), LayerFlags(true, false, false, false, false, false, false, false, false), 255, Normal())), [Ok(_) => true, Err(_) => false]))
    & holds(qry:sprite.validate(sprite(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture()))), cel.created_state(layer.created_state(sprite.created_state(state(pxl.create_fixture()), replica(pxl.create_fixture()), document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture())), replica(pxl.create_fixture()), document(pxl.create_fixture()), sprite(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture()))), Image(), LayerName("Layer 2"), Root(None()), LayerFlags(true, false, false, false, false, false, false, false, false), 255, Normal()), replica(pxl.create_fixture()), document(pxl.create_fixture()), sprite(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture()))), layer.new_id(sprite.created_state(state(pxl.create_fixture()), replica(pxl.create_fixture()), document(pxl.create_fixture()), name(pxl.create_fixture()), SpriteSize(4096, 4096), colour_mode(pxl.create_fixture()), pixel_ratio(pxl.create_fixture()), background(pxl.create_fixture())), replica(pxl.create_fixture())), option.get(frame(sprite.created_receipt(state(pxl.create_fixture()), replica(pxl.create_fixture()), background(pxl.create_fixture())))), Position(0, 0), Empty((4096, 4096)))) == Ok([])).
evidence := [concrete, concrete, concrete].
```

### REQ-PXL-499 — Authored pixel budget

- **Statement:** The authored pixel total of a sprite is the sum of the pixel areas of its image cels plus the tile areas of its tilesets (a tile area is
  `tile_width x tile_height` for each tile, tile 0 included). It is at most 67,108,864 pixels (256 MiB at 4 bytes per pixel, the browser job budget of
  ADR-1055). A command that would exceed it is refused with `err:sprite.pixel_budget_exceeded` before any change.
- **Priority:** must
- The budget is the browser job budget of ADR-1055; its per-cel share is the cel area limit of `cels.md` §11.

The authored pixel total is computed from the sizes of the pixel buffers (ADR-1171, decision D2). An image cel counts the area of its `PixelBuffer`; a linked cel and a tilemap cel count nothing. Each tile of each tileset counts the area of its buffer, tile 0 included.

```noema sprite.authored_pixels
def cel.content_area :: cel_content -> int.
cel.content_area(K) := case(K, [ Image(B) => pixel_buffer.area(B), Linked(_) => 0, Tilemap(_) => 0 ]).

def cel.area_of :: cel -> int.
cel.area_of(C) := case(C, [ Cel(_, _, _, K, _, _, _, _) => cel.content_area(K) ]).

def sprite.add_cel_area :: int -> cel -> int.
sprite.add_cel_area(Acc, C) := Acc + cel.area_of(C).

def sprite.image_pixels :: app_state -> id(document) -> id(sprite) -> int.
sprite.image_pixels(S, D, Sp) := array.fold(sprite.add_cel_area, 0, map.values(cels(sprite_of(S, D, Sp)))).

def sprite.add_tile_area :: int -> pixel_buffer -> int.
sprite.add_tile_area(Acc, B) := Acc + pixel_buffer.area(B).

def tileset.tiles_area :: tileset -> int.
tileset.tiles_area(T) := case(T, [ Tileset(_, _, _, _, Tiles, _, _) => array.fold(sprite.add_tile_area, 0, Tiles) ]).

def sprite.add_tileset_area :: int -> tileset -> int.
sprite.add_tileset_area(Acc, T) := Acc + tileset.tiles_area(T).

def sprite.tileset_pixels :: app_state -> id(document) -> id(sprite) -> int.
sprite.tileset_pixels(S, D, Sp) := array.fold(sprite.add_tileset_area, 0, map.values(tilesets(sprite_of(S, D, Sp)))).

def sprite.authored_pixels :: app_state -> id(document) -> id(sprite) -> int.
sprite.authored_pixels(S, D, Sp) := sprite.image_pixels(S, D, Sp) + sprite.tileset_pixels(S, D, Sp).
```

#### AC-PXL-499.1 — Budget refusal at the boundary

- **Criterion:** For 300 random sequences of pixel-adding commands (`cel.create`, `cel.unlink`, `cel.move` with `Copy`, `frame.create`, `frame.duplicate`,
  `layer.duplicate`, `sprite.duplicate`, `tileset.create`, `tileset.write_tile`, `layer.convert_to_tilemap`, `layer.convert_background`) near the budget, every command
  whose result would exceed 67,108,864 pixels returns `err:sprite.pixel_budget_exceeded` and the state is unchanged, and every other command leaves the total at
  or below the budget (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_pixel_sequence_case,
        all(J, u32,
            holds(J < array.len(commands(S)))
            => ((holds(sprite.pixels_if_applied(cmd.state_before(state(S), commands(S), J), document(S), sprite(S), array.at(commands(S), J)) > limit.authored_pixels_max)
                 => holds(cmd.apply(cmd.state_before(state(S), commands(S), J), array.at(commands(S), J)) == Err("sprite.pixel_budget_exceeded")))
                & (holds(sprite.pixels_if_applied(cmd.state_before(state(S), commands(S), J), document(S), sprite(S), array.at(commands(S), J)) =< limit.authored_pixels_max)
                   => holds(case(cmd.apply(cmd.state_before(state(S), commands(S), J), array.at(commands(S), J)),
                                 [ Ok(P) => sprite.authored_pixels(fst(P), document(S), sprite(S)) =< limit.authored_pixels_max
                                 , Err(_) => sprite.authored_pixels(cmd.state_before(state(S), commands(S), J), document(S), sprite(S)) =< limit.authored_pixels_max ])))))).
evidence := sampled(gen.PixelAddingSequence, 300).
```

## 5. Tests

### TEST-PXL-496 — Canvas resize offsets
- **Verifies:** AC-PXL-496.1, AC-PXL-496.2, AC-PXL-496.3, AC-PXL-496.4, AC-PXL-496.5, AC-PXL-496.6, AC-PXL-496.7
- **Method:** 500 random resizes with position and pixel comparisons; 500 resizes of sprites with grid, guides and slices; 300 refusals on tileset sprites; 500 anchor-versus-insets comparisons; 300 resizes with a partly outside selection; 300 sprites with a derived layer, bound and unbound (refusal, state compared before and after) and 150 sprites without one (success); 500 random placements compared with the requested size.

### TEST-PXL-499 — Authored pixel budget
- **Verifies:** AC-PXL-499.1
- **Method:** 300 random pixel-adding command sequences near the budget with the total computed after each command.

### TEST-PXL-497 — Create and duplicate validity
- **Verifies:** AC-PXL-497.1, AC-PXL-497.2
- **Method:** 300 random creates and duplicates, `qry:sprite.validate` empty, id disjointness.

### TEST-PXL-498 — Size bounds
- **Verifies:** AC-PXL-498.1, AC-PXL-498.2
- **Method:** Table test of the listed sizes; one 4096 x 4096 sprite with a full canvas transparent cel.

## 6. Errors used here

`err:document.not_found` is defined by DATA; `err:image.tileset_present` is defined by part B (`_interfaces.md` Consumes). Every other code is in `errors.md`.
