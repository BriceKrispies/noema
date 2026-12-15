# Raster tool errors

Owner: RAS. Namespaces `dither`, `hw` and the added `palette` codes of `palette-tools.md`. Every code is a value (contracts §16); a refused command changes nothing. Existing `err:palette.*` codes of `errors.md` keep their definition.

| Code | Trigger |
|---|---|
| `err:dither.colour_mode_mismatch` | A dither colour reference of a form the sprite colour mode does not accept (`dither-brush.md` §5) |
| `err:dither.fill_too_large` | `cmd:dither.fill_region` over more than `limit.dither_fill_pixels_max` pixels |
| `err:dither.invalid_name` | A tile name that is empty, longer than the limit or holds a control character |
| `err:dither.invalid_ramp` | A `LevelRamp` whose breakpoints are not strictly increasing in level or leave 0..=255 |
| `err:dither.invalid_ranks` | Tile ranks that are not a permutation of `0..w*h` |
| `err:dither.invalid_size` | A tile width or height outside the tile size limit |
| `err:dither.name_taken` | A tile name already used in the project |
| `err:dither.tile_in_use` | `cmd:dither.tile_delete` of a tile that a brush or setting references, without a replacement |
| `err:dither.tile_limit` | Creating a tile past `limit.dither_tiles_max` |
| `err:dither.tile_not_found` | A `DitherTileRef` that names no tile of the project |
| `err:dither.tile_not_found_replacement` | The replacement tile of `cmd:dither.tile_delete` names no tile |
| `err:hw.invalid_profile` | A hardware profile whose rules are out of range or inconsistent (`hardware-profiles.md` §2) |
| `err:hw.needs_indexed` | A rule or command that needs an Indexed sprite on a sprite of another colour mode |
| `err:hw.no_colour_rule` | `cmd:hw.snap_colours` on a profile with no colour rule |
| `err:hw.no_exact_resolution` | A profile resolution that the sprite size cannot match exactly and the command does not allow resizing |
| `err:hw.no_master_palette` | `cmd:hw.apply` of a profile that has no master palette to load |
| `err:hw.no_profile` | `cmd:hw.apply` or `qry:hw.validate` on a sprite that has no hardware profile |
| `err:hw.profile_builtin` | Updating or deleting a built-in hardware profile |
| `err:hw.profile_in_use` | Deleting a profile that a sprite uses |
| `err:hw.profile_limit` | Creating a profile past `limit.hw_profiles_max` |
| `err:hw.profile_name_taken` | A profile name already used in the project |
| `err:hw.profile_not_found` | A profile id that names no profile |
| `err:palette.anchor_achromatic` | A harmony scheme with a hue rule on an anchor colour whose chroma is 0 |
| `err:palette.cycle_bake_too_long` | `cmd:palette.cycle_bake` that would make more than the frame limit |
| `err:palette.cycle_invalid` | A cycle range that is empty, reversed or outside the palette |
| `err:palette.cycle_limit` | More than `limit.palette_cycles_max` cycles on one palette |
| `err:palette.cycle_needs_indexed` | A colour cycle on a sprite that is not Indexed |
| `err:palette.cycle_none` | `cmd:palette.cycle_bake` of a sprite with no active cycle |
| `err:palette.cycle_not_found` | A cycle id that names no cycle |
| `err:palette.cycle_overlap` | Two enabled cycles whose index ranges overlap |
| `err:palette.cycle_time_invalid` | A cycle period or time outside its range |
| `err:palette.error_too_large` | An optimisation error bound above the allowed maximum |
| `err:palette.invalid_ramp` | A ramp specification outside its ranges (`palette-tools.md` §3) |
| `err:palette.invalid_rules` | Compliance rules outside their ranges or contradicting each other |
| `err:palette.invalid_strength` | A harmonisation strength outside 0..=100 |
| `err:palette.invalid_threshold` | An analysis threshold outside its range |
| `err:palette.locked` | A palette tool applied to a palette that is locked |
| `err:palette.no_policy` | `qry:palette.compliance` with no policy on the sprite and none given |
| `err:palette.not_found` | A palette id that names no palette of the sprite or library |
| `err:palette.optimize_infeasible` | An optimisation target no palette can meet within the error bound |
