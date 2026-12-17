"""Open build, linker and foreign-boundary obligations from a pinned tree (WG-7156).

Only the installed LLVM observers run. Files from Git are data. The caller supplies
the trusted linked executable, not a path chosen by the ingested repository.
Lake traces identify candidate owners, not proof that the object came from those
bytes. Neither a lexical hit nor a symbol-table match discharges an obligation.
"""
from __future__ import annotations

import ast
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import posixpath
import re
import subprocess

BUILD = "buildDependency"
FOREIGN = "foreignSymbol"
EFFECT = "effect"
NATIVE = {".c", ".cc", ".cpp", ".cxx", ".m", ".mm", ".s", ".asm", ".rs"}
MANIFEST = {"lakefile.lean", "lakefile.toml", "lean-toolchain", "lake-manifest.json",
            "package.json", "package-lock.json", "Cargo.toml", "Cargo.lock", "rust-toolchain.toml",
            "Makefile", "CMakeLists.txt", "pyproject.toml", "build.rs"}
SCRIPTS = {".sh", ".ps1", ".bat", ".cmd", ".py", ".csproj", ".targets"}
OBSERVERS = ([Path(r"C:\Program Files\LLVM\bin")] if os.name == "nt"
             else [Path("/usr/bin"), Path("/usr/local/bin"), Path("/opt/homebrew/opt/llvm/bin")])


def _sha(data):
    return hashlib.sha256(data).hexdigest()


def _digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def _llvm(name):
    for directory in OBSERVERS:
        tool = directory / (name + (".exe" if os.name == "nt" else ""))
        if tool.is_file():
            return tool.resolve()
    return None


def _observe(tool, path, *options):
    if not tool:
        raise ValueError("missing LLVM observer")
    # No shell, compiler, package manager, PATH search, or arguments taken from Git.
    result = subprocess.run([tool, *options, path.resolve(strict=True)], cwd=tool.parent,
                            capture_output=True, timeout=90, check=False)
    if result.returncode or result.stderr.strip() or not result.stdout.strip():
        raise ValueError("LLVM could not enumerate the object without diagnostics")
    return result.stdout


def _symbols(raw):
    """llvm-nm --format=posix; retain data symbols, weak references and multiplicity."""
    for line in raw.splitlines():
        name, code, *_ = line.decode("utf-8", "strict").split()
        if len(code) != 1 or code == "?":
            raise ValueError("unrecognized symbol")
        yield name, code


def _imports(raw):
    """The COFF loader table is independent of the static link symbol table."""
    dll = None
    for line in raw.decode("utf-8", "strict").splitlines():
        line = line.strip()
        if line.startswith("Name: "):
            dll = line[6:]
        elif line.startswith("Symbol: "):
            if not dll:
                raise ValueError("import outside a library")
            yield dll, line[8:].rsplit(" (", 1)[0]
        elif line == "}":
            dll = None


class _Inventory:
    def __init__(self, files):
        if not files:
            raise ValueError("cannot bind a native inventory to an empty tree")
        self.files = files
        self.rows = {}
        self.suffixes = defaultdict(set)
        for owner in sorted(files):
            parts = owner.split("/")
            for i in range(len(parts)):
                self.suffixes["/".join(parts[i:])].add(owner)
        self.build = min(files, key=lambda p: (PurePosixPath(p).name not in {"lakefile.lean", "lakefile.toml"},
                                                PurePosixPath(p).name not in MANIFEST, p.count("/"), p))
        self.externs = defaultdict(list)
        self.bindings = defaultdict(set)
        self.impl = defaultdict(set)
        self.refs = []
        self.objects = set()
        self.image = set()

    def add(self, owner, kind, statement, reason, deps=()):
        key = owner, kind, statement
        if key in self.rows:
            raise RuntimeError(f"duplicate inventory item {key!r}")
        if owner not in self.files or any(p not in self.files for p in deps):
            raise ValueError("unowned dependency")
        self.rows[key] = dict(owner=owner, kind=kind, statement=statement,
                              deps=sorted(set(deps) - {owner}), reason=reason)

    def resolve(self, name, owner=None):
        name = name.replace("\\", "/")
        if owner:
            local = posixpath.normpath(posixpath.join(posixpath.dirname(owner), name))
            if local in self.files:
                return [local]
        # A non-unique suffix is not a resolution. Retain every possible edge.
        return sorted(self.suffixes.get(name, ()))

    def dependency(self, owner, label, deps):
        reason = {0: "external or missing build input", 1: "build correspondence unchecked"}
        self.add(owner, BUILD, label, reason.get(len(deps), "ambiguous input ownership"), deps)


