# The Rust target (WG-6501)

`Codegen.Rust` prints the code model (`Codegen.Code`) as safe Rust and conforms to the target contract
(`target-contract.md`). This note records what it prints, what it refuses, how it is compiled and how it is
checked. The mapping notes of `target-contract.md` section 7 are the design it follows.

## Constructs

The code model gained three families of value constructs (the decision of WG-6501, option (a) of the contract's
section 7): sums (`ty.sum`, `ex.mkSum`, `st.cases`, `decl.sum`), arrays (`ty.array`, `ex.mkArr`, `ex.arrLen`,
`ex.arrGet`, `ex.arrSet`, `ex.arrPush`) and, already present, records (`agg`). C does not list the new ids, so it
refuses them as `unlisted`; its output did not change (the valley's `valley.c` is byte-identical).

| construct | Rust |
|---|---|
| `ty.sint/uint 8..128`, `ty.float 32/64`, `ty.bool` | `i8..i128`, `u8..u128`, `f32`, `f64` (native) |
| `ex.bin add/sub/mul/shl/shr` | `wrapping_add/sub/mul/shl/shr` (shim; the model wraps, the shift amount is taken as `u32`) |
| `ex.bin div/rem` | `/` and `%`: Rust traps on zero and on `MIN / -1`, the model excludes both |
| `ex.conv`, `ex.sat` | `as` (truncating, extending, saturating float to int with NaN to 0) |
| `ex.bitcast` | `to_bits` / `from_bits`; two different widths are refused as `model.bitcast.width` (C too) |
| `ex.cmp ord/uno` | self-equality of each operand, evaluated once |
| records | `#[derive(Clone)] pub struct` |
| sums | `pub enum` behind an `Arc` (recursion needs no `Box`; a clone is a count) |
| arrays | `Arc<Vec<T>>`, updated in place when the array is the only reference (`Arc::make_mut`) |
| `st.cases` | `match` on the enum, binders bound from the fields |
| labelled blocks (`goto`, `branch`, `switch`) | `'__nm_d: loop { match __nm_bb { .. } }`; a single block with no jump prints straight |
| `st.loop`, `st.ite`, `st.sw` | `'l_<label>: loop`, `if`, `match` |
| `trap`, `unreachable`, array index out of range | a panic with exit code 101 |
| `ty.ptr`, `ex.load/offset/addr`, `st.store/copyBytes/zeroBytes`, `decl.data/externFunc/externData`, `host.*`, `prim.*` | refused by name: safe Rust has no byte-addressed memory, foreign code or host effect without an adapter |

Keywords print as raw identifiers (`r#match`). `self`, `Self`, `super`, `crate`, `_`, `main`, `std`, `core`,
`alloc`, the prelude and primitive type names are refused (`name.reserved`); the printer's own `__nm_` prefix is
refused (`name.printer-prefix`). The printed unit starts with `#![forbid(unsafe_code)]`.

## Toolchain

`rustc` 1.96.0 (ac68faa20 2026-05-25), host and target `x86_64-pc-windows-gnu`, pinned as a toolchain tree
(`codegen/toolchains/rustc-1.96.0-x86_64-pc-windows-gnu.tree.json`, 108 files, 506,549,337 bytes, key
`e884d42c6a0cdf8d14b255a9d773fa1d350653a4fedf87087a1fc54b38fef421`): rustc and its DLLs, the standard library of
the target with its start files and import libraries, and GNU `ld.exe` (the binutils of the mingw-w64 13.2.0 the C
target pins). It runs in the AppContainer with no network, in place in the staged tree, with 8 GiB and a wall
limit. The linker is GNU `ld`, not `rust-lld`: `rust-lld.exe` stops at startup inside the AppContainer with
"Permission denied" (also with no arguments), `ld.exe` links. No MSVC, no gcc driver and no host rustc is used.

Flags: required `--edition=2021` and `-Cpanic=unwind`; forbidden `-Cpanic=abort`, fast-math and fused-multiply
flags, `-Zunstable-options`, `-Ctarget-cpu=native`, `-Cno-prepopulate-passes`. Release is `-Copt-level=2
-Coverflow-checks=off`, debug `-Copt-level=0 -Coverflow-checks=on -Cdebug-assertions=on`; both use one codegen
unit, no debug information and the pinned target.

## Agreement

`NoemaTests.RustCorpus` is a code-model corpus: integer sweeps for every width, signedness and operation over a
pool of 51 operand patterns (wrapping, shifts, division, comparisons, conversions, saturation), float sweeps
(f32 and f64, ordered and unordered comparisons, conversions, bit casts, literals), control flow (blocks,
switches, nested labelled loops), recursion and function values, records, sums (lists, trees, options,
a zero sum), arrays (copy on write, nested). The operands arrive on standard input as hexadecimal words, so
`rustc` cannot fold them. The expected output is computed in Lean from independent arithmetic (`Int`, `Float`,
`Float32`), not from a model interpreter. Three trap modules (index out of range, `trap`, `unreachable`) expect
exit 101 and no output. `noema-rust-target-test --run` compiles each in the release and debug steps and compares.

Known limits: there is no Noema IR to code-model lowering for Rust yet, so the reference machine and the C
backend corpus are not run through this printer; the reference here is the arithmetic of the corpus.
