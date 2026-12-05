# Proposal A: porting Nyn into Noema as a faithful front end

Task-ID: WG-6229 (proposal A of three). Stance: Nyn source becomes canonical Noema semantic objects; Noema owns code
generation. Read-only study: nothing was built, run or rendered for this document. Sources: Noema `master` at
`88cca72`; nyn `C:\dev\rho` on `main` at `17f5709de`; the consolidation workspace `C:\dev\nyn-consolidate`.

**The short answer.** Port the language, not the compiler. Nyn's front end (parse, resolve, type, monomorphise, last-use
ownership) is rewritten in Lean as an ingestion projection. It elaborates into a Noema kernel extended in ways that
any language needs: fixed-width integers, IEEE floats, arrays, foreign-pure oracles. The kernel type checker then
judges what the front end produced. A new low-level backend lowers that kernel to LLVM IR and links it against nyn's
**unchanged** C runtime and effect executor, through the same `nyn_program_init/step` entry points. Equivalence is
proven at the rung that does not care which compiler built the exe: **host-trace replay of golden-1**
(1,111,613 commands, 0 divergences required). After that come golden-1's 33 PNGs, byte for byte.

The evidence forces a hybrid at two edges, and the proposal says so up front:

1. **The GPU edge.** Kernel bodies are semantic objects (typed, canonical, hashed), but their meaning (workgroups,
   atomics, barriers) is defined by the SPIR-V they lower to. The sequential CEK machine cannot give it.
2. **The effect edge.** Vulkan, the window and files stay in nyn's C executor. It is a trusted shell component, never
   Noema semantics.

Everything between those edges is faithful and checkable.

---

## 1. What "works the same as nyn's executable" means, and how to check it

### 1.1 The reference

The reference is **golden-1** (`C:\dev\nyn-consolidate\golden1\manifest.txt`; owner sign-off 2026-12-04):

