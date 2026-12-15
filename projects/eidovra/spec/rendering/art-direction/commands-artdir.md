# Art direction commands and queries

These commands belong to the `artdir` namespace (contracts section 9.1). Each mutating command
carries a `scope: ArtDirScope` (`model.md`). With `Project` scope it replaces a field of the project
value. With `Document(id)` scope it replaces a field of that document's override, which must exist
(`err:artdir.no_override`). Every command validates its payload with the rules of
`requirements-model.md` before it changes state (REQ-ART-030). Every command returns its error
codes from `errors.md`. Every command and query names its project in `project: Id<Project>`: the
project whose `art_direction` (DATA `Project`) and `libraries` the command reads or writes. An unknown
project is refused with `err:project.not_found` (PER). The `Payload` and `Parameters` fields below list
the other fields. The MCP tool name is the command id with `.` replaced by
`_` (contracts section 4, rulings-r1 R7.1), so `cmd:artdir.set_palette` is the tool `artdir_set_palette`.
The CLI form is the same words joined with hyphens (REQ-ART-031).

Common rules, stated once for every mutating command below:

- **Undo:** the command is undone by the project revision cursor (PER). The undo restores the
  previous value byte for byte (AC-ART-030.3). No inverse command exists. The two exceptions of
  AC-ART-030.4 are `cmd:artdir.golden_regenerate`, which writes committed golden files, and
  `cmd:artdir.check_render`, which writes derived data only. Neither is undone and neither has an inverse.
- **Derived data:** the command changes `art_direction_hash`; the propagation rules of
  `propagation.md` apply.
- **Document scope:** the change affects only that document. The project value is never changed by
  a document-scoped command.
- **Palette indices:** no command in this file reorders a palette entry. The only removal is the trailing
  slot of `cmd:artdir.set_palette`, under its Behaviour. A command that would leave an index in use out of
  range is refused (INV-ART-011).

The decision tables of this file test, in this order for a mutating command: the project (`err:project.not_found`, stated above), the scope (`err:artdir.document_not_found`, then `err:artdir.no_override`) and then the payload; the first row that holds decides. The validity predicates named `artdir.*` that no clause defines (`artdir.bands_invalid`, `artdir.light_invalid` and the like) are the validity rules of the requirement cited in the row (`requirements-model.md`, `errors.md`). The block below fixes what every table shares.

```noema artdir.scope
def artdir.scope_document_missing :: app_state -> id(project) -> art_dir_scope -> bool.
def artdir.scope_override_missing :: app_state -> id(project) -> art_dir_scope -> bool.
def artdir.apply :: app_state -> id(project) -> art_dir_scope -> str -> artdir_value -> app_state.
def artdir.apply_hash :: app_state -> id(project) -> art_dir_scope -> str -> artdir_value -> content_hash.
artdir.scope_document_missing(State, P, Document(D)) := \+ map.has(documents(project_of(State, P)), D).
artdir.scope_document_missing(State, P, Project()) := false.
artdir.scope_override_missing(State, P, Document(D)) := \+ map.has(overrides(project_of(State, P)), D).
artdir.scope_override_missing(State, P, Project()) := false.
artdir.apply_hash(State, P, Scope, Field, Value) := artdir.hash_of(artdir.effective(artdir.apply(State, P, Scope, Field, Value), P, Scope)).
```

## Preset and scalars

### type:ArtdirCommand — Payload enum of the `artdir` namespace

- **Owner:** ART

One variant per `cmd:artdir.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ArtdirCommand {
    ApplyPreset { project: Id<Project>, scope: ArtDirScope, preset: ArtDirPreset },
    SetPixelsPerMetre { project: Id<Project>, scope: ArtDirScope, value: f64 },
    SetProjection { project: Id<Project>, scope: ArtDirScope, key: ProjectionPresetKey },
    SetPalette { project: Id<Project>, scope: ArtDirScope, entries: Vec<Rgba8> },
    RampCreate { project: Id<Project>, scope: ArtDirScope, id: RampId, steps: Vec<PaletteIndex> },
    RampDerive { project: Id<Project>, scope: ArtDirScope, id: RampId, count: u8, derivation: RampDerivation },
    RampUpdate { project: Id<Project>, scope: ArtDirScope, id: RampId, steps: Vec<PaletteIndex> },
    RampRemove { project: Id<Project>, scope: ArtDirScope, id: RampId },
    SetFamilyRamp { project: Id<Project>, scope: ArtDirScope, family: MaterialFamily, ramp: RampId },
    SetShading { project: Id<Project>, scope: ArtDirScope, shading: ShadingBands },
    SetLight { project: Id<Project>, scope: ArtDirScope, light: LightConvention },
    SetDither { project: Id<Project>, scope: ArtDirScope, dither: DitherPattern },
    SetOutline { project: Id<Project>, scope: ArtDirScope, outline: OutlinePolicy },
    SetAtmosphere { project: Id<Project>, scope: ArtDirScope, atmosphere: AtmosphericPerspective },
    SetDetail { project: Id<Project>, scope: ArtDirScope, detail: DetailDensity },
    SetScale { project: Id<Project>, scope: ArtDirScope, scale: CharacterScale },
    SetConstraints { project: Id<Project>, scope: ArtDirScope, constraints: VisualConstraints },
    OverrideCreate { project: Id<Project>, document: Id<Document> },
    OverrideRemove { project: Id<Project>, document: Id<Document> },
    CheckRender { project: Id<Project>, scope: ArtDirScope, render_hash: ContentHash },
    GoldenRegenerate { project: Id<Project>, scene: RefSceneId, view: SmolStr, reason: SmolStr, render_hash: ContentHash },
    SetPatternTune { project: Id<Project>, document: Id<Document>, pattern: Id<Pattern>, kind: PatternKind },
    ClearPatternTune { project: Id<Project>, document: Id<Document>, pattern: Id<Pattern> },
}
```

### cmd:artdir.apply_preset — Replace the art direction with a preset

