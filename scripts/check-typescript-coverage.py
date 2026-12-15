"""WG-7072, WG-7073. Join a native census to calls and checked edit round trips.

Set NOEMA_TS_EVIDENCE to a fresh JSONL path when running the native edit
harnesses. Pass their output via --evidence. Without it the report inventories
inputs and candidates only. Receipts are observations from trusted harness
runs, not proof of general editability or cryptographically signed evidence.

Structural rows have no candidate site. A checked candidate needs two distinct
completed inputs at its entry to be possibleUnverified. noEligibleOracle means
those inputs are missing and no checked linked edit supplied a witness. Only
the edited target receives credit, even if it had to change a linked equation.
Direct exports need a changed and a distinct unchanged typed input. Other
recorded inputs remain regressions. The TypeScript breakdown counts all
native definitions from TypeScript files, including ones with no edit site.
"""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = ROOT / "plugins/typescript"
STATUSES = ("unchecked", "structural", "noEligibleOracle", "possibleUnverified",
            "noControl", "verifiedDirect", "verifiedLinked", "verifiedReplay")
TS_SUFFIXES = (".ts", ".tsx", ".mts", ".cts")


def record_no_control(view, cases, changes):
    """Call after a rejected preview and verified unchanged base."""
    dest = os.getenv("NOEMA_TS_EVIDENCE")
    if not dest:
        return
    ids = [line.split("\t", 1)[0] for line in cases.read_text(encoding="utf-8-sig").splitlines()]
    target = {k: view["target"][k] for k in ("key", "file", "compiler", "rules", "content")}
    with Path(dest).open("a", encoding="utf8", newline="\n") as out:
        out.write(json.dumps(dict(noControl=target, ids=ids, changes=changes, implementation=implementation()),
                             separators=(",", ":")) + "\n")


def record(forward, reverse, cases, expected, supplemental=""):
    """Call only after checking both independent golden checkouts and verify."""
    dest = os.getenv("NOEMA_TS_EVIDENCE")
    if not dest:
        return

    def applied(result):
        target = result["target"]
        if not result["changed"] or result["rev"] == target["base"]:
            raise ValueError("expected a committed native edit")
        return dict(target={k: target[k] for k in ("key", "file", "compiler", "rules", "content")},
                    related=[item["key"] for item in result.get("related", [])],
                    intent=result["intent"], resultCompiler=result["resultCompiler"],
                    receipt=result["receipt"], evidence=result["evidence"])

    ids = [line.split("\t", 1)[0] for line in cases.read_text(encoding="utf-8-sig").splitlines()]
    run = dict(forward=applied(forward), reverse=applied(reverse), ids=ids,
               changes=expected, supplemental=supplemental, implementation=implementation())
    with Path(dest).open("a", encoding="utf8", newline="\n") as out:
        out.write(json.dumps(run, separators=(",", ":")) + "\n")


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def digest(value):
    return sha256(value.encode("utf8")).hexdigest()


def is_digest(value):
    return isinstance(value, str) and re.fullmatch("[0-9a-f]{64}", value) is not None


def file_digest(path):
    value = sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


def implementation():
    # The executable hash alone does not cover the project adapter, the
    # inverse rules, or the TypeScript input validator used by the harness.
    sources = sorted(p for folder in ("project", "export") for p in (PLUGIN / folder).glob("*")
                     if p.suffix in (".cjs", ".mjs", ".js"))
    return digest(json.dumps([(p.relative_to(PLUGIN).as_posix(), file_digest(p)) for p in sources]))


def current_tools(binary):
    launcher = binary / ("noema-sandbox-demo.exe" if os.name == "nt" else "noema-sandbox-demo")
    return dict(node=json.loads((PLUGIN / "pins.json").read_bytes())["node"]["files"]["node.exe"],
                directDriver=file_digest(PLUGIN / "project/native-direct.mjs"),
                regressionDriver=file_digest(PLUGIN / "agreement/driver.mjs"),
                sandbox=file_digest(launcher))


