# Noema: vision

Owner's statement (2026-12-06): point Noema at effectively any codebase. It creates accurate ingestors
for every language in that codebase, pulls all of it into Noema, and can still produce the same codebase.
The code and the languages themselves can then be queried and changed through Noema.

This file says what that means and what follows from it. `docs/SPEC.md` fixes the architecture;
`docs/agents/BRIEF.md` holds the working laws; Workgraph holds the status (outcome tasks are named below).

## What Noema is for

1. **Ingest anything.** Given a repository in any mix of languages (Rust, C, C++, TypeScript, Lean, nyn,
   build scripts, shaders, data formats), Noema gets an ingestor for each language and pulls the whole
   codebase in as Noema objects. Agents create the ingestors, as mechanically as possible, using the
   language's own toolchain as the reference.
2. **Produce the same codebase.** From the ingested objects, Noema reproduces the codebase:
   - the source files, byte for byte;
   - the build outputs, identical to what the language's own toolchain makes from those files.
   Ingesting loses nothing.
3. **Query and change the code.** Once ingested, the code is typed, resolved, content-addressed data:
   - agents query it (callers, types, effects, authority, where a value flows);
   - they refactor it through checked transactions;
   - they prove properties about it;
   - they emit it to other targets, with agreement evidence.
4. **Query and change the language itself.** A language's meaning (its types, its evaluation, its
   compiler passes) is held as Noema definitions too, not hidden inside a foreign compiler. The language
   can be inspected, extended or redesigned like any other code, and every program written in it follows
   from the change. nyn is the first example: its compiler is to become Noema objects (WG-6415).

## Two levels of fidelity, both required

| Level | What is held | What proves it |
|---|---|---|
| Text | A lossless syntax tree of every file, comments and layout included | Printing the tree gives the original bytes |
| Meaning | The program as typed Noema definitions, taken from the language's own compiler after expansion and checking (for Rust, its borrow-checked MIR) | The Noema-built program produces the same outputs as the original build: byte-identical where the original is deterministic, and agreement with the reference machine for each function |

Each text node is linked to the meaning it produces, so a change made at either level can be shown at
the other. A change to the meaning is printed back into source text in the language's own style.

## Three layers of representation (owner decision, 2026-12-07)

Every ingested or authored program is held in three layers, each linked to the next:

| Layer | What it holds | Shared or per language |
|---|---|---|
| 3. Shared computational semantics | Functions, types, state transitions, effects and authority, constraints and contracts, control flow: the Noema kernel and its semantics | One, shared by every language |
| 2. Language-specific semantics | Each language's own meaning after its front end: Rust (borrow-checked MIR), nyn (NMIR), and dialects to come (C#, C++, JavaScript, Lean, WGSL) | One dialect per language, as plugins |
| 1. Lossless source representation | Syntax trees with comments, formatting and directives; project configuration (build files, manifests); source provenance (repository, commit, path, hashes) | One shared object model; node kinds per language |

Rules:
- Every unit is held at all three layers; a layer that cannot be produced is a named refusal, never
  skipped silently.
- Links run both ways between adjacent layers: each layer-1 node to the layer-2 construct it produces, each
  layer-2 construct to the layer-3 definitions it is translated into, with the translation rule named.
- Layer 2 to layer 3 is a stated translation per dialect (mechanical rules, proved or tested once, as for
  Rust's MIR, WG-6441). Queries and changes that cross languages happen at layer 3; a change made at layer 3
  is carried back down through layer 2 and printed into layer 1 in the language's own style.
- Layer 3 is the core and stays general; layers 1 and 2 are plugin territory, built on shared layer-1 and
  layer-2 object models so every language looks the same to tools.
- Builds are produced from layer 3. A program built straight from its layer-2 form (as nyn's renderer is
  today, NMIR to C) is a transitional state to close.

### Seeds (owner decisions, 2026-12-07, WG-6479)

A store can be regenerated from a **seed**: the smallest description from which Noema rebuilds it, with
everything derivable (layers 2 and 3, build outputs, baked data) regenerated rather than stored. **By default a
seed is lossless**: expanding it gives back every file at its original path with its original bytes, comments
and formatting included, and the store built from it has the same snapshot id as the original. A
**canonical** seed is an opt-in flag (`--canonical`): it leaves out comments and formatting and expands to the
code printed by Noema in one canonical style per language, subject to the rule below (canonical only where
proven equivalent, source positions kept as behaviour). Seed size is counted with the decoder (a Noema
version fixed before compression); anything added to the decoder afterwards is charged to the seed.

### Canonical form only where proven; positions are behaviour (owner decision, 2026-12-07)

Noema can ingest any codebase, in any mix of languages: every file is stored losslessly and prints back to its
original bytes. A file in a language no plugin understands is stored as exact bytes, marked not understood;
nested languages (scripts in HTML, SQL in strings, code blocks in Markdown) are regions handled by their own
plugin or kept as bytes. A canonical form must **behave identically** to the original, so Noema emits it for a
file only when that language's plugin has a proven equivalence check for it (the language's own compiler or
runtime as oracle: identical build output including debug information, or agreement of the project's own
tests where builds are not deterministic). Otherwise the file is kept as its exact bytes, never "close
enough". Each plugin lists its language's layout- and comment-sensitive rules (indentation, directives and
pragmas in comments, compiled documentation, programs reading their own source) with a fixture for each.
**Source positions count as behaviour:** where a program can observe line or column numbers (panic and
assertion messages, stack traces, debug information, line macros), the canonical form or its seed carries a
position map so the behaviour, including those numbers, is identical.

