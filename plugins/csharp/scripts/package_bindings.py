"""Join compiler identities and source facts to language-independent packages."""
from collections import Counter, defaultdict
import argparse
from pathlib import Path
import runpy

HERE = Path(__file__).resolve().parent
packages = runpy.run_path(str(HERE.parents[1] / "packages/semantic.py"))
sources_api = runpy.run_path(str(HERE / "package_sources.py"))
discover = sources_api["discover"]
require, digest = packages["require"], packages["digest"]


def dec(value):
    return bytes.fromhex(value).decode()


def provenance(files, export, runner):
    return dict(toolchain=runner.key, inputs={k: digest(v) for k, v in files.items()},
                binaries={k: v["blob"] for k, v in runner.assemblies.items()}, export=digest(export))


def edit_attribute(sources, data, prop, attribute, old, new):
    """Change a single compiler-selected literal in a proven source snapshot."""
    rows = [r.split("\t") for r in data.decode().splitlines()]
    manifest = sorted((dec(r[1]), int(r[2]), r[3]) for r in rows if r[0] == "file" and r[4] == "src")
    require(manifest == sorted((k, len(v), digest(v)) for k, v in sources.items()), "stale source snapshot")
    members = [r for r in rows if r[0] == "member" and r[3] == "property" and dec(r[1]) == prop]
    attrs = [r for r in rows if r[0] == "attribute" and dec(r[1]) == prop and dec(r[2]) == attribute]
    require(len(members) == len(attrs) == 1 and dec(attrs[0][3]) == old, "ambiguous or stale property")
    lower = runpy.run_path(str(HERE / "checked_project.py"))["lower_string"]
    return lower(sources, dec(members[0][8]), attrs[0][4:], old, new)


def verify_attribute_edit(before, after, prop, attribute, old, new, sources):
    """Require a single changed literal and file, refusing secondary compiler changes."""
    records = lambda data: [r.split("\t") for r in data.decode().splitlines()]
    original, actual = records(before), records(after)
    require(len(original) == len(actual), "changed compiler inventory")
    member, = [r for r in original if r[0] == "member" and r[3] == "property" and dec(r[1]) == prop]
    site, = [r for r in original if r[0] == "attribute" and dec(r[1]) == prop and dec(r[2]) == attribute]
    require(dec(site[3]) == old and old != new and int(site[4]) > 0, "stale attribute")
    checked = runpy.run_path(str(HERE / "checked_project.py"))
    token = checked["token"]
    edit = checked["resolver_edit"](sources[dec(member[8])], site[4:], old, new)
    width = (len(token(new).encode("utf-16le")) - len(token(old).encode("utf-16le"))) // 2
    for row, got in zip(original, actual):
        expected = row.copy()
        if row[0] == "build":
            require(got[0] == "build" and got[1], "lost build identity")
            continue
        if row[0] == "file" and row[1] == member[8]:
            # Both manifests must separately match the full reconstructed source inventories.
            expected[2:4] = got[2:4]
        if row[0] == "row" and row[2] == member[8]:
            expected = checked["shifted_row"](row, edit, old, new, prop)
        if row == site:
            expected[3] = new.encode().hex()
            expected[7] = str(int(row[7]) + width)
        require(expected == got, "unexpected compiler delta in " + row[0])


def metadata(rows):
    ops, children, bindings, attributes, fields, settings = {}, defaultdict(list), {}, {}, defaultdict(list), {}
    for r in rows:
        if r[0] == "body":
            key = (r[1], r[2])
            require(key not in ops, "ambiguous operation")
            ops[key] = r
            children[r[1], r[3]].append(key)
        elif r[0] == "binding":
            key = (r[1], r[2])
            require(key not in bindings, "ambiguous binding")
            bindings[key] = dict(symbol=dec(r[3]), assembly=dec(r[4]), identity=dec(r[5]),
                                 file=dec(r[6]), referenceSha256=r[7], declaration=dec(r[8]))
        elif r[0] == "member" and r[3] == "property":
            fields[dec(r[2])].append((r[1], dec(r[4]), dec(r[5])))
        elif r[0] == "attribute":
            attributes.setdefault((r[1], dec(r[2])), []).append(dec(r[3]))
        elif r[0] == "startup":
            settings.setdefault(dec(r[1]), []).append(dec(r[3]))
    for key, b in bindings.items():
        require(key in ops and ops[key][4] == "Invocation" and dec(ops[key][12]) == b["symbol"],
                "unmatched compiler binding")

    def shape(key, guard):
        if set(guard) - {"result", "record", "fields", "fieldsFrom", "arguments", "fieldReferences", "startup"}:
            return False
        if guard.get("result") != dec(ops[key][5]):
            return False
        if any(settings.get(k) != [v] for k, v in guard.get("startup", {}).items()):
            return False
        if {"fields", "record", "fieldsFrom"} & guard.keys():
            members = fields.get("T:" + guard.get("record", ""), [])
            if not members or [[n, t] for _, n, t in members] != guard.get("fields"):
                return False
            for name in guard.get("fieldsFrom", []):
                labels = [attributes.get((d, name), []) for d, _, _ in members]
                if any(len(v) != 1 or not v[0] for v in labels) or len({v[0] for v in labels}) != len(labels):
                    return False
        if "arguments" in guard or "fieldReferences" in guard:
            types, refs = [], []
            for child in children[key]:
                if ops[child][4] != "Argument":
                    continue
                while ops[child][4] in ("Argument", "Conversion"):
                    if len(children[child]) != 1:
                        return False
                    child, = children[child]
                types.append(dec(ops[child][5]))
                if ops[child][4] == "FieldReference":
                    refs.append(dec(ops[child][12]))
            if types != guard.get("arguments") or refs != guard.get("fieldReferences", []):
                return False
        return True

    return ops, bindings, shape


