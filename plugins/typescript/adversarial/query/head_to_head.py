"""Grade two sealed, independent submissions against a committed answer key."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from score import equal, load


def sealed(path, digest):
    raw = Path(path).read_bytes()
    if hashlib.sha256(raw).hexdigest() != digest.lower():
        raise ValueError("SHA-256 mismatch for " + str(path))
    return raw


def outcomes(raw, key):
    records = load(raw)
    if not isinstance(records, list) or len(records) != len(key):
        raise ValueError("expected one submission record per question")
    grades = {}
    for row in records:
        q = row["id"]
        status = row["status"]
        if q not in key or q in grades or not isinstance(row["evidence"], str) or not row["evidence"].strip():
            raise ValueError("unexpected ID, duplicate ID or missing evidence")
        if status == "answer":
            grades[q] = "correct" if equal(row["value"], key[q]) else "wrong"
        elif status in ("unknown", "refused") and row["value"] is None:
            grades[q] = status
        else:
            raise ValueError("invalid status or abstention value at " + q)
    return grades


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round", type=Path)
    parser.add_argument("--key-sha256", required=True, help="key commitment made before the trial")
    parser.add_argument("--submission", nargs=2, action="append", required=True, metavar=("PATH", "SHA256"))
    args = parser.parse_args()
    if len(args.submission) != 2:
        parser.error("supply two independent submissions and their seals")
    submissions = sorted((digest.lower(), sealed(path, digest)) for path, digest in args.submission)
    key = load(sealed(args.round / "key.json", args.key_sha256))
    questions = load((args.round / "questions.json").read_bytes())["questions"]
    if list(key) != [q["id"] for q in questions]:
        raise ValueError("question IDs differ from the frozen key")
    results = {}
    correct = []
    for label, (digest, raw) in zip(("A", "B"), submissions):
        grades = outcomes(raw, key)
        counts = Counter(grades.values())
        results[label] = {"sha256": digest, "counts": counts,
                          "score": counts["correct"] - 2 * counts["wrong"], "items": grades}
        correct.append({q for q in key if grades[q] == "correct"})
    print(json.dumps({"submissions": results, "bothCorrect": len(correct[0] & correct[1]),
                      "oneCorrect": sorted(correct[0] ^ correct[1]),
                      "neitherCorrect": sorted(key.keys() - correct[0] - correct[1])}, indent=2))


if __name__ == "__main__":
    main()
