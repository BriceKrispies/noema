# Cels: content, position, opacity, z-index, linking, move and copy

Owner: ASE (part C). Defines `cmd:cel.*` and `qry:cel.*`, the cel properties and the cel z-index ordering
rule, linked cels, and the rules that create cels from frame and layer commands. The types `Cel`,
`CelContent`, `Position` and the derived `CelIndex` are in `types.md` §6 and §7.

Sources: the pixel editor file format specification (cel types: raw image, linked, compressed image,
compressed tilemap; z-index note: "render order sorts by layer index plus z-index, then by z-index on ties")
`https://github.com/pixel-editor/pixel-editor/blob/main/docs/ase-file-specs.md`. The pixel editor Layers page for the
linked-cel "Prefer linked cels" and "Continuous" options (`https://www.pixel-editor.org/docs/layers/`). The Move and
Copy cel pages were linked from the timeline documentation and were not readable on 2026-12-07; decisions that
depend on them are marked **decision**.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.cel_position_abs_max` | `65536` | pixels | `REQ-ASE-460` |
| `limit.cel_opacity_max` | `255` | none | `REQ-ASE-460` |
| `limit.cel_z_index_min` | `-32768` | none | `REQ-ASE-460` |
| `limit.cel_z_index_max` | `32767` | none | `REQ-ASE-460` |
| `limit.cel_dim_max` | `65535` | pixels | `REQ-ASE-404` |
| `limit.cel_area_max` | `16777216` | pixels | `REQ-ASE-498` |
| `limit.cel_count_max` | `1000000` | cels | `REQ-ASE-404` |
| `limit.cel_link_targets_max` | `65536` | targets | `REQ-ASE-404` |
| `limit.cel_delete_cells_max` | `100000` | cells | `REQ-ASE-404` |

The accessors of the decision tables of this file are the maps of the sprite value (`types.md` section 3): `cels(S)`, `layers(S)`, `frames(S)`, and
`sprite_of(State, Document, Sprite)` is that value. A guard named `cel.*` or `layer.*` reads the state the same way.

## 1. Model

- A **cel** is the content of one layer at one frame. A (layer, frame) crossing with no cel is transparent and
  contributes nothing to a flatten.
- Each cel has exactly one `CelContent` (`types.md` §6): `Image` (the pixels), `Linked` (the pixels of another cel of
  the same layer), or `Tilemap` (a tilemap entity, `tilemaps/tilemap-edit.md`).
- Position, opacity, z-index and user data belong to the cel, not to its content. Two linked cels can have different
  positions and opacities; they share pixels only.

## 2. Properties

| Property | Type | Range | Default |
|---|---|---|---|
| `position` | `Position` (`i32` x, y) | each in `-65536..=65536`; the cel's bounds must be within `i32` arithmetic (checked in `i64`) | `(0, 0)` |
| `opacity` | `u8` | `0..=255`; RAS `CompositeParams.cel_opacity` | 255 |
| `z_index` | `i16` | `-32768..=32767` (the file format's SHORT) | 0 |
| `user_data` | `UserData` | `types.md` §10 | empty |

Cel bounds are `RasterRect { x: position.x, y: position.y, w, h }` where `w, h` are the content size (for images, the
`PixelBuffer` size; for tilemaps, `tilemaps/tilemap-edit.md` §2). A cel may be partly outside the canvas; pixels outside the
canvas are never drawn and never exported, but they are kept (decision: moving a cel off-canvas and back restores its pixels). A drawing command that writes past an image cel's
bounds grows the cel (`tools/stroke-model.md` §4 step 9): the image becomes the smallest rectangle containing the old bounds and
the written pixels, and `position` moves to that rectangle's top-left when the growth is to the left or above, so every old
pixel keeps its canvas position. Undo restores the old position and bounds (owner decision of 2026-12-12, ADR-1174).

### type:CelCommand — Payload enum of the `cel` namespace

- **Owner:** ASE

One variant per `cmd:cel.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum CelCommand {
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, patch: CelPatch },
    Link { document: Id<Document>, sprite: Id<Sprite>, source: Id<Cel>, targets: Vector<CellRef>, replace: bool },
    Unlink { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel> },
    Create { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, position: Position, content: NewCelContent },
    Delete { document: Id<Document>, sprite: Id<Sprite>, cells: Vector<CellRef> },
    Move { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, to: CellRef, mode: CelTransferMode },
    Translate { document: Id<Document>, sprite: Id<Sprite>, cels: Vector<Id<Cel>>, dx: i32, dy: i32 },
}
```

The function `cel.apply(State, Replica, C)` applies a `CelCommand` value to a state: the table of the variant's command, applied to the fields of the variant, then the context variables the table reads (`Replica`, `State`, in that order, as section 3.3 of `traceability/mechanical-forms.md` states).

```noema cel.apply
def cel.apply :: app_state -> replica_id -> cel_command -> result((app_state, array(effect))).
cel.apply(S, R, C) :=
    case(C,
         [ SetProperties(D, Sp, Ce, P) => cmd:cel.set_properties(D, Sp, Ce, P, S)
         , Link(D, Sp, Src, T, Rp) => cmd:cel.link(D, Sp, Src, T, Rp, R, S)
         , Unlink(D, Sp, Ce) => cmd:cel.unlink(D, Sp, Ce, S)
         , Create(D, Sp, L, F, Pos, Ct) => cmd:cel.create(D, Sp, L, F, Pos, Ct, R, S)
         , Delete(D, Sp, Cells) => cmd:cel.delete(D, Sp, Cells, S)
         , Move(D, Sp, Ce, To, Mode) => cmd:cel.move(D, Sp, Ce, To, Mode, R, S)
         , Translate(D, Sp, Cs, Dx, Dy) => cmd:cel.translate(D, Sp, Cs, Dx, Dy, S) ]).
