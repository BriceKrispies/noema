# WG-6789 fw7 follow-up ledger

Choices, citations and unsupported assumptions of the follow-up to the PRD-1, RAS-1, REN-1 and RIG-1 review.

## RAS

LEDGER RAS (fw7-followup)
AC-RAS-003.3: reading A. Prose: rect {x:0,y:0,w:65535*64,h:65535*64} on an empty buffer of that size; formal block concrete (Rgba, non-empty white -> Err("raster.tile_limit_exceeded"), raster.fill_rect_payload_allocations == 0, empty-value fill == Ok(empty buffer)). Text: pixel-buffer.md 8.3 (out_of_bounds checked first, ADR-1171 D6) makes the -2^30 origin unreachable for tile_limit_exceeded. Mode Rgba chosen as the criterion names no mode.
AC-RAS-062.2: kept guard (angles multiple of 90 excluded); prose now says so, citing 8.3 step 1 and AC-RAS-062.1 (scaling-rotation.md line 130, 357).
cmd:sprite.delete (editor/pixel-editor/structure/sprite.md): Errors += err:sprite.in_use; new row 3 `array.len(sprite.referrers(State, Document, Sprite)) > 0` -> err:sprite.in_use (REQ-ASE-400, references.md R12); old true row is now 4. Prose defines sprite.referrers = Reject rows R12, R14, R38 naming the sprite, { rule, id } sorted by rule then id, details.referrers (references.md Reject rule line 32). array.len > 0 used instead of list.nonempty to avoid an extra hole.
err:sprite.in_use defined in structure/errors.md section 1 table (the definition site of err:sprite.*).
AC-RAS-091.1: prose and block tightened to Err("sprite.in_use"); also Err("err:validate.reference_dangling") corrected to Err("validate.reference_dangling") (guide: no err: prefix).
Primitives defined as noema blocks (prose fully determines them): ras.in_byte_range (blend-modes.md, 0..=255 of INV-RAS-031), ras.numer and ras.cmix (compositing.md 8.3/8.4: N_k formula; cmix_k = mix_channel of the blend triple, as composite_over), ras.layers_without (compositing.md 8.5: list with entry I removed), dither.side, dither.m2, dither.bayer_matrix_entry (dithering.md 8.1 recursion; hand-checked M_4[0][1]=8, [1][0]=12, [2][0]=3).
Left as holes (not fully determined or the subject of their criterion): palette.* table guards (depend on undefined ASE target state), colour.rgba_to_gray / convert_colour / composite_gray (subject of criteria, definition would be tautological), dither.band_threshold (Hash branch needs u32 wrapping ops), raster.reduce_angle, palette.format_supported (tag type unstated), ras.topmost_index_at (empty-layer rule not stated), oklab/nearest scan.

## REN

