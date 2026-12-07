"""Directly sunlit fraction of the valley floor, per sun position (WG-6467, read-only).

Reads the terrain heights of the world's terrain.pak (rho engine/nemora_world/src/pak.nyn, loaders_terrain.nyn,
engine/bake_terrain/src/record.nyn). Tile records are zstd frames of raw blocks (checked: every block is type 0),
so they are decoded here without a zstd library. Each record: f32 lo, f32 range, u16 node error, 2 zero bytes,
257^2 u16 height codes (row-major, x fastest), 257^2 RGBA8 splat, 8712 horizon bytes. Height = lo + code / 65535 * range.
Tile (level l, ix, iz) starts at world (ix, iz) * 128 * 2^l with sample spacing 0.5 * 2^l (record.nyn:62, 301-303).

Sun direction (atmosphere.nyn:87-95): (cos el sin az, sin el, -cos el cos az); the horizontal direction towards the
sun is (sin az, -cos az) in (x, z). A floor point is directly sunlit at (az, el) when the horizon angle toward that
direction is below el.

Two sample sets:
  floor: a 32 m grid over a box around the golden poses, cells with slope < 0.15 and height 990..1060 m.
  view:  the floor-class ground points hit by a 32 x 18 pixel grid through each golden pose (golden.ncam, vertical
         fov 0.884748 rad, 16:9), one count per pixel.

Usage: python -I sun_floor.py WORLD_DIR NCAM_FILE OUT_TABLE
Memory: the 16384 m raster at 8 m is 2048^2 float32 (16 MiB); horizon arrays are a few tens of MiB. Run under a
wall limit (the caller uses `timeout`).
"""
import math
import os
import struct
import sys

import numpy as np

RASTER_M = 8.0
WORLD = 16384.0
N = int(WORLD / RASTER_M)
CENTER = (8268.0, 8352.0)
BOX = 2000.0
GRID_M = 32.0
MAX_DIST = 8000.0
STEP = 8.0
AZ = list(range(0, 360, 10))
EL = list(range(6, 21, 2))
PIX_W, PIX_H = 32, 18
FOV_Y = 0.884748
ASPECT = 16.0 / 9.0
HIT_STEP = 4.0
HIT_MAX = 10000.0


def read_pak_dir(path):
    with open(path, "rb") as f:
        head = f.read(4096)
        magic = struct.unpack_from("<I", head, 0)[0]
        if magic != 0x4B504D4E:
            raise SystemExit("not a pak")
        count = struct.unpack_from("<Q", head, 24)[0]
        f.seek(4096)
        d = f.read(24 * count)
    tiles = {}
    for i in range(count):
        tid, off, comp, raw = struct.unpack_from("<QQII", d, 24 * i)
        if (tid >> 60) != 3:
            continue
        lvl = (tid >> 52) & 0xFF
        if lvl >= 8:
            continue
        ix = (tid >> 28) & 0xFFFFFF
        iz = tid & 0xFFFFFFF
        tiles[(lvl, ix, iz)] = (off * 4096, comp, raw)
    return tiles


def unzstd_raw(blob):
    """Decode a zstd frame whose blocks are all raw (type 0) or RLE (type 1); anything else is refused."""
    if blob[:4] != b"\x28\xb5\x2f\xfd":
        raise SystemExit("tile is not a zstd frame")
    fhd = blob[4]
    single = (fhd >> 5) & 1
    fcs = fhd >> 6
    did = fhd & 3
    hdr = 1 + (0 if single else 1) + [0, 1, 2, 4][did] + [1 if single else 0, 2, 4, 8][fcs]
    p = 4 + hdr
    out = bytearray()
    while True:
        b = blob[p] | (blob[p + 1] << 8) | (blob[p + 2] << 16)
        last, typ, size = b & 1, (b >> 1) & 3, b >> 3
        p += 3
        if typ == 0:
            out += blob[p:p + size]
            p += size
        elif typ == 1:
            out += bytes([blob[p]]) * size
            p += 1
        else:
            raise SystemExit("compressed zstd block: needs a zstd decoder")
        if last:
            break
    return bytes(out)