```

A cel is an image cel when its content is `Image` (the pixels it owns), as opposed to `Linked` (INV-ASE-402):

```noema cel.content
def ase.is_image_cel :: cel -> bool.
ase.is_image_cel(C) := case(content(C), [ Image(_) => true, _ => false ]).
```

### cmd:cel.set_properties — Set cel properties

- **Satisfies:** REQ-ASE-460, REQ-ASE-461
- **Gating:** REQ-ASE-404, REQ-ASE-416, REQ-ASE-460, REQ-ASE-461, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.cel_position_abs_max, limit.cel_opacity_max, limit.cel_z_index_min, limit.cel_z_index_max
- **Payload:** `CelSetProperties { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, patch: CelPatch }` where `CelPatch` has optional `position`, `opacity`, `z_index`, `user_data`.
- **Result:** `CelReceipt { cel, layer, frame }` (type `CelReceipt`, §8).
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.invalid_position, err:cel.invalid_opacity, err:cel.invalid_z_index, err:cel.invalid_property, err:layer.locked
- **Undo:** Undoable as one entry with the previous values of the patched fields.
- **Surfaces:** UI: `ui:panel.properties` of a cel, `ui:panel.timeline` cel context menu; MCP `cel_set_properties`; CLI `eidovra cel set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ cel.exists(State, Document, Sprite, Cel)` | `err:cel.not_found` | `REQ-ASE-461` |
| 4 | `cel.patch_position_out(Patch, limit.cel_position_abs_max)` | `err:cel.invalid_position` | `REQ-ASE-460` |
| 5 | `cel.patch_opacity_out(Patch, limit.cel_opacity_max)` | `err:cel.invalid_opacity` | `REQ-ASE-460` |
| 6 | `cel.patch_z_index_out(Patch, limit.cel_z_index_min, limit.cel_z_index_max)` | `err:cel.invalid_z_index` | `REQ-ASE-460` |
| 7 | `cel.patch_user_data_invalid(Patch)` | `err:cel.invalid_property` | `REQ-ASE-403` |
| 8 | `layer.is_locked(State, Document, Sprite, cel.layer_of(State, Document, Sprite, Cel))` | `err:layer.locked` | `REQ-ASE-416` |
| 9 | `true` | `ok(cel.patched_state(State, Document, Sprite, Cel, Patch), CelReceipt(Some(Cel), Some(cel.layer_of(State, Document, Sprite, Cel)), Some(cel.frame_of(State, Document, Sprite, Cel)), [], 0), [])` | `REQ-ASE-460`, `REQ-ASE-461` |

The rows follow the `Errors` line with `err:document.not_found` first (`AC-ASE-497.2`). A `cel.patch_*` guard is true only for a field the patch holds
(`Some`) that is out of its range in section 2; an absent field never refuses. The range of a position is the same bound on each axis. The
property change touches the one cel (`REQ-ASE-461`), and a locked layer refuses it (the lock table of `layers.md` section 4.1 applies to every cel command).

**Semantics.** A cel's properties are set for that cel only. Setting `position` on a linked cel does not move the other cels that
share its pixels. Setting properties on a cel of a locked layer is refused (`err:layer.locked`), because position and opacity
change the output of a locked layer.

## 3. Z-index ordering rule

ADR-0458 records the rule. For one flatten of one frame:

1. Let `S` be a sibling list (the root list, or one group's `children`), in bottom-first order with flat indices `0..n-1`
   within `S`. Each entry is a layer that has a cel at the frame, or a group whose subtree has one.
2. For each cel `c` on a layer `L` at index `i` of `S`, define `key(c) = (i + c.z_index, c.z_index, i)` as a triple of `i64`.
3. Composite the cels of `S` in ascending lexicographic order of `key`. Cels of a group are composited into the group's buffer
   by the same rule within the group's own list, and the group buffer is one entry of its parent list at the group's index.

For a sprite without groups, `S` is the whole layer list and the rule is the file format's rule (sort by layer index plus z-index, then by
z-index on ties). The group extension is decision ADR-0458 because the file format note does not state how groups participate.

**Example.** Layers A(index 0), B(index 1), C(index 2); cel of A has z = 2. Keys: A = (2, 2, 0), B = (1, 0, 1), C = (2, 0, 2). Ascending
order: B (1), then A and C tie on 2 with z 2 and 0: C (2,0,2) before A (2,2,0). Composite order: B, C, A.

### REQ-ASE-462 — Z-index ordering is a total order

- **Statement:** The composite order of cels within one sibling list is the ascending lexicographic order of `key`, and two cels never have equal keys.
- **Priority:** must

#### AC-ASE-462.1 — Composite order matches the rule

- **Criterion:** For 1000 random sibling lists with random z-indices, the flatten order equals the order from sorting by `key`, and no two keys are equal (the third component is the unique flat index).
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, ase_sibling_list_case,
        holds(ase.composite_order(L) == ase.indices_by_key(L))
        & all(I, int, all(J, int,
            (holds(0 =< I and I < array.len(zs(L)) and 0 =< J and J < array.len(zs(L)) and I \== J))
            => holds([I + array.at(zs(L), I), array.at(zs(L), I), I] \== [J + array.at(zs(L), J), array.at(zs(L), J), J])))).
evidence := sampled(gen.SiblingList, 1000).
```

## 4. Creation rules driven by layer and frame commands

The two flags act only inside `cmd:frame.create` (decision of this file). `cmd:cel.create` always creates the one cel it names, independent and
with the content it names; it never links and never copies another cel.

### 4.1 Prefer linked cels

For each inserted frame `k` of a `frame.create` (in the order of the inserted block), and each **image** layer `L` with `prefer_linked_cels` set:
let `e` be the nearest cel of `L` at a frame before `k` in the order that exists after this step (inserted frames already processed count). If `e`
exists, the cel at `(L, k)` is `Linked` to the holder of `e` (§5), with `position`, `opacity` and `z_index` copied from `e` and `user_data` empty.
If `e` does not exist, no cel is created at `(L, k)`.

### 4.2 Continuous layers

For each inserted frame `k` and each **image** layer `L` with `continuous` set and `prefer_linked_cels` clear: let `e` be the nearest cel of `L` at a frame
before `k` as in §4.1. If `e` exists, the cel at `(L, k)` is an independent `Image` whose pixels are a copy of the pixels of `e` (a copy of a linked cel's
content is an independent image), with `position`, `opacity` and `z_index` copied from `e` and `user_data` empty. If `e` does not exist, no cel is created.

Both rules apply to locked layers too (lock table, `layers.md` §4.1): a frame insertion is structure, not an edit. Tilemap layers never receive a cel from
these rules (`layers.md` REQ-ASE-418).

### REQ-ASE-463 — Creation rules are deterministic

- **Statement:** The content and properties of cels created by `frame.create` follow §4 exactly, and `cmd:cel.create` creates exactly the cel it names.
- **Priority:** must

#### AC-ASE-463.1 — Created cels follow §4

- **Criterion:** For 500 random sprites with random continuous and prefer-linked flags, the cels created by `frame.create` match the reference rules of §4.1
  and §4.2 (set and content equality, and equal position, opacity and z-index with the source cel `e`), zero tolerance. For 300 random `cel.create` commands the
  created cel is `Image` with exactly the content named by the payload.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(ase.created_cels(ase.before(K), ase.after(K)) == ase.reference_created_cels(K)))
    & all(K, ase_command_case,
        holds(content(ase.cel_at(ase.after(K), layer(command(K)), frame(command(K)))) == Image(ase.payload_image(K)))).
