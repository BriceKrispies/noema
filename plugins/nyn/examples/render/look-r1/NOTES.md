# look-r1 notes (WG-6467)

Scene variant `look-r1.scene` is a copy of `out/inputs/golden1/scenes/golden1.scene` (the golden-1 scene; WG-6471 inputs, see plugins/nyn/CUTOVER-INPUTS.tsv).
Eleven values differ, all of them named keys that already exist and are read by the renderer.
`golden1.scene` is untouched, so golden-1 stays identical.

Renderer source (nyn source paths, `nyn:` = the nyn sources held in Noema's store, WG-6469): `nyn:tools/nemora_render/src/scene.nyn` (key parser, `scene_set`), `frame.nyn`
(per-frame uniform fill), kernels under `nyn:tools/nemora_kernels/src`.

## Changed keys

| key | old | new | reads (file:line) | range / meaning | reference gap it targets |
|---|---|---|---|---|---|
| `sun_elevation_deg` | 24 | 12 | scene.nyn:421 sets `sun_el`; frame.nyn:232 `sun = sun_vec(sc.sun_az, sc.sun_el)` | degrees above horizon; not clamped; the scene value wins over `[[sun_key]]` (scene.nyn:16, WG-6147) | Gap 1: the reference is golden hour, the render is mid-morning. A low sun gives warm cloud undersides and rim light on the ridges. |
| `turbidity` | 2 | 3 | scene.nyn:401 sets `w.turbidity`; atmosphere_common.nyn:163 `atm_turb = 0.5 * turbidity`, used at lines 514, 550, 593, 636 | aerosol loading; 2 = Nemora's clear default, higher reddens the low-sun path | Gap 1: rose and peach horizon and sky band. |
| `haze_density` | 3 | 1.5 | scene.nyn:406 sets `w.haze_density`; atmosphere_froxels.nyn:142-151 passes it; atmosphere_common.nyn:523 `sig_f = 1e-4 * tb * fog_d * haze` | multiplier of the froxel height fog, 1 = Nemora | Gap 7 (haze): the far walls are a grey-beige veil in the render, clean and saturated in the reference. |
| `grade_shadow_r` | 0.14 | 0.10 | scene.nyn:387; frame.nyn:228 `grade_shadow` vec4; image_tonemap.nyn:168-170 `grade1(..., shadow.x, ...)` | shadow tint colour, shade gains it, no channel is subtracted | Gap 6: green-teal lift in the shadows; the reference has blue-violet shadows. |
| `grade_shadow_g` | 0.22 | 0.14 | scene.nyn:388; image_tonemap.nyn:169 | as above | as above |
| `grade_shadow_b` | 0.22 | 0.26 | scene.nyn:389; image_tonemap.nyn:170 | as above | as above |
| `grade_shadow_strength` | 0.12 | 0.18 | scene.nyn:390 sets `shadow_a`; frame.nyn:228 `.w` | how far shadows lift toward the colour | as above (a stronger tint, not a wider one) |
| `grade_highlight_r` | 0.12 | 0.14 | scene.nyn:391; frame.nyn:230; image_tonemap.nyn:52 gain `1 + weight * rgb`; applied at 166-170 with `hw` split at `0.5 + grade_balance` | highlight gain, 0 = none | Gap 6: warm highlights on grass and leaves. |
| `grade_highlight_g` | 0.06 | 0.07 | scene.nyn:392 | as above | as above |
| `grade_highlight_b` | -0.06 | -0.08 | scene.nyn:393 | as above; negative blue keeps the highlights warm | as above |
| `look_contrast` | 0.25 | 0.30 | scene.nyn:385; frame.nyn:227 `look.y`; image_tonemap.nyn:168-170 (`grade1(..., look.y, ...)`) | S-curve about 0.5, zero at black and white | Gap 6 and gap 2: separation of sunlit and shaded faces on the ridges and grass. |

Keys read by the renderer but deliberately left unchanged:

- `ev_comp = -0.3` (scene.nyn:372; frame.nyn:207). The exposure is metered from the band mean with a snap at frame 0, so a lower sun is metered down on its own. The `ev_comp` calibration in the golden1 header was measured on the sun-24 whole; it needs a measured value after the render, not a guess now.
- `look_saturation = 1.5` (scene.nyn:373; image_tonemap.nyn:158 `sat = (1.8 + look.x) * ...`). Not raised: a blanket saturation push is a banned move.
- `mist_density = 0.003`, `mist_height_m`, `mist_scale_m`, `mist_valley`, `mist_r4` (scene.nyn:403-405, 350, 352). Not removed: mist_density > 0 also drives the sun shafts, and removing mist is a banned move.
- `sun_azimuth_deg = 98`. Unchanged so the sun still rakes across the left grove.
- `meadow_pass2`, `grass_tips`, `grass_bounce`, `foliage_light`, `ranges_r3`, `snow_r4`, `hero_r4`, and the rest of the s2 switches. Unchanged, and not removed.
- `rock_facets = 0`. Kept at 0 for this round; see ROUND2.md.
- `clouds_r3a = 1`. Kept. Cloud variants: `clouds_r3b`, `clouds_r3c` and `clouds_r3d` are mutually exclusive, since they set one shared field `cloud_r3` through `r3_mode` (scene.nyn:149-151, 409-412). Setting one of them replaces `clouds_r3a`, so the alternatives are separate candidates for a later round, not an add-on here. This round changes no cloud key.
- `sun_lux = 100000` (scene default, scene.nyn:169); read into `w.sun_lux` (scene.nyn:419); consumed at `nyn:engine/nemora_payloads/src/atmosphere.nyn:103`. Not changed.

## Reference gaps (from valley-target.png against the sheet of golden-1)

- Sky and cloud undersides: the reference has peach and rose undersides on the upper-left cumulus and a rose cast on the peaks. The render is a mid-morning blue with white cumulus. Targeted by `sun_elevation_deg` and `turbidity`.
- Far walls: the reference's walls are clean and saturated, the render has a grey-beige veil over them. Targeted by `haze_density`.
- Shadows and highlights: the reference has blue-violet shadows and warm highlights on grass and leaves. The render has green-teal lift in the shadows. Targeted by the grade keys and `look_contrast`.
- Not targeted by this round (bake or shader items): pond size and colour, the foreground boulder, log and lupines, peak sharpness, the grass tip colour. See ROUND2.md.

## Banned moves: none used

- Screen-space tint or colour overlay: none. Every change is a light, atmosphere or grade parameter read by the renderer.
- Blanket saturation: none. `look_saturation` is unchanged at 1.5.
- Removing mist or grass: none. Mist keys and `grass_tips`, `grass_bounce`, `foliage_light`, `meadow_pass2` are all as in golden1.
- Per-pose tuning: none. Every key is global to the scene, and the sun is global by design (scene.nyn:16, WG-6147).

## Risks to check in the round

- Baked light: `sun_elevation_deg` is also written into the export's `[[sun_key]]` (`nyn:tools/valley_export/src/world.nyn:153`) and the bake reads it (`nyn:engine/bake_light/src/sun.nyn:39-40`, `format.nyn:57-58`). The render takes the scene's sun (scene.nyn:16), but any direct light or shadow that was baked at elevation 24 will not match elevation 12. The round must show this on poses 0 and 5. If it shows, the fix is the bake item in ROUND2.md, not a further scene edit.
- Ground low-frequency contrast: the header of golden1 records that 24 was chosen over 30 for ground lowfreq-std (WG-6029). A lower sun changes that metric; record it in the round.
- Exposure: check the band mean after the render before settling `ev_comp`.

## render.sheet plan (one GPU turn, after WG-6448 lands)

1. `render.poses` with `render-request.json` (this directory): the golden-1 poses (`poses-big.jsonl`, 33 keys) on the Noema valley exe, world `out/world-final/world_imp`, scene `look-r1.scene`. Output: PNG content ids and per-pose `gpu_us`.
2. `render.poses` again with the previous whole: the same request with `scene` set to `out/inputs/golden1/scenes/golden1.scene`. This is the previous whole with every round-4 item on. Nothing else changes between the two runs.
3. `render.sheet` over three inputs: the previous whole (step 2), the new whole (step 1), and `out/inputs/reference/valley-target.png`, one row each, with the same pose order. Contact-sheet and judge steps are the trusted analysis steps in `tools/nemora_render/contact_sheet.py` and `tools/nemora_render/judge` (python -I, outside the program sandbox), per `docs/proposals/nyn-port-b.md`.
4. Judge: the new whole is kept if it is closer to the reference on the sky band, the far walls and the shadows, and the lowfreq-std of the ground does not fall below the sun-24 value by more than the round's noise floor. Anything visibly worse goes back as a next-round task, not a per-key ablation.
5. Per the rounds playbook (`nyn:docs/playbooks/rounds.md`), no per-key comparison. The only two variants are the previous whole and the new whole.

## Round 1b (look-r1b.scene)

Verdict on round 1 (coordinator sheet, C:/dev/noema/out/look-r1/sheet.png): darker and greyer; no warm light; the far ridges clearer; shadows a little bluer. Round 1b addresses four things: exposure, warm light, the grade highlights, and rim light. Haze and shadow keys are kept as in round 1.

Full key list of look-r1b against golden1 (look-r1 values in brackets):

| key | golden1 | look-r1 | look-r1b | reads (file:line) | why |
|---|---|---|---|---|---|
| `sun_elevation_deg` | 24 | 12 | 8 | scene.nyn:421 `sun_el`; frame.nyn:232 `sun_vec` | The sun's colour is not a scene key. It comes only from the atmosphere transmittance `SolarTransmittance.t_disk` (atmosphere_deck_column.nyn:48, atmosphere_skyview_full.nyn:169, material_clouds_r3a.nyn:74), and that reddens with a low sun. The e0 irradiance is white: `K_SUN_RGB_PER_LUX` = (1,1,1) times `sun_lux` (engine/nemora_payloads/src/atmosphere.nyn:101-103). So warmth has to come from elevation and turbidity. 8 deg is in the 6-8 deg range the brief allows. |
| `sun_lux` | (default 100000, scene.nyn:169) | not set | 290000 | scene.nyn:419 sets `w.sun_lux`; atmosphere.nyn:103 `e0 = sun_lux` when the sun is up | Horizontal direct light is e0 * mu0, with mu0 = sun direction y = sin(elevation) (atmosphere.nyn:97-103). Going from 24 to 8 deg multiplies the flat-ground direct light by sin24/sin8 = 0.407/0.139 = 2.93 less. sun_lux = 100000 * 2.93 = 292,000, so 290,000 restores the sun-24 whole's horizontal direct light, and the sun now lights the slopes at grazing angles. Without this the lower sun darkened the frame (coordinator sheet). |
| `ev_comp` | -0.3 | -0.3 | 0.0 | scene.nyn:372; frame.nyn:207 `ev_comp` into FrameState; exposure_update.nyn:133 `y = 1/(1.2*2^(ev_c+ev_comp))`; pre_exposure in atmosphere_debug.nyn:35 | Metering: exposure_update.nyn:124 `target_ev = log2(100*l_avg/21.6)`, where l_avg is the mean luminance of the 40 to 90 percent histogram band (lines 118-121). `ev_comp` is a linear EV offset on that: +0.3 = x1.23 brightness. The metered frame is frozen at the frame-0 snap in hold frames (golden1 header), so a fixed offset matters. Target: the golden1 header's own calibration aimed the sun-24 band mean at 0.321 to 0.300 by ev_comp; the reference is brighter and high-key, so 0.0 aims above that. The offset is not measured: the round's metering record (`store(metering)`, exposure_update.nyn:138: band_lo, band_hi, l_avg, total) gives the band mean to check it. |
| `grade_highlight_r` | 0.12 | 0.14 | 0.18 | scene.nyn:391; image_tonemap.nyn:52 (gain `1 + weight*rgb`), 166-170 (`hw` split at 0.5 + grade_balance) | Warm highlight gain. The reference's sunlit grass and leaves are warm white; blue lowered further. |
| `grade_highlight_g` | 0.06 | 0.07 | 0.08 | scene.nyn:392 | as above |
| `grade_highlight_b` | -0.06 | -0.08 | -0.12 | scene.nyn:393 | as above; negative blue keeps highlights warm without touching saturation. |
| `grove_r5` | off (s2 bit 13 off) | off | on | scene.nyn:357 (`grove_r5` -> s2 bit 13); common_frame.nyn:30 (round-5 switches); crown keys read only under grove_r5 (scene.nyn:103-105) | Rim light on the crowns. grove_r5 turns on the crown glow family, which golden1 does not use. The crown defaults are the literals 1.2 (rim), 0.35 (forward), 0.55 (wrap) (scene.nyn:224-226). |
| `crown_sun_tint` | 0 (default) | 0 | 0.3 | scene.nyn:439 sets `crown_sun_tint`; scene.nyn:105 "the yellow-green of the crowns' sun side", read under grove_r5 | Yellow-green sun-side tint on the crowns, to get the reference's lit, yellow-green canopies on the left grove and centre tree. 0.3 is a moderate amount; the scale is not documented beyond "yellow-green". |

Unchanged in round 1b: `turbidity` 3 (scene.nyn:401; atmosphere_common.nyn:163), `haze_density` 1.5 (scene.nyn:406), `sun_azimuth_deg` 98, all the blue-violet shadow keys (`grade_shadow_*`, scene.nyn:387-390), `look_contrast` 0.3 (scene.nyn:385), `look_saturation` 1.5 (scene.nyn:373, not raised: blanket saturation is banned). Mist, grass, and tree keys as in golden1.

Not used: `sun_r5` (s2 bit 15, scene.nyn:359). It has no consumer in nemora_kernels (only the round-5 comment in common_frame.nyn:30), so it was not turned on. `tone_r6` with `tone_meadow_*` (scene.nyn:441-446) is a meadow-only saturation and chroma lever. It is not in this round, because it is a localised saturation push and the brief rules those out.

### Does the bake explain the dark foreground?

Probably in part, and this is the item to check on the GPU turn. `gi_baked` defaults to 1 (scene.nyn:217), so the baked GI is on, and the grass shade reads the baked directional and terrain terms `bk_dir` and `bk_terrain` (material_grass_shade.nyn:37 import; gi_baked.nyn). Those were baked at sun elevation 24 (the header of `bake_light/src/format.nyn:36-40` stores the bake's own azimuth and elevation). So the baked part of the foreground light still reflects the 24-deg sun while the per-frame direct light follows the scene's 8 deg. Two things to check on the round: the foreground's baked term, and whether the dark foreground is the baked term or the per-frame direct term. The fix for the first is the re-bake in ROUND2.md, item 4.

### Exposure and the ratio

The sun-24 whole was metered with direct and sky light in a certain ratio. Lowering the sun alone lowers the direct share, so the frame looks darker and greyer relative to the sky. Restoring the direct light with sun_lux holds that ratio; ev_comp then sets the overall brightness. Expect the total brightness near 0.3 EV above the sun-24 whole. This is an estimate from the formulas, not a measurement.

## Round 2 (look-r2.scene)

Basis: the run-35 render (1b plus the baked sun-8 light transfer, WG-6538). Sheet `C:/dev/noema/out/look-r1/sheet-c.png` was opened. In it the run-35 blotches are dark round patches on the sunlit slopes (pose rows 2 to 4, right column), and the trees on the left go near-black; the run-31 column (live light) has none of them.

### Changes against look-r1b

| key | look-r1b | look-r2 | reads (file:line) | why |
|---|---|---|---|---|
| `ev_comp` | 0.0 | 0.6 | scene.nyn:372 sets `ev_comp`; frame.nyn:207 passes it to FrameState; exposure_update.nyn:133 `y = 1/(1.2*2^(ev_c+ev_comp))`, so +0.6 is x1.52 on the frame | The meter still lands dark. See "Metering" below: the band is fixed, so a uniform offset is the only lever that brightens the ground without a kernel change. |

Nothing else changed. `sun_elevation_deg` stays at 8 and `sun_azimuth_deg` at 98, because the baked light transfer of run 35 was built for az 98 / el 8 (the scene and bake sun must match, ROUND2.md section 5). Changing the sun now would make run 35 and the next whole incomparable and would need a re-bake. Warmth, rim and grade keys are as in look-r1b.

### Metering (exposure_update.nyn)

- The band is the 40 to 90 percent slice of the luminance histogram: `lo = 0.40 * total`, `hi = 0.90 * total` (exposure_update.nyn:119-120; constants K_METER_LO 0.40 at line 11 and K_METER_HI 0.90). It is compiled in; no scene key reaches it (grep of scene.nyn finds none).
- `l_avg = band.sum / band.cnt` (line 122), `target_ev = log2(100 * l_avg / 21.6)` (line 124). So the band mean is what is normalised.
- The darkest 40 percent (the shaded foreground, dark grass and the boulder at the bottom of the frame) is outside the band and does not pull the exposure up. The top 10 percent (the brightest sky and snow) is outside too. The band is the middle of the frame: the lit mid-ground, the lit slopes and the mid sky.
- So the ground can stay dark while the band is normalised. The only uniform lever is `ev_comp`. A value of +0.6 raises every pixel by x1.52, the band and the dark foreground alike, so the sky rises by the same factor. Whether the sky blows out is for the render to show: the top 10 percent is clipped out of the metering, so the sky is not what sets the exposure, but it is not limited by it either.
- Check on the round: the metering record `store(metering)` (exposure_update.nyn:138) gives band_lo, band_hi, l_avg and total. A band mean display value near the golden1 header's calibration (0.321 for sun 24) is the target for "not dark" at this sun; the reference is brighter, so anything above it is in the right direction.

### Warmth on the ground: does the grass get direct sun at 8 deg?

Yes in principle, but the terrain horizon can cut it off completely.

- The direct sun at a receiver is `E_sun = e0 * e0.w * lt_t_dir * vis * vt` (material_lighting.nyn:160-173, `lt_e_sun_lift`). `vis` is the sun visibility from the SunK volumes (lt_sun_visibility, material_lighting.nyn:129-141). `vt = ter_horizon_vis(hzmap, ter_index, xz, sun_dir)` is the terrain horizon visibility (material_lighting.nyn:168; terrain_ter_horizon.nyn:76-85).
- The grass shade calls `lt_e_sun` at material_grass_shade.nyn:169 and the terrain resolve at terrain_ter_resolve.nyn:235. So the grass does get `vt`.
- `vt` is 0 wherever the terrain horizon in the sun's direction is higher than the sun. In a valley at 8 deg, the eastern wall (the sun is at azimuth 98) is above 8 deg from most of the floor, so the floor sits in the wall's shadow. This is the physical result of a low sun in a deep valley, not a bug. It is the largest limit on warm light on the grass. The sun reaches only the far side and the wall foot.
- The terrain horizon map has 8 levels and clamps the march to 32 steps (terrain_ter_horizon.nyn:77-85). Where the horizon is high and steps are clamped, the shadow edge is set by a tile lookup, not a smooth horizon, which can give blocky shadow edges on the slopes. I did not verify the tile layout.
- The sun's own contribution: `e0.w` = `w_sun` = `sun_gate(coverage, tau, mu0)` with `mu0 = sun_y` clamped at 0.05 (atmosphere.nyn:97-103). At 8 deg, mu0 = 0.139, above the clamp, so the gate is not the limit.

Recommendation (not in look-r2, because it needs a re-bake): the way to get gold on the floor at this sun is a sun azimuth that sits along the valley axis, so the sun grazes the floor under the walls, or a higher elevation where the wall horizon is cleared. Both change the bake's sun (ROUND2.md section 5, plus the azimuth). A short sun sweep (azimuth 60 to 140, elevation 8 to 14) on the floor poses would find the value; that is a GPU item for the coordinator.

### Blotches (poses 4, 10, 16) and the baked light

Diagnosis from code, not from the render:

1. The baked path is on when the packed file is given and `gi_baked` is not 0 (main.nyn:610); the file is loaded into `lt_on` at main.nyn:820 and read at main.nyn:2143. The baked terms are `bk_terrain` and `bk_dir` (gi_baked.nyn:99, 201), read by the grass shade (material_grass_shade.nyn:37).
2. A blotch in a baked term is most likely the bake's own sampling. The header stores `vis_rays` and `bounce_rays` (engine/bake_light/src/format.nyn:44, 48, 117). Few visibility rays per texel give speckled shadow terms on slopes at low sun, since a grazing sun makes each ray's hit probability low. Check run 35's `vis_rays` against the bake command. This is a bake fix (WG-6470 input), not a scene key.
3. The live path has its own blotch source: lt_sun_level (material_lighting.nyn:111-127) falls back to the coarser level where `t.y <= 0.05` or outside the trilinear window, so visibility is a blend of levels at window edges. At 8 deg the shadow march (gi_rcm_sun.nyn header: 20 taps, a span of about 41 voxels per level, 64-voxel windows) may not reach the wall that shades a slope, so the slope falls back to the coarse level. This is a renderer question; check it with the sun sweep above.

Blotch verdict: the baked term is the likelier cause in run 35 (the baked path is new in that run and the blotches are on slopes), and the fix is in the bake (vis_rays), so it is a bake fix. The live visibility fallback is the second suspect and is a renderer question.

### Keys not changed, with reasons

- `gi_baked`: left at its default 1. Setting it to 0 would drop the baked light, which is a quality cut in the sense of the brief, and it is not a look fix.
- `look_saturation`: not raised (blanket saturation is banned). The grade is as in look-r1b.
- `crown_sun_tint` and `grove_r5`: unchanged at 0.3 and on. Rim light on the crowns is already in the scene.
- `sun_r5`: no consumer in nemora_kernels; not used.

## Round 2b: sun position from the terrain (tools/sun_floor.py)

Method, read-only (no GPU, no render, no build). `tools/sun_floor.py` reads `C:/dev/target3-r4/world/world_imp/terrain.pak` and `C:/dev/noema/out/inputs/golden1/scenes/golden.ncam`:

- Pak: directory at 4096 bytes, 24-byte entries (`engine/nemora_world/src/pak.nyn`, `layout.nyn:10-20`). Terrain tiles are class 3, level < 8: 709 tiles, levels 0 to 7 (`loaders_terrain.nyn`, `engine/bake_terrain/src/record.nyn:62, 301-303`). Each blob is a zstd frame whose blocks are all raw (type 0, checked on the blob at 32768). The script decodes raw blocks without a zstd library and refuses any other block type.
- Record: f32 `lo`, f32 `range`, u16 node error, 2 zero bytes, 257^2 u16 heights (`x` fastest), splat, horizon. Height = lo + code / 65535 * range. Tile (l, ix, iz) starts at (ix, iz) * 128 * 2^l, sample spacing 0.5 * 2^l.
- Check: the raster height at the pose-0 position (8268, 8352) is 1026.1 m, and the camera is at y 1028.3, so the eye sits 2.2 m above ground. The pond at (8269.5, 8372) reads 1026.6 m against the 1027 level of the bake.
- Raster: 8 m over the whole 16384 m world (16 MiB), coarse tiles first, finer tiles overwrite.
- Horizon: for each sample point and sun azimuth, the maximum of atan2(h(q) - h(p), t) along the horizontal sun direction (sin az, -cos az) out to 8 km at 8 m steps. Sun direction from `engine/nemora_payloads/src/atmosphere.nyn:87-95`.
- Sunlit: the horizon angle is below the elevation.
- Two sample sets. `floor` is a 32 m grid over a 4 km box around the golden poses, keeping cells with slope < 0.15 and height 990 to 1060 m (1495 points). `view` is every ground hit of a 32 x 18 pixel grid through each of the 33 golden poses, kept if it is floor-class (6660 hits).
- Camera rotation: `golden.ncam` is `[x, y, z, w]`, from the exporter's `Ry(yaw) * Rx(pitch)` (`tools/valley_export/src/world.nyn:129-150`). An earlier `wxyz` guess was wrong and is replaced in the script.
- Run: `joblaunch.exe` (the prebuilt one from `out/compiler/`, read as a launcher only) with a 4 GiB memory cap and a 900 s wall limit, then `python -I`. Result: peak 571 MB, wall 17 s, exit 0.

Limits: the floor set is small (1495 grid points), so the `floor` column is noisy. The `view` column is the better guide to what the golden poses show. Horizon angles come from an 8 m raster with nearest sampling, and the horizon is capped at 8 km.

### Table (tools/sun_table.txt)

Rows: sun azimuth in degrees (0 = -z, 90 = +x). Cell: sunlit fraction of the floor grid / of the view-hit floor, at elevations 6 to 20 degrees.

# sunlit fraction of the valley floor (sun_floor.py). Rows: sun azimuth deg (0 = -z, 90 = +x).
# Columns: elevation deg 6..20 step 2. Cell: floor-grid fraction / view-hit fraction.
az   el6           el8           el10          el12          el14          el16          el18          el20        
0    0.000/0.000   0.000/0.000   0.212/0.186   0.457/0.723   0.606/0.879   0.723/0.912   0.809/0.935   0.866/0.992 
10   0.000/0.000   0.000/0.000   0.020/0.011   0.312/0.277   0.492/0.800   0.658/0.887   0.781/0.929   0.860/0.991 
20   0.000/0.000   0.000/0.000   0.003/0.000   0.167/0.080   0.342/0.231   0.516/0.495   0.705/0.812   0.810/0.961 
30   0.000/0.000   0.000/0.000   0.000/0.000   0.029/0.000   0.174/0.093   0.407/0.271   0.631/0.440   0.722/0.580 
40   0.000/0.000   0.000/0.000   0.000/0.000   0.049/0.008   0.125/0.053   0.219/0.120   0.445/0.242   0.616/0.393 
50   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.001/0.000   0.126/0.038   0.321/0.118   0.497/0.255 
60   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.022/0.002   0.208/0.061   0.413/0.151 
70   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.004/0.000   0.099/0.020   0.299/0.078 
80   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.005/0.000   0.055/0.008   0.211/0.062 
90   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.001/0.000   0.054/0.009   0.188/0.070 
100  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.014/0.008   0.131/0.088 
110  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.039/0.012   0.141/0.070 
120  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.011/0.002   0.076/0.019   0.205/0.121 
130  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.023/0.001   0.178/0.038   0.330/0.170 
140  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.014/0.001   0.185/0.026   0.322/0.147   0.473/0.287 
150  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.119/0.013   0.298/0.097   0.467/0.270   0.593/0.625 
160  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.167/0.042   0.404/0.155   0.605/0.608   0.706/0.789 
170  0.000/0.000   0.000/0.000   0.000/0.000   0.163/0.026   0.396/0.116   0.540/0.516   0.668/0.739   0.742/0.806 
180  0.000/0.000   0.000/0.000   0.000/0.000   0.108/0.014   0.372/0.131   0.542/0.493   0.692/0.693   0.771/0.820 
190  0.000/0.000   0.000/0.000   0.000/0.000   0.019/0.000   0.306/0.083   0.583/0.639   0.707/0.790   0.777/0.828 
200  0.000/0.000   0.000/0.000   0.000/0.000   0.052/0.004   0.263/0.109   0.520/0.647   0.672/0.795   0.751/0.836 
210  0.000/0.000   0.000/0.000   0.000/0.000   0.003/0.000   0.119/0.032   0.349/0.564   0.532/0.746   0.654/0.823 
220  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.030/0.001   0.153/0.367   0.363/0.623   0.515/0.722 
230  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.016/0.043   0.165/0.183   0.373/0.526 
240  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.001/0.000   0.044/0.019   0.203/0.136 
250  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.003/0.000   0.037/0.011   0.126/0.112 
260  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.027/0.005   0.120/0.048 
270  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.021/0.005   0.119/0.041 
280  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.043/0.013   0.166/0.086 
290  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.021/0.012   0.100/0.368   0.232/0.467 
300  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.037/0.063   0.195/0.167   0.348/0.462 
310  0.000/0.000   0.000/0.000   0.000/0.000   0.000/0.000   0.038/0.020   0.172/0.395   0.326/0.638   0.489/0.770 
320  0.000/0.000   0.000/0.000   0.000/0.000   0.019/0.009   0.171/0.552   0.327/0.719   0.520/0.821   0.645/0.924 
330  0.000/0.000   0.000/0.000   0.000/0.000   0.060/0.087   0.347/0.696   0.505/0.806   0.658/0.906   0.777/0.981 
340  0.000/0.000   0.000/0.000   0.070/0.089   0.294/0.259   0.396/0.441   0.599/0.874   0.757/0.956   0.837/0.995 
350  0.000/0.000   0.000/0.000   0.096/0.099   0.417/0.491   0.574/0.881   0.710/0.909   0.807/0.957   0.861/0.994 

### Recommendation

Light and shadow in the reference: the sunlit crown and grass edges are on the left and the trees' shadows fall toward the viewer's right, so the sun is behind the scene and to the left (the boulder's shadow also falls to the right, front). Taking the golden pose 0 view (forward about +z), left is +x and behind is -z, so the reference implies a sun at about az 20 to 40 (sin az positive, -cos az negative). The terrain table shows that cannot light the floor at 14 degrees or below: at az 20 to 40 the view-floor fraction is 0.05 to 0.23 at 14 degrees and 0.12 to 0.50 at 16 degrees.

Choice, with the view-floor fraction in brackets:

- Low golden sun, most floor lit (at 14 degrees): az 0 (0.88), az 350 (0.88), az 10 (0.80). These are back-lit, not side-lit. The trees' shadows fall toward the camera and the grass tips catch the light.
- Low sun with a side component: az 20 at 16 degrees (0.50) or az 350 at 14 degrees (0.88) if the side light can come from the right.
- Reference-like side light (az 30) needs 18 to 20 degrees to light over half the floor (0.44 to 0.58).

Recommended next render (the coordinator's one GPU run, not this agent's): az 0 and az 20 at elevation 14 and 16, the golden-1 poses, same look-r2 values. Compare the trees' shadow direction against the reference first, then the floor's lit fraction in the sheet. Any azimuth change needs a re-bake of the sun (ROUND2.md section 5, with the new azimuth and elevation).

## Round 3 (look-r3.scene) and the ev_comp sign

### Correction: ev_comp darkens

Earlier rounds assumed a higher `ev_comp` brightens. The code says the opposite:

- Metering reads scene-linear luminance: `img_exposure__exposure_histogram` takes `scene_color` (image_exposure_histogram.nyn:70). ev_comp is not in the histogram, so the meter does not see the offset and nothing feeds it back.
- `ev_comp` enters only the stored multiplier: `y = 1 / (1.2 * 2^(ev_c + ev_comp))` (exposure_update.nyn:133, 135).
- The tonemap uses that `y` directly as the exposure: `e := exposure_value(load(exposure, 0), frame.value.ev_comp)` (image_tonemap.nyn:273, 301; image_look.nyn:432), where `exposure_value` returns `ex.y` (image_tonemap.nyn:178-180).
- So the displayed exposure is `scene * 0.18 / l_avg * 2^(-ev_comp)`. A higher `ev_comp` is a smaller multiplier, and the image gets darker.
- The golden1 header agrees with this: its calibration raised `ev_comp` to darken a brighter valley to the hillside's level.

Gate and clamp checks:
- Not gated. `ev_comp = s.scene.ev_comp` is passed unconditionally (frame.nyn:207), unlike the crown keys under `grove_r5`.
- Not cancelled. `ev_c` is clamped to target ±6 (exposure_update.nyn:131), not reached here. In hold frames `dt = 0`, so `ev` stays at the frame-0 snap (exposure_update.nyn:126-130).

### Measured: run 31 (1b) against run 36 (look-r2, ev_comp 0.6)

Mean of the three PNGs in `C:/dev/noema/out/render/<run>/out/`, read with PIL (read-only):

| still | run 31 mean RGB | run 36 mean RGB | lum ratio |
|---|---|---|---|
| 000000 | 53.38 / 59.28 / 49.83 | 40.49 / 45.90 / 41.05 | 0.784 |
| 000004 | 44.97 / 52.12 / 45.85 | 33.14 / 39.62 / 37.46 | 0.771 |
| 000010 | 50.40 / 55.56 / 57.90 | 37.81 / 42.45 / 47.28 | 0.778 |

The +0.6 offset cut the mean by about 0.36 EV. That is less than 0.6 because AgX compresses the highlights and the mean is taken in display space. Per the derivation above, the slope is about 0.6 EV displayed per unit of `ev_comp`.

Two things about the reported "no visible difference": the change is a darkening of about 22% in mean luminance, and the direction was the reverse of the one NOTES assumed.

### Round 3 changes against look-r2

| key | look-r2 | look-r3 | reads (file:line) | why |
|---|---|---|---|---|
| `sun_azimuth_deg` | 98 | 0 | scene.nyn:420; frame.nyn:232 `sun_vec` | Back-light pick from the terrain table (sun_table.txt: az 0, el 14, view floor lit 0.88). |
| `sun_elevation_deg` | 8 | 14 | scene.nyn:421 | As above. |
| `sun_lux` | 290000 | 168000 | scene.nyn:419 sets `w.sun_lux`; atmosphere.nyn:103 `e0 = sun_lux` | Restores the flat-ground direct light of the sun-24 whole: 40700 / sin 14 deg = 168236, so 168000. |
| `ev_comp` | 0.6 | -0.8 | scene.nyn:372; exposure_update.nyn:133 | Negative brightens. Per the slope above, -0.8 gives roughly +0.48 EV displayed against look-r1b (ev 0), about x1.4 in mean. Measured on run 36 once it is rendered. |

No re-bake: `has_light_rt` is off (no `lightRt`), so the baked light path does not run (main.nyn:610). The live radiance clipmap follows the scene sun.

Kept as in look-r2: `haze_density` 1.5, `turbidity` 3, `grade_shadow_*` (blue-violet), `grade_highlight_*` (warm), `look_contrast` 0.3, `look_saturation` 1.5, `grove_r5` 1 and `crown_sun_tint` 0.3.

Sun direction check: at az 0 the horizontal sun direction is (sin 0, -cos 0) = (0, -1), so the sun is behind a camera looking toward +z (atmosphere.nyn:87-95).

### --dump-exposure through render.poses

- The renderer flag exists: `--dump-exposure` (args.nyn:73-74) writes `exposure_<p>.bin` and `metering_<p>.bin` into the out-dir after every frame (main.nyn:1698).
- render.poses does not pass it. `Render.lean` wires only `lightRt`, which becomes `--light-rt` and a read grant (Render.lean:55-71, 240-241). Nothing else from the request reaches the command line.
- To enable it, add a boolean `dumpExposure` next to `lightRt`, emit `--dump-exposure`, and grant a write to the out-dir. That is a Noema change, not a scene change. I did not file a Workgraph task.

## Round 4 (look-r4.scene)

Basis: run 37 (look-r3). Coordinator's PIL means (L): golden-1 59/61/55/65/78, r2 44/37/42/50/62, r3 69/75/79/85/68 for stills 0/4/10/16/28, reference 108.

### What the poses see

Forward vectors from `golden.ncam` (xyzw, world.nyn:129-150), dotted with the sun direction at az 0, el 14 (atmosphere.nyn:87-95, `(cos el sin az, sin el, -cos el cos az)` = (0, 0.242, -0.970)):

| pose | forward | dot with sun |
|---|---|---|
| 0 | (0.05, -0.06, 1.00) | -0.98 (sun behind) |
| 4 | (-0.96, -0.03, -0.29) | 0.28 |
| 10 | (-0.55, -0.11, -0.83) | 0.78 (near the sun) |
| 16 | (-0.07, -0.12, -0.99) | 0.93 (looking into the sun) |
| 28 | (0.89, 0.08, 0.45) | -0.42 |

So the grey wash on poses 10 and 16 is forward scatter and glare: those views look almost into the sun, which is at az 0, el 14 (behind the camera at pose 0, in front of 16).

### Terms that produce the wash, and what was changed

| key | r3 | r4 | reads (file:line) | effect |
|---|---|---|---|---|
| `glare_strength` | 0.7 | 0.3 | scene.nyn:394-395 (`glare_strength` -> bloom.z); image_tonemap.nyn:248-251 `sun_glare`, added at 280 in the exposed linear domain | A soft additive halo at the sun's screen position. It adds the grey over the lake and far valley in poses 10 and 16. |
| `bloom_strength` | 0.10 | 0.05 | scene.nyn (bloom_strength -> bloom.x); image_tonemap.nyn:280 `scale(bl, frame.value.bloom.x)` | Bloom spreads the bright sky and lake highlights over the frame. |
| `haze_density` | 1.5 | 1.2 | scene.nyn:406; atmosphere_common.nyn:523 `sig_f = 1e-4 * tb * fog_d * haze`; atmosphere_froxels.nyn:81 `p_hg = atm_phase_hg(cos_t, 0.6)` | The height fog is forward-scattering (HG g 0.6), so at the sun it is brightest. Less haze lowers the grey over the far valley. 1.2 keeps the near-field and ridge separation that 1.5 gave. |
| `turbidity` | 3 | 2.5 | scene.nyn:401; atmosphere_common.nyn:163 `atm_turb = 0.5 * turbidity` | Turbidity adds aerosol scattering, which whitens the sky. 2.5 gives back some blue; the sun stays low enough for the warmth. |
| `ev_comp` | -0.8 | -1.4 | scene.nyn:372; exposure_update.nyn:133 | Negative brightens (see round 3). See the estimate below. |

Kept from r3: `sun_azimuth_deg` 0 and `sun_elevation_deg` 14 (pose 28 grove is good, and it is unchanged), `sun_lux` 168000, `grade_shadow_*`, `grade_highlight_*`, `look_contrast` 0.3, `look_saturation` 1.5, `grove_r5` 1, `crown_sun_tint` 0.3, `clouds_r3a`, `mist_*`, `meadow_pass2`, `grass_*`.

### Brightness estimate

Measured in round 3: 0.6 of `ev_comp` displayed about 0.36 EV (`look-r3`, see round 3). The move from -0.8 to -1.4 is 0.6, so about +0.36 EV displayed, roughly x1.28 in mean. From the r3 means (69 to 85) that predicts about 88 to 108 against the reference's 108. The r3 means are not a fixed base, because the haze and bloom changes also lower the grey, so the net gain is not yet measured. Check the sky in the sheet for clipping at 255; the metering excludes the top 10 percent of the histogram, so the sky rises by the same factor as the ground and is not held back by the meter.

### Not reachable from scene keys

- Alpenglow on the peaks (item 3): the warm peak tint is `lt_rock_warm_tint` in material_lighting.nyn:282-285, with constants 0.22, 0.06, 0.07 and 0.01 that are not scene keys. The `rock_warm` switch (scene.nyn:346) only turns it on. A warm sky-irradiance term on high terrain would be a kernel change.
- Sky saturation (item 2): `sky_r3_treat` in material_sky_clouds.nyn:59 applies a fixed chroma factor of 1.3. The only scene handle is `sky_r3` (scene.nyn:412-413); turning it off removes the treatment and is not a fix.
- Sun glare shape: `glare_radius` (0.12) is kept. Glare can be cut further only by `glare_strength`, which is already at 0.3.

### Pose 28 (the grove)

Unchanged: the sun direction, the grove keys and the crown keys are the same as r3. The haze and bloom cut lower the far-valley grey, not the near grove, so pose 28 should hold.

## Round 5 (look-r5.scene)

Basis: run 38 (look-r4). Means (L): r4 87/91/93/99/84 for stills 0/4/10/16/28; poses 10 and 16 still flat beige-grey over the lake and far valley, and the sky beige.

### Elimination: every term toward the sun

Pose 16 looks 21 degrees from the sun (dot 0.93). Phase values from HG g 0.6 (`atmosphere_froxels.nyn:81`) and the mist phase `p_mist = 0.5 HG + 0.5 / 4pi` (`atmosphere_froxels.nyn:83`):

| term | where | scene key(s) | value at pose 16 | value at pose 0 (sun dot -0.98) | verdict |
|---|---|---|---|---|---|
| mist in-scatter | `atm_air_mist_r4` with `p_mist` (atmosphere_froxels.nyn:112-113, 146-147); density `atmosphere.value.mist_density` (atmosphere_common.nyn:60) | `mist_density` 0.003 (scene.nyn:403) | p_mist 0.251 (3.2x isotropic 0.080) | p_mist 0.046 | DOMINANT. The sun-facing phase is about 5.4x pose 0's, and the density is about 12x the haze's coefficient (see below). |
| height-fog (haze) in-scatter | `atm_air_mist_r4` / `atm_air_mist` with `p_hg` (atmosphere_froxels.nyn:81, 142-151); `sig_f = 1e-4 tb fog_d haze` (atmosphere_common.nyn:523) | `haze_density` 1.2 (scene.nyn:406), `turbidity` 2.5 (scene.nyn:401) | p_hg 0.423 | p_hg 0.013 | secondary. tb = 1.25, so sig_f is about 1.5e-4 fog_d per m, and the phase weight is 0.42, so about 6e-5 fog_d against the mist's 7.5e-4. fog_d is not read here, so this ratio is an estimate. |
| aerial perspective on terrain | `atm_air_*` path integral of the froxel, shared with haze | as haze | as haze | as haze | secondary, same term as haze |
| mist sun-floor gate (r5 only) | `r5_sun_floor` (atmosphere_froxels.nyn:66; atmosphere_common.nyn:662 `vis_m = sun_floor + (1 - sun_floor) sun_vis`) | `mist_sun_floor`, read only under `mist_r5` (s2 bit 14; scene.nyn:111, 359) | not active: golden1 is mist_r4, so `atm_air_mist_r4` is used (atmosphere_froxels.nyn:145) | not active | Not a lever for this round. Turning `mist_r5` on changes the mist path, and its default floor 0.55 keeps more of the sun term in shadow, so it is not a cut. |
| sun glare | `sun_glare`, additive (image_tonemap.nyn:248-251, 280) | `glare_strength` 0.3 (r4) | halo radius 0.12 of the frame, at the sun's screen position. Pose 16 has pitch -7 degrees and the sun is at +14 degrees, so the sun sits about 21 degrees above the view centre, inside the vertical half-fov of 25.3 degrees (0.885 rad / 2), close to the top edge | none | Reduced in r4; now small. Not the dominant term. |
| bloom | `scale(bl, bloom.x)` (image_tonemap.nyn:280) | `bloom_strength` 0.05 (r4) | spreads the bright sky and lake | none | Small after r4. |
| sky aureole and sun disk | `atmosphere_skyview_*`, Mie forward term in the sky LUT | `turbidity` 2.5 (r4) | the sky at 21 degrees from the sun is bright and whitish | faint | Real, but not scene-cuttable without changing turbidity, which sets the warm sunset as well. Kept. |
| cloud forward scatter (silver lining) | `cl_r3a` sun-side phase, cumulus at `cloud_base` 1900 to `cloud_top` 3000 (scene.nyn:414-416) | `cumulus_coverage` 0.42 | the top of pose 16's frame | none | Contributes to the sky's grey. Kept: the reference has pink-lit cumulus. Halving coverage is the next lever if the sky stays grey. |
| lake specular sheet | `water_surface` 1, `water_sky` 1 (scene.nyn: water_surface key) | `water_surface` | a glint needs the view ray at the sun's mirror elevation (-14 degrees); pose 16 looks at -7 degrees, so only the GGX tail reaches it | none | Small. Turning the water off is a quality cut, so it is not used. |
| grass and tree backlight | kernels, not sky | `foliage_light`, `grass_bounce` | foreground only | | Not the sheet's grey. |

Conclusion: the mist in-scatter dominates. Its sun-facing phase is 5.4x pose 0's, and the mist's density is the largest sun-scattering coefficient in the scene. The change is `mist_density` 0.003 to 0.0015. Mist stays on, so the sun shafts (which need `mist_density` > 0; scene.nyn comment at atmosphere_froxels.nyn:117-119) and the warm mist banks stay.

### Azimuth question

Constraint: the valley floor is lit (view fraction at least 0.8) only with the sun at az 350 to 10 at 14 degrees (0.80 to 0.88), or at az 330 to 0 at 16 degrees (0.81 to 0.91), from the sun_table.txt. Those azimuths put the sun almost on the look-down-valley axis.

Pose-16 horizontal forward is (-0.07, -0.998). The sun horizontal direction (sin az, -cos az) dotted with it:

| az | dot with pose 16 (horizontal) | floor view fraction, el 14 |
|---|---|---|
| 0 | 0.998 | 0.88 |
| 10 | 0.97 | 0.80 |
| 330 | 0.90 | (el 16: 0.81) |

For side light at pose 16 the dot has to be near 0, which is az about 86 or 266. The table has the floor at 0.00 there at elevations up to 14 degrees (the view fraction at az 90 is 0.00 to 0.01 for el 6 to 18). So the floor cannot be both lit and side-lit at these elevations.

Decision: keep the sun at az 0 and el 14. Pose 0 and pose 28 are sun-behind and unchanged, and the floor stays lit. The look-down poses face the sun, so the cut has to come from the in-scatter term (above), not from moving the sun.

### look-r5 changes against look-r4

| key | r4 | r5 | reads | why |
|---|---|---|---|---|
| `mist_density` | 0.003 | 0.0015 | scene.nyn:403; atmosphere_common.nyn:60; atmosphere_froxels.nyn:112-113, 146-147 | Halves the dominant sun-facing in-scatter. Also halves the sun shafts' strength (they stay on, since the density is still above zero). |

Kept: all other keys as in look-r4.

Risk: the near mist and the warm mist banks on the valley floor are also halved, so the near views (0, 4, 28) may lose some depth. Check them in the sheet.

Not changed: `cumulus_coverage` (the reference has clouds); `turbidity` (sets the sunset warmth); `water_surface` (a quality cut).

## Round 6 (look-r6.scene)

Basis: run 39 (look-r5) and run 40 (look-r5 with haze_density, mist_density, glare_strength and bloom_strength all 0, `look-diag-noatmo.scene`). Means (L), stills 0/4/10/16/28: r5 87.5/89.9/95.1/100.6/83.7; no atmosphere 85.5/82.9/92.6/99.7/79.9. The wash on poses 10 and 16 disappears with the four terms off.

### Re-check of the haze formula

- Altitude: the froxels use `cam_y = cam_floor.y - ground_datum_m` (atmosphere_froxels.nyn:59) and `h = cam_y + mid.y` (line 97), so h is altitude above the datum 700 m. The valley floor at world y 1027 gives h about 327 m.
- Fog density: `atm_fog_density(h) = exp(-h / 1500)` (atmosphere_common.nyn:191). At the floor, fog_d = exp(-327/1500) = 0.80. At 1500 m above the datum it is 0.37.
- Scattering: `sig_f = 1e-4 * tb * fog_d * haze` (atmosphere_common.nyn:523). `tb = atm_turb(turbidity) = 0.5 * turbidity = 1.25` at turbidity 2.5 (line 163). At the floor with haze 1.2: sig_f = 1e-4 * 1.25 * 0.80 * 1.2 = 1.2e-4 per metre.
- Phase: the haze in-scatter uses `p_hg = HG(cos, 0.6)` (atmosphere_froxels.nyn:81). At pose 16 (cos 0.93) that is 0.42, against 0.08 isotropic, and 0.013 at pose 0 (cos -0.98).
- Optical depth along a horizontal view: about 1.2e-4 per metre times the path. Over 3 km that is 0.36, and over 8 km 0.96. So haze is a long-path term over the lake and the far valley, which is where the wash is.
- Mist: `mist_density` 0.0015 per metre (r5). Its phase is `p_mist` = 0.25 at pose 16. Its value per metre is about 12 times the haze's `sig_f` at the floor, but the mist sits in a band `mist_height_m` 70 m with scale 260 m (scene.nyn:404-405). A horizontal path through the band is long, so the mist's optical depth over a few km is well above 1.
- Why halving the mist barely moved the wash: the mist is saturated. Once the optical depth exceeds about 2, its in-scatter fraction is near 1 whatever its density, so halving it changes little. The haze is far from saturated (optical depth below 1), so its phase factor of 0.42 against 0.08 isotropic is what the view sees. That is consistent with the coordinator's diagnostic. It is a reading from the formulas; the mist's band extent over the lake is not measured.

### Changes against look-r5

| key | r5 | r6 | reads (file:line) | why |
|---|---|---|---|---|
| `haze_density` | 1.2 | 0.4 | scene.nyn:406; atmosphere_common.nyn:523 | Haze is the prime suspect. At 0.4, sig_f at the floor is 4e-5 per metre, so the optical depth over 3 km is 0.12: a faint blue aerial perspective on the far ridges, with the forward glow cut by a factor of 3. |
| `mist_density` | 0.0015 | 0.0005 | scene.nyn:403; atmosphere_froxels.nyn:112-113, 146-147 | Kept low. Still above zero, so the sun shafts stay on (atmosphere_froxels.nyn:117-119), and the warm banks remain at about a third of r5. |
| `glare_strength` | 0.3 | 0.15 | scene.nyn:394-395; image_tonemap.nyn:248-251, 280 | Modest, as asked. |
| `bloom_strength` | 0.05 | 0.03 | scene.nyn bloom_strength; image_tonemap.nyn:280 | Small, as asked. |

Kept from r5 and r4: `turbidity` 2.5 (scene.nyn:401; it sets the sky's aureole and the warm sun), `sun_azimuth_deg` 0, `sun_elevation_deg` 14, `sun_lux` 168000, `ev_comp` -1.4 (scene.nyn:372), `grade_*`, `look_contrast` 0.3, `look_saturation` 1.5, `grove_r5` 1, `crown_sun_tint` 0.3, `clouds_r3a`, `cumulus_coverage` 0.42, `water_surface` 1.

### The sky aureole

The beige top of the sky at pose 16 is separate from the four terms above. It is the Mie forward term in the sky LUT, and `turbidity` controls it (`atm_turb`, atmosphere_common.nyn:163). It is not changed in this round, because turbidity also sets the warm sunset. If the sky stays beige after r6, the next step is a turbidity cut (2.5 to 2.0), which is a sky-only lever to test on its own.

### What to look for in the render

- Far ridges: blue distance without a beige wash (haze 0.4).
- Lake and far valley: the glow should be gone, with a little mist left in the valley.
- Near poses (0, 4, 28): little change expected, since their haze term is small.

## Round 7 (look-r7.scene)

Basis: run 41 (look-r6). The into-sun views (2, 6, 10, 12, 16) still have a bright beige-white sheet over the lake and far valley, less than r5 but clear. Run 40 (all four terms at 0) was clean.

### The change

`look-r7` is `look-r6` with `mist_density = 0` and `haze_density` 0.4 kept. That isolates the mist, since everything else is the same.

### How the mist is distributed (atmosphere_mist.nyn, atm_mist_r4, active under golden1's `mist_r4`)

The density for a point is `d0 * vfac * prof * patch * near` (atmosphere_mist.nyn:117-125), where `d0` = `mist_density`:

- **Hollow factor** `vfac = smoothstep(40, 160, depth)` (line 109-110). `depth` is the mean ground height on a 600 m ring minus the ground under the point. A point in a hollow with at least 160 m of rise around it gets the full factor. The lake sits in the valley's low point, so `vfac` is 1 over the lake and the open floor beside it. A point on open floor, with the ring level with it, has `depth` near 0, so `vfac` is 0 there.
- **Height above ground** `hag` and the profile `prof = (0.6 + 0.4 exp(-hg/t0)) (1 - smoothstep(0.8 t0 kk, 2 t0 kk, hg))` (lines 119-120): a bank of thickness `top_end = 2 t0 kk`, with `t0 = mist_height_m` = 70 m (scene.nyn:404) and `kk` in 0.75 to 1.25 from noise. So the mist is 105 to 175 m thick over the lake, not a thin layer.
- **Noise patch** `patch = 0.1 + 1.4 smoothstep(0.3, 0.7, n)` (line 121). It breaks the bank into patches with gaps between them.
- **Distance** `near = 0.02 + 0.98 smoothstep(150, 900, dist)` (line 122). Mist is thin near the camera and full beyond 900 m, so the far lake gets the whole density.

So the lake pools mist for two reasons: the hollow makes `vfac` 1, and the far-field `near` factor makes it full. The far lake is exactly the sheet the coordinator sees. The thickness is set by `mist_height_m`, and the density by `mist_density`.

The mist is also cut off at the top only where `hag` exceeds `top_end`, so the sheet is a bank 100 to 170 m above the lake, not the whole sky.

### What mist = 0 loses

- The valley mist banks: the warm banks at the foot of the walls, and their sunlit tops (`hg`, the tint in the in-scatter).
- The sun shafts. They are on only with `mist_density > 0` (atmosphere_froxels.nyn:117-119, `shafts := mist_density > 0 & (!valley | mist > 0)`).
- The near mist that gives depth to the foreground. Near views lose their soft grey at the bank bases.

The haze (`haze_density` 0.4) is kept, so the blue distance stays.

### Levers if mist stays on

Keys in the code that thin the far-lake sheet without removing the banks:

| key | value | reads | effect |
|---|---|---|---|
| `mist_height_m` | 70 (r6) | scene.nyn:404; atmosphere_mist.nyn:119-125 | Sets `t0`. A lower value (40) gives banks 60 to 100 m thick, so less column over the lake. Keep it positive: the sign of this key selects the r4 path (atmosphere_froxels.nyn:106-107). |
| `mist_r5` (s2 bit 14) with `mist_wall_floor` | off in golden1; default 0.25 | scene.nyn:108-111, 359; atmosphere_froxels.nyn:64 | Under `mist_r5` the open floor keeps only 0.25 of the mist density away from the walls ("the fraction of the density the open floor keeps away from walls"), and the banks sit at the foot of the walls. This is the key that targets an open-floor sheet. It changes the path to `atm_air_mist_r5` (atmosphere_froxels.nyn:139-141), with `mist_sun_floor` default 0.55 (line 66). |
| `mist_bank_k` | 0.6 default | scene.nyn:110; atmosphere_froxels.nyn:65 | Scales the bank height. |

The hollow threshold 40 to 160 m and the distance ramp 150 to 900 m are constants in the kernel, not keys, so they cannot be tuned from the scene.

### Recommended next step (round 8, not this one)

Turn `mist_r5` on with the default `mist_wall_floor` (0.25) and `mist_density` back to 0.0005. That leaves the warm banks at the wall feet and cuts the open-floor sheet to a quarter. It is a path change, so judge it as its own whole against r7.

### Other notes

- `turbidity` 2.5 and the sky beige: unchanged in this round; the sky aureole is separate.
- Sun, exposure, grade, grove and crown keys are as in r6.

## Round 8 (look-r8.scene)

Basis: run 42 (look-r7, mist 0, haze 0.4). The into-sun white sheet is gone. Left: the beige sky toward the sun; the lake's sun specular as a white blob in poses 18 and 32; flat grey side walls.

### The change against look-r7

| key | r7 | r8 | reads | why |
|---|---|---|---|---|
| `mist_r5` | off | 1 | scene.nyn:358 (s2 bit 14); atmosphere_froxels.nyn:108 and 140 select `atm_air_mist_r5` ahead of the r4 path | Moves the mist to the wall feet. |
| `mist_wall_floor` | (default 0.25) | 0.25 | scene.nyn:433 -> frame r5_a.y; atmosphere_froxels.nyn:64 (`r5_wall_floor`) | Stated explicitly: the open floor keeps this fraction of the density. |
| `mist_density` | 0 | 0.0005 | scene.nyn:403 | Mist back on at the r6 value. The shafts come back (`mist > 0`, atmosphere_froxels.nyn:117-119). |

Kept from r7: `haze_density` 0.4, `turbidity` 2.5, `glare_strength` 0.15, `bloom_strength` 0.03, `mist_height_m` 70, `mist_scale_m` 260, `sun_azimuth_deg` 0, `sun_elevation_deg` 14, `sun_lux` 168000, `ev_comp` -1.4, and the rest of golden1 as in r6. `mist_r4` stays on in the file (its sign encodes the r4 height word, atmosphere_froxels.nyn:106-107), but under `mist_r5` the r5 branch is taken first (line 139), so r4 has no effect there.

### What r5 mist puts at the wall feet, and where the open floor ends

From `atm_mist_r5` (atmosphere_mist.nyn:132-175). For a point, with `hc` the ground under it and `gmax` the highest of the four coarse ring heights 600 m away:

- **Hollow gate** `vfac = smoothstep(40, 160, depth)` (line 159), `depth` = ring mean minus `hc`. Mist exists only where the point sits at least 40 m below its surroundings, and is full at 160 m. Open floor with a level ring has depth near 0, so it gets **no** mist from this gate.
- **Wall factor** `wall = smoothstep(120, 420, gmax - hc)` (line 166). It is 0 where the highest ring point is less than 120 m above the ground, and 1 at 420 m.
- **Foot factor** `foot = wall_floor + (1 - wall_floor) * wall` (line 167): 0.25 on the open floor, 0.625 where a wall stands 270 m above the ground (`wall` 0.5), 1.0 at 420 m and beyond.
- **Bank**: `kk = (0.75 to 1.25 by noise) * bank_k`, with `bank_k` 0.6 (`mist_bank_k` default, atmosphere_froxels.nyn:65). So the bank is `top_end = 2 * 70 * kk` = 63 to 105 m thick, and the early-out is at `2.5 * 70 * 0.6` = 105 m above the ground.
- **Distance**: clear within 200 m of the camera, full beyond 1200 m (lines 145, 175).

So the open floor ends where the rim (the highest ring point) rises above about 120 m: below that the foot is 0.25. The banks lie against walls that stand 270 m or more above the ground. The lake's own numbers were not measured, so I cannot say whether the lake's hollow passes the 40 m gate. The render will show it.

Two differences from r4 that change the look, not only the thickness:

- `mist_sun_floor` default is 0.55 under r5 (atmosphere_froxels.nyn:66, `vis_m`, atmosphere_common.nyn:662), against 0.12 under r4 (atmosphere_common.nyn:628). The mist's sun term keeps more of its strength in shadow, so the shaded mist is brighter than in r4. Set `mist_sun_floor` in the scene (scene.nyn:111, r5_a.w) to 0.12 if the shaded banks read too bright. Not set in r8.
- The near clear zone grows from 120 m to 200 m, and full density starts at 1200 m instead of 900 m.

### Lake specular in poses 18 and 32 (not in r8)

- The glint is a GGX lobe on the rippled normal: `glint_k = lt_ggx_d(nh, a2) * lt_smith_vis(nl, cos_i, a2) * fg * nl` (water_surface.nyn:505-512). It is switched off when the reflected ray hits a wall (`ssr.hit`, line 513).
- **Roughness is a constant**: `a2 := 0.0016` (water_surface.nyn:511), so the GGX alpha is 0.04. With the standard GGX distribution (`lt_ggx_d` is at material_lighting.nyn:86; I assumed the standard form, not read), the peak is about 1 / (pi a2) = 199 at the mirror, times the Smith term, times `e_sun`.
- **Clamp is a constant**: `min(glint_k, 400)` (water_surface.nyn:513). The white blob is the clamp region.
- **Scene keys**: none for roughness or the clamp. The only water keys are `water_surface` (scene.nyn:398, 213) and `water_sky` (scene.nyn:347, s2 bit 3). Turning `water_surface` off removes the lake, so it is a quality cut.
- **Recommendation (not in r8)**: add a kernel parameter for `a2` behind a new scene key, and raise it. At alpha 0.1 (`a2` = 0.01) the peak falls by about 6x (1/(pi 0.01) = 32), which spreads the glint instead of clipping it. The clamp of 400 should stay as a guard, not be lowered: lowering it would be a clamp cut. The fix is a roughness key in `water_surface.nyn`, so it needs a kernel change and its own whole-against-whole round.

### What to look for in the render (r8 against r7)

- The valley and lake: the r5 mist should appear only in the hollows and on the wall feet, with the open floor thinned to a quarter.
- Shaded banks: check whether they are too bright (the 0.55 sun floor), and set `mist_sun_floor` to 0.12 if so.
- Poses 18 and 32: the specular blob is unchanged; it is outside this round.
