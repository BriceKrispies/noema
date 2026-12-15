# Testing requirements of the raster core

Owner: RAS. Each `TEST-RAS-NNN` names the acceptance criteria and invariants it verifies and the method used. The
verification method of each acceptance criterion is in its own definition; these tests are the implementation's test
targets. Tests run on the stack, not per change (coordinator rule), and each suite must stay inside the budget of the
Eidovra test plan (VER).

## 19. Testing requirements

### TEST-RAS-001 — Tile grid and coordinate mapping

- **Verifies:** AC-RAS-001.1, AC-RAS-001.2
- **Method:** exhaustive

### TEST-RAS-002 — Sparse storage

- **Verifies:** AC-RAS-002.1, AC-RAS-002.2, INV-RAS-001
- **Method:** property

### TEST-RAS-003 — Structural sharing, copy cost and fill limit

- **Verifies:** AC-RAS-003.1, AC-RAS-003.2, AC-RAS-003.3, INV-RAS-004
- **Method:** property

### TEST-RAS-004 — Pure operations never panic

- **Verifies:** AC-RAS-004.1, AC-RAS-004.2, INV-RAS-002, INV-RAS-003
- **Method:** fuzz

### TEST-RAS-005 — Persisted record round trip and rejection

- **Verifies:** AC-RAS-005.1, AC-RAS-005.2
- **Method:** round-trip

### TEST-RAS-006 — Raw import and export, limits before allocation

- **Verifies:** AC-RAS-006.1, AC-RAS-006.2, AC-RAS-006.3, AC-RAS-006.4
- **Method:** round-trip

### TEST-RAS-010 — Canonical values

- **Verifies:** AC-RAS-010.1, AC-RAS-010.2, INV-RAS-010
- **Method:** exhaustive

### TEST-RAS-011 — Rgba and Grayscale conversion

- **Verifies:** AC-RAS-011.1, AC-RAS-011.2
- **Method:** exhaustive

### TEST-RAS-012 — Indexed to Rgba

- **Verifies:** AC-RAS-012.1
- **Method:** exhaustive

### TEST-RAS-013 — Fixed-point OKLab coordinates and nearest colour

- **Verifies:** AC-RAS-013.1, AC-RAS-013.2, AC-RAS-013.3
- **Method:** exhaustive for the tables and coordinates (agreement with the reference machine, ADR-0015); property for the nearest search

### TEST-RAS-014 — Buffer conversion between modes

- **Verifies:** AC-RAS-014.1, AC-RAS-014.2, INV-RAS-011
- **Method:** property

### TEST-RAS-015 — Session colour conversion

- **Verifies:** AC-RAS-015.1, AC-RAS-015.2, AC-RAS-015.3, AC-RAS-015.4, AC-RAS-015.5, AC-RAS-015.6
- **Method:** property

### TEST-RAS-020 — Palette value, limits and canonical entries

- **Verifies:** AC-RAS-020.1, AC-RAS-020.2, AC-RAS-020.3, INV-RAS-020
- **Method:** exhaustive

### TEST-RAS-021 — Index-preserving palette commands

- **Verifies:** AC-RAS-021.1, AC-RAS-021.2, AC-RAS-021.3, AC-RAS-021.4, AC-RAS-021.5, AC-RAS-021.6, AC-RAS-021.10, INV-RAS-021
- **Method:** property

### TEST-RAS-022 — Palette queries

- **Verifies:** AC-RAS-022.1, AC-RAS-022.2, AC-RAS-022.3, AC-RAS-022.4
- **Method:** property

### TEST-RAS-023 — Palette import and export commands

- **Verifies:** AC-RAS-023.1
- **Method:** round-trip

### TEST-RAS-024 — Library palette commands

- **Verifies:** AC-RAS-024.1
- **Method:** unit

### TEST-RAS-025 — Palette file round trip

- **Verifies:** AC-RAS-025.1, AC-RAS-025.2, AC-RAS-025.3
- **Method:** round-trip

### TEST-RAS-026 — Palette file malformed input

