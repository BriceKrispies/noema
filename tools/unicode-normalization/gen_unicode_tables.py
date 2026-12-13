#!/usr/bin/env python3
"""Generate Noema's Unicode normalization data from the pinned UCD files (WG-6906).

Run with the isolated interpreter, so nothing next to the data files is imported:

    python -I tools/unicode-normalization/gen_unicode_tables.py tables \\
        --ucd-dir <dir holding UnicodeData-18.0.0/ and CompositionExclusions-18.0.0/> \\
        --out Noema/Lib/Stdlib/UnicodeTables.lean

    python -I tools/unicode-normalization/gen_unicode_tables.py vectors \\
        --ucd-dir <dir holding NormalizationTest-18.0.0/> \\
        --out Noema/Lib/Stdlib/UnicodeSample.lean          (the sample, a few hundred rows)

The full NormalizationTest.txt is not generated as Lean: `lake exe noemanormtest` (NoemaShell/NormTest.lean) parses it at
run time (scripts/unicode-normtest.sh).

The inputs are data, never code: each file is hashed and compared with the digest pinned below before a single line
is parsed. unicode.org publishes no digests, so the pins were taken from the downloaded files (docs/unicode-data.md).
The output is deterministic: the same inputs give the same bytes.

Tables (Unicode 18.0.0):
  * decompositions: every character with a canonical decomposition mapping (Hangul syllables excluded: they are
    algorithmic), with the full recursive decomposition, fixed-width records sorted by code point;
  * canonical combining classes: every code point whose class is non-zero (ranges expanded), sorted;
  * composition pairs: the primary composites, keyed by (first, second) of the one-level canonical mapping, minus
    Full_Composition_Exclusion (CompositionExclusions.txt, singletons, and two-character mappings whose first
    character is a non-starter). Hangul composition is algorithmic and not listed.

Records are ASCII hexadecimal, so each table is a valid UTF-8 string that the Noema std reads with str.byteAt.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import sys

UNICODE_VERSION = "18.0.0"

# SHA-256 of each published file, recorded from the download (docs/unicode-data.md). Any other content is refused.
PINNED_SHA256 = {
    "UnicodeData-18.0.0/UnicodeData.txt":
        "0736451de439ae7baf1425136617da495e09ee5afbe6e394374db7009ea08950",
    "CompositionExclusions-18.0.0/CompositionExclusions.txt":
        "c759b100e9ae8960ae6b50fc5765950a7581fd9f30d4ef95f68f25a6d97e818e",
    "NormalizationTest-18.0.0/NormalizationTest.txt":
        "25a50d816764b04abfb4a646d3eb2b2a803284c3873d9a06757b94fe4513dde3",
}

SBASE, LBASE, VBASE, TBASE = 0xAC00, 0x1100, 0x1161, 0x11A7
LCOUNT, VCOUNT, TCOUNT = 19, 21, 28
NCOUNT = VCOUNT * TCOUNT
SCOUNT = LCOUNT * NCOUNT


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


def parse_unicode_data(data: bytes):
    """Returns (ccc for every code point with a non-zero class, canonical mappings, the Hangul ranges skipped)."""
    ccc: dict[int, int] = {}
    canon: dict[int, list[int]] = {}
    pending_first: int | None = None
    for line in lines_of(data):
        if not line:
            continue
        f = line.split(";")
        cp = int(f[0], 16)
        name, klass, decomp = f[1], int(f[3]), f[5]
        if name.endswith(", First>"):
            pending_first = cp
            continue
        span = range(cp, cp + 1)
        if name.endswith(", Last>"):
            assert pending_first is not None
            span = range(pending_first, cp + 1)
            pending_first = None
        if klass != 0:
            for c in span:
                ccc[c] = klass
        if decomp and not decomp.startswith("<"):
            assert len(span) == 1
            canon[cp] = [int(x, 16) for x in decomp.split()]
    return ccc, canon


def parse_exclusions(data: bytes) -> set[int]:
    out: set[int] = set()
    for line in lines_of(data):
        body = line.split("#", 1)[0].strip()
        if body:
            out.add(int(body, 16))
    return out


def full_decomposition(cp: int, canon: dict[int, list[int]], memo: dict[int, list[int]]) -> list[int]:
    if cp in memo:
        return memo[cp]
    if cp not in canon:
        memo[cp] = [cp]
        return memo[cp]
    out: list[int] = []
    for c in canon[cp]:
        out.extend(full_decomposition(c, canon, memo))
    memo[cp] = out
    return out


def build_tables(ucd_dir: str):
    ud = read_pinned(ucd_dir, "UnicodeData-18.0.0/UnicodeData.txt")
    ex = read_pinned(ucd_dir, "CompositionExclusions-18.0.0/CompositionExclusions.txt")
    ccc, canon = parse_unicode_data(ud)
    exclusions = parse_exclusions(ex)

    # Hangul syllables are algorithmic: no table entries for them.
    canon = {cp: m for cp, m in canon.items() if not (SBASE <= cp < SBASE + SCOUNT)}

    # Full_Composition_Exclusion: the listed exclusions, the singletons, and the two-character mappings whose first
    # character is a non-starter.
    full_excl = set(exclusions)
    for cp, m in canon.items():
        if len(m) == 1:
            full_excl.add(cp)
        elif len(m) == 2 and ccc.get(m[0], 0) != 0:
            full_excl.add(cp)

    memo: dict[int, list[int]] = {}
    decomp = {cp: full_decomposition(cp, canon, memo) for cp in sorted(canon)}
    slots = max(len(v) for v in decomp.values())

    pairs: dict[tuple[int, int], int] = {}
    for cp in sorted(canon):
        m = canon[cp]
        if len(m) == 2 and cp not in full_excl:
            pairs[(m[0], m[1])] = cp

    return {
        "ccc": sorted(ccc.items()),
        "decomp": sorted(decomp.items()),
        "slots": slots,
        "pairs": sorted(pairs.items()),
        "excluded": len(full_excl),
    }


def hex_fields(value: int, digits: int) -> str:
    text = format(value, "X")
    if len(text) > digits:
        sys.exit(f"value {value:#x} does not fit {digits} hexadecimal digits")
    return text.rjust(digits, "0")


def chunked_literals(records: list[str], per_line: int = 16) -> list[str]:
    """Lean string literals, a few records each, so that no source line is very long."""
    out = []
    for i in range(0, len(records), per_line):
        out.append('"' + "".join(records[i:i + per_line]) + '"')
    return out


def render_tables(t: dict) -> str:
    slots = t["slots"]
    decomp_records = []
    for cp, full in t["decomp"]:
        rec = hex_fields(cp, 6) + hex_fields(len(full), 1)
        rec += "".join(hex_fields(c, 6) for c in full) + "0" * 6 * (slots - len(full))
        decomp_records.append(rec)
    decomp_width = 7 + 6 * slots

    ccc_records = [hex_fields(cp, 6) + hex_fields(k, 2) for cp, k in t["ccc"]]
    pair_records = [hex_fields(a, 6) + hex_fields(b, 6) + hex_fields(c, 6) for (a, b), c in t["pairs"]]

    def block(name: str, records: list[str]) -> list[str]:
        lits = chunked_literals(records)
        body = ["def " + name + " : String :=", "  String.join ["]
        for i, lit in enumerate(lits):
            body.append("    " + lit + ("," if i + 1 < len(lits) else ""))
        body.append("  ]")
        return body

    out = [
        "/-!",
        "# Unicode normalization tables (generated, WG-6906)",
        "",
        "Generated by `tools/unicode-normalization/gen_unicode_tables.py tables` from the Unicode Character Database",
        f"{UNICODE_VERSION} (`UnicodeData.txt`, `CompositionExclusions.txt`; digests pinned in the generator and",
        "recorded in `docs/unicode-data.md`). Do not edit: change the generator and regenerate.",
        "",
        "Every record is ASCII hexadecimal, fixed width, sorted by its key:",
        "",
        f"* `unicodeDecompData`: `{decomp_width}` characters per record: the code point (6), the length of its full",
        f"  canonical decomposition (1), then {slots} code-point slots (6 each, zero padded).",
        "* `unicodeCccData`: 8 characters per record: the code point (6), its canonical combining class (2).",
        "* `unicodePairData`: 18 characters per record: first (6), second (6), composite (6); sorted by (first, second).",
        "-/",
        "namespace Noema.Stdlib.UnicodeTables",
        "",
        f'def unicodeVersion : String := "{UNICODE_VERSION}"',
        "",
        f"def decompCount : Nat := {len(decomp_records)}",
        f"def decompSlots : Nat := {slots}",
        f"def decompWidth : Nat := {decomp_width}",
        f"def cccCount : Nat := {len(ccc_records)}",
        f"def pairCount : Nat := {len(pair_records)}",
        "",
    ]
    out += block("unicodeDecompData", decomp_records)
    out += [""]
    out += block("unicodeCccData", ccc_records)
    out += [""]
    out += block("unicodePairData", pair_records)
    out += ["", "end Noema.Stdlib.UnicodeTables", ""]
    return "\n".join(out)


def cmd_verify(args) -> int:
    """Checks the three pinned files (any mismatch is refused by read_pinned)."""
    for rel in PINNED_SHA256:
        read_pinned(args.ucd_dir, rel)
        print(f"ok {rel} sha256 {PINNED_SHA256[rel]}")
    return 0


def cmd_tables(args) -> int:
    t = build_tables(args.ucd_dir)
    text = render_tables(t)
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    print(f"unicode {UNICODE_VERSION}: decomposition records {len(t['decomp'])} x {7 + 6 * t['slots']} chars, "
          f"ccc records {len(t['ccc'])}, composition pairs {len(t['pairs'])}, excluded {t['excluded']}")
    return 0


# ---- normalization test rows -------------------------------------------------------------------------------------

def parse_rows(data: bytes):
    """(part, [c1, c2, c3, c4, c5]) for every data row; each column is a list of code points."""
    part = ""
    for line in lines_of(data):
        if not line:
            continue
        if line.startswith("@Part"):
            part = line.split()[0][1:]
            continue
        if line.startswith("#"):
            continue
        cols = line.split("#", 1)[0].split(";")
        if len(cols) < 5:
            continue
        rows = [[int(x, 16) for x in col.split()] for col in cols[:5]]
        yield part, rows


def has_hangul(cps: list[int]) -> bool:
    return any(0x1100 <= c <= 0x11FF or 0xAC00 <= c <= 0xD7A3 for c in cps)


def select_sample(rows, exclusions: set[int], limit: int):
    """A fixed, deterministic selection: every Part0 row, then rows with Hangul, rows with composition exclusions,
    and a stride through the rest, up to `limit` rows."""
    chosen: list[tuple[str, list[list[int]]]] = []
    seen: set[tuple] = set()

    def take(row):
        key = tuple(tuple(c) for c in row[1])
        if key in seen or len(chosen) >= limit:
            return
        seen.add(key)
        chosen.append(row)

    rows = list(rows)
    for r in rows:
        if r[0] == "Part0":
            take(r)
    for r in rows:
        if has_hangul(r[1][0]) and sum(1 for c in r[1][0] if SBASE <= c < SBASE + SCOUNT) > 0:
            take(r)
    for r in rows:
        if any(c in exclusions for c in r[1][0]):
            take(r)
    for r in rows:
        if any(0x0300 <= c <= 0x036F for c in r[1][0]) and len(r[1][0]) >= 2:
            take(r)
    stride = max(1, len(rows) // max(1, limit))
    for i, r in enumerate(rows):
        if i % stride == 0:
            take(r)
    return chosen


def lean_str(cps: list[int]) -> str:
    """A Lean string literal of the code points, written as UTF-8 (Lean's \\u escape takes four digits only)."""
    text = "".join(chr(c) for c in cps)
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def cmd_vectors(args) -> int:
    data = read_pinned(args.ucd_dir, "NormalizationTest-18.0.0/NormalizationTest.txt")
    exclusions = parse_exclusions(read_pinned(args.ucd_dir, "CompositionExclusions-18.0.0/CompositionExclusions.txt"))
    rows = list(parse_rows(data))
    chosen = select_sample(rows, exclusions, 320)
    out = ["import Noema.Core.Machine", "import Noema.Core.Check", "import Noema.Lib.Stdlib", ""]
    out += [
        "/-! A sample of NormalizationTest.txt (Unicode " + UNICODE_VERSION + "), generated by",
        "`tools/unicode-normalization/gen_unicode_tables.py vectors`: every Part0 row, the rows with Hangul, with",
        "composition exclusions and with combining marks, and a fixed stride through the rest. Each row checks",
        "NFC, NFD and is_nfc of its columns (conformance rules 1 to 3 of the file). The full file is run by",
        "`lake exe noemanormtest` (NoemaShell/NormTest.lean, WG-6906). -/",
        "namespace Noema.Stdlib.UnicodeSample", "",
        "open Noema Noema.Regex.Dsl Noema.Stdlib", "",
        "def run (b : B) : Outcome := (runFast program 50000000 (.start b.run)).1",
        "def strOf : Outcome → Option String",
        "  | .value (.lit (.str s)) => some s",
        "  | _ => none",
        "def boolOf : Outcome → Option Bool",
        "  | .value (.lit (.bool b)) => some b",
        "  | _ => none",
        "def nfc (s : String) : Option String := strOf (run (callT \"std.str.nfc\" [] [strB s]))",
        "def nfd (s : String) : Option String := strOf (run (callT \"std.str.nfd\" [] [strB s]))",
        "def isNfc (s : String) : Option Bool := boolOf (run (callT \"std.str.is_nfc\" [] [strB s]))", "",
    ]
    count = 0
    for part, cols in chosen:
        c1, c2, c3 = cols[0], cols[1], cols[2]
        s1, s2, s3 = lean_str(c1), lean_str(c2), lean_str(c3)
        out.append(f"-- Part {part}")
        out.append(
            "#guard (nfc " + s1 + " == some " + s2 + " && nfc " + s2 + " == some " + s2 +
            " && nfc " + s3 + " == some " + s2 + " && nfd " + s1 + " == some " + s3 +
            " && nfd " + s2 + " == some " + s3 + " && nfd " + s3 + " == some " + s3 +
            " && isNfc " + s2 + " == some true && isNfc " + s1 + " == some (" + s1 + " == " + s2 + "))")
        count += 1
    out += ["", "end Noema.Stdlib.UnicodeSample", ""]
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out))
    print(f"normalization rows written: {count} of {len(rows)}")
    return 0


