#!/usr/bin/env python3
"""Validate every scenarios/*.json against the format in CONTRACT.md.

Usage: python tools/check_scenarios.py

Checks, per file: valid JSON object; required keys with the right types; category
in the allowed list; slug equals the file name without .json; the file name starts
with an area (rust, dotnet, web, data) or cross-<area>; every path in `files`
exists relative to the corpus root. Cross scenarios must name at least two
languages. Prints a summary per area and category; exits 1 on any problem.
"""

import json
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

    return {"area": area, "category": data.get("category")}


def main():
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
