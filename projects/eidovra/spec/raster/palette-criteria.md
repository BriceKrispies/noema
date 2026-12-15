# Palette acceptance criteria

Owner: RAS. These are the acceptance criteria of the palette requirements REQ-RAS-020 to REQ-RAS-024, moved out of `palette.md` section 20 to keep that file within its size budget. The commands they verify are in `palette.md` section 6.5. Tests that verify them are in `testing.md`.


### REQ-RAS-020 — Palette value and limits

- **Statement:** A palette holds 1 to 256 entries, each with a canonical RGBA colour and an optional valid name. Constructors reject any other length or name.
- **Priority:** must

#### AC-RAS-020.1 — Length limits

- **Criterion:** `Palette::new` of 0 entries returns `palette.min_size`; of 257 entries returns `palette.size_limit`; of each length from 1 to 256 returns a palette whose `len()` equals the input length. Checked for all 256 lengths.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Es, array(palette_entry),
        (holds(array.len(Es) == 0) => holds(palette.new(Es) == Err("palette.min_size")))
        & (holds(array.len(Es) == 257) => holds(palette.new(Es) == Err("palette.size_limit")))
        & (holds(1 =< array.len(Es) and array.len(Es) =< 256)
           => holds(result.is_ok(palette.new(Es)) and array.len(entries(result.ok(palette.new(Es)))) == array.len(Es)))).
evidence := universal.
```

#### AC-RAS-020.2 — Name validation

- **Criterion:** `PaletteName::new` accepts every string of 1 to 64 bytes made of printable ASCII and of valid multibyte UTF-8 without control characters, and rejects the empty string, strings of 65 or more bytes, strings containing U+0000..U+001F or U+007F, and strings with leading or trailing whitespace. Each rejection returns `palette.name_invalid`. 10 000 random strings each of these classes are tested.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(S, str, holds(1 =< str.byte_len(S) and str.byte_len(S) =< 64 and (\+ palette.has_control(S, 0)) and (\+ palette.edge_space(S)))
            => holds(palette.name_new(S) == Ok(S))))
    & (all(S, str, holds(str.byte_len(S) == 0) => holds(palette.name_new(S) == Err("palette.name_invalid"))))
    & (all(S, str, holds(str.byte_len(S) >= 65) => holds(palette.name_new(S) == Err("palette.name_invalid"))))
    & (all(S, str, holds(palette.has_control(S, 0)) => holds(palette.name_new(S) == Err("palette.name_invalid"))))
    & (all(S, str, holds(palette.edge_space(S)) => holds(palette.name_new(S) == Err("palette.name_invalid")))).
evidence := [sampled(gen.PaletteName(valid), 10000), sampled(gen.PaletteName(empty), 10000), sampled(gen.PaletteName(too_long), 10000), sampled(gen.PaletteName(control), 10000), sampled(gen.PaletteName(edge_space), 10000)].
```

#### AC-RAS-020.3 — Entries are canonicalised

- **Criterion:** For 10 000 random entries with `rgba.a == 0` and random colour, `Palette::new` (and `apply_edit` and `apply_add` with the same entry) stores `Rgba8 { r: 0, g: 0, b: 0, a: 0 }`. Two entries `Rgba8 { r: 1, g: 2, b: 3, a: 0 }` and `Rgba8 { r: 9, g: 9, b: 9, a: 0 }` in one palette are stored as equal values.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(Q, ras.alpha_zero_entry_case,
        holds(a(rgba(entry(Q))) == 0)
        => holds(rgba(array.at(entries(result.ok(palette.new([entry(Q)]))), 0)) == Rgba8(0, 0, 0, 0)
                 and rgba(array.at(entries(result.ok(palette.added(pal(Q), at(Q), entry(Q)))), at(Q))) == Rgba8(0, 0, 0, 0)
                 and rgba(array.at(entries(result.ok(palette.edited(pal(Q), at(Q), rgba(entry(Q)), name(entry(Q))))), at(Q))) == Rgba8(0, 0, 0, 0))))
    & holds(array.at(entries(result.ok(palette.new([PaletteEntry(Rgba8(1, 2, 3, 0), None()), PaletteEntry(Rgba8(9, 9, 9, 0), None())]))), 0)
            == array.at(entries(result.ok(palette.new([PaletteEntry(Rgba8(1, 2, 3, 0), None()), PaletteEntry(Rgba8(9, 9, 9, 0), None())]))), 1)).
