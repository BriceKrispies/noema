"""Check a stationary trusted Lake build against independently observed link inputs.

Lake hashes relate trace entries. SHA-256 binds the observed bytes. Neither
establishes that a compiler or linker produced the files. Project sources
come only from Git. External files are checked under installed tool roots.
"""
from __future__ import annotations

import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile

import inventory_cc
from inventory_audit import encode, parse
from inventory_native import NATIVE, _digest
from inventory_ownership import _paths
from inventory_selection import validate_selection
from inventory_store import digest, require
from inventory_subject import _ordinary


def _file(root, label):
    require(label and "\\" not in label and ":" not in label and
            all(s not in ("", ".", "..") for s in label.split("/")), f"unsafe artifact {label}")
    path = root / label
    real = path.resolve(strict=True)
    require(real.is_relative_to(root) and real.relative_to(root).as_posix() == label and real.is_file(),
            f"redirected or invalid artifact {label}")
    return real


def _hash_batch(lean, mode, requests):
    worker = Path(__file__).resolve().with_name("InventoryArtifacts.lean")
    lean = Path(lean).resolve(strict=True)
    env = dict(os.environ, LEAN_SYSROOT=str(lean.parent.parent),
               PATH=str(lean.parent) + os.pathsep + os.environ["PATH"])
    for key in ("LEAN_PATH", "LEAN_SRC_PATH", "LEAN_PLUGIN_PATH"):
        env.pop(key, None)
    batch = b"".join(json.dumps(s, ensure_ascii=False).encode() + b"\n" for s in requests.values())
    raw = subprocess.run([lean, "--run", worker, mode], cwd=worker.parent, env=env,
                         input=batch, check=True, stdout=subprocess.PIPE).stdout
    result = {}
    for label, line in zip(requests, raw.splitlines(), strict=True):
        pair = parse(line)
        require(isinstance(pair, list) and len(pair) == 2 and pair[0] == label,
                f"unexpected Lake hash response for {label}")
        result[label] = pair[1]
    return result


def _lake_hashes(root, labels, lean):
    return _hash_batch(lean, root, {label: label for label in labels})


def _blob(data):
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        return list(data)


def _extra_leaves(inputs, name):
    """Recognize Lake's library or executable needs under the module's deps."""
    groups = [value for key, value in inputs if key == "deps"]
    reason = f"missing or opaque extra dependencies for {name}"
    require(len(groups) == 1 and isinstance(groups[0], list), reason)
    roots = [(k, v) for k, v in groups[0] if k.endswith(":extraDep")]
    require(len(roots) == 1, reason)
    label, leaves = roots[0]
    require(isinstance(leaves, list) and leaves and all(isinstance(v, str) for _, v in leaves), reason)
    package, sep, _ = label.partition("/")
    require(sep and package and leaves[0][0] == f"@{package}:extraDep", reason)
    return leaves


def verify_embedded_inputs(images, expected, files, sources, lean):
    """Reconstruct each linked owner's exact catalog rows from the build's
    extra dependencies and pinned Git blobs, including order and multiplicity.
    Only trace labels relative to the module's original checkout are allowed.
    """
    owners = {f["module"]: path for path, f in expected.items() if f["module"]}
    # Lake's empty package dependency has the same hash as an empty walk.
    requests = {"/": ["/", []]}
    observations = []
    for image in images.values():
        for member in image["modules"]:
            name = member["module"]
            owner = owners.get(name)
            artifact = image["artifactHashes"][member["generatedC"]["path"]]
            source = artifact["sourcePath"].replace("\\", "/")
            require(owner and (source == owner or source.endswith("/" + owner)),
                    f"unbound source for {name}")
            origin = source[:-len(owner)]
            package, *leaves = artifact["extraDeps"]
            observations.append((owner, "/", package[1]))
            rows = []
            for raw, lake_hash in leaves:
                raw = raw.replace("\\", "/")
                path = raw.removeprefix(origin)
                require(raw.startswith(origin) and ":" not in path and
                        all(p not in ("", ".", "..") for p in path.split("/")),
                        f"external or unsafe compiler input for {owner}")
                label = path if path in sources else path + "/"
                paths = [path] if path in sources else sorted(p for p in sources if p.startswith(label))
                require(paths and all(files[p][0] in ("100644", "100755") for p in paths),
                        f"missing or irregular compiler input {label}")
                # The exporter folds native path order but records Walk in Git order.
                ordered = sorted(paths, key=lambda p: p.replace("/", os.sep))
                rows.extend(("Input", 0, [p, digest(sources[p])]) for p in ordered)
                if label.endswith("/"):
                    rows.append(("Walk", 0, [label, paths]))
                if label not in requests:
                    requests[label] = [label, [_blob(sources[p]) for p in ordered]]
                observations.append((owner, label, lake_hash))
            require(rows == expected[owner].get("compilerInputs"),
                    f"catalog and traced compiler inputs disagree for {owner}")
    hashes = _hash_batch(lean, "--inputs", requests)
    for owner, label, value in observations:
        require(isinstance(hashes[label], list) and value in hashes[label],
                f"stale compiler input hash for {owner}: {label}")


