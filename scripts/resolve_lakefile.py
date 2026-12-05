"""Resolve lakefile.lean merge conflicts where both sides only append new targets.

Keeps both sides (ours first). Each side's last target may rely on lines shared
after the conflict block (typically a trailing `moreLinkArgs` line), so when the
block ends with a target that has no `moreLinkArgs` and the text right after the
conflict starts with an indented line, that shared tail is copied to the end of
our side too. Refuses (exit 1) if a side contains anything but whole targets,
docstrings, blank lines and their indented fields.
"""
import re
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "lakefile.lean"
s = open(path, encoding="utf-8", newline="").read()
pat = re.compile(r"<<<<<<< [^\n]*\n(.*?)=======\n(.*?)>>>>>>> [^\n]*\n", re.S)

def tail_lines(rest):
    out = []
    for line in rest.split("\n"):
        if line.startswith("  ") and line.strip():
            out.append(line)
        else:
            break
    return out

def check(side):
    for line in side.split("\n"):
        if line and not (line.startswith(("lean_exe", "lean_lib", "/--", "  ")) or not line.strip()
                         or line.rstrip().endswith("-/") or line[0].isalpha() or line.startswith("`")):
            return False
    return True

while True:
    m = pat.search(s)
    if not m:
        break
    ours, theirs = m.group(1), m.group(2)
    if not (check(ours) and check(theirs)):
        print("refusing: conflict is not append-only targets")
        sys.exit(1)
    tail = tail_lines(s[m.end():])
    ours_body = ours.rstrip("\n") + "\n"
    if tail and not ours_body.rstrip("\n").split("\n")[-1].startswith("  moreLinkArgs"):
        ours_body += "\n".join(tail) + "\n"
    merged = ours_body + "\n" + theirs
    s = s[:m.start()] + merged + s[m.end():]

open(path, "w", encoding="utf-8", newline="").write(s)
print("resolved")
