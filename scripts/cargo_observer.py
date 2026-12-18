"""Compare local library selection and separately observe release binaries.

WG-7171. The caller authenticates the regular-file inventory, package model
and tool digest. Only manifest bytes enter the isolated tree. Empty library
files preserve topology. No dependency resolution, compilation, build scripts,
lockfile validation or whole-file verdict is implied by this comparison.
"""
import os
from pathlib import Path, PureWindowsPath
import re
import subprocess
import tempfile

try:
    import tomllib
except ModuleNotFoundError:  # Python 3.10
    import tomli as tomllib

from inventory_audit import parse
from inventory_store import digest, require


def _relative(directory, spelling):
    """Reject aliases, absolute paths and traversal above the staged tree."""
    require(type(spelling) is str, "invalid local path")
    parts = directory.split("/") if directory else []
    for part in spelling.split("/"):
        if part == ".":
            continue
        if part == "..":
            require(parts, "Cargo path escapes the repository")
            parts.pop()
        else:
            require(re.fullmatch(r"[a-zA-Z0-9_.-]+", part) and not part.endswith(".")
                    and part.lower() != ".cargo" and not PureWindowsPath(part).is_reserved(),
                    "unsafe Cargo path component")
            parts.append(part)
    return "/".join(parts)


def _inputs(packages, sources):
    require(type(packages) is list and packages, "empty Cargo projection")
    rows, manifests, libraries, names = [], {}, set(), set()
    for p in packages:
        require(type(p) is dict and set(p) == {"manifest", "name", "version", "edition",
                                              "library", "dependencies"}, "unexpected Cargo projection")
        manifest, library = p["manifest"], p["library"]
        for path in (manifest, library):
            require(path == _relative("", path) and type(sources.get(path)) is bytes,
                    "missing or noncanonical Cargo input")
        require(all(type(p[k]) is str and p[k] for k in ("name", "version", "edition"))
                and manifest.split("/")[-1] == "Cargo.toml" and library.endswith(".rs")
                and manifest not in manifests and p["name"] not in names, "duplicate or invalid package")
        manifests[manifest] = p["name"]
        names.add(p["name"])
        libraries.add(library)
        deps = p["dependencies"]
        require(type(deps) is list and all(type(d) is list and len(d) == 2
                and all(type(s) is str for s in d) for d in deps)
                and len({d[0] for d in deps}) == len(deps), "invalid or duplicate Cargo edge")
        rows.append(dict(p, dependencies=sorted(deps)))

    selected = set(manifests) | libraries
    aliases = {s.lower() for s in selected}
    require(len(aliases) == len(selected) and all(s in selected or s.lower() not in aliases
                                                 for s in sources), "aliased staging path")
    for p in rows:
        for name, path in p["dependencies"]:
            require(manifests.get(path) == name, "missing or renamed local package")
        # Validate the supplied manifest before Cargo can follow paths. Let
        # Cargo itself determine the observed package, target and edge rows.
        manifest = p["manifest"]
        folder = manifest.rpartition("/")[0]
        prefix = manifest[:-len("Cargo.toml")].lower()
        for path in sources:
            local = path.lower()
            if local.startswith(prefix):
                suffix = local[len(prefix):]
                require(suffix not in ("build.rs", "src/main.rs") and not
                        suffix.startswith(("src/bin/", "examples/", "tests/", "benches/")),
                        "implicit Cargo target outside local library fragment")
        doc = tomllib.loads(sources[manifest].decode("utf8"))
        pkg, lib, deps = doc.get("package"), doc.get("lib"), doc.get("dependencies", {})
        require(doc.keys() <= {"package", "lib", "dependencies"} and type(pkg) is dict
                and pkg.keys() <= {"name", "version", "edition", "publish"}
                and all(type(pkg.get(k)) is str for k in ("name", "version", "edition"))
                and pkg.get("publish", False) is False and type(lib) is dict and set(lib) == {"path"}
                and type(deps) is dict, "unsupported Cargo manifest")
        require(_relative(folder, lib["path"]) in libraries, "unstaged library path")
        for dep in deps.values():
            require(type(dep) is dict and set(dep) == {"path"} and type(dep["path"]) is str
                    and _relative(folder, dep["path"] + "/Cargo.toml") in manifests,
                    "unsupported or unstaged Cargo dependency")
    return sorted(rows, key=lambda p: p["manifest"]), manifests, libraries


