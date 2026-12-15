# Revisions, branches, heads and checkout

Owner: PER. Contract basis: contracts §3 (state layers), §15 (revisions are immutable snapshot roots with parents,
history is a DAG, branches are named refs), §9.2 (`Revision`, `RevisionId`, `Branch`, `BranchId`); ARCH
`state-model.md` §2 (`OpenDocument`), `transition.md` §3 and §4.3 (precondition and undo grouping), `commands.md`
(`Precondition::DocumentHead`); ADR-0852 (revision model, amended by ADR-0861), ADR-0861 (identity and head
references), ADR-0863 (historic loads), ADR-0864 (per-document heads and the registry branch); ADR-0853 (undo, in
`history-undo.md`).

## 1. Model in one paragraph

A **revision** is an immutable record of one successful top-level command that changed a project. It names the complete
`ProjectRoot` of the working state after the command (`root`) and of the state before it (`pre_root`), the branches whose
heads it became (`moved`), and its DAG parents. A **branch** is a named ref to one revision (its **head**) that belongs to
one document, or to the reserved `project` branch that records the project registry. Each open document has one
**checked-out** branch for the session's human actor; every actor binds its own branch per document (§6, ADR-0867). The
head of each branch names the revision that produced its document value. Undo and redo move document branch heads
(`history-undo.md`). Checkout swaps working and resident values in the session (§6).

## 2. Revision

### type:RevisionId — Identifier of a revision

- **Owner:** PER

```rust
/// `Id<Revision>` with prefix `rev` (DATA prefixes). Derived from the revision object's hash (ADR-0861).
pub type RevisionId = Id<Revision>;

pub fn revision_id_of(object_hash: ContentHash) -> RevisionId {
    let mut first16 = [0u8; 16];
    first16.copy_from_slice(&object_hash.0[0..16]);           // ContentHash(pub [u8; 32]); fixed prefix
    let raw = (u128::from_le_bytes(first16) & DERIVED_PAYLOAD_MASK) | DERIVED_FLAG;
    RevisionId::from_bytes(raw.to_be_bytes())                   // DATA Id::from_bytes (big-endian raw)
}
```

The construction is the ADR-0207 finalisation (low 127 bits of the first 16 bytes read little-endian, bit 127 set)
applied to the revision object hash. This is the one construction of contracts §6.1 that keys on an object hash rather than a
`DerivationKey`, admitted for revisions by ADR-0876. Two revision objects with different hashes share an id only when their first 127
bits agree; a store that finds two different revision objects with one id refuses the second with
`err:revision.id_collision`. Conformance: for every revision in a fixture store, the stored id equals `revision_id_of` of
its object hash (TEST-PER-030).

### type:RevisionRef — A revision id together with the hash of its object

- **Owner:** PER

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RevisionRef {
    pub id: RevisionId,
    pub object: ContentHash,      // hash of the `Revision` object envelope (kind 16); the key of every store read
}
```

Every head, saved head, parent, input, undo entry and checkpoint head is a `RevisionRef`. The `object` field is what the
store reads; the `id` field is what the user and the commands name.

### type:Revision — One immutable history record

- **Owner:** PER

```rust
pub struct Revision {
    pub project: Id<Project>,
    pub kind: RevisionKind,
    pub pre_root: ContentHash,                  // ProjectRoot object of the working state before the command (§3.1)
    pub root: ContentHash,                      // ProjectRoot object of the working state after the command
    pub moved: Vec<BranchMove>,                 // branches whose head becomes this revision; sorted by branch id; never empty
    pub parents: Vec<RevisionRef>,              // previous heads of the moved branches, in `moved` order; Merge adds the source head
    pub inputs: Vec<RevisionRef>,               // revisions whose objects replay reads (ADR-0868: Merge: target head, source head, base; Revert: branch head, chosen revision)
    pub changes: Vec<EntityChange>,             // document entities whose object hash changed; sorted; at most MAX_REVISION_CHANGES
    pub command: CommandRecord,                 // canonical bytes of the top-level command (§2.2)
    pub actor: ActorId,                         // ARCH type
    pub replica: ReplicaId,                     // DATA type
    pub issued_at: Timestamp,                   // DATA type; metadata; replayed as is
    pub label: String,                          // command label, 1..=LABEL_MAX_BYTES bytes, NFC
    #[user_authored]
    pub message: String,                        // optional text, at most REVISION_MESSAGE_MAX_BYTES bytes
    pub affected: Option<AffectedRefs>,         // ASE type; names what the command changed for undo navigation
    pub undoable: bool,                         // false for baselines, registry revisions and kinds that create no undo entry; true for a ProjectEdit
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RevisionKind {
    Edit,           // one command (`history-undo.md` §2 gives the classes); a `ProjectEdit` is an `Edit` on the `project` branch
    Transaction,    // one `txn.apply`
    Baseline,       // creation of a project or a document
    Registry,       // a change of the project registry: scope, branch definitions, document list (`history-undo.md` §2); not a project-scope table edit
    Merge,          // `branch.merge` (`diff-merge.md` §5)
    Revert,         // `revision.revert` (`history-undo.md` §5)
    Undo,           // `live.undo` and `live.redo` on a shared branch (collaboration/live-undo.md §4, ADR-1603)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct BranchMove {
    pub branch: Id<Branch>,
    pub previous: Option<RevisionRef>,          // head before the move; None when the branch is created by this revision
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum EntityKey { ProjectScope, Document(Id<Document>) }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EntityChange {
    pub key: EntityKey,
    pub before: Option<ContentHash>,            // object hash before; None when absent
    pub after: Option<ContentHash>,             // object hash after; None when removed
}

pub const MAX_REVISION_CHANGES: u32 = 1 + 1024;   // one scope plus MAX_DOCUMENTS_PER_PROJECT (DATA limits)
pub const LABEL_MAX_BYTES: u32 = 64;
pub const REVISION_MESSAGE_MAX_BYTES: u32 = 256;
```

`changes` lists the scope and document entities whose object hash changed. The registry (branch definitions, id
counters, the document list) is part of the root and is compared through the roots. `ProjectScope` changes are the
`Project` object hashes (`object-model.md` §3, S2).

### 2.1 Stored form

A `Revision` is stored as a `Revision` object (kind 16, `object-model.md` §2) whose body is the canonical encoding of
the struct above. Its `RevisionRef::object` is `hash_object(object_bytes)` and its `RevisionId` is `revision_id_of` of that
hash.

### 2.2 CommandRecord

```rust
pub struct CommandRecord {
    pub bytes: Vec<u8>,       // canonical encoding of the top-level `Command` as submitted (DATA serialization §2)
}
```

The record holds the command, not the envelope. The envelope fields that matter for replay are in `Revision`
(`actor`, `replica`, `issued_at`). `command.bytes(C)` is the derived encoder of type `Command` (serialization.md §2, derived), so
the bytes of a revision are the canonical encoding of the command of its envelope, `command(Env)`. `bytes.len()` is at most `REVISION_COMMAND_MAX_BYTES` (16 MiB), the stored bound of a record that may hold several
commands. A single command is also at most 4 MiB (`commands.md` §5, rulings R2.11). A command whose encoding exceeds the
bound is refused before it runs, with `err:revision.command_too_large` (ADR-0855). [checks: PC-C4-48, AC-PER-703.1, AC-PER-703.2]

The name binds the derived encoder (ADR-1172 E1); it writes no encoder of its own. The derived `canon.encode.Command` is the
dispatcher: the varint of the namespace variant, then the derived encoder of that namespace's payload enum (serialization.md §2.5).

```noema command.bytes
def command.bytes :: command -> array(u8).
command.bytes(C) := canon.encode.Command(C).
```

### 2.3 Revision encoding and ids as definitions (WG-6781)

The `Revision` object (kind 16) body is the canonical encoding of the struct above (§2.1): the fields in declaration order, under the rows of `data-model/serialization.md` §2 (`canon.*` of its §2.4 and §2.3). `RevisionRef::object` is `hash_object` of the envelope of that body (`data-model/serialization.md` §4.2; `object-model.md` §4), and `RevisionId` is the construction of §2 above, read from the bytes of that hash: the first eight bytes little-endian give `Lo`, and the next eight little-endian give `Hi`, masked to 63 bits with bit 63 set (`raw = (payload) | DERIVED_FLAG`, bit 127). `Option<AffectedRefs>` is the `Option` row with the `AffectedRefs` struct of `editor/pixel-editor/parity/part-d-session.md` (the tuple `(Id<Layer>, u32)` is its two members in order). `CommandRecord` is its one `bytes` field under the `Vec<u8>` row. Field names are those of the struct; `EntityKey::ProjectScope` is the variant index 0 and `EntityKey::Document` the variant index 1 with its id.

```noema revision.encoding
def revision.id_of :: content_hash -> id(revision).
revision.id_of(H) :=
    case(H, [ ContentHash(B) =>
        Id(((canon.le_int(array.tabulate(8, K, array.at(B, 8 + K))) rem 9223372036854775808) + 9223372036854775808),
           canon.le_int(array.tabulate(8, K, array.at(B, K)))) ]).

def revision.object_hash :: revision -> content_hash.
revision.object_hash(Rev) := hash_object(object.bytes(16, revision.bytes(Rev))).

def revision.kind_bytes :: revision_kind -> array(u8).
revision.kind_bytes(K) :=
    case(K, [ Edit() => [0], Transaction() => [1], Baseline() => [2], Registry() => [3], Merge() => [4], Revert() => [5], Undo() => [6] ]).

def revision.ref_bytes :: revision_ref -> array(u8).
revision.ref_bytes(R) := canon.join([ canon.id(id(R)), canon.hash(object(R)) ]).

def revision.opt_ref_bytes :: option(revision_ref) -> array(u8).
revision.opt_ref_bytes(O) := case(O, [ None() => [0], Some(R) => array.concat([1], revision.ref_bytes(R)) ]).

def revision.move_bytes :: branch_move -> array(u8).
revision.move_bytes(M) := canon.join([ canon.id(branch(M)), revision.opt_ref_bytes(previous(M)) ]).

def revision.entity_key_bytes :: entity_key -> array(u8).
revision.entity_key_bytes(K) :=
    case(K, [ ProjectScope() => [0], Document(D) => array.concat([1], canon.id(D)) ]).

def revision.change_bytes :: entity_change -> array(u8).
revision.change_bytes(C) :=
    canon.join([ revision.entity_key_bytes(key(C)), canon.opt_hash(before(C)), canon.opt_hash(after(C)) ]).

def command_record.bytes :: command_record -> array(u8).
command_record.bytes(C) := case(C, [ CommandRecord(B) => canon.bytes(B) ]).

def revision.opt_affected_bytes :: option(affected_refs) -> array(u8).
revision.opt_affected_bytes(O) := case(O, [ None() => [0], Some(A) => array.concat([1], affected_refs.bytes(A)) ]).

def revision.bytes :: revision -> array(u8).
revision.bytes(R) :=
    canon.join([ canon.id(project(R)),
                 revision.kind_bytes(kind(R)),
                 canon.hash(pre_root(R)),
                 canon.hash(root(R)),
                 canon.list(array.map(revision.move_bytes, moved(R))),
                 canon.list(array.map(revision.ref_bytes, parents(R))),
                 canon.list(array.map(revision.ref_bytes, inputs(R))),
                 canon.list(array.map(revision.change_bytes, changes(R))),
                 command_record.bytes(command(R)),
                 canon.actor(actor(R)),
                 canon.replica(replica(R)),
                 canon.timestamp(issued_at(R)),
                 canon.str(label(R)),
                 canon.str(message(R)),
                 revision.opt_affected_bytes(affected(R)),
                 canon.bool(undoable(R)) ]).
```

## 3. Creating a revision

After a top-level command succeeds and changes the working state, `transition` calls `record_revision` (pure). The steps:

1. Compute `root`: the `ProjectRoot` of the working state after the command. If its hash equals the hash of the state
   before, stop: no revision (REQ-PER-031).
2. Compute `changes` by comparing the object hashes of the scope and of each document, and the hash of the registry (`type:ProjectRegistry`,
   below) before and after. Sort them. A change of the registry is recorded under the `ProjectScope` key of `changes`, with the registry
   hash as `before` and `after` (`revision.registry_hash`, ADR-1171, decision D7); no `EntityKey` variant names the registry (ADR-1171, decision D4).
3. Compute `moved`:
   - each document whose entry changed moves the branch bound to the command's actor for that document (§6)
     (`previous` = that branch's head);
   - if the registry changed, the `project` branch moves. The registry is every field of `ProjectRoot` other than the document entries:
     scope, document list, branch definitions, `id_counters` and `pins` (ADR-0866 clause 3, ADR-0875). A pin, a counter change or a
     branch change therefore always has a `moved` list that names the `project` branch and is never empty;
   - a command that creates a document also creates its `main` branch (`previous = None`), which moves to this revision.
   `moved` is sorted by branch id. A command that changes no document entry and no registry creates no revision
   (step 1).
4. Compute `parents`: the `previous` head of each moved branch, in `moved` order; a `Merge` appends its source head.
5. Compute `pre_root`: the `ProjectRoot` of the working state before the command. The object is written in the batch
   when the store does not already hold it (content addressing makes an unchanged pre-state free).
6. Create the `Revision` with the kind from the command (`Transaction` for `txn.apply`, `Baseline` for `project.new` and
   `document.create`, `Registry` for commands whose class is `Registry`, `Merge`, `Revert`, otherwise `Edit`) and
   `undoable` as `history-undo.md` §2 gives for the class.
7. Set each moved branch's head to the new revision (`RefUpdate` reason `Commit`, `expected_old` = previous id). When
   `undoable`, push an undo entry (`history-undo.md` §3).
8. Emit `Effect::Store(Append)` with the new objects (the ones not already in the store by hash: changed `Document`
   objects (which embed their assets, ADR-0211), changed `Sprite`, `CelBuffer` and `PixelTile` objects (ADR-0872), the new
   `ProjectRoot` values, `pre_root` when new, the `Project` object
   when the scope changed, and the `Revision` object), then the `RefUpdate` records, in that order. The adapter closes
   the batch with its `Commit`. The batch is atomic (REQ-PER-027). After the batch, the transition appends one history entry for each document in `changes`, in `changes` order (ADR-1171, decision D1); no table row lists that entry as an effect. When `changes` holds the `ProjectScope` key, the transition also appends one history entry for the Project (ADR-1171, decision D5).
[checks: AC-PER-703.3, AC-PER-030.3, AC-PER-031.4, AC-PER-030.2, AC-PER-703.4, AC-PER-703.5, AC-PER-705.1, AC-PER-705.2, AC-PER-705.3, AC-PER-031.1]

### type:ProjectRegistry — The registry fields of a project root, as hashed under `ProjectScope`

- **Owner:** PER

```rust
/// The three fields of `ProjectRoot` (object-model.md §3) that make up the registry. A view for hashing: it is not stored.
pub struct ProjectRegistry {
    pub branches: OrdMap<Id<Branch>, BranchDef>,   // ProjectRoot::branches (§4)
    pub id_counters: OrdMap<ReplicaId, u64>,       // ProjectRoot::id_counters
    pub pins: OrdSet<ObjectRef<BakedChannels>>,    // ProjectRoot::pins
}
```

The hash of a registry is the hash of its canonical encoding, which is the derived encoder `canon.encode.project_registry` (ADR-1171, decision D7). Step 2 of §3 records it.

```noema revision.registry
def project_registry.of :: project_root -> project_registry.
project_registry.of(Root) := ProjectRegistry(branches(Root), id_counters(Root), pins(Root)).

def revision.registry_hash :: project_root -> content_hash.
revision.registry_hash(Root) := hash_object(canon.encode.ProjectRegistry(project_registry.of(Root))).
```

### REQ-PER-030 — One revision per successful top-level command that changes the project

- **Statement:** A successful top-level command (or `txn.apply`) that changes the working state creates exactly one revision, whose `moved` list names every branch whose head it becomes; a command that fails creates none, and a command with no change creates none.
- **Priority:** must

#### AC-PER-030.1 — Revision count

- **Criterion:** For 10,000 generated command sequences mixing successful, failing, no-op and transaction commands, the number of new revisions equals the number of successful commands whose `ProjectRoot` hash changed, counting a transaction once, in 100% of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, mixed_command_sequence,
        holds(new_revision_count(Q) == successful_changing_command_count(Q))).
evidence := sampled(gen.MixedCommandSequence, 10000).
```

#### AC-PER-030.2 — `moved` is sorted; no-change commands create no revision

- **Criterion:** For every revision, the `moved` list is sorted by branch id, and a command that changes no document entry and no registry creates no revision. Fails when a `moved` list is not sorted by branch id, or such a command adds a revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, revision, holds(sorted_by_branch_id(moved(R))))
        & all(C, command, (holds(no_document_or_registry_change(C)) => holds(revision_count(after(C)) == revision_count(before(C))))).
evidence := [universal, universal].
```

#### AC-PER-030.3 — The bound branch moves, with its previous head

- **Criterion:** A command that changes the entry of a document moves the branch bound to the command's actor for that document, and the `previous` of that move is the head of that branch before the command. Fails when another branch moves, or the `previous` value differs from the head before the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_with_known_bound_branch_head")].
do := [command_changing_document_by_actor()].
expect := [moved_branch == binding_of(actor, document), moved_previous == head_before_command].
```

### REQ-PER-031 — No-op commands create no revision

- **Statement:** A command whose result has the same `ProjectRoot` hash as its input returns `Ok` and creates no revision, no store record and no undo entry.
- **Priority:** must

#### AC-PER-031.1 — No-op silence

- **Criterion:** For 10,000 generated no-op commands (setting a value to its current value), the store effects list is empty and the revision count is unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, noop_command,
        holds(store_effects(cmd(C)) == array.empty()
            and revision_count(after(C)) == revision_count(before(C)))).
