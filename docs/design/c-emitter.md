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
NMIR v1 structure (`NynPlugin.NMIR.Function`) with its fields kept:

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
* opcodes 49 and 50 (`tail-call` and `incoming-address`) are lowered since WG-6270, as described
  in section 9: a tail call is a call, the tail-call cycles are merged by `Codegen.Tail.lift`
  (layer a), and `incoming-address` is `area + immediate`. Vector opcodes 34..48 still print
  `ECG_REFUSED_OPCODE_<n>`, which does not compile, so a function that uses them fails loudly.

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

C is the first target of the contract in `docs/design/target-contract.md` (WG-6497): its construct table, the flags
below, the gcc pin, the reserved words and its agreement hook are data in `Codegen.C.spec`, and `Codegen.C.unit`
below is its printer, unchanged.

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
* **Tail-call cycles** (met, WG-6270, section 9). nyn emits `tailcc` + `musttail` for them, and
  GCC 13 has no guaranteed tail call. The C emitter merges each cycle into one C function with a
  dispatch switch. This covers the 54 functions that use opcodes 49/50. 128-bit division shims
  are not used by the valley.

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

### 7.7 Native backend after WG-6262 (numeric constructor records, local fields, native byte buffers)

Changes since 7.5: a constructor value is a native record (`NV.c0` .. `c4`, `cn`) with a numeric
tag and a numeric type id (an index into a per-program type table fixed at generation time, no
string, no field list); a `case` alternative of known arity is a pattern on the record that binds
its fields as locals (scrutinee types come from the kernel types of known functions, polymorphic
results instantiated from the argument types, constructors, alternative fields, `let`, `if` and
array primitives); byte buffers are a native `ByteArray` representation with native
`bytes*`/`strOfBytes` primitives (`Native.sound` covers them); embedded constants are decoded by
position, without a character list; the outcome's JSON string is quoted in one pass.

How the probe computes the rates (`noema-cemit-probe --native-entries input,emit,linear`; every
native run is inside the sandbox with an 8 GiB memory cap, a CPU limit and a wall limit):

* **in-process gross**: the monotonic clock around the program's evaluation inside the sandboxed
  process (`--time`; seven evaluations per process, seven processes: the best of 49, and the best
  first, cold, evaluation). Process creation, the sandbox, runtime start-up and module
  initialisation are outside it. Rate = 2,248 MIR instructions / that time.
* **in-process net**: gross minus the same measure for the input-only program (the embedded input
  is handled by both).
* **process wall clock**: the best of seven sandboxed runs of the full program minus the best of
  seven runs of the same executable with `--manifest` (start-up only). This includes the input
  decoding and the outcome encoding, and the host's scheduling noise: the numbers moved by
  tens of milliseconds between runs on a loaded machine.

Measured on the probe (30 functions, 2,248 MIR instructions; output byte-identical to the reference
machine and to compiled Lean, 202,412 bytes), full (render) entry, same probe and sandbox, on a
development PC that was loaded by other programs during both runs:

| | before (147b812) | after |
|---|---|---|
| in-process gross, warm (best of 49 evaluations) | 146.7 ms, 15,300 MIR inst/s | 48.4 ms, 46,500 MIR inst/s |
| in-process gross, cold (best first evaluation of a process) | 188.0 ms, 12,000 MIR inst/s | 74.6 ms, 30,100 MIR inst/s |
| input-only program, cold | 46.3 ms | 23.4 ms |
| in-process net (cold full minus cold input-only) | 141.7 ms, 15,900 MIR inst/s | 51.2 ms, 43,900 MIR inst/s |
| outcome encoding and printing | 16.7 ms | 1.2 ms |

The process wall clock minus the `--manifest` start-up gave 21,800 to 33,500 MIR inst/s after the
change, depending on host load, and is not a stable measure (the sandbox start-up alone ranged
from 250 to 440 ms between runs). The generated module for `emitC` has 709 of 719 `case`
alternatives with field locals; the 10 left are the parameters of local lambdas, whose type the
kernel types do not give to the generator.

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

## 9. Tail-call cycles and the whole-valley build (WG-6270)

Measured on the valley NMIR (WG-6233 build, `out/wg6233-valley-2/b/nemora_render.nmir`, 2,878
functions, 243,449 emitted instructions) with `plugins/nyn/scripts/nmir_tailcycles.py`, which
decodes the file by the rules of nyn's `docs/nmir.md` and reports the figures below.