- **Build.** consolidate `eba54214b`, `stack2/build/nemora_render.exe` and its `spv/` directory.
- **World.** `C:\dev\target3-r4\world\world_imp`, 3.8 GB of paks, reproduced by the bake chain (WG-6163).
- **Scene and poses.** `scenes/golden1.scene` (golden-0's scene plus `repeatable = 1`) and `scenes/golden.ncam`
  (33 poses). 1600x900, warm-up 60, rendered through the render server.
- **Outputs.** 33 PNG sha256 values. A host trace `trace/` (5.4 GB): 760,868 command lists, 1,111,613 commands.
  Replay against the same exe: 0 divergences in 432 s.
- **Repeatability.** golden-1 is byte-repeatable: 33 of 33 poses are pixel-identical across sessions
  (`golden1/g1-vs-stack2-on1.md`).

golden-0 (`golden/floor-a-vs-b.md`) is not repeatable. Only 2 of 33 poses are identical between two sessions of one
build, and the rest differ on up to 3.585 % of pixels, with a maximum channel difference of 93. golden-0 is therefore
the **fallback** tolerance, used only for a deliberately non-identical GPU path (§1.3, R6b). golden-1 is the gate.

### 1.2 The rungs, and which ones a different compiler can reach

These rungs re-derive the consolidation ladder (`equivalence-tooling.md` §2) for a *second* compiler. "Feasible"
means feasible for Noema-built artifacts.

| rung | compares | feasible for Noema? | why |
|---|---|---|---|
| **R0 same input** | sha256 of the nyn source closure that both compilers read (the 18 source directories of `tools/nemora_render/build.nyn` plus `tools/nemora_kernels`), the world hashes and the scene, ncam and spv inputs | **yes**, trivially | Replaces nyn's canon digests (`nyn check --canon`) as the cross-compiler rung. Those digests hash nyn **MIR**, which Noema never builds. Inside Noema, `ContentId`s of the ingested objects (`Noema.Graph.Canon`) are Noema's own R1 for refactors *within* Noema. |
| R1 canon MIR digests | per-function Merkle digests of nyn's MIR | **no** | compiler-internal |
| R2a canonical `.ll` | nyn's `.ll` modulo names | **no** | Noema's LLVM IR comes from a different lowering and has no `nyn-optimize` passes. Equality would mean re-implementing nyn's MIR and optimiser, which is a compiler port, not a language port. |
| **R2b SPIR-V bytes** | the 193 modules of `spv-raw` and the 161 of `spv`, byte for byte against `golden/manifest.txt` | **yes, but only by mirroring nyn's emitter** | 49 of the 107 kernel files use `@contract`, so any change to instruction order may change float results. Byte identity is the only kernel rung short of pixels. See §4.3. |
| **R3 host replay** | `nyn replay-host golden1/trace <noema exe>`: every command of every step, payloads by SHA-256 | **yes: the central rung** | The trace is taken at `nyn_program_step` (`docs/host-trace.md`, `runtime/nyn_host_trace.c`). It is the program's *whole* behaviour, and it is compiler-independent. A second compiler has already passed it: the native back end scored 0 divergences over 1,111,613 commands (`docs/adr/0001-native-code-generator.md`). The replay feeds back recorded readbacks, so it needs no GPU. |
| R4 device stream | `--dump-uniforms` stream bytes | yes, but redundant | The executor is reused unchanged, so R3 plus the same executor implies R4. Run R4 only if Noema touches the C. |
| R5 per-resource hashes | `--hash-frames` lines | yes | diagnosis only |
| **R6a pixels, exact** | 33 PNG sha256 against golden-1 | **yes** | R3 + the same executor + the same SPIR-V + the same world and driver ⇒ equal pixels, because golden-1 is repeatable. R6a is a confirmation run once per GPU round. |
| R6b pixels within floor | per pose, pixels-differing % and max channel diff no worse than golden-0's a/b row | yes | Only if the owner accepts non-identical SPIR-V (§7, decision D2) |

**The rule:** a Noema build is "the same as nyn's" when R0, R3 and R6a hold. Once Noema generates its own kernels,
R2b must hold as well. R3 runs on the CPU and goes in every stack gate. R6a takes one GPU turn per round.

### 1.3 What each rung needs from Noema

- **R3.** The Noema exe must link nyn's `runtime/nyn_host_trace.c`, which gives `NYN_HOST_TRACE` and `NYN_HOST_REPLAY`
  for free. Its owned uploads must live in nyn's **state heap**: the trace replaces state-heap addresses in payloads
  by block indices. So Noema-generated code allocates `Buffer`s through `nyn_buffer_alloc(…, NYN_ARENA_STATE)` and the
  step arena exactly as nyn's runtime ABI defines (`runtime/nyn_runtime.h:610-760`).
- **R6a.** Same exe arguments. The program itself already does the poses: `--serve`, `--stills`, headless present.
  The harness is §5.

---

## 2. Measured inventory

### 2.1 Size

Counts are `wc -l` over tracked `.rs`, `.nyn`, `.c` and `.h` files, measured at `17f5709de` unless noted.

| part | lines | units | note |
|---|---:|---|---|
| Rust compiler `modules/` | 223,170 | 21 crates | golden path: checking 59,466, lowering 48,640 (of which `spv_*` about 7,000), comptime 18,367, pipeline 18,232, typing 11,414, optimize 8,277, binding 6,818, parsing 5,558, llvm 5,095, lexing 1,121 (`compiler.md` §1.1, at `c92c00431`) |
| Rust `crates/` | about 79,000 | 13 | kernel 11,349, semantics 10,480, effects 9,403, mir 9,353, bytecode 8,293, hir 5,930, spirv 631 |
| Rust `apps/` | 103,518 | 3 | `nyn` 68,088; asset and gpu are not on the golden path |
| Rust compiler, golden-reachable | 370,451 | 35 entries | `docs/agents/map/index.md`; about a third of it is prose (`compiler.md`) |
| C runtime `runtime/` | 13,990 | 11 files | host loop, arenas, host trace, inspect, profile, store |
| C executors `executors/` | 48,471 | 44 files | effect executor (`nyn_effects.c` 10,202; Vulkan, device stream, present, draw, graph, flight headers) and the work executor; includes 4,316 lines of self tests |
| Nyn engine | 126,863 | 37 packages | 29 golden-reachable, 90,369 lines |
| Nyn libraries | 42,365 | 21 packages | 18 golden-reachable, 36,919 lines |
| **valley render closure** | **67,187** | **304 `.nyn` files** | the 18 source directories `tools/nemora_render/build.nyn` lists; `main.nyn` is 2,344 lines |
| of which GPU kernels | 24,291 | 109 files | 211 `@kernel` lines, giving 193 SPIR-V modules (spv-raw) |
| bake closure | 117,356 | 45 packages | 8 programs (`scripts/valley_bake_chain.ps1`) |
| Noema `Noema/` (Lean) | 21,357 | 49 audited modules | 9,825 constants, 216 registered theorems, 0 audit violations |

### 2.2 What the valley program uses

Lines matching each pattern, over the 304-file render closure:

| feature | count | Noema today |
|---|---:|---|
| `f32` | 2,408 | no floats |
| `f64` | 309 | no floats |
| fixed-width ints (`u8`, `u32`, `i32`, `u64`, `usize`), wrapping, with defined traps on ÷0, signed overflow ÷ and shift ≥ width (spec §14) | pervasive | `int` (unbounded) and `u64` only |
| `Buffer(` (unique owned runtime-length arrays, spec §32) | 1,338 | none |
| `buffer(n, f)` producers | 267 | none |
| `[]u8` views | 569 | none |
| fixed arrays `[N]T` | 66 | none |
| `own` parameters, last-use ownership, in-place update (§30) | 968 | none (values only) |
| functional update `x with { … }` (§150) | 514 | expressible as case + con, but copies |
| `loop` / `recur(` with a tail-call guarantee (§144, §148) | 645 / 680 | recursive `fn` with no tail-call guarantee in codegen |
| `match` / `:: variant` | 178 / 35 | ADTs + case: fits |
| generic structs `:: struct(` / `T: type` parameters (monomorphised, §54) | 24 / 55 | rank-1 polymorphism: fits |
| `fn(` (declarations, function types, literals; closures captured by value) | 5,265 | closures fit |
| interfaces | 5 | static dispatch, resolved at elaboration |
| compile time | 1 `#assert`, no `#run` (`compiler.md` §1.3) | the build script `build.nyn` is evaluated by nyn's comptime VM |
| `foreign` | 23 lines, all `foreign pure "C"` blocks for CRT transcendentals (`nyn_crt_*`, 35 lines: `sin`, `pow`, `exp2`…) | no FFI; "no FFI" is the default policy |
| `@kernel` / `@contract` | 211 / 171 | no GPU |
| `atomic_*` (kernels) | 547 | none |
| vectors and matrices (`vec3(` 729, `mat4x4` 87): library types in `gpu.kernel` and `math` | | ADTs, but no SPIR-V mapping |

**The memory model** (spec §32): no allocator, no pointers, no `unsafe`. Memory is fixed storage, `Buffer` (one
release, at last use) or views. A per-step arena serves buffers that do not reach the result; the state heap serves
those that do. The host's memory is reached only by the generated glue, through four intrinsics in
`libraries/program/src/wire.nyn` (`wire_keep`, `wire_take`, `wire_with_arguments`, `wire_put_status`;
`modules/nyn-build/src/program_glue.rs`).

**The program model** (spec §151): `program :: Program(S, E, C).{init, step}`. A step is a **pure function**
`(S, []E) → Step(S, C)` that returns commands as data. The host loop in `runtime/nyn_runtime.c` gathers events,
calls the step, records, dispatches to the executors and commits. The command and event **byte format is defined in
Nyn** (`wire.nyn`, 1,884 lines), not by compiler layout. So **the state layout is private to the compiler**: the
host only keeps its bytes. A second compiler is free to lay out `S`, `E` and `C` its own way, as long as it compiles
`wire.nyn` faithfully. This is the single most important fact for this proposal.

### 2.3 What the valley exe needs at run time

- `nemora_render.exe <world dir> <spv dir> …`. The SPIR-V directory is a **run-time input**, not part of the exe.
- The world paks (`world_imp`, 3.8 GB), the scene file, `.ncam` poses, a bindings file (`--fly` only) and the
  serve directory (`--serve`).
- Vulkan 1.3 through the executor (`nyn_effect_vulkan.h`), `kernel32` and `gdi32` (window), ucrtbase transcendentals,
  and a C runtime built by clang 23.1.3 (the golden pins it).
- A window and swapchain **only** for `--fly` or a present mode other than `none`. Headless runs present nothing and
  write `nemora_render_raw.raw` plus PNG, encoded by Nyn code (`libraries/png`) and written through the file family
  (`tools/nemora_render/README.md` lines 5, 51-54).

---

## 3. Gap list: Noema today against those needs

| # | need | Noema today | gap |
|---|---|---|---|
| G1 | fixed-width ints `i8…i64`, `u8…u64`, `usize`; wrapping; checked and saturating forms; defined traps | `int`, `u64` (wrapping and checked add/sub/mul), 27 prims | new `Ty` scalars and about 60 prims |
| G2 | `f32` and `f64`, strict IEEE 754, five built-in float ops (§15), bitcasts | none; Ingest lists `Float` as Unsupported | reference semantics for binary32/64 in pure Lean (soft-float over `UInt32`/`UInt64`); Lean's `Float` is `@[extern]`, which the `Noema.*` audit forbids |
| G3 | arrays: `[N]T`, `Buffer(T)`, `[]T` views, domain ops (`buffer`, `map`, `fold`, `scan`, `gather`, `scatter`, `compact`) | none | an array type and prims; uniqueness and last-use analysis so the backend can update in place |
| G4 | tail calls guaranteed (`loop`/`recur`) | `Noema.run` was made tail recursive via csimp; the generated Lean is `partial def` and not guaranteed | a backend obligation and a check |
| G5 | foreign-pure CRT calls | no FFI; default policy denies it | a kernel-level **oracle primitive** (pure, uninterpreted, named), not an authority-carrying effect |
| G6 | a native backend fast enough for 40-fps host code and a 432 s-class replay | `Noema.Backend.genLean`: boxed `IRValue`, closures capture the whole environment as a `List`, every function `partial`, primitives through `Prim.eval` (`Noema/Backend/LeanGen.lean`) | a typed low-level IR with layouts, then LLVM text |
| G7 | nyn's runtime ABI: `nyn_program_init/step`, arenas, `@export`, the wire intrinsics | none | a link profile "nyn-host" plus four trusted intrinsics |
| G8 | GPU kernels → SPIR-V (Vulkan 1.3), 193 modules | none | a kernel subset, a typing judgement and a SPIR-V emitter |
| G9 | GPU, window and file authority | host vocabulary: console, clock, random, fs, net (`Noema/Authority/Host.lean`) | new kinds `gpu.device`, `gpu.present`, `window`, `input`, `fs.*` scoped, and **command-level** authorisation (the program is pure, so effects are command values, not `perform`) |
| G10 | a sandbox that admits the GPU | AppContainer with **zero** capabilities; Job Object UI limits (`ffi/noema_sandbox.c:200, 242-244`); the exe alone is staged; network none | a GPU-capable profile, to be measured: Vulkan ICD loading inside AppContainer is unverified. Memory and wall-clock limits large enough for a 3.8 GB world and a long serve session |
| G11 | a nyn parser and elaborator | `Noema.Ingest.IR` is language-neutral but has no effects, no local recursion and no arrays; the only front end reads Lean | a new front end `Noema.Ingest.Nyn` |
| G12 | build manifests (`build.nyn`) | none | a tiny evaluator for the build subset (assignment, `with`, `add_source_directory`, `link_system_library`) |
| G13 | bake outputs as inputs | Noema objects are programs and propositions | content-addressed **data artifacts** pinned by hash |
| G14 | strings as bytes | `str` is Lean `String` (Unicode) | nyn `str` maps to `[]u8`/`Buffer(u8)`, never to kernel `str` |

---

## 4. Architecture

### 4.1 Where Nyn lives: an extended kernel, a Nyn elaborator in front

```text
nyn source tree ──(NoemaShell.IngestNyn: read files, hash = R0)──► Noema.Ingest.Nyn (pure Lean)
   lex → parse → resolve modules/imports → type (nyn rules) → overloads/interfaces/constraints
   → generics kept as rank-1 polymorphism → last-use ownership check → elaborate
        ──► Snapshot of SemObjects under prefix `nyn.<module>.<name>`
              (defn / type / effect objects + Noema.Nyn.ProgramDecl {init, step, wire}
               + KernelDecl objects + DataArtifact refs)
        ──► Noema.Core.Check.checkSnapshot (verified checker) must report zero diagnostics
        ──► transaction proposal into the store (Txn pipeline), like any other ingest
```

**Decision: extend the kernel, and do not build a separate "Nyn kernel".** Noema's principle 2 says the kernel
defines meaning. A parallel Nyn semantics would need its own safety proofs and would be equivalent to nothing Noema
already proves. The extensions are deliberately **language-neutral**: G1, G2, G3 and G5 also clear the
Unsupported list of Lean ingestion (`Float`, `UIntN`, `Array`). Kernel additions:

- **`Ty`.** Add `int (w : Width) (signed : Bool)`, `f32`, `f64`, `array τ` and `view τ`. `view` is second-class, and
  well-formedness refuses it as a field, a result or a global, as spec §32 does.
- **`Lit`.** Bit-vector literals, and float literals as bit patterns. Canonical encoding then stays exact and
  hashing stays deterministic.
- **`Prim`.**
  - Integer prims are total. Traps are `fail` outcomes carrying nyn's defined trap message.
  - Float prims are defined by a pure **soft-float reference** (`Noema.Core.Float`), round-to-nearest-even, NaN
    rules exactly as spec §15 states.
  - Array prims (`arrayGen n f`, `get`, `set`, `len`, `fold`, …) are total over persistent lists in the reference
    machine.
- **`Prim.oracle name sig`.** A foreign-pure function. The reference semantics is **parametric** over an oracle table
  `O : OracleName → List Lit → Except String Lit`, and every theorem is stated for all `O`. This is exactly what
  `foreign pure` asserts in nyn: the binding author's trust point, recorded in Noema as an `assumed` status.

How Nyn constructs elaborate:

| nyn | elaborates to |
|---|---|
| module, import | ObjId prefix, and resolution at ingest |
| struct, variant | ADT |
| `with` | case + con |
| generics | rank-1 `tvar`. Instantiation is explicit (`ref d targs`); the backend monomorphises for layout. |
| interfaces, overloads, `where` constraints | resolved statically at elaboration (spec §53-57 makes them static) |
| `loop`/`recur` | local recursive `fn` with a `tailOnly` flag that the elaborator proves syntactically and the backend must honour |
| `if`/`match`/`select`/mask | `ite`/`case` |
| traps | `fail` |
| `own`/`@unique` | annotations checked by `Noema.Nyn.Own` (a last-use pass over the elaborated tree). They are not part of `HasType`. |
| `program` declaration | `ProgramDecl`, whose step type must be `S → array E → Step S C` with **no latent effects**. So `Noema.Core.pure_no_request` already proves the step performs nothing. |

**Rejection completeness is out of scope at first.** The Noema front end must *accept* every program in the corpus and
elaborate it faithfully. Refusing everything nyn refuses (the R-coded diagnostics of `nyn-checking`, 59k lines) is not
needed for equivalence, and `nyn check` stays the language arbiter until the owner decides otherwise (D3). The kernel
checker is the backstop: an elaborator bug becomes a kernel type error or an R3 divergence, never undefined behaviour,
because the extended kernel keeps `run_safe`.

### 4.2 CPU code generation

```text
Snapshot ─(Compile.IRLower, extended; proven: IRSim lock-step simulation)─► IR
   ─(Compile.Mono: monomorphise, layouts; proven: erasure-preserving, simulation over IR)─► LIR
   ─(Compile.InPlace: unique-array update → destructive update; proven: refinement under the Own invariant)─► LIR
   ─(Backend.Llvm: LIR → textual LLVM IR; TRUSTED, differentially tested)─► .ll
   ─(clang 23.1.3 pinned, nyn's flags: no fast-math, no FP contraction on CPU)─► .o
   + nyn runtime/ and executors/ objects (unchanged C) ─(link, --no-insert-timestamp)─► nemora_render.exe
```

**LIR** is Noema's first unboxed IR. It has scalars by width, flat records with explicit offsets, arrays as
`(ptr, len)` allocated from nyn's arenas (step arena or state heap, chosen statically by whether the value flows into
the returned state or a command, as spec §32 and §151.5 describe), direct and known calls, and closures as code plus
an exact capture list. That needs type-directed capture narrowing, which IR lacks today
(`manifest/implementation.json`, Compile.IR limitation). The **glue** that `program_glue.rs` generates is reproduced
as a fixed Noema template over `ProgramDecl`. The four wire intrinsics are LIR primitives implemented in the backend:
the only code that touches host addresses, and trusted. Everything else of the wire is `wire.nyn`, ingested like any
library.

