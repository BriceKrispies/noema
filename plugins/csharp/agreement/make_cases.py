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
    for b in ["", "abc"]:
        rows.append(["M:System.Text.StringBuilder.Clear", f"s:{hx(b)}"])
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
    nl = "s:" + hx("\r\n")
    for b, v in [("", "line"), ("a", ""), ("x\ny", "z")]:
        rows.append(["M:System.Text.StringBuilder.AppendLine(System.String)", f"s:{hx(b)}", f"s:{hx(v)}", nl])
    for b in ["", "abc"]:
        rows.append(["M:System.Text.StringBuilder.AppendLine", f"s:{hx(b)}", nl])
    for t in ["0", "1", "-1", "+7", " 12 ", "\t5\n", "9223372036854775807", "9223372036854775808", "-9223372036854775808",
              "-9223372036854775809", "", " ", "-", "+", "--5", "- 5", "5-", "1,000", "1.5", "0x10", "1e3", "1 2", "007", "-0",
              "99999999999999999999", "abc", "12abc"]:
        rows.append(["M:System.Int64.TryParse(System.String,System.Int64@)", f"s:{hx(t)}"])
    for arr in [[], ["a"], ["a", "b"], [""]]:
        rows.append(["P:System.Collections.Immutable.ImmutableArray`1.IsDefaultOrEmpty", strs(arr)])
    rows.append(["P:System.Collections.Immutable.ImmutableArray`1.IsDefaultOrEmpty", "d:"])
    for arr, i in [(["a", "b"], 0), (["a", "b"], 1), (["a"], 1), ([], 0), (["a"], -1)]:
        rows.append(["P:System.Collections.Immutable.ImmutableArray`1.Item(System.Int32)", strs(arr), f"i:{i}"])
    for t in ["", "a", " "]:
        rows.append(["M:System.String.IsNullOrEmpty(System.String)", f"s:{hx(t)}"])
    rows.append(["M:System.String.IsNullOrEmpty(System.String)", "n:"])
    ws = [0x9, 0xA, 0xB, 0xC, 0xD, 0x20, 0x85, 0xA0, 0x1680, 0x2000, 0x2005, 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
    near = [0x8, 0xE, 0x1F, 0x21, 0x84, 0x86, 0x9F, 0xA1, 0x167F, 0x1681, 0x180E, 0x1FFF, 0x200B, 0x2027, 0x202A, 0x202E,
            0x2030, 0x205E, 0x2060, 0x2FFF, 0x3001, 0xFEFF, 0xFFFF, 0x41, 0xE9]
    for cp in ws + near:
        c = chr(cp)
        for t in [c + "a" + c, c + c + "ab c" + c, c, "a" + c + "b"]:
            rows.append(["M:System.String.Trim", f"s:{hx(t)}"])
            rows.append(["M:System.String.TrimStart", f"s:{hx(t)}"])
    for t in ["", "   ", "abc", "  a b  ", " \t\r\n x \t\r\n", "\u00a0\u2003x\u3000"]:
        rows.append(["M:System.String.Trim", f"s:{hx(t)}"])
        rows.append(["M:System.String.TrimStart", f"s:{hx(t)}"])
    import struct
    fbits = lambda x: "f:%016x" % struct.unpack("<Q", struct.pack("<d", x))[0]
    vals = [k / 60.0 for k in range(601, 700)] + [0.0, -0.0, 1.0, -1.0, 0.1, 0.2, 0.3, 1.5, 100.0, 123456.789, 1e14, 99999999999999.9,
            999999999999999.0, 1e15, 1e16, 1.2345678901234567e15, 123456789012345678.0, 1e21, 1e100, 1.7976931348623157e308,
            2.2250738585072014e-308, 1e-3, 1e-4, 1e-5, 0.00012345, 0.000099999, 1.0000000000000002, 4503599627370496.0,
            9007199254740992.0, 9007199254740994.0, 5e-5, 2.5e-5, 123e-7, 0.5, 0.25, 1e22, 1.5e300, 3.141592653589793, 2.718281828459045]
    vals += [-v for v in vals[:60]]
    for _ in range(300):
        import random as _r
        bits = RNG.getrandbits(64)
        e = (bits >> 52) & 0x7FF
        if e == 0 or e == 0x7FF:
            continue
        vals.append(struct.unpack("<d", struct.pack("<Q", bits))[0])
    for _ in range(150):
        vals.append(RNG.uniform(-1, 1) * 10 ** RNG.randint(-8, 20))
    for v in vals:
        rows.append(["M:System.Double.ToString", fbits(v), f"s:{hx('.')}", f"s:{hx('-')}"])
    for x, y in [(600, 60), (7, 2), (-7, 2), (7, -2), (-7, -2), (0, 5), (1, 60), (59, 60), (60, 60), (2147483647, 1), (-2147483647, 2), (100, 3), (-100, 3)]:
        rows.append(["OP:Divide(System.Int32)", f"i:{x}", f"i:{y}"])
        rows.append(["OP:Divide(System.Int64)", f"l:{x}", f"l:{y}"])
    for x, y in [(9000000000, 7), (-9000000000, 7), (9223372036854775807, 10), (-9223372036854775807, 3)]:
        rows.append(["OP:Divide(System.Int64)", f"l:{x}", f"l:{y}"])
    for v in [1e17, 9.9999999999999e16, 99999999999999984.0, 1.5e17, 2e17, 123456789012345680.0, 1e18]:
        rows.append(["M:System.Double.ToString", fbits(v), f"s:{hx('.')}", f"s:{hx('-')}"])
    for n in [0, 1, -1, 601, 600, 9007199254740992, -9007199254740992, 2147483647, 123456789012]:
        rows.append(["OP:ImplicitNumeric(System.Int64,System.Double)", f"l:{n}"])
    for n in [0, 1, -1, 601, 2147483647, -2147483648]:
        rows.append(["OP:ImplicitNumeric(System.Int32,System.Double)", f"i:{n}"])
    rows.append(["M:System.Collections.Generic.List`1.#ctor"])
    zs = lambda a: "Z:" + (",".join(hx(x) for x in a) if a else "-")
    for l, v in [([], "a"), (["a"], "b"), (["a", "b"], ""), ([""], "x")]:
        rows.append(["OP:ListAppend", zs(l), f"s:{hx(v)}"])
    for sep, l in [(", ", ["a", "b", "c"]), (",", []), ("", ["x", "y"]), ("--", ["only"]), (", ", ["", ""])]:
        rows.append(["M:System.String.Join(System.String,System.Collections.Generic.IEnumerable{System.String})", f"s:{hx(sep)}", zs(l)])
    for l in [[], ["a"], ["a", "b"]]:
        rows.append(["M:System.Linq.Enumerable.ToList``1", zs(l)])
    for a in [0, 1, -1, 2147483647, -2147483648, 65536]:
        rows.append(["OP:ExplicitNarrowing(System.Int64,System.Int32)", f"l:{a}"])
    # the params form (netstandard2.0's only TrimStart): an empty array trims white space (NM-20)
    for t in ["", "   x ", "\t\n x", "aabx", "ab", "\u3000y", "\u00a0 z"]:
        for cs in [[], [0x20], [0x61, 0x62], [0x9, 0xA], [0x3000]]:
            rows.append(["M:System.String.TrimStart(System.Char[])", f"s:{hx(t)}", "a:" + ",".join(str(c) for c in cs)])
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
    "unordered": (
        "INSERT INTO tools (id, name, tool_class, location, retired, widget) VALUES (3, 'saw', 0, 'bay 3', 0, 'w3'), (1, 'laser', 3, 'bay 1', 0, 'w1'), (2, 'lathe', 1, 'bay 2', 1, 'w2');"),
    "widgets": (
        "INSERT INTO tools (id, name, tool_class, location, retired, widget) VALUES (1, 'laser', 2, 'bay 1', 0, 'laser-widget'), (2, 'lathe', 1, 'bay 2', 0, 'lathe-widget');"),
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


def tools_member():
    # the rows the database answers to `SELECT * FROM tools`: the same SQL run by sqlite on the same seed
    rows = []
    for seed in ("empty", "widgets", "unordered", "tools"):
        db = seeded(seed)
        recs = db.execute("SELECT id, name, tool_class, retired FROM tools").fetchall()
        host = ";".join(f"Id=i:{i}|Name=s:{hx(n)}|ToolClass=i:{c}|Retired=i:{r}" for i, n, c, r in recs)
        rows.append([f"D:{hx(SEEDS[seed])}", f"h:R:{host}"])
    write("Tools.cases.tsv", rows, "#target Quarry.Service Quarry.Service.Maintenance.SqliteMaintenanceStore Tools instance")


def render():
    col = lambda n, t, nb: f"{hx(n)}.{hx(t)}.{'1' if nb else '0'}"
    tables = {
        "none": [],
        "one": [("tools", [("id", "INTEGER", False), ("name", "TEXT", False), ("widget", "TEXT", True)])],
        "two": [("members", [("id", "INTEGER", False), ("handle", "TEXT", False), ("prefs_json", "TEXT", False)]),
                ("fee_ledger", [("amount_cents", "INTEGER", False), ("note", "TEXT", True), ("raw", "BLOB", True), ("ratio", "REAL", True)])],
        "empty-table": [("empty_one", [])],
        "snake": [("maintenance_logs", [("tool_id", "INTEGER", False), ("logged_at", "TEXT", False)])],
    }
    rows = []
    for _, ts in tables.items():
        tok = ";".join(f"{hx(n)}:" + ",".join(col(*c) for c in cs) for n, cs in ts)
        rows.append([f"T:{tok}", "h:F.newline=s:" + hx("\r\n")])
    write("Render.cases.tsv", rows, "#target Quarry.SchemaGen Quarry.SchemaGen.SchemaGenerator Render")


def split_top_level():
    texts = ["a,b", "a(b,c),d", "", ",", "a,,b", "((x,y),z),w", "a(,)b", "a)b,c", "x,(", "id INTEGER PRIMARY KEY, name TEXT NOT NULL",
             "a, b(1,2), c", "trailing,", ",leading", "(,),(,)", "single"]
    for _ in range(25):
        texts.append("".join(RNG.choice("ab(),_ ") for _ in range(RNG.randint(0, 24))))
    write("SplitTopLevel.cases.tsv", [[f"s:{hx(t)}"] for t in texts], "#target Quarry.SchemaGen Quarry.SchemaGen.SqlTableParser SplitTopLevel")


def laser_rule():
    # the answers in the order the rule asks: Tools; per class-3 tool ReservedMinutes, and (over 600 minutes) WriteLog
    scenarios = [
        ([], {}, {}),
        ([(1, "saw", 0, 0)], {}, {}),
        ([(1, "laser", 3, 0)], {1: 600}, {}),
        ([(1, "laser", 3, 0)], {1: 601}, {1: True}),
        ([(1, "laser", 3, 0)], {1: 1000}, {1: False}),
        ([(1, "laser", 3, 0), (2, "lathe", 1, 0), (3, "big laser", 3, 1)], {1: 700, 3: 6000}, {1: True, 3: True}),
        ([(4, "l", 3, 0)], {4: 61230}, {4: True}),
        ([(5, "it's", 3, 0)], {5: 659}, {5: True}),
        ([(6, "x", 3, 0)], {6: 9000000000}, {6: True}),
    ]
    rows = []
    for tools, mins, writes in scenarios:
        answers = ["R:" + ";".join(f"Id=i:{i}|Name=s:{hx(n)}|ToolClass=i:{c}|Retired=b:{r}" for i, n, c, r in tools)]
        for i, n, c, r in tools:
            if c == 3:
                answers.append(f"i:{mins[i]}")
                if mins[i] > 600:
                    answers.append("b:1" if writes[i] else "b:0")
        rows.append(["S:"] + ["h:" + a for a in answers] + ["h:F.culture.decimal=s:" + hx("."), "h:F.culture.negative=s:" + hx("-")])
    write("LaserHoursRule.Apply.cases.tsv", rows, "#target Quarry.Rules Quarry.Rules.LaserHoursRule Apply instance")


def retired_rule():
    # the store's answers, in the order the rule asks: Tools, then per retired tool OpenReservations and (if any open)
    # WriteLog; each scenario is the tools, the open counts and whether the log was written
    scenarios = [
        ([], {}, {}),
        ([(1, "laser", 3, 0)], {}, {}),
        ([(1, "laser", 3, 1)], {1: 0}, {}),
        ([(1, "laser", 3, 1)], {1: 4}, {1: True}),
        ([(1, "laser", 3, 1)], {1: 1}, {1: False}),
        ([(1, "laser", 3, 0), (2, "lathe", 1, 1), (3, "saw", 0, 1)], {2: 2, 3: 0}, {2: True}),
        ([(5, "a", 0, 1), (6, "b", 2, 1)], {5: 7, 6: 9}, {5: True, 6: True}),
        ([(7, "it's", 1, 1)], {7: 1}, {7: True}),
    ]
    rows = []
    for tools, opens, writes in scenarios:
        answers = ["R:" + ";".join(f"Id=i:{i}|Name=s:{hx(n)}|ToolClass=i:{c}|Retired=b:{r}" for i, n, c, r in tools)]
        for i, n, c, r in tools:
            if r:
                answers.append(f"i:{opens[i]}")
                if opens[i] != 0:
                    answers.append("b:1" if writes[i] else "b:0")
        rows.append(["S:"] + ["h:" + a for a in answers])
    write("RetiredToolRule.Apply.cases.tsv", rows, "#target Quarry.Rules Quarry.Rules.RetiredToolRule Apply instance")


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
tools_member()
render()
split_top_level()
retired_rule()
laser_rule()
