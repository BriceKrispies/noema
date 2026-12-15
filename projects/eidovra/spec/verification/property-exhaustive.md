# Property-based, exhaustive and round-trip testing

Owner: VER. Subsystem index: [index.md](index.md). Tools: `eidovra-seed` generators for property and round-trip
tests, plain loops for exhaustive tests ([test-kinds-tooling.md](test-kinds-tooling.md) §1).
Tolerances for approximate results are in [numerics.md](numerics.md).

## 1. Property configuration

Every property test builds its configuration with `PropertyConfig::for_test`, so that no test sets
its own case count or seed.

The configuration is `type:PropertyConfig`, with `type:PersistedFailures`; the report written per test
is `type:PropertyReport` ([types.md](types.md)). No property-testing crate is used: no crate depends on
`proptest` (ADR-0110), and the generators draw from `eidovra-seed`.

`PropertyConfig::for_test(test_path: &str) -> PropertyConfig` is pure: it reads the `heavy` feature
(a compile-time constant), not the environment. Its `cases` are 64 in the routine tier and 10 000 in the
heavy tier. The sample-count rule has one default and three further classes (AC-VER-003.1):

| Class | Cases, routine tier | Cases, heavy tier | Members |
|---|---|---|---|
| Default | 64 | 10 000 | every property test built with `PropertyConfig::for_test`, including each catalogue criterion that states 10 000 generated inputs |
| Sampled domain | 1 000 | 100 000 | AC-VER-004.4 (random samples) and AC-VER-004.6 (operand tuples) |
| Scene property | 64 | 1 000 | AC-VER-021.6 (1 000 generated scenes) |
| Stated count | `min(N, 64)` | N | the eighteen criteria whose stated count N is not 10 000 and that are in no other row: AC-VER-020.5 (N = 100 000), AC-VER-020.7, 020.12, 020.13, 021.4, 021.7, 021.8, 021.9, 021.10, 021.11, 021.14, 021.15, 021.16, 021.17, 021.18, 021.19, 021.20 and 021.21 (N = 1 000 each) |

`PropertyConfig::for_test(test_path)` builds the default class. Every other class is built by
`PropertyConfig::for_class(test_path: &str, class: PropertyClass) -> PropertyConfig`, which is pure like `for_test`,
and `for_test(p)` equals `for_class(p, PropertyClass::Default)`. `PropertyClass` is `Default`, `SampledDomain`,
`SceneProperty` or `StatedCount(N)`, where N is the count that the criterion states (a constant of the test, equal
to the number in the criterion text); `StatedCount(N)` gives `cases = min(N, 64)` in the routine tier and
`cases = N` in the heavy tier. These two functions are the only ways to build a `PropertyConfig`. A catalogue
criterion that states a count N other than 10 000 and is in no row of the table has no count of its own: the
tier check of AC-VER-003.1 fails its test until the criterion is added to the fourth row. Every test sets
`PropertyReport.cases` to its row's value for the tier, and the report records the class
(`PropertyReport.class`: `default`, `sampled_domain`, `scene_property` or `stated_count`).

Rules:

1. `rng_seed` is `stream_seed("test:" + test_path)`, defined here once for every VER text and test.
   The root seed is the VER constant `TEST_ROOT_SEED: Seed = Seed(0x4549_444F_5652_4131)` (the eight
   ASCII bytes `EIDOVRA1`, big-endian reading), fixed by this specification and never read from the
   environment (OS entropy is for `ReplicaId` and run root seeds only, contracts §12). The one
   constructor form is:

   ```rust
   pub fn stream_seed(key_text: &str) -> Result<Seed, SeedError> {
       Ok(TEST_ROOT_SEED.derive(&StreamKey::new(key_text)?))   // Err(err:app.invalid_stream_key)
   }
   ```

   `StreamKey::new` (seeds.md §1) is the only way a VER text or test builds a key; a test unwraps the
   `Result`, and a key text of 0 or more than 256 bytes, or with a NUL byte, fails the test with
   `err:app.invalid_stream_key` (ADR-0020). Two tests therefore
   draw different inputs, and every run of one test draws the same inputs. Every `"test:" + path`,
   `"corpus." + log_id` and `"vectors." + file_name` below names the key text passed to `stream_seed`.
