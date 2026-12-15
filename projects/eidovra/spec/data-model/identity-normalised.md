# Id-normalised content hash

Owner: DATA. Decision: ADR-0221. Requirement: REQ-DATA-036. Consumer: MCP (`mcp/agent-sessions.md` §7.2, AC-MCP-043.2), which
compares a replayed branch with the branch it replays. Crate: `eidovra-data`.

Two runs of the same command list from different replicas allocate different authored ids (`identity.md` §4.1: the replica is
part of every authored id). Their `ContentHash` values therefore differ although their content is the same up to those ids.
The id-normalised content hash is the hash that ignores exactly that difference, under the id-remapping rule of §2, and ignores
nothing else except the metadata timestamps of §1.

## 1. The type

### type:NormalisedContentHash — Content hash that ignores the ids allocated from one replica

- **Owner:** DATA

```rust
/// 32 bytes. Text form: 64 lowercase hexadecimal characters, as `ContentHash`. A distinct type, so a normalised hash is never
/// compared with an object-store hash (which keys objects by their exact bytes).
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct NormalisedContentHash(pub [u8; 32]);

impl NormalisedContentHash {
    /// The hash of the content of `project` in `state`, with every authored id of `replica` replaced under §2.
    /// Pure. Errors: `ModelError::ProjectNotFound` (`err:project.not_found`) when `project` is not a key of `state.projects`.
    /// Complexity: O(S log S + B * K) for S session ids occurring in the content and B baked nodes, K the number of
    /// entity types of prefixes.md §1 that derive ids from a key (§2 step 3).
    pub fn of(state: &ProjectState, project: Id<Project>, replica: ReplicaId)
        -> Result<NormalisedContentHash, ModelError>;
}
```

**The hashed content (the input).** The logical value (not the stored form) of: the `Project` of `project`, including its
`libraries`, `art_direction`, `export_profiles` and its `documents` map with every `Document`
(`project-document.md` §2), in the declaration order of those types. These values are excluded: `ProjectState::id_counters`,
`ProjectState::branches`, the pin list of PER's root, the derived `outgoing` set and the `AssetLocator`. Excluding the counters is
required: after a replay from a new replica the counter of the new replica equals the number of ids it allocated, and the original
replica's entry is unrelated to it. Every `Timestamp` field of the content (`Project::created_at`, `DocumentMetadata::created_at`
and `modified_at`, and any `Timestamp` an owner stores in a value) is replaced by `Timestamp(0)`, because a timestamp is metadata
that comes from the clock of the writer and never from the command (contracts §8).

## 2. The id-remapping rule

Let `R` be the `replica` argument. A **session id** is an authored id whose replica field equals `R`, of any entity type, that
occurs anywhere in the hashed content: as a map key, as a field value, inside a `DerivationKey`, or inside a `Provenance`.

1. **Rank.** Let `c_0 < c_1 < ... < c_(n-1)` be the distinct counters of the session ids, ascending. The rank of a session id is
   the index `k` of its counter in that sequence. Counters are global to the replica (`identity.md` §4.1), so the rank is one
   sequence across all entity types. A replay of the same command list from a new replica allocates the same number of ids in
   the same order, so the ids that survive in the content have the same ranks as in the original.
2. **Normalised authored id.** The session id of rank `k` becomes the 128-bit value `N(k) = 2^63 + k` (bit 127 is 0, the replica
   field is 0, bit 63 of the counter is 1, the low bits hold `k`). No valid id has this layout: replica 0 is reserved for the
   built-in generator ids, whose counters are at most `NATIVE_ID_COUNTER_MAX` (`identity.md` §1.2), so `N(k)` collides with no
   id of the content and with no other normalised id.
3. **Derived ids under a session root.** For every node whose provenance is `Baked { key, .. }` and whose `key.root` is a session
   id or contains one, let `key'` be `key` with the root id replaced by its normalised id. For every entity type `T` of
   `prefixes.md` §1 that implements `IdKind` and has an id derived from a key in the content (the types named by
   `_interfaces.md` row "`IdKind::PREFIX` use in derivation": `Node`, `Bone`, `Socket`, `Collider`, `Constraint`), the derived id
   `Id::<T>::derived(&key)` is replaced by `Id::<T>::derived(&key')`. The same is done for every `DerivationKey` that is a key
   of a map in the content (for example `Scene::overrides`): the derived ids that name its members are recomputed from the
   normalised key. A derived id whose key contains no session id is not changed.
4. **Every other id** is kept.
5. **Encoding.** The content is encoded with the canonical binary rules of `serialization.md` §2, with the substituted ids, and
   with one change: every `OrdMap` and `OrdSet` whose key is an id or a `DerivationKey` is sorted again by the bytes of the
   substituted key before it is encoded, because substitution changes the order of the keys and §2 of `serialization.md`
   requires strictly ascending keys. Positional sequences (`Vec`, `Node::children`) keep their order.
