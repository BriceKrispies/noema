# Persistence tests

Owner: PER. One TEST entry per requirement; each entry verifies the acceptance criteria of that requirement and any listed invariant. Methods follow `spec/traceability/identifiers.md` §5. Tests run in the coordinator's stack gate; this file names what each test proves and does not set a run time.

Under ADR-0015 the core of PER is authored as Noema definitions and emitted as Rust. Its tests check the emitted code
against the acceptance criteria of this area and against agreement with Noema's reference machine on the same generated
inputs. They do not re-prove properties that Noema's kernel guarantees for the core (purity, totality, absence of hidden
state).

### TEST-PER-001 — Stored-form round trip and determinism of split

- **Verifies:** AC-PER-001.1, AC-PER-001.2
- **Method:** property test over generated project roots, documents and pixel buffers; split then join equals the input, and two splits are byte-identical

### TEST-PER-002 — Minimal new objects per edit

- **Verifies:** AC-PER-002.1
- **Method:** property test counting new object hashes after single-entity edits

### TEST-PER-003 — Envelope header gate

- **Verifies:** AC-PER-003.1
- **Method:** fuzz of object headers; unknown magic or kind refused

### TEST-PER-004 — Object name is the hash of its bytes; size refused before allocation

- **Verifies:** AC-PER-004.1, INV-PER-001
- **Method:** exhaustive test around OBJECT_BYTES_MAX and, on the record side, RECORD_PAYLOAD_MAX; an object one byte over OBJECT_BYTES_MAX fails with `err:store.object_too_large`; recomputed hash of stored envelopes

### TEST-PER-010 — Pack records canonical; single-byte corruption detected

- **Verifies:** AC-PER-010.1, AC-PER-010.2
- **Method:** writer output compared with reference encoding; every single-byte flip of a fixture refused or detected

### TEST-PER-011 — Append-only sequence

- **Verifies:** AC-PER-011.1, INV-PER-003
- **Method:** property test over append sequences; earlier bytes unchanged

### TEST-PER-012 — Deduplication by hash

- **Verifies:** AC-PER-012.1
- **Method:** property test; equal bodies stored once

### TEST-PER-013 — Crash injection during append

- **Verifies:** AC-PER-013.1
- **Method:** fuzz over crash offsets; reopen equals last committed batch

### TEST-PER-014 — Compaction preserves reachability and survives crashes

- **Verifies:** AC-PER-014.1, AC-PER-014.2, INV-PER-010
- **Method:** property test over reachable sets; crash injected during compaction leaves the old store intact

### TEST-PER-015 — Torn tail recovery, mid-file corruption refusal and open budget

- **Verifies:** AC-PER-015.1, AC-PER-015.2, AC-PER-015.3
- **Method:** fixtures truncated at every offset of the last record; corruption in a middle record refused with err:store.corrupt; perf-regression open of the 256 MiB fixture on HW-A and the object-count refusal at MAX_PACK_OBJECTS + 1

### TEST-PER-016 — Adversarial resynchronisation bounds

- **Verifies:** AC-PER-016.1
- **Method:** fuzz of resync; scan work bounded by the pack resync limits

### TEST-PER-020 — Directory and pack layouts are equivalent

- **Verifies:** AC-PER-020.1
- **Method:** round trip of generated projects through both layouts; decoded content and heads compared

### TEST-PER-021 — Layout failure injection

- **Verifies:** AC-PER-021.1
- **Method:** fuzz of writes; failed writes never report success

### TEST-PER-022 — Single-writer exclusion

- **Verifies:** AC-PER-022.1
- **Method:** integration test with two writers on one location; the second gets err:store.locked

### TEST-PER-023 — Failed writes degrade the project

- **Verifies:** AC-PER-023.1
- **Method:** fault injection at each write step; project reports degraded and no later save claims success

### TEST-PER-024 — Handover window between writers

- **Verifies:** AC-PER-024.1
- **Method:** integration test of move and open during handover; no reader observes a partial store

### TEST-PER-025 — Store results route to exactly one handler

- **Verifies:** AC-PER-025.1
- **Method:** exhaustive test over every variant of the `StorePurpose` enum (17, enumerated from the enum definition by the test, not by a fixed count) and every variant of `StoreOutput` against the routing table

### TEST-PER-026 — Adapter independence

- **Verifies:** AC-PER-026.1
- **Method:** conformance test: the same request sequence through native and browser adapters gives equal results

### TEST-PER-027 — Batch atomicity in the store

- **Verifies:** AC-PER-027.1
- **Method:** property test over batches with injected crashes; a batch is wholly committed or absent

