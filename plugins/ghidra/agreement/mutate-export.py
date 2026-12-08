"""Writes one mutated copy of an export (run with `python -I`):  mutate-export.py KIND IN OUT.
KINDS: byte (one hex digit of one instruction's bytes), op (one P-code operation name), count (the FUNCTIONS count),
swap (two adjacent instruction lines exchanged), trunc (the last 5 bytes cut), digest (the DIGEST re-computed after a
byte change: caught by the exact re-encoding or the cross-check against the image, not by the digest)."""
import hashlib, sys
kind, src, dst = sys.argv[1:4]
t = open(src, "rb").read().decode("ascii")
lines = t.split("\n")
def first(prefix, start=0):
    for i in range(start, len(lines)):
        if lines[i].startswith(prefix):
            return i
if kind == "byte":
    i = first("I ")
    w = lines[i].split(" ")
    w[3] = ("0" if w[3][0] != "0" else "1") + w[3][1:]
    lines[i] = " ".join(w)
elif kind == "op":
    i = first("O INT_ADD")
    lines[i] = lines[i].replace("INT_ADD", "INT_SUB", 1)
elif kind == "count":
    i = first("FUNCTIONS ")
    lines[i] = "FUNCTIONS " + str(int(lines[i].split(" ")[1]) + 1)
elif kind == "swap":
    i = first("I ")
    j = first("I ", i + 1)
    lines[i], lines[j] = lines[j], lines[i]
elif kind == "trunc":
    lines = "\n".join(lines)[:-5].split("\n")
elif kind == "digest":
    i = first("I ")
    w = lines[i].split(" ")
    w[3] = ("0" if w[3][0] != "0" else "1") + w[3][1:]
    lines[i] = " ".join(w)
    k = first("DIGEST ")
    body = "\n".join(lines[:k]) + "\n"
    lines[k] = "DIGEST " + hashlib.sha256(body.encode("ascii")).hexdigest()
open(dst, "wb").write("\n".join(lines).encode("ascii"))
