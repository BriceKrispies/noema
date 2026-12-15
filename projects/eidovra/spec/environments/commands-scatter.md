# Commands: scatter

Owner: ENV. Namespace `scatter` (contracts §9.1). Payload enum `ScatterCommand`, reached from `Command::Scatter`
(architecture/commands.md §1). Gates and shared rules: the end of `commands-scene.md`.

### type:ScatterCommand — Payload enum of the `scatter` namespace

- **Owner:** ENV

```rust
pub enum ScatterCommand {
    RuleCreate     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, value: ScatterRuleValue },
    RuleUpdate     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, value: ScatterRuleValue },
    RuleDelete     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule> },
    OverrideSet   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: DerivationKey, edit: ObjectOverride },
    OverrideClear { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: DerivationKey },
    BakeTile       { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, tile: TileIndex },
}

/// Writable fields of a scatter rule (everything except `id`). `stream_key` and `allow_submerged` are explicit.
pub struct ScatterRuleValue {
    pub name: EnvName,
    pub stream_key: StreamKeyValue,             // scatter.md §1.1
    pub members: Vec<Member>,
    pub biomes: Vec<Id<Biome>>,
    pub density_per_m2: f64,
    pub density_field: Option<ParamField>,
    pub elevation_m: FieldRange,
    pub slope_rad: FieldRange,
    pub moisture: FieldRange,
    pub temperature: FieldRange,
    pub scale: FieldRange,
    pub spacing: Spacing,
    pub cluster: Option<Cluster>,
    pub exclusions: Vec<ExclusionRule>,
    pub allow_submerged: bool,
}
```

Every payload field is explicit. The override payload is the stored value `ObjectOverride` (model-scene); the caller reads
the member's `MemberFingerprint` from `qry:scatter.preview_tile` and supplies it, so no command evaluates a tile
(ADR-0708).


### Decision table vocabulary

The remaining predicates and state functions of the tables of this file are declared by signature only; each is named by the section it serves and is defined by the Algorithm or the cited section of that unit (the parameter types are given as `any` where the specification states no type name).

```noema env.commands_scatter_vocabulary
def env.content_missing_asset :: any -> any -> any -> bool.
def env.content_missing_instance :: any -> any -> any -> bool.
def env.override_content_ok :: app_state -> id(document) -> object_override -> bool.
def scatter.bake_name_too_long :: app_state -> id(document) -> id(scene) -> id(scatter_rule) -> tile_index -> bool.
def scatter.baked_ids :: any -> any -> any -> any -> any -> any -> any.
def scatter.key_is_member_key :: derivation_key -> bool.
def scatter.key_rule :: any -> any.
def scatter.key_tile :: any -> any.
def scatter.name_taken :: any -> any -> any -> bool.
def scatter.orphans_in_tile :: any -> any -> any -> any -> any -> any.
def scatter.override_count_after_bake :: any -> any -> any -> any -> any -> any.
def scatter.override_empty :: object_override -> bool.
def scatter.override_removed :: app_state -> id(document) -> id(scene) -> derivation_key -> app_state.
def scatter.override_stored :: app_state -> id(document) -> id(scene) -> derivation_key -> object_override -> app_state.
def scatter.referrers :: any -> any -> any.
def scatter.resolved_value :: any -> any -> any.
def scatter.rule_created :: app_state -> replica_id -> id(document) -> id(scene) -> scatter_rule_value -> app_state.
def scatter.rule_removed :: app_state -> id(document) -> id(scene) -> id(scatter_rule) -> app_state.
def scatter.rule_replaced :: app_state -> id(document) -> id(scene) -> id(scatter_rule) -> scatter_rule_value -> app_state.
def scatter.stream_key_bad_grammar :: any -> bool.
def scatter.stream_key_taken :: any -> any -> any -> bool.
def scatter.tile_baked :: app_state -> replica_id -> id(document) -> id(scene) -> id(scatter_rule) -> tile_index -> app_state.
def scatter.tile_in_extent :: any -> any -> bool.
def scatter.tile_placements :: any -> any -> any -> any -> any -> any.
```

