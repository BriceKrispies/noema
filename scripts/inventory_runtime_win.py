"""Collect a Windows runtime observation for --runtime-trace (WG-7192).

Use a trusted installed noema.exe. Supply --root from the pinned ingest
plan, --repo, --rev and a fresh external --out directory. Only the launched
tree is debugged. No attach mode, machine-wide trace or raw argv/environment
log. A failed capture leaves no usable trace. The run, database and private
temporary tree are retained for review. Requires 64-bit Windows and psutil.
Use the same --subject BIN SHA256 as the inventory for an external installation.
Only this mode records a schema-4 installation binding for selected images.
Optional --recipes JSON maps executable SHA-256 to an ordered list of
[relative path with / separators, SHA-256] pairs for its private cwd.
Creation serials correlate surviving name notifications across private
walks and loader events. They do not establish file-handle identity or
exclude concurrent writes between observations.
"""
import argparse
from contextlib import closing
import ctypes as c
from ctypes import wintypes as w
import hashlib
import os
from pathlib import Path
import re
import secrets
import sqlite3
import stat
import struct
import subprocess
import sys

from inventory_audit import encode, parse
from inventory_runtime import _absolute, _components, _staged_paths, argument, invocation, recipes, replay
from inventory_store import Reader, digest, require, snapshot


def _file(stream):
    sha = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        sha.update(block)
    return sha.hexdigest()


def _hash(path):
    with Path(path).open("rb") as stream:
        return _file(stream)


class _Event(c.Structure):
    # DEBUG_EVENT union starts on a pointer boundary. CREATE_PROCESS and
    # LOAD_DLL begin with hFile. Exception and exit records begin with DWORD.
    _fields_ = [("kind", w.DWORD), ("pid", w.DWORD), ("tid", w.DWORD),
                ("data", c.c_uint64 * 24)]


class _Overlapped(c.Structure):
    _fields_ = [("internal", c.c_size_t), ("high", c.c_size_t),
                ("offset", c.c_uint64), ("event", w.HANDLE)]


class _Accounting(c.Structure):
    _fields_ = [("times", c.c_int64 * 4), ("faults", w.DWORD), ("total", w.DWORD),
                ("active", w.DWORD), ("terminated", w.DWORD)]


def _check(ok):
    if not ok:
        raise c.WinError(c.get_last_error())


def _api():
    k = c.WinDLL("kernel32", use_last_error=True)
    for name, result, args in (
            ("CreateJobObjectW", w.HANDLE, [c.c_void_p, w.LPCWSTR]),
            ("CreateFileW", w.HANDLE, [w.LPCWSTR, w.DWORD, w.DWORD, c.c_void_p, w.DWORD,
                                        w.DWORD, w.HANDLE]),
            ("CreateEventW", w.HANDLE, [c.c_void_p, w.BOOL, w.BOOL, w.LPCWSTR]),
            ("CloseHandle", w.BOOL, [w.HANDLE]),
            ("GetFinalPathNameByHandleW", w.DWORD, [w.HANDLE, w.LPWSTR, w.DWORD, w.DWORD]),
            ("AssignProcessToJobObject", w.BOOL, [w.HANDLE, w.HANDLE]),
            ("QueryInformationJobObject", w.BOOL, [w.HANDLE, c.c_int, c.c_void_p, w.DWORD, c.c_void_p]),
            ("WaitForDebugEvent", w.BOOL, [c.POINTER(_Event), w.DWORD]),
            ("ContinueDebugEvent", w.BOOL, [w.DWORD, w.DWORD, w.DWORD]),
            ("ReadDirectoryChangesW", w.BOOL, [w.HANDLE, c.c_void_p, w.DWORD, w.BOOL, w.DWORD,
                                                c.c_void_p, c.c_void_p, c.c_void_p]),
            ("GetOverlappedResult", w.BOOL, [w.HANDLE, c.c_void_p, c.c_void_p, w.BOOL]),
            ("WaitForSingleObject", w.DWORD, [w.HANDLE, w.DWORD]),
            ("CancelIoEx", w.BOOL, [w.HANDLE, c.c_void_p])):
        f = getattr(k, name)
        f.restype, f.argtypes = result, args
    return k


