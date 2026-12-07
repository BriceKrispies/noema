#!/usr/bin/env python3
"""Aggregates the `S rva rva ...` sample lines of dev_smoke's --profile output (WG-6448).

  devprofile.py EXE SAMPLES.txt [TOP]

Symbols come from the PE's COFF symbol table (a gcc-linked exe that is not stripped).  Prints, per symbol,
self samples (the instruction pointer) and inclusive samples (the symbol is anywhere in the sampled stack:
the instruction pointer or one of the return addresses found above the stack pointer).
"""
import struct, sys, bisect, collections, os, re

def load_symbols(path):
    b = open(path, 'rb').read()
    pe = struct.unpack_from('<I', b, 0x3c)[0]
    nsec, = struct.unpack_from('<H', b, pe + 6)
    symptr, nsym = struct.unpack_from('<II', b, pe + 12)
    optsz, = struct.unpack_from('<H', b, pe + 20)
    secs = []
    p = pe + 24 + optsz
    for i in range(nsec):
        va, = struct.unpack_from('<I', b, p + 12)
        secs.append(va)
        p += 40
    strtab = symptr + nsym * 18
    out = []
    i = 0
    while i < nsym:
        q = symptr + i * 18
        name = b[q:q + 8]
        if name[:4] == b'\0\0\0\0':
            off, = struct.unpack_from('<I', name, 4)
            e = b.index(b'\0', strtab + off)
            nm = b[strtab + off:e].decode('latin1')
        else:
            nm = name.split(b'\0')[0].decode('latin1')
        val, sec, typ, cls, aux = struct.unpack_from('<IhHBB', b, q + 8)
        if sec > 0 and cls in (2, 3) and (typ >> 4) == 2:
            out.append((secs[sec - 1] + val, nm))
        i += 1 + aux
    out.sort()
    return out

def load_names():
    """DEVNAMES=names.txt:smoke.c maps fd<f>/f<f> to the Noema definition: names.txt is NOEMA_EMIT_NAMES' output, the C text
    says which function is the entry of which global (`nrt_cloc(&gc<k>, <f>, ...)`)."""
    import os, re
    v = os.environ.get('DEVNAMES')
    if not v:
        return {}
    nf, cf = v.rsplit(':', 1)
    names = {}
    for line in open(nf, errors='replace'):
        k, _, n = line.rstrip('\n').partition(' ')
        if k.isdigit(): names[int(k)] = n
    out = {}
    for m in re.finditer(r'nrt_cloc\(\(\(uint8_t\*\)&gc(\d+)\), .*?\(\(uint8_t\*\)\((f\d+)\)\), .*?\(\(uint8_t\*\)\((f\w+)\)\)\)', open(cf, errors='replace').read()):
        k = int(m.group(1))
        if k in names:
            out[m.group(2)] = names[k]; out[m.group(3)] = names[k]
    return out

def main():
    syms = load_symbols(sys.argv[1])
    nmap = load_names()
    syms = [(a, nmap.get(n.split('.')[0], n)) for a, n in syms]
    addrs = [a for a, _ in syms]
    top = int(sys.argv[3]) if len(sys.argv) > 3 else 40
    def name(r):
        k = bisect.bisect_right(addrs, r) - 1
        return syms[k][1] if k >= 0 else '?'
    selfc = collections.Counter(); incl = collections.Counter(); n = 0
    for line in open(sys.argv[2], errors='replace'):
        if not line.startswith('S '):
            continue
        rs = []
        for x in line.split()[1:]:
            try: rs.append(int(x, 16))
            except ValueError: break
        if not rs:
            continue
        n += 1
        nm0 = name(rs[0]); nm_first = nm0
        if os.environ.get('DEVATTR') and not (nm0.startswith('lean.') or re.match(r'f\d+$', nm0) or re.match(r'fd\d+$', nm0)):
            # a runtime or library function: charged to the nearest generated function above it
            for r in rs[1:]:
                c = name(r)
                if c.startswith('lean.') or re.match(r'fd?\d+$', c):
                    nm0 = c + ' <- ' + (nm_first if os.environ.get('DEVATTR') == '2' else 'runtime')
                    break
        selfc[nm0] += 1
        for s in set(name(r) for r in rs):
            incl[s] += 1
    print('samples', n)
    print('--- self')
    for k, v in selfc.most_common(top):
        print('%6d %5.1f%%  %s' % (v, 100.0 * v / n, k))
    print('--- inclusive')
    for k, v in incl.most_common(top):
        print('%6d %5.1f%%  %s' % (v, 100.0 * v / n, k))

main()
