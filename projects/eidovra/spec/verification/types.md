# Types of the test architecture

Owner: VER. Subsystem index: [index.md](index.md). Every type of the VER area is defined here once.
Types that a test uses but that another owner defines (`AppState`, `Command`, `CommandEnvelope`,
`ContentHash`, `Seed`, `ReplicaId`, `GpuRequest`, `ErrorCode`, `ResourceLimits`, `BenchmarkSummary`,
`Verdict`, `RunRecord`) are referenced by name and are not redefined. Functions and algorithms are
defined where they are used ([numerics.md](numerics.md), [performance.md](performance.md),
[coverage-mutation.md](coverage-mutation.md)).

## Test configuration

### type:TestTier

- **Owner:** VER

```rust
/// The tier a test belongs to. Selected by the `heavy` feature only (tiers-ci.md §1).
pub enum TestTier {
    Routine,
    Heavy,
}
```

### type:TestState

- **Owner:** VER

```rust
/// The state of one test in one run (index.md §10). `Skipped` is accepted only where the gate
/// names it (golden-snapshot-subjective.md §10); a gate passes only when every test it includes
/// is `Passed` or an accepted `Skipped`.
pub enum TestState {
    Defined,                                 // identifier in the specification
    Present,                                 // identifier in code exactly once
    Running,
    Passed,
    Failed,
    Skipped { reason: String },              // reason names the probe record that caused the skip
}
```

### type:PropertyConfig

- **Owner:** VER

```rust
/// Configuration of one property test. Constructed only by `PropertyConfig::for_test` or
/// `PropertyConfig::for_class(test_path, class)`, which are pure and read the `heavy` feature,
/// never the environment.
pub struct PropertyConfig {
    pub cases: u32,                          // class value of property-exhaustive.md §1 table: default 64 routine, 10_000 heavy; other classes per `PropertyClass` (sampled domain 1_000 / 100_000, scene property 64 / 1_000, stated count min(N, 64) / N)
    pub rng_seed: u64,                       // stream_seed("test:" + test_path).0 (property-exhaustive.md §1 rule 1)
    pub failure_persistence: PersistedFailures,
}
```

### type:PropertyClass

- **Owner:** VER

```rust
/// The class of a property test, which fixes its case counts (property-exhaustive.md §1 table).
pub enum PropertyClass {
    Default,                                 // 64 routine, 10_000 heavy
    SampledDomain,                           // 1_000 routine, 100_000 heavy
    SceneProperty,                           // 64 routine, 1_000 heavy
    StatedCount(u32),                        // N: min(N, 64) routine, N heavy
}
```

### type:PersistedFailures

- **Owner:** VER

```rust
/// Where failing cases are stored: a committed text file of `<seed hex> <case index>` lines, one file
/// per test module, replayed before any novel case (property-exhaustive.md §1 rule 3).
pub enum PersistedFailures {
    FailureFile,                             // eidovra-conformance/tests/properties/failures/<module>.txt, committed
}
```

### type:ExhaustiveDomain

- **Owner:** VER

```rust
/// A finite domain declared by an exhaustive test. A product of factors is one declaration per
/// enumerated factor combination (property-exhaustive.md §2.1). The sum of `size` over the
/// declarations is checked against the budgets of property-exhaustive.md §2.1.
pub struct ExhaustiveDomain {
    pub name: &'static str,                  // e.g. "(u8, u8) for BlendMode::Multiply"
    pub size: u64,                           // exact number of points in the domain
    pub tier: TestTier,                      // the tier in which the test enumerates it
    /// The expected-value oracle of the domain: the name of a reference function in the
    /// `eidovra-conformance` test crate, written independently of production code (numerics.md §4 rule 5).
    /// For the BlendMode domains it is `blend_reference` (property-exhaustive.md AC-VER-004.2). A production
    /// function is never an oracle, and a committed table is never the oracle of a domain whose expected
    /// values are computed by a formula.
    pub oracle: &'static str,
}
```

### type:PropertyReport

- **Owner:** VER

```rust
/// The effective configuration of one property test, written to the test report.
pub struct PropertyReport {
    pub test_path: String,
    pub cases: u32,                          // the count of the test's class (property-exhaustive.md §1 table)
    pub rng_seed: u64,
    pub class: &'static str,                 // "default", "sampled_domain", "scene_property" or "stated_count"
}
```

