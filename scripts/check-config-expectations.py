"""Check revision-bound decoder expectations using the ordinary ingest and checkout commands."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    exe = Path.cwd() / ".lake/build/bin" / ("noema-dist.exe" if os.name == "nt" else "noema-dist")
    subtree = "plugins/data/oracle/expected"
    sample = "corpus/dotnet/global.json"
    fixture = subtree + "/json/dotnet_global.json.txt"
    with tempfile.TemporaryDirectory() as temp:
        tree = Path(temp) / "repository"
        for name in (sample, fixture):
            path = tree / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(subprocess.check_output(["git", "show", "HEAD:" + name]))
        original = (tree / fixture).read_bytes()
        git = ["git", "-c", "core.autocrlf=false", "-c", "user.name=Fixture",
               "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false"]
        subprocess.run([*git, "init", "-q"], cwd=tree, check=True)
        base = [exe, "--db", Path(temp) / "config.db"]
        ingest = [*base, "ingest", tree, "--path", subtree]

        def check(ok):
            subprocess.run([*git, "add", "."], cwd=tree, check=True)
            subprocess.run([*git, "commit", "-qm", "Config input and expectation"], cwd=tree, check=True)
            subprocess.run(ingest, check=True, stdout=subprocess.PIPE)
            p = subprocess.run([*ingest, "--verify", "--depth", "meaning"], capture_output=True)
            if p.returncode != (0 if ok else 1):
                raise ValueError((p.stdout, p.stderr))
            report = json.loads(p.stdout)
            if report["ok"] != ok or report["levels"]["meaning"] != int(ok):
                raise ValueError(report)
            return report["commit"]

        rev = check(True)
        dest = Path(temp) / "written"
        subprocess.run([*base, "checkout", rev, dest, "--writers-only"], check=True, stdout=subprocess.PIPE)
        if (dest / "json/dotnet_global.json.txt").read_bytes() != original:
            raise ValueError("writer changed the expectation")
        # Change the input without touching the previously verified expectation.
        (tree / sample).write_bytes(b'{"changed":true}')
        check(False)
        (tree / fixture).write_bytes(b"|o\n/k6368616e676564|t\n")
        check(True)
        (tree / fixture).write_bytes(b"|o\n/k6368616e676564|f\n")
        check(False)
        # A deliberate negative counts when the named decoder reproduces its diagnostic.
        (tree / sample).write_bytes(b"{}{}")
        (tree / fixture).write_bytes(b"REFUSED json: not a JSON document (or a duplicate key, lone surrogate or bad escape)\n")
        check(True)
        print("Typed config writer, changed input, changed expectation and expected rejection passed.")


if __name__ == "__main__":
    main()
