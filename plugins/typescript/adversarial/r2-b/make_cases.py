# Writes the agreement cases of the r2-b adversarial project (WG-6627), one line per case, in the format read by
# plugins/typescript/agreement/driver.mjs: id TAB key TAB argument TAB ... (the value encoding of
# plugins/typescript/agreement/make_web_cases.py, with astral characters split into UTF-16 units).
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Deterministic: no random draws, no clock, no environment. The script also checks that every exported function
# of src/*.ts has at least six cases, and fails otherwise.
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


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


def rec(*pairs):
    return "rec:{" + ",".join(hx(k) + "=" + v for k, v in pairs) + "}"


UNDEF, NULL, T, F = "undef", "null", "bool:1", "bool:0"
NAN = float("nan")
NEG0 = -0.0
INF = float("inf")

L = "src/loops.ts:"
B = "src/bindings.ts:"
P = "src/patterns.ts:"
R = "src/records.ts:"
A = "src/arrays.ts:"
O = "src/operators.ts:"
ST = "src/strings.ts:"
LV = "src/levels.ts:"
CH = "src/chain.ts:"
CB = "src/consts-b.ts:"
EC = "src/enum-consts.ts:"

cases = []


def case(key, *args):
    cases.append([key] + list(args))


# loops.ts
for n in [-2, 0, 1, 2, 3, 5, 10]:
    case(L + "innerBreakOnly", num(n))
for n in [0, 1, 2, 7, 10, -3, 100]:
    case(L + "continueRunsUpdate", num(n))
for xs in [[], [1, -2, 3], [-1, -1], [0, 5, -7, 9], [2, 2, 2, 2, 2, 2], [-4, 6]]:
    case(L + "whileContinueSkipsTail", arr(*[num(x) for x in xs]))
rows = lambda *rs: arr(*[arr(*[num(x) for x in r]) for r in rs])
case(L + "returnFromNestedLoops", rows([1, 2], [3, 4]), num(3))
case(L + "returnFromNestedLoops", rows([1, 2], [3, 4]), num(9))
case(L + "returnFromNestedLoops", rows([], [5]), num(5))
case(L + "returnFromNestedLoops", arr(), num(1))
case(L + "returnFromNestedLoops", rows([1], [], [1, 2]), num(1))
case(L + "returnFromNestedLoops", rows([NAN]), num(NAN))
case(L + "returnFromNestedLoops", rows([0, NEG0], [7]), num(0))
for x in [5, 0, -4, 1, 100, -1000]:
    case(L + "returnInsideTry", num(x))
for xs in [[], [1, 2, 3], [-1, 2, -3, 4], [0, NEG0, 5], [-5, -5], [10, -1, 0]]:
    case(L + "catchInsideLoop", arr(*[num(x) for x in xs]))
for x in [0, 1, 5, -3, 10, 100, NAN]:
    case(L + "rethrowToOuter", num(x))
for xs in [[], [1, 2, 3], [4, 0, 5], [0, 1], [7, 7, 0, 9], [-1, 3, 0]]:
    case(L + "breakFromCatch", arr(*[num(x) for x in xs]))
case(L + "codePointsBeforeStop", s("a\U0001F600b"), s("b"))
case(L + "codePointsBeforeStop", s("abc"), s("c"))
case(L + "codePointsBeforeStop", s("\U0001F600\U0001F600x"), s("x"))
case(L + "codePointsBeforeStop", s(""), s("a"))
case(L + "codePointsBeforeStop", s("ééé"), s("é"))
case(L + "codePointsBeforeStop", s("a\U0001F600b"), s("\ud83d"))
for xs in [[], [3, -1, 0, 5], [-2, -2], [1], [0, 0, 4, 0, 9]]:
    case(L + "bodyLocalIsFresh", arr(*[num(x) for x in xs]))
case(L + "bodyLocalIsFresh", arr(num(2), num(-1), num(6), num(-8)))
for xs in [[], [3, 6, 9], [1, 2, 4], [-3, 0, 300], [12, 1, 6, 7, 3]]:
    case(L + "assignedOnOneBranch", arr(*[num(x) for x in xs]))
