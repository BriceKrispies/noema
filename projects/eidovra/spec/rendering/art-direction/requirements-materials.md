# Requirements: materials and patterns

These requirements define the validity of `Material` and `Pattern` (`materials-patterns.md`) and the
exact algorithms of the procedural pattern kinds. Pattern output is a tone offset only; it never
produces a colour (ADR-0400).

### REQ-ART-016 — Pattern parameter ranges and minimum period

- **Statement:** Every pattern parameter is within a fixed range, and every pattern's repeat length is large enough to be drawn in pixels for every art direction that uses it.
- **Priority:** must

#### AC-ART-016.1 — Parameter ranges

- **Criterion:** `pattern_create` and `pattern_update` accept a pattern if and only if `pattern_admitted(p, pixels_per_metre, min_pattern_period_px)` succeeds for the project art direction and for every document override of the project. That is the parameter ranges of the table in `materials-patterns.md` (for example `Stripes.duty` in the open interval `(0, 1)`, `FoliageClusters.radius_fraction` in `(0, 0.5]`), the lattice conversion rules of its `Lattice conversion` table (for example `Spots` with `r_max_q <= cell_q / 2` and `Stripes` with `duty_q` in `[1, period_q - 1]`), AC-ART-016.2 and AC-ART-016.4. Otherwise `PatternInvalid`, with the path of the failing parameter. Two examples are refused although each parameter is in range: `Spots` with `cell_m` 0.7, `radius_max_m` 0.35 at 16 pixels per metre (`r_max_q` 1434 exceeds `cell_q / 2` = 1433), and `Stripes` on axis U with `period_m` 0.125 and `duty` 0.0001 at 16 pixels per metre (`duty_q` is 0). Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pattern_command_case,
        (holds(pattern.admitted(pattern(C), pixels_per_metre(art_direction(project(C))), min_pattern_period_px(art_direction(project(C)))) \== Ok())
            => holds(cmd:material.pattern_create(C) == Err("material.pattern_invalid")
                     and artdir.error_path(cmd:material.pattern_create(C)) == pattern.failing_parameter_path(pattern(C), art_direction(project(C))))))
    & all(C, pattern_command_case, all(O, art_direction,
        (holds(array.any(document_overrides(project(C)), Same(O))
               and pattern.admitted(pattern(C), pixels_per_metre(O), min_pattern_period_px(O)) \== Ok())
            => holds(cmd:material.pattern_create(C) == Err("material.pattern_invalid")))))
    & all(C, pattern_command_case,
        (holds(pattern.admitted(pattern(C), pixels_per_metre(art_direction(project(C))), min_pattern_period_px(art_direction(project(C)))) == Ok()
               and array.all(document_overrides(project(C)), pattern.admitted_in(pattern(C))))
            => holds(is_ok(cmd:material.pattern_create(C)))))
    & all(P, spots_example_case,
        (holds(cell_m(P) == 0.7 and radius_max_m(P) == 0.35 and pixels_per_metre(P) == 16.0)
            => holds(pattern.admitted(pattern(P), pixels_per_metre(P), min_pattern_period_px(P)) == Err("material.pattern_invalid"))))
    & all(P, stripes_example_case,
        (holds(axis(P) == U() and period_m(P) == 0.125 and duty(P) == 0.0001 and pixels_per_metre(P) == 16.0)
            => holds(pattern.admitted(pattern(P), pixels_per_metre(P), min_pattern_period_px(P)) == Err("material.pattern_invalid")))).
evidence := [universal, universal, universal, universal, universal].
```

#### AC-ART-016.2 — Minimum period

- **Criterion:** A pattern is accepted for an art direction only when `pattern_repeat_m(kind) * pixels_per_metre >= min_pattern_period_px`, evaluated at zoom 1. Otherwise `PatternInvalid`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pattern_admission,
        (holds(pattern.admitted(pattern(C), pixels_per_metre(C), min_pattern_period_px(C)) == Ok())
            => holds(pattern.repeat_m(kind(pattern(C))) * pixels_per_metre(C) >= min_pattern_period_px(C))))
    & all(C, pattern_admission,
        (holds((\+ (pattern.repeat_m(kind(pattern(C))) * pixels_per_metre(C) >= min_pattern_period_px(C))))
            => holds(pattern.admitted(pattern(C), pixels_per_metre(C), min_pattern_period_px(C)) == Err("material.pattern_invalid")))).
evidence := [universal, universal].
```