def read_recording(cases, node):
    """Pair rows positionally, preserving traces as part of the outcome."""
    calls = cases.read_text(encoding="utf-8-sig").splitlines()
    answers = node.read_text(encoding="utf-8-sig").splitlines()
    require(len(calls) == len(answers), "case and recording counts differ")
    result = {}
    for n, (line, answer) in enumerate(zip(calls, answers), 1):
        fields, values = line.split("\t"), answer.split("\t")
        i = fields[0]
        require(len(fields) >= 2 and all(fields) and re.fullmatch("[!-~]+", i) and i not in result,
                f"duplicate or invalid case at line {n}")
        require(len(values) in (2, 3) and all(values) and values[0] == i,
                f"missing or misordered recording at {i}")
        key, args = fields[1], fields[2:]
        tape = args.pop()[5:].split("|") if args and args[-1].startswith("host:") else []
        if args and args[-1] == "turns":
            require(tape, f"missing host tape at {i}")
            args.pop()
        stop = values[1] == "nohost"
        trace = values[2].split(";") if len(values) == 3 else []
        require(all(tape) and all(trace) and len(trace) == len(tape) + int(stop)
                and not any(a.startswith("host:") or a == "turns" for a in args),
                f"inconsistent host recording at {i}")
        # An entry key alone says nothing about export visibility. Count plain
        # inputs separately from those requiring the instrumented driver.
        plain = (not trace and not key.startswith(("new:", "lib:"))
                 and not any(a.startswith("new:") or "hostfn:" in a for a in args))
        result[i] = dict(key=key, line=line, input=line.split("\t", 1)[1],
                         outcome=answer.split("\t", 1)[1], stop=stop, plain=plain)
    return result


def observation(run, identity, definitions, calls, tools):
    """Reconcile both applied receipts with the independent inputs and deltas."""
    f, r = run["forward"], run["reverse"]
    target, undo = f["target"], r["target"]
    key = target["key"]
    row = definitions[key]
    require(row["checked"] and row["candidate"] and target["file"] == row["file"]
            and target["content"] == row["content"] and is_digest(row["content"])
            and all(target[k] == identity[k] for k in ("compiler", "rules")),
            f"{key}: wrong project, rules or edit candidate")
    require(all(target[k] == undo[k] for k in ("key", "file", "rules")) and f["receipt"] != r["receipt"]
            and f["intent"] == undo["content"] and r["intent"] == target["content"]
            and f["resultCompiler"] == undo["compiler"] and r["resultCompiler"] == target["compiler"]
            and all(is_digest(x[k]) for x in (target, undo) for k in ("content", "compiler"))
            and target["content"] != undo["content"] and target["compiler"] != undo["compiler"]
            and f["related"] == r["related"] and len(set(f["related"])) == len(f["related"])
            and all(k != key and k in definitions and definitions[k]["checked"] for k in f["related"]),
            f"{key}: inconsistent inverse or linked definitions")
    ids, changes = run["ids"], run["changes"]
    require(len(set(ids)) == len(ids) and changes and set(changes) <= set(ids),
            f"{key}: missing, repeated or unobserved changes")
    for i, pair in changes.items():
        require(isinstance(pair, list) and len(pair) == 2 and pair[0] == calls[i]["outcome"]
                and isinstance(pair[1], str) and pair[1] and pair[0] != pair[1] and not calls[i]["stop"],
                f"{key}: incorrect baseline or change at {i}")

    a, b = f["evidence"], r["evidence"]
    stops = [i for i in ids if calls[i]["stop"]]
    extra = run["supplemental"].splitlines()
    require([s.split("\t")[0] for s in extra] == [i + ".complete" for i in stops],
            f"{key}: missing host completions")
    inputs = digest("".join(calls[i]["line"] + "\n" for i in ids) + "".join(s + "\n" for s in extra))
    require(a["mode"] in ("direct", "witness"), f"{key}: unknown evidence mode")
    direct = a["mode"] == "direct"
    eligible = [i for i in ids if not calls[i]["stop"] and
                (calls[i]["key"] == key if direct else not calls[i]["key"].startswith("lib:"))]
    changed = [i for i in eligible if i in changes]
    witnesses = [] if direct else [dict(id=i, key=calls[i]["key"]) for i in changed]
    entries = sorted({calls[i]["key"] for i in changed})
    require(entries and (direct or set(entries) <= set(f["related"]) | {key}),
            f"{key}: no observed change at target or checked linked entry")
    controls = [i for i in eligible if i not in changes]
    for i in changed:
        require(any(calls[j]["key"] == calls[i]["key"] and calls[j]["input"] != calls[i]["input"]
                    for j in controls), f"{key}: no distinct same-entry control for {i}")
    # A direct export may witness an edit of a lifted callback. Verify the
    # compiler's typed subset at that export, never at an unrelated caller.
    exports, typed = a["directEntries"], a.get("typed", [])
    require(isinstance(exports, list) and len(set(exports)) == len(exports) and set(exports) <= set(entries)
            and isinstance(typed, list) and len(set(typed)) == len(typed)
            and set(typed) <= set(eligible) and typed == b.get("typed", []),
            f"{key}: inconsistent typed inputs or direct entries")
    plain = [i for i in eligible if calls[i]["key"] in exports and calls[i]["plain"]]
    for entry in exports:
        valid = [i for i in plain if i in typed and calls[i]["key"] == entry]
        changed_inputs = {calls[i]["input"] for i in valid if i in changes}
        control_inputs = {calls[i]["input"] for i in valid if i not in changes}
        require(changed_inputs and control_inputs and len(changed_inputs | control_inputs) > 1,
                f"{key}: missing typed change and distinct typed control at {entry}")
    require(is_digest(a["boundary"]) and a["boundary"] == b["boundary"],
            f"{key}: mismatched host boundary")
    for applied in (f, r):
        ev = applied["evidence"]
        require(is_digest(applied["receipt"]) and all(ev[k] == v for k, v in tools.items())
                and ev["directEntries"] == exports and ev["direct"] == len(plain)
                and ev["mode"] == a["mode"] and ev["cases"] == len(ids) and ev["inputs"] == inputs
                and ev["boundaryStops"] == stops and ev["supplemental"] == len(extra)
                and sorted(ev["changed"]) == sorted(changes) and ev["witnesses"] == witnesses
                and ev["controls"] == len(controls), f"{key}: inconsistent agreement receipt")
        if direct:
            require(ev["directEntries"] == [key] and ev["direct"] == len(eligible)
                    and all(calls[i]["plain"] for i in eligible), f"{key}: missing plain direct calls")
    source = row["file"]
    symbol = key.removeprefix(source + ":")
    module = PurePosixPath(a["before"]["module"])
    require(module.is_relative_to("/project") and ".." not in module.parts
            and module.stem == PurePosixPath(source).stem and module.suffix in (".js", ".mjs", ".cjs")
            and a["before"]["module"] == a["after"]["module"]
            and a["before"]["mapping"] == a["after"]["mapping"]
            and a["before"]["emitted"] != a["after"]["emitted"],
            f"{key}: wrong module, remapped or unchanged emit")
    for side, inverse in (("before", "after"), ("after", "before")):
        answers = [changes[i][1] if side == "after" and i in changes else calls[i]["outcome"] for i in ids]
        expected = digest(json.dumps(answers, ensure_ascii=False, separators=(",", ":")))
        endpoint = a[side]
        require(endpoint == b[inverse] and endpoint["symbol"] == symbol and endpoint["source"] == source
                and all(is_digest(endpoint[k]) for k in ("mapping", "emitted", "outcomes"))
                and (extra or endpoint["outcomes"] == expected) and endpoint["recordedOutcomes"] == expected,
                f"{key}: {side} observations disagree")
    return key, dict(mode=a["mode"], entries=entries, typed=typed, directEntries=exports, changed=changed, controls=[
        i for i in controls if calls[i]["key"] in entries], receipt=f["receipt"], inverse=r["receipt"])


