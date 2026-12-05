# Proposal: language plugins that ingest whole codebases

Status: proposed (2026-12-05). Sequenced after the nyn port's P3 (WG-6234). Its
contract is extracted from what that port proves works, not designed ahead of it.

## Goal

An existing codebase in another language goes into Noema as semantic objects.
Noema can then rebuild it and produce the same executable. "The same" has two
meanings, and a plugin declares which ones it delivers:

1. **Byte-identical rebuild (Noema as the build system).** The plugin captures the
   build graph:
   * every source file;
   * every compiler and linker invocation, with arguments, environment and working
     directory;
   * every toolchain binary by SHA-256.

   Noema stores all of it as objects. It re-runs the same pinned compilers as
   `tool` objects inside the sandbox (WG-6239, WG-6245). For a reproducible build
   the output is bit for bit the original. Noema gains:
   * provenance and history;
   * queries over the build graph;
   * incremental rebuilds;
   * sandboxed builds with default-deny authority.

   Noema does not understand the code at this level.
2. **Noema compiles it (behaviour-equivalent).** The plugin uses the language's
   compiler API to export a mid-level IR at a pinned, versioned point, as
   `nyn build --emit-nmir` does for nyn (WG-6233, `docs/nmir.md` in nyn). Noema's
   own emitters and backends produce the executable. Noema's optimizer, proof
   checker, primitive registry and incremental engine then apply to the code.
   The bytes differ from the original compiler's. Equivalence is shown by
   evidence, never assumed:
   * the project's tests;
   * differential runs of the original and Noema builds;
   * trace replay of the program's effects;
   * per-function translation validation.

   Byte identity here would need Noema to reimplement that compiler's backend,
   which is out of scope.

A codebase gets meaning 1 first, and meaning 2 language by language on top of it.

## The plugin contract

A plugin is data plus tool objects. Every part runs in the sandbox with explicit
grants. Each part produces objects through ordinary transactions.

| Part | Produces | Evidence |
|---|---|---|
| **Build capture** | `source` objects; a `build-graph` object (nodes: tool runs with tool id, argument values, inputs, outputs; edges: file dependencies); `tool` objects for every compiler, assembler and linker the build ran, with pinned children | Rebuild inside Noema, then compare output hashes with the original build's |
| **IR export** (meaning 2) | IR module objects at a declared format version (for nyn, `mir` objects decoded from NMIR v1) | Decode/encode round trip byte-identical; any digests the compiler itself computes reproduced from the objects (for nyn, all 2,882 canon rows) |
| **Semantics declaration** | A document object fixing, in Noema terms: integer overflow, undefined/unspecified behaviour, memory model, floating-point rules, trap and check semantics, and the trusted foreign surface (runtime libraries as `foreign` objects) | Reviewed; the emitter's compile flags and explicit checks cite it |
| **Equivalence harness** | A harness object: how to run the original and the Noema build on the same inputs and what to compare (stdout, files, effect traces, images) | The harness's verdict: identical / different / proved-nothing when environments differ (as `render.compare` does) |

Capture should trace the real build (spawned processes and the files they open)
rather than parse build files. That works the same under Make, CMake, Cargo,
Gradle or Bazel, and records what actually ran.

## Meeting points per language

A plugin picks the most stable point its compiler exposes:

| Language | Candidate IR export point |
|---|---|
| C, C++ | Clang AST (libclang) or LLVM IR |
| Rust | stable MIR (`rustc_public`) or LLVM IR |
| Swift, Zig | LLVM IR |
| Go | `golang.org/x/tools/go/ssa` |
| JVM languages | class files / bytecode |
| C# / .NET | Roslyn semantic model or IL |
| TypeScript | the compiler API's checked AST |
| Haskell | GHC Core |
| Python, JavaScript | bytecode under a pinned interpreter; "same executable" becomes "same results under the same interpreter" |

LLVM IR covers C, C++, Rust, Swift and Zig at once. That makes an LLVM-IR
adapter the highest-leverage meaning-2 plugin. Running LLVM tools in the
AppContainer needs either the `C:\` root read entry or a weaker tool tier; see
WG-6239's findings. That decision is deferred to the plugin that needs it.

## What the nyn port already supplies

| Contract part | nyn port piece |
|---|---|
| Build capture (partial) | Golden environment record: exe, every SPIR-V file, world listing, DLLs by hash (`render.poses` / `render.compare`) |
| Tool objects, pinned toolchain | WG-6239, WG-6245 (MinGW gcc with pinned children inside the sandbox) |
| IR export | WG-6233: NMIR v1, decoded in Lean, canon digests reproduced |
| Semantics | WG-6232 kernel types (fixed-width integers, IEEE floats with x86-SSE NaN policy, bytes); WG-6234's documented C flag set (`-fwrapv -fno-strict-aliasing -ffp-contract=off`) |
| Primitives / runtime | WG-6240 primitive registry; `foreign` objects for the trusted C runtime (decision D3) |
| Equivalence harness | golden-1 pixels (`render.compare`), host trace replay (WG-6234) |

## Hard parts, stated up front

* **Runtimes and native libraries** (libc, Rust `std`, the JVM, CPython). They
  start as pinned, trusted foreign code, recorded in the authority manifest.
  Porting them is separate, later work.
* **Undefined behaviour.** Real C/C++ code relies on behaviour the standard
  leaves undefined. Meaning-2 equivalence is judged against the original binary's
  behaviour, and the semantics declaration says which choices were made.
* **Unstable compiler internals.** rustc MIR and GHC Core change between
  releases. A plugin pins one compiler version and IR format version; a new
  version is a new plugin version.
* **Generated code and build-time execution** (macros, build scripts,
  code generators). Capture records them as tool runs with their outputs, so
  meaning 1 is unaffected. Meaning 2 ingests their outputs as sources.
* **Scale.** Whole codebases stress Noema's store and backends (boxed values,
  `List`-backed bytes). WG-6234's early speed probe is the first measurement.

## Milestones (Workgraph umbrella WG-6247)

1. **Contract (WG-6248).** Extract the plugin contract from the nyn port after P3. Define
   the `source` and `build-graph` object kinds and the plugin manifest, and
   re-express the nyn port as plugin #1 against it.
2. **Build capture for MinGW C, meaning 1 (WG-6249).** Trace a real C project's build.
   Ingest sources, graph and toolchain. Rebuild in the sandbox and get a
   byte-identical executable.
3. **Semantic ingestion for C, meaning 2 (WG-6250).** A C front end (libclang or a Lean
   parser for a declared C subset) produces Noema IR. Noema's emitters build the
   executable. Equivalence comes from the project's tests plus differential runs.
4. **Further plugins (WG-6251).** An LLVM-IR adapter, then other languages. Kept as one
   task until milestone 3 lands.