**Why LLVM and not the existing Lean-generated backend.** ADR 0001 measured that host code quality is observable even
in a GPU-bound renderer. The native development back end reached a 1 % low of 9.7 fps against LLVM's 23.0, and its
replay took 725 s against 432 s. A boxed-`List` closure representation would be far further off. Generated Lean stays
as Noema's reference executable for small programs. Emitting LLVM text also keeps the toolchain pin nyn's golden
already records.

**Floats on the CPU.** The host computes camera matrices and frame uniforms in `f32`, and those bytes are in the
trace. Any contraction, reassociation or library change shows up as an R3 divergence. That is the right failure mode:
R3 is the test of float faithfulness on the CPU. The CRT oracles bind to the same `nyn_crt_*` symbols.

### 4.3 GPU kernels

**The SPIR-V directory is a run-time argument.** So the port **decouples**: the Noema-built host program is proven
first with nyn's SPIR-V as a pinned data artifact (milestones N4 and N5). Kernels come after.

- **Semantic objects.** `KernelDecl` holds a stage, bindings (set, binding, `uniform`/`storage`/`texture`/`push`),
  workgroup size, the entry `defn` and its `@contract` flag. Helper functions shared with the CPU (`agx_contrast1`,
  `dither_of`, vector maths) are ordinary `defn`s, so they have a *sequential* reference meaning, and the CPU and GPU
  results of a helper can be compared differentially.
