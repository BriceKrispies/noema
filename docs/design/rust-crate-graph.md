# Design note: emitting a program as a crate graph (WG-6776)

## 1. The defect

`noema-emit-app` lowers an application's exports (`Codegen.Kernel.buildExports`) to one `Codegen.Module` and prints
it as one Rust file (`Codegen.Rust.unit`), which the host crate (`runtime/noema-host-egui`) compiles as its module
`app::emitted`. For Eidovra's three roots (store `c18.db`) that file was 14.8 MB, 183,940 lines, 5,540 functions
and 1,512 types, all in the host's one crate. The release build ran one rustc to a 4.83 GB peak and was killed at
the 4.5 GB cap after 512 s (`rustc-LLVM ERROR: out of memory`).

rustc holds the HIR, the type information and the MIR of a whole crate at once, and it parallelises only the LLVM
stage, inside the crate. So the peak of one rustc grows with the size of the largest crate, and every change
recompiles all of it. The program's own structure (its namespaces and its call graph) is thrown away at the print.
That is the defect: the cap is not too low, the unit of compilation is wrong.

The size of the file has a second cause, the deep zero value printed for every local (WG-6774, in flight in
`Codegen.Rust`). That fix shrinks the file; it does not change the fact that the whole program is one crate. This
note is about the second fact. The two changes touch the same printer and are merged in either order.

The fix is general, in the Rust target: emit a program as a set of crates that follows its namespaces and its
dependency graph. Nothing in it knows an application.

## 2. What the emitter writes

`noema-emit-app --db DB --out DIR --export ... [--crate-prefix P] [--crate-bytes N]` writes:

```
DIR/interface.txt            the exports and the command constructors (unchanged)
DIR/crates.txt               the partition: per crate its namespaces, declaration count, bytes and dependencies
DIR/P_rt/Cargo.toml          the runtime prelude crate
DIR/P_rt/src/lib.rs
DIR/P_<group>/Cargo.toml     one crate per group of the partition (section 3)
DIR/P_<group>/src/lib.rs
DIR/P_app/Cargo.toml         the root crate: the exports, `NmState`, and a re-export of every group
DIR/P_app/src/lib.rs
```

`P` defaults to `nm`. It exists so that two emitted trees can be in one Cargo dependency graph (the host's full
demo and its view-only demo, section 5): Cargo refuses two path packages with the same name in one lock file.

The single-file print stays as it is (`Codegen.Rust.unit`, `Codegen.Rust.emit`): the agreement corpus
(`noema-rust-agree`) and every other user of a one-module emission keep their bytes. The crate graph is a second
printer over the same module, `Codegen.Rust.crates`.

## 3. The partition

The partition is target-neutral: it reads a `Codegen.Module` and an owner for each declaration, and returns groups
of declarations with the dependencies between them. It is a new module `Codegen.Partition`, used by the Rust target
now; the C target can use it unchanged (section 8).

### 3.1 Nodes, owners and edges

* **Owner.** The lowering records, for each declaration it pushes, the store object it comes from. A definition
  instance is owned by its definition id; a lifted lambda by the instance that lifted it; a type (record or sum,
  and the zero function of WG-6774, which is printed with its type) by its type id; a `show` function by the type
  it shows. An export is owned by the root (`P_app`).
* **Free declarations.** A generic definition or type instantiated at type arguments, and a `show` function, has no
  namespace of its own: `std.list.map` at `eid.doc.Item` is application code as much as library code. Such a
  declaration is *free*: the partition places it with what it depends on (step 4 below), as Rust itself puts a
  monomorphic copy in the crate that uses it. Placing it with its generic definition instead would tie the library's
  crate into a cycle with the application's for every library function used at an application type.
* **Module key.** The namespace of a fixed declaration's id: the id without its last segment (`eid.impl.sol.solve`
  is in `eid.impl.sol`). A free declaration keeps the namespace of the definition or type it instantiates as its
  *home*, used only when it depends on nothing placed.
* **Edges.** A declaration depends on every name it mentions: a call, a function reference, a closure's function,
  and a record or sum type in any type it prints. They are read from the code model (`Codegen.Code`), so the
  partition needs nothing from the kernel or the target.