evidence := [sampled(gen.AlphaZeroEntryCase, 10000), concrete].
```

#### AC-RAS-020.4 — Default palette values

- **Criterion:** `default_palette(mode)` (palette.md section 8.8) has 16 entries for every colour mode. For `Rgba` and `Grayscale` entry `i` is `Rgba8 { r: 17*i, g: 17*i, b: 17*i, a: 255 }`, for `i` in `0..=15`. For `Indexed { transparent: t }`, the same holds except that entry `t` is `Rgba8 { r: 0, g: 0, b: 0, a: 0 }` when `t` is in `0..=15`; when `t` is in `16..=255` every entry is the grey ramp. Checked for `Rgba`, `Grayscale` and each of the 256 transparent indices. `cmd:sprite.create` with `Indexed { transparent: 0 }` gives the palette `default_palette` returns.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(I, u8, holds(I < 16)
            => holds(array.len(entries(palette.default_palette(Rgba()))) == 16
                     and array.at(entries(palette.default_palette(Rgba())), I) == PaletteEntry(Rgba8(17 * I, 17 * I, 17 * I, 255), None()))))
    & (all(I, u8, holds(I < 16)
            => holds(array.len(entries(palette.default_palette(Grayscale()))) == 16
                     and array.at(entries(palette.default_palette(Grayscale())), I) == PaletteEntry(Rgba8(17 * I, 17 * I, 17 * I, 255), None()))))
    & (all(T, u8, all(I, u8, holds(I < 16)
            => holds(array.len(entries(palette.default_palette(Indexed(PaletteIndex(T))))) == 16
                     and array.at(entries(palette.default_palette(Indexed(PaletteIndex(T)))), I)
                         == ( I == T -> PaletteEntry(Rgba8(0, 0, 0, 0), None()) ; PaletteEntry(Rgba8(17 * I, 17 * I, 17 * I, 255), None()) )))))
    & holds(palette.sprite_created_palette(Indexed(PaletteIndex(0))) == palette.default_palette(Indexed(PaletteIndex(0)))).
evidence := [exhaustive, exhaustive, exhaustive, concrete].
```

### REQ-RAS-021 — Index-preserving palette commands

- **Statement:** `add`, `remove`, `move`, `resize`, `sort` and `import` return an index map, and for a sprite target apply it to every cel and transparent index in the same transition. `edit` changes colour and name only.
- **Priority:** must

#### AC-RAS-021.1 — Pixels keep their colour after an insert

- **Criterion:** For 1 000 random Indexed sprites (three buffers, random indices) and an insert at a random position, every pixel's RGBA after the command equals its RGBA before the command, and the palette entry at the mapped index is the same entry as before.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.palette_insert_case,
        holds(result.is_ok(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(at(Q))), new_rgba(Q), new_name(Q), state(Q))))
        => (all(K, int, all(X, int, all(Y, int,
              holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q)))
              => holds(palette.sprite_cel_rgba_at(palette.next_state(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(at(Q))), new_rgba(Q), new_name(Q), state(Q))), target(Q), K, X, Y)
                       == palette.sprite_cel_rgba_at(state(Q), target(Q), K, X, Y)))))
            & all(I, u8,
              holds(I < array.len(entries(palette.target_palette(state(Q), target(Q)))))
              => holds(array.at(entries(palette.target_palette(palette.next_state(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(at(Q))), new_rgba(Q), new_name(Q), state(Q))), target(Q))),
                                palette_index_map.index_of(palette.add_map(palette.target_palette(state(Q), target(Q)), at(Q)), I))
                       == array.at(entries(palette.target_palette(state(Q), target(Q))), I))))).
evidence := sampled(gen.IndexedSpriteInsertCase, 1000).
```

#### AC-RAS-021.2 — Removal with and without remap

- **Criterion:** Removing an unused index succeeds and returns a map with `None` only at the removed index. Removing a used index without `remap_to` returns `palette.entry_in_use` and leaves the state unchanged. Removing a used index `i` with `remap_to = j` (`j != i`, `j < len`) makes every pixel that held `i` show the RGBA of the old entry `j`: for 1 000 random palettes with `i` and `j` drawn at random, every pixel that held `i` has, after the command, the RGBA that entry `j` had before it (the new index is `map.get(j)`), and every other pixel keeps its RGBA. For the equal-RGBA case, `palette[i].rgba == palette[j].rgba` (canonical), every pixel's RGBA is unchanged in 100% of 1 000 such cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.palette_remove_case,
        ((holds(palette.index_usage_of(state(Q), target(Q), removed(Q)) == 0 and result.is_ok(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), None(), state(Q))))
          => all(K, u8, holds(K < array.len(entries(palette.target_palette(state(Q), target(Q)))))
                 => holds((palette_index_map.get(palette.remove_map(palette.target_palette(state(Q), target(Q)), removed(Q), None()), PaletteIndex(K)) == None()) == (K == removed(Q))))))
        & ((holds(palette.index_usage_of(state(Q), target(Q), removed(Q)) > 0))
           => holds(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), None(), state(Q)) == Err("palette.entry_in_use")))
        & ((holds(remap_to(Q) \== removed(Q) and remap_to(Q) < array.len(entries(palette.target_palette(state(Q), target(Q)))) and result.is_ok(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), Some(PaletteIndex(remap_to(Q))), state(Q)))))
           => all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q)))
              => holds(palette.sprite_cel_rgba_at(palette.next_state(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), Some(PaletteIndex(remap_to(Q))), state(Q))), target(Q), K, X, Y)
                       == ( palette.sprite_cel_index_at(state(Q), target(Q), K, X, Y) == removed(Q)
                            -> rgba(array.at(entries(palette.target_palette(state(Q), target(Q))), remap_to(Q)))
                            ; palette.sprite_cel_rgba_at(state(Q), target(Q), K, X, Y) ))))))
        & ((holds(remap_to(Q) \== removed(Q) and remap_to(Q) < array.len(entries(palette.target_palette(state(Q), target(Q))))
                  and rgba(array.at(entries(palette.target_palette(state(Q), target(Q))), removed(Q))) == rgba(array.at(entries(palette.target_palette(state(Q), target(Q))), remap_to(Q)))
                  and result.is_ok(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), Some(PaletteIndex(remap_to(Q))), state(Q)))))
           => all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q)))
              => holds(palette.sprite_cel_rgba_at(palette.next_state(cmd:palette.remove(project(Q), target(Q), PaletteIndex(removed(Q)), Some(PaletteIndex(remap_to(Q))), state(Q))), target(Q), K, X, Y) == palette.sprite_cel_rgba_at(state(Q), target(Q), K, X, Y))))))).
evidence := sampled(gen.PaletteRemoveCase, 1000).
```

