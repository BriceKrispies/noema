"""Layer-1 and layer-2 export of the corpus Python files (WG-6551).

Run by the pinned CPython 3.10.6 as `python -I export.py ROOT OUT`, under the sandbox. For every `*.py` file under
ROOT (sorted by its relative path, forward slashes) it writes the AST of the file and the code object of its module
(recursively, every nested code object in the constants) into a bundle `PYXB` at OUT. The encoding is documented in
plugins/python/FORMAT.md and decoded and re-encoded byte for byte by the Lean side (PythonPlugin.Blob).

Standard library only: `ast`, `os`, `sys`, and the builtins. No path, time or host name is written; file names
are the relative paths, and code objects are compiled under those relative names, so two exports of one tree are
identical bytes.
"""

import ast
import os
import sys

FORMAT_VERSION = 1
PYTHON_VERSION = "3.10.6"


def leb(n):
    if n < 0:
        raise ValueError("negative length")
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def put_bytes(data):
    return leb(len(data)) + data


def put_str(text):
    return put_bytes(text.encode("utf-8"))


TAG_NONE, TAG_FALSE, TAG_TRUE, TAG_ELLIPSIS, TAG_INT, TAG_FLOAT, TAG_COMPLEX = 0, 1, 2, 3, 4, 5, 6
TAG_STR, TAG_BYTES, TAG_TUPLE, TAG_LIST, TAG_FROZENSET, TAG_NODE, TAG_CODE = 7, 8, 9, 10, 11, 12, 13

CODE_FIELDS = (
    "co_argcount", "co_posonlyargcount", "co_kwonlyargcount", "co_nlocals", "co_stacksize", "co_flags",
)


def encode(v):
    if v is None:
        return bytes([TAG_NONE])
    if v is False:
        return bytes([TAG_FALSE])
    if v is True:
        return bytes([TAG_TRUE])
    if v is Ellipsis:
        return bytes([TAG_ELLIPSIS])
    if isinstance(v, int):
        mag = abs(v)
        body = mag.to_bytes((mag.bit_length() + 7) // 8, "big") if mag else b""
        return bytes([TAG_INT, 1 if v < 0 else 0]) + put_bytes(body)
    if isinstance(v, float):
        return bytes([TAG_FLOAT]) + put_str(repr(v))
    if isinstance(v, complex):
        return bytes([TAG_COMPLEX]) + put_str(repr(v))
    if isinstance(v, str):
        return bytes([TAG_STR]) + put_str(v)
    if isinstance(v, bytes):
        return bytes([TAG_BYTES]) + put_bytes(v)
    if isinstance(v, tuple):
        return bytes([TAG_TUPLE]) + leb(len(v)) + b"".join(encode(x) for x in v)
    if isinstance(v, list):
        return bytes([TAG_LIST]) + leb(len(v)) + b"".join(encode(x) for x in v)
    if isinstance(v, frozenset):
        items = sorted(encode(x) for x in v)
        return bytes([TAG_FROZENSET]) + leb(len(items)) + b"".join(items)
    if isinstance(v, ast.AST):
        cls = type(v).__name__
        out = bytearray([TAG_NODE]) + put_str(cls)
        fields = getattr(v, "_fields", ())
        out += leb(len(fields))
        for name in fields:
            out += put_str(name) + encode(getattr(v, name, None))
        attrs = getattr(v, "_attributes", ())
        out += leb(len(attrs))
        for name in attrs:
            out += put_str(name) + encode(getattr(v, name, None))
        return bytes(out)
    if type(v).__name__ == "code":
        out = bytearray([TAG_CODE])
        for name in CODE_FIELDS:
            out += encode(getattr(v, name))
        out += encode(v.co_code)
        out += encode(v.co_consts)
        out += encode(v.co_names)
        out += encode(v.co_varnames)
        out += encode(v.co_freevars)
        out += encode(v.co_cellvars)
        out += encode(v.co_filename)
        out += encode(v.co_name)
        out += encode(v.co_firstlineno)
        out += encode(v.co_lnotab)
        out += encode(v.co_linetable)
        return bytes(out)
    raise TypeError("unexported constant type: " + type(v).__name__)


def blob(relpath, source):
    tree = compile(source, relpath, "exec", ast.PyCF_ONLY_AST, dont_inherit=True)
    code = compile(source, relpath, "exec", 0, dont_inherit=True)
    out = bytearray(b"PYX1")
    out += leb(FORMAT_VERSION)
    out += put_str(PYTHON_VERSION)
    out += put_str(relpath)
    out += leb(len(source))
    out += encode(tree)
    out += encode(code)
    return bytes(out)


def compiler_response(relpath, source):
    """Return the sandbox exit status and a single ASCII payload.

    A traceback contains the private staging path. Keep only facts about the
    failure and its position in the input or exported value. Never substitute
    characters into a Python constant that PYX1 cannot represent.
    """
    try:
        return 0, blob(relpath, source).hex()
    except UnicodeEncodeError as exc:
        point = ord(exc.object[exc.start])
        return 2, f"UnicodeEncodeError: PYX1 cannot encode U+{point:04X} at string index {exc.start} as UTF-8"
    except SyntaxError as exc:
        return 2, f"{type(exc).__name__} at line {exc.lineno or 0}, column {exc.offset or 0}"
    except Exception as exc:
        return 2, type(exc).__name__


def discover(root):
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d != "__pycache__")
        for name in filenames:
            if name.endswith(".py"):
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, root).replace(os.sep, "/")
                found.append(rel)
    return sorted(found, key=lambda p: p.encode("utf-8"))


def main(argv):
    if len(argv) != 3:
        sys.stderr.write("usage: export.py ROOT OUT\n")
        return 2
    root, out = argv[1], argv[2]
    rels = discover(root)
    entries = []
    for rel in rels:
        with open(os.path.join(root, *rel.split("/")), "rb") as f:
            source = f.read()
        entries.append((rel.encode("utf-8"), blob(rel, source)))
    bundle = bytearray(b"PYXB") + leb(FORMAT_VERSION) + leb(len(entries))
    for path, data in entries:
        bundle += put_bytes(path) + put_bytes(data)
    with open(out, "wb") as f:
        f.write(bytes(bundle))
    sys.stdout.write("exported %d files, %d bytes\n" % (len(entries), len(bundle)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
