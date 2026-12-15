# Material and pattern commands and queries

These commands belong to the `material` namespace (contracts section 9.1). They change the project
libraries of materials and patterns (`materials-patterns.md`). The payload fields `MaterialSpec`
and `PatternSpec` are the types of `materials-patterns.md`. Every command validates its payload
against REQ-ART-016, REQ-ART-018 and the limits of REQ-ART-027 before it changes state
(REQ-ART-030). The Undo field of each command means: undone by the project revision cursor (PER),
which restores the previous library byte for byte.

Materials and patterns are project library content (contracts section 3.1, `materials-patterns.md`), shared by
every document of the project. Every command and query of this file names its project in `project: Id<Project>`
(the `Libraries` of `Project`, DATA), and an unknown project is refused with `err:project.not_found` (PER).
Only `cmd:material.assign` addresses document content (a node of a document), so it alone also carries
`document: Id<Document>` (rulings-r1 R3.6). The MCP tool name is the command id with `.` replaced by `_`
(contracts section 4, rulings-r1 R7.1), so `cmd:material.assign` is the tool `material_assign`.

Pattern validity is checked when a pattern is created or updated, against the project art direction and
against every document override of the project, because the library is shared: the pattern must satisfy
AC-ART-016.2 for each of them. A change of an override is checked against the whole library
(`propagation.md`). This keeps INV-ART-012 true for every stored value.

The decision tables of this file test the project first (`err:project.not_found`, stated above). The predicates that no clause defines (`material.name_invalid`, `material.spec_pattern_missing` and the like) are the validity rules of `materials-patterns.md` and `errors.md` that the cited requirement states.

```noema material.library
def material.library :: app_state -> id(project) -> libraries.
def material.name_invalid :: str -> bool.
material.library(State, P) := libraries(project_of(State, P)).
```

## Materials

### type:MaterialCommand — Payload enum of the `material` namespace

- **Owner:** ART

One variant per `cmd:material.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum MaterialCommand {
    Create { project: Id<Project>, spec: MaterialSpec },
    Update { project: Id<Project>, id: Id<Material>, spec: MaterialSpec },
    Remove { project: Id<Project>, id: Id<Material> },
    Assign { project: Id<Project>, document: Id<Document>, node: Id<Node>, material: Option<Id<Material>> },
    PatternCreate { project: Id<Project>, spec: PatternSpec },
    PatternUpdate { project: Id<Project>, id: Id<Pattern>, spec: PatternSpec },
    PatternRemove { project: Id<Project>, id: Id<Pattern> },
}
```

### cmd:material.create — Create a material

- **Satisfies:** REQ-ART-018, REQ-ART-027, REQ-ART-030
- **Gating:** REQ-ART-018, REQ-ART-027, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** limit.material_materials_max
- **Payload:** `{ project: Id<Project>, spec: MaterialSpec }`.
- **Result:** `Id<Material>` allocated by the transition (contracts section 6.2).
- **Errors:** err:project.not_found, `err:material.name_invalid`, `err:material.name_taken`, `err:artdir.ramp_not_found`, `err:material.pattern_not_found`, `err:material.emissive_invalid`, `err:material.limit_reached`, `err:artdir.band_ramp_too_short`.
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1). The created id is not reused (contracts section 6.1).
- **Surfaces:** MCP `material_create`; CLI `material create`; UI: material editor, action "New material".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `material.name_invalid(name(Spec))` | `err:material.name_invalid` | `REQ-ART-018` |
| 3 | `material.name_in_use(material.library(State, Project), name(Spec))` | `err:material.name_taken` | `REQ-ART-018` |
| 4 | `material.spec_ramp_missing(State, Project, Spec)` | `err:artdir.ramp_not_found` | `REQ-ART-018` |
| 5 | `material.spec_pattern_missing(material.library(State, Project), Spec)` | `err:material.pattern_not_found` | `REQ-ART-018` |
| 6 | `material.emissive_invalid(Spec)` | `err:material.emissive_invalid` | `REQ-ART-018` |
| 7 | `map.size(materials(material.library(State, Project))) + 1 > limit.material_materials_max` | `err:material.limit_reached` | `AC-ART-027.1` |
| 8 | `material.band_ramp_too_short(State, Project, Spec)` | `err:artdir.band_ramp_too_short` | `REQ-ART-005`, `REQ-ART-018` |
| 9 | `true` | `ok(material.added(State, Project, Spec), id.authored_next(State), [])` | `REQ-ART-018`, `REQ-ART-027` |

