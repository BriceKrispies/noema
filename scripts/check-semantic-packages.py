"""WG-7085. Capture compiled calls and compare installed packages with isolated real libraries."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CS = ROOT / "plugins/csharp"
PACKAGES = ROOT / "plugins/packages"
checker = runpy.run_path(str(ROOT / "scripts/check-csharp-witnesses.py"))
project = checker["project"]
tools = project["tools"]
require = tools["require"]
frontend = runpy.run_path(str(CS / "scripts/package_bindings.py"))
semantic = frontend["packages"]
unhex = project["unhex"]
canonical = semantic["canonical"]
identity = semantic["identity"]
PROPERTY = "P:Quarry.Service.Reports.UtilizationRow.Minutes"
ATTRIBUTE = "Newtonsoft.Json.JsonPropertyAttribute"
ROOTS = ["corpus/dotnet/Quarry.Service/Quarry.Service.csproj", "corpus/dotnet/Quarry.Rules/Quarry.Rules.csproj"]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def fixtures():
    batches = {p.name.removesuffix(".cases.tsv"): p.read_bytes()
               for p in sorted((CS / "agreement/packages").glob("*.cases.tsv"))}
    status = batches["Results.StatusCode"]
    seen = {int(line.split(b"\t")[1]) for line in status.splitlines()[1:]}
    batches["Results.StatusCode"] = status.rstrip(b"\r\n") + b"\n" + b"".join(
        f"code-{i}\t{i}\n".encode() for i in range(100, 600) if i not in seen)
    return batches


def capture(out, sources, regression):
    batches = fixtures()
    require(len(batches) == 3, "incomplete package oracle inventory")

    def build(printed, suites):
        files = tools["snapshot"](printed)
        require({p.removeprefix("corpus/dotnet/"): b for p, b in files.items()
                 if p.startswith("corpus/dotnet/") and p.lower().endswith(".cs")} == printed, "extra project source")
        adapter = PACKAGES / "tests/PackageOracle.cs"
        files["plugins/csharp/exporter/NoemaCsExport/PackageOracle.cs"] = adapter.read_bytes()
        with tempfile.TemporaryDirectory(prefix="nsp-") as work:
            runner = tools["Runner"](work)
            runner.build(files)
            export = runner.export(files)
            (out / "project.nsem").write_bytes(export)
            print("Roslyn export", digest(export), flush=True)
            provenance = dict(frontend["provenance"](files, export, runner), cases={})
            for name, batch in batches.items():
                answers = runner.agree(name, batch)
                (out / (name + ".outputs.tsv")).write_bytes(answers)
                provenance["cases"][name] = [digest(batch), digest(answers)]
                print("Compiler oracle", name, len(answers.splitlines()), flush=True)
            (out / "build.json").write_text(json.dumps(provenance, sort_keys=True), encoding="utf8")
            return export, {k: runner.agree(k, v) for k, v in suites.items()}

    data, _, results = project["capture"](sources, out, checker["test_cases"]() if regression else {}, build)
    if regression:
        checker["check_generators"](out, project["records"](data))
        require(len(results) == 23 and sum(results.values()) == 467, "unexpected C# regression inventory")
        print("Checked", sum(results.values()), "member observations")


def rename(sources, data, before, after):
    return frontend["edit_attribute"](sources, data, PROPERTY, ATTRIBUTE, before, after)


def read_capture(out, sources):
    build = json.loads((out / "build.json").read_bytes())
    data = (out / "project.nsem").read_bytes()
    files = tools["snapshot"](sources)
    files["plugins/csharp/exporter/NoemaCsExport/PackageOracle.cs"] = (PACKAGES / "tests/PackageOracle.cs").read_bytes()
    require({k: digest(v) for k, v in files.items()} == build["inputs"], "stale source, build or oracle adapter")
    graph = frontend["discover"](files, ROOTS)
    require({k for p in graph["projects"].values() for k in p["sources"]} ==
            {"corpus/dotnet/" + k for k in sources}, "source closure mismatch")
    tool_dir = Path(os.environ.get("NOEMA_CS_TOOLS_DIR", ROOT / "out/csharp"))
    tree = json.loads((tool_dir / "dotnet-tree.json").read_bytes())["files"]
    return data, graph, build, tree


def wire(name, payload, labels):
    if name == "Results.StatusCode":
        return int(payload)
    rows = []
    for text in ([] if payload == "-" else payload.split(";")):
        tool, label, count, minutes = text.split(",")
        if name == "SqlMapper.QueryAsync":
            rows.append([[2, "minutes", int(minutes)], [2, "tool_id", int(tool)],
                         [1, "NAME"] if label == "-" else [0, "NAME", label],
                         [2, "reservations", int(count)]])
        elif name == "JsonConvert.SerializeObject":
            rows.append([[2, labels[0], int(tool)],
                         [1, labels[1]] if label == "-" else [0, labels[1], unhex(label)],
                         [2, labels[2], int(count)], [2, labels[3], int(minutes)]])
        else:
            raise ValueError("missing oracle codec")
    return rows


def observations(out, name, batch, data, build):
    raw = (out / (name + ".outputs.tsv")).read_bytes()
    require(build["cases"][name] == [digest(batch), digest(raw)], "changed oracle cases")
    header, *cases = batch.decode().splitlines()
    labels = [unhex(r[3]) for r in project["records"](data) if r[0] == "attribute" and
              unhex(r[1]).startswith(PROPERTY.rsplit(".", 1)[0] + ".") and unhex(r[2]) == ATTRIBUTE]
    require(len(labels) == 4, "ambiguous record projection")
    inputs = {k: wire(name, v, labels) for k, v in (line.split("\t") for line in cases)}
    answers = project["records"](raw)
    count = 500 if name == "Results.StatusCode" else 12
    require(len(inputs) == len(cases) == count and list(inputs) == [k for k, v in answers] and
            all(v.startswith("s:") for k, v in answers), "incomplete oracle batch")
    return header.removeprefix("#package "), inputs, {k: unhex(v[2:]) for k, v in answers}


def capture_pair(out):
    sources = checker["source_files"]()
    capture(out, sources, True)
    changed = rename(sources, (out / "project.nsem").read_bytes(), "minutes", "totalMinutes")
    capture(out / "edited", changed, False)
    restored = rename(changed, (out / "edited/project.nsem").read_bytes(), "totalMinutes", "minutes")
    require(restored == sources, "inverse changed original bytes")


def expect_failure(operation, reason):
    try:
        operation()
    except ValueError as e:
        require(reason in str(e), f"wrong refusal, expected {reason}: {e}")
        return
    raise AssertionError("accepted " + reason)


def verify_capture(out, sources, installed, live):
    material = read_capture(out, sources)
    data, graph, build, tree = material
    index = frontend["attach"](out, material, installed) if live else frontend["link"](*material, installed)
    contracts = [site for site in index["sites"] if site["state"] == "contract"]
    require(len(contracts) == 3, "unexpected contract count")
    require(sum("SqlMapper.QueryAsync" in s["declaration"] and s["state"] == "unknown"
                for s in index["sites"]) == 2, "a different generic row type matched")
    results = {}
    for name, batch in fixtures().items():
        decl, inputs, observed = observations(out, name, batch, data, build)
        site, = [c for c in contracts if c["declaration"] == decl]
        pkg, = [p for p in installed if p.key == site["key"]]
        env = dict(source=graph["sha256"], build=identity(build), adapter=digest(Path(__file__).read_bytes()),
                   frontend=digest((CS / "scripts/package_bindings.py").read_bytes()),
                   machine=digest((project["BIN"] / "noema-packages.exe").read_bytes()))
        bounds = (100, 599) if name == "Results.StatusCode" else None
        evidence = semantic["compare"](pkg, site, env, inputs, observed, interval=bounds)
        for k, x in inputs.items():
            require(evidence.query(pkg, site, env, x, observed[k]) ==
                    ("bounded" if bounds else "differential"), "missing evidence")
            require(evidence.query(pkg, site, env, x, observed[k] + " ") == "contract", "wrong output certified")
            require(evidence.query(pkg, site, {**env, "build": "changed"}, x, observed[k]) == "unknown",
                    "stale build certified")
        results[name] = (pkg, site, env, inputs, observed, evidence)
        print("Compared", site["entry"], len(inputs), "observations", evidence.key[:16], flush=True)
    if live:
        for c in contracts:
            text = project["run"](project["QUERY"], "--db", out / "store.db",
                                  "effects", c["construct"])
            require(c["key"] in text and all(effect in text for effect in c["effects"]) and
                    all(a in text for a in c["assumptions"]), "query lost contract or assumptions")
        report = dict(index=index, sourceGraph=graph, proposals=frontend["proposals"](index),
                      evidence={name: dict(level=e.level, interval=e.interval, key=e.key, environment=env, context=e.context,
                                           observations=e.observations, site=site, package=pkg.key)
                                for name, (pkg, site, env, _, _, e) in results.items()})
        (out / "semantics.json").write_bytes(canonical(report).encode())
    return material, index, results


def challenge(material, index, results, installed, folder):
    data, graph, build, tree = material
    duplicate = frontend["link"](*material, installed + installed)
    require(sum(s.get("reason") == "ambiguous packages" for s in duplicate["sites"]) == 3, "ambiguous package")
    expect_failure(lambda: frontend["link"](data + b"\n", graph, build, tree, installed), "stale source")
    expect_failure(lambda: frontend["link"](data, dict(graph, roots=[]), build, tree, installed),
                   "stale dependency graph")
    expect_failure(lambda: frontend["link"](data, graph, build, tree[:-1], installed), "stale toolchain")
    bad = {**build, "binaries": {**build["binaries"], "out/exporter/Dapper.dll": "0"*64}}
    require(not any(s.get("entry") == "dapper.materialize" for s in
                    frontend["link"](data, graph, bad, tree, installed)["sites"]), "stale runtime accepted")
    require(semantic["resolve"](dict(source="dependency.csproj"), installed)["state"] == "source",
            "package shadowed source")
    require(frontend["proposals"](index), "unresolved sites disappeared")
    for pkg, site, _, _, _, _ in results.values():
        require(site in frontend["explain"](index, site["owner"]), "lost obligation")
    pkg, site, env, inputs, observed, e = results["Results.StatusCode"]
    lock = pkg.db.with_suffix(".json")
    require(semantic["reopen"](lock, site["key"]).run({"ok": 200}) == {"ok": "200"}, "lost installed package")
    expect_failure(lambda: semantic["reopen"](lock, "0" * 64), "changed package lock")
    require(e.query(pkg, site, env, 600, "600") == "contract", "untested input promoted")
    expect_failure(lambda: semantic["compare"](pkg, site, env, inputs, observed, interval=(100, 600)),
                   "not exhaustive")
    expect_failure(lambda: pkg.run({"out": 600}), "outside the HTTP profile")
    expect_failure(lambda: pkg.run({"out": "200"}), "invalid argument")
    expect_failure(lambda: semantic["compare"](pkg, site, env, inputs, {}), "missing or extra")
    # Learn from one observation. Both hypotheses fit it. Only running the
    # held-out examples through the actual machine distinguishes them.
    training = "ok"
    holdout = {k: v for k, v in inputs.items() if k != training}
    reference = {k: observed[k] for k in holdout}
    candidates = list(semantic["propose_integer_models"]("probe", "status", (100, 599),
                      [(inputs[training], observed[training])]))
    require(len(candidates) == 2, "missing competing hypotheses")
    survivors, witnesses = [], []
    for i, src in enumerate(candidates):
        path = folder / f"proposal-{i}"
        path.mkdir()
        manifest = dict(pkg.manifest, namespace="probe", entry="probe.status")
        (path / "package.json").write_bytes(canonical(manifest).encode())
        (path / "model.noema").write_bytes(src.encode())
        candidate = semantic["install"](path, folder / "staging")
        linked = frontend["link"](*material, [candidate])
        use, = [c for c in linked["sites"] if c["state"] == "contract"]
        try:
            semantic["compare"](candidate, use, env, holdout, reference)
            survivors.append(src)
        except semantic["Disagreement"] as failure:
            witnesses.append(failure.witness)
    require(len(witnesses) == len(survivors) == 1, "failed to discriminate native candidates")
    print("Rejected native candidate", canonical(witnesses[0]), "retained one on", len(holdout), "held-out examples")
    (folder / "counterexamples.json").write_bytes(canonical(witnesses).encode())
    (folder / "proposal.noema").write_bytes(survivors[0].encode())
    (path / "package.json").write_bytes(canonical(dict(manifest, evidence="proven")).encode())
    expect_failure(lambda: semantic["install"](path, folder / "forged"), "evidence override")


def verify(out, live):
    runpy.run_path(str(CS / "scripts/package_sources.py"))["self_test"]()
    sources = checker["source_files"]()
    with tempfile.TemporaryDirectory() as tmp:
        store = out / "installed" if live else Path(tmp)
        installed = [semantic["install"](m.parent, store) for m in sorted((ROOT / "packages").glob("*/package.json"))]
        material, index, baseline = verify_capture(out, sources, installed, live)
        changed = rename(sources, material[0], "minutes", "totalMinutes")
        edited_material, _, edited = verify_capture(out / "edited", changed, installed, live)
        require(rename(changed, edited_material[0], "totalMinutes", "minutes") == sources, "changed inverse bytes")
        frontend["verify_attribute_edit"](material[0], edited_material[0], PROPERTY, ATTRIBUTE, "minutes", "totalMinutes", sources)
        # A stale local reference can still name the right variable while
        # pointing to its pre-edit byte position. The inverse must reject it.
        stale = project["records"](edited_material[0])
        for original, fresh in zip(project["records"](material[0]), stale):
            if (original[:2] == ["row", "resolves"] and unhex(original[6]).startswith("local:")
                    and original[6] != fresh[6]):
                fresh[6] = original[6]
                break
        else:
            raise AssertionError("no local reference shifted by the edit")
        corrupted = "".join("\t".join(r) + "\n" for r in stale).encode()
        expect_failure(lambda: frontend["verify_attribute_edit"](
            material[0], corrupted, PROPERTY, ATTRIBUTE, "minutes", "totalMinutes", sources),
            "unexpected compiler delta in row")
        expect_failure(lambda: rename(changed, material[0], "minutes", "x"), "stale source")
        for name, (pkg, site, env, args, answers, evidence) in baseline.items():
            new_pkg, new_site, new_env, new_args, new_answers, new_e = edited[name]
            require(new_pkg.key == pkg.key and new_e.key != evidence.key and
                    evidence.query(new_pkg, new_site, new_env, new_args[next(iter(args))],
                                   new_answers[next(iter(args))]) == "unknown", "stale evidence after edit")
            for k, old in answers.items():
                expected = old.replace('"minutes":', '"totalMinutes":') if name == "JsonConvert.SerializeObject" else old
                require(expected == new_answers[k], "unpredicted edit effect " + k)
        require(baseline["JsonConvert.SerializeObject"][4]["base"] != edited["JsonConvert.SerializeObject"][4]["base"],
                "vacuous alias edit")
        challenge(material, index, baseline, installed, store)
        if live:
            for path, results in ((out, baseline), (out / "edited", edited)):
                frontend["record_observations"](path, [(v[1], v[5]) for v in results.values()])
        count = sum(len(r[3]) for checks in [baseline, edited] for r in checks.values())
        print("Checked reversible property edit and", count, "library observations", "live" if live else "from recordings")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--replay", action="store_true", help="check recorded captures without issuing live evidence")
    args = parser.parse_args()
    if not args.replay:
        capture_pair(args.out.resolve())
    verify(args.out.resolve(), not args.replay)
