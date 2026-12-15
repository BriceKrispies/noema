# Initial art direction preset

`ArtDirPreset::Initial` is the art direction the project starts with and the target of
`cmd:artdir.apply_preset`. It is the textual interpretation of the brief's visual target (ADR-0014):
detailed natural environments, patterned creatures, small characters relative to environment scale,
layered vegetation, muted natural palettes and deliberate dithering. Every value below is a number
or a palette colour; nothing here is a style note.

The preset is a starting point. Its values are project data after `apply_preset`, and a project may
change any of them. The architecture is not restricted to this style (brief section 7).

## Palette

The palette has 50 entries. Each ramp occupies five consecutive indices. Ramp `r` (0-based, in the
table order below) occupies indices `5r` to `5r + 4`, darkest first. Colours are sRGB hex values
(RAS `Rgba8`, alpha 255).

| r | Ramp id | Family default | Index 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|---|---|
| 0 | `foliage-green` | Foliage | `#1E2A1A` | `#34462A` | `#51663A` | `#7A8B52` | `#AEB684` |
| 1 | `foliage-deep` | (none; explicit use) | `#14211E` | `#22352F` | `#35504A` | `#557A6E` | `#8DB0A0` |
| 2 | `wood-bark` | Wood | `#2A1F17` | `#45321F` | `#624B30` | `#866A45` | `#B09470` |
| 3 | `stone-slate` | Stone, Metal | `#232326` | `#3A3A3D` | `#55555A` | `#76757A` | `#A3A09A` |
| 4 | `earth-ochre` | Earth, Scale | `#3A2A1B` | `#5B4129` | `#7D5D3A` | `#A3805A` | `#CDAE85` |
| 5 | `water-slate` | Water | `#15262E` | `#1F3A45` | `#2F5462` | `#4F7A85` | `#86A9AE` |
| 6 | `haze-sky` | Haze | `#3E4C52` | `#5A6B70` | `#7C8C8C` | `#A2AFA8` | `#C8CFC4` |
| 7 | `fur-umber` | Fur, Skin | `#1F1713` | `#3B2C23` | `#5E4636` | `#846650` | `#B08F74` |
| 8 | `fabric-madder` | Fabric | `#2C1A1A` | `#4A2A27` | `#6E3F38` | `#986054` | `#C4907E` |
| 9 | `glow-ember` | Glow | `#3A1A08` | `#6E3210` | `#A65A1C` | `#D48A3A` | `#F2C77C` |

Palette index of step `k` of ramp `r` is `5r + k`. The palette entries are, in index order, the 50
colours of the table read left to right, row by row. The palette has no transparent entry; the
transparent colour is a RAS concept outside the palette.

Every step of every ramp must have strictly increasing OKLab lightness (`INV-ART-002`). The
preset's ramps are authored to satisfy it; `TEST-ART-005` checks it on the preset's palette.

Family defaults (`family_ramps`, the only record of family defaults; a ramp has no family field): Foliage `foliage-green`, Wood `wood-bark`, Stone `stone-slate`,
Earth `earth-ochre`, Water `water-slate`, Fur `fur-umber`, Scale `earth-ochre`, Skin `fur-umber`,
Fabric `fabric-madder`, Metal `stone-slate`, Glow `glow-ember`, Haze `haze-sky`.

## Scalar values

