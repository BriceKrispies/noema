# Pure state functions of the sprite structure (PXL part C)

Owner: PXL (part C). Defines the two pure state functions that `cmd:bake.raster_detach` (EDIT, `editor/non-destructive/bake.md` §6, ADR-0520)
calls inside its own transition: `sprite_add_raster_layer` and `sprite_write_cel`. Handlers never call other top-level handlers
(`architecture/transition.md` §2.2) and nested transactions are forbidden (ADR-0101), so EDIT cannot invoke `cmd:layer.create` or
`cmd:cel.create`. The two functions are the bodies those commands call (`layers.md` §2 and `cels.md` §6), so the commands and the functions
cannot disagree. This resolves DEF-PXL-R7-870.

The functions are not commands. They have no undo entry, no surface and no payload of their own; the transition that calls them owns the
undo step. They take the `ProjectState` by reference, return a new `ProjectState` on success and never change their input.

## 1. Shared rules

- **Sprite lookup.** The sprite is found by its id among the sprites of every document of every project in the state. Sprite ids are
  allocated from the global counters of `ProjectState` (DATA `identity.md` §4), so one id names at most one sprite. An absent sprite is
  `err:sprite.not_found`.
- **Ids.** Every new id is allocated with `alloc_authored::<T>(project, replica)` (DATA `data-model/identity.md` §4.1). The counter of
  `replica` is advanced in the returned state. The `replica` is the replica of the command envelope of the calling transition. When the
  counter is `u64::MAX`, the function returns `PxlError::IdExhausted` (`err:validate.id_exhausted`, DATA).
- **Check order.** The checks of each function run in the order given in its section; the first failing check returns its code. Every check
  runs before any allocation, so a refused call allocates nothing.
- **Atomicity.** A returned `Err` means no new state exists. An `Ok` state contains every change of the call and nothing else.

## 2. Error type

### type:PxlError — Error enum of the pure state functions

- **Owner:** PXL

```rust
/// Typed error of the PXL pure state functions. Each variant maps one-to-one onto the code in its comment.
/// The details of each code are the fields that `structure/errors.md` lists for that code.
pub enum PxlError {
    SpriteNotFound,              // err:sprite.not_found
    LayerNotFound,               // err:layer.not_found
    FrameNotFound,               // err:frame.not_found
    LayerInvalidName,            // err:layer.invalid_name
    LayerLimitExceeded,          // err:layer.limit_exceeded
    LayerLocked,                 // err:layer.locked
    CelExists,                   // err:cel.exists
    CelWrongLayerKind,           // err:cel.wrong_layer_kind
    CelInvalidSize,              // err:cel.invalid_size
    CelInvalidPosition,          // err:cel.invalid_position
    CelLimitExceeded,            // err:cel.limit_exceeded
    SpritePixelBudgetExceeded,   // err:sprite.pixel_budget_exceeded
    RasterModeMismatch,          // err:raster.mode_mismatch (RAS)
    IdExhausted,                 // err:validate.id_exhausted (DATA)
}
```

The codes `err:sprite.not_found`, `err:layer.invalid_name`, `err:layer.limit_exceeded`, `err:cel.invalid_size`, `err:cel.limit_exceeded`
and `err:sprite.pixel_budget_exceeded` are the six codes named by DEF-PXL-R7-870 and by `bake.md` §6. The other codes are the exact set
the functions can return; §3 and §4 list which of them each function returns. `bake.md` §6 must list the union that the EDIT
handler passes through unchanged (see `structure/_interfaces.md`, Provides).

## 3. sprite_add_raster_layer

```rust
pub fn sprite_add_raster_layer(
    project: &ProjectState,
    replica: ReplicaId,
    sprite: Id<Sprite>,
    name: LayerName,
) -> Result<(ProjectState, Id<Layer>), PxlError>;
```

`replica` is added to the signature named in DEF-PXL-R7-870 because `alloc_authored` needs it. It is the only change of signature.

**Effect.** Adds one plain image layer at the top of `Sprite.root_layers` (`LayerPlacement::Root { above: None }`), so that it is drawn
above every other layer of the stack. The layer has kind `Image`, `opacity` 255, `blend` `BlendMode::Normal`, `background_colour` `None`,
no children, empty user data and these flags: `visible` true; `locked`, `movement_locked`, `background`, `reference`,
`prefer_linked_cels`, `continuous`, `collapsed` and `derived` all false. It has no cels; the calling transition writes its pixels with
`sprite_write_cel`.

