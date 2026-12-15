# Parity gaps: transfer between documents, new sprite from selection, colour profile assignment and conversion

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-811 to REQ-PXL-816 and TEST-PXL-811 to TEST-PXL-816. Decisions: ADR-1153.
Commands are in the `sprite` and `clipboard` namespaces (contracts §9.1). Every command carries its document ids (rulings R3.6).

Sources, fetched 2026-12-07: the pixel editor Animation page (https://www.pixel-editor.org/docs/animation/) lists "Copy frames", "cels", "Move frames or cels" and "Copy
layers/frames/cels between files" as separate operations and describes none of them. The Selecting page (https://www.pixel-editor.org/docs/selecting/) does not mention
New Sprite from Selection, so its behaviour and chord here come from the parity matrix entry (Ctrl+Alt+N) and are Eidovra decisions. The Color Profile page
(https://www.pixel-editor.org/docs/color-profile/) says only that the profile of the current sprite can be assigned or converted from Sprite Properties.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-811 | Transfer frames, layers or cels from one document to another |
| Requirement | REQ-PXL-812 | Id remapping and link handling of a transfer |
| Requirement | REQ-PXL-813 | Transfer is one target history entry and leaves the source unchanged |
| Requirement | REQ-PXL-814 | New sprite from selection |
| Requirement | REQ-PXL-815 | Assign a colour profile |
| Requirement | REQ-PXL-816 | Convert to a colour profile |
| Command | cmd:sprite.transfer | Copy frames, layers or cels into another sprite |
| Command | cmd:clipboard.new_sprite_from_selection | Create a document from the selected pixels |
| Command | cmd:sprite.assign_profile | Set the colour profile without changing pixels |
| Command | cmd:sprite.convert_profile | Set the colour profile and convert every pixel |
| Type | type:TransferItems | What is transferred |
| Type | type:TransferReceipt | Ids created in the target |
| Type | type:ColourProfile | The assignable profiles |

## 2. Transfer between documents

### 2.1 Types

#### type:TransferItems

- **Owner:** PXL

```rust
pub enum TransferItems {
    Frames(Vec<Id<Frame>>),                 // source frames, 1 to 4096; the cels of every source layer on them
    Layers(Vec<Id<Layer>>),                 // source layers, 1 to 256, with all their cels
    Cels(Vec<(Id<Layer>, Id<Frame>)>),      // source cels, 1 to 4096
}
```

#### type:TransferReceipt

- **Owner:** PXL

```rust
pub struct TransferReceipt {
    pub frames: Vec<Id<Frame>>,             // created target frames, in target order
    pub layers: Vec<Id<Layer>>,             // created target layers, bottom to top
    pub cels: Vec<(Id<Layer>, Id<Frame>)>,  // created target cels, sorted by layer order then frame position
}
```

**Decision predicates of §2 and §4.** `transfer.frame_missing(State, SourceDocument, SourceSprite, TargetSprite, Items, AfterFrame)` holds when a source frame named by `Items`, or the frame `AfterFrame` in the target, is not in its sprite. `transfer.layer_missing(State, SourceDocument, SourceSprite, Items)` and `transfer.cel_missing(State, SourceDocument, SourceSprite, Items)` hold when a source layer or cel named by `Items` is not in the source. `transfer.item_count_invalid(Items)` holds when the list of `Items` is empty or longer than the limit of its variant (`TransferItems`, §2.1). `transfer.mode_differs(State, SourceSprite, TargetSprite)` and `transfer.palette_differs(State, SourceSprite, TargetSprite)` are the compatibility checks of §2.2 item 2. `transfer.tilemap_in_items(State, SourceSprite, Items)` holds when a transferred layer or cel is on a Tilemap layer. `transfer.target_layer_refused(State, TargetSprite, Items)` is the layer-matching refusal of §2.2 item 3. `transfer.target_frame_missing(State, TargetSprite, AfterFrame, Items)` is the frame-position refusal of §2.2 items 5 and 6. `transfer.frame_limit_exceeded`, `transfer.layer_limit_exceeded` and `transfer.cel_limit_exceeded` hold when the target after the transfer would exceed the limit of `structure/` for its kind (§2.2 item 8). `transfer.authored_after(State, TargetSprite, Items)` is the authored pixel total of the target after the transfer. `profile.gamma_invalid(Profile, Max)` holds when Profile is `Srgb { gamma: Some(q) }` and `q` is below 1 or above `Max`. `profile.unsupported_class(Profile)` holds when the gamma of Profile is not one of the three 16.16 values of §4 (1.0, 1.8 and 2.2); a profile without a gamma is of class sRGB and is supported. `sprite.profile_of(State, Document, Sprite)` is the profile stored on the sprite. The document and sprite checks come first, because the other checks read the documents and sprites they name.

### cmd:sprite.transfer — Copy frames, layers or cels into another sprite

- **Satisfies:** REQ-PXL-811, REQ-PXL-812, REQ-PXL-813
- **Gating:** REQ-PXL-497, REQ-PXL-811, REQ-PXL-812, REQ-PXL-813
- **Effects:** none
- **Limits:** limit.authored_pixels_max
- **Payload:** `SpriteTransfer { source_document: Id<Document>, source_sprite: Id<Sprite>, target_document: Id<Document>, target_sprite: Id<Sprite>, items: TransferItems, after_frame: Option<Id<Frame>>, above_layer: Option<Id<Layer>> }`. `after_frame` places created frames after that target frame (`None`: at the start) for `Frames`, and names the first target frame that receives cels for `Cels` (`None`: the first frame). `above_layer` places created layers above that target layer in its parent (`None`: top of the root) for `Layers`.
- **Result:** `TransferReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.not_found, err:layer.not_found, err:cel.not_found, err:sprite.transfer_empty, err:sprite.transfer_same_sprite, err:sprite.transfer_mode_mismatch, err:sprite.transfer_palette_mismatch, err:sprite.transfer_tilemap_unsupported, err:sprite.transfer_target_layer_refused, err:sprite.transfer_frame_missing, err:frame.limit_exceeded, err:layer.limit_exceeded, err:cel.limit_exceeded, err:sprite.pixel_budget_exceeded
- **Undo:** Undoable as one entry of the target document's history, label "Transfer" (class Edit); the source document has no entry.
- **Surfaces:** UI: Copy in the timeline of one document and Paste in the timeline of another (frame, layer and cel selections of `timeline/index.md`; menu row `ui:menu.sprite.transfer_from_document`); MCP tool `sprite_transfer`; CLI `eidovra sprite transfer`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, SourceDocument)) or (\+ open_document.exists(State, TargetDocument))` | `err:document.not_found` | `REQ-PXL-811`, `REQ-PXL-497` |
| 2 | `(\+ sprite.exists(State, SourceDocument, SourceSprite)) or (\+ sprite.exists(State, TargetDocument, TargetSprite))` | `err:sprite.not_found` | `REQ-PXL-811` |
| 3 | `transfer.frame_missing(State, SourceDocument, SourceSprite, TargetSprite, Items, AfterFrame)` | `err:frame.not_found` | `REQ-PXL-811` |
| 4 | `transfer.layer_missing(State, SourceDocument, SourceSprite, Items)` | `err:layer.not_found` | `REQ-PXL-811` |
| 5 | `transfer.cel_missing(State, SourceDocument, SourceSprite, Items)` | `err:cel.not_found` | `REQ-PXL-811` |
| 6 | `transfer.item_count_invalid(Items)` | `err:sprite.transfer_empty` | `REQ-PXL-811` |
| 7 | `SourceSprite == TargetSprite` | `err:sprite.transfer_same_sprite` | `REQ-PXL-811` |
| 8 | `transfer.mode_differs(State, SourceSprite, TargetSprite)` | `err:sprite.transfer_mode_mismatch` | `REQ-PXL-811` |
| 9 | `transfer.palette_differs(State, SourceSprite, TargetSprite)` | `err:sprite.transfer_palette_mismatch` | `REQ-PXL-811` |
| 10 | `transfer.tilemap_in_items(State, SourceSprite, Items)` | `err:sprite.transfer_tilemap_unsupported` | `REQ-PXL-811` |
| 11 | `transfer.target_layer_refused(State, TargetSprite, Items)` | `err:sprite.transfer_target_layer_refused` | `REQ-PXL-811`, `REQ-PXL-812` |
| 12 | `transfer.target_frame_missing(State, TargetSprite, AfterFrame, Items)` | `err:sprite.transfer_frame_missing` | `REQ-PXL-811` |
| 13 | `transfer.frame_limit_exceeded(State, TargetDocument, TargetSprite, Items)` | `err:frame.limit_exceeded` | `REQ-PXL-811` |
| 14 | `transfer.layer_limit_exceeded(State, TargetDocument, TargetSprite, Items)` | `err:layer.limit_exceeded` | `REQ-PXL-811` |
| 15 | `transfer.cel_limit_exceeded(State, TargetDocument, TargetSprite, Items)` | `err:cel.limit_exceeded` | `REQ-PXL-811` |
| 16 | `transfer.authored_after(State, TargetSprite, Items) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 17 | `true` | `ok(transfer.target_state(State, TargetDocument, TargetSprite, Items, AfterFrame, AboveLayer), transfer.receipt(State, TargetDocument, TargetSprite, Items, AfterFrame, AboveLayer), [])` | `REQ-PXL-811`, `REQ-PXL-813` |

### 2.2 Semantics

1. **Same sprite.** When the source and target sprite are the same, the command returns `err:sprite.transfer_same_sprite`; moving and copying inside one sprite are `cmd:frame.duplicate`, `cmd:frame.move`, `cmd:cel.move` and `cmd:layer.duplicate`.
2. **Compatibility.** The colour modes of the two sprites must be equal (`err:sprite.transfer_mode_mismatch`), and for Indexed sprites the two palettes must be equal in length and entries and the transparent indices equal (`err:sprite.transfer_palette_mismatch`). Source layers of kind Tilemap, and cels on them, are refused (`err:sprite.transfer_tilemap_unsupported`). Transfer between two projects is allowed: it copies pixels only.
3. **Layer matching (Frames and Cels).** Each source layer that has a transferred cel is matched to a target layer with the same kind and the same path of names (the names of its groups from the root, then its own name); the first match in depth-first bottom-to-top order wins. An unmatched source layer is created at the top of the target root with the source's name, kind, visibility, opacity, blend mode, flags and user data (Background flag cleared). A matched target layer that is locked, a derived layer, or the Background layer when the source layer is not Background, is refused with `err:sprite.transfer_target_layer_refused`.
4. **Frames.** Created frames take the source durations and user data. They are inserted at the place `after_frame` states. Every source layer's cel on a transferred frame becomes a cel on the matched layer and the created frame. Existing target cels are unaffected, because created frames start empty.
5. **Layers.** Created layers copy the whole layer value (group children included, in order). Source frame position `k` maps to target frame position `k`; a source cel on a position beyond the target's frame count refuses with `err:sprite.transfer_frame_missing` before anything is written.
6. **Cels.** Source cels land on the target frames from `after_frame`, in source frame order, one target frame per distinct source frame position; a missing target frame refuses with `err:sprite.transfer_frame_missing`. A landing on an existing target cel replaces that cel's content (one entry covers the replacement).
7. **Not transferred.** Tags, slices, guides, grid, the palette, the mask and tilesets are not copied.
8. **Limits.** The target limits of `structure/` apply after the transfer (frames, layers, cels, pixel budget); a violated one refuses the whole command with its existing code and no change.

### 2.3 Id remapping (REQ-PXL-812)

Every created frame, layer and cel gets a fresh id from the authored id allocator (contracts §6.2), allocated in this order: frames by ascending source position, then layers
depth-first bottom to top in source order, then cels sorted by source layer order then source frame position. The same input state and envelope therefore give the same
ids. Linked cels: a source cel linked to a holder that is also transferred is re-pointed to the created holder; a linked cel whose holder is not transferred becomes an
independent cel with a copy of the holder's image. Source ids are never reused in the target.

## 3. New sprite from selection

### type:ClipboardCommand — Payload enum of the `clipboard` namespace

- **Owner:** PXL

One variant per `cmd:clipboard.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ClipboardCommand {
    NewSpriteFromSelection { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame> },
    Copy { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget },
    Cut { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget },
    CopyMerged { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame> },
    Paste { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, position: Option<(i32, i32)> },
    PasteAsNewLayer { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame>, position: Option<(i32, i32)> },
    PasteAsNewSprite,
    LayerFromSelection { document: Id<Document>, sprite: Id<Sprite>, target: CelTarget, cut: bool },
    ImportSystem { width: u32, height: u32, rgba: Vec<u8> },
}
```

### cmd:clipboard.new_sprite_from_selection — Create a document from the selected pixels

- **Satisfies:** REQ-PXL-814
- **Gating:** REQ-PXL-814
- **Effects:** none
- **Limits:** none
- **Payload:** `NewSpriteFromSelection { document: Id<Document>, sprite: Id<Sprite>, frame: Id<Frame> }`.
- **Result:** `Id<Document>` of the created document (`ClipboardReceipt::Created`).
- **Errors:** err:clipboard.nothing_to_copy, err:clipboard.target_not_found, err:document.too_many_open (PER), err:document.not_found
- **Undo:** Undoable as one entry on the created document, exactly as `cmd:clipboard.paste_as_new_sprite` (`selection/clipboard.md` §4.3); the source document and the session clipboard are unchanged.
- **Surfaces:** UI: `ui:menu.edit.new_sprite_from_selection`, default chord `Mod+Alt+N` (the web profile binds that chord to `cmd:sprite.create`, the browser alternative of `Mod+N`, so on the web the menu entry is the surface); MCP tool `clipboard_new_sprite_from_selection`; CLI `eidovra clipboard sprite-from-selection`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-814` |
| 2 | `(\+ sprite.exists(State, Document, Sprite)) or (\+ frame.exists(State, Document, Sprite, Frame))` | `err:clipboard.target_not_found` | `REQ-PXL-814` |
| 3 | `clipboard.mask_empty(State, Document, Sprite)` | `err:clipboard.nothing_to_copy` | `REQ-PXL-814` |
| 4 | `document.open_limit_reached(State)` | `err:document.too_many_open` | `REQ-PXL-814` |
| 5 | `true` | `ok(clipboard.new_document_state(State, Document, Sprite, Frame), clipboard.created_document(State, Document, Sprite, Frame), [])` | `REQ-PXL-814`, `REQ-PXL-813` |

**Semantics (decisions, ADR-1153).** The content is the merged composite of the visible layers at `frame`, restricted to the sprite's mask as `cmd:clipboard.copy_merged` does
(`selection/clipboard.md` §3.3), taken over the bounding box of the mask. Size: the bounding box. Colour mode, pixel ratio and, for Indexed, the palette and transparent index:
those of the source sprite. Pixels inside the box but outside the mask are fully transparent (alpha 0; the transparent index for Indexed). The new sprite has one frame (the source
frame's duration), one image layer named "Layer 1" and one cel at (0, 0). The command builds the same `SpriteCreate` value as §4.3 of `clipboard.md` and passes it to the same
pure constructor, so it shares the document creation and the single history entry with paste as new sprite. The clipboard is not written.

**Chord resolution (decision, ADR-1155).** The conflict over `Mod+Alt+N` is decided here, not deferred. On the native profiles `Mod+Alt+N` is bound to this command (`shortcuts/index.md` §5 row, owner-stated)
and `Mod+N` is New sprite (`cmd:sprite.create`, ADR-1156; New project has no default chord, `frontend/application-shell/menus-predicates.md` §4.2). On the web profile the browser host assigns `Mod+Alt+N` to `cmd:sprite.create`, the alternative of the reserved `Mod+N` (`platforms/browser-host.md`, `shortcuts/index.md` §4.3),
so the shortcut row for this command is dropped there by `shortcuts/index.md` §4.3, the chord keeps New sprite, and the Edit menu entry is the only surface of this command on the web. A given profile therefore
resolves the chord to exactly one command.

## 4. Colour profile assignment and conversion

Eidovra stores the profile kinds none and sRGB with an optional gamma (`formats/pxl-chunks.md` §3, the reserved keys `eidovra.colour_profile` and
`eidovra.colour_profile.gamma`) and, since ADR-1248, the kind ICC (`classic-gaps/colour-management.md`, which defines the ICC value, the exact conversion arithmetic, the preferences, the files and the display; its stored form is the sprite key `eidovra.colour_profile.icc`, `colour-management.md` §2). Pixel values are sRGB-encoded numbers in RAS (`raster/colour-modes.md` §16).

#### type:ColourProfile

- **Owner:** PXL

```rust
pub enum ColourProfile {
    None,                       // no profile: values are read as sRGB
    Srgb { gamma: Option<u32> }, // sRGB; `gamma` is a 16.16 fixed-point value, 1..=1_048_576, None for the sRGB curve
    Icc { profile: IccProfile }, // an ICC profile (`classic-gaps/colour-management.md` §2); stored as the sprite key `eidovra.colour_profile.icc`
}
```

`None` has no gamma field, so a gamma cannot be attached to it in the Rust value. The external forms (MCP tool, CLI, shortcut-free dialog) carry the pair `{ kind: "none" | "srgb", gamma: Option<u32> }`, and
their decoder returns `err:sprite.profile_invalid_gamma` when `kind` is `none` and `gamma` is present, before any command is built; that is the only way the "profile that has none" case arises. The file decoder never builds that pair: a `0x2007` chunk of type 0 with a gamma becomes `ColourProfile::None` with the warning `NoneProfileGammaDropped`, by the mapping table of `formats/types.md` §5 (AC-PXL-609.3).

**Stored value (decision, ADR-1153).** `eidovra.colour_profile` stores `none` or `srgb`. `eidovra.colour_profile.gamma` is a `Float` (`formats/pxl-chunks.md` §3 key table) holding `q / 65536` for the 16.16 value `q`,
which is exact in `f64`, and is absent when `gamma` is `None` or the kind is `none`. Reading the key back gives `q = round_half_even(value * 65536)`, the integer of the `0x2007` chunk, so the two forms are equal. The 16.16 value is the form
of the payload and of the file chunk; the Float is its property-map form, and no other conversion exists.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.profile_gamma_max` | `1048576` | gamma in 16.16 fixed point | `REQ-PXL-815`, `REQ-PXL-816` |


### cmd:sprite.assign_profile — Assign a colour profile

- **Satisfies:** REQ-PXL-815
- **Gating:** REQ-PXL-497, REQ-PXL-815
- **Effects:** none
- **Limits:** limit.profile_gamma_max, limit.icc_profile_bytes_max
- **Payload:** `AssignProfile { document: Id<Document>, sprite: Id<Sprite>, profile: ColourProfile }`.
- **Result:** `SpriteReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.profile_invalid_gamma, err:sprite.profile_invalid, err:sprite.profile_too_large
- **Undo:** Undoable as one entry, class Edit, label "Assign Color Profile" (part D §4.1; the pixel editor's label, ADR-1248); no pixel changes.
- **Surfaces:** UI: Sprite Properties dialog (`ui:menu.sprite.properties` (via the form, panel or submenu it opens)), Color Profile field; MCP tool `sprite_assign_profile`; CLI `eidovra sprite assign-profile`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-815`, `REQ-PXL-497` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-PXL-815` |
| 3 | `profile.gamma_invalid(Profile, limit.profile_gamma_max)` | `err:sprite.profile_invalid_gamma` | `REQ-PXL-815` |
| 4 | `profile.too_large(Profile, limit.icc_profile_bytes_max)` | `err:sprite.profile_too_large` | `REQ-PXL-1050` |
| 5 | `profile.icc_invalid(Profile)` | `err:sprite.profile_invalid` | `REQ-PXL-1050` |
| 6 | `true` | `ok(profile.assigned_state(State, Document, Sprite, Profile), SpriteReceipt(Sprite, None(), None()), [])` | `REQ-PXL-815`, `REQ-PXL-1052` |

### cmd:sprite.convert_profile — Convert the sprite to a colour profile

- **Satisfies:** REQ-PXL-816
- **Gating:** REQ-PXL-497, REQ-PXL-816
- **Effects:** none
- **Limits:** limit.profile_gamma_max, limit.icc_profile_bytes_max
- **Payload:** `ConvertProfile { document: Id<Document>, sprite: Id<Sprite>, target: ColourProfile }`.
- **Result:** `SpriteReceipt`.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.profile_invalid_gamma, err:sprite.profile_invalid, err:sprite.profile_too_large, err:image.derived_layer
- **Undo:** Undoable as one entry, class Edit, label "Convert Color Profile" (the pixel editor's label, ADR-1248): restores the profile, every cel image, every tile image and the palette.
- **Surfaces:** UI: Sprite Properties dialog, Convert button; MCP tool `sprite_convert_profile`; CLI `eidovra sprite convert-profile`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, Document))` | `err:document.not_found` | `REQ-PXL-816`, `REQ-PXL-497` |
| 2 | `(\+ sprite.exists(State, Document, Sprite))` | `err:sprite.not_found` | `REQ-PXL-816` |
| 3 | `profile.gamma_invalid(Target, limit.profile_gamma_max)` | `err:sprite.profile_invalid_gamma` | `REQ-PXL-816` |
| 4 | `profile.too_large(Target, limit.icc_profile_bytes_max)` | `err:sprite.profile_too_large` | `REQ-PXL-1050` |
| 5 | `profile.icc_invalid(Target)` | `err:sprite.profile_invalid` | `REQ-PXL-1050` |
| 6 | `image.sprite_has_derived(State, Document, Sprite)` | `err:image.derived_layer` | `REQ-PXL-816` |
| 7 | `profile.unevaluable(Target) or profile.unevaluable(sprite.profile_of(State, Document, Sprite))` | `ok(profile.assigned_state(State, Document, Sprite, Target), profile.warning_receipt(Sprite, ProfileNotEvaluable()), [])` | `REQ-PXL-816`, `REQ-PXL-1052` |
| 8 | `true` | `ok(profile.converted_state(State, Document, Sprite, Target), SpriteReceipt(Sprite, None(), None()), [])` | `REQ-PXL-816`, `REQ-PXL-813` |

**Conversion rule (ADR-1153, extended by ADR-1248).** No PLAT boundary performs this conversion: it is a pure function in the core, bit-exact on every platform by the float rule. The conversion of an RGB value is the pipeline of
`classic-gaps/colour-management.md` §3 (tone curves and colorant matrices in `f64`); for the profiles None, sRGB and sRGB with a gamma it is the per-channel map `cm.builtin_map`, which for the gammas 1.0, 1.8 and 2.2 and sRGB is the table
rule below, and any other gamma uses the same formula (`profile.gamma_invalid` still bounds the gamma). The preference `color.colour_management` and the display transform are display-only and never change pixel data (`part-d-preferences.md` group `color`,
`colour-management.md` §5 and §7.5). The dialog lists None, sRGB, the sprite's profile and the host's profiles (`colour-management.md` §4, §6); no colour-management library takes part, and a profile whose evaluator the specification does not give (a lookup-table profile) is
converted as pixel editor does it, by assigning it (no library evaluates such profiles; decided by the owner 2026-12-12, ADR-1248).

Reference definitions for the built-in map, with `g` any gamma `q / 65536`:

- `S(x) = 12.92 x` for `x <= 0.0031308`, else `1.055 x^(1/2.4) - 0.055`; `D` is the inverse, `D(y) = y / 12.92` for `y <= 0.04045`, else `((y + 0.055) / 1.055)^2.4`.
- `to_srgb_g[v] = round_half_even(255 · S((v/255)^g))`, `from_srgb_g[v] = round_half_even(255 · D(v/255)^(1/g))` and, from gamma `g` to gamma `h`, `round_half_even(255 · ((v/255)^g)^(1/h))` (one rounding: the earlier text rounded the intermediate sRGB value to 8 bits first, which pixel editor does not do).

The channel map from class A to class B is the identity when A = B or when both are sRGB. The map applies to the R, G and B channels of RGBA pixels with alpha above 0, to the value of Grayscale
pixels with alpha above 0, and to the entries of the palette of an Indexed sprite (indices and the transparent index stay); alpha never changes. It applies to every image cel and every tile image of the sprite.
The sprite then stores the target profile. Derived layers of a bound sprite are refused (`err:image.derived_layer`), because their pixels come from the canonical renderer.

The reference tables as terms (the `f64` definitions above; the stored constants are their values):

```noema profile.tables
def profile.srgb_encode :: f64 -> f64.
profile.srgb_encode(X) := ( X =< 0.0031308 -> 12.92 * X ; 1.055 * f64.pow(X, 1.0 / 2.4) - 0.055 ).

def profile.srgb_decode :: f64 -> f64.
profile.srgb_decode(Y) := ( Y =< 0.04045 -> Y / 12.92 ; f64.pow((Y + 0.055) / 1.055, 2.4) ).

def profile.gamma_invalid :: colour_profile -> int -> bool.
profile.gamma_invalid(P, Max) :=
    case(P, [ Srgb(G) => case(G, [ Some(Q) => Q < 1 or Q > Max, None() => false ]), _ => false ]).

def profile.too_large :: colour_profile -> int -> bool.
profile.too_large(P, Max) := case(P, [ Icc(I) => array.len(bytes(I)) > Max, _ => false ]).

def profile.icc_invalid :: colour_profile -> bool.
profile.icc_invalid(P) := case(P, [ Icc(I) => cm.parse(bytes(I)) == Invalid(), _ => false ]).

def profile.unevaluable :: colour_profile -> bool.
profile.unevaluable(P) := case(P, [ Icc(I) => cm.parse(bytes(I)) == NotEvaluable(), _ => false ]).

def profile.class_gamma :: pxl_colour_class -> f64.
profile.class_gamma(C) :=
    case(C, [ Gamma10() => 1.0, Gamma18() => 1.8, Gamma22() => 2.2, SrgbClass() => unreachable("profile.class_gamma.srgb") ]).

def pxl.to_srgb :: pxl_colour_class -> int -> int.
pxl.to_srgb(G, V) := f64.to_int(f64.round_half_even(255.0 * profile.srgb_encode(f64.pow(f64.of_int(V) / 255.0, profile.class_gamma(G))))).

def pxl.gamma_map :: pxl_colour_class -> pxl_colour_class -> int -> int.
pxl.gamma_map(G, H, V) := f64.to_int(f64.round_half_even(255.0 * f64.pow(f64.pow(f64.of_int(V) / 255.0, profile.class_gamma(G)), 1.0 / profile.class_gamma(H)))).

def pxl.from_srgb :: pxl_colour_class -> int -> int.
pxl.from_srgb(G, V) := f64.to_int(f64.round_half_even(255.0 * f64.pow(profile.srgb_decode(f64.of_int(V) / 255.0), 1.0 / profile.class_gamma(G)))).
```

## 5. Requirements

### REQ-PXL-811 — Transfer frames, layers or cels into another document

- **Statement:** `cmd:sprite.transfer` copies the named frames, layers or cels of a source sprite into a different sprite as §2.2 states, refusing incompatible colour modes, palettes and tilemap layers before any change.
- **Priority:** must

#### AC-PXL-811.1 — Copy result

- **Criterion:** For 300 generated pairs of RGBA sprites with 1 to 12 frames and 1 to 8 layers, a transfer of random frames, layers or cels yields target cels whose pixels, positions, opacity and z-index equal the source cels, on the matched or created layers named by §2.2, with frame durations copied. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        all(P, pair(cel, cel), holds(array.any(pxl.transferred_cels(K), Same(P)))
            => holds(layer(snd(P)) == pxl.matched_layer(K, layer(fst(P)))
                     and pxl.cel_pixels(K, snd(P)) == pxl.cel_pixels(K, fst(P))
                     and position(snd(P)) == position(fst(P))
                     and opacity(snd(P)) == opacity(fst(P))
                     and z_index(snd(P)) == z_index(fst(P))))
        & all(Q, pair(frame, frame), holds(array.any(pxl.transferred_frames(K), Same(Q)))
            => holds(duration_ms(snd(Q)) == duration_ms(fst(Q))))).
evidence := sampled(gen.TransferPair, 300).
```

#### AC-PXL-811.2 — Refusals

- **Criterion:** For 100 generated pairs with different colour modes, 100 with different palettes, 100 containing a Tilemap layer, 100 with a locked matched target layer, and 100 where a layer cel lands beyond the target frame count, the command returns the codes `err:sprite.transfer_mode_mismatch`, `err:sprite.transfer_palette_mismatch`, `err:sprite.transfer_tilemap_unsupported`, `err:sprite.transfer_target_layer_refused` and `err:sprite.transfer_frame_missing` respectively, and the state hash is unchanged. A transfer with source equal to target returns `err:sprite.transfer_same_sprite`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_mode_mismatch"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K))))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_palette_mismatch"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K))))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_tilemap_unsupported"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K))))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_target_layer_refused"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K))))
    & all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_frame_missing"))
        & holds(pxl.app_hash(cmd.after(state(K), command(K))) == pxl.app_hash(state(K))))
    & all(K, pxl_same_sprite_transfer_case,
        holds(cmd.apply(state(K), command(K)) == Err("sprite.transfer_same_sprite"))).
