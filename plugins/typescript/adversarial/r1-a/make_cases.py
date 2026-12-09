# Writes the agreement cases of the r1-a adversarial project (WG-6622), one line per case, in the format read by
# plugins/typescript/agreement/driver.mjs: id TAB key TAB argument TAB ... (the same value encoding as
# plugins/typescript/agreement/make_web_cases.py).
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Deterministic: no random draws, no clock, no environment. Numbers are binary64 bit patterns; strings are UTF-16 units.
import os
import struct
import sys

SURROGATE_EMOJI = "\U0001F600"
E_ACUTE = "é"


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
INF = float("inf")

O = "src/operators.ts:"
N = "src/numbers.ts:"
S = "src/strings.ts:"
ST = "src/statements.ts:"
P = "src/patterns.ts:"
I = "src/iteration.ts:"

cases = []


def case(key, *args):
    cases.append(["a%04d" % len(cases), key] + list(args))


# operators.ts
case(O + "looseEquals", num(1), s("1"))
case(O + "looseEquals", UNDEF, NULL)
case(O + "looseEquals", num(0), s(""))
case(O + "looseEquals", s("a"), num(NAN))
case(O + "looseEquals", T, num(1))
case(O + "sameArrayIdentity", arr(num(1), num(2)), arr(num(1), num(2)))
case(O + "sameArrayIdentity", arr(), arr())
case(O + "sameArrayIdentity", arr(num(1)), arr(num(2)))
case(O + "sameArrayIdentity", arr(num(NAN)), arr(num(NAN)))
for x in [3, 0.5, -0.0, 2.0 ** 53, 1e21, NAN, INF]:
    case(O + "concatStringNumber", num(x))
case(O + "concatArray", arr(num(1), num(2)))
case(O + "concatArray", arr())
case(O + "concatArray", arr(num(0.5)))
case(O + "concatArray", arr(num(NAN)))
case(O + "dynamicAdd", num(1), s("2"))
case(O + "dynamicAdd", NULL, num(1))
case(O + "dynamicAdd", T, T)
case(O + "dynamicAdd", s("a"), UNDEF)
case(O + "dynamicAdd", arr(num(1)), num(2))
for a, b in [(7, 3), (-7, 3), (7.5, -2), (5.5, 2), (-0.0, 1), (1, 0), (-7.5, 2.5)]:
    case(O + "remainderSigned", num(a), num(b))
case(O + "power", num(2), num(10))
case(O + "power", num(0), num(0))
case(O + "power", num(-2), num(3))
case(O + "power", num(2), num(0.5))
case(O + "shiftLeft", num(1), num(31))
case(O + "shiftLeft", num(-1), num(1))
case(O + "shiftLeft", num(5), num(33))
case(O + "shiftLeft", num(0.5), num(1))
for x in [0, -1, 2.5, -0.0]:
    case(O + "unsignedShift", num(x))
for x in [0, 5, -1, 2.5]:
    case(O + "bitwiseNot", num(x))
case(O + "unaryPlusString", s("42"))
case(O + "unaryPlusString", s(" 7 "))
case(O + "unaryPlusString", s(""))
case(O + "unaryPlusString", s("1.5"))
case(O + "unaryPlusString", s("0x10"))
case(O + "unaryPlusString", s("abc"))
for x in [0, -1, 2.5, NAN]:
    case(O + "postfixIncrement", num(x))
case(O + "nullishAssign", UNDEF)
case(O + "nullishAssign", num(0))
case(O + "nullishAssign", num(5))
case(O + "nullishAssign", num(NAN))
for a, b in [(1, 2), (0, 0), (-3, 0.5), (2.5, 1)]:
    case(O + "commaOperator", num(a), num(b))
case(O + "hasKey", s("a"), rec(("a", num(1))))
case(O + "hasKey", s("b"), rec(("a", num(1))))
case(O + "hasKey", s("toString"), rec())
case(O + "hasKey", s(""), rec(("", num(1))))
case(O + "isArrayInstance", num(1))
case(O + "isArrayInstance", arr())
case(O + "isArrayInstance", s("x"))
case(O + "isArrayInstance", UNDEF)
for k in ["a", "b", "z", ""]:
    case(O + "deleteOwnKey", s(k))
for v in [UNDEF, NULL, num(1), s("x"), T, arr(), num(NAN)]:
    case(O + "typeName", v)
case(O + "nullishDefault", UNDEF)
case(O + "nullishDefault", NULL)
case(O + "nullishDefault", s(""))
case(O + "nullishDefault", s("x"))
for x in [NAN, 0, -0.0, 1.5]:
    case(O + "isNaNBySelfInequality", num(x))
