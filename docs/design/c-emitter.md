# Design note: emitting C (and other languages) from Noema definitions

Task WG-6252 (P3a speed probe, under WG-6234). This note fixes the structure of a code emitter
written as Noema definitions, describes the slice that was built to measure it, gives the
measurements and ends with a verdict (section 8) written to be pasted as a comment.

The owner constraint (2026-12-05) shapes all of it: Noema gains only fundamental, general
capabilities. Noema is meant to emit C now and TypeScript, Rust and other languages later, so
the emitter is split into three layers, and nothing specific to nyn or to C goes into Noema's
core or into the general layer.

## 1. Layers

| Layer | What it holds | Where it lives in the slice | Who may depend on it |
|---|---|---|---|
| **(a) Target-neutral code generation** | A structured model of emitted programs (`Codegen.Code`); a printer framework built on an efficient text type (`Codegen.Text`) | `codegen/Codegen/{Code,Text}.lean`, committed as `lean.Codegen.*` | Every backend and every source adapter |
| **(b) Target backends** | One printer per target language: `Code` to that language's text, plus the language's fixed prelude and compile flags | `codegen/Codegen/C.lean` (C). TypeScript and Rust are sketched in section 4 | Source adapters, through layer (a) types only |
| **(c) Source-side adapters (plugins)** | The source language's IR as Noema types, and the lowering from it to layer (a) | `plugins/nyn/NynPlugin/{Mir,Lower}.lean`, committed as `lean.NynPlugin.*`; the NMIR to `NynPlugin.Fn` adapter and the probe driver are in `plugins/nyn/CEmitProbe.lean` | Nothing in Noema. A plugin is data plus tool objects, as in `docs/proposals/codebase-plugins.md` |

Rules the slice follows:

* `Noema/` (core, graph, API, backends) is unchanged. The three layers are two new Lake
  libraries, `Codegen` (layers a and b) and `NynPlugin` (layer c), plus one probe executable.
  None of them is imported by `Noema` or `NoemaShell`.
* Layer (a) knows no source language: no opcode, register, trap or runtime name. Layer (b)
  knows one target language and nothing about the source: the C printer cannot tell whether
  its input came from nyn, from a C front end or from a hand-written Noema program.
* Layer (c) knows nyn: NMIR v1 opcode and terminator codes, `aux` vocabularies, the trap
  protocol and the runtime ABI. It targets layer (a) only. The same lowering feeds the C
  printer now and a TypeScript or Rust printer later, so a nyn-specific choice made in the
  lowering is made once, for every target.

All three layers are written in the Lean subset that `noema-ingest` translates
(`NoemaShell/Ingest.lean`): structural recursion, `Nat`/`Int`/`String`/`Bool`, inductive types
including nested ones, `List`, `Option`. The same source is therefore (1) committed to the store
as kernel objects through `txn.commit` and run on the reference machine and the native backend,
and (2) compiled as ordinary Lean. Path (2) is a differential oracle (the outputs must be
byte-identical, and are) and an upper bound on speed for the same algorithm.

## 2. Source side: how MIR becomes Noema data (layer c)

### 2.1 Types

`NynPlugin.Mir` defines the types a Noema program receives a nyn function in. Each one is the
NMIR v1 structure (`Noema.Nyn.NMIR.Function`) with its fields kept:

| Type | Fields | Notes |
|---|---|---|
| `Cls` | `int`, `float`, `ptr` | A register's value class. Aggregates and vectors never reach a register in the valley |
| `Rep` | class, bit width | `int 1` is a mask, held in a byte |
| `Ret` | `none`, `direct Rep`, `indirect` | The result passing of a signature |
| `Sig` | parameter reps, result | Parsed from the NMIR descriptor form |
| `Sym` | link name, is-function, optional static index | A symbol slot of the function |
| `Static` | bytes, alignment, mutable | Data the function owns |
| `StackObj` | size, alignment | A stack slot |
| `Inst` | opcode, dest, three operands, `imm : Int`, symbol, stack slot, signature, call arguments, `aux` | One instruction. All optional slots are `Option Nat` |
| `Case` | value, target, arguments | A switch arm |
| `Term` | kind, condition, value, two targets and their arguments, default, cases, `aux` | A terminator |
| `Block` | parameter registers, instructions, terminator | A block owns its instructions |
| `Param` | register, rep | |
| `Fn` | index, symbol, params, result, register reps, stack, symbols, statics, signatures, entry, blocks | One function |

