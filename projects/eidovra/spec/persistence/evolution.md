# Document evolution: stored additions, compatibility policy and crash recovery of the new records

Owner: PER. Decisions: ADR-1471 (newer documents open read-only in older readers, never lossy), ADR-1472 (every addition has a stated default and a stated migration row). Requirements: REQ-PER-190 to REQ-PER-194.
Extends `migration.md` (the chain and its rules), `autosave-recovery.md` (crash recovery) and `data-model/serialization.md` §5 (schema gate). This file lists what the project-management, scene and export additions put into stored values, how an older document and a newer one meet, and what survives a crash.

## 1. Stored additions

Every row is additive: a new field with a default, a new variant appended after the last existing one, or a new map that is empty by default. No existing field changes meaning, order or encoding. A stored record's optional tables and fields are **tagged fields** after its fixed fields (`serialization.md` §4.3, ADR-1562), so a new optional field is a minor schema change that an older reader of the same major skips by tag. [checks: AC-PER-190.2, AC-PER-190.3, AC-PER-190.4, AC-PER-191.3]

| Stored type | Addition | Default for a document written before | Where defined |
|---|---|---|---|
| `Scene` | `tile_layers`, `tile_layer_order`, `lineage`, `template`, `editing` (snap), `timeline`, `active_camera` | empty maps and lists, `None`, default snap settings, an empty timeline of duration 1 s | `environments/tile-layers.md`, `composition.md`, `scene-editing.md`, `scene-playback.md` |
| `SceneObject` | `parent`, `props` | `None`, empty | `environments/composition.md` §3.1 |
| `SceneObjectKind` | variants `Group` (2), `Nested` (3), `Camera` (4) | not present in old data | `composition.md` §3.1, `scene-playback.md` §1 |
| `ObjectContent::Asset` | `overlay` | empty overlay | `composition.md` §3.1 |
| `Document` | `catalog`, `asset_lineages`, `external_links`, `tile_kits` | empty maps | `asset-catalog.md` §2, `external-changes.md` §2, `environments/tile-rules.md` §1 |
| `Project` | `library_catalog`, `export_pipelines`, `export_naming`, `engine_sync_targets` | empty maps | `asset-catalog.md` §2, `export/pipelines.md`, `export/engine-sync.md` |
| `ExportTarget` | variants `AtlasSet`, `SceneImage`, `SceneSequence`, `SceneSheet` (appended) | not present in old data | `export/multi-atlas.md`, `export/scene-export.md` |
| Object kinds of the pack | none: all additions are fields of existing kinds (`Document`, `Project`) | | `object-model.md` §3 |
| Derived kinds | `DepEdges`, `Thumbnail`, `ResolvedPlacement`, `TileChunk` | not stored; rebuilt | `dependencies-cache-gc.md` §4 |
| `Sprite` | `fx`, `hardware`, `cycles`, `palette_policy`, `material_groups`, `bake_links`, `directional_sets`, `render_references` | empty maps and lists, `None` | `editor/pixel-editor/structure/types.md` §3 (ADR-1519) |
| `LayerKind` | variants `Adjustment`, `Clone`, `Smart`, `Vector`, `Text`, `Mask { owner }` (appended) | not present in old data | `editor/pixel-editor/structure/types.md` §5, ADR-1350, ADR-1353 |
| `Libraries` | `audio`, `easings`, `camera_presets`, `lighting_presets` | empty maps | `data-model/project-document.md` §2, ADR-1507 |
| `Project` | `fx_presets`, `bitmap_fonts`, `reference_boards`, `dither_tiles`, `hw_profiles`, `atlas_sets` | empty maps | `data-model/project-document.md` §2, ADR-1507 |
| `Document` | `timelapses` | empty map | `animation/paint-timelapse.md` §3 |
| `Clip`, `Skeleton`, `Component` | new id prefixes and fields of ADR-1506, ADR-1507 (clip instances, markers, audio placements, constraints, slots, skin sets, sprite mesh; `Component` 16 to <!--n:variants:Component-->19 variants appended) | empty collections | `animation/model.md`, `rigging/data-structures.md` |
| `RenderBinding`, `BindingSource::Asset`, `SceneObject` | `time_map`, `accepted_sources`, `outfit`, `slot_choices` (ADR-1516) | identity time map, empty, `None`, empty | `rendering/camera.md` §5, `environments/model-scene.md` |
| `OverrideEntry`, baked cels | `scope`, `BakeStamp` and the pinned base (ADR-1514) | `Definition`, no stamp | `architecture/derived-content.md` §6.5 |
| `FontRef` (stored in text layers and `TextSettings`) | variant `Bitmap(BitmapFontId)` (index 2, appended) | not present in old data | `editor/pixel-editor/tools/text-tool.md` §3, `editor/non-destructive/pt-fonts.md` §2 |
| `ChannelTarget` (stored in `Channel`) | variants `LayerTransform`, `EffectParameter`, `SlotAttachment`, `ConstraintInfluence`, `LightingParameter`, `SceneObject` (indices 8 to 13, appended; ADR-1300, ADR-1511) | not present in old data | `animation/unified-timeline.md` §4 |
| `Project` | `export_naming` (a `NamingConvention` record, not a map) | the identity `NamingConvention` of `data-model/project-document.md` §2 (`case = Preserve`, empty maps, `max_len = 128`, `allowed = Unicode`, `collision = Error`) | `export/pipelines.md` |
| `Projection` | `perspective`, `ProjectionFamily::Perspective` (ADR-1517) | `None`; family unchanged | `rendering/projection.md` §1 |
| `Preferences` (preference store, not a project) | `input`, `extras`, `ViewportPrefs.layouts` | defaults; schema stays 1 (ADR-1520) | `frontend/application-shell/types.md` §2 |