- **What Noema cannot define.** Invocation-parallel semantics: atomics (547 lines), barriers, workgroup memory,
  derivatives, races. Kernels get a **typing judgement** (the device subset, as `nyn-checking/kernel_stage.rs` judges
  it) and a **trusted lowering** to SPIR-V. Their meaning is "what the SPIR-V does on the pinned driver". This is the
  first forced hybrid.
- **Emitter.** `Backend.Spirv` must reproduce `nyn-lowering/spv_*` (about 7,000 lines) plus `crates/nyn-spirv` (631):
  the same instruction selection, `OpFunctionCall` per callee (no inlining), ID allocation order and `NoContraction`
  decoration outside `@contract`. Byte identity (R2b) is achievable only this way. It is a port of an emitter
  *algorithm* onto Noema's kernel IR, and nyn's ID order depends on its HIR walk order, so the elaborated tree must
  keep source order. That is cheap to guarantee in the elaborator. The acceptance is mechanical: hash all modules
  against `golden/manifest.txt`.

### 4.4 Bakes and assets: data, not programs

- **Pinned artifacts.** `world_imp`, the spv directory (until N7), scene, ncam and bindings enter Noema as
  `DataArtifact {path-free name, ContentId (SHA-256 of a manifest of file hashes), size}` objects. They are never
  semantic programs.