## Commands

### cmd:scatter.rule_create — Create a scatter rule

- **Satisfies:** REQ-ENV-040, REQ-ENV-041, REQ-ENV-042
- **Gating:** REQ-ENV-040, REQ-ENV-041, REQ-ENV-042, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** limit.env_biomes_per_rule_max, limit.env_candidates_per_tile_max, limit.env_cluster_mean_max, limit.env_cluster_radius_max_m, limit.env_elevation_abs_max_m, limit.env_exclusion_radius_max_m, limit.env_exclusions_max, limit.env_members_max, limit.env_placement_scale_max, limit.env_placement_scale_min, limit.env_scatter_rules_max, limit.env_scene_extent_max_m, limit.env_spacing_max_m, limit.env_spacing_min_m
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, value: ScatterRuleValue }`
- **Result:** `Id<ScatterRule>`.
- **Errors:** `err:scene.not_found`, `err:scatter.name_taken`, `err:scatter.stream_key_taken`, `err:scatter.invalid_range`, `err:scatter.density_exceeds_spacing`, `err:scatter.members_invalid`, `err:scatter.biome_not_found`, `err:scatter.cluster_invalid`, `err:scatter.exclusion_invalid`, `err:scatter.limit_exceeded`, `err:asset.not_found` (a member asset is not in the project), `err:generator.instance_not_found`, `err:validate.id_exhausted`, `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the rule.
- **Surfaces:** MCP `scatter_rule_create`; CLI `eidovra scatter rule create`; UI: the `+ rule` control of `ui:panel.scatter_rules` (panels/scatter-rules.md).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `scatter.name_taken(env.scene(State, Document, Scene), name(Value), None())` | `err:scatter.name_taken` | `REQ-ENV-040` |
| 5 | `scatter.stream_key_taken(env.scene(State, Document, Scene), stream_key(Value), None())` | `err:scatter.stream_key_taken` | `REQ-ENV-042` |
| 6 | `\+ scatter.ranges_ok(env.tile_m(tile_m(chunking(env.scene(State, Document, Scene)))), Value)` | `err:scatter.invalid_range` | `REQ-ENV-041` |
| 7 | `\+ scatter.density_ok(density_per_m2(Value), min_distance_m(spacing(Value)))` | `err:scatter.density_exceeds_spacing` | `REQ-ENV-041` |
| 8 | `\+ scatter.members_ok(members(Value))` | `err:scatter.members_invalid` | `REQ-ENV-051` |
| 9 | `\+ scatter.biomes_ok(env.scene(State, Document, Scene), biomes(Value))` | `err:scatter.biome_not_found` | `REQ-ENV-041` |
| 10 | `\+ scatter.cluster_ok(cluster(Value))` | `err:scatter.cluster_invalid` | `REQ-ENV-047` |
| 11 | `\+ scatter.exclusions_ok(env.scene(State, Document, Scene), exclusions(Value), env.tile_m(tile_m(chunking(env.scene(State, Document, Scene)))), None())` | `err:scatter.exclusion_invalid` | `REQ-ENV-050` |
| 12 | `map.size(scatter_rules(env.scene(State, Document, Scene))) >= limit.env_scatter_rules_max` | `err:scatter.limit_exceeded` | `REQ-ENV-040` |
| 13 | `env.content_missing_asset(State, Document, members(Value))` | `err:asset.not_found` | `REQ-ENV-007` |
| 14 | `env.content_missing_instance(State, Document, members(Value))` | `err:generator.instance_not_found` | `REQ-ENV-007` |
| 15 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-040`, `ADR-0201` |
| 16 | `(\+ env.name_ok(name(Value))) or scatter.stream_key_bad_grammar(stream_key(Value))` | `err:validate.invalid_name` | `REQ-ENV-042` |
| 17 | `true` | `ok(scatter.rule_created(State, Replica, Document, Scene, Value), env.created_id(State, Replica), [Emit(scene.changed(Document, Scene, [f]))])` | `REQ-ENV-040`, `REQ-ENV-042` |

`Value` stands for the payload `value`. `scatter.ranges_ok`, `scatter.density_ok`, `scatter.members_ok`, `scatter.biomes_ok`, `scatter.cluster_ok` and `scatter.exclusions_ok` are the validation rows of `scatter.md` section 5, written below; the rows follow the order of the `Errors` line after the gates of rows 1 and 2, so the first failing row decides. `None()` as the last argument of the name and key tests means no rule is excluded from the uniqueness test.

```noema scatter.rule_validation
def scatter.spacing_ok :: f64 -> f64 -> bool.
scatter.spacing_ok(R, T) :=
    R >= limit.env_spacing_min_m and R =< math.min(limit.env_spacing_max_m, T)
    and (4.0 * ((T + R) * (T + R))) / (math.pi * (R * R)) =< u64.to_f64(limit.env_candidates_per_tile_max).