The new commands add no object kind and no pack record: their effects are `Document` and `Project` values and revisions, so `pack-format.md` and `store-encoding.md` are unchanged (INV-PER-021). [checks: AC-PER-620.1]

## 2. The compatibility policy

1. **A reader never opens a newer major or minor for writing** (`serialization.md` §5, REQ-DATA-026: refused with `err:store.unsupported_format` and `known_max`). That is unchanged.
2. **Read-only view of a newer minor (ADR-1471).** A reader whose supported minor is lower than the document's but whose **major is equal** may open the project in **view mode**: the decoder ignores unknown fields and unknown trailing enum variants *for display only*, the project is marked `read_only` with reason `newer_minor`, every command that would write is refused with `err:store.read_only` (details `reason = "newer_minor"`), autosave and save are disabled, and an object whose variant the reader does not know is shown as an opaque placeholder
   with its kind name. Nothing is ever written back by a view-mode reader, so unknown data cannot be silently dropped (the lossy round trip is impossible by construction). Export from a view-mode project is allowed and carries a loss report entry for every opaque item (`export/loss-reports.md`).
3. **A reader opens every older minor and major it has a migration for**, for writing, after migrating in memory and writing the rewritten objects once on the first save (`migration.md` §2). A read-only open of an older version migrates in memory and writes nothing.
4. **Schema 1.1 (ADR-1562).** `CURRENT_SCHEMA` is (1, 1). Minor 1 is the tagged fields of `serialization.md` §4.3: the tables and fields of §1 that sit on `Project`, `Libraries`, `Document` and `Sprite` are written as tagged fields when present and not written when empty. An object of minor 0 is a record with no tagged field and reads as every one of those tables empty, so the migration of §2.1 for those rows writes nothing: a minor-0 object is read as it is and rewritten as minor 1 on the next save. From the first release onward, every row of §1 added later takes the next unused tag of its record and is a minor change.
5. **Never reuse.** An appended enum variant index, a map key or a field position is never reassigned. A removed field is kept in the schema as retired until a major bump.
6. **pixel editor compatibility is not a schema concern.** Sprite import and export are chunk-by-chunk (ADR-0490); none of the additions above is a chunk or changes one. A document with no scene, no catalog and no link exports to `.pixel-editor` byte for byte as before (INV-PER-022); richer content is reported by the loss report, never written silently (`export/loss-reports.md`).
[checks: AC-PER-191.4, AC-PER-191.5, AC-PER-191.6, AC-PER-191.7, AC-PER-191.8, AC-PER-191.9, AC-PER-191.10, AC-PER-191.2]

### 2.1 Migration rows (the specification of the first minor bump)

