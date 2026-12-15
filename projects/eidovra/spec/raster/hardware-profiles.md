# Retro hardware profiles and validation

Owner: RAS. Identifiers: REQ-RAS-120 to REQ-RAS-124, TEST-RAS-120 to TEST-RAS-124, INV-RAS-120 and INV-RAS-121. Decisions: ADR-1364, ADR-1365. Command namespace `hw` (request to ARCH for `contracts.md` §9.1). This is the owner brief section 8 items "configurable retro hardware graphics constraints" and "validation against console-specific palette, tile, sprite and resolution restrictions". A profile is data; validation is one generic, deterministic function of a profile, a sprite and a scope; no rule is written per console in code. Palette compliance in general is `palette-tools.md` §4 rule 8, which calls this validation when `ComplianceRules.hardware` is set.

Reference behaviour (own terms): Pro Motion NG and the reference editor's console palette presets, tile-editor limits of SNES and Game Boy toolchains.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.hw_profiles_per_project_max` | `64` | custom profiles | `REQ-RAS-120` |
| `limit.hw_rules_per_profile_max` | `32` | rules | `REQ-RAS-120` |
| `limit.hw_profile_name_max` | `64` | bytes | `REQ-RAS-120` |
| `limit.hw_master_palette_max` | `4096` | colours of a master palette | `REQ-RAS-120` |
| `limit.hw_violation_examples_max` | `32` | examples listed per rule | `REQ-RAS-122` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-RAS-120 | The profile model and the custom profile library |
| Requirement | REQ-RAS-121 | The built-in profiles |
| Requirement | REQ-RAS-122 | Validation of resolution, palette, cell, tile and sprite rules |
| Requirement | REQ-RAS-123 | Applying a profile and snapping colours |
| Requirement | REQ-RAS-124 | Integration with export, the palette policy and the viewport overlay |
| Invariant | INV-RAS-120 | Validation is a pure function and never changes a sprite |
| Invariant | INV-RAS-121 | A snapped palette is representable on the profile |
| Command | `cmd:hw.profile_create`, `cmd:hw.profile_update`, `cmd:hw.profile_delete`, `cmd:hw.apply`, `cmd:hw.snap_colours` | §5 |
| Query | `qry:hw.profile_list`, `qry:hw.profile_get`, `qry:hw.validate` | §6 |

## 2. Data structures

### type:HardwareProfile

- **Owner:** RAS

```rust
pub struct HardwareProfile {
    pub id: HwProfileId,             // built-in profiles have the fixed ids of §4; custom ones a per-project counter
    pub name: HwProfileName,         // 1..=limit.hw_profile_name_max bytes
    pub rules: Vec<HwRule>,          // 0..=limit.hw_rules_per_profile_max, evaluated and reported in order
}
pub struct HwProfileId(pub u32);
pub enum HardwareProfileRef { Builtin(BuiltinProfile), Library(HwProfileId) }
pub enum BuiltinProfile { Nes, GameBoy, GameBoyColor, MasterSystem, MegaDrive, Snes, GameBoyAdvance, Pico8, ZxSpectrum, C64Hires, C64Multicolour }
```

### type:HwProfileName

- **Owner:** RAS

```rust
pub struct HwProfileName(pub SmolStr);   // 1..=limit.hw_profile_name_max bytes
```

### type:HwRule

- **Owner:** RAS

```rust
pub enum HwRule {
    Resolution { allowed: Vec<SizeRule> },
    ColourDepth { r_bits: u8, g_bits: u8, b_bits: u8 },                // every palette colour must be representable (rule 2)
    MasterPalette { colours: Vec<Rgba8> },                             // every palette colour must be one of these (<= limit.hw_master_palette_max)
    TotalColours { max: u16, transparent_counts: bool },               // the number of distinct non-transparent colours used (rule 3)
    SubPalettes { count: u8, size: u8, slot0_transparent: bool, slot0_shared: bool, applies_to: HwLayerRole },
    CellColours { cell_w: u8, cell_h: u8, max_colours: u8, same_brightness: bool, global_colours: u8, applies_to: HwLayerRole },
    Tiles { w: u8, h: u8, max_unique: Option<u32>, flip_x_equal: bool, flip_y_equal: bool, applies_to: HwLayerRole },
    Sprites { sizes: Vec<(u16, u16)>, max_total: Option<u32>, max_per_scanline: Option<u32>, max_colours: u8, applies_to_slices_of_kind: SmolStr },
}
pub enum SizeRule { Exact(u32, u32), MultipleOf { w: u32, h: u32 }, AtMost { w: u32, h: u32 } }
pub enum HwLayerRole { Background, Sprite, All }   // a layer is a sprite layer when its user data kind is "hw.sprite"; otherwise background
```

