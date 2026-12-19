"""Replay typed contracts against the exact authenticated reader outputs.

The externally frozen contract selects an interpretation and, for executable
code, its full claimed result function. It contains no proof or verdict.
Data is passed as JSON on stdin, never interpolated into source code.
"""
import os
from pathlib import Path
import shutil
import subprocess

from inventory_audit import encode, parse
from inventory_evidence import key_of
from inventory_store import digest, require

HERE = Path(__file__).resolve().parent
BUILD = HERE.parent / ".lake/build"
LIB = BUILD / "lib/lean"
SYNTAX = BUILD / "bin" / ("nsyn-export.exe" if os.name == "nt" else "nsyn-export")
PROGRAM = "elaborator:noema-program"
TEXT = "elaborator:data"
COMPILER = "elaborator:lean-toolchain"
LEAN_GRAMMAR = "elaborator:lean-compiler-syntax"
PROFILES = {"literalExclusions": "elaborator:repository-ignore", "stableLean": COMPILER,
            "unicodeText": TEXT, "guardedDecimal": PROGRAM}


def _syntax(src, report, grammar="operator-terms"):
    require(grammar in {"operator-terms", "toml", "json", "rust"}, "unsupported syntax contract")
    require(digest(SYNTAX.read_bytes()) in report["toolHashes"], "unbound syntax worker")
    proc = subprocess.run([SYNTAX, "serve"], input=f"{grammar} {len(src)}\n".encode() + src,
                          capture_output=True, check=True)
    header, sep, tree = proc.stdout.partition(b"\n")
    require(sep and header == f"ok {len(tree)}".encode() and tree, "syntax replay failed")
    return tree.hex()


def _request(entry, src, report, ids, get, contract, inputs):
    path, sha = entry["path"], digest(src)
    require(type(contract) is dict and contract.get("model") in PROFILES, "unknown semantic contract")
    plugin = PROFILES[contract["model"]]
    require(set(contract) == ({"model", "definition"} if plugin == PROGRAM else {"model"}),
            "unexpected contract fields")
    steps = {s["plugin"]: s for s in entry["steps"]}
    required = {plugin} | ({"format:noema-lang", "elaborator:syntax"} if plugin == PROGRAM else set())
    require(sha == entry["sha256"] and plugin == entry["writer"] and entry["exactWrite"] is True
            and entry["level"] == "meaning" and set(steps) == required and len(steps) == len(required)
            and all(not s["reads"] and s["level"] == ("meaning" if name == plugin else "syntax")
                    for name, s in steps.items()), "unexpected interpretation or prerequisites for " + path)
    objects, outputs = {}, {}
    for name, step in steps.items():
        keys = []
        for output in step["outputs"]:
            key, cid = output["id"], output["content"]
            raw = get(key, cid)
            require(ids[key] == cid == digest(raw) and key not in keys, "stale or duplicate reader output")
            objects[key] = raw.hex()
            keys.append(key)
        outputs[name] = keys
    tree = ""
    if plugin == PROGRAM:
        # A projected snapshot cannot establish the absence of a shadow
        # analysis record. Check the negative lookup on the full store.
        require("nl.analysis:" + sha not in ids, "ambiguous native program interpretation")
        # The format projects exactly the program's schemas and source value.
        require(outputs[plugin][-2:] == ["nl.program.Checked", "nl.program:" + sha]
                and outputs[plugin][:-2] == outputs["format:noema-lang"]
                and outputs["elaborator:syntax"] == ["syn.EncodedTree", "syn.tree:operator-terms:" + sha],
                "wrong syntax or program projection")
        tree = _syntax(src, report)
    return dict(path=path, plugin=plugin, source=src.hex(), objects=sorted(objects.items()),
                outputs=outputs[plugin], exclusions=report["exclusions"], compiler=report["leanVersion"],
                tree=tree, inputs=inputs)


def run_worker(requests, worker, *options):
    # Resolve imports only from this verified build and the pinned Lean installation.
    lean = Path(shutil.which("lean")).resolve(strict=True)
    require(lean.parent.parent == Path(os.environ["LEAN_SYSROOT"]).resolve(strict=True),
            "unbound replay compiler")
    env = dict(os.environ, LEAN_PATH=str(LIB))
    for k in ("LEAN_PLUGIN_PATH", "LEAN_SRC_PATH"):
        env.pop(k, None)
    proc = subprocess.run([lean, "-DwarningAsError=true", "--run", HERE / worker, *options],
                          input=b"".join(encode(r) + b"\n" for r in requests),
                          capture_output=True, env=env, cwd=HERE)
    require(proc.returncode == 0 and not proc.stderr,
            "Lean replay failed " + (proc.stdout + proc.stderr)[-1400:].decode("utf8", "replace"))
    rows = [parse(line) for line in proc.stdout.splitlines()]
    require(len(rows) == len(requests), "wrong number of observations")
    return rows