evidence := sampled(gen.NoopCommand, 10000).
```

#### AC-PER-031.2 — Every registry or content change moves the root

- **Criterion:** For 10,000 generated command sequences that include branch create and delete, document create and delete, scope edits, id allocations and content edits, every step that changes the project state (the registry projection of §4 and the document values of the view) changes the `ProjectRoot` hash, and every step that changes only session data (heads, bindings, undo cursors, residency) leaves the `ProjectRoot` hash of the view unchanged, in 100% of steps (ADR-0866).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, registry_and_content_sequence,
        all(St, sequence_step,
            holds(array.any(steps(Q), Same(St)))
            => ((holds(project_state_changed(St)) => holds(project_root_hash(after(St)) \== project_root_hash(before(St))))
                & (holds(only_session_data_changed(St)) => holds(project_root_hash(after(St)) == project_root_hash(before(St))))))).
evidence := sampled(gen.RegistryAndContentSequence, 10000).
```

#### AC-PER-031.4 — Pin, counter and branch changes name the project branch

- **Criterion:** For every command that changes a pin, an id counter or a branch definition, the `moved` list of its revision names the `project` branch, so the list is never empty. Fails when such a revision's `moved` list does not name the `project` branch.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pin_counter_or_branch_change_command,
        holds(array.any(moved(revision_of(C)), M => branch(M) == project_branch()))).
evidence := universal.
```

### REQ-PER-108 — Every revision replays from its own pre-state

- **Statement:** The `pre_root` of every revision is the `ProjectRoot` of the working state at the time of the command, so the revision's replay needs only its `pre_root`, its command and its `inputs`, whatever undo, redo, checkout or fast-forward did between revisions.
- **Priority:** must

#### AC-PER-108.1 — Pre-state equality

- **Criterion:** For 5,000 generated histories that interleave undo, redo, checkout, fast-forward and edits, the `pre_root` of each revision equals the hash of the `ProjectRoot` of the working state immediately before its command, in 100% of revisions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, interleaved_history,
        all(R, revision,
            holds(array.any(revisions_of(H), Same(R)))
            => holds(pre_root_hash(R) == project_root_hash(working_state_before_command(H, R))))).
evidence := sampled(gen.InterleavedHistory, 5000).
```

#### AC-PER-031.3 — A pin moves the project branch

- **Criterion:** For 2,000 generated projects, each successful `cmd:sim.pin_baked` records one `Registry` revision whose `moved` list is exactly the `project` branch, with `undoable = false`, and whose `root` differs from `pre_root` only in `pins`; in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pin_project,
        holds(cmd:sim.pin_baked(P) == Ok())
        => holds(revision_kind(pin_revision(P)) == Registry()
            and moved(pin_revision(P)) == [project_branch()]
            and revision_undoable(pin_revision(P)) == false
            and differs_only_in_pins(root(pin_revision(P)), pre_root(pin_revision(P))))).
evidence := sampled(gen.PinProject, 2000).
```

## 4. Branches

### type:BranchId — Identifier of a branch

- **Owner:** PER

```rust
/// `Id<Branch>`: authored, allocated by `alloc_authored` (DATA REQ-DATA-004), prefix `brn` (DATA prefixes).
pub type BranchId = Id<Branch>;
```

### type:BranchName — Name of a branch within its document

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct BranchName(#[user_authored] String);
impl BranchName { pub fn new(s: &str) -> Result<Self, BranchNameError>; pub fn reserved(s: &str) -> Result<Self, BranchNameError>; pub fn as_str(&self) -> &str; }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BranchNameError { Empty, TooLong, Grammar, Reserved, DoubleSlash, TrailingSlash, DotDot }
```

Grammar (REQ-PER-033): 1 to 128 UTF-8 bytes; the first character is `[a-z0-9]`; the rest are `[a-z0-9._/-]`;
no `//`, no `..`, no trailing `/`. `main` is the default branch of every document. The names `project` and `history` are
reserved; the prefixes `agent/` and `history/` are reserved for MCP agent branches and for parked undo branches
respectively (`history-undo.md` §4). A user-created branch name that starts with a reserved prefix is refused with
`err:branch.reserved_name`. [checks: AC-PER-033.3, AC-PER-033.4, AC-PER-033.1]

