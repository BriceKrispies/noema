# References

Owner: ENV. External facts the ENV specification relies on, with their sources. Each entry states the fact used and
where the specification uses it.

| Fact used | Source | Used in |
|---|---|---|
| Bridson's fast Poisson-disk sampling: dart throwing from an active list, `k` candidates per active point (`k = 30` typical), annulus `[r, 2r)`, background grid cell `r/√n` for dimension `n` (`r/√2` in 2D), O(N) generation | Robert Bridson, "Fast Poisson Disk Sampling in Arbitrary Dimensions", SIGGRAPH 2007 Sketches. https://www.cs.ubc.ca/~rbridson/docs/bridson-siggraph07-poissondisk.pdf | `scatter.md` §4.2, `limits.md` §4 (`BRIDSON_K`) |
| Loose octree / loose quadtree: nodes overlap their neighbours by a looseness factor of 2; suited to objects that move each frame; less efficient than ordinary trees for static geometry | Thatcher Ulrich, "Notes on spatial partitioning" (loose octrees). http://www.tulrich.com/geekstuff/partitioning.html | Considered and rejected in ADR-0702 and `incremental.md` §3 |
| BLAKE3 keyed hashing and `derive_key` context mode, used for seeds, derived ids and content hashes | BLAKE3 specification. https://github.com/BLAKE3-team/BLAKE3-specs | `model-scene.md` `type:ObjectKey`, `incremental.md` §4 (through ADR-0103 and ADR-0207) |
| Canonical binary encoding by serde and postcard, enum variants by declaration index | postcard format specification. https://postcard.jamesmunns.com/ | `model-scene.md` §7 (through ADR-0202) |
| Half-open tile membership and the exact XZ rectangle query | Standard result of interval arithmetic; stated by ENV in `incremental.md` §2 and `spatial-lod.md` §1.2 | Tile and cell queries |
| Round-half-even rounding for `f64` to integer | IEEE 754-2019 `roundTiesToEven` | `depth-render.md` §3 (through contracts §10.7) |

## Notes

- The Bridson cell size is stated in the paper for dimension `n` as `r/√n`. ENV uses the 2D value `r/√2`.
- The BLAKE3 and postcard entries name the official project documentation; those pages were not fetched in this pass, so their statements are taken as the project's published definitions and are not re-verified here.
- The Ulrich source is a web page summarizing the author's notes, not a peer-reviewed paper. ENV uses it only to state
  the trade-off recorded in ADR-0702.
- Every other rule of ENV is defined in the ENV files or in the owner documents named in `_interfaces.md`.
