# Reference scenarios: SCN-03 Environment synthesis (requirements, tests and traceability)

Continues `SCN-03-environment-synthesis.md` and `SCN-03-environment-synthesis-2.md`. The identifiers, the preconditions and steps 1 to 42 are defined there and apply here unchanged.

## Requirements

Each requirement states an end-to-end obligation of the scenario. The acceptance criteria give the concrete values; the goldens are named by file in `crates/eidovra-conformance/goldens/` and their expected hashes are the entries of `crates/eidovra-conformance/goldens/manifest.bin` for those names (VER). The scenario's scene is the one of the preconditions; `H1` and `H2` are the request hashes of steps 31 and 36.

### REQ-SCN-300 — Starting state and terrain water level

- **Statement:** The fixture scene and its terrain are read back exactly, and the water level set in step 1 is the terrain datum used by the water body of step 12.
- **Priority:** must

#### AC-SCN-300.1 — Water level readback

- **Criterion:** After step 1, the stored `Terrain.water_level_m` equals `0.0` and `qry:terrain.sample` at `(0.0, 0.0)` returns `0.0`, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 0)].
do := [step_call("SCN-03", 1, 1), qry:scene.get("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), qry:terrain.sample("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "ter_0000000000000G00000000000H", 0.0, 0.0)].
expect := [water_level_m(env.the_terrain(result(2))) == Some(0.0), height(result(3)) == Some(0.0)].
```

#### AC-SCN-300.2 — Biome covers the flat ground

- **Criterion:** After step 2 and before step 20, `qry:biome.evaluate` returns `bio_01HZY3A4J1G3SZ6WX9AN5BV8PH` at each of the 25 points `{-32, -16, 0, 16, 32}` by `{-32, -16, 0, 16, 32}` metres, because the ground is at `0.0` m with slope `0.0` rad.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 0)].
do := [run_steps("SCN-03", 1, 2),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 32.0),
    run_steps("SCN-03", 3, 19),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -32.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", -16.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 0.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 16.0, 32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, -32.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, -16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 0.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 16.0),
    qry:biome.evaluate("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", 32.0, 32.0)].
expect := [biome(result(2)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(2)) == 0.0 and slope_rad(result(2)) == 0.0,
    biome(result(3)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(3)) == 0.0 and slope_rad(result(3)) == 0.0,
    biome(result(4)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(4)) == 0.0 and slope_rad(result(4)) == 0.0,
    biome(result(5)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(5)) == 0.0 and slope_rad(result(5)) == 0.0,
    biome(result(6)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(6)) == 0.0 and slope_rad(result(6)) == 0.0,
    biome(result(7)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(7)) == 0.0 and slope_rad(result(7)) == 0.0,
    biome(result(8)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(8)) == 0.0 and slope_rad(result(8)) == 0.0,
    biome(result(9)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(9)) == 0.0 and slope_rad(result(9)) == 0.0,
    biome(result(10)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(10)) == 0.0 and slope_rad(result(10)) == 0.0,
    biome(result(11)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(11)) == 0.0 and slope_rad(result(11)) == 0.0,
    biome(result(12)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(12)) == 0.0 and slope_rad(result(12)) == 0.0,
    biome(result(13)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(13)) == 0.0 and slope_rad(result(13)) == 0.0,
    biome(result(14)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(14)) == 0.0 and slope_rad(result(14)) == 0.0,
    biome(result(15)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(15)) == 0.0 and slope_rad(result(15)) == 0.0,
    biome(result(16)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(16)) == 0.0 and slope_rad(result(16)) == 0.0,
    biome(result(17)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(17)) == 0.0 and slope_rad(result(17)) == 0.0,
    biome(result(18)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(18)) == 0.0 and slope_rad(result(18)) == 0.0,
    biome(result(19)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(19)) == 0.0 and slope_rad(result(19)) == 0.0,
    biome(result(20)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(20)) == 0.0 and slope_rad(result(20)) == 0.0,
    biome(result(21)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(21)) == 0.0 and slope_rad(result(21)) == 0.0,
    biome(result(22)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(22)) == 0.0 and slope_rad(result(22)) == 0.0,
    biome(result(23)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(23)) == 0.0 and slope_rad(result(23)) == 0.0,
    biome(result(24)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(24)) == 0.0 and slope_rad(result(24)) == 0.0,
    biome(result(25)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(25)) == 0.0 and slope_rad(result(25)) == 0.0,
    biome(result(26)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(26)) == 0.0 and slope_rad(result(26)) == 0.0,
    biome(result(28)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(28)) == 0.0 and slope_rad(result(28)) == 0.0,
    biome(result(29)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(29)) == 0.0 and slope_rad(result(29)) == 0.0,
    biome(result(30)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(30)) == 0.0 and slope_rad(result(30)) == 0.0,
    biome(result(31)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(31)) == 0.0 and slope_rad(result(31)) == 0.0,
    biome(result(32)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(32)) == 0.0 and slope_rad(result(32)) == 0.0,
    biome(result(33)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(33)) == 0.0 and slope_rad(result(33)) == 0.0,
    biome(result(34)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(34)) == 0.0 and slope_rad(result(34)) == 0.0,
    biome(result(35)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(35)) == 0.0 and slope_rad(result(35)) == 0.0,
    biome(result(36)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(36)) == 0.0 and slope_rad(result(36)) == 0.0,
    biome(result(37)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(37)) == 0.0 and slope_rad(result(37)) == 0.0,
    biome(result(38)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(38)) == 0.0 and slope_rad(result(38)) == 0.0,
    biome(result(39)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(39)) == 0.0 and slope_rad(result(39)) == 0.0,
    biome(result(40)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(40)) == 0.0 and slope_rad(result(40)) == 0.0,
    biome(result(41)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(41)) == 0.0 and slope_rad(result(41)) == 0.0,
    biome(result(42)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(42)) == 0.0 and slope_rad(result(42)) == 0.0,
    biome(result(43)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(43)) == 0.0 and slope_rad(result(43)) == 0.0,
    biome(result(44)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(44)) == 0.0 and slope_rad(result(44)) == 0.0,
    biome(result(45)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(45)) == 0.0 and slope_rad(result(45)) == 0.0,
    biome(result(46)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(46)) == 0.0 and slope_rad(result(46)) == 0.0,
    biome(result(47)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(47)) == 0.0 and slope_rad(result(47)) == 0.0,
    biome(result(48)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(48)) == 0.0 and slope_rad(result(48)) == 0.0,
    biome(result(49)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(49)) == 0.0 and slope_rad(result(49)) == 0.0,
    biome(result(50)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(50)) == 0.0 and slope_rad(result(50)) == 0.0,
    biome(result(51)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(51)) == 0.0 and slope_rad(result(51)) == 0.0,
    biome(result(52)) == Some("bio_01HZY3A4J1G3SZ6WX9AN5BV8PH") and elevation_m(result(52)) == 0.0 and slope_rad(result(52)) == 0.0].
```