## Comparison

### type:ToleranceClass

- **Owner:** VER

```rust
/// The three classes of acceptance criterion (identifiers §4 `Class`).
pub enum ToleranceClass {
    Exact,
    Approximate,
    Subjective,
}
```

### type:ToleranceSpec

- **Owner:** VER

```rust
/// Absolute and relative tolerance. Both fields are private, so a value can only be made by
/// `ToleranceSpec::new`, which returns `None` unless both are finite and non-negative. The
/// accessors `abs()` and `rel()` are the only readers (numerics.md §2).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ToleranceSpec {
    abs: f64,   // finite, >= 0
    rel: f64,   // finite, >= 0
}
```

### type:PixelDelta

- **Owner:** VER

```rust
/// Result of comparing two canonical pixel buffers of equal size (numerics.md §2).
pub struct PixelDelta {
    pub max_channel_delta: u8,       // max over all channels of |a - b|
    pub mismatched_fraction: f64,    // pixels with any channel delta > 0, divided by the pixel count
}
```

## Replay and conformance

### type:LogId

- **Owner:** VER

```rust
/// Identifier of a replay log within the corpus: `[a-z0-9_-]{1,64}`.
pub struct LogId(pub String);
```

### type:FixtureId

- **Owner:** VER

```rust
/// Name of a code-built fixture: `[a-z0-9_.-]{1,64}`, resolved by `fixtures::build`
/// (replay-conformance.md §2).
pub struct FixtureId(pub String);
```

### type:ErrorCodeText

- **Owner:** VER

```rust
/// Canonical text of an `err:` code, for example "layer.not_found".
pub struct ErrorCodeText(pub String);
```

### type:ReplayLog

- **Owner:** VER

```rust
/// A recorded, replayable session of commands against one fixture state.
pub struct ReplayLog {
    pub header: ReplayHeader,
    pub steps: Vec<ReplayStep>,              // at most 4096 steps; every step is ExecutionMode::Execute
}
```

### type:ReplayHeader

- **Owner:** VER

```rust
pub struct ReplayHeader {
    pub format_version: u16,                 // 1
    pub log_id: LogId,
    pub fixture: FixtureId,
    pub initial_state: ContentHash,          // state_hash of the fixture's AppState (replay-conformance.md §1.1)
}
```

### type:ReplayStep

- **Owner:** VER

```rust
pub struct ReplayStep {
    pub index: u32,                          // dense, step i has index i
    pub envelope: Vec<u8>,                   // canonical encoding of CommandEnvelope (mode Execute)
    pub expected: ExpectedOutcome,
    pub expected_effects_hash: ContentHash,  // hash of the canonical encoding of the returned effects
}
```

### type:ExpectedOutcome

- **Owner:** VER

```rust
/// The outcome a replay step must produce.
pub enum ExpectedOutcome {
    /// `transition` returns Ok and the new state's `state_hash` equals `state_hash`.
    Ok { state_hash: ContentHash },
    /// `transition` returns Err with this code; the state is unchanged (contracts §4).
    Err { code: ErrorCodeText },
}
```

### type:ReplayVerdict

- **Owner:** VER

```rust
/// The verdict of replaying one log.
pub enum ReplayVerdict {
    Match { steps: u32 },
    Divergence { step: u32, field: DivergenceField, expected: DivergenceValue, actual: DivergenceValue },
    Rejected { step: Option<u32>, reason: ReplayRejection },
}
```

### type:DivergenceField

- **Owner:** VER

```rust
pub enum DivergenceField { StateHash, EffectsHash, ErrorCode, OutcomeKind }
```

### type:DivergenceValue

- **Owner:** VER

```rust
/// The value compared for a divergence field (replay-conformance.md §3 table).
pub enum DivergenceValue {
    Hash(ContentHash),                       // StateHash and EffectsHash
    Text(ErrorCodeText),                     // ErrorCode
    Kind(OutcomeKindTag),                    // OutcomeKind
}

/// 0 = Ok outcome, 1 = Err outcome.
pub struct OutcomeKindTag(pub u8);
```

### type:ReplayRejection

- **Owner:** VER