## How an ingestor is built

The core stays general. Everything specific to one language is a plugin (`docs/plugins.md`), built to one
shape:

1. **Census.** List every construct and outside item the codebase uses: standard library calls,
   third-party packages, `unsafe` and foreign code, build-time code generation, shared mutable state,
   unordered iteration. Translation of a unit starts only when its census is complete. Nothing is
   skipped silently.
2. **Lossless syntax.** A parser that keeps every byte, stored as syntax objects.
3. **Semantic export.** The language's own compiler exports its checked intermediate form. Noema decodes
   it and checks the decoding by re-encoding it to identical bytes.
4. **Translation** into Noema definitions. Mechanical rules, each stated once and proved or tested once,
   not per program. A shape the rules do not cover becomes a named refusal, never an approximation.
5. **Library models.** The language's standard library and runtime, as Noema definitions with agreement
   evidence, written once per language and shared by every codebase in it.
6. **Gates.**
   - Text round trip.
   - Exporting twice gives identical bytes.
   - Per-function agreement.
   - The rebuilt codebase's outputs match the original build.
   - The ingested toolchain rebuilds itself to the same bytes, where the codebase is a compiler.

## Rules that follow

- **The ingested code is not changed to suit the ingestor.** "Produce the same codebase" means the
  original source is the fixed point. If a language has unordered iteration, platform-dependent
  behaviour, randomness or undefined behaviour, Noema models it faithfully: as an explicit seed, an effect,
  or a stated assumption. Rewriting the source to avoid it is not allowed.
- **Whole codebases, not the convenient part.** `unsafe` code, foreign calls, build scripts and platform
  code are ingested too. Code whose meaning Noema cannot prove becomes objects with a stated evidence class
  in the trusted base, not something left outside.
- **Core primitives cover what languages have.** Ingesting arbitrary languages needs:
  - the complete fixed-width integer family, signed and unsigned, 8 to 128 bits;
  - Unicode scalars;
  - the IEEE float formats in use;
  - byte buffers that stay bytes.
  These are general capabilities and belong in the core. Language-specific types are plugin data types
  built on them. Each addition to the kernel is still proposed to the owner first (BRIEF).
- **Prefer the language's own toolchain as the oracle** over re-implementing its front end by hand.
  Hand-written front ends are a fallback where no usable export exists.
- **Refuse rather than approximate.** An ingestor that cannot represent something says so with the
  location; it never produces something that only looks like the original.
- **Fidelity before convenience, quality never cut.** This is the BRIEF's "problems are design flaws"
  rule applied to ingestion: a construct that is hard to ingest shows a gap in Noema's design, and the gap
  is fixed there.

## How the current work fits

- **WG-6230, the nyn port:** the first complete instance, one language and one large program. Noema
  already rebuilds the valley from nyn's exported intermediate form and generates all its GPU shaders.
  WG-6415 extends this to ingesting nyn's own Rust compiler, about 300,000 lines.
- **WG-6247, codebase-ingestion plugins:** the general route (WG-6248 contract, WG-6249 C build capture,
  WG-6250 C semantics, WG-6251 LLVM IR adapter). Under this vision these are central, not optional.
- **WG-6287 (web) and WG-6295 (games):** the emitting side. Noema produces new systems in other languages
  from one checked source. Ingestion and emission meet in the same objects, so ingested code can be
  re-emitted to another target.
- **Noema's own kernel follows the same rule (owner decision on WG-6451, 2026-12-06).** The kernel's
  types, evaluation, primitives and safety statements are to be defined as Noema definitions in the store,
  with the Lean source generated from them and checked by Lean. The route is mirror first, with a proved
  correspondence and byte-identical generation (WG-6452), then the store becomes the source of truth
  (WG-6453). Lean's proof checker stays the trusted base for proofs, every kernel change is still proposed
  to the owner first, and existing content ids and theorem statements are kept.
- **Noema absorbs nyn (owner decision, 2026-12-07, outcome WG-6468).** Noema compiles nyn itself: nyn's
  compiler, translated from its Rust into Noema definitions, runs from the store (WG-6443), and changes to nyn
  programs (the renderer, the bake tools) are made in the store, not in the nyn codebase. Every nyn source is
  ingested at both fidelity levels (WG-6469), the world bake is reproduced from the store (WG-6470), and at
  cut-over nothing in Noema reads, builds or runs the nyn codebase any more (WG-6471).
- **Authoring a new system in a mainstream language (owner decision, 2026-12-07, WG-6584).** A new
  application built with Noema may be written in a language Noema already ingests at both fidelity levels,
  first Rust: its source is ingested (layer 1 text, layer 2 borrow-checked MIR, layer 3 definitions), checked,
  queried and changed through the store, and changes are printed back into Rust in the language's own style.
  The Rust that ships is the layer-1 source printed back byte for byte. The translator's refusals are the
  application's coding rules, reported by the census. The first user is Eidovra (WG-6579). A native Noema
  surface syntax may come later; it is not started.
- **The language laws** in `docs/agents/BRIEF.md` (hardware congruency, default-deny authority,
  determinism) apply to what Noema produces and to Noema's own model of a language. Ingested foreign code
  keeps its original semantics, and its deviations from the laws are recorded, not hidden.
