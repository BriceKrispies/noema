# Palettes and palette commands

Owner: RAS. Namespace `palette` (contracts.md §9.1). This file defines the palette value, its limits,
the index-preserving operations on it, the `palette.*` commands and queries, and the index remap that
keeps pixels correct when indices move. File formats are in `palette-formats.md`.

## 6. Data structures

### type:PaletteName

- **Owner:** RAS
- **Generator:** gen.PaletteName

Entry name. Between 1 and 64 bytes of UTF-8, no control characters (U+0000..U+001F and U+007F), and
no leading or trailing whitespace. Names are compared bytewise. Names are not unique. Whitespace is the Unicode `White_Space` property (Rust `char::is_whitespace`, the characters `str::trim` removes), which is what `char.is_whitespace` of the formula below tests. The ASCII whitespace characters other than U+0020 are control characters and are refused already.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.palette_name_max` | `64` | bytes | `INV-RAS-020` |
| `limit.palette_max_entries` | `256` | entries | `REQ-RAS-020` |
| `limit.palette_min_entries` | `1` | entries | `REQ-RAS-020` |

```noema palette.name_ok
def palette.has_control :: str -> u64 -> bool.
palette.has_control(S, I) :=
    (   I >= str.byte_len(S) -> false
    ;   C is str.byte_at(S, I),
        (   C =< 31 or C == 127 -> true
        ;   palette.has_control(S, I + 1) ) ).

def palette.edge_space :: str -> bool.
palette.edge_space(S) :=
    (   str.byte_len(S) < 1 -> false
    ;   str.ws_at(S, 0) or str.ws_at(S, str.char_start_at_or_before(S, str.byte_len(S) - 1)) ).

def palette.name_ok :: str -> bool.
palette.name_ok(S) :=
    N is str.byte_len(S),
    (   N < limit.palette_min_entries -> false
    ;   N > limit.palette_name_max -> false
    ;   palette.has_control(S, 0) -> false
    ;   palette.edge_space(S) -> false
    ;   true ).
```

`PaletteName::new(s)` returns the name when `palette.name_ok(s)` and `palette.name_invalid` otherwise (INV-RAS-020, AC-RAS-020.2).

```noema gen.PaletteName
def gen.PaletteName :: u64 -> u64 -> palette_name_class -> str.
gen.PaletteName(Seed, Case, valid) :=
    str.printable_ascii_trimmed(seed.derive(Seed, "valid"), Case, rand.range(seed.derive(Seed, "len"), Case, 1, limit.palette_name_max)).
gen.PaletteName(Seed, Case, empty) := "".
gen.PaletteName(Seed, Case, too_long) :=
    str.printable_ascii_trimmed(seed.derive(Seed, "long"), Case, rand.range(seed.derive(Seed, "len"), Case, limit.palette_name_max + 1, 4 * limit.palette_name_max)).
gen.PaletteName(Seed, Case, control) :=
    str.with_byte_at(gen.PaletteName(Seed, Case, valid),
        rand.range(seed.derive(Seed, "at"), Case, 0, str.byte_len(gen.PaletteName(Seed, Case, valid)) - 1),
        rand.pick(seed.derive(Seed, "byte"), Case, [0, 9, 10, 31, 127])).
gen.PaletteName(Seed, Case, edge_space) :=
    str.concat(" ", gen.PaletteName(Seed, Case, valid)).
```

The generator of AC-RAS-020.2 draws the five classes of that criterion: `valid` (printable ASCII with a non-whitespace first and last character; the multibyte UTF-8 part of the accepted class is a second
generator over valid code points, drawn the same way), `empty`, `too_long`, `control` and `edge_space`. The edge-space class uses U+0020, a character of `White_Space`.

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct PaletteName(String);

impl PaletteName {
    pub const MAX_BYTES: usize = 64;
    pub fn new(s: &str) -> Result<PaletteName, RasError>; // err: palette.name_invalid
}
```

### type:PaletteEntry

- **Owner:** RAS
- **Generator:** gen.PaletteEntry

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PaletteEntry {
    pub rgba: Rgba8,                 // straight alpha; canonical (colour-modes.md §8.1)
    pub name: Option<PaletteName>,
}
```

The alpha of an entry is part of the entry's colour. `indexed_to_rgba` returns it (colour-modes.md §8.3),
and the nearest-colour search ignores it (colour-modes.md §8.5). Every constructor and every command that
stores an entry stores `canonicalise(rgba)`, that is `colour-modes.md` §8.1 applied to `rgba`, so two entries
that differ only in the colour under alpha 0 cannot exist (INV-RAS-010).

```noema gen.PaletteEntry
def gen.PaletteEntry :: u64 -> u64 -> palette_entry.
gen.PaletteEntry(Seed, Case) :=
    PaletteEntry(
        Rgba8(rand.range(seed.derive(Seed, "r"), Case, 0, 255), rand.range(seed.derive(Seed, "g"), Case, 0, 255),
              rand.range(seed.derive(Seed, "b"), Case, 0, 255),
              rand.pick(seed.derive(Seed, "a"), Case, [0, rand.range(seed.derive(Seed, "alpha"), Case, 0, 255), 255])),
        rand.pick(seed.derive(Seed, "name"), Case,
            [None(), Some(gen.PaletteName(seed.derive(Seed, "entry_name"), Case, valid))])).
```

The generator draws alpha 0 with the other colour channels random one time in three, which is the case of AC-RAS-020.3 (a random colour under alpha 0).

### type:Palette

- **Owner:** RAS

An ordered list of 1 to 256 entries. The position of an entry is its `PaletteIndex`. A sprite holds one
palette (ASE `Sprite` field `palette`); a library holds more (§6.3).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Palette {
    entries: Vec<PaletteEntry>,   // 1 <= len <= 256 (INV-RAS-020); every rgba canonical
}

impl Palette {
    pub const MAX_ENTRIES: usize = 256;
    /// Canonicalises every entry's rgba. palette.min_size for 0 entries, palette.size_limit above 256.
    pub fn new(entries: Vec<PaletteEntry>) -> Result<Palette, RasError>;
    pub fn len(&self) -> usize;
    pub fn entry(&self, i: PaletteIndex) -> Option<&PaletteEntry>;
    pub fn entries(&self) -> &[PaletteEntry];
}
```

`Vec` is used because a palette is at most 256 small values; the palette is copied by value, which is
bounded (ADR-0009 allows plain `Vec` for local values). The length is checked before the entries are
canonicalised or copied (§16).

```noema palette.new
def palette.canonical_entry :: palette_entry -> palette_entry.
palette.canonical_entry(PaletteEntry(Colour, Name)) := PaletteEntry(colour.canonicalise(Colour), Name).

def palette.new :: array(palette_entry) -> result(palette, ras_error).
palette.new(Entries) :=
    (   array.len(Entries) < limit.palette_min_entries -> Err(err:palette.min_size)
    ;   array.len(Entries) > limit.palette_max_entries -> Err(err:palette.size_limit)
    ;   Ok(Palette(array.map(palette.canonical_entry, Entries))) ).
```

The kernel image of the private `entries` field is the array of the clause above; the privacy of the Rust type is not part of the image, so INV-RAS-020 is a property of every state
the commands reach (the constructors above and the `apply_*` functions are the only producers of a `Palette`), not of every value the kernel can build.

### type:LibraryPalette

- **Owner:** RAS

