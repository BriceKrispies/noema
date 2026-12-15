# Effects and jobs

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §5, §14.
Runner and event loop: [runtime.md](runtime.md). Derived results: [incremental-computation.md](incremental-computation.md).
Data path decisions: [ADR-0113](../decisions/ADR-0113.md) (inputs, spilled outputs, derived `JobId`).

Effects are data returned by `transition`. Jobs are the one effect whose work is pure and expensive.
This document fixes the `Effect` enum, the owner of every request type, the identity of effects and
jobs, the Step protocol, the effect-result command, the job lifecycle and the cancellation rules.

## 1. Effects

### type:Effect

- **Owner:** ARCH

```rust
pub enum Effect {
    Store(StoreRequest),          // PER (eidovra-store)
    Job(JobRequest),              // ARCH §3
    CancelJob(JobId),             // ARCH §3.3
    Gpu(GpuRequest),              // REN (eidovra-render-core)
    Clipboard(ClipboardRequest),  // PLAT (eidovra-platform-model)
    WriteFiles(FileWriteRequest), // PLAT (eidovra-platform-model); file writes outside the store (rulings-r1 R2.6)
    PickFile(FilePickRequest),    // PLAT (eidovra-platform-model)
    Timer(TimerRequest),          // ARCH §1.3
    Notify(Notification),         // UI (eidovra-ui-model)
    Emit(DomainEvent),            // ARCH, domain-events.md
    OpenExternal(ExternalTarget), // PLAT (eidovra-platform-model)
    Log(LogRecord),               // ARCH, diagnostics.md
    SampleWindowPixel(WindowPixelRequest),   // PLAT (eidovra-platform-model), ADR-1273
    SampleDesktopPixel(DesktopPixelRequest), // PLAT (eidovra-platform-model), ADR-1273
    Sync(SyncRequest),            // SVC (eidovra-sync-model), ADR-1602
}
```

This is contracts §5 verbatim, fifteen variants (the two pixel samples were appended by ADR-1273, after `Log`, and `Sync` by ADR-1602 after them, so no earlier index moves). Variant order is part of the canonical encoding of an effect list and
must not change. Every type named here is a core type of a core crate (crate-graph §2.1); no core
crate names a boundary crate (ADR-0107). Under ADR-0015 the effect vocabulary is a closed command
vocabulary emitted from Noema definitions; the executing adapters are the trusted runtime.

The animation slice adds no effect kind (animation request C-4, confirmed 2026-12-12): audio is played by the host from the pure value of `qry:anim.audio_plan`, and the bytes of an imported audio file arrive staged as a `ContentHash` exactly as `cmd:sprite.import` stages its file (`animation/markers-audio.md` §2.1).

### 1.1 Request types and owners

| Type | Owner | Crate | Expects a result | Notes |
|---|---|---|---|---|
| `StoreRequest` | PER | `eidovra-store` | yes | Read or write of objects and refs; see PER |
| `JobRequest` | ARCH | `eidovra-core` | yes | §3 |
| `JobId` payload of `CancelJob` | ARCH | `eidovra-core` | no | §3.3 |
| `GpuRequest` | REN | `eidovra-render-core` | yes | Upload and submit; executed by `eidovra-gpu` |
| `ClipboardRequest` | PLAT | `eidovra-platform-model` | `Read` yes; `WriteText`, `WriteImage`, `WriteHtml` no | per variant, §2.1 |
| `FileWriteRequest` | PLAT | `eidovra-platform-model` | yes | destination token, then per file a relative path, bytes and SHA-256 (rulings-r1 R2.6); result `FileWriteOutput` |
| `FilePickRequest` | PLAT | `eidovra-platform-model` | yes | Dialog or browser file access |
| `TimerRequest` | ARCH | `eidovra-core` | no | §1.3 |
| `Notification` | UI | `eidovra-ui-model` | no | Shown by `eidovra-ui` |
| `DomainEvent` | ARCH | `eidovra-core` | no | [domain-events.md](domain-events.md) |
| `ExternalTarget` | PLAT | `eidovra-platform-model` | no | URL or reveal path |
| `LogRecord` | ARCH | `eidovra-core` | no | [diagnostics.md](diagnostics.md) |
| `WindowPixelRequest` | PLAT | `eidovra-platform-model` | yes | the position of one pixel in the last presented frame; result `WindowPixelOutput` |
| `DesktopPixelRequest` | PLAT | `eidovra-platform-model` | yes | one interactive pick of a desktop pixel, native hosts only; result `DesktopPixelOutput` |
| `SyncRequest` | SVC | `eidovra-sync-model` | yes | fetch and push of objects and heads with the hosted service (`service/sync.md` §2); result `SyncOutput` |

The fifteen rows correspond one-to-one to the fifteen variants of `Effect`; the payload of `CancelJob` is a
`JobId`. REQ-ARCH-064 checks the count.

`WriteFiles` is accepted as a contract variant by ADR-0126 (rulings-r1 R2.6): its request is PLAT's `FileWriteRequest`, its result is
PLAT's `FileWriteOutput`, and the request names a destination token, never a path.

`GpuRequest`, `GpuOutput`, `PassTimings` and `GpuLimits` are REN types defined in the core crate
`eidovra-render-core` (rulings-r1 R1.1, ADR-0142). `Effect::Gpu` and `EffectOutput::Gpu` name them there, and the
boundary crate `eidovra-gpu` executes them without defining them. The last presented timings are kept in
`SessionState.gpu_timings` (ADR-0140).

### 1.2 Descriptions for previews

### type:EffectDescription

- **Owner:** ARCH

```rust
pub struct EffectDescription {
    pub id: EffectId,
    pub kind: EffectKind,
    pub summary: String,   // English, one line, at most 200 bytes including the suffix, no file system paths
}
pub fn describe_effects(effects: &[Effect]) -> Vec<EffectDescription>;
```

`describe_effects` is pure. `summary` is derived from the request variant and its payload. A summary
whose UTF-8 length exceeds 200 bytes is cut at the last character boundary that leaves room for the
suffix `…` (U+2026, 3 bytes), so the result, suffix included, is at most 200 bytes. The `EffectId` of
the description is the id of the effect at its position in the list (§2).

### 1.3 TimerRequest

### type:TimerRequest

- **Owner:** ARCH

```rust
pub enum TimerRequest {
    WakeAt(Timestamp),   // runtime delivers Command::App(AppCommand::Tick{now}) at or after this time
    Cancel,              // no wake is pending
}
```

Only one wake is armed at a time (state-model `armed_wake`). A `WakeAt` replaces the previous wake. The wake is computed
by finalisation from the timers and the owner contributions (state-model §2.4, ADR-0149); an owner never emits `Cancel`
for its own contribution, and `Cancel` is emitted only when no contribution remains.

## 2. Effect identity and results

### type:EffectId

- **Owner:** ARCH