### type:HwReport

- **Owner:** RAS

```rust
pub struct HwReport {
    pub profile: HardwareProfileRef,
    pub passed: bool,
    pub results: Vec<HwRuleResult>,    // one per rule, in the rule order
}
pub struct HwRuleResult {
    pub rule_index: u8,
    pub passed: bool,
    pub violations: u64,               // exact total
    pub examples: Vec<HwViolation>,    // at most limit.hw_violation_examples_max, first in the order of rule 7
}
pub struct HwViolation { pub frame: Option<Id<Frame>>, pub layer: Option<Id<Layer>>, pub rect: Option<RasterRect>, pub detail: HwDetail }
pub enum HwDetail {
    SizeNotAllowed { w: u32, h: u32 },
    ColourNotRepresentable { index: PaletteIndex, rgba: Rgba8 },
    ColourNotInMaster { index: PaletteIndex, rgba: Rgba8 },
    TooManyColours { found: u32, max: u32 },
    SubPaletteOverflow { found: u32, max: u32 },
    CellTooManyColours { found: u32, max: u32 },
    CellMixedBrightness,
    TooManyTiles { found: u32, max: u32 },
    SpriteSizeNotAllowed { w: u32, h: u32 },
    TooManySprites { found: u32, max: u32 },
    TooManySpritesOnScanline { row: i32, found: u32, max: u32 },
    SpriteTooManyColours { found: u32, max: u32 },
    NeedsIndexed,
}
```

The library is `Project.hw_profiles: OrdMap<HwProfileId, HardwareProfile>`; the profile a sprite is checked against is `Sprite.hardware: Option<HardwareProfileRef>` (requests to DATA and PXL, rows 9 and 11).

## 3. Rules

1. **Scope.** Validation reads the sprite at every frame (or the scope's frames) as the flattened frame of each role: the `Background` role is the flatten of the layers that are not sprite layers; each sprite slice (`Sprites` rule) is read from the flatten of the sprite layers inside the slice's rectangle at that frame. Hidden layers are skipped.
2. **Representable colour.** For `ColourDepth { r_bits, g_bits, b_bits }`, a channel value `v` (0..=255) is representable when `v == expand(v >> (8 - bits), bits)` with `expand(x, bits)` the repetition of the `bits`-bit value to 8 bits (`x * 255 / (2^bits - 1)` rounded half even, which for 1 to 8 bits is the bit-replication). A colour is representable when each of its three channels is. A bit count of 0 or above 8 is `err:hw.invalid_profile`.
3. **Colour counts.** `TotalColours` counts the distinct `(r, g, b)` triples of the non-transparent entries of the palette that at least one pixel of the scope uses (all palette entries when the scope has no pixel selection); with `transparent_counts` the transparent colour adds one.
4. **Sub-palettes.** `SubPalettes { count, size }`: the colours used by each tile-sized cell of the profile's `Tiles` rule (or of the profile's `CellColours` rule when no tile rule exists, or 8 by 8) must all belong to one group of `size` consecutive palette indices starting at a multiple of `size`; with `slot0_shared` the first index of every group is the same colour in all groups (the backdrop); with `slot0_transparent` the first index of each group is the transparent colour and is not counted. The number of groups is at most `count`. A cell that uses colours of two groups is a `SubPaletteOverflow`. `SubPalettes` is evaluated on Indexed sprites only; on an Rgba or Grayscale sprite it yields one violation `NeedsIndexed` (the rule is reported, never skipped silently), and the cell and colour-count rules still apply to the colours.
5. **Cells.** `CellColours { cell_w, cell_h, max_colours, same_brightness, global_colours }`: the sprite is divided into a grid of `cell_w` by `cell_h` cells starting at (0, 0); a cell may hold at most `max_colours` distinct non-transparent colours not counting the `global_colours` most used colours of the whole frame (the backdrop colours). `same_brightness`: all the cell's colours must have the same value of a brightness flag, defined as the largest channel being above 0xD7 (the ZX Spectrum "bright" bit); a mixed cell is `CellMixedBrightness` (black counts as either).
6. **Tiles.** `Tiles { w, h, max_unique }`: the background flatten is divided into `w` by `h` tiles from (0, 0); partial tiles at the edges are padded with the transparent colour; the number of unique tiles is the number of distinct pixel contents (colours, not indices), with `flip_x_equal` and `flip_y_equal` treating a mirror image as equal; more than `max_unique` is `TooManyTiles`.
7. **Sprites.** A `Sprites` rule applies to the slices of the sprite whose user-data kind equals `applies_to_slices_of_kind` (conventionally `"hw.sprite"`). Each slice's rectangle must have a size in `sizes` (`SpriteSizeNotAllowed`), at most `max_colours` distinct non-transparent colours (`SpriteTooManyColours`), at most `max_total` slices per frame (`TooManySprites`), and no scanline row may be crossed by more than `max_per_scanline` slice rectangles of the same frame (`TooManySpritesOnScanline`, the first offending row reported). Examples are ordered by frame, then layer id, then rectangle top, then left.
8. **Pure and read-only (INV-RAS-120).** `qry:hw.validate` reads the document and returns a value; two calls with the same document and profile give equal reports.
9. **Resolution.** `Resolution { allowed }` passes when any `SizeRule` holds for the sprite's canvas size.

