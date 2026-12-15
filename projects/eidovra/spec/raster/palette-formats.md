# Palette file formats

Owner: RAS. The byte-level formats of palette files, the parser and writer of each, and the limits that
apply before any allocation. Palette values and commands are in `palette.md`. The PNG container is decoded
and encoded by EXP (`export/`); RAS receives decoded RGBA pixels and derives palettes from them (§8.6).

## 6. Data structures

### type:PaletteFormat

- **Owner:** RAS

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum PaletteFormat {
    Gpl,        // GIMP palette, text (.gpl)
    JascPal,    // JASC-PAL, text (.pal)
    Act,        // Adobe Colour Table, binary (.act)
    Hex,        // one colour per line, hexadecimal text (.hex)
    PxlPalette, // Eidovra container of one pixel editor palette chunk (0x2019) (.pxl-palette), §8.5
}
```

The format determines which fields survive a round trip. Table in §7.

### type:PaletteFileLimits

- **Owner:** RAS

```rust
pub struct PaletteFileLimits;
impl PaletteFileLimits {
    pub const MAX_FILE_BYTES: usize = 1_048_576;   // 1 MiB; a longer input returns palette.size_limit
    pub const MAX_LINES: usize = 65_536;           // text formats
    pub const MAX_LINE_BYTES: usize = 1_024;       // text formats; longer lines return palette.bad_format
    pub const ACT_BASE_BYTES: usize = 768;         // 256 * 3
    pub const ACT_WITH_COUNT_BYTES: usize = 772;   // base plus big-endian u16 count and u16 transparent index
}
```

## 7. Formats and what they store

| Format | Stores RGB | Stores alpha | Stores names | Entries | pixel editor parity state |
|---|---|---|---|---|---|
| Gpl | yes | no (import: 255) | yes | 1..=256 | pixel editor writes a `Channels: RGBA` header line, which the parser skips (§8.1). Parity of the body: verified by VER fixture (not yet recorded). |
| JascPal | yes | no (import: 255) | no | 1..=256 | pixel editor imports and exports JASC-PAL `.pal`; recorded by community sources only (see References). Fixture-verified by VER: not yet recorded. |
| Act | yes | no (import: 255) | no | 1..=256 (the count `C` is stored, §8.3) | pixel editor imports `.act` through a community script, not in official documentation. Fixture-verified by VER: not yet recorded. |
| Hex | yes | yes, when 8 digits | no | 1..=256 | Listed as supported in a third-party reference (see References). Fixture-verified by VER: not yet recorded. |
| PxlPalette | yes | yes | yes | 1..=256 | Not an pixel editor extension. The chunk body (§8.5) is the pixel editor palette chunk 0x2019 and is verified against the pixel editor file specification; the container is an Eidovra decision (ADR-0355). |

The parity state column is the only record of parity status for these formats: `not yet recorded` means the VER
fixture set (`_interfaces.md`, consumed from VER) must produce the state before any claim of parity is made. No
format is claimed as pixel editor-identical in this file.

Round-trip exactness (REQ-RAS-025): `import(export(p)) == p` holds for every palette whose entries all have
alpha 255 and, for formats with names, whose names are valid `PaletteName` values. For Act, the export stores the count
`C = len` (§8.3), so a palette of any length from 1 to 256 imports with that same length; the padding after the `C`
entries is not an entry. Hex export of a palette with any alpha below 255 writes 8 digits, so Hex round-trips alpha.
Every entry of every palette is canonical (`palette.md` §6), so the round trip also holds for alpha-0 entries.

## 8. Formats

### 8.1 GPL

Text, UTF-8, lines separated by LF or CRLF.

```
GIMP Palette
Name: <palette name, or Untitled>
Columns: 0
#
  0   0   0	Black
255 255 255	White
```

Import:

1. Line 1 must be exactly `GIMP Palette` (CR stripped). Otherwise `palette.bad_format`.
2. Header lines (`Name:`, `Columns:`) and lines beginning with `#` after optional whitespace are skipped.
   A blank line is skipped. The `Name:` value is not stored (the palette value has no name).
3. An entry line is three decimal integers `R G B` separated by spaces or tabs, optionally followed by a tab
   and a name. The name is the rest of the line after that tab with trailing whitespace removed. An empty name
   is `None`.
