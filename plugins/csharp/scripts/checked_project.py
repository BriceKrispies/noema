"""Compile a complete stored source set, observe it, and verify a Roslyn literal inverse."""
import hashlib
import json
import os
import re
from pathlib import Path
import runpy
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
tools = runpy.run_path(str(HERE / "run-export.py"))
syntax = runpy.run_path(str(HERE / "source_store.py"))
store = syntax["store"]
BIN = Path(os.environ.get("NOEMA_BIN_DIR", ROOT / ".lake/build/bin"))
CS = BIN / "noema-csharp.exe"
QUERY = BIN / "noema-query.exe"
REPO = "quarry-csharp"
require = tools["require"]


def run(*args, refuse=None):
    p = subprocess.run(args, capture_output=True, timeout=180)
    if p.returncode != (1 if refuse else 0) or (refuse and refuse.encode() not in p.stderr):
        raise RuntimeError((args[1:4], p.returncode, p.stderr[-2000:], p.stdout[-500:]))
    return p.stdout.decode().replace("\r\n", "\n")


def unhex(s):
    return bytes.fromhex(s).decode()


def records(data):
    return [line.split("\t") for line in data.decode().splitlines()]


def member_keys(data):
    """The executable interpreter uses doc IDs. Query constructs also name the declaring assembly."""
    assembly, keys = None, {}
    for r in records(data):
        if r[0] == "project":
            assembly = unhex(r[3])
        if r[0] == "member":
            doc = unhex(r[1])
            require(assembly and keys.setdefault(doc, assembly + ":" + doc) == assembly + ":" + doc,
                    "ambiguous member identity " + doc)
    return keys


def capture(sources, dest, suites, run_project=None):
    """Only the bytes reconstructed by the syntax writer are sent to the compiler."""
    dest = dest.resolve()
    written = store({"dotnet/" + p: b for p, b in sources.items()}, dest)
    checked = {p.removeprefix("dotnet/"): b for p, b in written.items()}
    require(checked == sources, "writer changed source inventory")
    print("Printed", len(checked), "stored C# syntax trees", flush=True)
    data, answers = (run_project or tools["run_project"])(checked, suites)
    nsem = dest / "project.nsem"
    nsem.write_bytes(data)
    run(CS, "check", nsem)
    db = ["--db", dest / "store.db"]
    repo = ["--repo", REPO]
    run(CS, "l2", nsem, *db, *repo, "--prefix", "dotnet")
    facts = dest / "facts.tsv"
    facts.write_bytes(run(CS, "facts", nsem, "--prefix", "dotnet", "--no-rows").encode())
    run(QUERY, *db, "commit-facts", *repo, facts)
    report = run(CS, "coverage", nsem)
    (dest / "coverage.txt").write_bytes(report.encode())
    print(report.splitlines()[0], flush=True)
    result = {}
    for suite, cases in suites.items():
        path = dest / (suite + ".cases.tsv")
        path.write_bytes(cases)
        output = dest / (suite + ".outputs.tsv")
        output.write_bytes(answers[suite])
        doc, adapter = identify(data, cases, suite)
        run(CS, "observe-exact", nsem, doc, path, adapter, "--check", output)
        require(doc not in result, "duplicate member suite")
        result[doc] = len(answers[suite].splitlines())
        print("Checked", suite, result[doc], flush=True)
    return data, answers, result


def identify(data, cases, suite):
    header = cases.decode().splitlines()[0]
    owners = [unhex(r[1]) for r in records(data) if r[0] == "body" and r[3] == "-"]
    if header.startswith("#target "):
        _, _, ty, method, *_ = header.split(" ")
        matches = [d for d in owners if d.split("(")[0] == "M:" + ty + "." + method]
        adapter = "-"
    else:
        suffix = "." + suite.replace(".ctor", ".#ctor")
        matches = [d for d in owners if d.split("(")[0].endswith(suffix)]
        adapter = suite
    require(len(matches) == 1, f"{suite}: missing or ambiguous member {matches}")
    return matches[0], adapter


def literal(data, doc, index):
    rows = [r for r in records(data) if r[0] == "body" and unhex(r[1]) == doc and r[2] == str(index)]
    require(len(rows) == 1, "missing or ambiguous operation")
    row = rows[0]
    require(row[4] == "Literal" and unhex(row[5]) == "string" and row[6] == "supported",
            "expected a supported string literal")
    return row


def token(value):
    # Restrict the writer to the common ordinary-string grammar. Roslyn
    # independently binds the resulting token, including all escape sequences.
    require(not any(c in value for c in "\x85\u2028\u2029"), "unsupported source line break")
    return json.dumps(value, ensure_ascii=False)


def lower(sources, row, value):
    """Map a bound operation span in UTF-16 to one exact source token."""
    return lower_string(sources, unhex(row[7]), row[8:12], unhex(row[12]), value)