### REQ-SCN-301 — Generated instances are deterministic and seed-local

- **Statement:** Every instance of steps 3 to 9 evaluates to the same output bytes for the same inputs, and a seed change moves only the instance that changed.
- **Priority:** must

#### AC-SCN-301.1 — Output bytes repeat

- **Criterion:** Each of the eight instances `gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT`, `gin_01HZY3AEW2T4CK7GH1KY6ME9AV`, `gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV`, `gin_01HZY3AGY4W6EM9JK3NA8PG2CW`, `gin_01HZY3AHZ5X7FN1KM4PB9QH3DX`, `gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY`, `gin_01HZY3AK27Z9HQ3NP6RD2SK5FZ` and `gin_01HZY3AM38A1JR4PQ7SE3TM6GA`, evaluated twice from the same inputs in fresh sessions, yields equal output content hashes in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 2)].
do := [fresh_session([cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AEW2T4CK7GH1KY6ME9AV"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AGY4W6EM9JK3NA8PG2CW"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AHZ5X7FN1KM4PB9QH3DX"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AK27Z9HQ3NP6RD2SK5FZ"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AM38A1JR4PQ7SE3TM6GA")]),
    fresh_session([cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AEW2T4CK7GH1KY6ME9AV"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AGY4W6EM9JK3NA8PG2CW"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AHZ5X7FN1KM4PB9QH3DX"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AK27Z9HQ3NP6RD2SK5FZ"), cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AM38A1JR4PQ7SE3TM6GA")])].
expect := [at(1, output_hash("gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT")) == at(2, output_hash("gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT")),
    at(1, output_hash("gin_01HZY3AEW2T4CK7GH1KY6ME9AV")) == at(2, output_hash("gin_01HZY3AEW2T4CK7GH1KY6ME9AV")),
    at(1, output_hash("gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV")) == at(2, output_hash("gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV")),
    at(1, output_hash("gin_01HZY3AGY4W6EM9JK3NA8PG2CW")) == at(2, output_hash("gin_01HZY3AGY4W6EM9JK3NA8PG2CW")),
    at(1, output_hash("gin_01HZY3AHZ5X7FN1KM4PB9QH3DX")) == at(2, output_hash("gin_01HZY3AHZ5X7FN1KM4PB9QH3DX")),
    at(1, output_hash("gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY")) == at(2, output_hash("gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY")),
    at(1, output_hash("gin_01HZY3AK27Z9HQ3NP6RD2SK5FZ")) == at(2, output_hash("gin_01HZY3AK27Z9HQ3NP6RD2SK5FZ")),
    at(1, output_hash("gin_01HZY3AM38A1JR4PQ7SE3TM6GA")) == at(2, output_hash("gin_01HZY3AM38A1JR4PQ7SE3TM6GA"))].
```

#### AC-SCN-301.2 — Seed locality

- **Criterion:** Setting the flower instance seed from `1002` to `1012` changes its output hash, and the output hash of the tree instance (seed `4242`) and of the grass instance (seed `1001`) is unchanged, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 9), at(0, instance_seed("gin_01HZY3AGY4W6EM9JK3NA8PG2CW")) == 1002, at(0, instance_seed("gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT")) == 4242, at(0, instance_seed("gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV")) == 1001].
do := [cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AGY4W6EM9JK3NA8PG2CW"),
    cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT"),
    cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV"),
    cmd:generator.instance_set_seed("doc_0000000000000G000000000003", "gin_01HZY3AGY4W6EM9JK3NA8PG2CW", 1012),
    cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AGY4W6EM9JK3NA8PG2CW"),
    cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT"),
    cmd:generator.evaluate("doc_0000000000000G000000000003", "gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV")].
expect := [at(5, output_hash("gin_01HZY3AGY4W6EM9JK3NA8PG2CW")) \== at(3, output_hash("gin_01HZY3AGY4W6EM9JK3NA8PG2CW")),
    at(6, output_hash("gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT")) == at(3, output_hash("gin_01HZY3ADV1S3BJ6FG9KX5KD8ZT")),
    at(7, output_hash("gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV")) == at(3, output_hash("gin_01HZY3AFX3V5DK8HJ2MZ7NF1BV"))].
```

### REQ-SCN-302 — Each object kind is placed only where it belongs

- **Statement:** A placement is accepted only when its content matches the plan kind of its instance, and the forest's placements of steps 10 to 15 match.
- **Priority:** must

#### AC-SCN-302.1 — Kind check

- **Criterion:** Steps 10 to 13 and step 15 are accepted, and 500 generated placements, each with a content that is an `ObjectContent::Asset` or an `ObjectContent::Generated` instance whose GRM plan kind is not the plan kind that the placement needs (a fog slab, a particle effect or a water body, REQ-ENV-093), are refused with `err:scene.object_kind_mismatch` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(array.all(["sob_01HZY3AN49B2KS5QR8TF4VN7HB", "sob_01HZY3AP5AC3KT6RS9VG5VP8JC", "sob_01HZY3AQ6BD4MV7ST1VH6WQ9KD", "sob_01HZY3AR7CE5NV8TV2WJ7XR1KE", "sob_01HZY3AS8DF6PW9VV3XK8YS2MF", "sob_01HZY3AT9EG7QX1VW4YM9ZT3NG"], I => map.has(objects(env.scene(scn03.state_after_step(15), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), I)))
    & all(P, gen.KindMismatchedPlacement,
        holds(cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", P, 1, scn03.state_after_step(9)) == Err("scene.object_kind_mismatch"))).
evidence := [concrete, sampled(gen.KindMismatchedPlacement, 500)].
```

### REQ-SCN-303 — The pond surface equals the terrain datum

- **Statement:** A water body placed on the terrain has its declared surface on the terrain's water level, and any other level is refused.
- **Priority:** must

#### AC-SCN-303.1 — Level tolerance

- **Criterion:** The pond of step 12 has `level_m` `0.0` (flora-env 05 §2.1) with a difference from `Terrain.water_level_m` of at most `1e-9` m, and each of 1 000 generated plan levels that differs from `0.0` by more than `1e-9` m is refused with `err:scene.water_level_mismatch` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(level_m(unwrap(qry:generator.output("doc_0000000000000G000000000003", "gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY", "parts", scn03.state_after_step(12)))) == 0.0
              and f64.abs(level_m(unwrap(qry:generator.output("doc_0000000000000G000000000003", "gin_01HZY3AJ16Y8GP2MN5QC1RJ4EY", "parts", scn03.state_after_step(12)))) - unwrap(water_level_m(env.the_terrain(env.scene(scn03.state_after_step(12), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"))))) =< 1.0e-9)
    & all(L, f64,
        holds(f64.abs(L - 0.0) > 1.0e-9)
        => holds(cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.pond_object(), 1, scn03.state_with_pond_level(L)) == Err("scene.water_level_mismatch"))).
evidence := [concrete, sampled(gen.PlanLevel, 1000)].
```

### REQ-SCN-304 — Scatter rules are feasible and their tiles reproduce

- **Statement:** The four rules of steps 16 to 19 satisfy the feasibility bound of ENV, and the derived members of every tile of a rule are the same on every request.
- **Priority:** must

#### AC-SCN-304.1 — Density bound

- **Criterion:** The grass, tree, flower and rock rules have `density · π · min_distance_m²` of `0.39`, `0.57`, `0.71` and `0.16`, each value being the product rounded to the nearest `0.01` (an absolute difference of at most `0.005`), and are accepted; a grass rule with density `1.5` per square metre and spacing `0.5` m (product `1.18`, rounded in the same way) is refused with `err:scatter.density_exceeds_spacing`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(f64.abs(0.5 * math.pi * (0.5 * 0.5) - 0.39) =< 0.005 and scatter.density_ok(0.5, 0.5)
              and f64.abs(0.005 * math.pi * (6.0 * 6.0) - 0.57) =< 0.005 and scatter.density_ok(0.005, 6.0)
              and f64.abs(0.1 * math.pi * (1.5 * 1.5) - 0.71) =< 0.005 and scatter.density_ok(0.1, 1.5)
              and f64.abs(0.002 * math.pi * (5.0 * 5.0) - 0.16) =< 0.005 and scatter.density_ok(0.002, 5.0)
              and f64.abs(1.5 * math.pi * (0.5 * 0.5) - 1.18) =< 0.005
              and cmd:scatter.rule_create("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.grass_rule_value(1.5, 0.5), 1, scn03.state_after_step(15)) == Err("scatter.density_exceeds_spacing")).
evidence := concrete.
```

#### AC-SCN-304.2 — Tile reproducibility

- **Criterion:** `qry:scatter.preview_tile` at tiles `(0, 0)`, `(1, 0)`, `(0, 1)` and `(1, 1)` with stage `Final` returns byte-equal results for each of the four rules on two calls, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 22)].
do := [qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 1), Final())].
expect := [bytes_equal(result(1), result(17)),
    bytes_equal(result(2), result(18)),
    bytes_equal(result(3), result(19)),
    bytes_equal(result(4), result(20)),
    bytes_equal(result(5), result(21)),
    bytes_equal(result(6), result(22)),
    bytes_equal(result(7), result(23)),
    bytes_equal(result(8), result(24)),
    bytes_equal(result(9), result(25)),
    bytes_equal(result(10), result(26)),
    bytes_equal(result(11), result(27)),
    bytes_equal(result(12), result(28)),
    bytes_equal(result(13), result(29)),
    bytes_equal(result(14), result(30)),
    bytes_equal(result(15), result(31)),
    bytes_equal(result(16), result(32))].
```

### REQ-SCN-305 — Manual edits stay local

- **Statement:** An edit to one object or one scatter member changes that object or member and nothing else.
- **Priority:** must

#### AC-SCN-305.1 — One member moves

- **Criterion:** After step 23, the effective transform of member `G0` of tile `(0, 0)`, read with `qry:scene.inspect_object` at the `Scatter` key of `G0`, has the translation `T0` of step 22 moved by `0.5` m along +x and differs from its value in step 22, and the effective transform of every other member of that tile is its transform in step 22; the Final-stage `placements` of `qry:scatter.preview_tile` are before overrides (`scatter.md` section 3), so for every member, `G0` included, they keep the same transform and `MemberFingerprint` as in step 22, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 22)].
do := [qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    step_call("SCN-03", 23, 1),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final())].
expect := [translation(transform(at(3, qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", Scatter(key(array.at(placements(result(1)), 0))))))) == v3.add(translation(transform(at(0, qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", Scatter(key(array.at(placements(result(1)), 0))))))), Vec3(0.5, 0.0, 0.0)),
    translation(transform(at(3, qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", Scatter(key(array.at(placements(result(1)), 0))))))) \== translation(transform(at(0, qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", Scatter(key(array.at(placements(result(1)), 0))))))),
    array.all(placements(result(1)), P => key(P) == key(array.at(placements(result(1)), 0)) or transform(at(3, qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", Scatter(key(P))))) == transform(P)),
    bytes_equal(result(1), result(3))].
```

#### AC-SCN-305.2 — One object moves

- **Criterion:** After step 24, `sob_01HZY3AN49B2KS5QR8TF4VN7HB` has translation `[8.0, 0.0, -4.0]`, every other authored object is byte-equal to its value before step 24, and the preview of tile `(0, 0)` of every rule, at stage `Final` (the stage of steps 21 and 33), is byte-equal to its value before step 24, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 23)].
do := [qry:scene.objects("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), limit.env_objects_page_max),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final()),
    step_call("SCN-03", 24, 2),
    qry:scene.objects("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), limit.env_objects_page_max),
    qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", AuthoredKey("sob_01HZY3AN49B2KS5QR8TF4VN7HB")),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final())].
expect := [translation(transform(result(8))) == Vec3(8.0, 0.0, -4.0),
    bytes_equal(scene.objects_except(items(result(1)), "sob_01HZY3AN49B2KS5QR8TF4VN7HB"), scene.objects_except(items(result(7)), "sob_01HZY3AN49B2KS5QR8TF4VN7HB")),
    bytes_equal(result(2), result(9)),
    bytes_equal(result(3), result(10)),
    bytes_equal(result(4), result(11)),
    bytes_equal(result(5), result(12))].
```

### REQ-SCN-306 — The depth partition assigns every object exactly once

- **Statement:** The bands of the partition of step 27 hold every authored object, once, in the band of its depth.
- **Priority:** must

#### AC-SCN-306.1 — Counts agree with assignment

- **Criterion:** After step 27, the per-band counts of `qry:scene.layer_plan` sum to the total of `qry:scene.objects` (eight authored objects, plus the rocks baked in step 25), and each object's band equals `assign_band`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(scene.band_count_total(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27)))) == array.len(items(unwrap(qry:scene.objects("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), limit.env_objects_page_max, scn03.state_after_step(27)))))
              and array.len(items(unwrap(qry:scene.objects("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), limit.env_objects_page_max, scn03.state_after_step(27))))) == 8 + array.len(placements(unwrap(qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 0), Final(), scn03.state_after_step(24))))))
    & all(E, scene_object_entry,
        holds(array.any(items(unwrap(qry:scene.objects("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), limit.env_objects_page_max, scn03.state_after_step(27)))), equals(E)))
        => holds(band(unwrap(qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", AuthoredKey(id(E)), scn03.state_after_step(27)))) == Some(env.band_name(layers(env.scene(scn03.state_after_step(27), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), assign_band(layers(env.scene(scn03.state_after_step(27), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), value(E), unwrap(bounds(unwrap(qry:scene.inspect_object("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", AuthoredKey(id(E)), scn03.state_after_step(27))))), ren.default_projection()))))).
evidence := [concrete, exhaustive].
```

#### AC-SCN-306.2 — Plan shape

- **Criterion:** `export_plan` after step 27 has three selections in the order `far`, `mid`, `near`, and the bands of `qry:scene.layer_plan` with those names have `BandSummary.parallax` (the `f64` factor; `BandSelection.parallax` is the whole-pixel `ParallaxOffset` of that factor and is not compared) `0.5`, `1.0` and `1.5`, and the plan has no selection for a band that is not exported, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(array.len(selections(export_plan(env.scene(scn03.state_after_step(27), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), (0, 0)))) == 3
              and array.map(selections(export_plan(env.scene(scn03.state_after_step(27), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), (0, 0))), band) == ["far", "mid", "near"]
              and name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 0)) == "far" and parallax(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 0)) == 0.5
              and name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 1)) == "mid" and parallax(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 1)) == 1.0
              and name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 2)) == "near" and parallax(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), 2)) == 1.5)
    & all(B, band_summary,
        holds(array.any(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(27))), equals(B)) and (\+ exported(B)))
        => holds((\+ array.any(array.map(selections(export_plan(env.scene(scn03.state_after_step(27), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), (0, 0))), band), equals(name(B)))))).
evidence := [concrete, exhaustive].
```

### REQ-SCN-307 — Haze is selected per band

- **Statement:** The haze of a band export is the entry for that band, or the default, and ENV defines no haze formula of its own.
- **Priority:** must

#### AC-SCN-307.1 — Selection

- **Criterion:** After step 28, the haze of band `far` is `{near_m 60.0, far_m 200.0, levels 3, haze_ramp haze-sky}, the ramp `haze-sky` that step 28 sets and that the project art direction holds (precondition 7)`, and the haze of `mid` and `near` is `None`, in 100% of runs.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 0)) == "far" and name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 1)) == "mid" and name(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 2)) == "near"
              and haze(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 0)) == Some(AtmosphericPerspective(60.0, 200.0, 3, "haze-sky"))
              and map.has(ramps(unwrap(qry:artdir.effective(Project(), scn03.state_after_step(28)))), "haze-sky")
              and haze(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 1)) == None() and haze(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 2)) == None()).
evidence := concrete.
```

### REQ-SCN-308 — Composition exactness is the plan's flag

- **Statement:** The export plan reports as `composition_exact` the value of the straddling test of `environments/depth-render.md` §5.3 (the emptiness of the straddling list). The flag does not state that the composition equals the flattened render for a scene whose bands carry parallax other than `1.0` or haze (DEF-ENV-R3-848); this requirement is restated when that deficiency is resolved.
- **Priority:** must

#### AC-SCN-308.1 — Flag equals straddling emptiness

- **Criterion:** For the scene of step 28 and for 1 000 generated scenes, `export_plan(scene, (0, 0)).composition_exact` equals `straddling.is_empty()` in 100% of cases. The scene of step 28 has parallax other than `1.0` and haze, so its flag is checked against the straddling test only and not against the flattened render (AC-ENV-089.1 is not applied to it).
- **Verification:** property
- **Class:** exact

```formal
statement := holds(composition_exact(export_plan(env.scene(scn03.state_after_step(28), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), (0, 0))) == (array.len(straddling(export_plan(env.scene(scn03.state_after_step(28), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J"), (0, 0)))) == 0)
              and parallax(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 0)) \== 1.0 and haze(array.at(unwrap(qry:scene.layer_plan("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", None(), scn03.state_after_step(28))), 0)) \== None())
    & all(Sc, scene,
        holds(composition_exact(export_plan(Sc, (0, 0))) == (array.len(straddling(export_plan(Sc, (0, 0)))) == 0))).
evidence := [concrete, sampled(gen.Scene, 1000)].
```

### REQ-SCN-309 — Lights and interactive objects are validated

- **Statement:** A light is a scene object with a bounded specification, and an interactive object is accepted only with a valid body rule.
- **Priority:** must

#### AC-SCN-309.1 — Light limits

- **Criterion:** The seventeenth light object of a scene is refused with `err:scene.limit_exceeded` (`details.field = "lights"`), and a `LightSpec` with `intensity` `101.0` is refused with `err:scene.light_invalid`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.lamp_object(LightSpec(Point(), 1.0, 10.0)), 1, scn03.state_with_lights(16)) == Err("scene.limit_exceeded")
              and err.details_field(cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.lamp_object(LightSpec(Point(), 1.0, 10.0)), 1, scn03.state_with_lights(16))) == "lights"
              and cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.lamp_object(LightSpec(Point(), 101.0, 10.0)), 1, scn03.state_after_step(14)) == Err("scene.light_invalid")).
evidence := concrete.
```

#### AC-SCN-309.2 — Creature trigger

- **Criterion:** Step 15 is accepted with the trigger event `creature.entered`; the same object with `starts_dynamic` `true` and `body` `null` is refused with `err:scene.interactive_invalid`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 14)].
do := [cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", scn03.step_object(15)), cmd:scene.object_add("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", object_with(scn03.step_object(15), "starts_dynamic", true, "body", None()))].
expect := [is_ok(result(1)), event(unwrap(trigger(interactive(stored_object(result(1)))))) == "creature.entered", result(2) == Err("scene.interactive_invalid")].
```

### REQ-SCN-310 — Wind zones convert exactly to the physics wind field

- **Statement:** The wind zone of step 26 is converted to a PHY wind field by the stated formulas.
- **Priority:** must

#### AC-SCN-310.1 — Conversion values

- **Criterion:** `wind_field` of the zone of step 26 returns `base_velocity` `[4.0, 0.0, 0.0]`, a gust amplitude of `2.0` (`speed_mps · gust_amplitude`), a gust frequency of `1 / 6` Hz and the zone's bounds, equal component by component, in 100% of cases.
- **Verification:** numerical
- **Class:** exact

```formal
statement := holds(base_velocity(env.wind_field(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0))) == Vec3(4.0, 0.0, 0.0)
              and amplitude(gust(env.wind_field(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0)))) == 2.0
              and amplitude(gust(env.wind_field(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0)))) == speed_mps(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0)) * gust_amplitude(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0))
              and frequency(gust(env.wind_field(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0)))) == 1.0 / 6.0
              and bounds(env.wind_field(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0))) == Some(bounds(array.at(wind(env.scene(scn03.state_after_step(26), "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J")), 0)))).
evidence := concrete.
```

### REQ-SCN-311 — An art direction change moves no derived set

- **Statement:** Changing the palette and the haze of the shared art direction leaves every scatter set unchanged and changes the canonical render.
- **Priority:** must

#### AC-SCN-311.1 — Sets unchanged

- **Criterion:** The four rules of step 21 at tiles `(0, 0)`, `(1, 0)`, `(0, 1)` and `(1, 1)` with stage `Final` are byte-equal before step 34 and after step 35, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 33)].
do := [qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 1), Final()),
    step_call("SCN-03", 34, 1),
    step_call("SCN-03", 35, 1),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AW2GJ9SZ3XY6AP2BV5QJ", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AX3HK1TA4YZ7BQ3CW6RK", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AY4JM2VB5ZA8CR4DX7SM", TileIndex(1, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 0), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(0, 1), Final()),
    qry:scatter.preview_tile("prj_0000000000000G000000000000", "doc_0000000000000G000000000003", "scn_0000000000000G00000000000J", "sct_01HZY3AZ5KN3VC6AB9DS5EY8TN", TileIndex(1, 1), Final())].
expect := [bytes_equal(result(1), result(19)),
    bytes_equal(result(2), result(20)),
    bytes_equal(result(3), result(21)),
    bytes_equal(result(4), result(22)),
    bytes_equal(result(5), result(23)),
    bytes_equal(result(6), result(24)),
    bytes_equal(result(7), result(25)),
    bytes_equal(result(8), result(26)),
    bytes_equal(result(9), result(27)),
    bytes_equal(result(10), result(28)),
    bytes_equal(result(11), result(29)),
    bytes_equal(result(12), result(30)),
    bytes_equal(result(13), result(31)),
    bytes_equal(result(14), result(32)),
    bytes_equal(result(15), result(33)),
    bytes_equal(result(16), result(34))].
```

#### AC-SCN-311.2 — Render changes

- **Criterion:** The request hash `H2` of step 36 differs from `H1`, and the render of step 36 is byte-equal to `crates/eidovra-conformance/goldens/scn03-environment.after-art.256.golden`.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-03", 35)].
do := [cmd:render.canonical("doc_0000000000000G000000000003", "rbd_01HZY3B39QS7ZG1EF4HW9JC3YZ", None())].
golden := golden("crates/eidovra-conformance/goldens/scn03-environment.after-art.256.golden").
tolerance := exact.
expect := [scn03.request_hash("H2") \== scn03.request_hash("H1"), bytes_equal(derived.render_output(scn03.request_hash("H2")), golden("crates/eidovra-conformance/goldens/scn03-environment.after-art.256.golden"))].
```

### REQ-SCN-312 — Depth is inspectable pixel by pixel and as a view

- **Statement:** The depth of a stored render is readable at any pixel, and the depth view of the viewport shows that depth.
- **Priority:** must

#### AC-SCN-312.1 — Pixel readback

- **Criterion:** `qry:render.inspect_pixel` with `{"request": H1, "x": 128, "y": 128}` returns the depth value stored in the depth channel of the render of step 31 at that pixel, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 33)].
do := [qry:render.inspect_pixel(scn03.request_hash("H1"), 128, 128)].
expect := [depth(result(1)) == array.at(data(unwrap(depth(derived.render_output(scn03.request_hash("H1"))))), 128 * width(derived.render_output(scn03.request_hash("H1"))) + 128)].
```

#### AC-SCN-312.2 — Depth view golden

- **Criterion:** The viewport in the `Depth` inspection mode of step 32, for its request hash `H_V` (step 32), at the size of the render shows bytes equal to `crates/eidovra-conformance/goldens/scn03-environment.depth-view.256.golden`.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-03", 31)].
do := [step_call("SCN-03", 32, 1), cmd:viewport.set_inspect("viewport", Depth())].
golden := golden("crates/eidovra-conformance/goldens/scn03-environment.depth-view.256.golden").
tolerance := exact.
expect := [viewport.status_request_hash("viewport") == scn03.request_hash("H_V"), viewport.shown_width("viewport") == width(derived.render_output(scn03.request_hash("H_V"))), viewport.shown_height("viewport") == height(derived.render_output(scn03.request_hash("H_V"))), bytes_equal(viewport.shown_bytes("viewport"), golden("crates/eidovra-conformance/goldens/scn03-environment.depth-view.256.golden"))].
```

### REQ-SCN-313 — The overview render is a fixed reference

- **Statement:** The canonical render of step 31 is the reference output of the scenario.
- **Priority:** must

#### AC-SCN-313.1 — Overview golden

- **Criterion:** The render of step 31 at 256 by 256 pixels is byte-equal to `crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden`, in 100% of runs on native x86-64, native aarch64 and wasm32.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("scn-03", 30)].
do := [on_platform("native-x86-64", cmd:render.canonical("doc_0000000000000G000000000003", "rbd_01HZY3B39QS7ZG1EF4HW9JC3YZ", None())),
    on_platform("native-aarch64", cmd:render.canonical("doc_0000000000000G000000000003", "rbd_01HZY3B39QS7ZG1EF4HW9JC3YZ", None())),
    on_platform("wasm32", cmd:render.canonical("doc_0000000000000G000000000003", "rbd_01HZY3B39QS7ZG1EF4HW9JC3YZ", None()))].
golden := golden("crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden").
tolerance := exact.
expect := [width(at(1, derived.render_output(scn03.request_hash("H1")))) == 256 and height(at(1, derived.render_output(scn03.request_hash("H1")))) == 256 and bytes_equal(at(1, derived.render_output(scn03.request_hash("H1"))), golden("crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden")),
    width(at(2, derived.render_output(scn03.request_hash("H1")))) == 256 and height(at(2, derived.render_output(scn03.request_hash("H1")))) == 256 and bytes_equal(at(2, derived.render_output(scn03.request_hash("H1"))), golden("crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden")),
    width(at(3, derived.render_output(scn03.request_hash("H1")))) == 256 and height(at(3, derived.render_output(scn03.request_hash("H1")))) == 256 and bytes_equal(at(3, derived.render_output(scn03.request_hash("H1"))), golden("crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden"))].
```

### REQ-SCN-314 — The sandbox run is reproducible

- **Statement:** The sandbox of step 37 advances by the step count given, detects no trigger without an entry, and replays to an equal state.
- **Priority:** must

#### AC-SCN-314.1 — Step count and no spurious trigger

- **Criterion:** After step 37, `qry:sim.state` reports step `120` and `qry:sim.events` contains no `TriggerEntered` event (no collider enters the trigger volume of step 15, so the `creature.entered` DomainEvent is not produced in this run), in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 36)].
do := [cmd:sim.init(Scene("scn_0000000000000G00000000000J"), SimConfig(120, 4, 1, 20.0, [Gravity(Vec3(0.0, -9.81, 0.0))], [], false)), cmd:sim.step(120), await_job(2), qry:sim.state(), qry:sim.events(0, limit.max_events_per_step)].
expect := [step(result(4)) == 120, sim.trigger_entered_events(result(5)) == []].
```

#### AC-SCN-314.2 — Replay equality

- **Criterion:** Running steps 37 twice from the state after step 36 yields equal state hashes after step 37, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 36)].
do := [fresh_session([cmd:sim.init(Scene("scn_0000000000000G00000000000J"), SimConfig(120, 4, 1, 20.0, [Gravity(Vec3(0.0, -9.81, 0.0))], [], false)), cmd:sim.step(120), await_job(2)]), fresh_session([cmd:sim.init(Scene("scn_0000000000000G00000000000J"), SimConfig(120, 4, 1, 20.0, [Gravity(Vec3(0.0, -9.81, 0.0))], [], false)), cmd:sim.step(120), await_job(2)])].
expect := [at(1, state_hash()) == at(2, state_hash())].
```

### REQ-SCN-315 — Export packages are exact and reproducible

- **Statement:** Compiling a profile twice gives the same package, the asset profile holds the asset alone, and both packages validate.
- **Priority:** must

#### AC-SCN-315.1 — Compile determinism

- **Criterion:** A second `cmd:export.compile` of `exp_01HZY3B06MP4WD7BC1ET6FZ9VP` after step 40 returns the request hash `C_ENV` of step 40, and the file set and every file's SHA-256 are equal, in 100% of runs.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("scn-03", 39), "exp_01HZY3B06MP4WD7BC1ET6FZ9VP"].
forward := [cmd:export.compile("exp_01HZY3B06MP4WD7BC1ET6FZ9VP", false)].
backward := [cmd:export.compile("exp_01HZY3B06MP4WD7BC1ET6FZ9VP", false)].
expect := [request_hash(result("backward", 1)) == request_hash(result("forward", 1)),
    array.map(entries(manifest(qry:export.package(request_hash(result("backward", 1))))), path) == array.map(entries(manifest(qry:export.package(request_hash(result("forward", 1))))), path),
    array.map(entries(manifest(qry:export.package(request_hash(result("backward", 1))))), sha256_hex) == array.map(entries(manifest(qry:export.package(request_hash(result("forward", 1))))), sha256_hex)].
```

#### AC-SCN-315.2 — Asset isolation

- **Criterion:** The manifest of `C_OAK` lists the files of `ast_0000000000000G00000000000E` alone and no file of `ast_0000000000000G000000000005`, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 41)].
do := [qry:export.package("C_OAK")].
expect := [exp.assets_of_files(manifest(result(1))) == ["ast_0000000000000G00000000000E"], array.any(exp.assets_of_files(manifest(result(1))), equals("ast_0000000000000G000000000005")) == false].
```

#### AC-SCN-315.3 — Validation clean

- **Criterion:** `qry:export.validate_package` reports no error for `C_ENV` and for `C_OAK` in step 41, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("scn-03", 41)].
do := [qry:export.validate_package("C_ENV"), qry:export.validate_package("C_OAK")].
expect := [exp.error_issue_count(result(1)) == 0, exp.error_issue_count(result(2)) == 0].
```

### REQ-SCN-316 — The export writes exactly the package

- **Statement:** The written folder holds the package and nothing else, and an existing folder is never overwritten when overwrite is off.
- **Priority:** must

#### AC-SCN-316.1 — File digests

- **Criterion:** After step 42, every file in the chosen folder has the SHA-256 of its manifest entry, the result reports `atomic` `true`, and no staging entry named `.<leaf>.eidtmp-` remains, in 100% of runs on native hosts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 41), fs.is_absent(fs.chosen_folder()), host("native")].
do := [cmd:export.write("C_ENV", Directory(fs.chosen_folder_token()), false)].
expect := [array.map(array.map(entries(manifest(qry:export.package("C_ENV"))), path), fs.file_sha256_hex(fs.chosen_folder())) == array.map(entries(manifest(qry:export.package("C_ENV"))), sha256_hex), atomic(result(1)) == true, fs.staging_entries(fs.chosen_folder()) == []].
```

#### AC-SCN-316.2 — Existing destination

- **Criterion:** `cmd:export.write` with `overwrite` `false` to an existing folder fails with `err:export.destination_exists`, and the folder's bytes are unchanged, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 41), fs.exists(fs.chosen_folder())].
do := [cmd:export.write("C_ENV", Directory(fs.chosen_folder_token()), false)].
expect := [result(1) == Err("export.destination_exists"), at(0, fs.folder_bytes(fs.chosen_folder())) == at(1, fs.folder_bytes(fs.chosen_folder()))].
```

### REQ-SCN-317 — A refused command changes nothing

- **Statement:** Every failure named in the steps leaves the state, including the derived store keys, exactly as before the command.
- **Priority:** must

#### AC-SCN-317.1 — State equality on refusal

- **Criterion:** For each refused command exercised by TEST-SCN-314, the state hash of the core before and after the command are equal, in 100% of refusals.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scn-03", 42), scn03.refusal_cases("TEST-SCN-314")].
do := [array.map(scn03.refusal_cases("TEST-SCN-314"), refusal.apply)].
expect := [array.map(scn03.refusal_cases("TEST-SCN-314"), refusal.state_hash_before) == array.map(scn03.refusal_cases("TEST-SCN-314"), refusal.state_hash_after)].
```

### REQ-SCN-318 — Every step is reachable through every surface

- **Statement:** Every command and query used by the scenario has its MCP tool and CLI form, so that an agent can replay the scenario without the UI.
- **Priority:** must

#### AC-SCN-318.1 — Surface completeness

- **Criterion:** For each `cmd:` and `qry:` identifier of steps 1 to 42, the MCP tool name equals the identifier with `.` replaced by `_` and the CLI form exists, in 100% of identifiers.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [scn03.step_identifiers(1, 42)].
do := [mcp.tool_names(), cli.form_names()].
expect := [set.subset(array.map(scn03.step_identifiers(1, 42), mcp.tool_name_of), result(1)), set.subset(array.map(scn03.step_identifiers(1, 42), cli.declared_form), result(2))].
```

## Test entries

### TEST-SCN-300 — Walk-through of steps 1 to 22

- **Verifies:** AC-SCN-300.1, AC-SCN-300.2, AC-SCN-301.1, AC-SCN-302.1, AC-SCN-303.1, AC-SCN-304.1, AC-SCN-304.2
- **Method:** replay of steps 1 to 22 from the preconditions on the stack gate; the state hash after each step is compared with the recorded log.

### TEST-SCN-301 — Generator determinism and seed locality

- **Verifies:** AC-SCN-301.1, AC-SCN-301.2
- **Method:** replay of steps 3 to 9 in fresh sessions, comparing output content hashes; then the seed change of AC-SCN-301.2.

### TEST-SCN-302 — Kind and water refusals

- **Verifies:** AC-SCN-302.1, AC-SCN-303.1
- **Method:** property over generated placements and plan levels, with the refusal codes of the criteria.

### TEST-SCN-303 — Scatter feasibility and tile reproducibility (AC-SCN-304.2 is the replay of two calls only)

- **Verifies:** AC-SCN-304.1, AC-SCN-304.2
- **Method:** property over the density bound; replay of the four tile previews on two calls.

### TEST-SCN-304 — Local manual edits

- **Verifies:** AC-SCN-305.1, AC-SCN-305.2
- **Method:** integration over steps 23 to 25, comparing before and after each edit the effective transform of the edited member (`qry:scene.inspect_object`), the Final-stage tile previews, and the object values.

### TEST-SCN-305 — Depth partition, haze and composition flag

- **Verifies:** AC-SCN-306.1, AC-SCN-306.2, AC-SCN-307.1, AC-SCN-308.1
- **Method:** property over steps 27 and 28 and over 1 000 generated scenes for the composition flag.

### TEST-SCN-306 — Wind conversion

- **Verifies:** AC-SCN-310.1
- **Method:** numerical check of `wind_field` for the zone of step 26 against the stated formulas.

### TEST-SCN-307 — Lights and interactive validation

- **Verifies:** AC-SCN-309.1, AC-SCN-309.2
- **Method:** property over the light limit and the `LightSpec` bounds; integration of step 15 and its invalid variant.

### TEST-SCN-308 — Art direction leaves sets unchanged

- **Verifies:** AC-SCN-311.1
- **Method:** replay of steps 21, 34 and 35, comparing the four rules' tile previews byte by byte.

### TEST-SCN-309 — Overview golden

- **Verifies:** AC-SCN-313.1
- **Method:** golden-image of step 31 against `crates/eidovra-conformance/goldens/scn03-environment.overview.256.golden`.

### TEST-SCN-310 — Depth view and pixel readback

- **Verifies:** AC-SCN-312.1, AC-SCN-312.2
- **Method:** replay of step 33 for the pixel; golden-image of step 32 against `crates/eidovra-conformance/goldens/scn03-environment.depth-view.256.golden`.

### TEST-SCN-311 — After-art render golden

- **Verifies:** AC-SCN-311.2
- **Method:** golden-image of step 36 against `crates/eidovra-conformance/goldens/scn03-environment.after-art.256.golden`.

### TEST-SCN-312 — Sandbox run

- **Verifies:** AC-SCN-314.1, AC-SCN-314.2
- **Method:** replay of step 37 twice from the state after step 36.

### TEST-SCN-313 — Export compile, validation and write

- **Verifies:** AC-SCN-315.1, AC-SCN-315.2, AC-SCN-315.3, AC-SCN-316.1, AC-SCN-316.2
- **Method:** integration over steps 38 to 42, with a second compile for the round trip and a write to an existing folder for AC-SCN-316.2.

### TEST-SCN-314 — Refusals change nothing

- **Verifies:** AC-SCN-317.1
- **Method:** integration; for each refusal code of the steps, the state hash is taken before and after the command.

### TEST-SCN-315 — Surface table

- **Verifies:** AC-SCN-318.1
- **Method:** mcp-contract check of the generated tool list against the identifiers of steps 1 to 42.

## Traceability

Each row names the commands and queries of the steps and the requirements of the areas they touch. The areas are ENV (scene, terrain, biome, scatter), SYN and GRM (generators), ART (art direction), REN (render), UI (viewport, panels), PHY (simulation), EXP (export), PER (history) and ASE (sprites).

| Steps | Commands and queries | Requirements |
|---|---|---|
| 1 | `cmd:terrain.update`, `qry:terrain.sample` | REQ-ENV-020, REQ-ENV-021, REQ-ENV-023, REQ-ENV-029, REQ-SCN-300 |
| 2 | `cmd:biome.create`, `qry:biome.evaluate` | REQ-ENV-026, REQ-ENV-027, REQ-ENV-028, REQ-SCN-300 |
| 3 to 9 | `cmd:generator.instance_create`, `qry:generator.status`, `qry:generator.output` | REQ-SYN-020, REQ-SYN-022, REQ-SYN-023, REQ-SCN-301 |
| 10 to 15 | `cmd:scene.object_add`, `qry:scene.objects`, `qry:scene.inspect_object` | REQ-ENV-005, REQ-ENV-006, REQ-ENV-007, REQ-ENV-013, REQ-ENV-012, REQ-ENV-093, REQ-ENV-103, REQ-ENV-090, REQ-ENV-100, REQ-ENV-101, REQ-SCN-302, REQ-SCN-303, REQ-SCN-309 |
| 16 to 19 | `cmd:scatter.rule_create` | REQ-ENV-040, REQ-ENV-041, REQ-ENV-042, REQ-SCN-304 |
| 20 | `cmd:terrain.set_heights`, `qry:terrain.sample` | REQ-ENV-024, REQ-ENV-022, REQ-SCN-300 |
| 21 to 22 | `qry:scatter.preview_tile` | REQ-ENV-045, REQ-ENV-051, REQ-ENV-060, REQ-SCN-304 |
| 23 | `cmd:scatter.override_set`, `qry:scatter.override_status` | REQ-ENV-062, REQ-ENV-063, REQ-ENV-064, REQ-SCN-305 |
| 24 | `cmd:scene.object_update`, `qry:scene.inspect_object` | REQ-ENV-005, REQ-ENV-008, REQ-ENV-071, REQ-SCN-305 |
| 25 | `cmd:scatter.bake_tile` | REQ-ENV-065, REQ-SCN-305 |
| 26 | `cmd:scene.set_wind` | REQ-ENV-104, REQ-SCN-310 |
| 27 | `cmd:scene.set_layers`, `qry:scene.layer_plan` | REQ-ENV-085, REQ-ENV-086, REQ-ENV-091, REQ-ENV-092, REQ-SCN-306 |
| 28 | `cmd:scene.set_atmosphere`, `cmd:artdir.ramp_create` | REQ-ENV-088, REQ-ART-008, REQ-ART-013, REQ-SCN-307, REQ-SCN-308 |
| 29 | `cmd:sprite.create`, `qry:sprite.info` | REQ-ASE-400, REQ-ASE-401, REQ-ASE-404 |
| 30 | `cmd:render.binding_create`, `qry:render.cache_status` | REQ-REN-010, REQ-REN-011, REQ-REN-053, REQ-REN-054, REQ-ENV-088 |
| 31 | `cmd:render.canonical` | REQ-REN-012, REQ-REN-062, REQ-SCN-313 |
| 32 | `cmd:viewport.bind`, `cmd:viewport.set_inspect` | REQ-UI-507, REQ-UI-740, REQ-SCN-312 |
| 33 | `qry:render.inspect_pixel`, `qry:scene.layer_plan` | REQ-REN-010, REQ-REN-040, REQ-SCN-312 |
| 34 to 36 | `cmd:artdir.set_palette`, `cmd:artdir.set_atmosphere`, `qry:artdir.effective`, `cmd:render.canonical` | REQ-ART-003, REQ-ART-030, REQ-ART-031, REQ-ENV-069, REQ-SCN-311 |
| 37 | `cmd:sim.init`, `cmd:sim.step`, `qry:sim.events`, `qry:sim.state` | REQ-PHY-033, REQ-PHY-036, REQ-PHY-037, REQ-PHY-043, REQ-ENV-105, REQ-SCN-310, REQ-SCN-314 |
| 38 to 39 | `cmd:export.profile_create`, `qry:export.profile_get`, `qry:export.profile_list` | REQ-EXP-004, REQ-EXP-008, REQ-SCN-315 |
| 40 | `cmd:export.compile` | REQ-EXP-001, REQ-EXP-002, REQ-ENV-089, REQ-SCN-315, REQ-SCN-308 |
| 41 | `qry:export.package`, `qry:export.validate_package` | REQ-EXP-002, REQ-EXP-007, REQ-SCN-315 |
| 42 | `cmd:export.write` | REQ-EXP-003, REQ-EXP-006, REQ-SCN-316 |
| undo and refusals (all steps) | `cmd:history.undo`, every refused command above | REQ-ENV-010, REQ-SCN-317, REQ-SCN-318 |

## Deficiencies raised

The deficiencies of this scenario are recorded in `spec/reviews/resolutions/r3-scn-03.yaml`:

- DEF-GRM-R3-845 (high, resolved by SCN-03 in round 6): the library ids of steps 3 to 9 are the native ids of `synthesis/libraries-and-mounts.md` section 2, one per `GrmKind`, and precondition 6 cites them. The id table of `synthesis/grammars/flora-env/01-common-model.md` section 1.4 is DEF-GRM-R5-767 (GRM).
- DEF-UI-R3-846 (medium): the scene-level panel (layers, atmosphere, climate, wind) and the depth panel named by `commands-scene.md` have no `ui:panel` identifier; steps 27 and 28 now name `ui:panel.depth_layers` and `ui:panel.scene_settings` (registry rows, ruling R10.4). Step 26 names `ui:menu.scene.wind`.
- DEF-REN-R3-847 (medium): a scene render binding needs a `sprite` (`RenderBindingValue.sprite` is required), but REN does not say which sprite receives the render of a `RenderSource::Scene`; step 29 creates one.
- DEF-ENV-R3-848 (medium): `composition_exact` is defined only by the emptiness of `straddling` (`depth-render.md` §5.3), so a scene whose bands carry parallax other than `1.0` or haze is reported exact although its composition is not the flattened render (REQ-ENV-089 excludes it only for the golden test). The export manifest has no field that states this; step 41 reads the flag as defined.