evidence := [sampled(gen.FlagsSprite, 500), sampled(gen.CelCreateCommand, 300)].
```

## 5. Linked cels

ADR-0459 records the representation. A linked cel stores its holder's id; pixels are stored once, in the holder.

### 5.1 Rule

- **INV-ASE-402** (`types.md` §11): a linked cel names an image cel of the same layer, and that image cel is never itself linked.
- Editing the pixels of any cel of a link group edits the holder's pixels, so every cel of the group shows the edit at its own position and opacity.
- The holder of a link group is the image cel of the group; its frame is not special except for re-homing (§5.3).

### cmd:cel.link — Link cels to a source

- **Satisfies:** REQ-ASE-464, REQ-ASE-465
- **Gating:** REQ-ASE-401, REQ-ASE-404, REQ-ASE-416, REQ-ASE-464, REQ-ASE-465, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.cel_count_max, limit.cel_link_targets_max, limit.id_counter_max
- **Payload:** `CelLink { document: Id<Document>, sprite: Id<Sprite>, source: Id<Cel>, targets: Vector<CellRef>, replace: bool }`. `CellRef { layer: Id<Layer>, frame: Id<Frame> }`. `targets` has 1..=65536 entries, each on the layer of the source.
- **Result:** `CelReceipt` with `created` as the list of new linked cel ids.
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.link_source_not_image, err:cel.link_cross_layer, err:cel.exists, err:cel.limit_exceeded, err:layer.locked, err:validate.id_exhausted
- **Undo:** Undoable as one entry: restores the replaced cels and removes created links.
- **Surfaces:** UI: `ui:menu.cel.link` (Cel > Link to cel), `ui:panel.timeline` cel context menu; MCP `cel_link`; CLI `eidovra cel link`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ cel.exists(State, Document, Sprite, Source)` | `err:cel.not_found` | `REQ-ASE-464` |
| 4 | `cel.is_tilemap(State, Document, Sprite, Source)` | `err:cel.link_source_not_image` | `REQ-ASE-464`, `ADR-0459` |
| 5 | `cel.any_target_other_layer(State, Document, Sprite, Source, Targets)` | `err:cel.link_cross_layer` | `REQ-ASE-465`, `AC-ASE-465.1` |
| 6 | `cel.any_target_refused(State, Document, Sprite, Source, Targets, Replace)` | `err:cel.exists` | `REQ-ASE-464`, `AC-ASE-464.2` |
| 7 | `array.len(Targets) < 1 or array.len(Targets) > limit.cel_link_targets_max or cel.count_after_link(State, Document, Sprite, Targets) > limit.cel_count_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 8 | `layer.is_locked(State, Document, Sprite, cel.layer_of(State, Document, Sprite, Source))` | `err:layer.locked` | `REQ-ASE-416` |
| 9 | `cel.link_ids_exhausted(State, Replica, Document, Sprite, Targets, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 10 | `true` | `ok(cel.linked_state(State, Replica, Document, Sprite, Source, Targets, Replace), CelReceipt(None(), None(), None(), cel.created_ids(State, Replica, Document, Sprite, Targets), 0), [])` | `REQ-ASE-464`, `REQ-ASE-465` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 4 refuses only a tilemap source. The Semantics paragraph resolves a linked
source to its holder (so no chain forms), which is why a `Linked` source is not refused. A refusal in row 6 covers the three cases the Semantics paragraph
lists, and row 6 is atomic: when any target is refused, no target changes and no cel is created. The `CelReceipt` of a link carries the created ids only
(the type comment of section 8 says `created` is for link).
Row 7 covers an empty target list as well as a list above `limit.cel_link_targets_max`: the lower bound is a limit (REQ-ASE-404), and the code the command names for its limit is `err:cel.limit_exceeded`.
The new links take their ids in the payload order of `Targets`, one id per target, in the walk of the order of allocated ids (`sprite.md` section 1).

**Semantics.** The source must be an image cel (a linked cel is linked to its holder: the command resolves the holder and links to it, so chains never form).
Each target cel either does not exist and is created as `Linked` with `position`, `opacity` and `z_index` copied from the source cel and `user_data` empty
(decision of this file), or exists and `replace` is true, in which case its content is replaced by the link, its own pixels are discarded, and its
`position`, `opacity`, `z_index` and `user_data` are kept. An existing target that is a holder of other linked cels with `replace` true is refused with `err:cel.exists` (decision: the
other cels would lose their pixels; the caller must unlink or delete them first). An existing target with `replace` false is refused with `err:cel.exists`, a target that is the resolved holder of the source is refused with `err:cel.exists`, and the command is atomic: when any target is refused, no target changes and no cel is created.

### REQ-ASE-464 — Linking preserves pixels at every linked cel

- **Statement:** After a link, every linked cel has the holder's pixels, and no other cel changes content.
- **Priority:** must

#### AC-ASE-464.2 — Existing targets

- **Criterion:** For each of three cases the result is as stated and the state equals the state before by `PartialEq` where an error is returned: an existing image target with `replace` false returns `err:cel.exists`; an existing holder with other linked cels and `replace` true returns `err:cel.exists`; an existing image cel with no linked members and `replace` true succeeds, discards its pixels and keeps its position, opacity, z-index and user data. A command with one refused target among valid ones changes nothing. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cel.apply(state(ase.fixture_command("existing_image_target_replace_false")), replica(ase.fixture_command("existing_image_target_replace_false")), command(ase.fixture_command("existing_image_target_replace_false"))) == Err("cel.exists") and ase.app_hash(cmd.after(state(ase.fixture_command("existing_image_target_replace_false")), command(ase.fixture_command("existing_image_target_replace_false")))) == ase.app_hash(state(ase.fixture_command("existing_image_target_replace_false"))))
    & holds(cel.apply(state(ase.fixture_command("existing_holder_with_linked_cels_replace_true")), replica(ase.fixture_command("existing_holder_with_linked_cels_replace_true")), command(ase.fixture_command("existing_holder_with_linked_cels_replace_true"))) == Err("cel.exists") and ase.app_hash(cmd.after(state(ase.fixture_command("existing_holder_with_linked_cels_replace_true")), command(ase.fixture_command("existing_holder_with_linked_cels_replace_true")))) == ase.app_hash(state(ase.fixture_command("existing_holder_with_linked_cels_replace_true"))))
    & holds(result.is_ok(cel.apply(state(ase.fixture_command("existing_unlinked_image_target_replace_true")), replica(ase.fixture_command("existing_unlinked_image_target_replace_true")), command(ase.fixture_command("existing_unlinked_image_target_replace_true"))))
            and position(ase.cel_at(ase.after(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))) == position(ase.cel_at(ase.before(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0))))
            and opacity(ase.cel_at(ase.after(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))) == opacity(ase.cel_at(ase.before(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0))))
            and z_index(ase.cel_at(ase.after(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))) == z_index(ase.cel_at(ase.before(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0))))
            and user_data(ase.cel_at(ase.after(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))) == user_data(ase.cel_at(ase.before(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0))))
            and content(ase.cel_at(ase.after(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))) \== content(ase.cel_at(ase.before(ase.fixture_command("existing_unlinked_image_target_replace_true")), layer(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)), frame(array.at(targets(command(ase.fixture_command("existing_unlinked_image_target_replace_true"))), 0)))))
    & holds((\+ result.is_ok(cel.apply(state(ase.fixture_command("one_refused_target_among_valid")), replica(ase.fixture_command("one_refused_target_among_valid")), command(ase.fixture_command("one_refused_target_among_valid")))))
            and ase.app_hash(cmd.after(state(ase.fixture_command("one_refused_target_among_valid")), command(ase.fixture_command("one_refused_target_among_valid")))) == ase.app_hash(state(ase.fixture_command("one_refused_target_among_valid")))).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-ASE-464.1 — Linked pixels equal the holder

- **Criterion:** For 300 random link commands, every linked cel's pixel buffer equals the holder's (zero tolerance), every non-target cel's content is unchanged,
  and every created link has the `position`, `opacity` and `z_index` of its source cel and empty `user_data` (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        all(T, cell_ref, holds(array.any(targets(command(K)), Same(T)))
            => holds(ase.pixels(ase.after(K), ase.cel_at(ase.after(K), layer(T), frame(T))) == ase.pixels(ase.before(K), map.get(cels(ase.before(K)), source(command(K))))
                     and position(ase.cel_at(ase.after(K), layer(T), frame(T))) == position(map.get(cels(ase.before(K)), source(command(K))))
                     and opacity(ase.cel_at(ase.after(K), layer(T), frame(T))) == opacity(map.get(cels(ase.before(K)), source(command(K))))
                     and z_index(ase.cel_at(ase.after(K), layer(T), frame(T))) == z_index(map.get(cels(ase.before(K)), source(command(K))))
                     and user_data(ase.cel_at(ase.after(K), layer(T), frame(T))) == empty_user_data()))
        & all(I, id(cel), holds(array.any(map.keys(cels(ase.before(K))), Same(I)))
            => (holds((\+ array.any(ase.target_cel_ids(K), Same(I))))
                => holds(content(map.get(cels(ase.after(K)), I)) == content(map.get(cels(ase.before(K)), I)))))).
