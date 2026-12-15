# Eidos variation sets

Owner: SYN. Specifies `VariationSet`: a family of related assets generated from one generator instance, with controlled
variation of named parameters, locked parameters and art direction shared by every member. Brief §6 requires "generating
families of related assets with controlled variation and shared artistic characteristics".

## 1. Model

A variation set is a deterministic function from a member index `k` in `0..count` to a generator instance configuration.
Members are not stored. A member becomes an authored `GeneratorInstance` only when it is materialized (`commands.md`,
`cmd:variation.materialize`). Until then it exists only as its computed configuration and, when generated, as a derived output
under its run key (`instances-and-versioning.md` §5).

```rust
/// A family of related generator outputs. Prefix vst_ (data-model/prefixes.md).
pub struct VariationSet {
    pub id: Id<VariationSet>,
    pub name: SmolStr,                                     // unique in the document; [a-z0-9][a-z0-9._-]*, 1..=64 bytes
    pub base: Id<GeneratorInstance>,                       // the instance whose generator version and overrides are the base
    pub count: u32,                                        // members, 1..=MAX_VARIATION_MEMBERS (64)
    pub base_seed: Seed,                                   // root of every member seed and sample stream
    pub varied: OrdMap<SmolStr, ParamDistribution>,        // varied parameters; at most MAX_VARIED_PARAMS (32)
    pub locked: OrdSet<SmolStr>,                           // parameters held at the base value for every member
}

pub const MAX_VARIATION_MEMBERS: u32 = 64;
pub const MAX_VARIED_PARAMS: usize = 32;
pub const MAX_PARAM_NAME_BYTES: usize = 40;

/// How one parameter varies across members. Each variant's value type is the parameter's declared type.
pub enum ParamDistribution {
    /// Real-valued scalar or Real parameter: value = lo + (hi - lo) * u, u in [0, 1). lo <= hi, both finite and in range.
    UniformReal { lo: GenValue, hi: GenValue },
    /// Int parameter: value = lo + floor(u * (hi - lo + 1)), clamped to hi. lo <= hi, both in the parameter's range.
    UniformInt { lo: i64, hi: i64 },
    /// Any parameter type: one value of the list is chosen, index = floor(u * n), clamped to n - 1. 1 <= n <= 64.
    Choice { values: Vec<GenValue> },
    /// Bool parameter: value = (u < p_true). p_true in [0, 1].
    Bool { p_true: f64 },
}
```

Shared art direction. Every member is evaluated with the document's art direction (`instances-and-versioning.md` §5). Members
therefore share palette, ramps, materials, projection and pixel rules by construction; no distribution can vary them, because
art direction is not a generator parameter. A variation set has no art-direction field.

Shared characteristics beyond art direction are the locked parameters and the base instance's overrides for parameters that
are neither varied nor locked. Those are inherited by every member unchanged.

## 2. Validation

A variation set is valid when all of the following hold. The commands check them before storing (`commands.md`).

| Rule | Statement | Error |
|---|---|---|
| V1 | `1 <= count <= 64` | `err:variation.invalid_count` |
| V2 | `base` exists and its version is pinned to a valid version | `err:generator.instance_not_found` |
| V3 | every key of `varied` and `locked` is a declared parameter of the base version | `err:generator.unknown_name` |
| V4 | no name is both varied and locked | `err:variation.locked_param` |
| V5 | `varied` has at most 32 entries; every name is at most 40 bytes | `err:variation.too_many_varied`, `err:variation.name_too_long` |
| V6 | each distribution's types and bounds match its parameter (`ParamDistribution` comments; `lo`, `hi`, values in range; finite; `lo <= hi`; Choice non-empty and at most 64) | `err:variation.invalid_distribution` |
| V7 | `name` is unique in the document | `err:variation.name_taken` |

Locked parameters must not appear in `varied` (V4). A parameter that is neither is taken from the base instance's overrides, or from
the version default when the base does not override it.

## 3. Member configuration

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.variation_count_min` | `1` | members | `AC-SYN-025.1` |
| `limit.variation_count_max` | `64` | members | `AC-SYN-025.1` |
| `limit.variation_varied_max` | `32` | parameters | `AC-SYN-025.1` |
| `limit.variation_param_name_bytes_max` | `40` | bytes | `AC-SYN-025.1` |
| `limit.variation_members_range_max` | `64` | members | `REQ-SYN-026` |

The first four rows are rules V1 and V5 of section 2; the last is the 64-member window of `qry:variation.members`.


Let `base_version` be the base instance's pinned version and `B = effective(base, base_version)` the base's effective parameters
(`instances-and-versioning.md` §3.3). For member `k` in `0..count`:

```rust
pub struct VariationMember {
    pub index: u32,                                        // k
    pub overrides: OrdMap<SmolStr, GenValue>,              // complete overrides of the member instance
    pub seed: Seed,                                        // the member instance seed
}

