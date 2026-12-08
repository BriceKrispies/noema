#!/usr/bin/env python3
"""The recorded inputs of the layer-3 agreement (WG-6542), written with LF line endings.

    python -I plugins/csharp/agreement/make_cases.py

One file per function, named for it (`<Fn>.cases.tsv`), and `models.cases.tsv` for the library models. Each line:
`id TAB arg TAB arg ...` (argument tokens as in exporter Program.cs, `Arg`). Mostly in-domain: ASCII text, the
contract's column types, and the call sites of corpus/dotnet; the out-of-domain cases are named in the comments.
Deterministic: random draws use a fixed seed.
"""
import random
import re

ROOT = "plugins/csharp/agreement"
SCHEMA = "corpus/db/schema.sql"
RNG = random.Random(20261207)


def hx(s):
    return s.encode("utf-8").hex()


def write(name, rows):
    with open(f"{ROOT}/{name}", "w", encoding="utf-8", newline="\n") as f:
        for i, row in enumerate(rows, 1):
            f.write("\t".join([str(i)] + row) + "\n")
    print(f"wrote {name}: {len(rows)} cases")


def clr_type():
    text = open(SCHEMA, encoding="utf-8").read()
    schema = sorted({n.upper() for n in re.findall(r"^\s+\w+\s+(INTEGER|REAL|BLOB|TEXT)\b", text, re.M | re.I)})
    types = []
    for t in ["INTEGER", "REAL", "BLOB", "TEXT"] + schema + ["", "integer", "NUMERIC", "TEXT ", "VARCHAR(20)", "BOOLEAN"]:
        if t not in types:
            types.append(t)
    rows = []
    for t in types:
        for n in (False, True):
            rows.append([f"s:{hx(t)}", "b:1" if n else "b:0"])
    write("ClrType.cases.tsv", rows)


def to_pascal():
    names = ["name", "a_b_c", "x", "snake_case_name", "a__b", "_leading", "trailing_", "", "tool_id", "rule_name",
             "fee_ledger", "id", "maintenance_logs", "__", "a_", "_", "audit_events", "Mixed_Case", "col2_x"]
    alpha = "abcdefghijklmnopqrstuvwxyz_"
    for _ in range(60):
        n = RNG.randint(0, 14)
        names.append("".join(RNG.choice(alpha) for _ in range(n)))
    write("ToPascal.cases.tsv", [[f"s:{hx(n)}"] for n in names])