#### AC-RAS-021.3 — Sort is stable, total and matches concrete orders

- **Criterion:** For 1 000 random palettes of 1 to 256 entries and each `PaletteSortKey`, the sorted output is a permutation of the input, its keys are non-decreasing, and entries with equal keys keep their original relative order. Concretely: a grey palette `[(128,128,128), (0,0,0), (255,255,255)]` sorts by `Hue` to the same order; the palette `[red (255,0,0), grey (128,128,128), white (255,255,255), blue (0,0,255)]` sorts by `Hue` to `[grey, white, red, blue]` with map `0 -> 2, 1 -> 0, 2 -> 1, 3 -> 3`.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(Q, ras.palette_sort_case,
        holds(1 =< array.len(entries(pal(Q))) and array.len(entries(pal(Q))) =< 256)
        => (all(I, u8, holds(I < array.len(entries(pal(Q))))
                => holds(palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), I) < array.len(entries(pal(Q)))
                         and array.at(entries(palette.sorted(pal(Q), key(Q))), palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), I)) == array.at(entries(pal(Q)), I)))
            & all(I, u8, all(J, u8,
                holds(I < J and J < array.len(entries(pal(Q))))
                => holds(palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), I) \== palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), J))))
            & all(I, u8, all(J, u8,
                holds(I < J and J < array.len(entries(pal(Q))))
                => holds(palette.sort_key(key(Q), array.at(entries(palette.sorted(pal(Q), key(Q))), I)) =< palette.sort_key(key(Q), array.at(entries(palette.sorted(pal(Q), key(Q))), J)))))
            & all(I, u8, all(J, u8,
                holds(I < J and J < array.len(entries(pal(Q)))
                      and palette.sort_key(key(Q), array.at(entries(pal(Q)), I)) == palette.sort_key(key(Q), array.at(entries(pal(Q)), J)))
                => holds(palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), I) < palette_index_map.index_of(palette.sort_map(pal(Q), key(Q)), J)))))))
    & holds(palette.sorted(palette.of_rgba([Rgba8(128, 128, 128, 255), Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255)]), Hue())
            == palette.of_rgba([Rgba8(128, 128, 128, 255), Rgba8(0, 0, 0, 255), Rgba8(255, 255, 255, 255)]))
    & holds(palette.sorted(palette.of_rgba([Rgba8(255, 0, 0, 255), Rgba8(128, 128, 128, 255), Rgba8(255, 255, 255, 255), Rgba8(0, 0, 255, 255)]), Hue())
            == palette.of_rgba([Rgba8(128, 128, 128, 255), Rgba8(255, 255, 255, 255), Rgba8(255, 0, 0, 255), Rgba8(0, 0, 255, 255)])
            and palette_index_map.entries(palette.sort_map(palette.of_rgba([Rgba8(255, 0, 0, 255), Rgba8(128, 128, 128, 255), Rgba8(255, 255, 255, 255), Rgba8(0, 0, 255, 255)]), Hue()))
                == [Some(PaletteIndex(2)), Some(PaletteIndex(0)), Some(PaletteIndex(1)), Some(PaletteIndex(3))]).
