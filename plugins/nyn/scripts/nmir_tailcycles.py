"""Measures the tail-call structure of an NMIR v1 file (docs/nmir.md of nyn, WG-6270).

Usage: python -I plugins/nyn/scripts/nmir_tailcycles.py <file.nmir>

Decodes the file (a reader of the format in nyn's docs/nmir.md, following its primitive
encodings and validation rules for the fields used here) and reports, over the emitted
instructions of each block (those before the terminator's position):

* the opcode names 34..50 and how many functions use each of 34..48 (vectors), 49 (tail-call)
  and 50 (incoming-address);
* the tail-call graph (a tail call is a `tail-call` instruction; its callee is the defined
  function of the symbol it names) and its strongly connected components with a cycle;
* whether any tail call leaves its component, and whether the tail_cycle flag (bit 3) agrees
  with the components;
* return forms per component, the incoming-address immediates, the tail reserves of the
  members and the reserve of every call signature at a member call site.
"""
import collections
import re
import sys


class Reader:
    def __init__(self, data):
        self.d = data
        self.p = 0

    def byte(self):
        b = self.d[self.p]
        self.p += 1
        return b

    def num(self):
        result = 0
        shift = 0
        while True:
            b = self.byte()
            result |= (b & 0x7F) << shift
            if b & 0x80 == 0:
                if b == 0 and shift > 0:
                    raise ValueError("non-shortest LEB128")
                return result
            shift += 7

    def opt(self):
        n = self.num()
        return None if n == 0 else n - 1

    def flag(self):
        b = self.byte()
        if b not in (0, 1):
            raise ValueError("flag")
        return b == 1

    def signed(self):
        b = self.d[self.p:self.p + 16]
        self.p += 16
        return int.from_bytes(b, "little", signed=True)

    def blob(self):
        n = self.num()
        b = self.d[self.p:self.p + n]
        self.p += n
        return b

    def text(self):
        return self.blob().decode("utf-8")

    def lst(self, f):
        return [f() for _ in range(self.num())]

    def fixed(self, n, f):
        return [f() for _ in range(n)]

    def regs(self):
        return self.lst(self.num)


def decode(path):
    r = Reader(open(path, "rb").read())
    if r.d[0:4] != b"NMIR":
        raise ValueError("not an NMIR file")
    r.p = 4
    m = {}
    m["version"] = r.num()
    m["producer"] = r.text()
    m["max_operands"] = r.num()
    m["max_targets"] = r.num()
    m["vocabulary"] = r.lst(lambda: (r.text(), r.lst(r.text)))
    m["forms"] = r.lst(r.text)
    m["reprs"] = r.lst(lambda: (r.num(), r.num(), r.num(), r.num()))

    def symbol():
        return dict(name=r.text(), kind=r.num(), provenance=r.num(), trap=r.num(),
                    returns=r.num(), shares=r.flag(), data=r.opt())

    def static():
        return dict(bytes=r.blob(), align=r.num(), mut=r.num(),
                    pointers=r.lst(lambda: (r.num(), r.num())))

    def stack():
        return dict(size=r.num(), align=r.num(), taken=r.flag())

    def inst():
        return dict(op=r.num(), dest=r.opt(), operands=r.fixed(m["max_operands"], r.opt),
                    imm=r.signed(), access=r.opt(), symbol=r.opt(), stack=r.opt(),
                    signature=r.opt(), args=r.regs(), aux=r.num(), variable=r.opt(),
                    inline_site=r.opt())

    def term():
        return dict(kind=r.num(), cond=r.opt(), value=r.opt(),
                    targets=r.fixed(m["max_targets"], r.opt),
                    target_args=r.fixed(m["max_targets"], r.regs),
                    default=r.opt(), default_args=r.regs(),
                    cases=r.lst(lambda: (r.signed(), r.num(), r.regs())), aux=r.num())

    def block():
        b = dict(params=r.regs(), start=r.num(), count=r.num())
        if r.num() == 0:
            b["position"], b["term"] = None, None
        else:
            b["position"] = r.num()
            b["term"] = term()
        return b

    def function():
        return dict(symbol=r.text(), written=r.text(), span=r.text(), roots=r.lst(r.text),
                    flags=r.num(), arguments=r.num(), memory=r.num(), target=r.num(),
                    convention=r.num(), returns=r.num(), tail_reserve=r.num(),
                    parameters=r.regs(), blobs=r.lst(lambda: (r.num(), r.text())),
                    symbols=r.lst(symbol), statics=r.lst(static), registers=r.regs(),
                    stack=r.lst(stack), signatures=r.regs(), instructions=r.lst(inst),
                    entry=r.num(), blocks=r.lst(block))

    m["functions"] = r.lst(function)
    m["kernels"] = r.lst(lambda: (r.text(), r.blob()))
    m["externals"] = r.lst(r.text)
    if r.p != len(r.d):
        raise ValueError("trailing bytes")
    return m


def emitted(f):
    """(instruction, block) for every instruction the back end emits."""
    for b in f["blocks"]:
        run = f["instructions"][b["start"]:b["start"] + b["count"]]
        pos = b["position"] if b["position"] is not None else len(run)
        for i in run[:pos]:
            yield i, b


def reserve_of(form):
    mm = re.search(r"aggregate_bytes: (\d+)", form)
    return int(mm.group(1)) if mm else None


