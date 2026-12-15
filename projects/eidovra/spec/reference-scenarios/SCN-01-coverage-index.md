# Reference scenarios — coverage of source brief section 21

Maps each mandatory workflow of `requirements/source-brief.md` section 21 to the scenario that carries it and to the
steps of that scenario that cover each clause of the workflow text. Every scenario is defined by one heading
(`SCN-01` to `SCN-06`, and `SCN-07`, the character workflow of brief section 10 with the expansion's twelve steps, `SCN-07-character-workflow.md`) with the fields Actors, Preconditions, Steps and Expected result, and each carries its own
requirements, tests and traceability table. This file defines no identifier. It records the audit of step coverage
that DEF-SCN-R3-800 asks for, made by reading the step tables of the six scenario files.

Brief section 21 closes with: "For each scenario, specify every command, state transition, relevant frontend
interaction, failure condition, expected result, and acceptance test." The step tables have one column for each of
these (`Command or query`, `State transition`, `Frontend interaction`, `Failures and recovery`, `Expected result`), and the
acceptance tests are the `TEST-SCN-*` definitions of each scenario's requirements file.

## Coverage by workflow clause

| Brief workflow | Scenario | Clause of the brief | Steps |
|---|---|---|---|
| Creature synthesis | `SCN-01` | patterned quadruped, articulated limbs, generated skeleton, collision geometry, IK targets | 4 to 9, 21, 22 |
| | | manually modify coloration | 13, 14, 15 |
| | | regenerate anatomy, reconcile the modifications | 16 to 20 |
| | | test the walking animation | 23 to 27 |
| | | export for an independent game engine | 28 to 33 |
| Interactive vegetation | `SCN-02` | generate a tree, bush and grass | 4, 6, 7 |
| | | inspect their structures | 5 |
| | | modify physical properties | 12, 13 |
| | | apply wind | 11 |
| | | move a character collider through the vegetation | 13 to 17 |
| | | observe the physical responses | 18 to 20 |
| | | export runtime representations | 21 to 23 |
| Environment synthesis | `SCN-03` | layered forest of trees, bushes, flowers, grass, rocks, terrain, water, atmospheric effects | 1 to 9, 16 to 20 |
| | | interactive creatures | 15, 37 |
| | | manually edit individual objects | 22 to 25 |
| | | change the shared art direction | 34 to 36 |
| | | inspect scene depth | 27, 28, 32, 33 |
| | | export individual assets and the complete environment | 38 to 42 |
| Traditional pixel art | `SCN-04` | sprite created by manual pixel editing, no procedural generation | 1 to 4, 11 to 13 |
| | | brushes | 9, 10, 19, 24 |
| | | selections | 14 to 16 |
| | | palettes | 5 to 8, 12, 15, 20 |
| | | layers | 17 to 23 |
| | | frame animation | 25 to 27, 29 to 33 |
| | | onion skinning | 28, 29 |
| | | sprite sheet export | 36, 37 |
| Autonomous MCP workflow | `SCN-05` | generate a family of creatures | 4 to 7 |
| | | retrieve visual previews | 9 to 11 |
| | | inspect their anatomy | 12 |
| | | correct visual deficiencies | 14, 15 |
| | | validate articulation | 8, 13 |
| | | simulate locomotion | 16 |
| | | isolated experimental revisions | 2, 18, 20 |
| | | export the accepted assets | 17, 19 |
| Cross-platform workflow | `SCN-06` | open and modify the same project in the native and the browser application | 1 to 10, 11 to 20, 21 to 26 |
| | | equivalent domain behaviour and document semantics | 13, 15, 22 |
| | | rendering | 15, 23, 24 |
| | | history | 14, 25 |
| | | export results | 9, 20, 24 |

## Open dependencies

None. `SCN-05` is defined with all four fields and a runnable Expected result: its steps 14 and 15 correct the bars stripe
duty with `cmd:artdir.set_pattern_tune`, the document-scoped carrier of `rendering/art-direction/pattern-tunes.md`
(REQ-ART-035), which changes only the document, whereas a library command such as `cmd:material.pattern_update` would change
the shared entry for every document (`persistence/library-scope.md`, REQ-PER-118). DEF-SCN-R4-630 and DEF-ART-R4-631, which
carried the earlier blocked state, are resolved in `reviews/deficiencies/`. The panel identifiers of `SCN-04` step 3 follow
`frontend/application-shell/panel-registry.md` (rulings R10.4).

## Wire-form check for all scenario payloads

Every JSON payload and expected result in `SCN-01` to `SCN-06` uses the form of `data-model/serialization.md` section 6: struct
fields and variant names in `snake_case`, a unit variant as a snake_case string (`"cel"`, `"indexed"`, `"m32"`, `"json_hash"`),
and a variant with a payload as a one-key object whose key is the snake_case variant name (`{"cel":{...}}`, `{"indexed":1}`,
`{"built_in":{...}}`). The check, run over the scenario files, is a search for a JSON object key or string value that matches
`"[A-Z][A-Za-z0-9]*"` inside a payload; it must find none, except display names (`"name"`, `"description"`) and the symbolic
revision and hash names `RB` and `H1` of the step tables. The rust-form text of `SCN-01` (`RenderBindingValue { ... }`) is
notation for a payload, not JSON, and is exempt. The binding source of `cmd:render.binding_create` is `BindingSource`
(`asset`, `pose`, `clip`, or `scene`, `bands`), which carries no `time`.
