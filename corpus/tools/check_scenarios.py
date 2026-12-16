#!/usr/bin/env python3
"""Validate every scenarios/*.json against the format in CONTRACT.md, and run their oracles.

Usage:
  python tools/check_scenarios.py                       validate every scenario
  python tools/check_scenarios.py --emit-oracle OUT.dl  write one Datalog program of every oracle query
  python tools/check_scenarios.py --check-oracle RESULT PROGRAM   check noema-query's answers to PROGRAM
  python tools/check_scenarios.py --freeze-oracle RESULT PROGRAM  write the answers into the scenarios (authoring)
  python tools/check_scenarios.py --checklist TABLE               print the capability checklist

Checks, per file: valid JSON object; required keys with the right types; category
in the allowed list; slug equals the file name without .json; the file name starts
with an area (rust, dotnet, web, data) or cross-<area>; every path in `files`
exists relative to the corpus root. Cross scenarios must name at least two
languages. A dotnet scenario has an `oracle` that covers each of its `expected`
facts (fact 0 is the whyHard of one without `expected`). Prints a summary per area
and category; exits 1 on any problem. The oracle format is in CONTRACT.md.
"""

import json
import re
import sys
from collections import Counter
from pathlib import Path

CORPUS = Path(__file__).resolve().parent.parent
SCENARIOS = CORPUS / "scenarios"

CATEGORIES = {
    "codegen", "runtime-resolution", "ffi", "embedding", "macro", "reflection", "dynamic-eval",
    "bytes", "config-driven", "build", "bad-practice", "concurrency", "numeric", "third-party",
    "cross-language",
}
AREAS = {"rust", "dotnet", "web", "data"}
REQUIRED = {
    "slug": str,
    "title": str,
    "languages": list,
    "files": list,
    "category": str,
    "runtimeOnly": bool,
    "intentionalBadPractice": bool,
    "whyHard": str,
}
# Checks the parity gate runs itself; an oracle entry may point a fact at one of them.
GATE_CHECKS = {"impact", "load-health", "export", "agreement"}
ENTRY_KINDS = ("query", "gap", "outside", "check")
TASK = re.compile(r"^NM-[0-9]+$")


def check_oracle(name: str, data: dict, problems: list):
    oracle = data.get("oracle")
    expected = data.get("expected")
    nfacts = len(expected) if isinstance(expected, list) else 1
    if oracle is None:
        if name.startswith("dotnet-"):
            problems.append(f"{name}: a dotnet scenario needs an oracle")
        return
    if not isinstance(oracle, list) or not oracle:
        problems.append(f"{name}: oracle must be a non-empty list")
        return
    covered = set()
    for i, e in enumerate(oracle):
        where = f"{name}: oracle[{i}]"
        if not isinstance(e, dict) or not isinstance(e.get("fact"), int):
            problems.append(f"{where}: needs an integer fact")
            continue
        if not 0 <= e["fact"] < nfacts:
            problems.append(f"{where}: fact {e['fact']} is out of range")
        kinds = [k for k in ENTRY_KINDS if k in e]
        if len(kinds) != 1:
            problems.append(f"{where}: needs exactly one of {', '.join(ENTRY_KINDS)}")
            continue
        kind = kinds[0]
        covered.add(e["fact"])
        if kind == "query":
            if not isinstance(e["query"], str) or not re.search(r"(^|\n)o\(", e["query"]):
                problems.append(f"{where}: query must define o(...)")
            rows = e.get("rows")
            if not isinstance(rows, list) or not all(isinstance(r, list) for r in rows):
                problems.append(f"{where}: rows must be a list of rows")
            elif not rows and e.get("absent") is not True:
                problems.append(f"{where}: no rows; mark the entry absent if nothing is the expectation")
            src = e.get("source")
            if src is not None and not (isinstance(src, list) and len(src) == 3 and all(isinstance(x, int) for x in src)):
                problems.append(f"{where}: source must name three columns (file, start, end)")
        elif kind == "gap":
            if not isinstance(e["gap"], str) or not TASK.match(e["gap"]) or not e.get("why"):
                problems.append(f"{where}: a gap names its task (NM-n) and why")
        elif kind == "check":
            if e["check"] not in GATE_CHECKS or not e.get("why"):
                problems.append(f"{where}: check must be one of {', '.join(sorted(GATE_CHECKS))}, with why")
        elif not isinstance(e["outside"], str) or not e["outside"].strip():
            problems.append(f"{where}: outside needs the reason")
    missing = sorted(set(range(nfacts)) - covered)
    if missing:
        problems.append(f"{name}: oracle covers no entry for fact(s) {missing}")