The adapter (`toMir` in `CEmitProbe.lean`, ordinary Lean in the shell) does three
re-arrangements, all of them of data the file already holds. It cuts the instruction arena into
per-block runs (up to each terminator's `position`). It parses the descriptor forms, which are
Rust `Debug` text in NMIR v1, into `Rep`, `Ret` and `Sig`. It reads the `i128` immediate as a
signed `Int`. It then encodes each `Fn` as a kernel expression of constructor applications
(`lean.NynPlugin.Fn#0 [...]`).

### 2.2 Encoding and sizes (measured)

The 30 probe functions (2,248 instructions) are committed as 30 definitions
`cemit.input.f<i>` plus a list `cemit.input`. The whole commit, which includes the 167 ingested
emitter objects, is 3.96 MB of JSON: about 1.7 KB per MIR instruction. A whole valley encoded
this way would be about 420 MB. Section 7.4 explains why this is a problem.

### 2.3 Lowering

`NynPlugin.Lower.lowerFn : Fn → List Codegen.Decl` maps one function to target-neutral
declarations:

* every register becomes a typed local `r<i>`, every parameter `a<j>` and every stack slot a
  byte array `s<i>` of its size and alignment;
* each block becomes a labelled block `b<i>`. Block parameters are phis: each edge that carries
  arguments gets its own block `e<pred>_<slot>`, which copies the arguments into temporaries
  `t<pred>_<slot>_<j>` first and then into the parameters. That is a parallel assignment, so
  swaps are correct;
* opcodes 0..33 and 51 (constants, symbol and stack addresses, moves, loads and stores at an
  offset, every conversion, integer and float arithmetic, comparisons, bit operations, shifts,
  element addresses, memory copy and zero, calls, runtime checks, sqrt, select) map one to one to
  `Codegen.St`. The meaning of each opcode follows nyn's LLVM emitter (`modules/nyn-llvm`,
  read-only): integer arithmetic wraps; a shift amount is masked to `width - 1`; float-to-integer
  saturates; an element index is sign-extended to 64 bits and multiplied with wrapping;
  integer predicates `ord`/`uno` become `eq`/`ne`; float predicates are ordered, except `une`;
* terminators: branch, conditional branch, switch (a duplicate case value keeps its first
  target, as LLVM does), return, unreachable, trap;
* not lowered: opcodes 49 and 50 (`tail-call` and `incoming-address`). They print the identifier
  `ECG_REFUSED_OPCODE_<n>`, which does not compile, so a function that uses them fails loudly
  rather than silently. Section 5 covers tail calls.

The lowering reads registers, blocks, symbols and signatures by position from `List`s (`nth`),
because the subset, and Noema, has no indexed array. This is the main measured hot spot
(section 7.3).

## 3. Target-neutral layer (a)

### 3.1 `Codegen.Code`: the model of an emitted program

A first-order, explicitly typed, control-flow-graph program:

* `Ty`: `sint n`, `uint n`, `float n`, `ptr` (one byte-addressed pointer type), `void`;
* `Ex`: variables, integer literals given as bit patterns, float literals given as IEEE bits,
  `bin`/`cmp`/`bnot` at a named type, `conv`, `bitcast`, `sat`, `sqrt`, `load`, `offset`
  (address arithmetic that wraps), `addr`, `call`, `select`;
* `St`: `set`, `store`, `eval`, `copyBytes`, `zeroBytes`, `trap c e` (if `c`, evaluate `e`, which
  does not return), `goto`, `branch`, `switch`, `ret`, `retVoid`, `unreachable`;
* `Block` (a label and statements), `Func` (name, link name, result, parameters, locals, stack
  slots, entry label, blocks), `Decl` (function, external function, external data, byte data,
  note), `Module` (one output file).

