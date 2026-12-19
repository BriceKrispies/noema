# Agents working on Noema

Read these before any change:

1. `docs/VISION.md` — what Noema is for and the rules that follow from it (owner's statement).
2. `docs/agents/BRIEF.md` — the working laws for agents.
3. `docs/SPEC.md` — the architecture; the Lean definitions are the formal version of it.

## Self-ingestion goal

Read [How Noema improves itself](docs/VISION.md#how-noema-improves-itself) before working on
self-ingestion (WG-7179). Noema must use its stored understanding of itself to produce a measurably
more efficient successor that retains every fundamental capability, including the ability to repeat
the process. When choosing work, explain which part of that cycle it enables and how to test it.
File counts and individual proofs measure progress toward that goal. They cannot establish it alone.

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

## Independent review of self-ingestion claims

For each stack changing self-ingestion or executable evidence, run a double-blind review
before reporting new behavior as independently verified. The coordinator owns the following steps.

1. Freeze the Git revision, ingest root, claim, independent specification, inputs and rejection
   criteria in advance. Include boundaries, negative controls and cases exercising the changed
   behavior. Record the batch SHA-256 in Workgraph before either side answers.
2. Use a built-in subagent with a fresh context (no history fork). Never delegate this review
   to an external CLI or service. Give it only anonymous specifications and inputs. Allow
   arithmetic and hashing only, with no access to shared files or previous results. Send the producer only the
   pinned calls. Neither side sees the other's answers, reasoning or identity. Keep both
   responses private until each salted commitment has been recorded in Workgraph. Ask the
   reviewer for its hash first and request its original sealed JSON only after both hashes are recorded.
3. Reveal both responses and replay the calls. Independently check exact Lean equalities against
   the original trusted Git sources in a clean build. Use `scripts/check-blind-lean.py --help`
   for supported first-order inputs. Keep private batches and answers outside the repository.
   Record the revision, scope, commitments, proof results, assumptions and disagreements.
4. A mismatch, missing case, refusal, invalid commitment or failed proof blocks the claim.
   Keep the failed batch. Investigate before starting a new round with a fresh reviewer.
   For unsupported cases mark independent verification outstanding. Never discard or replace
   a case to obtain agreement.

Report pointwise tests, source theorems, translation proofs and coverage measurements separately.
For a universal claim require a kernel-checked theorem quantifying over its stated domain and,
for translated behavior, a proof relating the actual stored program to the source. Audit axioms.
Use `python -B scripts/prove-lean-translations.py BATCH --db STORE --out NEW_DIR --allow-build`
for supported declarations in a trusted pinned revision. Retain the generated Lean file, object
extract and report alongside the review batch. Run `scripts/test-lean-translations.py` against
the built stack. A failed proof search leaves that declaration unproved. Never promote a
passing example, an unsupported function or a refused bounded call to an all-input certificate.
For acyclic natural arithmetic with calls, add `--extraction`. Check the original Lean type
and the meaning of each extracted body, exact lowering of the entire dependency closure,
and execution of the linked objects. Scope this result to the pinned declarations and
objects. The extractor itself runs as metaprogram code.
For an edit, check the original obligations and live dependencies as well as the new result.
An agreeing reviewer, unchanged closed value or higher coverage cannot authorize an edit.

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
