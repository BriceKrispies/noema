# Spec prose audit

This audit was run against master `bd5fcfd` on 2026-12-13. It measures how much of the spec is prose, which kinds of prose there are, and which claims nothing checks.

Owner decision on the outcome: no free prose stays. Each prose item is either made formal in Noema's store or deleted if it is not a requirement. WG-6946 moves the spec into the store, and WG-6948 pilots prose-to-checks on the core workflow.

## Files

| File | What it is |
|---|---|
| `extract.py` | Extracts every piece of text outside code fences in `spec/**/*.md` into `paragraphs.jsonl` (id, file, line, hint, text), plus 12 batches of roughly equal size. The output is about 24 MB, so it is not committed. Regenerate it with `python -I docs/prose-audit/extract.py . <outdir>`. |
| `BRIEF.md` | The classification brief the Haiku agents followed, including the class definitions. |
| `merged.tsv` | The classification of all 35,292 non-heading items. `spec/traceability/` is excluded. Columns: id, file, line, area, hint, chars, class, backing, formalizable, note. |
| `measure.py` | Mechanical measures: prose size, acceptance criteria with formal blocks, free-standing claims. It writes `free-claims.tsv`. Run it with `python -I docs/prose-audit/measure.py . <outdir>/paragraphs.jsonl docs/prose-audit/merged.tsv`. |
| `free-claims.tsv` | The 9,910 behaviour, interaction and constraint items that sit outside any REQ/AC/TEST/ADR/INV/DEF record. |
| `pilot-claims.tsv` | The 613 free-standing claims in the core-workflow files, which are WG-6948's input. |

## Size

| Measure | Amount |
|---|---|
| Prose lines (non-blank, headings excluded) | 134,166 |
|   of which table rows | 38,633 |
| Prose words | 2,380,506 |
| Headings | 26,466 |
| Formal code blocks, for comparison | about 87,700 lines |
| Emitted Rust, for comparison (40 crates, app roots only) | 284,323 lines |

These figures include `spec/traceability/`, which the classification left out.

## Classification

Twelve Haiku agents classified the items, each working on one batch.

| Class | Items | Text (MB) |
|---|---|---|
| behaviour | 9,622 | 5.11 |
| criterion | 7,206 | 2.38 |
| navigation | 4,589 | 0.84 |
| constraint | 3,831 | 1.50 |
| process | 2,926 | 1.29 |
| mapping | 2,850 | 2.22 |
| definition | 2,660 | 1.28 |
| rationale | 602 | 0.27 |
| interaction | 474 | 0.28 |
| layout | 317 | 0.14 |
| example | 215 | 0.20 |

A spot check of about 30 items agreed with the class labels.

**Do not use the `backing` column.** Each batch used its own convention for it. Take the same kind of text, `- **Criterion:**` items: one batch marked 99% of them formal, another 100% partial, another 86% none. The agents judged each paragraph alone, without the formal block that follows it. `measure.py` measures backing mechanically instead, and its figures are the ones below.

## Findings

1. **Acceptance criteria are already formal.**
   - 5,417 of the 5,614 AC sections (96%) contain a `formal`, `test` or `noema` block. In the core-workflow files the figure is 400 of 400.
   - The 197 prose-only criteria are concentrated in animation (77 of 179), rigging, architecture and art direction.
   - **They are not evaluated, only translated and type-checked** (WG-6948). `translate.py` turns a `formal` block into a `property` with a named evidence stand-in, and a `test` block into `holds(ref($test.<id>))` where the test is `hole(bool, "test.run:<kind>")`. `check` type-checks; `roots-check` only shows the app roots reach no hole. Nothing found samples generators or runs evidence. So these 5,417 criteria are stated claims, not proof yet.
2. **About a third of the prose is semi-structured records** rather than free text:
   - Statement: 3,343
   - Criterion: 5,609
   - Verifies/Method: 3,335
   - other fields: 4,060

   These records map directly onto typed records in the store.
3. **821 decision tables are plain markdown pipe tables** (`| # | When | Outcome | Ref |`). They are not inside code fences. This is formal content that the translator already reads.
4. **9,910 claims sit outside any record.** That is 6,993 behaviour, 2,467 constraint and 450 interaction items, under ordinary headings such as panel "Controls", "Selection" and "Keyboard" sections, tool behaviour sections and persistence algorithms.
   - Nothing ties them to a definition or a check. The layer-row click bug (WG-6947) was one of them.
   - 613 of them are in core-workflow files.
   - 153 are state/event tables: gesture state machines such as `editor/pixel-editor/tools/navigation-picking.md`, and menu and shortcut binding tables. They are formal in shape but are not translated, so they are candidates for native constructs.
5. **Families of uncovered or partly covered claims** were found by keyword match on note and text, so one item can count in several:
   - ordering and priority rules
   - limits and bounds
   - errors and refusals
   - keyboard bindings (577 marked uncovered)
   - layout and visual details
   - persistence, crash recovery and GC
   - undo and history
   - performance
   - concurrency
   - pointer gestures
   - determinism
   - accessibility
6. **Areas with the most uncovered claims** were physics, animation, collaboration, domain and persistence. This ranking comes from the Haiku labels, so treat it as indicative.

## Defects found along the way

- `data-model/limits.md` says there are 16 component variants. `components.md`, `validation.md` and `serialization.md` say 19.
- Stray reviewer text `- **Test:** ?` appears in `frontend/panels/brushes.md` and `frontend/panels/common-requirements.md`.
- Several persistence algorithms exist only as prose: replay steps, transaction atomicity across state and store, GC mark and sweep, and compaction.
- Core guarantees in `architecture/transition.md` exist only as prose:
  - a transition never panics
  - `Err` leaves the state unchanged
  - a transaction applies all of its parts or none
  - dry run equals execute

## What follows

- **WG-6948** splits each free-standing claim, starting with `pilot-claims.tsv`. Each claim becomes a record with one check, or is deleted if it is not a requirement. Deletions are listed for review.
- **WG-6946** stores the spec in Noema as native definitions and typed records. It adds native constructs for decision tables, state machines and binding tables, and a census of prose words against formal definitions per area. The baseline is 2,380,506 words and the target is 0 free prose. Landing will refuse new free prose.