## 4. Built-in profiles

The built-in profiles are fixed data of the application (hash-pinned bundled resources like the fonts of the design system; `Library` copies of them are custom profiles). Each lists the rules below; "tile" means a hardware tile of the system. Sizes of sprites are (width, height).

| Profile | Rules |
|---|---|
| `Nes` | `Resolution` Exact 256 by 240; `MasterPalette` the 54 usable colours of the bundled palette `nes-2c02`; `SubPalettes { count: 4, size: 4, slot0_transparent: false, slot0_shared: true, applies_to: Background }` evaluated per 16 by 16 attribute cell; `CellColours { 16, 16, 3, false, 1, Background }`; `Tiles { 8, 8, max_unique: 256, flip: false, Background }`; `Sprites { sizes: [(8,8),(8,16)], max_total: 64, max_per_scanline: 8, max_colours: 3, kind "hw.sprite" }`; `SubPalettes { 4, 4, true, false, Sprite }` |
| `GameBoy` | `Resolution` Exact 160 by 144; `TotalColours { 4, false }`; `Tiles { 8, 8, max_unique: 256, false, Background }`; `Sprites { [(8,8),(8,16)], 40, 10, 3, "hw.sprite" }` |
| `GameBoyColor` | `Resolution` Exact 160 by 144; `ColourDepth { 5, 5, 5 }`; `SubPalettes { 8, 4, false, false, Background }`; `SubPalettes { 8, 4, true, false, Sprite }`; `CellColours { 8, 8, 4, false, 0, Background }`; `Tiles { 8, 8, max_unique: 768, true, Background }`; `Sprites { [(8,8),(8,16)], 40, 10, 3, "hw.sprite" }` |
| `MasterSystem` | `Resolution` Exact 256 by 192; `ColourDepth { 2, 2, 2 }`; `SubPalettes { 2, 16, false, false, Background }`; `SubPalettes { 1, 16, true, false, Sprite }`; `Tiles { 8, 8, max_unique: 448, true, Background }`; `Sprites { [(8,8),(8,16)], 64, 8, 15, "hw.sprite" }` |
| `MegaDrive` | `Resolution` Exact 320 by 224 or 256 by 224; `ColourDepth { 3, 3, 3 }`; `SubPalettes { 4, 16, true, false, All }`; `Tiles { 8, 8, max_unique: 2048, true, Background }`; `Sprites { sizes of every (8a, 8b) with a, b in 1..=4, max_total 80, max_per_scanline 20, 15, "hw.sprite" }` |
| `Snes` | `Resolution` Exact 256 by 224 or 256 by 240; `ColourDepth { 5, 5, 5 }`; `SubPalettes { 8, 16, true, false, Background }`; `SubPalettes { 8, 16, true, false, Sprite }`; `Tiles { 8, 8, max_unique: 1024, true, Background }`; `Sprites { [(8,8),(16,16),(32,32),(64,64),(16,32),(32,64)], 128, 32, 15, "hw.sprite" }` |
| `GameBoyAdvance` | `Resolution` Exact 240 by 160; `ColourDepth { 5, 5, 5 }`; `SubPalettes { 16, 16, true, false, All }`; `Tiles { 8, 8, max_unique: 1024, true, Background }`; `Sprites { sizes of 8 by 8, 16 by 16, 32 by 32, 64 by 64, 16 by 8, 32 by 8, 32 by 16, 64 by 32, 8 by 16, 8 by 32, 16 by 32, 32 by 64, max_total 128, no scanline limit, 15, "hw.sprite" }` |
| `Pico8` | `Resolution` Exact 128 by 128; `MasterPalette` the 16 colours `#000000 #1D2B53 #7E2553 #008751 #AB5236 #5F574F #C2C3C7 #FFF1E8 #FF004D #FFA300 #FFEC27 #00E436 #29ADFF #83769C #FF77A8 #FFCCAA`; `TotalColours { 16, false }`; `Tiles { 8, 8, max_unique: 256, false, All }` |
| `ZxSpectrum` | `Resolution` Exact 256 by 192; `MasterPalette` the 15 colours of the normal and bright sets with channel values 0x00 and 0xD7 (normal) or 0xFF (bright), black counted once; `CellColours { 8, 8, 2, true, 0, All }` |
| `C64Hires` | `Resolution` Exact 320 by 200; `MasterPalette` the 16 colours `#000000 #FFFFFF #68372B #70A4B2 #6F3D86 #588D43 #352879 #B8C76F #6F4F25 #433900 #9A6759 #444444 #6C6C6C #9AD284 #6C5EB5 #959595`; `CellColours { 8, 8, 2, false, 0, Background }` |
| `C64Multicolour` | `Resolution` Exact 160 by 200 at pixel ratio 2 to 1; the same master palette; `CellColours { 4, 8, 4, false, 1, Background }` |