```rust
pub struct EffectId {
    pub actor: ActorId,      // the actor of the envelope that produced the effect
    pub command: CommandId,  // the top-level command that produced the effect
    pub index: u32,          // position in that command's effect list (transition.md §2 step 8)
}
```

Derivation (contracts §5): the effect id is the actor and id of the top-level command plus the
effect's position in the list that `transition` returned for that command. It is deterministic for
equal input. A transaction has at most `TXN_COMMANDS_MAX = 4096` sub-commands and a command at most 4 MiB
of encoding, so the list length always fits `u32`; the position is converted with `u32::try_from`, and a
failure of that conversion is a defect reported as `err:app.internal`. `CommandId` is unique per
actor (rule E4), so `(actor, command, index)` is unique within the process, and the derived ordering is
that tuple's lexicographic order.

Text form in JSON: `{"actor": "<actor>", "command": "<decimal>", "index": <u32>}` (commands.md §2 J5).

### 2.1 EffectKind

Effects in flight are recorded in `session.effects_in_flight` (state-model S3) only when their kind
expects a result.

### type:EffectKind

- **Owner:** ARCH

```rust
pub enum EffectKind {
    Store, Job, CancelJob, Gpu, ClipboardRead, ClipboardWrite, WriteFiles, PickFile,
    Timer, Notify, Emit, OpenExternal, Log, SampleWindowPixel, SampleDesktopPixel,
}

/// The kind of an effect. `Clipboard` maps by request variant (DEF-ARCH-R1-904).
pub fn effect_kind(effect: &Effect) -> EffectKind;
```

`effect_kind` is a pure function. The mapping of `Effect::Clipboard` is by the variant of its
`ClipboardRequest` (platforms/types.md, `type:ClipboardRequest`): `Read(_)` gives `ClipboardRead`, and
`WriteText`, `WriteImage` and `WriteHtml` give `ClipboardWrite`. Every other `Effect` variant maps to the
kind of the same name, and `Effect::Job` maps to `Job`.

`expects_result` is true for `Store`, `Job`, `Gpu`, `ClipboardRead`, `WriteFiles`, `PickFile`, `SampleWindowPixel` and `SampleDesktopPixel`. It is
false for `ClipboardWrite`, `CancelJob`, `Timer`, `Notify`, `Emit`, `OpenExternal` and `Log`.
`EffectKind` is the classification used by `InFlightEffect.kind` in state-model §2.

### type:EffectResult

- **Owner:** ARCH

```rust
pub struct EffectResult {
    pub effect: EffectId,
    pub issued_at: Timestamp,   // supplied by the host when it submits the result (contracts §8; ADR-0118)
    pub outcome: Result<EffectOutput, EffectFailure>,
}
```

### type:EffectOutput

- **Owner:** ARCH

```rust
pub enum EffectOutput {
    Job(JobResult),                 // §3.4
    Store(StoreOutput),             // PER type
    Gpu(GpuOutput),                 // REN type
    Clipboard(ClipboardOutput),     // PLAT type (eidovra-platform-model); only for ClipboardRead
    WriteFiles(FileWriteOutput),    // PLAT type (eidovra-platform-model): per-file SHA-256 and byte counts written
    PickFile(FilePickOutput),       // PLAT type (eidovra-platform-model)
    WindowPixel(WindowPixelOutput), // PLAT type (eidovra-platform-model)
    DesktopPixel(DesktopPixelOutput), // PLAT type (eidovra-platform-model)
}
```

`EffectOutput` has no variant for `ClipboardWrite`, which expects no result. An `EffectResult` whose
outcome variant does not match `effect_kind` is `err:effect.invalid_result` (§4, `cmd:effect.result`).

### type:EffectFailure

- **Owner:** ARCH

```rust
pub struct EffectFailure {
    pub code: ErrorCode,            // owned err: code of the effect's owner
    pub message: String,            // English, one sentence
    pub retryable: bool,
}
```

`EffectFailure` is data: an effect that fails produces an `EffectResult` with `Err`; the runner never
panics the application (contracts §5).

## 3. Jobs

### 3.1 JobId, JobRequest and inputs

### type:JobId

- **Owner:** ARCH

```rust
pub struct Job;                       // marker type of the job id space (ARCH)
pub type JobId = Id<Job>;             // DATA's generic Id<T>, origin bit 1 (derived), prefix "job_"

/// Derived id of the job requested by an Effect::Job at `effect` (ADR-0113).
pub fn derive_job_id(effect: &EffectId) -> JobId;
```

`derive_job_id` follows the derived-id construction of ADR-0145 with the context `"eidovra.job-id.v1"`: the key material is
`b"job" || canonical(effect)`, `h = blake3::derive_key("eidovra.job-id.v1", material)` (BLAKE3 derive-key mode, rulings-r1 R3.1),
the payload is `u128::from_le_bytes(h[0..16])` masked to its low 127 bits, and origin bit 127 is set (contracts §6.1).
The `job_` prefix is registered by DATA (recorded in
`_interfaces.md` Consumes). Ids are opaque; the text form is `job_<26 Crockford base32 characters>`, and the CLI and MCP tools
address jobs by that text. The derivation is injective in practice (a collision has probability 2^-127 per
pair). Inserting a record whose `JobId` is already present is a defect of the handler, reported by
`check_session_rules` (transition.md §2.3); the insertion itself never overwrites a record.

**`derive_job_id` and the canonical `EffectId` as definitions (WG-6764).** The block restates the paragraph above and ADR-0145 decision 2 (the construction of `data-model/identity.md` §3.1 steps 3 to 6 with another context and prefix). `job.canon_effect_id(E)` is the canonical encoding of an `EffectId` by the rules of `data-model/serialization.md` §2 (restated as `canon.*` in §2.3): a struct is its fields in declaration order, so `actor`, then `command`, then `index`; `ActorId(SmolStr)` is the row for names (`canon.str` of its text); `CommandId(u64)` is a `u64` counter, the varint row (`CommandId` is a counter unique per actor, `commands.md`); `index: u32` is the varint row. The material is the three ASCII bytes `b"job"` followed by that encoding; `std.hash.blake3_derive_key("eidovra.job-id.v1", material)` is BLAKE3 derive-key mode with the context of the text (32 bytes); the payload is the first 16 bytes read as a little-endian `u128` masked to its low 127 bits, and the origin bit 127 is set. The kernel image of `Id<Job>` is `Id(Hi, Lo)` with `Hi = raw >> 64` and `Lo = raw & (2^64 - 1)` (`traceability/mechanical-forms.md` section 8), so `Lo` is the little-endian `u64` of bytes 0 to 7 of the hash, and `Hi` is the little-endian `u64` of bytes 8 to 15 masked to its low 63 bits, with bit 63 then set: the origin bit 127 is the top bit of `Hi`. The worked examples follow the block.