evidence := [sampled(gen.ModeMismatchPair, 100), sampled(gen.PaletteMismatchPair, 100), sampled(gen.TilemapPair, 100), sampled(gen.LockedTargetPair, 100), sampled(gen.BeyondFramePair, 100), universal].
```

### REQ-PXL-812 — Id remapping and link handling

- **Statement:** Created entities get fresh ids in the order of §2.3, links inside the transferred set are re-pointed, and links to untransferred holders become independent copies.
- **Priority:** must

#### AC-PXL-812.1 — Ids and links

- **Criterion:** For 200 generated sources with linked cels, the created ids are disjoint from every id existing in the target before the call, equal across two runs of the same input, and in the order of §2.3; a link whose holder is transferred points to the created holder, and a link whose holder is not transferred becomes an image cel with equal pixels. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        all(E, u64, holds(array.any(pxl.created_ids(K), Same(E))) => holds(\+ array.any(pxl.target_ids_before(K), Same(E))))
        & holds(pxl.created_ids(K) == pxl.allocation_order(K))
        & holds(pxl.created_ids(K) == pxl.created_ids(pxl.rebuilt_case(K)))
        & all(P, pair(cel, cel), holds(array.any(pxl.transferred_cels(K), Same(P)))
            => all(H, id(cel), holds(content(fst(P)) == Linked(H))
                => ((holds(option.is_some(pxl.created_cel(K, H)))
                     => holds(content(snd(P)) == Linked(option.value(pxl.created_cel(K, H)))))
                    & (holds(option.is_none(pxl.created_cel(K, H)))
                       => holds(content(snd(P)) == Image(pxl.cel_pixels(K, fst(P))))))))).
evidence := sampled(gen.LinkedSourceTransfer, 200).
```