### 4.1 Bundled palette data (P6, owner-decided 2026-12-12: bundled, each value with a source note, flagged for the owner to verify)

Every colour value that a built-in profile uses is listed here, so that no value is a hidden choice. Every row is **flagged: values to be verified by the owner** (they were written from the published sources named, not checked by an agent against the original material; `qry:hw.profile_get` reports the flag as `provenance = "unverified"` until the owner clears it by a change of this table). The bytes of each bundled palette are pinned by hash in the profile (the hash is recomputed when a value changes).

| Palette | Colours (RGB hex, in index order) | Source note | Status |
|---|---|---|---|
| `pico8` (profile `Pico8`) | `000000 1D2B53 7E2553 008751 AB5236 5F574F C2C3C7 FFF1E8 FF004D FFA300 FFEC27 00E436 29ADFF 83769C FF77A8 FFCCAA` | The 16 fixed colours of the PICO-8 fantasy console as published in its manual (Lexaloffle). One canonical palette. | unverified |
| `c64-pepto` (profiles `C64Hires`, `C64Multicolour`) | `000000 FFFFFF 68372B 70A4B2 6F3D86 588D43 352879 B8C76F 6F4F25 433900 9A6759 444444 6C6C6C 9AD284 6C5EB5 959595` | The "Pepto" VIC-II palette (Philip Timmermann), the most used measured-from-hardware palette of the Commodore 64 community. The C64 has no single canonical RGB set; this is a choice. | unverified |
| `zx-spectrum` (profile `ZxSpectrum`) | normal `000000 0000D7 D70000 D700D7 00D700 00D7D7 D7D700 D7D7D7`; bright `0000FF FF0000 FF00FF 00FF00 00FFFF FFFF00 FFFFFF` (bright black is the normal black, counted once: 15 colours) | The usual emulator values with channel levels `0xD7` (normal) and `0xFF` (bright). The machine produces analogue levels; some emulators use `0xCD`. A choice. | unverified |
| `gb-dmg` (profile `GameBoy`) | `0F380F 306230 8BAC0F 9BBC0F` (darkest to lightest) | The four-shade green of the original Game Boy screen as widely rendered by emulators and palette sites (one of several in use; a grey set `000000 555555 AAAAAA FFFFFF` is the common alternative). A choice. | unverified |
| `nes-2c02` (profile `Nes`), rows of 16 by PPU colour index `$00` to `$3F` | `$00` row: `626262 001FB2 2404C8 5200B2 730076 800024 730B00 522800 244400 005700 005C00 005324 003C76 000000 000000 000000`; `$10` row: `ABABAB 0D57FF 4B30FF 8A13FF BC08D6 D21269 C72E00 9D5400 607B00 209800 00A300 009942 007DB4 000000 000000 000000`; `$20` row: `FFFFFF 53AEFF 9085FF D365FF FF57FF FF5DCF FF7757 FA9E00 BDC700 7AE700 43F611 26EF7E 2CD5F6 4E4E4E 000000 000000`; `$30` row: `FFFFFF B6E1FF CED1FF E9C3FF FFBCFF FFBDF4 FFC6C3 FFD59A E9E681 CEF481 B6FB9A A9FAC3 A9F0F4 B8B8B8 000000 000000` | A widely used 2C02 rendering (the "smooth" composite-decoded palette described on the nesdev wiki). The NES PPU outputs a signal, not RGB, so every RGB set is a decoding choice. 54 entries are non-black; the other 10 (`$0D`, `$0E`, `$0F`, `$1D`, `$1E`, `$1F`, `$2E`, `$2F`, `$3E`, `$3F`) are black and count once. | unverified; the owner also confirms whether "54 usable colours" means the 54 non-black entries (as listed) or 55 distinct values with black |

