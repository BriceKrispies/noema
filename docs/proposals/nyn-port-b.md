# Porting nyn into Noema, proposal B: a strangler with nyn's compiler as a trusted back end

Task-ID: WG-6229 (proposal B of three). This was read only. Nothing was built, rendered or run. Figures marked
*measured* are `wc -l` counts or file hashes taken for this proposal, or measurements already recorded in the
cited files. Everything else is design.

**Thesis.** Nyn and Noema already agree on the one thing that matters most: a program is pure, and effects are
requests that a shell performs and answers as data. In Nyn, `nyn_program_step(state, events) -> (state, commands)`,
and C executors perform the commands. In Noema, `perform` makes a request, and `NoemaShell` executes the effect plan.
So the port does not start by teaching Noema floats and Vulkan. It starts by making Noema the place where the valley
program **lives, is built, is authorised and is run**:

- Lowering is delegated to a pinned nyn compiler, the way `compile.native` already delegates to a pinned
  `lean`/`leanc`.
- From the first milestone on, the Noema-built executable is byte-identical to nyn's.
- After that, pieces move into Noema one at a time. Each move goes through a seam that already exists in nyn
  (source text, one `.spv` file per kernel, one `foreign pure` symbol per host leaf function, the program-step
  ABI). Each move is proven on the cheapest rung of nyn's existing equivalence gate.

Section 4.6 says where this breaks.

---

## 1. What "works the same as nyn's executable" means, and how to check it

### 1.1 The reference

The reference is **golden-1**, recorded in `C:\dev\rho\tests\golden\valley.golden` (format `nyn.golden.v1`,
273 rows, commit `1e40fcd7`). Its data lives in `C:\dev\nyn-consolidate\golden1\`:

| row kind | count | what it pins |
|---|---|---|
| `meta` | 2 | commit; the 10 golden programs: `nemora_render`, `nemora_kernels` and the 8 bake programs |
| `env` | 6 | GTX 1080 Ti, driver 566.36, clang 23.1.3, spirv-val v2026.2, `ucrtbase.dll` and `vulkan-1.dll` sha256 |
| `canon` | 10 | `nyn check --canon` program digest per program (tier 0) |
| `ll` | 10 | canonicalised `.ll` per program |
| `spv` | 171 | every SPIR-V module, byte for byte |
| `trace` | 4 | the golden-1 host trace: 5.4 GB, 760,868 command lists, 1,111,613 commands |
| `world` | 32 | the baked world `world_imp` (3.8 GB; `assets.pak` alone is 1.68 GB), per file size and sha256 |
| `png` | 33 | the 33 poses of `golden.ncam` at 1600x900, warm-up 60, scene `golden1.scene` (golden-0 + `repeatable = 1`) |
| `data` | 4 | the paths and hashes of the ncam, scene, world and PNG directory |

**Golden-1 is byte-exact, not floor-limited.** Golden-0 (no `repeatable`) matched only 2 of 33 poses between two
sessions, with up to 3.6 % of pixels differing and a max channel difference of 93 (`golden/floor-a-vs-b.md`).
Golden-1 (with `repeatable = 1`) gave 33 of 33 byte-identical across sessions (`golden1/g1-vs-stack2-on1.md`).
The owner signed off golden-1 on 2026-12-04, and `repeatable` is on for verification only (PLAN.md §4.8). So
"the same" can mean **byte-identical PNGs**, provided the `env` rows match. When they do not match, the gate
answers exit 2, "proved nothing", rather than pass or fail.

### 1.2 The rungs (cheapest first), as Noema uses them

The rungs are nyn's own (`scripts/golden.py`, tiers 0/1/2; `docs/host-trace.md`). Noema adopts them unchanged and
calls them; it does not reimplement them. Each Noema-side migration step names the rung that proves it.

| rung | check | proves | when it applies to the port |
|---|---|---|---|
| **E0 artifact bytes** | sha256 of `nemora_render.exe`, `nemora_kernels.exe`, the 171 `.spv` files and the 8 bake exes, against nyn-built ones from the same tree and pins | Noema's build drives the same toolchain with the same inputs | stage S0, while Noema delegates the whole build. Nyn builds are deterministic: two builds were byte-identical (`golden/build-determinism.md`, *measured*) |
| **E1 canon digests** (tier 0) | `nyn check --canon` program digest of each of the 10 programs | the reachable code is alpha-equivalent; names and placement are ignored | S1, when Noema owns the source and projects it back to files. Passes a rename or move; fails a changed constant |
| **E2 SPIR-V + canonical `.ll`** (tier 1 minus replay) | SPIR-V byte for byte; `.ll` with `nyn.*` symbols renamed to digests and debug info dropped | the device and host code are the same after nyn's optimiser | S1 projections that move files (the `DIFile` paths change raw `.ll`); S3a per kernel |
| **E3 host replay** (tier 1) | `nyn replay-host <golden1/trace> <exe>`: every command byte-equal, uploads compared by SHA-256 | the host program behaves the same at its whole effect boundary over the golden run. Nyn is pure, so this is complete for the host | **every step where Noema produces host code differently.** Its strength across code generators is already shown: nyn's deleted native back end passed it with 0 divergences over 1,111,613 commands (`native-exp/report.md`, ADR 0001) |
| **E4 pixels** (tier 2) | 33 PNGs byte-equal to `golden1/render/g1`, one render-server session | the owner's invariant | once per milestone or stack; also the check on any SPIR-V change |
| **EB bake output** | the 32 `world` rows | the bake chain makes the same world | whenever Noema touches a bake program or the bake driver |

How these results go into Noema's evidence model (SPEC §5): byte equality of artifacts and a host-replay pass are
**test results about specific artifacts and one trace**. They are never `proven`. Noema records them as evidence
objects of a new kind, `differential` (rung, inputs' content ids, exit code, first divergence). Txn obligations
accept them only where the policy says so (§4.5). What *is* proven stays proven: lowering of Noema-owned IR,
authority decisions, and store integrity.

---

## 2. Measured inventory

### 2.1 nyn (C:\dev\rho, branch `main` at 17f5709de)

| part | lines (*measured*) | notes |
|---|---|---|
| Rust compiler `crates/` | 79,186 | 13 crates |
| Rust compiler `modules/` | 223,170 | 21 modules. The native back end was deleted (37,857 lines, ADR 0001) |
| Rust `apps/` | 98,452 | the `nyn` driver and siblings |
| on the golden path: checking / lowering / comptime / typing / mir / optimize / hir / parsing / llvm / spirv | 59,868 / 47,650 / 18,367 / 11,414 / 9,353 / 8,277 / 5,930 / 5,558 / 5,119 / 631 | the SPIR-V emitter is `nyn-lowering/src/spv_*` (7,000 lines, 10 files) plus `crates/nyn-spirv` (631) |
| C runtime `runtime/` | 13,990 | host loop, `nyn_program_step` caller, host trace, `--events`, inspect, profile store |
| C executors `executors/` | 48,471 | `effect/`: Vulkan device, frame graph, file and present families. Resolves `vulkan-1.dll` with `LoadLibraryA`/`GetProcAddress`; Windows-only (`#error` otherwise) |
| Nyn `engine/` | 126,863 | 35 packages |
| Nyn `libraries/` | 41,832 | 22 packages |
| render program closure (`nemora_render` + 10 engine + 6 library dirs) | 39,397 in 172 files | `tools/nemora_render/build.nyn` |
| kernel closure (`nemora_kernels` + `rock_palette`) | 24,556 | 109 kernel source files, 209 `@kernel` entries, 171 `.spv` outputs |
| bake closure (8 programs) | ~134k reached (PLAN.md §1, package-level) | `scripts/valley_bake_chain.ps1` orders them |
| render tooling (py/ps1) | 3,388 py in `tools/nemora_render` | `serve/`, `judge/`, `contact_sheet.py`, `bench/`, `floor/` |
| language contract | `docs/spec.md` 5,332; `docs/pure-nyn.md` 592; `docs/ownership.md` 326 | |

