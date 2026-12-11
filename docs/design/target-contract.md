# Design note: the target contract (WG-6497, under WG-6288)

Status: built for the code model and C. `codegen/Codegen/Target.lean` is the contract, `Codegen.C.target`
(`codegen/Codegen/C.lean`) is the first conforming target, `NoemaTests/TargetTest.lean` (`noema-target-test`)
checks it. The Rust, WGSL and SPIR-V parts of this note are mapping notes for WG-6291, WG-6580 and the existing
SPIR-V emitter; nothing of them is built.

## 1. What the contract is, and where it lives

`docs/design/c-emitter.md` section 1 splits emission into layers: (a) target-neutral code generation
(`Codegen.Code`, `Codegen.Text`), (b) target printers, (c) source adapters. The contract is layer (a): it
sits in the `Codegen` library beside the model, knows no output language, and is imported by every printer.
It is not in `Noema/Core` (the kernel is untouched) and `Noema` does not import it; the shell imports it
through the audit roots and the tests.

A **target** is two parts, kept apart so the first is plain data (it can be committed to the store, hashed,
and printed in a report) and only the second is a function:

| Part | Type | What it holds |
|---|---|---|
| spec | `TargetSpec` | id and version; the table of supported constructs; reserved identifiers; toolchain pins and build steps; required and forbidden flags; the agreement hook; the trusted foreign runtime; the representation choices a lowering reads (`shapes`) |
| scan | `M → List Use` | for a program `M`, each place with the construct ids it uses and the names it introduces. `moduleUses` is the scan of the code model |
| printer | `M → Text` | the output text |

`Target M` bundles them over a program model `M`. Every printer of `Codegen.Code` is a `Target Module`; a target
that prints from another model (a SPIR-V module, kernel definitions) is a `Target` over that model with its own
scan. The contract never mentions a model's constructors, only ids and places.

`Target.emit` is the one entry point:

1. `check`: scan the program, then refuse every construct the table does not support, every reserved name,
   every ill-formed use, and every producer refusal marker. Each is a `Refusal` carrying the target, the
   construct id, the place (`func <name>`, `extern <name>`, ...) and the reason.
2. If there is no refusal, print. Otherwise nothing is printed: `Emission.refused rs`.

Proved (`manifest/theorems.d/WG-6497.json`): an `ok` emission is the printer's text and had no refusal; a
`refused` emission carries exactly the check's non-empty list; `emit` is total. A target cannot approximate:
the only way to text is an empty refusal list.

## 2. Constructs, the table, named refusals

**Ids.** A construct has a dotted id. The code model's are produced by the scan: `ty.sint.<bits>`,
`ty.uint.<bits>`, `ty.float.<bits>`, `ty.ptr`, `ty.void`, `ty.agg`, `ty.fn`; `ex.var`, `ex.int`, `ex.bin.<op>`,
`ex.cmp.<op>`, `ex.conv`, `ex.bitcast`, `ex.callInd`, ...; `st.set`, `st.loop`, `st.sw`, `st.goto`, ...;
`decl.func`, `decl.aggregate`, ... (`Target.allModelIds` lists them all). Lowerings that read other forms use
other namespaces in the same table: `prim.<name>` (Noema IR primitives) and `host.<operation>` (effects).
Widths are part of the id, so a target without a 128-bit integer refuses `ty.sint.128` by name.

