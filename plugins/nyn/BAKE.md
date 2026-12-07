# The valley world bake from NMIR (WG-6470)

Noema builds nyn's bake tools from their exported NMIR and runs the whole bake chain under its sandbox. No tool links
an object of nyn: the host of the step programs (loop, buffer storage, math entries, work pool, telemetry) and the file
and write executor are Noema's own, one object. The world written is byte-identical to the reference world: 87 of 87 data
files equal, compared by SHA-256 (`plugins/nyn/scripts/compare-world.sh`). WG-6468 is the decision; WG-6471 is the cut-over.

## 1. Route

NMIR file -> `noemanynbuild` (plugins/nyn/NynBuild.lean): import as value object `nmir.<name>`; one commit holding the
emitter, the value objects and the pinned gcc; one `compile.native` of `lean.NynPlugin.emitSlice` (once per revision); a
sandboxed emit of C; the pinned MinGW gcc (in an AppContainer) compiles and links the C with Noema's executor object
(`noema_fx.o`) and Noema's entry/broker object (`-Wl,--wrap=main`); the PE byte check against the policy `nyn-bake`; a
provenance JSON per tool.

    plugins/nyn/scripts/build-fx-object.sh OUTDIR                       # the executor object, OUTDIR/noema_fx.o
    lake exe noemanynbuild --nmir "" --out ABS_DIR --tool NAME=FILE.nmir ... --runtime "" --effects OUTDIR/noema_fx.o --policy nyn-bake

`--out` must be absolute; `--runtime ""` means no separate runtime object. Outputs: `ABS_DIR/<name>/<name>.exe`, `.c`,
`.link.map`, `.exe.pecheck.json`, `.exe.provenance.json`.

## 2. The executor object (what replaces nyn_runtime, nyn_effects and nyn_work)

`noema_fx.o` is one translation unit, concatenated by `build-fx-object.sh`: `#define NOEMA_TEL`, the telemetry
(`codegen/runtime/noema_tel.c`, WG-6472), the Noema runtime (`noema_rt.c`), the OS shim of the file kinds
(`noema_fx_file.c`), the C emitted from the Noema definitions of the file and write families (`NynPlugin/FxFile.lean`), a
no-window stub (`plugins/nyn/runtime/noema_win_none.c`), the ABI headers (`plugins/nyn/runtime/abi/*.h`, vendored copies of
the layout of nyn's command and event records), the glue (`noema_fx_nyn.c`) and the host (`noema_nyn_rt.c`):

- the host loop: arguments, `--ticks`, `--fixed-step`, `--heap-cap`, `--workers`, `--threads` (and `NYN_THREADS`), the
  init/step/dispatch/take-results loop, the exit command. The options that replay, record, restore or snapshot a run and the
  frame report (`--events --replay --record --restore --input-script --record-input --snapshot-at --frame-report[-skip]`) are
  refused with exit 2: no bake tool uses them.
- the buffer storage (`nyn_buffer_*`): a block's capacity is a function of its byte count (16-byte steps to 64, four classes
  per power of two to 64 KiB, then 64 KiB multiples in half-power-of-two steps; the step arena a power of two), so a grow within
  one capacity is answered in place; `--heap-cap MIB` is enforced on live state bytes. The first version copied on every
  grow: the append loops of bake_assets became quadratic (39 minutes without finishing); fixed, and the run is now faster than
  nyn's own (840 s against 908 s).