A named palette in the project's shared palette library (contracts.md §3.1). It is the only palette type that
carries an id. Its id prefix is `pal_`; DATA registers that prefix for this type (DEF-DATA-R7-750). `Palette` has no prefix (§6.3).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LibraryPalette {
    pub id: Id<LibraryPalette>,
    pub name: PaletteName,
    pub palette: Palette,
}
```

### type:PaletteTarget

- **Owner:** RAS

The palette a command or query acts on.

```rust
pub enum PaletteTarget {
    Sprite { document: Id<Document>, sprite: Id<Sprite> }, // Sprite is owned by ASE; its palette field is a Palette
    Library(Id<LibraryPalette>),
}
```

The `Sprite` variant carries the document that holds the sprite, so every sprite-target command and query addresses its
document without a search (rulings-r1 R3.6; DEF-RAS-R11-201). `document` and `sprite` are the arguments of EDIT's
`remap_pixel_payloads` (§8.4).

Sprite targets change the pixels of every cel of that sprite whenever indices move (§8.4), except when the
sprite's mode is Rgba or Grayscale (§8.4.1). Library targets are not referenced by pixels, so their index moves
change no pixel.

### type:PaletteIndexMap

- **Owner:** RAS

The result of an index-moving operation. It is defined over the old palette length `old_len`: an index below
`old_len` maps to its new index or to `None` when the entry is removed. An index at or beyond `old_len` is not a
palette entry (it is the transparent index of a mode that lies outside the palette, `colour-modes.md` §14), so it
passes through unchanged. The map is total over the 256 possible old indices.

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PaletteIndexMap {
    old_len: usize,                    // 0..=256, the length of the palette before the operation
    map: [Option<PaletteIndex>; 256],  // map[old] for old < old_len; unused beyond it
}

impl PaletteIndexMap {
    /// identity over 0..len: old_len = len, map[i] = Some(i) for i < len, None otherwise.
    pub fn identity(len: usize) -> PaletteIndexMap;
    /// old >= old_len: Some(old) (pass-through). Otherwise map[old].
    pub fn get(&self, old: PaletteIndex) -> Option<PaletteIndex>;
    pub fn old_len(&self) -> usize;
}
```

The map is the only way an index-moving operation reports its effect; no operation changes indices
silently (INV-RAS-021).

### type:PaletteSortKey

- **Owner:** RAS

```rust
pub enum PaletteSortKey {
    Lightness,   // OKLab L, ascending
    Hue,         // achromatic entries first (key -1), then the integer OKLab hue key of colour-modes.md §8.4a, ascending (§8.5)
    Name,        // bytewise name, ascending; entries without a name sort last
}
```

### type:PaletteUsage

- **Owner:** RAS

