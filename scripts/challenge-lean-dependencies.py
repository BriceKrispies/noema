"""Pointwise dependency and receipt calls with a pinned compiler observation.

Run check-proof-ingest.py --capture-dependencies NEW_DIR on a clean built
revision. Record the printed batch hash before either participant answers.
Keep DIR and both seals private, outside the repository. Send only the output
of questions to a fresh isolated reviewer who can do arithmetic and hashing.
Use the in-memory reviewer commitment format in check-blind-lean.py. Record
both salted commitments before requesting the original reviewer bytes.

  questions DIR --pins BATCH
  observe DIR --producer PRIVATE --pins BATCH
  judge DIR --producer PRIVATE --reviewer REVEALED --pins BATCH REVIEWER PRODUCER

The producer also retains PRIVATE.rpc privately. Each run uses new copies of
the authenticated initial snapshot and the locally built host. The hashes
bind observations to bytes, not to a proof of how the host was built. No
kernel equality, universal claim, coverage credit or edit authority follows.
The strict success projection checks the fixture's indexed graph, compiler
step pin and stored integer entry type. The unsafe bit does not distinguish
partial definitions. No execution or kernel replay is performed here.
"""
import argparse
from contextlib import closing
import os
from pathlib import Path
import re
import runpy
import shutil
import sqlite3
import subprocess
import tempfile
import time

from inventory_audit import authenticate, git_sources, parse
from inventory_native import _digest
from inventory_lean import _decode
from inventory_receipts import CALL, _data_hash, _hashed
from inventory_store import Reader, digest, encode, fields_of, history, require, snapshot
from check_lean_impact import SHARED_CONSUMERS

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
BUILD = REPO / ".lake/build/bin"
EXT = ".exe" if os.name == "nt" else ""
HOST, INDEX = "noema" + EXT, "noema-lean-index" + EXT
BLIND = runpy.run_path(str(HERE / "check-blind-lean.py"))
GIT = BLIND["git"]
INSPECT, STRICT = "lean.inspectDependencies", "lean.sourceDeclarations"
EQ = "sharedFlip.eq_1"
MODULES = dict(zip(("Fixture." + s for s in ("SharedBase", "SharedLeft", "SharedRight",
                    "SharedJoin", "Left", "Right", "LeftUser", "RightUser", "SharedReverse",
                    "AxiomKnot", "AxiomNested")), "ABCDEFGHIJN", strict=True))
NAMES = dict(zip(("sharedFlip", EQ, "sharedLeftLaw", "sharedRightLaw", "sharedJoinLaw",
                  "sharedWitness", "rightWitness", "sharedJoinWitness", "shared", "LeftLaw",
                  "RightLaw", "sharedDenied", "sharedJoinDenied", "sharedReverseAllowed",
                  "sharedReverseWitness", "rightOnly", "viaRight", "knotClean", "knotWitness",
                  "nestedDirect", "nestedDirectDeep", "nestedVia", "nestedViaDeep"),
                  "felrjwvkxabdpquohntcgyz", strict=True))
RECEIPTS = {"Fixture.SharedJoin": "kp", "Fixture.SharedReverse": "quh",
            "Fixture.AxiomKnot": "nt", "Fixture.AxiomNested": "cgyz"}
PATH_IMPACT = dict(path="Fixture/SharedLeft.lean", impact=EQ)


def tasks(root):
    calls = [
        (INSPECT, dict(path="Fixture/SharedBase.lean", name="sharedFlip")),
        (INSPECT, dict(path="Fixture/SharedLeft.lean", name=EQ)),
        (STRICT, PATH_IMPACT),
        (STRICT, dict(module="Fixture.Right", impact="shared")),
        *((STRICT, dict(module=m, path=m.replace(".", "/") + ".lean")) for m in RECEIPTS),
    ]
    return [dict(id=str(i), inputs=[dict(method=m, params=dict(p, root=root))], changes=["original"])
            for i, (m, p) in enumerate(calls, 1)]


