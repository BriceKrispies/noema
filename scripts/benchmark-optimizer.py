"""Compare compiled Noema registry searches through persistent JSON-RPC (WG-7179).

Run from a trusted checkout with two comparably built executables. --rows is
an array of [id, Api.encObject] pairs, including all needed dependencies.
Preserve the encoder's field order. --workload writes a replayable JSONL
stream for 'noema --db FRESH.db rpc'. Freeze it before measuring with
--emit-only, then compare its SHA-256 to the report.

Wall time includes synchronous pipe traffic and the full optimize.select API.
Each process uses a separate fresh store. Commit, warmup, correctness checks,
startup and shutdown are untimed. This is a warm API comparison only.
"""
import argparse
from contextlib import contextmanager
from hashlib import sha256
import json
import os
from pathlib import Path
import platform
from statistics import median
import subprocess
import tempfile
from time import perf_counter_ns


FIXED = "bench.fixed"
TIE = "bench.tie"
NESTED = "bench.nested"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def encode(value):
    return json.dumps(value, separators=(",", ":"), ensure_ascii=False).encode("utf8")


def request(i, method, **params):
    return encode(dict(jsonrpc="2.0", id=i, method=method, params=params)) + b"\n"


def literal(n):
    return {"lit": {"int": n}}


def constant(body):
    return {"defn": dict(params=0, ty="int", body=body)}


def nested(offset):
    body = {"prim": ["int.add", [{"var": 0}, offset]]}
    fn = {"fn": dict(dom="int", eff=[], cod="int", body=body)}
    return {"defn": dict(params=0, ty={"arrow": ["int", [], "int"]}, body=fn)}


def workload(rows):
    controls = [[FIXED, constant(literal(1))],
                [TIE, constant({"prim": ["int.add", [literal(6), literal(0)]]})],
                [NESTED, nested({"prim": ["int.mul", [literal(2), literal(3)]]})]]
    keys = [key for key, _ in rows + controls]
    require(len(set(keys)) == len(keys), "duplicate or reserved workload id")
    # Noema.Optimize.eligible excludes the trusted and reflection namespaces.
    targets = [key for key, obj in rows if "defn" in obj and
               not key.startswith(("noema.", "host.", "meta."))]
    require(targets, "no eligible translated definitions")
    seed = request(0, "txn.commit", base=1, ops=[{"put": row} for row in rows + controls])
    # A disjoint closed call keeps interpreter cost constant even for higher-order
    # and polymorphic targets. Only the controls execute the target under edit.
    params = [dict(id=key, calls=[[FIXED, []]]) for key in targets]
    params.extend([dict(id=TIE, calls=[[TIE, []]]),
                   dict(id=NESTED, calls=[[NESTED, [{"int": n}]] for n in (-1, 0, 7)]),
                   dict(id=TIE, calls=[[TIE, []]], maxTrials=1)])
    lines = [request(i, "optimize.select", rev=2, family="registry", **p)
             for i, p in enumerate(params, 1)]
    return seed, lines, targets


def check_warmup(replies, targets):
    for i, reply in enumerate(replies, 1):
        require(reply.get("jsonrpc") == "2.0" and reply.get("id") == i,
                f"wrong response envelope at {i}")
        if i <= len(targets):
            result = reply.get("result", {})
            count = result.get("count")
            require(type(count) is int and count >= 0 and "error" not in reply and
                    result == dict(rev=2, id=targets[i - 1], family="registry", count=count,
                                   baseline=[3], selected=None), f"unexpected search result {reply}")
    # 6 + 0 has two equally cheap rewrites. Registry order must break the tie.
    # The second fold sits inside a function and is observed on three inputs.
    for reply, key, path, count, obj, before, after in [
            (replies[-3], TIE, [], 2, constant(literal(6)), [7], [3]),
            (replies[-2], NESTED, [0, 1], 1, nested(literal(6)), [15] * 3, [11] * 3)]:
        pick = dict(ordinal=0, rule="constant-fold", path=path, object=obj, steps=after)
        expected = dict(rev=2, id=key, family="registry", count=count, baseline=before, selected=pick)
        require("error" not in reply and reply.get("result") == expected, f"wrong selection {reply}")
    refusal = dict(code=-32602, message="candidate budget exceeded", data=None)
    require("result" not in replies[-1] and replies[-1].get("error") == refusal,
            f"wrong budget refusal {replies[-1]}")


