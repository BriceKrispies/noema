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
import sqlite3

ROOT = "plugins/csharp/agreement"
SCHEMA = "corpus/db/schema.sql"
RNG = random.Random(20261207)


def hx(s):
    return s.encode("utf-8").hex()


def strs(arr):
    # a string[] token: the hex of each item, separated by commas; `-` is the empty array
    return "A:" + (",".join(hx(a) for a in arr) if arr else "-")


def write(name, rows, header=None):
    with open(f"{ROOT}/{name}", "w", encoding="utf-8", newline="\n") as f:
        if header:
            f.write(header + "\n")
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
    for a in [0, 1, 4294967295, 65536]:
        rows.append(["OP:ImplicitWidening(System.UInt32,System.Int64)", f"u:{a}"])
    for arr in [[], ["a"], ["a", "b", "c"], [""]]:
        rows.append(["P:System.Array.Length", strs(arr)])
    rows.append(["F:System.Globalization.NumberStyles.None"])
    rows.append(["P:System.Globalization.CultureInfo.InvariantCulture"])
    for t in ["0", "1", "42", "4294967295", "4294967296", "99999999999", "", "-1", "+1", " 1", "1 ", "1a", "007",
              "00000000000000000000042", "1,0", "1.0", "0x10", "-0", "9999999999999999999999"]:
        rows.append(["M:System.UInt32.TryParse(System.String,System.Globalization.NumberStyles,System.IFormatProvider,System.UInt32@)",
                     f"s:{hx(t)}", "i:0", f"s:{hx('invariant')}"])
    for q, k in [("class=1&minutes=60", "class"), ("Class=3", "class"), ("Class=3", "CLASS"), ("a=1&a=2", "a"), ("a=&a=3", "a"),
                 ("a", "a"), ("?a=1", "a"), ("", "a"), ("a=1&&b=2", "b"), ("A=1&a=2", "a"), ("a=1", "b"), ("a=x=y", "a"),
                 ("a=1&b=2&a=3", "a"), ("minutes=", "minutes")]:
        rows.append(["P:Microsoft.AspNetCore.Http.IQueryCollection.Item(System.String)", f"q:{hx(q)}", f"s:{hx(k)}"])
    for arr in [[], [""], ["1"], ["1", "2"], ["", "2"], ["1", ""], ["", ""], ["a", "b", "c"]]:
        rows.append(["M:Microsoft.Extensions.Primitives.StringValues.ToString", strs(arr)])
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


def try_fee_inputs():
    # the query string of a request (ASCII, no escapes): the four fields, valid and invalid, in the orders and cases a
    # client sends; the out-of-domain strings (escapes, plus, whitespace, non-ASCII) are left to the model's refusal
    names = ["class", "minutes", "tier", "flags"]
    qs = ["class=1&minutes=60&tier=0&flags=0", "class=3&minutes=600&tier=2&flags=7", "flags=1&tier=1&minutes=15&class=0",
          "Class=2&MINUTES=30&Tier=1&fLaGs=4", "class=1&minutes=60&tier=0", "minutes=60&tier=0&flags=0", "",
          "class=&minutes=60&tier=0&flags=0", "class=1&minutes=-5&tier=0&flags=0", "class=1&minutes=60&tier=x&flags=0",
          "class=1&minutes=60&tier=0&flags=1.5", "class=4294967295&minutes=0&tier=0&flags=0",
          "class=4294967296&minutes=0&tier=0&flags=0", "class=1&minutes=60&tier=0&flags=0&extra=9",
          "class=1&class=2&minutes=60&tier=0&flags=0", "class=1&minutes=60&tier=0&flags=0&flags=1",
          "class=1&minutes=60&tier=0&flags=", "class=007&minutes=060&tier=00&flags=000", "class=1&minutes=6.5&tier=0&flags=0",
          "class=1&minutes=0x10&tier=0&flags=0", "?class=1&minutes=60&tier=0&flags=0", "class=1&&minutes=60&tier=0&flags=0",
          "class&minutes&tier&flags", "class=1&minutes=60&tier=0&flags=0&", "class=99999999999&minutes=60&tier=0&flags=0"]
    for i in range(1, 4):
        for drop in names:
            qs.append("&".join(f"{n}={RNG.randint(0, 9)}" for n in names if n != drop))
    for _ in range(30):
        qs.append("&".join(f"{n}={RNG.randint(0, 700)}" for n in names))
    write("TryFeeInputs.cases.tsv", [[f"q:{hx(q)}"] for q in qs],
          "#target Quarry.Service Quarry.Service.Http.QueryParsing TryFeeInputs")


def shape():
    arrs = [[], ["a"], ["a", "b"], ["a", "b", "c"], ["x", "y", "z", "w"], [""], ["", ""], ["first", "", "last"],
            ["q", "q"], ["one", "two", "three", "four", "five"], ["tool.class"], ["a..b", "c"]]
    write("Shape.cases.tsv", [[strs(a)] for a in arrs], "#target Quarry.Service Quarry.Service.Http.QueryParsing Shape")


