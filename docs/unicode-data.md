# Unicode data for std normalization (WG-6906)

Noema's `std.str.nfd`, `std.str.nfc` and `std.str.is_nfc` use the canonical normalization data of one pinned Unicode
version: **Unicode 18.0.0**. The generated tables are `Noema/Lib/Stdlib/UnicodeTables.lean`, produced by
`tools/unicode-normalization/gen_unicode_tables.py` (run with `python -I`), which refuses any input whose SHA-256 is not
the pin below.

## Sources

Every file was downloaded from the unicode.org UCD directory of the pinned version only:
`https://www.unicode.org/Public/18.0.0/ucd/`. The version is also the one `ReadMe.txt` of
`https://www.unicode.org/Public/UCD/latest/ucd/` states ("final data files for version 18.0.0").

unicode.org publishes no digests for these files, so the SHA-256 values below were computed from the downloaded bytes
and are the pins the generator checks. They establish that the files are the ones this repository was built from, not
that they match a published checksum.

| File | URL | Size (bytes) | SHA-256 | Version header |
|---|---|---|---|---|
| `UnicodeData.txt` | `https://www.unicode.org/Public/18.0.0/ucd/UnicodeData.txt` | 2243593 | `0736451de439ae7baf1425136617da495e09ee5afbe6e394374db7009ea08950` | none in the file; version from the path and `ReadMe.txt` (18.0.0) |
| `CompositionExclusions.txt` | `https://www.unicode.org/Public/18.0.0/ucd/CompositionExclusions.txt` | 9007 | `c759b100e9ae8960ae6b50fc5765950a7581fd9f30d4ef95f68f25a6d97e818e` | `# CompositionExclusions-18.0.0.txt` (Date: 2026-02-03) |
| `NormalizationTest.txt` | `https://www.unicode.org/Public/18.0.0/ucd/NormalizationTest.txt` | 2863708 | `25a50d816764b04abfb4a646d3eb2b2a803284c3873d9a06757b94fe4513dde3` | `# NormalizationTest-18.0.0.txt` (Date: 2026-06-24) |

The three files are kept outside the repository, each in its own folder under one download directory
(passed to `scripts/unicode-normtest.sh` and the generator as `<dl dir>`):
`UnicodeData-18.0.0/`, `CompositionExclusions-18.0.0/`, `NormalizationTest-18.0.0/`.

## Scan

Windows Defender custom scan of the download folder, before any file was parsed:

```
"C:/Program Files/Windows Defender/MpCmdRun.exe" -Scan -ScanType 3 -File <dl dir> -DisableRemediation
```

Result: "Scan finished. ... found no threats." (exit 0).

## Regenerating

```
python -I tools/unicode-normalization/gen_unicode_tables.py tables \
    --ucd-dir <dl dir> --out Noema/Lib/Stdlib/UnicodeTables.lean
python -I tools/unicode-normalization/gen_unicode_tables.py vectors \
    --ucd-dir <dl dir> --out Noema/Lib/Stdlib/UnicodeSample.lean
python -I tools/unicode-normalization/gen_unicode_tables.py vectors --full \
    --ucd-dir <dl dir> --out <scratch>/NormalizationFull.lean
```

Two runs of `tables` give byte-identical output (checked when the tables were generated).

## Table sizes (Unicode 18.0.0)

| Table | Records | Record width | Content |
|---|---|---|---|
| canonical decompositions | 2081 | 31 characters | full recursive canonical mapping, 4 code-point slots (longest mapping) |
| canonical combining classes | 1002 | 8 characters | every code point with a non-zero class, ranges expanded |
| composition pairs | 961 | 18 characters | primary composites, key (first, second) of the one-level mapping |

Code points excluded from composition (Full_Composition_Exclusion, the listed exclusions, singletons and non-starter
decompositions): 1120. Hangul syllables and Hangul composition are algorithmic and not in the tables.

## The normalization index and the inert fast path

The hexadecimal tables above are the source; `std.str.nfc`, `nfd` and `is_nfc` do not search them. A derivation
(`Noema/Lib/Stdlib/UnicodeNfIndex.lean`) turns them into one two-stage table (blocks of 64 code points; 197 distinct
blocks, 2400 distinct records, 69076 bytes, every byte a base-128 digit so the table is an ASCII string), written out
as `Noema/Lib/Stdlib/UnicodeNfData.lean` by