def scatter.scale_ok :: field_range -> bool.
scatter.scale_ok(S) :=
    field_range.min(S) =< field_range.max(S)
    and field_range.min(S) >= limit.env_placement_scale_min and field_range.max(S) =< limit.env_placement_scale_max.

def scatter.filter_range_ok :: field_range -> f64 -> f64 -> bool.
scatter.filter_range_ok(R, Lo, Hi) :=
    f64.finite(field_range.min(R)) and f64.finite(field_range.max(R))
    and Lo =< field_range.min(R) and field_range.min(R) =< field_range.max(R) and field_range.max(R) =< Hi.

def scatter.ranges_ok :: f64 -> scatter_rule_value -> bool.
scatter.ranges_ok(T, V) :=
    scatter.spacing_ok(min_distance_m(spacing(V)), T) and scatter.scale_ok(scale(V))
    and scatter.filter_range_ok(elevation_m(V), 0.0 - limit.env_elevation_abs_max_m, limit.env_elevation_abs_max_m)
    and scatter.filter_range_ok(slope_rad(V), 0.0, math.pi / 2.0)
    and scatter.filter_range_ok(moisture(V), 0.0, 1.0)
    and scatter.filter_range_ok(temperature(V), 0.0, 1.0).

def scatter.density_ok :: f64 -> f64 -> bool.
scatter.density_ok(D, R) := f64.finite(D) and D > 0.0 and D * math.pi * (R * R) =< 1.0.

def scatter.member_ok :: member -> bool.
scatter.member_ok(M) :=
    f64.finite(weight(M)) and weight(M) > 0.0
    and f64.finite(footprint_m(M)) and footprint_m(M) > 0.0 and footprint_m(M) =< limit.env_scene_extent_max_m.

def scatter.members_ok :: array(member) -> bool.
scatter.members_ok(Ms) :=
    array.len(Ms) >= 1 and array.len(Ms) =< limit.env_members_max and array.all(Ms, scatter.member_ok).

def scatter.biomes_ok :: scene -> array(id(biome)) -> bool.
scatter.biomes_ok(S, Bs) :=
    array.len(Bs) =< limit.env_biomes_per_rule_max
    and array.len(array.dedup(Bs)) == array.len(Bs)
    and array.all(Bs, scatter.biome_in_scene(S)).

def scatter.cluster_ok :: option(cluster) -> bool.
scatter.cluster_ok(None()) := true.
scatter.cluster_ok(Some(C)) :=
    f64.finite(mean_size(C)) and mean_size(C) >= 1.0 and mean_size(C) =< limit.env_cluster_mean_max
    and f64.finite(radius_m(C)) and radius_m(C) > 0.0 and radius_m(C) =< limit.env_cluster_radius_max_m.

def scatter.target_ok :: scene -> option(id(scatter_rule)) -> exclusion_target -> bool.
scatter.target_ok(_, _, AllOtherRules()) := true.
scatter.target_ok(S, Self, Rule(R)) := map.has(scatter_rules(S), R) or Self == Some(R).

