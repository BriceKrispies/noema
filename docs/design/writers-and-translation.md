# Writers and cross-language translation

Status: proposal. Nothing here is built beyond what "Today" says.

## Goal

Ingest a codebase in one language and emit it in another valid language with the same behaviour, for a stated
subset of each language, without writing a whole writer per language pair.

`docs/VISION.md` already puts the meeting point in place: every unit is held at three layers, and queries and changes
that cross languages happen at layer 3 ("Three layers of representation"). Translation is then ingest in language A
down to layer 3, followed by a lowering of layer 3 into language B. N languages need N ingestors and N lowerings, not
N x N translators. This note fixes what a writer is made of, which parts are shared, what each target promises, and
where translation stops being exact.

Two naming schemes meet here. VISION's layers 1 to 3 are the stored representations (lossless syntax, the language's
dialect, the shared kernel). `docs/design/multi-level-ir.md` refines them into L0 to L5, where L3 to L5 are derived
views (behaviour, system, spec). This note says "layer" for VISION's and "L" for the refinement.

## Today

| Piece | Where | What it does |
|---|---|---|
| layer-1 printer | `Noema/Layer1/Model.lean` (`printNodeM`, `printFile`), `Noema/Layer1/Nsyn.lean` (`print`) | concatenates the bytes of `Token` and `Gap` nodes in source order, through `Ref` items and `Region` maps; byte-identical round trip for every NSYN file. It decides no layout and no parentheses: those are explicit nodes in the tree |
| layer-3 backends | `Noema/Backend/LeanGen.lean` (IR to Lean to native), `Noema/Wasm/Gen.lean` (IR to Wasm), `codegen/Codegen/Backend/Lower.lean` (IR to `Codegen.Code` to C) | emit an executable form of the kernel IR; no library mapping, not readable source in the target's own style |
| layer-2 emitters | `plugins/nyn` lowering NMIR to `Codegen.Code` and C; `codegen/Codegen/Spirv.lean` (the GPU kernels as SPIR-V) | built straight from layer 2, the transitional state VISION says to close |
| target model | `codegen/Codegen/Code.lean`, `docs/design/c-emitter.md` sections 3 and 10 | a first-order typed program model with one printer per target; C is built, TypeScript and Rust are mapped construct by construct (10.2) but not written |
| ingest with library models | `plugins/typescript/TypeScriptPlugin/Js*.lean`, `plugins/rust/translate` (`rust-translation.md`) | JavaScript and Rust MIR translated to kernel definitions with named refusals; JavaScript library models (dates, JSON, regular expressions, collections) checked against Node in `plugins/typescript/agreement` |
| target contract | WG-6288, WG-6291 (`docs/agents/BRIEF.md`) | named as the one contract targets plug into; no code yet. WGSL appears in VISION as a target, but only SPIR-V is generated today |

So the ingest side reaches layer 3 for two languages, and the emit side reaches executable output from layer 3. What
does not exist is a writer that produces source in a target language's own idiom, with its own libraries.

## Anatomy of a writer

A writer has three parts. Only the first is shared in full.

| Part | Scope | What it does | Cost |
|---|---|---|---|
| printing a syntax tree to text | one generic printer over the layer-1 object model; one style table per language | prints any `syn.Node` tree. Nodes taken from an ingested file keep their `Gap`s and print byte for byte; freshly built nodes get their layout (indentation, spacing, line breaks, blank lines between items) from the language's style table, which is data, not code | small; the round trip already exists |
| lowering layer 3 to the target's layer 2 and 1 | per target | turns kernel definitions (functions, algebraic types, `case`, closures, fixed-width arithmetic, `perform`) into target syntax trees | the real backend |
| library mapping | per target, shared by every program | maps kernel-level library models (strings, collections, dates, I/O, numbers to text) to the target's standard library or to an emitted shim | the largest practical cost |

The printer extension is the only new shared piece. A style table holds, per node kind: the separator before and after
each child, whether a child starts a new line, the indentation step, and where blank lines go. Ingested code that a
lowering leaves untouched keeps its original spans, as in `multi-level-ir.md` ("print only what changed").

Library mapping is the cost that decides practicality. VISION's library models ("How an ingestor is built", step 5)
are written once per source language; a writer needs the reverse for each target: each model function bound to a
target expression, with agreement evidence. The JavaScript models in `plugins/typescript` show the scale: dates,
number formatting and regular expressions each took a file of their own on the ingest side.

## Lowerings as rules

A lowering is the inverse of `docs/design/extractors-as-rules.md`. An extractor matches a syntax pattern with a guard
and derives a fact; a lowering rule matches a layer-3 term with a guard and gives a target syntax template.

```
% a two-way case on a Boolean-like algebraic type lowers to if/else
lower(case(S, [alt(K1, [], A), alt(K2, [], B)]), T, if_else(S', A', B')) :-
  bool_like(T, K1, K2), lower(S, T, S'), lower(A, T, A'), lower(B, T, B').
```