```
lake env lean --run tools/unicode-normalization/gen_nf_index.lean
```

(two runs give byte-identical output). It is the constant `std.unicode.nf_data`; `std.unicode.nf_rec` finds a code
point's record (combining class, flags, decomposition, pairs as a first character) with two lookups, where each probe of
the former binary searches parsed six to twelve hexadecimal digits.

A code point is NFC-inert when a normalization boundary lies before it and NFC keeps it: class 0, it combines with no
preceding character (NFC_Quick_Check is not Maybe), and it has no decomposition or is a primary composite whose
decomposition starts with a starter that combines with no preceding character. The last condition matters since
Unicode 16: U+16D68 (= U+16D67 U+16D67) and eleven other composites start with a character that combines backwards, so
U+16D63 U+16D68 normalizes to U+16D6A although neither character is NFC_Quick_Check=No. NFD-inert is class 0 and no
canonical decomposition (Hangul syllables decompose). `std.str.nfc` and `std.str.nfd` scan the UTF-8 bytes once
(`std.unicode.norm_go`, a tail call per character), cut before each inert character, run the full algorithm
(`std.unicode.nfc_full`, `nfd_full`) only on the segments that hold a non-inert character and copy the rest; a string
with no such segment is returned as it is. Every code point below U+0300 is NFC-inert and every one below U+00C0
NFD-inert, so a lead byte below `0xCC` (NFC) or `0xC3` (NFD) needs no table read. `std.str.is_nfc s` is
`nfc s = s`.

Measured (Rust target at opt-level 0, as an application builds it; both builds run one after the other on the same
loaded 4-core Linux machine, so the times are indicative; the instruction count is exact):

| Input | before (hex tables, no fast path) | after |
|---|---|---|
| `nfc`, 8000 ASCII characters | 0.421 s | 0.002 s |
| `nfc`, 65536 ASCII characters | 3.605 s | 0.012 s |
| `nfc`, 30000 x `e` U+0301 | 5.343 s | 0.735 s |
| `nfc`, 20000 CJK ideographs | 1.669 s | 0.031 s |
| `nfc`, the combining-mark text of `NoemaTests.RustOwnership` x 4096 | 4.224 s | 0.685 s |
| `nfc`, 3000 x `e` U+0301, instructions (callgrind) | 3562 M | 532 M |

The reference machine: `Noema/Lib/Stdlib/UnicodeSample.lean` (320 rows, 2560 calls in the interpreter) elaborates in
34.5 s, from 55.6 s.

## Tests

* `Noema/Lib/Stdlib/UnicodeNfCheck.lean` (build time): `UnicodeNfData.lean` is the derivation; read back, the table gives
  every code point below U+30100 the class, decomposition, pairs and flags of the generated tables; the byte
  thresholds of the fast path hold.
* `lake exe noemanormtest --fast-path`: the segmented `nfc`, `nfd` and `is_nfc` agree with the full algorithms on every
  code point alone and on every first character of a primary composite followed by every code point a table names
  (2426606 strings; measured 28 min 43 s compiled, 0 failing: a coordinator check, not part of `scripts/test.sh`).
* `Noema/Lib/Stdlib/UnicodeSample.lean`: 320 rows of `NormalizationTest.txt`, each a `#guard` on NFC, NFD and `is_nfc`,
  checked at build time. Generated by the `vectors` mode.
