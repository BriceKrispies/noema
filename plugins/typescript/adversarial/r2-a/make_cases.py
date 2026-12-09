# Writes the agreement cases of the r2-a adversarial project (WG-6626), one line per case, in the format read by
# plugins/typescript/agreement/driver.mjs: id TAB key TAB argument TAB ... (the value encoding of
# plugins/typescript/agreement/make_web_cases.py).
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Deterministic: no random draws, no clock, no environment. Numbers are binary64 bit patterns; strings are UTF-16 units.
# Every function gets its edge values only; EXPECT.md names the edge each function probes.
import os
import struct
import sys

NAN = float("nan")
INF = float("inf")

UNDEF, NULL, T, F = "undef", "null", "bool:1", "bool:0"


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


# The numeric edges the unary number functions are run on: signed zeros, the infinities and NaN, the half-way values of
# Math.round, subnormals, and the 2^52 and 2^53 boundaries.
NUM_EDGES = [0.0, -0.0, NAN, INF, -INF, 0.5, -0.5, 2.5, -2.5, 0.49999999999999994, 5e-324, -5e-324, 1e-300,
             -1e-300, 2.0 ** 52 + 1, -(2.0 ** 52 + 1), 2.0 ** 53, -(2.0 ** 53), 2.0 ** 53 + 2, 1e308, 1.5, -1.5,
             3.0, -4.0, -5.5, 5.5]

# String edges: the empty string, white space outside ASCII, zero-width characters that are not white space, lone and
# paired surrogates, and the highest BMP characters.
STR_EDGES = ["", " ", "\ufeff\u3000x", "\u0085x", "\u180ex", "\u200bx", "\u2028\u2029 y", "\u00a0",
             "  \t\n\r\v\f z  ", "\ud83d", "\ud83d\ude00 ", "a\u00a0", "\uffff", "\ud83d\ude00\u3000",
             "\u1680\u2000\u200a\u202f\u205fq", "\ud83d\ude00"]

STR_PAIRS = [("\ud83d\ude00", "\uffff"), ("\uffff", "\ud83d\ude00"), ("\ue000", "\ud83d\ude00"),
             ("\ud83d\ude00", "\ue000"), ("", "\u0000"), ("a", "ab"), ("ab", "a"), ("\ud83d", "\ud83d\ude00"),
             ("\ud83d\ude00", "\ud83d"), ("\u00e9", "e\u0301"), ("", ""), ("abc", "abc")]

ZERO_PAIRS = [(0.0, -0.0), (-0.0, 0.0), (-0.0, -0.0), (0.0, 0.0), (NAN, -0.0), (-0.0, INF), (INF, -INF),
              (5.0, -0.0), (-0.0, NAN)]

cases = []
functions = []


def fn(file, name, rows):
    key = "src/%s.ts:%s" % (file, name)
    functions.append(key)
    for row in rows:
        cases.append(["a%04d" % len(cases), key] + list(row))


def unary(file, name, values):
    fn(file, name, [(v,) for v in values])


# numbers.ts
N = "numbers"
unary(N, "roundHalf", [num(x) for x in NUM_EDGES])
unary(N, "floorCeilTrunc", [num(x) for x in NUM_EDGES])
unary(N, "minWithEmpty", [num(x) for x in NUM_EDGES])
unary(N, "maxWithEmpty", [num(x) for x in NUM_EDGES])
fn(N, "minZeroOrder", [(num(a), num(b)) for a, b in ZERO_PAIRS])
fn(N, "maxZeroOrder", [(num(a), num(b)) for a, b in ZERO_PAIRS])
fn(N, "minThreeNaN", [(num(a), num(b), num(c)) for a, b, c in [
    (1.0, NAN, 2.0), (NAN, NAN, NAN), (-0.0, 0.0, 0.0), (0.0, -0.0, INF), (INF, -INF, -0.0), (-1.0, -2.0, -3.0)]])
fn(N, "minOfMax", [(num(a), num(b)) for a, b in [(-0.0, 0.0), (NAN, -3.0), (-5.0, INF), (0.0, -0.0), (INF, -INF),
                                                  (4.0, NAN)]])