| Kind | From | To | Transform |
|---|---|---|---|
| `Document` | 1.0 | 1.1 | no byte change: the five tagged fields are absent, which reads as the five empty maps of §1 (`catalog`, `asset_lineages`, `external_links`, `tile_kits`, `timelapses`); leave every other field |
| `Project` | 1.0 | 1.1 | no byte change: the tagged fields are absent, which reads as the empty maps of §1 and `export_naming` as the identity convention |
| `Scene` (inside `Document`) | 1.0 | 1.1 | add the fields of §1 with their defaults; `object_order` unchanged; every `SceneObject` gains `parent = None`, `props = {}`; every `ObjectContent::Asset` gains an empty overlay |
| `Sprite` (inside `Document`) | 1.0 | 1.1 | no byte change for the tagged fields, which read as `fx`, `material_groups`, `bake_links`, `directional_sets`, `render_references` as empty maps, `cycles` as the empty list, `hardware` and `palette_policy` as `None`; every layer keeps its `kind` (the new `LayerKind` variants are only appended) |
| `Libraries` (inside `Project`) | 1.0 | 1.1 | add the four empty maps of §1 |
| `Document`, `Project` (the tables of ADR-1507) | 1.0 | 1.1 | add `timelapses` and the Project tables of §1 as empty maps (merged with the two rows above: one pass per object) |
| `Clip`, `Skeleton`, `Component`, `ChannelTarget`, `FontRef` | 1.0 | 1.1 | every new `Clip` and `Skeleton` collection (instances, markers, audio placements, constraints, slots, skin sets) is added empty; the appended `Component`, `ChannelTarget` and `FontRef` variants are not present in old data, so no value changes |
| `RenderBinding`, `BindingSource::Asset`, `SceneObject`, `OverrideEntry`, `Projection` | 1.0 | 1.1 | `time_map` identity, `accepted_sources` empty, `outfit` `None`, `slot_choices` empty, `scope` `Definition`, `perspective` `None`; no baked cel gets a stamp (a cel without a `BakeStamp` is reported by `err:bake.no_stamp` when re-baked) |
| `ProjectRoot` | 1.0 | 1.1 | unchanged shape (a timelapse pins revisions by being named, `dependencies-cache-gc.md` §2 root 6, not by a new field) |
[checks: AC-PER-190.5, AC-PER-190.6, AC-PER-190.7, AC-PER-190.8, AC-PER-190.9, AC-PER-190.10, AC-PER-190.11, AC-PER-190.12, AC-PER-190.13, AC-PER-190.14]

**One bump (S10, owner-decided 2026-12-12).** All additions of §1 are one schema bump, 1.0 to 1.1, with the rows above, not one bump per feature. They are made in schema 1.0 and written by no release until the first released build; that build writes 1.1 and carries these rows, so no project file of 1.0 with additions exists. From the first shared file onward, every later addition is a minor bump with its own row (decision Q-PER-2). The preference store is not a project: its `schema` stays 1 and `extras` is its extension point (ADR-1520).

The transform is pure and total (it adds defaults and cannot fail), so it never raises `err:store.migration_failed`. The fixture of `migration.md` §2 rule 3 is the canonical pre-addition project of `tests/fixtures/per/v1_0_project/` and its expected post-migration encoding. [checks: PC-C4-1, AC-PER-190.15]

## 3. Crash recovery of the new operations

The new commands are commands of the same store protocol, so crash safety is the existing batch rule (`transactions.md` §3, REQ-PER-100) and no new recovery code path exists. The cases are stated so they are tested:

| Operation | What a crash can leave | Recovery |
|---|---|---|
| `project.batch_apply` | the whole append batch or none of it (one `Commit` record) | reopen shows the previous project or the fully applied one (REQ-PER-162) |
| `dep.repair` | as above | as above |
| `revision.asset_restore` | one revision or none | as above |
| a thumbnail or dependency-edge derivation | a partial cache pack record | the derived record failed its checksum and is ignored; it is rebuilt on demand (INV-PER-009) |
| a hash job or an external reload in flight | no stored change (a reload commits at its end in one batch) | the link is re-observed at open |
| an export or a pipeline run | files in the staging area of the destination (`export/pipelines.md` §5) | the next run, or `cmd:export.pipeline_clean`, removes staging; no half-written file is in the destination |
| autosave of a project with open batch jobs | the committed state only | `autosave-recovery.md` §4: the last committed batch |
[checks: AC-PER-192.2, AC-PER-192.3, AC-PER-192.4, AC-PER-192.5, AC-PER-192.6, AC-PER-192.7]

### REQ-PER-190 — Every added stored field has a default and a migration row
- **Statement:** Every stored addition of §1 has its default value defined, round-trips, and the first-minor migration of §2.1 maps a pre-addition project to a post-addition project with defaults, losslessly.
- **Priority:** must