case(L + "assignedOnOneBranch", arr(num(7), num(1)))
for xs in [[], [1], [0, 5, 2], [3, 4, -1], [2, 2], [-5, -6, 7]]:
    case(L + "forOfSeesPushed", arr(*[num(x) for x in xs]))
for x in [0, 1, -3, 100, 7, -1]:
    case(L + "shadowedBlock", num(x))
for n in [0, 1, 2, 5, 10, 3]:
    case(L + "loopShadowsOuter", num(n))
for n in [0, 1, 2, 3, 4, 5]:
    case(L + "flagEmulatedOuterContinue", num(n))
for n in [0, 1, 3, 4, 5, 7]:
    case(L + "throwFromCallee", num(n))

# bindings.ts
for xs in [[], [1], [1, 2, 3], [-5, 0], [9, NEG0], [4, 4]]:
    case(B + "arrayAliasPush", arr(*[num(x) for x in xs]))
for x in [0, 1, -2, 7, 1000, -1]:
    case(B + "recordAliasWrite", num(x))
for x in [0, 5, -3, 9, 1000, 2]:
    case(B + "spreadCopyIndependent", num(x))
for x in [0, 1, 2, -1, 7, 100]:
    case(B + "objectIdentity", num(x))
for x in [0, 1, -1, 42, 7, 5]:
    case(B + "identityThroughArray", num(x))
for xs in [[], [1], [5, 6], [0, 0, 0], [9], [-1, -2, -3, -4]]:
    case(B + "arrayIdentityAfterMutation", arr(*[num(x) for x in xs]))
for x in [0, 1, 2, 5, -3, 10]:
    case(B + "reassignNotMutate", num(x))

# patterns.ts
case(P + "defaultsReferEarlier", rec())
case(P + "defaultsReferEarlier", rec(("a", num(3))))
case(P + "defaultsReferEarlier", rec(("a", num(2)), ("c", rec(("d", num(5))))))
case(P + "defaultsReferEarlier", rec(("c", rec())))
case(P + "defaultsReferEarlier", rec(("c", rec(("d", NULL)))))
case(P + "defaultsReferEarlier", rec(("a", NULL)))
case(P + "defaultsReferEarlier", rec(("a", UNDEF), ("c", rec(("d", UNDEF)))))
case(P + "nullKeepsNoDefault", rec(("a", NULL)))
case(P + "nullKeepsNoDefault", rec())
case(P + "nullKeepsNoDefault", rec(("a", num(0))))
case(P + "nullKeepsNoDefault", rec(("a", num(7))))
case(P + "nullKeepsNoDefault", rec(("a", UNDEF)))
case(P + "nullKeepsNoDefault", rec(("a", num(-3))))
case(P + "arrayHolesDefaults", arr(num(1), num(2), num(3)))
case(P + "arrayHolesDefaults", arr(num(1)))
case(P + "arrayHolesDefaults", arr())
case(P + "arrayHolesDefaults", arr(num(4), num(5)))
case(P + "arrayHolesDefaults", arr(num(-1), num(0), num(0)))
case(P + "arrayHolesDefaults", arr(num(2), UNDEF, UNDEF))
case(P + "paramDefaultFromEarlier", num(1), UNDEF, UNDEF)
case(P + "paramDefaultFromEarlier", num(2), num(5), UNDEF)
case(P + "paramDefaultFromEarlier", num(3), num(0), num(9))
case(P + "paramDefaultFromEarlier", num(0), UNDEF, num(4))
case(P + "paramDefaultFromEarlier", num(-1), UNDEF, UNDEF)
case(P + "paramDefaultFromEarlier", num(2), num(7), num(7))
case(P + "destructuredParam", rec())
case(P + "destructuredParam", rec(("p", num(5))))
case(P + "destructuredParam", rec(("q", num(0))))
case(P + "destructuredParam", rec(("p", NULL)))
case(P + "destructuredParam", rec(("p", num(1)), ("q", num(9))))
case(P + "destructuredParam", rec(("p", UNDEF), ("q", UNDEF)))
case(P + "nestedArrayDefault", rec())
case(P + "nestedArrayDefault", rec(("pair", arr(num(4)))))
case(P + "nestedArrayDefault", rec(("pair", arr(num(4), num(9)))))
case(P + "nestedArrayDefault", rec(("pair", arr())))
case(P + "nestedArrayDefault", rec(("pair", arr(num(0), UNDEF))))
case(P + "nestedArrayDefault", rec(("pair", arr(num(2), num(-2)))))

