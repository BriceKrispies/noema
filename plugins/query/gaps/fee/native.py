import ctypes, sys
dll = ctypes.CDLL(sys.argv[1])
dll.quarry_fee_quote.restype = ctypes.c_int64
dll.quarry_fee_quote.argtypes = [ctypes.c_uint32]*4
out = open(sys.argv[2], "w", newline="\n")
for c in range(5):
    for t in range(4):
        for f in range(5):
            for m in range(1442):
                out.write("0 %d %d %d %d => %d\n" % (c, m, t, f, dll.quarry_fee_quote(c, m, t, f)))
out.close()
print("done")