def link(data, graph, build, tool_files, installed):
    """Link only against this capture. Source mappings block fallback even when incomplete."""
    require(not graph["refusals"], "incomplete source closure: " + str(graph["refusals"]))
    require(graph["sha256"] == sources_api["_identity"]({k: v for k, v in graph.items() if k != "sha256"}),
            "stale dependency graph")
    require(digest(data) == build["export"] and
            all(build["inputs"].get(k) == v for k, v in graph["inputs"].items()), "stale source or export")
    toolchain = "".join(f"{p}\t{n}\t{h}\n" for p, n, h in tool_files)
    require(digest(toolchain.encode()) == build["toolchain"], "stale toolchain")
    files = {p: h for p, _, h in tool_files}
    require(len(files) == len(tool_files), "ambiguous runtime file")
    rows = [line.split("\t") for line in data.decode().splitlines()]
    ops, bindings, shape = metadata(rows)
    keys = runpy.run_path(str(HERE / "checked_project.py"))["member_keys"](data)
    projects = {}
    for path, project in graph["projects"].items():
        for src in project["sources"]:
            projects.setdefault(src.removeprefix("corpus/dotnet/"), []).append(project)
    require(all(dec(r[1]) in projects for r in rows if r[0] == "file" and r[4] == "src"),
            "compiled source outside of dependency graph")
    sites, calls = [], defaultdict(set)
    bodies = {dec(r[1]) for r in ops.values()}
    for key, op in ops.items():
        if op[4] != "Invocation":
            continue
        owner, target = dec(op[1]), dec(op[12])
        if key not in bindings:
            if target in bodies:
                calls[owner].add(target)
            else:
                sites.append(dict(owner=owner, ordinal=int(op[2]), declaration=target,
                                  state="unknown", reason="no concrete source body or package binding"))
            continue
        b = bindings[key]
        owners = projects.get(dec(op[7]), [])
        refs = [ref for project in owners for ref in project["packages"]]
        source = {ref["sourceCandidate"] for ref in refs if ref["sourceCandidate"] and
                  ref["id"].casefold() == b["assembly"].casefold()}

        def matches(m):
            if len(owners) != 1 or not shape(key, m["guard"]):
                return False
            dep = m["dependency"]
            name, version = dep["id"], dep["version"]
            if dep["kind"] == "nuget":
                if name.casefold() != b["assembly"].casefold():
                    return False
                chosen = [r for r in refs if r["id"].casefold() == name.casefold()]
                if len(chosen) != 1 or chosen[0]["version"] != version or chosen[0]["sourceCandidate"]:
                    return False
                archive = files.get(f"feed/{name.lower()}.{version}.nupkg")
                if not archive or archive != dep.get("archiveSha256"):
                    return False
                runtime = build["binaries"].get("out/exporter/" + b["file"])
            elif dep["kind"] == "framework":
                runtime = files.get(f"shared/{name}/{version}/" + b["file"])
                prefix = f"packs/{name}.Ref/{version}/ref/"
                if not any(p.startswith(prefix) and p.endswith("/" + b["file"]) and h == b["referenceSha256"]
                           for p, h in files.items()):
                    return False
            else:
                return False
            return bool(runtime) and dict(b, runtimeSha256=runtime) == m["binding"]

        request = dict(language="csharp", declaration=b["declaration"], matches=matches)
        if len(source) == 1:
            request["source"] = next(iter(source))
        elif source:
            request["refusal"] = "ambiguous package sources"
        result = packages["resolve"](request, installed)
        sites.append(dict(result, owner=owner, ordinal=int(op[2]), **b))
    for site in sites:
        site["construct"] = "csharp-roslyn:" + keys[site["owner"]]
    return dict(sites=sites, calls={k: sorted(v) for k, v in calls.items()},
                sourceGraph=graph["sha256"], export=build["export"], toolchain=build["toolchain"])


def explain(index, root):
    """All reachable external obligations, including unresolved edges and recursion."""
    pending, seen = [root], set()
    while pending:
        node = pending.pop()
        if node not in seen:
            seen.add(node)
            pending.extend(index["calls"].get(node, []))
    return [s for s in index["sites"] if s["owner"] in seen]


