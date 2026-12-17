"""Check certificates, revision pinning, path IDs and fail-closed sampling in the native CLI."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


BIN = Path(os.getenv("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))


def run(tool, *args, reject=None):
    cmd = BIN / (tool + (".exe" if os.name == "nt" else ""))
    result = subprocess.run([cmd, *args], encoding="utf8", capture_output=True, timeout=90)
    if reject is not None:
        if result.returncode == 0 or reject not in result.stderr:
            raise ValueError(("expected rejection", reject, result.stderr, result.stdout[-300:]))
    elif result.returncode:
        raise ValueError((args, result.stderr[-1000:], result.stdout[-300:]))
    return result.stdout


def check(test, detail):
    if not test:
        raise ValueError(detail)


def main(tmp):
    source, db, inputs, saved = (tmp / x for x in ("native.noema", "project.db", "inputs.json", "report.json"))
    source.write_text("""module paths.
def $range :: arrow(int, [], int).
$range(X) := ( prim(intLt, [lit(int(10)), X]) ->
    ( prim(intLt, [X, lit(int(5))]) -> lit(int(0)) ; lit(int(1)) ) ; lit(int(2)) ).
def $predicate :: arrow(int, [], bool).
$predicate(X) := prim(intEq, [prim(intMod, [X, lit(int(7))]), lit(int(0))]).
def $repeat :: arrow(int, [], int).
$repeat(X) := ( app(ref($predicate), X) ->
    ( app(ref($predicate), X) -> lit(int(1)) ; lit(int(2)) ) ; lit(int(3)) ).
def $conj :: arrow(int, [], int).
$conj(X) := ( prim(boolAnd, [prim(intLe, [X, lit(int(4))]), prim(intLe, [lit(int(5)), X])]) ->
    lit(int(0)) ; lit(int(1)) ).
object(paths.flip, effect(effDecl(unit, bool))).
object(paths.wait, defn(defDecl(0, arrow(unit, [paths.flip], int),
    fn(unit, [paths.flip], int, ite(perform(paths.flip, var(0)), lit(int(0)), lit(int(1))))))).
object(paths.loop, defn(defDecl(0, arrow(bool, [], int),
    fn(bool, [], int, ite(var(0), app(var(1), var(0)), lit(int(1))))))).
""", encoding="utf8")

    def commit():
        run("noema-lang", "commit", "--db", db, "--in", source, "--author", "branch-test")

    def ask(*args, reject=None):
        text = run("noema-query", "--db", db, "branches", *args, reject=reject)
        return None if reject else json.loads(text)

    def sample(name, cases, reject=None):
        inputs.write_text(json.dumps(cases), encoding="utf8")
        return ask(name, "--cases", inputs, reject=reject)

    commit()
    found = ask("--all", "--dead")["definitions"]
    dead = {item["definition"]: item["branches"] for item in found if item["definition"].startswith("paths.")}
    check(set(dead) == {"paths.range", "paths.repeat", "paths.conj"}, dead)
    for name, suffix in [("range", "/T/T"), ("repeat", "/T/F"), ("conj", "/T")]:
        row, = dead["paths." + name]
        a, b = row["conflict"]
        check(row["id"].endswith(suffix) and a["binding"] == b["binding"] and
              row["status"] == "proven-unreachable", row)
    check({c["constraint"] for c in dead["paths.range"][0]["conflict"]} == {"≥ 11", "≤ 4"}, dead)
    rule = ('dead(D, E, Binding, A, B) :- native_branch(D, E, _, "proven-unreachable"), '
            'native_guard(D, E, E, _, _), native_conflict(D, E, Binding, A, B). '
            '? dead(D, E, Binding, A, B).')
    rows = run("noema-query", "--db", db, "datalog", "-e", rule).splitlines()
    named = [line.split("\t") for line in rows if line.startswith("paths.")]
    check(len(named) == len(dead), ("Datalog and JSON counts disagree", rows))
    for name, edge, binding, a, b in named:
        row, = dead[name]
        check(row["id"] == edge and row["conflict"][0]["binding"] == binding and
              [c["constraint"] for c in row["conflict"]] == [a, b], ("inconsistent Datalog evidence", row))
    cases = [{"id": "ten", "args": [10]}, {"id": "eleven", "args": [11]}]
    result = sample("paths.range", cases)
    check([r["trace"] for r in result["cases"]] ==
          [["root/body/F"], ["root/body/T", "root/body/T/F"]], result)
    saved.write_text(json.dumps(result), encoding="utf8")
    check(result == ask("paths.range", "--verify", saved), "clean replay diverged")
    for key in ("trace", "verdict", "snapshot"):
        forged = json.loads(json.dumps(result))
        if key == "trace":
            forged["cases"][0]["trace"] = []
        elif key == "verdict":
            forged["branches"][0]["status"] = "proven-unreachable"
        else:
            forged["snapshot"] = "0" * 64
        saved.write_text(json.dumps(forged), encoding="utf8")
        ask("paths.range", "--verify", saved, reject="differs from replay")
    sample("paths.range", cases * 2, reject="duplicate")
    sample("paths.range", [{"id": "bad", "args": [True]}], reject="wrong argument type")
    sample("paths.wait", [{"id": "bad", "args": [None], "answers": [1]}], reject="wrong response type")
    missing = sample("paths.wait", [{"id": "pause", "args": [None]}])
    check(not missing["cases"][0]["complete"] and all(b["status"] == "unknown" for b in missing["branches"]), missing)
    loop = sample("paths.loop", [{"id": "forever", "args": [True]}])
    check(loop["cases"][0]["truncated"] and not loop["cases"][0]["complete"] and
          [b["status"] for b in loop["branches"]] == ["witnessed-reachable", "unknown"], "unsafe truncation")
    saved.write_text(json.dumps(result), encoding="utf8")
    source.write_text("def paths.other :: int.\npaths.other := lit(int(42)).\n", encoding="utf8")
    commit()
    ask("paths.range", "--verify", saved, reject="differs from replay")
    check(ask("paths.range", "--verify", saved, "--base", str(result["revision"])) == result, "historical replay")
    print("Native dead-arm scan, bounds, pure calls, typed traces, tampering, fuel and revision checks passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