```noema job.id
def job.prefix :: array(u8).
job.prefix := [106, 111, 98].

def job.canon_actor :: actor_id -> array(u8).
job.canon_actor(A) := case(A, [ ActorId(S) => canon.str(S) ]).

def job.canon_command :: command_id -> array(u8).
job.canon_command(C) := case(C, [ CommandId(N) => canon.varint(N) ]).

def job.canon_effect_id :: effect_id -> array(u8).
job.canon_effect_id(E) := array.concat(job.canon_actor(actor(E)), array.concat(job.canon_command(command(E)), canon.varint(index(E)))).

def job.id_material :: effect_id -> array(u8).
job.id_material(E) := array.concat(job.prefix, job.canon_effect_id(E)).

def job.id_hash :: effect_id -> array(u8).
job.id_hash(E) := std.hash.blake3_derive_key("eidovra.job-id.v1", job.id_material(E)).

def job.id_lo :: array(u8) -> int.
job.id_lo(H) := canon.le_int(array.tabulate(8, K, array.at(H, K))).

def job.id_hi_payload :: array(u8) -> int.
job.id_hi_payload(H) := canon.le_int(array.tabulate(8, K, array.at(H, K + 8))) /\ 9223372036854775807.

def job.derive_id :: effect_id -> id(job).
job.derive_id(E) := Id(job.id_hi_payload(job.id_hash(E)) \/ 9223372036854775808, job.id_lo(job.id_hash(E))).
```

**Worked examples of `derive_job_id` (WG-6764).** The text states the construction and 1000 fixed `EffectId` values whose vector is generated later (TEST-ARCH-138); these two are worked out by the independent Python encoder `tools/eidovra-spec/worked_bytes.py` (BLAKE3 derive-key checked against the published vector), not by the blocks, and `translate.py selftest` recomputes them from the encoder and compares them with this table. `h` is the 32-byte output of derive-key mode, and `raw` its first 16 bytes read little-endian, masked to 127 bits, with bit 127 set.

| `EffectId { actor, command, index }` | `canonical(effect)` (hexadecimal) | `h` (hexadecimal) | `Id(Hi, Lo)` |
|---|---|---|---|
| `{ "user", 1, 0 }` | `04757365720100` | `ebf0751d03194d9d7097a3fb2e4eac3d4b79a85880b1fdbe17cd8a7860421f83` | `Id(13667384932859877232, 11334743338331271403)` |
| `{ "a.b-1", 300, 2 }` | `05612e622d31ac0202` | `881460ad4f1c49f0e94b2de256b3dfb41da42528ecc540cf35c190eccd9213b3` | `Id(13033333032376683497, 17314401370939331720)` |

### type:JobRequest

- **Owner:** ARCH

```rust
pub struct JobRequest {
    pub kind: JobKind,
    pub input: JobInput,
    pub cache_key: ContentHash,      // `memo_key(&DerivedKind::JobOutput(kind), &input)` (incremental-computation.md §1.1, the one formula); the DerivedStore key
    pub requested_by: CommandId,
    pub show_progress: bool,         // the UI shows a progress indicator when true (DEF-UI-R1-615)
    pub base: Option<BaseRevision>,  // commit only if the head still equals this revision (rule R6, ADR-0139)
}
```

### type:BaseRevision

- **Owner:** ARCH

```rust
pub struct BaseRevision {
    pub document: Id<Document>,   // DATA
    pub branch: BranchId,         // PER
    pub revision: RevisionId,     // PER: the `id` of the head of `branch` when the requesting command was accepted
}
```

`JobRequest.base` is `Some` when the requester needs the commit conditional on the head (rulings-r1 R2.7, ADR-0139).
The requesting command sets it. `geometry.submit_job` sets it to the `base_revision` of its `GeometryJob::Command`
(geometry/commands.md §5). The check is rule R6 of §3.4; `JobRecord.base` keeps the value (state-model §2).

### type:JobInput

- **Owner:** ARCH

```rust
pub enum JobInput {
    Inline(Vec<u8>),                 // canonical bytes, length <= JOB_INPUT_INLINE_MAX
    ByHash(ContentHash),             // bytes in the boundary blob store or in the object store
}
```

`JOB_INPUT_INLINE_MAX = 64 MiB`. An input larger than that is `ByHash`. The job adapter of `eidovra-jobs`
resolves a `ByHash` input through `BlobSource` before the job starts (§3.3, rule P5). A hash that cannot be
resolved produces an `EffectResult` failure with `err:job.input_missing` (details `hash`), reported by the
adapter. The core never reads a store, so the failure is data, not a lookup inside `start`.

**The `Inline` or `ByHash` rule and the job kinds as definitions (WG-6764).** `job.input_of(Bytes)` is the input of a job whose canonical bytes are `Bytes`: `Inline(Bytes)` when `array.len(Bytes) =< JOB_INPUT_INLINE_MAX` (the comment of `Inline`, "length <= JOB_INPUT_INLINE_MAX"), and `ByHash(h)` for a longer input, where `h` is the hash under which the boundary blob store holds the bytes. The text does not state the hash function of the blob store for an input (it states `blake3::hash` for an output, ADR-0113 decision 3, and derive-key hashes for the physics objects, `physics/encoding.md` §3), so `job.blob_hash` is the plain `blake3::hash` of the canonical bytes, wrapped as a `ContentHash`, the hash an output has (owner decision of 2026-12-12, ADR-1170, ledger WG-6764 question Q-A1). `job.inline_max` is `JOB_INPUT_INLINE_MAX = 64 MiB`, that is 2^26 = 67108864 bytes. `job.kind_index(K)` is the variant index of a `JobKind` in declaration order, the number the canonical encoding of `JobKind` writes (`data-model/serialization.md` §3: "Enum variants are encoded by index"); a variant carries no payload (the paragraph of §3.2).

```noema job.input
def job.inline_max :: int.
job.inline_max := 67108864.

def job.blob_hash :: array(u8) -> content_hash.
job.blob_hash(Bytes) := ContentHash(std.hash.blake3(Bytes)).

def job.input_of :: array(u8) -> job_input.
job.input_of(Bytes) := ( array.len(Bytes) =< job.inline_max -> Inline(Bytes) ; ByHash(job.blob_hash(Bytes)) ).

def job.zero_bytes :: int -> array(u8).
job.zero_bytes(N) := array.tabulate(N, I, 0).

def job.kind_index :: job_kind -> int.
job.kind_index(K) :=
    case(K, [ GeneratorEval() => 0, CanonicalRender() => 1, SimRun() => 2, Compile() => 3, Validate() => 4, ScatterTile() => 5,
              TerrainBuild() => 6, RigAutoWeights() => 7, RevisionRenderDiff() => 8, AnimBake() => 9, CurveSimplify() => 10,
              PixelDiffCount() => 11, ArtConstraintCheck() => 12, Geometry() => 13,
              VfxSim() => 14, ModelImport() => 15, LightBake() => 16, PeakPyramid() => 17, TimelapseFrame() => 18, HashExternal() => 19 ]).
```