def lower_string(sources, name, span, old, value):
    sl, sc, el, ec = map(int, span)
    require(sl == el and sl > 0 and 0 < sc < ec and old != value, "invalid or unchanged string site")
    raw = sources[name]
    bom = b"\xef\xbb\xbf" if raw.startswith(b"\xef\xbb\xbf") else b""
    lines = raw[len(bom):].decode().splitlines(keepends=True)
    units = lines[sl-1].encode("utf-16le")
    a, b = 2 * (sc - 1), 2 * (ec - 1)
    require(units[a:b].decode("utf-16le") == token(old), "no unique ordinary string inverse")
    lines[sl-1] = (units[:a] + token(value).encode("utf-16le") + units[b:]).decode("utf-16le")
    return {**sources, name: bom + "".join(lines).encode()}


def generated_move(data, old, new):
    """Predict a generated path change using only the pre-edit project and modeled emissions."""
    def source(answer):
        require(answer.startswith("n: @") and "~" not in answer, "expected exactly one source")
        tag, name, content = unhex(answer[4:]).split(" ")
        require(tag == "source", "expected an AddSource event")
        return ("generated/" + unhex(name)).encode().hex(), bytes.fromhex(content)

    a, b = dict(old).get("quarry"), dict(new).get("quarry")
    if a == b:
        return None
    old_path, original = source(a)
    new_path, candidate = source(b)
    require(original == candidate and old_path != new_path, "only a generated hint may change")
    files = [r for r in records(data) if r[0] == "file"]
    entries = [r for r in files if r[1] == old_path]
    require(len(entries) == 1 and entries[0][2:5] == [str(len(original)), hashlib.sha256(original).hexdigest(), "gen"]
            and not any(unhex(r[1]).casefold() == unhex(new_path).casefold() for r in files),
            "unbound or conflicting generated file move")
    return old_path, new_path


# Byte-range columns of Noema.Query.Relations.schema. A string that happens to
# look like bLO-HI in a non-node column must never be silently shifted.
NODE_COLUMNS = {"decl": (4,), "arg": (0, 3), "assign": (0, 2), "catch_filter": (0, 1),
                "guard": (0, 2), **{r: (0,) for r in ("call", "call_type_arg", "receiver", "value_type",
                                                      "const_value", "lambda", "catch", "throw", "resolves")}}


# Local symbols embed the source byte offset in their identity. Only rewrite
# symbol columns. Textual constants and attribute values can resemble symbols.
SYMBOL_COLUMNS = {"decl": (0, 3), "attribute": (0,), "resolves": (1,), "assign": (1,),
                  "call": (1, 2), "arg": (2,), "lambda": (1,), "catch": (1,), "throw": (1,),
                  "modifier": (0,), "member_type": (0,), "metric": (0,), "param": (0,)}


def resolver_edit(source, span, old, new):
    """Translate Roslyn's one-based UTF-16 literal to a checked byte interval."""
    line, column, last, end = map(int, span)
    require(line == last and line > 0, "not a single-line token")
    text = source.decode("utf-8-sig")
    lines = text.splitlines(keepends=True)
    prefix = lines[line-1].encode("utf-16le")[:2*(column-1)].decode("utf-16le")
    start = len(("".join(lines[:line-1]) + prefix).encode()) + (3 if source.startswith(b"\xef\xbb\xbf") else 0)
    original = token(old).encode()
    require(source[start:start+len(original)] == original and
            (end-column)*2 == len(token(old).encode("utf-16le")), "stale resolver token")
    return start, start+len(original), len(token(new).encode())-len(original)


def shifted_row(row, edit, old, value, prop=None):
    lo, hi, delta = edit
    expected = row.copy()

    def shift(pos):
        n = int(pos)
        require(n <= lo or n >= hi, "resolver endpoint inside edited literal")
        return str(n + (delta if n >= hi else 0))

    expected[3:5] = [shift(p) for p in row[3:5]]
    for i in NODE_COLUMNS.get(row[1], ()):
        node = unhex(row[5+i])
        require(node.startswith("b"), "invalid resolver range")
        expected[5+i] = ("b" + "-".join(shift(x) for x in node[1:].split("-"))).encode().hex()
    for i in SYMBOL_COLUMNS.get(row[1], ()):
        symbol = unhex(row[5+i])
        if symbol.startswith(("local:", "csharp-roslyn:")):
            updated = re.sub(r"(#[^#@]+@)([0-9]+)(?=#|$)", lambda m: m[1] + shift(m[2]), symbol)
            expected[5+i] = updated.encode().hex()
    if row[1] == "const_value" and (int(row[3]), int(row[4])) == (lo, hi):
        require(unhex(row[-1]) == old, "stale literal value")
        expected[-1] = value.encode().hex()
    if (prop and row[1] == "attribute" and unhex(row[5]).endswith(":" + prop)
            and int(row[3]) <= lo < hi <= int(row[4]) and unhex(row[8]) == "#0" and unhex(row[9]) == old):
        expected[9] = value.encode().hex()
    return expected


