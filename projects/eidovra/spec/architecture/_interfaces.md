# ARCH interfaces

Owner: ARCH. This file lists what ARCH needs from other areas, what ARCH provides, and contract issues.
It is not a specification of other areas' types; those are referenced by their owners' names.

## Consumes

| Owner | Identifier | What ARCH needs |
|---|---|---|
| DATA | `type:Id` (generic `Id<T>`), `type:ReplicaId`, `type:Timestamp`, `type:ContentHash` | Exact definitions; the canonical encoder (`eidovra-base`) used by `ContentHash` and by `DerivedStore` keys |
| DATA | `type:ProjectState` | Field `id_counters`; the function `project_content_hash(&ProjectState) -> ContentHash` used by `Precondition::ProjectHash` (transition.md §3) |
| DATA | `type:DerivationKey`, `type:SemanticTag` | Only as referenced by effect and job payloads; no ARCH semantics |
| DATA | Name validation rules for `ActorId` shape | ARCH states the shape itself (commands.md §3); DATA need not own it |
| PER | `type:BranchId`, `type:RevisionId`, `type:RevisionRef` | Types used in `OpenDocument` and in the head comparisons (state-model §2). `UndoCursor` is not an ARCH field: the only cursor is `PersistenceSession.undo` (ADR-0090 item 4) |
| PER | function `head_of(&PersistenceSession, BranchId) -> Option<RevisionRef>` (`persistence/revisions-branches.md` §4) | Head lookup for `Precondition::DocumentHead` (compared by `id`), for `is_dirty` and for rule R6 of effects-jobs.md; called as `head_of(&state.session.persistence, branch)` (ADR-0090 item 3) |
| PER | `cmd:project.new`, `cmd:project.open` and the close commands insert and remove the member of `SessionState.open_projects`; the `RevisionIndex` entries of ADR-0863 | The set of rule S20 and the single read path of transition.md §2.6. PER's project commands state the insert and the remove (ADR-0090 item 1) |
| DATA | `type:Project` (the key type of `open_projects`), the codes `err:validate.project_not_open` and `err:project.not_found` (PER) | Return codes of the project gate (transition.md §3.1) |
| MCP | `agent.open` calls `evict_actor` (state-model §2.5); `qry:agent.audit` and `qry:agent.bridge` are host-answered (queries.md §7) | Actor eviction and the host-answered query class |
| ASE | `cmd:brush.delete` writes `SessionState.tool_settings` (rule S21) | The one cross-owner session write besides `agent.open` |
| UI | `TICK_SUBSCRIBERS` names `ui.nudge_burst` and `ui.pending_eval` (state-model §2.4) | UI defines each `on_tick` and the deadline field it reads |
| PLAT, REN | `type:CapabilityReport` and `type:GpuLimits` | The fields of `RuntimeStartup` (runtime.md §1.3, ADR-0094) |
| GEO | `type:GeometryReceipt` | The variant `CommandReceipt::Geometry` (commands.md §4.2) |
| PER | rule history-grouping: one revision per successful top-level command that changes the project | Undo grouping of `txn.apply` (transition.md §4.3) |
| PER | `type:StoreRequest`, `type:StoreOutput` | Request and output types of `Effect::Store` and `EffectOutput::Store` |
| PER | `cmd:project.*`, `cmd:document.*` payload enums | Dispatched from `Command` by the variants of commands.md §1 |
| REN | `type:GpuRequest`, `type:GpuOutput`, `type:PassTimings`, `type:GpuLimits` | Request and output types of `Effect::Gpu` and `EffectOutput::Gpu`. All four are core types of the core crate `eidovra-render-core` (rulings-r1 R1.1, ADR-0142). REN owns their fields. `SessionState.gpu_timings` holds `PassTimings` (ADR-0140). |
| PLAT | `type:ClipboardRequest`, `type:ClipboardOutput`, `type:FilePickRequest`, `type:FilePickOutput`, `type:ExternalTarget`, `type:FileWriteRequest`, `type:FileWriteOutput` | Effect payloads, defined in the core crate `eidovra-platform-model` (ADR-0107; effects-jobs.md §1.1). PLAT owns their fields. `FileWriteRequest` and `FileWriteOutput` are fixed by ADR-0126 (rulings-r1 R2.6). |
| GEO | `JobKind::Geometry` input and output bytes | Canonical encoding of `GeometryJob` (geometry/commands.md §5), which holds `base_revision`; the commit is guarded by `JobRequest.base` (ADR-0139, ADR-0142) |
| ART | `JobKind::ArtConstraintCheck` input and output bytes | Canonical encoding of the `ShadeBuffer` content hash and `CheckContext` in, `ConstraintReport` out (ADR-0142; DEF-ARCH-R1-003) |
| ENV | `JobKind::ScatterTile` and `JobKind::TerrainBuild` input and output bytes | ENV's tile work and its queries depend on these two kinds (DEF-ARCH-R1-901). Each is listed in effects-jobs.md §3.2 with its owner. |
| RIG, PER, ANI, UI | `JobKind::RigAutoWeights`, `JobKind::RevisionRenderDiff`, `JobKind::AnimBake`, `JobKind::CurveSimplify`, `JobKind::PixelDiffCount` | Canonical input and output bytes of the owner's job types (effects-jobs.md §3.2) |
| PLAT | `err:` codes for effect failures | Owners of `EffectFailure.code` values |
| UI | `type:Notification` | Payload of `Effect::Notify`, defined in the core crate `eidovra-ui-model` (ADR-0107; effects-jobs.md §1.1). UI owns its fields. |
| MCP | the agent command, agent query, agent query result and agent session types (MCP names them; DEF-ARCH-R2-101) | Variants `Command::Agent`, `QueryRequest::Agent` and the `SessionState.agent_sessions` field. Defined in the core crate `eidovra-agent` (ADR-0107); MCP owns their fields and rules. |
| SEC | `type:PermissionState`, `fn authorize(&AppState, &CommandEnvelope) -> Result<(), CommandError>`, `fn authorize_effects(&AppState, &CommandEnvelope, &[Effect]) -> Result<(), CommandError>`, `fn authorize_query(&AppState, &QueryEnvelope) -> Result<(), QueryError>` | `authorize` is step 1 and `authorize_effects` is step 5c of `transition` (transition.md §2, §2.4, ADR-1000); `authorize_query` is the first step of `query` (queries.md §1; CI-SEC-29). SEC owns the grant rules. |
| UI | `ui:menu.file.quit`, `ui:menu.help.log_level`, `ui:menu.help.clear_log`, `ui:panel.jobs`, `ui:panel.log`, `ui:statusbar.app` | Surfaces named in ARCH command and query definitions |
| UI | `ui:menu…` surfaces of every command in ARCH namespaces | Confirmation that each surface exists |
| SYN | `JobKind::GeneratorEval` input and output bytes | Canonical bytes of the job's state and output types (effects-jobs.md §3.2) |
| REN | `JobKind::CanonicalRender` input and output bytes | Same |
| PHY | `JobKind::SimRun` input and output bytes | Same |
| EXP | `JobKind::Compile` input and output bytes | Same |
| DATA | `JobKind::Validate` input and output bytes | Same |
| REN | `RENDER_BYTE_BUDGET` (1 GiB, ADR-0418) | The native per-job byte threshold of effects-jobs.md §3.5 (ADR-1079) |
| PERF | `JOB_STEP_BUDGET_UNITS`, `JOB_BYTE_BUDGET_BROWSER` (256 MiB, the browser render threshold), `DERIVED_BUDGET_NATIVE` (1 GiB), `DERIVED_BUDGET_BROWSER` (256 MiB), reference workloads of REQ-ARCH-063 | Numeric values referenced by ARCH rules (incremental-computation.md §4, effects-jobs.md §3.3) |
| PERF | Step work-unit definition per job kind | Counting rule of effects-jobs.md P2 |
| SEC | Capability names `host.clock`, `host.effects`, `diag.read`; grant evaluation | Gating of host-only commands (commands.md `app.tick`; effects-jobs.md `effect.result`; diagnostics.md) |
| MCP | Generated tool naming (`app_quit`, `job_progress`, …) and the MCP tool generator | Rule of ADR-0010; names in `Surfaces` fields |
| MCP | Subscription creation and removal | Host-side subscriptions (domain-events.md §2 rule B4) |
| AUTO | CLI command names (`eidovra app quit`, `eidovra batch`, …) | Named in `Surfaces` fields |
| VER | Fuzz target, conformance corpus, golden replay harness (`eidovra-conformance`) | Testing methods of tests.md |
| PLAT | `platforms/technology-baseline.md` pinned toolchain and crate versions | `msrv` in the canonical clippy.toml (enforcement-lints §2.3) |
| EDIT, ASE, RAS, RIG, ANI, ENV, ART, GEO, SYN | Their `cmd:` variant payload enums | Joined into `Command` by variant (commands.md §1); each owner defines its own |