def _private_tree():
    # Cargo walks up from cwd for configuration and from the manifest for
    # workspaces. On Windows the default temp directory can be below a user's
    # .cargo/config.toml. Refuse to use an affected location.
    default = Path(tempfile.gettempdir()).resolve()
    candidates = [default, Path(default.anchor) / ("Temp" if os.name == "nt" else "tmp")]
    for parent in candidates:
        parent = parent.resolve()
        if not parent.is_dir() or any(os.path.lexists(d / name)
                for d in (parent, *parent.parents)
                for name in (".cargo/config", ".cargo/config.toml", "Cargo.toml")):
            continue
        try:
            return tempfile.TemporaryDirectory(prefix="noema-cargo-", dir=parent)
        except OSError:
            continue
    raise ValueError("no configuration-free Cargo observer directory")


def _environment(work):
    home = work / "home"
    home.mkdir()
    env = {key: os.environ[key] for key in ("SYSTEMROOT", "WINDIR") if key in os.environ}
    env.update(HOME=str(home), USERPROFILE=str(home), CARGO_HOME=str(home / "cargo"),
               CARGO_NET_OFFLINE="true", CARGO_TARGET_DIR=str(work / "target"),
               TMP=str(work), TEMP=str(work), TMPDIR=str(work), PATH=str(home))
    return env


def native_probe(rustc, expected_sha):
    """Probe caller-selected native rustc without build configuration or candidate flags."""
    import cargo_requirements

    require(rustc.is_absolute() and rustc.is_file() and
            (os.name != "nt" or rustc.suffix.lower() == ".exe") and
            digest(rustc.read_bytes()) == expected_sha, "rustc probe pin mismatch")
    with _private_tree() as directory:
        work = Path(directory).resolve()
        env = _environment(work)
        outputs = {}
        for key, options in (("version", ["-vV"]), ("cfg", ["--print", "cfg"])):
            proc = subprocess.run([rustc, *options], stdin=subprocess.DEVNULL, capture_output=True,
                                  cwd=work, env=env, timeout=30, check=False)
            require(not proc.returncode and not proc.stderr.strip(), "rustc native probe failed or warned")
            outputs[key] = dict(success=True, stdout=proc.stdout.decode())
    require(digest(rustc.read_bytes()) == expected_sha, "rustc changed during probe")
    host, facts = cargo_requirements.host_configuration(dict(outputs=outputs))
    return dict(sha256=expected_sha, target=host, facts=facts, version=outputs["version"]["stdout"])


def _path(root, raw):
    require(type(raw) is str and Path(raw).is_absolute(), "missing absolute Cargo metadata path")
    path = Path(os.path.normpath(raw))
    require(path.is_relative_to(root), "Cargo metadata left the staged tree")
    return path.relative_to(root).as_posix()


