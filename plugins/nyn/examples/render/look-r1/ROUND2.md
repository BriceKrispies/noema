# Look round 2: bake-dependent items (WG-6467 follow-up)

Round 1 (`look-r1.scene`) changes scene values only. The items below need a bake, a build or a new scene key, so they wait for round 2. Each row gives the exact key or switch found in the code, and the bake step.

## 1. Rock facets and the ridge bake (`rock_facets`, `peaks_r5`, wall relief, ranges)

- `rock_facets = 0` (golden1.scene; scene.nyn:377 sets `rock_facets`). The runtime flag is set at frame.nyn:212-214 (`facet_bit` into `flags`). The flag bit is 8 in the code; the golden1 header comment says bit 3. Trust the code.
- The kernel side is not verified here: the proposals cite `C:/dev/rho/tools/nemora_kernels/src/terrain_ter_resolve.nyn` lines 217-227 and `terrain_ter_rock.nyn`. Neither was opened for this round, so check them before relying on them.
- Peak and ridge keys: `peaks_r5` is the s2 switch at bit 11 (scene.nyn:355, WG-6146). It is absent from golden1.scene, so round 2 can set `peaks_r5 = 1` to test the round-5 peaks. This is a scene key, not a bake, but the peaks are geometry, so the change needs a re-bake to show.
- Bake switches with no scene key (from the golden1 header): `valley_export --ranges-r3` and `RANGES_ON` (`engine/landscape/src/shape.nyn`, not opened), `ranges_on()` (`libraries/rock_palette`, not opened), `valley_export --wall-relief` (WG-6023), palette `pass2()` for snow and strata (kernel build and re-bake).
- Bake step: re-export with `valley_export` (flags above), then `bake_terrain --meadow-r2 --flowers-s2 --hero-r4 --snow-r4` as in `C:/dev/target3-r4/scripts/valley_bake_chain.ps1`. The pass-2 comment in golden1 records the full chain. Round-4 chain took about 1289 s (`C:/dev/target3-r4/ROUND.md`, measured).

## 2. Pond (size, depth, lily pads)

- The pond is set by `bake_terrain`, not a scene key. The round-4 pond is at (8269.5, 8372), 5.5 x 8.5 m, level 1027.0 (`C:/dev/target3-r4/ROUND.md`, line 98). The lake's datum is BASE_Y 1024 (golden1 header).
- Scene keys that shape the look: `water_surface = 1` (scene.nyn:387-ish range; read at frame.nyn:230 via `grade_highlight.w`), `water_sky = 1` (s2 bit 3, scene.nyn:350-ish). The kernel is `C:/dev/rho/tools/nemora_kernels/src/water_surface.nyn`.
- Bake step: change the pond basin in the `bake_terrain` hero-r4 item (the `--hero-r4` flag), then the same chain as item 1.
- Lily pads: no bake or shader term found in this round. The proposals suggest a kit placement in `bake_assets` (kit system WG-6025); not verified.

## 3. Foreground boulder, log and lupines

- Kit items: `bake_assets` kit specs, `bake_textures kit`, `bake_aggregates kit` (WG-6025). Moss material from the kit material table. The round-4 verdict lists the log and the boulder as placed kit instances (`C:/dev/target3-r4/ROUND.md`).
- Flowers: `bake_terrain --flowers-s2` and the 60 m reach (`meadow_pass2`, WG-6024). Density is a bake parameter; the proposals suggest raising it, but the density parameter name was not located in this round.
- Rock lighting: `rock_warm = 1` (s2 bit 2) is on. The boulder's dark look is from moss albedo, per the proposal; the kit albedo change is a bake item.

## 4. Baked sun (engine/bake_light)

- `valley_export` writes the sun into the camera file as `[[sun_key]]` with `azimuth_deg` and `elevation_deg` (`C:/dev/rho/tools/valley_export/src/world.nyn:152-153`).
- `bake_light` reads them in `C:/dev/rho/engine/bake_light/src/sun.nyn:39-40` and stores them in the bake header (`format.nyn:36-40, 57-58`).
- The render's own sun is the scene key (scene.nyn:16, WG-6147), which wins over the camera's `[[sun_key]]`. So a scene-only elevation of 12 changes the render sun, but direct light and shadow baked at 24 do not follow it.
- Bake step for the elevation: re-export with the sun elevation set to 12 (the export's flag for that value was not located; `world.nyn:153` is where it is written), then re-run `bake_light` on the new export, then the chain in item 1.
- Judge after the re-bake: poses 0 and 5, shadows under the left tree line and under the boulder.

## Not in round 2

- Grass tip colour and blade colour: round 1 keys (`grass_tips`, `grass_bounce`, `foliage_light`) are already on; a colour change is a kernel edit (`material_grass_shade.nyn`), so it is a separate task, not a scene value.
- Cloud form (`clouds_r3b` / `clouds_r3c` / `clouds_r3d`): alternatives to `clouds_r3a`, mutually exclusive (scene.nyn:149-151, 409-412). A candidate for a whole-against-whole comparison, not an add-on.

## 5. Sun bake inputs for the re-bake (round 1b, WG-6470)

The round-1b scene sets the render sun to elevation 8 and azimuth 98, plus `sun_lux` 290000 (look-r1b.scene). The baked lighting still carries the sun-24 values. The bake inputs that must match are:

- Export: `valley_export` writes the sun as a camera-file block `[[sun_key]]` with `frame_index = 0`, `azimuth_deg = <az>`, `elevation_deg = <el>` (`C:/dev/rho/tools/valley_export/src/world.nyn:152-153`). Set az = 98 and el = 8 here. The flag or argument that sets `<el>` was not located in the code (the writer is at `world.nyn:153`, its caller was not opened). Find it before the re-bake.
- Bake: `bake_light` reads that block from the camera file (`C:/dev/rho/engine/bake_light/src/sun.nyn:1-2, 39-40`) and writes the result into the bake header: azimuth at byte 36, elevation at byte 40 (`engine/bake_light/src/format.nyn:8, 57-58, 117`). The bake's sun must be the same 98 / 8 as the scene, so the baked and per-frame sun agree.
- Scene: the render's own sun is the scene key (`sun_azimuth_deg` 98, `sun_elevation_deg` 8, scene.nyn:420-421), which wins over the camera's `[[sun_key]]` (scene.nyn:16, WG-6147). Keep the scene and bake values equal.
- Other bake items to run in the same chain: as in items 1 to 3 above (`valley_export` with its ranges and wall flags, `bake_terrain --meadow-r2 --flowers-s2 --hero-r4 --snow-r4`, `bake_assets`, `bake_textures`, `bake_aggregates`).
- Check after the re-bake: poses 0 and 5 (boulder and the shadow under the left tree line) and the grass pose, against the sun-8 look-r1b whole.

Whether WG-6470's re-bake takes the sun as a flag, a config, or a camera-file edit was not located in this repository. The inputs above are what it must carry: az 98, el 8, and `[[sun_key]]` in the export.