### 2.2 Language features the valley uses

Occurrences (lines) are counted over the render closure and the kernel closure (*measured*, grep).

| feature | host | kernels | consequence for a Noema model |
|---|---|---|---|
| `f32` | 1,277 | 3,226 | IEEE binary32 with exact rounding. Kernels are `NoContraction` except in `@contract` kernels (170 uses), where the driver may fuse multiply and add |
| `f64` | 376 | 0 | the camera path (`engine/camera/src/libm64.nyn`) |
| `u64`, fixed-width integers, `usize`, wrapping or total arithmetic | 1,417 (`u64`) | 41 | Noema has only unbounded `int` and `u64` |
| vectors (`vec2/3/4`, `v3(...)`) | 176 | 1,011 | |
| `Buffer(T)` (owned, `@unique`, runtime length) | 1,292 | 0 | static last-use release; per-step arena plus state heap |
| `own` parameters | 810 | 137 | ownership by last use |
| `with` functional update | 510 | 2 | |
| `loop`/`recur` | 566 / 634 | 151 / 43 | tail recursion only; no `return`/`break` |
| `match` | 126 | 17 | |
| fixed arrays `[N]T` | 39+ | 31+ | |
| generics with type parameters | `Program(S: type, E: type, C: type)`, `wire_take(T: type, ...)` | 0 | rank-1 type parameters plus value parameters (`Bounded(T, N)` exists but is unused here) |
| first-class closures | `wire_with_arguments(..., run: fn([]str) -> R)` | 0 | |
| `foreign pure "C"` | 8 blocks | 0 | `nyn_crt_sqrtf/sinf/cosf/atan2f/exp2f` and the f64 set. These are ucrtbase transcendentals, a trusted point pinned by the `ucrtbase_dll` env row |
| GPU: `@kernel`, atomics, `workgroup`, `barrier`, `march`, `storage(u32)` | — | 209 kernels | compiled only to SPIR-V; 115 sites use an atomic's result (equivalence-tooling.md §1.3) |
| compile-time code | `build.nyn` of each program (comptime VM); one `#assert`, no `#run` | | the build script is the only heavy compile-time user |
| program kind | `program :: Program(State, Event, Command).{...}` (`main.nyn:2170`) | | interactive. Commands are device-stream requests (`DS_OPEN`, `DS_DEFINE`, `DS_WRITE_OWNED`, `DS_RUN_STREAM`, readback), file read and write, write, exit, and optionally window and present |

### 2.3 Run-time dependencies of the valley executable

- **Inputs**:
  - the world directory `world_imp` (3.8 GB, 32 files);
  - the SPIR-V directory (171 files, loaded by file name at `DS_OPEN`; the coupling is a name contract with
    `engine/nemora_objects` and `ports.json`);
  - the scene file and the `.ncam`;
  - for the server, an events stream (`--events \\.\pipe\nemora-rserve-...`) and an inbox of request files.
- **System**:
  - `kernel32` and `gdi32` (link lines);
  - `vulkan-1.dll` plus the vendor ICD;
  - `ucrtbase.dll` (transcendentals);
  - a GPU. The golden one is a GTX 1080 Ti with driver 566.36.
- **Window/swapchain**: only with `--window` or `--present`. Headless runs read the output texture back and write
  PNGs (and `nemora_render_raw.raw`) through file commands. **Screenshots are a feature of the program, not of a
  harness.**
- **Resources**:
  - minutes of wall time. The server start (world load, session, pipelines) is about 51 s; each pose resets in
    about 4.2 s, then renders 61 frames. The golden-1 host replay takes 432 s (*measured*, README and
    `golden1/manifest.txt`).
  - gigabytes of memory (the bake chain's default heap cap is 12,288 MB; the renderer's peak is unmeasured here).
  - one process with executor worker threads.
