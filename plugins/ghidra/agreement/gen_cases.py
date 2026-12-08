"""Writes plugins/ghidra/agreement/cases.txt (run with `python -I`): the recorded inputs of the agreement run (WG-6578).

One line per case:  SYMBOL SIG ARG...   SIG is the argument letters, `>`, the result letter; letters:
q = u64, d = u32, b = u8, f = f32, D = f64; ARG and the result are bit patterns in hex.  The pow10 inputs are the
inputs of plugins/nyn/harness/pow10_harness.c (noema-cemit-probe); the others are edge values and a fixed
linear-congruential sequence.  Deterministic: the same file every run."""
import struct, sys

P = "nyn.engine."
cases = []


def add(sym, sig, *args):
    cases.append((sym, sig) + tuple(args))


def f32(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def f64(x):
    return struct.unpack("<Q", struct.pack("<d", x))[0]


seed = [0x2545F4914F6CDD1D]


def rnd(bits):
    seed[0] = (seed[0] * 6364136223846793005 + 1442695040888963407) % (1 << 64)
    return (seed[0] >> (64 - bits)) if bits else 0


for k in range(0, 26):
    add(P + "camera.ncam.pow10_u64", "q>q", k)
for k in range(0, 331, 11):
    add(P + "camera.ncam.pow10_exact", "q>D", k)
for k in range(0, 51):
    add(P + "input.bindings_text.pow10_f32", "d>f", k)
for base in (2, 3, 5, 7):
    for i in list(range(1, 25)) + [100, 1000, 65535]:
        add(P + "camera.jitter.halton", "dd>f", i, base)
for c in (0, 47, 48, 49, 57, 58, 64, 65, 70, 71, 96, 97, 102, 103, 255):
    add(P + "camera.ncam.is_digit", "b>b", c)
    add(P + "camera.ncam.is_hex", "b>b", c)
    add(P + "input.bindings_text.hex_digit", "b>d", c)
for v in (0, 1, 0xFFFFFFFF, 0x80000000, 0x55555555) + tuple(rnd(32) for _ in range(8)):
    add(P + "input.frame.popcount32", "d>d", v)
for _ in range(8):
    add(P + "input.frame.fnv_word", "dd>d", rnd(32), rnd(32))
for v in (1, 2, 3, 4, 255, 256, 65535, 0x7FFFFFFF, 0x40000000) + tuple(max(1, rnd(31)) for _ in range(4)):
    add(P + "nemora_agg_stream.state.log2_floor", "d>d", v)
for a, b in ((0, 1), (1, 1), (7, 2), (8, 2), (100, 7), (0xFFFFFFFF, 1), (0xFFFFFFFF, 0xFFFF), (5, 0xFFFFFFFF)):
    add(P + "nemora_frame.emit_gi_screen.ceil_div", "dd>d", a, b)
for a, b in ((0, 0), (5, 3), (3, 5), (1 << 63, 1), ((1 << 64) - 1, (1 << 64) - 1), (10, 10)) + tuple((rnd(64), rnd(64)) for _ in range(6)):
    add(P + "nemora_agg_stream.stream.sat_sub", "qq>q", a, b)
FS = (0.0, -0.0, 1.0, -1.0, 0.5, 90.0, 180.0, -720.5, 3.14159, 1e300, 1e-300, float("inf"), float("-inf"), float("nan"))
for x in FS:
    add(P + "camera.free_fly.to_radians64", "D>D", f64(x))
    add(P + "camera.free_fly.to_degrees64", "D>D", f64(x))
    add(P + "camera.free_fly.abs64", "D>D", f64(x))
    add(P + "camera.types.finite64", "D>b", f64(x))
for x in (0.0, -0.0, 1.0, -1.5, 3.0e38, float("inf"), float("nan")):
    add(P + "camera.glam.abs32", "f>f", f32(x))
    add(P + "camera.path.finite32", "f>b", f32(x))
for x, lo, hi in ((0.5, 0.0, 1.0), (-1.0, 0.0, 1.0), (2.0, 0.0, 1.0), (0.0, 0.0, 0.0), (5.0, 3.0, 4.0), (float("nan"), 0.0, 1.0), (1e300, -1e300, 1e300), (1e30, -1e30, 1e30)):
    add(P + "camera.free_fly.clamp64", "DDD>D", f64(x), f64(lo), f64(hi))
    if abs(x) < 1e38: add(P + "camera.free_fly.clamp32", "fff>f", f32(x), f32(lo), f32(hi))
for v in (0, 1, 31, 32, 63, 64, 1000) + tuple(rnd(32) for _ in range(4)):
    add(P + "input.frame.key_word", "d>q", v)
    add(P + "input.mapping.lane_of", "d>q", v)
    add(P + "nemora_agg_stream.stream.bitset_bytes", "d>q", v)
for a, b in ((0, 0), (1, 2), (7, 7), (100, 3)) + tuple((rnd(32), rnd(32)) for _ in range(4)):
    add(P + "nemora_agg_stream.stream.cell_touch_off", "dd>q", a, b)
    add(P + "nemora_agg_stream.stream.page_tag", "dd>d", a, b)
for v in (0, 1, 3, 4, 5, 0xFFFFFFFFFFFFFFFF) + tuple(rnd(64) for _ in range(4)):
    add(P + "nemora_frame.bytes.pad4", "q>q", v)
with open(sys.argv[1], "w", newline="\n") as f:
    for c in cases:
        f.write(c[0] + " " + c[1] + "".join(" %x" % a for a in c[2:]) + "\n")
print(len(cases), "cases")