4. Each channel must be a decimal integer in `0..=255`; anything else returns `palette.bad_format`.
5. Entries have alpha 255 and are canonical. A name that fails `PaletteName::new` returns `palette.name_invalid`.
6. The number of entries must be `1..=256`. Zero entries returns `palette.bad_format`; more returns
   `palette.size_limit`.

Export: header `GIMP Palette`, then `Name: <name>`, `Columns: 0`, `#`, then one line per entry: each channel
right-aligned in width 3, a tab, and the name or the empty string when absent. Line endings LF. `<name>` is the
name of the `LibraryPalette` being exported when the export target is a library palette, and `Untitled` for a
sprite target (the sprite palette has no name, `palette.md` §6.3).

### 8.2 JASC-PAL

Text. Line endings LF or CRLF, both accepted; export writes CRLF.

```
JASC-PAL
0100
<N>
R G B
...
```

Import: line 1 is `JASC-PAL`; line 2 is `0100`; line 3 is `N`, a decimal integer `1..=256`. Then exactly `N`
lines of three decimal integers `0..=255` separated by single spaces. Blank lines after the last entry are
ignored. Any other line, or fewer or more than `N` entries, returns `palette.bad_format`. Names are `None`,
alpha is 255.

Export: the three header lines followed by the entries, each `R G B`.

### 8.3 ACT

Binary Adobe Colour Table.

- Base layout: 256 consecutive triples `R, G, B` (768 bytes). Entries not used by the palette are `0, 0, 0`.
- Extended layout (772 bytes): the base, then a big-endian `u16` colour count `C` and a big-endian `u16`
  transparent index `T`.

Import:

1. A length of 768 bytes gives 256 entries.
2. A length of 772 bytes gives `C` entries, where `C` must be `1..=256`, else `palette.bad_format`. The field
   `T` is read and ignored: the transparent index is a property of the buffer, not of the palette.
3. Input longer than `MAX_FILE_BYTES` returns `palette.size_limit` before any other check. Any other length
   returns `palette.bad_format`.
4. Entries have alpha 255, no names, and are canonical.

Export: always the 772-byte extended layout. `C = len`, `T = 0xFFFF` (no transparent index is stored in a
palette). The 256 triples are the entries followed by black padding.

### 8.4 HEX

Text, one colour per line.

- Each non-blank line, after trimming whitespace, is an optional `#` followed by exactly six or exactly eight
  hexadecimal digits (`0-9`, `a-f`, `A-F`). Six digits give `RRGGBB` with alpha 255; eight give `RRGGBBAA`.
- Lines that are not of this shape return `palette.bad_format`.
- Entries have no names. Entries are canonicalised (an alpha-0 entry with colour is stored as zero colour).

Export: one line per entry with uppercase digits. Six digits when the entry's alpha is 255, eight digits otherwise.

### 8.5 PxlPalette

The Eidovra container `.pxl-palette` holds exactly one palette chunk body in the layout of the pixel editor palette
chunk (type `0x2019`). The layout is verified against the pixel editor file specification
(https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md, Palette Chunk section, read 2026-12-07):
`DWORD` new palette size, `DWORD` first index, `DWORD` last index, `BYTE[8]` reserved, then per entry a `WORD`
flags (bit 0 "Has name"), `BYTE` red, green, blue, alpha, and, when bit 0 is set, a `STRING` name (`WORD` byte
length then UTF-8 bytes, no terminator). All integers are little-endian. The container adds no header: the file is
the chunk body. The extension is not used by pixel editor; the choice is recorded in ADR-0355.

```
u32  total entry count                  // 1..=256
u32  first index changed                // must be 0
u32  last index changed                 // must be total - 1
8 bytes reserved                        // must be zero (rule below)
for each entry:
    u16  flags                          // bit 0: name follows; bits 1..=15 must be zero
    u8   red, green, blue, alpha
    if bit 0: u16 name length, then name bytes (UTF-8)
```

Import:

1. `first` must be 0 and `last` must be `total - 1`, else `palette.bad_format`.
2. Each `flags` word with any bit in `1..=15` set returns `palette.bad_format`. Bit 0 selects whether a name follows.
3. Each of the 8 reserved bytes must be zero, else `palette.bad_format`. This is the strict rule: a file written by
   another tool with non-zero reserved bytes is rejected, not accepted with loss.