The profiles whose limits are a colour depth (`GameBoyColor`, `MasterSystem`, `MegaDrive`, `Snes`, `GameBoyAdvance`) bundle no palette: the colour set is the representable RGB grid of the depth. `qry:hw.profile_get` returns each bundled palette with its `provenance`.

Where this table names bundled data (`nes-2c02`), the data is a palette resource of the application whose bytes are pinned by hash in the profile; the values of colours of a console that has no single canonical palette are a choice of the bundled resource, changeable by a custom profile.

## 5. Commands

### cmd:hw.profile_create — Create a custom profile

- **Satisfies:** REQ-RAS-120
- **Payload:** `HwProfileCreate { project: Id<Project>, name: HwProfileName, rules: Vec<HwRule>, from: Option<HardwareProfileRef> }`; `from: Some` copies that profile's rules and `rules` is then ignored.
- **Result:** `HwProfileReceipt { profile: HwProfileId }`.
- **Errors:** err:project.not_found, err:hw.invalid_profile, err:hw.profile_limit, err:hw.profile_name_taken, err:hw.profile_not_found
- **Undo:** One entry.
- **Surfaces:** `ui:panel.hardware_profile` "New profile" and "Duplicate"; MCP `hw_profile_create`; CLI `eidovra hw profile create`.

### cmd:hw.profile_update — Edit a custom profile

- **Satisfies:** REQ-RAS-120
- **Payload:** `HwProfileUpdate { project: Id<Project>, profile: HwProfileId, name: Option<HwProfileName>, rules: Option<Vec<HwRule>> }`
- **Result:** `HwProfileReceipt`.
- **Errors:** err:project.not_found, err:hw.profile_not_found, err:hw.invalid_profile, err:hw.profile_name_taken
- **Undo:** One entry (field edits coalesce).
- **Surfaces:** `ui:panel.hardware_profile` rule editor; MCP `hw_profile_update`; CLI `eidovra hw profile update`.

### cmd:hw.profile_delete — Delete a custom profile