unary(N, "absSignedZero", [num(x) for x in NUM_EDGES])
unary(N, "sqrtSignedZero", [num(x) for x in NUM_EDGES])
unary(N, "remainderZeroSign", [num(x) for x in [-4.0, -0.0, 4.0, -3.0, -0.5, 0.0, INF, NAN, 5.5, -5.5,
                                                 2.0 ** 53 + 2]])
fn(N, "remainderInfinite", [(num(a), num(b)) for a, b in [(INF, 2.0), (2.0, INF), (-2.0, -INF), (-4.0, 2.0),
                                                           (4.0, -2.0), (5.5, -2.0), (-5.5, 2.0), (0.0, 0.0),
                                                           (-0.0, 5.0), (NAN, 1.0)]])
unary(N, "remainderLarge", [num(x) for x in [1e308, -1e308, 5e-324, 2.0 ** 53, -(2.0 ** 53) - 2, 1e21, -0.0,
                                             7.5, -7.5]])
unary(N, "negateString", [s(t) for t in ["", "0", "-0", "+0", "  ", "  12  ", "Infinity", "-Infinity", "abc",
                                          "\u00a0", "\ufeff-3"]])
unary(N, "timesMinusOneString", [s(t) for t in ["", "0", "-0", "+0", "  ", "  12  ", "Infinity", "-Infinity",
                                                 "abc", "\u00a0", "\ufeff-3"]])
unary(N, "isIntegerNum", [num(x) for x in NUM_EDGES])
unary(N, "isIntegerString", [s(t) for t in ["5", "", "0", "-0", "1e3", "NaN"]])
unary(N, "safeAddBoundary", [num(x) for x in [0.0, 1.0, 2.0, -1.0, 3.0, -2.0, 4.0, 0.5]])
unary(N, "twoFiftyThreeRound", [num(x) for x in [0.0, 1.0, 2.0, 3.0, -1.0, -2.0, -0.0, 0.5, INF, NAN, 1e15]])
unary(N, "bigLiteralRemainder", [num(x) for x in [2.0, 3.0, 4.0, INF, -2.0, 0.5, -0.0]])
unary(N, "bigLiteralSum", [num(x) for x in [0.0, -0.0, 1.0, -1.0, 2.0, INF, NAN, 1e300]])
unary(N, "infinityProducts", [num(x) for x in NUM_EDGES])
fn(N, "zeroTimesInfinity", [(num(a), num(b)) for a, b in [(0.0, INF), (-0.0, INF), (INF, -0.0), (-0.0, 5.0),
                                                          (0.0, -5.0), (NAN, 0.0), (INF, INF), (-0.0, -0.0),
                                                          (1e308, 10.0), (5e-324, 0.5)]])
fn(N, "quotientSignedZero", [(num(a), num(b)) for a, b in [(0.0, 0.0), (-0.0, 1.0), (1.0, -0.0), (-0.0, -0.0),
                                                          (0.0, -INF), (INF, INF), (5.0, 0.0), (-5.0, 0.0),
                                                          (0.0, NAN), (1.0, INF)]])
unary(N, "nanConstantCompare", [num(x) for x in NUM_EDGES])
unary(N, "circleSquare", [num(x) for x in NUM_EDGES])

# enums.ts: the argument is unused (the functions return one folded member each)
E = "enums"
ENUM_ARGS = [num(0.0), num(1.0), num(-0.0), num(NAN), num(INF), num(-3.0)]
for name in ["enumNegZero", "enumNegZeroInverse", "enumBigMinusOne", "enumBigMinusTwo", "enumShiftWrap",
             "enumSignedShiftDown", "enumNegCountShift", "enumUnsignedShift", "enumUnsignedShiftHigh",
             "enumComplement", "enumComplementZero", "enumOverflowOr", "enumZeroTimesNegOne", "enumChainNegZero"]:
    unary(E, name, ENUM_ARGS)

# strings.ts
S = "strings"
for name in ["trimStartEdges", "trimEndEdges", "trimBothLength", "unitLength", "forOfSurrogatePairs", "forOfJoined"]:
    unary(S, name, [s(t) for t in STR_EDGES])
