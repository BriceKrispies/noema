#!/usr/bin/env python3
"""Generate Noema's Unicode property, case and segmentation data from the pinned UCD files.

The sibling of gen_unicode_tables.py (normalization). Run with the isolated interpreter, so nothing next to the data
files is imported:

    python -I tools/unicode-normalization/gen_unicode_props.py tables \\
        --ucd-dir <UCD 18.0.0 directory> --out Noema/Lib/Stdlib/UnicodePropTables.lean
    python -I tools/unicode-normalization/gen_unicode_props.py tests \\
        --ucd-dir <UCD 18.0.0 directory> --out Noema/Lib/Stdlib/UnicodePropTest.lean \\
        [--rust-oracle tools/unicode-normalization/rust-upper-oracle.txt]
    python -I tools/unicode-normalization/gen_unicode_props.py verify --ucd-dir <UCD 18.0.0 directory>

<UCD 18.0.0 directory> has the layout of https://www.unicode.org/Public/18.0.0/ucd/ (the files below, with
`auxiliary/` and `emoji/`). The inputs are data, never code: each file is hashed and compared with the digest pinned
below before a single line is parsed (docs/unicode-data.md records the sources). The output is deterministic: the same
inputs give the same bytes.

Tables (Unicode 18.0.0), every record ASCII hexadecimal and fixed width, sorted by its key:
  * boolean range tables (start 6, end 6; maximal ranges, no two adjacent): Alphabetic (DerivedCoreProperties),
    numeric (general category Nd, Nl or No: Rust's char::is_numeric), Cased and Case_Ignorable (DerivedCoreProperties,
    for Final_Sigma), Emoji, Emoji_Presentation, Emoji_Modifier, Emoji_Modifier_Base, Emoji_Component and
    Extended_Pictographic (emoji-data.txt);
  * the grapheme class table (start 6, end 6, value 2): the value is gcb + 16 * incb + 64 * extpict, with gcb the
    Grapheme_Cluster_Break value (GCB_CODES), incb the Indic_Conjunct_Break value (1 Consonant, 2 Extend, 3 Linker)
    and extpict Extended_Pictographic; code points with value 0 are not listed;
  * the lowercase table (code point 6, offset 5, byte length 1): the full default lowercase mapping (UnicodeData's
    simple mapping, replaced by the unconditional SpecialCasing entry where there is one), as the UTF-8 slice
    [offset, offset + length) of the lowercase text; the text is listed as code points (6 each);
  * the uppercase table (same layout, own text): the full default uppercase mapping (UnicodeData's simple
    uppercase mapping, replaced by the unconditional SpecialCasing entry where there is one: U+00DF gives "SS"), as
    Rust's char::to_uppercase;
  * the simple case folding table (code point 6, folded 6): CaseFolding.txt statuses C and S.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import sys

UNICODE_VERSION = "18.0.0"

PINNED_SHA256 = {
    "UnicodeData.txt": "0736451de439ae7baf1425136617da495e09ee5afbe6e394374db7009ea08950",
    "PropList.txt": "f438f532e8737bb8a2702126cdf9c4af5e357c58c7acf9d9eb2fc7c1a1d955d6",
    "DerivedCoreProperties.txt": "09c928886a178fcafd93c29e4bd59073a058e5a100b716d425cb563ab50f68c9",
    "SpecialCasing.txt": "8538dea57c184f1ef3783885ea79677b10f6efa06423717157e63712f14d1ad2",
    "CaseFolding.txt": "a004797658a457bec4dc11683e39f69249ea3b595b752dbea6721c4c9f587b0d",
    "auxiliary/GraphemeBreakProperty.txt": "0839dcb79e4ac639ecd538b1abf7c9d22e3f9dd265b7e182d33627aa4d75b45a",
    "auxiliary/GraphemeBreakTest.txt": "b0cf047ee94485bbdc846de2b902f5f8a815f6b674f9d04223cddadd91c9df31",
    "emoji/emoji-data.txt": "80d00f8e616a0ef27fd6b8de3b758c06383b5d917e2977709578e68baf733bf1",
}

# Grapheme_Cluster_Break values (Other is 0). The Noema std (Noema/Lib/Stdlib/UnicodeProps.lean) uses the same codes.
GCB_CODES = {
    "CR": 1, "LF": 2, "Control": 3, "Extend": 4, "ZWJ": 5, "Regional_Indicator": 6, "Prepend": 7,
    "SpacingMark": 8, "L": 9, "V": 10, "T": 11, "LV": 12, "LVT": 13,
}
INCB_CODES = {"Consonant": 1, "Extend": 2, "Linker": 3}

# The White_Space ranges std.char.is_whitespace hard-codes (Noema/Lib/Stdlib/Text.lean). The generator refuses a
# PropList.txt that disagrees, and the generated tests check the std at every boundary.
WHITE_SPACE_EXPECTED = [(0x09, 0x0D), (0x20, 0x20), (0x85, 0x85), (0xA0, 0xA0), (0x1680, 0x1680), (0x2000, 0x200A),
                        (0x2028, 0x2029), (0x202F, 0x202F), (0x205F, 0x205F), (0x3000, 0x3000)]

BOOL_TABLES = [
    # (Lean name, source, property)
    ("alphabetic", "DerivedCoreProperties.txt", "Alphabetic"),
    ("numeric", "UnicodeData.txt", "Nd|Nl|No"),
    ("cased", "DerivedCoreProperties.txt", "Cased"),
    ("caseIgnorable", "DerivedCoreProperties.txt", "Case_Ignorable"),
    ("emoji", "emoji/emoji-data.txt", "Emoji"),
    ("emojiPresentation", "emoji/emoji-data.txt", "Emoji_Presentation"),
    ("emojiModifier", "emoji/emoji-data.txt", "Emoji_Modifier"),
    ("emojiModifierBase", "emoji/emoji-data.txt", "Emoji_Modifier_Base"),
    ("emojiComponent", "emoji/emoji-data.txt", "Emoji_Component"),
    ("extendedPictographic", "emoji/emoji-data.txt", "Extended_Pictographic"),
]

# The std predicate of each boolean table that has one (the generated tests check it at every range boundary).
BOOL_PREDICATES = {
    "alphabetic": "std.char.is_alphabetic",
    "numeric": "std.char.is_numeric",
    "emoji": "std.char.is_emoji",
    "emojiPresentation": "std.char.is_emoji_presentation",
    "emojiModifier": "std.char.is_emoji_modifier",
    "emojiModifierBase": "std.char.is_emoji_modifier_base",
    "emojiComponent": "std.char.is_emoji_component",
    "extendedPictographic": "std.char.is_extended_pictographic",
    "cased": "std.unicode.is_cased",
    "caseIgnorable": "std.unicode.is_case_ignorable",
}

MAX_CP = 0x10FFFF

# The Rust oracle (rust_upper_oracle.rs and its dump, rust-upper-oracle.txt) was produced by a Rust standard library
# whose Unicode version is older than the one pinned here. These are the code points whose uppercase mapping Unicode
# 18.0.0 adds to what that Rust gives (the generator refuses any other disagreement, in either direction).
RUST_ORACLE_UNICODE = "17.0.0"
UPPER_NEWER_THAN_ORACLE = {0x277, 0x27C, 0xAB4B, 0xAB4C, 0x1DF41, 0x1DF49, 0x1DF4B, 0x1DF4E, 0x1DF52, 0x1DF69,
                           0x1DF6B, 0x1DF6D, 0x1DF6F, 0x1DF73, 0x1DF75, 0x1DF77, 0x1DF79, 0x1DF7B, 0x1DF7D, 0x1DF7F,
                           0x1DF95}


def read_pinned(ucd_dir: str, rel: str) -> bytes:
    path = os.path.join(ucd_dir, *rel.split("/"))
    with open(path, "rb") as fh:
        data = fh.read()
    digest = hashlib.sha256(data).hexdigest()
    if digest != PINNED_SHA256[rel]:
        sys.exit(f"refused: {rel} has sha256 {digest}, expected {PINNED_SHA256[rel]}")
    return data


def lines_of(data: bytes):
    for raw in data.decode("utf-8").split("\n"):
        yield raw.rstrip("\r")


def parse_span(field: str) -> range:
    field = field.strip()
    if ".." in field:
        a, b = field.split("..")
        return range(int(a, 16), int(b, 16) + 1)
    return range(int(field, 16), int(field, 16) + 1)


def property_lines(data: bytes):
    """(span, [fields after the code point]) for every data line of a UCD property file."""
    for line in lines_of(data):
        body = line.split("#", 1)[0].strip()
        if not body:
            continue
        fields = [f.strip() for f in body.split(";")]
        yield parse_span(fields[0]), fields[1:]


def property_set(data: bytes, prop: str) -> set[int]:
    out: set[int] = set()
    for span, fields in property_lines(data):
        if fields and fields[0] == prop and len(fields) == 1:
            out.update(span)
    if not out:
        sys.exit(f"property {prop} not found")
    return out


def unicode_data(data: bytes):
    """(general category of every listed code point, simple lowercase mapping, simple uppercase mapping)."""
    gc: dict[int, str] = {}
    lower: dict[int, int] = {}
    upper: dict[int, int] = {}
    first: int | None = None
    for line in lines_of(data):
        if not line:
            continue
        f = line.split(";")
        cp = int(f[0], 16)
        name = f[1]
        if name.endswith(", First>"):
            first = cp
            continue
        span = range(cp, cp + 1)
        if name.endswith(", Last>"):
            assert first is not None
            span = range(first, cp + 1)
            first = None
        for c in span:
            gc[c] = f[2]
        if f[13]:
            assert len(span) == 1
            lower[cp] = int(f[13], 16)
        if f[12]:
            assert len(span) == 1
            upper[cp] = int(f[12], 16)
    return gc, lower, upper


def ranges_of(cps: set[int]) -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    for c in sorted(cps):
        if out and out[-1][1] + 1 == c:
            out[-1] = (out[-1][0], c)
        else:
            out.append((c, c))
    return out


def valued_ranges(value: dict[int, int]) -> list[tuple[int, int, int]]:
    out: list[tuple[int, int, int]] = []
    for c in sorted(value):
        v = value[c]
        if v == 0:
            continue
        if out and out[-1][1] + 1 == c and out[-1][2] == v:
            out[-1] = (out[-1][0], c, v)
        else:
            out.append((c, c, v))
    return out


def full_mapping(special: bytes, simple: dict[int, int], field: int) -> dict[int, list[int]]:
    """The full default mapping: the simple one, replaced by the unconditional SpecialCasing entry (`field` 1 for
    lower, 3 for upper; the fields are code; lower; title; upper; condition) where there is one."""
    out: dict[int, list[int]] = {c: [m] for c, m in simple.items() if m != c}
    for line in lines_of(special):
        body = line.split("#", 1)[0].strip()
        if not body:
            continue
        f = [x.strip() for x in body.split(";")]
        cond = f[4] if len(f) > 4 else ""
        if cond:
            continue
        cp = int(f[0], 16)
        m = [int(x, 16) for x in f[field].split()]
        if m == [cp]:
            out.pop(cp, None)
        else:
            out[cp] = m
    return out


def build(ucd_dir: str) -> dict:
    files = {rel: read_pinned(ucd_dir, rel) for rel in PINNED_SHA256 if rel != "auxiliary/GraphemeBreakTest.txt"}
    gc, simple_lower, simple_upper = unicode_data(files["UnicodeData.txt"])

    white = ranges_of(property_set(files["PropList.txt"], "White_Space"))
    if white != WHITE_SPACE_EXPECTED:
        sys.exit(f"refused: White_Space of PropList.txt is {white}, std.char.is_whitespace hard-codes "
                 f"{WHITE_SPACE_EXPECTED} (Noema/Lib/Stdlib/Text.lean)")

    bools: dict[str, list[tuple[int, int]]] = {}
    for name, src, prop in BOOL_TABLES:
        if src == "UnicodeData.txt":
            cats = set(prop.split("|"))
            cps = {c for c, g in gc.items() if g in cats}
        else:
            cps = property_set(files[src], prop)
        bools[name] = ranges_of(cps)

    # grapheme classes
    gcb: dict[int, int] = {}
    for span, fields in property_lines(files["auxiliary/GraphemeBreakProperty.txt"]):
        code = GCB_CODES[fields[0]]
        for c in span:
            assert c not in gcb
            gcb[c] = code
    incb: dict[int, int] = {}
    for span, fields in property_lines(files["DerivedCoreProperties.txt"]):
        if fields[0] == "InCB":
            for c in span:
                incb[c] = INCB_CODES[fields[1]]
    if not incb:
        sys.exit("InCB not found in DerivedCoreProperties.txt")
    extpict = property_set(files["emoji/emoji-data.txt"], "Extended_Pictographic")
    value: dict[int, int] = {}
    for c in set(gcb) | set(incb) | extpict:
        value[c] = gcb.get(c, 0) + 16 * incb.get(c, 0) + 64 * (1 if c in extpict else 0)
    # the std's fast path: 0x20..0x7E are all of value 0
    assert all(value.get(c, 0) == 0 for c in range(0x20, 0x7F))
    grapheme = valued_ranges(value)

    # full default lowercase and uppercase mappings: simple, then the unconditional SpecialCasing entries
    lower = full_mapping(files["SpecialCasing.txt"], simple_lower, 1)
    upper = full_mapping(files["SpecialCasing.txt"], simple_upper, 3)
    # the std's fast path: ASCII maps A..Z to a..z and nothing else
    assert {c: m for c, m in lower.items() if c < 0x80} == {c: [c + 32] for c in range(0x41, 0x5B)}
    # the same for uppercase: a..z to A..Z and nothing else
    assert {c: m for c, m in upper.items() if c < 0x80} == {c: [c - 32] for c in range(0x61, 0x7B)}

    fold: dict[int, int] = {}
    for span, fields in property_lines(files["CaseFolding.txt"]):
        if fields[0] in ("C", "S"):
            (c,) = span
            fold[c] = int(fields[1], 16)

    return {"white": white, "bools": bools, "grapheme": grapheme, "lower": lower, "upper": upper, "fold": fold, "gc": gc}


def hx(value: int, digits: int) -> str:
    text = format(value, "X")
    if len(text) > digits:
        sys.exit(f"value {value:#x} does not fit {digits} hexadecimal digits")
    return text.rjust(digits, "0")


def block(name: str, records: list[str], per_line: int = 16) -> list[str]:
    body = ["def " + name + " : String :=", "  String.join ["]
    lits = ['"' + "".join(records[i:i + per_line]) + '"' for i in range(0, len(records), per_line)]
    if not lits:
        lits = ['""']
    for i, lit in enumerate(lits):
        body.append("    " + lit + ("," if i + 1 < len(lits) else ""))
    body.append("  ]")
    return body


def case_layout(lower: dict[int, list[int]]):
    """(records, text code points): each record is code point, UTF-8 offset and byte length into the text."""
    records, text = [], []
    off = 0
    for cp in sorted(lower):
        m = lower[cp]
        n = sum(len(chr(c).encode("utf-8")) for c in m)
        records.append(hx(cp, 6) + hx(off, 5) + hx(n, 1))
        text.extend(m)
        off += n
    return records, text


def render_tables(t: dict) -> str:
    out = [
        "/-!",
        "# Unicode property, case and segmentation tables (generated)",
        "",
        "Generated by `tools/unicode-normalization/gen_unicode_props.py tables` from the Unicode Character Database",
        f"{UNICODE_VERSION} (`UnicodeData.txt`, `PropList.txt`, `DerivedCoreProperties.txt`, `SpecialCasing.txt`,",
        "`CaseFolding.txt`, `auxiliary/GraphemeBreakProperty.txt`, `emoji/emoji-data.txt`; digests pinned in the",
        "generator and recorded in `docs/unicode-data.md`). Do not edit: change the generator and regenerate.",
        "",
        "Every record is ASCII hexadecimal, fixed width, sorted by its key:",
        "",
        "* `<property>Ranges`: 12 characters per record: first (6), last (6); maximal ranges.",
        "* `graphemeRanges`: 14 characters per record: first (6), last (6), class (2) = gcb + 16 incb + 64 extpict",
        "  (gcb: 1 CR, 2 LF, 3 Control, 4 Extend, 5 ZWJ, 6 Regional_Indicator, 7 Prepend, 8 SpacingMark, 9 L, 10 V,",
        "  11 T, 12 LV, 13 LVT, 0 any other; incb: 1 Consonant, 2 Extend, 3 Linker; extpict: Extended_Pictographic).",
        "* `lowerData`: 12 characters per record: code point (6), offset (5) and byte length (1) of its full lowercase",
        "  mapping in the UTF-8 text whose code points `lowerText` lists (6 characters each).",
        "* `upperData`: the same for the full uppercase mapping, in the text whose code points `upperText` lists.",
        "* `foldData`: 12 characters per record: code point (6), simple case folding (6) (statuses C and S).",
        "-/",
        "namespace Noema.Stdlib.UnicodePropTables",
        "",
        f'def unicodeVersion : String := "{UNICODE_VERSION}"',
        "",
    ]
    for name, _, _ in BOOL_TABLES:
        out.append(f"def {name}Count : Nat := {len(t['bools'][name])}")
    lower_records, lower_text = case_layout(t["lower"])
    upper_records, upper_text = case_layout(t["upper"])
    out += [
        f"def graphemeCount : Nat := {len(t['grapheme'])}",
        f"def lowerCount : Nat := {len(lower_records)}",
        f"def lowerTextCount : Nat := {len(lower_text)}",
        f"def upperCount : Nat := {len(upper_records)}",
        f"def upperTextCount : Nat := {len(upper_text)}",
        f"def foldCount : Nat := {len(t['fold'])}",
        "",
    ]
    for name, _, _ in BOOL_TABLES:
        out += block(name + "Ranges", [hx(a, 6) + hx(b, 6) for a, b in t["bools"][name]])
        out.append("")
    out += block("graphemeRanges", [hx(a, 6) + hx(b, 6) + hx(v, 2) for a, b, v in t["grapheme"]])
    out.append("")
    out += block("lowerData", lower_records)
    out.append("")
    out += block("lowerText", [hx(c, 6) for c in lower_text])
    out.append("")
    out += block("upperData", upper_records)
    out.append("")
    out += block("upperText", [hx(c, 6) for c in upper_text])
    out.append("")
    out += block("foldData", [hx(c, 6) + hx(f, 6) for c, f in sorted(t["fold"].items())])
    out += ["", "end Noema.Stdlib.UnicodePropTables", ""]
    return "\n".join(out)


def cmd_verify(args) -> int:
    for rel in PINNED_SHA256:
        read_pinned(args.ucd_dir, rel)
        print(f"ok {rel} sha256 {PINNED_SHA256[rel]}")
    return 0


def cmd_tables(args) -> int:
    t = build(args.ucd_dir)
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(render_tables(t))
    sizes = ", ".join(f"{name} {len(t['bools'][name])}" for name, _, _ in BOOL_TABLES)
    print(f"unicode {UNICODE_VERSION}: ranges {sizes}, grapheme {len(t['grapheme'])}, lowercase {len(t['lower'])}, uppercase {len(t['upper'])}, "
          f"fold {len(t['fold'])}")
    return 0


# ---- tests -------------------------------------------------------------------------------------------------------

def is_scalar(c: int) -> bool:
    return 0 <= c <= MAX_CP and not (0xD800 <= c <= 0xDFFF)


def boundary_cases(ranges: list[tuple[int, int]]) -> list[tuple[int, bool]]:
    """Every range's first and last code point (true) and the code points just outside it (false)."""
    inside = set()
    pts: dict[int, bool] = {}
    for a, b in ranges:
        pts[a] = True
        pts[b] = True
    for a, b in ranges:
        for c in (a - 1, b + 1):
            if c not in pts:
                pts[c] = False
    del inside
    return sorted((c, v) for c, v in pts.items() if is_scalar(c))


