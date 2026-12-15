# Change propagation

This file states what an art direction or material change re-derives, what it leaves alone, and how
document overrides and manual edits react. The rules are the contract that EDIT builds on
(`_interfaces.md`, Consumes and Provides). Requirements are REQ-ART-026 and REQ-ART-030.

## Identity of the art direction

`art_direction_hash` is `BLAKE3(derive_key("eidovra.artdir.v1"), canonical_encoding(value))` where
`canonical_encoding` is the postcard encoding of the effective `ArtDirection` with the DATA schema
version prefix (ADR-0006). The key string is part of the hash definition and never changes. Two
values have the same hash if and only if their encodings are equal (AC-ART-026.1).

Material libraries are not part of `art_direction_hash`. A material is hashed with the render
request that uses it, because a render request includes every material of the nodes it draws.

## Change classes

| Class | Change | Derived data re-derived | Authored data changed |
|---|---|---|---|
| A | Shading bands, light, dither, outline, atmosphere, detail, scale, constraints, `pixels_per_metre`, projection | Every render and constraint report whose request uses the old hash | None |
| B | Palette entries, ramp steps, family defaults | Every render whose request uses a changed ramp or family; the hash changes | None |
| C | Pattern definition (`material.pattern_update`) | Every render that samples the pattern | None |
| D | Material definition (`material.update`) | Every render that draws a node with the material | None |
| E | Override created, changed or removed on a document, including a pattern tune (`cmd:artdir.set_pattern_tune`, `cmd:artdir.clear_pattern_tune`) | That document's renders only | Document override value |
| F | Golden regeneration | None (goldens are inputs to tests, not derived data) | Golden files and manifest |

The derived store (contracts section 3) keys entries by the request hash. A change in class A, B
or C changes the request hash of affected renders, so an old entry is never served for a new
request (AC-ART-026.2). Old entries are not deleted by the change; they are unreachable and may be
collected by PER's cache policy.

## Pattern validity under a change

A class A change of `pixels_per_metre` or `min_pattern_period_px`, and a class B change that replaces
the palette, is checked against the pattern library before it is accepted (review DEF-ART-R1-005):

- `cmd:artdir.set_pixels_per_metre`, `cmd:artdir.set_constraints` and `cmd:artdir.apply_preset` refuse
  the change with `err:material.pattern_invalid` when a stored pattern fails `pattern_admitted` (AC-ART-016.1,
  016.2, 016.4) at the resulting `pixels_per_metre` and `min_pattern_period_px`. The art direction checked is the
  one the command produces: the project value for `Project` scope, the override for `Document` scope (AC-ART-016.3).
- The refusal leaves the state unchanged (AC-ART-030.1). A user who wants the change must first update
  or remove the named pattern, or choose a value that satisfies every pattern.
- The rule is an acceptance rule, not a silent truncation or a deferred error: no stored state violates
  it, which is INV-ART-012.

## Overrides

- A document with no override follows the project value. A change of class A or B to the project
  value changes that document's renders.
- A document with an override is unaffected by a project change (ADR-0401). Its renders depend only
  on its own override. A project change does not re-check the document's override against the
  pattern library.
- Removing an override reverts the document to the project value. Nothing is copied back to the
  project, and the removed override value is kept in history (AC-ART-030.3).
- A document override that lacks a ramp used by a material the document's nodes draw is refused
  at override time with `err:artdir.ramp_not_found` (`commands-artdir.md`, `cmd:artdir.override_create`).
  A later change to the override that removes such a ramp is refused in the same way. Therefore a
  render never fails because of a missing ramp that validation should have caught.
- A `Document` scope command that changes `pixels_per_metre` or `min_pattern_period_px` checks every
  pattern of the library against the override it produces (`materials-patterns.md`).

## Manual edits (EDIT contract)

The art direction never edits the content of an override layer (AC-ART-026.3). Manual edits live
in three anchor spaces (EDIT):

| Edit space | Survives a class A or B change | Survives a change of `pixels_per_metre` |
|---|---|---|
| Pixel space (sprite raster) | Yes; content unchanged, indices are sprite-palette indices | Yes; placement on the output raster is unchanged |
| Surface space `(part, u, v)` | Yes; the anchor is a surface coordinate | Yes; the surface-metric coordinate of the anchor is unchanged, so the rasterized position moves with the scale (AC-ART-026.4) |
| Bone-local, object and world space | Yes | Yes |

Palette indices are stable across every ART command (INV-ART-011): no command reorders or removes a
palette entry, so an override layer's indices keep their meaning under a palette change. A palette
replacement that would leave an index in use out of range is refused, never applied partially.

EDIT must not store derived output (the shaded palette indices of a derived layer) as authored data.
Derived layers are recomputed from the hash. Only the override layers are authored, and they are
stored in their own edit space.

Conflicts (EDIT) can arise from geometry changes. The art direction raises no conflicts itself: a
material or ramp that is still referenced cannot be removed (`err:material.in_use`,
`err:artdir.ramp_in_use`), so a change in class B or D never leaves a node without a material.

## Goldens

A change of class A to C changes no golden file (AC-ART-026.3). The golden test then fails for every
view whose render changed, and the author follows the regeneration procedure of
`reference-golden.md`. Propagation never regenerates a golden automatically.

## Undo

Every art direction and material command other than `cmd:artdir.golden_regenerate` and `cmd:artdir.check_render`
is undone through the revision cursor (PER). Undo restores the previous value of the project art direction, of the
material libraries or of one document's override, byte for byte (AC-ART-030.3). Undo of a class A to C
change invalidates the derived entries of the undone request hash only through the same request hash
rule, so no special step is needed.

`cmd:artdir.golden_regenerate` and `cmd:artdir.check_render` are the two explicit exceptions to undo (AC-ART-030.4).
For `cmd:artdir.check_render` the exception holds because it writes only the derived report under its render hash. For
`cmd:artdir.golden_regenerate` the golden files and
the manifest are committed project files that the test suite compares against, so the revision cursor
does not rewrite them. Every previous digest stays in the golden's `history`, and an earlier image is
restored by a new regeneration with its own reason.

## Errors during propagation

Propagation has no errors of its own, apart from the pattern check above. A render that cannot be
produced for a valid art direction returns the error of its own stage (for example
`err:artdir.buffer_too_large`).