evidence := [sampled(gen.PaletteSortCase, 1000), concrete, concrete].
```

#### AC-RAS-021.4 — Sprite in Rgba mode

- **Criterion:** For an Rgba sprite with a palette of 4 entries, `add` at index 1, `move` from 0 to 3, `resize` to 2, `sort` by `Lightness` and `remove` of index 1 each succeed (for `remove`, with no `remap_to`) and return their map, leave every cel buffer `==` to its value before the command, and change the palette as §8.5 gives. The same five commands on an Rgba sprite whose palette has one entry remove nothing and return `palette.min_size` for `remove`. No command returns `raster.mode_mismatch`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.rgba_sprite_case,
        (holds(array.len(entries(palette.target_palette(state(Q), target(Q)))) == 4 and mode(palette.target_sprite(state(Q), target(Q))) == Rgba())
         => (holds(result.is_ok(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(1)), new_rgba(Q), new_name(Q), state(Q)))) & holds(result.is_ok(cmd:palette.move(project(Q), target(Q), PaletteIndex(0), PaletteIndex(3), state(Q)))) & holds(result.is_ok(cmd:palette.resize(project(Q), target(Q), 2, state(Q)))) & holds(result.is_ok(cmd:palette.sort(project(Q), target(Q), Lightness(), state(Q)))) & holds(result.is_ok(cmd:palette.remove(project(Q), target(Q), PaletteIndex(1), None(), state(Q))))
             & all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q))) => holds(palette.sprite_cel_buffer(palette.next_state(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(1)), new_rgba(Q), new_name(Q), state(Q))), target(Q), K) == palette.sprite_cel_buffer(state(Q), target(Q), K))))) & all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q))) => holds(palette.sprite_cel_buffer(palette.next_state(cmd:palette.move(project(Q), target(Q), PaletteIndex(0), PaletteIndex(3), state(Q))), target(Q), K) == palette.sprite_cel_buffer(state(Q), target(Q), K))))) & all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q))) => holds(palette.sprite_cel_buffer(palette.next_state(cmd:palette.resize(project(Q), target(Q), 2, state(Q))), target(Q), K) == palette.sprite_cel_buffer(state(Q), target(Q), K))))) & all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q))) => holds(palette.sprite_cel_buffer(palette.next_state(cmd:palette.sort(project(Q), target(Q), Lightness(), state(Q))), target(Q), K) == palette.sprite_cel_buffer(state(Q), target(Q), K))))) & all(K, int, all(X, int, all(Y, int, holds(0 =< K and K < palette.sprite_cel_count(state(Q), target(Q))) => holds(palette.sprite_cel_buffer(palette.next_state(cmd:palette.remove(project(Q), target(Q), PaletteIndex(1), None(), state(Q))), target(Q), K) == palette.sprite_cel_buffer(state(Q), target(Q), K)))))
             & holds(palette.target_palette(palette.next_state(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(1)), new_rgba(Q), new_name(Q), state(Q))), target(Q)) == result.ok(palette.added(palette.target_palette(state(Q), target(Q)), 1, PaletteEntry(new_rgba(Q), new_name(Q)))))
             & holds(palette.target_palette(palette.next_state(cmd:palette.move(project(Q), target(Q), PaletteIndex(0), PaletteIndex(3), state(Q))), target(Q)) == result.ok(palette.moved(palette.target_palette(state(Q), target(Q)), 0, 3)))
             & holds(palette.target_palette(palette.next_state(cmd:palette.resize(project(Q), target(Q), 2, state(Q))), target(Q)) == result.ok(palette.resized(palette.target_palette(state(Q), target(Q)), 2)))
             & holds(palette.target_palette(palette.next_state(cmd:palette.sort(project(Q), target(Q), Lightness(), state(Q))), target(Q)) == palette.sorted(palette.target_palette(state(Q), target(Q)), Lightness()))
             & holds(palette.target_palette(palette.next_state(cmd:palette.remove(project(Q), target(Q), PaletteIndex(1), None(), state(Q))), target(Q)) == result.ok(palette.removed(palette.target_palette(state(Q), target(Q)), 1, None())))))
        & (holds(array.len(entries(palette.target_palette(state(Q), target(Q)))) == 1 and mode(palette.target_sprite(state(Q), target(Q))) == Rgba())
           => holds(cmd:palette.remove(project(Q), target(Q), PaletteIndex(1), None(), state(Q)) == Err("palette.min_size")))
        & (holds(mode(palette.target_sprite(state(Q), target(Q))) == Rgba())
           => holds(cmd:palette.add(project(Q), target(Q), Some(PaletteIndex(1)), new_rgba(Q), new_name(Q), state(Q)) \== Err("raster.mode_mismatch") and cmd:palette.move(project(Q), target(Q), PaletteIndex(0), PaletteIndex(3), state(Q)) \== Err("raster.mode_mismatch") and cmd:palette.resize(project(Q), target(Q), 2, state(Q)) \== Err("raster.mode_mismatch")
                    and cmd:palette.sort(project(Q), target(Q), Lightness(), state(Q)) \== Err("raster.mode_mismatch") and cmd:palette.remove(project(Q), target(Q), PaletteIndex(1), None(), state(Q)) \== Err("raster.mode_mismatch")))).
evidence := universal.
```