# Recognise candidate inputs without loading macros, evaluated syntax or build code.
_LEAN = re.compile(r'/-|--[^\n]*|"(?:\\.|[^"\\])*"|@\[|\]|[\w\'.]+')
_EFFECT = re.compile(r"(?:IO|BaseIO|EIO|EST|ST)(?:\..+)?|(?:.*\.)?(?:perform|callForeign|unsafe)")


def _lean(inv, owner, text):
    end = 0
    attr = False
    extern = False
    while token := _LEAN.search(text, end):
        end = token.end()
        value = token.group()
        if value == "/-":
            depth = 1
            end = token.end()
            for delimiter in re.compile(r"/-|-/").finditer(text, end):
                depth += 1 if delimiter.group() == "/-" else -1
                end = delimiter.end()
                if not depth:
                    break
            if depth:
                inv.add(owner, BUILD, f"unterminated comment at {token.start()}", "incomplete lexical inventory")
                break
            continue
        if value.startswith("--"):
            continue
        if value == "@[":
            attr = True
        elif value == "]":
            if extern:
                inv.add(owner, FOREIGN, f"Lean extern attribute {token.start()}", "foreign name unavailable")
            attr = extern = False
        elif attr and value == "extern":
            extern = True
        elif extern and value.startswith('"'):
            inv.externs[owner].append((token.start(), value[1:-1]))
            extern = False
        elif value == "import":
            stop = text.find("\n", end)
            line = text[end:stop if stop >= 0 else len(text)]
            for i, name in enumerate(re.findall(r"[\w'.]+", line.split("--")[0].split("/-")[0])):
                if name not in {"all", "meta"}:
                    inv.dependency(owner, f"Lean import {token.start()}.{i} {name}",
                                   inv.resolve(name.replace(".", "/") + ".lean"))
        elif _EFFECT.fullmatch(value):
            inv.add(owner, EFFECT, f"Lean occurrence {token.start()} {value}",
                    "effect reachability, authority and behavior unchecked")
    inv.add(owner, BUILD, "Lean import and effect inventory", "macro expansion and transitive effects unchecked")