`BranchName::new` is the constructor of every user-created name and refuses the reserved names and prefixes with `Reserved`. `BranchName::reserved` checks the same grammar (every error of `new` except `Reserved`) and in addition accepts the reserved names and prefixes. It is called only by the commands that own them (REQ-PER-033): `agent.open` for `agent/` names (`mcp/agent-sessions.md` §2), the undo system for the parked `history/<n>` names (`history-undo.md` §4), and the baseline for `main` and `project`. A command that is not one of these never calls it, and the `cmd:branch.create` of a user always goes through `new`. [checks: AC-PER-033.5, AC-PER-033.6, AC-PER-033.7]

### type:BranchDef — A branch definition, held in the project root

- **Owner:** PER

```rust
/// The definition of a branch. It is an entry of `ProjectRoot::branches` and changes only through registry revisions.
pub struct BranchDef {
    pub name: BranchName,
    pub project: Id<Project>,
    pub document: Option<Id<Document>>,        // None only for the reserved `project` branch
    pub owner: Option<ActorId>,                // Some for agent branches (MCP `agent.open`) and, in a hosted project, for branches a member or agent actor creates (ADR-1610 item 3)
    pub base: Option<RevisionRef>,             // the revision the branch was created from
    pub created_at: Timestamp,
}
```

The head of a branch is not part of its definition. It is held in the persistence session (`Heads`, §12) and in
`RefUpdate` records (`pack-format.md` §4.2). Head moves change no root, because a head is a pointer to a revision whose
root already describes the state (ADR-0861).

The encoding of a `BranchDef` (the entries of `ProjectRoot::branches`) is its six fields in declaration order (WG-6781):

```noema branch_def.encoding
def branch_name.bytes :: branch_name -> array(u8).
branch_name.bytes(N) := case(N, [ BranchName(S) => canon.str(S) ]).

def branch_def.bytes :: branch_def -> array(u8).
branch_def.bytes(D) :=
    canon.join([ branch_name.bytes(name(D)),
                 canon.id(project(D)),
                 canon.opt_id(document(D)),
                 canon.opt_actor(owner(D)),
                 revision.opt_ref_bytes(base(D)),
                 canon.timestamp(created_at(D)) ]).
```

### type:Branch — A branch: definition and head

- **Owner:** PER

```rust
pub struct Branch {
    pub id: BranchId,
    pub def: BranchDef,
    pub head: RevisionRef,                     // persistence session; `pack-format.md` §4.2 names the persisted entry
}
```

`pack-format.md` §4.2 names the persisted head entry `RefUpdate`; a branch's definition is read from the project root.

### type:BranchTable — Branch definitions of one project, as held in ProjectState

- **Owner:** PER

```rust
pub struct BranchTable {
    pub defs: OrdMap<BranchId, BranchDef>,     // encoded in the ProjectRoot object
}

/// The head of a branch, read from the persistence session. Returns None for an unknown branch.
pub fn head_of(session: &PersistenceSession, branch: BranchId) -> Option<RevisionRef> {
    session.heads.get(&branch).copied()
}
```

`BranchTable` is a new field of `ProjectState` (`_interfaces.md`, CI-PER-01) and holds the definitions only. `head_of` reads the session, not the registry,
because heads are not part of the state (ADR-0861). A transition reaches the session as `state.session.persistence` (`PersistenceSession` is the `persistence`
field of `SessionState`, rulings R4.1), which is part of `AppState`, so the call is `head_of(&state.session.persistence, branch)`. No copy of heads is stored in `ProjectState`.

## 5. Baselines: project and document creation

- `project.new` creates the project with an empty scope, an empty document list, and the reserved `project` branch. Its
  first revision is a `Baseline` with `pre_root` of the empty state, the all-zero `ContentHash` (ADR-1175), `parents = []`, `moved = [project (previous None)]`,
  `undoable = false`, and the new `ProjectRoot` as `root`.
- `document.create` creates the document value, its `main` branch and the registry change. The revision is a `Baseline`
  with `moved = [project, main (previous None)]`, `parents = [head(project)]`, and `undoable = false`. Importing a document
  (`project.import`, `import-export.md`) creates the same baseline.
[checks: AC-PER-032.2, AC-PER-032.3, AC-PER-032.4]

A baseline is not undoable (ASE `editor/pixel-editor/parity/part-d-session.md` §4.1, `_interfaces.md` CI-PER-08) and is
still a revision in the DAG. [checks: AC-PER-032.5, AC-PER-032.1]

### REQ-PER-032 — Every project and document starts with a baseline revision

- **Statement:** Every project has a `project` branch whose first revision is a `Baseline`, and every document has a `main` branch whose first revision is a `Baseline`; both have `undoable == false`, and the `main` baseline has the `project` branch among its moved branches.
- **Priority:** must

#### AC-PER-032.1 — Baseline shape

- **Criterion:** For 10,000 generated project and document creations, the first revision of each branch is a `Baseline` with `undoable == false`, its `moved` list names the branch with `previous == None`, and its `root` decodes to a `ProjectRoot` containing the created entity, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_or_document_creation,
        holds(kind(first_revision(C)) == Baseline()
            and revision_undoable(first_revision(C)) == false
            and moved_previous(first_revision(C), branch_of(C)) == None()
            and contains_created_entity(decoded_root(first_revision(C)), C))).
evidence := sampled(gen.Creation, 10000).
```

#### AC-PER-032.2 — `project.new` baseline shape

- **Criterion:** For every `project.new`, its first revision has `pre_root` equal to the all-zero `ContentHash`, empty `parents`, and `root` equal to the hash of the new `ProjectRoot`. Fails when `pre_root` is not the all-zero hash, `parents` is not empty, or `root` is not the hash of the new project's `ProjectRoot`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_new_command,
        holds(pre_root(first_revision(C)) == zero_content_hash()
            and parents(first_revision(C)) == []
            and root(first_revision(C)) == project_root.hash(state_after(C), project(C)))).
evidence := universal.
```

#### AC-PER-032.3 — `document.create` baseline moves project and main

- **Criterion:** For every `document.create`, its baseline revision moves the `project` branch and the document's `main` branch with `main` having previous `None`, has `parents` equal to `[head(project)]` taken before the command, and is not undoable. Fails when `main` has a previous head, the parents differ from the project head, or the revision is undoable.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_create_command,
        holds(array.any(moved(first_revision(C)), M => branch(M) == main_branch_of(C) and previous(M) == None())
            and array.any(moved(first_revision(C)), M => branch(M) == project_branch())
            and parents(first_revision(C)) == [project_head_before(C)]
            and undoable(first_revision(C)) == false)).
evidence := universal.
```

#### AC-PER-032.4 — `project.import` creates the `document.create` baseline

- **Criterion:** Importing a document with `project.import` creates a baseline revision with the same `moved`, `parents` and `undoable` values as `document.create` gives for the same document. Fails when any of the three values differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import_source_with_one_document")].
do := [project.import(document), document.create(same_document)].
expect := [import_baseline_moved == create_baseline_moved(), import_baseline_parents == create_baseline_parents(), import_baseline_undoable == create_baseline_undoable()].
```

#### AC-PER-032.5 — Baselines are undoable: no, and still in the DAG

- **Criterion:** For every baseline revision, `undoable` is `false` and the revision is still a revision in the DAG. Fails when a baseline is undoable or is not a revision of the DAG.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, baseline_revision, holds(undoable(B) == false and revision_in_dag(B))).
evidence := universal.
```

### REQ-PER-033 — Branch names are validated and reserved names are protected

- **Statement:** A branch name satisfies the grammar of §4 at construction; a branch may not take a reserved name or prefix except through the command that owns it (`agent.open` for `agent/`, the undo system for `history/`, the baseline for `main` and `project`).
- **Priority:** must

#### AC-PER-033.2 — Branch creation inside another command's transition

- **Criterion:** For 2,000 generated `agent.open` envelopes, half naming a free branch name and half naming an existing branch of the document, a free name leaves exactly one new `Registry` revision on the `project` branch (`undoable = false`), one `RefUpdate` reason `Create`, no revision on any document branch and no undo entry, and the resulting branch table equals the one that `cmd:branch.create` gives for the same document, `from` and owner and the name that `agent.open` builds with `BranchName::reserved` (the constructor of the owning command, section 4; a direct user call of `cmd:branch.create` with that name is refused with `err:branch.reserved_name`); an existing name returns `err:branch.name_exists` with the `ContentHash` of the state unchanged and no session created, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, agent_open_free_name_envelope,
        holds(new_registry_revision_count(cmd:agent.open(E)) == 1
            and registry_revision_undoable(cmd:agent.open(E)) == false
            and ref_update_reasons(cmd:agent.open(E)) == [Create()]
            and document_branch_revision_count(cmd:agent.open(E)) == 0
            and undo_entries_added(cmd:agent.open(E)) == 0
            and branch_table_after(cmd:agent.open(E)) == branch_table_after(cmd:branch.create(agent_open_branch_create_args(E)))))
    & all(E, agent_open_existing_name_envelope,
        holds(cmd:agent.open(E) == Err("branch.name_exists")
            and content_hash_after(E) == content_hash_before(E)
            and sessions_created(E) == 0)).
evidence := [sampled(gen.AgentOpenEnvelope(FreeName()), 1000), sampled(gen.AgentOpenEnvelope(ExistingName()), 1000)].
```

#### AC-PER-033.1 — Name grammar

- **Criterion:** For 100,000 generated strings (including empty, 128- and 129-byte strings, uppercase, `//`, `..`, trailing `/`, and each reserved name and prefix), `BranchName::new` accepts exactly the strings allowed by the grammar and returns the first failing check of the order listed in `BranchNameError`, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, str,
        holds(branch_name.new(S) == ( str.byte_len(S) == 0 -> Err(Empty())
            ; str.byte_len(S) > 128 -> Err(TooLong())
            ; (\+ branch_name.grammar_ok(S)) -> Err(Grammar())
            ; (S == "project" or S == "history" or str.prefix_bytes(S, 6) == "agent/" or str.prefix_bytes(S, 8) == "history/") -> Err(Reserved())
            ; str.contains(S, "//") -> Err(DoubleSlash())
            ; str.byte_at(S, str.byte_len(S) - 1) == 47 -> Err(TrailingSlash())
            ; str.contains(S, "..") -> Err(DotDot())
            ; Ok(BranchName(S)) ))).
evidence := sampled(gen.BranchNameCandidate, 100000).
```

#### AC-PER-033.3 — Default branch is `main`

- **Criterion:** For every document, its default branch is named `main`. Fails when the default branch of a document has any other name.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, document, holds(branch_name(default_branch(D)) == "main")).
evidence := universal.
```

#### AC-PER-033.4 — User cmd:branch.create with a reserved name is refused