The result of `qry:palette.usage`. `pixels[i]` is the pixel count of index `i` (`index_usage`) and `cels[i]` is the number of buffers of the slice that hold at least one pixel of index `i`
(`index_cels`; the buffers are the ones `index_usage` counts over, and an empty pixel of an Indexed buffer counts under its transparent index as there).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PaletteUsage {
    pub pixels: [u64; 256],
    pub cels: [u32; 256],
}
```

## 6.1 Identifiers and namespace summary

| Kind | Identifier |
|---|---|
| Command | `cmd:palette.add`, `cmd:palette.remove`, `cmd:palette.move`, `cmd:palette.edit`, `cmd:palette.resize`, `cmd:palette.sort`, `cmd:palette.import`, `cmd:palette.library_create` |
| Query | `qry:palette.get`, `qry:palette.nearest`, `qry:palette.usage`, `qry:palette.export` |
| Invariants | `INV-RAS-020`, `INV-RAS-021` |

## 6.2 Palette limits and naming

- Length is 1 to 256 (`palette.size_limit` above, `palette.min_size` below).
- An entry name is optional. When present it satisfies `PaletteName` (`palette.name_invalid`).
- A palette with one entry is valid. A palette with zero entries is never constructed.
- A new sprite's palette is `default_palette(mode)` of §8.8: 16 entries for every colour mode.

## 6.3 Palette values and their scope

A `Palette` is a value. `LibraryPalette` gives it an identity for the project library. A sprite's palette
has no separate identity; it is addressed as `PaletteTarget::Sprite`.

## 6.4 Index maps and remapping

**Effect references (WG-6849, `editor/non-destructive/fx-bake.md` §6).** Every index-changing palette command also rewrites the palette references held by the non-destructive state of the sprite (`ColourRef::Index`, gradient map stops, replacement entries) with the same index map, in the same history entry; `qry:palette.usage` counts those references as uses, and `err:palette.entry_in_use` counts them in its `count` detail. The carrier of the references (`Sprite.fx`) is requested from ASE (`tools/eidovra-spec/requests-WG-6849-edit.md`, rows 1 and 7).

`PaletteIndexMap` is applied to pixel data by `remap_indices` (`pixel-buffer.md` §7):

```rust
pub fn remap_indices(buf: &PixelBuffer, map: &PaletteIndexMap) -> Result<PixelBuffer, RasError>;
```

- For an Indexed buffer, every stored non-transparent index `i` becomes `map.get(i)`. If `i >= map.old_len()`
  the call returns `palette.index_out_of_range` (a stored index outside the old palette is invalid). If
  `map.get(i)` is `None`, the call returns `raster.index_unmapped`.
- The transparent index `t` of the buffer's mode is mapped by `map.get(t)`. `t` at or beyond `old_len` passes
  through unchanged. A transparent index mapped to `None` returns `raster.index_unmapped`.
- For Rgba or Grayscale buffers the function returns `raster.mode_mismatch`.
- A buffer whose stored indices all map to themselves is returned shared (§9).

## 7. Public interface, functions

| Function | Result | Errors |
|---|---|---|
| `Palette::new(entries)` | `Palette` (canonical entries) | `palette.size_limit`, `palette.min_size` |
| `PaletteName::new(s)` | `PaletteName` | `palette.name_invalid` |
| `apply_add(p, at, entry)` | `(Palette, PaletteIndexMap)` | `palette.size_limit`, `palette.index_out_of_range`, `palette.name_invalid`, `palette.entry_is_transparent`, `raster.index_unmapped`, `raster.tile_limit_exceeded` |
| `apply_remove(p, i, remap_to)` | `(Palette, PaletteIndexMap)` | `palette.index_out_of_range`, `palette.min_size`, `palette.entry_in_use`, `palette.entry_is_transparent`, `raster.index_unmapped`, `raster.tile_limit_exceeded` |
| `apply_move(p, from, to)` | `(Palette, PaletteIndexMap)` | `palette.index_out_of_range`, `raster.index_unmapped`, `raster.tile_limit_exceeded` |
| `apply_edit(p, i, rgba, name)` | `Palette` | `palette.index_out_of_range`, `palette.name_invalid` |
| `apply_resize(p, new_len)` | `(Palette, PaletteIndexMap)` | `palette.size_limit`, `palette.min_size`, `palette.entry_in_use`, `palette.entry_is_transparent`, `raster.index_unmapped`, `raster.tile_limit_exceeded` |
| `apply_sort(p, key)` | `(Palette, PaletteIndexMap)` | `raster.index_unmapped`, `raster.tile_limit_exceeded` |
| `apply_import(p_old, p_new)` | `(Palette, PaletteIndexMap)` | `palette.entry_in_use`, `palette.entry_is_transparent`, `raster.index_unmapped`, `raster.tile_limit_exceeded` |

**Remap codes.** Each index-moving row (`apply_add`, `apply_remove`, `apply_move`, `apply_resize`, `apply_sort`,
`apply_import`) lists `raster.index_unmapped` and `raster.tile_limit_exceeded`, which the sprite-target remap of §8.4
may return. A library target never returns them; `apply_edit` lists neither. Each command's `Errors` field (§6.5) is the
union of its row and, for `cmd:palette.import` only, the parsing codes of `palette-formats.md`.
| `index_usage(buffers)` | `[u64; 256]` | none |
| `index_cels(buffers)` | `[u32; 256]` | none |
| `lut(p)` | `PaletteLut` (`colour-modes.md` §6) | none |

The `apply_*` functions are the pure bodies of the commands in §6.5. Each function's error column is the union of
the codes it returns; each command's `Errors` field in §6.5 is the union of the codes of the `apply_*` function and
of the sprite-target checks of §8 that the command runs. `apply_sort` has no `transparent` argument: the transparent
index is remapped by the caller with `map.get(t)` (§8.5). `index_usage` counts, for every index, the pixels whose
value is that index over every stored tile of every buffer in the slice. Empty pixels of Indexed buffers count under
their transparent index. The `apply_*` functions do not check the sprite-target rules; they only compute the new
palette and the map.

## 8. Functional transformations

Each command is a pure transition. Its effect on a sprite target is stated in each subsection and is the
same whether the command arrives from the UI, MCP, CLI or a test.

### 8.1 Index-preserving rules

For each map, `old_len` is the length before the operation.

- `add` at `at < len` moves entries `at..len` up by one, so the map sends `i -> i + 1` for `at <= i < len`, and
  `i -> i` for `i < at`. `add` at `at == len` gives the identity over `0..len`. `None` never occurs.
- `remove` (§8.3) sends the removed index to `remap_to` (when given) or to `None` (when no pixel uses it),
  sends indices above it down by one, and keeps the others.
- `move` from `f` to `t` maps `f` to `t`, and every index between them shifts by one toward `f`.
- `resize` to a larger length keeps every index (identity over the old range). To a smaller length it maps each
  index in the removed tail `new_len..old_len` to `None`, after the checks of §8.7. A used index in the removed tail is
  an error (`palette.entry_in_use`), never remapped; an unused one maps to `None`.
- `sort` maps each old index to its new position in the sorted order.
- `import` (§8.6) maps `i -> i` for `i < min(old_len, new_len)` and `i -> None` for `new_len <= i < old_len`.

### 8.2 Colour edits do not move indices

`edit` changes the RGBA and name of one entry and returns no map. On a sprite target every pixel that uses
the index changes colour, because the palette is the colour source for indexed pixels. This matches
the pixel editor's documented behaviour that changing a palette colour updates every pixel that references it
(pixel editor color-mode page, read 2026-12-07). The new RGBA is canonicalised before it is stored.

### 8.3 Removal

`apply_remove(p, i, remap_to)` with the sprite-target checks of §8.4.1 applied first where they apply:

1. `i` must be `< len`, else `palette.index_out_of_range`.
2. `len` must be at least 2, else `palette.min_size`.
3. For a sprite target: if `i` equals the transparent index of any cel buffer, return `palette.entry_is_transparent`.
4. Compute `index_usage` over the sprite's cel buffers and its Indexed Pixel payloads (§8.4 RAS-2). If `usage[i] > 0` and `remap_to == None`, return
   `palette.entry_in_use`.
5. If `remap_to == Some(j)`: `j` must be `< len` and `j != i`, else `palette.index_out_of_range`. The buffers
   are rewritten by mapping `i` to `j` (§6.4) before the map of step 6 is applied.
6. Remove the entry and build the map with `old_len = len`: `i -> j` (or `None`), `k -> k - 1` for `k > i`, `k -> k` for `k < i`.

### 8.4 Sprite target: one transition applies one map to all cels

For a `Sprite` target, every index-moving command (`add`, `remove`, `move`, `resize`, `sort`, `import`) produces its
`PaletteIndexMap` and applies `remap_indices` to every cel buffer of the sprite in the same transition, using the
map's transparent-index rule of §6.4. The transition is atomic: the command produces one new sprite palette and one
new set of cel buffers, or it fails with the state unchanged.

Cel buffers are read through `cel_buffers(sprite: &Sprite) -> Result<Vec<PixelBuffer>, AseError>` and written through
`set_cel_buffers(sprite: Sprite, buffers: Vec<PixelBuffer>) -> Result<Sprite, AseError>`, which returns the sprite value
with its cels replaced. Both are pure: they take a value and return a value, and change nothing in place (contracts.md
§2, §4). RAS does not define them: ASE must provide both, with these signatures, in `editor/pixel-editor/_interfaces.md`
(DEF-ASE-R11-750, which supersedes DEF-ASE-R7-750). A sprite-target command runs these steps in its one transition
(ADR-0364), each step taking the value the previous step returned:

1. `buffers = cel_buffers(&sprite)?`. Count the buffers, the cel buffers and the Indexed Pixel payloads of the target
   together (RAS-2 below), and the stored tiles of all of them. When that buffer count exceeds `PALETTE_REMAP_BUFFERS_MAX` or the tile count
   exceeds `PALETTE_REMAP_TILES_MAX` (§15), return `palette.remap_too_large`; the counts are taken before any remap.
2. Compute the new palette and the map with the `apply_*` function of the command (§7), and set the sprite's palette field.
3. Remap each buffer with `remap_indices(buf, &map)` (§6.4). A buffer whose mode differs from the sprite's mode returns
   `raster.mode_mismatch`. Any error fails the whole command.
4. `sprite = set_cel_buffers(sprite_with_new_palette, remapped)?`. ASE returns `sprite.buffer_set_mismatch` when the
   buffers do not fit the sprite's cel structure.
5. Remap the Pixel payloads (RAS-2 below), and store the document that results.

The palette write, every returned buffer and the payload remap form one revision (ADR-0352), with no per-cel `cmd:`. If any
step fails, the whole command fails and the state is unchanged. Library targets apply step 2 to the palette only.
Sprite-target commands list in their Errors fields `sprite.not_found`, `raster.mode_mismatch`, `sprite.buffer_set_mismatch`
and `palette.remap_too_large` (§6.5), in addition to the codes of their `apply_*` row. `edit` writes no cel and lists
`sprite.not_found` only.

**Transparent index growth.** On a sprite target, a command that makes the palette longer (old length `L`, new length
`L'` > `L`) returns `palette.entry_is_transparent` when some cel buffer has a transparent index `t` with `L <= t < L'`.
Such a `t` lies outside the palette, `indexed_to_rgba` ignores it, and growing over it would make the sprite's transparent
index name an opaque entry (DEF-RAS-R7-212). The rule applies to `add`, `resize` and `import`.

**Pixel overrides (RAS-2, DEF-RAS-R2-490).** The Pixel payloads of an Indexed sprite hold palette indices (EDIT, ADR-0512 section 1). "Payloads of the target" means the Pixel payloads, parked ones included, of the render bindings bound to the target sprite. Each `cmd:palette.*` command on a sprite target that returns a `PaletteIndexMap` (`add`, `remove`, `move`, `resize`, `sort`, `import`) calls `remap_pixel_payloads(&document, sprite, &M)` (EDIT, `editor/non-destructive/reconciliation.md`, `(&Document, Id<Sprite>, &PaletteIndexMap) -> Result<Document, EditError>`), with the `document` and `sprite` fields of its target, inside its transaction, before EDIT reconciliation. The result is stored in the same revision as the palette and cel changes, and undo restores it with them. A map not total over the palette size is refused with `err:override.palette_remap_invalid`, and the state is unchanged. Non-Indexed sprites change no payload. The usage checks of section 8.3 step 4, section 8.6 step 1 and section 8.7 step 3 count the index values of the Indexed Pixel payloads of the target (ADR-0512 section 4). An index used by a pixel override is refused with `palette.entry_in_use` before any remap, so a stored index never reaches the remap as `None`. Library targets have no payloads and do not call the remap. `edit` returns no map and does not call it (ADR-0516).

#### 8.4.1 Sprite targets in Rgba or Grayscale mode

A sprite whose colour mode is Rgba or Grayscale has no transparent index and no cel holds palette indices (§6.4).
For such a sprite the cel remap step is skipped, `index_usage` is all zeros, and the palette commands change the
palette alone: `add`, `move`, `resize`, `sort` and `import` return their map, which is applied to nothing; `remove` returns
`palette.index_out_of_range` or `palette.min_size` by the rules of §8.3 steps 1 and 2 and otherwise succeeds with
`usage == 0`. `import` skips the checks of §8.6 for these sprites. `raster.mode_mismatch` is never returned for these
sprites. AC-RAS-021.4 states the behaviour.

### 8.5 Sort

`apply_sort(p, key)`:

1. Compute a sort key for each entry, as an integer:
      - **Lightness:** the integer OKLab `L` of the entry's RGB in Q12 (colour-modes.md §8.4).
   - **Hue:** let `(L, a, b)` be the integer OKLab coordinates of the entry's RGB in Q12 (colour-modes.md §8.4). An entry
     whose RGB has `r == g == b` (every grey, and every achromatic entry) has key `-1`, so achromatic entries sort first.
     Every other entry has the integer `hue_key(a, b)` of colour-modes.md §8.4a, in `0..262144`. The achromatic test is RGB
     equality, not a chroma threshold, so it is exact. A non-achromatic entry with `a == 0` and `b == 0` has key `0` and keeps
     its original order among the entries of key `0`.
   - **Name:** the name bytes, with `None` ordered after every name. Names are compared bytewise.
2. Stable sort the entries ascending by key, so equal keys keep their original order. Equal `-1.0` keys (all
   achromatic entries) keep their original order.
3. The map, with `old_len = len`, sends each old index to its new position in the sorted order.

Sorting is deterministic: the integer OKLab coordinates of colour-modes.md §8.4 and the integer hue key of §8.4a give the same keys on
every platform. The entry `rgba` is not changed by sorting.

### 8.6 Import

`apply_import(p_old, p_new)` returns `(p_new, map)` with `map = { old_len: len(p_old), map[i] = Some(i) for i < min(len_old, len_new), None for len_new <= i < len_old }`.

`cmd:palette.import` parses bytes in one of the formats of `palette-formats.md` and replaces the target palette with
the result. Import is a replacement, not a merge. For a sprite target, the command checks before any change:

1. For each stored index `i != t` of every cel buffer and of every Indexed Pixel payload of the target (§8.4 RAS-2,
   parked payloads included; the transparent index is not counted as a pixel value): if `i >= len_new`, return
   `palette.entry_in_use`. Payload indices are counted as §8.3 step 4 counts them, so a pixel override at index 7
   refuses an import to 6 entries before any remap (AC-RAS-021.8).
2. If the transparent index `t` of a cel buffer satisfies `t < len_old` and `t >= len_new`, return
   `palette.entry_is_transparent`. A transparent index at or beyond `len_old` is outside the palette and is never
   removed by an import; an import that would grow the palette over it returns `palette.entry_is_transparent` (§8.4).

Only after these checks the map of `apply_import` is applied to every cel buffer and every Indexed Pixel payload (§8.4). The file bytes are supplied
by the boundary (`Effect::PickFile`); the core never reads a file.

### 8.7 Resize checks

`cmd:palette.resize` with `new_len` (`apply_resize(p, new_len)`):

1. `new_len == 0` returns `palette.min_size`; `new_len > 256` returns `palette.size_limit`.
2. If `new_len >= len` the map is the identity over the old range, and no check of step 3 applies. For a sprite target with
   `new_len > len`, the growth rule of §8.4 applies.
3. For a sprite target with `new_len < len`, for each removed index `i` in `new_len..len`, in ascending order:
   - if `i` equals the transparent index of any cel buffer, return `palette.entry_is_transparent`;
   - if `index_usage[i] > 0`, return `palette.entry_in_use`.
   A removed index that no pixel uses and that is no transparent index maps to `None`. No used index is ever
   remapped by a resize: a used removed index returns `palette.entry_in_use`. The `raster.index_unmapped` code of the
   resize row is the sprite-remap code of the rule under the `apply_*` table (§7); resize's own checks never produce it.
4. Otherwise the map has `old_len = len`, `i -> i` for `i < new_len` and `i -> None` for `new_len <= i < len`.

### 8.8 Default palette of a colour mode

`default_palette(mode)` is the palette a sprite holds when `cmd:sprite.create` creates it (ASE `structure/sprite.md` §2).
It has 16 entries for every mode. Entry `i`, for `0 <= i <= 15`, is `Rgba8 { r: 17 * i, g: 17 * i, b: 17 * i, a: 255 }`
with no name: the grey ramp 0, 17, 34, ..., 255. The transparent entry of an Indexed mode is the one exception:

- `Indexed { transparent: t }` with `t <= 15`: entry `t` is `Rgba8 { r: 0, g: 0, b: 0, a: 0 }` with no name. For `t = 0`
  this is index 0.
- `Indexed { transparent: t }` with `t >= 16`: no entry changes, and the transparent index lies outside the palette
  (colour-modes.md §14).

```noema palette.default
def palette.grey :: u8 -> palette_entry.
palette.grey(I) := PaletteEntry(Rgba8(17 * I, 17 * I, 17 * I, 255), None()).

