"""Data-only semantic packages. The verifier, never the package, owns evidence."""
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(os.environ.get("NOEMA_BIN_DIR", ROOT / ".lake/build/bin"))


def require(ok, message):
    if not ok:
        raise ValueError(message)


def canonical(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":"))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def identity(value):
    return digest(canonical(value).encode())


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate manifest key")
    return obj


def command(name, *args):
    exe = BIN / (name + (".exe" if os.name == "nt" else ""))
    result = subprocess.run([exe, *args], capture_output=True, timeout=120)
    if result.returncode:
        raise ValueError((result.stderr + result.stdout)[-1400:].decode(errors="replace"))
    return result.stdout.decode()


def evaluate(db, calls):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "calls.json"
        path.write_bytes(canonical(calls).encode())
        result = json.loads(command("noema-packages", "eval", db, path))
    require([row[0] for row in result["results"]] == [row[0] for row in calls], "lost observations")
    return result


@dataclass(frozen=True)
class Package:
    db: Path
    snapshot: str
    descriptor: str
    model: str

    @property
    def manifest(self):
        return json.loads(self.descriptor)

    @property
    def key(self):
        return identity([self.snapshot, self.descriptor, self.model])

    def run(self, inputs):
        require(inputs and all(isinstance(k, str) and k for k in inputs), "empty case batch or key")
        entry = self.manifest["entry"]
        result = evaluate(self.db, [[k, entry, v] for k, v in inputs.items()])
        require(result["snapshot"] == self.snapshot, "stale model snapshot")
        return {k: v for k, v, steps in result["results"]}


def install(folder, store):
    """Install into a fresh store. No package code runs in the host interpreter."""
    m = json.loads((folder / "package.json").read_bytes(), object_pairs_hook=unique)
    require(set(m) == {"format", "language", "namespace", "entry", "dependency", "binding",
                       "guard", "effects", "assumptions", "domain"} and type(m["format"]) is int and
            m["format"] == 1, "invalid manifest or attempted evidence override")
    ns = m["namespace"]
    require(re.fullmatch("[a-z][a-z0-9_]*", ns) and
            re.fullmatch(ns + r"\.[A-Za-z][A-Za-z_0-9]*", m["entry"]), "invalid package entry")
    for key in ("dependency", "binding", "guard"):
        require(isinstance(m[key], dict) and m[key], "missing " + key)
    for key in ("language", "domain"):
        require(isinstance(m[key], str) and m[key].strip(), "missing " + key)
    for key in ("assumptions", "effects"):
        require(isinstance(m[key], list) and all(isinstance(x, str) and x.strip() for x in m[key]),
                "invalid " + key)
    src = (folder / "model.noema").read_bytes()
    descriptor = canonical(m)
    key = identity([descriptor, digest(src)])
    db = store / (key + ".db")
    store.mkdir(parents=True, exist_ok=True)
    require(not db.exists(), "installation needs a fresh store")
    # Validate the very same immutable bytes that are committed. The content
    # address also binds configuration changes that leave the executable alone.
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "model.noema"
        path.write_bytes(src)
        command("noema-packages", "validate", ns, path, m["entry"])
        command("noema-lang", "commit", "--in", path, "--db", db, "--author", "package-installer")
    command("noema-lang", "holes", "--db", db, "--root", m["entry"])
    command("noema-lang", "roundtrip", "--db", db, "--out", store / (key + ".noema"))
    snapshot = evaluate(db, [])["snapshot"]
    pkg = Package(db, snapshot, descriptor, digest(src))
    (store / (key + ".json")).write_bytes(canonical(dict(manifest=m, model=pkg.model,
        snapshot=snapshot, key=pkg.key)).encode())
    return pkg


def reopen(lock, expected_key):
    """Always obtain expected_key from the pinned consumer, never from the lock itself."""
    raw = json.loads(lock.read_bytes(), object_pairs_hook=unique)
    pkg = Package(lock.with_suffix(".db"), raw["snapshot"], canonical(raw["manifest"]), raw["model"])
    require(expected_key == pkg.key == raw["key"], "changed package lock")
    require(pkg.db.is_file() and evaluate(pkg.db, [])["snapshot"] == pkg.snapshot, "stale model snapshot")
    return pkg