# Independent, finite specification of the named slice of the fixture. It
# contains input incidences, never a traversal result or expected refusal.
QUESTIONS = dict(
    imports=dict(A="", B="A", C="A", D="BC", E="", F="", G="E", H="F", I="CB",
                 J="KMO", K="", L="", M="L", O="K", N="PR", P="S", R="T", S="", T=""),
    references=dict(Af="", Be="f", Ce="f", Bl="fe", Cr="fe", Dj="fe", Bw="", Cw="v",
                    Cv="", Dk="w", Ex="", Fx="", Ga="x", Hb="x", Bd="", Cd="", Dp="d", Iq="d", Iu="w",
                    Co="d", Ih="o", Ky="", Lz="", My="z", Oz="y", Jn="", Jt="z",
                    Si="", Ti="", Pm="i", Rm="i", Ps="m", Rs="m", Pf="m", Ph="s",
                    Nc="m", Ng="s", Ny="f", Nz="h"),
    directAssumptions={"Cv": ["+"], "Cd": ["-"], "Ky": ["-"], "Lz": ["-"], "Si": ["-"]},
    definitions=["Af", "Ex", "Fx"],
    inputs={"1": ["possible", "Af"], "2": ["possible", "Be"],
            "3": ["strict", "Be"], "4": ["strict", "Fx"], "5": ["receipts", "D", "kp"],
            "6": ["receipts", "I", "quh"], "7": ["receipts", "J", "nt"],
            "8": ["receipts", "N", "cgyz"]},
    rules=[
        "Each key is a module letter and a local symbol letter. Non-definitions are theorems. "
        "Strings of letters list direct imports or referenced symbols. Visibility includes self and transitive imports.",
        "Start at the input key. Repeatedly include every declaration referring to a reached symbol "
        "whose reached owner is visible to it. Sharing a name alone is not a reference.",
        "For possible return an object with members (all reached keys), edges and conflicts. "
        "Edges are [callerKey,visibleOwnerLetters,type,body,family] for every reached caller referencing e. "
        "References to e occur in bodies only. Use JSON booleans. Conflicts are [symbol,visibleOwnerLetters] "
        "for each of e,w with multiple owners visible in D if D has a reached declaration.",
        "For strict, if a reached symbol has multiple owners visible together in an importing scope, "
        "return [\"ambiguous\",symbol]. Otherwise return [\"ok\",reachedTheoremKeys].",
        "For input 1 only add a field selections. For each scope B,D,I and each of d,e,w with two visible "
        "owners in that scope, include [scope,symbol,indexOwner,proofOwner,callerKeys]. The index takes "
        "the first owner in listed import order, the proof takes the last. Use single letters for these owners. "
        "callerKeys lists all local keys in that scope referring to the symbol, even outside reachability. "
        "Sort selections by scope then symbol. The conflicts field still uses D and only e,w.",
        "For receipts use only the requested local symbols in the given module. Return an object keyed by "
        "their two-letter keys. Values are sorted arrays of all distinct reachable assumptions (default empty), "
        "or null for a withheld receipt. Traverse imports depth-first in listed order, visiting each module once, "
        "registering its local symbols after its imports. Resolve every reference in the requested scope to the "
        "last registered owner. Withhold on a reachable cycle or a reachable minus assumption. Also withhold if "
        "a reference in a reached imported proof resolves to a different proof than when resolved in its own "
        "module. For m,s both owners have identical proof terms, but follow their original references "
        "recursively to check for a difference in any dependency. Other alternatives in the receipt queries differ. "
        "Plus is permitted.",
        "Return answers keyed by the eight input IDs. Use sorted arrays of strings for keys and owner letters. "
        "Sort edges and conflicts by their first field. Empty collections are arrays.",
    ])


def source_commit():
    require(not GIT(REPO, "status", "--porcelain", "--untracked-files=no"), "dirty tracked sources")
    return GIT(REPO, "rev-parse", "HEAD").decode().strip()


def external(path):
    path = path.resolve()
    require(not path.is_relative_to(REPO), "choose a private external directory")
    return path