def _entries(inputs):
    """Preserve nesting, multiplicity and order. Lake trace leaves are hashes."""
    require(isinstance(inputs, list), "invalid Lake trace inputs")
    for pair in inputs:
        require(isinstance(pair, list) and len(pair) == 2 and isinstance(pair[0], str),
                "invalid Lake trace entry")
        key, value = pair
        yield key, value
        if isinstance(value, list):
            yield from _entries(value)
        else:
            require(isinstance(value, str) and re.fullmatch("[0-9a-f]{16}", value),
                    f"invalid Lake hash for {key}")


def _trace(root, label):
    raw = _file(root, label).read_bytes()
    data = parse(raw)
    require(isinstance(data, dict) and data.get("synthetic") is False and
            isinstance(data.get("inputs"), list) and "outputs" in data, f"invalid trace {label}")
    entries = list(_entries(data["inputs"]))
    require(entries, f"empty trace {label}")
    return data, entries, digest(raw)


def _local(entries):
    return [(k.replace("\\", "/").rsplit("/.lake/build/", 1)[1], v) for k, v in entries
            if "/.lake/build/" in k.replace("\\", "/")]


def _native_input(inputs, obj):
    """A direct source, platform, arguments and recorder stamp, in order."""
    reason = f"unsupported or ambiguous native source trace for {obj}"
    require(len(inputs) == 4 and all(isinstance(v, str) for _, v in inputs), reason)
    (label, value), (target, _), (args, _), extra = inputs
    require(PurePosixPath(label.replace("\\", "/")).suffix.lower() in NATIVE and
            re.fullmatch(r"[A-Za-z0-9_]+(?:-[A-Za-z0-9_]+)+", target) and
            re.fullmatch(r"traceArgs: #\[.*\]", args) and
            (re.fullmatch(r"native: [0-9a-f]{64}", extra[0]) or extra == ["<nil>", "00000000000006bb"]),
            reason)
    return label, value


def _compilation(root, obj, row, inputs):
    """The authenticated trace commits to the pre-build scan. Independently
    check the production compiler's ordered depfile against that scan.
    """
    stamp = inputs[3][0].removeprefix("native: ")
    data = _file(root, obj + ".native.json").read_bytes()
    record = parse(data)
    why = f"invalid native compilation record for {obj}"
    require(isinstance(record, dict) and set(record) == {"observation", "objectSha256"}
            and encode(record) == data and record["objectSha256"] == row["sha256"], why)
    obs = record["observation"]
    require(isinstance(obs, dict) and digest(encode(obs)) == stamp and set(obs) == {
        "compiler", "programs", "cwd", "inputs", "argv", "environment", "target", "recorderSha256",
        "python", "depfileSha256", "macroSha256"}, why)
    cwd, args = Path(obs["cwd"]), obs["argv"]
    require(cwd.is_absolute() and isinstance(args, list) and len(args) >= 10 and
            all(isinstance(a, str) and "\0" not in a for a in args) and
            re.fullmatch(r"[a-zA-Z0-9_]+(?:-[a-zA-Z0-9_]+)+", obs["target"]), why)
    flags = args[5:-5]
    require(args == inventory_cc.invocation(obs["compiler"]["path"], Path(args[3]), Path(args[4]), flags)
            and Path(args[3]) == cwd / ".lake/build" / obj and Path(args[4]) == Path(row["sourcePath"])
            and inputs[2][0] == "traceArgs: #[" + ", ".join(flags) + "]", why)
    depfile = _file(root, obj + ".d").read_bytes()
    require(digest(depfile) == obs["depfileSha256"] and
            _digest(_file(root, obj + ".macros")) == obs["macroSha256"], why)
    names = inventory_cc.dependencies(depfile)
    paths = [Path(i["path"]) for i in obs["inputs"]]
    require(len(paths) == len(names) and paths[0] == Path(args[4]) and paths.count(paths[0]) == 1, why)
    for name, path in zip(names, paths, strict=True):
        require(Path(name).is_absolute() and Path(os.path.abspath(name)) == path and
                path.is_absolute() and ".." not in path.parts, why)
    return dict(obs, provenanceSha256=digest(data), lakeInputs=inputs[1:])


