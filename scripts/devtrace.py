#!/usr/bin/env python3
"""Extracts the device-family (family 11) commands and replies of a nyn host trace (WG-6397).

  devtrace.py TRACE_DIR OUT.bin [MAX_COMMANDS [nowrites]]

Reads `steps.bin` and the blobs it names from `blobs.bin` (read only) and writes a binary script for
`plugins/nyn/harness/dev_smoke.c`: items `C kind identity length payload nblocks (at length bytes)*` for a
command and `R kind identity length payload` for the recorded reply, in step order.  Little endian.
"""
import struct, sys, os

def entries(b, pos, stop):
    count, = struct.unpack_from('<I', b, pos)
    pos += 16
    out = []
    for _ in range(count):
        fam, kind, ident, off, ln = struct.unpack_from('<IIQII', b, pos)
        sha = bytes(b[pos + 24:pos + 56])
        bc, = struct.unpack_from('<I', b, pos + 56)
        blocks = []
        for k in range(bc):
            q = pos + 64 + 48 * k
            at, _z, blen = struct.unpack_from('<IIQ', b, q)
            blocks.append((at, blen, bytes(b[q + 16:q + 48])))
        out.append((fam, kind, ident, ln, sha, blocks))
        pos += 64 + 48 * bc
    return out

def main():
    trace, out = sys.argv[1], sys.argv[2]
    maxc = int(sys.argv[3]) if len(sys.argv) > 3 else 200
    start = int(sys.argv[5]) if len(sys.argv) > 5 else 0   # keep commands 0..3 (open, define) and those from START on
    nowrites = len(sys.argv) > 4 and sys.argv[4] == 'nowrites'   # drop owned writes (27, 38) and their replies (30)
    with open(os.path.join(trace, 'steps.bin'), 'rb') as f:
        b = f.read()
    pos = 16
    items = []   # ('C'|'R', kind, ident, length, sha, blocks)
    ncmd = 0
    nrep = 0
    while pos < len(b) and ncmd < maxc:
        tag, _z, ln = struct.unpack_from('<IIQ', b, pos)
        body = pos + 16
        if tag in (2, 3):
            for e in entries(b, body + 8, body + ln):
                if e[0] == 11 and not (nowrites and (e[1] in (27, 38) if tag == 3 else e[1] == 30)):
                    ordinal = ncmd if tag == 3 else nrep
                    if ordinal < 4 or ordinal >= start:
                        items.append(('C' if tag == 3 else 'R',) + e[1:])
                    if tag == 3:
                        ncmd += 1
                    else:
                        nrep += 1
        pos = body + ln
    need = set()
    for it in items:
        if it[3] > 0:
            need.add(it[4])
        for at, blen, sha in it[5]:
            need.add(sha)
    found = {}
    with open(os.path.join(trace, 'blobs.bin'), 'rb') as f:
        f.seek(16)
        while len(found) < len(need):
            h = f.read(40)
            if len(h) < 40:
                break
            sha = h[:32]
            n, = struct.unpack_from('<Q', h, 32)
            if sha in need and sha not in found:
                found[sha] = f.read(n)
            else:
                f.seek(n, 1)
    with open(out, 'wb') as o:
        for typ, kind, ident, ln, sha, blocks in items:
            payload = found.get(sha, b'') if ln > 0 else b''
            if len(payload) != ln:
                raise SystemExit('missing payload')
            o.write(typ.encode() + struct.pack('<IQI', kind, ident, ln) + payload)
            if typ == 'C':
                o.write(struct.pack('<I', len(blocks)))
                for at, blen, bsha in blocks:
                    data = found.get(bsha, b'')
                    if len(data) != blen:
                        raise SystemExit('missing block')
                    o.write(struct.pack('<IQ', at, blen) + data)
    print(f'{ncmd} commands, {len(items)} items, {len(found)} blobs')

main()