fn(S, "repeatCount", [(s(t), num(n)) for t, n in [("ab", 0.0), ("ab", -0.0), ("ab", 0.9), ("ab", 2.9),
                                                    ("ab", NAN), ("", 3.0), ("\u00e9", 1.5), ("ab", -0.5),
                                                    ("", 0.0), ("\ud83d\ude00", 2.0)]])
unary(S, "repeatEmptyReceiver", [num(x) for x in [0.0, -0.0, 2.5, NAN, 0.99, -0.5, 3.0]])
fn(S, "padWithFill", [(s(t), num(n)) for t, n in [("abc", NAN), ("abc", -0.0), ("abc", 3.9), ("", 4.0),
                                                  ("\u00e9", 5.0), ("\ud83d\ude00", 3.0), ("x", 0.5), ("x", 6.0)]])
fn(S, "padDefaultFill", [(s(t), num(n)) for t, n in [("abc", NAN), ("abc", -0.0), ("abc", 3.9), ("", 4.0),
                                                     ("\u00e9", 5.0), ("\ud83d\ude00", 3.0), ("x", 0.5),
                                                     ("x", 6.0)]])
fn(S, "codePointAtIndex", [(s(t), num(i)) for t, i in [("\ud83d\ude00", 0.0), ("\ud83d\ude00", 1.0),
                                                       ("\ud83d\ude00", -0.0), ("\ud83d\ude00", 1.9),
                                                       ("\ud83d", 0.0), ("\ude00\ud83d", 0.0),
                                                       ("\ude00\ud83d", 1.0), ("ab", NAN), ("ab", 2.0),
                                                       ("ab", -1.0), ("", 0.0)]])
fn(S, "lessThanSurrogates", [(s(a), s(b)) for a, b in STR_PAIRS])
fn(S, "lessEqualPrefix", [(s(a), s(b)) for a, b in STR_PAIRS])
fn(S, "greaterThanCodeUnits", [(s(a), s(b)) for a, b in STR_PAIRS])
PREFIX_PAIRS = [("", ""), ("a", ""), ("", "a"), ("ab", "abc"), ("ab", "ab"), ("\ud83d\ude00", "\ud83d"),
                ("\ud83d\ude00", "\ude00"), ("abc", "abcd")]
fn(S, "startsWithEmpty", [(s(a), s(b)) for a, b in PREFIX_PAIRS])
fn(S, "endsWithOverlong", [(s(a), s(b)) for a, b in PREFIX_PAIRS])
fn(S, "includesEmpty", [(s(a), s(b)) for a, b in PREFIX_PAIRS])
SPLIT_PAIRS = [("", ""), ("", ","), ("a,", ","), ("\ud83d\ude00", ""), ("ab", ""), (",,", ","), ("abc", "bc"),
               ("a\ud83d\ude00b", "\ud83d")]
fn(S, "splitByUnits", [(s(a), s(b)) for a, b in SPLIT_PAIRS])
fn(S, "splitCount", [(s(a), s(b)) for a, b in SPLIT_PAIRS])
unary(S, "templateNumber", [num(x) for x in NUM_EDGES])
fn(S, "templateNumberSum", [(num(a), num(b)) for a, b in [(-0.0, 0.0), (0.0, -0.0), (2.0 ** 53, 1.0),
                                                          (2.0 ** 53, 0.0), (NAN, 1.0), (INF, -INF), (0.1, 0.2),
                                                          (-0.0, -0.0), (2.0 ** 53 - 1, 1.0)]])
unary(S, "concatSignedZero", [num(x) for x in NUM_EDGES])
fn(S, "templateNullish", [(b, num(n)) for b in [T, F] for n in [0.0, -0.0, 1.0, -1.0, NAN, INF]])

