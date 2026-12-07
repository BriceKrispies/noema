# Census of the nyn sources the valley needs (WG-6469)

Source: the nyn repository at commit `17f5709de8eb0476a2501473fdb4a9a9cddc777a` (tracked files clean). The files below
were copied, unchanged, from that checkout into a staging directory and every command reads the staging directory.

## How the census is derived

Not a guess; the tool derives it (`noema-nyn-syntax census`), from the build and the module imports:

1. **The programs.** The valley is ten programs: the renderer `tools/nemora_render`, its kernels `tools/nemora_kernels`,
   and the eight programs of the bake chain `valley_export`, `bake_assets`, `world_index_valley`, `bake_textures`,
   `bake_placement`, `bake_terrain`, `bake_aggregates`, `bake_impostor` (the chain listed in the consolidation notes,
   `clean-slate.md`). `bake_light` is named by WG-6469 but is not in the chain: no `tools/bake_light` exists at this
   commit and nothing in the chain imports `engine/bake_light`; its eleven files are ingested anyway (the "extra"
   directory below), flagged `reached = no`.
2. **The files each program compiles.** Each program's `build.nyn` names its source directories
   (`program.add_source_directory("...")`) and its root module (`root_module = "..."`). nyn's driver compiles every
   `.nyn` file beneath each directory, recursively (`resolve_inputs`/`sources_under` in `apps/nyn/src/compile.rs`; a
   package's own `build.nyn` is never a source). The tool reads each `build.nyn` with the lossless lexer, resolves the
   directories and lists the files.
3. **The files each program reaches.** From the root module, following `import <module>.{...}` over the module names the
   files declare (`module a.b;`), plus `program.wire`, the module that holds the host entry points the compiler adds to
   every program (`nyn_program_init`, `nyn_program_step`). No import names a module outside the census (0 unresolved).
   A program compiles more than it reaches: unreached modules are still type-checked, so they are part of the build and
   are ingested.
4. **The inputs.** The ten `build.nyn` files (programs, parsed like any `.nyn` file) and the ten `nyn.package` files
   (held as text objects, not nyn).

## Result

| program | root module | source directories | files compiled | bytes | files reached from the root | bytes reached |
|---|---|---|---|---|---|---|
| `tools/nemora_render` | `nemora_render.main` | 17 | 172 | 1834727 | 156 | 1653200 |
| `tools/nemora_kernels` | `nemora_kernels.main` | 5 | 130 | 1850862 | 122 | 1731589 |
| `tools/valley_export` | `valley_export.main` | 22 | 197 | 2823982 | 93 | 1123924 |
| `tools/bake_assets` | `bake_assets.main` | 16 | 141 | 1552793 | 99 | 1117772 |
| `tools/world_index_valley` | `world_index_valley.main` | 7 | 54 | 638127 | 14 | 234081 |
| `tools/bake_textures` | `bake_textures.main` | 9 | 68 | 736085 | 32 | 350312 |
| `tools/bake_placement` | `bake_placement.main` | 10 | 80 | 960787 | 40 | 529781 |
| `tools/bake_terrain` | `bake_terrain.main` | 10 | 75 | 984791 | 28 | 430205 |
| `tools/bake_aggregates` | `bake_aggregates.main` | 11 | 81 | 989758 | 53 | 619522 |
| `tools/bake_impostor` | `bake_impostor.main` | 12 | 88 | 995420 | 45 | 429305 |

* **Unique `.nyn` source files: 599** (7,042,908 bytes): the union over the ten programs (many libraries are shared),
  plus the 11 files of `engine/bake_light/src`.
* **`build.nyn` files: 10** (9,293 bytes).
* **Total ingested `.nyn` files: 609** (7,052,201 bytes), and 10 `nyn.package` text files.
* **Reached from some root: 475** of the 599 source files (124 are compiled by a program but imported by none of them;
  11 of those are `bake_light`).

The file list, with module, bytes, whether a root reaches it and which programs compile it, is `census.tsv` in this
directory (one row per file, 609 rows). Reproduce with:

```
noema-nyn-syntax census --base <staging dir> --out census.tsv --md census.md
```

## What is not in the census

* Data and asset inputs of the bake chain (scenes, paks, textures, `.ncam` files, the world source): not nyn source; they
  belong to the data-side tasks of WG-6468.
* `tools/*/README.md`, scripts (`.py`, `.ps1`, `.c`): not nyn source.
* Everything under `tests/` and `probes/` of the engine packages: no build of the valley compiles it.