## Provides

| Consumer | ARCH identifier | What is provided |
|---|---|---|
| All areas | `type:Command`, `type:CommandEnvelope`, `type:ExecutionMode`, `type:Precondition`, `type:CommandError`, `type:ErrorCode`, `type:ErrorDetails`, `type:DetailValue`, `type:PathSegment` | Envelope, command enum and the error model |
| All areas | `type:QueryRequest`, `type:QueryResult`, `type:QueryError` | Query model |
| All areas | `type:Effect`, `type:EffectId`, `type:EffectResult`, `type:EffectOutput`, `type:EffectFailure`, `type:EffectKind`, `type:EffectDescription` | Effect model; owners add their request types by listing them in effects-jobs §1.1 |
| All areas | `type:JobRequest`, `type:JobKind`, `type:JobId`, `type:JobInput`, `type:JobState`, `type:JobDef`, `type:JobOutput`, `type:JobError`, `type:Step`, `type:Progress` | Job protocol |
| All areas | `type:Seed`, `type:StreamKey`, `type:SeedError`, `draw_u64`, `draw_unit_f64`, `Seed::derive` | Randomness |
| All areas | `type:DomainEvent`, `type:JobStatus`, `type:LogLevel`, `type:DiagRecord`, `type:LogRecord`, `type:DiagRing` | Events and diagnostics |
| All areas | `type:DerivedKind`, `type:DerivedValue`, `type:EvictionPolicy` | Derived store |
| All areas | `type:AppState`, `type:SessionState`, `type:DerivedStore`, `type:ActorId`, `type:CommandId`, `type:TimerKey`, `type:TimerRequest`, `type:RuntimeStartup` | Core state, identity and start-up types |
| PER, DATA, MCP | `SessionState.open_projects`, the project gate (transition.md §3.1), `evict_actor` | The open-set field and its gate; actor eviction |
| MCP, AUTO | `HOST_ANSWERED_QUERIES` (queries.md §7: `agent.audit`, `agent.bridge`) | The list of `qry:` identifiers that the host answers outside `QueryRequest` |
| MCP, UI, PERF | The off-frame turn of a `cmd:txn.apply` with more than `UI_INLINE_TXN_COMMANDS_MAX` sub-commands (runtime.md §2.1, REQ-ARCH-170) | The native app's mechanism that `mcp/hosting.md` §1.1 and AC-PERF-014.5 (c) cite |
| PER, DATA, SYN, REN, ASE and the others | the rule "the namespace enum is `<Pascal(ns)>Command`, the query enum `<Pascal(ns)>Query`" | Mechanical mapping (commands.md §1.1) |
| VER | `TEST-ARCH-*` identifiers, archlint self-test | Test and enforcement artefacts |
| MCP, AUTO | Command and query registry rule (commands.md §1.2) | Tool and CLI generation input |
| DS | none | ARCH does not depend on DS |