for x in [1, -1, 0, NAN]:
    case(O + "divideByZero", num(x))
case(O + "deepOptional", UNDEF)
case(O + "deepOptional", rec())
case(O + "deepOptional", rec(("a", UNDEF)))
case(O + "deepOptional", rec(("a", rec())))
case(O + "deepOptional", rec(("a", rec(("b", num(0))))))
case(O + "deepOptional", rec(("a", rec(("b", num(4))))))

# numbers.ts
for x in [0, 1, -0.0, 0.5, 1e21, NAN, 2.0 ** 53]:
    case(N + "numberToText", num(x))
for x in [1.005, 0, -1.5, NAN]:
    case(N + "toFixedTwo", num(x))
for t in ["08", "ff", "  12px", ""]:
    case(N + "parseIntRadix", s(t))
for t in ["3.5e2", "  .5", "Infinity", "1,5"]:
    case(N + "parseFloatText", s(t))
for t in ["", "  42 ", "0x1F", "12345678901234567890", "abc", "-7"]:
    case(N + "numberFromText", s(t))
for x in [0, 9007199254740991, 9007199254740992, 1.5]:
    case(N + "isSafeInt", num(x))
case(N + "epsilon", UNDEF)
case(N + "epsilon", num(0))
case(N + "epsilon", NULL)
case(N + "epsilon", s("x"))
for x in [0, 3, -2, 0.5, NAN]:
    case(N + "mathPow", num(x))
case(N + "maxOfArray", arr())
case(N + "maxOfArray", arr(num(1), num(5), num(3)))
case(N + "maxOfArray", arr(num(NAN), num(2)))
case(N + "maxOfArray", arr(num(-0.0), num(0)))
for x in [-0.5, -1.5, 2.75, -0.0, 1e300]:
    case(N + "floorNegative", num(x))
for t in ["", "a", SURROGATE_EMOJI, E_ACUTE, "\ud83d"]:
    case(N + "utf16Length", s(t))
for t in ["A", "", SURROGATE_EMOJI, E_ACUTE]:
    case(N + "firstCharCode", s(t))
for t in ["A", "", SURROGATE_EMOJI, "\ude00"]:
    case(N + "firstCodePoint", s(t))
for x in [65, 0xD83D, -1, NAN]:
    case(N + "fromCode", num(x))
case(N + "literalForms", UNDEF)
case(N + "literalForms", num(0))
case(N + "literalForms", NULL)
case(N + "literalForms", s(""))

# strings.ts
for a, b in [("a", "b"), ("B", "a"), (E_ACUTE, "z"), (SURROGATE_EMOJI, "￿"), ("", "")]:
    case(S + "lessThanStrings", s(a), s(b))
for x in [3, 0.5, -0.0, NAN]:
    case(S + "templateWithFraction", num(x))
for a, b in [("x", "y"), ("", ""), (E_ACUTE, SURROGATE_EMOJI), ("a-b", "c")]:
    case(S + "templateOfStrings", s(a), s(b))
for x in [1, 2.5, -3, 0]:
    case(S + "taggedUser", num(x))
for x in [1, 2, 0, -0.0]:
    case(S + "stringRawNewline", num(x))
for t in [SURROGATE_EMOJI + "x", "", "a", E_ACUTE + SURROGATE_EMOJI]:
    case(S + "sliceSurrogatePair", s(t))
for t in ["abc", "", SURROGATE_EMOJI, "xy"]:
    case(S + "substringLegacy", s(t))
for t in ["  a ", "", " x", "y "]:
    case(S + "trimStartHost", s(t))
for t, n in [("ab", 3), ("", 0), ("x", 0), (E_ACUTE, 2)]:
    case(S + "repeatHost", s(t), num(n))
for a, b in [("abc", "b"), ("", ""), ("aaa", "aa"), (SURROGATE_EMOJI, "\ude00")]:
    case(S + "indexOfText", s(a), s(b))
for t in ["banana", "", "aaa", E_ACUTE]:
    case(S + "replaceAllText", s(t))
case(S + "orDefaultString", UNDEF)
case(S + "orDefaultString", s(""))
case(S + "orDefaultString", s("x"))
case(S + "orDefaultString", s("0"))
for t in ["", "0", "x", "false"]:
    case(S + "ternaryString", s(t))
for t in ["", "a" + SURROGATE_EMOJI + "b", E_ACUTE, "\ud83d"]:
    case(S + "spreadString", s(t))

# statements.ts
for n in [0, 1, 3, -2]:
    case(ST + "doWhileCount", num(n))