### cmd:material.update — Replace a material's definition

- **Satisfies:** REQ-ART-018, REQ-ART-030
- **Gating:** REQ-ART-018, REQ-ART-030, REQ-UI-381, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, id: Id<Material>, spec: MaterialSpec }`.
- **Result:** `Id<Material>`, unchanged.
- **Errors:** err:project.not_found, `err:material.not_found`, `err:material.name_invalid`, `err:material.name_taken`, `err:artdir.ramp_not_found`, `err:material.pattern_not_found`, `err:material.emissive_invalid`, `err:artdir.band_ramp_too_short`.
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1). Nodes that reference the material keep their reference and see the new definition on the next render (propagation.md).
- **Surfaces:** MCP `material_update`; CLI `material update`; UI: material editor, field edits.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ material.exists(State, Project, Id)` | `err:material.not_found` | `REQ-ART-018` |
| 3 | `material.name_invalid(name(Spec))` | `err:material.name_invalid` | `REQ-ART-018` |
| 4 | `material.name_in_use_by_other(material.library(State, Project), name(Spec), Id)` | `err:material.name_taken` | `REQ-ART-018` |
| 5 | `material.spec_ramp_missing(State, Project, Spec)` | `err:artdir.ramp_not_found` | `REQ-ART-018` |
| 6 | `material.spec_pattern_missing(material.library(State, Project), Spec)` | `err:material.pattern_not_found` | `REQ-ART-018` |
| 7 | `material.emissive_invalid(Spec)` | `err:material.emissive_invalid` | `REQ-ART-018` |
| 8 | `material.band_ramp_too_short(State, Project, Spec)` | `err:artdir.band_ramp_too_short` | `REQ-ART-005`, `REQ-ART-018` |
| 9 | `true` | `ok(material.replaced(State, Project, Id, Spec), Id, [])` | `REQ-ART-018` |

### cmd:material.remove — Remove a material

- **Satisfies:** REQ-ART-018, REQ-ART-030
- **Gating:** REQ-ART-018, REQ-ART-030, REQ-UI-383, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, id: Id<Material> }`.
- **Result:** unit.
- **Errors:** err:project.not_found, `err:material.not_found`, `err:material.in_use`.
- **Behaviour:** the in-use check covers every node of every document of the project, because the
  library is project-level (AC-ART-018.3). A material referenced by a node of any document is refused.
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1). The material is restored with its id.
- **Surfaces:** MCP `material_remove`; CLI `material remove`; UI: material library, action "Delete material".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ material.exists(State, Project, Id)` | `err:material.not_found` | `REQ-ART-018` |
| 3 | `material.in_use(State, Project, Id)` | `err:material.in_use` | `AC-ART-018.3` |
| 4 | `true` | `ok(material.removed(State, Project, Id), unit, [])` | `REQ-ART-018` |

`material.in_use` holds when a node of any document of the project references the material (AC-ART-018.3).

### cmd:material.assign — Assign a material to a node surface

- **Satisfies:** REQ-ART-018, REQ-ART-030
- **Gating:** REQ-ART-018, REQ-ART-030, REQ-ART-032, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, node: Id<Node>, material: Option<Id<Material>> }`. The node is a node of `document` (node ids are unique within the project, rulings-r1 R3.6). The target is the node's `Component::MaterialRef` (DATA, payload `MaterialRef` of `materials-patterns.md`). `Some(id)` writes `MaterialRef { material: id }`, replacing any earlier reference; `None` removes the component.
- **Result:** unit.
- **Errors:** err:project.not_found, `err:artdir.document_not_found` (the document does not exist in the project), `err:material.node_not_found` (the node does not exist in that document), `err:material.no_surface_component` (the node has no `Geometry` component, so no pixel surface exists to carry a material), `err:material.not_found` (the material does not exist).
- **Undo:** through the revision cursor. The previous component value, or its absence, is restored.
- **Surfaces:** MCP `material_assign`; CLI `material assign`; UI: inspector, field "Material".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-032` |
| 3 | `\+ map.has(nodes(document_of(State, Project, Document)), Node)` | `err:material.node_not_found` | `REQ-ART-032` |
| 4 | `\+ node.has_geometry(document_of(State, Project, Document), Node)` | `err:material.no_surface_component` | `REQ-ART-032`, `ADR-0427` |
| 5 | `Material == Some(M) and \+ material.exists(State, Project, M)` | `err:material.not_found` | `REQ-ART-032` |
| 6 | `true` | `ok(material.assigned(State, Project, Document, Node, Material), unit, [])` | `REQ-ART-032`, `REQ-ART-018` |

