"""Direct Cargo requirements observed from trusted Git bytes (WG-7171).

One ordinary manifest and an explicit closed set of positive target facts.
No workspace selection, package lookup, feature unification or build effects.
"""
from __future__ import annotations

import re

_NAME = re.compile(r"(?!_$)[A-Za-z_][A-Za-z0-9_-]*")
_KEYED = {"target_arch", "target_os", "target_vendor", "target_env", "target_abi",
          "target_family", "target_endian", "target_pointer_width", "target_feature", "target_has_atomic"}
_FLAGS = {"unix", "windows"}


def _require(ok, what):
    if not ok:
        raise ValueError(what)


def _table(value, *keys):
    _require(type(value) is dict and (not keys or value.keys() <= set(keys)), "unsupported Cargo fields")
    return value


def _strings(values):
    _require(type(values) is list and all(type(x) is str for x in values)
             and len(set(values)) == len(values), "expected distinct strings")
    return values


def _release(version):
    _require(type(version) is str and len(version.split(".")) == 3 and all(
        re.fullmatch(r"0|[1-9][0-9]{0,19}", v) and int(v) < 2**64 for v in version.split(".")
    ), "expected an exact numeric release")


def _resolve(manifest, relative):
    stack = manifest.split("/")[:-1]
    for part in relative.split("/"):
        if part == "..":
            _require(stack, "path escapes the repository")
            stack.pop()
        elif part != ".":
            _require(re.fullmatch(r"[A-Za-z0-9_.-]+", part) and not part.endswith("."), "unsafe Cargo path")
            stack.append(part)
    return "/".join(stack)


def _cfg(text, facts, *, features=None):
    _require(text.startswith("cfg(") and text.endswith(")"), "expected a cfg predicate")
    tokens = re.findall(r'"[A-Za-z0-9_.-]*"|[A-Za-z0-9_]+|[^ \t]', text[4:-1])
    tokens.reverse()

    def take(expected):
        _require(tokens and tokens.pop() == expected, "malformed cfg predicate")

    def expr():
        key = tokens.pop()
        if key in _FLAGS:
            return (key, None) in facts
        if key in _KEYED or key == "feature":
            take("=")
            literal = tokens.pop()
            _require(len(literal) >= 2 and literal.startswith('"') and literal.endswith('"'), "expected cfg string")
            value = literal[1:-1]
            if key == "feature":
                _require(features is not None and value in features[0], "missing cfg feature provenance")
                return value in features[1]
            return (key, value) in facts
        _require(key in ("not", "any", "all"), "unsupported cfg predicate")
        take("(")
        if key == "not":
            result = not expr()
        else:
            args = []
            while tokens and tokens[-1] != ")":
                args.append(expr())  # Parse inactive branches too.
                if not tokens or tokens[-1] != ",":
                    break
                tokens.pop()
            result = (any if key == "any" else all)(args)
        take(")")
        return result

    try:
        result = expr()
    except (IndexError, RecursionError) as exc:
        raise ValueError("invalid cfg nesting or missing operand") from exc
    _require(not tokens, "trailing cfg tokens")
    return result


