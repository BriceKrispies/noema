"""WG-7071. Challenge typed read inverses through the public project CLI."""
import hashlib
import json
from pathlib import Path
import runpy
import shutil
import tempfile


expressions = runpy.run_path(str(Path(__file__).with_name("check-typescript-expressions.py")))
invoke, files, config = (expressions[k] for k in ("invoke", "files", "ATTACK"))
save = expressions["shared"]["save"]
FILE = "src/select.ts"
SELECTOR = ("--file", FILE, "--symbol", "select")
KEY = FILE + ":select"


def read(db):
    return json.loads(invoke(db, "native-read", *SELECTOR))


def check_evidence(view, outcomes):
    ev = view["evidence"]
    changed = [i for i, (old, new) in outcomes.items() if old != new]
    if (ev["mode"] != "direct" or ev["directEntries"] != [KEY] or ev["direct"] != len(outcomes)
            or ev["changed"] != changed or ev["controls"] != len(outcomes) - len(changed)):
        raise ValueError(("wrong direct observations", ev))
    for index, side in enumerate(("before", "after")):
        values = [pair[index] for pair in outcomes.values()]
        expected = hashlib.sha256(json.dumps(values, separators=(",", ":")).encode()).hexdigest()
        if ev[side]["outcomes"] != expected:
            raise ValueError(("observations differ from independent golden", side, values))


def exercise(tmp, template, old, new, probes, refuse):
    # Only the oracle sees the marked source. Both endpoints must independently
    # compile and translate, including when their inverse should be refused.
    if template.count("@") != 1:
        raise ValueError("expected one reference site")
    src = tmp / "original"
    (src / "src").mkdir(parents=True)
    shutil.copyfile(config / "project/tsconfig.json", src / "tsconfig.json")
    (src / "src/other.ts").write_bytes(b"export function select(x: string): string { return x; }\n")
    ref = shutil.copytree(src, tmp / "reference")
    db, golden = tmp / "base.db", tmp / "golden.db"
    for root, store, token in ((src, db, old), (ref, golden, new)):
        code = "\ufeff" + template.replace("@", token) + "\n"
        (root / FILE).write_bytes(code.replace("\n", "\r\n").encode())
        invoke(store, "ingest", "--root", root)
    start, end = read(db), read(golden)
    if not start["checked"] or not end["checked"] or start["definition"] == end["definition"]:
        raise ValueError("expected distinct checked definitions")
    original = invoke(db, "native-export")
    cases = tmp / "cases.tsv"
    calls = "".join(f"p{i}\t{KEY}\t{args}\n" for i, (args, _, _) in enumerate(probes))
    cases.write_bytes(calls.encode())
    outcomes = {f"p{i}": [a, b] for i, (_, a, b) in enumerate(probes)}

    def checkout(label, rev, root):
        out = tmp / label
        invoke(db, "write", "--base", str(rev), "--out", out)
        if files(out) != files(root):
            raise ValueError(("checkout differs from reference", label))

    current = start
    for label, target, root in (("forward", end, ref), ("reverse", start, src)):
        changes = {i: pair for i, pair in outcomes.items() if pair[0] != pair[1]}
        if not changes or len(changes) == len(outcomes):
            raise ValueError("missing changed case or unchanged control")
        plan = save(tmp / "plan.json", dict(target=current["target"], definition=target["definition"],
                                            changes=changes))
        args = ("--plan", plan, "--cases", cases)
        if refuse:
            invoke(db, "native-preview", *args, refusal="writer.typescript.lower.unsupported")
            if read(db) != start or invoke(db, "native-export") != original:
                raise ValueError("refusal changed the project")
            checkout("refused", start["target"]["base"], src)
            invoke(db, "verify")
            return
        preview = json.loads(invoke(db, "native-preview", *args))
        if read(db) != current or preview["definition"] != target["definition"] or len(preview["edits"]) != 1:
            raise ValueError(("preview changed the store or selected the wrong definition", label))
        check_evidence(preview, outcomes)
        receipt = save(tmp / "preview.json", preview)
        result = json.loads(invoke(db, "native-apply", *args, "--receipt", receipt))
        after = read(db)
        if (result["rev"] == current["target"]["base"] or after["target"]["base"] != result["rev"]
                or after["definition"] != target["definition"]):
            raise ValueError(("wrong published revision or definition", label))
        checkout(label, result["rev"], root)
        expected = original if label == "reverse" else invoke(golden, "native-export")
        if invoke(db, "native-export") != expected:
            raise ValueError(("native runtime differs from reference", label))
        invoke(db, "verify")
        current = after
        outcomes = {i: pair[::-1] for i, pair in outcomes.items()}