def _parent(handle):
    # Query only this process handle from CREATE_PROCESS_DEBUG_EVENT.
    query = c.WinDLL("ntdll").NtQueryInformationProcess
    query.argtypes = [w.HANDLE, w.DWORD, c.c_void_p, w.DWORD, c.c_void_p]
    info = (c.c_size_t * 6)()
    require(query(handle, 0, info, c.sizeof(info), None) == 0, "parent query failed")
    return info[5]


def _image(k, handle):
    """Hash the actual file handle supplied by the loader, never a path lookup."""
    import msvcrt
    _check(handle)
    try:
        buf = c.create_unicode_buffer(32768)
        n = k.GetFinalPathNameByHandleW(handle, buf, len(buf), 0)
        require(0 < n < len(buf), "image path query failed")
        path = buf.value.removeprefix("\\\\?\\")
        _absolute(path)
        fd = msvcrt.open_osfhandle(handle, os.O_RDONLY | os.O_BINARY)
    except BaseException:
        k.CloseHandle(handle)
        raise
    with os.fdopen(fd, "rb") as stream:
        stream.seek(0)
        return dict(path=path, sha256=_file(stream))


class _Temp:
    """Listen only below a fresh private TEMP. Fence each walk with a marker."""
    def __init__(self, k, root):
        self.k, self.root, self.entries = k, root, {}
        self.serial = 0
        self.buffer = c.create_string_buffer(65536)
        # FILE_LIST_DIRECTORY, share all, OPEN_EXISTING, BACKUP_SEMANTICS | OVERLAPPED.
        self.dir = k.CreateFileW(str(root), 1, 7, None, 3, 0x42000000, None)
        _check(self.dir != w.HANDLE(-1).value)
        self.ov = _Overlapped(event=k.CreateEventW(None, True, False, None))
        _check(self.ov.event)
        self._arm()

    def _arm(self):
        # Subscribe to both file and directory names. Renaming a directory
        # need not produce any notifications for the files below it.
        _check(self.k.ReadDirectoryChangesW(self.dir, self.buffer, len(self.buffer), True,
                                           3, None, c.byref(self.ov), None))

    def close(self):
        self.k.CancelIoEx(self.dir, c.byref(self.ov))
        self.k.GetOverlappedResult(self.dir, c.byref(self.ov), c.byref(w.DWORD()), True)
        self.k.CloseHandle(self.dir)
        self.k.CloseHandle(self.ov.event)

    def _notify(self, action, name):
        _components(name.split("\\"))
        path = self.root / name
        if action in (1, 5):
            require(path not in self.entries, "duplicate staging creation")
            self.serial += 1
            self.entries[path] = self.serial
        else:
            require(action in (2, 4), "bad file notification")
            # A moved-in tree has no witnessed creation order at its new
            # location. Never transfer or resurrect its old descendants.
            for old in tuple(self.entries):
                if old.is_relative_to(path):
                    del self.entries[old]
        return path

    def _drain(self):
        marker = self.root / secrets.token_hex(24)
        marker.touch(exist_ok=False)
        found = False
        while not found:
            require(self.k.WaitForSingleObject(self.ov.event, 10000) == 0, "file notification timeout")
            used = w.DWORD()
            _check(self.k.GetOverlappedResult(self.dir, c.byref(self.ov), c.byref(used), False))
            require(0 < used.value <= len(self.buffer), "file notification overflow")
            data = self.buffer.raw[:used.value]
            self._arm()
            offset = 0
            while True:
                step, action, size = struct.unpack_from("<III", data, offset)
                end = offset + 12 + size
                require(end <= len(data) and size and action in (1, 2, 4, 5), "bad file notification")
                name = data[offset + 12:end].decode("utf-16le")
                path = self._notify(action, name)
                found |= action == 1 and path == marker
                if not step:
                    break
                require(step >= 12 + size, "overlapping file notifications")
                offset += step
        marker.unlink()

    def snapshot(self, cwd):
        # Check before classifying the cwd. A junction outside TEMP may
        # otherwise bypass a required private walk.
        require(cwd.resolve(strict=True) == cwd, "ambiguous runtime cwd")
        if not cwd.is_relative_to(self.root):
            return None
        require(cwd != self.root, "ambiguous private cwd")
        self._drain()
        require(cwd in self.entries, "unobserved staging directory")
        notified = [p.relative_to(cwd).as_posix() for p in self.entries
                    if p != cwd and p.is_relative_to(cwd)]
        files, walked, todo = {}, [], [cwd]
        while todo:
            for p in todo.pop().iterdir():
                _components([p.name])
                relative = p.relative_to(cwd).as_posix()
                walked.append(relative)
                s = p.lstat()
                require(not (s.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT), "staging reparse point")
                if stat.S_ISDIR(s.st_mode):
                    todo.append(p)
                else:
                    require(stat.S_ISREG(s.st_mode) and s.st_nlink == 1, "nonregular or aliased staged file")
                    files[relative] = _hash(p)
        require(sorted(notified) == sorted(walked), "incomplete staging walk")
        created = [name for name in notified if name in files]
        _staged_paths(created)
        return dict(created=created, files=files, creationIds=[self.entries[cwd / name] for name in created])

    def bind_image(self, image):
        """Check notifications again at a private mapping, even without another walk."""
        path = Path(image["path"])
        if path.is_relative_to(self.root):
            self._drain()
            require(path in self.entries, "missing private image creation")
            image["creationId"] = self.entries[path]
        return image