@contextmanager
def server(exe, db):
    env = dict(os.environ, NOEMA_JOURNAL="off")
    with subprocess.Popen([exe.resolve(), "--db", db, "rpc"], env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as proc:
        try:
            yield proc
            proc.stdin.close()
            require(not proc.stdout.read(), f"extra output from {exe}")
            require(proc.wait() == 0, f"{exe} exited with {proc.returncode}")
        finally:
            if proc.poll() is None:
                proc.kill()


def exchange(proc, line):
    proc.stdin.write(line)
    proc.stdin.flush()
    reply = proc.stdout.readline()
    require(reply.endswith(b"\n"), "incomplete RPC reply")
    return reply


def compare(actual, reference, label):
    require(len(actual) == len(reference), f"{label} response count mismatch")
    if actual != reference:
        i = next(i for i, (a, b) in enumerate(zip(actual, reference)) if a != b)
        raise ValueError(f"{label} mismatch at request {i + 1}: {actual[i]!r} != {reference[i]!r}")


def digest(path):
    h = sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def summarize(samples):
    old = median(s["oldNs"] for s in samples)
    new = median(s["newNs"] for s in samples)
    wins = sum(s["newNs"] < s["oldNs"] for s in samples)
    gains = {order: median(1 - s["newNs"] / s["oldNs"] for s in samples if s["first"] == order)
             for order in ("old", "new")}
    return dict(oldMedianNs=old, newMedianNs=new, reduction=1 - new / old, newWins=wins,
                medianPairedReductionByFirst=gains,
                criterion="lower median, wins >= 75%, positive median paired reduction in both orders",
                passed=new < old and wins * 4 >= len(samples) * 3 and min(gains.values()) > 0)


def measure(args, seed, lines, targets):
    hashes = {side: digest(path) for side, path in [("old", args.old), ("new", args.new)]}
    require(hashes["old"] != hashes["new"], "identical binaries cannot demonstrate a gain")
    with tempfile.TemporaryDirectory() as root, server(args.old, Path(root) / "old.db") as old, \
            server(args.new, Path(root) / "new.db") as new:
        procs = {"old": old, "new": new}
        receipt = exchange(old, seed)
        require(receipt == exchange(new, seed), "different transaction replies")
        tx = json.loads(receipt)
        result = tx.get("result", {})
        require(tx.get("id") == 0 and result.get("committed") is True and result.get("rev") == 2,
                f"failed to seed fresh stores: {tx}")
        expected = [exchange(old, line) for line in lines]
        compare([exchange(new, line) for line in lines], expected, "warmup")
        replies = [json.loads(line) for line in expected]
        check_warmup(replies, targets)
        batch = lines * args.repeat
        reference = expected * args.repeat
        samples = []
        for i in range(args.pairs):
            order = ("new", "old") if i % 2 else ("old", "new")
            sample = {"first": order[0]}
            for side in order:
                proc = procs[side]
                start = perf_counter_ns()
                actual = [exchange(proc, line) for line in batch]
                elapsed = perf_counter_ns() - start
                compare(actual, reference, f"pair {i + 1} ({side})")
                sample[side + "Ns"] = elapsed
                del actual
            sample["newWon"] = sample["newNs"] < sample["oldNs"]
            samples.append(sample)
        for proc in procs.values():
            head = json.loads(exchange(proc, request(0, "rev.get")))
            require(head.get("result") == result["revision"], "selection changed the store")
    sweeps = args.repeat * len(samples)
    return dict(binarySha256=hashes, system=platform.platform(), machine=platform.machine(),
                harnessSha256=digest(Path(__file__)), snapshot=result["revision"]["snapshot"],
                boundary="warm synchronous optimize.select RPC round trips, journal off",
                warmupPerBinary=len(lines), timedRequestsPerBinary=len(lines) * sweeps,
                timedTranslatedSearchesPerBinary=len(targets) * sweeps,
                timedSelectionsPerBinary=2 * sweeps, timedRefusalsPerBinary=sweeps,
                repeatsPerSample=args.repeat, pairs=args.pairs, samples=samples,
                exactReplyBytes=True, repliesSha256=sha256(b"".join(expected)).hexdigest(),
                replies=replies, **summarize(samples))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rows", type=Path, required=True)
    parser.add_argument("--old", type=Path)
    parser.add_argument("--new", type=Path)
    parser.add_argument("--pairs", type=int, default=10, help="alternating pairs (minimum 4)")
    parser.add_argument("--repeat", type=int, default=1, help="complete sweeps per sample")
    parser.add_argument("--workload", type=Path, help="write requests for replay to a new JSONL file")
    parser.add_argument("--emit-only", action="store_true", help="write workload without running either CLI")
    parser.add_argument("--out", type=Path, help="also save the report to a new file")
    args = parser.parse_args()
    if args.emit_only and not args.workload:
        parser.error("--emit-only requires --workload")
    if not args.emit_only and not (args.old and args.new):
        parser.error("supply --old and --new")
    if args.pairs < 4 or args.repeat < 1:
        parser.error("need at least four pairs and one sweep per sample")
    report = {}
    try:
        data = args.rows.read_bytes()
        seed, lines, targets = workload(json.loads(data))
        stream = seed + b"".join(lines)
        report.update(rowsSha256=sha256(data).hexdigest(), workloadSha256=sha256(stream).hexdigest(),
                      translatedTargets=targets, requestsPerSweep=len(lines))
        if args.workload:
            with args.workload.open("xb") as f:
                f.write(stream)
        if not args.emit_only:
            report.update(measure(args, seed, lines, targets))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        report.update(passed=False, error=str(error))
    print(json.dumps(report))
    if args.out:
        with args.out.open("xb") as f:
            f.write(encode(report) + b"\n")
    return 0 if report.get("passed", args.emit_only) else 1


if __name__ == "__main__":
    raise SystemExit(main())