#### AC-PER-190.1 — Migration fixture and round trip
- **Criterion:** The pre-addition fixture project migrates to the post-addition fixture byte for byte, every stored value of the old project is equal after migration except the added defaults, and the migrated project round-trips through encode and decode with equal canonical bytes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("per/v1_0_project"), expected(fixture("per/v1_1_project"))].
forward := [migrate_in_memory()].
backward := [encode_then_decode()].
expect := [bytes_equal(migrated_encoding, expected_encoding), old_values_preserved_except_added_defaults, bytes_equal(decoded_reencoded, migrated_encoding)].
```

#### AC-PER-190.2 — Stored additions are additive
- **Criterion:** Every stored addition row of section 1 is additive: it is a new field with a default, a new variant appended after the last existing one, or a new map empty by default. Fails when a row of the section 1 table is none of these three kinds.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(R, stored_addition_row, holds(per.addition_kind(R) == Field() or per.addition_kind(R) == AppendedVariant() or per.addition_kind(R) == EmptyDefaultMap())).
evidence := static("the rows of the stored-additions table of evolution.md section 1").
```

#### AC-PER-190.3 — A schema change keeps existing fields
- **Criterion:** A schema change changes no existing field's meaning, order or encoding: every stored field of schema 1.0 keeps its meaning, position and encoding in schema 1.1. Fails when a stored field present in schema 1.0 differs in meaning, position or encoding in schema 1.1.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, stored_field_v1_0, holds(per.meaning(F, "1.1") == per.meaning(F, "1.0") and per.position(F, "1.1") == per.position(F, "1.0") and per.encoding(F, "1.1") == per.encoding(F, "1.0"))).
evidence := static("schema comparison of the stored types between schema 1.0 and 1.1").
```

#### AC-PER-190.4 — An optional stored field is a tagged field
- **Criterion:** A new optional stored field is a tagged field placed after the fixed fields of its record. Fails when an optional stored field added by section 1 is a fixed field or sits before a fixed field.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, optional_stored_field, holds(per.is_tagged(F)) & holds(per.after_fixed_fields(F))).
evidence := static("the record layouts of serialization.md section 4.3").
```

#### AC-PER-190.5 — 1.0 Document migrates with no byte change
- **Criterion:** The migration of a 1.0 Document to 1.1 makes no byte change: its five tagged fields are absent and read as the empty maps catalog, asset_lineages, external_links, tile_kits and timelapses, and every other field is left as it is. Fails when a migrated Document differs in any byte from its 1.0 encoding, or one of the five maps does not read as empty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [document_bytes_after == document_bytes_before, is_empty(document.catalog) == true, is_empty(document.asset_lineages) == true, is_empty(document.external_links) == true, is_empty(document.tile_kits) == true, is_empty(document.timelapses) == true, other_document_fields_unchanged == true].
```

#### AC-PER-190.6 — 1.0 Project migrates with no byte change
- **Criterion:** The migration of a 1.0 Project to 1.1 makes no byte change: its tagged fields are absent, which reads as the empty maps of section 1 and export_naming as the identity convention. Fails when a migrated Project differs in any byte, or a map of section 1 does not read as empty, or export_naming is not the identity convention.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [project_bytes_after == project_bytes_before, is_empty(project.library_catalog) == true, is_empty(project.export_pipelines) == true, is_empty(project.engine_sync_targets) == true, is_empty(project.fx_presets) == true, is_empty(project.bitmap_fonts) == true, is_empty(project.reference_boards) == true, is_empty(project.dither_tiles) == true, is_empty(project.hw_profiles) == true, is_empty(project.atlas_sets) == true, export_naming == identity_naming_convention()].
```

#### AC-PER-190.7 — 1.0 Scene migrates with defaults
- **Criterion:** The migration of a 1.0 Scene to 1.1 adds the fields of section 1 with their defaults, leaves object_order unchanged, gives every SceneObject parent None and props empty, and gives every ObjectContent::Asset an empty overlay. Fails when object_order changes, a SceneObject has parent other than None or props other than empty, or an asset overlay is not empty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [scene_added_fields_default == true, object_order_after == object_order_before, all_scene_objects_parent_none == true, all_scene_objects_props_empty == true, all_asset_overlays_empty == true].
```

#### AC-PER-190.8 — 1.0 Sprite migrates with tagged fields read as empty
- **Criterion:** The migration of a 1.0 Sprite to 1.1 makes no byte change for its tagged fields, which read as fx, material_groups, bake_links, directional_sets and render_references as empty maps, cycles as the empty list, and hardware and palette_policy as None, and every layer keeps its kind. Fails when one of these values differs or a layer kind changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [is_empty(sprite.fx) == true, is_empty(sprite.material_groups) == true, is_empty(sprite.bake_links) == true, is_empty(sprite.directional_sets) == true, is_empty(sprite.render_references) == true, sprite.cycles == empty_list(), sprite.hardware == None(), sprite.palette_policy == None(), layer_kinds_unchanged == true].
```

