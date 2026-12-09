# Writes the agreement cases of the r3-b adversarial project (WG-6631), one line per case, in the format read by
# plugins/typescript/agreement/driver.mjs: id TAB key TAB argument TAB ... (the value encoding of
# plugins/typescript/agreement/make_web_cases.py).
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Deterministic: no random draws, no clock, no environment. Numbers are binary64 bit patterns; strings are UTF-16 units.
# Each case key is src/<file>.ts:<name>, where <file> is the file that defines <name> (checked below).
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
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


def s(t):
    return "str:" + "".join("%04x" % u for u in units(t))


def arr(*xs):
    return "arr:[" + ",".join(xs) + "]"


# Input texts for the regular expressions: the empty string, runs of the letters the patterns name, line terminators
# (LF and U+2028), a surrogate pair, a lone high surrogate, a non-ASCII letter and an underscore (a word character).
RE_IN = ["", "a", "b", "aa", "ab", "ba", "aab", "abab", "baaac", "a,b,,c", "a\nb", "a b", "x<a>y<bb>",
         "a😀b", "😀", "ab ab_", "a\n", "éa", "bbb", "\ud83d"]

# Numbers at the edges: signed zeros, NaN, the infinities, the fraction and the sign of the operands.
NUM_E = [0.0, -0.0, NAN, INF, -INF, 1.0, -1.0, 1.5, -1.5, 2.0, 3.0, -3.0, 5.5, -5.5, 2.0 ** 53, -(2.0 ** 53)]

funcs = []
cases = []


def defined_in(file, name):
    with open(os.path.join(HERE, "src", file + ".ts"), encoding="utf-8") as f:
        return re.search(r"^export function " + re.escape(name) + r"\(", f.read(), re.M) is not None


def fn(file, name, rows):
    if not defined_in(file, name):
        raise SystemExit("key does not match a definition: src/%s.ts:%s" % (file, name))
    if len(rows) < 6:
        raise SystemExit("fewer than six cases: %s" % name)
    key = "src/%s.ts:%s" % (file, name)
    funcs.append(key)
    for row in rows:
        cases.append(["c%04d" % len(cases), key] + list(row))


def unary(file, name, values):
    fn(file, name, [(v,) for v in values])


def pairs(file, name, ps):
    fn(file, name, [tuple(p) for p in ps])


R = "regex"
RE_S = [s(t) for t in RE_IN]
for name in ["emptyGlobalReplace", "emptyGlobalMatch", "stickyTestFresh", "stickyGlobalReplace", "stickySearch",
             "splitEmptyInput", "lazySplit", "greedySplit", "stickySplit", "splitDotUnits",
             "replaceAmpersandBrackets", "replaceDollarEscape", "replaceOverflowGroup", "replaceZeroGroup",
             "replaceLeadingZeroGroup", "replaceNonParticipating", "replaceZeroArgCallback", "replaceEmptyCallback",
             "replaceNumberResult", "replaceUndefinedResult", "matchGlobalGroups", "searchNoMatch",
             "replaceDotAstral", "backrefUndefinedGroup", "quantifiedGroupReset", "lookaheadKeepsNext",
             "negativeLookaheadEnd", "caretNoMultiline", "caretMultiline", "dotNoDotAll", "dotWithDotAll",
             "lazyStripTags", "dollarAtEnd", "wordBoundaryWhole", "emptyClassNever", "negatedEmptyClassAll",
             "backspaceClass", "hexAndControlEscapes", "nulEscape", "escapedSlashes", "alternationFirst"]:
    unary(R, name, RE_S)

S = "strings"
SLICE_S = [s(t) for t in ["ab😀c", "", "xé"]]
fn(S, "sliceStartEdges", [(t, num(a)) for t in SLICE_S[:2] for a in [NAN, -0.0, 1.5, -1.0, -2.5, INF, -INF, 3.9]])
pairs(S, "sliceFractionalPair", [(s("a😀b"), num(a), num(b)) for a, b in
                                 [(0.5, 1.5), (-0.5, 2.9), (NAN, 2.0), (1.0, -1.0), (-3.0, INF), (2.0, 0.0)]])
pairs(S, "includesOverlap", [(s(a), s(b)) for a, b in [("aaa", "aa"), ("", ""), ("ab", "ba"), ("😀", "\ud83d"),
                                                      ("a", ""), ("x\ude00", "\ude00")]])
fn(S, "joinNumbers", [(arr(),), (arr(num(-0.0)),), (arr(num(NAN), num(1e21), num(0.1)),),
                      (arr(num(5.0), num(-0.0)),), (arr(num(INF), num(-INF)),), (arr(num(1e-7), num(0.000001)),),
                      (arr(num(2.0 ** 53)),)])
fn(S, "joinMixed", [(arr(NULL, UNDEF, T, s("x")),), (arr(),), (arr(UNDEF),), (arr(F, NULL),),
                    (arr(s("a"), arr(num(1.0), NULL)),), (arr(num(-0.0), s("")),), (arr(s("p"), s("")),)])
pairs(S, "templateBoolUndefined", [(T, UNDEF), (F, NULL), (T, NULL), (F, UNDEF), (T, num(-0.0)), (F, s("")),
                                   (T, arr())])