def _project(root, doc):
    require(type(doc["version"]) is int and doc["version"] == 1 and doc["resolve"] is None
            and type(doc["packages"]) is list and len(doc["packages"]) == 1,
            "unexpected Cargo workspace or resolution")
    p, = doc["packages"]
    require(doc["workspace_members"] == [p["id"]] and p["source"] is None
            and p["features"] == {} and type(p["dependencies"]) is list
            and type(p["targets"]) is list and len(p["targets"]) == 1, "unsupported Cargo package")
    target, = p["targets"]
    require(target["kind"] == ["lib"] and target["crate_types"] == ["lib"]
            and target["name"] == p["name"].replace("-", "_") and target["edition"] == p["edition"],
            "unsupported Cargo target")
    edges = []
    for d in p["dependencies"]:
        require(d["kind"] is None and d["target"] is None and d["rename"] is None
                and d["source"] is None and d["registry"] is None and d["optional"] is False
                and d["features"] == [] and d["uses_default_features"] is True and d["req"] == "*",
                "unsupported Cargo dependency")
        directory = _path(root, d["path"])
        edges.append([d["name"], "Cargo.toml" if directory == "." else directory + "/Cargo.toml"])
    return dict(manifest=_path(root, p["manifest_path"]), name=p["name"], version=p["version"],
                edition=p["edition"], library=_path(root, target["src_path"]), dependencies=sorted(edges))


def compare(cargo: Path, expected_sha: str, packages: list[dict], sources: dict[str, bytes]) -> list[dict]:
    """Return only deterministic repository-relative metadata, or reject."""
    require(cargo.is_absolute() and cargo.is_file(), "expected an absolute Cargo executable")
    cargo = cargo.resolve(strict=True)
    require((os.name != "nt" or cargo.suffix.lower() == ".exe")
            and digest(cargo.read_bytes()) == expected_sha, "Cargo observer pin mismatch")
    expected, manifests, libraries = _inputs(packages, sources)
    observed = []
    with _private_tree() as directory:
        work = Path(directory).resolve()
        root = work / "tree"
        env = _environment(work)
        for path in sorted(set(manifests) | libraries):
            dest = root / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open("xb") as out:
                if path in manifests:
                    out.write(sources[path])
        for row in expected:
            command = [cargo, "metadata", "--no-deps", "--format-version", "1", "--frozen",
                       "--manifest-path", root / row["manifest"]]
            proc = subprocess.run(command, stdin=subprocess.DEVNULL, capture_output=True,
                                  cwd=work, env=env, timeout=30, check=False)
            require(not proc.returncode and not proc.stderr.strip(), "Cargo metadata failed or warned")
            try:
                actual = _project(root, parse(proc.stdout))
            except (KeyError, TypeError, AttributeError) as exc:
                raise ValueError("malformed Cargo metadata") from exc
            require(actual == row, "Cargo metadata disagrees with " + row["manifest"])
            observed.append(actual)
    require(digest(cargo.read_bytes()) == expected_sha, "Cargo observer changed during comparison")
    return observed


def _install(repo, folder, name, sources, selected, lean, selection):
    from inventory_artifacts import _file, _hash_batch, _lake_hashes, _trace
    from inventory_native import _digest

    build, label = repo / ".lake/build", "bin/" + name
    trace, _, sha = _trace(build, label + ".trace")
    command = str(folder) + "> cargo build --locked --release --target-dir target"
    if not selection["defaults"]:
        command += " --no-default-features"
    if selection["requested"]:
        command += " --features " + ",".join(selection["requested"])
    require([r["message"] for r in trace["log"] if r["level"] == "trace"] == [command],
            "unexpected Lake Cargo invocation")
    group, nil = trace["inputs"]
    require(group[0] == "<collection>" and nil == ["<nil>", "00000000000006bb"],
            "unknown Lake Cargo input collection")
    observed = [(Path(p).relative_to(repo).as_posix(), h) for p, h in group[1]]
    require(len(observed) == len(selected) and {p for p, _ in observed} == selected,
            "Cargo, rustc and Lake production inputs differ")
    hashes = _hash_batch(lean, "--native-text", {p: [p, sources[p].decode()] for p, _ in observed})
    for path, value in observed:
        require(hashes[path] == value and _file(repo, path).read_bytes() == sources[path],
                "stale Lake source or changed Git input " + path)
    lake_hash = _lake_hashes(build, [label], lean)[label]
    require(trace["outputs"] == lake_hash + ".art", "wrong installed Lake artifact")
    return dict(path=".lake/build/" + label, sha256=_digest(_file(build, label)),
                traceSha256=sha, lakeHash=lake_hash,
                inputs=[dict(path=p, sha256=digest(sources[p]), lakeHash=h) for p, h in observed])


