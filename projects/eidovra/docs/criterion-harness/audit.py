"""Static audit of rewritten criteria against the criterion-harness rules (WG-6982).

R1  harness-name: a name used in a formal block that is not defined anywhere and is applied to a fixture variable
    (a variable bound by `X is fixture.*`): no domain definition takes a fixture, so it is a harness helper by another name.
R4' guard-antecedent: the block calls cmd:<id> (directly or through fx.stroke / fx.preview) and also names one of that
    command's own decision-table guard predicates (the first column of a cmd:/qry: table). A mutant of the guard changes
    both sides, so the claim cannot fail on it.
G   generator / case type: gen.* or a *_case type still present.
Usage: python -I docs/criterion-harness/audit.py <translation dir> <spec file>...
"""
import json, re, sys, pathlib

PRIMS = {'array', 'f64', 'int', 'str', 'u8', 'u16', 'u32', 'u64', 'i32', 'i64', 'v3', 'bytes', 'map', 'set', 'option', 'limit'}


def defined_names(tr):
    names = set()
    for p in pathlib.Path(tr, 'nl').rglob('*.nl'):
        for m in re.finditer(r'^def (\S+) ::', p.read_text(encoding='utf-8'), re.M):
            names.add(m.group(1).lstrip('$'))
    return names

def table_guards(spec_text):
    guards = {}
    for m in re.finditer(r'^#{2,4} (cmd|qry):(\S+)[^\n]*\n(.*?)(?=^#{2,4} |\Z)', spec_text, re.M | re.S):
        cid = m.group(2).strip('`')
        for row in re.finditer(r'^\| *\d+ *\| *`([^`]*)`', m.group(3), re.M):
            for g in re.findall(r'\b([a-z_]+\.[a-z_.]+)\(', row.group(1)):
                guards.setdefault(cid, set()).add(g)
    return guards

def blocks(text):
    for m in re.finditer(r'#### ((?:AC|INV)-[A-Z]+-[\d.]+)[^\n]*\n(.*?)```formal\n(.*?)```', text, re.S):
        yield m.group(1), m.group(3)

def main():
    tr, files = sys.argv[1], sys.argv[2:]
    defs = defined_names(tr)
    alltext = ''.join(p.read_text(encoding='utf-8') for p in pathlib.Path('spec').rglob('*.md'))
    guards = table_guards(alltext)
    out = []
    for f in files:
        for cid, b in blocks(pathlib.Path(f).read_text(encoding='utf-8')):
            fixvars = set(re.findall(r'\b([A-Z]\w*) is fixture\.', b))
            finds = []
            for m in re.finditer(r'\b([a-z_]+(?:\.[a-z_0-9]+)+)\(([^()]*)', b):
                name, args = m.group(1), m.group(2)
                if name in defs or name.startswith(('fx.', 'obs.', 'fixture.', 'oracle.')):
                    continue
                first = [a.strip() for a in args.split(',')]
                if fixvars & set(first):
                    finds.append(('R1', name))
            called = set(re.findall(r'cmd:([a-z_.]+?)(?:\.result)?\(', b))
            if re.search(r'fx\.stroke(_receipt)?\(', b): called.add('draw.stroke')
            if re.search(r'fx\.preview\(', b): called.add('draw.preview')
            for c in called:
                for g in guards.get(c, ()):
                    if g.split('.')[0] in PRIMS:
                        continue
                    if re.search(r'\b' + re.escape(g) + r'\(', b):
                        finds.append(("R4'", g))
            for g in re.findall(r'\bgen\.\w+|\b\w+_case\b', b):
                finds.append(('G', g))
            for kind, name in sorted(set(finds)):
                out.append((f, cid, kind, name))
    for r in out:
        print('\t'.join(r))

if __name__ == '__main__':
    main()
