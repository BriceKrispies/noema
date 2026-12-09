# Writes the agreement cases of the r3-a adversarial project (WG-6630), one line per case, in the format read by
# plugins/typescript/agreement/driver.mjs: id TAB key TAB argument TAB ... (the value encoding of
# plugins/typescript/agreement/make_web_cases.py, with astral characters split into UTF-16 units).
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Deterministic: no random draws, no clock, no environment.
#
# Each case names a function. The key is not typed by hand: the script scans src/*.ts, finds the one file that
# defines `export function <name>`, and writes `src/<file>.ts:<name>`. A name defined in no file, or in two, fails.
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MIN_CASES = 6


def num(x):
    if x != x:
        return "num:nan"
    return "num:" + struct.pack(">d", float(x)).hex()


def units(t):
    out = []
    for c in t:
        cp = ord(c)
        if cp > 0xFFFF:
            cp -= 0x10000
            out.append(0xD800 + (cp >> 10))
            out.append(0xDC00 + (cp & 0x3FF))
        else:
            out.append(cp)
    return out


def hx(t):
    return "".join("%04x" % u for u in units(t))


def s(t):
    return "str:" + hx(t)


def arr(*xs):
    return "arr:[" + ",".join(xs) + "]"


NAN = float("nan")
NEG0 = -0.0
INF = float("inf")

# (function name, [argument values in format order]) in the order the cases are written.
cases = []


def case(name, *args):
    cases.append((name, list(args)))


# ---- src/classes.ts ----
for n in [0, 1, -3, 7, 2.5, 100]:
    case("fieldDefaultsThenCtor", num(n))
for x in [0, 1, -2, 5, 10, 3.5]:
    case("paramPropertyCopies", num(x))
for a, b in [(1, 2), (0, 0), (-3, 7), (10, -10), (4, 4), (2, 9)]:
    case("privateNameIsolation", num(a), num(b))
for x in [0, 1, -1, 5, 100, -7]:
    case("staticMethodChain", num(x))
for n in [0, 1, 2, 3, 5, 10]:
    case("getterSideEffectOrder", num(n))
for x in [-5, 0, 3, 9, 10, 25]:
    case("setterClampsValue", num(x))
for x in [0, 1, -4, 42, 7, 9]:
    case("subclassFieldNotYetSet", num(x))
for x in [0, 1, 2, -3, 10, 1000]:
    case("superGetterAccess", num(x))
for n in [0, 1, -1, 5, 2, 9]:
    case("instanceOfChain", num(n))
for x in [0, 1, -2, 8, 33, 0.5]:
    case("setterOnlyShadowsGetter", num(x))
for a, b in [(1, 1), (0, 5), (-2, 3), (7, -4), (3, 0), (10, 10)]:
    case("chainingReturnsThis", num(a), num(b))
for n in [0, 1, -2, 3, 10, 7]:
    case("freshFieldPerInstance", num(n))

# ---- src/heap.ts ----
INTS = lambda xs: arr(*[num(x) for x in xs])
for xs in [[], [1], [1, 2, 3], [-1, 0, 5, 9], [4, 4], [0, 0, 0, 0, 0, 0]]:
    case("aliasThroughParamMutation", INTS(xs))
for x in [0, 1, -1, 6, 100, 2.5]:
    case("returnedObjectIdentity", num(x))
for n in [0, 1, 2, 3, 5, 8]:
    case("arrayOfObjectsMutation", num(n))
for x in [0, 1, 2, -5, 10, 64]:
    case("nestedRecordWrite", num(x))
for n in [0, 1, 2, 3, 4, 8]:
    case("sameRowPushedRepeatedly", num(n))
for x in [0, 1, -7, 10, 3, 100]:
    case("identityThroughHolder", num(x))
for x in [0, 1, -1, 9, 42, 2]:
    case("sharedArrayTwoRecords", num(x))
for n in [0, 1, 2, 3, 6, 10]:
    case("sliceCopiesIndependent", num(n))
for x in [0, 1, -1, 4, 20, 7]:
    case("objectIdentityInArrayAfterWrite", num(x))
for x in [0, 1, 5, -3, 100, 8]:
    case("recordOfArrayPush", num(x))
for xs in [[], [1], [1, 2], [1, 2, 3, 4], [5, 5, -5], [0, 9, 0, 9, 0]]:
    case("reverseCallerArray", INTS(xs))
