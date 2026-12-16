#!/usr/bin/env python3
"""Run the C# export (WG-6542) through the Noema RPC, as two tool runs (see export-quarry.sh):

  1. tool.dotnet-quarry-build: `msbuild -restore -t:Build` of the exporter; the files the export loads come back as
     output blobs (their paths are listed in out/csharp/published.txt);
  2. tool.dotnet-quarry-export: the staged dotnet.exe runs the built NoemaCsExport.dll on the corpus, the blobs of
     step 1 are its inputs; the export comes back as an output blob and is copied to OUT.nsem.

    python -I plugins/csharp/scripts/run-export.py OUT.nsem

run_project(source_replacements, suites) builds an isolated snapshot and returns its export and oracle answers.
NOEMA_CS_TOOLS_DIR may point to a shared read-only export-quarry.sh manifest directory. No build products or
answers are taken from that directory.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TREES = ["plugins/csharp/exporter/NoemaCsExport", "plugins/csharp/fixture", "corpus/dotnet"]
CASES = ["plugins/csharp/agreement/" + n for n in ("ClrType.cases.tsv", "ToPascal.cases.tsv", "ReadBalanced.cases.tsv", "At.cases.tsv", "SqlColumn.ctor.cases.tsv", "SqlTable.ctor.cases.tsv", "models.cases.tsv", "regex.cases.tsv",
                                                      "TryFeeInputs.cases.tsv", "Shape.cases.tsv", "ReservedMinutes.cases.tsv", "OpenReservations.cases.tsv",
                                                      "WriteLog.cases.tsv", "AuditRunAsync.cases.tsv",
                                                      "QuarryTrace.Write.cases.tsv", "QuarryTrace.Emit.cases.tsv",
                                                      "Parse.cases.tsv", "ParseColumns.cases.tsv",
                                                      "SchemaGenerator.Initialize.cases.tsv", "SchemaGenerator.Emit.cases.tsv",
                                                      "Tools.cases.tsv", "Render.cases.tsv", "SplitTopLevel.cases.tsv", "RetiredToolRule.Apply.cases.tsv", "LaserHoursRule.Apply.cases.tsv")]
SCHEMA = "corpus/db/schema.sql"
DLL = "out/exporter/NoemaCsExport.dll"
REV = 2
CSPROJ = "plugins/csharp/exporter/NoemaCsExport/NoemaCsExport.csproj"


def snapshot(sources):
    """Resolve replacements against an inventory, never as arbitrary filesystem paths."""
    inputs = {}
    for root in TREES:
        for folder, dirs, files in os.walk(ROOT / root, onerror=walk_error):
            dirs[:] = sorted(d for d in dirs if d not in ("bin", "obj"))
            for name in sorted(files):
                path = Path(folder) / name
                if path.resolve() != path:
                    raise ValueError(f"linked project input: {path}")
                inputs[path.relative_to(ROOT).as_posix()] = path.read_bytes()
    schema = ROOT / SCHEMA
    require(schema.resolve() == schema, f"linked schema: {schema}")
    inputs[SCHEMA] = schema.read_bytes()
    for name, data in sources.items():
        path = f"corpus/dotnet/{name}"
        if not isinstance(name, str) or path not in inputs or not name.endswith(".cs"):
            raise ValueError(f"expected an existing corpus/dotnet .cs path: {name!r}")
        if not isinstance(data, bytes):
            raise TypeError(f"expected bytes for {name}")
        data.decode("utf-8")
        inputs[path] = data
    return inputs


def walk_error(error):
    raise error


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


class Runner:
    """One private blob store per project. The staged SDK is shared, read-only and keyed by its manifest."""

    def __init__(self, work):
        self.work = Path(work).resolve()
        self.exe = Path(os.environ.get("NOEMA", ROOT / ".lake/build/bin/noema.exe")).resolve()
        directory = Path(os.environ.get("NOEMA_CS_TOOLS_DIR", ROOT / "out/csharp"))
        self.published = ["out/exporter/" + name for name in (directory / "published.txt").read_text().split()]
        require(DLL in self.published and "out/exporter/buildroot.txt" in self.published and
                len(self.published) == len(set(self.published)), "invalid published.txt")
        config = json.loads((directory / "tools.jsonl").read_bytes())
        self.tools = dict(op["put"] for op in config["params"]["ops"])
        tree = json.loads((directory / "dotnet-tree.json").read_bytes())
        self.tool_files = tree["files"]
        entries = {p: h for p, _, h in tree["files"]}
        require(tree["exe"] == "dotnet.exe" and tree["execWork"] and
                "feed/microsoft.codeanalysis.csharp.4.11.0.nupkg" in entries, "expected staged Roslyn 4.11.0")
        self.binary = entries["dotnet.exe"]
        canonical = "".join(f"{p}\t{n}\t{h}\n" for p, n, h in tree["files"])
        self.key = sha256(canonical.encode()).hexdigest()
        for item in self.tools.values():
            tool = item["tool"]
            require(tool["tier"] == "appContainer" and tool["tree"] == tree and tool["sha256"] == self.binary
                    and not tool["readRoots"], "inconsistent toolchain or sandbox declaration")

    def run(self, tool, values, inputs, expected):
        # Commit just this tool in the ephemeral RPC store. Both the operator and
        # the request grant only its exact identity.
        grant = [{"kind": "host.tool.run", "scope": {"path": tool}}]
        commit = {"jsonrpc": "2.0", "id": 1, "method": "txn.commit", "params": {
            "message": "C# project tool", "ops": [{"put": [tool, self.tools[tool]]}]}}
        request = {"jsonrpc": "2.0", "id": 2, "method": "tool.run", "params": {
            "tool": tool, "rev": REV, "values": values, "inputs": inputs, "grants": grant}}
        payload = "".join(json.dumps(r, separators=(",", ":")) + "\n" for r in (commit, request))
        p = subprocess.run([self.exe, "--permit", json.dumps(grant), "rpc"], cwd=self.work,
                           input=payload.encode(), capture_output=True, timeout=530)
        lines = p.stdout.splitlines()
        require(p.returncode == 0 and len(lines) == 2,
                f"{tool}: RPC exit {p.returncode}, stdout {p.stdout[-1500:]!r}, stderr {p.stderr[-3000:]!r}")
        replies = [json.loads(line) for line in lines]
        for i, reply in enumerate(replies, 1):
            require(reply.get("id") == i and "result" in reply and "error" not in reply,
                    f"{tool}: invalid RPC reply {i}: {str(reply)[:2000]}")
        require(replies[0]["result"]["revision"]["rev"] == REV, f"{tool}: unexpected tool revision")
        result = replies[1]["result"]
        if (result.get("outcome") != "ran" or result.get("exitCode") != 0 or result.get("missingOutputs") != []
                or result.get("limits") != {"timedOut": False, "memory": False, "cpu": False}
                or result.get("stderr")):
            log = ""
            for item in result.get("outputs", []):
                if item["path"] == "out/build.log":
                    log = self.read(item)[-5000:].decode(errors="replace")
            raise RuntimeError(f"{tool}: {result.get('outcome')} {result.get('code', '')} {result.get('message', '')}, "
                               f"exit {result.get('exitCode')}, limits {result.get('limits')}, "
                               f"missing {result.get('missingOutputs')}\n{result.get('stderr', '')[-5000:]}\n"
                               f"{result.get('stdout', '')[-3000:]}\n{log}")
        require(result["tool"] == tool and result["tier"] == "appContainer" and result["toolchain"] == self.key
                and result["binary"]["sha256"] == self.binary, f"{tool}: different runtime or sandbox")
        outputs = {o["path"]: o for o in result["outputs"]}
        require(len(outputs) == len(result["outputs"]) and set(outputs) == set(expected),
                f"{tool}: unexpected outputs {sorted(outputs)}")
        return outputs

    def read(self, item):
        path = Path(item["blob"])
        digest = item["sha256"]
        require(re.fullmatch("[0-9a-f]{64}", digest) and path.is_absolute() and
                path.resolve() == self.work / "out/tools/blobs" / digest, f"unexpected blob path {path}")
        data = path.read_bytes()
        require(len(data) == item["size"] and sha256(data).hexdigest() == digest, f"invalid blob {path}")
        return data

    def build(self, files):
        # Noema rehashes every referenced binary blob on input to subsequent tools.
        inputs = {name: {"hex": data.hex()} for name, data in files.items()}
        outputs = ["out/build.log", *self.published]
        result = self.run("tool.dotnet-quarry-build", [CSPROJ, *outputs], inputs, outputs)
        self.assemblies = {name: {"blob": result[name]["sha256"]} for name in self.published}
        self.schema = inputs[SCHEMA]
        self.buildroot = self.read(result["out/exporter/buildroot.txt"]).decode("utf-8-sig").rstrip("\r\n")

    def export(self, files, fixture=False):
        prefix = ("plugins/csharp/fixture" if fixture else "corpus/dotnet") + "/"
        sources = {p: b for p, b in files.items() if p.startswith(prefix)}
        inputs = {p: {"hex": b.hex()} for p, b in sources.items()}
        inputs.update(self.assemblies)
        if not fixture:
            inputs[SCHEMA] = self.schema
        tool = "tool.dotnet-fixture-export" if fixture else "tool.dotnet-quarry-export"
        output = "out/fixture.nsem" if fixture else "out/export.nsem"
        blob = self.run(tool, [DLL, output], inputs, [output])[output]
        data = self.read(blob)
        lines = data.decode("utf-8").splitlines()
        require(self.buildroot and lines[:2] == ["nsem\t1", "build\t" + self.buildroot.encode().hex()],
                f"{tool}: wrong export version or build root")
        expected = {p[len(prefix):]: (len(b), sha256(b).hexdigest()) for p, b in sources.items() if p.endswith(".cs")}
        for line in lines:
            fields = line.split("\t")
            if fields[0] == "file" and fields[4] == "src":
                name = bytes.fromhex(fields[1]).decode()
                require(expected.pop(name, None) == (int(fields[2]), fields[3]), f"{tool}: source mismatch {name}")
        require(not expected, f"{tool}: missing source files {sorted(expected)}")
        if not fixture:
            self.startup = {"blob": blob["sha256"]}
        return data

    def agree(self, name, cases, fixture=False):
        path = "plugins/csharp/agreement/" + ("fixture/" if fixture else "") + name + ".cases.tsv"
        output = f"out/{name}.outputs.tsv"
        inputs = {**self.assemblies, path: {"hex": cases.hex()}, SCHEMA: self.schema,
                  "out/exporter/export.nsem": self.startup}
        result = self.run("tool.dotnet-quarry-agree", [DLL, path, output], inputs, [output])
        data = self.read(result[output])
        rows = [line.split("\t") for line in data.decode("utf-8").splitlines()]
        require(all(len(r) == 2 and r[1] for r in rows) and [r[0] for r in rows] == case_ids(cases),
                f"{name}: missing, malformed or misordered oracle answers")
        return data


def case_ids(cases):
    lines = cases.decode("utf-8-sig").splitlines()
    ids = [line.split("\t", 1)[0] for line in lines if line and not line.startswith("#")]
    # The database oracle includes the id in its private scratch filename.
    require(ids and len(ids) == len(set(ids)) and all(re.fullmatch(r"[A-Za-z0-9_.-]+", i) for i in ids),
            "expected unique filename-safe case IDs")
    return ids


def run_project(sources: dict[str, bytes], cases: dict[str, bytes], *, on_export=None) -> tuple[bytes, dict[str, bytes]]:
    """Build the complete corpus/dotnet source inventory and run the named TSV suites."""
    files = snapshot(sources)
    require({p.removeprefix("corpus/dotnet/"): b for p, b in files.items()
             if p.startswith("corpus/dotnet/") and p.lower().endswith(".cs")} == sources,
            "staged project contains sources outside the stored inventory")
    cases = dict(cases)
    for name, batch in cases.items():
        if (not re.fullmatch(r"[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*", name) or name.endswith(".cases.tsv")
                or re.match(r"(?i)(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)", name)):
            raise ValueError(f"expected a bare suite name: {name!r}")
        if not isinstance(batch, bytes):
            raise TypeError(f"expected TSV bytes for {name}")
        case_ids(batch)
    with tempfile.TemporaryDirectory(prefix="ncs-") as work:
        runner = Runner(work)
        runner.build(files)
        export = runner.export(files)
        if on_export is not None:
            on_export(files, export, runner)
        return export, {name: runner.agree(name, batch) for name, batch in cases.items()}


def main():
    out = Path(sys.argv[1])
    files = snapshot({})
    runner = Runner(ROOT)
    runner.build(files)
    fixture = ROOT / "plugins/csharp/agreement/fixture"
    for is_fixture in (False, True):
        data = runner.export(files, is_fixture)
        dest = out.with_name(out.stem + "-fixture.nsem") if is_fixture else out
        dest.write_bytes(data)
        print("wrote", dest, sha256(data).hexdigest(), len(data))
    for case in [*(ROOT / n for n in CASES), *sorted(fixture.glob("*.cases.tsv"))]:
        name = case.name.removesuffix(".cases.tsv")
        dest = ROOT / "out/csharp" / ("fixture" if case.parent == fixture else "") / (name + ".outputs.tsv")
        data = runner.agree(name, case.read_bytes(), case.parent == fixture)
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        print("wrote", dest, sha256(data).hexdigest(), len(data))


if __name__ == "__main__":
    main()