2. The harness reads no environment variable. Case counts and seeds come only from `PropertyConfig`, so
   no environment setting can change a run (AC-VER-003.4).
3. Shrinking is not provided (ADR-0110). A failing case is reported with its test path, its case index
   and its canonical encoding, and the pair of seed and index is appended to the committed failure file of
   the test (`PersistedFailures`); that file is replayed before any novel case.
4. Generators are total: a generator never produces NaN or infinity for a domain that excludes them
   (contracts §10 rule 4), and produces only values inside the domain of the tested function.
5. Exhaustive loops, sampled domains and replay corpora are not property tests and take no
   `PropertyConfig`; they follow §2 and replay-conformance.md.
6. Seeds are never time-based. A test that needs a second independent draw uses a second key of the
   same rule (rule 1), not a second seed value taken from the environment.
7. **Random stream rule.** Every random value of a test (property inputs, sampled domains, mutations,
   random corpus choices, numerical random inputs) is drawn from `stream_seed("test:" +
   test_path)`, and the draw index is the case index, or the index of the sample within its
   criterion. A criterion that draws random values refers to this rule by number and does not name
   another stream. Every criterion of this specification that describes its inputs as random, generated
   by a draw, or seeded (for example "seeded triples", "seeded corruptions", "seeded mismatches") is governed
   by this rule, whether or not it cites it. The libFuzzer seeds of the fuzz runs (fuzzing.md §3 and
   AC-VER-013.2) are not test randomness and are recorded per run. INV-VER-004 is the invariant that
   enforces this rule.

   Two keys are permitted for data generation, which is not a test: the key text `"corpus." + log_id` for
   the replay corpus (replay-conformance.md §4) and the key text `"vectors." + file_name` for a fixed vector
   file (test-data.md §1). A test that regenerates such data (AC-VER-012.5) uses the same key, so that the
   regenerated bytes equal the committed ones. No other key is permitted.

## 2. Exhaustive testing of finite domains

### 2.1 Decision rule

A domain `D` is tested exhaustively when `|D| ≤ 2^16` in the routine tier or `|D| ≤ 2^20` in the
heavy tier, and every such test is added to a workspace-wide budget:

- Routine: the sum over all exhaustive tests of `|D|` is at most `2^20` (1 048 576 cases).
- Heavy: the sum over all exhaustive tests of `|D|` is at most `2^26` (67 108 864 cases).

The budget is the cost argument: a pure per-case function in these domains evaluates in
microseconds or less, so the routine budget bounds the routine tier, and the heavy budget bounds
one stack run. A domain that exceeds the per-test limit is sampled (§2.3). Where the sum of the
budget would be exceeded in the routine tier, the test is moved to the heavy tier with a sampled
routine form in its place (never removed).

**Products.** A domain that is a product of two factors (a grid and a palette corpus, for example) is
not one declaration. Each combination of the factors that the test enumerates is one `ExhaustiveDomain`
of the size of the inner domain, so each declaration is within the per-test limit and the budget sum
counts every case exactly once.

### 2.2 Table of finite domains

| Domain | Size | Routine | Heavy | Reason |
|---|---|---|---|---|
| `u8` | 256 | exhaustive | exhaustive | Single channel or index |
| `(u8, u8)` | 65 536 | exhaustive | exhaustive | Gray and alpha pairs, palette index pairs |
| `BlendMode` variants × `(u8, u8)`, one test per mode | 65 536 per mode; 19 × 65 536 = 1 245 184 in total | sampled by §2.3 | exhaustive, 65 536 per mode | Routine total would exceed `2^20`; moved to heavy (§2.1) |
| Quantisation of `f64 → u8` at the rounding midpoints | 765: the 255 midpoints `k + 0.5` for `k` in `0..=254`, each with the two adjacent `f64` values | exhaustive | exhaustive | Round-half-even rule of contracts §10 rule 7 |
| OKLab colour grid, 5 bits per channel, one declaration per palette of the corpus | 32 768 per palette | the fixed 4 096-colour subset of §2.4 | exhaustive | Nearest-colour search (§2.4) |
| Corner colours of the OKLab grid, for each single-entry palette, routine form only | 8 per palette | exhaustive | (heavy: the full grid row above) | Routine form of the single-entry palettes (§2.4) |
| `(u8, u8, u8)` RGB triples | 16 777 216 | sample | sample | Exceeds `2^20`; sampled |
| `(u8, u8, u8, u8)` RGBA | 4 294 967 296 | sample | sample | Exceeds `2^20`; sampled |
| Enum variants of one namespace | the variant count | exhaustive `match` plus one sample per variant | exhaustive | Variant tables (ARCH TEST-ARCH-020 pattern) |
| `bool` tuples of up to 4 flags | 16 | exhaustive | exhaustive | Envelope check subsets (ARCH TEST-ARCH-042 pattern) |