def observe_binary(repo, sources, name, selection, registries, lean):
    """Reconcile a native release build and a Lake file installation.

    The caller supplies authenticated regular Git blobs, a pinned Lean,
    a stationary build tree and a standard registry cache per source.
    No Cargo build, registry download or observed executable is launched.
    """
    import cargo_lock
    import cargo_products
    import cargo_requirements
    import cargo_targets
    from inventory_artifacts import _file
    from inventory_native import _digest

    repo = Path(repo).resolve(strict=True)
    manifest = selection["manifest"]
    raw = sources[manifest]
    targets = cargo_targets.project(sorted(sources), manifest, raw)
    target, = [t for t in targets if t["kind"] == "bin" and t["name"] == name]
    package = tomllib.loads(raw.decode())["package"]
    folder = (repo / manifest).parent
    lock = manifest.removesuffix("Cargo.toml") + "Cargo.lock"
    nodes = cargo_lock.project(sources[lock])
    filename = name + cargo_products.EXE
    release = folder / "target/release"
    require(release.resolve(strict=True) == release, "redirected Cargo build root")
    cargo_image = _file(release, filename)
    cargo_sha = _digest(cargo_image)
    data = _file(release, name + ".d").read_bytes()
    inputs = cargo_targets.dep_info(data, [cargo_image], rustc=False)
    paths = [p.relative_to(repo).as_posix() for p in inputs]
    require(target["path"] in paths and all(p in sources for p in paths) and len(set(paths)) == len(paths),
            "nonlocal or missing Cargo input")
    installed = _install(repo, folder, filename, sources, {manifest, lock, *paths}, lean, selection)
    require(installed["sha256"] == cargo_sha, "Lake installed a different Cargo binary")
    products = cargo_products.Products(release, nodes, registries)
    root = products.binary(package["name"], name, cargo_sha)
    unit = products.units[root]
    rust_paths = [(folder / p).relative_to(repo).as_posix() for p in unit["inputs"]]
    require(rust_paths[0] == target["path"] and sorted(paths) == sorted(rust_paths)
            and nodes[unit["lockIndex"]]["version"] == package["version"],
            "rustc root, module set or version disagrees with Cargo")
    info = _file(folder / "target", ".rustc_info.json").read_bytes()
    config = cargo_requirements.production(raw, selection, parse(info), unit["features"])
    actual = {}
    for key in unit["dependencies"]:
        child = products.units[key]
        dep = nodes[child["lockIndex"]]
        require(child["role"] in ("target", "host-proc-macro") and dep["name"] not in actual,
                "host build script used as a library or duplicate dependency")
        actual[dep["name"]] = (dep["version"], child)
    require(set(actual) == {r["name"] for r in config["requirements"]}, "wrong active Cargo dependencies")
    for req in config["requirements"]:
        version, child = actual[req["name"]]
        requested = set(req["features"])
        if req["defaultFeatures"] and "default" in child["declaredFeatures"]:
            requested.add("default")
        require(version == req["version"] and requested <= set(child["features"]),
                "wrong locked dependency version or features")
    require(all(cargo_sha not in u.get("products", {}).values() for u in products.units.values()
                if u["role"] != "target"), "host artifact substituted for production image")
    return dict(manifest=manifest, package=[package["name"], package["version"]], target=target,
                selection=selection, configuration=config, lock=lock, lockSha256=digest(sources[lock]),
                rustcInfoSha256=digest(info), rustcFingerprint=str(products.rustc),
                cargoDepInfoSha256=digest(data), installed=installed, root=root, units=products.units,
                sources=[dict(path=p, sha256=digest(sources[p])) for p in rust_paths])