for x in [1, 2, 3, 4, 0, NAN]:
    case(ST + "switchFallthrough", num(x))
for n in [0, 2, 3, 4, 1]:
    case(ST + "labelledBreak", num(n))
case(ST + "forInKeys", rec())
case(ST + "forInKeys", rec(("b", num(1)), ("a", num(2))))
case(ST + "forInKeys", rec(("1", num(1)), ("0", num(2)), ("x", num(3))))
case(ST + "forInKeys", rec((E_ACUTE, num(1))))
for x in [0, 5, -0.0, NAN]:
    case(ST + "varBinding", num(x))
for n in [0, 1, 3, 5]:
    case(ST + "closuresOverLoopVariable", num(n))
case(ST + "mutableCaptureInMap", arr())
case(ST + "mutableCaptureInMap", arr(num(1), num(2), num(3)))
case(ST + "mutableCaptureInMap", arr(num(0.5)))
case(ST + "mutableCaptureInMap", arr(num(-1), num(10)))
for x in [5, -5, 0, -0.0]:
    case(ST + "tryFinallyReturn", num(x))
for x in [3, -3, 0, NAN]:
    case(ST + "catchWithoutBinding", num(x))
for x in [0, 1, -1, NAN]:
    case(ST + "nestedRethrow", num(x))

# patterns.ts
case(P + "destructureNestedDefaults", rec())
case(P + "destructureNestedDefaults", rec(("a", num(5))))
case(P + "destructureNestedDefaults", rec(("b", rec(("c", num(7))))))
case(P + "destructureNestedDefaults", rec(("a", num(0)), ("b", rec())))
case(P + "destructureNestedDefaults", UNDEF)
case(P + "objectRest", rec(("a", num(1)), ("b", num(2))))
case(P + "objectRest", rec(("b", num(3)), ("a", num(4))))
case(P + "objectRest", rec(("a", num(-1)), ("b", num(NAN))))
case(P + "objectRest", rec(("a", num(0)), ("b", num(0))))
case(P + "arrayHole", arr(num(1), num(2)))
case(P + "arrayHole", arr(num(1)))
case(P + "arrayHole", arr())
case(P + "arrayHole", arr(num(3), num(4), num(5)))
case(P + "arrayRest", arr())
case(P + "arrayRest", arr(num(1)))
case(P + "arrayRest", arr(num(1), num(2), num(3)))
case(P + "arrayRest", arr(num(0.5), num(-0.0)))
case(P + "defaultParam", UNDEF)
case(P + "defaultParam", num(0))
case(P + "defaultParam", num(-1))
case(P + "defaultParam", num(NAN))
case(P + "restParam", UNDEF)
case(P + "restParam", num(1))
case(P + "restParam", num(1), num(2))
case(P + "restParam", num(1), num(2), num(3))
case(P + "objectSpreadLiteral", rec(("a", num(1))))
case(P + "objectSpreadLiteral", rec())
case(P + "objectSpreadLiteral", rec(("z", num(9))))
case(P + "objectSpreadLiteral", rec(("a", UNDEF)))
for x in [2, 0, -1.5, NAN]:
    case(P + "getterLiteral", num(x))
for k in ["a", "", "__proto__", E_ACUTE]:
    case(P + "computedKeyLiteral", s(k))
for x in [0, 4, -3, NAN]:
    case(P + "methodLiteral", num(x))

# iteration.ts
case(I + "forOfArray", arr())
case(I + "forOfArray", arr(num(1), num(2), num(3)))
case(I + "forOfArray", arr(num(0.5), num(-0.0)))
case(I + "forOfArray", arr(num(NAN), num(1)))
for t in ["", "ab", SURROGATE_EMOJI + E_ACUTE, "\ud83dx"]:
    case(I + "forOfString", s(t))
for n in [0, 5, -1, 2.5]:
    case(I + "handWrittenIterator", num(n))
for n in [0, 3, -2, 1.25]:
    case(I + "classIterator", num(n))
for n in [0, 1, 3, -1]:
    case(I + "countUp", num(n))
case(I + "symbolKey", UNDEF)
case(I + "symbolKey", num(0))
case(I + "symbolKey", NULL)
case(I + "symbolKey", s("x"))

here = os.path.dirname(os.path.abspath(__file__))
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "cases.tsv")
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join("\t".join(c) for c in cases) + "\n")

keys = sorted({c[1] for c in cases})
per = {k: sum(1 for c in cases if c[1] == k) for k in keys}
print(len(cases), "cases", len(keys), "functions", "min per function", min(per.values()))