#### AC-ART-016.4 — Circumferential period

- **Criterion:** `pattern_create` and `pattern_update` accept `circumferential_period_m` if and only if it is finite and in (0, 100], and `K = 256 * pixels_per_metre * circumferential_period_m` is a whole number below 2^30, and every length of the pattern marked along `t` in the table of `Lattice conversion` (`materials-patterns.md`) divides `K` exactly. The check runs at the density of the project value and of every document override, as AC-ART-016.1. Otherwise `PatternInvalid` with path `circumferential_period_m`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pattern_admission,
        holds((pattern.circumference_admitted(pattern(C), pixels_per_metre(C)))
              == (f64.finite(circumferential_period_m(pattern(C)))
                  and circumferential_period_m(pattern(C)) > 0.0 and circumferential_period_m(pattern(C)) =< 100.0
                  and f64.floor(256.0 * pixels_per_metre(C) * circumferential_period_m(pattern(C))) == 256.0 * pixels_per_metre(C) * circumferential_period_m(pattern(C))
                  and 256.0 * pixels_per_metre(C) * circumferential_period_m(pattern(C)) < 1073741824.0
                  and pattern.t_lengths_divide(pattern(C), pixels_per_metre(C)))))
    & all(C, pattern_admission,
        (holds((\+ pattern.circumference_admitted(pattern(C), pixels_per_metre(C))))
            => holds(pattern.circumference_check(pattern(C), pixels_per_metre(C)) == Err("material.pattern_invalid")
                     and artdir.error_path(pattern.circumference_check(pattern(C), pixels_per_metre(C))) == "circumferential_period_m"))).
evidence := [universal, universal].
```

#### AC-ART-016.3 — Minimum period is kept by every value change

- **Criterion:** `cmd:artdir.set_pixels_per_metre`, `cmd:artdir.set_constraints` and `cmd:artdir.apply_preset` return `err:material.pattern_invalid` with path `patterns.<id>` and leave the state unchanged when any pattern of the project library fails `pattern_admitted` (AC-ART-016.1, AC-ART-016.2, AC-ART-016.4) at the density and `min_pattern_period_px` of the art direction the command produces: the project value for `Project` scope, and the override for `Document` scope. They apply the change otherwise. For example, `set_pixels_per_metre` from 16 to 15.5 is refused while `bark-streaks` (circumferential period 3277/4096 m) is in the library, because its K = 256 * 15.5 * 3277/4096 = 3174.6875 is not whole (AC-ART-016.4). Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_art_direction(pixels_per_metre(16.0)), pattern_library([pattern("bark-streaks", circumferential_period_m(3277.0 / 4096.0))])].
do := [cmd:artdir.set_pixels_per_metre(15.5)].
expect := [result == Err("material.pattern_invalid"), error_path == pattern_id_path("bark-streaks"), project_state_unchanged == true].
```

### REQ-ART-017 — Pattern evaluation

- **Statement:** Pattern samples are computed only by the seeded streams and the formulas of `materials-patterns.md`, on grids that the sampling command validates.
- **Priority:** must

#### AC-ART-017.1 — Pattern seed

- **Criterion:** `pattern_seed(p) = Seed(0).derive(&StreamKey(p.seed_key))` using the derivation of contracts section 12, with `Seed(0)` the constant art direction root (ADR-0404). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, pattern,
        holds(pattern.seed(P) == seed.derive(Seed(0), StreamKey(seed_key(P))))).
