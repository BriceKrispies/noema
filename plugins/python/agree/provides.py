"""What the pinned interpreter provides, for the census (WG-6551).

Run by the pinned CPython 3.10.6 as `python -I provides.py OUT MODULE...`, under the sandbox.  Writes OUT, one fact per
line, tab separated, in a fixed order:

    builtins TAB NAME                       every name of the `builtins` module
    module TAB NAME TAB KIND TAB NEEDS      KIND is built-in, python, extension, package or unavailable (with the
                                            import error); NEEDS lists the C modules the import pulled in, each as
                                            NAME(built-in) or NAME(extension), comma separated, or `-`

`_csv` is the case that prompted it: it is not a file of this install's DLLs directory, because this CPython links it into
python310.dll, so `csv` imports without any extension file.
"""

import builtins
import importlib
import sys


def origin_kind(mod):
    spec = getattr(mod, "__spec__", None)
    origin = getattr(spec, "origin", None) if spec is not None else None
    if origin == "built-in" or mod.__name__ in sys.builtin_module_names:
        return "built-in"
    if origin and origin.endswith(".pyd"):
        return "extension"
    if spec is not None and spec.submodule_search_locations is not None:
        return "package"
    if origin:
        return "python"
    return "unknown"


def main(argv):
    out = argv[1]
    lines = ["builtins\t%s\n" % n for n in sorted(dir(builtins))]
    for name in sorted(set(argv[2:])):
        before = set(sys.modules)
        try:
            mod = importlib.import_module(name)
        except BaseException as e:
            lines.append("module\t%s\tunavailable\t%s: %s\n" % (name, type(e).__name__, str(e).replace("\n", " ")))
            continue
        needs = []
        for m in sorted(set(sys.modules) - before | {name}):
            mm = sys.modules.get(m)
            if mm is None:
                continue
            k = origin_kind(mm)
            if k in ("built-in", "extension") and m != name:
                needs.append("%s(%s)" % (m, k))
        lines.append("module\t%s\t%s\t%s\n" % (name, origin_kind(mod), ",".join(needs) or "-"))
    with open(out, "w", encoding="ascii", newline="\n") as fh:
        fh.write("".join(lines))
    sys.stdout.write("wrote %d facts\n" % len(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