### TEST-PER-028 — Commands during open

- **Verifies:** AC-PER-028.1
- **Method:** integration test of commands issued while project.open is in progress; commands that open or load the location return err:project.opening, every other command naming the project returns err:validate.project_not_open and never err:project.opening, and all succeed after completion; the project is a member of open_projects only after the History step

### TEST-PER-029 — Store failures are values

- **Verifies:** AC-PER-029.1
- **Method:** injected failures for every StoreRequest kind; no panic, each returns its mapped error code

### TEST-PER-030 — One revision per successful command that changes the project

- **Verifies:** AC-PER-030.1
- **Method:** property test over mixed command sequences; revision counts compared with changed-hash count; RevisionId conformance vector; two different revision objects with one `RevisionId` make the store refuse the second with `err:revision.id_collision`

### TEST-PER-031 — No-op commands are silent; registry changes move the root

- **Verifies:** AC-PER-031.1, AC-PER-031.2, AC-PER-031.3
- **Method:** property test; a command that changes nothing creates no revision and no undo entry

### TEST-PER-032 — Baseline shape

- **Verifies:** AC-PER-032.1, INV-PER-006
- **Method:** property test over project.new and document.create; baseline has no parents and kind Baseline

### TEST-PER-033 — Branch name grammar and reserved names

- **Verifies:** AC-PER-033.1, AC-PER-033.2
- **Method:** exhaustive test over the name grammar and reserved prefixes; property test of `agent.open` branch creation compared with `cmd:branch.create` and the name collision refusal

### TEST-PER-034 — Checkout isolation and per-actor bindings

- **Verifies:** AC-PER-034.1, AC-PER-034.2, AC-PER-034.3, INV-PER-004
- **Method:** property test; checkout changes only the actor's binding and the human working value; two actors bound to two branches of one document act on their own branches with no checkout

### TEST-PER-035 — Refusal and load of non-resident branches

- **Verifies:** AC-PER-035.1, INV-PER-005
- **Method:** integration test; a non-resident branch refuses with err:branch.not_resident, and branch.load then succeeds

### TEST-PER-036 — Fast-forward decision table

- **Verifies:** AC-PER-036.1
- **Method:** property test over generated histories; success exactly when the three conditions hold

### TEST-PER-040 — Undo entries per command class

- **Verifies:** AC-PER-040.1
- **Method:** property test over command sequences covering all classes of history-undo.md §2

### TEST-PER-041 — Exact undo and redo restore

- **Verifies:** AC-PER-041.1, AC-PER-041.2, INV-PER-007
- **Method:** property test over edit sequences; every intermediate document hash reproduced

### TEST-PER-042 — Redo discard and parking

- **Verifies:** AC-PER-042.1
- **Method:** property test; linear mode clears redo, non-linear parks a history/<n> branch

### TEST-PER-043 — Undo limit

- **Verifies:** AC-PER-043.1
- **Method:** property test over limits 1 to 200; retained entries are the newest

### TEST-PER-044 — Revert restores exactly or refuses

- **Verifies:** AC-PER-044.1, AC-PER-044.2
- **Method:** property test over generated histories; success exactly when the revert conditions hold; head unchanged on refusal; integration test of a human revert of an agent revision by branch name, compared with the revert after checkout

### TEST-PER-045 — Reopened history equals history before close

- **Verifies:** AC-PER-045.1, AC-PER-045.2, AC-PER-045.3
- **Method:** round trip of generated histories with limits 1 to 150; undo entries compared before close and after reopen, with histories saturated at the limit and histories that fast-forward (entries newer than the newest Promote entry compared, none at or below it present); perf-regression open of the two-document, 100-revision fixture with a recording lookup for the object count

### TEST-PER-046 — Undo never changes the registry or lowers counters

- **Verifies:** AC-PER-046.1, INV-PER-011
- **Method:** property test mixing Edit, Registry and Promote commands with undo and redo

### TEST-PER-050 — Project creation limit and identity

- **Verifies:** AC-PER-050.1
- **Method:** unit test of creations up to and past MAX_PROJECTS_PER_STATE

### TEST-PER-051 — Read-only open refuses writes

- **Verifies:** AC-PER-051.1
- **Method:** integration test; every write command returns err:store.read_only with no store effect

### TEST-PER-052 — Save makes saved heads match working heads

- **Verifies:** AC-PER-052.1
- **Method:** property test over edit and save sequences; dirty flags compared with the model; injected sync failure leaves saved heads unchanged

