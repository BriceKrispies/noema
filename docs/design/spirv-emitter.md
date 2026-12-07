# Design note: SPIR-V from Noema definitions (nyn's kernels)

Task WG-6399 (nyn-port P5, under WG-6236). Direction: the target contract of WG-6288 and the general GPU goal of
WG-6298. The question is whether Noema can produce the SPIR-V modules the valley loads, byte for byte equal to nyn's
own, from the inputs nyn uses, with the general capability in core and nyn's lowering in `plugins/nyn`.

Status is in section 7; the per-module table is section 3 and is regenerated at each landing.

## 1. Inventory: how nyn produces its modules

### 1.1 The pin

| Item | Value |
|---|---|
| nyn checkout | `C:\dev\nyn-consolidate`, stack 2, head `eba54214b` (`stack2/build/summary.txt`) |
| Build script | `C:\dev\nyn-consolidate\stack2\build.sh` |
| Compiler | the release `nyn.exe` the script resolves with `scripts/nyn_bin.py` (`C:\dev\nyn-bin-cache\k-060c0a58999931c910a6cb2242d2719c\nyn.exe`) |
| Kernel program | `tools/nemora_kernels` (package `nyn.package`, `build.nyn`, 109 source files under `src/`, 24,291 lines) |
| Served directory | `stack2/build/spv`: what the golden turn passes to `nemora_render` as `-Spv` (`stack2/gpu_turn.ps1`) |

### 1.2 The pipeline, in nyn's code

```
nyn build tools/nemora_kernels -o nemora_kernels.exe --shader-out build/spv-raw          (203 modules)
python -I tools/nemora_kernels/spv_dir.py build/spv-raw tools/nemora_kernels/ports.json build/spv   (170 + manifest.json)
spirv-val --target-env vulkan1.3 on every raw module                                       (0 failures of 203)
```

1. **Front end.** Source files are lexed, parsed, bound, type-checked and lowered to HIR per function
   (`crates/nyn-hir`: a flat expression arena, locals, a child arena; types are ids into the checker's frozen
   `TypeArena`). A kernel is any function marked `@kernel(.vertex | .fragment | .compute(x, y, z))`; `@contract`
   (D-22) and `@binding(set, binding)` on parameters are read by `modules/nyn-build/src/kernels.rs`.
2. **Reach.** `LowerApi::kernel` (`modules/nyn-lowering/src/spv_emit.rs`) takes the entry body and walks the call
   sites of every body reached, in arena order, asking the build's resolver for the one body each call means (by
   identity, never by spelling; `@device_operation` bodies are emitted in place, not followed). The result is the
   function list: entry first, then callees in first-met order.
3. **Lowering.** One module per kernel, built with `crates/nyn-spirv::Module` (sections, unique types and
   constants, id allocation): `spv_emit.rs` (the post-order walk with an explicit task stack, types, operators),
   `spv_stages.rs` (vertex and fragment entry points), `spv_compute.rs` (compute entry, handles, capabilities),
   `spv_uniform.rs` (std140/std430 blocks, resource reads), `spv_access.rs`, `spv_control.rs` and `spv_domain.rs`
   (structured loops, `if`, `match`, short circuit), `spv_device.rs` (device operations: images, atomics, barriers,
   vector builtins), `spv_division.rs`, `spv_literal.rs`. About 8,000 lines of Rust. No optimiser or external tool
   touches the module: the bytes `LowerApi::kernel` returns are the bytes `nyn build` writes
   (`apps/nyn/src/compile.rs`, "Every `@kernel`'s device module").
4. **Publish.** `<kernel name>.spv` per kernel into `--shader-out`. `spv_dir.py` then copies each module named in
   `tools/nemora_kernels/ports.json` to its Nemora file name (`atm.cloud_refresh__cloud_refresh.spv`, variants as
   `...__p1_i0`, `...__world`) and derives `manifest.json` from the modules (spirv-dis): stage, workgroup size, push
   constant size, bindings.

Every module states SPIR-V 1.3 and generator 0; no `OpName` or debug section is written.

### 1.3 Reconciling the counts

| Number | Meaning |
|---|---|
| 203 | raw modules `nyn build` wrote (`spirv-val ... of 203`): 170 ported kernels plus 33 `fixtures_*`, `memory_*` and `smoke` kernels |
| 170 | ports in `ports.json` at this pin, the modules `spv_dir.py` publishes ("wrote 170 entries") |
| 171 | files in `stack2/build/spv`: the 170 modules and `manifest.json` (a derived JSON file, sha256 `546ad104cd711fb36541cff4b232eec910a0c5408c1088ff246a785fa1957ea9`) |
| 193 | WG-6236's figure. It matches 160 ports plus the 33 fixtures, the state at `2764fb0ea` (2026-12-02); the ports have grown to 170 since (`git log -- tools/nemora_kernels/ports.json`). It is not a count of the golden run |

The modules the valley loads are the 170 of the served directory; the 33 fixtures are never published and no render
loads them. This task's table is the 170 (section 3). `manifest.json` is not SPIR-V; it is a function of the modules
and is listed as a follow-up (section 7).

### 1.4 The inputs of the lowering

The input of `LowerApi::kernel` is, per reached body, a `HirFunction` and the type arena it names, plus the entry's
`KernelShape` (stage, `@binding`s, `@contract`) and the resolver's answers. The 50 source files that hold the 170
kernels import `libraries/gpu/src/kernel.nyn` (2,957 lines across the gpu library) for the device vocabulary: `v4`,
`texel`, `load`, the vector builtins.

