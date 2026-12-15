# Fixtures of the art direction

These are the complete `ArtDirection` values that the domain examples (`domain/examples.md`) and the rendering
examples cite by name (DEF-ART-R2-130). Every field of the struct of `model.md` is given, with its value, so that a
fixture can be checked field by field against `validate_art_direction`. Each fixture passes `validate_art_direction`
and the constraints of `constraints-metrics.md` are the preset thresholds of `preset.md`.

## Fixture: project art direction (initial preset)

The project value is `ArtDirection::preset(ArtDirPreset::Initial)` (`preset.md`, Construction). The values are these.

| `ArtDirection` field | Value | Source |
|---|---|---|
| `schema_version` | 1 | `preset.md`, Scalar values |
| `pixels_per_metre` | 16.0 | `preset.md`, Scalar values; ADR-0423 range |
| `projection` | `dimetric-2-1` | `preset.md`, Scalar values |
| `palette` | 50 entries in index order, alpha 255, the colours of `preset.md`, Palette | `preset.md`, Palette |
| `ramps` | ten ramps, each with `derivation: None`: `foliage-green` steps 0 to 4, `foliage-deep` 5 to 9, `wood-bark` 10 to 14, `stone-slate` 15 to 19, `earth-ochre` 20 to 24, `water-slate` 25 to 29, `haze-sky` 30 to 34, `fur-umber` 35 to 39, `fabric-madder` 40 to 44, `glow-ember` 45 to 49 (the `steps` are the indices `5r` to `5r + 4`) | `preset.md`, Palette |
| `family_ramps` | the twelve family defaults of `preset.md` (Foliage, Wood, Stone, Earth, Water, Fur, Scale, Skin, Fabric, Metal, Glow, Haze) | `preset.md`, Palette |
| `shading.ambient` | 0.25 (stored value; `AMBIENT_Q15` is `round_half_even(0.25 * 32768)` = 8192) | `preset.md` |
| `shading.thresholds` | `[41039, 52278, 61007]` (Q16) | `preset.md` |
| `shading.band_steps` | `[0, 2, 3, 4]` | `preset.md` |
| `light` | `LightConvention { to_light: (-0.5773502691896258, 0.5773502691896258, 0.5773502691896258), cast_shadow_zeroes_diffuse: true }` | `preset.md`, Scalar values; ADR-0417 |
| `dither` | `DitherPattern { kind: Bayer4, transition_width: 5243, allowed_families: [Foliage, Wood, Earth, Stone, Fur, Skin, Fabric, Scale], max_window_density: 0.5, anchor: SurfaceMetric }` | `preset.md` |
| `outline` | `OutlinePolicy { mode: Selective, interior: true, interior_depth_threshold_m: 0.25, colour: RampStep { offset: 0 }, excluded_families: [Glow] }` | `preset.md` |
| `atmosphere` | `AtmosphericPerspective { near_m: 6.0, far_m: 90.0, levels: 3, haze_ramp: haze-sky }` | `preset.md` |
| `detail` | `DetailDensity { per_m2_base: 6.0, falloff_m: 40.0, min_feature_px: 2 }` | `preset.md` |
| `scale` | `CharacterScale { reference_height_m: 1.6, min_environment_ratio: 8.0 }` | `preset.md` |
| `pattern_tunes` | empty map (`pattern-tunes.md`) | `pattern-tunes.md` |
| `constraints` | `VisualConstraints` with `max_colours_per_asset` 32, `min_feature_area_px` 3, `max_small_feature_fraction` 0.0, `max_orphan_fraction` 0.002, `min_outline_continuity` 0.98, `max_banding_fraction` 0.005, `max_global_dither_fraction` 0.25, `min_readability_half` 0.80, `min_readability_quarter` 0.60, `min_character_px` 16, `min_pattern_period_px` 2.0 | `preset.md`, Constraint thresholds |

The project library of this fixture holds no pattern (`preset.md`, Example patterns). The four example patterns of
`preset.md` are added by `cmd:material.pattern_create`, each with the `circumferential_period_m` stated there.

## Fixture: document override `doc_TREES`

The override of the document `doc_TREES` is `Document::art_direction = Some(...)` with a complete value. Every field
equals the project fixture above, except these two fields (`pattern_tunes` stays empty):

| `ArtDirection` field | Value in `doc_TREES` |
|---|---|
| `pixels_per_metre` | 32.0 (valid in [1.0, 256.0]) |
| `light` | `LightConvention { to_light: (0.0, 0.8, 0.6), cast_shadow_zeroes_diffuse: true }`; the vector has unit length within 1e-9 and `y > 0` |