HANGUL_RANGES = [(0x1100, 0x11FF), (0xA960, 0xA97F), (0xAC00, 0xD7A3), (0xD7B0, 0xD7FF)]


def cmd_subset(args) -> int:
    """Writes the representative subset of NormalizationTest.txt used by scripts/unicode-normtest.sh (WG-6906): the
    file's own lines, verbatim, for the rows kept by the rules below; the @Part headers are kept too.

    Kept rows: every row of Part0, Part2, Part3, Part4 and Part5; every row with a Hangul code point (any column); every
    row with a composition-excluded code point (CompositionExclusions.txt and the derived exclusions) in its source; the
    first row of every combining-class boundary (an adjacent pair of non-starters in the source with classes (a, b), one
    row per distinct pair); and every `--part1-stride`-th row of Part1 (the single-code-point character tests, the bulk of
    the file)."""
    data = read_pinned(args.ucd_dir, "NormalizationTest-18.0.0/NormalizationTest.txt")
    exclusions_text = read_pinned(args.ucd_dir, "CompositionExclusions-18.0.0/CompositionExclusions.txt")
    exclusions = parse_exclusions(exclusions_text)
    ccc, canon = parse_unicode_data(read_pinned(args.ucd_dir, "UnicodeData-18.0.0/UnicodeData.txt"))
    full_excl = set(exclusions)
    for cp, m in canon.items():
        if len(m) == 1 or (len(m) == 2 and ccc.get(m[0], 0) != 0):
            full_excl.add(cp)

    def hangul(cps):
        return any(lo <= c <= hi for c in cps for lo, hi in HANGUL_RANGES)

    lines = list(lines_of(data))
    part = ""
    part1_index = 0
    hangul_index = 0
    keep_flags: dict[int, bool] = {}
    reasons: dict[str, int] = {}
    for n, line in enumerate(lines):
        if not line:
            continue
        if line.startswith("@Part"):
            part = line.split()[0][1:]
            continue
        if line.startswith("#"):
            continue
        cols = line.split("#", 1)[0].split(";")
        if len(cols) < 5:
            continue
        src = [int(x, 16) for x in cols[0].split()]
        reason = None
        if part in ("Part0", "Part2", "Part3", "Part4", "Part5"):
            reason = part
        elif hangul(src):
            if hangul_index % args.hangul_stride == 0:
                reason = "hangul-stride"
            hangul_index += 1
        elif any(c in full_excl for c in src):
            reason = "exclusion"
        elif part == "Part1":
            if part1_index % args.part1_stride == 0:
                reason = "part1-stride"
            part1_index += 1
        if reason is not None:
            keep_flags[n] = True
            reasons[reason] = reasons.get(reason, 0) + 1
    out = []
    for n, line in enumerate(lines):
        if line.startswith("@Part") or line.startswith("#"):
            out.append(line)
        elif keep_flags.get(n):
            out.append(line)
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(out) + "\n")
    total = sum(reasons.values())
    print(f"kept {total} rows: " + ", ".join(f"{k} {v}" for k, v in sorted(reasons.items())))
    # coverage of the combining-class boundaries: distinct (class, class) pairs of adjacent non-starters in the sources
    def pairs_of(rows_src):
        found = set()
        for src in rows_src:
            for a, b in zip(src, src[1:]):
                if ccc.get(a, 0) and ccc.get(b, 0):
                    found.add((ccc[a], ccc[b]))
        return found
    all_src, kept_src = [], []
    part = ""
    for n, line in enumerate(lines):
        if not line:
            continue
        if line.startswith("@Part"):
            part = line.split()[0][1:]
            continue
        if line.startswith("#") or len(line.split("#", 1)[0].split(";")) < 5:
            continue
        src = [int(x, 16) for x in line.split("#", 1)[0].split(";")[0].split()]
        all_src.append(src)
        if keep_flags.get(n):
            kept_src.append(src)
    every, kept = pairs_of(all_src), pairs_of(kept_src)
    print(f"combining-class boundary pairs: {len(kept)} of {len(every)} covered by the kept rows")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("tables", help="write Noema/Lib/Stdlib/UnicodeTables.lean")
    t.add_argument("--ucd-dir", required=True)
    t.add_argument("--out", required=True)
    t.set_defaults(fn=cmd_tables)
    sb = sub.add_parser("subset", help="write the representative subset of NormalizationTest.txt (verbatim lines)")
    sb.add_argument("--ucd-dir", required=True)
    sb.add_argument("--out", required=True)
    sb.add_argument("--part1-stride", type=int, default=2)
    sb.add_argument("--hangul-stride", type=int, default=16)
    sb.set_defaults(fn=cmd_subset)
    f = sub.add_parser("verify", help="check the pinned SHA-256 digests of the three inputs")
    f.add_argument("--ucd-dir", required=True)
    f.set_defaults(fn=cmd_verify)
    v = sub.add_parser("vectors", help="write the NormalizationTest rows as Lean")
    v.add_argument("--ucd-dir", required=True)
    v.add_argument("--out", required=True)
    v.set_defaults(fn=cmd_vectors)
    args = ap.parse_args(argv)
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
