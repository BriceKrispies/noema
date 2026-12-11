# Writers and cross-language translation

Status: proposal. Nothing here is built beyond what "Today" says.

## Goal

Ingest a codebase in one language and emit it in another valid language with the same behaviour, for a stated
subset of each language, without writing a whole writer per language pair.

`docs/VISION.md` already puts the meeting point in place: every unit is held at three layers, and queries and changes
that cross languages happen at layer 3 ("Three layers of representation"). Translation is then ingest in language A
down to layer 3, followed by a lowering of layer 3 into language B. For the kernel lowering, and for library model
bodies lowered generically, N languages need N ingestors and N lowerings, not N x N translators. Idiomatic library
binding does not share that saving: binding each source language's library models to each target's own libraries is
a cost per (source, target) pair, N x M ("Anatomy of a writer"). This note fixes what a writer is made of, which parts
are shared, what each target promises, and where translation stops being exact.

Naming: this note uses VISION's layer numbers. `docs/design/multi-level-ir.md` numbers the same three layers from
zero (L0 syntax = layer 1, L1 dialect = layer 2, L2 kernel = layer 3) and has no level above them; the behaviour,
system and spec views it describes are derived queries over the layers, not layers.

## Today

| Piece | Where | What it does |
|---|---|---|
| layer-1 printer | `Noema/Layer1/Model.lean` (`printNodeM`, `printFile`), `Noema/Layer1/Nsyn.lean` (`print`) | concatenates the bytes of `Token` and `Gap` nodes in source order, through `Ref` items and `Region` maps; byte-identical round trip for every NSYN file. It decides no layout and no parentheses: those are explicit nodes in the tree |
| layer-3 backends | `Noema/Backend/LeanGen.lean` (IR to Lean to native), `Noema/Wasm/Gen.lean` (IR to Wasm), `codegen/Codegen/Backend/Lower.lean` (IR to `Codegen.Code` to C) | emit an executable form of the kernel IR; no library mapping, not readable source in the target's own style |
| layer-2 emitters | `plugins/nyn` lowering NMIR to `Codegen.Code` and C; `codegen/Codegen/Spirv.lean` (the GPU kernels as SPIR-V) | built straight from layer 2, the transitional state VISION says to close |
| target model | `codegen/Codegen/Code.lean`, `docs/design/c-emitter.md` sections 3 and 10 | a first-order typed program model with one printer per target; C is built, TypeScript and Rust are mapped construct by construct (10.2) but not written |
| ingest with library models | `plugins/typescript/TypeScriptPlugin/Js*.lean`, `plugins/rust/translate` (`rust-translation.md`) | JavaScript and Rust MIR translated to kernel definitions with named refusals; JavaScript library models (dates, JSON, regular expressions, collections) checked against Node in `plugins/typescript/agreement` |
| target contract | `codegen/Codegen/Target.lean`, `docs/design/target-contract.md` (WG-6497 under WG-6288) | a target is data (supported-construct table with named refusals, hash-pinned toolchain, flags, agreement hook) plus a scan and a printer; `Target.emit` refuses by name or prints. C conforms (`Codegen.C.target`); Rust (WG-6291) and WGSL (WG-6580) are mapped in the note, not built. Only SPIR-V is generated of the GPU targets today |

So the ingest side reaches layer 3 for two languages, and the emit side reaches executable output from layer 3. What
does not exist is a writer that produces source in a target language's own idiom, with its own libraries.

## Anatomy of a writer

A writer has three parts. Only the first is shared in full.

| Part | Scope | What it does | Cost |
|---|---|---|---|
| printing a syntax tree to text | one generic printer over the layer-1 object model; one style table per language | prints any `syn.Node` tree. Nodes taken from an ingested file keep their `Gap`s and print byte for byte; freshly built nodes get their layout (indentation, spacing, line breaks, blank lines between items) from the language's style table, which is data, not code | small; the round trip already exists |
| lowering layer 3 to the target's layer 2 and 1 | per target | turns kernel definitions (functions, algebraic types, `case`, closures, fixed-width arithmetic, `perform`) into target syntax trees | the real backend |
| library mapping | per target for generic lowering; per (source, target) for idiomatic binding; shared by every program | maps kernel-level library models (strings, collections, dates, I/O, numbers to text) to the target's standard library or to an emitted shim | the largest practical cost |

The printer extension is the only new shared piece. A style table holds, per node kind: the separator before and after
each child, whether a child starts a new line, the indentation step, and where blank lines go. Ingested code that a
lowering leaves untouched keeps its original spans, as in `multi-level-ir.md` ("print only what changed").