def palette.default_entry :: color_mode -> u8 -> palette_entry.
palette.default_entry(Mode, I) :=
    case(Mode,
         [ Indexed(T) => ( I == colour.index_value(T) -> PaletteEntry(Rgba8(0, 0, 0, 0), None()) ; palette.grey(I) )
         , _ => palette.grey(I) ]).

def palette.default :: color_mode -> palette.
palette.default(Mode) := Palette(array.tabulate(16, palette.default_entry(Mode))).
```

A palette stores no transparency flag. The transparent index is carried by `ColorMode::Indexed`, and `indexed_to_rgba`
returns `Rgba8::TRANSPARENT` for it whatever entry it holds (colour-modes.md §8.3). The default places alpha 0 at that
index only so that the entry is visibly transparent. Rgba and Grayscale sprites use the same 16 entries, so their index 0
is opaque `{0, 0, 0, 255}`.

Resize keeps the transparent entry of the default: `cmd:palette.resize` with `new_len` 4 on an Indexed sprite with
`t = 0` and an empty cel succeeds. Index 0 lies below `new_len`, the removed tail `4..16` holds no used index and no
transparent index, and the map is the identity on `0..4` with `None` on `4..16` (AC-RAS-021.9). With `t = 5` the same
resize returns `palette.entry_is_transparent`.

## 9. Algorithms

- Palette operations are O(n) in the palette length (at most 256).
- `index_usage` is O(stored pixels) and visits tiles in ascending `TileCoord` order.
- `remap_indices` is O(stored pixels) and shares every tile whose indices are all unchanged, so a
  remap of a buffer whose used indices are all fixed points returns the input buffer. Over a sprite target the
  inline remap is O(buffers + stored tiles × 4096), bounded by §15 (`PALETTE_REMAP_BUFFERS_MAX`, `PALETTE_REMAP_TILES_MAX`).
- Sorting uses a stable merge sort. Keys are computed once per entry.

## 10. State transitions

A palette changes only through the commands below. Every command is one transition of `AppState`. An error
leaves the palette and every cel unchanged. Palette changes are undoable as document changes through PER
revisions (contracts.md §3, `project` layer); the active palette selection is session state (ASE).

## 11. Mathematical semantics

- A palette is a function from `0..len` to entries. An index map is a partial function from `0..old_len` to `0..=255`:
  a bijection for insert, move and sort, injective on the kept indices for removal, with `None` once per removed entry.
  Indices at or beyond `old_len` pass through (§6 `PaletteIndexMap`). Maps compose, so a transaction of index moves
  can be replayed by composing its maps.

## 12. Invariants

#### INV-RAS-020 — Palette length
- **Statement:** Every `Palette` value has length between 1 and 256 inclusive, every entry's `rgba` is canonical, and every `PaletteName` is 1 to 64 bytes of valid UTF-8 without control characters or leading or trailing whitespace.
- **Verification:** property

```formal
statement := all(P, palette, (holds(array.len(entries(P)) >= 1 and array.len(entries(P)) =< 256) & all(I, u8, holds(I < array.len(entries(P))) => (holds(palette.canonical_entry(array.at(entries(P), I)) == array.at(entries(P), I)) & (holds(option.is_some(name(array.at(entries(P), I)))) => holds(palette.name_ok(option.value(name(array.at(entries(P), I)))))))))).
evidence := universal.
```

#### INV-RAS-021 — Index changes are explicit
- **Statement:** A command that changes the index of an entry returns the `PaletteIndexMap` of its transition, and for a sprite target in Indexed mode every cel buffer and its transparent index hold the mapped indices after the transition. No cel is left with an index it did not have before, except through the map.
- **Verification:** property

```formal
statement := all(Q, ras.index_moving_transition,
        all(K, int, all(X, int, all(Y, int,
            holds(0 =< K and K < palette.sprite_cel_count(state_before(Q), target(Q)))
            => holds(palette_index_map.get(index_map(Q), palette.sprite_cel_index_at(state_before(Q), target(Q), K, X, Y))
                     == Some(palette.sprite_cel_index_at(state_after(Q), target(Q), K, X, Y))))))
        & all(K, int,
            holds(0 =< K and K < palette.sprite_cel_count(state_before(Q), target(Q)))
            => holds(palette_index_map.get(index_map(Q), palette.sprite_cel_transparent(state_before(Q), target(Q), K))
                     == Some(palette.sprite_cel_transparent(state_after(Q), target(Q), K))))).
