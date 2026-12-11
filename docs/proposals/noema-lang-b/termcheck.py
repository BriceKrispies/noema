#!/usr/bin/env python3
"""Reads .nm files with the Noema-language B operator table and reports size and parse results.

Checks only the term level (the Prolog-term grammar of docs/proposals/noema-lang-b.md section 3):
every clause must parse as one term under the fixed operator table. It does not elaborate terms
into store objects. Usage: termcheck.py FILE...
"""
import re, sys

OPS = {  # name: (priority, type)
    ':=': (1200, 'xfx'), ';': (1100, 'xfy'), '::': (1099, 'xfx'), '|': (1090, 'xfy'),
    '->': (1050, 'xfy'), ',': (1000, 'xfy'), '=>': (995, 'xfx'), 'or': (740, 'yfx'),
    '&': (730, 'xfy'), 'and': (720, 'yfx'),
    'is': (700, 'xfx'), '==': (700, 'xfx'), '\\==': (700, 'xfx'), '<': (700, 'xfx'),
    '=<': (700, 'xfx'), '>': (700, 'xfx'), '>=': (700, 'xfx'), '~~': (700, 'xfx'),
    '+': (500, 'yfx'), '-': (500, 'yfx'), '/\\': (500, 'yfx'), '\\/': (500, 'yfx'), 'xor': (500, 'yfx'),
    '*': (400, 'yfx'), '/': (400, 'yfx'), 'rem': (400, 'yfx'), '<<': (400, 'yfx'), '>>': (400, 'yfx'),
    ':': (200, 'xfy'), '@': (100, 'xfx'),
}
PREFIX = {k: (1150, 'fx') for k in ['type', 'effect', 'def', 'contract', 'property', 'note', 'command', 'module']}
PREFIX.update({'-': (200, 'fy'), '\\': (200, 'fy'), '\\+': (900, 'fy')})
SYM = '+-*/\\^<>=~:.?@#&$|;,'
TOK = re.compile(r'''
   (?P<ws>\s+)
 | (?P<str>"(?:[^"\\]|\\.)*")
 | (?P<rel>\$(?:'(?:[^'\\]|\\.)*'|[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*))
 | (?P<qatom>'(?:[^'\\]|\\.)*')
 | (?P<num>0x[0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)
 | (?P<var>[A-Z_][A-Za-z0-9_]*)
 | (?P<atom>[a-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*)
 | (?P<punct>[()\[\],|])
 | (?P<end>\.(?=\s|$))
 | (?P<sym>[+\-*/\\^<>=~:?@#&;]+)
''', re.X)

def lex(src):
    pos, out = 0, []
    while pos < len(src):
        m = TOK.match(src, pos)
        if not m:
            raise SyntaxError('lex error at %d: %r' % (pos, src[pos:pos+20]))
        pos = m.end()
        k = m.lastgroup
        if k == 'ws':
            continue
        out.append((k, m.group()))
    return out

class P:
    def __init__(self, toks): self.t, self.i = toks, 0
    def peek(self, d=0): return self.t[self.i + d] if self.i + d < len(self.t) else ('eof', '')
    def take(self): x = self.t[self.i]; self.i += 1; return x
    def expect(self, v):
        k, x = self.take()
        if x != v: raise SyntaxError('expected %r got %r' % (v, x))
    def is_infix(self, tok):
        k, x = tok
        if k in ('sym',) or (k == 'atom' and x in OPS) or (k == 'punct' and x in (',', '|')):
            return x in OPS
        return False
    def term(self, maxp):
        left, lp = self.primary(maxp)
        while True:
            tok = self.peek()
            if not self.is_infix(tok): break
            op = tok[1]; p, ty = OPS[op]
            if p > maxp: break
            la = p if ty.startswith('y') else p - 1
            ra = p if ty.endswith('y') else p - 1
            if lp > la: break
            self.take()
            right = self.term(ra)
            left, lp = (op, left, right), p
        return left
    def args(self):
        if self.peek()[1] == ')': self.take(); return []
        out = [self.term(999)]
        while self.peek()[1] == ',': self.take(); out.append(self.term(999))
        self.expect(')'); return out
    def primary(self, maxp):
        k, x = self.take()
        if k in ('num', 'str', 'var'): return (k, x), 0
        if k in ('atom', 'qatom', 'rel'):
            if k == 'atom' and x in PREFIX and self.peek()[1] != '(' and not self.is_infix(self.peek()) :
                p, ty = PREFIX[x]; a = self.term(p if ty == 'fy' else p - 1); return (x, a), p
            if self.peek()[1] == '(' and self.peek()[0] == 'punct': self.take(); return ('call', x, self.args()), 0
            return ('atom', x), 0
        if k == 'var' : return (k, x), 0
        if k == 'sym' and x in PREFIX:
            p, ty = PREFIX[x]
            if self.peek()[1] == '(' : pass
            a = self.term(p if ty == 'fy' else p - 1); return (x, a), p
        if k == 'punct' and x == '(':
            t = self.term(1200); self.expect(')'); return t, 0
        if k == 'punct' and x == '[':
            if self.peek()[1] == ']': self.take(); return ('list', []), 0
            xs = [self.term(999)]
            while self.peek()[1] == ',': self.take(); xs.append(self.term(999))
            self.expect(']'); return ('list', xs), 0
        raise SyntaxError('unexpected %r' % (x,))

def fix_var_functor(toks):
    """Capitalised word directly followed by '(' is a functor atom, not a variable."""
    out = []
    for i, (k, x) in enumerate(toks):
        if k == 'var' and i + 1 < len(toks) and toks[i + 1][1] == '(':
            k = 'atom'
        out.append((k, x))
    return out

def clauses(toks):
    cur = []
    for k, x in toks:
        if k == 'end':
            yield cur; cur = []
        else:
            cur.append((k, x))
    if cur: raise SyntaxError('missing final end dot')

def shape(t):
    if t[0] in ('type', 'def', 'contract', 'property', 'note', 'command', 'module', 'effect'): return t[0]
    if t[0] == ':=': return 'equation'
    if t[0] == 'call' and t[1] == 'evidence': return 'evidence'
    return 'other:' + str(t[0])

def main(files):
    tot = dict(bytes=0, lines=0, tokens=0, clauses=0)
    shapes = {}
    for f in files:
        src = open(f, encoding='utf-8').read()
        toks = fix_var_functor(lex(src))
        n = 0
        for c in clauses(toks):
            p = P(c); t = p.term(1200)
            if p.i != len(c): raise SyntaxError('%s: trailing tokens in clause %d: %r' % (f, n + 1, c[p.i:p.i+4]))
            n += 1; s = shape(t); shapes[s] = shapes.get(s, 0) + 1
        b = len(src.encode()); l = src.count('\n'); 
        print('%-20s clauses %3d  bytes %6d  lines %4d  tokens %5d' % (f, n, b, l, len(toks)))
        tot['bytes'] += b; tot['lines'] += l; tot['tokens'] += len(toks); tot['clauses'] += n
    print('total', tot); print('shapes', shapes)

if __name__ == '__main__':
    main(sys.argv[1:])
