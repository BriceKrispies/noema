# Product requirements

Owner: PRD (`requirements/`). This directory states the product-level obligations of the Eidovra specification. Each REQ-PRD is one distinct obligation of the source brief (`requirements/source-brief.md`). Each one names, in its `Realised by` field, the area requirements (REQ-<AREA>-NNN) that realise it, and at least one acceptance criterion (AC-PRD) whose check is measurable.

The product requirements are split across these files, each under 30 KB:

| File | REQ-PRD range | Brief sections |
|---|---|---|
| `product-foundations.md` | REQ-PRD-001 to REQ-PRD-015 | 1, 2, 3, 5 |
| `product-synthesis-render.md` | REQ-PRD-016 to REQ-PRD-030 | 6, 7 |
| `product-pixel-editor-editing.md` | REQ-PRD-031 to REQ-PRD-046 | 8, 9 |
| `product-rig-physics-anim.md` | REQ-PRD-047 to REQ-PRD-060 | 10, 11, 12 |
| `product-environment-frontend.md` | REQ-PRD-061 to REQ-PRD-082 | 13, 14 |
| `product-surfaces-export.md` | REQ-PRD-083 to REQ-PRD-099 | 15, 16 |
| `product-platform-quality.md` | REQ-PRD-100 to REQ-PRD-124 | 4, 17, 18, 19, 20, 21, 22, 23, 24 |

Brief sections 4, 22, 23 and 24 are specification-process obligations. They are stated as product requirements with inspection as their verification method, because they are document obligations. Inspection is used for no behavioural requirement.

## Coverage of the source brief

Every numbered brief section maps to at least one REQ-PRD below. Brief subsections are listed under their parent section.

| Brief section | REQ-PRD ids |
|---|---|
| 1 Objective | REQ-PRD-001, REQ-PRD-010, REQ-PRD-012 |
| 2 Non-negotiable technical requirements | REQ-PRD-002, REQ-PRD-003, REQ-PRD-004 |
| 2 Purely functional architecture | REQ-PRD-005, REQ-PRD-006, REQ-PRD-007, REQ-PRD-008 |
| 3 Fundamental design philosophy | REQ-PRD-009, REQ-PRD-010, REQ-PRD-011, REQ-PRD-012 |
| 4 Subagent orchestration and recursive specification deepening | REQ-PRD-117 |
| 5 Canonical asset representation | REQ-PRD-009, REQ-PRD-013, REQ-PRD-014, REQ-PRD-015 |
| 6 Procedural synthesis system | REQ-PRD-016, REQ-PRD-017, REQ-PRD-018, REQ-PRD-019, REQ-PRD-020, REQ-PRD-021, REQ-PRD-022 |
| 7 Pixel art rendering and art direction | REQ-PRD-023, REQ-PRD-024, REQ-PRD-025, REQ-PRD-026, REQ-PRD-027, REQ-PRD-028, REQ-PRD-029, REQ-PRD-030 |
| 8 Complete pixel editor feature parity | REQ-PRD-031, REQ-PRD-032, REQ-PRD-033, REQ-PRD-034, REQ-PRD-035, REQ-PRD-036, REQ-PRD-037, REQ-PRD-038, REQ-PRD-039, REQ-PRD-040 |
| 9 Non-destructive editing | REQ-PRD-041, REQ-PRD-042, REQ-PRD-043, REQ-PRD-044, REQ-PRD-045, REQ-PRD-046 |
| 10 Articulation and inverse kinematics | REQ-PRD-027, REQ-PRD-047, REQ-PRD-048, REQ-PRD-049, REQ-PRD-050 |
| 11 Physics and deformation | REQ-PRD-051, REQ-PRD-052, REQ-PRD-053, REQ-PRD-054, REQ-PRD-055 |
| 12 Animation system | REQ-PRD-056, REQ-PRD-057, REQ-PRD-058, REQ-PRD-059, REQ-PRD-060 |
| 13 Environment and scene synthesis | REQ-PRD-061, REQ-PRD-062, REQ-PRD-063, REQ-PRD-064, REQ-PRD-065, REQ-PRD-066, REQ-PRD-067 |
| 14 Professional frontend and application design | REQ-PRD-003, REQ-PRD-068, REQ-PRD-069, REQ-PRD-070, REQ-PRD-071, REQ-PRD-072, REQ-PRD-073, REQ-PRD-074, REQ-PRD-075, REQ-PRD-076, REQ-PRD-077, REQ-PRD-078, REQ-PRD-079, REQ-PRD-080, REQ-PRD-081, REQ-PRD-082 |
| 15 MCP integration and headless operation | REQ-PRD-083, REQ-PRD-084, REQ-PRD-085, REQ-PRD-086, REQ-PRD-087, REQ-PRD-088, REQ-PRD-089, REQ-PRD-090, REQ-PRD-091, REQ-PRD-092, REQ-PRD-093 |
| 16 Export and asset compilation | REQ-PRD-094, REQ-PRD-095, REQ-PRD-096, REQ-PRD-097, REQ-PRD-098, REQ-PRD-099 |
| 17 Persistence, history and revision management | REQ-PRD-100, REQ-PRD-101, REQ-PRD-102, REQ-PRD-103, REQ-PRD-104, REQ-PRD-105 |
| 18 Performance architecture | REQ-PRD-106, REQ-PRD-107, REQ-PRD-108, REQ-PRD-109 |
| 19 Verification and correctness | REQ-PRD-110, REQ-PRD-111, REQ-PRD-112, REQ-PRD-113 |
| 20 Specification organization | REQ-PRD-113, REQ-PRD-114, REQ-PRD-115 |
| 21 Mandatory end-to-end reference scenarios | REQ-PRD-119, REQ-PRD-120, REQ-PRD-121, REQ-PRD-122, REQ-PRD-123, REQ-PRD-124 |
| 22 Implementation readiness | REQ-PRD-116 |
| 23 Specification completion criteria | REQ-PRD-113, REQ-PRD-118 |
| 24 Execution directive | REQ-PRD-001, REQ-PRD-117 |