def proposals(index):
    """Group unhandled call sites by declaration and image. Never auto-install a proposal."""
    counts = Counter((s.get("referenceSha256"), s["declaration"], s["reason"])
                     for s in index["sites"] if s["state"] == "unknown")
    return [dict(referenceSha256=h, declaration=d, reason=r, uses=n)
            for (h, d, r), n in counts.most_common()]


def commit_facts(out, index):
    """Expose the obligations through ordinary transitive noema-query effects."""
    checked = runpy.run_path(str(HERE / "checked_project.py"))
    data = (out / "project.nsem").read_bytes()
    require(digest(data) == index["export"], "stale package index")
    ops = {(dec(r[1]), int(r[2])): r for r in checked["records"](data) if r[0] == "body"}
    lines = []

    def escape(s):
        return s.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", " ")

    for site in index["sites"]:
        row = ops[site["owner"], site["ordinal"]]
        owner = site["construct"]
        path = "dotnet/" + dec(row[7])
        span = f"{row[8]}:{row[9]}-{row[10]}:{row[11]}"

        def emit(kind, rel, obj, why):
            lines.append("\t".join(map(escape, [kind, rel, owner, obj, why, path, span])))

        if site.get("referenceSha256"):
            emit("edge", "consumes", "assembly:" + site["referenceSha256"] + ":" + site["declaration"],
                 "roslyn-bound-image")
        if site["state"] == "contract":
            emit("edge", "consumes", "package:" + site["key"] + ":" + site["entry"], "semantic-contract")
            for effect in site["effects"]:
                emit("edge", "effect", "effect:contract:" + effect, "semantic-contract")
            # A query fact is keyed by relation, endpoints and span. Separate
            # reasons at the same endpoint would overwrite one another.
            conditions = " / ".join([site["domain"], *site["assumptions"]])
            emit("unknown", "analysis", site["entry"], "conditional on " + conditions)
        else:
            emit("unknown", "analysis", site["declaration"], site.get("reason", "pending source verification"))
    facts = out / "packages.tsv"
    facts.write_bytes(("\n".join(lines) + "\n").encode())
    checked["run"](checked["QUERY"], "--db", out / "store.db", "commit-facts", "--repo", checked["REPO"], facts)


def attach(out, material, installed):
    index = link(*material, installed)
    commit_facts(out, index)
    report = dict(index=index, sourceGraph=material[1], proposals=proposals(index))
    (out / "contracts.json").write_bytes(packages["canonical"](report).encode())
    return index


def record_observations(out, results):
    """Store a readable summary, never a credential used to authorize future runs."""
    checked = runpy.run_path(str(HERE / "checked_project.py"))
    rows = ["semantic-packages\tobservations\t0\t~columns\tblock\tentry\tlevel\tcases\tsite\tpackage\tevidence"]
    for i, (site, evidence) in enumerate(results, 1):
        use = site["owner"] + "#" + str(site["ordinal"])
        level = evidence.level
        if evidence.interval:
            level += " " + "..".join(map(str, evidence.interval))
        cols = [site["entry"], level, str(len(evidence.observations)), use, site["key"], evidence.key]
        require(not any(c in s for c in "\t\r\n\\" for s in cols), "invalid observation row")
        rows.append("\t".join(["semantic-packages", "observations", str(i), evidence.context, *cols]))
    path = out / "observations.tsv"
    path.write_bytes(("\n".join(rows) + "\n").encode())
    cmd = [checked["QUERY"], "--db", out / "store.db"]
    checked["run"](*cmd, "commit-report", path)
    report = checked["run"](*cmd, "report", "semantic-packages")
    require(all(e.key in report and s["entry"] in report for s, e in results), "lost stored evidence summary")


def ingest(sources, out, roots, folders, package_sources=None):
    """Normal checked C# ingestion with installed contracts. This never grants test evidence."""
    checked = runpy.run_path(str(HERE / "checked_project.py"))
    tools = checked["tools"]
    captures = []

    def exported(files, data, runner):
        graph = discover(files, roots, package_sources)
        captures.append((data, graph, provenance(files, data, runner), runner.tool_files))

    def build(printed, suites):
        return tools["run_project"](printed, suites, on_export=exported)

    checked["capture"](sources, out, {}, build)
    material, = captures
    installed = [packages["install"](folder, out / "installed") for folder in folders]
    return attach(out, material, installed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--package", action="append", type=Path, default=[])
    args = parser.parse_args()
    checked = runpy.run_path(str(HERE / "checked_project.py"))
    inventory = checked["tools"]["snapshot"]({})
    source = {k.removeprefix("corpus/dotnet/"): v for k, v in inventory.items()
              if k.startswith("corpus/dotnet/") and k.endswith(".cs")}
    roots = [k for k in inventory if k.startswith("corpus/dotnet/") and k.endswith(".csproj")]
    index = ingest(source, args.out.resolve(), roots, args.package)
    print("Invocation boundaries", dict(Counter(s["state"] for s in index["sites"])))