evidence := universal.
```

#### AC-ART-017.2 — Lattice draws and value noise

- **Criterion:** `draw16(seed, ix, iy) = draw_u64(seed, pack(ix, iy)) >> 48` with `pack` as defined in `materials-patterns.md`, a value in [0, 65535]. `vnoise16` uses the Q16 smoothstep `su = min(65535, round_half_even(u * u * (196608 - 2 * u) / 2^32))` of the lattice fraction `u`, and its result is the bilinear interpolation of the four wrapped lattice values with weights `su` and `sv`, computed in `Wide<2>` where a product exceeds 32 bits (ADR-0425). Exact.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-ART-017.2 gives the full algorithms of draw16 and vnoise16, which materials-patterns.md already writes as the definitions pattern.draw16 and pattern.vnoise16. A block either calls those definitions (so the statement is the definition itself) or restates the Q16 smoothstep and the four-corner interpolation with primitives. Which form should the block take?

#### AC-ART-017.3 — Per-kind algorithms

- **Criterion:** For each `PatternKind` the sample is `feature` as computed by the integer algorithm in `materials-patterns.md` on the lattice of `pattern_lattice`, and `delta = sign(polarity)` when `feature` and `0` otherwise. For `Spots` and `FoliageClusters` the search covers the 3 by 3 cell neighbourhood. For `Scales` the row shift is `cell_w_q / 2`, rounded down, on odd rows, and `row mod 2` is the Euclidean remainder. For `Stripes` only the coordinate selected by `axis` is used. Exact.
- **Verification:** exhaustive
- **Class:** exact

- **Formal:** ? AC-ART-017.3 gives the feature rule of each PatternKind, but the 3 by 3 search of Spots and FoliageClusters and the Scales row shift have no noema definition, while the Stripes and Scales rules duplicate pattern.stripes and pattern.scales. Should the block state the feature rule of all five kinds in full, or only delta equal to the sign of polarity when the feature holds, with the kinds left to their definitions?

#### AC-ART-017.4 — Domain bound

- **Criterion:** `sample_pattern` returns `PatternDomain` (path `metric`) when a component of `surface_metric_q` has absolute value at least `2^30`, and evaluates every other input. Its input is `[i32; 2]`, so no non-finite value reaches it. A component inside the bound never causes an index or a `Wide<2>` product to leave its stated width. Exact.
- **Verification:** fuzz
- **Class:** exact

- **Formal:** ? AC-ART-017.4 has a domain rule (PatternDomain for a component of absolute value at least 2^30, evaluation for every other input) that can be stated. Its last sentence, that no index and no Wide<2> product leaves its stated width inside the bound, concerns intermediate values that no definition exposes. Should that sentence be stated over the intermediates, or is it a width argument outside the formal form?

#### AC-ART-017.6 — Circumferential periodicity

- **Criterion:** For every pattern kind, every lattice point `(s, t)` with `|s|, |t| < 2^30 - K` and the lattice `K` of `pattern_lattice`, `sample_pattern(lat, (s, t + K)) = sample_pattern(lat, (s, t))`. The check uses at least one pattern of each kind with a `t` length and one with `Stripes` along `u`. Exact.
- **Verification:** exhaustive
- **Class:** exact

- **Formal:** ? AC-ART-017.6 states the periodicity of sample_pattern at t + K for |s|, |t| < 2^30 - K, which can be stated. Its second sentence says what the check uses (at least one pattern of each kind with a t length, and one Stripes along u). Is that a requirement on the evidence (a sampling generator covering each kind) to be expressed in the evidence, or a separate statement to be left out of this block?

#### AC-ART-017.5 — Sampling grid validity

- **Criterion:** `qry:material.sample_pattern` returns `GridInvalid` (`err:material.grid_invalid`) when an `origin` component is not finite, a `step` component is not finite or is zero, or `width` or `height` is outside 1 to 1024. The error path names the offending parameter. Exact.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-ART-017.5 states the GridInvalid rule (a non-finite origin, a non-finite or zero step, a width or height outside 1 to 1024), which can be stated. It also says the error path names the offending parameter. Should the path be the parameter name (origin, step, width, height) or the component (for example origin.x)?

#### AC-ART-017.7 — Document scope of the sample query

- **Criterion:** Let pattern `p` be a `Stripes` pattern with `axis` U, `period_m` 0.5 and `duty` 0.25 in the library, and let document `D` hold the tune of `p` with `duty` 0.5 (AC-ART-035.1). For one grid `origin`, `step`, `width`, `height`, `qry:material.sample_pattern` with `document: Some(D)` returns the `delta` values of duty 0.5, `document: None` returns the `delta` values of duty 0.25, and `document: Some(E)` for a document `E` without a tune returns the values of duty 0.25. An unknown `document` id returns `err:artdir.document_not_found` with path `document`, and an unknown `pattern` returns `err:material.pattern_not_found`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(G, material.sample_grid,
        holds(material.deltas(qry:material.sample_pattern(Some(doc_d()), pattern_p(), G)) == material.stripes_u_deltas(0.5, 0.5, G)
              and material.deltas(qry:material.sample_pattern(None(), pattern_p(), G)) == material.stripes_u_deltas(0.5, 0.25, G)
              and material.deltas(qry:material.sample_pattern(Some(doc_e()), pattern_p(), G)) == material.stripes_u_deltas(0.5, 0.25, G)))
    & holds(qry:material.sample_pattern(Some(unknown_document()), pattern_p(), grid_fixture()) == Err("artdir.document_not_found")
            and artdir.error_path(qry:material.sample_pattern(Some(unknown_document()), pattern_p(), grid_fixture())) == "document"
            and qry:material.sample_pattern(None(), unknown_pattern(), grid_fixture()) == Err("material.pattern_not_found")).
evidence := [universal, concrete].
```