### 3.2 JobKind and the registry

`JobKind` enumerates the pure job functions. Each variant is defined by the owner named in the table;
ARCH defines the enum and the registry, the owners define the input and output bytes.

| Variant | Owner | Job |
|---|---|---|
| `GeneratorEval` | SYN | Generator evaluation. Input by value: the owned fields `graph`, `semantic_hash`, `params`, `seed`, `art`, `limits`, `library_budgets` (`OrdMap<SmolStr, u64>`, evaluation.md §1, ADR-0272; canonical map encoding of `eidovra-base`, an empty map included) and `cache`, with no provider object. The adapter in `eidovra-synth-render` calls `evaluate(req, &REN provider)` (ADR-0270); a provider is never a job input (contracts §14) |
| `CanonicalRender` | REN | Canonical CPU render |
| `SimRun` | PHY | Simulation run; its input enum holds the mode `Step`, `Replay` or `Bake`, each with by-value captured input |
| `Compile` | EXP | Asset compilation |
| `Validate` | DATA | Whole-project validation |
| `ScatterTile` | ENV | Scatter evaluation of one tile (ENV contract issue 1) |
| `TerrainBuild` | ENV | Terrain build |
| `RigAutoWeights` | RIG | Automatic skin weights |
| `RevisionRenderDiff` | PER | Render difference between two revisions |
| `AnimBake` | ANI | Conversion of procedural channels to keys (`BakeOutput`) |
| `CurveSimplify` | ANI | Curve simplification (`SimplifyOutput`) |
| `PixelDiffCount` | UI | Pixel difference count for the viewport comparison |
| `ArtConstraintCheck` | ART | Visual constraint check. Input: canonical encoding of the `ShadeBuffer` content hash and `CheckContext`. Output: canonical encoding of `ConstraintReport`, returned as `EffectOutput::Job(JobResult)` and handed to ART's owner handler (ADR-0142) |
| `Geometry` | GEO | Geometry job forms of `geometry.submit_job`. Input: canonical encoding of `GeometryJob` (geometry/commands.md §5), which holds `base_revision`. Commit is guarded by `JobRequest.base` (rule R6) |
| `VfxSim` | PHY | Fluid and particle simulation of a `sim` node (`physics/vfx-simulation.md`); derived-store key `(sim_node_key, frame)` with checkpoints |
| `ModelImport` | GEO | Import and conversion of a 3D model file to an ordinary asset (`geometry/model-import.md`); cancelable |
| `LightBake` | REN | Lighting bake into new layers or frames (`rendering/material-lighting.md` §5); writes only new layers, links with `BakeSource::Lighting` |
| `PeakPyramid` | ANI | Waveform peak pyramid of an audio asset hash (`animation/markers-audio.md`) |
| `TimelapseFrame` | ANI | Canonical composite of one pinned revision for a timelapse frame (`animation/paint-timelapse.md`) |
| `HashExternal` | PER | Content hash of an external file, chunked reads, cancelable, at most 2 concurrent (`persistence/external-changes.md` §3) |

Each row names the owner of the job's input and output canonical bytes. The owner's types are listed in
that owner's `_interfaces.md`. The list is closed by this table: a new variant is an ARCH change (rulings-r1 R2.7).

### type:JobKind

- **Owner:** ARCH

```rust
pub enum JobKind {
    GeneratorEval, CanonicalRender, SimRun, Compile, Validate,
    ScatterTile, TerrainBuild, RigAutoWeights, RevisionRenderDiff,
    AnimBake, CurveSimplify, PixelDiffCount, ArtConstraintCheck, Geometry,
    VfxSim, ModelImport, LightBake, PeakPyramid, TimelapseFrame, HashExternal,
}
```

The enum has twenty unit variants: the fourteen of ADR-0142 and the six appended by the expansion (ADR-1510). A variant carries no payload: its input is the canonical bytes of the
owner's input type, so that `JobKind` stays a closed, field-less enum whose canonical encoding is part of each
`cache_key`.

`job_registry() -> JobRegistry` (in `eidovra-core`, ADR-0113) maps each `JobKind` to its `JobDef`. The
owners supply the `JobDef` values, and each composition root passes the registry to `eidovra-jobs`.
A `JobKind` without a registry entry is a defect caught by TEST-ARCH-063.

Pure work whose bound is a named constant may run inside `transition` instead of as a job (ADR-0471,
ADR-1063; contracts §14). Such work is not a `JobKind` and is not cached.

### 3.3 Step protocol

A job is a value of a pure state machine.

### type:Step

- **Owner:** ARCH

```rust
pub enum Step<S, O> {
    Continue(S, Progress),   // state for the next step; progress for this step
    Done(O),                 // final output; the job is finished
}
```

### type:Progress

- **Owner:** ARCH

```rust
pub struct Progress { pub done: u64, pub total: u64 }   // total = 0 means unknown
```

### type:JobState

- **Owner:** ARCH

```rust
pub struct JobState {
    pub kind: JobKind,
    pub bytes: Vec<u8>,      // canonical encoding of the owner's state type
}
```

### type:JobDef

- **Owner:** ARCH

```rust
pub struct JobDef {
    pub start: fn(&[u8]) -> Result<JobState, JobError>,        // takes resolved input bytes only (P1)
    pub step:  fn(&JobState) -> Result<Step<JobState, JobOutput>, JobError>,
}
```

Rules:

| Rule | Statement |
|---|---|
| P1 | `start` and `step` are pure: their result depends only on their arguments. `start` receives the resolved input bytes; it never performs a lookup. |
| P2 | `step` does bounded work: at most `JOB_STEP_BUDGET_UNITS = 2^20` work units per call (ADR-1054), a unit being defined per kind by the owner. Work units are counted, never measured by a clock. |
| P3 | The state between steps is the canonical bytes of `JobState`; no pointer, no handle. This is what lets a worker resume a job whose previous step ran elsewhere (ADR-0005). |
| P4 | A `step` that returns `Err(JobError)` ends the job with `Failed`. |
| P5 | The job adapter resolves `ByHash` inputs (§3.1) and calls `start` with the bytes. `start` is called once per job, before its first `step`. |
| P6 | Progress is `Progress` from the last `Continue`. `done <= total` when `total > 0`. |
| P7 | The adapter sends `cmd:job.progress` once every 16 job steps (rulings-r1 R2.10), and once at the start of the job. The field `JobRecord.progress` (state-model §2) is excluded from `state_hash` (ADR-1109 and VER), because it depends on scheduling; the same holds for `SessionState.gpu_timings` (ADR-0140). |
| P8 | A synchronous MCP-initiated call may wait for a job of any `JobKind` of §3.2. The adapter sums the work units (P2) charged by the steps of that job. When the sum exceeds `TOOL_FUEL_MAX` after a step, the adapter stops the job and reports an `EffectFailure` with `err:job.fuel_exhausted` (details `charged`, `budget`), so the job becomes `Failed` (row L4). The budget is a property of the waiting call, not a `JobRequest` field. |