def scatter.exclusion_ok :: scene -> f64 -> option(id(scatter_rule)) -> exclusion_rule -> bool.
scatter.exclusion_ok(S, T, Self, E) :=
    f64.finite(radius_m(E)) and radius_m(E) > 0.0 and radius_m(E) =< math.min(limit.env_exclusion_radius_max_m, T)
    and scatter.target_ok(S, Self, against(E)).

def scatter.exclusions_ok :: scene -> array(exclusion_rule) -> f64 -> option(id(scatter_rule)) -> bool.
scatter.exclusions_ok(S, Es, T, Self) :=
    array.len(Es) =< limit.env_exclusions_max and array.all(Es, scatter.exclusion_ok(S, T, Self)).

def scatter.exclusion_self :: array(exclusion_rule) -> option(id(scatter_rule)) -> bool.
scatter.exclusion_self(Es, Self) := array.any(Es, scatter.targets_self(Self)).
```

The block states `scatter.md` section 5 for the rule payload. Every `f64` operation is the correctly rounded IEEE operation (contracts section 10 rule 2). `math.pi` is the `f64` nearest to the real number pi, `math.min` of two finite `f64` is the smaller of the two, and `u64.to_f64` of a limit (an integer at most 2^53) is exact. f64 arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; the products and quotients are evaluated in the order the formula is written, and a square `R * R` is the product of the value with itself; `scatter.spacing_ok` is the first two rows of the table of section 5 (the range test and the candidate bound `4 (T + r)^2 / (pi r^2) <= MAX_CANDIDATES_PER_TILE`, both giving `err:scatter.invalid_range`), and `scatter.density_ok` is the third row (`err:scatter.density_exceeds_spacing`). The domains of the filter ranges of a rule (elevation within `limit.env_elevation_abs_max_m`, slope within `[0, pi/2]`, moisture and temperature within `[0, 1]`, `min <= max`, both finite) come from the comments of `type:ScatterRule` and `FieldRange` of `model-terrain-biome.md` section 3; a range outside its domain is refused by the validation row of `err:scatter.invalid_range` in the tables of `cmd:scatter.rule_create` and `cmd:scatter.rule_update`. `scatter.exclusion_self` holds when an exclusion targets the rule being updated; the rule created by `cmd:scatter.rule_create` has no id before the command, so `err:scatter.exclusion_self` is not an error code of that command.

Algorithm: gates; validate `value` (scatter.md §5), with `spacing.min_distance_m` and every exclusion radius at most the
tile side and the candidate bound at the scene's tile size. `id = alloc_authored::<ScatterRule>`. Resolve `stream_key`
(scatter.md §1.1): `Default` becomes the lowercase id text, `Explicit(s)` must match the grammar and be unique among the
scene's rules. Insert into `scene.scatter_rules`; class F for the new rule and `DEP` (incremental §5). The resolved key
is returned in the stored rule; a client that needs it reads the rule with `qry:scene.get`.

### cmd:scatter.rule_update — Replace a scatter rule

- **Satisfies:** REQ-ENV-040, REQ-ENV-043, REQ-ENV-044
- **Gating:** REQ-ENV-040, REQ-ENV-043, REQ-ENV-044, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-840
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, value: ScatterRuleValue }`
- **Result:** `ScatterRuleValue`, the stored value with `stream_key` resolved.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found`, `err:scatter.name_taken`, `err:scatter.stream_key_taken`, `err:scatter.invalid_range`, `err:scatter.density_exceeds_spacing`, `err:scatter.members_invalid`, `err:scatter.biome_not_found`, `err:scatter.cluster_invalid`, `err:scatter.exclusion_invalid`, `err:scatter.exclusion_self`, `err:asset.not_found`, `err:generator.instance_not_found`, `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old value.
- **Surfaces:** MCP `scatter_rule_update`; CLI `eidovra scatter rule update`; UI: the rule field controls of `ui:panel.scatter_rules` (one command per field edit).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(scatter_rules(env.scene(State, Document, Scene)), Rule)` | `err:scatter.not_found` | `REQ-ENV-040` |
| 5 | `scatter.name_taken(env.scene(State, Document, Scene), name(Value), Some(Rule))` | `err:scatter.name_taken` | `REQ-ENV-040` |
| 6 | `scatter.stream_key_taken(env.scene(State, Document, Scene), stream_key(Value), Some(Rule))` | `err:scatter.stream_key_taken` | `REQ-ENV-042` |
| 7 | `\+ scatter.ranges_ok(env.tile_m(tile_m(chunking(env.scene(State, Document, Scene)))), Value)` | `err:scatter.invalid_range` | `REQ-ENV-041` |
| 8 | `\+ scatter.density_ok(density_per_m2(Value), min_distance_m(spacing(Value)))` | `err:scatter.density_exceeds_spacing` | `REQ-ENV-041` |
| 9 | `\+ scatter.members_ok(members(Value))` | `err:scatter.members_invalid` | `REQ-ENV-051` |
| 10 | `\+ scatter.biomes_ok(env.scene(State, Document, Scene), biomes(Value))` | `err:scatter.biome_not_found` | `REQ-ENV-041` |
| 11 | `\+ scatter.cluster_ok(cluster(Value))` | `err:scatter.cluster_invalid` | `REQ-ENV-047` |
| 12 | `\+ scatter.exclusions_ok(env.scene(State, Document, Scene), exclusions(Value), env.tile_m(tile_m(chunking(env.scene(State, Document, Scene)))), Some(Rule))` | `err:scatter.exclusion_invalid` | `REQ-ENV-050` |
| 13 | `scatter.exclusion_self(exclusions(Value), Some(Rule))` | `err:scatter.exclusion_self` | `REQ-ENV-050` |
| 14 | `env.content_missing_asset(State, Document, members(Value))` | `err:asset.not_found` | `REQ-ENV-007` |
| 15 | `env.content_missing_instance(State, Document, members(Value))` | `err:generator.instance_not_found` | `REQ-ENV-007` |
| 16 | `(\+ env.name_ok(name(Value))) or scatter.stream_key_bad_grammar(stream_key(Value))` | `err:validate.invalid_name` | `REQ-ENV-042` |
| 17 | `scatter.rule_diff_classes(map.get(scatter_rules(env.scene(State, Document, Scene)), Rule), Value) == []` | `ok(scatter.rule_replaced(State, Document, Scene, Rule, Value), scatter.resolved_value(map.get(scatter_rules(env.scene(State, Document, Scene)), Rule), Value), [])` | `REQ-ENV-040`, `REQ-ENV-043`, `REQ-ENV-044` |
| 18 | `true` | `ok(scatter.rule_replaced(State, Document, Scene, Rule, Value), scatter.resolved_value(map.get(scatter_rules(env.scene(State, Document, Scene)), Rule), Value), [Emit(scene.changed(Document, Scene, scatter.rule_diff_classes(map.get(scatter_rules(env.scene(State, Document, Scene)), Rule), Value)))])` | `REQ-ENV-040`, `REQ-ENV-043`, `REQ-ENV-044` |

The classes of the event are the union of the classes of the changed fields (`incremental.md` section 6), which `scatter.rule_diff_classes(Old, Value)` returns (F for `min_distance_m`, `cluster`, `stream_key`; F of the final stage for `members` and `scale`; G for `density_per_m2`, `density_field`, the filters, `biomes` and `allow_submerged`; I for `exclusions`; none for `name`). When the diff has no class (a change of the name only, or no change), row 17 emits no event and the command records the history entry only. The key `Default` resolves to the id text of `Rule` (`scatter.md` section 1.1); `scatter.resolved_value` is `Value` with that key resolved.

The incremental class is the union of the classes of the changed fields (incremental §5, §6): F for `min_distance_m`,
`cluster`, `stream_key`; F (final stage only) for `members` and `scale`; G for `density_per_m2`, `density_field`, the
filters, `biomes` and `allow_submerged`; I for `exclusions`; none for `name`. `Default` in an update means the id text of the
rule being updated. Overrides whose fingerprints no longer match, or whose keys leave the final set, become orphans
(`scatter.md` §6.2). The `scene.changed` event of the command lists the orphan keys, and `qry:scatter.override_status`
reports them afterwards.

### cmd:scatter.rule_delete — Delete a scatter rule

- **Satisfies:** REQ-ENV-040
- **Gating:** REQ-ENV-040, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, confirm_lose: u32 }`, where `confirm_lose` is the number of member overrides keyed by the rule that the dry run reports for the same state.
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found`, `err:scatter.in_use` (another rule's exclusion names this rule; `details.referrers` lists them, DATA-style `Reject`), `err:destructive.confirm_mismatch` (details `expected`, `actual`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the rule and its member overrides.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the rule and the member overrides it holds; the dry run reports the counts by kind (the rule, and the member overrides keyed by it) and the ids in ascending order. The member overrides are counted in `confirm_lose`; a `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP `scatter_rule_delete`; CLI `eidovra scatter rule delete`; UI: the `del` control of `ui:panel.scatter_rules` (after confirmation, which shows the dry-run count of member overrides before the action is enabled).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(scatter_rules(env.scene(State, Document, Scene)), Rule)` | `err:scatter.not_found` | `REQ-ENV-040` |
| 5 | `scatter.referrers(env.scene(State, Document, Scene), Rule) \== []` | `err:scatter.in_use` | `REQ-ENV-040` |
| 6 | `ConfirmLose \== destructive.dry_run_count(State, Document, Scene, Rule)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 7 | `true` | `ok(scatter.rule_removed(State, Document, Scene, Rule), None(), [Emit(scene.changed(Document, Scene, [f]))])` | `REQ-ENV-040` |