def capture(folder, project, binaries, db, report, observation, observed_sha):
    folder = external(folder)
    require(not folder.is_relative_to(project.parent.resolve()), "capture must survive fixture cleanup")
    folder.mkdir(mode=0o700)
    commit = source_commit()
    fixture = GIT(project, "rev-parse", "HEAD").decode().strip()
    tree, files, sources, _ = git_sources(project, fixture, [])
    tools = {name: _digest(binaries / name) for name in (HOST, INDEX, "lean.catalog")}
    hashes = report["toolHashes"]
    require(hashes[0] == tools[HOST] and set(tools.values()) <= set(hashes), "wrong fixture tools")
    require(encode(report["revision"]) == b"2" and report["tree"] == tree and report["gitCommit"] == fixture,
            "wrong fixture revision")
    with closing(sqlite3.connect(db.resolve(strict=True).as_uri() + "?mode=ro", uri=True)) as src:
        src.execute("BEGIN")
        (foundation,), = src.execute("SELECT snapshot_id FROM revisions WHERE id=1")
        lineage = digest(encode(history(src.execute, 2)))
    with snapshot(db, 2, report["snapshot"], foundation, history_pin=lineage,
                  copy_to=folder / "store.db") as (ids, get):
        authenticate(report, repo=project.name, commit=fixture, tree=tree, files=files, sources=sources,
                     exclusions=[], tool_hashes=hashes, ids=ids, get=get)
    shutil.copyfile(binaries / "lean.catalog", folder / "lean.catalog")
    require(_digest(folder / "lean.catalog") == tools["lean.catalog"], "catalog changed during capture")
    (folder / "inventory.json").write_bytes(encode(report))
    (folder / "sources.json").write_bytes(encode({p: [*files[p], data.hex()] for p, data in sources.items()}))
    shutil.copyfile(observation, folder / "observations.json")
    require(_digest(folder / "observations.json") == observed_sha, "compiler observation changed")
    batch = dict(schema="lean.dependencies.v2", commit=commit, fixture=fixture, tree=tree,
                 consumers=SHARED_CONSUMERS, observation=observed_sha,
                 root=report["root"], snapshot=report["snapshot"], revision=2, foundation=foundation,
                 history=lineage, tools=tools, files={p: _digest(folder / p) for p in
                 ("inventory.json", "sources.json", "store.db")}, questions=QUESTIONS, tasks=tasks(report["root"]))
    raw = encode(batch)
    (folder / "batch.json").write_bytes(raw)
    print("Dependency batch SHA-256", digest(raw), flush=True)


def impact_pin(root, target, ids, get):
    """Use the authenticated root's exact step order, including unindexed files."""
    _, subtree, _, census, _, steps = Reader(get(root)).value("ingest.Root")
    require(subtree == "", "not a whole-tree capture")
    pins = [ids[key] for key in steps
            if Reader(get(key)).value("ingest.Step")[0] == "elaborator:lean-compiler-syntax"]
    return _data_hash(("Impact", 0, [root, census, *target, pins]))


def strict_metadata(data, steps, ids, get):
    # _modules already bound the role table to the compiler catalog and
    # verified all call tables against their checked program members.
    derived, programs, calls = {}, {}, {}
    for step in steps:
        if step["plugin"] != "elaborator:lean-compiler-syntax":
            continue
        for output in step["outputs"]:
            key = output["id"]
            if key.startswith("lean.roles:"):
                graph, rows = fields_of(_decode(_decode(get(key)[2:])), "DependencyRoles")
                require(graph == data["graph"], "detached strict roles")
                for row in rows:
                    name, _, _, flag = fields_of(row, "Roles")
                    require(name not in derived and type(flag) is bool, "invalid derivation flag")
                    derived[name] = flag
            if key.startswith(CALL):
                name, entry, domain, rows = fields_of(_hashed(key, CALL, get),
                                                      "lean.checked.ScalarDefinition")
                require(domain == [] and type(rows) is list and len(rows) == 1,
                        "expected a nullary scalar program")
                args, encoded = fields_of(rows[0], "lean.checked.ScalarCall")
                value = parse(encoded)
                require(args == [] and type(value) is dict and set(value) == {"int"}
                        and type(value["int"]) is int, "unexpected strict scalar call")
                require(name not in programs and data["checked"][name]["linkedMembers"],
                        "unbound or duplicate strict program")
                # Canon SemObject.defn, zero type parameters, Ty.int.
                # Authority.latentEffects is empty for this non-arrow type.
                raw = get(entry)
                require(raw.startswith(b"\x02\x00\x00") and len(raw) > 3 and digest(raw) == ids[entry],
                        "unsupported strict program type or content")
                programs[name] = dict(id=entry, content=ids[entry], type="int", entryEffects=[])
                calls[name] = dict(name=name, id=entry, calls=[dict(args=[], result=value)],
                                   agreement="exhaustive")
    require(derived.keys() == data["decls"].keys(), "missing strict dependency roles")
    require(programs.keys() == {n for n, r in data["checked"].items() if r["linkedMembers"]},
            "incomplete strict programs")
    return derived, programs, calls