- **Satisfies:** REQ-RAS-120
- **Payload:** `HwProfileDelete { project: Id<Project>, profile: HwProfileId, replace_with: Option<HardwareProfileRef> }`
- **Result:** `HwProfileReceipt`.
- **Errors:** err:project.not_found, err:hw.profile_not_found, err:hw.profile_in_use
- **Undo:** One entry; references rewritten by `replace_with` are rewritten back.
- **Surfaces:** `ui:panel.hardware_profile` "Delete"; MCP `hw_profile_delete`; CLI `eidovra hw profile delete`.

### cmd:hw.apply — Make a sprite target a profile

- **Satisfies:** REQ-RAS-123
- **Payload:** `HwApply { document: Id<Document>, sprite: Id<Sprite>, profile: Option<HardwareProfileRef>, set_palette: bool, resize_canvas: bool }`; `set_palette` replaces the sprite palette by the profile's master palette (when it has one) through the index-preserving `cmd:palette.import` rules and requires an indexed sprite; `resize_canvas` applies the first `Exact` size of the profile's `Resolution` rule with `trim_outside: false`.
- **Result:** `HwApplyReceipt { profile: Option<HardwareProfileRef>, report: HwReport }`.
- **Errors:** err:sprite.not_found, err:hw.profile_not_found, err:hw.needs_indexed, err:hw.no_master_palette, err:hw.no_exact_resolution
- **Undo:** One entry.
- **Surfaces:** `ui:panel.hardware_profile` profile menu, `ui:menu.sprite.hardware_profile` (via the form, panel or submenu it opens); MCP `hw_apply`; CLI `eidovra hw apply`.

### cmd:hw.snap_colours — Snap palette colours to the profile

- **Satisfies:** REQ-RAS-123
- **Payload:** `HwSnapColours { document: Id<Document>, sprite: Id<Sprite>, entries: Option<Vec<PaletteIndex>> }`
- **Result:** `SnapReceipt { changed: Vec<PaletteIndex>, max_delta_e: u32 }`.
- **Errors:** err:sprite.not_found, err:hw.no_profile, err:hw.no_colour_rule, err:palette.index_out_of_range
- **Undo:** One entry (entries only; no pixel changes).
- **Surfaces:** `ui:panel.hardware_profile` "Snap palette"; MCP `hw_snap_colours`; CLI `eidovra hw snap`.

Rules: for a `ColourDepth` rule each channel moves to the nearest representable value (rounding the quantised value half to the lower), for a `MasterPalette` rule each entry becomes the nearest master colour by `delta2` (ties to the lowest master index); entries already representable are unchanged; no entry order changes.

## 6. Queries

### qry:hw.profile_list — List profiles

- **Satisfies:** REQ-RAS-120, REQ-RAS-121
- **Parameters:** `{ project: Id<Project> }`
- **Result:** `Vec<HwProfileSummary { reference: HardwareProfileRef, name: SmolStr, rule_count: u8 }>`: the built-in profiles in the order of `BuiltinProfile`, then the library by name and id.
- **Errors:** err:project.not_found

### qry:hw.profile_get — Read a profile

- **Satisfies:** REQ-RAS-120
- **Parameters:** `{ project: Id<Project>, profile: HardwareProfileRef }`
- **Result:** `HardwareProfile`, with `provenance: Vec<(SmolStr, SmolStr)>` for a built-in profile: one pair (palette id, `"unverified"` or `"verified"`) per bundled palette of §4.1 (empty for a custom profile and for a built-in with no bundled palette).
- **Errors:** err:project.not_found, err:hw.profile_not_found

### qry:hw.validate — Validate a sprite