- **Satisfies:** REQ-ART-029, REQ-ART-030, REQ-ART-026, REQ-ART-016
- **Gating:** REQ-ART-029, REQ-ART-030, REQ-ART-026, REQ-ART-016, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, preset: ArtDirPreset }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`, `err:artdir.no_override`, `err:material.pattern_invalid` (path `patterns.<id>`, AC-ART-016.3).
- **Undo:** through the revision cursor. The previous value is restored.
- **Surfaces:** MCP `artdir_apply_preset`; CLI `artdir apply-preset`; UI: art direction panel, action "Apply initial preset".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.preset_pattern_invalid(State, Project, Scope, Preset)` | `err:material.pattern_invalid` | `AC-ART-016.3` |
| 5 | `true` | `ok(artdir.apply(State, Project, Scope, preset, Preset), artdir.apply_hash(State, Project, Scope, preset, Preset), [])` | `REQ-ART-029` |

For a `Document` scope the preset replaces the whole override, which also clears its pattern tunes (`pattern-tunes.md`, Validity).

### cmd:artdir.set_pixels_per_metre — Set the pixel density

- **Satisfies:** REQ-ART-002, REQ-ART-016, REQ-ART-030
- **Gating:** REQ-ART-002, REQ-ART-016, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** limit.artdir_ppm_min, limit.artdir_ppm_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, value: f64 }`, accepted in [1.0, 256.0] (ADR-0423).
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.field_out_of_range` (path `pixels_per_metre`, a finite value outside the range), `err:artdir.non_finite`, `err:material.pattern_invalid` (path `patterns.<id>`, a pattern that fails `pattern_admitted` at the new value, AC-ART-016.3), `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor. The previous value is restored.
- **Surfaces:** MCP `artdir_set_pixels_per_metre`; CLI `artdir set-pixels-per-metre`; UI: art direction panel, numeric field "Pixels per metre".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ float.finite(Value)` | `err:artdir.non_finite` | `REQ-ART-002` |
| 5 | `Value < limit.artdir_ppm_min or Value > limit.artdir_ppm_max` | `err:artdir.field_out_of_range` | `REQ-ART-002`, `ADR-0423` |
| 6 | `artdir.patterns_inadmissible(State, Project, Scope, Value)` | `err:material.pattern_invalid` | `AC-ART-016.3` |
| 7 | `true` | `ok(artdir.apply(State, Project, Scope, pixels_per_metre, Value), artdir.apply_hash(State, Project, Scope, pixels_per_metre, Value), [])` | `REQ-ART-002` |

No ramp count limit applies: this command adds no ramp. A non-finite value is `err:artdir.non_finite`; `err:artdir.field_out_of_range` is only for a finite value outside the range (`errors.md`).

### cmd:artdir.set_projection — Set the projection preset

- **Satisfies:** REQ-ART-002, REQ-ART-030
- **Gating:** REQ-ART-002, REQ-ART-030, REQ-UI-752
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, key: ProjectionPresetKey }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.unknown_projection`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor. The previous value is restored.
- **Surfaces:** MCP `artdir_set_projection`; CLI `artdir set-projection`; UI: art direction panel, dropdown "Projection".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ projection.preset_known(Key)` | `err:artdir.unknown_projection` | `REQ-ART-002` |
| 5 | `true` | `ok(artdir.apply(State, Project, Scope, projection, Key), artdir.apply_hash(State, Project, Scope, projection, Key), [])` | `REQ-ART-002` |

## Palette and ramps

### cmd:artdir.set_palette — Replace the palette entries

- **Satisfies:** REQ-ART-003, REQ-ART-030
- **Gating:** REQ-ART-003, REQ-ART-030, REQ-ART-034, REQ-ART-027
- **Effects:** none
- **Limits:** limit.artdir_palette_min, limit.artdir_palette_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, entries: Vec<Rgba8> }`, each entry with alpha 255.
- **Behaviour:** entry `i` of the new palette replaces entry `i` of the old one, in place. The new length
  must be the current palette length or one less (ADR-0435); any other length is refused with
  `err:artdir.palette_invalid`, so the command never appends (appending is `cmd:artdir.ramp_derive`) and
  never removes more than the last slot. When the length is one less, the removed slot is the last one and
  it must be unreferenced: every index held by a ramp step (`ColorRamp::steps`) and by `OutlineColour::Fixed`
  must be less than the new length. No other field holds a palette index (the haze ramp and emissive rules
  reach indices through ramp steps only). The command never truncates silently.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.palette_invalid` (length 0, above 256, or neither the current length nor one less, or an alpha other than 255), `err:artdir.ramp_invalid` (a ramp step at or above the new length), `err:artdir.ramp_not_monotonic` (a ramp that would no longer be lightness ordered), `err:artdir.outline_invalid` (a fixed outline index at or above the new length), `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Index identity (ADR-0427):** the command returns no index map. Slot `i` keeps its index in every later state; only its colour changes. Every ramp, outline colour and haze index keeps its meaning as an index, and an override layer that stores indices keeps its indices without a remap. The stability rule is INV-ART-011 and REQ-ART-034.
- **Undo:** through the revision cursor. The previous value is restored. The command is refused when any existing ramp or outline index would become invalid, so it never leaves a partially valid value.
- **Surfaces:** MCP `artdir_set_palette`; CLI `artdir set-palette`; UI: palette editor, action "Replace palette".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.palette_set_invalid(State, Project, Scope, Entries)` | `err:artdir.palette_invalid` | `REQ-ART-003`, `ADR-0435`, `AC-ART-027.1` |
| 5 | `artdir.ramp_step_at_or_above(State, Project, Scope, array.len(Entries))` | `err:artdir.ramp_invalid` | `REQ-ART-003`, `INV-ART-011` |
| 6 | `artdir.ramps_not_monotonic_with(State, Project, Scope, Entries)` | `err:artdir.ramp_not_monotonic` | `REQ-ART-003` |
| 7 | `artdir.fixed_outline_at_or_above(State, Project, Scope, array.len(Entries))` | `err:artdir.outline_invalid` | `REQ-ART-003`, `INV-ART-011` |
| 8 | `true` | `ok(artdir.apply(State, Project, Scope, palette, Entries), artdir.apply_hash(State, Project, Scope, palette, Entries), [])` | `REQ-ART-003`, `REQ-ART-034` |

