"""Discover C# source candidates in a supplied snapshot (WG-7085).

This reads literal declarations, not evaluated MSBuild or NuGet restore results.
An explicit package mapping is provenance supplied by the caller. It never proves
that the project builds the referenced binary or that its semantics are checked.
"""
from hashlib import sha256
import json
import re
import xml.etree.ElementTree as ET


def _identity(value):
    return sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def _relative(base, path):
    """Resolve both slash conventions inside the virtual input root only."""
    if not path or path.startswith(("/", "\\")) or re.search(r'[\x00-\x1f:*?"<>|;]|[$@%]\(|%[0-9a-fA-F]{2}', path):
        raise ValueError("unsupported-path")
    parts = base.split("/") if base else []
    for part in path.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            if not parts:
                raise ValueError("path-escape")
            parts.pop()
        elif part.endswith((".", " ")):
            raise ValueError("unsupported-path")
        else:
            parts.append(part)
    if not parts:
        raise ValueError("unsupported-path")
    return "/".join(parts)


def _ancestors(folder):
    while True:
        yield folder + "/" if folder else ""
        if not folder:
            return
        folder = folder.rpartition("/")[0]


def _tag(node):
    return node.tag.rsplit("}", 1)[-1]


def _metadata(node, key, default=""):
    values = ([node.attrib[key]] if key in node.attrib else []) + [
        (child.text or "").strip() for child in node if _tag(child) == key]
    if len(values) > 1 or (values and re.search(r"[$@%]\(", values[0])):
        raise ValueError("unsupported-metadata")
    return values[0] if values else default