#### AC-PER-190.9 — 1.0 Libraries gains four empty maps
- **Criterion:** The migration of a 1.0 Libraries to 1.1 adds the four empty maps of section 1: audio, easings, camera_presets and lighting_presets. Fails when one of these four maps is not empty after migration.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [is_empty(libraries.audio) == true, is_empty(libraries.easings) == true, is_empty(libraries.camera_presets) == true, is_empty(libraries.lighting_presets) == true].
```

#### AC-PER-190.10 — Document and Project tables added as empty maps
- **Criterion:** The migration of a 1.0 Document and Project adds timelapses and the Project tables of section 1 as empty maps: fx_presets, bitmap_fonts, reference_boards, dither_tiles, hw_profiles and atlas_sets. Fails when one of these maps is not empty after migration.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [is_empty(document.timelapses) == true, is_empty(project.fx_presets) == true, is_empty(project.bitmap_fonts) == true, is_empty(project.reference_boards) == true, is_empty(project.dither_tiles) == true, is_empty(project.hw_profiles) == true, is_empty(project.atlas_sets) == true].
```

#### AC-PER-190.11 — Clip and Skeleton collections added empty
- **Criterion:** The migration of a 1.0 Clip and Skeleton adds every new collection of section 1 (instances, markers, audio placements, constraints, slots and skin sets) empty, and the appended Component, ChannelTarget and FontRef variants change no value. Fails when one of these collections is not empty after migration or a value of Component, ChannelTarget or FontRef changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [is_empty(clip.instances) == true, is_empty(clip.markers) == true, is_empty(clip.audio_placements) == true, is_empty(skeleton.constraints) == true, is_empty(skeleton.slots) == true, is_empty(skeleton.skin_sets) == true, values_unchanged(component, channel_target, font_ref) == true].
```

#### AC-PER-190.12 — Render binding and override defaults
- **Criterion:** The migration of a 1.0 RenderBinding, BindingSource::Asset, SceneObject, OverrideEntry and Projection gives time_map the identity, accepted_sources empty, outfit None, slot_choices empty, scope Definition and perspective None, and no baked cel gets a stamp. Fails when one of these defaults differs after migration or a baked cel gets a stamp.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [time_map(render_binding) == identity_time_map(), is_empty(accepted_sources(binding_source_asset)) == true, outfit(scene_object) == None(), is_empty(slot_choices(scene_object)) == true, scope(override_entry) == Definition(), perspective(projection) == None(), baked_cels_with_stamp_after_migration == 0].
```

#### AC-PER-190.13 — Baked cel without stamp is reported on re-bake
- **Criterion:** A baked cel without a BakeStamp, once re-baked after migration, returns err:bake.no_stamp, and the migration adds no stamp. Fails when the re-bake of that cel does not return "bake.no_stamp" or the migration adds a stamp.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project"), baked_cel_without_stamp("c1")].
do := [migrate_in_memory(), rebake("c1")].
expect := [stamps_added_by_migration == 0, error_code(2) == "bake.no_stamp"].
```

#### AC-PER-190.14 — ProjectRoot keeps its shape
- **Criterion:** The migration of a 1.0 ProjectRoot to 1.1 leaves its shape unchanged, with no new field. Fails when the ProjectRoot shape differs after migration or a field is added to it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [migrate_in_memory()].
expect := [projectroot_shape_after == projectroot_shape_before, projectroot_fields_added == 0].
```

#### AC-PER-190.15 — The migration transform never fails
- **Criterion:** The migration transform of section 2 is pure and total and cannot fail, so it never returns err:store.migration_failed. Fails when a pre-addition project makes the migration return err:store.migration_failed, or the migration transform has an effect.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pre_addition_project, holds(not_err(per.migrate(P), "store.migration_failed"))) & all(P, pre_addition_project, holds(per.migration_has_no_effects(P))).
evidence := [universal, static("effects of the migration transform")].
```

### REQ-PER-191 — Older readers never write newer data
- **Statement:** A reader of the same major and a lower minor opens a newer project in view mode only; no command writes it; unknown content is shown as opaque placeholders and is never dropped; a newer major is refused.
- **Priority:** must

#### AC-PER-191.1 — View mode is read-only and lossless
- **Criterion:** For 1,000 generated newer-minor projects with unknown fields and variants, view-mode open succeeds, every write command returns `err:store.read_only` with reason `newer_minor`, the store bytes are identical before and after a session of 50 commands, and unknown variants appear as opaque items.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, newer_minor_project, holds(per.view_open_succeeds(P)) & holds(per.all_writes_refused_read_only(P)) & holds(per.store_bytes_unchanged_after_session(P)) & holds(per.unknown_shown_opaque(P))).
evidence := sampled(gen.NewerMinorProject, 1000).
```