## Contract issues

These are disagreements between contracts.md and this area's needs. ARCH follows the contract in the
meantime, as the document rules require. Each issue asks the contract owner (the principal architect) to
decide.

| ID | Contract | Issue | ARCH position |
|---|---|---|---|
| CI-ARCH-01 | contracts §4 (dry run) | The contract says a dry run returns the effects "with every effect replaced by its description", but `transition` returns `(AppState, Vec<Effect>)` by the same section's signature, which cannot carry descriptions. | Closed by ADR-0111: a dry run returns the same effect list as `Execute` (transition.md §5), and the runtime never runs them. Descriptions come from the pure `describe_effects`. The contract sentence in §4 still needs the owner's wording change, which is requested here. |
| CI-ARCH-02 | contracts §12 (seed derivation) | The notation `BLAKE3(derive_key("eidovra.seed.v1"), ...)` admits a keyed-hash reading and the derive-key mode reading. | Closed by ADR-0103: derive-key mode with the context given to the constructor. Amending §12 to name the mode is requested of the contract owner. |
| CI-ARCH-03 | contracts §16 (errors) | `ErrorCode` is not given a representation; it must round-trip through JSON. | Closed by ADR-0104 and ADR-0115: `ErrorCode` wraps a validated `SmolStr` with a private field and a fallible constructor; `ErrorDetails` is the serialized form of the per-code payload (commands.md §4). |
| CI-ARCH-04 | contracts §8 (ticks) | The contract writes `Command::Tick { now }`, while the enum of §4 has one variant per namespace. | `Command::App(AppCommand::Tick { now })` is the binding form (commands.md §1.1, exception E3). |
| CI-ARCH-06 | traceability/identifiers.md §2.2 (identifier forms) | ARCH uses `evt:<ns>.<name>` names in the domain-events vocabulary (domain-events.md §7), but identifiers.md defines no `evt:` form, so the validator does not register them. | ARCH keeps the vocabulary as a plain table until the form exists (DEF-ARCH-R1-141). Decision requested: add the `evt:` identifier form to identifiers.md §2.2. identifiers.md is outside the ARCH write scope. |
| CI-ARCH-07 | contracts §12 (StreamKey) | The contract declares `pub struct StreamKey(pub SmolStr)`; ADR-0112 makes the field private with `StreamKey::new` as the only constructor, and animation/drivers.md writes `StreamKey(anim.noise)`. | ARCH follows ADR-0112 (seeds.md §1). Decision requested: amend contracts §12 to the private field, and ANI to use `StreamKey::new` in drivers.md. |
| CI-ARCH-08 | contracts §3, §6.1, §9.2, §14 (principal) | Amendments the principal must make, because contracts.md is not an area file: (a) §3, recordings referenced by project data are project data, pinned and never evicted while referenced (ANI CI-ANI-07; state-model §3); (b) §9.2 ANI row adds `AnimationBinding` and `AnimPlayback` (ANI CI-ANI-03), and the `SessionState.animation` field is listed as ANI's store (ADR-0149); (c) §9.2 REN row adds `GpuOutput`, `PassTimings`, `GpuLimits` as core types of `eidovra-render-core` (ADR-0142); (d) §9.2 gains the PERF row of ADR-1066; (e) §14 names `JobKind::CanonicalRender` for the ordered frames of a render chain (rulings-r1 R2.7). | ARCH follows the contract as amended by these rows. The area texts already use these names. Decision requested of the principal architect. |
| CI-ARCH-09 | contracts §8 (playback determinism) | Section 8 says time never changes a result and does not exempt session playback (CI-ANI-01). | Closed by ADR-0136 in ARCH's terms: session playback state is a function of the recorded tick sequence and is not a result. The sentence of ADR-0136 must be written into §8 by the principal. |
| CI-ANI-04, CI-ANI-05 | ANI contract issues on wakes and `on_tick` (animation/_interfaces.md) | Several subsystems contribute wakes; `on_tick` dispatch; the `animation` field. | Closed by ADR-0149 and state-model §2.4: owner-named `WakeSource` contributions, withdrawal by state change, no `Cancel` from another owner, `TICK_SUBSCRIBERS` by name. |
| CI-ARCH-10 | contracts §8 (tick time) and §6.3 (`DerivationKey`) | Section 8 says that time never changes a simulated result, which contradicts the owed step count of rulings-r1 R2.5; section 6.3 types `semantic_key` as `SmolStr`, while rulings-r1 R3.4 makes it `SemanticKey`. | ADR-0091 states the binding text of both sections. Decision requested of the principal architect: bring `contracts.md` into line with ADR-0091. |
| CI-ARCH-05 | contracts §9.2 (types) | The list gives `Seed`, `StreamKey` to ARCH, and `TimerKey`, `TimerRequest`, `DetailValue`, `ErrorDetails` are not listed. | ARCH defines the four unlisted types as error-model and timer support of ARCH (commands.md, transition.md, effects-jobs.md). Decision requested: add them to §9.2 under ARCH. |

## Platform, security, testing of interfaces

Interfaces are plain Rust types and functions. Each provided type is serializable in canonical form
where contracts §15 requires it. No interface crosses a boundary other than through `EffectRunner`,
`TimerAdapter` and `CommandSource` (runtime.md §1.1).