def tile_heights(f, entry):
    off, comp, raw = entry
    f.seek(off)
    data = unzstd_raw(f.read(comp))
    if len(data) < 405018:
        raise SystemExit("short tile record")
    lo, rng = struct.unpack_from("<ff", data, 0)
    codes = np.frombuffer(data, dtype="<u2", count=257 * 257, offset=12).reshape(257, 257)
    return lo + codes.astype(np.float32) / 65535.0 * rng  # [iz, ix]


def build_raster(world_dir, tiles):
    """Height raster at RASTER_M: coarse tiles first, finer tiles overwrite."""
    ras = np.full((N, N), np.nan, dtype=np.float32)
    centres = (np.arange(N) + 0.5) * RASTER_M
    with open(os.path.join(world_dir, "terrain.pak"), "rb") as f:
        for lvl in sorted(set(k[0] for k in tiles), reverse=True):
            s = 0.5 * 2.0 ** lvl
            edge = 128.0 * 2.0 ** lvl
            for (l, ix, iz), entry in tiles.items():
                if l != lvl:
                    continue
                x0, z0 = ix * edge, iz * edge
                hz = tile_heights(f, entry)
                ci0 = int(math.ceil((x0) / RASTER_M))
                ci1 = int(math.floor((x0 + 256 * s) / RASTER_M))
                ri0 = int(math.ceil((z0) / RASTER_M))
                ri1 = int(math.floor((z0 + 256 * s) / RASTER_M))
                cols = np.arange(max(ci0, 0), min(ci1, N - 1) + 1)
                rows = np.arange(max(ri0, 0), min(ri1, N - 1) + 1)
                if cols.size == 0 or rows.size == 0:
                    continue
                ti = np.clip(np.rint((centres[cols] - x0) / s).astype(int), 0, 256)
                tj = np.clip(np.rint((centres[rows] - z0) / s).astype(int), 0, 256)
                ras[np.ix_(rows, cols)] = hz[np.ix_(tj, ti)]
    return ras


def cell(ras, x, z):
    ci = np.clip((x / RASTER_M).astype(int), 0, N - 1)
    ri = np.clip((z / RASTER_M).astype(int), 0, N - 1)
    return ras[ri, ci]


def floor_mask(ras, x, z):
    h = cell(ras, x, z)
    dx = cell(ras, x + 16.0, z) - cell(ras, x - 16.0, z)
    dz = cell(ras, x, z + 16.0) - cell(ras, x, z - 16.0)
    slope = np.sqrt(dx * dx + dz * dz) / 32.0
    return (slope < 0.15) & (h >= 990.0) & (h <= 1060.0) & np.isfinite(h)


def horizon(ras, px, pz, az_deg):
    """Horizon angle (radians) of each point toward the horizontal sun direction at az_deg."""
    a = math.radians(az_deg)
    dx, dz = math.sin(a), -math.cos(a)
    ts = np.arange(STEP, MAX_DIST + STEP, STEP, dtype=np.float32)
    h0 = cell(ras, px, pz)
    best = np.full(px.shape, -math.pi / 2, dtype=np.float32)
    chunk = 4000
    for s0 in range(0, px.size, chunk):
        sl = slice(s0, s0 + chunk)
        qx = px[sl, None] + ts[None, :] * dx
        qz = pz[sl, None] + ts[None, :] * dz
        inside = (qx >= 0) & (qx < WORLD) & (qz >= 0) & (qz < WORLD)
        hq = cell(ras, np.clip(qx, 0, WORLD - 1), np.clip(qz, 0, WORLD - 1))
        ang = np.arctan2(hq - h0[sl, None], ts[None, :])
        ang = np.where(inside & np.isfinite(ang), ang, -math.pi / 2)
        best[sl] = ang.max(axis=1)
    return best


