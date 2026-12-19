# Noema: vision

Owner's statement (2026-12-06): point Noema at effectively any codebase. It creates accurate ingestors
for every language in that codebase, pulls all of it into Noema, and can still produce the same codebase.
The code and the languages themselves can then be queried and changed through Noema.

This file says what that means and what follows from it. `docs/SPEC.md` fixes the architecture;
`docs/agents/BRIEF.md` holds the working laws; Workgraph holds the status (outcome tasks are named below).

## How Noema improves itself

**Noema should ingest its own implementation, use what it learns to produce a second generation
of Noema, and retain every fundamental capability while doing the same work more efficiently.**
This is the goal of WG-7179, Evolve Noema safely through its own store.

The first generation must be able to explain an improvement from what it knows about itself.
For example, it might discover that two stages repeat the same analysis. Its store should show
which inputs determine the result, which callers rely on it and when a change invalidates it.
That knowledge lets Noema safely reuse the result.

The demonstration must cover the whole cycle.

1. **Understand the original.** Ingest Noema's implementation and build inputs into its store.
   Reproduce the unchanged system and establish what each capability does, what it depends on
   and which guarantees a change must preserve.
2. **Produce the successor.** Use queries over that stored meaning to identify an optimization.
   Make the change through a checked store transaction and build the second generation from the
   edited store. Keep the evidence linking the discovery to the change.
3. **Verify the improvement.** Independently check both generations against the same behavioral
   contracts and proof obligations. Measure them on the same workload under comparable conditions.
   Show a reproducible gain, such as less CPU work or lower peak memory, with no dropped capability,
   reduced workload or weakened check.
4. **Repeat the process.** The second generation must be able to ingest and understand its own
   implementation, including the optimization, and use that knowledge to improve itself again.

## What Noema is for

1. **Ingest anything.** Given a repository in any mix of languages (Rust, C, C++, TypeScript, Lean, nyn,
   build scripts, shaders, data formats), Noema gets an ingestor for each language and pulls the whole
   codebase in as Noema objects. Agents create the ingestors, as mechanically as possible, using the
   language's own toolchain as the reference.
2. **Produce the same codebase.** From the ingested objects, Noema reproduces the codebase:
   - the source files, byte for byte, printed by each language's writer from the stored meaning and the
     source facts attached to it, never copied from stored bytes;
   - the build outputs, identical to what the language's own toolchain makes from those files.
   Ingesting loses nothing, or refuses by name: a file the writer cannot reproduce exactly is refused with
   its file, span, node, rule and the missing fact, and nothing is written for it.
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
| Text | Every non-semantic source fact of every file (layout, comments, directives, literal spellings, order, file layout, line endings, BOM) as typed data anchored to the meaning node it belongs to | The writer, printing from meaning and facts, gives the original bytes; re-ingesting its output gives the same store |
| Meaning | The program as typed Noema definitions, taken from the language's own compiler after expansion and checking (for Rust, its borrow-checked MIR) | The Noema-built program produces the same outputs as the original build: byte-identical where the original is deterministic, and agreement with the reference machine for each function |

Each source fact is anchored to the meaning node it belongs to. **There is one way from the store to source
text: the writer** (owner decision, 2026-12-12, WG-6796; design `docs/design/writers-exact.md`). It prints from
the language's own meaning (layer 2) and the typed facts, with layer 3 where the code is translated and for
edits. An unchanged file and an edited file go through the same writer: an edit is printed in the language's own
style, untouched regions reproduce exactly from the same data, and re-ingesting the written code must reproduce
the edited store. No code path reproduces source by copying stored bytes, the store holds no source bytes, and
the audit refuses any path that would.

## Three layers of representation (owner decision, 2026-12-07)

Every ingested or authored program is held in three layers, each linked to the next:

| Layer | What it holds | Shared or per language |
|---|---|---|
| 3. Shared computational semantics | Functions, types, state transitions, effects and authority, constraints and contracts, control flow: the Noema kernel and its semantics | One, shared by every language |
| 2. Language-specific semantics | Each language's own meaning after its front end: Rust (borrow-checked MIR), nyn (NMIR), and dialects to come (C#, C++, JavaScript, Lean, WGSL) | One dialect per language, as plugins |
| 1. Source facts | The non-semantic facts of every file (formatting, comments, directives, spellings), typed and anchored to layer-2 nodes; file records; project configuration as data; source provenance (repository, commit, path, mode, hashes; not the bytes) | One shared object model; fact kinds per language |