def discover(inputs: dict[str, bytes], roots: list[str],
             package_sources: dict[tuple[str, str], str] | None = None) -> dict:
    """Walk roots and explicit (NuGet id, declared version) -> project candidates.

    Paths are snapshot-relative. Only reached files contribute to the graph hash.
    Each project also has its own inputSha256 over its project, settings, sources
    and additional files. Refusals describe incomplete discovery, never success.
    """
    problems = set()
    files, names, projects, reached = {}, {}, {}, {}

    def refuse(project, reason, detail):
        problems.add((project, reason, detail))

    for raw, data in sorted(inputs.items()):
        try:
            path = _relative("", raw)
        except ValueError as error:
            refuse("", str(error), raw)
            continue
        key = path.casefold()
        if key in names:
            refuse("", "ambiguous-path", path)
            files.pop(names[key], None)
            names[key] = None
        else:
            names[key] = path
            files[path] = data

    def resolve(owner, folder, literal, kind):
        try:
            path = _relative(folder, literal)
        except ValueError as error:
            refuse(owner, str(error), literal)
            return None
        if kind == "project" and not path.lower().endswith(".csproj"):
            refuse(owner, "unsupported-project", path)
            return None
        actual = names.get(path.casefold())
        if not actual:
            refuse(owner, "missing-" + kind, path)
        return actual

    candidates = {}
    for (package, version), path in sorted((package_sources or {}).items()):
        key = (package.casefold(), version)
        if key in candidates:
            refuse("", "ambiguous-package-source", package + "/" + version)
            candidates[key] = None
        else:
            candidates[key] = path

    def digest(path):
        if path not in reached:
            reached[path] = sha256(files[path]).hexdigest()
        return reached[path]

    def read_project(path):
        folder = path.rpartition("/")[0]
        prefix = folder + "/" if folder else ""
        settings, additional, sources, references, packages = {}, {}, {}, [], []
        result = dict(sha256=digest(path), sources=sources, settings=settings,
                      additionalFiles=additional, references=references, packages=packages)
        projects[path] = result
        ancestors = list(_ancestors(folder))

        def nearest(name):
            return next((names[(d + name).casefold()] for d in ancestors if names.get((d + name).casefold())), None)

        def setting(name):
            if name:
                settings[name] = digest(name)
            return name

        setting(nearest("global.json"))
        setting(names.get((prefix + "packages.lock.json").casefold()))
        for d in ancestors:
            for filename in ("nuget.config", ".editorconfig"):
                setting(names.get((d + filename).casefold()))
        before = [setting(nearest(n)) for n in ("Directory.Build.props", "Directory.Packages.props")]
        after = setting(nearest("Directory.Build.targets"))
        defaults = {"EnableDefaultItems": True, "EnableDefaultCompileItems": True}

        def item(node):
            kind, literal = _tag(node), node.get("Include", "").strip()
            if any("Condition" in n.attrib for n in node.iter()):
                raise ValueError("conditional-item")
            if not literal or {"Exclude", "Remove", "Update"} & node.attrib.keys():
                raise ValueError("unsupported-item")
            if kind == "ProjectReference":
                output = _metadata(node, "OutputItemType")
                use = _metadata(node, "ReferenceOutputAssembly", "true").lower()
                if use not in ("true", "false"):
                    raise ValueError("unsupported-reference-output")
                target = resolve(path, folder, literal, "project")
                if target:
                    edge = dict(project=target, outputItemType=output, referenceOutputAssembly=use == "true")
                    if edge not in references:
                        references.append(edge)
            elif kind == "PackageReference":
                version = _metadata(node, "Version")
                if not re.fullmatch(r"[A-Za-z0-9_.-]+", literal) or not re.fullmatch(
                        r"\d+(?:\.\d+){0,3}(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?", version):
                    raise ValueError("unsupported-package-version")
                mapped = candidates.get((literal.casefold(), version))
                target = resolve(path, "", mapped, "project") if mapped is not None else None
                package = dict(id=literal, version=version, sourceCandidate=target)
                if package not in packages:
                    packages.append(package)
            elif kind in ("Compile", "AdditionalFiles"):
                source = kind == "Compile"
                if source and not literal.lower().endswith(".cs"):
                    raise ValueError("unsupported-compile")
                target = resolve(path, folder, literal, "source" if source else "additional-file")
                if target:
                    (sources if source else additional)[target] = digest(target)
            else:
                raise ValueError("unsupported-item")

        for config in filter(None, [*before, path, after]):
            try:
                xml = files[config].decode("utf-8-sig")
                if "<!DOCTYPE" in xml or "<!ENTITY" in xml:
                    raise ValueError("unsupported XML declaration")
                tree = ET.fromstring(xml)
                if _tag(tree) != "Project":
                    raise ValueError("expected Project")
            except (ValueError, ET.ParseError) as error:
                refuse(path, "invalid-project-xml", f"{config}: {error}")
                continue
            if config == path and tree.get("Sdk") not in ("Microsoft.NET.Sdk", "Microsoft.NET.Sdk.Web"):
                refuse(path, "unsupported-sdk", config)
                defaults["EnableDefaultItems"] = False
            for group in tree:
                kind = _tag(group)
                if "Condition" in group.attrib:
                    refuse(path, "conditional-group", config + ": " + kind)
                elif kind == "ItemGroup":
                    for node in group:
                        try:
                            item(node)
                        except ValueError as error:
                            refuse(path, str(error), f"{config}: {_tag(node)} {node.get('Include', '')}")
                elif kind == "PropertyGroup":
                    for node in group:
                        name, value = _tag(node), (node.text or "").strip().lower()
                        if "Condition" in node.attrib:
                            refuse(path, "conditional-property", config + ": " + name)
                        elif name in defaults and value in ("true", "false"):
                            defaults[name] = value == "true"
                        elif name in defaults or name.startswith(("DefaultItemExcludes", "BaseIntermediateOutputPath",
                                                                 "BaseOutputPath", "ImportDirectoryBuild")):
                            refuse(path, "unsupported-property", config + ": " + name)
                else:
                    refuse(path, "unsupported-msbuild", config + ": " + kind)

        if all(defaults.values()):
            for name in files:
                if name.startswith(prefix) and name.lower().endswith(".cs") and not any(
                        part.lower() in ("obj", "bin") or part.startswith(".")
                        for part in name[len(prefix):].split("/")[:-1]):
                    sources[name] = digest(name)
        for source in sources:
            for d in _ancestors(source.rpartition("/")[0]):
                setting(names.get((d + ".editorconfig").casefold()))
        result["inputSha256"] = _identity({path: result["sha256"], **settings, **sources, **additional})
        return {r["project"] for r in references} | {p["sourceCandidate"] for p in packages if p["sourceCandidate"]}

    selected = sorted({p for root in roots if (p := resolve("", "", root, "project"))})
    if not roots:
        refuse("", "missing-root", "")
    stack = [(path, ()) for path in reversed(selected)]
    while stack:
        path, trail = stack.pop()
        if path in trail:
            refuse(trail[-1], "project-cycle", " -> ".join((*trail[trail.index(path):], path)))
        elif path not in projects:
            children = read_project(path)
            stack.extend((child, (*trail, path)) for child in sorted(children, reverse=True))
    result = dict(roots=selected, projects=projects, inputs=reached,
                  refusals=[dict(project=p, reason=r, detail=d) for p, r, d in sorted(problems)])
    result["sha256"] = _identity(result)
    return result