```noema artdir.palette_set
def artdir.palette_set_invalid :: app_state -> id(project) -> art_dir_scope -> array(rgba8) -> bool.
artdir.palette_set_invalid(State, P, Scope, Entries) := array.len(Entries) < limit.artdir_palette_min or array.len(Entries) > limit.artdir_palette_max or (array.len(Entries) \== array.len(artdir.palette_of(State, P, Scope)) and array.len(Entries) + 1 \== array.len(artdir.palette_of(State, P, Scope))) or array.any(artdir.alpha_not_opaque, Entries).
artdir.alpha_not_opaque(E) := alpha(E) \== 255.
```

Rows 5 to 7 refuse a removal of the trailing slot while a ramp step or a fixed outline index refers to it, and a replacement that makes a ramp no longer lightness ordered; the command never truncates silently. Slot `i` keeps its index (ADR-0427, INV-ART-011).

### cmd:artdir.ramp_create — Create a ramp from palette indices

- **Satisfies:** REQ-ART-003, REQ-ART-030
- **Gating:** REQ-ART-003, REQ-ART-030, REQ-ART-027, REQ-ART-031
- **Effects:** none
- **Limits:** limit.artdir_ramps_max, limit.artdir_ramp_steps_min, limit.artdir_ramp_steps_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, id: RampId, steps: Vec<PaletteIndex> }` (2 to 8 entries).
- **Result:** `RampId` of the created ramp.
- **Errors:** err:project.not_found, `err:artdir.ramp_invalid`, `err:artdir.ramp_not_monotonic`, `err:artdir.limit_reached`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_ramp_create`; CLI `artdir ramp-create`; UI: palette editor, action "New ramp".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.ramp_malformed(State, Project, Scope, Id, Steps)` | `err:artdir.ramp_invalid` | `REQ-ART-003`, `AC-ART-027.1` |
| 5 | `\+ artdir.lightness_strictly_increasing(State, Project, Scope, Steps)` | `err:artdir.ramp_not_monotonic` | `REQ-ART-003` |
| 6 | `map.size(artdir.ramps_of(State, Project, Scope)) + 1 > limit.artdir_ramps_max` | `err:artdir.limit_reached` | `AC-ART-027.1` |
| 7 | `true` | `ok(artdir.ramp_added(State, Project, Scope, Id, Steps), Id, [])` | `REQ-ART-003` |

```noema artdir.ramp_create
def artdir.ramp_malformed :: app_state -> id(project) -> art_dir_scope -> ramp_id -> array(palette_index) -> bool.
artdir.ramp_malformed(State, P, Scope, Id, Steps) := ramp_id.malformed(Id) or map.has(artdir.ramps_of(State, P, Scope), Id) or array.len(Steps) < limit.artdir_ramp_steps_min or array.len(Steps) > limit.artdir_ramp_steps_max or array.any(artdir.index_outside_palette(State, P, Scope), Steps) or array.has_repeat(Steps).
```

### cmd:artdir.ramp_derive — Derive a ramp and append its colours

- **Satisfies:** REQ-ART-006, REQ-ART-027, REQ-ART-030
- **Gating:** REQ-ART-006, REQ-ART-027, REQ-ART-030, REQ-UI-837, REQ-ART-031
- **Effects:** none
- **Limits:** limit.artdir_ramps_max, limit.artdir_palette_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, id: RampId, count: u8, derivation: RampDerivation }`. `count` is 2 to 8.
- **Result:** `RampId` of the created ramp and the palette indices appended.
- **Errors:** err:project.not_found, `err:artdir.ramp_derivation_invalid`, `err:artdir.ramp_not_monotonic`, `err:artdir.palette_full`, `err:artdir.limit_reached`, `err:artdir.ramp_invalid`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor. The appended palette entries are removed by the same undo, because they are part of the same revision.
- **Surfaces:** MCP `artdir_ramp_derive`; CLI `artdir ramp-derive`; UI: palette editor, action "Derive ramp from colour".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.derivation_invalid(Derivation, Count)` | `err:artdir.ramp_derivation_invalid` | `REQ-ART-006` |
| 5 | `\+ artdir.derived_lightness_increasing(Derivation, Count)` | `err:artdir.ramp_not_monotonic` | `REQ-ART-006` |
| 6 | `array.len(artdir.palette_of(State, Project, Scope)) + array.len(artdir.derived_entries(State, Project, Scope, Derivation, Count)) > limit.artdir_palette_max` | `err:artdir.palette_full` | `AC-ART-027.1` |
| 7 | `map.size(artdir.ramps_of(State, Project, Scope)) + 1 > limit.artdir_ramps_max` | `err:artdir.limit_reached` | `AC-ART-027.1` |
| 8 | `ramp_id.malformed(Id) or map.has(artdir.ramps_of(State, Project, Scope), Id)` | `err:artdir.ramp_invalid` | `REQ-ART-003` |
| 9 | `true` | `ok(artdir.ramp_derived(State, Project, Scope, Id, Count, Derivation), RampDerived(Id, artdir.appended_indices(State, Project, Scope, Derivation, Count)), [])` | `REQ-ART-006`, `REQ-ART-027` |

The appended palette entries and the ramp are one revision, so one undo removes both (`Undo` field). `count` in `2..=8` is checked by `artdir.derivation_invalid` with the other parameters of `RampDerivation` (AC-ART-006.2).

### cmd:artdir.ramp_update — Change the steps of a ramp

- **Satisfies:** REQ-ART-003, REQ-ART-005, REQ-ART-030
- **Gating:** REQ-ART-003, REQ-ART-005, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** limit.artdir_ramp_steps_min, limit.artdir_ramp_steps_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, id: RampId, steps: Vec<PaletteIndex> }` (2 to 8 entries).
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.ramp_not_found`, `err:artdir.ramp_invalid`, `err:artdir.ramp_not_monotonic`, `err:artdir.band_ramp_too_short`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_ramp_update`; CLI `artdir ramp-update`; UI: palette editor, ramp strip.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ map.has(artdir.ramps_of(State, Project, Scope), Id)` | `err:artdir.ramp_not_found` | `REQ-ART-003` |
| 5 | `artdir.ramp_steps_malformed(State, Project, Scope, Steps)` | `err:artdir.ramp_invalid` | `REQ-ART-003`, `AC-ART-027.1` |
| 6 | `\+ artdir.lightness_strictly_increasing(State, Project, Scope, Steps)` | `err:artdir.ramp_not_monotonic` | `REQ-ART-003` |
| 7 | `artdir.band_ramp_too_short_after(State, Project, Scope, Id, Steps)` | `err:artdir.band_ramp_too_short` | `REQ-ART-005` |
| 8 | `true` | `ok(artdir.ramp_updated(State, Project, Scope, Id, Steps), artdir.apply_hash(State, Project, Scope, ramps, Steps), [])` | `REQ-ART-003`, `REQ-ART-005` |

```noema artdir.ramp_update
def artdir.ramp_steps_malformed :: app_state -> id(project) -> art_dir_scope -> array(palette_index) -> bool.
artdir.ramp_steps_malformed(State, P, Scope, Steps) := array.len(Steps) < limit.artdir_ramp_steps_min or array.len(Steps) > limit.artdir_ramp_steps_max or array.any(artdir.index_outside_palette(State, P, Scope), Steps) or array.has_repeat(Steps).
```

### cmd:artdir.ramp_remove — Remove a ramp

- **Satisfies:** REQ-ART-004, REQ-ART-030
- **Gating:** REQ-ART-004, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, id: RampId }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.ramp_not_found`, `err:artdir.ramp_in_use`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor. The palette entries are not removed; they stay available to other ramps.
- **Surfaces:** MCP `artdir_ramp_remove`; CLI `artdir ramp-remove`; UI: palette editor, action "Delete ramp".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ map.has(artdir.ramps_of(State, Project, Scope), Id)` | `err:artdir.ramp_not_found` | `REQ-ART-004` |
| 5 | `artdir.ramp_in_use(State, Project, Scope, Id)` | `err:artdir.ramp_in_use` | `REQ-ART-004` |
| 6 | `true` | `ok(artdir.apply(State, Project, Scope, ramps, artdir.ramps_without(State, Project, Scope, Id)), artdir.apply_hash(State, Project, Scope, ramps, artdir.ramps_without(State, Project, Scope, Id)), [])` | `REQ-ART-004` |

### cmd:artdir.set_family_ramp — Set the default ramp of a family

- **Satisfies:** REQ-ART-004, REQ-ART-030
- **Gating:** REQ-ART-004, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, family: MaterialFamily, ramp: RampId }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.ramp_not_found`, `err:artdir.band_ramp_too_short`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_family_ramp`; CLI `artdir set-family-ramp`; UI: art direction panel, family table.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ map.has(artdir.ramps_of(State, Project, Scope), Ramp)` | `err:artdir.ramp_not_found` | `REQ-ART-004` |
| 5 | `artdir.band_ramp_too_short_for(State, Project, Scope, Ramp)` | `err:artdir.band_ramp_too_short` | `REQ-ART-005` |
| 6 | `true` | `ok(artdir.apply(State, Project, Scope, family_ramps, artdir.family_ramps_with(State, Project, Scope, Family, Ramp)), artdir.apply_hash(State, Project, Scope, family_ramps, artdir.family_ramps_with(State, Project, Scope, Family, Ramp)), [])` | `REQ-ART-004` |