def quat_rot(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    cx = y * vz - z * vy
    cy = z * vx - x * vz
    cz = x * vy - y * vx
    ccx = y * cz - z * cy
    ccy = z * cx - x * cz
    ccz = x * cy - y * cx
    return (vx + 2 * w * cx + 2 * ccx, vy + 2 * w * cy + 2 * ccy, vz + 2 * w * cz + 2 * ccz)


def parse_ncam(path):
    poses = []
    cur = None
    for line in open(path, encoding="utf-8"):
        s = line.strip()
        if s.startswith("[[key]]"):
            cur = {}
            poses.append(cur)
        elif cur is not None and "=" in s and not s.startswith("#"):
            k, v = s.split("=", 1)
            v = v.strip()
            if v.startswith("["):
                cur[k.strip()] = [float(t) for t in v.strip("[]").split(",")]
            else:
                cur[k.strip()] = float(v)
    return poses


def ncam_quat(pose):
    """golden.ncam rotation is [x, y, z, w]: the exporter writes Ry(yaw) * Rx(pitch) as (cy*sx, sy*cx, -sy*sx, cy*cx)
    (valley_export/src/world.nyn:129-150)."""
    r = pose["rotation"]
    return (r[0], r[1], r[2], r[3])


def view_hits(ras, poses):
    hits = []
    t = np.arange(HIT_STEP, HIT_MAX, HIT_STEP, dtype=np.float32)
    tan_y = math.tan(FOV_Y / 2)
    for p in poses:
        cam = np.array(p["position"])
        q = ncam_quat(p)
        us = (np.arange(PIX_W) + 0.5) / PIX_W * 2 - 1
        vs = (np.arange(PIX_H) + 0.5) / PIX_H * 2 - 1
        for v in vs:
            for u in us:
                d = quat_rot(q, (u * tan_y * ASPECT, -v * tan_y, -1.0))
                d = np.array(d) / np.linalg.norm(d)
                px = cam[0] + t * d[0]
                py = cam[1] + t * d[1]
                pz = cam[2] + t * d[2]
                inside = (px >= 0) & (px < WORLD) & (pz >= 0) & (pz < WORLD)
                hg = cell(ras, np.clip(px, 0, WORLD - 1), np.clip(pz, 0, WORLD - 1))
                below = inside & (py <= hg)
                if below.any():
                    k = int(np.argmax(below))
                    hits.append((float(px[k]), float(pz[k])))
    return hits


def main():
    world_dir, ncam_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
    tiles = read_pak_dir(os.path.join(world_dir, "terrain.pak"))
    print("tiles", len(tiles), file=sys.stderr)
    ras = build_raster(world_dir, tiles)
    poses = parse_ncam(ncam_path)
    print("poses", len(poses), "quaternion order x y z w (world.nyn:129-150)", file=sys.stderr)

    g = np.arange(CENTER[0] - BOX, CENTER[0] + BOX, GRID_M, dtype=np.float32)
    gz = np.arange(CENTER[1] - BOX, CENTER[1] + BOX, GRID_M, dtype=np.float32)
    gx, gzz = np.meshgrid(g, gz)
    fx, fz = gx.ravel(), gzz.ravel()
    fm = floor_mask(ras, fx, fz)
    fx, fz = fx[fm], fz[fm]

    hits = view_hits(ras, poses)
    hx = np.array([h[0] for h in hits], dtype=np.float32)
    hz_ = np.array([h[1] for h in hits], dtype=np.float32)
    vm = floor_mask(ras, hx, hz_)
    vx, vz = hx[vm], hz_[vm]
    print("floor points", fx.size, "view floor hits", vx.size, "of", len(hits), file=sys.stderr)

    lines = []
    lines.append("# sunlit fraction of the valley floor (sun_floor.py). Rows: sun azimuth deg (0 = -z, 90 = +x).")
    lines.append("# Columns: elevation deg 6..20 step 2. Cell: floor-grid fraction / view-hit fraction.")
    lines.append("az   " + "  ".join("el%-10d" % e for e in EL))
    for az in AZ:
        hf = horizon(ras, fx, fz, az)
        hv = horizon(ras, vx, vz, az)
        row = []
        for e in EL:
            el = math.radians(e)
            ff = float(np.mean(hf < el)) if hf.size else float("nan")
            fv = float(np.mean(hv < el)) if hv.size else float("nan")
            row.append("%.3f/%.3f" % (ff, fv))
        lines.append("%-4d " % az + "  ".join("%-12s" % c for c in row))
        print(lines[-1], file=sys.stderr)
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