- **Environment variables** the gate uses: `NYN_HOST_TRACE`, `NYN_HOST_REPLAY`, `NYN_DV_PASS_TIMING`,
  `NYN_DV_FRAME_TIMING`.
- **Machine-global coordination**: the GPU lock (`Global\nyn-gpu-heavy`, `Global\nyn-gpu-slot-0/1`, and the queue
  in `C:\dev\gpu-lock\queue`). The supervisor takes it, outside the program.

### 2.4 Noema today (C:\dev\noema, `master` at 88cca72)

These points are *measured* by reading the files:

- **Size.** 23,391 Lean lines in `Noema/` and `NoemaShell/`.
- **Kernel types.** `int | bool | str | unit | u64 | tvar | arrow | adt`, with 25 primitives: int arithmetic and
  order, bool, string append/eq/len/ofInt, and u64 wrapping, checked and conversion.
- **Native back end.** IR → generated Lean (`partial def`s over boxed `IRValue`, environments as `List NV`) →
  `lean -c` → `leanc -O2`, linked against `noema_Noema.a`/`noema_NoemaShell.a`. The build runs `lean`/`leanc`
  **outside** the sandbox, as trusted toolchain steps (`NoemaShell/NativeBuild.lean`).
- **Host effect kinds.** `console.write/read`, `clock`, `random`, `fs.read/write/create/delete/list/meta`, and
  `net`, which is refused natively.
- **Sandbox** (`ffi/noema_sandbox.c`, `NoemaShell/Sandbox.lean`): AppContainer with no capabilities, a Job Object
  with defaults of 256 MB, 10 s CPU, 20 s wall and **one active process**, UI restrictions, an exact handle list,
  an environment limited to `SystemRoot` and `LOCALAPPDATA`, the executable staged alone (no sibling DLLs), and
  `Network.none` as the only constructor.
- **Wasm back end.** Exists only on worktree branch `agent-a9aacffb5fcefe6d2`; it is not merged.
- **Ingestion.** `Noema.Ingest.IR` is a language-neutral ingestion IR, with Lean as its only front end. It refuses
  Float, UIntN, Array and IO.

---

## 3. Gap list: Noema today against what the valley needs

| need | Noema today | gap closed at stage |
|---|---|---|
| build the 10 programs with a pinned external compiler | only `lean`/`leanc` are pinned (`lean-toolchain`) | S0: a `ToolPin` recipe for `nyn.exe` + clang 23.1.3 + MinGW + runtime objects |
| hold nyn source as program content | `SemObject` has no kind for foreign source; blobs are not in the store model | S0: content-addressed source blobs in a recipe table; S1: declaration-level objects (owner decision D1) |
| run a GPU program | sandbox has no GPU decision; it is untested whether a Vulkan ICD loads inside a capability-less AppContainer | S0: GPU probe + a `host.gpu.device` capability and sandbox profile |
| minutes and gigabytes | 256 MB, 10 s CPU, 20 s wall | S0: limits taken from the execution policy, not constants |
| child processes during the build (nyn spawns clang twice per program) | one active process; the lean build runs unsandboxed | S0: a build profile, either unsandboxed like lean (trusted) or with a process quota (decision D3) |
| events into a resident server | stdin string only; no pipe or inbox protocol | S0: NoemaShell supervisor (`render.poses`) |
| environment variables for trace and replay | fixed minimal environment | S0: `host.env` grant of named variables, valued only with paths inside granted roots |
| GPU lock with other machine users | none | S0: the shell takes the same mutexes before launch |
| large data (3.8 GB world, 5.4 GB trace) as content | SQLite rows | S0: an external blob root keyed by sha256 (the `valley.golden` approach), verified on use |
| differential evidence | `VStatus` has no slot for "artifact equal by rung R" | S0: evidence kind `differential`, never promoted to `proven` |
| fixed-width ints, f32/f64, vectors, `[N]T`, `Buffer(T)`, ownership, `loop/recur` | absent from the kernel | S2: a `Noema.Nyn` dialect layer, not the kernel (§4.3) |
| IEEE floats that proofs can see | Lean `Float`/`Float32` are opaque externs, so `noema-audit` would need them allowed and proofs could not unfold them | S2: bit-level softfloat in pure Lean (decision D2) |
| emit SPIR-V | none | S3a: `Noema.Backend.Spirv`, byte-compatible with `nyn-lowering/spv_*` |
| emit fast host code | IR → boxed Lean → leanc. Unusable for this workload (§4.6) | S3b: `Noema.Backend.LLVM`, emitting `.ll` for the same pinned clang |
| Vulkan, window, effect executor | none | **never ported in this proposal**: nyn's C runtime and executors stay the trusted shell below the step ABI, the way `NoemaShell.Rt` is Noema's |

---

## 4. Architecture

### 4.1 Stages and what is trusted in each

```
S0  hosted       Noema owns: source blobs, recipe, build orchestration, authority, sandboxed exec, render/replay methods, evidence.
                 nyn owns: everything from source text to .exe/.spv. Trusted: nyn.exe, clang, MinGW, runtime+executors, driver.
S1  ingested     Noema owns: one object per nyn declaration (+ edges), txns/merge/incr over them, projection back to files.
                 nyn owns: checking and lowering. New proof obligation per txn: E1 (or E2..E4 when behaviour is declared to change).
S2  modelled     Noema owns: a typed model of Nyn's pure value fragment (Noema.Nyn), its checker run beside `nyn check`,
                 and an evaluator differential-tested against nyn-compiled code.
S3a kernels      Noema emits .spv per kernel file; nyn's spv_* path retires file by file (E2 byte identity, E4 once).
S3b host leaves  Noema emits .ll for host leaf functions, linked by symbol through `foreign pure`; nyn calls them (E3).
S3c whole step   Noema emits the whole `nyn_program_step`/`nyn_program_init` .ll; nyn.exe leaves the valley recipe (E3, E4).
```