`Some(id)` writes `MaterialRef { material: id }` and replaces any earlier reference; `None` removes the `Component::MaterialRef` of the node. The revision is a revision of the document, because the node belongs to it.

## Patterns

### cmd:material.pattern_create — Create a pattern

- **Satisfies:** REQ-ART-016, REQ-ART-017, REQ-ART-027, REQ-ART-030
- **Gating:** REQ-ART-016, REQ-ART-017, REQ-ART-027, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** limit.material_patterns_max
- **Payload:** `{ project: Id<Project>, spec: PatternSpec }`.
- **Result:** `Id<Pattern>` allocated by the transition.
- **Errors:** err:project.not_found, `err:material.pattern_invalid`, `err:material.name_invalid`, `err:material.name_taken`, `err:material.limit_reached`.
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1).
- **Surfaces:** MCP `material_pattern_create`; CLI `material pattern-create`; UI: pattern library, action "New pattern".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `material.pattern_spec_invalid(State, Project, Spec)` | `err:material.pattern_invalid` | `REQ-ART-016` |
| 3 | `material.name_invalid(name(Spec))` | `err:material.name_invalid` | `REQ-ART-017` |
| 4 | `material.pattern_name_in_use(material.library(State, Project), name(Spec))` | `err:material.name_taken` | `REQ-ART-017` |
| 5 | `map.size(patterns(material.library(State, Project))) + 1 > limit.material_patterns_max` | `err:material.limit_reached` | `AC-ART-027.1` |
| 6 | `true` | `ok(material.pattern_added(State, Project, Spec), id.authored_next(State), [])` | `REQ-ART-016`, `REQ-ART-027` |

`material.pattern_spec_invalid` is the validation against the project art direction and against every document override, because the library is shared (AC-ART-016.2).

### cmd:material.pattern_update — Replace a pattern's definition

- **Satisfies:** REQ-ART-016, REQ-ART-030
- **Gating:** REQ-ART-016, REQ-ART-030, REQ-ART-031, REQ-ART-035, REQ-UI-829, REQ-UI-830
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, id: Id<Pattern>, spec: PatternSpec }`.
- **Result:** `Id<Pattern>`, unchanged.
- **Errors:** err:project.not_found, `err:material.pattern_not_found`, `err:material.pattern_invalid`, `err:material.name_invalid`, `err:material.name_taken`.
- **Behaviour:** the command is refused with `err:material.pattern_invalid` (path `art_direction.pattern_tunes.<id>`) when a stored tune of this pattern, in the project value or in a document override, would not be admitted by `pattern_admitted` against the new definition, or names a different `PatternKind` variant than the new definition (`pattern-tunes.md`, Validity). The command is a library command; an agent envelope is refused (`persistence/library-scope.md` section 1 rule 2), and an agent corrects one document with `cmd:artdir.set_pattern_tune`.
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1). Materials that use the pattern keep their reference; the next render uses the new definition.
- **Surfaces:** MCP `material_pattern_update`; CLI `material pattern-update`; UI: pattern editor, field edits.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ pattern.exists(State, Project, Id)` | `err:material.pattern_not_found` | `REQ-ART-016` |
| 3 | `material.pattern_spec_invalid(State, Project, Spec) or material.tune_inadmissible_under(State, Project, Id, Spec)` | `err:material.pattern_invalid` | `REQ-ART-016`, `REQ-ART-035` |
| 4 | `material.name_invalid(name(Spec))` | `err:material.name_invalid` | `REQ-ART-017` |
| 5 | `material.pattern_name_in_use_by_other(material.library(State, Project), name(Spec), Id)` | `err:material.name_taken` | `REQ-ART-017` |
| 6 | `true` | `ok(material.pattern_replaced(State, Project, Id, Spec), Id, [])` | `REQ-ART-016` |