def verify_delta(before, after, site, value, move, source):
    """Compare the entire re-export, including exact shifted source positions."""
    original, actual = records(before), records(after)
    require(len(original) == len(actual), "record inventory changed")
    edit = resolver_edit(source, site[8:12], unhex(site[12]), value)
    file, line, end = site[7], int(site[8]), int(site[11])
    shift = (len(token(value).encode("utf-16le")) - len(token(unhex(site[12])).encode("utf-16le"))) // 2
    locations = {"type": 5, "member": 8, "body": 7, "effect": 4, "refusal": 3,
                 "text": 2, "startup": 4, "const": 5}
    for row, got in zip(original, actual):
        expected = row.copy()
        if row[0] == "build":
            # Each sandbox has its own build directory. Caller information
            # within any operation remains part of the exact comparison.
            require(got[0] == "build" and got[1], "lost build identity")
            continue
        if row[0] == "file" and row[1] == file:
            # run_project checked length and SHA-256 against the printed tree.
            expected[2:4] = got[2:4]
        if row[0] == "row" and row[2] == file:
            expected = shifted_row(row, edit, unhex(site[12]), value)
        if row == site:
            expected[12] = value.encode().hex()
        pos = locations.get(row[0])
        path_col = 1 if row[0] == "file" else 2 if row[0] == "row" else pos
        if move and path_col and row[path_col] == move[0]:
            expected[path_col] = move[1]
        if pos and row[pos] == file:
            for i in (pos + 1, pos + 3):
                if int(row[i]) == line and int(row[i+1]) >= end:
                    expected[i+1] = str(int(row[i+1]) + shift)
        require(expected == got, f"unexpected {row[0]} delta: {expected!r} != {got!r}")


def verify_edit(sources, base, dest, doc, index, value, suite, suites):
    """Declare intent in the operation tree. Compare both executions before crediting an edit."""
    data = (base / "project.nsem").read_bytes()
    printed = syntax["reopen"]({"dotnet/" + p: b for p, b in sources.items()}, base)
    snapshot = {p.removeprefix("dotnet/"): b for p, b in printed.items()}
    manifest = [(unhex(r[1]), int(r[2]), r[3]) for r in records(data) if r[0] == "file" and r[4] == "src"]
    require(sorted(manifest) == sorted((p, len(b), hashlib.sha256(b).hexdigest()) for p, b in snapshot.items()),
            "reference export does not describe the committed source")
    row = literal(data, doc, index)
    cases = suites[suite]
    actual_doc, adapter = identify(data, cases, suite)
    require(actual_doc == doc, "wrong target for suite")
    inputs = base / (suite + ".cases.tsv")
    require(inputs.read_bytes() == cases, "input recording changed")
    expected = run(CS, "observe-exact", base / "project.nsem", doc, inputs, adapter,
                   "--string", str(index), row[12], value.encode().hex())
    baseline = (base / (suite + ".outputs.tsv")).read_bytes()
    run(CS, "observe-exact", base / "project.nsem", doc, inputs, adapter, "--check", base / (suite + ".outputs.tsv"))
    old = records(baseline)
    new = records(expected.encode())
    args = [r for r in records(cases) if not r[0].startswith("#")]
    require([r[0] for r in old] == [r[0] for r in new] == [r[0] for r in args], "wrong observation IDs")
    changed = {tuple(call[1:]) for call, a, b in zip(args, old, new) if a != b}
    unchanged = {tuple(call[1:]) for call, a, b in zip(args, old, new) if a == b}
    require(changed and unchanged and changed.isdisjoint(unchanged), "missing changed and distinct control inputs")
    move = generated_move(data, old, new)
    candidate = lower(snapshot, row, value)
    fresh, answers, _ = capture(candidate, dest, suites)
    verify_delta(data, fresh, row, value, move, snapshot[unhex(row[7])])
    require(answers[suite] == expected.encode(), "changed program differs from requested native behavior")
    # Replay the *old* operation trees with the requested edit and the new
    # compiler's CallerFilePath root. This includes callers and unrelated suites.
    old_lines = data.splitlines(keepends=True)
    index, = [i for i, line in enumerate(old_lines) if line.startswith(b"build\t")]
    old_lines[index], = [line for line in fresh.splitlines(keepends=True) if line.startswith(b"build\t")]
    model = dest / "prediction.nsem"
    model.write_bytes(b"".join(old_lines))
    for name, batch in suites.items():
        if name == suite:
            continue
        target, mode = identify(data, batch, name)
        path = base / (name + ".cases.tsv")
        require(path.read_bytes() == batch, "changed regression inputs")
        replay = run(CS, "observe-exact", model, target, path, mode,
                     "--string-in", doc, str(index), row[12], value.encode().hex())
        require(answers[name] == replay.encode(), f"{name}: unexpected downstream behavior")
    return candidate, answers[suite]
