#!/usr/bin/env python3
"""The recorded inputs of the adversarial fixture (WG-6691), written with LF line endings.

    python -I plugins/csharp/agreement/make_fixture_cases.py

One file per member of plugins/csharp/fixture/Semantics, in agreement/fixture/<Type>.<Member>.cases.tsv, each starting
with `#target Semantics TYPE MEMBER`. The oracle's answers are recorded from the pinned runtime by the agreement run.
"""
ROOT = "plugins/csharp/agreement/fixture"
FACT = "h:F.culture.compare=s:" + "invariant-globalization".encode().hex()


def hx(s):
    return s.encode("utf-8").hex()


def S(s):
    return "s:" + hx(s)


def I(*xs):
    return "I:" + (",".join(str(x) for x in xs) if xs else "-")


def A(*xs):
    return "A:" + (",".join(hx(a) for a in xs) if xs else "-")


def write(typ, member, rows, extra=()):
    with open(f"{ROOT}/{typ}.{member}.cases.tsv", "w", encoding="utf-8", newline="\n") as f:
        f.write(f"#target Semantics Semantics.{typ} {member}\n")
        for i, row in enumerate(rows, 1):
            f.write("\t".join([str(i)] + list(row) + list(extra)) + "\n")


W = ["a", "bb", "cc", "d", "eee", "ff", "gg", "h", "iii"]
W2 = ["pear", "fig", "apple", "kiwi", "plum", "date", "lime", "yam"]

# Closures
write("Closures", "SharedCounter", [[f"i:{n}"] for n in (0, 1, 2, 5)])
write("Closures", "ForeachCapture", [[I()], [I(1)], [I(3, 1, 2)], [I(7, 7, 7)]])
write("Closures", "ForCapture", [[f"i:{n}"] for n in (0, 1, 3, 4)])
write("Closures", "ForFreshCopy", [[f"i:{n}"] for n in (0, 1, 3)])
write("Closures", "MakeAdders", [["i:5", "i:1", "i:2"], ["i:-3", "i:0", "i:10"], ["i:2147483647", "i:1", "i:0"]])
write("Closures", "UsesDelegate", [[f"i:{x}"] for x in (0, 1, 5, -4)])
write("Closures", "LibraryMethodGroup", [[A()], [A("", "a", "")], [A("x", "y")]])
write("Closures", "Wrapping", [["i:3", "i:4"], ["i:65536", "i:65536"], ["i:-2147483648", "i:1"], ["i:2147483647", "i:2147483647"]])

# Linq
write("Linq", "DeferredMutation", [[I(), "i:5"], [I(1, 2, 3, 4), "i:9"], [I(5, 1), "i:0"], [I(3), "i:3"]])
write("Linq", "DeferredLog", [[f"i:{n}"] for n in (0, 1, 2, 5)])
write("Linq", "ReenumerateCalls", [[I()], [I(1, 2, 3)]])
write("Linq", "MutateWhileEnumerating", [[I()], [I(2, 3)], [I(1)], [I(5, 1, 7)]])
write("Linq", "MutateUnderSelect", [[I()], [I(1, 2)]])
write("Linq", "AnyCount", [[I()], [I(1)], [I(1, 2, 3)]])
write("Linq", "AnyCountOrdered", [[I()], [I(3, 1, 2)]])
write("Linq", "OrderTies", [[A(*W)], [A()], [A("b", "a")]])
write("Linq", "OrderDesc", [[A(*W)], [A("x", "yy", "z", "ww")]])
write("Linq", "OrderThen", [[A(*W)], [A(*W2)]], extra=[FACT])
write("Linq", "KeyCalls", [[I()], [I(2, 1, 2, 3)], [I(5)]])
write("Linq", "GroupOrder", [[A(*W)], [A(*W2)], [A()]])
write("Linq", "GroupElements", [[A(*W)], [A("ab", "c", "de")]])
write("Linq", "SelectManyOrder", [[I()], [I(1, 2, 3)]])
write("Linq", "EmptyFirst", [[I()], [I(1, 2)], [I(101, 5)]])
write("Linq", "FirstOrDef", [[I()], [I(101, 5)], [I(200)]])
write("Linq", "EmptyMax", [[I()], [I(150)]])
write("Linq", "SumInts", [[I()], [I(1, 2, 3)], [I(2147483647, 1)], [I(2147483647, -1)], [I(-2147483648, -1)]])
write("Linq", "SumSelect", [[I()], [I(1)], [I(1, 2, 3)], [I(2147483647)]])
write("Linq", "AllAny", [[I()], [I(1, 2, 3)], [I(-1, 6)], [I(2, 4, 6)]])
write("Linq", "DictDup", [[A(*W)], [A("a", "bb", "ccc")], [A()]])
write("Linq", "DictLookup", [[A("a", "bb", "ccc"), "i:2"], [A("a", "bb", "ccc"), "i:9"], [A(), "i:1"]])
write("Linq", "DictTry", [[A("a", "bb"), "i:1"], [A("a", "bb"), "i:3"]])
write("Linq", "DictOrder", [[A(*W2)], [A()], [A("b", "a", "b")]])
write("Linq", "DictMutate", [[A()], [A("a", "b")]])