| Field | Value |
|---|---|
| `schema_version` | 1 |
| `pixels_per_metre` | 16.0 |
| `projection` | `dimetric-2-1` |
| `shading.ambient` | 0.25 |
| `shading.thresholds` (Q16 of the encoded shading value `e`, ADR-0424, ADR-0426) | [41039, 52278, 61007] (the roundings of 0.6262, 0.7977, 0.9309) |
| `shading.band_steps` | [0, 2, 3, 4] (four bands) |
| `light.to_light` | (-0.5773502691896258, 0.5773502691896258, 0.5773502691896258) |
| `light.cast_shadow_zeroes_diffuse` | true |
| `dither.kind` | `Bayer4` |
| `dither.transition_width` (Q16) | 5243 (the rounding of 0.08 times 65536) |
| `dither.allowed_families` | Foliage, Wood, Earth, Stone, Fur, Skin, Fabric, Scale |
| `dither.max_window_density` | 0.5 |
| `dither.anchor` | `SurfaceMetric` |
| `outline.mode` | `Selective` |
| `outline.interior` | true |
| `outline.interior_depth_threshold_m` | 0.25 |
| `outline.colour` | `RampStep { offset: 0 }` |
| `outline.excluded_families` | [Glow] |
| `atmosphere.near_m` | 6.0 (1536 in 1/256 metre) |
| `atmosphere.far_m` | 90.0 (23040 in 1/256 metre) |
| `atmosphere.levels` | 3 |
| `atmosphere.haze_ramp` | `haze-sky` |
| `detail.per_m2_base` | 6.0 |
| `detail.falloff_m` | 40.0 |
| `detail.min_feature_px` | 2 |
| `scale.reference_height_m` | 1.6 |
| `scale.min_environment_ratio` | 8.0 |

The shading thresholds are separated by 11239 and 8729 in Q16 (0.1715 and 0.1332), both larger than
`transition_width` 5243, so the dither windows do not overlap (`INV-ART-004`). The thresholds are in Q16 units
of the encoded shading value `e` (ADR-0424, ADR-0426); band 0 holds every face with `e < 41039`, which contains the ambient-only faces
(`e` of ambient alone is `srgb_encode(0.25)`, about 0.537).

Light direction: the vector is `(-1, 1, 1)/sqrt(3)`, from the upper left and the viewer's side.

### Constraint thresholds

| Field | Value |
|---|---|
| `max_colours_per_asset` | 32 |
| `min_feature_area_px` | 3 |
| `max_small_feature_fraction` | 0.0 |
| `max_orphan_fraction` | 0.002 |
| `min_outline_continuity` | 0.98 |
| `max_banding_fraction` | 0.005 |
| `max_global_dither_fraction` | 0.25 |
| `min_readability_half` | 0.80 |
| `min_readability_quarter` | 0.60 |
| `min_character_px` | 16 |
| `min_pattern_period_px` | 2.0 |

## Derived sizes at the preset

- At `pixels_per_metre = 16`, a reference character of 1.6 m is 25.6 output pixels tall at zoom 1
  (`min_character_px` 16 is met).
- A landmark tree of at least 12.8 m (`8 * 1.6`) is at least 204.8 pixels tall at zoom 1.
- The smallest pattern period allowed is `2 / 16 = 0.125 m`.
- Detail: at 0 m view distance, 6 features per square metre; at 40 m, 3 per square metre; at 80 m,
  1.5 per square metre (`REQ-ART-014`).

## Example patterns

The preset supplies no pattern in the project library. These four specifications are the reference
fixtures used by `TEST-ART-015`; a project copies them through `cmd:material.pattern_create`.

| Name | seed_key | Polarity | Kind |
|---|---|---|---|
| `bark-streaks` | `preset.bark` | Dark | `Bark { streak_period_m: 0.2, threshold: 0.62 }` |
| `scale-rows` | `preset.scales` | Dark | `Scales { row_height_m: 0.25, cell_width_m: 0.25, edge_m: 0.04 }` |
| `foliage-clusters` | `preset.foliage` | Light | `FoliageClusters { cell_m: 0.8, probability: 0.45, radius_fraction: 0.4 }` |
| `stone-speckle` | `preset.stone` | Light | `Spots { cell_m: 0.3, radius_min_m: 0.03, radius_max_m: 0.1, probability: 0.3 }` |