# Only the seven recordedObject jobs in the trusted lakefile are supported.
# Never interpret a report's compiler name, cwd, source path or options.
_NATIVE_JOBS = {f"ffi/noema_{name}.o": f"ffi/noema_{name}.c"
                for name in ("sqlite", "sandbox", "checkout", "bench", "telemetry", "entry")}
_NATIVE_JOBS["ffi/sqlite3.o"] = "third_party/sqlite/sqlite3.c"


def _observer_gcc():
    """Resolve only an installed executable on the observer's absolute PATH.
    Never allow implicit current-directory search or a command wrapper.
    """
    name = "gcc.exe" if os.name == "nt" else "gcc"
    for entry in os.environ["PATH"].split(os.pathsep):
        directory = Path(entry)
        tool = directory / name
        if directory.is_absolute() and tool.is_file() and os.access(tool, os.X_OK):
            return tool.resolve(strict=True)
    raise ValueError("missing observer GCC")


def _native_tree(observer, folder):
    """Walk trusted names only. Check each component before descending."""
    root = observer
    for part in folder.split("/"):
        root /= part
        _ordinary(root, True)
    pending, labels = [root], set()
    while pending:
        directory = pending.pop()
        entries = list(directory.iterdir())
        # Git records only directories with descendants. Even empty extra
        # directories can change the result of an include search.
        require(entries, f"unexpected empty native directory {directory}")
        for child in entries:
            is_dir = stat.S_ISDIR(child.lstat().st_mode)
            _ordinary(child, is_dir)
            if is_dir:
                pending.append(child)
            else:
                labels.add(child.relative_to(observer).as_posix())
    return labels


def _stage_native(stage, files, sources):
    """Stage only Git bytes matching the independent observer's native tree.

    Include complete subtrees so even a nested header shadowing a system
    include cannot silently disappear. No Git file is imported or run.
    """
    observer = Path(__file__).resolve().parent.parent
    require(files.keys() == sources.keys(), "incomplete native source set")
    labels = set()
    for folder in ("ffi", "third_party/sqlite", "codegen/runtime"):
        observed = _native_tree(observer, folder)
        expected = {s for s in sources if s.replace("\\", "/").casefold().startswith(folder + "/")}
        require(observed == expected, f"unexpected native source set in {folder}")
        labels.update(observed)
    _paths(labels)
    _ordinary(observer / "lakefile.lean", False)
    require(files.get("lakefile.lean", ("",))[0] in ("100644", "100755") and
            sources.get("lakefile.lean") == _file(observer, "lakefile.lean").read_bytes(),
            "untrusted native build recipe")
    stage.mkdir(parents=True, exist_ok=True)
    _ordinary(stage, True)
    require(not any(stage.iterdir()), "native replay directory is not empty")
    for label in sorted(labels):
        require(files.get(label, ("",))[0] in ("100644", "100755") and
                _file(observer, label).read_bytes() == sources[label],
                f"untrusted native replay input {label}")
        (stage / label).parent.mkdir(parents=True, exist_ok=True)
        (stage / label).write_bytes(sources[label])


def _scan_native(obj, owner, stage, files, sources, lean, cache, compiler):
    require(_NATIVE_JOBS.get(obj) == owner, f"unsupported native recipe for {obj}")
    if obj not in cache:
        if "staged" not in cache:
            _stage_native(stage, files, sources)
            cache["staged"] = True
        if obj == "ffi/sqlite3.o":
            flags = ["-O2", "-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION",
                     "-DSQLITE_DEFAULT_FOREIGN_KEYS=1"]
            if os.name != "nt":
                flags.append("-DSQLITE_DISABLE_LFS")
        else:
            flags = ["-I", str(Path(lean).resolve(strict=True).parent.parent / "include")]
            if obj == "ffi/noema_sqlite.o":
                flags += ["-I", str(stage / "third_party/sqlite")]
            flags.append("-O2")
        cache[obj], _ = inventory_cc.observe(compiler, stage / ".lake/build" / obj,
                                             stage / owner, flags, cwd=stage)
    return cache[obj]