for xs in [[], [1], [1, 2], [1, 2, 3], [7, 8, 9, 10], [0, 0]]:
    case("spliceAliasedArray", INTS(xs))
for xs in [[], [3], [3, 1, 2], [5, 5, 1, 5], [-1, -2, 0, 0, 9], [2, 1, 0, -1]]:
    case("sortObjectsByKey", INTS(xs))
for x in [0, 1, -1, 3, 10, 7]:
    case("nestedArrayRowAlias", num(x))

# ---- src/props.ts ----
STRS = lambda xs: arr(*[s(x) for x in xs])
for names in [[], ["b", "2", "a", "1"], ["01", "1", "+1", "1.0", "-0", "10", "9"], ["a", "a", "b"],
              ["", "z", ""], ["x", "y", "z", "w"]]:
    case("keysFromStrings", STRS(names))
for name, a, b in [("k", 1, 2), ("", 0, 5), ("10", -1, 3), ("a b", 2.5, 4), ("0", 7, 7), ("first", 3, -3)]:
    case("dynamicKeyOverwrite", s(name), num(a), num(b))
for name, v in [("10", 1), ("zed", 2), ("2", 3), ("", 4), ("zed", 5), ("0", 6)]:
    case("literalAndDynamicKeys", s(name), num(v))
for names in [[], ["a"], ["a", "b", "a"], ["2", "10", "2", "1"], ["", "", "x"], ["x", "y", "z", "x", "y", "x"]]:
    case("occurrenceCounts", STRS(names))

# ---- src/compare.ts ----
for n in [0, 1, -1, 5, 100, 0.5]:
    case("objectRelationalWithNumber", num(n))
for x in [0, 1, 5, -3, 10, 2]:
    case("arrayRelational", num(x))
for sv, n in [("10", 9), ("9", 10), ("abc", 0), ("", 0), ("-1", -2), (" 7 ", 7)]:
    case("stringVsNumberRelational", s(sv), num(n))
for n in [0, 1, -1, 0.5, 2, NEG0]:
    case("nullRelational", num(n))
for n in [0, 1, -1, 5, 10, 2]:
    case("booleanArithmeticAny", num(n))
for xs in [[], [1], [1, 2], [-1.5, 0], [0, 0, 0], [3, -4, 5]]:
    case("arrayPlusString", INTS(xs))
for x in [0, 1, -1, 7, 2.5, 100]:
    case("objectTemplate", num(x))
for xs in [[], [3], [4, 5, 6], [0, NEG0], [-7, 8], [1.5, 2.5]]:
    case("arrayTemplate", INTS(xs))
for x in [0, 1, -1, 3, 8, 9]:
    case("objectStrictWithAny", num(x))
for x in [0, 1, -1, 5, 0.5, -2]:
    case("undefinedRelational", num(x))
for x in [0, NEG0, 1, -1, NAN, INF]:
    case("objectIsSignedZero", num(x))
for x in [0, NEG0, 1, NAN, INF, -1]:
    case("includesNaNAndZero", num(x))


def defined_in_files():
    """Maps each exported function name to the file that defines it; raises if a name is defined in none or two."""
    src = os.path.join(HERE, "src")
    where = {}
    for fname in sorted(os.listdir(src)):
        if not fname.endswith(".ts"):
            continue
        with open(os.path.join(src, fname), encoding="utf-8") as f:
            for m in re.finditer(r"^export function (\w+)", f.read(), re.M):
                where.setdefault(m.group(1), []).append("src/" + fname)
    return where


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "cases.tsv")
    where = defined_in_files()
    dup = {k: v for k, v in where.items() if len(v) != 1}
    if dup:
        raise SystemExit("function defined in zero or several files: %r" % dup)
    counts = {}
    lines = []
    for name, args in cases:
        if name not in where:
            raise SystemExit("case for an undefined function: %s" % name)
        key = where[name][0] + ":" + name
        counts[key] = counts.get(key, 0) + 1
        lines.append((key, args))
    short = {k: c for k, c in counts.items() if c < MIN_CASES}
    uncovered = [k for name, files in where.items() for k in [files[0] + ":" + name] if k not in counts]
    if short or uncovered:
        raise SystemExit("case check failed: under-covered %r, uncovered %r" % (short, uncovered))
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        for i, (key, args) in enumerate(lines):
            f.write("\t".join(["r3a%04d" % i, key] + args) + "\n")
    print("functions %d cases %d" % (len(where), len(lines)))


if __name__ == "__main__":
    main()