**Table.** `supports : List (pattern × Support)`; a pattern is an id or a prefix ending in `.*`; the first
match wins. `Support` is `native` (printed as the target's own construct), `shim name` (printed through a named
helper of the target's prelude or runtime, which agreement then tests), or `refused reason`. An id no entry
matches is refused as `unlisted`: **a construct added to the model later is refused by every target until that
target's table lists it.** This is the extension rule for the whole contract: new constructs, targets and
lowerings change data and one scan arm, never `Target`.

**Refusals that do not depend on the table** (they refuse under every target):

| Id | Cause |
|---|---|
| `model.callInd.signature` | `callInd` at a type that is not a function type |
| `lowering.refused.<marker>` | the producer wrote a refusal marker (`ECG_REFUSED...`) where it declined to lower something (the nyn lowering does this for opcodes it does not lower) |
| `name.reserved` | a function, parameter, local, label, stack object or aggregate name is in the target's `reserved` list |

**Refusals a lowering raises** use the same table. The Noema IR to code-model lowering consults
`spec.supports? "prim.<name>"` and `spec.refusedIds "host."` before it emits anything for a primitive or host
operation (`NoemaTests.CBackend`), so "the backend does not decide this" is a table entry with a reason and not a
second list in the shell.

## 3. The toolchain as a hash-pinned tool object

A target names its toolchain as `ToolPin`s and the `Step`s that run them.

* `ToolPin { object, tier, files }`: the id of a tool object in the store, where it runs (`Tier`:
  `appContainer`, `tree manifestKey`, `container image digest`, mirroring `Noema.ToolTier` and `ToolTree`), and
  the SHA-256 of every file the pin covers, the binary first. Pins are data in the spec, so a changed compiler
  changes the spec's identity text and the build key.
* `Step { name, object, flags, consumes, produces }`: one pinned tool run over an artifact kind (`source`,
  `executable`, `module`, ...) to another.
* `requiredFlags` and `forbiddenFlags`: flags the printed meaning depends on, and flags that would change it.
  `flagProblems` and `stepProblems` name a missing required flag (`flag.missing:-fwrapv`) or a forbidden one
  (`flag.forbidden:-ffast-math`).
* `pinMismatches pin found`: the shell hashes the installed files and gets `object/file: expected H, found G`
  for every file that differs. Nothing is trusted until it is empty. `NoemaTests.PinnedGcc.driverSnapshot`
  refuses to build a tool object from an installation that does not match the pin.

The tier is chosen by how the toolchain finds its own files, as `docs/SECURITY.md` ("Isolated toolchain tier",
"Toolchain trees") says: a toolchain that is one binary and a few pinned children stays `appContainer` (C's
gcc); a toolchain that finds files relative to its executable (an SDK, `rustc` with its sysroot and
`cargo`) is a `tree`, whose pin is the manifest key (SHA-256 of the manifest's canonical text) and whose tool
object carries the `ToolTree` of WG-6575; one that cannot start in the AppContainer is a `container` image
pinned by digest (WG-6291's acceptance names the container tier for rustc). The contract has no case for any
of them beyond the tier tag.

**Build key.** `Target.buildKeyInput t m` is the text the shell hashes: `TargetSpec.identity` (id, version,
the table, reserved words, tools with their file hashes, steps with flags, required and forbidden flags,
shapes, trusted base), a separator, and the printed text. Names are inside the printed text, so renaming a
binder or field changes the key (WG-6688 section 5.4, item 3: the `#names` notes are part of the build hash).

## 4. The agreement hook

`AgreementHook { reference, corpus, observables, projections, variants, memoryBytes, wallMs }` is what a harness
needs from a target (the shared harness and corpus are WG-6498's):

* `reference`: what the target is compared with (`reference-machine`);
* `corpus`: which corpus group it runs;
* `observables`: the compared fields of an `Observation` (`outcome`, `console`, `exit`); `disagreements` names
  the fields that differ;
* `projections`: named normalisations applied to both sides first (C erases closure environments:
  `closure-env-erased`);
* `variants`: builds or runs of one output, each with extra run arguments (C: `default` and `gc-stress`);
* `memoryBytes`, `wallMs`: the limits of every run (8 GiB and 240 s; the sandbox enforces them).

`NoemaTests/CBackendTest.lean` reads the variants and the limits from `Codegen.C.spec.agreement` instead of
holding them itself.

## 5. C conforms

What moved into `Codegen.C.spec` (all of it data in `codegen/Codegen/C.lean`): the table (integer widths 8 to 64,
binary32 and binary64, shims `ecg_ord`, `ecg_bc_*`, `ecg_sat_*`, `ecg_ld_*`, `ecg_st_*`, `ecg_off`, the host
operations the backend declines, the 70 primitives `primCode` accepts); the reserved words; the compile flags
(`flags`, `flagsWith`) that `NoemaTests.CBackend`, `CEmitProbe` and `NynBuild` each used to spell out; the gcc
pin (the six installed files `PinnedGcc` already pinned, now with their hashes in the spec); the agreement hook;
the trusted base (the C runtime files, the MinGW library and the Windows system libraries). `Codegen.C.unit`, the
printer, is unchanged.

What the contract does not contain: no C identifier, no flag, no tool name, no `__asm__`, no `ecg_` (a grep of
`Target.lean` finds only the marker prefix `ECG_REFUSED`, a codegen-wide convention of the producers and not C's).

What is deliberately not done: the existing callers of `C.unit` (`Backend.Lower.emitC`, `NynPlugin.emitC`) still
print directly and are committed to the store as they were; moving them behind `emit` would change the ingested
definitions and is not needed for conformance (the valley check below goes through the same scan). gcc stays on
pinned children and is not moved to a toolchain tree.

Evidence, all under `out/wg6497-*` (the runs are reproducible with the commands in the WG-6497 report):

* `noema-target-test`: the C text of nine fixture modules has the SHA-256 recorded from the printer before the
  contract existed (the fixture covers every construct of the model; the digests were taken from the master
  build); the fixture uses every id of `allModelIds` and none is unlisted for C; 128-bit integer, 16-bit float,
  call through a non-function type, a producer marker and a reserved name are each refused by construct id and
  place; the primitive table equals `primCode`'s (read from its source); the flag sets in use satisfy the
  contract; the installed MinGW files hash as pinned.
* the whole valley (`noema-cemit-probe --all`, 2,878 functions): `out/cemit/valley.c` has the SHA-256 recorded in
  `c-emitter.md` 10.1 before and after, and the contract's check over the whole module reports no refusal.
* `noema-target-test --run`: two programs printed through `Codegen.C.emit`, compiled by the pinned gcc tool
  object in the sandbox, run in the sandbox under the hook's limits (8 GiB, 240 s); their exit codes (21 and 292)
  agree with values computed independently here.

## 6. What a new target adds (and what it must not need)

1. A `TargetSpec` value: table, reserved words, tool pins and steps, flags, hook, trusted base, shapes.
2. A printer `M → Text`, and a scan `M → List Use` (for the code model, `moduleUses`).
3. Its lowering's refusals as table entries (`prim.*`, `host.*`), consulted before the lowering emits.
4. Agreement against the reference machine through the shared harness (WG-6498).
5. Every foreign runtime it relies on in `trusted`, and in `docs/SECURITY.md` ("Trusted base").

If a target needs a change to `Target.lean`, the contract is wrong for it: report that as a design flaw, not a
workaround.

## 7. Rust (WG-6291): mapping notes

WG-6501 built the Rust target from these notes: what it prints, refuses and how it is checked is in
`rust-target.md`. Sums and arrays (option (a) below) are now constructs of the code model.

The code model's mapping to Rust is `c-emitter.md` 10.2; this section is what the *contract* asks of the Rust
target and what its lowering must decide. Nothing here changes `Target.lean`.

**Table.** `ty.sint.8..64`, `ty.uint.8..64`, `ty.float.32/64` native (`i8..i64`, `u8..u64`, `f32`, `f64`).
`ty.sint.128`/`ty.uint.128` native if the model gains them (Rust has `i128`; C refuses them). Arithmetic
(`ex.bin.add`, `sub`, `mul`) is `shim "wrapping_*"`: the model wraps, Rust's operators panic in debug and wrap in
release, so the printer must emit `wrapping_add` and kin, and `div`/`rem` at `MIN / -1` are excluded by the model.
Shifts: `shim "wrapping_shl/shr"` or a masked amount. `ex.cmp.ord`/`uno` native through `partial_cmp` or
`is_nan`; `ex.sat` is native (`as` saturates, NaN to 0, exactly the model's `sat`). `ex.bitcast` native
(`f32::from_bits`, `to_bits`). `ex.load`/`st.store`/`st.copyBytes`: native through `from_le_bytes` over a
`Vec<u8>` or a slice (`ty.ptr` is an index, not a raw pointer, unless the target opts into `unsafe`; that
choice is a `shapes` entry (`ptr = "index" | "raw"`) and an item for `trusted`). `ex.funcRef`, `ex.callInd`:
native as `fn` values. `st.goto`, `st.branch`, `st.switch` (labelled blocks): `shim "block-dispatch loop"`
(`loop { match bb { .. } }`, c-emitter.md 3.3), or refused for a function that cannot be structured; `st.ite`,
`st.sw` (`match`), `st.loop` (`'label: loop`) native. `host.*`: refused until an adapter exists
(`writers-and-translation.md`, "Effects at the host boundary").

**Reserved words.** The Rust keywords (strict, reserved, weak where they matter) go in `reserved`; hygiene is
then a refusal with the identifier named, and the lowering renames before it reaches the printer.

**Shapes (WG-6688 section 5.4, item 3).** The contract carries them as `shapes`, read by the lowering, and the
build key includes them: `record` (`struct`), `sum` (`enum`), `array` (`Vec<T>` for `array(T)`, with the
element type's shape), `string` (`String` or `Vec<u8>`), `ident` (how an object id becomes a path: a module
path derived from the definition's name, with collisions refused as `name.collision`, an id the lowering owns).
The choice of struct versus enum is a property of the type definition, so it is decided by the lowering from
the kernel type (single constructor with named fields: struct; several constructors: enum) and recorded in the
output, not chosen per call. `#names` notes (binder and field names) are in the printed text, hence in the key.

**Roots.** The lowering takes the build manifest (one `emit(rust)` note per root) and lowers the closure of
the roots to one `Module`; a hole or refusal reachable from a root is a refusal of the module (the lowering marks
it, `lowering.refused.<code>`), which is what "a complete application has zero holes and zero refusals"
(WG-6688 section 5.3) needs from the contract.

**Model.** The code model is first order and has aggregates but no sum types, arrays of a type, or closures. Rust
needs them to be idiomatic, and a Noema program authored over algebraic types would otherwise be closure-converted
to untyped memory (what the C backend does). Two ways, both leave the contract alone: (a) add constructs to
`Codegen.Code` (`ty.sum`, `ty.array`, `ex.match`, `ex.closure`; each is an id, a scan arm and a table entry for
every target; C refuses them as `unlisted` until it lists them); or (b) a second model `R` for the higher-level
form with its own scan, and a lowering `R → Module` for targets that cannot take it. Recommendation: (a) for sums,
records and arrays (small, and C can print them as tagged structs), (b) only if closures prove not to fit. This is
a WG-6291 decision.

**Toolchain.** `rustc` and `cargo` find their sysroot relative to the binary: a `tree` pin (WG-6575) or the
container tier named by WG-6291's acceptance. `requiredFlags` for Rust would include `-C overflow-checks=off`,
`-C debug-assertions=off`, `-C target-cpu=generic` and no `-C llvm-args=-fp-contract=fast`; the exact set is
WG-6291's, checked by `flagProblems`. `cargo --offline` with a vendored registry; any crate other than `std` is
`trusted`.

**Agreement.** The Rust target's hook compares `outcome`, `console` and `exit` against the reference machine over
the same corpus; its variants are the debug and release builds; the wasm32 build of WG-6579 is a variant with a
runner argument. The trusted runtime (the egui/eframe/wgpu host, WG-6581) is `trusted`, with the audit that
the host exposes only the cmdschema commands.

## 8. WGSL (WG-6580) and SPIR-V

WGSL is a target over the kernel's integer fragment, not over `Codegen.Module`: a `Target Program` whose scan lists
kernel construct ids. Its table refuses what WGSL lacks, by name: `ty.uint.8` (widened to `u32` by the lowering),
`ty.uint.64`/`ty.sint.64` and `ty.float.64` (no 64-bit scalars without extensions), `ty.ptr`, `ex.load`/`ex.offset`
(no byte-addressed memory), `st.goto` (structured control flow only), `host.*`. Floats stay out of the first
corpus; WG-6582's tables are the exception. `reserved` is the WGSL reserved-word list. The toolchain is
`naga` or `tint` pinned as a tree, used only to validate; the hook's reference is the reference machine over the
`decide` inputs, with a CPU interpreter of the WGSL as a variant if the GPU is not available in the sandbox.

`Codegen.Spirv` (a model and a binary printer, `docs/design/spirv-emitter.md`) is a `Target` over its module with
`print` producing bytes as text; it is not moved to the contract here. Its refusals today are ad hoc (an
overlong instruction answers `none`), and its table would be the SPIR-V capabilities a module may declare.

## 9. Open points

* The contract's `Text` output is a text; a binary target (SPIR-V) needs `Output := Text | Bytes`. It is the one
  place a second target kind would change `Emission`; recommend adding it when the SPIR-V target conforms, as a
  new constructor.
* `Use.names` checks reserved identifiers only; collisions after mangling (two names mapping to one identifier)
  are the lowering's, refused there as `name.collision`.
* The shell's `host.*` operations are listed only where C declines them; every other operation is decided by the
  runtime's authority plan, not the table.