### 9.1 What the valley uses

* **Vectors (34..48): not used.** No emitted instruction has one of these opcodes, so the
  refusal for them is never reached.
* **Tail calls (49): 111 sites in 54 functions.** Every site is followed, in its block, by a
  return of its result. Every callee is defined in the module.
* **Incoming address (50): 132 sites in the same 54 functions.** Immediates 0 to 480 (seven
  distinct values).
* **Tail-call graph: 24 components with a cycle.** One has 31 functions, and 23 are single
  functions that tail-call themselves. That is 54 functions in cycles.
  - No tail call leaves its component, and no tail call comes from outside a cycle.
  - The `tail_cycle` flag (bit 3) is set on exactly these 54 functions.
  - All members of a cycle return the same form.
* **Reserves.** The 31-function cycle declares a tail reserve of 5,744 aggregate bytes. The
  singletons declare 16 to 496 bytes. Every call signature at a call site into a member reserves
  no more than the callee declares. Every incoming-address user is a cycle member.

### 9.2 What `incoming-address` means (nyn's sources, read-only)

`modules/nyn-llvm/src/calls.rs` (the NMIR v1 pin, `wg-6233`) gives the meaning. A `tailcc` member
takes one extra pointer argument, the cycle's incoming-argument area. An ordinary call into a
member is given an area of the callee's reserve, allocated by the caller, and a `musttail` call
hands its own area on. The area holds the copies of by-value aggregates that a member passes on.
Its lifetime is the cycle's activation: the comment there says each area is dead once its call
returns. `incoming-address` with immediate `k` is `area + k`. A non-member function that uses it
gets a local stand-in, sized by the larger of the copies it stages and its reserve.

### 9.3 Mechanism

* **Target-neutral pass, `Codegen.Tail.lift`** (`codegen/Codegen/Tail.lean`, layer a). It
  recognises a tail-call site as a call whose value the block returns at once: `ret (call g a)`,
  `set x (call g a); ret (var x)` or `eval (call g a); retVoid`. A site counts only when the
  callee's result type is the caller's. The sites form a graph by link name. Each cyclic
  strongly connected component becomes one function `cyc<g>`:
  - parameters: a state `cyc_st : uint32`, then every member's parameters, renamed `m<k>_<name>`;
  - locals and labels: every member's, renamed the same way;
  - a stack object named in `shared` (here `area`) is declared once, at the largest member size,
    and not renamed, so all members address the same bytes;
  - the entry is a `switch` on `cyc_st` to each member's entry;
  - a site of member `k` calling member `k'` assigns the callee's parameters through temporaries,
    sets `cyc_st := k'` and jumps to the dispatch. No C frame is added.
  Each member stays as a wrapper with its original name, link name and signature. It calls the
  merged function with its own state and zeros for the other parameters. The merged function is
  declared before the group's first wrapper.
* **Lowering** (`plugins/nyn/NynPlugin/Lower.lean`). Opcode 49 is an ordinary call. Opcode 50 is
  `offset(area, imm)`. A function that uses opcode 50 declares `area` of its reserve (at least
  16 bytes, aligned 16). `Fn` carries the reserve as a new last field (`Mir.lean`,
  `CEmitProbe.toMir`). `emitC` lowers the whole module through `loweredModule`, which applies
  `Codegen.Tail.lift "cyc" ["area"]`.
* **Why the shared area is correct.** Within one activation of a cycle, the merged frame owns
  `area`, and every member's `area + k` refers to it. Results come back through the indirect
  result pointer or by value, never through the area, and nyn's callers do not read the area after
  their call returns. So the merged frame's area has the lifetime nyn's area has, and the cycle's
  copies stay live across its jumps.

Results on the valley: `lake exe noemacemitprobe --all` lowers all 2,878 functions with no refused
opcode (`refused instruction sites by opcode: []`). The pass produces 24 merged functions (`cyc0`
to `cyc23`) and 54 wrappers. It rewrites 111 sites into jumps (`grep -c "cyc_st = "` gives 111).
The output is 20,962,321 bytes of C.

### 9.4 gcc results

Pinned gcc 13.2 (`C:/ProgramData/mingw64/mingw64/bin/gcc.exe`), flags `-fwrapv
-fno-strict-aliasing -ffp-contract=off -std=gnu11`, and `-fno-math-errno` for the `-O2` builds.