`scatter.referrers(Scene, Rule)` lists the rules whose exclusion names `Rule` (`details.referrers`). `scatter.rule_removed` removes the rule and, in the same step, every member override keyed by the rule (Cascade). `destructive.dry_run_count(State, Document, Scene, Rule)` is the number of those member overrides.

Overrides keyed by the rule are removed by the same command (Cascade on the overrides, as DATA R20 does for overrides on
nodes), and they are counted in `confirm_lose`: deleting a holder is destructive, not an edit of a definition (INV-ARCH-025). The removal is part of the one undo step. Class F for `DEP` of the removed rule (incremental §5).

### cmd:scatter.override_set — Record a manual edit of a scatter member

- **Satisfies:** REQ-ENV-060, REQ-ENV-062, REQ-ENV-063
- **Gating:** REQ-ENV-060, REQ-ENV-062, REQ-ENV-063, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-PERF-053
- **Effects:** eff:Emit
- **Limits:** limit.env_scene_overrides_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: DerivationKey, edit: ObjectOverride }`, where `edit.fingerprint` is the
  `MemberFingerprint` of the member the caller edited (scatter.md §6.1), read from `qry:scatter.preview_tile`.
- **Result:** `ObjectOverride`, the stored value.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found` (the key's rule), `err:scatter.key_invalid` (not a member key, errors.md §5), `err:scatter.tile_out_of_extent` (the key's tile is not inside the scene tile grid), `err:scatter.override_empty` (no content field set and `hidden == false`), `err:scatter.override_content_invalid` (the replacement content is invalid, as for `scene.object_add`), `err:scene.limit_exceeded` (`MAX_SCENE_OVERRIDES` would be exceeded; `details.field = "overrides"`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the previous override entry (or its absence).
- **Surfaces:** MCP `scatter_override_set`; CLI `eidovra scatter override set`; UI: `ui:panel.scatter_rules` (preview member override); viewport member selection with move, rotate, scale, delete gizmos (sent at pointer release).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `scatter.key_is_member_key(Key) and (\+ map.has(scatter_rules(env.scene(State, Document, Scene)), scatter.key_rule(Key)))` | `err:scatter.not_found` | `REQ-ENV-062` |
| 5 | `\+ scatter.key_is_member_key(Key)` | `err:scatter.key_invalid` | `REQ-ENV-062` |
| 6 | `\+ scatter.tile_in_extent(env.scene(State, Document, Scene), scatter.key_tile(Key))` | `err:scatter.tile_out_of_extent` | `REQ-ENV-062` |
| 7 | `scatter.override_empty(Edit)` | `err:scatter.override_empty` | `REQ-ENV-062` |
| 8 | `\+ env.override_content_ok(State, Document, Edit)` | `err:scatter.override_content_invalid` | `REQ-ENV-062` |
| 9 | `(\+ map.has(overrides(env.scene(State, Document, Scene)), Key)) and map.size(overrides(env.scene(State, Document, Scene))) >= limit.env_scene_overrides_max` | `err:scene.limit_exceeded` | `REQ-ENV-062` |
| 10 | `true` | `ok(scatter.override_stored(State, Document, Scene, Key, Edit), Edit, [Emit(scene.changed(Document, Scene, [c]))])` | `REQ-ENV-060`, `REQ-ENV-062`, `REQ-ENV-063` |

Row 4 holds only for a member key, so the order of the `Errors` line (`err:scatter.not_found` before `err:scatter.key_invalid`) is kept and a key that is not a member key falls to row 5. `scatter.key_rule(Key)` and `scatter.key_tile(Key)` read the rule id and the tile of a member key (`model-scene.md` section 3.x). Row 8 refuses a new entry when the map already holds `limit.env_scene_overrides_max` entries; replacing an existing entry does not grow the map. A fingerprint that does not match the current member is not an error (the override is kept as an orphan).

A fingerprint that does not match the current member makes the stored override an orphan (scatter.md §6.2). It is not an
error: the override is kept and reported. The regeneration plan is class C (incremental §5).

### cmd:scatter.override_clear — Remove a manual edit of a scatter member

- **Satisfies:** REQ-ENV-062
- **Gating:** REQ-ENV-062, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: DerivationKey }`
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:scatter.key_invalid`, `err:scatter.override_not_found`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the entry.
- **Surfaces:** MCP `scatter_override_clear`; CLI `eidovra scatter override clear`; UI: the Clear an override control of `ui:panel.scatter_rules`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ scatter.key_is_member_key(Key)` | `err:scatter.key_invalid` | `REQ-ENV-062` |
| 5 | `\+ map.has(overrides(env.scene(State, Document, Scene)), Key)` | `err:scatter.override_not_found` | `REQ-ENV-062` |
| 6 | `true` | `ok(scatter.override_removed(State, Document, Scene, Key), None(), [Emit(scene.changed(Document, Scene, [c]))])` | `REQ-ENV-062` |

### cmd:scatter.bake_tile — Convert one tile's members into authored objects

- **Satisfies:** REQ-ENV-065
- **Gating:** REQ-ENV-065, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-PERF-053, REQ-UI-841
- **Effects:** eff:Emit
- **Limits:** limit.env_scene_objects_max, limit.env_scene_overrides_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, tile: TileIndex }`
- **Result:** `[Id<SceneObject>]`, the new object ids in key order.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found`, `err:scatter.tile_out_of_extent`, `err:scene.object_limit`, `err:scene.limit_exceeded` (`MAX_SCENE_OVERRIDES` would be exceeded; `details.field = "overrides"`), `err:scatter.orphan_override` (an override of the tile is an orphan; the bake refuses to hide it silently, and the user resolves it first), `err:validate.invalid_name` (a name `<rule name>.<candidate index>` would exceed `MAX_NAME_BYTES`; the rule must be renamed first), `err:validate.id_exhausted`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the baked objects and restores the overrides of the tile and the members' hidden flags.
- **Surfaces:** MCP `scatter_bake_tile`; CLI `eidovra scatter bake-tile`; UI: `ui:menu.scene.bake_scatter`; the Bake tile control of `ui:panel.scatter_rules`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(scatter_rules(env.scene(State, Document, Scene)), Rule)` | `err:scatter.not_found` | `REQ-ENV-065` |
| 5 | `\+ scatter.tile_in_extent(env.scene(State, Document, Scene), Tile)` | `err:scatter.tile_out_of_extent` | `REQ-ENV-065` |
| 6 | `scatter.orphans_in_tile(State, Document, Scene, Rule, Tile) \== []` | `err:scatter.orphan_override` | `REQ-ENV-065`, `REQ-ENV-064` |
| 7 | `map.size(objects(env.scene(State, Document, Scene))) + array.len(scatter.tile_placements(State, Document, Scene, Rule, Tile)) > limit.env_scene_objects_max` | `err:scene.object_limit` | `REQ-ENV-065` |
| 8 | `scatter.override_count_after_bake(State, Document, Scene, Rule, Tile) > limit.env_scene_overrides_max` | `err:scene.limit_exceeded` | `REQ-ENV-065` |
| 9 | `scatter.bake_name_too_long(State, Document, Scene, Rule, Tile)` | `err:validate.invalid_name` | `REQ-ENV-065` |
| 10 | `env.ids_exhausted(State, Replica, array.len(scatter.tile_placements(State, Document, Scene, Rule, Tile)))` | `err:validate.id_exhausted` | `REQ-ENV-065`, `ADR-0201` |
| 11 | `true` | `ok(scatter.tile_baked(State, Replica, Document, Scene, Rule, Tile), scatter.baked_ids(State, Replica, Document, Scene, Rule, Tile), [Emit(scene.changed(Document, Scene, [k]))])` | `REQ-ENV-065` |