Library mapping is the cost that decides practicality. VISION's library models ("How an ingestor is built", step 5)
are written once per source language as kernel definitions. Lowering their bodies like any other kernel code works
for every target at no extra cost, but gives non-idiomatic output (a hand-rolled date library instead of the
target's). Idiomatic output binds each model function to a target expression, with agreement evidence, and that is
per source language's models and per target: N x M. The JavaScript models in `plugins/typescript` show the scale:
dates, number formatting and regular expressions each took a file of their own on the ingest side.

## Lowerings as rules

A lowering is the inverse of `docs/design/extractors-as-rules.md`. An extractor matches a syntax pattern with a guard
and derives a fact; a lowering rule matches a layer-3 term with a guard and gives a target syntax template. Lowering
rules need compound terms, so they are written in tier 2 of `multi-level-ir.md` (the IR language), not in today's
Datalog, which has only variables, strings and numbers as terms.

```
% tier 2 (IR language): a two-way case on a Boolean-like algebraic type lowers to if/else
lower(case(S, [alt(K1, [], A), alt(K2, [], B)]), T, if_else(S1, A1, B1)) :-
  bool_like(T, K1, K2), lower(S, T, S1), lower(A, T, A1), lower(B, T, B1).
```

Rules are held in the store as objects and versioned like extractor rule files. Unlike extractor rules they decide
what shipped code means, so each new or changed lowering rule is proposed to the owner with its evidence before it is
adopted (`multi-level-ir.md`, "Self-hosting"). Each rule is checked once, not per program (below).

Language families share rule sets, with overrides per member:

| Family | Shared | Overridden per language |
|---|---|---|
| Java, C#, TypeScript, Kotlin | classes, methods, `if`/`switch`, closures as lambdas, exceptions | integer widths, nullability syntax, records versus classes, generics erasure |
| C, C++, Rust | structs, explicit integer widths, value semantics, `match`/`switch` on tags | ownership and borrowing (Rust), destructors (C++), tagged unions (C) |
| ML family (OCaml, F#, Haskell) | algebraic types, pattern matching, closures | laziness, effects, module system |

A new target is then a rule set (mostly inherited), a library mapping and a style table.

What still needs code, because rules cannot do it cheaply or correctly:

| Concern | Why it is code | Where it lives |
|---|---|---|
| name hygiene and fresh names | kernel names are content-addressed and may clash with target keywords, each other after mangling, or shadowed bindings | one generic pass over binders (`multi-level-ir.md`, "Pitfalls"), with each target's reserved words as data |
| operator precedence and parentheses | the layer-1 printer does not parenthesise; a `(` is a token like any other | a generic pass that inserts parenthesis nodes from a per-language precedence and associativity table (data) |
| structuring control flow | kernel functions are structured, but layer-2 inputs may be block graphs | the Relooper-style `Code` to `Code` pass of `c-emitter.md` section 3.3 |
| string and number literal spelling | escapes and float shortest round-trip spelling differ per language | a per-language built-in, the mirror of `literal` in extractors-as-rules |

## Target contracts and the guaranteed subset

Each target declares the fragment of layer 3 it supports (WG-6288's contract, per target). Every lowering rule is
tested once; anything outside the fragment is a named refusal with its location, never an approximation (VISION,
"Rules that follow": refuse rather than approximate). A translated module is accepted only when every definition it
reaches is inside the fragment.

The fragment comes in two tiers of translation, and a third thing that is not translation.

| Tier | Covers | How it is reproduced | Evidence |
|---|---|---|---|
| 1. rule-checked | pure computation: business rules, validation, parsers, state machines, data transforms; algebraic data; closures. Fixed-width integers with stated overflow and UTF-8 strings only for targets whose native semantics match (Rust, C), not for TypeScript or JavaScript | lowering rules alone, idiomatic output | per-rule tests plus per-function agreement; no proofs today (below) |
| 2. faithful via shims | features where languages disagree: fixed-width integers in JavaScript (`bigint` with `BigInt.asIntN`, as `c-emitter.md` 4.3 maps 64-bit ones), UTF-8 semantics on UTF-16 platforms, the source's exception model, ordered maps where iteration order is observed | a small runtime emitted with the program, once per target, plus rules that call it | agreement evidence for each shim; same behaviour, less idiomatic |
| 3. regeneration, not translation | framework-shaped code: HTTP servers, UI components, ORMs, queues | new software generated from the system and spec views (`multi-level-ir.md`, "Derived views") with the target's framework | behaviour fingerprint plus replay (`multi-level-ir.md`, "Behaviour fingerprint"); evidence, not proof |

Tier 1 is the guarantee. Tier 2 widens it at the cost of idiom. Tier 3 is outside VISION's fidelity claim: it does
not reproduce the source's meaning, so "never close enough" and "positions are behaviour" are not claimed to hold
for it. It is judged only by fingerprint and replay, and it is owned by the spec work, not by the writers. No output
of tier 3 may be presented as a translation of the original; reports name it as regenerated software.

## Effects at the host boundary

Effects in the kernel are `perform op arg` nodes with an effect id; composition keeps them at the host boundary
(VISION, "Composing and synthesising software"). Translated code keeps exactly those calls, on a capability interface
per effect family: clock, randomness, HTTP, database, file system. Each target binds the interface to its own
libraries once, in an adapter.

* An adapter is agreement-tested once per adapter and target, not per program. A program's translation adds no new
  host code.
* The authority manifest travels with the program. VISION's language laws (default-deny authority, determinism;
  `docs/agents/BRIEF.md`) apply to what Noema produces, so an emitted program can reach only the capabilities its
  source was granted, and the adapter is where that is enforced in the target.
* An effect the source used that a target has no adapter for is a named refusal for that target.
* Recording the adapter's inputs keeps state mutations reconstructable in VISION's sense ("Answering questions about
  an ingested program") across the translation.

## Where it breaks, and direction matters

Translation is not symmetric. Going toward a looser language usually works; going toward a stricter one needs
information the source never stated.

| Area | Easy direction | Hard direction | Position |
|---|---|---|---|
| ownership | Rust to a garbage-collected language: drop the ownership | TypeScript to Rust: needs ownership inference over the whole program (who owns, who borrows, when it is freed) | translation toward stricter languages stays partial; what the inference cannot place is refused, or emitted with `Rc`/`RefCell` as a tier-2 shim and marked so |
| numerics | fixed-width integers to a language that has them | JavaScript `number` to fixed-width integers or decimals | exact only with shims, or where a proven value range shows the target type holds every value |
| concurrency and memory models | none safe in general | threads to an event loop, async ordering, atomics | outside the guaranteed subset initially; VISION's determinism law counts unrecorded interleavings as not reconstructable |
| dynamic features | none | `eval`, reflection, monkey-patching, runtime code loading | named refusals; the ingest side already refuses most of them |
| floating point | same IEEE format, no contraction on both sides | rounding mode, NaN payloads, fused multiply-add, x87 extended precision, `Math.fround` on every binary32 step | exact only if the IEEE semantics are pinned in layer 3 and the writer emits them explicitly (no contraction, explicit rounding, as `c-emitter.md` does with `-ffp-contract=off`) |
| source positions as behaviour | none | stack traces, assertion messages, line macros | see below |

**Source positions.** VISION counts source positions as behaviour ("Canonical form only where proven; positions are
behaviour"). A translated program has its own lines, so any output that shows a position would change. A translation
whose observable positions (stack traces, line numbers, assertion messages with a location, line macros) would differ
from the source's is a named refusal, unless a position map makes them identical: the writer emits the map with the
program, and every place the target can show a position, its native stack traces included, reports the source
position through it. Where the target gives no hook to rewrite a position it shows, the definition is refused.

## Evidence

* **Agreement testing.** Ingest a module in A, emit it in B, run both on the same inputs and compare the outputs.
  The oracle is the source language's own toolchain, as in VISION's gates ("How an ingestor is built", step 6):
  Node for TypeScript (`plugins/typescript/agreement`), rustc for Rust, the reference machine for kernel
  definitions. The target's own toolchain compiles B; it is pinned as a tool object, as gcc is for C.
* **Inputs.** The source's own tests where they exist, generated cases at the boundaries the rules care about
  (overflow, empty collections, non-ASCII text), and recorded host traces for effectful code.
* **No proofs per lowering rule yet.** Noema has no formal semantics of any target language. The proofs it has
  (`Noema/Rewrite/Rules.lean`, `registry_sound`) are kernel to kernel: they show a rewrite preserves the meaning of
  kernel terms, and say nothing about TypeScript or Rust. So a lowering rule's evidence is its tests plus per-function
  agreement, and its evidence class says so. A proof per rule becomes possible only where a target's semantics is
  added to noema later.
* **What a report carries.** Per translated module: the tier of each definition, the rules and shims used, the
  refusals with locations, and the agreement counts. Tier-3 output is not part of a translation report.

## Build order

1. **Generic printer for fresh nodes.** Extend the layer-1 printer to trees with nodes that have no source span,
   taking layout from a per-language style table and parentheses from a precedence table. Test: a tree rebuilt from
   an ingested file's tokens with its gaps removed prints to text the language's own parser accepts and parses back
   to the same tree.
2. **A tier-1 target contract for two targets.** A pure fragment of layer 3 (algebraic types, `case`, closures,
   byte strings) lowered to TypeScript (garbage collected, float numbers) and Rust (ownership), plus fixed-width
   integers for Rust only; for TypeScript they wait for the shims of step 4. The two differ enough to test whether
   the rule sets and style tables carry the difference, and `c-emitter.md` 10.2 already maps their constructs.
3. **Round-trip agreement harness.** Ingest in A, emit in B, run both on one corpus, compare; for both directions
   between TypeScript and Rust, with the refusal census beside the agreement counts.
4. **Shims and tier 2.** `bigint` integers, UTF-8 over UTF-16, the exception model, ordered maps; then the first
   effect adapters (clock, HTTP client) behind the capability interface.
5. **Tier 3** belongs to the system-view and spec work of `multi-level-ir.md`, not to the writers, and is not
   translation. A writer only prints what that work produces.

Steps 1 to 3 already show the claim: one shared layer, two targets, N kernel lowerings instead of N x N, with the
subset each one guarantees stated as data. Idiomatic library binding stays N x M.