- the C math (`nyn_crt_*`): resolves the export of the same name in ucrtbase.dll at first use (as nyn does; the reference's
  last bits are the Universal C Runtime's).
- the work executor: `nyn_work_pool_current`, `nyn_work_dispatch`: a pool of workers, one claim cursor, lanes in chunks
  of at least the grain multiple, nested dispatches run inline. The steps are pure, so results do not depend on scheduling.
- the guard-failure report (`nyn_trap`) names the check, subject and bound, not the source site (a reduced report).

The policy `nyn-bake` (`Noema/Pe/Policies.lean`, `nynBake`) gives each OS-touching part its own role by input section:
`.nxcrt` (LoadLibraryW, GetProcAddress only), `.nxwork` (thread, lock and condition-variable functions), `.nxclock` (the
performance counter); the rest of the object is the executor role (file functions by handle with the open-time path check,
the reader threads, the standard streams, and the telemetry's thread, timer and sampling functions). No window, input, GPU,
network or process function is imported. Every tool's `.exe.pecheck.json` records the import table and the verdict (accepted).

File access is default deny: `--allow-read DIR` and `--allow-write DIR` (consumed by the Noema entry before the program sees
its arguments). The chain grants the output directory (read and write) and the texture directory (read) and nothing else.

## 3. Per tool (policy `nyn-bake`, Noema's executor object; NMIR exported by the nyn compiler of WG-6242 over the round-4 sources)

| tool | NMIR sha256 | store object | exe sha256 |
|---|---|---|---|
| valley_export | 6b6567c072b7b7712760d0e901943d8618e091680c0b6597603d1233ab986ece | nmir.valley_export | f8c93b11ee650c256fe9f40b7395c53569fb7d78fb786978404c182c3ce8ec82 |
| bake_assets | a57e50d1b8ba2ababd6e7db248cb25b3b23f86971b3f2595fcddc21f5b18bd21 | nmir.bake_assets | 89a8f562caeb9afe3ca7e3db76a61d370f46f5f9d6a301a354fae8b31c1c7a05 |
| world_index_valley | e0f05fd8aac7b91d98e4b32915a1dfb62fb0e8c0468558831c799b3738f13fcf | nmir.world_index_valley | 3018104d07f65b1247d7f496b769ce15adf2a3373a5591582ff5d8e19eb58216 |
| bake_textures | 4274d0e8f4d5c045a77f0d6c363ad1c3e74728e7d845d7b109b515272b053f60 | nmir.bake_textures | 66928e13bfbae0935e7b7671d085aaf47a2f67f8a99c1d1bfefb09c37361e53c |
| bake_placement | 4cbc53ffafdf1e4ab6a5988932fed2b88543d4bb8e8b81767ccf96f929a77cf4 | nmir.bake_placement | 4f4736d1a565426f1ae3b70eeba4ea66243513c176a3f6e1779ebf77e279c20e |
| bake_terrain | a14c8db6ddbb23095b6560b53dfbc34ae206b81a44831f2b16f45368677de092 | nmir.bake_terrain | 0b5522b9e137c7597ecff39f0804711ccf1dbd087c7fcf6de6e05beaf0c76052 |
| bake_aggregates | cae6552aadea750a07da96a0ef3994e8608bfd8783b1d152722998d620dbdde0 | nmir.bake_aggregates | 799b317c8398efef6c45a6672449f7d3cd84410445cb2826b763e0c9bcbd18aa |
| bake_impostor | d0fadd4a6a3f8f53f2908686d90c41edf5a7a82f6b1c90a197264b81d39511b0 | nmir.bake_impostor | 74413fea203faedea6bb0a113c25cccbd1327277677f63588507d533c95d33b8 |
| bake_light (not in the chain) | ca7dd0facb417ac8873f012fc11d4284edd7f53e5b2bb4503cbe8f05be6c16a5 | nmir.bake_light | fd11f8fd0a76a580a12348bb78624366539e1cfe9e351ea1c9e4d160c8179eea |

Content ids of the store objects are in each `<name>.exe.provenance.json`. NMIR identity includes every constant of the bake
(engine/bake_placement kit.nyn, bake.nyn, meadow_landform.nyn, instances.nyn and others): a changed constant is a different
NMIR sha, and none of them is a run-time setting.

## 4. Inputs by content hash (`plugins/nyn/BAKE-INPUTS.tsv`)

The world is reproducible from recorded content, not from paths: `BAKE-INPUTS.tsv` lists, as `kind <TAB> sha256 <TAB> name`,
the 21 texture files (relative names under the texture directory), the NMIR and exe of every tool, and the flag texts (hashed
as text). `plugins/nyn/scripts/bake-inputs.sh TEXTURE_DIR NMIR_DIR TOOLS_DIR` regenerates it. There are no other inputs: the
tools take no scene, config or environment (their only data are these files and the flags below); the export is generated by
valley_export from constants inside its NMIR.

Texture path. The reference log (`C:/dev/target3-r4/bake-chain.log`) names `C:\dev\nyn-nemora\assets\source\polyhaven_textures`,
which no longer exists. This re-bake read a copy of `C:/dev/nemora/assets/source/polyhaven_textures` (hash-identical to the
source directory; `out/inputs/polyhaven_textures`). That the files equal the reference's is shown by the result, not assumed:
`assets/textures.pak`, which embeds them, is byte-identical to the reference's.

## 5. Exit code 42

`EXIT_OK :: 42` in every chain tool (bake_assets main.nyn:74, world_index_valley :32, bake_textures :57, bake_terrain :46,
bake_placement :45, bake_aggregates :60, bake_impostor :35, bake_light :41). The header of each says "Exit status: 42 when
written" (bake_textures and bake_aggregates "when done", bake_impostor "when every asset is written"); 1 on a refusal or a
failed read or write (the cause on standard error); 2 on a wrong argument count. 42 is the success of the whole run, not a
partial result: no tool has a partial-result code. `valley_export` alone exits 0 on success (main.nyn:137) and 1 if a file was
not written (:135). The chain script stops on any other code.

## 6. Chain, flags and where each tool reads them

Chain (`plugins/nyn/scripts/bake-chain.sh`): 01 valley_export, 02 bake_assets, 03 world_index_valley, 04 bake_textures,
05 bake_placement, 06 bake_terrain, 07 bake_aggregates, 08 bake_aggregates skip=15, 09 bake_impostor; directories `export/`,
`assets/`, `world/`, `world_imp/`. Each step runs under `noema-sandbox-demo`: AppContainer plus Job Object, `--mem 17179869184`,
`--cpu 36000000`, wall limit 3600000 ms, one write grant, and one step at a time. Every tool also takes `--ticks 1000000000`.

| tool | arguments | nyn source |
|---|---|---|
| valley_export | `<out_dir>` `--wall-relief` `--ranges-r3` `--hero-vis` `--hero-r4` (reference `--ranges-r3 --hero-r4`) | tools/valley_export/src/main.nyn:148-165 |
| bake_assets | `<out_world> <spec>... [--textures=<dir>] [--no-voxel] [--lit-leaves] [--lit-bark] [--pos-error]`, host `--heap-cap 12288` | main.nyn:186-243, 279-290, 409 |
| world_index_valley | `<assets_dir> <out_dir>` | main.nyn:104-105 |
| bake_textures | `<assets> <textures> <out> [rocks\|kit\|kit2] [lit_leaves] [lit_bark]` | main.nyn:95, 160-164 |
| bake_placement | `valley <world_in> <world_out> <export> [kit2]` | main.nyn:184-190 |
| bake_terrain | `valley <world_in> <world_out> <export> <canopy> [--meadow-r2] [--flowers-s2] [--meadow-pass2] [--hero-vis] [--hero-r4] [--snow-r4]` | main.nyn:162-208, 262-278 |
| bake_aggregates | `<ref> <out> <positions.f64\|-> valley <export> [kit] [skip=N]` | main.nyn:279-300 |
| bake_impostor | `<world> <world> [first [last]]` | main.nyn:116-130 |
| bake_light (not run) | `<world> <export> <out> [products=123] [max_tiles] [first_tile]` | main.nyn:130-133 |

Reference values: export `--ranges-r3 --hero-r4`; terrain `--meadow-r2 --flowers-s2 --hero-r4 --snow-r4`; placement `kit2`;
textures `kit2 lit_leaves lit_bark`; aggregates `kit`, then `kit skip=15`.

## 7. The sun

The sun is not a flag. `valley_export` writes the constant `sun_dir()` (tools/valley_export/src/world.nyn:16, direction
(0.66, 0.60, -0.45): azimuth 55.713124, elevation 36.910792) as the `[[sun_key]]` of `camera_hero.ncam` (world.nyn:139-153);
`bake_light` reads that key (engine/bake_light/src/sun.nyn:39-40); no tool of the chain reads it. A bake with the sun at 8
degrees, azimuth 98, is therefore `bake_light` over a copy of the export with those two numbers set, into a fresh directory:

    plugins/nyn/scripts/bake-sun.sh --tools out/build-noema4 --world out/world-final/world_imp --export out/world-final/export \
        --out FRESH_DIR --azimuth 98 --elevation 8 --switches --telemetry 200

It hard-links the export except `camera_hero.ncam`, writes that with the new sun (same 6-decimal text), and runs bake_light
under the sandbox: products `FRESH_DIR/light/light_atlas.bin`, `light_assets.bin`, `light_instances.bin`. The render's own sun
is the scene key and wins over the camera's sun_key; the baked direct light does not follow it, hence this bake.

## 8. Telemetry (WG-6472)

Every tool takes `--telemetry FILE [--telemetry-hz N]` (FILE under an `--allow-write` root). The host adds the spans
`prog.init`, `prog.step` (arg: step), `work.dispatch` (arg: lanes) and the counter `heap.live_kib` to the file and write spans of
the executor. `bake-chain.sh --telemetry [HZ]` writes `NN-name.ntel` per step; read one with
`noema-telreport FILE --exe TOOL.exe`. The final chain ran with `--telemetry 200`. bake_assets: 95% of the wall in
`work.dispatch` (363 dispatches, longest 173 s), 1% in file operations.

## 9. Final run

Fresh directory, Noema-built tools, `--switches --telemetry 200`, steps 1 to 9 in 3059 s (valley_export 324, bake_assets 840,
world_index_valley 1, bake_textures 38, bake_placement 144, bake_terrain 522, bake_aggregates 470, skip15 506,
bake_impostor 211 seconds; peak memory 3.07 GB in bake_assets, under 0.71 GB elsewhere). Comparison with the reference world:
87 data files identical, 0 different, 0 missing; the nine `.ntel` traces and the step logs are extra; 17 reference logs equal, 2
differ (they carry timings).

## 10. Exceptions and follow-ups

NMIR export (done before the cut-over, not part of the bake): nyn's compiler cannot run inside the sandbox. It asks for a null
standard input for its LLVM probe (`apps/nyn/src/native.rs:1037` `Stdio::null()`), which opens the NUL device, and the
AppContainer cannot open NUL (error 5 for every spelling, access mode and namespace: `out/stub/nulprobe.c`). A child started with
an inherited pipe as stdin works (`out/stub/parent.c`), and the driver already gives its child an empty closed pipe when no
stdin is passed; the compiler never reaches it because it opens NUL itself. So the export ran under
`plugins/nyn/tools/joblaunch.c` (Job Object memory cap and wall limit, no AppContainer). To drop it, either the compiler stops
using a null stdin, or the sandbox lets the container open NUL (declined).
The compiler is the release binary of the WG-6242 build (it has `--emit-nmir`) run on the round-4 sources; its non-debug LLVM
output is identical to the round-4 compiler's.

The sun-8 bake (azimuth 98, elevation 8, products 123) ran: exit 42, 1521 s wall, peak 0.41 GB, into `out/sun8/light`.

Not done: replay/record/snapshot/frame-report host options; the source site in guard-failure reports.

## 12. The NMIR export and the sandbox (WG-6519, WG-6520)

The export step (`joblaunch.c`) stays outside the sandbox: nyn's Rust compiler asks for a null stdin (`apps/nyn/src/native.rs:1037`,
`Stdio::null()`), which opens the NUL device, and the AppContainer cannot open it. No NUL access is granted and the driver is not
changed. The compiler is being replaced: WG-6519 builds the translated compiler with Noema, with file access as Noema effects under
explicit authority and no null stdin (a comment on WG-6519 says so); the export goes into the sandbox as part of WG-6519 and
WG-6520, and `joblaunch.c` goes then.

## 13. The sun-8 world for the look round

No tool of the chain reads the light products (only `bake_light` names `light_*.bin`; checked in the nine executables), so there
is no step downstream of `bake_light` to re-run, and `world_imp` does not depend on the sun. The light products reach the
renderer through `--light-rt FILE` (`tools/nemora_render/src/args.nyn:43`, on when the scene's `gi_baked` is not 0), packed by
`pack_runtime.py` (deleted from nyn at 73ba2aedb; recovered from its parent into `plugins/nyn/tools/pack_runtime.py`, unchanged).

    out/world-sun8/world_imp/   32 files, hard links of out/world-final/world_imp; byte-identical to C:/dev/target3-r4/world/world_imp
    out/world-sun8/light/       light_atlas.bin, light_assets.bin, light_instances.bin of the sun bake (out/sun8/light)
    out/world-sun8/light_rt.bin the packed light for --light-rt; sha256 1830dca1c3278a66647f3f619cb20a784fbe3fcc64a12c6fd684e4b6e0850efe, 193288424 bytes

    python -I plugins/nyn/tools/pack_runtime.py out/world-sun8/light out/world-sun8/light_rt.bin     # numpy; 412 tiles, 45 assets, 34714 instances

The packer ran outside the sandbox: Python does not start inside the AppContainer (exit 0xC0000135, DLL not found). It reads
three files and writes one.

worldFiles / worldFileCount (the digest of `render.environment`, sorted `name size` lines): 500e7ef14cddcb5bac9406790561f564c9bb4b0905894215719d570c0f0561a5,
32 files: the same as golden1.env.json, since the files are the same. Per-file sha256: `plugins/nyn/BAKE-SUN8-WORLD.tsv`.

## 14. The render world under Noema (WG-6471)

The render default world is `out/world-final/world_imp`, the `world_imp` directory of a Noema bake (section 9). The
reference world `C:/dev/target3-r4/world/world_imp` is no longer read by any default. Producing it:

1. Tools: build the nine chain executables per section 1 into one directory, `<tools>/<tool>/<tool>.exe`.
2. Textures: `out/inputs/polyhaven_textures`, the 21 files of the `texture` rows of `plugins/nyn/BAKE-INPUTS.tsv`
   (copied from `C:/dev/nemora/assets/source/polyhaven_textures`; the copy is checked by sha256 against those rows).
3. Run, in a fresh directory (the coordinator's run, under the sandbox limits of section 6):

       plugins/nyn/scripts/bake-chain.sh --tools <tools> --out out/world-final --textures out/inputs/polyhaven_textures --switches --telemetry 200

4. The output is `out/world-final/world_imp` (32 files, the render's world), beside `export/`, `assets/` and `world/`.
5. Checks: `plugins/nyn/scripts/compare-world.sh C:/dev/target3-r4/world out/world-final` (87 data files, as section 9),
   and `render.environment` on the new world must give `worldFiles` 500e7ef14cddcb5bac9406790561f564c9bb4b0905894215719d570c0f0561a5
   and `worldFileCount` 32 (`plugins/nyn/examples/render/golden1.env.json`).

Until step 3 has run, `out/world-final/world_imp` does not exist and a render with the default world fails at the
world argument. The bake is not run by WG-6471; it is a coordinator run.