Trusted at every stage:

- clang 23.1.3;
- the C runtime and executors (13,990 + 48,471 lines);
- `vulkan-1.dll`, the driver, `ucrtbase.dll`;
- the OS sandbox;
- the Python comparison and judging tools (they read PNGs only).

The trusted set shrinks only by nyn's compiler, and in this order:

1. kernels (`spv_*`, 7,631 lines);
2. host lowering (`nyn-lowering` host half, `nyn-optimize`, `nyn-llvm`);
3. the front end (`nyn-checking`, `nyn-typing`, `nyn-parsing`, comptime).

The front end is last because S1 projections still feed nyn source text to `nyn check --canon` as the E1 oracle.

### 4.2 Where nyn lives in Noema

New modules. They respect the layering in SPEC §2: pure in `Noema.*`, I/O only in `NoemaShell.*`.

| module | layer | contents |
|---|---|---|
| `Noema.Foreign.Recipe` | Derived | `ToolPin` (name, sha256, version string), `SourceSet` (path → ContentId), `Recipe` (program name, root module, entry, mode `.release`, inputs, args, expected output names). Canonical encoding through `Noema.Graph.Canon` primitives. Pure planning of a build: `plan : Recipe → List ShellCmd` |
| `Noema.Foreign.Evidence` | Proof | `Differential` evidence (rung, input ids, exit 0/1/2, first divergence), with a checker that only ever yields `runtimeEnforced`/test-result status, never `proven` |
| `Noema.Foreign.NynDecl` (S1) | Derived | a nyn declaration as data: module path, name, kind (fn, type, kernel, const, foreign), canonical text, canon digest, referenced declarations. Lifted into the snapshot (decision D1) |
| `Noema.Authority.Host` (extended) | Authority | new kinds `gpuDevice`, `env`, `procSpawn` (build profile only), `window` (play only); scopes as in §4.4 |
| `Noema.Nyn.*` (S2) | Derived | syntax, typing and an evaluator of the pure value fragment; softfloat; lowering to `Noema.Nyn.IR` |
| `Noema.Backend.Spirv`, `Noema.Backend.LLVM` (S3) | Derived | emitters, pure string and byte producers |
| `NoemaShell.NynBuild` | Shell | runs the pinned `nyn.exe build` per recipe, hashes outputs, content-addresses them under `out/nyn/<sha256>/` (mirrors `NativeBuild`) |
| `NoemaShell.NynExec`, `NoemaShell.Render` | Shell | sandboxed run, replay, render-server supervision, GPU lock, comparison (§5) |

**Why recipes rather than kernel objects at S0.** The kernel is not changed (`docs/agents/BRIEF.md` forbids
kernel edits without a stop-and-report). S0 needs only content identity and a build plan, and the recipe table
gives both with no change to `SemObject`. S1 needs graph features: dependencies, incremental invalidation,
three-way merge, transactions. Those operate on snapshots, so S1 needs a snapshot-level object kind. That is
decision D1:

- either add `SemObject.foreignDecl (lang : String) (d : ForeignDecl)`, which touches `Object.lean`, `Canon`,
  `Persist` codecs, `Merge` and `Deps`, and gives the kind no typing judgement (it is checked by its foreign
  checker);
- or encode declarations as kernel `defn`s of an opaque type, which is dishonest about meaning.

**Recommendation:** add the kind. It should be typed by the rule "never in `Program.WellTyped`'s scope", with the
foreign checker's verdict carried as `differential` evidence.

### 4.3 How CPU code and GPU shaders are generated, per stage

- **S0.** `nyn.exe build <projected tree>/tools/<p> -o <out>` for the 10 programs, under the pins in the
  `env`/`meta` rows. The environment is fixed as `golden.py` fixes it: `NYN_TRACE_PROBES` unset, `NYN_LLVM` set to
  the pinned clang, `NYN_C_OBJECT_CACHE` and `NYN_SHIM_CACHE` off, fresh output directories. Kernels:
  `nemora_kernels --shader-out <spv>`. Nothing about code generation is Noema's yet. The deliverable is that Noema
  *produced* the executable through a recorded, content-addressed, authority-checked recipe.

- **S1.** Source comes from Noema's objects. The projection writes files back to the **same relative paths**, so
  the `.ll` `DIFile` entries are unchanged and E0 still holds. A move transaction is checked on E1/E2 instead of
  E0.

- **S2.** `Noema.Nyn` covers the value fragment the valley's host uses:
  - fixed-width integers with nyn's total and wrapping rules;
  - f32/f64 as bit-level IEEE in pure Lean;
  - structures, enums and tagged unions (as kernel-like ADTs inside the dialect);
  - `[N]T`;
  - `loop`/`recur` as tail recursion;
  - `with`;
  - first-class closures (nyn defunctionalises them with lambda sets);
  - `Buffer(T)` with last-use ownership.

  `foreign pure` crt calls are modelled as uninterpreted functions with trusted oracles. Execution of the dialect
  is **not** on the CEK machine: the valley's step functions run at millions of commands, and the reference
  machine exists for meaning and proofs, not throughput. Differential tests compare `Noema.Nyn.eval` with the
  nyn-compiled function on samples captured from the golden trace's own calls.

- **S3a, kernels first.** They have the cleanest seam:
  - one `.spv` per kernel, loaded by name;
  - an emitter of 7,631 lines in nyn;
  - byte identity is checkable per file, and golden-1 is byte-exact.

  `Noema.Backend.Spirv` emits a kernel from its `Noema.Nyn` model. A file is accepted when its bytes equal nyn's
  (E2). Byte identity, not ID-canonical identity, is required: `@contract` (170 uses) lets the driver fuse
  differently on any change of instruction stream. Accepted files replace nyn's in the spv directory one at a
  time, and one E4 pixel run confirms each stack. When all 171 are Noema's, `nemora_kernels` leaves the recipe.