def _worker(requests):
    rows = run_worker(requests, "FormalReplay.lean")
    require([p for p, _ in rows] == [r["path"] for r in requests], "missing or reordered replay")
    return [answer for _, answer in rows]


def lean_writer_request(entry, source, compiler, ids, get):
    """Use the actual authenticated writer step. Its schema outputs can repeat."""
    path, sha = entry["path"], digest(source)
    require(path.endswith(".lean") and entry["writer"] == LEAN_GRAMMAR and
            entry["sha256"] == sha and entry["exactWrite"] is True and
            ids[entry["source"]] == entry["sourceContent"], "unbound Lean writer source")
    steps = [s for s in entry["steps"] if s["plugin"] == LEAN_GRAMMAR]
    require(len(steps) == 1 and steps[0]["level"] != "bytes", "ambiguous Lean writer step")
    step = steps[0]
    require(ids[step["id"]] == step["content"] == digest(get(step["id"])), "changed writer step")
    outputs, objects = [], {}
    for row in step["outputs"]:
        key, content = row["id"], row["content"]
        require(ids[key] == content, "changed Lean output")
        if key not in objects:
            raw = get(key, content)
            require(digest(raw) == content, "changed Lean output bytes")
            objects[key] = raw.hex()
        outputs.append(key)
    require([k for k in outputs if k.startswith("lean.grammar.source:")] ==
            ["lean.grammar.source:" + sha], "wrong compiler tree")
    return dict(path=path, source=source.hex(), compiler=compiler,
                outputs=outputs, objects=list(objects.items()))


def lean_writer_proofs(entries, sources, report, ids, get, paths):
    """Prove Git-byte agreement and reconstruction only. Do not discharge reader dependencies."""
    requests = [lean_writer_request(entries[p], sources[p], report["leanVersion"], ids, get)
                for p in sorted(paths)]
    if not requests:
        return {}
    answers = run_worker(requests, "LeanSourceReplay.lean")
    proofs = {}
    for req, answer in zip(requests, answers, strict=True):
        path = req["path"]
        require(encode(answer) == encode([path, True]), "Lean reconstruction refused for " + path)
        entry = entries[path]
        certificate = dict(rule="LeanElab.Grammar.replayExact_sound",
                           requestSha256=digest(encode(req)), snapshot=report["snapshot"])
        statement = f"Git source [0,{len(sources[path])}) {entry['sha256']}"
        proofs[path] = {key_of(path, "source", statement): certificate,
                        key_of(path, "reconstruction", "exact writer"): certificate}
    return proofs


def _proofs(request, answer, entry, contract):
    path, plugin = request["path"], request["plugin"]
    sha = entry["sha256"]
    rule = ("NlSource.ProgramProof.check_sound" if plugin == PROGRAM
            else "NoemaDist.DataProof.check_sound")
    if plugin == PROGRAM:
        require(type(answer) is list and len(answer) == 6 and answer[-1] == []
                and encode(answer[:-1]) == encode(contract["definition"]), "different guarded behavior")
    else:
        require(answer == plugin, "unproved data interpretation for " + path)
    certificate = dict(rule=rule, contract=contract, requestSha256=digest(encode(request)))
    roles = [("source", f"Git source [0,{len(request['source']) // 2}) {sha}"),
             ("reconstruction", "exact writer")]
    roles.extend(("buildDependency", "reader " + step["plugin"]) for step in entry["steps"])
    if plugin == COMPILER:
        roles.append(("buildDependency", "build and script inputs"))
    elif plugin == TEXT:
        roles.extend([("semantics", "data value data.value:text:" + sha),
                      ("source", "data layout data.text.endings:" + sha)])
    elif plugin == PROGRAM:
        roles.append(("allInputs", "checked program nl.program:" + sha))
    return {key_of(path, kind, text): certificate for kind, text in roles}


def replay_files(report, sources, ids, get, *, claims):
    require(type(claims) is dict and claims and claims.keys() <= sources.keys(), "invalid replay scope")
    entries = {e["path"]: e for e in report["entries"]}
    writers = {p for p, claim in claims.items() if claim == {"model": "leanGrammarWriter"}}
    proofs = lean_writer_proofs(entries, sources, report, ids, get, writers)
    requests = [_request(entries[p], sources[p], report, ids, get, claims[p], [])
                for p in sorted(claims.keys() - writers)]
    if requests:
        for r, answer in zip(requests, _worker(requests), strict=True):
            proofs[r["path"]] = _proofs(r, answer, entries[r["path"]], claims[r["path"]])
    return proofs