## Shading, light, dither, outline, atmosphere, detail, scale, constraints

### cmd:artdir.set_shading — Replace the shading bands

- **Satisfies:** REQ-ART-005, REQ-ART-030
- **Gating:** REQ-ART-005, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, shading: ShadingBands }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.bands_invalid`, `err:artdir.band_ramp_too_short`, `err:artdir.dither_invalid`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_shading`; CLI `artdir set-shading`; UI: art direction panel, section "Shading".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.bands_invalid(Shading)` | `err:artdir.bands_invalid` | `REQ-ART-005` |
| 5 | `artdir.band_ramp_too_short_with(State, Project, Scope, Shading)` | `err:artdir.band_ramp_too_short` | `REQ-ART-005` |
| 6 | `artdir.dither_invalid(dither(Shading))` | `err:artdir.dither_invalid` | `REQ-ART-005` |
| 7 | `artdir.has_non_finite(Shading)` | `err:artdir.non_finite` | `REQ-ART-005` |
| 8 | `true` | `ok(artdir.apply(State, Project, Scope, shading, Shading), artdir.apply_hash(State, Project, Scope, shading, Shading), [])` | `REQ-ART-005` |

### cmd:artdir.set_light — Replace the light convention

- **Satisfies:** REQ-ART-007, REQ-ART-030
- **Gating:** REQ-ART-007, REQ-ART-030, REQ-UI-513, REQ-UI-822, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, light: LightConvention }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.light_invalid`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_light`; CLI `artdir set-light`; UI: art direction panel, section "Light".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.light_invalid(Light)` | `err:artdir.light_invalid` | `REQ-ART-007` |
| 5 | `artdir.has_non_finite(Light)` | `err:artdir.non_finite` | `REQ-ART-007` |
| 6 | `true` | `ok(artdir.apply(State, Project, Scope, light, Light), artdir.apply_hash(State, Project, Scope, light, Light), [])` | `REQ-ART-007` |

### cmd:artdir.set_dither — Replace the dither policy