- **S3b, host leaves through `foreign pure`.** A nyn function `f` in, say, `libraries/zstd`, `png`, `math` or
  `engine/nemora_world/cnum` is replaced by a `foreign pure "C" { noema_f :: fn(...) -> ... }` declaration.
  `Noema.Backend.LLVM` emits `noema_f` into an `.ll` compiled by the same clang and linked as an object.

  Limits of the seam (pure-nyn §6.2): parameters are values and read-only views, there is no `Buffer` result,
  and the result is a value. So the seam fits leaf numeric and decoding functions, not the state machine.

  Proof: E1/E2 fail **by construction** for the swapped function (the call becomes foreign), so the rung is E3:
  host replay with 0 divergences. Add the fly-through benchmark when the function is hot, because a foreign call
  blocks LLVM inlining across it.

- **S3c, whole step.** Noema emits `nyn_program_init`/`nyn_program_step` matching the runtime's weak symbols
  (`runtime/nyn_runtime.c:1372-1382`) and the wire format (`libraries/program/src/wire.nyn`). Nyn's runtime and
  executors are linked unchanged. Acceptance is E3 over the full golden-1 trace, then E4.

### 4.4 Bakes and assets

- The 8 bake programs are ordinary nyn programs (file in, file out). `bake_impostor` uses the device.
- S0 replaces `scripts/valley_bake_chain.ps1` with a Noema build DAG of recipes. Each node's inputs are content
  ids: the bake exe, the flags (`--ranges-r3 --hero-r4`, `--pos-error`, `--meadow-r2 --flowers-s2 --hero-r4
  --snow-r4`, `kit2`), the PolyHaven textures and upstream outputs. Its outputs are content ids in the external
  blob root.
- Through `Noema.Incr`, a node re-runs only when one of its input ids changes. A changed renderer never re-bakes.
- Acceptance is EB: the 32 `world` rows. Bakes run under fs grants scoped to their input directories and one
  fresh output directory. The chain refuses a non-empty output directory today, and Noema keeps that refusal.
- **Assets stay data.** Noema stores hashes and paths, never 3.8 GB in SQLite. The blob root is verified on use:
  size, then sha256 when the size matches, as `valley.golden`'s `--verify-data` does.

### 4.5 Authority and the sandbox

Noema's four sets (SPEC §6) apply. At S0–S3b, though, effects are performed by **nyn's executor, not by Noema's
runtime**, so Noema's per-request `hostPlan` is never consulted inside the run. Honest consequence: until a
boundary filter exists, the *enforced* set is what the OS sandbox enforces, and Noema's *requested* set is a
declared manifest, not a derived one. Two steps close that gap:

1. **S0: derive requested from the Command type.** The valley's command families are a closed set in
   `libraries/program/src/program.nyn` and `wire.nyn`. A recipe declares which families the program's Command
   values can carry. `nyn describe --query effects` gives inherited effects, and a mechanical cross-check uses the
   golden trace's observed families. Requested for the valley:

   | capability | scope (golden/headless) | why |
   |---|---|---|
   | `host.fs.read` | `world_imp` root, spv root, the scene file's and ncam's directory, the server inbox | world load, `DS_OPEN`, scenes, requests |
   | `host.fs.write` | one fresh output root (PNGs, raw, `opens.txt`, result and done files) | captures and answers |
   | `host.gpu.device` | unscoped, or scoped to adapter LUID (decision D4) | the device-stream families |
   | `host.console.write` | unscoped | stdout census and status lines |
   | `host.env` | names `NYN_HOST_TRACE`, `NYN_HOST_REPLAY`, `NYN_DV_PASS_TIMING`, each valued inside a granted fs root | gate instruments |
   | `host.window` | **not requested** headless; requested only by a play recipe (`--window`, `--present`) | |
   | `host.clock` | not requested by golden runs (`--fly` reads the wall clock; golden uses holds and stills) | |
   | network | none, ever | sandbox has no network constructor |

   Replay (E3) runs with `host.gpu.device` **not granted**. The runtime performs no command in replay
   (`docs/host-trace.md`), so a passing replay under a no-GPU sandbox also demonstrates the authority claim.

2. **S2 or later: a boundary filter.** The runtime calls `nyn_program_step` and hands commands to the executor
   in one place (`nyn_runtime.c:3484`). A generated C function sits between them and refuses commands outside
   the effective policy as **events**. Nyn already turns refusals into data (`file_written` status 5,
   `write_refused`), so refusal changes no program semantics.

   The filter's decision is `Noema.Authority.authorize`, compiled from the same pure definition, with its
   non-escalation theorem. Path subjects come from `file_read`/`file_write` paths; device commands map to one
   `gpuDevice` capability. This makes *enforced* ⊆ *effective* checkable per command rather than per process.

   Trusted: the filter's C rendering and the runtime's dispatch. Proven: the decision function.

**What the sandbox must allow** (changes to `ffi/noema_sandbox.c`, a new `SandboxConfig` profile `gpu`):

- **Vulkan in the AppContainer.** The process must load `vulkan-1.dll` from System32 (staging copies only the exe;
  system DLLs load normally), read the ICD registration and the driver store, and open the display adapter's
  device. **Unverified.** M3 is a probe that answers it before anything else depends on it. If an AppContainer
  without capabilities cannot open the GPU, the fallback is a restricted token + Job Object with no AppContainer:
  weaker filesystem isolation (ACL-based instead of capability-based), stated as such in `docs/SECURITY.md`.
- **Limits.**
  - Memory: taken from the policy. Gigabytes, set once the renderer's peak is measured in M3/M6.
  - CPU: taken from the policy.
  - Wall time: taken from the policy; a server session runs as long as the request set needs.
  - Active processes: stays 1 for runs. The executor's threads are threads.
- **UI.** Headless needs no desktop, so `JOB_OBJECT_UILIMIT_*` stay. The `window` profile drops `UILIMIT_DESKTOP`
  and `UILIMIT_HANDLES` only for play recipes.