```rust
pub enum ReplayRejection {
    MalformedLog,
    IndexGap,
    InitialStateMismatch,
    UnknownFixture,
    UnsupportedFormatVersion,
    DryRunStep,                              // a step's envelope has ExecutionMode::DryRun (ADR-1109)
}
```

### type:CorpusManifest

- **Owner:** VER

```rust
/// Canonical encoding stored as `corpus.manifest`.
pub struct CorpusManifest {
    pub format_version: u16,                 // 1
    pub entries: Vec<CorpusEntry>,           // sorted by log_id; at least 50 entries (replay-conformance.md §4)
    pub expected_report_hash: ContentHash,   // the reference every platform must reproduce
}
```

### type:CorpusEntry

- **Owner:** VER

```rust
pub struct CorpusEntry {
    pub log_id: LogId,
    pub file_hash: ContentHash,              // BLAKE3 of the .replay file bytes
    pub steps: u32,
}
```

### type:ConformanceRecord

- **Owner:** VER

```rust
/// One record per step of every log, in corpus order.
pub struct ConformanceRecord {
    pub log_id: LogId,
    pub step: u32,
    pub outcome: OutcomeKindTag,             // 0 = Ok outcome, 1 = Err outcome
    pub state_hash: Option<ContentHash>,     // present for Ok outcomes
    pub effects_hash: ContentHash,
    pub export_hash: Option<ContentHash>,    // present when the step's derived layer holds a compiled export
}
```

### type:ConformanceReport

- **Owner:** VER

```rust
pub struct ConformanceReport {
    pub platform: PlatformId,
    pub records: Vec<ConformanceRecord>,
    pub report_hash: ContentHash,            // BLAKE3 of the canonical encoding of `records` only
}
```

### type:PlatformId

- **Owner:** VER

```rust
/// Each platform has one runner (replay-conformance.md §5). A platform whose runner is not
/// available is recorded as not run, and it blocks gate G3.
pub enum PlatformId {
    NativeX86_64Linux,
    NativeAarch64Linux,
    NativeX86_64Windows,
    Wasm32HeadlessChrome,
    Wasm32HeadlessFirefox,
}
```

## Golden images, reviews and data

### type:SceneName

- **Owner:** VER

```rust
/// Scene name of a golden: `[a-z0-9_-]{1,48}`, with no `.`. One grammar covers ART's `RefSceneId` values
/// (meadow-edge, creature-grove, small-character-depth) and the scenario scene names of
/// golden-snapshot-subjective.md §1.1 (scn01-creature, scn-05).
pub struct SceneName(pub String);
```

### type:ViewName

- **Owner:** VER

```rust
/// View name of a golden: one or more segments of `[a-z0-9_-]{1,48}` joined by `.`, at most 144 bytes in
/// all (main, close, side, creature-01.before.side). ART's view names (`main`, `close`) are segments.
pub struct ViewName(pub String);
```

### type:GoldenKey

- **Owner:** VER

```rust
/// The render request a golden records (ADR-1112). This is the one field list of GoldenKey: `scene`, `view`
/// and `width` (the canvas width in pixels, a field of the key, never part of a name). ART's reference goldens
/// use `scene = RefSceneId`, `view` = the ART view name and `width` = the reference canvas width; scenario
/// goldens use the scenario scene name and view of golden-snapshot-subjective.md §1.1. The file name is
/// `<scene>.<view>.<width>.golden`, parsed from its ends (scene before the first `.`, width after the last).
pub struct GoldenKey {
    pub scene: SceneName,
    pub view: ViewName,
    pub width: u32,
}
```

### type:GoldenColourMode

- **Owner:** VER

```rust
pub enum GoldenColourMode {
    Rgba8,                                   // 4 bytes per pixel, straight alpha, sRGB encoded (RAS)
    Gray8,                                   // 2 bytes per pixel: value, alpha (RAS)
    Indexed8,                                // 1 byte per pixel: palette index (RAS)
}
```

### type:GoldenRecord

- **Owner:** VER

```rust
/// Canonical pixels of one render, row-major from the top-left corner, with no padding.
pub struct GoldenRecord {
    pub key: GoldenKey,
    pub height: u32,
    pub colour_mode: GoldenColourMode,
    pub pixels: Vec<u8>,                     // len == width * height * bytes_per_pixel, checked on decode
    pub content_hash: ContentHash,           // BLAKE3 of the canonical encoding of the four fields above
}
```