#### AC-RAS-021.5 — Import of a shorter palette

- **Criterion:** For an Indexed sprite with palette length 8 whose cel buffers use only indices `0..=5` and transparent index 0, `import` of a 6-entry palette returns `palette.entry_in_use` if any cel uses index 6 or 7, and otherwise succeeds with map `i -> i` for `i < 6` and `i -> None` for `6 <= i < 8`. A sprite whose transparent index is 7 with an 8-entry palette, imported with a 6-entry palette, returns `palette.entry_is_transparent`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.import_case,
        holds(array.len(entries(palette.target_palette(state(Q), target(Q)))) == 8
              and array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) == 6
              and mode(palette.target_sprite(state(Q), target(Q))) == Indexed(PaletteIndex(0)))
        => ((holds(palette.sprite_uses_index(state(Q), target(Q), 6) or palette.sprite_uses_index(state(Q), target(Q), 7))
             => holds(cmd:palette.import(project(Q), target(Q), format(Q), bytes(Q), state(Q)) == Err("palette.entry_in_use")))
            & (holds((\+ palette.sprite_uses_index(state(Q), target(Q), 6)) and (\+ palette.sprite_uses_index(state(Q), target(Q), 7)))
               => (holds(result.is_ok(cmd:palette.import(project(Q), target(Q), format(Q), bytes(Q), state(Q))))
                   & all(I, u8, holds(I < 6) => holds(palette_index_map.get(palette.import_map(palette.target_palette(state(Q), target(Q)), result.ok(palette.parse_palette(format(Q), bytes(Q)))), PaletteIndex(I)) == Some(PaletteIndex(I))))
                   & all(I, u8, holds(6 =< I and I < 8) => holds(palette_index_map.get(palette.import_map(palette.target_palette(state(Q), target(Q)), result.ok(palette.parse_palette(format(Q), bytes(Q)))), PaletteIndex(I)) == None()))))))
    & all(Q, ras.import_case,
        holds(array.len(entries(palette.target_palette(state(Q), target(Q)))) == 8
              and array.len(entries(result.ok(palette.parse_palette(format(Q), bytes(Q))))) == 6
              and mode(palette.target_sprite(state(Q), target(Q))) == Indexed(PaletteIndex(7)))
        => holds(cmd:palette.import(project(Q), target(Q), format(Q), bytes(Q), state(Q)) == Err("palette.entry_is_transparent"))).
evidence := [universal, universal].
```

#### AC-RAS-021.7 — Sort and remove remap pixel overrides of an Indexed sprite

- **Criterion:** For an Indexed sprite whose palette is `[red (255,0,0), grey (128,128,128), white (255,255,255), blue (0,0,255)]`, whose document holds one Pixel payload with index 0 in one pixel and index 3 in another, and in which no cel uses index 3: `cmd:palette.sort` with key `Hue` returns the map `0 -> 2, 1 -> 0, 2 -> 1, 3 -> 3`, and the stored document holds indices 2 and 3 in the same two pixels, in one revision that undo restores. On the same sprite before the sort, `cmd:palette.remove` of index 3 without `remap_to` returns `palette.entry_in_use` with details `{ index: 3, count: 1 }` and leaves the document unchanged. The same sort on an Rgba sprite with the same Pixel payload changes no payload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette.fixture_indexed_sprite_with_palette([Rgba8(255, 0, 0, 255), Rgba8(128, 128, 128, 255), Rgba8(255, 255, 255, 255), Rgba8(0, 0, 255, 255)]), cels_using_index(3) == 0, pixel_payload(indices([0, 3])), same_sprite_in_rgba_mode_with_the_same_pixel_payload].
do := [cmd:palette.sort(Hue()), undo(), cmd:palette.remove(PaletteIndex(3), None())].
expect := [sort_map == [Some(PaletteIndex(2)), Some(PaletteIndex(0)), Some(PaletteIndex(1)), Some(PaletteIndex(3))], stored_payload_indices_after_sort == [2, 3], revisions_added_by_sort == 1, state_after_undo == state_before_sort, remove_result == Err("palette.entry_in_use"), remove_error_details == details(3, 1), state_after_refused_remove == state_before_remove, payloads_changed_by_sort_on_rgba_sprite == 0].
```

#### AC-RAS-021.8 — Import checks pixel overrides

