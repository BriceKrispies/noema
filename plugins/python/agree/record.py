"""Records the pinned interpreter's answers for the agreement run (WG-6551).

Run by the pinned CPython 3.10.6 as `python -I record.py CORPUS OUT`, under the sandbox.  It imports the corpus's own
`tools/seed.py` (the real module, not a copy), checks the stated signature of `fee_quote` against the function CPython
holds, and writes one line per input to OUT:

    <function> TAB <args, comma separated> TAB <result type> TAB <result>

The inputs are fixed by the lists below (no clock, no randomness): the four rows of the fee table in corpus/CONTRACT.md,
then the product of boundary values of every parameter, which reaches every error code and every discount, the weekend
and waived flags, the ceiling at each 15-minute edge and values beyond 64 bits.  The stated signature is
`(int, int, int, int) -> int`; every recorded result must be exactly of type `int` (never `bool`), else this exits 1.
"""

import inspect
import itertools
import os
import sys

STATED = {"fee_quote": (["tool_class", "minutes", "tier", "flags"], "int")}

TABLE = [(0, 15, 0, 0, 25), (1, 16, 0, 0, 150), (2, 60, 1, 0, 720), (3, 90, 2, 1, 1890)]

CLASSES = [-1, 0, 1, 2, 3, 4]
MINUTES = [-(2 ** 63), -1, 0, 1, 2, 14, 15, 16, 29, 30, 31, 44, 45, 46, 59, 60, 61, 89, 90, 91, 119, 120, 121, 239, 240,
           241, 1000, 1439, 1440, 1441, 2 ** 31, 2 ** 63]
TIERS = [-1, 0, 1, 2, 3]
FLAGS = [-5, -4, -1, 0, 1, 2, 3, 4, 5, 7, 8, 2 ** 40]


def main(argv):
    if len(argv) != 3:
        sys.stderr.write("usage: record.py CORPUS OUT\n")
        return 2
    corpus, out = argv[1], argv[2]
    sys.path.insert(0, os.path.join(corpus, "tools"))
    import seed

    names, ret = STATED["fee_quote"]
    sig = inspect.signature(seed.fee_quote)
    params = list(sig.parameters.values())
    if [p.name for p in params] != names or any(p.default is not p.empty or p.kind != p.POSITIONAL_OR_KEYWORD for p in params):
        sys.stderr.write("stated signature does not match fee_quote: %s\n" % (sig,))
        return 1
    if sig.return_annotation is not sig.empty or any(p.annotation is not p.empty for p in params):
        sys.stderr.write("fee_quote has annotations the stated signature does not know\n")
        return 1

    rows = []
    for c, m, t, f, expect in TABLE:
        got = seed.fee_quote(c, m, t, f)
        if got != expect:
            sys.stderr.write("fee table row %r: CPython gives %r\n" % ((c, m, t, f), got))
            return 1
    for args in [r[:4] for r in TABLE] + list(itertools.product(CLASSES, MINUTES, TIERS, FLAGS)):
        r = seed.fee_quote(*args)
        if type(r) is not int:
            sys.stderr.write("fee_quote%r returned %s, the stated result is int\n" % (args, type(r).__name__))
            return 1
        rows.append("fee_quote\t%s\tint\t%d\n" % (",".join(str(a) for a in args), r))
    with open(out, "w", encoding="ascii", newline="\n") as fh:
        fh.write("".join(rows))
    sys.stdout.write("recorded %d inputs of fee_quote\n" % len(rows))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
