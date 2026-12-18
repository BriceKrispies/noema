r"""Double-blind challenges for Lean functions on scalars, lists and records.

Use a trusted project and compiler. See AGENTS.md for role isolation. A batch is
{"commit": ..., "root": ..., "tasks": [{"id": ..., "spec": ..., "inputs": [...],
 "name": ..., "module": ..., "path": ..., "sha256": ..., "domain": ..., "result": ...}]}.
A string domain takes one value per input, including a whole list for "List Nat".
Nat and Int challenge literals and answers admit up to 4096 magnitude bits.
This finite review budget does not restrict a quantified source theorem.
A nonempty array of domains takes one argument array per input, in curried order.
For example, "domain": ["Nat", "UInt8"], "inputs": [[12, 255], [7, 0]].
Equalities are axiom-free by default. Optional "sourceAxioms" pins the exact
standard axioms that both the original declarations and every derived equality
must report. The judge counts these separately from axiom-free checks.
A closed record value uses domain [] and one input row [[]]. For a binary
Boolean equality observation, "name" pins the method and an optional
"dictionary" pins the source instance whose BEq.beq must be that method.
A single {"record":"M.R","fields":["Nat","UInt8"]} domain takes one array
of constructor fields per input. The source constructor is M.R.mk.
Records can contain Nat, Int, UInt8, Bool, String and other finite records.
The same schema can describe a result, with fields in constructor order.
For a flat parameterized projection, include the concrete scalar arguments
in binder order, e.g. {"record":"M.Box","args":["Nat"],"fields":["Nat"]}.
All fields must be the instantiated source types, including unused fields.
The result of a parameterized projection must be a scalar.
Keep the batch and both sealed files outside the project. Record its digest BEFORE
running either role. Record both sealed digests externally BEFORE opening either.
This tool checks commitments, not the identities or isolation of the participants.

  python scripts/check-blind-lean.py questions BATCH
  python scripts/check-blind-lean.py seal BATCH REVIEWER < answers.json
  python scripts/check-blind-lean.py observe BATCH PRODUCER --db STORE
  python scripts/check-blind-lean.py judge BATCH REVIEWER PRODUCER --db STORE \
      --pins BATCH_HASH REVIEWER_HASH PRODUCER_HASH --allow-build

The built-in reviewer privately forms answers mapping ids to results in input order.
The seal command illustrates the format. To commit without a shared file, the reviewer
uses an in-memory computation, gives the coordinator only the hash, and retains:
  json.dumps(dict(role="reviewer", batch=BATCH_HASH, salt=secrets.token_hex(32),
                  answers=answers), sort_keys=True, separators=(",", ":")).encode()
After both commitments are recorded, save the revealed bytes without a newline.
The producer is the pinned store query. The coordinator alone runs judge.
Judge rebuilds the original Git revision and checks each proposed equality by rfl.
A successful check is pointwise evidence, never a proof about all inputs or edits.
"""
import argparse
from contextlib import contextmanager
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import re
import secrets
import subprocess
import sys
import tempfile


REPO = Path(__file__).resolve().parents[1]
EXE = ".exe" if os.name == "nt" else ""
SCALARS = {"Nat": "int", "Int": "int", "UInt8": "u8", "Bool": "bool", "String": "str"}
TYPES = set(SCALARS) | {"List Nat", "List UInt8"}
MAX_INTEGER_BITS = 4096


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def unique(pairs):
    d = dict(pairs)
    require(len(d) == len(pairs), "duplicate field")
    return d


def parse(raw):
    return json.loads(raw, object_pairs_hook=unique)