- **Criterion:** For an Indexed sprite with an 8-entry palette, transparent index 0, cel buffers that use only indices 0 to 5, and one Pixel payload that stores index 7 at one pixel, `cmd:palette.import` of a 6-entry palette returns `palette.entry_in_use` and leaves the state unchanged. With the Pixel payload storing index 5 instead, the same import succeeds with map `i -> i` for `i < 6` and `i -> None` for `6 <= i < 8`, and the payload still holds index 5.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [palette.fixture_indexed_sprite(0, palette.fixture_palette(8), 32, 32), cel_buffer_indices_within(0, 5), pixel_payload(indices([7])), pixel_payload(indices([5])), palette.fixture_palette_bytes(6)].
do := [cmd:palette.import(Gpl(), palette.fixture_palette_bytes(6))].
expect := [import_result_with_payload_index_7 == Err("palette.entry_in_use"), state_after_refused_import == state_before_import, import_map_with_payload_index_5_below_6 == [Some(0), Some(1), Some(2), Some(3), Some(4), Some(5)], import_map_with_payload_index_5_at_6_and_7 == [None(), None()], payload_indices_after_import_with_index_5 == [5]].
```

#### AC-RAS-021.9 — Resize of the default palette keeps the transparent entry

- **Criterion:** For an Indexed sprite with transparent index 0, the default palette (palette.md section 8.8) and an empty 32 by 32 cel (every pixel index 0), `cmd:palette.resize` with `new_len` 4 succeeds, returns the map that is the identity on `0..4` with `None` on `4..16`, and leaves the palette equal to entries 0 to 3 of the default: `{0,0,0,0}`, `{17,17,17,255}`, `{34,34,34,255}`, `{51,51,51,255}`. With transparent index 5 instead, the same resize returns `palette.entry_is_transparent`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(result.is_ok(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 4, palette.fixture_indexed_sprite(0, palette.default_palette(Indexed(PaletteIndex(0))), 32, 32)))
          and array.take(entries(palette.target_palette(palette.next_state(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 4, palette.fixture_indexed_sprite(0, palette.default_palette(Indexed(PaletteIndex(0))), 32, 32))), palette.fixture_target())), 4)
              == [PaletteEntry(Rgba8(0, 0, 0, 0), None()), PaletteEntry(Rgba8(17, 17, 17, 255), None()),
                  PaletteEntry(Rgba8(34, 34, 34, 255), None()), PaletteEntry(Rgba8(51, 51, 51, 255), None())]
          and array.len(entries(palette.target_palette(palette.next_state(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 4, palette.fixture_indexed_sprite(0, palette.default_palette(Indexed(PaletteIndex(0))), 32, 32))), palette.fixture_target()))) == 4)
    & all(I, u8, holds(I < 4)
            => holds(palette_index_map.get(palette.resize_map(palette.default_palette(Indexed(PaletteIndex(0))), 4), PaletteIndex(I)) == Some(PaletteIndex(I))))
    & all(I, u8, holds(4 =< I and I < 16)
            => holds(palette_index_map.get(palette.resize_map(palette.default_palette(Indexed(PaletteIndex(0))), 4), PaletteIndex(I)) == None()))
    & holds(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 4, palette.fixture_indexed_sprite(5, palette.default_palette(Indexed(PaletteIndex(5))), 32, 32)) == Err("palette.entry_is_transparent")).
evidence := [concrete, exhaustive, exhaustive, concrete].
```

#### AC-RAS-021.10 — Growth over the transparent index

- **Criterion:** For an Indexed sprite with a 4-entry palette and transparent index 4 (outside the palette), `cmd:palette.add` at index 4, `cmd:palette.resize` to 5 and `cmd:palette.import` of a 5-entry palette each return `palette.entry_is_transparent` and leave the state unchanged. With transparent index 3 the resize to 5 succeeds. With transparent index 9 the resize to 5 succeeds and index 9 still passes through unchanged in the map.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(cmd:palette.add(palette.fixture_project(), palette.fixture_target(), Some(PaletteIndex(4)), Rgba8(0, 0, 0, 255), None(), palette.fixture_indexed_sprite(4, palette.fixture_palette(4), 32, 32)) == Err("palette.entry_is_transparent")
          and cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 5, palette.fixture_indexed_sprite(4, palette.fixture_palette(4), 32, 32)) == Err("palette.entry_is_transparent")
          and cmd:palette.import(palette.fixture_project(), palette.fixture_target(), Gpl(), palette.fixture_palette_bytes(5), palette.fixture_indexed_sprite(4, palette.fixture_palette(4), 32, 32)) == Err("palette.entry_is_transparent")
          and palette.next_state(cmd:palette.add(palette.fixture_project(), palette.fixture_target(), Some(PaletteIndex(4)), Rgba8(0, 0, 0, 255), None(), palette.fixture_indexed_sprite(4, palette.fixture_palette(4), 32, 32))) == palette.fixture_indexed_sprite(4, palette.fixture_palette(4), 32, 32))
    & holds(result.is_ok(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 5, palette.fixture_indexed_sprite(3, palette.fixture_palette(4), 32, 32))))
    & holds(result.is_ok(cmd:palette.resize(palette.fixture_project(), palette.fixture_target(), 5, palette.fixture_indexed_sprite(9, palette.fixture_palette(4), 32, 32)))
            and palette_index_map.get(palette.resize_map(palette.fixture_palette(4), 5), PaletteIndex(9)) == Some(PaletteIndex(9))).