def report(census, calls, paths):
    summary, rows = census["summary"], census["rows"]
    definitions = {r["key"]: r for r in rows}
    require(len(definitions) == len(rows) == summary["definitions"]
            and all(type(r["checked"]) is bool and type(r["candidate"]) is bool
                    and (r["checked"] or not r["candidate"]) for r in rows)
            and sum(r["candidate"] for r in rows) == summary["candidates"]
            and sum(not r["checked"] for r in rows) == summary["unchecked"],
            "duplicate keys or inconsistent native census")
    groups = defaultdict(list)
    for c in calls.values():
        groups[c["key"]].append(c)
    entries = {}
    for key, group in sorted(groups.items()):
        if key.startswith("lib:"):
            continue
        require(key.removeprefix("new:") in definitions, f"unresolved project entry {key}")
        entries[key] = dict(cases=len(group), stops=sum(c["stop"] for c in group),
                            completedInputs=len({c["input"] for c in group if not c["stop"]}),
                            plainInputs=len({c["input"] for c in group if c["plain"]}))

    observed = defaultdict(list)
    rejected = {}
    receipts = set()
    if paths:
        binary = Path(os.getenv("NOEMA_BIN_DIR", ROOT / ".lake/build/bin"))
        exe = binary / ("noema-ts.exe" if os.name == "nt" else "noema-ts")
        require(census["identity"]["rules"] == file_digest(exe), "census differs from current native executable")
        current = implementation()
        tools = current_tools(binary)
    for path in paths:
        lines = path.read_text(encoding="utf-8-sig").splitlines()
        require(lines, f"{path}: no completed observations")
        for n, line in enumerate(lines, 1):
            try:
                run = json.loads(line)
                require(run["implementation"] == current, "native implementation changed since observation")
                if "noControl" in run:
                    target, ids, changes = run["noControl"], run["ids"], run["changes"]
                    key = target["key"]
                    require(definitions[key]["candidate"] and definitions[key]["file"] == target["file"]
                            and is_digest(target["content"]) and definitions[key]["content"] == target["content"]
                            and all(target[k] == census["identity"][k] for k in ("compiler", "rules")),
                            "mismatched refused target")
                    available = [i for i, c in calls.items() if c["key"] == key and not c["stop"]]
                    require(ids == available and ids and sorted(ids) == sorted(changes)
                            and all(len(changes[i]) == 2 and changes[i][0] == calls[i]["outcome"]
                                    and changes[i][0] != changes[i][1] for i in ids),
                            "incomplete refusal or unused control")
                    rejected[key] = ids
                    continue
                key, evidence = observation(run, census["identity"], definitions, calls, tools)
                pair = {evidence["receipt"], evidence["inverse"]}
                require(receipts.isdisjoint(pair), f"{key}: reused native edit receipt")
                receipts.update(pair)
            except (KeyError, TypeError, ValueError) as exc:
                raise ValueError(f"{path}:{n}: {exc}") from exc
            observed[key].append(evidence)

    results = []
    for key, row in sorted(definitions.items()):
        runs = observed.get(key, [])
        if runs:
            if any(v["mode"] == "direct" for v in runs):
                status = "verifiedDirect"
            else:
                status = "verifiedReplay" if any(key in v["entries"] for v in runs) else "verifiedLinked"
        elif key in rejected:
            status = "noControl"
        elif not row["checked"]:
            status = "unchecked"
        elif not row["candidate"]:
            status = "structural"
        elif entries.get(key, {}).get("completedInputs", 0) < 2:
            status = "noEligibleOracle"
        else:
            status = "possibleUnverified"
        results.append({**row, "status": status, "observations": runs, "refusedWithoutControl": rejected.get(key, [])})
    missing = Counter(r["kind"] for r in results if r["status"] == "noEligibleOracle")
    counts = Counter(r["status"] for r in results)
    ts = [r for r in results if r["file"].lower().endswith(TS_SUFFIXES)]
    by_status = Counter(r["status"] for r in ts)
    verified = sum(by_status[s] for s in ("verifiedDirect", "verifiedLinked", "verifiedReplay"))
    # Replays without a direct export have no typed call attestation. A
    # linked edit may have one at the enclosing export, identified in its run.
    with_typed = sum(any(v["directEntries"] for v in r["observations"]) for r in ts)
    typescript = dict(definitions=len(ts), candidates=sum(r["candidate"] for r in ts),
                      verified=verified, verifiedWithTypedWitness=with_typed, unverified=len(ts) - verified,
                      summary={s: by_status[s] for s in STATUSES})
    return dict(identity=census.get("identity"), census=summary, cases=len(calls),
                libraryCases=sum(c["key"].startswith("lib:") for c in calls.values()),
                summary={s: counts[s] for s in STATUSES}, typescript=typescript, needObservationsByKind=missing,
                entries=entries, rows=results)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--census", type=Path, help="noema-ts project native-census JSON")
    source.add_argument("--db", type=Path, help="read the current census from this project store")
    parser.add_argument("--repo", help="project name for --db")
    parser.add_argument("--cases", type=Path, required=True, action="append", help="agreement inputs TSV (repeatable)")
    parser.add_argument("--node", type=Path, required=True, action="append", help="paired Node recordings TSV (repeatable)")
    parser.add_argument("--evidence", action="append", type=Path, default=[], help="harness JSONL (repeatable)")
    parser.add_argument("--out", type=Path, help="write JSON here instead of stdout")
    args = parser.parse_args()
    try:
        if args.db:
            require(args.repo, "--db requires --repo")
            binary = Path(os.getenv("NOEMA_BIN_DIR", ROOT / ".lake/build/bin"))
            exe = binary / ("noema-ts.exe" if os.name == "nt" else "noema-ts")
            raw = subprocess.check_output([exe, "project", "native-census", "--db", args.db, "--repo", args.repo],
                                          timeout=240)
        else:
            raw = args.census.read_bytes()
        require(len(args.cases) == len(args.node), "supply one recording per input file")
        calls = {}
        for cases, node in zip(args.cases, args.node):
            batch = read_recording(cases, node)
            require(not calls.keys() & batch.keys(), "repeated case IDs across recordings")
            calls.update(batch)
        result = report(json.loads(raw), calls, args.evidence)
        text = json.dumps(result, separators=(",", ":"), sort_keys=True)
        if args.out:
            args.out.write_text(text + "\n", encoding="utf8")
        else:
            print(text)
    except (OSError, subprocess.CalledProcessError, KeyError, TypeError, ValueError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