### TEST-PER-053 — Save-as writes a reopenable store

- **Verifies:** AC-PER-053.1
- **Method:** round trip to each layout, including a degraded project's pending batch

### TEST-PER-054 — Export leaves the binding unchanged

- **Verifies:** AC-PER-054.1
- **Method:** round trip; binding and heads byte-identical before and after

### TEST-PER-055 — Import creates a new project

- **Verifies:** AC-PER-055.1
- **Method:** round trip of generated sources under the id map

### TEST-PER-056 — Close gate, sync before close and crash during close

- **Verifies:** AC-PER-056.1, AC-PER-056.2
- **Method:** property test over random dirty flags; Sync effect precedes Close; fuzz of kill points between the Sync output and the Close output, and after Close, reopened state compared with the last committed batch

### TEST-PER-057 — Compaction keeps every reachable object

- **Verifies:** AC-PER-057.1
- **Method:** property test; object set after compaction equals the independently computed reachable set

### TEST-PER-058 — Discard recovery restores saved heads

- **Verifies:** AC-PER-058.1
- **Method:** property test over recovered projects; heads equal save heads or creation revisions; no revision created

### TEST-PER-059 — Document lifecycle and open limit

- **Verifies:** AC-PER-059.1, AC-PER-059.2, AC-PER-059.3
- **Method:** property test reaching 64 open documents; the 65th refused and the list unchanged; for AC-PER-059.2, generated sessions of activate, open, create, close and revert commands with `active_document` and the dirty flag compared after each step; for AC-PER-059.3, descriptions of 4,096 bytes (accepted) and 4,097 bytes (refused) through `document.create` and `document.set_description`

### TEST-PER-060 — Deletion refused by referrers

- **Verifies:** AC-PER-060.1, AC-PER-060.2
- **Method:** property test over projects with cross-document references; referrers computed by the Referrers round; for AC-PER-060.2, generated multi-document projects with R17 and R21 holders, the stored `outgoing` sets compared with the derived sets, and a one-id alteration of a stored set checked for `err:store.corrupt` on open

### TEST-PER-061 — Checkpoint uniqueness and stability

- **Verifies:** AC-PER-061.1
- **Method:** property test over checkpoint, delete and commit sequences

### TEST-PER-062 — Clean merge produces one merge revision

- **Verifies:** AC-PER-062.1, INV-PER-008
- **Method:** property test over branch pairs without conflicts; two parents in order; one new revision

### TEST-PER-063 — Conflicts are never resolved silently

- **Verifies:** AC-PER-063.1
- **Method:** property test over branch pairs with conflicts; conflict list equals diff-merge.md §3; heads unchanged

### TEST-PER-070 — Autosave cadence and saved heads

- **Verifies:** AC-PER-070.1, AC-PER-070.2
- **Method:** replay on a fake clock across generated sessions and intervals

### TEST-PER-071 — Read-only projects are never written by autosave

- **Verifies:** AC-PER-071.1
- **Method:** unit test over generated read-only sessions; no store effect

### TEST-PER-072 — Recovery selection

- **Verifies:** AC-PER-072.1
- **Method:** property test over stores with random save, autosave and edit batches; opened heads equal the last committed batch

### TEST-PER-073 — Crash loss bounded by the last committed batch

- **Verifies:** AC-PER-073.1
- **Method:** crash injection at generated offsets; reopened state equals the last committed batch

### TEST-PER-080 — Diff completeness

- **Verifies:** AC-PER-080.1
- **Method:** property test; applying diff items to the from state yields the to hash

### TEST-PER-081 — Merge determinism

- **Verifies:** AC-PER-081.1
- **Method:** property test; swapped loading order gives identical results

### TEST-PER-082 — Conflict set and unique order values

- **Verifies:** AC-PER-082.1, AC-PER-082.2
- **Method:** property test against an independent reference implementation of the §3 table; order values form a permutation

### TEST-PER-083 — Merged values have provenance

- **Verifies:** AC-PER-083.1
- **Method:** property test over clean merges; each merged leaf compared with the selected input leaf

### TEST-PER-084 — Criss-cross refusal

- **Verifies:** AC-PER-084.1
- **Method:** integration test over generated criss-cross histories; err:branch.merge_ambiguous_base with no head change

### TEST-PER-090 — Recorded references equal body references

- **Verifies:** AC-PER-090.1, INV-PER-002
- **Method:** property test over objects of every kind; refs compared with an independent extraction

### TEST-PER-091 — Compaction keeps exactly the reachable set

