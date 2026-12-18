"""WG-7221 controls against a built noema RPC server. No workloads are executed."""
from copy import deepcopy
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


def encode(value):
    return json.dumps(value, separators=(",", ":")).encode()


def digest(value):
    return sha256(encode(value)).hexdigest()


def workload(name):
    work = {k + "Sha256": digest([name, k]) for k in ("input", "store", "output", "effects", "obligations")}
    return dict(name=name, work=dict(work, workCount=10, workUnit="objects"),
                p90BudgetPermille=5, rssBudgetPermille=10)


def manifest(tag):
    env = dict(host="fixture", cpu="cpu", os="os", leanVersion="example", cores=2, logical=4,
               maxMHz=2500, ramBytes=10**9, leanSha256=digest(1), leancSha256=digest(2),
               harnessSha256=digest(3), runtimeSha256=digest(4))
    protocol = dict(boundary="launch-through-verified-exit", processTree="subject-and-descendants",
                    cache="cold", order="alternating-ab-ba", wallUnit="ns", rssUnit="bytes")
    return dict(version=1, a="baseline-" + tag, b="candidate-" + tag, env=env, protocol=protocol,
                warmup=1, reps=3, minPermille=20, primary="wallNs.p50", noise="max-both-noise-and-floor",
                aggregation="all-confirmations-and-all-budgets", selection="single-candidate-confirm-last",
                development=[workload("dev")], confirmation=[workload("holdout")])


def records(m, rev, candidate, peak):
    rows = []
    for wi, w in enumerate(m["development"] + m["confirmation"]):
        for role, run in enumerate([m["a"], m["b"]]):
            times = [990, 1000, 1010] if role == 0 else candidate
            samples = [dict(ordinal=8 * wi + 2 * i + (role ^ (i % 2)), work=deepcopy(w["work"]),
                            wallNs=t, peakRssBytes=(5000 if not i else peak if role else 1000))
                       for i, t in enumerate([99999] + times)]
            rows.append(dict(bench=2, manifestSha256=digest(m), freezeRev=rev, runId=run,
                             name=w["name"], env=m["env"].copy(), protocol=m["protocol"].copy(),
                             samples=samples))
    return rows