Row 3 includes the stored tunes of this pattern, in the project value and in every document override: one that `pattern_admitted` would refuse against the new definition, or that names another `PatternKind` variant, refuses the update (`pattern-tunes.md`, Validity). A library command from an actor without the project-scope grant is refused before the transition by the authorization step (`err:permission.denied`, `persistence/library-scope.md` section 1 rule 2); that refusal is not a row of this table.

### cmd:material.pattern_remove — Remove a pattern

- **Satisfies:** REQ-ART-018, REQ-ART-030
- **Gating:** REQ-ART-018, REQ-ART-030, REQ-ART-031, REQ-UI-828
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, id: Id<Pattern> }`.
- **Result:** unit.
- **Errors:** err:project.not_found, `err:material.pattern_not_found`, `err:material.pattern_in_use`.
- **Behaviour:** the in-use check covers every material of the project library and every `pattern_tunes` entry of the project art direction and of every document override (`pattern-tunes.md`); a tune that names the pattern is refused with `err:material.pattern_in_use` (path `patterns.<id>`).
- **Undo:** one step on the project stack (`ProjectEdit`, `persistence/history-undo.md` §2.1).
- **Surfaces:** MCP `material_pattern_remove`; CLI `material pattern-remove`; UI: pattern library, action "Delete pattern".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ pattern.exists(State, Project, Id)` | `err:material.pattern_not_found` | `REQ-ART-035` |
| 3 | `material.pattern_in_use(State, Project, Id)` | `err:material.pattern_in_use` | `REQ-ART-035` |
| 4 | `true` | `ok(material.pattern_removed(State, Project, Id), unit, [])` | `REQ-ART-018`, `REQ-ART-035` |

`material.pattern_in_use` holds when a material of the library names the pattern, or a `pattern_tunes` entry of the project art direction or of any document override does.

## Queries

### type:MaterialQuery — Payload enum of the `material` namespace

- **Owner:** ART

One variant per `qry:material.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum MaterialQuery {
    List { project: Id<Project>, family: Option<MaterialFamily> },
    Get { project: Id<Project>, id: Id<Material> },
    SamplePattern { project: Id<Project>, pattern: Id<Pattern>, document: Option<Id<Document>>, origin: [f64; 2], step: [f64; 2], width: u16, height: u16 },
}
```

### qry:material.list — List materials

- **Satisfies:** REQ-ART-018, REQ-ART-031
- **Gating:** REQ-ART-018, REQ-ART-031, REQ-UI-380, REQ-UI-757, REQ-UI-873
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, family: Option<MaterialFamily> }`.
- **Result:** the materials of the project library, ordered by id.
- **Errors:** `err:project.not_found` (PER, above).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `true` | `ok(material.list_of(material.library(State, Project), Family))` | `REQ-ART-018` |

```noema material.list
def material.list_of :: libraries -> option(material_family) -> array(material).
material.list_of(L, None()) := map.values(materials(L)).
material.list_of(L, Some(F)) := array.filter(material.in_family(F), map.values(materials(L))).
```

### qry:material.get — Read one material

- **Satisfies:** REQ-ART-018, REQ-ART-031
- **Gating:** REQ-ART-018, REQ-ART-031, REQ-UI-380
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, id: Id<Material> }`.
- **Result:** the `Material`.
- **Errors:** err:project.not_found, `err:material.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ material.exists(State, Project, Id)` | `err:material.not_found` | `REQ-ART-018` |
| 3 | `true` | `ok(map.get(materials(material.library(State, Project)), Id))` | `REQ-ART-018` |

### qry:material.sample_pattern — Sample a pattern on a grid

- **Satisfies:** REQ-ART-017, REQ-ART-031, REQ-ART-035
- **Gating:** REQ-ART-017, REQ-ART-031, REQ-ART-035, REQ-UI-831
- **Limits:** limit.material_grid_dim_min, limit.material_grid_dim_max
- **Parameters:** `{ project: Id<Project>, pattern: Id<Pattern>, document: Option<Id<Document>>, origin: [f64; 2], step: [f64; 2], width: u16, height: u16 }`. Sample `(i, j)` is taken at metric `origin + (i, j) * step`, for `i` in `0 .. width` and `j` in `0 .. height`.
  - `document: None` samples the library pattern. Each sample is `sample_pattern(&pattern_lattice(p, ppm)?, metric_fixed(point, ppm)?)` with `p` the library `Pattern` and `ppm` the `pixels_per_metre` of the project art direction, so the editor shows the values of the canonical renderer (ADR-0428).
  - `document: Some(d)` samples the pattern as document `d` uses it (`pattern-tunes.md`, Effective pattern). `p` is `effective_pattern(p, art)` and `ppm` is the `pixels_per_metre` of `art`, where `art` is `effective_art_direction(state, Some(d))`: the document's override when it has one, the project value otherwise. A tuned pattern is therefore previewed with its tune, and an untuned one with the library values.
