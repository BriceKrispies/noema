# Common brief for agents working on Noema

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