Rules:
- Every unit is held at all three layers; a layer that cannot be produced is a named refusal, never
  skipped silently.
- Links run both ways between adjacent layers: each layer-1 node to the layer-2 construct it produces, each
  layer-2 construct to the layer-3 definitions it is translated into, with the translation rule named.
- Layer 2 to layer 3 is a stated translation per dialect (mechanical rules, proved or tested once, as for
  Rust's MIR, WG-6441). Queries and changes that cross languages happen at layer 3; a change made at layer 3
  is carried back down through layer 2 by the dialect's inverse rules and printed by the language's writer
  with the facts of layer 1, new code taking the project's derived style.
- A source file is written only by its language's writer. Exactness is per file: the written bytes equal the
  original, or the file is refused by name; no partial or approximate file is ever written.
- Layer 3 is the core and stays general; layers 1 and 2 are plugin territory, built on shared layer-1 and
  layer-2 object models so every language looks the same to tools.
- Builds are produced from layer 3. A program built straight from its layer-2 form (as nyn's renderer is
  today, NMIR to C) is a transitional state to close.

### Seeds (owner decisions, 2026-12-07, WG-6479)

A store can be regenerated from a **seed**: the smallest description from which Noema rebuilds it, with
everything derivable (layers 2 and 3, build outputs, baked data) regenerated rather than stored. **By default a
seed is lossless**: it holds the writers' input (meaning, facts, file records), and expanding it runs the
writers, giving back every file at its original path with its original bytes, comments
and formatting included, and the store built from it has the same snapshot id as the original. A
**canonical** seed is an opt-in flag (`--canonical`): it leaves out comments and formatting and expands to the
code printed by Noema in one canonical style per language, subject to the rule below (canonical only where
proven equivalent, source positions kept as behaviour). Seed size is counted with the decoder (a Noema
version fixed before compression); anything added to the decoder afterwards is charged to the seed.

### Canonical form only where proven; positions are behaviour (owner decision, 2026-12-07)

Noema can ingest any codebase, in any mix of languages: every file its plugins model is written back to its
original bytes by its writer. A file in a format no plugin models (a binary, an unknown format) is refused by
name, with its path, mode and hash recorded (owner decision, 2026-12-12); a plain-text file is modelled as its
decoded text. Nested languages (scripts in HTML, SQL in strings, code blocks in Markdown) are regions handled by
their own plugin, or the host file is refused. A canonical form must **behave identically** to the original, so Noema emits it for a
file only when that language's plugin has a proven equivalence check for it (the language's own compiler or
runtime as oracle: identical build output including debug information, or agreement of the project's own
tests where builds are not deterministic). Otherwise the file is written with its own facts, never "close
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
2. **Source facts.** The language's own scanner and parser explain every byte of a file as a node of its
   meaning or a typed fact anchored to one; a byte nothing explains is a named refusal.
3. **Semantic export.** The language's own compiler exports its checked intermediate form. Noema decodes
   it and checks the decoding by re-encoding it to identical bytes.
4. **Translation** into Noema definitions. Mechanical rules, each stated once and proved or tested once,
   not per program. A shape the rules do not cover becomes a named refusal, never an approximation.
5. **Library models.** The language's standard library and runtime, as Noema definitions with agreement
   evidence, written once per language and shared by every codebase in it.
6. **Gates.**
   - Exact write: the writer reproduces every file, or refuses it by name; re-ingesting the output gives the
     same store.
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

## Answering questions about an ingested program (owner decision, 2026-12-09)

Fidelity checks (byte round trips, agreement with an oracle) are necessary, but they do not show that Noema
knows anything about a program. An ingested program is also measured by the questions Noema can answer about it
from the store: in plain terms, answered by query over meaning, with links to the source objects, and checked
against the program. A question Noema cannot answer is a named gap, counted like a refusal. Two acceptance
questions for the nyn valley: "what colour are the trees in the valley scene" (values and data) and "is every
state mutation reconstructable" (effects across the whole program).

**Reconstructable state mutation** (owner's definition): *a state transition for which sufficient information is
retained to reproduce the exact state both before and after the transition.* As Noema applies it:

- *Exact* means bit for bit, floats included.
- *Retained* means retained by the system around the program (owner decision, 2026-12-09), not only by the program
  itself: the program's own state and files, plus what is recorded from outside it (its initial state, its inputs,
  host traces such as the golden-1 capture). A deterministic transition whose inputs are recorded is therefore
  reconstructable; the transitions that fail are those depending on something not recorded or not reproducible
  (the clock, unseeded randomness, GPU atomics or thread order that vary between runs, uninitialised memory, a file
  read whose contents were not recorded).