def _match_scan(obs, scan, owner):
    """Rebase only checkout paths. Compare ordered dependency occurrences
    instead of the depfile's checkout-specific spelling and line wrapping.
    """
    original, stage = Path(obs["cwd"]), Path(scan["cwd"])
    why = f"native compiler replay disagrees for {owner}"
    for key in ("compiler", "python", "programs", "recorderSha256", "target", "environment", "macroSha256"):
        require(obs[key] == scan[key], why + " (" + key + ")")

    def rebase(path):
        return original / path.relative_to(stage) if path.is_relative_to(stage) else path

    actual, expected = obs["argv"], scan["argv"]
    require(len(actual) == len(expected), why)
    for arg, flag in zip(actual, expected, strict=True):
        if Path(flag).is_absolute():
            require(Path(arg) == rebase(Path(flag)), why + " (argument path)")
        else:
            require(arg == flag, why + " (argument)")
    require(len(obs["inputs"]) == len(scan["inputs"]), why + " (dependency count)")
    for item, expected in zip(obs["inputs"], scan["inputs"], strict=True):
        path = Path(expected["path"])
        require(set(item) == {"path", "sha256"} and Path(item["path"]) == rebase(path)
                and path.is_relative_to(stage) == Path(item["path"]).is_relative_to(original)
                and item["sha256"] == expected["sha256"], why + " (dependency)")


def _gcc_program(compiler, name, cwd, env):
    """Mirror inventory_cc.program, resolving the path before reading any bytes."""
    value = subprocess.check_output([compiler, "-print-prog-name=" + name],
                                    cwd=cwd, env=env).decode().strip()
    path = Path(value)
    if not path.is_absolute():
        # Do not let the observer process's cwd or PATHEXT select a wrapper
        # that GCC would not find in the staged tree and restricted PATH.
        require(value in (name, name + ".exe"), f"unexpected GCC helper {value}")
        found = shutil.which(value, path=env["PATH"])
        expected = compiler.parent / (name + ".exe" if os.name == "nt" else name)
        require(found and Path(found).samefile(expected), f"ambiguous GCC helper {name}")
        path = expected
    return path.resolve(strict=True)


def _native_observers(subject, compiler, lean, python, recorder, stage, cache):
    """Preflight the stationary observer, independent of paths in the report.

    Query the selected driver under the same cwd and environment as the scan.
    Neither these probes nor the depfile attest to actual opens or DLL loads.
    """
    key = ("native observers", compiler, lean, python, recorder, stage)
    if key in cache:
        return cache[key]
    gcc = compiler.parent.parent
    subject.separate_observers([compiler, gcc, lean, python, sys.executable, recorder, stage,
                                Path(__file__).with_name("InventoryArtifacts.lean")])
    env = inventory_cc.environment(compiler)
    helpers = {name: _gcc_program(compiler, name, stage, env) for name in ("cc1", "as")}
    subject.separate_observers(helpers.values())
    for name, path in helpers.items():
        require(path.is_relative_to(gcc) and (path.stem == name or path.stem.endswith("-" + name)),
                f"unexpected GCC program {name}")
    target = subprocess.check_output([compiler, "-dumpmachine"], cwd=stage, env=env).decode().strip()
    require(re.fullmatch(r"[a-zA-Z0-9_]+(?:-[a-zA-Z0-9_]+)+", target), "invalid observer GCC target")
    for root in _header_roots(lean, gcc, target):
        if os.path.lexists(root):
            subject.separate_observers([root])
            subject.check_libraries(root)
    programs = {name: inventory_cc.identity(path) for name, path in helpers.items()}
    cache[key] = target, programs
    return cache[key]


def _header_roots(lean, gcc, target):
    return [Path(lean).resolve(strict=True).parent.parent / "include",
            gcc / "include", gcc / "lib/gcc", gcc / target / "include"]


