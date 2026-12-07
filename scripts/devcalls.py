"""Diffs two fakevk call logs (nyn's executor, the Noema machine) command by command (WG-6397).
usage: devcalls.py NYN.log NOEMA.log [MAXSHOW]. Lines are compared as text; a `cmd N kind K` mark opens a command.
Exit 0 when the logs are identical."""
import sys, difflib
IGNORE = ("vkEnumerateInstanceExtensionProperties",)
import re
# What differs by design and not in effect: the barrier's unused image pointer, the words after a one-word dynamic
# offset array, when an image view is created (lazily, so its order against the barrier moves), and the timestamp
# bookkeeping (nyn keeps one query pool slice per window and reads all at the end; the machine reads two after each).
def normalize(lines):
    out = []; views = []; i = 0
    while i < len(lines):
        l = lines[i]
        if l.startswith(("vkCmdResetQueryPool", "vkCmdWriteTimestamp", "vkGetQueryPoolResults")): i += 1; continue
        if l.startswith("vkCreateImageView"):
            views.append(lines[i + 1] if i + 1 < len(lines) else ""); i += 2; continue
        l = re.sub(r"^(vkCmdPipelineBarrier .* 0 0 0) (PTR|0)$", r" X", l)
        l = re.sub(r"^(  dynamic\[0\]) ([0-9a-f]*?)([0-9a-f]{1,8})$", lambda m: m.group(1) + " " + format(int(m.group(3), 16), "x"), l)
        out.append(l); i += 1
    return out + ["views: " + " | ".join(sorted(views))]
def load(path):
    cmds = []; cur = None
    for line in open(path, encoding="utf8", errors="replace"):
        line = line.rstrip("\n")
        if line.startswith("== "):
            cur = [line[3:], []]; cmds.append(cur)
        elif cur is not None and not line.startswith(IGNORE): cur[1].append(line)
    return cmds
a = load(sys.argv[1]); b = load(sys.argv[2]); show = int(sys.argv[3]) if len(sys.argv) > 3 else 6
bad = 0
for i in range(max(len(a), len(b))):
    if i >= len(a) or i >= len(b):
        print("only one side has command %d" % i); bad += 1; break
    xs = normalize(a[i][1]); ys = normalize(b[i][1])
    if xs != ys:
        bad += 1
        if bad <= show:
            print("command %s: nyn %d lines, noema %d lines" % (a[i][0], len(xs), len(ys)))
            diff = [d for d in difflib.unified_diff(xs, ys, "nyn", "noema", lineterm="", n=1) if not d.startswith(("---", "+++"))]
            for d in diff[:40]: print("   ", d[:260])
print("commands: nyn %d, noema %d, differing %d" % (len(a), len(b), bad))
sys.exit(1 if bad else 0)