unary(S, "trimEndThenLength", [s(t) for t in ["ab  ", "😀　", "﻿x  ", "", "a ", "x\ud83d"]])
pairs(S, "startsWithHalf", [(s(a), s(b)) for a, b in [("😀", "\ud83d"), ("😀", "😀"),
                                                      ("\ud83d", "😀"), ("", ""), ("ab", "abc"),
                                                      ("\ude00\ud83d", "\ude00")]])
pairs(S, "codePointPastEnd", [(s("ab"), num(2.0)), (s("ab"), num(1.0)), (s("ab"), num(1.5)), (s(""), num(0.0)),
                              (s("😀"), num(2.0)), (s("😀"), num(-1.0)),
                              (s("😀"), num(0.9))])

C = "compare"
pairs(C, "ltMixedNumeric", [(s("10"), num(9.0)), (num(9.0), s("10")), (s("9"), s("10")), (s(""), num(0.0)),
                            (s("  "), num(-1.0)), (s(" 2 "), s("10")), (s("abc"), s("abd")), (NULL, num(-1.0)),
                            (UNDEF, num(0.0)), (T, s("1")), (s("a"), s("b")), (s("\ud83d"), s("￿")),
                            (s("😀"), s("￿"))])
pairs(C, "leNullUndefined", [(NULL, NULL), (NULL, num(0.0)), (UNDEF, UNDEF), (UNDEF, NULL), (num(NAN), num(NAN)),
                             (s(""), s("")), (T, num(1.0)), (s("b"), s("a")), (NULL, UNDEF), (num(-0.0), NULL)])
pairs(C, "gtStringNumber", [(NULL, num(0.0)), (num(-0.0), num(0.0)), (s("2"), s("10")), (s("2"), num(10.0)),
                            (num(NAN), num(1.0)), (s("\ud83d"), s("￿")), (s("b"), s("a")), (UNDEF, num(0.0)),
                            (s(""), NULL), (T, num(0.5))])
pairs(C, "geEmptyFalse", [(s(""), NULL), (F, s("")), (NULL, F), (s("a"), s("a")), (s("abc"), num(NAN)),
                          (UNDEF, num(0.0)), (num(-0.0), s("")), (s("0"), F), (T, num(1.0)), (s("x"), s("y"))])
NUM_PAIRS = [(0.0, -0.0), (-0.0, 0.0), (NAN, 1.0), (1.0, NAN), (INF, INF), (-INF, INF), (2.0, 1.0), (1.0, 2.0),
             (-0.0, -0.0), (INF, 1e308)]
for name in ["numGt", "numGe", "numLt", "numLe"]:
    pairs(C, name, [(num(a), num(b)) for a, b in NUM_PAIRS])

N = "numbers"
pairs(N, "remNegDividend", [(num(a), num(b)) for a, b in [(-7.0, 3.0), (-6.0, 3.0), (-0.5, 0.25), (-5.5, 2.0),
                                                          (-1e300, 3.0), (-3.0, INF), (-0.0, 5.0), (-7.0, -3.0)]])
pairs(N, "remNegDivisor", [(num(a), num(b)) for a, b in [(7.0, -3.0), (6.0, -3.0), (0.5, -0.25), (5.5, -2.0),
                                                         (1e300, -3.0), (3.0, -INF), (0.0, -5.0), (7.0, 3.0)]])
pairs(N, "remZeroOperands", [(num(a), num(b)) for a, b in [(0.0, 5.0), (-0.0, 5.0), (5.0, 0.0), (0.0, 0.0),
                                                          (-0.0, -0.0), (5.0, -0.0), (0.0, -5.0), (-5.0, -0.0)]])
pairs(N, "remFractional", [(num(a), num(b)) for a, b in [(5.5, 2.0), (-5.5, 2.0), (0.1, 0.03), (1.0, 0.1),
                                                        (2.5, 0.5), (1e-7, 3.0), (10.0, 0.3), (7.25, -1.5)]])
pairs(N, "remInfiniteOperand", [(num(a), num(b)) for a, b in [(INF, 2.0), (2.0, INF), (-2.0, INF), (INF, INF),
                                                             (NAN, INF), (0.0, INF), (-0.0, -INF), (5.0, -INF)]])
pairs(N, "remStringOperand", [(s("7"), num(3.0)), (s("-7"), num(3.0)), (s(" 8 "), num(3.0)), (s(""), num(2.0)),
                              (s("x"), num(2.0)), (s("-0"), num(5.0)), (s("Infinity"), num(2.0)),
                              (s(" 9 "), num(4.0))])
pairs(N, "remPrimitiveOperands", [(T, num(2.0)), (F, num(3.0)), (UNDEF, num(2.0)), (NULL, num(2.0)),
                                  (num(3.0), NULL), (T, F), (NULL, UNDEF), (s("5"), T), (num(-0.0), T)])

B = "bits"
for name in ["bitsShiftByThirtyTwo", "bitsShiftByNegativeOne", "bitsUnsignedMinusOne", "bitsXorNegativeOne",
             "bitsWrapAddOne", "bitsLargeOr", "bitsLargeNegativeOr", "bitsAndSignMask"]:
    unary(B, name, [num(x) for x in [0.0, 1.0, -0.0, NAN, INF, -3.0]])

with open(os.path.join(HERE, "cases.tsv") if len(sys.argv) < 2 else sys.argv[1], "w", encoding="utf-8",
          newline="\n") as out:
    for row in cases:
        out.write("\t".join(row) + "\n")
