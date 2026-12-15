# Canonical fixture: the ENV-owned values of the forest scene

Owner: ENV. Supplies the complete JSON values that `domain/examples.md` section 4.3 needs for the forest scene
`scn_0000000000000G00000000000J` in document `doc_FOREST` (DEF-ENV-R3-141). The ids are those of the authored id table of
`domain/examples.md` section 0.1 (replica 1). The fixture is a value, not a test: it is decoded by the ENV decoder and must
pass validation of `model-scene.md` §5 and `model-terrain-biome.md` §2 without any repair.

## 1. Encoding conventions used here

The JSON form is the one of `data-model/serialization.md` section 6 (binding), the same form as `domain/examples.md` section 4.2.

- Structs are JSON objects with the field names of their Rust definitions. `Option::None` is `null`.
- A unit enum variant is a string of its `snake_case` name (`"exact"`, `"m32"`, `"midground"`, `"surface"`). An enum variant with
  data is a one-key object with the `snake_case` variant name as key (`{"constant": {...}}`, `{"authored": {...}}`).
- An `OrdMap<K, V>` is an array of `{"key": K, "value": V}` in ascending key order; an empty map is `[]`.
- `Id<T>` values are their text form. `Seed` is an integer.
- `Vec2` and `Vec3` are arrays. `Aabb2` is `{"min": [x, z], "max": [x, z]}` in metres.
- Floating values are written with a decimal point. `π/2` is written `1.5707963267948966`, the nearest `f64`.

## 2. Scene-level ENV values

The scene's `extent` is `{"min": [-64.0, -64.0], "max": [64.0, 64.0]}` and its `seed` is `4242` (domain example §4.2).
The values below are the `Scene` fields that domain example §4.2 lists as ENV-owned.

| Field | JSON value |
|---|---|
| `climate` | `{"moisture": {"constant": {"value": 0.5}}, "temperature": {"constant": {"value": 0.5}}}` |
| `atmosphere` | `{"band_haze": [], "default_haze": null}` (no haze: `SceneAtmosphere` default of `cmd:scene.create`) |
| `layers` | `{"bands": [{"name": "ground", "role": "midground", "min": null, "max": null, "parallax": 1.0, "exported": true}]}` |
| `chunking` | `{"tile_m": "m32", "max_tiles": 65536}` (`DEFAULT_TILE_M` = 32, `MAX_TILES_PER_SCENE`, limits §4) |
| `lod` | `{"mode": "exact", "thresholds_px": [0.5, 4.0]}` (`DEFAULT_LOD_THRESHOLDS_PX`, limits §5) |

Checks against the limits: the extent side 128 m is in `[8, 4096]`; the `m32` tile gives `4 × 4 = 16` tiles, at most
`MAX_TILES_PER_SCENE`; the one band has no bounds, so the partition's ranges are contiguous and disjoint (depth-render
§1.2); the `exact` mode is the one canonical output uses.

The `Scene` value has no `lights` field (ADR-0717). Its `wind`, `biomes`, `scatter_rules` and `overrides` are empty, as in
domain example §4.2.

## 3. The terrain `ter_0000000000000G00000000000H`

The terrain is an authored heightfield: a flat 128 m square sampled at its four corners and centre, with cell size 64 m.
It covers the scene extent exactly.

```json
{
  "id": "ter_0000000000000G00000000000H",
  "name": "Clearing",
  "source": {
    "authored": {
      "grid": {
        "origin": [-64.0, -64.0],
        "cell_m": 64.0,
        "nx": 3,
        "nz": 3,
        "heights": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
      }
    }
  },
  "elevation": { "base_m": 0.0, "height_scale": 1.0 },
  "cliffs": { "slope_threshold_rad": 0.9, "cliff_layer": null },
  "layers": [
    {
      "material": "mat_0000000000000G00000000000P",
      "role": "surface",
      "min_m": 0.0,
      "max_m": 0.0,
      "max_slope_rad": 1.5707963267948966
    }
  ],
  "water_level_m": null
}
```

Checks: `nx · nz = 9` samples, which is `((128 / 64) + 1)²`; `heights` has `nx · nz` finite values with `|h| <= 4096`
(`TerrainHeightsLength` and `TerrainHeightOutOfRange` do not apply); `cell_m = 64.0` is within `[MIN_CELL_M, MAX_CELL_M]`
(0.25 to 64); the grid's footprint equals the extent, so `err:terrain.outside_extent` does not apply. Layer 0 is the base
layer: its role is `surface` and its range fields are ignored (`err:terrain.base_layer_invalid` does not apply). There is
no cliff layer (`cliff_layer` is `null`, so `err:terrain.cliff_layer_invalid` does not apply).

## 4. The material of layer 0

The base layer names `mat_0000000000000G00000000000P`, a material of the project library `Libraries::materials` of
`prj_GAME` (references row R29: project scope, `Reject` on deletion, kept on duplication). Its text id is the authored id
of counter 22 (`P` in the Crockford alphabet of `domain/examples.md` §0), which the fixture reserves for this material.
The value of `mat_0000000000000G00000000000P` is the fixture "ground material `mat_GROUND`" of `rendering/art-direction/fixtures.md`
(ART): the `Material` with name `ground`, family `earth`, ramp `earth-ochre`, pattern `null`, roughness `matte`,
emissive `null` and `dither_allowed: true`. This section adds no second value. Its row in the id table of
`domain/examples.md` section 0.1 is DOM's.

## 5. Reference rows used by these values

| Value | Row | Policy |
|---|---|---|
| `terrain.layers[0].material` | R29 | `Reject` on deletion of the material; kept on duplication |
| `scene.objects[0]` placements (domain §4.1) | R17, R27, R28 | as cited by `model-scene.md` §3 |
| `scene.overrides` (empty here) | R36 | none in this example |
