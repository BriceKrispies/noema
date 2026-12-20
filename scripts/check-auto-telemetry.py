"""Exercise the package entry hook and public Datalog interface without the user's journal."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


BIN = Path(os.getenv("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))


def check(root):
    env = dict(os.environ, NOEMA_RUNS_DIR=str(root), NOEMA_TEST_GROUP="probe", NOEMA_BUILD_REVISION="abc")
    for key in ("NOEMA_RUN_DIR", "NOEMA_JOURNAL"):
        env.pop(key, None)

    def query(*args, reject=False, **flags):
        proc = subprocess.run([BIN / "noema-query.exe", *args], env={**env, **flags}, timeout=30,
                              capture_output=True, encoding="utf8")
        if bool(proc.returncode) != reject:
            raise ValueError((args, proc.returncode, proc.stderr, proc.stdout))
        return proc.stdout

    plain = query("--help", NOEMA_JOURNAL="off")
    if list(root.iterdir()) or not plain or plain != query("--help"):
        raise ValueError("disabled recording or original main output changed")
    folder, = root.iterdir()
    trace, = folder.glob("*.jsonl")
    rows = [json.loads(line) for line in trace.read_bytes().splitlines()]
    main, = [r for r in rows if r.get("n") == "process.main"]
    if not any(r.get("k") == "e" and r["id"] == main["id"] for r in rows):
        raise ValueError("main not closed")
    first = query("telemetry", folder.name, "-e",
                  'seen(T,V) :- telemetry_group(R,F,T), telemetry_revision(R,F,V), '
                  'telemetry_gauge(R,F,"proc.cpu_ns",_,_), telemetry_run(R,"done","0"). ? seen(T,V).')
    if "probe\tabc" not in first or list(root.iterdir()) != [folder]:
        raise ValueError(("query recursed or missing observations", first))
    if plain != query("--help", NOEMA_RUN_DIR=str(folder)) or len(list(folder.glob("*.jsonl"))) != 2:
        raise ValueError("inherited run did not receive a separate trace")
    other = root / "fixture"
    other.mkdir()
    path = other / "explicit.jsonl"
    if query(f"--telemetry={path}", "--help", NOEMA_JOURNAL="off") != plain or not path.is_file():
        raise ValueError("explicit path did not override opt-out")
    events = [
        {"schema": "noema-telemetry", "version": 1, "unit": "ns", "pid": 1},
        {"k": "b", "id": 1, "n": "process.main", "t": 0},
        {"k": "b", "id": 2, "n": "left", "t": 10, "tid": 1},
        {"k": "b", "id": 3, "n": "right", "t": 20, "tid": 2},
        {"k": "e", "id": 2, "t": 30}, {"k": "e", "id": 3, "t": 40},
        {"k": "sample", "t": 30, "tid": 2, "rva": 99},
        {"k": "sample", "t": 40, "tid": 2, "rva": 0},
        {"k": "symbol", "n": "work", "rva": 99},
        {"k": "b", "id": 4, "n": "open", "t": 45},
        {"k": "drop", "n": 3}, {"k": "e", "id": 1, "t": 100},
    ]
    (other / "case.jsonl").write_text("".join(json.dumps(r) + "\n" for r in events) + "{\n", encoding="utf8")
    result = query("datalog", "--run", folder.name, "--run", other, "-e",
                   'detail(T,U) :- telemetry_coverage("fixture",F,T,U,1,3,1), '
                   'telemetry_sample("fixture",F,_,_,99,"named","work"), '
                   'telemetry_sample("fixture",F,_,_,0,"outside-image",_), '
                   'telemetry_span("fixture",F,_,_,_,"open",_,_,_,"truncated"), '
                   'telemetry_summary("fixture",F,"open",1,55,55,1), '
                   'telemetry_revision(_,_, "abc"). ? detail(T,U).')
    if "30\t70" not in result:
        raise ValueError(("overlap, truncation, sampling or run join", result))
    driver = [{"schema": "noema-telemetry", "version": 1, "unit": "ns"}]
    for i, test in enumerate(["a", "b"], 1):
        driver.extend([{"k": "b", "n": "test", "id": i, "t": (i - 1) * 7000000},
                       {"k": "a", "n": "name", "id": i, "s": test},
                       {"k": "a", "n": "lane", "id": i, "s": "B"},
                       {"k": "a", "n": "exit", "id": i, "v": 0},
                       {"k": "e", "id": i, "t": i * 7000000}])
    (other / "driver.jsonl").write_text("".join(json.dumps(r) + "\n" for r in driver), encoding="utf8")
    report = query("telemetry", other, Path(__file__).with_name("profile-tests.dl"))
    if "fixture\tB\t14\n" not in report or "fixture\tcase.jsonl\t1\t3\t1" not in report:
        raise ValueError(("driver aggregation or trace loss", report))
    # Both projections must include the same open span at the latest clock.
    # A summary-only read must not freeze a file while it is still growing.
    summary = '? telemetry_summary("fixture","case.jsonl","open",Calls,Ns,Longest,Truncated).'
    if "1\t55\t55\t1" not in query("telemetry", other, "-e", summary):
        raise ValueError("missing live total")
    with (other / "case.jsonl").open("a", encoding="utf8") as f:
        f.write('{"k":"e","id":4,"t":120}\n')
    if "1\t75\t75\t0" not in query("telemetry", other, "-e", summary):
        raise ValueError("stale open total")
    # Overlap across processes, wait-only time and an unfinished tail.
    merged = root / "overlap"
    merged.mkdir()
    for name, events in {
        "host": [
            {"k":"b","id":1,"n":"process.main","t":0},
            {"k":"b","id":2,"n":"wait.child","p":1,"t":10},
            {"k":"e","id":2,"t":90}, {"k":"e","id":1,"t":100}],
        "worker": [
            {"k":"b","id":1,"n":"io.read","t":20},
            {"k":"a","id":1,"n":"path","s":"input"},
            {"k":"e","id":1,"t":55},
            {"k":"b","id":2,"n":"io.read","t":55},
            {"k":"a","id":2,"n":"path","s":"input"},
            {"k":"e","id":2,"t":70},
            {"k":"b","id":3,"n":"parse","t":70},
            {"k":"stack","n":"cpu","t":72,"tid":9,"frames":[40,"caller"]},
            {"k":"stack","n":"allocation","t":73,"tid":9,"v":4096,"frames":["new"]},
            {"k":"symbol","rva":40,"n":"leaf"}],
        "overlapping": [
            {"k":"b","id":1,"n":"compute","t":50},
            {"k":"e","id":1,"t":80}]
    }.items():
        data = [{"schema":"noema-telemetry","version":1,"epoch_ns":1000}] + events
        (merged / (name + ".jsonl")).write_text("".join(json.dumps(r)+"\n" for r in data),encoding="utf8")
    joined = query("telemetry", merged, "-e",
        'ok(R) :- telemetry_accounting(R,100,60,60,20,20,0), '
        'telemetry_summary(R,"worker.jsonl","io.read",2,50,35,0), '
        'telemetry_wait(R,_,_,"child",80,"closed"), telemetry_repeat(R,"io.read","path","input",2,50), '
        'telemetry_allocation(R,F,"sample-estimate",4096), telemetry_stack(R,F,I,9,72,"cpu",_), '
        'telemetry_frame(R,F,I,0,"leaf"),telemetry_frame(R,F,I,1,"caller"). ? ok(R).')
    if "\noverlap\n" not in joined:
        raise ValueError(("runtime join", joined))

    report = query("telemetry", merged, Path(__file__).resolve().with_name("profile-runtime.dl"))
    if "io.read\tpath\t1\t2\t50" not in report or "overlap\t100\t60\t60\t20\t20\t0" not in report:
        raise ValueError(("runtime report", report))

    # A plain Node script, outside every language frontend, exercises the runtime.
    node = root / "node"
    node.mkdir()
    runtime = Path(__file__).resolve().parents[1] / "runtime/telemetry/node.cjs"
    snippet = """const fs = require('node:fs');
    for (let i=0;i<2;i++) fs.readFileSync(process.argv[1]);
    function workload() { let xs = []; for(let i=0;i<120000;i++) xs.push({value:i}); return xs.length; }
    for(let n=0;n<12;n++) workload();
    if(global.gc)global.gc();
    setImmediate(()=>setImmediate(()=>console.log('unchanged')));"""
    result = subprocess.run(["node","--expose-gc","--require",runtime,"-e",snippet,runtime],
                            env={**env, "NOEMA_RUN_DIR":str(node),"NOEMA_SAMPLE_MS":"5"},
                            capture_output=True,text=True,timeout=25)
    if result.returncode or result.stdout.strip() != "unchanged":
        raise ValueError(("node adapter", result.stderr))
    if len(list(node.glob("*-node.jsonl"))) != 1:
        raise ValueError("worker inherited process recording")
    records = [json.loads(line) for f in node.glob("*.jsonl") for line in f.read_bytes().splitlines()]
    if not (any(r.get("n") == "profile.windows" for r in records)
            and any(r.get("k") == "stack" and r["n"] == "cpu" and len(r["frames"]) >= 2 for r in records)
            and any(r.get("n") == "allocation" and r["v"] > 0 for r in records)
            and any(r.get("n") == "gc.events" for r in records)
            and any(r.get("n") == "profile.checkpoint" for r in records)
            and any(r.get("n") == "profile.next_window_ms" and 15000 <= r["v"] <= 60000 for r in records)
            and any(r.get("n") == "profile.heap_windows" for r in records)
            and sum(r.get("n") == "io.read" for r in records) >= 2):
        raise ValueError(("missing runtime records", {r.get("n") for r in records}))
    query("telemetry", "missing", reject=True)
    query("telemetry", other, "--run", other, reject=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
    print("automatic telemetry and Datalog observations passed")