# operators.ts
O = "operators"
unary(O, "plusDynamicMixed", [num(-0.0), num(NAN), UNDEF, NULL, T, s(""), arr(num(1.0), NULL), s("x")])
unary(O, "nullishKeepsZero", [num(0.0), num(-0.0), num(NAN), NULL, num(5.0), num(-5.0)])
unary(O, "orReplacesZero", [num(0.0), num(-0.0), num(NAN), NULL, num(5.0), num(-5.0)])
unary(O, "nullishKeepsEmpty", [s(""), NULL, s("x"), s("\ud83d\ude00"), s(" "), s("\u0000")])
unary(O, "orReplacesEmpty", [s(""), NULL, s("x"), s("\ud83d\ude00"), s(" "), s("\u0000")])
unary(O, "looseNullEq", [UNDEF, NULL, num(0.0), num(-0.0), num(NAN), s(""), T, F, s("null")])
unary(O, "looseNullNe", [UNDEF, NULL, num(0.0), num(-0.0), num(NAN), s(""), T, F, s("null")])
fn(O, "sameNullishness", [(a, b) for a, b in [(UNDEF, NULL), (NULL, NULL), (UNDEF, UNDEF), (num(0.0), NULL),
                                              (num(NAN), UNDEF), (s(""), UNDEF), (F, NULL), (num(-0.0), num(0.0))]])
fn(O, "strictZeroSign", [(num(a), num(b)) for a, b in [(0.0, -0.0), (-0.0, 0.0), (-0.0, -0.0), (NAN, NAN),
                                                       (NAN, 0.0), (INF, INF), (-INF, INF), (1.0, 1.0)]])
fn(O, "strictMixedTypes", [(a, b) for a, b in [(s("1"), num(1.0)), (UNDEF, NULL), (T, num(1.0)), (s(""), s("")),
                                               (NULL, NULL), (num(0.0), num(-0.0)), (F, num(0.0)),
                                               (UNDEF, UNDEF), (num(NAN), num(NAN))]])
unary(O, "strictNaNSelf", [num(x) for x in NUM_EDGES])
unary(O, "truthyDouble", [num(0.0), num(-0.0), num(NAN), s(""), s("0"), s(" "), NULL, UNDEF, T, F, num(-1.0)])
fn(O, "andKeepsFalsy", [(num(a), num(b)) for a, b in [(-0.0, 5.0), (NAN, 7.0), (0.0, NAN), (5.0, NAN), (5.0, 0.0),
                                                     (-0.0, -0.0), (1.0, -0.0), (INF, 0.0)]])
fn(O, "orPicksRight", [(num(a), num(b)) for a, b in [(-0.0, 5.0), (NAN, 7.0), (0.0, NAN), (5.0, NAN), (5.0, 0.0),
                                                    (-0.0, -0.0), (1.0, -0.0), (INF, 0.0)]])
unary(O, "typeOfEdges", [UNDEF, NULL, T, num(0.0), num(-0.0), num(NAN), s(""), s("x"), arr(), arr(num(1.0))])
unary(O, "unaryPlusEdges", [UNDEF, NULL, T, F, s(""), s("   "), s("\u00a0"), s("0"), s("-0"), num(-0.0),
                            s("Infinity"), s("abc")])
unary(O, "addBoolAny", [NULL, UNDEF, s("2"), num(5.0), F, T, num(NAN), s("")])
fn(O, "plusTemplateMix", [(a, b) for a, b in [(num(-0.0), s("x")), (NULL, s("")), (UNDEF, s("u")),
                                              (num(NAN), s("n")), (T, s("t")), (arr(num(1.0), NULL), s("|")),
                                              (s("a"), s("b")), (num(INF), s("!"))]])

# patterns.ts
P = "patterns"
unary(P, "spreadStringUnits", [s(t) for t in STR_EDGES])
unary(P, "defaultOnlyUndefined", [UNDEF, NULL, num(NAN), num(-0.0), s(""), F])
unary(P, "arrayDefaultNull", [UNDEF, NULL, s(""), F, num(0.0), T])
unary(P, "defaultNaNSlot", [num(x) for x in NUM_EDGES[:8]])
fn(P, "restCount", [(num(1.0),), (num(1.0), num(2.0)), (num(-0.0),), (num(NAN), num(1.0), num(2.0), num(3.0)),
                    (num(0.0),), (num(INF), num(-0.0))])
unary(P, "spreadTwice", [arr(), arr(num(-0.0)), arr(num(NAN), num(1.0)), arr(num(5.0)),
                         arr(num(-0.0), num(0.5)), arr(num(INF), num(-INF))])
unary(P, "spreadOverride", [UNDEF, NULL, num(NAN), num(-0.0), s("x"), F, arr(num(1.0))])