### type:JobOutput

- **Owner:** ARCH

```rust
pub struct JobOutput {
    pub bytes: Vec<u8>,      // canonical encoding of the owner's output type; returned by the final step
}
```

### type:JobResult

- **Owner:** ARCH

```rust
pub struct JobResult {
    pub content_hash: ContentHash,   // blake3::hash of the canonical bytes (§3.4 rule R2)
    pub len: u64,                    // length of the canonical bytes
    pub payload: JobPayload,
}

pub enum JobPayload {
    Inline(Vec<u8>),                 // len <= JOB_OUTPUT_INLINE_MAX
    Spilled,                         // len > JOB_OUTPUT_INLINE_MAX; bytes written to the blob store by the adapter
}
```

### type:JobError

- **Owner:** ARCH

```rust
pub struct JobError {
    pub code: ErrorCode,
    pub message: String,
}
```

`JobError` codes are `err:job.*` for ARCH failures (`err:job.input_missing`, `err:job.step_failed`) and
the owner's `err:` codes otherwise. `JOB_STEP_BUDGET_UNITS` and the owner work units are listed in
`performance/budgets.md` §2 (PERF).

### 3.4 Job lifecycle

```
(none) --Effect::Job issued, record inserted--> Queued
Queued --cmd:job.progress from the adapter (job started)--> Running
Queued --cmd:job.cancel------------------------> Cancelled
Running --cmd:job.progress (Continue)----------> Running   (progress recorded)
Running --EffectResult Ok(Job)-----------------> Done
Running --EffectResult Err, or step Err--------> Failed
Running --cmd:job.cancel-----------------------> Cancelled
```

The table of transitions. Each row is one command or result; the rows are the complete set.

| # | Current status | Event | Next status | State change (`session`) | Other effect |
|---|---|---|---|---|---|
| L1 | (none) | a transition returns `Effect::Job` at position `i` | `Queued` | record inserted (transition.md §2.3 step 2a); `effect` inserted in `effects_in_flight` | runner receives the request |
| L2 | `Queued` | `cmd:job.progress` from the adapter, sent when the job starts (`done = 0` allowed) | `Running` | `progress` set; `running_since := Some(issued_at)` of that command, once (ADR-0094) | none |
| L3 | `Queued` or `Running` | `cmd:effect.result` with `Ok(Job(result))` | `Done` | effect removed from `effects_in_flight`; result inserted in `derived` (§4.1, rule R3) | `JobChanged` event |
| L4 | `Queued` or `Running` | `cmd:effect.result` with `Err(f)` | `Failed` | effect removed from `effects_in_flight`; `progress` unchanged | `JobChanged` event |
| L5 | `Queued` or `Running` | `cmd:job.cancel` | `Cancelled` | effect removed from `effects_in_flight`; effect id appended to `cancelled_effects` (S2 bound) | `Effect::CancelJob(job)` returned; `JobChanged` event |
| L6 | `Done`, `Failed`, `Cancelled` | `cmd:job.cancel` | unchanged | none | `err:job.not_cancellable` |
| L7 | any | `cmd:job.progress` after `Done`, `Failed` or `Cancelled` | unchanged | none | `err:job.not_cancellable` |
| L8 | any | `cmd:effect.result` for an id in `cancelled_effects` | unchanged | none | `Ok`, no change (REQ-ARCH-061) |
| L9 | any | `cmd:effect.result` for an id in neither set | unchanged | none | `err:effect.unknown_effect` |
| L10 | `Queued` or `Running`, with `base = Some(b)` where `b` is no longer the head | `cmd:effect.result` with `Ok(Job(result))` | `Failed` with `err:job.base_revision_stale` | effect removed from `effects_in_flight`; no derived entry; no project change | `JobChanged` event; the command returns `Ok` (rule R6, ADR-0139) |

Rules of the lifecycle:

- **R1 (no late state).** A worker that is cancelled sends no result. If one arrives anyway, L8 ignores it.
  If its id has been evicted from `cancelled_effects` (1024 entries, S2), L9 returns `err:effect.unknown_effect`.
  The runtime discards that error for a job result without writing it to `diag` (runtime.md §2).
- **R2 (hash).** `JobResult.content_hash` is `blake3::hash` of the canonical output bytes. For an inline payload the
  core recomputes the hash of the bytes and returns `err:effect.result_mismatch` on a difference (L3 is then not
  applied). For a spilled payload the adapter computes the hash while it writes the blob and reports a
  mismatch as an `EffectFailure` with the same code (ADR-0113).
- **R3 (cache key).** The derived store entry of a `Done` job is keyed by the job's `cache_key`
  (`JobRecord.cache_key`), not by the output hash. The value is `DerivedValue::Bytes` for an inline payload
  and `DerivedValue::Spilled(content_hash)` for a spilled one (incremental-computation.md §1).
- **R4 (progress order).** Progress is delivered as `cmd:job.progress` only. An `EffectResult` never carries
  progress (the `EffectOutput` enum has no progress variant).
- **R5 (records).** Records of finished jobs are evicted only under REQ-ARCH-012. An in-flight job's record is
  never evicted, so L3 and L4 always find their record.

