# Proposal: bulk byte operations for the kernel (WG-6448)

Status: proposal to the owner. Nothing in this document is implemented. Every kernel addition is proposed to the
owner first (BRIEF, VISION "Core primitives cover what languages have").

## 1. What exists, and what the hot code uses instead

The kernel already has byte buffers (`bytes`, WG-6259/6260): `bytesMake len fill`, `bytesLen`, `bytesGet k buf off`,
`bytesSet k buf off v`, `bytesSlice buf off len`, `bytesConcat a b`. `k` is a `MemScalar` (u8, u16, u32, u64,
u128, signed widths, f32, f64), reads and writes are little endian, out-of-range access is a structured failure.
The C runtime implements them (`nrt_p_bytes*`, a buffer is a version of one block with rerooting).

The Nyn executor model (`plugins/nyn/NynPlugin/FxDev*.lean`, `FxGpu*.lean`) does not use them. Its payloads are
`Array Nat`: one boxed natural number per byte. The ingest translation (`Noema/Ingest/IR.lean`) maps only
`Bytes.zeros`, `Bytes.len` and `Bytes.set` to byte prims, so the model has no way to say "read eight bytes as a u64"
or "append this range" except by loops over elements. The loops are:

| Model function | Source | What it does | Shape |
|---|---|---|---|
| `le b off n` (`leAcc`) | `FxGpuWire.lean` | little-endian integer of `n` bytes | `n` array reads, `n` multiplications and additions |
| `pushLe acc x k` | `FxDevData.lean` | integer to `k` little-endian bytes | `k` pushes, `k` divisions, `k` modulos |
| `appendArr acc b i n` | `FxDevData.lean` | append `n` bytes of `b` from `i` | `n` pushes, one array version per byte |
| `sameBytes`, `arrEq` | `FxDevSpv.lean` | range equality | a loop of `n` reads and compares |

## 2. Measured evidence (stub machine, golden-1 trace, `scripts/devtime.sh`, `scripts/devprofile.py`)

Samples are taken by the replay tool (`--profile-kind=K`); a runtime function (allocator, array access) is charged
to the generated function that called it. Percentages are of the samples of one command kind, after the loop and
closure work of this task (section 5).

| Command kind | Function | Share of the kind's samples |
|---|---|---|
| 28 (record execution, 21 commands) | `appendArr` with the runtime below it | about 14% |
| 28 | `leAcc` with the runtime below it | about 12% |
| 28 | `bglEqLoop` and `entryEq` with the runtime below them | about 15% |
| 27 (writes, 10,885 commands) | `pushLe` with the runtime below it | about 13% |
| 27 | `le` (before the loop rewrite) | about 11% |
| 37 (definitions, 3 commands) | `bindKeys`, `strGo`, `jsWs`, `cutGo`, `scanGo`: byte-wise JSON and SPIR-V scans | about 30% together |

Allocation behind them (kind 28, 21 commands): 660,000 array headers, 167,000 array buffers. Every `acc.push`
makes a new array version because the runtime cannot know that the previous version is dead.

## 3. The proposed primitives (two, plus the existing reads)

Both are total functions on immutable byte buffers with the failure behaviour of the existing byte prims.

1. `bytesAppendRange dst src off len : bytes` is `bytesConcat dst (bytesSlice src off len)` as one primitive.
   - Type: `[bytes, bytes, int, int] -> bytes`.
   - Semantics: `dst ++ src[off, off+len)`. A negative `off` or `len`, or `off + len > size src`, is the structured
     failure `bytes: out of bounds` of `bytesSlice`.
   - Safety: the result length is `size dst + len`; neither operand is modified; the evaluator needs no new
     authority. It is definable from `bytesConcat` and `bytesSlice` (a derived primitive; the theorem is
     `bytesAppendRange_spec` against that composition).
   - Gain: one buffer copy instead of `len` array versions and `len` boxed reads. It removes the `appendArr` row of
     the table (about 14% of kind 28).

2. Little-endian integer reads need no addition. The model reads widths 1, 2, 4 and 8 only (`le b off n` is called
   with those four widths: 1, 4, 49 and 29 call sites for 1, 2, 4 and 8 bytes), and `bytesGet` of u8, u16,
   u32 and u64 is exactly that read. The gain is in the representation (section 4), not in a new primitive: the
   `leAcc` row (about 12% of kind 28, 11% of kind 27) becomes one `bytesGet`.

3. `bytesEqRange a ao b bo n : bool` compares `a[ao, ao+n)` with `b[bo, bo+n)`.
   - Type: `[bytes, int, bytes, int, int] -> bool`.
   - Semantics: `bytesSlice a ao n = bytesSlice b bo n`. The failures are those of `bytesSlice` for either range.
   - Safety: pure. There is no byte-buffer equality in the kernel today, so a model compares byte by byte.
   - Gain: the `sameBytes` and `arrEq` calls of the manifest and key matching (part of the 30% of kind 37).

Neither needs a new kind of runtime value: they use the existing `bytes` object, whose cost per
operation is one allocation, not one per byte.

## 4. What the proposal also needs (not kernel additions)

The primitives help only if the model's payloads are `bytes`, not `Array Nat`:

- The ingest maps Lean `ByteArray` operations (`get!`, `size`, `extract`, `append`, `push`) to the byte prims
  (today only `Bytes.zeros`, `Bytes.len`, `Bytes.set`).
- The executor models change their payload type (`FxDev*`, `FxGpu*`: the Run state, the Cur cursor, `wordsReply`,
  `emit`, `Tables`) and the device glue passes buffers instead of element arrays.
- `devcalls` (0 differing calls over the full trace) and golden-1 remain the evidence that the meaning is unchanged.

## 5. The alternative without the primitives: how close the loop rewrites get

Done in this task, no kernel change (`plugins/nyn/NynPlugin/FxGpuWire.lean`, `Codegen/Backend`,
`codegen/runtime/noema_rt.c`, `NoemaTests/CBackend.lean`):

- `le` is now a tail loop with an accumulator (`leAcc`), compiled to a native loop.
- The array loops built by the ingest translation of `Array.ofList` and `toList` were local curried closures that
  allocated one closure per element and returned to a trampoline. Closed local functions are now lifted to globals
  (`liftClosed`), so they get fused direct entries and self tail calls become loops.
- Division and modulo by a positive immediate are inline.
- 63-bit immediate integers, 128-bit slow path, literals made once, array rerooting, inline primitives.

Measured minimum over seven runs, stub machine (`scripts/devmin.sh`), commands per kind as in the table above:

| Kind | Before this step | After this step |
|---|---|---|
| 27 | 0.14 to 0.16 s | 0.08 s |
| 28 | 0.09 to 0.10 s | 0.09 s |
| 37 | 0.5 to 0.8 s | 0.33 s |
| 38 | 0.08 to 0.11 s | 0.10 s |

What remains with loops only: kind 28 is unchanged because its cost is array versions (`appendArr`, `emit`) and the
record comparisons; no loop shape removes a version per push. The primitives above, or a uniqueness analysis that
lets a push reuse a dead version (step 3 of the plan), are the two routes to remove it. The primitives are the
smaller change in the runtime and the larger one in the models (section 4); the analysis changes no model and needs
reference counts or a flow analysis in the lowering, and reaches only arrays that stay unshared.

## 6. Decision asked of the owner

- Add `bytesAppendRange` and `bytesEqRange` to the kernel (types and semantics as in section 3), with
  their specification theorems, or
- decline them and keep the byte-wise models, closing the remaining gap by the ownership analysis only.