evidence := sampled(gen.LinkCommand, 300).
```

### REQ-ASE-465 — Chains and cross-layer links are impossible

- **Statement:** A link never targets a cel of another layer, and never creates a cel whose holder is linked.
- **Priority:** must

#### AC-ASE-465.1 — Cross-layer refusal

- **Criterion:** A link with a target on a different layer returns `err:cel.link_cross_layer`; for 500 random commands, no `Linked` cel names a `Linked` cel (INV-ASE-402 holds).
- **Verification:** property
- **Class:** exact

```formal
statement := holds(cel.apply(state(ase.fixture_command("cross_layer_link")), replica(ase.fixture_command("cross_layer_link")), command(ase.fixture_command("cross_layer_link"))) == Err("cel.link_cross_layer"))
    & all(K, ase_command_case,
        all(X, cel, all(H, id(cel), holds(array.any(map.values(cels(ase.after(K))), Same(X)) and content(X) == Linked(H)) => holds(map.has(cels(ase.after(K)), H) and ase.is_image_cel(map.get(cels(ase.after(K)), H)) and layer(map.get(cels(ase.after(K)), H)) == layer(X))))).
evidence := [concrete, sampled(gen.RandomCommand, 500)].
```

### 5.2 Unlink

### cmd:cel.unlink — Make a linked cel independent

- **Satisfies:** REQ-ASE-466
- **Gating:** REQ-ASE-404, REQ-ASE-416, REQ-ASE-466, REQ-ASE-497, REQ-ASE-499
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Payload:** `CelUnlink { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel> }`.
- **Result:** `CelReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.unlink_not_linked, err:layer.locked, err:sprite.pixel_budget_exceeded
- **Undo:** Undoable as one entry: restores the linked content.
- **Surfaces:** UI: `ui:menu.cel.unlink`; MCP `cel_unlink`; CLI `eidovra cel unlink`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ cel.exists(State, Document, Sprite, Cel)` | `err:cel.not_found` | `REQ-ASE-466` |
| 4 | `\+ cel.is_linked(State, Document, Sprite, Cel)` | `err:cel.unlink_not_linked` | `REQ-ASE-466` |
| 5 | `layer.is_locked(State, Document, Sprite, cel.layer_of(State, Document, Sprite, Cel))` | `err:layer.locked` | `REQ-ASE-416` |
| 6 | `sprite.authored_pixels(State, Document, Sprite) + cel.holder_area(State, Document, Sprite, Cel) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 7 | `true` | `ok(cel.unlinked_state(State, Document, Sprite, Cel), CelReceipt(Some(Cel), Some(cel.layer_of(State, Document, Sprite, Cel)), Some(cel.frame_of(State, Document, Sprite, Cel)), [], 0), [])` | `REQ-ASE-466`, `AC-ASE-466.1` |

The rows follow the `Errors` line with `err:document.not_found` first. Unlinking creates no cel and no id, so the command has no count or id limit; its one
new cost is the copy of the holder's pixels, which becomes an image: row 6 adds the holder's area to the authored total, since linked cels count nothing (REQ-ASE-499). A holder is never unlinked (row 4, Semantics paragraph).

**Semantics.** The cel receives a copy of the holder's pixels as its own `Image`. Other cels of the group keep the holder. A holder cannot be unlinked
(`err:cel.unlink_not_linked`); it stops being a holder only when re-homing moves the holder role (§5.3).

### 5.3 Re-homing when the holder is deleted or moved away

When an image cel that is the holder of a group is deleted or moved to another layer or frame (`cel.move` with `Move` mode, §7), the group is re-homed in the same transaction. Replacing a cel by `cmd:cel.link` is not a re-homing case: a holder with other members is refused (`err:cel.exists`), so a replaced cel never has a group to re-home. Re-homing: the linked cel with the lowest index in `frame_order` among
the remaining group members becomes `Image` with the pixels of the old holder, and every other member is re-pointed at it. If the group has
no remaining member, nothing is re-homed. The rule keeps INV-ASE-402 without cascading deletion of pixels that other cels still show.

### REQ-ASE-466 — Unlink copies pixels once

- **Statement:** Unlinking a linked cel makes it an independent image with pixel-equal content, and no other cel changes.
- **Priority:** must

#### AC-ASE-466.1 — Unlink preserves pixels and isolates later edits

- **Criterion:** For 300 random groups, after unlink the cel's pixels equal the pre-unlink pixels, and an edit to the unlinked cel leaves every other cel unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_unlink_edit_case,
        holds(ase.pixels(ase.after(K), map.get(cels(ase.after(K)), cel(command(K)))) == ase.pixels(ase.before(K), map.get(cels(ase.before(K)), cel(command(K))))
              and map.remove(cels(sprite_of(cmd.after(cmd.after(state(K), command(K)), edit(K)), document(command(K)), sprite(command(K)))), cel(command(K))) == map.remove(cels(ase.after(K)), cel(command(K))))).
evidence := sampled(gen.CelGroup, 300).
```

### REQ-ASE-467 — Re-homing keeps every remaining cel showing the same pixels

- **Statement:** After a holder is deleted or moved away, every remaining group member has the pixels it had before the change.
- **Priority:** must

#### AC-ASE-467.1 — Pixel preservation across holder removal

- **Criterion:** For 500 random groups and random holder removals, every remaining cel's pixel buffer equals its value before the removal (zero tolerance), and INV-ASE-402 holds after.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        all(X, cel, holds(array.any(map.values(cels(ase.after(K))), Same(X)))
            => holds(ase.pixels(ase.after(K), X) == ase.pixels(ase.before(K), map.get(cels(ase.before(K)), id(X)))))
        & all(X, cel, all(H, id(cel), holds(array.any(map.values(cels(ase.after(K))), Same(X)) and content(X) == Linked(H)) => holds(map.has(cels(ase.after(K)), H) and ase.is_image_cel(map.get(cels(ase.after(K)), H)) and layer(map.get(cels(ase.after(K)), H)) == layer(X))))).
evidence := sampled(gen.GroupHolderRemoval, 500).
```

## 6. Create, delete and tilemap cels

### cmd:cel.create — Create a cel

- **Satisfies:** REQ-ASE-468, REQ-ASE-412
- **Gating:** REQ-ASE-401, REQ-ASE-404, REQ-ASE-412, REQ-ASE-416, REQ-ASE-463, REQ-ASE-468, REQ-ASE-497, REQ-ASE-498, REQ-ASE-499
- **Effects:** none
- **Limits:** limit.cel_position_abs_max, limit.cel_dim_max, limit.cel_area_max, limit.cel_count_max, limit.authored_pixels_max, limit.id_counter_max
- **Payload:** `CelCreate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, position: Position, content: NewCelContent }` where `NewCelContent` is `Empty { size: (u32, u32) }`:
  a transparent image of the given size, 1..=65535 each, area at most 16,777,216. Tilemap cels are created only by `cmd:tilemap.create` (INV-ASE-407).