def _verify_compilation(row, obj, owner, files, sources, lean, cache, stage, subject=None):
    obs = row.get("nativeCompilation")
    require(obs, f"missing native compiler evidence for {owner}")
    cwd = Path(obs["cwd"])
    require(cwd / owner == Path(obs["inputs"][0]["path"]), f"displaced native source {owner}")

    def checked(path):
        if path not in cache:
            cache[path] = _digest(path)
        return cache[path]

    recorder = Path(inventory_cc.__file__).resolve(strict=True)
    compiler = _observer_gcc()
    python = shutil.which("python" if os.name == "nt" else "python3")
    explicit = subject is not None and subject.pin
    if explicit:
        require(python, "missing observer Python")
        subject.separate_observers([compiler, recorder, python])
    script = recorder.relative_to(Path(__file__).resolve().parent.parent).as_posix()
    require(script in sources and files[script][0] in ("100644", "100755") and
            digest(sources[script]) == checked(recorder) == obs["recorderSha256"],
            f"changed build recorder {script}")
    require(obs["compiler"] == dict(path=str(compiler), sha256=checked(compiler)),
            "changed native build tool gcc")
    require(python and Path(python).resolve(strict=True) == Path(obs["python"]["path"])
            and checked(Path(python).resolve(strict=True)) == obs["python"]["sha256"],
            "changed native build tool python")
    gcc = compiler.parent.parent
    require(set(obs["programs"]) == {"cc1", "as"}, "incomplete GCC program inventory")
    if explicit:
        target, programs = _native_observers(subject, compiler, lean, python, recorder, stage, cache)
        require(target == obs["target"] and programs == obs["programs"],
                "native compiler replay disagrees with observer programs or target")
    scan = _scan_native(obj, owner, stage, files, sources, lean, cache, compiler)
    _match_scan(obs, scan, owner)
    for name, item in obs["programs"].items():
        path = Path(item["path"])
        require(path.is_relative_to(gcc) and ".." not in path.parts and
                not any(":" in p for p in path.parts[1:]) and
                (path.stem == name or path.stem.endswith("-" + name)) and
                path.resolve(strict=True) == path and checked(path) == item["sha256"],
                f"changed GCC program {name}")
    roots = _header_roots(lean, gcc, obs["target"])
    git, system = {}, {}
    for item in obs["inputs"]:
        path, sha = Path(item["path"]), item["sha256"]
        if path.is_relative_to(cwd):
            label = path.relative_to(cwd).as_posix()
            require(label in sources and files[label][0] in ("100644", "100755")
                    and digest(sources[label]) == sha, f"missing or stale native input {label}")
            git[label] = dict(mode=files[label][0], sha256=sha)
        else:
            # Only open files beneath independent tool roots. Never open an
            # original checkout path from a historical compilation.
            require(any(path.is_relative_to(root) for root in roots)
                    and not any(":" in p for p in path.parts[1:])
                    and path.resolve(strict=True) == path and checked(path) == sha,
                    f"unknown or stale system header {path}")
            system[str(path)] = sha
    return dict(obs, gitInputs=git, systemInputs=system, recorderPath=script)


def _native_owner(label, checkout, files, folded):
    """A local label names exactly one relative path. Historical absolute
    labels may have moved with the build. Consider every full Git suffix
    before checking any hashes, even if the longer match looks better.
    """
    name = label.replace("\\", "/")
    drive = bool(re.match(r"^[A-Za-z]:/", name))
    absolute = drive or name.startswith("/")
    parts = (name[3:] if drive else name[1:] if absolute else name).split("/")
    require(not label.startswith("\\") and all(
        part and not part.endswith((".", " ")) and
        not re.search(r'[\x00-\x1f<>:"|?*]', part) and
        not re.fullmatch(r"(?i:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?", part)
        for part in parts), f"unsafe native source label {label!r}")
    prefix = checkout.rstrip("/") + "/"
    local = name[:len(prefix)]
    if not absolute:
        candidates = [name]
    elif (local.casefold() == prefix.casefold() if drive else local == prefix):
        candidates = [name[len(prefix):]]
    else:
        candidates = ["/".join(parts[i:]) for i in range(len(parts))]
    matches = set()
    for candidate in candidates:
        if drive or os.name == "nt":
            matches.update(folded.get(candidate.casefold(), ()))
        elif candidate in files:
            matches.add(candidate)
    require(len(matches) == 1 and matches.issubset(candidates),
            f"missing or ambiguous native source {label}")
    return matches.pop()