- **Satisfies:** REQ-RAS-122
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, profile: Option<HardwareProfileRef>, frames: FrameSel }`; `None` uses `Sprite.hardware`.
- **Result:** `HwReport`.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:hw.no_profile, err:hw.profile_not_found

## 7. Requirements

### REQ-RAS-120 — The profile model and library
- **Statement:** A profile is a list of at most 32 `HwRule` values; custom profiles are created, edited and deleted as project data with unique names; profiles in use cannot be deleted without a replacement; rule fields are validated.
- **Priority:** must

#### AC-RAS-120.1 — Validation of profiles
- **Criterion:** For 500 random profiles, `cmd:hw.profile_create` accepts exactly those whose rules satisfy: bit counts 1 to 8, positive cell and tile sides, sub-palette `count * size` at most 256, non-empty `sizes`, at most 32 rules and master palettes of at most 4,096 colours; a refused profile leaves the library unchanged; deleting a profile that a sprite uses without `replace_with` is `err:hw.profile_in_use`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, ras.hw_profile_case,
        holds(hw.create_accepts(P) == hw.reference_valid(P)) & holds(hw.library_unchanged_when_refused(P)) & holds(hw.delete_in_use_code(P) == Err("hw.profile_in_use"))).
evidence := sampled(gen.HwProfileCase, 500).
```

### REQ-RAS-121 — The built-in profiles
- **Statement:** The 11 built-in profiles have exactly the rules of §4; they cannot be edited or deleted; copying one gives an editable custom profile.
- **Priority:** must

#### AC-RAS-121.1 — Built-ins equal the table
- **Criterion:** For each of the 11 `BuiltinProfile` values, `qry:hw.profile_get` returns the rule list of §4 (sizes, counts, limits and the 16 PICO-8 and 16 C64 colours byte for byte); `cmd:hw.profile_update` and `cmd:hw.profile_delete` on a built-in are refused with `err:hw.profile_builtin`; `cmd:hw.profile_create` with `from` copies the rules exactly.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, builtin_profile,
        holds(hw.profile_rules(B) == hw.table_rules(B)) & holds(hw.update_builtin_code(B) == Err("hw.profile_builtin")) & holds(hw.copy_rules_equal(B))).
evidence := exhaustive.
```

### REQ-RAS-122 — Validation
- **Statement:** `qry:hw.validate` evaluates each rule per §3 exactly, reports an exact violation total and at most 32 examples in the stated order per rule, reads the document without changing it, and gives equal reports for equal inputs.
- **Priority:** must

#### AC-RAS-122.1 — Reference validation
- **Criterion:** For 1,000 random sprites (sizes, modes, tilemaps, slices) and random profiles drawn from the built-ins and from random rule lists, each `HwRuleResult` equals an independent reference of §3 rules 1 to 9 (totals, examples and their order); `passed` equals the conjunction; the document hash is unchanged; two calls are equal.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.hw_validate_case,
        holds(hw.report(C) == hw.reference_report(C)) & holds(hw.document_hash_unchanged(C)) & holds(hw.report(C) == hw.report(C))).
evidence := sampled(gen.HwValidateCase, 1000).
```

#### AC-RAS-122.2 — Concrete console cases
- **Criterion:** A 256 by 240 Rgba sprite whose first 16 by 16 cell holds 4 distinct colours besides the frame's most used colour fails `Nes` with `CellTooManyColours { found: 4, max: 3 }`; a 160 by 144 sprite with 5 distinct shades fails `GameBoy` with `TooManyColours { found: 5, max: 4 }`; a ZX cell with the colours black, normal red and bright blue fails with `CellMixedBrightness` and `CellTooManyColours { found: 3, max: 2 }`; 9 sprite slices crossing one scanline fail the `Nes` per-scanline limit at that row; each of these reports passes when the violation is removed.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(hw.nes_cell_four_colours_detail() == CellTooManyColours(4, 3)) & holds(hw.gb_five_shades_detail() == TooManyColours(5, 4))
        & holds(hw.zx_mixed_cell_details() == [CellMixedBrightness(), CellTooManyColours(3, 2)]) & holds(hw.nes_nine_sprites_row_detail() == TooManySpritesOnScanline(hw.fixture_row(), 9, 8)) & holds(hw.fixed_reports_pass()).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

### REQ-RAS-123 — Applying a profile and snapping colours
- **Statement:** `cmd:hw.apply` stores the profile on the sprite and, when asked, installs the master palette and the exact resolution; `cmd:hw.snap_colours` makes the selected palette entries representable by the colour rules without changing any pixel or any index.
- **Priority:** must