- **Result:** `CelReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:cel.exists, err:cel.wrong_layer_kind, err:cel.invalid_size, err:cel.invalid_position, err:cel.limit_exceeded, err:layer.locked, err:sprite.pixel_budget_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry; undo removes the cel.
- **Surfaces:** UI: `ui:menu.cel.new_cel` and the empty cell of `ui:panel.timeline` (double-click on an image layer); MCP `cel_create`; CLI `eidovra cel create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-ASE-412` |
| 4 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-ASE-468` |
| 5 | `cel.exists_at(State, Document, Sprite, Layer, Frame)` | `err:cel.exists` | `REQ-ASE-468`, `AC-ASE-468.1` |
| 6 | `\+ cel.layer_is_image(State, Document, Sprite, Layer)` | `err:cel.wrong_layer_kind` | `REQ-ASE-412` |
| 7 | `cel.size_invalid(Content, limit.cel_dim_max, limit.cel_area_max)` | `err:cel.invalid_size` | `REQ-ASE-498`, `REQ-ASE-404` |
| 8 | `cel.position_out(Position, limit.cel_position_abs_max)` | `err:cel.invalid_position` | `REQ-ASE-460` |
| 9 | `sprite.cel_count(State, Document, Sprite) + 1 > limit.cel_count_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 10 | `layer.is_locked(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-ASE-416` |
| 11 | `sprite.authored_pixels(State, Document, Sprite) + cel.size_area(Content) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 12 | `cel.create_ids_exhausted(State, Replica, Document, Sprite, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 13 | `true` | `ok(cel.created_state(State, Replica, Document, Sprite, Layer, Frame, Position, Content), CelReceipt(Some(cel.new_id(State, Replica, Document, Sprite)), Some(Layer), Some(Frame), [], 0), [])` | `REQ-ASE-463`, `REQ-ASE-468` |

The rows follow the `Errors` line with `err:document.not_found` first. The `Content` of row 7 is `Empty { size }`, and its dimensions are checked
against `limit.cel_dim_max` and the area against `limit.cel_area_max`, as in the Payload line. A background layer receives the fill of its
`background_colour`, as the Semantics paragraph says; the fill is part of the state term and is not a row.

**Semantics.** A cel at an existing crossing is refused (`err:cel.exists`). On a background layer the image is filled with `Layer.background_colour`
and is opaque; on every other image layer the image is fully transparent. Pixels are written later by part A commands. A cel created by this command is
always independent (§4): prefer-linked and continuous apply only in `cmd:frame.create`. On a non-background layer the state this command produces for a
size is the state of `sprite_write_cel` (`pure-functions.md` §4) with the pixels of that size written into the cel; the checks of
steps 7, 10 and 11 of §4 are the checks of this command's `size`, cel limit and pixel budget (REQ-ASE-579).

The predicates and the state of `cmd:cel.create` are the following. A cel is found by its crossing: `cel.on_crossing(L, F)` holds for a cel of layer
`L` at frame `F`, and the cel index of `types.md` section 7.1 is the same relation. The size of an `Empty` content is its `size` pair.

```noema cel.create
def cel.on_crossing :: id(layer) -> id(frame) -> cel -> bool.
cel.on_crossing(L, F, C) := layer(C) == L and frame(C) == F.

def cel.exists_at :: app_state -> id(document) -> id(sprite) -> id(layer) -> id(frame) -> bool.
cel.exists_at(S, D, Sp, L, F) := array.any(map.values(cels(sprite_of(S, D, Sp))), cel.on_crossing(L, F)).

def cel.layer_is_image :: app_state -> id(document) -> id(sprite) -> id(layer) -> bool.
cel.layer_is_image(S, D, Sp, L) := layer.kind_is_image(kind(layer.of(S, D, Sp, L))).

def cel.size_invalid_wh :: u32 -> u32 -> int -> int -> bool.
cel.size_invalid_wh(W, H, Dim, Area) :=
    ( W < 1 or H < 1 or W > Dim or H > Dim or W * H > Area ).

def cel.size_invalid :: new_cel_content -> int -> int -> bool.
cel.size_invalid(Content, Dim, Area) :=
    case(Content, [ Empty(WH) => cel.size_invalid_wh(fst(WH), snd(WH), Dim, Area) ]).

def cel.size_area :: new_cel_content -> int.
cel.size_area(Content) := case(Content, [ Empty(WH) => fst(WH) * snd(WH) ]).

def cel.content_size :: new_cel_content -> sprite_size.
cel.content_size(Content) := case(Content, [ Empty(WH) => SpriteSize(fst(WH), snd(WH)) ]).

def cel.position_out :: position -> int -> bool.
cel.position_out(P, Lim) :=
    ( x(P) < 0 - Lim or x(P) > Lim or y(P) < 0 - Lim or y(P) > Lim ).

def sprite.cel_count :: app_state -> id(document) -> id(sprite) -> int.
sprite.cel_count(S, D, Sp) := map.size(cels(sprite_of(S, D, Sp))).

def cel.create_ids_exhausted :: app_state -> replica_id -> id(document) -> id(sprite) -> int -> bool.
cel.create_ids_exhausted(S, R, D, Sp, Max) := alloc.counter(project(S), R) + 1 - 1 >= Max.

def cel.new_id :: app_state -> replica_id -> id(document) -> id(sprite) -> id(cel).
cel.new_id(S, R, D, Sp) := array.at(alloc.sequence(project(S), R, 1), 0).

def cel.image_content :: pixel_buffer -> cel_content.
cel.image_content(B) := Image(B).

def cel.make :: id(cel) -> id(layer) -> id(frame) -> pixel_buffer -> position -> cel.
cel.make(C, L, F, B, P) := Cel(C, L, F, cel.image_content(B), P, 255, 0, user_data.empty()).

def cel.fill :: layer -> color_mode -> sprite_size -> pixel_buffer.
cel.fill(Lay, Mode, Size) :=
    ( flags.background(flags(Lay)) ->
        case(background_colour(Lay), [ Some(V) => pixel_buffer.filled(Mode, Size, V), None() => unreachable("cel.background_colour_absent") ])
    ; pixel_buffer.filled(Mode, Size, color_mode.empty_value(Mode)) ).

def cel.created_state :: app_state -> replica_id -> id(document) -> id(sprite) -> id(layer) -> id(frame) -> position -> new_cel_content -> app_state.
cel.created_state(S, R, D, Sp, L, F, P, Content) :=
    C is cel.new_id(S, R, D, Sp),
    Mode is colour_mode(sprite_of(S, D, Sp)),
    NewCel is cel.make(C, L, F, cel.fill(layer.of(S, D, Sp, L), Mode, cel.content_size(Content)), P),
    Sp1 is sprite.with_cels(sprite_of(S, D, Sp), map.insert(cels(sprite_of(S, D, Sp)), C, NewCel)),
    alloc.advance(sprite.with_cel_written(S, D, Sp1, C), R, 1).
```

### cmd:cel.delete — Delete cels

- **Satisfies:** REQ-ASE-469
- **Gating:** REQ-ASE-404, REQ-ASE-416, REQ-ASE-469, REQ-ASE-497
- **Effects:** none
- **Limits:** limit.cel_delete_cells_max
- **Payload:** `CelDelete { document: Id<Document>, sprite: Id<Sprite>, cells: Vector<CellRef> }`, 1..=100000 entries, each naming an existing cel by its crossing.
- **Result:** `CelReceipt` with `removed` set to the number of cels removed.
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.limit_exceeded, err:layer.locked
- **Undo:** Undoable as one entry: restores the cels, their content and re-homed links.
- **Surfaces:** UI: `ui:menu.cel.clear` (Delete key in the timeline, `timeline/behaviour.md` §2); MCP `cel_delete`; CLI `eidovra cel delete`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `cel.cells_missing(State, Document, Sprite, Cells)` | `err:cel.not_found` | `REQ-ASE-469`, `AC-ASE-469.1` |
| 4 | `array.len(Cells) < 1 or array.len(Cells) > limit.cel_delete_cells_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 5 | `cel.cells_layer_locked(State, Document, Sprite, Cells)` | `err:layer.locked` | `REQ-ASE-416` |
| 6 | `true` | `ok(cel.deleted_state(State, Document, Sprite, Cells), CelReceipt(None(), None(), None(), [], array.len(Cells)), [])` | `REQ-ASE-469`, `AC-ASE-469.1` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 4 is the count limit of section 11, which the `Errors` line did not list before
this table; its code is the one §11 names for `cel.delete`. Row 4 also refuses an empty `Cells` list, for the same reason as row 7 of `cmd:cel.link` (the lower bound is a limit, REQ-ASE-404). Holder re-homing (section 5.3) runs in the state term, once per deleted cel.

**Semantics.** Deleting a cel on a locked layer is refused (lock table, `layers.md` §4.1). Holder re-homing (§5.3) applies to each deletion. Deleting a
tilemap cel also deletes its tilemap entity (INV-ASE-407). Deleting a frame or a layer is the cascade of `frames.md` and `layers.md`, not this command.

### REQ-ASE-468 — Create produces exactly one cel

- **Statement:** A creation adds one cel at its crossing and no other cel.
- **Priority:** must

#### AC-ASE-468.1 — Create adds one cel

- **Criterion:** For 500 random crossings, creation increases the cel count by exactly one, and creating again at the same crossing returns `err:cel.exists`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(sprite.cel_count(cmd.after(state(K), command(K)), document(command(K)), sprite(command(K))) == sprite.cel_count(state(K), document(command(K)), sprite(command(K))) + 1
              and cmd.apply(cmd.after(state(K), command(K)), command(K)) == Err("cel.exists"))).
