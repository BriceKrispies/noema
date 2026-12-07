# The valley world bake from NMIR (WG-6470)

Noema builds nyn's bake tools from their exported NMIR and runs the bake chain under its sandbox. The world it
writes is byte-identical to the reference world (87 of 87 data files, compared by SHA-256 with
`plugins/nyn/scripts/compare-world.sh`). WG-6468 is the decision; WG-6471 is the cut-over.

## 1. Route

NMIR file -> `noemanynbuild` (plugins/nyn/NynBuild.lean): import as value object `nmir.<name>`; one commit with the
emitter, the value objects and the pinned gcc; one `compile.native` of `lean.NynPlugin.emitSlice` (once per
revision, the revision snapshot is inside the generated source); a sandboxed emit of C; the pinned MinGW gcc (in an
AppContainer) compiles and links with nyn's runtime and effects objects, optional extra objects, and Noema's
entry/broker object (`-Wl,--wrap=main`); then the PE byte check (policy role); then a provenance JSON per tool.

    lake exe noemanynbuild --nmir "" --out ABS_DIR --tool NAME=FILE.nmir ... --runtime O --effects O [--obj O ...] --policy nyn-bake-nyn|nyn-bake

`--out` must be absolute. Outputs are `ABS_DIR/<name>/<name>.exe`, `.c`, `.link.map`, `.exe.pecheck.json`, `.exe.provenance.json`.

## 2. Per tool (nyn objects: policy `nyn-bake-nyn`; NMIR exported by the nyn compiler of WG-6242 over the round-4 sources)

| tool | NMIR sha256 | store object | exe sha256 |
|---|---|---|---|
| valley_export | 6b6567c072b7b7712760d0e901943d8618e091680c0b6597603d1233ab986ece | nmir.valley_export | 79aaf6f2d146a735b5a8deef2db5421b00829d0df71a055d4fb5ea7a0eec1719 |
| bake_assets | a57e50d1b8ba2ababd6e7db248cb25b3b23f86971b3f2595fcddc21f5b18bd21 | nmir.bake_assets | bb575db4be4f706042724f19169672a7552d7582bb4991580a26b3258a76d5e3 |
| world_index_valley | e0f05fd8aac7b91d98e4b32915a1dfb62fb0e8c0468558831c799b3738f13fcf | nmir.world_index_valley | 6b5685f3008d835879727b4b0e1699e008d5bcd2d3291f16f0c941ee59f6b7af |
| bake_textures | 4274d0e8f4d5c045a77f0d6c363ad1c3e74728e7d845d7b109b515272b053f60 | nmir.bake_textures | 383d74f5115afe0b03615f12b37fb695c9d1ece09936b79fbefb51048b033914 |
| bake_placement | 4cbc53ffafdf1e4ab6a5988932fed2b88543d4bb8e8b81767ccf96f929a77cf4 | nmir.bake_placement | 7b55cb0a5e33a7dd6079da36d836ddd6131ad6640fe7ee5fcc703f95ebe8c10c |
| bake_terrain | a14c8db6ddbb23095b6560b53dfbc34ae206b81a44831f2b16f45368677de092 | nmir.bake_terrain | 6cd92e5408383133c9a29a4c2685390c03b7854ad4f3a67c1ab38629958a6872 |
| bake_aggregates | cae6552aadea750a07da96a0ef3994e8608bfd8783b1d152722998d620dbdde0 | nmir.bake_aggregates | 0fb8feea7adc09cc279398cd7e3d0eea268760fe7001ee1ee53a2d34e64286a4 |
| bake_impostor | d0fadd4a6a3f8f53f2908686d90c41edf5a7a82f6b1c90a197264b81d39511b0 | nmir.bake_impostor | 6053e646f0db6e39f6b5dc4452168b9b94da36f020263ccd85ed6054fa3fe109 |
| bake_light (not in the chain) | ca7dd0facb417ac8873f012fc11d4284edd7f53e5b2bb4503cbe8f05be6c16a5 | nmir.bake_light | 6142b50cada75c218ef41d3d342e0250b9a76d7d01e3f944ad8b9e05d1d7a332 |

The store's content ids are in each `<name>.exe.provenance.json`. The two tools without the work executor
(world_index_valley, bake_textures) are also built with Noema's own file effects (policy `nyn-bake`):
world_index_valley b1e830134c47243fcee44c2ac5252a4e418da831641c3b25d59fcfde56909b67, bake_textures
e9fe46f70902b9c1c06045a8b70ace00d0f6712d66a1ff05c1cbbe52cbeea0da.

NMIR identity includes every constant of the bake: a changed constant is a different NMIR sha. The constants live in
the nyn sources (engine/bake_placement/src/kit.nyn, bake.nyn, meadow_landform.nyn, instances.nyn, and others in
engine/bake_terrain and engine/bake_trees); they are not run-time settings and are not listed below.

## 3. Effects

Programs emit Commands. The bake tools use: file_read, file_write, file_write_at, read_pack, write (stdout/stderr),
exit, inspect_reply. Threads (bake_assets, bake_aggregates, bake_impostor) come from nyn's work executor (nyn_work).
No window, input, GPU, clock or network command is used.