/// A member as the document shows it: its configuration and the instance that already holds it, if any (§5).
pub struct VariationMemberStatus {
    pub member: VariationMember,
    pub materialized: Option<Id<GeneratorInstance>>,
}

pub fn member(set: &VariationSet, base: &GeneratorInstance, version: &GeneratorVersion, k: u32)
    -> Result<VariationMember, GenError>;
```

3.1 **Sampling streams.** For each varied parameter `p`, the sample seed is

```
sample_seed(p) = base_seed.derive(&StreamKey::new("variation.sample." + p'))
```

where `p'` is `p` with every `_` replaced by `-`. The key is at most 17 + 40 = 57 bytes and matches the stream grammar
(`seeds-and-keys.md` §2.1). The sample is `u = draw_unit_f64(sample_seed(p), k)`, the draw index being the member index. Each
parameter therefore has its own stream: adding or removing a varied parameter does not change another parameter's samples.

3.2 **Value.** The value of `p` for member `k` is determined by its distribution applied to `u`:

| Distribution | Value |
|---|---|
| `UniformReal { lo, hi }` | `lo + (hi - lo) * u` in f64, with each operation correctly rounded (`contracts.md` §10); the result is clamped to `[lo, hi]` |
| `UniformInt { lo, hi }` | With `span = hi − lo + 1` computed as i128 (exact for every i64 pair), `offset = min(span − 1, floor(u · span))` with the product in f64 and the floor converted to i128, the value is `lo + offset` as i128, which lies in `[lo, hi]` and converts to i64 |
| `Choice { values }` | `values[min(n - 1, floor(u * n))]` with `n = values.len()` |
| `Bool { p_true }` | `u < p_true` |

3.3 **Overrides.** `overrides(k)` is: for each locked parameter and each non-varied parameter present in the base overrides, the
base value; for each varied parameter, its sampled value. Parameters absent from both take the version default.

3.4 **Member seed.** `seed(k) = base_seed.derive(&StreamKey::new("variation.member." + decimal(k)))`. This is the instance seed of
member `k` (`seeds-and-keys.md` §6). Two members therefore differ in their random geometry even when every parameter is locked.

3.5 **Determinism.** `member(set, base, version, k)` is a pure function of the set, the base instance, its version and `k`.
Member `k` does not depend on `count` (adding members never changes existing ones), and it does not depend on the order of
`varied` beyond its own key.

## 4. Evaluation of a set

`cmd:variation.generate` requests one `GeneratorEval` job per member, with the request of `instances-and-versioning.md` §5 built from
`member(set, base, version, k)` and the document's art direction. Results are stored in the derived store under their run keys.
Members with identical inputs share output, as stated in `instances-and-versioning.md` §5.

Member outputs carry no ids of their own. When a member is materialized, its entities receive derived ids through the
materialized instance id (`seeds-and-keys.md` §5).

## 5. Materialization

`cmd:variation.materialize` takes a list of member indices and creates one `GeneratorInstance` per index:

- `generator` = the base's generator; `version` = the base's pinned version;
- `overrides` = `member(set, base, version, k).overrides`; `seed` = `member(...).seed`;
- `label` = the set name followed by `-` and the index in decimal, truncated to 64 bytes.

V8 **No duplicate materialization.** A member is materialized when the document holds an instance with the same generator, the same
version, equal `overrides` and the same `seed` as `member(set, base, version, k)`. Such a member is refused with
`err:variation.already_materialized` (details `index`, `instance`: the existing instance). The check is made for every index of the
list before any instance is created, so a refused list creates nothing. The query `qry:variation.member` reports the existing instance
as `VariationMemberStatus::materialized`, computed in the same way, so the variation panel shows the same state.

Materialization creates new authored instances with ids allocated by the standard authored-id rule (contracts §6.2). It is undoable
as one transaction. The set itself is not changed by materialization.

## 6. Errors

| Code | Meaning | Details keys |
|---|---|---|
| `err:variation.not_found` | No variation set has the id | `id` |
| `err:variation.name_taken` | The name is already used by a set in the document | `name` |
| `err:variation.invalid_count` | `count` is outside `1..=64` | `count` |
| `err:variation.locked_param` | A parameter is both varied and locked | `param` |
| `err:variation.too_many_varied` | More than 32 varied parameters | `count` |
| `err:variation.name_too_long` | A parameter name exceeds 40 bytes | `param` |
| `err:variation.invalid_distribution` | A distribution does not match its parameter's type, range or shape | `param`, `reason` |
| `err:variation.member_out_of_range` | A member index is not in `0..count` | `index`, `count` |
| `err:variation.already_materialized` | The member is already held by an instance of the document (V8) | `index`, `instance` |

## 7. Requirements and tests

REQ-SYN-025 to REQ-SYN-027 in `requirements-runtime.md`. Commands and queries in `commands.md`.