### REQ-PXL-813 — One target history entry, source unchanged

- **Statement:** A transfer creates exactly one history entry in the target document labelled "Transfer", none in the source, and leaves the source document value unchanged; undo restores the target's previous content hash.
- **Priority:** must

#### AC-PXL-813.1 — History entry

- **Criterion:** For 300 generated transfers, the target history length grows by 1, the source history length and content hash are unchanged, one undo restores the target content hash to the value before the call, and redo restores the value after the call. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(history.length(cmd.after(state(K), command(K)), target_document(command(K))) == history.length(state(K), target_document(command(K))) + 1
              and history.length(cmd.after(state(K), command(K)), source_document(command(K))) == history.length(state(K), source_document(command(K)))
              and document.object_hash(document_of(cmd.after(state(K), command(K)), source_document(command(K)))) == document.object_hash(document_of(state(K), source_document(command(K))))
              and document.object_hash(document_of(cmd.next(cmd:history.undo(target_document(command(K)), actor(K), cmd.after(state(K), command(K)))), target_document(command(K)))) == document.object_hash(document_of(state(K), target_document(command(K))))
              and document.object_hash(document_of(cmd.next(cmd:history.redo(target_document(command(K)), actor(K), cmd.next(cmd:history.undo(target_document(command(K)), actor(K), cmd.after(state(K), command(K)))))), target_document(command(K)))) == document.object_hash(document_of(cmd.after(state(K), command(K)), target_document(command(K)))))).