# records.ts
for x, y in [(1, 2), (0, 0), (-5, 3), (10, 20), (7, -7), (4, 4)]:
    case(R + "recordKeyOrder", num(x), num(y))
for x in [0, 1, -4, 9, 100, 2]:
    case(R + "overwriteKeepsPosition", num(x))
case(R + "spreadThenOverride", rec())
case(R + "spreadThenOverride", rec(("a", num(1)), ("b", num(2))))
case(R + "spreadThenOverride", rec(("b", num(5)), ("a", num(0))))
case(R + "spreadThenOverride", rec(("z", num(-1))))
case(R + "spreadThenOverride", rec(("c", num(3)), ("a", num(4))))
case(R + "spreadThenOverride", rec(("2", num(7)), ("a", num(8))))
case(R + "explicitThenSpread", rec())
case(R + "explicitThenSpread", rec(("a", num(1)), ("b", num(2))))
case(R + "explicitThenSpread", rec(("b", num(5)), ("a", num(0))))
case(R + "explicitThenSpread", rec(("z", num(-1))))
case(R + "explicitThenSpread", rec(("c", num(3)), ("a", num(4))))
case(R + "explicitThenSpread", rec(("2", num(7)), ("a", num(8))))
case(R + "recordIndexKeys", rec())
case(R + "recordIndexKeys", rec(("10", num(3)), ("9", num(4))))
case(R + "recordIndexKeys", rec(("9", num(1))))
case(R + "recordIndexKeys", rec(("10", num(2))))
case(R + "recordIndexKeys", rec(("a", num(5))))
case(R + "recordIndexKeys", rec(("10", num(0)), ("9", num(0))))

# arrays.ts
case(A + "includesSameValueZero", arr(), num(0))
case(A + "includesSameValueZero", arr(num(NAN)), num(NAN))
case(A + "includesSameValueZero", arr(num(NEG0)), num(0))
case(A + "includesSameValueZero", arr(num(1), num(2), num(3)), num(2))
case(A + "includesSameValueZero", arr(num(5)), num(7))
case(A + "includesSameValueZero", arr(num(7), num(0)), num(NEG0))
case(A + "includesSameValueZero", arr(num(NAN), num(0)), num(NAN))
case(A + "joinNullish", arr())
case(A + "joinNullish", arr(num(1), UNDEF, NULL, s("a")))
case(A + "joinNullish", arr(NULL, NULL))
case(A + "joinNullish", arr(UNDEF))
case(A + "joinNullish", arr(num(1), num(2)))
case(A + "joinNullish", arr(s(""), num(0)))
case(A + "joinNullish", arr(s("é"), num(3)))
case(A + "filterTruthy", arr(num(0), num(1), s(""), s("a"), NULL, UNDEF))
case(A + "filterTruthy", arr(num(NAN), num(-1)))
case(A + "filterTruthy", arr())
case(A + "filterTruthy", arr(s("0")))
case(A + "filterTruthy", arr(num(NEG0)))
case(A + "filterTruthy", arr(s("\U0001F600"), num(2)))
case(A + "reduceNoInit", arr(num(10), num(2), num(3)))
case(A + "reduceNoInit", arr(num(7)))
case(A + "reduceNoInit", arr(num(1), num(2), num(3), num(4)))
case(A + "reduceNoInit", arr(num(-5), num(5)))
case(A + "reduceNoInit", arr(num(NAN), num(1)))
case(A + "reduceNoInit", arr(num(0), num(NEG0)))
case(A + "reduceWithInit", arr(), num(5))
case(A + "reduceWithInit", arr(num(1), num(2), num(3)), num(0))
case(A + "reduceWithInit", arr(num(4)), num(9))
case(A + "reduceWithInit", arr(num(-1), num(0)), num(1))
case(A + "reduceWithInit", arr(num(0), num(0), num(1)), num(-7))
case(A + "reduceWithInit", arr(num(9), num(9)), UNDEF)
for xs in [[], [1, 2, 3], [5], [-1, -1], [0, 0, 0, 0], [7, 8]]:
    case(A + "mapWithIndex", arr(*[num(x) for x in xs]))