def main(path):
    m = decode(path)
    funcs = m["functions"]
    forms = m["forms"]
    ops = dict(m["vocabulary"])["opcode"]
    by_sym = {f["symbol"]: i for i, f in enumerate(funcs)}
    print("producer", m["producer"], "functions", len(funcs), "emitted instructions",
          sum(1 for f in funcs for _ in emitted(f)))
    print("opcodes 34..50:", ", ".join("%d %s" % (i, ops[i]) for i in range(34, 51)))

    vec_users = collections.defaultdict(set)
    tail_fns, inc_fns, inc_imm = set(), set(), []
    edges = []  # (caller, callee or None, returned-directly)
    for idx, f in enumerate(funcs):
        for i, b in emitted(f):
            if 34 <= i["op"] <= 48:
                vec_users[i["op"]].add(idx)
            if i["op"] == 49:
                tail_fns.add(idx)
                callee = None
                if i["symbol"] is not None:
                    callee = by_sym.get(f["symbols"][i["symbol"]]["name"])
                t = b["term"]
                direct = bool(t and t["kind"] == 3 and t["value"] == i["dest"])
                edges.append((idx, callee, direct))
            if i["op"] == 50:
                inc_fns.add(idx)
                inc_imm.append(i["imm"])
    print("vector opcodes 34..48 used by functions:", sum(len(v) for v in vec_users.values()))
    print("functions with tail-call (49):", len(tail_fns), " with incoming-address (50):", len(inc_fns))
    print("tail-call sites:", len(edges), " callee undefined:", sum(1 for e in edges if e[1] is None),
          " returned directly by their block:", sum(1 for e in edges if e[2]))

    # strongly connected components of the tail-call graph (Tarjan, iterative)
    graph = collections.defaultdict(set)
    for c, d, _ in edges:
        if d is not None:
            graph[c].add(d)
    index, low, on, stack, comps, counter = {}, {}, set(), [], [], [0]

    def strong(v0):
        work = [(v0, iter(sorted(graph[v0])))]
        index[v0] = low[v0] = counter[0]
        counter[0] += 1
        stack.append(v0)
        on.add(v0)
        while work:
            v, it = work[-1]
            advanced = False
            for w in it:
                if w not in index:
                    index[w] = low[w] = counter[0]
                    counter[0] += 1
                    stack.append(w)
                    on.add(w)
                    work.append((w, iter(sorted(graph[w]))))
                    advanced = True
                    break
                if w in on:
                    low[v] = min(low[v], index[w])
            if advanced:
                continue
            work.pop()
            if work:
                low[work[-1][0]] = min(low[work[-1][0]], low[v])
            if low[v] == index[v]:
                comp = []
                while True:
                    w = stack.pop()
                    on.discard(w)
                    comp.append(w)
                    if w == v:
                        break
                comps.append(comp)

    for v in sorted(graph):
        if v not in index:
            strong(v)
    cyclic = [c for c in comps if len(c) > 1 or c[0] in graph[c[0]]]
    members = set(v for c in cyclic for v in c)
    comp_of = {v: k for k, c in enumerate(comps) for v in c}
    print("tail-call cycles (components with a cycle):", len(cyclic), " sizes:",
          sorted((len(c) for c in cyclic), reverse=True))
    print("functions in cycles:", len(members))
    crossing = [(c, d) for c, d, _ in edges if d is not None and comp_of[c] != comp_of[d]]
    print("tail-call edges leaving their component:", len(crossing))
    print("tail-call edges with an undefined callee:", sum(1 for c, d, _ in edges if d is None))
    print("tail-call edges from outside the cycles:", sum(1 for c, _, _ in edges if c not in members))
    flagged = set(i for i, f in enumerate(funcs) if f["flags"] & 8)
    print("tail_cycle flag agrees with the components:", flagged == members,
          "(flagged %d, in cycles %d)" % (len(flagged), len(members)))
    print("cycles whose members return different forms:",
          sum(1 for c in cyclic if len(set(funcs[v]["returns"] for v in c)) > 1))
    print("incoming-address immediates (count, distinct values, max):", len(inc_imm),
          len(set(inc_imm)), max(inc_imm) if inc_imm else None)
    print("incoming-address users outside the cycles:", len(inc_fns - members))

    # reserves: the declared tail reserve of each member, and the reserve of call signatures
    # at member call sites (nyn sizes the callee area as the larger of the two)
    decl = {v: reserve_of(forms[funcs[v]["tail_reserve"]]) for v in members}
    over = 0
    for f in funcs:
        for b in f["blocks"]:
            run = f["instructions"][b["start"]:b["start"] + b["count"]]
            pos = b["position"] if b["position"] is not None else len(run)
            for i in run[:pos]:
                if i["op"] in (29, 49) and i["symbol"] is not None and i["signature"] is not None:
                    v = by_sym.get(f["symbols"][i["symbol"]]["name"])
                    if v in decl:
                        sr = reserve_of(forms[f["signatures"][i["signature"]]]) or 0
                        if sr > (decl[v] or 0):
                            over += 1
    print("member tail reserves (bytes, count):", sorted(collections.Counter(decl.values()).items(), reverse=True)[:6])
    print("call sites into members whose signature reserve exceeds the callee's:", over)


if __name__ == "__main__":
    main(sys.argv[1])