The order is the order of the Algorithm: step 1 (gates, tile inside the grid), step 2 (orphan refusal), steps 3 to 5 (object creation, names and validation, where `MAX_SCENE_OBJECTS`, `MAX_SCENE_OVERRIDES` and the name length are checked and the id counter is used). The rule lookup precedes the tile test, as the `Errors` line orders them. `scatter.tile_placements` is `P_r(T)` of `scatter.md` section 4 after feature admission and `scatter.override_count_after_bake` is the number of entries of `overrides` after step 4 (each key of `P_r(T)` has an entry; an existing entry is replaced, not added). `scatter.bake_name_too_long` holds when a name `<rule name>.<candidate index>` exceeds `limit.env_name_max_bytes` bytes.

Algorithm:

1. Gates. The tile must be inside the scene tile grid.
2. Compute the placements `P_r(T)` of `(rule, tile)` (scatter.md §4, after feature admission). If any override with a key of the tile is an
   orphan under scatter.md §6.2, the command fails with `err:scatter.orphan_override`.
3. Apply the overrides of the tile to the placements (scatter.md §6.2). For each placement in key order: `id = alloc_authored::<SceneObject>`; a `SceneObject` with the member's content, the effective transform, `ground_snap = false`, the effective `instance_seed`, `visible = true`, `band_override = None`, `collider = None`, `interactive = None`, name `<rule name>.<candidate index>`. The name is an `EnvName` of at most `MAX_NAME_BYTES` bytes; a longer one is refused in step 5 with `err:validate.invalid_name`.
4. For each key of `P_r(T)`, set its entry in `overrides` to `ObjectOverride { hidden: true, fingerprint }` with the placement's fingerprint, so the rule does not show the same member again. An existing entry for the key is replaced entirely: its transform, content and seed were applied in step 3 and are not kept (incremental §8). Candidates that are not in `P_r(T)` get no entry.
5. Validation, including `MAX_SCENE_OVERRIDES` and `MAX_SCENE_OBJECTS`.

The bake is the only command that turns a derived value into stored data (ADR-0701). It writes objects, not renders.

## Queries

`qry:scatter.preview_tile` and `qry:scatter.override_status` are in `queries.md`.