case(A + "flatDeep", arr())
case(A + "flatDeep", arr(arr(num(1), num(2)), arr(), arr(num(3))))
case(A + "flatDeep", arr(arr()))
case(A + "flatDeep", arr(arr(num(1)), arr(num(2), num(2))))
case(A + "flatDeep", arr(arr(num(0)), arr(num(NEG0))))
case(A + "flatDeep", arr(arr(), arr()))
case(A + "flatMapFilter", arr())
case(A + "flatMapFilter", arr(num(1), num(-2), num(3)))
case(A + "flatMapFilter", arr(num(0)))
case(A + "flatMapFilter", arr(num(-1), num(-1)))
case(A + "flatMapFilter", arr(num(5), num(0), num(0), num(9)))
case(A + "flatMapFilter", arr(num(NAN), num(1)))
case(A + "concatArrayString", arr(), num(0))
case(A + "concatArrayString", arr(num(1), NULL, UNDEF, num(2)), num(3))
case(A + "concatArrayString", arr(NULL), num(1))
case(A + "concatArrayString", arr(num(NEG0), num(7)), num(5))
case(A + "concatArrayString", arr(UNDEF, UNDEF), num(-2))
case(A + "concatArrayString", arr(num(10)), num(100))

# operators.ts
for a, b in [(-4, 2), (4, 2), (-5, 2), (0, 3), (7, -7), (-6, 3), (5, 0)]:
    case(O + "remainderNegativeZero", num(a), num(b))
for x in [NAN, 0, NEG0, 1, -1, INF]:
    case(O + "strictEqualitySpecials", num(x))
case(O + "orReturnsOperand", num(0), s(""))
case(O + "orReturnsOperand", num(NAN), s("x"))
case(O + "orReturnsOperand", num(3), s(""))
case(O + "orReturnsOperand", num(5), s("b"))
case(O + "orReturnsOperand", num(0), s("0"))
case(O + "orReturnsOperand", num(-2), s("é"))
case(O + "nullishKeepsFalsy", UNDEF, NULL)
case(O + "nullishKeepsFalsy", NULL, s(""))
case(O + "nullishKeepsFalsy", num(0), s("a"))
case(O + "nullishKeepsFalsy", num(NEG0), NULL)
case(O + "nullishKeepsFalsy", num(4), s("é"))
case(O + "nullishKeepsFalsy", UNDEF, s("x"))
case(O + "mixedComparison", s("10"), num(9))
case(O + "mixedComparison", s("9"), num(10))
case(O + "mixedComparison", s("abc"), num(1))
case(O + "mixedComparison", s(""), num(0))
case(O + "mixedComparison", s("5"), num(5))
case(O + "mixedComparison", s(" 3 "), num(3))
case(O + "typeofNullish", UNDEF)
case(O + "typeofNullish", NULL)
case(O + "typeofNullish", num(0))
case(O + "typeofNullish", num(7))
case(O + "typeofNullish", num(NAN))
case(O + "typeofNullish", num(-1))
case(O + "scaleOptional", num(3), UNDEF)
case(O + "scaleOptional", num(3), num(4))
case(O + "scaleOptional", num(0), UNDEF)
case(O + "scaleOptional", num(-2), num(0))
case(O + "scaleOptional", num(5), NULL)
case(O + "scaleOptional", num(7), num(-1))

