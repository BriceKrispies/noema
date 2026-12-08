#!/usr/bin/env python3
"""The recorded inputs of the layer-3 agreement for Quarry.SchemaGen's ClrType (WG-6542).

    python -I plugins/csharp/agreement/make_cases.py

Writes ClrType.cases.tsv (LF line endings): one case per line, `id TAB sqlType(hex, UTF-8) TAB nullable(0|1)`.
The in-domain cases are the column types the function names (INTEGER, REAL, BLOB, and the default TEXT) and the ones
corpus/db/schema.sql uses; the out-of-domain cases are other type names, with both nullabilities. Deterministic.
"""
import re

SCHEMA = "corpus/db/schema.sql"
OUT = "plugins/csharp/agreement/ClrType.cases.tsv"
IN_DOMAIN = ["INTEGER", "REAL", "BLOB", "TEXT"]
OUT_OF_DOMAIN = ["", "integer", "NUMERIC", "TEXT ", "VARCHAR(20)", "BOOLEAN", "Integer"]


def schema_types():
    text = open(SCHEMA, encoding="utf-8").read()
    names = set(re.findall(r"^\s+\w+\s+(INTEGER|REAL|BLOB|TEXT)\b", text, re.M | re.I))
    return sorted({n.upper() for n in names})


def main():
    types = []
    for t in IN_DOMAIN + schema_types() + OUT_OF_DOMAIN:
        if t not in types:
            types.append(t)
    lines = []
    for t in types:
        for nullable in (0, 1):
            lines.append(f"{len(lines) + 1}\t{t.encode('utf-8').hex()}\t{nullable}\n")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.writelines(lines)
    print(f"wrote {OUT}: {len(lines)} cases")


if __name__ == "__main__":
    main()