evidence := universal.
```

## 13. Error behaviour

Every command returns the code in its `Errors` field and leaves its input unchanged. The codes are defined in
`errors.md`. A remap that cannot represent a stored index returns `raster.index_unmapped`; no index is
clamped silently.

## 14. Edge cases

- Removing the last entry of a one-entry palette: `palette.min_size`.
- Adding at `at == len`: appends, and the map is the identity over `0..len`.
- Adding to a palette of 256 entries: `palette.size_limit`.
- Removing an entry that is the transparent index: `palette.entry_is_transparent`.
- Sorting a palette whose entries are all grey: every Hue key is `-1.0`, so the stable order is the original
  order. A palette `[red, grey, white, blue]` sorts by Hue to `[grey, white, red, blue]`, with map
  `0 -> 2, 1 -> 0, 2 -> 1, 3 -> 3` (red hue about 0.51 rad, blue about 4.61 rad, from the Q12 coordinates of
  colour-modes.md §8.4).
- Importing a shorter palette whose removed tail holds a used index: `palette.entry_in_use` (§8.6 step 1).
- A sprite in Rgba or Grayscale mode: palette commands change the palette only (§8.4.1).
- A library palette with the same entries as a sprite palette: indices of the two are independent.

## 15. Resource constraints

| Resource | Limit |
|---|---|
| Palette entries | 256 |
| Entry name | 64 bytes |
| Index map size | 256 entries of `Option<PaletteIndex>` plus `old_len` |
| Sort | O(n log n) with n at most 256 |
| `PALETTE_REMAP_BUFFERS_MAX` | 1 024 buffers: the cel buffers and the Indexed Pixel payloads of one sprite target (§8.4 step 1) |
| `PALETTE_REMAP_TILES_MAX` | 1 024 stored tiles over those buffers (§8.4 step 1), so at most 2^22 pixels are remapped inline |

The two constants bound the inline sprite-target remap: its cost is O(buffers + stored tiles × 4096) (§9), and
`palette.remap_too_large` is returned before any remap when either bound is exceeded (ADR-0364). Each constant is defined
once, in this section, and is listed in `performance/budgets.md` §2 under ADR-1063 (DEF-PERF-R11-751).

## 16. Platform considerations

The sort key is the integer hue key of colour-modes.md §8.4a on integer coordinates, with no run-time transcendental. The OKLab coordinates
come from integer tables and integer arithmetic (colour-modes.md §8.4), with no run-time `cbrt`, `sqrt` or `pow`. No
platform collation is used: names compare bytewise.

## 17. Security considerations

Names come from users and files and are validated (§6 `PaletteName`) before storage, so no control character reaches a
text export. The entry count is checked before any entry is copied or canonicalised.

## 18. Interaction behaviour

Surfaces are listed per command. The palette panel is UI's; it issues these commands and displays the result.
Dragging an entry issues `palette.move`. Choosing an entry for drawing does not change the palette; it sets the
session colour (ASE `colour.md`).

## 19. Testing requirements

`TEST-RAS-020` to `TEST-RAS-029` in `testing.md`.

## 20. Acceptance criteria

The acceptance criteria of REQ-RAS-020 to REQ-RAS-024 are in `palette-criteria.md`, in the same order.

## 6.5 Commands

The `apply_*` and remap rows of the `cmd:palette.*` commands follow section 8 of this file. The target rows and the ordering rule are described once, under the first command below.

### type:PaletteCommand — Payload enum of the `palette` namespace

- **Owner:** RAS

One variant per `cmd:palette.*` command of this section; the fields are the `Payload` of the command.

```rust
pub enum PaletteCommand {
    Add           { project: Id<Project>, target: PaletteTarget, at: Option<PaletteIndex>, rgba: Rgba8, name: Option<PaletteName> },
    Remove        { project: Id<Project>, target: PaletteTarget, index: PaletteIndex, remap_to: Option<PaletteIndex> },
    Move          { project: Id<Project>, target: PaletteTarget, from: PaletteIndex, to: PaletteIndex },
    Edit          { project: Id<Project>, target: PaletteTarget, index: PaletteIndex, rgba: Option<Rgba8>, name: Option<Option<PaletteName>> },
    Resize        { project: Id<Project>, target: PaletteTarget, new_len: u16 },
    Sort          { project: Id<Project>, target: PaletteTarget, key: PaletteSortKey },
    Import        { project: Id<Project>, target: PaletteTarget, format: PaletteFormat, bytes: Vec<u8> },
    LibraryCreate { project: Id<Project>, name: PaletteName, palette: Palette },
    Gradient      { project: Id<Project>, target: PaletteTarget, from: PaletteIndex, to: PaletteIndex, space: GradientSpace },
    ApplyLibrary  { project: Id<Project>, target: PaletteTarget, source: Id<LibraryPalette> },
}
```

The variants `Gradient` and `ApplyLibrary` are defined in `editor/pixel-editor/parity-gaps/colour-ui.md` (REQ-ASE-962, REQ-ASE-963), in the same namespace.

### cmd:palette.add — Add an entry

- **Satisfies:** REQ-RAS-020, REQ-RAS-021
- **Gating:** REQ-RAS-020, REQ-RAS-021, REQ-RAS-022, REQ-RAS-024
- **Effects:** none
- **Limits:** limit.palette_max_entries
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, at: Option<PaletteIndex>, rgba: Rgba8, name: Option<PaletteName> }`. `at == None` appends.
- **Result:** `{ index: PaletteIndex, map: PaletteIndexMap }`. The map is the identity when appended.
- **Errors:** `err:palette.size_limit`, `err:palette.index_out_of_range` (when `at > len`), `err:palette.name_invalid`, `err:palette.entry_is_transparent` (growth, §8.4), `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision; undo restores the previous palette and cels exactly (PER revision).
- **Surfaces:** MCP tool `palette.add`; CLI `eidovra palette add`; `ui:panel.palettes` add button.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `palette.length(State, Target) >= limit.palette_max_entries` | `err:palette.size_limit` | `REQ-RAS-020`, `AC-RAS-020.1` |
| 5 | `At == Some(I) and I > palette.length(State, Target)` | `err:palette.index_out_of_range` | `REQ-RAS-021` |
| 6 | `Name == Some(N) and \+ palette.name_ok(palette.name_text(N))` | `err:palette.name_invalid` | `AC-RAS-020.2` |
| 7 | `palette.growth_hits_transparent(State, Target, apply_add(Target, At, Rgba, Name))` | `err:palette.entry_is_transparent` | `AC-RAS-021.10` |
| 8 | `palette.remap_unmapped(State, Target, apply_add(Target, At, Rgba, Name))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 9 | `palette.remap_tile_limit(State, Target, apply_add(Target, At, Rgba, Name))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 10 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 11 | `palette.buffer_set_mismatch(State, Target, apply_add(Target, At, Rgba, Name))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 12 | `palette.payload_map_invalid(apply_add(Target, At, Rgba, Name))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 13 | `true` | `ok(palette.added_state(State, Target, At, Rgba, Name), palette.add_result(State, Target, At, Rgba, Name), [])` | `REQ-RAS-021` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. `target_history(Target)` is the document of a sprite target and, for a `Library(L)` target, the `project` of the payload, whose library holds `L`; a change to a library is one history entry of the project, appended by the transition (ADR-1171, decision D1).

### cmd:palette.remove — Remove an entry

- **Satisfies:** REQ-RAS-021
- **Gating:** REQ-RAS-021, REQ-RAS-022, REQ-RAS-024
- **Effects:** none
- **Limits:** limit.palette_min_entries
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, index: PaletteIndex, remap_to: Option<PaletteIndex> }`
- **Result:** `{ map: PaletteIndexMap }`
- **Errors:** `err:palette.index_out_of_range`, `err:palette.min_size`, `err:palette.entry_in_use` (a refused removal of a used index with no `remap_to` returns it with `details` `{ index, count }`, the usage count of §6.6), `err:palette.entry_is_transparent`, `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER); undo restores the entry and the pixels. For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.remove`; CLI `eidovra palette remove`; `ui:panel.palettes` delete action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `colour.index_value(Index) >= palette.length(State, Target)` | `err:palette.index_out_of_range` | `REQ-RAS-021` |
| 5 | `palette.length(State, Target) =< limit.palette_min_entries` | `err:palette.min_size` | `REQ-RAS-020`, `REQ-RAS-021` |
| 6 | `Target == Sprite(D, S) and palette.is_transparent_index(State, Target, Index)` | `err:palette.entry_is_transparent` | `REQ-RAS-021` |
| 7 | `RemapTo == None() and index_usage(State, Target, Index) > 0` | `err:palette.entry_in_use` | `AC-RAS-021.2` |
| 8 | `RemapTo == Some(J) and (J >= palette.length(State, Target) or J == Index)` | `err:palette.index_out_of_range` | `AC-RAS-021.2` |
| 9 | `palette.remap_unmapped(State, Target, apply_remove(Target, Index, RemapTo))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 10 | `palette.remap_tile_limit(State, Target, apply_remove(Target, Index, RemapTo))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 11 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 12 | `palette.buffer_set_mismatch(State, Target, apply_remove(Target, Index, RemapTo))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 13 | `palette.payload_map_invalid(apply_remove(Target, Index, RemapTo))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 14 | `true` | `ok(palette.removed_state(State, Target, Index, RemapTo), palette.remove_result(State, Target, Index, RemapTo), [])` | `REQ-RAS-021` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. The steps of section 8.3 run in their numbered order (index, minimum length, transparent index, usage, the target of `remap_to`); the `details` of the in-use refusal are the index and `index_usage`.