4. Name bytes must be valid `PaletteName` values, else `palette.name_invalid`. Name bytes that are not valid UTF-8
   return `palette.bad_format`.
5. Trailing bytes after the last entry return `palette.bad_format`.
6. Entries are canonical (`palette.md` §6).

Export: `first = 0`, `last = len - 1`, `flags` bit 0 set exactly when the entry has a name, reserved bytes zero, alpha
written as stored.

### 8.6 Derivation of a palette from decoded RGBA

`palette_from_rgba(width, height, bytes)` takes decoded straight-alpha RGBA pixels (`4 * width * height` bytes;
the boundary decodes PNG and passes the pixels). Each pixel is first canonicalised (`colour-modes.md` §8.1), so an
alpha-0 pixel with colour and an alpha-0 pixel without colour count as one value. It returns the palette of the
distinct canonical RGBA values in first-seen row-major order. More than 256 distinct values returns
`palette.size_limit`. Zero distinct values cannot occur for `width, height >= 1`. A length mismatch returns
`palette.bad_format`. Dimensions are limited to `1..=65 535` per axis (`raster.dimension_limit` otherwise) and the
total to `MAX_FILE_BYTES / 4` pixels (`palette.size_limit` otherwise).

Export to PNG is the boundary's job: RAS returns the palette entries as a `width = len`, `height = 1` RGBA
image through `palette_to_rgba(p)`, which EXP encodes.

## 8.7 Dispatch

| Function | Input | Output |
|---|---|---|
| `parse_palette(format, bytes)` | `PaletteFormat`, `&[u8]` | `Palette` or `palette.bad_format`, `palette.name_invalid`, `palette.size_limit` |
| `write_palette(format, palette, name)` | `PaletteFormat`, `&Palette`, `Option<&PaletteName>` | `Vec<u8>` (infallible) |

`name` is used only by the GPL `Name:` line (§8.1); every other format ignores it. `write_palette` cannot fail: every
`Palette` value satisfies the limits of `palette.md` §6, so every output is within the format's range. `parse_palette`
checks `MAX_FILE_BYTES` before any other step.

## 9. Algorithms

Parsing is a single forward pass over the bytes. Text formats split on LF after removing a trailing CR. Each
integer is parsed digit by digit with overflow checks (values beyond `255` are rejected as soon as they exceed
the range). Binary formats use fixed offsets and check every length before reading.

## 10. State transitions

Parsing and writing are pure. A failed parse leaves the target palette unchanged (the command contract,
`palette.md` §6.5).

## 11. Mathematical semantics

Channel values are integers in `0..=255`. Alpha is 255 where the format stores none. The formats define no colour
space: values are the sRGB-encoded numbers of `colour-modes.md` §16.

## 12. Invariants

#### INV-RAS-022 — Parsed palettes are valid
- **Statement:** `parse_palette` returns a `Palette` that satisfies INV-RAS-020, or an error, for every input byte sequence.
- **Verification:** fuzz

```formal
statement := all(Q, ras.parse_case,
        holds(result.is_ok(palette.parse_palette(format(Q), bytes(Q))))
        => (holds(array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) >= 1 and array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) =< 256) & all(I, u8, holds(I < array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))))) => (holds(palette.canonical_entry(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) == array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) & (holds(option.is_some(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)))) => holds(palette.name_ok(option.value(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)))))))))).
evidence := universal.
```

## 13. Error behaviour

Errors from this file: `palette.bad_format` (syntax, lengths, ranges, flags, reserved bytes), `palette.name_invalid`
(name rules), `palette.size_limit` (more than 256 entries, or input longer than `MAX_FILE_BYTES`),
`palette.format_unsupported` (an unknown format tag at the command boundary). Every error names the first failing
check. No partial palette is returned.

## 14. Edge cases

- GPL with a name containing a tab: the name is the text after the first tab that follows the three integers.
- JASC-PAL with `N = 0`: rejected (`palette.bad_format`).
- ACT with 772 bytes and `C = 0`: rejected. With `C = 257`: rejected.
- HEX line `#FFFFFFF` (seven digits): rejected.
- An pixel editor palette chunk with `total = 256` and a name of 64 bytes: accepted.
- An `.pxl-palette` entry with flags `0x0002`: rejected (`palette.bad_format`). With a non-zero reserved byte: rejected.
- A file of `MAX_FILE_BYTES + 1` bytes in any format: `palette.size_limit`.
- Decoded RGBA with exactly 256 distinct canonical values: accepted; 257: `palette.size_limit`.

