# Ledger WG-6789, branch fw4: decisions taken while reviewing the formalisation of ANI-1, ARCH-1, ART-1, AUTO-1, DATA-1 and DOM-1

Each row: criterion, the readings, the choice, the text that decided it. Owner decisions are in ADR-1177.

## Owner decisions (2026-12-12, ADR-1177)

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-ARCH-020.2 | 72 or 73 variants | 73 (5 ARCH + 68 others); AC-ARCH-020.2 and ADR-0020 corrected | architecture/commands.md section 1 enum lists 73; REQ-ARCH-020; tests.md TEST-ARCH-021 method |
| AC-ARCH-125.1 | two or three registries | three, incl. `POST_TRANSITION_STEPS`; REQ-ARCH-125, AC and TEST-ARCH-130 corrected | architecture/transition.md section 2.5, ADR-0127 |
| AC-ART-017.2 | clamp or no clamp in `su` | `min(65535, ...)` added to the criterion | materials-patterns.md lines 402-403 and 427 |
| AC-ART-022.3 | BufferMismatch or BufferTooLarge first | side above 16384 gives BufferMismatch, checked first; errors.md corrected | constraints-metrics.md lines 272-275 and 354-356 |
| AC-ART-013.1 | new code for `far_q > near_q` | no new code: existing `err:artdir.atmosphere_invalid` already names it | errors.md line 26, AC-ART-008.1 |
| INV-DATA-023 | frame index base 0 or 1 | 0-based, `last < frame_count` | owner decision |

## Reversible decisions adopted from the review recommendations

| Id | Readings | Choice | Text |
|---|---|---|---|
| AC-ARCH-011.1, AC-ARCH-014.1 | start from `AppState::initial` or any generated state | from `AppState::initial` of a generated `RuntimeStartup`; the range S1-S22 is stale, S23 exists, so S1-S23 | state-model.md section 2.1 (S23); TEST-ARCH-012 method amended |
| INV-ARCH-005 | every `DerivedStore` value, or stores reached by operations | reached from `derived_store.initial` | the sum equality is an operation invariant; statement amended |
| AC-ARCH-002.1 | section 3.1-3.3 only, or with universal edges | with the universal edges of section 3.5 | archlint.md section 3 rule ARCH-LINT-020 |
| AC-ARCH-003.1 | normal closure only, or normal and dev | normal and dev | archlint.md section 3 rule ARCH-LINT-021; crate-graph section 3.4 |
| AC-ARCH-030.1 | which `discard_scratch` | not constrained; the block fixes only `confirmed = true` as the text does | persistence/commands-project-document.md payload |
| AC-ARCH-091.3 | 100 varied cases, or one scenario 100 times | 100 generated `Compile` jobs of the stated sizes (`sampled`) | the criterion fixes budget 4096 and output 8192 only |
| AC-ARCH-161.1 | right-holder gets the effects, or refusal absent | both: not refused and the effects returned; `sampled_each` over the two modes, 300 each | the criterion "the same envelopes apply" |
| AC-ARCH-068.1 | clause about native and browser | satisfied by the one definition of `effect_kind`; the cross-build check is TEST-ARCH-131 / AC-ARCH-046.1 | architecture/tests.md TEST-ARCH-131 |
| AC-ANI-028.1 | exclude `-0.0` or not | `R = -0.0` gives `+0.0`, stated in prose and block; every other R is bit-identical | blending.md line 163 definition `R + w*(L-D)` |
| AC-ANI-028.2 | unit inputs or any finite quaternion | random unit R, L, D | the norm claim only holds for unit inputs |
| AC-ANI-027.3 | unclamped equals the formula, or overshoot exists | each unclamped Scalar and Vec3 output equals the unclamped formula of curves.md 2.3 | only this reading is a formal statement |
| AC-DOM-010.2, AC-DATA-008.1 | 1000 per kind | `sampled_each(gen.DocumentOfKind, 1000)` over the ten kinds | ADR-1176 per-stratum form |
| AC-DATA-029.7 | `\== Err` | `not_err(..., "anim.in_use")` | ADR-1176 |

## Resolved in the first review pass (text that answered the question)

AC-ANI-019.1 (curves.md lines 99, 133), 011.2 (explicit range 0..=4000), 012.1 (Once, D = 1000, deduced; confirm), 051.2 (36 cases, not 64), 002.2 (anim-commands tables), 025.1 (clip-commands.md lines 697, 819), 049.1, 053.1, INV-ANI-015 (AC-ANI-046.3); AC-ARCH-091.2 (incremental-computation 2 steps 3-4), 164.1 (400 cases), 129.1 (TEST-ARCH-139: 800), INV-ARCH-012 (reachable from initial); AC-ART-016.1, 017.7 with 035.1, 008.2, 009.2; AC-DATA-037.1 (project-document.md line 214), 012.2, 017.1, 019.2, 001.4, 001.5, 001.7, 032.2, 007.1, 022.2 (KeepIds, project-document.md line 720), 023.3, INV-DATA-015 (references.md lines 93-106); AC-DOM-011.2, 011.3, 010.2.

## Kept as questions (the spec does not decide, or a fixture value would be guessed)

- Missing WL-/HW- ids: spec/performance defines no workload for wake latency, job completion, state-machine step or sprite-count bounds. AC-ARCH-063.2, 073.1 to 073.3; AC-ANI-040.1, 042.1, 042.5, 043.6, 013.4, 015.2, 015.3. Not named, so no id is invented.
- Fixtures and "admitted": AC-ANI-054.1 to 054.7, 034.1, 035.1, 031.1, 020.2, 027.4, 029.1.
- Permutation count: AC-ARCH-050.2, 066.2. Second path for determinism: AC-DOM-002.1, AC-ART-022.4, AC-ARCH-165.1. Pair count: AC-DATA-001.6. Others in ART (003.4, 006.1, 017.2 to 017.6, 027.1, 028.2, 014.1, INV-ART-011) need a fixture, a tolerance or a REN criterion.