def observe(argv, temporary, log, *, cwd=None, env=None):
    """Attach at creation only. The outer job counts even short-lived descendants."""
    require(sys.platform == "win32" and c.sizeof(c.c_void_p) == 8, "requires 64-bit Windows")
    import psutil
    from psutil import _psutil_windows

    _absolute(str(temporary))
    require(temporary.resolve(strict=True) == temporary, "ambiguous temporary root")
    k = _api()
    observer = dict(module=_hash(__file__), python=_hash(sys.executable), psutil=_hash(_psutil_windows.__file__))
    job = k.CreateJobObjectW(None, None)
    _check(job)
    temp = _Temp(k, temporary)
    events, live, pending = [], {}, set()
    try:
        env = dict(os.environ if env is None else env,
                   TMP=str(temporary), TEMP=str(temporary), TMPDIR=str(temporary))
        child = subprocess.Popen(argv, cwd=cwd, env=env, creationflags=1, stdin=subprocess.DEVNULL,
                                 stdout=log, stderr=subprocess.DEVNULL)  # DEBUG_PROCESS
        while live or not events:
            event = _Event()
            _check(k.WaitForDebugEvent(c.byref(event), 0xffffffff))
            pid, kind, status = event.pid, event.kind, 0x00010002  # DBG_CONTINUE
            base = dict(index=len(events), pid=pid)
            if kind == 3:  # CREATE_PROCESS
                image = temp.bind_image(_image(k, event.data[0]))
                parent = _parent(event.data[1])
                if not events:
                    require(child.pid == pid and parent == os.getpid(), "wrong process root")
                    # A debug event supplies a limited process handle. Job
                    # assignment needs SET_QUOTA and TERMINATE. Use the handle
                    # from our own CreateProcess, after checking the child and
                    # before continuing it. Never reopen a PID or skip the job.
                    _check(k.AssignProcessToJobObject(job, int(child._handle)))
                else:
                    require(parent in live, "unobserved process parent")
                proc = psutil.Process(pid)
                args, cwd = proc.cmdline(), Path(_absolute(proc.cwd()))
                require(args and (events or args == argv), "wrong root arguments")
                events.append(dict(base, operation="start", parent=live.get(parent, -1),
                                   argv=list(map(argument, args)), cwd=str(cwd),
                                   environment=digest(encode(proc.environ())), stage=temp.snapshot(cwd), **image))
                live[pid] = base["index"]
                pending.add(pid)
            elif kind == 6:  # LOAD_DLL
                events.append(dict(base, operation="load", **temp.bind_image(_image(k, event.data[0]))))
            elif kind == 5:  # EXIT_PROCESS
                events.append(dict(base, operation="exit", code=event.data[0] & 0xffffffff))
                del live[pid]
                pending.discard(pid)
            elif kind == 1:
                # Consume the initial loader breakpoint only. Application
                # exceptions retain their normal first/second chance handling.
                if pid in pending and event.data[0] & 0xffffffff == 0x80000003:
                    pending.remove(pid)
                else:
                    status = 0x80010001  # DBG_EXCEPTION_NOT_HANDLED
            else:
                require(kind in (2, 4, 7, 8), "unsupported debug event")
            _check(k.ContinueDebugEvent(pid, event.tid, status))
        child.wait()
        counts = _Accounting()
        _check(k.QueryInformationJobObject(job, 1, c.byref(counts), c.sizeof(counts), None))
        require(counts.active == 0 and counts.total == sum(e["operation"] == "start" for e in events),
                "missing descendant process")
        return dict(observer=observer, events=events, temporary=str(temporary), staging="creation-ids-v1",
                    accounting=dict(total=counts.total, active=counts.active))
    finally:
        temp.close()
        k.CloseHandle(job)