| Run | Result |
|---|---|
| `-fsyntax-only` on the whole unit (native) | exit 0, no diagnostics, 7.0 s wall |
| `-O2 -c` through `tool.gcc-valley`, in the sandbox | exit 0, no diagnostics, no limit hit, 55.1 s wall, object 2,587,649 bytes |
| `-O2 -c` natively, same flags | 32.4 s wall, object 2,587,649 bytes |
| Peak memory of the native `-O2` run (gcc, cc1, as, ld, sampled every 100 ms) | 902 MB peak working set, 933 MB peak private |

The sandbox run's time covers staging the 21 MB input through the request and reading the object
back. The launcher does not report peak memory, so that figure is the native one, from the same
binary and flags. The tool object's limits are 8 GiB of memory, 900 s of CPU and 900 s of wall
over the whole process tree, 256 MiB of output, and a process limit of 4. They are set on the
tool object `tool.gcc-valley` (`plugins/nyn/CEmitProbe.lean`, `valleyTool`), not in the sandbox
default profile, which is unchanged. `lake exe noemacemitprobe --all --gcc-valley` reproduces the
sandbox run.

### 9.5 The `-fno-math-errno` decision

The whole-valley build adds `-fno-math-errno` to the documented set. The reasons:

* nyn lowers IEEE `squareRoot` to `llvm.sqrt` (`modules/nyn-llvm/src/ops.rs`), which sets no
  errno. With math-errno on, GCC emits `sqrtsd` followed by a test and a fallback `call sqrt`,
  taken when the result is NaN. With the flag, it emits `sqrtsd` alone.
* The results agree. Compiled both ways and run, `sqrt` gives the same bits for -1.0, for the
  quiet NaN 0xFFF8000000000000 and for -inf (fff8000000000000 in both builds), and for 2.0
  (3ff6a09e667f3bcd in both).

So the flag only removes the errno branch. `sqrt` stays one instruction on every path, and the
results match nyn's.

### 9.6 Stack-depth test

`codegen/examples/TailStack.lean` builds a `Codegen.Code` module with mutual tail recursion
(`ev`/`od`, 10^7 steps), a self tail call that swaps its arguments (`sw`), and a tail call from
outside the cycle (`wrap`). `codegen/examples/tail_stack_main.c` calls `wrap(10^7)` and
`sw(1, 2, 10^7 + 1)`. Reproduce with `lake env lean --run codegen/examples/TailStack.lean lift`
(or `plain`) and GCC with `-Wl,--stack,1048576`.

