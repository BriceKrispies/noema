"""Bind an explicitly authorized installation, independently of the observer.

The observer never derives a launch path from report data. A digest of an
immutable installation authorizes its contents, not its behavior. The clean
working directory and minimal environment are hygiene, not an OS sandbox or
evidence of which providers loaded.
"""
from contextlib import contextmanager
from dataclasses import dataclass
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile

from inventory_audit import encode
from inventory_native import _digest
from inventory_ownership import _paths
from inventory_store import digest, require


OBSERVER = Path(__file__).resolve().parents[1]
CLI = "noema.exe" if os.name == "nt" else "noema"


def _ordinary(path, is_dir):
    info = path.lstat()
    require(not (getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)
            and (stat.S_ISDIR(info.st_mode) if is_dir else stat.S_ISREG(info.st_mode) and info.st_nlink == 1)
            and path.resolve(strict=True) == path, "linked or irregular subject entry " + str(path))


def installation(root):
    """Hash the complete bin tree including extra files and empty directories."""
    _ordinary(root, True)
    entries = {}
    pending = [root]
    while pending:
        for child in pending.pop().iterdir():
            directory = child.is_dir()
            _ordinary(child, directory)
            key = child.relative_to(root).as_posix()
            entries[key] = None if directory else _digest(child)
            if directory:
                pending.append(child)
    _paths(name for name, value in entries.items() if value is not None)
    require(entries.get(CLI) and entries.get("lean.catalog"), "missing subject executable or catalog")
    return digest(encode(entries))


@dataclass(frozen=True)
class Subject:
    binary: Path
    pin: str = ""

    @property
    def exe(self):
        return self.binary / CLI

    @property
    def catalog(self):
        return self.binary / "lean.catalog"

    @classmethod
    def select(cls, pair, repo):
        if pair is None:
            return cls(OBSERVER / ".lake/build/bin")
        raw, pin = pair
        root = Path(raw)
        require(root.is_absolute() and re.fullmatch("[0-9a-f]{64}", pin), "invalid subject authorization")
        for other in (OBSERVER, repo.resolve(strict=True)):
            require(not root.is_relative_to(other) and not other.is_relative_to(root),
                    "subject overlaps the observer or source repository")
        subject = cls(root, pin)
        subject.check()
        subject.separate_observers([OBSERVER, repo])
        subject.host_tools()
        return subject

    def check(self):
        if self.pin:
            require(installation(self.binary) == self.pin, "subject installation changed")

    def host_tools(self):
        """Also protect callers that use Python and Git without a Lean parser."""
        git = shutil.which("git")
        tools = {"python": Path(sys.executable), "git": Path(git) if git else None}
        if self.pin:
            paths = [p for p in tools.values() if p]
            if os.name == "nt":
                # The Git reader launches bare "git". CreateProcess can prefer
                # the application or working directory over a PATH result.
                for directory in (Path(sys.executable).parent, Path.cwd()):
                    if (directory / "git.exe").is_file():
                        paths.append(directory / "git.exe")
                found_exe = shutil.which("git.exe")
                if found_exe:
                    paths.append(found_exe)
            self.separate_observers(paths)
        return tools

    def separate_observers(self, paths):
        """Check resolved files and directories in both directions.

        Also compare physical parents. On Windows two drive spellings can
        name the same directory even when neither string contains the other.
        This assumes stationary inputs and does not observe runtime loads.
        """
        if not self.pin:
            return
        root = self.binary.resolve(strict=True)
        parent_info = [p.stat() for p in (root, *root.parents)]
        seen = set()
        for path in paths:
            real = Path(path).resolve(strict=True)
            info = real.stat()
            require(not any(os.path.samestat(info, parent) for parent in parent_info),
                    "observer contains subject: " + str(path))
            for parent in real.parents:
                info = parent.stat()
                key = (info.st_dev, info.st_ino)
                if key in seen:
                    break
                require(not os.path.samestat(info, parent_info[0]),
                        "observer inside subject: " + str(path))
                seen.add(key)

    def check_libraries(self, library):
        """A nested import directory or individual olean can itself be a link."""
        def links():
            pending, seen = [library], set()
            while pending:
                folder = pending.pop()
                info = folder.stat()
                key = (info.st_dev, info.st_ino)
                if key in seen:
                    continue
                seen.add(key)
                with os.scandir(folder) as entries:
                    for entry in entries:
                        if entry.is_symlink() or (os.name == "nt" and
                                entry.stat(follow_symlinks=False).st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT):
                            yield entry.path
                        if entry.is_dir():
                            pending.append(Path(entry.path))

        self.separate_observers(links())

    def binding(self):
        if not self.pin:
            return {}
        return {"subjectInstallation": self.pin, "subjectDirectory": digest(encode(str(self.binary)))}

    @contextmanager
    def launch(self):
        if not self.pin:
            yield {}
            return
        self.check()
        with tempfile.TemporaryDirectory() as scratch:
            env = {k: os.environ[k] for k in ("SYSTEMROOT", "WINDIR", "COMSPEC", "PATHEXT", "LANG")
                   if k in os.environ}
            env.update(PATH=str(self.binary), HOME=scratch, USERPROFILE=scratch,
                       TEMP=scratch, TMP=scratch, TMPDIR=scratch, NOEMA_RUNS_DIR=str(Path(scratch) / "runs"))
            try:
                yield dict(cwd=scratch, env=env)
            finally:
                self.check()