def strict_reference(report, target, modules, sources, ids, get):
    """Reconstruct the challenged impact fields without reading an RPC answer."""
    from shared_theorem_join import _Index
    scope = _Index(modules, get).diagnostic(report["root"], target, sources)
    require(not scope["ambiguousOwners"], "ambiguous strict reference")
    steps = {row["path"]: row["steps"] for row in report["entries"]}
    metadata, proofs, declarations = {}, [], []
    for row in scope["possibleDeclarations"]:
        m, n = row["module"], row["name"]
        data = modules[m]
        if m not in metadata:
            metadata[m] = strict_metadata(data, steps[data["path"]], ids, get)
        derived, programs, _ = metadata[m]
        d = data["decls"][n]
        require(m in MODULES and n in NAMES and MODULES[m] + NAMES[n] in QUESTIONS["references"]
                and row["kind"] in ("definition", "theorem") and row["unsafe"] is False,
                "unexpected strict binding")
        for edge in row["dependencies"]:
            candidates = edge.pop("ownerCandidates")
            require(len(candidates) <= 1, "ambiguous strict dependency")
            owner = candidates[0] if candidates else None
            edge.update(module=owner, graph=modules[owner]["graph"] if owner else None)
        member = data["proof"] if n in data["checked"] else None
        if member is None:
            row["unknown"].append("checkedMember")
        if row["kind"] == "theorem":
            proofs.append(dict(module=m, name=n))
        elif n not in programs:
            row["unknown"].append("storedProgramAndEffects")
        origin = "derivedOperation" if derived[n] else "sourceRange" if d["range"] else "noSourceRange"
        declarations.append(dict(row, graph=data["graph"], range=d["range"] or None, origin=origin,
                                 derivedOperation=derived[n], rolesKnown=True, checkedMember=member,
                                 storedProgram=programs.get(n), typeHash=str(d["typeHash"]),
                                 bodyHash=None if d["bodyHash"] < 0 else str(d["bodyHash"])))
    # The frozen strict success includes the target's own checked program.
    # A truthfully reported absence still leaves this challenge unsatisfied.
    module, name = target
    calls = metadata[module][2]
    require(modules[module]["proof"] and set(calls) == {name}, "missing checked target program")
    return dict(impactSha256=impact_pin(report["root"], target, ids, get), wholeTreeTraceChecked=True,
                checkedDefinitions=[dict(calls[name], module=module)],
                compiler=report["leanVersion"], unindexedLean=scope["unindexedLean"],
                unindexedImports=scope["unindexedImports"], affectedDeclarations=declarations,
                affectedProofs=proofs, affectedTheorems=[p["name"] for p in proofs])