| Build | `-O0`, 1 MB stack | `-O2`, 1 MB stack |
|---|---|---|
| With `Tail.lift` | `wrap(10^7) = 1`, `sw(1,2,10^7+1) = 2`, exit 0 | same |
| Without the pass | crashes (exit 127, no output) | same output (GCC's sibling-call optimisation makes the calls jumps here) |
| Without the pass, `-O0`, 1 GB stack | same output, 0.58 s | not run |

The pass gives the constant stack for any optimisation level. Without it, `-O0` depends on the
stack size, and `-O2` happens to be correct here because GCC turns these particular calls into
jumps.

### 9.7 Limits and open points

* A non-cycle function that uses opcode 50 gets a stand-in sized by the reserve alone. nyn's
  stand-in also covers the copies of its incoming aggregates, which this lowering does not size.
  The valley has no such function.
* A tail-call site whose result the block does not return directly is not merged. All 111 valley
  sites are direct.
* The merged function takes every member's parameters, so a cycle with many parameters has a
  wide signature (the 31-function cycle has 63).
* Ingest (`NoemaShell.Ingest`) rejects wildcard catch-all patterns over `Decl` and `St`. The pass
  uses explicit constructor cases, and the probe's ingest and commit path accepts it (`lake exe
  noemacemitprobe --skip-ref --skip-native --only 1`).

## 10. Structured model extension and the TypeScript and Rust mapping (WG-6274)

### 10.1 What `Codegen.Code` gained

The model is still first order and explicitly typed. Every existing constructor keeps its meaning
and its C spelling, so the valley's C (`lake exe noemacemitprobe --all`) is byte-identical to the
output before the change (sha256 of `out/cemit/valley.c`:
afcbc3f5eba690e624e67add9f9f59d19ecd05f361909c62664a0d3d7d8af503).

* Types: `agg name`, a named aggregate declared once by `Decl.aggregate name fields` (fields in
  order, each a type) before any use; `fn params ret`, a function value. A function value is a
  code address, so it has the size of `ptr` and is stored, loaded and passed as one.
* Expressions: `funcRef f` (the address of a module function), `callInd fty f args` (a call of a
  function value at its signature `fty`), `mkAgg name fields` (an aggregate built from its fields
  in declaration order) and `field e name`. `load` and `store` at an aggregate type move the
  aggregate's bytes, so typed memory works for scalars and aggregates alike.
* Statements, structured: `ite c then else`, `sw ty e arms default` (each arm is a bit pattern at
  `ty` with its statements; the scrutinee is masked to the width first), and `loop label body`
  with `brk label` (leave) and `cont label` (next round). The printer names the two jump targets
  `label__brk` and `label__cont`, so loop labels must be unique within a function. Labelled
  blocks remain, and structured statements mix with them.
* Printer: `Codegen.C` spells these as `struct`s and compound literals, `((T (*)(P))(f))(args)`,
  `if` / `else`, a `switch` on `((uint64_t)(e)) & mask`, and `for (;;)` with `goto` to the two
  labels. A call through a value that is not a function type prints `ECG_REFUSED_CALLIND`, which
  does not compile, as refused opcodes already do.
* The tail-call pass (`Codegen.Tail`) renames labels and variables inside structured statements,
  and compares aggregate types by name. It recognises tail calls only at block ends, so a tail
  call inside `ite` or `sw` is not merged. That is a missed optimisation, not a wrong result.

### 10.2 How the other targets would print each construct

No printer is written for these targets. The table records the mapping the model was shaped for.

| Construct | C (built) | TypeScript (sketch) | Rust (sketch) |
|---|---|---|---|
| `ptr` and byte memory | `uint8_t *`, helper loads and stores | one `Uint8Array` heap per module; typed access by `DataView` at a byte offset | raw `*mut u8` with unaligned reads and writes, or indices into one `Vec<u8>` |
| `sint n` / `uint n` | `intN_t` / `uintN_t`; `-fwrapv` and casts wrap | `number` up to 32 bits; `bigint` with `BigInt.asIntN` / `asUintN` for 64 bits | `i8`..`i64`, `u8`..`u64` with `wrapping_*` operations |
| `float n` | `float` / `double` | `number` (binary32 rounded with `Math.fround`) | `f32` / `f64` |
| `agg name` and `Decl.aggregate` | `typedef struct` | an `interface` and a constructor function; a value is copied on assignment | `#[derive(Clone, Copy)] #[repr(C)] struct` |
| `mkAgg`, `field` | compound literal, `.name` | object literal, `.name` | struct literal, `.name` |
| `load` / `store` at an aggregate | `memcpy` of `sizeof` | one `DataView` access per field, at offsets the printer computes from the field types | `ptr::read_unaligned` / `write_unaligned` of the `repr(C)` struct |
| `fn ps r` value | code address (`uint8_t *`) | a function value, or a table index where a byte representation is needed | a plain `fn(P) -> R` pointer |
| `funcRef f` | `(uint8_t *)(f)` | the function itself, or its table index | `f as fn(P) -> R` |
| `callInd fty f args` | cast to `R (*)(P)` and call | `f(args)`; the signature in `fty` is not needed at run time | `f(args)` |
| `ite` | `if` / `else` | `if` / `else` | `if` / `else` |
| `sw` | `switch` on the masked value; `break` after each arm | `switch` on the masked number or bigint | `match` on the masked value |
| `loop`, `brk`, `cont` | `for (;;)` with `goto label__brk` / `label__cont` | `label: for (;;)` with `break label` / `continue label` | `'label: loop` with `break 'label` / `continue 'label` |
| labelled blocks with `goto` | labels and `goto` | a dispatch loop over the block index, as section 3.3 | the same dispatch loop: `loop { match bb { .. } }` |

TypeScript has no pointers into a byte heap, so `ptr` values and `funcRef` need the byte-heap or
table representation above, chosen once per module. An aggregate copied through `DataView` loses
its padding, which the model never reads. The masking rules of `sw` and of integer arithmetic are
part of the model, so each printer has to reproduce them, not choose its own.

## 11. The backend's memory, and the bootstrap fixpoint (WG-6274)

### 11.1 What a closure keeps alive

The lowering annotates every IR expression with the de Bruijn slots it reads (`Codegen.Backend.AE`,
`aNd`) and keeps no runtime environment list. The generated function of a lambda is `f<i>(arg, self)`;
the variables it uses are C locals, and a closure holds exactly the values its body reads, in one object
(`nrt_cloN`: function index, capture count, the code of the generic and of the direct entry, the
captured values). A `case` alternative reads the fields it uses with `nrt_fld`; the number of fields comes from the program's
types (`XExpr.cas` carries the arity of each alternative, `NoemaTests.CBackend.xOfProgram` computes it by
the typed traversal that mirrors `Check.infer`), and `nrt_arity` stops a run whose value has another
field count. The reference closure keeps the whole environment, so a closure that is part of a program's
result is compared by function index.

Global functions of one lambda are entered directly; a chain of `n` lambdas at the top of a global is one
C function `fd<f>(a0 .. a(n-1), self)` called with all its arguments (`nrt_apply<k>` does the same for a function value
whose arity is `k`, and falls back to one application at a time). Constructors store their fields inline.
Integers that fit 63 bits are immediates (the value shifted left once, the low bit set); booleans and
unit are shared objects outside the collected heap.

### 11.2 Collector footprint

Chunks were 1 MiB allocations aligned to 1 MiB; the Windows heap pads such a request to 2 MiB, so a
chunk cost twice what the collector counted and the valley died at the 8 GiB cap with 4 GB counted.
Chunks are found through the sorted table, so alignment is not needed. `NOEMA_RT_STATS=1` makes a
program report at exit its peak live bytes, peak footprint, deepest stack at a collection and
footprint at exit. The stack reservation is a link flag of the backend (`NoemaTests.CBackend.ldflags`,
1 GiB reserved, committed on demand); the whole valley's deepest stack at a collection was 1.4 MB.

### 11.3 Measurements (emitter compiled through the backend, input on standard input, sandbox 8 GiB)

Peak live bytes after a collection, footprint (the chunks and large blocks the collector held) and
wall time on a machine in use for other work. Before the change the live set was dominated by
environment cells (39.8M at the last collections of the valley run); after it, 800 cells at 500
functions, and the live set is the decoded input and the output being built.

| input | hex bytes | peak live | peak footprint | wall |
|---|---|---|---|---|
| 30 functions | 0.12 MB | 11 MB | 286 MB | 4 s |
| 100 | 0.89 MB | 92 MB | 385 MB | 10 s |
| 500 | 3.9 MB | 392 MB | 811 MB | 51 s |
| 1000 | 8.1 MB | 755 MB | 1.56 GB | 89 s |
| 2000 | 13.8 MB | 1.30 GB | 2.65 GB | 156 s |
| whole valley, 2878 | 22.9 MB | 2.22 GB | 4.49 GB (4.51 GB at exit) | 312 and 377 s (two runs) |

The valley's C is byte-identical to `out/cemit/valley.c`
(sha256 afcbc3f5eba690e624e67add9f9f59d19ecd05f361909c62664a0d3d7d8af503).

### 11.4 The fixpoint

`scripts/cstage.sh fixpoint DIR [VALLEY_HEX]` (`plugins/nyn/CStage.lean` produces stage 1). The two
programs are the MIR -> C emitter (`NynPlugin.emitC`) and the backend (`Codegen.Backend.emitC`), each
lowered to IR with its entry applied to the run-time input, which is the compact encoding of the
program's backend mirror. Stage 1: the ingested backend on the reference machine emits the C of both.
Stage 2: the backend's stage-1 C, built and run natively, emits the C of both. Stage 3: the backend's
stage-2 C emits them again. The C text is the same at every stage (sha256 of the emitter's:
868148195c6a6964055c10a382dd09f62a9ecd256f88b5ea4fe0cce2a42c02f6; of the backend's:
5db68956194444b68f144fac5ddbcf9b137c1ac484692903c1245584d929d022 as measured by the coordinator at all three stages under WG-6324, after the backend's lowering gained the batch prefix); with a valley input, the emitters
of stages 1 and 2 print the same C for it. Stage 1 takes about 10 s per program on the reference
machine; stage 2 takes about 1.7 s.

### 11.5 Where these run (WG-6285)

* The C is compiled by the pinned MinGW gcc tool object (`NoemaTests.PinnedGcc`): `tool.run` in the
  OS sandbox, with the backend's flags (`NoemaTests.CBackend.cflags`, `ldflags`). `noema-cstage build`
  is the stage driver's compile step; no host gcc is run by the C driver.
* `noema-cbackend-test` (`NoemaTests/CBackendTest.lean`, WG-6324) runs the agreement corpus
  (`NoemaTests/CBackendCorpus.lean`: the native differential cases and the corpus groups, 90 cases)
  against the reference machine. The backend emits one C text for all cases (`Codegen.Backend.emitBatch`:
  program `i` is `p<i>`, one prelude, the runtime built with `NRT_BATCH`, where an outcome ends the case
  by a long jump). The pinned gcc compiles it once, and the executable runs once in the sandbox per
  variant: the default collector threshold and `--gc-stress` (a 4 KiB threshold). Each case's outcome,
  console and exit code are compared with the reference and named on failure. The run is under an
  8 GiB cap.
* The bootstrap fixpoint is a coordinator check, not part of `scripts/test.sh` (WG-6324): stages 1 to 3
  with the emitter and backend hashes above, run as `scripts/cstage.sh fixpoint DIR`. Stage 1 alone takes
  about 10 s per program on the reference machine, so no smoke of it fits the 60 s budget.
* The whole-valley stage is a coordinator check too, run by hand with `scripts/cstage.sh valley-hex OUT`
  then `scripts/cstage.sh fixpoint DIR OUT`. `noema-cemit-probe --valley-hex` decodes the valley's NMIR
  (`--nmir FILE`, default the wg-6233 build output), adapts every function to `NynPlugin.Fn` as
  `--valley-values` does, and writes the hex of that value object's compact encoding, one line. The
  whole-valley run takes about 6 minutes and 4.5 GB.

## 12. The pipeline as Noema definitions (WG-6234)

`noema-nyn-build` (`plugins/nyn/NynBuild.lean`) builds a nyn program's executable from its NMIR. What is
a Noema definition, and what the shell does:

| Step | Where it lives | What decides |
|---|---|---|
| NMIR as data | value object `nmir.<name>` of type `lean.NynPlugin.NV.Module` (`NynPlugin/NmirValue.lean`), the NMIR v2 module field for field, arrays as lists, `i128` as a `Nat` | the file |
| NMIR to `NynPlugin.Fn` (the adapter) | `NynPlugin.Adapt` (`fnOf`, `adaptModule`): register representation, signature and result parsing through the module's own vocabulary tables, block slicing, immediate sign | Noema definition, committed as `lean.NynPlugin.Adapt.*` |
| Lowering, tail-cycle merge, C printer | `NynPlugin.Lower`, `Codegen.Tail`, `Codegen.C`, `Codegen.Text` | Noema definitions |
| Entry | `lean.NynPlugin.emitSlice : EmitJob -> str`, bytes `[offset, offset+length)` of the C | Noema definition |
| Import of the NMIR file | `NynPlugin.Import` (pure) re-shapes the decoded file into the value; the decode is `NynPlugin.NMIR.decode` | shell side, a re-shaping only: it looks nothing up and chooses nothing |
| Commit, run, tools | `txn.commit` (383 objects: 380 ingested emitter objects, the value object, two tool objects), `compile.native`, `Sandbox.launch` of the built entry, `tool.run` | the shell writes blobs, sends requests and runs objects |

The fields of NMIR that the emitter does not read are not carried: the debug section (spans, inline sites,
variable tables), the source-file table, the optimisation contract, per-function target descriptions, blobs,
kernels and the external-symbol list. The aux-code meanings and operand-slot roles stay in `NynPlugin.Lower`,
taken from nyn's MIR definitions at the NMIR v1 pin, as before.

**Run.** The sandbox caps a run's standard output at 16 MiB and the valley's C is 20,962,321 bytes, so the entry
returns a byte range and the shell asks four times (6 MiB each; the whole emitter runs each time, 12 to 15 s
natively) and concatenates. The value object is 13,360,517 bytes encoded (9,024,814 nodes); the commit request is
27 MB of JSON. The C is byte-identical to the compiled-Lean output of `noema-cemit-probe --all`
(sha256 `afcbc3f5eba690e624e67add9f9f59d19ecd05f361909c62664a0d3d7d8af503`). It holds all 2,878 functions, no
`ECG_REFUSED` identifier, 24 merged tail-cycle functions `cyc0`..`cyc23` and 111 tail-call sites rewritten into
jumps (the mechanism of section 9: constant stack, no C frame per tail call).

## 13. The pinned compile and link

Tool objects (`tool.mingw-gcc-compile`, `tool.mingw-gcc-link`), both the MinGW-w64 `gcc.exe` 13.2.0 pinned by
SHA-256 (`b72bc0885782d829474e411596d69d6e863d4f57b2db806afdba51178f92cfec`) with `cc1`, `collect2`, `as`, `ld`
and `libwinpthread` pinned as children, run in the AppContainer through `tool.run` (authority `host.tool.run`,
scope the tool object), limits 8 GiB, 900 s CPU, 900 s wall, 4 processes. The headers and libraries are copied
into a user-owned read root first.

| Flag | Why |
|---|---|
| `-O2` | the optimisation level of nyn's own build of the same program (`-O2` in its build manifest) |
| `-fwrapv` | nyn integer arithmetic wraps. The emitted C does arithmetic on unsigned types, but 8- and 16-bit operands are promoted to `int`, where a multiply can overflow; `-fwrapv` makes that defined |
| `-fno-strict-aliasing` | memory is untyped bytes: the same address is read as different types. Loads and stores also go through `memcpy`, and the flag is the second guard |
| `-ffp-contract=off` | without it GCC may fuse `a*b+c` into an FMA, which rounds differently from nyn's separate multiply and add |
| `-fno-math-errno` | nyn lowers IEEE `sqrt` to `llvm.sqrt`, which sets no errno; the flag removes GCC's errno branch and fallback call. The results are bit-identical (section 9.5, WG-6270) |
| `-std=gnu11` | the emitted C uses `__asm__` labels and `__builtin_*` |
| no `-ffast-math`, no `-O3`, no `-march` | fast-math changes float results; no CPU-specific code, so the executable runs where nyn's does |
| `-fno-use-linker-plugin`, `-nostdinc` with `-isystem` | gcc loads no LTO plugin and reads only the headers copied into the read root |
| link: `-Wl,--no-insert-timestamp` | nyn's linker arguments for the target, from the NMIR target description (program `gcc`) |
| link: `-lkernel32 -lgdi32` | the program's `link_system_library` calls (`tools/nemora_render/build.nyn`); the runtime and effects objects need nothing else (a link with these two libraries succeeds) |

**Traps and checks.** They are emitted explicitly by the lowering, from nyn's MIR semantics, not left to C:
a `runtime-check` is `if (cond) { nyn_trap(check, site, subject, bound); __builtin_unreachable(); }`
with the operand counts and comparison rules of section 4.2; a `trap` terminator is the same call with no
site; shift amounts are masked to the width (the guard precedes every unproven shift, see `ShiftCheck`);
float-to-integer conversions saturate with NaN to 0 (`ecg_sat_*`).

**Inputs of the link**, pinned by SHA-256 in the provenance record: the compiled object, nyn's
`nyn_runtime-release.o` (`d5a71aea0e6dde9bef66543bf02442ef6451dadc947c2ffece34ab95df298c22`) and
`nyn_effects-release.o` (`a20f3d9c6b74e91a37ca30f9e4dfda64e3caeacb50ee70fc0ef6949efd13bcd6`) from the
golden-1 build (`nyn-consolidate`, `eba54214b`): the trusted runtime and executors of owner decision D3.
`nyn_trace_registry` (a weak symbol only used for function names in a host trace) stays unresolved; the
replay of section 13 ran without it. The NMIR's direct libm calls (`acosf`, `powf`, ...) resolve to MinGW's
libm in the link, where nyn routes some through `nyn_crt_*`; the replay does not exercise them.

**Provenance.** `<exe>.provenance.json` (`builtBy: "noema"`, `exeSha256`, `artifact`, the committed revision's
snapshot hash, the NMIR file and value-object hashes, the C hash and the compile and link records with the
argument vectors, the pinned tool trees and the input hashes). It is the record `render.poses` checks
(`noemaBuiltGate`); it is a claim checked against the repository's list, not a signature.

## 14. Input-side trace replay and the command gate

`noema-nyn-replay` (`plugins/nyn/NynReplay.lean`), for golden-1's trace (`golden1/trace`: 760,868 command lists,
1,111,613 commands, 760,867 steps):

1. `NynPlugin.HostTrace` parses `steps.bin`. The harness writes the **input projection**: the ARGS, EVENTS and
   END records and only the blobs the events name (237,059 of them, 103 MB of records). It holds no command and
   no command payload.
2. The executable runs in the sandbox with that directory granted read-only, no execute (`NYN_HOST_REPLAY`), an
   empty directory granted read/write (`NYN_HOST_TRACE`), the recorded arguments, 8 GiB, no GPU, no device. The
   full trace is never granted, copied or named. nyn's own runtime reads the events, performs no command, and
   records the commands its program returns.
3. The harness reads that output trace and compares, per step, every command by family, kind, identity, payload
   length, payload SHA-256 and blocks, checks that it was fed the recorded events and that the run ended as
   recorded, and computes the command count and the stream hash (`NoemaShell.Replay.streamText`) itself from
   both traces.
4. Every emitted command goes through `Noema.Gate.filter` with `NynPlugin.CommandGate.valleyPolicy`.

This is not the stdin line protocol of `NoemaShell.Replay`: nyn executables speak nyn's trace-directory protocol.
The definition of WG-6271 is kept (responses in, the exe's own commands compared, trace outside the grants,
count and hash from the harness). **Gate placement:** the gate runs in the harness, over the stream the exe
emitted; neither the Lean filter nor its C mirror is compiled into the executable, whose host loop performs its
commands as nyn's trusted executors do. Evidence class: the filter is *proven* (`filter_eq_allow_iff`,
`default_deny`, `filter_mono`); the policy and the entry-to-command conversion are plugin code, *tested*; the
gate sees (family, kind, payload length, block count), not payload contents, so it does not scope file paths.

