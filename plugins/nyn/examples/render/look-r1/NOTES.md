# look-r1 notes (WG-6467)

Scene variant `look-r1.scene` is a copy of `out/inputs/golden1/scenes/golden1.scene` (the golden-1 scene; WG-6471 inputs, see plugins/nyn/CUTOVER-INPUTS.tsv).
Eleven values differ, all of them named keys that already exist and are read by the renderer.
`golden1.scene` is untouched, so golden-1 stays identical.

Renderer source: `C:/dev/rho/tools/nemora_render/src/scene.nyn` (key parser, `scene_set`), `frame.nyn`
(per-frame uniform fill), kernels under `C:/dev/rho/tools/nemora_kernels/src`.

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
- `sun_lux = 100000` (scene default, scene.nyn:169); read into `w.sun_lux` (scene.nyn:419); consumed at `C:/dev/rho/engine/nemora_payloads/src/atmosphere.nyn:103`. Not changed.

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

- Baked light: `sun_elevation_deg` is also written into the export's `[[sun_key]]` (`C:/dev/rho/tools/valley_export/src/world.nyn:153`) and the bake reads it (`C:/dev/rho/engine/bake_light/src/sun.nyn:39-40`, `format.nyn:57-58`). The render takes the scene's sun (scene.nyn:16), but any direct light or shadow that was baked at elevation 24 will not match elevation 12. The round must show this on poses 0 and 5. If it shows, the fix is the bake item in ROUND2.md, not a further scene edit.
- Ground low-frequency contrast: the header of golden1 records that 24 was chosen over 30 for ground lowfreq-std (WG-6029). A lower sun changes that metric; record it in the round.
- Exposure: check the band mean after the render before settling `ev_comp`.

## render.sheet plan (one GPU turn, after WG-6448 lands)

1. `render.poses` with `render-request.json` (this directory): the golden-1 poses (`poses-big.jsonl`, 33 keys) on the Noema valley exe, world `out/world-final/world_imp`, scene `look-r1.scene`. Output: PNG content ids and per-pose `gpu_us`.
2. `render.poses` again with the previous whole: the same request with `scene` set to `out/inputs/golden1/scenes/golden1.scene`. This is the previous whole with every round-4 item on. Nothing else changes between the two runs.
3. `render.sheet` over three inputs: the previous whole (step 2), the new whole (step 1), and `out/inputs/reference/valley-target.png`, one row each, with the same pose order. Contact-sheet and judge steps are the trusted analysis steps in `tools/nemora_render/contact_sheet.py` and `tools/nemora_render/judge` (python -I, outside the program sandbox), per `docs/proposals/nyn-port-b.md`.
4. Judge: the new whole is kept if it is closer to the reference on the sky band, the far walls and the shadows, and the lowfreq-std of the ground does not fall below the sun-24 value by more than the round's noise floor. Anything visibly worse goes back as a next-round task, not a per-key ablation.
5. Per the rounds playbook (`C:/dev/rho/docs/playbooks/rounds.md`), no per-key comparison. The only two variants are the previous whole and the new whole.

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