### REQ-ART-018 — Material validity

- **Statement:** A material refers only to existing ramps and patterns, is never both emissive and patterned or dithered, and has a unique name. A material in use cannot be removed from any document.
- **Priority:** must

#### AC-ART-018.1 — References resolve

- **Criterion:** The ramp of a material exists in the project art direction. The pattern, when present, exists in the project pattern library. A material command with an unresolved ramp reference returns `err:artdir.ramp_not_found`; with an unresolved pattern reference it returns `err:material.pattern_not_found`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, material_case,
        (holds((\+ artdir.has_ramp(art(C), ramp_of(material(C)))))
            => holds(material.command_result(C) == Err("artdir.ramp_not_found")))
      & (holds(material.pattern_unresolved(C))
            => holds(material.command_result(C) == Err("material.pattern_not_found")))).
evidence := universal.
```

#### AC-ART-018.2 — Emissive exclusivity

- **Criterion:** A material with an `emissive` rule is accepted only when `pattern` is `None` and `dither_allowed` is false. Otherwise `EmissiveInvalid`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, bool, all(P, bool, all(D, bool,
        (holds(E and (P or D)) => holds(material.check_emissive(E, P, D) == Err("material.emissive_invalid")))
      & (holds(E and (\+ P) and (\+ D)) => holds(material.check_emissive(E, P, D) == Ok()))))).
evidence := exhaustive.
```

#### AC-ART-018.3 — Names and in-use removal

- **Criterion:** Names match `[a-z0-9][a-z0-9_-]{0,63}` for materials and `[a-z0-9][a-z0-9_.-]{0,63}` for pattern `seed_key`, and names are unique within their library. A material referenced by a node of any document of the project is refused for removal with `err:material.in_use`, and a pattern referenced by a material of the project is refused with `err:material.pattern_in_use`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, str, holds(material.name_invalid(N) == (\+ str.matches(N, "[a-z0-9][a-z0-9_-]{0,63}"))))
    & all(K, str, holds(pattern.seed_key_invalid(K) == (\+ str.matches(K, "[a-z0-9][a-z0-9_.-]{0,63}"))))
    & all(L, libraries, all(I, u64, all(J, u64, (holds(I < J and J < array.len(material.names(L)))
        => holds(array.get(material.names(L), I) \== array.get(material.names(L), J))))))
    & all(C, removal_case,
        (holds(material.referenced_by_node(C)) => holds(material.remove_result(C) == Err("material.in_use"))))
    & all(C, pattern_removal_case,
        (holds(material.pattern_used_by_material(C)) => holds(material.pattern_remove_result(C) == Err("material.pattern_in_use")))).
evidence := [universal, universal, universal, universal, universal].
```

### REQ-ART-028 — Procedural texture without exemplars

- **Statement:** Surface texture is produced only by the procedural pattern kinds; no image or exemplar is an input to synthesis.
- **Priority:** must

#### AC-ART-028.1 — No image input

- **Criterion:** The pattern module of the art direction crate exposes no function that takes an image, a pixel buffer or a file path, as checked by listing the public signatures of the module. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, module_public_function, all(P, param_type,
        (holds(array.any(pattern.param_types(F), Same(P)))
            => holds(P \== ImageType() and P \== PixelBufferType() and P \== PathType())))).
evidence := static("listing the public signatures of the pattern module").
```

#### AC-ART-028.2 — Output depends only on definition and surface

- **Criterion:** For every `metric` in the finite domain of AC-ART-017.4 and every pair of patterns `p`, `q` with equal `kind`, `seed_key` and `polarity` but any `name` and `id`, `sample_pattern(p, metric)` equals `sample_pattern(q, metric)`. Exact.
- **Verification:** property
- **Class:** exact

- **Formal:** ? AC-ART-028.2 quantifies over 'the finite domain of AC-ART-017.4', but AC-ART-017.4 defines no finite domain (its domain is every [i32; 2] with both components below 2^30 in absolute value). The statement also compares sample_pattern(p, metric) for two patterns, while sample_pattern takes a PatternLattice (from pattern_lattice(p, pixels_per_metre)). Should the block quantify over that bounded metric domain and compare the lattices of p and q at one density?