- **Build provenance.** A `BuildRecipe` object names the bake programs (by snapshot `ContentId`) and arguments that
  produce an artifact, so provenance is a dependency edge in `Noema.Graph.Deps`. The incremental engine
  (`Noema.Incr`) can then say which bake reruns after an edit.
- **Porting the bakes.** The 8 bake programs are nyn programs (117,356 lines of closure). They use the same front end
  and are ported *after* the renderer (N9). The proof is equal world hashes (PLAN M0/WG-6163 already showed the chain
  reproduces `world_imp`). `bake_light` and `bake_impostor` use the device, so they also need N7.

### 4.5 Authority and sandbox for a GPU program

Noema's authority applies to `perform`. Nyn programs never perform. Their effects are **command values** that the host
loop dispatches. So:

1. **Command authorisation.** Add `Noema.Authority.Command`: `classify : WireCommand → Kind × Subject` and
   `authorizeCmd : EffectiveAuthority → WireCommand → Decision`, pure, with a non-escalation theorem like `authorize`'s.
   It runs **in the host loop before dispatch**, as a C shim calling a Noema-generated pure decision table. A denied
   command becomes the family's named failure event, never a trap. That fits spec §117 ("failure is data") and keeps
   R3 meaningful, because denial is visible in the trace.
2. **New kinds** (all default-deny; the scope subject is shown):

   | kind | covers | scope |
   |---|---|---|
   | `gpu.device` | `gpu_open*`, `render*`, device-stream `DS_*` including readback | adapter (any / named) |
   | `gpu.present` | `gpu_attach_window`, `DS_PRESENT*` | window id |
   | `window` | `window_open`, title, close, `present_pixels` | none |
   | `input` | key, pointer and pad events (the host withholds them without a grant) | none |
   | `fs.read` / `fs.write` / `fs.create` | the file and assets families (`file_read`, `read_pack`, `file_write*`) | path roots (`Noema.Authority.Path`) |
   | `save` | save slots | slot range |
   | `time` | `tick`. A fixed-step host (`--input-script`, holds) grants **logical** time only. Wall-clock delta needs `clock`. | none |

3. **Headless screenshot policy (the common case):** `gpu.device{any}`, `fs.read{world, spv, scene, ncam, serve dir}`,
   `fs.write{out dir, serve dir}` and logical `time`. Nothing else: no window, no input, no network, no environment.
   The interactive `--fly` policy adds `window`, `gpu.present`, `input` and `clock`.