def check_one(path: Path, problems: list):
    name = path.name
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        problems.append(f"{name}: not readable JSON ({exc})")
        return None
    if not isinstance(data, dict):
        problems.append(f"{name}: top level is not an object")
        return None

    for key, kind in REQUIRED.items():
        if key not in data:
            problems.append(f"{name}: missing key '{key}'")
        elif not isinstance(data[key], kind) or (kind is bool and not isinstance(data[key], bool)):
            problems.append(f"{name}: '{key}' must be {kind.__name__}")

    stem = path.stem
    if data.get("slug") != stem:
        problems.append(f"{name}: slug '{data.get('slug')}' does not equal the file name '{stem}'")

    cross = stem.startswith("cross-")
    rest = stem[len("cross-"):] if cross else stem
    area = rest.split("-", 1)[0]
    if area not in AREAS:
        problems.append(f"{name}: file name must start with an area ({', '.join(sorted(AREAS))}) or cross-<area>")

    if data.get("category") not in CATEGORIES:
        problems.append(f"{name}: category '{data.get('category')}' is not allowed")

    languages = data.get("languages") if isinstance(data.get("languages"), list) else []
    if not languages or not all(isinstance(x, str) and x for x in languages):
        problems.append(f"{name}: languages must be a non-empty list of strings")
    if cross and len(set(languages)) < 2:
        problems.append(f"{name}: a cross-language scenario must name at least two languages")

    files = data.get("files") if isinstance(data.get("files"), list) else []
    if not files:
        problems.append(f"{name}: files must not be empty")
    for f in files:
        if not isinstance(f, str) or not (CORPUS / f).is_file():
            problems.append(f"{name}: listed file does not exist: {f}")

    if isinstance(data.get("whyHard"), str) and not data["whyHard"].strip():
        problems.append(f"{name}: whyHard is empty")

    if "expected" in data and not (isinstance(data["expected"], list) and all(isinstance(x, str) for x in data["expected"])):
        problems.append(f"{name}: expected must be a list of strings")
    check_oracle(stem, data, problems)

    return {"area": area, "category": data.get("category")}


# --- oracles -------------------------------------------------------------------------------------------------------

def load_all():
    return [(p, json.loads(p.read_text(encoding="utf-8"))) for p in sorted(SCENARIOS.glob("*.json"))]


def queries(scenarios):
    """Every query entry, with the predicate name its `o` is renamed to."""
    out = []
    for path, data in scenarios:
        for i, e in enumerate(data.get("oracle") or []):
            if isinstance(e, dict) and "query" in e:
                out.append((path, data, i, e, f"oracle_{len(out)}"))
    return out


def head_arity(q: str) -> int:
    m = re.search(r"(?:^|\n)o\(", q)
    depth, n, j = 0, 1, m.end()
    while True:
        c = q[j]
        if c == '"':
            j = q.index('"', j + 1)
        elif c == "(":
            depth += 1
        elif c == ")":
            if depth == 0:
                return n
            depth -= 1
        elif c == "," and depth == 0:
            n += 1
        j += 1


def renamed(q: str, pred: str) -> str:
    # `o` and its helpers `o_*` become the entry's own names; strings are left alone.
    parts = re.split(r'("(?:[^"\\]|\\.)*")', q)
    for k in range(0, len(parts), 2):
        parts[k] = re.sub(r"(?<![A-Za-z0-9_])o(_[A-Za-z0-9_]+)?\(", lambda m: f"{pred}{m.group(1) or ''}(", parts[k])
    return "".join(parts)


def emit(out: Path):
    lines = []
    for path, data, i, e, pred in queries(load_all()):
        lines.append(f"% {path.stem} oracle[{i}] fact {e['fact']}")
        lines.append(renamed(e["query"].strip(), pred))
        n = head_arity(e["query"])
        lines.append(f"? {pred}({', '.join(f'V{k}' for k in range(n))}).")
    out.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    return 0


def parse_answers(path: Path, program: Path) -> dict:
    # noema-query names each answer by the line of its query; map the line back to the predicate.
    by_line = {}
    for n, line in enumerate(program.read_text(encoding="utf-8").splitlines(), 1):
        m = re.match(r"\? (oracle_[0-9]+)\(", line)
        if m:
            by_line[n] = m.group(1)
    answers, cur = {}, None
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.match(r"### line ([0-9]+): ", line)
        if m:
            cur = by_line.get(int(m.group(1)))
            answers[cur] = []
        elif cur is not None and not re.match(r"\([0-9]+ rows?\)$", line):
            answers[cur].append(line.split("\t"))
    return answers


def source_text(f: str, a: str, b: str) -> str:
    try:
        raw = (CORPUS / f).read_bytes()[int(a):int(b)]
    except (OSError, ValueError):
        return f"{f}@{a}-{b}"
    return " ".join(raw.decode("utf-8", "replace").split())


