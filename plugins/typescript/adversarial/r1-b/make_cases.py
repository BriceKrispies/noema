# Writes cases.tsv for the r1-b adversarial project in the agreement format of plugins/typescript/agreement/driver.mjs.
# Usage: python -I make_cases.py [OUT.tsv]   (default: cases.tsv next to this script)
# Each line: id TAB key TAB arg TAB arg ...   with key `src/<file>.ts:<export>` (or `src/<file>.ts:Ns.<export>`).
# Values: undef | null | bool:0 | bool:1 | num:<16 hex digits of the binary64 bits> | num:nan |
#         str:<4 hex digits per UTF-16 unit> | arr:[v,...] | rec:{<hex key>=v,...}
# Deterministic: no random draws, no clock, no environment. Numbers are integers or exact binary fractions.
import os
import struct
import sys


def num(x):
    if x != x:
        return "num:nan"
    return "num:" + struct.pack(">d", float(x)).hex()


def units(t):
    # UTF-16 code units, so astral characters are two units, as in the driver's string format.
    data = t.encode("utf-16-be", "surrogatepass")
    return [struct.unpack(">H", data[i:i + 2])[0] for i in range(0, len(data), 2)]


def hx(t):
    return "".join("%04x" % u for u in units(t))


def s(t):
    return "str:" + hx(t)


def arr(*xs):
    return "arr:[" + ",".join(xs) + "]"


def rec(*pairs):
    return "rec:{" + ",".join(hx(k) + "=" + v for k, v in pairs) + "}"


UNDEF = "undef"
NULL = "null"
T = "bool:1"
F = "bool:0"

cases = []


def case(key, *args):
    cases.append((key, args))


def emit(path):
    lines = []
    for i, (key, args) in enumerate(cases):
        cid = "b%04d" % i
        lines.append("\t".join([cid, key, *args]))
    text = "\n".join(lines) + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    return len(lines)


def src(file, name):
    return "src/" + file + ".ts:" + name


# ---- classes.ts ----
K = src("classes", "privateFieldCounter")
for a in [(3, 2), (0, 5), (-4, 1), (5, -3), (2, 0.5)]:
    case(K, num(a[0]), num(a[1]))

K = src("classes", "staticBlockTable")
for a in [0, 3, 7, 8, -1]:
    case(K, num(a))

K = src("classes", "accessorRoundTrip")
for a in [212, 32, -40, 50, 0, 68]:
    case(K, num(a))

K = src("classes", "abstractShapeDoubled")
for a in [(T, 3, 0), (F, 2, 5), (T, -1, 9), (F, 0, 0), (T, 1.5, 2)]:
    case(K, a[0], num(a[1]), num(a[2]))

K = src("classes", "superCallChain")
for a in [T, F, UNDEF, NULL]:
    case(K, a)

K = src("classes", "parameterPropertyPoint")
for a in [(1, 2), (0, 0), (-3, 7), (1.5, 0.25), (-0.0, 4)]:
    case(K, num(a[0]), num(a[1]))

K = src("classes", "genericBoxMap")
for a in [4, 0, -2, 1000000]:
    case(K, num(a))

# ---- objects.ts ----
K = src("objects", "aliasWriteThrough")
for a in [5, 0, -1, 1.5]:
    case(K, num(a))

K = src("objects", "identityComparison")
case(K, arr(num(1), num(2)), arr(num(1), num(2)))
case(K, arr(), arr())
case(K, arr(num(float("nan"))), arr(num(float("nan"))))
case(K, arr(num(0)), arr(num(-0.0)))

K = src("objects", "frozenWriteRejected")
for a in [3, 0, -1, 1.5]:
    case(K, num(a))

K = src("objects", "doubleValues")
case(K, rec(("a", num(1)), ("b", num(2))))
case(K, rec())
case(K, rec(("10", num(1)), ("2", num(3)), ("b", num(-0.0))))
case(K, rec(("é", num(float("nan"))), ("\U0001F600", num(float("inf")))))

K = src("objects", "objectKeysSorted")
case(K, rec(("b", num(1)), ("a", num(2))))
case(K, rec(("10", num(1)), ("2", num(2)), ("1", num(0))))
case(K, rec())
case(K, rec(("é", num(0)), ("z", num(0)), ("Z", num(0))))

K = src("objects", "objectAssignMerge")
case(K, rec(("a", num(1)), ("b", num(2))), rec(("b", num(3)), ("c", num(4))))
case(K, rec(), rec())
case(K, rec(("a", num(-0.0))), rec(("a", num(0))))
case(K, rec(("k", num(float("nan")))), rec())

# ---- functions.ts ----
K = src("functions", "composeMapped")
case(K, arr(num(1), num(2), num(3)))
case(K, arr())
case(K, arr(num(-5), num(0), num(7)))
case(K, arr(num(-0.0), num(0.5)))

K = src("functions", "closureMutableCapture")
for a in [4, 0, -2, 1]:
    case(K, num(a))

K = src("functions", "makeAdders")
case(K, arr(num(1), num(2), num(3)))
case(K, arr())
case(K, arr(num(-10), num(0)))
case(K, arr(num(0.5), num(1.5)))

K = src("functions", "generatorYieldStar")
for a in [3, 0, -1, 1]:
    case(K, num(a))

K = src("functions", "customIterableStrings")
for a in [3, 0, -2, 1]:
    case(K, num(a))

K = src("functions", "iteratorEarlyExit")
for a in [3, 0, -1, 10]:
    case(K, num(a))

K = src("functions", "generatorReturnValue")
for a in [4, 0, -1, 9]:
    case(K, num(a))

K = src("functions", "formatPadded")
case(K, num(-7))
case(K, num(0))
case(K, s("ab"), num(4))
case(K, s(""), num(2))
case(K, s("héllo\U0001F600"), num(9))