4. **What the sandbox must allow** (`NoemaShell.Sandbox`):
   - **Graphics.** Vulkan loader (`vulkan-1.dll`, System32) and ICD discovery (HKLM `Khronos\Vulkan\Drivers`,
     DriverStore files) readable from inside the AppContainer.
   - **Window.** For a window grant only, relax `JOB_OBJECT_UILIMIT_HANDLES` and `DESKTOP` as needed. Headless keeps
     them.
   - **Limits.** A raised Job Object memory limit (the world plus a 12 GB-class state heap: the bake chain caps
     the heap at 12,288 MB) and wall clock (serve sessions run up to `-MaxHoldMin 90`).
   - **Access.** Directory grants for the scopes above. Network stays none: the render server uses files, not
     sockets.
   - **Staged DLLs.** "Exe-only staging" stays: the runtime and executor are linked statically into the exe.
5. **If Vulkan does not load under AppContainer**, the fallback is a Job-Object-only profile. Noema's four-set model
   records it honestly: *enforced* ⊋ *granted* for filesystem confinement, written in the authority manifest, with
   the command-level check still enforcing scopes in-process. The first spike measures this (§7).

### 4.6 What is trusted, what is proven, what is tested

| component | status |
|---|---|
| extended kernel typing, `step_safe`/`run_safe`, `pure_no_request` over the new types and prims | **proven** (re-proved; mutual-inductive proofs in term mode per SPEC §10) |
| soft-float operations | **definitional**: they *are* the spec. Checked against Berkeley TestFloat vectors with `#guard`, the same evidence class as SHA-256's NIST vectors. |
| kernel → IR lowering (IRSim), monomorphisation, in-place refinement under `Own` | **proven** (targets; each listed in `manifest/theorems.json` or recorded as open) |
| `authorizeCmd` non-escalation; host-loop model determinism and replay faithfulness (extends `Noema.Sim.Drive`) | **proven** |
| Nyn front end (parse, resolve, elaborate) | **tested**: kernel type check (soundness backstop), acceptance of the corpus, differential reference-machine runs of pure library functions against the nyn-built exe, and R3 |
| LIR → LLVM text, clang, link | **trusted**, evidenced by R3 |
| SPIR-V emitter | **trusted**, evidenced by R2b bytes against nyn, then R6a |
| nyn C runtime + effect executor (62,461 lines), Vulkan driver, ucrtbase oracles | **trusted**, unchanged from nyn. A shell component like `ffi/noema_sandbox.c`, outside the Lean audit. |
| hardware floats against soft-float | **tested** (differential vectors; R3 at scale) |

---

## 5. Headless screenshots: where the tooling goes

**The screenshot tooling belongs to the valley program, and the faithful port carries it over.** `nemora_render`
already does all of the following in Nyn: headless rendering (present `none`), `--stills`, the render server
(`--serve`: one world load, file-queued requests, per-pose reset to a fresh-process state), `--hash-frames`,
`--dump-res`, PNG encoding, and the `repeatable` scene key (verification-only, owner decision 8). A Noema-built exe of
the same source behaves identically by R3. Pixels come from the **same readback path** as play, which is the point of
a screenshot meant for comparison.

What goes where:

1. **No `host.capture` capability.** Capture is `gpu.device` readback plus `fs.write`, both already in the policy. A
   separate capture effect would create a second image path that is not the program's, and an extra authority with
   no new power.
2. **The Noema API** gets two methods, siblings of `compile.native`/`exec.native` (`88cca72`):
   - **`compile.program`**: snapshot + `ProgramDecl` id + link profile `nyn-host` → exe + authority manifest +
     build record (clang version, runtime object hashes).
   - **`exec.program`**: exe + execution policy (the grants of §4.5) + arguments → outcome JSON, the list of files
     written under the write scopes with their sha256, and the host trace directory if requested. The shell runs it
     sandboxed.

   Neither method knows about the valley.
3. **The harness is external, in `C:\dev\noema\tools\valley\`.** Shell scripts, because GPU-lock queueing and
   world paths are machine policy, not semantics. They reuse nyn's tools unchanged by path:
   - `serve.ps1` and `submit.ps1` with `-Exe` pointing at the Noema exe (they take the GPU lock);
   - `golden.ncam` and the per-view `.ncam` files under `tools/nemora_render/scenes/valley/ncam`;
   - `contact_sheet.py <stills dir> <out.png>`;
   - `judge sheet --prev <nyn set> --cur <noema set>` and `judge noise`;
   - `nyn-consolidate/golden/compare.py <a> <b> <names>` (per pose: bytes equal, pixels equal, % differing, max
     channel diff).

   **`pair_round.ps1`** runs one GPU turn with two server sessions back to back under one lock: nyn's exe, then
   Noema's, on the same world, spv, scene and ncam. It then writes `compare.md`, a contact sheet per side and a judge
   sheet. This follows the rounds rule of comparing the previous whole against the new whole
   (`docs/playbooks/rounds.md`).
4. **The CPU rung needs no screenshots.** `replay.ps1` runs `nyn replay-host golden1/trace <noema exe>`. Exit 0 means
   equal, 1 means a divergence (step, command, label, byte), 2 means it cannot judge. It goes in Noema's stack gate.

---

## 6. Milestones (ordered by dependency; each has a mechanical check)

```text
N0 ─────────────────────────────────────────────► (harness, used by N4+)
N1 kernel ext ─► N2 front end ─► N3 LIR+LLVM+nyn-host ─► N4 host R3 ─► N5 R6a with nyn spv ─► N6 sandboxed
                     └───────────► N7 kernels R2b ─────────────────────────────┴─► N8 all-Noema R6a
                                                              N4 (+N7 for device bakes) ─► N9 bakes
                                                              N4 + N6 ─► N10 interactive