def read_balanced():
    alpha = "ab (),_ "
    rows = []
    fixed = ["CREATE TABLE t (a INTEGER, b (c))", "x (y)", "(", "()", "))(", "", "abc", "(a(b)c)d)"]
    for t in fixed:
        for start in sorted({0, 1, len(t) // 2, len(t)}):
            rows.append([f"s:{hx(t)}", f"i:{start}"])
    for _ in range(70):
        t = "".join(RNG.choice(alpha) for _ in range(RNG.randint(0, 30)))
        start = RNG.randint(0, len(t))
        rows.append([f"s:{hx(t)}", f"i:{start}"])
    write("ReadBalanced.cases.tsv", rows)


def models():
    rows = []
    for s in ["", "a", "name", "a_b", "CREATE(x)"]:
        rows.append(["P:System.String.Length", f"s:{hx(s)}"])
    for s, i in [("abc", 0), ("abc", 2), ("abc", 3), ("", 0), ("name", 3), ("a(b)", 1)]:
        rows.append(["P:System.String.Chars(System.Int32)", f"s:{hx(s)}", f"i:{i}"])
    for s, st, ln in [("abcdef", 0, 6), ("abcdef", 2, 3), ("abcdef", 6, 0), ("abc", 1, 5), ("abc", 4, 0), ("abc", 0, -1)]:
        rows.append(["M:System.String.Substring(System.Int32,System.Int32)", f"s:{hx(s)}", f"i:{st}", f"i:{ln}"])
    for s, seps, opt in [("a_b__c", "95", 1), ("a_b__c", "95", 0), ("_", "95", 1), ("_", "95", 0), ("", "95", 1),
                         ("", "95", 0), ("a,b;c", "44,59", 0), ("a,b;c", "44,59", 1), ("abc", "", 1)]:
        rows.append(["M:System.String.Split(System.Char[],System.StringSplitOptions)", f"s:{hx(s)}", f"a:{seps}", f"i:{opt}"])
    for c in [97, 122, 65, 90, 95, 48, 40]:
        rows.append(["M:System.Char.ToUpperInvariant(System.Char)", f"c:{c}"])
    rows.append(["M:System.Text.StringBuilder.#ctor"])
    for s, c in [("", 97), ("ab", 95), ("x", 65)]:
        rows.append(["M:System.Text.StringBuilder.Append(System.Char)", f"s:{hx(s)}", f"c:{c}"])
    for s, v in [("", "abc"), ("ab", ""), ("x", "yz")]:
        rows.append(["M:System.Text.StringBuilder.Append(System.String)", f"s:{hx(s)}", f"s:{hx(v)}"])
    for s, v, st, ln in [("", "abcd", 1, 2), ("x", "abcd", 0, 4), ("x", "abcd", 4, 0), ("", "abc", 3, 1)]:
        rows.append(["M:System.Text.StringBuilder.Append(System.String,System.Int32,System.Int32)", f"s:{hx(s)}", f"s:{hx(v)}", f"i:{st}", f"i:{ln}"])
    rows.append(["M:System.Text.StringBuilder.ToString", f"s:{hx('abc')}"])
    for msg in ["unbalanced parentheses in CREATE TABLE", ""]:
        rows.append(["M:System.FormatException.#ctor(System.String)", f"s:{hx(msg)}"])
    rows.append(["F:System.StringSplitOptions.None"])
    rows.append(["F:System.StringSplitOptions.RemoveEmptyEntries"])
    for b in [True, False]:
        rows.append(["OP:LogicalNot(System.Boolean)", f"b:{'1' if b else '0'}"])
    for a in [7, 0, -1, 2147483647, -2147483648, 65536]:
        rows.append(["OP:ImplicitWidening(System.Int32,System.Int64)", f"i:{a}"])
    for a in [5, 0, -2, 2147483647, -100]:
        rows.append(["OP:UnaryNegation(System.Int32)", f"i:{a}"])
    for a, b in [(5, 3), (3, 5), (0, 0), (-2, 7), (100, -100)]:
        rows.append(["OP:Subtract(System.Int32,System.Int32)", f"i:{a}", f"i:{b}"])
        rows.append(["OP:LessThan(System.Int32,System.Int32)", f"i:{a}", f"i:{b}"])
    write("models.cases.tsv", rows)


def maintenance_note():
    texts = ["", "a", "Tool 3 fault", "text with spaces", "x]y[z"]
    files = ["", "C:/dev/quarry/Program.cs", "Quarry.Service/Maintenance/MaintenanceRunner.cs", "a.cs"]
    rows = []
    for i, t in enumerate(texts):
        for f in files:
            rows.append([f"s:{hx(t)}", f"s:{hx(f)}", f"i:{RNG.randint(0, 900)}"])
    write("At.cases.tsv", rows)


def sql_column_ctor():
    rows = []
    for name, typ in [("id", "INTEGER"), ("name", "TEXT"), ("fee_rate", "REAL"), ("", ""), ("blob_x", "BLOB")]:
        for nullable in (False, True):
            rows.append([f"s:{hx(name)}", f"s:{hx(typ)}", "b:1" if nullable else "b:0"])
    write("SqlColumn.ctor.cases.tsv", rows)


def sql_table_ctor():
    # the columns: a list of SqlColumn items (L: tokens, see exporter Program.cs SqlColumnList)
    cols = [("id", "INTEGER", False), ("name", "TEXT", True), ("tool_class", "INTEGER", False), ("note", "TEXT", True)]
    item = lambda c: f"{hx(c[0])}.{hx(c[1])}.{'1' if c[2] else '0'}"
    rows = []
    for name in ["tools", "members", "", "audit_events"]:
        for k in [0, 1, 2, 4]:
            rows.append([f"s:{hx(name)}", "L:" + ";".join(item(c) for c in cols[:k])])
    write("SqlTable.ctor.cases.tsv", rows)


clr_type()
to_pascal()
read_balanced()
maintenance_note()
sql_column_ctor()
sql_table_ctor()
models()