def _context(manifest, doc):
    _table(doc, "package", "dependencies", "target", "features", "profile", "workspace", "lib", "bin")
    pkg = _table(doc.get("package"), "name", "version", "edition", "publish", "description")
    _require(type(pkg.get("name")) is str and _NAME.fullmatch(pkg["name"])
             and pkg.get("edition") in ("2018", "2021", "2024")
             and type(pkg.get("publish", True)) is bool and type(pkg.get("description", "")) is str,
             "unsupported package metadata")
    _release(pkg.get("version"))
    _require(doc.get("workspace", {}) == {}, "workspace resolution required")
    lib = _table(doc.get("lib", {}), "name", "path", "crate-type")
    if "name" in lib:
        _require(type(lib["name"]) is str and _NAME.fullmatch(lib["name"]) and "-" not in lib["name"],
                 "unsupported library name")
    if "path" in lib:
        _require(type(lib["path"]) is str and lib["path"].endswith(".rs"), "invalid library path")
        _resolve(manifest, lib["path"])
    _require(lib.get("crate-type", ["lib"]) in (["lib"], ["rlib"]), "unsupported crate type")
    if "bin" in doc:
        _require(type(doc["bin"]) is list and doc["bin"], "expected nonempty binary declarations")
        names, paths = set(), set()
        if "lib" in doc:
            paths.add(_resolve(manifest, lib.get("path", "src/lib.rs")).casefold())
        for binary in doc["bin"]:
            _table(binary, "name", "path")
            name, path = binary.get("name"), binary.get("path")
            _require(type(name) is str and _NAME.fullmatch(name)
                     and type(path) is str and path.endswith(".rs"), "invalid explicit binary")
            key, location = name.lower().replace("-", "_"), _resolve(manifest, path).casefold()
            _require(key not in names and location not in paths, "aliased explicit binary")
            names.add(key)
            paths.add(location)
    profile = _table(doc.get("profile", {}), "release")
    level = _table(profile.get("release", {}), "opt-level").get("opt-level", 0)
    _require((type(level) is int and 0 <= level <= 3) or level in ("s", "z"), "unsupported release profile")


def _rules(manifest, doc, facts):
    groups = [(True, _table(doc.get("dependencies", {})))]
    for target, group in _table(doc.get("target", {})).items():
        deps = _table(group, "dependencies").get("dependencies")
        groups.append((_cfg(target, facts), _table(deps)))
    names, paths = set(), {manifest.casefold()}
    for applies, group in groups:
        for name, spec in group.items():
            alias = name.replace("-", "_")
            _require(_NAME.fullmatch(name) and alias not in names, "unsupported or aliased dependency")
            names.add(alias)
            if type(spec) is str:
                spec = {"version": spec}
            _table(spec, "path", "version", "optional", "default-features", "features")
            optional, default = spec.get("optional", False), spec.get("default-features", True)
            _require(type(optional) is bool and type(default) is bool, "expected dependency flags")
            features = _strings(spec.get("features", []))
            _require(all(_NAME.fullmatch(x) for x in features), "unsupported dependency feature")
            _require(("version" in spec) != ("path" in spec), "expected one pinned version or path")
            version = path = None
            if "version" in spec:
                pin = spec["version"]
                _require(type(pin) is str and pin.startswith("="), "version ranges unsupported")
                version = pin[1:]
                _release(version)
            else:
                _require(type(spec["path"]) is str, "expected dependency path")
                path = _resolve(manifest, spec["path"] + "/Cargo.toml")
                _require(path.casefold() not in paths, "self or aliased dependency path")
                paths.add(path.casefold())
            yield applies, optional, dict(name=name, version=version, manifest=path,
                                          defaultFeatures=default, features=features)


def _read(manifest, raw, facts):
    try:
        import tomllib
    except ModuleNotFoundError:
        import tomli as tomllib

    _require(type(raw) is bytes and type(facts) is list, "invalid manifest inputs")
    _require(type(manifest) is str and all(p not in (".", "..") for p in manifest.split("/"))
             and _resolve(manifest, "Cargo.toml") == manifest, "invalid manifest path")
    for part in manifest.split("/"):
        _require(re.fullmatch(r"[A-Za-z0-9_.-]+", part) and not part.endswith("."), "invalid path component")
    positive = set()
    for pair in facts:
        _require(type(pair) in (list, tuple) and len(pair) == 2 and type(pair[0]) is str, "invalid cfg fact")
        key, val = pair
        _require((key in _FLAGS and val is None) or (key in _KEYED and type(val) is str
                 and re.fullmatch(r"[A-Za-z0-9_.-]*", val)), "unsupported cfg fact")
        positive.add((key, val))
    try:
        doc = tomllib.loads(raw.decode("utf-8"))
    except (ValueError, RecursionError, OverflowError) as exc:
        raise ValueError("invalid manifest TOML") from exc
    _context(manifest, doc)
    rules = list(_rules(manifest, doc, positive))
    graph = {k: _strings(v) for k, v in _table(doc.get("features", {})).items()}
    _require(all(_NAME.fullmatch(k) for k in graph), "invalid feature name")
    terminals = {"dep:" + row["name"] for _, optional, row in rules if optional}
    refs = {ref for arcs in graph.values() for ref in arcs}
    for terminal in terminals - refs:
        name = terminal[4:]
        _require(name not in graph, "implicit feature collision")
        graph[name] = [terminal]
    _require(refs <= graph.keys() | terminals, "unknown feature or dependency")
    return doc, rules, graph, terminals