### REQ-ART-032 — Material reference and flat colour

- **Statement:** A `MaterialRef` names one material of the project library, and the flat colour of a material is one palette entry that a function of the art direction and the material defines (`materials-patterns.md`, ADR-0427).
- **Priority:** must

#### AC-ART-032.1 — Reference validity

- **Criterion:** A `MaterialRef { material }` is valid if and only if `material` names a material of the project library. An unknown id is refused with `err:material.not_found` (path `material`) by the command that writes the component (`cmd:material.assign`). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, ref_case,
        holds(material.ref_valid(C) == material.in_library(library(C), material(C))))
    & all(C, ref_case,
        (holds((\+ material.in_library(library(C), material(C))))
            => holds(cmd:material.assign(C) == Err("material.not_found") and artdir.error_path(cmd:material.assign(C)) == "material"))).
evidence := [universal, universal].
```

#### AC-ART-032.2 — Flat colour value

- **Criterion:** For a material `m` without an emissive rule, `flat_colour(m, art)` equals `art.palette[ramp.steps[band_steps[(band_count - 1) / 2]]]` with integer division and alpha 255. For a material with an emissive rule it equals the palette entry of `steps[min(level, len - 1)]` of the emissive ramp. The result depends on the art direction and the material only; no pattern or roughness value enters it. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, flat_case,
        (holds(material.is_emissive(material(C)))
            => holds(material.flat_colour(material(C), art(C)) == rgba.with_alpha(palette.at(palette(art(C)), ramp_step(art(C), emissive_ramp(material(C)), int.min(emissive_level(material(C)), ramp_len(art(C), emissive_ramp(material(C))) - 1))), 255)))
      & (holds((\+ material.is_emissive(material(C))))
            => holds(material.flat_colour(material(C), art(C)) == rgba.with_alpha(palette.at(palette(art(C)), ramp_step(art(C), ramp_of(material(C)), band_steps_at(art(C), (band_count(art(C)) - 1) / 2))), 255)))).
evidence := universal.
```

### INV-ART-005 — Material references resolve

- **Statement:** Every stored material names a ramp of the project art direction and, when it has a pattern, a pattern of the project library. Removing a referenced ramp or pattern is refused.
- **Verification:** property

```formal
statement := all(C, stored_material_case,
        holds(artdir.has_ramp(art(C), ramp_of(material(C))))
      & (holds(pattern_of(material(C)) \== None())
            => holds(material.pattern_exists(library(C), pattern_of(material(C))))))
    & all(C, ramp_removal_case,
        (holds(artdir.ramp_referenced(C)) => holds(artdir.ramp_remove_result(C) == Err("artdir.ramp_in_use"))))
    & all(C, pattern_removal_case,
        (holds(material.pattern_used_by_material(C)) => holds(material.pattern_remove_result(C) == Err("material.pattern_in_use")))).
evidence := [universal, universal, universal].
```

### INV-ART-006 — Emissive exclusivity

- **Statement:** A stored emissive material has no pattern and `dither_allowed == false`.
- **Verification:** property

```formal
statement := all(C, stored_material_case,
        (holds(emissive_of(material(C)) \== None())
            => holds(pattern_of(material(C)) == None() and dither_allowed(material(C)) == false))).
evidence := universal.
```

### INV-ART-007 — Pattern domain

- **Statement:** Every metric coordinate that reaches a pattern kind satisfies the bound of AC-ART-017.4, so no evaluation leaves the lattice domain.
- **Verification:** fuzz

```formal
statement := all(M, pattern_metric,
        holds(pattern.metric_reaches_kind(M))
        => holds(int.abs(s(M)) < 1073741824 and int.abs(t(M)) < 1073741824)).
evidence := universal.
```

### INV-ART-012 — Stored patterns satisfy the minimum period

- **Statement:** For the project art direction and for every stored document override, every pattern of the project library satisfies `pattern_admitted` (AC-ART-016.1, AC-ART-016.2, AC-ART-016.4) for that art direction. A command that would break this is refused (AC-ART-016.3).
- **Verification:** property

```formal
statement := all(C, stored_art_pattern_case,
        holds(pattern.admitted(pattern(C), pixels_per_metre(art(C)), min_pattern_period_px(art(C))) == Ok())).
evidence := universal.
```

### REQ-ART-035 — A document carries its own pattern parameters