#### AC-RAS-123.1 — Snap is representable and index-preserving
- **Criterion:** For 500 random palettes and colour rules, after `cmd:hw.snap_colours` every changed entry is representable (depth) or a master colour (the nearest by `delta2`, ties to the lowest master index), unchanged entries were already representable, the entry count and order are unchanged, every pixel buffer is bit-identical, and the second application changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.hw_snap_case,
        holds(hw.snapped_palette(C) == hw.reference_snapped_palette(C)) & holds(hw.pixels_unchanged(C)) & holds(hw.second_snap_changes(C) == [])).
evidence := sampled(gen.HwSnapCase, 500).
```

#### AC-RAS-123.2 — Apply
- **Criterion:** `cmd:hw.apply` with `set_palette` on an indexed sprite gives the master palette of the profile (index-preserving rules of `cmd:palette.import`), with `resize_canvas` a canvas of the first exact size and no pixel deleted outside it; on an Rgba sprite `set_palette` is `err:hw.needs_indexed`; a profile with no master palette is `err:hw.no_master_palette`; no refused call changes the document.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(hw.apply_sets_master_palette()) & holds(hw.apply_resize_keeps_outside_pixels()) & holds(hw.apply_rgba_code() == Err("hw.needs_indexed")) & holds(hw.apply_no_master_code() == Err("hw.no_master_palette")).
evidence := [concrete, concrete, concrete, concrete].
```

### REQ-RAS-124 — Integration
- **Statement:** A palette policy and an export profile can name a hardware profile; the compliance report of `qry:palette.compliance` includes the hardware report; the viewport overlay shows the violation rectangles of `qry:hw.validate`; none of these runs a second validation.
- **Priority:** must

#### AC-RAS-124.1 — One validation function
- **Criterion:** For 200 random sprites with `ComplianceRules.hardware` set, the hardware part of `qry:palette.compliance` equals `qry:hw.validate` of the same profile and scope, and the overlay rectangles of the viewport equal the `rect` fields of the examples.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ras.hw_validate_case,
        holds(hw.compliance_hardware_part(C) == hw.report(C)) & holds(hw.overlay_rects(C) == hw.example_rects(C))).
evidence := sampled(gen.HwValidateCase, 200).
```

### INV-RAS-120 — Validation is a pure function and never changes a sprite
- **Statement:** `qry:hw.validate` returns a value computed from the document and the profile and changes nothing.
- **Verification:** property

### INV-RAS-121 — A snapped palette is representable on the profile
- **Statement:** After `cmd:hw.snap_colours` every selected entry satisfies every `ColourDepth` and `MasterPalette` rule of the profile.
- **Verification:** property

## Tests

### TEST-RAS-120 — Profiles
- **Verifies:** AC-RAS-120.1, AC-RAS-121.1
- **Method:** property and exhaustive tests.

### TEST-RAS-122 — Validation
- **Verifies:** AC-RAS-122.1, AC-RAS-122.2, INV-RAS-120
- **Method:** property tests against an independent reference; unit tests of the console cases.

### TEST-RAS-123 — Apply and snap
- **Verifies:** AC-RAS-123.1, AC-RAS-123.2, INV-RAS-121
- **Method:** property and unit tests.

### TEST-RAS-124 — Integration
- **Verifies:** AC-RAS-124.1
- **Method:** property test.

## Terms

- **Hardware profile** (`term:hardware-profile`): A named list of resolution, colour, tile and sprite rules that a retro system imposes, checked by one generic validation function.

## Generated cases of the criteria

### type:RasHwProfileCase

- **Owner:** RAS

```rust
pub struct RasHwProfileCase { pub project: Id<Project>, pub rules: Vec<HwRule>, pub name: String }
```

### type:RasHwValidateCase

- **Owner:** RAS

```rust
pub struct RasHwValidateCase { pub sprite: Id<Sprite>, pub profile: HardwareProfileRef, pub frames: FrameSel }
```

### type:RasHwSnapCase

- **Owner:** RAS

```rust
pub struct RasHwSnapCase { pub sprite: Id<Sprite>, pub entries: Option<Vec<PaletteIndex>>, pub profile: HardwareProfileRef }
```