evidence := [concrete, concrete, concrete].
```

### REQ-RAS-022 — Palette queries

- **Statement:** Queries return palette data, the nearest index for a colour, and the usage count of every index, without changing state.
- **Priority:** must

#### AC-RAS-022.1 — Nearest query agrees with the conversion

- **Criterion:** For 10 000 random opaque colours and random palettes, `qry:palette.nearest` returns the same index as `nearest_index` (colour-modes.md §8.5) over the same palette.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.nearest_query_case,
        holds(a(colour(Q)) == 255)
        => holds(qry:palette.nearest(target(Q), colour(Q), PaletteIndex(transparent(Q)), state(Q))
                 == colour.nearest_index(palette.lut(palette.target_palette(state(Q), target(Q))), colour(Q), PaletteIndex(transparent(Q))))).
evidence := sampled(gen.NearestQueryCase, 10000).
```

#### AC-RAS-022.2 — Usage counts sum to pixel count

- **Criterion:** For 1 000 random sets of Indexed buffers, `index_usage` returns counts whose sum equals the number of pixels in the stored tiles (4096 per tile).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Bs, array(pixel_buffer),
        holds(array.sum(palette.index_usage(Bs)) == 4096 * array.sum(array.map(pixel_buffer.stored_tile_count, Bs)))).
evidence := sampled(gen.IndexedBufferSet, 1000).
```

#### AC-RAS-021.6 — Achromatic threshold

- **Criterion:** For every `(r, g, b)` in `{0..255}^3`, the Hue key of a single-entry palette holding that colour is `-1.0` exactly when `r == g == b`, and lies in `[0, 2 * pi)` otherwise. Additionally, for every grey `(v, v, v)`, the integer OKLab `a` and `b` of colour-modes.md §8.4 are both `0`. Checked exhaustively (16 777 216 colours).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(R, u8, all(G, u8, all(B, u8,
            holds((R == G and G == B) == (palette.sort_key(Hue(), PaletteEntry(Rgba8(R, G, B, 255), None())) == -1.0))
            & (holds(R \== G or G \== B)
               => holds(0.0 =< palette.sort_key(Hue(), PaletteEntry(Rgba8(R, G, B, 255), None()))
                        and palette.sort_key(Hue(), PaletteEntry(Rgba8(R, G, B, 255), None())) < 6.283185307179586)))))
    & (all(V, u8, holds(array.at(colour.oklab(Rgba8(V, V, V, 255)), 1) == 0 and array.at(colour.oklab(Rgba8(V, V, V, 255)), 2) == 0)))).
evidence := [exhaustive, exhaustive].
```

#### AC-RAS-022.3 — Library target usage is all zero

- **Criterion:** `qry:palette.usage` with `PaletteTarget::Library(id)` returns a `PaletteUsage` whose `pixels` and `cels` are both `[0; 256]` for every library palette in 500 random cases, and never an error.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.library_target_case,
        holds(qry:palette.usage(Library(library_id(Q)), state(Q))
              == Ok(PaletteUsage(array.make(256, 0), array.make(256, 0))))).