def verify_native_sources(images, files, sources, lean, *, subject=None):
    """Check source and transitive compiler inputs. Compiler correctness,
    unreported reads and archive selection remain outside this witness."""
    with tempfile.TemporaryDirectory() as directory:
        _verify_native_sources(images, files, sources, lean, Path(directory).resolve(strict=True), subject)


def _verify_native_sources(images, files, sources, lean, stage, subject=None):
    folded = {}
    for path in files:
        folded.setdefault(path.casefold(), []).append(path)
    requests, observations, cache = {}, [], {}
    for image in images.values():
        seen = set()
        for obj in image["objects"]:
            path = obj["object"]
            if path.startswith("ir/"):
                continue
            row = image["artifactHashes"].get(path)
            require(path not in seen and row and row["sha256"] == obj["sha256"],
                    f"missing, changed or duplicate native object {path}")
            seen.add(path)
            owner = _native_owner(row["sourcePath"], row["sourceCheckout"], files, folded)
            mode = files[owner][0]
            require(mode in ("100644", "100755") and owner in sources,
                    f"missing or irregular native source {owner}")
            compilation = _verify_compilation(row, path, owner, files, sources, lean, cache, stage, subject)
            flags = compilation["argv"][5:-5]
            stamp = compilation["lakeInputs"][2][0].removeprefix("native: ")
            if owner not in requests:
                try:
                    requests[owner] = [owner, sources[owner].decode("utf-8"), flags, stamp]
                except UnicodeDecodeError as exc:
                    raise ValueError(f"invalid UTF-8 native source {owner}") from exc
            require(requests[owner][2:] == [flags, stamp], f"inconsistent native recipe for {owner}")
            observations.append((row, owner, compilation))
    if not requests:
        return
    hashes = _hash_batch(lean, "--native-text", requests)
    bindings = {p: dict(path=p, mode=files[p][0], sha256=digest(sources[p]), lakeHash=hashes[p][0])
                for p in requests}
    for row, owner, compilation in observations:
        source_hash, leaves, combined = hashes[owner]
        require(source_hash == row["sourceLakeHash"], f"stale native source hash for {owner}")
        require(leaves == compilation["lakeInputs"] and combined == row["nativeDepHash"],
                f"stale native trace for {owner}")
        binding = bindings[owner]
        require(row.get("nativeSource", binding) == binding, f"changed native source for {owner}")
    for row, owner, compilation in observations:
        row["nativeSource"] = bindings[owner].copy()
        row["nativeCompilation"] = compilation


def _entry(data, entries, modules, direct):
    jobs = [(k, v) for k, v in entries if k.endswith(":linkInfo")]
    require(len(jobs) == 1, "expected one Lake linkInfo job")
    key, tree = jobs[0]
    require([key, tree] in data["inputs"] and _local(list(_entries(tree))) == _local(entries),
            "link inputs outside root job")
    name = key.removesuffix(":linkInfo")
    matches = [row for row in modules if row["module"] == name]
    require(len(matches) == 1 and any(c["direct"] and c["object"] == direct[0]
                                     for c in matches[0]["objectCandidates"]),
            f"unlinked or displaced entry module {name}")
    return name