- **Criterion:** For every user-created branch name that is a reserved name or starts with a reserved prefix, `cmd:branch.create` returns `err:branch.reserved_name`. Fails when such a name is created or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, user_branch_name,
        (holds(reserved_name_or_prefix(N)) => holds(cmd:branch.create(user_envelope(N)) == Err("branch.reserved_name")))).
evidence := universal.
```

#### AC-PER-033.5 — `BranchName::new` refuses reserved names and prefixes

- **Criterion:** For every string `S`, `BranchName::new` returns `Err(Reserved)` when `S` is a reserved name or starts with a reserved prefix. Fails when such a string is accepted or is refused with another error.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, str, (holds(reserved_name_or_prefix(S)) => holds(branch_name.new(S) == Err(Reserved())))).
evidence := universal.
```

#### AC-PER-033.6 — `BranchName::reserved` and its callers

- **Criterion:** For every string `S`, `BranchName::reserved` gives the grammar result of `BranchName::new` except that it accepts reserved names and prefixes, and `BranchName::reserved` is called only by `agent.open`, the parked-history undo system and the baseline. Fails when the two constructors disagree on a string, or any other command calls `BranchName::reserved`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, str, holds(branch_name.reserved(S) == branch_name.new_allowing_reserved(S)))
        & holds(callers_of("branch_name.reserved") == ["agent.open", "history.park", "baseline"]).
evidence := [universal, static("call sites of BranchName::reserved in the persistence commands and the undo system")].
```

#### AC-PER-033.7 — User `cmd:branch.create` always goes through `BranchName::new`

- **Criterion:** The name of every user `cmd:branch.create` is constructed by `BranchName::new`, and a command that does not own a reserved name never calls `BranchName::reserved`. Fails when a user `cmd:branch.create` constructs its name with another constructor, or a command that does not own a reserved name calls `BranchName::reserved`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, user_branch_create_envelope, holds(name_constructor_of(E) == "branch_name.new"))
        & all(E, command_envelope, (holds((\+ owns_reserved_name(E))) => holds(reserved_constructor_calls(E) == 0))).
evidence := [static("the user branch.create implementation and the callers of BranchName::reserved"), static("the call sites of BranchName::reserved")].
```

## 6. Checkout

`branch.checkout { document, branch }` sets the binding of the envelope's actor for `document` to `branch` (ADR-0867). It is
session state, not an undoable change, and it creates no revision (CI-MCP-02 is answered here). A later envelope of
another actor needs no checkout to act on its own branch, so the MCP wrapping rule is withdrawn (CI-PER-10). The attribution
rule that follows from the binding: a revision made through an envelope is recorded on the branch bound to the envelope's
actor for each document the command changes (§3, step 3 of the commit steps), so two agents on two branches of one
document never write to each other's branch. The branch that a document command targets, for authorization as for writing, is
`PersistenceSession.bindings[(envelope.actor, document)]` (§12, ADR-0867). `OpenDocument.branch` is the checked-out branch of the
session's human actor, and no agent envelope targets it. The branch that SEC's step 2 of `security/capabilities.md` §4.3 checks for a document command is this
binding; that text is SEC's to change (a new entry is raised to SEC). [checks: PC-C4-49, AC-PER-034.4, AC-PER-034.5, AC-PER-034.6]

Effects on state, in order:

1. The target must exist, belong to `document`, and be resident (§7). Otherwise `err:branch.not_found`,
   `err:branch.document_mismatch`, or `err:branch.not_resident`.
2. If the target is owned by an agent (`owner` is `Some(a)`) and the actor is not `a`, the checkout is refused with
   `err:branch.checked_out_by_agent` (MCP C-5).
3. The binding `(actor, document)` becomes `target`. For the session's human actor, the working value of `document` moves
   to `resident[previous]` and the value at `resident[target]` is removed from `resident` and becomes the working value.
   For any other actor no value moves: its commands read the resident value of `target` (ADR-0867 §3).
4. For the human actor, `OpenDocument.branch` becomes `target` and `OpenDocument.saved_at` becomes the `Save` head of
   `target`, as recorded by the latest `Save` checkpoint for that branch (`store-api.md` §5, `saved_heads`).
5. The undo stack of `target` becomes the active stack (`history-undo.md` §3); no stack is copied or cleared. A stack is
   built for `target` on its first checkout in the session (`history-undo.md` §6).
[checks: AC-PER-035.2, AC-PER-034.7, AC-PER-034.8, AC-PER-034.9, AC-PER-034.10, AC-PER-034.11]

No other document, project scope, registry and undo stack changes; library entries are project scope and checkout never swaps them (`library-scope.md`). Checkout is therefore a swap of `Arc`
pointers and map entries whose time does not grow with the size of the document: the median time at `WL-CHK-L` is within 1.25 times the median time at `WL-CHK-S`, a document 10 times larger (AC-PER-034.12, ADR-1643 item 37). [checks: AC-PER-034.1, AC-PER-034.12]

### REQ-PER-034 — Checkout swaps the document value and nothing else

- **Statement:** `branch.checkout` changes the binding of the envelope's actor for one document, and nothing else. For the session's human actor it also changes the working value of that document to the resident value of the target branch, together with `OpenDocument.branch` and `saved_at`. It creates no revision and no undo entry. For any other actor it changes no working value and no undo stack.
- **Priority:** must

#### AC-PER-034.1 — Isolation of checkout

- **Criterion:** For 10,000 generated states with two branches of one document and other documents open, a checkout by the human actor leaves the `ContentHash` of every other document, of the project scope, of the registry, of `ProjectState::id_counters`, of every other undo stack and of every other actor's binding unchanged, and the working document hash equals the target head's document hash; a checkout by an agent actor leaves every working value and every undo stack unchanged and changes only that actor's binding; 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, two_branch_state,
        (holds(actor_is_human(S))
            => holds(other_document_hashes(after(S)) == other_document_hashes(before(S))
                and scope_hash(after(S)) == scope_hash(before(S))
                and registry_hash(after(S)) == registry_hash(before(S))
                and id_counters(after(S)) == id_counters(before(S))
                and other_undo_stacks(after(S)) == other_undo_stacks(before(S))
                and other_actor_bindings(after(S)) == other_actor_bindings(before(S))
                and working_document_hash(after(S)) == document_hash(head_document(target(S)))))
        & (holds((\+ actor_is_human(S)))
            => holds(working_values(after(S)) == working_values(before(S))
                and undo_stacks(after(S)) == undo_stacks(before(S))
                and changed_bindings(before(S), after(S)) == [actor_binding(S)]))).
evidence := sampled(gen.TwoBranchState, 10000).
```

#### AC-PER-034.2 — Actors act on their own bindings

- **Criterion:** For 5,000 generated sessions in which two agent actors and the human actor bind different branches of one document, every command of each actor changes only the head and value of the branch that actor is bound to (or of a branch it owns), no command needs a checkout, and each actor's undo stack is its bound branch's stack, in 100% of commands (ADR-0867).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, multi_actor_session,
        all(C, actor_command,
            holds(array.any(commands_of(S), Same(C)))
            => (all(B, branch_id,
                    holds(array.any(changed_branches(C), Same(B)))
                    => holds(bound_branch(actor(C), document(C)) == B or owned_by(actor(C), B)))
                & holds(needs_checkout(C) == false
                    and undo_stack_of(actor(C)) == undo_stack(bound_branch(actor(C), document(C))))))).
evidence := sampled(gen.MultiActorSession, 5000).
```

#### AC-PER-034.3 — DocumentHead uses the envelope actor's binding

- **Criterion:** For 5,000 generated states in which two actors bind different branches of one document, and each actor's envelope carries `Precondition::DocumentHead` naming the head of its own binding, the precondition holds for every envelope whose revision equals `head_of(&state.session.persistence, binding(actor, document))`, and every envelope naming the other actor's head is refused with `err:app.precondition_failed`; 100% of cases (ADR-0867 clause 4).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, two_actor_state,
        all(E, actor_envelope,
            holds(array.any(envelopes_of(S), Same(E)))
            => ((holds(revision_of(E) == head_of(binding(actor(E), document(E))))
                    => holds(precondition_holds(E)))
                & (holds(revision_of(E) == head_of(other_actor_binding(S, E)))
                    => holds(cmd(E) == Err("app.precondition_failed")))))).
evidence := sampled(gen.TwoActorState, 5000).
```

#### AC-PER-034.4 — Checkout binds and creates no revision or undo entry

- **Criterion:** `cmd:branch.checkout` of a branch of a document sets the binding of the envelope's actor for that document to that branch, and creates neither a revision nor an undo entry. Fails when the binding is not the target branch, or a revision or an undo entry is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_with_two_branches")].
do := [cmd:branch.checkout(document, branch)].
expect := [binding_of_actor_for_document == branch, revisions_created == 0, undo_entries_created == 0].
```

#### AC-PER-034.5 — An agent's revision lands on its own branch

- **Criterion:** A command of one agent that changes a document records its revision on the branch bound to that agent for the document, and leaves the branch bound to another agent on the same document unchanged. Fails when the revision is recorded on another branch or the other agent's branch head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two_agents_bound_to_two_branches_of_one_document")].
do := [command_changing_document_by(agent_a)].
expect := [moved_branch == binding_of(agent_a, document), other_agent_branch_head_changed == false].
```

#### AC-PER-034.6 — Authorization and write target are the actor's binding

- **Criterion:** For every document command, the target branch for authorization and the branch it writes to are both `PersistenceSession.bindings[(envelope.actor, document)]`. Fails when either target differs from that binding.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_command,
        holds(authorization_target(C) == binding_of(state(C), envelope_actor(C), document_of(C))
            and write_target(C) == binding_of(state(C), envelope_actor(C), document_of(C)))).
evidence := universal.
```

#### AC-PER-034.7 — Checkout of an agent-owned branch by a non-owner is refused

- **Criterion:** `cmd:branch.checkout` of a branch whose owner is an agent is refused with `err:branch.checked_out_by_agent` for every actor other than that owner. Fails when such a checkout by a non-owner succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch_owned_by_agent_a")].
do := [checkout_by(human_actor(), document, agent_branch), checkout_by(agent_b(), document, agent_branch)].
expect := [human_checkout_result == Err("branch.checked_out_by_agent"), agent_b_checkout_result == Err("branch.checked_out_by_agent")].
```

#### AC-PER-034.8 — Human checkout moves the working value

- **Criterion:** For the session's human actor, `cmd:branch.checkout` moves the working value of the document to `resident[previous]` and removes the value at `resident[target]` from `resident`, making it the working value. Fails when the previous branch's value is not kept resident, or the target's value stays in `resident`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_checked_out_on_previous_with_target_resident")].
do := [cmd:branch.checkout(document, target)].
expect := [resident_value_of_previous == working_value_before, working_value_after == resident_value_before_of(target), resident_contains_target == false].
```

#### AC-PER-034.9 — Other actor's checkout moves no value

