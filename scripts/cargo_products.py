"""Observe a native release binary in a stationary, trusted Cargo build.

Follow dependency fingerprint values from the selected rustc output. A
directory scan alone includes obsolete builds and unrelated host programs.
Cargo's 64-bit values identify edges only. The caller must separately pin
the complete observation, including all SHA-256s, before checking it.
"""
from collections import defaultdict
import os
from pathlib import Path
import re
import sys

import cargo_archives
import cargo_targets
from inventory_artifacts import _file
from inventory_audit import parse
from inventory_native import _digest
from inventory_store import digest, require

try:
    import tomllib
except ModuleNotFoundError:
    import tomli as tomllib


EXE = ".exe" if os.name == "nt" else ""
BUILD = "build-script-build-script-build"
RUN = "run-" + BUILD


def _index(root):
    """Cargo writes a little-endian u64 next to each JSON fingerprint."""
    index = defaultdict(list)
    for path in sorted((root / ".fingerprint").glob("*/*.json")):
        unit, kind = path.parent.name, path.stem
        if not re.fullmatch(r"[A-Za-z0-9_-]+-[0-9a-f]{16}", unit) or not (
                kind in (BUILD, RUN) or re.fullmatch(r"(lib|bin)-[A-Za-z0-9_-]+", kind)):
            continue
        label = ".fingerprint/" + unit + "/" + kind
        raw = _file(root, label).read_bytes()
        require(re.fullmatch(b"[0-9a-f]{16}", raw), "invalid Cargo fingerprint " + unit)
        index[int.from_bytes(bytes.fromhex(raw.decode()), "little")].append((unit, kind))
    return index


def _features(record):
    active = parse(record["features"])
    declared = parse(record["declared_features"])
    require(type(active) is list and type(declared) is list
            and all(type(f) is str for f in active + declared)
            and len(active) == len(set(active)) and len(declared) == len(set(declared))
            and set(active) <= set(declared),
            "malformed Cargo feature set")
    return active


def _build_path(crate):
    """Read the build target from the checksum-verified package, never its fingerprint."""
    _, members, manifest = crate
    build = manifest["package"].get("build", "build.rs" in members)
    if build is False:
        return None
    path = "build.rs" if build is True else build
    require(type(path) is str and path in members, "missing registry build-script source")
    return path


def _check_generator(crate, kind, index, children):
    build = _build_path(crate)
    own = [c["kind"] for c in children if c["lockIndex"] == index]
    if kind in (BUILD, RUN):
        require(build is not None, "undeclared build script")
    expected = [] if not build or kind == BUILD else [BUILD if kind == RUN else RUN]
    require(own == expected, "missing or unexpected build-script dependency")


def _generated(root, unit, crate, local):
    base = "build/" + unit + "/"
    directory = root / base / "out"
    require(directory.is_dir() and directory.resolve() == directory and
            _file(root, base + "root-output").read_text(encoding="utf8").strip() == str(directory),
            "relocated build script output " + unit)
    raw = _file(root, base + "output").read_bytes()
    files = {}
    for path in sorted(directory.rglob("*")):
        require(path.resolve(strict=True) == path, "redirected generated file")
        if not path.is_dir():
            label = path.relative_to(root).as_posix()
            files[label] = _digest(_file(root, label))
    libs, changes, env, searches = [], [], [], []
    for line in raw.decode().splitlines():
        if re.match(r"^cargo::?rustc-link-lib=", line):
            match = re.fullmatch(r"cargo::?rustc-link-lib=static=([A-Za-z0-9_.-]+)", line)
            require(match, "unsupported build-script link input")
            libs.append(base + "out/lib" + match[1] + ".a")
        if re.match(r"^cargo::?rustc-link-search=", line):
            searches.append(line.partition("=")[2])
        if re.match(r"^cargo::?rerun-if-env-changed=", line):
            env.append(line.partition("=")[2])
        if re.match(r"^cargo::?rerun-if-changed=", line):
            location, members, _ = crate
            path = Path(os.path.normpath(location / line.partition("=")[2]))
            label = path.relative_to(location).as_posix()
            names = [label] if label in members else sorted(p for p in members if p.startswith(label + "/"))
            require(names, "unbound build-script input " + label)
            for member in names:
                require(_digest(_file(location, member)) == members[member],
                        "changed build-script input " + member)
            changes.append(dict(path=label, members={p: members[p] for p in names}))
    if not changes and not env:
        require(local == [{"Precalculated": crate[2]["package"]["version"]}],
                "wrong build-script version fingerprint")
    else:
        if changes:
            changed = local[0]["RerunIfChanged"]
            require(set(local[0]) == {"RerunIfChanged"} and
                    changed["output"] == str(Path("release") / base / "output") and
                    [Path(p).as_posix() for p in changed["paths"]] == [c["path"] for c in changes],
                    "stale build-script rerun inputs")
            local = local[1:]
        require([item["RerunIfEnvChanged"]["var"] for item in local] == env,
                "wrong build-script environment dependencies")
    require(len(libs) == len(set(libs)) and set(libs) == {p for p in files if p.endswith(".a")},
            "native archive set differs from build-script directives")
    require(set(searches) == ({"native=" + str(directory)} if libs else set()),
            "wrong native archive search directory")
    objects, archives = set(), {}
    for lib in libs:
        members = cargo_archives.ar_members(_file(root, lib).read_bytes())
        for name, sha in members.items():
            label = base + "out/" + name
            require(name.endswith(".o") and label not in objects and files.get(label) == sha,
                    "wrong or missing generated archive member " + name)
            objects.add(label)
        archives[lib] = list(members.items())
    require(objects == {p for p in files if p.endswith(".o")}, "unarchived generated object")
    return dict(directivesSha256=digest(raw), outputs=files, staticArchives=libs,
                archiveMembers=archives, rerunIfChanged=changes)


