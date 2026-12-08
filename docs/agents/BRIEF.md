# Common brief for agents working on Noema

Vision (owner, docs/VISION.md): point Noema at any codebase, ingest every language in it, reproduce the
same codebase (source bytes and build outputs), and query and change both the code and the languages
themselves through Noema. Read docs/VISION.md before designing ingestion, the core's primitives or a
plugin; its rules (never change ingested source to suit an ingestor, whole codebases, refuse rather than
approximate) bind every change.

Ambiguous decisions: when the task, the code and the docs allow more than one reading, check
docs/VISION.md first and follow it where it answers the question. Where it does not, do not guess: stop on
that point and bring it to the owner with the question, the options and a recommendation (AGENTS.md).

Where Noema is heading (owner goal, WG-6287): because Noema owns the semantics of its programs, an
agent should be able to build whatever is asked, for example a full-stack web platform: a pure
functional TypeScript/JavaScript frontend with semantic HTML, ARIA and modern CSS, talking to a Rust
backend with its own actor model. The agent writes Noema definitions through Noema's API
(transactions, checks, proofs; never by editing the SQLite store directly), and Noema emits every file.
The guarantees come from the single source: shared types and API contracts checked end to end,
default-deny authority across every part, accessibility checked on typed HTML, and per-target agreement
with the reference machine. Consequences for every change:
- the core stays general (no target-, language- or application-specific code); targets, source
  languages and document models are plugins over one target contract (WG-6288);
- every emitted target needs agreement evidence, and every foreign runtime it relies on goes in the
  trusted base;
- the milestones, in dependency order, are WG-6287's children; the nyn port (WG-6230) runs alongside
  as the proof that Noema carries a real, large program.

Second goal (owner, WG-6295): Noema is also a games systems programming language with the GPU, like
nyn but general, for production-quality games: every frame on time (no collector pauses, predictable
memory), fast native code, GPU shaders and host interface as general capabilities with types shared by
CPU and GPU, incremental builds and hot reload, source-level tools, a standalone shipped executable,
deterministic replay. Milestones are WG-6295's children; both goals share the target contract (WG-6288).

Naming work: refer to work only by its Workgraph key (WG-1234) with a short title, in reports,
commits, docs and task titles. Do not number phases or milestones (no "P3", "G1-G3", "F2", "M4") and do
not invent letter codes: when work splits, it becomes child tasks of a parent whose title says what it
delivers.

Language law: hardware congruency (owner, WG-6305..6307). The language's design pushes programs to use
the CPU and GPU fully, without the programmer arranging it:
- there are no threads, locks or shared mutable state in the language; parallelism follows from the
  program's shape, and the audit checks that no such construct exists;
- bulk data is handled with data-parallel operations (map, reduce, scan, scatter, gather, filter);
  a large sequential loop where a parallel form exists is flagged;
- the compiler, not the programmer, places pure data-parallel work on the GPU, SIMD lanes or CPU
  threads, using a cost model, and every placement agrees with the reference machine; data defaults to
  hardware-friendly layouts (structure of arrays);
- concurrent effects go through structured tasks or actors with ordering in their types;
- results are deterministic: reductions use a fixed tree order, so outputs are byte-identical at any
  thread count and on any target.
What is proved: no data races (no shared mutable state; in-place reuse only under unique ownership),
schedule independence (any parallel order equals sequential evaluation), and a work/span cost
semantics with a scheduling bound (time on P processors <= W/P + S). What is measured, every round:
how well the hardware is used (core, SIMD and GPU occupancy per frame). Any case where hand-written
concurrency would be wanted is a design flaw, filed as below.

Problems are design flaws (owner rule): Noema's whole design is open to change, kernel, code model,
runtime and authority model included. Any problem found (a crash, slowness, an awkward workaround, a
recurring kind of bug, a smell) is first asked "what in Noema's design allowed this?" and fixed there,
not patched where it surfaced; file it with the tag `design-flaw`. What never gives way is what the
product delivers: render quality, resolution, accuracy, frame rate, features, golden outputs, proofs
and acceptance criteria are fixed targets. Running out of memory is fixed in the memory model or the
generated code, never by drawing a smaller scene. A redesign states the flaw, why it is in the design
and not only the code, and why the fix keeps the quality. Large one-way changes (the kernel, the
authority model, owner decisions) are proposed to the owner with that evidence before they are made.

Read first: `docs/SPEC.md` (authoritative architecture), then the kernel:
`Noema/Core/Syntax.lean`, `Typing.lean`, `Machine.lean`, `Safety.lean`,
`Noema/Graph/Object.lean`. Build on these definitions; never introduce a
parallel model of types, expressions, values, programs or snapshots.

Rules
- Lean 4 v4.36.0, no Mathlib. `lake build Noema` must pass (warnings are errors).
  You MAY run `lake build` (and `lake env lean <file>` for `#print axioms` /
  `#eval` checks) in your own worktree. Do NOT run long test suites, benchmarks
  or anything that loads the machine for long; the coordinator runs tests on the stack.
- No `sorry`, `admit`, `axiom`, `unsafe`, `partial`, `implemented_by`, `@[extern]`,
  `IO` inside `Noema.*`. I/O exists only in `NoemaShell.*`.
- Do not weaken a theorem to make it provable. If something cannot be proven,
  leave it out and report it; never state it as done.
- Do not edit `Noema/Core/*.lean` or `Noema/Graph/Object.lean` unless your task says so.
  If you genuinely need a kernel change, stop and report it instead.