evidence := sampled(gen.TransferCase, 300).
```

### REQ-PXL-814 — New sprite from selection

- **Statement:** `cmd:clipboard.new_sprite_from_selection` creates one document holding the masked merged composite of the frame in one transition with one history entry on the new document, and a missing selection returns `err:clipboard.nothing_to_copy`.
- **Priority:** must

#### AC-PXL-814.1 — Equals copy merged then paste as new sprite

- **Criterion:** For 300 generated sprites in all three colour modes with random masks, the new document's pixels, size, colour mode, palette and pixel ratio equal those produced by `cmd:clipboard.copy_merged` followed by `cmd:clipboard.paste_as_new_sprite` on the same input, the session clipboard before and after the call are equal, and the new document has exactly 1 history entry. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds([size(pxl.last_created_sprite(cmd.after(state(K), command(K)))), colour_mode(pxl.last_created_sprite(cmd.after(state(K), command(K)))), palette(pxl.last_created_sprite(cmd.after(state(K), command(K)))), pixel_ratio(pxl.last_created_sprite(cmd.after(state(K), command(K)))), pxl.only_cel_pixels(pxl.last_created_sprite(cmd.after(state(K), command(K))))] == [size(pxl.last_created_sprite(cmd.after(cmd.after(state(K), CopyMerged(document(command(K)), sprite(command(K)), frame(command(K)))), PasteAsNewSprite()))), colour_mode(pxl.last_created_sprite(cmd.after(cmd.after(state(K), CopyMerged(document(command(K)), sprite(command(K)), frame(command(K)))), PasteAsNewSprite()))), palette(pxl.last_created_sprite(cmd.after(cmd.after(state(K), CopyMerged(document(command(K)), sprite(command(K)), frame(command(K)))), PasteAsNewSprite()))), pixel_ratio(pxl.last_created_sprite(cmd.after(cmd.after(state(K), CopyMerged(document(command(K)), sprite(command(K)), frame(command(K)))), PasteAsNewSprite()))), pxl.only_cel_pixels(pxl.last_created_sprite(cmd.after(cmd.after(state(K), CopyMerged(document(command(K)), sprite(command(K)), frame(command(K)))), PasteAsNewSprite())))]
              and clipboard(session(cmd.after(state(K), command(K)))) == clipboard(session(state(K)))
              and history.length(cmd.after(state(K), command(K)), pxl.last_created_document(cmd.after(state(K), command(K)))) == 1)).
evidence := sampled(gen.MaskedSprite, 300).
```