def _sources(inv):
    for owner, raw in sorted(inv.files.items()):
        p = PurePosixPath(owner)
        ext = p.suffix.lower()
        if ext not in NATIVE | SCRIPTS | {".lean", ".h", ".hpp", ".inc"} and p.name not in MANIFEST:
            continue
        text = raw.decode("utf-8", "replace")
        if ext == ".lean":
            _lean(inv, owner, text)
        if ext in NATIVE or ext in {".h", ".hpp", ".inc"}:
            for i, m in enumerate(re.finditer(r'(?m)^\s*#\s*include\s*([<"])([^>"\n]+)[>"]', text)):
                name = m[2]
                inv.dependency(owner, f"include {i} {name}", inv.resolve(name, owner if m[1] == '"' else None))
            inv.add(owner, EFFECT, "native operations", "preprocessing, memory and host effects unchecked")
        if ext == ".py":
            try:
                tree = ast.parse(raw.decode("utf-8-sig"))
            except (SyntaxError, ValueError, RecursionError, UnicodeError):
                inv.add(owner, BUILD, "Python import inventory", "source could not be parsed by this observer")
            else:
                for node in ast.walk(tree):
                    if isinstance(node, (ast.Import, ast.ImportFrom)):
                        names = [node.module or ""] if isinstance(node, ast.ImportFrom) else [a.name for a in node.names]
                        for i, name in enumerate(names):
                            base = name.replace(".", "/")
                            deps = inv.resolve(base + ".py", owner) + inv.resolve(base + "/__init__.py", owner)
                            inv.dependency(owner, f"Python import {node.lineno}.{node.col_offset}.{i} {name}", deps)
        if p.name in MANIFEST or ext in SCRIPTS:
            inv.add(owner, BUILD, "build and script inputs", "dynamic inputs, toolchain and execution unchecked")
            if ext in SCRIPTS:
                inv.add(owner, EFFECT, "script execution", "host effects and authority unchecked")
            for i, line in enumerate(text.splitlines(), 1):
                if p.name == "lakefile.lean":
                    pieces = re.findall(r'"([^"\n]+)"', line)
                    # Literal components in Lake paths are hints, never executed.
                    for j, value in enumerate(pieces):
                        targets = inv.resolve(value, owner)
                        if targets or "/" in value or PurePosixPath(value).suffix:
                            inv.dependency(owner, f"Lake input {i}.{j} {value}", targets)
                    if re.match(r"\s*(target|extern_lib|lean_lib|lean_exe|input_file|input_dir|require)\s+", line):
                        inv.add(owner, BUILD, f"Lake rule {i} {line.strip()}", "rule expansion unchecked")
                elif p.name in MANIFEST or ext in {".csproj", ".targets"}:
                    if re.search(r"=|Reference|Include|dependencies|[\"']\s*:", line):
                        inv.add(owner, BUILD, f"manifest input {i} sha256 {_sha(line.encode())}",
                                "manifest resolution and selected configuration unchecked")
                elif ext in {".sh", ".ps1", ".cmd", ".bat"} and line.strip() and not line.lstrip().startswith("#"):
                    tokens = re.findall(r"[\w.\-/]+", line)
                    targets = {x for token in tokens if "." in token for x in inv.resolve(token, owner)}
                    inv.add(owner, BUILD, f"script input {i} sha256 {_sha(line.encode())}",
                            "command expansion and external inputs unchecked", targets)


def _inside(root, name):
    """Rebase paths from historical Lake jobs, never follow arbitrary trace paths."""
    value = name.replace("\\", "/")
    if "/.lake/build/" not in value:
        raise ValueError("input outside the build tree")
    rel = value.rsplit("/.lake/build/", 1)[1]
    if not rel or any(part in {"", ".", ".."} or ":" in part for part in rel.split("/")):
        raise ValueError("invalid build member")
    candidate = (root / rel).resolve()
    if not candidate.is_relative_to(root):
        raise ValueError("build member escaped its root")
    return candidate


def _sidecar(root, path, extension):
    sidecar = Path(str(path) + extension).resolve(strict=True)
    if not sidecar.is_relative_to(root):
        raise ValueError("sidecar escaped the build root")
    return sidecar.read_bytes()


def _paths(value):
    if isinstance(value, list):
        for child in value:
            yield from _paths(child)
    elif isinstance(value, str):
        yield value.replace("\\", "/")


def _trace(root, path):
    raw = _sidecar(root, path, ".trace")
    data = json.loads(raw)
    if not isinstance(data, dict) or data.get("synthetic") is not False or not isinstance(data.get("inputs"), list):
        raise ValueError("no usable input trace")
    return _sha(raw), list(_paths(data["inputs"]))


def _member_owner(inv, root, path):
    rel = path.relative_to(root).as_posix()
    if rel.startswith("ir/") and ".c.o" in rel:
        return inv.resolve(rel[3:].split(".c.o")[0] + ".lean")
    digest, inputs = _trace(root, path)
    candidates = set()
    for name in inputs:
        if PurePosixPath(name).suffix.lower() in NATIVE:
            # The original absolute checkout may no longer exist. Use the longest matching Git suffix.
            parts = name.split("/")
            for i in range(len(parts)):
                suffix = "/".join(parts[i:])
                if suffix in inv.suffixes:
                    candidates.update(inv.resolve(suffix))
                    break
    inv.dependency(inv.build, f"native input trace {rel} sha256 {digest}", candidates)
    return sorted(candidates)


_ERRORS = (ValueError, OSError, subprocess.SubprocessError, RecursionError)
_NM = ("--extern-only", "--format=posix")