evidence := sampled(gen.Crossing, 500).
```

### REQ-ASE-469 — Delete removes exactly the named cels

- **Statement:** A delete removes exactly the named cels, re-homes groups as §5.3 says, and leaves every other cel unchanged.
- **Priority:** must

#### AC-ASE-469.1 — Delete set equality

- **Criterion:** For 500 random deletions, the removed set equals the named set (by id) and all other cels are equal by `PartialEq`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case, all(I, id(cel),
        holds(array.any(map.keys(cels(ase.before(K))), Same(I)))
        => (holds((\+ map.has(cels(ase.after(K)), I)) == array.any(ase.named_cel_ids(K), Same(I)))
            & (holds(map.has(cels(ase.after(K)), I)) => holds(map.get(cels(ase.after(K)), I) == map.get(cels(ase.before(K)), I)))))).
evidence := sampled(gen.Deletion, 500).
```

## 7. Move and copy between frames and layers

### cmd:cel.move — Move or copy a cel to another crossing

- **Satisfies:** REQ-ASE-470, REQ-ASE-471
- **Gating:** REQ-ASE-401, REQ-ASE-404, REQ-ASE-416, REQ-ASE-467, REQ-ASE-470, REQ-ASE-471, REQ-ASE-497, REQ-ASE-499
- **Effects:** none
- **Limits:** limit.cel_count_max, limit.authored_pixels_max, limit.id_counter_max
- **Payload:** `CelMove { document: Id<Document>, sprite: Id<Sprite>, cel: Id<Cel>, to: CellRef, mode: CelTransferMode }` where `CelTransferMode` is `Move` or `Copy`.
- **Result:** `CelReceipt` with the cel id at the destination (a copy has a new id).
- **Errors:** err:document.not_found, err:sprite.not_found, err:cel.not_found, err:cel.exists, err:cel.wrong_layer_kind, err:cel.tileset_mismatch, err:layer.locked, err:cel.limit_exceeded, err:sprite.pixel_budget_exceeded, err:validate.id_exhausted
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: drag of a cel in `ui:panel.timeline` (`timeline/behaviour.md` §3; Ctrl-drag copies, decision ADR-0462); MCP `cel_move`; CLI `eidovra cel move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ cel.exists(State, Document, Sprite, Cel)` | `err:cel.not_found` | `REQ-ASE-470` |
| 4 | `cel.destination_occupied(State, Document, Sprite, To)` | `err:cel.exists` | `REQ-ASE-470` |
| 5 | `cel.is_image(State, Document, Sprite, Cel), \+ cel.layer_is_image(State, Document, Sprite, cell_ref.layer(To))` | `err:cel.wrong_layer_kind` | `REQ-ASE-412` |
| 6 | `cel.is_tilemap(State, Document, Sprite, Cel), \+ cel.destination_same_tileset(State, Document, Sprite, Cel, To)` | `err:cel.tileset_mismatch` | `AC-ASE-470.2`, `REQ-ASE-573` |
| 7 | `cel.move_layer_locked(State, Document, Sprite, Cel, To)` | `err:layer.locked` | `REQ-ASE-416` |
| 8 | `Mode == Copy(), sprite.cel_count(State, Document, Sprite) + 1 > limit.cel_count_max` | `err:cel.limit_exceeded` | `REQ-ASE-404` |
| 9 | `Mode == Copy(), sprite.authored_pixels(State, Document, Sprite) + cel.copy_area(State, Document, Sprite, Cel) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 10 | `Mode == Copy(), cel.move_ids_exhausted(State, Replica, Document, Sprite, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 11 | `true` | `ok(cel.moved_state(State, Replica, Document, Sprite, Cel, To, Mode), CelReceipt(Some(cel.destination_id(State, Replica, Document, Sprite, Cel, Mode)), Some(cell_ref.layer(To)), Some(cell_ref.frame(To)), [], 0), [])` | `REQ-ASE-470`, `REQ-ASE-471`, `AC-ASE-471.1` |

The rows follow the `Errors` line with `err:document.not_found` first. Row 6 is the text's own rule for tilemap cels: a tilemap cel moves only to a
tilemap layer with the same tileset, and otherwise the code is `err:cel.tileset_mismatch`, so a tilemap cel sent to an image layer also takes row 6.
Row 5 covers an image cel sent to a non-image layer. `Mode` is `Move()` or `Copy()`; the count, pixel and id rows apply to a copy only, because a move
keeps the cel, its id and its pixels (REQ-ASE-470). `cel.copy_area` is the area of the pixel buffer the copy receives, zero for a tilemap cel.

**Semantics.** `Move` keeps the cel's id and content and changes its `layer` and `frame`; the destination crossing must be empty. Moving a holder
re-homes its group (§5.3) before the move completes, so linked cels keep their pixels. `Copy` creates a new cel with a new id, the same position,
opacity, z-index and user data, and an independent copy of the pixels; copying a linked cel produces an independent image (decision: a copy never
joins a link group). Both modes are refused when the source layer or the destination layer is locked.

**Tilemap cels.** A tilemap cel moves only to a tilemap layer whose tileset is the same tileset (`LayerKind::Tilemap { tileset }` equal); otherwise
`err:cel.tileset_mismatch` and nothing changes, so every tile index of the moved cel stays in range (INV-ASE-404, REQ-ASE-573). `Move` keeps the
tilemap id. `Copy` creates a new tilemap entity with a new id and the same cells, owned by the new cel (INV-ASE-407).

### REQ-ASE-470 — Move keeps the id and the content

- **Statement:** A move changes the crossing of a cel and nothing else. A move or copy of a tilemap cel is refused across tilesets, with `err:cel.tileset_mismatch` (AC-ASE-470.2, REQ-ASE-573, INV-ASE-404).
- **Priority:** must

#### AC-ASE-470.1 — Move preserves id and content

- **Criterion:** For 500 random moves, the moved cel has its original id and pixels, its new `layer` and `frame` are the destination, and all other cels are unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(id(map.get(cels(ase.after(K)), cel(command(K)))) == cel(command(K))
              and ase.pixels(ase.after(K), map.get(cels(ase.after(K)), cel(command(K)))) == ase.pixels(ase.before(K), map.get(cels(ase.before(K)), cel(command(K))))
              and layer(map.get(cels(ase.after(K)), cel(command(K)))) == layer(to(command(K)))
              and frame(map.get(cels(ase.after(K)), cel(command(K)))) == frame(to(command(K)))
              and map.remove(cels(ase.after(K)), cel(command(K))) == map.remove(cels(ase.before(K)), cel(command(K))))).
