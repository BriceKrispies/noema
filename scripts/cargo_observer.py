"""Compare local library selection with a pinned Cargo metadata observer.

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
