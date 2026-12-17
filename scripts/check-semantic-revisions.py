"""Exercise the public CLI, its replay evidence, and fail-closed case handling."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


BIN = Path(os.getenv("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))


def run(tool, *args, reject=None):
    binary = BIN / (tool + (".exe" if os.name == "nt" else ""))
    proc = subprocess.run([binary, *args], capture_output=True, encoding="utf8", timeout=90)
    if reject is not None:
        if not proc.returncode or proc.stdout or reject not in proc.stderr:
            raise ValueError(("expected clean rejection", reject, proc.stdout[:300], proc.stderr))
        return
    if proc.returncode:
        raise ValueError((tool, args, proc.stderr))
    return proc.stdout


def check(tmp):
    db, source, samples, saved = (tmp / f for f in ["test.db", "app.noema", "inputs.json", "saved.json"])

    def commit(event):
        source.write_text(("" if event else "object(send, effect(effDecl(str, bool))).\n") +
                          "object(entry, defn(defDecl(0, arrow(bool, [], arrow(str, [send], str)), "
                          "fn(bool, [], arrow(str, [send], str), fn(str, [send], str, "
                          f"ite(var(2), {event or 'var(0)'}, var(0))))))).\n", encoding="utf8")
        flags = ("--authorize", "entry") if event else ()
        text = run("noema-lang", "commit", "--db", db, "--in", source, "--author", "revision-test", *flags)
        return re.search(r"committed revision (\d+)", text)[1]

    base = commit("")
    head = commit("letE(perform(send, var(0)), var(1))")

    def ask(*args, reject=None, old=base, new=head):
        raw = run("noema-query", "--db", db, "semantic-diff", "entry",
                  "--base", old, "--head", new, *args, reject=reject)
        return json.loads(raw) if raw else None

    text = "Ω🤔\n;\t"
    cases = [{"id": "send", "args": [True, text], "answers": [False]},
             {"id": "skip", "args": [False, text]},
             {"id": "invalid", "args": [True, text], "answers": [42]}]
    samples.write_text(json.dumps(cases), encoding="utf8")
    report = ask("--cases", samples, "--fuel", "300")
    if (report["summary"] != {"changed": 2, "matched": 1, "inconclusive": 0, "hiddenChanges": 1}
            or report["base"]["snapshot"] == report["head"]["snapshot"]
            or report["cases"][0]["after"]["effects"][0]["arg"] != {"str": text}
            or report["cases"][2]["after"]["result"]["outcome"] != "aborted"
            or report["cases"][2]["resultChanged"] is not None):
        raise ValueError(report)
    saved.write_text(json.dumps(report), encoding="utf8")
    if ask("--verify", saved) != report:
        raise ValueError("replay differs")
    ask("--verify", saved, old=head, new=base, reject="differs from replay")
    report["cases"][0]["after"]["effects"] = []
    saved.write_text(json.dumps(report), encoding="utf8")
    ask("--verify", saved, reject="differs from replay")
    for batch, reason in [([], "at least one"), ([cases[0]] * 2, "duplicate case"),
                          ([{"id": "bad", "args": [1]}], "invalid argument"),
                          ([dict(cases[0], responses=[])], "unknown or duplicate")]:
        samples.write_text(json.dumps(batch), encoding="utf8")
        ask("--cases", samples, reject=reason)
    print("Native revision comparison, typed response handling and tamper rejection passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory))