The `BlendMode` row counts the variants of the enum defined by RAS; the test derives the count from
the enum at compile time (a `const` array of variants) so that an added variant cannot escape the
exhaustive test. The quantisation row lists its members exactly: for `k` in `0..=254`, the values
`prev(k + 0.5)`, `k + 0.5` and `next(k + 0.5)`, where `prev` and `next` are the adjacent `f64`
values.

### 2.3 Sampled domains

A domain above `2^20`, or a test moved from routine to heavy by §2.1, is sampled. A sample set is the
union of:

1. The boundary set: for every `u8` channel, `{0, 1, 127, 128, 254, 255}`; for every `f64`
   argument, `{0.0, -0.0, 5e-324, -5e-324, f64::MIN_POSITIVE, -f64::MIN_POSITIVE, 1.0, -1.0,
   1e-12, -1e-12, 1e12, -1e12, 1e150, -1e150}` restricted to the function's domain.
2. Random samples drawn by the generator for the domain, with `eidovra-seed` (ADR-0110), 1 000 (routine) or 100 000 (heavy) many, the sampled-domain row of the §1 table.

Routine: boundary set plus 1 000 random samples. Heavy: boundary set plus 100 000 random samples.
The boundary set is exhaustive for every combination up to two coordinates (for RGBA, the 6^4 =
1296 combinations of the `u8` boundary values).

For a `(u8, u8)` domain the boundary set is the 36 pairs of the `u8` boundary values, so the routine
sample of a blend mode is 1 036 cases (36 boundary pairs and 1 000 random pairs).

### 2.4 Nearest colour

For a palette `P` of `n ≤ 256` entries and a colour `c` from the OKLab grid, the reference result
is `argmin_i dist(c, P_i)` where `dist` is the squared Euclidean distance over the integer Q12 OKLab
coordinates of raster/colour-modes.md §8.4 (`i64` sum of the three squared coordinate differences, the
tables `LIN16` and `CBRT15` and the integer procedure of that section, as contracts §11 and ADR-0017
fix), and ties go to the lowest index. The oracle is the test crate's own integer evaluation of §8.4 (the
reference machine of colour-modes.md, written independently of production code, numerics.md §4 rule 5). `f64`
OKLab appears only as a labelled cross-check: for each checked colour the `f64` squared distance of the
returned palette entry is at most `2^-7` above the `f64` minimum over the palette, a bound that follows from
coordinate errors of at most `2^-11` each; a cross-check failure reports a table fault and never decides the
argmin. The palette corpus is the palettes of the reference
scenes listed in [golden-snapshot-subjective.md](golden-snapshot-subjective.md) §1 (`R` palettes),
plus the 256 single-entry palettes `[i]` for `i` in `0..256`.

- **Heavy:** each of the `R` reference palettes and each of the 256 single-entry palettes is one
  declaration of the full 32 768-colour grid, all of it checked. The heavy budget is
  `(R + 256) · 32 768 ≤ 2^26`, which holds for `R ≤ 1792`.
- **Routine:** the fixed 4 096-colour subset (the boundary set of the grid plus a fixed pseudorandom
  sample, drawn by the stream rule) against each reference palette, which is `4096 · R` cases; and the
  8 corner colours of the 5-bit cube (each channel `0` or `31`) against each single-entry palette,
  which is `8 · 256 = 2 048` cases. With `R ≤ 255` the routine sum is within `2^20`.