def _image(root, image, report):
    exe = report["exe"]
    require(exe == "bin/" + Path(exe).name and image == "lake-image/" + Path(exe).name,
            f"unexpected link image {image}")
    records, edges = {}, []

    def record(label, output, ext, trace, trace_hash, **fields):
        path = _file(root, label)
        lake_hash = _file(root, label + ".hash").read_bytes().decode("ascii")
        require(re.fullmatch("[0-9a-f]{16}", lake_hash) and output == lake_hash + ext,
                f"Lake trace output mismatch for {label}")
        require(label not in records, f"duplicate artifact {label}")
        records[label] = dict(lakeHash=lake_hash, sha256=_digest(path), trace=trace,
                              traceSha256=trace_hash, **fields)
        return records[label]

    entry = None
    for job in report["jobs"]:
        path = job["path"]
        trace = path + ".trace"
        data, entries, sha = _trace(root, trace)
        require(sha == job["traceSha256"] and _digest(_file(root, path + ".rsp")) == job["responseSha256"],
                f"changed link job {path}")
        inputs = _local(entries)
        require(inputs and [s for s, _ in inputs] == job["inputs"], f"changed link inputs {path}")
        edges.extend(inputs)
        if path == exe:
            entry = _entry(data, entries, report["modules"], job["inputs"])
            ext = ".exe" if os.name == "nt" else ""
        else:
            ext = ".a"
        row = record(path, data["outputs"], ext, trace, sha)
        require(row["sha256"] == job["sha256"], f"changed link output {path}")
    require(entry is not None and records[exe]["sha256"] == report["sha256"], "missing or changed image")
    validate_selection(report, entry)

    candidates = {}
    selected = {m["module"] for m in report["modules"]}
    for module in report["modules"] + report["unselectedModules"]:
        name, source = module["module"], module["generatedC"]
        stem = "lib/lean/" + name.replace(".", "/")
        trace, olean = stem + ".trace", stem + ".olean"
        data, entries, sha = _trace(root, trace)
        names = [k for k, _ in entries if k.startswith("Module.name: ")]
        # Nested input_file dependencies can also end in .lean. Only the
        # direct source determines the checkout prefix for their labels.
        sources = [(k, v) for k, v in data["inputs"] if k.endswith(".lean")]
        require(names == ["Module.name: " + name] and len(sources) == 1 and isinstance(sources[0][1], str),
                f"ambiguous compiler inputs for {name}")
        outputs = data["outputs"]
        require(isinstance(outputs, dict) and isinstance(outputs.get("o"), list) and
                outputs["o"] and all(isinstance(s, str) for s in outputs["o"]) and
                sum(s.endswith(".olean") for s in outputs["o"]) == 1, f"missing or ambiguous olean for {name}")
        record(olean, outputs["o"][0], ".olean", trace, sha, module=name)
        c = source["path"]
        require(c == "ir/" + name.replace(".", "/") + ".c", f"wrong generated input for {name}")
        row = record(c, outputs.get("c"), ".c", trace, sha, module=name, olean=olean,
                     sourcePath=sources[0][0], sourceLakeHash=sources[0][1])
        if name in selected:
            row["extraDeps"] = _extra_leaves(data["inputs"], name)
        require(row["sha256"] == source["sha256"] and row["lakeHash"] == source["lakeHash"],
                f"changed generated input {c}")
        for candidate in module["objectCandidates"]:
            obj = candidate["object"]
            require(obj not in candidates, f"ambiguous object {obj}")
            candidates[obj] = (c, candidate)

    linked = {p for p, _ in edges}
    for obj in report["objects"]:
        path = obj["object"]
        trace = path + ".trace"
        data, entries, sha = _trace(root, trace)
        row = record(path, data["outputs"], ".o", trace, sha)
        require(row["sha256"] == obj["sha256"], f"changed object {path}")
        inputs = _local(entries)
        if path in candidates:
            c, candidate = candidates.pop(path)
            require(sha == candidate["traceSha256"] and candidate["sha256"] == row["sha256"] and
                    inputs == [(c, records[c]["lakeHash"])], f"changed C dependency for {path}")
        else:
            require(not inputs and not path.startswith("ir/"), f"unbound local object {path}")
            source, value = _native_input(data["inputs"], path)
            row.update(sourcePath=source, sourceLakeHash=value, sourceCheckout=root.parent.parent.as_posix())
            # Historical buildO traces can still be inspected, but cannot
            # pass verify_native_sources without a compiler observation.
            if data["inputs"][3][0] != "<nil>":
                row["nativeCompilation"] = _compilation(root, path, row, data["inputs"])
                row["nativeDepHash"] = data.get("depHash")
    require(not candidates and linked == ({x["object"] for x in report["objects"]} |
            {j["path"] for j in report["jobs"] if j["path"] != exe}), "link input set mismatch")
    for path, lake_hash in edges:
        require(records[path]["lakeHash"] == lake_hash, f"Lake link input hash mismatch for {path}")
    return dict(entryModule=entry, artifactHashes=records)


def bind_artifacts(build: Path, images: dict, lean: Path) -> None:
    """Augment observe_link reports only after validating every image and every byte hash."""
    root = Path(build).resolve(strict=True)
    require(images and root.is_dir(), "missing Lake build or link reports")
    checked = {image: _image(root, image, report) for image, report in images.items()}
    labels = sorted({s for result in checked.values() for s in result["artifactHashes"]})
    actual = _lake_hashes(root, labels, lean)
    for result in checked.values():
        for label, row in result["artifactHashes"].items():
            require(actual[label] == row["lakeHash"], f"Lake byte hash mismatch for {label}")
    for image, result in checked.items():
        images[image].update(result)