Security, platform and accessibility obligations that the brief states inside sections 2, 14, 15 and 17 are covered by REQ-PRD-092 and REQ-PRD-093 (security, sandboxing and audit), REQ-PRD-081 (accessibility), and REQ-PRD-003 and REQ-PRD-082 (native and browser behaviour).

## Realisers of the scenario and implementation obligations

- **Reference scenarios (brief section 21).** Each of REQ-PRD-119 to REQ-PRD-124 is traced to one scenario identifier, defined in its own file under `reference-scenarios/`: REQ-PRD-119 to `SCN-01` (`SCN-01-creature-synthesis.md`), REQ-PRD-120 to `SCN-02` (`SCN-02-interactive-vegetation.md`), REQ-PRD-121 to `SCN-03` (`SCN-03-environment-synthesis.md`), REQ-PRD-122 to `SCN-04` (`SCN-04-traditional-pixel-art.md`), REQ-PRD-123 to `SCN-05` (`SCN-05-autonomous-mcp.md`) and REQ-PRD-124 to `SCN-06` (`SCN-06-cross-platform.md`).
- **Implementation readiness (brief section 22).** REQ-PRD-116 is realised by REQ-IMPL-001 (`implementation/plan-integrity.md`), which checks the fields of every work package and the single owner of every area requirement.

## Gaps

Every obligation of brief sections 1 to 24 has at least one realising area requirement in the `Realised by` fields of this file set. The flexible beam and particle chain kinds of brief section 11 are realised by REQ-PHY-066 (`BodyKind::BeamChain` and `BodyKind::ParticleChain` with their fixed entity sets, `physics/requirements-convergence.md`), listed under REQ-PRD-051 and checked by AC-PRD-051.1. REQ-GRM-553 realises only the grammar derivation of chain parameters.