- **Criterion:** For an actor other than the session's human actor, `cmd:branch.checkout` moves no working value, and a command of that actor reads the resident value of the target branch. Fails when any working value changes or a command of that actor reads another value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent_bound_document_with_target_resident")].
do := [checkout_by(agent(), document, target), command_by_agent_reading_document()].
expect := [working_values_after == working_values_before, command_read_value == resident_value_of(target)].
```

#### AC-PER-034.10 — Human checkout sets `OpenDocument.branch` and `saved_at`

- **Criterion:** For the human actor, `cmd:branch.checkout` sets `OpenDocument.branch` to the target and `OpenDocument.saved_at` to the `Save` head of the target as recorded by the latest `Save` checkpoint of that branch. Fails when either field differs from these values.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("target_branch_with_save_checkpoint")].
do := [cmd:branch.checkout(document, target)].
expect := [open_document_branch == target, open_document_saved_at == latest_save_head_of(target)].
```

#### AC-PER-034.11 — Checkout activates the target's undo stack

- **Criterion:** `cmd:branch.checkout` makes the undo stack of the target the active stack, copies and clears no undo stack, and builds the target's stack on its first checkout in the session. Fails when the active stack is not the target's, any stack is copied or cleared, or the first checkout builds no stack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("target_branch_never_checked_out_in_session")].
do := [cmd:branch.checkout(document, target)].
expect := [active_undo_stack == undo_stack_of(target), undo_stacks_copied == 0, undo_stacks_cleared == 0, undo_stack_built_on_first_checkout == true].
```

#### AC-PER-034.12 — Checkout time does not grow with the document size

- **Criterion:** A human `cmd:branch.checkout` between two resident branches of one document, measured on `HW-A` at the median of 50 runs, takes at `WL-CHK-L` (10 times the nodes of `WL-CHK-S`) at most 1.25 times the time it takes at `WL-CHK-S` (ADR-1643 item 37). Fails when the ratio of the two medians is above 1.25.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := ["WL-CHK-S", "WL-CHK-L"].
hardware := "HW-A".
percentile := 50.
threshold := perf.ratio_bound("WL-CHK-L", "WL-CHK-S", 1.25).
runs := 50.
expect := [nodes_ratio == 10, resident_branches == 2, branch_heads_differ_in_one_field == true].
```

## 7. Residency and loaded history

A branch is **resident** when the `Document` value at its head is held in memory (`ResidentValues`, §12). Resident
branches are: the checked-out branch of each open document (its value is the working document), every branch created
in the session, and every branch of an open agent session. Other branches are not resident until `branch.load`
(`commands-history-revision-branch.md` §3) reads their head.

- `branch.load` issues a `Load` request for the head revision (step `Revision`), then for its `root` (step `Root`), then
  for the `Document` object (step `Document`). The loaded value is stored in `ResidentValues` and the revision in the
  `RevisionIndex`. The loaded `Document` value equals the document value of the head before the process ended
  (INV-PER-004).
- Residency is bounded by `MAX_RESIDENT_BRANCHES` = 64 per project; `branch.load` beyond it is `err:branch.limit_exceeded`.
  A branch that no actor has bound and no open session uses may be made non-resident again by `branch.unload`.
- The `RevisionIndex` holds the revisions read by any load, bounded by `MAX_LOADED_REVISIONS` = 4,096 per project
  (ADR-0863). `branch.load_history` reads the ancestry of a branch head in rounds of at most 256 objects, until the
  requested depth is loaded. `revision.load` reads one revision's document value.
[checks: AC-PER-706.1, AC-PER-707.3, AC-PER-706.2, AC-PER-707.4, AC-PER-706.3, AC-PER-706.4]

### REQ-PER-035 — Checkout only needs resident data

- **Statement:** A transition never reads the store; `branch.checkout` succeeds only for a resident target, and a non-resident target is refused with `err:branch.not_resident` until `branch.load` completes.
- **Priority:** must

#### AC-PER-035.1 — Refusal and load

- **Criterion:** For 1,000 generated sessions with non-resident branches, every checkout to a non-resident branch returns `err:branch.not_resident` with no state change; after the corresponding `branch.load` completes, the same checkout succeeds, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, session(non_resident_branches))].
do := [cmd:branch.checkout(each_non_resident_branch()), branch.load(each_non_resident_branch()), cmd:branch.checkout(each_non_resident_branch())].
expect := [every_checkout_before_load == Err("branch.not_resident"), state_after_refused_checkout == state_before_checkout, every_checkout_after_load == Ok()].
```

#### AC-PER-035.2 — Checkout refusals for unknown, foreign and non-resident targets

- **Criterion:** `cmd:branch.checkout` returns `err:branch.not_found` for an unknown branch, `err:branch.document_mismatch` for a branch of another document, and `err:branch.not_resident` for a non-resident branch. Fails when any of these three targets returns another result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_with_unknown_foreign_and_non_resident_targets")].
do := [cmd:branch.checkout(document, unknown_branch), cmd:branch.checkout(document, branch_of_other_document), cmd:branch.checkout(document, non_resident_branch)].
expect := [first_result == Err("branch.not_found"), second_result == Err("branch.document_mismatch"), third_result == Err("branch.not_resident")].
```

### REQ-PER-109 — Historic commands are refused until their inputs are loaded

- **Statement:** A command whose inputs include a revision or an ancestor that is not in the `RevisionIndex` returns `err:branch.history_not_loaded` or `err:revision.not_loaded` with the missing references, and changes nothing; after the boundary loads them, the same command succeeds with the same result as if they had been loaded from the start.
- **Priority:** must

#### AC-PER-109.1 — Refusal and retry

- **Criterion:** For 1,000 generated histories and commands (fast-forward, merge, revert, diff) issued with an unloaded ancestor or document, each first issue returns the refusal with the missing set equal to the references the command needs and no state change, and the retry after the loads returns the same result as a run with everything loaded, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, history_and_command(kinds(fast_forward, merge, revert, diff)), unloaded(ancestor_or_document))].
do := [issue_each_command(), load_missing_references(), retry_each_command()].
expect := [first_issue_result == refusal_with_missing_set(references_needed_by_command()), state_after_first_issue == state_before_issue, retry_result == result_with_everything_loaded()].
```

## 8. Preconditions

`Precondition::DocumentHead { document, revision }` (ARCH) is checked against `head_of(&state.session.persistence, b)` where `b` is the
branch bound to the envelope's actor for `document` at the moment of the check (ARCH `transition.md` §3, ADR-0867). A mismatch is
`err:app.precondition_failed` with details `expected = revision`, `actual = head`. The MCP host performs the same
check before it builds the envelope (`mcp/agent-sessions.md` §5.2), using `head_of`. [checks: AC-PER-704.1, AC-PER-704.2, AC-PER-034.3]

## 9. Fast-forward

`branch.fast_forward { document, source, target, expected_head }` moves the head of `target` to the head of `source` when
`target`'s head is an ancestor of `source`'s head. It is the only promotion operation in version 1 (MCP ADR-0803). Its
walks are pure work with a named bound, run inline in `transition` (contracts §14, rulings R2.8). [checks: PC-C4-50, AC-PER-036.6, AC-PER-036.7]

Algorithm:

1. Read `h_t = head(target)` and `h_s = head(source)`. Both branches belong to `document`; otherwise
   `err:branch.document_mismatch`. Both revisions and the document values of both heads must be loaded; otherwise
   `err:branch.not_resident` or `err:branch.history_not_loaded`.
2. If `h_t != expected_head`, return `err:branch.head_moved` (details `expected`, `actual`).
3. Walk the parents of `h_s` breadth-first over the `RevisionIndex`, at most `DAG_WALK_MAX` = 4,096 revisions, looking
   for `h_t`. A parent that is not loaded stops the walk with `err:branch.history_not_loaded` (details: the missing
   references). If the walk ends without `h_t`, return `err:branch.not_fast_forward`. A walk beyond the bound returns
   `err:branch.history_too_deep`.
4. If any revision on the walk from `h_s` back to `h_t` moved the `project` branch (a registry change), return
   `err:branch.scope_diverged`. A fast-forward never changes the project registry.
5. Set `head(target) := h_s` (`RefUpdate` reason `FastForward`). Replace the resident or working document value of
   `target` with the document value of `h_s`. Push an undo entry on `target`'s stack with the move
   `(target, before = h_t, after = h_s)` and the document delta (`history-undo.md` §3.2). No revision is created.
[checks: AC-PER-036.2, AC-PER-036.1, AC-PER-036.3, AC-PER-036.4, AC-PER-036.5]

### REQ-PER-036 — Fast-forward moves a head only when the target is an ancestor and the expected head matches

- **Statement:** `branch.fast_forward` changes the target head if and only if the expected head equals the target head, the target head is an ancestor of the source head, and the registry is unchanged on the path; otherwise it changes nothing and returns the listed error.
- **Priority:** must

#### AC-PER-036.1 — Decision table

- **Criterion:** For 500 generated histories (target ancestor of source; target diverged; target moved since the expected head; registry changed on the path), the command succeeds exactly when the conditions hold, and every failing case leaves the target head unchanged and returns the code named in the algorithm; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, fast_forward_history,
        (holds(branch.head(state(H), target(H)) \== expected_head(H))
            => holds(cmd:branch.fast_forward(H) == Err("branch.head_moved")))
        & (holds(branch.head(state(H), target(H)) == expected_head(H) and branch.ff_walk(state(H), source(H), target(H), limit.per_dag_walk_max) == walk.not_reached())
            => holds(cmd:branch.fast_forward(H) == Err("branch.not_fast_forward")))
        & (holds(branch.head(state(H), target(H)) == expected_head(H) and branch.ff_walk(state(H), source(H), target(H), limit.per_dag_walk_max) == walk.reached()
                and branch.walk_moved_project(state(H), source(H), target(H)))
            => holds(cmd:branch.fast_forward(H) == Err("branch.scope_diverged")))
        & (holds(branch.head(state(H), target(H)) == expected_head(H) and branch.ff_walk(state(H), source(H), target(H), limit.per_dag_walk_max) == walk.reached()
                and (\+ branch.walk_moved_project(state(H), source(H), target(H))))
            => holds(cmd:branch.fast_forward(H) == Ok(branch.ff_result(state(H), source(H)))))
        & (holds(cmd:branch.fast_forward(H) \== Ok(branch.ff_result(state(H), source(H))))
            => holds(branch.head(state_after(H), target(H)) == branch.head(state(H), target(H))))).
evidence := sampled(gen.FastForwardHistory, 500).
```

#### AC-PER-036.2 — Fast-forward document and load refusals