### cmd:palette.move — Move an entry

- **Satisfies:** REQ-RAS-021
- **Gating:** REQ-RAS-021, REQ-RAS-022, REQ-RAS-024
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, from: PaletteIndex, to: PaletteIndex }`
- **Result:** `{ map: PaletteIndexMap }`
- **Errors:** `err:palette.index_out_of_range`, `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER). For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.move`; CLI `eidovra palette move`; `ui:panel.palettes` drag handle.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `From >= palette.length(State, Target) or To >= palette.length(State, Target)` | `err:palette.index_out_of_range` | `REQ-RAS-021` |
| 5 | `palette.remap_unmapped(State, Target, apply_move(Target, From, To))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 6 | `palette.remap_tile_limit(State, Target, apply_move(Target, From, To))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 7 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 8 | `palette.buffer_set_mismatch(State, Target, apply_move(Target, From, To))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 9 | `palette.payload_map_invalid(apply_move(Target, From, To))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 10 | `true` | `ok(palette.moved_state(State, Target, From, To), palette.move_result(State, Target, From, To), [])` | `REQ-RAS-021` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. Both indices must be below the length (`apply_move`, section 7).

### cmd:palette.edit — Change an entry's colour or name

- **Satisfies:** REQ-RAS-020, REQ-RAS-021
- **Gating:** REQ-RAS-020, REQ-RAS-021, REQ-RAS-022
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, index: PaletteIndex, rgba: Option<Rgba8>, name: Option<Option<PaletteName>> }`. `None` leaves a field unchanged; `Some(None)` clears the name.
- **Result:** `{ }` (no map; indices do not move)
- **Errors:** `err:palette.index_out_of_range`, `err:palette.name_invalid`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER). Every pixel that uses the index changes colour and is part of the same revision. For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.edit`; CLI `eidovra palette edit`; `ui:panel.palettes` colour editor.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `colour.index_value(Index) >= palette.length(State, Target)` | `err:palette.index_out_of_range` | `REQ-RAS-021` |
| 4 | `Name == Some(Some(N)) and \+ palette.name_ok(palette.name_text(N))` | `err:palette.name_invalid` | `AC-RAS-020.2` |
| 5 | `true` | `ok(palette.edited_state(State, Target, Index, Rgba, Name), unit, [])` | `REQ-RAS-021`, `AC-RAS-020.3` |

An edit returns no map: indices do not move (section 8.2). The result is `unit` (the `{ }` of the Result field). Edit writes no cel, so it has no remap rows; the pixels that use the index change colour in the same revision (section 8.2). For a library target the entry is `target_history` (the note of `cmd:palette.add`).

**The target helpers (WG-6784).** The tables of this section and of the queries read a target through these definitions. A library palette id is unique in a state (DATA allocates the `pal_` ids), so `palette.library_holder(State, L)` is the list of the projects whose library holds `L`, at most one, in key order, and `palette.library_exists` holds when it is not empty. The queries take no `project`, which is why the search runs over the projects of the state rather than the payload's project (ledger WG-6784). `palette.name_text` is the text of a `PaletteName`, which `palette.name_ok` checks; `palette.of` is the palette of the target, `palette.length` its number of entries, and `palette.edited_state` writes the edited entry, the colour and the name each kept when its field is `None` (the Payload field), into the sprite of a sprite target or the library palette of a library target.

```noema palette.target
def palette.library_holder :: app_state -> id(library_palette) -> array(project).
palette.library_holder(State, L) := array.filter(map.values(projects(project(State))), P => palette.has(P, L)).

def palette.name_text :: palette_name -> str.
palette.name_text(N) := case(N, [ PaletteName(T) => T ]).

def palette.library_exists :: app_state -> id(library_palette) -> bool.
palette.library_exists(State, L) := array.len(palette.library_holder(State, L)) > 0.

def palette.library_palette :: app_state -> id(library_palette) -> library_palette.
palette.library_palette(State, L) :=
    array.fold(palette.library_pick(L), palette.vacant_library(L), palette.library_holder(State, L)).

def palette.library_pick :: id(library_palette) -> library_palette -> project -> library_palette.
palette.library_pick(L, Acc, P) := case(palette.lookup_in(P, L), [ Some(Lp) => Lp, None() => Acc ]).

def palette.vacant_library :: id(library_palette) -> library_palette.
palette.vacant_library(L) := LibraryPalette(L, PaletteName(""), Palette([PaletteEntry(Rgba8(0, 0, 0, 0), None())])).

def palette.of :: app_state -> palette_target -> palette.
palette.of(State, Target) :=
    case(Target, [ Sprite(D, S) => palette(sprite_of(State, D, S))
                 , Library(L) => palette(palette.library_palette(State, L)) ]).

def palette.length :: app_state -> palette_target -> int.
palette.length(State, Target) := array.len(entries(palette.of(State, Target))).

def palette.edited_entry :: palette_entry -> option(rgba8) -> option(option(palette_name)) -> palette_entry.
palette.edited_entry(E, Rgba, Name) :=
    PaletteEntry(case(Rgba, [ None() => rgba(E), Some(C) => C ]), case(Name, [ None() => name(E), Some(N) => N ])).