### 3.2 Steps

1. **Definition SCCs.** Condense the strongly connected components of the declaration graph (Tarjan's algorithm,
   with nodes visited in sorted name order so the result is the same every time). A component is never split: its
   members call each other, and crates cannot be mutually dependent. Its module key is the least key of its members.
2. **Group by namespace, top down, up to the size bound.** Walk the namespace tree from the root. A namespace whose
   whole subtree weighs at most `N` bytes of printed Rust is one group. A larger one keeps its own direct members as
   one group and each child namespace is walked the same way. The weight is the length of the printed text of the
   declarations (deterministic, and the quantity rustc's memory follows). `N` defaults to 1,000,000 bytes; the
   measured scale is 14.8 MB of text to more than 4.8 GB in one rustc at opt-level 2, so a 1 MB crate is expected
   well under 1 GB, and two parallel jobs (`CARGO_BUILD_JOBS=2`) well under the 4.5 GB cap. The value is checked
   by measurement in section 9 and set from it; the cap is not touched.
3. **Group SCCs.** Groups can still depend on each other in a cycle (namespace `a` calls into `b` and `b` into `a`
   through different definitions). Condense the group graph's SCCs, merge each cycle into one group, and rank the
   groups callees first.
4. **Free components.** Callees first, each free component goes into the highest-ranked group it depends on, or, when
   it depends on no group, into its home namespace's group (a new one when there is none). Then condense group cycles
   once more: a placement can close one.
5. **Oversized groups.** A group over `N` is split along the definition components it holds, in topological order
   (callees first), into chunks of at most `N`. A chunk depends only on earlier chunks, so the result has no cycle. A
   single definition component larger than `N` is one crate on its own and is reported in `crates.txt`: it is a
   cycle in the program, and the program, not the emitter, is where it can be cut.
6. **The root.** `P_app` holds the exports and depends on every group; `P_rt` holds the prelude and every group
   depends on it.

The result is a DAG of crates. Every step sorts before it chooses, so the same module gives the same partition.

### 3.3 Why it rebuilds little

Cargo rebuilds a crate when its sources change and then every crate that depends on it, transitively (it does not
stop when a dependency's interface is unchanged). The partition puts the library and the low layers of the program
at the bottom and the root at the top, so a change in an application namespace rebuilds that crate, the crates above
it, `P_app` and the host. For that to hold, unchanged crates must print unchanged bytes (section 6) and the emitter
must not rewrite a file whose contents are the same (Cargo compares modification times of path packages): each file
is written only when its bytes differ, and a crate directory under `DIR` that the new partition no longer has is
removed (the emitter owns `DIR`; it removes only directories named `P_*` that carry its `Cargo.toml` marker line).

## 4. Crate naming and visibility

* **Names.** `P_<namespace with "." as "_">` (`nm_eid_impl_sol`). A merged cycle is named after its least namespace
  with `_cyc`; a chunk of step 5 adds `_<k>`; `rt` and `app` are the emitter's own, so a namespace of that name is
  given `_ns`; two groups whose names sanitise alike are told apart by 8 hex digits of their names' hash. A name longer than 48 characters is cut to 39 and given `_` and 8 hex
  digits of the SHA-256 of the full name (Windows path length, under the target directory). The names depend only on
  namespaces, not on the order of discovery, so a crate keeps its name when its contents change.
* **Visibility.** Every function, record, sum, field and the zero functions are already `pub` in the printed text.
  The prelude moves to `P_rt` with its helpers `pub` and `#[inline]` (so they can still be inlined across crates),
  and `Big` becomes `pub struct Big` with private fields (only the prelude builds one; this also removes the 1,637
  `private type in public interface` warnings of the monolith build).
* **Imports.** Each group's `lib.rs` starts with the same two crate attributes as today's file
  (`#![forbid(unsafe_code)]` and the `allow` list, plus `unused_imports`), then `use P_rt::*;` and `use P_<dep>::*;`
  for every crate it depends on, directly or not: a declaration's text can name a type of a crate below the crates it
  calls (a zero value spells out nested records), and Cargo lets a crate name only its declared dependencies. The
  closure adds no rebuilds: Cargo rebuilds every crate above a changed one anyway. Glob imports are unambiguous because every emitted name is unique in the program (section 6). The root
  re-exports every group (`pub use P_<group>::*;`) so the host's bridge keeps naming `em::Tstd_ui_Node` and
  `em::__nm_Tstd_ui_Node` as it does now; private `use` lines of the groups are not re-exported.
* **Each crate's `Cargo.toml`** has the package name, `edition = "2021"`, `publish = false`, `[lib]` only, and path
  dependencies on `P_rt` and the crates it depends on. No external dependency; no build script.

## 5. How the host depends on the app crates

Today the host includes the file with `#[path = "emitted.rs"] mod emitted` (and `emitted_view.rs` under the feature
`view-only`). With the crate graph:

* The committed demo is two emitted trees in the host crate, `app/` (prefix `nm`, the full demo) and `app-view/`
  (prefix `nmv`, the view-only demo). The host's `Cargo.toml` has `nm_app = { path = "app/nm_app", optional = true }`
  and `nmv_app = { path = "app-view/nmv_app", optional = true }`; the default features enable `nm_app`, and
  `view-only` enables `nmv_app` (built with `--no-default-features --features window,view-only`). The bridge
  (`src/app/mod.rs`) says `use nm_app as em;` or `use nmv_app as em;` by feature and is otherwise unchanged.
* `scripts/app.sh install OUTDIR [view]` replaces `app/` (or `app-view/`) with the emitted tree, as it copies the file
  today. Cargo's lock lists path packages, so installing a different program changes `Cargo.lock`: `run` builds with
  `--offline` and without `--locked`; path packages carry no checksum and the registry packages come from the vendored
  directory, so only the path entries of the lock can change. The host's source and lock pins (`NoemaTests.HostTest`)
  are those of the committed demo, as they are today for the committed `emitted.rs`.
* `NoemaTests.HostTest` compares the committed trees with a fresh emission, file by file, and its checks on the text
  (`forbid(unsafe_code)`, exactly the exports, the std types the bridge reads, the command constructors) read the
  root and group files instead of one file.

The alternative is to invert the dependency: the emitted tree is its own Cargo workspace whose binary depends on the
host as a library, and the bridge becomes a macro the app crate expands. It keeps the trusted host's files identical
whatever program is installed, but it moves the host's binary, its in-crate tests and its wasm entry out of the host.
I recommend the first form now (it changes the host only at the include) and the inversion as a later task if the
owner wants installed programs to leave the host untouched.

## 6. Determinism and stable names

"Same store gives the same file tree and bytes" holds today for one file. A crate graph needs more: **an unrelated
change must not change a crate's bytes**, or every crate is rebuilt every time. Today it would, because the lowering
names everything from one global counter (`Codegen.Kernel.fresh`: `k_eid_impl_for_77129`, `lam_77251`, `show_12`,
locals and labels), in the order instances are discovered; changing one definition shifts the numbers of everything
lowered after it.

The lowering therefore names things by what they are, not by when they were found:

* a definition instance: `k_<sanitised id, up to 40 characters>_<8 hex of SHA-256 of "id|type arguments">`;
* a type instance: `T<sanitised name>` as today when it has no type arguments (the names the bridge reads do not
  change), else `T<sanitised name>_<8 hex of the hash of its type arguments>`;
* a `show` function: `show_<8 hex of the hash of the type>`;
* a lifted lambda: `<owning instance's name>_l<n>`, numbered within the instance;
* locals and labels: numbered within the function, the counter reset per function.

A hash collision of two different keys is detected when names are assigned and stops the emission with both keys
named (an error, never a silent rename). Declarations are printed in each crate in sorted name order, not discovery
order. All iteration is over sorted lists; no hash map's order reaches the output.

The renaming changes the text of every emission, including the committed demo files and the Rust agreement corpus's
printed programs, and nothing else: the programs compute the same values (the agreement corpus and the recorded-trace
replay check that, section 9).

## 7. What does not change

The lowering's semantics, the code model, the printed body of every function and type, the target's construct table
and its refusals, the host's runtime and authority checks, and the single-file Rust emission used by the agreement
corpus (except for the names of section 6).

## 8. The C target

The C target prints one translation unit too, but its producer is the nyn backend (`Codegen.Backend.Lower`), not the
kernel lowering, and its measured cost is far from any cap: the whole valley, 21 MB of C, compiles at `-O2` in 32 s
with a 902 MB peak (`c-emitter.md` §9.4). So C stays one unit, byte-identical, in this task. Because the partition is
target-neutral (it reads `Codegen.Module` and an owner per declaration), splitting C is a printer change when it is
needed: one `.c` file per group, a shared header of the aggregate declarations and prototypes, and the link names
unchanged (they are `__asm__` labels already). I will file that as a follow-up task with the owner-from-MIR-function
rule it needs, not do it here.

## 9. Measurement

Measured 2026-12-12 on Eidovra's three app roots (`eid.impl.app.init`, `step`, `view`; store `c3.db`, base master
d19f16c). The host was built in release with `CARGO_BUILD_JOBS=2` and a private target directory. A Windows Job Object
capped the whole cargo tree at 4,831,838,208 bytes. A rustc wrapper recorded every rustc's wall time, peak working
set and peak private bytes. The registry crates (egui, eframe, ...) were already built.

| | Before (one module in the host crate) | After (crate graph, bound 1 MB) |
|---|---|---|
| Emitted Rust | 13.1 MB, 9,276 declarations, one file | 13,096,462 bytes in 27 crates (+ `nm_rt`) |
| Largest rustc | 4.83 GB, killed by the cap after 570 s | 0.68 GiB private (0.62 GiB working set) |
| Release build | failed | 676 s wall, exit 0 |
| Emitting twice | | byte-identical trees (`diff -r` empty) |

Per crate (peak private bytes, wall):

* the 13 chunk crates (≤ 1 MB each): 0.38 to 0.68 GiB, 47 to 184 s;
* `nm_std` (563 KB): 0.30 GiB, 69 s;
* the 11 small `eid.impl.*` crates, `nm_eid`, `nm_rt` and `nm_app`: about 0.13 GiB, under 2 s each;
* `noema_host_egui`: 0.62 GiB, 9 s.

Bound: the 1 MB bound leaves each rustc far below the cap: two jobs at the largest observed peak use 1.4 GiB of 4.5.
It is kept at 1 MB (owner decision, 2026-12-12).

**Change one definition.** `eid.impl.theme.dark.app_background` was changed in a copy of the store (`noema-lang
commit`), then the program was re-emitted into the host's `app/`.

* One of the 56 files changed. The stable names of §6 keep every other crate's text byte for byte.
* Cargo recompiled 5 crates and the binary: `nm_eid_impl_theme` (0.4 s), `nm_eid_cmd_cyc_13` (68 s),
  `nm_eid_cmd_cyc_12` (280 s), `nm_app`, `noema-host-egui` and `noema-app`. The other 23 crates were fresh.
* Wall time was 296 s against 676 s for the whole build. Peak was 0.73 GiB.

**What limits it.** Eidovra's `eid.*` namespaces are almost all mutually dependent, so step 3 merges them into one
namespace cycle, and step 5 cuts that cycle into 13 chunks in callee-first order. Each chunk depends on every earlier
one, so the chunks form a chain: the two jobs rarely overlap, and a change low in the chain rebuilds everything above
it. The definition-level graph is mostly acyclic; partitioning on it directly, into a wide DAG, is WG-6810.

## 10. Order of work

1. Stable names in `Codegen.Kernel` (section 6) and owners recorded per declaration; regenerate the committed demo.
2. `Codegen.Partition` (section 3) and `Codegen.Rust.crates` (section 4).
3. `noema-emit-app` writes the tree; the host includes the root crate; `scripts/app.sh` and `NoemaTests.HostTest`
   follow (section 5).
4. Measurements (section 9) and the follow-up task for C (section 8).
