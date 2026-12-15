# Ledger WG-6709: the standard library in the translator, and the type gaps it exposed

`translate.py` now emits the constructs of the Noema standard library (`README.md`, last section) and the type declarations that the
translation of the whole specification found missing. The translation is deterministic (two runs are byte-identical).

## Owner questions

Only choices that are hard to reverse (persisted or hashed formats, shared interfaces) are asked; the rest was decided from the
specification's text and is listed below under "Decided from the text".

- **OQ-6709-1** (`DiffKey`, `PathSegment`, `NodeKind`; `persistence/diff-merge.md` sections 1.1 and 2, `editor/non-destructive/merge.md`):
  `DiffKey` is "a sequence of segments, each a typed id or a field name", and `PathSegment` has the variants `Field`, `Id`, `Key(OverrideEntryKey)`
  in that order (variant index 2 for `Key` is stated), but the payload of `Id` is a typed id of any DATA entity, which the kernel image
  `Id(Hi, Lo)` erases. `ValueSummary.kind: NodeKind` names "DATA's node kind enum", and DATA has no such enum (`data-model/asset-node.md`
  states that a node has no kind field). The diff items are persisted and hashed. Options: (a) `PathSegment::Id(RawId)` with `RawId` the
  untyped `Id`, and `NodeKind` the closed enum of the kinds a diff item can summarise (`Node`, `Component`, `Layer`, ...); (b) `Id(Id<Document>)`
  with a comment that `T` is erased; (c) keep both undeclared. Recommendation: (a), with the kind list written in `persistence/diff-merge.md`.
  Blocks 5 types (`DiffItem`, `MergeConflict`, `DiffChange`, `FieldDiff`, `ValueSummary`) and with them `QueryEnvelope` and `QueryRequest`.
- **OQ-6709-2** (`serde_json::Value`; `mcp/tool-generation.md`, `mcp/*`): `CommandOutcome.result`, the tool input and output schemas and
  `ToolSample` are JSON values. The kernel has no JSON value; its numbers are the decision (integers as `i64`/`u64`, floats as `f64`, or one
  decimal text). The tool descriptors are hashed in the registry digest. Options: (a) `Json = Null | Bool | Int(i64) | UInt(u64) | Float(f64) | Str | Array(Vec<Json>) | Object(OrdMap<str, Json>)`;
  (b) the canonical text of the JSON (`str`), with parse and print as the boundary. Recommendation: (b), because the digest is over the text.
  Blocks 4 types (`CommandOutcome`, `McpToolDescriptor`, `ToolContract`, `ToolSample`).
- **OQ-6709-3** (`TerrainSamples`; `environments/incremental.md` section 4.1): `ScatterTileInput` is canonically encoded and its hash is the tile key.
  `TerrainSamples` is described in one sentence ("the terrain samples and layers of the rectangle plus one cell ... carries `water_level_m`"), so its
  fields and their order, which fix the encoding, are not stated. Options: list the fields (`elevation`, `layers`, `water_level_m`, the rectangle) in
  the order of the section 4 table; or define it as the sampled `ElevationGrid` plus `water_level_m`. Recommendation: the first, written in `environments/incremental.md`.
  Blocks 1 type (`ScatterTileInput`).

## Decided from the text (no owner question)

Each of these is a value that is not persisted or hashed, or has one reading in the text; the section that declares it says so.

- `BranchBindingKey`, `SelectionKey`, `TiledKey`: the pairs the text states (`architecture/state-model.md`).
- `PhysicsDefaults` (`physics/forces-fields.md` 7b), `ColliderValue` (`Collider` without `id`), `ConstraintAuthored` and `ConstraintAuthoredValue`
  (`ConstraintKind` with `ConstraintRef` in place of `Endpoint` and the `u32` indices, as the text of `constraints.md` says; `Anchor` names its body and its target by
  `ConstraintRef`), `RigidPose` (a `Vec3` and a `Quat`, 56 bytes), `ResolvedConstraint` (an alias of `ConstraintKind`, as the text says).
- `Curve2`, `Curve3`, `Polyline2`, `GenNodePath`, `GenPath`, `NodeKey`, `AnimOutput`, `BranchId`, `RevisionId`, `JobId`, `ParamMap`, `BoneId`: were declared
  (as `pub type` aliases) and are now read by the translator; a trait bound on a parameter (`V: CurvePoint`) is erased.