def self_test():
    """Exercise the graph and its failure modes entirely in memory."""
    def project(items=""):
        return ('<Project Sdk="Microsoft.NET.Sdk"><ItemGroup>' + items + '</ItemGroup></Project>').encode()

    def check(condition, message):
        if not condition:
            raise AssertionError(message)

    root, left, right, leaf = [f"src/{name}/{name}.csproj" for name in ("Root", "L", "R", "Leaf")]
    candidate = "vendor/Other/Other.csproj"
    base = {
        root: project(r'<ProjectReference Include="..\L\L.csproj"/>'
                      '<ProjectReference Include="../R/R.csproj" OutputItemType="Analyzer" '
                      'ReferenceOutputAssembly="false"/><AdditionalFiles Include="../../schema.txt"/>'
                      '<PackageReference Include="Demo"><Version>1.2.3</Version></PackageReference>'),
        left: project('<ProjectReference Include="../Leaf/Leaf.csproj"/>'),
        right: project('<ProjectReference Include="../Leaf/./Leaf.csproj"/>'),
        leaf: project(), "src/Leaf/F.cs": b"class F{}", "src/Leaf/obj/Bad.cs": b"ignore",
        "src/Directory.Build.props": b"<Project/>", "schema.txt": b"schema",
        candidate: project(), "vendor/Other/F.cs": b"class Different{}",
    }
    graph = discover(base, [root, root])
    projects = graph["projects"]
    check(not graph["refusals"] and set(projects) == {root, left, right, leaf}, "diamond closure")
    check(projects[root]["references"][1] == dict(project=right, outputItemType="Analyzer",
                                                   referenceOutputAssembly=False), "analyzer reference")
    check(projects[root]["packages"] == [dict(id="Demo", version="1.2.3", sourceCandidate=None)],
          "no guessed package source")
    check("schema.txt" in projects[root]["additionalFiles"] and
          "src/Directory.Build.props" in projects[leaf]["settings"], "settings and generator inputs")
    check(set(projects[leaf]["sources"]) == {"src/Leaf/F.cs"}, "generated input exclusion")
    check(discover(dict(reversed(list(base.items()))), [root]) == graph, "canonical ordering")
    changed = discover({**base, "src/Leaf/F.cs": b"class NewF{}"}, [root])
    check(changed["sha256"] != graph["sha256"] and
          changed["projects"][leaf]["inputSha256"] != projects[leaf]["inputSha256"], "source identity")
    mapped = discover(base, [root], {("demo", "1.2.3"): candidate})
    check(mapped["projects"][root]["packages"][0]["sourceCandidate"] == candidate and
          "vendor/Other/F.cs" in mapped["projects"][candidate]["sources"], "explicit third-party candidate")
    check(discover(base, [root], {("Demo", "1.2.4"): candidate}) == graph, "version mismatch")
    cycle = discover({**base, leaf: project('<ProjectReference Include="../Root/Root.csproj"/>')}, [root])
    check({r["reason"] for r in cycle["refusals"]} == {"project-cycle"}, "cycle")
    invalid = discover({**base, root: project(
        '<ProjectReference Include="../../../outside.csproj"/><ProjectReference Include="missing.csproj"/>'
        '<ProjectReference Include="../L/L.csproj" Condition="false"/><Compile Include="absent.cs"/>'
        '<PackageReference Include="X" Version="$(Version)"/>')}, [root])
    check(set(invalid["projects"]) == {root} and {r["reason"] for r in invalid["refusals"]} == {
        "path-escape", "missing-project", "conditional-item", "missing-source", "unsupported-metadata"},
        "unresolved or conditional references")