evidence := sampled(gen.Move, 500).
```

#### AC-ASE-470.2 — Tilemap cels never leave their tileset

- **Criterion:** For 300 random tilemap cels on two tilesets of different tile sets, every move or copy to a tilemap layer with another tileset returns
  `err:cel.tileset_mismatch` and changes nothing; every move to the same tileset succeeds; and `qry:sprite.validate` reports zero INV-ASE-404 issues after
  each command (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        (holds(ase.target_tileset_differs(K))
         => holds(cmd.apply(state(K), command(K)) == Err("cel.tileset_mismatch")
                  and ase.app_hash(cmd.after(state(K), command(K))) == ase.app_hash(state(K))))
        & (holds((\+ ase.target_tileset_differs(K))) => holds(result.is_ok(cmd.apply(state(K), command(K)))))
        & holds(ase.issue_count(cmd.after(state(K), command(K)), sprite(command(K)), Inv404()) == 0)).
evidence := sampled(gen.TilemapCelCommand, 300).
```

### REQ-ASE-471 — Copy is independent

- **Statement:** A copy has a new id and an independent image, so an edit to the copy leaves the source unchanged.
- **Priority:** must

#### AC-ASE-471.1 — Copy isolation

- **Criterion:** For 300 random copies, the copy's id differs from the source, and after an edit to the copy the source pixels are unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_copy_edit_case,
        holds(id(ase.cel_at(sprite_of(cmd.after(state(K), command(K)), document(command(K)), sprite(command(K))), layer(to(command(K))), frame(to(command(K))))) \== cel(command(K))
              and ase.pixels(sprite_of(cmd.after(cmd.after(state(K), command(K)), edit(K)), document(command(K)), sprite(command(K))), map.get(cels(ase.before(K)), cel(command(K))))
                  == ase.pixels(ase.before(K), map.get(cels(ase.before(K)), cel(command(K)))))).
evidence := sampled(gen.CelCopy, 300).
```

## 8. Types

### type:CelReceipt

- **Owner:** ASE

```rust
pub struct CelReceipt {
    pub cel: Option<Id<Cel>>,         // the affected cel; None for delete
    pub layer: Option<Id<Layer>>,
    pub frame: Option<Id<Frame>>,
    pub created: Vector<Id<Cel>>,     // for link
    pub removed: u32,                 // for delete
}
```

### type:CellRef

- **Owner:** ASE

```rust
pub struct CellRef { pub layer: Id<Layer>, pub frame: Id<Frame> }
```

### type:CelPatch

- **Owner:** ASE

```rust
pub struct CelPatch {
    pub position: Option<Position>,
    pub opacity: Option<u8>,
    pub z_index: Option<i16>,
    pub user_data: Option<UserData>,
}
```

### type:NewCelContent

- **Owner:** ASE

```rust
pub enum NewCelContent {
    Empty { size: (u32, u32) },   // image cel; tilemap cels are created by cmd:tilemap.create
}
```

### type:CelTransferMode

- **Owner:** ASE

```rust
pub enum CelTransferMode { Move, Copy }
```

### type:CelKindTag

- **Owner:** ASE

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CelKindTag { Image, Linked, Tilemap }   // the kind of CelContent without its payload
```

### type:CelInfo

- **Owner:** ASE

```rust
pub struct CelInfo {
    pub id: Id<Cel>,
    pub layer: Id<Layer>,
    pub frame: Id<Frame>,
    pub kind: CelKindTag,
    pub position: Position,
    pub opacity: u8,
    pub z_index: i16,
    pub user_data: UserData,
    pub size: (u32, u32),             // image size, tilemap bounds (tilemap-edit.md §1.3), or the holder's size for Linked
    pub holder: Option<Id<Cel>>,      // the image cel holding the pixels of a Linked cel; None otherwise
}
```

## 9. Queries

### type:CelQuery — Payload enum of the `cel` namespace

- **Owner:** ASE

One variant per `qry:cel.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum CelQuery {
    Get { sprite: Id<Sprite>, cel: Option<Id<Cel>>, at: Option<CellRef> },
    List { sprite: Id<Sprite>, layer: Option<Id<Layer>>, frame: Option<Id<Frame>> },
}
```

### qry:cel.get — Read one cel

- **Satisfies:** REQ-ASE-472
- **Gating:** REQ-ASE-472
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, cel: Option<Id<Cel>>, at: Option<CellRef> }`: the `cel` form gives `cel`, the `at` form gives `at`.
- **Result:** `CelInfo { id, layer, frame, kind: CelKindTag, position, opacity, z_index, user_data, size: (u32, u32), holder: Option<Id<Cel>> }` where `CelKindTag` is `Image | Linked | Tilemap`, and `holder` is the image cel for a linked cel.
- **Errors:** err:sprite.not_found, err:cel.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 2 | `\+ cel.query_resolves(State, Sprite, Cel, At)` | `err:cel.not_found` | `REQ-ASE-472` |
| 3 | `true` | `ok(cel.info_of(State, Sprite, Cel, At))` | `REQ-ASE-472`, `AC-ASE-472.1` |

Exactly one of `Cel` and `At` is `Some`; with neither or both `cel.query_resolves` does not hold. `cel.query_resolves` holds when the cel `Cel` exists, or when the
crossing `At` names a layer and a frame of the sprite and holds a cel. The query never changes state.

### qry:cel.list — List cels

- **Satisfies:** REQ-ASE-472
- **Gating:** REQ-ASE-472
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, layer: Option<Id<Layer>>, frame: Option<Id<Frame>> }`.
- **Result:** `Vector<CelInfo>` sorted by frame index, then by layer depth-first order.
- **Errors:** err:sprite.not_found, err:layer.not_found, err:frame.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.known(State, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 2 | `cel.layer_missing(State, Sprite, Layer)` | `err:layer.not_found` | `REQ-ASE-472` |
| 3 | `cel.frame_missing(State, Sprite, Frame)` | `err:frame.not_found` | `REQ-ASE-472` |
| 4 | `true` | `ok(cel.list_of(State, Sprite, Layer, Frame))` | `REQ-ASE-472`, `AC-ASE-472.1` |

`cel.layer_missing` and `cel.frame_missing` are false for an absent (`None`) filter. The result is sorted as the Result line says.

### REQ-ASE-472 — Cel queries are pure and ordered

- **Statement:** Cel queries report the stored state in the order defined in this file and never change state.
- **Priority:** must

#### AC-ASE-472.1 — Query order and holder

- **Criterion:** For 500 random sprites, `qry:cel.list` returns cels sorted as stated, and every `holder` equals the holder defined by §5.1, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ase_cel_query_case, all(I, int,
        (holds(0 =< I and I + 1 < array.len(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None()))))
         => holds(ase.list_rank(sprite_of(state(Q), document(Q), sprite(Q)), array.at(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None())), I)) =< ase.list_rank(sprite_of(state(Q), document(Q), sprite(Q)), array.at(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None())), I + 1))))
        & (holds(0 =< I and I < array.len(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None()))))
           => holds(holder(array.at(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None())), I)) == ase.holder_of(sprite_of(state(Q), document(Q), sprite(Q)), id(array.at(ase.ok_value(qry:cel.list(state(Q), sprite(Q), None(), None())), I))))))).