#### AC-PER-191.2 — Newer major refused
- **Criterion:** A project of a newer major returns `err:store.unsupported_format` with `found` and `known_max`, and no view mode is offered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_major(2), reader_major(1)].
do := [open_project()].
expect := [error_code(1) == "store.unsupported_format", detail(1, "found") == 2, detail(1, "known_max") == 1, view_mode_offered == false].
```

#### AC-PER-191.3 — An older reader skips an unknown tag
- **Criterion:** An older reader of the same major skips an unknown tagged field of a record by its tag. Fails when the older reader reports a decode error or decodes the unknown tagged field.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [record_with_unknown_tag(), reader_of_same_major_and_older_minor()].
do := [decode_record()].
expect := [unknown_field_skipped == true, decode_error_count == 0].
```

#### AC-PER-191.4 — Newer minor opens in view mode
- **Criterion:** A reader of the same major and a lower minor opens a newer-minor project in view mode, with unknown fields ignored for display and the project marked read_only with reason newer_minor. Fails when such a project is not in view mode, is not marked read_only with reason newer_minor, or uses an unknown field for display.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, newer_minor_project, holds(per.open_mode(P) == View()) & holds(per.read_only_reason(P) == "newer_minor") & holds(per.unknown_fields_ignored_for_display(P))).
evidence := universal.
```

#### AC-PER-191.5 — Write commands refused in view mode
- **Criterion:** Every command that would write is refused with err:store.read_only, with details reason newer_minor, on a view-mode project. Fails when a write command on a view-mode newer-minor project returns anything other than err:store.read_only with reason newer_minor.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, newer_minor_project, all(W, write_command, holds(cmd(W, P) == Err("store.read_only")) & holds(details_reason(cmd(W, P)) == "newer_minor"))).
evidence := universal.
```

#### AC-PER-191.6 — Autosave and save disabled in view mode
- **Criterion:** While a view-mode project is open, autosave and save are disabled. Fails when autosave or save is enabled in view mode.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [newer_minor_project_in_view_mode()].
do := [autosave_tick(), save()].
expect := [autosave_enabled == false, save_enabled == false].
```

#### AC-PER-191.7 — Unknown variant shown as opaque placeholder
- **Criterion:** An object whose variant the reader does not know is shown as an opaque placeholder with its kind name. Fails when such an object is not shown as an opaque placeholder or its placeholder does not carry the kind name.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, unknown_variant_object, holds(per.shown_as_opaque(O)) & holds(per.placeholder_kind_name(O) == per.kind_name(O))).
evidence := universal.
```

#### AC-PER-191.8 — View-mode export carries a loss entry per opaque item
- **Criterion:** Export from a view-mode project is allowed and carries a loss report entry for every opaque item. Fails when the export is refused or the loss report does not have exactly one entry per opaque item.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [view_mode_project_with_opaque_items()].
do := [project_export()].
expect := [export_allowed == true, loss_report_entries == opaque_item_count()].
```

#### AC-PER-191.9 — Older document migrates in memory and is written once
- **Criterion:** A reader that opens an older minor or major for writing migrates in memory and writes the rewritten objects once, on the first save. Fails when the migration is not done in memory before the first save, or a rewritten object is written more than once.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [open_for_writing(), save()].
expect := [migrated_in_memory_before_first_save == true, writes_before_first_save == 0, max_writes_per_rewritten_object == 1].
```

