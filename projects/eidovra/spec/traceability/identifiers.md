# Identifiers, definitions and validation

Every requirement, acceptance criterion, invariant, command, query, data type, error code,
effect, UI element, term, test, decision, scenario, deficiency and work package has a stable
identifier. Identifiers are never reused, never renumbered, and never change meaning. A withdrawn
identifier keeps its definition heading with the body `Withdrawn: <reason>; superseded by <ID>.`

`tools/specval.py` enforces everything in this document. A specification that does not pass
`python tools/specval.py --check` is not complete.

## 1. Area codes

Numbered identifiers carry an area code. Each area code belongs to exactly one owner directory;
only that directory defines identifiers with that code.

| Code | Owner directory | Subject |
|---|---|---|
| PRD | `requirements/` | Product-level requirements |
| ARCH | `architecture/` | Functional core, crate graph, transition model, enforcement |
| DOM | `domain/` | Project, document and asset lifecycle concepts |
| DATA | `data-model/` | Canonical types, serialization, validation |
| SYN | `synthesis/` | Synthesis language and kernel |
| GRM | `synthesis/grammars/` | Domain generation grammars |
| GEO | `geometry/` | Geometry and spatial representation |
| RAS | `raster/` | Pixel buffers, colour modes, compositing, raster algorithms |
| REN | `rendering/` | Pixel art rendering pipeline, projection, GPU renderer |
| ART | `rendering/art-direction/` | Art direction model, visual constraints, metrics |
| ASE | `editor/pixel-editor/` | pixel editor-parity editing tools and operations |
| EDIT | `editor/non-destructive/` | Non-destructive editing, overrides, conflicts, bake |
| RIG | `rigging/` | Skeletons, skinning, FK/IK, retargeting, locomotion |
| PHY | `physics/` | Physics representation, solvers, sandbox |
| ANI | `animation/` | Animation model, timelines, blending, state machines |
| ENV | `environments/` | Scenes, terrain, biomes, scattering, indexing, LOD |
| EXP | `export/` | Asset compilation, formats, engine interoperability |
| MCP | `mcp/` | MCP server, tools, resources, sessions |
| AUTO | `automation/` | CLI, SDK, headless operation |
| PER | `persistence/` | Project format, object store, history, revisions |
| PLAT | `platforms/` | Native and WebAssembly hosting |
| UI | `frontend/` (except design system) | Shell, panels, viewport, interactions, workspaces, accessibility |
| DS | `frontend/design-system/` | Design tokens, typography, components' visual specification |
| SEC | `security/` | Capabilities, isolation, threat model |
| PERF | `performance/` | Budgets, workloads, incremental computation |
| VER | `verification/` | Test strategy and conformance |
| SCN | `reference-scenarios/` | End-to-end scenarios |
| IMPL | `implementation/` | Dependency graph, work packages |
| COL | `collaboration/` | Live multi-user editing: rooms, ordered command relay, presence, per-actor undo (ADR-1600, ADR-1603) |
| SVC | `service/` | The hosted service: accounts, projects and storage, sync, sharing and roles, hosted MCP, abuse and quotas (ADR-1600) |

### 1.1 ADR number ranges

ADR numbers are allocated by range so parallel authors never collide. `0001`–`0099` belong to
the principal architect (`decisions/`).

| Range | Area | Range | Area | Range | Area |
|---|---|---|---|---|---|
| 0100–0149 | ARCH | 0150–0199 | DOM, PRD | 0200–0249 | DATA |
| 0250–0299 | SYN, GRM | 0300–0349 | GEO | 0350–0399 | RAS |
| 0400–0449 | REN, ART | 0450–0499 | ASE | 0500–0549 | EDIT |
| 0550–0599 | RIG | 0600–0649 | PHY | 0650–0699 | ANI |
| 0700–0749 | ENV | 0750–0799 | EXP | 0800–0849 | MCP, AUTO |
| 0850–0899 | PER | 0900–0949 | PLAT | 0950–0999 | UI, DS |
| 1000–1049 | SEC | 1050–1099 | PERF | 1100–1149 | VER, SCN, IMPL |
| 1150–1159 | ASE (overflow) | | | | |
| 1300–1309 | ANI, RIG (expansion) | 1350–1368 | EDIT, RAS (expansion) | 1400–1411 | SYN, GEO, PHY, REN (expansion) |
| 1450–1482 | ENV, PER, EXP, AUTO (expansion) | 1500–1599 | ARCH, MCP, PERF, UI (expansion, integration) | | |
| 1600–1649 | COL, SVC, PLAT, SEC (hosted platform, WG-6871) | | | | |