- **Events.** Nyn's server reads `--events` from a named pipe. Two options:
  - the shell creates the pipe with a DACL granting the AppContainer SID;
  - the shell passes an anonymous pipe through the exact handle list as stdin, if the runtime accepts `--events`
    from stdin (unverified, open item O2). A per-step events file inside a granted directory is the fallback.
- **Environment.** The `host.env` names are added to the minimal environment.
- **The build profile.** `nyn.exe` runs clang as a child process twice per program. Like `lean`/`leanc` today, the
  S0 recommendation is to run the pinned compiler **outside** the program sandbox as a trusted toolchain step,
  with inputs and outputs hashed. A sandboxed build (process quota plus read-only source grant) is decision D3.

### 4.6 Where this approach breaks (honest account)

1. **Day-one byte identity is close to a tautology.** S0 proves that Noema can drive nyn, not that Noema
   understands nyn. Its value is the scaffolding: the content-addressed recipe, the authority manifest, sandboxed
   GPU execution, replay and render methods, and evidence. Its risk is that the strangler stalls at S1, with nyn
   "inside" Noema in name only. Each later milestone therefore names the nyn code it retires from the valley's
   trusted set (§6), so stalling is visible.

2. **Nyn's compiler has no mid-pipeline seam.** The only exchange formats are source text (in), and `.ll`/`.spv`
   and the step ABI (out). There is no MIR dump or MIR input (equivalence-tooling.md §1.1). So "move one compiler
   pass into Noema" is not possible; only whole-output seams are. That is why S3 goes by output unit (kernel
   file, foreign leaf, whole step) rather than by compiler pass. Adding a MIR seam to nyn would work against the
   consolidation's minimal-compiler goal; I do not propose it.

3. **`foreign pure` only fits leaves.** The state machine (`State`, `Buffer`s that flow into the result, the
   wire) cannot cross it, so S3b reaches only part of the host. The jump from S3b to S3c is large:
   - `Noema.Nyn` must cover all of the host fragment;
   - `Noema.Backend.LLVM` must cover nyn's ABI: aggregates by address, the per-step arena versus state heap
     decision, last-use release, and the wire.

   It is still checked by one rung (E3), and E3 has already caught nothing less than a full code generator swap.

4. **Noema's existing native path cannot carry the valley.** Boxed `IRValue`, `List` environments and `partial`
   functions through leanc would be far slower than nyn's deleted native back end. That back end was already
   rejected: 5x slower bake, 1% low fps of 9.7 against 23.0 (ADR 0001). So host code must go through LLVM, and
   clang stays trusted. That is the ADR 0001 position too. A Noema-owned machine back end is out of scope here.

5. **Floats and proofs.** A pure softfloat model makes Noema-side f32 semantics provable but slow to evaluate. It
   matters only for checking and differential tests, never for the shipped exe. Using Lean's opaque `Float32`
   instead would need a `noema-audit` exception, and it would make float lemmas unprovable.

6. **Kernels need byte identity, not equivalence.** With golden-1 byte-exact and `@contract` present, any SPIR-V
   difference that changes rounding breaks E4. The Noema SPIR-V emitter must reproduce nyn's instruction order
   and IDs. That is a port of nyn's emitter's *choices*, not a free re-derivation. If the owner prefers a
   better-designed emitter, that path drops to "within golden-0 floor plus owner sign-off" per kernel, which is
   the expensive rung.

7. **The target moves.** The consolidation (PLAN.md M5–M9) moves files (changing `DIFile` paths and E0),
   recaptures the golden on look landings, and merges crates. Noema pins to a golden commit and **re-imports**
   by manifest at checkpoints. Owning S1 objects while nyn's tree still moves needs a rule (decision D5).

8. **Not everything is observable at the boundary.** E3 cannot see executor or driver behaviour (host-trace.md
   "What a replay cannot see"). That is why E4 stays the final check at each milestone.

If the evidence forced a different shape, it would be this: **stop at S1 plus the S3a kernel seam**, and keep
nyn's host compiler as a permanent trusted back end. I would recommend that if, at M10, `Noema.Nyn` cannot be
made to agree with `nyn check` on the host fragment without reimplementing most of `nyn-checking` (59,868 lines).
That decision point is explicit in §6.

---

## 5. Headless screenshots: where the tooling goes

**Principle.** The capture belongs to the valley program. Captures are commands the program emits (readback of
the output texture after tonemap and dither, PNG encode in `libraries/png`, `file_write`). The server, stills,
`--capture-at` and `repeatable` mode are program code (`serve.nyn`, `frame.nyn`, `scene.nyn`). Because Noema runs
the **same program**, Noema's screenshots are nyn's screenshots byte for byte. A Noema-side "grab the GPU image"
capability would bypass the program's own output path and the authority model, and it could not be byte-equal.
It is rejected.

What goes where:

| piece | home | reason |
|---|---|---|
| capture, poses, warm-up, per-pose reset, `repeatable` | the valley program (unchanged) | it is the behaviour under test |
| supervisor (start, events pump, inbox/outbox, GPU lock, idle release) | **`NoemaShell.Render`**: a port of `serve/serve.ps1` + `submit.ps1` (protocol in README "Render server"). At M6 it may first call `serve.ps1` as a trusted external harness, then replace it | it does I/O, processes and locks, so it is shell. The decisions (which poses, which grants, which limits) are pure |
| API methods | `render.poses` (artifact, world id, spv id, scene id, ncam id, size, warm-up → PNG content ids, per-pose `gpu_us`, env record); `render.compare` (two PNG sets + names → per-pose byte/pixel table, exit 0/1/2 like `golden/compare.py`); `exec.replay` (trace id, artifact → divergence report); `render.sheet` | the same shape as `compile.native`/`exec.native` in `NoemaShell/ExecMethods.lean` |
| pose sets | `.ncam` files as content blobs; `golden.ncam` (33 keys) + `golden.names` are the default set. Any round's `.ncam` + names file works unchanged | Noema and nyn renders of the same poses compare by construction |
| contact sheet, judge | `tools/nemora_render/contact_sheet.py`, `golden/sheet.py`, `tools/nemora_render/judge` (`score`, `noise`, `sheet`), run by `render.sheet`/`render.judge` as trusted analysis steps over output PNGs, outside the program sandbox, with `python -I` | they read only PNGs. Reusing them keeps one judge across Noema and nyn, as the rounds playbook requires |
| environment refusal | the shell reads GPU name, driver, `vulkan-1.dll` and `ucrtbase.dll` hashes before a run and answers exit 2 when they differ from `valley.golden` `env` rows | a pixel comparison on another machine proves nothing |