## 15. Resource constraints

`MAX_FILE_BYTES` is checked first. Parsing allocates at most one entry per 3 input bytes: every format needs at least 3 input bytes per entry
(ACT: 3 bytes; GPL and JASC-PAL: 6 bytes including the line ending; HEX: 7 bytes). The entry count is capped at 256 before any entry is pushed.

## 16. Platform considerations

All formats are byte-defined. Line endings are read as LF or CRLF on every platform, so the same file parses
identically natively and in the browser.

## 17. Security considerations

Palette files are untrusted input. The size limit, the entry-count limit and the line-length limit are checked
before the data they guard is copied. Names are validated before use, so a file cannot inject control characters
into a name. No format executes or interprets content.

## 18. Interaction behaviour

Import and export surfaces are in `palette.md` §6.5 and §6.6. The boundary chooses the format from the file
extension (`.gpl`, `.pal`, `.act`, `.hex`, `.pxl-palette`) or from the user's selection; RAS receives the format
explicitly.

## 19. Testing requirements

`TEST-RAS-025` (round trip), `TEST-RAS-026` (malformed input) in `testing.md`.

## 20. Acceptance criteria

### REQ-RAS-025 — Palette round trip per format

- **Statement:** Each format's export followed by import yields the same palette, for every palette the format can represent (§7).
- **Priority:** must

#### AC-RAS-025.1 — Exact round trip for each format

- **Criterion:** For 500 random palettes of each length class (1, 2, 16, 255, 256) with alpha 255 and valid names, `parse_palette(f, write_palette(f, p, None)) == p` for `f` in {Gpl, PxlPalette}. For `f` in {JascPal, Hex}, which store no names (§7), the same test uses palettes with alpha 255 and no names. For Act the test covers every length from 1 to 256 with unnamed alpha-255 entries, and each round trip returns the same length (`C = len`, §8.3). For Hex and PxlPalette with random alpha, and for random alpha-0 entries of any colour, the round trip holds for 500 palettes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_palettes(500, lengths([1, 2, 16, 255, 256]), alpha(255), valid_names(), formats([Gpl(), PxlPalette()])),
          random_palettes(500, lengths([1, 2, 16, 255, 256]), alpha(255), unnamed(), formats([JascPal(), Hex()])),
          palettes_of_every_length(1, 256, alpha(255), unnamed(), formats([Act()])),
          random_palettes(500, alpha(random), formats([Hex(), PxlPalette()])),
          random_palettes(500, alpha(0), colour(random))].
forward := [write_palette(F, P, None())].
backward := [parse_palette(F, written)].
samples := 500.
expect := [parse_palette(F, write_palette(F, P, None())) == Ok(P), act_round_trip_length == palette_length, hex_and_asepalette_round_trip_with_random_alpha == Ok(P), alpha_zero_entries_round_trip == Ok(P)].
```

#### AC-RAS-025.2 — Output sizes

- **Criterion:** `write_palette(Act, p, _)` is exactly 772 bytes for every palette; `write_palette(PxlPalette, p, _)` is exactly `12 + 8 + sum over entries of (6 + (2 + name bytes when the entry is named))` bytes, checked for 500 random palettes. Here `12` is the three `u32` fields and `8` the reserved bytes, and the per-entry `6` is `flags` plus RGBA.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, palette,
        holds(array.len(palette.write_palette(Act(), P, None())) == 772
              and array.len(palette.write_palette(PxlPalette(), P, None())) == 12 + 8 + array.sum(array.map(palette.pxl_entry_size, entries(P))))).
evidence := sampled(gen.RandomPalette, 500).
```

#### AC-RAS-025.3 — GPL name line