**NMIR does not carry this input.** NMIR v2 (`docs/nmir.md` of the `wg-6233` and `wg-6242` checkouts) is the CPU
MIR; its `kernels` section holds each kernel's *finished SPIR-V bytes* (`modules/nyn-build/src/nmir.rs`, `kernels:
Vec<(String, Vec<u8>)>`), which would make "generation" a copy. nyn's own design (`docs/gpu-kernels.md`, D-1) says why
MIR is the wrong input: it has lost the structure SPIR-V needs. The real input is HIR, and nyn has no HIR export. That
is the gap this note's design names (section 5) and the reason the inputs in this slice are written by hand.

## 2. Design

### 2.1 Layers

| Layer | Content | Where |
|---|---|---|
| General (core) | The SPIR-V module model and printer: sections in the specification's layout order, fresh ids, unique types and constants, header, little-endian bytes, instruction reader, opcode and operand numbers. No source language | `codegen/Codegen/Spirv.lean` (`lean.Codegen.Spirv`), beside `Codegen.Code` and the C printer |
| nyn kernel IR | nyn's kernel HIR dump (WG-6404) as Noema data, field for field, with the decoder and the encoder that returns the same bytes | `plugins/nyn/NynPlugin/SpirvKir.lean` |
| nyn lowering | nyn's worklist machine over the dumped bodies: the type, layout and handle declarations (`SpirvArena`, `SpirvState`), the expression steps and operator tables (`SpirvEmit`), structured control (`SpirvControl`), resource reads, storage access and domain operations (`SpirvAccess`), the 114 device operations (`SpirvDevice`), calls, functions, specialisations, entry points and the module (`SpirvLower`) | `plugins/nyn/NynPlugin/Spirv*.lean` |
| Ports and manifest | the file-to-kernel table and the layout entries of `ports.json`; `manifest.json` derived from the generated modules as `spv_dir.py` derives it | `SpirvPorts.lean`, `SpirvManifest.lean` |
| Tool | `noema-spirv khir / gen / manifest / table / inventory / roundtrip` | `plugins/nyn/SpirvGen.lean` (lake exe `noemaspirv`) |

The general layer is what the target contract of WG-6288 needs from a SPIR-V target: the model and printer know
nothing of nyn, so a second front end (another language's kernels) uses them unchanged. Everything nyn-specific is in
the plugin. The core model (`Codegen.Spirv`) is in the ingestible subset of the C emitter
(`docs/design/c-emitter.md`). The plugin's lowering is not: it ports an imperative worklist walk, so it is written as a
state monad over one record (`NynPlugin.Spv.LS`), with fuel in place of recursion that Lean cannot see terminating.
The byte comparison against nyn's modules is its check. The tool runs the compiled definitions; the object path (section
7) would need the lowering rewritten into the subset first.

### 2.2 What byte equality demands of the lowering

The module is a function of the order in which the walk asks for ids. The port keeps nyn's order exactly, and the
byte comparison found no difference on the landed modules, so each of these is confirmed by evidence:

* function ids are allocated first, entry first, callees in first-met order of call sites in arena order;
* `entry_main` declares the `f32` type before anything else, for every stage;
* a value's *type* is declared before its result id, and a constant's type before the constant;
* every ordinary call burns one id (`Compute::instance` allocates an id for each call it does not specialise);
* records are declared deepest first, to eight levels;
* `@contract` leaves float results undecorated and omits the float-controls capability, extension and execution mode;
  otherwise every float `+ - * /` result is decorated `NoContraction`;
* render-stage entry points state SPIR-V 1.3;
* integer shifts by a proved-in-range amount are `OpShiftLeftLogical` and friends, the amount keeping its own type.

A form the port does not lower yet is named (`unported`), never approximated; a refusal nyn itself makes is `refused`.
A kernel with either gets no module and shows as `missing` in the table.

## 3. The modules and the comparison

Status per module, from `noema-spirv table`: `equal` means Noema's bytes have the same sha256 as nyn's. The columns
are the published file, the kernel (`<kernel>.spv` in `--shader-out`), the Nyn source file, the stage, the size in
bytes, the instruction count and nyn's sha256.

| # | File | Kernel | Source | Stage | Bytes | Insts | nyn sha256 | Noema |
|---|---|---|---|---|---|---|---|---|
| 1 | `atm.cloud_refresh__cloud_refresh.spv` | `atm_cloud_refresh__cloud_refresh` | `atmosphere_cloud_refresh.nyn` | compute | 5400 | 311 | `b827b562ce02d8d9443f5633a36ce22a4cc9f4bfeb92b806bbab264ae3ecda93` | equal |
| 2 | `atm.deck_column__deck_column.spv` | `atm_deck_column__deck_column` | `atmosphere_deck_column.nyn` | compute | 19848 | 1112 | `8b281e4e2fb795afe345cdf4fa41101ecf0a69a0c5b152c7e55d13cfc5c300cf` | equal |
| 3 | `atm.froxels__froxels.spv` | `atm_froxels__froxels` | `atmosphere_froxels.nyn` | compute | 101924 | 5442 | `0d06cb7adc3d72720e25dd961093dd01b823cb9b164970111cdf1a1e9ed267f7` | equal |
| 4 | `atm.multiscatter__multiscatter_lut.spv` | `atm_multiscatter__multiscatter_lut` | `atmosphere_multiscatter.nyn` | compute | 16168 | 939 | `5db3715d8f3f3db96cd1ae08a572e710609df9e542e2c4ad0ac305d5144e09a0` | equal |
| 5 | `atm.noise_gen__noise_sum.spv` | `atm_noise_gen__noise_sum` | `atmosphere_noise_gen.nyn` | compute | 15200 | 845 | `14c35693bdb181333233a6c40a99034ea4ce55a3bdf26ba62e77cd762f390deb` | equal |
| 6 | `atm.noise_gen__noise_write.spv` | `atm_noise_gen__noise_write` | `atmosphere_noise_gen.nyn` | compute | 15496 | 860 | `0e63cac1c1d6af1290351d1fc2cd0fff313f4b617d6b831a04cc4e5ae34aff10` | equal |
| 7 | `atm.skysh__skysh_clear.spv` | `atm_skysh__skysh_clear` | `atmosphere_skysh.nyn` | compute | 18812 | 1076 | `91a2d4d675cda34d4d06b9783f3719892d18dc0f4f555cecc7ade6a4f9d2b28a` | equal |
| 8 | `atm.skysh__skysh_full.spv` | `atm_skysh__skysh_full` | `atmosphere_skysh.nyn` | compute | 18812 | 1076 | `c8e3d694e8a1147c81d94d157040aa3aa0613d7165776f04c686767a4a38cd97` | equal |
| 9 | `atm.skyview_clear__skyview_clear.spv` | `atm_skyview_clear__skyview_clear` | `atmosphere_skyview_clear.nyn` | compute | 18596 | 1073 | `6fdf89d095f3672272c0bb5174c274662156b59b3c1cc8e97a20efd501623b57` | equal |
| 10 | `atm.skyview_full__skyview_full.spv` | `atm_skyview_full__skyview_full` | `atmosphere_skyview_full.nyn` | compute | 48312 | 2636 | `81e663077c82ba69a93fcdb19a87baeb3e57fc3abe0cd3ab4ae3102c494b1068` | equal |
| 11 | `atm.transmittance__transmittance_lut.spv` | `atm_transmittance__transmittance_lut` | `atmosphere_transmittance.nyn` | compute | 9444 | 560 | `a0ff28b32cb47cf3581b1e89be0aff6e640bd96f9cfac3998518eaf20223a82e` | equal |
| 12 | `dbg.atm__dbg_atm_deck.spv` | `dbg_atm__dbg_atm_deck` | `atmosphere_debug.nyn` | compute | 10080 | 553 | `3bf90b8c3d91e3b734e180c832e835842b8c4ca3771f5d122117a9f984f3ce30` | equal |
| 13 | `dbg.atm__dbg_atm_froxels.spv` | `dbg_atm__dbg_atm_froxels` | `atmosphere_debug.nyn` | compute | 7200 | 403 | `a5b6553affd3a2626d5475865568eee959db349846bd6424085c5b674a279966` | equal |
| 14 | `dbg.atm__dbg_atm_lut.spv` | `dbg_atm__dbg_atm_lut` | `atmosphere_debug.nyn` | compute | 6676 | 381 | `f6902c5dff963937b496a5f1fbc9ff1c8b15413d5553269519871db0cbe56901` | equal |
| 15 | `dbg.atm__dbg_atm_sky.spv` | `dbg_atm__dbg_atm_sky` | `atmosphere_debug.nyn` | compute | 5172 | 292 | `ac3cb29d4c4f70dce232e5a7e7dfb6b9a97c79800c69b5333a5969e866910c1d` | equal |
| 16 | `dbg.atm__dbg_atm_skysh.spv` | `dbg_atm__dbg_atm_skysh` | `atmosphere_debug.nyn` | compute | 9432 | 546 | `e3b52a69430181229067074b68cd80457a498a7f4872d566ffe293e7098c0008` | equal |
| 17 | `dbg.gi__dbg_gi_disocclusion.spv` | `dbg_gi__dbg_gi_disocclusion` | `gi_debug.nyn` | compute | 8568 | 464 | `7829e55587521a781ef40016b38c5ef03e253d85bc8ecf1d69061c87650c2b2b` | equal |
| 18 | `dbg.gi__dbg_gi_history.spv` | `dbg_gi__dbg_gi_history` | `gi_debug.nyn` | compute | 8980 | 490 | `35699a62567c9c3ed59e56c544634a31022f2ad7035d086bfa82ef851538a5b4` | equal |
| 19 | `dbg.gi__dbg_gi_indirect.spv` | `dbg_gi__dbg_gi_indirect` | `gi_debug.nyn` | compute | 4188 | 227 | `9f2314efe32e2750f3362874f554bebaa737329743a3aac3471bffbc4aa3ea77` | equal |
| 20 | `dbg.gi__dbg_gi_normal.spv` | `dbg_gi__dbg_gi_normal` | `gi_debug.nyn` | compute | 10212 | 571 | `b6c3619fabeaea413d8db3415d6933ab53e28416fed9f2ac3c43631a158712fd` | equal |
| 21 | `dbg.gi__dbg_gi_raw.spv` | `dbg_gi__dbg_gi_raw` | `gi_debug.nyn` | compute | 4864 | 264 | `2baece0388d0e997ea2446c2999a75af3abdac6ceaa8f1b5dceedfa5c12f0e42` | equal |
| 22 | `dbg.gi__dbg_gi_rcm_geometry.spv` | `dbg_gi__dbg_gi_rcm_geometry` | `gi_debug.nyn` | compute | 22224 | 1231 | `890fcc7512338441302b1380dc4fe48fe536b1fd8d4146e080ba815eaec3f2d3` | equal |
| 23 | `dbg.gi__dbg_gi_rcm_level.spv` | `dbg_gi__dbg_gi_rcm_level` | `gi_debug.nyn` | compute | 26096 | 1411 | `7b32b45ea7f26dee31eb0bd2a8329ebab1a59382b898d6a562078009831c7062` | equal |
| 24 | `dbg.gi__dbg_gi_rcm_openness.spv` | `dbg_gi__dbg_gi_rcm_openness` | `gi_debug.nyn` | compute | 24788 | 1347 | `9c7c34c5df2d4fc1523832bb0d05757c302a85dc405739692db8f335694c1f0d` | equal |
| 25 | `dbg.gi__dbg_gi_rcm_radiance.spv` | `dbg_gi__dbg_gi_rcm_radiance` | `gi_debug.nyn` | compute | 31040 | 1676 | `39be33c0d62be5f2131e395000166125f5e5664ee49f06c9490535fdebfff8a6` | equal |
| 26 | `dbg.gi__dbg_gi_rcm_sun.spv` | `dbg_gi__dbg_gi_rcm_sun` | `gi_debug.nyn` | compute | 20152 | 1126 | `b7cff69a9ac58155ff3ef2d10fc218b36a55a34416ab502b06a0d3012b3f0f91` | equal |
| 27 | `dbg.gi__dbg_gi_visibility.spv` | `dbg_gi__dbg_gi_visibility` | `gi_debug.nyn` | compute | 7236 | 394 | `65b8b391c6f505a7cb6dd5c36f7c5d242fc26d994e889575d2b85033d1e650b1` | equal |
| 28 | `dbg.ter__debug_ter.spv` | `dbg_ter__debug_ter` | `terrain_ter_debug.nyn` | compute | 32596 | 1825 | `a7be7d848ae799ce62ad8c4efcfd8aeafe271873a6403e4c1652f529d59d6b23` | equal |
| 29 | `dbg.vg__dbg_vg.spv` | `dbg_vg__dbg_vg` | `geometry_vg_debug.nyn` | compute | 22428 | 1232 | `4bb2ddf8693a4efb32a839ec7bf4f8579e6a2fac3eef14c0a049450ffb11ee3d` | equal |
| 30 | `gi.atrous__gi_atrous_1.spv` | `gi_atrous__gi_atrous_1` | `gi_atrous.nyn` | compute | 25680 | 1429 | `ce3c77ce2acde51920dcf9869ea6f41f2d020ebae28d425605d5480a5e4a99af` | equal |
| 31 | `gi.atrous__gi_atrous_2.spv` | `gi_atrous__gi_atrous_2` | `gi_atrous.nyn` | compute | 25692 | 1430 | `a00cc94c3fb3f1e28edd90c71f1300fa178d0892c5e0c7b2cd80a1146812f337` | equal |
| 32 | `gi.downsample__gi_downsample.spv` | `gi_downsample__gi_downsample` | `gi_downsample.nyn` | compute | 7228 | 379 | `57f0037f0b9441ac22d95068c02f66e7e1a90e594741d95cfc6d05e388fb8ab5` | equal |
| 33 | `gi.fill_agg__rcm_fill_agg_cull.spv` | `gi_fill_agg__rcm_fill_agg_cull` | `gi_rcm_fill_agg.nyn` | compute | 15828 | 864 | `c02b96661a4ba2c410ef68ebbb0e9fcff46ca5ca1112eb1ddf1324691a003e2d` | equal |
| 34 | `gi.fill_agg__rcm_fill_agg_splat.spv` | `gi_fill_agg__rcm_fill_agg_splat` | `gi_rcm_fill_agg.nyn` | compute | 33952 | 1930 | `64f41dafd4f64e4c02c5ea00fc12b484c28f0aed251f52ff69190ab82e54ab79` | equal |
| 35 | `gi.fill_geom__rcm_fill_classify.spv` | `gi_fill_geom__rcm_fill_classify` | `gi_rcm_fill.nyn` | compute | 16932 | 939 | `3881576e355f2ec776142ad5391d73d6f1e78b148e81a82f0bc14afd83c5126b` | equal |
| 36 | `gi.fill_geom__rcm_fill_cull.spv` | `gi_fill_geom__rcm_fill_cull` | `gi_rcm_fill.nyn` | compute | 20392 | 1127 | `6968c9c2b7e4c69f92e39d14fcae0efac83b05e50f7ee4bd9899186022a6ab85` | equal |
| 37 | `gi.fill_geom__rcm_fill_occupied.spv` | `gi_fill_geom__rcm_fill_occupied` | `gi_rcm_fill.nyn` | compute | 9044 | 543 | `1423cb06fa8d496fa374b3b889979805bc069f19f93a2ba81a7e19bc788237f3` | equal |
| 38 | `gi.fill_geom__rcm_fill_reset.spv` | `gi_fill_geom__rcm_fill_reset` | `gi_rcm_fill.nyn` | compute | 2396 | 146 | `08149b4e692bf7324ca9d21c6786106a806ddfe06a84ed470d616042d1df56bc` | equal |
| 39 | `gi.fill_geom__rcm_fill_resolve.spv` | `gi_fill_geom__rcm_fill_resolve` | `gi_rcm_fill.nyn` | compute | 33564 | 1858 | `669cd3ca0ad6e6db0bc3bfb503f126980086d8ce61121bceb447baeb26557c6b` | equal |
| 40 | `gi.fill_geom__rcm_fill_splat.spv` | `gi_fill_geom__rcm_fill_splat` | `gi_rcm_fill.nyn` | compute | 55496 | 3114 | `6b9194e1edd6fabe7a419ca4ea65a584495a79cab9b2fded469148720ff1b11d` | equal |
| 41 | `gi.ssgi__gi_ssgi.spv` | `gi_ssgi__gi_ssgi` | `gi_ssgi.nyn` | compute | 101432 | 5387 | `9b47fe55e4d6709fd8c7f0182c37c64be5efdd342f4224693bf4c0645aabbd5f` | equal |
| 42 | `gi.sun__rcm_sun.spv` | `gi_sun__rcm_sun` | `gi_rcm_sun.nyn` | compute | 30924 | 1679 | `449fa18e51f42a33ff4323e0c11232575df02186c6f0ebee712d164e58e6fa9b` | equal |
| 43 | `gi.temporal__gi_temporal.spv` | `gi_temporal__gi_temporal` | `gi_temporal.nyn` | compute | 26536 | 1456 | `81e55fd0a93c13aeea921e8fd75d5177de134f2f2a21c13e61b00a9b9d3fd09e` | equal |
| 44 | `gi.update__rcm_commit.spv` | `gi_update__rcm_commit` | `gi_rcm_update.nyn` | compute | 12476 | 725 | `3a6a118de0086f3a288f25b71f2b7ff63444da6693f303ce23b3f819b849b087` | equal |
| 45 | `gi.update__rcm_gather.spv` | `gi_update__rcm_gather` | `gi_rcm_update.nyn` | compute | 87148 | 4800 | `067cf6638091970d8902095454e950fb6211b30e555d33b279ba4fb9f847a93e` | equal |
| 46 | `gi.update__rcm_select.spv` | `gi_update__rcm_select` | `gi_rcm_update.nyn` | compute | 22820 | 1324 | `26b11643b33111d7cb2895e62e9e86d7a3f56ede8b9d7312edf1887d5b0a55e4` | equal |
| 47 | `gi.upsample__gi_upsample.spv` | `gi_upsample__gi_upsample` | `gi_upsample.nyn` | compute | 17420 | 942 | `01852e8bfdc071666d4a85a33c36f9c99c3dedf40955c7dae629c40805c5d639` | equal |
| 48 | `img.bloom__bloom_down.spv` | `img_bloom__bloom_down` | `image_bloom.nyn` | compute | 7152 | 373 | `c538fa92e130ed1a2813ab780b110d10d067e39bdc0f5874e2ad9986753f471a` | equal |
| 49 | `img.bloom__bloom_prefilter.spv` | `img_bloom__bloom_prefilter` | `image_bloom.nyn` | compute | 9688 | 506 | `8445eadeccaf062fd64ad1676c84c987a0a3bfe68467886e8d32431acd67cc83` | equal |
| 50 | `img.bloom__bloom_up.spv` | `img_bloom__bloom_up` | `image_bloom.nyn` | compute | 8888 | 451 | `f7797c125034ecb5712bc65a5fcf2487132f05c33402f468848678a56f25c768` | equal |
| 51 | `img.exposure__exposure_histogram.spv` | `img_exposure__exposure_histogram` | `image_exposure_histogram.nyn` | compute | 5252 | 290 | `623964b2191b5e94b7037003571400aa4a659165ca8703af11af503ffcae7ea9` | equal |
| 52 | `img.exposure__exposure_update.spv` | `img_exposure__exposure_update` | `exposure_update.nyn` | compute | 8868 | 496 | `9962e81f2ec83b597a04dd1b9615b8f6bef63c1c530631bf0db55b4284979bc7` | equal |
| 53 | `img.light__img_light.spv` | `img_light__img_light` | `gi_light.nyn` | compute | 83676 | 4700 | `a81854692b2244bdcbf8e82a3541391d5b5d0240162daa317b790e8856f168c0` | equal |
| 54 | `img.look__look_fs.spv` | `img_look__look_fs` | `image_look.nyn` | fragment | 102988 | 5549 | `5cbfe091696895f2a20e7d4ae6b4116a5b8cb33de4294f8888ba5abac8dd882c` | equal |
| 55 | `img.taa__img_taa.spv` | `img_taa__img_taa` | `image_taa.nyn` | compute | 33688 | 1763 | `848f0ee1e5c320acfc885fce2cbed996be9caba4c7966956cd8145d2bcf91863` | equal |
| 56 | `img.taa_debug__dbg_taa_disocclusion_fs.spv` | `img_taa_debug__dbg_taa_disocclusion_fs` | `image_taa_debug.nyn` | fragment | 32560 | 1691 | `7688c30400ed0df5e2b5baf34e692e50f0fd9da79465e92d4fb7f11616b98d8d` | equal |
| 57 | `img.taa_debug__dbg_taa_history_weight_fs.spv` | `img_taa_debug__dbg_taa_history_weight_fs` | `image_taa_debug.nyn` | fragment | 30508 | 1586 | `65ec53a7ce565a411799d41bc94201552e924807b275d52fb50912aa934ef1bb` | equal |
| 58 | `img.taa_debug__dbg_taa_jitter_fs.spv` | `img_taa_debug__dbg_taa_jitter_fs` | `image_taa_debug.nyn` | fragment | 8912 | 502 | `2f50506f791727645b705d687648a58a1f1e95d8740d66f0e6059affc20af24d` | equal |
| 59 | `img.taa_debug__dbg_taa_motion_fs.spv` | `img_taa_debug__dbg_taa_motion_fs` | `image_taa_debug.nyn` | fragment | 7440 | 413 | `31ebc7621621f023242f333bf47d68287fc702958e0417b4fe5070ad5755b373` | equal |
| 60 | `img.taa_debug__dbg_taa_reactive_fs.spv` | `img_taa_debug__dbg_taa_reactive_fs` | `image_taa_debug.nyn` | fragment | 32076 | 1666 | `bb24a76c90fd4f0f661509171155b5d7b869f9a0f404e00ea1db5d6723878df2` | equal |
| 61 | `img.taa_debug__dbg_taa_vs.spv` | `img_taa_debug__dbg_taa_vs` | `image_taa_debug.nyn` | vertex | 984 | 62 | `2739023e948a27b601131f39ff94982332a7e3110a52b544011e76f6725ead7e` | equal |
| 62 | `img.tonemap__fullscreen_vs.spv` | `img_tonemap__fullscreen_vs` | `image_tonemap.nyn` | vertex | 980 | 62 | `c3508b2f5bfd8e83efb7e0c61a330182e610a4a037b325efa76f65881b67c7ec` | equal |
| 63 | `img.tonemap__tonemap_fs.spv` | `img_tonemap__tonemap_fs` | `image_tonemap.nyn` | fragment | 26296 | 1378 | `d5c7de2dd083aac241c35d7e3b1e95cd772797f73f893916895ea00a288ee211` | equal |
| 64 | `img.tonemap__tonemap_metering_fs.spv` | `img_tonemap__tonemap_metering_fs` | `image_tonemap.nyn` | fragment | 16584 | 887 | `5007417bc36d37acdf655ad8ca7205003300070be4f386d25271298b3ef42f62` | equal |
| 65 | `imp.select__select_main.spv` | `imp_select__select_main` | `geometry_impostor.nyn` | compute | 21484 | 1216 | `0c57d018ed0151e426f738faf2c539c8b4d7425ae55f60b30601c08ea55b7b45` | equal |
| 66 | `imp.select__select_order.spv` | `imp_select__select_order` | `geometry_impostor.nyn` | compute | 7588 | 458 | `05df1d3fe18f5141dce4a2a056592628e82043acadb946e5b848849e2a502c16` | equal |
| 67 | `imp.select__select_reset.spv` | `imp_select__select_reset` | `geometry_impostor.nyn` | compute | 1820 | 113 | `fd74a63a581728cafd87199b81f6d5ab6d90b1cbb6b95843ea20fb71053286c7` | equal |
| 68 | `mat.resolve.terrain__resolve_terrain__world.spv` | `mat_resolve_terrain__resolve_terrain__world` | `terrain_ter_resolve.nyn` | compute | 163096 | 8711 | `6227b844167892773b3111a6138e4105804cb0311733068393aa6d8b4c55ecdc` | equal |
| 69 | `mat.resolve__debug_mat_alpha__world.spv` | `mat_resolve__debug_mat_alpha__world` | `material_mat_debug.nyn` | compute | 81520 | 4417 | `2973b8f9a49510efe8f831757bfca4ff848fec9b271b024810ab7d6dec08f263` | equal |
| 70 | `mat.resolve__debug_mat_id__world.spv` | `mat_resolve__debug_mat_id__world` | `material_mat_debug.nyn` | compute | 81520 | 4417 | `387db7a799bfb3af50597d0ad206cf890709058b939581ae773ab72dd2693b8a` | equal |
| 71 | `mat.resolve__debug_mat_mip__world.spv` | `mat_resolve__debug_mat_mip__world` | `material_mat_debug.nyn` | compute | 81520 | 4417 | `646155e6ff63950bb3a4e1ced29ff8542a35f489691ed4ba28e54c40bffbe89f` | equal |
| 72 | `mat.resolve__debug_vis_payload__world.spv` | `mat_resolve__debug_vis_payload__world` | `material_resolve.nyn` | compute | 6724 | 381 | `2770de5027af0a213bf8837e8931d1d8366f54de2bc70d1dd2774a43f28eef62` | equal |
| 73 | `mat.resolve__debug_vx_coverage__world.spv` | `mat_resolve__debug_vx_coverage__world` | `material_mat_debug.nyn` | compute | 81520 | 4417 | `4c54531a36bf77d192acab32838ccf454f43af9cfdd1f2b282135d6fdb12bd85` | equal |
| 74 | `mat.resolve__resolve_grass__world.spv` | `mat_resolve__resolve_grass__world` | `material_resolve.nyn` | compute | 195736 | 10450 | `db3b8757a0f6b9f436f3a875bff18fb87750f810ca4d56a4d1ad8058f5d617ec` | equal |
| 75 | `mat.resolve__resolve_opaque__world.spv` | `mat_resolve__resolve_opaque__world` | `material_resolve.nyn` | compute | 176552 | 9501 | `cdae63147b4ff0a02e01497de38867543078b39f030a27643e30636067cc8a3e` | equal |
| 76 | `mat.resolve__resolve_opaque_bk__world.spv` | `mat_resolve__resolve_opaque_bk__world` | `material_resolve.nyn` | compute | 201792 | 10775 | `91bf032e3415241020852bf2b582a3b29325d4dca829f9fd1d09e53fe8adff5b` | equal |
| 77 | `mat.resolve__resolve_opaque_imp__world.spv` | `mat_resolve__resolve_opaque_imp__world` | `material_resolve.nyn` | compute | 123600 | 6610 | `7992ff75b594e5263ab35c872f17c7675419b5e0e91b3300d8cfa8c08153f2a7` | equal |
| 78 | `ras.hw.masked__raster_hw_masked_fs__p1.spv` | `ras_hw_masked__raster_hw_masked_fs__p1` | `geometry_raster_hw_masked.nyn` | fragment | 10280 | 582 | `52dd383c52f1ff1db2e47b990825db148a10bd2f4b11ddc7f3d45ff782e9ad3f` | equal |
| 79 | `ras.hw.masked__raster_hw_masked_fs__p2.spv` | `ras_hw_masked__raster_hw_masked_fs__p2` | `geometry_raster_hw_masked.nyn` | fragment | 10280 | 582 | `3b4beafd37658ceddf9edb3562280425d0239d349b3f29c038e227b6f1236472` | equal |
| 80 | `ras.hw.masked__raster_hw_masked_vs__p1.spv` | `ras_hw_masked__raster_hw_masked_vs__p1` | `geometry_raster_hw_masked.nyn` | vertex | 26348 | 1514 | `9c1a7f5ca3264e8919b134222c0853ba092d1f66a59ab0a796304edeae799bfa` | equal |
| 81 | `ras.hw.masked__raster_hw_masked_vs__p2.spv` | `ras_hw_masked__raster_hw_masked_vs__p2` | `geometry_raster_hw_masked.nyn` | vertex | 26348 | 1514 | `9c1a7f5ca3264e8919b134222c0853ba092d1f66a59ab0a796304edeae799bfa` | equal |
| 82 | `ras.hw__raster_hw_fs.spv` | `ras_hw__raster_hw_fs` | `geometry_raster_hw.nyn` | fragment | 6684 | 382 | `83e36548b25da432b965d7f697e90bd0065212f5600c60be717382b9a0116922` | equal |
| 83 | `ras.hw__raster_hw_setup__p1.spv` | `ras_hw__raster_hw_setup__p1` | `geometry_raster_hw.nyn` | compute | 18428 | 1104 | `9b1ac30a43799dcb9bb23533f7eded5cc3065b59a3aadd49551279ef965a45c7` | equal |
| 84 | `ras.hw__raster_hw_setup__p2.spv` | `ras_hw__raster_hw_setup__p2` | `geometry_raster_hw.nyn` | compute | 18428 | 1104 | `4e7ef3e76234c24dcca2d1ed596ee9953db7199d4f60e48caaecf6ff9abae539` | equal |
| 85 | `ras.hw__raster_hw_vs.spv` | `ras_hw__raster_hw_vs` | `geometry_raster_hw.nyn` | vertex | 23756 | 1380 | `04de5f7ba8bc4c9703d47b4c27e5b99d2c1c6d20e79b0fe8d7ba9387f6262782` | equal |
| 86 | `ras.imp__raster_imp_fs.spv` | `ras_imp__raster_imp_fs` | `geometry_impostor.nyn` | fragment | 21676 | 1177 | `ac315fc88c995a1711d318eb254ef365e762ff8ffd1e0c0b4b9e8291074d6b92` | equal |
| 87 | `ras.imp__raster_imp_vs.spv` | `ras_imp__raster_imp_vs` | `geometry_impostor.nyn` | vertex | 12688 | 736 | `5b452b85b854693336a1f50f36aa72a26edc1707504ec9a2170be824e484b123` | equal |
| 88 | `ras.sw__raster_sw__p1.spv` | `ras_sw__raster_sw__p1` | `geometry_raster_sw.nyn` | compute | 56900 | 3243 | `236ee54898cc33df332bd7020f4da212d20e5ae9ae89171ed3ec23cd7da37e83` | equal |
| 89 | `ras.sw__raster_sw__p2.spv` | `ras_sw__raster_sw__p2` | `geometry_raster_sw.nyn` | compute | 56900 | 3243 | `c3a70686b1b11e78300710d7c291544c97d65f0f8f8b905462e1954b545073a2` | equal |
| 90 | `ras.voxel__raster_voxel__p1_agg0.spv` | `ras_voxel__raster_voxel__p1_agg0` | `geometry_raster_voxel.nyn` | compute | 79416 | 4394 | `5590c661321d12432683d7476921f8ecf8805a8cc76dd0dda980afeb5e63cf50` | equal |
| 91 | `ras.voxel__raster_voxel__p1_agg1.spv` | `ras_voxel__raster_voxel__p1_agg1` | `geometry_raster_voxel.nyn` | compute | 79416 | 4394 | `9760cb76469e8102b3e732689dd909acda6bbbdf04828f3be749153282521a2f` | equal |
| 92 | `ras.voxel__raster_voxel__p2_agg0.spv` | `ras_voxel__raster_voxel__p2_agg0` | `geometry_raster_voxel.nyn` | compute | 79416 | 4394 | `f934924db2f955d789dc07205c747b9854b9fe2748c8a97db2b2fd4694b85aaf` | equal |
| 93 | `ras.voxel__raster_voxel__p2_agg1.spv` | `ras_voxel__raster_voxel__p2_agg1` | `geometry_raster_voxel.nyn` | compute | 79416 | 4394 | `2ad979e66b19df606c2ed8925c35223b3b2caa30f65bfedfecced74dd14bc0c6` | equal |
| 94 | `stream.patch__stream_patch.spv` | `stream_patch__stream_patch` | `geometry_stream_patch.nyn` | compute | 5528 | 333 | `68c9e7e592d85d422c1ee370b2450184558714911e942942f3e8f58097afe348` | equal |
| 95 | `ter.cut__ter_balance.spv` | `ter_cut__ter_balance` | `terrain_ter_cut.nyn` | compute | 18284 | 1082 | `47e8f8b8470ce9ffd84ab0b6b68ecc29539e0642f0584303c2ab779ad22facab` | equal |
| 96 | `ter.cut__ter_emit.spv` | `ter_cut__ter_emit` | `terrain_ter_cut.nyn` | compute | 5444 | 332 | `849f65e5a750b780efb03198a28d38d037f8f62e6df8cf732438b0fa3c33df0c` | equal |
| 97 | `ter.cut__ter_emit_order.spv` | `ter_cut__ter_emit_order` | `terrain_ter_cut.nyn` | compute | 7160 | 435 | `01f18ee92bcfb0f67f81ea4934ea043159ab3310eb546672c832d0d9a0ccffe3` | equal |
| 98 | `ter.cut__ter_select_deferred.spv` | `ter_cut__ter_select_deferred` | `terrain_ter_cut.nyn` | compute | 23996 | 1315 | `28a6905942098b54beadb5063826bcec3059cd0d30d99becd4aa8efcb6aa1bab` | equal |
| 99 | `ter.cut__ter_select_p1.spv` | `ter_cut__ter_select_p1` | `terrain_ter_cut.nyn` | compute | 33272 | 1871 | `baf6f16f4a0b20d1b1265f9fd05bcaa5a4d655734287cbaa6c641ba549abcf3b` | equal |
| 100 | `ter.cut__ter_select_p2.spv` | `ter_cut__ter_select_p2` | `terrain_ter_cut.nyn` | compute | 3760 | 215 | `9bc5e347cffad260156c1e817a3465f1f0eab25b0e2f6ed7fd61fb72f1d005be` | equal |
| 101 | `ter.raster__ter_raster_fs.spv` | `ter_raster__ter_raster_fs` | `terrain_ter_raster.nyn` | fragment | 2768 | 157 | `3592944e8c5ddbf4658a7af8530f6192636c1426b9f21c8e746b5d67738e8958` | equal |
| 102 | `ter.raster__ter_raster_vs.spv` | `ter_raster__ter_raster_vs` | `terrain_ter_raster.nyn` | vertex | 18000 | 1029 | `35ad1ec5a8daa9d6275e5d97ad9e9389d41d22d209b26e4a08cf64d874572faf` | equal |
| 103 | `ter.rvt_feedback_reduce__ter_rvt_feedback_reduce.spv` | `ter_rvt_feedback_reduce__ter_rvt_feedback_reduce` | `terrain_ter_feedback.nyn` | compute | 6980 | 398 | `7ffef6941bcee41fcbe0061231b01d4116db833a64e695cd74ff729e93a65744` | equal |
| 104 | `ter.rvt_render__ter_rvt_render.spv` | `ter_rvt_render__ter_rvt_render` | `terrain_ter_rvt.nyn` | compute | 63208 | 3315 | `3007b8014e13159992b8c7d70b419119280dc672ee31e766e0f932cf5539c5f5` | equal |
| 105 | `veg.debug__debug_veg__world.spv` | `veg_debug__debug_veg__world` | `vegetation_grass_debug.nyn` | compute | 16392 | 899 | `c30fac7ad69f70bb140260378890d060c14e83dcfb8a949ea35ec3ae78c24c28` | equal |
| 106 | `veg.grass_compute__veg_grass_args__world.spv` | `veg_grass_compute__veg_grass_args__world` | `vegetation_grass_compute.nyn` | compute | 2948 | 177 | `48bfd94e20a782374020b13ae01f54d161ec558af11d5cf3b1fc8147a46c2118` | equal |
| 107 | `veg.grass_compute__veg_grass_gen__world.spv` | `veg_grass_compute__veg_grass_gen__world` | `vegetation_grass_compute.nyn` | compute | 27204 | 1523 | `c307740fb55e367e7f2050264c3715cb0724b58e8bd4e1bb399a30814c07b682` | equal |
| 108 | `veg.grass_compute__veg_grass_scan__world.spv` | `veg_grass_compute__veg_grass_scan__world` | `vegetation_grass_compute.nyn` | compute | 14608 | 871 | `fcfa47bed95778270528295a17fe010997f74dbc215cb7a17538397da810fe41` | equal |
| 109 | `veg.grass_compute__veg_grass_tiles__world.spv` | `veg_grass_compute__veg_grass_tiles__world` | `vegetation_grass_compute.nyn` | compute | 33732 | 1898 | `a14990cf991c49120da6adae2252d915300e29783ae1bfdda5797b9659e6be3b` | equal |
| 110 | `veg.grass_raster__grass_raster_fs__world.spv` | `veg_grass_raster__grass_raster_fs__world` | `vegetation_grass_raster.nyn` | fragment | 5600 | 309 | `2c739f21028e43550acec37144c4acbdf1dd6f05f5cc30f05a49a3459f86eeeb` | equal |
| 111 | `veg.grass_raster__grass_raster_vs__world.spv` | `veg_grass_raster__grass_raster_vs__world` | `vegetation_grass_raster.nyn` | vertex | 58888 | 3253 | `2a9cc9e7b47d61fa82cd4a7ad98a68614f477588ffcc43e6e8d2dab2a9e8220a` | equal |
| 112 | `vg.hzb__hzb_mip0.spv` | `vg_hzb__hzb_mip0` | `geometry_hzb.nyn` | compute | 3660 | 200 | `865f3a9eef6e5651c2f3add64029150236b990f5bc25e97bb8a2f24fd84ed95a` | equal |
| 113 | `vg.hzb__hzb_reduce.spv` | `vg_hzb__hzb_reduce` | `geometry_hzb.nyn` | compute | 4480 | 225 | `58134f7b1c46033a559aa1914c4981b367087ef39b955b5f02e4d5a0a6959254` | equal |
| 114 | `vg.order__bsum__p1.spv` | `vg_order__bsum__p1` | `geometry_vg_order.nyn` | compute | 6796 | 419 | `64a56eaca8a24bd04bc501a4315aaf941cdd945203b522d00a79731fc217343b` | equal |
| 115 | `vg.order__bsum__p2.spv` | `vg_order__bsum__p2` | `geometry_vg_order.nyn` | compute | 6796 | 419 | `2e8628e5dca081a348ee488f6b629605076c7a79daa8ccc7f66c240a96d91f2a` | equal |
| 116 | `vg.order__count__p1.spv` | `vg_order__count__p1` | `geometry_vg_order.nyn` | compute | 16080 | 1003 | `b541a4eeb723722e7edb12155ef952722ce090bb54dafb75960ac3554b70562e` | equal |
| 117 | `vg.order__count__p2.spv` | `vg_order__count__p2` | `geometry_vg_order.nyn` | compute | 16080 | 1003 | `dce967905e8478a4d6200e0aee1b5b179dd376885aef0d13baf79360c9952e85` | equal |
| 118 | `vg.order__offs__p1.spv` | `vg_order__offs__p1` | `geometry_vg_order.nyn` | compute | 9636 | 593 | `a9077e80e2bf54695a2adaa99f31a720d76e93e7f5d200f056138dc8a374b743` | equal |
| 119 | `vg.order__offs__p2.spv` | `vg_order__offs__p2` | `geometry_vg_order.nyn` | compute | 9636 | 593 | `4663b954bdba4b45b0697ff6a7ae98f1bf04a094187b430fb40812aa1e9b3880` | equal |
| 120 | `vg.order__place__p1.spv` | `vg_order__place__p1` | `geometry_vg_order.nyn` | compute | 22840 | 1359 | `6019b0dffaf279806ec0eec57ea331370dc372e77bb61891faaef22a412877bf` | equal |
| 121 | `vg.order__place__p2.spv` | `vg_order__place__p2` | `geometry_vg_order.nyn` | compute | 22840 | 1359 | `5befd3dec0470c5d0bc815867c93b6387bf1f00b5470e93a70bc124505c1fdc7` | equal |
| 122 | `vg.traverse__stream_append__p2_i0.spv` | `vg_traverse__stream_append__p2_i0` | `geometry_vg_traverse.nyn` | compute | 5948 | 347 | `266f4418f61289ee35ec8d94cc9cb94d61e2a66437ad3a0b0eabaf23974d5b0b` | equal |
| 123 | `vg.traverse__trav_cells__p1_i0.spv` | `vg_traverse__trav_cells__p1_i0` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `73623cc3f5da38dc48e586e4c76cdc4ab63359a528329bacd0ee5972008d95b2` | equal |
| 124 | `vg.traverse__trav_cells__p1_i1.spv` | `vg_traverse__trav_cells__p1_i1` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `476b482acda04508aa350d47772ecfe355786a834e5acef28a07659a10facbe5` | equal |
| 125 | `vg.traverse__trav_cells__p1_i2.spv` | `vg_traverse__trav_cells__p1_i2` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `74f2f35ba85a1c40ca99e83f86dc3ab739f9359235f3b1088595bf7717c5a4a8` | equal |
| 126 | `vg.traverse__trav_cells__p1_i3.spv` | `vg_traverse__trav_cells__p1_i3` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `6e8c0649a045bb8a3e73acce2c6dfa81600c7ac2d99058fb7b7a47e053f74a60` | equal |
| 127 | `vg.traverse__trav_cells__p1_i4.spv` | `vg_traverse__trav_cells__p1_i4` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `ad5a2374de916708c048a36d18c0249c8a4cd0de927ff1dc18c09285b92772f9` | equal |
| 128 | `vg.traverse__trav_cells__p1_i5.spv` | `vg_traverse__trav_cells__p1_i5` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `a3f445fd0ad20f56c79763b4a623bbfe463eab127d79e51632da9e093ab7dcd6` | equal |
| 129 | `vg.traverse__trav_cells__p1_i6.spv` | `vg_traverse__trav_cells__p1_i6` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `1a55d647b6e737560ecf2bfb8869c98a114c8c05b43b1f6e101715fdfb2aa61c` | equal |
| 130 | `vg.traverse__trav_cells__p1_i7.spv` | `vg_traverse__trav_cells__p1_i7` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `f07235ed948e35b10be48208551a3d6ce32513058f7f11f303065bd8ec8f3508` | equal |
| 131 | `vg.traverse__trav_cells__p1_i8.spv` | `vg_traverse__trav_cells__p1_i8` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `84200233bbb808949bb758dd7d6b3b04da40e05d8f5fc8c9433c37361ea4fedf` | equal |
| 132 | `vg.traverse__trav_cells__p1_i9.spv` | `vg_traverse__trav_cells__p1_i9` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `b474ac91dfe32ce9c96bac92818b3188a649bece0750d81f604d128c25936405` | equal |
| 133 | `vg.traverse__trav_cells__p2_i0.spv` | `vg_traverse__trav_cells__p2_i0` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `a2089acec234747d756749645ec970519f6e5c3bc75df2656d5fd98ead0abb70` | equal |
| 134 | `vg.traverse__trav_cells__p2_i1.spv` | `vg_traverse__trav_cells__p2_i1` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `0cc3b643db390f2bd76a0632e1cb2bdf98b769717e721e4dd0a34fedc157aa5b` | equal |
| 135 | `vg.traverse__trav_cells__p2_i2.spv` | `vg_traverse__trav_cells__p2_i2` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `00129aca98cdcaa56014c59cd1fb9f7e4060074b7a5a034a53cb6b65cbe23c1b` | equal |
| 136 | `vg.traverse__trav_cells__p2_i3.spv` | `vg_traverse__trav_cells__p2_i3` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `60a01363724316f35721ca51c1a4624ae6bf10a6642240cc2325a260002d7ff6` | equal |
| 137 | `vg.traverse__trav_cells__p2_i4.spv` | `vg_traverse__trav_cells__p2_i4` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `ab2820144ac3e7cb91a11ec0ddd295707c4f0e5109391d25e16fb3dda598e67c` | equal |
| 138 | `vg.traverse__trav_cells__p2_i5.spv` | `vg_traverse__trav_cells__p2_i5` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `e1ee3c4d7fa1ee57b9b8f1e243cee2d55d8ab61de306d2bf5aa898df201d61a5` | equal |
| 139 | `vg.traverse__trav_cells__p2_i6.spv` | `vg_traverse__trav_cells__p2_i6` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `14d79065379ef27612cd8a98638a6f4d368f01c59fdcea00f2474fbedb5d0f06` | equal |
| 140 | `vg.traverse__trav_cells__p2_i7.spv` | `vg_traverse__trav_cells__p2_i7` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `fc4b688e8d664c82b00a5e47b7dd7f3c0a3cbe3cb2e708ef6efba4938b337639` | equal |
| 141 | `vg.traverse__trav_cells__p2_i8.spv` | `vg_traverse__trav_cells__p2_i8` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `74df058b9be9ff15ed3dff02dc3f55871368ee942f0a515384e1761efe05d891` | equal |
| 142 | `vg.traverse__trav_cells__p2_i9.spv` | `vg_traverse__trav_cells__p2_i9` | `geometry_vg_traverse.nyn` | compute | 78384 | 4308 | `f71d68393b9c2dd2e36feb12844f7a31afad31d95976321f9f2f6da6ac8819b7` | equal |
| 143 | `vg.traverse__trav_instances__p1_i10.spv` | `vg_traverse__trav_instances__p1_i10` | `geometry_vg_traverse.nyn` | compute | 50288 | 2797 | `bed857e137a29bc42ae6bd032a30ccff0b753c78532f3e36e2804cbadad2969e` | equal |
| 144 | `vg.traverse__trav_instances__p2_i10.spv` | `vg_traverse__trav_instances__p2_i10` | `geometry_vg_traverse.nyn` | compute | 50288 | 2797 | `85cb933cd6b2cbfeeea010a3b8d131050105757f6f3d29f9aeeaee091041231e` | equal |
| 145 | `vg.traverse__trav_nodes__p1_i11.spv` | `vg_traverse__trav_nodes__p1_i11` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `2a5baa95c0c3e79d451edeecab3a1fc56efbfe3cc6659c4f088260da51cff566` | equal |
| 146 | `vg.traverse__trav_nodes__p1_i12.spv` | `vg_traverse__trav_nodes__p1_i12` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `c99d0c7132a07dc596119b9898f5f83fd4582128c18174c5e390b25263ebdb6c` | equal |
| 147 | `vg.traverse__trav_nodes__p1_i13.spv` | `vg_traverse__trav_nodes__p1_i13` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `70fc89a81ad45a4cc5d07d64c9c2815bbb31c20b91414b75de25253f2649efc1` | equal |
| 148 | `vg.traverse__trav_nodes__p1_i14.spv` | `vg_traverse__trav_nodes__p1_i14` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `7ab2209b50dc5e52b0ddb14641c173cb21b255384a40bc3abb90daf20280c025` | equal |
| 149 | `vg.traverse__trav_nodes__p1_i15.spv` | `vg_traverse__trav_nodes__p1_i15` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `d8eb77591708c33a0afed939be55632e0c365593a48b92ab408836f46767b29b` | equal |
| 150 | `vg.traverse__trav_nodes__p1_i16.spv` | `vg_traverse__trav_nodes__p1_i16` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `90e6934bb4c34454e1950d2eba004c1fc52736fee169cf2fcb03c47adeb18071` | equal |
| 151 | `vg.traverse__trav_nodes__p1_i17.spv` | `vg_traverse__trav_nodes__p1_i17` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `002db8c7efac031efd2782b939656d06b1344047e7fae6c8dadabb9fd9349ec1` | equal |
| 152 | `vg.traverse__trav_nodes__p1_i18.spv` | `vg_traverse__trav_nodes__p1_i18` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `bab3534571f15b7b7e31c3295a3510aa7eda7ab0c2074a3de0a3361ec6323f66` | equal |
| 153 | `vg.traverse__trav_nodes__p1_i19.spv` | `vg_traverse__trav_nodes__p1_i19` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `793bd3224f264fadf7e4d643971ff007e31b901205d1329d70ac8ac3437a9898` | equal |
| 154 | `vg.traverse__trav_nodes__p2_i11.spv` | `vg_traverse__trav_nodes__p2_i11` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `1bb7abc48c7daee470a02fa6deb3538125a3aacc1b3463b1748e445c2a9705d6` | equal |
| 155 | `vg.traverse__trav_nodes__p2_i12.spv` | `vg_traverse__trav_nodes__p2_i12` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `5bbc44ed34552599eab587b86cb07fb1b20a1cba9eb892f917185e685ebd98d1` | equal |
| 156 | `vg.traverse__trav_nodes__p2_i13.spv` | `vg_traverse__trav_nodes__p2_i13` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `dd2d45d1fcc25d8837f8ce657777f7ef06f65bea7b0890387bb5fd652e8f764d` | equal |
| 157 | `vg.traverse__trav_nodes__p2_i14.spv` | `vg_traverse__trav_nodes__p2_i14` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `34a9b8554da9a4a25543f117106190e99a0793fef232d61c3b7e35a074b6f1d6` | equal |
| 158 | `vg.traverse__trav_nodes__p2_i15.spv` | `vg_traverse__trav_nodes__p2_i15` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `6208635eebc43de56871355bc7cbe77e4a0cb18bfc2a0badc9ded7cf9ca97531` | equal |
| 159 | `vg.traverse__trav_nodes__p2_i16.spv` | `vg_traverse__trav_nodes__p2_i16` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `51dec694d91734228db75f42db8d4c0305800b51b5dad2e69d93566742b47546` | equal |
| 160 | `vg.traverse__trav_nodes__p2_i17.spv` | `vg_traverse__trav_nodes__p2_i17` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `5421ba527306c9215cd896f4c0766099e36e6d0ca923f2e31b7b858cc9a89f8a` | equal |
| 161 | `vg.traverse__trav_nodes__p2_i18.spv` | `vg_traverse__trav_nodes__p2_i18` | `geometry_vg_traverse.nyn` | compute | 53940 | 2998 | `9295d9430fe8294a69e296c422d8e7a2623226c8c0b741b194118cb1192cd774` | equal |
| 162 | `vg.traverse__trav_nodes__p2_i19.spv` | `vg_traverse__trav_nodes__p2_i19` | `geometry_vg_traverse.nyn` | compute | 53924 | 2997 | `f0296dba18251ce99f196ab8a02116997aec1e2058029562624fa2fadabbd5a0` | equal |
| 163 | `vg.traverse__vg_cell_state__p1_i0.spv` | `vg_traverse__vg_cell_state__p1_i0` | `geometry_vg_traverse.nyn` | compute | 22024 | 1219 | `7a851350c4da98093c56c4e20287b95c3fbbdbdebbc0921d8dddcb9025e86426` | equal |
| 164 | `vg.traverse__vg_cull__p1_i0.spv` | `vg_traverse__vg_cull__p1_i0` | `geometry_vg_traverse.nyn` | compute | 82556 | 4517 | `4f4a85a7299f13d5edb779e4de5540c2e5e30160ded023d2911c5ecc29dcf162` | equal |
| 165 | `vg.traverse__vg_cull__p2_i0.spv` | `vg_traverse__vg_cull__p2_i0` | `geometry_vg_traverse.nyn` | compute | 82556 | 4517 | `31c545a7b8cf8a2aac9d8663d9717861e0357ad2b76c1793a0bbc97ea8b96b02` | equal |
| 166 | `vg.traverse__vg_finalize__p1_i0.spv` | `vg_traverse__vg_finalize__p1_i0` | `geometry_vg_traverse.nyn` | compute | 13552 | 837 | `ef275965d5065cf6dc1217402fa17a712169efa4a7e9c5f38b646fd3e82701af` | equal |
| 167 | `vg.traverse__vg_finalize__p2_i0.spv` | `vg_traverse__vg_finalize__p2_i0` | `geometry_vg_traverse.nyn` | compute | 13552 | 837 | `3e27a4309d92199b4adec4e26bfe8af2788da9c7b4832bad09a22646d3f3800d` | equal |
| 168 | `vg.traverse__vg_route__p2_i0.spv` | `vg_traverse__vg_route__p2_i0` | `geometry_vg_traverse.nyn` | compute | 14900 | 870 | `3fb45f391ee6e483eaa33e541e6edc5b85a0e92ab1ecafbf29deb9982cc15b10` | equal |
| 169 | `vg.traverse__vg_seed__p1_i0.spv` | `vg_traverse__vg_seed__p1_i0` | `geometry_vg_traverse.nyn` | compute | 4392 | 258 | `bfb3512aac8ced17c000605da0a7be2335438526843786e469116c0f89245d47` | equal |
| 170 | `water.surface__water_surface.spv` | `water_surface__water_surface` | `water_surface.nyn` | compute | 56772 | 3118 | `0c3c74e0a5ab6683218f2e951c99ef1653daa4178a9effd23a4e7d3ff455bf53` | equal |

Total: 170 modules, 6744148 bytes. Byte-identical from Noema: **2 / 170**.

## 4. The comparison command

```
lake build noemaspirv noemasandboxdemo
S=.lake/build/bin/noema-sandbox-demo.exe ; X=.lake/build/bin/noema-spirv.exe
K=$PWD/out/khir ; R=C:/dev/nyn-consolidate/stack2/build/spv ; O=$PWD/out/spirv-gen
$S $X --grant-r $K --mem 8000000000 --wall 600000 -- khir $K/k.nkhr
$S $X --grant-r $K --grant-w $O --mem 8000000000 --cpu 1500000 --wall 1500000 -- gen $K/k.nkhr $O
$S $X --grant-r $O --grant-w $O --mem 8000000000 --cpu 1500000 --wall 1500000 -- manifest $O
$S $X --grant-r $R --grant-r $O --mem 4000000000 --cpu 600000 --wall 300000 -- table $R $O
```

(paths as the sandbox wants them, Windows form.) `khir` decodes the dump and requires the re-encoding to be identical;
`gen` lowers every kernel that has a published file and writes it; `manifest` writes `manifest.json` from the
modules in the directory; `table` prints one line per module of nyn's directory, `file <TAB> nyn sha256 <TAB> Noema
sha256 <TAB> equal | different | missing`, then the `manifest.json` line and the counts (`equal N / 170`); its exit
status is 0 only at 170 of 170 with an equal manifest. `inventory` prints file, kernel, bytes, instruction count and
sha256 of nyn's modules, and `roundtrip` decodes every module with the Noema reader and prints it again with the Noema
printer. The tools only read and write files; they run through the sandbox runner with the directories granted.

`scripts/spirv-compare.sh` runs the four steps above through the sandbox with the 8 GiB cap, against nyn's directory and an output directory (default `out/spirv-gen`, the one the renders load), and exits 0 only at 170 of 170 with an equal manifest. It needs `NOEMA_KHIR_DUMP` set to the kernel HIR dump. WG-6487 ran it at `255f0d3`: all 170 were already equal before any change.

Round trip at this pin: **170 of 170** modules decode and print again to the same bytes (the general layer's printer
and reader agree with nyn's modules, including the largest at 201,792 bytes).

## 5. The input gap, and what closes it

The comparison is only worth what its inputs are worth. The kernels in `SpirvModules.lean` are written by hand from
the Nyn source, the way a front end would produce them, and judged by nyn's bytes. That proves the lowering (its id
order, type order and operator choices) on those inputs; it does not prove the front end, and a hand-written
description of a 100 KB kernel is not an input anybody should maintain. The two ways to get the real input:

1. **A HIR dump from nyn** (one flag on `nyn build`, like `--emit-nmir`, writing each kernel's reached bodies, their
   expression arenas, locals and the type arena in a canonical byte form). The KIR types are shaped to take it field
   for field, so the dump needs a decoder in `plugins/nyn` and nothing else. nyn is read-only for this task: the
   dump is a nyn-side change.
2. **The Lean front end** (WG-6236's second criterion), which produces the same arena from the Nyn source.

Either way the kernels' source text and the gpu library must be in the input set, which is why `libraries/gpu` is
part of the inventory.

## 6. Landing log

Each landing is a commit whose message carries the per-module table; this list is the same record.

| Landing | Modules equal | Commit |
|---|---|---|
| General layer, KIR, vertex lowering, the two fullscreen-triangle vertex kernels | 2 / 170 | see `git log --grep WG-6399` |
| Decoder of the kernel HIR dump (re-encodes to identical bytes) | n/a | see `git log --grep WG-6399` |
| Whole lowering from the dump: every stage, resources, control, saturating conversions, device operations, specialisation; `manifest.json` | 170 / 170, manifest equal | see `git log --grep WG-6399` |

The table of the last landing is `docs/design/spirv-table.tsv` (file, nyn sha256, Noema sha256, verdict).

## 7. What is done and what remains

Done: the inventory; the general SPIR-V model, printer and reader; the decoder and encoder of the kernel HIR dump
(`noema-spirv khir`: 203 kernels, 9,493 bodies, 394,772 expressions, byte-identical re-encoding); the whole lowering
from the dump; `manifest.json` from the generated modules. Result at this pin: **170 of 170 modules equal and
`manifest.json` equal** (`noema-spirv table`). The 33 dumped kernels with no published file are not generated.

Remaining:

1. The object path: ingest `Codegen.Spirv` and the lowering as kernel objects, generate on the reference machine and
   compare with the compiled path as the C emitter does (`noema-cemit-probe`). The lowering is a state monad and not
   in the ingestible subset, so this needs it rewritten (list and `Nat` threading) first.
2. The coordinator's GPU turn for the third criterion: golden-1 still byte-identical with the Noema SPIR-V served as
   `-Spv` (`stack2/gpu_turn.ps1` with the generated directory in place of `stack2/build/spv`).
3. The front end (WG-6236's second criterion) producing the dump's arena from Nyn source, so the input no longer comes
   from nyn's compiler.