def grapheme_rows(data: bytes):
    """(clusters, line number): each cluster a list of code points."""
    for n, line in enumerate(lines_of(data), 1):
        body = line.split("#", 1)[0].strip()
        if not body:
            continue
        toks = body.split()
        assert toks[0] == "÷" and toks[-1] == "÷", line
        clusters: list[list[int]] = [[]]
        for tok in toks[1:-1]:
            if tok == "÷":
                clusters.append([])
            elif tok == "×":
                continue
            else:
                clusters[-1].append(int(tok, 16))
        yield clusters, n


def read_rust_oracle(path: str):
    """(Unicode version, {code point: uppercase code points}, [(string, uppercase)]) of the Rust oracle dump."""
    version, chars, strings = None, {}, []
    with open(path, encoding="ascii") as fh:
        for line in fh.read().split("\n"):
            if not line:
                continue
            kind, rest = line[0], line[2:]
            if kind == "V":
                version = rest
            elif kind == "C":
                a, b = rest.split(";")
                chars[int(a, 16)] = [int(x, 16) for x in b.split()]
            elif kind == "S":
                a, b = rest.split(";")
                strings.append(([int(x, 16) for x in a.split()], [int(x, 16) for x in b.split()]))
            else:
                sys.exit(f"refused: unknown record {line!r} in {path}")
    return version, chars, strings


