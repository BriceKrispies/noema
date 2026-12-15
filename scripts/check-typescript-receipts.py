"""WG-7073. Challenge coverage with fresh check-typescript-expressions.py quarry receipts."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import runpy
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--census", required=True, type=Path)
    parser.add_argument("--evidence", required=True, type=Path)
    args = parser.parse_args()
    coverage = runpy.run_path(str(Path(__file__).with_name("check-typescript-coverage.py")))
    agreement = coverage["PLUGIN"] / "agreement"
    calls = coverage["read_recording"](agreement / "web.cases.tsv", agreement / "web.node.tsv")
    census = json.loads(args.census.read_bytes())
    report = coverage["report"]
    positive = report(census, calls, [args.evidence])
    ts = positive["typescript"]
    rows = {row["key"]: row for row in positive["rows"]}
    flags, cents = "src/fees/flags.ts:toolClassName", "src/format.ts:Format.cents"
    linked, = [key for key, row in rows.items() if row["status"] == "verifiedLinked"]
    runs = [json.loads(line) for line in args.evidence.read_text(encoding="utf-8-sig").splitlines()]
    by_key = {run["forward"]["target"]["key"]: run for run in runs}
    if (ts["definitions"] != 153 or ts["verified"] != 3 or ts["verifiedWithTypedWitness"] != 3
            or len(runs) != 3 or set(by_key) != {flags, cents, linked}
            or any(rows[key]["status"] != "verifiedDirect" for key in (flags, cents))
            or not linked.startswith("closure:") or rows[linked]["file"] != "src/settings.ts"
            or rows[linked]["observations"][0]["entries"] != ["src/settings.ts:weekendDays"]):
        raise ValueError(("expected two direct edits and the linked weekend filter", ts))
    print("Accepted the three original observations across 153 TypeScript definitions.")

    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "modified.jsonl"

        def reject(label, reason, *records):
            path.write_text("".join(json.dumps(r) + "\n" for r in records), encoding="utf8")
            try:
                report(census, calls, [path])
            except ValueError as exc:
                if not str(exc).endswith(reason):
                    raise ValueError((label, "unexpected refusal", str(exc))) from exc
                print("Rejected", label)
                return
            raise ValueError(("accepted corrupted evidence", label))

        reused = deepcopy(by_key[flags])
        reused["forward"]["receipt"] = by_key[cents]["reverse"]["receipt"]
        reject("receipt reused across targets", "reused native edit receipt", by_key[cents], reused)

        # A different checked candidate in the same file used to inherit the
        # closure's linked witness. Even copying its base hash cannot change
        # the symbol actually observed in both execution directions.
        decoy = rows["src/settings.ts:DEFAULT_FLAGS"]
        if not decoy["candidate"]:
            raise ValueError("expected a same-file candidate for the relabel challenge")
        relabeled = deepcopy(by_key[linked])
        for side in ("forward", "reverse"):
            relabeled[side]["target"]["key"] = decoy["key"]
        reject("linked target relabeled", "wrong project, rules or edit candidate", relabeled)
        relabeled["forward"]["target"]["content"] = relabeled["reverse"]["intent"] = decoy["content"]
        reject("linked symbol substituted", "before observations disagree", relabeled)

        for key, label, keep in ((flags, "missing typed inputs", None),
                                 (cents, "no typed change", False),
                                 (linked, "no typed control at linked export", True)):
            altered = deepcopy(by_key[key])
            for side in ("forward", "reverse"):
                ev = altered[side]["evidence"]
                if keep is None:
                    del ev["typed"]
                else:
                    ev["typed"] = [i for i in ev["typed"] if (i in altered["changes"]) == keep]
            entry, = altered["forward"]["evidence"]["directEntries"]
            reject(label, "missing typed change and distinct typed control at " + entry, altered)

        altered = deepcopy(by_key[flags])
        altered["reverse"]["intent"] = by_key[cents]["reverse"]["intent"]
        reject("inverse from another edit", "inconsistent inverse or linked definitions", altered)
        altered = deepcopy(by_key[cents])
        for side in ("forward", "reverse"):
            altered[side]["evidence"]["directDriver"] = "0" * 64
        reject("stale driver on both sides", "inconsistent agreement receipt", altered)


if __name__ == "__main__":
    main()