def palette.edited :: palette -> int -> option(rgba8) -> option(option(palette_name)) -> palette.
palette.edited(P, I, Rgba, Name) := Palette(array.set(entries(P), I, palette.edited_entry(array.at(entries(P), I), Rgba, Name))).

def sprite.with_palette :: sprite -> palette -> sprite.
sprite.with_palette(S, V) := Sprite(id(S), name(S), size(S), colour_mode(S), pixel_ratio(S), V, frames(S), frame_order(S), layers(S), root_layers(S), cels(S), tilemaps(S), tilesets(S), tags(S), slices(S), grid(S), guides(S), user_data(S), mask(S), fx(S), hardware(S), cycles(S), palette_policy(S), material_groups(S), bake_links(S), directional_sets(S), render_references(S)).

def library_palette.with_palette :: library_palette -> palette -> library_palette.
library_palette.with_palette(Lp, V) := LibraryPalette(id(Lp), name(Lp), V).

def libraries.with_palettes :: libraries -> map(id(library_palette), library_palette) -> libraries.
libraries.with_palettes(Li, V) := Libraries(V, materials(Li), brushes(Li), generators(Li), colour_ramps(Li), patterns(Li), audio(Li), easings(Li), camera_presets(Li), lighting_presets(Li), fonts(Li)).

def project.with_libraries :: project -> libraries -> project.
project.with_libraries(Pr, V) := Project(id(Pr), name(Pr), documents(Pr), V, art_direction(Pr), export_profiles(Pr), created_at(Pr), fx_presets(Pr), bitmap_fonts(Pr), reference_boards(Pr), dither_tiles(Pr), hw_profiles(Pr), library_catalog(Pr), export_pipelines(Pr), export_naming(Pr), atlas_sets(Pr), engine_sync_targets(Pr)).

def palette.with_library_palette :: app_state -> project -> library_palette -> app_state.
palette.with_library_palette(State, Pr, Lp) :=
    app_state.with_project(State,
        project_state.with_projects(project(State),
            map.insert(projects(project(State)), id(Pr),
                       project.with_libraries(Pr, libraries.with_palettes(libraries(Pr), map.insert(palettes(libraries(Pr)), id(Lp), Lp)))))).

def palette.edited_state :: app_state -> palette_target -> palette_index -> option(rgba8) -> option(option(palette_name)) -> app_state.
palette.edited_state(State, Target, Index, Rgba, Name) :=
    I is case(Index, [ PaletteIndex(V) => V ]),
    case(Target,
         [ Sprite(D, S) => sprite.with_sprite(State, D, sprite.with_palette(sprite_of(State, D, S), palette.edited(palette(sprite_of(State, D, S)), I, Rgba, Name)))
         , Library(L) => palette.with_library_palette(State, array.at(palette.library_holder(State, L), 0),
                                                      library_palette.with_palette(palette.library_palette(State, L),
                                                                                   palette.edited(palette(palette.library_palette(State, L)), I, Rgba, Name))) ]).
```

### cmd:palette.resize — Change the number of entries

- **Satisfies:** REQ-RAS-020, REQ-RAS-021
- **Gating:** REQ-RAS-020, REQ-RAS-021, REQ-RAS-022, REQ-RAS-024
- **Effects:** none
- **Limits:** limit.palette_max_entries, limit.palette_min_entries
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, new_len: u16 }` with `1 <= new_len <= 256`. Grown entries are `Rgba8 { 0, 0, 0, 255 }` with no name.
- **Result:** `{ map: PaletteIndexMap }`
- **Errors:** `err:palette.size_limit`, `err:palette.min_size`, `err:palette.entry_in_use`, `err:palette.entry_is_transparent`, `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER). For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.resize`; CLI `eidovra palette resize`; `ui:panel.palettes` size field.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `NewLen < limit.palette_min_entries` | `err:palette.min_size` | `REQ-RAS-020`, `AC-RAS-021.9` |
| 5 | `NewLen > limit.palette_max_entries` | `err:palette.size_limit` | `REQ-RAS-020`, `AC-RAS-021.9` |
| 6 | `palette.growth_hits_transparent(State, Target, apply_resize(Target, NewLen))` | `err:palette.entry_is_transparent` | `AC-RAS-021.10` |
| 7 | `palette.first_removed_refusal(State, Target, NewLen) == transparent()` | `err:palette.entry_is_transparent` | `AC-RAS-021.9` |
| 8 | `palette.first_removed_refusal(State, Target, NewLen) == in_use()` | `err:palette.entry_in_use` | `AC-RAS-021.9` |
| 9 | `palette.remap_unmapped(State, Target, apply_resize(Target, NewLen))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 10 | `palette.remap_tile_limit(State, Target, apply_resize(Target, NewLen))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 11 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 12 | `palette.buffer_set_mismatch(State, Target, apply_resize(Target, NewLen))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 13 | `palette.payload_map_invalid(apply_resize(Target, NewLen))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 14 | `true` | `ok(palette.resized_state(State, Target, NewLen), palette.resize_result(State, Target, NewLen), [])` | `REQ-RAS-021` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. `palette.first_removed_refusal` gives the code of the first removed index in ascending order that fails: the transparent check comes before the usage check for each index (section 8.7 step 3). Rows 3 and 4 are the growth rule of section 8.4 and the removed-index rule.

### cmd:palette.sort — Sort entries

- **Satisfies:** REQ-RAS-021
- **Gating:** REQ-RAS-021, REQ-RAS-022, REQ-RAS-024
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, key: PaletteSortKey }`
- **Result:** `{ map: PaletteIndexMap }`
- **Errors:** `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER). For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.sort`; CLI `eidovra palette sort`; `ui:panel.palettes` sort menu.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `palette.remap_unmapped(State, Target, apply_sort(Target, Key))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 5 | `palette.remap_tile_limit(State, Target, apply_sort(Target, Key))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 6 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 7 | `palette.buffer_set_mismatch(State, Target, apply_sort(Target, Key))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 8 | `palette.payload_map_invalid(apply_sort(Target, Key))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 9 | `true` | `ok(palette.sorted_state(State, Target, Key), palette.sort_result(State, Target, Key), [])` | `REQ-RAS-021`, `AC-RAS-021.3` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. `apply_sort` has no own refusal; its codes are the remap codes only.

### cmd:palette.import — Replace a palette from file bytes

- **Satisfies:** REQ-RAS-023, REQ-RAS-021
- **Gating:** REQ-RAS-020, REQ-RAS-021, REQ-RAS-022, REQ-RAS-023, REQ-RAS-024
- **Effects:** none
- **Limits:** limit.palette_max_entries
- **Payload:** `{ project: Id<Project>, target: PaletteTarget, format: PaletteFormat, bytes: Vec<u8> }`. `PaletteFormat` is defined in `palette-formats.md` §6. The boundary reads the file and supplies `bytes` (`Effect::PickFile`).
- **Result:** `{ map: PaletteIndexMap }`
- **Errors:** `err:palette.bad_format`, `err:palette.format_unsupported`, `err:palette.size_limit`, `err:palette.name_invalid`, `err:palette.entry_in_use`, `err:palette.entry_is_transparent`, `err:raster.index_unmapped`, `err:raster.tile_limit_exceeded`, `err:override.palette_remap_invalid`, `err:raster.mode_mismatch`, `err:sprite.buffer_set_mismatch`, `err:palette.remap_too_large`, `err:palette.library_not_found`, `err:sprite.not_found`
- **Undo:** one document revision (PER). For a library palette (`PaletteTarget::Library`) the step is a `ProjectEdit` (`persistence/history-undo.md` §2.1) on the project stack.
- **Surfaces:** MCP tool `palette.import`; CLI `eidovra palette import`; `ui:menu.file.import_palette` (File menu, defined by UI in `frontend/application-shell/menus-file-edit-view-image-layer-select.md`); `ui:panel.palettes` import action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.remap_exceeds_bounds(State, Target)` | `err:palette.remap_too_large` | `REQ-RAS-021` |
| 4 | `\+ palette.format_supported(Format)` | `err:palette.format_unsupported` | `REQ-RAS-023` |
| 5 | `palette.bytes_malformed(Format, Bytes)` | `err:palette.bad_format` | `REQ-RAS-023` |
| 6 | `palette.parsed_length(Format, Bytes) > limit.palette_max_entries` | `err:palette.size_limit` | `REQ-RAS-020` |
| 7 | `palette.parsed_name_invalid(Format, Bytes)` | `err:palette.name_invalid` | `AC-RAS-020.2` |
| 8 | `palette.import_drops_used_index(State, Target, Format, Bytes)` | `err:palette.entry_in_use` | `AC-RAS-021.5`, `AC-RAS-021.8` |
| 9 | `palette.import_drops_transparent(State, Target, Format, Bytes)` | `err:palette.entry_is_transparent` | `AC-RAS-021.5`, `AC-RAS-021.10` |
| 10 | `palette.remap_unmapped(State, Target, apply_import(Target, Format, Bytes))` | `err:raster.index_unmapped` | `REQ-RAS-021` |
| 11 | `palette.remap_tile_limit(State, Target, apply_import(Target, Format, Bytes))` | `err:raster.tile_limit_exceeded` | `REQ-RAS-021` |
| 12 | `palette.buffer_mode_differs(State, Target)` | `err:raster.mode_mismatch` | `REQ-RAS-021`, `AC-RAS-021.4` |
| 13 | `palette.buffer_set_mismatch(State, Target, apply_import(Target, Format, Bytes))` | `err:sprite.buffer_set_mismatch` | `REQ-RAS-021` |
| 14 | `palette.payload_map_invalid(apply_import(Target, Format, Bytes))` | `err:override.palette_remap_invalid` | `REQ-RAS-021` |
| 15 | `true` | `ok(palette.imported_state(State, Target, Format, Bytes), palette.import_result(State, Target, Format, Bytes), [])` | `REQ-RAS-021`, `REQ-RAS-023` |