- **Verifies:** AC-RAS-026.1, AC-RAS-026.2, INV-RAS-022
- **Method:** fuzz

### TEST-RAS-027 — Palette commands remap pixel overrides

- **Verifies:** AC-RAS-021.7, AC-RAS-021.8, INV-RAS-021
- **Method:** integration

### TEST-RAS-028 — Default palette values

- **Verifies:** AC-RAS-020.4
- **Method:** exhaustive

### TEST-RAS-029 — Resize of the default palette

- **Verifies:** AC-RAS-021.9
- **Method:** unit

### TEST-RAS-030 — Opacity scaling

- **Verifies:** AC-RAS-030.1, AC-RAS-030.2
- **Method:** exhaustive

### TEST-RAS-031 — Integer source-over and bounded error

- **Verifies:** AC-RAS-031.1, AC-RAS-031.2, AC-RAS-031.3, AC-RAS-031.4, AC-RAS-031.5, AC-RAS-031.6, INV-RAS-030
- **Method:** exhaustive

### TEST-RAS-032 — Flatten pipeline and Indexed rule

- **Verifies:** AC-RAS-032.1, AC-RAS-032.2, AC-RAS-032.3, AC-RAS-032.4, AC-RAS-032.5
- **Method:** property

### TEST-RAS-033 — Separable blend formulas

- **Verifies:** AC-RAS-033.1, AC-RAS-033.2, AC-RAS-033.3, INV-RAS-031
- **Method:** exhaustive

### TEST-RAS-034 — Non-separable blend formulas

- **Verifies:** AC-RAS-034.1, AC-RAS-034.2, AC-RAS-034.3
- **Method:** property

### TEST-RAS-035 — pixel editor-named modes and range

- **Verifies:** AC-RAS-035.1
- **Method:** fuzz

### TEST-RAS-036 — pixel editor fixture agreement

- **Verifies:** AC-RAS-035.2, AC-RAS-035.3
- **Method:** snapshot (fixtures from pixel editor 1.3.18, consumed from VER; until they exist the parity matrix says `specified, unverified`)

### TEST-RAS-040 — Bayer matrices

- **Verifies:** AC-RAS-040.1
- **Method:** exhaustive

### TEST-RAS-041 — Dithering results and transparency

- **Verifies:** AC-RAS-041.1, AC-RAS-041.2, AC-RAS-041.3, AC-RAS-041.4, INV-RAS-040
- **Method:** property

### TEST-RAS-042 — Dither options in conversion

- **Verifies:** AC-RAS-042.1, AC-RAS-042.2, AC-RAS-042.3
- **Method:** property

### TEST-RAS-043 — Procedural dithering of shading bands

- **Verifies:** AC-RAS-043.1, AC-RAS-043.2
- **Method:** exhaustive

### TEST-RAS-050 — Integer lines

- **Verifies:** AC-RAS-050.1, AC-RAS-050.2, AC-RAS-050.3
- **Method:** exhaustive

### TEST-RAS-051 — Pixel-perfect filter

- **Verifies:** AC-RAS-051.1, AC-RAS-051.2, AC-RAS-051.3, AC-RAS-051.4
- **Method:** property

### TEST-RAS-052 — Rectangles and their limits

- **Verifies:** AC-RAS-052.1, AC-RAS-052.2
- **Method:** property

### TEST-RAS-053 — Ellipses

- **Verifies:** AC-RAS-053.1, AC-RAS-053.2
- **Method:** exhaustive

### TEST-RAS-054 — Outline effect

- **Verifies:** AC-RAS-054.1, AC-RAS-054.2, AC-RAS-054.3, AC-RAS-054.4, INV-RAS-050
- **Method:** property

### TEST-RAS-055 — Flood fill set and limits

- **Verifies:** AC-RAS-055.1, AC-RAS-055.2, AC-RAS-055.3, AC-RAS-055.4, AC-RAS-055.5, INV-RAS-061
- **Method:** property

### TEST-RAS-056 — Tolerance metric and magic wand

- **Verifies:** AC-RAS-056.1, AC-RAS-056.2
- **Method:** property