- **Criterion:** `branch.fast_forward` returns `err:branch.document_mismatch` when a branch does not belong to the document, and returns `err:branch.not_resident` or `err:branch.history_not_loaded` when a head or document value it needs is not loaded. Fails when a branch of another document is accepted or the unloaded head returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ff_with_branch_of_other_document"), fixture("ff_with_unloaded_head")].
do := [cmd:branch.fast_forward(mismatched_document_branch), cmd:branch.fast_forward(unloaded_head)].
expect := [mismatch_result == Err("branch.document_mismatch"), unloaded_result == Err("branch.not_resident") or unloaded_result == Err("branch.history_not_loaded")].
```

#### AC-PER-036.3 — Fast-forward walk refusals

- **Criterion:** `branch.fast_forward` returns `err:branch.not_fast_forward` when the walk from the source head ends without reaching the target head, and `err:branch.history_too_deep` when the walk exceeds `limit.per_dag_walk_max` revisions. Fails when a target that is not an ancestor returns another result, or a walk beyond the bound does not return `err:branch.history_too_deep`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ff_target_not_an_ancestor"), fixture("ff_walk_longer_than_dag_walk_max")].
do := [cmd:branch.fast_forward(not_ancestor), cmd:branch.fast_forward(long_walk)].
expect := [not_ancestor_result == Err("branch.not_fast_forward"), long_walk_result == Err("branch.history_too_deep")].
```

#### AC-PER-036.4 — Fast-forward across a registry change is refused

- **Criterion:** `branch.fast_forward` returns `err:branch.scope_diverged` when a revision on the walk from the source head to the target head moved the `project` branch, and changes no registry. Fails when such a walk succeeds or the registry changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ff_walk_crosses_registry_revision")].
do := [cmd:branch.fast_forward(document, source, target, expected_head)].
expect := [result == Err("branch.scope_diverged"), registry_after == registry_before].
```

#### AC-PER-036.5 — Successful fast-forward effects

- **Criterion:** A successful `branch.fast_forward` sets the target head to the source head with a `RefUpdate` of reason `FastForward`, replaces the working document value of the target with that of the source head, pushes one undo entry with the move `(target, before = h_t, after = h_s)`, and creates no revision. Fails when any of these four effects is missing or differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ff_target_is_ancestor_of_source")].
do := [cmd:branch.fast_forward(target, source, expected_head)].
expect := [target_head_after == source_head_before, ref_update_reason == "FastForward", working_value_of_target == document_value_of(source_head_before), undo_move_pushed == move(target, h_t, h_s), revisions_created == 0].
```

#### AC-PER-036.6 — Fast-forward moves the target head

- **Criterion:** `branch.fast_forward` moves the head of the target to the head of the source when the target head is an ancestor of the source head. Fails when the target head after the command differs from the source head before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("ff_target_is_ancestor_of_source")].
do := [cmd:branch.fast_forward(document, source, target, expected_head)].
expect := [target_head_after == source_head_before].
```

#### AC-PER-036.7 — Fast-forward walk is pure, inline and bounded

- **Criterion:** The walks of `branch.fast_forward` are pure work, run inline in `transition`, and are bounded by `limit.per_dag_walk_max`. Fails when a walk performs I/O, runs outside `transition`, or has a bound other than `limit.per_dag_walk_max`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(walk_is_pure("branch.fast_forward") and walk_site("branch.fast_forward") == "transition"
        and walk_bound("branch.fast_forward") == limit.per_dag_walk_max).
evidence := static("the implementation of branch.fast_forward and its walk").
```

## 10. Branch lifecycle

- **Create.** `branch.create` creates a branch from a revision of the same document (default: the head of the actor's bound branch).
  The creation is a `Registry` revision on the `project` branch (`undoable = false`), which adds the definition and
  consumes a branch id from the replica counter (DATA REQ-DATA-004). The new branch's head is `from`, recorded by
  `RefUpdate` reason `Create`. `agent.open` calls this command inside its own transaction (`mcp/agent-sessions.md` §3.1).
- **Creation as an effect of another command.** A command whose transition creates a branch (`agent.open`, step 6 of
  `mcp/agent-sessions.md` §8) applies the same transition steps as `branch.create` inside its own transaction, without
  dispatching a nested `cmd:branch.create`. This is valid and has these fixed consequences: the branch definition is added by
  one `Registry` revision on the `project` branch (`undoable = false`, part of the outer command's revision batch, so the
  outer command records exactly that one revision for the creation); the new head is recorded by one `RefUpdate` reason
  `Create`; no revision is written on any document branch and no undo entry is pushed; the branch name grammar (§4) and the
  limits `MAX_BRANCHES_PER_DOCUMENT` and `MAX_BRANCHES_PER_PROJECT` apply; and a name that exists in the document returns
  `err:branch.name_exists` from the outer command with the state unchanged. The outer command's other effects do not
  happen when the creation fails (one transition, all or nothing).
- **Delete.** `branch.delete` removes the definition (a `Registry` revision) and the head (`RefUpdate` reason `Delete`).
  A branch bound by any actor, `main` and `project` cannot be deleted (`err:branch.in_use` and
  `err:branch.default_protected`). The revisions of a deleted branch remain in the DAG until compaction
  (`dependencies-cache-gc.md` §2) decides they are unreachable.
- **Rename.** Not provided in version 1; a branch is renamed by creating the new name and deleting the old.
[checks: PC-C4-51, PC-C4-52, AC-PER-708.1, AC-PER-708.2, AC-PER-708.3, AC-PER-708.4, AC-PER-708.5, AC-PER-708.6]

## 11. Limits

| Constant | Value | Enforced by |
|---|---|---|
| `MAX_BRANCHES_PER_DOCUMENT` | 256 | `branch.create` (`err:branch.limit_exceeded`) |
| `MAX_BRANCHES_PER_PROJECT` | 8,192 | `branch.create` (`err:branch.limit_exceeded`) |
| `MAX_RESIDENT_BRANCHES` | 64 per project | `branch.load` (`err:branch.limit_exceeded`) |
| `MAX_LOADED_REVISIONS` | 4,096 per project | `branch.load_history`, `revision.load` (`err:revision.limit_exceeded`) |
| `DAG_WALK_MAX` | 4,096 revisions (equal to `MAX_LOADED_REVISIONS`) | fast-forward, merge and revert walks (`err:branch.history_too_deep`) |
| `REVISION_COMMAND_MAX_BYTES` | 16 MiB | `record_revision` (`err:revision.command_too_large`) |
[checks: AC-PER-707.1, AC-PER-707.2, AC-PER-707.3, AC-PER-707.4, AC-PER-707.5]

The encoded `ProjectRoot` stays below `OBJECT_BYTES_MAX` for these counts (`object-model.md` §8). [checks: AC-PER-707.6]

## 12. Session types

The persistence session holds everything that is not state, per open project. It is part of `SessionState` (ARCH);
ARCH adds the field (CI-PER-02).

```rust
pub struct PersistenceSession {
    pub binding: StoreBinding,                              // store-api.md §5
    pub heads: OrdMap<BranchId, RevisionRef>,               // the head of every branch of the project
    pub bindings: OrdMap<(ActorId, Id<Document>), BranchId>, // the branch each actor works on per document (ADR-0867)
    pub revisions: RevisionIndex,                           // loaded revisions and their document values (ADR-0863)
    pub resident: ResidentValues,                           // document values of resident non-checked-out branches
    pub undo: OrdMap<Id<Document>, UndoCursor>,             // history-undo.md §3
    pub closed_undo: OrdMap<u64, UndoCursor>,               // cursors of closed documents by ClosedDocumentRecord serial (commands-project-document.md §3.1)
    pub autosave: AutosaveState,                            // autosave-recovery.md §2
}

pub struct RevisionIndex {
    pub revisions: OrdMap<RevisionId, Arc<Revision>>,       // at most MAX_LOADED_REVISIONS
    pub documents: OrdMap<(RevisionId, Id<Document>), Arc<Document>>, // document values loaded for revisions
}

pub struct ResidentValues {
    pub values: OrdMap<BranchId, Arc<Document>>,            // at most MAX_RESIDENT_BRANCHES entries
}
```

The `heads` map and the `RefUpdate` records carry the same information; `heads` is the in-session copy, rebuilt from the
scan on open. Undo cursors, the revision index and resident values are session data: they are never written to the store
and are rebuilt or reloaded on open. [checks: PC-C4-53, AC-PER-709.1, AC-PER-709.2]

With no project open the session holds no branch head, no binding, no revision, no resident value and no undo cursor; its store binding is `store_binding.initial` (`store-api.md` section 5) and its autosave state is `autosave_state.initial` (`autosave-recovery.md` section 2).

```noema persistence_session.initial
def persistence_session.initial :: persistence_session.
persistence_session.initial :=
    PersistenceSession(store_binding.initial, map.empty(), map.empty(), RevisionIndex(map.empty(), map.empty()),
                       ResidentValues(map.empty()), map.empty(), map.empty(), autosave_state.initial).

def persistence_session.with_closed_undo :: persistence_session -> map(u64, undo_cursor) -> persistence_session.
persistence_session.with_closed_undo(P, Value) :=
    PersistenceSession(binding(P), heads(P), bindings(P), revisions(P), resident(P), undo(P), Value, autosave(P)).
```

`persistence_session.with_closed_undo(P, Value)` is `P` with `closed_undo` replaced by `Value` and every other field unchanged (the setter convention of `architecture/state-model.md` section 10); the release of a closed document's cursor (`closed-documents.md` section 1 rule 3) is the removal of its serial from `closed_undo`.

```noema persistence_session.setters
def persistence_session.with_heads :: persistence_session -> map(id(branch), revision_ref) -> persistence_session.
persistence_session.with_heads(P, Value) :=
    PersistenceSession(binding(P), Value, bindings(P), revisions(P), resident(P), undo(P), closed_undo(P), autosave(P)).

def persistence_session.with_revisions :: persistence_session -> revision_index -> persistence_session.
persistence_session.with_revisions(P, Value) :=
    PersistenceSession(binding(P), heads(P), bindings(P), Value, resident(P), undo(P), closed_undo(P), autosave(P)).
```


**Entity declaration.** The branch heads are an entity of the session (`architecture/state-model.md` section 11): `head.exists(S, B)`
holds when branch `B` has a head in `PersistenceSession.heads`, and `head.get(S, B)` is that `RevisionRef`.

```noema persistence.entities
entity head :: [of(revision_ref), in(app_state, [session, persistence, heads]), code("branch.not_found")].
```

### REQ-PER-703 — A revision record holds its command and the changes it made

- **Statement:** A revision holds its command bytes and envelope fields, its `changes` are the sorted entities whose hash changed with a registry change under `ProjectScope`, its `parents` follow its moves, and its kind and undoable flag follow the command that made it.
- **Priority:** must

#### AC-PER-703.1 — Record holds the command, envelope in `Revision`

- **Criterion:** The `CommandRecord` of a revision holds only the canonical command bytes, and the envelope fields `actor`, `replica` and `issued_at` are fields of `Revision`. Fails when `CommandRecord` holds a field other than `bytes`, or one of the three envelope fields is not a field of `Revision`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(command_record_fields() == ["bytes"]
        and array.all(["actor", "replica", "issued_at"], F => array.any(revision_fields(), Same(F)))).
evidence := static("the Revision and CommandRecord definitions of revisions-branches.md section 2").
```

#### AC-PER-703.2 — Command size bounds

- **Criterion:** For every revision, the length of `command.bytes` is at most `REVISION_COMMAND_MAX_BYTES` (16 MiB), and for every single command its canonical encoding is at most 4 MiB. Fails when a revision's command bytes exceed 16 MiB or a single command's encoding exceeds 4 MiB.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, revision_record, holds(command_bytes_len(R) =< limit.per_revision_command_max))
        & all(C, single_command, holds(command_encoding_len(C) =< limit.command_body_max)).
evidence := [universal, universal].
```

#### AC-PER-703.3 — Changes are sorted hash comparisons with the registry under `ProjectScope`

- **Criterion:** For every command that changes the working state, `changes` of its revision lists the entities whose object hash changed, sorted, and a change of the registry hash is recorded under the `ProjectScope` key with the registry hash before and after. Fails when `changes` is not sorted, lists an entity whose hash did not change, or omits a registry change recorded under `ProjectScope` with the two registry hashes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, changing_command,
        holds(changes(revision_of(C)) == sorted(changed_entities_by_hash(C)))
        & (holds(registry_hash_before(C) \== registry_hash_after(C))
            => holds(array.any(changes(revision_of(C)), E => key(E) == ProjectScope()
                and before(E) == Some(registry_hash_before(C)) and after(E) == Some(registry_hash_after(C)))))).
