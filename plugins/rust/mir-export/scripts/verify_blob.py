#!/usr/bin/env python3
"""Reference decoder for NMRX v2 (FORMAT.md). Strict: refuses non-canonical LEB128, out-of-range
indices, trailing bytes. Prints counts. Usage: verify_blob.py file.nmrx..."""
import sys

class Bad(Exception): pass

class R:
    def __init__(s, b): s.b, s.i = b, 0
    def u8(s):
        if s.i >= len(s.b): raise Bad("eof")
        v = s.b[s.i]; s.i += 1; return v
    def bool(s):
        v = s.u8()
        if v > 1: raise Bad("bool")
        return v == 1
    def u(s):
        v = 0; sh = 0; start = s.i
        while True:
            c = s.u8(); v |= (c & 0x7f) << sh; sh += 7
            if not c & 0x80:
                if c == 0 and s.i - start > 1: raise Bad("non-canonical LEB128")
                return v
    def raw(s, n):
        if s.i + n > len(s.b): raise Bad("eof")
        v = s.b[s.i:s.i+n]; s.i += n; return v

def verify(path):
    r = R(open(path, "rb").read())
    if r.raw(4) != b"NMRX": raise Bad("magic")
    if r.u8() != 5: raise Bad("version")
    cname, ctype, ed = r.u(), r.u(), r.u()
    r.u8()  # overflow checks
    st = {}
    n_str = r.u(); strs = []
    for _ in range(n_str):
        n = r.u(); strs.append(r.raw(n).decode("utf-8"))
    S = lambda: chk("str", r.u(), n_str)
    def chk(what, v, n):
        if v >= n: raise Bad("%s index %d >= %d at byte %d" % (what, v, n, r.i))
        return v
    for x in (cname, ctype, ed): chk("str", x, n_str)
    n_span = r.u()
    for _ in range(n_span):
        S(); r.u(); r.u(); r.u(); r.u()
    n_def = r.u()
    for _ in range(n_def):
        k = r.u8(); c = r.u8()
        if c > 4: raise Bad("class")
        S(); S(); S()
    D = lambda: chk("def", r.u(), n_def)
    SP = lambda: chk("span", r.u(), n_span)
    n_ty = r.u(); n_const_holder = [0]
    # types and consts reference each other; tables are validated after both counts are known.
    # Types come first in the stream and may reference consts, so decode with deferred checks.
    pend_ty, pend_const = [], []
    def ty_ref(allow_future=True):
        v = r.u(); pend_ty.append((v, r.i)); return v
    def const_ref():
        v = r.u(); pend_const.append((v, r.i)); return v
    def args():
        for _ in range(r.u()):
            t = r.u8()
            if t == 0: pass
            elif t == 1: ty_ref()
            elif t == 2: const_ref()
            else: raise Bad("generic arg tag")
    def term():
        t = r.u8()
        if t == 1: ty_ref()
        elif t == 2: const_ref()
        else: raise Bad("term tag")
    for ti in range(n_ty):
        t = r.u8()
        if t in (0, 1, 7, 15, 21, 25, 26, 27, 28): pass
        elif t in (2, 3, 4): r.u8()
        elif t in (5, 13, 17, 18, 19, 20): D(); args()
        elif t == 6: D()
        elif t == 8: ty_ref(); const_ref()
        elif t in (9, 10): ty_ref()
        elif t in (11, 12): r.u8(); ty_ref()
        elif t == 14:
            r.u8(); r.u8(); S()
            for _ in range(r.u()): ty_ref()
        elif t == 16:
            for _ in range(r.u()):
                p = r.u8()
                if p == 0: D(); args()
                elif p == 1: D(); args(); term()
                elif p == 2: D()
                else: raise Bad("dyn pred")
        elif t == 22:
            for _ in range(r.u()): ty_ref()
        elif t == 23: r.u8(); D(); args()
        elif t == 24: r.u(); S()
        else: raise Bad("type tag %d" % t)
    n_const = r.u()
    def valtree():
        t = r.u8()
        if t == 0: r.u8(); r.u()
        elif t == 1:
            for _ in range(r.u()): const_ref()
        elif t == 2: pass
        else: raise Bad("valtree tag")
    for _ in range(n_const):
        t = r.u8()
        if t == 0: ty_ref(); valtree()
        elif t == 1: r.u(); S()
        elif t == 2: D(); args()
        elif 3 <= t <= 7: pass
        else: raise Bad("const tag")
    n_alloc = r.u()
    A = lambda: chk("alloc", r.u(), n_alloc)
    pend_alloc = []
    for ai in range(n_alloc):
        t = r.u8()
        if t == 0:
            r.u8(); r.u(); n = r.u(); r.raw(n)
            for _ in range(r.u()): r.u(); r.u()   # uninitialised runs (start, length)
            for _ in range(r.u()):                # relocations (offset, earlier alloc index)
                r.u(); v = r.u()
                if v >= ai: raise Bad("relocation must point at an earlier alloc")
        elif t == 1: D(); r.u8()
        elif t == 2: D(); args()
        elif t == 3: ty_ref()
        elif t == 4: pass
        elif t == 9: pass
        else: raise Bad("alloc tag")
    for v, at in pend_ty: chk("type", v, n_ty)
    for v, at in pend_const: chk("const", v, n_const)
    TY = lambda: chk("type", r.u(), n_ty)
    K = lambda: chk("const", r.u(), n_const)
    def gargs():
        for _ in range(r.u()):
            t = r.u8()
            if t == 1: TY()
            elif t == 2: K()
            elif t != 0: raise Bad("garg")
    def gterm():
        t = r.u8()
        if t == 1: TY()
        elif t == 2: K()
        else: raise Bad("term")
    def sigr():
        n_ty_ = r.u()
        for _ in range(n_ty_): TY()
        if r.u() != n_ty_: raise Bad("region lists")
        for _ in range(n_ty_):
            for _ in range(r.u()): r.u()
    def generics():
        r.u(); 
        for _ in range(r.u()):
            k = r.u8()
            if k == 1: r.bool(); r.bool()
            elif k == 2: r.bool()
            elif k != 0: raise Bad("param kind")
            r.u(); S()
        for _ in range(r.u()):
            t = r.u8()
            if t == 0: r.u8(); D(); gargs()
            elif t == 1: D(); gargs(); gterm()
            elif t == 3: TY()
            elif t == 2: r.u(); r.u()
            elif t in (4, 5, 6, 7, 8): pass
            else: raise Bad("clause")
    counts = {}
    # sections
    n = r.u(); counts["adts"] = n
    for _ in range(n):
        D(); r.u8(); r.u8(); generics(); SP()
        for _ in range(r.u()):
            S(); r.u8()
            if r.u8(): r.u()
            for _ in range(r.u()): S(); r.u8(); TY()
    n = r.u(); counts["impls"] = n
    for _ in range(n):
        D(); generics(); TY()
        if r.u8():
            D(); gargs(); r.u8(); r.u8()
        for _ in range(r.u()):
            D()
            if r.u8(): D()
            if r.u8(): TY()
    n = r.u(); counts["traits"] = n
    for _ in range(n):
        D(); generics(); r.u8(); r.u8(); r.u8()
        for _ in range(r.u()): D(); r.bool()
    n = r.u(); counts["aliases"] = n
    for _ in range(n): D(); TY()
    n = r.u(); counts["foreign"] = n
    for _ in range(n): D()
    nb = r.u(); counts["bodies"] = nb
    stm = term_ = 0
    def place(nloc):
        l = r.u()
        if l >= nloc: raise Bad("local %d >= %d" % (l, nloc))
        for _ in range(r.u()):
            t = r.u8()
            if t == 0: pass
            elif t == 1: r.u(); TY()
            elif t == 2:
                if r.u() >= nloc: raise Bad("index local")
            elif t == 3: r.u(); r.u(); r.bool()
            elif t == 4: r.u(); r.u(); r.bool()
            elif t == 5: r.u()
            elif t in (6, 7): TY()
            else: raise Bad("proj tag")
    def cval():
        t = r.u8()
        if t == 0: r.u8(); r.u()
        elif t == 1: A(); r.u()
        elif t == 2: pass
        elif t == 3: A(); r.u()
        elif t == 4: A(); r.u()
        else: raise Bad("constvalue")
    def operand(nl):
        t = r.u8()
        if t in (0, 1): place(nl)
        elif t == 2:
            k = r.u8()
            if k == 0: TY(); K()
            elif k == 1:
                TY(); D(); gargs()
                if r.u8(): r.u()
            elif k == 2: TY(); cval()
            else: raise Bad("constop")
        elif t == 3:
            if r.u8() > 2: raise Bad("rtc")
        else: raise Bad("operand tag")
    def rvalue(nl):
        t = r.u8()
        if t == 0: operand(nl)
        elif t == 1: operand(nl); K()
        elif t == 2: r.u8(); place(nl)
        elif t == 3: D()
        elif t == 4: r.u8(); place(nl)
        elif t == 5:
            k = r.u8()
            if k == 2: r.u8(); r.u8()
            elif k > 10: raise Bad("cast")
            operand(nl); TY()
        elif t == 6: r.u8(); operand(nl); operand(nl)
        elif t == 7: r.u8(); operand(nl)
        elif t == 8: place(nl)
        elif t == 9:
            k = r.u8()
            if k == 0: TY()
            elif k == 1: pass
            elif k == 2:
                D(); r.u(); gargs()
                if r.u8(): r.u()
            elif k in (3, 4, 5): D(); gargs()
            elif k == 6: TY(); r.u8()
            else: raise Bad("agg")
            for _ in range(r.u()): operand(nl)
        elif t == 10: place(nl)
        elif t == 11: operand(nl); TY()
        else: raise Bad("rvalue tag")
    def unwind(nb_):
        t = r.u8()
        if t == 2: r.u8()
        elif t == 3:
            if r.u() >= nb_: raise Bad("cleanup block")
        elif t > 3: raise Bad("unwind")
    def body_core():
        nonlocal stm, term_
        nargs = r.u(); nl = r.u()
        for _ in range(nl): TY(); r.u8(); SP()
        for _ in range(r.u()):
            S(); SP()
            if r.u8() == 0: place(nl)
        nblk = r.u()
        B = lambda: chk("block", r.u(), nblk)
        for _ in range(nblk):
            r.bool()
            for _ in range(r.u()):
                stm += 1; SP()
                t = r.u8()
                if t == 0: place(nl); rvalue(nl)
                elif t == 1: r.u8(); place(nl)
                elif t == 2: place(nl); r.u()
                elif t in (3, 4):
                    if r.u() >= nl: raise Bad("storage local")
                elif t == 5: r.u8(); place(nl)
                elif t == 6: place(nl)
                elif t == 7: place(nl); r.u8()
                elif t in (8, 11, 12): pass
                elif t == 9: operand(nl)
                elif t == 10: operand(nl); operand(nl); operand(nl)
                elif t == 13: place(nl); r.u8()
                else: raise Bad("stmt tag %d" % t)
            term_ += 1; SP()
            t = r.u8()
            if t == 0: B()
            elif t == 1:
                operand(nl)
                for _ in range(r.u()): r.u(); B()
                B()
            elif t in (2, 4, 5, 10, 11): pass
            elif t == 3: r.u8()
            elif t == 6: place(nl); B(); unwind(nblk); r.bool()
            elif t in (7, 8):
                operand(nl)
                for _ in range(r.u()): operand(nl)
                if t == 7:
                    place(nl)
                    if r.u8(): B()
                    unwind(nblk); r.u8()
                k = r.u8()
                if k in (1, 3, 4): D(); gargs()
                elif k == 2: D(); r.u(); gargs()
                elif k == 5: r.u8(); D(); gargs()
                elif k in (0, 6, 7): pass
                else: raise Bad("resolution")
            elif t == 9:
                operand(nl); r.bool(); c = r.u8()
                if c == 1: r.u8(); operand(nl); operand(nl)
                elif c == 0 or c == 8: operand(nl); operand(nl)
                elif c in (2, 3, 4, 10): operand(nl)
                B(); unwind(nblk)
            elif t == 12: B(); B()
            elif t == 13: B(); unwind(nblk)
            elif t == 14:
                r.u()
                for _ in range(r.u()): B()
                unwind(nblk)
            else: raise Bad("term tag %d" % t)
    for _ in range(nb):
        D(); r.u8()
        if r.u8():
            r.u8(); r.u8(); S()
            sigr()
        generics(); SP()
        body_core()
    np = r.u(); counts["promoted"] = np
    for _ in range(np):
        D(); r.u(); body_core()
    nc = r.u(); counts["callees"] = nc
    for _ in range(nc):
        D()
        if r.u8():
            r.u8(); r.u8(); S()
            sigr()
        generics()
    ni = r.u(); counts["instances"] = ni
    for _ in range(ni):
        D(); gargs()
        if r.u8():
            r.u8(); r.u8(); S()
            sigr()
        SP()
        body_core()
    na = r.u(); counts["adt_projections"] = na
    for _ in range(na):
        TY()
        for _ in range(r.u()):
            TY()
    if r.i != len(r.b): raise Bad("trailing bytes: %d of %d" % (r.i, len(r.b)))
    return dict(bytes=len(r.b), strings=n_str, spans=n_span, defs=n_def, types=n_ty, consts=n_const, allocs=n_alloc, statements=stm, terminators=term_, **counts)

if __name__ == "__main__":
    bad = 0
    for p in sys.argv[1:]:
        try:
            print(p, verify(p))
        except Bad as e:
            bad += 1; print(p, "REFUSED:", e)
    sys.exit(1 if bad else 0)
