# Seeds and stream derivation

Owner: ARCH (crate `eidovra-seed`). Subsystem index: [index.md](index.md). Binding background: contracts
§12, §10 rule 2. Decision: [ADR-0103](../decisions/ADR-0103.md) (derive-key reading), [ADR-0012](../decisions/ADR-0012.md).

All randomness in the core comes from a `Seed` and a counter. There is no RNG state: any value can be
recomputed from `(seed, index)`.

### type:Seed

- **Owner:** ARCH

```rust
pub struct Seed(pub u64);
```

### type:StreamKey

- **Owner:** ARCH

```rust
pub struct StreamKey(SmolStr);   // validated: 1..=256 bytes, UTF-8, no NUL byte

impl StreamKey {
    pub fn new(text: &str) -> Result<StreamKey, SeedError>;   // err:app.invalid_stream_key
    pub fn as_str(&self) -> &str;
}
```

## 0. Canonical stream-key rules (review WG-6849; every other file refers here)

1. **Grammar.** A `StreamKey` is valid when it is 1 to 256 bytes of UTF-8 with no NUL byte, and for no other reason (`StreamKey::new`). No owner narrows or widens this grammar. The stricter grammars of other types (`SemanticKey`, `ActorId`, `TimerKey`, explicit scatter stream names, `[a-z0-9][a-z0-9._-]{0,63}`) are the grammars of those types, not of a stream key; a value of such a type is used as one segment of a key.
2. **Composition.** A key an owner builds from parts is the segments joined by `.` (a full stop), in the order the owner states, with every integer written in decimal with a leading `-` for a negative value and no other sign or padding (`tile.-1.2`). The separator is never `/`, `:` or `#` inside a key an owner composes; an owner that writes a different separator is amended to this rule. A key of 257 or more bytes after composition is `err:app.invalid_stream_key`.
3. **Reuse.** Two random operations that use the same key from the same seed draw the same values. That is deterministic and never an error in itself. A scope whose operations must be statistically independent declares a uniqueness policy and refuses a repeated key there: the image-domain graph check (`err:generator.duplicate_stream`, `synthesis/procedural/model.md` section 4) and the scatter rule table (`err:scatter.stream_key_taken`, `environments/scatter.md`) are such scopes. The semantic nodes of `synthesis/semantics/seeds-and-keys.md` section 2.3 declare none, so reuse there is the author's choice.
4. **Per-pixel and per-cell draws** take a stream name, never a bare integer. The stream seed is `S = Seed(0).derive(StreamKey(stream))` (or the scope's seed in place of `Seed(0)`), and the draw is `hash3(S, x, y)` of `synthesis/nodes/noise-pattern-material.md` section 1.1, so a draw has one formula whichever owner writes it.

## 1. Functions

```rust
pub const SEED_DERIVE_CONTEXT: &str = "eidovra.seed.v1";

impl Seed {
    /// Stream derivation (ADR-0103).
    pub fn derive(self, key: &StreamKey) -> Seed {
        let mut h = blake3::Hasher::new_derive_key(SEED_DERIVE_CONTEXT);
        h.update(&self.0.to_le_bytes());     // 8 bytes
        h.update(key.as_str().as_bytes());   // variable length, last
        let out = h.finalize();              // 32 bytes
        let mut b = [0u8; 8];
        b.copy_from_slice(&out.as_bytes()[..8]);
        Seed(u64::from_le_bytes(b))
    }
}

/// SplitMix64 finalizer over seed + index * golden ratio (contracts §12).
pub fn draw_u64(seed: Seed, index: u64) -> u64 {
    let mut z = seed.0.wrapping_add(index.wrapping_mul(0x9E37_79B9_7F4A_7C15));
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

/// Uniform in [0, 1) with 53 random bits: exact, because 2^-53 is a power of two.
pub fn draw_unit_f64(seed: Seed, index: u64) -> f64 {
    (draw_u64(seed, index) >> 11) as f64 * (1.0_f64 / 9_007_199_254_740_992.0)
}
```

Notes on the functions:

- `blake3::Hasher::new_derive_key(context)` is the derive-key mode of the BLAKE3 crate (BLAKE3 documentation,
  reference in §6). The context string is a constant and is never built from input.
- The derive step uses no hash of the key length; the key is last so that the 8-byte seed prefix
  makes the input unambiguous.
- `draw_unit_f64` multiplies by `2^-53` written as a decimal literal of an exact power of two, so the
  result is exact for every input.
- Only `wrapping_*` arithmetic is used; the shifts are of `u64`, which cannot overflow.

`StreamKey` has a private field (ADR-0112). `StreamKey::new` is the only constructor, so every key in the
core is valid. `contracts.md` §12 writes the field as public; ADR-0112 supersedes that visibility.

`Seed::derive` is the only derivation; generators never hash seeds themselves. A generator obtains a
sub-seed for each part by its semantic key (`seed.derive(&StreamKey::new("leg.front.left")?)`), so
adding one part does not shift the values of others (contracts §12).

## 2. Errors

### type:SeedError

- **Owner:** ARCH

```rust
pub enum SeedError {
    InvalidKey { len: usize },   // err:app.invalid_stream_key, details: len
}
```

| Code | Condition | Details keys |
|---|---|---|
| `err:app.invalid_stream_key` | empty, longer than 256 bytes, or containing NUL | `len` |

## 3. Serialization

`Seed` serializes in JSON as a decimal string (commands.md J5). `StreamKey` serializes as its text.

## 4. Requirements

### REQ-ARCH-100 — Stream derivation matches the specification
- **Statement:** `Seed::derive` computes exactly the algorithm of §1, and is stable across platforms.
- **Priority:** must

#### AC-ARCH-100.1 — Reference vectors
- **Criterion:** `Seed::derive` on the 20 reference (seed, key) pairs in `crates/eidovra-seed/tests/vectors.rs` equals the committed values. The pairs are the four seeds `Seed(0)`, `Seed(1)`, `Seed(2^32)` and `Seed(u64::MAX)` each with the five keys `"a"`, `"b"`, `"ab"`, `"leg.front.left"` and `"é"`. The committed values were computed by the official BLAKE3 reference implementation's derive-key mode (BLAKE3-team/BLAKE3 test vectors for the hash core) and checked against a second implementation of §1 written in another language (a Python script using the official BLAKE3 Python bindings). Zero mismatches.
- **Verification:** conformance (TEST-ARCH-100)
- **Class:** exact

```test
kind := conformance.
given := [seed_key_pairs([Seed(0), Seed(1), Seed(4294967296), Seed(18446744073709551615)], ["a", "b", "ab", "leg.front.left", "é"])].
reference := committed_values("crates/eidovra-seed/tests/vectors.rs").
tolerance := exact.
expect := [mismatches == 0, second_implementation_mismatches == 0].
```

#### AC-ARCH-100.2 — Independence of keys
- **Criterion:** For 10 000 random seeds, the derived seeds for the keys `"a"`, `"b"` and `"ab"` are pairwise distinct. Zero collisions.
- **Verification:** property (TEST-ARCH-101)
- **Class:** exact

```formal
statement := all(S, seed,
        holds(seed.derive(S, "a") \== seed.derive(S, "b")
              and seed.derive(S, "a") \== seed.derive(S, "ab")
              and seed.derive(S, "b") \== seed.derive(S, "ab"))).
evidence := sampled(gen.Seed, 10000).
```

### REQ-ARCH-101 — Counter draws are exact and in range
- **Statement:** `draw_u64` equals the SplitMix64 finalizer of §1, and `draw_unit_f64` returns a value in `[0, 1)` equal to `(draw_u64 >> 11) * 2^-53`.
- **Priority:** must

#### AC-ARCH-101.1 — Range and formula
- **Criterion:** For 1 000 000 random (seed, index) pairs, `0 <= draw_unit_f64 < 1` and the value equals `(draw_u64 >> 11) as f64 / 2^53` bit-for-bit. Zero violations.
- **Verification:** property (TEST-ARCH-101)
- **Class:** exact

```formal
statement := all(P, seed_index,
        holds(0.0 =< seed.draw_unit_f64(seed(P), index(P))
              and seed.draw_unit_f64(seed(P), index(P)) < 1.0
              and seed.draw_unit_f64(seed(P), index(P))
                  == f64.of_u64(u64.shift_right(seed.draw_u64(seed(P), index(P)), 11)) / 9007199254740992.0)).
evidence := sampled(gen.SeedIndex, 1000000).
```

#### AC-ARCH-101.2 — Published SplitMix64 outputs
- **Criterion:** For seed 0, `draw_u64(Seed(0), i)` for `i` in `1..=16` equals the first 16 outputs of the SplitMix64 generator of Steele, Lea and Flood started from state 0, where output `k` (1-based) is the finalizer applied to the state `k * 0x9E37_79B9_7F4A_7C15`. The generator adds gamma before mixing, and `draw_u64` multiplies the index by gamma before mixing, so index `k` gives output `k`. For index 0 the function returns `0`, which is the finalizer of 0 and is not an output of the generator; this is stated, not hidden. Zero mismatches over the 16 indices.
- **Verification:** conformance (TEST-ARCH-102)
- **Class:** exact

```test
kind := conformance.
given := [Seed(0), index_range(1, 16)].
reference := splitmix64_outputs(0, 16).
tolerance := exact.
expect := [mismatches == 0, seed.draw_u64(Seed(0), 0) == 0].
```

## 5. Invariants

### INV-ARCH-013 — No hidden randomness
- **Statement:** No function in the core obtains random bits other than through `draw_u64` and `Seed::derive` (contracts §12).
- **Verification:** static-analysis (ARCH-LINT-006 in [archlint.md](archlint.md))

```formal
statement := all(F, core_function,
        holds(array.subset(random_bit_sources(F), ["seed.draw_u64", "seed.derive"]))).
evidence := static("ARCH-LINT-006").
```

## 6. References

- BLAKE3 specification and derive-key mode: https://github.com/BLAKE3-team/BLAKE3 ; Rust API `blake3::Hasher::new_derive_key` and `derive_key` (docs.rs/blake3).
- SplitMix64 (Vigna, Steele, Lea): https://prng.di.unimi.it/splitmix64.c
- BLAKE3 derive-key context guidance: the context must be a hard-coded, globally unique, application-specific string (docs.rs/blake3 `derive_key`).

## 7. Testing and platform

- Platform: identical on native and wasm32 (no platform arithmetic is used).
- Testing: TEST-ARCH-100 to TEST-ARCH-102 in [tests.md](tests.md).
