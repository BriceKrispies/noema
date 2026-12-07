# look-r1 notes (WG-6467)

Scene variant `look-r1.scene` is a copy of `C:/dev/nyn-consolidate/golden1/scenes/golden1.scene`.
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

1. `render.poses` with `render-request.json` (this directory): the golden-1 poses (`poses-big.jsonl`, 33 keys) on the Noema valley exe, world `target3-r4/world_imp`, scene `look-r1.scene`. Output: PNG content ids and per-pose `gpu_us`.
2. `render.poses` again with the previous whole: the same request with `scene` set to `C:\dev\nyn-consolidate\golden1\scenes\golden1.scene`. This is the previous whole with every round-4 item on. Nothing else changes between the two runs.
3. `render.sheet` over three inputs: the previous whole (step 2), the new whole (step 1), and `C:/dev/rho/docs/visual/reference/valley-target.png`, one row each, with the same pose order. Contact-sheet and judge steps are the trusted analysis steps in `tools/nemora_render/contact_sheet.py` and `tools/nemora_render/judge` (python -I, outside the program sandbox), per `docs/proposals/nyn-port-b.md`.
4. Judge: the new whole is kept if it is closer to the reference on the sky band, the far walls and the shadows, and the lowfreq-std of the ground does not fall below the sun-24 value by more than the round's noise floor. Anything visibly worse goes back as a next-round task, not a per-key ablation.
5. Per the rounds playbook (`C:/dev/rho/docs/playbooks/rounds.md`), no per-key comparison. The only two variants are the previous whole and the new whole.