### type:GoldenManifestEntry

- **Owner:** VER

```rust
/// One entry of the golden manifest. The revision history of a golden (every previous digest, the reason and
/// the actor of each change) and the art direction hash it was rendered with are not held here: they are
/// ART's `GoldenRevision` values (rendering/art-direction/reference-golden.md), stored in the project's
/// `golden/` directory and keyed by `GoldenKey`. The manifest carries only the current digest, so the
/// same fact is not stored twice (contracts §17 rule 2; ADR-0427).
pub struct GoldenManifestEntry {
    pub key: GoldenKey,
    pub file_hash: ContentHash,              // BLAKE3 of the .golden file bytes
    pub content_hash: ContentHash,           // equals GoldenRecord::content_hash
    pub review: Option<ReviewId>,            // the accepted GoldenChange review (golden-snapshot-subjective.md §4)
}
```

### type:ValueGoldenKey

- **Owner:** VER

```rust
/// The key of a value scenario golden (golden-snapshot-subjective.md §1.1): the scenario scene and the
/// stem after it, which may contain `.` separators. Image scenario goldens use `GoldenKey` instead.
pub struct ValueGoldenKey {
    pub scene: SmolStr,                      // [a-z0-9_-]{1,48}, the text before the first '.' of the file name
    pub name: SmolStr,                       // the rest of the file stem; [a-z0-9_.-]{1,96}
}
```

### type:ValueGoldenValue

- **Owner:** VER

```rust
/// The value of a value scenario golden. Each variant has one canonical encoding (contracts §15).
pub enum ValueGoldenValue {
    Hash(ContentHash),                       // one BLAKE3 content hash
    Hashes(Vec<ContentHash>),                // an ordered list of content hashes, in the scenario's order
    StateHash { hash: ContentHash, events: u64 }, // a sandbox state hash and the event count at that step
    Count(u64),                              // a count of entries or of pixels
}
```

### type:ValueGoldenRecord

- **Owner:** VER

```rust
/// A value scenario golden as stored in `goldens/values/<scene>.<name>.golden`.
pub struct ValueGoldenRecord {
    pub key: ValueGoldenKey,
    pub value: ValueGoldenValue,
    pub content_hash: ContentHash,           // BLAKE3 of the canonical encoding of the two fields above
}
```

### type:ValueGoldenManifestEntry

- **Owner:** VER

```rust
/// One entry of `goldens/values/manifest.bin`; the fields and the review rule are those of `GoldenManifestEntry`.
pub struct ValueGoldenManifestEntry {
    pub key: ValueGoldenKey,
    pub file_hash: ContentHash,              // BLAKE3 of the .golden file bytes
    pub content_hash: ContentHash,           // equals ValueGoldenRecord::content_hash
    pub review: Option<ReviewId>,            // the accepted GoldenChange review (golden-snapshot-subjective.md §4)
}
```

### type:ReviewId

- **Owner:** VER

```rust
/// Matches `review-[0-9]{8}-[0-9]{2}`.
pub struct ReviewId(pub String);
```

### type:ReviewerLabel

- **Owner:** VER

```rust
/// Matches `[a-z0-9][a-z0-9._-]{0,63}`.
pub struct ReviewerLabel(pub String);
```

### type:ReviewRecord

- **Owner:** VER

```rust
pub struct ReviewRecord {
    pub review_id: ReviewId,
    pub reviewer: ReviewerLabel,
    pub implementer: ReviewerLabel,
    pub subject: ReviewSubject,
    pub render_content_hash: ContentHash,
    pub reference_material: Vec<ContentHash>,
    pub scores: Vec<RubricScore>,
    pub decision: ReviewDecision,
    pub notes: String,                       // at most 4096 bytes
}
```

### type:ReviewSubject

- **Owner:** VER