### TEST-RAS-057 — RasterMask set algebra and area limit

- **Verifies:** AC-RAS-057.1, AC-RAS-057.2, AC-RAS-057.3, AC-RAS-057.4, AC-RAS-057.5, AC-RAS-057.6, AC-RAS-057.7, INV-RAS-060, INV-RAS-062, INV-RAS-063
- **Method:** property

### TEST-RAS-060 — Nearest scaling

- **Verifies:** AC-RAS-060.1, AC-RAS-060.2, AC-RAS-060.3
- **Method:** property

### TEST-RAS-061 — Scale2x

- **Verifies:** AC-RAS-061.1, AC-RAS-061.2
- **Method:** property

### TEST-RAS-062 — RotSprite rotation

- **Verifies:** AC-RAS-062.1, AC-RAS-062.2, AC-RAS-062.3, AC-RAS-062.4, AC-RAS-062.5, INV-RAS-070
- **Method:** property

### TEST-RAS-080 — Error code table

- **Verifies:** AC-RAS-080.1, INV-RAS-080
- **Method:** static-analysis
- **Codes:** every code of `errors.md` §8 is checked to be constructed by at least one function: `err:raster.coord_out_of_range`, `err:raster.out_of_bounds`, `err:raster.mode_mismatch`, `err:raster.invalid_rect`, `err:raster.tile_limit_exceeded`, `err:raster.buffer_length_mismatch`, `err:raster.dimension_limit`, `err:raster.record_not_canonical`, `err:raster.palette_required`, `err:raster.no_opaque_entry`, `err:raster.use_remap`, `err:raster.index_unmapped`, `err:raster.area_limit_exceeded`, `err:raster.fill_out_of_bounds`, `err:raster.invalid_angle`, `err:raster.path_not_connected`, `err:raster.empty_colour`, `err:palette.index_out_of_range`, `err:palette.size_limit`, `err:palette.min_size`, `err:palette.name_invalid`, `err:palette.entry_in_use`, `err:palette.entry_is_transparent`, `err:palette.library_not_found`, `err:palette.remap_too_large`, `err:palette.bad_format`, `err:palette.format_unsupported`

### TEST-RAS-090 — Pixel surface payload

- **Verifies:** AC-RAS-090.1, AC-RAS-090.2, INV-RAS-090
- **Method:** static-analysis for the field set; property for the texel counts, checked against GEO's `texel_counts`

### TEST-RAS-091 — Bound sprite belongs to the same document

- **Verifies:** AC-RAS-091.1
- **Method:** property

## 19.1 Test budget and fixtures

- Exhaustive tests of 16 777 216 colour triples (AC-RAS-013.1, AC-RAS-021.6) run once per stack, not per change.
- Under ADR-0015 the core is emitted by Noema. Where Noema has a definition of a RAS function, its test is the agreement
  of the emitted code with Noema's reference machine over the stated inputs, not a hand-written harness. The integer
  tables of ADR-0361 are checked by the same agreement.
- The pixel editor parity fixtures named by AC-RAS-035.2 and AC-RAS-035.3 are produced by the owner from pixel editor 1.3.18 and consumed
  from VER (`_interfaces.md`). The palette chunk layout of `palette-formats.md` §8.5 is verified against the pixel editor file
  specification (fetched 2026-12-07) and by the round trip of AC-RAS-025.1; once the fixtures exist, by files written by
  pixel editor 1.3.18. Until they exist the corresponding parity claims are recorded as `specified, unverified` in the parity matrix.
- Golden images are not used by RAS; RAS outputs are pixel values checked directly, and the fixture comparisons of TEST-RAS-036
  are snapshot comparisons of recorded pixel values, not image files.

## 20. Acceptance criteria

The acceptance criteria are defined in the files named in `index.md` §20. This file lists the tests that verify them. Every
`REQ-RAS` requirement has at least one `TEST-RAS` item that verifies one of its criteria.

## References

- `spec/traceability/identifiers.md` §5 (verification methods).
- `spec/verification/` (VER; the test strategy this file follows).