The grid and the palette corpus are fixed data of this file; the heavy sum is checked by AC-VER-004.1.

## 3. Round-trip and canonical encoding

Round-trip tests verify that the canonical encoding (serde with `postcard`, ordered maps only,
ADR-0006) is a bijection between values and their canonical bytes on the values the domain allows.

Algorithm of a round-trip property for a type `T` with encoder `enc` and decoder `dec`:

```text
for x in generator(T):
    b1 = enc(x)
    y  = dec(b1)           // must be Ok
    assert y == x         // PartialEq on T, bitwise for f64 fields (no NaN possible by contracts §10)
    b2 = enc(y)
    assert b2 == b1       // canonical: one encoding per value
```

## 4. Requirements

### REQ-VER-003 — Property tests use one configuration and fixed seeds

- **Statement:** Every property test is run through `PropertyConfig::for_test`, uses the case count of its tier, draws its inputs from a seed derived from its test path, records failures in its committed failure file, and cannot be altered by the environment.
- **Priority:** must

#### AC-VER-003.1 — Case counts by tier

- **Criterion:** Every property test has exactly the case count of its class in the table of §1: the default class runs 64 cases in a routine build and 10 000 in a `heavy` build, AC-VER-004.4 and AC-VER-004.6 run 1 000 and 100 000, and AC-VER-021.6 runs 64 and 1 000, and each member of the stated-count row runs `min(N, 64)` and N, as recorded in the `PropertyReport` of each test; a report with any other count for its class fails the tier check. A member of the stated-count class (the fourth row) runs `min(N, 64)` routine and N heavy cases, N being the count its criterion states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, property_report,
        holds(( ver.criterion_of(R) == "AC-VER-004.4" or ver.criterion_of(R) == "AC-VER-004.6"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> 1000 ; 100000 )
              ; ver.criterion_of(R) == "AC-VER-021.6"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> 64 ; 1000 )
              ; class(R) == "stated_count"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> min(ver.stated_count(R), 64) ; ver.stated_count(R) )
              ; cases(R) == ( ver.tier_of(R) == Routine() -> 64 ; 10000 ) )))
    & all(R, property_report,
        holds((\+ ( ver.criterion_of(R) == "AC-VER-004.4" or ver.criterion_of(R) == "AC-VER-004.6"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> 1000 ; 100000 )
              ; ver.criterion_of(R) == "AC-VER-021.6"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> 64 ; 1000 )
              ; class(R) == "stated_count"
                  -> cases(R) == ( ver.tier_of(R) == Routine() -> min(ver.stated_count(R), 64) ; ver.stated_count(R) )
              ; cases(R) == ( ver.tier_of(R) == Routine() -> 64 ; 10000 ) ))) => holds((\+ ver.tier_check_passes(R)))).
evidence := [universal, universal].
```

#### AC-VER-003.2 — Same seed, same inputs

- **Criterion:** Running one property test twice with the same build yields identical input sequences in every case (compared by canonical encoding of each generated input), and two different test paths yield different `rng_seed` values for every pair of the workspace's property tests.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, property_report,
        holds(ver.input_encodings(R, 1) == ver.input_encodings(R, 2)))
    & all(A, property_report, all(B, property_report,
        holds(test_path(A) \== test_path(B)) => holds(rng_seed(A) \== rng_seed(B)))).
evidence := [universal, universal].
```

#### AC-VER-003.3 — Recorded failures replay first

- **Criterion:** A property test whose failure file contains a seed and index that fail on the current code fails on the first case of the run, before any novel case is generated, in 100 % of 20 seeded failing fixtures.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, seeded_failing_fixture,
        holds(ver.case_outcome(F, 0) == Failed()
              and ver.case_source(F, 0) == FailureFile()
              and ver.novel_cases_before_first_failure(F) == 0)).
evidence := sampled(gen.SeededFailingFixture, 20).
```

#### AC-VER-003.4 — The environment cannot change a property run

- **Criterion:** The property harness reads no environment variable: a static scan of the harness source finds zero reads of the environment, and a run with `PROPTEST_RNG_SEED` and `PROPTEST_CASES` set produces the same inputs and case count as a run without them, in 100 % of the two cases.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(ver.environment_reads("property harness") == 0)
    & holds(ver.harness_inputs(["PROPTEST_RNG_SEED", "PROPTEST_CASES"]) == ver.harness_inputs([])
            and ver.harness_case_count(["PROPTEST_RNG_SEED", "PROPTEST_CASES"]) == ver.harness_case_count([])).
evidence := [static("a static scan of the property harness source"), concrete].
```