#### AC-PXL-814.3 — Chord per profile

- **Criterion:** For the 3 native chord sets (Windows, Linux, macOS) the keymap lookup of `Mod+Alt+N` in the Global context returns `cmd:clipboard.new_sprite_from_selection` and no other command; for the web chord set it returns `cmd:sprite.create` and the Edit menu entry still dispatches `cmd:clipboard.new_sprite_from_selection`. Zero profiles resolve the chord to 2 commands.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := ["keymap profile windows", "keymap profile linux", "keymap profile macos", "keymap profile web", context("Global")].
do := [key("Mod+Alt+N"), click("ui:menu.edit.new_sprite_from_selection")].
expect := [chord_windows == cmd:clipboard.new_sprite_from_selection, chord_linux == cmd:clipboard.new_sprite_from_selection, chord_macos == cmd:clipboard.new_sprite_from_selection, chord_web == cmd:sprite.create, edit_menu_dispatch == cmd:clipboard.new_sprite_from_selection, profiles_resolving_chord_to_2_commands == 0].
```

#### AC-PXL-814.2 — No selection

- **Criterion:** With an empty mask the command returns `err:clipboard.nothing_to_copy` and the document set is unchanged, in 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(cmd.apply(state(K), command(K)) == Err("clipboard.nothing_to_copy")
              and documents(session(cmd.after(state(K), command(K)))) == documents(session(state(K))))).
evidence := sampled(gen.EmptyMaskSprite, 100).
```