All ADRs live in `decisions/` regardless of area, named `ADR-NNNN.md`, and are listed in
`decisions/README.md`.

## 2. Identifier forms

### 2.1 Numbered identifiers

| Kind | Form | Example |
|---|---|---|
| Requirement | `REQ-<AREA>-<NNN>` | `REQ-RAS-014` |
| Acceptance criterion | `AC-<AREA>-<NNN>.<n>` (belongs to `REQ-<AREA>-<NNN>`) | `AC-RAS-014.2` |
| Invariant | `INV-<AREA>-<NNN>` | `INV-DATA-003` |
| Test | `TEST-<AREA>-<NNN>` | `TEST-RAS-031` |
| Decision | `ADR-<NNNN>` | `ADR-0007` |
| Scenario | `SCN-<NN>` | `SCN-03` |
| Work package | `WP-<NN>` | `WP-12` |
| Deficiency | `DEF-<AREA>-R<round>-<NNN>` | `DEF-RIG-R1-004` |

`<NNN>` is three digits or more, zero-padded. Numbers within an area are allocated in increasing
order by the owner; gaps are allowed.

### 2.2 Named identifiers

| Kind | Form | Example |
|---|---|---|
| Command | `cmd:<namespace>.<verb>` | `cmd:layer.create` |
| Query | `qry:<namespace>.<noun>` | `qry:layer.list` |
| Data type | `type:<RustTypeName>` | `type:LayerId` |
| Error code | `err:<namespace>.<code>` | `err:layer.not_found` |
| Effect | `eff:<Name>` | `eff:WriteBlob` |
| Domain event | `evt:<namespace>.<name>` (owned by ARCH) | `evt:layer.created` |
| UI element | `ui:<kind>.<name>[.<sub>...]` | `ui:panel.layers`, `ui:menu.file.export_as` |
| Term | `term:<slug>` | `term:override-layer` |

Namespaces and verbs are lowercase ASCII, segments `[a-z][a-z0-9_]*`, separated by `.`.
`<RustTypeName>` is the exact Rust type name, `[A-Z][A-Za-z0-9]*`. `<Name>` for effects is the
exact Rust enum variant name of `type:Effect`.

Command and query namespaces are allocated to owners in `architecture/contracts.md` §9. A command
or query may only be defined in its namespace owner's directory.

## 3. Definitions

An identifier is **defined** in exactly one place. Everywhere else it is **referenced**.

### 3.1 Heading definitions

A markdown heading (any level) whose text begins with the identifier defines it:

```markdown
### REQ-RAS-014 — Pixel-perfect freehand stroke
### cmd:layer.create — Create a layer
### type:LayerId
```

The **definition body** is everything from that heading to the next heading of the same or a
higher level.

### 3.2 Table-row definitions

`err:`, `eff:`, `evt:`, `ui:` and `term:` identifiers may instead be defined by a table row whose first
cell is exactly the identifier in backticks. The rest of the row is the definition body.

### 3.3 Term definitions

A term may also be defined by a list line of the form

```markdown
- **Skin weight** (`term:skin-weight`): The scalar influence of a bone on a vertex ...
```

Terms are collected into the generated part of `glossary.md`.

## 4. Required fields

Fields are bullet lines of the form `- **Field:** value` inside the definition body.