The rows are ordered as this section states: the target checks first (AC-RAS-022.4: an absent target gives its own code and no other), then the sprite-target size bound (section 8.4 step 1), then the checks of the `apply_*` function, then the remap steps 3 to 5 of section 8.4. The order of the sprite-target rows follows the step order of section 8.4. The bytes are parsed first (format, malformed bytes, length, names), then the checks of section 8.6 run on the parsed palette. The checks of section 8.6 are skipped for a sprite in Rgba or Grayscale mode (section 8.4.1), which the predicates test.

### cmd:palette.library_create — Create a library palette

- **Satisfies:** REQ-RAS-024
- **Gating:** REQ-RAS-020, REQ-RAS-024
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, name: PaletteName, palette: Palette }`. The new id is allocated by DATA (authored id, `pal_` prefix).
- **Result:** `{ id: Id<LibraryPalette> }`
- **Errors:** `err:palette.name_invalid`
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1); undo removes the palette.
- **Surfaces:** MCP tool `palette.library_create`; CLI `eidovra palette library create`; `ui:panel.palettes` library menu.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ palette.name_ok(palette.name_text(Name))` | `err:palette.name_invalid` | `AC-RAS-020.2` |
| 2 | `true` | `ok(palette.library_added_state(State, Name, Palette), palette.new_library_id(State), [])` | `REQ-RAS-024` |

The result is `{ id }`, the new `pal_` id allocated by DATA (`palette_library_id`). The entry is appended to the history of `project`.

## 6.6 Queries

### type:PaletteQuery — Payload enum of the `palette` namespace

- **Owner:** RAS

One variant per `qry:palette.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PaletteQuery {
    Get { target: PaletteTarget },
    Nearest { target: PaletteTarget, colour: Rgba8, transparent: PaletteIndex },
    Usage { target: PaletteTarget },
    Export { target: PaletteTarget, format: PaletteFormat },
    Library { project: Id<Project> },
}
```

The query `qry:palette.library` is defined in `editor/pixel-editor/parity-gaps/colour-ui.md` (REQ-ASE-963).

### qry:palette.get — Read a palette

- **Satisfies:** REQ-RAS-022
- **Gating:** REQ-RAS-022
- **Limits:** none
- **Parameters:** `{ target: PaletteTarget }`
- **Result:** `Palette`
- **Errors:** `err:palette.library_not_found` (a Library target that does not exist), `err:sprite.not_found` (a Sprite target that does not exist). `palette.index_out_of_range` is not used. Both codes are error identifiers under the `QueryError` shape of ARCH (`queries.md`, rule Q1).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `true` | `ok(palette.of(State, Target))` | `REQ-RAS-022` |

The result is the `Palette` of the target. A query changes nothing.

### qry:palette.nearest — Nearest index for a colour

- **Satisfies:** REQ-RAS-022
- **Gating:** REQ-RAS-022
- **Limits:** none
- **Parameters:** `{ target: PaletteTarget, colour: Rgba8, transparent: PaletteIndex }`
- **Result:** `PaletteIndex` (colour-modes.md §8.5)
- **Errors:** `err:raster.no_opaque_entry`, `err:palette.library_not_found`, `err:sprite.not_found`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `palette.no_index_besides(State, Target, Transparent)` | `err:raster.no_opaque_entry` | `AC-RAS-022.1` |
| 4 | `true` | `ok(palette.nearest_index(State, Target, Colour, Transparent))` | `AC-RAS-022.1` |

`palette.no_index_besides` holds when the palette has no index other than `transparent` (`colour-modes.md` section 8.5, step 4).

### qry:palette.usage — Pixel and cel count per index

- **Satisfies:** REQ-RAS-022
- **Gating:** REQ-RAS-022
- **Limits:** none
- **Parameters:** `{ target: PaletteTarget }`. Valid for sprite targets; a library target returns the all-zero value (`pixels` and `cels` both `[0; 256]`; no pixel references a library palette, so every count is zero; AC-RAS-022.3).
- **Result:** `PaletteUsage` (`index_usage` for `pixels`, `index_cels` for `cels`)
- **Errors:** `err:palette.library_not_found`, `err:sprite.not_found`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `true` | `ok(palette.usage_of(State, Target))` | `AC-RAS-022.2`, `AC-RAS-022.3` |

`palette.usage_of` is `index_usage` and `index_cels` of the sprite; for a library target both are all zero (AC-RAS-022.3).

### qry:palette.export — Export a palette to bytes

- **Satisfies:** REQ-RAS-023
- **Gating:** REQ-RAS-022, REQ-RAS-023
- **Limits:** none
- **Parameters:** `{ target: PaletteTarget, format: PaletteFormat }`
- **Result:** `Vec<u8>` (palette-formats.md §8)
- **Errors:** `err:palette.format_unsupported`, `err:palette.library_not_found`, `err:sprite.not_found`

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Target == Library(L) and \+ palette.library_exists(State, L)` | `err:palette.library_not_found` | `AC-RAS-022.4` |
| 2 | `Target == Sprite(D, S) and \+ sprite.known(State, S)` | `err:sprite.not_found` | `AC-RAS-022.4` |
| 3 | `\+ palette.format_supported(Format)` | `err:palette.format_unsupported` | `REQ-RAS-023` |
| 4 | `true` | `ok(palette.exported_bytes(State, Target, Format))` | `REQ-RAS-023`, `AC-RAS-023.1` |

The result is the file bytes of the format (`palette-formats.md` section 8). Export is a pure function of the palette.

## Provides / depends

See `_interfaces.md`. The sprite cel buffer enumeration and transparent index read are consumed from ASE. `LibraryPalette`
uses the `Id` type of DATA with the prefix `pal_`.

## References

- pixel editor documentation, Color mode page, https://www.pixel-editor.org/docs/color-mode/ (read 2026-12-07).
- Björn Ottosson, OKLab, https://bottosson.github.io/posts/oklab/ (hue and lightness keys).
- ADR-0009, ADR-0010, ADR-0352 in `spec/decisions/`.