Every operation names the type it works at, so no printer infers types. The meaning of each
operator is fixed by the model, not by any target: integer arithmetic wraps; `div`/`rem`
truncate and are never given a zero divisor or `MIN / -1`; shift amounts are below the width;
`shr` is arithmetic exactly when the type is signed; floats are IEEE round-to-nearest with no
contraction; comparisons give 0/1 at `uint 8`. A backend's job is to reproduce these meanings
in its language. Section 4 lists where that is easy and where it is not.

Two names travel with each symbol: `name`, the identifier the producer chose for the target
(the lowering derives them from numbers), and `link`, the symbol the object file must carry
(for nyn, names such as `nyn.engine.camera.ncam.pow10_u64`, dots included). A printer keeps
the link name exactly wherever its target allows.

### 3.2 `Codegen.Text`: building text

A `Text` is a rope (`nil | str s | cat a b`). Building one is O(1) per piece and never copies.
A rope becomes a string once, at the end. The kernel's only text-building operation is
`strAppend`, a copy of both operands, so the slice carries two renderers:

* `render` gathers the leaves and joins them pairwise in rounds, so each byte is copied
  O(log leaves) times whatever the runtime does;
* `renderLinear` appends leaf after leaf. That is quadratic, unless the runtime appends in
  place.

Measured (section 7.3): on 202 KB of output and 69,259 leaves the two take the same time on
both backends. The current runtimes (Lean's `String.append` on an unshared string) append in
place. That is a property of the host runtime, not a guarantee Noema states. Section 8 proposes
making it one.

### 3.3 Printer framework

A backend is a set of total functions from `Code` to `Text`, one per syntactic category
(`ex`, `st`, `block`, `func`, `decl`, `unit`), plus a constant prelude string. The C printer is
a mutual structural recursion over `Ex`. The rest is plain recursion over lists. Targets that
lack `goto` (TypeScript, Rust) print a block graph as a dispatch loop
(`let L = 0; for (;;) switch (L) { case 0: ...; L = 3; continue; ... }`), or structure the
graph first. That restructuring (Relooper or Stackifier) is general and belongs in layer (a), as
a `Code` to `Code` pass that adds structured `loop`/`block`/`break` statements. It is not part of
this slice.

## 4. Target backends (layer b)

### 4.1 C (built)

`Codegen.C.unit : Module → Text`.

* **Prelude.** `<stdint.h>`; `ecg_ld_<t>`/`ecg_st_<t>` loads and stores through
  `__builtin_memcpy` (no alignment or aliasing assumption); `ecg_bc_<to>_<from>` bitcasts;
  `ecg_f32_bits`/`ecg_f64_bits` for float literals given by bit pattern; `ecg_ord` for
  ordered/unordered float comparison; `ecg_off` for wrapping pointer arithmetic through
  `uintptr_t`; `ecg_sat_*` saturating float-to-integer conversions (NaN to 0) matching LLVM's
  `fpto[su]i.sat`.
* **Integer semantics.** Registers are unsigned. Wrapping operations work at the unsigned type,
  with an explicit cast back to the operation's type. Signed division, remainder and arithmetic
  shift convert their operands to the signed type and convert the result back. One case is not
  defined by the casts alone: 8- and 16-bit operands are promoted to `int`, where a multiply can
  overflow. `-fwrapv`, from WG-6234's documented flag set, makes that case defined too.
* **Symbols.** Every function and every piece of data gets an `__asm__("<link name>")` label,
  so dotted nyn names are kept exactly, and C identifiers stay short (`N<k>`, `f<k>_F<slot>`).
* **Control flow.** One C function per `Func`: locals declared first, then `goto entry;` and
  labelled blocks. `trap` prints `if (c) { call; __builtin_unreachable(); }`.
* **Flags.** `-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11`. `-ffp-contract=off`
  keeps `a*b+c` from becoming an FMA, which would change float results against the golden.
* **Running gcc.** Through tool objects, exactly as `NoemaTests/GccTest.lean` does. A
  `tool.gcc-c` object (pinned `gcc.exe`, `cc1.exe`, `as.exe` by sha256, with `-c` and the flag
  set) and a `tool.gcc-link2` object are committed. The MinGW headers and libraries are staged
  into a user-owned data root (`out/cemit/mingw-data`, WG-6245's limitation). `tool.run` runs
  them in the AppContainer sandbox, with the probe's work directory granted.

### 4.2 nyn's runtime ABI, as the lowering meets it

This comes from `modules/nyn-llvm` and `runtime/nyn_runtime.h` at the NMIR v1 pin. It is
plugin knowledge and lives in layer (c):

* **Calling convention.** nyn uses `fastcc` between Nyn functions and the C convention for
  entries, exports and foreign calls. Any convention may be used between Nyn functions, because
  callers and callees are emitted together. The C emitter uses the platform C convention
  throughout (Win64), which matches every foreign and exported boundary as it is.
* **Results.** `indirect` results are returned through a pointer, as the descriptor says. The
  lowering keeps NMIR's pointer-typed result, so no aggregate crosses a C function boundary
  by value.
* **Traps.** A failed `runtime-check` calls
  `nyn_trap(int32_t check, const nyn_trap_site *site, uint64_t subject, uint64_t bound)`, which
  does not return. `site` is the address of the guard's static `nyn_trap_site` record, emitted
  as byte data from the function's statics. A `trap` terminator passes a null site. Operand
  counts per check kind are `[1, 2, 2, 1, 1, 1, 0]`. A one-operand check fails on zero. A
  two-operand check fails if its subject is at or above its bound, compared unsigned at the
  subject's width (pointers as `u64`). A zero-operand check always fails.
* **Allocation and helpers.** `nyn_buffer_alloc`, `nyn_buffer_grow`, `nyn_buffer_concat`,
  `nyn_buffer_release`, `nyn_crt_*` (for example `nyn_crt_fmod`) are external functions declared
  from the call's signature. nyn's LLVM emitter inlines a fast path for `nyn_buffer_grow`
  (`nyn.buffer_grow.inline`, checking `nyn_buffer_grow_fast_ok`). The C emitter calls the
  runtime function directly, which is the same behaviour without that optimisation.
* **Program entry.** `nyn_program_init`/`nyn_program_step` (and `nyn_main`) are ordinary
  exported functions in NMIR, emitted under those link names.
* **Not met yet.** Tail-call cycles: nyn emits `tailcc` + `musttail` for them, and C has no
  guaranteed tail call. Options are `__attribute__((musttail))` (Clang only, not GCC 13),
  trampolining, or merging a cycle's functions into one C function with a dispatch switch. This
  affects the 54 functions that use opcodes 49/50. 128-bit division shims are not used by the
  valley.

### 4.3 TypeScript (sketch)

Same `Code` input. A `Codegen.TS` printer and its prelude.

| Point | C | TypeScript |
|---|---|---|
| Integers up to 32 bits | native unsigned types and casts | `number` with `x \| 0` / `x >>> 0` after each operation; `Math.imul` for 32-bit multiply |
| 64-bit integers | `uint64_t` | `bigint` with `BigInt.asUintN(64, x)` / `asIntN` after each operation (slow), or a pair-of-u32 representation in the prelude |
| Division by `MIN / -1`, shifts | guarded by the model's contract | same contract. `>>` vs `>>>` chosen by signedness |
| f64 | `double` | `number`: exact IEEE binary64, no contraction |
| f32 | `float`, `-ffp-contract=off` | `Math.fround` after every operation (exact for +, -, *, /, sqrt) |
| Saturating conversions, bitcasts | prelude helpers | prelude helpers over a shared `DataView` |
| Memory | raw pointers, byte arrays | one `ArrayBuffer` heap; `ptr` is a `number` offset; `load`/`store` are `DataView` calls with little-endian set; stack slots are allocated from a shadow stack in the heap |
| Control flow | `goto` | dispatch loop, or structured output after the layer (a) pass |
| Link names | `__asm__` labels | an export table mapping link names to functions; external functions resolved through an imports object |
| Modules | one `.c` file | one ES module per `Module`; `externFunc`/`externData` become imports |

### 4.4 Rust (sketch)

| Point | Rust |
|---|---|
| Integers | `u8..u64`/`i8..i64` with `wrapping_add`/`wrapping_mul`/`wrapping_shl` etc. (the model's wrapping is Rust's `wrapping_*` exactly); `as` casts for conversions |
| Floats | `f32`/`f64` operations are IEEE with no contraction by default; `as` from float to integer already saturates with NaN to 0, which matches `sat` |
| Memory, ownership | The model's memory is untyped bytes behind one `ptr` type. Rust gets it as `*mut u8` with `read_unaligned`/`write_unaligned`/`copy_nonoverlapping` inside `unsafe` functions. Safe Rust would need a source language whose ownership is known, which nyn MIR does not carry. A safe target would be a different lowering (layer c), not a different printer |
| Control flow | no `goto`: a `loop { match state { ... } }` dispatch, or structured output |
| Link names | `#[export_name = "..."]` / `#[link_name = "..."]` keep dotted names; external functions in `extern "C"` blocks |
| Modules | one `.rs` file per `Module`, compiled with `rustc --crate-type=staticlib`, pinned as a tool object like gcc |

Both sketches need only what layer (a) already has, plus the structuring pass (section 3.3).
Nothing in the nyn lowering changes.

## 5. How the shell writes the C and compiles it

1. `txn.commit` stores the emitter objects (`lean.Codegen.*`, `lean.NynPlugin.*`), the input
   definitions and the entry definitions `cemit.main.*` (each `unit → τ`).
2. Evaluating `cemit.main.emit` (reference machine, or `compile.native` + run) yields the C
   source as a Noema `str`.
3. The shell writes it into the tool's work directory (`out/cemit/probe.c`). A later version
   would make this an effect (`host.file.write` with a grant) or pass it as a tool input.
4. `tool.run tool.gcc-c` compiles it in the sandbox to `probe.o`. `tool.gcc-link2` links a
   harness for the pure functions (section 6).

## 6. The slice

* **Functions (30, 2,248 MIR instructions)**, chosen to cover each requested area:
  `nyn.engine.camera.free_fly.{fly_heading_deg, fly_speed, fly_camera}`,
  `nyn.engine.camera.jitter.{halton, jitter, jitter_ndc, jittered}`,
  `nyn.engine.camera.ncam.{pow10_exact, pow10_u64, decimal_to_f64, first_sun_invalid, bytes_at_are, digit_run, at_byte}`,
  `nyn.engine.camera.path.{check_key, count_frames_le, segment, point}`,
  `nyn.engine.frame.uniforms.world_split`,
  `nyn.engine.input.bindings_text.{pow10_f32, parse_num, function_key}`,
  `nyn.engine.input.live.pad_values`, `nyn.engine.input.mapping.{contribution, action_value}`,
  `nyn.engine.nemora_agg_stream.predict.gi_level`, `nyn.engine.camera.glam.glam_slerp`,
  `nyn.engine.frame.glam_mat.shuffle_ps`, `nyn.engine.frame.bytes.push_zero_bytes`,
  `nyn.engine.nemora_agg_stream.tree.literal.0`.
  Between them: integer and float arithmetic, every comparison kind, loops, switches, calls
  (Nyn-to-Nyn and runtime: `nyn_buffer_alloc`, `nyn_buffer_concat`, `nyn_crt_fmod`), loads and
  stores, statics, stack slots, runtime checks and traps.
* **Committed** through `txn.commit` (one transaction of 200+ objects; the JSON-RPC line is
  written to `out/cemit/commit.jsonl`).
* **Agreement.** The C from the reference machine, the C from the native backend (both
  renderers) and the C from compiled Lean are byte-identical (202,412 bytes).
* **gcc.** `gcc -c` of the 30 functions with the pinned flag set in the sandbox: exit 0, no
  diagnostics.
* **Harness.** `plugins/nyn/harness/pow10_harness.c` links the emitted `pow10_u64`,
  `pow10_exact` and `pow10_f32` (sandbox link through `tool.gcc-link2`) and prints 108 sample
  results. The driver computes each expected value on the Noema reference machine (kernel `u64`
  multiply, binary64 and binary32 multiply chains). **108 of 108 agree.**
* **Whole valley, as a coverage check (compiled Lean, outside the store).** The adapter accepts
  all 2,878 functions. The lowering emits 20.6 MB of C. `gcc -fsyntax-only` on it reports exactly
  108 errors, all of them the deliberate `ECG_REFUSED_OPCODE_49/50` identifiers in 54 functions
  (111 + 132 sites). Every other function of the valley passes gcc's front end. Only syntax
  and type checking was run on the whole file; nothing beyond the 30 functions was compiled to
  an object or run.

Reproduce: `lake build noemacemitprobe`, then `lake exe noemacemitprobe` (flags:
`--skip-ref`, `--skip-native`, `--only N`, `--per-fn`, `--all`, `--nmir <file>`). The default
NMIR path is the WG-6233 valley build.

## 7. Measurements

Machine: the development PC (Windows 10, one process, CPU only). Times are wall clock, from
`IO.monoMsNow` around the measured call. Native run times are measured from the driver
(process start to exit). Peak memory is `PeakWorkingSet64`, sampled every 20 ms by a PowerShell
wrapper. Each variant ran at least twice. Ranges are given where runs differed by more than a
few percent.

### 7.1 Throughput on the probe (30 functions, 2,248 instructions, 202,412 bytes of C)

| Path | Time | MIR inst/s | C bytes/s | Notes |
|---|---|---|---|---|
| Compiled Lean (same source, ceiling) | 10 ms | 225,000 | 20 MB/s | Whole valley: 1,578 ms, 154,000 inst/s, 13 MB/s |
| Reference machine (`Noema.run`) | 2,061–2,232 ms | 1,000–1,090 | 91–98 KB/s | 28.0 M steps at 12.5–13.9 M steps/s |
| Native backend, process total | 728 ms | 3,090 | 278 KB/s | includes start-up and building the embedded input |
| Native backend, net of the input-only program (270 ms) | 458 ms | 4,900 | 442 KB/s | 4.6x the reference machine |
| Native build (`compile.native`) | fails | | | elaboration hits `maxHeartbeats 200000` on the 2.07 MB generated module |
| Native build with `maxHeartbeats 0` patched in | 171–173 s | | | 2.07 MB generated Lean, 33.6 MB generated C, 17.4 MB executable |
| `txn.commit` of emitter + input | 4.5 s | | | 3.96 MB JSON |
| gcc `-c -O2`, 30 functions, sandbox | 1.85 s | | | |

### 7.2 Memory

* Native executables: peak working set 6.9 MB (input only), 18.4 MB (lowering), 26 MB
  (lowering and printing), 30–37 MB (full emit, either renderer).
* Driver process with the reference machine: 386.4 MB peak, against 386.1 MB for the same
  driver with the reference runs skipped. The peak is set by decoding the whole 11 MB NMIR
  module (2,878 functions). The reference runs on the probe do not raise it measurably.

### 7.3 Where the time goes (profile by subtraction)

Entries share all code and stop at successive points: `input` (build the input values only),
`lower` (lower to `Code`, return the declaration count), `print` (also print to a rope, return
the leaf count), `emit` (also render), `linear` (render leaf by leaf).

| Phase | Reference steps | Share | Native ms (net) |
|---|---|---|---|
| Build input values | 0.14 M | 0.5% | (in the 270 ms baseline) |
| **Lowering** | **22.82 M** | **81%** | 381 |
| Printing to a rope | 2.97 M | 11% | 18 |
| Rendering (pairwise) | 2.09 M | 7.5% | 59 |
| Rendering (linear) | 1.95 M | 7% | 57 |

Lowering cost is not linear in function size. Per-function runs (`--per-fn`, 30 points) fit

  steps(lower) ≈ 4,184 · inst + 38.6 · inst · regs (R² = 0.987)

so steps per instruction run from 3,250 (24 instructions) to 16,900 (`glam_slerp`, 318
instructions, 336 registers). The quadratic term comes from reading register types, block
parameters, symbols and signatures with `nth` over `List`s. The constant term is mostly the
if-chain dispatch on opcode numbers (up to 34 comparisons) and repeated `regTy` reads. Strings
are not a hot spot at this size: the two renderers cost the same, because both runtimes append
in place to an unshared string. Boxing shows up only in the native backend's profile (7.5).

### 7.4 Projection to the whole valley (243,449 instructions, 2,878 functions)

From the fit, using the valley's own Σ inst·regs = 168.4 M (the largest function alone has
7,411 instructions and 8,415 registers):

| | Steps | Reference machine (13 M steps/s) | Native (4.6x) | Compiled Lean (measured) |
|---|---|---|---|---|
| As built | 8.0 G (lower 7.5 G, print 0.29 G, render 0.23 G) | about 620 s | about 135 s | 1.6 s |
| With O(1) indexed lookup (quadratic term removed) | 1.5 G | about 120 s | about 26 s | |

These execution figures assume the input is already in the store. Two costs that grow with the
input decide whether a whole-valley run can even start:

* **Input representation.** At 1.7 KB of JSON per instruction, the valley would be about
  420 MB in one commit. At the measured 4.5 s per 3.96 MB, that commit alone would take
  about 8 minutes.
* **Native build.** `compile.native` embeds every reachable definition, the input included, in
  the generated Lean module. The probe's 2 MB module already needs 172 s to build and exceeds
  the default heartbeat limit. A valley-sized module (about 200 MB) cannot be built this way.

**Update (WG-6261, measured).** Value objects and run-time inputs remove both costs. The valley's
MIR (2,878 functions, 243,449 instructions, 7.48 M data nodes) is one value object
(`SemObject.value`): 11.45 MB of compact canonical encoding, 47 bytes per instruction, sent as a
22.9 MB `txn.commit` request (hex in JSON) and committed in 8.8 s, of which JSON parsing is 2.2 s and
decoding 2.0 s. The expression encoding of the same data would be about 420 MB. The probe's emitter
is built once, without its input (`compile.native` on `lean.NynPlugin.emitC : List Fn → str`:
221 KB of generated Lean, 4.0 MB of C). One build took 29.0 s; with parallel work loading the
machine, builds took 34.7 s (elaboration 15.7 s, C compile and link 17.3 s) and 37.7 s. With the
input embedded it took 172 s. The 30 s target is therefore not reliably met: what remains is the
emitter's own generated code, which the native backend work (WG-6262, WG-6254) shrinks. The
same artifact runs on any input (`exec.native` with `input`, read from stdin) and its output is
byte-identical to compiled Lean. Reproduce with `noema-cemit-probe --values` and
`--valley-values`.

### 7.5 Native backend observations (read from the generated `Main.lean`)

* Every global is a closure value. A multi-argument call allocates one closure per argument
  (curried), and every call goes through `apply`, a single `match` over all closure indices.
* Constructors carry their type id as a `String` (`ncon "lean.List" 1 [...]`), so each
  allocation and each case analysis carries a string.
* The environment is a `List NV`, read with `envGet` by position.
* Each operation is a `bindV` in `RtM = ReaderT RtCtx (ExceptT RunOutcome IO)`.
* Primitives go through the generic `primV`/`Prim.eval` dispatch.

Compiled Lean runs the same algorithm 45x faster than the native backend (225,000 vs
4,900 inst/s net).

### 7.6 Defects found on the way

* `expr.eval` overflows the stack (`Stack overflow detected`) on a 28 M-step evaluation, even
  with a 1 GB stack. `Noema.Sim.driveCore` recurses once per machine step. The probe calls the
  tail-recursive `Noema.run` instead.
* `compile.native` fails on large generated modules (heartbeat limit, above).
* The ingest subset rejects wildcard patterns that compile to `_sparseCasesOn` ("sort:
  unsupported type"), and literal patterns on `Nat` that elaborate to `dite`. The slice was
  rewritten with exhaustive matches and `if` chains to fit. That rewrite is also where the
  opcode if-chain cost comes from.

## 8. Verdict (comment-ready for WG-6234)

**Do not write the full MIR to C emitter on Noema's current execution paths yet.** The design
works. The 30-function slice is byte-identical on the reference machine, the native backend
and compiled Lean. gcc accepts it in the sandbox, and the pure functions agree with the
reference machine on 108 of 108 samples. The lowering also covers every function of the valley
except the 54 that use tail calls (opcodes 49/50), at gcc's syntax and type level. The
measured cost, though, rules out the whole valley as things stand:

* about 620 s on the reference machine and about 135 s natively, as projected;
* a 420 MB input commit;
* a native build that already needs 172 s, and a raised heartbeat limit, at 1% of the input.

Compiled Lean does the same work in 1.6 s.

Each of the general capabilities below removes a measured cost. None is specific to nyn or to C.

1. **Indexed arrays** (WG-6258) (kernel type `array τ` with `size`, `get`, `set`, `push`, `ofList`; `set`
   in place when the array is unshared). *Fundamental because* any program that keeps a table
   indexed by small integers needs it: registers, blocks, symbol tables, interpreters, graph
   algorithms. Without it, every indexed lookup is O(n), and lowering becomes quadratic in
   function size: 81% of steps, and 6.5 G of the 8.0 G projected valley steps. *Target:* the
   per-instruction lowering cost no longer depends on function size (the `inst·regs`
   coefficient goes from 38.6 to under 1 step), so the valley lowering takes at most 1.1 G
   reference steps.
2. **Finite maps** (WG-6259) (`map κ τ` over a total order on `int`/`str`/fixed-width keys: `empty`,
   `insert`, `find?`, `toList` in key order). *Fundamental because* deduplication, symbol
   resolution, interning and memoisation need it in every compiler and most programs. The slice
   deduplicates externs and statics with O(n²) list membership. *Target:* `find?`/`insert` in
   O(log n) steps, measured flat in n on a microbenchmark of 10⁵ keys.
3. **A text builder with a stated cost** (WG-6260) (a `text` type or the rope above made standard, with
   `append` O(1) and `render` O(bytes), stated in the semantics and not left to the host's
   reference counts), together with **character/byte access to strings** (`str.byteAt`,
   `str.ofBytes`, `str.slice`). *Fundamental because* every emitter, printer and serialiser
   produces text. The subset's missing `Char` forced every generated identifier to be built
   from numbers. Escaping a source name (a C identifier from a dotted symbol, a TS string
   literal) is impossible without byte access. *Target:* rendering stays at or below 1 step per
   leaf plus O(bytes) at 20 MB of output. It costs 7.5% today only because both runtimes happen
   to append in place.
4. **Compact data values and inputs supplied at run time** (WG-6261). Large structured inputs should be
   committed as canonical value objects (or `bytes` with a decoder), not as constructor
   expressions. `exec.native`/`expr.eval` should accept a value argument or a value-object id,
   instead of compiling the input into the program. *Fundamental because* any data-processing
   program (compilers, renderers, analysers) has inputs much larger than its code. *Target:*
   the valley's MIR commits in under 50 MB (at least 8x smaller than the 1.7 KB/instruction
   expression encoding), and the native build of the emitter does not depend on input size (the
   probe's emitter, without the input, builds in under 30 s).
5. **A native backend that compiles first-order code directly** (WG-6262). Known calls go directly to an
   uncurried function of the right arity, with no closure allocation and no `apply`.
   Constructor tags are numbers, with type ids resolved at build time. Environments become
   locals. The effect monad is used only where effects are reachable. Primitives are called
   directly, not through `Prim.eval`. The heartbeat limit is lifted in generated modules.
   *Fundamental because* it is the speed of every Noema program, not only of emitters.
   *Target:* at least 25,000 MIR inst/s on this probe with item 1 in place, which is within
   10x of compiled Lean (225,000 inst/s) and 5x today's native rate.
6. **A tail-recursive drive loop for `expr.eval`** (WG-6263). This is a defect, not a capability.
   `driveCore` should get the constant-stack loop with an equality proof, as `run`/`runTR`
   already have. *Target:* a 100 M-step evaluation through the API completes.

The order follows dependencies. Items 1 and 6 unblock a fair reference-machine measurement of
the whole valley. Item 4 unblocks feeding the valley at all. Item 5 builds on 1 and 4. Items 2
and 3 are needed by the full emitter (deduplication, identifier escaping), not by the speed
target.

With items 1, 4 and 6, the projected whole-valley emit is about 120 s on the reference machine.
With item 5 it is in the tens of seconds natively. That is the point at which to proceed with
the full emitter, starting with tail-call cycles (section 4.2) and the structuring pass that
TypeScript and Rust will need (section 3.3).
