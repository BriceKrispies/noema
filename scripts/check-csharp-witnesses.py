"""WG-7077. Verify the complete C# inventory and separately authored reversible edits."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = ROOT / "plugins/csharp"
project = runpy.run_path(str(PLUGIN / "scripts/checked_project.py"))
capture, verify_edit, require, records, unhex = (
    project[k] for k in ("capture", "verify_edit", "require", "records", "unhex"))
run, CS = project["run"], project["CS"]
requests = json.loads((PLUGIN / "adversarial/requests.json").read_bytes())


def source_files():
    data = subprocess.check_output(["git", "-C", ROOT, "ls-files", "-z", "corpus/dotnet/*.cs"])
    paths = sorted(p.decode() for p in data.split(b"\0") if p)
    checked = {p.removeprefix("corpus/dotnet/"): (ROOT / p).read_bytes() for p in paths}
    require(checked and len(checked) == len(paths), "incomplete source inventory")
    return checked


def test_cases():
    cases = {p.name.removesuffix(".cases.tsv"): p.read_bytes()
            for p in sorted((PLUGIN / "agreement").glob("*.cases.tsv"))
            if p.name not in ("models.cases.tsv", "regex.cases.tsv")}
    required = {Path(p).name.removesuffix(".cases.tsv") for p in project["tools"]["CASES"]} - {"models", "regex"}
    require(set(cases) == required, "missing or unexpected Quarry member suites")
    schema = (ROOT / "corpus/db/schema.sql").read_bytes().decode("utf-8-sig").encode().hex()
    malformed = b"CREATE TABLE broken (id INTEGER".hex()
    for method, prefix in [("Initialize", "G:" + b"db/schema.sql".hex() + "="), ("Emit", "g:\tV:")]:
        name = "SchemaGenerator." + method
        for case_id, text in [("quarry", schema), ("unbalanced", malformed)]:
            cases[name] = cases[name].rstrip(b"\r\n") + f"\n{case_id}\t{prefix}{text}\th:F.newline=s:0d0a\n".encode()
    return cases


def emissions(encoded):
    """Decode the actual ordered AddSource events, including the distinction between empty and absent."""
    if encoded == "n:":
        return []
    require(encoded.startswith("n: @"), "expected a successful generator return with a trace")
    outputs = []
    for event in encoded[4:].split("~"):
        tag, hint, content = unhex(event).split(" ")
        require(tag == "source", "unexpected generator effect")
        outputs.append(dict(hint=unhex(hint), text=unhex(content)))
    return outputs


def check_generators(base, rows):
    golden = json.loads((PLUGIN / "adversarial/generator.json").read_bytes())
    generated = [(unhex(r[1]), int(r[2]), r[3]) for r in rows if r[0] == "file" and r[4] == "gen"
                 and unhex(r[5]) == "Quarry.SchemaGen.SchemaGenerator"]
    require(generated, "no generated file in the compiler export")
    for suite, spec in golden["suites"].items():
        answers = records((base / (suite + ".outputs.tsv")).read_bytes())
        require([v for k, v in answers if k == "unbalanced"] == ["x:FormatException"],
                "the malformed schema must fail in the generator")
        actual = {k: emissions(v) for k, v in answers if k != "unbalanced"}
        require(len(actual) + 1 == len(answers) and set(actual) == set(spec["cases"]) | {"quarry"},
                "generator golden inventory mismatch")
        for name, output in spec["cases"].items():
            require(actual[name] == golden["outputs"][output], f"{suite} {name}: unexpected emitted source")
        for pair, changed in [("schema-edit", True), ("control", False)]:
            a, b = spec["pairs"][pair]
            require((actual[a] != actual[b]) == changed, f"{suite} {pair}: invalid observation pair")
        files = [("generated/" + item["hint"], len(item["text"].encode()),
                  hashlib.sha256(item["text"].encode()).hexdigest()) for item in actual["quarry"]]
        require(files == generated, f"{suite}: actual schema differs from the project's generated files")
    print("Checked generator edits, controls, and exact emitted files for the complete Quarry schema.")


def negative(base, req):
    suite = req["suite"]
    cases = base / (suite + ".cases.tsv")
    export = base / "project.nsem"
    _, adapter = project["identify"](export.read_bytes(), cases.read_bytes(), suite)
    args = [CS, "observe-exact", export, req["key"], cases, adapter]
    outs = (base / (suite + ".outputs.tsv")).read_bytes().splitlines(keepends=True)
    with tempfile.TemporaryDirectory() as temp:
        bad = Path(temp) / "invalid.tsv"
        for rows, error in (([], "empty or malformed"), (outs[1:], "counts differ"),
                            (outs + outs[:1], "counts differ"), (outs[::-1], "wrong oracle"),
                            ([outs[0].rstrip() + b"\textra\n", *outs[1:]], "wrong oracle")):
            bad.write_bytes(b"".join(rows))
            run(*args, "--check", bad, refuse=error)
        for body, error in ((b"", "empty or malformed"), (cases.read_bytes() * 2, "duplicate case"),
                            (b"test\tunknown:0\n", "malformed argument")):
            bad.write_bytes(body)
            run(*args[:4], bad, adapter, refuse=error)
        run(CS, "observe-exact", export, req["key"].split("(")[0], cases, adapter, refuse="ambiguous member")
        run(*args, "--string", "999999", "61", "62", refuse="ambiguous operation")
    print("Rejected missing, extra, reordered and malformed answers, invalid calls, target and operation.")


def baseline(out):
    sources = source_files()
    data, _, results = capture(sources, out, test_cases())
    rows = records(data)
    check_generators(out, rows)
    owners = [unhex(r[1]) for r in rows if r[0] == "body" and r[3] == "-"]
    require(len(owners) == len(set(owners)) and set(owners) == {unhex(r[1]) for r in rows if r[0] == "body"},
            "missing or ambiguous body owner")
    coverage = (out / "coverage.txt").read_text(encoding="utf8")
    translated = [line.strip() for line in coverage.split("translated members:\n", 1)[1]
                  .split("effects of the translated members:", 1)[0].splitlines()]
    refused = [line.strip().rsplit("  ", 1) for line in coverage.split("refused members:\n", 1)[1].splitlines()]
    reasons = {key: why for why, key in refused}
    require(set(results) <= set(translated) and len(reasons) == len(refused) and all(reasons.values())
            and sorted(translated + list(reasons)) == sorted(owners), "inconsistent member inventory")
    negative(out, requests[0])
    report = dict(sources=len(sources), members=sum(r[0] == "member" for r in rows),
                  types=sum(r[0] == "type" for r in rows), bodies=len(owners),
                  translated=len(translated), refused=len(owners)-len(translated),
                  observed=len(results), cases=sum(results.values()))
    print(json.dumps(report))
    report["rows"] = [dict(key=k, translated=k in translated, refusal=reasons.get(k),
                           cases=results.get(k, 0)) for k in owners]
    report["export"] = hashlib.sha256(data).hexdigest()
    (out / "inventory.json").write_text(json.dumps(report, indent=2), encoding="utf8")


def check_caller(req, suites, base, forward, reverse):
    """Require a stored callers answer and the independently specified output delta."""
    caller = req["caller"]
    suite, key = caller["suite"], req["key"]
    doc, _ = project["identify"]((base / "project.nsem").read_bytes(), suites[suite], suite)
    keys = project["member_keys"]((base / "project.nsem").read_bytes())
    doc, key = keys[doc], keys[key]
    for root in [base, forward, reverse]:
        answer = run(project["QUERY"], "--db", root / "store.db", "callers", "csharp-roslyn:" + key)
        hits = answer.split("\nunresolved", 1)[0].splitlines()[1:]
        require(len(hits) == 1 and hits[0].startswith("  1. csharp-roslyn:" + doc + "  ") and
                hits[0].endswith("[roslyn-semantic-model]  (calls csharp-roslyn:" + key + ")"),
                "stored query returned the wrong caller")
    name = suite + ".outputs.tsv"
    reference = (base / name).read_bytes()
    before, after = (caller[k].encode().hex().encode() for k in ("before", "after"))
    require(reference.count(before) == 1 and any(row.startswith(caller["case"].encode() + b"\t") and
            before in row for row in reference.splitlines()), "missing caller control")
    require((forward / name).read_bytes() == reference.replace(before, after)
            and (reverse / name).read_bytes() == reference, "wrong downstream edit")
    return doc


def challenge_move(original, fresh, site, value, move, source):
    """A partially relinked declaration or a changed file digest must break the inverse."""
    rows = records(fresh)
    for tag, field in [("file", 3), ("type", 5), ("member", 8), ("const", 5)]:
        candidates = [r for r in rows if r[0] == tag and r[1 if tag == "file" else field] == move[1]]
        require(candidates, f"missing generated {tag} control")
        row = candidates[0]
        saved = row[field]
        row[field] = ("0" if saved[0] != "0" else "1") + saved[1:] if tag == "file" else move[0]
        corrupt = "".join("\t".join(r) + "\n" for r in rows).encode()
        try:
            project["verify_delta"](original, corrupt, site, value, move, source)
        except RuntimeError as error:
            require(str(error).startswith(f"unexpected {tag} delta:"), "wrong corruption diagnostic")
        else:
            raise RuntimeError(f"accepted corrupt generated {tag}")
        row[field] = saved
    print("Rejected changed generated bytes and stale type, member and constant locations.")


def exercise(base, out, req):
    sources = source_files()
    original = (base / "project.nsem").read_bytes()
    suite, key, file = (req[k] for k in ("suite", "key", "file"))
    suites = test_cases()
    cases = suites[suite]
    report = json.loads((base / "inventory.json").read_bytes())
    require(report["export"] == hashlib.sha256(original).hexdigest() and report["observed"] == len(suites),
            "wrong or incomplete baseline")
    baseline = (base / (suite + ".outputs.tsv")).read_bytes()
    before, after = req["before"], req["after"]
    # Locate the intended semantic operand independently of its source span.
    old, new = json.loads(before), json.loads(after)
    matches = [row for row in records(original) if row[0] == "body" and unhex(row[1]) == key
               and row[4] == "Literal" and unhex(row[-1]) == old]
    require(len(matches) == 1, "ambiguous literal in reference challenge")
    index = matches[0][2]
    require(sources[file].count(before.encode()) == 1, "stale reference source")
    reference = {**sources, file: sources[file].replace(before.encode(), after.encode())}
    print("Testing", key, req["intent"], flush=True)
    out.mkdir(parents=True)
    forward = out / "forward"
    updated, answers = verify_edit(sources, base, forward, key, index, new, suite, suites)
    require(updated == reference, "changed checkout differs from independent source edit")
    move = project["generated_move"](original, records(baseline), records(answers))
    if move:
        challenge_move(original, (forward / "project.nsem").read_bytes(), matches[0], new, move, sources[file])
    for probe in req["probes"]:
        call, a, b = (probe[k] for k in ("input", "before", "after"))
        require(call.split("\t")[0] == a.split("\t")[0] == b.split("\t")[0] and
                call in cases.decode().splitlines() and a in baseline.decode().splitlines()
                and b in answers.decode().splitlines(), ("independent answer mismatch", call))
    require({p["before"] == p["after"] for p in req["probes"]} == {True, False}, "missing independent control")
    reverse = out / "reverse"
    reverted, results = verify_edit(updated, forward, reverse, key, index, old, suite, suites)
    require(reverted == sources and results == baseline, "reverse changed source or behavior")
    require((base / "facts.tsv").read_bytes() == (reverse / "facts.tsv").read_bytes(), "query facts changed")
    restored = (reverse / "project.nsem").read_bytes()
    require([r for r in records(original) if r[0] != "build"] == [r for r in records(restored) if r[0] != "build"],
            "reverse changed semantic records")
    report = dict(key=key, index=index, cases=len(records(baseline)), independent=len(req["probes"]),
                  changed=sum(a != b for a, b in zip(records(baseline), records(answers))),
                  exports=[hashlib.sha256(b).hexdigest() for b in
                           (original, (forward / "project.nsem").read_bytes(), restored)])
    report["regressionCasesPerDirection"] = sum(len(project["tools"]["case_ids"](c)) for c in suites.values())
    if "caller" in req:
        report["caller"] = check_caller(req, suites, base, forward, reverse)
    (out / "verified.json").write_text(json.dumps(report, indent=2), encoding="utf8")
    print(json.dumps(report))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", required=True, type=Path)
    parser.add_argument("--edit", choices=[r["suite"] for r in requests])
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if args.edit:
        if not args.out:
            parser.error("supply a fresh --out directory for the checked snapshots")
        exercise(args.baseline, args.out, next(r for r in requests if r["suite"] == args.edit))
    else:
        baseline(args.baseline)