**Checks, in order.**

1. The sprite exists (§1). Otherwise `err:sprite.not_found`.
2. `name` satisfies the name rule of `types.md` §5.1: 1 to 128 bytes of UTF-8, no control character, not empty after trimming ASCII
   whitespace. Otherwise `err:layer.invalid_name`.
3. The sprite holds fewer than 4096 layers counting groups (REQ-PXL-411). Otherwise `err:layer.limit_exceeded`.
4. `id = alloc_authored::<Layer>(project, replica)`. Its `IdExhausted` error is returned as `PxlError::IdExhausted`.

**Result.** `(new_state, layer_id)`. The new state equals the state that `cmd:layer.create` produces for the payload `kind = Image`,
`placement = Root { above: None }`, the flags above and `opacity = 255`, `blend = Normal` (`layers.md` §2).

**Errors.** `err:sprite.not_found`, `err:layer.invalid_name`, `err:layer.limit_exceeded`, `err:validate.id_exhausted`.

## 4. sprite_write_cel

```rust
pub fn sprite_write_cel(
    project: &ProjectState,
    replica: ReplicaId,
    sprite: Id<Sprite>,
    layer: Id<Layer>,
    frame: Id<Frame>,
    origin: Position,
    pixels: PixelBuffer,
) -> Result<(ProjectState, Id<Cel>), PxlError>;
```

`replica` is added for the same reason as in §3. `PixelBuffer` is RAS's type (`raster/compositing.md`); `Position` is `types.md` §6.

**Effect.** Creates one image cel at the crossing of `layer` and `frame` whose content is `CelContent::Image(pixels)`, `position` `origin`,
`opacity` 255, `z_index` 0 and empty user data, and returns its id. The cel is independent (not linked). This is the state that
`cmd:cel.create` with `NewCelContent::Empty { size }` produces followed by the write of `pixels` into that cel, with `size` equal to the
size of `pixels` (`cels.md` §6).

**Checks, in order.**

1. The sprite exists (§1). Otherwise `err:sprite.not_found`.
2. `layer` is a layer of the sprite. Otherwise `err:layer.not_found`.
3. `layer` is an image layer and is not the background layer (`layers.md` §3: the background is written only by the fill that
   `cmd:cel.create` makes). Otherwise `err:cel.wrong_layer_kind`.
4. `layer` is not locked. A `movement_locked` layer is written, because movement does not restrict pixels (`types.md` §5, `LayerFlags`).
   Otherwise `err:layer.locked`.
5. `frame` is a frame of the sprite. Otherwise `err:frame.not_found`.
6. No cel occupies the crossing of `layer` and `frame`. Otherwise `err:cel.exists`.
7. `pixels.width` and `pixels.height` are each 1 to 65535 and their product is at most 16,777,216. Otherwise `err:cel.invalid_size`.
8. Both components of `origin` are in `-65536..=65536`. Otherwise `err:cel.invalid_position`.
9. `pixels.mode` equals the colour mode of the sprite. Otherwise `err:raster.mode_mismatch`.
10. The sprite holds fewer than 1,000,000 cels after the call (`cels.md` §11). Otherwise `err:cel.limit_exceeded`.
11. The authored pixel total of the sprite after the call is at most 67,108,864 (REQ-PXL-499). Otherwise `err:sprite.pixel_budget_exceeded`.
12. `id = alloc_authored::<Cel>(project, replica)`. Its `IdExhausted` error is returned as `PxlError::IdExhausted`.

**Result.** `(new_state, cel_id)`.

**Errors.** `err:sprite.not_found`, `err:layer.not_found`, `err:cel.wrong_layer_kind`, `err:layer.locked`, `err:frame.not_found`,
`err:cel.exists`, `err:cel.invalid_size`, `err:cel.invalid_position`, `err:raster.mode_mismatch`, `err:cel.limit_exceeded`,
`err:sprite.pixel_budget_exceeded`, `err:validate.id_exhausted`.

## 5. Relation to the commands

- `cmd:layer.create` with `kind = Image`, `placement = Root { above: None }` and the flags of §3 calls `sprite_add_raster_layer` after its
  own payload checks (`layers.md` §2). Any other placement or kind is handled by the command alone.