def committed_store(db, repo, root):
    """Measure the traced ingest's own store. The stdout log is not a receipt.

    The inventory separately authenticates the genesis, snapshot and root
    content. These locally measured identifiers cannot authorize a generation.
    """
    with closing(sqlite3.connect(db.resolve(strict=True).as_uri() + "?mode=ro", uri=True)) as con:
        con.execute("PRAGMA trusted_schema=OFF")
        (foundation,), (head,) = con.execute(
            "SELECT snapshot_id FROM revisions WHERE id IN (1,2) ORDER BY id")
    with snapshot(db, 2, head, foundation) as (ids, get):
        key = "ingest.head:" + repo
        require(key in ids and root in ids and
                Reader(get(key)).value("ingest.Head") == [root], "wrong runtime ingest root")
        owner, path, tree, _, tool, _ = Reader(get(root)).value("ingest.Root")
        require(owner == repo and path == "" and re.fullmatch("[0-9a-f]{40}", tree) and
                re.fullmatch("ingest[.]tool:[0-9a-f]{64}", tool) and
                root == f"ingest.root:{repo}:{tree}:{tool.split(':')[1]}", "wrong runtime root identity")
        return dict(foundation=foundation, snapshot=head, rootContent=ids[root])


def main():
    from inventory_ownership import Graph
    from inventory_subject import Subject

    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("repo", "out"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--root", required=True)
    parser.add_argument("--rev", required=True)
    parser.add_argument("--recipes", type=Path)
    parser.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    args = parser.parse_args()
    home = Path(__file__).resolve().parent.parent
    repo, out = args.repo.resolve(strict=True), args.out.resolve()
    subject = Subject.select(args.subject, repo)
    exe = subject.exe.resolve(strict=True)
    require(args.root and re.fullmatch("[0-9a-f]{40}", args.rev) and
            not out.is_relative_to(home) and not out.is_relative_to(repo) and
            not out.is_relative_to(subject.binary), "invalid run inputs")
    plans = recipes(parse(args.recipes.read_bytes())) if args.recipes else {}
    temporary, db = out / "temp", out / "store.db"
    _absolute(str(db))
    out.mkdir()
    temporary.mkdir()
    with (out / "ingest.json").open("xb") as log, subject.launch() as options:
        observed = observe(invocation(exe, db, repo, args.rev), temporary, log, **options)
    store = committed_store(db, repo.name, args.root)
    body = dict(schema=3, root=args.root, db=str(db), store=store, recipes=plans, **observed)
    if subject.pin:
        body.update(schema=4, subject=subject.binding())
    trace = dict(body, sha256=digest(encode(body)))
    # Refuse malformed events and failed roots before publishing the trace.
    # Its independent cross-run bindings are checked again by the inventory.
    executable = _hash(exe)
    replay(Graph(), trace, dict(root=args.root, repositoryPath=str(repo), commit=args.rev,
           tools=dict(executable=executable), toolHashes=[executable], foundation=store["foundation"],
           checker={"inventory_runtime_win.py": _hash(__file__)},
           observers=dict(python=_hash(sys.executable), **subject.binding())), generation=store)
    with (out / "trace.json").open("xb") as f:
        f.write(encode(trace))


if __name__ == "__main__":
    main()