# Queries
write("Queries", "QueryWhereOrder", [[A(*W)], [A(*W2)], [A()]], extra=[FACT])
write("Queries", "QueryLet", [[A(*W2)], [A("ab")]])
write("Queries", "QueryManyFrom", [[I(1, 2, 3), I(2, 3)], [I(), I(1)], [I(5, 1), I(2, 6, 1)]])
write("Queries", "QueryGroup", [[A(*W)], [A(*W2)], [A()]])
write("Queries", "QueryDeferred", [[I()], [I(1, 2, 3, 4)]])

# Strings
for t in ("Ordinals", "Cultural"):
    pairs = [("hello", "he"), ("Hello", "he"), ("hello", ""), ("", "a"), ("abcabc", "bc"), ("HELLO", "llo"), ("abc", "abcd")]
    write("Strings", t, [[S(a), S(b)] for a, b in pairs], extra=[FACT])
write("Strings", "Pieces", [[S("abc"), "i:1"], [S("abc  "), "i:3"], [S(""), "i:0"], [S("abc"), "i:4"], [S("abc"), "i:-1"]])
write("Strings", "SplitTrim", [[S(x)] for x in ("a, b,,c", "", " , ", "x")])
write("Strings", "SplitKeep", [[S(x)] for x in ("a,b,,c", "", ",", "x")])
write("Strings", "Sorted", [[A("b", "a", "B", "A")], [A("z", "Z", "é", "e")], [A()]], extra=[FACT])
write("Strings", "MinMax", [["i:1", "i:2"], ["i:2", "i:1"], ["i:-1", "i:-1"]])

# Sets, Last, ElementAt, Join
def Zs(*xs):
    return "Z:" + (",".join(hx(a) for a in xs) if xs else "-")


PAIRS = [(I(), I()), (I(1, 2, 3), I()), (I(), I(1, 2)), (I(1, 2, 2, 3, 1), I(2, 3, 3, 4)), (I(5, 4, 3, 2, 1), I(1, 3, 5, 7)),
         (I(7, 7, 7), I(7)), (I(-1, 0, 1), I(1, 0, -1, 0))]
for m in ("UnionOrder", "IntersectOrder", "ExceptOrder", "ConcatAll", "JoinPairs", "JoinQuery", "DeferredSets", "UnionLog"):
    write("Sets", m, [[a, b] for a, b in PAIRS])
write("Sets", "DistinctWords", [[Zs()], [Zs("a", "b", "a", "c", "b")], [Zs("", "", "x")], [Zs("A", "a")]])
write("Sets", "JoinNames", [[Zs("a", "bb", "cc"), Zs("x", "yy", "zz", "w")], [Zs(), Zs("q")], [Zs("aa", "bb"), Zs("cc")]])
write("Sets", "LastItem", [[I()], [I(4)], [I(1, 2, 3)]])
write("Sets", "LastOrDef", [[I()], [I(4)], [I(1, 2, 3)]])
write("Sets", "LastAfterSelect", [[I(4)], [I(1, 2, 3)]])
write("Sets", "ElementAfterSelect", [[I(4, 5, 6), "i:0"], [I(4, 5, 6), "i:2"], [I(4, 5, 6), "i:3"]])
write("Sets", "ElementAtOf", [[I(4, 5, 6), "i:0"], [I(4, 5, 6), "i:2"], [I(4, 5, 6), "i:3"], [I(4, 5, 6), "i:-1"], [I(), "i:0"]])

# Control: try/catch, patterns, typeof, anonymous types
write("Control", "ParseOrDefault", [[S(x)] for x in ("12", "x", "", "-5", "99999999999", " 7 ")])
write("Control", "Chain", [[S("abc"), "i:1"], [S("abc"), "i:3"], [S("abc"), "i:-1"], [S(""), "i:0"], ["n:", "i:0"]])
write("Control", "Finally", [[I(), "i:1"], [I(9), "i:3"], [I(), "i:2"]])
write("Control", "Rethrow", [["i:0"], ["i:4"]])
write("Control", "NoCatchMatch", [["i:0"], ["i:1"]])
write("Control", "IsString", [[S("ab")], [S("a")], [S("")], ["n:"]])
write("Control", "Ranges", [[f"i:{n}"] for n in (-5, 0, 1, 9, 10, 2147483647)])
write("Control", "NotNull", [[S("x")], ["n:"], [S("")]])
write("Control", "CharClass", [[f"c:{c}"] for c in (97, 122, 65, 90, 48, 64, 91)])
write("Control", "TypeNames", [[]])
write("Control", "LetAnonymous", [[I()], [I(1, 2, 3)], [I(3, -3, 2, 5)]])
write("Control", "DependentFrom", [[I(), I()], [I(1, 2), I(2, 3)], [I(3, 1), I(1, 2, 3, 4)]])
write("Control", "AnonymousGroup", [[Zs()], [Zs("a", "bb", "c", "dd")], [Zs("xyz")]])
write("Control", "ConditionalAccess", [[S("abc")], ["n:"], [S("")]])