def resolve(site, packages):
    """The frontend supplies source provenance and independently measured bindings."""
    if site.get("source"):
        return {"state": "source", "project": site["source"]}
    if site.get("refusal"):
        return {"state": "unknown", "reason": site["refusal"]}
    matches, reason = [], "no package for declaration"
    for pkg in packages:
        m = pkg.manifest
        if m["language"] != site["language"] or m["binding"].get("declaration") != site["declaration"]:
            continue
        if not site["matches"](m):
            reason = "binding or domain mismatch"
            continue
        matches.append(pkg)
    if len(matches) != 1:
        return {"state": "unknown", "reason": "ambiguous packages" if matches else reason}
    pkg, = matches
    m = pkg.manifest
    return dict(state="contract", key=pkg.key, entry=m["entry"], domain=m["domain"],
                effects=m["effects"], assumptions=m["assumptions"])


class Disagreement(ValueError):
    def __init__(self, case, argument, expected, actual):
        self.case = case
        self.witness = dict(case=case, argument=argument, expected=expected, actual=actual)
        super().__init__("model disagrees: " + canonical(self.witness))


@dataclass(frozen=True)
class Evidence:
    """Only the live differential checker produces these. No receipt import or trust flag."""
    context: str
    observations: tuple
    interval: tuple | None = None

    @property
    def level(self):
        return "bounded" if self.interval else "differential"

    def query(self, pkg, binding, environment, argument, output):
        if self.context != context(pkg, binding, environment):
            return "unknown"
        pair = identity([argument, output])
        return self.level if any(p == pair for _, p in self.observations) else "contract"

    @property
    def key(self):
        return identity([self.context, self.observations, self.interval])


def context(pkg, binding, environment):
    require(binding["state"] == "contract" and binding["key"] == pkg.key, "unresolved binding")
    return identity([pkg.key, binding, environment])


def compare(pkg, binding, environment, inputs, observed, *, interval=None):
    key = context(pkg, binding, environment)
    require(inputs and inputs.keys() == observed.keys(), "missing or extra oracle observations")
    if interval is not None:
        lo, hi = interval
        require(type(lo) is type(hi) is int and hi - lo + 1 == len(inputs) and
                all(type(x) is int and lo <= x <= hi for x in inputs.values()) and
                len(set(inputs.values())) == len(inputs), "integer domain is not exhaustive")
    answers = pkg.run(inputs)
    failed = [k for k in inputs if answers[k] != observed[k]]
    if failed:
        # Smallest actual counterexample in this independent batch, never an
        # invented or extrapolated expected output.
        k = min(failed, key=lambda x: (len(canonical(inputs[x]).encode()), x))
        raise Disagreement(k, inputs[k], observed[k], answers[k])
    return Evidence(key, tuple((k, identity([inputs[k], answers[k]])) for k in sorted(inputs)), interval)


def propose_integer_models(namespace, name, bounds, examples):
    """Generate pure decimal constant and x + k candidates from training examples.

    Bounds are a declared input contract. Examples do not establish that contract.
    The caller must install candidates and challenge them with separate observations.
    """
    require(all(re.fullmatch("[a-z][a-z0-9_]*", s) for s in (namespace, name)), "invalid identifier")
    low, high = bounds
    require(type(low) is type(high) is int and low <= high and examples, "invalid integer domain")
    pairs = []
    for x, y in examples:
        require(type(x) is int and low <= x <= high and str(int(y)) == y, "non-decimal example")
        pairs.append((x, int(y)))
    x, y = pairs[0]
    offset = y - x
    candidates = []
    if all(v == y for _, v in pairs):
        candidates.append(f"lit(int({y}))")
    if all(v - u == offset for u, v in pairs):
        candidates.append("N" if offset == 0 else f"prim(intAdd, [N, lit(int({offset}))])")
    for expr in candidates:
        yield (f"module {namespace}.\ndef ${name} :: arrow(int, [], str).\n"
               f"${name}(N) :=\n"
               f'    ( prim(intLt, [N, lit(int({low}))]) -> fail(str, "outside domain")\n'
               f'    ; prim(intLt, [lit(int({high})), N]) -> fail(str, "outside domain")\n'
               f"    ; prim(strOfInt, [{expr}]) ).\n")
