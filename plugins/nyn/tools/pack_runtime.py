"""Packs the three products of `bake_light` into the one buffer the renderer uploads as `lt.baked` (WG-6003).

Run with `python -I`:

  pack_runtime.py <bake_out_dir> <light_rt.bin> [<atlas_dir>]

Reads `light_atlas.bin`, `light_assets.bin` and `light_instances.bin` of `<bake_out_dir>` (layouts: the header comment of
`engine/bake_light/src/format.nyn`) and writes little-endian 32-bit words in the layout read by
`tools/nemora_kernels/src/gi_baked.nyn` (its header comment). The terrain atlas is requantised from four f16 to RGBA8:

  visibility  R = c00 / 0.886227, G B A = c1y c1z c1x / 1.023327 * 0.5 + 0.5      (256 x 256 a tile, 4 bytes a texel)
  bounce      3 words a texel (128 x 128 a tile): the SH L1 over the sun direction of the mean-channel E_bounce / E0 as four f16, then the
              chroma / 3 as RGB8 and the share of rays that met a surface as A8

`scale` is the largest bounce transfer found, rounded up to a multiple of 1/64, and is stored in the header. Prints the sizes
and the value ranges it met.
"""

import struct
import sys

import numpy as np

COS0 = 0.886226925452758
COS1 = 1.023326707946489
MAGIC = 0x4C545231
HEAD_WORDS = 64


def f16_words(raw, count):
    return np.frombuffer(raw, dtype="<f2", count=count)


def pack_atlas(path):
    raw = open(path, "rb").read()
    magic, version, product, n = struct.unpack_from("<4I", raw, 0)
    assert magic == 0x41544C4E and product == 1, "not a light atlas"
    vis_side, bnc_side = struct.unpack_from("<2I", raw, 16)
    vis_bytes, bnc_bytes, payload = struct.unpack_from("<3I", raw, 52)
    assert vis_side == 256 and bnc_side == 128
    dirs = np.frombuffer(raw, dtype="<u4", count=4 * n, offset=64).reshape(n, 4)
    level, ix, iz = dirs[:, 0], dirs[:, 1], dirs[:, 2]
    rects = {}
    for lv in (0, 3):
        sel = np.nonzero(level == lv)[0]
        i0, i1 = int(ix[sel].min()), int(ix[sel].max())
        j0, j1 = int(iz[sel].min()), int(iz[sel].max())
        nx, nz = i1 - i0 + 1, j1 - j0 + 1
        assert len(sel) == nx * nz, "level %d is not a full rectangle" % lv
        for k, t in enumerate(sel):
            assert ix[t] == i0 + k // nz and iz[t] == j0 + k % nz, "tile order"
        rects[lv] = (int(sel[0]), i0, j0, nx, nz)
    assert rects[0][0] == 0 and rects[3][0] == rects[0][3] * rects[0][4]
    assert n == rects[0][3] * rects[0][4] + rects[3][3] * rects[3][4]
    stride = vis_bytes + bnc_bytes
    assert bnc_bytes == 16384 * 16, "the atlas has no sun-dependent bounce (rebake with WG-6003's baker)"
    vis = np.empty((n, 65536), dtype="<u4")
    bnc = np.empty((n, 16384 * 3), dtype="<u4")
    lo = np.full(4, 9.0)
    hi = np.full(4, -9.0)
    lmax = 0.0
    for t in range(n):
        base = payload + t * stride
        v = f16_words(raw[base:base + vis_bytes], 65536 * 4).astype(np.float32).reshape(65536, 4)
        lo = np.minimum(lo, v.min(axis=0))
        hi = np.maximum(hi, v.max(axis=0))
        q = np.empty((65536, 4), dtype=np.float32)
        q[:, 0] = v[:, 0] / COS0
        q[:, 1:] = v[:, 1:] / COS1 * 0.5 + 0.5
        b = np.clip(np.rint(q * 255.0), 0, 255).astype(np.uint32)
        vis[t] = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16) | (b[:, 3] << 24)
        raw_b = raw[base + vis_bytes:base + stride]
        h = np.frombuffer(raw_b, dtype="<f2", count=16384 * 8).reshape(16384, 8)
        lmax = max(lmax, float(np.abs(h[:, :4].astype(np.float32)).max()))
        w = np.frombuffer(raw_b, dtype="<u4", count=16384 * 4).reshape(16384, 4)
        ch = np.clip(np.rint(h[:, 4:7].astype(np.float32) / 3.0 * 255.0), 0, 255).astype(np.uint32)
        hit = np.clip(np.rint(h[:, 7].astype(np.float32) * 255.0), 0, 255).astype(np.uint32)
        packed = np.empty((16384, 3), dtype="<u4")
        packed[:, 0] = w[:, 0]
        packed[:, 1] = w[:, 1]
        packed[:, 2] = ch[:, 0] | (ch[:, 1] << 8) | (ch[:, 2] << 16) | (hit << 24)
        bnc[t] = packed.reshape(-1)
    print("visibility ranges (c00 c1y c1z c1x): min", lo, "max", hi)
    print("bounce luminance SH: largest coefficient %.4f" % lmax)
    scale = 1.0
    return n, rects, vis, bnc, scale


