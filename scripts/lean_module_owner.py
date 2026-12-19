"""Check complete ownership of a plain Nat module in an authenticated ingest.

The caller authenticates the raw ingest.verify response, Git inputs and snapshot
together. This check establishes the scope of the separate linked body proofs.
"""
import re

from inventory_audit import REGULAR_MODES
from inventory_lean import _commands, command_bindings, command_owner
from inventory_receipts import CALL, PROOF, _hashed, stored_receipts
from inventory_store import digest, fields_of, require


_NAME = r"[A-Za-z][A-Za-z0-9_']*(?:\.[A-Za-z][A-Za-z0-9_']*)*"
_COMMAND = "Lean.Parser.Command."
# The pinned parser inserts both the ordinary and meta imports for a
# non-module file without a header. An explicit import is a separate command.
_INIT = [("lean.elab.Import", 0, ["Init", False, True, meta]) for meta in (False, True)]
_ARITHMETIC = {
    "Nat", "OfNat.ofNat", "instOfNatNat", "Nat.zero", "Nat.succ",
    "Nat.add", "Nat.sub", "Nat.mul", "Nat.div", "Nat.mod", "Nat.max", "Max.max", "instMaxNat",
    "HAdd.hAdd", "HSub.hSub", "HMul.hMul", "HDiv.hDiv", "HMod.hMod",
    "instHAdd", "instHSub", "instHMul", "instHDiv", "instHMod",
    "instAddNat", "instSubNat", "instMulNat", "instDivNat", "instModNat",
}


def _bindings(source, commands, declarations):
    """Require a bijection with authored def heads, including namespace scopes."""
    positions = command_bindings(source, commands, declarations)
    scopes, authored = [], {}
    for i, cmd in enumerate(commands):
        kind = cmd["kind"]
        text = source[cmd["startByte"]:cmd["endByte"]].decode()
        if kind == _COMMAND + "moduleDoc":
            continue
        if kind == _COMMAND + "namespace":
            match = re.fullmatch(rf"namespace\s+({_NAME})", text)
            require(match, "unsupported namespace command")
            scopes.append(match[1])
        elif kind == _COMMAND + "end":
            require(scopes and re.fullmatch(rf"end(?:\s+{re.escape(scopes[-1])})?", text),
                    "unmatched namespace end")
            scopes.pop()
        else:
            require(kind == _COMMAND + "declaration", "unsupported Lean owner command " + kind)
            head = re.match(rf"def\s+({_NAME})(?=[\s(:])", text)
            require(head, "expected an ordinary def without modifiers")
            name = ".".join([*scopes, head[1]])
            require(name not in authored, "duplicate authored declaration " + name)
            authored[name] = i
    require(not scopes and authored == positions and len(authored) == len(declarations),
            "incomplete or ambiguous Lean command bindings")
    return positions


def _programs(proof, steps, tasks, source, declarations, positions, ids, get):
    fields = fields_of(_hashed(proof, PROOF, get), "lean.proof.ReplayedModule")
    require(fields[3] is False and fields[4] == _INIT, "unsupported Lean module header")
    prefix = "lean.eval." + digest(source.replace(b"\r\n", b"\n")) + "."
    outputs = [o["id"] for step in steps for o in step["outputs"] if o["id"].startswith("lean.eval.")]
    require(sorted(outputs) == sorted(prefix + n for n in tasks), "inexact executable output inventory")

    # A plain acyclic definition can only refer to earlier local definitions.
    # Compare its entire program membership, including indirect callees.
    closures = {}
    for d in sorted(declarations, key=lambda d: positions[d["name"]]):
        name = d["name"]
        deps = set(d["uses"]) & tasks.keys()
        require(d["kind"] == 1 and not d["unsafe"] and d["bodyHash"] >= 0 and d["typeUses"] == ["Nat"]
                and set(d["uses"]) - deps <= _ARITHMETIC and deps <= closures.keys(),
                "unsupported or recursive Lean definition " + name)
        closures[name] = {prefix + name}.union(*(closures[n] for n in deps))
    for _, role, (name, statement, assumptions, links) in fields[5]:
        entry = prefix + name
        arity = 1 if tasks[name]["domain"] == "Nat" else 2
        carriers = ["Nat"] * (arity + 1)
        require(role == 1 and not assumptions and statement == " -> ".join(carriers),
                "expected a plain natural signature for " + name)
        table, *program = [fields_of(link, "lean.proof.ProgramMember")[0] for link in links]
        require(set(program) == closures[name], "inexact checked program closure for " + name)
        require(_hashed(table, CALL, get) == ("lean.checked.ScalarBody", 0, [name, entry, carriers, ids[entry]]),
                "wrong checked natural signature for " + name)
        # Canon.encDefDecl: zero type parameters, pure Int arrows and Int result.
        require(get(entry).startswith(b"\x02\x00" + b"\x06\x00\x00" * arity + b"\x00"),
                "expected a pure monomorphic executable for " + name)


def require_complete(batch, report, sources, ids, get, lean):
    """Return the unique Git owner path for an exhaustive, validated challenge batch."""
    require(report["root"] == batch["root"] and report["commit"] == batch["commit"],
            "different Lean owner revision or root")
    rows = batch["tasks"]
    require(type(rows) is list and rows, "empty Lean owner batch")
    path, module = rows[0]["path"], rows[0]["module"]
    owners = [e for e in report["entries"] if e["path"] == path]
    require(path in sources and path.endswith(".lean") and len(owners) == 1, "missing or ambiguous Lean owner")
    owner, source = owners[0], sources[path]
    sha = digest(source)
    require(owner["mode"] in REGULAR_MODES and owner["level"] == "meaning" and owner["exactWrite"] is True
            and owner["writer"] == "elaborator:lean-compiler-syntax" and owner["sha256"] == sha,
            "incomplete or stale Lean owner")
    tasks = {}
    for task in rows:
        name = task["name"]
        require((task["path"], task["module"], task["sha256"]) == (path, module, sha)
                and name not in tasks, "mixed owners or duplicate Lean declaration")
        require(task["domain"] in ("Nat", ["Nat", "Nat"]) and task["result"] == "Nat"
                and not {"dictionary", "observation", "sourceAxioms"}.intersection(task),
                "expected unary or binary natural functions")
        tasks[name] = task

    steps, compiler = owner["steps"], report["leanVersion"]
    recorded, actual, complete, used, linked, proof = stored_receipts(path, steps, ids, get, compiler, sources)
    require(proof and complete and not used and actual["module"] == module,
            "missing, incomplete or axiom-dependent Lean owner receipt")
    declarations = actual["declarations"]
    require(tasks.keys() == recorded.keys() == {d["name"] for d in declarations}
            and sorted(tasks) == linked, "batch must cover every executable declaration exactly once")
    pin = "leanprover/lean4:v" + compiler
    require(sources["lean-toolchain"].decode().strip() == pin, "wrong Lean owner compiler pin")
    parsed = dict(blockers=[])
    _commands(sources, lean, {path: parsed}, pin)
    require(not parsed["blockers"] and parsed["imports"] == actual["imports"] == ["Init", "Init"],
            "incomplete parser result or unsupported Lean imports")
    tree, gap = command_owner(source, parsed, steps, ids, get, compiler)
    require(tree and not gap, gap or "missing Lean command tree")
    positions = _bindings(source, parsed["commands"], declarations)
    _programs(proof, steps, tasks, source, declarations, positions, ids, get)
    return path