AC-REN-033.2 (spec/rendering/lighting-shadows.md)
- Reading (a) adopted. Prose now: T2 <= s < T2 + H keeps band 1 (H = pixel.hysteresis_q16() = 1311, so the window holds H values); T2 + H <= s < T3 gives band 2.
- Added guard s < T3 for the second window: pixel.hysteresis (rendering/art-direction/pixel-rules.md) returns pixel.base_band(E,T) when E >= T[P] + H, and base_band is 3 for E >= T3, so "band is 2 for every s >= T2 + H" is false at s >= T3 under ART's rule. The guard is in the prose and the block.
- First window carries no T3 guard: with the preset thresholds 41039/52278/61007 (model.md ShadingBands, preset.md) T2 + H = 53589 < T3, so it is not needed.
- Block quantifies s over i32 restricted to 0..=65535 (thresholds are Q16 u16, ART's pixel.hysteresis takes i32); thresholds are those of art_direction.initial(). Residual hole: spec.ill-typed u16-vs-i32 (ART's ShadingBands.thresholds is Vec<u16> but pixel.hysteresis takes array(i32); an ART typing mismatch, not changed here).
AC-PRD-104.1 (product-platform-quality.md)
- Reading A: second clause ranges over the same prior-schema-version fixtures. Prose made explicit ("for the same fixture, adding, removing or changing a derived artifact changes no head and no content"). REQ-PER-093 statement is the source of the clause ("Adding, removing or changing a derived artifact changes no head, no revision and no document value").
- Block: all F in prior_schema_version_fixture, evidence exhaustive; type is an unknown-type hole (fixture type).
AC-PRD-061.1 (product-environment-frontend.md)
- Citation REQ-ENV-002 (extent range of a scene) corrected to REQ-ENV-005 and REQ-ENV-094: decision-table row 4 of cmd:scene.object_add (commands-scene.md) gives env.outside_extent -> err:scene.outside_extent with Ref REQ-ENV-005, REQ-ENV-094. Block already used env.outside_extent; unchanged.
AC-PRD-028.1 (product-synthesis-render.md)
- Prose changed to REQ-ART-001 whole-override rule (rendering/art-direction/requirements-model.md, REQ-ART-001 statement and AC-ART-001.1/.2: override whole when Some, project value when None, no field merge). Block rewritten: all P, D: override Some -> art.effective_art_direction(P, Some(D)) == the override value; override None -> == project value. Residual hole tr.polymorphic-definition from option.value.
Primitives defined (camera.md, block camera.value_checks, after section 2): camera.validate_export_zoom, camera.validate_display_zoom, camera.validate_pan, from camera.md section 1.1 checks 5/6 and 4.2, using limit.render_export_zoom_min/max, limit.render_display_zoom_min/max, limit.render_pan_max. Result type result(bool, str) with Ok(true) because Ok() with unit raised spec.constructor-arity.
Not defined (prose does not fully determine, or types missing): mat3.* (no mat3 type in spec), projection.invalid/degenerate (needs M and kappa blocks), camera.export_size/validate_canonical (arguments are invented buffer/view constructors), render.* case helpers, wgsl.*/naga.*/gpu.* (tool behaviours).

## RIG

LEDGER RIG (WG-6789 fw7-followup). Worktree C:/dev/eidovra-wt/fw7-followup, files under spec/rigging/.

== AC-RIG-073.2 (pixels-validation.md) ==
Choice: reading A. Question replaced by a real block (sampled(gen.AnatomicalSkeletonCase, 10000)).
- A3 prose (table row, criterion implied thresholds): "differ by more than 1e-9 relative" read as relative to the longer of the two: |l_L - l_R| > 1e-9 * max(l_L, l_R). Row of section 3.2 and criterion text corrected.
- A2 row: "A2 is silent when the variants differ" added (a Ball against a Hinge preset, Free, Fixed: not compared).
- Assumption (unsupported by text): A2 for Ball compares swing_y and swing_z each against the preset's, "exceeds by more than 0.3 rad" true if either does. The row says "a Ball swing half-angle" without naming both; swing_y/swing_z are the two half-angles of the Ball variant (section 3.1 presets).
- Assumption: Height for A1 is the skeleton height of retarget-locomotion.md section 1.3 (retarget.height over rest heads/tails); pixels-validation 3.1 says the ratio is bone length over skeleton height.
- Defined as noema (block rig.anatomical, §3.2): rig.length_ratio, rig.a1, rig.a2, rig.a3, rig.is_anatomical_issue, rig.is_warning_issue, rig.issue_on_bone. Pair issues (A3) are attached to either of the two bones (RigIssue.bone, commands.md type:RigIssue holds one bone): assumption, the text does not say which bone carries asymmetric_length.
- Holes left: gen.AnatomicalSkeletonCase / rig.anatomical_case (case types), rig.rest_heads/rest_tails (retarget-locomotion.md names).

