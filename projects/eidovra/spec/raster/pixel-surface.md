# Pixel surface payload

Owner: RAS. Defines `type:PixelSurface`, the payload of the `Surface` component. DATA owns the component key, its
restrictions and its validation (`data-model/components.md` §2, row `Surface`; `data-model/references.md` R12). GEO
owns the surface parameterization and the texel counts. This file owns only the payload's fields and the rules that
bind a pixel grid to a surface. Its requirements are `REQ-RAS-090` and `REQ-RAS-091`.

## 6. Data structures

### type:PixelSurface

- **Owner:** RAS

The pixel surface of a node: the binding of a node's surface to the sprite whose pixels are painted on that surface.
The surface itself (its `SurfaceParam`, extent and parameterization) is the node's `Geometry` component (GEO). The
payload is valid only on a node that also has a `Geometry` (`data-model/components.md` §2, INV-DATA-016).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PixelSurface {
    pub sprite: Option<Id<Sprite>>,   // a sprite of the same document (type:Sprite, owner PXL); None: no pixel grid is bound
}
```

The payload holds no texel count and no extent. The texel counts `NU` and `NV` of a part come from the node's
`SurfaceParam::texel_counts(pixels_per_metre)` (`geometry/surface.md` REQ-GEO-072), with `pixels_per_metre` from the
project's art direction (contracts.md §7.1). A second count stored here would be a second representation of the same
concept (contracts.md §17 rule 2; rulings-r1 R5.10).

## 7. Public interface

| Function | Input | Output | Errors |
|---|---|---|---|
| `PixelSurface::unbound()` | none | `PixelSurface { sprite: None }` | none |
| `PixelSurface::bound(sprite)` | `Id<Sprite>` | `PixelSurface { sprite: Some(sprite) }` | none |

The payload is consumed by the canonical renderer (REN, `rendering/rasterization.md` §4.4), which reads the texel
grid of the part from GEO and the bound sprite's pixels from RAS. RAS defines no texel sampling rule.

## 8. Functional transformations and algorithms

Construction is total. The payload is stored as given. The rule that the bound sprite belongs to the same document is
checked by the document validator (AC-RAS-091.1 and `data-model/references.md` R12), not by this type's constructors.

## 9. Algorithms

Not applicable: the payload is a plain value.

## 10. State transitions

The payload changes only through the commands of the owning namespace of the node's component (DATA and PXL). RAS
defines no command for it in this file.

## 11. Mathematical semantics

Not applicable.

## 12. Invariants

#### INV-RAS-090 — No stored texel count
- **Statement:** A `PixelSurface` value has exactly the field `sprite` of §6. No field of a `PixelSurface` holds a texel count or an extent.
- **Verification:** static-analysis

```formal
statement := all(S, pixel_surface,
        holds(array.len(pixel_surface.fields(S)) == 1 and array.at(pixel_surface.fields(S), 0) == "sprite")).
evidence := universal.
```

## 13. Error behaviour

A `PixelSurface` never fails to construct. A dangling sprite reference is reported by the document validator under
DATA's rule (`data-model/references.md` R12), with the error codes that DATA defines for validation.

## 14. Edge cases

- `sprite: None` on a node with a `Geometry`: the surface has no pixel grid bound, and REN paints no pixels on it.
- A sprite whose canvas size differs from `NU x NV`: the payload does not constrain it. The mapping from texels to
  canonical pixels is REN's (`rendering/rasterization.md` §4.4).

## 15. Resource constraints

Not applicable: the payload is one optional identifier.

## 16. Platform considerations

Identical on every platform: the payload is an identifier and an option.

## 17. Security considerations

The identifier is checked against its document by DATA's validator before any use, so a payload cannot reach a sprite of
another document.

## 18. Interaction behaviour

RAS defines no user interface for the payload. Binding a sprite to a surface is an PXL or REN command, named by its owner.

## 19. Testing requirements

`AC-RAS-090.1`, `AC-RAS-090.2` and `AC-RAS-091.1` are checked by the reference-machine agreement tests and the document
validator suite (`testing.md`).

## 20. Acceptance criteria

### REQ-RAS-090 — Pixel surface payload holds a sprite binding, not a count

- **Statement:** A `PixelSurface` names at most one sprite and stores no texel count. Its texel counts are those of the node's Geometry.
- **Priority:** must

#### AC-RAS-090.1 — Field set is exact

- **Criterion:** The emitted `PixelSurface` has exactly one field, `sprite` of type `Option<Id<Sprite>>`. A static scan of the emitted RAS code finds no field of `PixelSurface` of an integer or array type.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := (holds(pixel_surface.field_names() == ["sprite"] and pixel_surface.sprite_field_type() == "Option<Id<Sprite>>"))
    & (all(Fd, pixel_surface_field_type,
        holds(Fd \== Integer() and Fd \== Array()))).
evidence := [static("emitted PixelSurface field list and the type of its sprite field"), static("static scan of the emitted RAS code for PixelSurface fields of an integer or array type")].
```

#### AC-RAS-090.2 — Texel counts come from GEO

- **Criterion:** For 10 000 random extents in `1e-6..=1e3` metres, each with a random `pixels_per_metre` in `1e-3..=1e3`, the texel grid of a node holding a `PixelSurface` equals `SurfaceParam::texel_counts(pixels_per_metre)` of its Geometry in 100% of cases, and changing the `PixelSurface` value changes no texel count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.surface_texel_case,
        holds(geo.texel_grid_of_node(node(Q)) == surface_param.texel_counts(geometry(Q), pixels_per_metre(Q))
              and 1.0e-6 =< extent(Q) and extent(Q) =< 1.0e3 and 1.0e-3 =< pixels_per_metre(Q) and pixels_per_metre(Q) =< 1.0e3)
        & all(S2, pixel_surface,
              holds(geo.texel_grid_of_node(node_with_surface(Q, S2)) == geo.texel_grid_of_node(node(Q))))).
evidence := sampled(gen.SurfaceTexelCase, 10000).
```

### REQ-RAS-091 — Bound sprite belongs to the same document

- **Statement:** A `PixelSurface` that names a sprite names a sprite of its own document. A dangling reference is a validation error, and the bound sprite is rejected from deletion while bound and remapped on import (`data-model/references.md` R12).
- **Priority:** must

#### AC-RAS-091.1 — Cross-document and dangling references are reported

- **Criterion:** For 1 000 random documents, a node whose `PixelSurface.sprite` names a sprite absent from the document is reported by `validate.asset`, and the component is never dropped silently. Deleting the bound sprite is refused with `err:sprite.in_use` (`data-model/references.md` R12) in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, ras.document_case,
        all(N, id(node),
            (holds(ras.node_surface_sprite_absent(D, N))
             => holds(validate.asset(D) == Err("validate.reference_dangling")
                      and ras.node_has_surface_component(validate.asset_repaired_document(D), N)))
            & (holds(ras.node_surface_sprite_present(D, N))
               => holds(cmd:sprite.delete(document(D), ras.node_surface_sprite(D, N), state(D)) == Err("sprite.in_use"))))).
evidence := sampled(gen.Document, 1000).
```
