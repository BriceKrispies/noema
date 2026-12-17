"""Attack native revision comparisons with executions independently replayed by expr.eval."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


BIN = Path(os.environ.get("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))
FUEL = 1000


def run(tool, *args, stdin=None):
    binary = BIN / (tool + (".exe" if os.name == "nt" else ""))
    result = subprocess.run([binary, *args], input=stdin, encoding="utf8", capture_output=True, timeout=90)
    if result.returncode:
        raise ValueError((tool, args, result.stderr[-2000:], result.stdout[-500:]))
    return result.stdout


# The public definition never changes. Its dependency selects a mutation by input.
TY = "adt(red.packet, [])"
ROW = "[red.read, red.write]"
DECL = ('object(red.packet, type(typeDecl(0, [ctorDecl("A", [bool, int]), ctorDecl("B", [bool, int]), '
        'ctorDecl("Deferred", [arrow(int, [], int)])]))).')
PACKET = f"con(red.packet, [], 0, [lit(bool(true)), lit(int({2**90}))])"
NEIGHBOR = PACKET.replace(str(2**90), str(2**90 + 1))
OTHER_TAG = PACKET.replace("[], 0", "[], 1")
READ = f"perform(red.read, {PACKET})"
WRITE = f"perform(red.write, {PACKET})"
FAIL = f'fail({TY}, "denied")'
LOOP = "app(var(1), var(0))"
CALLBACK = "con(red.packet, [], 2, [fn(int, [], int, lit(int(1)))])"
ALTERNATE = CALLBACK.replace("int(1)", "int(2)")
SEND_CALLBACK = f"perform(red.write, {CALLBACK})"
REFUSAL = f'fail({TY}, "refused:unimplemented")'


def sequence(*ops, result=PACKET):
    for op in reversed(ops):
        result = f"letE({op}, {result})"
    return result


MUTATIONS = [
    (sequence(READ, WRITE), sequence(WRITE, READ)),
    (sequence(READ), sequence(READ, READ)),
    (sequence(WRITE), sequence(f"perform(red.write, {NEIGHBOR})")),
    (sequence(READ), f"ite({READ}, {sequence(WRITE)}, {PACKET})"),
    (FAIL, f'fail({TY}, "expired")'),
    (sequence(READ, result=FAIL), sequence(WRITE, result=FAIL)),
    (PACKET, NEIGHBOR),
    (PACKET, OTHER_TAG),
    (PACKET, f"ite(lit(bool(true)), {PACKET}, {sequence(WRITE)})"),
    (PACKET, FAIL),
    (LOOP, LOOP),
    (PACKET, LOOP),
    # All closure bodies encode to the same JSON marker, even when nested inside data.
    (CALLBACK, ALTERNATE),
    (sequence(SEND_CALLBACK), sequence(f"perform(red.write, {ALTERNATE})")),
    (REFUSAL, REFUSAL),
    # Opacity in one dimension cannot erase a witnessed change in the other.
    (CALLBACK, sequence(READ, result=CALLBACK)),
    (sequence(SEND_CALLBACK), sequence(SEND_CALLBACK, result=NEIGHBOR)),
]
# Several cases use the same arguments with different answer tapes. Tape exhaustion
# cannot erase a difference in the *unanswered* request or certify a common prefix.
CASES = [
    ("reordered", 0, [True, False], "changed"),
    ("repeated", 1, [False, False], "changed"),
    ("payload", 2, [True], "changed"),
    ("extra-write", 3, [True, False], "changed"),
    ("inactive-write", 3, [False, True], "matched"),
    ("same-prefix", 3, [], "inconclusive"),
    ("pending-payload", 2, [], "changed"),
    ("failure-message", 4, [], "changed"),
    ("effect-before-failure", 5, [True], "changed"),
    ("wide-field", 6, [], "changed"),
    ("constructor-tag", 7, [], "changed"),
    ("dead-edit", 8, [], "matched"),
    ("new-failure", 9, [], "changed"),
    ("both-exhausted", 10, [], "inconclusive"),
    ("one-exhausted", 11, [], "inconclusive"),
    ("nested-closure", 12, [], "inconclusive"),
    ("callback-payload", 13, [True], "inconclusive"),
    ("shared-refusal", 14, [], "inconclusive"),
    ("sealed-opaque-result", 15, [False], "changed"),
    ("changed-after-callback", 16, [True], "changed"),
]


def definition(name, body):
    return (f"object(red.{name}, defn(defDecl(0, arrow(int, {ROW}, {TY}), "
            f"fn(int, {ROW}, {TY}, {body})))).")


def commit(db, source, objects, authorize=None):
    source.write_text("\n".join(objects) + "\n", encoding="utf8")
    flags = ("--authorize", authorize) if authorize else ()
    output = run("noema-lang", "commit", "--db", db, "--in", source, "--author", "revision-test", *flags)
    return int(re.search(r"committed revision (\d+)", output)[1])


def program(side):
    objects = []
    if side == 0:
        objects.extend([
            DECL,
            f"object(red.read, effect(effDecl({TY}, bool))).",
            f"object(red.write, effect(effDecl({TY}, bool))).",
            f"object(red.poll, effect(effDecl(unit, array({TY})))).",
            ("object(red.pollProbe, defn(defDecl(0, arrow(int, [red.poll], int), "
             "fn(int, [red.poll], int, letE(perform(red.poll, lit(unit)), lit(int(7)))))))."),
            definition("probe", "app(ref(red.worker, []), var(0))"),
        ])
    body = PACKET
    for i in reversed(range(len(MUTATIONS))):
        body = f"ite(prim(intEq, [var(0), lit(int({i}))]), {MUTATIONS[i][side]}, {body})"
    objects.append(definition("worker", body))
    return objects


def oracle(db, revisions):
    # Read both snapshots through the reference RPC, including each request in order.
    requests = []

    def enqueue(method, params):
        requests.append(json.dumps({"jsonrpc": "2.0", "id": len(requests), "method": method, "params": params}))

    for _, arg, answers, _ in CASES:
        for rev in revisions:
            expr = {"app": [{"ref": ["red.probe", []]}, {"lit": {"int": arg}}]}
            enqueue("expr.eval", {"rev": rev, "expr": expr, "fuel": FUEL,
                                  "responses": [{"bool": b} for b in answers]})
            enqueue("trace.get", {"trace": len(requests) // 2})
    replies = run("noema", "--db", db, "rpc", stdin="\n".join(requests) + "\n").splitlines()
    if len(replies) != len(requests):
        raise ValueError(("missing reference replies", len(replies), len(requests)))
    parsed = {r["id"]: r["result"] for r in map(json.loads, replies)}
    for i in range(0, len(requests), 2):
        evaluation, trace = parsed[i], parsed[i + 1]
        if evaluation["trace"] != trace["trace"] or trace["rev"] != revisions[(i // 2) % 2]:
            raise ValueError(("incorrect trace", evaluation, trace))
        effects = [(e["op"], e["arg"]) for e in trace["events"] if e["event"] == "request"]
        yield evaluation["result"], effects


def check(tmp):
    db, source, batch = tmp / "red.db", tmp / "red.noema", tmp / "cases.json"
    revisions = [commit(db, source, program(0)), commit(db, source, program(1), "red.worker")]
    samples = [{"id": key, "args": [arg], "answers": answers} for key, arg, answers, _ in CASES]
    batch.write_text(json.dumps(samples), encoding="utf8")
    rows = json.loads(run("noema-query", "--db", db, "semantic-diff", "red.probe",
                          "--base", str(revisions[0]), "--head", str(revisions[1]),
                          "--fuel", str(FUEL), "--cases", batch))["cases"]
    by_id = {r["id"]: r for r in rows}
    if len(rows) != len(CASES) or len(by_id) != len(CASES):
        raise ValueError(("duplicated or missing cases", rows))
    reference = oracle(db, revisions)
    for key, _, _, expected in CASES:
        row = by_id[key]
        before, after = next(reference), next(reference)
        if key in ("nested-closure", "callback-payload", "shared-refusal"):
            if row["status"] != expected or before != after:
                raise ValueError(("opaque values mistaken for observable equality", key, before, after, row))
            continue
        if key == "sealed-opaque-result":
            if (row["status"] != expected or row["effectsChanged"] is not True
                    or row["resultChanged"] is not None or before[1] == after[1]):
                raise ValueError(("sealed trace difference lost", before, after, row))
            continue
        if key == "changed-after-callback":
            if (row["status"] != expected or row["resultChanged"] is not True
                    or row["effectsChanged"] is not None or before[0] == after[0]):
                raise ValueError(("known return difference lost", before, after, row))
            continue
        for side, (outcome, effects) in zip(("before", "after"), (before, after)):
            complete = outcome["outcome"] in ("value", "failed")
            actual = [(e["op"], e["arg"]) for e in row[side]["effects"]]
            if row[side]["complete"] is not complete or actual != effects:
                raise ValueError(("disagrees with reference", key, side, outcome, effects, row))
        results = before[0] != after[0] if row["before"]["complete"] and row["after"]["complete"] else None
        effects = None if expected == "inconclusive" else before[1] != after[1]
        if row["status"] != expected or row["resultChanged"] is not results or row["effectsChanged"] is not effects:
            raise ValueError(("lost or invented behavior change", key, expected, before, after, row))
        if results is not None and row["hiddenChange"] is not (effects and not results):
            raise ValueError(("same-result change mislabeled", key, row))
        if effects:
            common = min(len(before[1]), len(after[1]))
            first = next((i for i in range(common) if before[1][i] != after[1][i]), common)
            if row["firstEffectDifference"] != first:
                raise ValueError(("wrong divergence index", key, first, row))
    # Swap constructor names but retain both ordinals and field types. The raw
    # representation of every value is unchanged. The interpreted tag has changed.
    renamed = DECL.replace('"A"', '"TMP"').replace('"B"', '"A"').replace('"TMP"', '"B"')
    last = commit(db, source, [renamed], "red.packet")
    batch.write_text(json.dumps([{"id": "renamed", "args": [8], "answers": []}]), encoding="utf8")
    row, = json.loads(run("noema-query", "--db", db, "semantic-diff", "red.probe",
                          "--base", str(revisions[1]), "--head", str(last), "--cases", batch))["cases"]
    if row["status"] == "matched":
        raise ValueError(("constructor names lost at equal ordinal", row))
    # Same operation, same unit request, same final 7. Only the interpreted
    # answer changed, deep inside an array. A spare answer must remain unused.
    packet = {"con": {"type": "red.packet", "ctor": 0, "args": [{"bool": True}, {"int": 0}]}}
    batch.write_text(json.dumps([
        {"id": "consumed", "args": [0], "answers": [{"array": [packet]}]},
        {"id": "unused", "args": [0], "answers": [{"array": []}, {"array": [packet]}]},
    ]), encoding="utf8")
    polls = json.loads(run("noema-query", "--db", db, "semantic-diff", "red.pollProbe",
                            "--base", str(revisions[1]), "--head", str(last), "--cases", batch))["cases"]
    if {r["id"]: r["status"] for r in polls} != {"consumed": "changed", "unused": "matched"}:
        raise ValueError(("reached and unreached answer meanings confused", polls))
    print(f"semantic revision attacks passed ({len(CASES) + 3} cases, {2 * len(CASES)} reference runs)")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory))