#### AC-PER-191.10 — Read-only open of an older version writes nothing
- **Criterion:** A read-only open of an older version migrates in memory and writes nothing. Fails when the read-only open writes any byte or does not migrate in memory.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("per/v1_0_project")].
do := [open_read_only(), close()].
expect := [migrated_in_memory == true, bytes_written == 0, store_bytes_unchanged == true].
```

### REQ-PER-192 — Crash safety of the new operations
- **Statement:** A crash at any byte of a batch apply, a repair or an asset restore leaves the previous project or the completed one; derived data from a partial write is ignored.
- **Priority:** must

#### AC-PER-192.1 — Crash injection
- **Criterion:** For 3,000 generated operations of the three kinds and crash points at every byte of the append batch (sampled to 10,000 points), the reopened project equals the project before or after the operation, and no corrupt derived record is read.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, new_operation_crash_case, holds(per.reopened_project(C) == per.project_before(C) or per.reopened_project(C) == per.project_after(C)) & holds(per.no_corrupt_derived_read(C))).
evidence := sampled(gen.NewOperationCrashCase, 10000).
```

#### AC-PER-192.2 — Crash during project.batch_apply
- **Criterion:** A crash during project.batch_apply leaves the previous project or the fully applied one, the whole append batch or none of it. Fails when the reopened project is neither the previous nor the fully applied project, or part of the batch is applied.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_before_batch_apply("p")].
do := [crash_during("project.batch_apply"), reopen()].
expect := [reopened_equals_before_or_after == true, partial_batch_applied == false].
```

#### AC-PER-192.3 — Crash during dep.repair
- **Criterion:** A crash during dep.repair leaves the previous project or the fully applied one, the whole append batch or none of it. Fails when the reopened project is neither the previous nor the fully applied project, or part of the repair is applied.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_before_dep_repair("p")].
do := [crash_during("dep.repair"), reopen()].
expect := [reopened_equals_before_or_after == true, partial_batch_applied == false].
```

#### AC-PER-192.4 — Crash during revision.asset_restore
- **Criterion:** A crash during revision.asset_restore leaves one revision or none. Fails when after reopen two or more revisions are added by the restore or a partial revision is present.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_before_asset_restore("p")].
do := [crash_during("revision.asset_restore"), reopen()].
expect := [revisions_added_after_reopen == 0 or revisions_added_after_reopen == 1, partial_revision_present == false].
```

#### AC-PER-192.5 — Partial derived cache record is ignored and rebuilt
- **Criterion:** A partial cache pack record fails its checksum, is ignored and is rebuilt on demand. Fails when the partial record passes its checksum, is read, or is not rebuilt on demand.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [thumbnail_record_partially_written("t1")].
do := [reopen(), read_derived("t1")].
expect := [checksum_failed == true, derived_record_ignored == true, rebuilt_on_demand == true].
```

#### AC-PER-192.6 — Hash job or external reload in flight leaves no stored change
- **Criterion:** A crash during a hash job or an external reload leaves no stored change, and the link is re-observed at open. Fails when a stored change is present after reopen or the link is not re-observed at open.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_file_with_reload_in_flight("l1")].
do := [crash(), reopen()].
expect := [stored_changes_after_reopen == 0, link_observed_at_open == true].
```

#### AC-PER-192.7 — Autosave with open batch jobs recovers the last committed batch
- **Criterion:** Autosave recovery of a project with open batch jobs opens the last committed batch, the committed state only. Fails when the recovered state differs from the last committed batch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_open_batch_jobs("p")].
do := [crash(), reopen_with_autosave_recovery()].
expect := [recovered_state == last_committed_batch_state].
```

#### AC-PER-192.8 — A crash during an export or pipeline run leaves no half-written destination file

- **Criterion:** After a crash injected during an export or a pipeline run, the staging files are removed by the next run or by `cmd:export.pipeline_clean`, and no half-written file is in the destination. Fails when staging files remain after the next run and after `cmd:export.pipeline_clean`, or a half-written file is found in the destination.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with an export pipeline and its destination directory"), fault("process crash during the export write")].
do := [export_pipeline_run(), next_export_pipeline_run(), cmd:export.pipeline_clean()].
expect := [staging_files_after_next_run == 0 or staging_files_after_pipeline_clean == 0, destination_half_written_files == 0].
```

### REQ-PER-193 — pixel editor round trip is unchanged
- **Statement:** The additions change no pixel editor chunk mapping: a sprite-only document exports to `.pixel-editor` and imports back exactly as before; richer content is reported, not written.
- **Priority:** must

#### AC-PER-193.1 — Corpus regression
- **Criterion:** Over the pixel editor conformance corpus, export of each sprite from a project that has scenes, catalogs and links produces bytes equal to export from the same sprite alone, and the import of the corpus decodes to the same values as before the additions.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [pixel-editor_corpus, project_with_scenes_catalog_and_links_around_each_sprite].
reference := pixel-editor("1.3.18").
expect := [bytes_equal(export_in_rich_project, export_alone), import_values_equal_pre_addition].
```