def validate(batch, folder, backup):
    from shared_theorem_join import _modules
    require(batch["schema"] == "lean.dependencies.v2" and batch["commit"] == source_commit()
            and encode(batch["revision"]) == b"2" and encode(batch["questions"]) == encode(QUESTIONS)
            and encode(batch["tasks"]) == encode(tasks(batch["root"])), "changed challenge or host source")
    require(batch["consumers"] == SHARED_CONSUMERS and _digest(folder / "observations.json") == batch["observation"]
            and batch["files"] == {p: _digest(folder / p) for p in ("inventory.json", "sources.json", "store.db")}
            and batch["tools"] == {HOST: _digest(BUILD / HOST), INDEX: _digest(BUILD / INDEX),
                                  "lean.catalog": _digest(folder / "lean.catalog")}, "changed capture or tools")
    report = parse((folder / "inventory.json").read_bytes())
    hashes = report["toolHashes"]
    require(report["root"] == batch["root"] and report["snapshot"] == batch["snapshot"]
            and encode(report["revision"]) == b"2" and hashes[0] == batch["tools"][HOST]
            and set(batch["tools"].values()) <= set(hashes), "wrong subject")
    records = parse((folder / "sources.json").read_bytes())
    files = {p: (mode, blob) for p, (mode, blob, _) in records.items()}
    sources = {p: bytes.fromhex(data) for p, (_, _, data) in records.items()}
    with snapshot(folder / "store.db", 2, batch["snapshot"], batch["foundation"],
                  history_pin=batch["history"], copy_to=backup) as (ids, get):
        authenticate(report, repo="example", commit=batch["fixture"], tree=batch["tree"], files=files,
                     sources=sources, exclusions=[], tool_hashes=hashes, ids=ids, get=get)
        catalog = (folder / "lean.catalog").read_bytes()
        observation = (folder / "observations.json").read_bytes()
        require(digest(catalog) == batch["tools"]["lean.catalog"] and digest(observation) == batch["observation"],
                "changed strict compiler evidence")
        modules = _modules(catalog, parse(observation)["modules"], report, sources, ids, get)
        evidence = {m: modules[m] for m in RECEIPTS}
        target = ("Fixture.Right", "shared")
        strict = {target: strict_reference(report, target, modules, sources, ids, get)}
    return report, sources, evidence, strict


def selected(batch, folder, db, report, sources, diagnostic, params):
    from shared_theorem_join import join_shared_theorems
    with snapshot(db, 2, batch["snapshot"], batch["foundation"], history_pin=batch["history"]) as (ids, get):
        joined = join_shared_theorems(
            observation=(folder / "observations.json").read_bytes(), observation_sha256=batch["observation"],
            catalog=(folder / "lean.catalog").read_bytes(), catalog_sha256=batch["tools"]["lean.catalog"],
            diagnostic=diagnostic, root=batch["root"], target=(params["path"][:-5].replace("/", "."), params["name"]),
            consumers=batch["consumers"], inventory=report, sources=sources, ids=ids, get=get)
    require(joined["diagnosticOnly"] is True, "unexpected authority")
    rows = []
    for consumer in joined["consumers"]:
        m = MODULES[consumer["module"]]
        for t in consumer["theorems"]:
            if t["name"] in (EQ, "sharedWitness", "sharedDenied"):
                callers = sorted(m + NAMES[e["caller"]] for e in t["edges"] if e["caller"] in NAMES)
                rows.append([m, NAMES[t["name"]], MODULES[t["selectedOwner"]], MODULES[t["proofOwner"]], callers])
    return sorted(rows), encode(joined)


def owner_letters(row):
    owners = row["ownerCandidates"]
    require(type(owners) is list and owners == sorted(set(owners)), "bad owner set")
    return sorted(MODULES[m] for m in owners)


def possible(report, params):
    require(set(report) == {"scope", "target", "root", "subtree", "possibleDeclarations",
                            "ambiguousOwners", "unindexedLean", "unindexedImports"}
            and report["root"] == params["root"] and report["subtree"] == ""
            and report["scope"] == "conservativeIndexedDependencies"
            and report["target"] == dict(module=params["path"][:-5].replace("/", "."), name=params["name"]),
            "unexpected diagnostic scope or evidence")
    members, edges, conflicts, seen = [], [], [], set()
    for row in report["possibleDeclarations"]:
        key = row["module"], row["name"]
        require(key not in seen and set(row) == {"module", "name", "kind", "unsafe", "path",
                                                 "dependencies", "unknown"}
                and row["path"] == key[0].replace(".", "/") + ".lean"
                and type(row["unknown"]) is list and set(row["unknown"]) <= {"dependencyRoles", "dependencyOwner"},
                "bad diagnostic declaration")
        seen.add(key)
        label = MODULES.get(key[0], "") + NAMES.get(key[1], "")
        if key[1] in NAMES:
            require(label in QUESTIONS["references"] and row["unsafe"] is False and
                    row["kind"] == ("definition" if label in QUESTIONS["definitions"] else "theorem"),
                    "unknown named binding")
            members.append(label)
        names = set()
        for edge in row["dependencies"]:
            require(set(edge) == {"name", "ownerCandidates", "type", "body", "family"}
                    and edge["name"] not in names and type(edge["type"]) is bool
                    and all(edge[k] is None or type(edge[k]) is bool for k in ("body", "family")),
                    "duplicate or enriched diagnostic edge")
            names.add(edge["name"])
            if edge["name"] == EQ and key[1] in NAMES:
                owners = owner_letters(edge)
                require(len(owners) == 1 or "dependencyOwner" in row["unknown"], "unmarked uncertain owner")
                edges.append([label, owners, edge["type"], edge["body"], edge["family"]])
    seen = set()
    for row in report["ambiguousOwners"]:
        key = row["scope"], row["name"]
        require(key not in seen and set(row) == {"scope", "name", "ownerCandidates"}, "bad conflict")
        seen.add(key)
        if key[0] == "Fixture.SharedJoin" and key[1] in (EQ, "sharedWitness"):
            conflicts.append([NAMES[key[1]], owner_letters(row)])
    return dict(members=sorted(members), edges=sorted(edges), conflicts=sorted(conflicts))


