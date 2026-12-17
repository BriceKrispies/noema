"""Try to refute native dead-branch verdicts using independent reference-machine executions."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import tempfile


BIN = Path(os.environ.get("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))


def run(tool, *args, stdin=None):
    binary = BIN / (tool + (".exe" if os.name == "nt" else ""))
    result = subprocess.run([binary, *args], input=stdin, encoding="utf8", capture_output=True, timeout=90)
    if result.returncode:
        raise ValueError((tool, args, result.stderr[-2000:], result.stdout[-500:]))
    return result.stdout


def definition(name, domains, body, effects="[]"):
    result = "int"
    for domain in reversed(domains):
        body = f"fn({domain}, {effects}, {result}, {body})"
        result = f"arrow({domain}, {effects}, {result})"
    return f"object(red.{name}, defn(defDecl(0, {result}, {body})))."


# Each input has an independently specified result. Each arm below is reached.
# Match sets of case ids per arm, keeping multiplicity for repeated syntax.
INNER = "ite(var(0), lit(int(1)), lit(int(2)))"
PAIR = [([True, True], 1), ([False, True], 2), ([True, False], 3)]
SPLIT = [("T", "ab"), ("F", "c"), ("T", "a"), ("F", "b")]
BOTH = [("T", "a"), ("F", "b")]
LIMIT = 2**90 + 1
EFFECT_CASES = [([True, True], 1), ([True, False], 2), ([False], 3)]
EFFECT_TARGETS = ("effects", "callback")
EQUAL_ZERO = "ite(prim(intEq, [var(0), lit(int(0))]), lit(int(1)), lit(int(2)))"
MIXED = f"ite(prim(intLt, [var(0), lit(int(0))]), {EQUAL_ZERO}, {EQUAL_ZERO})"
MIXED_CASES = [(-1, 2), (0, 1), (1, 2)]
# This predicate is pure, but only stable within a single lexical environment.
PRED = "app(ref(red.negate, []), var(0))"
REPEATED = f"ite({PRED}, ite({PRED}, lit(int(1)), lit(int(2))), lit(int(3)))"
NEGATED_PAIR = [([False, False], 1), ([True, False], 2), ([False, True], 3)]
FIXTURES = [
    # A closed interval with just one member, past both UInt64 and double precision.
    ("endpoint", ["int"],
     f"ite(prim(intLe, [var(0), lit(int({LIMIT}))]), "
     f"ite(prim(boolNot, [prim(intLt, [var(0), lit(int({LIMIT}))])]), "
     "lit(int(1)), lit(int(2))), lit(int(3)))",
     [([LIMIT], 1), ([LIMIT-1], 2), ([LIMIT+1], 3)], SPLIT),
    ("negative", ["int"],
     "ite(prim(intLt, [lit(int(-8)), var(0)]), "
     "ite(prim(intLe, [var(0), lit(int(-7))]), lit(int(1)), lit(int(2))), lit(int(3)))",
     [([-7], 1), ([-6], 2), ([-8], 3)], SPLIT),
    ("disjunction", ["int"],
     "ite(prim(boolOr, [prim(intLt, [var(0), lit(int(0))]), prim(intLt, [lit(int(8)), var(0)])]), "
     "ite(prim(intLt, [var(0), lit(int(0))]), lit(int(1)), lit(int(2))), lit(int(3)))",
     [([-1], 1), ([9], 2), ([8], 3)], SPLIT),
    # The inner index zero names a new value. The outer zero is true in both arms.
    ("binding", ["bool", "bool"], f"ite(var(0), letE(var(2), {INNER}), lit(int(3)))", PAIR, SPLIT),
    ("closure", ["bool", "bool"],
     f"ite(var(0), app(fn(bool, [], int, {INNER}), var(2)), lit(int(3)))", PAIR, SPLIT),
    ("fields", ["bool", "bool"],
     f"ite(var(0), case(con(red.pair, [], 0, [var(0), var(2)]), [{INNER}]), lit(int(3)))",
     PAIR, SPLIT + [("case:0", "ab")]),
    ("changedFrame", ["bool", "bool"],
     f"ite({PRED}, app(fn(bool, [], int, ite({PRED}, lit(int(1)), lit(int(2)))), var(2)), lit(int(3)))",
     NEGATED_PAIR, SPLIT),
    ("changedBinding", ["bool", "bool"],
     f"ite({PRED}, letE(var(2), ite({PRED}, lit(int(1)), lit(int(2)))), lit(int(3)))",
     NEGATED_PAIR, SPLIT),
    ("changedField", ["bool", "bool"],
     f"ite({PRED}, case(con(red.pair, [], 0, [var(0), var(2)]), "
     f"[ite({PRED}, lit(int(1)), lit(int(2)))]), lit(int(3)))",
     NEGATED_PAIR, SPLIT + [("case:0", "ab")]),
    # Identical subtrees at different sites must never share witness lists.
    ("duplicates", ["bool", "bool"],
     f"ite(var(2), {INNER}, prim(intAdd, [{INNER}, lit(int(10))]))",
     [([True, True], 1), ([True, False], 2), ([False, True], 11), ([False, False], 12)],
     [("T", "ab"), ("F", "cd"), ("T", "a"), ("F", "b"), ("T", "c"), ("F", "d")]),
    # The same test takes both arms during a single invocation via the self binding.
    ("recursive", ["bool"], "ite(var(0), app(var(1), lit(bool(false))), lit(int(9)))",
     [([True], 9), ([False], 9)], [("T", "a"), ("F", "ab")]),
    # Equality is not reflexive for IEEE NaN, and fixed-width addition can wrap.
    ("unordered", ["bool"],
     "letE(ite(var(0), lit(f64(9221120237041090560)), lit(f64(0))), "
     "ite(prim(fCmp(eq, f64), [var(0), var(0)]), lit(int(1)), lit(int(2))))",
     [([True], 2), ([False], 1)], BOTH + [("T", "b"), ("F", "a")]),
    ("wrap", ["int"],
     "letE(prim(u64OfInt, [var(0)]), ite(prim(u64Lt, [prim(u64Add, [var(0), lit(u64(1))]), var(0)]), "
     "lit(int(1)), lit(int(2))))", [([2**64-1], 1), ([0], 2)], BOTH),
]


def oracle(db):
    # Independent of branch analysis and its tracing. Exercise actual effect responses too.
    requests, expected = [], []

    def add(name, args, value, responses=()):
        expr = {"ref": ["red." + name, []]}
        for arg in args:
            expr = {"app": [expr, {"lit": {"bool" if type(arg) is bool else "int": arg}}]}
        requests.append(json.dumps({"jsonrpc": "2.0", "id": len(requests), "method": "expr.eval",
                                    "params": {"expr": expr, "responses": [{"bool": b} for b in responses]}}))
        expected.append((name, args, responses, value))

    for name, _, _, cases, _ in FIXTURES:
        for args, value in cases:
            add(name, args, value)
    for target in EFFECT_TARGETS:
        for responses, value in EFFECT_CASES:
            add(target, [False], value, responses)
    add("repeated", [False], 1)
    add("repeated", [True], 3)
    for arg, value in MIXED_CASES:
        add("mixed", [arg], value)
    replies = run("noema", "--db", db, "rpc", stdin="\n".join(requests) + "\n").splitlines()
    if len(replies) != len(expected):
        raise ValueError(("missing machine replies", len(replies), len(expected)))
    for i, (line, case) in enumerate(zip(replies, expected)):
        reply = json.loads(line)
        result = reply["result"]["result"]
        if reply["id"] != i or result["outcome"] != "value" or result["value"] != {"int": case[-1]}:
            raise ValueError(("reference machine disagrees with fixture", case, reply))
    return len(expected)


def mixed(db, batch):
    # One structurally identical equality has a dead arm, the other reaches both arms.
    # With only x=-1 sampled, the live sibling has no evidence from execution yet.
    cmd = ("noema-query", "--db", db, "branches", "red.mixed")
    cases = [{"id": str(x), "args": [x]} for x, _ in MIXED_CASES]
    for size in (0, 1, len(cases)):
        batch.write_text(json.dumps(cases[:size]), encoding="utf8")
        args = ("--cases", batch) if size else ()
        rows = json.loads(run(*cmd, *args))["branches"]
        dead = [r for r in rows if r["status"] == "proven-unreachable"]
        if len(rows) != 6 or len(dead) != 1 or not dead[0]["id"].endswith("/T/T"):
            raise ValueError(("contradiction attributed to wrong branch", rows))
        sibling, = [r for r in rows if r["id"].endswith("/F/T")]
        expected = {0: "unknown", 1: "unobserved", 3: "witnessed-reachable"}[size]
        if sibling["status"] != expected or sibling["witnesses"] != (["0"] if size == 3 else []):
            raise ValueError(("identical reachable sibling", sibling))


def repeated(db, batch):
    # Positive control for the very same predicate used in the three changed environments.
    cmd = ("noema-query", "--db", db, "branches", "red.repeated")
    batch.write_text(json.dumps([{"id": "a", "args": [False]}, {"id": "b", "args": [True]}]), encoding="utf8")
    for flags in [(), ("--cases", batch)]:
        rows = json.loads(run(*cmd, *flags))["branches"]
        dead = [r for r in rows if r["status"] == "proven-unreachable"]
        if len(rows) != 4 or len(dead) != 1 or not dead[0]["id"].endswith("/T/F"):
            raise ValueError(("wrong repeated pure test verdict", rows))
        if flags and sum(r["status"] == "witnessed-reachable" for r in rows) != 3:
            raise ValueError(("missing repeated predicate witnesses", rows))


def check(tmp):
    db, source, batch = tmp / "red.db", tmp / "red.noema", tmp / "cases.json"
    request = "perform(red.flip, lit(unit))"
    # This application contains no explicit perform. The effect belongs to the callback's arrow.
    invoke = "app(var(0), lit(unit))"
    caller = ("fn(arrow(unit, [red.flip], bool), [red.flip], int, "
              f"ite({invoke}, ite({invoke}, lit(int(1)), lit(int(2))), lit(int(3))))")
    source.write_text("\n".join([
        'object(red.pair, type(typeDecl(0, [ctorDecl("Pair", [bool, bool])]))).',
        "object(red.flip, effect(effDecl(unit, bool))).",
        "object(red.negate, defn(defDecl(0, arrow(bool, [], bool), fn(bool, [], bool, prim(boolNot, [var(0)]))))).",
        definition("repeated", ["bool"], REPEATED),
        definition("mixed", ["int"], MIXED),
        definition("callback", ["bool"], f"app({caller}, fn(unit, [red.flip], bool, {request}))", "[red.flip]"),
        definition("effects", ["bool"],
                   f"ite({request}, ite({request}, lit(int(1)), lit(int(2))), lit(int(3)))", "[red.flip]"),
        *(definition(name, domains, body) for name, domains, body, _, _ in FIXTURES)
    ]) + "\n", encoding="utf8")
    run("noema-lang", "commit", "--db", db, "--in", source, "--author", "branch-test")
    executions = oracle(db)

    def query(name, *flags):
        text = run("noema-query", "--db", db, "branches", "red." + name, *flags)
        rows = json.loads(text)["branches"]
        if len({r["id"] for r in rows}) != len(rows):
            raise ValueError(("branch identity collision", name, rows))
        for row in rows:
            if row["status"] == "proven-unreachable":
                raise ValueError(("reachable branch classified dead", name, row))
        return rows

    mixed(db, batch)
    repeated(db, batch)
    effects = [(name, [], "", EFFECT_CASES, SPLIT) for name in EFFECT_TARGETS]

    def check_fixture(fixture):
        name, _, _, cases, expected = fixture
        batch = tmp / f"cases-{name}.json"
        static = query(name)
        if Counter(r["arm"] for r in static) != Counter(arm for arm, _ in expected):
            raise ValueError(("missing or unexpected arm", name, static))
        requests = [{"id": chr(97+i), **({"args": [False], "answers": args} if name in EFFECT_TARGETS
                                          else {"args": args})} for i, (args, _) in enumerate(cases)]
        batch.write_text(json.dumps(requests), encoding="utf8")
        observed = query(name, "--cases", batch)
        if {r["id"] for r in static} != {r["id"] for r in observed}:
            raise ValueError(("observation changed branch identities", name))
        got = Counter((r["arm"], "".join(sorted(r["witnesses"]))) for r in observed)
        if got != Counter(expected) or any(r["status"] != "witnessed-reachable" for r in observed):
            raise ValueError(("wrong branch witnesses", name, expected, observed))
        if name == "duplicates":
            for row in observed:
                if "/T/" in row["id"] and not set(row["witnesses"]) <= {"a", "b"}:
                    raise ValueError(("false arm credited to true sibling", row))
                if "/F/" in row["id"] and not set(row["witnesses"]) <= {"c", "d"}:
                    raise ValueError(("true arm credited to false sibling", row))
        return len(static)

    # The committed store is read-only for every query. Each fixture owns its
    # cases file, and consuming map propagates all worker failures.
    with ThreadPoolExecutor(max_workers=3) as pool:
        arms = 8 + sum(pool.map(check_fixture, [*effects, *FIXTURES]))
    print(f"Verified {arms} reachable arms against {executions} independent reference-machine executions.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