```

| id | touches | acceptance (mechanical) |
|---|---|---|
| **N0 harness** | `noema/tools/valley/{replay,pair_round}.ps1`; no Noema Lean | With nyn's golden-1 exe on both sides: `replay.ps1` exits 0 over 1,111,613 commands, and `pair_round.ps1` reports 33/33 byte-equal PNGs against `golden1/manifest.txt`. This proves the harness before Noema is in it. |
| **N1 kernel extension** | `Core.Syntax/Typing/Machine/Safety/Check`, `Core.Float` (new), `Graph.Canon` codec, `Persist` codec, `Meta.Quote`, `Rewrite`, `Compile.IR*`, `Backend.LeanGen` prims | `lake build` with warnings as errors; `noema-audit` reports 0 violations and every new theorem registered; `run_safe` and `IRSim` restated over the new types; TestFloat binary32/64 vectors for add, sub, mul, div, sqrt, floor, min, max and conversions pass as `#guard`; Lean ingestion of a sample using `UInt32`/`Float32`/`Array` moves from Unsupported to ingested |
| **N2 Nyn front end** | `Noema.Ingest.Nyn.*` (lexer, parser, resolver, typer, `Own`, elaborator), `NoemaShell.IngestNyn`, the build-manifest evaluator | Ingests the 304-file render closure and the 109 kernel files with zero Unsupported items; `checkSnapshot` reports 0 diagnostics; R0 hash recorded; differential reference-machine runs of `png_encode_rgba8`, `fnv32`/`text_hash`, `scene_from_text`, `ncam_read` and a `zstd` block decode on fixed inputs equal the outputs of a nyn-built harness exe |
| **N3 LIR, LLVM, nyn-host link** | `Compile.Mono`, `Compile.InPlace`, `Backend.Llvm`, `NoemaShell.NativeBuild` link profile, the glue template, wire intrinsics | For every program in nyn `tests/language` that declares a `program`: the host trace of the Noema-built exe replays with exit 0 against the nyn-built exe's recording (`nyn replay-host`) |
| **N4 valley host** | no new Noema parts; ingest + `compile.program` of `tools/nemora_render` | **`nyn replay-host golden1/trace <noema nemora_render.exe>` exits 0** (1,111,613 commands, 760,868 lists) |
| **N5 pixels with nyn SPIR-V** | none; one GPU turn | `pair_round.ps1` with golden-1 inputs: 33/33 PNG sha256 equal to `golden1/manifest.txt` |
| **N6 authority and sandbox** | `Authority.Command` + host-loop shim, sandbox GPU profile, `exec.program` | Denial fixtures pass: `file_write` outside the out dir gives the named failure event; `window_open` under the headless policy gives a failed `window_opened`; no `gpu.device` gives `device_failed`. Then N5 is repeated **inside** the sandbox: 33/33. The authority manifest lists requested, permitted, granted and enforced sets. |
| **N7 kernels** | `Nyn.KernelDecl`, device-subset typing, `Backend.Spirv` | All 193 `spv-raw` and 161 `spv` modules byte-equal to `golden/manifest.txt`; `spirv-val --target-env vulkan1.3` passes on each; spv `manifest.json` equal |
| **N8 all Noema** | none; one GPU turn | N5 with the Noema spv directory: 33/33 |
| **N9 bakes** | ingest of the 8 bake programs; `DataArtifact`/`BuildRecipe` | A fresh-directory bake chain with Noema-built tools gives world hashes equal to `world_imp`'s file manifest; N8 is re-run on that world: 33/33 |
| **N10 interactive** | window and input grants, the `--fly` policy | A scripted `--fly --input-script` 150-frame run replays its nyn-recorded host trace with exit 0; the fly-through benchmark fps (mean, 1 % low, p99.9) is within the noise floor of nyn's LLVM build (ADR 0001's metrics) |

N0 has no prerequisites. N7 needs N1 and N2 but not N3, so the kernel work and the CPU backend are independent once
the front end exists. Every R6 milestone (N5, N6, N8, N9) is one GPU turn in a stacked round.

---

## 7. Risks, open decisions, first steps

### Risks

1. **A moving target.** The valley rounds keep landing looks, golden-1 is recaptured on each landing, and the
   consolidation moves and renames the tree (PLAN §4.2, M6).
   - *Mitigation:* pin each Noema attempt to a golden's commit, and re-ingest by tree hash.
   - Ingestion is a pure function of the source tree, and the store's transaction diff shows which objects changed.
   - Port the **spec semantics**, not the Rust crates being consolidated.
2. **The kernel extension ripples through every proof.** Every function and theorem that matches on `Ty`, `Lit`,
   `Prim` or `Expr` must be extended (Safety, Check, Canon, Persist, Meta.Quote, Rewrite, IRSim). This is the real
   price of stance A over a "trusted external compiler".
   - *Mitigation:* the additions are leaf cases (new literal and primitive constructors, no new binding forms),
     so the structure of the proofs is unchanged.