- **Validation (AC-ART-017.5):** `origin` components are finite; `step` components are finite and nonzero; `width` and `height` are each in 1 ..= 1024. Otherwise `err:material.grid_invalid`, path `origin`, `step` or the size field.
- **Result:** `Vec<i8>` of length `width * height` with the `delta` of each sample in row-major order.
- **Errors:** err:project.not_found, `err:material.pattern_not_found`, `err:material.pattern_domain` (a sample outside the domain of AC-ART-017.4), `err:material.grid_invalid`, `err:artdir.document_not_found` (path `document`, a `Some` id that names no document of the project; AC-ART-017.7).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `Document == Some(D) and \+ document.stored.exists(State, Project, D)` | `err:artdir.document_not_found` | `AC-ART-017.7` |
| 3 | `\+ pattern.exists(State, Project, Pattern)` | `err:material.pattern_not_found` | `REQ-ART-017` |
| 4 | `material.grid_invalid(Origin, Step, Width, Height)` | `err:material.grid_invalid` | `AC-ART-017.5` |
| 5 | `material.grid_domain_exceeded(State, Project, Pattern, Document, Origin, Step, Width, Height)` | `err:material.pattern_domain` | `AC-ART-017.4` |
| 6 | `true` | `ok(material.sample_grid(State, Project, Pattern, Document, Origin, Step, Width, Height))` | `REQ-ART-017`, `REQ-ART-035` |

```noema material.sample_grid
def material.grid_invalid :: vec2 -> vec2 -> u16 -> u16 -> bool.
def material.sample_grid :: app_state -> id(project) -> id(pattern) -> option(id(document)) -> vec2 -> vec2 -> u16 -> u16 -> array(i8).
material.grid_invalid(Origin, Step, W, H) := (\+ vec2.finite(Origin)) or (\+ vec2.finite(Step)) or x(Step) == 0.0 or y(Step) == 0.0 or W < limit.material_grid_dim_min or W > limit.material_grid_dim_max or H < limit.material_grid_dim_min or H > limit.material_grid_dim_max.
material.sample_grid(State, P, Pat, Doc, Origin, Step, W, H) := array.generate(W * H, material.sample_at(State, P, Pat, Doc, Origin, Step, W)).
material.sample_at(State, P, Pat, Doc, Origin, Step, W, K) := sample_pattern(pattern_lattice(material.pattern_for(State, P, Pat, Doc), material.ppm_for(State, P, Doc)), metric_fixed(vec2(x(Origin) + float.of(K rem W) * x(Step), y(Origin) + float.of(K / W) * y(Step)), material.ppm_for(State, P, Doc))).
```

Sample `(i, j)` is entry `K = j * W + i` of the row-major result, so `i = K rem W` and `j = K / W` (non-negative operands, truncating division). The metric position is computed in `f64` as a product `float.of(i) * step` and then a sum with `origin`, per component, under the float rule of `traceability/mechanical-forms.md` section 2. `material.pattern_for` is the library pattern for `Document == None()` and `effective_pattern(p, art)` for `Some(d)` (`pattern-tunes.md`, Effective pattern); `material.ppm_for` is the `pixels_per_metre` of the project art direction, or of `effective_art_direction(state, Some(d))` (the document's override when it has one, the project value otherwise). The checks of `grid_invalid` are those of AC-ART-017.5; a valid grid is refused with `err:material.pattern_domain` when a sample lies outside the domain of AC-ART-017.4.


**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.material_materials_max` | `4096` | materials per project | `AC-ART-027.1` |
| `limit.material_patterns_max` | `1024` | patterns per project | `AC-ART-027.1` |
| `limit.material_grid_dim_min` | `1` | samples | `AC-ART-017.5` |
| `limit.material_grid_dim_max` | `1024` | samples | `AC-ART-017.5` |