The density 32.0 keeps every example pattern valid, because `256 * 32 * circumferential_period_m` stays a whole number and
every `t` length still divides it: `bark-streaks` and `foliage-clusters` give `K` = 6554 with the cell `Q(0.8)` = 6554,
`stone-speckle` gives `K` = 2458 with the cell `Q(0.3)` = 2458, and `scale-rows` gives `K` = 4096 with the row
`Q(0.25)` = 2048 and `K / 2048` even. The override is therefore accepted by `pattern_admitted` for every library
pattern (AC-ART-016.4). The `t` lengths of `materials-patterns.md` are the values of `Lattice conversion`.

## Fixture: ground material `mat_GROUND`

The forest terrain of `domain/examples.md` section 4.2 and `environments/canonical-fixture.md` section 4 names the material
`mat_0000000000000G00000000000P` (counter 22, `P`) as the base material of layer 0 (DEF-ART-R4-331). It is an entry of the
project library `Libraries::materials` of `prj_GAME`, keyed by its id. Its value is the `Material` of `materials-patterns.md`
in the JSON form of `data-model/serialization.md` section 6:

```json
{
  "id": "mat_0000000000000G00000000000P",
  "name": "ground",
  "family": "earth",
  "ramp": "earth-ochre",
  "pattern": null,
  "roughness": "matte",
  "emissive": null,
  "dither_allowed": true
}
```

The value is valid against the project art direction fixture above. The name `ground` matches `[a-z0-9][a-z0-9_-]{0,63}` and is
unique in a library that holds only this entry. The ramp `earth-ochre` exists in `ramps` (steps 20 to 24) and is the family default
of `Earth` in `family_ramps`, so `err:artdir.ramp_not_found` does not apply (AC-ART-018.1). The pattern is `null`, so no pattern
library entry is needed and the project library of the fixture stays without patterns. The emissive rule is `null`, so INV-ART-006
holds. `Earth` is in `allowed_families` of the dither policy, so `dither_allowed: true` has effect. `flat_colour` of this material
is the palette entry of `steps[band_steps[1]]` of `earth-ochre`, that is palette index 22, because `band_steps[1]` is 2 and
the middle band of four is band 1 (AC-ART-032.2). The scene object that places the terrain is `scn_FOREST` of the domain example.

The library entry is created by `cmd:material.create` with the `MaterialSpec` that holds the same fields without `id`
(the transition allocates the id, contracts section 6.2). `domain/examples.md` section 0.1 and the canonical fixture cite this
fixture by the name "ground material `mat_GROUND`" and define no second value.

## Fixture: `dither-window-only` (per-window dither condition)

This fixture is a `CheckContext` and a `ShadeBuffer` for `check_constraints` (`constraints-metrics.md`), built by hand. It
fails exactly one condition: the per-window bound of dither-density. The buffer is 32 by 8 pixels, so it holds four 8 by 8
windows, and every pixel is covered. All 256 pixels have `input.material` `mat_GROUND`, `input.asset` `None`, and
`output.index` 1. The outline mode of the context is `Off`, so outline-continuity passes by definition. `character_assets`
and `landmark_assets` are empty, so character-to-landmark is vacuous. `palette_len` is 50.

The dithered pixels are the 32 pixels of rows `y` 0 to 3 with `x` 0 to 7, and the pixel `(0, 4)`. That is 33 dithered
pixels, all in window `(0, 0)`. The context has `dither_max_window_density` 0.5, so the per-window bound is
`floor(0.5 * 64)` = 32.

| Measure | Value | Result |
|---|---|---|
| per-window dither (window `(0, 0)`) | `d_w` = 33 > 32 | fails |
| global dither `G` | 33 / 256 = 0.1289 <= 0.25 | passes |
| all other measures and both request checks | as the hand count of `TEST-ART-017` | pass |

The report has `dither-density` with `pass` false and `measured` 0.1289, and `all_pass` false. Every other result passes.
The fixture is the per-window test of `TEST-ART-017`.

## Use by name

A domain or rendering example that needs the art direction of a project cites the fixture "project art direction
(initial preset)". An example that needs the art direction of the document `doc_TREES` cites the fixture "document
override `doc_TREES`". Neither fixture is a second definition: each is the value that `ArtDirPreset::Initial` and the
override rule of `model.md` produce.

## Acceptance criteria

`requirements-model.md` (REQ-ART-002 to REQ-ART-008) and `testing.md` (TEST-ART-005) check both fixtures. A change to
either fixture is a change to the preset or to `doc_TREES`, and it is made in this file and in `preset.md` together.