- **Satisfies:** REQ-ART-011, REQ-ART-005, REQ-ART-030
- **Gating:** REQ-ART-011, REQ-ART-005, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, dither: DitherPattern }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.dither_invalid`, `err:artdir.bands_invalid`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_dither`; CLI `artdir set-dither`; UI: art direction panel, section "Dither".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.dither_invalid(Dither)` | `err:artdir.dither_invalid` | `REQ-ART-011` |
| 5 | `artdir.bands_invalid_with(State, Project, Scope, Dither)` | `err:artdir.bands_invalid` | `REQ-ART-005` |
| 6 | `artdir.has_non_finite(Dither)` | `err:artdir.non_finite` | `REQ-ART-011` |
| 7 | `true` | `ok(artdir.apply(State, Project, Scope, dither, Dither), artdir.apply_hash(State, Project, Scope, dither, Dither), [])` | `REQ-ART-011` |

### cmd:artdir.set_outline — Replace the outline policy

- **Satisfies:** REQ-ART-012, REQ-ART-030
- **Gating:** REQ-ART-012, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, outline: OutlinePolicy }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.outline_invalid`, `err:artdir.ramp_not_found`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_outline`; CLI `artdir set-outline`; UI: art direction panel, section "Outline".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.outline_invalid(State, Project, Scope, Outline)` | `err:artdir.outline_invalid` | `REQ-ART-012` |
| 5 | `artdir.outline_names_missing_ramp(State, Project, Scope, Outline)` | `err:artdir.ramp_not_found` | `REQ-ART-012` |
| 6 | `artdir.has_non_finite(Outline)` | `err:artdir.non_finite` | `REQ-ART-012` |
| 7 | `true` | `ok(artdir.apply(State, Project, Scope, outline, Outline), artdir.apply_hash(State, Project, Scope, outline, Outline), [])` | `REQ-ART-012` |

### cmd:artdir.set_atmosphere — Replace the atmospheric perspective

- **Satisfies:** REQ-ART-008, REQ-ART-013, REQ-ART-030
- **Gating:** REQ-ART-008, REQ-ART-013, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, atmosphere: AtmosphericPerspective }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.atmosphere_invalid`, `err:artdir.ramp_not_found`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_atmosphere`; CLI `artdir set-atmosphere`; UI: art direction panel, section "Atmosphere".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.atmosphere_invalid(Atmosphere)` | `err:artdir.atmosphere_invalid` | `REQ-ART-008` |
| 5 | `artdir.atmosphere_names_missing_ramp(State, Project, Scope, Atmosphere)` | `err:artdir.ramp_not_found` | `REQ-ART-008` |
| 6 | `artdir.has_non_finite(Atmosphere)` | `err:artdir.non_finite` | `REQ-ART-008` |
| 7 | `true` | `ok(artdir.apply(State, Project, Scope, atmosphere, Atmosphere), artdir.apply_hash(State, Project, Scope, atmosphere, Atmosphere), [])` | `REQ-ART-008` |

### cmd:artdir.set_detail — Replace the detail density

- **Satisfies:** REQ-ART-014, REQ-ART-030
- **Gating:** REQ-ART-014, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, detail: DetailDensity }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.detail_invalid`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_detail`; CLI `artdir set-detail`; UI: art direction panel, section "Detail".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.detail_invalid(Detail)` | `err:artdir.detail_invalid` | `REQ-ART-014` |
| 5 | `artdir.has_non_finite(Detail)` | `err:artdir.non_finite` | `REQ-ART-014` |
| 6 | `true` | `ok(artdir.apply(State, Project, Scope, detail, Detail), artdir.apply_hash(State, Project, Scope, detail, Detail), [])` | `REQ-ART-014` |

### cmd:artdir.set_scale — Replace the character scale

- **Satisfies:** REQ-ART-015, REQ-ART-030
- **Gating:** REQ-ART-015, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, scale: CharacterScale }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.scale_invalid`, `err:artdir.non_finite`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_scale`; CLI `artdir set-scale`; UI: art direction panel, section "Scale".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.scale_invalid(Scale)` | `err:artdir.scale_invalid` | `REQ-ART-015` |
| 5 | `artdir.has_non_finite(Scale)` | `err:artdir.non_finite` | `REQ-ART-015` |
| 6 | `true` | `ok(artdir.apply(State, Project, Scope, scale, Scale), artdir.apply_hash(State, Project, Scope, scale, Scale), [])` | `REQ-ART-015` |

### cmd:artdir.set_constraints — Replace the visual constraint thresholds

- **Satisfies:** REQ-ART-016, REQ-ART-020, REQ-ART-021, REQ-ART-030
- **Gating:** REQ-ART-016, REQ-ART-020, REQ-ART-021, REQ-ART-030, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, constraints: VisualConstraints }`.
- **Result:** `ContentHash` of the new effective art direction.
- **Errors:** err:project.not_found, `err:artdir.constraints_invalid`, `err:artdir.non_finite`, `err:material.pattern_invalid` (path `patterns.<id>`, a pattern that fails `pattern_admitted` at the new `min_pattern_period_px`, AC-ART-016.3), `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor.
- **Surfaces:** MCP `artdir_set_constraints`; CLI `artdir set-constraints`; UI: art direction panel, section "Constraints".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `artdir.constraints_invalid(Constraints)` | `err:artdir.constraints_invalid` | `REQ-ART-016`, `REQ-ART-020` |
| 5 | `artdir.has_non_finite(Constraints)` | `err:artdir.non_finite` | `REQ-ART-016` |
| 6 | `artdir.patterns_inadmissible_at_period(State, Project, Scope, min_pattern_period_px(Constraints))` | `err:material.pattern_invalid` | `AC-ART-016.3` |
| 7 | `true` | `ok(artdir.apply(State, Project, Scope, constraints, Constraints), artdir.apply_hash(State, Project, Scope, constraints, Constraints), [])` | `REQ-ART-016` |

## Document overrides

### cmd:artdir.override_create — Create a document override

- **Satisfies:** REQ-ART-001, REQ-ART-026, REQ-ART-030
- **Gating:** REQ-ART-001, REQ-ART-026, REQ-ART-030, REQ-UI-816, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document> }`. The override is a copy of the effective project value at the time of the command (ADR-0401).
- **Result:** `ContentHash` of the new override.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`, `err:artdir.override_exists`, `err:artdir.ramp_not_found`.
- **Undo:** through the revision cursor. The document returns to following the project value.
- **Surfaces:** MCP `artdir_override_create`; CLI `artdir override-create`; UI: document settings, action "Override art direction".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-001` |
| 3 | `map.has(overrides(project_of(State, Project)), Document)` | `err:artdir.override_exists` | `REQ-ART-001` |
| 4 | `artdir.effective_names_missing_ramp(State, Project)` | `err:artdir.ramp_not_found` | `REQ-ART-001` |
| 5 | `true` | `ok(artdir.override_added(State, Project, Document), artdir.hash_of(artdir.effective(State, Project, Document(Document))), [])` | `REQ-ART-001`, `REQ-ART-026` |

