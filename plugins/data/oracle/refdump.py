"""Reference value dump for the config decoders (WG-6552). Run with python -I, under the sandbox (see check.sh).

usage: refdump.py FORMAT FILE

Prints the canonical dump of FILE as parsed by the pinned reference parser for FORMAT, in the format documented in
plugins/data/DataFormats/Value.lean: one line per node, `PATH|KIND[PAYLOAD]`. Numbers are kept as their source text
(the reference parser is asked for text, not conversions), as the Lean decoders do. A parser refusal prints
`REFUSED <reason>` and exits 1.

JSON: the stdlib json module (Python 3.10.6), with duplicate object keys refused and NaN/Infinity refused.
"""
import json
import sys


class Num(str):
    """A number as written in the file."""


def emit(line):
    # bytes with LF endings: text-mode print on Windows would write CRLF
    sys.stdout.buffer.write((line + "\n").encode("utf-8"))


def hexs(s):
    return s.encode("utf-8").hex()


def no_constant(name):
    raise ValueError("constant " + name + " is not JSON")


def pairs_no_dup(pairs):
    keys = [k for k, _ in pairs]
    if len(keys) != len(set(keys)):
        raise ValueError("duplicate key")
    return dict(pairs)


def keyseg(k):
    # the path segment of a mapping key, as Value.lean's keySeg gives it
    if k is True:
        return "kt"
    if k is False:
        return "kf"
    if k is None:
        return "kn"
    if isinstance(k, Num):
        return "kd" + hexs(str(k))
    if isinstance(k, str):
        return "k" + hexs(k)
    raise ValueError("unsupported key " + repr(k))


def walk(v, path, out):
    if isinstance(v, dict):
        out.append(path + "|o")
        for k, x in v.items():
            walk(x, path + "/" + keyseg(k), out)
    elif isinstance(v, list):
        out.append(path + "|a")
        for i, x in enumerate(v):
            walk(x, path + "/i" + str(i), out)
    elif v is None:
        out.append(path + "|n")
    elif v is True:
        out.append(path + "|t")
    elif v is False:
        out.append(path + "|f")
    elif isinstance(v, Num):
        out.append(path + "|d" + hexs(str(v)))
    elif isinstance(v, str):
        out.append(path + "|s" + hexs(v))
    else:
        raise ValueError("unexpected value " + repr(type(v)))


def json_dump(text):
    v = json.loads(
        text,
        object_pairs_hook=pairs_no_dup,
        parse_int=Num,
        parse_float=Num,
        parse_constant=no_constant,
    )
    out = []
    walk(v, "", out)
    return out


def toml_convert(v):
    """tomli's values in the dump's terms: integers as their canonical decimal text; floats, dates and times refused."""
    if isinstance(v, bool) or v is None or isinstance(v, str):
        return v
    if isinstance(v, int):
        return Num(str(v))
    if isinstance(v, float):
        raise ValueError("float values are not in the supported subset")
    if isinstance(v, dict):
        return {k: toml_convert(x) for k, x in v.items()}
    if isinstance(v, list):
        return [toml_convert(x) for x in v]
    raise ValueError("unsupported TOML value " + type(v).__name__)


def toml_dump(text):
    import tomli
    v = toml_convert(tomli.loads(text))
    out = []
    walk(v, "", out)
    return out


def yaml_convert(v):
    """PyYAML's values in the dump's terms: integers as their canonical decimal text; floats, dates, timestamps and
    non-string keys refused."""
    if isinstance(v, bool) or v is None or isinstance(v, str):
        return v
    if isinstance(v, int):
        return Num(str(v))
    if isinstance(v, float):
        raise ValueError("float values are not in the supported subset")
    if isinstance(v, dict):
        out = {}
        for k, x in v.items():
            if isinstance(k, bool) or k is None or isinstance(k, str):
                kk = k
            elif isinstance(k, int):
                kk = Num(str(k))
            else:
                raise ValueError("unsupported key type " + type(k).__name__)
            out[kk] = yaml_convert(x)
        return out
    if isinstance(v, list):
        return [yaml_convert(x) for x in v]
    raise ValueError("unsupported YAML value " + type(v).__name__)


def yaml_dump(text):
    import yaml
    docs = list(yaml.safe_load_all(text))
    if len(docs) == 0:
        v = None
    elif len(docs) == 1:
        v = docs[0]
    else:
        v = docs
    v = yaml_convert(v)
    out = []
    walk(v, "", out)
    return out


def ini_dump(text):
    """configparser with interpolation off, option names kept as written (optionxform = str), strict duplicates.
    The DEFAULT section (its defaults) is refused, as the Lean decoder refuses it."""
    import configparser
    cp = configparser.ConfigParser(interpolation=None, strict=True)
    cp.optionxform = str
    cp.read_string(text)
    if cp.defaults():
        raise ValueError("DEFAULT section has options")
    v = {}
    for sec in cp.sections():
        v[sec] = {k: val for k, val in cp.items(sec)}
    out = []
    walk(v, "", out)
    return out


def xml_value(e):
    """ElementTree's element model: tag, attrib (document order), text, children, tail. Expanded names refused."""
    if "{" in e.tag:
        raise ValueError("expanded name " + e.tag)
    for k in e.attrib:
        if "{" in k:
            raise ValueError("expanded attribute name " + k)
    return {
        "tag": e.tag,
        "attrib": {k: v for k, v in e.attrib.items()},
        "text": e.text,
        "children": [xml_value(c) for c in e],
        "tail": e.tail,
    }


def xml_dump(raw):
    """ElementTree (expat, Python 3.10.6) on the bytes: the encoding and byte-order mark are its own business."""
    import xml.etree.ElementTree as ET
    root = ET.fromstring(raw)
    v = xml_value(root)
    out = []
    walk(v, "", out)
    return out


def main(argv):
    if len(argv) != 3:
        emit("usage: refdump.py FORMAT FILE")
        return 2
    fmt, path = argv[1], argv[2]
    with open(path, "rb") as f:
        raw = f.read()
    try:
        if fmt == "xml":
            lines = xml_dump(raw)  # takes the bytes: the declaration and encoding are ElementTree's business
        elif fmt in ("json", "toml", "yaml", "ini"):
            text = raw.decode("utf-8")
            lines = {"json": json_dump, "toml": toml_dump, "yaml": yaml_dump, "ini": ini_dump}[fmt](text)
        else:
            emit("REFUSED unknown format " + fmt)
            return 1
        for line in lines:
            emit(line)
    except Exception as e:
        # every parser refusal (PyYAML, tomli, json, UnicodeError ...) is a named refusal, never a silent failure
        emit("REFUSED " + fmt + ": " + type(e).__name__ + ": " + str(e).splitlines()[0] if str(e) else "REFUSED " + fmt)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
