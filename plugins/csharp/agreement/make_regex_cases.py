#!/usr/bin/env python3
"""The recorded inputs of the .NET regex agreement (WG-6696), written with LF line endings.

    python -I plugins/csharp/agreement/make_regex_cases.py

One line per case: `id TAB op TAB i:OPTIONS TAB s:PATTERN TAB s:INPUT [TAB s:REPLACEMENT]`, op one of ismatch, match,
matches, count, replace, split. The pinned runtime's answers are recorded by the agreement run (`regex.cases.tsv` in
run-export.py). Cases for constructs the dialect refuses by name are included: they must be reported as refused, not
as agreeing.
"""
IC, ML, SL, CI, EC, IPW, RTL, ECMA, NB = 1, 2, 16, 512, 4, 32, 64, 256, 1024


def S(s):
    return "s:" + s.encode("utf-8").hex()


rows = []


def case(op, opts, pat, inp, repl=None):
    f = [f"r{len(rows) + 1:03d}", op, f"i:{opts}", S(pat), S(inp)]
    if repl is not None:
        f.append(S(repl))
    rows.append("\t".join(f))


# literals, classes, anchors
for pat, inp in [("abc", "xxabcxx"), ("a.c", "a\nc"), ("^abc$", "abc"), ("^abc$", "abc\n"), ("^abc$", "abc\r\n"),
                 ("abc$", "abc\n\n"), ("\Aabc\z", "abc\n"), ("\Aabc\Z", "abc\n"), ("[a-c]+", "xxabcabcx"),
                 ("[^a-c]+", "abcxyzabc"), ("\d+", "ab123cd45"), ("\w+\s\w+", "hello   world"), ("\bfoo\b", "a foo b foobar"),
                 ("\Bfoo", "afoo foo"), ("[\d_]+", "12_3x"), ("a|ab|abc", "abc"), ("(a|ab)(c|bcd)", "abcd"),
                 ("--[^\r\n]*", "x -- c1\r\ny --c2\nz"), ("^[A-Za-z_][A-Za-z0-9_]*", "_id9 rest"), ("^[A-Za-z_][A-Za-z0-9_]*", "9id")]:
    for op in ("ismatch", "match", "matches"):
        case(op, 0, pat, inp)
# multiline and singleline
for pat, inp in [("^b$", "a\nb\nc"), ("^b$", "a\r\nb\r\nc"), ("a$", "a\nb"), ("^", "a\nb"), ("$", "a\nb\n"), (".+", "ab\ncd")]:
    for o in (0, ML, SL, ML | SL):
        case("matches", o, pat, inp)
# greedy, lazy, backtracking
for pat, inp in [("a+", "aaa"), ("a+?", "aaa"), ("a*?b", "aaab"), ("a{2,3}", "aaaa"), ("a{2,3}?", "aaaa"), ("a{2}", "aaaa"),
                 ("a{2,}", "aaaa"), ("(a+)+b", "aaab"), ("(a*)*", "aab"), ("(a|b)*c", "ababc"), ("<.+>", "<a><b>"),
                 ("<.+?>", "<a><b>"), ("(a?)*?b", "aab"), ("x*", "abc"), ("(a+)(a+)", "aaaa"), ("(a+?)(a+)", "aaaa"),
                 ("a??b", "ab"), ("(?:ab)+", "ababab"), ("(\w+)\s(\w+)", "hello world")]:
    for op in ("match", "matches"):
        case(op, 0, pat, inp)
# groups, optional groups, nested, backreferences
for pat, inp in [("(a)|(b)", "b"), ("(a)?b", "b"), ("((a)(b))", "ab"), ("(a)(?:b)(c)", "abc"), ("(a)\1", "aa"), ("(a)\1", "ab"),
                 ("(a|(b))+", "ab"), ("(a)|b", "b"), ("(?:(a)|b)+", "ab"), ("(\w)\1", "abccd")]:
    for op in ("match", "matches"):
        case(op, 0, pat, inp)
# lookahead
for pat, inp in [("a(?=b)", "ab ac"), ("a(?!b)", "ab ac"), ("(?=(a))a", "a"), ("(?!a)b", "b")]:
    case("matches", 0, pat, inp)
# options: ignore case
for pat, inp in [("abc", "xABCx"), ("[a-c]+", "ABCabc"), ("a\w", "AB"), ("CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(\w+)\s*\(", "create table If Not exists foo (id int)")]:
    case("matches", IC | CI, pat, inp)
    case("ismatch", IC, pat, inp)
# the corpus's statements
case("match", IC | CI, "CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(\w+)\s*\(", "CREATE TABLE tools (\n id INTEGER")
case("replace", CI, "--[^\r\n]*", "a -- x\nb --y\r\nc", "")
case("match", CI, "^[A-Za-z_][A-Za-z0-9_]*", "name_1 text")
# replace and split
for pat, inp, rp in [("a", "banana", "o"), ("a+", "baanaana", "-"), ("x*", "abc", "-"), ("(a)", "banana", "[x]"), ("^", "a\nb", ">"),
                     ("$", "a\nb", "<"), ("b", "abc", "")]:
    case("replace", 0, pat, inp, rp)
case("replace", ML, "^", "a\nb", ">")
case("replace", ML, "$", "a\nb", "<")
for pat, inp in [(",", "a,b,,c"), (",", ""), (",", ","), ("(,)", "a,b"), ("\s*,\s*", "a , b,c"), ("x*", "abc"), ("", "abc"),
                 ("(-)|(;)", "a-b;c"), ("b", "abc")]:
    case("split", 0, pat, inp)
# counts
for pat, inp in [("a", "banana"), ("", "abc"), ("a*", "baaac"), ("\b", "a b")]:
    case("count", 0, pat, inp)
# invalid patterns: the runtime throws RegexParseException
for pat in ["(", ")", "[a", "a{2,1}", "*a", "a**", "(?<", "\\", "[z-a]", "+", "(?z)", "\k<x>"]:
    case("ismatch", 0, pat, "a")
# refused by name
for pat, o in [("(?<=a)b", 0), ("(?<n>a)", 0), ("(?>a+)b", 0), ("(?#c)a", 0), ("\p{L}", 0), ("[[:alpha:]]", 0), ("[a-z-[aeiou]]", 0),
               ("(a)\11", 0), ("\k<n>", 0), ("(?(1)a|b)(c)", 0), ("a{99999}", 0), ("(a*)*", 0), ("(?i:a)\1", 0), ("(a)\1", IC),
               ("a b # c", IPW), ("(a)(b)", EC), ("a", RTL), ("a", ECMA), ("a", NB)]:
    case("ismatch", o, pat, "aab")

with open("plugins/csharp/agreement/regex.cases.tsv", "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(rows) + "\n")
print(len(rows), "cases")