The override is a copy of the effective project value at the time of the command (ADR-0401), so the new override carries no pattern tune. The document returns to following the project value on undo.

### cmd:artdir.override_remove — Remove a document override

- **Satisfies:** REQ-ART-001, REQ-ART-026, REQ-ART-030
- **Gating:** REQ-ART-001, REQ-ART-026, REQ-ART-030, REQ-UI-422, REQ-UI-817, REQ-ART-031
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document> }`.
- **Result:** `ContentHash` of the project value now used by the document.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** through the revision cursor. The removed override value is restored byte for byte.
- **Surfaces:** MCP `artdir_override_remove`; CLI `artdir override-remove`; UI: document settings, action "Use project art direction".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-001` |
| 3 | `\+ map.has(overrides(project_of(State, Project)), Document)` | `err:artdir.no_override` | `REQ-ART-001` |
| 4 | `true` | `ok(artdir.override_removed(State, Project, Document), artdir.hash_of(artdir.project_value(State, Project)), [])` | `REQ-ART-001`, `REQ-ART-026` |

## Constraint checks

### cmd:artdir.check_render — Check a canonical render and store its report

- **Satisfies:** REQ-ART-022, REQ-ART-020, REQ-ART-021, REQ-ART-031
- **Gating:** REQ-ART-022, REQ-ART-020, REQ-ART-021, REQ-ART-031, REQ-UI-756, REQ-UI-809, REQ-UI-838, REQ-UI-871, REQ-UI-872
- **Effects:** eff:Job
- **Limits:** limit.artdir_buffer_side_max, limit.artdir_buffer_pixels_max
- **Payload:** `{ project: Id<Project>, scope: ArtDirScope, render_hash: ContentHash }` (the hash of a `RenderRequest` whose zoom is 1, stored in the derived store by REN together with the request itself).
- **Behaviour, in two steps.** The command reads the `RenderRequest` stored under `render_hash`. If no request is stored, it is refused (`err:artdir.buffer_not_found`). If the request is stored and its `ShadeBuffer` is not, the command returns `Effect::Job` of kind `CanonicalRender` (`JobKind::CanonicalRender`, owner REN) with the request as input; the completed buffer is stored by REN under `render_hash`. If the buffer is stored, the effective art direction of `scope` must have the hash `art_direction_hash` that the stored request carries (AC-ART-026.2); otherwise the command is refused with `err:artdir.scope_mismatch`. The command then builds the `CheckContext` from that art direction (which the hash fixes), the material libraries and the asset tags of the request, and returns `Effect::Job` of kind `ArtConstraintCheck` with the buffer's content hash and the context as input (`ARCH` job mechanism). When that job completes, its `EffectResult` returns to the core as `Command::EffectResult` and the `ConstraintReport` is stored in the derived store under `render_hash`, unless a report is already stored under that hash, which is then kept. A report is computed once per render hash, because the render hash fixes every input, so a second computation would be identical. A caller that receives the first step's result issues the command again; the second issue performs the check. The command is idempotent for a stored report.
- **Result:** `ContentHash` of the render request (`render_hash`), returned with the job; the report is read later through `qry:artdir.report`, which returns `ReportNotFound` until the check job has completed.
- **Errors:** err:project.not_found, `err:artdir.buffer_not_found` (no `RenderRequest` is stored for `render_hash`), `err:artdir.field_out_of_range` (path `zoom`, when the request zoom is not 1), `err:artdir.scope_mismatch` (path `scope`, when the scope's art direction hash differs from the request's `art_direction_hash`), `err:artdir.buffer_mismatch`, `err:artdir.buffer_too_large`, `err:artdir.document_not_found`, `err:artdir.no_override`.
- **Undo:** none. The command writes derived data only, keyed by the render hash, and changes no authored value (AC-ART-026.3).
- **Surfaces:** MCP `artdir_check_render`; CLI `artdir check-render`; UI: constraint panel, action "Check render".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-030` |
| 3 | `artdir.scope_override_missing(State, Project, Scope)` | `err:artdir.no_override` | `REQ-ART-030` |
| 4 | `\+ store.has_request(derived_store(State), RenderHash)` | `err:artdir.buffer_not_found` | `REQ-ART-022` |
| 5 | `zoom(store.request(derived_store(State), RenderHash)) \== 1` | `err:artdir.field_out_of_range` | `REQ-ART-022` |
| 6 | `width(store.request(derived_store(State), RenderHash)) > limit.artdir_buffer_side_max or height(store.request(derived_store(State), RenderHash)) > limit.artdir_buffer_side_max or width(store.request(derived_store(State), RenderHash)) * height(store.request(derived_store(State), RenderHash)) > limit.artdir_buffer_pixels_max` | `err:artdir.buffer_too_large` | `AC-ART-027.1` |
| 7 | `\+ store.has_buffer(derived_store(State), RenderHash)` | `ok(State, RenderHash, [Job(canonical_render_job(store.request(derived_store(State), RenderHash)))])` | `REQ-ART-022` |
| 8 | `artdir.hash_of(artdir.effective(State, Project, Scope)) \== art_direction_hash(store.request(derived_store(State), RenderHash))` | `err:artdir.scope_mismatch` | `AC-ART-026.2` |
| 9 | `artdir.buffer_inconsistent(State, RenderHash)` | `err:artdir.buffer_mismatch` | `REQ-ART-022` |
| 10 | `store.has_report(derived_store(State), RenderHash)` | `ok(State, RenderHash, [])` | `REQ-ART-022` |
| 11 | `true` | `ok(State, RenderHash, [Job(art_constraint_check_job(artdir.check_context(State, Project, Scope, RenderHash), store.buffer_hash(derived_store(State), RenderHash)))])` | `REQ-ART-022`, `AC-ART-026.3` |

The command changes no authored value and records no revision: it returns the request hash with the job of the step reached (AC-ART-026.3). Row 7 is the first step (the buffer is not stored: the job renders it) and rows 8 to 11 are the second step, taken when the buffer is stored. Row 6 is tested before either step because a request above the pixel limit is refused before any allocation (AC-ART-027.3), and the `Errors` line is a set whose order the rows define. A stored report makes the command idempotent: row 10 returns the request hash with no job, so a second check of the same buffer runs no job.

## Goldens

### cmd:artdir.golden_regenerate — Replace the golden of one scene view

- **Satisfies:** REQ-ART-024, REQ-ART-023, REQ-ART-030
- **Gating:** REQ-ART-024, REQ-ART-023, REQ-ART-030, REQ-UI-423, REQ-UI-755, REQ-UI-838, REQ-UI-839
- **Effects:** eff:Job, eff:Store
- **Limits:** limit.artdir_golden_reason_max
- **Payload:** `{ project: Id<Project>, scene: RefSceneId, view: SmolStr, reason: SmolStr, render_hash: ContentHash }` (the hash of the `RenderRequest` of that view at zoom 1 under the effective art direction of document `REF` of `reference-scenes.md` (the project value of `P`), built as in `reference-golden.md`, protocol step 2).
- **Inputs.** The transition is pure and reads only: the reference scene table of `reference-golden.md` (the version 1 set, a constant of the ART crate, from which the command takes the canvas and view names; the ENV `Scene` value of the test sources is not read); the `RenderRequest` and the `ShadeBuffer` stored under `render_hash` in the derived store, read as `cmd:artdir.check_render` reads them; and the golden's manifest entry and `GoldenRevision` history in project state.
- **Behaviour, in two steps.** Step 1: the command validates the reason (trimmed, 1 to 500 characters) and the pair `(scene, view)` against the reference scene table. It refuses an unstored request with `err:artdir.buffer_not_found`, and a request whose width and height differ from the scene canvas with `err:artdir.buffer_mismatch`. When the request is stored and its `ShadeBuffer` is not, it returns `Effect::Job` of kind `CanonicalRender` with the request as input, as `cmd:artdir.check_render` does, and changes no state. Step 2: when the `ShadeBuffer` under `render_hash` is stored, the transition encodes it with `golden_encode` (`reference-golden.md`), computes `new_digest = blake3::hash(bytes)` and compares it with the digest of the manifest entry. When the two are equal it returns success with no write and no revision (AC-ART-024.2). Otherwise, in one transition, it appends a `GoldenRevision` (previous digest, `new_digest`, the `art_direction_hash` of the stored request, the trimmed reason, the actor and the issue time) to the history, replaces the manifest entry's digest with `new_digest` (AC-ART-024.3), and returns `Effect::Store(StoreRequest)` with the encoded bytes at the golden file path of the key. A write that fails returns its error and leaves the state unchanged (AC-ART-030.1).
- **Effect sequence:** `Effect::Job(CanonicalRender)` (REN stores the buffer under `render_hash`), its `EffectResult` returned to the core, the command issued again, then `Effect::Store` with its `EffectResult`. This is the sequence of `cmd:artdir.check_render`, with the store in place of the second job (DEF-ART-R7-240).
- **Result:** the `ContentHash` of `render_hash` when step 1 returns the job; otherwise `GoldenRevision` appended, or success with no write and no revision when the digest is unchanged (AC-ART-024.2).
- **Errors:** err:project.not_found, `err:artdir.golden_reason_missing`, `err:artdir.golden_not_found`, `err:artdir.buffer_not_found`, `err:artdir.buffer_mismatch`.
- **Undo:** none. This is the explicit exception of REQ-ART-030 (AC-ART-030.4): the golden files and their manifest are committed project files that the tests compare against, and undo does not rewrite them. Every previous digest stays in the golden's `history`, so an earlier image is restored by a new regeneration with its own reason.
- **Surfaces:** MCP `artdir_golden_regenerate`; CLI `artdir golden-regenerate`; UI: golden viewer, action "Accept new output" with a reason field.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `string.length(string.trim(Reason)) < 1 or string.length(string.trim(Reason)) > limit.artdir_golden_reason_max` | `err:artdir.golden_reason_missing` | `REQ-ART-024` |
| 3 | `\+ artdir.reference_view_known(Scene, View)` | `err:artdir.golden_not_found` | `REQ-ART-024` |
| 4 | `\+ store.has_request(derived_store(State), RenderHash)` | `err:artdir.buffer_not_found` | `REQ-ART-024` |
| 5 | `width(store.request(derived_store(State), RenderHash)) \== artdir.scene_width(Scene, View) or height(store.request(derived_store(State), RenderHash)) \== artdir.scene_height(Scene, View)` | `err:artdir.buffer_mismatch` | `REQ-ART-024` |
| 6 | `\+ store.has_buffer(derived_store(State), RenderHash)` | `ok(State, RenderHash, [Job(canonical_render_job(store.request(derived_store(State), RenderHash)))])` | `REQ-ART-024` |
| 7 | `artdir.golden_digest(store.buffer(derived_store(State), RenderHash)) == artdir.manifest_digest(State, Project, Scene, View)` | `ok(State, Unchanged(), [])` | `AC-ART-024.2` |
| 8 | `true` | `ok(artdir.golden_updated(State, Project, Scene, View, Reason, RenderHash), GoldenRevision(artdir.manifest_digest(State, Project, Scene, View), artdir.golden_digest(store.buffer(derived_store(State), RenderHash))), [Store(write_file(artdir.golden_path(Scene, View), golden_encode(store.buffer(derived_store(State), RenderHash))))])` | `AC-ART-024.3`, `REQ-ART-024` |

Row 2 trims the reason and then counts its characters (1 to 500). Row 7 is `success with no write and no revision` (AC-ART-024.2); its result is the distinct value `Unchanged()`. In row 8 the transition appends the `GoldenRevision` (previous digest, new digest, `art_direction_hash` of the stored request, the trimmed reason, the actor and the issue time) to the history and replaces the digest of the manifest entry (AC-ART-024.3); `new_digest = blake3::hash(golden_encode(buffer))`. The command is not undone (AC-ART-030.4) and its effect is the file store only.

## Queries

### type:ArtdirQuery — Payload enum of the `artdir` namespace

- **Owner:** ART

One variant per `qry:artdir.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ArtdirQuery {
    Effective { project: Id<Project>, scope: ArtDirScope },
    KeyLight { project: Id<Project>, scope: ArtDirScope },
    Report { project: Id<Project>, render_hash: ContentHash },
    GoldenStatus { project: Id<Project>, document: Id<Document> },
}
```

### qry:artdir.effective — Read the effective art direction

- **Satisfies:** REQ-ART-001, REQ-ART-031
- **Gating:** REQ-ART-001, REQ-ART-031, REQ-UI-420, REQ-UI-831, REQ-UI-835
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, scope: ArtDirScope }`.
- **Result:** the effective `ArtDirection` and its `ContentHash`.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-001` |
| 3 | `true` | `ok(EffectiveArt(artdir.effective(State, Project, Scope), artdir.hash_of(artdir.effective(State, Project, Scope))))` | `REQ-ART-001`, `REQ-ART-031` |

### qry:artdir.key_light — Read the key light of the effective art direction

- **Satisfies:** REQ-ART-007, REQ-ART-031
- **Gating:** REQ-ART-007, REQ-ART-031
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, scope: ArtDirScope }`.
- **Result:** the effective `LightConvention` (`to_light`, `cast_shadow_zeroes_diffuse`), which is the only light of the art direction (ADR-0417). The light overlay of the viewport reads this value; no other light query exists.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `artdir.scope_document_missing(State, Project, Scope)` | `err:artdir.document_not_found` | `REQ-ART-007` |
| 3 | `true` | `ok(light(artdir.effective(State, Project, Scope)))` | `REQ-ART-007`, `REQ-ART-031` |