Done: nyn's effects object proves the route (all tools, policy `nyn-bake-nyn`: the executor role there still
allows the window and process functions of nyn's object, narrowed only by the work role). Noema's own file and write
executor (`FxFile.lean`, `codegen/runtime/noema_fx_file.c`, `plugins/nyn/runtime/noema_fx_nyn.c`, built by
`plugins/nyn/scripts/build-fx-object.sh` with a no-window stub `noema_win_none.c`) is linked into world_index_valley and
bake_textures under the file-only policy `nyn-bake` (`nynBakeExecutorAllow` in Noema/Pe/Policies.lean: files by handle,
rename, directory search, reader threads, standard streams; no window/GPU/process import). Their worlds are identical
to the nyn-effects run (step 4 textures.pak and step 3 world.idx compared, and the later chain comparison).
Default-deny `--allow-read DIR` / `--allow-write DIR` are consumed by the Noema entry when Noema's effects part is linked;
bake-chain.sh passes them with `--switches` (the output directory and the textures directory only).

Still needed before cut-over (follow-ups, nothing nyn is read at runtime by then):
1. Noema's work executor: the five threaded tools still link nyn's `nyn_work` object.
2. Port nyn's runtime object (`nyn_runtime`: step loop, argument parsing, heap) to a Noema definition; the objects now
   used are nyn's, linked unchanged.
3. The ABI headers (`plugins/nyn/runtime/abi/nyn_*.h`) are vendored copies; they stand until the runtime is ported.
4. Build the five work tools with Noema file effects under `nyn-bake` and rerun the chain with `--switches`; only the two
   tools above are done.

## 4. Sandbox, exceptions

Every bake step ran under `noema-sandbox-demo` (AppContainer + Job Object): `--mem 17179869184`, `--cpu 36000000`, wall limit
3600000 ms, one write grant (the fresh output dir) and, for the texture steps, one read grant; never more than one step at a time.
Peak memory per step (measured): export 122 MB, assets 4.05 GB, index 18 MB, textures 212 MB, placement 177 MB,
terrain 233 MB, aggregates 407 MB, skip15 407 MB, impostor 424 MB.

Exception 1, NMIR export: nyn's compiler could not run inside the sandbox: its child clang/gcc start with a null stdin and
the AppContainer token cannot open the NUL device (error 5 for every spelling). The export ran under
`plugins/nyn/tools/joblaunch.c` (Job Object memory cap and wall limit, no AppContainer). Follow-up: NUL support in the
sandbox (a decision for the owner whether the sandbox should grant it); it affects only the pre-cut-over export.
Exception 2: the compiler used is the release binary of the WG-6242 build run on the round-4 sources (the round-4 compiler has
no `--emit-nmir`); the non-debug LLVM output of both is identical.

## 5. Chain and settings (every flag each tool reads, with nyn source line)

Chain (plugins/nyn/scripts/bake-chain.sh): 01 valley_export, 02 bake_assets, 03 world_index_valley, 04 bake_textures,
05 bake_placement, 06 bake_terrain, 07 bake_aggregates, 08 bake_aggregates skip=15, 09 bake_impostor. Directories export/,
assets/, world/, world_imp/ (hardlinks of world's non-cells files plus the skip=15 cells). Every step passes
`--ticks 1000000000`; the runtime also reads `--heap-cap MIB`, `--workers`, `--threads`, `--fixed-step`, `--events`, `--replay`,
`--record`, `--restore`, `--input-script`, `--record-input`, `--snapshot-at`, `--frame-report[-skip]` (runtime/nyn_runtime.c:2665-2670,
host-option table; none but `--ticks` and `--heap-cap` are used here).

| tool | arguments | read at |
|---|---|---|
| valley_export | `<out_dir>` then flags `--wall-relief`, `--ranges-r3`, `--hero-vis`, `--hero-r4` (reference: `--ranges-r3 --hero-r4`) | tools/valley_export/src/main.nyn:148-165 |
| bake_assets | `<out_world> <spec>... [--textures=<dir>] [--no-voxel] [--lit-leaves] [--lit-bark] [--pos-error]` | main.nyn:186-243, textures dir 279-290, args 409 |
| world_index_valley | `<assets_dir> <out_dir>` | tools/world_index_valley/src/main.nyn:104-105 |
| bake_textures | `<assets> <textures> <out> [rocks\|kit\|kit2] [lit_leaves] [lit_bark]` | tools/bake_textures/src/main.nyn:95, 160-164 |
| bake_placement | `valley <world_in> <world_out> <export> [kit2]` | tools/bake_placement/src/main.nyn:184-190 |
| bake_terrain | `valley <world_in> <world_out> <export> <canopy> [--meadow-r2] [--flowers-s2] [--meadow-pass2] [--hero-vis] [--hero-r4] [--snow-r4]` | tools/bake_terrain/src/main.nyn:162-208, 262-278 |
| bake_aggregates | `<ref> <out> <positions.f64\|-> valley <export> [kit] [skip=N]` | tools/bake_aggregates/src/main.nyn:279-300 |
| bake_impostor | `<world> <world> [first [last]]` (0..14 by default) | tools/bake_impostor/src/main.nyn:116-130 |
| bake_light (not run) | `<world> <export> <out> [products=123] [max_tiles] [first_tile]` | tools/bake_light/src/main.nyn:130-133 |

Reference values: export `--ranges-r3 --hero-r4`; terrain `--meadow-r2 --flowers-s2 --hero-r4 --snow-r4`; placement `kit2`;
bake_assets `--heap-cap 12288`, texture sources from the Poly Haven set directory (`<set>/<set>_{diff,nor_gl,arm}_2k.jpg`).

## 6. World comparison

Reference C:/dev/target3-r4/world against the fresh run (nyn effects): 87 data files identical, 0 different, 0 missing;
17 log files identical; 2 logs differ and 9 are extra step logs written by the chain (timings, sandbox EXIT lines).
Total chain wall time 2319 s (steps 2-9) plus 503 s (export). No GPU step was run. Reproduce:

    plugins/nyn/scripts/compare-world.sh REF_DIR NEW_DIR report.tsv
