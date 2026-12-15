# Derived layers: the flag, the command that creates one, and its errors

Owner: PXL (Part B). Namespace `image`. This file defines how an image layer of a sprite becomes a derived layer, which
command creates it, what it holds per frame, and the codes it returns. It answers the request of REN
(`rendering/camera.md` §5.4 rule 3, `rendering/_interfaces.md`, DEF-PXL-R4-421): `render.binding_create` refuses a sprite with
no derived layer, so a sprite that is to be bound gets its derived layer from this command first. The rules for what every
other writing command does with a derived layer are `index.md` §13 and ADR-0486; they are not repeated here. Requirement
REQ-PXL-262, test TEST-PXL-227 and the command below are defined in this file.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-262 | A derived layer is created by one command and has a fixed shape |
| Command | cmd:image.create_derived_layer | Create the derived image layer of a sprite |
| Test | TEST-PXL-227 | Verification of AC-PXL-262.1 to AC-PXL-262.3 |

## 2. The derived flag

A **derived layer** is an image layer whose `LayerFlags.derived` is true. The flag is a field of Part C's `type:LayerFlags`
(`structure/types.md`), requested of Part C as DEF-PXL-R5-435. It is set only by `cmd:image.create_derived_layer`: the layer
patch of `cmd:layer.set_properties` cannot set or clear it, and `cmd:layer.create` always creates a layer with it false. A
layer that has the flag is of kind `Image`, never a group or tilemap, and it is never a reference layer.

Existence is not tied to a binding. The layer exists before the binding, because `render.binding_create` requires it
(`camera.md` §5.4 rule 3); from the moment it exists every rule of `index.md` §13 applies to the sprite, whether or not a
binding references it. A derived layer is removed with `cmd:layer.delete` (Part C), which is the only way to make the sprite
resizable again.

## 3. What the layer holds

| Property | Value |
|---|---|
| Kind | `Image` |
| Name | the payload `name`, default `Render` (1 to 128 bytes, `structure/types.md` §5.1) |
| Placement | the top of the root layer list |
| Visible, locked | visible true, locked true (a derived layer is read-only, REQ-PXL-213) |
| Opacity, blend | 255, `Normal` |
| Cels | one cel for every frame of the sprite, each `CelContent::Image` of the canvas size, every pixel transparent, position `(0, 0)`, opacity 255, `z_index` 0, empty user data |

The cels carry no render. The render of frame `f` stays in the derived store under the request hash of
`rendering/camera.md` §5.1, and no pixel of it is written into an PXL cel. The cels exist so that the layer has a cel at every
frame, and so that a frame inserted later gets one by the rules of `structure/cels.md` §4. The transparent canvas-size cel is
the placeholder the viewport draws the stored render over.

## 4. Command

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.command_work_per_cel_max` | `16777216` | pixels per cel in scope | `REQ-PXL-258` |


### cmd:image.create_derived_layer — Create the derived layer

- **Satisfies:** REQ-PXL-262, REQ-PXL-257, REQ-PXL-258
- **Gating:** REQ-PXL-257, REQ-PXL-258, REQ-PXL-262
- **Effects:** none
- **Limits:** limit.command_work_per_cel_max, limit.layer_count_max
- **Payload:** `ImageCreateDerivedLayer { document: Id<Document>, sprite: Id<Sprite>, name: Option<LayerName> }`.
- **Result:** `LayerReceipt` (`structure/layers.md`): the new layer, its parent (`None`) and its index.
- **Errors:** err:image.target_not_found, err:image.derived_layer_exists, err:image.work_limit_exceeded, err:layer.invalid_name, err:layer.limit_exceeded. The layer errors are those of `cmd:layer.create` (`structure/layers.md`); they are checked before any cel is made.
- **Undo:** Undoable, one entry (REQ-PXL-257): undo removes the layer and its cels, and redo recreates them with the same ids.
- **Surfaces:** UI: the add action of the render bindings panel creates the layer when the chosen sprite has none, in the same
  history entry as the binding it precedes; MCP tool `image_create_derived_layer`; CLI `eidovra image create-derived-layer`.

**Semantics.** The command refuses a sprite that already has a derived layer with `err:image.derived_layer_exists`. The
sprite is then unchanged. The work bound is the sprite's `canvas area × frame count` pixels against `MAX_COMMAND_WORK`
(`color-image/canvas-and-size.md` §8), checked before any cel is made. The command is not a whole-sprite writing command of
`index.md` §13: it adds a layer and changes no existing cel, so it is allowed on a sprite with tilemap layers and on a sprite
that is bound.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:image.target_not_found` | `REQ-PXL-262` |
| 2 | `sprite.has_derived(State, Document, Sprite)` | `err:image.derived_layer_exists` | `REQ-PXL-262`, `AC-PXL-262.2` |
| 3 | `sprite.canvas_area(State, Document, Sprite) * frame.count(State, Document, Sprite) > limit.command_work_per_cel_max * frame.count(State, Document, Sprite)` | `err:image.work_limit_exceeded` | `REQ-PXL-258` |
| 4 | `derived.name_invalid(Name)` | `err:layer.invalid_name` | `REQ-PXL-415` |
| 5 | `sprite.layer_count(State, Document, Sprite) >= limit.layer_count_max` | `err:layer.limit_exceeded` | `REQ-PXL-411` |
| 6 | `true` | `ok(derived.created_state(State, Document, Sprite, Name), derived.receipt(State, Document, Sprite, Name), [])` | `REQ-PXL-262`, `AC-PXL-262.1` |