```rust
pub enum ReviewSubject {
    GoldenChange { key: GoldenKey, previous_hash: ContentHash, reason: String },
    CorpusChange { changed_logs: Vec<LogId>, previous_report_hash: ContentHash },
    PublicSurfaceChange { snapshot: String, diff_hash: ContentHash },
    RoundJudgement { round: String },
    /// The ART subjective judgement of one golden view (constraints-metrics.md, "Subjective judgement").
    /// Its scores use the five ART items of `RubricItem` (R1 to R5), and its review rule is ART's
    /// (AC-ART-025.1, golden-snapshot-subjective.md §3); see that section for the two- and three-reviewer rule.
    ArtViewJudgement { key: GoldenKey, art_direction_hash: ContentHash },
    /// A reviewed change of a benchmark workload's output (performance.md §3, AC-VER-017.8). `workload` is
    /// `PerfResult::workload`; the review resets the output baseline to `new_output_hash`.
    WorkloadOutputChange { workload: String, previous_output_hash: ContentHash, new_output_hash: ContentHash, reason: String },
    /// The admission of one third-party file (test-data.md §2, AC-VER-012.7): `path` is the file's path in
    /// its manifest, `content_hash` its BLAKE3, and `source_url` and `licence` equal the file's
    /// `DataProvenance::ThirdParty` entry. An external product's recorded output is admitted the same way.
    ThirdPartyAdmission { path: String, content_hash: ContentHash, source_url: String, licence: String },
}
```

### type:RubricItem

- **Owner:** VER

```rust
/// The six items of the scene rubric (golden-snapshot-subjective.md §3) and the five ART view questions
/// R1 to R5 of rendering/art-direction/constraints-metrics.md (ART "Subjective judgement").
pub enum RubricItem {
    // Scene rubric (six items, golden-snapshot-subjective.md §3)
    SilhouetteLegibility,
    PaletteAdherence,
    DitherDiscipline,
    OutlineConsistency,
    ScaleDepthReading,
    AnimationReadability,
    // ART view rubric (constraints-metrics.md; five items, one per question R1 to R5)
    DetailNature,                            // R1 detail: detailed natural ground and vegetation
    CreaturePattern,                         // R2 creatures: patterned without noise
    LayerDepth,                              // R3 layering: depth through vegetation layers
    PaletteHarmony,                          // R4 palette: muted and harmonious
    DitherDeliberate,                        // R5 dither: dithering reads as deliberate
}
```

### type:RubricScore

- **Owner:** VER

```rust
pub struct RubricScore {
    pub scene: SceneName,
    pub item: RubricItem,
    pub score: u8,                           // 1..=5
}
```

### type:ReviewDecision

- **Owner:** VER

```rust
pub enum ReviewDecision { Accept, Reject }
```

### type:DataManifest

- **Owner:** VER

```rust
/// Canonical encoding stored as `data.manifest` in a vectors, fuzz corpus, samples or review-records
/// directory (test-data.md §1.1).
pub struct DataManifest {
    pub format_version: u16,                 // 1
    pub entries: Vec<DataManifestEntry>,     // sorted by file_name in byte order; the manifest is not listed in itself
}
```

### type:DataManifestEntry

- **Owner:** VER

```rust
pub struct DataManifestEntry {
    pub file_name: String,                   // relative to the manifest's directory, forward slashes, no ".." component
    pub file_hash: ContentHash,              // BLAKE3 of the file's bytes
    pub provenance: DataProvenance,
}
```

### type:DataProvenance

- **Owner:** VER

```rust
/// Provenance of a test data file, the `provenance` field of its manifest entry (test-data.md §1.1, §2).
pub enum DataProvenance {
    /// Produced by a named command of this specification, reproducible from the commit.
    Generated { command: String },
    /// Authored by the repository's owners for this project.
    Authored { author_label: ReviewerLabel },
    /// Taken from outside the project; carries the licence text and the source URL.
    ThirdParty { source_url: String, licence: String },
}
```

## Command and interface conformance

### type:FixtureCase

- **Owner:** VER

```rust
/// One fixture case: a state, an envelope to apply to it, the outcome that must result, and
/// whether the case changes project data (undo_hash, replay-conformance.md §1.1).
pub struct FixtureCase {
    pub state: AppState,
    pub envelope: CommandEnvelope,
    pub expected: ExpectedOutcome,
    pub project_change: bool,
}
```

### type:CommandFixture

- **Owner:** VER

```rust
/// The fixtures of one command, registered by its owner in the owner's test module.
pub struct CommandFixture {
    pub command: &'static str,               // the `cmd:` name without the prefix, e.g. "layer.create"
    pub success: fn() -> FixtureCase,        // expected: ExpectedOutcome::Ok
    pub errors: &'static [(&'static str, fn() -> FixtureCase)],
}
```