* `scripts/unicode-normtest.sh <dl dir> <scratch dir>` (coordinator check, not part of `scripts/test.sh`): verifies the
  pinned digests, writes the representative subset of `NormalizationTest.txt` (7267 rows, the rules are in the script
  header and in the generator's `subset` mode), builds the compiled checker `noemanormtest` (NoemaShell/NormTest.lean) and
  runs it. Measured: 161.6 s wall, build included, 0 failing rows.
* The whole file (20171 rows) measured 304.7 s compiled before the index and the fast path, over the five-minute
  budget, so it is not the routine check. With them it measured 33.5 s (Linux, the checks of each row now include the
  full algorithms), 0 failing rows. `lake exe noemanormtest <path>` runs any file in the same format.

# Unicode data for std properties, lowercasing, uppercasing and grapheme clusters

`std.char.is_alphabetic`, `is_numeric`, `is_alphanumeric`, the emoji predicates (`is_emoji`, `is_emoji_presentation`,
`is_emoji_modifier`, `is_emoji_modifier_base`, `is_emoji_component`, `is_extended_pictographic`), `std.char.to_lowercase`,
`std.char.to_lowercase_chars`, `std.char.simple_fold`, `std.str.to_lowercase`, `std.char.to_uppercase_chars`, `std.str.to_uppercase`, `std.str.graphemes` and `std.str.grapheme_count`
(`Noema/Lib/Stdlib/UnicodeProps.lean`) use the same pinned version, **Unicode 18.0.0**. The generated tables are
`Noema/Lib/Stdlib/UnicodePropTables.lean`, produced by `tools/unicode-normalization/gen_unicode_props.py` (run with
`python -I`), which refuses any input whose SHA-256 is not the pin below.

## Sources

www.unicode.org was not reachable from the machine that generated the tables, so the files were downloaded from
unicode-org's own repository of the UCD (`unicode-org/unicodetools`, directory `unicodetools/data/ucd/18.0.0/`), which
holds the files unicode.org publishes. `UnicodeData.txt` from that mirror has exactly the SHA-256 pinned above from the
unicode.org download, which ties the mirror to the published files. The mirror's path names the `main` branch, which can
move; the digests, not the URL, identify the files. The canonical location of each file is the unicode.org URL.

| File | unicode.org URL | Mirror actually used | Size (bytes) | SHA-256 | Version header |
|---|---|---|---|---|---|
| `UnicodeData.txt` | `https://www.unicode.org/Public/18.0.0/ucd/UnicodeData.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/UnicodeData.txt` | 2243593 | `0736451de439ae7baf1425136617da495e09ee5afbe6e394374db7009ea08950` | none in the file |
| `PropList.txt` | `https://www.unicode.org/Public/18.0.0/ucd/PropList.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/PropList.txt` | 149040 | `f438f532e8737bb8a2702126cdf9c4af5e357c58c7acf9d9eb2fc7c1a1d955d6` | `# PropList-18.0.0.txt` (Date: 2026-08-07, 16:20:14 GMT) |
| `DerivedCoreProperties.txt` | `https://www.unicode.org/Public/18.0.0/ucd/DerivedCoreProperties.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/DerivedCoreProperties.txt` | 1159889 | `09c928886a178fcafd93c29e4bd59073a058e5a100b716d425cb563ab50f68c9` | `# DerivedCoreProperties-18.0.0.txt` (Date: 2026-08-07, 16:19:42 GMT) |
| `SpecialCasing.txt` | `https://www.unicode.org/Public/18.0.0/ucd/SpecialCasing.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/SpecialCasing.txt` | 17422 | `8538dea57c184f1ef3783885ea79677b10f6efa06423717157e63712f14d1ad2` | `# SpecialCasing-18.0.0.txt` (Date: 2026-05-19, 02:48:44 GMT) |
| `CaseFolding.txt` | `https://www.unicode.org/Public/18.0.0/ucd/CaseFolding.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/CaseFolding.txt` | 88776 | `a004797658a457bec4dc11683e39f69249ea3b595b752dbea6721c4c9f587b0d` | `# CaseFolding-18.0.0.txt` (Date: 2026-02-03, 23:09:45 GMT) |
| `auxiliary/GraphemeBreakProperty.txt` | `https://www.unicode.org/Public/18.0.0/ucd/auxiliary/GraphemeBreakProperty.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/auxiliary/GraphemeBreakProperty.txt` | 100009 | `0839dcb79e4ac639ecd538b1abf7c9d22e3f9dd265b7e182d33627aa4d75b45a` | `# GraphemeBreakProperty-18.0.0.txt` (Date: 2026-06-29, 15:25:05 GMT) |
| `auxiliary/GraphemeBreakTest.txt` | `https://www.unicode.org/Public/18.0.0/ucd/auxiliary/GraphemeBreakTest.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/auxiliary/GraphemeBreakTest.txt` | 137090 | `b0cf047ee94485bbdc846de2b902f5f8a815f6b674f9d04223cddadd91c9df31` | `# GraphemeBreakTest-18.0.0.txt` (Date: 2026-06-12, 00:44:16 GMT) |
| `emoji/emoji-data.txt` | `https://www.unicode.org/Public/18.0.0/ucd/emoji/emoji-data.txt` | `https://raw.githubusercontent.com/unicode-org/unicodetools/main/unicodetools/data/ucd/18.0.0/emoji/emoji-data.txt` | 108719 | `80d00f8e616a0ef27fd6b8de3b758c06383b5d917e2977709578e68baf733bf1` | `# emoji-data.txt` (Date: 2026-01-30, 22:30:17 GMT) |

The `--ucd-dir` given to the generator has the layout of the unicode.org directory (`auxiliary/` and `emoji/` beside the
other files).

## Regenerating

```
python -I tools/unicode-normalization/gen_unicode_props.py verify --ucd-dir <ucd dir>
python -I tools/unicode-normalization/gen_unicode_props.py tables \
    --ucd-dir <ucd dir> --out Noema/Lib/Stdlib/UnicodePropTables.lean
python -I tools/unicode-normalization/gen_unicode_props.py tests \
    --ucd-dir <ucd dir> --out Noema/Lib/Stdlib/UnicodePropTest.lean
```

Two runs of each mode give byte-identical output (checked when the tables were generated). The generator also refuses
data that breaks an assumption of the std: `White_Space` of `PropList.txt` must be the ranges `std.char.is_whitespace`
hard-codes (`Noema/Lib/Stdlib/Text.lean`); U+0020..U+007E must have grapheme class 0 and ASCII must lowercase only
`A`..`Z` (the std's ASCII fast paths).

## Tables (Unicode 18.0.0)

| Table | Records | Content |
|---|---|---|
| `alphabeticRanges` | 775 | `Alphabetic` (DerivedCoreProperties.txt) |
| `numericRanges` | 148 | general category `Nd`, `Nl` or `No` (UnicodeData.txt; Rust's `char::is_numeric`) |
| `casedRanges`, `caseIgnorableRanges` | 163, 468 | `Cased`, `Case_Ignorable` (DerivedCoreProperties.txt; Final_Sigma) |
| `emojiRanges`, `emojiPresentationRanges`, `emojiModifierRanges`, `emojiModifierBaseRanges`, `emojiComponentRanges`, `extendedPictographicRanges` | 150, 80, 1, 40, 10, 156 | the properties of `emoji-data.txt` |
| `graphemeRanges` | 1641 | Grapheme_Cluster_Break, Indic_Conjunct_Break (DerivedCoreProperties.txt) and Extended_Pictographic, one class per range |
| `lowerData`, `lowerText` | 1508 | full default lowercase mapping: UnicodeData's simple mapping, replaced by the unconditional SpecialCasing entries |
| `upperData`, `upperText` | 1601 | full default uppercase mapping: UnicodeData's simple uppercase mapping, replaced by the unconditional SpecialCasing entries (`ß` gives `SS`, `ŉ` gives `ʼN`, `ﬁ` gives `FI`); 1601 mapped characters, 3 uppercase characters at most per mapping |
| `foldData` | 1533 | simple case folding: CaseFolding.txt statuses C and S |

Range tables hold maximal ranges and are searched by binary search (`std.unicode.range_find`). The searches
(`range_find`, `lower_find`, `upper_find`, `fold_find`) count in `i64`, so every target computes them in machine words
(`Noema/Lib/Stdlib/Build.lean`, "Machine indices").

## Rules and choices

* `std.char.is_whitespace` was already the `White_Space` property (Rust's `char::is_whitespace`); the generator checks
  it against `PropList.txt` and the tests check it at every boundary.
* `std.str.to_lowercase` follows Rust's `str::to_lowercase`: every character by its full mapping without context
  (`char::to_lowercase`), except U+03A3, which becomes U+03C2 when, skipping `Case_Ignorable` characters, a `Cased`
  character precedes it and none follows it, and U+03C3 otherwise. No other conditional SpecialCasing rule (language
  or context) applies.
* `std.str.to_uppercase` follows Rust's `str::to_uppercase`: every character by its full mapping without context
  (`char::to_uppercase`). There is no conditional rule at all (no final-sigma analogue; the locale-dependent entries of
  SpecialCasing, Lithuanian, Turkish and Azeri, are not applied). `std.char.to_uppercase_chars` is Rust's
  `ToUppercase` collected; ASCII maps `a`..`z` to `A`..`Z` and nothing else (the std's fast path, checked by the
  generator). Only the array-of-char form of the character function exists: a string-valued one would build a string
  from a character through a byte buffer, as `std.char.to_lowercase` does.
* GB9c is the rule as Unicode 18.0.0 states it: `Linker [Extend Linker]* × Consonant` (InCB values), with no consonant
  required before the linker. GraphemeBreakTest-18.0.0.txt line 179 (`÷ 094D × 0915 ÷`) and line 859
  (`÷ 0061 × 094D × 0924 ÷`) require it; the earlier statement of the rule (`Consonant [Extend Linker]* Linker
  [Extend Linker]* × Consonant`) fails those lines.
* The kernel has no primitive that makes a string of a character. `std.char.to_lowercase` (char to str, as asked)
  therefore builds an unmapped character's string with `std.unicode.encode`, a byte buffer, which the Rust code model
  refuses (as for `std.str.nfc`). `std.char.to_lowercase_chars` (char to array of char, Rust's `ToLowercase` collected)
  and `std.str.to_lowercase` need no byte buffer and lower to Rust.
* A Rust program built with an older Unicode version than 18.0.0 can differ from the std on characters whose properties
  changed since; the std follows the pinned version. The Rust oracle for uppercase (below) is Rust 1.97's standard
  library, Unicode 17.0.0: it differs from the table at exactly 21 characters (U+0277, U+027C, U+AB4B, U+AB4C,
  U+1DF41, U+1DF49, U+1DF4B, U+1DF4E, U+1DF52, U+1DF69, U+1DF6B, U+1DF6D, U+1DF6F, U+1DF73, U+1DF75, U+1DF77, U+1DF79,
  U+1DF7B, U+1DF7D, U+1DF7F, U+1DF95), whose uppercase mapping Unicode 18.0.0 adds. The generator pins that set and
  refuses any other disagreement.

## Tests

* `Noema/Lib/Stdlib/UnicodePropTest.lean` (generated by the `tests` mode, built by `lake build` like every `Noema`
  module, about two minutes): every line of `GraphemeBreakTest.txt` (853 rows; `graphemes` and `grapheme_count`), every
  boolean table and the grapheme class table at every range boundary (first, last and the code points just outside),
  `std.char.is_whitespace` at every `White_Space` boundary, `std.char.to_lowercase` and `to_lowercase_chars` of all 1508 mapped characters and
  `std.char.simple_fold` of all 1533 folded ones; `std.char.to_uppercase_chars` of all 1601 characters with an
  uppercase mapping and of every other BMP scalar value (626 ranges, each character must map to itself); and the Rust
  oracle (next item). All pass; the module now takes about seven minutes to build (the BMP identity check is most of it).
* `tools/unicode-normalization/rust_upper_oracle.rs` and its dump `rust-upper-oracle.txt` (regenerate: the command in
  the program's header): Rust's own `char::to_uppercase` of all 1,114,112 scalar values (1580 with a mapping) and
  `str::to_uppercase` of 19 sample strings (`ß`, `ŉ`, `ﬁ`, `ǰ`, `ΐ`, Greek final sigma, `ı`/`İ`, Greek with iota subscript,
  Armenian `և`, Georgian, Deseret, ligatures, mixed text), computed by Rust 1.97.0. The generated tests check each
  against the std. The `tests` mode takes it with `--rust-oracle` (default: the file beside the generator).
* `NoemaTests/StdCorpus.lean` (case `std: unicode properties, lowercase, uppercase, graphemes`) runs `std.str.to_uppercase`
  and `std.char.to_uppercase_chars` through the lowered Rust target (`noema-rust-agree --run`), which compiles them with
  rustc and compares with the reference machine; `Vectors.lean` has hand-written vectors.
* `Noema/Lib/Stdlib/Vectors.lean`: hand-written vectors (ZWJ family, combining mark, flags, Final_Sigma, `İ`,
  `is_alphanumeric` of `é`, `٣`, `_`).
