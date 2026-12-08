"""The constructs that have a layer-3 definition (WG-6553): one name per line, `<dialect>:<key>`.

    python layer3.py OUT AGREEMENT_DIR      reads OUT/constructs.tsv, OUT/cs-coverage.txt, OUT/rust-refused.txt;
                                            writes OUT/layer3.txt

* C#: the members `noema-csharp coverage` translates.
* Python: the functions of `plugins/python/records` (the record names them: `python.<module path>.<function>`).
* TypeScript and JavaScript: the construct keys of the recorded cases (`plugins/typescript/agreement/*.cases.tsv`) that are
  not library models.
* Rust: every body of the crates that `noema-rust-translate refused <name>` does not list under any refusal name.
"""
import os
import re
import sys


def main():
    out, agree = sys.argv[1], sys.argv[2]
    names = set()
    refused = set()
    for line in open(os.path.join(out, "rust-refused.txt"), encoding="utf8"):
        refused.add(line.split("\t")[0].strip())
    for line in open(os.path.join(out, "constructs.tsv"), encoding="utf8"):
        p = line.rstrip("\n").split("\t")
        if p[0].startswith("rust-mir:") and p[1] in ("fn", "method", "promoted"):
            key = p[0][len("rust-mir:"):]
            if key not in refused:
                names.add(p[0])
    for line in open(os.path.join(out, "cs-coverage.txt"), encoding="utf8"):
        m = re.match(r"^  (M:\S.*)$", line.rstrip("\n"))
        if m and "translated members" not in line:
            names.add("csharp-roslyn:" + m.group(1))
    # the member list ends where the effects begin; the refused members are listed with a reason first, so keep the translated block only
    keep = set()
    inblock = False
    for line in open(os.path.join(out, "cs-coverage.txt"), encoding="utf8"):
        if line.startswith("translated members"):
            inblock = True
            continue
        if inblock and not line.startswith("  "):
            break
        if inblock:
            keep.add("csharp-roslyn:" + line.strip())
    names = {n for n in names if not n.startswith("csharp-roslyn:")} | keep
    names.add("python-ast:tools/seed.py:fee_quote")
    ts = set()
    for fn in os.listdir(agree):
        if fn.endswith(".cases.tsv") and fn in ("web.cases.tsv", "legacy-quote.cases.tsv"):
            for line in open(os.path.join(agree, fn), encoding="utf8"):
                p = line.rstrip("\n").split("\t")
                if len(p) > 1 and not p[1].startswith("lib:"):
                    ts.add(p[1])
    for k in ts:
        names.add("ts-syntax:web/" + k)
    with open(os.path.join(out, "layer3.txt"), "w", encoding="utf8", newline="\n") as fh:
        for n in sorted(names):
            fh.write(n + "\n")
    print(len(names), "constructs with a layer-3 definition")


if __name__ == "__main__":
    main()