- `cmd:cel.create` with `NewCelContent::Empty { size }` on a non-background image layer makes the state of §4 for a transparent buffer of
  `size` (`cels.md` §6). The command's own check of `size` is the check of §4 step 7; no other check differs.
- **Background layer.** The two differ on a background layer on purpose. `cmd:cel.create` accepts a background layer and fills the cel with
  `Layer.background_colour`, opaque (`cels.md` §6). `sprite_write_cel` refuses it with `err:cel.wrong_layer_kind` (§4 step 3), because
  EDIT writes only to the plain layer that `sprite_add_raster_layer` made. The equality of REQ-PXL-579 therefore holds for every layer
  except a background layer, and AC-PXL-579.1 draws its layers from the non-background layers.

## 6. Requirement

### REQ-PXL-579 — Pure state functions for raster detach

- **Statement:** `sprite_add_raster_layer` and `sprite_write_cel` return the state that the matching command produces (§5) and refuse every
  other input with exactly the codes of §3 and §4, leaving the input state unchanged.
- **Priority:** must

#### AC-PXL-579.1 — Function state equals command state

- **Criterion:** For 500 random sprites with up to 50 layers and random valid names (a sprite may hold a background layer, which `sprite_write_cel` never targets in this AC), `sprite_add_raster_layer` returns a state equal by
  `PartialEq` to the state of `cmd:layer.create` with the payload of §5, and for 500 random valid buffers and origins `sprite_write_cel`
  returns a state equal by `PartialEq` to the state of `cmd:cel.create` with `NewCelContent::Empty { size }` followed by the write of the
  pixels into that cel, on a non-background image layer chosen at random; on a background layer the function returns
  `err:cel.wrong_layer_kind` and the input state is unchanged. Zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_raster_layer_case,
        holds(case(sprite_add_raster_layer(project(state(S)), replica(S), sprite(S), name(S)),
                   [ Ok(R) => case(cmd:layer.create(document(S), sprite(S), Image(), name(S), Root(None()), LayerFlags(true, false, false, false, false, false, false, false, false), 255, Normal(), replica(S), state(S)),
                                   [ Ok(Q) => fst(R) == project(fst(Q)), Err(_) => false ])
                   , Err(_) => false ])))
    & all(B, pxl_write_cel_case,
        holds(case(sprite_write_cel(project(state(B)), replica(B), sprite(B), layer(B), frame(B), origin(B), pixels(B)),
                   [ Ok(R) => case(cmd:cel.create(document(B), sprite(B), layer(B), frame(B), origin(B), Empty((width(pixels(B)), height(pixels(B)))), replica(B), state(B)),
                                   [ Ok(Q) => fst(R) == project(cel.written_state(fst(Q), document(B), sprite(B), snd(R), pixels(B))), Err(_) => false ])
                   , Err(_) => false ])))
    & all(B, pxl_background_write_case,
        holds(sprite_write_cel(project(state(B)), replica(B), sprite(B), layer(B), frame(B), origin(B), pixels(B)) == Err("cel.wrong_layer_kind"))).
evidence := [sampled(gen.RasterLayerCase, 500), sampled(gen.WriteCelCase, 500), sampled(gen.BackgroundWriteCase, 500)].
```

#### AC-PXL-579.2 — Each refusal leaves the input unchanged

- **Criterion:** For each code of §3 and §4 a fixture triggers it through the function, the function returns `Err` with the variant of
  §2 for that code, and the input `ProjectState` is equal by `PartialEq` to its value before the call. A fixture with an id counter at
  `u64::MAX` returns `PxlError::IdExhausted`. Zero tolerance.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, pxl_error, holds(pxl.refusal_call(E) == Err(pxl.error_code(E))))
    & holds(sprite_add_raster_layer(project(state(pxl.counter_max_fixture())), replica(pxl.counter_max_fixture()), sprite(pxl.counter_max_fixture()), name(pxl.counter_max_fixture())) == Err("validate.id_exhausted")).
evidence := [exhaustive, concrete].
```

### TEST-PXL-579 — Raster detach state functions

- **Verifies:** AC-PXL-579.1, AC-PXL-579.2
- **Method:** property tests for AC-PXL-579.1 and one unit fixture per code for AC-PXL-579.2, in the PXL structure test crate.