A request flows like this. `render.poses` takes the GPU lock, then launches `nemora_render <world> <spv> --serve
<instance> --size 1600x900 --events <pipe>` under the `gpu` profile with the grants of §4.5. It writes one request
(`ncam`, `out`, `scene`, `warmup = 60`, `timing = 1`), pumps events until the `.done` marker, hashes the PNGs into
the blob root, stops the server and releases the lock. `render.compare` against `golden1/render/g1` then gives
the 33-row table. Recording a fresh host trace is the same call with `host.env NYN_HOST_TRACE` granted to an
output root. This is exactly how `golden1/gpu_turn.ps1` captured golden-1.

---

## 6. Milestones (ordered by dependency; no durations)

Each milestone is a Workgraph task under WG-6229 with these criteria. "Retires" names what leaves the valley's
trusted set.

| # | milestone | depends on | touches | acceptance (mechanical) |
|---|---|---|---|---|
| M0 | Pins and blob root | — | `Noema.Foreign.Recipe` (`ToolPin`), `NoemaShell` blob root | `noema toolchain verify` reproduces the `env` rows and `nyn.exe` hash of `valley.golden`; exits 2 on any mismatch; a planted wrong clang is refused |
| M1 | Source import and projection | M0 | recipe `SourceSet`; import of the 10 programs' closures from the golden commit | projected tree's per-file sha256 equals `git ls-tree` blob content of the golden commit for every file in the closures; zero extra files |
| M2 | `compile.nyn` (S0 build) | M1 | `NoemaShell.NynBuild`, API method | the 10 programs built from the projected tree: E0 exe/spv equal to nyn-built from the same tree; `golden check --tier 1` on Noema's artifacts exits 0 |
| M3 | GPU sandbox probe | — (parallel to M1–M2) | `tools/probe` (Vulkan instance, device, one compute dispatch, readback), `ffi/noema_sandbox.c` profile `gpu`, configurable limits | probe passes headless in the `gpu` profile and **fails closed** without it; same probe under the default profile fails; result recorded in `manifest/implementation.json` |
| M4 | Authority vocabulary | — | `Noema.Authority.Host`/`Policy`: `gpuDevice`, `env`, `window`, `procSpawn`; manifest derivation from declared Command families | `default_deny` and the non-escalation theorem extended to the new kinds (in `manifest/theorems.json`); `noema-audit` 0 violations; the valley manifest lists exactly the §4.5 table |
| M5 | `exec.replay` under no GPU | M2, M4 | `NoemaShell.NynExec` | golden-1 trace replayed into the Noema-built exe **without** a `gpuDevice` grant: 0 divergences, 1,111,613 commands, exit 0; a planted constant change gives exit 1 naming the step and command |
| M6 | `render.poses` + `render.compare` | M3, M5 | `NoemaShell.Render` (calls `serve.ps1` first, then the native supervisor) | 33 of 33 PNGs byte-identical to `golden1/render/g1`; exits 2 when an `env` row differs |
| M7 | Bake DAG | M2, M3 | recipe DAG replacing `valley_bake_chain.ps1` | the 32 `world` rows match from a fresh output root; a second run re-executes 0 nodes (Incr cache hit) |
| | **S0 complete: Noema produces and screenshots the valley, byte-identical** | | | |
| M8 | Declaration ingestion (S1) | M2, D1 | `SemObject.foreignDecl`, `Canon`/`Persist`/`Deps`; import from `nyn check --canon` TSV + reflection | projection gives E1 program digests equal for the 10 programs; Noema's dependency closure from the entries equals the TSV's `reachable` set |
| M9 | Transactions with golden obligations | M8 | `Noema.Txn` obligations for foreign objects | a rename txn commits with E1 evidence; a constant change is rejected without E3/E4 evidence; planted-fault fixtures for each rung |
| M10 | `Noema.Nyn` value fragment (S2) and the decision point | M8, D2 | dialect syntax, typing, softfloat, evaluator | for `libraries/math`, `png`, `zstd`, `engine/nemora_world/cnum`: Noema's checker accepts exactly the declarations `nyn check` accepts, refuses the language-rule fixtures; `Noema.Nyn.eval` agrees bit-for-bit with nyn-compiled code on samples extracted from the golden trace's calls. **Owner checkpoint:** continue to S3b/S3c, or stop at S1 + S3a (§4.6) |
| M11 | SPIR-V emitter (S3a) | M10 | `Noema.Backend.Spirv` | per kernel file: bytes equal nyn's `.spv` (E2); when all 171 match, `nemora_kernels` leaves the recipe and E4 is 33/33. **Retires `spv_*` + `nyn-spirv` from the trusted set** |
| M12 | Host leaves via `foreign pure` (S3b) | M10 | `Noema.Backend.LLVM` (leaf subset); nyn source edits replacing bodies with foreign declarations | E3 0 divergences after each swap stack; fly-through 1% low within the repeatable-render benchmark floor |
| M13 | Whole step (S3c) | M12, boundary filter (§4.5) | full host fragment in `Noema.Nyn` + LLVM emitter for the step ABI and wire | `nyn.exe` absent from the valley recipe's `ToolPin`s; E3 0 divergences over the full trace; E4 33/33; EB still matches with bakes built the same way. **Retires nyn's host lowering, optimiser and front end from the valley's trusted set** |