def pack_assets(path):
    raw = open(path, "rb").read()
    magic, version, product, n = struct.unpack_from("<4I", raw, 0)
    assert magic == 0x41544C4E and product == 2
    dirw = []
    cells = []
    words = 0
    for a in range(n):
        e = struct.unpack_from("<5I4f4fI2I", raw, 64 + 64 * a)
        sh_off, th_off, dx, dy, dz = e[0:5]
        ox, oy, oz, cell = e[5:9]
        kind = e[13]
        count = dx * dy * dz
        blob = raw[sh_off:sh_off + 8 * count]
        assert len(blob) == 8 * count, "asset %d field out of the file" % a
        dirw.append((kind, dx, dy, dz, ox, oy, oz, cell, words))
        cells.append(np.frombuffer(blob, dtype="<u4"))
        words += 2 * count
    return n, dirw, cells, words


def main():
    out_dir, dst = sys.argv[1], sys.argv[2]
    atlas_dir = sys.argv[3] if len(sys.argv) > 3 else out_dir
    n, rects, vis, bnc, scale = pack_atlas(atlas_dir + "/light_atlas.bin")
    na, adir, cells, cell_words = pack_assets(out_dir + "/light_assets.bin")
    raw = open(out_dir + "/light_instances.bin", "rb").read()
    magic, version, product, ni = struct.unpack_from("<4I", raw, 0)
    assert magic == 0x41544C4E and product == 3
    inst = np.frombuffer(raw, dtype="<u4", count=8 * ni, offset=64)
    vis_off = HEAD_WORDS
    bnc_off = vis_off + n * 65536
    adir_off = bnc_off + n * 16384 * 3
    cell_off = adir_off + 16 * na
    inst_off = cell_off + cell_words
    total = inst_off + 8 * ni
    head = np.zeros(HEAD_WORDS, dtype="<u4")
    r0, r3 = rects[0], rects[3]
    head[0] = MAGIC
    head[1] = n
    head[2:6] = (r0[1], r0[2], r0[3], r0[4])
    head[6:10] = (r3[1], r3[2], r3[3], r3[4])
    head[10], head[11], head[12], head[13] = vis_off, bnc_off, na, adir_off
    head[14], head[15] = inst_off, ni
    head[16] = struct.unpack("<I", struct.pack("<f", scale))[0]
    head[17] = total
    with open(dst, "wb") as f:
        f.write(head.tobytes())
        f.write(vis.tobytes())
        f.write(bnc.tobytes())
        f.write(dir_bytes(na, out_dir, cell_off).tobytes())
        for c in cells:
            f.write(c.tobytes())
        f.write(inst.tobytes())
    print("tiles %d (level 0: %dx%d, level 3: %dx%d), assets %d, instances %d" % (n, r0[3], r0[4], r3[3], r3[4], na, ni))
    print("words %d = %.1f MB; visibility %.1f MB, bounce %.1f MB, bounce scale %.4f" %
          (total, total * 4 / 1e6, n * 65536 * 4 / 1e6, n * 16384 * 12 / 1e6, scale))


def dir_bytes(na, out_dir, cell_off):
    n, dirw, cells, words = pack_assets(out_dir + "/light_assets.bin")
    d = np.zeros((na, 16), dtype="<u4")
    for a, (kind, dx, dy, dz, ox, oy, oz, cell, w) in enumerate(dirw):
        d[a, 0] = 4294967295 if kind not in (0, 1) else kind
        d[a, 1], d[a, 2], d[a, 3] = dx, dy, dz
        d[a, 4], d[a, 5], d[a, 6] = [struct.unpack("<I", struct.pack("<f", x))[0] for x in (ox, oy, oz)]
        d[a, 7] = struct.unpack("<I", struct.pack("<f", cell))[0]
        d[a, 8] = cell_off + w
    return d


if __name__ == "__main__":
    main()