== AC-RIG-031.2 (skinning.md) ==
Choice: reading A. Criterion prose corrected: an absent bone is err:bone.not_found (commands.md section 4.4 cmd:skin.set_weights row 10, weights.names_missing_bone); the four other classes are err:skin.influence_invalid (row 9). "rule = too_many_raw" stated for the 32-entry class (commands.md section 3 limits table row "Raw influences per vertex"). New type:WeightListRule (Negative, NonFinite, ZeroSum, TooManyRaw, AbsentBone) in skinning.md as the stratum of sampled_each(gen.RejectedWeightList, 10000) (10,000 per rule, as the criterion says).
- Not stated by any text, hence only presence is asserted: the `rule` value for Negative, NonFinite, ZeroSum (err.has_detail(R,"rule")), and the value of `vertex` (err.has_detail(R,"vertex")). Unsupported: the wording of those rule codes and which vertex index is reported.
- Verification word stays "exhaustive" (as written); evidence is sampled_each, matching the "10,000 generated lists per rule" of the criterion.
- Holes: gen.RejectedWeightList, rig.rejected_weight_list_case.

== AC-RIG-033.2 (skinning.md, commands.md) ==
Choice: reading A. Fresh-vertex rule added to remap.chain_mismatch (commands.md cmd:skin.remap_vertices prose after the decision table; skinning.md section 5 already says "Fresh vertices are allowed only in the final map"). Detail values: fresh vertex in intermediate map l: expected = l, actual = l + 1 (the level holding the fresh vertex, and the following level).
- Count classes (not stated in the text; assumption, reading C of the earlier question): first old_count differs: expected = current vertex count, actual = that old_count; consecutive maps: expected = new_count of map l, actual = old_count of map l + 1. Precedence between classes (order of the sentence: first count, consecutive, fresh) and the details of an empty chain (none) are assumptions.
- err:skin.map_mismatch error-table row (commands.md) updated.
- Noema block remap.chain (commands.md) defines remap.is_empty_origin, remap.has_fresh, remap.first_link, remap.first_fresh, remap.expected, remap.actual, remap.chain_mismatch. Translator reports remap.expected/actual ill-typed (u32 counts vs u64 levels in one detail field): left as a hole, no conversion function exists in the spec.
- Fresh-vertex conjunct: influence list == [Infl(id of export_order[skin.nearest_bone(mesh.vertex, skin.bind_bones)], 1.0)]. Holes: skin.bind_bones, node.vertex_count, case types.

== AC-RIG-063.1 vs qry:pose.locomotion row 3 (retarget-locomotion.md, commands.md) ==
Settled in favour of the blocks: retarget-locomotion.md line ~473 states gait.validate "skips leg_chain, which needs the skeleton", and gait.invalid(Gait, Step) of the table row takes no State. So a chain absent from the skeleton is err:ik.chain_not_found (row 3, REQ-RIG-061); leg_chain stays an err:pose.gait_invalid rule for "chain in the skeleton, last link not a foot" (new row 4 gait.leg_not_foot; success row now 5). Corrected: section 3.3 row, section 5 rule table row, AC-RIG-063.1 criterion (new clause for the missing chain, new conjunct and evidence gen.GaitMissingLegChain), gait.invalid prose.
- Consequence recorded: leg_chain is now checked after the skeleton row (row 2), so a gait failing leg_chain and another section 3.3 rule reports the other rule (section 5 said table order). The criterion violates exactly one field, so nothing in it changes.
- Noema block gait.chain_checks: gait.chain_absent_from, gait.names_missing_chain, gait.foot_missing_from, gait.leg_not_foot. rig.chain_ends_in_foot ("last link is a foot") is a hole: the text does not define "foot" for chains.

== AC-RIG-061.2 (retarget-locomotion.md) ==
Assumption refuted for rest_offset != 0 and fixed: the early start test of section 4.3 is |planted - T(n)| > theta with planted = rest_offset in stance from step 0, not |T(n)|. The worked-case conjunct now bounds Th with |rest_offset - T(3)| and |rest_offset - T(4)| (gait.start block, section 4.3 text "Worked case ... theta below |planted - T(4)|").

== AC-RIG-062.1 (retarget-locomotion.md) ==
Criterion prose gains "bob lies in (0, 1]" and the block the guard bob > 0 and bob <= 1: bob_range in section 3.3 admits bob = 0, where bob(n) is constantly 0 (no local minimum, minimum -bob = 0 = maximum), so "2 local minima" is false there. Prose clarification, recorded as a deviation from "any accepted gait spec".
- Left as holes: gait.bob_sample, gait.is_local_min (strictness of the local minimum is not stated: assumption "strict cyclic local minimum").