def summary(row):
    # Independent nearest-rank implementation over the retained, measured samples.
    samples = row["samples"][1:]
    ts = sorted(x["wallNs"] for x in samples)
    p10, p50, p90 = [ts[(len(ts) * p - 1) // 100] for p in (10, 50, 90)]
    return p50, p90, (p90 - p10) * 500 // p50, max(x["peakRssBytes"] for x in samples)


class Experiment(unittest.TestCase):
    def rpc(self, *calls):
        data = b"".join(encode(dict(jsonrpc="2.0", id=i, method=m, params=p)) + b"\n"
                        for i, (m, p) in enumerate(calls))
        proc = subprocess.run([self.exe, "--db", self.db, "rpc"], input=data, stdout=subprocess.PIPE,
                              check=True, timeout=60)
        replies = [json.loads(line) for line in proc.stdout.splitlines()]
        self.assertEqual([r["id"] for r in replies], list(range(len(calls))))
        return replies

    def test_frozen_pairs(self):
        root = Path(__file__).resolve().parents[1]
        self.exe = root / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")
        with tempfile.TemporaryDirectory() as tmp:
            self.db = Path(tmp) / "pairs.db"
            init, = self.rpc(("bench.init", {}))
            self.assertTrue(init["result"]["commit"]["committed"])
            for tag, times, peak, expected in [
                ("pass", [890, 900, 910], 1010, True),
                ("tie", [980, 980, 980], 1000, False),
                ("noise", [600, 900, 1000], 1000, False),
                ("rss", [890, 900, 910], 1011, False),
                ("tail", [890, 900, 1016], 1000, False),
            ]:
                m = manifest(tag)
                frozen, = self.rpc(("bench.freeze", {"manifest": m}))
                rev = frozen["result"]["commit"]["rev"]
                pins = dict(a=m["a"], b=m["b"], manifestSha256=digest(m), freezeRev=rev)
                self.assertEqual(frozen["result"]["manifestSha256"], digest(m))
                rows = records(m, rev, times, peak)
                if tag == "pass":
                    self.reject_controls(m, rows, pins)
                recorded, = self.rpc(("bench.recordPair", dict(pins, records=rows)))
                pair = recorded["result"]["commit"]["rev"]
                get = [("object.get", dict(rev=pair, id=f"bench.result/{r['runId']}/{r['name']}")) for r in rows]
                replay = dict(pins, rev=pair)
                response, prefix, changed, stale, *raw = self.rpc(
                    ("bench.replay", replay), ("bench.replay", dict(replay, a="base")),
                    ("bench.replay", dict(replay, minPermille=0)), ("bench.replay", dict(replay, rev=rev)), *get)
                for refusal in (prefix, changed, stale):
                    self.assertIn("error", refusal)
                stored = [json.loads(r["result"]["object"]["note"]["text"]) for r in raw]
                self.assertEqual(stored, rows)
                result = response["result"]
                self.assertEqual(result["passes"], expected)
                self.assertEqual([w["name"] for w in result["benchmarks"]], ["dev", "holdout"])
                for i, report in enumerate(result["benchmarks"]):
                    a, ta, na, ma = summary(stored[2 * i])
                    b, tb, nb, mb = summary(stored[2 * i + 1])
                    delta = (b - a) * 1000 // a
                    threshold = max(na, nb, m["minPermille"])
                    self.assertEqual((report["deltaPermille"], report["thresholdPermille"]), (delta, threshold))
                    self.assertEqual(report["verdict"], "faster" if delta < -threshold else "within-noise")
                    self.assertEqual(report["p90WithinBudget"], tb * 1000 <= ta * 1005)
                    self.assertEqual(report["rssWithinBudget"], mb * 1000 <= ma * 1010)

    def reject_controls(self, m, rows, pins):
        invalid = []
        for mutate in [
            lambda rs: rs.pop(),
            lambda rs: rs.__setitem__(1, rs[0]),
            lambda rs: rs[0].update(bench=1),
            lambda rs: rs[0].update(name="extra"),
            lambda rs: rs[0].update(manifestSha256=digest("other")),
            lambda rs: rs[0]["env"].update(leanSha256=digest("other")),
            lambda rs: rs[0]["env"].pop("cpu"),
            lambda rs: rs[0]["protocol"].update(wallUnit="ms"),
            lambda rs: rs[0]["samples"].pop(),
            lambda rs: rs[0]["samples"][1].update(ordinal=0),
            lambda rs: rs[0]["samples"][1].update(wallNs="1"),
            lambda rs: rs[0]["samples"][1].update(wallNs=0),
            lambda rs: rs[0]["samples"][1].update(peakRssBytes=0),
            lambda rs: rs[0]["samples"][1].pop("peakRssBytes"),
            lambda rs: rs[0]["samples"][1]["work"].update(workCount=9),
            lambda rs: rs[0]["samples"][1]["work"].update(outputSha256=digest("different")),
            lambda rs: rs[0]["samples"][1]["work"].pop("obligationsSha256"),
        ]:
            bad = deepcopy(rows)
            mutate(bad)
            invalid.append(("bench.recordPair", dict(pins, records=bad)))
        invalid.append(("bench.recordPair", dict(pins, records=rows, minPermille=1)))
        invalid.append(("bench.freeze", dict(manifest=dict(m, minPermille=1))))
        fresh = manifest("invalid")
        invalid.append(("bench.freeze", dict(manifest=dict(fresh, reps=0))))
        invalid.append(("bench.freeze", dict(manifest=dict(fresh, version=2))))
        fresh["confirmation"][0]["work"]["inputSha256"] = fresh["development"][0]["work"]["inputSha256"]
        invalid.append(("bench.freeze", dict(manifest=fresh)))
        for call, reply in zip(invalid, self.rpc(*invalid)):
            self.assertIn("error", reply, call[0])


if __name__ == "__main__":
    unittest.main()