# the seeds of the database members: a database built from corpus/db/schema.sql, then the script
SEEDS = {
    "empty": "",
    "tools": "INSERT INTO tools (id, name, tool_class, location) VALUES (1, 'laser', 2, 'bay 1'), (2, 'lathe', 1, 'bay 2'), (3, 'saw', 0, 'bay 3');",
    "booked": (
        "INSERT INTO tools (id, name, tool_class, location) VALUES (1, 'laser', 2, 'bay 1'), (2, 'lathe', 1, 'bay 2'), (3, 'saw', 0, 'bay 3');"
        "INSERT INTO members (id, handle, display, tier, joined_at) VALUES (1, 'ann', 'Ann', 1, '2026-01-01T00:00:00Z'), (2, 'bo', 'Bo', 0, '2026-01-02T00:00:00Z');"
        "INSERT INTO reservations (tool_id, member_id, starts_at, ends_at, minutes, flags, fee_cents, cancelled) VALUES "
        "(1, 1, '2026-02-01T09:00:00Z', '2026-02-01T10:00:00Z', 60, 0, 900, 0),"
        "(1, 2, '2026-02-01T10:00:00Z', '2026-02-01T10:30:00Z', 30, 0, 450, 0),"
        "(1, 1, '2026-02-02T09:00:00Z', '2026-02-02T09:45:00Z', 45, 0, 675, 1),"
        "(2, 1, '2026-02-03T09:00:00Z', '2026-02-03T10:30:00Z', 90, 0, 1200, 0);"),
    "logged": (
        "INSERT INTO tools (id, name, tool_class, location) VALUES (1, 'laser', 2, 'bay 1'), (2, 'lathe', 1, 'bay 2');"
        "INSERT INTO maintenance_logs (tool_id, rule, note, logged_at) VALUES "
        "(1, 'RuleA', 'old', '2020-01-01T00:00:00Z'), (1, 'RuleB', 'today', strftime('%Y-%m-%dT%H:%M:%SZ', 'now'));"),
}


def seeded(seed):
    db = sqlite3.connect(":memory:")
    db.executescript(open(SCHEMA, encoding="utf-8").read())
    db.executescript(SEEDS[seed])
    return db


def store_cases():
    # the answers of the database to the statements: the same SQL run by sqlite on the same seed
    header = "#target Quarry.Service Quarry.Service.Maintenance.SqliteMaintenanceStore {} instance"
    rows_min, rows_open = [], []
    for seed in ("empty", "tools", "booked"):
        for tool in (1, 2, 3, 99):
            db = seeded(seed)
            m = db.execute("SELECT COALESCE(SUM(minutes), 0) FROM reservations WHERE tool_id = @toolId AND cancelled = 0", {"toolId": tool}).fetchone()[0]
            n = db.execute("SELECT COUNT(*) FROM reservations WHERE tool_id = @toolId AND cancelled = 0", {"toolId": tool}).fetchone()[0]
            rows_min.append([f"D:{hx(SEEDS[seed])}", f"i:{tool}", f"h:i:{m}"])
            rows_open.append([f"D:{hx(SEEDS[seed])}", f"i:{tool}", f"h:i:{n}"])
    write("ReservedMinutes.cases.tsv", rows_min, header.format("ReservedMinutes"))
    write("OpenReservations.cases.tsv", rows_open, header.format("OpenReservations"))
    rows_log = []
    insert = ("INSERT INTO maintenance_logs (tool_id, rule, note, logged_at)\n"
              "SELECT @toolId, @rule, @note, strftime('%Y-%m-%dT%H:%M:%SZ', 'now')\n"
              "WHERE NOT EXISTS (\n"
              "    SELECT 1 FROM maintenance_logs\n"
              "    WHERE tool_id = @toolId AND rule = @rule AND substr(logged_at, 1, 10) = strftime('%Y-%m-%d', 'now'))")
    for seed in ("tools", "logged"):
        for tool, rule, note in [(1, "RuleA", "fault"), (1, "RuleB", "again"), (2, "RuleB", "it's new"), (2, "Quarry.Rules.LaserHoursRule", ""),
                                 (1, "RuleC", "line one")]:
            db = seeded(seed)
            cur = db.execute(insert, {"toolId": tool, "rule": rule, "note": note})
            rows_log.append([f"D:{hx(SEEDS[seed])}", f"i:{tool}", f"s:{hx(rule)}", f"s:{hx(note)}", f"h:i:{cur.rowcount}"])
    write("WriteLog.cases.tsv", rows_log, header.format("WriteLog"))


def audit_run():
    rows = []
    for count in (0, 1, 3, 12, 250):
        rows.append([f"P:{hx(SEEDS['empty'])}", f"i:{count}", "h:i:1"])
    write("AuditRunAsync.cases.tsv", rows, "#target Quarry.Service Quarry.Service.Maintenance.MaintenanceRunner AuditRunAsync")


clr_type()
to_pascal()
read_balanced()
maintenance_note()
sql_column_ctor()
sql_table_ctor()
models()
try_fee_inputs()
shape()
store_cases()
audit_run()