# strings.ts
case(ST + "templateNullish", UNDEF, s("a"))
case(ST + "templateNullish", NULL, s("b"))
case(ST + "templateNullish", num(3), s(""))
case(ST + "templateNullish", num(NEG0), s("é"))
case(ST + "templateNullish", num(0), s("x"))
case(ST + "templateNullish", num(12), s(""))
case(ST + "splitUnits", s(""))
case(ST + "splitUnits", s("ab"))
case(ST + "splitUnits", s("a\U0001F600b"))
case(ST + "splitUnits", s("\U0001F600"))
case(ST + "splitUnits", s("é"))
case(ST + "splitUnits", s("\ud83d"))
case(ST + "padStartFiller", s("x"), num(5))
case(ST + "padStartFiller", s("abc"), num(2))
case(ST + "padStartFiller", s(""), num(4))
case(ST + "padStartFiller", s("\U0001F600"), num(4))
case(ST + "padStartFiller", s("é"), num(0))
case(ST + "padStartFiller", s("z"), num(1))
case(ST + "trimBoth", s("  a b  "))
case(ST + "trimBoth", s(" x "))
case(ST + "trimBoth", s("﻿y "))
case(ST + "trimBoth", s(""))
case(ST + "trimBoth", s("\t\n z \r"))
case(ST + "trimBoth", s("​q"))

# levels.ts, chain.ts, consts-b.ts, enum-consts.ts
for x in [0, 1, 5, 6, 7, -1]:
    case(LV + "levelCode", num(x))
for x in [0, 5, 6, 1, -1, 7]:
    case(LV + "levelName", num(x))
case(LV + "tagIsOk", s("ok"))
case(LV + "tagIsOk", s("bad"))
case(LV + "tagIsOk", s("Ok"))
case(LV + "tagIsOk", UNDEF)
case(LV + "tagIsOk", NULL)
case(LV + "tagIsOk", s(""))
for x in [0, 1, -3, 10, 2, 100]:
    case(LV + "levelSpan", num(x))
for x in [0, 1, 2, -2, 50, 9]:
    case(CH + "viaReexport", num(x))
for x in [0, 1, -2, 5, 10, 100]:
    case(CH + "viaStarReexport", num(x))
for x in [0, 1, -2, 5, 10, 100]:
    case(CH + "viaNamespaceImport", num(x))
for x in [0, 1, -3, 2, 10, 50]:
    case(CH + "viaFunctionOfOtherModule", num(x))
for x in [0, 1, -3, 2, 10, 50]:
    case(CB + "totalWith", num(x))
for x in [0, 1, -3, 2, 10, 50]:
    case(CB + "topWith", num(x))
for x in [0, 1, -3, 2, 10, 50]:
    case(EC + "levelTop", num(x))


def exported_functions():
    found = []
    src = os.path.join(HERE, "src")
    for name in sorted(os.listdir(src)):
        if not name.endswith(".ts"):
            continue
        with open(os.path.join(src, name), encoding="utf-8") as f:
            for m in re.finditer(r"^export function (\w+)", f.read(), re.M):
                found.append("src/%s:%s" % (name, m.group(1)))
    return found


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "cases.tsv")
    counts = {}
    for key, *_ in cases:
        counts[key] = counts.get(key, 0) + 1
    exported = exported_functions()
    missing = [k for k in exported if counts.get(k, 0) < 6]
    unknown = [k for k in counts if k not in exported]
    if missing or unknown:
        raise SystemExit("case check failed: under-covered %r, unknown %r" % (missing, unknown))
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        for i, (key, *args) in enumerate(cases):
            f.write("\t".join(["r2b%04d" % i, key] + args) + "\n")
    print("functions %d cases %d" % (len(exported), len(cases)))


if __name__ == "__main__":
    main()