Each fixture also carries a `circumferential_period_m` that satisfies the rule of `materials-patterns.md` at the
preset density (`K = 256 * 16 * period`, an integer, with every `t` length dividing it): `bark-streaks` 3277/4096 m
(`K` = 3277, the `t` cell `Q(0.8)` = 3277), `scale-rows` 0.5 m (`K` = 2048, the row height `Q(0.25)` = 1024 with
`K / 1024` even), `foliage-clusters` 3277/4096 m (`K` = 3277, the cell `Q(0.8)` = 3277) and `stone-speckle` 1229/4096 m
(`K` = 1229, the cell `Q(0.3)` = 1229).

The patterned-creature fixture material is `creature-hide`: family Fur, ramp `fur-umber`, pattern
`scale-rows`, roughness Matte, no emissive rule, `dither_allowed = true`.

## Preset numbers that are checked, not tuned

The preset's values are fixed by the constraint thresholds above. A project that changes a preset
value must still satisfy `constraints-metrics.md`; the thresholds do not move with the preset.

## Brief section 7 visual properties

Each visual property that brief section 7 names (`spec/requirements/source-brief.md`, section 7, the visual target
of ADR-0014) is expressed by the measurable preset fields and ramp ids of this table (AC-PRD-029.2). Every field
named here is in a table above, with the value stated there. Ramp indices are the ones of the palette table.

| Brief property | Preset fields and ramp ids that express it | Stated values |
|---|---|---|
| Detailed natural environments | `detail.per_m2_base`, `detail.falloff_m`, `detail.min_feature_px`, `max_small_feature_fraction`, `min_feature_area_px`; ramps `foliage-green` (indices 0 to 4), `wood-bark` (10 to 14), `stone-slate` (15 to 19) and `earth-ochre` (20 to 24) | 6.0; 40.0; 2; 0.0; 3; the ramp steps of the palette table |
| Patterned creatures | `dither.allowed_families` (contains Fur and Skin); `min_pattern_period_px`; the `Example patterns` row `scale-rows` (`Scales`, `row_height_m` 0.25) used by the `creature-hide` fixture, whose ramp is `fur-umber` (indices 35 to 39) | Fur, Skin; 2.0; 0.25 m |
| Small characters relative to environment scale | `scale.reference_height_m`, `scale.min_environment_ratio`, `min_character_px` | 1.6; 8.0; 16 |
| Layered vegetation | `atmosphere.near_m`, `atmosphere.far_m`, `atmosphere.levels`, `atmosphere.haze_ramp`; ramps `foliage-green` (indices 0 to 4) and `foliage-deep` (indices 5 to 9); the `Example patterns` row `foliage-clusters` (`cell_m` 0.8, `probability` 0.45) | 6.0; 90.0; 3; `haze-sky`; the ramp steps of the palette table; 0.8; 0.45 |
| Muted natural palettes | the palette of 50 entries; the family defaults of `family_ramps`; `outline.excluded_families` (families that get no outline; Glow, whose ramp `glow-ember` is at indices 45 to 49); `max_colours_per_asset` | 50 entries; the ramp steps of the palette table; [Glow]; 32 |
| Deliberate dithering | `dither.kind`, `dither.transition_width`, `dither.allowed_families`, `dither.max_window_density`, `dither.anchor`, `max_global_dither_fraction` | Bayer4; 5243; Foliage, Wood, Earth, Stone, Fur, Skin, Fabric, Scale; 0.5; SurfaceMetric; 0.25 |

## Construction

`ArtDirection::preset(ArtDirPreset::Initial)` builds the value from the tables above. The palette is
the 50 colours in index order; the ramps reference the indices stated; every other field takes the
value in the scalar tables. The function is pure and returns a value that passes
`validate_art_direction`. `TEST-ART-005` checks the palette and the ramp indices against the table.

The block below states `ArtDirection::preset(ArtDirPreset::Initial)` (WG-6781). It reads the tables above and nothing else: the palette
entries are the hex values of the palette table in index order with alpha 255 and no name; the ramp `r` steps are the indices `5r` to `5r + 4`;
`pixels_per_metre` and the scalar tables give the rest. Each `ArtDirection` field is written in the field order of the struct (`model.md`).

