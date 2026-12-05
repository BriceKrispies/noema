# Proposal C: port nyn into Noema by meeting at the IR

Task-ID: WG-6229 (proposal C of three independent proposals). Status: proposal, not a decision.

Question: how does Noema come to produce an executable that runs the valley the same as the executable nyn
produces today, and where does the tooling go that makes that executable take in-game screenshots headlessly so
they can be compared against nyn's renders?

Answer in one paragraph. Do not port the surface language first. nyn already has two representations that are
deterministic, closed and on the golden path. Host code has its **optimised whole-program MIR**, at the point where
`nyn check --canon` takes its digests, just before `nyn-llvm`. Kernel code has its **SPIR-V modules**. Make these two
Noema semantic object families: **NMIR** (a frozen exchange encoding of nyn's MIR) and **SPV** (SPIR-V modules). Give
NMIR a Lean semantics: softfloat, byte memory, a small-step machine and an oracle interface for foreign calls. Port
nyn's LLVM text emitter onto NMIR in Noema. Keep nyn's C runtime and effect executor as a pinned, trusted host
component, with a Noema authority gate added at the step boundary. Then judge the Noema-built executable rung by rung
against nyn's own outputs, which are already byte-deterministic: NMIR bytes, then canon digests, SPIR-V bytes, `.ll`
bytes, exe bytes, host replay of the golden-1 trace (1,111,613 commands), and finally pixels (golden-1 is
byte-repeatable over 33 poses). Screenshots need no new mechanism. The valley program already renders headlessly
and encodes its own PNGs (`--stills`, `--serve`), so they come with the program's NMIR. Noema contributes only the
sandboxed launch and the verdict. The surface syntax and the checker come last, as an ingestion pipeline whose
acceptance check is exact: Noema's NMIR has the same canon program digest as nyn's.

Where stance C breaks is said plainly in §4.9 and §7. In short: kernels have no mid-level IR (HIR goes straight to
SPIR-V), so on the device side the meeting point is SPIR-V and not an IR that Noema lowers. Until the late milestones,
Noema re-emits code nyn's front end produced. The trusted base grows by clang/LLVM, the C runtime and executor, and
the Vulkan driver.

---

## 1. What "works the same as nyn's executable" means, and how to check it

### 1.1 The reference

- **Golden-1** (owner sign-off 2026-12-04, `C:\dev\nyn-consolidate\golden1\manifest.txt`):
  - build `consolidate eba54214b`;
  - scene `golden1.scene` (the golden-0 scene with `repeatable = 1`);
  - 33 poses from `golden.ncam` at 1600x900, warm-up 60, rendered by one render-server session;
  - world `C:\dev\target3-r4\world\world_imp` (3.8 GB, reproduced by the bake chain, WG-6163);
  - a sha256 per PNG;
  - a host trace `golden1\trace\` (`steps.bin` 236 MB, `blobs.bin` 5.5 GB).
- Measured properties of golden-1:
  - two sessions are 33/33 pixel-identical (`golden1/g1-vs-stack2-on1.md`);
  - replaying the trace into the same exe shows 0 divergences over 760,868 command lists and 1,111,613 commands, in 432 s
    (`golden1/replay-same.txt`).
- **Golden-0** (`golden/`, c92c00431, no `repeatable`) is not byte-repeatable. 2 of 33 poses are identical. The others
  differ on 0.001–3.6 % of pixels, with a maximum channel difference of up to 93 (`golden/floor-a-vs-b.md`). Golden-0
  is the fallback floor only: a pose is "within floor" when it differs from the reference no more than golden-0's a/b
  pair did for that pose. **The primary criterion is byte equality against golden-1.**
- **Build reference.** Two builds of the same commit give byte-identical `.ll`, `.opt.ll`, `.traced.ll`, `.o`, `.exe`
  and all 193 SPIR-V modules (`golden/build-determinism.md`, `golden/build.hashes` = `build2.hashes`). Compiler
  outputs are therefore a valid oracle at the byte level.
- **The reference has to be pinned on both sides.** The world (sha256 per file), the spv directory, the scene, the
  ncam, clang 23.1.3 (`nemora_render.exe.build.json`), ucrtbase (transcendentals go through `nyn_crt_*`), the Vulkan
  loader, and the GPU and driver (GTX 1080 Ti here). A rung whose environment differs from the reference's answers
  **"proved nothing" (exit 2)**, never "different".

### 1.2 The ladder for a Noema-built executable

A rung is mechanical: a comparison of bytes or of command streams with exit 0 equal, 1 different and named, 2 could not
judge. The ladder deliberately mirrors the consolidation's ladder (`nyn-consolidate/equivalence-tooling.md` §2), so the
same tools judge both projects.

| rung | compares | pass means | cost |
|---|---|---|---|
| **N0 NMIR round trip** | `encode(decode(nyn.nmir))` against `nyn.nmir`, and the Lean verifier over every function | Noema holds exactly the program nyn produced | Lean only |
| **N1 canon digests** | Noema's per-function digest table (canon.rs's algorithm, in Lean, over NMIR) against `nyn check --canon` TSV, row by row, plus the program digest | Noema computes nyn's notion of "same code"; later front-end work can be judged at this rung | Lean only |
| **N2 SPIR-V bytes** | every module Noema emits (re-encodes) against nyn's 193 `spv-raw` modules and the 161-file `spv` directory with `manifest.json` | the device runs the same instructions | Lean only |
| **N3 `.ll` bytes** | Noema's LLVM text against `nemora_render.ll` (60,134,392 bytes) and `nemora_kernels.ll` | Noema's emitter is nyn-llvm, function for function | Lean only |
| **N4 exe bytes** | `.opt.ll` → `.traced.ll` → `.o` → `.exe` with the clang arguments recorded in `build.json`, linked with the same runtime objects; sha256 against `nemora_render.exe` | everything below holds by construction, given equal SPIR-V and world | clang + link |
| **N5 host replay (R3)** | `nyn replay-host golden1/trace <noema exe>`: every command byte-equal, uploads by SHA-256 | the host program behaves the same at the effect boundary over the whole golden trace. Because Nyn is pure, this is complete for the host | CPU, one run (432 s with LLVM code) |
| **N6 pixels** | a render-server session of the Noema exe over the 33 poses; PNG sha256 against the golden-1 manifest; `golden/compare.py` table | the invariant the owner named | one GPU turn |
| **N7 reference semantics** | Lean NMIR machine against the native exe, on bounded runs (§4.3) | Noema's *meaning* of the program agrees with what runs | CPU, bounded |

**Byte rungs (N2–N4) compare against the golden-1 build** (`C:\dev\nyn-consolidate\stack2\build`, `eba54214b`), so
they share an origin with the trace and the PNGs. §2.2's sizes come from the c92c00431 build, which has the same shape.

Logic of the ladder:
- N2 ∧ N4 ⇒ N6, given the pinned world and driver and golden-1's repeatability.
- N2 ∧ N5 ∧ an unchanged runtime and executor ⇒ N6.

N4 is expected to hold at the first exe milestone. It stops holding once Noema changes code generation (its own
optimisation, the authority gate in the runtime, a different link order). From then on N5 is the routine behavioural
rung and N6 confirms once per round, exactly as the rounds playbook (`docs/playbooks/rounds.md`) runs the GPU.

---

## 2. Measured inventory

All counts are `wc -l`, `grep -c` or `ls` on `C:\dev\rho` `main` (HEAD `17f5709de`, after the consolidation's native
back-end deletion) and on the golden build directories. Nothing was built or run for this proposal. Figures quoted from
other reports are marked with their source.

### 2.1 Sizes

| part | lines | note |
|---|---:|---|
| compiler Rust: `crates/` | 79,186 | `*.rs` |
| compiler Rust: `modules/` | 223,170 | front end, checking, lowering, optimise, LLVM, build |
| compiler Rust: `apps/` | 103,518 | driver and auxiliary apps |
| of which on the golden path | ~157k code lines | `compiler.md` §1.3, measured at c92c00431 |
| `crates/nyn-mir` | 9,353 | the MIR: 53 opcode constants (two are debug-only), 6 terminators, a table-driven verifier (`verify.rs` 504) |
| `modules/nyn-llvm` | 5,119 | MIR → LLVM text, plus `trace::instrument` (the probes pass between `.opt.ll` and `.traced.ll`) |
| SPIR-V emission (`nyn-lowering/spv_*` + `crates/nyn-spirv`) | 7,631 | HIR → SPIR-V directly; **kernels never pass through MIR** |
| `modules/nyn-build/src/canon.rs` | 791 | the R1 canon digests (WG-6174) |
| C runtime (`runtime/`) | 13,990 | step loop, buffers/arenas, `nyn_crt_*`, host trace (953), inspect, profile |
| C executors (`executors/effect`, `executors/work`) | 48,471 | Vulkan device stream, files, windows, input, work pool |
| `engine/` (Nyn) | 126,863 | 35 packages |
| `libraries/` (Nyn) | 42,365 | |
| valley host sources (the 17 directories `tools/nemora_render/build.nyn` adds) | 39,397 | `nemora_render` |
| valley kernels (`tools/nemora_kernels/src`) | 24,291 | 109 files, 209 `@kernel`, 170 `@contract`, 104 `@order_free`, 23 `@order_pending` |
| bake chain (8 programs + `valley_export`) | reaches 134k Nyn | `PLAN.md` §1 |

### 2.2 Emitted artifacts (golden build, c92c00431)

| artifact | size |
|---|---|
| `nemora_render.ll` | 60,134,392 B; 2,999 `define`, 65 `declare`; plain `fmul`/`fadd` with no fast-math flags |
| `nemora_render.opt.ll` / `.traced.ll` | 28.2 MB / 28.2 MB |
| `nemora_render.exe` | 3,768,926 B |
| `nemora_kernels.ll` | 59,487,183 B |
| SPIR-V | 193 modules (`spv-raw`); `spv_dir.py` maps them to the 161-file `spv` directory and `manifest.json` |
| world `world_imp` | 3.8 GB of `.pak` files and `world.idx` |
| golden-1 host trace | 5.4 GB |

Final compile step (`build.json`): `clang --target=x86_64-w64-windows-gnu -O2 -mno-incremental-linker-compatible
-Xclang -disable-llvm-optzns -c nemora_render.traced.ll`. LLVM's optimiser runs in the earlier `.ll` → `.opt.ll` step.

### 2.3 IR levels and how stable each one is

| level | exists as | deterministic | serialised | stable across compiler refactors | usable as the meeting point? |
|---|---|---|---|---|---|
| surface Nyn + `build.nyn` | text | n/a | yes | yes (the spec, 5,332 lines) | it is what A/B start from; 157k lines of Rust stand between it and bytes |
| HIR | Rust data | yes | **no** (one ownership dump) | no | no |
| **optimised whole-program MIR** (host) | Rust data at `crate::release`, after `nyn-optimize` and symbol resolution | **yes**: `.ll` is a pure function of it and is byte-repeatable; canon digests are taken here | **no**: hashed by canon.rs, never written | **the opcode set is closed and table-checked** (`opcodes.rs`: "a new opcode cannot be added without saying what it looks like"); spec §145 ties MIR changes to the generators | **yes, after one export flag** |
| canon digest table | TSV (`nyn check --canon`) | yes | yes | yes, by design (names and placement excluded) | no: a check, not a program. It is the cheapest *rung* |
| LLVM IR text | `.ll` on disk | yes, byte-identical | yes | follows the MIR one to one; carries mangled names, `DIFile` paths and debug metadata | a candidate, rejected: §4.1 |
| **SPIR-V** (device) | `.spv` on disk | yes, byte-identical | yes | externally specified; `OpName`-free and entry named `main` (canon.rs) | **yes: the only one for kernels** |
| host command stream | host trace | yes, with `repeatable = 1` | yes (`docs/host-trace.md`) | the program's ABI | it is the behavioural *rung* (N5), not a representation |

### 2.4 Language features the valley uses (counts over the host sources (H, 39,397 lines) and kernels (K, 24,291 lines))

- **Scalars and floats.** `f32` appears on H 1,415 / K 3,303 lines, `f64` on H 410 / K 0, `u64` on H 1,746 lines. MIR
  has `FLOAT_ARITH`, `FLOAT_COMPARE`, `FLOAT_SQRT`, conversions, `FLOAT_CONVERT` and `BITCAST`. Float results must be
  bit-exact IEEE binary32/64 with no contraction on the host (the plain LLVM `fmul` above). Kernels decorate every
  float result `NoContraction` except where `@contract` is set.
- **Transcendentals.** 25 `nyn_crt_*` entry points (`sinf` … `powf`, `fmod`) route to ucrtbase. These are the
  `target-approximate` profile (`docs/numeric-profile.md`), so their values are an input of the platform, not part of
  the language's definition.
- **Vectors.** `vec3` appears on H 326 / K 601 lines. There are 15 MIR `VEC_*` opcodes (splat, build, arith, shuffle,
  lane, mask reduce, load/store).
- **Aggregates and memory.** `:: struct` H 287 / K 206, `:: variant` H 35, fixed arrays `[N]T` H 125, `Buffer(T)` on
  H 1,292 lines. In MIR, memory is explicit: `LOAD`, `STORE`, `FIELD_ADDRESS`, `ARRAY_ELEMENT_ADDRESS`,
  `SLICE_ELEMENT_ADDRESS`, `AGGREGATE_COPY`/`ZERO`, stack objects and blobs. `Buffer` lives in runtime arenas
  (`nyn_buffer_alloc`, `_grow`, `_concat`, `_release`).
- **Ownership.** `own` appears H 810 / K 133. It is resolved before MIR (last-use releases and moves, `docs/ownership.md`),
  so MIR only sees calls and copies.
- **Control.** `loop`/`recur` H 566/634, `match` H 123, `with {` H 510. By MIR these are SSA blocks with block parameters
  and six terminators (`Branch`, `ConditionalBranch`, `Switch`, `Return`, `Unreachable`, `Trap`), plus `TAIL_CALL`.
- **Generics.** Type parameters appear on H 71 lines. They are monomorphised before MIR.
- **Compile-time code.** None in the valley sources (`#run`/`#assert`: 0). `build.nyn` is the only compile-time input,
  and it is evaluated by the comptime VM.
- **Effects.** None in Nyn. `step(state, events) → (state, commands)`. The host loop calls `nyn_program_init` and
  `nyn_program_step` (`runtime/nyn_runtime.h:102-121`).
  - Command variants include `file_read`, `file_write`, `read_pack(_async)`, `connect`/`send`, `window_open`,
    `present_pixels`, `pointer_capture`, `gpu_open*`, device-stream (`DS_*`) runs and `submit_audio`
    (`libraries/program/src/program.nyn:408ff`).
  - `foreign pure "C"` is declared in 14 places in H, all in `libraries/math` and similar. `foreign` is forbidden in
    kernels (spec §135).
- **Kernels.** `atomic_*` on 509 lines, `barrier` on 172, workgroup shared memory, `@binding` on 1,996 lines, compute
  plus a few raster stages (`@early_depth_test`, `@location`, `@interpolate`).
- **Parallelism on the host.** None in the valley sources: no parallel attributes. The work executor exists in the
  runtime.
- **FFI to Vulkan and windowing.** None in Nyn: all of it is in `executors/effect` (C, `LoadLibraryA(NYN_VK_MODULE)`).
  The program links `kernel32` and `gdi32` (`build.nyn`).

### 2.5 Run-time dependencies of the valley executable

- `nemora_render.exe` = the LLVM-compiled program + `nyn_runtime-release.o` + `nyn_effects-release.o`.
- System DLLs: kernel32, gdi32, ucrtbase, and `vulkan-1.dll` loaded at run time, with the GPU driver's ICD.
- Inputs:
  - the world directory (read, 3.8 GB);
  - the spv directory (read at `DS_OPEN`);
  - the `.ncam` and scene files (read);
  - an output directory (write: PNGs, `nemora_render_raw.raw`, `opens.txt`, request results);
  - in server mode, an events file or named pipe (`--events \\.\pipe\nemora-rserve-<pid>-<n>`).
- Environment it reads: `NYN_HOST_TRACE`, `NYN_HOST_REPLAY`, `NYN_DV_*`, `NYN_TRACE`, `NYN_INSPECT`, all off by default.
- **No network** (`connect` exists in `Command`, and the valley never sends it). **No window when headless**
  (`--stills`, `--serve`, `--present none`).
- The GPU lock (`Global\nyn-gpu-heavy`) is taken by the supervisor `serve.ps1`, not by the exe.

---

## 3. Gap list: Noema today against these needs

Noema facts are from `docs/SPEC.md`, `manifest/implementation.json` and `Noema/**` at `61e9e0e`: 72 Lean files and
26,169 lines including the shell.

| need | Noema today | gap |
|---|---|---|
| fixed-width integers u8…u64, i128 helpers | kernel `int` (unbounded), `u64`; Wasm `i32`/`i64` | NMIR integer widths 1/8/16/32/64 with wrapping, signed/unsigned compare, shifts with defined traps |
| IEEE binary32/64, bit-exact | **none**: no floats in the kernel, IR or Wasm (`ValType = i32 \| i64`). Ingest refuses `Float` | a Lean softfloat (RNE add/sub/mul/div/sqrt, conversions, compares, NaN payload rules as LLVM/x64 produce them); `f16` conversions (`nyn_f16_to_f64`) |
| byte-addressed memory, pointers, stack objects, blobs | Wasm interpreter has a `ByteArray` linear memory with little-endian `readLE`/`writeLE` (`Noema/Wasm/Interp.lean:158-170`) | an NMIR memory model: flat little-endian memory, stack frames, read-only blobs, runtime arenas; out-of-bounds as defined traps |
| SSA with block parameters, ~51 opcodes, 6 terminators, vectors | Compile.IR is a functional closure IR (unary functions, boxed tagged values, `List IRValue` environments) | a new object family; Compile.IR is not a target for this code (§4.1) |
| SPIR-V | none | an SPV family: binary codec, round trip, structural validation, `spv_dir` derivation |
| LLVM text emission + clang | the native backend is IR → generated Lean → `lean -c` → `leanc` (`NoemaShell/NativeBuild.lean`). Boxed values, `partial` defs: unusable for a host program that must keep a GPU fed | an NMIR → `.ll` emitter (port of nyn-llvm and `trace::instrument`) and a shell builder that drives pinned clang 23.1.3 and the link |
| a host runtime with buffers, the step loop, the Vulkan executor | `NoemaShell.Rt` (console, files) | adopt nyn's C runtime and executors as a pinned trusted component (§4.5) |
| authority over GPU, windows, input, files in scoped directories | `Kind` = console, clock, random, fs×6, net×3 (`Noema/Authority/Host.lean:26`); default-deny; `authorize` with a non-escalation theorem | new kinds `host.gpu.*`, `host.window.*`, `host.input.*`; a command-level gate (§4.6) |
| sandbox able to run the valley | AppContainer with no capabilities, Job Object with default limits of 256 MiB, 5 s CPU and 10 s wall; environment = SystemRoot + LOCALAPPDATA; only the exe is staged; stdin is a whole string; network none (`NoemaShell/Sandbox.lean`) | a GPU inside the AppContainer (unverified), multi-GB memory and long wall limits, an environment allowlist, a streaming events channel (pipe ACL for the AppContainer SID, or streamed stdin), large read grants |
| object model | `SemObject` is a closed inductive: type, effect, defn, machine, prop, evidence, resource, note (`Noema/Graph/Object.lean:128`) | new kinds (or a family under `resource`). **This is a kernel change and needs the owner's approval** (§7) |
| canon digests, reachability | Noema has canonical encoding and SHA-256 over its own objects (`Noema/Graph/Canon.lean`, `Hash`) | canon.rs's per-SCC digest over NMIR, in Lean |
| front end for Nyn | Ingest covers a Lean subset into the kernel | the whole surface pipeline. Stance C defers it to M11 |

---

## 4. Architecture

### 4.1 The meeting point, and why this one

**Host: NMIR v1**, a byte encoding of nyn's optimised whole-program MIR, written by a new `nyn build --emit-nmir <file>`
at exactly the point `canon.rs` digests (`crate::release`, after `nyn-optimize`, with every `MirSymbol` resolved). Per
canon.rs's own coverage list, NMIR v1 carries "everything `nyn-llvm` reads to emit a function":
- convention, parameters, result, tail reserve and the LLVM attributes the optimiser proved;
- every register's representation, stack object and call signature;
- blocks in table order, with parameters, instructions, immediates and terminators;
- blobs byte for byte;
- symbols: defined ones by index, foreign/runtime/export ones by linker name;
- the program entry, and the `nyn_program_init`/`step` wrappers with the layouts of `S`, `E` and `C`;
- a **separable debug section** (`DEBUG_VALUE`, `DEBUG_LOCATION`, spans, `DIFile` paths, mangled names), so N3 can be
  byte-exact while N1 ignores it.

Why MIR rather than the alternatives:

1. **It is the narrowest closed representation that determines the executable.** The `.ll` is a deterministic
   function of it: nyn-llvm, 5,119 lines. Everything above it (157k lines of front end, checking, monomorphisation,
   ownership, optimisation) is already done by the time it exists. Everything below it (LLVM, clang, the link) is
   external and pinned.
2. **It already has a table-driven well-formedness definition.** `OpcodeShape` rows per opcode, `ClassRule`/`WidthRule`,
   SSA by dominance, and 504 lines of verifier. That is the shape a Lean inductive and a decidable `WF` want. Its size
   (about 51 semantic opcodes, 6 terminators) is a reasonable target for a Lean small-step semantics. LLVM IR's
   poison/undef and attribute semantics are not.
3. **nyn already proves "same code" at this level.** The canon digests define equivalence modulo names and placement
   on MIR. So Noema gets a cheap, exact oracle (N1) for free, and every later Noema-side transformation, including the
   eventual front end, can be judged on it without building.
4. **It is deterministic by measurement**, not by argument: the `.ll`/`.exe`/SPIR-V double-build identity (§1.1).

Rejected alternatives:
- **`.ll` as the meeting point.** It is the same information plus LLVM's syntax, and it is larger (60 MB). Its
  semantics is LLVM's, so a Lean semantics for it means a partial LLVM semantics. Its names are mangled
  (`nyn.<module>.<name>`). In stance C the `.ll` is Noema's *output*, and byte equality with nyn's `.ll` is rung N3.
- **Noema's Compile.IR.** It has the wrong level: boxed values and list environments, no memory, no floats.
  Lowering MIR *up* into it is meaningless. The useful direction is the reverse, a later bonus: Noema's own
  programs lowered from Compile.IR *down* into NMIR would get an LLVM path, floats and arrays.
- **The canon table.** It is a hash, not a program.

**Device: SPIR-V, as is.** nyn's kernels go HIR → SPIR-V directly (`nyn-lowering/spv_*`), so no MIR exists for them.
The evidence forces a change here to stance C as briefed: Noema cannot "emit SPIR-V from the IR", because no shared IR
exists for kernels. The device meeting point is the SPIR-V module itself. canon.rs reaches the same conclusion for
`@contract` kernels: byte identity of the instruction stream is "the only safe notion of 'same'". Noema owns the
modules' identity, decoding, validation and re-encoding. It owns their meaning only later (§4.4).

### 4.2 Noema object families

| family | object | content |
|---|---|---|
| `nmir.module` | one NMIR program | functions, blobs, symbols, layouts; the debug section as a sibling object so edits to debug data never touch code identity |
| `nmir.fn` (optional granularity) | one function | lets Txn/Merge/Incr work per function; content id = canon digest |
| `spv.module` | one SPIR-V module | words; derived `manifest.json` row (stage, workgroup size, bindings) |
| `nyn.inputs` | the world, ncam, scene, spv directory | sha256 per file only. Data is never stored in the snapshot |
| `host.component` | nyn's runtime and executor sources and objects | sha256, clang arguments, the pinned version |

Each family's canonical encoding is its exchange encoding: NMIR v1 bytes and SPIR-V words. `Noema.Graph.Canon` then
gives them content ids, and Rev/Txn/Merge apply unchanged. That is how the valley program becomes a Noema revision
whose history, diffs and rollbacks are Noema's. Whether these become new `SemObject` constructors or a typed payload
under `resource` is owner decision D1 (§7).

### 4.3 Lean semantics of NMIR

Module `Noema.Lo.*`, pure and audited like the rest of `Noema.*`:

- `Lo.Syntax`: an inductive for opcodes, terminators, representations and functions, mirroring `nyn-mir` one to one.
- `Lo.Binary`: encode/decode with the theorem `decode (encode m) = some m`. This follows the existing
  `Noema.Wasm.Binary` pattern, with a decode-rejection policy stated.
- `Lo.WF`: a port of `OpcodeShape` and the verifier as a decidable predicate, with a soundness theorem against a typing
  relation on registers.
- `Lo.Float`: softfloat over `UInt32`/`UInt64` bit patterns with round-to-nearest-even and subnormals. NaN results
  follow what x86-64 SSE produces under LLVM's lowering, which is the platform nyn's goldens fix. This is *definitional*
  floating point that proofs can use. Lean's built-in `Float` is extern-implemented and opaque, so it is useless for
  proofs and is used only in the shell as a differential oracle.
- `Lo.Mem`: a flat little-endian byte memory with stack frames and read-only blobs. Out-of-bounds and null are the
  spec §96 defined traps (`NYN_FAILURE_BOUNDS`, `_NULL`, …), the same categories the runtime aborts with.
- `Lo.Machine`: a small-step machine `step : Prog → Config → Step` with the kernel's outcome shape (value, request,
  failed, stuck, exhausted). Determinism is definitional, as in `Noema.Core`.
- **Foreign calls are an oracle parameter** `Host : SymName → List Bits → Option (List Bits × HostDelta)`:
  - the 25 `nyn_crt_*` (target-approximate by nyn's own definition);
  - the runtime's buffer and arena functions (`nyn_buffer_alloc` and the rest), modelled by a Lean reference
    allocator;
  - `nyn_memcpy`/`memset`, given definitional models.

  A theorem about the program then reads "for every oracle that agrees with ucrtbase on the arguments it is asked", so
  the trust in ucrtbase is explicit.
- `Lo.Step`: the program as a Noema machine. `nyn_program_step` is a function `(StateBytes, EventBatch) →
  (StateBytes, CommandBatch)`, with Buffers resolved through `Lo.Mem`. This is the bridge to Noema's
  `Semantics.Machine` and `Sim.Replay`: a nyn program becomes a pure state machine whose requests are commands. That
  matches Noema principle 4 ("effects are requests; authority is supplied") exactly.

**What it is used for.**
1. N7 differential runs: the Lean machine (compiled natively by Lean) against the native exe on nyn's
   `tests/language` programs, the valley's `init` plus the first K steps of the golden-1 trace, and small bake inputs.
2. Proving Noema-side transformations on NMIR, with forward/backward simulation, as `Compile.IROptSim` already does
   for Compile.IR.
3. Stating the authority theorem over commands (§4.6).

**What it is not used for:** running the full valley trace. 760,868 steps through an interpreter over `ByteArray`
would be far slower than the 432 s native replay. That cost is estimated, not measured; measure it on the first K
steps before planning around it.

### 4.4 Emission

**CPU.** `Noema.Lo.Llvm` ports nyn-llvm: NMIR → LLVM text, mangling, trap-site blobs, debug metadata from the debug
section, and `trace::instrument` for the probes pass. It is pure. The shell builder (`NoemaShell.LoBuild`, beside
`NativeBuild`) runs the pinned clang steps exactly as `build.json` records them:
`.ll` → `.opt.ll` → `.traced.ll` → `.o`, then links with the runtime objects and `-Wl,--no-insert-timestamp`. The build
directory is content-addressed, as in `NativeBuild` today.

Correctness of the emitter is **differential, not proven**: N3 byte equality with nyn, then N5. A Lean proof would need
an LLVM semantics, which is out of scope and says so.

**GPU.** `Noema.Spv` holds a SPIR-V word codec with round trip, a structural validator subset (types, ids,
decorations, entry points, the bindings `spv_dir.py` derives), and `spirv-val` as an external check in the shell. In
the first milestones Noema *re-encodes* nyn's modules; N2 is byte identity.

A SPIR-V *semantics* in Lean is optional and late. It would be per-invocation, with workgroups, barriers and atomics
under an explicit scheduler oracle. The 23 `@order_pending` sites and the 115 atomic-result sites
(`equivalence-tooling.md` §1.3) are exactly where such a semantics would have to expose nondeterminism. Noema emits new
SPIR-V only when it has a kernel front end (M11).

### 4.5 Bakes and assets

- **The world is an input, not a program output, for the valley exe.** It is pinned by per-file sha256 (`nyn.inputs`),
  never copied into the store, and read through a scoped read grant.
- **The bake chain is eight further Nyn programs** (`scripts/valley_bake_chain.ps1`: `valley_export` → `bake_assets`
  → `world_index_valley` → `bake_textures` → `bake_placement` → `bake_terrain` → `bake_aggregates` →
  `bake_impostor`). It takes exactly the same route as the valley: emit NMIR, import, emit, build. Acceptance is world
  hashes against `world_imp`.
- `bake_light` and `bake_impostor` use the device, so they inherit the GPU determinism question. Their outputs are
  compared by hash, with "proved nothing" when the bake is not repeatable on nyn's side either. The consolidation's M0
  answers that question for nyn first.
- Textures (polyhaven) are external inputs, pinned by hash.

### 4.6 Vulkan, windowing and the GPU under default-deny authority

**What runs where.**
- The NMIR-compiled program is pure: it can only return commands.
- All device, window, file and input work is done by nyn's C executor on behalf of commands.

So the authority boundary is the **command batch at `nyn_program_step`**. This is the same seam the host trace
recorder uses (`runtime/nyn_host_trace.c`, `nyn_host_run`).

**The gate.**
- `Noema.Lo.Gate.decide : Policy → CommandView → Decision` is a pure Lean function over the decoded command
  (variant, path argument, device-stream kind). It reuses `Noema.Authority.authorize`, with a non-escalation theorem
  in the same form as today's.
- In the runtime it runs between the step's return and the executor's dispatch. A refused command ends the run with
  "authority denial", which is Noema's `RunOutcome` kind.
- **Implementation choice:** a C transliteration of the gate (a table compiled from the policy) linked into the
  runtime. It is checked against the Lean function **over the whole golden-1 trace offline**: decode `steps.bin` in
  Lean and require the Lean gate and the C gate to agree on all 1,111,613 commands. This is pure and needs no GPU.
  Linking Lean's runtime into the valley exe would also work, but it adds Lean's runtime start-up and allocator to a
  frame-timed program.

**New host kinds** (`Noema/Authority/Host.lean`):

| kind | op | scope subject | the valley requests |
|---|---|---|---|
| `fsRead` (exists) | `host.fs.read` | path | the world dir, the spv dir, the ncam/scene directory |
| `fsWrite`/`fsCreate` (exist) | `host.fs.write` | path | the out dir; in server mode the instance dir |
| `gpuOpen` (new) | `host.gpu.open` | adapter (any \| index \| vendor:device) | yes |
| `gpuSubmit` (new) | `host.gpu.submit` | session opened above | yes (device-stream runs, readbacks) |
| `windowOpen`, `windowPresent` (new) | `host.window.*` | none \| count | **no** when headless; yes for `--window`/`--fly` |
| `inputRead` (new) | `host.input.read` | devices | no when headless |
| `clock` (exists) | `host.clock.now` | — | the runtime supplies ticks; `--fly` reads the wall clock, while stills and serve do not |
| `net*` (exist) | | | **no**: `connect`/`send` are refused, and the sandbox has no network anyway |

The **requested** set for an NMIR program cannot be derived soundly from MIR stores of variant tags without a
dataflow proof. It is therefore *declared* in the program's Noema manifest and *enforced* by the gate. Two checks give
evidence that the declaration is not too narrow:
- the offline trace audit ("every command in golden-1 is admitted by the declared set", which is mechanical);
- a reachability over NMIR of the command constructors' wrapper functions.

**The OS sandbox** (`NoemaShell.Sandbox`) needs these, each a fail-closed extension:

1. A GPU inside an AppContainer with no capabilities. Vulkan ICD discovery reads `HKLM\SOFTWARE\Khronos\Vulkan\Drivers`
   and loads driver DLLs from the DriverStore. Whether an AppContainer token may do both is **unverified**. Milestone
   M8 starts with a probe (enumerate devices, one compute dispatch, read back). If it fails, the fallback is a
   lower-integrity restricted token plus a Job Object instead of an AppContainer for this program class. That is a
   weaker sandbox, and the owner would have to decide on it (D4).
2. Job limits per policy. The defaults (256 MiB, 5 s CPU, 10 s wall) are orders of magnitude below a render session:
   the measured tier-2 golden check took 563 s (`cp1/summary.txt`), and requests may hold up to 80 min.
3. An environment allowlist: `NYN_HOST_TRACE`/`REPLAY` (with a write grant on the trace dir), and optionally `NYN_DV_*`.
4. A streaming events channel for server mode: either an ACL on the named pipe granting the AppContainer SID, or the
   launcher streams stdin (today it passes one string).
5. Read grants on a 3.8 GB directory. ACL edits are per directory, as `acl_edit` does today, so size is no problem.
6. A window only when `windowOpen` is granted. Headless runs never need one.

**What stays trusted:**
- clang/LLVM 23.1.3;
- the linker;
- nyn's C runtime (13,990 lines) and effect executor (48,471 lines);
- the Vulkan loader and GPU driver;
- ucrtbase;
- the Windows sandbox primitives;
- the Lean compiler for the shell.

This is a much larger base than Noema's native backend has today. It is unavoidable for a Vulkan renderer unless the
executor is rewritten, which no proposal should start with.

**What can be proven:**
- NMIR codec round trip;
- verifier soundness;
- softfloat lemmas;
- determinism of the NMIR machine;
- simulation proofs for Noema-side NMIR rewrites;
- the gate's non-escalation;
- "the gate admits trace T" (decided by computation);
- the canon digest's invariance under renaming and reordering (a Lean theorem, where nyn has only a design argument).

**What is differentially tested:**
- the LLVM emitter (N3, N5);
- the Lean machine against the native code (N7);
- the C gate against the Lean gate (over the trace);
- SPIR-V validity (`spirv-val`);
- pixels (N6).

### 4.7 Where it sits in Noema's layers

- `Noema.Lo.*` and `Noema.Spv.*` go in the Derived layer, next to `Noema.Compile.*` and `Noema.Wasm.*`.
- `Noema.Lo.Gate` goes in Authority.
- `NoemaShell.LoBuild`, `NoemaShell.LoRun` (the sandboxed launch with the extended `SandboxConfig`) and
  `NoemaShell.Golden` (the ladder driver) go in Shell.
- The API gains `compile.lo` (NMIR revision → exe, a content-addressed build) and `exec.lo` (a sandboxed run with
  requested/permitted/granted, mirroring `compile.native`/`exec.native` from `88cca72`).

### 4.8 What Noema adds over "just keep using nyn"

Stated so the owner can judge whether stance C is worth it:
- the valley as a Noema revision, with transactions, semantic diff, merge and rollback on functions;
- a Lean meaning for host code with an explicit trust boundary for transcendentals;
- a proven authority gate on a GPU program, under an OS sandbox;
- a cheap exact oracle for every later port step;
- as a by-product, an LLVM path, floats and memory for Noema's own programs (Compile.IR → NMIR).

### 4.9 Where stance C breaks (honestly)

1. **Kernels.** There is no IR to meet at. Noema holds SPIR-V bytes with no meaning until a SPIR-V semantics or a
   kernel front end exists.
2. **Until M11, Noema depends on nyn's compiler** to produce NMIR. "Port" means the back half (MIR → exe), the runtime
   boundary, authority and checking. The front half arrives last. Judged on "is nyn inside Noema", stance C scores
   lowest early and highest on the cost of each verified step.
3. **MIR is internal to nyn.** Freezing NMIR v1 needs a change in the nyn repository and a rule there: an opcode change
   updates the NMIR export in the same change, as spec §145 already requires for generators. The consolidation's M8
   (merging crates) does not change MIR. It is proven by corpus output identity, which includes the export.
4. **The type safety theorems of Noema's kernel do not transfer.** NMIR is register-class typed, post-ownership and has
   pointers. Safety comes from the verifier, defined traps, the gate and the sandbox, not from `HasType`.
5. **N3/N4 byte equality ties Noema to nyn-llvm's quirks**: the order of debug metadata, trap-blob layout and the
   probes pass. That is the price of an exact rung. Once N5 is in place, Noema may drop N3 and diverge on purpose.

---

## 5. Headless screenshots: where the tooling goes

**It already lives in the valley program, and stance C keeps it there.**
- `nemora_render` renders headlessly by default. A capture is a readback command, PNG encoding in Nyn
  (`libraries/png`, `png_encode_rgba8`) and a `file_write` command. Headless runs also write `nemora_render_raw.raw`.
- Two modes cover many poses: `--stills` (all poses, one world load) and `--serve` (the render server). In server mode
  each pose is reset to a fresh process's device state, the frame counter starts at 0, the output is
  `still_<frame_index>.png`, and scene variants come per request.
- Scene keys, including `repeatable = 1`, come from the scene file.

All of that is NMIR in stance C. The Noema-built exe gets the screenshot feature by construction, with the same
arguments, file names and request protocol. Adding a screenshot effect, API method or capability to Noema would
create a second capture path whose images differ from nyn's for reasons unrelated to the port.

**What Noema adds:**

1. **A sandboxed launcher compatible with the supervisor.** `serve.ps1` starts `-Exe` directly. Add a `-Launcher`
   parameter, or give it a launcher exe that runs `noema exec.lo --policy valley-serve.policy -- <args>`, so the server
   runs under the gate and the AppContainer. Everything else stays nyn's tools, unchanged:
   - `serve.ps1`, `submit.ps1` and the GPU lock;
   - `golden.ncam` (33 poses) and `golden1.scene`;
   - `contact_sheet.py` (`still_*.png` → sheet);
   - `judge sheet --prev <nyn set> --cur <noema set>` and `judge noise`;
   - `golden/compare.py` (the per-pose table: file bytes, pixels equal, % differing, max channel difference).
2. **A ladder driver in the shell**, `noema golden check --tier 0|1|2 --ref golden1/manifest.txt`. It runs N0–N3 in
   Lean, N4–N5 through clang and `nyn replay-host`, and N6 through the supervisor. It reports with the consolidation's
   exit convention (0/1/2) and refuses on an environment mismatch. The verdict is a pure Lean function of the
   collected hashes and reports, so it can be stored as an evidence object in the revision (`VStatus` stays a test
   result, never `proven`).
3. **The policy.** A headless serve session gets read on the world, spv and scene directories, write on the out and
   instance directories, `host.gpu.*`, and the events pipe. There is no window, input or network.

Because the comparison runs over the same poses, scene and harness, a Noema render and a nyn render of a pose are
byte-comparable against golden-1. When the environment differs (another GPU or driver), the driver answers "proved
nothing" and falls back to the golden-0 floor table plus a judge sheet for an owner's look. Neither of those is
evidence of equality.

---

## 6. Milestones (ordered by dependency; each with a mechanical acceptance check)

Notation: "→" means "needs". Scope is described by what each step touches. M1 and M8 touch repositories or OS layers
outside Noema's pure core and need the owner's go-ahead (§7).

- **M0 Pinned reference.**
  - Touches: a `golden1` reference manifest in Noema's test data (paths and hashes, not copies) with the driver,
    loader, ucrtbase, clang and spirv-val versions added.
  - Accept: `noema golden check --tier 0` against nyn's own exe answers 0 for N4–N6 inputs and 2 on a planted
    driver-version mismatch.
- **M1 NMIR export in nyn** (→ M0).
  - Touches: `modules/nyn-build` (`release.rs`, beside `canon.rs`), the driver flag `--emit-nmir`, and an NMIR v1
    format document. The document lives in nyn, because the producer owns the format.
  - Accept:
    - two emits of `nemora_render` and `nemora_kernels` are byte-identical;
    - a Rust re-reader recomputes the canon program digest from the NMIR file and it equals `nyn check --canon`;
    - planted fault: dropping one instruction changes the digest.
- **M2 NMIR family in Noema** (→ M1).
  - Touches: `Noema.Lo.Syntax`, `Lo.Binary` with the round-trip theorem, `Lo.WF` (the verifier port), and the object
    kind (D1).
  - Accept:
    - N0 holds on both golden programs (re-encode byte-identical; all 2,999 + kernel-program functions pass `Lo.WF`);
    - the theorems are in `manifest/theorems.d/`;
    - `noema-audit` is clean.
- **M3 Canon digests in Lean** (→ M2).
  - Touches: `Noema.Lo.Canon` (per-SCC digests, reachability from entry/exports/kernels), and a theorem that digests are
    invariant under symbol renaming and declaration order.
  - Accept: N1 holds; every row of Noema's table equals `nyn check --canon` for both golden programs.
- **M4 SPIR-V family** (→ M0; independent of M1–M3).
  - Touches: `Noema.Spv.Binary` (round trip), `Spv.Valid` (subset), a Lean `spv_dir` derivation, and the `spirv-val`
    call in the shell.
  - Accept:
    - N2 holds: 193 modules re-encode byte-identically;
    - the derived 161-file directory and `manifest.json` equal the golden build's;
    - `spirv-val` passes on every module.
- **M5 LLVM emitter** (→ M2).
  - Touches: `Noema.Lo.Llvm` (port of nyn-llvm's emission and `trace::instrument`) and `NoemaShell.LoBuild` (pinned
    clang steps, link with the runtime objects).
  - Accept:
    - N3: `nemora_render.ll` and `nemora_kernels.ll` are byte-identical to the golden build's;
    - N4: `.opt.ll`, `.traced.ll`, `.o` and `nemora_render.exe` sha256 equal.

    **This is the first Noema-produced executable that runs the valley the same as nyn's: it is the same bytes.**
- **M6 Lean semantics** (→ M2; can proceed beside M5).
  - Touches: `Lo.Float` (softfloat), `Lo.Mem`, `Lo.Machine`, the oracle interface, the reference allocator for the
    runtime's buffer functions, and `Lo.Step` (program as machine).
  - Accept:
    - softfloat agrees with hardware on a fixed exhaustive-per-exponent vector set run by the shell;
    - N7: the Lean machine reproduces native outputs on nyn's `tests/language` programs;
    - the valley's `init` plus the first K steps of golden-1 produce command batches byte-identical to the trace's.

    K is chosen once the per-step cost is measured.
- **M7 Authority gate** (→ M5, M6).
  - Touches: `Noema/Authority/Host.lean` (the new kinds), `Noema.Lo.Gate` with its non-escalation theorem, the C gate
    in Noema's pinned copy of the runtime, and the `exec.lo`/`compile.lo` API.
  - Accept:
    - the offline audit: the Lean gate admits all 1,111,613 golden-1 commands under `valley-serve.policy`;
    - the C gate agrees with the Lean gate on every one;
    - a policy without `host.gpu.open` refuses at `gpu_open`;
    - N5: the gated exe replays golden-1 with 0 divergences.
- **M8 Sandbox for GPU programs** (→ M0; independent of M2–M7).
  - Touches: `ffi/noema_sandbox.c` and `NoemaShell.Sandbox` (limits per policy, an environment allowlist, an events
    channel, an optional window) and a probe program.
  - Accept:
    - inside the AppContainer the probe enumerates a Vulkan device, runs one compute dispatch and reads back the
      expected words;
    - a read outside the grants fails;
    - a network attempt fails.

    If the probe cannot get a device, the milestone stops and D4 goes to the owner.
- **M9 Headless pixels** (→ M4, M7, M8).
  - Touches: the launcher shim (or a `-Launcher` parameter on `serve.ps1`, a nyn-side change) and
    `NoemaShell.Golden` tier 2.
  - Accept:
    - N6: one sandboxed render-server session of the Noema exe over `golden.ncam` with `golden1.scene` writes 33 PNGs
      whose sha256 equal the golden-1 manifest;
    - `compare.py` shows 33/33 identical;
    - the contact sheet and the judge sheet (nyn against Noema) are written.
- **M10 Noema-owned NMIR transformations** (→ M6, M9).
  - Touches: NMIR rewrites with simulation proofs, as with `Compile.IROptSim`/`IRDle` today (dead-function removal
    proven N1-neutral, then real optimisations), and transactions over `nmir.fn` objects.
  - Accept: each rewrite has its Lean theorem; the stack passes N5, and N6 once per round.
- **M11 Surface ingestion** (→ M3; it can begin beside M5 but lands after M10).
  - Touches: a Noema front end for Nyn (parse, check, monomorphise, ownership, lower to NMIR; kernels to SPV). It is
    staged by package and judged per package by N1.
  - Accept:
    - for the 10 golden programs, the NMIR Noema produces has a canon program digest equal to nyn's;
    - for kernels, SPIR-V byte identity (N2).

    Each package that passes moves its source of truth from nyn's front end to Noema's.
- **M12 Bake chain** (→ M5, M7; M11 optional).
  - Touches: the same route for the 8 bake programs, and device-using bakes under `host.gpu.*`.
  - Accept: a fresh-directory bake with the Noema-built programs gives world files whose sha256 equal `world_imp`'s,
    under nyn's own bake-repeatability result (consolidation M0) as the floor.

Critical path to "Noema produces an exe that renders the valley the same": M0 → M1 → M2 → M5, then M7 → M9, with M4
and M8 alongside. M3 and M6 are not on that path. They are what make the later milestones (M10, M11) checkable and
meaningful.

---

## 7. Risks, open decisions, first step

**Risks**

| risk | effect | mitigation |
|---|---|---|
| GPU unavailable inside an AppContainer | M8/M9 blocked under the current sandbox model | probe first; fallback D4 |
| NMIR churns while nyn consolidates (WG-6161 M8 moves compiler crates) | the export breaks | export at canon.rs's point, which is a stable seam by design; NMIR is versioned; nyn's corpus output identity covers the export |
| N3 byte-exactness needs debug metadata, trap blobs and the probes pass reproduced exactly | effort concentrated in one port of 5,119 lines | treat N3 as a stepping stone; N5 is the real criterion |
| a Lean interpreter too slow for meaningful N7 coverage | weak semantic evidence | measure per-step cost on `init` plus a few steps; also needs state snapshots, since the program's state holds heap pointers. Extending the host trace with a STATE record that uses the existing block-by-reference markers is a nyn-side change |
| the trusted base grows (clang, runtime, executor, driver) | Noema's guarantees are conditional | state it in `manifest/implementation.json` limitations; pin by hash; gate plus sandbox bound what an executor bug can reach |
| the valley rounds keep landing looks (owner decision: no pause) | the reference moves | each round recaptures golden-1 (PLAN.md §4.2); Noema's ladder takes the reference manifest as a parameter |
| the 5.4 GB trace per golden | disk | content-addressed blobs already; keep one trace per reference |
| the kernel-side semantics never arrives | device code stays opaque | accepted. N2 plus N6 still judge equality |

**Open decisions for the owner**

- **D1. Object model.** Add `nmir`/`spv` constructors to `SemObject` (a kernel change, forbidden to agents by
  `docs/agents/BRIEF.md` without an explicit task), or carry them as typed payloads under `resource`?
  Recommendation: new constructors, because Txn/Merge conflict classes and Canon should know them.
- **D2. A change in the nyn repository.** Approve `--emit-nmir` plus the NMIR v1 document in nyn, and the rule that a
  MIR opcode change updates the export in the same change.
- **D3. Trusted host component.** Adopt nyn's C runtime and executor by pinned hash (vendored into Noema's
  `third_party/`, or referenced from a nyn commit)? Recommendation: reference by commit and hash, built by Noema's
  shell, so there is one copy.
- **D4. Sandbox fallback.** If an AppContainer cannot reach the GPU, is a restricted-token plus Job Object launch
  acceptable for GPU programs, with the gate as the primary control?
- **D5. Is N4 (byte-identical exe) a required milestone, or may Noema go straight to N5?** Recommendation: required
  once (M5), then released.
- **D6. Where `noema golden check` lives:** the Noema shell (proposed), or a nyn-delta subcommand that both projects
  call.

**What I would do first.** Two things, in parallel.

1. **The M1/M2 spike on one small program.** Write the NMIR v1 schema straight from `crates/nyn-mir` and canon.rs's
   coverage list. Emit it for one `tests/language` program. Import it into a `Noema.Lo.Syntax` prototype and check
   the round trip and the canon digest against `nyn check --canon`.
   - If that holds, the meeting point is real, and every later rung follows the same shape.
   - If it does not, for example because the optimised MIR depends on state canon.rs does not cover, it fails cheaply
     and before any emitter or semantics work.
2. **The M8 GPU probe in the existing sandbox.** It decides D4, which decides whether the valley can run under Noema's
   authority model at all.

---

## 8. Files relied on

Noema (`C:\dev\noema`, HEAD `61e9e0e`):
- `docs/SPEC.md`, `docs/agents/BRIEF.md`, `manifest/implementation.json`
- `Noema/Graph/Object.lean`, `Noema/Core/Syntax.lean`
- `Noema/Compile/IR.lean`
- `Noema/Backend/LeanGen.lean`, `Noema/Backend/Host.lean`
- `Noema/Wasm/Gen.lean`, `Noema/Wasm/Syntax.lean`, `Noema/Wasm/Interp.lean`, `Noema/Wasm/Diff.lean`
- `Noema/Authority/Host.lean`, `Noema/Api/Handle.lean`
- `NoemaShell/NativeBuild.lean`, `NoemaShell/NativeRun.lean`, `NoemaShell/Sandbox.lean`, `ffi/noema_sandbox.c`

nyn (`C:\dev\rho`, `main` `17f5709de`):
- `AGENTS.md`, `docs/adr/0001-native-code-generator.md`, `docs/numeric-profile.md`, `docs/host-trace.md`; line counts
  of `docs/spec.md`, `docs/pure-nyn.md`, `docs/ownership.md`
- `crates/nyn-mir/src/opcodes.rs`, `crates/nyn-mir/src/instruction.rs` (+ line counts of `crates/nyn-mir/src/*`)
- `modules/nyn-build/src/canon.rs`; line counts of `modules/nyn-llvm/src`, `modules/nyn-lowering/src/spv_*`,
  `crates/nyn-spirv`
- `runtime/nyn_runtime.h`, `runtime/nyn_host_trace.c`, `executors/effect/nyn_effects.c` (Vulkan loading),
  `apps/nyn/src/replay_host.rs` (existence and size)
- `libraries/program/src/program.nyn`
- `tools/nemora_render/build.nyn`, `src/main.nyn`, `README.md` (render server, stills, headless capture),
  `contact_sheet.py`, `judge/README.md`
- `tools/nemora_kernels/src/geometry_vg_traverse.nyn`, `tools/nemora_kernels/spv_dir.py`
- `scripts/valley_bake_chain.ps1`

Consolidation workspace (`C:\dev\nyn-consolidate`):
- `PLAN.md`, `compiler.md`, `equivalence-tooling.md`
- `golden/manifest.txt`, `golden/build-determinism.md`, `golden/floor-a-vs-b.md`, `golden/sheets/golden0_1.png`,
  `golden/build/` (artifact sizes, `nemora_render.exe.build.json`, `.ll` header)
- `golden1/manifest.txt`, `golden1/replay-same.txt`, `golden1/g1-vs-stack2-on1.md`, `golden1/gpu_turn.ps1`,
  `golden1/trace/` (sizes)
- `cp1/summary.txt`, `native-exp/report.md`

World: `C:\dev\target3-r4\world\world_imp` (size and listing only).

Not read, by instruction: `docs/proposals/nyn-port-a.md`, `docs/proposals/nyn-port-b.md`.