K = src("functions", "sumWithBase")
case(K)
case(K, num(5))
case(K, num(1), num(2), num(3))
case(K, UNDEF, num(1))
case(K, num(-10), num(0.5), num(0.25))

# ---- symbols_bigint.ts ----
K = src("symbols_bigint", "symbolKeyedRecord")
for a in [4, 0, -1, 2]:
    case(K, num(a))

K = src("symbols_bigint", "symbolRegistry")
for a in [3, 0, -5, 1]:
    case(K, num(a))

K = src("symbols_bigint", "bigintFactorial")
for a in [0, 1, 20, 25, -3]:
    case(K, num(a))

K = src("symbols_bigint", "bigintBoundary")
for a in [0, 1, 2, -1, 1024]:
    case(K, num(a))

K = src("symbols_bigint", "bigintMaskByte")
for a in [255, 256, -1, -256, 0]:
    case(K, num(a))

# ---- ts_features.ts ----
K = src("ts_features", "numericEnumReverse")
for a in [0, 5, 6, 1, -1]:
    case(K, num(a))

K = src("ts_features", "stringEnumCode")
for a in ["red", "blue", "Red", ""]:
    case(K, s(a))

K = src("ts_features", "constEnumMask")
for a in [0, 7, 2 ** 31, 5]:
    case(K, num(a))

K = "src/ts_features.ts:Stats.twice"
for a in [3, 0, -4, 1.5]:
    case(K, num(a))

K = src("ts_features", "maxId")
case(K, arr(rec(("id", num(3)), ("name", s("a"))), rec(("id", num(9)), ("name", s("b")))))
case(K, arr())
case(K, arr(rec(("id", num(-2)))))
case(K, arr(rec(("id", num(0))), rec(("id", num(-0.0)))))

K = src("ts_features", "satisfiesLookup")
for a in ["low", "high", "mid", ""]:
    case(K, s(a))

# ---- builtins.ts ----
K = src("builtins", "reduceSum")
case(K, arr(num(1), num(2), num(3)))
case(K, arr())
case(K, arr(num(float("nan")), num(1)))
case(K, arr(num(-0.0), num(0)))

K = src("builtins", "flatOneLevel")
case(K, arr(arr(num(1), num(2)), arr(), arr(num(3))))
case(K, arr())
case(K, arr(arr(arr(num(1)))))
case(K, arr(arr(s("é")), arr(s("\U0001F600"))))

K = src("builtins", "flatMapPairs")
case(K, arr(num(1), num(2)))
case(K, arr())
case(K, arr(num(-0.0), num(7)))
case(K, arr(num(4)))

K = src("builtins", "sortDescending")
case(K, arr(num(3), num(1), num(2)))
case(K, arr())
case(K, arr(num(0), num(-0.0), num(0)))
case(K, arr(num(float("nan")), num(1), num(float("-inf"))))

K = src("builtins", "spliceRemoveMiddle")
case(K, arr(num(1), num(2), num(3), num(4)))
case(K, arr())
case(K, arr(num(9)))
case(K, arr(num(1), num(2)))

K = src("builtins", "lastEven")
case(K, arr(num(1), num(2), num(3), num(4), num(5)))
case(K, arr(num(1), num(3)))
case(K, arr())
case(K, arr(num(-2), num(0), num(2)))

K = src("builtins", "mapKeyNormalisation")
case(K, arr(num(1), num(1), num(2)))
case(K, arr(num(-0.0), num(0), num(float("nan")), num(float("nan"))))
case(K, arr())
case(K, arr(num(5), num(-0.0)))

K = src("builtins", "setDedupeOrder")
case(K, arr(num(1), num(2), num(1), num(3)))
case(K, arr(num(0), num(-0.0), num(float("nan")), num(float("nan"))))
case(K, arr())
case(K, arr(num(-0.0)))

K = src("builtins", "jsonStringifyDoubled")
case(K, rec(("a", num(1)), ("b", num(2.5))))
case(K, rec())
case(K, rec(("a", num(float("nan"))), ("b", num(float("inf"))), ("c", num(-0.0))))
case(K, rec(("é\U0001F600", num(3))))

K = src("builtins", "jsonParseDropOdd")
case(K, s('{"a":1,"b":2,"c":{"d":3,"e":4}}'))
case(K, s("{}"))
case(K, s("[1,2]"))
case(K, s('{"x":"odd","y":-3}'))
case(K, s("not json"))

K = src("builtins", "mathRoundingFamily")
for a in [-2.5, 2.5, -0.4, float("nan")]:
    case(K, num(a))
case(K, num(float("inf")))

K = src("builtins", "mathMaxSpread")
case(K, arr())
case(K, arr(num(1), num(5), num(3)))
case(K, arr(num(-0.0), num(0)))
case(K, arr(num(float("nan")), num(2)))

K = src("builtins", "numberPredicates")
for a in [3, 0.5, float("inf"), float("nan"), -0.0]:
    case(K, num(a))

K = src("builtins", "numberConstantTable")
for a in [0, 1, 2, 3, 4, -1]:
    case(K, num(a))

K = src("builtins", "padZeroNegative")
for a in [42, -12, 0, 123456]:
    case(K, num(a))

K = src("builtins", "csvTrimmedFields")
case(K, s(""))
case(K, s("  a , b ,"))
case(K, s("é,\U0001F600,x"))
case(K, s("a,,b"))
case(K, s("﻿ a"))

K = src("builtins", "utf16Length")
case(K, s("\U0001F600"))
case(K, s("é"))
case(K, s("é"))
case(K, s(""))

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "cases.tsv")
    n = emit(out)
    print("cases", n)