- **Statement:** A document override of the art direction can carry per-pattern parameter replacements (`PatternTune`), set and cleared by `cmd:artdir.set_pattern_tune` and `cmd:artdir.clear_pattern_tune`, so that one document uses a different stripe duty, spot size or other numeric parameter of a library pattern without any change to the shared library entry (`persistence/library-scope.md` section 1 rule 4).
- **Priority:** must

#### AC-ART-035.1 — A tune changes one document only

- **Criterion:** After `cmd:artdir.set_pattern_tune` for document D and pattern P with a `Stripes` kind of duty 0.5 where the library holds duty 0.25, `pattern_sample` of the effective pattern of D returns the samples of duty 0.5 and the effective pattern of every other document returns the samples of duty 0.25, over every surface metric of a 64 by 64 grid at the density of each document. The `Libraries::patterns` entry of P and `ProjectState` have the same `ContentHash` before and after. The command, issued from an agent envelope, is accepted and records one revision whose `moved` list names the branch of D only. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_pattern("p", Stripes(U(), 0.5, 0.25)), tune_of_document("D", "p", Stripes(U(), 0.5, 0.5)), other_documents(each_at_own_pixels_per_metre), surface_metric_grid(64, 64), actor_envelope("agent")].
do := [cmd:artdir.set_pattern_tune("D", "p", Stripes(U(), 0.5, 0.5)), pattern_sample(effective_pattern("D")), pattern_sample(effective_pattern(each_other_document))].
expect := [pattern_sample(effective_pattern("D")) == duty_samples(0.5), pattern_sample(effective_pattern(each_other_document)) == duty_samples(0.25), content_hash(libraries_patterns_entry("p")) == content_hash_before(libraries_patterns_entry("p")), content_hash(project_state) == content_hash_before(project_state), command_accepted == true, revisions_recorded == 1, moved_list == [branch_of("D")]].
```

#### AC-ART-035.2 — A tune is validated like a pattern

- **Criterion:** `cmd:artdir.set_pattern_tune` is refused with `err:material.pattern_invalid` and leaves the state unchanged if and only if the `kind` is a different `PatternKind` variant than the library pattern, or `pattern_admitted(effective, pixels_per_metre, min_pattern_period_px)` fails for the override of D (parameter ranges of AC-ART-016.1, minimum period of AC-ART-016.2, lattice integrality of AC-ART-016.4). A missing pattern is refused with `err:material.pattern_not_found`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, tune_case,
        holds((cmd:artdir.set_pattern_tune(C) == Err("material.pattern_invalid"))
              == (variant_of(tune_kind(C)) \== variant_of(kind(library_pattern(C)))
                  or pattern.admitted(pattern.with_kind(library_pattern(C), tune_kind(C)), override_pixels_per_metre(C), override_min_pattern_period_px(C)) \== Ok())))
    & all(C, tune_case,
        (holds(pattern_missing(C)) => holds(cmd:artdir.set_pattern_tune(C) == Err("material.pattern_not_found"))))
    & all(C, tune_case,
        (holds(cmd:artdir.set_pattern_tune(C) == Err("material.pattern_invalid"))
            => holds(state_unchanged(cmd:artdir.set_pattern_tune(C), C)))).
evidence := [universal, universal, universal].
```

#### AC-ART-035.3 — Tunes keep the library consistent

- **Criterion:** `cmd:material.pattern_remove` of a pattern named by a tune returns `err:material.pattern_in_use`; `cmd:material.pattern_update` that makes a stored tune inadmissible returns `err:material.pattern_invalid` with path `art_direction.pattern_tunes.<id>`; both leave the state unchanged. A tune is part of the override, so `art_direction_hash` of the override differs between a document with and without the tune. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, tune_removal_case,
        (holds(tuned(C))
            => holds(cmd:material.pattern_remove(C) == Err("material.pattern_in_use") and state_unchanged(cmd:material.pattern_remove(C), C))))
    & all(C, tune_update_case,
        (holds(tune_inadmissible_after(C))
            => holds(cmd:material.pattern_update(C) == Err("material.pattern_invalid")
                     and artdir.error_path(cmd:material.pattern_update(C)) == str.concat("art_direction.pattern_tunes.", id_text(pattern(C)))
                     and state_unchanged(cmd:material.pattern_update(C), C))))
    & all(C, override_pair_case,
        holds(artdir.hash(with_tune(C)) \== artdir.hash(without_tune(C)))).
evidence := [universal, universal, universal].
```