- **Verifies:** AC-PER-091.1
- **Method:** property test over generated histories; object set equals the reachable set and every object decodes

### TEST-PER-092 — Compaction preserves root content

- **Verifies:** AC-PER-092.1
- **Method:** round trip; decoded root content and heads equal before and after

### TEST-PER-093 — Derived artifacts are transparent and verified on read

- **Verifies:** AC-PER-093.1, AC-PER-093.2, INV-PER-009
- **Method:** property test removing all kind 19 objects; heads and decoded documents compared before and after; fuzz of single-byte flips in stored outputs under unchanged keys

### TEST-PER-094 — Version gate

- **Verifies:** AC-PER-094.1
- **Method:** exhaustive test over version numbers 0 to 65,535

### TEST-PER-095 — Migration fixtures are pure

- **Verifies:** AC-PER-095.1, AC-PER-095.2
- **Method:** integration test over each registered migration and its fixtures; a test-only synthetic migration exercises the map; a field the migration cannot represent makes the store refuse with `err:store.migration_failed` and leaves the store unchanged

### TEST-PER-096 — Whole-history replay

- **Verifies:** AC-PER-096.1, AC-PER-096.2
- **Method:** replay of generated histories; every revision's root compared with the replayed root; for AC-PER-096.2, the replay input holds no grant and the replay session of replay-determinism.md §3.1 is built from the revision alone; a stored command that does not decode yields `err:revision.replay_decode`, and a root that differs from the replayed root yields `err:revision.replay_mismatch`

### TEST-PER-097 — Replay is a pure function of stored fields

- **Verifies:** AC-PER-097.1
- **Method:** replay on two runs with different thread counts and a changed clock

### TEST-PER-098 — Command size bound

- **Verifies:** AC-PER-098.1
- **Method:** property test around the 16 MiB bound

### TEST-PER-099 — Import id mapping and dangling references

- **Verifies:** AC-PER-099.1, AC-PER-099.2, AC-PER-099.3, AC-PER-099.4
- **Method:** round trip over generated sources, with and without dangling references and with overrides of linked anchors; for `KeepIds`, the hash equality of the copy and the replay of every imported revision (AC-PER-099.3); for `Copy`, a recording of the store requests checked against AC-PER-099.4

### TEST-PER-100 — Crash atomicity of a revision batch

- **Verifies:** AC-PER-100.1
- **Method:** crash injection at sampled byte offsets of each command's batch; reopen finds the revision complete or absent

### TEST-PER-101 — Transaction unit of undo

- **Verifies:** AC-PER-101.1
- **Method:** property test over generated transactions with a fraction of failing sub-commands

### TEST-PER-102 — Multi-document transaction moves every changed branch

- **Verifies:** AC-PER-102.1
- **Method:** property test over transactions across 1 to 8 open documents of one project; a transaction that names documents of two projects is refused with `err:project.cross_project` (details `projects`) and changes nothing

### TEST-PER-103 — Import source size gate

- **Verifies:** AC-PER-103.1
- **Method:** unit test with sizes around the native and wasm limits

### TEST-PER-107 — Written bytes per stroke

- **Verifies:** AC-PER-107.1
- **Method:** property test; bytes written per stroke bounded by the changed objects

### TEST-PER-108 — Pre-state equality

- **Verifies:** AC-PER-108.1
- **Method:** property test; pre_root equals the working state's root before each command

### TEST-PER-109 — Refusal and retry for unloaded history

- **Verifies:** AC-PER-109.1
- **Method:** integration test; history_not_loaded refusal, then the Load or LoadHistory rounds, then success

### TEST-PER-110 — Render comparison exact and deterministic

- **Verifies:** AC-PER-110.1, AC-PER-110.2, AC-PER-110.3
- **Method:** golden-image test of regional counts; byte-identical RenderDiff on native and wasm32; error codes with no job started

### TEST-PER-111 — Checkpoint names survive reopen

- **Verifies:** AC-PER-111.1
- **Method:** round trip of checkpoint and delete sequences with a reopen after each step

### TEST-PER-112 — Cache bound and fixed eviction order

- **Verifies:** AC-PER-112.1
- **Method:** property test over random insertion sequences; cache size bounded and eviction by record sequence

### TEST-PER-113 — Replay across migration

- **Verifies:** AC-PER-113.1
- **Method:** replay through the migration map of histories migrated by the synthetic migration

### TEST-PER-114 — Replay reads only named objects

- **Verifies:** AC-PER-114.1
- **Method:** unit test with a recording lookup; every lookup is named by pre_root, inputs, or reachable from them; import baselines excluded (ADR-0868)