def shown(rows, src):
    if not src:
        return rows
    fi, ai, bi = src
    out = []
    for r in rows:
        keep = [c for k, c in enumerate(r) if k not in (ai, bi)]
        keep[fi if fi < min(ai, bi) else fi - sum(1 for x in (ai, bi) if x < fi)] = source_text(r[fi], r[ai], r[bi])
        out.append(keep)
    return sorted(out)


def compare(result: Path, program: Path, freeze: bool):
    scenarios = load_all()
    answers = parse_answers(result, program)
    drift, changed = [], set()
    for path, data, i, e, pred in queries(scenarios):
        if pred not in answers:
            drift.append(f"{path.stem} oracle[{i}]: no answer (was the program emitted from these scenarios?)")
            continue
        got = shown(answers[pred], e.get("source"))
        if freeze:
            if got != e.get("rows"):
                e["rows"] = got
                changed.add(path)
        elif got != e.get("rows"):
            want = e.get("rows") or []
            gone = [r for r in want if r not in got]
            new = [r for r in got if r not in want]
            msg = f"{path.stem} oracle[{i}] (fact {e['fact']}): {len(gone)} row(s) gone, {len(new)} new"
            for r in gone[:5]:
                msg += "\n    - " + "\t".join(r)
            for r in new[:5]:
                msg += "\n    + " + "\t".join(r)
            drift.append(msg)
    if freeze:
        for path, data in scenarios:
            if path in changed:
                raw = path.read_bytes()
                text = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
                if b"\r\n" in raw:
                    text = text.replace("\n", "\r\n")
                path.write_bytes(text.encode("utf-8"))
        print(f"froze {len(changed)} scenario file(s)")
        return 0
    n = len(queries(scenarios))
    if drift:
        print(f"oracle drift in {len(drift)} of {n} queries:")
        for d in drift:
            print("  " + d)
        return 1
    print(f"oracle: {n} queries over {sum(1 for _, d in scenarios if d.get('oracle'))} scenarios agree")
    return 0


def checklist(table: Path):
    """The capability checklist: implemented, partial with its named gaps, or missing."""
    caps = json.loads(table.read_text(encoding="utf-8"))
    scen = {p.stem: d for p, d in load_all()}
    rules = CORPUS.parent / "rules"
    problems, lines = [], []
    mapped = {s for c in caps for s in c.get("scenarios", [])}
    for stem, d in scen.items():
        if stem.startswith("dotnet-") and stem not in mapped:
            problems.append(f"scenario {stem} belongs to no capability")
    for c in caps:
        gaps = set(c.get("gaps", []))
        evidence = 1 if c.get("self") else 0
        for fx in c.get("fixtures", []):
            if (rules / fx).is_file():
                evidence += 1
            else:
                problems.append(f"capability {c['n']}: fixture {fx} does not exist")
        for s in c.get("scenarios", []):
            d = scen.get(s)
            if d is None:
                problems.append(f"capability {c['n']}: scenario {s} does not exist")
                continue
            for e in d.get("oracle") or []:
                if "query" in e or "check" in e:
                    evidence += 1
                if "gap" in e:
                    gaps.add(e["gap"])
        status = "missing" if not evidence else ("partial" if gaps else "implemented")
        tail = f" (gaps: {', '.join(sorted(gaps, key=lambda g: int(g[3:])))})" if gaps and evidence else ""
        lines.append(f"  {c['n']:>2}  {status:<11}  {c['name']}{tail}")
        if status == "missing":
            problems.append(f"capability {c['n']} has no fixture and no scenario oracle")
    print("C# capability checklist:")
    print("\n".join(lines))
    for p in problems:
        print("  problem: " + p)
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if args[:1] == ["--emit-oracle"] and len(args) == 2:
        return emit(Path(args[1]))
    if args[:1] in (["--check-oracle"], ["--freeze-oracle"]) and len(args) == 3:
        return compare(Path(args[1]), Path(args[2]), args[0] == "--freeze-oracle")
    if args[:1] == ["--checklist"] and len(args) == 2:
        return checklist(Path(args[1]))
    if args:
        print(__doc__)
        return 2
    paths = sorted(SCENARIOS.glob("*.json"))
    if not paths:
        print("no scenario files found")
        return 1
    problems = []
    summary = Counter()
    per_category = Counter()
    for path in paths:
        info = check_one(path, problems)
        if info:
            summary[info["area"]] += 1
            per_category[(info["area"], info["category"])] += 1

    print(f"{len(paths)} scenario files")
    for area in sorted(summary):
        print(f"  {area}: {summary[area]}")
        for (a, cat), n in sorted(per_category.items()):
            if a == area:
                print(f"      {cat}: {n}")
    if problems:
        print(f"\n{len(problems)} problem(s):")
        for p in problems:
            print(f"  {p}")
        return 1
    print("all scenarios valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
