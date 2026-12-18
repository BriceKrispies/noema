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
import stat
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
        return subject

    def check(self):
        if self.pin:
            require(installation(self.binary) == self.pin, "subject installation changed")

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