evidence := universal.
```

#### AC-PER-703.4 — Parents follow the moves and the Merge source

- **Criterion:** For every revision, `parents` is the previous head of each moved branch in `moved` order, and a `Merge` appends its source head. Fails when the parents differ from the previous heads in `moved` order, or a `Merge` does not end with its source head.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, revision,
        (holds(kind(R) \== Merge()) => holds(parents(R) == moved_previous_heads(R)))
        & (holds(kind(R) == Merge()) => holds(parents(R) == array.append(moved_previous_heads(R), [source_head(R)])))).
evidence := universal.
```

#### AC-PER-703.5 — Kind and undoable flag follow the command

- **Criterion:** For every command that creates a revision, the kind is `Transaction` for `txn.apply`, `Baseline` for `project.new` and `document.create`, `Registry` for a command of class `Registry`, `Merge`, `Revert`, and `Edit` otherwise, and `undoable` is the value that history-undo §2 gives for the command's class. Fails when a revision's kind or undoable flag differs from these values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, command_creating_revision,
        holds(kind(revision_of(C)) == revision_kind_of(command_of(C)))
        & holds(undoable(revision_of(C)) == undoable_for_class(class_of(command_of(C))))).
evidence := universal.
```

### REQ-PER-704 — The DocumentHead precondition is checked against the actor's bound branch

- **Statement:** `Precondition::DocumentHead` is checked against the head of the branch bound to the envelope's actor, and the MCP host runs the same check before it builds an envelope.
- **Priority:** must

#### AC-PER-704.1 — Precondition mismatch returns the expected and actual heads

- **Criterion:** A `Precondition::DocumentHead` whose revision differs from the head of the actor's bound branch makes the command return `err:app.precondition_failed` with details `expected` and `actual`. Fails when the command succeeds, or the details are not the expected revision and the actual head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor_bound_to_branch_with_head"), envelope_with_document_head_precondition(stale_revision)].
do := [cmd(envelope)].
expect := [result == Err("app.precondition_failed"), details_expected == stale_revision, details_actual == head_of(bound_branch)].
```

#### AC-PER-704.2 — MCP host performs the same check before building the envelope

- **Criterion:** The MCP host returns `err:app.precondition_failed` for a `DocumentHead` precondition that does not match the head of the actor's bound branch, and builds no envelope. Fails when the host builds an envelope for such a precondition.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent_host_with_stale_precondition")].
do := [mcp_host_build_envelope(stale_precondition)].
expect := [host_result == Err("app.precondition_failed"), envelope_built == false].
```

### REQ-PER-705 — A revision's commit writes its moves, history and undo entries in order

- **Statement:** The commit of a revision writes a `RefUpdate` of reason `Commit` for each moved branch, appends its new objects before its `RefUpdate` records inside one batch closed by a `Commit`, and appends history entries for the documents it changed.
- **Priority:** must

#### AC-PER-705.1 — Commit `RefUpdate` records and undo entry

- **Criterion:** Each branch moved by a new revision gets a `RefUpdate` with reason `Commit` and `expected_old` equal to its previous head, and an undoable revision pushes at least one undo entry. Fails when a moved head has another reason or `expected_old`, or an undoable revision pushes no undo entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("command_moving_two_branches_undoable")].
do := [cmd(command)].
expect := [ref_update_reasons == ["Commit", "Commit"], expected_old_of_each_branch == previous_heads, undo_entries_pushed >= 1].
```

#### AC-PER-705.2 — Batch order: objects, then `RefUpdate` records, then `Commit`

- **Criterion:** The batch of a new revision appends its new objects first, then its `RefUpdate` records, and the adapter closes the batch with its `Commit`. Fails when a `RefUpdate` precedes an object of the batch or the batch is not closed by a `Commit`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("command_with_new_objects")].
do := [cmd(command)].
expect := [batch_record_order == ["objects", "ref_updates", "commit"]].
```

#### AC-PER-705.3 — One history entry per changed document, plus one for scope

- **Criterion:** After the batch, one history entry is appended for each document in `changes`, in the order of `changes`, and a change under the `ProjectScope` key also appends one `Project` history entry. Fails when a document in `changes` gets no entry, the entries are out of order, or a scope change appends no `Project` entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("command_changing_two_documents_and_scope")].
do := [cmd(command)].
expect := [history_entry_documents == documents_of_changes_in_order(), project_history_entries == 1].
```

### REQ-PER-706 — A branch load reads exactly the objects its head names

- **Statement:** `branch.load` reads the head revision, then its root, then its `Document` object, and loads only the revisions and document values that its history reads name.
- **Priority:** must

#### AC-PER-706.1 — Load requests and loaded value

- **Criterion:** `branch.load` of a branch issues `Load` requests for its head revision, then its `root`, then its `Document` object, and the loaded document value equals the document value of the head before the process ended. Fails when a request is missing or out of order, or the loaded value differs from the head's document value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch_with_head_before_process_end")].
do := [branch.load(branch)].
expect := [load_request_steps == ["Revision", "Root", "Document"], loaded_document_value == document_value_of_head_before_end()].
```

#### AC-PER-706.2 — Unload of an unused branch

- **Criterion:** `branch.unload` makes non-resident a branch that no actor has bound and no open session uses. Fails when `branch.unload` of such a branch leaves it resident.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("resident_branch_bound_to_no_actor_and_used_by_no_session")].
do := [branch.unload(branch)].
expect := [branch_resident == false].
```

#### AC-PER-706.3 — History ancestry read in rounds of at most 256 objects

- **Criterion:** For every `branch.load_history` request, the ancestry is read in rounds of at most 256 objects until the requested depth is loaded. Fails when a round reads more than 256 objects, or the loaded depth is neither the requested depth nor the full history.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, history_load_request,
        holds(array.all(read_rounds(H), R => array.count(objects_of_round(R)) =< 256))
        & holds(loaded_depth(H) == requested_depth(H) or history_exhausted(H))).
evidence := universal.
```

#### AC-PER-706.4 — `revision.load` reads one revision's document value

- **Criterion:** `revision.load` reads the document value of one revision and no other revision. Fails when it reads more than one revision or returns a value that differs from that revision's document value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("revision_with_document_value")].
do := [revision.load(revision)].
expect := [revisions_read == [revision], loaded_document_value == document_value_of(revision)].
```

### REQ-PER-707 — Count limits are enforced by their commands with their codes

- **Statement:** Each count limit of §11 is enforced by the command named in its row with the error code of that row, and the encoded `ProjectRoot` stays below the object size limit at the limit counts.
- **Priority:** must

#### AC-PER-707.1 — 256 branches per document

- **Criterion:** `branch.create` on a document that already holds 256 branches returns `err:branch.limit_exceeded`. Fails when a 257th branch is created or another code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_with_256_branches")].
do := [cmd:branch.create(document, new_name)].
expect := [result == Err("branch.limit_exceeded")].
```

#### AC-PER-707.2 — 8,192 branches per project

- **Criterion:** `branch.create` on a project that already holds 8,192 branches returns `err:branch.limit_exceeded`. Fails when an 8,193rd branch is created or another code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project_with_8192_branches")].
do := [cmd:branch.create(document, new_name)].
expect := [result == Err("branch.limit_exceeded")].
```

#### AC-PER-707.3 — 64 resident branches per project

- **Criterion:** `branch.load` of a 65th resident branch of a project returns `err:branch.limit_exceeded`. Fails when the 65th branch becomes resident or another code is returned.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project_with_64_resident_branches")].
do := [branch.load(one_more_branch)].
expect := [result == Err("branch.limit_exceeded")].
```

#### AC-PER-707.4 — 4,096 loaded revisions per project

- **Criterion:** `branch.load_history` or `revision.load` beyond 4,096 loaded revisions per project returns `err:revision.limit_exceeded`. Fails when a load beyond the bound succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project_with_4096_loaded_revisions")].
do := [branch.load_history(branch, depth), revision.load(one_more_revision)].
expect := [load_history_result == Err("revision.limit_exceeded"), revision_load_result == Err("revision.limit_exceeded")].
```

#### AC-PER-707.5 — Walk bound for fast-forward, merge and revert

- **Criterion:** `branch.fast_forward`, `branch.merge` and `revision.revert` return `err:branch.history_too_deep` when their walk exceeds `limit.per_dag_walk_max` (4,096) revisions. Fails when any of the three walks beyond the bound returns another result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("walk_longer_than_dag_walk_max")].
do := [cmd:branch.fast_forward(target, source, expected_head), cmd:branch.merge(target, source), cmd:revision.revert(revision)].
expect := [fast_forward_result == Err("branch.history_too_deep"), merge_result == Err("branch.history_too_deep"), revert_result == Err("branch.history_too_deep")].
```

#### AC-PER-707.6 — Encoded `ProjectRoot` below the object bound at the limit counts

- **Criterion:** The encoded `ProjectRoot` with 256 branches per document, 8,192 branches per project, 64 resident branches and 4,096 loaded revisions per project is below `limit.object_bytes_max`. Fails when that encoding is at least `limit.object_bytes_max` bytes.
- **Verification:** numerical
- **Class:** exact

```formal
statement := holds(encoded_project_root_bytes(limit_counts_max()) < limit.object_bytes_max).
evidence := concrete.
```

### REQ-PER-708 — Branch creation and deletion write exactly their records

- **Statement:** Creating a branch writes one `Registry` revision on the `project` branch and one `Create` head record, its grammar and limit checks apply, and an enclosing command is all or nothing; deleting a branch writes one `Registry` revision and one `Delete` head record, and refuses a bound, `main` or `project` branch.
- **Priority:** must

#### AC-PER-708.1 — Branch creation records

- **Criterion:** `branch.create` from a revision of the same document (by default the head of the actor's bound branch) adds the definition with one `Registry` revision on the `project` branch, consumes one branch id, and records the new head with a `RefUpdate` of reason `Create` equal to `from`. Fails when the definition is missing from that registry revision, no branch id is consumed, or the new head differs from `from`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document_with_bound_branch_head")].
do := [cmd:branch.create(document, new_name)].
expect := [registry_revision_kind == "Registry", registry_revision_moved == ["project"], branch_ids_consumed == 1, new_branch_head == from_revision(), from_revision() == head_of_bound_branch_before_when_from_omitted(), head_ref_update_reason == "Create"].
```

