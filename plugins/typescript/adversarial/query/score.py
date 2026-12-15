"""Score a sealed answer file; print aggregate counts without disclosing answers."""
import argparse
import collections
import hashlib
import json
import math
from pathlib import Path


FAMILIES = {
    "valueExports": "public declarations",
    "binding": "symbol resolution",
    "typeAt": "checker types",
    "unionAt": "checker types",
    "directCalls": "call relationships",
    "callsTo": "call relationships",
    "exportValue": "observable values",
    "runCases": "observable values",
}


def load(raw):
    def object_pairs(items):
        value = {}
        for key, field in items:
            if key in value:
                raise ValueError("duplicate JSON object field")
            value[key] = field
        return value

    def invalid_number(_):
        raise ValueError("non-finite JSON number")

    return json.loads(raw, object_pairs_hook=object_pairs, parse_constant=invalid_number)


def equal(a, b):
    if type(a) in (int, float) and type(b) in (int, float):
        return a == b and all(not isinstance(n, float) or math.isfinite(n) for n in (a, b))
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(equal(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(equal(x, y) for x, y in zip(a, b))
    return a == b


def same_declaration_vocabulary(a, b):
    """Recognize a broad spelling of the same declaration kind for reporting only."""
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(same_declaration_vocabulary(x,y) for x,y in zip(a,b))
    if isinstance(a, dict) and isinstance(b, dict) and a.keys() == b.keys():
        if "kind" in a and all(isinstance(x, str) for x in (a["kind"], b["kind"])):
            # Never collapse type or value names. A full declaration identity
            # (including its original file and name) must otherwise match.
            if {"name","file"} <= b.keys():
                actual, expected = a["kind"].lower(), b["kind"].lower()
                if actual == expected.removesuffix("declaration"):
                    return all(same_declaration_vocabulary(a[k],b[k]) for k in a if k != "kind")
        return all(same_declaration_vocabulary(a[k],b[k]) for k in a)
    return equal(a, b)


def score(round_dir, submitted):
    questions = load((round_dir / "questions.json").read_bytes())
    key = load((round_dir / "key.json").read_bytes())
    correct = {r["id"]: r["answer"] for r in key}
    if len(correct) != len(key) or [q["id"] for q in questions] != [r["id"] for r in key]:
        raise ValueError("challenge IDs are inconsistent")
    supplied = load(submitted)
    if isinstance(supplied, dict):
        if supplied.get("round") != round_dir.name:
            raise ValueError("round envelope differs from the challenge")
        supplied = supplied.get("answers")
    if not isinstance(supplied, list):
        raise ValueError("expected an array of answer records")
    answers = collections.defaultdict(list)
    unexpected = 0
    for response in supplied:
        if isinstance(response, dict) and isinstance(response.get("id"), str) and response["id"] in correct:
            answers[response["id"]].append(response)
        else:
            unexpected += 1
    totals = dict(correct=0, incorrect=0, unknown=0, refused=0, missing=0, invalid=0)
    failures = collections.Counter()
    representation_only = 0
    for q in questions:
        rows = answers.get(q["id"], [])
        if not rows:
            outcome = "missing"
        elif len(rows) != 1 or "answer" not in rows[0] or rows[0].get("status") not in ("answered", "unknown", "refused"):
            outcome = "invalid"
        elif rows[0]["status"] in ("unknown", "refused"):
            outcome = rows[0]["status"] if rows[0]["answer"] is None else "invalid"
        else:
            outcome = "correct" if equal(rows[0]["answer"], correct[q["id"]]) else "incorrect"
            if outcome == "incorrect" and same_declaration_vocabulary(rows[0]["answer"], correct[q["id"]]):
                representation_only += 1
        totals[outcome] += 1
        if outcome != "correct":
            category = q.get("family") or FAMILIES.get(q["query"]["op"], "other")
            failures[category] += 1
    return {"questions": len(questions), **totals, "representationOnlyAmongIncorrect": representation_only,
            "unexpectedRecords": unexpected,
            "failureFamilies": dict(sorted(failures.items()))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round", type=Path)
    parser.add_argument("submission", type=Path)
    parser.add_argument("--sha256", help="check the coordinator's previously recorded submission digest")
    args = parser.parse_args()
    raw = args.submission.read_bytes()
    seal = hashlib.sha256(raw).hexdigest()
    if args.sha256 and seal != args.sha256.lower():
        raise SystemExit("submission digest differs from the seal")
    try:
        result = score(args.round, raw)
    except (ValueError, KeyError, TypeError):
        raise SystemExit("submission or fixture has an invalid JSON structure")
    print(json.dumps({"submissionSha256": seal, **result}, sort_keys=True))


if __name__ == "__main__":
    main()