Rules are held in the store as objects and versioned like extractor rule files. Each rule is checked once, not per
program (below).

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
proved or tested once; anything outside the fragment is a named refusal with its location, never an approximation
(VISION, "Rules that follow": refuse rather than approximate). A translated module is accepted only when every
definition it reaches is inside the fragment.

The fragment comes in three tiers.

| Tier | Covers | How it is reproduced | Evidence |
|---|---|---|---|
| 1. proven | pure computation: business rules, validation, parsers, state machines, data transforms; algebraic data; closures; fixed-width integers with stated overflow; byte and UTF-8 strings | lowering rules alone, idiomatic output | a proof per rule where the kernel semantics allow, plus per-function agreement |
| 2. faithful via shims | features where languages disagree: 64-bit integers in JavaScript (`bigint` with `BigInt.asIntN`, as `c-emitter.md` 4.3 maps them), UTF-8 semantics on UTF-16 platforms, the source's exception model, ordered maps where iteration order is observed | a small runtime emitted with the program, once per target, plus rules that call it | agreement evidence for each shim; same behaviour, less idiomatic |
| 3. system level | framework-shaped code: HTTP servers, UI components, ORMs, queues | no counterpart in the target; raised to L4 (`multi-level-ir.md`, "The levels") and regenerated with the target's framework | behaviour fingerprint plus replay (`multi-level-ir.md`, "Behaviour fingerprint"); evidence, not proof |

Tier 1 is the guarantee. Tier 2 widens it at the cost of idiom. Tier 3 is regeneration, not translation, and is
stated as such in every report.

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
| floating point | same IEEE format, no contraction on both sides | rounding mode, NaN payloads, fused multiply-add, x87 extended precision, `Math.fround` on every binary32 step | provable only if the IEEE semantics are pinned in layer 3 and the writer emits them explicitly (no contraction, explicit rounding, as `c-emitter.md` does with `-ffp-contract=off`) |
| source positions as behaviour | none | stack traces, assertion messages, line macros | see below |

**Source positions.** VISION counts source positions as behaviour ("Canonical form only where proven; positions are
behaviour"). A translated program has its own lines, so any output that shows a position would change. Two options,
chosen per program:

* the default: a definition whose behaviour reads a position (a line macro, an assertion message with a location,
  a stack trace a test checks) is refused for translation;
* where the observation is a printed position only, the writer emits a position map with the program and the shim
  that formats positions reports the source position through it. Native stack traces of the target are then not
  claimed to match, and the report says so.

## Evidence

* **Agreement testing.** Ingest a module in A, emit it in B, run both on the same inputs and compare the outputs.
  The oracle is the source language's own toolchain, as in VISION's gates ("How an ingestor is built", step 6):
  Node for TypeScript (`plugins/typescript/agreement`), rustc for Rust, the reference machine for kernel
  definitions. The target's own toolchain compiles B; it is pinned as a tool object, as gcc is for C.
* **Inputs.** The source's own tests where they exist, generated cases at the boundaries the rules care about
  (overflow, empty collections, non-ASCII text), and recorded host traces for effectful code.
* **Proofs per lowering rule** where the kernel semantics of both sides allow it: a rule is shown to preserve the
  meaning of its layer-3 pattern, once, in the way `Noema/Rewrite/Rules.lean` carries a soundness theorem per
  rewrite. A rule whose target semantics are not modelled in the kernel is tested, and its evidence class says so.
* **What a report carries.** Per translated module: the tier of each definition, the rules and shims used, the
  refusals with locations, and the agreement counts. A tier-3 part is reported as regenerated.

## Build order

1. **Generic printer for fresh nodes.** Extend the layer-1 printer to trees with nodes that have no source span,
   taking layout from a per-language style table and parentheses from a precedence table. Test: a tree rebuilt from
   an ingested file's tokens with its gaps removed prints to text the language's own parser accepts and parses back
   to the same tree.
2. **A tier-1 target contract for two targets.** A pure fragment of layer 3 (algebraic types, `case`, closures,
   fixed-width integers, byte strings) lowered to TypeScript (garbage collected, float numbers) and Rust (ownership,
   fixed-width integers). They differ enough to test whether the rule sets and style tables carry the difference,
   and `c-emitter.md` 10.2 already maps their constructs.
3. **Round-trip agreement harness.** Ingest in A, emit in B, run both on one corpus, compare; for both directions
   between TypeScript and Rust, with the refusal census beside the agreement counts.
4. **Shims and tier 2.** `bigint` integers, UTF-8 over UTF-16, the exception model, ordered maps; then the first
   effect adapters (clock, HTTP client) behind the capability interface.
5. **Tier 3** belongs to the L4 and spec work of `multi-level-ir.md`, not to the writers. A writer only consumes what
   that work lowers.

Steps 1 to 3 already show the claim: one shared layer, two targets, N lowerings instead of N x N, with the subset
each one guarantees stated as data.