- **Criterion:** `write_palette(Gpl, p, Some(name))` writes `Name: <name>` and `write_palette(Gpl, p, None)` writes `Name: Untitled`. Parsing either output returns the same palette.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, palette, all(N, str,
        holds(palette.name_ok(N))
        => (holds(palette.gpl_name_line(palette.write_palette(Gpl(), P, Some(N))) == str.concat("Name: ", N)
                  and palette.gpl_name_line(palette.write_palette(Gpl(), P, None())) == "Name: Untitled"
                  and palette.parse_palette(Gpl(), palette.write_palette(Gpl(), P, Some(N))) == palette.parse_palette(Gpl(), palette.write_palette(Gpl(), P, None())))))).
evidence := universal.
```

### REQ-RAS-026 — Strict parsing of malformed palette files

- **Statement:** Every malformed input is rejected with the code named in §8, and no input causes a panic or allocation beyond the limits of §15.
- **Priority:** must

#### AC-RAS-026.1 — Rejection table

- **Criterion:** Each of the malformed inputs of §14, and 10 000 random byte strings of each format's length classes, returns the error named in §8 or a valid palette satisfying INV-RAS-020. The `PxlPalette` rejections for flags bits 1..=15 and for each non-zero reserved byte are included in the table. Zero panics in 10 000 000 fuzz iterations in total.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := (all(Q, ras.malformed_input_14,
        (holds(result.is_ok(palette.parse_palette(format(Q), bytes(Q)))) => (holds(array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) >= 1 and array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) =< 256) & all(I, u8, holds(I < array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))))) => (holds(palette.canonical_entry(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) == array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) & (holds(option.is_some(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)))) => holds(palette.name_ok(option.value(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I))))))))))
        & (holds(\+ result.is_ok(palette.parse_palette(format(Q), bytes(Q)))) => holds(palette.parse_palette(format(Q), bytes(Q)) == Err(named_error(Q))))))
    & (all(Q, ras.parse_case,
        (holds(result.is_ok(palette.parse_palette(format(Q), bytes(Q)))) => (holds(array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) >= 1 and array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) =< 256) & all(I, u8, holds(I < array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))))) => (holds(palette.canonical_entry(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) == array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)) & (holds(option.is_some(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I)))) => holds(palette.name_ok(option.value(name(array.at(entries(result.ok(palette.parse_palette(format(Q), bytes(Q)))), I))))))))))
        & (holds(\+ result.is_ok(palette.parse_palette(format(Q), bytes(Q)))) => holds(array.any(palette.format_error_codes(), str.same(result.error(palette.parse_palette(format(Q), bytes(Q)))))))))
    & (all(Q, ras.parse_case, holds(\+ raster.panics(palette.parse_palette(format(Q), bytes(Q)))))).
evidence := [universal, sampled(gen.RandomBytesPerFormat, 10000), sampled(gen.FuzzParseCase, 10000000)].
```

#### AC-RAS-026.2 — Size limit precedes parsing

- **Criterion:** An input of `MAX_FILE_BYTES + 1` bytes returns `palette.size_limit` in every format, and the parser reads no byte beyond the first `MAX_FILE_BYTES` (checked with an instrumented reader).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, palette_format, all(B, array(u8),
        holds(array.len(B) == limit.max_file_bytes + 1)
        => holds(palette.parse_palette(F, B) == Err("palette.size_limit")
                 and palette.parse_bytes_read(F, B) =< limit.max_file_bytes))).
evidence := universal.
```

## References

- GIMP palette file format (`.gpl`), text header and entry layout, as used by GIMP and Krita.
- JASC-PAL (Paint Shop Pro palette), three-line header and `R G B` entries.
- Adobe Colour Table (`.act`), 768-byte base and 772-byte count extension.
- pixel editor file specification, Palette Chunk (0x2019), https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched 2026-12-07: field order, flag bit 0 "Has name", STRING = WORD length plus UTF-8 bytes).
- pixel editor palette file support, third-party summary listing `.gpl`, `.pal`, `.hex` (https://mintlify.com/pixel-editor/pixel-editor/workspace/color-palette, fetched via search 2026-12-07; not official). Official palette-format page not located; DEF-RAS-R1-010 records this as an open parity item for VER.
- pixel editor community notes on `.gpl` `Channels: RGBA` and `.act` support by script (https://community.pixel-editor.org/t/import-export-for-aco-act-and-pxl-palette-files/20630), not official.
- ADR-0006, ADR-0352, ADR-0355 in `spec/decisions/`.