## 15. Tail calls and the stack (WG-6454)

**The guarantee.** A call in tail position of a function does not grow the C stack, for any callee,
in every build variant (`-O0`, `-O2`, the collector's stress run): the generated code does not rely
on the C compiler to turn a call into a jump (the pinned gcc 13.2 has no `musttail`). Tail position is the
result of the function, through `let`, `if` and `case` alternatives.

| Tail call | Compiled to |
|---|---|
| a known global applied to exactly its arity, itself | the parameters are assigned and the body loops (`for (;;) { ... L__cont: ; }`, `St.cont`) |
| a known global applied to exactly its arity, in a cycle of such calls | the globals of the cycle are one C function `sc<n>(w, a0 .. a(m-1), self)`: `w` is the member being run, a call among members assigns the parameters and `w` and jumps; each member's own entry (`fd<f>`, `f<i>`) calls `sc<n>` with its position |
| a known global applied to exactly its arity, not on a cycle | an ordinary C tail call; the chain is as long as the acyclic call graph is deep |
| anything else (a function value, an under- or over-applied global) | a pending call: `nrt_tail<k>(f, args)` stores the callee and arguments and returns the sentinel `NRT_TC` |

The cycles are the strongly connected components of the graph whose edges are exactly the saturated
known tail calls between globals (`Codegen.Backend.tailCs`, `reachDfs`, `buildSids`). A pending call is
run by whoever wants the value: every generated call whose result is used, `nrt_apply<k>`'s intermediate
results and the runtime's own calls of closures (array folds and maps, `nrt_lib_apply`) wrap the result in
`nrt_res`, which, while the result is the sentinel, runs the stored call again. Constants and the entry are
evaluated in value mode, so they never return the sentinel. The trampoline is therefore used only where
the callee is unknown; every cycle that goes through an unknown callee contains such a tail call.

**Stack exhaustion.** A function that can recurse starts with `nrt_stack_check()`: its frame against
`nrt_stack_limit`, the main thread's stack reserve (read from the image header) less a margin. Running
out is the outcome `{"outcome":"exhausted"}`, exit code 14, the reference machine's resource outcome, not
a crash. The batch test sets the limit to one megabyte.

**Corpus** (`NoemaTests.CBackendCorpus.tailCases`): a self tail call, even/odd, and a loop through a function
value, each 10,000,000 deep, agreeing with the reference machine, run with the default collector and with
`--gc-stress`; the reference runs of the corpus go side by side. The same programs were also compiled
with `-O0` and agree.