def _archive(inv, nm, path, label):
    """Verify object observations against the archive actually named to the linker."""
    try:
        raw = _observe(nm, path, *_NM, "--print-file-name")
        members = defaultdict(Counter)
        for line in raw.splitlines():
            left, sep, symbol = line.partition(b"]: ")
            if not sep or b"[" not in left:
                raise ValueError("missing archive member")
            member = left.rsplit(b"[", 1)[1].decode("utf-8")
            members[member].update(_symbols(symbol))
        inv.add(inv.build, BUILD, f"archive inventory {label} members {len(members)}",
                "member selection by the linker unchecked")
        return members
    except _ERRORS:
        inv.add(inv.build, FOREIGN, f"archive symbols {label}", "archive symbol inventory unavailable")
        return {}


def _collect(inv, nm, root, path, owners, archive):
    label = path.relative_to(root).as_posix()
    owner = owners[0] if len(owners) == 1 else inv.build
    generated = ".c.o" in path.name and label.startswith("ir/")
    if generated and owner not in inv.externs:
        return
    try:
        raw = _observe(nm, path, *_NM)
        symbols = list(_symbols(raw))
        digest = _digest(path)
    except _ERRORS:
        inv.add(owner, FOREIGN, f"object {label}", "object or symbol inventory unavailable")
        return
    inv.add(owner, BUILD, f"object {label} sha256 {digest} symbols {len(symbols)} sha256 {_sha(raw)}",
            "source-to-object equivalence unchecked", [inv.build])
    matches = archive is None or archive.get(path.name) == Counter(symbols)
    if not matches:
        inv.add(owner, FOREIGN, f"archive disagreement {label}", "object and linked archive symbols differ")
    if not generated and len(owners) == 1 and matches:
        inv.objects.add(owner)
    for index, (name, code) in enumerate(symbols):
        if matches and code in {"U", "w", "v"}:
            inv.bindings[owner].add(name)
        if generated:
            continue
        if matches and code not in {"U", "w", "v"} and len(owners) == 1:
            inv.impl[name].add(owner)
        inv.refs.append((owner, label, index, name, code))


def _build_inputs(inv, nm, exe):
    """Cross-check Lake response files against their recorded link inputs."""
    if exe.parent.name != "bin" or exe.parent.parent.name != "build" or exe.parent.parent.parent.name != ".lake":
        inv.add(inv.build, BUILD, "link job", "trusted executable has no adjacent Lake build tree")
        return
    root = exe.parent.parent
    seen = set()
    mapped = {}
    pending = [exe]
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        label = path.relative_to(root).as_posix()
        try:
            rsp = _sidecar(root, path, ".rsp")
            args = [json.loads(line) for line in rsp.splitlines() if line.strip()]
            if not args or not all(isinstance(arg, str) for arg in args):
                raise ValueError("invalid response file")
            trace, inputs = _trace(root, path)
            digest = _digest(path)
        except _ERRORS:
            inv.add(inv.build, BUILD, f"link inputs {label}", "response file, trace or artifact unavailable")
            continue
        inv.add(inv.build, BUILD, f"link {label} sha256 {digest} response {_sha(rsp)} trace {trace}",
                "link job and output correspondence unchecked")
        archive = _archive(inv, nm, path, label) if path != exe else None
        actual = [arg.replace("\\", "/") for arg in args if "/.lake/build/" in arg.replace("\\", "/")]
        recorded = [arg for arg in inputs if "/.lake/build/" in arg]
        if not actual or actual != recorded:
            inv.add(inv.build, BUILD, f"trace disagreement {label}", "link input order or multiplicity differs")
        if archive is not None and Counter(PurePosixPath(x).name for x in actual) != Counter(archive.keys()):
            inv.add(inv.build, BUILD, f"archive members {label}", "archive and response member inventories differ")
        for i, arg in enumerate(args):
            if arg.startswith(("-l", "-Wl,", "-pthread")):
                inv.add(inv.build, BUILD, f"link option {label} {i} {arg}", "external library or linker model missing")
            if "/.lake/build/" not in arg.replace("\\", "/"):
                if arg.endswith((".o", ".obj", ".a", ".lib", ".noexport", ".export")):
                    inv.add(inv.build, BUILD, f"external object {label} {i}", "input outside trusted build tree")
                continue
            try:
                member = _inside(root, arg)
                rel = member.relative_to(root).as_posix()
                if member.suffix in {".a", ".lib"}:
                    inv.add(inv.build, BUILD, f"archive {label} {i} {rel}", "archive selection unchecked")
                    pending.append(member)
                else:
                    if member not in mapped:
                        mapped[member] = _member_owner(inv, root, member)
                    owners = mapped[member]
                    inv.dependency(inv.build, f"link member {label} {i} {rel}", owners)
                    if member not in seen:
                        seen.add(member)
                        _collect(inv, nm, root, member, owners, archive)
            except _ERRORS:
                inv.add(inv.build, BUILD, f"unresolved link member {label} {i}", "missing, unsafe or unowned input")