### REQ-PXL-815 — Assign a colour profile

- **Statement:** `cmd:sprite.assign_profile` sets the sprite's profile (none, sRGB, or sRGB with a fixed gamma of 1 to 1,048,576 in 16.16) without changing any pixel, as one entry.
- **Priority:** must

#### AC-PXL-815.1 — Assign leaves pixels

- **Criterion:** For 200 generated sprites and 20 profiles each, the stored `eidovra.colour_profile` equals the payload kind, the stored `eidovra.colour_profile.gamma` is `q / 65536` as `Float` (absent without a gamma) and converts back to the payload `q` with zero rounding difference, an external form with kind `none` and a gamma returns `err:sprite.profile_invalid_gamma` and builds no command, every cel image and the palette are byte-identical, the history grows by 1, and a gamma of 0 or above 1,048,576 returns `err:sprite.profile_invalid_gamma`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_profile_case,
        all(P, colour_profile, holds(array.any(profiles(C), Same(P)))
            => ((holds(profile.gamma_invalid(P, limit.profile_gamma_max)) => holds(cmd:sprite.assign_profile(state(C), document(C), sprite(C), P) == Err("sprite.profile_invalid_gamma")))
                & all(N, app_state, holds(N == cmd.next(cmd:sprite.assign_profile(state(C), document(C), sprite(C), P)))
                    => (holds(\+ profile.gamma_invalid(P, limit.profile_gamma_max))
                        => holds(pxl.stored_property(N, document(C), sprite(C), "eidovra.colour_profile") == Some(pxl.profile_kind(P))
                                 and pxl.stored_property(N, document(C), sprite(C), "eidovra.colour_profile.gamma")
                                     == ( option.is_some(gamma(P)) -> Some(f64.of_int(option.value(gamma(P))) / 65536.0) ; None() )
                                 and ( option.is_some(gamma(P)) -> f64.round_half_even(option.value(pxl.stored_property(N, document(C), sprite(C), "eidovra.colour_profile.gamma")) * 65536.0) == f64.of_int(option.value(gamma(P))) ; true )
                                 and cels(sprite_of(N, document(C), sprite(C))) == cels(sprite_of(state(C), document(C), sprite(C)))
                                 and palette(sprite_of(N, document(C), sprite(C))) == palette(sprite_of(state(C), document(C), sprite(C)))
                                 and history.length(N, document(C)) == history.length(state(C), document(C)) + 1)))))
        & all(E, pxl_external_profile_form, holds(array.any(external_forms(C), Same(E)))
            => (holds(kind(E) == "none" and option.is_some(gamma(E)))
                => holds(pxl.decode_external_profile(E) == Err("sprite.profile_invalid_gamma"))))).
