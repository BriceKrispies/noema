# Ledger WG-6754: the canonical encoder of `SimState`, `SimInput` and `RecordingBuilder` as blocks

The blocks are in `spec/physics/encoding.md` section 6 (`enc.*`). Rows are readings taken where the text is silent; the ones that change bytes are flagged and recorded as questions below with a recommendation (the reading taken is the recommendation).

## Readings taken

| # | Point | Reading | Source | Changes bytes |
|---|---|---|---|---|
| E1 | A tuple (`Hinge::limit`, `trigger_overlaps`, map entries) | A struct of its positional fields in order. | encoding.md section 1, "a struct without a row" | yes (see Q-E1) |
| E2 | A fixed-length array (`Dihedral::p`), a `ContentHash` | The elements in order, with no count. | encoding.md section 1 ("`ContentHash` is 32 bytes") | yes (see Q-E2) |
| E3 | `BTreeMap` | A `u64` count, then entries in ascending key order, read from the standard map in stored order (its key order is the derived order of the key). | encoding.md section 1 and row `0x01` | no, if the map keeps key order |
| E4 | `Id<T>` | `lo` (8 bytes LE) then `hi` (8 bytes LE) of the type `Id { hi, lo }`, which is `raw: u128` little-endian. | encoding.md section 1 | no |
| E5 | `tick_accounted` | Sixteen bytes two's complement (row says `i128`; `sim-state.md` declares `i64`). | encoding.md row `0x01`, ADR-0624 | no (value is the same) |
| E6 | `f64` | `f64.bits` of the value with `-0.0` replaced by `+0.0`, by the comparison `X == 0.0`. | encoding.md section 1 | no |
| E7 | Row defects corrected | `damping` removed from the `ConstraintState` list (ADR-1167 decision 7: the field is not in the struct); `target: Option<Transform>` removed from the `ColliderState` list (not in the struct, `sim-state.md` section 2). A row and its declaration must agree (AC-PHY-058.2). | encoding.md section 2, sim-state.md | yes |
| E8 | Rows placed for the build rotation | `Hinge` and `ConeTwist` end with `rest: Quat` (Q12). `encoding.md` did not list the variants; the table of `ResolvedConstraint` is added. | ADR-1167 follow-up, Q12 | yes |
| E9 | `SimInput` discriminants | Declaration order of `sim-state.md` section 5 (0 to 8). | encoding.md section 1 | no |
| E10 | `std.hash.blake3_derive_key` | Returns the 32 bytes as `array(u8)`; the result is wrapped as `ContentHash`. | WG-6753 | no |

## Questions for the coordinator

| Q | Point | Question | Options | Recommendation |
|---|---|---|---|---|
| Q-E1 | The encoding of tuples | encoding.md does not say how a tuple is encoded. | (a) Positional fields in order, no frame. (b) Not allowed: replace tuples by named structs. | (a): it is the only reading of "fields in declaration order" and adds no byte. Confirm, because it fixes the bytes of every hinge limit and trigger overlap. |
| Q-E2 | Fixed arrays and `ContentHash` | Is a fixed-length array written with a count? | (a) No count, elements in order. (b) A `u64` count. | (a): the length is part of the type, and the text says a `ContentHash` is 32 bytes. Confirm, since it fixes the bytes of every `Dihedral`. |
| Q-E3 | `tick_accounted` type | `sim-state.md` declares `i64`; `encoding.md` and ADR-0624 say `i128`. | (a) Change `sim-state.md` to `i128`. (b) Change the row to `i64` (8 bytes) and the arithmetic of `sim.next_step_ms`. | (a): `now_us * step_rate` is computed in `i128` (ADR-0624). The bytes already follow it. |
| Q-E4 | AC-PHY-060.1 and the degenerate GJK case | AC-PHY-060.1 says coincident centres of a sphere and a box give separation `-(r + half_extent_min)` and normal `(0, 1, 0)`; the GJK and EPA of `colliders.md` section 10.5 give the nearest face, whose normal is the box axis of the smallest half extent when centres coincide. They agree only when `y` is that axis. | (a) Change the AC to the nearest-face rule. (b) Add a rule to section 10.5 that a degenerate projection reports normal `(0, 1, 0)` and separation `-(r + half_extent_min)`. | (a), unless a game needs the vertical normal; (b) is a special case. Owner's choice (not an encoding point; found while reading the requirements). |
| Q-E5 | The step job input when it exceeds `JOB_INPUT_INLINE_MAX` | `sim.step_input` is `Inline(bytes)` of the frame `0x08` up to 64 MiB; above, `ByHash(h)` needs the hash function of the blob store, which no text states. `sim.step_cache_key` is `memo_key` (incremental-computation.md section 1.1: needs `canonical(kind)`, a `blake3::hash`) and `sim.step_job_id` is `derive_job_id` (needs the canonical encoding of an `EffectId`); both wait on the architecture encoders, which are not restated. | (a) Restate `memo_key`, `derive_job_id` and the `JobInput` identity as blocks after WG-6753 lands. (b) Leave them to the architecture units. | (a), as one task with the architecture canonical encoders. |

**Q-E1 to Q-E4 answered (owner, 2026-12-12), option (a) of each:** recorded in the Follow-up of ADR-1167. Q-E1 and Q-E2 are stated in `encoding.md` section 1, Q-E3 changes `tick_accounted` to `i128` in `sim-state.md`, `sandbox-control.md` and `commands.md`, and Q-E4 adds the coincident sphere and box rule to `colliders.md` section 10.5 with AC-PHY-060.1 rewritten. Row E5 is closed. Row E11: for a coincident sphere and box the normal is `+R_box e_k` when the sphere is `A` and `−R_box e_k` when the box is `A`, following the stated convention that the normal points from `B` toward `A` (`colliders.md` section 4.1, item 4 of section 10.5); the sphere leaves along `+R_box e_k` in either order. (An earlier reading took `+R_box e_k` for both orders, which contradicts that convention; corrected by the WG-6710 review.)