def lean_cps(cps: list[int]) -> str:
    return "[" + ", ".join(f"0x{c:X}" for c in cps) + "]"


CHUNK = 200  # list literals of at most this many cases (longer ones exceed Lean's recursion depth)


def cases_def(name: str, ty: str, check: str, cases: list[str], per_line: int = 8) -> list[str]:
    """`name_i : ty` for each chunk of the cases, each followed by `#guard check name_i`."""
    out = []
    for k in range(0, len(cases), CHUNK):
        part = cases[k:k + CHUNK]
        lines = [", ".join(part[i:i + per_line]) for i in range(0, len(part), per_line)]
        out.append(f"def {name}{k // CHUNK} : {ty} :=")
        out.append("  [" + (",\n   ".join(lines)) + "]")
        out.append(f"#guard {check} {name}{k // CHUNK}")
    return out


def cmd_tests(args) -> int:
    t = build(args.ucd_dir)
    rust_version, rust_upper, rust_strings = read_rust_oracle(args.rust_oracle)
    if rust_version != RUST_ORACLE_UNICODE:
        sys.exit(f"refused: the Rust oracle is Unicode {rust_version}, the generator expects {RUST_ORACLE_UNICODE}")
    upper = t["upper"]
    differ = {c for c in set(upper) | set(rust_upper) if upper.get(c) != rust_upper.get(c)}
    if differ != UPPER_NEWER_THAN_ORACLE or any(c in rust_upper for c in differ):
        sys.exit("refused: the uppercase table and Rust's char::to_uppercase disagree at "
                 + ", ".join(f"U+{c:04X}" for c in sorted(differ ^ UPPER_NEWER_THAN_ORACLE | {c for c in differ if c in rust_upper})))
    # every Unicode scalar value of the BMP that Rust leaves unchanged (the std must too), as ranges
    unmapped = sorted(c for c in range(0x10000) if is_scalar(c) and c not in rust_upper and c not in upper)
    unmapped_ranges = ranges_of(set(unmapped))
    rows = list(grapheme_rows(read_pinned(args.ucd_dir, "auxiliary/GraphemeBreakTest.txt")))
    out = [
        "import Noema.Core.Machine",
        "import Noema.Lib.Stdlib",
        "",
        "/-!",
        f"# Unicode {UNICODE_VERSION} conformance of the std's properties, case mappings and graphemes (generated)",
        "",
        "Generated by `tools/unicode-normalization/gen_unicode_props.py tests`; every `#guard` runs the std on the",
        "reference machine when the module is built. Do not edit: change the generator and regenerate.",
        "",
        f"* every line of `auxiliary/GraphemeBreakTest.txt` ({len(rows)} rows): `std.str.graphemes` gives the clusters",
        "  of the line and `std.str.grapheme_count` their number;",
        "* every boolean property table at every range boundary (first, last, and the code points just outside);",
        "* `std.char.is_whitespace` at every boundary of `White_Space` (PropList.txt);",
        "* the grapheme class at every boundary of its table;",
        "* `std.char.to_lowercase` and `to_lowercase_chars` of every character with a lowercase mapping, and",
        "  `std.char.simple_fold` of every character with a simple folding;",
        f"* `std.char.to_uppercase_chars` of every character with an uppercase mapping ({len(upper)}), and of every other",
        "  Unicode scalar value of the Basic Multilingual Plane (it maps to itself);",
        f"* the Rust oracle `rust-upper-oracle.txt` (Unicode {rust_version}, `rust_upper_oracle.rs`): `char::to_uppercase`",
        f"  of {len(rust_upper)} characters and `str::to_uppercase` of {len(rust_strings)} sample strings as Rust computed",
        "  them, each checked against `std.char.to_uppercase_chars` and `std.str.to_uppercase`. The generator refuses any",
        f"  disagreement between Rust and the table except the {len(UPPER_NEWER_THAN_ORACLE)} characters whose uppercase",
        f"  mapping Unicode {UNICODE_VERSION} adds, which the table cases cover.",
        "-/",
        "namespace Noema.Stdlib.UnicodePropTest",
        "",
        "open Noema Noema.Regex.Dsl Noema.Stdlib",
        "",
        "def run (b : B) : Outcome := (runFast program 50000000 (.start b.run)).1",
        "def str (cps : List Nat) : String := String.ofList (cps.map Char.ofNat)",
        "def chB (c : Nat) : B := litB (.char (Char.ofNat c))",
        "def lit? : Outcome → Option Lit",
        "  | .value (.lit l) => some l",
        "  | _ => none",
        "def strs? : Outcome → Option (List String)",
        "  | .value (.arr xs) => xs.toList.mapM fun v => match v with | .lit (.str s) => some s | _ => none",
        "  | _ => none",
        "def chars? : Outcome → Option (List Char)",
        "  | .value (.arr xs) => xs.toList.mapM fun v => match v with | .lit (.char c) => some c | _ => none",
        "  | _ => none",
        "def gr (clusters : List (List Nat)) : Bool :=",
        "  let s := str clusters.flatten",
        "  strs? (run (callT \"std.str.graphemes\" [] [strB s])) == some (clusters.map str) &&",
        "  lit? (run (callT \"std.str.grapheme_count\" [] [strB s])) == some (.int clusters.length)",
        "def pred (d : DefId) (cases : List (Nat × Bool)) : Bool :=",
        "  cases.all fun (c, b) => lit? (run (callT d [] [chB c])) == some (.bool b)",
        "def gclass (cases : List (Nat × Nat)) : Bool :=",
        "  cases.all fun (c, v) => lit? (run (callT \"std.unicode.grapheme_class\" [] [intB c])) == some (.int v)",
        "def lower (cases : List (Nat × List Nat)) : Bool :=",
        "  cases.all fun (c, m) => lit? (run (callT \"std.char.to_lowercase\" [] [chB c])) == some (.str (str m)) &&",
        "    chars? (run (callT \"std.char.to_lowercase_chars\" [] [chB c])) == some (m.map Char.ofNat)",
        "def upperChars (cases : List (Nat × List Nat)) : Bool :=",
        "  cases.all fun (c, m) => chars? (run (callT \"std.char.to_uppercase_chars\" [] [chB c])) == some (m.map Char.ofNat)",
        "def upperSame (ranges : List (Nat × Nat)) : Bool :=",
        "  ranges.all fun (a, b) => (List.range (b + 1 - a)).all fun i =>",
        "    chars? (run (callT \"std.char.to_uppercase_chars\" [] [chB (a + i)])) == some [Char.ofNat (a + i)]",
        "def upperStr (cases : List (List Nat × List Nat)) : Bool :=",
        "  cases.all fun (s, u) => lit? (run (callT \"std.str.to_uppercase\" [] [strB (str s)])) == some (.str (str u))",
        "def fold (cases : List (Nat × Nat)) : Bool :=",
        "  cases.all fun (c, f) => lit? (run (callT \"std.char.simple_fold\" [] [chB c])) == some (.char (Char.ofNat f))",
        "",
        "/-! ## GraphemeBreakTest.txt -/",
        "",
    ]
    for clusters, n in rows:
        out.append(f"#guard gr [{', '.join(lean_cps(c) for c in clusters)}] -- line {n}")
    out += ["", "/-! ## Property tables at every range boundary -/", ""]
    for name, _, prop in BOOL_TABLES:
        d = BOOL_PREDICATES[name]
        cases = [f"(0x{c:X}, {'true' if v else 'false'})" for c, v in boundary_cases(t["bools"][name])]
        out += [f"-- {prop}"] + cases_def(f"{name}Cases", "List (Nat × Bool)", f"pred \"{d}\"", cases) + [""]
    cases = [f"(0x{c:X}, {'true' if v else 'false'})" for c, v in boundary_cases(t["white"])]
    out += ["-- White_Space (PropList.txt)"]
    out += cases_def("whiteSpaceCases", "List (Nat × Bool)", "pred \"std.char.is_whitespace\"", cases) + [""]
    gvalue: dict[int, int] = {}
    for a, b, v in t["grapheme"]:
        gvalue[a] = v
        gvalue[b] = v
    for a, b, _ in t["grapheme"]:
        for c in (a - 1, b + 1):
            if c not in gvalue and is_scalar(c):
                gvalue[c] = next((v for x, y, v in t["grapheme"] if x <= c <= y), 0)
    cases = [f"(0x{c:X}, {v})" for c, v in sorted(gvalue.items())]
    out += ["/-! ## Grapheme classes at every range boundary -/", ""]
    out += cases_def("graphemeCases", "List (Nat × Nat)", "gclass", cases) + [""]
    out += ["/-! ## Case mappings: every entry -/", ""]
    cases = [f"(0x{c:X}, {lean_cps(m)})" for c, m in sorted(t["lower"].items())]
    out += cases_def("lowerCases", "List (Nat × List Nat)", "lower", cases) + [""]
    cases = [f"(0x{c:X}, 0x{f:X})" for c, f in sorted(t["fold"].items())]
    out += cases_def("foldCases", "List (Nat × Nat)", "fold", cases) + [""]
    out += ["/-! ## Uppercase: every entry of the table, then every other BMP scalar value -/", ""]
    cases = [f"(0x{c:X}, {lean_cps(m)})" for c, m in sorted(upper.items())]
    out += cases_def("upperCases", "List (Nat × List Nat)", "upperChars", cases) + [""]
    cases = [f"(0x{a:X}, 0x{b:X})" for a, b in unmapped_ranges]
    out += cases_def("upperSameRanges", "List (Nat × Nat)", "upperSame", cases, per_line=6) + [""]
    out += [f"/-! ## Rust's own results (Unicode {rust_version}, `rust_upper_oracle.rs`) -/", ""]
    cases = [f"(0x{c:X}, {lean_cps(m)})" for c, m in sorted(rust_upper.items())]
    out += cases_def("rustUpperCases", "List (Nat × List Nat)", "upperChars", cases) + [""]
    cases = [f"({lean_cps(a)}, {lean_cps(b)})" for a, b in rust_strings]
    out += cases_def("rustUpperStrings", "List (List Nat × List Nat)", "upperStr", cases, per_line=2) + [""]
    out += ["end Noema.Stdlib.UnicodePropTest", ""]
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out))
    print(f"grapheme rows {len(rows)}, lowercase {len(t['lower'])}, uppercase {len(upper)}, rust oracle "
          f"{len(rust_upper)} chars and {len(rust_strings)} strings, BMP identity ranges {len(unmapped_ranges)}, "
          f"fold {len(t['fold'])}")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("tables", help="write Noema/Lib/Stdlib/UnicodePropTables.lean")
    t.add_argument("--ucd-dir", required=True)
    t.add_argument("--out", required=True)
    t.set_defaults(fn=cmd_tables)
    v = sub.add_parser("tests", help="write Noema/Lib/Stdlib/UnicodePropTest.lean")
    v.add_argument("--ucd-dir", required=True)
    v.add_argument("--out", required=True)
    v.add_argument("--rust-oracle", default=os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                                         "rust-upper-oracle.txt"))
    v.set_defaults(fn=cmd_tests)
    f = sub.add_parser("verify", help="check the pinned SHA-256 digests of the inputs")
    f.add_argument("--ucd-dir", required=True)
    f.set_defaults(fn=cmd_verify)
    args = ap.parse_args(argv)
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