### REQ-VER-004 — Finite domains are tested exhaustively within a budget

- **Statement:** Every finite domain of §2.2 whose size is within the per-test limit is tested over its full domain in the heavy tier, the routine tier tests the full domain where the budget allows and a sample otherwise, the sum of exhaustive cases stays within the workspace budget, and larger domains are sampled with the boundary set.
- **Priority:** must

#### AC-VER-004.1 — Exhaustive budget

- **Criterion:** The sum of the domain sizes of all exhaustive declarations is at most 1 048 576 in the routine tier and at most 67 108 864 in the heavy tier; the sum is computed by the harness from the `ExhaustiveDomain` declarations of §6 and checked by a unit test, which fails the tier check when either bound is exceeded.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ver.exhaustive_budget_used(Routine()) =< 1048576)
    & holds(ver.exhaustive_budget_used(Heavy()) =< 67108864)
    & (holds(ver.exhaustive_budget_used(Routine()) > 1048576 or ver.exhaustive_budget_used(Heavy()) > 67108864)
        => holds((\+ ver.budget_check_passes()))).
evidence := [concrete, concrete, concrete].
```

#### AC-VER-004.2 — Blend tables are exact over the 8-bit pair domain

- **Criterion:** In the heavy tier, for every variant of `BlendMode` and every `(a, b)` in `u8 × u8` (65 536 pairs), the blend result equals the expected value for those inputs, with zero mismatches; the test reports the count of cases, which equals 65 536 times the number of variants. The expected value is the output of the oracle `blend_reference(mode, a, b)`, a function in the `eidovra-conformance` test crate written directly from the integer formulas of RAS (raster/blend-modes.md) and not from the production blend code. It does not call the production blend function, and the independence rule of numerics.md §4 rule 5 applies to it. No committed table of expected values is used.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, blend_mode, all(A, u8, all(B, u8,
        holds(ras.blend_sep(M, A, B) == ver.blend_reference(M, A, B)))))
    & holds(ver.reported_case_count("AC-VER-004.2") == 65536 * array.len(ver.blend_mode_variants()))
    & holds((\+ ver.calls("blend_reference", "ras.blend_sep")) and ver.shared_helpers("blend_reference") == [] and ver.committed_tables_read("blend_reference") == 0).
evidence := [exhaustive, concrete, static("the source of blend_reference against numerics.md section 4 rule 5")].
```

#### AC-VER-004.3 — Nearest colour matches brute force

- **Criterion:** In the heavy tier, for every colour of the 32 768-entry OKLab grid and every palette of the palette corpus of §2.4 (the `R` reference palettes and the 256 single-entry palettes), the returned index equals the brute-force integer Q12 argmin of §2.4 with ties to the lowest index, with zero mismatches; the routine tier checks the 4 096-colour subset against the reference palettes and the 8 corner colours against the single-entry palettes, with zero mismatches.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, oklab_grid_colour, all(P, palette_corpus_palette,
        holds(ras.nearest_index(P, C) == ver.q12_argmin_lowest_index(P, C))))
    & all(P, reference_palette, all(C, oklab_subset_colour,
        holds(ras.nearest_index(P, C) == ver.q12_argmin_lowest_index(P, C))))
    & all(P, single_entry_palette, all(C, oklab_corner_colour,
        holds(ras.nearest_index(P, C) == ver.q12_argmin_lowest_index(P, C)))).
evidence := [exhaustive, exhaustive, exhaustive].
```

#### AC-VER-004.4 — Larger domains are sampled with the boundary set

- **Criterion:** For each domain above the per-test limit, and for each test moved to the heavy tier by §2.1, the routine or heavy test runs every boundary-set combination of §2.3 and at least 1 000 random samples (routine) or 100 000 random samples (heavy); the property holds for all of them, with zero failures.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, sampled_domain, all(B, boundary_set_combination,
        holds(ver.domain_property(D, B))))
    & all(S, domain_sample,
        holds(ver.domain_property(domain(S), sample_value(S))))
    & all(S, domain_sample,
        holds(ver.domain_property(domain(S), sample_value(S)))).
evidence := [exhaustive, sampled(gen.DomainSample, 1000), sampled(gen.DomainSample, 100000)].
```