- The 39 command payload enums that `Command` names (`SpriteCommand`, `LayerCommand`, ..., `PaletteCommand`) and the 51 query parameter enums that
  `QueryRequest` names (`AnimQuery`, ...): one variant per `cmd:`/`qry:` of the namespace, named by the camel-cased suffix, with the fields of its `Payload` or `Parameters`
  (generated from the specification's own sections; `PaletteCommand` written by hand).
- UI: `OutlineKey`, `ScreenPoint`, `ScreenVector`, `Visibility`, `UiButton`, `GizmoHandle` (the handles of the hit-testing order of `manipulation.md` 4.3), `PreviewValue`
  (one variant per kind of value named by the manipulation sections; transient UI state), `WorkspaceRef` (the payload text `WorkspaceId | active`), `DocumentKindChoice`
  (an alias of `DocumentKind`, as the text says). `KeyDown`/`KeyUp` named `Key`, which is `KeyCode` (`application-shell/types.md`).
- Opaque boundary values, never read by a view function or a command: `PointerId`, `PointerCaptureToken`, `ImeCompositionHandle` are `u64`; `Color32` is the
  four premultiplied `u8` channels of the toolkit; `SocketAddr` is 16 address bytes (IPv4 mapped) and a `u16` port; `PathBuf` is `str`.
- `StoreFolderName` (`SmolStr` with the stated rule), `DiagnosticSeverity` (`Error`, `Warning`, `Info`, as `export/_interfaces.md` lists them), `RenderOutputSet`
  (one `RenderOutput` per frame), `DecodedTexture` (width, height, straight-alpha RGBA bytes), `Version` (the semantic-version triple), `Parts`
  (`Vec<GenPart>`, sorted by the identity triple).
- The family parameter structs `HumanoidParams`, `QuadrupedParams`, `BipedParams`, `BirdParams`, `FishParams`, `InsectParams`, `ReptileParams` and `FootKind`: one field per
  row of the parameter table of each family, in its order; a `m`, `deg` or `1` row is `f64`, a `count` row is `u8` (the counts of `Extremity` are `u8`).
- `v3` in the physics blocks is `Vec3` (`traceability/mechanical-forms.md` section 2).
- `[T]` behind `Box`, `Arc` or `Rc` is `Vec<T>`; a withdrawn `type:` section (`Side`, `Light`) and a `type:` section that states a trait or functions
  (`DivisionRule`, `IdKind`, `SkeletonChain`) are not data types (`spec.type-section-declares-no-data-type`).

## Not declared, with the reason

- `QueryResult` names 85 namespace result enums (`AnimQueryResult`, ...); each variant's type is the first span of a `**Result:**` line, 83 of 176 of which are not in
  one of the forms of section 3.2. Not derived mechanically; a later task writes the `Result` forms.
- `Runtime` (`automation/sdk.md` `InProcess.runtime`): the host object that owns `AppState`, the inbox and the adapters; its fields are trait objects.
- `HostState` (OQ-6707-3 stands).
- Lowercase signature names with no declaration in the text: `rigid`, `infl`, `raw_entry`, `leg`, `quant`, `chain_arrays`, `scope_triple`, `bridson_result`,
  `clamp_result`, `bind_bone` and the generator result names (`layer_create`, ...: the payload record of the command, which no section declares as a type).
- Language gaps, filed as Noema tasks by the report: `lang.no-empty-type` (the uninhabited `ValidateCommand`, which blocks `Command`, `CommandEnvelope` and 4 more
  types), `lang.no-function-or-trait-object-in-data` (11 types), `lang.no-i128-literal-translation` (5).

## Generic types written without their parameter (WG-6710 store commit, 2026-12-12)

The translator now refuses a type whose field applies a translated generic type with the wrong number of arguments
(hole `spec.type-arity:<T>`) instead of emitting an ill-formed type; the ill-formed `Polyline` field is what sank the
143-file joined dependency group of the full-spec commit.

| Place | Was | Now | Basis |
|---|---|---|---|
| `physics/bodies.md` `ChainSource::Polyline` | `Polyline(Polyline)` | `Polyline(Polyline3)` | restatement: its own doc comment says the points are node-local (3D) points of a GEO polyline; `Polyline3` is GEO's alias for `Polyline<Vec3>` |
| `synthesis/language/graph-model.md` `GenValue::Polyline` | `Polyline(Polyline)` | `Polyline(Polyline2)` | restatement: `types.md` gives the value's type as `GenType::Polyline`, "GEO Polyline, planar, metres", the only polyline kind the outputs table allows. The coordinator's interim choice (two variants, as `Curve2`/`Curve3`) was not applied because it would add a value no `GenType` describes; it stays open for the owner if a 3D polyline kind is wanted, which needs a `GenType` change |

Remaining bare generics after these two: none at type level; 5 formula signatures write `map` with a wrong argument
count (`spec.type-arity:map`): `skin.position_term_of`, `skin.normal_term_of` (rigging/skinning.md), `fk.parent_world`,
`fk.world_from`, `fk.world` (rigging/transform-fk.md).