- *Before and after* both count: a transition that overwrites state is reconstructable only if the overwritten
  state can still be reproduced, from a retained copy or by replaying retained inputs from a retained earlier
  state.
- The answer to a whole-program question is either yes or the list of transitions that are not reconstructable,
  each with its source location and the information it depends on that is not retained (an unrecorded input, a
  source of nondeterminism, state lost without a copy), and each "yes" names the retained information it rests
  on.

## Composing and synthesising software (owner decision, 2026-12-08, WG-6612)

The direction for building new software from what the store holds is the recommended architecture of
`docs/proposals/composition-synthesis.md` §7, from the second design round (WG-6612; proposals
`composition-a.md`, `-b.md`, `-c.md`). The aim is to build software with as little genuinely new semantic
information as possible, keeping every guarantee. In summary:

- **No privileged unit.** There is no seed, kit, chassis, framework or module construct. A component is any
  typed definition that takes what it needs as parameters. Pipelines, actors, feedback loops, undo history,
  adapters, frameworks and chassis are ordinary store definitions with their laws, found by discovery and
  reused by reference. No application category or runtime model is privileged: stateful and interactive
  software is a pure step function whose effects are returned as data and filtered by the gate.
- **The composition algebra is the kernel's own term formers.** Effects appear only at the host boundary and
  in ingested code. Extraction and composition are one transformation read in two directions (lift / bind).
  The other transformations are abstract, generalise, specialise, embed, separate policy and translate. Each
  has a theorem proved once or a per-use certificate.
- **The construction loop:** state the goal as typed holes with contracts, examples and authority and resource
  bounds; discover candidates, cheapest key first; plan a composition with holes; recurse and synthesise only
  where nothing matches; commit one checked transaction. Indexes are derived and untrusted: every candidate is
  confirmed by obligations, never by the index. Extraction runs the same loop backwards over ingested code.
  The ingested translation stays the definition of record for reproducing the source; extracted forms sit
  beside it for new work.
- **The measure** is the canonical bits a construction authors. A reference to an existing object costs only
  the bits needed to choose it among the type-fitting candidates, and derived objects and names are free.
  Evidence, the trust ledger and decoder additions are reported beside the figure, never hidden in it (§7.1).
- **Soundness first.** The function equivalence statement checked at commit is vacuous today (WG-6614), and
  propositions are not type-checked (WG-6615). Both are fixed before Lean evidence is accepted for commit
  obligations; this is the order of §8 of the synthesis.
- **Owner decisions still apply item by item.** Adopting the direction does not by itself approve the kernel,
  trusted-base or acceptance-changing items (the equivalence and proposition fixes, Lean evidence for
  obligations, effect-row variables, new rewrite rules). Each is proposed with its evidence before it is built,
  as listed in §9 of the synthesis. The seed-chassis round (WG-6611) is superseded where §10 says so; its
  "seed" for a reusable unit is not adopted, and VISION's seeds (above) keep their meaning.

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
- **Authoring new systems natively (owner decision, 2026-12-07, WG-6584).** A new application built with
  Noema is authored as Noema definitions directly through the API, not as text in another language: each
  type, function and claim is a typed object checked by the kernel when it is committed, edited by
  transactions, and linked to the specification it implements. Any surface syntax is a printed view of the
  stored objects that parses back to the same content ids; the store is the source. Noema emits the targets
  (Rust over the target contract, WG-6288 and WG-6291; WGSL). The first user is Eidovra (WG-6579).
- **The Noema language (owner decision, 2026-12-11, WG-6688).** The native surface of WG-6584 is a minimal
  Prolog-derivative language called Noema: every layer-3 object kind has one canonical clause form (Tier 0) that prints
  and parses back to identical objects, readable sugar sits on top (Tier 1, typed sugar staged later), and the
  specification's own ids (REQ/AC/TEST/INV) are names in it, with acceptance criteria as claims and gating tests turned
  into commit obligations. No modes or determinism; relations go to the Datalog engine. Eidovra's specification is
  translated into it, and is edited only to make its behaviour mechanical (decision tables, text tables, formula blocks).
  Design and decisions: `docs/proposals/noema-lang-synthesis.md`.
- **The language laws** in `docs/agents/BRIEF.md` (hardware congruency, default-deny authority,
  determinism) apply to what Noema produces and to Noema's own model of a language. Ingested foreign code
  keeps its original semantics, and its deviations from the laws are recorded, not hidden.