The rows follow the order the Semantics paragraph states (derived layer exists, then the work bound), with the layer checks of `cmd:layer.create` after them, as the Errors line lists them. Row 3 is the work bound of `color-image/canvas-and-size.md` §8: `MAX_COMMAND_WORK` is `limit.command_work_per_cel_max` for each cel in scope, and this command creates one cel per frame. `Name` defaults to `Render` (§3).

## 5. Error codes

| Code | Meaning | Returned by |
|---|---|---|
| `err:image.derived_layer_exists` | The sprite already has an image layer with the derived flag. | `image.create_derived_layer` |

The codes `err:image.target_not_found` and `err:image.work_limit_exceeded` are those of `errors.md` §4.

## 6. Requirements

### REQ-PXL-262 — A derived layer is created by one command and has a fixed shape

- **Statement:** `cmd:image.create_derived_layer` creates the derived layer of a sprite with the properties of §3, and
  `render.binding_create` on a sprite with no such layer is refused until the command has run.
- **Priority:** must

#### AC-PXL-262.1 — The created layer has the stated shape

- **Criterion:** For 200 random sprites with no derived layer, 1 to 32 frames and any colour mode, the command adds exactly
  one layer, which has kind `Image`, `derived` true, visible, locked, opacity 255, blend `Normal`, the default name `Render`
  when `name` is `None`, the top root position, and one cel per frame that is a canvas-size transparent image at `(0, 0)`;
  no existing layer or cel changes; zero mismatches.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(command(K) == ImageCreateDerivedLayer(document(command(K)), sprite(command(K)), None()))
        => all(L, layer, holds(L == pxl.top_root_layer(pxl.after(K))) =>
              (holds(array.len(layers(pxl.after(K))) == array.len(layers(pxl.before(K))) + 1)
               & holds(map.remove(layers(pxl.after(K)), id(L)) == layers(pxl.before(K)))
               & holds(pxl.cels_not_on(cels(pxl.after(K)), id(L)) == cels(pxl.before(K)))
               & holds(kind(L) == Image() and derived(flags(L)) and visible(flags(L)) and locked(flags(L))
                       and opacity(L) == 255 and blend(L) == Normal() and name(L) == LayerName("Render"))
               & all(F, id(frame), holds(sprite.has_frame(F, pxl.before(K))) =>
                   holds(array.len(array.filter(cel.on_crossing(id(L), F), map.values(cels(pxl.after(K))))) == 1
                         and content(pxl.cel_at(pxl.after(K), id(L), F)) == Image(cel.fill(L, colour_mode(pxl.before(K)), size(pxl.before(K))))
                         and position(pxl.cel_at(pxl.after(K), id(L), F)) == Position(0, 0)))))).
evidence := sampled(gen.CreateDerivedLayer, 200).
```

#### AC-PXL-262.2 — Second creation is refused

- **Criterion:** For 200 random sprites that already have a derived layer, the command returns `err:image.derived_layer_exists`
  and the sprite is bit-identical; undo of a successful creation restores the sprite value exactly; zero mismatches.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(sprite.has_derived(state(K), document(command(K)), sprite(command(K))))
        => (holds(cmd.apply(state(K), command(K)) == Err("image.derived_layer_exists"))
            & holds(pxl.after(K) == pxl.before(K))))
    & all(K, pxl_command_case,
        holds(\+ sprite.has_derived(state(K), document(command(K)), sprite(command(K))))
        => holds(sprite_of(cmd.next(cmd:history.undo(document(command(K)), actor(K), cmd.after(state(K), command(K)))), document(command(K)), sprite(command(K))) == pxl.before(K))).
evidence := [sampled(gen.CreateDerivedLayerRefused, 200), sampled(gen.CreateDerivedLayer, 200)].
```

#### AC-PXL-262.3 — Binding needs the layer

- **Criterion:** With a sprite that has no derived layer, `render.binding_create` returns `err:render.sprite_layer_missing`
  and the document is unchanged. After `cmd:image.create_derived_layer` on the same sprite, the same `render.binding_create`
  does not return that error. The check runs for a Scene source and an Asset source, 2 of 2 cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-without-derived-layer", Scene()), fixture("sprite-without-derived-layer", Asset())].
do := [cmd:render.binding_create, cmd:image.create_derived_layer, cmd:render.binding_create].
expect := [first_result == Err("render.sprite_layer_missing"), document_after_first == document_before, third_result \== Err("render.sprite_layer_missing"), passing_cases == 2].
```

## 7. Testing requirements

### TEST-PXL-227 — Verification of AC-PXL-262.1, AC-PXL-262.2, AC-PXL-262.3

- **Verifies:** AC-PXL-262.1, AC-PXL-262.2, AC-PXL-262.3
- **Method:** property test of the created shape against §3; unit test of the refusal and of undo; integration test with
  `render.binding_create` before and after the command (`rendering/camera.md` AC-REN-053.2 case d).