6. **Hash.** `NormalisedContentHash = blake3::derive_key("eidovra.normalised-content.v1", bytes)`, the 32-byte output of BLAKE3
   derive-key mode with that context string and the bytes of step 5 as key material. The context separates this hash from
   `ContentHash::of`, so a normalised hash never equals the object-store hash of any object.

When `R` has allocated no id that occurs in the content, step 1 gives `n = 0`, no id is changed, and the result differs from
`ContentHash` only through the excluded fields, the zeroed timestamps and the context string.

## 3. Properties

- Equal under replay: if a command list `L` applied to state `S0` from replica `R1` gives `S1`, and the same `L` applied to `S0`
  from replica `R2` (with no id of `R2` in `S0`) gives `S2`, then `of(S1, p, R1) == of(S2, p, R2)`.
- Sensitive to content: any change of a name, a component payload, a transform, a reference between entities, or the identity
  of an id that is not a session id changes the hash. Two contents that differ only in which entity a session id names (a
  swapped reference) have different hashes, because the rank of each session id is kept in the encoded position.
- Not a replacement for `ContentHash`: PER's revisions, branch heads and the object store use the exact hashes of
  `serialization.md` §4 only (ADR-0861). The normalised hash is never stored.

### REQ-DATA-036 — An id-normalised content hash makes replays from another replica comparable

- **Statement:** DATA defines `NormalisedContentHash::of(state, project, replica)` by the input of §1 and the remapping rule of §2. It is equal for two states that differ only by the replica of the ids a replayed command list allocated and by timestamps, and different for any other difference of content. MCP cites it for replay equality (AC-MCP-043.2).
- **Priority:** must

#### AC-DATA-036.1 — Replay from another replica gives an equal hash

- **Criterion:** For 10,000 generated command lists of 1 to 50 commands over the `asset`, `node` and `component` namespaces (including bake of generator-instance nodes and deletes), applied to one generated base state from replica `R1` and from a replica `R2 ≠ R1` with `R2` unused in the base, the two results have equal `NormalisedContentHash` values in 100% of cases, while their `ContentHash` values of the project differ in every case in which the list allocated at least one id.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, replay_case,
        holds(normalised_content_hash(data.replay(C, data.first_replica()))
            == normalised_content_hash(data.replay(C, data.second_replica(C))))
        & (holds(data.allocates_id(C))
            => holds(content_hash(data.replay(C, data.first_replica()))
                \== content_hash(data.replay(C, data.second_replica(C)))))).
evidence := sampled(gen.ReplayCase, 10000).
```

#### AC-DATA-036.2 — Content differences are detected

- **Criterion:** For 10,000 generated pairs of states from one command list, one of which is changed by exactly one of: a rename of one asset or node, a changed component payload value, a changed transform component, a node moved to another parent, a reference field redirected to another existing entity (including between two session ids), or a changed id that is not a session id, the two `NormalisedContentHash` values differ in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_pair_case,
        holds(data.single_listed_change(P))
        => holds(normalised_content_hash(data.pair_state_a(P)) \== normalised_content_hash(data.pair_state_b(P)))).
evidence := sampled(gen.StatePairOneChange, 10000).
```

#### AC-DATA-036.3 — Timestamps and counters are ignored, nothing else

- **Criterion:** For 1,000 generated states, changing only `Project::created_at`, `DocumentMetadata::created_at` or `modified_at`, or the value of any entry of `id_counters`, leaves the hash unchanged; changing any other field of the hashed content changes it, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, field_edit_case,
        (holds(data.is_ignored_edit(C))
            => holds(normalised_content_hash(data.edited_state(C)) == normalised_content_hash(data.base_state(C))))
        & (holds(data.is_hashed_edit(C))
            => holds(normalised_content_hash(data.edited_state(C)) \== normalised_content_hash(data.base_state(C))))).
evidence := sampled(gen.FieldEdit, 1000).
```

#### AC-DATA-036.4 — Conformance vectors

- **Criterion:** For 20 fixed states with fixed replicas and their stored 32-byte hashes (including a state with no session id, one with 100 session ids, one with a baked node under a session-allocated generator instance, and one with a `Scene::overrides` key rooted at a session-allocated scatter rule), `NormalisedContentHash::of` equals the stored value on native x86-64, native aarch64 and wasm32 in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("normalised-hash-vectors", 20), fixture("no-session-id"), fixture("100-session-ids"),
    fixture("baked-node-under-session-generator"), fixture("scene-override-under-session-scatter-rule")].
reference := stored_hashes(32).
expect := [normalised_content_hash(each(given), "native_x86_64") == reference(each(given)),
    normalised_content_hash(each(given), "native_aarch64") == reference(each(given)),
    normalised_content_hash(each(given), "wasm32") == reference(each(given))].
```

## Testing requirements

TEST-DATA-044 in `tests.md`.