def receipts(module, result, evidence):
    data = evidence[module]
    checked = data["checked"]
    require(data["proof"] and data["path"] == module.replace(".", "/") + ".lean",
            "missing or detached receipt for challenged module")
    subjects = {n: letter for n, letter in NAMES.items() if letter in RECEIPTS[module]}
    declarations = {n for n, r in data["decls"].items() if r["kind"] == 2 and not r["unsafe"]}
    require(len(subjects) == len(RECEIPTS[module]) and subjects.keys() <= declarations,
            "missing or ambiguous receipt subject")
    proof, = result["proofs"]
    require(proof["module"] == module and type(proof["checked"]) is int
            and proof["checked"] == len(proof["matches"]), "wrong proof population")
    prefix = MODULES[module]
    out = {prefix + n: None for n in RECEIPTS[module]}
    seen = set()
    verified = {n: row for n, row in checked.items() if row["role"] == 0}
    for row in proof["matches"]:
        name = row["name"]
        require(set(row) == {"name", "type", "axioms"} and name not in seen
                and type(row["type"]) is str and row["type"] and type(row["axioms"]) is list,
                "bad checked member")
        require(name in verified and verified[name]["typeHash"] == digest(row["type"].encode())
                and verified[name]["assumptions"] == row["axioms"], "different stored theorem")
        seen.add(name)
        if name in subjects:
            key = prefix + subjects[name]
            out[key] = sorted({"Classical.choice": "+", "untrusted": "-"}[a] for a in row["axioms"])
    require(seen == verified.keys(), "incomplete checked theorem set")
    return out


def impact_target(params):
    module = params.get("module") or params["path"][:-5].replace("/", ".")
    return module, params["impact"]


def project(call, reply, evidence=None, strict=None):
    require(reply["jsonrpc"] == "2.0" and encode(reply["id"]) == b"1", "wrong RPC envelope")
    if "error" in reply:
        error = reply["error"]
        # Only the frozen path query admits a visibility refusal. A plausible
        # message must never replace a reconstructed successful impact.
        root = call["params"].get("root")
        require(set(reply) == {"jsonrpc", "id", "error"} and type(root) is str and root
                and call == dict(method=STRICT, params=dict(PATH_IMPACT, root=root))
                and (strict is None or impact_target(call["params"]) not in strict)
                and type(error) is dict and set(error) == {"code", "data", "message"}
                and encode(error["code"]) == b"1" and error["data"] is None
                and type(error["message"]) is str and re.fullmatch(
                    r"multiple visible definitions of " + re.escape(EQ) +
                    r" in Fixture(?:\.Shared(?:Join|Reverse))?", error["message"]), "unexpected refusal")
        return ["ambiguous", NAMES[EQ]]
    require(set(reply) == {"jsonrpc", "id", "result"}, "missing or mixed result")
    result = reply["result"]
    if call["method"] == INSPECT:
        return possible(result, call["params"])
    if "impact" not in call["params"]:
        return receipts(call["params"]["module"], result, evidence)
    target = impact_target(call["params"])
    require(strict and target in strict, "unexpected strict success")
    expected = strict[target]
    require(encode({k: result[k] for k in expected if k in result}) == encode(expected),
            "strict result differs from compiler and stored impact")
    return ["ok", sorted(MODULES[r["module"]] + NAMES[r["name"]] for r in result["affectedProofs"])]