evidence := sampled(gen.ProfileCase, 200).
```

### REQ-PXL-816 — Convert to a colour profile

- **Statement:** `cmd:sprite.convert_profile` converts every pixel (or palette entry) by the rule of §4 (the table rule for the built-in classes, the pipeline of `colour-management.md` §3 otherwise) and stores the target profile, in one entry.
- **Priority:** must

#### AC-PXL-816.1 — Table rule

- **Criterion:** For each ordered pair of the classes sRGB, gamma 1.0, gamma 1.8 and gamma 2.2, and for 100 generated sprites per colour mode, every output channel equals the table composition of §4 (zero differences over all 256 input values per channel), alpha and the transparent index are unchanged, and fully transparent pixels are unchanged. Converting from None to sRGB leaves all bytes unchanged.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, pxl_colour_class, all(B, pxl_colour_class, all(V, u8,
        holds(profile.channel_map(A, B, V)
              == ( A == B -> V ; B == SrgbClass() -> pxl.to_srgb(A, V) ; A == SrgbClass() -> pxl.from_srgb(B, V) ; pxl.gamma_map(A, B, V) )))))
    & all(M, color_mode, all(S, sprite,
        holds(array.all(pxl.class_pairs(), P =>
            pxl.alpha_and_transparent_index(pxl.converted(S, fst(P), snd(P))) == pxl.alpha_and_transparent_index(S)
            and pxl.transparent_pixels(pxl.converted(S, fst(P), snd(P))) == pxl.transparent_pixels(S)))
        & holds(pxl.converted(S, None(), Srgb(None())) == S))).
evidence := [exhaustive, sampled_each(gen.SpriteOfMode, 100)].
```