#### AC-PER-708.2 — Creation writes no document revision and passes grammar and limits

- **Criterion:** A successful `branch.create` writes no revision on any document branch and pushes no undo entry, and it succeeds only when its name satisfies the grammar of §4 and the limits of §11 hold. Fails when a document-branch revision or undo entry is written, or a name that fails the grammar or exceeds a limit succeeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_create_request,
        (holds(is_ok(cmd:branch.create(C))) => holds(document_branch_revisions_added(C) == 0 and undo_entries_added(C) == 0))
        & (holds(is_ok(cmd:branch.create(C))) => holds(branch_name_grammar_ok(name_of(C)) and branch_limits_hold(C)))).
evidence := universal.
```

#### AC-PER-708.3 — Failed creation inside an outer command changes nothing

- **Criterion:** When a branch creation inside an outer command fails on an existing name, the outer command returns `err:branch.name_exists`, its other effects do not happen, and the state is unchanged. Fails when the outer command returns another code, applies any other effect, or changes the state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("outer_command_creating_branch_on_existing_name")].
do := [outer_command()].
expect := [outer_result == Err("branch.name_exists"), other_effects_applied == 0, state_after_command == state_before_command].
```

#### AC-PER-708.4 — Delete removes definition and head

- **Criterion:** `branch.delete` removes the branch definition by a `Registry` revision and its head by a `RefUpdate` of reason `Delete`. Fails when the definition remains in the registry, the head remains, or the head is removed with another reason.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("deletable_branch")].
do := [cmd:branch.delete(document, branch)].
expect := [definition_present == false, registry_revision_kind == "Registry", head_ref_update_reason == "Delete", head_present == false].
```

#### AC-PER-708.5 — Delete refusals for bound, `main` and `project` branches

- **Criterion:** `branch.delete` of a branch bound by an actor returns `err:branch.in_use`, and of `main` or `project` returns `err:branch.default_protected`. Fails when such a delete succeeds or returns the other code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("bound_branch_main_and_project_branch")].
do := [cmd:branch.delete(document, bound_branch), cmd:branch.delete(document, main_branch), cmd:branch.delete(project, project_branch)].
expect := [bound_delete_result == Err("branch.in_use"), main_delete_result == Err("branch.default_protected"), project_delete_result == Err("branch.default_protected")].
```

#### AC-PER-708.6 — Revisions of a deleted branch remain in the DAG

- **Criterion:** After `branch.delete`, the revisions of the deleted branch remain in the DAG until compaction decides they are unreachable. Fails when a revision of the deleted branch is removed by the delete.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch_with_revisions")].
do := [cmd:branch.delete(document, branch)].
expect := [revisions_of_deleted_branch_in_dag == true].
```

### REQ-PER-709 — Session data is rebuilt on open and never stored

- **Statement:** Heads in the session are rebuilt from the `RefUpdate` scan on open, and undo cursors, the revision index and resident values are never written to the store and are rebuilt or reloaded on open.
- **Priority:** must

#### AC-PER-709.1 — Heads rebuilt from the `RefUpdate` scan

- **Criterion:** On open, the `heads` map of the persistence session equals the heads named by the `RefUpdate` records of the store. Fails when the rebuilt heads differ from the scan of the `RefUpdate` records.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store_with_ref_updates")].
do := [open_project()].
expect := [heads_in_session == heads_from_ref_update_scan()].
```

#### AC-PER-709.2 — Session data never stored, rebuilt on open

- **Criterion:** Undo cursors, the revision index and resident values are never written to the store, and an open rebuilds or reloads each of them. Fails when a store record holds any of them, or an open leaves any of them unbuilt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("session_with_undo_cursors_revision_index_and_resident_values")].
do := [save_project(), open_project()].
expect := [store_records_of_session_data == 0, undo_cursors_rebuilt_on_open == true, revision_index_rebuilt_on_open == true, resident_values_reloaded_on_open == true].
```

### REQ-PER-710 — Agent sessions write only their own branches, and revisions name their actor

- **Statement:** An agent session writes only to branches it owns, an unauthorized write learns only `err:permission.denied`, and every revision records the actor and replica of the change that made it.
- **Priority:** must

#### AC-PER-710.1 — Agent write to a branch it does not own

- **Criterion:** A write by an agent session to a branch it owns succeeds, and a write to a branch it does not own returns `err:permission.denied`, since authorization runs before the ownership check. Fails when a write to an owned branch is refused, or a write to a branch it does not own succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent_session_owning_branch_a_not_b")].
do := [document_edit_on(branch_a), document_edit_on(branch_b)].
expect := [write_to_owned_branch_result == Ok(), write_to_other_branch_result == Err("permission.denied")].
```

#### AC-PER-710.2 — Revision records actor and replica

- **Criterion:** Each revision records the actor and the replica of the change that made it. Fails when a revision carries an actor or replica other than those of its command's envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent_edit_with_actor_and_replica")].
do := [cmd(agent_edit)].
expect := [revision_actor == envelope_actor, revision_replica == envelope_replica].
```

### TEST-PER-708 — Static checks of records and names
- **Verifies:** AC-PER-703.1, AC-PER-033.7, AC-PER-036.7
- **Method:** static-analysis

### TEST-PER-709 — Property suite of revisions and branches
- **Verifies:** AC-PER-703.2, AC-PER-703.3, AC-PER-703.4, AC-PER-703.5, AC-PER-706.3, AC-PER-708.2, AC-PER-030.2, AC-PER-032.2, AC-PER-032.3, AC-PER-032.5, AC-PER-033.3, AC-PER-033.4, AC-PER-033.5, AC-PER-033.6, AC-PER-034.6, AC-PER-031.4
- **Method:** property

### TEST-PER-710 — Precondition and commit suite
- **Verifies:** AC-PER-704.1, AC-PER-704.2, AC-PER-705.1, AC-PER-705.2, AC-PER-705.3
- **Method:** integration

### TEST-PER-711 — Residency, limits, lifecycle and session suite
- **Verifies:** AC-PER-706.1, AC-PER-706.2, AC-PER-706.4, AC-PER-707.1, AC-PER-707.2, AC-PER-707.3, AC-PER-707.4, AC-PER-707.5, AC-PER-708.1, AC-PER-708.3, AC-PER-708.4, AC-PER-708.5, AC-PER-708.6, AC-PER-709.1, AC-PER-709.2, AC-PER-710.1, AC-PER-710.2
- **Method:** integration

### TEST-PER-712 — Additions to existing requirements, integration
- **Verifies:** AC-PER-034.12, AC-PER-030.3, AC-PER-032.4, AC-PER-034.4, AC-PER-034.5, AC-PER-034.7, AC-PER-034.8, AC-PER-034.9, AC-PER-034.10, AC-PER-034.11, AC-PER-035.2, AC-PER-036.2, AC-PER-036.3, AC-PER-036.4, AC-PER-036.5, AC-PER-036.6
- **Method:** integration

### TEST-PER-713 — Object bound at the limit counts
- **Verifies:** AC-PER-707.6
- **Method:** numerical

## 13. Invariants

### INV-PER-004 — The working document equals the head's document entry

- **Statement:** For every open document `D` and every actor `a` with a binding for `D`, the value of `D` in the view of `a` equals the object named by `documents[D]` in the root of the head of `a`'s bound branch, in every state after a transition; for the session's human actor this is the working value. For the `project` branch, the working scope and registry equal those of its head's root after every registry revision.
- **Verification:** property

```formal
statement := all(S, transition_state,
        (all(D, document_id, all(A, actor_id,
            holds(array.any(open_documents(S), Same(D)) and binding_exists(S, A, D))
            => holds(value_of(view(S, A), D) == document_named_by(root_of(head_of(binding(S, A, D))), D)))))
        & (holds(last_revision_kind(S) == Registry())
            => holds(working_scope_and_registry(S) == scope_and_registry(root_of(head_of(project_branch(S))))))).
evidence := universal.
```

### INV-PER-005 — Heads name existing revisions that moved them

- **Statement:** For every branch, `head` names a revision that exists in the store or in the same append batch. The head of a branch created by `branch.create` is its `from` revision; for every other head, the revision's `moved` list names that branch.
- **Verification:** property

```formal
statement := all(B, branch_id,
        holds(revision_exists_in_store_or_batch(head(B)))
        & (holds(created_by_branch_create(B)) => holds(head(B) == from_revision(B)))
        & (holds((\+ created_by_branch_create(B)))
            => holds(array.any(moved(revision_of_head(B)), Same(B))))).
evidence := universal.
```

### INV-PER-006 — A revision's root is complete

- **Statement:** For every revision, `root` names a `ProjectRoot` whose `documents`, scope and registry describe the whole working state after the command, and `pre_root` names the state before it, so that the revision alone (with its `inputs`) determines the state it represents.
- **Verification:** property

```formal
statement := all(R, revision,
        holds(root(R) == project_root.hash(state_after_command(R), project(R))
            and pre_root(R) == project_root.hash(state_before_command(R), project(R)))).
evidence := universal.
```

## 14. Errors

The `err:branch.*` and `err:revision.*` codes raised here are defined in `errors.md` and named in the sections that raise them.

## 15. Security considerations

- Branch ownership is the agent boundary: an agent session can write only to branches it owns and to no other branch
  (MCP REQ-MCP-027). PER enforces the ownership check on every write (`checked_out_by_agent`, `owner`). Authorization runs
  before these checks, so an unauthorized caller learns only `err:permission.denied` (contracts R2.3).
- Revisions carry the actor and replica of every change, which is the audit trail for agent edits (MCP audit).
- `command` bytes can contain user text (names, messages). They are validated on replay, and the replay never
  executes anything outside the command system (`replay-determinism.md`).
[checks: PC-C4-54, AC-PER-710.1, AC-PER-710.2]

## 16. Testing

TEST-PER-030 to TEST-PER-036 and TEST-PER-108, TEST-PER-109 in `tests.md`.

## 17. Acceptance criteria

REQ-PER-030 to REQ-PER-036, REQ-PER-108 and REQ-PER-109 (§2 to §10); INV-PER-004 to INV-PER-006 (§13).

## References

- Git's object model for the DAG and refs (parents, refs as named pointers), https://git-scm.com/book/en/v2/Git-Internals-Git-Objects
- Fast-forward definition, https://git-scm.com/docs/git-merge#_fast_forward_merge