def _linked(inv, exe):
    nm = _llvm("llvm-nm")
    reader = _llvm("llvm-readobj")
    for name, tool in [("llvm-nm", nm), ("llvm-readobj", reader)]:
        if tool:
            inv.add(inv.build, BUILD, f"observer {name} sha256 {_digest(tool)}", "external observer assumption")
        else:
            inv.add(inv.build, BUILD, f"observer {name}", "trusted observer missing")
    try:
        exe = exe.resolve(strict=True)
        inv.add(inv.build, BUILD, f"linked image sha256 {_digest(exe)}", "pinned source correspondence unchecked")
    except _ERRORS:
        inv.add(inv.build, BUILD, "linked image", "linked artifact unavailable")
        return
    try:
        raw = _observe(nm, exe, *_NM, "--no-sort")
        count = 0
        image = set()
        for name, code in _symbols(raw):
            count += 1
            if code not in {"U", "w", "v"}:
                image.add(name)
        inv.image = image
        inv.add(inv.build, FOREIGN, f"image external symbols {count} sha256 {_sha(raw)}",
                "symbol addresses and reachability unchecked")
        del raw
    except _ERRORS:
        inv.add(inv.build, FOREIGN, "image external symbols", "missing or malformed symbol table")
    try:
        imports = list(_imports(_observe(reader, exe, "--coff-imports")))
        if not imports:
            raise ValueError("no loader evidence")
        for i, (library, symbol) in enumerate(imports):
            inv.add(inv.build, FOREIGN, f"loader import {i} {library} {symbol}",
                    "loader binding, ABI and implementation unchecked")
            inv.add(inv.build, EFFECT, f"loader effect {i} {library} {symbol}", "external effect contract missing")
    except _ERRORS:
        inv.add(inv.build, FOREIGN, "loader imports", "unsupported image format or missing loader evidence")
    _build_inputs(inv, nm, exe)


def enumerate_native(files: dict[str, bytes], exe: Path):
    """Return deterministic open obligations. No local checkout files are used as sources."""
    inv = _Inventory(files)
    _sources(inv)
    _linked(inv, Path(exe))
    for owner, sites in inv.externs.items():
        for offset, name in sites:
            impl = inv.impl[name]
            status = (f"reference={int(name in inv.bindings[owner])} "
                      f"definitions={len(impl)} linked={int(name in inv.image)}")
            match = name in inv.bindings[owner] and len(impl) == 1 and name in inv.image
            inv.add(owner, FOREIGN, f"Lean extern {offset} {name} {status}",
                    "ABI and implementation unchecked" if match else "unreconciled foreign binding", impl)
            inv.add(owner, EFFECT, f"Lean extern call {offset} {name}", "foreign effect contract missing", impl)
    for owner, label, index, name, code in inv.refs:
        tag = f"{label} {index} {code} {name} linked={int(name in inv.image)}"
        inv.add(owner, FOREIGN, f"native symbol {tag}",
                "symbol correspondence unchecked" if name in inv.image else "symbol absent from linked definitions",
                inv.impl[name])
        if code in {"U", "w", "v"}:
            inv.add(owner, EFFECT, f"native reference {tag}", "native effect contract missing", inv.impl[name])
    for path in files:
        if PurePosixPath(path).suffix.lower() in NATIVE and path not in inv.objects:
            inv.add(path, FOREIGN, "native implementation", "no unique linked native object for this file")
    return [inv.rows[key] for key in sorted(inv.rows)]