def encode(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()


def digest(raw):
    return sha256(raw).hexdigest()


def run(cwd, *args, env=None, data=None):
    proc = subprocess.run(args, input=data, cwd=cwd, env=env, capture_output=True)
    if proc.returncode:
        detail = (proc.stdout + proc.stderr)[-1200:].decode("utf8", "replace")
        raise ValueError(f"{args[0]} failed: {detail}")
    return proc.stdout


def git(cwd, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_") or k.startswith("GIT_CONFIG_")}
    return run(cwd, "git", "--no-replace-objects", "-c", "core.autocrlf=false",
               "-c", "core.hooksPath=" + os.devnull, *args, env=env)


def container(ty):
    return type(ty) is dict and set(ty) in ({"list"}, {"option"})


def record_types(ty):
    """Return checked, distinct layouts in dependency order, even for unused fields."""
    done, visiting = {}, set()
    remaining = 4096

    def visit(t, depth=0):
        nonlocal remaining
        remaining -= 1
        require(remaining >= 0 and depth <= 32, "record description too large")
        if container(t):
            require(visiting, "containers are field types")
            visit(next(iter(t.values())), depth + 1)
            return
        if type(t) is str:
            require(t in (SCALARS if visiting else TYPES), "unsupported type")
            return
        require(type(t) is dict and set(t) in ({"record", "fields"}, {"record", "fields", "args"})
                and type(t["record"]) is str and
                re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", t["record"]) and
                type(t["fields"]) is list and 0 < len(t["fields"]) <= 64, "invalid record domain")
        name = t["record"]
        if "args" in t:
            require(not visiting and type(t["args"]) is list and 0 < len(t["args"]) <= 32 and
                    all(type(a) is str and a in SCALARS for a in t["args"] + t["fields"]),
                    "expected a flat record with scalar parameters and fields")
        require(name not in visiting, "cyclic record description")
        visiting.add(name)
        for field in t["fields"]:
            visit(field, depth + 1)
        visiting.remove(name)
        require(done.setdefault(name, t) == t, "conflicting record layouts")

    visit(ty)
    return list(done.values())


def check_value(ty, v):
    record_types(ty)
    check_data(ty, v)


def check_data(ty, v):
    if container(ty):
        require(type(v) is list and len(v) <= (1 if "option" in ty else 100), "invalid container")
        for item in v:
            check_data(next(iter(ty.values())), item)
        return
    if type(ty) is dict:
        require(type(v) is list and len(v) == len(ty["fields"]), "wrong field count")
        for field, item in zip(ty["fields"], v):
            check_data(field, item)
        return
    if ty.startswith("List "):
        require(type(v) is list and len(v) <= 100, "invalid list")
        for item in v:
            check_data(ty[5:], item)
    elif ty == "String":
        require(type(v) is str and len(v) <= 4096 and not re.search(r"[\ud800-\udfff]", v),
                "expected a Unicode scalar string")
    elif ty == "Bool":
        require(type(v) is bool, "expected a Boolean")
    elif ty == "UInt8":
        require(type(v) is int and 0 <= v < 256, "invalid byte")
    else:
        require(type(v) is int and (ty == "Int" or (ty == "Nat" and v >= 0)),
                "invalid integer or natural number")
        require(v.bit_length() <= MAX_INTEGER_BITS, "integer exceeds challenge bit budget")


def typed_arguments(domain, value):
    """Use the domain, never the shape of a value, to distinguish list inputs from argument rows."""
    if type(domain) in (str, dict):
        domain, value = [domain], [value]
    require(type(domain) is list, "expected a type or argument list")
    require(type(value) is list and len(value) == len(domain), "incorrect argument count")
    args = list(zip(domain, value))
    for ty, arg in args:
        check_value(ty, arg)
    return args


def pinned_scope(commit, root):
    """Match Repo.treeKeyOf: the whole source tree plus an optional path."""
    require(re.fullmatch("[0-9a-f]{40}", commit), "expected a pinned Git revision")
    tree = git(REPO, "rev-parse", commit + "^{tree}").decode().strip()
    match = re.fullmatch(r"ingest\.root:[^:]+:" + re.escape(tree) +
                         r"(?::([^:\\\0]+))?:[a-f0-9]{64}", root)
    require(match, "root does not name the pinned tree")
    scope = match[1] or ""
    if scope:
        path = PurePosixPath(scope)
        require(path.parts and path.as_posix() == scope and not path.is_absolute() and
                ".." not in path.parts, "invalid root path")
    return scope


class GitTask(dict):
    """Attach the compiler digest without adding a caller-supplied batch field."""

    def __init__(self, task, commit):
        super().__init__(task)
        blob = git(REPO, "cat-file", "blob", commit + ":" + self["path"])
        require(digest(blob) == self["sha256"], "source hash differs from Git")
        # Match Proof.verifyStep's String.fromUTF8? and String.crlfToLf.
        self.source_lf = digest(blob.decode("utf-8").replace("\r\n", "\n").encode("utf-8"))


def source_lf(task):
    # Standalone proof templates also take plain, already LF-keyed records.
    return getattr(task, "source_lf", task["sha256"])


def eval_prefix(task):
    return "lean.eval." + source_lf(task) + "."


def validate(batch):
    require(set(batch) == {"commit", "root", "tasks"}, "invalid batch")
    scope = pinned_scope(batch["commit"], batch["root"])
    ids = set()
    tasks = []
    require(type(batch["tasks"]) is list and batch["tasks"], "no challenges")
    for t in batch["tasks"]:
        required = {"id", "spec", "inputs", "name", "module", "path", "sha256", "domain", "result"}
        require(required <= set(t) <= required | {"dictionary", "sourceAxioms", "observation"},
                "invalid challenge fields")
        if "observation" in t:
            require(t["observation"] == "Decidable.decide" and "dictionary" not in t,
                    "unsupported observation")
        if "sourceAxioms" in t:
            pin = t["sourceAxioms"]
            require(type(pin) is list and pin and all(type(a) is str for a in pin)
                    and len(set(pin)) == len(pin) and set(pin) <= {"Classical.choice", "propext", "Quot.sound"},
                    "invalid source axiom pin")
        if t["domain"] == []:
            require(type(t["result"]) is dict and t["inputs"] == [[]],
                    "a closed record needs exactly one empty argument row")
        if "dictionary" in t or "observation" in t:
            ds = t["domain"]
            require(type(ds) is list and len(ds) == 2 and type(ds[0]) is dict and ds[0] == ds[1]
                    and t["result"] == "Bool" and t.get("dictionary") != t["name"],
                    "expected a binary Boolean method on one record type")
        require(re.fullmatch("[a-z0-9]{1,24}", t["id"]) and t["id"] not in ids, "bad or duplicate id")
        ids.add(t["id"])
        require(isinstance(t["spec"], str) and t["spec"].strip(), "missing independent specification")
        for k in ["module", "name"] + (["dictionary"] if "dictionary" in t else []):
            require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", t[k]),
                    "unsupported Lean identifier")
        path = PurePosixPath(t["path"])
        require(not scope or path == PurePosixPath(scope) or PurePosixPath(scope) in path.parents,
                "module is outside the pinned subtree")
        suffix = t["module"].replace(".", "/") + ".lean"
        require(path.as_posix() == t["path"] and not path.is_absolute() and ".." not in path.parts
                and not any(c in t["path"] for c in "\\:\0") and
                (t["path"] == suffix or t["path"].endswith("/" + suffix)), "invalid module path")
        tasks.append(GitTask(t, batch["commit"]))
        layouts = {}
        domains = t["domain"] if type(t["domain"]) is list else [t["domain"]]
        for ty in [*domains, t["result"]]:
            for rec in record_types(ty):
                if "args" in rec:
                    require(rec is t["domain"] and type(t["result"]) is str and t["result"] in SCALARS,
                            "expected a unary parameterized projection")
                require(layouts.setdefault(rec["record"], rec) == rec, "conflicting record layouts")
        require(type(t["inputs"]) is list and t["inputs"], "no inputs")
        for v in t["inputs"]:
            typed_arguments(t["domain"], v)
    return dict(batch, tasks=tasks)


def validate_answers(batch, answers):
    require(type(answers) is dict and set(answers) == {t["id"] for t in batch["tasks"]},
            "answer set differs from challenge")
    for t in batch["tasks"]:
        rows = answers[t["id"]]
        require(type(rows) is list and len(rows) == len(t["inputs"]), "incorrect result count")
        for v in rows:
            check_value(t["result"], v)


def seal(path, role, batch_hash, answers):
    data = encode(dict(batch=batch_hash, role=role, salt=secrets.token_hex(32), answers=answers))
    with path.open("xb") as f:
        f.write(data)
    print(digest(data))


def reveal(data, role, batch, batch_hash):
    record = parse(data)
    require(set(record) == {"role", "salt", "batch", "answers"} and record["role"] == role and
            record["batch"] == batch_hash and re.fullmatch("[0-9a-f]{64}", record["salt"]),
            "wrong role, batch or salt")
    validate_answers(batch, record["answers"])
    return record["answers"]


def wire(ty, value, prefix):
    if container(ty):
        check_data(ty, value)
        key, elem = next(iter(ty.items()))
        tag = prefix + key.title()
        out = {"con": dict(type=tag, ctor=0, args=[])}
        for item in reversed(value):
            args = [wire(elem, item, prefix)] + ([out] if key == "list" else [])
            out = {"con": dict(type=tag, ctor=1, args=args)}
        return out
    if type(ty) is dict:
        check_value(ty, value)
        return {"con": {"type": prefix + ty["record"], "ctor": 0, "args": [
            wire(field, item, prefix) for field, item in zip(ty["fields"], value)]}}
    if ty.startswith("List "):
        out = {"con": {"type": prefix + "List", "ctor": 0, "args": []}}
        for x in reversed(value):
            out = {"con": {"type": prefix + "List", "ctor": 1, "args": [wire(ty[5:], x, prefix), out]}}
        return out
    return {SCALARS[ty]: value}


def unpack(ty, value, prefix):
    if container(ty):
        key, elem = next(iter(ty.items()))
        xs = []
        while True:
            con = value["con"]
            require(con["type"] == prefix + key.title() and type(con["ctor"]) is int
                    and con["ctor"] in (0, 1) and type(con["args"]) is list and
                    len(con["args"]) == con["ctor"] * (2 if key == "list" else 1), "bad container")
            if not con["ctor"]:
                return xs
            require(len(xs) < 100, "oversized list")
            xs.append(unpack(elem, con["args"][0], prefix))
            if key == "option":
                return xs
            value = con["args"][1]
    if type(ty) is dict:
        con = value["con"]
        require(con["type"] == prefix + ty["record"] and type(con["ctor"]) is int and
                con["ctor"] == 0 and type(con["args"]) is list and
                len(con["args"]) == len(ty["fields"]), "unexpected record constructor")
        return [unpack(field, arg, prefix) for field, arg in zip(ty["fields"], con["args"])]
    if ty.startswith("List "):
        xs = []
        while value != wire(ty, [], prefix):
            require(len(xs) < 100, "oversized list")
            head, value = value["con"]["args"]
            xs.append(unpack(ty[5:], head, prefix))
        return xs
    return value[SCALARS[ty]]


def type_arguments(t):
    return t["domain"].get("args", []) if type(t["domain"]) is dict else []


def query_binding(t):
    if "observation" in t:
        return dict(name=t["name"], observation=t["observation"])
    if "dictionary" in t:
        return dict(name=t["dictionary"], observation="BEq.beq")
    return dict(name=t["name"])


def entry_name(t):
    return t["name"] + (".decEq._decision" if "observation" in t else "")


def checked_row(t, report):
    prefix = eval_prefix(t)
    if "observation" in t:
        require(report["checkedDefinitions"] == [], "decision is a restricted observation")
        row, = report["checkedObservations"]
        require(row["name"] == t["name"] and row["observation"] == "Decidable.decide"
                and row["carrier"] == t["domain"][0]["record"] and row["method"] == t["name"] + ".decEq"
                and row["agreement"] == "derivedDecision", "unexpected decision")
    elif "dictionary" in t:
        require(report["checkedDefinitions"] == [], "dictionary is not an executable method")
        row, = report["checkedObservations"]
        require(row["name"] == t["dictionary"] and row["observation"] == "BEq.beq"
                and row["carrier"] == t["domain"][0]["record"] and row["method"] == t["name"],
                "unexpected dictionary projection")
    else:
        row, = report["checkedDefinitions"]
        require(row["name"] == t["name"], "unexpected definition")
    require(row["module"] == t["module"] and row["id"] == prefix + entry_name(t),
            "unexpected executable binding")
    check_agreement(t, row)
    return row


def check_agreement(t, row):
    if t["domain"] == []:
        require(row.get("agreement") == "closedKernelDefEq", "expected a kernel-checked closed result")
    require((row.get("agreement") == "parametricProjection") == bool(type_arguments(t)),
            "wrong projection agreement for type arguments")


def observe(batch, db):
    # No reviewer answers, descriptions or result hints go to this process.
    exe = REPO / ".lake/build/bin" / ("noema" + EXE)
    answers = {}
    serial = 0
    with subprocess.Popen([exe, "--db", db.resolve(strict=True), "rpc"], cwd=REPO,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            for t in batch["tasks"]:
                answers[t["id"]] = rows = []
                for v in t["inputs"]:
                    serial += 1
                    prefix = eval_prefix(t)
                    args = [wire(ty, arg, prefix) for ty, arg in typed_arguments(t["domain"], v)]
                    params = dict(root=batch["root"], path=t["path"], arguments=args, **query_binding(t))
                    inst = {"typeArguments": type_arguments(t)} if type_arguments(t) else {}
                    params.update(inst)
                    # The constructor decoder reads type, ctor, args in wire order.
                    request = dict(jsonrpc="2.0", id=serial, method="lean.sourceDeclarations", params=params)
                    proc.stdin.write(json.dumps(request, ensure_ascii=False).encode() + b"\n")
                    proc.stdin.flush()
                    reply = parse(proc.stdout.readline())
                    require(reply.get("id") == serial and "error" not in reply,
                            f"call {serial} refused: {reply.get('error')}")
                    report = reply["result"]
                    require(report["sources"] == [{k: t[k] for k in ("path", "module", "sha256")}],
                            "unexpected source")
                    row = checked_row(t, report)
                    call = row["invocation"]
                    result = unpack(t["result"], call["result"], prefix)
                    check_value(t["result"], result)
                    require(encode(call) == encode(dict(args=args, result=wire(t["result"], result, prefix), **inst)),
                            "noncanonical result or different input")
                    rows.append(result)
        finally:
            proc.stdin.close()
            require(proc.wait() == 0, "query process failed")
    validate_answers(batch, answers)
    return answers


def source_type(ty):
    if container(ty):
        key, elem = next(iter(ty.items()))
        return f"({key.title()} {source_type(elem)})"
    if type(ty) is not dict:
        return ty
    name = "_root_." + ty["record"]
    return f"({name} {' '.join(ty['args'])})" if "args" in ty else name


def constructor(ty):
    return " ".join(["@_root_." + ty["record"] + ".mk", *ty.get("args", [])])


def source_function(t):
    if "observation" in t:
        typ = source_type(t["domain"][0])
        return f"(fun x y : {typ} => @Decidable.decide (x = y) (@_root_.{t['name']} x y))"
    return " ".join(["@_root_." + t["name"], *type_arguments(t)])


def projection_equation(t):
    carrier = source_type(t["domain"][0])
    return f"@BEq.beq {carrier} (@_root_.{t['dictionary']}) = {source_function(t)}"


def source_signature(task):
    # Infer the type from the unapplied constant before introducing any argument
    # or expected result. Otherwise Lean can silently insert a coercion.
    domain = task["domain"]
    inputs = domain if type(domain) is list else [domain]
    sig = " → ".join(map(source_type, [*inputs, task["result"]]))
    return f"(fun {{α : Type}} (_ : α) => α) ({source_function(task)}) = ({sig})"


def source_arg(ty, arg):
    if container(ty):
        key, elem = next(iter(ty.items()))
        values = [source_arg(elem, v) for v in arg]
        if key == "list":
            return f"([{', '.join(values)}] : {source_type(ty)})"
        return f"({'some ' + values[0] if values else 'none'} : {source_type(ty)})"
    if type(ty) is dict:
        fields = " ".join(source_arg(f, v) for f, v in zip(ty["fields"], arg))
        return f"({constructor(ty)} {fields})"
    if ty == "String":
        # Only emit numeric literals. A source string may itself contain Lean
        # commands, quotes, newlines, NUL, or non-BMP characters.
        chars = ", ".join(f"_root_.Char.ofNat {ord(c)}" for c in arg)
        return f"(_root_.String.ofList [{chars}])"
    if ty == "Bool":
        return "(_root_.Bool.true)" if arg else "(_root_.Bool.false)"
    return f"({arg} : {ty})"


def obligations(batch, answers):
    modules = sorted({t["module"] for t in batch["tasks"]})
    lines = ["import " + m for m in modules] + ["set_option autoImplicit false"]
    names = []
    for t in batch["tasks"]:
        if "sourceAxioms" in t:
            lines.extend(f"#print axioms _root_.{t[k]}" for k in ("name", "dictionary") if k in t)
    for t in batch["tasks"]:
        lines.append(f"example : {source_signature(t)} := rfl")
        if "dictionary" in t:
            name = f"blindProjection_{t['id']}"
            names.append(name)
            lines.extend([f"theorem {name} : {projection_equation(t)} := rfl", f"#print axioms {name}"])
        inputs = [ty for ty, _ in typed_arguments(t["domain"], t["inputs"][0])]
        for carrier in [*inputs, t["result"]]:
            for ty in record_types(carrier):
                # Check the unapplied constructor too. Coercions could otherwise
                # silently restrict the claimed input domain.
                sig = " → ".join(map(source_type, [*ty["fields"], ty]))
                lines.append(f"example : (fun {{α : Type}} (_ : α) => α) "
                             f"({constructor(ty)}) = ({sig}) := rfl")
        for i, v in enumerate(t["inputs"]):
            name = f"blindCheck_{t['id']}_{i}"
            names.append(name)
            out = answers[t["id"]][i]
            args = " ".join(source_arg(ty, arg) for ty, arg in typed_arguments(t["domain"], v))
            lines.append(f"theorem {name} : {source_function(t)} {args} = "
                         f"{source_arg(t['result'], out)} := rfl")
            lines.append(f"#print axioms {name}")
    return modules, names, ("\n".join(lines) + "\n").encode()


def check_owners(batch):
    """An imported helper can be called, but cannot masquerade as a root of the importing module."""
    lines = ["import Lean", *("import " + m for m in sorted({t["module"] for t in batch["tasks"]}))]
    for t in batch["tasks"]:
        lines.extend(["run_meta do", "  let env ← Lean.getEnv",
                      f'  let some m := env.getModuleIdx? "{t["module"]}".toName | throwError "missing source module"',
                      f'  unless env.getModuleIdxFor? "{t["name"]}".toName == some m do',
                      f'    throwError "wrong source module for {t["name"]}"'])
        if "dictionary" in t:
            lines.extend([f'  unless env.getModuleIdxFor? "{t["dictionary"]}".toName == some m do',
                          f'    throwError "wrong dictionary owner for {t["dictionary"]}"'])
    return ("\n".join(lines) + "\n").encode()


def check_origin(out, source):
    """Lake can map a module name to a different directory in the same checkout."""
    trace = out.with_suffix(".trace")
    require(trace.is_file() and trace.resolve() == trace, "missing Lake input trace")
    info = parse(trace.read_bytes())
    inputs = [Path(k) for k, _ in info["inputs"] if k.endswith(".lean")]
    require(info.get("synthetic") is False and inputs == [source] and source.resolve() == source,
            "Lake source does not match pinned import")


@contextmanager
def clean_build(batch, modules):
    # Rebuild trusted sources without reusing the plugin's catalog, worker or object files.
    env = dict(os.environ)
    for k in list(env):
        if k.startswith(("LEAN_", "LAKE_", "GIT_")):
            del env[k]
    with tempfile.TemporaryDirectory(prefix="blind-lean-") as temp:
        root = Path(temp).resolve()
        git(root, "clone", "--no-local", "--no-tags", "--no-checkout", "--", str(REPO), ".")
        git(root, "checkout", "--detach", batch["commit"])
        require(not (root / ".lake").exists(), "build directory already exists")
        system = Path(run(root, "lean", "--print-prefix", env=env).decode().strip()).resolve()
        lake = system / "bin" / ("lake" + EXE)
        lean = system / "bin" / ("lean" + EXE)
        env["PATH"] = str(system / "bin") + os.pathsep + env["PATH"]
        version = run(root, lean, "--version", env=env).decode().strip()
        require((root / "lean-toolchain").read_text().strip() == "leanprover/lean4:v" + version.split()[2].rstrip(","),
                "unexpected Lean version")
        run(root, lake, "--no-cache", "--rehash", "build", *("+" + m + ":olean" for m in modules), env=env)
        lib = root / ".lake/build/lib/lean"
        env["LEAN_PATH"] = str(lib)
        checked = {}
        for t in batch["tasks"]:
            path = root / t["path"]
            require(path.resolve() == path and digest(path.read_bytes()) == t["sha256"],
                    "build source mismatch")
            module = t["module"]
            require(checked.setdefault(module, path) == path, "ambiguous module source")
        # Recheck each selected module from its reviewed blob. Refuse an
        # alternate mapping before it can change a transitive dependency.
        for module, path in checked.items():
            out = lib / (module.replace(".", "/") + ".olean")
            require(out.is_file() and out.resolve() == out, "missing rebuilt module")
            check_origin(out, path)
            base = path.parents[module.count(".")]
            run(root, lean, "-t0", "-DwarningAsError=true", "-R", base, "-o", out, path, env=env)
        run(root, lean, "-t0", "-DwarningAsError=true", "--stdin", env=env, data=check_owners(batch))
        yield root, lean, env, version
        require(git(root, "rev-parse", "HEAD").decode().strip() == batch["commit"] and
                not git(root, "diff", "HEAD", "--name-only"), "source changed during kernel replay")


def audit_equalities(batch, names, report):
    """The source and each equation must have exactly the precommitted dependencies."""
    expected = []
    claims = []
    for t in batch["tasks"]:
        pin = t.get("sourceAxioms", [])
        if pin:
            expected.extend((t[k], pin) for k in ("name", "dictionary") if k in t)
        if "dictionary" in t:
            claims.append((f"blindProjection_{t['id']}", pin))
        claims.extend((f"blindCheck_{t['id']}_{i}", pin) for i in range(len(t["inputs"])))
    require([name for name, _ in claims] == names, "unexpected equation names")
    expected.extend(claims)
    require(len(report) == len(expected), "incomplete axiom audit")
    for (name, pin), line in zip(expected, report):
        if not pin:
            require(line == f"'{name}' does not depend on any axioms", f"unexpected axioms for {name}")
        else:
            match = re.fullmatch(re.escape(f"'{name}' depends on axioms: ") + r"\[([a-zA-Z0-9., ]+)\]", line)
            require(match and sorted(match[1].split(", ")) == sorted(pin),
                    f"axiom dependencies differ from the pin for {name}")
    return dict(axiomFreeEqualities=sum(not pin for _, pin in claims),
                dependentEqualities=sum(bool(pin) for _, pin in claims),
                sourceAxioms={t["id"]: t["sourceAxioms"] for t in batch["tasks"] if "sourceAxioms" in t})


def kernel(batch, answers):
    modules, names, proof = obligations(batch, answers)
    with clean_build(batch, modules) as (root, lean, env, version):
        report = run(root, lean, "-t0", "-DwarningAsError=true", "--stdin", env=env, data=proof).decode().splitlines()
        return dict(lean=version, proofSha256=digest(proof), **audit_equalities(batch, names, report))


def judge(batch, data, pins, db):
    require([digest(b) for b in data] == pins, "batch or sealed answer commitment changed")
    review = reveal(data[1], "reviewer", batch, pins[0])
    claimed = reveal(data[2], "producer", batch, pins[0])
    require(encode(observe(batch, db)) == encode(claimed), "live replay changed")
    differences = [{"id": key, "case": i} for key in review for i, v in enumerate(review[key])
                   if v != claimed[key][i]]
    checked = kernel(batch, claimed)
    return dict(ok=not differences, differences=differences, pins=pins, commit=batch["commit"],
                root=batch["root"], scope="listed inputs only", **checked)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cmds = p.add_subparsers(dest="mode", required=True)
    for mode in ("questions", "seal", "observe", "judge"):
        cmd = cmds.add_parser(mode)
        cmd.add_argument("batch", type=Path)
        if mode in ("seal", "observe"):
            cmd.add_argument("out", type=Path)
        if mode in ("observe", "judge"):
            cmd.add_argument("--db", type=Path, required=True)
        if mode == "judge":
            cmd.add_argument("reviewer", type=Path)
            cmd.add_argument("producer", type=Path)
            cmd.add_argument("--pins", nargs=3, required=True)
            cmd.add_argument("--allow-build", action="store_true", required=True,
                             help="authorize building the trusted pinned project outside the working tree")
    args = p.parse_args()
    raw = args.batch.read_bytes()
    batch = validate(parse(raw))
    if args.mode == "questions":
        print(encode([{k: t[k] for k in ("id", "spec", "inputs")} for t in batch["tasks"]]).decode())
    elif args.mode == "seal":
        answers = parse(sys.stdin.buffer.read())
        validate_answers(batch, answers)
        seal(args.out, "reviewer", digest(raw), answers)
    elif args.mode == "observe":
        seal(args.out, "producer", digest(raw), observe(batch, args.db))
    else:
        data = [raw, args.reviewer.read_bytes(), args.producer.read_bytes()]
        report = judge(batch, data, args.pins, args.db)
        print(json.dumps(report))
        return 0 if report["ok"] else 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