### TEST-PER-115 — Authored ids are not reissued after reopen

- **Verifies:** AC-PER-115.1
- **Method:** round trip of id-allocating command sequences with saves, closes, crash offsets and reopens; every allocated id unique across the sequence

### TEST-PER-116 — Library scope and carrier revisions

- **Verifies:** AC-PER-118.1, AC-PER-118.2
- **Method:** property test over sessions with agent and human actors; library commands refused for agents in execute and dry-run, accepted human commands move only the project branch, and carrier commands move only the actor's document branch

### TEST-PER-117 — Recovery list after a crash

- **Verifies:** AC-PER-120.1, AC-PER-120.2
- **Method:** crash-injection property test over generated stores; probe listing, dirty counts, last autosave time, recover result hash, and byte equality of probed stores

### TEST-PER-118 — Closed document retention

- **Verifies:** AC-PER-121.1
- **Method:** property test over close, reopen, tick and project-close sequences; the serial sets of records and retained cursors are compared after every step

### TEST-PER-119 — Pinned objects

- **Verifies:** AC-PER-122.1
- **Method:** property test over pin and driver add and remove sequences with compaction; presence of pinned objects and of `pins` entries is compared with the documents that name them

### TEST-PER-120 — Autosave interval equals the preference

- **Verifies:** AC-PER-123.1
- **Method:** unit test over every preference value 5 to 3600 and the four boundary values of `autosave.configure`

### TEST-PER-121 — Folder write verifies every file

- **Verifies:** AC-PER-116.1
- **Method:** fuzz test over 2,000 generated folder writes with an injected failure at every file position and both `overwrite` values; the destination bytes are compared with the pre-write snapshot, `err:store.write_partial` is checked to name every remaining entry, an existing folder with `overwrite` false is refused with `err:store.target_exists` before any write, and a success result is checked against a read-back SHA-256 of every file

### TEST-PER-122 — Audit append crash prefix

- **Verifies:** AC-PER-117.1
- **Method:** fuzz test over 10,000 generated audit sequences with a crash injected at every byte offset of the audit file; after reopen the file is checked for a prefix of the appended records with consistent `prev_hash` links that contains every append that returned `AuditAppended`

### TEST-PER-123 — Library commands are undoable project edits for any authorized actor

- **Verifies:** AC-PER-118.1
- **Method:** property test over 5,000 generated sessions with an agent actor bound to a document branch; every library command envelope, in execute and dry-run modes, is accepted when the actor holds the library grant at project scope and returns `err:permission.denied` when it does not (2,500 sessions each), with the `ContentHash` of `ProjectState` unchanged on refusal, and every accepted library command moves only the `project` branch head, is undoable, and is restored by one `history.undo` with a null document

### TEST-PER-124 — Browser handle expiry

- **Verifies:** AC-PER-119.1
- **Method:** property test over 1,000 generated pick sequences with handle releases and adapter restarts, driving `cmd:project.open` and `cmd:project.import` with a `BrowserHandle` source; a held token binds exactly one project, and an unheld token yields `evt:project.open_failed` with `err:platform.file_handle_expired` and leaves `open_projects` unchanged

### TEST-PER-130 — Owner and project resolution

- **Verifies:** AC-PER-130.1, AC-PER-130.2, AC-PER-130.3, AC-PER-130.4
- **Method:** property test over generated project states with entities of every kind; `owner_of`, `project_of` and `project_of_library` compared with an independent full walk of the documents, a recording comparator counting the key comparisons of a lookup in an `OwnerIndexSet` across 4 projects of a 100,000-entity state, sets built with no previous set, a current previous set and an unrelated previous set compared for the same result, and agent envelopes naming unresolved identifiers compared with those naming out-of-scope identifiers for the same refusal body

### TEST-PER-131 — Canonical encoding of store requests and outputs

- **Verifies:** AC-PER-131.1
- **Method:** round trip over generated requests and outputs of every variant with a golden byte vector per variant fixing the variant index, and a mutation test that checks each refusal of the decoder

### TEST-PER-132 — User-authored annotations of PER types

- **Verifies:** AC-PER-132.1
- **Method:** static-analysis test over the generated `traceability/registry.json`; the `user_authored` lists of `MigrationError`, `Revision`, `CheckpointBody`, `CheckpointName`, `BranchName`, `RevisionCommand` and `BranchCommand` are compared with the seven expected entries, and every `String` field of a PER `type:` whose doc comment or name says it carries file text is checked for the attribute; removing the attribute from any one field makes the test fail
