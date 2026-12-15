"""Lossless C# syntax commits for an in-memory Quarry tree (WG-7077)."""
import hashlib
import os
from pathlib import Path, PureWindowsPath
import re
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[3]
DLLS = ("libInit_shared.dll", "libleanshared.dll", "libleanshared_1.dll", "libleanshared_2.dll")


def _syntax() -> Path:
    return Path(os.environ.get("NOEMA_SYNTAX", ROOT / ".lake/build/bin/noema-syntax.exe"))


def _lean_bin() -> Path:
    if os.environ.get("LEAN_SYSROOT"):
        return Path(os.environ["LEAN_SYSROOT"]) / "bin"
    toolchain = (ROOT / "lean-toolchain").read_text(encoding="utf-8").strip()
    elan = Path(os.environ.get("ELAN_HOME", Path.home() / ".elan"))
    return elan / "toolchains" / toolchain.replace("/", "--").replace(":", "---") / "bin"


def _sandbox(exe: Path, args, *, read=None, write=None, lean=False) -> str:
    """Match plugins/syntax/scripts/sandboxed.sh, including checking the child exit."""
    launcher = Path(os.environ.get("NOEMA_SANDBOX", _syntax().with_name("noema-sandbox-demo.exe")))
    cmd = [launcher.resolve(strict=True), exe.resolve(strict=True)]
    lean_bin = _lean_bin().resolve(strict=True)
    if lean:
        for dll in DLLS:
            cmd.extend(["--stage", (lean_bin / dll).resolve(strict=True)])
    if read:
        cmd.extend(["--grant-r", read])
    if write:
        cmd.extend(["--grant-w", write])
    cmd.extend(["--mem", "8000000000", "--cpu", "1800000", "--wall", "600000", "--", *args])
    env = dict(os.environ, PATH=str(lean_bin) + os.pathsep + os.environ.get("PATH", ""))
    result = subprocess.run(cmd, capture_output=True, env=env)
    lines = result.stdout.decode("utf-8").splitlines()
    exit_line = lines.pop() if lines else ""
    if result.returncode or result.stderr or not re.fullmatch(
            r"EXIT 0 timedOut=false mem=false cpu=false userMs=[\d?]+ kernelMs=[\d?]+ "
            r"peakMemBytes=[\d?]+ wallMs=[\d?]+", exit_line):
        detail = (result.stderr + result.stdout).decode("utf-8", errors="replace")
        raise RuntimeError(f"{exe.name} {args[0]} failed ({result.returncode})\n{detail[-4000:]}")
    return "\n".join(lines)


def _stage(sources: dict[str, bytes], temp: Path) -> str:
    """Make a git index listing and name this snapshot by its own contents."""
    base = temp / "base"
    snapshot = hashlib.sha256(b"quarry-csharp-v1\0")
    paths = sorted(sources)
    if not paths or len(paths) != len({p.casefold() for p in paths}):
        raise ValueError("empty or case-colliding C# source inventory")
    with (temp / "lsfiles.bin").open("xb") as index:
        for name in paths:
            if not name.endswith(".cs") or re.search(r'[\x00-\x1f\\:*?"<>|]', name) or any(
                not part or part.endswith((" ", ".")) or PureWindowsPath(part).is_reserved()
                for part in name.split("/")
            ):
                raise ValueError(f"invalid C# source path {name!r}")
            data = sources[name]
            path = base / name
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as f:
                f.write(data)
            blob = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
            row = f"100644 {blob} 0\t{name}\0".encode("utf-8")
            index.write(row)
            snapshot.update(row)
            snapshot.update(hashlib.sha256(data).digest())
    (temp / "files.txt").write_bytes("".join(p + "\n" for p in paths).encode("utf-8"))
    return "sha256-" + snapshot.hexdigest()


def store(sources: dict[str, bytes], dest: Path) -> dict[str, bytes]:
    """Commit relative .cs paths to a fresh dest/store.db and return the writer's output."""
    dest.mkdir(parents=True, exist_ok=False)
    dest = dest.resolve(strict=True)
    nsyn = Path(os.environ.get("NSYN", ROOT / "plugins/syntax/exporter/target/release/nsyn-export.exe"))
    syntax = _syntax()
    printed = dest / "printed"
    with TemporaryDirectory(dir=dest.parent, prefix="cs-input-") as directory:
        temp = Path(directory)
        revision = _stage(sources, temp)
        export = temp / "export"
        kinds = export / "kinds"
        kinds.mkdir(parents=True)
        bundle, refusals = export / "sources.nsyb", export / "refusals.tsv"
        table = _sandbox(nsyn, ["kinds", "--grammar", "csharp"], write=kinds)
        rows = [s for s in table.splitlines() if re.match(r"^\d+\t", s)]
        if not rows or any(int(s.split("\t", 1)[0]) != i for i, s in enumerate(rows)):
            raise ValueError("missing or non-contiguous C# grammar table")
        (kinds / "csharp.tsv").write_bytes(("\n".join(rows) + "\n").encode())
        _sandbox(nsyn, ["bundle", "--base", temp / "base", "--list", temp / "files.txt",
                        "--out", bundle, "--refusals", refusals], read=temp, write=export)
        if refusals.stat().st_size:
            raise ValueError("C# syntax refused\n" + refusals.read_text(encoding="utf-8"))
        common = ["--db", dest / "store.db", "--repo", "quarry-csharp", "--commit", revision,
                  "--base", temp / "base"]
        _sandbox(syntax, ["commit", *common, "--files", temp / "lsfiles.bin", "--bundle", bundle,
                          "--refusals", refusals, "--kinds", kinds, "--message", "Store Quarry C# syntax"],
                 read=temp, write=dest, lean=True)
        report = _sandbox(syntax, ["print", *common, "--out", printed], read=temp, write=dest, lean=True)

    return _checked_print(sources, dest, printed, revision, report)


def reopen(sources: dict[str, bytes], dest: Path) -> dict[str, bytes]:
    """Read the committed tree again, using the expected files only for comparison."""
    dest = dest.resolve(strict=True)
    with TemporaryDirectory(dir=dest.parent, prefix="cs-read-") as directory:
        temp = Path(directory)
        revision = _stage(sources, temp)
        printed = temp / "printed"
        report = _sandbox(_syntax(), ["print", "--db", dest / "store.db", "--repo", "quarry-csharp",
                           "--commit", revision, "--base", temp / "base", "--out", printed],
                          read=dest, write=temp, lean=True)
        return _checked_print(sources, dest, printed, revision, report)


def _checked_print(sources, dest, printed, revision, report):
    count, size = len(sources), sum(map(len, sources.values()))
    expected = (f"print: census of quarry-csharp at {revision}: {count} files, "
                f"{count} identical to the originals ({size} bytes; {count} from syntax trees, "
                "0 from exact bytes), mismatches 0")
    if report.strip() != expected or not (dest / "store.db").stat().st_size:
        raise ValueError("incomplete C# syntax coverage\n" + report)
    result = {p.relative_to(printed).as_posix(): p.read_bytes()
              for p in printed.rglob("*") if p.is_file()}
    if result != sources:
        raise ValueError("C# writer output paths or bytes differ")
    return result