def release_host(exe):
    """Release only the private host copy after verifying its exit and bytes.

    Windows can briefly retain an image mapping after the process exits.
    Retry unlink alone, never the RPC, snapshot check or verdict. Propagate
    persistent failures before the caller writes a transcript or seal.
    """
    for delay in (0, 0.05, 0.2, 0.5, 1.0):
        if delay:
            time.sleep(delay)
        try:
            exe.unlink()
            return
        except OSError as error:
            if getattr(error, "winerror", None) not in (5, 32, 33) or delay == 1.0:
                raise


def run_call(directory, db, batch, call):
    directory.mkdir()
    local = directory / "store.db"
    shutil.copyfile(db, local)
    exe = directory / HOST
    shutil.copy2(BUILD / HOST, exe)
    require(_digest(exe) == batch["tools"][HOST], "changed replay host")
    before = dict(jsonrpc="2.0", id=0, method="rev.get", params={})
    requests = [before, dict(jsonrpc="2.0", id=1, **call), dict(before, id=2)]
    # No reviewer material, expectations or specification reaches the host.
    env = dict(os.environ, NOEMA_RUNS_DIR=str(directory / "runs"))
    proc = subprocess.run([exe, "--db", local, "rpc"], cwd=directory, env=env,
                          input=b"".join(encode(r) + b"\n" for r in requests), capture_output=True)
    require(proc.returncode == 0 and _digest(exe) == batch["tools"][HOST], "host failed or changed")
    release_host(exe)
    first, response, last = proc.stdout.splitlines()
    for serial, raw in [(0, first), (2, last)]:
        item = parse(raw)
        require(set(item) == {"id", "jsonrpc", "result"} and item["jsonrpc"] == "2.0"
                and encode(item["id"]) == encode(serial) and item["result"]["snapshot"] == batch["snapshot"]
                and encode(item["result"]["rev"]) == encode(batch["revision"]), "changed observed revision")
    return response


def observe(batch, args):
    folder = args.batch.parent
    raw_file = args.producer.with_name(args.producer.name + ".rpc")
    answers, replies = {}, []
    with tempfile.TemporaryDirectory(prefix="dependency-observation-") as scratch:
        directory = Path(scratch).resolve()
        backup = directory / "initial.db"
        report, sources, evidence, strict = validate(batch, folder, backup)
        for i, task in enumerate(batch["tasks"]):
            call, = task["inputs"]
            raw = run_call(directory / str(i), backup, batch, call)
            replies.append(raw)
            reply = parse(raw)
            answers[task["id"]] = project(call, reply, evidence, strict)
            if call["method"] == INSPECT:
                choices, joined = selected(batch, folder, backup, report, sources, reply["result"], call["params"])
                if i == 0:
                    answers[task["id"]]["selections"] = choices
                replies.append(joined)
    transcript = b"\n".join(replies) + b"\n"
    if args.mode == "observe":
        with raw_file.open("xb") as stream:
            stream.write(transcript)
    else:
        require(raw_file.read_bytes() == transcript, "raw dependency replay changed")
    return answers


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["questions", "observe", "judge"])
    parser.add_argument("folder", type=Path)
    parser.add_argument("--producer", type=Path)
    parser.add_argument("--reviewer", type=Path)
    parser.add_argument("--pins", nargs="+", required=True)
    args = parser.parse_args()
    args.batch = external(args.folder) / "batch.json"
    if args.mode == "questions":
        raw = args.batch.read_bytes()
        require(args.pins == [digest(raw)] and encode(parse(raw)["questions"]) == encode(QUESTIONS),
                "changed anonymous challenge")
        print(encode(QUESTIONS).decode())
        return
    require(args.producer and (args.mode == "judge") == bool(args.reviewer), "wrong seal paths")
    args.producer = external(args.producer)
    if args.reviewer:
        args.reviewer = external(args.reviewer)
    require(all(not p.is_relative_to(args.batch.parent) for p in (args.producer, args.reviewer) if p),
            "seals must be separate from the capture")
    challenge = runpy.run_path(str(HERE / "challenge-formal-files.py"))["challenge"]
    challenge(args, observe)
    if args.mode == "judge":
        print("Pointwise dependency projections only. Source equality and translation remain unproved.")


if __name__ == "__main__":
    main()