```noema art_direction.initial
def art_preset.ramp_steps :: int -> array(palette_index).
art_preset.ramp_steps(R) := array.tabulate(5, K, PaletteIndex(5 * R + K)).

def art_preset.add_ramp :: map(ramp_id, color_ramp) -> str -> int -> map(ramp_id, color_ramp).
art_preset.add_ramp(M, Name, R) := map.insert(M, RampId(Name), ColorRamp(art_preset.ramp_steps(R), None())).

def art_preset.add_family :: map(material_family, ramp_id) -> material_family -> str -> map(material_family, ramp_id).
art_preset.add_family(M, Family, Name) := map.insert(M, Family, RampId(Name)).

def art_preset.palette :: palette.
art_preset.palette := Palette([
        PaletteEntry(Rgba8(0x1E, 0x2A, 0x1A, 255), None()), PaletteEntry(Rgba8(0x34, 0x46, 0x2A, 255), None()), PaletteEntry(Rgba8(0x51, 0x66, 0x3A, 255), None()), PaletteEntry(Rgba8(0x7A, 0x8B, 0x52, 255), None()), PaletteEntry(Rgba8(0xAE, 0xB6, 0x84, 255), None()),
        PaletteEntry(Rgba8(0x14, 0x21, 0x1E, 255), None()), PaletteEntry(Rgba8(0x22, 0x35, 0x2F, 255), None()), PaletteEntry(Rgba8(0x35, 0x50, 0x4A, 255), None()), PaletteEntry(Rgba8(0x55, 0x7A, 0x6E, 255), None()), PaletteEntry(Rgba8(0x8D, 0xB0, 0xA0, 255), None()),
        PaletteEntry(Rgba8(0x2A, 0x1F, 0x17, 255), None()), PaletteEntry(Rgba8(0x45, 0x32, 0x1F, 255), None()), PaletteEntry(Rgba8(0x62, 0x4B, 0x30, 255), None()), PaletteEntry(Rgba8(0x86, 0x6A, 0x45, 255), None()), PaletteEntry(Rgba8(0xB0, 0x94, 0x70, 255), None()),
        PaletteEntry(Rgba8(0x23, 0x23, 0x26, 255), None()), PaletteEntry(Rgba8(0x3A, 0x3A, 0x3D, 255), None()), PaletteEntry(Rgba8(0x55, 0x55, 0x5A, 255), None()), PaletteEntry(Rgba8(0x76, 0x75, 0x7A, 255), None()), PaletteEntry(Rgba8(0xA3, 0xA0, 0x9A, 255), None()),
        PaletteEntry(Rgba8(0x3A, 0x2A, 0x1B, 255), None()), PaletteEntry(Rgba8(0x5B, 0x41, 0x29, 255), None()), PaletteEntry(Rgba8(0x7D, 0x5D, 0x3A, 255), None()), PaletteEntry(Rgba8(0xA3, 0x80, 0x5A, 255), None()), PaletteEntry(Rgba8(0xCD, 0xAE, 0x85, 255), None()),
        PaletteEntry(Rgba8(0x15, 0x26, 0x2E, 255), None()), PaletteEntry(Rgba8(0x1F, 0x3A, 0x45, 255), None()), PaletteEntry(Rgba8(0x2F, 0x54, 0x62, 255), None()), PaletteEntry(Rgba8(0x4F, 0x7A, 0x85, 255), None()), PaletteEntry(Rgba8(0x86, 0xA9, 0xAE, 255), None()),
        PaletteEntry(Rgba8(0x3E, 0x4C, 0x52, 255), None()), PaletteEntry(Rgba8(0x5A, 0x6B, 0x70, 255), None()), PaletteEntry(Rgba8(0x7C, 0x8C, 0x8C, 255), None()), PaletteEntry(Rgba8(0xA2, 0xAF, 0xA8, 255), None()), PaletteEntry(Rgba8(0xC8, 0xCF, 0xC4, 255), None()),
        PaletteEntry(Rgba8(0x1F, 0x17, 0x13, 255), None()), PaletteEntry(Rgba8(0x3B, 0x2C, 0x23, 255), None()), PaletteEntry(Rgba8(0x5E, 0x46, 0x36, 255), None()), PaletteEntry(Rgba8(0x84, 0x66, 0x50, 255), None()), PaletteEntry(Rgba8(0xB0, 0x8F, 0x74, 255), None()),
        PaletteEntry(Rgba8(0x2C, 0x1A, 0x1A, 255), None()), PaletteEntry(Rgba8(0x4A, 0x2A, 0x27, 255), None()), PaletteEntry(Rgba8(0x6E, 0x3F, 0x38, 255), None()), PaletteEntry(Rgba8(0x98, 0x60, 0x54, 255), None()), PaletteEntry(Rgba8(0xC4, 0x90, 0x7E, 255), None()),
        PaletteEntry(Rgba8(0x3A, 0x1A, 0x08, 255), None()), PaletteEntry(Rgba8(0x6E, 0x32, 0x10, 255), None()), PaletteEntry(Rgba8(0xA6, 0x5A, 0x1C, 255), None()), PaletteEntry(Rgba8(0xD4, 0x8A, 0x3A, 255), None()), PaletteEntry(Rgba8(0xF2, 0xC7, 0x7C, 255), None()) ]).

def art_preset.ramps :: map(ramp_id, color_ramp).
art_preset.ramps := art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(art_preset.add_ramp(map.empty(), "foliage-green", 0), "foliage-deep", 1), "wood-bark", 2), "stone-slate", 3), "earth-ochre", 4), "water-slate", 5), "haze-sky", 6), "fur-umber", 7), "fabric-madder", 8), "glow-ember", 9).

def art_preset.family_ramps :: map(material_family, ramp_id).
art_preset.family_ramps := art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(art_preset.add_family(map.empty(), Foliage(), "foliage-green"), Wood(), "wood-bark"), Stone(), "stone-slate"), Earth(), "earth-ochre"), Water(), "water-slate"), Fur(), "fur-umber"), Scale(), "earth-ochre"), Skin(), "fur-umber"), Fabric(), "fabric-madder"), Metal(), "stone-slate"), Glow(), "glow-ember"), Haze(), "haze-sky").

def art_direction.initial :: art_direction.
art_direction.initial :=
    ArtDirection(object.current_schema, 16.0, ProjectionPresetKey("dimetric-2-1"),
        art_preset.palette, art_preset.ramps, art_preset.family_ramps,
        ShadingBands(0.25, [41039, 52278, 61007], [0, 2, 3, 4]),
        LightConvention(Vec3(-0.5773502691896258, 0.5773502691896258, 0.5773502691896258), true),
        DitherPattern(Bayer4(), 5243, [Foliage(), Wood(), Stone(), Earth(), Fur(), Scale(), Skin(), Fabric()], 0.5, SurfaceMetric()),
        OutlinePolicy(Selective(), true, 0.25, RampStep(0), [Glow()]),
        AtmosphericPerspective(6.0, 90.0, 3, RampId("haze-sky")),
        DetailDensity(6.0, 40.0, 2),
        CharacterScale(1.6, 8.0),
        map.empty(),
        VisualConstraints(32, 3, 0.0, 0.002, 0.98, 0.005, 0.25, 0.80, 0.60, 16, 2.0)).
```

## Derivation

The preset ramps are authored as explicit steps; their `derivation` fields are `None`. They are not
generated by `derive_ramp`. The derivation rule (`REQ-ART-006`) is available for new ramps only.

## References

- Brief section 7 and section 9 (art direction, changes): `spec/requirements/source-brief.md`
- ADR-0014 (textual target, no reference images): `spec/decisions/ADR-0014.md`
- ADR-0400 (palette indirection): `spec/decisions/ADR-0400.md`
