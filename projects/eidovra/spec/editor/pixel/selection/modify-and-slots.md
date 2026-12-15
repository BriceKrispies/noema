# Modify selection and saved selection slots

Owner: PXL (Part B). Commands: `cmd:mask.modify` (`commands.md` §5), `cmd:mask.save`, `cmd:mask.load` and
`cmd:mask.delete_saved` (`commands.md` §6). State: `MaskState.saved` (`state.md` §2). Decision records: ADR-0474
(saved slots), ADR-0475 (morphology).

## 1. Scope

This file defines the modification of a selection by border, expand and contract, and the persistence of saved
selections. the pixel editor's documentation (pixel-editor.org/docs/selecting/) names the Select menu and the modifiers but does not
describe the modify dialog's morphology or any saved-selection feature (verified 2026-12-07). Both are decided here
and recorded as ADR-0474 and ADR-0475.

## 2. Modify selection

### 2.1 Types

### type:ModifyKind

- **Owner:** PXL

```rust
pub enum ModifyKind {
    Border,     // keep the band of `amount` pixels just inside the selection boundary
    Expand,     // grow the selection by `amount` pixels
    Contract,   // shrink the selection by `amount` pixels
}
```

`amount` is `u8` in `1..=64` (err:mask.invalid_modify_amount otherwise). Input `current` must be `Some` (err:mask.empty_selection
otherwise; there is nothing to modify).

### 2.2 Morphology

Let `M = current`, `r = amount`, and let the structuring element be the square of Chebyshev radius `r`:
`B_r = { (dx, dy) : max(|dx|, |dy|) ≤ r }` (ADR-0475). It is square rather than circular so that every step is an exact
integer operation, with no rounding.

| Kind | Result `R` |
|---|---|
| `Expand` | Dilation: `R = { p : p + q ∈ M for some q ∈ B_r }`, i.e. `p` is within Chebyshev distance `r` of `M` |
| `Contract` | Erosion: `R = { p : p + q ∈ M for every q ∈ B_r }` |
| `Border` | `R = M \ Erosion(M, r)` (the inner band of width `r`) |

Boundary rule for the canvas (ADR-0475): pixels outside the canvas are treated as **not selected** for erosion and
as not part of `M` for dilation (ADR-0475). Consequently:

- `Expand` is clipped to the canvas (it never adds pixels outside it, and the result stays a valid canvas mask).
- `Contract` and `Border` remove a `r`-pixel band along every canvas edge that the selection touches. This is the rule
  that makes the operation independent of the canvas size outside the selection.

The result is `None` when `R` is empty. Erosion of a mask whose bounds are narrower than `2r + 1` is empty.

### 2.3 Exact computation

Dilation and erosion with a square element are separable: first apply the 1-D operation along rows with radius `r`,
then along columns with radius `r`. Each 1-D operation over a run of pixels uses the running window. Results are
bit-identical to the direct definition in §2.2, because each step is a set operation on integers. The work is
`O(area × 2)` in the bounding box of `M` expanded by `r` (intersected with the canvas for `Expand`).

Work limit: the bounding box area of the result is at most 16,777,216 pixels (`state.md` §4). A larger result is
err:mask.work_limit_exceeded before computation.

### 2.4 Undo and previous

`cmd:mask.modify` is an ordinary selection change: `previous := current` when the mask changes (`state.md` §3.1,
rule 1), one history entry.

## 3. Saved selections

### 3.1 Slot model

`MaskState.saved` is an ordered map from `SavedMaskSlot` (0 to 15) to a non-empty `RasterMask` (`state.md` §2).
A sprite has at most 16 slots (INV-PXL-200).

- `save(slot)`: `saved[slot] := current`. If `current` is `None`, the slot is removed (ADR-0474). Saving over an
  occupied slot replaces it.
- `load(slot, combine)`: combines `saved[slot]` into `current` with the rule of `state.md` §3.2. An empty slot is
  err:mask.slot_empty.
- `delete_saved(slot)`: removes the entry; an empty slot is err:mask.slot_empty.

A saved selection is a copy: later changes to `current` do not change it, and loading does not remove it.

### 3.2 Persistence

Saved selections are part of the sprite's document state. They are serialised with the sprite in the canonical form
of the `RasterMask` (PER and DATA own the envelope; RAS owns the mask bytes), in ascending slot order, and they are
covered by the same history entries as `current`. Undo of a `save` restores the previous slot content, including
"empty".

### 3.3 Interaction with clipping

A saved selection does not clip anything by itself; only `current` clips (`state.md` §3.3). Loading a slot is the way
to make it the clip.

## 4. Requirements mapping

- REQ-PXL-208 (modify): AC-PXL-208.1 is the property comparison with the reference morphology of §2.2, over 1,000
  seeded random masks and amounts 1 to 64.
- REQ-PXL-210 (saved slots): AC-PXL-210.1 is the round trip; AC-PXL-200.1 covers undo of slot changes.

## 5. Testing requirements

### TEST-PXL-208 — Verification of AC-PXL-208.1

- **Verifies:** AC-PXL-208.1
- **Method:** property comparison of the separable implementation with the direct definition of §2.2: all masks of a
  4 × 4 canvas for amounts 1 to 2 (every one of the 65,536 masks, exhaustive over the enumerated domain), and seeded random
  masks of up to 512 × 512 for amounts 1 to 64 (the AC-PXL-208.1 sample).

### TEST-PXL-209 — Verification of the canvas-boundary rule

- **Verifies:** AC-PXL-208.1
- **Method:** a fixed 8 × 8 canvas with a full-canvas mask: `Contract(1)` leaves a 6 × 6 block, `Expand(1)` leaves the
  full canvas, `Border(1)` leaves the outermost ring of 28 pixels. Expected values are written in the test, not computed
  by the implementation.

## 6. Edge cases

| Case | Result |
|---|---|
| `amount = 0` | err:mask.invalid_modify_amount (the range is 1 to 64) |
| `current = None` | err:mask.empty_selection |
| Contract removes every pixel | `None` (stored as no selection) |
| Expand next to the canvas edge | clipped at the edge |
| Border of a one-pixel selection with `amount = 1` | the pixel itself: `Erosion` is empty, so the band of width 1 is the whole selection |
| Save with `current = None` | removes the slot (ADR-0474) |
| Load with `combine = Replace` into a `current` that equals the slot | `current` is unchanged, so `previous` is unchanged (`state.md` §3.1, rule 3) |
