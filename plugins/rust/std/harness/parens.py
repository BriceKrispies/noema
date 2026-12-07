"""Reports the top-level model forms whose parentheses do not balance."""
import sys

for fn in sys.argv[1:]:
    s = open(fn, encoding='utf-8').read()
    depth = 0
    i = 0
    line = 1
    start = None
    while i < len(s):
        c = s[i]
        if c == '\n':
            line += 1
            if depth > 0 and s[i + 1:i + 2] == '(':
                print(fn, 'form starting at line', start, 'is unclosed at line', line)
                depth = 0
        if c == ';':
            while i < len(s) and s[i] != '\n':
                i += 1
            continue
        if c == '"':
            i += 1
            while s[i] != '"':
                if s[i] == '\\':
                    i += 1
                i += 1
        elif c in '([':
            if depth == 0:
                start = line
            depth += 1
        elif c in ')]':
            depth -= 1
            if depth < 0:
                print(fn, 'extra close at line', line)
                depth = 0
        i += 1
    if depth:
        print(fn, 'EOF unclosed from', start)