def _check_bundle(raw, generator):
    """Require every native member to survive bundling in the consuming rlib."""
    members = cargo_archives.ar_members(raw)
    expected = [item for lib in generator["staticArchives"] for item in generator["archiveMembers"][lib]]
    actual = [(k, v) for k, v in members.items() if k != "lib.rmeta" and not k.endswith(".rcgu.o")]
    require("lib.rmeta" in members and actual == expected, "native archive and rlib members differ")


class Products:
    def __init__(self, root, nodes, registries):
        self.root = root
        self.nodes = nodes
        self.registries = registries
        self.index = _index(root)
        self.crates = {}
        self.units = {}
        self.stack = set()
        self.rustc = None

    def binary(self, package, name, image):
        candidates = []
        for key, entries in self.index.items():
            for unit, kind in entries:
                pkg, _, suffix = unit.rpartition("-")
                if pkg == package and kind == "bin-" + name:
                    path = "deps/" + name.replace("-", "_") + "-" + suffix + EXE
                    if (self.root / path).is_file() and _digest(_file(self.root, path)) == image:
                        candidates.append(key)
        require(len(candidates) == 1, "no unique rustc binary matching Cargo product")
        return self.visit(candidates[0], "target", "bin-" + name)

    def visit(self, key, role, expected):
        require(type(key) is int and len(self.index[key]) == 1 and key not in self.stack,
                "missing, cyclic or ambiguous Cargo fingerprint")
        unit, kind = self.index[key][0]
        pkg, _, suffix = unit.rpartition("-")
        require(kind == expected or (expected == "build_script_build" and kind in (RUN, BUILD)),
                "Cargo dependency changed target kind " + unit)
        indices = [i for i, n in enumerate(self.nodes) if n["name"] == pkg]
        require(len(indices) == 1, "ambiguous or absent Cargo.lock package " + pkg)
        index, = indices
        node = self.nodes[index]
        if kind.startswith("bin-"):
            require(not node["source"] and role == "target", "host executable in target slot")
        else:
            require(node["source"], "unsupported local dependency " + pkg)
            if pkg not in self.crates:
                location, members, raw = cargo_archives.package_sources(node, self.registries)
                manifest = tomllib.loads(raw.decode())
                require(manifest["package"]["name"] == pkg and
                        manifest["package"]["version"] == node["version"], "wrong registry manifest")
                self.crates[pkg] = location, members, manifest
            lib = self.crates[pkg][2].get("lib", {})
            if kind == BUILD:
                role = "host-build-script"
            elif kind == RUN:
                role = "build-script-run"
            elif lib.get("proc-macro", False):
                role = "host-proc-macro"
        identity = role + "/" + unit
        if identity in self.units:
            require(self.units[identity]["fingerprint"] == str(key), "duplicate Cargo unit")
            return identity
        self.stack.add(key)
        label = ".fingerprint/" + unit + "/" + kind
        raw = _file(self.root, label + ".json").read_bytes()
        record = parse(raw)
        if self.rustc is None:
            self.rustc = record["rustc"]
        require(type(record["rustc"]) is int and record["rustc"] == self.rustc and
                record["compile_kind"] == 0 and record["rustflags"] == [],
                "unsupported or inconsistent compiler configuration")
        row = dict(role=role, unit=unit, kind=kind, lockIndex=index, checksum=node["checksum"],
                   fingerprint=str(key), recordSha256=digest(raw), dependencies=[])
        for _, crate, public, dep in record["deps"]:
            require(public is False and type(crate) is str, "unsupported Cargo dependency")
            target = self.visit(dep, "target" if role == "target" else "host",
                                crate if crate == "build_script_build" else "lib-" + crate)
            child = self.units[target]
            own = child["lockIndex"] == index
            require((own or child["lockIndex"] in node["dependencies"]) and
                    (not own or child["kind"] == (BUILD if kind == RUN else RUN)) and
                    (child["kind"] != BUILD or (kind == RUN and own)) and
                    (child["kind"] != RUN or own or kind == RUN),
                    "unlocked dependency or wrong generator role " + unit)
            row["dependencies"].append(target)
        require(len(row["dependencies"]) == len(set(row["dependencies"])), "duplicate Cargo dependency")
        if node["source"]:
            _check_generator(self.crates[pkg], kind, index, [self.units[d] for d in row["dependencies"]])
        if kind == RUN:
            row.update(_generated(self.root, unit, self.crates[pkg], record["local"]))
        else:
            row["features"] = _features(record)
            row["declaredFeatures"] = parse(record["declared_features"])
            row["profile"] = str(record["profile"])
            self._compile(row, pkg, suffix, record)
        self.stack.remove(key)
        self.units[identity] = row
        return identity

    def _compile(self, row, pkg, suffix, record):
        kind, unit = row["kind"], row["unit"]
        fp = ".fingerprint/" + unit + "/dep-" + kind
        require(record["local"] == [{"CheckDepInfo": {"dep_info": str(Path("release") / fp),
                                                     "checksum": False}}],
                "stale Cargo dep-info reference " + unit)
        cargo_data = _file(self.root, fp).read_bytes()
        row["cargoDepInfoSha256"] = digest(cargo_data)
        tracked = cargo_targets.fingerprint_inputs(cargo_data)
        if kind == BUILD:
            base = "build/" + unit + "/build_script_build-" + suffix
            products = [base + EXE]
        else:
            base = "deps/" + kind[4:].replace("-", "_") + "-" + suffix
            if kind.startswith("bin-"):
                products = [base + EXE]
            elif row["role"] == "host-proc-macro":
                products = [base + ".dll" if os.name == "nt" else
                            base.replace("deps/", "deps/lib") + (".dylib" if sys.platform == "darwin" else ".so")]
            else:
                products = [base.replace("deps/", "deps/lib") + ext for ext in (".rlib", ".rmeta")]
        row["products"] = {p: _digest(_file(self.root, p)) for p in products}
        if kind == BUILD:
            require(_digest(_file(self.root, "build/" + unit + "/build-script-build" + EXE))
                    == row["products"][products[0]], "changed host build script")
        dep = _file(self.root, base + ".d")
        data = dep.read_bytes()
        row["rustcDepInfoSha256"] = digest(data)
        inputs = cargo_targets.dep_info(data, [dep, *(self.root / p for p in products)], rustc=True)
        if kind.startswith("bin-"):
            row["inputs"] = [p.as_posix() for p in inputs]
            require(tracked == sorted((0, p) for p in row["inputs"]),
                    "Cargo fingerprint and rustc module sets differ")
            return
        location, members, manifest = self.crates[pkg]
        expected = (_build_path(self.crates[pkg]) if kind == BUILD
                    else manifest.get("lib", {}).get("path", "src/lib.rs"))
        require(inputs[0] == location / expected, "wrong locked source root " + unit)
        generated = {}
        for key in row["dependencies"]:
            run = self.units[key]
            if run["kind"] != RUN:
                continue
            generated = run["outputs"]
            build, = [self.units[d] for d in run["dependencies"] if self.units[d]["kind"] == BUILD]
            require(set(build["features"]) == set(row["features"]) and
                    set(build["declaredFeatures"]) == set(row["declaredFeatures"]),
                    "generator features differ")
            if products[0].endswith(".rlib"):
                _check_bundle(_file(self.root, products[0]).read_bytes(), run)
            else:
                require(not run["staticArchives"], "unsupported native bundling outside rlib")
        row["inputs"] = []
        for path in inputs:
            path = Path(os.path.normpath(path))
            if path.is_relative_to(location):
                label = path.relative_to(location).as_posix()
                require(label in members and _digest(_file(location, label)) == members[label],
                        "registry input differs from archive " + label)
                row["inputs"].append(dict(member=label, sha256=members[label]))
            else:
                label = path.relative_to(self.root).as_posix()
                require(label in generated, "unowned generated dependency " + label)
                row["inputs"].append(dict(generated=label, sha256=generated[label]))
        require(tracked == sorted((1, "release/" + r["generated"]) for r in row["inputs"] if "generated" in r),
                "Cargo fingerprint and rustc generated inputs differ")