### type:UndoKind

- **Owner:** VER

```rust
/// How a command's effect on the document is reversed (the `Undo` field of its definition).
pub enum UndoKind {
    Undoable,
    NotUndoable { reason: String },
}
```

### type:CommandDescriptor

- **Owner:** VER

```rust
/// One entry of the command registry walk.
pub struct CommandDescriptor {
    pub command: &'static str,
    pub errors: &'static [&'static str],
    pub undo: UndoKind,
    pub surfaces: &'static [&'static str],
    pub mcp_tool: String,                    // derived by the MCP naming rule (owned by MCP)
}
```

### type:GeneratedCheckList

- **Owner:** VER

```rust
/// The generator's record of its functions (traceability.md §1): one entry per test id, with the
/// number of generated functions that carry it.
pub struct GeneratedCheckList {
    pub generator: String,                   // "command-conformance" or "ui-mcp-tests"
    pub entries: Vec<GeneratedCheckEntry>,   // sorted by id
}

pub struct GeneratedCheckEntry {
    pub id: String,                          // TEST-VER-019, TEST-VER-020, TEST-VER-021 or a TEST-VER id of ui-mcp-tests
    pub functions: u32,
}
```

### type:RecordingSink

- **Owner:** VER

```rust
/// Test double of the UI's command output. Records every envelope the UI emits, in order.
pub struct RecordingSink {
    pub emitted: Vec<CommandEnvelope>,
}
```

### type:NullGpu

- **Owner:** VER

```rust
/// Test double of the GPU boundary: records requests and returns no outputs.
pub struct NullGpu {
    pub requests: Vec<GpuRequest>,
}
```

### type:ToolContract

- **Owner:** VER

```rust
/// Contract data for one generated MCP tool, as produced by the MCP generator and read by the tests.
pub struct ToolContract {
    pub name: String,
    pub input_schema: serde_json::Value,     // JSON Schema, draft 2020-12
    pub output_schema: Option<serde_json::Value>,
    pub samples: Vec<ToolSample>,
    pub negative_vectors: Vec<serde_json::Value>,   // at least one per required field and one per unknown field
}
```

### type:ToolSample

- **Owner:** VER

```rust
pub struct ToolSample {
    pub arguments: serde_json::Value,        // the success payload
    pub expected_command: Vec<u8>,           // canonical encoding of the Command the payload decodes to
}
```

## Performance, coverage and traceability

### type:WorkloadKind

- **Owner:** VER

```rust
pub enum WorkloadKind {
    /// Pure computation timed per invocation (PERF event benchmark).
    Cpu,
    /// A fixed camera path with `frame_count` frames (PERF frame benchmark). The output check is
    /// the per-frame preview bound against the canonical frames (performance.md §1).
    GpuFrameSequence { frame_count: u32 },
}
```

### type:PerfWorkload

- **Owner:** VER

```rust
/// A fixed, reproducible measured computation, registered in `eidovra-conformance`.
pub struct PerfWorkload {
    pub name: &'static str,                  // the PERF budget name
    pub kind: WorkloadKind,
    pub run: fn() -> ContentHash,            // one invocation; returns the hash of its output
    pub expected_output: ContentHash,
    pub canonical_frame_hashes: &'static [ContentHash],   // GpuFrameSequence only; empty for Cpu
}
```

### type:SlowFrameProfile

- **Owner:** VER

```rust
/// The per-pass durations of one of the slowest recorded frames of a GpuFrameSequence (performance.md §2.1).
pub struct SlowFrameProfile {
    pub frame_index: u32,
    pub pass_durations_ns: Vec<(String, u64)>,   // in render-graph order (REN)
}
```

### type:PerfResult

- **Owner:** VER

```rust
/// One workload's result in a report. The summary is PERF's (measurement.md §9).
pub struct PerfResult {
    pub workload: String,
    pub summary: BenchmarkSummary,           // PERF: n, median, p95, p99, mad, median_ci95
    pub output_hash: ContentHash,
    pub slow_frames: Option<Vec<SlowFrameProfile>>,   // GpuFrameSequence: exactly 6 entries
    pub reset: Option<ReviewId>,             // the accepted review that reset the output baseline (performance.md §3)
}
```