3. **Performance and in-place updates.** Without destructive update of unique buffers, 514 `with` sites and every
   `Buffer` append copy, which makes the host quadratic. R3 is insensitive to speed, but its replay must finish in a
   432 s-class time, and N10's fps must hold.
   - `Compile.InPlace` (uniqueness refinement) is on the critical path to N4 in practice, not an optimisation.
4. **Byte-exact SPIR-V means following nyn's emitter.** Any divergence in ID order changes bytes, and `@contract`
   lets drivers fuse differently, so pixels change too.
   - If byte identity proves impractical, the fallback is R6b (within golden-0's floor) at owner discretion. golden-1
     is byte-repeatable, so any floor tolerance is a new, owner-signed tolerance.
5. **Vulkan under AppContainer is unverified.** The fallback profile weakens filesystem confinement to the in-process
   command check (§4.5.5).
6. **The trace is large.** 5.4 GB per golden-1 capture. Keep it outside the repository, as today, and treat it as a
   pinned `DataArtifact` by hash.
7. **CRT and driver are inputs.** The ucrtbase version, GPU, driver and Vulkan loader should be in the golden manifest
   (PLAN M0/D0). R6 must refuse to judge (exit 2) when they differ.

### Open decisions for the owner

- **D1. Target golden.** Byte-exact golden-1 (R3 + R6a, recommended), or R6b within golden-0's floor?
- **D2. Noema's SPIR-V.** Must it be byte-identical to nyn's (mirror the emitter; recommended for the golden), or are
  pixels within a signed floor enough?
- **D3. Where the language lives.** Is Noema to become the language's home (nyn text as an ingestion projection,
  `nyn check` retired as arbiter later), or a second implementation that tracks nyn? This decides whether Noema
  must reproduce nyn's *rejections*.
- **D4. Trusting nyn's C.** Accept nyn's C runtime and executor (62k lines) as trusted Noema shell code, outside the
  Lean audit (precedent: `ffi/noema_sandbox.c`, `ffi/noema_sqlite.c`)?
- **D5. Adding LLVM.** Accept LLVM (clang 23.1.3, pinned as nyn pins it) as a Noema toolchain dependency beside the
  Lean compiler?
- **D6. The GPU sandbox profile.** If AppContainer refuses Vulkan, is a Job-Object-only "GPU profile" with recorded
  enforced/granted differences acceptable?

### What I would do first

1. **N0.** It needs no Noema code and proves the harness against golden-1.
2. **A GPU-sandbox spike in the coordinator's GPU turn.** Run golden-1's nyn exe headless through
   `NoemaShell.Sandbox` with directory grants and a raised Job limit. It answers risk 5 before any design depends on
   it.
3. **A thin vertical slice through N1, N2 and N3.**
   - Extend the kernel with `u8`/`u32`/`array` only, and ingest `libraries/png` and `libraries/device_stream/bytes`.
   - Compile a one-step `program` from `libraries/program/tests` through LIR and LLVM linked to nyn's runtime.
   - Pass its host-trace replay.

   This validates the decisive architectural bets (wire-defined ABI, arena allocation, the glue template, R3 as the
   cross-compiler rung) at the smallest scope, before floats and kernels are built.

---

## 8. Files relied on

Noema (`C:\dev\noema`):

- `docs/SPEC.md`, `manifest/implementation.json`, `manifest/theorems.json`
- `Noema/Core/Syntax.lean` (Prim, Ty), `Noema/Authority/Host.lean`, `Noema/Backend/LeanGen.lean`
- `NoemaShell/Rt.lean`, `ffi/noema_sandbox.c`, the `Noema/` module tree, `git log` (`88cca72`)

nyn (`C:\dev\rho`, `main` at `17f5709de`):

- Top level and agent docs: `docs/agents/map/index.md`, `README` set (not quoted)
- Specification: `docs/spec.md` §14, §15, §30-34, §54-55, §151
- Decisions and contracts: `docs/adr/0001-native-code-generator.md`, `docs/host-trace.md`
- Render program: `tools/nemora_render/{build.nyn, README.md, src/main.nyn, contact_sheet.py, judge/README.md,
  serve/, scenes/valley/, scenes/valley/ncam/*.ncam}`
- Kernels: `tools/nemora_kernels/{README.md, src/image_tonemap.nyn}`
- Libraries: `libraries/program/src/{program.nyn, wire.nyn}`
- Compiler glue: `modules/nyn-build/src/program_glue.rs`
- Runtime and executors: `runtime/nyn_runtime.h`, `runtime/nyn_runtime.c` (step loop), `executors/README.md`
- Bakes: `scripts/valley_bake_chain.ps1`
- Line counts over `crates/`, `modules/`, `apps/`, `runtime/`, `executors/`, `engine/`, `libraries/`, `tools/`

Consolidation (`C:\dev\nyn-consolidate`):

- Plans and analyses: `PLAN.md`, `compiler.md`, `equivalence-tooling.md`
- Golden-0: `golden/{manifest.txt, floor-a-vs-b.md, build-determinism.md, compare.py}`, `golden/sheets/golden0_1.png`
- Golden-1: `golden1/{manifest.txt, replay-same.txt, g1-vs-stack2-on1.md, gpu_turn.ps1}`
- World: `C:\dev\target3-r4\world\world_imp` (size only)