#### AC-VER-004.5 — Quantisation rounds half to even at every midpoint

- **Criterion:** For each of the 765 values of the quantisation domain of §2.2, the rounding of `f64 → u8` gives `k` for `prev(k + 0.5)`, `k + 1` for `next(k + 0.5)`, and for `k + 0.5` the even one of `k` and `k + 1`, for every `k` in `0..=254`, with zero differences; the test runs in both tiers.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, quantisation_k,
        holds(ras.round_f64_to_u8(f64.prev(ver.midpoint(K))) == K
              and ras.round_f64_to_u8(ver.midpoint(K)) == ( K rem 2 == 0 -> K ; K + 1 )
              and ras.round_f64_to_u8(f64.next(ver.midpoint(K))) == K + 1))
    & holds(array.len(ver.quantisation_domain()) == 765)
    & holds(ver.tiers_run_in("AC-VER-004.5") == [Routine(), Heavy()]).
evidence := [exhaustive, concrete, static("the tier annotations of the test")].
```

#### AC-VER-004.6 — Wide integer algorithms agree with a 128-bit reference

- **Criterion:** For every multi-word operation of `Wide<2>` and `Wide<3>` in the canonical pipeline (rulings-r1 R9.3; ADR-0016), built from 32-bit words with the carry, borrow and multiply-high algorithms that REN specifies once, the test crate's reference computes the same operation with `u128` or `i128` arithmetic (test code only, written independently of the production algorithm; numerics.md §4 rule 5 applies). The test compares the two on every combination of the boundary words `{0, 1, 0x7FFF_FFFF, 0x8000_0000, 0xFFFF_FFFE, 0xFFFF_FFFF}` for each word of the operands, and on 1 000 (routine) or 100 000 (heavy) operand tuples drawn by property-exhaustive.md §1 rule 7. The result has zero mismatches in 100 % of cases, and the GPU result of the same operation equals the CPU result bit for bit on each operand tuple where a GPU adapter exists (AC-VER-009.3).
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, wide_operation, all(W, boundary_word_assignment,
        holds(wide.apply(O, W) == ver.wide_reference(O, W))))
    & all(T, wide_operand_tuple,
        holds(wide.apply(operation(T), operands(T)) == ver.wide_reference(operation(T), operands(T)))
        & (holds(ver.gpu_adapter_exists()) => holds(ver.gpu_apply(operation(T), operands(T)) == wide.apply(operation(T), operands(T)))))
    & all(T, wide_operand_tuple,
        holds(wide.apply(operation(T), operands(T)) == ver.wide_reference(operation(T), operands(T)))
        & (holds(ver.gpu_adapter_exists()) => holds(ver.gpu_apply(operation(T), operands(T)) == wide.apply(operation(T), operands(T))))).
evidence := [exhaustive, sampled(gen.OperandTuple, 1000), sampled(gen.OperandTuple, 100000)].
```

### REQ-VER-006 — Serialized values round-trip canonically

- **Statement:** Every type with a canonical encoding satisfies decode-after-encode identity and encode-after-decode identity on the bytes, and the canonical decoder rejects every non-canonical encoding listed in this requirement.
- **Priority:** must

#### AC-VER-006.1 — Canonical round trip on generated values