def project(manifest: str, raw: bytes, facts: list, defaults: bool, requested: list[str]) -> dict:
    """Return feature closure and the ordered, target-filtered direct requirements."""
    _, rules, graph, terminals = _read(manifest, raw, facts)
    _require(type(defaults) is bool and set(_strings(requested)) <= graph.keys(), "invalid feature choices")
    active = set(requested)
    if defaults and "default" in graph:
        active.add("default")
    pending = list(active)
    while pending:
        for ref in graph.get(pending.pop(), ()):
            if ref not in active:
                active.add(ref)
                pending.append(ref)
    return dict(features=sorted(active & graph.keys()),
                activatedDependencies=sorted(x[4:] for x in active & terminals),
                requirements=[row for applies, optional, row in rules
                              if applies and (not optional or "dep:" + row["name"] in active)])


def verify(manifest: str, raw: bytes, facts: list, defaults: bool, requested: list[str], claimed: object) -> dict:
    """Require exact activation sets and direct edge order, including Boolean types."""
    expected = project(manifest, raw, facts, defaults, requested)
    _require(type(claimed) is dict and claimed == expected and all(
        type(row) is dict and type(row["defaultFeatures"]) is bool for row in claimed["requirements"]
    ), "Cargo feature activation or direct requirements differ")
    return expected


def host_configuration(info: dict) -> tuple[str, list]:
    """Read Cargo's native rustc probe. A cross-target invocation or ambiguous
    cache needs a separate, explicit observation of the selected target.
    """
    hosts, configs = [], []
    for obs in info["outputs"].values():
        if obs["success"] is not True:
            continue
        lines = obs["stdout"].splitlines()
        hosts.extend(line[6:] for line in lines if line.startswith("host: "))
        facts = []
        for line in lines:
            key, _, value = line.partition("=")
            if key in _KEYED:
                _require(re.fullmatch(r'"[A-Za-z0-9_.-]*"', value), "invalid rustc cfg")
                facts.append([key, value[1:-1]])
            elif line in _FLAGS:
                facts.append([line, None])
        if facts:
            configs.append(facts)
    _require(len(hosts) == len(configs) == 1 and re.fullmatch(r"[a-z0-9_]+(?:-[a-z0-9_]+)+", hosts[0]),
             "ambiguous Cargo rustc host configuration")
    facts = configs[0]
    _require(len(facts) == len(set(map(tuple, facts)))
             and all(sum(k == key for k, _ in facts) == 1 for key in
                     ("target_arch", "target_os", "target_vendor", "target_env", "target_pointer_width")),
             "incomplete or duplicated rustc target facts")
    return hosts[0], facts


def production(raw: bytes, query: dict, info: dict, features: list) -> dict:
    """Independently bind the active requirements to the observed compiler."""
    host, facts = host_configuration(info)
    _require(sorted(query["facts"]) == sorted(facts), "Cargo target configuration mismatch")
    actual = project(query["manifest"], raw, facts, query["defaults"], query["requested"])
    _require(sorted(_strings(features)) == actual["features"], "Cargo root features differ")
    version, = [obs["stdout"].splitlines() for obs in info["outputs"].values()
                if obs["success"] is True and "host: " + host in obs["stdout"].splitlines()]
    return dict(target=host, compilerVersion=version, **actual)