- **R6 (base revision).** When `JobRecord.base = Some(b)`, the result of an `Ok(Job(result))` outcome is committed only
  if `head_of(&state.session.persistence, b.branch)` is `Some(r)` with `r.id == b.revision` (PER's `head_of`, ADR-0090 item 3). Otherwise row L10 applies:
  the job becomes `Failed` with `err:job.base_revision_stale` (details `expected` = `b.revision`, `actual` = the head as
  text or `"none"`), no derived entry is inserted, and the project is not changed. The stale result is discarded, not
  stored. The check runs in the command handler, so it is part of the transition and replays identically (ADR-0139).

### 3.5 Limits

| Constant | Value | Rule when reached |
|---|---|---|
| `JOB_RECORDS_MAX` | 4096 | state-model REQ-ARCH-012: evict oldest finished; else `err:job.table_full` |
| `JOB_INPUT_INLINE_MAX` | 64 MiB | use `ByHash` |
| `JOB_OUTPUT_INLINE_MAX` | 1 MiB (1 048 576 bytes) | spill the output to the blob store (§3.4 R2) |
| `JOB_WORKERS_MAX` (native) | 8 | thread pool size is `min(8, available parallelism)` |
| `JOB_WORKERS_MAX` (browser) | 4 | Web Workers, `min(4, hardware concurrency)` |
| Concurrent jobs per actor | 64 | `err:job.table_full` when the actor already has 64 `Queued`/`Running` |
| `RENDER_BYTE_BUDGET` (REN, ADR-0418) / `JOB_BYTE_BUDGET_BROWSER` (PERF) | 1 GiB / 256 MiB | per job peak bytes on native and on the browser profile (ADR-1079; refusal by the owner) |
| `TOOL_FUEL_MAX` (SEC) | 500 000 000 units | work units charged to one job that a synchronous MCP call waits for (rule P8) |

## 4. Commands

### type:JobCommand

- **Owner:** ARCH

```rust
pub enum JobCommand {
    Cancel { job: JobId },                       // cmd:job.cancel
    Progress { job: JobId, progress: Progress }, // cmd:job.progress
}
```

### cmd:effect.result — Re-enter an effect result

- **Satisfies:** REQ-ARCH-060, REQ-ARCH-061, REQ-ARCH-065
- **Gating:** REQ-ARCH-060, REQ-ARCH-061, REQ-ARCH-065, REQ-ARCH-066, REQ-ARCH-069, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** eff:Emit, eff:Effect
- **Limits:** limit.arch_job_output_inline_max
- **Generator:** gen.EffectCorruption
- **Payload:** `EffectResult` (§2). The payload is the `Command::EffectResult` variant (commands.md §1, exception E2).
- **Result:** `()`. Applies the lifecycle rows L3, L4, L8, L9 and L10 of §3.4.
- **Errors:** `err:effect.unknown_effect` (details: `effect`) when the id is neither in
  `effects_in_flight` nor in `cancelled_effects`; `err:effect.invalid_result` (details: `effect`) when the outcome variant does not match the kind of the effect in flight (checked after the unknown-effect check and before the base and hash checks); `err:effect.result_mismatch` (details: `effect`,
  `expected`, `actual`) for an inline job output whose hash is wrong; a spilled output whose hash the adapter found wrong arrives as an `EffectFailure` with the same code and fails the job (row 7 of the effect-result table). The error of an owner handler is returned unchanged (`pass`, rows 3 and 8 of the effect-result table).
- **Undo:** None. Session state is not undoable; project changes caused by a result (for example a
  store write) are recorded by PER as their own revision in the store handler.
- **Surfaces:** UI: none (the runner submits results; no control shows them); MCP: `effect_result` (generated, gated by the `host.effects` capability of
  SEC, held only by the host); CLI: none (results come from the runner only).

Algorithm:
1. If `effect.id` is in `cancelled_effects`, return `Ok` with no state change (L8, REQ-ARCH-061). Cancelled
   results never reach state.
2. If `effect.id` is not in `effects_in_flight`, return `err:effect.unknown_effect` (L9).
2a. If the outcome is an `Ok` output whose variant does not match the kind of the effect in flight, return `err:effect.invalid_result`. This check comes after step 2 and before the base check and the hash check of step 4, so a result of the wrong kind never reaches a job record.
3. Remove `effect.id` from `effects_in_flight`.
4. Match the outcome:
   - `Ok(Job(result))`: first apply the base check of rule R6 (row L10 on failure, which leaves the derived store and the project unchanged and returns `Ok`). Otherwise, for an inline payload recompute the hash (R2); on mismatch return
     `err:effect.result_mismatch`. Insert the derived entry under the job's `cache_key` (R3) through
     `store_insert` (incremental-computation.md §2), set the job `Done` (L3) and emit `JobChanged`. **Delivery rule:**
     in the same transition, whatever the `InsertOutcome` (`Inserted`, `AlreadyPresent` or `Refused`), the `JobResult` is passed
     once to the owner handler of the job's `JobKind` (§3.2 table), together with the `JobRecord`. On `Refused` the handler is
     the only path to the bytes: an inline payload is in the `JobResult`, and a spilled one stays in the boundary blob store under
     `content_hash`, which the derived store does not pin (ADR-0113) and which the handler reads through `BlobSource` or stores
     in its own command. The `DerivedStore` is unchanged by a `Refused` outcome.
   - `Err(f)`: set the job `Failed` with `f.code` (L4) and emit `JobChanged`.
   - `Ok(Gpu(GpuOutput::Presented { timings, .. }))`: set `session.gpu_timings := Some(timings)` (ADR-0140, rule S14);
     the value is measured and is excluded from the state hash. Other `Gpu` outputs are passed to REN's handler.
   - Other outputs are passed to their owner's handler, which is part of the owner's specification.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `effect.is_cancelled(State, Effect)` | `ok(State, unit(), [])` | `REQ-ARCH-061`, `AC-ARCH-066.1` |
| 2 | `\+ effect.in_flight(State, Effect)` | `err:effect.unknown_effect` | `REQ-ARCH-060`, `AC-ARCH-066.1` |
| 3 | `effect.kind_mismatch(State, Effect, Outcome)` | `err:effect.invalid_result` | `REQ-ARCH-065`, `REQ-ARCH-066` |
| 4 | `true` | `ok(effect.settled_state(State, Effect, Outcome), unit(), [Emit(JobChanged(effect.job(State, Effect))), each(effect.owner_effects(State, Effect, Outcome), E, Effect(E))])` | `REQ-ARCH-066`, `REQ-ARCH-069` |

Rows 1 to 3 decide the checks that come before the owner handler runs, in the order of algorithm steps 1, 2 and 2a. Rows 4 to 9 are reached by a result of a kind that matches an effect in flight (row 4 is the `Step` output of a simulation job, `physics/sim-jobs.md` section 5, ADR-1164: it emits `evt:app.receipt` (`architecture/domain-events.md` section 7.1) with the job's `requested_by` and the `Stepped` receipt of sim-jobs section 5, and its helpers are the ones named in the row); its outcome is the outcome of the first row of the effect-result table below whose `Effect` and `Result` patterns both match (step 4), and the term in the cell is the common shape of those outcomes. `effect.is_cancelled(State, Effect)` holds when the id `Effect` of the payload is in `cancelled_effects` (rows L8, rule R1; the runtime discards the error of an evicted id for a job result, runtime.md §2). `effect.in_flight(State, Effect)` holds when it is a key of `effects_in_flight`. `effect.kind_mismatch(State, Effect, Result)` holds when `Result` is `Ok(Output)` and the variant of `Output` is not the one that the effect in flight maps to (`Store` for `Store`, `Job` for `Job`, `Gpu` for `Gpu`, `Clipboard` for `ClipboardRead`, `WriteFiles` for `WriteFiles`, `PickFile` for `PickFile`; §2.1 `effect_kind`); an `Err(EffectFailure)` matches every kind. `effect.job(State, Effect)` is the id of the job of that effect, where the effect is a job; the `JobChanged` event is emitted only by the rows of the effect-result table that name it. `effect.settled_state(State, Effect, Result)` is `State` with the effect removed from `effects_in_flight` and the effects of the matching row applied. `effect.owner_effects(State, Effect, Result)` is the effect list of the owner handler to which the result is passed, in the order the handler returns them. The transition, not the handler, appends the history entry of a changed document (transition.md section 2.2, ADR-1171 decision D1), so this command adds none. `Effect(E)` is the effect `E` exactly as the handler returned it (the head `eff:Effect` of `contracts.md` section 5).

**Effect-result table.**

| # | Effect | Result | Outcome | Ref |
|---|---|---|---|---|
| 1 | `Job(_)` | `Ok(Job(R)) and effect.base_stale(State, Effect)` | `ok(effect.job_stale_state(State, Effect), unit(), [Emit(JobChanged(effect.job(State, Effect)))])` | `REQ-ARCH-069`, `AC-ARCH-069.1` |
| 2 | `Job(_)` | `Ok(Job(R)) and effect.inline_hash_wrong(R)` | `err:effect.result_mismatch` | `REQ-ARCH-065`, `AC-ARCH-065.2` |
| 3 | `Job(_)` | `Ok(Job(R)) and effect.owner_failed(State, Effect, Outcome)` | `pass(effect.owner_error(State, Effect, Outcome))` | `REQ-ARCH-066` |
| 4 | `Job(_)` | `Ok(Job(R)) and sim.is_step_job(State, Effect)` | `ok(sim.step_output_state(effect.settled_state(State, Effect, Result), Effect, R), unit(), [Emit(JobChanged(effect.job(State, Effect))), Emit(AppReceipt(effect.requested_by(State, Effect), sim.step_receipt(State, Effect, R)))])` | `ADR-1164`, `REQ-PHY-045`, `architecture/domain-events.md` section 7.1 (`evt:app.receipt`), `architecture/commands.md` section 4.2 |
| 5 | `Job(_)` | `Ok(Job(R))` | `ok(effect.job_done_state(State, Effect, R), unit(), [Emit(JobChanged(effect.job(State, Effect))), each(effect.owner_effects(State, Effect, Outcome), E, Effect(E))])` | `REQ-ARCH-065`, `REQ-ARCH-066` |
| 6 | `Gpu(_)` | `Ok(Gpu(Presented(Timings)))` | `ok(effect.timings_state(State, Effect, Timings), unit(), [])` | `REQ-ARCH-066`, `ADR-0140` |
| 7 | `Job(_)` | `Err(F)` | `ok(effect.job_failed_state(State, Effect, F), unit(), [Emit(JobChanged(effect.job(State, Effect)))])` | `REQ-ARCH-066`, `AC-ARCH-066.1` |
| 8 | `_` | `_ and effect.owner_failed(State, Effect, Outcome)` | `pass(effect.owner_error(State, Effect, Outcome))` | `REQ-ARCH-066`, `AC-ARCH-066.3` |
| 9 | `_` | `_` | `ok(effect.handled_state(State, Effect, Outcome), unit(), [each(effect.owner_effects(State, Effect, Outcome), E, Effect(E))])` | `REQ-ARCH-066`, `AC-ARCH-066.3` |

The `Result` cell is a pattern of the `EffectResult` outcome, optionally followed by `and` and a guard that is evaluated like a `When` cell once the patterns match. `effect.base_stale(State, Effect)` holds when the job record has `base = Some(b)` and `head_of(session.persistence, b.branch)` is not `Some(r)` with `r.id == b.revision` (rule R6); `effect.job_stale_state` sets the job `Failed` with `err:job.base_revision_stale` (details `expected`, `actual`), inserts no derived entry, leaves the project unchanged, and the command returns `Ok` (L10). `effect.inline_hash_wrong(R)` holds when the payload of `R` is inline and its `content_hash` differs from `blake3::hash` of its bytes (R2); the transition then applies no change (L3 is not applied). A spilled payload is checked by the adapter, which reports a mismatch as an `Err(EffectFailure)` with the same code, taken by row 7. `effect.owner_failed(State, Effect, Result)` holds when the owner handler of the job kind (rows 3 to 5) or of the effect kind (row 8), to which the result is passed, returns an error; `effect.owner_error(...)` is that error unchanged, and the whole command then fails with the input state kept. `effect.job_done_state(State, Effect, R)` sets the job `Done` (L3) and inserts the derived entry under the job's `cache_key` through `store_insert` (R3; whatever the `InsertOutcome`, the `JobResult` is delivered once to the owner handler, per the delivery rule of step 4). `effect.job_failed_state(State, Effect, F)` sets the job `Failed` with `F.code` (L4) and leaves `progress` unchanged. `effect.timings_state(State, Effect, Timings)` sets `session.gpu_timings := Some(Timings)` (ADR-0140, rule S14; the value is measured and excluded from the state hash); every other `Gpu` output is passed to REN's handler by row 9. `effect.handled_state(State, Effect, Result)` is `State` with the effect removed from `effects_in_flight` and the state change of the owner handler applied.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_job_output_inline_max` | `1048576` | bytes | `REQ-ARCH-065` |
| `limit.arch_job_input_inline_max` | `67108864` | bytes | `REQ-ARCH-065` |

The generator of AC-ARCH-065.2 draws the length of an inline job output (at least one byte) and one corruption: a byte of the output or a byte of the hash, at a drawn position, XORed with a drawn non-zero mask, so that the hash and the bytes always differ.

```noema gen.EffectCorruption
def gen.EffectCorruption :: u64 -> u64 -> effect_corruption.
gen.EffectCorruption(Seed, Case) :=
    Len is rand.range(seed.derive(Seed, "length"), Case, 1, limit.arch_job_output_inline_max),
    Target is rand.pick(seed.derive(Seed, "target"), Case, [OutputByte(), HashByte()]),
    EffectCorruption(Len, Target,
        rand.range(seed.derive(Seed, "position"), Case, 0, case(Target, [OutputByte() => Len - 1, HashByte() => 31])),
        rand.range(seed.derive(Seed, "mask"), Case, 1, 255)).
```

### cmd:job.cancel — Cancel a job

- **Satisfies:** REQ-ARCH-062
- **Gating:** REQ-ARCH-040, REQ-ARCH-047, REQ-ARCH-062, REQ-ARCH-066, REQ-SEC-002
- **Effects:** eff:CancelJob, eff:Emit
- **Limits:** none
- **Payload:** `{ job: JobId }`.
- **Result:** `()`. Applies row L5 of §3.4.
- **Errors:** `err:job.not_found` (details: `job`), `err:job.not_cancellable` (details: `job`, `status`) when the
  status is `Done`, `Failed` or already `Cancelled` (row L6; cancelling an already cancelled job is an error so
  that duplicate MCP calls are visible).
- **Undo:** None.
- **Surfaces:** UI: job list panel `ui:panel.jobs` cancel button; MCP: `job_cancel`; CLI: `eidovra job cancel <id>`.

Algorithm: look up the record (`err:job.not_found`); if its status is `Queued` or `Running`, set it
`Cancelled`, remove its `effect` from `effects_in_flight`, append the `effect` to `cancelled_effects` (dropping
the oldest entry when the list holds 1024), return `Effect::CancelJob(job)`, and emit `JobChanged`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ job.exists(State, Job)` | `err:job.not_found` | `REQ-ARCH-062` |
| 2 | `\+ job.is_active(State, Job)` | `err:job.not_cancellable` | `REQ-ARCH-062`, `AC-ARCH-062.1` |
| 3 | `true` | `ok(job.cancelled_state(State, Job), unit(), [CancelJob(Job), Emit(JobChanged(Job))])` | `REQ-ARCH-062`, `REQ-ARCH-066` |

`job.exists(State, Job)` holds when the job records of `State` have an entry for `Job`. `job.is_active(State, Job)` holds when that entry's status is `Queued` or `Running`. `job.cancelled_state(State, Job)` sets the status to `Cancelled` (row L5), removes the job's `effect` from `effects_in_flight`, and appends it to `cancelled_effects`, dropping the oldest entry when the list is full. Cancelling a finished or already cancelled job is an error, so that duplicate calls are visible.

### 4.3 Progress updates

The job adapter turns its progress messages into `cmd:job.progress` (rule R4). Intermediate progress is never
an `EffectResult`.

### cmd:job.progress — Record job progress

- **Satisfies:** REQ-ARCH-062
- **Gating:** REQ-ARCH-040, REQ-ARCH-047, REQ-ARCH-062, REQ-ARCH-066, REQ-SEC-002, REQ-SEC-004
- **Effects:** none
- **Limits:** none
- **Payload:** `{ job: JobId, progress: Progress }`.
- **Result:** `()`. Sets `jobs[job].progress := progress`, and sets `status := Running` and `running_since := Some(issued_at)` when it was `Queued` (row L2); `running_since` is never changed again.
- **Errors:** `err:job.not_found` (details: `job`); `err:job.not_cancellable` (details: `job`, `status`)
  when the job is `Done`, `Failed` or `Cancelled`, so late progress after cancellation changes nothing (row L7);
  `err:job.invalid_progress` (details: `done`, `total`) for `done > total > 0`.
- **Undo:** None.
- **Surfaces:** UI: `ui:panel.jobs` progress bar (display only); MCP: `job_progress` (generated, ADR-0010); CLI: none (progress comes from the adapter only).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ job.exists(State, Job)` | `err:job.not_found` | `REQ-ARCH-062` |
| 2 | `\+ job.is_active(State, Job)` | `err:job.not_cancellable` | `REQ-ARCH-062`, `REQ-ARCH-066` |
| 3 | `progress.done(Progress) > progress.total(Progress) and progress.total(Progress) > 0` | `err:job.invalid_progress` | `REQ-ARCH-062` |
| 4 | `true` | `ok(job.progress_state(State, Job, Progress), unit(), [])` | `REQ-ARCH-066` |

`job.exists(State, Job)` holds when the job records of `State` have an entry for `Job`. `job.is_active(State, Job)` holds when that entry's status is `Queued` or `Running`, so late progress after a cancellation or a finish changes nothing (row L7). `job.progress_state(State, Job, Progress)` sets `progress` of the entry to `Progress`; when its status was `Queued` it becomes `Running` and `running_since` becomes `issued_at` (row L2), and `running_since` is never set again. Intermediate progress is never an `EffectResult`. The checks run in the order of the rows: the state checks (not found, not cancellable) before the payload guard on `done` and `total`.

## 5. Requirements

The requirements REQ-ARCH-060 to REQ-ARCH-069 and their acceptance criteria are in [effects-jobs-requirements.md](effects-jobs-requirements.md).

## 6. Error codes

Each row defines a code of this document (identifiers.md §3.2). Details keys are fixed here.

| Code | Condition | Details keys |
|---|---|---|
| `err:job.not_found` | §4 `cmd:job.cancel`, `cmd:job.progress`: no record for the id | `job` (id) |
| `err:job.not_cancellable` | rows L6, L7: the job is `Done`, `Failed` or `Cancelled` | `job` (id), `status` (text) |
| `err:job.invalid_progress` | `cmd:job.progress` with `done > total > 0` | `done` (int), `total` (int) |
| `err:job.table_full` | §2.3 step 2a: `JOB_RECORDS_MAX` reached with no finished record, or the actor has 64 active jobs | `limit` (int), `actual` (int) |
| `err:job.input_missing` | §3.1: a `ByHash` input cannot be resolved; reported by the adapter as `EffectFailure` | `hash` (id text) |
| `err:job.step_failed` | §3.3: a `step` returned `JobError` and the owner's code is not used, or a job panicked on a worker (performance/parallelism.md) | `job` (id), `inner_code` (text) |
| `err:job.fuel_exhausted` | rule P8: a job charged more than `TOOL_FUEL_MAX` for a synchronous MCP call; reported by the adapter as `EffectFailure` | `charged` (int), `budget` (int) |
| `err:job.base_revision_stale` | rule R6, row L10: the head of the base branch is not the base revision | `expected` (text), `actual` (text) |
| `err:effect.unknown_effect` | `cmd:effect.result` for an id in neither `effects_in_flight` nor `cancelled_effects` | `effect` (id) |
| `err:effect.result_mismatch` | `cmd:effect.result` whose inline hash, or spilled hash reported by the adapter, differs from the bytes | `effect`, `expected`, `actual` |
| `err:effect.executor_fault` | An executor panicked on native (caught, defence in depth) or returned an output the runner rejects on browser (runtime.md §3 rule 4) | `effect` (id) |
| `err:effect.invalid_result` | `cmd:effect.result` whose outcome variant does not match `effect_kind` | `effect` (id) |
| `err:effect.in_flight_limit` | §2.3 step 2a: `EFFECTS_IN_FLIGHT_MAX` would be exceeded (state-model §5) | `limit` (int), `actual` (int) |

Codes owned by an effect's owner (for example `err:platform.*`, `err:job.*` of a job owner) appear in the owner's
specification and are returned unchanged in `EffectFailure.code`.

## 7. Invariants

### INV-ARCH-009 — In-flight effects are tracked
- **Statement:** `session.effects_in_flight` contains exactly the ids of effects whose `EffectKind` expects a result and whose result has not yet been applied, and no cancelled effect.
- **Verification:** property (TEST-ARCH-060)

```formal
statement := all(S, session_state, holds(arch.effects_in_flight(S) == arch.expecting_unapplied(S) and (\+ arch.cancelled_in_flight(S)))).
evidence := universal.
```

## 8. Platform, security, testing

- Platform: native jobs use threads; browser jobs use Web Workers with canonical bytes (ADR-0005). The
  job functions are identical; the transport differs. Only `eidovra-jobs` and the blob adapters differ between platforms.
- Security: `Effect` values carry no capability; a capability is checked by the host before a
  request is executed (security). `FilePickRequest` never includes a path chosen by a model (SEC rule).
- Testing: TEST-ARCH-060 to TEST-ARCH-069 in [tests.md](tests.md).

## 9. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-060 to REQ-ARCH-069 in [effects-jobs-requirements.md](effects-jobs-requirements.md).