- Register new modules by adding `import` lines to `Noema.lean` (or
  `NoemaShell.lean`), nothing else in those files.
- Record every exported guarantee in `manifest/theorems.d/<TASK-KEY>.json`:
  a JSON array of objects `{ "id": "Noema.foo_bar", "statement": "...",
  "intent": "...", "module": "Noema.X.Y", "depends_on": ["..."],
  "assumptions": ["..."], "status": "proven" }`.
  Also write `manifest/capabilities.d/<TASK-KEY>.json`: an array of
  `{ "capability": "...", "status": "implemented|partial|missing",
  "modules": [...], "limitations": ["..."] }`.
- Useful proof patterns already in the repo: mutual structural recursion for
  nested inductives (see `Ty.eq_of_beq`, `HasType.substTy`); `Forall2`;
  `generalize` before `cases` on indexed relations (`ValTy.arrow_inv`).
- Check axioms of your main theorems with a scratch file
  (`import Noema` + `#print axioms X`, via `lake env lean file.lean`):
  only `propext`, `Classical.choice`, `Quot.sound` are allowed. Put scratch files
  outside the repository.
- Commit on your worktree branch with a plain imperative message ending with
  the trailer line `Task-ID: <TASK-KEY>`. No mention of AI, Claude, models or
  tools anywhere in commits. Do not push. Do not merge.
- Final report: what was built (files), theorem names, what is not done and why,
  and the commit hash.

Lessons from earlier merges
- Top-level names in namespace `Noema` must be unique across the library:
  parallel modules collided on `Noema.Event` and `Noema.Verdict`. Before
  introducing a short generic name (Event, Result, Verdict, State, Config...),
  either put it in a sub-namespace (`Noema.Rev.Event`) or grep the repo.
- Never `deriving Repr` (or other derived instances that recurse) on nested
  inductives (types containing `List Self`): Lean generates them `partial`,
  which `noema-audit` rejects. Write a structural `fmt` function instead (see
  `Ty.fmt`, `Value.fmt`).
- Never use `!` accessors (`xs[i]!`, `get!`, `set!`): they panic; use `?`/`getD`.
- Run `lake exe noemaaudit` before committing; it must report no violations.
- Bash heredocs in the agent shell collapse `\` to `\`: write files containing
  backslashes with the file-writing tool, not heredocs.

Test budget (WG-6266, WG-6324)
- There is one test run: `scripts/test.sh`. It has no other mode (no `--full`, no `--valley`). It
  builds the test executables, runs every test in two lanes, prints each exe's wall time and the total,
  and fails if any test fails or the total exceeds the 60 s cap. The build and the cache warm-up steps
  are not timed.
- Agents never run the test run themselves (see the rules above); the coordinator runs
  `scripts/test.sh` on the stack. `scripts/merge-branch.sh` only builds and audits.
- Heavy checks that cannot fit the budget are coordinator checks, not tests: the bootstrap fixpoint
  and the whole-valley emission run with `scripts/cstage.sh` (docs/design/c-emitter.md, section 11.4).
- Each rule keeps at least one test that can fail for it. A new test replaces or merges with an old
  one that checks the same rule. Do not add a test beside an existing one for the same rule; extend
  the old one or fold both into one. A test that repeats another rule is deleted, not kept behind a flag.
- Sweeps are sampled by a fixed rule, never the full product in the suite. The sample keeps the edge
  classes (bit-exact float vectors, integer boundaries, NaN classes, out-of-bounds offsets) in both
  operand positions. Random sampling uses a fixed seed.
- Each sandboxed Lean launch (an evidence fixture, or a primitive attested through `lean`) costs
  several seconds, mostly importing the Noema oleans. Fixtures without their own limits share one
  Lean process; fixtures with their own limits (only the timeout fixture) take a process, which runs
  beside the shared one. A test that submits several proofs (the primitive test) checks them all up
  front in one process (`ProofCheck.checkMany`); the hooks under test then answer from the verdict cache.
- Independent sandboxed runs inside one test run side by side (one task each) and are reported in
  order: the tool, container, gcc and native tests do. A test's wall time is its slowest run, not the sum.
  The C backend corpus is four batches. gcc -O2 over the 240 KB runtime alone takes about 8 s, so the compiled
  batches are cached (WG-6610): `PinnedGcc.compileC ... (cache := ...)` keeps the executable and linker map
  under `out/cbackend-cache/<sha256 of the pinned tool object and the C text>`, `noema-cbackend-test --warm`
  (the untimed step of `scripts/test.sh`) fills it, and the timed run hits it (the byte check and both
  sandboxed runs still happen). Any change of the backend, runtime, flags or compiler is a miss and compiles.
  Removed or moved by WG-6610: no test was removed; the compile of the C backend batches moved from the timed
  run to the warm-up; the gcc test's refusals (3a, 3b) and the tree run overlap the compiles, the container
  test's `imageMissing` check overlaps the clang run, the gcc tree probe sleeps 250 ms (was 700 ms) under a
  1.5 s wall limit (was 3 s); the gate test moved to lane A of `scripts/test.sh`. `noema-filemeta-test` (lane A) and `noema-startup-test` (lane B) joined the lanes (WG-6519 security fixtures); each compiles the C runtime with one driver, so each caches its compile in `out/cbackend-cache` and has a `--warm` mode run by the untimed step.
- Many generated programs are compiled as one translation unit with one case dispatcher, and run once
  per build variant (`noema-cbackend-test`). Each case is still compared individually with the
  reference machine and named on failure. One gcc compile and one sandboxed run per variant; a sandboxed
  run costs about a second whatever it runs.