### qry:artdir.report — Read a stored constraint report

- **Satisfies:** REQ-ART-022, REQ-ART-031
- **Gating:** REQ-ART-022, REQ-ART-031, REQ-UI-424, REQ-UI-756, REQ-UI-808, REQ-UI-871, REQ-UI-872
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, render_hash: ContentHash }`.
- **Result:** the stored `ConstraintReport` for that render request. It is present only after `cmd:artdir.check_render` for the same hash has completed; a render that has not been checked has no report, and the query says so.
- **Not-checked state:** the query may return `err:artdir.report_not_found` for any render hash the project uses, including the hash of a render the constraint panel displays, for as long as no check of that hash has completed. This is the normal state of a render that has not been checked, not a failure; the panel shows it as "not checked" and offers `cmd:artdir.check_render` (`constraints-metrics.md`, Interaction behaviour). The report of a hash is stored once, by the completed `ArtConstraintCheck` job, and no other path writes it (AC-ART-022.5).
- **Errors:** err:project.not_found, `err:artdir.report_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ store.has_report(derived_store(State), RenderHash)` | `err:artdir.report_not_found` | `AC-ART-022.5` |
| 3 | `true` | `ok(store.report(derived_store(State), RenderHash))` | `REQ-ART-022` |

### qry:artdir.golden_status — Read the golden match state of a document's reference views

- **Satisfies:** REQ-ART-024, REQ-ART-031
- **Gating:** REQ-ART-024, REQ-ART-031, REQ-UI-424
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document> }`.
- **Result:** `Vec<GoldenStatus>` (`reference-golden.md`, `type:GoldenStatus`), one row per `GoldenKey` in the project's golden manifest, ordered by `GoldenKey` (scene, then view, then width). Each row holds the key, the current golden digest (`GoldenManifestEntry::digest`), the digest of the stored canonical render of that view under the effective art direction of `document` (`None` when no such render is stored), and a state `Match`, `Differs` or `NotRendered`. The stored render of a row is found by building the `RenderRequest` of the view at zoom 1 with the effective art direction of `document`, taking its render hash, and reading the `ShadeBuffer` that REN stored under that hash in the derived store; its digest is the BLAKE3 digest of that buffer encoded in the golden format (`reference-golden.md`). The state is `NotRendered` when no `ShadeBuffer` is stored under the hash, `Match` when both digests are equal, and `Differs` otherwise. Only digests are compared. The query renders nothing, writes nothing and reads no pixel.
- **Errors:** err:project.not_found, `err:artdir.document_not_found`.
- **Surfaces:** MCP `artdir_golden_status`; CLI `artdir golden-status`; UI: the golden line of the art direction panel, which shows "N of M golden images match" where N is the count of `Match` rows and M the count of rows.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-ART-030` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:artdir.document_not_found` | `REQ-ART-024` |
| 3 | `true` | `ok(artdir.golden_status_rows(State, Project, Document))` | `REQ-ART-024` |

```noema artdir.golden_status
def artdir.golden_state :: option(digest) -> digest -> golden_state.
artdir.golden_state(None(), _) := NotRendered().
artdir.golden_state(Some(Rendered), Manifest) := (Rendered == Manifest -> Match() ; Differs()).
```


**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.artdir_ppm_min` | `1.0` | pixels per metre | `ADR-0423` |
| `limit.artdir_ppm_max` | `256.0` | pixels per metre | `ADR-0423` |
| `limit.artdir_palette_min` | `1` | entries | `AC-ART-027.1` |
| `limit.artdir_palette_max` | `256` | entries | `AC-ART-027.1` |
| `limit.artdir_ramps_max` | `64` | ramps | `AC-ART-027.1` |
| `limit.artdir_ramp_steps_min` | `2` | steps | `AC-ART-027.1` |
| `limit.artdir_ramp_steps_max` | `8` | steps | `AC-ART-027.1` |
| `limit.artdir_buffer_side_max` | `16384` | pixels | `AC-ART-027.1` |
| `limit.artdir_buffer_pixels_max` | `4194304` | pixels | `AC-ART-027.1` |
| `limit.artdir_golden_reason_max` | `500` | characters | `REQ-ART-024` |
