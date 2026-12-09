# Writes the recorded inputs of the web program's per-function agreement (WG-6576), in the form JsAgree.lean reads.
# Usage: python make_web_cases.py OUT.tsv
# Deterministic: no random draws. In-domain inputs dominate; the out-of-domain classes (undefined, null, NaN, signs,
# unknown names) are listed explicitly. Numbers stay integers or exactly representable values, because number-to-string
# of a fraction is a runtime refusal of the translation (D16).
import struct
import sys


def num(x):
    if x != x:
        return "num:nan"
    return "num:" + struct.pack(">d", float(x)).hex()


def s(t):
    return "str:" + "".join("%04x" % ord(c) for c in t)


def h(t):
    return "".join("%04x" % ord(c) for c in t)


def arr(*xs):
    return "arr:[" + ",".join(xs) + "]"


def rec(**kv):
    return "rec:{" + ",".join(h(k) + "=" + v for k, v in kv.items()) + "}"


UNDEF, NULL, T, F = "undef", "null", "bool:1", "bool:0"
cases = []


def case(key, *args, host=None):
    n = len(cases)
    line = "\t".join(["w%04d" % n, key, *args])
    if host is not None:
        line += "\thost:" + "|".join(host)
    cases.append(line)


SL = "src/availability.ts:"
case(SL + "allSlots", UNDEF)
case(SL + "allSlots", num(1))
allslots = ["%02d:%02d" % (m // 60, m % 60) for m in range(8 * 60, 21 * 60 + 46, 15)]
for free in ([], allslots, allslots[::2], allslots[:3], ["08:00", "08:00", "99:99", "", "21:45"], ["8:00", "08:15 "]):
    case(SL + "slotGrid", arr(*[s(x) for x in free]))
case(SL + "slotGrid", UNDEF)
case(SL + "slotGrid", NULL)
case(SL + "slotGrid", arr(num(1), NULL, s("08:30")))

TC = "src/fees/flags.ts:toolClassName"
for x in [0, 1, 2, 3, 4, 5, -1, -3, 7, 100, 2 ** 31, -(2 ** 31), 2 ** 32, 2 ** 53, float("inf"), float("-inf"), float("nan"), -0.0]:
    case(TC, num(x))
for x in ["0", "1", "3", "4", "Hand", "Laser", "Plasma", "x", "", "-1", "01"]:
    case(TC, s(x))
case(TC, UNDEF)
case(TC, NULL)
case(TC, T)
case(TC, F)

FC = "src/format.ts:Format.cents"
for x in [0, 1, 5, 9, 10, 99, 100, 101, 199, 1000, 12345, 99999, 100000, 1234567, 2 ** 31, 2 ** 40, 2 ** 52,
          -1, -5, -99, -100, -12345, -(2 ** 31), -0.0, float("inf"), float("-inf"), float("nan")]:
    case(FC, num(x))
case(FC, UNDEF)
case(FC, NULL)
case(FC, T)
case(FC, F)

RM = "src/refusals.ts:refusalMessage"
for code in [-1, -2, -3, -4, -10, -11, -12, -13, -14, -15, -5, -16, 0, 1, 7, 99, -100, 2 ** 31, float("nan"), -0.0]:
    case(RM, num(code), s("fallback"))
    case(RM, num(code), s(""))
case(RM, UNDEF, s("Request failed"))
case(RM, UNDEF, s(""))
case(RM, UNDEF, UNDEF)
case(RM, num(-11), UNDEF)
case(RM, num(5), UNDEF)
case(RM, NULL, s("x"))

RW = "src/widgets/load.ts:resolveWidgetName"
names = ["basic-card", "laser-panel", "heavy-gauge"]
avail = arr(*[s(x) for x in names])
for name in [s(x) for x in names] + [s("nope"), s(""), s("Basic-Card"), NULL, UNDEF]:
    case(RW, name, avail, s("basic-card"))
    case(RW, name, arr(), s("fallback"))
    case(RW, name, arr(s("laser-panel")), s("heavy-gauge"))
case(RW, s("a"), arr(num(1), T, s("a")), s("d"))
case(RW, NULL, avail, NULL)

LR = "src/router.ts:loadRoutes"
routes = arr(rec(pattern=s("/"), handler=s("home"), title=s("Home")), rec(pattern=s("/tools/:id"), handler=s("tool")),
             rec(pattern=s("/admin/*"), handler=s("admin"), title=s("Admin")))
for url in ["/routes.json", "", "https://x.test/r?a=1&b=é"]:
    case(LR, s(url), host=["prom:" + rec(ok=T, status=num(200), json=f"hostfn:{h('json')}"), "prom:" + routes])
    case(LR, s(url), host=["prom:" + rec(ok=T, status=num(200), json=f"hostfn:{h('json')}"), "prom:arr:[]"])
    for st in [404, 500, 0, 301]:
        case(LR, s(url), host=["prom:" + rec(ok=F, status=num(st), json=f"hostfn:{h('json')}")])
    case(LR, s(url), host=["rej:err:%s:%s" % (h("TypeError"), h("Failed to fetch"))])
case(LR, UNDEF, host=["prom:" + rec(ok=F, status=num(503), json=f"hostfn:{h('json')}")])
case(LR, NULL, host=["prom:" + rec(ok=T, status=num(200), json=f"hostfn:{h('json')}"), "rej:err:%s:%s" % (h("SyntaxError"), h("Unexpected token"))])
case(LR, s("/r"), host=["prom:" + rec(ok=T, status=num(200), json=f"hostfn:{h('json')}"), "prom:null"])

WD = "src/settings.ts:weekendDays"
for t in ["0,6", "6,0", "5,6", "", "abc", " 3 ", "7,-1", "1,2,3,4,5", "6,6,6", "0, 6", "-0", "+2", "00,06", ",,", "6,", "x,1",
          "1_0,2", "Infinity,3", "-Infinity", "0,1,2,3,4,5,6,7,8", "3 ,	4", "  ", "99999999999999,1", "+,-", "NaN,2", "I,3"]:
    case(WD, s(t))

# library models, raw arguments
def rf(x):
    return "rf:" + ("7ff8000000000000" if x != x else struct.pack(">d", float(x)).hex())


def rs(t):
    return "rs:" + "".join("%04x" % ord(c) for c in t)


nums = [0.0, -0.0, 1.0, -1.0, 2.0, 3.0, 5.0, 7.0, 10.0, 100.0, 0.5, -0.5, 1.5, -1.5, 2.5, 5.5, 7.25, 1e15, 2.0 ** 53, 2.0 ** 60, 1e300,
        -7.0, -7.5, 1e-300, 5e-324, 0.1, 0.3, 123456789.125, float("inf"), float("-inf"), float("nan")]
for a in [x for x in nums if x != 1e300]:  # 1e300 % 0.1 needs more than the 2M-step fuel of the reference run
    for b in [0.0, -0.0, 1.0, 3.0, -3.0, 2.5, 0.1, 7.0, float("inf"), float("-inf"), float("nan")]:
        case("lib:fmod", rf(a), rf(b))
for a in nums:
    if a != a or a in (float("inf"), float("-inf")) or abs(a) <= 2.0 ** 53 and a == int(a):
        case("lib:numToStr", rf(a))
    case("lib:trunc", rf(a))
    case("lib:floor", rf(a))
    case("lib:ceil", rf(a))
    case("lib:round", rf(a))
for a in [0.0, -0.0, 1.0, float("nan"), float("inf"), float("-inf"), -3.0, 2.5]:
    for b in [0.0, -0.0, 1.0, float("nan"), float("inf"), -2.0]:
        case("lib:min", rf(a), rf(b))
        case("lib:max", rf(a), rf(b))
for t in ["", "0", "7", "42", " 42 ", "-5", "+5", "-0", "+", "-", "abc", "1a", "12 3", "Infinity", "-Infinity", "+Infinity", "infinity",
          "\u00a09\u2003", "007", "999999999999999", "\n\t 3\r", "1_0", "\u0661"]:
    case("lib:strToNum", rs(t))
for t in ["", "5", "12", "abc", "é"]:
    for n in [0.0, 1.0, 2.0, 3.0, 5.0, -1.0, float("nan")]:
        for f in ["0", " ", "ab", ""]:
            case("lib:padStart", rs(t), rf(n), rs(f))
for t in ["", "hello", "08:15", "éa"]:
    for a in [0.0, 1.0, 3.0, -2.0, -10.0, 10.0, float("nan"), float("inf"), float("-inf"), 2.5, -0.0]:
        for b in [0.0, 1.0, 3.0, -1.0, 10.0, float("nan"), float("inf"), float("-inf"), 2.5]:
            case("lib:slice", rs(t), rf(a), rf(b))
for t in [" a b ", "\t\n x\u00a0", "", "  ", "x", "\ufeffy\u2028"]:
    case("lib:trim", rs(t))
for t in ["abc", "", "a,b,,c", ",", "abcabc"]:
    for p in ["", "a", "abc", ",", "c", "bc", "d"]:
        case("lib:startsWith", rs(t), rs(p))
        case("lib:endsWith", rs(t), rs(p))
        case("lib:strIncludes", rs(t), rs(p))
        case("lib:split", rs(t), rs(p))

# Module-internal functions and the class ApiFailure (WG-6640), called directly: the run's instrumented copy exports every
# top-level function and class of each module (driver.mjs `instrument`), so no caller of theirs is needed. A key `new:K`
# constructs the class K; a host answer list is the answers to the calls the function makes (`json`, `fetch`).
AP = "src/api.ts:"
PG = "src/pages/admin-page.ts:"
IX = "src/pages/index-page.ts:"


def res(ok, status):
    return rec(ok=ok, status=num(status), json=f"hostfn:{h('json')}")


def jbody(v):
    return "prom:" + v


for code in [200, 204]:
    case(AP + "parseOrThrow", res(T, code), host=[jbody(rec(ledgerTotalCents=num(1200), mismatches=arr()))])
    case(AP + "parseOrThrow", res(T, code), host=[jbody(arr())])
    case(AP + "parseOrThrow", res(T, code), host=[jbody(NULL)])
    case(AP + "parseOrThrow", res(T, code), host=[jbody(num(7))])
    case(AP + "parseOrThrow", res(T, code), host=[jbody(s("ok"))])
    case(AP + "parseOrThrow", res(T, code), host=["rej:err:%s:%s" % (h("SyntaxError"), h("Unexpected end of JSON input"))])
for st in [400, 404, 409, 500, 503]:
    case(AP + "parseOrThrow", res(F, st), host=[jbody(rec(error=s("no such member"), code=s("not_found")))])
    case(AP + "parseOrThrow", res(F, st), host=[jbody(NULL)])
    case(AP + "parseOrThrow", res(F, st), host=["rej:err:%s:%s" % (h("SyntaxError"), h("Unexpected token"))])

for st, body in [(400, rec(error=s("bad"), code=s("invalid"))), (404, NULL), (500, UNDEF), (503, rec(error=s(""))),
                 (0, NULL), (-1, rec(code=s("x")))]:
    case("new:" + AP + "ApiFailure", num(st), body)

# an instance of ApiFailure as the error: `err instanceof ApiFailure` holds, and the message reads the body (the new:K(args) value)
for status, body in [(404, rec(error=s("no such member"), code=s("not_found"))), (500, NULL), (503, UNDEF), (409, rec(error=s("slot taken")))]:
    case(PG + "failure", "new:" + h(AP + "ApiFailure") + "(" + num(status) + "," + body + ")")
for err in [s("boom"), s(""), num(5), num(0), num(-12), num(2 ** 31), num(float("nan")), UNDEF, NULL, T, F]:
    case(PG + "failure", err)

for err in [s("boom"), s(""), num(5), num(0), num(-12), UNDEF, NULL, T, F]:
    case(IX + "failureText", err)

out = sys.argv[1]
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(cases) + "\n")
print(len(cases), "cases")