M1–M2, M3 and M4 can proceed side by side. M5 needs M2+M4, M6 needs M3+M5, and everything from M8 on needs S0.

---

## 7. Risks, owner decisions, first steps

**Risks**

- **R1. Vulkan in an AppContainer is unknown.** M3 decides it. The fallback weakens isolation and must be stated.
- **R2. The consolidation moves the tree and recaptures the golden.** Pin, re-import at checkpoints, and never
  mix a Noema change and a nyn move in one stack (the compiler.md R1 rule).
- **R3. Stall at S1.** Mitigated by the M10 checkpoint and by naming the retired code per milestone.
- **R4. Frame time.** Foreign calls in S3b block inlining. The fly-through is part of M12's acceptance; a fix
  never cuts quality.
- **R5. Large data.** Traces of 5.4 GB and a world of 3.8 GB live in the external blob root with verify-on-use,
  never in SQLite.
- **R6. Machine contention.** Every GPU method takes the existing GPU lock. Replay (432 s CPU) runs as a heavy
  CPU job once per stack, not per change (the stacked-testing rule).

**Owner decisions**

- D1: add a `SemObject` kind for foreign declarations (recommended), or keep nyn only in the recipe table.
- D2: pure softfloat (provable, recommended) or Lean `Float32` with an audit exception.
- D3: does the pinned nyn compiler run unsandboxed as a trusted step (as lean does), or in a sandboxed build
  profile with a process quota?
- D4: the scope of `gpuDevice`: unscoped, or per adapter.
- D5: once S1 objects exist, which side is authoritative for valley source: Noema (nyn's tree becomes a
  projection) or nyn's git (Noema re-imports)?
- D6: kernels by byte-identical port of nyn's emitter's choices (recommended for golden-1), or a redesigned
  emitter judged against a floor.
- D7: whether S3b/S3c are wanted at all, or S1 + S3a is the destination (M10 checkpoint).

**Open items to verify**

- O1: the renderer's peak memory, to set the policy limit.
- O2: whether `--events` reads stdin.
- O3: whether `nyn describe --query effects` reaches command families precisely enough to derive the requested set.

**What I would do first:**

1. **M3, the GPU sandbox probe.** It is the one fact that can force a different authority design, and it touches
   nothing else.
2. **M0 + M1 + M2.** These show E0 byte identity of a Noema-driven build of all 10 programs.
3. **M5.** The golden-1 replay under a no-GPU grant. It is CPU only, so it can run before the GPU path is
   settled, and it is the rung every later step depends on.

---

## 8. Files relied on

Noema:
- `C:\dev\noema\docs\SPEC.md`
- `C:\dev\noema\docs\agents\BRIEF.md`
- `C:\dev\noema\manifest\implementation.json`
- `C:\dev\noema\lakefile.lean`
- `C:\dev\noema\Noema\Core\Syntax.lean` (Prim)
- `C:\dev\noema\Noema\Graph\Object.lean`
- `C:\dev\noema\Noema\Authority\Host.lean`
- `C:\dev\noema\Noema\Authority\Policy.lean`
- `C:\dev\noema\Noema\Backend\LeanGen.lean`
- `C:\dev\noema\Noema\Backend\Host.lean`
- `C:\dev\noema\Noema\Build\Named.lean`
- `C:\dev\noema\NoemaShell\ExecMethods.lean`
- `C:\dev\noema\NoemaShell\NativeBuild.lean`
- `C:\dev\noema\NoemaShell\NativeRun.lean`
- `C:\dev\noema\NoemaShell\Sandbox.lean`
- `C:\dev\noema\ffi\noema_sandbox.c`
- worktree branch `agent-a9aacffb5fcefe6d2` (`Noema/Wasm/*`, unmerged)

nyn (`C:\dev\rho`, `main`):
- `README.md`, `VISION.md`
- `docs\pure-nyn.md` (§2, §4.5, §5, §6)
- `docs\host-trace.md`
- `docs\adr\0001-native-code-generator.md`
- `docs\playbooks\rounds.md`
- `tests\golden\valley.golden`
- `scripts\golden.py`
- `scripts\valley_bake_chain.ps1`
- `tools\nemora_render\build.nyn`
- `tools\nemora_render\src\main.nyn`
- `tools\nemora_render\src\scene.nyn`
- `tools\nemora_render\README.md` (Stills, Render server, Repeatable renders)
- `tools\nemora_render\judge\README.md`
- `tools\nemora_render\serve\`
- `tools\nemora_kernels\src\geometry_vg_traverse.nyn`
- `libraries\program\src\program.nyn`, `wire.nyn`
- `engine\camera\src\libm64.nyn`
- `engine\nemora_world\src\cnum.nyn`
- `runtime\nyn_runtime.c`
- `executors\effect\nyn_effect_device_vk.h`, `nyn_effect_vulkan.h`
- `apps\nyn\src\main.rs` (`--canon`)
- line counts over `crates/`, `modules/`, `apps/`, `runtime/`, `executors/`, `engine/`, `libraries/`, `tools/`

Consolidation (`C:\dev\nyn-consolidate`):
- `PLAN.md`, `compiler.md`, `engine-layout.md`, `equivalence-tooling.md`
- `golden\manifest.txt`, `golden\floor-a-vs-b.md`, `golden\build-determinism.md`, `golden\compare.py`
- `golden\sheets\golden0_1.png` (viewed)
- `golden1\manifest.txt`, `golden1\g1-vs-stack2-on1.md`, `golden1\replay-same.txt`, `golden1\gpu_turn.ps1`,
  `golden1\scenes\golden1.scene`, `golden1\scenes\golden.ncam`
- `native-exp\report.md`
- `cp1\summary.txt`