### REQ-PER-194 — Bounded recovery
- **Statement:** Recovery after a crash opens the last committed state within a bounded time for a project of 1,024 documents and 100,000 entities, without rebuilding derived data.
- **Priority:** should

#### AC-PER-194.1 — Reopen time
- **Criterion:** Reopening a 1,024-document, 100,000-entity project after a simulated crash lists the recoverable project within 2,000 ms and opens the active document within 1,000 ms at the 95th percentile of 10 runs on HW-A.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-CAT-L".
hardware := "HW-A".
percentile := [95, 95].
threshold := [2000, 1000].
runs := 10.
```

### REQ-PER-620 — The new commands add no object kind and no pack record kind
- **Statement:** The commands that section 3 adds write no object kind and no pack record kind; their effects are Document and Project values and revisions.
- **Priority:** must

#### AC-PER-620.1 — The new commands add no object kind and no pack record kind
- **Criterion:** The new commands add no object kind and no pack record kind; their effects are Document and Project values and revisions. Fails when a new command writes an object kind or a pack record kind.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(C, new_command, holds(array.len(per.new_object_kinds(C)) == 0) & holds(array.len(per.new_pack_record_kinds(C)) == 0)).
evidence := static("the effect lists of the new commands against object-model.md section 3 and pack-format.md").
```

## 4. Invariants

### INV-PER-021 — The new commands add no pack record kind
- **Statement:** The set of object kinds of the pack is the set of `object-model.md` §3 after the additions; every new stored value is a field of an existing kind.
- **Verification:** static-analysis

```formal
statement := all(K, object_kind, holds(per.kind_in_registry(K) == per.kind_in_baseline_registry(K))).
evidence := static("traceability comparison of the object kind registry").
```

### INV-PER-022 — A document without new content encodes as before
- **Statement:** A document whose new fields hold only defaults encodes to the same canonical bytes as the encoding of the same content before the additions, apart from the schema version.
- **Verification:** property

```formal
statement := all(D, default_new_content_document, holds(per.encode_without_new_fields(D) == per.encode_with_default_new_fields_elided(D))).
evidence := universal.
```

## 5. Tests

### TEST-PER-190 — Migration suite
- **Verifies:** AC-PER-190.1, INV-PER-022
- **Method:** the fixture round trip; a property test of default elision.

### TEST-PER-191 — Compatibility suite
- **Verifies:** AC-PER-191.1, AC-PER-191.2, INV-PER-021
- **Method:** property test with generated newer-minor projects; integration test of the major gate; the static comparison of the kind registry.

### TEST-PER-192 — Crash suite
- **Verifies:** AC-PER-192.1, AC-PER-194.1, AC-PER-192.8
- **Method:** crash injection at every byte of the append batches of the three operation kinds; the reopen time regression.

### TEST-PER-193 — pixel editor regression
- **Verifies:** AC-PER-193.1
- **Method:** the pixel editor conformance corpus run through export and import in a rich project and alone.

### TEST-PER-620 — Migration rows of the additions
- **Verifies:** AC-PER-190.2, AC-PER-190.3, AC-PER-190.4, AC-PER-190.5, AC-PER-190.6, AC-PER-190.7, AC-PER-190.8, AC-PER-190.9, AC-PER-190.10, AC-PER-190.11, AC-PER-190.12, AC-PER-190.13, AC-PER-190.14, AC-PER-190.15
- **Method:** integration runs of the migration rows over the pre-addition fixture; the totality property of the transform; the static check of its purity.

### TEST-PER-621 — Older reader and view mode
- **Verifies:** AC-PER-191.3, AC-PER-191.4, AC-PER-191.5, AC-PER-191.6, AC-PER-191.7, AC-PER-191.8, AC-PER-191.9, AC-PER-191.10
- **Method:** integration runs of the view-mode, export and migrate-for-write paths; property statements over generated newer-minor projects; the skip-by-tag run.

### TEST-PER-622 — Crash of the new operations
- **Verifies:** AC-PER-192.2, AC-PER-192.3, AC-PER-192.4, AC-PER-192.5, AC-PER-192.6, AC-PER-192.7
- **Method:** crash injection at each operation followed by reopen; the derived-record checksum run; the autosave recovery run.

### TEST-PER-623 — New commands add no kind
- **Verifies:** AC-PER-620.1
- **Method:** static comparison of the effect lists of the new commands with the object-model registry.
