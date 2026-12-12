# Agents working on Noema

Read these before any change:

1. `docs/VISION.md` — what Noema is for and the rules that follow from it (owner's statement).
2. `docs/agents/BRIEF.md` — the working laws for agents.
3. `docs/SPEC.md` — the architecture; the Lean definitions are the formal version of it.

## The Noema language

**Read `docs/noema-lang.md` first**: the language card, at most 1,000 words, with every Tier 1 clause form and a checked example
of each. Its tables and `docs/noema-lang-reference.md` are generated from the code (`lake exe noema-docs --write`; plain
`lake exe noema-docs` fails on any drift), so they are never stale. The rest, in reading order, is the detail.

Noema has its own small Prolog-style language, also called Noema, for writing programs and specifications
straight into the store (owner decision, recorded in `docs/VISION.md`). Its specification, in reading order:

1. `docs/proposals/noema-lang-synthesis.md` — the adopted design and the owner's decisions on it
   (`noema-lang-a.md`, `-b.md` and `-c.md` beside it are the proposals it was synthesised from).
2. `docs/design/noema-lang-tier0.md` — Tier 0: the canonical clause form of every layer-3 object.
3. `docs/design/noema-lang-tier1.md` — Tier 1: readable sugar, spec ids (REQ/AC/TEST/INV), gates and holes.

The implementation is `Noema/Lang/` (the Lean definitions are the formal version), the command is
`noema-lang` (`NoemaShell/LangMain.lean`: `check`, `fmt`, `commit`, `show`, `gates`, `holes`), the tests are
`NoemaTests/LangTest.lean`, and worked examples are in `examples/noema-lang/`.

## When a decision is ambiguous

If a design or implementation decision is ambiguous (the task, the code and these documents allow more than
one reading), check `docs/VISION.md` first and follow it where it answers the question. If it does not
answer it, do not guess: stop on that point and bring it to the owner, stating the question, the options and
your recommendation. Record the owner's answer where it belongs (`docs/VISION.md` for direction, the
Workgraph task for the decision).

Workgraph holds the status of all work; refer to work only by its Workgraph key.

## Run journal: where to look when something goes wrong

Every Noema run is recorded by default in the run journal (`docs/telemetry.md`, WG-6760).

- Where: `%LOCALAPPDATA%\Noema\runs\<run-id>\` (`NOEMA_RUNS_DIR` overrides the folder; `NOEMA_JOURNAL=off` disables recording).
- Retention: the newest 10 run folders are kept (`NOEMA_RUNS_KEEP` changes this). A live run is never deleted.
- What a folder holds: one `NN-<process>.jsonl` per process (spans with timings, counters, memory gauges every 100 ms,
  peaks) and `run.json` (command line, cwd, start and end, exit code, peak working set and private bytes per process,
  and whether the run was killed).
- Commands: `noema runs list` (newest first, with status and peak memory), `noema runs show ID` (the profile of that run),
  `noema runs path` (the folder).
- The schema is in `docs/telemetry.md`.

When a run fails, hangs, is slow, or is killed for memory, read its journal entry (`noema runs list`, then
`noema runs show ID`) before re-running anything.