evidence := sampled(gen.LibraryTargetCase, 500).
```

#### AC-RAS-022.4 — Missing targets

- **Criterion:** For 100 random absent library ids and 100 random absent sprite ids, every command and query of §6.5 and §6.6 that takes a `PaletteTarget` returns `palette.library_not_found` for the absent library and `sprite.not_found` for the absent sprite, with no other code, and leaves the state unchanged (`palette.md` §6.5 Errors fields).
- **Verification:** property
- **Class:** exact

```formal
statement := (all(Q, ras.absent_library_case,
        holds(cmd:palette.add(project(Q), Library(absent_id(Q)), None(), new_rgba(Q), new_name(Q), state(Q)) == Err("palette.library_not_found")
              and cmd:palette.remove(project(Q), Library(absent_id(Q)), PaletteIndex(0), None(), state(Q)) == Err("palette.library_not_found")
              and cmd:palette.move(project(Q), Library(absent_id(Q)), PaletteIndex(0), PaletteIndex(0), state(Q)) == Err("palette.library_not_found")
              and cmd:palette.edit(project(Q), Library(absent_id(Q)), PaletteIndex(0), None(), None(), state(Q)) == Err("palette.library_not_found")
              and cmd:palette.resize(project(Q), Library(absent_id(Q)), 1, state(Q)) == Err("palette.library_not_found")
              and cmd:palette.sort(project(Q), Library(absent_id(Q)), Lightness(), state(Q)) == Err("palette.library_not_found")
              and cmd:palette.import(project(Q), Library(absent_id(Q)), Gpl(), [], state(Q)) == Err("palette.library_not_found")
              and qry:palette.get(Library(absent_id(Q)), state(Q)) == Err("palette.library_not_found")
              and qry:palette.nearest(Library(absent_id(Q)), Rgba8(0, 0, 0, 255), PaletteIndex(0), state(Q)) == Err("palette.library_not_found")
              and qry:palette.usage(Library(absent_id(Q)), state(Q)) == Err("palette.library_not_found")
              and qry:palette.export(Library(absent_id(Q)), Gpl(), state(Q)) == Err("palette.library_not_found"))))
    & (all(Q, ras.absent_sprite_case,
        holds(cmd:palette.add(project(Q), Sprite(document(Q), absent_id(Q)), None(), new_rgba(Q), new_name(Q), state(Q)) == Err("sprite.not_found")
              and cmd:palette.remove(project(Q), Sprite(document(Q), absent_id(Q)), PaletteIndex(0), None(), state(Q)) == Err("sprite.not_found")
              and cmd:palette.move(project(Q), Sprite(document(Q), absent_id(Q)), PaletteIndex(0), PaletteIndex(0), state(Q)) == Err("sprite.not_found")
              and cmd:palette.edit(project(Q), Sprite(document(Q), absent_id(Q)), PaletteIndex(0), None(), None(), state(Q)) == Err("sprite.not_found")
              and cmd:palette.resize(project(Q), Sprite(document(Q), absent_id(Q)), 1, state(Q)) == Err("sprite.not_found")
              and cmd:palette.sort(project(Q), Sprite(document(Q), absent_id(Q)), Lightness(), state(Q)) == Err("sprite.not_found")
              and cmd:palette.import(project(Q), Sprite(document(Q), absent_id(Q)), Gpl(), [], state(Q)) == Err("sprite.not_found")
              and qry:palette.get(Sprite(document(Q), absent_id(Q)), state(Q)) == Err("sprite.not_found")
              and qry:palette.nearest(Sprite(document(Q), absent_id(Q)), Rgba8(0, 0, 0, 255), PaletteIndex(0), state(Q)) == Err("sprite.not_found")
              and qry:palette.usage(Sprite(document(Q), absent_id(Q)), state(Q)) == Err("sprite.not_found")
              and qry:palette.export(Sprite(document(Q), absent_id(Q)), Gpl(), state(Q)) == Err("sprite.not_found")))).
evidence := [sampled(gen.AbsentLibraryCase, 100), sampled(gen.AbsentSpriteCase, 100)].
```

### REQ-RAS-023 — Palette file import and export

- **Statement:** Palettes import and export in the formats of `palette-formats.md`. Import replaces the target palette. Export is a pure function of the palette.
- **Priority:** must

#### AC-RAS-023.1 — Round trip for every format

- **Criterion:** For 500 random palettes of each length class (1, 2, 16, 256 entries) and each format of `palette-formats.md` section 7 (`Gpl`, `JascPal`, `Hex`, `PxlPalette`), `import(export(p)) == p`. `Gpl` and `PxlPalette` are tested with palettes whose entries have alpha 255 and valid names. `JascPal` and `Hex` store no names and are tested with unnamed palettes of alpha 255 only, because they cannot round-trip names (DEF-RAS-R7-208). Canonical entries are the only entries generated.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_palettes(500, lengths([1, 2, 16, 256]), alpha(255), valid_names(), formats([Gpl(), PxlPalette()])), random_palettes(500, lengths([1, 2, 16, 256]), alpha(255), unnamed(), formats([JascPal(), Hex()]))].
forward := [export(palette, format)].
backward := [import(exported)].
samples := 500.
expect := [import(export(P, Gpl())) == P, import(export(P, PxlPalette())) == P, import(export(P, JascPal())) == P, import(export(P, Hex())) == P].
```

### REQ-RAS-024 — Library palettes

- **Statement:** A library palette has its own identity, and its commands leave every sprite unchanged.
- **Priority:** must

#### AC-RAS-024.1 — Library index changes touch no pixel

- **Criterion:** For 500 random library palettes and index moves, no sprite buffer changes, checked by comparing every buffer `==` before and after the command.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.library_move_case,
        holds(result.is_ok(cmd:palette.move(project(Q), Library(library_id(Q)), PaletteIndex(from_index(Q)), PaletteIndex(to_index(Q)), state(Q))))
        => holds(palette.all_sprite_buffers(palette.next_state(cmd:palette.move(project(Q), Library(library_id(Q)), PaletteIndex(from_index(Q)), PaletteIndex(to_index(Q)), state(Q))))
                 == palette.all_sprite_buffers(state(Q)))).
evidence := sampled(gen.LibraryMoveCase, 500).
```
