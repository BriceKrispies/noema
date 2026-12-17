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
    query("telemetry", "missing", reject=True)
    query("telemetry", other, "--run", other, reject=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        check(Path(temp))
    print("automatic telemetry and Datalog observations passed")
