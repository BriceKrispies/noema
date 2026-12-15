# Pattern tunes: per-document pattern parameters

A pattern is a project library value (`Libraries::patterns`, `materials-patterns.md`). Library entries are project scope: an
agent envelope cannot change one, and an accepted human change is a revision of the `project` branch (`persistence/library-scope.md`
section 1 rules 1 and 2, ADR-0873). Rule 4 of that section requires the owner of a value to name the document-scoped carrier for a
per-document variant. For patterns, ART names it here: the **pattern tune** held by the document override of the art direction
(DEF-ART-R4-631). The requirement is REQ-ART-035.

## Data structures

### type:PatternTune

- **Owner:** ART

```rust
pub struct PatternTune {
    pub kind: PatternKind,   // same variant as the library pattern; replaces the numeric parameters of its kind
}
```

`ArtDirection::pattern_tunes` (`model.md`) maps `Id<Pattern>` to a `PatternTune`. The map is empty in the preset and in every value
that no tune command has touched. A tune changes `kind` parameters only; `seed_key`, `polarity`, `name` and
`circumferential_period_m` always come from the library entry. Because a tune lives in the `ArtDirection` value, it is a field of the
document override (`Document::art_direction`, DATA) and is stored, hashed (`art_direction_hash`, `propagation.md`), copied by
`cmd:artdir.override_create` (the project value has no tune, so the copy has none) and dropped by `cmd:artdir.override_remove`.

## Effective pattern

```text
effective_pattern(p: &Pattern, art: &ArtDirection) -> Pattern:
  match art.pattern_tunes.get(p.id):
    Some(t) => Pattern { kind: t.kind, ..p }
    None    => p
```

Every consumer that builds a `PatternLattice` or samples a pattern for a document (REN's `ShadeInput` construction, `qry:material.sample_pattern`
with a `document` scope, the constraint check) first calls `effective_pattern` with the art direction in force for that document.
The result is the pattern used in `pattern_lattice`, `pattern_admitted` and `sample_pattern`. A render request hashes the effective art
direction, so a tune changes the request hash of that document's renders only (change class E, `propagation.md`).

## Commands

### cmd:artdir.set_pattern_tune — Set the tune of a pattern for one document

- **Satisfies:** REQ-ART-035, REQ-ART-016, REQ-ART-030
- **Gating:** REQ-ART-035, REQ-ART-016, REQ-ART-030, REQ-ART-031, REQ-SCN-501, REQ-SCN-505, REQ-UI-757, REQ-UI-830, REQ-UI-873
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, pattern: Id<Pattern>, kind: PatternKind }`. The document must have an override (`cmd:artdir.override_create`).
- **Result:** `ContentHash` of the new effective art direction of the document.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`, `err:artdir.no_override`, `err:material.pattern_not_found`, `err:material.pattern_invalid` (path `kind`: a different variant than the library pattern, a parameter outside its range, a repeat length below `min_pattern_period_px`, or a circumferential lattice that fails AC-ART-016.4), `err:artdir.non_finite`.
- **Behaviour:** the command validates `effective_pattern` with `pattern_admitted` at the pixels per metre and `min_pattern_period_px` of the override, then inserts or replaces the entry. It writes the document value only. It is not a library command: it changes no `Libraries` field, so an agent envelope is accepted (`persistence/library-scope.md` section 2). The revision it records has a `moved` list that names the branch of the document, so the change is visible on `main` only after the agent's promotion.
- **Undo:** through the revision cursor; the previous map entry, or its absence, is restored byte for byte.
- **Surfaces:** MCP `artdir_set_pattern_tune`; CLI `artdir set-pattern-tune`; UI: pattern editor, scope "This document".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-035` |
| 3 | `\+ map.has(overrides(project_of(State, Project)), Document)` | `err:artdir.no_override` | `REQ-ART-035` |
| 4 | `\+ pattern.exists(State, Project, Pattern)` | `err:material.pattern_not_found` | `REQ-ART-035` |
| 5 | `artdir.has_non_finite(Kind)` | `err:artdir.non_finite` | `REQ-ART-035` |
| 6 | `material.tune_invalid(State, Project, Document, Pattern, Kind)` | `err:material.pattern_invalid` | `REQ-ART-035`, `REQ-ART-016` |
| 7 | `true` | `ok(artdir.tune_set(State, Project, Document, Pattern, Kind), artdir.hash_of(artdir.effective(artdir.tune_set(State, Project, Document, Pattern, Kind), Project, Document(Document))), [])` | `REQ-ART-035` |

`material.tune_invalid` holds for a finite `kind` that is another variant than the library pattern, has a parameter outside its range, has a repeat length below `min_pattern_period_px`, or a circumferential lattice that fails AC-ART-016.4; the row for `err:artdir.non_finite` precedes it so that a NaN is a non-finite input and not a range failure (`errors.md`). The check is `pattern_admitted` on `effective_pattern` at the `pixels_per_metre` and `min_pattern_period_px` of the override. The command writes the document value only.

### cmd:artdir.clear_pattern_tune — Remove the tune of a pattern for one document

- **Satisfies:** REQ-ART-035, REQ-ART-030
- **Gating:** REQ-ART-035, REQ-ART-030, REQ-ART-031, REQ-UI-757, REQ-UI-873
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, pattern: Id<Pattern> }`.
- **Result:** `ContentHash` of the new effective art direction of the document.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`, `err:artdir.no_override`, `err:artdir.tune_not_found`.
- **Behaviour:** the document returns to the library definition of the pattern. Same envelope and revision rules as `cmd:artdir.set_pattern_tune`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_clear_pattern_tune`; CLI `artdir clear-pattern-tune`; UI: pattern editor, action "Use library pattern".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-035` |
| 3 | `\+ map.has(overrides(project_of(State, Project)), Document)` | `err:artdir.no_override` | `REQ-ART-035` |
| 4 | `\+ map.has(pattern_tunes(artdir.override_of(State, Project, Document)), Pattern)` | `err:artdir.tune_not_found` | `REQ-ART-035` |
| 5 | `true` | `ok(artdir.tune_cleared(State, Project, Document, Pattern), artdir.hash_of(artdir.effective(artdir.tune_cleared(State, Project, Document, Pattern), Project, Document(Document))), [])` | `REQ-ART-035` |

## Validity

For the project value and for every stored override, every tune names a pattern of the library, has the variant of that pattern, and
satisfies `pattern_admitted` for that art direction. Commands that could break this are refused without change:
`cmd:material.pattern_remove` (`err:material.pattern_in_use`), `cmd:material.pattern_update` (`err:material.pattern_invalid`, path
`art_direction.pattern_tunes.<id>`), and `cmd:artdir.set_pixels_per_metre`, `cmd:artdir.set_constraints` and `cmd:artdir.apply_preset`
(`err:material.pattern_invalid`, path `art_direction.pattern_tunes.<id>`, AC-ART-016.3 applied to the tunes of the scope). `cmd:artdir.apply_preset`
with `Document` scope replaces the whole override, so it also clears the tunes.

## Example

A document `doc_TREES` with an override, and a library pattern `bars` with `Stripes { axis: U, period_m: 0.5, duty: 0.25 }`. An agent
on its branch issues `cmd:artdir.set_pattern_tune` with `{ "document": "doc_TREES", "pattern": "<bars id>", "kind": { "stripes": { "axis": "u",
"period_m": 0.5, "duty": 0.5 } } }`. The result is the new `ContentHash` of the override. The library entry still has duty 0.25 and every other
document renders with it.