#### AC-PXL-816.2 — Undo and refusals

- **Criterion:** One undo restores the content hash and profile before the call. A conversion to or from a profile that is not evaluable changes no pixel, stores the target profile and records the warning `ProfileNotEvaluable`, in 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, pxl_command_case,
        holds(document.object_hash(document_of(cmd.next(cmd:history.undo(document(command(K)), actor(K), cmd.after(state(K), command(K)))), document(command(K)))) == document.object_hash(document_of(state(K), document(command(K))))
              and sprite.profile_of(cmd.next(cmd:history.undo(document(command(K)), actor(K), cmd.after(state(K), command(K)))), document(command(K)), sprite(command(K))) == sprite.profile_of(state(K), document(command(K)), sprite(command(K)))))
    & all(K, pxl_unevaluable_profile_case,
        holds(pxl.pixels_after(K) == pxl.pixels_before(K) and pxl.warnings_of(K) == [ProfileNotEvaluable()])).
evidence := [universal, sampled(gen.UnevaluableProfileCase, 100)].
```

## 6. Tests

### TEST-PXL-811 — Verification of the transfer criteria

- **Verifies:** AC-PXL-811.1, AC-PXL-811.2
- **Method:** property test over generated sprite pairs, with a reference model of the layer matching and placement rules; unit tests of each refusal.

### TEST-PXL-812 — Verification of id remapping

- **Verifies:** AC-PXL-812.1
- **Method:** property test of id disjointness, determinism and link re-pointing.

### TEST-PXL-813 — Verification of the transfer history entry

- **Verifies:** AC-PXL-813.1
- **Method:** property test of history lengths, source hash and undo and redo hashes.

### TEST-PXL-814 — Verification of new sprite from selection

- **Verifies:** AC-PXL-814.1, AC-PXL-814.2, AC-PXL-814.3
- **Method:** property test against the copy merged and paste as new sprite sequence; unit test of the empty mask; keymap lookup test per chord set.

### TEST-PXL-815 — Verification of profile assignment

- **Verifies:** AC-PXL-815.1
- **Method:** unit test over generated sprites and profiles, comparing stored keys and pixel bytes.

### TEST-PXL-816 — Verification of profile conversion

- **Verifies:** AC-PXL-816.1, AC-PXL-816.2
- **Method:** exhaustive test of the 256 input values per channel against the generated tables for every class pair; unit tests of undo and refusals.

## 7. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.transfer_empty` | The item list is empty or longer than its limit. | `cmd:sprite.transfer` |
| `err:sprite.transfer_same_sprite` | Source and target are the same sprite. | `cmd:sprite.transfer` |
| `err:sprite.transfer_mode_mismatch` | The colour modes differ. | `cmd:sprite.transfer` |
| `err:sprite.transfer_palette_mismatch` | Indexed sprites with different palettes or transparent indices. | `cmd:sprite.transfer` |
| `err:sprite.transfer_tilemap_unsupported` | A transferred layer or cel is on a Tilemap layer. | `cmd:sprite.transfer` |
| `err:sprite.transfer_target_layer_refused` | A matched target layer is locked, derived, or a Background layer that the source layer does not match. | `cmd:sprite.transfer` |
| `err:sprite.transfer_frame_missing` | A cel would land on a target frame position that does not exist. | `cmd:sprite.transfer` |
| `err:sprite.profile_invalid_gamma` | A gamma is 0 or above 1,048,576 (16.16), or the external form gives a gamma with kind `none` (the decoder refuses it before the command is built). | `cmd:sprite.assign_profile`, `cmd:sprite.convert_profile` |

## Generated cases of the criteria

The generated cases of the criteria of this file.

### type:PxlColourClass

- **Owner:** PXL

```rust
/// The colour classes of section 4: sRGB and the gammas 1.0, 1.8 and 2.2.
pub enum PxlColourClass {
    SrgbClass,
    Gamma10,
    Gamma18,
    Gamma22,
}
```


### type:PxlExternalProfileForm

- **Owner:** PXL

```rust
/// The external form of a profile: its kind name (`none`, `srgb`, `icc`) and an optional 16.16 gamma.
pub struct PxlExternalProfileForm {
    pub kind: String,
    pub gamma: Option<u32>,
}
```


### type:PxlProfileCase

- **Owner:** PXL

```rust
/// A sprite with the profiles to assign and the external forms to decode.
pub struct PxlProfileCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub profiles: Vec<ColourProfile>,
    pub external_forms: Vec<PxlExternalProfileForm>,
}
```


### type:PxlSameSpriteTransferCase

- **Owner:** PXL

```rust
/// A transfer whose source and target sprite are the same.
pub struct PxlSameSpriteTransferCase {
    pub state: AppState,
    pub command: Command,
}
```


### type:PxlUnevaluableProfileCase

- **Owner:** PXL

```rust
/// A conversion to or from a profile that cannot be evaluated (`colour-management.md` section 3).
pub struct PxlUnevaluableProfileCase {
    pub state: AppState,
    pub command: Command,
    pub actor: ActorId,
}
```