evidence := sampled(gen.Sprite, 500).
```

## 10. Test identifiers

### REQ-ASE-460 — Cel properties are typed and bounded

- **Statement:** Cel position, opacity and z-index have the ranges of §2 and are set only by `cel.set_properties`.
- **Priority:** must

#### AC-ASE-460.1 — Bounds

- **Criterion:** Opacity 256 and z-index 32768 are refused; opacity 255 and z-index 32767 are accepted; position 65537 is refused. Checked by table test.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(cel.apply(state(ase.fixture_command("cel_properties")), replica(ase.fixture_command("cel_properties")), SetProperties(document(command(ase.fixture_command("cel_properties"))), sprite(command(ase.fixture_command("cel_properties"))), cel(command(ase.fixture_command("cel_properties"))), CelPatch(None(), Some(256), None(), None()))) == Err("cel.invalid_opacity"))
    & holds(result.is_ok(cel.apply(state(ase.fixture_command("cel_properties")), replica(ase.fixture_command("cel_properties")), SetProperties(document(command(ase.fixture_command("cel_properties"))), sprite(command(ase.fixture_command("cel_properties"))), cel(command(ase.fixture_command("cel_properties"))), CelPatch(None(), Some(255), None(), None())))))
    & holds(cel.apply(state(ase.fixture_command("cel_properties")), replica(ase.fixture_command("cel_properties")), SetProperties(document(command(ase.fixture_command("cel_properties"))), sprite(command(ase.fixture_command("cel_properties"))), cel(command(ase.fixture_command("cel_properties"))), CelPatch(None(), None(), Some(32768), None()))) == Err("cel.invalid_z_index"))
    & holds(result.is_ok(cel.apply(state(ase.fixture_command("cel_properties")), replica(ase.fixture_command("cel_properties")), SetProperties(document(command(ase.fixture_command("cel_properties"))), sprite(command(ase.fixture_command("cel_properties"))), cel(command(ase.fixture_command("cel_properties"))), CelPatch(None(), None(), Some(32767), None())))))
    & holds(cel.apply(state(ase.fixture_command("cel_properties")), replica(ase.fixture_command("cel_properties")), SetProperties(document(command(ase.fixture_command("cel_properties"))), sprite(command(ase.fixture_command("cel_properties"))), cel(command(ase.fixture_command("cel_properties"))), CelPatch(Some(Position(65537, 0)), None(), None(), None()))) == Err("cel.invalid_position")).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

### REQ-ASE-461 — Property changes are local to one cel

- **Statement:** Changing a property of one cel changes no other cel.
- **Priority:** must

#### AC-ASE-461.1 — Locality

- **Criterion:** For 500 random property patches, every cel other than the target is equal by `PartialEq` before and after.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, ase_command_case,
        holds(map.remove(cels(ase.after(K)), cel(command(K))) == map.remove(cels(ase.before(K)), cel(command(K))))).
evidence := sampled(gen.PropertyPatch, 500).
```

### TEST-ASE-461 — Z-index total order
- **Verifies:** AC-ASE-462.1
- **Method:** 1000 random sibling lists against the sort.

### TEST-ASE-469 — Tilemap cel tileset rule
- **Verifies:** AC-ASE-470.2
- **Method:** 300 random tilemap moves and copies across two tilesets with the validator after each command.

### TEST-ASE-462 — Creation rules
- **Verifies:** AC-ASE-463.1
- **Method:** 500 random sprites with flags against the reference rules.

### TEST-ASE-463 — Linking pixel preservation
- **Verifies:** AC-ASE-464.1, AC-ASE-464.2, AC-ASE-465.1
- **Method:** 300 link commands and cross-layer refusal; 500 random commands checking INV-ASE-402.

### TEST-ASE-464 — Unlink and re-homing
- **Verifies:** AC-ASE-466.1, AC-ASE-467.1
- **Method:** 300 unlink cases and 500 holder removals with pixel comparison.

### TEST-ASE-465 — Create and delete
- **Verifies:** AC-ASE-468.1, AC-ASE-469.1
- **Method:** 500 creates and 500 deletes with set and equality checks.

### TEST-ASE-466 — Move and copy
- **Verifies:** AC-ASE-470.1, AC-ASE-471.1
- **Method:** 500 moves and 300 copies with isolation edits.

### TEST-ASE-467 — Cel queries
- **Verifies:** AC-ASE-472.1, AC-ASE-461.1
- **Method:** 500 random sprites for ordering and holder; 500 patches for locality.

### TEST-ASE-468 — Cel property bounds
- **Verifies:** AC-ASE-460.1
- **Method:** Table test of the bound values listed in the criterion.

### TEST-ASE-460 — Cel property round trip and range
- **Verifies:** AC-ASE-460.1, AC-ASE-461.1
- **Method:** Table test on the bounds of position, opacity and z-index, plus the locality property test.

## 11. Limits

| Quantity | Limit | Error |
|---|---|---|
| Cels per sprite | 1,000,000 | `err:cel.limit_exceeded` |
| Image cel area | 16,777,216 pixels (4096 x 4096) | `err:cel.invalid_size` |
| Targets of one `cel.link` | 65536 | `err:cel.limit_exceeded` |
| Cells of one `cel.delete` | 100000 | `err:cel.limit_exceeded` |

## Generated cases of the criteria

The generated cases of the criteria of this file: each is the value a generator produces, with the parts its blocks read by accessor.

### type:AseCelQueryCase

- **Owner:** ASE

```rust
/// A sprite of a state, queried by `qry:cel.list`.
pub struct AseCelQueryCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
}
```


### type:AseCopyEditCase

- **Owner:** ASE

```rust
/// A cel copy and the pixel edit made to the copy afterwards.
pub struct AseCopyEditCase {
    pub state: AppState,
    pub command: Command,
    pub edit: Command,
}
```


### type:AseUnlinkEditCase

- **Owner:** ASE

```rust
/// An unlink and the pixel edit made to the unlinked cel afterwards.
pub struct AseUnlinkEditCase {
    pub state: AppState,
    pub command: Command,
    pub edit: Command,
}
```


### type:AseSiblingListCase

- **Owner:** ASE

```rust
/// The z-indices of a list of sibling cels, in list order.
pub struct AseSiblingListCase {
    pub zs: Vec<i32>,
}
```
