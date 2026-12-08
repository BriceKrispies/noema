import sys, importlib.util
spec = importlib.util.spec_from_file_location("seed", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
out = open(sys.argv[2], "w", newline="\n")
for c in range(5):
    for t in range(4):
        for f in range(5):
            for mi in range(1442):
                out.write("0 %d %d %d %d => %d\n" % (c, mi, t, f, m.fee_quote(c, mi, t, f)))
out.close(); print("done")