| Kind | Required fields |
|---|---|
| `REQ` | `Statement`, `Priority` (`must`, `should`), and at least one `AC-…` heading defined under the same requirement number anywhere in the owner directory |
| `AC` | `Criterion`, `Verification` (one of the methods in §5), `Class` (`exact`, `approximate`, `subjective`) |
| `INV` | `Statement`, `Verification` |
| `TEST` | `Verifies` (one or more `AC-…` or `INV-…`), `Method` |
| `ADR` | `Status` (`accepted`, `superseded`), `Context`, `Decision`, `Consequences` |
| `cmd` | `Satisfies` (one or more `REQ-…`), `Payload`, `Result`, `Errors`, `Undo`, `Surfaces` |
| `qry` | `Satisfies`, `Parameters`, `Result`, `Errors` |
| `type` | a fenced ```` ```rust ```` code block in the body, and `Owner` |
| `SCN` | `Actors`, `Preconditions`, `Steps`, `Expected result` |
| `WP` | `Requirements`, `Depends on`, `Completion gate` |

`Surfaces` lists every way a human or program reaches the command: menu path (`ui:menu…`),
shortcut, toolbar/panel control (`ui:…`), MCP tool name, CLI subcommand. A command that has no
graphical surface states `UI: none` with the reason. Every command has an MCP tool and a CLI form
(see `mcp/` and `automation/`); those are generated from the command registry and are named in
`Surfaces` for traceability.

`Class` meanings:

- **exact** — bit-exact or equality-checkable result.
- **approximate** — numeric result within a stated tolerance; the tolerance must appear in the
  `Criterion`.
- **subjective** — needs human visual judgement; the `Criterion` must name the rubric and the
  reference material used, and the AC must be paired with at least one exact or approximate AC
  under the same requirement that bounds what can be measured.

## 5. Verification methods

`unit`, `property`, `exhaustive`, `integration`, `golden-image`, `snapshot`, `replay`,
`numerical`, `round-trip`, `fuzz`, `conformance`, `ui-interaction`, `mcp-contract`,
`perf-regression`, `static-analysis`, `human-visual`, `inspection`.

`inspection` (a reviewer reads the artefact) is only allowed for requirements about documents or
process, never for behaviour.

## 6. Forbidden phrases

The validator rejects these outside quotations of external sources, because each defers a
decision the specification must make (the check skips fenced code blocks and inline code spans): `TBD`, `TODO`, `to be decided`, `to be determined`,
`implementation-defined`, `implementation defined`, `left to the implementer`,
`at the implementer's discretion`, `as appropriate`, `etc.`, `and so on`.

## 7. Deficiency registry

Each review writes one YAML file in `reviews/deficiencies/`, named `<round>-<reviewer-label>.yaml`,
holding a list of entries:

```yaml
- id: DEF-RIG-R1-004
  documents: [rigging/ik.md, animation/channels.md]
  description: Two-bone IK does not define behaviour when the target is beyond reach.
  severity: high            # critical | high | medium | low
  subsystem: RIG            # area code responsible
  required_resolution: Define clamped full-extension behaviour and an AC for it.
  raised_by: review-r1-rig  # reviewer label
  status: open              # open | resolved | rejected | accepted-risk
  resolution_evidence: ""   # required unless open: what changed, with IDs/paths
  resolved_by: ""           # label of the agent that made the change
  reviewed_by: ""           # label of the agent that confirmed it; must differ from resolved_by and raised_by is allowed
```

Severity meanings: **critical** — an implementation built from the spec would be wrong or could
not be built; **high** — an implementer would have to make a material undocumented decision;
**medium** — a local gap or inconsistency with an obvious single resolution; **low** — editorial.

A deficiency moves to `resolved` only when `resolution_evidence` names the changed identifiers or
files, and `reviewed_by` is a label different from `resolved_by`. `rejected` and `accepted-risk`
require a rationale in `resolution_evidence` and a `reviewed_by`. Critical and high deficiencies
cannot be `accepted-risk`.

## 8. Generated files

`tools/specval.py` (without `--check`) regenerates, and these files must not be edited by hand:

- `traceability/registry.json` — every identifier, its kind, file, line, fields, and references. Every `type:` entry
  also carries the key `user_authored`: the list of the names of the fields annotated `#[user_authored]` in the
  `rust` block of its definition, in declaration order (a tuple field is named by its zero-based position, `"0"`; a
  field of an enum variant is named `<Variant>.<field>`), and the empty list when no field is annotated. The extraction
  rule is that of `data-model/annotations.md` section 2.
- `traceability/requirements-index.md` — every requirement with its ACs and covering tests.
- `traceability/commands.md` — every command with its satisfied requirements and surfaces.
- `glossary.md` — the generated term table between the `<!-- generated:terms -->` markers.
- `reviews/deficiency-summary.md` — counts by severity, status and subsystem.

## 9. Mechanical forms

The tables, formula blocks and behaviour fields (`Gating`, `Effects`, `Limits`, `Generator`) that make behaviour mechanical, and the rules `tools/specval.py` applies to
them, are in `mechanical-forms.md` (ADR-1116).
