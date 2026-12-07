"""A small S-expression reader and printer for the model files (tools on the models: lifting, listing)."""
BS = chr(92)


def read_all(s):
    i = 0
    n = len(s)
    out = []

    def skip():
        nonlocal i
        while i < n:
            if s[i] in ' \t\r\n':
                i += 1
            elif s[i] == ';':
                while i < n and s[i] != '\n':
                    i += 1
            else:
                break

    def rd():
        nonlocal i
        skip()
        c = s[i]
        if c in '([':
            i += 1
            l = []
            while True:
                skip()
                if s[i] in ')]':
                    i += 1
                    return l
                l.append(rd())
        if c == '"':
            j = i + 1
            while s[j] != '"':
                if s[j] == BS:
                    j += 1
                j += 1
            r = Str(s[i:j + 1])
            i = j + 1
            return r
        j = i
        while j < n and s[j] not in ' \t\r\n()[]':
            j += 1
        r = s[i:j]
        i = j
        return r

    while True:
        skip()
        if i >= n:
            break
        out.append(rd())
    return out


class Str(str):
    """A string literal, kept with its quotes."""


def show(x):
    if isinstance(x, list):
        return '(' + ' '.join(show(y) for y in x) + ')'
    return str(x)