# arrays.ts
A = "arrays"
unary(A, "reduceNoInitSum", [arr(), arr(num(-0.0)), arr(num(-0.0), num(-0.0)), arr(num(1.0), num(-1.0)),
                             arr(num(NAN), num(1.0)), arr(num(INF), num(-INF)), arr(num(5.0))])
unary(A, "reduceWithInitSum", [arr(), arr(num(-0.0)), arr(num(INF), num(-INF)), arr(num(0.1), num(0.2)),
                               arr(num(-0.0), num(0.0)), arr(num(2.0 ** 53), num(1.0), num(1.0))])
unary(A, "reduceConcatUnits", [arr(), arr(s("\ud83d"), s("\ude00")), arr(s(""), s("")), arr(s("a"), s("")),
                               arr(s("\ud83d\ude00"), s("\uffff")), arr(s("\u00e9"), s("e\u0301"))])
unary(A, "reduceProductOne", [arr(), arr(num(0.0), num(INF)), arr(num(-0.0)), arr(num(-0.0), num(5.0)),
                              arr(num(NAN), num(0.0)), arr(num(-2.0), num(-0.0), num(3.0))])
unary(A, "flatOneLevel", [arr(), arr(arr(), arr()), arr(num(1.0), arr(num(2.0), arr(num(3.0)))),
                          arr(arr(NULL, UNDEF)), arr(num(NAN), arr(num(-0.0))), arr(s("ab"), arr(s("c")))])
unary(A, "flatMapPairs", [arr(), arr(num(-0.0)), arr(num(0.0)), arr(num(NAN), num(INF)), arr(num(5.0), num(-5.0)),
                          arr(num(-0.0), num(-0.0))])
unary(A, "flatMapScalars", [arr(s("ab"), num(1.0)), arr(arr(num(1.0), num(2.0)), num(3.0)), arr(NULL, UNDEF),
                            arr(arr(), s("")), arr(F, num(-0.0)), arr(arr(arr(num(1.0))))])
unary(A, "setSizeSameValueZero", [arr(), arr(num(NAN), num(NAN)), arr(num(0.0), num(-0.0)), arr(num(-0.0)),
                                  arr(num(1.0), num(1.0), num(-1.0)), arr(num(INF), num(INF), num(-INF))])
PAIRS_SET = [(arr(num(0.0)), num(-0.0)), (arr(num(-0.0)), num(0.0)), (arr(num(NAN)), num(NAN)),
             (arr(num(1.0)), num(NAN)), (arr(), num(0.0)), (arr(num(INF)), num(INF)),
             (arr(num(NAN), num(-0.0)), num(0.0))]
fn(A, "setHasSignedZero", [(a, b) for a, b in PAIRS_SET])
fn(A, "includesNaNZero", [(a, b) for a, b in PAIRS_SET])
unary(A, "joinNestedNulls", [arr(), arr(NULL), arr(arr(num(1.0), num(2.0)), NULL, arr(), s("x")),
                             arr(UNDEF, UNDEF), arr(num(-0.0), num(NAN)), arr(arr(NULL, arr(num(3.0))))])
unary(A, "mapWithIndexSum", [arr(), arr(num(-0.0)), arr(num(-0.0), num(-0.0)), arr(num(NAN), num(1.0)),
                             arr(num(INF), num(-INF)), arr(num(0.5), num(0.5), num(0.5))])
unary(A, "filterFalsyEdges", [arr(num(0.0), num(-0.0), num(NAN), s(""), s("0"), NULL, UNDEF, num(1.0)),
                              arr(s("x"), s("")), arr(F, T), arr(s("\u0000")), arr(num(NAN)), arr(s(" "), num(-1.0))])
unary(A, "filterPredicateNaN", [arr(num(NAN), num(-0.0), num(0.0), num(1.0)), arr(num(2.0), num(-2.0)), arr(),
                                arr(num(0.5)), arr(num(-0.0)), arr(num(NAN))])

here = os.path.dirname(os.path.abspath(__file__))
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "cases.tsv")
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join("\t".join(c) for c in cases) + "\n")

per = {k: sum(1 for c in cases if c[1] == k) for k in functions}
print(len(cases), "cases", len(functions), "functions", "min per function", min(per.values()))