- **Criterion:** For every type with a canonical encoding in the workspace, 256 generated values (routine) or 10 000 (heavy) satisfy `dec(enc(x)) == x` and `enc(dec(enc(x))) == enc(x)` byte for byte, with zero failures.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("canonical-encoded-types", "every type with a canonical encoding in the workspace"), generated(256, "values of each type, routine tier"), generated(10000, "values of each type, heavy tier")].
forward := [enc(X)].
backward := [dec(enc(X))].
expect := [dec(enc(X)) == X, enc(dec(enc(X))) == enc(X)].
```

#### AC-VER-006.2 — Non-canonical encodings are rejected

- **Criterion:** The canonical decoder returns a typed error for each of these fixed vectors: a map with duplicate keys; a map with keys out of order; an integer encoded in more bytes than its minimal form; trailing bytes after the value; and a length prefix that exceeds the `ResourceLimits` of the type. Each vector returns no value and the decoder error of its class: `Err(err:validate.non_canonical)` for the map with duplicate keys, the map with keys out of order, the overlong integer and the trailing bytes (data-model/errors.md: `err:validate.non_canonical` is an overlong varint, an unsorted map or trailing bytes; data-model/serialization.md section 2: map keys are strictly ascending), and `Err(err:validate.decode_failed)` for the length prefix above the limit (data-model/limits.md: a decoding limit that is exceeded is `err:validate.decode_failed`); these are the two codes of AC-DATA-023.2.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(canon.decode(ver.noncanonical_vector("map_duplicate_keys")) == Err("validate.non_canonical")
        and canon.decode(ver.noncanonical_vector("map_keys_out_of_order")) == Err("validate.non_canonical")
        and canon.decode(ver.noncanonical_vector("integer_overlong")) == Err("validate.non_canonical")
        and canon.decode(ver.noncanonical_vector("trailing_bytes")) == Err("validate.non_canonical")
        and canon.decode(ver.noncanonical_vector("length_prefix_over_resource_limits")) == Err("validate.decode_failed")).
evidence := concrete.
```

#### AC-VER-006.3 — JSON command envelope is byte-stable

- **Criterion:** For every command variant of the registry, with its generated sample payload, `serialize(deserialize(serialize(x)))` equals `serialize(x)` byte for byte, with zero failures across all variants.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [fixture("command-registry", "every command variant"), generated(1, "sample payload for each command variant")].
forward := [serialize(X)].
backward := [deserialize(serialize(X))].
expect := [serialize(deserialize(serialize(X))) == serialize(X)].
```

## 5. Invariants

The invariants of this file are in [invariants.md](invariants.md): INV-VER-001 (manifest hash integrity) and
INV-VER-004 (test seeds are derived, enforced by the random stream rule of §1).

## 6. Types

Each exhaustive declaration is a `type:ExhaustiveDomain` with its `type:TestTier` ([types.md](types.md));
a product test declares one value per enumerated factor combination (§2.1). The budget check of
AC-VER-004.1 sums those declarations.

## 7. Error behaviour

Property and exhaustive tests have no error path of their own: a failure is a test failure with the
failing case reported with its seed, index and canonical encoding. The harness never retries a failing
property with a different seed; a fresh seed would hide the failure.

## 8. Edge cases

- A domain of size 0 (an empty enum) is exhaustive with zero cases and is reported; it is not an error,
  and an empty domain that a catalogue property needs is a deficiency (property-catalogue.md §3).
- A generator that yields a value outside its domain fails the test with the case index, rather than
  returning a partial run.

## 9. Platform considerations

The exhaustive and property tests run on native targets. The same property tests run on wasm32
through the conformance corpus (replay-conformance.md), not as separate property runs in the
browser, so the browser does not run 10 000-case property suites.

## 10. Security considerations

Property tests read no files and no network. Failure files are text files under source control;
they contain only seeds and canonical encodings of inputs, and the harness rejects a regression
file that contains a path outside the repository.

## 11. Interaction behaviour

Not applicable: the test harness has no user interaction.

## 12. Requirement tests

Test ids of this file are in [tests.md](tests.md): `TEST-VER-003` to `TEST-VER-006`, and
`TEST-VER-058` (quantisation and nearest-colour corpus declarations).

## 13. Limits and references

- Routine exhaustive budget: 2^20 cases. Heavy exhaustive budget: 2^26 cases.
- Property cases: 64 routine, 10 000 heavy. Sampled domains: 1 000 routine, 100 000 heavy.
- Blend modes: 19 variants at this revision (raster/blend-modes.md), so the heavy blend total is 1 245 184.
- References: ADR-0110 (no property-testing crate; generators draw from `eidovra-seed`); contracts §12 (`Seed::derive`, `draw_u64`).