def check(name, *args, refuse=False):
    print("typed reads", name, flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        exercise(Path(tmp), *args, refuse)


def main():
    a, b, aa, ab = "str:0041", "str:0042", "str:00410041", "str:00410042"
    yes, no = "bool:1", "bool:0"
    pair = "interface Pair { left: string; backup: string; }\n"
    field = "export function select(p: Pair): string {\n  return p./* 🧭 keep p.left */ @;\n}"
    take = "function take(x: string, y: string): string { return x + y; }\n"
    different = "rec:{006c006500660074=" + a + ",006200610063006b00750070=" + b + "}"
    equal = "rec:{006c006500660074=" + a + ",006200610063006b00750070=" + a + "}"
    records = [(different, a, b), (equal, a, a)]
    check("record member", pair + field, "left", "backup", records)
    check("second argument", take + "export function select(x: string, backup: string): string {\n"
          "  return take(x, /* 🧭 keep x */ @);\n}", "x", "backup",
          [(f"{a}\t{b}", aa, ab), (f"{a}\t{a}", aa, aa)])

    # A getter signature looks like a data property at the use site. The
    # ordinary record probes alone cannot establish that the read is safe.
    check("getter", "interface Pair { left: string; get backup(): string; }\n" + field,
          "left", "backup", records, refuse=True)
    check("computed receiver", pair + "export function select(p: Pair, q: Pair, flag: boolean): string {"
          " return (flag ? p : q).@; }", "left", "backup",
          [(f"{different}\t{equal}\t{yes}", a, b), (f"{different}\t{equal}\t{no}", a, a)], refuse=True)
    check("changed receiver", pair + "export function select(p: Pair, q: Pair): string { return @.backup; }",
          "p", "q", [(f"{different}\t{equal}", b, a), (f"{equal}\t{equal}", a, a)], refuse=True)
    check("mixed parameter types", 'function isA(x: string | number): boolean { return x === "A"; }\n'
          "export function select(x: string, n: number): boolean { return isA(@); }", "x", "n",
          [(f"{a}\tnum:0000000000000000", yes, no), (f"{b}\tnum:0000000000000000", no, no)], refuse=True)
    check("callee", "function first(x: string, y: string): string { return x; }\n"
          "function second(x: string, y: string): string { return y; }\n"
          "export function select(x: string, y: string): string { return @(x, y); }", "first", "second",
          [(f"{a}\t{b}", a, b), (f"{a}\t{a}", a, a)], refuse=True)
    check("guard argument", "function enabled(x: boolean): boolean { return x; }\n"
          'export function select(x: boolean, y: boolean): string { return enabled(@) ? "A" : "B"; }',
          "x", "y", [(f"{yes}\t{no}", a, b), (f"{yes}\t{yes}", a, a)], refuse=True)
    check("assignment target", 'export function select(x: string, y: string): string { @ = "A"; return x; }',
          "x", "y", [(f"{b}\t{a}", a, b), (f"{a}\t{b}", a, a)], refuse=True)
    # Alpha-rename the local only in the oracle to request the hidden outer
    # binding. Replacing x by the spelling backup would capture the local.
    check("shadowed argument", take + "export function select(x: string, backup: string, use: boolean): string {"
          " if (use) { @ } return x; }", 'const backup = "A"; return take(backup, x);',
          'const local = "A"; return take(local, backup);',
          [(f"{a}\t{b}\t{yes}", aa, ab), (f"{a}\t{b}\t{no}", a, a)], refuse=True)


if __name__ == "__main__":
    main()