### type:PerfReport

- **Owner:** VER

```rust
pub struct PerfReport {
    pub platform: String,
    pub commit: String,                      // full commit hash of the measured tree
    pub results: Vec<PerfResult>,
}
```

### type:CoverageExclusionKind

- **Owner:** VER

```rust
pub enum CoverageExclusionKind {
    /// Code generated by `eidovra-macros` or by a `derive`. Noema-emitted Rust is not of this kind (ADR-1108).
    GeneratedCode,
    /// Code under `#[cfg(test)]` in a file that is otherwise covered.
    TestOnly,
    /// Code that cannot run because an invariant excludes it; the invariant must be defined.
    UnreachableByInvariant { invariant: String },
}
```

### type:CoverageExclusion

- **Owner:** VER

```rust
/// One entry of `coverage-exclusions.toml` at the repository root.
pub struct CoverageExclusion {
    pub krate: String,
    pub file: String,                        // path relative to the crate root
    pub lines: (u32, u32),                   // inclusive range
    pub kind: CoverageExclusionKind,
    pub justification: String,               // at least 40 characters
}
```

### type:MutationRun

- **Owner:** VER

```rust
/// The mutation outcomes of one crate (coverage-mutation.md §5).
pub struct MutationRun {
    pub krate: String,
    pub caught: u32,                         // test failure or timeout
    pub missed: u32,                         // all tests passed
    pub unviable: u32,                       // did not compile; not counted in the score
    pub equivalent: u32,                     // allowlisted as equivalent; removed from the viable set, not counted
}
```

### type:TraceabilityReport

- **Owner:** VER

```rust
pub struct TraceabilityReport {
    pub stack_tip: String,
    pub criteria: Vec<CriterionCoverage>,
    pub orphan_tests: Vec<String>,
    pub missing_tests: Vec<String>,
    pub method_mismatches: Vec<MethodMismatch>,
    pub subjective_without_human_test: Vec<String>,
    pub generated_checks: Vec<GeneratedCheckList>,
}
```

### type:CriterionCoverage

- **Owner:** VER

```rust
pub struct CriterionCoverage {
    pub criterion: String,                   // e.g. "AC-RAS-014.2"
    pub verification: String,                // the method of the criterion
    pub tests: Vec<String>,                  // test ids that verify it, sorted
}
```

### type:MethodMismatch

- **Owner:** VER

```rust
pub struct MethodMismatch {
    pub test: String,
    pub criterion: String,
    pub criterion_method: String,
    pub test_methods: Vec<String>,
}
```

### type:TestFunction

- **Owner:** VER

```rust
/// A `#[test]` function of the workspace, as the tier check reads it (tiers-ci.md §1, AC-VER-002.2).
pub struct TestFunction {
    pub path: String,                        // crate, module path and function name
    pub attributes: Vec<String>,             // the attributes written on the function, e.g. `#[test]`, `#[cfg(feature = "heavy")]`, `#[ignore]`
}
```

### type:DataFile

- **Owner:** VER

```rust
/// A file of a test data directory of test-data.md §1, other than a manifest file.
pub struct DataFile {
    pub path: String,                        // relative to the repository root, forward slashes
}
```

### type:SpecvalFixture

- **Owner:** VER

```rust
/// A negative fixture of the specification validator (validator-fixtures.md §1): a small specification tree and the
/// report that `tools/specval.py` must give for it.
pub struct SpecvalFixture {
    pub directory: String,                   // `tools/fixtures/specval/<rule>/<fixture>`
    pub rule: String,                        // the rule tag of its `expected.txt` lines, `AC-VER-023.n`
    pub expected_lines: Vec<String>,         // the lines of `expected.txt`: `<path relative to spec/>:<line>: <rule tag>`
}
```

## Helpers of the criterion blocks

The `formal` and `test` blocks of the acceptance criteria of this area (ADR-1173) share the functions below. Each is declared by its signature and is defined by the section named beside it; the function `ver.key_distance` is defined in full. A block of another area names its own helpers in its own files.

| Function | Meaning | Section |
|---|---|---|
| `ver.tests_verifying(Id)` | the ids of the `### TEST-` headings whose `Verifies` field names the criterion or invariant `Id` (an empty array for an `Id` that no test names) | traceability.md §1 |
| `ver.file_bytes(Path)` | the bytes of the file at the repository-relative `Path` | test-data.md §1 |
| `ver.manifest_file_hash(Path)` | `Some(file_hash)` of the manifest entry whose directory manifest lists `Path`, and `None()` for a path no manifest lists | test-data.md §1.1 |
| `ver.canonical_bytes(Value)` | the canonical binary encoding of `Value` | data-model/serialization.md §2 |
| `ver.validator_errors(Tree, Rule)` | the report lines of `python tools/specval.py --check` on the specification tree rooted at `Tree` (`"spec"` is the committed tree) that carry the rule tag `Rule` (`AC-VER-023.n`); each line is `<path relative to spec/>:<line>: <rule tag>` | validator-fixtures.md §1 rules 2 and 3 |
| `ver.validator_error_at(Fixture, Line)` | the report of the validator run on the fixture directory `Fixture` holds the line `Line` (a line of that fixture's `expected.txt`) | validator-fixtures.md §1 rules 2 and 3 |
| `ver.report(Platform)` | the `ConformanceReport` of the run of the corpus on `Platform` | replay-conformance.md §5 |
| `ver.manifest` | the committed `CorpusManifest` | replay-conformance.md §4 |
| `ver.err_code(Result)` | the code of an `Err(..)` outcome, without the `err:` prefix, and `None()` for a success | data-model/errors.md |
| `ver.call_tool(Tool, Arguments)` | the response of the MCP server to a call of `Tool` with `Arguments` | mcp/protocol.md |
| `ver.state_hash_before(Tool, Arguments)`, `ver.state_hash_after(Tool, Arguments)` | the `state_hash` of the application state immediately before and immediately after that call | replay-conformance.md §1.1 |
| `ver.gate_fails(Gate)` | the run of the gate `Gate` is not a pass: some test it includes is neither `Passed` nor a `Skipped` on a condition the gate names | tiers-ci.md §3 |
| `ver.key_distance(A, B)` | `|key(A) - key(B)|` of the ordered integer key of numerics.md §3, in unbounded integers; the distance of `1.0` and `-1.0` is `2 * bits(1.0)` | numerics.md §3 |

`ver.key(X)` is `bits(X)` when the sign bit of `X` is clear and `-(bits(X) & 0x7FFF_FFFF_FFFF_FFFF)` when it is set (numerics.md §3).

```noema ver.helpers
def ver.tests_verifying :: any -> array(str).
def ver.file_bytes :: str -> array(u8).
def ver.manifest_file_hash :: str -> option(content_hash).
def ver.canonical_bytes :: any -> array(u8).
def ver.validator_errors :: str -> str -> array(str).
def ver.validator_error_at :: str -> str -> bool.
def ver.report :: platform_id -> conformance_report.
def ver.manifest :: corpus_manifest.
def ver.err_code :: any -> option(str).
def ver.call_tool :: any -> any -> any.
def ver.state_hash_before :: any -> any -> content_hash.
def ver.state_hash_after :: any -> any -> content_hash.
def ver.gate_fails :: str -> bool.

def ver.key :: f64 -> int.
ver.key(X) := ( f64.bits(X) < 0x8000000000000000 -> f64.bits(X) ; 0 - (f64.bits(X) /\ 0x7FFFFFFFFFFFFFFF) ).

def ver.key_distance :: f64 -> f64 -> int.
ver.key_distance(A, B) := ( ver.key(A) >= ver.key(B) -> ver.key(A) - ver.key(B) ; ver.key(B) - ver.key(A) ).
```

## Requirements

Requirements on these types are in the files that use them: REQ-VER-003 and REQ-VER-004 in
[property-exhaustive.md](property-exhaustive.md); REQ-VER-005 in [numerics.md](numerics.md);
REQ-VER-007 and REQ-VER-008 in [replay-conformance.md](replay-conformance.md); REQ-VER-009 to REQ-VER-011
in [golden-snapshot-subjective.md](golden-snapshot-subjective.md); REQ-VER-012 in [test-data.md](test-data.md);
REQ-VER-017 in [performance.md](performance.md); REQ-VER-018 and REQ-VER-019 in
[coverage-mutation.md](coverage-mutation.md); REQ-VER-022 in [traceability.md](traceability.md).