== AC-RIG-020.2 (ik.md) ==
Supported: reached = error <= tolerance (ik.md section 4.7; transform-fk.md section 5 E5), so "reached is false" == distance(end effector, target) > tolerance, as the block states. Risk only for the generator: it must produce d - hi > tolerance.

== AC-RIG-042.2 (generation.md) ==
Supported: gen.on_segment_of (distance to the segment <= GEO_EPS_POS) and gen.far_from_segment (>= 2.5 sigma_c, other bones) are the noema definitions in generation.md section 3 (line ~629-642) and the text under them. Assumption: "on the segment" is within limit.geo_eps_pos (the criterion says only "on"); the strict-largest influence and 0.89 bound are the criterion's.
Note: the block calls gen.far_from_segment with four arguments through array.all (a partial application of the five-argument definition).

== INV-RIG-001 (transform-fk.md) ==
Supported: unit rotation within GEO_EPS_UNIT is AC-RIG-010.2's tolerance (statement itself gives none). "World = parent world composed with posed local" is checked as the evaluated world == fk.world of the output pose (section 5 E3/E4 recompute forward kinematics from the final pose, section 2.2). Assumption: equality is exact (==), the text gives no tolerance for the composition.

== AC-RIG-004.2 / 005.1 / 006.1 (data-structures.md) ==
- 004.2: the decision table of cmd:rig.set_bind_pose checks value errors (row 5) before bone ids (row 6) and bind_ik (row 7). The block lacked that guard; both conjuncts now require \+ pose.value_invalid(...). Also assumed: the generator gives a valid document/asset/node/skeleton (rows 1-4).
- 005.1: V10 (pixels-validation.md) states "unit rotation and unit scale"; the tolerance GEO_EPS_UNIT is from the criterion. Assumption (unsupported): scale deviation measured as the Euclidean norm of (scale - (1,1,1)), rotation norm as | |r| - 1 | > GEO_EPS_UNIT (the form E1 of transform-fk.md section 5 uses).
- 006.1: supported by V09 and REQ-RIG-006: failing field names are the ContactPoint field names (bone, chain, offset, threshold, radius); rule chain_taken with field chain. Which field is reported when several fail is not stated: the block constrains each reported field only by implication.

== AC-RIG-021.3 / 021.5 (ik.md) ==
Defect found in checking: interior joints are p_1..p_{n-1}; ik.md 665-669 and 6.4 ("clamp of the joint at p_{k-1} ... child = bones[k-1]") make joint p_j the head of bones[j], j = 1..n-1. The blocks quantified J + 1 < len(bones), dropping the last interior joint (J = n-1). Both blocks now use J < len(bones).
- Assumption (case type): neither bones[0] nor any ancestor flagged limited, no identity fallback on any interior joint, only enabled chain, weight 1, no orientation target are conditions of ik.limited_interior_chain_case (a hole); fk.e4_received (the rotation r of section 5 E4) is an invented primitive, left as hole.

== Holes before / after (rigging/*.md, translator reasons) ==
Before: unknown-function 236, unknown-type 193, integer-literal-where-float-expected 18, ambiguous-constructor 7, operator-in-expression 6, unknown-name 6, type-arity 5, criterion-formal-question 3, uses-untyped-definition 2, constructor-arity 1, type-unknown 1, type-section-declares-no-data-type 1, case-on-non-algebraic-value 1, ill-typed 1, non-exhaustive-case 1, array-higher-order 1 (total 483).
After: 490 total (unknown-function 235, unknown-type 199, integer-literal 18, ambiguous-constructor 8, operator-in-expression 6, unknown-name 6, type-arity 5, uses-untyped-definition 4, ill-typed 3, others 1 each); criterion-is-prose 0, criterion-formal-question 0. New: unknown-type (case types and gen stratum), ill-typed +2 (remap.expected/actual), uses-untyped-definition +2 (gait.*_from).
